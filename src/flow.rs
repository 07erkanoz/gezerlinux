//! Gezer Akış ve eşitleme: yer imleri, notlar, açık sekmeler ("kaldığın yerden devam
//! et") ve paylaşımlar, LifeOS sunucusu (ön tanımlı avukathesap.com) üzerinden.
//!
//! Uçtan uca şifreli: cihazlar bir "eşitleme halkası" (group) kurar. Halkanın 32 baytlık
//! anahtarı yalnız cihazlarda durur ve eşleştirme QR kodunda taşınır; sunucu yalnız
//! ChaCha20-Poly1305 ile şifrelenmiş blokları saklar, içeriği okuyamaz ve değiştiremez.
//!
//! Eşleştirme kodu:
//!   gezer-esitle://katil?s=<sunucu>&g=<halka>&k=<anahtar b64url>&j=<tek kullanımlık giriş>
//! Sunucu uçları ve veri biçimleri: docs/AKIS-PROTOKOLU.md

use base64::{
    Engine,
    engine::general_purpose::{STANDARD as B64, URL_SAFE_NO_PAD as B64URL},
};
use chacha20poly1305::{
    ChaCha20Poly1305, Key, KeyInit, Nonce,
    aead::{Aead, Payload},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::{HashMap, hash_map::DefaultHasher},
    env, fs,
    hash::{Hash, Hasher},
    io::{Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::PathBuf,
    sync::{
        Condvar, Mutex, OnceLock,
        atomic::{AtomicBool, AtomicU32, Ordering},
    },
    thread,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use url::Url;

use crate::library::{LibraryStore, SyncBundle};
use crate::vault::VaultSync;

pub const DEFAULT_SERVER: &str = "https://avukathesap.com";
const API: &str = "/api/gezer/v1";
const MAX_ITEMS: usize = 500;
const SYNC_EVERY: Duration = Duration::from_secs(60);
const LIB_KEY: &str = "lib";
const VAULT_KEY: &str = "vault";

fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

fn random_bytes<const N: usize>() -> [u8; N] {
    let mut buf = [0u8; N];
    if let Ok(mut f) = fs::File::open("/dev/urandom") {
        let _ = f.read_exact(&mut buf);
    }
    buf
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn random_id() -> String {
    hex(&random_bytes::<8>())
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
pub struct Device {
    pub id: String,
    pub name: String,
    pub platform: String,
    #[serde(rename = "lastSeen")]
    pub last_seen: u64,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
pub struct Item {
    pub id: String,
    pub kind: String, // link | text | note | quote | tab
    pub title: String,
    pub url: String,
    pub text: String,
    /// Gönderen cihazın adı; bu cihazdan gönderildiyse boş.
    pub from: String,
    #[serde(rename = "fromId")]
    pub from_id: String,
    /// Yalnız bu cihaza gönderildiyse onun kimliği; boşsa halkadaki herkese.
    pub target: String,
    /// Gönderildiği cihazların adları (yalnız giden öğelerde, gösterim için).
    pub to: Vec<String>,
    pub at: u64,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default, Hash)]
#[serde(default)]
pub struct TabRef {
    pub url: String,
    pub title: String,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
pub struct RemoteTabs {
    #[serde(rename = "deviceId")]
    pub device_id: String,
    pub name: String,
    pub platform: String,
    pub at: u64,
    pub tabs: Vec<TabRef>,
}

/// Bu cihazın sunucudaki halka üyeliği.
#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
struct Link {
    server: String,
    group: String,
    key: String,
    device: String,
    token: String,
}

impl Link {
    fn key(&self) -> Option<[u8; 32]> {
        decode_key(&self.key)
    }
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
struct FlowFile {
    #[serde(rename = "deviceName")]
    device_name: String,
    enabled: bool,
    server: String,
    link: Option<Link>,
    devices: Vec<Device>,
    items: Vec<Item>,
    outbox: Vec<Item>,
    #[serde(rename = "remoteTabs")]
    remote_tabs: Vec<RemoteTabs>,
    #[serde(rename = "libVer")]
    lib_ver: u64,
    #[serde(rename = "libHash")]
    lib_hash: u64,
    #[serde(rename = "vaultVer")]
    vault_ver: u64,
    #[serde(rename = "vaultHash")]
    vault_hash: u64,
    #[serde(rename = "tabsHash")]
    tabs_hash: u64,
    #[serde(rename = "itemSeq")]
    item_seq: u64,
    #[serde(rename = "blobVers")]
    blob_vers: HashMap<String, u64>,
    #[serde(rename = "lastSync")]
    last_sync: u64,
}

#[derive(Clone, Default, Serialize)]
struct Pairing {
    code: String,
    qr: String,
    expires: u64,
}

pub struct Flow {
    file: Mutex<FlowFile>,
    path: Option<PathBuf>,
    local_tabs: Mutex<Vec<TabRef>>,
    pairing: Mutex<Option<Pairing>>,
    busy: AtomicBool,
    started: AtomicBool,
    wake: (Mutex<bool>, Condvar),
    generation: AtomicU32,
    library_generation: AtomicU32,
    unread: AtomicU32,
    last_error: Mutex<String>,
    /// Testlerde ayrı bir kitaplık; normalde tarayıcının kitaplığı kullanılır.
    library: Option<&'static LibraryStore>,
}

static FLOW: OnceLock<Flow> = OnceLock::new();

fn config_path() -> Option<PathBuf> {
    let base = env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .or_else(|| env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))?;
    Some(base.join("gezer").join("flow.json"))
}

fn default_device_name() -> String {
    let host = fs::read_to_string("/etc/hostname").unwrap_or_default();
    let host = host.trim();
    if host.is_empty() { "Gezer (Linux)".into() } else { format!("Gezer · {host}") }
}

fn decode_key(text: &str) -> Option<[u8; 32]> {
    let bytes = B64URL.decode(text.trim_end_matches('=')).or_else(|_| B64.decode(text)).ok()?;
    bytes.try_into().ok()
}

fn aad(group: &str, scope: &str) -> String {
    format!("gezer/1|{group}|{scope}")
}

/// Şifreli blok: base64(nonce[12] ‖ şifreli metin ‖ etiket[16]).
pub fn seal(key: &[u8; 32], aad: &str, plain: &[u8]) -> String {
    let cipher = ChaCha20Poly1305::new(Key::from_slice(key));
    let nonce = random_bytes::<12>();
    let sealed = cipher
        .encrypt(Nonce::from_slice(&nonce), Payload { msg: plain, aad: aad.as_bytes() })
        .unwrap_or_default();
    let mut out = nonce.to_vec();
    out.extend_from_slice(&sealed);
    B64.encode(out)
}

pub fn open(key: &[u8; 32], aad: &str, data: &str) -> Option<Vec<u8>> {
    let raw = B64.decode(data).ok()?;
    if raw.len() < 12 + 16 {
        return None;
    }
    let cipher = ChaCha20Poly1305::new(Key::from_slice(key));
    cipher
        .decrypt(Nonce::from_slice(&raw[..12]), Payload { msg: &raw[12..], aad: aad.as_bytes() })
        .ok()
}

fn clean_server(raw: &str) -> Option<String> {
    let url = Url::parse(raw.trim()).ok()?;
    let local = matches!(url.host_str(), Some("localhost" | "127.0.0.1" | "[::1]"));
    if !(url.scheme() == "https" || (url.scheme() == "http" && local)) || url.host_str().is_none() {
        return None;
    }
    if !url.username().is_empty() || url.password().is_some() || url.query().is_some() {
        return None;
    }
    Some(url.as_str().trim_end_matches('/').to_owned())
}

fn web_url(url: &str) -> bool {
    Url::parse(url).is_ok_and(|u| matches!(u.scheme(), "http" | "https"))
}

fn clean_items(items: Vec<Item>, from: &Device) -> Vec<Item> {
    items
        .into_iter()
        .filter(|i| matches!(i.kind.as_str(), "link" | "text" | "note" | "quote" | "tab"))
        .map(|i| Item {
            id: if i.id.len() <= 40 && !i.id.is_empty() { i.id } else { random_id() },
            kind: i.kind,
            title: i.title.chars().take(300).collect(),
            url: if web_url(&i.url) { i.url } else { String::new() },
            text: i.text.chars().take(20_000).collect(),
            from: from.name.clone(),
            from_id: from.id.clone(),
            target: String::new(),
            to: Vec::new(),
            at: if i.at > 0 { i.at.min(now_ms()) } else { now_ms() },
        })
        .filter(|i| !i.url.is_empty() || !i.text.trim().is_empty())
        .collect()
}

fn clean_tabs(tabs: Vec<TabRef>) -> Vec<TabRef> {
    tabs.into_iter()
        .filter(|t| web_url(&t.url))
        .take(60)
        .map(|t| TabRef { title: t.title.chars().take(200).collect(), url: t.url.chars().take(2000).collect() })
        .collect()
}

fn hash_of<T: Hash>(value: &T) -> u64 {
    let mut h = DefaultHasher::new();
    value.hash(&mut h);
    h.finish()
}

/// Yer imi ve notların içerik özeti (sıra ve dışa aktarma zamanından bağımsız).
fn library_hash(bundle: &SyncBundle) -> u64 {
    let mut b: Vec<String> = bundle
        .bookmarks
        .iter()
        .map(|b| format!("{}|{}|{}|{}|{}|{}", b.url, b.title, b.folder, b.pos, b.updated_at, b.deleted))
        .collect();
    let mut n: Vec<String> = bundle
        .notes
        .iter()
        .map(|n| format!("{}|{}|{}", n.id, n.updated_at, n.deleted))
        .collect();
    b.sort();
    n.sort();
    hash_of(&(b, n))
}

enum Reply {
    Ok(Value),
    Status(u16, Value),
}

fn request(method: &str, server: &str, path: &str, token: &str, body: Option<&Value>, timeout: u64) -> Result<Reply, String> {
    let agent = ureq::AgentBuilder::new()
        .timeout(Duration::from_secs(timeout))
        .user_agent(concat!("Gezer/", env!("CARGO_PKG_VERSION")))
        .build();
    let mut req = agent.request(method, &format!("{server}{API}{path}")).set("Accept", "application/json");
    if !token.is_empty() {
        req = req.set("Authorization", &format!("Bearer {token}"));
    }
    let result = match body {
        Some(b) => req.set("Content-Type", "application/json").send_string(&b.to_string()),
        None => req.call(),
    };
    let parse = |resp: ureq::Response| -> Value {
        resp.into_string().ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or(Value::Null)
    };
    match result {
        Ok(resp) => Ok(Reply::Ok(parse(resp))),
        Err(ureq::Error::Status(code, resp)) => Ok(Reply::Status(code, parse(resp))),
        Err(_) => Err("Eşitleme sunucusuna ulaşılamadı.".into()),
    }
}

fn server_error(code: u16, body: &Value) -> String {
    body.get("error")
        .and_then(Value::as_str)
        .map(|s| s.chars().take(160).collect())
        .unwrap_or_else(|| format!("Sunucu isteği reddetti ({code})."))
}

impl Flow {
    pub fn global() -> &'static Flow {
        FLOW.get_or_init(|| Flow::with(config_path(), None))
    }

    fn with(path: Option<PathBuf>, library: Option<&'static LibraryStore>) -> Flow {
        {
            let mut file: FlowFile = path
                .as_ref()
                .and_then(|p| fs::read(p).ok())
                .and_then(|b| serde_json::from_slice(&b).ok())
                .unwrap_or_default();
            if file.device_name.trim().is_empty() {
                file.device_name = default_device_name();
            }
            if clean_server(&file.server).is_none() {
                file.server = DEFAULT_SERVER.into();
            }
            Flow {
                file: Mutex::new(file),
                path,
                local_tabs: Mutex::new(Vec::new()),
                pairing: Mutex::new(None),
                busy: AtomicBool::new(false),
                started: AtomicBool::new(false),
                wake: (Mutex::new(false), Condvar::new()),
                generation: AtomicU32::new(0),
                library_generation: AtomicU32::new(0),
                unread: AtomicU32::new(0),
                last_error: Mutex::new(String::new()),
                library,
            }
        }
    }

    fn library(&self) -> Option<&'static LibraryStore> {
        self.library.or_else(crate::browser::library_store)
    }

    fn save(&self) {
        let Some(path) = &self.path else { return };
        let Ok(file) = self.file.lock() else { return };
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let tmp = path.with_extension("json.tmp");
        let ok = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&tmp)
            .and_then(|mut f| {
                serde_json::to_writer(&mut f, &*file)?;
                f.flush()
            })
            .is_ok();
        if ok {
            let _ = fs::rename(tmp, path);
        }
    }

    fn bump(&self) {
        self.generation.fetch_add(1, Ordering::Relaxed);
    }

    fn set_error(&self, message: &str) {
        if let Ok(mut e) = self.last_error.lock() {
            *e = message.to_owned();
        }
        self.bump();
    }

    pub fn generation(&self) -> u32 {
        self.generation.load(Ordering::Relaxed)
    }

    /// Eşitleme yer imlerini / notları her değiştirdiğinde artar.
    pub fn library_generation(&self) -> u32 {
        self.library_generation.load(Ordering::Relaxed)
    }

    pub fn take_unread(&self) -> u32 {
        self.unread.swap(0, Ordering::Relaxed)
    }

    fn link(&self) -> Option<Link> {
        self.file.lock().ok().and_then(|f| f.link.clone())
    }

    fn active(&self) -> bool {
        self.file.lock().is_ok_and(|f| f.enabled && f.link.is_some())
    }

    /// Arayüz açılınca eşitleme döngüsünü başlatır (tek iş parçacığı, çoğu zaman uyur).
    pub fn autostart(&'static self) {
        if self.started.swap(true, Ordering::SeqCst) {
            return;
        }
        thread::Builder::new()
            .name("gezer-esitleme".into())
            .spawn(move || {
                thread::sleep(Duration::from_secs(3));
                loop {
                    if self.active() {
                        self.sync_once();
                    }
                    let (lock, cvar) = &self.wake;
                    let Ok(mut poked) = lock.lock() else { return };
                    if !*poked {
                        poked = cvar.wait_timeout(poked, SYNC_EVERY).map(|r| r.0).unwrap_or_else(|e| e.into_inner().0);
                    }
                    *poked = false;
                    drop(poked);
                    // Peş peşe değişiklikleri tek istekte topla.
                    thread::sleep(Duration::from_millis(1500));
                }
            })
            .ok();
    }

    /// Yerel bir değişiklikten sonra eşitlemeyi öne çeker.
    pub fn poke(&self) {
        let (lock, cvar) = &self.wake;
        if let Ok(mut p) = lock.lock() {
            *p = true;
            cvar.notify_one();
        }
    }

    pub fn set_enabled(&'static self, enabled: bool) -> bool {
        if let Ok(mut f) = self.file.lock() {
            f.enabled = enabled;
        }
        self.save();
        self.bump();
        if enabled {
            self.autostart();
            self.poke();
        }
        true
    }

    pub fn set_name(&self, name: &str) {
        let name: String = name.trim().chars().take(60).collect();
        if name.is_empty() {
            return;
        }
        if let Ok(mut f) = self.file.lock() {
            f.device_name = name.clone();
        }
        self.save();
        self.bump();
        if let Some(link) = self.link() {
            thread::spawn(move || {
                if let Some(key) = link.key() {
                    let body = json!({ "name": seal(&key, &aad(&link.group, "name"), name.as_bytes()) });
                    let _ = request("POST", &link.server, "/device", &link.token, Some(&body), 15);
                }
            });
        }
    }

    /// Eşitleme sunucusunu değiştirir (yalnız bir halkaya bağlı değilken).
    pub fn set_server(&self, server: &str) -> bool {
        let Some(server) = clean_server(if server.trim().is_empty() { DEFAULT_SERVER } else { server }) else {
            self.set_error("Sunucu adresi https:// ile başlamalı.");
            return false;
        };
        let Ok(mut f) = self.file.lock() else { return false };
        if f.link.is_some() {
            return false;
        }
        f.server = server;
        drop(f);
        self.save();
        self.set_error("");
        true
    }

    fn me(&self) -> (String, String) {
        self.file
            .lock()
            .map(|f| (f.link.as_ref().map(|l| l.device.clone()).unwrap_or_default(), f.device_name.clone()))
            .unwrap_or_default()
    }

    /// Eşleştirme QR'ı hazırlar: halka yoksa kurar, sonra 10 dakikalık davet açar.
    /// Sonuç arka planda gelir ve `state_json().pairing` içinde görünür.
    pub fn pair_begin(&'static self) -> bool {
        if self.busy.swap(true, Ordering::SeqCst) {
            return false;
        }
        if let Ok(mut p) = self.pairing.lock() {
            *p = None;
        }
        self.set_error("");
        thread::spawn(move || {
            let result = self.create_invite();
            self.busy.store(false, Ordering::SeqCst);
            match result {
                Ok(pairing) => {
                    if let Ok(mut p) = self.pairing.lock() {
                        *p = Some(pairing);
                    }
                    self.set_error("");
                }
                Err(e) => self.set_error(&e),
            }
        });
        true
    }

    fn create_invite(&'static self) -> Result<Pairing, String> {
        let link = match self.link() {
            Some(link) => link,
            None => self.create_group()?,
        };
        let key = link.key().ok_or("Eşitleme anahtarı bozuk.")?;
        let secret = B64URL.encode(random_bytes::<18>());
        match request("POST", &link.server, "/invite", &link.token, Some(&json!({ "secret": secret })), 15)? {
            Reply::Ok(_) => {}
            Reply::Status(401, _) => {
                self.forget_link("Bu cihaz eşitlemeden çıkarılmış. Yeniden eşleştir.");
                return Err("Bu cihaz eşitlemeden çıkarılmış.".into());
            }
            Reply::Status(code, body) => return Err(server_error(code, &body)),
        }
        let mut code = Url::parse("gezer-esitle://katil").expect("sabit adres");
        code.query_pairs_mut()
            .append_pair("s", &link.server)
            .append_pair("g", &link.group)
            .append_pair("k", &B64URL.encode(key))
            .append_pair("j", &secret);
        let code = code.to_string();
        let qr = qrcode::QrCode::with_error_correction_level(code.as_bytes(), qrcode::EcLevel::M)
            .map(|q| q.render::<qrcode::render::svg::Color>().min_dimensions(260, 260).quiet_zone(true).build())
            .map_err(|_| "QR kodu üretilemedi.".to_owned())?;
        Ok(Pairing {
            code,
            qr: format!("data:image/svg+xml;base64,{}", B64.encode(qr.as_bytes())),
            expires: now_ms() + 10 * 60 * 1000,
        })
    }

    fn create_group(&'static self) -> Result<Link, String> {
        let (server, name) = self
            .file
            .lock()
            .map(|f| (f.server.clone(), f.device_name.clone()))
            .map_err(|_| "Ayarlar okunamadı.".to_owned())?;
        let key = random_bytes::<32>();
        let group = hex(&random_bytes::<16>());
        let body = json!({
            "group": group,
            "name": seal(&key, &aad(&group, "name"), name.as_bytes()),
            "platform": "linux",
        });
        let reply = match request("POST", &server, "/group", "", Some(&body), 15)? {
            Reply::Ok(v) => v,
            Reply::Status(code, body) => return Err(server_error(code, &body)),
        };
        let link = Link {
            server,
            group,
            key: B64URL.encode(key),
            device: reply.get("device").and_then(Value::as_str).unwrap_or("").to_owned(),
            token: reply.get("token").and_then(Value::as_str).unwrap_or("").to_owned(),
        };
        if link.device.is_empty() || link.token.is_empty() {
            return Err("Sunucu yanıtı eksik.".into());
        }
        self.adopt_link(link.clone());
        Ok(link)
    }

    fn adopt_link(&'static self, link: Link) {
        if let Ok(mut f) = self.file.lock() {
            f.link = Some(link);
            f.enabled = true;
            f.lib_ver = 0;
            f.lib_hash = 0;
            f.tabs_hash = 0;
            f.item_seq = 0;
            f.vault_ver = 0;
            f.vault_hash = 0;
            f.blob_vers.clear();
            f.remote_tabs.clear();
            f.devices.clear();
        }
        self.save();
        self.bump();
        self.autostart();
        self.poke();
    }

    fn forget_link(&self, message: &str) {
        if let Ok(mut f) = self.file.lock() {
            f.link = None;
            f.devices.clear();
            f.remote_tabs.clear();
            f.blob_vers.clear();
            f.outbox.clear();
        }
        if let Ok(mut p) = self.pairing.lock() {
            *p = None;
        }
        self.save();
        self.set_error(message);
    }

    /// Başka bir cihazın gösterdiği kodla halkaya katılır (arka planda).
    pub fn pair_with(&'static self, code: &str) -> bool {
        let Ok(url) = Url::parse(code.trim()) else {
            self.set_error("Kod okunamadı.");
            return false;
        };
        if url.scheme() != "gezer-esitle" {
            self.set_error("Bu bir Gezer eşleştirme kodu değil.");
            return false;
        }
        let q: HashMap<String, String> = url.query_pairs().into_owned().collect();
        let server = q.get("s").and_then(|s| clean_server(s));
        // Kod tam olarak bir sunucu, halka, anahtar ve giriş anahtarı taşımalı.
        let group = q.get("g").filter(|g| g.len() == 32 && g.bytes().all(|b| b.is_ascii_hexdigit())).cloned();
        let key = q.get("k").and_then(|k| decode_key(k));
        let secret = q.get("j").cloned().unwrap_or_default();
        let (Some(server), Some(group), Some(key)) = (server, group, key) else {
            self.set_error("Kod eksik ya da bozuk.");
            return false;
        };
        if self.busy.swap(true, Ordering::SeqCst) {
            return false;
        }
        self.set_error("");
        thread::spawn(move || {
            let result = self.join(server, group, key, secret);
            self.busy.store(false, Ordering::SeqCst);
            self.set_error(result.err().as_deref().unwrap_or(""));
        });
        true
    }

    fn join(&'static self, server: String, group: String, key: [u8; 32], secret: String) -> Result<(), String> {
        let (_, name) = self.me();
        let body = json!({
            "group": group,
            "secret": secret,
            "name": seal(&key, &aad(&group, "name"), name.as_bytes()),
            "platform": "linux",
        });
        let reply = match request("POST", &server, "/join", "", Some(&body), 15)? {
            Reply::Ok(reply) => reply,
            Reply::Status(code, body) => return Err(server_error(code, &body)),
        };
        let link = Link {
            server,
            group,
            key: B64URL.encode(key),
            device: reply.get("device").and_then(Value::as_str).unwrap_or("").to_owned(),
            token: reply.get("token").and_then(Value::as_str).unwrap_or("").to_owned(),
        };
        if link.device.is_empty() || link.token.is_empty() {
            return Err("Sunucu yanıtı eksik.".into());
        }
        if let Some(old) = self.link() {
            let _ = request("DELETE", &old.server, &format!("/device?id={}", old.device), &old.token, None, 10);
        }
        self.adopt_link(link);
        Ok(())
    }

    /// Bir cihazı halkadan çıkarır. Kendi kimliğiyse bu cihaz eşitlemeden ayrılır.
    pub fn remove_device(&'static self, id: &str) {
        let Some(link) = self.link() else { return };
        let id = id.to_owned();
        if id == link.device || id.is_empty() {
            self.forget_link("");
            thread::spawn(move || {
                let _ = request("DELETE", &link.server, &format!("/device?id={}", link.device), &link.token, None, 10);
            });
            return;
        }
        if let Ok(mut f) = self.file.lock() {
            f.devices.retain(|d| d.id != id);
            f.remote_tabs.retain(|r| r.device_id != id);
        }
        self.save();
        self.bump();
        thread::spawn(move || {
            if !id.bytes().all(|b| b.is_ascii_alphanumeric()) {
                return;
            }
            match request("DELETE", &link.server, &format!("/device?id={id}"), &link.token, None, 10) {
                Ok(Reply::Ok(_)) => {}
                Ok(Reply::Status(code, body)) => self.set_error(&server_error(code, &body)),
                Err(e) => self.set_error(&e),
            }
        });
    }

    pub fn state_json(&self) -> String {
        let f = self.file.lock().map(|f| f.clone()).unwrap_or_default();
        let me = f.link.as_ref().map(|l| l.device.clone()).unwrap_or_default();
        let devices: Vec<Value> = f
            .devices
            .iter()
            .map(|d| json!({ "id": d.id, "name": d.name, "platform": d.platform, "lastSeen": d.last_seen, "me": d.id == me }))
            .collect();
        let pairing = self
            .pairing
            .lock()
            .ok()
            .and_then(|p| p.clone())
            .filter(|p| p.expires > now_ms());
        json!({
            "enabled": f.enabled,
            "linked": f.link.is_some(),
            "server": f.link.as_ref().map(|l| l.server.clone()).unwrap_or(f.server.clone()),
            "deviceId": me,
            "deviceName": f.device_name,
            "devices": devices,
            "lastSync": f.last_sync,
            "pending": f.outbox.len(),
            "busy": self.busy.load(Ordering::SeqCst),
            "pairing": pairing,
            "error": self.last_error.lock().map(|e| e.clone()).unwrap_or_default(),
        })
        .to_string()
    }

    pub fn items_json(&self) -> String {
        self.file
            .lock()
            .map(|f| serde_json::to_string(&f.items).unwrap_or_else(|_| "[]".into()))
            .unwrap_or_else(|_| "[]".into())
    }

    pub fn remote_tabs_json(&self) -> String {
        self.file
            .lock()
            .map(|f| serde_json::to_string(&f.remote_tabs).unwrap_or_else(|_| "[]".into()))
            .unwrap_or_else(|_| "[]".into())
    }

    pub fn delete_item(&self, id: &str) {
        if let Ok(mut f) = self.file.lock() {
            f.items.retain(|i| i.id != id);
        }
        self.save();
        self.bump();
    }

    pub fn clear_items(&self) {
        if let Ok(mut f) = self.file.lock() {
            f.items.clear();
        }
        self.save();
        self.bump();
    }

    pub fn set_local_tabs(&self, tabs: Vec<TabRef>) {
        if let Ok(mut t) = self.local_tabs.lock() {
            *t = clean_tabs(tabs);
        }
    }

    /// Öğeyi kaydeder ve halkaya gönderilmek üzere kuyruğa koyar (çevrimdışıyken de).
    pub fn send(&'static self, target: &str, kind: &str, title: &str, url: &str, text: &str) -> bool {
        let (target, to) = self
            .file
            .lock()
            .map(|f| {
                let targets: Vec<&Device> = f
                    .devices
                    .iter()
                    .filter(|d| f.link.as_ref().is_none_or(|l| l.device != d.id))
                    .filter(|d| target.is_empty() || target == "*" || d.id == target)
                    .collect();
                let t = if target.is_empty() || target == "*" { String::new() } else { target.to_owned() };
                (t, targets.iter().map(|d| d.name.clone()).collect::<Vec<_>>())
            })
            .unwrap_or_default();
        let item = Item {
            id: random_id(),
            kind: kind.into(),
            title: title.chars().take(300).collect(),
            url: if web_url(url) { url.into() } else { String::new() },
            text: text.chars().take(20_000).collect(),
            target,
            to,
            at: now_ms(),
            ..Item::default()
        };
        if item.url.is_empty() && item.text.trim().is_empty() {
            return false;
        }
        let linked = if let Ok(mut f) = self.file.lock() {
            f.items.insert(0, item.clone());
            f.items.truncate(MAX_ITEMS);
            if f.link.is_some() {
                f.outbox.push(item);
                f.outbox.truncate(200);
            }
            f.link.is_some()
        } else {
            false
        };
        self.save();
        self.bump();
        if linked {
            self.poke();
        }
        true
    }

    pub fn refresh_tabs(&self) {
        self.poke();
    }

    /// Tek bir eşitleme turu: cihazlar, giden kutusu, yer imleri / notlar, sekmeler, gelenler.
    fn sync_once(&self) {
        let Some(link) = self.link() else { return };
        let Some(key) = link.key() else { return };
        match self.sync_with(&link, &key) {
            Ok(()) => {
                if let Ok(mut f) = self.file.lock() {
                    f.last_sync = now_ms();
                }
                self.save();
                if self.last_error.lock().is_ok_and(|e| !e.is_empty()) {
                    self.set_error("");
                } else {
                    self.bump();
                }
            }
            Err(e) => self.set_error(&e),
        }
    }

    fn sync_with(&self, link: &Link, key: &[u8; 32]) -> Result<(), String> {
        let call = |method: &str, path: &str, body: Option<&Value>| -> Result<Reply, String> {
            match request(method, &link.server, path, &link.token, body, 30)? {
                Reply::Status(401, _) => {
                    self.forget_link("Bu cihaz eşitlemeden çıkarıldı. Yeniden eşleştirebilirsin.");
                    Err("Bu cihaz eşitlemeden çıkarıldı.".into())
                }
                other => Ok(other),
            }
        };
        let expect = |reply: Reply| -> Result<Value, String> {
            match reply {
                Reply::Ok(v) => Ok(v),
                Reply::Status(code, body) => Err(server_error(code, &body)),
            }
        };

        // 1) Halkanın durumu
        let state = expect(call("GET", "/state", None)?)?;
        let devices: Vec<Device> = state
            .get("devices")
            .and_then(Value::as_array)
            .map(|list| {
                list.iter()
                    .map(|d| {
                        let id = d.get("id").and_then(Value::as_str).unwrap_or("").to_owned();
                        let name = d
                            .get("name")
                            .and_then(Value::as_str)
                            .and_then(|n| open(key, &aad(&link.group, "name"), n))
                            .map(|b| String::from_utf8_lossy(&b).chars().take(60).collect())
                            .unwrap_or_else(|| "Cihaz".to_owned());
                        Device {
                            id,
                            name,
                            platform: d.get("platform").and_then(Value::as_str).unwrap_or("").chars().take(20).collect(),
                            last_seen: d.get("lastSeen").and_then(Value::as_u64).unwrap_or(0),
                        }
                    })
                    .filter(|d| !d.id.is_empty())
                    .collect()
            })
            .unwrap_or_default();
        let blobs: HashMap<String, u64> = state
            .get("blobs")
            .and_then(Value::as_object)
            .map(|o| o.iter().map(|(k, v)| (k.clone(), v.get("ver").and_then(Value::as_u64).unwrap_or(0))).collect())
            .unwrap_or_default();
        if let Ok(mut f) = self.file.lock() {
            f.devices = devices.clone();
            let ids: Vec<&String> = devices.iter().map(|d| &d.id).collect();
            f.remote_tabs.retain(|r| ids.contains(&&r.device_id));
        }

        // 2) Giden paylaşımlar
        let outbox: Vec<Item> = self.file.lock().map(|f| f.outbox.clone()).unwrap_or_default();
        for item in &outbox {
            let plain = serde_json::to_vec(item).unwrap_or_default();
            let body = json!({ "data": seal(key, &aad(&link.group, "item"), &plain), "target": item.target });
            match call("POST", "/items", Some(&body))? {
                Reply::Ok(_) | Reply::Status(400 | 413, _) => {
                    if let Ok(mut f) = self.file.lock() {
                        f.outbox.retain(|o| o.id != item.id);
                    }
                }
                Reply::Status(code, body) => return Err(server_error(code, &body)),
            }
        }

        // 3) Yer imleri ve notlar (birleştir → gerekirse yükle; çakışmada yeniden dene)
        if let Some(library) = self.library() {
            let mut remote_ver = blobs.get(LIB_KEY).copied().unwrap_or(0);
            for _ in 0..3 {
                let known = self.file.lock().map(|f| f.lib_ver).unwrap_or(0);
                if remote_ver != known && remote_ver > 0 {
                    let blob = expect(call("GET", &format!("/blob?key={LIB_KEY}"), None)?)?;
                    let ver = blob.get("ver").and_then(Value::as_u64).unwrap_or(remote_ver);
                    let bundle = blob
                        .get("data")
                        .and_then(Value::as_str)
                        .and_then(|d| open(key, &aad(&link.group, LIB_KEY), d))
                        .and_then(|plain| serde_json::from_slice::<SyncBundle>(&plain).ok())
                        .ok_or("Eşitlenen yer imleri çözülemedi (anahtar uyuşmuyor).")?;
                    let before = library_hash(&library.export_sync(Vec::new()));
                    library.merge_sync(bundle);
                    if library_hash(&library.export_sync(Vec::new())) != before {
                        self.library_generation.fetch_add(1, Ordering::Relaxed);
                    }
                    if let Ok(mut f) = self.file.lock() {
                        f.lib_ver = ver;
                    }
                    remote_ver = ver;
                }
                let local = library.export_sync(Vec::new());
                let hash = library_hash(&local);
                let (base, last_hash) = self.file.lock().map(|f| (f.lib_ver, f.lib_hash)).unwrap_or((0, 0));
                if hash == last_hash && base == remote_ver {
                    break;
                }
                let plain = serde_json::to_vec(&local).unwrap_or_default();
                let body = json!({ "base": base, "data": seal(key, &aad(&link.group, LIB_KEY), &plain) });
                match call("PUT", &format!("/blob?key={LIB_KEY}"), Some(&body))? {
                    Reply::Ok(v) => {
                        let ver = v.get("ver").and_then(Value::as_u64).unwrap_or(base + 1);
                        if let Ok(mut f) = self.file.lock() {
                            f.lib_ver = ver;
                            f.lib_hash = hash;
                        }
                        break;
                    }
                    Reply::Status(409, v) => {
                        remote_ver = v.get("ver").and_then(Value::as_u64).unwrap_or(remote_ver + 1);
                    }
                    Reply::Status(code, body) => return Err(server_error(code, &body)),
                }
            }
        }

        // 3b) Şifre kasası: yer imleriyle aynı yol, ayrı blok ("vault"); halkanın anahtarıyla mühürlü.
        if let Some(vault) = crate::browser::vault_store() {
            let vault_hash = |v: &VaultSync| hash_of(&serde_json::to_string(v).unwrap_or_default());
            let mut remote_ver = blobs.get(VAULT_KEY).copied().unwrap_or(0);
            for _ in 0..3 {
                let known = self.file.lock().map(|f| f.vault_ver).unwrap_or(0);
                if remote_ver != known && remote_ver > 0 {
                    let blob = match call("GET", &format!("/blob?key={VAULT_KEY}"), None)? {
                        Reply::Ok(v) => v,
                        Reply::Status(400 | 404, _) => break, // eski sunucu "vault"u tanımıyor: bu adımı atla
                        Reply::Status(code, body) => return Err(server_error(code, &body)),
                    };
                    let ver = blob.get("ver").and_then(Value::as_u64).unwrap_or(remote_ver);
                    let remote = blob
                        .get("data")
                        .and_then(Value::as_str)
                        .and_then(|d| open(key, &aad(&link.group, VAULT_KEY), d))
                        .and_then(|plain| serde_json::from_slice::<VaultSync>(&plain).ok())
                        .ok_or("Eşitlenen şifreler çözülemedi (anahtar uyuşmuyor).")?;
                    vault.merge_sync(remote);
                    if let Ok(mut f) = self.file.lock() {
                        f.vault_ver = ver;
                    }
                    remote_ver = ver;
                }
                let local = vault.export_sync();
                let hash = vault_hash(&local);
                let (base, last_hash) = self.file.lock().map(|f| (f.vault_ver, f.vault_hash)).unwrap_or((0, 0));
                if hash == last_hash && base == remote_ver {
                    break;
                }
                if local.entries.is_empty() && local.never_save.is_empty() && remote_ver == 0 {
                    break;
                }
                let plain = serde_json::to_vec(&local).unwrap_or_default();
                let body = json!({ "base": base, "data": seal(key, &aad(&link.group, VAULT_KEY), &plain) });
                match call("PUT", &format!("/blob?key={VAULT_KEY}"), Some(&body))? {
                    Reply::Ok(v) => {
                        let ver = v.get("ver").and_then(Value::as_u64).unwrap_or(base + 1);
                        if let Ok(mut f) = self.file.lock() {
                            f.vault_ver = ver;
                            f.vault_hash = hash;
                        }
                        break;
                    }
                    Reply::Status(409, v) => {
                        remote_ver = v.get("ver").and_then(Value::as_u64).unwrap_or(remote_ver + 1);
                    }
                    Reply::Status(400, _) => break, // eski sunucu: kasa eşitlemesi yok, yer imleri sürer
                    Reply::Status(code, body) => return Err(server_error(code, &body)),
                }
            }
        }

        // 4) Sekmeler: bu cihazınkini yükle, diğerlerininkini indir
        let tabs_key = format!("tabs-{}", link.device);
        let mine = self.local_tabs.lock().map(|t| t.clone()).unwrap_or_default();
        let tabs_hash = hash_of(&mine);
        if self.file.lock().is_ok_and(|f| f.tabs_hash != tabs_hash) {
            let plain = serde_json::to_vec(&json!({ "at": now_ms(), "tabs": mine })).unwrap_or_default();
            let body = json!({ "base": -1, "data": seal(key, &aad(&link.group, &tabs_key), &plain) });
            if let Reply::Ok(_) = call("PUT", &format!("/blob?key={tabs_key}"), Some(&body))? {
                if let Ok(mut f) = self.file.lock() {
                    f.tabs_hash = tabs_hash;
                }
            }
        }
        for (blob_key, ver) in &blobs {
            let Some(device_id) = blob_key.strip_prefix("tabs-") else { continue };
            if device_id == link.device || self.file.lock().is_ok_and(|f| f.blob_vers.get(blob_key) == Some(ver)) {
                continue;
            }
            let Some(device) = devices.iter().find(|d| d.id == device_id) else { continue };
            let blob = expect(call("GET", &format!("/blob?key={blob_key}"), None)?)?;
            let Some(value) = blob
                .get("data")
                .and_then(Value::as_str)
                .and_then(|d| open(key, &aad(&link.group, blob_key), d))
                .and_then(|p| serde_json::from_slice::<Value>(&p).ok())
            else {
                continue;
            };
            let tabs: Vec<TabRef> = value.get("tabs").and_then(|t| serde_json::from_value(t.clone()).ok()).unwrap_or_default();
            if let Ok(mut f) = self.file.lock() {
                f.remote_tabs.retain(|r| r.device_id != device.id);
                f.remote_tabs.push(RemoteTabs {
                    device_id: device.id.clone(),
                    name: device.name.clone(),
                    platform: device.platform.clone(),
                    at: value.get("at").and_then(Value::as_u64).unwrap_or(0).min(now_ms()),
                    tabs: clean_tabs(tabs),
                });
                f.remote_tabs.sort_by(|a, b| b.at.cmp(&a.at));
                f.blob_vers.insert(blob_key.clone(), *ver);
            }
        }

        // 5) Gelen paylaşımlar
        let after = self.file.lock().map(|f| f.item_seq).unwrap_or(0);
        let incoming = expect(call("GET", &format!("/items?after={after}"), None)?)?;
        let mut fresh = 0u32;
        if let Some(list) = incoming.get("items").and_then(Value::as_array) {
            for entry in list {
                let seq = entry.get("seq").and_then(Value::as_u64).unwrap_or(0);
                let by = entry.get("by").and_then(Value::as_str).unwrap_or("");
                if by != link.device {
                    let item = entry
                        .get("data")
                        .and_then(Value::as_str)
                        .and_then(|d| open(key, &aad(&link.group, "item"), d))
                        .and_then(|p| serde_json::from_slice::<Item>(&p).ok());
                    if let Some(item) = item.filter(|i| i.target.is_empty() || i.target == link.device) {
                        let from = devices.iter().find(|d| d.id == by).cloned().unwrap_or(Device {
                            id: by.to_owned(),
                            name: "Cihaz".into(),
                            ..Device::default()
                        });
                        for item in clean_items(vec![item], &from) {
                            if let Ok(mut f) = self.file.lock() {
                                if !f.items.iter().any(|i| i.id == item.id) {
                                    f.items.insert(0, item);
                                    f.items.truncate(MAX_ITEMS);
                                    fresh += 1;
                                }
                            }
                        }
                    }
                }
                if let Ok(mut f) = self.file.lock() {
                    f.item_seq = f.item_seq.max(seq);
                }
            }
        }
        if fresh > 0 {
            self.unread.fetch_add(fresh, Ordering::Relaxed);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sealed_blocks_round_trip_and_are_bound_to_scope() {
        let key = random_bytes::<32>();
        let a = aad("g1", "lib");
        let sealed = seal(&key, &a, b"merhaba");
        assert_eq!(open(&key, &a, &sealed).unwrap(), b"merhaba");
        assert!(open(&key, &aad("g1", "tabs-x"), &sealed).is_none(), "blok başka anahtara taşınamamalı");
        assert!(open(&random_bytes::<32>(), &a, &sealed).is_none());
        let mut raw = B64.decode(&sealed).unwrap();
        raw[20] ^= 1;
        assert!(open(&key, &a, &B64.encode(raw)).is_none(), "değiştirilmiş blok reddedilmeli");
    }

    #[test]
    fn incoming_items_are_sanitised() {
        let dev = Device { id: "d".into(), name: "Telefon".into(), ..Device::default() };
        let items = clean_items(
            vec![
                Item { kind: "link".into(), url: "javascript:alert(1)".into(), ..Item::default() },
                Item { kind: "link".into(), url: "https://ornek.tr".into(), ..Item::default() },
                Item { kind: "exe".into(), text: "x".into(), ..Item::default() },
            ],
            &dev,
        );
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].from, "Telefon");
    }

    #[test]
    fn server_addresses_must_be_https() {
        assert_eq!(clean_server("https://avukathesap.com/").as_deref(), Some("https://avukathesap.com"));
        assert!(clean_server("http://avukathesap.com").is_none());
        assert!(clean_server("http://127.0.0.1:8080").is_some());
        assert!(clean_server("https://u:p@ornek.tr").is_none());
        assert!(decode_key(&B64URL.encode([7u8; 32])).is_some());
    }

    /// Gerçek sunucuyla uçtan uca: `GEZER_TEST_PORT=47900 node server/test-gezer-sync.cjs`
    /// açıkken `GEZER_SYNC_TEST=http://127.0.0.1:47900 cargo test -- --ignored e2e`.
    #[test]
    #[ignore]
    fn e2e_two_devices_sync_through_server() {
        let server = env::var("GEZER_SYNC_TEST").expect("GEZER_SYNC_TEST sunucu adresi");
        let make = |name: &str| -> &'static Flow {
            let dir = env::temp_dir().join(format!("gezer-e2e-{name}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&dir);
            let lib: &'static LibraryStore = Box::leak(Box::new(LibraryStore::new(dir.clone())));
            let flow: &'static Flow = Box::leak(Box::new(Flow::with(Some(dir.join("flow.json")), Some(lib))));
            flow.started.store(true, Ordering::SeqCst); // arka plan döngüsü yok, elle eşitle
            flow.set_name(name);
            assert!(flow.set_server(&server));
            flow
        };
        let a = make("masaustu");
        let b = make("dizustu");
        let lib_a = a.library.unwrap();
        let lib_b = b.library.unwrap();

        lib_a.toggle_bookmark("LifeOS", "https://lifeos.com.tr/", "");
        lib_a.toggle_bookmark("Silinecek", "https://silinecek.tr/", "");
        a.set_local_tabs(vec![TabRef { url: "https://avukatos.com.tr/dava".into(), title: "Dava".into() }]);

        let invite = a.create_invite().expect("davet");
        let url = Url::parse(&invite.code).unwrap();
        let q: HashMap<String, String> = url.query_pairs().into_owned().collect();
        b.join(q["s"].clone(), q["g"].clone(), decode_key(&q["k"]).unwrap(), q["j"].clone()).expect("katıl");
        assert!(b.join(q["s"].clone(), q["g"].clone(), decode_key(&q["k"]).unwrap(), q["j"].clone()).is_err(), "kod tek kullanımlık");
        // İkinci katılım reddedildi ama b'nin ilk üyeliği sürüyor mu? (join hata verince link değişmez)
        assert!(b.link().is_some());

        a.sync_once();
        b.sync_once();
        assert!(lib_b.is_bookmarked("https://lifeos.com.tr/"), "yer imi b'ye gelmeli");
        let remote: Vec<RemoteTabs> = serde_json::from_str(&b.remote_tabs_json()).unwrap();
        assert_eq!(remote.len(), 1);
        assert_eq!(remote[0].name, "masaustu");
        assert_eq!(remote[0].tabs[0].url, "https://avukatos.com.tr/dava");

        // b'de silme ve not ekleme → a'ya geri gelir
        lib_b.remove_bookmark("https://silinecek.tr/");
        lib_b.add_note("https://lifeos.com.tr/", "LifeOS", "alıntı", "not", "");
        assert!(b.send("", "link", "Bak", "https://lifeos.com.tr/indir", ""));
        b.sync_once();
        a.sync_once();
        assert!(!lib_a.is_bookmarked("https://silinecek.tr/"), "silme eşitlenmeli");
        assert_eq!(lib_a.list_notes("").len(), 1);
        let items: Vec<Item> = serde_json::from_str(&a.items_json()).unwrap();
        assert!(items.iter().any(|i| i.url == "https://lifeos.com.tr/indir" && i.from == "dizustu"));
        assert!(a.take_unread() >= 1);
        assert!(a.last_error.lock().unwrap().is_empty(), "{}", a.last_error.lock().unwrap());

        // a, b'yi çıkarır → b'nin bir sonraki eşitlemesi bağlantıyı unutur
        let b_id = b.link().unwrap().device;
        a.remove_device(&b_id);
        thread::sleep(Duration::from_millis(500));
        b.sync_once();
        assert!(b.link().is_none(), "çıkarılan cihaz halkadan düşmeli");
        a.remove_device("");
    }

    #[test]
    fn library_hash_ignores_order_and_export_time() {
        let lib = |order: bool| {
            let mut b = vec![
                crate::library::Bookmark { id: "1".into(), title: "A".into(), url: "https://a.tr/".into(), folder: String::new(), updated_at: 1, deleted: false, pos: 0.0 },
                crate::library::Bookmark { id: "2".into(), title: "B".into(), url: "https://b.tr/".into(), folder: String::new(), updated_at: 2, deleted: true, pos: 0.0 },
            ];
            if order {
                b.reverse();
            }
            SyncBundle { version: 1, exported_at: if order { 5 } else { 9 }, bookmarks: b, notes: vec![], continue_urls: vec![] }
        };
        assert_eq!(library_hash(&lib(true)), library_hash(&lib(false)));
    }
}
