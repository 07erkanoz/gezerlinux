use serde::{Deserialize, Serialize};
use std::{
    collections::VecDeque,
    env, fs,
    io::{Read, Write},
    os::unix::{fs::PermissionsExt, net::{UnixListener, UnixStream}},
    path::PathBuf,
    sync::{Mutex, OnceLock},
    thread,
    time::Duration,
};

/// Başka bir uygulamanın (veya ikinci `gezer` çağrısının) çalışan örneğe ilettiği istek.
#[derive(Serialize, Deserialize, Default, Clone, Debug)]
#[serde(default)]
pub struct Request {
    /// Açılacak adresler (boşsa yalnızca pencere öne getirilir).
    pub urls: Vec<String>,
    /// `--incognito` / `--private-window` ile istendi.
    pub incognito: bool,
    /// Wayland xdg-activation veya X11 startup-notification belirteci.
    pub token: String,
}

impl Request {
    /// Komut satırından (`gezer %U`) gelen isteği çözer.
    pub fn from_args(args: impl Iterator<Item = String>) -> Self {
        let mut request = Request::default();
        let mut only_urls = false;
        for arg in args {
            if !only_urls && arg == "--" {
                only_urls = true;
                continue;
            }
            if !only_urls && arg.starts_with('-') {
                if matches!(arg.as_str(), "--incognito" | "--private-window" | "--private") {
                    request.incognito = true;
                }
                continue;
            }
            if !arg.trim().is_empty() && request.urls.len() < 32 {
                request.urls.push(arg);
            }
        }
        request.token = env::var("XDG_ACTIVATION_TOKEN")
            .or_else(|_| env::var("DESKTOP_STARTUP_ID"))
            .unwrap_or_default();
        request
    }
}

static INCOMING: OnceLock<Mutex<VecDeque<Request>>> = OnceLock::new();

fn queue() -> &'static Mutex<VecDeque<Request>> {
    INCOMING.get_or_init(|| Mutex::new(VecDeque::new()))
}

fn socket_path() -> PathBuf {
    if let Some(runtime) = env::var_os("XDG_RUNTIME_DIR").filter(|v| !v.is_empty()) {
        return PathBuf::from(runtime).join("gezer.sock");
    }
    let user = env::var("USER").unwrap_or_else(|_| "user".into());
    env::temp_dir().join(format!("gezer-{user}.sock"))
}

/// Çalışan bir Gezer örneği varsa isteği ona iletir.
pub fn try_forward_to_running(request: &Request) -> bool {
    let Ok(mut stream) = UnixStream::connect(socket_path()) else {
        return false;
    };
    let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
    let Ok(payload) = serde_json::to_vec(request) else {
        return false;
    };
    stream.write_all(&payload).is_ok() && stream.flush().is_ok()
}

fn parse_message(raw: &str) -> Option<Request> {
    let msg = raw.trim();
    if msg.is_empty() {
        return None;
    }
    if msg.starts_with('{') {
        return serde_json::from_str(msg).ok();
    }
    // Eski sürümlerle uyum: düz adres veya odaklanma sinyali.
    Some(Request {
        urls: if msg == "__FOCUS__" { Vec::new() } else { vec![msg.to_owned()] },
        ..Request::default()
    })
}

/// Tek örnek dinleyicisini başlatır.
pub fn start_listener() {
    let path = socket_path();
    let _ = fs::remove_file(&path);
    let Ok(listener) = UnixListener::bind(&path) else {
        return;
    };
    let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
    thread::spawn(move || {
        for mut stream in listener.incoming().flatten() {
            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
            let mut buf = String::new();
            // 64 KiB sınırı: kötü niyetli bir yerel süreç belleği şişiremez.
            if (&mut stream).take(64 * 1024).read_to_string(&mut buf).is_err() {
                continue;
            }
            if let Some(request) = parse_message(&buf) {
                if let Ok(mut q) = queue().lock() {
                    if q.len() < 64 {
                        q.push_back(request);
                    }
                }
            }
        }
    });
}

pub fn poll_incoming() -> Option<Request> {
    queue().lock().ok()?.pop_front()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_arguments_and_legacy_messages() {
        let r = Request::from_args(
            ["--incognito", "https://a.example", "--", "-weird"].map(String::from).into_iter(),
        );
        assert!(r.incognito);
        assert_eq!(r.urls, ["https://a.example", "-weird"]);
        assert!(parse_message("__FOCUS__").unwrap().urls.is_empty());
        assert_eq!(parse_message("x.com").unwrap().urls, ["x.com"]);
        let json = serde_json::to_string(&r).unwrap();
        assert_eq!(parse_message(&json).unwrap().urls.len(), 2);
    }
}
