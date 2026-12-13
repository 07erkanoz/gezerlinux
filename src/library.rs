use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    fs,
    io::Write,
    os::unix::fs::OpenOptionsExt,
    path::PathBuf,
    sync::{Mutex, OnceLock},
    time::{SystemTime, UNIX_EPOCH},
};
use url::Url;

fn now_epoch() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn is_web(address: &str) -> bool {
    Url::parse(address.trim())
        .is_ok_and(|u| matches!(u.scheme(), "http" | "https") && u.host().is_some())
}

fn gen_id(prefix: &str, seed: &str) -> String {
    let mut hash: u64 = 14695981039346656037;
    for b in seed.as_bytes() {
        hash ^= *b as u64;
        hash = hash.wrapping_mul(1099511628211);
    }
    hash ^= now_epoch();
    format!("{prefix}-{hash:016x}")
}

fn decode_html_entities(s: &str) -> String {
    s.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&apos;", "'")
}

pub fn pdf_output_path(title: &str) -> String {
    let home = std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let dl = if home.join("İndirilenler").is_dir() {
        home.join("İndirilenler")
    } else if home.join("Downloads").is_dir() {
        home.join("Downloads")
    } else {
        home
    };
    let clean: String = title
        .chars()
        .map(|c| {
            if c.is_alphanumeric() || c == ' ' || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect::<String>()
        .trim()
        .chars()
        .take(64)
        .collect();
    let stem = if clean.is_empty() {
        "gezer-sayfa".to_owned()
    } else {
        clean
    };
    dl.join(format!("{stem}-{}.pdf", now_epoch()))
        .to_string_lossy()
        .into_owned()
}

fn atomic_write<T: Serialize>(path: &PathBuf, value: &T) -> std::io::Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
    let res = (|| -> std::io::Result<()> {
        let mut f = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&tmp)?;
        serde_json::to_writer(&mut f, value)?;
        f.flush()?;
        f.sync_all()?;
        fs::rename(&tmp, path)
    })();
    if res.is_err() {
        let _ = fs::remove_file(&tmp);
    }
    res
}

// ── Veri modelleri (Android Gezer ile iki taraflı senkronizasyona uyumlu) ───

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Bookmark {
    pub id: String,
    pub title: String,
    pub url: String,
    #[serde(default)]
    pub folder: String,
    #[serde(rename = "updatedAt", default)]
    pub updated_at: u64,
    #[serde(default)]
    pub deleted: bool,
    /// Klasör içindeki sıra (1, 2, 3…); 0 = sırasız (eski kayıtlar, en sonda değil en başta, en yeni önce).
    #[serde(default, skip_serializing_if = "is_zero")]
    pub pos: f64,
}

