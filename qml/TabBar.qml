import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Item {
    id: root
    required property var ink
    required property var tabs
    required property var activePage
    property bool showPreviews: true
    property var primaryPage: null
    // Eşleşmiş öteki cihazlar: [{id, name, platform}]
    property var devices: []
    property var secondaryPage: null
    property bool canReopenClosed: false
    property url logoUrl

    signal selectRequested(var page)
    signal closeRequested(var page)
    signal newTabRequested()
    signal togglePinRequested(var page)
    signal duplicateRequested(var page)
    signal closeOthersRequested(var page)
    signal reopenClosedRequested()
    signal splitWithRequested(var page)
    signal sendToDeviceRequested(var page, string deviceId)
    signal reorderRequested(int fromIndex, int toIndex)
    signal dragSplitChanged(var page, bool active, real globalX)
    signal dragSplitDropped(var page, real globalX)
    signal startWindowMove()
    signal toggleMaximized()

    implicitHeight: 46

    readonly property int pinnedCount: {
        let count = 0
        for (const t of tabs) if (t && t.pinned) count++
        return count
    }
    readonly property int normalCount: Math.max(0, tabs.length - pinnedCount)
    readonly property int pinnedWidth: 40
    readonly property int tabHeight: 34
    readonly property int tabGap: 5
    readonly property int addBtnWidth: 34
    readonly property real normalTabWidth: {
        const usedByPinned = pinnedCount * (pinnedWidth + tabGap)
        const available = Math.max(120, tabViewport.width - usedByPinned - addBtnWidth - 14)
        if (normalCount <= 0) return 188
        return Math.max(112, Math.min(192, Math.floor(available / normalCount) - tabGap))
    }

    property var hoveredPage: null
    property real hoveredX: 0

    onShowPreviewsChanged: if (!showPreviews) previewPopup.close()

    Timer {
        id: previewShowTimer
        interval: 420
        onTriggered: {
            if (root.showPreviews && root.hoveredPage && !root.hoveredPage.authTab) {
                root.hoveredPage.capturePreview()
                previewPopup.targetPage = root.hoveredPage
                previewPopup.open()
            }
        }
    }

    Timer {
        id: previewHideTimer
        interval: 120
        onTriggered: {
            if (!root.hoveredPage)
                previewPopup.close()
        }
    }

    function siteOf(address) {
        if (!address) return "Yeni sekme"
        return address.replace(/^https?:\/\//, "").split("/")[0].replace(/^www\./, "")
    }

    readonly property real tabsWidth: pinnedCount * (pinnedWidth + tabGap) + normalCount * (normalTabWidth + tabGap)

    function revealActive() {
        const idx = tabs.indexOf(activePage)
        if (idx >= 0)
            tabViewport.positionViewAtIndex(idx, ListView.Contain)
    }
    onActivePageChanged: Qt.callLater(revealActive)
    onTabsChanged: Qt.callLater(revealActive)

    // Sanallaştırılmış sekme şeridi: yüzlerce sekmede yalnızca görünen sekmeler çizilir.
    ListView {
        id: tabViewport
        anchors.fill: parent
        orientation: ListView.Horizontal
        clip: true
        spacing: root.tabGap
        cacheBuffer: 320
        interactive: contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        model: root.tabs

        WheelHandler {
            enabled: tabViewport.interactive
            onWheel: function(event) {
                const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
                const maxX = Math.max(0, tabViewport.contentWidth - tabViewport.width)
                tabViewport.contentX = Math.max(0, Math.min(maxX, tabViewport.contentX - delta * 0.6))
            }
        }

        footer: Item {
            width: Math.max(root.addBtnWidth + 10, tabViewport.width - root.tabsWidth)
            height: tabViewport.height

            // Boş alanda pencere sürükleme & çift tıkla büyütme
            TapHandler {
                acceptedButtons: Qt.LeftButton
                onDoubleTapped: root.toggleMaximized()
            }
            DragHandler {
                target: null
                acceptedButtons: Qt.LeftButton
                onActiveChanged: if (active) root.startWindowMove()
            }

            ControlButton {
                ink: root.ink
                iconName: "plus"
                iconSize: 18
                hint: "Yeni sekme (Ctrl+T)"
                x: 2
                width: root.addBtnWidth
                height: root.tabHeight
                anchors.verticalCenter: parent.verticalCenter
                background: Rectangle {
                    radius: 9
                    color: parent.down ? root.ink.pressed : parent.hovered ? root.ink.tabHover : root.ink.tabIdle
                    border.color: root.ink.tabIdleBorder
                }
                onClicked: root.newTabRequested()
            }
        }

                delegate: Item {
                    id: tabItem
                    required property var modelData
                    required property int index

                    readonly property bool isActive: root.activePage === modelData
                    readonly property bool isSplitPeer: (root.primaryPage === modelData || root.secondaryPage === modelData) && !isActive
                    readonly property bool isPinned: !!(modelData && modelData.pinned)
                    readonly property bool isIncognito: !!(modelData && modelData.incognito)
                    readonly property bool isLoading: !!(modelData && modelData.loading)
                    readonly property bool isAudible: !!(modelData && (modelData.recentlyAudible || modelData.audioMuted))

                    width: isPinned ? root.pinnedWidth : root.normalTabWidth
                    height: root.tabHeight
                    y: Math.round((tabViewport.height - height) / 2)
                    Accessible.role: Accessible.PageTab
                    Accessible.name: modelData ? modelData.caption : "Yeni sekme"

                    Rectangle {
                        anchors.fill: parent
                        radius: 9
                        color: tabItem.isActive ? root.ink.tabActive :
                               tabMouse.containsMouse ? root.ink.tabHover :
                               tabItem.isSplitPeer ? root.ink.accentSoft :
                               tabItem.isIncognito ? root.ink.privateTab : root.ink.tabIdle
                        border.width: 1
                        border.color: tabItem.isActive ? (tabItem.isIncognito ? root.ink.incognito : root.ink.tabActiveBorder) :
                                      tabItem.isSplitPeer ? root.ink.accentSoft : root.ink.tabIdleBorder
                    }

                    // Sabit sekme minik göstergesi
                    Rectangle {
                        visible: tabItem.isPinned && !tabItem.isActive
                        anchors { right: parent.right; top: parent.top; topMargin: 7; rightMargin: 5 }
                        width: 4
                        height: 4
                        radius: 2
                        color: root.ink.accent
                    }

                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        property real pressX: 0
                        property bool dragged: false
                        property bool splitDragging: false

                        onEntered: {
                            root.hoveredPage = tabItem.modelData
                            const pt = tabItem.mapToItem(root, tabItem.width / 2, tabItem.height)
                            root.hoveredX = pt.x
                            previewHideTimer.stop()
                            if (previewPopup.opened) {
                                if (tabItem.modelData.authTab) previewPopup.close()
                                else {
                                    previewPopup.targetPage = tabItem.modelData
                                    tabItem.modelData.capturePreview()
                                }
                            } else if (root.showPreviews) {
                                previewShowTimer.restart()
                            }
                        }
                        onExited: {
                            if (root.hoveredPage === tabItem.modelData)
                                root.hoveredPage = null
                            previewShowTimer.stop()
                            previewHideTimer.restart()
                        }
                        onPressed: function(mouse) {
                            previewShowTimer.stop()
                            previewPopup.close()
                            if (mouse.button === Qt.LeftButton) {
                                pressX = mouse.x
                                dragged = false
                                splitDragging = false
                                root.selectRequested(tabItem.modelData)
                            } else if (mouse.button === Qt.MiddleButton) {
                                if (!tabItem.isPinned)
                                    root.closeRequested(tabItem.modelData)
                            } else if (mouse.button === Qt.RightButton) {
                                tabMenu.popup()
                            }
                        }
                        onPositionChanged: function(mouse) {
                            if (!(mouse.buttons & Qt.LeftButton)) return
                            if (mouse.y > tabItem.height + 24) {
                                splitDragging = true
                                const pt = tabItem.mapToItem(null, mouse.x, mouse.y)
                                root.dragSplitChanged(tabItem.modelData, true, pt.x)
                                return
                            } else if (splitDragging) {
                                splitDragging = false
                                root.dragSplitChanged(null, false, 0)
                            }
                            const dx = mouse.x - pressX
                            if (Math.abs(dx) > 28) {
                                const dir = dx > 0 ? 1 : -1
                                const targetIdx = tabItem.index + dir
                                if (targetIdx >= 0 && targetIdx < root.tabs.length) {
                                    const neighbor = root.tabs[targetIdx]
                                    if (neighbor && neighbor.pinned === tabItem.isPinned) {
                                        dragged = true
                                        root.reorderRequested(tabItem.index, targetIdx)
                                    }
                                }
                            }
                        }
                        onReleased: function(mouse) {
                            if (splitDragging) {
                                const pt = tabItem.mapToItem(null, mouse.x, mouse.y)
                                splitDragging = false
                                root.dragSplitDropped(tabItem.modelData, pt.x)
                            }
                        }
                        onCanceled: {
                            if (splitDragging) {
                                splitDragging = false
                                root.dragSplitChanged(null, false, 0)
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: tabItem.isPinned ? 0 : 11
                        anchors.rightMargin: tabItem.isPinned ? 0 : 7
                        spacing: 7

                        // Favicon / yükleme halkası / gizli ikonu
                        Item {
                            Layout.preferredWidth: 18
                            Layout.preferredHeight: 18
                            Layout.alignment: tabItem.isPinned ? Qt.AlignCenter : Qt.AlignVCenter
                            Layout.fillWidth: tabItem.isPinned

                            Canvas {
                                id: spinner
                                anchors.centerIn: parent
                                width: 15
                                height: 15
                                visible: tabItem.isLoading
                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)
                                    ctx.lineWidth = 2
                                    ctx.strokeStyle = root.ink.accent
                                    ctx.lineCap = "round"
                                    ctx.beginPath()
                                    ctx.arc(7.5, 7.5, 5.5, 0, Math.PI * 1.35)
                                    ctx.stroke()
                                }
                                RotationAnimation on rotation {
                                    from: 0; to: 360
                                    duration: 850
                                    loops: Animation.Infinite
                                    running: spinner.visible
                                }
                            }

                            Image {
                                id: favicon
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                visible: !tabItem.isLoading && !tabItem.isIncognito && status === Image.Ready
                                source: tabItem.modelData ? (tabItem.modelData.home ? root.logoUrl : tabItem.modelData.iconUrl) : ""
                                sourceSize: Qt.size(24, 24)
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }

                            Icon {
                                anchors.centerIn: parent
                                visible: !tabItem.isLoading && (tabItem.isIncognito || !favicon.visible)
                                name: tabItem.isIncognito ? "incognito" : "globe"
                                size: 17
                                color: tabItem.isIncognito ? root.ink.incognito : root.ink.muted
                            }
                        }

                        Label {
                            visible: !tabItem.isPinned
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignVCenter
                            text: tabItem.modelData ? (tabItem.modelData.caption === tabItem.modelData.address
                                                       ? root.siteOf(tabItem.modelData.address) : tabItem.modelData.caption)
                                                   : "Yeni sekme"
                            color: tabItem.isActive ? root.ink.text : root.ink.muted
                            font.pixelSize: 13
                            font.weight: tabItem.isActive ? Font.DemiBold : Font.Medium
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                        }

                        // Ses / sessize al
                        Button {
                            visible: tabItem.isAudible && !tabItem.isPinned
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            flat: true
                            hoverEnabled: true
                            padding: 0
                            contentItem: Icon {
                                anchors.centerIn: parent
                                name: tabItem.modelData && tabItem.modelData.audioMuted ? "mute" : "volume"
                                size: 13
                                color: root.ink.accent
                            }
                            background: Rectangle {
                                radius: 6
                                color: parent.hovered ? root.ink.hover : "transparent"
                            }
                            onClicked: if (tabItem.modelData) tabItem.modelData.toggleMute()
                        }

                        // Kapat düğmesi (ince SVG X)
                        Button {
                            visible: !tabItem.isPinned
                            opacity: (tabItem.isActive || tabMouse.containsMouse || hovered || visualFocus) ? 1.0 : 0.0
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            flat: true
                            hoverEnabled: true
                            padding: 0
                            Behavior on opacity { NumberAnimation { duration: 90 } }
                            contentItem: Item {
                                Icon {
                                    anchors.centerIn: parent
                                    name: "close"
                                    size: 15
                                    color: tabItem.isActive ? root.ink.text : root.ink.muted
                                }
                            }
                            background: Rectangle {
                                radius: 6
                                color: parent.hovered ? root.ink.hover : "transparent"
                            }
                            ToolTip.visible: hovered
                            ToolTip.text: "Sekmeyi kapat (Ctrl+W)"
                            onClicked: root.closeRequested(tabItem.modelData)
                        }
                    }

                    Menu {
                        id: tabMenu
                        background: Rectangle {
                            implicitWidth: 210
                            radius: 12
                            color: root.ink.card
                            border.color: root.ink.border
                        }
                        MenuItem {
                            text: tabItem.isPinned ? "Sabitlemeyi kaldır" : "Sekmeyi sabitle"
                            onTriggered: root.togglePinRequested(tabItem.modelData)
                        }
                        MenuItem {
                            text: tabItem.modelData && tabItem.modelData.audioMuted ? "Sesi aç" : "Sekmeyi sessize al"
                            enabled: !!(tabItem.modelData && !tabItem.modelData.home)
                            onTriggered: if (tabItem.modelData) tabItem.modelData.toggleMute()
                        }
                        MenuItem {
                            text: "Yenile"
                            enabled: !!(tabItem.modelData && !tabItem.modelData.home)
                            onTriggered: if (tabItem.modelData) tabItem.modelData.reload()
                        }
                        MenuItem {
                            text: "Sekmeyi çoğalt"
                            onTriggered: root.duplicateRequested(tabItem.modelData)
                        }
                        MenuItem {
                            text: "Yan yana aç"
                            enabled: tabItem.modelData !== root.primaryPage
                            onTriggered: root.splitWithRequested(tabItem.modelData)
                        }
                        Menu {
                            id: sendMenu
                            title: "Cihazda aç"
                            enabled: root.devices.length > 0 && !!(tabItem.modelData && !tabItem.modelData.home && !tabItem.modelData.incognito)
                            background: Rectangle {
                                implicitWidth: 200
                                radius: 12
                                color: root.ink.card
                                border.color: root.ink.border
                            }
                            Instantiator {
                                model: root.devices
                                delegate: MenuItem {
                                    required property var modelData
                                    text: (modelData.platform === "android" ? "📱  " : "💻  ") + modelData.name
                                    onTriggered: root.sendToDeviceRequested(tabItem.modelData, modelData.id)
                                }
                                onObjectAdded: (index, object) => sendMenu.insertItem(index, object)
                                onObjectRemoved: (index, object) => sendMenu.removeItem(object)
                            }
                        }
                        MenuSeparator {}
                        MenuItem {
                            text: "Kapatılan sekmeyi geri aç"
                            enabled: root.canReopenClosed
                            onTriggered: root.reopenClosedRequested()
                        }
                        MenuItem {
                            text: "Diğer sekmeleri kapat"
                            enabled: root.tabs.length > 1
                            onTriggered: root.closeOthersRequested(tabItem.modelData)
                        }
                        MenuItem {
                            text: "Sekmeyi kapat"
                            enabled: !tabItem.isPinned
                            onTriggered: root.closeRequested(tabItem.modelData)
                        }
                    }
                }
    }

    // Sekme önizlemesi
    Popup {
        id: previewPopup
        property var targetPage: null
        x: Math.max(8, Math.min(root.width - width - 8, root.hoveredX - width / 2))
        y: root.height + 6
        width: 318
        padding: 10
        closePolicy: Popup.NoAutoClose
        opacity: opened ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 110 } }

        background: Rectangle {
            radius: 14
            color: root.ink.card
            border.color: root.ink.border
        }

        contentItem: ColumnLayout {
            spacing: 6
            Label {
                Layout.fillWidth: true
                text: previewPopup.targetPage ? previewPopup.targetPage.caption : ""
                color: root.ink.text
                font.pixelSize: 13
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Label {
                Layout.fillWidth: true
                text: previewPopup.targetPage ? root.siteOf(previewPopup.targetPage.address) : ""
                color: root.ink.muted
                font.pixelSize: 11
                elide: Text.ElideRight
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 166
                radius: 9
                clip: true
                color: root.ink.canvas
                border.color: root.ink.hairline
                visible: !!(previewPopup.targetPage && !previewPopup.targetPage.home)

                Image {
                    anchors.fill: parent
                    source: previewPopup.targetPage ? previewPopup.targetPage.previewUrl : ""
                    visible: status === Image.Ready
                    fillMode: Image.PreserveAspectCrop
                    verticalAlignment: Image.AlignTop
                    smooth: true
                }
                Label {
                    anchors.centerIn: parent
                    visible: !(previewPopup.targetPage && previewPopup.targetPage.previewUrl.toString() !== "")
                    text: previewPopup.targetPage && previewPopup.targetPage.loading ? "Sayfa yükleniyor…" : "Önizleme yok"
                    color: root.ink.muted
                    font.pixelSize: 12
                }
            }
        }
    }
}
