//! Sayfalarda oynatılan video / ses dosyalarını yakalar (IDM'in "bu videoyu indir" paneli gibi).
//! Ağ isteği yakalayıcısı (C++) her medya isteğini buraya bildirir; arayüz etkin sayfanın
//! listesini sorar.

use serde::Serialize;
use std::{
    collections::{HashMap, VecDeque},
    sync::{Mutex, OnceLock},
};
use url::Url;

#[derive(Serialize, Clone)]
pub struct MediaItem {
    pub url: String,
    pub kind: String, // video | audio | stream
    pub ext: String,
}

#[derive(Default)]
struct Store {
    pages: HashMap<String, Vec<MediaItem>>,
    order: VecDeque<String>,
}

static STORE: OnceLock<Mutex<Store>> = OnceLock::new();

fn store() -> &'static Mutex<Store> {
    STORE.get_or_init(|| Mutex::new(Store::default()))
}

fn page_key(raw: &str) -> Option<String> {
    let mut url = Url::parse(raw).ok()?;
    url.set_fragment(None);
    Some(url.to_string())
}

fn classify(url: &Url, is_media_request: bool) -> Option<(&'static str, String)> {
    let path = url.path().to_ascii_lowercase();
    let ext = path.rsplit('.').next().unwrap_or("").to_owned();
    let kind = match ext.as_str() {
        "mp4" | "webm" | "mkv" | "mov" | "m4v" | "avi" | "flv" | "3gp" | "ogv" => "video",
        "mp3" | "m4a" | "aac" | "ogg" | "oga" | "opus" | "flac" | "wav" | "weba" => "audio",
        "m3u8" | "mpd" => "stream",
        _ if is_media_request => "video",
        _ => return None,
    };
    // Parça parça akan segment istekleri (ör. .ts, bayt aralıklı googlevideo) listeyi kirletmesin.
    if url.host_str().is_some_and(|h| h.ends_with("googlevideo.com")) {
        return None;
    }
    Some((kind, ext))
}

pub fn record(page: &str, media: &str, is_media_request: bool) {
    let (Some(key), Ok(url)) = (page_key(page), Url::parse(media)) else {
        return;
    };
    if !matches!(url.scheme(), "http" | "https") {
        return;
    }
    let Some((kind, ext)) = classify(&url, is_media_request) else {
        return;
    };
    let Ok(mut s) = store().lock() else { return };
    if !s.pages.contains_key(&key) {
        s.order.push_back(key.clone());
        if s.order.len() > 64 {
            if let Some(old) = s.order.pop_front() {
                s.pages.remove(&old);
            }
        }
    }
    let list = s.pages.entry(key).or_default();
    let item_url = url.to_string();
    if list.iter().any(|m| m.url == item_url) || list.len() >= 40 {
        return;
    }
    list.push(MediaItem { url: item_url, kind: kind.into(), ext });
}

pub fn for_page(page: &str) -> Vec<MediaItem> {
    let Some(key) = page_key(page) else { return Vec::new() };
    store().lock().ok().and_then(|s| s.pages.get(&key).cloned()).unwrap_or_default()
}

pub fn forget(page: &str) {
    if let (Some(key), Ok(mut s)) = (page_key(page), store().lock()) {
        s.pages.remove(&key);
        s.order.retain(|k| k != &key);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn gezer_media_seen(
    page_ptr: *const u8,
    page_len: usize,
    url_ptr: *const u8,
    url_len: usize,
    is_media_request: bool,
) {
    if page_ptr.is_null() || url_ptr.is_null() || page_len == 0 || url_len == 0 || url_len > 8192 {
        return;
    }
    let page = unsafe { std::slice::from_raw_parts(page_ptr, page_len) };
    let url = unsafe { std::slice::from_raw_parts(url_ptr, url_len) };
    if let (Ok(page), Ok(url)) = (std::str::from_utf8(page), std::str::from_utf8(url)) {
        record(page, url, is_media_request);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn records_media_by_extension_and_ignores_pages() {
        record("https://ornek.tr/izle#t=1", "https://cdn.ornek.tr/v/film.mp4?sig=1", false);
        record("https://ornek.tr/izle", "https://cdn.ornek.tr/app.js", false);
        record("https://ornek.tr/izle", "https://cdn.ornek.tr/v/film.mp4?sig=1", false);
        let list = for_page("https://ornek.tr/izle");
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].kind, "video");
    }
}
