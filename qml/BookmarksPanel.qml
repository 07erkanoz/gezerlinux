import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Yer imleri: klasörlerde gezinme (Chrome'dan aktarılan "Yer işareti çubuğu/Hukuk" gibi), anında arama,
// klavyeyle açma. Arama bütün klasörlerde yapılır; sonuçta klasör yolu da görünür.
Item {
    id: panel
    required property var hostWindow
    required property var ink
    readonly property var all: hostWindow.bookmarksList || []
    property string folder: ""          // açık klasörün yolu; "" = en üst
    property string startFolder: ""     // çubuktaki klasörden açılınca oradan başla
    readonly property string query: search.text.trim().toLowerCase()

    signal closeRequested()

    function reset() {
        folder = startFolder
        startFolder = ""
        search.clear()
        search.forceActiveFocus()
    }

    function parts(path) { return path ? path.split("/") : [] }

    // Açık klasörün doğrudan alt klasörleri: [{name, path, count}] (boş açılmış klasörler dahil)
    readonly property var subfolders: {
        const prefix = folder ? folder + "/" : ""
        const out = []
        for (const f of hostWindow.bookmarkFolderList) {
            if (!f.startsWith(prefix) || f === folder || f.slice(prefix.length).indexOf("/") >= 0) continue
            const count = all.filter(b => (b.folder || "") === f || (b.folder || "").startsWith(f + "/")).length
            out.push({ name: f.slice(prefix.length), path: f, count: count })
        }
        return out.sort((a, b) => a.name.localeCompare(b.name, "tr"))
    }
    readonly property int folderRows: query ? 0 : subfolders.length
    // Sürükleyerek sıralama / klasöre bırakma
    property int dragRow: -1
    property int dropRow: -1
    property real dragShift: 0
    function finishDrag() {
        const from = dragRow, to = dropRow
        dragRow = -1; dropRow = -1; dragShift = 0
        if (from < 0 || to < 0 || from === to || query) return
        const moving = rows[from]
        const target = rows[to]
        if (!moving || moving.kind !== "bookmark" || !target) return
        if (target.kind === "folder") {
            hostWindow.updateBookmark(moving.item.url, "", target.item.path)
            hostWindow.showToast("“" + target.item.name + "” klasörüne taşındı")
            return
        }
        const urls = rows.filter(r => r.kind === "bookmark").map(r => r.item.url)
        const a = from - folderRows, b = to - folderRows
        const moved = urls.splice(a, 1)[0]
        urls.splice(b, 0, moved)
        hostWindow.reorderBookmarks(folder, urls)
    }

    readonly property var rows: {
        if (query) {
            const words = query.split(/\s+/)
            const scored = []
            for (const b of all) {
                const hay = (b.title + " " + b.url + " " + (b.folder || "")).toLowerCase()
                if (!words.every(w => hay.includes(w))) continue
                const t = b.title.toLowerCase()
                const host = hostWindow.siteFor(b.url).toLowerCase()
                const score = (t.startsWith(query) || host.startsWith(query) ? 2 : 0) + (t.includes(query) ? 1 : 0)
                scored.push({ kind: "bookmark", item: b, score: score })
            }
            return scored.sort((a, b) => b.score - a.score).slice(0, 300)
        }
        const out = subfolders.map(f => ({ kind: "folder", item: f }))
        for (const b of all)
            if ((b.folder || "") === folder) out.push({ kind: "bookmark", item: b })
        return out
    }

    function openBookmark(b, background) {
        hostWindow.addTab(b.url, !background, false, false)
        if (!background) closeRequested()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                implicitWidth: 34; implicitHeight: 34; radius: 11
                color: panel.ink.accentSoft
                Icon { anchors.centerIn: parent; name: "star-filled"; size: 17; color: panel.ink.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Label { text: "Yer imleri"; color: panel.ink.text; font.pixelSize: 17; font.weight: Font.DemiBold }
                Label {
                    text: panel.all.length ? panel.all.length + " yer imi" : "Henüz yer imi yok"
                    color: panel.ink.muted; font.pixelSize: 11
                }
            }
            ControlButton {
                ink: panel.ink
                iconName: "folder"
                hint: panel.folder ? "Bu klasörde yeni klasör" : "Yeni klasör"
                onClicked: panel.hostWindow.newBookmarkFolder(panel.folder)
            }
            ControlButton {
                ink: panel.ink
                iconName: "download"
                hint: "İçe aktar: Chrome, Brave, Edge, Opera, Vivaldi, Firefox…"
                onClicked: panel.hostWindow.openImport()
            }
            ControlButton { ink: panel.ink; iconName: "close"; hint: "Kapat (Esc)"; onClicked: panel.closeRequested() }
        }

        // Arama
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 38
            radius: 12
            color: search.activeFocus ? panel.ink.inputFocusBg : panel.ink.inputBg
            border.color: search.activeFocus ? panel.ink.accent : panel.ink.hairline
            Behavior on border.color { ColorAnimation { duration: 120 } }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 6
                spacing: 8
                Icon { name: "search"; size: 14; color: panel.ink.muted }
                TextField {
                    id: search
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    placeholderText: "Yer imlerinde ve klasörlerde ara…"
                    placeholderTextColor: panel.ink.muted
                    color: panel.ink.text
                    font.pixelSize: 13
                    background: null
                    leftPadding: 0
                    Keys.onReturnPressed: {
                        const first = panel.rows.find(r => r.kind === "bookmark")
                        if (first) panel.openBookmark(first.item, false)
                    }
                    Keys.onDownPressed: list.forceActiveFocus()
                }
                ControlButton {
                    visible: search.text.length > 0
                    ink: panel.ink; iconName: "close"; iconSize: 12
                    onClicked: search.clear()
                }
            }
        }

        // Klasör yolu: Tümü › Yer işareti çubuğu › Hukuk
        Flow {
            Layout.fillWidth: true
            visible: !panel.query && panel.folder !== ""
            spacing: 4
            Repeater {
                model: [""].concat(panel.parts(panel.folder).map((_, i, a) => a.slice(0, i + 1).join("/")))
                Row {
                    required property var modelData
                    required property int index
                    spacing: 4
                    Label {
                        visible: index > 0
                        text: "›"; color: panel.ink.subtle; font.pixelSize: 13
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        readonly property bool current: modelData === panel.folder
                        width: crumb.implicitWidth + 16; height: 24; radius: 8
                        color: crumbMouse.containsMouse && !current ? panel.ink.hover : current ? panel.ink.accentSoft : "transparent"
                        Label {
                            id: crumb
                            anchors.centerIn: parent
                            text: modelData === "" ? "Tümü" : modelData.split("/").pop()
                            color: parent.current ? panel.ink.accent : panel.ink.muted
                            font.pixelSize: 12
                            font.weight: parent.current ? Font.DemiBold : Font.Normal
                        }
                        MouseArea {
                            id: crumbMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.folder = modelData
                        }
                    }
                }
            }
        }

        Label {
            visible: !panel.query && panel.rows.length > 1
            Layout.fillWidth: true
            text: "Sürükleyerek sırala ya da bir klasörün üstüne bırak · sağ tık: düzenle"
            color: panel.ink.subtle
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        // Boş durum
        ColumnLayout {
            visible: panel.rows.length === 0
            Layout.fillWidth: true
            Layout.topMargin: 30
            spacing: 8
            Icon { Layout.alignment: Qt.AlignHCenter; name: panel.query ? "search" : "star"; size: 30; color: panel.ink.subtle }
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: panel.query ? "“" + search.text + "” için yer imi bulunamadı"
                                  : panel.folder ? "Bu klasör boş. Bir yer imini sağ tıklayıp “Düzenle” ile buraya taşıyabilirsin."
                                  : "Adres çubuğundaki ☆ ya da Ctrl+D ile ekleyebilir, öteki tarayıcılardan içe aktarabilirsin."
                color: panel.ink.muted
                font.pixelSize: 13
            }
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: panel.rows.length > 0
            clip: true
            spacing: 2
            reuseItems: true
            interactive: panel.dragRow < 0
            boundsBehavior: Flickable.StopAtBounds
            model: panel.rows
            currentIndex: -1
            keyNavigationEnabled: true
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            Keys.onReturnPressed: {
                const r = panel.rows[currentIndex]
                if (!r) return
                if (r.kind === "folder") panel.folder = r.item.path
                else panel.openBookmark(r.item, false)
            }
            Keys.onUpPressed: event => { if (currentIndex <= 0) search.forceActiveFocus(); else event.accepted = false }

            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property bool isFolder: modelData.kind === "folder"
                readonly property var item: modelData.item
                readonly property bool dragging: panel.dragRow === index
                readonly property bool dropTarget: panel.dragRow >= 0 && panel.dropRow === index && !dragging
                width: ListView.view.width
                height: 46
                radius: 12
                z: dragging ? 10 : 0
                transform: Translate { y: row.dragging ? panel.dragShift : 0 }
                HoverHandler { id: rowHover }
                color: dragging ? panel.ink.card
                       : dropTarget && isFolder ? panel.ink.accentSoft
                       : rowHover.hovered || (ListView.isCurrentItem && list.activeFocus) ? panel.ink.hover : "transparent"
                border.color: dragging || (dropTarget && isFolder) ? panel.ink.accent : "transparent"
                Behavior on color { ColorAnimation { duration: 90 } }
                // Sıralamada bırakılacak yer
                Rectangle {
                    visible: row.dropTarget && !row.isFolder
                    anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10 }
                    y: panel.dropRow < panel.dragRow ? -2 : parent.height
                    height: 2; radius: 1
                    color: panel.ink.accent
                }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    onClicked: function(mouse) {
                        if (mouse.button === Qt.RightButton) rowMenu.popup()
                        else if (row.isFolder) panel.folder = row.item.path
                        else panel.openBookmark(row.item, mouse.button === Qt.MiddleButton)
                    }
                }
                DragHandler {
                    enabled: !row.isFolder && !panel.query
                    target: null
                    xAxis.enabled: false
                    dragThreshold: 6
                    onActiveChanged: {
                        if (active) { panel.dragRow = row.index; panel.dropRow = row.index; panel.dragShift = 0 }
                        else panel.finishDrag()
                    }
                    onTranslationChanged: {
                        if (!active) return
                        panel.dragShift = translation.y
                        const center = row.y + row.height / 2 + translation.y
                        const step = row.height + list.spacing
                        panel.dropRow = Math.max(0, Math.min(panel.rows.length - 1, Math.floor(center / step)))
                    }
                }
                GMenu {
                    id: rowMenu
                    GMenuItem {
                        visible: !row.isFolder; height: visible ? implicitHeight : 0
                        iconName: "plus"
                        text: "Yeni sekmede aç"; onTriggered: panel.openBookmark(row.item, false)
                    }
                    GMenuItem {
                        visible: !row.isFolder; height: visible ? implicitHeight : 0
                        iconName: "plus"
                        text: "Arka planda aç"; onTriggered: panel.openBookmark(row.item, true)
                    }
                    GMenuItem {
                        visible: row.isFolder; height: visible ? implicitHeight : 0
                        iconName: "forward"
                        text: "Aç"; onTriggered: panel.folder = row.item.path
                    }
                    GMenuSeparator {}
                    GMenuItem {
                        iconName: "note"
                        text: row.isFolder ? "Yeniden adlandır / taşı…" : "Düzenle / klasöre taşı…"
                        onTriggered: row.isFolder ? panel.hostWindow.editBookmarkFolder(row.item.path)
                                                  : panel.hostWindow.editBookmark(row.item)
                    }
                    GMenuItem {
                        visible: row.isFolder; height: visible ? implicitHeight : 0
                        iconName: "folder"
                        text: "İçinde yeni klasör…"; onTriggered: panel.hostWindow.newBookmarkFolder(row.item.path)
                    }
                    GMenuItem {
                        iconName: "trash"
                        text: row.isFolder ? "Klasörü sil…" : "Sil"
                        onTriggered: row.isFolder ? panel.hostWindow.confirmDeleteBookmarkFolder(row.item.path)
                                                  : panel.hostWindow.removeBookmark(row.item.url)
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 11
                    Rectangle {
                        implicitWidth: 30; implicitHeight: 30; radius: 9
                        color: row.isFolder ? panel.ink.accentSoft : panel.ink.panel
                        border.color: row.isFolder ? "transparent" : panel.ink.hairline
                        Icon { visible: row.isFolder; anchors.centerIn: parent; name: "folder"; size: 16; color: panel.ink.accent }
                        SiteIcon {
                            visible: !row.isFolder
                            anchors.centerIn: parent
                            hostWindow: panel.hostWindow
                            address: row.isFolder ? "" : row.item.url
                            size: 16
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Label {
                            Layout.fillWidth: true
                            text: row.isFolder ? row.item.name : (row.item.title || panel.hostWindow.siteFor(row.item.url))
                            color: panel.ink.text
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                        Label {
                            Layout.fillWidth: true
                            text: row.isFolder ? row.item.count + " yer imi"
                                  : (panel.query && row.item.folder ? row.item.folder.split("/").join(" › ") + "  ·  " : "") +
                                    panel.hostWindow.siteFor(row.item.url)
                            color: panel.ink.muted
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                    ControlButton {
                        visible: rowHover.hovered && panel.dragRow < 0
                        ink: panel.ink
                        iconName: "note"
                        iconSize: 13
                        hint: row.isFolder ? "Klasörü düzenle" : "Düzenle / klasöre taşı"
                        onClicked: row.isFolder ? panel.hostWindow.editBookmarkFolder(row.item.path)
                                                : panel.hostWindow.editBookmark(row.item)
                    }
                    Icon { visible: row.isFolder; name: "forward"; size: 14; color: panel.ink.subtle }
                    ControlButton {
                        visible: !row.isFolder && rowHover.hovered && panel.dragRow < 0
                        ink: panel.ink
                        iconName: "plus"
                        iconSize: 13
                        hint: "Arka planda yeni sekmede aç"
                        onClicked: panel.openBookmark(row.item, true)
                    }
                    ControlButton {
                        visible: !row.isFolder && rowHover.hovered && panel.dragRow < 0
                        ink: panel.ink
                        iconName: "trash"
                        iconSize: 13
                        dangerHover: true
                        hint: "Yer imini sil"
                        onClicked: panel.hostWindow.removeBookmark(row.item.url)
                    }
                }
            }
        }
    }
}
