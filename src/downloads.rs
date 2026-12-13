//! Gezer indirme yöneticisi.
//!
//! * Çok parçalı HTTP indirme: sunucu `Range` destekliyorsa dosya en çok 16 parçaya bölünür;
//!   işini bitiren bağlantı en büyük kalan parçanın yarısını devralır (iş çalma), böylece
//!   yavaş bağlantı sonu geciktirmez.
//! * Duraklat / sürdür / iptal; durum diske yazılır, uygulama kapanınca kaldığı yerden sürer.
//! * Medya: yt-dlp kuruluysa sayfadaki video veya sesi indirir (YouTube, HLS akışları vb.).
//! * Tarayıcının kendi indirdiği dosyalar da geçmişe işlenir.

use serde::{Deserialize, Serialize};
use std::{
    collections::VecDeque,
    env, fs,
    io::{BufRead, BufReader, Read, Write},
    os::unix::fs::{FileExt, OpenOptionsExt},
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    sync::{
        Arc, Mutex, OnceLock,
        atomic::{AtomicU8, AtomicU64, Ordering},
    },
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use url::Url;

const CHUNK: usize = 128 * 1024;
const MIN_SPLIT: u64 = 1024 * 1024;
const MAX_ACTIVE_JOBS: usize = 4;

const RUN: u8 = 0;
const PAUSE: u8 = 1;
const CANCEL: u8 = 2;

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// XDG indirme klasörü (`~/.config/user-dirs.dirs`), yoksa İndirilenler / Downloads.
pub fn download_dir() -> PathBuf {
    let home = env::var_os("HOME").map(PathBuf::from).unwrap_or_else(env::temp_dir);
    let config = env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| home.join(".config"));
    if let Ok(text) = fs::read_to_string(config.join("user-dirs.dirs")) {
        for line in text.lines() {
            if let Some(value) = line.trim().strip_prefix("XDG_DOWNLOAD_DIR=") {
                let value = value.trim().trim_matches('"').replace("$HOME", &home.to_string_lossy());
                let path = PathBuf::from(value);
                if path.is_absolute() && path.is_dir() {
                    return path;
                }
            }
        }
    }
    for name in ["İndirilenler", "Downloads"] {
        if home.join(name).is_dir() {
            return home.join(name);
        }
    }
    home
}

fn config_path() -> Option<PathBuf> {
    let base = env::var_os("XDG_CONFIG_HOME")
        .filter(|p| !p.is_empty())
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))?;
    Some(base.join("gezer").join("downloads.json"))
}

pub fn which(program: &str) -> Option<PathBuf> {
    env::var_os("PATH").and_then(|paths| {
        env::split_paths(&paths)
            .map(|dir| dir.join(program))
            .find(|p| p.is_file())
    })
}

fn sanitize_file_name(raw: &str) -> String {
    let name: String = raw
        .chars()
        .map(|c| if c == '/' || c == '\\' || c == '\0' || c.is_control() { '_' } else { c })
        .collect();
    let name = name.trim().trim_start_matches('.').to_owned();
    let name: String = name.chars().take(180).collect();
    if name.is_empty() { "indirme".into() } else { name }
}

fn unique_path(dir: &Path, name: &str) -> PathBuf {
    let candidate = dir.join(name);
    if !candidate.exists() && !dir.join(format!("{name}.gezerpart")).exists() {
        return candidate;
    }
    let (stem, ext) = match name.rfind('.') {
        Some(i) if i > 0 => (&name[..i], &name[i..]),
        _ => (name, ""),
    };
    for n in 1..1000 {
        let path = dir.join(format!("{stem} ({n}){ext}"));
        if !path.exists() && !dir.join(format!("{stem} ({n}){ext}.gezerpart")).exists() {
            return path;
        }
    }
    dir.join(format!("{stem}-{}{ext}", now_ms()))
}

fn name_from_disposition(header: &str) -> Option<String> {
    // filename*=UTF-8''... önceliklidir.
    for part in header.split(';').map(str::trim) {
        if let Some(v) = part.strip_prefix("filename*=") {
            let v = v.trim_matches('"');
            let encoded = v.splitn(3, '\'').nth(2).unwrap_or(v);
            let decoded = percent_encoding::percent_decode_str(encoded).decode_utf8_lossy().into_owned();
            if !decoded.trim().is_empty() {
                return Some(decoded);
            }
        }
    }
    for part in header.split(';').map(str::trim) {
        if let Some(v) = part.strip_prefix("filename=") {
            let v = v.trim().trim_matches('"');
            if !v.is_empty() {
                return Some(v.to_owned());
            }
        }
    }
    None
}

fn name_from_url(raw: &str) -> String {
    Url::parse(raw)
        .ok()
        .and_then(|u| {
            u.path_segments()
                .and_then(|mut s| s.next_back().map(str::to_owned))
                .filter(|s| !s.is_empty())
        })
        .map(|s| percent_encoding::percent_decode_str(&s).decode_utf8_lossy().into_owned())
        .unwrap_or_else(|| "indirme".into())
}

fn total_from_content_range(value: &str) -> Option<u64> {
    value.rsplit('/').next()?.trim().parse().ok()
}

