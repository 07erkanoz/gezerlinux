use crate::{
    adblock::AdblockEngine,
    avukatos,
    downloads::{self, Manager as Downloads},
    favicon,
    flow::{Flow, TabRef},
    ipc,
    library::{LibraryStore, pdf_output_path},
    media,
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
    process::{Command, Stdio},
    sync::{Mutex, OnceLock, atomic::{AtomicI32, Ordering}},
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
        type QQuickWindow;

        #[namespace = "GezerBridge"]
        #[rust_name = "prepare_windows_cpp"]
        fn prepareWindows();

        #[namespace = "GezerBridge"]
        #[rust_name = "install_turkish_translations_cpp"]
        fn installTurkishTranslations();

        #[namespace = "GezerBridge"]
        #[rust_name = "watch_web_surface_cpp"]
        unsafe fn watchWebSurface(window: *mut QQuickWindow);

        #[namespace = "GezerBridge"]
        #[rust_name = "set_window_full_screen_cpp"]
        unsafe fn setWindowFullScreen(window: *mut QQuickWindow, enabled: bool);

        #[namespace = "GezerBridge"]
        #[rust_name = "send_popout_key_cpp"]
        unsafe fn sendPopoutKey(window: *mut QQuickWindow);

        #[namespace = "GezerBridge"]
        #[rust_name = "attach_adblock_cpp"]
        unsafe fn attachAdblock(profile: *mut QQuickWebEngineProfile);
        #[namespace = "GezerBridge"]
        #[rust_name = "web_channel_script_cpp"]
        fn webChannelScript() -> QString;
        #[namespace = "GezerBridge"]
        #[rust_name = "cookie_header_cpp"]
        fn cookieHeader(url: &QString) -> QString;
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
        fn avukatos_ping(self: &Browser) -> QString;
        #[qinvokable]
        fn avukatos_flow(self: &Browser, json: &QString, expires: i64, now: i64) -> QString;
        #[qinvokable]
        fn avukatos_callback(self: &Browser, url: &QString, profile: &QString, state: &QString) -> QString;
        #[qinvokable]
        fn reader_script(self: &Browser) -> QString;
        #[qinvokable]
        fn bundled_extension_dirs(self: &Browser) -> QString;

        // Reklam engelleyici
        #[qinvokable]
        unsafe fn attach_adblock(self: &Browser, profile: *mut QQuickWebEngineProfile);
        #[qinvokable]
        unsafe fn watch_web_surface(self: &Browser, window: *mut QQuickWindow);
        #[qinvokable]
        unsafe fn set_window_full_screen(self: &Browser, window: *mut QQuickWindow, enabled: bool);
        #[qinvokable]
        unsafe fn send_popout_key(self: &Browser, window: *mut QQuickWindow);
        #[qinvokable]
        fn popout_script(self: &Browser) -> QString;
        #[qinvokable]
        fn pin_popout_window(self: &Browser);
        #[qinvokable]
        fn adblock_is_site_allowed(self: &Browser, url: &QString) -> bool;
        #[qinvokable]
        fn adblock_set_site_allowed(self: Pin<&mut Browser>, url: &QString, allowed: bool);
        #[qinvokable]
        fn adblock_blocked_count(self: &Browser) -> i64;
        #[qinvokable]
        fn adblock_rule_count(self: &Browser) -> i64;
        /// Sayfaya eklenecek betikler: {host, main, style} ya da engel kapalıysa boş metin.
        #[qinvokable]
        fn adblock_page_scripts(self: &Browser, url: &QString) -> QString;
        /// Sayfada görülen sınıf/kimliklere karşılık gelen gizleme seçicileri (JSON dizi).
        #[qinvokable]
        fn adblock_generic_selectors(self: &Browser, url: &QString, seen: &QString) -> QString;

        // Site izinleri & Masaüstü bildirimleri
        #[qinvokable]
        fn permission_origin(self: &Browser, url: &QString) -> QString;
        #[qinvokable]
        fn media_permission(self: &Browser, origin: &QString, kind: &QString) -> QString;
        #[qinvokable]
        fn set_media_permission(self: &Browser, origin: &QString, kind: &QString, choice: &QString) -> bool;
        #[qinvokable]
        fn legacy_permissions(self: &Browser) -> QString;
        #[qinvokable]
        fn desktop_notify(
            self: &Browser,
            title: &QString,
            body: &QString,
            urgency: &QString,
        ) -> bool;

        #[qinvokable]
        fn avukatos_notification_status(self: &Browser) -> QString;
        #[qinvokable]
        fn avukatos_notifications_init(self: &Browser);
        #[qinvokable]
        fn avukatos_notification_change(self: &Browser, action: &QString, key: &QString, endpoint: &QString) -> bool;

        #[qinvokable]
        fn test_desktop_notification(self: &Browser);
        #[qinvokable]
        fn desktop_test_result(self: &Browser) -> i32;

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
        /// Başka tarayıcının şifre CSV'sini kasaya ekler (ezmez); sonuç JSON.
        #[qinvokable]
        fn vault_import_csv(self: Pin<&mut Browser>, file_url: &QString) -> QString;
        /// İçe aktarılan CSV dosyasını siler (şifreler içinde açık metin durur).
        #[qinvokable]
        fn vault_remove_import_file(self: &Browser, file_url: &QString) -> bool;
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
        fn bookmark_update(self: Pin<&mut Browser>, url: &QString, title: &QString, folder: &QString) -> bool;
        #[qinvokable]
        fn bookmarks_reorder(self: Pin<&mut Browser>, folder: &QString, urls_json: &QString) -> bool;
        #[qinvokable]
        fn bookmark_folder_rename(self: Pin<&mut Browser>, from: &QString, to: &QString) -> bool;
        #[qinvokable]
        fn bookmark_folder_delete(self: Pin<&mut Browser>, path: &QString) -> i32;
        #[qinvokable]
        fn bookmarks_import_file(self: Pin<&mut Browser>, file_url: &QString) -> i32;
        #[qinvokable]
        fn history_list(self: &Browser, query: &QString) -> QString;
        #[qinvokable]
        fn history_record(self: Pin<&mut Browser>, url: &QString, title: &QString);
        #[qinvokable]
        fn history_flush(self: &Browser) -> bool;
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
        fn chrome_version(self: &Browser) -> QString;
        #[qinvokable]
        fn smoke_test(self: &Browser) -> bool;
        #[qinvokable]
        fn set_search_engine(self: &Browser, name: &QString);
        #[qinvokable]
        fn open_external_url(self: &Browser, url: &QString) -> bool;
        #[qinvokable]
        fn default_browser_status(self: &Browser) -> bool;
        #[qinvokable]
        fn make_default_browser(self: &Browser) -> bool;
        #[qinvokable]
        fn about_info(self: &Browser) -> QString;
        #[qinvokable]
        fn browser_import_sources(self: &Browser) -> QString;
        #[qinvokable]
        fn browser_import(self: &Browser, id: &QString) -> i32;
        #[qinvokable]
        fn ada_layout(self: &Browser) -> QString;
        #[qinvokable]
        fn share_save_markdown(self: &Browser, title: &QString, text: &QString) -> QString;

        // Site simgeleri
        #[qinvokable]
        fn favicon_for(self: &Browser, url: &QString) -> QString;
        #[qinvokable]
        fn favicon_generation(self: &Browser) -> i32;
        #[qinvokable]
        fn favicon_busy(self: &Browser) -> bool;

        // İndirme yöneticisi ve medya yakalama
        #[qinvokable]
        fn dl_add(self: &Browser, url: &QString, name: &QString, referer: &QString, user_agent: &QString) -> QString;
        #[qinvokable]
        fn dl_add_media(self: &Browser, page_url: &QString, format: &QString, title: &QString, user_agent: &QString) -> QString;
        #[qinvokable]
        fn dl_list(self: &Browser) -> QString;
        #[qinvokable]
        fn dl_active_count(self: &Browser) -> i32;
        #[qinvokable]
        fn dl_pause(self: &Browser, id: &QString);
        #[qinvokable]
        fn dl_resume(self: &Browser, id: &QString);
        #[qinvokable]
        fn dl_cancel(self: &Browser, id: &QString);
        #[qinvokable]
        fn dl_remove(self: &Browser, id: &QString, delete_file: bool);
        #[qinvokable]
        fn dl_pause_all(self: &Browser);
        #[qinvokable]
        fn dl_resume_all(self: &Browser);
        #[qinvokable]
        fn dl_clear_finished(self: &Browser);
        #[qinvokable]
        fn dl_open(self: &Browser, id: &QString) -> bool;
        #[qinvokable]
        fn dl_open_folder(self: &Browser, id: &QString) -> bool;
        #[qinvokable]
        fn dl_record_browser(self: &Browser, url: &QString, path: &QString, size: i64);
        #[qinvokable]
        fn dl_set_connections(self: &Browser, n: i32);
        #[qinvokable]
        fn ytdlp_available(self: &Browser) -> bool;
        #[qinvokable]
        fn media_for(self: &Browser, url: &QString) -> QString;
        #[qinvokable]
        fn media_forget(self: &Browser, url: &QString);

        // Gezer Akış (paylaşım + devam et)
        #[qinvokable]
        fn flow_state(self: &Browser) -> QString;
        #[qinvokable]
        fn flow_generation(self: &Browser) -> i32;
        #[qinvokable]
        fn flow_take_unread(self: &Browser) -> i32;
        #[qinvokable]
        fn flow_set_enabled(self: &Browser, enabled: bool) -> bool;
        #[qinvokable]
        fn flow_set_name(self: &Browser, name: &QString);
        #[qinvokable]
        fn flow_pair_begin(self: &Browser) -> bool;
        #[qinvokable]
        fn flow_set_server(self: &Browser, server: &QString) -> bool;
        #[qinvokable]
        fn flow_library_generation(self: &Browser) -> i32;
        #[qinvokable]
        fn flow_pair_with(self: &Browser, code: &QString) -> bool;
        #[qinvokable]
        fn flow_remove_device(self: &Browser, id: &QString);
        #[qinvokable]
        fn flow_items(self: &Browser) -> QString;
        #[qinvokable]
        fn flow_send(self: &Browser, target: &QString, kind: &QString, title: &QString, url: &QString, text: &QString) -> bool;
        #[qinvokable]
        fn flow_delete_item(self: &Browser, id: &QString);
        #[qinvokable]
        fn flow_clear(self: &Browser);
        #[qinvokable]
        fn flow_remote_tabs(self: &Browser) -> QString;
        #[qinvokable]
        fn flow_refresh_tabs(self: &Browser);
        #[qinvokable]
        fn flow_set_local_tabs(self: &Browser, json: &QString);
    }
}

