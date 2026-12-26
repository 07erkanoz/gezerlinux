import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Effects
import QtQuick.Layouts
import QtWebEngine
import LifeOS.Gezer

ApplicationWindow {
    id: window
    visible: true
    width: 1440
    height: 900
    minimumWidth: 860
    minimumHeight: 560
    // Wayland uzun başlıkları kabul etmez; bazı sayfaların başlığı yüzlerce karakter.
    title: active && !active.home ? ((active.caption.length > 160 ? active.caption.slice(0, 157) + "…" : active.caption) + " — Gezer") : "Gezer"
    flags: Qt.Window | Qt.FramelessWindowHint
    // Normal pencerede köşeler yuvarlak; büyütülmüş ya da tam ekranken düz (ve maske maliyeti yok).
    readonly property bool roundedFrame: visibility === Window.Windowed && !testing
    readonly property int frameRadius: 12
    // Pencere zemini her zaman saydam: büyüt/küçült geçişinde opak↔saydam değişimi köşelerde
    // bir kare siyah bırakıyordu. Düz zemini aşağıdaki Rectangle çizer (büyütülmüşken köşesiz).
    color: testing ? ink.canvas : "transparent"

    Browser { id: browser }

    Rectangle {
        z: -1000
        anchors.fill: parent
        radius: window.roundedFrame ? window.frameRadius : 0
        color: ink.canvas
    }
    Item {
        id: frameMask
        visible: false
        width: window.width
        height: window.height
        layer.enabled: true
        Rectangle { anchors.fill: parent; radius: window.frameRadius; color: "black"; antialiasing: true }
    }
    Component {
        id: frameMaskEffect
        MultiEffect {
            maskEnabled: true
            maskSource: frameMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
    }
    function applyFrameShape() {
        contentItem.layer.effect = roundedFrame ? frameMaskEffect : null
        contentItem.layer.enabled = roundedFrame
    }
    onRoundedFrameChanged: applyFrameShape()
    Theme { id: ink; dark: window.dark; focusLayout: window.focusLayout; tone: window.themeTone }
    readonly property alias appearancePalette: ink

    property string themeMode: "system"
    // Sade temalar (opak, düz renk): themeMode bunlardan biriyse cam görünümü yerine o kullanılır.
    readonly property var plainThemes: [
        { value: "white", label: "Beyaz", bg: "#ffffff", strip: "#f1f3f4", accent: "#1a73e8", dark: false },
        { value: "paper", label: "Kâğıt", bg: "#f6f1e7", strip: "#ece5d6", accent: "#8a5a2b", dark: false },
        { value: "mist", label: "Sis", bg: "#eceef1", strip: "#e1e4e8", accent: "#3b6ea8", dark: false },
        { value: "sage", label: "Adaçayı", bg: "#edf1ea", strip: "#e1e8dd", accent: "#3f7a4f", dark: false },
        { value: "night", label: "Gece", bg: "#2b2c30", strip: "#18191b", accent: "#8ab4f8", dark: true },
        { value: "black", label: "Siyah", bg: "#18181a", strip: "#000000", accent: "#8ab4f8", dark: true }
    ]
    readonly property var plainTheme: plainThemes.find(item => item.value === themeMode) || null
    readonly property string themeTone: plainTheme ? plainTheme.value : ""
    readonly property bool dark: plainTheme ? plainTheme.dark : themeMode === "dark" ||
                                 (themeMode === "system" && Qt.styleHints.colorScheme === Qt.Dark)
    property bool settingsOpen: false
    property bool tabPreviews: true
    property bool sleepTabs: true
    property string backgroundId: "mica"
    property url customWallpaper: ""
    readonly property var api: browser

    // Ana sayfa
    property url homeImage: ""
    readonly property url homeImageUrl: homeImage
    // Görsel yokken arka plan: "" otomatik (sade temalarda düz), "horizon" manzara, "plain" düz
    property string homeScene: ""
    readonly property bool homeHorizon: homeImage.toString() === "" && (homeScene === "horizon" || (homeScene === "" && !plainTheme))
    property real homeDim: 0.28
    property bool homeClock: true
    property var hiddenShortcuts: []

    // Genel
    property bool bookmarksBar: true
    property string searchEngine: "google"
    property bool fastDownloads: true
    property int downloadConnections: 8
    property int maxLiveTabs: 12
    property string settingsSection: ""

    // Site simgeleri, indirmeler, medya, Akış
    property int faviconVersion: 0
    property int lastFaviconGeneration: 0
    property var dlList: []
    property int dlActive: 0
    property var mediaList: []
    property bool ytdlpAvailable: false
    property var flowState: ({})
    property var flowItems: []
    property var remoteTabs: []
    property int flowUnread: 0
    property int lastFlowGeneration: -1
    property int lastLibraryGeneration: 0
    property var pendingExternal: null
    property var fastBypass: ({})

    // Odak düzeni: üst kenarda kısa bekleme sonrası açılan yüzen çubuk
    property bool edgeReveal: false
    property bool focusPeek: false

    readonly property var backgrounds: [
        { id: "mica", label: "Mica", colors: ["#ccd9ef", "#e7edf8", "#dfd5ec"], light: true },
        { id: "ocean", label: "Okyanus", colors: ["#041c33", "#12466a", "#286485"] },
        { id: "aurora", label: "Aurora", colors: ["#082821", "#1c5d4b", "#5f4482"] },
        { id: "lavender", label: "Lavanta", colors: ["#c9baff", "#f2deff", "#e7b6d7"], light: true },
        { id: "sand", label: "Kum", colors: ["#eee0ca", "#f6e9db", "#deb3a2"], light: true },
        { id: "graphite", label: "Grafit", colors: ["#171b25", "#343d52", "#292534"] }
    ]
    readonly property var selectedBackground: backgrounds.find(item => item.id === backgroundId) || backgrounds[0]
    readonly property bool tintedBackground: backgroundId !== "mica" && backgroundId !== "image"

    function selectBackground(id) {
        backgroundId = id
        queueSave()
    }

    function wallpaperTint(index) {
        const mica = ["#c6d7f7", "#e5edf8", "#e2d2ed"]
        const night = ["#202b47", "#171d30", "#372944"]
        if (!tintedBackground)
            return dark ? night[index] : mica[index]
        return Qt.tint(selectedBackground.colors[index], dark ? "#5c121522" : "#68ffffff")
    }

    function chooseWallpaper() { wallpaperDialog.open() }
    function chooseHomeImage() { homeImageDialog.open() }
    function setHomeImage(url) {
        homeImage = url || ""
        queueSave()
    }

    function setHomeScene(id) {
        homeImage = ""
        homeScene = id
        queueSave()
    }

    // Site simgesi: önbellekte varsa file:// adresi, yoksa indirme başlar ve simge gelince bağlar yenilenir.
    function faviconSource(address) {
        const _v = faviconVersion
        if (!address || !/^https?:/.test(address)) return ""
        const src = browser.favicon_for(address)
        // Bağlama içinde zamanlayıcının durumu okunup değiştirilirse bağlama döngüsü olur; sonraya bırakılır.
        if (!src) Qt.callLater(startFaviconPoll)
        return src
    }
    function startFaviconPoll() {
        if (!faviconPoll.running) faviconPoll.start()
    }

    function openSettings(section) {
        settingsSection = section || ""
        settingsOpen = false
        settingsOpen = true
    }

    function setSearchEngine(id) {
        searchEngine = id
        browser.set_search_engine(id)
        queueSave()
    }

    function setDownloadConnections(n) {
        downloadConnections = Math.max(1, Math.min(16, Math.round(n)))
        browser.dl_set_connections(downloadConnections)
        queueSave()
    }

    function toggleFocusLayout() {
        setBrowserLayout(focusLayout ? "classic" : "focus")
        showToast(focusLayout ? "Odak düzeni — üst kenara gel veya Ctrl+L" : "Klasik düzen")
    }

    // ── İndirme yöneticisi ──────────────────────────────────────────────
    function refreshDownloads() {
        try { dlList = JSON.parse(browser.dl_list()) } catch (e) { dlList = [] }
        let n = 0
        for (const d of dlList) if (d.state === "running" || d.state === "queued") n++
        dlActive = n
        if (n > 0 && !dlTimer.running) dlTimer.start()
    }
    function openDownloads() {
        refreshDownloads()
        downloadsDrawer.open()
    }
    function closeDownloads() { downloadsDrawer.close() }
    function openAddDownload() {
        addDownloadUrl.text = ""
        addDownloadName.text = ""
        addDownloadDialog.open()
        addDownloadUrl.forceActiveFocus()
    }

    function fastDownload(url, name, page) {
        if (!url) return false
        const ref = page && page.address ? page.address : ""
        const ua = normalProfile ? normalProfile.httpUserAgent : ""
        const id = browser.dl_add(url, name || "", ref, ua)
        if (!id) return false
        refreshDownloads()
        showToast("İndirme başladı")
        return true
    }

    function handleDownloadRequest(request, incognito) {
        const url = request.url.toString()
        // Büyük ve boyutu bilinen dosyalar çok parçalı indiriciye geçer. Oturum/POST gerektiren
        // ya da boyutu bilinmeyen dosyaları (ör. UYAP evrakı) tarayıcının kendisi indirir.
        if (!incognito && fastDownloads && /^https?:/.test(url) && !fastBypass[url] &&
                !request.isSavePageDownload && request.totalBytes >= 4 * 1024 * 1024) {
            const page = active
            const ua = normalProfile ? normalProfile.httpUserAgent : ""
            const id = browser.dl_add(url, request.downloadFileName, page && page.address ? page.address : "", ua)
            if (id) {
                request.cancel()
                refreshDownloads()
                showToast("Hızlandırılmış indirme: " + request.downloadFileName)
                return
            }
        }
        window.downloads = [request].concat(window.downloads.filter(d => d &&
            d.state !== WebEngineDownloadRequest.DownloadCompleted && d.state !== WebEngineDownloadRequest.DownloadCancelled))
        request.accept()
        if (!incognito) {
            request.stateChanged.connect(function() {
                if (request.state === WebEngineDownloadRequest.DownloadCompleted) {
                    browser.dl_record_browser(url, request.downloadDirectory + "/" + request.downloadFileName, request.totalBytes)
                    window.downloads = window.downloads.filter(d => d !== request)
                    refreshDownloads()
                    browser.desktop_notify("İndirme tamamlandı", request.downloadFileName, "normal")
                }
            })
        }
        showToast("İndiriliyor: " + request.downloadFileName)
        refreshDownloads()
    }

    // ── Sayfadaki video / ses ───────────────────────────────────────────
    readonly property bool streamingSite: {
        if (!active || !active.address) return false
        return /^https?:\/\/([^\/]*\.)?(youtube\.com|youtu\.be|vimeo\.com|dailymotion\.com|twitch\.tv|soundcloud\.com|x\.com|twitter\.com|instagram\.com|facebook\.com|tiktok\.com|reddit\.com|bilibili\.com|mixcloud\.com|bandcamp\.com|ted\.com|kick\.com)\//.test(active.address)
    }
    readonly property int mediaCount: mediaList.length + (ytdlpAvailable && streamingSite ? 1 : 0)

    function refreshMedia() {
        if (!active || active.home || active.incognito || !active.address) {
            if (mediaList.length) mediaList = []
            return
        }
        try {
            const next = JSON.parse(browser.media_for(active.address))
            if (JSON.stringify(next) !== JSON.stringify(mediaList)) mediaList = next
        } catch (e) { mediaList = [] }
    }

    function downloadMedia(format) {
        if (!active || !active.address) return
        const ua = normalProfile ? normalProfile.httpUserAgent : ""
        const id = browser.dl_add_media(active.address, format, active.caption, ua)
        if (id) {
            refreshDownloads()
            showToast(format === "audio" ? "Ses indiriliyor (yt-dlp)" : "Video indiriliyor (yt-dlp)")
        } else {
            showToast("yt-dlp bulunamadı. LifeOS Mağaza'dan kurabilirsin.")
        }
    }

    // ── Dış uygulama bağlantıları (mailto:, zoommtg:, vscode:// …) ─────
    function requestExternalOpen(page, url) {
        const scheme = url.slice(0, url.indexOf(":")).toLowerCase()
        const origin = page && page.address ? page.address : ""
        if (scheme === "gezer-esitle") {
            if (page && page.incognito) return
            openFlow(2)
            flowPanel.offerCode(url)
            return
        }
        if (origin && browser.permission_get(origin, "external:" + scheme) === "allow") {
            browser.open_external_url(url)
            return
        }
        if (origin && browser.permission_get(origin, "external:" + scheme) === "deny")
            return
        pendingExternal = { url: url, scheme: scheme, origin: origin }
    }

    function resolveExternal(decision) {
        if (!pendingExternal) return
        const p = pendingExternal
        pendingExternal = null
        if (decision === "open" || decision === "always") {
            if (decision === "always" && p.origin)
                browser.permission_set(p.origin, "external:" + p.scheme, "allow")
            if (!browser.open_external_url(p.url))
                showToast("Bu bağlantıyı açacak uygulama bulunamadı")
        }
    }

    // Başka uygulamadan veya komut satırından gelen istek.
    function handleIncoming(json, raiseWindow) {
        let req
        try { req = JSON.parse(json) } catch (e) { return }
        if (raiseWindow) {
            if (visibility === Window.Minimized) showNormal()
            raise()
            requestActivate()
        }
        for (const url of req.urls || []) {
            if (url.startsWith("pair:")) {
                openFlow(2)
                flowPanel.offerCode(url.slice(5))
                continue
            }
            if (url.startsWith("external:")) {
                browser.open_external_url(url.slice(9))
                continue
            }
            const page = addTab(url, true, false, req.incognito === true)
            page.lastActiveMs = Date.now()
        }
        if (req.incognito && !(req.urls || []).length)
            addTab("", true, false, true)
    }

    // ── Gezer Akış ──────────────────────────────────────────────────────
    function refreshFlow() {
        try { flowState = JSON.parse(browser.flow_state()) } catch (e) { flowState = ({}) }
        try { flowItems = JSON.parse(browser.flow_items()) } catch (e) { flowItems = [] }
        try { remoteTabs = JSON.parse(browser.flow_remote_tabs()).filter(r => r.tabs && r.tabs.length) } catch (e) { remoteTabs = [] }
    }
    function openFlow(view) {
        refreshFlow()
        flowUnread = 0
        if (view !== undefined) flowPanel.view = view
        flowDrawer.open()
    }
    function closeFlow() { flowDrawer.close() }
    function sendToFlow(kind, title, url, text) {
        if (browser.flow_send("*", kind, title || "", url || "", text || "")) {
            refreshFlow()
            const n = flowState.devices ? flowState.devices.length : 0
            showToast(n ? "Akış'a gönderildi" : "Akış'a kaydedildi — cihaz eşleştirmek için Akış › Cihazlar")
        }
    }
    // Öteki cihazda devam et: sekme seçilen cihaza "tab" olarak gider, orada açmak için kart çıkar.
    readonly property var otherDevices: (flowState && flowState.linked && flowState.devices || []).filter(d => !d.me)
    function sendTabToDevice(page, deviceId) {
        if (!page || !page.address || page.incognito) return
        const device = otherDevices.find(d => d.id === deviceId)
        if (browser.flow_send(deviceId, "tab", page.caption, page.address, "")) {
            refreshFlow()
            showToast((device ? device.name : "Cihaz") + " cihazına gönderildi")
        }
    }
    function sendLinkToDevice(url, title, deviceId) {
        if (!url) return
        const device = otherDevices.find(d => d.id === deviceId)
        if (browser.flow_send(deviceId, "tab", title || "", url, "")) {
            refreshFlow()
            showToast((device ? device.name : "Cihaz") + " cihazına gönderildi")
        }
    }
    // Başka cihazdan gelen sekme
    property var incomingTab: null
    function announceIncoming() {
        const fresh = (flowItems || []).filter(i => i.fromId && i.url && (i.kind === "tab" || i.kind === "link"))
        if (!fresh.length) return
        const newest = fresh.reduce((a, b) => (b.at > a.at ? b : a))
        if (incomingTab && incomingTab.id === newest.id) return
        incomingTab = newest
        incomingHide.restart()
    }
    Timer { id: incomingHide; interval: 12000; onTriggered: if (incomingCard.hovered) restart(); else window.incomingTab = null }

    function sendPageToFlow(page, target) {
        if (!page || !page.address) return
        if (browser.flow_send(target || "*", "link", page.caption, page.address, "")) {
            refreshFlow()
            showToast("Sayfa Akış'a gönderildi")
        }
    }

    // Not / alıntı paylaşımı
    function noteAsText(note) {
        const parts = []
        if (note.quote) parts.push("“" + note.quote + "”")
        if (note.note) parts.push(note.note)
        parts.push("— " + (note.pageTitle || siteFor(note.url)) + "\n" + note.url)
        return parts.join("\n\n")
    }
    function shareNote(note, how) {
        const text = noteAsText(note)
        if (how === "flow") {
            sendToFlow(note.quote ? "quote" : "note", note.pageTitle, note.url, note.quote ? note.quote + (note.note ? "\n\n" + note.note : "") : note.note)
        } else if (how === "copy") {
            copyText(text)
        } else if (how === "markdown") {
            const md = (note.quote ? "> " + note.quote.replace(/\n/g, "\n> ") + "\n\n" : "") + (note.note ? note.note + "\n\n" : "")
                       + "[" + (note.pageTitle || siteFor(note.url)) + "](" + note.url + ")\n"
            const path = browser.share_save_markdown(note.pageTitle || "alinti", md)
            if (path) showToast("Kaydedildi: " + path.split("/").pop())
        } else if (how === "mail") {
            browser.open_external_url("mailto:?subject=" + encodeURIComponent(note.pageTitle || "Gezer alıntısı") + "&body=" + encodeURIComponent(text))
        }
    }

    // Kısayollar
    function removeShortcut(address) {
        if (customShortcuts.some(item => item.address === address))
            removeCustomShortcut(address)
        else if (!hiddenShortcuts.includes(address)) {
            hiddenShortcuts = hiddenShortcuts.concat(address)
            queueSave()
        }
    }

    // Çok sekmede tıkanmamak için: bellekteki arka plan sekmesi sayısını sınırlar.
    function enforceLiveTabLimit() {
        if (!sleepTabs || testing) return
        const now = Date.now()
        const logins = Array.from(uyapFlows.values())
        const candidates = tabs.filter(t => t.live && t !== primary && t !== secondary && t !== popoutPage && !t.recentlyAudible &&
            !t.authTab && !logins.some(flow => flow.source === t && flow.expires > now))
        const liveCount = tabs.filter(t => t.live).length
        let excess = liveCount - maxLiveTabs
        if (excess <= 0) return
        candidates.sort((a, b) => a.lastActiveMs - b.lastActiveMs)
        for (const entry of candidates) {
            if (excess <= 0) break
            if (entry.discard()) excess--
        }
    }
    property bool panelOpen: true
    property string browserLayout: "classic"
    property bool realGlassBlur: false
    property real glassBlurAmount: 0.85
    property real glassTintOpacity: 0.78
    readonly property bool glassBlurAvailable: GraphicsInfo.api !== GraphicsInfo.Software
    property string startupTabs: "home"
    property string restoreTabs: "lazy"
    property string exitTabs: "remember"
    property string closeDecision: ""
    property var preloadQueue: []
    property bool focusPanelOpen: false
    property var fullScreenPage: null
    readonly property bool focusLayout: browserLayout === "focus"
    readonly property bool sidebarOpen: !fullScreenPage && (focusLayout ? focusPanelOpen : panelOpen)
    readonly property bool chromeOpen: !fullScreenPage && (!focusLayout || settingsOpen ||
        edgeReveal || chromeHover.hovered || addressBar.editing || (!!active && active.home) ||
        siteControlsPopup.visible || mediaPopup.visible || draggingSplitPage !== null)

    function setBrowserLayout(layout) {
        browserLayout = layout
        if (focusLayout)
            chromeLinger.restart()
        savePreferenceNow()
    }

    function focusAddress() {
        if (fullScreenPage) return
        if (focusLayout) revealChrome()
        addressBar.focusAddress()
    }

    function toggleBrowserFullScreen() {
        if (fullScreenPage) {
            fullScreenPage.exitPageFullScreen()
        } else {
            const enter = visibility !== Window.FullScreen
            browser.set_window_full_screen(window, enter)
            if (enter && focusLayout) chromeLinger.restart()
        }
    }

    // Video tam ekranı: pencere zaten F11 ile tam ekransa çıkışta öyle kalır.
    property bool contentWasFullScreen: false
    function setPageFullScreen(page, enabled) {
        if (enabled && !fullScreenPage) {
            contentWasFullScreen = visibility === Window.FullScreen
            fullScreenPage = page
            browser.set_window_full_screen(window, true)
        } else if (!enabled && fullScreenPage === page) {
            fullScreenPage = null
            if (!contentWasFullScreen) browser.set_window_full_screen(window, false)
        }
    }

    // ── Ayrı video penceresi ────────────────────────────────────────────
    // QtWebEngine'de Chromium'un "Picture-in-Picture" penceresi yok. Oynatıcı sayfa içinde tam ekrana
    // alınır, sekmenin görünümü de küçük pencereye taşınır.
    property var popoutPage: null
    property var expectedPopout: null
    property real expectedRatio: 16 / 9
    Timer {
        id: popoutWait
        interval: 1800
        onTriggered: {
            window.expectedPopout = null
            window.showToast("Video bulunamadı. Videonun üstüne gelip “Ayrı pencerede oynat” düğmesine basmayı dene.")
        }
    }
    Timer { id: popoutPin; interval: 250; onTriggered: browser.pin_popout_window() }

    function togglePopout(page) {
        if (popoutPage) { returnPopout(true); return }
        if (!page || page.home || page.authTab || fullScreenPage) return
        popoutWait.restart()
        page.requestPopout()
    }
    function expectPopout(page, json) {
        if (popoutPage || fullScreenPage || page.authTab) return
        try { expectedRatio = Number(JSON.parse(json).ratio) || 16 / 9 } catch (e) { return }
        expectedPopout = page
        popoutWait.restart()
    }
    // true: istek ayrı pencere için kullanıldı, ana pencere tam ekran olmasın.
    function handlePopoutFullScreen(page, enabled) {
        if (enabled && expectedPopout === page && !popoutPage) {
            popoutWait.stop()
            expectedPopout = null
            popoutPage = page
            videoPopout.present(expectedRatio)
            arrange()
            popoutPin.restart()
            return true
        }
        if (popoutPage !== page) return false
        if (!enabled) returnPopout(false)
        return true
    }
    function returnPopout(reveal) {
        const page = popoutPage
        if (!page) return
        popoutPage = null
        page.exitPageFullScreen()
        arrange()
        videoPopout.hide()
        if (reveal) {
            selectPage(page)
            raise()
            requestActivate()
        }
    }
    component PopoutNotice: Column {
        anchors.centerIn: parent
        spacing: 12
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "video"; size: 34; color: ink.muted }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Video ayrı pencerede oynuyor"
            color: ink.text
            font.pixelSize: 15
        }
        ControlButton {
            anchors.horizontalCenter: parent.horizontalCenter
            ink: window.appearancePalette
            chosen: true
            text: "Sekmeye geri al"
            onClicked: window.returnPopout(true)
        }
    }
    VideoPopout {
        id: videoPopout
        ink: ink
        caption: window.popoutPage ? window.popoutPage.caption : ""
        onReturnRequested: window.returnPopout(true)
        onStopRequested: {
            if (window.popoutPage) window.popoutPage.pauseMedia()
            window.returnPopout(false)
        }
    }
    property bool initialized: false
    property bool testing: browser.smoke_test()
    property var tabs: []
    property var closedTabs: []
    property var spaces: ["Genel", "Hukuk"]
    property string activeSpace: "Genel"
    property var workspaces: []
    property var customShortcuts: []
    property var pendingPermission: null
    property string pendingPermLabel: ""
    property int siteControlVersion: 0
    property var uyapFlows: new Map()
    property bool webSurfaceExposed: true

    readonly property var visibleTabs: tabs.filter(t => t && (t.spaceName === activeSpace || t.pinned))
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

    property var incognitoProfile: null
    property var incognitoProfileOwner: null
    property var normalProfile: null

    readonly property var activeSiteCredentials: {
        const _v = vaultVersion
        if (!active || !active.address || active.incognito || active.authTab) return []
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
    readonly property url micaImage: backgroundId === "image" ? customWallpaper :
                                    backgroundId === "mica" ? wallpaperUrl : ""
    readonly property alias parkingItem: parking
    readonly property bool resizableFrame: visibility === Window.Windowed
    readonly property int resizeWidth: 5
    readonly property int resizeCorner: 12
    readonly property var defaultShortcuts: [
        { name: "AvukatOS", icon: "scales", address: "https://avukatos.com.tr/" },
        { name: "UYAP", icon: "courthouse", address: "https://avukat.uyap.gov.tr/" },
        { name: "UETS", icon: "mail", address: "https://ptt.etebligat.gov.tr/" },
        { name: "LifeOS", icon: "workspace", address: "https://lifeos.com.tr/" }
    ]
    readonly property var shortcuts: defaultShortcuts.filter(item => !hiddenShortcuts.includes(item.address)).concat(customShortcuts)

    readonly property int activeDownloadCount: {
        let count = dlActive
        for (const d of downloads) {
            if (d && d.state === WebEngineDownloadRequest.DownloadInProgress)
                count++
        }
        return count
    }
    readonly property real aggregateDownloadProgress: {
        let received = 0
        let total = 0
        for (const j of dlList) {
            if (j.state === "running" && j.total > 0) {
                received += j.received
                total += j.total
            }
        }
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

    function readerScriptCode() {
        return browser.reader_script()
    }

    function saveActivePageAsPdf() {
        if (!active || active.home) return
        const path = browser.pdf_path_for(active.caption)
        active.exportPdf(path)
    }

    function selectSpace(name) {
        if (!name || activeSpace === name) return
        activeSpace = name
        const spaceTabs = tabs.filter(t => t && t.spaceName === name)
        if (spaceTabs.length > 0) {
            primary = spaceTabs[0]
            secondary = null
            active = primary
            arrange()
        } else {
            addTab("", true, false, false)
        }
        queueSave()
    }

    function addSpace(name) {
        const clean = name.trim()
        if (!clean || spaces.includes(clean)) return
        spaces = spaces.concat(clean)
        selectSpace(clean)
    }

    readonly property var sitePermissionTypes: [
        { key: "notifications", label: "Bildirimler", type: WebEnginePermission.PermissionType.Notifications },
        { key: "camera", label: "Kamera", media: true, type: WebEnginePermission.PermissionType.MediaVideoCapture },
        { key: "microphone", label: "Mikrofon", media: true, type: WebEnginePermission.PermissionType.MediaAudioCapture },
        { key: "geolocation", label: "Konum", type: WebEnginePermission.PermissionType.Geolocation },
        { key: "clipboard", label: "Pano", type: WebEnginePermission.PermissionType.ClipboardReadWrite }
    ]

    function applySitePermission(permission, index) {
        if (!permission || !permission.isValid) return
        if (index === 1) permission.grant()
        else if (index === 2) permission.deny()
        else permission.reset()
    }

    property var privateMediaPermissions: new Map()
    readonly property var permissionChoices: ["ask", "allow", "deny"]

    function mediaPermissionIndex(profile, origin, item) {
        if (!profile || !origin) return 0
        const value = profile.offTheRecord ? privateMediaPermissions.get(origin + "|" + item.key) :
                                             browser.media_permission(origin, item.key)
        return Math.max(0, permissionChoices.indexOf(value))
    }

    function setMediaPermission(profile, origin, item, index) {
        if (profile.offTheRecord) {
            const key = origin + "|" + item.key
            if (index === 0) privateMediaPermissions.delete(key)
            else privateMediaPermissions.set(key, permissionChoices[index])
        } else if (!browser.set_media_permission(origin, item.key, permissionChoices[index])) {
            showToast("Site izin tercihi kaydedilemedi")
            return false
        }
        return true
    }

    function mediaRequestIndex(profile, origin, type) {
        if (type !== WebEnginePermission.PermissionType.MediaAudioVideoCapture) {
            const item = sitePermissionTypes.find(entry => entry.media && entry.type === type)
            return item ? mediaPermissionIndex(profile, origin, item) : 0
        }
        const choices = sitePermissionTypes.filter(entry => entry.media)
            .map(entry => mediaPermissionIndex(profile, origin, entry))
        return choices.includes(2) ? 2 : choices.every(index => index === 1) ? 1 : 0
    }

    function selectSitePermission(profile, origin, item, index) {
        if (item.media) {
            if (!setMediaPermission(profile, origin, item, index)) {
                siteControlVersion++
                return
            }
        } else {
            applySitePermission(profile.queryPermission(origin, item.type), index)
        }
        if (pendingPermission && pendingPermission.isValid && pendingPermissionSource &&
                pendingPermissionSource.webProfile === profile &&
                browser.permission_origin(pendingPermission.origin.toString()) === origin) {
            const requested = pendingPermission.permissionType
            if (requested === item.type) {
                resolvePendingPermission(index === 1 ? "allow" : index === 2 ? "deny" : "dismiss", false)
            } else if (item.media && requested === WebEnginePermission.PermissionType.MediaAudioVideoCapture) {
                const combined = mediaRequestIndex(profile, origin, requested)
                if (combined) resolvePendingPermission(combined === 1 ? "allow" : "deny", false)
            }
        }
        siteControlVersion++
    }

    property var pendingPermissionSource: null
    function handlePermissionRequest(perm, page) {
        if (!perm || !perm.isValid) return
        const origin = browser.permission_origin(perm.origin.toString())
        const mediaIndex = mediaRequestIndex(page.webProfile, origin, perm.permissionType)
        if (mediaIndex) {
            applySitePermission(perm, mediaIndex)
            return
        }
        // A request from a background tab may never inherit the current tab's consent.
        if (page !== active || pendingPermission) {
            perm.reset()
            return
        }
        const type = perm.permissionType
        const item = sitePermissionTypes.find(entry => entry.type === type)
        switch (type) {
            case WebEnginePermission.PermissionType.MediaAudioVideoCapture: pendingPermLabel = "Kamera ve mikrofon"; break
            case WebEnginePermission.PermissionType.DesktopVideoCapture: pendingPermLabel = "Ekran paylaşımı"; break
            case WebEnginePermission.PermissionType.DesktopAudioVideoCapture: pendingPermLabel = "Ekran ve ses paylaşımı"; break
            case WebEnginePermission.PermissionType.MouseLock: pendingPermLabel = "Fare imlecini kilitleme"; break
            case WebEnginePermission.PermissionType.LocalFontsAccess: pendingPermLabel = "Yerel yazı tiplerine erişim"; break
            default: pendingPermLabel = item ? item.label : "Site izni"; break
        }
        pendingPermissionSource = page
        pendingPermission = perm
    }

    function resolvePendingPermission(decision, remember) {
        const permission = pendingPermission
        const source = pendingPermissionSource
        const index = decision === "allow" ? 1 : decision === "deny" ? 2 : 0
        pendingPermission = null
        pendingPermissionSource = null
        if (remember !== false && index && permission && permission.isValid && source) {
            const origin = browser.permission_origin(permission.origin.toString())
            for (const item of sitePermissionTypes.filter(entry => entry.media)) {
                if (permission.permissionType === item.type ||
                    permission.permissionType === WebEnginePermission.PermissionType.MediaAudioVideoCapture)
                    setMediaPermission(source.webProfile, origin, item, index)
            }
        }
        applySitePermission(permission, index)
        siteControlVersion++
    }

    Connections {
        target: window.pendingPermissionSource
        function onAddressChanged() { window.resolvePendingPermission("dismiss") }
    }

    function openUyapLogin(flow) {
        const login = addTab("", false, false, false, flow.source.spaceName)
        login.authTab = true
        flow.loginPages.push(login)
        login.navigate(flow.loginUrl)
        showUyapLogin(flow, login)
    }

    function showUyapLogin(flow, page) {
        primary = flow.source
        secondary = page
        selectPage(page)
    }

    function pruneUyapFlows() {
        const now = Date.now()
        for (const [id, flow] of uyapFlows) {
            if (flow.expires <= now || !flow.source || flow.source.avukatosDocument !== flow.documentId)
                uyapFlows.delete(id)
        }
        if (uyapFlows.size === 0)
            flowExpiryTimer.stop()
    }

    function handleUyapMessage(sourcePage, msg) {
        if (typeof msg.documentId !== "string" || typeof msg.id !== "string") return
        const reply = result => sourcePage.sendUyapReply(msg.documentId, msg.id, result)
        pruneUyapFlows()

        if (msg.action === "ping") {
            reply(JSON.parse(browser.avukatos_ping()))
            return
        }

        if (msg.action === "start") {
            const expires = msg.flow ? Date.parse(msg.flow.bitis) : 0
            const input = JSON.parse(browser.avukatos_flow(
                JSON.stringify(msg.flow || null), Number.isFinite(expires) ? expires : 0, Date.now()))
            if (!input.ok) {
                reply(input)
                return
            }

            const previous = uyapFlows.get(input.flow_id)
            if (previous && previous.source === sourcePage && previous.documentId === msg.documentId) {
                reply({ ok: true, yakalama: "tam" })
                return
            }
            if (previous || Array.from(uyapFlows.values()).some(flow => flow.source === sourcePage)) {
                reply({ ok: false, kod: "mesgul", error: "Devam eden bir giriş var." })
                return
            }

            if (uyapFlows.size >= 10) {
                reply({ ok: false, kod: "cok_akis", error: "Çok fazla açık giriş var." })
                return
            }

            const flow = Object.assign(input, {
                source: sourcePage, documentId: msg.documentId, loginPages: [], callback: null, error: null
            })
            uyapFlows.set(input.flow_id, flow)
            flowExpiryTimer.start()
            openUyapLogin(flow)
            if (flow.profil === "web") console.info("UYAP web: Gezer giriş sekmesini açtı")
            reply({ ok: true, yakalama: "tam" })
            return
        }

        const flow = uyapFlows.get(msg.flowId)
        if (!flow || flow.source !== sourcePage || flow.documentId !== msg.documentId) {
            reply({ ok: false, kod: "akis_yok", error: "Giriş akışı bulunamadı veya süresi doldu." })
            return
        }

        const openLoginPages = flow.loginPages.filter(login => login && tabs.includes(login))
        if (msg.action === "poll") {
            const durum = flow.callback ? "alindi" : flow.error ? "hata" :
                          openLoginPages.length ? "bekliyor" : "sekme_kapali"
            if (flow.profil === "web" && flow.callback && !flow.delivered) {
                flow.delivered = true
                console.info("UYAP web: AvukatOS dönüşü sordu ve Gezer yanıtladı")
            }
            reply({ ok: true, url: flow.callback, durum: durum, error: flow.error })
        } else if (msg.action === "focus") {
            if (flow.callback || flow.error) {
                reply({ ok: true })
            } else if (openLoginPages.length) {
                showUyapLogin(flow, openLoginPages[openLoginPages.length - 1])
                reply({ ok: true })
            } else {
                openUyapLogin(flow)
                reply({ ok: true, yenidenAcildi: true })
            }
        } else if (msg.action === "finish" || msg.action === "cancel") {
            uyapFlows.delete(msg.flowId)
            if (msg.action === "finish" && flow.callback) {
                if (flow.profil === "web") console.info("UYAP web: AvukatOS tamamlandığını bildirdi")
                for (const loginPage of openLoginPages)
                    closeTab(loginPage)
            }
            reply({ ok: true })
        } else {
            reply({ ok: false, kod: "islem", error: "Geçersiz işlem." })
        }
    }

    function uyapFlowFor(page) {
        for (const flow of uyapFlows.values()) {
            if (flow.loginPages.includes(page) && flow.expires > Date.now() &&
                flow.source && flow.source.avukatosDocument === flow.documentId)
                return flow
        }
        return null
    }

    function adoptPopup(source, request, background) {
        const flow = source.authTab ? uyapFlowFor(source) : null
        if (flow && interceptUyapNavigation(source, request.requestedUrl.toString()))
            return

        const popup = addTab("", false, false, source.incognito, source.spaceName)
        if (source.authTab)
            popup.authTab = true
        if (flow)
            flow.loginPages.push(popup)
        if (!background) {
            if (flow)
                showUyapLogin(flow, popup)
            else
                selectPage(popup)
        }
        popup.adopt(request)
        if (background && !source.authTab)
            announceBackgroundTab(popup)
    }

    // Odak düzeninde sekme çubuğu görünmez: orta tıkla arka planda açılan sekme üstte kompakt bir kartla
    // duyurulur; yüklenişi görünür, tıklayınca o sekmeye geçilir.
    property var bgTab: null
    property int bgTabCount: 0
    function announceBackgroundTab(page) {
        if (!focusLayout || fullScreenPage) return
        bgTabCount = bgTab && bgTabCard.shown ? bgTabCount + 1 : 1
        bgTab = page
        bgTabHide.restart()
    }
    Timer {
        id: bgTabHide
        interval: 4500
        onTriggered: {
            if (bgTabCard.hovered || (window.bgTab && window.bgTab.loading)) restart()
            else window.bgTab = null
        }
    }

    function interceptUyapNavigation(page, url) {
        const flow = uyapFlowFor(page)
        if (!flow) return false
        const result = JSON.parse(browser.avukatos_callback(url, flow.profil, flow.state))
        if (!result) return false

        if (!flow.callback && !flow.error) {
            flow.callback = result.url || null
            flow.error = result.error || null
            if (flow.profil === "web")
                console.info(flow.callback ? "UYAP web: Gezer dönüşü yakaladı" : "UYAP web: dönüş doğrulanamadı")
            Qt.callLater(function() {
                if (flow.source && flow.source.avukatosDocument === flow.documentId) {
                    selectPage(flow.source)
                    if (flow.callback)
                        showToast("e-Devlet dönüşü alındı, AvukatOS bağlantıyı tamamlıyor")
                }
            })
        }
        return true
    }

    function handleAvukatosMessage(sourcePage, msg) {
        if (!msg || !msg.t) return
        switch (msg.t) {
            case "yanBolmedeAc": {
                const raw = (msg.adres || "").toString()
                if (!raw) return
                const full = raw.startsWith("http") ? raw : ("https://avukatos.com.tr" + (raw.startsWith("/") ? "" : "/") + raw)
                if (secondary && secondary !== sourcePage) {
                    secondary.navigate(full)
                    active = secondary
                    arrange()
                } else {
                    const newTab = addTab(full, false, false, false)
                    primary = sourcePage
                    secondary = newTab
                    active = newTab
                    arrange()
                }
                queueSave()
                break
            }
            case "hatirlat": {
                const id = (msg.id || ("h-" + Date.now())).toString()
                const zaman = Number(msg.zaman || 0)
                const baslik = (msg.baslik || "AvukatOS Hatırlatma").toString()
                const ayrinti = (msg.ayrinti || msg.dosyaNo || "").toString()
                if (browser.avukatos_schedule_reminder(id, zaman, baslik, ayrinti))
                    showToast("Hatırlatma kuruldu: " + baslik)
                break
            }
            case "hatirlatmaSil":
                browser.avukatos_cancel_reminder((msg.id || "").toString())
                break
            case "oturumSuresi": {
                const bitis = Number(msg.bitis || 0)
                const uyari = bitis - 15 * 60 * 1000
                const kanal = (msg.kanal || "masa").toString()
                browser.avukatos_schedule_reminder(
                    "uyap-oturum-" + kanal,
                    uyari,
                    "UYAP oturumu yakında düşecek",
                    "Yaklaşık 15 dakika kaldı. AvukatOS üzerinden yenileyebilirsin."
                )
                break
            }
            case "imzaKodu":
                browser.desktop_notify(
                    "Mobil İmza Kodu: " + (msg.kod || ""),
                    (msg.belge || "İmza onayı bekleniyor").toString(),
                    "critical"
                )
                break
            case "imzaBitti":
                showToast("İmza işlemi tamamlandı")
                break
            case "takvimeEkle": {
                const startMs = Number(msg.baslangic || Date.now())
                const endMs = Number(msg.bitis || (startMs + 3600000))
                if (browser.avukatos_export_ics(
                        (msg.baslik || "AvukatOS Etkinliği").toString(),
                        startMs, endMs,
                        (msg.yer || "").toString(),
                        (msg.aciklama || "").toString())) {
                    showToast("Takvim etkinliği açıldı")
                }
                break
            }
        }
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
        if (!active || !active.address || active.authTab) return
        const added = browser.bookmark_toggle(active.caption, active.address, "")
        refreshBookmarks()
        showToast(added ? "Yer imlerine eklendi" : "Yer imlerinden kaldırıldı")
    }

    // Diğer tarayıcılardan yer imi aktarma
    property var importSources: []
    function openImport() {
        try { importSources = JSON.parse(browser.browser_import_sources()) } catch (e) { importSources = [] }
        importDialog.open()
    }
    function importFrom(source) {
        const added = browser.browser_import(source.id)
        refreshBookmarks()
        if (added < 0) showToast(source.browser + " yer imleri okunamadı")
        else if (added === 0) showToast(source.browser + ": yeni yer imi yok, hepsi zaten Gezer'de")
        else showToast(source.browser + " tarayıcısından " + added + " yer imi alındı")
    }

    function openBookmarks() {
        refreshBookmarks()
        bookmarksDrawer.open()
    }
    function openBookmarksAt(folder) {
        if (bookmarksDrawer.opened) bookmarksPanel.folder = folder || ""
        else bookmarksPanel.startFolder = folder || ""
        openBookmarks()
    }

    function refreshHistory(query) {
        try { historyList = JSON.parse(browser.history_list(query || "")) }
        catch (e) { historyList = [] }
    }

    function recordVisit(url, title) {
        if (!url || testing) return
        browser.history_record(url, title || url)
        historyTimer.start()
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
        if (browser.note_add(url, title, quote, "", "")) {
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
        page.lastActiveMs = Date.now()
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
        if (!page || !page.address || page.incognito || page.authTab || testing) return
        try {
            const creds = JSON.parse(browser.vault_for_origin(page.address))
            if (creds.length > 0) {
                const chosen = creds.find(c => c.autoLogin) || creds[0]
                page.fillCredential(chosen.origin, chosen.username, chosen.password, chosen.autoLogin && creds.length === 1, false)
            }
        } catch (e) {}
    }

    function handleCapturedCredential(payload) {
        if (!payload || !payload.origin || !payload.username || !payload.password || testing)
            return
        const action = browser.vault_prompt_action(payload.origin, payload.username, payload.password)
        if (action === "save" || action === "update") {
            const existing = action === "update" ?
                JSON.parse(browser.vault_for_origin(payload.origin)).find(item => item.username === payload.username) : null
            pendingSave = {
                action: action,
                origin: payload.origin,
                username: payload.username,
                password: payload.password,
                autoLogin: !!existing && existing.autoLogin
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
        if (!name || !url || customShortcuts.length >= 20 ||
                shortcuts.some(item => item.address === url))
            return
        customShortcuts = customShortcuts.concat({ name: name, address: url })
        queueSave()
    }

    function go(page, value) {
        settingsOpen = false
        const url = browser.destination(value)
        if (page && url !== "")
            page.navigate(url)
    }

    function createPage(address, pinned, incognito, spaceOverride) {
        if (incognito && !incognitoProfile) {
            incognitoProfileOwner = privateProfileFactory.createObject(window)
            incognitoProfile = incognitoProfileOwner.instance()
            initProfile(incognitoProfile, false)
        }
        const page = tabComponent.createObject(parking, {
            ink: ink,
            webProfile: incognito ? incognitoProfile : normalProfile,
            hostWindow: window,
            pinned: pinned === true,
            incognito: incognito === true,
            spaceName: spaceOverride || activeSpace
        })
        if (address)
            page.navigate(address)
        return page
    }

    function addTab(address, show, pinned, incognito, spaceOverride) {
        const page = createPage(address, pinned, incognito, spaceOverride)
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
        if (show)
            selectPage(page)
        queueSave()
        return page
    }

    function selectPage(page) {
        if (!page)
            return
        if (pendingPermissionSource && pendingPermissionSource !== page) resolvePendingPermission("dismiss")
        settingsOpen = false
        if (fullScreenPage && page !== fullScreenPage) {
            const previous = fullScreenPage
            previous.exitPageFullScreen()
            setPageFullScreen(previous, false)
        }
        if (page !== primary && page !== secondary) {
            if (secondary && active === secondary)
                secondary = page
            else
                primary = page
        }
        active = page
        page.lastActiveMs = Date.now()
        arrange()
        queueSave()
        Qt.callLater(enforceLiveTabLimit)
    }

    function arrange() {
        for (const entry of tabs) {
            const target = entry === popoutPage ? videoPopout.host : entry === primary ? leftPane : entry === secondary ? rightPane : parking
            if (target !== parking)
                entry.wake()
            if (entry.parent !== target)
                entry.parent = target
            if (target !== parking)
                entry.hasBeenShown = true
        }
    }

    function closeTab(page) {
        if (!page || page.pinned)
            return
        if (fullScreenPage === page)
            setPageFullScreen(page, false)
        if (popoutPage === page)
            returnPopout(false)
        const position = tabs.indexOf(page)
        if (position < 0)
            return
        if (page.address && !page.authTab && !page.incognito) {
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
        const endPrivateSession = page.incognito && !tabs.some(entry => entry.incognito)
        page.destroy()
        if (endPrivateSession) {
            const previousProfile = incognitoProfileOwner
            incognitoProfile = null
            privateMediaPermissions.clear()
            incognitoProfileOwner = null
            Qt.callLater(function() { previousProfile.destroy() })
        }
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
        if (!page || page.authTab) return
        addTab(page.address, true, false, page.incognito, page.spaceName)
    }

    function togglePin(page) {
        if (!page || page.authTab) return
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

    // ── Sayfa çevirisi: aynı sekmede Google'ın çeviri vekili (site.translate.goog) ──
    function isTranslated(address) { return /^https:\/\/[^/]+\.translate\.goog\//.test(address || "") }
    function translatedUrl(address, lang) {
        const u = new URL(address)
        const host = u.hostname.replace(/-/g, "--").replace(/\./g, "-")
        const q = u.search ? u.search.slice(1) + "&" : ""
        return "https://" + host + ".translate.goog" + u.pathname + "?" + q +
               "_x_tr_sl=auto&_x_tr_tl=" + (lang || "tr") + "&_x_tr_hl=tr&_x_tr_pto=wapp" + u.hash
    }
    function originalUrl(address) {
        const u = new URL(address)
        const host = u.hostname.replace(/\.translate\.goog$/, "").replace(/--/g, "\u0000").replace(/-/g, ".").replace(/\u0000/g, "-")
        const params = u.search.slice(1).split("&").filter(p => p && !p.startsWith("_x_tr_"))
        return "https://" + host + u.pathname + (params.length ? "?" + params.join("&") : "") + u.hash
    }
    function translatePage(page) {
        page = page || active
        if (!page || page.home || !/^https?:/.test(page.address)) return
        if (isTranslated(page.address)) { go(page, originalUrl(page.address)); return }
        if (page.address.startsWith("http://")) {
            addTab("https://translate.google.com/translate?sl=auto&tl=tr&u=" + encodeURIComponent(page.address), true, false, page.incognito)
            return
        }
        go(page, translatedUrl(page.address, "tr"))
        showToast("Sayfa Türkçeye çevriliyor — geri almak için yine Ctrl+Shift+Y")
    }

    function closeTabsToRight(page) {
        const list = visibleTabs
        const at = list.indexOf(page)
        if (at < 0) return
        for (const entry of list.slice(at + 1).filter(e => !e.pinned))
            closeTab(entry)
    }
    function bookmarkPage(page) {
        if (!page || !page.address || page.home) return
        if (!browser.bookmark_is_saved(page.address))
            browser.bookmark_toggle(page.caption || siteFor(page.address), page.address, "")
        refreshBookmarks()
        showToast("Yer imlerine eklendi")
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
        if (fullScreenPage) return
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
        page.lastActiveMs = Date.now()
        arrange()
        queueSave()
    }

    function toggleSidebar() {
        if (focusLayout)
            focusPanelOpen = !focusPanelOpen
        else
            panelOpen = !panelOpen
        savePreferenceNow()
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
        if (!name || !primary || !secondary || primary.authTab || secondary.authTab || primary.incognito || secondary.incognito ||
            !primary.address || !secondary.address)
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
    // Düzen/panel gibi tercihler beklemeden yazılır: uygulama hemen kapansa da hatırlanır.
    function savePreferenceNow() {
        if (initialized && !testing) { storeTimer.stop(); saveNow() }
    }

    // Ana sayfanın gizlilik ayarları
    property var homeSections: ({ "continue": true, "tabs": true, "bookmarks": true, "layouts": true })
    property var hiddenContinue: []
    property bool shareTabs: true
    function setHomeSection(name, shown) {
        const copy = Object.assign({}, homeSections)
        copy[name] = shown
        homeSections = copy
        queueSave()
    }
    // ── Yer imi klasörleri ───────────────────────────────────────────────
    // Klasörler yer imlerinin "folder" yolundan çıkar; boş açılan klasörler bookmarkFolders'ta durur.
    property var bookmarkFolders: []
    function cleanFolder(path) {
        return (path || "").split("/").map(p => p.trim()).filter(p => p.length > 0).join("/")
    }
    readonly property var bookmarkFolderList: {
        const set = {}
        const add = f => {
            const parts = cleanFolder(f).split("/").filter(p => p)
            for (let i = 1; i <= parts.length; i++) set[parts.slice(0, i).join("/")] = true
        }
        for (const b of bookmarksList) add(b.folder || "")
        for (const f of bookmarkFolders) add(f)
        return Object.keys(set).sort((a, b) => a.localeCompare(b, "tr"))
    }
    function createBookmarkFolder(path) {
        path = cleanFolder(path)
        if (!path || bookmarkFolderList.includes(path)) return path
        bookmarkFolders = bookmarkFolders.concat(path)
        queueSave()
        return path
    }
    function forgetEmptyFolders() {
        // İçine yer imi giren klasör artık yer imlerinden çıkar; ayrıca tutmaya gerek yok.
        const used = {}
        for (const b of bookmarksList) used[b.folder || ""] = true
        const keep = bookmarkFolders.filter(f => !Object.keys(used).some(u => u === f || u.startsWith(f + "/")))
        if (keep.length !== bookmarkFolders.length) { bookmarkFolders = keep; queueSave() }
    }
    function renameBookmarkFolder(from, to) {
        from = cleanFolder(from); to = cleanFolder(to)
        if (!from || !to || from === to) return
        if (to.startsWith(from + "/")) { showToast("Klasör kendi içine taşınamaz"); return }
        browser.bookmark_folder_rename(from, to)
        bookmarkFolders = bookmarkFolders.map(f => f === from || f.startsWith(from + "/") ? to + f.slice(from.length) : f)
        queueSave()
        refreshBookmarks()
    }
    function deleteBookmarkFolder(path) {
        path = cleanFolder(path)
        if (!path) return
        const n = browser.bookmark_folder_delete(path)
        bookmarkFolders = bookmarkFolders.filter(f => f !== path && !f.startsWith(path + "/"))
        queueSave()
        refreshBookmarks()
        showToast(n > 0 ? "Klasör ve içindeki " + n + " yer imi silindi" : "Klasör silindi")
    }
    function updateBookmark(url, title, folder) {
        browser.bookmark_update(url, title, cleanFolder(folder))
        refreshBookmarks()
        forgetEmptyFolders()
    }
    function reorderBookmarks(folder, urls) {
        browser.bookmarks_reorder(cleanFolder(folder), JSON.stringify(urls))
        refreshBookmarks()
    }
    function removeBookmark(url) {
        browser.bookmark_remove(url)
        refreshBookmarks()
    }
    function editBookmark(b) { bookmarkEditor.openFor("edit", b, b.folder || "") }
    function newBookmarkFolder(parent) { bookmarkEditor.openFor("folder", null, parent || "") }
    function editBookmarkFolder(path) { bookmarkEditor.openFor("rename", null, path) }
    function confirmDeleteBookmarkFolder(path) { folderDeleteDialog.path = path; folderDeleteDialog.open() }

    function hideContinue(url) {
        if (hiddenContinue.includes(url)) return
        hiddenContinue = hiddenContinue.concat(url)
        queueSave()
    }

    function saveNow(discardTabs) {
        if (!testing) {
            const persistent = discardTabs === true ? [] : tabs.filter(p => !p.incognito && !p.authTab)
            let pinCount = 0
            for (const p of persistent) if (p.pinned) pinCount++
            const pIdx = persistent.indexOf(primary)
            const sIdx = persistent.indexOf(secondary)
            browser.save(JSON.stringify({
                dark: dark,
                themeMode: themeMode,
                browserLayout: browserLayout,
                realGlassBlur: realGlassBlur,
                glassBlurAmount: glassBlurAmount,
                glassTintOpacity: glassTintOpacity,
                startupTabs: startupTabs,
                restoreTabs: restoreTabs,
                exitTabs: exitTabs,
                background: backgroundId,
                wallpaper: customWallpaper.toString(),
                tabPreviews: tabPreviews,
                sleepTabs: sleepTabs,
                panelOpen: panelOpen,
                focusPanelOpen: focusPanelOpen,
                pinnedCount: pinCount,
                activeSpace: activeSpace,
                spaces: spaces,
                tabSpaces: persistent.map(page => page.spaceName),
                urls: persistent.map(page => page.address),
                current: Math.max(0, persistent.indexOf(active)),
                workspaces: workspaces,
                shortcuts: customShortcuts,
                split: (pIdx >= 0 && sIdx >= 0 && pIdx !== sIdx) ? [pIdx, sIdx] : null,
                homeImage: homeImage.toString(),
                homeScene: homeScene,
                homeDim: homeDim,
                homeClock: homeClock,
                bookmarksBar: bookmarksBar,
                fastDownloads: fastDownloads,
                downloadConnections: downloadConnections,
                maxLiveTabs: maxLiveTabs,
                searchEngine: searchEngine,
                hiddenShortcuts: hiddenShortcuts,
                homeSections: homeSections,
                hiddenContinue: hiddenContinue,
                bookmarkFolders: bookmarkFolders,
                shareTabs: shareTabs
            }))
            // Akış: diğer cihazlar "kaldığın yerden devam et" için açık sekmeleri görür.
            browser.flow_set_local_tabs(JSON.stringify(!shareTabs ? [] : persistent.filter(p => p.address)
                .sort((a, b) => b.lastActiveMs - a.lastActiveMs)
                .map(p => ({ url: p.address, title: p.caption }))))
        }
    }

    function restoreSession() {
        const state = testing ? {} : JSON.parse(browser.restore())
        themeMode = ["system", "dark", "light"].includes(state.themeMode) ||
                    plainThemes.some(item => item.value === state.themeMode) ? state.themeMode :
                    state.dark === true ? "dark" : state.dark === false ? "light" : "system"
        browserLayout = state.browserLayout === "focus" ? "focus" : "classic"
        realGlassBlur = state.realGlassBlur === true
        glassBlurAmount = state.glassBlurAmount ?? 0.85
        glassTintOpacity = state.glassTintOpacity ?? 0.78
        startupTabs = state.startupTabs === "resume" ? "resume" : "home"
        restoreTabs = state.restoreTabs === "eager" ? "eager" : "lazy"
        exitTabs = ["discard", "ask"].includes(state.exitTabs) ? state.exitTabs : "remember"
        customWallpaper = state.wallpaper || ""
        const knownBackground = backgrounds.some(item => item.id === state.background)
        backgroundId = knownBackground || (state.background === "image" && !!state.wallpaper)
                       ? state.background : "mica"
        tabPreviews = state.tabPreviews !== false
        sleepTabs = state.sleepTabs !== false
        panelOpen = state.panelOpen !== false
        focusPanelOpen = state.focusPanelOpen === true
        workspaces = state.workspaces || []
        customShortcuts = state.shortcuts || []
        homeImage = state.homeImage || ""
        homeScene = ["horizon", "plain"].includes(state.homeScene) ? state.homeScene : ""
        homeDim = typeof state.homeDim === "number" ? state.homeDim : 0.28
        homeClock = state.homeClock !== false
        bookmarksBar = state.bookmarksBar !== false
        fastDownloads = state.fastDownloads !== false
        downloadConnections = state.downloadConnections || 8
        maxLiveTabs = state.maxLiveTabs || 12
        hiddenShortcuts = state.hiddenShortcuts || []
        homeSections = Object.assign({ "continue": true, "tabs": true, "bookmarks": true, "layouts": true }, state.homeSections || {})
        hiddenContinue = state.hiddenContinue || []
        bookmarkFolders = state.bookmarkFolders || []
        shareTabs = state.shareTabs !== false
        searchEngine = state.searchEngine || "google"
        browser.set_search_engine(searchEngine)
        browser.dl_set_connections(downloadConnections)
        spaces = (state.spaces && state.spaces.length) ? state.spaces : ["Genel", "Hukuk"]
        activeSpace = state.activeSpace && spaces.includes(state.activeSpace) ? state.activeSpace : spaces[0]
        const addresses = state.urls || []
        const tabSpaces = state.tabSpaces || []
        const pinnedCount = state.pinnedCount || 0
        const bySavedIndex = addresses.map((address, index) => (address || index < pinnedCount)
            ? createPage(address, index < pinnedCount, false, tabSpaces[index]) : null)
        const restored = bySavedIndex.filter(page => page !== null)
        tabs = restored
        const initialPage = browser.initial_page()
        let incoming = {}
        try { incoming = JSON.parse(initialPage) } catch (e) {}
        if (incoming.incognito || (incoming.urls && incoming.urls.length)) {
            handleIncoming(initialPage, false)
        } else if (startupTabs === "resume" && restored.length) {
            const previous = bySavedIndex[state.current] || restored.find(page => page.spaceName === activeSpace) || restored[0]
            const left = state.split ? bySavedIndex[state.split[0]] : null
            const right = state.split ? bySavedIndex[state.split[1]] : null
            activeSpace = previous.spaceName
            if (left && right && left !== right && (previous === left || previous === right) &&
                    left.spaceName === right.spaceName) {
                primary = left
                secondary = right
            }
            selectPage(previous)
        }
        if (!active) selectPage(addTab("", false, false))
        if (restoreTabs === "eager") {
            preloadQueue = restored.filter(page => page !== primary && page !== secondary && !page.home)
            if (preloadQueue.length) restorePreload.start()
        }
        initialized = true
        if (!testing) {
            refreshBookmarks()
            refreshDownloads()
            refreshFlow()
            ytdlpAvailable = browser.ytdlp_available()
            saveNow()
        }
    }

    Timer {
        id: restorePreload
        interval: 350
        repeat: true
        onTriggered: {
            if (!window.preloadQueue.length ||
                (window.sleepTabs && window.tabs.filter(page => page.hasBeenShown && !page.home).length >= window.maxLiveTabs)) {
                stop()
                window.preloadQueue = []
                return
            }
            const page = window.preloadQueue[0]
            window.preloadQueue = window.preloadQueue.slice(1)
            if (page && window.tabs.includes(page)) page.hasBeenShown = true
        }
    }

    onClosing: function(event) {
        if (!testing && exitTabs === "ask" && !closeDecision &&
                tabs.some(page => !page.home && !page.incognito && !page.authTab)) {
            event.accepted = false
            closeTabsDialog.open()
            return
        }
        returnPopout(false)
        storeTimer.stop()
        if (!testing) browser.history_flush()
        saveNow((closeDecision || exitTabs) === "discard")
    }

    Dialog {
        id: closeTabsDialog
        anchors.centerIn: parent
        modal: true
        title: "Açık sekmeler"
        width: 430
        contentItem: Label {
            text: "Açık sekmeler bir sonraki oturum için saklansın mı?"
            color: ink.text
            wrapMode: Text.WordWrap
        }
        background: Rectangle { color: ink.card; border.color: ink.border; radius: 16 }
        footer: DialogButtonBox {
            background: Item {}
            Button { text: "Vazgeç"; DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            Button {
                text: "Sekmeleri kapat"
                onClicked: { window.closeDecision = "discard"; closeTabsDialog.close(); window.close() }
            }
            Button {
                text: "Sekmeleri sakla"
                highlighted: true
                onClicked: { window.closeDecision = "remember"; closeTabsDialog.close(); window.close() }
            }
        }
    }
    Component.onCompleted: Qt.callLater(function() {
        applyFrameShape()
        refreshAda()
        browser.watch_web_surface(window)
        normalProfile = normalProfileProto.instance()
        if (!testing) browser.avukatos_notifications_init()
        initProfile(normalProfile, true)
        restoreSession()
    })

    // Kimlik dürüst tutulur: motor hangi Chromium ise o bildirilir, yalnız "QtWebEngine/x" atılır.
    // Daha yeni bir Chrome sürümü göstermek işe yaramaz: Sec-CH-UA başlığı (kapatılamaz) gerçek
    // sürümü söyler ve Google gibi siteler bu uyumsuzluğu "güvenli olmayan tarayıcı" sayar.
    property string engineChromium: ""
    function applyBrowserIdentity(prof) {
        const stock = prof.httpUserAgent
        const m = /Chrome\/([\d.]+)/.exec(stock)
        if (!engineChromium && m)
            engineChromium = (prof.clientHints && prof.clientHints.fullVersion) || m[1]
        prof.httpUserAgent = stock.replace(/\s*QtWebEngine\/[\d.]+/, "")
    }

    // Reklam engeli betikleri: gidilen her alan adı (çerçeveler dahil) için, istek başlarken profile
    // eklenir. Görünüme (WebEngineView.userScripts) eklemek yetmez: başka siteye geçince Chromium
    // yeni bir işlem açar ve betik oraya ulaşmaz. "@match" betiği yalnız kendi alan adında çalıştırır.
    // Son 40 alan adı tutulur; en eskisi çıkarılır.
    property var adblockProfiles: []
    function prepareAdblock(prof, target) {
        if (!prof) return
        let store = adblockProfiles.find(item => item.profile === prof)
        if (!store) {
            store = { profile: prof, hosts: [] }
            adblockProfiles = adblockProfiles.filter(item => item.profile).concat(store)
        }
        const host = /^https?:\/\/(?:[^@\/]*@)?([^:\/?#]+)/i.exec(target)?.[1].toLowerCase()
        if (!host || host.startsWith("[")) return
        const json = browser.adblock_page_scripts(target)
        const index = store.hosts.findIndex(item => item.host === host)
        const known = index >= 0 ? store.hosts.splice(index, 1)[0] : null
        if (known && known.json === json) {
            store.hosts.push(known)
            return
        }
        // Site izinli yapıldı ya da listeler yenilendi: eski betikler gider.
        if (known) known.scripts.forEach(script => prof.userScripts.remove(script))
        if (!json) return
        const source = JSON.parse(json)
        const entry = { host, json, scripts: [] }
        const add = (name, world, code) => {
            if (!code) return
            const script = WebEngine.script()
            script.name = name
            script.injectionPoint = WebEngineScript.DocumentCreation
            script.worldId = world
            script.runsOnSubFrames = true
            script.sourceCode = "// ==UserScript==\n// @name " + name + "\n// @match *://" + host +
                                "/*\n// @run-at document-start\n// ==/UserScript==\n" + code
            prof.userScripts.insert(script)
            entry.scripts.push(script)
        }
        add("gezer-adblock", WebEngineScript.MainWorld, source.main)
        add("gezer-cosmetic", WebEngineScript.ApplicationWorld, source.style)
        store.hosts.push(entry)
        if (store.hosts.length > 40)
            store.hosts.shift().scripts.forEach(script => prof.userScripts.remove(script))
    }

    function initProfile(prof, siteIntegration) {
        if (!prof) return
        browser.attach_adblock(prof)
        applyBrowserIdentity(prof)

        const scrollScript = WebEngine.script()
        scrollScript.name = "gezer-smart-scroll"
        scrollScript.injectionPoint = WebEngineScript.DocumentReady
        scrollScript.worldId = WebEngineScript.ApplicationWorld
        scrollScript.runsOnSubFrames = true
        scrollScript.sourceCode = browser.smart_scroll_script()
        prof.userScripts.insert(scrollScript)

        const popoutScript = WebEngine.script()
        popoutScript.name = "gezer-popout"
        popoutScript.injectionPoint = WebEngineScript.DocumentReady
        popoutScript.worldId = WebEngineScript.ApplicationWorld
        popoutScript.runsOnSubFrames = true
        popoutScript.sourceCode = browser.popout_script()
        prof.userScripts.insert(popoutScript)

        if (siteIntegration) {
            prof.isPushServiceEnabled = !testing
            if (!testing) {
                const legacy = JSON.parse(browser.legacy_permissions())
                for (const [origin, decisions] of Object.entries(legacy)) {
                    for (const item of sitePermissionTypes) {
                        if (item.media || (decisions[item.key] !== "allow" && decisions[item.key] !== "deny")) continue
                        applySitePermission(prof.queryPermission(origin, item.type),
                                            decisions[item.key] === "allow" ? 1 : 2)
                    }
                }
            }
            const fillScript = WebEngine.script()
            fillScript.name = "gezer-autofill"
            fillScript.injectionPoint = WebEngineScript.DocumentReady
            fillScript.worldId = WebEngineScript.ApplicationWorld
            fillScript.runsOnSubFrames = false
            fillScript.sourceCode = browser.autofill_script()
            prof.userScripts.insert(fillScript)

            const avukatosScript = WebEngine.script()
            avukatosScript.name = "gezer-avukatos-bridge"
            avukatosScript.injectionPoint = WebEngineScript.DocumentCreation
            avukatosScript.worldId = WebEngineScript.MainWorld
            avukatosScript.runsOnSubFrames = false
            avukatosScript.sourceCode = browser.avukatos_bridge_script()
            prof.userScripts.insert(avukatosScript)
        }
    }

    Timer {
        id: flowExpiryTimer
        interval: 15000
        repeat: true
        onTriggered: window.pruneUyapFlows()
    }

    Timer {
        id: historyTimer
        interval: 1800
        onTriggered: if (!browser.history_flush()) historyTimer.start()
    }

    Timer { id: storeTimer; interval: 750; onTriggered: window.saveNow() }

    // Klavye kısayolları
    Shortcut { sequence: "Ctrl+T"; onActivated: window.addTab("", true, false, false) }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: window.addTab("", true, false, true) }
    Shortcut { sequence: "Ctrl+W"; onActivated: window.closeTab(window.active) }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: window.reopenClosedTab() }
    Shortcut { sequence: "Ctrl+Shift+Y"; onActivated: window.translatePage(window.active) }
    Shortcut { sequence: "Ctrl+U"; onActivated: if (window.active && /^https?:/.test(window.active.address)) window.addTab("view-source:" + window.active.address, true, false, window.active.incognito) }
    Shortcut { sequence: "Ctrl+,"; enabled: !window.fullScreenPage; onActivated: { window.settingsSection = ""; window.settingsOpen = !window.settingsOpen } }
    Shortcut { sequence: "Ctrl+Shift+O"; onActivated: window.openBookmarks() }
    Shortcut { sequence: "Ctrl+Shift+F"; onActivated: window.toggleFocusLayout() }
    Shortcut { sequence: "Ctrl+Shift+J"; onActivated: window.openAddDownload() }
    Shortcut { sequence: "Ctrl+Shift+S"; onActivated: window.openFlow() }
    Shortcut { sequence: "Ctrl+L"; onActivated: window.focusAddress() }
    Shortcut { sequence: "F11"; onActivated: window.toggleBrowserFullScreen() }
    Shortcut { sequence: "Ctrl+Shift+E"; onActivated: window.togglePopout(window.active) }
    Shortcut { sequence: "Ctrl+F"; onActivated: window.openFindBar() }
    Shortcut { sequence: "Ctrl+P"; onActivated: window.saveActivePageAsPdf() }
    Shortcut { sequence: "Ctrl+Shift+A"; onActivated: { tabSearchInput.clear(); tabSearchPopup.open(); tabSearchInput.forceActiveFocus() } }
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
        if (window.fullScreenPage) window.fullScreenPage.exitPageFullScreen()
        else if (window.pendingExternal) window.resolveExternal("cancel")
        else if (window.settingsOpen) window.settingsOpen = false
        else if (window.focusLayout && window.edgeReveal) { window.edgeReveal = false; chromeLinger.stop() }
        else if (addressBar.editing) addressBar.cancelEdit()
        else if (window.findBarOpen) window.closeFindBar()
        else if (window.active && window.active.loading) window.active.stop()
    } }
    Shortcut { sequence: "Alt+Left"; onActivated: if (window.active) window.active.goBack() }
    Shortcut { sequence: "Alt+Right"; onActivated: if (window.active) window.active.goForward() }
    Shortcut { sequence: "Ctrl+B"; onActivated: window.toggleSidebar() }
    Shortcut { sequence: "Ctrl+J"; onActivated: window.openDownloads() }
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
        storageName: window.testing ? "" : "gezer"
    }

    Component {
        id: privateProfileFactory
        WebEngineProfilePrototype {}
    }

    property string avukatosNotificationStatus: "Bağlı değil"
    function acceptAvukatosNotifications(action, key, endpoint) {
        const accepted = browser.avukatos_notification_change(action, key, endpoint)
        avukatosNotificationStatus = browser.avukatos_notification_status()
        if (!accepted) showToast("AvukatOS bildirim ayarı uygulanamadı")
        else if (action === "bildirimIptal") showToast("AvukatOS bildirimleri kapatıldı")
        else showToast("AvukatOS bildirim bağlantısı kontrol ediliyor")
    }
    Timer {
        interval: 2000
        repeat: true
        running: !window.testing && window.settingsOpen
        onRunningChanged: if (running) window.avukatosNotificationStatus = browser.avukatos_notification_status()
        onTriggered: window.avukatosNotificationStatus = browser.avukatos_notification_status()
    }

    function presentWebNotification(notification) {
        if (!notification) return
        if (browser.desktop_notify(notification.title || "Gezer", notification.message || "", "normal"))
            notification.show()
        else
            notification.close()
    }

    Connections {
        target: window.incognitoProfile
        function onDownloadRequested(request) { window.handleDownloadRequest(request, true) }
        function onPresentNotification(notification) { window.presentWebNotification(notification) }
    }

    Connections {
        target: window.normalProfile
        function onDownloadRequested(request) {
            window.handleDownloadRequest(request, false)
        }
        function onPresentNotification(notification) { window.presentWebNotification(notification) }
    }

    // Tek örnek (Single Instance) IPC dinleyici
    Timer {
        running: !window.testing
        interval: 250
        repeat: true
        onTriggered: {
            const incoming = browser.poll_incoming_url()
            if (incoming)
                window.handleIncoming(incoming, true)
        }
    }

    onSleepTabsChanged: {
        if (!sleepTabs) {
            for (const entry of tabs) entry.wake()
        }
    }

    Timer {
        running: !window.testing && window.sleepTabs
        interval: 20000
        repeat: true
        onTriggered: {
            const now = Date.now()
            const logins = Array.from(window.uyapFlows.values())
            for (const entry of window.tabs) {
                const idleMs = now - entry.lastActiveMs
                if (entry.parent === parking && !entry.pinned && !entry.authTab && idleMs >= 60000 &&
                    !logins.some(flow => flow.source === entry && flow.expires > now))
                    entry.sleep(idleMs)
            }
            window.enforceLiveTabLimit()
        }
    }

    // Site simgeleri indikçe ana sayfa / yer imleri yenilenir.
    Timer {
        id: faviconPoll
        interval: 700
        repeat: true
        onTriggered: {
            const gen = browser.favicon_generation()
            if (gen !== window.lastFaviconGeneration) {
                window.lastFaviconGeneration = gen
                window.faviconVersion++
            }
            if (!browser.favicon_busy()) stop()
        }
    }

    // İndirme listesi yalnızca indirme sürerken veya panel açıkken yenilenir.
    Timer {
        id: dlTimer
        interval: 600
        repeat: true
        running: !window.testing && (downloadsDrawer.opened || window.dlActive > 0)
        onTriggered: window.refreshDownloads()
    }

    // Etkin sayfada yakalanan video / ses (yalnızca web sayfası açıkken).
    Timer {
        interval: 1500
        repeat: true
        running: !window.testing && !!window.active && !window.active.home && !window.active.incognito
        onTriggered: window.refreshMedia()
    }
    onActiveChanged: {
        if (pendingPermissionSource && pendingPermissionSource !== active) resolvePendingPermission("dismiss")
        if (siteControlsPopup.opened && siteControlsPopup.sourcePage !== active) siteControlsPopup.close()
        Qt.callLater(refreshMedia)
        peek()
    }

    // Akış: yeni paylaşım veya sekme bilgisi geldiyse arayüzü yenile.
    Timer {
        interval: 2000
        repeat: true
        running: !window.testing
        onTriggered: {
            const gen = browser.flow_generation()
            if (gen === window.lastFlowGeneration) return
            window.lastFlowGeneration = gen
            window.refreshFlow()
            // Eşitleme yer imlerini / notları değiştirdiyse listeleri tazele.
            const libGen = browser.flow_library_generation()
            if (libGen !== window.lastLibraryGeneration) {
                window.lastLibraryGeneration = libGen
                window.refreshBookmarks()
                if (notesDrawer.opened) window.refreshNotes("")
            }
            const unread = browser.flow_take_unread()
            if (unread > 0) {
                window.announceIncoming()
                if (flowDrawer.opened) return
                window.flowUnread += unread
            }
        }
    }

    Connections {
        target: window.incognitoProfile
        function onDownloadRequested(request) {
            window.handleDownloadRequest(request, true)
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

    FileDialog {
        id: wallpaperDialog
        title: "Gezer arka planı seç"
        nameFilters: ["Görseller (*.png *.jpg *.jpeg *.webp *.avif *.bmp)"]
        onAccepted: {
            window.customWallpaper = selectedFile
            window.selectBackground("image")
        }
    }

    FileDialog {
        id: homeImageDialog
        title: "Ana sayfa arka planı seç"
        nameFilters: ["Görseller (*.png *.jpg *.jpeg *.webp *.avif *.bmp *.gif)"]
        onAccepted: window.setHomeImage(selectedFile)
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

    Item {
        id: wallpaperBackdrop
        anchors.fill: parent
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: window.themeTone ? ink.canvas : window.wallpaperTint(0) }
                GradientStop { position: 0.48; color: window.themeTone ? ink.canvas : window.wallpaperTint(1) }
                GradientStop { position: 1.0; color: window.themeTone ? ink.canvas : window.wallpaperTint(2) }
            }
        }

        // The wallpaper is decoded at a low resolution so its colours remain
        // visible through the chrome without a window-sized blur render target.
        Image {
            anchors.fill: parent
            source: window.themeTone ? "" : window.micaImage
            visible: status === Image.Ready && !window.themeTone
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize: Qt.size(36, 24)
            smooth: true
            opacity: window.backgroundId === "image" ? (window.dark ? 0.58 : 0.68) : (window.dark ? 0.27 : 0.38)
        }
    }

    // ── Odak düzeni: çubuğun ne zaman görüneceği ─────────────────────────
    // LifeOS Ada üst ortada durur ve gizliyken bile en üstteki 340×3 px şeridi kendine alır;
    // imleç oraya gidince Gezer o noktayı hiç görmez. Bu yüzden "imleç pencereden yukarı
    // doğru çıktı" da açılma işaretidir. Ada çalışıyorsa çubuk onun altında durur.
    // Çubuk her zaman en üstte açılır (kullanıcı tercihi); Ada üstüne gelirse onun altında kalır.
    // Çubuk normalde en üstte açılır. İmleç Ada'ya çıkınca (Ada o an büyümüş, çubuğun ortasını
    // kapatır) çubuk Ada'nın altına iner ki adres alanı tıklanabilsin; çubuk kapanınca yukarı döner.
    property var adaInfo: ({ running: false, position: "orta", gap: 0 })
    readonly property bool adaCenter: adaInfo.running === true && adaInfo.position !== "sol" && adaInfo.position !== "sag"
    property bool adaBelow: false
    function refreshAda() {
        try { adaInfo = JSON.parse(browser.ada_layout()) } catch (e) {}
    }
    readonly property int focusTop: adaBelow && adaCenter ? Math.max(6, adaInfo.gap) : 6
    // Büyütülmüş/tam ekranda üst kenar ekranın kenarıdır (imleç orada durur): ince şerit,
    // kısa bekleme. Yarım ekranda imleç pencerenin üstünden geçip gider: daha kalın, beklemesiz.
    readonly property bool edgeIsScreen: visibility === Window.Maximized || visibility === Window.FullScreen
    readonly property int revealBand: edgeIsScreen ? 6 : 14
    property real pointerY: -1

    function revealChrome() {
        if (!focusLayout || fullScreenPage) return
        edgeReveal = true
        chromeLinger.stop()
    }
    function concealChrome() {
        if (!edgeReveal || addressBar.editing || chromeHover.hovered || siteControlsPopup.visible || mediaPopup.visible) return
        edgeReveal = false
        adaBelow = false
    }

    // İmleç sayfaya inip orada kalırsa çubuk çekilir; pencere dışındayken (Ada'da) açık kalır.
    Timer { id: chromeLinger; interval: 900; onTriggered: if (!pointerWatch.hovered && !chromeHover.hovered && window.pointerY >= 28) window.concealChrome() }
    // Üst kenara kazara sürtünce açılmasın: çok kısa bir bekleme.
    Timer { id: revealDelay; interval: 90; onTriggered: if (window.pointerY <= window.revealBand) window.revealChrome() }
    // Sekme veya sayfa değişince sol altta site rozeti kısa süre görünür.
    Timer { id: peekTimer; interval: 1600; onTriggered: window.focusPeek = false }
    function peek() {
        if (!focusLayout || fullScreenPage || chromeOpen) return
        focusPeek = true
        peekTimer.restart()
    }
    Connections {
        target: window.active
        ignoreUnknownSignals: true
        function onAddressChanged() { window.peek() }
    }

    // Odak düzeninin imleç izleyicisi: tıklamaları almaz, yalnız konumu okur. Sayfanın üstünü kaplamaz;
    // yalnız üst şerit, çubuk açıkken de çubuk ve altındaki küçük pay kadardır. Bütün pencereyi kaplayınca
    // web sayfasının imlecini (linklerdeki el) sürekli ok imlecine çeviriyordu.
    Item {
        z: 40
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: window.edgeReveal ? browserChrome.y + browserChrome.height + 36 : window.revealBand
        HoverHandler {
            id: pointerWatch
            enabled: window.focusLayout && !window.fullScreenPage
            onPointChanged: {
                const y = point.position.y
                window.pointerY = y
                if (y <= window.revealBand) {
                    if (!window.edgeReveal) {
                        if (!window.edgeIsScreen) window.revealChrome()
                        else if (!revealDelay.running) revealDelay.start()
                    }
                } else {
                    revealDelay.stop()
                }
                chromeLinger.stop()
            }
            onHoveredChanged: {
                if (hovered) return
                revealDelay.stop()
                // Pencereden üstten çıktı: büyütülmüş pencerede imleç ekranın dışına çıkamaz, demek ki
                // Ada'nın şeridine girdi. Bekleme süresini (revealDelay) Ada kesmiş olabilir; çubuk açılır
                // ve Ada'nın altına iner. Şeridin altından sayfaya inen imleç (y > 2) bunu tetiklemez.
                if (window.pointerY >= 0 && window.pointerY <= 2) {
                    window.refreshAda()
                    if (window.adaCenter) window.adaBelow = true
                    window.revealChrome()
                } else if (window.pointerY >= 0 && window.pointerY < 28 && window.edgeReveal) {
                    window.revealChrome()
                } else if (window.edgeReveal && !chromeHover.hovered) {
                    // Sayfaya indi: kısa bir beklemeden sonra çubuk çekilir.
                    chromeLinger.restart()
                }
            }
        }
    }

    // Arka planda açılan sekme: üstte, ince ve kompakt bir hap. Çubuk açıksa onun altında,
    // kapalıysa en üstte (Ada çalışıyorsa onun altında) belirir; sayfanın altını kapatmaz.
    Rectangle {
        id: bgTabCard
        z: 23
        readonly property bool shown: !!window.bgTab && window.focusLayout && !window.fullScreenPage &&
                                      window.tabs.indexOf(window.bgTab) >= 0 && window.bgTab !== window.active
        readonly property bool hovered: bgTabMouse.containsMouse || bgTabClose.hovered
        readonly property var tab: window.bgTab
        readonly property bool loading: !!(tab && tab.loading)
        readonly property real restY: window.chromeOpen ? browserChrome.y + browserChrome.height + 8
                                                        : (window.adaCenter ? Math.max(10, window.adaInfo.gap) : 10)
        anchors.horizontalCenter: parent.horizontalCenter
        y: shown ? restY : -height - 10
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        width: Math.min(bgTabRow.implicitWidth + 20, 460, window.width - 40)
        height: 34
        radius: 17
        color: ink.focusChrome
        border.color: hovered ? ink.accent : ink.focusBorder
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 120 } }

        // Yumuşak gölge (efekt katmanı olmadan)
        Repeater {
            model: 3
            Rectangle {
                required property int index
                anchors.fill: parent
                anchors.margins: -(index + 1) * 2
                anchors.topMargin: -(index + 1)
                anchors.bottomMargin: -(index + 1) * 3
                radius: bgTabCard.radius + (index + 1) * 2
                color: "transparent"
                border.width: 2
                border.color: Qt.rgba(0, 0, 0, (window.dark ? 0.14 : 0.05) * (1 - index / 3))
            }
        }

        // Yükleme ilerlemesi: hapın altında ince çizgi
        Rectangle {
            anchors { left: parent.left; bottom: parent.bottom; leftMargin: parent.radius; bottomMargin: 3 }
            height: 2
            radius: 1
            color: ink.accent
            opacity: bgTabCard.loading ? 0.85 : 0
            width: (parent.width - 2 * parent.radius) * (bgTabCard.tab ? Math.max(0.06, bgTabCard.tab.loadProgress / 100) : 0)
            Behavior on width { NumberAnimation { duration: 200 } }
            Behavior on opacity { NumberAnimation { duration: 300 } }
        }

        MouseArea {
            id: bgTabMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: function(mouse) {
                const tab = window.bgTab
                window.bgTab = null
                if (mouse.button === Qt.LeftButton && tab && window.tabs.indexOf(tab) >= 0)
                    window.selectPage(tab)
            }
        }

        RowLayout {
            id: bgTabRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            spacing: 8
            Item {
                implicitWidth: 16; implicitHeight: 16
                BusyIndicator {
                    anchors.centerIn: parent
                    width: 20; height: 20
                    running: bgTabCard.loading && !bgTabCard.tab.iconUrl.toString()
                    visible: running
                }
                SiteIcon {
                    anchors.centerIn: parent
                    visible: !!(bgTabCard.tab && (!bgTabCard.loading || bgTabCard.tab.iconUrl.toString()))
                    hostWindow: window
                    address: bgTabCard.tab ? bgTabCard.tab.address : ""
                    liveIcon: bgTabCard.tab ? bgTabCard.tab.iconUrl : ""
                    size: 16
                }
            }
            Label {
                text: bgTabCard.tab ? bgTabCard.tab.caption : ""
                color: ink.text
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
                Layout.maximumWidth: 280
            }
            Rectangle {
                visible: window.bgTabCount > 1
                implicitWidth: countLbl.implicitWidth + 10
                implicitHeight: 16
                radius: 8
                color: ink.accentSoft
                Label { id: countLbl; anchors.centerIn: parent; text: "+" + (window.bgTabCount - 1); color: ink.accent; font.pixelSize: 10; font.weight: Font.DemiBold }
            }
            Label {
                text: "Geç"
                color: ink.accent
                font.pixelSize: 12
                font.weight: Font.DemiBold
                Layout.leftMargin: 2
            }
            ControlButton {
                id: bgTabClose
                ink: ink
                iconName: "close"
                iconSize: 10
                hint: "Kapat"
                implicitWidth: 22
                implicitHeight: 22
                radius: 11
                onClicked: window.bgTab = null
            }
        }
    }

    // Odak düzeninde şifre kaydetme sorusu: üst çubuk gizli olduğundan sağ üstte yüzen kart.
    Rectangle {
        id: vaultCard
        z: 25
        readonly property bool shown: window.pendingSave !== null && window.focusLayout && !window.fullScreenPage
        anchors.right: parent.right
        anchors.rightMargin: 18
        y: shown ? (window.chromeOpen ? browserChrome.y + browserChrome.height + 10 : 14) : -height - 20
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        width: Math.min(400, parent.width - 36)
        height: vaultCol.implicitHeight + 28
        radius: 18
        color: ink.focusChrome
        border.color: ink.focusBorder
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        ColumnLayout {
            id: vaultCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                spacing: 11
                Rectangle {
                    implicitWidth: 32; implicitHeight: 32; radius: 10
                    color: ink.accentSoft
                    Icon { anchors.centerIn: parent; name: "key"; size: 16; color: ink.accent }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Label {
                        Layout.fillWidth: true
                        text: window.pendingSave && window.pendingSave.action === "update" ? "Şifre güncellensin mi?" : "Şifre kaydedilsin mi?"
                        color: ink.text; font.pixelSize: 13; font.weight: Font.DemiBold
                    }
                    Label {
                        Layout.fillWidth: true
                        text: window.pendingSave ? window.siteFor(window.pendingSave.origin) + " · " + window.pendingSave.username : ""
                        color: ink.muted; font.pixelSize: 12
                        elide: Text.ElideMiddle
                    }
                }
                ControlButton { ink: ink; iconName: "close"; iconSize: 12; hint: "Kapat"; onClicked: window.pendingSave = null }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                CheckBox {
                    id: vaultAutoLogin
                    checked: !!(window.pendingSave && window.pendingSave.autoLogin)
                    onToggled: if (window.pendingSave) window.pendingSave.autoLogin = checked
                    contentItem: Label {
                        leftPadding: vaultAutoLogin.indicator.width + 6
                        text: "Otomatik giriş"
                        color: ink.text
                        font.pixelSize: 12
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item { Layout.fillWidth: true }
                ControlButton { ink: ink; text: "Asla"; hint: "Bu site için bir daha sorma"; onClicked: window.neverSavePending() }
                ControlButton {
                    ink: ink
                    chosen: true
                    text: window.pendingSave && window.pendingSave.action === "update" ? "Güncelle" : "Kaydet"
                    onClicked: window.acceptPendingSave()
                }
            }
        }
    }

    // Başka cihazdan gelen sekme: sağ altta, tıklayınca yeni sekmede açılır.
    Rectangle {
        id: incomingCard
        z: 24
        readonly property bool shown: !!window.incomingTab && !window.fullScreenPage
        readonly property bool hovered: incomingMouse.containsMouse
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 18
        anchors.bottomMargin: shown ? 18 : -height - 10
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        width: Math.min(incomingRow.implicitWidth + 28, 420)
        height: 58
        radius: 18
        color: ink.focusChrome
        border.color: hovered ? ink.accent : ink.focusBorder
        scale: incomingMouse.pressed ? 0.97 : 1
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
        Behavior on scale { NumberAnimation { duration: 110 } }
        RowLayout {
            id: incomingRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 14
            spacing: 11
            Rectangle {
                implicitWidth: 32; implicitHeight: 32; radius: 10
                color: ink.accentSoft
                SiteIcon {
                    anchors.centerIn: parent
                    hostWindow: window
                    address: window.incomingTab ? window.incomingTab.url : ""
                    size: 18
                }
            }
            ColumnLayout {
                spacing: 1
                Label {
                    text: window.incomingTab ? (window.incomingTab.from || "Öteki cihaz") + " cihazından" : ""
                    color: ink.muted; font.pixelSize: 11
                }
                Label {
                    text: window.incomingTab ? (window.incomingTab.title || window.siteFor(window.incomingTab.url)) : ""
                    color: ink.text; font.pixelSize: 13; font.weight: Font.Medium
                    elide: Text.ElideRight; Layout.maximumWidth: 250
                }
            }
            Rectangle {
                implicitWidth: openLabel.implicitWidth + 22; implicitHeight: 28; radius: 14
                color: incomingCard.hovered ? ink.accent : ink.accentSoft
                Label {
                    id: openLabel
                    anchors.centerIn: parent
                    text: "Aç"
                    color: incomingCard.hovered ? "white" : ink.accent
                    font.pixelSize: 12; font.weight: Font.DemiBold
                }
            }
        }
        MouseArea {
            id: incomingMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: function(mouse) {
                const item = window.incomingTab
                window.incomingTab = null
                if (item && mouse.button === Qt.LeftButton) window.addTab(item.url, true, false, false)
            }
        }
    }

    // Odak düzeni: sayfa yüklenirken en üstte ince ilerleme çizgisi
    Rectangle {
        z: 22
        visible: window.focusLayout && !window.chromeOpen && !window.fullScreenPage &&
                 !!window.active && window.active.loading
        anchors { top: parent.top; left: parent.left }
        height: 2
        width: parent.width * Math.max(0.06, (window.active ? window.active.loadProgress : 0) / 100)
        color: ink.accent
        Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutQuad } }
    }

    // Odak düzeni: sekme/sayfa değişince sol altta site rozeti (Ada'nın ve sayfanın üstünü kapatmaz)
    Rectangle {
        id: focusBadge
        z: 21
        readonly property bool shown: window.focusPeek && window.focusLayout && !window.chromeOpen && !window.fullScreenPage
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 14 }
        anchors.bottomMargin: shown ? 14 : -height
        opacity: shown ? 0.96 : 0
        visible: opacity > 0.01
        width: Math.min(badgeRow.implicitWidth + 22, window.width * 0.5)
        height: 30
        radius: 15
        color: ink.focusChrome
        border.color: ink.focusBorder
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        RowLayout {
            id: badgeRow
            anchors.centerIn: parent
            spacing: 7
            Icon {
                visible: !!(window.active && window.active.address.startsWith("https://"))
                name: "lock"; size: 12; color: ink.secure
            }
            SiteIcon {
                visible: !!(window.active && window.active.address)
                hostWindow: window
                address: window.active ? window.active.address : ""
                liveIcon: window.active ? window.active.iconUrl : ""
                size: 14
            }
            Label {
                text: window.active ? (window.active.home ? "Yeni sekme" : window.siteFor(window.active.address)) : ""
                color: ink.text
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
                Layout.maximumWidth: window.width * 0.4
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: window.focusAddress()
        }
    }

    Item {
        id: browserChrome
        z: 11
        anchors.horizontalCenter: parent.horizontalCenter
        width: window.focusLayout ? Math.min(parent.width - 24, 1240) : parent.width
        height: chromeRows.implicitHeight + (window.focusLayout ? 2 : 0)
        y: window.focusLayout ? (window.chromeOpen ? window.focusTop : -height - 16) : 0
        opacity: window.chromeOpen ? 1 : 0
        visible: opacity > 0.01 && !window.fullScreenPage
        enabled: window.chromeOpen
        readonly property bool glassActive: window.realGlassBlur && window.glassBlurAvailable &&
                                            window.chromeOpen && window.webSurfaceExposed

        Behavior on opacity {
            enabled: window.focusLayout
            NumberAnimation { duration: 150 }
        }
        Behavior on y {
            enabled: window.focusLayout
            NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
        }

        // Yüzen çubuğun yumuşak gölgesi (efekt katmanı olmadan, ucuz)
        Repeater {
            model: window.focusLayout ? 4 : 0
            Rectangle {
                required property int index
                anchors.fill: parent
                anchors.margins: -(index + 1) * 2.5
                anchors.topMargin: -(index + 1) * 1.5
                anchors.bottomMargin: -(index + 1) * 4
                radius: 19 + (index + 1) * 2.5
                color: "transparent"
                border.width: 3
                border.color: Qt.rgba(0, 0, 0, (window.dark ? 0.15 : 0.06) * (1 - index / 4))
            }
        }

        HoverHandler {
            id: chromeHover
            onHoveredChanged: {
                if (hovered) { window.edgeReveal = true; chromeLinger.stop() }
                else if (window.focusLayout && window.edgeReveal) chromeLinger.restart()
            }
        }

        // Capture only a shallow strip and never include the toolbar itself.
        // In Classic the source strip begins immediately below the docked toolbar.
        Loader {
            anchors.fill: parent
            active: window.realGlassBlur && window.glassBlurAvailable
            visible: browserChrome.glassActive
            sourceComponent: Item {
                objectName: "toolbarGlassBlur"
                readonly property int sampleTop: window.focusLayout ? window.focusTop : 0
                ShaderEffectSource {
                    id: glassSource
                    sourceItem: window.settingsOpen ? wallpaperBackdrop : pageSurface
                    sourceRect: Qt.rect(browserChrome.x,
                        window.focusLayout || window.settingsOpen ? parent.sampleTop : browserChrome.height,
                        width, height)
                    width: parent.width
                    height: parent.height
                    textureSize: Qt.size(Math.max(1, Math.ceil(width / 3)), Math.max(1, Math.ceil(height / 3)))
                    live: false
                    visible: false
                    Component.onCompleted: if (browserChrome.glassActive) scheduleUpdate()
                    onSourceRectChanged: if (browserChrome.glassActive) scheduleUpdate()
                    onSourceItemChanged: if (browserChrome.glassActive) scheduleUpdate()
                }
                Connections {
                    target: browserChrome
                    function onGlassActiveChanged() {
                        if (browserChrome.glassActive) glassSource.scheduleUpdate()
                    }
                }
                Rectangle {
                    id: glassMask
                    anchors.fill: parent
                    visible: false
                    color: "white"
                    radius: window.focusLayout ? 19 : 0
                    layer.enabled: true
                }
                MultiEffect {
                    anchors.fill: parent
                    source: glassSource
                    blurEnabled: true
                    blur: window.glassBlurAmount
                    blurMax: 48
                    blurMultiplier: 1.25
                    autoPaddingEnabled: false
                    maskEnabled: window.focusLayout
                    maskSource: glassMask
                }
                // Cam yalnız altındaki görüntü değişince yenilenir; sayfa dururken pencere boşuna çizilmez.
                Connections {
                    target: browserChrome.glassActive ? window.active : null
                    function onSurfaceTouched() { if (!glassTick.running) glassTick.start() }
                }
                Connections {
                    target: window
                    function onActiveChanged() { if (browserChrome.glassActive) glassTick.restart() }
                }
                Timer { id: glassTick; interval: 60; onTriggered: glassSource.scheduleUpdate() }
                // Kaydırmadan değişen sayfalar (video, animasyon) için seyrek yenileme.
                Timer {
                    interval: 3000
                    repeat: true
                    running: browserChrome.glassActive && Qt.application.state === Qt.ApplicationActive
                    onTriggered: glassSource.scheduleUpdate()
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            visible: window.focusLayout && !browserChrome.glassActive
            radius: 19
            color: ink.focusChrome
            border.color: ink.focusBorder
        }
        Rectangle {
            anchors.fill: parent
            visible: browserChrome.glassActive
            radius: window.focusLayout ? 19 : 0
            id: chromeGlassTint
            readonly property color tint: Qt.tint(ink.focusChrome,
                Qt.rgba(ink.accent.r, ink.accent.g, ink.accent.b, 0.07))
            readonly property color sheen: Qt.lighter(tint, window.dark ? 1.21 : 1.055)
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.rgba(chromeGlassTint.sheen.r, chromeGlassTint.sheen.g, chromeGlassTint.sheen.b, window.glassTintOpacity)
                }
                GradientStop {
                    position: 1
                    color: Qt.rgba(chromeGlassTint.tint.r, chromeGlassTint.tint.g, chromeGlassTint.tint.b, window.glassTintOpacity)
                }
            }
            border.color: window.focusLayout ? ink.focusBorder : "transparent"
        }

        ColumnLayout {
            id: chromeRows
            anchors.fill: parent
            anchors.margins: window.focusLayout ? 1 : 0
            spacing: 0

            // Sekme şeridi
            Rectangle {
                color: window.focusLayout || browserChrome.glassActive ? "transparent" : ink.tabStripBg
                Layout.fillWidth: true
                Layout.preferredHeight: 47

                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 1
                    visible: !window.focusLayout
                    color: ink.sheenTop
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 6
                    spacing: 4

                    ControlButton {
                        ink: ink
                        hint: "Ana sayfa"
                        contentItem: Image { source: window.logoUrl; fillMode: Image.PreserveAspectFit; anchors.margins: 4; anchors.fill: parent }
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 30
                        onClicked: window.showHome()
                    }
                    ControlButton {
                        ink: ink
                        iconName: "sidebar"
                        hint: window.sidebarOpen ? "Sol paneli kapat (Ctrl+B)" : "Sol paneli aç (Ctrl+B)"
                        chosen: window.sidebarOpen
                        onClicked: window.toggleSidebar()
                    }
                    WindowDragArea { Layout.preferredWidth: 6; Layout.fillHeight: true }

                    TabBar {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        ink: ink
                        tabs: window.visibleTabs
                        hostWindow: window
                        activePage: window.active
                        primaryPage: window.primary
                        secondaryPage: window.secondary
                        canReopenClosed: window.closedTabs.length > 0
                        showPreviews: window.tabPreviews && !window.settingsOpen
                        logoUrl: window.logoUrl
                        onSelectRequested: page => window.selectPage(page)
                        onCloseRequested: page => window.closeTab(page)
                        onNewTabRequested: window.addTab("", true, false, false)
                        onTogglePinRequested: page => window.togglePin(page)
                        onDuplicateRequested: page => window.duplicateTab(page)
                        onCloseOthersRequested: page => window.closeOtherTabs(page)
                        onReopenClosedRequested: window.reopenClosedTab()
                        onSplitWithRequested: page => window.splitWith(page)
                        devices: window.otherDevices
                        onSendToDeviceRequested: (page, id) => window.sendTabToDevice(page, id)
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
                        iconName: "focus"
                        hint: window.focusLayout ? "Klasik düzene geç (Ctrl+Shift+F)" : "Odak düzeni (Ctrl+Shift+F)"
                        chosen: window.focusLayout
                        onClicked: window.toggleFocusLayout()
                    }
                    ControlButton {
                        ink: ink
                        iconName: "settings"
                        hint: "Ayarlar (Ctrl+,)"
                        chosen: window.settingsOpen
                        onClicked: { window.settingsSection = ""; window.settingsOpen = !window.settingsOpen }
                    }
                    ControlButton {
                        ink: ink
                        iconName: window.visibility === Window.FullScreen ? "fullscreen-exit" : "fullscreen"
                        hint: window.visibility === Window.FullScreen ? "Tam ekrandan çık (F11)" : "Tam ekran (F11)"
                        chosen: window.visibility === Window.FullScreen
                        onClicked: window.toggleBrowserFullScreen()
                    }
                    WindowDragArea { Layout.preferredWidth: 10; Layout.fillHeight: true }

                    RowLayout {
                        visible: window.visibility !== Window.FullScreen
                        spacing: 2
                        ControlButton { ink: ink; iconName: "minimize"; iconSize: 14; hint: "Küçült"; onClicked: window.showMinimized() }
                        ControlButton {
                            ink: ink
                            iconName: window.visibility === Window.Maximized ? "restore" : "maximize"
                            iconSize: 13
                            hint: window.visibility === Window.Maximized ? "Önceki boyuta dön" : "Büyüt"
                            onClicked: window.toggleMaximized()
                        }
                        ControlButton {
                            ink: ink
                            iconName: "close"
                            iconSize: 14
                            dangerHover: true
                            hint: "Kapat"
                            onClicked: window.close()
                        }
                    }
                }
            }

            // Araç çubuğu
            Rectangle {
                color: window.focusLayout || browserChrome.glassActive ? "transparent" : ink.toolbarBg
                Layout.fillWidth: true
                Layout.preferredHeight: 46

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1
                    visible: !window.focusLayout
                    color: ink.hairline
                }

                AddressBar {
                    id: addressBar
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    ink: ink
                    activePage: window.active
                    splitActive: window.secondary !== null
                    activeDownloadCount: window.activeDownloadCount
                    downloadProgress: window.aggregateDownloadProgress
                    savedCredCount: window.activeSiteCredentials.length
                    extensionCount: window.loadedExtensions.length
                    bookmarked: window.activeBookmarked
                    suggestions: window.addressSuggestions
                    mediaCount: window.mediaCount
                    flowUnread: window.flowUnread
                    hostWindow: window
                    onBackRequested: if (window.active) window.active.goBack()
                    onForwardRequested: if (window.active) window.active.goForward()
                    onReloadRequested: if (window.active) window.active.reload()
                    onNavigateRequested: input => window.go(window.active, input)
                    onSplitToggled: window.toggleSplit()
                    onDownloadsRequested: window.openDownloads()
                    onVaultRequested: window.openVault()
                    onBookmarkToggled: window.toggleActiveBookmark()
                    onBookmarksListRequested: window.openBookmarks()
                    onFlowRequested: window.openFlow(0)
                    onMediaRequested: mediaPopup.open()
                    onIncognitoRequested: window.addTab("", true, false, true)
                    onZoomResetRequested: if (window.active) window.active.zoomReset()
                    onQueryEdited: text => window.updateSuggestions(text)
                    onSiteControlsRequested: {
                        window.siteControlVersion++
                        siteControlsPopup.openFor(window.active)
                    }
                    onReaderModeRequested: if (window.active) window.active.toggleReaderMode()
                    onExtensionsRequested: extensionsDrawer.open()
                }
            }

            // Yer imleri çubuğu
            Rectangle {
                id: bookmarkBar
                visible: window.bookmarksBar && window.bookmarkFolderList.length + window.bookmarksList.length > 0 && !!window.active && !window.active.incognito
                color: window.focusLayout || browserChrome.glassActive ? "transparent" : ink.toolbarBg
                Layout.fillWidth: true
                Layout.preferredHeight: visible ? 34 : 0

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1
                    visible: !window.focusLayout
                    color: ink.hairline
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    anchors.bottomMargin: 3
                    spacing: 2

                    Item {
                        id: barArea
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        // Çubukta: önce en üst düzey klasörler (açılır liste), sonra çubuğun kendi yer imleri
                        // (folder ""); yer imleri sürükleyerek sıralanır.
                        readonly property var topFolders: window.bookmarkFolderList.filter(f => f.indexOf("/") < 0)
                        readonly property var barItems: window.bookmarksList.filter(b => !(b.folder || "")).slice(0, 60)
                        property int dragIndex: -1
                        property real dragShift: 0
                        property int dropIndex: -1

                        function slotFor(centerX) {
                            // Sürüklenen yer iminin ortası hangi düğmenin üstündeyse oraya
                            let target = barItems.length - 1
                            for (let i = 0; i < barRepeater.count; i++) {
                                const it = barRepeater.itemAt(i)
                                if (it && centerX < it.x + it.width / 2) { target = i; break }
                            }
                            return target
                        }
                        function drop(from, to) {
                            if (from < 0 || to < 0 || from === to) return
                            const urls = barItems.map(b => b.url)
                            const moved = urls.splice(from, 1)[0]
                            urls.splice(to, 0, moved)
                            window.reorderBookmarks("", urls)
                        }

                        Row {
                            id: barRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Repeater {
                                model: barArea.topFolders
                                Button {
                                    id: folderButton
                                    required property var modelData
                                    flat: true
                                    hoverEnabled: true
                                    height: 28
                                    leftPadding: 8
                                    rightPadding: 9
                                    background: Rectangle {
                                        radius: 8
                                        color: folderButton.down || folderPop.visible ? ink.pressed : folderButton.hovered ? ink.hover : "transparent"
                                    }
                                    contentItem: RowLayout {
                                        spacing: 6
                                        Icon { name: "folder"; size: 15; color: ink.accent }
                                        Label {
                                            text: folderButton.modelData
                                            color: ink.text
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                            Layout.maximumWidth: 150
                                        }
                                    }
                                    onClicked: folderPop.visible ? folderPop.close() : folderPop.open()
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: folderMenu.popup()
                                    }
                                    GMenu {
                                        id: folderMenu
                                        GMenuItem { iconName: "plus"; text: "Hepsini yeni sekmelerde aç"; onTriggered: folderPop.openAll() }
                                        GMenuItem { iconName: "bookmarks"; text: "Panelde göster"; onTriggered: window.openBookmarksAt(folderButton.modelData) }
                                        GMenuSeparator {}
                                        GMenuItem { iconName: "folder"; text: "Yeni klasör…"; onTriggered: window.newBookmarkFolder(folderButton.modelData) }
                                        GMenuItem { iconName: "note"; text: "Yeniden adlandır / taşı…"; onTriggered: window.editBookmarkFolder(folderButton.modelData) }
                                        GMenuItem { iconName: "trash"; text: "Klasörü sil…"; onTriggered: window.confirmDeleteBookmarkFolder(folderButton.modelData) }
                                    }
                                    Popup {
                                        id: folderPop
                                        y: folderButton.height + 4
                                        width: 300
                                        padding: 6
                                        readonly property string path: folderButton.modelData
                                        readonly property var subfolders: window.bookmarkFolderList.filter(f =>
                                            f.startsWith(path + "/") && f.slice(path.length + 1).indexOf("/") < 0)
                                        readonly property var items: window.bookmarksList.filter(b => (b.folder || "") === path)
                                        function openAll() {
                                            for (const b of window.bookmarksList)
                                                if ((b.folder || "") === path || (b.folder || "").startsWith(path + "/"))
                                                    window.addTab(b.url, false, false, false)
                                        }
                                        background: Rectangle {
                                            radius: 14
                                            color: ink.card
                                            border.color: ink.border
                                        }
                                        contentItem: ListView {
                                            implicitHeight: Math.min(420, contentHeight)
                                            clip: true
                                            boundsBehavior: Flickable.StopAtBounds
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                            model: folderPop.subfolders.map(f => ({ folder: f })).concat(folderPop.items)
                                            delegate: Rectangle {
                                                id: popRow
                                                required property var modelData
                                                readonly property bool isFolder: modelData.folder !== undefined && modelData.url === undefined
                                                width: ListView.view.width
                                                height: 32
                                                radius: 8
                                                color: popMouse.containsMouse ? ink.hover : "transparent"
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 8
                                                    spacing: 8
                                                    Icon { visible: popRow.isFolder; name: "folder"; size: 15; color: ink.accent }
                                                    SiteIcon { visible: !popRow.isFolder; hostWindow: window; address: popRow.isFolder ? "" : popRow.modelData.url; size: 15 }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        text: popRow.isFolder ? popRow.modelData.folder.split("/").pop()
                                                                              : (popRow.modelData.title || window.siteFor(popRow.modelData.url))
                                                        color: ink.text
                                                        font.pixelSize: 12
                                                        elide: Text.ElideRight
                                                    }
                                                    Icon { visible: popRow.isFolder; name: "forward"; size: 12; color: ink.subtle }
                                                }
                                                MouseArea {
                                                    id: popMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                                    onClicked: function(mouse) {
                                                        if (popRow.isFolder) {
                                                            folderPop.close()
                                                            window.openBookmarksAt(popRow.modelData.folder)
                                                        } else if (mouse.button === Qt.RightButton) {
                                                            folderPop.close()
                                                            window.editBookmark(popRow.modelData)
                                                        } else if (mouse.button === Qt.MiddleButton) {
                                                            window.addTab(popRow.modelData.url, false, false, false)
                                                        } else {
                                                            folderPop.close()
                                                            window.go(window.active, popRow.modelData.url)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                visible: barArea.topFolders.length > 0 && barArea.barItems.length > 0
                                width: 1; height: 16
                                anchors.verticalCenter: parent.verticalCenter
                                color: ink.hairline
                            }

                            Repeater {
                                id: barRepeater
                                model: barArea.barItems
                                Button {
                                    id: bmButton
                                    required property var modelData
                                    required property int index
                                    readonly property bool dragging: barArea.dragIndex === index
                                    flat: true
                                    hoverEnabled: true
                                    height: 28
                                    leftPadding: 8
                                    rightPadding: 9
                                    z: dragging ? 10 : 0
                                    opacity: dragging ? 0.85 : 1
                                    transform: Translate { x: bmButton.dragging ? barArea.dragShift : 0 }
                                    Tip {
                                        visible: parent.hovered && !barDrag.active
                                        text: bmButton.modelData.title + "\n" + bmButton.modelData.url
                                        delay: 650
                                    }
                                    background: Rectangle {
                                        radius: 8
                                        color: bmButton.dragging ? ink.card : bmButton.down ? ink.pressed : bmButton.hovered ? ink.hover : "transparent"
                                        border.color: bmButton.dragging ? ink.accent : "transparent"
                                        // Bırakılacak yer: sol kenarda ince çizgi
                                        Rectangle {
                                            visible: barArea.dragIndex >= 0 && barArea.dropIndex === bmButton.index && !bmButton.dragging
                                            x: barArea.dropIndex < barArea.dragIndex ? -2 : parent.width
                                            width: 2; height: parent.height; radius: 1
                                            color: ink.accent
                                        }
                                    }
                                    contentItem: RowLayout {
                                        spacing: 6
                                        SiteIcon { hostWindow: window; address: bmButton.modelData.url; size: 15 }
                                        Label {
                                            text: bmButton.modelData.title
                                            color: ink.text
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                            Layout.maximumWidth: 150
                                        }
                                    }
                                    onClicked: window.go(window.active, bmButton.modelData.url)
                                    DragHandler {
                                        id: barDrag
                                        target: null
                                        xAxis.enabled: true
                                        yAxis.enabled: false
                                        dragThreshold: 6
                                        onActiveChanged: {
                                            if (active) {
                                                barArea.dragIndex = bmButton.index
                                                barArea.dropIndex = bmButton.index
                                                barArea.dragShift = 0
                                            } else {
                                                const from = barArea.dragIndex, to = barArea.dropIndex
                                                barArea.dragIndex = -1
                                                barArea.dropIndex = -1
                                                barArea.dragShift = 0
                                                barArea.drop(from, to)
                                            }
                                        }
                                        onTranslationChanged: {
                                            if (!active) return
                                            barArea.dragShift = translation.x
                                            barArea.dropIndex = barArea.slotFor(bmButton.x + bmButton.width / 2 + translation.x)
                                        }
                                    }
                                    TapHandler {
                                        acceptedButtons: Qt.MiddleButton
                                        onTapped: window.addTab(bmButton.modelData.url, false, false, false)
                                    }
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: bmMenu.popup()
                                    }
                                    GMenu {
                                        id: bmMenu
                                        GMenuItem { iconName: "plus"; text: "Yeni sekmede aç"; onTriggered: window.addTab(bmButton.modelData.url, true, false, false) }
                                        GMenuItem { iconName: "split"; text: "Yan yana aç"; onTriggered: window.openUrlInSplit(bmButton.modelData.url, false) }
                                        GMenuItem { iconName: "flow"; text: "Akış'a gönder"; onTriggered: window.sendToFlow("link", bmButton.modelData.title, bmButton.modelData.url, "") }
                                        GMenuSeparator {}
                                        GMenuItem { iconName: "note"; text: "Düzenle / klasöre taşı…"; onTriggered: window.editBookmark(bmButton.modelData) }
                                        GMenuItem { iconName: "folder"; text: "Yeni klasör…"; onTriggered: window.newBookmarkFolder("") }
                                        GMenuItem { iconName: "trash"; text: "Yer imini sil"; onTriggered: window.removeBookmark(bmButton.modelData.url) }
                                    }
                                }
                            }
                        }
                    }
                    ControlButton {
                        ink: ink
                        iconName: "bookmarks"
                        iconSize: 14
                        text: "Tümü"
                        textSize: 12
                        implicitHeight: 28
                        hint: "Tüm yer imleri (Ctrl+Shift+O)"
                        onClicked: window.openBookmarks()
                    }
                }
            }
        }

    }

    ColumnLayout {
        id: pageSurface
        anchors.fill: parent
        spacing: 0

        Item {
            visible: (!window.focusLayout || window.settingsOpen) && !window.fullScreenPage
            Layout.fillWidth: true
            Layout.preferredHeight: browserChrome.height + (window.focusLayout ? browserChrome.y + 4 : 0)
        }

        // Site izin istemi cam çubuğu (Bildirimler, Kamera, Mikrofon, Konum)
        Rectangle {
            visible: window.pendingPermission !== null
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
                Label { text: "🔔"; font.pixelSize: 16 }
                Label {
                    Layout.fillWidth: true
                    color: ink.text
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    text: window.pendingPermission
                          ? (window.siteFor(window.pendingPermission.origin.toString()) + " şu izni istiyor: " + window.pendingPermLabel)
                          : ""
                }
                ControlButton { ink: ink; chosen: true; text: "İzin ver"; onClicked: window.resolvePendingPermission("allow") }
                ControlButton { ink: ink; dangerHover: true; text: "Engelle"; onClicked: window.resolvePendingPermission("deny") }
                ControlButton { ink: ink; text: "×"; onClicked: window.resolvePendingPermission("dismiss") }
            }
        }

        // Dış uygulama istemi (mailto:, zoommtg:, giriş dönüşleri …)
        Rectangle {
            visible: window.pendingExternal !== null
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
                Icon { name: "app"; size: 18; color: ink.accent }
                Label {
                    Layout.fillWidth: true
                    color: ink.text
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    text: window.pendingExternal
                          ? ((window.pendingExternal.origin ? window.siteFor(window.pendingExternal.origin) : "Bu sayfa")
                             + " bir uygulamayı açmak istiyor (" + window.pendingExternal.scheme + ":)")
                          : ""
                }
                ControlButton { ink: ink; chosen: true; text: "Aç"; onClicked: window.resolveExternal("open") }
                ControlButton {
                    ink: ink
                    visible: !!(window.pendingExternal && window.pendingExternal.origin)
                    text: "Her zaman aç"
                    hint: "Bu site için bu tür bağlantıları sormadan aç"
                    onClicked: window.resolveExternal("always")
                }
                ControlButton { ink: ink; iconName: "close"; hint: "İptal"; onClicked: window.resolveExternal("cancel") }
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

        // Şifre kaydet / güncelle cam çubuğu (klasik düzen; odak düzeninde yüzen kart çıkar)
        Rectangle {
            visible: window.pendingSave !== null && !window.focusLayout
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
                open: window.sidebarOpen
                spaces: window.spaces
                activeSpace: window.activeSpace
                workspaces: window.workspaces
                primaryPage: window.primary
                secondaryPage: window.secondary
                onSelectSpaceRequested: name => window.selectSpace(name)
                onCreateSpaceRequested: {
                    spaceNameInput.clear()
                    spaceDialog.open()
                    spaceNameInput.forceActiveFocus()
                }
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
                onDownloadsRequested: window.openDownloads()
                onVaultRequested: window.openVault()
                onExtensionsRequested: extensionsDrawer.open()
                onFlowRequested: window.openFlow(0)
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Loader {
                    anchors.fill: parent
                    z: 16
                    active: window.settingsOpen
                    sourceComponent: SettingsPage { hostWindow: window; ink: window.appearancePalette; section: window.settingsSection }
                }

                SplitView {
                    visible: !window.settingsOpen
                    anchors.fill: parent
                    handle: Rectangle {
                        implicitWidth: 5
                        color: SplitHandle.pressed ? ink.accent : ink.hairline
                        Behavior on color { ColorAnimation { duration: 100 } }
                    }
                    Item {
                        id: leftPane
                        visible: !window.fullScreenPage || window.fullScreenPage === window.primary
                        SplitView.fillWidth: true
                        SplitView.minimumWidth: 280
                        PopoutNotice { visible: !!window.popoutPage && window.popoutPage === window.primary }
                    }
                    Item {
                        id: rightPane
                        visible: !!window.secondary && (!window.fullScreenPage || window.fullScreenPage === window.secondary)
                        SplitView.fillWidth: window.fullScreenPage !== null && window.fullScreenPage === window.secondary
                        SplitView.preferredWidth: parent.width / 2
                        SplitView.minimumWidth: 280
                        PopoutNotice { visible: !!window.popoutPage && window.popoutPage === window.secondary }
                    }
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

    BookmarkEditor {
        id: bookmarkEditor
        hostWindow: window
        ink: window.appearancePalette
        anchors.centerIn: parent
    }

    Dialog {
        id: folderDeleteDialog
        property string path: ""
        readonly property int count: window.bookmarksList.filter(b => (b.folder || "") === path ||
                                                                       (b.folder || "").startsWith(path + "/")).length
        title: "Klasör silinsin mi?"
        anchors.centerIn: parent
        modal: true
        standardButtons: Dialog.Yes | Dialog.Cancel
        background: Rectangle { color: ink.card; radius: 14; border.color: ink.border }
        width: 400
        contentItem: Label {
            wrapMode: Text.WordWrap
            color: ink.text
            text: "“" + folderDeleteDialog.path.split("/").pop() + "” klasörü" +
                  (folderDeleteDialog.count ? " ve içindeki " + folderDeleteDialog.count + " yer imi" : "") +
                  " silinecek. Bu işlem geri alınamaz; senkronda öteki cihazlardan da silinir."
        }
        onAccepted: window.deleteBookmarkFolder(path)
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
        width: Math.min(520, window.width)
        height: window.height
        padding: 10
        background: PanelSurface { ink: window.appearancePalette }
        DownloadsPanel { anchors.fill: parent; hostWindow: window; ink: window.appearancePalette }
    }

    // Gezer Akış çekmecesi
    Drawer {
        id: flowDrawer
        edge: Qt.RightEdge
        width: Math.min(480, window.width)
        height: window.height
        padding: 10
        background: PanelSurface { ink: window.appearancePalette }
        onOpened: { window.flowUnread = 0; window.refreshFlow() }
        FlowPanel { id: flowPanel; anchors.fill: parent; hostWindow: window; ink: window.appearancePalette }
    }

    // Adresten indir
    Dialog {
        id: addDownloadDialog
        title: "Adresten indir"
        anchors.centerIn: parent
        modal: true
        width: Math.min(520, window.width - 40)
        standardButtons: Dialog.Ok | Dialog.Cancel
        background: Rectangle { color: ink.card; radius: 14; border.color: ink.border }
        contentItem: ColumnLayout {
            spacing: 8
            TextField {
                id: addDownloadUrl
                Layout.fillWidth: true
                placeholderText: "https://…"
                color: ink.text
                onAccepted: addDownloadDialog.accept()
            }
            TextField {
                id: addDownloadName
                Layout.fillWidth: true
                placeholderText: "Dosya adı (isteğe bağlı)"
                color: ink.text
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "Sunucu destekliyorsa dosya " + window.downloadConnections + " parçaya bölünerek indirilir. Bu sitedeki oturum çerezleri kullanılır."
                color: ink.muted
                font.pixelSize: 12
            }
        }
        onAccepted: {
            const url = browser.destination(addDownloadUrl.text)
            if (/^https?:/.test(url)) {
                window.fastDownload(url, addDownloadName.text, window.active)
                window.openDownloads()
            }
        }
    }

    // Sayfadaki video / ses (IDM'in indirme paneli gibi)
    Popup {
        id: mediaPopup
        x: Math.max(12, window.width - width - 140)
        y: browserChrome.y + browserChrome.height + 4
        width: 400
        padding: 14
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { radius: 14; color: ink.card; border.color: ink.border }
        contentItem: ColumnLayout {
            spacing: 8
            RowLayout {
                Icon { name: "video"; size: 18; color: ink.accent }
                Label { text: "Bu sayfadaki medya"; color: ink.text; font.pixelSize: 14; font.weight: Font.DemiBold; Layout.fillWidth: true }
            }
            ControlButton {
                ink: ink
                iconName: "restore"
                text: window.popoutPage ? "Sekmeye geri al" : "Ayrı pencerede oynat"
                onClicked: { mediaPopup.close(); window.togglePopout(window.active) }
            }
            ColumnLayout {
                visible: window.streamingSite || window.mediaList.some(m => m.kind === "stream")
                Layout.fillWidth: true
                spacing: 6
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: window.ytdlpAvailable ? ink.muted : ink.danger
                    font.pixelSize: 12
                    text: window.ytdlpAvailable ? "Akış videolarını en iyi kalitede indir:"
                                                : "Bu sitedeki akış videoları için yt-dlp gerekir (LifeOS Mağaza › yt-dlp)."
                }
                RowLayout {
                    visible: window.ytdlpAvailable
                    spacing: 6
                    ControlButton { ink: ink; chosen: true; iconName: "video"; text: "Video"; onClicked: { mediaPopup.close(); window.downloadMedia("video") } }
                    ControlButton { ink: ink; iconName: "music"; text: "Yalnız ses"; onClicked: { mediaPopup.close(); window.downloadMedia("audio") } }
                }
                Rectangle { visible: window.mediaList.length > 0; Layout.fillWidth: true; Layout.preferredHeight: 1; color: ink.hairline }
            }
            Label {
                visible: window.mediaList.length === 0 && !window.streamingSite
                text: "Bu sayfada henüz video veya ses yakalanmadı. Oynatmayı başlatınca burada görünür."
                color: ink.muted
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                font.pixelSize: 12
            }
            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(260, contentHeight)
                clip: true
                spacing: 4
                model: window.mediaList.filter(m => m.kind !== "stream")
                delegate: Rectangle {
                    id: mediaRow
                    required property var modelData
                    readonly property string fileName: decodeURIComponent(modelData.url.split("?")[0].split("/").pop() || "medya")
                    width: ListView.view.width
                    height: 44
                    radius: 10
                    color: ink.panel
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 6
                        spacing: 8
                        Icon { name: mediaRow.modelData.kind === "audio" ? "music" : "video"; size: 16; color: ink.accent }
                        Label { Layout.fillWidth: true; text: mediaRow.fileName; color: ink.text; font.pixelSize: 12; elide: Text.ElideMiddle }
                        Rectangle {
                            radius: 6
                            color: ink.accentSoft
                            implicitWidth: extLabel.implicitWidth + 10
                            implicitHeight: 18
                            Label { id: extLabel; anchors.centerIn: parent; text: mediaRow.modelData.ext.toUpperCase(); color: ink.accent; font.pixelSize: 10; font.weight: Font.DemiBold }
                        }
                        ControlButton {
                            ink: ink
                            iconName: "download"
                            iconSize: 14
                            hint: "İndir"
                            onClicked: { window.fastDownload(mediaRow.modelData.url, "", window.active); mediaPopup.close() }
                        }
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
        padding: 10
        background: PanelSurface { ink: window.appearancePalette }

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
                ControlButton {
                    ink: ink
                    iconName: "download"
                    text: "İçe aktar"
                    hint: "Chrome, Edge, Opera veya Firefox'un dışa aktardığı şifre dosyasını (CSV) ekle"
                    onClicked: vaultImportDialog.open()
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
                                        window.active.fillCredential(modelData.origin, modelData.username, modelData.password, false, true)
                                    vaultDrawer.close()
                                }
                            }
                            ControlButton {
                                ink: ink
                                text: "Giriş yap"
                                onClicked: {
                                    if (window.active)
                                        window.active.fillCredential(modelData.origin, modelData.username, modelData.password, true, true)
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
            TextField {
                id: noteCollectionInput
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                placeholderText: "Koleksiyon / Dosya adı (isteğe bağlı, ör. 2026/145 E.)"
                placeholderTextColor: ink.muted
                color: ink.text
                font.pixelSize: 13
                leftPadding: 10
                background: Rectangle { radius: 9; color: ink.inputBg; border.color: ink.border }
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
            if (browser.note_add(window.noteDraftUrl, window.noteDraftTitle, window.noteDraftQuote, noteInput.text, noteCollectionInput.text)) {
                window.refreshNotes("")
                window.showToast("Not kaydedildi")
            }
        }
    }

    // Diğer tarayıcılardan içe aktarma penceresi
    Dialog {
        id: importDialog
        anchors.centerIn: parent
        modal: true
        width: Math.min(480, window.width - 40)
        padding: 18
        background: Rectangle { color: ink.card; radius: 16; border.color: ink.border }
        contentItem: ColumnLayout {
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                Icon { name: "bookmarks"; size: 20; color: ink.accent }
                Label { text: "Yer imlerini içe aktar"; color: ink.text; font.pixelSize: 17; font.weight: Font.DemiBold; Layout.fillWidth: true }
                ControlButton { ink: ink; iconName: "close"; hint: "Kapat"; onClicked: importDialog.close() }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: ink.muted
                font.pixelSize: 12
                text: window.importSources.length
                      ? "Bu bilgisayarda bulunan tarayıcılar. Aynı adres Gezer'de varsa tekrar eklenmez; klasörler korunur."
                      : "Desteklenen bir tarayıcı veya profil bulunamadı. Yer imlerini HTML dosyasından aktarabilirsin."
            }
            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(320, contentHeight)
                clip: true
                spacing: 6
                model: window.importSources
                delegate: Rectangle {
                    id: sourceRow
                    required property var modelData
                    width: ListView.view.width
                    height: 54
                    radius: 12
                    color: ink.panel
                    border.color: ink.hairline
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 10
                        Rectangle {
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            radius: 9
                            color: ({ "Google Chrome": "#4285f4", "Chromium": "#5b7fd6", "Brave": "#fb542b", "Microsoft Edge": "#0c88d6",
                                      "Vivaldi": "#ef3939", "Opera": "#e3122d", "Yandex Browser": "#fc3f1d", "Firefox": "#ff7139",
                                      "LibreWolf": "#00acff", "Zen": "#f76f53", "Floorp": "#3b82f6", "Waterfox": "#1e88e5" })[sourceRow.modelData.browser] || ink.accent
                            Label { anchors.centerIn: parent; text: sourceRow.modelData.browser.charAt(0); color: "white"; font.pixelSize: 15; font.weight: Font.Bold }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Label {
                                Layout.fillWidth: true
                                text: sourceRow.modelData.browser + (sourceRow.modelData.profile ? " · " + sourceRow.modelData.profile : "")
                                color: ink.text; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight
                            }
                            Label {
                                text: sourceRow.modelData.count > 0 ? sourceRow.modelData.count + " yer imi" :
                                      "Aktarılabilir yer imi yok"
                                color: ink.muted
                                font.pixelSize: 11
                            }
                        }
                        ControlButton {
                            ink: ink
                            enabled: sourceRow.modelData.count > 0
                            chosen: enabled
                            text: "Aktar"
                            onClicked: window.importFrom(sourceRow.modelData)
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                ControlButton {
                    ink: ink
                    iconName: "file"
                    iconSize: 14
                    text: "HTML dosyasından…"
                    hint: "Başka bir bilgisayardan dışa aktarılmış bookmarks.html"
                    onClicked: { importDialog.close(); bookmarkFileDialog.open() }
                }
                Item { Layout.fillWidth: true }
                ControlButton { ink: ink; text: "Yer imlerini aç"; onClicked: { importDialog.close(); window.openBookmarks() } }
            }
        }
    }

    // Yer İmleri Çekmecesi
    Drawer {
        id: bookmarksDrawer
        edge: Qt.RightEdge
        width: Math.min(440, window.width)
        height: window.height
        padding: 10
        background: PanelSurface { ink: window.appearancePalette }
        onOpened: bookmarksPanel.reset()
        BookmarksPanel {
            id: bookmarksPanel
            anchors.fill: parent
            hostWindow: window
            ink: window.appearancePalette
            onCloseRequested: bookmarksDrawer.close()
        }
    }

    // Geçmiş Çekmecesi
    Drawer {
        id: historyDrawer
        edge: Qt.RightEdge
        width: Math.min(440, window.width)
        height: window.height
        padding: 10
        background: PanelSurface { ink: window.appearancePalette }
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
        padding: 10
        background: PanelSurface { ink: window.appearancePalette }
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
                                id: shareButton
                                ink: ink
                                iconName: "share"
                                iconSize: 14
                                hint: "Paylaş"
                                onClicked: shareMenu.popup()
                                GMenu {
                                    id: shareMenu
                                    GMenuItem { iconName: "flow"; text: "Akış'a gönder (telefon / öteki bilgisayar)"; onTriggered: window.shareNote(modelData, "flow") }
                                    GMenuItem { iconName: "copy"; text: "Kaynakla birlikte kopyala"; onTriggered: window.shareNote(modelData, "copy") }
                                    GMenuItem { iconName: "mail"; text: "E-postayla gönder"; onTriggered: window.shareNote(modelData, "mail") }
                                    GMenuItem { iconName: "download"; text: "Markdown dosyası olarak kaydet"; onTriggered: window.shareNote(modelData, "markdown") }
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

    // Chrome / Opera yer imi HTML içe aktarma diyaloğu
    // ── Şifre içe aktarma (Chrome / Edge / Opera / Firefox CSV) ─────────────────────
    // Kasadaki hiçbir kayıt ezilmez: yeni olanlar eklenir, aynıları atlanır, şifresi farklı
    // olanlar listelenir ve kullanıcı isterse tek tek değiştirir. Eklenenler eşitlemeyle öteki
    // cihazlara (Android dahil) kendiliğinden gider.
    property var vaultImport: null
    property string vaultImportFile: ""
    FileDialog {
        id: vaultImportDialog
        title: "Şifre dosyası seç (Chrome, Edge, Opera, Firefox CSV)"
        nameFilters: ["Şifre dosyası (*.csv)", "Tüm dosyalar (*)"]
        onAccepted: {
            const file = selectedFile.toString()
            let result = null
            try { result = JSON.parse(browser.vault_import_csv(file)) } catch (e) {}
            if (!result || !result.ok) {
                window.showToast(result && result.error ? result.error : "Dosya içe aktarılamadı")
                return
            }
            window.vaultImportFile = file
            window.vaultImport = result
            window.refreshVault()
            vaultImportReport.open()
        }
    }
    Popup {
        id: vaultImportReport
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(480, window.width - 40)
        height: Math.min(implicitHeight, window.height - 60)
        modal: true
        focus: true
        padding: 20
        closePolicy: Popup.CloseOnEscape
        readonly property var r: window.vaultImport || ({ added: 0, same: 0, invalid: 0, conflicts: [] })
        property var replaced: ({})
        onOpened: replaced = ({})
        function replace(c) {
            if (browser.vault_save(c.origin, c.username, c.password, false)) {
                const next = Object.assign({}, replaced)
                next[c.origin + "\n" + c.username] = true
                replaced = next
            }
        }
        onClosed: { window.vaultImport = null; window.refreshVault() }
        background: Rectangle { radius: 18; color: ink.card; border.color: ink.border }
        Overlay.modal: Rectangle { color: ink.dark ? "#80000000" : "#40000000" }

        contentItem: ColumnLayout {
            spacing: 12
            RowLayout {
                spacing: 10
                Rectangle {
                    implicitWidth: 34; implicitHeight: 34; radius: 11
                    color: ink.accentSoft
                    Icon { anchors.centerIn: parent; name: "key"; size: 17; color: ink.accent }
                }
                Label {
                    Layout.fillWidth: true
                    text: "Şifreler içe aktarıldı"
                    color: ink.text; font.pixelSize: 16; font.weight: Font.DemiBold
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: ink.muted; font.pixelSize: 13
                text: {
                    const r = vaultImportReport.r
                    const parts = [r.added + " yeni şifre eklendi"]
                    if (r.same) parts.push(r.same + " tanesi zaten kasadaydı")
                    if (r.invalid) parts.push(r.invalid + " satır atlandı (uygulama girişi ya da eksik bilgi)")
                    return parts.join(" · ") + ". Eklenenler öteki cihazlarına da eşitlenir."
                }
            }
            Label {
                visible: vaultImportReport.r.conflicts.length > 0
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: ink.text; font.pixelSize: 13
                text: vaultImportReport.r.conflicts.length + " kayıtta kasadaki şifre dosyadakinden farklı. Kasadaki korundu; dosyadakini kullanmak istediklerini değiştir."
            }
            ListView {
                visible: vaultImportReport.r.conflicts.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(contentHeight, 240)
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds
                model: vaultImportReport.r.conflicts
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool done: !!vaultImportReport.replaced[modelData.origin + "\n" + modelData.username]
                    width: ListView.view.width
                    height: 44
                    radius: 10
                    color: ink.panel
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 6
                        spacing: 8
                        SiteIcon { hostWindow: window; address: modelData.origin; size: 16 }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Label { Layout.fillWidth: true; text: window.siteFor(modelData.origin); color: ink.text; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight }
                            Label { Layout.fillWidth: true; text: modelData.username; color: ink.muted; font.pixelSize: 11; elide: Text.ElideMiddle }
                        }
                        ControlButton {
                            ink: ink
                            text: parent.parent.done ? "Değiştirildi" : "Değiştir"
                            enabled: !parent.parent.done
                            onClicked: vaultImportReport.replace(modelData)
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 8
                ControlButton {
                    ink: ink
                    iconName: "trash"
                    text: "CSV dosyasını sil"
                    hint: "Dosyada şifreler açık metin durur; içe aktardıktan sonra silmen önerilir"
                    dangerHover: true
                    visible: window.vaultImportFile !== ""
                    onClicked: {
                        if (browser.vault_remove_import_file(window.vaultImportFile)) {
                            window.vaultImportFile = ""
                            window.showToast("Şifre dosyası silindi")
                        } else {
                            window.showToast("Dosya silinemedi")
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                ControlButton {
                    ink: ink
                    visible: vaultImportReport.r.conflicts.length > 1
                    text: "Tümünü değiştir"
                    onClicked: { for (const c of vaultImportReport.r.conflicts) vaultImportReport.replace(c) }
                }
                ControlButton { ink: ink; text: "Tamam"; chosen: true; onClicked: vaultImportReport.close() }
            }
        }
    }

    FileDialog {
        id: bookmarkFileDialog
        title: "Yer imi HTML dosyası seç (Chrome / Opera / Firefox)"
        nameFilters: ["HTML yer imleri (*.html *.htm)", "Tüm dosyalar (*)"]
        onAccepted: {
            const count = browser.bookmarks_import_file(selectedFile.toString())
            window.refreshBookmarks()
            if (count > 0)
                window.showToast(count + " yeni yer imi içe aktarıldı")
            else if (count === 0)
                window.showToast("Tüm yer imleri zaten kayıtlı")
            else
                window.showToast("Dosya okunamadı")
        }
    }

    // Yeni sekme grubu diyaloğu
    Dialog {
        id: spaceDialog
        title: "Yeni sekme grubu"
        anchors.centerIn: parent
        modal: true
        standardButtons: Dialog.Ok | Dialog.Cancel
        background: Rectangle { color: ink.card; radius: 14; border.color: ink.border }
        contentItem: TextField {
            id: spaceNameInput
            placeholderText: "Örn. Araştırma, Dava Dosyaları"
            Layout.preferredWidth: 280
            onAccepted: spaceDialog.accept()
        }
        onAccepted: window.addSpace(spaceNameInput.text)
    }

    // Site Denetimi & İzinler Popup'ı
    Popup {
        id: siteControlsPopup
        x: 160
        y: 100
        width: 340
        padding: 16
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { radius: 14; color: ink.card; border.color: ink.border }

        property string currentUrl: ""
        property string origin: ""
        property var profile: null
        property var sourcePage: null
        function openFor(page) {
            if (!page || !page.webProfile) return
            currentUrl = page.address
            origin = browser.permission_origin(currentUrl)
            if (!origin) return
            profile = page.webProfile
            sourcePage = page
            open()
        }
        onClosed: { profile = null; sourcePage = null }
        Connections {
            target: siteControlsPopup.sourcePage
            function onAddressChanged() { siteControlsPopup.close() }
        }
        readonly property bool siteAllowed: {
            const _v = window.siteControlVersion
            return currentUrl ? browser.adblock_is_site_allowed(currentUrl) : false
        }
        contentItem: ColumnLayout {
            spacing: 10
            Label {
                text: siteControlsPopup.currentUrl ? window.siteFor(siteControlsPopup.currentUrl) : "Site denetimi"
                color: ink.text
                font.pixelSize: 15
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: ink.hairline }

            // Reklam & izleyici engelleyici
            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Label { text: "🛡 Reklam & izleyici engeli"; color: ink.text; font.pixelSize: 13; font.weight: Font.Medium }
                    Label {
                        text: browser.adblock_rule_count() + " kural · " + browser.adblock_blocked_count() + " engellendi"
                        color: ink.muted
                        font.pixelSize: 11
                    }
                }
                ControlButton {
                    ink: ink
                    chosen: !siteControlsPopup.siteAllowed
                    enabled: !!siteControlsPopup.profile && !siteControlsPopup.profile.offTheRecord
                    text: siteControlsPopup.siteAllowed ? "Kapalı" : "Açık"
                    onClicked: {
                        browser.adblock_set_site_allowed(siteControlsPopup.currentUrl, !siteControlsPopup.siteAllowed)
                        window.siteControlVersion++
                        if (siteControlsPopup.sourcePage) siteControlsPopup.sourcePage.reload()
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: ink.hairline }
            Label { text: "Site izinleri"; color: ink.muted; font.pixelSize: 12; font.weight: Font.DemiBold }

            Repeater {
                model: window.sitePermissionTypes
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    readonly property var permission: {
                        const revision = window.siteControlVersion
                        return siteControlsPopup.profile && siteControlsPopup.origin
                            ? siteControlsPopup.profile.queryPermission(siteControlsPopup.origin, modelData.type) : null
                    }
                    Label { text: modelData.label; color: ink.text; font.pixelSize: 13; Layout.fillWidth: true }
                    ComboBox {
                        model: ["Sor", "İzin ver", "Engelle"]
                        enabled: modelData.media === true ? !!siteControlsPopup.profile :
                                 !!parent.permission && parent.permission.isValid
                        currentIndex: {
                            const revision = window.siteControlVersion
                            if (modelData.media)
                                return window.mediaPermissionIndex(siteControlsPopup.profile, siteControlsPopup.origin, modelData)
                            if (!enabled) return 0
                            return parent.permission.state === WebEnginePermission.State.Granted ? 1 :
                                   parent.permission.state === WebEnginePermission.State.Denied ? 2 : 0
                        }
                        palette.button: ink.panel
                        palette.buttonText: ink.text
                        palette.base: ink.card
                        palette.text: ink.text
                        palette.highlight: ink.accentSoft
                        palette.highlightedText: ink.text
                        Accessible.name: modelData.label
                        onActivated: index => window.selectSitePermission(siteControlsPopup.profile,
                            siteControlsPopup.origin, modelData, index)
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: ink.hairline }
            RowLayout {
                Layout.fillWidth: true
                ControlButton {
                    ink: ink
                    Layout.fillWidth: true
                    text: "📖 Okuma modu"
                    onClicked: { siteControlsPopup.close(); if (window.active) window.active.toggleReaderMode() }
                }
                ControlButton {
                    ink: ink
                    Layout.fillWidth: true
                    text: "📄 PDF kaydet"
                    onClicked: { siteControlsPopup.close(); window.saveActivePageAsPdf() }
                }
            }
        }
    }

    // Sekme Arama Paleti (Ctrl+Shift+A)
    Popup {
        id: tabSearchPopup
        anchors.centerIn: parent
        width: Math.min(520, window.width - 40)
        height: Math.min(420, window.height - 80)
        modal: true
        padding: 14
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { radius: 16; color: ink.card; border.color: ink.border }

        contentItem: ColumnLayout {
            spacing: 10
            TextField {
                id: tabSearchInput
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                placeholderText: "Açık sekmelerde ara… (Ctrl+Shift+A)"
                placeholderTextColor: ink.muted
                color: ink.text
                font.pixelSize: 15
                leftPadding: 12
                background: Rectangle { radius: 10; color: ink.inputBg; border.color: ink.accent }
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: {
                    const q = tabSearchInput.text.trim().toLowerCase()
                    return window.tabs.filter(t => t && (!q || t.caption.toLowerCase().includes(q) || t.address.toLowerCase().includes(q)))
                }
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 52
                    radius: 10
                    color: tabSearchMouse.containsMouse ? ink.hover : ink.panel
                    MouseArea {
                        id: tabSearchMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData.spaceName !== window.activeSpace)
                                window.activeSpace = modelData.spaceName
                            window.selectPage(modelData)
                            tabSearchPopup.close()
                        }
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Label { text: modelData.caption; color: ink.text; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                            Label { text: modelData.address || "Yeni sekme"; color: ink.muted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        Label {
                            text: modelData.spaceName
                            color: ink.accent
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }

    // Chrome Uzantıları Çekmecesi (İsteğe bağlı MV3 uzantı yükleme)
    FolderDialog {
        id: extensionFolderDialog
        title: "Chrome / Chromium uzantı klasörü seç (manifest.json içeren)"
        onAccepted: {
            const raw = selectedFolder.toString()
            const localPath = raw.startsWith("file://") ? decodeURIComponent(raw.slice(7)) : raw
            if (window.normalProfile && window.normalProfile.extensionManager && localPath) {
                window.normalProfile.extensionManager.loadExtension(localPath)
                window.showToast("Uzantı yükleniyor…")
            }
        }
    }

    Drawer {
        id: extensionsDrawer
        edge: Qt.RightEdge
        width: Math.min(420, window.width)
        height: window.height
        padding: 10
        background: PanelSurface { ink: window.appearancePalette }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                Icon { name: "extensions"; size: 18; color: ink.accent }
                Label { text: "Uzantılar"; color: ink.text; font.pixelSize: 18; font.weight: Font.DemiBold; Layout.fillWidth: true }
                ControlButton { ink: ink; iconName: "plus"; text: "Yükle"; hint: "Paketlenmemiş Chrome uzantısı yükle"; onClicked: extensionFolderDialog.open() }
                ControlButton { ink: ink; iconName: "close"; onClicked: extensionsDrawer.close() }
            }

            // Yerleşik AvukatOS & UYAP köprüsü kartı
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 64
                radius: 11
                color: ink.accentSoft
                border.color: ink.accent
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10
                    Icon { name: "shield"; size: 18; color: ink.accent }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label { text: "AvukatOS & UYAP Bağlantısı"; color: ink.text; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Label { text: "Yerleşik ve etkin (eklenti gerekmez)"; color: ink.muted; font.pixelSize: 11 }
                    }
                }
            }

            Label {
                visible: window.loadedExtensions.length === 0
                text: "Yüklü ek Chrome uzantısı yok. \"Yükle\" ile manifest.json içeren bir uzantı klasörü ekleyebilirsin."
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
                model: window.loadedExtensions
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 62
                    radius: 11
                    color: ink.panel
                    border.color: ink.hairline
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Label { text: modelData.name || "Uzantı"; color: ink.text; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                            Label { text: modelData.description || ""; color: ink.muted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        ControlButton {
                            ink: ink
                            visible: !!(modelData.popupUrl && modelData.popupUrl.toString() !== "")
                            text: "Aç"
                            onClicked: {
                                extensionsDrawer.close()
                                extensionPopup.extensionTitle = modelData.name || "Uzantı"
                                extensionPopup.popupUrl = modelData.popupUrl
                                extensionPopup.open()
                            }
                        }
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
            } else
                featureCheck.start()
        }
    }
    // Yeni paneller: açılıp kapanırken hata vermemeli.
    Timer {
        id: featureCheck
        interval: 250
        repeat: true
        property int step: 0
        onTriggered: {
            switch (step++) {
            case 0: window.openDownloads(); break
            case 1: window.closeDownloads(); window.openFlow(2); break
            case 2: window.closeFlow(); window.openBookmarks(); break
            case 3: bookmarksDrawer.close(); mediaPopup.open(); break
            case 4: mediaPopup.close(); window.toggleFocusLayout(); window.peek(); break
            case 5:
                if (!window.focusLayout) { console.error("Odak düzeni açılmadı"); Qt.exit(1); return }
                window.toggleFocusLayout(); window.openSettings("home"); break
            case 6: window.settingsOpen = false; window.openAddDownload(); break
            default:
                addDownloadDialog.close()
                stop()
                if (!window.active.address) Qt.exit(0)
                else loadCheck.start()
            }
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
