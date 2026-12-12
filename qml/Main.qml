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
    property var loadedExtensions: []
    property int vaultVersion: 0
    property int libraryVersion: 0
    property var pendingSave: null
    property var allVaultMeta: []
    property var bookmarksList: []
    property var historyList: []
    property var notesList: []
    property var addressSuggestions: []
    property bool findBarOpen: false
    property var draggingSplitPage: null
    property real draggingSplitX: 0
    property string toastMessage: ""
    property string noteDraftUrl: ""
    property string noteDraftTitle: ""
    property string noteDraftQuote: ""

    readonly property var incognitoProfile: privateProfile
    property var normalProfile: null

    readonly property var activeSiteCredentials: {
        const _v = vaultVersion
        if (!active || !active.address || active.incognito) return []
        try { return JSON.parse(browser.vault_for_origin(active.address)) }
        catch (e) { return [] }
    }

    readonly property bool activeBookmarked: {
        const _v = libraryVersion
        if (!active || !active.address) return false
        return browser.bookmark_is_saved(active.address)
    }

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

    function refreshVault() {
        vaultVersion++
        try { allVaultMeta = JSON.parse(browser.vault_list_all()) }
        catch (e) { allVaultMeta = [] }
    }

    function openVault() {
        refreshVault()
        vaultDrawer.open()
    }

    function showToast(msg) {
        toastMessage = msg
        toastTimer.restart()
    }

    function copyText(text) {
        if (!text) return
        clipboardHelper.text = text
        clipboardHelper.selectAll()
        clipboardHelper.copy()
        showToast("Panoya kopyalandı")
    }

    function resolveDestination(text) {
        return browser.destination(text)
    }

    function formatEpoch(sec) {
        if (!sec) return ""
        const d = new Date(sec * 1000)
        return Qt.formatDateTime(d, "dd.MM.yyyy HH:mm")
    }

    function refreshBookmarks() {
        libraryVersion++
        try { bookmarksList = JSON.parse(browser.bookmarks_list()) }
        catch (e) { bookmarksList = [] }
    }

    function toggleActiveBookmark() {
        if (!active || !active.address) return
        const added = browser.bookmark_toggle(active.caption, active.address, "")
        refreshBookmarks()
        showToast(added ? "Yer imlerine eklendi" : "Yer imlerinden kaldırıldı")
    }

    function openBookmarks() {
        refreshBookmarks()
        bookmarksDrawer.open()
    }

    function refreshHistory(query) {
        try { historyList = JSON.parse(browser.history_list(query || "")) }
        catch (e) { historyList = [] }
    }

    function recordVisit(url, title) {
        if (!url || testing) return
        browser.history_record(url, title || url)
    }

    function openHistory() {
        historySearch.clear()
        refreshHistory("")
        historyDrawer.open()
    }

    function refreshNotes(query) {
        try { notesList = JSON.parse(browser.notes_list(query || "")) }
        catch (e) { notesList = [] }
    }

    function openNotes() {
        notesSearch.clear()
        refreshNotes("")
        notesDrawer.open()
    }

    function saveQuoteInstant(url, title, quote) {
        if (browser.note_add(url, title, quote, "")) {
            refreshNotes("")
            showToast("Alıntı kaydedildi")
        }
    }

    function openNoteDialog(url, title, quote) {
        noteDraftUrl = url || ""
        noteDraftTitle = title || ""
        noteDraftQuote = quote || ""
        noteInput.clear()
        noteDialog.open()
        noteInput.forceActiveFocus()
    }

    function openFindBar() {
        if (!active || active.home) return
        findBarOpen = true
        findInput.forceActiveFocus()
        findInput.selectAll()
    }

    function closeFindBar() {
        findBarOpen = false
        if (active) active.findText("", false)
    }

    function openUrlInSplit(url, incognito) {
        if (!url) return
        const page = addTab(url, false, false, incognito === true)
        splitWith(page)
    }

    function handleSplitDrop(page, globalX) {
        draggingSplitPage = null
        if (!page) return
        const dropRight = globalX >= (window.width / 2)
        if (dropRight) {
            if (primary === page) {
                const other = tabs.find(t => t !== page) || addTab("", false, false, false)
                primary = other
            }
            secondary = page
        } else {
            if (secondary === page) {
                secondary = primary
            } else if (!secondary && primary && primary !== page) {
                secondary = primary
            }
            primary = page
        }
        active = page
        arrange()
        queueSave()
    }

    function updateSuggestions(text) {
        if (!text || !text.trim()) {
            addressSuggestions = []
            return
        }
        try { addressSuggestions = JSON.parse(browser.suggest(text)) }
        catch (e) { addressSuggestions = [] }
    }

    function tryAutofillPage(page) {
        if (!page || !page.address || testing) return
        try {
            const creds = JSON.parse(browser.vault_for_origin(page.address))
            if (creds.length > 0) {
                const chosen = creds.find(c => c.autoLogin) || creds[0]
                page.fillCredential(chosen.username, chosen.password, chosen.autoLogin, false)
            }
        } catch (e) {}
    }

    function handleCapturedCredential(payload) {
        if (!payload || !payload.origin || !payload.username || !payload.password || testing)
            return
        const action = browser.vault_prompt_action(payload.origin, payload.username, payload.password)
        if (action === "save" || action === "update") {
            pendingSave = {
                action: action,
                origin: payload.origin,
                username: payload.username,
                password: payload.password,
                autoLogin: true
            }
        }
    }

    function acceptPendingSave() {
        if (!pendingSave) return
        browser.vault_save(pendingSave.origin, pendingSave.username, pendingSave.password, pendingSave.autoLogin)
        pendingSave = null
        refreshVault()
    }

    function neverSavePending() {
        if (!pendingSave) return
        browser.vault_never_save(pendingSave.origin)
        pendingSave = null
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

    function addTab(address, show, pinned, incognito) {
        const page = tabComponent.createObject(parking, {
            ink: ink,
            webProfile: normalProfile,
            hostWindow: window,
            pinned: pinned === true,
            incognito: incognito === true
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
            const persistent = tabs.filter(p => !p.incognito)
            let pinCount = 0
            for (const p of persistent) if (p.pinned) pinCount++
            const pIdx = persistent.indexOf(primary)
            const sIdx = persistent.indexOf(secondary)
            browser.save(JSON.stringify({
                dark: dark,
                panelOpen: panelOpen,
                pinnedCount: pinCount,
                urls: persistent.map(page => page.address),
                current: Math.max(0, persistent.indexOf(active)),
                workspaces: workspaces,
                shortcuts: customShortcuts,
                split: (pIdx >= 0 && sIdx >= 0 && pIdx !== sIdx) ? [pIdx, sIdx] : null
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
    Component.onCompleted: {
        initProfile(privateProfile, false)
        normalProfile = testing ? privateProfile : normalProfileProto.instance()
        if (!testing)
            initProfile(normalProfile, true)
        restoreSession()
    }

    function initProfile(prof, loadExt) {
        if (!prof) return
        const scrollScript = WebEngine.script()
        scrollScript.name = "gezer-smart-scroll"
        scrollScript.injectionPoint = WebEngineScript.DocumentReady
        scrollScript.worldId = WebEngineScript.ApplicationWorld
        scrollScript.runsOnSubFrames = true
        scrollScript.sourceCode = browser.smart_scroll_script()
        prof.userScripts.insert(scrollScript)

        if (loadExt) {
            const fillScript = WebEngine.script()
            fillScript.name = "gezer-autofill"
            fillScript.injectionPoint = WebEngineScript.DocumentReady
            fillScript.worldId = WebEngineScript.ApplicationWorld
            fillScript.runsOnSubFrames = true
            fillScript.sourceCode = browser.autofill_script()
            prof.userScripts.insert(fillScript)
        }
    }

    Timer { id: storeTimer; interval: 250; onTriggered: window.saveNow() }

    // Klavye kısayolları
    Shortcut { sequence: "Ctrl+T"; onActivated: window.addTab("", true, false, false) }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: window.addTab("", true, false, true) }
    Shortcut { sequence: "Ctrl+W"; onActivated: window.closeTab(window.active) }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: window.reopenClosedTab() }
    Shortcut { sequence: "Ctrl+L"; onActivated: addressBar.focusAddress() }
    Shortcut { sequence: "Ctrl+F"; onActivated: window.openFindBar() }
    Shortcut { sequence: "Ctrl+D"; onActivated: window.toggleActiveBookmark() }
    Shortcut { sequence: "Ctrl+H"; onActivated: window.openHistory() }
    Shortcut { sequence: "F12"; onActivated: if (window.active) window.active.toggleDevTools() }
    Shortcut { sequence: "Ctrl+Shift+I"; onActivated: if (window.active) window.active.toggleDevTools() }
    Shortcut { sequence: "Ctrl++"; onActivated: if (window.active) window.active.zoomIn() }
    Shortcut { sequence: "Ctrl+="; onActivated: if (window.active) window.active.zoomIn() }
    Shortcut { sequence: "Ctrl+-"; onActivated: if (window.active) window.active.zoomOut() }
    Shortcut { sequence: "Ctrl+0"; onActivated: if (window.active) window.active.zoomReset() }
    Shortcut { sequence: "Ctrl+R"; onActivated: if (window.active) window.active.reload() }
    Shortcut { sequence: "F5"; onActivated: if (window.active) window.active.reload() }
    Shortcut { sequence: "Escape"; onActivated: {
        if (window.findBarOpen) window.closeFindBar()
        else if (window.active && window.active.loading) window.active.stop()
    } }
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

    WebEngineProfilePrototype {
        id: normalProfileProto
        storageName: "gezer"
    }

    WebEngineProfilePrototype {
        id: privateProfileProto
    }
    readonly property var privateProfile: privateProfileProto.instance()

    Connections {
        target: window.normalProfile
        function onDownloadRequested(request) {
            window.downloads = [request].concat(window.downloads)
            request.accept()
            downloadsDrawer.open()
        }
    }

    Connections {
        target: window.privateProfile
        function onDownloadRequested(request) {
            window.downloads = [request].concat(window.downloads)
            request.accept()
            downloadsDrawer.open()
        }
    }

    Timer {
        id: extLoadTimer
        running: !window.testing
        interval: 400
        onTriggered: {
            if (!window.normalProfile || !window.normalProfile.extensionManager) return
            try {
                const dirs = JSON.parse(browser.bundled_extension_dirs())
                for (const dir of dirs)
                    window.normalProfile.extensionManager.loadExtension(dir)
            } catch (e) {}
        }
    }

    TextEdit { id: clipboardHelper; visible: false }
    Timer { id: toastTimer; interval: 2200; onTriggered: window.toastMessage = "" }

    Connections {
        target: window.normalProfile ? window.normalProfile.extensionManager : null
        function onLoadFinished(ext) {
            if (!ext || ext.error) {
                if (ext && ext.error)
                    console.warn("Uzantı yüklenemedi:", ext.path, ext.error)
                return
            }
            if (!ext.isEnabled)
                window.normalProfile.extensionManager.setExtensionEnabled(ext, true)
            const filtered = window.loadedExtensions.filter(item => item.id !== ext.id)
            window.loadedExtensions = filtered.concat({
                id: ext.id,
                name: ext.name,
                description: ext.description,
                popupUrl: ext.actionPopupUrl
            })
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
                        onDragSplitChanged: (page, active, gx) => {
                            window.draggingSplitPage = active ? page : null
                            window.draggingSplitX = gx
                        }
                        onDragSplitDropped: (page, gx) => window.handleSplitDrop(page, gx)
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
                    savedCredCount: window.activeSiteCredentials.length
                    loadedExtensions: window.loadedExtensions
                    bookmarked: window.activeBookmarked
                    suggestions: window.addressSuggestions
                    onBackRequested: if (window.active) window.active.goBack()
                    onForwardRequested: if (window.active) window.active.goForward()
                    onReloadRequested: if (window.active) window.active.reload()
                    onNavigateRequested: input => window.go(window.active, input)
                    onSplitToggled: window.toggleSplit()
                    onDownloadsRequested: downloadsDrawer.open()
                    onVaultRequested: window.openVault()
                    onBookmarkToggled: window.toggleActiveBookmark()
                    onIncognitoRequested: window.addTab("", true, false, true)
                    onZoomResetRequested: if (window.active) window.active.zoomReset()
                    onQueryEdited: text => window.updateSuggestions(text)
                    onExtensionClicked: ext => {
                        if (ext && ext.popupUrl && ext.popupUrl.toString() !== "") {
                            extensionPopup.extensionTitle = ext.name || "Uzantı"
                            extensionPopup.popupUrl = ext.popupUrl
                            extensionPopup.open()
                        }
                    }
                }
            }
        }

        // Sayfada Bul çubuğu (Ctrl+F)
        Rectangle {
            visible: window.findBarOpen
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? 44 : 0
            color: ink.card
            clip: true

            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1
                color: ink.hairline
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 8
                Label { text: "🔎"; font.pixelSize: 15 }
                TextField {
                    id: findInput
                    Layout.preferredWidth: Math.min(340, window.width * 0.45)
                    Layout.preferredHeight: 32
                    placeholderText: "Sayfada bul…"
                    placeholderTextColor: ink.muted
                    color: ink.text
                    font.pixelSize: 14
                    leftPadding: 10
                    background: Rectangle { radius: 8; color: ink.inputBg; border.color: ink.border }
                    onTextChanged: if (window.active) window.active.findText(text, false)
                    onAccepted: if (window.active) window.active.findText(text, false)
                }
                ControlButton { ink: ink; text: "↑"; hint: "Önceki eşleşme"; onClicked: if (window.active) window.active.findText(findInput.text, true) }
                ControlButton { ink: ink; text: "↓"; hint: "Sonraki eşleşme"; onClicked: if (window.active) window.active.findText(findInput.text, false) }
                Item { Layout.fillWidth: true }
                ControlButton { ink: ink; text: "×"; hint: "Kapat (Esc)"; onClicked: window.closeFindBar() }
            }
        }

        // Şifre kaydet / güncelle cam çubuğu
        Rectangle {
            visible: window.pendingSave !== null
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? 48 : 0
            color: ink.card
            clip: true

            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1
                color: ink.hairline
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 10

                Label {
                    text: "🔑"
                    font.pixelSize: 16
                }
                Label {
                    Layout.fillWidth: true
                    color: ink.text
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    text: window.pendingSave
                          ? (window.siteFor(window.pendingSave.origin) + " için \"" + window.pendingSave.username + "\" şifresi "
                             + (window.pendingSave.action === "update" ? "güncellensin mi?" : "kaydedilsin mi?"))
                          : ""
                }
                CheckBox {
                    id: autoLoginCheck
                    text: "Otomatik giriş"
                    checked: !!(window.pendingSave && window.pendingSave.autoLogin)
                    onToggled: if (window.pendingSave) window.pendingSave.autoLogin = checked
                    contentItem: Label {
                        leftPadding: autoLoginCheck.indicator.width + 6
                        text: autoLoginCheck.text
                        color: ink.text
                        font.pixelSize: 13
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                ControlButton {
                    ink: ink
                    chosen: true
                    text: window.pendingSave && window.pendingSave.action === "update" ? "Güncelle" : "Kaydet"
                    onClicked: window.acceptPendingSave()
                }
                ControlButton {
                    ink: ink
                    text: "Asla"
                    hint: "Bu site için bir daha sorma"
                    onClicked: window.neverSavePending()
                }
                ControlButton {
                    ink: ink
                    text: "×"
                    hint: "Kapat"
                    onClicked: window.pendingSave = null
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
                onBookmarksRequested: window.openBookmarks()
                onHistoryRequested: window.openHistory()
                onNotesRequested: window.openNotes()
                onDownloadsRequested: downloadsDrawer.open()
                onVaultRequested: window.openVault()
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                SplitView {
                    anchors.fill: parent
                    handle: Rectangle {
                        implicitWidth: 5
                        color: SplitHandle.pressed ? ink.accent : ink.hairline
                        Behavior on color { ColorAnimation { duration: 100 } }
                    }
                    Item { id: leftPane; SplitView.fillWidth: true; SplitView.minimumWidth: 280 }
                    Item { id: rightPane; visible: !!window.secondary; SplitView.preferredWidth: parent.width / 2; SplitView.minimumWidth: 280 }
                }

                // Sekme sürükleyip bırakarak kolay yan yana açma katmanı
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14
                    visible: window.draggingSplitPage !== null
                    z: 15

                    readonly property bool hoverLeft: window.draggingSplitX < (window.width / 2)

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 18
                        color: parent.hoverLeft ? Qt.rgba(ink.accent.r, ink.accent.g, ink.accent.b, 0.24) : ink.glass
                        border.width: parent.hoverLeft ? 2 : 1
                        border.color: parent.hoverLeft ? ink.accent : ink.border
                        Label {
                            anchors.centerIn: parent
                            text: "◧  Sol bölmeye bırak"
                            color: ink.text
                            font.pixelSize: 18
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 18
                        color: !parent.hoverLeft ? Qt.rgba(ink.accent.r, ink.accent.g, ink.accent.b, 0.24) : ink.glass
                        border.width: !parent.hoverLeft ? 2 : 1
                        border.color: !parent.hoverLeft ? ink.accent : ink.border
                        Label {
                            anchors.centerIn: parent
                            text: "◨  Sağ bölmeye bırak"
                            color: ink.text
                            font.pixelSize: 18
                            font.weight: Font.DemiBold
                        }
                    }
                }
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

    // Uzantı Popup'ı (AvukatOS UYAP vb.)
    Popup {
        id: extensionPopup
        property string extensionTitle: ""
        property url popupUrl
        x: Math.max(12, window.width - width - 16)
        y: 100
        width: 380
        height: 460
        padding: 0
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            radius: 14
            color: ink.card
            border.color: ink.border
        }

        contentItem: ColumnLayout {
            spacing: 0
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 10
                Label {
                    Layout.fillWidth: true
                    text: extensionPopup.extensionTitle
                    color: ink.text
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                ControlButton {
                    ink: ink
                    text: "×"
                    onClicked: extensionPopup.close()
                }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: ink.hairline }
            Loader {
                Layout.fillWidth: true
                Layout.fillHeight: true
                active: extensionPopup.opened && extensionPopup.popupUrl.toString() !== ""
                sourceComponent: WebEngineView {
                    profile: normalProfile
                    url: extensionPopup.popupUrl
                    backgroundColor: ink.card
                }
            }
        }
    }

    // Şifre Kasası Çekmecesi
    Drawer {
        id: vaultDrawer
        edge: Qt.RightEdge
        width: Math.min(440, window.width)
        height: window.height
        background: Rectangle { color: ink.card; border.color: ink.border }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: "🔑  Şifre kasası"
                    color: ink.text
                    font.pixelSize: 19
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                ControlButton { ink: ink; text: "×"; hint: "Kapat"; onClicked: vaultDrawer.close() }
            }

            // Aktif site için hızlı doldurma bölümü
            ColumnLayout {
                visible: window.activeSiteCredentials.length > 0
                Layout.fillWidth: true
                spacing: 8

                Label {
                    text: "Bu site için kayıtlı girişler"
                    color: ink.accent
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                Repeater {
                    model: window.activeSiteCredentials
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: 11
                        color: ink.panel
                        border.color: ink.border

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 8
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Label {
                                    text: modelData.username
                                    color: ink.text
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Label {
                                    text: modelData.autoLogin ? "Otomatik giriş açık" : "Yalnızca doldur"
                                    color: ink.muted
                                    font.pixelSize: 12
                                }
                            }
                            ControlButton {
                                ink: ink
                                chosen: true
                                text: "Doldur"
                                onClicked: {
                                    if (window.active)
                                        window.active.fillCredential(modelData.username, modelData.password, false, true)
                                    vaultDrawer.close()
                                }
                            }
                            ControlButton {
                                ink: ink
                                text: "Giriş yap"
                                onClicked: {
                                    if (window.active)
                                        window.active.fillCredential(modelData.username, modelData.password, true, true)
                                    vaultDrawer.close()
                                }
                            }
                        }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: ink.hairline }
            }

            // Arama kutusu
            TextField {
                id: vaultSearch
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                placeholderText: "Site veya kullanıcı adı ara…"
                placeholderTextColor: ink.muted
                color: ink.text
                font.pixelSize: 14
                leftPadding: 12
                background: Rectangle { radius: 10; color: ink.inputBg; border.color: ink.border }
            }

            Label {
                visible: window.allVaultMeta.length === 0
                text: "Henüz kayıtlı şifre yok. Bir siteye giriş yaptığında Gezer kaydetmeni önerecek."
                color: ink.muted
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                font.pixelSize: 13
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8
                clip: true
                model: {
                    const q = vaultSearch.text.trim().toLowerCase()
                    if (!q) return window.allVaultMeta
                    return window.allVaultMeta.filter(item =>
                        item.origin.toLowerCase().includes(q) || item.username.toLowerCase().includes(q))
                }
                delegate: Rectangle {
                    id: vaultRow
                    required property var modelData
                    width: ListView.view.width
                    height: 62
                    radius: 11
                    color: ink.panel
                    border.color: ink.hairline

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Label {
                                text: window.siteFor(vaultRow.modelData.origin)
                                color: ink.text
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Label {
                                text: vaultRow.modelData.username
                                color: ink.muted
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        ControlButton {
                            ink: ink
                            text: vaultRow.modelData.autoLogin ? "Oto: Açık" : "Oto: Kapalı"
                            chosen: vaultRow.modelData.autoLogin
                            hint: "Bu sitede otomatik girişi aç/kapat"
                            onClicked: {
                                browser.vault_set_auto_login(vaultRow.modelData.id, !vaultRow.modelData.autoLogin)
                                window.refreshVault()
                            }
                        }

                        ControlButton {
                            ink: ink
                            text: "🗑"
                            dangerHover: true
                            hint: "Kaydı sil"
                            onClicked: {
                                browser.vault_delete(vaultRow.modelData.id)
                                window.refreshVault()
                            }
                        }
                    }
                }
            }
        }
    }

    // Alıntı / Not ekleme diyaloğu
    Dialog {
        id: noteDialog
        title: window.noteDraftQuote ? "Alıntıya not ekle" : "Sayfaya not ekle"
        anchors.centerIn: parent
        modal: true
        width: Math.min(480, window.width - 40)
        standardButtons: Dialog.Ok | Dialog.Cancel
        background: Rectangle { color: ink.card; radius: 14; border.color: ink.border }
        contentItem: ColumnLayout {
            spacing: 10
            Label {
                Layout.fillWidth: true
                text: window.noteDraftTitle || window.siteFor(window.noteDraftUrl)
                color: ink.muted
                font.pixelSize: 12
                elide: Text.ElideRight
            }
            Rectangle {
                visible: window.noteDraftQuote !== ""
                Layout.fillWidth: true
                implicitHeight: Math.min(120, quotePreviewLabel.implicitHeight + 16)
                radius: 10
                color: ink.panel
                border.color: ink.hairline
                Label {
                    id: quotePreviewLabel
                    anchors.fill: parent
                    anchors.margins: 8
                    text: "“" + window.noteDraftQuote + "”"
                    color: ink.text
                    font.pixelSize: 13
                    font.italic: true
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                }
            }
            TextArea {
                id: noteInput
                Layout.fillWidth: true
                Layout.preferredHeight: 96
                placeholderText: "Notunu yaz…"
                placeholderTextColor: ink.muted
                color: ink.text
                font.pixelSize: 14
                wrapMode: TextArea.Wrap
                background: Rectangle { radius: 10; color: ink.inputBg; border.color: ink.border }
            }
        }
        onAccepted: {
            if (browser.note_add(window.noteDraftUrl, window.noteDraftTitle, window.noteDraftQuote, noteInput.text)) {
                window.refreshNotes("")
                window.showToast("Not kaydedildi")
            }
        }
    }

    // Yer İmleri Çekmecesi
    Drawer {
        id: bookmarksDrawer
        edge: Qt.RightEdge
        width: Math.min(420, window.width)
        height: window.height
        background: Rectangle { color: ink.card; border.color: ink.border }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                Label { text: "★  Yer imleri"; color: ink.text; font.pixelSize: 19; font.weight: Font.DemiBold; Layout.fillWidth: true }
                ControlButton { ink: ink; text: "×"; onClicked: bookmarksDrawer.close() }
            }
            Label { visible: window.bookmarksList.length === 0; text: "Henüz yer imi yok. Adres çubuğundaki ☆ simgesiyle ekleyebilirsin."; color: ink.muted; wrapMode: Text.WordWrap; Layout.fillWidth: true }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8
                clip: true
                model: window.bookmarksList
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 58
                    radius: 11
                    color: ink.panel
                    border.color: ink.hairline
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            MouseArea {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    window.addTab(modelData.url, true, false, false)
                                    bookmarksDrawer.close()
                                }
                                ColumnLayout {
                                    anchors.fill: parent
                                    spacing: 2
                                    Label { text: modelData.title; color: ink.text; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                                    Label { text: window.siteFor(modelData.url); color: ink.muted; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                                }
                            }
                        }
                        ControlButton {
                            ink: ink
                            text: "🗑"
                            dangerHover: true
                            hint: "Yer imini sil"
                            onClicked: {
                                browser.bookmark_remove(modelData.url)
                                window.refreshBookmarks()
                            }
                        }
                    }
                }
            }
        }
    }

    // Geçmiş Çekmecesi
    Drawer {
        id: historyDrawer
        edge: Qt.RightEdge
        width: Math.min(440, window.width)
        height: window.height
        background: Rectangle { color: ink.card; border.color: ink.border }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                Label { text: "🕒  Geçmiş"; color: ink.text; font.pixelSize: 19; font.weight: Font.DemiBold; Layout.fillWidth: true }
                ControlButton {
                    ink: ink
                    text: "Temizle"
                    dangerHover: true
                    visible: window.historyList.length > 0
                    onClicked: {
                        browser.history_clear()
                        window.refreshHistory("")
                        window.showToast("Geçmiş temizlendi")
                    }
                }
                ControlButton { ink: ink; text: "×"; onClicked: historyDrawer.close() }
            }
            TextField {
                id: historySearch
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                placeholderText: "Geçmişte ara…"
                placeholderTextColor: ink.muted
                color: ink.text
                font.pixelSize: 14
                leftPadding: 12
                background: Rectangle { radius: 10; color: ink.inputBg; border.color: ink.border }
                onTextChanged: window.refreshHistory(text)
            }
            Label { visible: window.historyList.length === 0; text: "Geçmiş kaydı yok."; color: ink.muted }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8
                clip: true
                model: window.historyList
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 60
                    radius: 11
                    color: ink.panel
                    border.color: ink.hairline
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            window.addTab(modelData.url, true, false, false)
                            historyDrawer.close()
                        }
                    }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            Label { text: modelData.title; color: ink.text; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                            Label { text: window.formatEpoch(modelData.visitedAt); color: ink.subtle; font.pixelSize: 11 }
                        }
                        Label { text: modelData.url; color: ink.muted; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                    }
                }
            }
        }
    }

    // Alıntılar & Sayfa Notları Çekmecesi (Kaynak sayfa + tarih + senkron uyumlu)
    Drawer {
        id: notesDrawer
        edge: Qt.RightEdge
        width: Math.min(460, window.width)
        height: window.height
        background: Rectangle { color: ink.card; border.color: ink.border }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                Label { text: "📝  Alıntılar & Notlar"; color: ink.text; font.pixelSize: 19; font.weight: Font.DemiBold; Layout.fillWidth: true }
                ControlButton { ink: ink; text: "×"; onClicked: notesDrawer.close() }
            }
            TextField {
                id: notesSearch
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                placeholderText: "Alıntı, not veya site ara…"
                placeholderTextColor: ink.muted
                color: ink.text
                font.pixelSize: 14
                leftPadding: 12
                background: Rectangle { radius: 10; color: ink.inputBg; border.color: ink.border }
                onTextChanged: window.refreshNotes(text)
            }
            Label {
                visible: window.notesList.length === 0
                text: "Henüz alıntı veya not yok. Bir web sayfasında metin seçip sağ tıklayarak alıntı kaydedebilirsin."
                color: ink.muted
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                font.pixelSize: 13
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10
                clip: true
                model: window.notesList
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    implicitHeight: noteCol.implicitHeight + 24
                    radius: 12
                    color: ink.panel
                    border.color: ink.border
                    ColumnLayout {
                        id: noteCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 6
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: modelData.pageTitle || window.siteFor(modelData.url)
                                color: ink.accent
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        window.addTab(modelData.url, true, false, false)
                                        notesDrawer.close()
                                    }
                                }
                            }
                            Label {
                                text: window.formatEpoch(modelData.createdAt)
                                color: ink.subtle
                                font.pixelSize: 11
                            }
                        }
                        Label {
                            visible: modelData.quote !== ""
                            Layout.fillWidth: true
                            text: "“" + modelData.quote + "”"
                            color: ink.text
                            font.pixelSize: 13
                            font.italic: true
                            wrapMode: Text.WordWrap
                        }
                        Label {
                            visible: modelData.note !== ""
                            Layout.fillWidth: true
                            text: modelData.note
                            color: ink.muted
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: window.siteFor(modelData.url)
                                color: ink.subtle
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                            ControlButton {
                                ink: ink
                                text: "📋"
                                hint: "Alıntıyı kaynak ve tarihle kopyala"
                                onClicked: {
                                    const parts = []
                                    if (modelData.quote) parts.push("“" + modelData.quote + "”")
                                    if (modelData.note) parts.push("Not: " + modelData.note)
                                    parts.push("Kaynak: " + (modelData.pageTitle || "") + " (" + modelData.url + ") — " + window.formatEpoch(modelData.createdAt))
                                    window.copyText(parts.join("\n"))
                                }
                            }
                            ControlButton {
                                ink: ink
                                text: "🗑"
                                dangerHover: true
                                hint: "Sil"
                                onClicked: {
                                    browser.note_delete(modelData.id)
                                    window.refreshNotes(notesSearch.text)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Anlık cam bildirim (Toast)
    Rectangle {
        visible: window.toastMessage !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        z: 30
        radius: 18
        color: ink.card
        border.color: ink.accent
        implicitWidth: toastLabel.implicitWidth + 32
        implicitHeight: 38
        Label {
            id: toastLabel
            anchors.centerIn: parent
            text: window.toastMessage
            color: ink.text
            font.pixelSize: 13
            font.weight: Font.Medium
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
