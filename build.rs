use cxx_qt_build::{CxxQtBuilder, QmlModule};

fn main() {
    CxxQtBuilder::new_qml_module(
        QmlModule::new("LifeOS.Gezer").qml_files([
            "qml/Main.qml",
            "qml/Theme.qml",
            "qml/ControlButton.qml",
            "qml/TabBar.qml",
            "qml/AddressBar.qml",
            "qml/Sidebar.qml",
            "qml/BrowserPage.qml",
        ]),
    )
    .qt_module("Gui")
    .qt_module("Qml")
    .qt_module("Quick")
    .qt_module("WebEngineQuick")
    .files(["src/browser.rs"])
    .build();
}
