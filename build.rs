use cxx_qt_build::{CxxQtBuilder, QmlModule};

fn main() {
    CxxQtBuilder::new_qml_module(QmlModule::new("LifeOS.Gezer").qml_file("qml/Main.qml"))
        .qt_module("Gui")
        .qt_module("Qml")
        .qt_module("Quick")
        .qt_module("WebEngineQuick")
        .files(["src/browser.rs"])
        .build();
}