#[derive(Serialize, Deserialize, Clone, Debug)]
struct Segment {
    start: u64,
    end: u64, // dahil
    pos: u64,
    #[serde(skip)]
    active: bool,
}

impl Segment {
    fn remaining(&self) -> u64 {
        if self.pos > self.end { 0 } else { self.end + 1 - self.pos }
    }
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
struct JobData {
    id: String,
    kind: String, // http | media | browser
    url: String,
    referer: String,
    cookies: String,
    user_agent: String,
    title: String,
    path: String,
    total: u64,
    resumable: bool,
    segments: Vec<Segment>,
    state: String, // queued | running | paused | done | error | cancelled
    error: String,
    created: u64,
    finished: u64,
    media_format: String, // video | audio
    connections: u32,
}

struct Job {
    data: Mutex<JobData>,
    ctl: AtomicU8,
    received: AtomicU64,
    speed: AtomicU64,
    child: Mutex<Option<Child>>,
}

impl Job {
    fn new(data: JobData) -> Arc<Self> {
        let received = if data.state == "done" {
            data.total
        } else {
            data.segments.iter().map(|s| s.pos - s.start).sum()
        };
        Arc::new(Self {
            data: Mutex::new(data),
            ctl: AtomicU8::new(RUN),
            received: AtomicU64::new(received),
            speed: AtomicU64::new(0),
            child: Mutex::new(None),
        })
    }

    fn set_state(&self, state: &str, error: &str) {
        if let Ok(mut d) = self.data.lock() {
            d.state = state.into();
            d.error = error.into();
            if state == "done" {
                d.finished = now_ms() / 1000;
            }
            // Oturum çerezleri yalnız indirme sürerken (ve sürdürülebilirken) gerekir.
            if state == "done" || state == "cancelled" {
                d.cookies.clear();
            }
        }
    }

    fn state(&self) -> String {
        self.data.lock().map(|d| d.state.clone()).unwrap_or_default()
    }
}

pub struct Manager {
    jobs: Mutex<Vec<Arc<Job>>>,
    path: Option<PathBuf>,
    connections: AtomicU64,
}

static MANAGER: OnceLock<Manager> = OnceLock::new();

impl Manager {
    pub fn global() -> &'static Manager {
        MANAGER.get_or_init(|| {
            let path = config_path();
            let mut list: Vec<JobData> = path
                .as_ref()
                .and_then(|p| fs::read(p).ok())
                .and_then(|b| serde_json::from_slice(&b).ok())
                .unwrap_or_default();
            for d in &mut list {
                // Kapanırken süren indirmeler kaldıkları yerden yeniden kuyruğa girer.
                if d.state == "running" || d.state == "queued" {
                    d.state = if d.kind == "http" { "queued".into() } else { "paused".into() };
                }
            }
            let manager = Manager {
                jobs: Mutex::new(list.into_iter().map(Job::new).collect()),
                path,
                connections: AtomicU64::new(8),
            };
            manager
        })
    }

    pub fn start_pending(&'static self) {
        self.schedule();
    }