pub(crate) fn install_turkish_translations() {
    ffi::install_turkish_translations_cpp();
}

pub(crate) fn initialize() {
    ffi::initialize();
    ffi::prepare_windows_cpp();
}

#[derive(Default)]
pub struct BrowserState;

#[derive(Serialize, Deserialize, Default)]
#[serde(default)]
struct Session {
    dark: Option<bool>,
    #[serde(rename = "themeMode")]
    theme_mode: String,
    #[serde(rename = "browserLayout")]
    browser_layout: String,
    #[serde(rename = "realGlassBlur")]
    real_glass_blur: bool,
    #[serde(rename = "glassBlurAmount")]
    glass_blur_amount: Option<f64>,
    #[serde(rename = "glassTintOpacity")]
    glass_tint_opacity: Option<f64>,
    #[serde(rename = "startupTabs")]
    startup_tabs: String,
    #[serde(rename = "restoreTabs")]
    restore_tabs: String,
    #[serde(rename = "exitTabs")]
    exit_tabs: String,
    background: String,
    wallpaper: String,
    #[serde(rename = "tabPreviews")]
    tab_previews: Option<bool>,
    #[serde(rename = "sleepTabs")]
    sleep_tabs: Option<bool>,
    #[serde(rename = "panelOpen")]
    panel_open: Option<bool>,
    #[serde(rename = "focusPanelOpen", skip_serializing_if = "Option::is_none")]
    focus_panel_open: Option<bool>,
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
    #[serde(rename = "homeImage")]
    home_image: String,
    /// Görsel yokken arka plan: "" otomatik, "horizon" manzara, "plain" düz
    #[serde(rename = "homeScene")]
    home_scene: String,
    #[serde(rename = "homeDim")]
    home_dim: Option<f64>,
    #[serde(rename = "homeClock")]
    home_clock: Option<bool>,
    #[serde(rename = "bookmarksBar")]
    bookmarks_bar: Option<bool>,
    #[serde(rename = "fastDownloads")]
    fast_downloads: Option<bool>,
    #[serde(rename = "downloadConnections")]
    download_connections: Option<u32>,
    #[serde(rename = "maxLiveTabs")]
    max_live_tabs: Option<u32>,
    #[serde(rename = "searchEngine")]
    search_engine: String,
    #[serde(rename = "hiddenShortcuts")]
    hidden_shortcuts: Vec<String>,
    /// Ana sayfa bölümleri: {"continue": bool, "tabs": bool, "bookmarks": bool, "layouts": bool}
    #[serde(rename = "homeSections", skip_serializing_if = "Option::is_none")]
    home_sections: Option<serde_json::Map<String, serde_json::Value>>,
    /// Ana sayfadaki "diğer cihazlarda kaldığın yer"den gizlenen adresler
    #[serde(rename = "hiddenContinue")]
    hidden_continue: Vec<String>,
    /// Henüz içinde yer imi olmayan, kullanıcının açtığı klasörler ("Yer işareti çubuğu/Hukuk").
    #[serde(rename = "bookmarkFolders")]
    bookmark_folders: Vec<String>,
    /// Açık sekmeler eşleşmiş cihazlarda "kaldığın yer" olarak görünsün mü
    #[serde(rename = "shareTabs", skip_serializing_if = "Option::is_none")]
    share_tabs: Option<bool>,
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

const SEARCH_ENGINES: [(&str, &str); 6] = [
    ("google", "https://www.google.com/search?q="),
    ("duckduckgo", "https://duckduckgo.com/?q="),
    ("bing", "https://www.bing.com/search?q="),
    ("yandex", "https://yandex.com.tr/search/?text="),
    ("startpage", "https://www.startpage.com/do/search?q="),
    ("brave", "https://search.brave.com/search?q="),
];

static SEARCH_ENGINE: Mutex<&'static str> = Mutex::new("https://www.google.com/search?q=");

/// Yerel dosya: `file://` adresi veya mutlak yol (dosya yöneticisinden "Gezer ile aç").
fn local_file(text: &str) -> Option<String> {
    if let Ok(url) = Url::parse(text) {
        if url.scheme() == "file" {
            return url.to_file_path().ok().filter(|p| p.exists()).map(|_| url.to_string());
        }
        return None;
    }
    let path = PathBuf::from(text);
    if path.is_absolute() && path.exists() {
        return Url::from_file_path(path).ok().map(|u| u.to_string());
    }
    None
}

fn destination(input: &str) -> String {
    let text = input.trim();
    if text.is_empty() {
        return String::new();
    }
    if is_web(text) {
        return text.to_owned();
    }
    if let Some(file) = local_file(text) {
        return file;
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
    let engine = SEARCH_ENGINE.lock().map(|e| *e).unwrap_or(SEARCH_ENGINES[0].1);
    format!("{engine}{query}")
}

/// Web dışı adresler (mailto:, tel:, zoommtg:, vscode:// …) sistemdeki uygulamaya verilir.
/// Tarayıcı içinde anlamı olan veya tehlikeli şemalar asla dışarı verilmez.
fn external_scheme_allowed(raw: &str) -> bool {
    let Ok(url) = Url::parse(raw.trim()) else { return false };
    let scheme = url.scheme();
    !matches!(
        scheme,
        "http" | "https" | "file" | "javascript" | "data" | "blob" | "about" | "chrome" | "qrc"
            | "view-source" | "filesystem" | "ws" | "wss" | "ftp" | "devtools" | "chrome-extension"
    ) && scheme.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.'))
}

fn resolve_request(request: ipc::Request) -> String {
    let urls: Vec<String> = request
        .urls
        .iter()
        .map(|u| {
            if u.trim().to_ascii_lowercase().starts_with("gezer-esitle:") {
                // Eşleştirme bağlantısı: kendiliğinden katılmaz, kullanıcıya sorulur.
                format!("pair:{}", u.trim())
            } else if external_scheme_allowed(u) {
                format!("external:{u}")
            } else {
                destination(u)
            }
        })
        .filter(|u| !u.is_empty())
        .collect();
    serde_json::json!({ "urls": urls, "incognito": request.incognito }).to_string()
}

/// LifeOS Ada (üst ortadaki ada) çalışıyor mu, nerede ve ne büyüklükte?
/// Odak düzeninin yüzen çubuğu onun altında durur ki üst üste binmesinler.
fn ada_layout_json() -> String {
    let running = fs::read_dir("/proc").ok().is_some_and(|dir| {
        dir.flatten().any(|e| {
            e.file_name().to_string_lossy().bytes().all(|b| b.is_ascii_digit())
                && fs::read_to_string(e.path().join("comm")).is_ok_and(|c| c.trim() == "lifeos-ada")
        })
    });
    let rc = env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .or_else(|| env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
        .and_then(|d| fs::read_to_string(d.join("lifeos-adarc")).ok())
        .unwrap_or_default();
    let mut section = String::new();
    let mut get = std::collections::HashMap::new();
    for line in rc.lines().map(str::trim) {
        if line.starts_with('[') {
            section = line.to_owned();
        } else if section == "[Genel]" {
            if let Some((k, v)) = line.split_once('=') {
                get.insert(k.trim().to_ascii_lowercase(), v.trim().to_owned());
            }
        }
    }
    let size = get.get("boyut").map(String::as_str).unwrap_or("orta");
    let zoom = match size {
        "kucuk" => 0.88,
        "buyuk" => 1.18,
        _ => 1.0,
    };
    // Ada'nın boştaki yüksekliği 34·zoom, üstüne gelince +6; altında 12 px boşluk.
    let gap = if running { (34.0 * zoom + 6.0 + 12.0_f64).round() as i64 + 4 } else { 0 };
    serde_json::json!({
        "running": running,
        "position": get.get("konum").cloned().unwrap_or_else(|| "orta".into()),
        "visibility": get.get("gorunurluk").cloned().unwrap_or_else(|| "akilli".into()),
        "gap": gap,
    })
    .to_string()
}

/// Wayland'da bir uygulama penceresini kendisi üstte tutamaz. Plasma'da KWin'den, yalnız bu sürecin
/// video penceresini üstte tutup sağ alta koyması istenir; başka masaüstünde sessizce geçilir.
fn pin_popout_window() {
    let Some(dir) = env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from) else {
        return;
    };
    let pid = std::process::id();
    let name = format!("gezer-video-{pid}");
    let path = dir.join(format!("{name}.js"));
    let script = format!(
        r#"for (const w of workspace.windowList()) {{
    if (w.pid !== {pid} || !w.caption.startsWith("Gezer video")) continue;
    w.keepAbove = true;
    const a = workspace.clientArea(KWin.PlacementArea, w), g = w.frameGeometry;
    w.frameGeometry = {{ x: a.x + a.width - g.width - 24, y: a.y + a.height - g.height - 24, width: g.width, height: g.height }};
}}
"#
    );
    if fs::write(&path, script).is_err() {
        return;
    }
    let call = |object: &str, method: &str, args: &[String]| {
        Command::new("dbus-send")
            .args(["--session", "--print-reply=literal", "--reply-timeout=2000", "--dest=org.kde.KWin", object, method])
            .args(args)
            .output()
            .ok()
            .filter(|out| out.status.success())
            .map(|out| String::from_utf8_lossy(&out.stdout).into_owned())
    };
    let plugin = format!("string:{name}");
    let loaded = call(
        "/Scripting",
        "org.kde.kwin.Scripting.loadScript",
        &[format!("string:{}", path.display()), plugin.clone()],
    );
    if let Some(id) = loaded
        .as_deref()
        .and_then(|reply| reply.split_whitespace().last()?.parse::<u32>().ok())
    {
        call(&format!("/Scripting/Script{id}"), "org.kde.kwin.Script.run", &[]);
        call("/Scripting", "org.kde.kwin.Scripting.unloadScript", &[plugin]);
    }
    let _ = fs::remove_file(path);
}

