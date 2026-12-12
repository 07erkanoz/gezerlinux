import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtWebEngine

RowLayout {
    id: bar
    required property var ink
    required property var activePage
    property bool splitActive: false
    property int activeDownloadCount: 0
    property real downloadProgress: 0
    property int savedCredCount: 0
    property var loadedExtensions: []
    property bool bookmarked: false
    property var suggestions: []

    signal backRequested()
    signal forwardRequested()
    signal reloadRequested()
    signal navigateRequested(string input)
    signal splitToggled()
    signal downloadsRequested()
    signal vaultRequested()
    signal bookmarkToggled()
    signal incognitoRequested()
    signal zoomResetRequested()
    signal queryEdited(string text)
    signal extensionClicked(var ext)
    signal siteControlsRequested()
    signal readerModeRequested()

    spacing: 5

    function focusAddress() {
        addressField.forceActiveFocus()
        addressField.selectAll()
    }

    readonly property bool isHttps: !!(activePage && activePage.address && activePage.address.startsWith("https://"))
    readonly property bool isHttp: !!(activePage && activePage.address && activePage.address.startsWith("http://"))
    readonly property bool isLoading: !!(activePage && activePage.loading)
    readonly property int progress: activePage ? activePage.loadProgress : 0

    ControlButton {
        ink: bar.ink
        text: "←"
        hint: "Geri (Alt+Sol)"
        enabled: !!(bar.activePage && bar.activePage.canGoBack)
        onClicked: bar.backRequested()
    }
    ControlButton {
        ink: bar.ink
        text: "→"
        hint: "İleri (Alt+Sağ)"
        enabled: !!(bar.activePage && bar.activePage.canGoForward)
        onClicked: bar.forwardRequested()
    }
    ControlButton {
        ink: bar.ink
        text: bar.isLoading ? "✕" : "↻"
        hint: bar.isLoading ? "Durdur (Esc)" : "Yenile (Ctrl+R)"
        enabled: !!(bar.activePage && !bar.activePage.home)
        onClicked: bar.reloadRequested()
    }

    Rectangle {
        id: omnibox
        Layout.fillWidth: true
        Layout.preferredHeight: 38
        radius: 19
        color: bar.ink.inputBg
        border.width: addressField.activeFocus ? 1.5 : 1
        border.color: addressField.activeFocus ? bar.ink.accent : bar.ink.border
        clip: true

        Behavior on border.color { ColorAnimation { duration: 120 } }

        // İnce üst cam parlaklığı
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 16; rightMargin: 16 }
            height: 1
            color: bar.ink.sheenTop
            opacity: 0.7
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 8

            // Güvenlik / HTTPS + Site Denetimi düğmesi
            Rectangle {
                visible: bar.isHttps || bar.isHttp
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 12
                color: secMouse.containsMouse ? bar.ink.hover :
                       bar.isHttps ? Qt.rgba(bar.ink.secure.r, bar.ink.secure.g, bar.ink.secure.b, 0.14) :
                                     Qt.rgba(bar.ink.danger.r, bar.ink.danger.g, bar.ink.danger.b, 0.14)
                Label {
                    anchors.centerIn: parent
                    text: bar.isHttps ? "🔒" : "⚠"
                    font.pixelSize: 11
                    color: bar.isHttps ? bar.ink.secure : bar.ink.danger
                }
                MouseArea {
                    id: secMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.siteControlsRequested()
                }
                ToolTip.visible: secMouse.containsMouse
                ToolTip.text: (bar.isHttps ? "Güvenli (HTTPS)" : "Güvensiz (HTTP)") + " — Site denetimi & izinler"
            }

            Label {
                visible: !bar.isHttps && !bar.isHttp
                text: "⌕"
                color: bar.ink.muted
                font.pixelSize: 18
            }

            TextField {
                id: addressField
                Layout.fillWidth: true
                Layout.fillHeight: true
                text: bar.activePage ? bar.activePage.address : ""
                color: bar.ink.text
                selectionColor: bar.ink.accent
                selectedTextColor: "#ffffff"
                selectByMouse: true
                placeholderText: "Ara veya web adresi yaz…"
                placeholderTextColor: bar.ink.muted
                font.pixelSize: 14
                verticalAlignment: Text.AlignVCenter
                leftPadding: 0
                rightPadding: 4
                background: null
                onAccepted: {
                    suggestPopup.close()
                    bar.navigateRequested(text)
                    focus = false
                }
                onTextEdited: {
                    bar.queryEdited(text)
                    if (text.trim().length > 0 && bar.suggestions.length > 0)
                        suggestPopup.open()
                    else
                        suggestPopup.close()
                }
                onActiveFocusChanged: {
                    if (activeFocus)
                        selectAll()
                    else
                        suggestPopup.close()
                }
            }

            // Zoom göstergesi (%100 dışındaysa)
            Button {
                visible: !!(bar.activePage && !bar.activePage.home && Math.abs(bar.activePage.zoomFactor - 1.0) > 0.01)
                flat: true
                padding: 4
                Layout.preferredHeight: 24
                contentItem: Label {
                    text: bar.activePage ? (Math.round(bar.activePage.zoomFactor * 100) + "%") : "100%"
                    font.pixelSize: 11
                    color: bar.ink.accent
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle { radius: 8; color: bar.ink.accentSoft }
                ToolTip.visible: hovered
                ToolTip.text: "Yakınlaştırmayı sıfırla (Ctrl+0)"
                onClicked: bar.zoomResetRequested()
            }

            // Okuma modu düğmesi
            Button {
                visible: !!(bar.activePage && !bar.activePage.home && bar.activePage.address !== "")
                flat: true
                hoverEnabled: true
                padding: 0
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                contentItem: Label {
                    text: "📖"
                    font.pixelSize: 14
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: 8
                    color: parent.hovered ? bar.ink.hover : "transparent"
                }
                ToolTip.visible: hovered
                ToolTip.text: "Okuma modu"
                onClicked: bar.readerModeRequested()
            }

            // Yer imi yıldızı
            Button {
                visible: !!(bar.activePage && !bar.activePage.home && bar.activePage.address !== "")
                flat: true
                hoverEnabled: true
                padding: 0
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                contentItem: Label {
                    text: bar.bookmarked ? "★" : "☆"
                    font.pixelSize: 16
                    color: bar.bookmarked ? "#eab308" : bar.ink.muted
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: 8
                    color: parent.hovered ? bar.ink.hover : "transparent"
                }
                ToolTip.visible: hovered
                ToolTip.text: bar.bookmarked ? "Yer imlerinden kaldır (Ctrl+D)" : "Yer imlerine ekle (Ctrl+D)"
                onClicked: bar.bookmarkToggled()
            }
        }

        // Akıllı adres önerileri açılır listesi
        Popup {
            id: suggestPopup
            y: omnibox.height + 4
            width: omnibox.width
            padding: 6
            visible: false
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
            background: Rectangle {
                radius: 14
                color: bar.ink.card
                border.color: bar.ink.border
            }
            contentItem: ColumnLayout {
                spacing: 2
                Repeater {
                    model: bar.suggestions
                    Button {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        flat: true
                        hoverEnabled: true
                        background: Rectangle {
                            radius: 9
                            color: parent.hovered ? bar.ink.hover : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 10
                            Label {
                                text: modelData.kind === "bookmark" ? "★" : "🕒"
                                color: modelData.kind === "bookmark" ? "#eab308" : bar.ink.muted
                                font.pixelSize: 14
                            }
                            Label {
                                text: modelData.title
                                color: bar.ink.text
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                Layout.maximumWidth: omnibox.width * 0.45
                            }
                            Label {
                                Layout.fillWidth: true
                                text: modelData.url
                                color: bar.ink.muted
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }
                        onClicked: {
                            suggestPopup.close()
                            addressField.focus = false
                            bar.navigateRequested(modelData.url)
                        }
                    }
                }
            }
        }

        // Sayfa yükleme ilerleme çizgisi (adres çubuğu alt kenarı)
        Rectangle {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            height: 2.5
            radius: 1.5
            color: bar.ink.accent
            visible: bar.isLoading && bar.progress > 0 && bar.progress < 100
            width: parent.width * (bar.progress / 100.0)
            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }
        }
    }

    // Yüklü uzantılar (ör. AvukatOS UYAP)
    Repeater {
        model: bar.loadedExtensions
        ControlButton {
            required property var modelData
            ink: bar.ink
            text: "⚖"
            hint: modelData.name || "Uzantı"
            chosen: true
            onClicked: bar.extensionClicked(modelData)
        }
    }

    // Şifre kasası / otomatik doldurma düğmesi
    ControlButton {
        ink: bar.ink
        text: bar.savedCredCount > 0 ? ("🔑 " + bar.savedCredCount) : "🔑"
        textSize: bar.savedCredCount > 0 ? 13 : 16
        hint: bar.savedCredCount > 0
              ? ("Bu site için " + bar.savedCredCount + " kayıtlı giriş — tıklayıp doldur veya yönet")
              : "Şifre kasası"
        chosen: bar.savedCredCount > 0
        onClicked: bar.vaultRequested()
    }

    ControlButton {
        ink: bar.ink
        text: "🕵"
        hint: "Yeni gizli sekme (Ctrl+Shift+N)"
        onClicked: bar.incognitoRequested()
    }

    ControlButton {
        ink: bar.ink
        text: "◫"
        hint: "Yan yana görünüm (Ctrl+Shift+B)"
        chosen: bar.splitActive
        onClicked: bar.splitToggled()
    }

    // İndirme butonu (aktif indirme varsa ilerleme rozeti ile)
    ControlButton {
        id: downloadBtn
        ink: bar.ink
        text: bar.activeDownloadCount > 0 ? "" : "↓"
        hint: bar.activeDownloadCount > 0
              ? ("İndiriliyor (" + bar.activeDownloadCount + ") — Ctrl+J")
              : "İndirmeler (Ctrl+J)"
        chosen: bar.activeDownloadCount > 0
        onClicked: bar.downloadsRequested()

        Item {
            anchors.centerIn: parent
            width: 24
            height: 24
            visible: bar.activeDownloadCount > 0

            Canvas {
                id: ringCanvas
                anchors.fill: parent
                property real progress: bar.downloadProgress
                onProgressChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    const cx = width / 2
                    const cy = height / 2
                    const r = 9
                    ctx.lineWidth = 2.4
                    ctx.strokeStyle = bar.ink.hairline
                    ctx.beginPath()
                    ctx.arc(cx, cy, r, 0, Math.PI * 2)
                    ctx.stroke()

                    ctx.strokeStyle = bar.ink.accent
                    ctx.beginPath()
                    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.08, progress))
                    ctx.stroke()
                }
            }
            Label {
                anchors.centerIn: parent
                text: "↓"
                font.pixelSize: 11
                font.weight: Font.Bold
                color: bar.ink.accent
            }
        }
    }
}
