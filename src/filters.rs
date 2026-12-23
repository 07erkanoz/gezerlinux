//! Kural motoru: Brave'in adblock-rust kitaplığı. EasyList / uBlock / AdGuard listelerini
//! okur; adres kurallarını, sayfa içi gizleme kurallarını ve betikleri (ör. YouTube) sağlar.
//!
//! Listeler pakete girmez: `start()` arka planda indirir, önbellekte tutar ve günceller.
//! Liste yokken (ilk açılış, çevrimdışı) `adblock.rs` içindeki alan adı listesi çalışır.

use adblock::{
    Engine, FilterSet,
    lists::ParseOptions,
    request::Request,
    resources::{MimeType, PermissionMask, Resource, ResourceType},
};
use base64::{Engine as _, prelude::BASE64_STANDARD};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    collections::{HashMap, HashSet},
    env, fs,
    io::{Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::{Path, PathBuf},
    sync::{Mutex, RwLock},
    thread,
    time::{Duration, SystemTime},
};
use url::Url;

struct List {
    file: &'static str,
    url: &'static str,
    /// Kaç günde bir yenilenir.
    days: u64,
    /// Yalnız uBlock'un kendi listeleri "trusted-*" betiklerini kullanabilir (uBlock ile aynı kural).
    trusted: bool,
}

const LISTS: &[List] = &[
    List { file: "easylist.txt", url: "https://easylist.to/easylist/easylist.txt", days: 4, trusted: false },
    List { file: "easyprivacy.txt", url: "https://easylist.to/easylist/easyprivacy.txt", days: 4, trusted: false },
    List { file: "adguard-turkce.txt", url: "https://filters.adtidy.org/extension/ublock/filters/13.txt", days: 4, trusted: false },
    List { file: "ublock-filters.txt", url: "https://ublockorigin.github.io/uAssets/filters/filters.min.txt", days: 1, trusted: true },
    List { file: "ublock-quick-fixes.txt", url: "https://ublockorigin.github.io/uAssets/filters/quick-fixes.min.txt", days: 1, trusted: true },
    List { file: "ublock-unbreak.txt", url: "https://ublockorigin.github.io/uAssets/filters/unbreak.min.txt", days: 1, trusted: true },
    List { file: "ublock-privacy.txt", url: "https://ublockorigin.github.io/uAssets/filters/privacy.min.txt", days: 4, trusted: true },
    List { file: "ublock-badware.txt", url: "https://ublockorigin.github.io/uAssets/filters/badware.min.txt", days: 4, trusted: true },
];

/// uBlock betikleri (Ghostery'nin derlediği paket). Sayfalarda çalışan kod olduğu için sürüm
/// sabittir ve özeti doğrulanır; yenilemek için commit ile özeti birlikte değiştirin.
const SCRIPTS_FILE: &str = "betikler.json";
const SCRIPTS_URL: &str = "https://raw.githubusercontent.com/ghostery/adblocker/7f5784d0a1dc177171ee3d6d39a7e4ac7a7eecec/packages/adblocker/assets/ublock-origin/resources.json";
const SCRIPTS_SHA256: &str = "5ce0ce483f0e5514308ccb0240960a9dd7bfeab417debeef96960dce2c95f690";

const TRUSTED: PermissionMask = PermissionMask::from_bits(1);
const MAX_LIST_BYTES: u64 = 24 * 1024 * 1024;

/// Bu sitelerin istekleri ve sayfaları kural motoruna girmez: resmî işlemler ve Gezer'in kendi
/// köprüleri yanlış bir kuraldan etkilenmesin.
const UNTOUCHED: &[&str] = &["avukatos.com.tr", "avukathesap.com", "uyap.gov.tr", "turkiye.gov.tr"];

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum Verdict {
    Block,
    /// Bir istisna kuralı bu isteğe açıkça izin veriyor.
    Allow,
    None,
}