fn command_output(program: &str, args: &[&str]) -> Option<String> {
    Command::new(program)
        .args(args)
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_owned())
}

fn chromium_version() -> String {
    // Qt WebEngine'in kendi kullanıcı aracısı Chromium sürümünü taşır; QML tarafı da gösterir.
    String::new()
}

impl Session {
    fn clean(mut self) -> Self {
        self.glass_blur_amount = self.glass_blur_amount.map(|amount| amount.clamp(0.15, 1.0));
        self.glass_tint_opacity = self.glass_tint_opacity.map(|opacity| opacity.clamp(0.35, 0.95));
        if !Url::parse(&self.wallpaper).is_ok_and(|url| url.to_file_path().is_ok()) {
            self.wallpaper.clear();
        }
        if !Url::parse(&self.home_image).is_ok_and(|url| url.to_file_path().is_ok()) {
            self.home_image.clear();
        }
        self.home_dim = self.home_dim.map(|d| d.clamp(0.0, 0.8));
        self.download_connections = self.download_connections.map(|n| n.clamp(1, 16));
        self.max_live_tabs = self.max_live_tabs.map(|n| n.clamp(2, 60));
        if !SEARCH_ENGINES.iter().any(|(name, _)| *name == self.search_engine) {
            self.search_engine = "google".into();
        }
        self.hidden_shortcuts.retain(|a| is_web(a));
        self.hidden_shortcuts.truncate(20);
        self.hidden_continue.retain(|a| is_web(a));
        let keep = self.hidden_continue.len().saturating_sub(200);
        self.hidden_continue.drain(..keep);
        self.bookmark_folders.retain(|f| !f.trim().is_empty() && f.len() < 300);
        self.bookmark_folders.truncate(200);
        if let Some(map) = self.home_sections.as_mut() {
            map.retain(|k, v| matches!(k.as_str(), "continue" | "tabs" | "bookmarks" | "layouts") && v.is_boolean());
        }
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

/// Dosya seçicinin verdiği "file://" adresini (ya da düz yolu) yerel yola çevirir.
fn local_path(raw: &str) -> Option<PathBuf> {
    if raw.starts_with("file:") {
        url::Url::parse(raw).ok()?.to_file_path().ok()
    } else if raw.starts_with('/') {
        Some(PathBuf::from(raw))
    } else {
        None
    }
}

pub(crate) fn vault_store() -> Option<VaultStore> {
    Some(VaultStore::new(config_dir()?))
}

pub(crate) fn library_store() -> Option<&'static LibraryStore> {
    static LIBRARY: OnceLock<Option<LibraryStore>> = OnceLock::new();
    LIBRARY
        .get_or_init(|| config_dir().map(LibraryStore::new))
        .as_ref()
}

fn permission_store() -> Option<PermissionStore> {
    Some(PermissionStore::new(config_dir()?))
}

fn notification_command(title: &str, body: &str, urgency: &str) -> Command {
    let urgency = match urgency {
        "low" | "normal" | "critical" => urgency,
        _ => "normal",
    };
    let body = body.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;");
    let mut command = Command::new("notify-send");
    command
        .args(["-a", "Gezer", "-i", "gezer", "-u", urgency, "--", title, &body])
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    command
}

pub(crate) fn send_desktop_notification(title: &str, body: &str, urgency: &str) -> bool {
    if let Ok(mut child) = notification_command(title, body, urgency).spawn() {
        std::thread::spawn(move || { let _ = child.wait(); });
        true
    } else {
        false
    }
}

static DESKTOP_TEST_RESULT: AtomicI32 = AtomicI32::new(0);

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
    // Yalnız kullanıcının kendi yüklediği Chrome/Chromium MV3 uzantıları (~/.config/gezer/extensions)
    // AvukatOS UYAP bağlantısı artık doğrudan Gezer'in yerleşik köprüsüyle çalışır.
    let mut found = Vec::new();
    let Some(cfg) = config_dir() else {
        return found;
    };
    let root = cfg.join("extensions");
    let Ok(entries) = fs::read_dir(&root) else {
        return found;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() && path.join("manifest.json").is_file() {
            if let Some(full) = path.to_str() {
                found.push(full.to_owned());
            }
        }
    }
    found
}