    fn save(&self) {
        let Some(path) = &self.path else { return };
        let snapshot: Vec<JobData> = self
            .jobs
            .lock()
            .map(|jobs| {
                jobs.iter()
                    .filter_map(|j| j.data.lock().ok().map(|d| d.clone()))
                    .filter(|d| d.state != "cancelled")
                    .map(|mut d| {
                        // Biten indirmenin çerezleri diske yazılmaz (eski kayıtlarda kalanlar da silinir).
                        if d.state == "done" {
                            d.cookies.clear();
                        }
                        d
                    })
                    .collect()
            })
            .unwrap_or_default();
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
                serde_json::to_writer(&mut f, &snapshot)?;
                f.flush()
            })
            .is_ok();
        if ok {
            let _ = fs::rename(tmp, path);
        }
    }

    fn find(&self, id: &str) -> Option<Arc<Job>> {
        self.jobs.lock().ok()?.iter().find(|j| j.data.lock().is_ok_and(|d| d.id == id)).cloned()
    }

    fn schedule(&'static self) {
        let jobs: Vec<Arc<Job>> = self.jobs.lock().map(|j| j.clone()).unwrap_or_default();
        let mut running = jobs.iter().filter(|j| j.state() == "running").count();
        for job in jobs {
            if running >= MAX_ACTIVE_JOBS {
                break;
            }
            if job.state() == "queued" {
                running += 1;
                job.ctl.store(RUN, Ordering::SeqCst);
                job.set_state("running", "");
                let kind = job.data.lock().map(|d| d.kind.clone()).unwrap_or_default();
                thread::spawn(move || {
                    if kind == "media" {
                        run_media(self, &job);
                    } else {
                        run_http(self, &job);
                    }
                    self.save();
                    self.schedule();
                });
            }
        }
        self.save();
    }

    pub fn set_connections(&self, n: u32) {
        self.connections.store(u64::from(n.clamp(1, 16)), Ordering::Relaxed);
    }

    pub fn add_http(
        &'static self,
        url: &str,
        name: &str,
        referer: &str,
        cookies: &str,
        user_agent: &str,
    ) -> String {
        let Ok(parsed) = Url::parse(url.trim()) else { return String::new() };
        if !matches!(parsed.scheme(), "http" | "https") {
            return String::new();
        }
        let id = format!("d{}", now_ms());
        let data = JobData {
            id: id.clone(),
            kind: "http".into(),
            url: parsed.to_string(),
            referer: referer.into(),
            cookies: cookies.into(),
            user_agent: user_agent.into(),
            title: if name.trim().is_empty() { String::new() } else { sanitize_file_name(name) },
            state: "queued".into(),
            created: now_ms() / 1000,
            ..JobData::default()
        };
        if let Ok(mut jobs) = self.jobs.lock() {
            jobs.insert(0, Job::new(data));
        }
        self.schedule();
        id
    }

    pub fn add_media(&'static self, page_url: &str, format: &str, title: &str, cookies: &str, user_agent: &str) -> String {
        let Ok(parsed) = Url::parse(page_url.trim()) else { return String::new() };
        if !matches!(parsed.scheme(), "http" | "https") || which("yt-dlp").is_none() {
            return String::new();
        }
        let id = format!("m{}", now_ms());
        let data = JobData {
            id: id.clone(),
            kind: "media".into(),
            url: parsed.to_string(),
            cookies: cookies.into(),
            user_agent: user_agent.into(),
            title: if title.trim().is_empty() { name_from_url(page_url) } else { title.trim().to_owned() },
            media_format: if format == "audio" { "audio".into() } else { "video".into() },
            state: "queued".into(),
            created: now_ms() / 1000,
            ..JobData::default()
        };
        if let Ok(mut jobs) = self.jobs.lock() {
            jobs.insert(0, Job::new(data));
        }
        self.schedule();
        id
    }

    /// Tarayıcı motorunun kendi indirdiği dosyayı geçmişe işler.
    pub fn record_browser(&self, url: &str, path: &str, size: u64) {
        let title = Path::new(path).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        let data = JobData {
            id: format!("b{}", now_ms()),
            kind: "browser".into(),
            url: url.into(),
            title,
            path: path.into(),
            total: size,
            state: "done".into(),
            created: now_ms() / 1000,
            finished: now_ms() / 1000,
            ..JobData::default()
        };
        if let Ok(mut jobs) = self.jobs.lock() {
            jobs.insert(0, Job::new(data));
            jobs.truncate(500);
        }
        self.save();
    }

    pub fn pause(&self, id: &str) {
        if let Some(job) = self.find(id) {
            let state = job.state();
            if state == "running" {
                job.ctl.store(PAUSE, Ordering::SeqCst);
                if let Ok(mut child) = job.child.lock() {
                    if let Some(c) = child.as_mut() {
                        let _ = c.kill();
                    }
                }
            } else if state == "queued" {
                job.set_state("paused", "");
            }
            self.save();
        }
    }

    pub fn resume(&'static self, id: &str) {
        if let Some(job) = self.find(id) {
            if matches!(job.state().as_str(), "paused" | "error") {
                job.set_state("queued", "");
                self.schedule();
            }
        }
    }

    pub fn pause_all(&self) {
        let ids: Vec<String> = self.ids();
        for id in ids {
            self.pause(&id);
        }
    }

    pub fn resume_all(&'static self) {
        for id in self.ids() {
            self.resume(&id);
        }
    }

    fn ids(&self) -> Vec<String> {
        self.jobs
            .lock()
            .map(|jobs| jobs.iter().filter_map(|j| j.data.lock().ok().map(|d| d.id.clone())).collect())
            .unwrap_or_default()
    }

    pub fn cancel(&self, id: &str) {
        if let Some(job) = self.find(id) {
            if job.state() == "running" {
                job.ctl.store(CANCEL, Ordering::SeqCst);
                if let Ok(mut child) = job.child.lock() {
                    if let Some(c) = child.as_mut() {
                        let _ = c.kill();
                    }
                }
            } else {
                finish_cancel(&job);
            }
            self.save();
        }
    }

    /// Kaydı listeden siler; `delete_file` ise indirilen dosyayı da siler.
    pub fn remove(&self, id: &str, delete_file: bool) {
        let Some(job) = self.find(id) else { return };
        if job.state() == "running" {
            self.cancel(id);
        }
        if let Ok(d) = job.data.lock() {
            if !d.path.is_empty() {
                let _ = fs::remove_file(format!("{}.gezerpart", d.path));
                if delete_file {
                    let _ = fs::remove_file(&d.path);
                }
            }
        }
        if let Ok(mut jobs) = self.jobs.lock() {
            jobs.retain(|j| !Arc::ptr_eq(j, &job));
        }
        self.save();
    }

    pub fn clear_finished(&self) {
        if let Ok(mut jobs) = self.jobs.lock() {
            jobs.retain(|j| !matches!(j.state().as_str(), "done" | "cancelled"));
        }
        self.save();
    }

    pub fn path_of(&self, id: &str) -> Option<String> {
        self.find(id).and_then(|j| j.data.lock().ok().map(|d| d.path.clone())).filter(|p| !p.is_empty())
    }

    pub fn active_count(&self) -> usize {
        self.jobs
            .lock()
            .map(|jobs| jobs.iter().filter(|j| matches!(j.state().as_str(), "running" | "queued")).count())
            .unwrap_or(0)
    }

    pub fn list_json(&self) -> String {
        let jobs: Vec<Arc<Job>> = self.jobs.lock().map(|j| j.clone()).unwrap_or_default();
        let list: Vec<serde_json::Value> = jobs
            .iter()
            .filter_map(|job| {
                let d = job.data.lock().ok()?;
                let received = job.received.load(Ordering::Relaxed);
                let speed = if d.state == "running" { job.speed.load(Ordering::Relaxed) } else { 0 };
                let eta = if speed > 0 && d.total > received { (d.total - received) / speed } else { 0 };
                // Parça çubuğu için en çok 16 parçanın konumu (0..1).
                let segments: Vec<[f64; 3]> = if d.total > 0 {
                    d.segments
                        .iter()
                        .take(16)
                        .map(|s| {
                            let t = d.total as f64;
                            [s.start as f64 / t, (s.pos.min(s.end + 1)) as f64 / t, (s.end + 1) as f64 / t]
                        })
                        .collect()
                } else {
                    Vec::new()
                };
                Some(serde_json::json!({
                    "id": d.id, "kind": d.kind, "url": d.url, "title": d.title, "path": d.path,
                    "state": d.state, "error": d.error, "received": received, "total": d.total,
                    "speed": speed, "eta": eta, "resumable": d.resumable || d.kind == "media",
                    "connections": d.segments.iter().filter(|s| s.remaining() > 0).count(),
                    "segments": segments, "created": d.created, "finished": d.finished,
                    "format": d.media_format,
                }))
            })
            .collect();
        serde_json::to_string(&list).unwrap_or_else(|_| "[]".into())
    }
}

