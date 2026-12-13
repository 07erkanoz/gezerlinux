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
    property int extensionCount: 0
    property bool bookmarked: false
    property var suggestions: []
    property int suggestIndex: -1      // ↑/↓ ile seçilen öneri
    property string typedText: ""      // kullanıcının gerçekten yazdığı (satır içi tamamlama hariç)
    property int mediaCount: 0
    property int flowUnread: 0
    property var hostWindow: null
    readonly property bool editing: addressField.activeFocus || suggestPopup.visible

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
    signal siteControlsRequested()
    signal readerModeRequested()
    signal extensionsRequested()
    signal bookmarksListRequested()
    signal flowRequested()
    signal mediaRequested()

    spacing: 4

    function focusAddress() {
        addressField.forceActiveFocus()
        addressField.selectAll()
    }

    function cancelEdit() {
        suggestPopup.close()
        addressField.focus = false
    }

    readonly property bool isHttps: !!(activePage && activePage.address && activePage.address.startsWith("https://"))
    readonly property bool isHttp: !!(activePage && activePage.address && activePage.address.startsWith("http://"))
    readonly property bool isLoading: !!(activePage && activePage.loading)
    readonly property int progress: activePage ? activePage.loadProgress : 0

    ControlButton {
        ink: bar.ink
        iconName: "back"
        hint: "Geri (Alt+Sol)"
        enabled: !!(bar.activePage && bar.activePage.canGoBack)
        onClicked: bar.backRequested()
    }
    ControlButton {
        ink: bar.ink
        iconName: "forward"
        hint: "İleri (Alt+Sağ)"
        enabled: !!(bar.activePage && bar.activePage.canGoForward)
        onClicked: bar.forwardRequested()
    }
    ControlButton {
        ink: bar.ink
        iconName: bar.isLoading ? "stop" : "reload"
        hint: bar.isLoading ? "Durdur (Esc)" : "Yenile (Ctrl+R)"
        enabled: !!(bar.activePage && !bar.activePage.home)
        onClicked: bar.reloadRequested()
    }

    // Adres kutusu
    Rectangle {
        id: omnibox
        Layout.fillWidth: true
        Layout.preferredHeight: 34
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        radius: 10
        color: addressField.activeFocus ? bar.ink.inputFocusBg : bar.ink.inputBg
        border.width: 1
        border.color: addressField.activeFocus ? bar.ink.accent : bar.ink.hairline
        clip: true

        Behavior on color { ColorAnimation { duration: 100 } }
        Behavior on border.color { ColorAnimation { duration: 100 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 8
            spacing: 7

            // Güvenlik / Site denetimi vektör ikonu
            Rectangle {
                visible: bar.isHttps || bar.isHttp
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                radius: 11
                color: secMouse.containsMouse ? bar.ink.hover : "transparent"
                Icon {
                    anchors.centerIn: parent
                    name: bar.isHttps ? "lock" : "warning"
                    size: 14
                    color: bar.isHttps ? bar.ink.secure : bar.ink.danger
                }
                MouseArea {
                    id: secMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.siteControlsRequested()
                }
                Tip {
                    visible: secMouse.containsMouse
                    text: (bar.isHttps ? "Güvenli (HTTPS)" : "Güvensiz (HTTP)") + " — Site denetimi & izinler"
                }
            }

            Icon {
                visible: !bar.isHttps && !bar.isHttp
                name: "search"
                size: 15
                color: bar.ink.muted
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
                font.pixelSize: 13
                verticalAlignment: Text.AlignVCenter
                leftPadding: 0
                rightPadding: 4
                background: null
                onAccepted: {
                    const chosen = bar.suggestIndex >= 0 ? bar.suggestions[bar.suggestIndex] : null
                    suggestPopup.close()
                    bar.navigateRequested(chosen ? chosen.url : text)
                    focus = false
                }
                onTextEdited: {
                    const grew = text.length > bar.typedText.length && text.startsWith(bar.typedText)
                    bar.typedText = text
                    bar.suggestIndex = -1
                    bar.queryEdited(text)
                    // Chrome gibi satır içi tamamlama: yalnız yazarken (silerken değil), imleç sondayken.
                    const top = bar.suggestions.length ? bar.suggestions[0] : null
                    if (grew && top && top.inline && cursorPosition === text.length &&
                            top.inline.toLowerCase().startsWith(text.toLowerCase()) && top.inline.length > text.length) {
                        const typed = text
                        addressField.text = typed + top.inline.slice(typed.length)
                        addressField.select(typed.length, addressField.text.length)
                    }
                    if (text.trim().length > 0 && bar.suggestions.length > 0)
                        suggestPopup.open()
                    else
                        suggestPopup.close()
                }
                Keys.onPressed: function(event) {
                    if (!suggestPopup.visible || !bar.suggestions.length) return
                    if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                        const n = bar.suggestions.length
                        let i = bar.suggestIndex + (event.key === Qt.Key_Down ? 1 : -1)
                        if (i < -1) i = n - 1
                        if (i >= n) i = -1
                        bar.suggestIndex = i
                        addressField.text = i >= 0 ? bar.suggestions[i].url : bar.typedText
                        addressField.cursorPosition = addressField.text.length
                        event.accepted = true
                    }
                }
                onActiveFocusChanged: {
                    if (activeFocus) {
                        bar.typedText = ""
                        bar.suggestIndex = -1
                        selectAll()
                    } else
                        suggestPopup.close()
                }
            }

            // Zoom göstergesi (%100 dışındaysa)
            Button {
                visible: !!(bar.activePage && !bar.activePage.home && Math.abs(bar.activePage.zoomFactor - 1.0) > 0.01)
                flat: true
                padding: 4
                Layout.preferredHeight: 22
                contentItem: Label {
                    text: bar.activePage ? (Math.round(bar.activePage.zoomFactor * 100) + "%") : "100%"
                    font.pixelSize: 11
                    color: bar.ink.accent
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle { radius: 8; color: bar.ink.accentSoft }
                Tip {
                    visible: parent.hovered
                    text: "Yakınlaştırmayı sıfırla (Ctrl+0)"
                }
                onClicked: bar.zoomResetRequested()
            }

            // Sayfada yakalanan video / ses (IDM tarzı)
            ControlButton {
                visible: bar.mediaCount > 0
                ink: bar.ink
                iconName: "video"
                iconSize: 15
                iconColor: bar.ink.accent
                badge: bar.mediaCount > 1 ? String(Math.min(bar.mediaCount, 99)) : ""
                hint: "Bu sayfadaki video ve sesi indir"
                implicitWidth: 26
                implicitHeight: 26
                radius: 13
                onClicked: bar.mediaRequested()
            }

            // Okuma modu vektör ikonu
            ControlButton {
                visible: !!(bar.activePage && !bar.activePage.home && bar.activePage.address !== "")
                ink: bar.ink
                iconName: "reader"
                iconSize: 15
                iconColor: bar.ink.muted
                hint: "Okuma modu"
                implicitWidth: 26
                implicitHeight: 26
                radius: 13
                onClicked: bar.readerModeRequested()
            }

            // Yer imi yıldızı vektör ikonu
            ControlButton {
                visible: !!(bar.activePage && !bar.activePage.home && bar.activePage.address !== "")
                ink: bar.ink
                iconName: bar.bookmarked ? "star-filled" : "star"
                iconSize: 15
                iconColor: bar.bookmarked ? bar.ink.star : bar.ink.muted
                hint: bar.bookmarked ? "Yer imlerinden kaldır (Ctrl+D)" : "Yer imlerine ekle (Ctrl+D)"
                implicitWidth: 26
                implicitHeight: 26
                radius: 13
                onClicked: bar.bookmarkToggled()
            }
        }

        // Sayfa yükleme ilerleme çizgisi
        Rectangle {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            height: 2
            radius: 1
            color: bar.ink.accent
            visible: bar.isLoading && bar.progress > 0 && bar.progress < 100
            width: parent.width * (bar.progress / 100.0)
            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }
        }

        // Akıllı öneriler açılır listesi
        Popup {
            id: suggestPopup
            y: omnibox.height + 6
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
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        flat: true
                        hoverEnabled: true
                        background: Rectangle {
                            radius: 9
                            color: index === bar.suggestIndex ? bar.ink.accentSoft : parent.hovered ? bar.ink.hover : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 10
                            Icon {
                                name: modelData.kind === "bookmark" ? "star-filled" : "history"
                                size: 14
                                color: modelData.kind === "bookmark" ? bar.ink.star : bar.ink.muted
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
    }

    // Sağ araç çubuğu: tamamı keskin tek renkli vektör SVG ikonlar
    ControlButton {
        ink: bar.ink
        iconName: "bookmarks"
        hint: "Yer imleri (Ctrl+Shift+O)"
        onClicked: bar.bookmarksListRequested()
    }

    ControlButton {
        ink: bar.ink
        iconName: "flow"
        badge: bar.flowUnread > 0 ? String(Math.min(bar.flowUnread, 99)) : ""
        chosen: bar.flowUnread > 0
        hint: bar.flowUnread > 0 ? ("Gezer Akış — " + bar.flowUnread + " yeni") : "Gezer Akış: telefon ve diğer cihazlar (Ctrl+Shift+S)"
        onClicked: bar.flowRequested()
    }

    ControlButton {
        ink: bar.ink
        iconName: "key"
        badge: bar.savedCredCount > 0 ? String(bar.savedCredCount) : ""
        hint: bar.savedCredCount > 0
              ? ("Bu site için " + bar.savedCredCount + " kayıtlı giriş")
              : "Şifre kasası"
        chosen: bar.savedCredCount > 0
        onClicked: bar.vaultRequested()
    }

    ControlButton {
        ink: bar.ink
        iconName: "incognito"
        hint: "Yeni gizli sekme (Ctrl+Shift+N)"
        onClicked: bar.incognitoRequested()
    }

    ControlButton {
        ink: bar.ink
        iconName: "split"
        hint: "Yan yana görünüm (Ctrl+Shift+B)"
        chosen: bar.splitActive
        onClicked: bar.splitToggled()
    }

    ControlButton {
        ink: bar.ink
        iconName: "extensions"
        badge: bar.extensionCount > 0 ? String(bar.extensionCount) : ""
        hint: "Chrome uzantıları"
        onClicked: bar.extensionsRequested()
    }

    ControlButton {
        ink: bar.ink
        iconName: bar.activeDownloadCount > 0 ? "" : "download"
        hint: bar.activeDownloadCount > 0
              ? ("İndiriliyor (" + bar.activeDownloadCount + ") — Ctrl+J")
              : "İndirmeler (Ctrl+J)"
        chosen: bar.activeDownloadCount > 0
        onClicked: bar.downloadsRequested()

        Item {
            anchors.centerIn: parent
            width: 22
            height: 22
            visible: bar.activeDownloadCount > 0

            Canvas {
                anchors.fill: parent
                property real progress: bar.downloadProgress
                onProgressChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    const cx = width / 2
                    const cy = height / 2
                    ctx.lineWidth = 2.2
                    ctx.strokeStyle = bar.ink.hairline
                    ctx.beginPath()
                    ctx.arc(cx, cy, 8.5, 0, Math.PI * 2)
                    ctx.stroke()
                    ctx.strokeStyle = bar.ink.accent
                    ctx.beginPath()
                    ctx.arc(cx, cy, 8.5, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.08, progress))
                    ctx.stroke()
                }
            }
            Icon {
                anchors.centerIn: parent
                name: "download"
                size: 11
                color: bar.ink.accent
            }
        }
    }
}
