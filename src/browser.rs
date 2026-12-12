use crate::{
    adblock::AdblockEngine,
    ipc,
    library::{LibraryStore, pdf_output_path},
    permissions::PermissionStore,
    vault::VaultStore,
};
use cxx_qt_lib::QString;
use serde::{Deserialize, Serialize};
use std::{
    collections::HashSet,
    env, fs,
    io::Write,
    path::PathBuf,
    pin::Pin,
    process::Command,
    sync::{Mutex, OnceLock},
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use url::{Url, form_urlencoded};

#[cxx_qt::bridge]
mod ffi {
    unsafe extern "C++" {
        include!("QtWebEngineQuick/qtwebenginequickglobal.h");
        #[namespace = "QtWebEngineQuick"]
        fn initialize();
    }

    unsafe extern "C++" {
        include!("adblock_interceptor.h");
        type QQuickWebEngineProfile;

        #[namespace = "GezerBridge"]
        #[rust_name = "attach_adblock_cpp"]
        unsafe fn attachAdblock(profile: *mut QQuickWebEngineProfile);
    }

    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        type Browser = super::BrowserState;

        #[qinvokable]
        fn destination(self: &Browser, text: &QString) -> QString;
        #[qinvokable]
        fn restore(self: &Browser) -> QString;
        #[qinvokable]
        fn save(self: Pin<&mut Browser>, json: &QString) -> bool;
        #[qinvokable]
        fn logo(self: &Browser) -> QString;
        #[qinvokable]
        fn wallpaper(self: &Browser) -> QString;
        #[qinvokable]
        fn smart_scroll_script(self: &Browser) -> QString;
        #[qinvokable]
        fn autofill_script(self: &Browser) -> QString;
        #[qinvokable]
        fn avukatos_bridge_script(self: &Browser) -> QString;
        #[qinvokable]
        fn reader_script(self: &Browser) -> QString;
        #[qinvokable]
        fn bundled_extension_dirs(self: &Browser) -> QString;

        // Reklam engelleyici
        #[qinvokable]
        unsafe fn attach_adblock(self: &Browser, profile: *mut QQuickWebEngineProfile);
        #[qinvokable]
        fn adblock_is_site_allowed(self: &Browser, url: &QString) -> bool;
        #[qinvokable]
        fn adblock_set_site_allowed(self: Pin<&mut Browser>, url: &QString, allowed: bool);
        #[qinvokable]
        fn adblock_blocked_count(self: &Browser) -> i64;
        #[qinvokable]
        fn adblock_rule_count(self: &Browser) -> i64;

        // Site izinleri & Masaüstü bildirimleri
        #[qinvokable]
        fn permission_get(self: &Browser, url: &QString, kind: &QString) -> QString;
        #[qinvokable]
        fn permission_set(
            self: Pin<&mut Browser>,
            url: &QString,
            kind: &QString,
            decision: &QString,
        ) -> bool;
        #[qinvokable]
        fn permissions_for_origin(self: &Browser, url: &QString) -> QString;
        #[qinvokable]
        fn desktop_notify(
            self: &Browser,
            title: &QString,
            body: &QString,
            urgency: &QString,
        ) -> bool;

        // AvukatOS hatırlatma & takvim (.ics)
        #[qinvokable]
        fn avukatos_schedule_reminder(
            self: &Browser,
            id: &QString,
            epoch_ms: i64,
            title: &QString,
            body: &QString,
        ) -> bool;
        #[qinvokable]
        fn avukatos_cancel_reminder(self: &Browser, id: &QString);
        #[qinvokable]
        fn avukatos_export_ics(
            self: &Browser,
            title: &QString,
            start_ms: i64,
            end_ms: i64,
            location: &QString,
            description: &QString,
        ) -> bool;

        // Şifre kasası
        #[qinvokable]
        fn vault_for_origin(self: &Browser, url: &QString) -> QString;
        #[qinvokable]
        fn vault_list_all(self: &Browser) -> QString;
        #[qinvokable]
        fn vault_prompt_action(
            self: &Browser,
            url: &QString,
            username: &QString,
            password: &QString,
        ) -> QString;
        #[qinvokable]
        fn vault_save(
            self: Pin<&mut Browser>,
            url: &QString,
            username: &QString,
            password: &QString,
            auto_login: bool,
        ) -> bool;
        #[qinvokable]
        fn vault_set_auto_login(self: Pin<&mut Browser>, id: &QString, enabled: bool) -> bool;
        #[qinvokable]
        fn vault_delete(self: Pin<&mut Browser>, id: &QString) -> bool;
        #[qinvokable]
        fn vault_never_save(self: Pin<&mut Browser>, url: &QString) -> bool;

        // Yer imleri, geçmiş, alıntı/notlar, öneriler
        #[qinvokable]
        fn bookmarks_list(self: &Browser) -> QString;
        #[qinvokable]
        fn bookmark_is_saved(self: &Browser, url: &QString) -> bool;
        #[qinvokable]
        fn bookmark_toggle(
            self: Pin<&mut Browser>,
            title: &QString,
            url: &QString,
            folder: &QString,
        ) -> bool;
        #[qinvokable]
        fn bookmark_remove(self: Pin<&mut Browser>, url: &QString) -> bool;
        #[qinvokable]
        fn bookmarks_import_file(self: Pin<&mut Browser>, file_url: &QString) -> i32;
        #[qinvokable]
        fn history_list(self: &Browser, query: &QString) -> QString;
        #[qinvokable]
        fn history_record(self: Pin<&mut Browser>, url: &QString, title: &QString);
        #[qinvokable]
        fn history_clear(self: Pin<&mut Browser>) -> bool;
        #[qinvokable]
        fn notes_list(self: &Browser, query: &QString) -> QString;
        #[qinvokable]
        fn note_add(
            self: Pin<&mut Browser>,
            url: &QString,
            page_title: &QString,
            quote: &QString,
            note: &QString,
            collection: &QString,
        ) -> bool;
        #[qinvokable]
        fn note_delete(self: Pin<&mut Browser>, id: &QString) -> bool;
        #[qinvokable]
        fn suggest(self: &Browser, query: &QString) -> QString;

        // PDF & Sistem yardımcıları & IPC
        #[qinvokable]
        fn pdf_path_for(self: &Browser, title: &QString) -> QString;
        #[qinvokable]
        fn open_external_path(self: &Browser, path: &QString) -> bool;
        #[qinvokable]
        fn poll_incoming_url(self: &Browser) -> QString;
        #[qinvokable]
        fn initial_page(self: &Browser) -> QString;
        #[qinvokable]
        fn smoke_test(self: &Browser) -> bool;
    }
}