fn finish_cancel(job: &Job) {
    if let Ok(mut d) = job.data.lock() {
        if !d.path.is_empty() {
            let _ = fs::remove_file(format!("{}.gezerpart", d.path));
        }
        d.state = "cancelled".into();
    }
}

fn agent() -> ureq::Agent {
    ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(12))
        .timeout_read(Duration::from_secs(30))
        // Yönlendirmeler request() içinde elle izlenir: çerez başka bir sunucuya taşınmasın.
        .redirects(0)
        .build()
}

const MAX_REDIRECTS: usize = 8;

fn request(agent: &ureq::Agent, d: &JobData, range: Option<(u64, Option<u64>)>) -> Result<ureq::Response, String> {
    let mut target = Url::parse(&d.url).map_err(|_| "Geçersiz adres.".to_string())?;
    let origin_host = target.host_str().map(str::to_owned);
    for _ in 0..=MAX_REDIRECTS {
        // Çerez yalnız indirmenin başladığı sunucuya gider; başka bir alana (CDN) yönlenirse düşer.
        let same_host = target.host_str().map(str::to_owned) == origin_host;
        let resp = request_once(agent, d, target.as_str(), same_host, range)?;
        if !(300..400).contains(&resp.status()) {
            return Ok(resp);
        }
        let Some(next) = resp.header("Location").and_then(|l| target.join(l).ok()) else {
            return Ok(resp);
        };
        if !matches!(next.scheme(), "http" | "https") {
            return Err("Geçersiz yönlendirme.".into());
        }
        target = next;
    }
    Err("Çok fazla yönlendirme.".into())
}

fn request_once(
    agent: &ureq::Agent,
    d: &JobData,
    target: &str,
    send_cookies: bool,
    range: Option<(u64, Option<u64>)>,
) -> Result<ureq::Response, String> {
    let ua = if d.user_agent.is_empty() { "Mozilla/5.0 (X11; Linux x86_64)" } else { &d.user_agent };
    let mut req = agent.get(target).set("User-Agent", ua).set("Accept", "*/*");
    if !d.referer.is_empty() {
        req = req.set("Referer", &d.referer);
    }
    if send_cookies && !d.cookies.is_empty() {
        req = req.set("Cookie", &d.cookies);
    }
    if let Some((start, end)) = range {
        let value = match end {
            Some(e) => format!("bytes={start}-{e}"),
            None => format!("bytes={start}-"),
        };
        req = req.set("Range", &value);
    }
    match req.call() {
        Ok(resp) => Ok(resp),
        Err(ureq::Error::Status(code, _)) => Err(match code {
            401 | 403 => "Sunucu erişimi reddetti (oturum gerekebilir).".into(),
            404 | 410 => "Dosya sunucuda bulunamadı.".into(),
            416 => "Sunucu kaldığı yerden sürdürmeyi kabul etmedi.".into(),
            _ => format!("Sunucu hatası ({code})."),
        }),
        Err(e) => Err(format!("Bağlantı hatası: {e}")),
    }
}

