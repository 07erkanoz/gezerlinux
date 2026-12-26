import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtWebEngine
import QtWebChannel

Item {
    id: page
    anchors.fill: parent

    required property var ink
    required property var webProfile
    required property var hostWindow

    property string address: ""
    property bool home: true
    property bool authTab: false
    property string avukatosDocument: ""
    property bool pinned: false
    property bool incognito: false
    property bool devToolsOpen: false
    property bool hasBeenShown: false
    property string spaceName: "Genel"
    property double lastActiveMs: Date.now()
    property var preview: null
    property string previewAddress: ""
    property bool previewPending: false

    property double previewAt: 0
    // Adres değişse de (SPA siteler) son önizleme gösterilir; görünürken düzenli yenilenir.
    readonly property url previewUrl: preview ? preview.url : ""
    readonly property url iconUrl: web.item && web.item.icon.toString() !== "" ? web.item.icon :
                                   (address && !incognito ? hostWindow.faviconSource(address) : "")
    // Belleği boşaltılmamış (çalışan) bir web görünümü var mı?
    readonly property bool live: !!(web.item && web.item.lifecycleState !== WebEngineView.LifecycleState.Discarded)
    readonly property string caption: web.item && web.item.title ? web.item.title : (address || (incognito ? "Gizli sekme" : "Yeni sekme"))
    readonly property bool canGoBack: !!(web.item && web.item.canGoBack)
    readonly property bool canGoForward: !!(web.item && web.item.canGoForward)
    readonly property bool loading: !!(web.item && web.item.loading)
    readonly property int loadProgress: web.item ? web.item.loadProgress : 0
    readonly property bool recentlyAudible: !!(web.item && web.item.recentlyAudible)
    readonly property bool audioMuted: !!(web.item && web.item.audioMuted)
    readonly property real zoomFactor: web.item ? web.item.zoomFactor : 1.0

    function navigate(url) {
        // An already loaded view owns its URL after redirects and history moves.
        if (web.item && !home) {
            wake()
            web.item.url = url
            return
        }
        address = url
        home = false
    }

    function wake() {
        if (web.item && web.item.lifecycleState !== WebEngineView.LifecycleState.Active)
            web.item.lifecycleState = WebEngineView.LifecycleState.Active
    }

    function sleep(idleMs) {
        if (!web.item || web.item.recommendedState === WebEngineView.LifecycleState.Active)
            return
        if (idleMs >= 20 * 60 * 1000 && web.item.recommendedState === WebEngineView.LifecycleState.Discarded)
            web.item.lifecycleState = WebEngineView.LifecycleState.Discarded
        else if (web.item.lifecycleState === WebEngineView.LifecycleState.Active)
            web.item.lifecycleState = WebEngineView.LifecycleState.Frozen
    }

    // Sekmeyi bellekten tamamen boşaltır; seçilince kaldığı adresten yeniden yüklenir.
    function discard() {
        if (!web.item || recentlyAudible || authTab)
            return false
        if (web.item.lifecycleState === WebEngineView.LifecycleState.Discarded)
            return false
        if (web.item.lifecycleState === WebEngineView.LifecycleState.Active)
            web.item.lifecycleState = WebEngineView.LifecycleState.Frozen
        web.item.lifecycleState = WebEngineView.LifecycleState.Discarded
        return true
    }
    readonly property string userAgent: webProfile ? webProfile.httpUserAgent : ""

    function goBack() { if (canGoBack) web.item.goBack() }
    function goForward() { if (canGoForward) web.item.goForward() }
    function reload() { if (web.item) loading ? web.item.stop() : web.item.reload() }
    function stop() { if (web.item && loading) web.item.stop() }
    function toggleMute() { if (web.item) web.item.audioMuted = !web.item.audioMuted }
    function zoomIn() { if (web.item) web.item.zoomFactor = Math.min(3.0, Math.round((web.item.zoomFactor + 0.1) * 10) / 10) }
    function zoomOut() { if (web.item) web.item.zoomFactor = Math.max(0.5, Math.round((web.item.zoomFactor - 0.1) * 10) / 10) }
    function zoomReset() { if (web.item) web.item.zoomFactor = 1.0 }
    function findText(query, backwards) {
        if (!web.item) return
        web.item.findText(query, backwards ? WebEngineView.FindBackward : 0)
    }
    function exitPageFullScreen() {
        if (web.item)
            web.item.triggerWebAction(WebEngineView.ExitFullScreen)
    }

    // Sayfadaki videoyu ayrı pencerede açmayı dener (popout.js tuşu yakalar).
    function requestPopout() {
        if (!web.item || home || authTab) return
        web.item.forceActiveFocus()
        Qt.callLater(() => page.hostWindow.api.send_popout_key(page.hostWindow))
    }
    function pauseMedia() {
        if (!web.item) return
        const visit = frame => {
            frame.runJavaScript("document.querySelectorAll('video,audio').forEach(m => m.pause())", WebEngineScript.ApplicationWorld)
            frame.children.forEach(visit)
        }
        visit(web.item.mainFrame)
    }

    function toggleDevTools() {
        if (!home) devToolsOpen = !devToolsOpen
    }
    function toggleReaderMode() {
        if (!web.item || home) return
        web.item.runJavaScript(page.hostWindow.readerScriptCode(), WebEngineScript.ApplicationWorld)
    }
    function exportPdf(filePath) {
        if (!web.item || home || !filePath) return
        web.item.printToPdf(filePath)
    }
    function sendUyapReply(documentId, id, result) {
        if (!web.item) return
        const js = "window.__gezerUyapCevap && window.__gezerUyapCevap("
            + JSON.stringify(documentId) + "," + JSON.stringify(id) + "," + JSON.stringify(result) + ");"
        web.item.runJavaScript(js, WebEngineScript.MainWorld)
    }
    function fillCredential(origin, username, password, autoLogin, force) {
        if (!web.item || incognito || authTab) return
        const js = "window.__gezerFill && window.__gezerFill("
            + JSON.stringify(origin) + ","
            + JSON.stringify(username) + ","
            + JSON.stringify(password) + ","
            + (autoLogin ? "true" : "false") + ","
            + (force ? "true" : "false") + ");"
        web.item.runJavaScript(js, WebEngineScript.ApplicationWorld)
    }

    function adopt(request) {
        hasBeenShown = true
        home = false
        if (web.item)
            request.openIn(web.item)
    }

    // Sayfanın görüntüsü değişmiş olabilir (kaydırma, yükleme): cam efekti ve önizleme yalnız o zaman yenilenir.
    signal surfaceTouched()
    property bool paintedSincePreview: true
    onSurfaceTouched: paintedSincePreview = true

    function capturePreview() {
        if (!hostWindow.tabPreviews || authTab || !visible || home || (preview && !paintedSincePreview && previewAddress === address) ||
            !web.item || web.item.width < 240 || previewPending ||
            (previewAddress === address && Date.now() - previewAt < 8000))
            return
        const snapAddress = address
        previewPending = web.item.grabToImage(function(result) {
            page.previewPending = false
            if (result && result.url.toString() !== "") {
                page.preview = result
                page.previewAddress = snapAddress
                page.previewAt = Date.now()
                page.paintedSincePreview = false
            }
        }, Qt.size(320, 180))
    }

    Timer {
        id: thumbnailTimer
        interval: 440
        onTriggered: page.capturePreview()
    }
    // Görünen sekmenin önizlemesi sayfa içinde gezindikçe güncel kalsın.
    Timer {
        interval: 15000
        repeat: true
        running: page.visible && !page.home && page.hostWindow.tabPreviews && Qt.application.state === Qt.ApplicationActive
        onTriggered: if (!page.loading) page.capturePreview()
    }
    onAddressChanged: if (visible && !home && hostWindow.tabPreviews) thumbnailTimer.restart()

    SplitView {
        anchors.fill: parent
        orientation: Qt.Vertical
        visible: !page.home && (page.hostWindow.webSurfaceExposed || page.hostWindow.popoutPage === page)

        handle: Rectangle {
            implicitHeight: 5
            color: SplitHandle.pressed ? page.ink.accent : page.ink.hairline
        }

        Loader {
            id: web
            SplitView.fillWidth: true
            SplitView.fillHeight: true
            SplitView.minimumHeight: 160
            active: !page.home && page.hasBeenShown
            sourceComponent: WebEngineView {
                id: webView
                profile: page.webProfile
                // Adres bağlama ile değil bir kez verilir: "url: page.address" bağlaması geri/ileri
                // gidince adresi yeni bir gezinme olarak yeniden açıp ileri geçmişini siliyordu.
                Component.onCompleted: if (page.address) url = page.address
                backgroundColor: page.ink.canvas
                settings.pluginsEnabled: true
                settings.pdfViewerEnabled: true
                settings.fullScreenSupportEnabled: true
                // Web dışı bağlantılar (mailto:, tel:, zoommtg:, vscode:// giriş dönüşleri)
                // onNavigationRequested içinde yakalanır ve kullanıcıya sorulur.
                settings.unknownUrlSchemePolicy: WebEngineSettings.AllowAllUnknownUrlSchemes
                settings.dnsPrefetchEnabled: true
                settings.scrollAnimatorEnabled: true
                settings.focusOnNavigationEnabled: false
                devToolsView: devToolsLoader.item ? devToolsLoader.item.view : null
                webChannelWorld: WebEngineScript.ApplicationWorld
                webChannel: credentialChannel.item

                property bool recoveringRenderer: false
                onScrollPositionChanged: page.surfaceTouched()
                onContentsSizeChanged: page.surfaceTouched()
                onLoadProgressChanged: page.surfaceTouched()

                // Pencere büyürken motorun yeni karesi birkaç kare geriden gelir; aradaki şeritte motor eski
                // kareden artık gösterir. Şerit, yeni kare gelene kadar sayfa zeminiyle örtülür.
                property real drawnWidth: 0
                property real drawnHeight: 0
                property var recentSizes: []
                onWidthChanged: trackSize()
                onHeightChanged: trackSize()
                function trackSize() {
                    if (width > 0 && height > 0 && (width > drawnWidth || height > drawnHeight)) growth.running = true
                    drawnWidth = Math.min(drawnWidth, width)
                    drawnHeight = Math.min(drawnHeight, height)
                }
                FrameAnimation {
                    id: growth
                    running: false
                    onTriggered: {
                        const now = Date.now()
                        const sizes = webView.recentSizes
                        sizes.push({ at: now, w: webView.width, h: webView.height })
                        while (sizes.length > 1 && sizes[1].at <= now - 50) sizes.shift()
                        if (sizes[0].at > now - 50) return
                        webView.drawnWidth = Math.min(webView.width, sizes[0].w)
                        webView.drawnHeight = Math.min(webView.height, sizes[0].h)
                        if (webView.drawnWidth === webView.width && webView.drawnHeight === webView.height) {
                            webView.recentSizes = []
                            stop()
                        }
                    }
                }
                Rectangle {
                    z: 10
                    x: webView.drawnWidth
                    width: webView.width - x
                    height: webView.height
                    visible: growth.running && width > 0
                    color: webView.backgroundColor
                }
                Rectangle {
                    z: 10
                    y: webView.drawnHeight
                    width: webView.width
                    height: webView.height - y
                    visible: growth.running && height > 0
                    color: webView.backgroundColor
                }

                function hideGenericAds(seen) {
                    const selectors = page.hostWindow.api.adblock_generic_selectors(url.toString(), seen)
                    if (selectors !== "[]")
                        runJavaScript("window.__gezerCosmetic?.hide(" + selectors + ")", WebEngineScript.ApplicationWorld)
                }

                Loader {
                    id: credentialChannel
                    active: !page.incognito && !page.authTab
                    sourceComponent: Component {
                        WebChannel {
                            registeredObjects: [credentialReceiver]
                            property QtObject receiver: QtObject {
                                id: credentialReceiver
                                WebChannel.id: "credentials"
                                function avukatosNotification(origin: string, action: string, key: string, endpoint: string) {
                                    if (page.incognito || page.authTab || page.hostWindow.testing ||
                                        !["https://avukatos.com.tr", "https://www.avukatos.com.tr"].includes(origin) ||
                                        page.hostWindow.api.permission_origin(webView.url.toString()) !== origin) return
                                    page.hostWindow.acceptAvukatosNotifications(action, key, endpoint)
                                }
                                function capture(origin: string, username: string, password: string) {
                                    if (!page.incognito && !page.authTab)
                                        page.hostWindow.handleCapturedCredential({ origin, username, password })
                                }
                            }
                        }
                    }
                }

                onLoadingChanged: function(request) {
                    if (request.status === WebEngineView.LoadStartedStatus)
                        page.avukatosDocument = ""
                    if (request.status === WebEngineView.LoadSucceededStatus)
                        recoveringRenderer = false
                    if (request.status === WebEngineView.LoadSucceededStatus && !page.authTab) {
                        if (page.hostWindow.tabPreviews && page.visible && page.previewAddress !== page.address)
                            thumbnailTimer.restart()
                        if (!page.incognito) {
                            page.hostWindow.recordVisit(page.address, page.caption)
                            page.hostWindow.tryAutofillPage(page)
                        }
                    }
                }
                onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
                    if (!message) return
                    if (message.startsWith("__GEZER_COSMETIC__:")) {
                        if (/^userscript:gezer-cosmetic$/.test(sourceID))
                            hideGenericAds(message.slice(message.indexOf(":") + 1))
                        return
                    }
                    if (message.startsWith("__GEZER_POPOUT__:")) {
                        if (/^userscript:gezer-popout$/.test(sourceID))
                            page.hostWindow.expectPopout(page, message.slice(message.indexOf(":") + 1))
                        return
                    }
                    if (message.startsWith("__GEZER_AVUKATOS__:") ||
                        message.startsWith("__GEZER_UYAP__:")) {
                        if (page.incognito || page.authTab || !/^userscript:gezer-avukatos-bridge$/.test(sourceID))
                            return
                        try {
                            const payload = JSON.parse(message.slice(message.indexOf(":") + 1))
                            page.avukatosDocument = payload.documentId
                            if (message.startsWith("__GEZER_UYAP__:"))
                                page.hostWindow.handleUyapMessage(page, payload)
                            else
                                page.hostWindow.handleAvukatosMessage(page, payload)
                        } catch (error) {}
                    }
                }
                onNavigationRequested: function(request) {
                    const target = request.url.toString()
                    if (page.authTab && request.isMainFrame &&
                        page.hostWindow.interceptUyapNavigation(page, target)) {
                        request.reject()
                        return
                    }
                    const scheme = target.slice(0, Math.max(0, target.indexOf(":"))).toLowerCase()
                    if (scheme && !["http", "https", "file", "about", "data", "blob", "chrome", "qrc",
                                    "view-source", "devtools", "chrome-extension", "javascript", "filesystem", "ws", "wss"].includes(scheme)) {
                        request.reject()
                        page.hostWindow.requestExternalOpen(page, target)
                        return
                    }
                    if (scheme === "http" || scheme === "https")
                        page.hostWindow.prepareAdblock(page.webProfile, target)
                }
                onWindowCloseRequested: Qt.callLater(function() { page.hostWindow.closeTab(page) })
                onRenderProcessTerminated: function(terminationStatus, exitCode) {
                    if (terminationStatus === WebEngineView.NormalTerminationStatus) return
                    if (recoveringRenderer) {
                        page.hostWindow.showToast("Sayfa kapandı. Yeniden yüklemeyi deneyin.")
                        return
                    }
                    recoveringRenderer = true
                    Qt.callLater(function() { if (web.item) web.item.reload() })
                }
                onPermissionRequested: function(permissionRequest) {
                    page.hostWindow.handlePermissionRequest(permissionRequest, page)
                }
                onPdfPrintingFinished: function(filePath, success) {
                    if (success)
                        page.hostWindow.showToast("PDF kaydedildi: " + filePath.split("/").pop())
                    else
                        page.hostWindow.showToast("PDF kaydedilemedi")
                }
                onContextMenuRequested: function(request) {
                    request.accepted = true
                    pageContextMenu.selectedText = request.selectedText || ""
                    pageContextMenu.linkUrl = request.linkUrl ? request.linkUrl.toString() : ""
                    pageContextMenu.mediaUrl = request.mediaUrl ? request.mediaUrl.toString() : ""
                    pageContextMenu.editable = request.isContentEditable
                    pageContextMenu.editFlags = request.editFlags
                    pageContextMenu.mediaKind = request.mediaType === ContextMenuRequest.MediaTypeVideo ? "video" :
                                                request.mediaType === ContextMenuRequest.MediaTypeAudio ? "audio" :
                                                request.mediaType === ContextMenuRequest.MediaTypeImage ? "image" : ""
                    const devices = page.hostWindow.otherDevices.length > 0 && !page.incognito
                    pageContextMenu.showSubMenu(linkSendMenu, devices && /^https?:/.test(pageContextMenu.linkUrl))
                    pageContextMenu.showSubMenu(pageSendMenu, devices && !page.home)
                    pageContextMenu.popup(request.position.x, request.position.y)
                }
                onUrlChanged: {
                    const value = url.toString()
                    if (value !== page.address &&
                        (value.startsWith("https://") || value.startsWith("http://"))) {
                        page.address = value
                        if (!page.incognito && !page.authTab)
                            page.hostWindow.queueSave()
                    }
                }
                onActiveFocusChanged: {
                    if (activeFocus && (page === page.hostWindow.primary || page === page.hostWindow.secondary))
                        page.hostWindow.active = page
                }
                onNewWindowRequested: function(request) {
                    const background = request.destination === WebEngineNewWindowRequest.InNewBackgroundTab
                    page.hostWindow.adoptPopup(page, request, background)
                }
                onFullScreenRequested: function(request) {
                    request.accept()
                    if (page.hostWindow.testing || page.hostWindow.handlePopoutFullScreen(page, request.toggleOn))
                        return
                    page.hostWindow.setPageFullScreen(page, request.toggleOn)
                }
            }
        }

        Loader {
            id: devToolsLoader
            SplitView.fillWidth: true
            SplitView.preferredHeight: 300
            SplitView.minimumHeight: 140
            visible: page.devToolsOpen && active
            active: page.devToolsOpen && !page.home && page.hasBeenShown
            sourceComponent: ColumnLayout {
                property alias view: inspector
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    color: page.ink.card

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 6
                        Label {
                            Layout.fillWidth: true
                            text: "Geliştirici araçları"
                            color: page.ink.text
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        ControlButton {
                            ink: page.ink
                            iconName: "close"
                            hint: "Geliştirici araçlarını kapat (F12)"
                            onClicked: page.devToolsOpen = false
                        }
                    }
                }

                WebEngineView {
                    id: inspector
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    profile: page.webProfile
                    backgroundColor: page.ink.canvas
                    onWindowCloseRequested: Qt.callLater(function() { page.devToolsOpen = false })
                }
            }
        }
    }

    // Sağ tık bağlam menüsü: düzenleme · seçili metin · bağlantı · resim/medya · sayfa
    function webAction(action) { if (web.item) web.item.triggerWebAction(action) }
    function encode(text) { return encodeURIComponent(text) }

    GMenu {
        id: pageContextMenu
        ink: page.ink
        property string selectedText: ""
        property string linkUrl: ""
        property string mediaUrl: ""
        property string mediaKind: ""
        property bool editable: false
        property int editFlags: 0
        readonly property bool hasText: selectedText !== ""
        readonly property bool hasLink: linkUrl !== ""
        readonly property bool webLink: /^https?:/.test(linkUrl)
        readonly property bool isImage: mediaKind === "image" && /^(https?|data|blob):/.test(mediaUrl)
        readonly property bool mediaDownloadable: mediaKind !== "" && /^https?:/.test(mediaUrl)
        readonly property bool pageOnly: !hasText && !hasLink && mediaKind === "" && !editable
        readonly property string shortText: selectedText.length > 28 ? selectedText.slice(0, 26).trim() + "…" : selectedText

        // ── Sayfa gezinme: üstte tek sıra simge ─────────────────────────────
        // Düz Item: MenuItem içinde "enabled: false" düğmeleri de kapatıyordu (ileri/geri çalışmıyordu).
        Item {
            id: navRow
            visible: pageContextMenu.pageOnly
            implicitWidth: navButtons.implicitWidth + 8
            implicitHeight: visible ? 40 : 0
            height: implicitHeight
            Row {
                id: navButtons
                anchors.centerIn: parent
                spacing: 4
                Repeater {
                    model: [
                        { icon: "back", tip: "Geri (Alt+←)", on: page.canGoBack, act: () => page.goBack() },
                        { icon: "forward", tip: "İleri (Alt+→)", on: page.canGoForward, act: () => page.goForward() },
                        { icon: "reload", tip: "Yenile (F5)", on: true, act: () => page.reload() },
                        { icon: "star", tip: "Yer imi (Ctrl+D)", on: !page.home, act: () => page.hostWindow.toggleActiveBookmark() }
                    ]
                    ControlButton {
                        required property var modelData
                        ink: page.ink
                        enabled: modelData.on
                        iconName: modelData.icon
                        iconSize: 16
                        hint: modelData.tip
                        implicitWidth: 50
                        implicitHeight: 34
                        onClicked: { pageContextMenu.close(); modelData.act() }
                    }
                }
            }
        }
        GMenuSeparator { visible: pageContextMenu.pageOnly }

        // ── Düzenlenebilir alan ─────────────────────────────────────────────
        GMenuItem {
            visible: pageContextMenu.editable
            iconName: "back"; text: "Geri al"; shortcut: "Ctrl+Z"
            enabled: pageContextMenu.editFlags & ContextMenuRequest.CanUndo
            onTriggered: page.webAction(WebEngineView.Undo)
        }
        GMenuItem {
            visible: pageContextMenu.editable
            iconName: "forward"; text: "Yinele"; shortcut: "Ctrl+Shift+Z"
            enabled: pageContextMenu.editFlags & ContextMenuRequest.CanRedo
            onTriggered: page.webAction(WebEngineView.Redo)
        }
        GMenuSeparator { visible: pageContextMenu.editable }
        GMenuItem {
            visible: pageContextMenu.editable
            iconName: "close"; text: "Kes"; shortcut: "Ctrl+X"
            enabled: pageContextMenu.editFlags & ContextMenuRequest.CanCut
            onTriggered: page.webAction(WebEngineView.Cut)
        }
        GMenuItem {
            visible: pageContextMenu.editable || pageContextMenu.hasText
            iconName: "copy"; text: "Kopyala"; shortcut: "Ctrl+C"
            enabled: pageContextMenu.hasText
            onTriggered: page.hostWindow.copyText(pageContextMenu.selectedText)
        }
        GMenuItem {
            visible: pageContextMenu.editable
            iconName: "note"; text: "Yapıştır"; shortcut: "Ctrl+V"
            enabled: pageContextMenu.editFlags & ContextMenuRequest.CanPaste
            onTriggered: page.webAction(WebEngineView.Paste)
        }
        GMenuItem {
            visible: pageContextMenu.editable
            iconName: "note"; text: "Biçimsiz yapıştır"; shortcut: "Ctrl+Shift+E"
            enabled: pageContextMenu.editFlags & ContextMenuRequest.CanPaste
            onTriggered: page.webAction(WebEngineView.PasteAndMatchStyle)
        }
        GMenuItem {
            visible: pageContextMenu.editable
            iconName: "check"; text: "Tümünü seç"; shortcut: "Ctrl+A"
            onTriggered: page.webAction(WebEngineView.SelectAll)
        }
        GMenuSeparator { visible: pageContextMenu.editable && pageContextMenu.hasText }

        // ── Seçili metin ────────────────────────────────────────────────────
        GMenuItem {
            visible: pageContextMenu.hasText
            iconName: "search"
            text: "“" + pageContextMenu.shortText + "” için ara"
            onTriggered: page.hostWindow.addTab(page.hostWindow.resolveDestination(pageContextMenu.selectedText), true, false, page.incognito)
        }
        GMenuItem {
            visible: pageContextMenu.hasText
            iconName: "globe"; text: "Türkçeye çevir"
            onTriggered: page.hostWindow.addTab("https://translate.google.com/?sl=auto&tl=tr&op=translate&text=" + page.encode(pageContextMenu.selectedText), true, false, page.incognito)
        }
        GMenuItem {
            visible: pageContextMenu.hasText
            iconName: "note"; text: "Alıntı olarak kaydet"
            onTriggered: page.hostWindow.saveQuoteInstant(page.address, page.caption, pageContextMenu.selectedText)
        }
        GMenuItem {
            visible: pageContextMenu.hasText
            iconName: "note"; text: "Alıntıya not ekle…"
            onTriggered: page.hostWindow.openNoteDialog(page.address, page.caption, pageContextMenu.selectedText)
        }
        GMenuItem {
            visible: pageContextMenu.hasText && !page.incognito
            iconName: "flow"; text: "Akış'a gönder"
            onTriggered: page.hostWindow.sendToFlow("quote", page.caption, page.address, pageContextMenu.selectedText)
        }
        GMenuSeparator { visible: pageContextMenu.hasText }

        // ── Bağlantı ────────────────────────────────────────────────────────
        GMenuItem {
            visible: pageContextMenu.hasLink
            iconName: "plus"; text: "Yeni sekmede aç"
            onTriggered: page.hostWindow.addTab(pageContextMenu.linkUrl, true, false, page.incognito)
        }
        GMenuItem {
            visible: pageContextMenu.hasLink
            iconName: "plus"; text: "Arka planda aç"; shortcut: "Orta tık"
            onTriggered: page.hostWindow.addTab(pageContextMenu.linkUrl, false, false, page.incognito)
        }
        GMenuItem {
            visible: pageContextMenu.hasLink
            iconName: "split"; text: "Yan yana aç"
            onTriggered: page.hostWindow.openUrlInSplit(pageContextMenu.linkUrl, page.incognito)
        }
        GMenuItem {
            visible: pageContextMenu.hasLink && !page.incognito
            iconName: "incognito"; text: "Gizli sekmede aç"
            onTriggered: page.hostWindow.addTab(pageContextMenu.linkUrl, true, false, true)
        }
        GMenu {
            id: linkSendMenu
            title: "Bağlantıyı cihazda aç"
            enabled: pageContextMenu.webLink && !page.incognito && page.hostWindow.otherDevices.length > 0
            Instantiator {
                model: page.hostWindow.otherDevices
                delegate: GMenuItem {
                    required property var modelData
                    iconName: modelData.platform === "android" ? "phone" : "monitor"
                    text: modelData.name
                    onTriggered: page.hostWindow.sendLinkToDevice(pageContextMenu.linkUrl, "", modelData.id)
                }
                onObjectAdded: (index, object) => linkSendMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => linkSendMenu.removeItem(object)
            }
        }
        GMenuItem {
            visible: pageContextMenu.hasLink
            iconName: "link"; text: "Bağlantı adresini kopyala"
            onTriggered: page.hostWindow.copyText(pageContextMenu.linkUrl)
        }
        GMenuItem {
            visible: pageContextMenu.webLink
            iconName: "download"; text: "Bağlantıyı indir"
            onTriggered: page.hostWindow.fastDownload(pageContextMenu.linkUrl, "", page)
        }
        GMenuItem {
            visible: pageContextMenu.webLink && !page.incognito
            iconName: "flow"; text: "Bağlantıyı Akış'a gönder"
            onTriggered: page.hostWindow.sendToFlow("link", "", pageContextMenu.linkUrl, "")
        }
        GMenuSeparator { visible: pageContextMenu.hasLink }

        // ── Resim / medya ───────────────────────────────────────────────────
        GMenuItem {
            visible: pageContextMenu.isImage
            iconName: "image"; text: "Resmi yeni sekmede aç"
            onTriggered: page.hostWindow.addTab(pageContextMenu.mediaUrl, true, false, page.incognito)
        }
        GMenuItem {
            visible: pageContextMenu.isImage
            iconName: "copy"; text: "Resmi kopyala"
            onTriggered: page.webAction(WebEngineView.CopyImageToClipboard)
        }
        GMenuItem {
            visible: pageContextMenu.mediaKind !== ""
            iconName: "link"; text: pageContextMenu.isImage ? "Resim adresini kopyala" : "Medya adresini kopyala"
            onTriggered: page.hostWindow.copyText(pageContextMenu.mediaUrl)
        }
        GMenuItem {
            visible: pageContextMenu.isImage && /^https?:/.test(pageContextMenu.mediaUrl)
            iconName: "search"; text: "Resmi Google Lens ile ara"
            onTriggered: page.hostWindow.addTab("https://lens.google.com/uploadbyurl?url=" + page.encode(pageContextMenu.mediaUrl), true, false, page.incognito)
        }
        GMenuItem {
            visible: pageContextMenu.mediaKind === "video"
            iconName: "restore"; text: "Ayrı pencerede oynat"; shortcut: "Ctrl+Shift+E"
            onTriggered: page.hostWindow.togglePopout(page)
        }
        GMenuItem {
            visible: pageContextMenu.mediaDownloadable
            iconName: "download"
            text: pageContextMenu.mediaKind === "video" ? "Videoyu indir" :
                  pageContextMenu.mediaKind === "audio" ? "Sesi indir" : "Resmi indir"
            onTriggered: page.hostWindow.fastDownload(pageContextMenu.mediaUrl, "", page)
        }
        GMenuSeparator { visible: pageContextMenu.mediaKind !== "" }

        // ── Sayfa ───────────────────────────────────────────────────────────
        GMenuItem {
            visible: !pageContextMenu.pageOnly
            iconName: "back"; text: "Geri"; shortcut: "Alt+←"
            enabled: page.canGoBack
            onTriggered: page.goBack()
        }
        GMenuItem {
            visible: !pageContextMenu.pageOnly
            iconName: "reload"; text: "Yenile"; shortcut: "F5"
            onTriggered: page.reload()
        }
        GMenuSeparator { visible: !pageContextMenu.pageOnly }
        GMenu {
            id: pageSendMenu
            title: "Sayfayı cihazda aç"
            enabled: !page.incognito && !page.home && page.hostWindow.otherDevices.length > 0
            Instantiator {
                model: page.hostWindow.otherDevices
                delegate: GMenuItem {
                    required property var modelData
                    iconName: modelData.platform === "android" ? "phone" : "monitor"
                    text: modelData.name
                    onTriggered: page.hostWindow.sendTabToDevice(page, modelData.id)
                }
                onObjectAdded: (index, object) => pageSendMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => pageSendMenu.removeItem(object)
            }
        }
        GMenuItem {
            visible: !page.incognito
            iconName: "flow"; text: "Sayfayı Akış'a gönder"
            onTriggered: page.hostWindow.sendPageToFlow(page, "*")
        }
        GMenuItem {
            iconName: "link"; text: "Sayfa adresini kopyala"
            enabled: !page.home
            onTriggered: page.hostWindow.copyText(page.address)
        }
        GMenuItem {
            iconName: "note"; text: "Bu sayfaya not ekle…"
            onTriggered: page.hostWindow.openNoteDialog(page.address, page.caption, "")
        }
        GMenuSeparator {}
        GMenuItem {
            iconName: "reader"; text: "Okuma modu"
            onTriggered: page.toggleReaderMode()
        }
        GMenuItem {
            iconName: "globe"
            text: page.hostWindow.isTranslated(page.address) ? "Orijinal dile dön" : "Sayfayı Türkçeye çevir"
            shortcut: "Ctrl+Shift+Y"
            enabled: /^https?:/.test(page.address)
            onTriggered: page.hostWindow.translatePage(page)
        }
        GMenuItem {
            iconName: "search"; text: "Sayfada bul"; shortcut: "Ctrl+F"
            onTriggered: page.hostWindow.openFindBar()
        }
        GMenuItem {
            iconName: "pdf"; text: "PDF olarak kaydet"; shortcut: "Ctrl+P"
            onTriggered: page.hostWindow.saveActivePageAsPdf()
        }
        GMenuSeparator {}
        GMenuItem {
            iconName: "file"; text: "Sayfa kaynağını görüntüle"; shortcut: "Ctrl+U"
            enabled: /^https?:/.test(page.address)
            onTriggered: page.hostWindow.addTab("view-source:" + page.address, true, false, page.incognito)
        }
        GMenuItem {
            iconName: "settings"
            text: page.devToolsOpen ? "Öğe incelemeyi kapat" : "Öğeyi incele"
            shortcut: "F12"
            onTriggered: page.toggleDevTools()
        }
    }

    Loader {
        anchors.fill: parent
        active: page.home && page.parent !== page.hostWindow.parkingItem
        sourceComponent: StartPage { browserPage: page; hostWindow: page.hostWindow; ink: page.ink }
    }
}