/// Bir sayfaya eklenecek betikler.
#[derive(serde::Serialize, Default, Debug)]
pub struct PageScripts {
    pub host: String,
    /// Sayfanın kendi dünyasında çalışan uBlock betikleri (boş olabilir).
    pub main: String,
    /// Yalıtılmış dünyada çalışan gizleme betiği.
    pub style: String,
}

struct Loaded {
    engine: Engine,
    rules: usize,
    /// Alan adı → genel gizleme istisnaları (`hidden_class_id_selectors` ister).
    exceptions: Mutex<HashMap<String, HashSet<String>>>,
}

static LOADED: RwLock<Option<Loaded>> = RwLock::new(None);

#[derive(Deserialize)]
struct ScriptBundle {
    scriptlets: Vec<Scriptlet>,
}

#[derive(Deserialize)]
struct Scriptlet {
    name: String,
    #[serde(default)]
    aliases: Vec<String>,
    body: String,
    #[serde(default)]
    dependencies: Vec<String>,
}

fn untouched(host: &str) -> bool {
    UNTOUCHED
        .iter()
        .any(|d| host == *d || host.strip_suffix(d).is_some_and(|rest| rest.ends_with('.')))
}

/// uBlock listelerindeki `!#if … !#else … !#endif` bloklarını Gezer'e göre süzer.
fn preprocess(text: &str) -> String {
    fn token(raw: &str) -> bool {
        let raw = raw.trim();
        match raw.strip_prefix('!') {
            Some(rest) => !token(rest),
            None => matches!(raw, "true" | "ext_ublock" | "env_chromium" | "cap_user_stylesheet"),
        }
    }
    fn condition(expr: &str) -> bool {
        expr.split("||").any(|part| part.split("&&").all(token))
    }
    let mut out = String::with_capacity(text.len());
    let mut stack: Vec<bool> = Vec::new();
    for line in text.lines() {
        if let Some(expr) = line.strip_prefix("!#if ") {
            stack.push(condition(expr));
        } else if line.starts_with("!#else") {
            if let Some(top) = stack.last_mut() {
                *top = !*top;
            }
        } else if line.starts_with("!#endif") {
            stack.pop();
        } else if stack.iter().all(|on| *on) {
            out.push_str(line);
            out.push('\n');
        }
    }
    out
}

fn parse_scripts(bytes: &[u8]) -> Option<Vec<Resource>> {
    let bundle: ScriptBundle = serde_json::from_slice(bytes).ok()?;
    Some(
        bundle
            .scriptlets
            .into_iter()
            .map(|s| {
                let helper = s.name.ends_with(".fn");
                Resource {
                    permission: if s.name.starts_with("trusted-") { TRUSTED } else { PermissionMask::default() },
                    kind: ResourceType::Mime(if helper { MimeType::FnJavascript } else { MimeType::ApplicationJavascript }),
                    content: BASE64_STANDARD.encode(s.body),
                    name: s.name,
                    aliases: s.aliases,
                    dependencies: s.dependencies,
                }
            })
            .collect(),
    )
}

fn is_expected_bundle(bytes: &[u8]) -> bool {
    let digest = Sha256::digest(bytes);
    digest.iter().map(|b| format!("{b:02x}")).collect::<String>() == SCRIPTS_SHA256
}

