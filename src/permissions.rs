use serde::{Deserialize, Serialize};
use std::{collections::HashMap, fs, io::Write, os::unix::fs::OpenOptionsExt, path::PathBuf};
use url::Url;

#[derive(Serialize, Deserialize, Default, Clone)]
struct PermissionsFile {
    /// origin -> (permission_kind -> "allow" | "deny")
    sites: HashMap<String, HashMap<String, String>>,
}

pub struct PermissionStore {
    path: PathBuf,
}

pub fn origin_of(raw: &str) -> Option<String> {
    let u = Url::parse(raw.trim()).ok()?;
    if !matches!(u.scheme(), "http" | "https") {
        return None;
    }
    let host = u.host_str()?;
    Some(match u.port() {
        Some(p) => format!("{}://{}:{}", u.scheme(), host, p),
        None => format!("{}://{}", u.scheme(), host),
    })
}

impl PermissionStore {
    pub fn new(dir: PathBuf) -> Self {
        Self {
            path: dir.join("permissions.json"),
        }
    }

    fn read(&self) -> PermissionsFile {
        fs::read(&self.path)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default()
    }

    fn write(&self, file: &PermissionsFile) -> bool {
        if let Some(parent) = self.path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let tmp = self
            .path
            .with_extension(format!("{}.tmp", std::process::id()));
        let res = (|| -> std::io::Result<()> {
            let mut f = fs::OpenOptions::new()
                .write(true)
                .create(true)
                .truncate(true)
                .mode(0o600)
                .open(&tmp)?;
            serde_json::to_writer(&mut f, file)?;
            f.flush()?;
            f.sync_all()?;
            fs::rename(&tmp, &self.path)
        })();
        if res.is_err() {
            let _ = fs::remove_file(&tmp);
        }
        res.is_ok()
    }

    /// "allow" | "deny" | "ask"
    pub fn get(&self, url: &str, kind: &str) -> String {
        if !matches!(kind, "camera" | "microphone") {
            return "ask".into();
        }
        let Some(origin) = origin_of(url) else {
            return "ask".into();
        };
        let file = self.read();
        file.sites
            .get(&origin)
            .and_then(|m| m.get(kind))
            .cloned()
            .unwrap_or_else(|| "ask".into())
    }

    pub fn set(&self, url: &str, kind: &str, decision: &str) -> bool {
        if !matches!(kind, "camera" | "microphone") {
            return false;
        }
        let Some(origin) = origin_of(url) else {
            return false;
        };
        let mut file = self.read();
        if decision == "ask" {
            if let Some(m) = file.sites.get_mut(&origin) {
                m.remove(kind);
                if m.is_empty() {
                    file.sites.remove(&origin);
                }
            }
        } else if decision == "allow" || decision == "deny" {
            file.sites
                .entry(origin)
                .or_default()
                .insert(kind.to_owned(), decision.to_owned());
        } else {
            return false;
        }
        self.write(&file)
    }

    pub fn take_legacy(&self) -> HashMap<String, HashMap<String, String>> {
        let mut file = self.read();
        let mut migrated = HashMap::new();
        for (origin, entries) in &mut file.sites {
            for kind in ["notifications", "geolocation", "clipboard"] {
                if let Some(decision) = entries.remove(kind) {
                    migrated
                        .entry(origin.clone())
                        .or_insert_with(HashMap::new)
                        .insert(kind.to_string(), decision);
                }
            }
        }
        if !migrated.is_empty() {
            file.sites.retain(|_, entries| !entries.is_empty());
            let _ = self.write(&file);
        }
        migrated
    }
}
