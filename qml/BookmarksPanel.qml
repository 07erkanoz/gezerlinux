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
    readonly property string query: search.text.trim().toLowerCase()

    signal closeRequested()

    function reset() {
        folder = ""
        search.clear()
        search.forceActiveFocus()
    }

    function parts(path) { return path ? path.split("/") : [] }

    // Açık klasörün doğrudan alt klasörleri: [{name, path, count}]
    readonly property var subfolders: {
        const depth = parts(folder).length
        const prefix = folder ? folder + "/" : ""
        const map = {}
        for (const b of all) {
            const f = b.folder || ""
            if (!f || (prefix && !f.startsWith(prefix)) || f === folder) continue
            const name = parts(f)[depth]
            if (!name) continue
            const path = prefix + name
            map[path] = map[path] || { name: name, path: path, count: 0 }
            map[path].count++
        }
        return Object.values(map).sort((a, b) => a.name.localeCompare(b.name, "tr"))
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
                width: ListView.view.width
                height: 46
                radius: 12
                HoverHandler { id: rowHover }
                color: rowHover.hovered || (ListView.isCurrentItem && list.activeFocus) ? panel.ink.hover : "transparent"
                Behavior on color { ColorAnimation { duration: 90 } }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onClicked: function(mouse) {
                        if (row.isFolder) panel.folder = row.item.path
                        else panel.openBookmark(row.item, mouse.button === Qt.MiddleButton)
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
                    Icon { visible: row.isFolder; name: "forward"; size: 14; color: panel.ink.subtle }
                    ControlButton {
                        visible: !row.isFolder && rowHover.hovered
                        ink: panel.ink
                        iconName: "plus"
                        iconSize: 13
                        hint: "Arka planda yeni sekmede aç"
                        onClicked: panel.openBookmark(row.item, true)
                    }
                    ControlButton {
                        visible: !row.isFolder && rowHover.hovered
                        ink: panel.ink
                        iconName: "trash"
                        iconSize: 13
                        dangerHover: true
                        hint: "Yer imini sil"
                        onClicked: {
                            panel.hostWindow.api.bookmark_remove(row.item.url)
                            panel.hostWindow.refreshBookmarks()
                        }
                    }
                }
            }
        }
    }
}