impl Loaded {
    fn build<'a>(lists: impl IntoIterator<Item = (&'a str, bool)>, scripts: Vec<Resource>) -> Self {
        let mut set = FilterSet::new(false);
        let mut rules = 0;
        for (text, trusted) in lists {
            let text = preprocess(text);
            rules += text.lines().filter(|l| !l.is_empty() && !l.starts_with(['!', '['])).count();
            let permissions = if trusted { TRUSTED } else { PermissionMask::default() };
            set.add_filter_list(text, ParseOptions { permissions, ..Default::default() });
        }
        let mut engine = Engine::new_with_filter_set(set);
        engine.use_resources(scripts);
        Self { engine, rules, exceptions: Mutex::default() }
    }

    /// Önbellekteki listelerden kurar; hiç liste yoksa `None`.
    fn from_dir(dir: &Path) -> Option<Self> {
        let texts: Vec<(String, bool)> = LISTS
            .iter()
            .filter_map(|l| Some((fs::read_to_string(dir.join(l.file)).ok()?, l.trusted)))
            .collect();
        if texts.is_empty() {
            return None;
        }
        let scripts = fs::read(dir.join(SCRIPTS_FILE))
            .ok()
            .filter(|b| is_expected_bundle(b))
            .and_then(|b| parse_scripts(&b))
            .unwrap_or_default();
        Some(Self::build(texts.iter().map(|(t, trusted)| (t.as_str(), *trusted)), scripts))
    }

    fn check(&self, url: &str, page: &str, kind: &str, method: &str) -> Verdict {
        let Ok(request) = Request::new(url, page, kind, method) else {
            return Verdict::None;
        };
        let result = self.engine.check_network_request(&request);
        if result.should_block() {
            Verdict::Block
        } else if result.exception.is_some() {
            Verdict::Allow
        } else {
            Verdict::None
        }
    }

    fn page_scripts(&self, url: &str, host: &str) -> PageScripts {
        let res = self.engine.url_cosmetic_resources(url);
        let main = if res.injected_script.is_empty() {
            String::new()
        } else {
            format!(
                "(() => {{\nif (location.hostname !== {host}) return;\nconst scriptletGlobals = {{}};\n{script}\n}})();",
                host = serde_json::json!(host),
                script = res.injected_script
            )
        };
        // Sıralı: aynı kurallar hep aynı metni üretir, betikler boş yere yenilenmez.
        let mut hide: Vec<&String> = res.hide_selectors.iter().collect();
        hide.sort_unstable();
        let mut procedural: Vec<&String> = res.procedural_actions.iter().collect();
        procedural.sort_unstable();
        let procedural: Vec<serde_json::Value> =
            procedural.into_iter().filter_map(|raw| serde_json::from_str(raw).ok()).collect();
        let data = serde_json::json!({
            "host": host,
            "hide": hide,
            "procedural": procedural,
            "generic": !res.generichide,
        });
        if let Ok(mut cache) = self.exceptions.lock() {
            if cache.len() > 256 {
                cache.clear();
            }
            cache.insert(host.to_owned(), res.exceptions);
        }
        PageScripts {
            host: host.to_owned(),
            main,
            style: include_str!("scripts/cosmetic.js").replacen("__GEZER_DATA__", &data.to_string(), 1),
        }
    }

    fn generic_selectors(&self, host: &str, classes: &[String], ids: &[String]) -> Vec<String> {
        let Ok(cache) = self.exceptions.lock() else {
            return Vec::new();
        };
        // Betiği verilmemiş bir sayfanın istisnaları bilinmez; hiçbir şey gizlenmez.
        let Some(exceptions) = cache.get(host) else {
            return Vec::new();
        };
        self.engine.hidden_class_id_selectors(classes, ids, exceptions)
    }
}

fn host_of(url: &str) -> Option<String> {
    let parsed = Url::parse(url).ok()?;
    matches!(parsed.scheme(), "http" | "https").then_some(())?;
    Some(parsed.host_str()?.to_ascii_lowercase())
}

pub fn check(url: &str, page: &str, kind: &str, method: &str) -> Verdict {
    if host_of(page).is_some_and(|h| untouched(&h)) {
        return Verdict::None;
    }
    match LOADED.read() {
        Ok(guard) => guard.as_ref().map_or(Verdict::None, |l| l.check(url, page, kind, method)),
        Err(_) => Verdict::None,
    }
}

pub fn page_scripts(url: &str) -> Option<PageScripts> {
    let host = host_of(url)?;
    if untouched(&host) {
        return None;
    }
    Some(LOADED.read().ok()?.as_ref()?.page_scripts(url, &host))
}

