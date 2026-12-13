import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Item {
    id: start
    required property var browserPage
    required property var hostWindow
    required property var ink

    readonly property bool privateMode: browserPage.incognito
    readonly property bool hasImage: !privateMode && hostWindow.homeImageUrl.toString() !== "" && backdrop.status === Image.Ready
    // Görsel üzerinde yazılar her temada okunur kalsın diye açık renk kullanılır.
    readonly property color fg: hasImage ? "#ffffff" : ink.text
    readonly property color fgMuted: hasImage ? "#e6ffffff" : ink.muted
    readonly property color tileBg: hasImage ? "#38000000" : ink.glass
    readonly property color tileHover: hasImage ? "#58000000" : ink.tabHover

    readonly property var sections: hostWindow.homeSections
    readonly property var recentTabs: privateMode || !sections.tabs ? [] : hostWindow.visibleTabs
        .filter(tab => tab !== browserPage && !tab.home && !tab.incognito && !tab.authTab && tab.address)
        .sort((left, right) => right.lastActiveMs - left.lastActiveMs)
        .slice(0, 4)
    readonly property var savedLayouts: privateMode || !sections.layouts ? [] : hostWindow.workspaces.slice(0, 4)
    readonly property var topBookmarks: privateMode || !sections.bookmarks ? [] : hostWindow.bookmarksList.slice(0, 8)
    readonly property var continueTabs: {
        if (privateMode || !sections["continue"]) return []
        const hidden = hostWindow.hiddenContinue
        const out = []
        for (const device of hostWindow.remoteTabs) {
            for (const tab of device.tabs.filter(t => !hidden.includes(t.url)).slice(0, 3))
                out.push({ url: tab.url, title: tab.title, device: device.name, platform: device.platform })
        }
        return out.slice(0, 4)
    }

    property date now: new Date()
    Timer {
        interval: 15000
        running: start.visible && start.hostWindow.homeClock && !start.privateMode
        repeat: true
        triggeredOnStart: true
        onTriggered: start.now = new Date()
    }

    readonly property string greeting: {
        const h = now.getHours()
        return h < 5 ? "İyi geceler" : h < 12 ? "Günaydın" : h < 18 ? "İyi günler" : h < 22 ? "İyi akşamlar" : "İyi geceler"
    }

    // Ana sayfa arka planı: ekran boyutunda bir kez çözülür, sekmeler arasında paylaşılır.
    Image {
        id: backdrop
        anchors.fill: parent
        visible: start.hasImage
        source: start.privateMode ? "" : start.hostWindow.homeImageUrl
        sourceSize: Qt.size(Math.min(3840, Screen.width), Math.min(2160, Screen.height))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
    }
    Rectangle {
        anchors.fill: parent
        visible: start.hasImage
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, start.hostWindow.homeDim * 0.75) }
            GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, start.hostWindow.homeDim) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, Math.min(0.85, start.hostWindow.homeDim + 0.18)) }
        }
    }

    component Entry: Button {
        id: entry
        required property string title
        property string detail: ""
        property string symbol: ""
        property string address: ""
        property url liveIcon: ""
        property string removeHint: ""
        signal removeRequested()
        hoverEnabled: true
        implicitHeight: 56
        leftPadding: 10
        rightPadding: 10
        Accessible.name: title
        Tip {
            visible: parent.hovered && detail !== ""
            text: detail
            delay: 600
        }

        background: Rectangle {
            radius: 13
            color: entry.down ? start.ink.pressed : entry.hovered ? start.tileHover : start.tileBg
            border.color: entry.visualFocus ? start.ink.accent : (start.hasImage ? "#26ffffff" : start.ink.hairline)
        }

        contentItem: RowLayout {
            spacing: 10
            Rectangle {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                radius: 9
                color: start.hasImage ? "#30ffffff" : start.ink.accentSoft
                SiteIcon {
                    anchors.centerIn: parent
                    visible: entry.address !== ""
                    hostWindow: start.hostWindow
                    address: entry.address
                    liveIcon: entry.liveIcon
                    size: 18
                }
                Icon {
                    anchors.centerIn: parent
                    visible: entry.address === ""
                    name: entry.symbol
                    size: 19
                    color: start.hasImage ? "#ffffff" : start.ink.accent
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Label { Layout.fillWidth: true; text: entry.title; color: start.fg; elide: Text.ElideRight; font.pixelSize: 13; font.weight: Font.DemiBold }
                Label { visible: text !== ""; Layout.fillWidth: true; text: entry.detail; color: start.fgMuted; elide: Text.ElideRight; font.pixelSize: 11 }
            }
            // Kaldır: yalnız üstüne gelince görünür
            Rectangle {
                visible: entry.removeHint !== "" && (entry.hovered || removeMouse.containsMouse)
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 12
                color: removeMouse.containsMouse ? (start.hasImage ? "#40ffffff" : start.ink.pressed) : "transparent"
                Icon { anchors.centerIn: parent; name: "close"; size: 12; color: start.fgMuted }
                MouseArea {
                    id: removeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: entry.removeRequested()
                }
                Tip {
                    visible: removeMouse.containsMouse
                    text: entry.removeHint
                }
            }
        }
    }

    // Kısayol kutucuğu: sitenin kendi simgesi büyük, adı altında (hızlı erişim).
    component Tile: Button {
        id: tile
        required property var modelData
        required property int index
        readonly property bool removable: true
        hoverEnabled: true
        implicitWidth: 104
        implicitHeight: 104
        Accessible.name: modelData.name
        Tip {
            visible: parent.hovered
            text: start.hostWindow.siteFor(modelData.address)
            delay: 700
        }
        onClicked: start.hostWindow.go(start.browserPage, modelData.address)

        background: Rectangle {
            radius: 18
            color: tile.down ? start.ink.pressed : tile.hovered ? start.tileHover : "transparent"
            Behavior on color { ColorAnimation { duration: 90 } }
        }
        contentItem: ColumnLayout {
            spacing: 8
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 56
                Layout.preferredHeight: 56
                radius: 17
                color: start.hasImage ? "#e6ffffff" : start.ink.card
                border.color: start.hasImage ? "transparent" : start.ink.hairline
                scale: tile.hovered ? 1.06 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                SiteIcon {
                    anchors.centerIn: parent
                    hostWindow: start.hostWindow
                    address: tile.modelData.address
                    size: 30
                    fallbackIcon: tile.modelData.icon || ""
                }
            }
            Label {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: 96
                text: tile.modelData.name
                color: start.fg
                elide: Text.ElideRight
                font.pixelSize: 12
                font.weight: Font.Medium
                horizontalAlignment: Text.AlignHCenter
            }
        }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: tileMenu.popup()
        }
        GMenu {
            id: tileMenu
            GMenuItem { iconName: "plus"; text: "Yeni sekmede aç"; onTriggered: start.hostWindow.addTab(tile.modelData.address, true, false, false) }
            GMenuItem { iconName: "split"; text: "Yan yana aç"; onTriggered: start.hostWindow.openUrlInSplit(tile.modelData.address, false) }
            GMenuSeparator {}
            GMenuItem { iconName: "trash"; text: "Kısayolu kaldır"; onTriggered: start.hostWindow.removeShortcut(tile.modelData.address) }
        }
    }

    component SectionTitle: RowLayout {
        id: sectionTitle
        property string text: ""
        property string section: ""   // boş değilse "Gizle" bağlantısı bu bölümü ana sayfadan kaldırır
        Layout.topMargin: 10
        Layout.fillWidth: true
        Label { text: sectionTitle.text; color: start.fg; font.pixelSize: 14; font.weight: Font.DemiBold }
        Item { Layout.fillWidth: true }
        Label {
            visible: sectionTitle.section !== ""
            text: "Gizle"
            color: hideMouse.containsMouse ? start.fg : start.fgMuted
            font.pixelSize: 11
            MouseArea {
                id: hideMouse
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: start.hostWindow.setHomeSection(sectionTitle.section, false)
            }
            Tip {
                visible: hideMouse.containsMouse
                text: "Bu bölümü ana sayfada gösterme (Ayarlar › Ana sayfa'dan geri açılır)"
            }
        }
    }

    ScrollView {
        anchors.fill: parent
        contentWidth: availableWidth
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        ColumnLayout {
            id: content
            width: Math.min(860, Math.max(0, start.width - (start.width < 430 ? 32 : 72)))
            x: Math.round((start.width - width) / 2)
            spacing: 14

            Item { Layout.preferredHeight: Math.max(30, Math.min(120, start.height * 0.12)) }

            // Saat ve selamlama
            ColumnLayout {
                visible: start.hostWindow.homeClock && !start.privateMode
                Layout.alignment: Qt.AlignHCenter
                spacing: 0
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: Qt.formatTime(start.now, "HH:mm")
                    color: start.fg
                    font.pixelSize: content.width < 400 ? 54 : 76
                    font.weight: Font.Light
                    font.letterSpacing: -1
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: start.greeting + " · " + start.now.toLocaleDateString(Qt.locale("tr_TR"), "d MMMM dddd")
                    color: start.fgMuted
                    font.pixelSize: 15
                }
            }

            RowLayout {
                visible: !start.hostWindow.homeClock || start.privateMode
                Layout.alignment: Qt.AlignHCenter
                spacing: 13
                Image {
                    visible: !start.privateMode
                    Layout.preferredWidth: 43
                    Layout.preferredHeight: 43
                    source: start.hostWindow.logoUrl
                    sourceSize: Qt.size(86, 86)
                    fillMode: Image.PreserveAspectFit
                }
                Icon { visible: start.privateMode; name: "incognito"; size: 36; color: start.ink.incognito }
                Label {
                    text: start.privateMode ? "Gizli sekme" : "Gezer"
                    color: start.fg
                    font.pixelSize: content.width < 350 ? 31 : 42
                    font.weight: Font.DemiBold
                }
            }

            Label {
                visible: start.privateMode
                Layout.fillWidth: true
                text: "Geçmiş, şifreler ve site çerezleri bu oturumdan sonra saklanmaz."
                color: start.fg
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.pixelSize: 13
            }

            // Arama kutusu
            Rectangle {
                Layout.fillWidth: true
                Layout.maximumWidth: 680
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredHeight: 56
                Layout.topMargin: 10
                radius: 28
                color: start.ink.card
                border.width: search.activeFocus ? 2 : 1
                border.color: search.activeFocus ? start.ink.accent : start.ink.border

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 8
                    spacing: 10
                    Icon { name: "search"; size: 20; color: start.ink.muted }
                    TextField {
                        id: search
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        padding: 0
                        background: null
                        placeholderText: "Ara veya web adresi yaz"
                        placeholderTextColor: start.ink.muted
                        color: start.ink.text
                        selectionColor: start.ink.accent
                        selectedTextColor: start.ink.canvas
                        selectByMouse: true
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: 16
                        onAccepted: if (text.trim()) start.hostWindow.go(start.browserPage, text)
                    }
                    ControlButton {
                        ink: start.ink
                        iconName: "forward"
                        hint: "Git"
                        radius: 20
                        implicitWidth: 40
                        implicitHeight: 40
                        enabled: search.text.trim() !== ""
                        chosen: enabled
                        onClicked: start.hostWindow.go(start.browserPage, search.text)
                    }
                }
            }

            // Kısayol kutucukları
            Flow {
                visible: !start.privateMode
                Layout.fillWidth: true
                Layout.topMargin: 12
                spacing: 6
                // Kutucukları ortala
                leftPadding: Math.max(0, (width - Math.floor((width + spacing) / 110) * 110) / 2)

                Repeater {
                    model: start.privateMode ? [] : start.hostWindow.shortcuts
                    Tile {}
                }
                Button {
                    visible: start.hostWindow.customShortcuts.length < 20
                    implicitWidth: 104
                    implicitHeight: 104
                    hoverEnabled: true
                    onClicked: start.hostWindow.openShortcutDialog()
                    Tip {
                        visible: parent.hovered
                        text: "Kısayol ekle"
                    }
                    background: Rectangle { radius: 18; color: parent.hovered ? start.tileHover : "transparent" }
                    contentItem: ColumnLayout {
                        spacing: 8
                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 56
                            Layout.preferredHeight: 56
                            radius: 17
                            color: start.tileBg
                            border.color: start.hasImage ? "#40ffffff" : start.ink.border
                            Icon { anchors.centerIn: parent; name: "plus"; size: 24; color: start.fg }
                        }
                        Label { Layout.alignment: Qt.AlignHCenter; text: "Ekle"; color: start.fgMuted; font.pixelSize: 12 }
                    }
                }
            }

            SectionTitle { visible: start.continueTabs.length > 0; text: "Diğer cihazlarda kaldığın yer"; section: "continue" }
            GridLayout {
                visible: start.continueTabs.length > 0
                Layout.fillWidth: true
                columns: content.width >= 520 ? 2 : 1
                columnSpacing: 9
                rowSpacing: 9
                Repeater {
                    model: start.continueTabs
                    Entry {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 230
                        title: modelData.title || start.hostWindow.siteFor(modelData.url)
                        detail: (modelData.platform === "android" ? "📱 " : "💻 ") + modelData.device + " · " + start.hostWindow.siteFor(modelData.url)
                        address: modelData.url
                        removeHint: "Ana sayfada gösterme"
                        onRemoveRequested: start.hostWindow.hideContinue(modelData.url)
                        onClicked: start.hostWindow.go(start.browserPage, modelData.url)
                    }
                }
            }

            SectionTitle { visible: start.recentTabs.length > 0; text: "Açık sekmeler"; section: "tabs" }
            GridLayout {
                visible: start.recentTabs.length > 0
                Layout.fillWidth: true
                columns: content.width >= 520 ? 2 : 1
                columnSpacing: 9
                rowSpacing: 9
                Repeater {
                    model: start.recentTabs
                    Entry {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 230
                        title: modelData.caption === modelData.address ? start.hostWindow.siteFor(modelData.address) : modelData.caption
                        detail: start.hostWindow.siteFor(modelData.address)
                        address: modelData.address
                        liveIcon: modelData.iconUrl
                        removeHint: "Sekmeyi kapat"
                        onRemoveRequested: start.hostWindow.closeTab(modelData)
                        onClicked: start.hostWindow.selectPage(modelData)
                    }
                }
            }

            // Hiç yer imi yoksa diğer tarayıcılardan getirmeyi öner
            Rectangle {
                visible: !start.privateMode && start.hostWindow.bookmarksList.length === 0
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                radius: 14
                color: Qt.rgba(1, 1, 1, start.hostWindow.dark ? 0.06 : 0.55)
                border.color: Qt.rgba(1, 1, 1, 0.12)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 8
                    spacing: 10
                    Icon { name: "bookmarks"; size: 18; color: start.fg }
                    Label {
                        Layout.fillWidth: true
                        text: "Chrome, Firefox veya diğer tarayıcılardaki yer imlerini Gezer'e getir"
                        color: start.fg
                        font.pixelSize: 13
                        elide: Text.ElideRight
                    }
                    ControlButton { ink: start.ink; chosen: true; text: "Getir"; onClicked: start.hostWindow.openImport() }
                }
            }

            RowLayout {
                visible: start.topBookmarks.length > 0
                Layout.fillWidth: true
                SectionTitle { text: "Yer imleri"; section: "bookmarks" }
                ControlButton {
                    ink: start.ink
                    text: "Tümü"
                    iconName: "bookmarks"
                    iconSize: 14
                    textSize: 12
                    iconColor: start.fg
                    onClicked: start.hostWindow.openBookmarks()
                }
            }
            GridLayout {
                visible: start.topBookmarks.length > 0
                Layout.fillWidth: true
                columns: content.width >= 690 ? 4 : content.width >= 340 ? 2 : 1
                columnSpacing: 9
                rowSpacing: 9
                Repeater {
                    model: start.topBookmarks
                    Entry {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 160
                        title: modelData.title
                        detail: start.hostWindow.siteFor(modelData.url)
                        address: modelData.url
                        onClicked: start.hostWindow.go(start.browserPage, modelData.url)
                    }
                }
            }

            SectionTitle { visible: start.savedLayouts.length > 0; text: "Kayıtlı yan yana düzenler"; section: "layouts" }
            GridLayout {
                visible: start.savedLayouts.length > 0
                Layout.fillWidth: true
                columns: content.width >= 520 ? 2 : 1
                columnSpacing: 9
                rowSpacing: 9
                Repeater {
                    model: start.savedLayouts
                    Entry {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 230
                        title: modelData.name
                        detail: start.hostWindow.siteFor(modelData.left) + " · " + start.hostWindow.siteFor(modelData.right)
                        symbol: "split"
                        onClicked: start.hostWindow.openWorkspace(modelData)
                    }
                }
            }

            Item { Layout.preferredHeight: 40 }
        }
    }

    // Ana sayfayı kişiselleştir
    ControlButton {
        visible: !start.privateMode
        anchors { right: parent.right; bottom: parent.bottom; margins: 18 }
        ink: start.ink
        iconName: "image"
        iconColor: start.fg
        text: "Kişiselleştir"
        textSize: 12
        hint: "Arka plan görseli, saat ve kısayollar"
        background: Rectangle {
            radius: 16
            color: parent.hovered ? start.tileHover : start.tileBg
            border.color: start.hasImage ? "#30ffffff" : start.ink.hairline
        }
        onClicked: start.hostWindow.openSettings("home")
    }
}
