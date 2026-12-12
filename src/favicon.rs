//! Site simgeleri: ana sayfa kısayolları, yer imleri ve öneriler için diskte önbellek.
//! Simge bir kez indirilir (~/.cache/gezer/favicons), sonra tamamen yerelden okunur.

use std::{
    collections::HashSet,
    env, fs,
    io::Read,
    path::PathBuf,
    sync::{
        Mutex, OnceLock,
        atomic::{AtomicU32, Ordering},
    },
    thread,
    time::Duration,
};
use url::Url;

static GENERATION: AtomicU32 = AtomicU32::new(0);
static IN_FLIGHT: OnceLock<Mutex<HashSet<String>>> = OnceLock::new();
static FAILED: OnceLock<Mutex<HashSet<String>>> = OnceLock::new();

fn in_flight() -> &'static Mutex<HashSet<String>> {
    IN_FLIGHT.get_or_init(|| Mutex::new(HashSet::new()))
}

fn failed() -> &'static Mutex<HashSet<String>> {
    FAILED.get_or_init(|| Mutex::new(HashSet::new()))
}

fn cache_dir() -> Option<PathBuf> {
    let base = env::var_os("XDG_CACHE_HOME")
        .filter(|p| !p.is_empty())
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| env::var_os("HOME").map(|h| PathBuf::from(h).join(".cache")))?;
    Some(base.join("gezer").join("favicons"))
}

/// `www.` önekini atarak alan adını dosya adına güvenli biçimde çevirir.
fn host_key(raw: &str) -> Option<String> {
    let url = Url::parse(raw.trim()).ok()?;
    if !matches!(url.scheme(), "http" | "https") {
        return None;
    }
    let host = url.host_str()?.trim_start_matches("www.").to_ascii_lowercase();
    if host.is_empty() || !host.chars().all(|c| c.is_ascii_alphanumeric() || c == '.' || c == '-') {
        return None;
    }
    Some(host)
}

fn looks_like_image(bytes: &[u8]) -> bool {
    bytes.starts_with(b"\x89PNG")
        || bytes.starts_with(&[0, 0, 1, 0])
        || bytes.starts_with(b"GIF8")
        || bytes.starts_with(&[0xff, 0xd8])
        || (bytes.len() > 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP")
        || bytes.windows(4).take(256).any(|w| w == b"<svg")
}

fn fetch(url: &str) -> Option<Vec<u8>> {
    let agent = ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(4))
        .timeout(Duration::from_secs(8))
        .redirects(4)
        .user_agent("Mozilla/5.0 (X11; Linux x86_64) Gezer")
        .build();
    let response = agent.get(url).call().ok()?;
    let mut bytes = Vec::new();
    response.into_reader().take(256 * 1024).read_to_end(&mut bytes).ok()?;
    (bytes.len() > 64 && looks_like_image(&bytes)).then_some(bytes)
}

fn download(host: String, dir: PathBuf) {
    // Önce sitenin kendi 64 px simgesi (Google s2), olmazsa sitenin /favicon.ico dosyası.
    let sources = [
        format!("https://www.google.com/s2/favicons?domain={host}&sz=64"),
        format!("https://{host}/favicon.ico"),
        format!("https://www.{host}/favicon.ico"),
    ];
    let ok = sources.iter().find_map(|src| fetch(src)).is_some_and(|bytes| {
        fs::create_dir_all(&dir).is_ok() && {
            let tmp = dir.join(format!("{host}.tmp"));
            fs::write(&tmp, &bytes).is_ok() && fs::rename(&tmp, dir.join(format!("{host}.png"))).is_ok()
        }
    });
    if !ok {
        if let Ok(mut f) = failed().lock() {
            f.insert(host.clone());
        }
    }
    if let Ok(mut set) = in_flight().lock() {
        set.remove(&host);
    }
    GENERATION.fetch_add(1, Ordering::Relaxed);
}

/// Önbellekteki simgenin `file://` adresi; yoksa arka planda indirmeye başlar ve "" döner.
pub fn favicon_for(raw: &str) -> String {
    let (Some(host), Some(dir)) = (host_key(raw), cache_dir()) else {
        return String::new();
    };
    let path = dir.join(format!("{host}.png"));
    if path.is_file() {
        return Url::from_file_path(&path).map(|u| u.to_string()).unwrap_or_default();
    }
    if failed().lock().is_ok_and(|f| f.contains(&host)) {
        return String::new();
    }
    if let Ok(mut set) = in_flight().lock() {
        if set.len() < 24 && set.insert(host.clone()) {
            thread::spawn(move || download(host, dir));
        }
    }
    String::new()
}

pub fn generation() -> u32 {
    GENERATION.load(Ordering::Relaxed)
}

pub fn busy() -> bool {
    in_flight().lock().is_ok_and(|s| !s.is_empty())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalises_hosts_and_rejects_non_web() {
        assert_eq!(host_key("https://www.Example.com/a?b").as_deref(), Some("example.com"));
        assert_eq!(host_key("file:///etc/passwd"), None);
        assert_eq!(host_key("javascript:alert(1)"), None);
        assert!(looks_like_image(b"\x89PNG\r\n"));
        assert!(!looks_like_image(b"<html>"));
    }
}