fn is_zero(v: &f64) -> bool {
    *v == 0.0
}

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct HistoryEntry {
    pub url: String,
    pub title: String,
    #[serde(rename = "visitedAt", default)]
    pub visited_at: u64,
    #[serde(rename = "visitCount", default)]
    pub visit_count: u32,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct QuoteNote {
    pub id: String,
    pub url: String,
    #[serde(rename = "pageTitle")]
    pub page_title: String,
    #[serde(default)]
    pub quote: String,
    #[serde(default)]
    pub note: String,
    #[serde(default)]
    pub collection: String,
    #[serde(rename = "createdAt", default)]
    pub created_at: u64,
    #[serde(rename = "updatedAt", default)]
    pub updated_at: u64,
    #[serde(default)]
    pub deleted: bool,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Suggestion {
    pub kind: String, // "bookmark" | "history"
    pub title: String,
    pub url: String,
    /// Adres çubuğunda satır içi tamamlanacak metin (yazılanla başlar); yoksa boş.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub inline: String,
}

/// "a / b//c " → "a/b/c"
fn clean_folder(folder: &str) -> String {
    folder.split('/').map(str::trim).filter(|p| !p.is_empty()).collect::<Vec<_>>().join("/")
}

/// Klasörün sonundaki sıra numarası
fn next_pos(list: &[Bookmark], folder: &str) -> f64 {
    list.iter().filter(|b| !b.deleted && b.folder == folder).map(|b| b.pos).fold(0.0, f64::max) + 1.0
}

/// "https://www.ornek.com.tr/a" → "ornek.com.tr/a"
fn bare_address(url: &str) -> &str {
    let rest = url.split_once("://").map_or(url, |(_, r)| r);
    rest.strip_prefix("www.").unwrap_or(rest)
}

/// Yazılanla eşleşme puanı; eşleşmiyorsa None. Sitenin adının başı en güçlü eşleşmedir.
fn match_score(q: &str, url: &str, title: &str) -> Option<u32> {
    let bare = bare_address(url).to_lowercase();
    let full = url.to_lowercase();
    let title = title.to_lowercase();
    if bare.starts_with(q) || full.starts_with(q) {
        return Some(1000);
    }
    let host = bare.split('/').next().unwrap_or("");
    if host.split(['.', '-']).any(|part| part.starts_with(q)) {
        return Some(700);
    }
    if title.split(|c: char| !c.is_alphanumeric()).any(|w| w.starts_with(q)) {
        return Some(600);
    }
    if bare.contains(q) {
        return Some(300);
    }
    if title.contains(q) {
        return Some(250);
    }
    None
}

/// Android ↔ Linux iki taraflı eşitleme zarfı (yer imleri, alıntı/notlar, devam et).
#[allow(dead_code)]
#[derive(Serialize, Deserialize, Default, Clone, Debug)]
#[serde(default)]
pub struct SyncBundle {
    pub version: u32,
    #[serde(rename = "exportedAt")]
    pub exported_at: u64,
    pub bookmarks: Vec<Bookmark>,
    pub notes: Vec<QuoteNote>,
    #[serde(rename = "continueUrls")]
    pub continue_urls: Vec<String>,
}

pub struct LibraryStore {
    dir: PathBuf,
    history: OnceLock<Mutex<History>>,
    bookmarks: Mutex<Option<Vec<Bookmark>>>,
}

#[derive(Default)]
struct History {
    entries: Vec<HistoryEntry>,
    dirty: bool,
}

impl LibraryStore {
    pub fn new(dir: PathBuf) -> Self {
        Self {
            dir,
            history: OnceLock::new(),
            bookmarks: Mutex::new(None),
        }
    }

    fn bookmarks_path(&self) -> PathBuf {
        self.dir.join("bookmarks.json")
    }

    fn history_path(&self) -> PathBuf {
        self.dir.join("history.json")
    }

    fn notes_path(&self) -> PathBuf {
        self.dir.join("notes.json")
    }

    // ── Yer imleri ──────────────────────────────────────────────────────────

    /// Yer imleri bellekte tutulur: sekme değişiminde ve her tuşta diskten okunmaz.
    fn read_bookmarks_raw(&self) -> Vec<Bookmark> {
        let mut cache = self.bookmarks.lock().unwrap();
        if cache.is_none() {
            *cache = Some(
                fs::read(self.bookmarks_path())
                    .ok()
                    .and_then(|b| serde_json::from_slice::<Vec<Bookmark>>(&b).ok())
                    .unwrap_or_default(),
            );
        }
        cache.clone().unwrap_or_default()
    }

    fn write_bookmarks(&self, list: &[Bookmark]) -> std::io::Result<()> {
        let result = atomic_write(&self.bookmarks_path(), &list);
        *self.bookmarks.lock().unwrap() = Some(list.to_vec());
        result
    }

    pub fn list_bookmarks(&self) -> Vec<Bookmark> {
        let mut list: Vec<Bookmark> = self
            .read_bookmarks_raw()
            .into_iter()
            .filter(|b| !b.deleted && is_web(&b.url))
            .collect();
        list.sort_by(|a, b| a.pos.total_cmp(&b.pos).then_with(|| b.updated_at.cmp(&a.updated_at)));
        list
    }

    /// Başlığı ve klasörü değiştirir; klasör değişince yeni klasörün sonuna gider.
    pub fn update_bookmark(&self, url: &str, title: &str, folder: &str) -> bool {
        let folder = clean_folder(folder);
        let mut list = self.read_bookmarks_raw();
        let end = next_pos(&list, &folder);
        let Some(b) = list.iter_mut().find(|b| b.url == url.trim() && !b.deleted) else { return false };
        if !title.trim().is_empty() {
            b.title = title.trim().to_owned();
        }
        if b.folder != folder {
            b.folder = folder;
            b.pos = end;
        }
        b.updated_at = now_epoch();
        self.write_bookmarks(&list).is_ok()
    }

    /// Bir klasördeki yer imlerinin sırası: verilen adresler bu sırayla 1, 2, 3… olur.
    pub fn reorder_bookmarks(&self, folder: &str, urls: &[String]) -> bool {
        let folder = clean_folder(folder);
        let mut list = self.read_bookmarks_raw();
        let now = now_epoch();
        let mut changed = false;
        for (i, url) in urls.iter().enumerate() {
            if let Some(b) = list.iter_mut().find(|b| &b.url == url && !b.deleted) {
                let pos = (i + 1) as f64;
                if b.pos != pos || b.folder != folder {
                    b.pos = pos;
                    b.folder = folder.clone();
                    b.updated_at = now;
                    changed = true;
                }
            }
        }
        changed && self.write_bookmarks(&list).is_ok()
    }

    /// Klasörü (alt klasörleriyle) yeniden adlandırır ya da başka klasörün içine taşır.
    pub fn rename_folder(&self, from: &str, to: &str) -> bool {
        let (from, to) = (clean_folder(from), clean_folder(to));
        if from.is_empty() || to.is_empty() || from == to {
            return false;
        }
        let mut list = self.read_bookmarks_raw();
        let now = now_epoch();
        let mut changed = false;
        for b in list.iter_mut().filter(|b| !b.deleted) {
            if b.folder == from || b.folder.starts_with(&format!("{from}/")) {
                b.folder = format!("{to}{}", &b.folder[from.len()..]);
                b.updated_at = now;
                changed = true;
            }
        }
        changed && self.write_bookmarks(&list).is_ok()
    }

    /// Klasörü içindeki bütün yer imleriyle siler; silinen sayısını döndürür.
    pub fn delete_folder(&self, path: &str) -> usize {
        let path = clean_folder(path);
        if path.is_empty() {
            return 0;
        }
        let mut list = self.read_bookmarks_raw();
        let now = now_epoch();
        let mut n = 0;
        for b in list.iter_mut().filter(|b| !b.deleted) {
            if b.folder == path || b.folder.starts_with(&format!("{path}/")) {
                b.deleted = true;
                b.updated_at = now;
                n += 1;
            }
        }
        if n > 0 {
            let _ = self.write_bookmarks(&list);
        }
        n
    }

    pub fn is_bookmarked(&self, url: &str) -> bool {
        let url = url.trim();
        let cache = self.bookmarks.lock().unwrap();
        match cache.as_ref() {
            Some(list) => list.iter().any(|b| !b.deleted && b.url == url),
            None => {
                drop(cache);
                self.read_bookmarks_raw().iter().any(|b| !b.deleted && b.url == url)
            }
        }
    }

    pub fn toggle_bookmark(&self, title: &str, url: &str, folder: &str) -> bool {
        let url = url.trim();
        if !is_web(url) {
            return false;
        }
        let mut list = self.read_bookmarks_raw();
        let now = now_epoch();
        if let Some(existing) = list.iter_mut().find(|b| b.url == url) {
            existing.deleted = !existing.deleted;
            if !existing.deleted && !title.trim().is_empty() {
                existing.title = title.trim().to_owned();
            }
            existing.updated_at = now;
            let active = !existing.deleted;
            let _ = self.write_bookmarks(&list);
            return active;
        }
        let clean_title = if title.trim().is_empty() {
            url.to_owned()
        } else {
            title.trim().to_owned()
        };
        list.push(Bookmark {
            id: gen_id("bm", url),
            title: clean_title,
            url: url.to_owned(),
            folder: folder.trim().to_owned(),
            updated_at: now,
            deleted: false,
            pos: next_pos(&list, folder.trim()),
        });
        let _ = self.write_bookmarks(&list);
        true
    }

    pub fn remove_bookmark(&self, url: &str) -> bool {
        let url = url.trim();
        let mut list = self.read_bookmarks_raw();
        let mut changed = false;
        let now = now_epoch();
        for b in &mut list {
            if b.url == url && !b.deleted {
                b.deleted = true;
                b.updated_at = now;
                changed = true;
            }
        }
        if changed {
            let _ = self.write_bookmarks(&list);
        }
        changed
    }

    /// Başka bir tarayıcıdan okunan yer imlerini ekler (aynı adres varsa atlar).
    pub fn import_entries(&self, entries: &[(String, String, String)]) -> usize {
        let mut list = self.read_bookmarks_raw();
        let mut existing: std::collections::HashSet<String> =
            list.iter().filter(|b| !b.deleted).map(|b| b.url.clone()).collect();
        let now = now_epoch();
        let mut added = 0usize;
        for (title, url, folder) in entries {
            if !is_web(url) || !existing.insert(url.clone()) {
                continue;
            }
            // Daha önce silinmiş aynı adres varsa onu canlandır; yoksa yenisini ekle.
            if let Some(old) = list.iter_mut().find(|b| b.deleted && &b.url == url) {
                old.deleted = false;
                old.title = title.clone();
                old.folder = folder.clone();
                old.updated_at = now;
            } else {
                let pos = next_pos(&list, folder);
                list.push(Bookmark {
                    id: gen_id("bm", url),
                    title: title.clone(),
                    url: url.clone(),
                    folder: folder.clone(),
                    updated_at: now,
                    deleted: false,
                    pos,
                });
            }
            added += 1;
        }
        if added > 0 {
            let _ = self.write_bookmarks(&list);
        }
        added
    }

    /// Chrome / Opera / Firefox Netscape bookmarks.html içe aktarma.
    pub fn import_bookmarks_html(&self, html: &str) -> usize {
        let mut list = self.read_bookmarks_raw();
        let mut existing: std::collections::HashSet<String> = list
            .iter()
            .filter(|b| !b.deleted)
            .map(|b| b.url.clone())
            .collect();
        let now = now_epoch();
        let mut added = 0usize;
        let mut current_folder = String::new();

        for line in html.lines() {
            let trimmed = line.trim();
            let lower = trimmed.to_ascii_lowercase();
            if let Some(h3_start) = lower.find("<h3") {
                if let Some(gt) = trimmed[h3_start..].find('>') {
                    let rest = &trimmed[h3_start + gt + 1..];
                    if let Some(end) = rest.to_ascii_lowercase().find("</h3>") {
                        current_folder = decode_html_entities(rest[..end].trim());
                    }
                }
            }
            if let Some(a_start) = lower.find("<a ") {
                let tag_slice = &trimmed[a_start..];
                let tag_lower = tag_slice.to_ascii_lowercase();
                if let Some(href_pos) = tag_lower.find("href=\"") {
                    let after_href = &tag_slice[href_pos + 6..];
                    if let Some(q_end) = after_href.find('"') {
                        let url = decode_html_entities(after_href[..q_end].trim());
                        if is_web(&url) && existing.insert(url.clone()) {
                            let title = tag_slice
                                .find('>')
                                .and_then(|gt| {
                                    let body = &tag_slice[gt + 1..];
                                    body.to_ascii_lowercase()
                                        .find("</a>")
                                        .map(|e| decode_html_entities(body[..e].trim()))
                                })
                                .filter(|t| !t.is_empty())
                                .unwrap_or_else(|| url.clone());
                            let pos = next_pos(&list, &current_folder);
                            list.push(Bookmark {
                                id: gen_id("bm", &url),
                                title,
                                url,
                                folder: current_folder.clone(),
                                updated_at: now,
                                deleted: false,
                                pos,
                            });
                            added += 1;
                        }
                    }
                }
            }
        }
        if added > 0 {
            let _ = self.write_bookmarks(&list);
        }
        added
    }

    // ── Geçmiş ──────────────────────────────────────────────────────────────

    fn history(&self) -> &Mutex<History> {
        self.history.get_or_init(|| {
            let mut entries: Vec<HistoryEntry> = fs::read(self.history_path())
                .ok()
                .and_then(|bytes| serde_json::from_slice(&bytes).ok())
                .unwrap_or_default();
            entries.sort_by(|a, b| b.visited_at.cmp(&a.visited_at));
            Mutex::new(History {
                entries,
                ..History::default()
            })
        })
    }

    pub fn list_history(&self, query: &str, limit: usize) -> Vec<HistoryEntry> {
        let q = query.trim().to_lowercase();
        let history = self.history().lock().unwrap();
        history
            .entries
            .iter()
            .filter(|h| {
                q.is_empty()
                    || h.title.to_lowercase().contains(&q)
                    || h.url.to_lowercase().contains(&q)
            })
            .take(limit)
            .cloned()
            .collect()
    }

    pub fn record_visit(&self, url: &str, title: &str) {
        let url = url.trim();
        if !is_web(url) {
            return;
        }
        let clean_title = if title.trim().is_empty() {
            url
        } else {
            title.trim()
        };
        let mut history = self.history().lock().unwrap();
        let visit_count = history
            .entries
            .iter()
            .position(|h| h.url == url)
            .map(|index| history.entries.remove(index).visit_count.saturating_add(1))
            .unwrap_or(1);
        history.entries.insert(
            0,
            HistoryEntry {
                url: url.to_owned(),
                title: clean_title.to_owned(),
                visited_at: now_epoch(),
                visit_count,
            },
        );
        history.entries.truncate(2000);
        history.dirty = true;
    }

    pub fn flush_history(&self) -> bool {
        let Some(history) = self.history.get() else {
            return true;
        };
        let mut history = history.lock().unwrap();
        if history.dirty && atomic_write(&self.history_path(), &history.entries).is_err() {
            return false;
        }
        history.dirty = false;
        true
    }

    pub fn clear_history(&self) -> bool {
        let mut history = self.history().lock().unwrap();
        if atomic_write(&self.history_path(), &Vec::<HistoryEntry>::new()).is_err() {
            return false;
        }
        *history = History::default();
        true
    }

    // ── Alıntılar & Sayfa Notları ───────────────────────────────────────────

    fn read_notes_raw(&self) -> Vec<QuoteNote> {
        fs::read(self.notes_path())
            .ok()
            .and_then(|b| serde_json::from_slice::<Vec<QuoteNote>>(&b).ok())
            .unwrap_or_default()
    }

    pub fn list_notes(&self, query: &str) -> Vec<QuoteNote> {
        let q = query.trim().to_lowercase();
        let mut list: Vec<QuoteNote> = self
            .read_notes_raw()
            .into_iter()
            .filter(|n| !n.deleted)
            .filter(|n| {
                q.is_empty()
                    || n.quote.to_lowercase().contains(&q)
                    || n.note.to_lowercase().contains(&q)
                    || n.page_title.to_lowercase().contains(&q)
                    || n.collection.to_lowercase().contains(&q)
                    || n.url.to_lowercase().contains(&q)
            })
            .collect();
        list.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        list
    }

    pub fn add_note(
        &self,
        url: &str,
        page_title: &str,
        quote: &str,
        note: &str,
        collection: &str,
    ) -> bool {
        let url = url.trim();
        let quote = quote.trim();
        let note = note.trim();
        if !is_web(url) || (quote.is_empty() && note.is_empty()) {
            return false;
        }
        let mut list = self.read_notes_raw();
        let now = now_epoch();
        let title = if page_title.trim().is_empty() {
            url.to_owned()
        } else {
            page_title.trim().to_owned()
        };
        list.push(QuoteNote {
            id: gen_id("qn", &format!("{url}|{quote}|{note}")),
            url: url.to_owned(),
            page_title: title,
            quote: quote.to_owned(),
            note: note.to_owned(),
            collection: collection.trim().to_owned(),
            created_at: now,
            updated_at: now,
            deleted: false,
        });
        atomic_write(&self.notes_path(), &list).is_ok()
    }

    pub fn delete_note(&self, id: &str) -> bool {
        let mut list = self.read_notes_raw();
        let mut changed = false;
        let now = now_epoch();
        for n in &mut list {
            if n.id == id && !n.deleted {
                n.deleted = true;
                n.updated_at = now;
                changed = true;
            }
        }
        if changed {
            let _ = atomic_write(&self.notes_path(), &list);
        }
        changed
    }

    // ── Akıllı adres çubuğu önerileri ───────────────────────────────────────

    pub fn suggest(&self, query: &str, limit: usize) -> Vec<Suggestion> {
        let q = query.trim().to_lowercase();
        if q.is_empty() {
            return Vec::new();
        }
        let now = now_epoch();
        // url → (puan, öneri)
        let mut best: HashMap<String, (u32, Suggestion)> = HashMap::new();
        let mut offer = |score: u32, kind: &str, title: &str, url: &str| {
            let entry = best.entry(url.to_string()).or_insert((0, Suggestion {
                kind: kind.into(),
                title: title.into(),
                url: url.into(),
                inline: String::new(),
            }));
            if score > entry.0 {
                entry.0 = score;
                if kind == "bookmark" {
                    entry.1.kind = "bookmark".into();
                }
                if !title.is_empty() && kind == "bookmark" {
                    entry.1.title = title.into();
                }
            }
        };
        for b in self.list_bookmarks() {
            if let Some(m) = match_score(&q, &b.url, &b.title) {
                offer(m + 150, "bookmark", &b.title, &b.url);
            }
        }
        {
            let history = self.history().lock().unwrap();
            for h in &history.entries {
                if let Some(m) = match_score(&q, &h.url, &h.title) {
                    let age = now.saturating_sub(h.visited_at);
                    let fresh = if age < 86_400 { 80 } else if age < 7 * 86_400 { 40 } else { 0 };
                    // Kök sayfalar (ornek.com/) derin sayfalardan önce gelir.
                    let root = if bare_address(&h.url).trim_end_matches('/').contains('/') { 0 } else { 60 };
                    offer(m + h.visit_count.min(40) * 10 + fresh + root, "history", &h.title, &h.url);
                }
            }
        }
        let mut out: Vec<(u32, Suggestion)> = best.into_values().collect();
        out.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.url.len().cmp(&b.1.url.len())));
        let mut out: Vec<Suggestion> = out.into_iter().take(limit).map(|(_, s)| s).collect();
        // Satır içi tamamlama: en iyi öneri yazılanla başlıyorsa sitenin adına (ilk "/"ye) kadar tamamla.
        if let Some(first) = out.first_mut() {
            let bare = bare_address(&first.url);
            if bare.to_lowercase().starts_with(&q) {
                let host_end = bare.find('/').unwrap_or(bare.len());
                let end = if q.len() >= host_end { bare.trim_end_matches('/').len() } else { host_end };
                if end > q.len() && bare.is_char_boundary(end) {
                    first.inline = bare[..end].to_string();
                }
            }
        }
        out
    }

    // ── İki taraflı senkronizasyon birleştirme (LWW - Last Write Wins) ──────

    #[allow(dead_code)]
    pub fn export_sync(&self, continue_urls: Vec<String>) -> SyncBundle {
        SyncBundle {
            version: 1,
            exported_at: now_epoch(),
            bookmarks: self.read_bookmarks_raw(),
            notes: self.read_notes_raw(),
            continue_urls: continue_urls.into_iter().filter(|u| is_web(u)).collect(),
        }
    }

    #[allow(dead_code)]
    pub fn merge_sync(&self, remote: SyncBundle) -> bool {
        // Yer imleri birleştirme (url bazlı LWW)
        let mut bm_map: HashMap<String, Bookmark> = self
            .read_bookmarks_raw()
            .into_iter()
            .map(|b| (b.url.clone(), b))
            .collect();
        for rb in remote.bookmarks {
            if !is_web(&rb.url) {
                continue;
            }
            match bm_map.get(&rb.url) {
                // Yeni olan kazanır; aynı saniyedeyse silme kazanır (cihazlar aynı sonuca varsın).
                Some(local) if (local.updated_at, local.deleted) >= (rb.updated_at, rb.deleted) => {}
                _ => {
                    bm_map.insert(rb.url.clone(), rb);
                }
            }
        }
        let merged_bm: Vec<Bookmark> = bm_map.into_values().collect();
        let _ = self.write_bookmarks(&merged_bm);

        // Alıntılar & notlar birleştirme (id bazlı LWW)
        let mut note_map: HashMap<String, QuoteNote> = self
            .read_notes_raw()
            .into_iter()
            .map(|n| (n.id.clone(), n))
            .collect();
        for rn in remote.notes {
            if !is_web(&rn.url) {
                continue;
            }
            match note_map.get(&rn.id) {
                Some(local) if (local.updated_at, local.deleted) >= (rn.updated_at, rn.deleted) => {}
                _ => {
                    note_map.insert(rn.id.clone(), rn);
                }
            }
        }
        let merged_notes: Vec<QuoteNote> = note_map.into_values().collect();
        atomic_write(&self.notes_path(), &merged_notes).is_ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_lib(name: &str) -> LibraryStore {
        let dir =
            std::env::temp_dir().join(format!("gezer-lib-test-{}-{}", name, std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        LibraryStore::new(dir)
    }

    #[test]
    fn bookmarks_reorder_move_and_folders() {
        let lib = temp_lib("folders");
        for (t, u) in [("A", "https://a.tr/"), ("B", "https://b.tr/"), ("C", "https://c.tr/")] {
            lib.toggle_bookmark(t, u, "");
        }
        let order = |lib: &LibraryStore| lib.list_bookmarks().iter().map(|b| b.title.clone()).collect::<Vec<_>>();
        assert_eq!(order(&lib), ["A", "B", "C"], "yeni yer imi sona eklenir");
        assert!(lib.reorder_bookmarks("", &["https://c.tr/".into(), "https://a.tr/".into(), "https://b.tr/".into()]));
        assert_eq!(order(&lib), ["C", "A", "B"]);
        assert!(lib.update_bookmark("https://a.tr/", "A2", " Hukuk / İş "));
        assert_eq!(lib.list_bookmarks().iter().find(|b| b.url == "https://a.tr/").unwrap().folder, "Hukuk/İş");
        assert!(lib.rename_folder("Hukuk", "Avukatlık"));
        assert_eq!(lib.list_bookmarks().iter().find(|b| b.title == "A2").unwrap().folder, "Avukatlık/İş");
        assert_eq!(lib.delete_folder("Avukatlık"), 1);
        assert_eq!(order(&lib), ["C", "B"]);
    }

    #[test]
    fn suggestions_rank_site_prefix_and_complete_inline() {
        let lib = temp_lib("suggest");
        lib.record_visit("https://www.youtube.com/watch?v=1", "Müzik");
        lib.record_visit("https://www.youtube.com/", "YouTube");
        lib.record_visit("https://haber.ornek.tr/youtube-yeni", "YouTube'da yeni");
        let s = lib.suggest("you", 5);
        assert_eq!(s[0].url, "https://www.youtube.com/", "kök sayfa ve site başı önce");
        assert_eq!(s[0].inline, "youtube.com");
        assert_eq!(s.len(), 3);
        assert!(lib.suggest("ornek", 5)[0].inline.starts_with("haber") == false);
        assert_eq!(lib.suggest("haber.ornek.tr/y", 5)[0].inline, "haber.ornek.tr/youtube-yeni");
    }

    #[test]
    fn bookmarks_history_notes_and_sync_merge() {
        let lib = temp_lib("full");
        assert!(lib.toggle_bookmark("AvukatOS", "https://avukatos.com.tr/", "İş"));
        assert!(lib.is_bookmarked("https://avukatos.com.tr/"));
        lib.record_visit("https://avukat.uyap.gov.tr/", "UYAP Avukat Portal");
        assert_eq!(lib.suggest("avukat", 5).len(), 2);
        assert!(lib.flush_history());
        let reloaded = LibraryStore::new(lib.dir.clone());
        assert_eq!(reloaded.list_history("avukat", 5).len(), 1);
        assert!(lib.clear_history());
        assert!(lib.flush_history());
        assert!(
            LibraryStore::new(lib.dir.clone())
                .list_history("", 5)
                .is_empty()
        );

        assert!(lib.add_note(
            "https://avukat.uyap.gov.tr/dava",
            "UYAP Dava Dosyası",
            "Bilirkişi raporu 15 gün içinde sunulacaktır.",
            "Süreyi takvime ekle",
            "2026/145 E."
        ));
        let notes = lib.list_notes("bilirkişi");
        assert_eq!(notes.len(), 1);
        assert_eq!(notes[0].page_title, "UYAP Dava Dosyası");
        assert_eq!(notes[0].collection, "2026/145 E.");
        assert!(notes[0].created_at > 0);

        let imported = lib.import_bookmarks_html(
            "<DT><H3>Hukuk</H3><DL><DT><A HREF=\"https://mevzuat.gov.tr/\">Mevzuat</A></DL>",
        );
        assert_eq!(imported, 1);
        assert!(lib.is_bookmarked("https://mevzuat.gov.tr/"));

        let bundle = lib.export_sync(vec!["https://avukatos.com.tr/".into()]);
        let lib2 = temp_lib("remote");
        assert!(lib2.merge_sync(bundle));
        assert!(lib2.is_bookmarked("https://avukatos.com.tr/"));
        assert_eq!(lib2.list_notes("").len(), 1);

        let _ = fs::remove_dir_all(&lib.dir);
        let _ = fs::remove_dir_all(&lib2.dir);
    }
}
