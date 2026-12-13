//! Bilgisayardaki diğer tarayıcıları bulup yer imlerini okur.
//!
//! Chrome ailesi (Chrome, Chromium, Brave, Edge, Vivaldi, Opera, Yandex, Thorium) yer
//! imlerini profil dizinindeki `Bookmarks` JSON dosyasında tutar. Firefox ailesi (Firefox,
//! LibreWolf, Zen, Floorp, Waterfox) `places.sqlite` içinde tutar; o, tarayıcı açıkken de
//! okunabilsin diye `sqlite3` ile salt okunur ve değişmez (immutable) açılır. Flatpak
//! kurulumları da aranır. Hiçbir dosyaya yazılmaz.

use serde::Serialize;
use serde_json::Value;
use std::{
    collections::HashSet,
    env, fs,
    path::{Path, PathBuf},
    process::Command,
};

#[derive(Serialize, Clone, Debug)]
pub struct Source {
    /// Kaynağın dosya yolu; aktarılabilir profili olmayan tarayıcılar için boş.
    pub id: String,
    pub browser: String,
    pub profile: String,
    pub kind: String,
    pub count: usize,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Entry {
    pub title: String,
    pub url: String,
    pub folder: String,
}

const CHROMIUM: &[(&str, &[&str], &str, &[&str])] = &[
    // (ad, config dizinleri, Flatpak kimliği, çalıştırılabilir dosyalar)
    (
        "Google Chrome",
        &[
            "google-chrome",
            "google-chrome-beta",
            "google-chrome-unstable",
        ],
        "com.google.Chrome",
        &[
            "google-chrome",
            "google-chrome-stable",
            "google-chrome-beta",
            "google-chrome-unstable",
        ],
    ),
    (
        "Chromium",
        &["chromium"],
        "org.chromium.Chromium",
        &["chromium", "chromium-browser"],
    ),
    (
        "Brave",
        &[
            "BraveSoftware/Brave-Browser",
            "BraveSoftware/Brave-Browser-Beta",
        ],
        "com.brave.Browser",
        &["brave", "brave-browser", "brave-browser-beta"],
    ),
    (
        "Microsoft Edge",
        &[
            "microsoft-edge",
            "microsoft-edge-beta",
            "microsoft-edge-dev",
        ],
        "com.microsoft.Edge",
        &[
            "microsoft-edge",
            "microsoft-edge-stable",
            "microsoft-edge-beta",
            "microsoft-edge-dev",
        ],
    ),
    (
        "Vivaldi",
        &["vivaldi", "vivaldi-snapshot"],
        "com.vivaldi.Vivaldi",
        &["vivaldi", "vivaldi-stable", "vivaldi-snapshot"],
    ),
    (
        "Opera",
        &["opera", "opera-beta", "opera-developer"],
        "com.opera.Opera",
        &["opera", "opera-stable", "opera-beta", "opera-developer"],
    ),
    (
        "Yandex Browser",
        &["yandex-browser", "yandex-browser-beta"],
        "ru.yandex.Browser",
        &[
            "yandex-browser",
            "yandex-browser-stable",
            "yandex-browser-beta",
        ],
    ),
    ("Thorium", &["thorium"], "", &["thorium", "thorium-browser"]),
];

const FIREFOX: &[(&str, &str, &str, &[&str])] = &[
    // (ad, ev ve Flatpak içindeki dizin, Flatpak kimliği, çalıştırılabilir dosyalar)
    (
        "Firefox",
        ".mozilla/firefox",
        "org.mozilla.firefox",
        &["firefox", "firefox-esr", "firefox-developer-edition"],
    ),
    (
        "LibreWolf",
        ".librewolf",
        "io.gitlab.librewolf-community",
        &["librewolf"],
    ),
    (
        "Zen",
        ".zen",
        "app.zen_browser.zen",
        &["zen", "zen-browser"],
    ),
    ("Floorp", ".floorp", "one.ablaze.floorp", &["floorp"]),
    (
        "Waterfox",
        ".waterfox",
        "net.waterfox.waterfox",
        &["waterfox"],
    ),
];

fn absolute_env(key: &str) -> Option<PathBuf> {
    env::var_os(key)
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
}

fn local_sources() -> Vec<Source> {
    let Some(home) = absolute_env("HOME") else {
        return Vec::new();
    };
    let user_flatpak = home.join(".local/share/flatpak");
    let data_flatpak = absolute_env("XDG_DATA_HOME").map(|path| path.join("flatpak"));
    let system_flatpak =
        absolute_env("FLATPAK_SYSTEM_DIR").unwrap_or_else(|| PathBuf::from("/var/lib/flatpak"));
    let config = absolute_env("XDG_CONFIG_HOME");
    let installed = |commands: &[&str], flatpak: &str| {
        commands
            .iter()
            .any(|command| crate::downloads::which(command).is_some())
            || !flatpak.is_empty()
                && [
                    Some(&user_flatpak),
                    data_flatpak.as_ref(),
                    Some(&system_flatpak),
                ]
                .into_iter()
                .flatten()
                .any(|dir| {
                    dir.join("app")
                        .join(flatpak)
                        .join("current/active/metadata")
                        .is_file()
                })
    };
    find_sources(&home, config.as_deref(), installed)
}

fn find_sources(
    home: &Path,
    config: Option<&Path>,
    installed: impl Fn(&[&str], &str) -> bool,
) -> Vec<Source> {
    let standard_config = home.join(".config");
    let config = config.unwrap_or(&standard_config);
    let flatpak_apps = home.join(".var/app");
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for (name, dirs, flatpak, commands) in CHROMIUM {
        let first = out.len();
        // A separate Gezer profile can set XDG_CONFIG_HOME without moving other browsers.
        let roots = dirs.iter().flat_map(|dir| {
            [
                Some(config.join(dir)),
                (config != standard_config).then(|| standard_config.join(dir)),
                (!flatpak.is_empty()).then(|| flatpak_apps.join(flatpak).join("config").join(dir)),
            ]
            .into_iter()
            .flatten()
        });
        for root in roots.filter(|root| root.is_dir()) {
            let names = chromium_profile_names(&root);
            let mut add = |profile: String, path: &Path| {
                let Some(file) = chromium_bookmark_files(path).into_iter().find(|file| file.is_file())
                else {
                    return;
                };
                if seen.insert(fs::canonicalize(&file).unwrap_or_else(|_| file.clone())) {
                    out.push(Source {
                        id: file.to_string_lossy().into_owned(),
                        browser: (*name).into(),
                        profile,
                        kind: "chromium".into(),
                        count: 0,
                    });
                }
            };
            // Opera can keep its bookmarks in the browser root or in Default.
            add(String::new(), &root);
            if let Ok(entries) = fs::read_dir(&root) {
                for entry in entries.flatten() {
                    let dir = entry.file_name().to_string_lossy().into_owned();
                    if dir == "Default"
                        || dir.starts_with("Profile ")
                        || names.iter().any(|(key, _)| *key == dir)
                    {
                        let label = names
                            .iter()
                            .find(|(key, _)| *key == dir)
                            .map(|(_, label)| label.clone())
                            .unwrap_or(dir);
                        add(label, &entry.path());
                    }
                }
            }
        }
        if out.len() == first && installed(commands, flatpak) {
            out.push(empty_source(name, "chromium"));
        }
    }

    for (name, dir, flatpak, commands) in FIREFOX {
        let first = out.len();
        for root in [home.join(dir), flatpak_apps.join(flatpak).join(dir)] {
            let Ok(entries) = fs::read_dir(&root) else {
                continue;
            };
            for entry in entries.flatten() {
                let file = entry.path().join("places.sqlite");
                if !file.is_file()
                    || !seen.insert(fs::canonicalize(&file).unwrap_or_else(|_| file.clone()))
                {
                    continue;
                }
                let dir = entry.file_name().to_string_lossy().into_owned();
                let profile = dir
                    .split_once('.')
                    .map(|(_, label)| label.to_owned())
                    .unwrap_or(dir);
                out.push(Source {
                    id: file.to_string_lossy().into_owned(),
                    browser: (*name).into(),
                    profile,
                    kind: "firefox".into(),
                    count: 0,
                });
            }
        }
        if out.len() == first && installed(commands, flatpak) {
            out.push(empty_source(name, "firefox"));
        }
    }
    out
}

fn empty_source(browser: &str, kind: &str) -> Source {
    Source {
        id: String::new(),
        browser: browser.into(),
        profile: String::new(),
        kind: kind.into(),
        count: 0,
    }
}

fn chromium_bookmark_files(profile: &Path) -> [PathBuf; 2] {
    [profile.join("Bookmarks"), profile.join("AccountBookmarks")]
}

fn read_source(source: &Source) -> Vec<Entry> {
    let path = Path::new(&source.id);
    if source.kind == "firefox" {
        return read_firefox(path);
    }
    let Some(profile) = path.parent() else {
        return Vec::new();
    };
    let mut seen = HashSet::new();
    chromium_bookmark_files(profile)
        .iter()
        .filter(|file| file.is_file())
        .flat_map(|file| read_chromium(file))
        .filter(|entry| seen.insert(entry.url.clone()))
        .collect()
}

/// Bilgisayardaki tarayıcıları ve tarayıcı profillerindeki yer imi sayılarını bulur.
pub fn detect() -> Vec<Source> {
    let mut sources = local_sources();
    for source in &mut sources {
        if !source.id.is_empty() {
            source.count = read_source(source).len();
        }
    }
    sources.sort_by(|a, b| {
        b.count
            .cmp(&a.count)
            .then_with(|| a.browser.cmp(&b.browser))
            .then_with(|| a.profile.cmp(&b.profile))
            .then_with(|| a.id.cmp(&b.id))
    });
    sources
}

/// `Local State` içindeki profil adları ("Default" → "Kişisel").
fn chromium_profile_names(root: &Path) -> Vec<(String, String)> {
    fs::read(root.join("Local State"))
        .ok()
        .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
        .and_then(|v| v.pointer("/profile/info_cache").and_then(Value::as_object).cloned())
        .map(|cache| {
            cache
                .iter()
                .filter_map(|(dir, info)| info.get("name").and_then(Value::as_str).map(|n| (dir.clone(), n.to_owned())))
                .collect()
        })
        .unwrap_or_default()
}

fn web(url: &str) -> bool {
    url.starts_with("https://") || url.starts_with("http://")
}

pub fn read_chromium(file: &Path) -> Vec<Entry> {
    let Some(doc) = fs::read(file).ok().and_then(|b| serde_json::from_slice::<Value>(&b).ok()) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    fn walk(node: &Value, folder: &str, out: &mut Vec<Entry>) {
        match node.get("type").and_then(Value::as_str) {
            Some("url") => {
                let url = node.get("url").and_then(Value::as_str).unwrap_or("");
                if web(url) {
                    let title = node.get("name").and_then(Value::as_str).unwrap_or("").trim();
                    out.push(Entry {
                        title: if title.is_empty() { url.to_owned() } else { title.chars().take(300).collect() },
                        url: url.to_owned(),
                        folder: folder.to_owned(),
                    });
                }
            }
            Some("folder") => {
                let name = node.get("name").and_then(Value::as_str).unwrap_or("");
                let sub = if folder.is_empty() { name.to_owned() } else { format!("{folder}/{name}") };
                for child in node.get("children").and_then(Value::as_array).into_iter().flatten() {
                    walk(child, &sub, out);
                }
            }
            _ => {}
        }
    }
    if let Some(roots) = doc.get("roots").and_then(Value::as_object) {
        for (key, root) in roots {
            if key == "custom_root" {
                // Opera keeps user folders and Speed Dial outside the standard Chromium roots.
                for key in ["userRoot", "unsorted"] {
                    if let Some(folder) = root.get(key) {
                        walk(folder, "", &mut out);
                    }
                }
                if let Some(children) = root.pointer("/speedDial/children").and_then(Value::as_array) {
                    for child in children {
                        walk(child, "Hızlı Erişim", &mut out);
                    }
                }
                continue;
            }
            // Kök klasörlerin (Yer işareti çubuğu, Diğer, Mobil) adı klasör yoluna girmez.
            let base = if key == "bookmark_bar" { "" } else { root.get("name").and_then(Value::as_str).unwrap_or("") };
            for child in root.get("children").and_then(Value::as_array).into_iter().flatten() {
                walk(child, base, &mut out);
            }
        }
    }
    out
}

fn which_sqlite() -> Option<PathBuf> {
    env::var_os("PATH")?
        .to_str()?
        .split(':')
        .map(|d| Path::new(d).join("sqlite3"))
        .find(|p| p.is_file())
}

pub fn read_firefox(file: &Path) -> Vec<Entry> {
    let Some(sqlite) = which_sqlite() else { return Vec::new() };
    // Firefox açıkken veritabanı kilitlidir: immutable=1 kilit beklemeden son kaydedilmiş hâli okur.
    let uri = format!(
        "file:{}?immutable=1",
        file.to_string_lossy().replace('%', "%25").replace('?', "%3f").replace('#', "%23")
    );
    let sql = "SELECT b.title AS title, p.url AS url, \
               CASE WHEN f.parent IN (0, 1) THEN '' ELSE COALESCE(f.title, '') END AS folder \
               FROM moz_bookmarks b JOIN moz_places p ON p.id = b.fk \
               LEFT JOIN moz_bookmarks f ON f.id = b.parent \
               WHERE b.type = 1 AND (p.url LIKE 'https://%' OR p.url LIKE 'http://%') \
               ORDER BY b.parent, b.position;";
    let Ok(output) = Command::new(sqlite).args(["-readonly", "-json", &uri, sql]).output() else {
        return Vec::new();
    };
    if !output.status.success() {
        return Vec::new();
    }
    serde_json::from_slice::<Vec<Value>>(&output.stdout)
        .unwrap_or_default()
        .into_iter()
        .filter_map(|row| {
            let url = row.get("url")?.as_str()?.to_owned();
            let title = row.get("title").and_then(Value::as_str).unwrap_or("").trim();
            Some(Entry {
                title: if title.is_empty() { url.clone() } else { title.chars().take(300).collect() },
                url,
                folder: row.get("folder").and_then(Value::as_str).unwrap_or("").to_owned(),
            })
        })
        .filter(|e| web(&e.url))
        .collect()
}

/// `detect()` ile bulunmuş bir kaynağı okur; listede olmayan yol kabul edilmez.
pub fn read(id: &str) -> Option<Vec<Entry>> {
    if id.is_empty() {
        return None;
    }
    local_sources()
        .into_iter()
        .find(|source| source.id == id)
        .map(|source| read_source(&source))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_host_profiles_from_an_isolated_config_and_lists_installed_browsers_without_bookmarks()
    {
        let home = env::temp_dir().join(format!("gezer-import-xdg-{}", std::process::id()));
        let config = home.join("gezer-preview");
        let opera = home.join(".config/opera/Default");
        fs::create_dir_all(&opera).unwrap();
        fs::write(
            opera.join("Bookmarks"),
            r#"{"roots":{"bookmark_bar":{"children":[
            {"type":"url","name":"Örnek","url":"https://example.org/"}
        ]}}}"#,
        )
        .unwrap();
        let sources = find_sources(&home, Some(&config), |commands, _| {
            commands.contains(&"google-chrome")
        });
        let opera = sources.iter().find(|s| s.browser == "Opera").unwrap();
        assert_eq!(read_source(opera).len(), 1);
        let chrome = sources
            .iter()
            .find(|s| s.browser == "Google Chrome")
            .unwrap();
        assert!(chrome.id.is_empty());
        assert_eq!(chrome.count, 0);
        assert_eq!(sources.len(), 2);
        assert!(read("").is_none());
        fs::remove_dir_all(home).unwrap();
    }

    #[test]
    fn finds_chrome_account_bookmarks_and_merges_them_with_local_bookmarks() {
        let home = env::temp_dir().join(format!("gezer-chrome-account-{}", std::process::id()));
        let profile = home.join(".config/google-chrome/Default");
        fs::create_dir_all(&profile).unwrap();
        let account = profile.join("AccountBookmarks");
        fs::write(
            &account,
            r#"{"roots":{"bookmark_bar":{"children":[
                {"type":"url","name":"Hesap","url":"https://example.org/"},
                {"type":"url","name":"Yalnız hesapta","url":"https://example.com/"}
            ]}}}"#,
        ).unwrap();
        let sources = find_sources(&home, None, |_, _| false);
        assert_eq!(sources.len(), 1);
        assert_eq!(Path::new(&sources[0].id), account);
        assert_eq!(read_source(&sources[0]).len(), 2);

        fs::write(
            profile.join("Bookmarks"),
            r#"{"roots":{"bookmark_bar":{"children":[
                {"type":"url","name":"Yerel","url":"https://example.org/"},
                {"type":"url","name":"Yalnız yerelde","url":"https://example.net/"}
            ]}}}"#,
        ).unwrap();
        let sources = find_sources(&home, None, |_, _| false);
        assert_eq!(sources.len(), 1);
        let entries = read_source(&sources[0]);
        assert_eq!(entries.len(), 3);
        assert_eq!(entries[0].title, "Yerel");
        fs::remove_dir_all(home).unwrap();
    }

    #[test]
    fn reads_opera_speed_dial_and_user_bookmarks_without_trash() {
        let dir = env::temp_dir().join(format!("gezer-opera-custom-root-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let file = dir.join("Bookmarks");
        fs::write(&file, r#"{"roots":{"custom_root":{
            "speedDial":{"type":"folder","name":"Speed Dials","children":[
                {"type":"folder","name":"İş","children":[{"type":"url","name":"Örnek","url":"https://example.org/"}]}
            ]},
            "userRoot":{"type":"folder","name":"Yer İmleri","children":[
                {"type":"url","name":"Kitaplık","url":"https://example.com/"}
            ]},
            "trash":{"type":"folder","name":"Çöp","children":[
                {"type":"url","name":"Silindi","url":"https://example.net/"}
            ]}
        }}}"#).unwrap();
        let entries = read_chromium(&file);
        assert_eq!(entries.len(), 2);
        assert!(entries.iter().any(|entry| entry.folder == "Hızlı Erişim/İş"));
        assert!(entries.iter().any(|entry| entry.folder == "Yer İmleri"));
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn reads_firefox_places_database() {
        if which_sqlite().is_none() {
            return;
        }
        let dir = env::temp_dir().join(format!("gezer-ff-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let db = dir.join("places.sqlite");
        let sql = "CREATE TABLE moz_places(id INTEGER PRIMARY KEY, url TEXT);\
                   CREATE TABLE moz_bookmarks(id INTEGER PRIMARY KEY, type INT, fk INT, parent INT, position INT, title TEXT);\
                   INSERT INTO moz_bookmarks VALUES(1,2,NULL,0,0,'');\
                   INSERT INTO moz_bookmarks VALUES(3,2,NULL,1,0,'toolbar');\
                   INSERT INTO moz_bookmarks VALUES(7,2,NULL,3,0,'Hukuk');\
                   INSERT INTO moz_places VALUES(1,'https://lifeos.com.tr/'),(2,'https://avukat.uyap.gov.tr/'),(3,'place:sort=8');\
                   INSERT INTO moz_bookmarks VALUES(10,1,1,3,0,'LifeOS'),(11,1,2,7,0,'UYAP'),(12,1,3,3,1,'Son');";
        let ok = Command::new(which_sqlite().unwrap()).arg(&db).arg(sql).status().unwrap().success();
        assert!(ok);
        let list = read_firefox(&db);
        assert_eq!(list.len(), 2, "{list:?}");
        assert_eq!(list.iter().find(|e| e.title == "LifeOS").unwrap().folder, "");
        assert_eq!(list.iter().find(|e| e.title == "UYAP").unwrap().folder, "Hukuk");
        let _ = fs::remove_dir_all(dir);
    }

    /// Bu bilgisayardaki tarayıcıları listeler: `cargo test -- --ignored --nocapture detects_local`
    #[test]
    #[ignore]
    fn detects_local_browsers() {
        for s in detect() {
            println!("{} · {} · {} yer imi · {}", s.browser, s.profile, s.count, s.kind);
        }
    }

    #[test]
    fn reads_chromium_bookmarks_with_folders() {
        let dir = env::temp_dir().join(format!("gezer-import-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let file = dir.join("Bookmarks");
        fs::write(
            &file,
            r#"{"roots":{
                "bookmark_bar":{"name":"Yer işareti çubuğu","type":"folder","children":[
                    {"type":"url","name":"LifeOS","url":"https://lifeos.com.tr/"},
                    {"type":"folder","name":"Hukuk","children":[
                        {"type":"url","name":"UYAP","url":"https://avukat.uyap.gov.tr/"},
                        {"type":"url","name":"x","url":"javascript:alert(1)"}]}]},
                "other":{"name":"Diğer yer işaretleri","type":"folder","children":[
                    {"type":"url","name":"","url":"https://ornek.tr/"}]}}}"#,
        )
        .unwrap();
        let list = read_chromium(&file);
        assert_eq!(list.len(), 3);
        assert_eq!(list[0], Entry { title: "LifeOS".into(), url: "https://lifeos.com.tr/".into(), folder: String::new() });
        assert_eq!(list[1].folder, "Hukuk");
        assert_eq!(list[2].title, "https://ornek.tr/");
        assert_eq!(list[2].folder, "Diğer yer işaretleri");
        let _ = fs::remove_dir_all(dir);
    }
}
