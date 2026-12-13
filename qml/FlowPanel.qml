import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Gezer Akış: bağlantı, not ve alıntıları eşli cihazlara gönderme; diğer cihazda açık
// sekmelerden kaldığın yerden devam etme; QR ile eşleştirme.
Item {
    id: panel
    required property var hostWindow
    required property var ink

    property int view: 0 // 0 akış, 1 sekmeler, 2 cihazlar
    property string target: "*"

    readonly property var api: hostWindow.api
    readonly property var state: hostWindow.flowState
    readonly property var allDevices: state && state.devices ? state.devices : []
    // Bu cihaz dışındaki halka üyeleri
    readonly property var devices: allDevices.filter(d => !d.me)
    readonly property bool linked: !!(state && state.linked)
    readonly property var pairing: state && state.pairing ? state.pairing : null

    function sendComposer() {
        const text = composer.text.trim()
        if (!text) return
        const isUrl = /^https?:\/\/\S+$/.test(text)
        if (api.flow_send(target, isUrl ? "link" : "text", "", isUrl ? text : "", isUrl ? "" : text)) {
            composer.clear()
            hostWindow.refreshFlow()
        }
    }

    // Dışarıdan gelen eşleştirme bağlantısı: yalnız kutuya koyar, katılmayı kullanıcı onaylar.
    function offerCode(code) {
        view = 2
        codeField.text = code
        codeField.forceActiveFocus()
        hostWindow.showToast("Eşleştirme kodu geldi. Kendi cihazınsa \"Katıl\"a bas.")
    }

    function ago(ms) {
        if (!ms) return ""
        const diff = Math.max(0, Date.now() - ms) / 1000
        if (diff < 60) return "az önce"
        if (diff < 3600) return Math.floor(diff / 60) + " dk önce"
        if (diff < 86400) return Math.floor(diff / 3600) + " sa önce"
        return Qt.formatDateTime(new Date(ms), "dd.MM.yyyy HH:mm")
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                Layout.preferredWidth: 38
                Layout.preferredHeight: 38
                radius: 12
                color: panel.ink.accentSoft
                Icon { anchors.centerIn: parent; name: "flow"; size: 20; color: panel.ink.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Label { text: "Gezer Akış"; color: panel.ink.text; font.pixelSize: 18; font.weight: Font.DemiBold }
                Label {
                    text: panel.linked ? (panel.devices.length + " eşli cihaz · uçtan uca şifreli eşitleme") : "Yer imleri, notlar, sekmeler ve paylaşımlar tüm cihazlarında"
                    color: panel.ink.muted
                    font.pixelSize: 12
                }
            }
            ControlButton { ink: panel.ink; iconName: "close"; hint: "Kapat"; onClicked: panel.hostWindow.closeFlow() }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [{ label: "Akış", icon: "flow" }, { label: "Devam et", icon: "devices" }, { label: "Cihazlar", icon: "qr" }]
                ControlButton {
                    required property var modelData
                    required property int index
                    ink: panel.ink
                    Layout.fillWidth: true
                    iconName: modelData.icon
                    iconSize: 14
                    textSize: 12
                    text: modelData.label
                    chosen: panel.view === index
                    onClicked: {
                        panel.view = index
                        if (index === 1) panel.api.flow_refresh_tabs()
                    }
                }
            }
        }

        Label {
            visible: !!(panel.state && panel.state.error)
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: (panel.state && panel.state.error) || ""
            color: panel.ink.danger
            font.pixelSize: 12
        }

        // ── Akış ────────────────────────────────────────────────────────────
        ColumnLayout {
            visible: panel.view === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: composerCol.implicitHeight + 16
                radius: 14
                color: panel.ink.panel
                border.color: composer.activeFocus ? panel.ink.accent : panel.ink.hairline
                ColumnLayout {
                    id: composerCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                    spacing: 6
                    TextArea {
                        id: composer
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(120, Math.max(40, contentHeight + 16))
                        placeholderText: "Bağlantı veya not yaz, Ctrl+Enter ile gönder…"
                        placeholderTextColor: panel.ink.muted
                        color: panel.ink.text
                        wrapMode: TextArea.Wrap
                        font.pixelSize: 13
                        background: null
                        Keys.onPressed: function(event) {
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                                panel.sendComposer()
                                event.accepted = true
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        ControlButton {
                            ink: panel.ink
                            visible: !!(panel.hostWindow.active && panel.hostWindow.active.address)
                            iconName: "link"; iconSize: 13; textSize: 12
                            text: "Bu sayfa"
                            hint: "Açık sayfayı gönder"
                            onClicked: panel.hostWindow.sendPageToFlow(panel.hostWindow.active, panel.target)
                        }
                        ComboBox {
                            id: targetBox
                            visible: panel.devices.length > 1
                            Layout.preferredWidth: 150
                            Layout.preferredHeight: 30
                            textRole: "name"
                            valueRole: "id"
                            model: [{ id: "*", name: "Tüm cihazlar" }].concat(panel.devices)
                            onActivated: panel.target = currentValue
                        }
                        Item { Layout.fillWidth: true }
                        ControlButton {
                            ink: panel.ink
                            chosen: true
                            iconName: "send"; iconSize: 14
                            text: "Gönder"
                            enabled: composer.text.trim() !== ""
                            onClicked: panel.sendComposer()
                        }
                    }
                }
            }

            Label {
                visible: panel.hostWindow.flowItems.length === 0
                Layout.fillWidth: true
                Layout.topMargin: 20
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                color: panel.ink.muted
                font.pixelSize: 13
                text: panel.devices.length
                      ? "Henüz paylaşım yok. Bağlantı, alıntı veya notu buraya yaz ya da sayfada sağ tıklayıp \"Akış'a gönder\"i seç."
                      : "Önce \"Cihazlar\" sekmesinden telefonunu veya başka bir LifeOS bilgisayarı eşleştir. Akış kendi notların için de çalışır."
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                model: panel.hostWindow.flowItems
                ScrollBar.vertical: ScrollBar {}
                delegate: Item {
                    id: bubble
                    required property var modelData
                    readonly property bool mine: modelData.from === ""
                    width: ListView.view.width - 8
                    implicitHeight: card.implicitHeight

                    Rectangle {
                        id: card
                        width: Math.min(parent.width * 0.88, Math.max(220, cardCol.implicitWidth + 24))
                        anchors.right: bubble.mine ? parent.right : undefined
                        implicitHeight: cardCol.implicitHeight + 20
                        radius: 14
                        color: bubble.mine ? panel.ink.accentSoft : panel.ink.panel
                        border.color: panel.ink.hairline

                        ColumnLayout {
                            id: cardCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                            spacing: 5

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                SiteIcon {
                                    visible: bubble.modelData.url !== ""
                                    hostWindow: panel.hostWindow
                                    address: bubble.modelData.url
                                    size: 16
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: bubble.modelData.title || (bubble.modelData.url ? panel.hostWindow.siteFor(bubble.modelData.url)
                                          : bubble.modelData.kind === "quote" ? "Alıntı" : bubble.modelData.kind === "note" ? "Not" : "Metin")
                                    color: panel.ink.text
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                            }
                            Label {
                                visible: bubble.modelData.text !== ""
                                Layout.fillWidth: true
                                text: bubble.modelData.kind === "quote" ? "“" + bubble.modelData.text + "”" : bubble.modelData.text
                                font.italic: bubble.modelData.kind === "quote"
                                color: panel.ink.text
                                wrapMode: Text.Wrap
                                maximumLineCount: 12
                                elide: Text.ElideRight
                                font.pixelSize: 13
                                textFormat: Text.PlainText
                            }
                            Label {
                                visible: bubble.modelData.url !== ""
                                Layout.fillWidth: true
                                text: bubble.modelData.url
                                color: panel.ink.accent
                                font.pixelSize: 11
                                elide: Text.ElideMiddle
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: panel.hostWindow.addTab(bubble.modelData.url, true, false, false)
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Label {
                                    Layout.fillWidth: true
                                    text: (bubble.mine ? (bubble.modelData.to.length ? "→ " + bubble.modelData.to.join(", ") : "Bu cihaz")
                                                       : "← " + bubble.modelData.from) + " · " + panel.ago(bubble.modelData.at)
                                    color: panel.ink.subtle
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                                ControlButton {
                                    visible: bubble.modelData.url !== ""
                                    ink: panel.ink; iconName: "forward"; iconSize: 12; implicitWidth: 24; implicitHeight: 24
                                    hint: "Yeni sekmede aç"
                                    onClicked: panel.hostWindow.addTab(bubble.modelData.url, true, false, false)
                                }
                                ControlButton {
                                    ink: panel.ink; iconName: "copy"; iconSize: 12; implicitWidth: 24; implicitHeight: 24
                                    hint: "Kopyala"
                                    onClicked: panel.hostWindow.copyText([bubble.modelData.text, bubble.modelData.url].filter(x => x).join("\n"))
                                }
                                ControlButton {
                                    ink: panel.ink; iconName: "trash"; iconSize: 12; implicitWidth: 24; implicitHeight: 24
                                    dangerHover: true
                                    hint: "Sil"
                                    onClicked: { panel.api.flow_delete_item(bubble.modelData.id); panel.hostWindow.refreshFlow() }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Diğer cihazlardaki sekmeler ──────────────────────────────────────
        ColumnLayout {
            visible: panel.view === 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    text: "Diğer cihazlarında açık sekmeler. Tıkla, kaldığın yerden devam et."
                    color: panel.ink.muted
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                }
                ControlButton { ink: panel.ink; iconName: "reload"; iconSize: 14; hint: "Yenile"; onClicked: panel.api.flow_refresh_tabs() }
            }

            Label {
                visible: panel.hostWindow.remoteTabs.length === 0
                Layout.fillWidth: true
                Layout.topMargin: 20
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: panel.ink.muted
                font.pixelSize: 13
                text: panel.devices.length ? "Eşli cihazlardan sekme bilgisi henüz gelmedi. Diğer cihazda Gezer bir kez açılınca burada görünür."
                                           : "Eşli cihaz yok."
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 14
                model: panel.hostWindow.remoteTabs
                ScrollBar.vertical: ScrollBar {}
                delegate: ColumnLayout {
                    id: deviceBlock
                    required property var modelData
                    width: ListView.view.width - 8
                    spacing: 4
                    RowLayout {
                        Icon { name: deviceBlock.modelData.platform === "android" ? "phone" : "monitor"; size: 16; color: panel.ink.accent }
                        Label { text: deviceBlock.modelData.name; color: panel.ink.text; font.pixelSize: 13; font.weight: Font.DemiBold; Layout.fillWidth: true }
                        Label { text: panel.ago(deviceBlock.modelData.at); color: panel.ink.subtle; font.pixelSize: 11 }
                    }
                    Repeater {
                        model: deviceBlock.modelData.tabs
                        Button {
                            id: remoteTab
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 44
                            hoverEnabled: true
                            background: Rectangle { radius: 10; color: remoteTab.hovered ? panel.ink.hover : panel.ink.panel; border.color: panel.ink.hairline }
                            contentItem: RowLayout {
                                spacing: 10
                                SiteIcon { hostWindow: panel.hostWindow; address: remoteTab.modelData.url; size: 18; Layout.leftMargin: 6 }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Label { Layout.fillWidth: true; text: remoteTab.modelData.title || remoteTab.modelData.url; color: panel.ink.text; elide: Text.ElideRight; font.pixelSize: 12; font.weight: Font.Medium }
                                    Label { Layout.fillWidth: true; text: panel.hostWindow.siteFor(remoteTab.modelData.url); color: panel.ink.muted; elide: Text.ElideRight; font.pixelSize: 10 }
                                }
                            }
                            onClicked: panel.hostWindow.addTab(remoteTab.modelData.url, true, false, false)
                        }
                    }
                }
            }
        }

        // ── Cihazlar ve eşleştirme ──────────────────────────────────────────
        ScrollView {
            visible: panel.view === 2
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            clip: true

            ColumnLayout {
                width: parent.width
                spacing: 10

                // Durum kartı
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: statusCol.implicitHeight + 24
                    radius: 12
                    color: panel.linked ? panel.ink.accentSoft : panel.ink.panel
                    border.color: panel.ink.hairline
                    ColumnLayout {
                        id: statusCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 4
                        RowLayout {
                            spacing: 8
                            Icon { name: panel.linked ? "check" : "devices"; size: 16; color: panel.ink.accent }
                            Label {
                                Layout.fillWidth: true
                                text: panel.linked ? "Eşitleme kurulu" : "Eşitleme kurulu değil"
                                color: panel.ink.text
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            color: panel.ink.muted
                            font.pixelSize: 12
                            text: panel.linked
                                  ? ("Sunucu: " + panel.state.server.replace(/^https?:\/\//, "") +
                                     (panel.state.lastSync ? " · son eşitleme " + panel.ago(panel.state.lastSync) : " · eşitleniyor…") +
                                     (panel.state.pending ? " · " + panel.state.pending + " paylaşım gönderilmeyi bekliyor" : ""))
                                  : "Bir kez QR ile eşleştir; yer imleri, notlar, açık sekmeler ve paylaşımlar " +
                                    "LifeOS sunucusu üzerinden kendiliğinden eşitlenir. İçerik cihazda şifrelenir, sunucu okuyamaz."
                        }
                    }
                }

                Switch {
                    visible: panel.linked
                    Layout.fillWidth: true
                    text: "Eşitleme açık"
                    palette.windowText: panel.ink.text
                    checked: !!(panel.state && panel.state.enabled)
                    onToggled: { panel.api.flow_set_enabled(checked); panel.hostWindow.refreshFlow() }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Label { text: "Cihaz adı"; color: panel.ink.muted; font.pixelSize: 12 }
                    TextField {
                        Layout.fillWidth: true
                        text: (panel.state && panel.state.deviceName) || ""
                        color: panel.ink.text
                        font.pixelSize: 13
                        background: Rectangle { radius: 8; color: panel.ink.inputBg; border.color: panel.ink.border }
                        onEditingFinished: { panel.api.flow_set_name(text); panel.hostWindow.refreshFlow() }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: panel.ink.hairline }

                Label {
                    text: panel.linked ? "Başka bir cihaz ekle" : "Bu cihazla başla"
                    color: panel.ink.text; font.pixelSize: 14; font.weight: Font.DemiBold
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: panel.ink.muted
                    font.pixelSize: 12
                    text: "Telefondaki Gezer'de Ayarlar › Eşitleme › QR okut ile bu kodu tara. Başka bir LifeOS bilgisayarda kodu aşağıya yapıştır. Kod 10 dakika geçerli ve tek kullanımlıktır; şifreleme anahtarını taşıdığı için kimseyle paylaşma."
                }
                ControlButton {
                    ink: panel.ink
                    chosen: true
                    iconName: "qr"
                    enabled: !(panel.state && panel.state.busy)
                    text: panel.state && panel.state.busy ? "Hazırlanıyor…" : panel.pairing ? "Yeni kod üret" : "Eşleştirme QR kodu göster"
                    onClicked: { panel.api.flow_pair_begin(); panel.hostWindow.refreshFlow() }
                }
                Rectangle {
                    visible: panel.pairing !== null
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 248
                    Layout.preferredHeight: 248
                    radius: 14
                    color: "#ffffff"
                    Image {
                        anchors.fill: parent
                        anchors.margins: 8
                        source: panel.pairing ? panel.pairing.qr : ""
                        sourceSize: Qt.size(460, 460)
                        fillMode: Image.PreserveAspectFit
                        smooth: false
                    }
                }
                RowLayout {
                    visible: panel.pairing !== null
                    Layout.fillWidth: true
                    TextField {
                        Layout.fillWidth: true
                        readOnly: true
                        echoMode: TextInput.Password
                        text: panel.pairing ? panel.pairing.code : ""
                        color: panel.ink.muted
                        font.pixelSize: 11
                        background: Rectangle { radius: 8; color: panel.ink.inputBg; border.color: panel.ink.border }
                    }
                    ControlButton { ink: panel.ink; iconName: "copy"; hint: "Kodu kopyala"; onClicked: panel.hostWindow.copyText(panel.pairing.code) }
                }

                Label { text: "Koddan katıl"; color: panel.ink.text; font.pixelSize: 13; font.weight: Font.Medium; Layout.topMargin: 6 }
                RowLayout {
                    Layout.fillWidth: true
                    TextField {
                        id: codeField
                        Layout.fillWidth: true
                        placeholderText: "gezer-esitle://katil?…"
                        placeholderTextColor: panel.ink.muted
                        color: panel.ink.text
                        font.pixelSize: 12
                        background: Rectangle { radius: 8; color: panel.ink.inputBg; border.color: panel.ink.border }
                    }
                    ControlButton {
                        ink: panel.ink
                        text: "Katıl"
                        enabled: codeField.text.trim() !== "" && !(panel.state && panel.state.busy)
                        onClicked: {
                            if (panel.api.flow_pair_with(codeField.text)) {
                                codeField.clear()
                                panel.hostWindow.showToast("Eşitlemeye katılınıyor…")
                            }
                            panel.hostWindow.refreshFlow()
                        }
                    }
                }

                // Gelişmiş: kendi LifeOS sunucusu (yalnız bağlı değilken)
                RowLayout {
                    visible: !panel.linked
                    Layout.fillWidth: true
                    Label { text: "Sunucu"; color: panel.ink.muted; font.pixelSize: 12 }
                    TextField {
                        Layout.fillWidth: true
                        text: (panel.state && panel.state.server) || ""
                        color: panel.ink.text
                        font.pixelSize: 12
                        background: Rectangle { radius: 8; color: panel.ink.inputBg; border.color: panel.ink.border }
                        onEditingFinished: { panel.api.flow_set_server(text); panel.hostWindow.refreshFlow() }
                    }
                }

                Rectangle { visible: panel.linked; Layout.fillWidth: true; Layout.preferredHeight: 1; color: panel.ink.hairline }
                Label { visible: panel.linked; text: "Halkadaki cihazlar"; color: panel.ink.text; font.pixelSize: 14; font.weight: Font.DemiBold }
                Repeater {
                    model: panel.linked ? panel.allDevices : []
                    Rectangle {
                        id: deviceRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 52
                        radius: 11
                        color: panel.ink.panel
                        border.color: panel.ink.hairline
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10
                            Icon { name: deviceRow.modelData.platform === "android" ? "phone" : "monitor"; size: 18; color: panel.ink.accent }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Label { text: deviceRow.modelData.name + (deviceRow.modelData.me ? " (bu cihaz)" : ""); color: panel.ink.text; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                                Label { text: (deviceRow.modelData.platform === "android" ? "Android" : "Linux") + " · " + (deviceRow.modelData.lastSeen ? panel.ago(deviceRow.modelData.lastSeen) : "henüz görülmedi"); color: panel.ink.muted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            ControlButton {
                                visible: !deviceRow.modelData.me
                                ink: panel.ink; iconName: "trash"; iconSize: 14; dangerHover: true; hint: "Bu cihazı eşitlemeden çıkar"
                                onClicked: { panel.api.flow_remove_device(deviceRow.modelData.id); panel.hostWindow.refreshFlow() }
                            }
                        }
                    }
                }
                ControlButton {
                    visible: panel.linked
                    ink: panel.ink
                    dangerHover: true
                    iconName: "close"
                    text: "Bu cihazı eşitlemeden çıkar"
                    onClicked: leaveConfirm.open()
                }
                Item { Layout.preferredHeight: 12 }
            }
        }
    }

    Dialog {
        id: leaveConfirm
        anchors.centerIn: parent
        modal: true
        title: "Eşitlemeden çıkılsın mı?"
        standardButtons: Dialog.Yes | Dialog.No
        background: Rectangle { color: panel.ink.card; radius: 14; border.color: panel.ink.border }
        Label {
            width: 300
            wrapMode: Text.WordWrap
            color: panel.ink.text
            text: "Yer imlerin ve notların bu cihazda kalır; yalnız diğer cihazlarla eşitlenmez. Yeniden katılmak için yeni bir QR kodu gerekir."
        }
        onAccepted: { panel.api.flow_remove_device(panel.state.deviceId); panel.hostWindow.refreshFlow() }
    }
}