pub(crate) fn initialize() {
    ffi::initialize();
}

#[derive(Default)]
pub struct BrowserState;

#[derive(Serialize, Deserialize, Default)]
#[serde(default)]
struct Session {
    dark: bool,
    #[serde(rename = "panelOpen")]
    panel_open: Option<bool>,
    current: usize,
    #[serde(rename = "pinnedCount")]
    pinned_count: usize,
    #[serde(rename = "activeSpace")]
    active_space: String,
    #[serde(rename = "tabSpaces")]
    tab_spaces: Vec<String>,
    spaces: Vec<String>,
    urls: Vec<String>,
    split: Option<[usize; 2]>,
    workspaces: Vec<Workspace>,
    shortcuts: Vec<Shortcut>,
}

#[derive(Serialize, Deserialize)]
struct Shortcut {
    name: String,
    address: String,
}

#[derive(Serialize, Deserialize)]
struct Workspace {
    name: String,
    left: String,
    right: String,
}

fn is_web(address: &str) -> bool {
    Url::parse(address)
        .is_ok_and(|url| matches!(url.scheme(), "http" | "https") && url.host().is_some())
}

fn host_of(address: &str) -> String {
    Url::parse(address.trim())
        .ok()
        .and_then(|u| u.host_str().map(str::to_owned))
        .unwrap_or_default()
}

fn destination(input: &str) -> String {
    let text = input.trim();
    if text.is_empty() {
        return String::new();
    }
    if is_web(text) {
        return text.to_owned();
    }
    let host = text.split('/').next().unwrap_or_default();
    let address = format!("https://{text}");
    if !text.chars().any(char::is_whitespace)
        && (host.contains('.') || host == "localhost" || host.starts_with("localhost:"))
        && is_web(&address)
    {
        return address;
    }
    let query: String = form_urlencoded::byte_serialize(text.as_bytes()).collect();
    format!("https://www.google.com/search?q={query}")
}

