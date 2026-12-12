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
use url::Url;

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
        self.hashes.read().map(|h| h.len()).unwrap_or(0)
    }

    pub fn should_block(&self, req_url: &str, first_party_url: &str) -> bool {
        if !self.is_enabled() {
            return false;
        }
        let Ok(req) = Url::parse(req_url) else {
            return false;
        };
        if !matches!(req.scheme(), "http" | "https") {
            return false;
        }
        let Some(req_host) = req.host_str() else {
            return false;
        };

        if let Ok(fp) = Url::parse(first_party_url) {
            if let Some(fp_host) = fp.host_str() {
                // Sayfanın kendi sitesine ait istekler asla engellenmez
                if registrable_root(req_host).eq_ignore_ascii_case(registrable_root(fp_host)) {
                    return false;
                }
                // Site kullanıcı tarafından beyaz listeye alındıysa engelleme
                if self.is_site_allowed(fp_host) {
                    return false;
                }
            }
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

#[unsafe(no_mangle)]
pub extern "C" fn gezer_adblock_should_block(
    req_ptr: *const u8,
    req_len: usize,
    fp_ptr: *const u8,
    fp_len: usize,
) -> bool {
    if req_ptr.is_null() || req_len == 0 {
        return false;
    }
    let req_bytes = unsafe { std::slice::from_raw_parts(req_ptr, req_len) };
    let Ok(req_url) = std::str::from_utf8(req_bytes) else {
        return false;
    };
    let fp_url = if !fp_ptr.is_null() && fp_len > 0 {
        let fp_bytes = unsafe { std::slice::from_raw_parts(fp_ptr, fp_len) };
        std::str::from_utf8(fp_bytes).unwrap_or("")
    } else {
        ""
    };
    AdblockEngine::global().should_block(req_url, fp_url)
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
        assert!(engine.should_block(
            "https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js",
            "https://www.hurriyet.com.tr/"
        ));
        // Aynı site içi istek engellenmez
        assert!(!engine.should_block(
            "https://cdn.avukatos.com.tr/app.js",
            "https://avukatos.com.tr/"
        ));
    }
}
