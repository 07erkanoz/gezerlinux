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
    env, fs,
    path::{Path, PathBuf},
    process::Command,
};

#[derive(Serialize, Clone, Debug)]
pub struct Source {
    /// Kaynağın dosya yolu; içe aktarırken kimlik olarak geri gelir.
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

fn home() -> Option<PathBuf> {
    env::var_os("HOME").map(PathBuf::from)
}

fn config_home() -> Option<PathBuf> {
    env::var_os("XDG_CONFIG_HOME").map(PathBuf::from).or_else(|| home().map(|h| h.join(".config")))
}

const CHROMIUM: &[(&str, &[&str], &str)] = &[
    // (ad, ~/.config altındaki dizinler, flatpak kimliği)
    ("Google Chrome", &["google-chrome", "google-chrome-beta", "google-chrome-unstable"], "com.google.Chrome"),
    ("Chromium", &["chromium"], "org.chromium.Chromium"),
    ("Brave", &["BraveSoftware/Brave-Browser", "BraveSoftware/Brave-Browser-Beta"], "com.brave.Browser"),
    ("Microsoft Edge", &["microsoft-edge", "microsoft-edge-beta", "microsoft-edge-dev"], "com.microsoft.Edge"),
    ("Vivaldi", &["vivaldi", "vivaldi-snapshot"], "com.vivaldi.Vivaldi"),
    ("Opera", &["opera", "opera-beta", "opera-developer"], "com.opera.Opera"),
    ("Yandex Browser", &["yandex-browser", "yandex-browser-beta"], "ru.yandex.Browser"),
    ("Thorium", &["thorium"], ""),
];

const FIREFOX: &[(&str, &[&str], &str, &str)] = &[
    // (ad, ev altındaki dizinler, flatpak kimliği, flatpak içindeki dizin)
    ("Firefox", &[".mozilla/firefox"], "org.mozilla.firefox", ".mozilla/firefox"),
    ("LibreWolf", &[".librewolf"], "io.gitlab.librewolf-community", ".librewolf"),
    ("Zen", &[".zen"], "app.zen_browser.zen", ".zen"),
    ("Floorp", &[".floorp"], "one.ablaze.floorp", ".floorp"),
    ("Waterfox", &[".waterfox"], "net.waterfox.waterfox", ".waterfox"),
];

/// Bilgisayardaki tarayıcı profillerini, yer imi sayılarıyla birlikte bulur.
pub fn detect() -> Vec<Source> {
    let mut out = Vec::new();
    let (Some(home), Some(config)) = (home(), config_home()) else { return out };
    for (name, dirs, flatpak) in CHROMIUM {
        let mut roots: Vec<PathBuf> = dirs.iter().map(|d| config.join(d)).collect();
        if !flatpak.is_empty() {
            roots.extend(dirs.iter().map(|d| home.join(".var/app").join(flatpak).join("config").join(d)));
        }
        for root in roots.iter().filter(|r| r.is_dir()) {
            let names = chromium_profile_names(root);
            let mut profiles: Vec<(String, PathBuf)> = Vec::new();
            // Opera profili doğrudan kökte tutar.
            if root.join("Bookmarks").is_file() {
                profiles.push((String::new(), root.join("Bookmarks")));
            }
            if let Ok(entries) = fs::read_dir(root) {
                for e in entries.flatten() {
                    let dir = e.file_name().to_string_lossy().into_owned();
                    let file = e.path().join("Bookmarks");
                    if (dir == "Default" || dir.starts_with("Profile ")) && file.is_file() {
                        let label = names.iter().find(|(d, _)| *d == dir).map(|(_, n)| n.clone()).unwrap_or(dir);
                        profiles.push((label, file));
                    }
                }
            }
            for (profile, file) in profiles {
                let count = read_chromium(&file).len();
                if count > 0 {
                    out.push(Source {
                        id: file.to_string_lossy().into_owned(),
                        browser: (*name).into(),
                        profile,
                        kind: "chromium".into(),
                        count,
                    });
                }
            }
        }
    }
    if which_sqlite().is_some() {
        for (name, dirs, flatpak, inner) in FIREFOX {
            let mut roots: Vec<PathBuf> = dirs.iter().map(|d| home.join(d)).collect();
            roots.push(home.join(".var/app").join(flatpak).join(inner));
            for root in roots.iter().filter(|r| r.is_dir()) {
                let Ok(entries) = fs::read_dir(root) else { continue };
                for e in entries.flatten() {
                    let file = e.path().join("places.sqlite");
                    if !file.is_file() {
                        continue;
                    }
                    let dir = e.file_name().to_string_lossy().into_owned();
                    let profile = dir.split_once('.').map(|(_, p)| p.to_owned()).unwrap_or(dir);
                    let count = read_firefox(&file).len();
                    if count > 0 {
                        out.push(Source {
                            id: file.to_string_lossy().into_owned(),
                            browser: (*name).into(),
                            profile,
                            kind: "firefox".into(),
                            count,
                        });
                    }
                }
            }
        }
    }
    out.sort_by(|a, b| b.count.cmp(&a.count));
    out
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
    let source = detect().into_iter().find(|s| s.id == id)?;
    let path = Path::new(&source.id);
    Some(if source.kind == "firefox" { read_firefox(path) } else { read_chromium(path) })
}

#[cfg(test)]
mod tests {
    use super::*;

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
