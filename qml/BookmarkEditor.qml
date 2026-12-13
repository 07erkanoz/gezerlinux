import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Yer imini düzenle (ad + klasör), yeni klasör aç, klasörü yeniden adlandır/taşı.
// Klasör seçimi düz bir listedir: "Yer imi çubuğu" en üst düzeydir (""), alt klasörler girintili görünür.
Popup {
    id: editor
    required property var hostWindow
    required property var ink

    property string mode: "edit"      // edit · folder · rename
    property var bookmark: null
    property string sourceFolder: ""  // rename: eski yol · folder: üst klasör · edit: şimdiki klasör
    property string target: ""        // seçilen (üst) klasör

    width: 420
    modal: true
    focus: true
    padding: 20
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    function openFor(kind, b, folder) {
        mode = kind
        bookmark = b
        sourceFolder = folder || ""
        if (kind === "edit") {
            nameField.text = b ? (b.title || "") : ""
            target = sourceFolder
        } else if (kind === "folder") {
            nameField.text = ""
            target = sourceFolder
        } else {
            const parts = sourceFolder.split("/")
            nameField.text = parts.pop()
            target = parts.join("/")
        }
        open()
        nameField.forceActiveFocus()
        nameField.selectAll()
    }

    // Seçilebilecek klasörler: [{path, name, depth}]; yeniden adlandırırken klasörün kendisi ve altları çıkar.
    readonly property var choices: {
        const out = [{ path: "", name: "Yer imi çubuğu", depth: 0 }]
        for (const f of hostWindow.bookmarkFolderList) {
            if (mode === "rename" && (f === sourceFolder || f.startsWith(sourceFolder + "/"))) continue
            const parts = f.split("/")
            out.push({ path: f, name: parts[parts.length - 1], depth: parts.length })
        }
        return out
    }

    function accept() {
        const name = nameField.text.trim().replace(/\//g, "-")
        if (mode === "edit") {
            if (bookmark) hostWindow.updateBookmark(bookmark.url, name, target)
        } else if (mode === "folder") {
            if (!name) return
            hostWindow.createBookmarkFolder((target ? target + "/" : "") + name)
            hostWindow.showToast("“" + name + "” klasörü açıldı")
        } else {
            if (!name) return
            hostWindow.renameBookmarkFolder(sourceFolder, (target ? target + "/" : "") + name)
        }
        close()
    }

    background: Rectangle {
        radius: 18
        color: editor.ink.card
        border.color: editor.ink.border
    }
    Overlay.modal: Rectangle { color: editor.ink.dark ? "#80000000" : "#40000000" }

    contentItem: ColumnLayout {
        spacing: 12

        Label {
            text: editor.mode === "edit" ? "Yer imini düzenle" : editor.mode === "folder" ? "Yeni klasör" : "Klasörü düzenle"
            color: editor.ink.text
            font.pixelSize: 16
            font.weight: Font.DemiBold
        }
        Label {
            visible: editor.mode === "edit" && !!editor.bookmark
            Layout.fillWidth: true
            text: editor.bookmark ? editor.bookmark.url : ""
            color: editor.ink.muted
            font.pixelSize: 11
            elide: Text.ElideMiddle
        }

        Label { text: editor.mode === "edit" ? "Ad" : "Klasör adı"; color: editor.ink.muted; font.pixelSize: 12 }
        TextField {
            id: nameField
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            color: editor.ink.text
            placeholderText: editor.mode === "edit" ? "Yer imi adı" : "Örn. Hukuk"
            placeholderTextColor: editor.ink.subtle
            selectByMouse: true
            leftPadding: 10
            background: Rectangle {
                radius: 10
                color: nameField.activeFocus ? editor.ink.inputFocusBg : editor.ink.inputBg
                border.color: nameField.activeFocus ? editor.ink.accent : editor.ink.hairline
            }
            onAccepted: editor.accept()
        }

        Label {
            text: editor.mode === "edit" ? "Klasör" : "Nerede"
            color: editor.ink.muted
            font.pixelSize: 12
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(220, folderList.contentHeight + 8)
            radius: 12
            color: editor.ink.inputBg
            border.color: editor.ink.hairline
            ListView {
                id: folderList
                anchors.fill: parent
                anchors.margins: 4
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: editor.choices
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                delegate: Rectangle {
                    id: choice
                    required property var modelData
                    readonly property bool chosen: editor.target === modelData.path
                    width: ListView.view.width
                    height: 30
                    radius: 8
                    color: chosen ? editor.ink.accentSoft : choiceMouse.containsMouse ? editor.ink.hover : "transparent"
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8 + choice.modelData.depth * 14
                        anchors.rightMargin: 8
                        spacing: 8
                        Icon {
                            name: choice.modelData.path === "" ? "bookmarks" : "folder"
                            size: 14
                            color: choice.chosen ? editor.ink.accent : editor.ink.muted
                        }
                        Label {
                            Layout.fillWidth: true
                            text: choice.modelData.name
                            color: choice.chosen ? editor.ink.accent : editor.ink.text
                            font.pixelSize: 12
                            font.weight: choice.chosen ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: choiceMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: editor.target = choice.modelData.path
                        onDoubleClicked: { editor.target = choice.modelData.path; editor.accept() }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 8
            ControlButton {
                visible: editor.mode !== "folder"
                ink: editor.ink
                iconName: "trash"
                text: "Sil"
                dangerHover: true
                onClicked: {
                    if (editor.mode === "edit" && editor.bookmark) editor.hostWindow.removeBookmark(editor.bookmark.url)
                    else if (editor.mode === "rename") editor.hostWindow.confirmDeleteBookmarkFolder(editor.sourceFolder)
                    editor.close()
                }
            }
            ControlButton {
                visible: editor.mode === "edit"
                ink: editor.ink
                iconName: "plus"
                text: "Yeni klasör"
                onClicked: {
                    const parent = editor.target
                    editor.close()
                    editor.hostWindow.newBookmarkFolder(parent)
                }
            }
            Item { Layout.fillWidth: true }
            ControlButton { ink: editor.ink; text: "Vazgeç"; onClicked: editor.close() }
            ControlButton {
                ink: editor.ink
                text: editor.mode === "folder" ? "Oluştur" : "Kaydet"
                chosen: true
                enabled: editor.mode === "edit" || nameField.text.trim().length > 0
                onClicked: editor.accept()
            }
        }
    }
}
