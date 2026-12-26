mod adblock;
mod avukatos;
mod avukatos_notifications;
mod browser;
mod downloads;
mod favicon;
mod filters;
mod flow;
mod importer;
mod ipc;
mod library;
mod media;
mod permissions;
mod vault;

use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QString, QUrl};
use std::{env, process::ExitCode};

/// Chromium'a hız ve bellek için ayarlar. Kullanıcı kendi bayraklarını verdiyse dokunulmaz.
fn configure_chromium() {
    if env::var_os("QTWEBENGINE_CHROMIUM_FLAGS").is_some() {
        return;
    }
    // Not: "--process-per-site" aynı sitenin bütün sekmelerini tek işleme koyar; Amazon gibi ağır sitelerde
    // orta tıkla açılan sekmeler birbirini yavaşlattığı için kullanılmaz. Bellek, sekme uyutmayla korunur.
    let mut flags = vec![
        // "--enable-gpu-rasterization" ve "--enable-zero-copy" verilmez: motor uygun kartlarda GPU çizimini
        // kendisi açar; zorlamak pencere boyutlanırken sayfayı belirgin geride bırakıyordu.
        // Donanım video çözme (VA-API): video izlerken işlemci yükü düşer.
        "--enable-features=VaapiVideoDecodeLinuxGL,VaapiVideoDecoder,BackForwardCache",
        // Otomasyon izi bırakmasın (navigator.webdriver): Google girişi bunu robot sayar.
        "--disable-blink-features=AutomationControlled",
    ];
    if env::var_os("GEZER_SAFE_GPU").is_some() {
        flags.retain(|f| !f.contains("Vaapi"));
    }
    // SAFETY: tek iş parçacıklıyken, Qt ve Chromium başlamadan önce çağrılır.
    unsafe { env::set_var("QTWEBENGINE_CHROMIUM_FLAGS", flags.join(" ")) };
}

/// Ayrı video penceresi web görünümünü bir pencereden öbürüne taşır. QtWebEngine'in GL bağlamı ilk çizen
/// iş parçacığına bağlı kaldığından, pencere başına ayrı çizim iş parçacığı kullanılırsa uygulama
/// "Cannot make QOpenGLContext current in a different thread" ile çöker. Tek iş parçacığında çizilir.
fn configure_render_loop() {
    if env::var_os("QSG_RENDER_LOOP").is_none() {
        // SAFETY: tek iş parçacıklıyken, Qt başlamadan önce çağrılır.
        unsafe { env::set_var("QSG_RENDER_LOOP", "basic") };
    }
}

fn main() -> ExitCode {
    let smoke = env::args().any(|a| a == "--smoke-test");
    if !smoke {
        let request = ipc::Request::from_args(env::args().skip(1));
        if ipc::try_forward_to_running(&request) {
            return ExitCode::SUCCESS;
        }
        ipc::start_listener();
        // 88 bin alan adlı reklam engelleyici listesini arka planda ısıt
        let _ = adblock::AdblockEngine::global();
        filters::start();
    }
    configure_chromium();
    configure_render_loop();

    browser::initialize();
    let mut app = QGuiApplication::new();
    if let Some(mut application) = app.as_mut() {
        application
            .as_mut()
            .set_application_name(&QString::from("Gezer"));
        application
            .as_mut()
            .set_organization_name(&QString::from("LifeOS"));
        application
            .as_mut()
            .set_application_version(&QString::from(env!("CARGO_PKG_VERSION")));
        QGuiApplication::set_desktop_file_name(&QString::from("tr.com.lifeos.Gezer"));
        browser::install_turkish_translations();
    }
    if !smoke {
        downloads::Manager::global().start_pending();
        flow::Flow::global().autostart();
    }
    let mut engine = QQmlApplicationEngine::new();
    if let Some(engine) = engine.as_mut() {
        engine.load(&QUrl::from("qrc:/qt/qml/LifeOS/Gezer/qml/Main.qml"));
    }
    if let Some(app) = app.as_mut() {
        return ExitCode::from(app.exec() as u8);
    }
    ExitCode::FAILURE
}
