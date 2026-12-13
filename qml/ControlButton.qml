import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Button {
    id: control
    property var ink
    property string iconName: ""
    property color iconColor: "transparent"
    property int iconSize: 18
    property string hint: ""
    property bool chosen: false
    property bool alignLeft: false
    property bool dangerHover: false
    property int textSize: 13
    property int radius: 8
    property string badge: ""

    readonly property color resolvedColor: {
        if (!ink) return "#181b20"
        if (!control.enabled) return ink.subtle
        if (control.dangerHover && control.hovered) return "#ffffff"
        if (control.iconColor.a > 0) return control.iconColor
        if (control.chosen) return ink.accent
        return ink.text
    }

    flat: true
    implicitWidth: text !== "" ? Math.max(32, contentRow.implicitWidth + 20) : 32
    implicitHeight: 32
    hoverEnabled: true
    padding: 0

    contentItem: Item {
        RowLayout {
            id: contentRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: control.alignLeft ? parent.left : undefined
            anchors.right: control.alignLeft ? parent.right : undefined
            anchors.horizontalCenter: control.alignLeft ? undefined : parent.horizontalCenter
            anchors.leftMargin: control.alignLeft ? 10 : 0
            anchors.rightMargin: control.alignLeft ? 8 : 0
            spacing: 8

            Icon {
                visible: control.iconName !== ""
                name: control.iconName
                size: control.iconSize
                color: control.resolvedColor
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: control.iconSize
                Layout.preferredHeight: control.iconSize
            }

            Label {
                visible: control.text !== ""
                text: control.text
                color: control.resolvedColor
                Layout.fillWidth: control.alignLeft
                horizontalAlignment: control.alignLeft ? Text.AlignLeft : Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                font.pixelSize: control.textSize
                font.weight: control.chosen ? Font.DemiBold : Font.Normal
            }
        }

        // Küçük sayı rozeti (ör. şifre sayısı)
        Rectangle {
            visible: control.badge !== ""
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 2
            width: Math.max(14, badgeLbl.implicitWidth + 6)
            height: 14
            radius: 7
            color: control.ink ? control.ink.accent : "#2f5be8"
            Label {
                id: badgeLbl
                anchors.centerIn: parent
                text: control.badge
                color: "#ffffff"
                font.pixelSize: 9
                font.weight: Font.Bold
            }
        }
    }

    background: Rectangle {
        radius: control.radius
        color: !control.ink ? "transparent" :
               (control.dangerHover && control.hovered) ? control.ink.danger :
               control.down ? control.ink.pressed :
               control.chosen ? control.ink.accentSoft :
               (control.hovered || control.visualFocus) ? control.ink.hover : "transparent"
        Behavior on color { ColorAnimation { duration: 100 } }
    }

    Tip {
        visible: parent.hovered && hint !== ""
        text: hint
        delay: 420
    }
    Accessible.name: hint || text || iconName
}