impl Session {
    fn clean(mut self) -> Self {
        self.urls.truncate(100);
        for url in &mut self.urls {
            if !is_web(url) {
                url.clear();
            }
        }
        self.pinned_count = self.pinned_count.min(self.urls.len());
        self.current = self.current.min(self.urls.len().saturating_sub(1));
        self.split = self.split.filter(|[left, right]| {
            left != right && *left < self.urls.len() && *right < self.urls.len()
        });
        self.workspaces.retain(|space| {
            !space.name.trim().is_empty() && is_web(&space.left) && is_web(&space.right)
        });
        self.workspaces.truncate(50);
        self.shortcuts
            .retain(|shortcut| !shortcut.name.trim().is_empty() && is_web(&shortcut.address));
        self.shortcuts.truncate(12);
        if self.spaces.is_empty() {
            self.spaces = vec!["Genel".into(), "Hukuk".into()];
        }
        if self.active_space.is_empty() || !self.spaces.contains(&self.active_space) {
            self.active_space = self.spaces[0].clone();
        }
        self.tab_spaces.resize(self.urls.len(), self.active_space.clone());
        self
    }
}

fn config_base() -> Option<PathBuf> {
    let base = env::var_os("XDG_CONFIG_HOME")
        .filter(|path| !path.is_empty())
        .map(PathBuf::from)
        .filter(|path| path.is_absolute());
    base.or_else(|| env::var_os("HOME").map(|home| PathBuf::from(home).join(".config")))
}

fn config_dir() -> Option<PathBuf> {
    Some(config_base()?.join("gezer"))
}

fn session_path() -> Option<PathBuf> {
    Some(config_dir()?.join("session.json"))
}

fn vault_store() -> Option<VaultStore> {
    Some(VaultStore::new(config_dir()?))
}

fn library_store() -> Option<LibraryStore> {
    Some(LibraryStore::new(config_dir()?))
}

fn permission_store() -> Option<PermissionStore> {
    Some(PermissionStore::new(config_dir()?))
}

fn send_desktop_notification(title: &str, body: &str, urgency: &str) -> bool {
    let urg = match urgency {
        "low" | "normal" | "critical" => urgency,
        _ => "normal",
    };
    Command::new("notify-send")
        .args(["-a", "Gezer", "-i", "gezer", "-u", urg, "--", title, body])
        .spawn()
        .is_ok()
}

static ACTIVE_REMINDERS: OnceLock<Mutex<HashSet<String>>> = OnceLock::new();

fn reminder_set() -> &'static Mutex<HashSet<String>> {
    ACTIVE_REMINDERS.get_or_init(|| Mutex::new(HashSet::new()))
}

fn format_ics_utc(ms: i64) -> String {
    // Basit epoch-ms -> YYYYMMDDTHHMMSSZ
    let secs = (ms / 1000).max(0) as u64;
    let days = secs / 86_400;
    let rem = secs % 86_400;
    let hour = rem / 3600;
    let min = (rem % 3600) / 60;
    let sec = rem % 60;
    // Howard Hinnant civil_from_days
    let z = days as i64 + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe as i64 + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = if m <= 2 { y + 1 } else { y };
    format!("{year:04}{m:02}{d:02}T{hour:02}{min:02}{sec:02}Z")
}

fn discover_extensions() -> Vec<String> {
    let mut roots: Vec<PathBuf> = Vec::new();
    if let Ok(exe) = env::current_exe() {
        if let Some(dir) = exe.parent() {
            roots.push(dir.join("extensions"));
        }
    }
    roots.push(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("extensions"));
    roots.push(PathBuf::from("/usr/share/gezer/extensions"));
    if let Some(cfg) = config_dir() {
        roots.push(cfg.join("extensions"));
    }

    let mut seen_names = HashSet::new();
    let mut found = Vec::new();
    for root in roots {
        let Ok(entries) = fs::read_dir(&root) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_dir() && path.join("manifest.json").is_file() {
                if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
                    if seen_names.insert(name.to_owned()) {
                        if let Some(full) = path.to_str() {
                            found.push(full.to_owned());
                        }
                    }
                }
            }
        }
    }
    found
}

fn detect_wallpaper() -> String {
    let candidates = [
        "/usr/share/wallpapers/LifeOS-Ortakoy/contents/images/3840x1867.jpg",
        "/usr/share/wallpapers/Next/contents/images/3840x2160.png",
    ];
    for path in candidates {
        if PathBuf::from(path).is_file() {
            return format!("file://{path}");
        }
    }
    if let Some(base) = config_base() {
        let plasma = base.join("plasma-org.kde.plasma.desktop-appletsrc");
        if let Ok(content) = fs::read_to_string(plasma) {
            for line in content.lines() {
                if let Some(rest) = line.strip_prefix("Image=") {
                    let trimmed = rest.trim();
                    let raw = trimmed.strip_prefix("file://").unwrap_or(trimmed);
                    let p = PathBuf::from(raw);
                    if p.is_file() {
                        return format!("file://{raw}");
                    }
                }
            }
        }
    }
    String::new()
}

