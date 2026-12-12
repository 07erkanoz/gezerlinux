import QtQuick
import QtQuick.Controls.Basic

// Sitenin kendi simgesi. Önce açık sekmenin canlı simgesi, sonra disk önbelleği;
// ikisi de yoksa sitenin baş harfiyle renkli bir rozet çizilir.
Item {
    id: root
    required property var hostWindow
    property string address: ""
    property url liveIcon: ""
    property int size: 20
    property string fallbackIcon: ""

    implicitWidth: size
    implicitHeight: size

    readonly property string site: hostWindow ? hostWindow.siteFor(address || "") : ""
    readonly property url cached: hostWindow && address ? hostWindow.faviconSource(address) : ""
    readonly property url source: liveIcon.toString() !== "" ? liveIcon : cached

    readonly property color badgeColor: {
        const palette = ["#4f7cff", "#7a55d6", "#d0477a", "#e0782f", "#2f9e72", "#2a8fb7", "#b8892b", "#5d6b85"]
        let h = 0
        for (let i = 0; i < site.length; i++) h = (h * 31 + site.charCodeAt(i)) >>> 0
        return palette[h % palette.length]
    }

    Image {
        id: img
        anchors.fill: parent
        source: root.source
        sourceSize: Qt.size(root.size * 2, root.size * 2)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
        visible: status === Image.Ready
    }

    Rectangle {
        anchors.fill: parent
        visible: !img.visible && root.fallbackIcon === ""
        radius: width * 0.3
        color: root.badgeColor
        Text {
            anchors.centerIn: parent
            text: root.site ? root.site.charAt(0).toUpperCase() : "•"
            color: "#ffffff"
            font.pixelSize: Math.round(root.size * 0.56)
            font.weight: Font.Bold
        }
    }

    Icon {
        anchors.centerIn: parent
        visible: !img.visible && root.fallbackIcon !== ""
        name: root.fallbackIcon
        size: root.size
        color: root.hostWindow ? root.hostWindow.appearancePalette.accent : "#4f7cff"
    }
}
