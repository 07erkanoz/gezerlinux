use std::{
    collections::HashSet,
    env, fs,
    io::{BufRead, BufReader, Write},
    os::unix::fs::OpenOptionsExt,
    path::PathBuf,
    sync::{
        OnceLock, RwLock,
        atomic::{AtomicBool, AtomicU64, Ordering},
    },
};

use crate::filters::{self, Verdict};

static ENGINE: OnceLock<AdblockEngine> = OnceLock::new();

pub struct AdblockEngine {
    hashes: RwLock<Vec<u64>>,
    enabled: AtomicBool,
    allowlist: RwLock<HashSet<String>>,
    blocked_count: AtomicU64,
    allowlist_path: Option<PathBuf>,
}

fn fnv1a_from(host: &str, start: usize) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for b in host.as_bytes()[start..].iter() {
        h ^= b.to_ascii_lowercase() as u64;
        h = h.wrapping_mul(0x0100_0000_01b3);
    }
    h
}

fn registrable_root(host: &str) -> &str {
    let h = host.trim_end_matches('.');
    let mut dots = h.match_indices('.').map(|(i, _)| i).rev();
    let Some(last) = dots.next() else {
        return h;
    };
    let Some(prev) = dots.next() else {
        return h;
    };
    let tld = &h[last + 1..];
    let sld = &h[prev + 1..last];
    if matches!(tld, "tr" | "uk" | "au" | "jp" | "br")
        && matches!(sld, "com" | "gov" | "org" | "net" | "edu" | "co" | "av" | "bel" | "pol")
    {
        if let Some(third) = dots.next() {
            return &h[third + 1..];
        }
        return h;
    }
    &h[prev + 1..]
}

fn find_asset_dirs() -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    if let Ok(exe) = env::current_exe() {
        if let Some(p) = exe.parent() {
            dirs.push(p.join("assets"));
        }
    }
    dirs.push(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("assets"));
    dirs.push(PathBuf::from("/usr/share/gezer/assets"));
    dirs
}

fn load_domain_hashes() -> Vec<u64> {
    let mut hashes = Vec::with_capacity(95_000);
    for dir in find_asset_dirs() {
        let mut loaded_any = false;
        for name in ["engel.txt", "engel-genis.txt"] {
            let path = dir.join(name);
            let Ok(file) = fs::File::open(&path) else {
                continue;
            };
            loaded_any = true;
            let reader = BufReader::new(file);
            for line in reader.lines().map_while(Result::ok) {
                let trimmed = line.trim();
                if trimmed.is_empty() || trimmed.starts_with('#') {
                    continue;
                }
                hashes.push(fnv1a_from(trimmed, 0));
            }
        }
        if loaded_any {
            break;
        }
    }
    hashes.sort_unstable();
    hashes.dedup();
    hashes
}

fn config_allowlist_path() -> Option<PathBuf> {
    let base = env::var_os("XDG_CONFIG_HOME")
        .filter(|p| !p.is_empty())
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))?;
    Some(base.join("gezer").join("adblock_allow.json"))
}

impl AdblockEngine {
    fn init() -> Self {
        let allowlist_path = config_allowlist_path();
        let allowlist: HashSet<String> = allowlist_path
            .as_ref()
            .and_then(|p| fs::read(p).ok())
            .and_then(|b| serde_json::from_slice::<Vec<String>>(&b).ok())
            .map(|v| v.into_iter().collect())
            .unwrap_or_default();

        let engine = Self {
            hashes: RwLock::new(Vec::new()),
            enabled: AtomicBool::new(true),
            allowlist: RwLock::new(allowlist),
            blocked_count: AtomicU64::new(0),
            allowlist_path,
        };
        engine
    }