/// İlk istek: boyut, dosya adı ve parçalı indirme desteğini öğrenir.
fn prepare(job: &Job, agent: &ureq::Agent) -> Result<Option<ureq::Response>, String> {
    let snapshot = job.data.lock().map_err(|_| "kilit")?.clone();
    if !snapshot.segments.is_empty() && !snapshot.path.is_empty()
        && Path::new(&format!("{}.gezerpart", snapshot.path)).exists()
    {
        return Ok(None); // Kaldığı yerden sürer.
    }
    let resp = request(agent, &snapshot, Some((0, None)))?;
    let status = resp.status();
    let total = if status == 206 {
        resp.header("Content-Range").and_then(total_from_content_range).unwrap_or(0)
    } else {
        resp.header("Content-Length").and_then(|v| v.parse().ok()).unwrap_or(0)
    };
    let resumable = status == 206 && total > 0;
    let name = resp
        .header("Content-Disposition")
        .and_then(name_from_disposition)
        .filter(|_| snapshot.title.is_empty())
        .unwrap_or_else(|| if snapshot.title.is_empty() { name_from_url(resp.get_url()) } else { snapshot.title.clone() });
    let name = sanitize_file_name(&name);
    let path = unique_path(&download_dir(), &name);
    {
        let mut d = job.data.lock().map_err(|_| "kilit")?;
        d.title = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or(name);
        d.path = path.to_string_lossy().into_owned();
        d.total = total;
        d.resumable = resumable;
        d.segments = if total > 0 {
            vec![Segment { start: 0, end: total - 1, pos: 0, active: false }]
        } else {
            Vec::new()
        };
    }
    let part = format!("{}.gezerpart", path.to_string_lossy());
    let file = fs::OpenOptions::new().create(true).write(true).truncate(true).mode(0o644).open(&part)
        .map_err(|e| format!("Dosya oluşturulamadı: {e}"))?;
    if total > 0 {
        let _ = file.set_len(total);
    }
    if resumable {
        // Parçalı indirme: ilk yanıt kapatılır, parçalar kendi isteklerini açar.
        Ok(None)
    } else {
        Ok(Some(resp))
    }
}

fn run_http(manager: &'static Manager, job: &Arc<Job>) {
    let agent = agent();
    let first = match prepare(job, &agent) {
        Ok(r) => r,
        Err(e) => {
            job.set_state("error", &e);
            return;
        }
    };
    let (path, part, total, resumable) = {
        let d = job.data.lock().unwrap();
        (d.path.clone(), format!("{}.gezerpart", d.path), d.total, d.resumable)
    };
    let Ok(file) = fs::OpenOptions::new().write(true).open(&part) else {
        job.set_state("error", "Geçici dosya açılamadı.");
        return;
    };
    let file = Arc::new(file);

    let started = Instant::now();
    let result = if let Some(resp) = first {
        single_stream(job, resp, &file)
    } else if resumable {
        segmented(manager, job, &agent, &file, total)
    } else {
        // Sürdürülemeyen ve yarım kalmış indirme: baştan başla.
        job.received.store(0, Ordering::Relaxed);
        match request(&agent, &job.data.lock().unwrap().clone(), None) {
            Ok(resp) => single_stream(job, resp, &file),
            Err(e) => Err(e),
        }
    };
    let _ = started;
    job.speed.store(0, Ordering::Relaxed);

    match result {
        Ok(()) => match job.ctl.load(Ordering::SeqCst) {
            PAUSE => job.set_state("paused", ""),
            CANCEL => finish_cancel(job),
            _ => {
                let _ = file.sync_all();
                if let Ok(mut d) = job.data.lock() {
                    if d.total == 0 {
                        d.total = job.received.load(Ordering::Relaxed);
                    }
                }
                if fs::rename(&part, &path).is_ok() {
                    job.set_state("done", "");
                    let name = Path::new(&path).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
                    let _ = Command::new("notify-send")
                        .args(["-a", "Gezer", "-i", "gezer", "İndirme tamamlandı", &name])
                        .spawn();
                } else {
                    job.set_state("error", "Dosya taşınamadı.");
                }
            }
        },
        Err(e) => match job.ctl.load(Ordering::SeqCst) {
            PAUSE => job.set_state("paused", ""),
            CANCEL => finish_cancel(job),
            _ => job.set_state("error", &e),
        },
    }
}

fn speed_meter(job: &Job, last: &mut (Instant, u64)) {
    let elapsed = last.0.elapsed();
    if elapsed >= Duration::from_millis(700) {
        let now = job.received.load(Ordering::Relaxed);
        let delta = now.saturating_sub(last.1);
        let speed = (delta as f64 / elapsed.as_secs_f64()) as u64;
        let prev = job.speed.load(Ordering::Relaxed);
        // Hafif yumuşatma: ekrandaki hız zıplamaz.
        job.speed.store(if prev == 0 { speed } else { (prev * 2 + speed) / 3 }, Ordering::Relaxed);
        *last = (Instant::now(), now);
    }
}

