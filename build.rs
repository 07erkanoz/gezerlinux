use cxx_qt_build::{CxxQtBuilder, QmlModule};

fn main() {
    let builder = CxxQtBuilder::new_qml_module(
        QmlModule::new("LifeOS.Gezer").qml_files([
            "qml/Main.qml",
            "qml/Theme.qml",
            "qml/Icon.qml",
            "qml/ControlButton.qml",
            "qml/TabBar.qml",
            "qml/AddressBar.qml",
            "qml/Sidebar.qml",
            "qml/BrowserPage.qml",
            "qml/SettingsPage.qml",
            "qml/StartPage.qml",
            "qml/HorizonScene.qml",
            "qml/VideoPopout.qml",
            "qml/SiteIcon.qml",
            "qml/DownloadsPanel.qml",
            "qml/FlowPanel.qml",
            "qml/PanelSurface.qml",
            "qml/BookmarksPanel.qml",
            "qml/BookmarkEditor.qml",
            "qml/GMenu.qml",
            "qml/GMenuItem.qml",
            "qml/GMenuSeparator.qml",
            "qml/Tip.qml",
        ]),
    )
    .qt_module("Gui")
    .qt_module("Qml")
    .qt_module("Quick")
    .qt_module("WebEngineQuick")
    .qt_module("Network")
    .files(["src/browser.rs"]);

    unsafe {
        builder.cc_builder(|cc| {
            cc.file("src/adblock_interceptor.cpp");
            cc.include("src");
        })
    }
    .build();
}
