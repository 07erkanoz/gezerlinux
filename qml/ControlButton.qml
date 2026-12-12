import QtQuick
import QtQuick.Controls.Basic

Button {
    id: control
    required property var ink
    property string hint: ""
    property bool chosen: false
    property bool alignLeft: false
    property bool dangerHover: false
    property int textSize: text.length < 3 ? 17 : 13
    property int radius: 9

    flat: true
    implicitWidth: Math.max(34, contentItem.implicitWidth + 18)
    implicitHeight: 34
    hoverEnabled: true

    contentItem: Label {
        text: control.text
        color: !control.enabled ? control.ink.subtle :
               (control.dangerHover && control.hovered) ? "#ffffff" :
               control.chosen ? control.ink.accent : control.ink.text
        horizontalAlignment: control.alignLeft ? Text.AlignLeft : Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        font.pixelSize: control.textSize
        font.weight: control.chosen ? Font.DemiBold : Font.Normal
    }

    background: Rectangle {
        radius: control.radius
        color: (control.dangerHover && control.hovered) ? control.ink.danger :
               control.down ? control.ink.pressed :
               control.chosen ? control.ink.accentSoft :
               (control.hovered || control.visualFocus) ? control.ink.hover : "transparent"
        border.width: control.chosen ? 1 : 0
        border.color: control.chosen ? control.ink.accent : "transparent"
        Behavior on color { ColorAnimation { duration: 110 } }
    }

    ToolTip.visible: hovered && hint !== ""
    ToolTip.text: hint
    ToolTip.delay: 420
    Accessible.name: hint || text
}