pub fn generic_selectors(url: &str, classes: &[String], ids: &[String]) -> Vec<String> {
    let Some(host) = host_of(url) else {
        return Vec::new();
    };
    LOADED
        .read()
        .ok()
        .and_then(|g| g.as_ref().map(|l| l.generic_selectors(&host, classes, ids)))
        .unwrap_or_default()
}

pub fn rule_count() -> usize {
    LOADED.read().ok().and_then(|g| g.as_ref().map(|l| l.rules)).unwrap_or(0)
}

// ── İndirme ve güncelleme ────────────────────────────────────────────────────

fn cache_dir() -> Option<PathBuf> {
    let base = env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| env::var_os("HOME").map(|h| PathBuf::from(h).join(".cache")))?;
    Some(base.join("gezer").join("engel"))
}

fn is_stale(path: &Path, days: u64) -> bool {
    let age = fs::metadata(path)
        .and_then(|m| m.modified())
        .ok()
        .map(|t| SystemTime::now().duration_since(t).unwrap_or_default());
    age.is_none_or(|a| a > Duration::from_secs(days * 24 * 3600))
}

fn looks_like_list(bytes: &[u8]) -> bool {
    // Giriş sayfası, hata sayfası veya yarım dosya çalışan listenin yerini almasın.
    bytes.len() > 2000
        && !bytes.trim_ascii_start().starts_with(b"<")
        && std::str::from_utf8(bytes).is_ok_and(|t| t.lines().filter(|l| !l.starts_with('!')).count() > 50)
}

fn fetch(agent: &ureq::Agent, url: &str) -> Option<Vec<u8>> {
    let response = agent.get(url).call().ok()?;
    let expected = response.header("content-length").and_then(|v| v.parse::<usize>().ok());
    let mut bytes = Vec::new();
    response.into_reader().take(MAX_LIST_BYTES + 1).read_to_end(&mut bytes).ok()?;
    (bytes.len() as u64 <= MAX_LIST_BYTES && expected.is_none_or(|n| n == bytes.len())).then_some(bytes)
}

fn store(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
    let result = (|| {
        let mut f = fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&tmp)?;
        f.write_all(bytes)?;
        f.sync_all()?;
        fs::rename(&tmp, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&tmp);
    }
    result
}

/// Süresi geçen dosyaları indirir; en az biri değiştiyse `true`. İnemeyen dosyanın eskisi kalır.
fn refresh(dir: &Path) -> bool {
    if fs::create_dir_all(dir).is_err() {
        return false;
    }
    let agent = ureq::AgentBuilder::new()
        .https_only(true)
        .timeout_connect(Duration::from_secs(8))
        .timeout(Duration::from_secs(60))
        .redirects(4)
        .user_agent("Mozilla/5.0 (X11; Linux x86_64) Gezer")
        .build();
    let mut changed = false;
    let scripts = dir.join(SCRIPTS_FILE);
    if !fs::read(&scripts).is_ok_and(|b| is_expected_bundle(&b))
        && let Some(bytes) = fetch(&agent, SCRIPTS_URL).filter(|b| is_expected_bundle(b))
    {
        changed |= store(&scripts, &bytes).is_ok();
    }
    for list in LISTS {
        let path = dir.join(list.file);
        if is_stale(&path, list.days)
            && let Some(bytes) = fetch(&agent, list.url).filter(|b| looks_like_list(b))
        {
            changed |= store(&path, &bytes).is_ok();
        }
    }
    changed
}

fn load(dir: &Path) {
    if let Some(loaded) = Loaded::from_dir(dir)
        && let Ok(mut slot) = LOADED.write()
    {
        *slot = Some(loaded);
    }
}

