mod adblock;
mod avukatos;
mod avukatos_notifications;
mod browser;
mod downloads;
mod favicon;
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
        // Sayfa çizimi GPU'da: kaydırma ve animasyonlar akıcı.
        "--enable-gpu-rasterization",
        "--enable-zero-copy",
        // Donanım video çözme (VA-API): video izlerken işlemci yükü düşer.
        "--enable-features=VaapiVideoDecodeLinuxGL,VaapiVideoDecoder,BackForwardCache",
        // Otomasyon izi bırakmasın (navigator.webdriver): Google girişi bunu robot sayar.
        "--disable-blink-features=AutomationControlled",
    ];
    if env::var_os("GEZER_SAFE_GPU").is_some() {
        flags.retain(|f| !f.contains("gpu") && !f.contains("zero-copy") && !f.contains("Vaapi"));
    }
    // SAFETY: tek iş parçacıklıyken, Qt ve Chromium başlamadan önce çağrılır.
    unsafe { env::set_var("QTWEBENGINE_CHROMIUM_FLAGS", flags.join(" ")) };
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
    }
    configure_chromium();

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
