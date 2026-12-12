import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Rectangle {
    id: sidebar
    required property var ink
    property bool open: true
    property var workspaces: []
    property var spaces: ["Genel", "Hukuk"]
    property string activeSpace: "Genel"
    property var primaryPage: null
    property var secondaryPage: null

    signal selectSpaceRequested(string name)
    signal createSpaceRequested()
    signal openWorkspaceRequested(var space)
    signal saveWorkspaceRequested()
    signal toggleSplitRequested()
    signal homeRequested()
    signal downloadsRequested()
    signal vaultRequested()
    signal bookmarksRequested()
    signal historyRequested()
    signal notesRequested()

    property real panelWidth: open ? 232 : 0
    Layout.fillHeight: true
    Layout.preferredWidth: panelWidth
    visible: panelWidth > 0
    clip: true
    color: ink.panel

    Behavior on panelWidth { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

    // Sağ ayırıcı çizgi
    Rectangle {
        anchors.right: parent.right
        height: parent.height
        width: 1
        color: sidebar.ink.hairline
    }

    ColumnLayout {
        width: 232
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        spacing: 6

        Label {
            Layout.leftMargin: 18
            Layout.topMargin: 16
            Layout.bottomMargin: 2
            text: "Çalışma alanları"
            color: sidebar.ink.text
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }

        // Gerçek Opera tarzı sekme grupları
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            spacing: 3

            Repeater {
                model: sidebar.spaces
                ControlButton {
                    required property string modelData
                    ink: sidebar.ink
                    Layout.fillWidth: true
                    alignLeft: true
                    text: (modelData === "Hukuk" ? "⚖  " : "◉  ") + modelData
                    chosen: sidebar.activeSpace === modelData
                    onClicked: sidebar.selectSpaceRequested(modelData)
                }
            }
            ControlButton {
                ink: sidebar.ink
                Layout.fillWidth: true
                alignLeft: true
                text: "＋  Yeni sekme grubu"
                onClicked: sidebar.createSpaceRequested()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.preferredHeight: 1
            color: sidebar.ink.hairline
        }

        Label {
            Layout.leftMargin: 18
            Layout.topMargin: 4
            Layout.bottomMargin: 2
            text: "Yan yana düzenler"
            color: sidebar.ink.muted
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: 208
                x: 12
                spacing: 4

                Repeater {
                    model: sidebar.workspaces
                    ControlButton {
                        required property var modelData
                        ink: sidebar.ink
                        Layout.fillWidth: true
                        alignLeft: true
                        text: "◈  " + modelData.name
                        hint: modelData.name
                        chosen: !!(sidebar.primaryPage && sidebar.secondaryPage &&
                                   sidebar.primaryPage.address === modelData.left &&
                                   sidebar.secondaryPage.address === modelData.right)
                        onClicked: sidebar.openWorkspaceRequested(modelData)
                    }
                }

                ControlButton {
                    ink: sidebar.ink
                    Layout.fillWidth: true
                    alignLeft: true
                    text: sidebar.secondaryPage ? "＋  Alanı kaydet" : "◫  Yan yana aç"
                    enabled: !sidebar.secondaryPage || !!(sidebar.primaryPage && sidebar.primaryPage.address && sidebar.secondaryPage.address)
                    onClicked: {
                        if (!sidebar.secondaryPage)
                            sidebar.toggleSplitRequested()
                        else
                            sidebar.saveWorkspaceRequested()
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.preferredHeight: 1
            color: sidebar.ink.hairline
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            Layout.bottomMargin: 14
            spacing: 4

            ControlButton {
                ink: sidebar.ink
                Layout.fillWidth: true
                alignLeft: true
                text: "⌂  Ana sayfa"
                onClicked: sidebar.homeRequested()
            }
            ControlButton {
                ink: sidebar.ink
                Layout.fillWidth: true
                alignLeft: true
                text: "★  Yer imleri"
                onClicked: sidebar.bookmarksRequested()
            }
            ControlButton {
                ink: sidebar.ink
                Layout.fillWidth: true
                alignLeft: true
                text: "📝  Alıntılar & Notlar"
                onClicked: sidebar.notesRequested()
            }
            ControlButton {
                ink: sidebar.ink
                Layout.fillWidth: true
                alignLeft: true
                text: "🕒  Geçmiş"
                onClicked: sidebar.historyRequested()
            }
            ControlButton {
                ink: sidebar.ink
                Layout.fillWidth: true
                alignLeft: true
                text: "🔑  Şifre kasası"
                onClicked: sidebar.vaultRequested()
            }
            ControlButton {
                ink: sidebar.ink
                Layout.fillWidth: true
                alignLeft: true
                text: "↓  İndirmeler"
                onClicked: sidebar.downloadsRequested()
            }
        }
    }
}