/// Önbellekteki listeleri yükler, sonra saatte bir süresi geçenleri yeniler.
pub fn start() {
    let Some(dir) = cache_dir() else { return };
    thread::spawn(move || {
        load(&dir);
        loop {
            if refresh(&dir) {
                load(&dir);
            }
            thread::sleep(Duration::from_secs(3600));
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    const PAGE: &str = "https://www.ornek.com.tr/haber";

    fn engine(rules: &str) -> Loaded {
        let scripts = br#"{"scriptlets":[
            {"name":"yardim.fn","body":"function yardim(){}"},
            {"name":"set-constant.js","aliases":["set.js"],"body":"function setConstant(a,b){yardim()}","dependencies":["yardim.fn"]},
            {"name":"trusted-x.js","body":"function trustedX(){}"}]}"#;
        Loaded::build([(rules, false)], parse_scripts(scripts).unwrap())
    }

    #[test]
    fn network_rules_and_exceptions() {
        let e = engine("||reklam.example^\n/reklam/banner.\n@@||reklam.example/izinli.js$script\n");
        assert_eq!(e.check("https://cdn.reklam.example/a.js", PAGE, "script", "GET"), Verdict::Block);
        // Alan adı listesinin yakalayamadığı: sitenin kendi adresinden gelen reklam
        assert_eq!(e.check("https://www.ornek.com.tr/reklam/banner.js", PAGE, "script", "GET"), Verdict::Block);
        assert_eq!(e.check("https://reklam.example/izinli.js", PAGE, "script", "GET"), Verdict::Allow);
        assert_eq!(e.check("https://www.ornek.com.tr/app.js", PAGE, "script", "GET"), Verdict::None);
    }

    #[test]
    fn page_scripts_are_bound_to_host_and_permissions() {
        let rules = "ornek.com.tr##+js(set, a.b, true)\nornek.com.tr##+js(trusted-x)\nornek.com.tr##.kutu\n##.genel-reklam\nornek.com.tr#@#.genel-izin\n##.genel-izin\n";
        let e = engine(rules);
        let s = e.page_scripts(PAGE, "www.ornek.com.tr");
        assert!(s.main.contains(r#"location.hostname !== "www.ornek.com.tr""#));
        assert!(s.main.contains("function yardim") && s.main.contains(r#"setConstant("a.b", "true")"#));
        assert_eq!(s.style, e.page_scripts(PAGE, "www.ornek.com.tr").style);
        assert!(!s.main.contains("trustedX"), "güvenilmeyen liste trusted betik çalıştıramaz");
        assert!(s.style.contains(".kutu") && !s.style.contains("__GEZER_DATA__"));
        let seen = ["genel-reklam".to_string(), "genel-izin".to_string()];
        assert_eq!(e.generic_selectors("www.ornek.com.tr", &seen, &[]), vec![".genel-reklam".to_string()]);
        assert!(e.generic_selectors("bilinmeyen.com", &seen, &[]).is_empty());
        assert!(e.page_scripts("https://baska.com/", "baska.com").main.is_empty());
    }

    #[test]
    fn trusted_list_may_use_trusted_scripts() {
        let scripts = br#"{"scriptlets":[{"name":"trusted-x.js","body":"function trustedX(){}"}]}"#;
        let e = Loaded::build([("ornek.com.tr##+js(trusted-x)\n", true)], parse_scripts(scripts).unwrap());
        assert!(e.page_scripts(PAGE, "www.ornek.com.tr").main.contains("trustedX()"));
    }

    #[test]
    fn conditional_blocks() {
        let text = "a\n!#if env_firefox\nb\n!#else\nc\n!#endif\n!#if !cap_html_filtering\nd\n!#if env_safari\ne\n!#endif\n!#endif\nf\n";
        assert_eq!(preprocess(text), "a\nc\nd\nf\n");
    }

    #[test]
    fn protected_sites_and_bad_downloads() {
        assert!(untouched("uyap.gov.tr") && untouched("avukat.uyap.gov.tr"));
        assert!(!untouched("sahteuyap.gov.tr"));
        assert!(!looks_like_list(&b"<html>hata</html>".repeat(500)));
        assert!(looks_like_list("||a.example^\n".repeat(300).as_bytes()));
        assert!(!is_expected_bundle(b"{}"));
    }
}
