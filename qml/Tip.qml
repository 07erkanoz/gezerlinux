import QtQuick
import QtQuick.Controls.Basic

// İpucu balonu: tema renklerinde, yuvarlak, yumuşak açılış.
ToolTip {
    id: tip
    readonly property var look: parent && parent.Window.window ? parent.Window.window.appearancePalette : null
    delay: 450
    timeout: 6000
    padding: 0
    topPadding: 6
    bottomPadding: 6
    leftPadding: 10
    rightPadding: 10
    margins: 6
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 120 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 80 } }
    contentItem: Text {
        text: tip.text
        color: tip.look ? tip.look.text : "#111"
        font.pixelSize: 12
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
    }
    background: Rectangle {
        radius: 9
        color: tip.look ? tip.look.card : "#fff"
        border.color: tip.look ? tip.look.border : "#22000000"
    }
}
