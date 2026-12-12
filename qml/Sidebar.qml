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
    signal extensionsRequested()
    signal flowRequested()

    property real panelWidth: open ? 224 : 0
    Layout.fillHeight: true
    Layout.preferredWidth: panelWidth
    visible: panelWidth > 0
    clip: true
    color: ink.panel

    Behavior on panelWidth { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

    Rectangle {
        anchors.right: parent.right
        height: parent.height
        width: 1
        color: sidebar.ink.hairline
    }

    ColumnLayout {
        width: 224
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        spacing: 4

        Label {
            Layout.leftMargin: 16
            Layout.topMargin: 14
            Layout.bottomMargin: 2
            text: "Çalışma alanları"
            color: sidebar.ink.muted
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            spacing: 2

            Repeater {
                model: sidebar.spaces
                ControlButton {
                    required property string modelData
                    ink: sidebar.ink
                    iconName: "workspace"
                    iconSize: 14
                    Layout.fillWidth: true
                    alignLeft: true
                    text: modelData
                    chosen: sidebar.activeSpace === modelData
                    onClicked: sidebar.selectSpaceRequested(modelData)
                }
            }
            ControlButton {
                ink: sidebar.ink
                iconName: "plus"
                iconSize: 14
                Layout.fillWidth: true
                alignLeft: true
                text: "Yeni çalışma alanı"
                onClicked: sidebar.createSpaceRequested()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.topMargin: 4
            Layout.bottomMargin: 4
            Layout.preferredHeight: 1
            color: sidebar.ink.hairline
        }

        Label {
            Layout.leftMargin: 16
            Layout.bottomMargin: 2
            text: "Yan yana düzenler"
            color: sidebar.ink.muted
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: 208
                x: 8
                spacing: 2

                Repeater {
                    model: sidebar.workspaces
                    ControlButton {
                        required property var modelData
                        ink: sidebar.ink
                        iconName: "split"
                        iconSize: 14
                        Layout.fillWidth: true
                        alignLeft: true
                        text: modelData.name
                        hint: modelData.name
                        chosen: !!(sidebar.primaryPage && sidebar.secondaryPage &&
                                   sidebar.primaryPage.address === modelData.left &&
                                   sidebar.secondaryPage.address === modelData.right)
                        onClicked: sidebar.openWorkspaceRequested(modelData)
                    }
                }

                ControlButton {
                    ink: sidebar.ink
                    iconName: sidebar.secondaryPage ? "plus" : "split"
                    iconSize: 14
                    Layout.fillWidth: true
                    alignLeft: true
                    text: sidebar.secondaryPage ? "Alanı kaydet" : "Yan yana aç"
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
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.bottomMargin: 12
            Layout.topMargin: 4
            spacing: 2

            ControlButton { ink: sidebar.ink; iconName: "home"; iconSize: 15; Layout.fillWidth: true; alignLeft: true; text: "Ana sayfa"; onClicked: sidebar.homeRequested() }
            ControlButton { ink: sidebar.ink; iconName: "star"; iconSize: 15; Layout.fillWidth: true; alignLeft: true; text: "Yer imleri"; onClicked: sidebar.bookmarksRequested() }
            ControlButton { ink: sidebar.ink; iconName: "note"; iconSize: 15; Layout.fillWidth: true; alignLeft: true; text: "Alıntılar & Notlar"; onClicked: sidebar.notesRequested() }
            ControlButton { ink: sidebar.ink; iconName: "flow"; iconSize: 15; Layout.fillWidth: true; alignLeft: true; text: "Gezer Akış"; onClicked: sidebar.flowRequested() }
            ControlButton { ink: sidebar.ink; iconName: "history"; iconSize: 15; Layout.fillWidth: true; alignLeft: true; text: "Geçmiş"; onClicked: sidebar.historyRequested() }
            ControlButton { ink: sidebar.ink; iconName: "key"; iconSize: 15; Layout.fillWidth: true; alignLeft: true; text: "Şifre kasası"; onClicked: sidebar.vaultRequested() }
            ControlButton { ink: sidebar.ink; iconName: "extensions"; iconSize: 15; Layout.fillWidth: true; alignLeft: true; text: "Uzantılar"; onClicked: sidebar.extensionsRequested() }
            ControlButton { ink: sidebar.ink; iconName: "download"; iconSize: 15; Layout.fillWidth: true; alignLeft: true; text: "İndirmeler"; onClicked: sidebar.downloadsRequested() }
        }
    }
}
