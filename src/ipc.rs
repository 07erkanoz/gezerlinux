use std::{
    collections::VecDeque,
    env, fs,
    io::{Read, Write},
    os::unix::net::{UnixListener, UnixStream},
    path::PathBuf,
    sync::{Mutex, OnceLock},
    thread,
};

static INCOMING: OnceLock<Mutex<VecDeque<String>>> = OnceLock::new();

fn queue() -> &'static Mutex<VecDeque<String>> {
    INCOMING.get_or_init(|| Mutex::new(VecDeque::new()))
}

fn socket_path() -> PathBuf {
    if let Some(runtime) = env::var_os("XDG_RUNTIME_DIR").filter(|v| !v.is_empty()) {
        return PathBuf::from(runtime).join("gezer.sock");
    }
    let user = env::var("USER").unwrap_or_else(|_| "user".into());
    env::temp_dir().join(format!("gezer-{user}.sock"))
}

/// Çalışan bir Gezer örneği varsa adresi (veya odaklanma sinyalini) ona iletir.
pub fn try_forward_to_running(url: Option<&str>) -> bool {
    let path = socket_path();
    let Ok(mut stream) = UnixStream::connect(&path) else {
        return false;
    };
    let payload = url.unwrap_or("__FOCUS__");
    stream.write_all(payload.as_bytes()).is_ok()
}

/// Tek örnek dinleyicisini başlatır.
pub fn start_listener() {
    let path = socket_path();
    let _ = fs::remove_file(&path);
    let Ok(listener) = UnixListener::bind(&path) else {
        return;
    };
    thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let mut s = stream;
            let mut buf = String::new();
            if s.read_to_string(&mut buf).is_ok() {
                let msg = buf.trim().to_owned();
                if !msg.is_empty() {
                    if let Ok(mut q) = queue().lock() {
                        q.push_back(msg);
                    }
                }
            }
        }
    });
}

pub fn poll_incoming() -> Option<String> {
    queue().lock().ok()?.pop_front()
}
