import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtWebEngine

Item {
    id: page
    anchors.fill: parent

    required property var ink
    required property var webProfile
    required property var hostWindow

    property string address: ""
    property bool home: true
    property bool pinned: false
    property bool incognito: false
    property bool devToolsOpen: false
    property bool hasBeenShown: false
    property string spaceName: "Genel"
    property double lastActiveMs: Date.now()
    property var preview: null
    property string previewAddress: ""

    readonly property url previewUrl: preview && previewAddress === address ? preview.url : ""
    readonly property url iconUrl: web.item ? web.item.icon : ""
    readonly property string caption: web.item && web.item.title ? web.item.title : (address || (incognito ? "Gizli sekme" : "Yeni sekme"))
    readonly property bool canGoBack: !!(web.item && web.item.canGoBack)
    readonly property bool canGoForward: !!(web.item && web.item.canGoForward)
    readonly property bool loading: !!(web.item && web.item.loading)
    readonly property int loadProgress: web.item ? web.item.loadProgress : 0
    readonly property bool recentlyAudible: !!(web.item && web.item.recentlyAudible)
    readonly property bool audioMuted: !!(web.item && web.item.audioMuted)
    readonly property real zoomFactor: web.item ? web.item.zoomFactor : 1.0

    function navigate(url) {
        home = false
        if (web.item)
            web.item.url = url
        address = url
    }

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
    function sendUyapReply(id, result) {
        if (!web.item) return
        const js = "window.__gezerUyapCevap && window.__gezerUyapCevap("
            + JSON.stringify(id) + "," + JSON.stringify(result) + ");"
        web.item.runJavaScript(js, WebEngineScript.MainWorld)
    }
    function repaintSurface() {
        if (!web.item || home) return
        web.item.visible = false
        Qt.callLater(function() {
            if (web.item) {
                web.item.visible = true
                web.item.update()
            }
        })
    }

    function fillCredential(username, password, autoLogin, force) {
        if (!web.item) return
        const js = "window.__gezerFill && window.__gezerFill("
            + JSON.stringify(username) + ","
            + JSON.stringify(password) + ","
            + (autoLogin ? "true" : "false") + ","
            + (force ? "true" : "false") + ");"
        web.item.runJavaScript(js, WebEngineScript.ApplicationWorld)
    }

    function adopt(request) {
        address = request.requestedUrl.toString()
        home = false
        if (web.item)
            request.openIn(web.item)
    }

    Timer {
        id: thumbnailTimer
        interval: 340
        onTriggered: {
            if (web.item && page.parent !== page.hostWindow.parkingItem && web.item.width >= 280) {
                const snapAddress = page.address
                web.item.grabToImage(function(result) {
                    if (page.address === snapAddress) {
                        page.preview = result
                        page.previewAddress = snapAddress
                    }
                }, Qt.size(480, 270))
            }
        }
    }

    SplitView {
        anchors.fill: parent
        orientation: Qt.Vertical
        visible: !page.home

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
                profile: page.incognito ? page.hostWindow.incognitoProfile : page.webProfile
                url: page.address
                backgroundColor: page.ink.canvas
                settings.pluginsEnabled: true
                settings.pdfViewerEnabled: true
                settings.fullScreenSupportEnabled: true
                settings.unknownUrlSchemePolicy: WebEngineSettings.DisallowUnknownUrlSchemes
                devToolsView: devToolsLoader.item

                onLoadingChanged: function(request) {
                    if (request.status === WebEngineView.LoadSucceededStatus) {
                        thumbnailTimer.restart()
                        if (!page.incognito) {
                            page.hostWindow.recordVisit(page.address, page.caption)
                            page.hostWindow.tryAutofillPage(page)
                        }
                    }
                }
                onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
                    if (!message) return
                    if (message.startsWith("__GEZER_CRED__:")) {
                        try {
                            const payload = JSON.parse(message.slice("__GEZER_CRED__:".length))
                            if (!page.incognito)
                                page.hostWindow.handleCapturedCredential(payload)
                        } catch (e) {}
                    } else if (message.startsWith("__GEZER_AVUKATOS__:")) {
                        try {
                            const payload = JSON.parse(message.slice("__GEZER_AVUKATOS__:".length))
                            page.hostWindow.handleAvukatosMessage(page, payload)
                        } catch (e) {}
                    } else if (message.startsWith("__GEZER_UYAP__:")) {
                        try {
                            const payload = JSON.parse(message.slice("__GEZER_UYAP__:".length))
                            page.hostWindow.handleUyapMessage(page, payload)
                        } catch (e) {}
                    }
                }
                onNavigationRequested: function(request) {
                    if (request.isMainFrame && page.hostWindow.interceptUyapNavigation(page, request.url.toString())) {
                        request.action = WebEngineNavigationRequest.IgnoreRequest
                    }
                }
                onRenderProcessTerminated: function(terminationStatus, exitCode) {
                    if (terminationStatus !== WebEngineView.NormalTerminationStatus) {
                        Qt.callLater(function() { if (web.item) web.item.reload() })
                    }
                }
                onPermissionRequested: function(permissionRequest) {
                    page.hostWindow.handlePermissionRequest(permissionRequest)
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
                    pageContextMenu.popup(request.position.x, request.position.y)
                }
                onUrlChanged: {
                    const value = url.toString()
                    if (value.startsWith("https://") || value.startsWith("http://")) {
                        page.address = value
                        if (!page.incognito)
                            page.hostWindow.queueSave()
                    }
                }
                onActiveFocusChanged: {
                    if (activeFocus && (page === page.hostWindow.primary || page === page.hostWindow.secondary))
                        page.hostWindow.active = page
                }
                onNewWindowRequested: function(request) {
                    const background = request.destination === WebEngineNewWindowRequest.InNewBackgroundTab
                    page.hostWindow.addTab("", !background, false, page.incognito).adopt(request)
                }
                onFullScreenRequested: function(request) {
                    request.accept()
                    if (!page.hostWindow.testing) {
                        if (request.toggleOn)
                            page.hostWindow.showFullScreen()
                        else
                            page.hostWindow.showNormal()
                    }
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
            sourceComponent: WebEngineView {
                profile: page.incognito ? page.hostWindow.incognitoProfile : page.webProfile
                backgroundColor: page.ink.canvas
            }
        }
    }

    // Sağ tık bağlam menüsü (Alıntı alma, Not alma, Yan yana aç, DevTools)
    Menu {
        id: pageContextMenu
        property string selectedText: ""
        property string linkUrl: ""

        background: Rectangle {
            implicitWidth: 236
            radius: 12
            color: page.ink.card
            border.color: page.ink.border
        }

        MenuItem {
            visible: pageContextMenu.selectedText !== ""
            height: visible ? implicitHeight : 0
            text: "📝  Alıntı olarak kaydet"
            onTriggered: page.hostWindow.saveQuoteInstant(page.address, page.caption, pageContextMenu.selectedText)
        }
        MenuItem {
            visible: pageContextMenu.selectedText !== ""
            height: visible ? implicitHeight : 0
            text: "✏  Alıntıya not ekle…"
            onTriggered: page.hostWindow.openNoteDialog(page.address, page.caption, pageContextMenu.selectedText)
        }
        MenuItem {
            visible: pageContextMenu.selectedText !== ""
            height: visible ? implicitHeight : 0
            text: "⌕  Gezer'de ara"
            onTriggered: page.hostWindow.addTab(page.hostWindow.resolveDestination(pageContextMenu.selectedText), true, false, page.incognito)
        }
        MenuItem {
            visible: pageContextMenu.selectedText !== ""
            height: visible ? implicitHeight : 0
            text: "📋  Kopyala"
            onTriggered: page.hostWindow.copyText(pageContextMenu.selectedText)
        }
        MenuSeparator {
            visible: pageContextMenu.selectedText !== ""
            height: visible ? implicitHeight : 0
        }

        MenuItem {
            visible: pageContextMenu.linkUrl !== ""
            height: visible ? implicitHeight : 0
            text: "↗  Bağlantıyı yeni sekmede aç"
            onTriggered: page.hostWindow.addTab(pageContextMenu.linkUrl, true, false, page.incognito)
        }
        MenuItem {
            visible: pageContextMenu.linkUrl !== ""
            height: visible ? implicitHeight : 0
            text: "◫  Bağlantıyı yan yana aç"
            onTriggered: page.hostWindow.openUrlInSplit(pageContextMenu.linkUrl, page.incognito)
        }
        MenuItem {
            visible: pageContextMenu.linkUrl !== ""
            height: visible ? implicitHeight : 0
            text: "🔗  Bağlantı adresini kopyala"
            onTriggered: page.hostWindow.copyText(pageContextMenu.linkUrl)
        }
        MenuSeparator {
            visible: pageContextMenu.linkUrl !== ""
            height: visible ? implicitHeight : 0
        }

        MenuItem { text: "←  Geri"; enabled: page.canGoBack; onTriggered: page.goBack() }
        MenuItem { text: "→  İleri"; enabled: page.canGoForward; onTriggered: page.goForward() }
        MenuItem { text: "↻  Yenile"; onTriggered: page.reload() }
        MenuSeparator {}
        MenuItem {
            text: "★  Yer imlerine ekle / kaldır"
            onTriggered: page.hostWindow.toggleActiveBookmark()
        }
        MenuItem {
            text: "🗒  Bu sayfaya not ekle…"
            onTriggered: page.hostWindow.openNoteDialog(page.address, page.caption, "")
        }
        MenuItem {
            text: "📖  Okuma modu"
            onTriggered: page.toggleReaderMode()
        }
        MenuItem {
            text: "📄  PDF olarak kaydet (Ctrl+P)"
            onTriggered: page.hostWindow.saveActivePageAsPdf()
        }
        MenuItem {
            text: "🔎  Sayfada bul (Ctrl+F)"
            onTriggered: page.hostWindow.openFindBar()
        }
        MenuItem {
            text: page.devToolsOpen ? "⚙  Öğeyi incelemeyi kapat (F12)" : "⚙  Öğeyi incele (F12)"
            onTriggered: page.toggleDevTools()
        }
    }

    component PreviewTile: Rectangle {
        id: tile
        property url source
        property string title: ""
        property string site: ""
        color: page.ink.dark ? "#1e1f24" : "#f5f6f8"
        radius: 11
        clip: true
        border.color: page.ink.hairline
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
                color: page.ink.hover
                Label {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 6
                    text: tile.site
                    elide: Text.ElideRight
                    color: page.ink.muted
                    font.pixelSize: 11
                    verticalAlignment: Text.AlignVCenter
                }
            }
            Label {
                Layout.fillWidth: true
                text: tile.title
                color: page.ink.text
                elide: Text.ElideRight
                font.pixelSize: 15
                font.weight: Font.DemiBold
            }
            Repeater {
                model: [1, 0.78, 0.9]
                Rectangle {
                    required property real modelData
                    Layout.preferredWidth: (tile.width - 24) * modelData
                    height: 6
                    radius: 3
                    color: page.ink.hairline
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
        implicitHeight: 248
        hoverEnabled: true
        activeFocusOnTab: actionable
        Accessible.role: actionable ? Accessible.Button : Accessible.Pane
        Accessible.name: heading
        Keys.onReturnPressed: if (actionable) activated()
        Keys.onSpacePressed: if (actionable) activated()
        TapHandler { enabled: card.actionable; onTapped: card.activated() }
        background: Rectangle {
            radius: 18
            color: page.ink.card
            border.color: card.activeFocus || (card.hovered && card.actionable) ? page.ink.accent : page.ink.border
            Behavior on border.color { ColorAnimation { duration: 120 } }
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 16; rightMargin: 16 }
                height: 1
                color: page.ink.sheenTop
            }
        }
        contentItem: ColumnLayout {
            spacing: 14
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: card.heading
                    color: page.ink.text
                    font.pixelSize: 19
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                Label { visible: card.actionable; text: "›"; color: page.ink.muted; font.pixelSize: 23 }
            }
            Loader { sourceComponent: card.body; Layout.fillWidth: true; Layout.fillHeight: true }
        }
    }

    // Ana sayfa (Yeni sekme)
    ScrollView {
        anchors.fill: parent
        visible: page.home
        clip: true
        contentWidth: availableWidth

        ColumnLayout {
            id: homeLayout
            width: Math.min(1080, parent.width - 56)
            x: (parent.width - width) / 2
            spacing: 26

            Item { Layout.preferredHeight: 28 }

            // Cam arama kutusu
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: Math.min(760, homeLayout.width)
                Layout.preferredHeight: 54
                radius: 27
                color: page.ink.card
                border.width: homeSearch.activeFocus ? 1.5 : 1
                border.color: homeSearch.activeFocus ? page.ink.accent : page.ink.border
                Behavior on border.color { ColorAnimation { duration: 120 } }

                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 24; rightMargin: 24 }
                    height: 1
                    color: page.ink.sheenTop
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 18
                    spacing: 10
                    Label { text: "⌕"; color: page.ink.muted; font.pixelSize: 24 }
                    TextField {
                        id: homeSearch
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        color: page.ink.text
                        selectionColor: page.ink.accent
                        selectedTextColor: "#ffffff"
                        placeholderTextColor: page.ink.muted
                        placeholderText: "Ara veya adres yaz…"
                        font.pixelSize: 17
                        selectByMouse: true
                        verticalAlignment: Text.AlignVCenter
                        background: null
                        onAccepted: page.hostWindow.go(page, text)
                    }
                }
            }

            // Hızlı erişim kısayolları
            Flow {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: Math.min(620, homeLayout.width)
                Layout.preferredHeight: childrenRect.height
                spacing: 16

                Repeater {
                    model: page.hostWindow.shortcuts
                    Column {
                        id: shortcutTile
                        required property var modelData
                        required property int index
                        width: 96
                        spacing: 8
                        ControlButton {
                            id: shortcutButton
                            ink: page.ink
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: shortcutTile.modelData.glyph || shortcutTile.modelData.name.charAt(0).toUpperCase()
                            hint: shortcutTile.modelData.name
                            width: 68
                            height: 64
                            textSize: 24
                            radius: 16
                            background: Rectangle {
                                radius: 16
                                color: shortcutButton.hovered ? page.ink.tabActive : page.ink.card
                                border.color: shortcutButton.hovered ? page.ink.accent : page.ink.border
                                Behavior on border.color { ColorAnimation { duration: 120 } }
                                Rectangle {
                                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 10; rightMargin: 10 }
                                    height: 1
                                    color: page.ink.sheenTop
                                }
                            }
                            onClicked: page.hostWindow.go(page, shortcutTile.modelData.address)
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                enabled: shortcutTile.index >= page.hostWindow.defaultShortcuts.length
                                onTapped: removeShortcutMenu.popup()
                            }
                            Menu {
                                id: removeShortcutMenu
                                MenuItem {
                                    text: "Kısayolu kaldır"
                                    onTriggered: page.hostWindow.removeCustomShortcut(shortcutTile.modelData.address)
                                }
                            }
                        }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width - 4
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: shortcutTile.modelData.name
                            color: page.ink.text
                            font.pixelSize: 14
                            font.weight: Font.Medium
                        }
                    }
                }

                Column {
                    width: 96
                    spacing: 8
                    visible: page.hostWindow.customShortcuts.length < 12
                    ControlButton {
                        ink: page.ink
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 68
                        height: 64
                        text: "+"
                        textSize: 26
                        radius: 16
                        hint: "Kısayol ekle"
                        background: Rectangle {
                            radius: 16
                            color: parent.hovered ? page.ink.tabActive : page.ink.card
                            border.color: parent.hovered ? page.ink.accent : page.ink.border
                        }
                        onClicked: page.hostWindow.openShortcutDialog()
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Ekle"
                        color: page.ink.muted
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                }
            }

            Item { Layout.preferredHeight: 4 }

            GridLayout {
                id: homeCards
                columns: width >= 610 ? 2 : 1
                columnSpacing: 18
                rowSpacing: 14
                Layout.fillWidth: true
                readonly property var last: page.hostWindow.tabs.find(entry => entry !== page && entry.address) || null
                readonly property var space: page.hostWindow.workspaces[0] || null

                HomeCard {
                    Layout.fillWidth: true
                    heading: "Kaldığın yerden"
                    actionable: !!homeCards.last
                    onActivated: page.hostWindow.selectPage(homeCards.last)
                    body: RowLayout {
                        spacing: 13
                        PreviewTile {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 230
                            source: homeCards.last ? homeCards.last.previewUrl : ""
                            title: homeCards.last ? page.hostWindow.labelFor(homeCards.last.address) : "Yeni sekme"
                            site: homeCards.last ? page.hostWindow.siteFor(homeCards.last.address) : "Ara veya adres yaz"
                        }
                        ColumnLayout {
                            Layout.preferredWidth: 140
                            Layout.fillWidth: true
                            spacing: 5
                            Label {
                                Layout.fillWidth: true
                                text: homeCards.last ? page.hostWindow.labelFor(homeCards.last.address) : "Açık sayfalar"
                                color: page.ink.text
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Label {
                                Layout.fillWidth: true
                                text: homeCards.last ? page.hostWindow.siteFor(homeCards.last.address) : "Bir sayfa açınca burada görünür."
                                color: page.ink.muted
                                wrapMode: Text.WordWrap
                                font.pixelSize: 13
                            }
                        }
                    }
                }

                HomeCard {
                    Layout.fillWidth: true
                    heading: "Çalışma alanları"
                    actionable: homeCards.space !== null || page.hostWindow.secondary === null
                    onActivated: {
                        if (homeCards.space)
                            page.hostWindow.openWorkspace(homeCards.space)
                        else if (!page.hostWindow.secondary)
                            page.hostWindow.toggleSplit()
                    }
                    body: RowLayout {
                        spacing: 13
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 230
                            spacing: 6
                            PreviewTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                source: homeCards.space ? page.hostWindow.previewFor(homeCards.space.left) : ""
                                title: homeCards.space ? page.hostWindow.labelFor(homeCards.space.left) : "Sol bölme"
                                site: homeCards.space ? page.hostWindow.siteFor(homeCards.space.left) : ""
                            }
                            PreviewTile {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                source: homeCards.space ? page.hostWindow.previewFor(homeCards.space.right) : ""
                                title: homeCards.space ? page.hostWindow.labelFor(homeCards.space.right) : "Sağ bölme"
                                site: homeCards.space ? page.hostWindow.siteFor(homeCards.space.right) : ""
                            }
                        }
                        ColumnLayout {
                            Layout.preferredWidth: 140
                            Layout.fillWidth: true
                            spacing: 5
                            Label {
                                Layout.fillWidth: true
                                text: homeCards.space ? homeCards.space.name : "Yan yana aç"
                                color: page.ink.text
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Label {
                                Layout.fillWidth: true
                                text: homeCards.space ? "Kayıtlı iki sekme" : "İki sayfayı tek alanda kaydet."
                                color: page.ink.muted
                                wrapMode: Text.WordWrap
                                font.pixelSize: 13
                            }
                        }
                    }
                }
            }

            Item { Layout.preferredHeight: 28 }
        }
    }
}