fn plasma_wallpaper(content: &str) -> Option<Url> {
    let mut wallpaper_section = false;
    for line in content.lines().map(str::trim) {
        if line.starts_with('[') {
            wallpaper_section = line.starts_with("[Containments]")
                && line.ends_with("[Wallpaper][org.kde.image][General]");
        }
        if !wallpaper_section {
            continue;
        }
        let Some(value) = line.strip_prefix("Image=").map(str::trim) else {
            continue;
        };
        let url = if value.starts_with('/') {
            Url::from_file_path(value).ok()
        } else {
            Url::parse(value).ok()
        };
        if let Some(url) = url {
            if url.to_file_path().is_ok_and(|path| path.is_file()) {
                return Some(url);
            }
        }
    }
    None
}

fn detect_wallpaper() -> String {
    let configured = config_base()
        .and_then(|base| fs::read_to_string(base.join("plasma-org.kde.plasma.desktop-appletsrc")).ok())
        .and_then(|content| plasma_wallpaper(&content));
    let wallpaper = configured.or_else(|| {
        [
            "/usr/share/wallpapers/LifeOS-Ortakoy/contents/images/3840x1867.jpg",
            "/usr/share/wallpapers/Next/contents/images/3840x2160.png",
        ]
        .into_iter()
        .map(PathBuf::from)
        .find(|path| path.is_file())
        .and_then(|path| Url::from_file_path(path).ok())
    });
    wallpaper.map(|url| url.to_string()).unwrap_or_default()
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
        let channel = ffi::web_channel_script_cpp().to_string();
        QString::from(format!("{channel}\n{}", include_str!("scripts/autofill.js")).as_str())
    }

    fn avukatos_bridge_script(&self) -> QString {
        QString::from(include_str!("scripts/avukatos_bridge.js"))
    }

    fn avukatos_ping(&self) -> QString {
        QString::from(avukatos::ping().to_string().as_str())
    }

    fn avukatos_flow(&self, json: &QString, expires: i64, now: i64) -> QString {
        let result = serde_json::from_str(&json.to_string())
            .map_err(|_| "Geçersiz giriş akışı.")
            .and_then(|flow| avukatos::validate(flow, expires, now))
            .unwrap_or_else(|error| serde_json::json!({ "ok": false, "kod": "gecersiz", "error": error }));
        QString::from(result.to_string().as_str())
    }

    fn avukatos_callback(&self, url: &QString, profile: &QString, state: &QString) -> QString {
        let profile = serde_json::from_value(serde_json::Value::String(profile.to_string()));
        let result = profile.ok()
            .and_then(|profile| avukatos::callback(&url.to_string(), profile, &state.to_string()));
        QString::from(serde_json::to_string(&result).unwrap_or_else(|_| "null".into()).as_str())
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

    unsafe fn watch_web_surface(&self, window: *mut ffi::QQuickWindow) {
        unsafe { ffi::watch_web_surface_cpp(window) };
    }

    unsafe fn set_window_full_screen(&self, window: *mut ffi::QQuickWindow, enabled: bool) {
        unsafe { ffi::set_window_full_screen_cpp(window, enabled) };
    }

    unsafe fn send_popout_key(&self, window: *mut ffi::QQuickWindow) {
        unsafe { ffi::send_popout_key_cpp(window) };
    }

    fn popout_script(&self) -> QString {
        QString::from(include_str!("scripts/popout.js"))
    }

    fn pin_popout_window(&self) {
        std::thread::spawn(pin_popout_window);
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

    fn adblock_page_scripts(&self, url: &QString) -> QString {
        let url = url.to_string();
        if !AdblockEngine::global().is_active_on(&host_of(&url)) {
            return QString::default();
        }
        crate::filters::page_scripts(&url)
            .and_then(|s| serde_json::to_string(&s).ok())
            .map(|s| QString::from(s.as_str()))
            .unwrap_or_default()
    }

    fn adblock_generic_selectors(&self, url: &QString, seen: &QString) -> QString {
        #[derive(serde::Deserialize)]
        struct Seen {
            classes: Vec<String>,
            ids: Vec<String>,
        }
        let url = url.to_string();
        let selectors = match serde_json::from_str::<Seen>(&seen.to_string()) {
            Ok(s) if AdblockEngine::global().is_active_on(&host_of(&url)) => {
                crate::filters::generic_selectors(&url, &s.classes, &s.ids)
            }
            _ => Vec::new(),
        };
        QString::from(serde_json::to_string(&selectors).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn permission_origin(&self, url: &QString) -> QString {
        QString::from(crate::permissions::origin_of(&url.to_string()).unwrap_or_default().as_str())
    }

    fn media_permission(&self, origin: &QString, kind: &QString) -> QString {
        let choice = permission_store().map(|store| store.get(&origin.to_string(), &kind.to_string()));
        QString::from(choice.as_deref().unwrap_or("ask"))
    }

    fn set_media_permission(&self, origin: &QString, kind: &QString, choice: &QString) -> bool {
        permission_store().is_some_and(|store| store.set(&origin.to_string(), &kind.to_string(), &choice.to_string()))
    }

    fn legacy_permissions(&self) -> QString {
        let sites = permission_store().map(|store| store.take_legacy()).unwrap_or_default();
        QString::from(serde_json::to_string(&sites).unwrap_or_else(|_| "{}".into()).as_str())
    }

    fn desktop_notify(&self, title: &QString, body: &QString, urgency: &QString) -> bool {
        send_desktop_notification(&title.to_string(), &body.to_string(), &urgency.to_string())
    }

    fn test_desktop_notification(&self) {
        DESKTOP_TEST_RESULT.store(0, Ordering::Relaxed);
        std::thread::spawn(|| {
            let result = notification_command("Gezer", "Masaüstü bildirim denemesi", "normal")
                .status().is_ok_and(|status| status.success());
            DESKTOP_TEST_RESULT.store(if result { 1 } else { -1 }, Ordering::Relaxed);
        });
    }

    fn desktop_test_result(&self) -> i32 {
        DESKTOP_TEST_RESULT.load(Ordering::Relaxed)
    }

    fn avukatos_notification_status(&self) -> QString {
        QString::from(crate::avukatos_notifications::status())
    }

    fn avukatos_notifications_init(&self) {
        if let Some(dir) = config_dir() {
            crate::avukatos_notifications::start(&dir);
        }
    }

    fn avukatos_notification_change(&self, action: &QString, key: &QString, endpoint: &QString) -> bool {
        crate::avukatos_notifications::change(&action.to_string(), &key.to_string(), &endpoint.to_string())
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
        let ok = vault_store().is_some_and(|s| {
            s.save(
                &url.to_string(),
                &username.to_string(),
                &password.to_string(),
                auto_login,
            )
        });
        if ok {
            Flow::global().poke();
        }
        ok
    }

    fn vault_import_csv(self: Pin<&mut Self>, file_url: &QString) -> QString {
        let fail = |msg: &str| QString::from(&serde_json::json!({ "ok": false, "error": msg }).to_string());
        let Some(path) = local_path(&file_url.to_string()) else {
            return fail("Dosya açılamadı.");
        };
        match fs::metadata(&path) {
            Ok(m) if m.len() > 20 * 1024 * 1024 => return fail("Dosya çok büyük."),
            Err(_) => return fail("Dosya açılamadı."),
            _ => {}
        }
        let Ok(text) = fs::read_to_string(&path) else {
            return fail("Dosya okunamadı (UTF-8 metin olmalı).");
        };
        let items = match crate::vault::parse_password_csv(&text) {
            Ok(items) => items,
            Err(e) => return fail(e),
        };
        let Some(store) = vault_store() else {
            return fail("Şifre kasası açılamadı.");
        };
        let report = store.import_entries(&items);
        if report.added > 0 {
            Flow::global().poke();
        }
        let mut out = serde_json::to_value(&report).unwrap_or_default();
        out["ok"] = true.into();
        QString::from(&out.to_string())
    }

    fn vault_remove_import_file(&self, file_url: &QString) -> bool {
        local_path(&file_url.to_string())
            .filter(|p| p.extension().is_some_and(|e| e.eq_ignore_ascii_case("csv")))
            .is_some_and(|p| fs::remove_file(p).is_ok())
    }

    fn vault_set_auto_login(self: Pin<&mut Self>, id: &QString, enabled: bool) -> bool {
        let ok = vault_store().is_some_and(|s| s.set_auto_login(&id.to_string(), enabled));
        if ok {
            Flow::global().poke();
        }
        ok
    }

    fn vault_delete(self: Pin<&mut Self>, id: &QString) -> bool {
        let ok = vault_store().is_some_and(|s| s.delete(&id.to_string()));
        if ok {
            Flow::global().poke();
        }
        ok
    }

    fn vault_never_save(self: Pin<&mut Self>, url: &QString) -> bool {
        let ok = vault_store().is_some_and(|s| s.add_never_save(&url.to_string()));
        if ok {
            Flow::global().poke();
        }
        ok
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
        let changed = library_store().is_some_and(|l| {
            l.toggle_bookmark(&title.to_string(), &url.to_string(), &folder.to_string())
        });
        Flow::global().poke();
        changed
    }

    fn bookmark_remove(self: Pin<&mut Self>, url: &QString) -> bool {
        let changed = library_store().is_some_and(|l| l.remove_bookmark(&url.to_string()));
        if changed {
            Flow::global().poke();
        }
        changed
    }

    fn bookmark_update(self: Pin<&mut Self>, url: &QString, title: &QString, folder: &QString) -> bool {
        let changed = library_store()
            .is_some_and(|l| l.update_bookmark(&url.to_string(), &title.to_string(), &folder.to_string()));
        if changed {
            Flow::global().poke();
        }
        changed
    }

    fn bookmarks_reorder(self: Pin<&mut Self>, folder: &QString, urls_json: &QString) -> bool {
        let urls: Vec<String> = serde_json::from_str(&urls_json.to_string()).unwrap_or_default();
        let changed = library_store().is_some_and(|l| l.reorder_bookmarks(&folder.to_string(), &urls));
        if changed {
            Flow::global().poke();
        }
        changed
    }

    fn bookmark_folder_rename(self: Pin<&mut Self>, from: &QString, to: &QString) -> bool {
        let changed = library_store().is_some_and(|l| l.rename_folder(&from.to_string(), &to.to_string()));
        if changed {
            Flow::global().poke();
        }
        changed
    }

    fn bookmark_folder_delete(self: Pin<&mut Self>, path: &QString) -> i32 {
        let n = library_store().map_or(0, |l| l.delete_folder(&path.to_string()));
        if n > 0 {
            Flow::global().poke();
        }
        n as i32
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
        let count = library_store()
            .map(|l| l.import_bookmarks_html(&html) as i32)
            .unwrap_or(0);
        if count > 0 {
            Flow::global().poke();
        }
        count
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

    fn history_flush(&self) -> bool {
        library_store().is_none_or(LibraryStore::flush_history)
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
        let changed = library_store().is_some_and(|l| {
            l.add_note(
                &url.to_string(),
                &page_title.to_string(),
                &quote.to_string(),
                &note.to_string(),
                &collection.to_string(),
            )
        });
        if changed {
            Flow::global().poke();
        }
        changed
    }

    fn note_delete(self: Pin<&mut Self>, id: &QString) -> bool {
        let changed = library_store().is_some_and(|l| l.delete_note(&id.to_string()));
        if changed {
            Flow::global().poke();
        }
        changed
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

    /// Başka uygulamadan gelen isteği JSON olarak verir: {"urls": [...], "incognito": bool}.
    fn poll_incoming_url(&self) -> QString {
        match ipc::poll_incoming() {
            Some(request) => {
                if !request.token.is_empty() {
                    // Wayland: Qt pencereyi öne getirirken bu belirteci kullanır.
                    // SAFETY: QML zamanlayıcısından, ana iş parçacığında çağrılır.
                    unsafe { env::set_var("XDG_ACTIVATION_TOKEN", &request.token) };
                }
                QString::from(resolve_request(request).as_str())
            }
            None => QString::from(""),
        }
    }

    /// Güncel kararlı Chrome sürümü ("159.0.8154.58"); bilinmiyorsa boş. Sitelere bildirilen kimlik bununla
    /// güncel tutulur. Google'ın herkese açık sürüm listesinden günde en fazla bir kez arka planda okunur.
    fn chrome_version(&self) -> QString {
        let path = config_dir().map(|d| d.join("chrome-version"));
        let cached = path.as_ref().and_then(|p| fs::read_to_string(p).ok()).unwrap_or_default();
        let fresh = path
            .as_ref()
            .and_then(|p| fs::metadata(p).ok())
            .and_then(|m| m.modified().ok())
            .and_then(|t| t.elapsed().ok())
            .is_some_and(|age| age.as_secs() < 86_400);
        if !fresh {
            if let Some(path) = path {
                std::thread::spawn(move || {
                    const URL: &str = "https://versionhistory.googleapis.com/v1/chrome/platforms/linux/channels/stable/versions?pageSize=1";
                    let version = ureq::AgentBuilder::new()
                        .timeout(std::time::Duration::from_secs(10))
                        .build()
                        .get(URL)
                        .call()
                        .ok()
                        .and_then(|r| r.into_string().ok())
                        .and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok())
                        .and_then(|v| v["versions"][0]["version"].as_str().map(str::to_owned))
                        .filter(|v| v.split('.').count() == 4 && v.split('.').all(|p| p.parse::<u32>().is_ok()));
                    if let Some(v) = version {
                        let _ = fs::write(&path, v);
                    }
                });
            }
        }
        let v = cached.trim();
        let valid = v.split('.').count() == 4 && v.split('.').all(|p| p.parse::<u32>().is_ok());
        QString::from(if valid { v } else { "" })
    }

    fn initial_page(&self) -> QString {
        let mut request = ipc::Request::from_args(env::args().skip(1));
        request.token.clear();
        QString::from(resolve_request(request).as_str())
    }

    fn smoke_test(&self) -> bool {
        env::args().any(|arg| arg == "--smoke-test")
    }

    fn set_search_engine(&self, name: &QString) {
        let name = name.to_string();
        if let Some((_, url)) = SEARCH_ENGINES.iter().find(|(n, _)| *n == name) {
            if let Ok(mut e) = SEARCH_ENGINE.lock() {
                *e = url;
            }
        }
    }

    fn open_external_url(&self, url: &QString) -> bool {
        let raw = url.to_string();
        external_scheme_allowed(&raw) && Command::new("xdg-open").arg(raw).spawn().is_ok()
    }

    fn default_browser_status(&self) -> bool {
        command_output("xdg-settings", &["get", "default-web-browser"])
            .is_some_and(|v| v == "tr.com.lifeos.Gezer.desktop")
    }

    fn make_default_browser(&self) -> bool {
        let desktop = "tr.com.lifeos.Gezer.desktop";
        let ok = Command::new("xdg-settings")
            .args(["set", "default-web-browser", desktop])
            .status()
            .is_ok_and(|s| s.success());
        let _ = Command::new("xdg-mime")
            .args([
                "default", desktop, "x-scheme-handler/http", "x-scheme-handler/https",
                "text/html", "application/xhtml+xml",
            ])
            .status();
        ok || self.default_browser_status()
    }

    fn browser_import_sources(&self) -> QString {
        QString::from(serde_json::to_string(&crate::importer::detect()).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn browser_import(&self, id: &QString) -> i32 {
        let Some(entries) = crate::importer::read(&id.to_string()) else { return -1 };
        let rows: Vec<(String, String, String)> = entries.into_iter().map(|e| (e.title, e.url, e.folder)).collect();
        let added = library_store().map(|l| l.import_entries(&rows) as i32).unwrap_or(-1);
        if added > 0 {
            Flow::global().poke();
        }
        added
    }

    fn ada_layout(&self) -> QString {
        QString::from(ada_layout_json().as_str())
    }

    fn about_info(&self) -> QString {
        let os = fs::read_to_string("/etc/os-release")
            .ok()
            .and_then(|t| {
                t.lines()
                    .find_map(|l| l.strip_prefix("PRETTY_NAME=").map(|v| v.trim_matches('"').to_owned()))
            })
            .unwrap_or_else(|| "Linux".into());
        let info = serde_json::json!({
            "version": env!("CARGO_PKG_VERSION"),
            "os": os,
            "chromium": chromium_version(),
            "ytdlp": downloads::which("yt-dlp").is_some(),
            "ffmpeg": downloads::which("ffmpeg").is_some(),
            "downloadDir": downloads::download_dir().to_string_lossy(),
            "configDir": config_dir().map(|p| p.to_string_lossy().into_owned()).unwrap_or_default(),
        });
        QString::from(info.to_string().as_str())
    }

    fn share_save_markdown(&self, title: &QString, text: &QString) -> QString {
        let path = PathBuf::from(pdf_output_path(&title.to_string())).with_extension("md");
        if fs::write(&path, text.to_string()).is_ok() {
            QString::from(path.to_string_lossy().as_ref())
        } else {
            QString::from("")
        }
    }

    fn favicon_for(&self, url: &QString) -> QString {
        QString::from(favicon::favicon_for(&url.to_string()).as_str())
    }

    fn favicon_generation(&self) -> i32 {
        favicon::generation() as i32
    }

    fn favicon_busy(&self) -> bool {
        favicon::busy()
    }

    fn dl_add(&self, url: &QString, name: &QString, referer: &QString, user_agent: &QString) -> QString {
        let cookies = ffi::cookie_header_cpp(url).to_string();
        let id = Downloads::global().add_http(
            &url.to_string(),
            &name.to_string(),
            &referer.to_string(),
            &cookies,
            &user_agent.to_string(),
        );
        QString::from(id.as_str())
    }

    fn dl_add_media(&self, page_url: &QString, format: &QString, title: &QString, user_agent: &QString) -> QString {
        let cookies = ffi::cookie_header_cpp(page_url).to_string();
        let id = Downloads::global().add_media(
            &page_url.to_string(),
            &format.to_string(),
            &title.to_string(),
            &cookies,
            &user_agent.to_string(),
        );
        QString::from(id.as_str())
    }

    fn dl_list(&self) -> QString {
        QString::from(Downloads::global().list_json().as_str())
    }

    fn dl_active_count(&self) -> i32 {
        Downloads::global().active_count() as i32
    }

    fn dl_pause(&self, id: &QString) {
        Downloads::global().pause(&id.to_string());
    }

    fn dl_resume(&self, id: &QString) {
        Downloads::global().resume(&id.to_string());
    }

    fn dl_cancel(&self, id: &QString) {
        Downloads::global().cancel(&id.to_string());
    }

    fn dl_remove(&self, id: &QString, delete_file: bool) {
        Downloads::global().remove(&id.to_string(), delete_file);
    }

    fn dl_pause_all(&self) {
        Downloads::global().pause_all();
    }

    fn dl_resume_all(&self) {
        Downloads::global().resume_all();
    }

    fn dl_clear_finished(&self) {
        Downloads::global().clear_finished();
    }

    fn dl_open(&self, id: &QString) -> bool {
        Downloads::global()
            .path_of(&id.to_string())
            .is_some_and(|p| Command::new("xdg-open").arg(p).spawn().is_ok())
    }

    fn dl_open_folder(&self, id: &QString) -> bool {
        let path = Downloads::global().path_of(&id.to_string());
        let target = path.as_deref().map(PathBuf::from);
        // Dosya yöneticisinde dosyayı seçili göster (Dolphin / Nautilus D-Bus arayüzü).
        if let Some(file) = target.as_ref().filter(|p| p.exists()) {
            if let Ok(uri) = Url::from_file_path(file) {
                let shown = Command::new("dbus-send")
                    .args([
                        "--session", "--dest=org.freedesktop.FileManager1", "--type=method_call",
                        "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1.ShowItems",
                        &format!("array:string:{uri}"), "string:",
                    ])
                    .status()
                    .is_ok_and(|s| s.success());
                if shown {
                    return true;
                }
            }
        }
        let dir = target
            .and_then(|p| p.parent().map(PathBuf::from))
            .unwrap_or_else(downloads::download_dir);
        Command::new("xdg-open").arg(dir).spawn().is_ok()
    }

    fn dl_record_browser(&self, url: &QString, path: &QString, size: i64) {
        Downloads::global().record_browser(&url.to_string(), &path.to_string(), size.max(0) as u64);
    }

    fn dl_set_connections(&self, n: i32) {
        Downloads::global().set_connections(n.max(1) as u32);
    }

    fn ytdlp_available(&self) -> bool {
        downloads::which("yt-dlp").is_some()
    }

    fn media_for(&self, url: &QString) -> QString {
        let list = media::for_page(&url.to_string());
        QString::from(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()).as_str())
    }

    fn media_forget(&self, url: &QString) {
        media::forget(&url.to_string());
    }

    fn flow_state(&self) -> QString {
        QString::from(Flow::global().state_json().as_str())
    }

    fn flow_generation(&self) -> i32 {
        Flow::global().generation() as i32
    }

    fn flow_take_unread(&self) -> i32 {
        Flow::global().take_unread() as i32
    }

    fn flow_set_enabled(&self, enabled: bool) -> bool {
        Flow::global().set_enabled(enabled)
    }

    fn flow_set_name(&self, name: &QString) {
        Flow::global().set_name(&name.to_string());
    }

    fn flow_pair_begin(&self) -> bool {
        Flow::global().pair_begin()
    }

    fn flow_set_server(&self, server: &QString) -> bool {
        Flow::global().set_server(&server.to_string())
    }

    fn flow_library_generation(&self) -> i32 {
        Flow::global().library_generation() as i32
    }

    fn flow_pair_with(&self, code: &QString) -> bool {
        Flow::global().pair_with(&code.to_string())
    }

    fn flow_remove_device(&self, id: &QString) {
        Flow::global().remove_device(&id.to_string());
    }

    fn flow_items(&self) -> QString {
        QString::from(Flow::global().items_json().as_str())
    }

    fn flow_send(&self, target: &QString, kind: &QString, title: &QString, url: &QString, text: &QString) -> bool {
        Flow::global().send(
            &target.to_string(),
            &kind.to_string(),
            &title.to_string(),
            &url.to_string(),
            &text.to_string(),
        )
    }

    fn flow_delete_item(&self, id: &QString) {
        Flow::global().delete_item(&id.to_string());
    }

    fn flow_clear(&self) {
        Flow::global().clear_items();
    }

    fn flow_remote_tabs(&self) -> QString {
        QString::from(Flow::global().remote_tabs_json().as_str())
    }

    fn flow_refresh_tabs(&self) {
        Flow::global().refresh_tabs();
    }

    fn flow_set_local_tabs(&self, json: &QString) {
        if let Ok(tabs) = serde_json::from_str::<Vec<TabRef>>(&json.to_string()) {
            Flow::global().set_local_tabs(tabs);
        }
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
    fn routes_external_schemes_and_local_files() {
        assert!(external_scheme_allowed("mailto:a@b.c"));
        assert!(external_scheme_allowed("vscode://auth/callback?code=1"));
        assert!(!external_scheme_allowed("javascript:alert(1)"));
        assert!(!external_scheme_allowed("file:///etc/passwd"));
        assert!(!external_scheme_allowed("https://x.org"));
        assert_eq!(destination("/"), "file:///");
        let json = resolve_request(ipc::Request {
            urls: vec!["mailto:a@b.c".into(), "lifeos.com.tr".into()],
            ..ipc::Request::default()
        });
        assert!(json.contains("external:mailto:a@b.c"));
        assert!(json.contains("https://lifeos.com.tr"));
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
    fn embeds_native_avukatos_and_uyap_bridge() {
        let script = include_str!("scripts/avukatos_bridge.js");
        assert!(script.contains("avukatos-uyap-v1"));
        assert!(script.contains("dataset.avukatosUyap"));
        assert!(script.contains("gezerAvukatos"));
    }
}