fn single_stream(job: &Job, resp: ureq::Response, file: &fs::File) -> Result<(), String> {
    let mut reader = resp.into_reader();
    let mut buf = vec![0u8; CHUNK];
    let mut offset = 0u64;
    let mut meter = (Instant::now(), 0u64);
    loop {
        if job.ctl.load(Ordering::SeqCst) != RUN {
            return Ok(());
        }
        let n = reader.read(&mut buf).map_err(|e| format!("Bağlantı koptu: {e}"))?;
        if n == 0 {
            return Ok(());
        }
        file.write_all_at(&buf[..n], offset).map_err(|e| format!("Yazma hatası: {e}"))?;
        offset += n as u64;
        job.received.store(offset, Ordering::Relaxed);
        speed_meter(job, &mut meter);
    }
}

/// Bir sonraki boş parçayı alır ya da en büyük parçayı ikiye bölerek yarısını devralır.
fn claim(job: &Job) -> Option<usize> {
    let mut d = job.data.lock().ok()?;
    if let Some(i) = d.segments.iter().position(|s| !s.active && s.remaining() > 0) {
        d.segments[i].active = true;
        return Some(i);
    }
    let (idx, rem) = d
        .segments
        .iter()
        .enumerate()
        .filter(|(_, s)| s.active)
        .map(|(i, s)| (i, s.remaining()))
        .max_by_key(|(_, r)| *r)?;
    if rem < MIN_SPLIT * 2 {
        return None;
    }
    let seg = &mut d.segments[idx];
    let mid = seg.pos + rem / 2;
    let new = Segment { start: mid, end: seg.end, pos: mid, active: true };
    seg.end = mid - 1;
    d.segments.push(new);
    Some(d.segments.len() - 1)
}

fn segmented(manager: &'static Manager, job: &Arc<Job>, agent: &ureq::Agent, file: &Arc<fs::File>, total: u64) -> Result<(), String> {
    let want = manager.connections.load(Ordering::Relaxed) as usize;
    let workers = want.clamp(1, 16).min(((total / MIN_SPLIT).max(1)) as usize);
    if let Ok(mut d) = job.data.lock() {
        d.connections = workers as u32;
        for s in &mut d.segments {
            s.active = false;
        }
        // Yeni indirmede tek parçayı baştan eşit parçalara böl.
        if d.segments.len() == 1 && d.segments[0].pos == 0 && workers > 1 {
            let size = total / workers as u64;
            d.segments = (0..workers as u64)
                .map(|i| {
                    let start = i * size;
                    let end = if i + 1 == workers as u64 { total - 1 } else { start + size - 1 };
                    Segment { start, end, pos: start, active: false }
                })
                .collect();
        }
    }
    let errors: Arc<Mutex<VecDeque<String>>> = Arc::new(Mutex::new(VecDeque::new()));
    let handles: Vec<_> = (0..workers)
        .map(|_| {
            let job = Arc::clone(job);
            let file = Arc::clone(file);
            let agent = agent.clone();
            let errors = Arc::clone(&errors);
            thread::spawn(move || {
                while job.ctl.load(Ordering::SeqCst) == RUN {
                    let Some(idx) = claim(&job) else { break };
                    if let Err(e) = fetch_segment(&job, &agent, &file, idx) {
                        if let Ok(mut d) = job.data.lock() {
                            if let Some(s) = d.segments.get_mut(idx) {
                                s.active = false;
                            }
                        }
                        if let Ok(mut q) = errors.lock() {
                            q.push_back(e);
                        }
                        break;
                    }
                }
            })
        })
        .collect();

    let mut meter = (Instant::now(), job.received.load(Ordering::Relaxed));
    let mut last_save = Instant::now();
    while handles.iter().any(|h| !h.is_finished()) {
        thread::sleep(Duration::from_millis(250));
        speed_meter(job, &mut meter);
        if last_save.elapsed() > Duration::from_secs(3) {
            manager.save();
            last_save = Instant::now();
        }
    }
    for h in handles {
        let _ = h.join();
    }
    let remaining: u64 = job.data.lock().map(|d| d.segments.iter().map(Segment::remaining).sum()).unwrap_or(1);
    if remaining == 0 || job.ctl.load(Ordering::SeqCst) != RUN {
        return Ok(());
    }
    let error = errors.lock().ok().and_then(|mut q| q.pop_back()).unwrap_or_else(|| "İndirme yarım kaldı.".into());
    Err(error)
}