impl ffi::Browser {
    fn destination(&self, text: &QString) -> QString {
        QString::from(destination(&text.to_string()).as_str())
    }

    fn restore(&self) -> QString {
        let state = session_path()
            .and_then(|path| fs::read(path).ok())
            .and_then(|bytes| serde_json::from_slice::<Session>(&bytes).ok())
            .unwrap_or_default()
            .clean();
        QString::from(serde_json::to_string(&state).unwrap_or_default().as_str())
    }

    fn save(self: Pin<&mut Self>, json: &QString) -> bool {
        let Some(path) = session_path() else {
            return false;
        };
        let Ok(state) = serde_json::from_str::<Session>(&json.to_string()) else {
            return false;
        };
        let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
        let result = (|| -> std::io::Result<()> {
            use std::os::unix::fs::OpenOptionsExt;
            fs::create_dir_all(path.parent().expect("configuration directory"))?;
            let mut file = fs::OpenOptions::new()
                .write(true)
                .create(true)
                .truncate(true)
                .mode(0o600)
                .open(&tmp)?;
            serde_json::to_writer(&mut file, &state.clean())?;
            file.flush()?;
            file.sync_all()?;
            fs::rename(&tmp, &path)
        })();
        if result.is_err() {
            let _ = fs::remove_file(tmp);
        }
        result.is_ok()
    }

    fn logo(&self) -> QString {
        let encoded: String = percent_encoding::utf8_percent_encode(
            include_str!("../gezer.svg"),
            percent_encoding::NON_ALPHANUMERIC,
        )
        .collect();
        QString::from(format!("data:image/svg+xml,{encoded}").as_str())
    }

    fn wallpaper(&self) -> QString {
        QString::from(detect_wallpaper().as_str())
    }

    fn smart_scroll_script(&self) -> QString {
        QString::from(include_str!("scripts/smart_scroll.js"))
    }

    fn autofill_script(&self) -> QString {
        QString::from(include_str!("scripts/autofill.js"))
    }

    fn avukatos_bridge_script(&self) -> QString {
        QString::from(include_str!("scripts/avukatos_bridge.js"))
    }

    fn reader_script(&self) -> QString {
        QString::from(include_str!("scripts/reader.js"))
    }

    fn bundled_extension_dirs(&self) -> QString {
        let dirs = discover_extensions();
        QString::from(serde_json::to_string(&dirs).unwrap_or_else(|_| "[]".into()).as_str())
    }

    unsafe fn attach_adblock(&self, profile: *mut ffi::QQuickWebEngineProfile) {
        let _ = AdblockEngine::global();
        if !profile.is_null() {
            unsafe { ffi::attach_adblock_cpp(profile) };
        }
    }

    fn adblock_is_site_allowed(&self, url: &QString) -> bool {
        let h = host_of(&url.to_string());
        if h.is_empty() {
            return false;
        }
        AdblockEngine::global().is_site_allowed(&h)
    }

    fn adblock_set_site_allowed(self: Pin<&mut Self>, url: &QString, allowed: bool) {
        let h = host_of(&url.to_string());
        if !h.is_empty() {
            AdblockEngine::global().set_site_allowed(&h, allowed);
        }
    }

    fn adblock_blocked_count(&self) -> i64 {
        AdblockEngine::global().blocked_count() as i64
    }

    fn adblock_rule_count(&self) -> i64 {
        AdblockEngine::global().rule_count() as i64
    }

    fn permission_get(&self, url: &QString, kind: &QString) -> QString {
        let d = permission_store()
            .map(|p| p.get(&url.to_string(), &kind.to_string()))
            .unwrap_or_else(|| "ask".into());
        QString::from(d.as_str())
    }

    fn permission_set(
        self: Pin<&mut Self>,
        url: &QString,
        kind: &QString,
        decision: &QString,
    ) -> bool {
        permission_store().is_some_and(|p| {
            p.set(&url.to_string(), &kind.to_string(), &decision.to_string())
        })
    }

    fn permissions_for_origin(&self, url: &QString) -> QString {
        let map = permission_store()
            .map(|p| p.for_origin(&url.to_string()))
            .unwrap_or_default();
        QString::from(serde_json::to_string(&map).unwrap_or_else(|_| "{}".into()).as_str())
    }

