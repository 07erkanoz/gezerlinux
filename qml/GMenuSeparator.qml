import QtQuick
import QtQuick.Controls.Basic

MenuSeparator {
    id: sep
    readonly property var look: Window.window ? Window.window.appearancePalette : null
    height: visible ? implicitHeight : 0
    topPadding: visible ? 4 : 0
    bottomPadding: visible ? 4 : 0
    leftPadding: 8
    rightPadding: 8
    contentItem: Rectangle {
        implicitHeight: sep.visible ? 1 : 0
        color: sep.look ? sep.look.hairline : "#14000000"
    }
}
