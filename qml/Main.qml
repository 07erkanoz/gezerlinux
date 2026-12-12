import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtWebEngine
import LifeOS.Gezer

ApplicationWindow {
    id: window
    visible: true
    width: 1440
    height: 900
    minimumWidth: 860
    minimumHeight: 560
    title: "Gezer"
    flags: Qt.Window | Qt.FramelessWindowHint
    color: ink.canvas

    Browser { id: browser }

    QtObject {
        id: ink
        readonly property color text: window.dark ? "#f5f5f5" : "#17191b"
        readonly property color muted: window.dark ? "#a8a8a8" : "#53585e"
        readonly property color canvas: window.dark ? "#0b0b0b" : "#f6f6f7"
        readonly property color glass: window.dark ? "#f2111111" : "#e9ffffff"
        readonly property color card: window.dark ? "#ee191919" : "#f5ffffff"
        readonly property color panel: window.dark ? "#ee121212" : "#e6fafafb"
        readonly property color hover: window.dark ? "#292929" : "#e8eaed"
        readonly property color border: window.dark ? "#3c3c3c" : "#cdd1d7"
        readonly property color hairline: window.dark ? "#2b2b2b" : "#e0e2e7"
    }

    property bool dark: false
    property bool panelOpen: true
    property bool initialized: false
    property bool testing: browser.smoke_test()
    property var tabs: []
    property var workspaces: []
    property var customShortcuts: []
    property var active: null
    property var primary: null
    property var secondary: null
    property var downloads: []
    readonly property url logoUrl: browser.logo()
    readonly property bool resizableFrame: visibility === Window.Windowed
    readonly property int resizeWidth: 5
    readonly property int resizeCorner: 12
    readonly property var defaultShortcuts: [
        { name: "AvukatOS", glyph: "⚖", address: "https://avukatos.com.tr/" },
        { name: "UYAP", glyph: "↗", address: "https://avukat.uyap.gov.tr/" },
        { name: "UETS", glyph: "✉", address: "https://ptt.etebligat.gov.tr/" },
        { name: "LifeOS", glyph: "◇", address: "https://lifeos.com.tr/" }
    ]
    readonly property var shortcuts: defaultShortcuts.concat(customShortcuts)

    function previewFor(url) {
        const page = tabs.find(entry => entry.address === url)
        return page ? page.previewUrl : ""
    }

    function siteFor(address) {
        return address.replace(/^https?:\/\//, "").split("/")[0].replace(/^www\./, "")
    }

    function labelFor(address) {
        const page = tabs.find(entry => entry.address === address)
        return page && page.caption !== address ? page.caption : siteFor(address)
    }

    function addShortcut() {
        const name = shortcutName.text.trim()
        const url = browser.destination(shortcutAddress.text)
        if (!name || !url || customShortcuts.length >= 12 ||
                shortcuts.some(item => item.address === url))
            return
        customShortcuts = customShortcuts.concat({ name: name, address: url })
        queueSave()
    }

    function go(page, value) {
        const url = browser.destination(value)
        if (page && url !== "")
            page.navigate(url)
    }

    function addTab(address, show) {
        const page = tabComponent.createObject(parking)
        tabs = tabs.concat(page)
        if (address)
            page.navigate(address)
        if (show)
            selectPage(page)
        queueSave()
        return page
    }

    function selectPage(page) {
        if (!page)
            return
        if (page !== primary && page !== secondary) {
            if (secondary && active === secondary)
                secondary = page
            else
                primary = page
        }
        active = page
        arrange()
        queueSave()
    }

    function arrange() {
        for (const entry of tabs) {
            const target = entry === primary ? leftPane : entry === secondary ? rightPane : parking
            if (entry.parent !== target)
                entry.parent = target
            if (target !== parking)
                entry.hasBeenShown = true
        }
    }

    function closeTab(page) {
        const position = tabs.indexOf(page)
        if (position < 0)
            return
        tabs = tabs.filter(entry => entry !== page)
        if (page === primary) {
            primary = secondary || tabs[Math.min(position, tabs.length - 1)] || null
            secondary = null
        } else if (page === secondary) {
            secondary = null
        }
        if (!primary)
            primary = addTab("", false)
        if (active === page)
            active = primary
        arrange()
        page.destroy()
        queueSave()
    }

    function toggleSplit() {
        if (secondary) {
            primary = active
            secondary = null
        } else {
            secondary = tabs.find(entry => entry !== primary) || addTab("", false)
        }
        arrange()
        queueSave()
    }

    function toggleSidebar() {
        panelOpen = !panelOpen
        queueSave()
    }

    function toggleMaximized() {
        if (visibility === Window.Maximized)
            showNormal()
        else if (visibility !== Window.FullScreen)
            showMaximized()
    }

    function showHome() {
        const home = tabs.find(page => page.home)
        if (home)
            selectPage(home)
        else
            addTab("", true)
    }

    function saveWorkspace() {
        const name = workspaceName.text.trim()
        if (!name || !primary || !secondary || !primary.address || !secondary.address)
            return
        const space = { name: name, left: primary.address, right: secondary.address }
        workspaces = [space].concat(workspaces.filter(item => item.name !== name))
        queueSave()
    }

    function openWorkspace(space) {
        primary = tabs.find(tab => tab.address === space.left) || addTab(space.left, false)
        secondary = tabs.find(tab => tab !== primary && tab.address === space.right) || addTab(space.right, false)
        active = primary
        arrange()
        queueSave()
    }

    function queueSave() {
        if (initialized && !testing)
            storeTimer.restart()
    }

    function saveNow() {
        if (!testing)
            browser.save(JSON.stringify({
                dark: dark, panelOpen: panelOpen, urls: tabs.map(page => page.address),
                current: Math.max(0, tabs.indexOf(active)), workspaces: workspaces, shortcuts: customShortcuts,
                split: primary && secondary ? [tabs.indexOf(primary), tabs.indexOf(secondary)] : null
            }))
    }

    function restoreSession() {
        const state = testing ? {} : JSON.parse(browser.restore())
        dark = state.dark === true
        panelOpen = state.panelOpen !== false
        workspaces = state.workspaces || []
        customShortcuts = state.shortcuts || []
        const addresses = state.urls || []
        for (const address of addresses)
            addTab(address, false)
        if (!tabs.length)
            addTab("", false)
        if (state.split) {
            primary = tabs[state.split[0]]
            secondary = tabs[state.split[1]]
            active = tabs[state.current] === secondary ? secondary : primary
            arrange()
        } else {
            selectPage(tabs[state.current || 0])
        }
        const initial = browser.initial_page()
        if (initial)
            addTab(initial, true)
        initialized = true
    }

    onClosing: saveNow()
    Component.onCompleted: restoreSession()
    Timer { id: storeTimer; interval: 250; onTriggered: window.saveNow() }
    Shortcut { sequence: "Ctrl+T"; onActivated: window.addTab("", true) }
    Shortcut { sequence: "Ctrl+W"; onActivated: window.closeTab(window.active) }
    Shortcut { sequence: "Ctrl+L"; onActivated: { addressField.forceActiveFocus(); addressField.selectAll() } }
    Shortcut { sequence: "Ctrl+B"; onActivated: window.toggleSidebar() }
    Shortcut { sequence: "Ctrl+J"; onActivated: downloadsDrawer.open() }
    Shortcut { sequence: "Ctrl+Shift+B"; onActivated: window.toggleSplit() }

    WebEngineProfile {
        id: normalProfile
        storageName: "gezer"
        offTheRecord: window.testing
        onDownloadRequested: function(request) {
            window.downloads = [request].concat(window.downloads)
            request.accept()
            downloadsDrawer.open()
        }
    }

    component ControlButton: Button {
        id: control
        property string hint: ""
        property bool chosen: false
        property bool alignLeft: false
        property int textSize: text.length < 3 ? 20 : 14
        flat: true
        implicitWidth: Math.max(38, contentItem.implicitWidth + 20)
        implicitHeight: 36
        hoverEnabled: true
        contentItem: Label {
            id: label
            text: control.text
            color: control.enabled ? ink.text : ink.muted
            horizontalAlignment: control.alignLeft ? Text.AlignLeft : Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            font.pixelSize: control.textSize
        }
        background: Rectangle {
            radius: 8
            color: control.hovered || control.chosen || control.visualFocus ? ink.hover : "transparent"
        }
        ToolTip.visible: hovered && hint !== ""
        ToolTip.text: hint
        ToolTip.delay: 400
        Accessible.name: hint || text
    }

    component WindowDragArea: Item {
        TapHandler {
            acceptedButtons: Qt.LeftButton
            onDoubleTapped: window.toggleMaximized()
        }
        DragHandler {
            target: null
            acceptedButtons: Qt.LeftButton
            xAxis.enabled: true
            yAxis.enabled: true
            onActiveChanged: {
                if (active && window.visibility !== Window.FullScreen)
                    window.startSystemMove()
            }
        }
    }

    component ResizeHandle: MouseArea {
        required property int edges
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        onPressed: function(mouse) {
            mouse.accepted = window.startSystemResize(edges)
        }
    }

    component PreviewTile: Rectangle {
        id: tile
        property url source
        property string title: ""
        property string site: ""
        color: window.dark ? "#202020" : "#f8f9fa"
        radius: 11
        clip: true
        border.color: ink.hairline
        Image {
            id: tileImage
            anchors.fill: parent
            source: tile.source
            visible: status === Image.Ready
            fillMode: Image.PreserveAspectCrop
            verticalAlignment: Image.AlignTop
            asynchronous: true
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8
            visible: !tileImage.visible
            Rectangle {
                Layout.fillWidth: true
                height: 24
                radius: 6
                color: ink.hover
                Label {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 6
                    text: tile.site
                    elide: Text.ElideRight
                    color: ink.muted
                    font.pixelSize: 11
                    verticalAlignment: Text.AlignVCenter
                }
            }
            Label {
                Layout.fillWidth: true
                text: tile.title
                color: ink.text
                elide: Text.ElideRight
                font.pixelSize: 15
                font.weight: Font.DemiBold
            }
            Repeater {
                model: [1, 0.78, 0.9]
                Rectangle {
                    required property real modelData
                    Layout.preferredWidth: (tile.width - 24) * modelData
                    height: 7
                    radius: 3
                    color: ink.hairline
                }
            }
            Item { Layout.fillHeight: true }
        }
    }

    component HomeCard: Control {
        id: card
        required property string heading
        property bool actionable: true
        signal activated()
        property Component body
        padding: 20
        implicitHeight: 261
        hoverEnabled: true
        activeFocusOnTab: actionable
        Accessible.role: actionable ? Accessible.Button : Accessible.Pane
        Accessible.name: heading
        Keys.onReturnPressed: if (actionable) activated()
        Keys.onSpacePressed: if (actionable) activated()
        TapHandler { enabled: card.actionable; onTapped: card.activated() }
        background: Rectangle {
            radius: 18
            color: ink.card
            border.color: card.activeFocus || (card.hovered && card.actionable) ? ink.muted : ink.border
        }
        contentItem: ColumnLayout {
            spacing: 16
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: card.heading
                    color: ink.text
                    font.pixelSize: 21
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                Label { visible: card.actionable; text: "›"; color: ink.muted; font.pixelSize: 25 }
            }
            Loader { sourceComponent: card.body; Layout.fillWidth: true; Layout.fillHeight: true }
        }
    }

    component BrowserPage: Item {
        id: page
        anchors.fill: parent
        property string address: ""
        property bool home: true
        property bool hasBeenShown: false
        property var preview: null
        property string previewAddress: ""
        readonly property url previewUrl: preview && previewAddress === address ? preview.url : ""
        property string caption: web.item && web.item.title ? web.item.title : address || "Yeni sekme"
        readonly property bool canGoBack: !!(web.item && web.item.canGoBack)
        readonly property bool canGoForward: !!(web.item && web.item.canGoForward)
        readonly property bool loading: !!(web.item && web.item.loading)

        function navigate(url) {
            home = false
            if (web.item)
                web.item.url = url
            address = url
        }

        function goBack() { if (canGoBack) web.item.goBack() }
        function goForward() { if (canGoForward) web.item.goForward() }
        function reload() { if (web.item) loading ? web.item.stop() : web.item.reload() }

        function adopt(request) {
            address = request.requestedUrl.toString()
            home = false
            if (web.item)
                request.openIn(web.item)
        }

        Timer {
            id: thumbnailTimer
            interval: 320
            onTriggered: {
                if (web.item && page.parent !== parking && web.item.width >= 280) {
                    const address = page.address
                    web.item.grabToImage(function(result) {
                        if (page.address === address) {
                            page.preview = result
                            page.previewAddress = address
                        }
                    }, Qt.size(444, 250))
                }
            }
        }

        Loader {
            id: web
            anchors.fill: parent
            active: !page.home && page.hasBeenShown
            sourceComponent: WebEngineView {
                profile: normalProfile
                url: page.address
                backgroundColor: ink.canvas
                // Qt WebEngine uses its built-in plugin to display inline PDF files.
                settings.pluginsEnabled: true
                settings.pdfViewerEnabled: true
                settings.fullScreenSupportEnabled: true
                settings.unknownUrlSchemePolicy: WebEngineSettings.DisallowUnknownUrlSchemes
                onLoadingChanged: function(request) {
                    if (request.status === WebEngineView.LoadSucceededStatus)
                        thumbnailTimer.restart()
                }
                onUrlChanged: {
                    const value = url.toString()
                    if (value.startsWith("https://") || value.startsWith("http://")) {
                        page.address = value
                        window.queueSave()
                    }
                }
                onActiveFocusChanged: if (activeFocus && (page === window.primary || page === window.secondary)) {
                    window.active = page
                }
                onNewWindowRequested: function(request) {
                    window.addTab("", true).adopt(request)
                }
                onFullScreenRequested: function(request) {
                    request.accept()
                    if (!window.testing) {
                        if (request.toggleOn)
                            window.showFullScreen()
                        else
                            window.showNormal()
                    }
                }
            }
        }

        ScrollView {
            anchors.fill: parent
            visible: page.home
            clip: true
            contentWidth: availableWidth
            ColumnLayout {
                id: homeLayout
                width: Math.min(1110, parent.width - 52)
                x: (parent.width - width) / 2
                spacing: 29
                Item { Layout.preferredHeight: 26 }
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Math.min(790, homeLayout.width)
                    Layout.preferredHeight: 57
                    radius: 15
                    color: ink.card
                    border.color: ink.border
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 17
                        anchors.rightMargin: 16
                        spacing: 10
                        Label { text: "⌕"; color: ink.text; font.pixelSize: 27 }
                        TextField {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: ink.text
                            placeholderTextColor: ink.muted
                            placeholderText: "Ara veya adres yaz"
                            font.pixelSize: 19
                            selectByMouse: true
                            background: null
                            onAccepted: window.go(page, text)
                        }
                    }
                }
                Flow {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Math.min(584, homeLayout.width)
                    Layout.preferredHeight: childrenRect.height
                    spacing: 16
                    Repeater {
                        model: window.shortcuts
                        Column {
                            id: shortcutTile
                            required property var modelData
                            required property int index
                            width: 104
                            spacing: 10
                            ControlButton {
                                id: shortcutButton
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: shortcutTile.modelData.glyph || shortcutTile.modelData.name.charAt(0).toUpperCase()
                                hint: shortcutTile.modelData.name
                                width: 76
                                height: 72
                                textSize: 27
                                background: Rectangle {
                                    radius: 13
                                    color: shortcutButton.hovered ? ink.hover : ink.card
                                    border.color: ink.border
                                }
                                onClicked: window.go(page, shortcutTile.modelData.address)
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    enabled: shortcutTile.index >= window.defaultShortcuts.length
                                    onTapped: removeShortcutMenu.popup()
                                }
                                Menu {
                                    id: removeShortcutMenu
                                    MenuItem {
                                        text: "Kısayolu kaldır"
                                        onTriggered: {
                                            window.customShortcuts = window.customShortcuts.filter(
                                                        item => item.address !== shortcutTile.modelData.address)
                                            window.queueSave()
                                        }
                                    }
                                }
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: parent.width - 4
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: shortcutTile.modelData.name
                                color: ink.text
                                font.pixelSize: 15
                                font.weight: Font.Medium
                            }
                        }
                    }
                    Column {
                        width: 104
                        spacing: 10
                        visible: window.customShortcuts.length < 12
                        ControlButton {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 76
                            height: 72
                            text: "+"
                            textSize: 30
                            hint: "Kısayol ekle"
                            background: Rectangle { radius: 13; color: ink.card; border.color: ink.border }
                            onClicked: {
                                shortcutName.clear()
                                shortcutAddress.clear()
                                shortcutDialog.open()
                            }
                        }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "Ekle"
                            color: ink.text
                            font.pixelSize: 15
                            font.weight: Font.Medium
                        }
                    }
                }
                Item { Layout.preferredHeight: 5 }
                GridLayout {
                    id: homeCards
                    columns: width >= 610 ? 2 : 1
                    columnSpacing: 20
                    rowSpacing: 14
                    Layout.fillWidth: true
                    readonly property var last: window.tabs.find(entry => entry !== page && entry.address) || null
                    readonly property var space: window.workspaces[0] || null
                    HomeCard {
                        Layout.fillWidth: true
                        heading: "Kaldığın yerden"
                        actionable: !!homeCards.last
                        onActivated: window.selectPage(homeCards.last)
                        body: RowLayout {
                            spacing: 13
                            PreviewTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 240
                                source: homeCards.last ? homeCards.last.previewUrl : ""
                                title: homeCards.last ? window.labelFor(homeCards.last.address) : "Yeni sekme"
                                site: homeCards.last ? window.siteFor(homeCards.last.address) : "Ara veya adres yaz"
                            }
                            ColumnLayout {
                                Layout.preferredWidth: 144
                                Layout.fillWidth: true
                                spacing: 5
                                Label {
                                    Layout.fillWidth: true
                                    text: homeCards.last ? window.labelFor(homeCards.last.address) : "Açık sayfalar"
                                    color: ink.text
                                    font.pixelSize: 16
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: homeCards.last ? window.siteFor(homeCards.last.address) : "Bir sayfa açınca burada görünür."
                                    color: ink.muted
                                    wrapMode: Text.WordWrap
                                    font.pixelSize: 13
                                }
                            }
                        }
                    }
                    HomeCard {
                        Layout.fillWidth: true
                        heading: "Çalışma alanları"
                        actionable: homeCards.space !== null || window.secondary === null
                        onActivated: {
                            if (homeCards.space)
                                window.openWorkspace(homeCards.space)
                            else if (!window.secondary)
                                window.toggleSplit()
                        }
                        body: RowLayout {
                            spacing: 13
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 240
                                spacing: 5
                                PreviewTile {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 1
                                    source: homeCards.space ? window.previewFor(homeCards.space.left) : ""
                                    title: homeCards.space ? window.labelFor(homeCards.space.left) : "Sol bölme"
                                    site: homeCards.space ? window.siteFor(homeCards.space.left) : ""
                                }
                                PreviewTile {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 1
                                    source: homeCards.space ? window.previewFor(homeCards.space.right) : ""
                                    title: homeCards.space ? window.labelFor(homeCards.space.right) : "Sağ bölme"
                                    site: homeCards.space ? window.siteFor(homeCards.space.right) : ""
                                }
                            }
                            ColumnLayout {
                                Layout.preferredWidth: 144
                                Layout.fillWidth: true
                                spacing: 5
                                Label {
                                    Layout.fillWidth: true
                                    text: homeCards.space ? homeCards.space.name : "Yan yana aç"
                                    color: ink.text
                                    font.pixelSize: 16
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: homeCards.space ? "Kayıtlı iki sekme" : "İki sayfayı tek alanda kaydet."
                                    color: ink.muted
                                    wrapMode: Text.WordWrap
                                    font.pixelSize: 13
                                }
                            }
                        }
                    }
                }
                Item { Layout.preferredHeight: 30 }
            }
        }
    }

    Component { id: tabComponent; BrowserPage {} }
    Item { id: parking; visible: false }

    Image {
        id: wallpaper
        anchors.fill: parent
        source: "file:///usr/share/wallpapers/LifeOS-Ortakoy/contents/images/3840x1867.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize.width: 1200
        opacity: window.dark ? 0.11 : 0.37
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && status === Image.Ready
        layer.effect: MultiEffect {
            blurEnabled: true; blur: 0.30; blurMax: 24
            saturation: -1; brightness: window.dark ? -0.52 : 0.15
            autoPaddingEnabled: false
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            color: ink.glass
            Layout.fillWidth: true
            Layout.preferredHeight: 110
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 7
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    ControlButton {
                        hint: "Ana sayfa"
                        contentItem: Image { source: window.logoUrl; fillMode: Image.PreserveAspectFit }
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 38
                        onClicked: window.showHome()
                    }
                    ControlButton { text: "☰"; hint: window.panelOpen ? "Sol paneli kapat" : "Sol paneli aç"; onClicked: window.toggleSidebar() }
                    WindowDragArea { Layout.preferredWidth: window.panelOpen ? 56 : 16; Layout.fillHeight: true }
                    Flickable {
                        id: tabViewport
                        Layout.fillWidth: true
                        Layout.preferredHeight: 42
                        clip: true
                        contentWidth: Math.max(width, tabStrip.implicitWidth)
                        contentHeight: height
                        interactive: tabStrip.implicitWidth > width
                        boundsBehavior: Flickable.StopAtBounds
                        WindowDragArea {
                            x: tabStrip.implicitWidth
                            width: Math.max(0, tabViewport.width - x)
                            height: tabViewport.height
                        }
                        Row {
                            id: tabStrip
                            spacing: 4
                            Repeater {
                                model: window.tabs
                                delegate: Rectangle {
                                    id: tabChrome
                                    required property var modelData
                                    width: 205
                                    height: 38
                                    radius: 9
                                    color: window.active === modelData ? ink.card : ink.panel
                                    border.color: window.active === modelData ? ink.border : ink.hairline
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 3
                                        spacing: 4
                                        ControlButton {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            alignLeft: true
                                            text: tabChrome.modelData.caption
                                            hint: text
                                            onClicked: window.selectPage(tabChrome.modelData)
                                        }
                                        ControlButton {
                                            text: "×"
                                            hint: "Sekmeyi kapat"
                                            Layout.preferredWidth: 29
                                            onClicked: window.closeTab(tabChrome.modelData)
                                        }
                                    }
                                }
                            }
                            ControlButton { text: "+"; hint: "Yeni sekme"; onClicked: window.addTab("", true) }
                        }
                    }
                    ControlButton {
                        text: window.dark ? "☀" : "☾"
                        hint: window.dark ? "Beyaz Mica" : "Saf karanlık"
                        onClicked: { window.dark = !window.dark; window.queueSave() }
                    }
                    WindowDragArea { Layout.preferredWidth: 22; Layout.fillHeight: true }
                    RowLayout {
                        visible: window.visibility !== Window.FullScreen
                        spacing: 1
                        ControlButton { text: "−"; hint: "Pencereyi küçült"; onClicked: window.showMinimized() }
                        ControlButton {
                            text: window.visibility === Window.Maximized ? "❐" : "□"
                            hint: window.visibility === Window.Maximized ? "Önceki boyuta dön" : "Pencereyi büyüt"
                            onClicked: window.toggleMaximized()
                        }
                        ControlButton { text: "×"; hint: "Pencereyi kapat"; onClicked: window.close() }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    ControlButton { text: "←"; hint: "Geri"; enabled: !!(window.active && window.active.canGoBack); onClicked: window.active.goBack() }
                    ControlButton { text: "→"; hint: "İleri"; enabled: !!(window.active && window.active.canGoForward); onClicked: window.active.goForward() }
                    ControlButton { text: window.active && window.active.loading ? "×" : "↻"; hint: "Yenile / durdur"; onClicked: if (window.active) window.active.reload() }
                    TextField {
                        id: addressField
                        Layout.fillWidth: true
                        Layout.preferredHeight: 39
                        text: window.active ? window.active.address : ""
                        color: ink.text
                        selectByMouse: true
                        placeholderText: "Ara veya adres yaz"
                        placeholderTextColor: ink.muted
                        font.pixelSize: 15
                        leftPadding: 13
                        background: Rectangle { radius: 10; color: ink.card; border.color: ink.border }
                        onAccepted: { window.go(window.active, text); focus = false }
                    }
                    ControlButton { text: "◫"; hint: "Yan yana görünüm"; chosen: window.secondary !== null; onClicked: window.toggleSplit() }
                    ControlButton { text: "↓"; hint: "İndirmeler"; onClicked: downloadsDrawer.open() }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0
            Rectangle {
                id: sidebar
                property real panelWidth: window.panelOpen ? 226 : 0
                Layout.fillHeight: true
                Layout.preferredWidth: panelWidth
                visible: panelWidth > 0
                clip: true
                color: ink.panel
                Rectangle { anchors.right: parent.right; height: parent.height; width: 1; color: ink.hairline }
                Behavior on panelWidth { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                ColumnLayout {
                    width: 226
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    spacing: 6
                    Label {
                        Layout.leftMargin: 18
                        Layout.topMargin: 19
                        Layout.bottomMargin: 8
                        text: "Çalışma alanları"
                        color: ink.text
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: availableWidth
                        ColumnLayout {
                            width: 202
                            x: 12
                            Repeater {
                                model: window.workspaces
                                ControlButton {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    alignLeft: true
                                    text: modelData.name
                                    hint: modelData.name
                                    chosen: window.primary && window.secondary &&
                                            window.primary.address === modelData.left && window.secondary.address === modelData.right
                                    onClicked: window.openWorkspace(modelData)
                                }
                            }
                            ControlButton {
                                Layout.fillWidth: true
                                alignLeft: true
                                text: window.secondary ? "＋  Alanı kaydet" : "◫  Yan yana aç"
                                enabled: !window.secondary || !!(window.primary && window.primary.address && window.secondary.address)
                                onClicked: {
                                    if (!window.secondary) {
                                        window.toggleSplit()
                                    } else {
                                        workspaceName.clear()
                                        workspaceDialog.open()
                                        workspaceName.forceActiveFocus()
                                    }
                                }
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        Layout.preferredHeight: 1
                        color: ink.hairline
                    }
                    ControlButton { Layout.fillWidth: true; Layout.leftMargin: 10; alignLeft: true; text: "⌂  Ana sayfa"; onClicked: window.showHome() }
                    ControlButton { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.bottomMargin: 18; alignLeft: true; text: "↓  İndirmeler"; onClicked: downloadsDrawer.open() }
                }
            }
            SplitView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                handle: Rectangle { implicitWidth: 6; color: SplitHandle.pressed ? ink.muted : ink.border }
                Item { id: leftPane; SplitView.fillWidth: true; SplitView.minimumWidth: 280 }
                Item { id: rightPane; visible: !!window.secondary; SplitView.preferredWidth: parent.width / 2; SplitView.minimumWidth: 280 }
            }
        }
    }

    Item {
        anchors.fill: parent
        visible: window.resizableFrame
        z: 20

        Rectangle { anchors.fill: parent; color: "transparent"; border.color: ink.border; border.width: 1 }
        ResizeHandle {
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: window.resizeCorner; rightMargin: window.resizeCorner }
            height: window.resizeWidth
            edges: Qt.TopEdge
            cursorShape: Qt.SizeVerCursor
        }
        ResizeHandle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: window.resizeCorner; rightMargin: window.resizeCorner }
            height: window.resizeWidth
            edges: Qt.BottomEdge
            cursorShape: Qt.SizeVerCursor
        }
        ResizeHandle {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: window.resizeCorner; bottomMargin: window.resizeCorner }
            width: window.resizeWidth
            edges: Qt.LeftEdge
            cursorShape: Qt.SizeHorCursor
        }
        ResizeHandle {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: window.resizeCorner; bottomMargin: window.resizeCorner }
            width: window.resizeWidth
            edges: Qt.RightEdge
            cursorShape: Qt.SizeHorCursor
        }
        ResizeHandle {
            anchors { left: parent.left; top: parent.top }
            width: window.resizeCorner; height: width
            edges: Qt.TopEdge | Qt.LeftEdge
            cursorShape: Qt.SizeFDiagCursor
        }
        ResizeHandle {
            anchors { right: parent.right; top: parent.top }
            width: window.resizeCorner; height: width
            edges: Qt.TopEdge | Qt.RightEdge
            cursorShape: Qt.SizeBDiagCursor
        }
        ResizeHandle {
            anchors { left: parent.left; bottom: parent.bottom }
            width: window.resizeCorner; height: width
            edges: Qt.BottomEdge | Qt.LeftEdge
            cursorShape: Qt.SizeBDiagCursor
        }
        ResizeHandle {
            anchors { right: parent.right; bottom: parent.bottom }
            width: window.resizeCorner; height: width
            edges: Qt.BottomEdge | Qt.RightEdge
            cursorShape: Qt.SizeFDiagCursor
        }
    }

    Dialog {
        id: shortcutDialog
        title: "Kısayol ekle"
        anchors.centerIn: parent
        modal: true
        standardButtons: Dialog.Ok | Dialog.Cancel
        background: Rectangle { color: ink.card; radius: 14; border.color: ink.border }
        contentItem: ColumnLayout {
            TextField { id: shortcutName; placeholderText: "Ad"; Layout.preferredWidth: 295; maximumLength: 40 }
            TextField { id: shortcutAddress; placeholderText: "Adres"; Layout.fillWidth: true }
        }
        onOpened: shortcutName.forceActiveFocus()
        onAccepted: window.addShortcut()
    }

    Dialog {
        id: workspaceDialog
        title: "Çalışma alanını kaydet"
        anchors.centerIn: parent
        modal: true
        standardButtons: Dialog.Ok | Dialog.Cancel
        background: Rectangle { color: ink.card; radius: 14; border.color: ink.border }
        contentItem: TextField { id: workspaceName; placeholderText: "Çalışma alanı adı"; onAccepted: workspaceDialog.accept() }
        onAccepted: window.saveWorkspace()
    }

    Drawer {
        id: downloadsDrawer
        edge: Qt.RightEdge
        width: Math.min(425, window.width)
        height: window.height
        background: Rectangle { color: ink.card; border.color: ink.border }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            RowLayout {
                Layout.fillWidth: true
                Label { text: "İndirmeler"; color: ink.text; font.pixelSize: 20; Layout.fillWidth: true }
                ControlButton { text: "×"; hint: "İndirme yöneticisini kapat"; onClicked: downloadsDrawer.close() }
            }
            Label { visible: !window.downloads.length; text: "Henüz indirme yok."; color: ink.muted }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 14
                clip: true
                model: window.downloads
                delegate: ColumnLayout {
                    id: downloadRow
                    required property var modelData
                    readonly property bool running: modelData.state === WebEngineDownloadRequest.DownloadInProgress
                    width: ListView.view.width
                    Label { text: downloadRow.modelData.downloadFileName; color: ink.text; elide: Text.ElideRight; Layout.fillWidth: true }
                    ProgressBar {
                        Layout.fillWidth: true
                        from: 0; to: 1
                        indeterminate: downloadRow.running && downloadRow.modelData.totalBytes <= 0
                        value: downloadRow.modelData.totalBytes > 0 ? downloadRow.modelData.receivedBytes / downloadRow.modelData.totalBytes : 0
                    }
                    Label {
                        color: ink.muted
                        text: downloadRow.modelData.state === WebEngineDownloadRequest.DownloadCompleted ? "İndirildi" :
                            downloadRow.modelData.state === WebEngineDownloadRequest.DownloadInterrupted ? "İndirme kesildi" :
                            downloadRow.modelData.state === WebEngineDownloadRequest.DownloadCancelled ? "İptal edildi" :
                            downloadRow.modelData.isPaused ? "Duraklatıldı" : "İndiriliyor"
                    }
                    RowLayout {
                        visible: downloadRow.running
                        ControlButton {
                            text: downloadRow.modelData.isPaused ? "Devam et" : "Duraklat"
                            onClicked: downloadRow.modelData.isPaused ? downloadRow.modelData.resume() : downloadRow.modelData.pause()
                        }
                        ControlButton { text: "İptal et"; onClicked: downloadRow.modelData.cancel() }
                    }
                }
            }
        }
    }

    Timer {
        running: window.testing
        interval: 300
        onTriggered: {
            if (!(window.flags & Qt.FramelessWindowHint)) {
                Qt.exit(1)
                return
            }
            window.toggleSidebar()
            panelCheck.start()
        }
    }
    Timer {
        id: panelCheck
        interval: 220
        onTriggered: {
            if (window.panelOpen || sidebar.width > 1 || window.tabs.length < 1) {
                console.error("Sol panel denemesi", window.panelOpen, sidebar.width, window.tabs.length)
                Qt.exit(1)
                return
            }
            window.toggleSidebar()
            window.toggleSplit()
            splitCheck.start()
        }
    }
    Timer {
        id: splitCheck
        interval: 220
        onTriggered: {
            if (!window.panelOpen || sidebar.width < 200 || !rightPane.visible ||
                    leftPane.width < 280 || rightPane.width < 280) {
                console.error("Yerleşim denemesi", sidebar.width, leftPane.width, rightPane.width, rightPane.visible)
                Qt.exit(1)
            } else if (!window.active.address)
                Qt.exit(0)
            else
                loadCheck.start()
        }
    }
    Timer {
        id: loadCheck
        interval: 100
        repeat: true
        property int polls: 0
        onTriggered: {
            if (window.active.caption === "Gezer masaüstü deneme")
                Qt.exit(0)
            else if (++polls > 60)
                Qt.exit(1)
        }
    }
}
