import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Item {
    id: root
    required property var ink
    required property var tabs
    required property var activePage
    property var primaryPage: null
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
    signal reorderRequested(int fromIndex, int toIndex)
    signal dragSplitChanged(var page, bool active, real globalX)
    signal dragSplitDropped(var page, real globalX)
    signal startWindowMove()
    signal toggleMaximized()

    implicitHeight: 40

    readonly property int pinnedCount: {
        let count = 0
        for (const t of tabs) if (t && t.pinned) count++
        return count
    }
    readonly property int normalCount: Math.max(0, tabs.length - pinnedCount)
    readonly property int pinnedWidth: 44
    readonly property int addBtnWidth: 34
    readonly property real normalTabWidth: {
        const usedByPinned = pinnedCount * (pinnedWidth + 4)
        const available = Math.max(120, tabViewport.width - usedByPinned - addBtnWidth - 16)
        if (normalCount <= 0) return 210
        return Math.max(118, Math.min(224, Math.floor((available - (normalCount * 4)) / normalCount)))
    }

    property var hoveredPage: null
    property real hoveredX: 0

    Timer {
        id: previewShowTimer
        interval: 420
        onTriggered: {
            if (root.hoveredPage && root.hoveredPage !== root.activePage) {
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

    Flickable {
        id: tabViewport
        anchors.fill: parent
        clip: true
        contentWidth: Math.max(width, tabRow.implicitWidth + 10)
        contentHeight: height
        interactive: tabRow.implicitWidth > width
        boundsBehavior: Flickable.StopAtBounds

        // Fare tekerleği ile yatay sekme kaydırma
        WheelHandler {
            enabled: tabViewport.interactive
            onWheel: function(event) {
                const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
                const maxX = Math.max(0, tabViewport.contentWidth - tabViewport.width)
                tabViewport.contentX = Math.max(0, Math.min(maxX, tabViewport.contentX - delta * 0.6))
            }
        }

        // Sekmelerin sağındaki boş alanda pencere sürükleme / çift tıkla büyütme
        Item {
            x: tabRow.implicitWidth
            width: Math.max(0, tabViewport.width - x)
            height: tabViewport.height
            TapHandler {
                acceptedButtons: Qt.LeftButton
                onDoubleTapped: root.toggleMaximized()
            }
            DragHandler {
                target: null
                acceptedButtons: Qt.LeftButton
                onActiveChanged: if (active) root.startWindowMove()
            }
        }

        Row {
            id: tabRow
            height: parent.height
            spacing: 4

            Repeater {
                model: root.tabs
                delegate: Rectangle {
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
                    height: 36
                    anchors.verticalCenter: parent.verticalCenter
                    radius: 10
                    color: isActive ? root.ink.tabActive :
                           tabMouse.containsMouse ? root.ink.tabHover :
                           root.ink.tabIdle
                    border.width: 1
                    border.color: isActive ? root.ink.border :
                                  isSplitPeer ? root.ink.accent :
                                  tabMouse.containsMouse ? root.ink.hairline : "transparent"

                    Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 110 } }

                    // Aktif sekme üst cam parıltısı + ince vurgu çizgisi
                    Rectangle {
                        visible: tabItem.isActive
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 10; rightMargin: 10 }
                        height: 2
                        radius: 1
                        color: tabItem.isIncognito ? "#9333ea" : root.ink.accent
                    }

                    // Sabit sekme minik pin noktası
                    Rectangle {
                        visible: tabItem.isPinned && !tabItem.isActive
                        anchors { right: parent.right; top: parent.top; margins: 5 }
                        width: 5
                        height: 5
                        radius: 2.5
                        color: root.ink.muted
                        opacity: 0.7
                    }

                    // Sol tık (seç + sürükle-sırala), Orta tık (kapat), Sağ tık (menü)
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
                            if (previewPopup.opened && tabItem.modelData !== root.activePage) {
                                previewPopup.targetPage = tabItem.modelData
                            } else {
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
                            // Aşağı sayfa alanına sürüklenirse yan yana bırakma bölgesini aç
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
                        anchors.leftMargin: tabItem.isPinned ? 0 : 9
                        anchors.rightMargin: tabItem.isPinned ? 0 : 5
                        spacing: 6

                        // Favicon veya yükleme göstergesi
                        Item {
                            Layout.preferredWidth: 18
                            Layout.preferredHeight: 18
                            Layout.alignment: tabItem.isPinned ? Qt.AlignCenter : Qt.AlignVCenter
                            Layout.fillWidth: tabItem.isPinned

                            // Yükleniyor animasyonu
                            Canvas {
                                id: spinner
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                visible: tabItem.isLoading
                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)
                                    ctx.lineWidth = 2
                                    ctx.strokeStyle = root.ink.accent
                                    ctx.lineCap = "round"
                                    ctx.beginPath()
                                    ctx.arc(8, 8, 6, 0, Math.PI * 1.35)
                                    ctx.stroke()
                                }
                                RotationAnimation on rotation {
                                    from: 0; to: 360
                                    duration: 850
                                    loops: Animation.Infinite
                                    running: spinner.visible
                                }
                            }

                            // Site favicon'u
                            Image {
                                id: favicon
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                visible: !tabItem.isLoading && status === Image.Ready
                                source: tabItem.modelData ? (tabItem.modelData.home ? root.logoUrl : tabItem.modelData.iconUrl) : ""
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                            }

                            // Gizli sekme veya fallback harf rozeti
                            Rectangle {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                radius: 4
                                visible: !tabItem.isLoading && (tabItem.isIncognito || !favicon.visible)
                                color: tabItem.isIncognito ? "#339333ea" : root.ink.hover
                                Label {
                                    anchors.centerIn: parent
                                    text: tabItem.isIncognito ? "🕵" :
                                          (tabItem.modelData && tabItem.modelData.caption
                                           ? tabItem.modelData.caption.charAt(0).toUpperCase() : "◎")
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: tabItem.isIncognito ? "#c084fc" : root.ink.muted
                                }
                            }
                        }

                        // Sekme başlığı (sabitlemede gizli)
                        Label {
                            visible: !tabItem.isPinned
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: tabItem.modelData ? tabItem.modelData.caption : "Yeni sekme"
                            color: tabItem.isActive ? root.ink.text : root.ink.muted
                            font.pixelSize: 13
                            font.weight: tabItem.isActive ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                        }

                        // Ses çalıyor / sessize al butonu
                        Button {
                            visible: tabItem.isAudible && !tabItem.isPinned
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            flat: true
                            hoverEnabled: true
                            padding: 0
                            contentItem: Label {
                                text: tabItem.modelData && tabItem.modelData.audioMuted ? "🔇" : "🔊"
                                font.pixelSize: 11
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                radius: 6
                                color: parent.hovered ? root.ink.hover : "transparent"
                            }
                            ToolTip.visible: hovered
                            ToolTip.text: tabItem.modelData && tabItem.modelData.audioMuted ? "Sesi aç" : "Sekmeyi sessize al"
                            onClicked: if (tabItem.modelData) tabItem.modelData.toggleMute()
                        }

                        // Kapat düğmesi (aktifte veya hover'da belirgin)
                        Button {
                            visible: !tabItem.isPinned
                            opacity: (tabItem.isActive || tabMouse.containsMouse || hovered) ? 1.0 : 0.0
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            flat: true
                            hoverEnabled: true
                            padding: 0
                            Behavior on opacity { NumberAnimation { duration: 100 } }
                            contentItem: Label {
                                text: "×"
                                font.pixelSize: 15
                                color: parent.hovered ? root.ink.text : root.ink.muted
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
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

                    // Sağ tık sekme bağlam menüsü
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

            // Yeni sekme (+) düğmesi
            ControlButton {
                ink: root.ink
                text: "+"
                textSize: 19
                hint: "Yeni sekme (Ctrl+T)"
                width: root.addBtnWidth
                height: 34
                anchors.verticalCenter: parent.verticalCenter
                onClicked: root.newTabRequested()
            }
        }
    }

    // Opera tarzı canlı sekme önizleme kartı
    Popup {
        id: previewPopup
        property var targetPage: null
        x: Math.max(8, Math.min(root.width - width - 8, root.hoveredX - width / 2))
        y: root.height + 6
        width: 268
        padding: 10
        closePolicy: Popup.NoAutoClose
        opacity: opened ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 120 } }

        background: Rectangle {
            radius: 14
            color: root.ink.card
            border.color: root.ink.border
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 12; rightMargin: 12 }
                height: 1
                color: root.ink.sheenTop
            }
        }

        contentItem: ColumnLayout {
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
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
                    visible: !!(previewPopup.targetPage && previewPopup.targetPage.pinned)
                    text: "📌"
                    font.pixelSize: 11
                }
            }
            Label {
                Layout.fillWidth: true
                text: previewPopup.targetPage ? root.siteOf(previewPopup.targetPage.address) : ""
                color: root.ink.muted
                font.pixelSize: 12
                elide: Text.ElideRight
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 138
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
                    text: "Önizleme hazırlanıyor…"
                    color: root.ink.muted
                    font.pixelSize: 12
                }
            }
        }
    }
}
