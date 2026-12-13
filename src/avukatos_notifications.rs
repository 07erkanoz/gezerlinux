use serde::{Deserialize, Serialize};
use std::{
    collections::VecDeque,
    fs,
    io::{Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::{Path, PathBuf},
    sync::{Condvar, Mutex, OnceLock},
    time::Duration,
};

const ENDPOINT: &str = "https://avukatos.com.tr/api/gezer/bildirimler";
const WWW_ENDPOINT: &str = "https://www.avukatos.com.tr/api/gezer/bildirimler";
const INTERVAL: Duration = Duration::from_secs(45);
const RETRY: Duration = Duration::from_secs(120);

#[derive(Clone, Deserialize, Serialize)]
struct Subscription {
    key: String,
    endpoint: String,
    seen: VecDeque<String>,
    initialized: bool,
}

#[derive(Deserialize)]
struct Notice {
    id: String,
    baslik: String,
    ozet: String,
}

struct State {
    subscription: Option<Subscription>,
    revision: u64,
    status: &'static str,
}

struct Notifications {
    path: PathBuf,
    state: Mutex<State>,
    wake: Condvar,
}

static NOTIFICATIONS: OnceLock<Notifications> = OnceLock::new();

fn valid_endpoint(endpoint: &str) -> bool {
    matches!(endpoint, ENDPOINT | WWW_ENDPOINT)
}

fn valid_key(key: &str) -> bool {
    key.len() == 43
        && key
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_'))
}

fn store(path: &Path, subscription: Option<&Subscription>) -> std::io::Result<()> {
    let Some(subscription) = subscription else {
        return match fs::remove_file(path) {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            result => result,
        };
    };
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("tmp");
    let result = (|| {
        let mut file = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&tmp)?;
        serde_json::to_writer(&mut file, subscription)?;
        file.flush()?;
        file.sync_all()?;
        fs::rename(&tmp, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(tmp);
    }
    result
}

pub fn start(dir: &Path) {
    let path = dir.join("avukatos-notifications.json");
    let subscription = fs::File::open(&path)
        .ok()
        .and_then(|file| serde_json::from_reader::<_, Subscription>(file.take(64 * 1024)).ok())
        .filter(|s| valid_key(&s.key) && valid_endpoint(&s.endpoint));
    let status = if subscription.is_some() {
        "Bağlantı kontrol ediliyor"
    } else {
        "Bağlı değil"
    };
    if NOTIFICATIONS
        .set(Notifications {
            path,
            state: Mutex::new(State {
                subscription,
                revision: 0,
                status,
            }),
            wake: Condvar::new(),
        })
        .is_ok()
    {
        if let Some(notifications) = NOTIFICATIONS.get() {
            std::thread::spawn(move || notifications.run());
        }
    }
}

pub fn change(action: &str, key: &str, endpoint: &str) -> bool {
    let Some(worker) = NOTIFICATIONS.get() else {
        return false;
    };
    let mut state = worker.state.lock().unwrap();
    let subscription = match action {
        "bildirimIptal" => None,
        "bildirimAbone" if valid_key(key) && valid_endpoint(endpoint) => {
            if state
                .subscription
                .as_ref()
                .is_some_and(|s| s.key == key && s.endpoint == endpoint)
            {
                return true;
            }
            Some(Subscription {
                key: key.into(),
                endpoint: endpoint.into(),
                seen: VecDeque::new(),
                initialized: false,
            })
        }
        _ => return false,
    };
    if store(&worker.path, subscription.as_ref()).is_err() {
        state.status = "Bildirim ayarı diske yazılamadı";
        return false;
    }
    state.status = if subscription.is_some() {
        "Bağlantı kontrol ediliyor"
    } else {
        "Bağlı değil"
    };
    state.subscription = subscription;
    state.revision = state.revision.wrapping_add(1);
    worker.wake.notify_one();
    true
}

pub fn status() -> &'static str {
    NOTIFICATIONS
        .get()
        .map(|worker| worker.state.lock().unwrap().status)
        .unwrap_or("Bağlı değil")
}

enum Poll {
    Ready(Vec<Notice>),
    Expired,
    Unavailable,
}

fn poll(agent: &ureq::Agent, subscription: &Subscription) -> Poll {
    match agent
        .post(&subscription.endpoint)
        .set("Accept", "application/json")
        .set("X-Gezer-Anahtar", &subscription.key)
        .call()
    {
        Ok(response) if response.status() == 200 => {
            serde_json::from_reader(response.into_reader().take(64 * 1024))
                .map(Poll::Ready)
                .unwrap_or(Poll::Unavailable)
        }
        Err(ureq::Error::Status(401, _)) => Poll::Expired,
        _ => Poll::Unavailable,
    }
}

impl Notifications {
    fn run(&self) {
        let agent = ureq::AgentBuilder::new()
            .redirects(0)
            .timeout(Duration::from_secs(10))
            .user_agent(concat!("Gezer/", env!("CARGO_PKG_VERSION")))
            .build();
        let mut state = self.state.lock().unwrap();
        loop {
            let Some(subscription) = state.subscription.clone() else {
                state = self.wake.wait(state).unwrap();
                continue;
            };
            let revision = state.revision;
            drop(state);
            let result = poll(&agent, &subscription);
            state = self.state.lock().unwrap();
            if state.revision != revision {
                continue;
            }
            let interval = match result {
                Poll::Ready(notices) => {
                    let updated = state.subscription.as_mut().unwrap();
                    let mut desktop_ok = true;
                    for notice in notices.into_iter().take(20).rev() {
                        if notice.id.is_empty()
                            || notice.id.len() > 96
                            || updated.seen.contains(&notice.id)
                        {
                            continue;
                        }
                        if updated.initialized
                            && !crate::browser::send_desktop_notification(
                                &format!(
                                    "AvukatOS · {}",
                                    notice.baslik.chars().take(80).collect::<String>()
                                ),
                                &notice.ozet.chars().take(240).collect::<String>(),
                                "normal",
                            )
                        {
                            desktop_ok = false;
                            continue;
                        }
                        updated.seen.push_back(notice.id);
                        if updated.seen.len() > 80 {
                            updated.seen.pop_front();
                        }
                    }
                    let changed = !updated.initialized || updated.seen != subscription.seen;
                    updated.initialized = true;
                    let saved = !changed || store(&self.path, Some(updated)).is_ok();
                    state.status = if !saved {
                        "Bildirim durumu diske yazılamadı"
                    } else if !desktop_ok {
                        "Masaüstü bildirim hizmeti açılamadı"
                    } else {
                        "Bağlı · Gezer açıkken bildirim alınır"
                    };
                    INTERVAL
                }
                Poll::Expired => {
                    let removed = store(&self.path, None).is_ok();
                    state.subscription = None;
                    state.status = if removed {
                        "Bağlantı sona erdi · AvukatOS’tan yeniden bağlan"
                    } else {
                        "Süresi dolan bildirim ayarı silinemedi"
                    };
                    continue;
                }
                Poll::Unavailable => {
                    state.status = "AvukatOS bildirim sunucusuna ulaşılamadı · Yeniden denenecek";
                    RETRY
                }
            };
            state = self
                .wake
                .wait_timeout_while(state, interval, |state| state.revision == revision)
                .unwrap()
                .0;
        }
    }
}
