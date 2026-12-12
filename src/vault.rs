use serde::{Deserialize, Serialize};
use std::{
    fs,
    io::{Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};
use url::Url;

/// Diskte saklanan şifre kasası (Android Gezer senkronizasyonuna uyumlu şema).
#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(default)]
struct VaultFile {
    version: u32,
    #[serde(rename = "neverSave")]
    never_save: Vec<String>,
    entries: Vec<StoredEntry>,
}

#[derive(Serialize, Deserialize, Clone)]
struct StoredEntry {
    id: String,
    origin: String,
    username: String,
    nonce: String,
    ciphertext: String,
    #[serde(rename = "autoLogin", default)]
    auto_login: bool,
    #[serde(rename = "updatedAt", default)]
    updated_at: u64,
}

/// Doldurma için çözülmüş kayıt (sadece eşleşen origin için kullanılır).
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
pub struct Credential {
    pub id: String,
    pub origin: String,
    pub username: String,
    pub password: String,
    #[serde(rename = "autoLogin")]
    pub auto_login: bool,
    #[serde(rename = "updatedAt")]
    pub updated_at: u64,
}

/// Arayüz listesi için şifresiz özet (şifre gösterilmez).
#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct CredentialMeta {
    pub id: String,
    pub origin: String,
    pub username: String,
    #[serde(rename = "autoLogin")]
    pub auto_login: bool,
    #[serde(rename = "updatedAt")]
    pub updated_at: u64,
}

pub fn origin_of(raw_url: &str) -> Option<String> {
    let parsed = Url::parse(raw_url.trim()).ok()?;
    if !matches!(parsed.scheme(), "http" | "https") {
        return None;
    }
    let host = parsed.host_str()?;
    let origin = match parsed.port() {
        Some(port) => format!("{}://{}:{}", parsed.scheme(), host, port),
        None => format!("{}://{}", parsed.scheme(), host),
    };
    Some(origin)
}

fn now_epoch() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

// ── RFC 8439 ChaCha20 (saf Rust, sıfır harici bağımlılık) ───────────────────

#[inline]
fn quarter_round(s: &mut [u32; 16], a: usize, b: usize, c: usize, d: usize) {
    s[a] = s[a].wrapping_add(s[b]);
    s[d] ^= s[a];
    s[d] = s[d].rotate_left(16);
    s[c] = s[c].wrapping_add(s[d]);
    s[b] ^= s[c];
    s[b] = s[b].rotate_left(12);
    s[a] = s[a].wrapping_add(s[b]);
    s[d] ^= s[a];
    s[d] = s[d].rotate_left(8);
    s[c] = s[c].wrapping_add(s[d]);
    s[b] ^= s[c];
    s[b] = s[b].rotate_left(7);
}

fn chacha20_block(key: &[u8; 32], counter: u32, nonce: &[u8; 12]) -> [u8; 64] {
    let mut state = [0u32; 16];
    state[0] = 0x6170_7865;
    state[1] = 0x3320_646e;
    state[2] = 0x7962_2d32;
    state[3] = 0x6b20_6574;
    for i in 0..8 {
        state[4 + i] = u32::from_le_bytes(key[i * 4..i * 4 + 4].try_into().unwrap());
    }
    state[12] = counter;
    for i in 0..3 {
        state[13 + i] = u32::from_le_bytes(nonce[i * 4..i * 4 + 4].try_into().unwrap());
    }
    let mut working = state;
    for _ in 0..10 {
        quarter_round(&mut working, 0, 4, 8, 12);
        quarter_round(&mut working, 1, 5, 9, 13);
        quarter_round(&mut working, 2, 6, 10, 14);
        quarter_round(&mut working, 3, 7, 11, 15);
        quarter_round(&mut working, 0, 5, 10, 15);
        quarter_round(&mut working, 1, 6, 11, 12);
        quarter_round(&mut working, 2, 7, 8, 13);
        quarter_round(&mut working, 3, 4, 9, 14);
    }
    let mut out = [0u8; 64];
    for i in 0..16 {
        let word = working[i].wrapping_add(state[i]).to_le_bytes();
        out[i * 4..i * 4 + 4].copy_from_slice(&word);
    }
    out
}

fn chacha20_apply(key: &[u8; 32], nonce: &[u8; 12], data: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(data.len());
    for (block_idx, chunk) in data.chunks(64).enumerate() {
        let keystream = chacha20_block(key, (block_idx as u32).wrapping_add(1), nonce);
        for (b, k) in chunk.iter().zip(keystream.iter()) {
            out.push(b ^ k);
        }
    }
    out
}

