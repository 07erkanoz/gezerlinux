import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window

// Ayrı video penceresi: sekmenin web görünümü geçici olarak buraya taşınır, oynatma kesilmez.
Window {
    id: popout

    required property var ink
    property string caption: ""
    property real ratio: 16 / 9
    readonly property alias host: videoHost
    readonly property int barHeight: 32
    readonly property int edge: 5
    signal returnRequested()
    signal stopRequested()

    // Ana pencereye bağlı olursa onunla birlikte küçülür.
    transientParent: null
    title: "Gezer video"
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "black"
    width: 480
    height: 302
    minimumWidth: 280
    minimumHeight: 190

    function present(videoRatio) {
        ratio = videoRatio > 0.3 && videoRatio < 4 ? videoRatio : 16 / 9
        width = ratio >= 1 ? 480 : 300
        height = Math.round(width / ratio) + barHeight
        show()
    }
    // Kapanış reddedilmez: reddedilirse Qt, uygulamadan çıkışı da iptal eder.
    onClosing: stopRequested()

    Rectangle {
        id: bar
        width: parent.width
        height: popout.barHeight
        color: "#17191f"

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.SizeAllCursor
            onPressed: popout.startSystemMove()
            onDoubleClicked: popout.returnRequested()
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 4
            spacing: 2
            Label {
                Layout.fillWidth: true
                text: popout.caption
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: "#e8eaee"
                font.pixelSize: 12
            }
            ControlButton {
                implicitHeight: 26
                ink: popout.ink
                iconName: "restore"
                iconSize: 14
                iconColor: "#e8eaee"
                hint: "Sekmeye geri al"
                onClicked: popout.returnRequested()
            }
            ControlButton {
                implicitHeight: 26
                ink: popout.ink
                iconName: "close"
                iconSize: 14
                iconColor: "#e8eaee"
                dangerHover: true
                hint: "Durdur ve kapat"
                onClicked: popout.stopRequested()
            }
        }
    }
    Item {
        id: videoHost
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        clip: true
    }

    Repeater {
        model: [Qt.LeftEdge, Qt.RightEdge, Qt.TopEdge, Qt.BottomEdge,
                Qt.LeftEdge | Qt.TopEdge, Qt.RightEdge | Qt.TopEdge,
                Qt.LeftEdge | Qt.BottomEdge, Qt.RightEdge | Qt.BottomEdge]
        MouseArea {
            required property int modelData
            readonly property bool l: modelData & Qt.LeftEdge
            readonly property bool r: modelData & Qt.RightEdge
            readonly property bool t: modelData & Qt.TopEdge
            readonly property bool b: modelData & Qt.BottomEdge
            readonly property bool corner: (l || r) && (t || b)
            z: corner ? 11 : 10
            width: corner ? 12 : l || r ? popout.edge : popout.width
            height: corner ? 12 : t || b ? popout.edge : popout.height
            x: r ? popout.width - width : 0
            y: b ? popout.height - height : 0
            cursorShape: corner ? ((l && t) || (r && b) ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor)
                                : l || r ? Qt.SizeHorCursor : Qt.SizeVerCursor
            onPressed: popout.startSystemResize(modelData)
        }
    }
}
