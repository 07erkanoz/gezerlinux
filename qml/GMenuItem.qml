import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Menü satırı: simge · metin · kısayol / alt menü oku. Gizli satır yer kaplamaz.
MenuItem {
    id: item
    property string iconName: ""
    property string shortcut: ""
    property bool danger: false
    readonly property var look: (menu && menu.look) || (Window.window && Window.window.appearancePalette) || null
    readonly property color fg: !enabled ? (look ? look.subtle : "#999")
                                : danger && highlighted ? (look ? look.danger : "#d00")
                                : look ? look.text : "#111"

    height: visible ? implicitHeight : 0
    implicitHeight: visible ? 32 : 0
    implicitWidth: Math.max(270, row.implicitWidth + leftPadding + rightPadding)
    leftPadding: 10
    rightPadding: 10
    topPadding: 0
    bottomPadding: 0
    spacing: 10

    indicator: null
    arrow: null

    contentItem: RowLayout {
        id: row
        spacing: 10
        Item {
            implicitWidth: 18
            implicitHeight: 18
            Icon {
                anchors.centerIn: parent
                visible: !item.checkable && item.iconName !== ""
                name: item.iconName
                size: 15
                color: item.danger && item.highlighted ? item.fg : (item.look ? (item.enabled ? item.look.muted : item.look.subtle) : "#666")
            }
            Icon {
                anchors.centerIn: parent
                visible: item.checkable && item.checked
                name: "check"
                size: 15
                color: item.look ? item.look.accent : "#36c"
            }
        }
        Label {
            Layout.fillWidth: true
            text: item.text
            color: item.fg
            font.pixelSize: 13
            elide: Text.ElideRight
        }
        Label {
            visible: item.shortcut !== ""
            text: item.shortcut
            color: item.look ? item.look.subtle : "#999"
            font.pixelSize: 11
        }
        Icon {
            visible: !!item.subMenu
            name: "forward"
            size: 12
            color: item.look ? item.look.subtle : "#999"
        }
    }

    background: Rectangle {
        implicitHeight: 32
        radius: 8
        color: !item.enabled || !item.highlighted ? "transparent"
               : item.danger ? Qt.rgba(0.86, 0.15, 0.15, 0.12)
               : item.look ? item.look.hover : "#11000000"
    }
}