fn fetch_segment(job: &Job, agent: &ureq::Agent, file: &fs::File, idx: usize) -> Result<(), String> {
    let mut attempt = 0;
    loop {
        let (snapshot, pos, end) = {
            let d = job.data.lock().map_err(|_| "kilit")?;
            let s = &d.segments[idx];
            if s.remaining() == 0 {
                return Ok(());
            }
            (d.clone(), s.pos, s.end)
        };
        let outcome = (|| -> Result<(), String> {
            let resp = request(agent, &snapshot, Some((pos, Some(end))))?;
            if resp.status() != 206 {
                return Err("Sunucu parçalı indirmeyi bıraktı.".into());
            }
            let mut reader = resp.into_reader();
            let mut buf = vec![0u8; CHUNK];
            loop {
                if job.ctl.load(Ordering::SeqCst) != RUN {
                    return Ok(());
                }
                let n = reader.read(&mut buf).map_err(|e| format!("Bağlantı koptu: {e}"))?;
                if n == 0 {
                    return Ok(());
                }
                // Parça başka bağlantıya bölünmüş olabilir: yalnız kendi sınırına yaz.
                let (write_pos, allowed) = {
                    let d = job.data.lock().map_err(|_| "kilit")?;
                    let s = &d.segments[idx];
                    (s.pos, s.remaining().min(n as u64) as usize)
                };
                if allowed == 0 {
                    return Ok(());
                }
                file.write_all_at(&buf[..allowed], write_pos).map_err(|e| format!("Yazma hatası: {e}"))?;
                if let Ok(mut d) = job.data.lock() {
                    d.segments[idx].pos += allowed as u64;
                }
                job.received.fetch_add(allowed as u64, Ordering::Relaxed);
                if allowed < n {
                    return Ok(());
                }
            }
        })();
        let done = job.data.lock().map(|d| d.segments[idx].remaining() == 0).unwrap_or(true);
        match outcome {
            Ok(()) if done || job.ctl.load(Ordering::SeqCst) != RUN => {
                if let Ok(mut d) = job.data.lock() {
                    d.segments[idx].active = false;
                }
                return Ok(());
            }
            Ok(()) => {} // Bağlantı erken kapandı: yeniden dene.
            Err(e) => {
                attempt += 1;
                if attempt > 6 {
                    return Err(e);
                }
            }
        }
        thread::sleep(Duration::from_millis(500 * (1 << attempt.min(5))));
    }
}

// ── yt-dlp ile medya indirme ────────────────────────────────────────────────

fn parse_num(s: &str) -> u64 {
    s.trim().parse::<f64>().map(|v| v.max(0.0) as u64).unwrap_or(0)
}

/// yt-dlp için geçici, yalnız sahibinin okuyabildiği ayar dosyası; düşünce silinir.
struct CookieConfig(PathBuf);

impl CookieConfig {
    fn write(id: &str, cookies: &str) -> Option<Self> {
        let dir = env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(env::temp_dir);
        let safe: String = id.chars().filter(char::is_ascii_alphanumeric).collect();
        let path = dir.join(format!("gezer-ytdlp-{safe}.conf"));
        // yt-dlp ayar dosyasını kabuk gibi ayrıştırır: çift tırnak içinde \ ve " kaçışlanır.
        let value = format!("Cookie:{cookies}").replace('\\', "\\\\").replace('"', "\\\"").replace(['\n', '\r'], "");
        let mut file = fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&path).ok()?;
        writeln!(file, "--add-headers \"{value}\"").ok()?;
        Some(Self(path))
    }
}

impl Drop for CookieConfig {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}

