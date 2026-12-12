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
    title: active && !active.home ? (active.caption + " — Gezer") : "Gezer"
    flags: Qt.Window | Qt.FramelessWindowHint
    color: ink.canvas

    Browser { id: browser }
    Theme { id: ink; dark: window.dark }

    property bool dark: false
    property bool panelOpen: true
    property bool initialized: false
    property bool testing: browser.smoke_test()
    property var tabs: []
    property var closedTabs: []
    property var workspaces: []
    property var customShortcuts: []
    property var active: null
    property var primary: null
    property var secondary: null
    property var downloads: []

    readonly property url logoUrl: browser.logo()
    readonly property url wallpaperUrl: browser.wallpaper()
    readonly property alias parkingItem: parking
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

    readonly property int activeDownloadCount: {
        let count = 0
        for (const d of downloads) {
            if (d && d.state === WebEngineDownloadRequest.DownloadInProgress)
                count++
        }
        return count
    }
    readonly property real aggregateDownloadProgress: {
        let received = 0
        let total = 0
        for (const d of downloads) {
            if (d && d.state === WebEngineDownloadRequest.DownloadInProgress && d.totalBytes > 0) {
                received += d.receivedBytes
                total += d.totalBytes
            }
        }
        return total > 0 ? received / total : 0
    }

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

    function openShortcutDialog() {
        shortcutName.clear()
        shortcutAddress.clear()
        shortcutDialog.open()
    }

    function removeCustomShortcut(address) {
        customShortcuts = customShortcuts.filter(item => item.address !== address)
        queueSave()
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

    function addTab(address, show, pinned) {
        const page = tabComponent.createObject(parking, {
            ink: ink,
            webProfile: normalProfile,
            hostWindow: window,
            pinned: pinned === true
        })
        if (page.pinned) {
            let insertAt = 0
            while (insertAt < tabs.length && tabs[insertAt].pinned)
                insertAt++
            const copy = tabs.slice()
            copy.splice(insertAt, 0, page)
            tabs = copy
        } else {
            tabs = tabs.concat(page)
        }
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
        if (!page || page.pinned)
            return
        const position = tabs.indexOf(page)
        if (position < 0)
            return
        if (page.address) {
            closedTabs = [page.address].concat(closedTabs).slice(0, 25)
        }
        tabs = tabs.filter(entry => entry !== page)
        if (page === primary) {
            primary = secondary || tabs[Math.min(position, tabs.length - 1)] || null
            secondary = null
        } else if (page === secondary) {
            secondary = null
        }
        if (!primary)
            primary = addTab("", false, false)
        if (active === page)
            active = primary
        arrange()
        page.destroy()
        queueSave()
    }

    function reopenClosedTab() {
        if (!closedTabs.length)
            return
        const address = closedTabs[0]
        closedTabs = closedTabs.slice(1)
        addTab(address, true, false)
    }

    function duplicateTab(page) {
        if (!page) return
        addTab(page.address, true, false)
    }

    function togglePin(page) {
        if (!page) return
        const idx = tabs.indexOf(page)
        if (idx < 0) return
        page.pinned = !page.pinned
        const rest = tabs.filter(entry => entry !== page)
        let pinEnd = 0
        while (pinEnd < rest.length && rest[pinEnd].pinned)
            pinEnd++
        rest.splice(pinEnd, 0, page)
        tabs = rest
        queueSave()
    }

    function closeOtherTabs(keepPage) {
        if (!keepPage) return
        const toClose = tabs.filter(entry => entry !== keepPage && !entry.pinned)
        for (const entry of toClose)
            closeTab(entry)
    }

    function reorderTabs(fromIndex, toIndex) {
        if (fromIndex < 0 || toIndex < 0 || fromIndex >= tabs.length || toIndex >= tabs.length || fromIndex === toIndex)
            return
        const copy = tabs.slice()
        const moved = copy.splice(fromIndex, 1)[0]
        copy.splice(toIndex, 0, moved)
        tabs = copy
        queueSave()
    }

    function switchTabByOffset(delta) {
        if (tabs.length < 2) return
        const idx = Math.max(0, tabs.indexOf(active))
        const next = (idx + delta + tabs.length) % tabs.length
        selectPage(tabs[next])
    }

    function switchTabByNumber(num) {
        if (!tabs.length) return
        const idx = num === 9 ? tabs.length - 1 : Math.min(num - 1, tabs.length - 1)
        selectPage(tabs[idx])
    }

    function toggleSplit() {
        if (secondary) {
            primary = active
            secondary = null
        } else {
            secondary = tabs.find(entry => entry !== primary) || addTab("", false, false)
        }
        arrange()
        queueSave()
    }

    function splitWith(page) {
        if (!page || page === primary) return
        secondary = page
        active = page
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
            addTab("", true, false)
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
        primary = tabs.find(tab => tab.address === space.left) || addTab(space.left, false, false)
        secondary = tabs.find(tab => tab !== primary && tab.address === space.right) || addTab(space.right, false, false)
        active = primary
        arrange()
        queueSave()
    }

    function queueSave() {
        if (initialized && !testing)
            storeTimer.restart()
    }

    function saveNow() {
        if (!testing) {
            let pinCount = 0
            for (const p of tabs) if (p.pinned) pinCount++
            browser.save(JSON.stringify({
                dark: dark,
                panelOpen: panelOpen,
                pinnedCount: pinCount,
                urls: tabs.map(page => page.address),
                current: Math.max(0, tabs.indexOf(active)),
                workspaces: workspaces,
                shortcuts: customShortcuts,
                split: primary && secondary ? [tabs.indexOf(primary), tabs.indexOf(secondary)] : null
            }))
        }
    }

    function restoreSession() {
        const state = testing ? {} : JSON.parse(browser.restore())
        dark = state.dark === true
        panelOpen = state.panelOpen !== false
        workspaces = state.workspaces || []
        customShortcuts = state.shortcuts || []
        const addresses = state.urls || []
        const pinnedCount = state.pinnedCount || 0
        for (let i = 0; i < addresses.length; i++)
            addTab(addresses[i], false, i < pinnedCount)
        if (!tabs.length)
            addTab("", false, false)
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
            addTab(initial, true, false)
        initialized = true
    }

    onClosing: saveNow()
    Component.onCompleted: restoreSession()

    Timer { id: storeTimer; interval: 250; onTriggered: window.saveNow() }

    // Klavye kısayolları
    Shortcut { sequence: "Ctrl+T"; onActivated: window.addTab("", true, false) }
    Shortcut { sequence: "Ctrl+W"; onActivated: window.closeTab(window.active) }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: window.reopenClosedTab() }
    Shortcut { sequence: "Ctrl+L"; onActivated: addressBar.focusAddress() }
    Shortcut { sequence: "Ctrl+R"; onActivated: if (window.active) window.active.reload() }
    Shortcut { sequence: "F5"; onActivated: if (window.active) window.active.reload() }
    Shortcut { sequence: "Escape"; onActivated: if (window.active && window.active.loading) window.active.stop() }
    Shortcut { sequence: "Alt+Left"; onActivated: if (window.active) window.active.goBack() }
    Shortcut { sequence: "Alt+Right"; onActivated: if (window.active) window.active.goForward() }
    Shortcut { sequence: "Ctrl+B"; onActivated: window.toggleSidebar() }
    Shortcut { sequence: "Ctrl+J"; onActivated: downloadsDrawer.open() }
    Shortcut { sequence: "Ctrl+Shift+B"; onActivated: window.toggleSplit() }
    Shortcut { sequence: "Ctrl+Tab"; onActivated: window.switchTabByOffset(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; onActivated: window.switchTabByOffset(-1) }
    Shortcut { sequence: "Ctrl+1"; onActivated: window.switchTabByNumber(1) }
    Shortcut { sequence: "Ctrl+2"; onActivated: window.switchTabByNumber(2) }
    Shortcut { sequence: "Ctrl+3"; onActivated: window.switchTabByNumber(3) }
    Shortcut { sequence: "Ctrl+4"; onActivated: window.switchTabByNumber(4) }
    Shortcut { sequence: "Ctrl+5"; onActivated: window.switchTabByNumber(5) }
    Shortcut { sequence: "Ctrl+6"; onActivated: window.switchTabByNumber(6) }
    Shortcut { sequence: "Ctrl+7"; onActivated: window.switchTabByNumber(7) }
    Shortcut { sequence: "Ctrl+8"; onActivated: window.switchTabByNumber(8) }
    Shortcut { sequence: "Ctrl+9"; onActivated: window.switchTabByNumber(9) }

    // Chromium profili + Smart Scroll kullanıcı betiği
    WebEngineProfile {
        id: normalProfile
        storageName: "gezer"
        offTheRecord: window.testing
        Component.onCompleted: {
            const s = WebEngine.script()
            s.name = "gezer-smart-scroll"
            s.injectionPoint = WebEngineScript.DocumentReady
            s.worldId = WebEngineScript.ApplicationWorld
            s.runsOnSubFrames = true
            s.sourceCode = browser.smart_scroll_script()
            userScripts.insert(s)
        }
        onDownloadRequested: function(request) {
            window.downloads = [request].concat(window.downloads)
            request.accept()
            downloadsDrawer.open()
        }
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

    Component { id: tabComponent; BrowserPage {} }
    Item { id: parking; visible: false }

    // Mica arka plan: canlı renkli blur duvar kâğıdı + duvar kâğıdı yoksa zarif ambient gradyan
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: window.dark ? "#0d111d" : "#eef2ff" }
            GradientStop { position: 0.5; color: window.dark ? "#101218" : "#f5f7fa" }
            GradientStop { position: 1.0; color: window.dark ? "#14101c" : "#f0f4ff" }
        }
    }

    Image {
        id: wallpaper
        anchors.fill: parent
        source: window.wallpaperUrl
        visible: status === Image.Ready
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize.width: 1200
        opacity: window.dark ? 0.24 : 0.48
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && status === Image.Ready
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 0.72
            blurMax: 64
            saturation: 0.28
            brightness: window.dark ? -0.34 : 0.12
            autoPaddingEnabled: false
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Cam üst çubuk (Sekmeler + Adres çubuğu)
        Rectangle {
            color: ink.chrome
            Layout.fillWidth: true
            Layout.preferredHeight: 96

            // Üst kenar ince cam parıltısı
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 1
                color: ink.sheenTop
            }
            // Alt ayırıcı saç çizgisi
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1
                color: ink.hairline
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.topMargin: 6
                anchors.bottomMargin: 6
                spacing: 5

                // 1. Satır: Logo, Panel, Sekme Çubuğu, Tema ve Pencere Düğmeleri
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    ControlButton {
                        ink: ink
                        hint: "Ana sayfa"
                        contentItem: Image { source: window.logoUrl; fillMode: Image.PreserveAspectFit }
                        Layout.preferredWidth: 36
                        Layout.preferredHeight: 34
                        onClicked: window.showHome()
                    }
                    ControlButton {
                        ink: ink
                        text: "☰"
                        hint: window.panelOpen ? "Sol paneli kapat (Ctrl+B)" : "Sol paneli aç (Ctrl+B)"
                        chosen: window.panelOpen
                        onClicked: window.toggleSidebar()
                    }
                    WindowDragArea { Layout.preferredWidth: 8; Layout.fillHeight: true }

                    TabBar {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        ink: ink
                        tabs: window.tabs
                        activePage: window.active
                        primaryPage: window.primary
                        secondaryPage: window.secondary
                        canReopenClosed: window.closedTabs.length > 0
                        logoUrl: window.logoUrl
                        onSelectRequested: page => window.selectPage(page)
                        onCloseRequested: page => window.closeTab(page)
                        onNewTabRequested: window.addTab("", true, false)
                        onTogglePinRequested: page => window.togglePin(page)
                        onDuplicateRequested: page => window.duplicateTab(page)
                        onCloseOthersRequested: page => window.closeOtherTabs(page)
                        onReopenClosedRequested: window.reopenClosedTab()
                        onSplitWithRequested: page => window.splitWith(page)
                        onReorderRequested: (fromIdx, toIdx) => window.reorderTabs(fromIdx, toIdx)
                        onStartWindowMove: if (window.visibility !== Window.FullScreen) window.startSystemMove()
                        onToggleMaximized: window.toggleMaximized()
                    }

                    ControlButton {
                        ink: ink
                        text: window.dark ? "☀" : "☾"
                        hint: window.dark ? "Açık Mica tema" : "Karanlık cam tema"
                        onClicked: { window.dark = !window.dark; window.queueSave() }
                    }
                    WindowDragArea { Layout.preferredWidth: 12; Layout.fillHeight: true }

                    RowLayout {
                        visible: window.visibility !== Window.FullScreen
                        spacing: 2
                        ControlButton { ink: ink; text: "−"; hint: "Pencereyi küçült"; onClicked: window.showMinimized() }
                        ControlButton {
                            ink: ink
                            text: window.visibility === Window.Maximized ? "❐" : "□"
                            hint: window.visibility === Window.Maximized ? "Önceki boyuta dön" : "Pencereyi büyüt"
                            onClicked: window.toggleMaximized()
                        }
                        ControlButton {
                            ink: ink
                            text: "×"
                            textSize: 19
                            dangerHover: true
                            hint: "Pencereyi kapat"
                            onClicked: window.close()
                        }
                    }
                }

                // 2. Satır: Gezinme + Adres Çubuğu + Araçlar
                AddressBar {
                    id: addressBar
                    Layout.fillWidth: true
                    ink: ink
                    activePage: window.active
                    splitActive: window.secondary !== null
                    activeDownloadCount: window.activeDownloadCount
                    downloadProgress: window.aggregateDownloadProgress
                    onBackRequested: if (window.active) window.active.goBack()
                    onForwardRequested: if (window.active) window.active.goForward()
                    onReloadRequested: if (window.active) window.active.reload()
                    onNavigateRequested: input => window.go(window.active, input)
                    onSplitToggled: window.toggleSplit()
                    onDownloadsRequested: downloadsDrawer.open()
                }
            }
        }

        // Alt gövde: Sol Panel + Sayfa Bölmeleri
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Sidebar {
                id: sidebar
                ink: ink
                open: window.panelOpen
                workspaces: window.workspaces
                primaryPage: window.primary
                secondaryPage: window.secondary
                onOpenWorkspaceRequested: space => window.openWorkspace(space)
                onToggleSplitRequested: window.toggleSplit()
                onSaveWorkspaceRequested: {
                    workspaceName.clear()
                    workspaceDialog.open()
                    workspaceName.forceActiveFocus()
                }
                onHomeRequested: window.showHome()
                onDownloadsRequested: downloadsDrawer.open()
            }

            SplitView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                handle: Rectangle {
                    implicitWidth: 5
                    color: SplitHandle.pressed ? ink.accent : ink.hairline
                    Behavior on color { ColorAnimation { duration: 100 } }
                }
                Item { id: leftPane; SplitView.fillWidth: true; SplitView.minimumWidth: 280 }
                Item { id: rightPane; visible: !!window.secondary; SplitView.preferredWidth: parent.width / 2; SplitView.minimumWidth: 280 }
            }
        }
    }

    // Çerçevesiz pencere kenar ve köşe boyutlandırma
    Item {
        anchors.fill: parent
        visible: window.resizableFrame
        z: 20

        Rectangle { anchors.fill: parent; color: "transparent"; border.color: ink.border; border.width: 1 }
        ResizeHandle {
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: window.resizeCorner; rightMargin: window.resizeCorner }
            height: window.resizeWidth; edges: Qt.TopEdge; cursorShape: Qt.SizeVerCursor
        }
        ResizeHandle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: window.resizeCorner; rightMargin: window.resizeCorner }
            height: window.resizeWidth; edges: Qt.BottomEdge; cursorShape: Qt.SizeVerCursor
        }
        ResizeHandle {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: window.resizeCorner; bottomMargin: window.resizeCorner }
            width: window.resizeWidth; edges: Qt.LeftEdge; cursorShape: Qt.SizeHorCursor
        }
        ResizeHandle {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: window.resizeCorner; bottomMargin: window.resizeCorner }
            width: window.resizeWidth; edges: Qt.RightEdge; cursorShape: Qt.SizeHorCursor
        }
        ResizeHandle { anchors { left: parent.left; top: parent.top } width: window.resizeCorner; height: width; edges: Qt.TopEdge | Qt.LeftEdge; cursorShape: Qt.SizeFDiagCursor }
        ResizeHandle { anchors { right: parent.right; top: parent.top } width: window.resizeCorner; height: width; edges: Qt.TopEdge | Qt.RightEdge; cursorShape: Qt.SizeBDiagCursor }
        ResizeHandle { anchors { left: parent.left; bottom: parent.bottom } width: window.resizeCorner; height: width; edges: Qt.BottomEdge | Qt.LeftEdge; cursorShape: Qt.SizeBDiagCursor }
        ResizeHandle { anchors { right: parent.right; bottom: parent.bottom } width: window.resizeCorner; height: width; edges: Qt.BottomEdge | Qt.RightEdge; cursorShape: Qt.SizeFDiagCursor }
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
        width: Math.min(420, window.width)
        height: window.height
        background: Rectangle { color: ink.card; border.color: ink.border }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            RowLayout {
                Layout.fillWidth: true
                Label { text: "İndirmeler"; color: ink.text; font.pixelSize: 19; font.weight: Font.DemiBold; Layout.fillWidth: true }
                ControlButton { ink: ink; text: "×"; hint: "İndirme yöneticisini kapat"; onClicked: downloadsDrawer.close() }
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
                        font.pixelSize: 13
                        text: downloadRow.modelData.state === WebEngineDownloadRequest.DownloadCompleted ? "İndirildi" :
                            downloadRow.modelData.state === WebEngineDownloadRequest.DownloadInterrupted ? "İndirme kesildi" :
                            downloadRow.modelData.state === WebEngineDownloadRequest.DownloadCancelled ? "İptal edildi" :
                            downloadRow.modelData.isPaused ? "Duraklatıldı" : "İndiriliyor"
                    }
                    RowLayout {
                        visible: downloadRow.running
                        ControlButton {
                            ink: ink
                            text: downloadRow.modelData.isPaused ? "Devam et" : "Duraklat"
                            onClicked: downloadRow.modelData.isPaused ? downloadRow.modelData.resume() : downloadRow.modelData.pause()
                        }
                        ControlButton { ink: ink; text: "İptal et"; onClicked: downloadRow.modelData.cancel() }
                    }
                }
            }
        }
    }

    // Smoke test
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
        interval: 280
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
        interval: 280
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