    fn desktop_notify(&self, title: &QString, body: &QString, urgency: &QString) -> bool {
        send_desktop_notification(&title.to_string(), &body.to_string(), &urgency.to_string())
    }

    fn avukatos_schedule_reminder(
        &self,
        id: &QString,
        epoch_ms: i64,
        title: &QString,
        body: &QString,
    ) -> bool {
        let now_ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        if epoch_ms <= now_ms {
            return false;
        }
        let delay_ms = (epoch_ms - now_ms).min(7 * 24 * 3600 * 1000) as u64;
        let rid = id.to_string();
        let t = title.to_string();
        let b = body.to_string();
        if let Ok(mut set) = reminder_set().lock() {
            set.insert(rid.clone());
        }
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(delay_ms));
            let active = reminder_set()
                .lock()
                .map(|mut set| set.remove(&rid))
                .unwrap_or(false);
            if active {
                send_desktop_notification(&t, &b, "critical");
            }
        });
        true
    }

    fn avukatos_cancel_reminder(&self, id: &QString) {
        if let Ok(mut set) = reminder_set().lock() {
            set.remove(&id.to_string());
        }
    }

    fn avukatos_export_ics(
        &self,
        title: &QString,
        start_ms: i64,
        end_ms: i64,
        location: &QString,
        description: &QString,
    ) -> bool {
        let dt_start = format_ics_utc(start_ms);
        let dt_end = format_ics_utc(if end_ms > start_ms { end_ms } else { start_ms + 3_600_000 });
        let content = format!(
            "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//LifeOS//Gezer//TR\r\nBEGIN:VEVENT\r\nDTSTART:{dt_start}\r\nDTEND:{dt_end}\r\nSUMMARY:{}\r\nLOCATION:{}\r\nDESCRIPTION:{}\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n",
            title.to_string().replace('\n', " "),
            location.to_string().replace('\n', " "),
            description.to_string().replace('\n', "\\n"),
        );
        let path = env::temp_dir().join(format!("gezer-takvim-{start_ms}.ics"));
        if fs::write(&path, content).is_err() {
            return false;
        }
        Command::new("xdg-open").arg(&path).spawn().is_ok()
    }

    fn vault_for_origin(&self, url: &QString) -> QString {
        let list = vault_store()
            .map(|s| s.for_origin(&url.to_string()))
            .unwrap_or_default();
        QString::from(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn vault_list_all(&self) -> QString {
        let list = vault_store().map(|s| s.list_meta()).unwrap_or_default();
        QString::from(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn vault_prompt_action(
        &self,
        url: &QString,
        username: &QString,
        password: &QString,
    ) -> QString {
        let action = vault_store()
            .map(|s| {
                s.prompt_action(
                    &url.to_string(),
                    &username.to_string(),
                    &password.to_string(),
                )
            })
            .unwrap_or("none");
        QString::from(action)
    }

    fn vault_save(
        self: Pin<&mut Self>,
        url: &QString,
        username: &QString,
        password: &QString,
        auto_login: bool,
    ) -> bool {
        vault_store().is_some_and(|s| {
            s.save(
                &url.to_string(),
                &username.to_string(),
                &password.to_string(),
                auto_login,
            )
        })
    }

    fn vault_set_auto_login(self: Pin<&mut Self>, id: &QString, enabled: bool) -> bool {
        vault_store().is_some_and(|s| s.set_auto_login(&id.to_string(), enabled))
    }

    fn vault_delete(self: Pin<&mut Self>, id: &QString) -> bool {
        vault_store().is_some_and(|s| s.delete(&id.to_string()))
    }

    fn vault_never_save(self: Pin<&mut Self>, url: &QString) -> bool {
        vault_store().is_some_and(|s| s.add_never_save(&url.to_string()))
    }

    fn bookmarks_list(&self) -> QString {
        let list = library_store()
            .map(|l| l.list_bookmarks())
            .unwrap_or_default();
        QString::from(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn bookmark_is_saved(&self, url: &QString) -> bool {
        library_store().is_some_and(|l| l.is_bookmarked(&url.to_string()))
    }

    fn bookmark_toggle(
        self: Pin<&mut Self>,
        title: &QString,
        url: &QString,
        folder: &QString,
    ) -> bool {
        library_store().is_some_and(|l| {
            l.toggle_bookmark(&title.to_string(), &url.to_string(), &folder.to_string())
        })
    }

    fn bookmark_remove(self: Pin<&mut Self>, url: &QString) -> bool {
        library_store().is_some_and(|l| l.remove_bookmark(&url.to_string()))
    }

    fn bookmarks_import_file(self: Pin<&mut Self>, file_url: &QString) -> i32 {
        let raw = file_url.to_string();
        let path_str = Url::parse(&raw)
            .ok()
            .and_then(|u| u.to_file_path().ok())
            .map(|p| p.to_string_lossy().into_owned())
            .unwrap_or(raw);
        let Ok(html) = fs::read_to_string(path_str) else {
            return -1;
        };
        library_store()
            .map(|l| l.import_bookmarks_html(&html) as i32)
            .unwrap_or(0)
    }

    fn history_list(&self, query: &QString) -> QString {
        let list = library_store()
            .map(|l| l.list_history(&query.to_string(), 150))
            .unwrap_or_default();
        QString::from(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn history_record(self: Pin<&mut Self>, url: &QString, title: &QString) {
        if let Some(lib) = library_store() {
            lib.record_visit(&url.to_string(), &title.to_string());
        }
    }

    fn history_clear(self: Pin<&mut Self>) -> bool {
        library_store().is_some_and(|l| l.clear_history())
    }

    fn notes_list(&self, query: &QString) -> QString {
        let list = library_store()
            .map(|l| l.list_notes(&query.to_string()))
            .unwrap_or_default();
        QString::from(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn note_add(
        self: Pin<&mut Self>,
        url: &QString,
        page_title: &QString,
        quote: &QString,
        note: &QString,
        collection: &QString,
    ) -> bool {
        library_store().is_some_and(|l| {
            l.add_note(
                &url.to_string(),
                &page_title.to_string(),
                &quote.to_string(),
                &note.to_string(),
                &collection.to_string(),
            )
        })
    }

    fn note_delete(self: Pin<&mut Self>, id: &QString) -> bool {
        library_store().is_some_and(|l| l.delete_note(&id.to_string()))
    }

    fn suggest(&self, query: &QString) -> QString {
        let list = library_store()
            .map(|l| l.suggest(&query.to_string(), 7))
            .unwrap_or_default();
        QString::from(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn pdf_path_for(&self, title: &QString) -> QString {
        QString::from(pdf_output_path(&title.to_string()).as_str())
    }

    fn open_external_path(&self, path: &QString) -> bool {
        Command::new("xdg-open").arg(path.to_string()).spawn().is_ok()
    }

    fn poll_incoming_url(&self) -> QString {
        match ipc::poll_incoming() {
            Some(msg) => {
                if msg == "__FOCUS__" {
                    QString::from("__FOCUS__")
                } else {
                    QString::from(destination(&msg).as_str())
                }
            }
            None => QString::from(""),
        }
    }

    fn initial_page(&self) -> QString {
        let page = env::args().skip(1).find(|arg| !arg.starts_with('-'));
        QString::from(
            page.as_deref()
                .map(destination)
                .unwrap_or_default()
                .as_str(),
        )
    }

    fn smoke_test(&self) -> bool {
        env::args().any(|arg| arg == "--smoke-test")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolves_web_and_search_without_accepting_executable_addresses() {
        assert_eq!(destination("lifeos.com.tr"), "https://lifeos.com.tr");
        assert_eq!(
            destination("http://localhost:8080/"),
            "http://localhost:8080/"
        );
        assert_eq!(
            destination("çalışma alanı"),
            "https://www.google.com/search?q=%C3%A7al%C4%B1%C5%9Fma+alan%C4%B1"
        );
        assert!(destination("javascript:alert(1)").starts_with("https://www.google.com/search?q="));
    }

    #[test]
    fn cleans_restored_tabs_and_workspaces() {
        let session: Session = serde_json::from_str(
            r#"{
            "current": 7, "pinnedCount": 9, "urls": ["file:///tmp/notes", "https://example.com"], "split": [0, 3],
            "workspaces": [{"name": "Dava", "left": "https://example.com", "right": "about:blank"}]
        }"#,
        )
        .unwrap();
        let session = session.clean();
        assert_eq!(session.urls, ["", "https://example.com"]);
        assert_eq!(session.current, 1);
        assert_eq!(session.pinned_count, 2);
        assert_eq!(session.split, None);
        assert!(session.workspaces.is_empty());
        assert_eq!(session.active_space, "Genel");
    }

    #[test]
    fn discovers_bundled_uyap_extension() {
        let dirs = discover_extensions();
        assert!(dirs.iter().any(|d| d.ends_with("/uyap")));
    }
}