fn run_media(_manager: &'static Manager, job: &Arc<Job>) {
    let Some(ytdlp) = which("yt-dlp") else {
        job.set_state("error", "yt-dlp kurulu değil.");
        return;
    };
    let d = job.data.lock().unwrap().clone();
    let has_ffmpeg = which("ffmpeg").is_some();
    let dir = download_dir();
    let mut cmd = Command::new(ytdlp);
    cmd.arg("--newline")
        .arg("--no-playlist")
        .arg("--no-colors")
        .arg("--continue")
        .args(["--progress-template", "download:GEZER %(progress.downloaded_bytes)s %(progress.total_bytes)s %(progress.total_bytes_estimate)s %(progress.speed)s"])
        .args(["--print", "after_move:GEZERPATH %(filepath)s"])
        .args(["-o", &format!("{}/%(title).150B.%(ext)s", dir.to_string_lossy())]);
    if d.media_format == "audio" {
        if has_ffmpeg {
            cmd.args(["-f", "bestaudio/best", "-x", "--audio-format", "mp3", "--audio-quality", "0"]);
        } else {
            cmd.args(["-f", "bestaudio[ext=m4a]/bestaudio/best"]);
        }
    } else if has_ffmpeg {
        cmd.args(["-f", "bv*+ba/b", "--merge-output-format", "mp4"]);
    } else {
        cmd.args(["-f", "b"]);
    }
    if !d.user_agent.is_empty() {
        cmd.args(["--user-agent", &d.user_agent]);
    }
    // Çerez komut satırına yazılmaz (ps / /proc/<pid>/cmdline herkese açık): yalnız sahibinin
    // okuyabildiği geçici bir yt-dlp ayar dosyasıyla verilir, işlem bitince silinir.
    let cookie_config = if d.cookies.is_empty() { None } else { CookieConfig::write(&d.id, &d.cookies) };
    if let Some(cfg) = &cookie_config {
        cmd.arg("--config-locations").arg(&cfg.0);
    }
    cmd.arg("--").arg(&d.url).stdout(Stdio::piped()).stderr(Stdio::piped()).stdin(Stdio::null());
    let mut child = match cmd.spawn() {
        Ok(c) => c,
        Err(e) => {
            job.set_state("error", &format!("yt-dlp başlatılamadı: {e}"));
            return;
        }
    };
    let stdout = child.stdout.take();
    let stderr = child.stderr.take();
    if let Ok(mut slot) = job.child.lock() {
        *slot = Some(child);
    }
    let last_error = Arc::new(Mutex::new(String::new()));
    let err_handle = stderr.map(|e| {
        let last_error = Arc::clone(&last_error);
        thread::spawn(move || {
            for line in BufReader::new(e).lines().map_while(Result::ok) {
                if line.contains("ERROR") {
                    if let Ok(mut l) = last_error.lock() {
                        *l = line.replace("ERROR: ", "");
                    }
                }
            }
        })
    });
    if let Some(out) = stdout {
        for line in BufReader::new(out).lines().map_while(Result::ok) {
            if let Some(rest) = line.strip_prefix("GEZER ") {
                let parts: Vec<&str> = rest.split_whitespace().collect();
                if parts.len() >= 4 {
                    let got = parse_num(parts[0]);
                    let total = parse_num(parts[1]).max(parse_num(parts[2]));
                    job.received.store(got, Ordering::Relaxed);
                    job.speed.store(parse_num(parts[3]), Ordering::Relaxed);
                    if let Ok(mut d) = job.data.lock() {
                        if total > 0 {
                            d.total = total;
                        }
                    }
                }
            } else if let Some(path) = line.strip_prefix("GEZERPATH ") {
                if let Ok(mut d) = job.data.lock() {
                    d.path = path.trim().to_owned();
                    d.title = Path::new(path.trim()).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
                }
            }
        }
    }
    let status = job.child.lock().ok().and_then(|mut c| c.take()).and_then(|mut c| c.wait().ok());
    if let Some(h) = err_handle {
        let _ = h.join();
    }
    job.speed.store(0, Ordering::Relaxed);
    match job.ctl.load(Ordering::SeqCst) {
        PAUSE => job.set_state("paused", ""),
        CANCEL => job.set_state("cancelled", ""),
        _ if status.is_some_and(|s| s.success()) => {
            if let Ok(mut d) = job.data.lock() {
                d.total = d.total.max(job.received.load(Ordering::Relaxed));
            }
            job.received.store(job.data.lock().map(|d| d.total).unwrap_or(0), Ordering::Relaxed);
            job.set_state("done", "");
            let name = job.data.lock().map(|d| d.title.clone()).unwrap_or_default();
            let _ = Command::new("notify-send").args(["-a", "Gezer", "-i", "gezer", "Medya indirildi", &name]).spawn();
        }
        _ => {
            let msg = last_error.lock().map(|l| l.clone()).unwrap_or_default();
            job.set_state("error", if msg.is_empty() { "Medya indirilemedi." } else { &msg });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_names_and_ranges() {
        assert_eq!(
            name_from_disposition("attachment; filename*=UTF-8''dava%20dosyas%C4%B1.pdf").as_deref(),
            Some("dava dosyası.pdf")
        );
        assert_eq!(name_from_disposition("attachment; filename=\"a b.zip\"").as_deref(), Some("a b.zip"));
        assert_eq!(total_from_content_range("bytes 0-0/12345"), Some(12345));
        assert_eq!(name_from_url("https://x.org/a/b%20c.iso?x=1"), "b c.iso");
        assert_eq!(sanitize_file_name("../../etc/passwd"), "_.._etc_passwd");
    }

    #[test]
    fn steals_half_of_the_largest_segment() {
        let job = Job::new(JobData {
            segments: vec![Segment { start: 0, end: 10 * MIN_SPLIT - 1, pos: 0, active: true }],
            ..JobData::default()
        });
        let idx = claim(&job).unwrap();
        let d = job.data.lock().unwrap();
        assert_eq!(idx, 1);
        assert_eq!(d.segments[0].end + 1, d.segments[1].start);
        assert_eq!(d.segments[1].end, 10 * MIN_SPLIT - 1);
    }

    #[test]
    fn cookies_do_not_follow_redirects_to_other_hosts() {
        use std::net::TcpListener;
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = thread::spawn(move || {
            let mut seen = Vec::new();
            for (n, stream) in listener.incoming().take(3).enumerate() {
                let mut stream = stream.unwrap();
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut cookie = false;
                loop {
                    let mut line = String::new();
                    reader.read_line(&mut line).unwrap();
                    if line.to_ascii_lowercase().starts_with("cookie:") { cookie = true; }
                    if line == "\r\n" || line.is_empty() { break; }
                }
                seen.push(cookie);
                let reply = match n {
                    0 => format!("HTTP/1.1 302 Found\r\nLocation: /same\r\nContent-Length: 0\r\n\r\n"),
                    1 => format!("HTTP/1.1 302 Found\r\nLocation: http://localhost:{port}/other\r\nContent-Length: 0\r\n\r\n"),
                    _ => "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".to_string(),
                };
                stream.write_all(reply.as_bytes()).unwrap();
            }
            seen
        });
        let d = JobData { url: format!("http://127.0.0.1:{port}/start"), cookies: "sid=gizli".into(), ..Default::default() };
        let resp = request(&agent(), &d, None).unwrap();
        assert_eq!(resp.status(), 200);
        // Aynı sunucuda çerez gider, başka alana yönlenince düşer.
        assert_eq!(server.join().unwrap(), vec![true, true, false]);
    }
}
