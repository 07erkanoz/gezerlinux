mod adblock;
mod browser;
mod ipc;
mod library;
mod permissions;
mod vault;

use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QString, QUrl};
use std::{env, process::ExitCode};

fn main() -> ExitCode {
    let smoke = env::args().any(|a| a == "--smoke-test");
    if !smoke {
        let initial_arg = env::args().skip(1).find(|a| !a.starts_with('-'));
        if ipc::try_forward_to_running(initial_arg.as_deref()) {
            return ExitCode::SUCCESS;
        }
        ipc::start_listener();
        // 88 bin alan adlı reklam engelleyici listesini arka planda ısıt
        let _ = adblock::AdblockEngine::global();
    }

    browser::initialize();
    let mut app = QGuiApplication::new();
    if let Some(mut application) = app.as_mut() {
        application
            .as_mut()
            .set_application_name(&QString::from("Gezer"));
        application
            .as_mut()
            .set_organization_name(&QString::from("LifeOS"));
        QGuiApplication::set_desktop_file_name(&QString::from("tr.com.lifeos.Gezer"));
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