    pub fn global() -> &'static Self {
        let eng = ENGINE.get_or_init(|| {
            let e = Self::init();
            std::thread::spawn(|| {
                let hashes = load_domain_hashes();
                if let Some(g) = ENGINE.get() {
                    if let Ok(mut w) = g.hashes.write() {
                        *w = hashes;
                    }
                }
            });
            e
        });
        eng
    }

    pub fn is_enabled(&self) -> bool {
        self.enabled.load(Ordering::Relaxed)
    }

    pub fn is_site_allowed(&self, host: &str) -> bool {
        let key = registrable_root(host).to_ascii_lowercase();
        self.allowlist
            .read()
            .is_ok_and(|set| set.contains(&key))
    }

    /// Bu sayfada sayfa içi gizleme ve betikler çalışsın mı?
    pub fn is_active_on(&self, host: &str) -> bool {
        self.is_enabled() && !self.is_site_allowed(host)
    }

    pub fn set_site_allowed(&self, host: &str, allowed: bool) {
        let key = registrable_root(host).to_ascii_lowercase();
        if key.is_empty() {
            return;
        }
        if let Ok(mut set) = self.allowlist.write() {
            if allowed {
                set.insert(key);
            } else {
                set.remove(&key);
            }
            if let Some(path) = &self.allowlist_path {
                if let Some(parent) = path.parent() {
                    let _ = fs::create_dir_all(parent);
                }
                let list: Vec<&String> = set.iter().collect();
                if let Ok(mut f) = fs::OpenOptions::new()
                    .write(true)
                    .create(true)
                    .truncate(true)
                    .mode(0o600)
                    .open(path)
                {
                    let _ = serde_json::to_writer(&mut f, &list);
                    let _ = f.flush();
                }
            }
        }
    }

    pub fn blocked_count(&self) -> u64 {
        self.blocked_count.load(Ordering::Relaxed)
    }

    pub fn rule_count(&self) -> usize {
        self.hashes.read().map(|h| h.len()).unwrap_or(0) + filters::rule_count()
    }

    /// Önce kural motoru (istisnaları da bilir), kararsızsa alan adı listesi.
    fn should_block(&self, r: &RequestInfo) -> bool {
        let page_host = host_of(r.page);
        if !self.is_active_on(page_host) {
            return false;
        }
        match filters::check(r.url, r.page, r.kind, r.method) {
            Verdict::Allow => false,
            Verdict::Block => {
                self.blocked_count.fetch_add(1, Ordering::Relaxed);
                true
            }
            Verdict::None => self.should_block_host(host_of(r.url), page_host),
        }
    }

    fn should_block_host(&self, req_host: &str, fp_host: &str) -> bool {
        if !self.is_enabled() || req_host.is_empty() {
            return false;
        }
        let first_party = registrable_root(fp_host);
        if !first_party.is_empty()
            && (registrable_root(req_host).eq_ignore_ascii_case(first_party)
                || self.allowlist.read().is_ok_and(|set| set.contains(first_party)))
        {
            return false;
        }

        let Ok(hashes) = self.hashes.read() else {
            return false;
        };
        if hashes.is_empty() {
            return false;
        }

        let clean = req_host.trim_end_matches('.');
        let mut start = 0usize;
        loop {
            let h = fnv1a_from(clean, start);
            if hashes.binary_search(&h).is_ok() {
                self.blocked_count.fetch_add(1, Ordering::Relaxed);
                return true;
            }
            let Some(dot) = clean[start..].find('.') else {
                return false;
            };
            let next = start + dot + 1;
            if !clean[next..].contains('.') {
                return false;
            }
            start = next;
        }
    }
}

struct RequestInfo<'a> {
    url: &'a str,
    page: &'a str,
    kind: &'a str,
    method: &'a str,
}

/// Chromium'un zaten çözüp ASCII'ye çevirdiği adresten alan adını alır (yeniden ayrıştırmadan).
fn host_of(url: &str) -> &str {
    let Some((_, rest)) = url.split_once("://") else {
        return "";
    };
    let authority = &rest[..rest.find(['/', '?', '#']).unwrap_or(rest.len())];
    let host = authority.rsplit_once('@').map_or(authority, |(_, h)| h);
    if host.starts_with('[') {
        return host.find(']').map_or("", |end| &host[..=end]);
    }
    host.split_once(':').map_or(host, |(h, _)| h)
}

/// # Safety
/// Her işaretçi, yanındaki uzunluk kadar okunabilir bayt göstermeli (uzunluk 0 ise yok sayılır).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gezer_adblock_should_block(
    url_ptr: *const u8,
    url_len: usize,
    page_ptr: *const u8,
    page_len: usize,
    kind_ptr: *const u8,
    kind_len: usize,
    method_ptr: *const u8,
    method_len: usize,
) -> bool {
    unsafe fn text<'a>(ptr: *const u8, len: usize) -> &'a str {
        if ptr.is_null() || len == 0 {
            return "";
        }
        std::str::from_utf8(unsafe { std::slice::from_raw_parts(ptr, len) }).unwrap_or("")
    }
    let request = unsafe {
        RequestInfo {
            url: text(url_ptr, url_len),
            page: text(page_ptr, page_len),
            kind: text(kind_ptr, kind_len),
            method: text(method_ptr, method_len),
        }
    };
    !request.url.is_empty() && AdblockEngine::global().should_block(&request)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn loads_rules_and_blocks_third_party_ads_only() {
        let hashes = load_domain_hashes();
        assert!(hashes.len() > 10_000, "engel listesi yüklenmeli");
        let engine = AdblockEngine {
            hashes: RwLock::new(hashes),
            enabled: AtomicBool::new(true),
            allowlist: RwLock::new(HashSet::new()),
            blocked_count: AtomicU64::new(0),
            allowlist_path: None,
        };
        assert!(engine.should_block_host(
            "pagead2.googlesyndication.com",
            "www.hurriyet.com.tr"
        ));
        // Aynı site içi istek engellenmez
        assert!(!engine.should_block_host(
            "cdn.avukatos.com.tr",
            "avukatos.com.tr"
        ));
    }

    #[test]
    fn host_from_url() {
        assert_eq!(host_of("https://a.example:8443/x?y=//z"), "a.example");
        assert_eq!(host_of("https://u:p@a.example"), "a.example");
        assert_eq!(host_of("http://[::1]:80/"), "[::1]");
        assert_eq!(host_of("about:blank"), "");
    }
}