fn random_bytes(buf: &mut [u8]) -> std::io::Result<()> {
    let mut f = fs::File::open("/dev/urandom")?;
    f.read_exact(buf)
}

fn to_hex(bytes: &[u8]) -> String {
    let mut s = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(&mut s, "{b:02x}");
    }
    s
}

fn from_hex(hex: &str) -> Option<Vec<u8>> {
    if hex.len() % 2 != 0 {
        return None;
    }
    let mut out = Vec::with_capacity(hex.len() / 2);
    for i in (0..hex.len()).step_by(2) {
        let byte = u8::from_str_radix(&hex[i..i + 2], 16).ok()?;
        out.push(byte);
    }
    Some(out)
}

// ── Kasa deposu ──────────────────────────────────────────────────────────────

pub struct VaultStore {
    dir: PathBuf,
}

impl VaultStore {
    pub fn new(dir: PathBuf) -> Self {
        Self { dir }
    }

    fn key_path(&self) -> PathBuf {
        self.dir.join(".vault.key")
    }

    fn data_path(&self) -> PathBuf {
        self.dir.join("vault.json")
    }

    fn load_or_create_key(&self) -> std::io::Result<[u8; 32]> {
        let path = self.key_path();
        if let Ok(bytes) = fs::read(&path) {
            if bytes.len() == 32 {
                let mut key = [0u8; 32];
                key.copy_from_slice(&bytes);
                return Ok(key);
            }
        }
        fs::create_dir_all(&self.dir)?;
        let mut key = [0u8; 32];
        random_bytes(&mut key)?;
        let mut f = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&path)?;
        f.write_all(&key)?;
        f.sync_all()?;
        Ok(key)
    }

    fn read_file(&self) -> VaultFile {
        fs::read(self.data_path())
            .ok()
            .and_then(|bytes| serde_json::from_slice::<VaultFile>(&bytes).ok())
            .unwrap_or(VaultFile {
                version: 1,
                ..Default::default()
            })
    }

    fn write_file(&self, file: &VaultFile) -> std::io::Result<()> {
        fs::create_dir_all(&self.dir)?;
        let path = self.data_path();
        let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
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
            fs::rename(&tmp, &path)
        })();
        if res.is_err() {
            let _ = fs::remove_file(&tmp);
        }
        res
    }

    pub fn for_origin(&self, raw_url: &str) -> Vec<Credential> {
        let Some(origin) = origin_of(raw_url) else {
            return Vec::new();
        };
        let file = self.read_file();
        if !file.entries.iter().any(|entry| entry.origin == origin) {
            return Vec::new();
        }
        let Ok(key) = self.load_or_create_key() else {
            return Vec::new();
        };
        let mut result = Vec::new();
        for e in file.entries {
            if e.origin != origin {
                continue;
            }
            let Some(nonce_vec) = from_hex(&e.nonce) else {
                continue;
            };
            let Ok(nonce) = <[u8; 12]>::try_from(nonce_vec.as_slice()) else {
                continue;
            };
            let Some(cipher) = from_hex(&e.ciphertext) else {
                continue;
            };
            let plain = chacha20_apply(&key, &nonce, &cipher);
            if let Ok(password) = String::from_utf8(plain) {
                result.push(Credential {
                    id: e.id,
                    origin: e.origin,
                    username: e.username,
                    password,
                    auto_login: e.auto_login,
                    updated_at: e.updated_at,
                });
            }
        }
        result.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
        result
    }

    pub fn list_meta(&self) -> Vec<CredentialMeta> {
        let mut list: Vec<CredentialMeta> = self
            .read_file()
            .entries
            .into_iter()
            .map(|e| CredentialMeta {
                id: e.id,
                origin: e.origin,
                username: e.username,
                auto_login: e.auto_login,
                updated_at: e.updated_at,
            })
            .collect();
        list.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
        list
    }

    /// "save" | "update" | "none" (zaten aynı şifre kayıtlıysa veya asla listesinde ise "none")
    pub fn prompt_action(&self, raw_url: &str, username: &str, password: &str) -> &'static str {
        let username = username.trim();
        if username.is_empty() || password.is_empty() {
            return "none";
        }
        let Some(origin) = origin_of(raw_url) else {
            return "none";
        };
        let file = self.read_file();
        if file.never_save.iter().any(|o| o == &origin) {
            return "none";
        }
        let existing = self.for_origin(&origin);
        if let Some(found) = existing.iter().find(|c| c.username == username) {
            if found.password == password {
                return "none";
            }
            return "update";
        }
        "save"
    }

    pub fn save(&self, raw_url: &str, username: &str, password: &str, auto_login: bool) -> bool {
        let username = username.trim();
        if username.is_empty() || password.is_empty() {
            return false;
        }
        let Some(origin) = origin_of(raw_url) else {
            return false;
        };
        let Ok(key) = self.load_or_create_key() else {
            return false;
        };
        let mut nonce = [0u8; 12];
        if random_bytes(&mut nonce).is_err() {
            return false;
        }
        let cipher = chacha20_apply(&key, &nonce, password.as_bytes());
        let mut file = self.read_file();
        file.version = 1;
        file.never_save.retain(|o| o != &origin);
        let now = now_epoch();

        if let Some(existing) = file
            .entries
            .iter_mut()
            .find(|e| e.origin == origin && e.username == username)
        {
            existing.nonce = to_hex(&nonce);
            existing.ciphertext = to_hex(&cipher);
            existing.auto_login = auto_login;
            existing.updated_at = now;
        } else {
            let mut id_bytes = [0u8; 8];
            let _ = random_bytes(&mut id_bytes);
            file.entries.push(StoredEntry {
                id: to_hex(&id_bytes),
                origin,
                username: username.to_owned(),
                nonce: to_hex(&nonce),
                ciphertext: to_hex(&cipher),
                auto_login,
                updated_at: now,
            });
        }
        self.write_file(&file).is_ok()
    }

    pub fn set_auto_login(&self, id: &str, enabled: bool) -> bool {
        let mut file = self.read_file();
        let Some(entry) = file.entries.iter_mut().find(|e| e.id == id) else {
            return false;
        };
        entry.auto_login = enabled;
        entry.updated_at = now_epoch();
        self.write_file(&file).is_ok()
    }

    pub fn delete(&self, id: &str) -> bool {
        let mut file = self.read_file();
        let before = file.entries.len();
        file.entries.retain(|e| e.id != id);
        if file.entries.len() == before {
            return false;
        }
        self.write_file(&file).is_ok()
    }

    pub fn add_never_save(&self, raw_url: &str) -> bool {
        let Some(origin) = origin_of(raw_url) else {
            return false;
        };
        let mut file = self.read_file();
        file.version = 1;
        if !file.never_save.iter().any(|o| o == &origin) {
            file.never_save.push(origin);
        }
        self.write_file(&file).is_ok()
    }

    #[allow(dead_code)]
    pub fn exists_in(dir: &Path) -> bool {
        dir.join("vault.json").is_file()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_store(name: &str) -> VaultStore {
        let dir = std::env::temp_dir().join(format!(
            "gezer-vault-test-{}-{}",
            name,
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&dir);
        VaultStore::new(dir)
    }

    #[test]
    fn saves_encrypts_and_reads_credentials_for_origin() {
        let store = temp_store("roundtrip");
        assert_eq!(
            store.prompt_action("https://avukat.uyap.gov.tr/login", "erkan", "gizli123"),
            "save"
        );
        assert!(store.save("https://avukat.uyap.gov.tr/login", "erkan", "gizli123", true));

        // Diskte düz metin şifre olmamalı
        let raw = fs::read_to_string(store.data_path()).unwrap();
        assert!(!raw.contains("gizli123"));

        let list = store.for_origin("https://avukat.uyap.gov.tr/portal");
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].username, "erkan");
        assert_eq!(list[0].password, "gizli123");
        assert!(list[0].auto_login);

        // Aynı şifre tekrar sorulmamalı; değişirse "update" dönmeli
        assert_eq!(
            store.prompt_action("https://avukat.uyap.gov.tr/login", "erkan", "gizli123"),
            "none"
        );
        assert_eq!(
            store.prompt_action("https://avukat.uyap.gov.tr/login", "erkan", "yeni456"),
            "update"
        );

        assert!(store.set_auto_login(&list[0].id, false));
        assert!(!store.for_origin("https://avukat.uyap.gov.tr")[0].auto_login);
        assert!(store.delete(&list[0].id));
        assert!(store.for_origin("https://avukat.uyap.gov.tr").is_empty());
        let _ = fs::remove_dir_all(&store.dir);
    }

    #[test]
    fn respects_never_save_list() {
        let store = temp_store("never");
        assert!(store.add_never_save("https://banka.example.com/giris"));
        assert_eq!(
            store.prompt_action("https://banka.example.com/giris", "ali", "sifre"),
            "none"
        );
        let _ = fs::remove_dir_all(&store.dir);
    }
}
