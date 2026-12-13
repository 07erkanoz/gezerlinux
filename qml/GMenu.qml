import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects

// Gezer'in bütün sağ tık / açılır menüleri: yuvarlak, gölgeli, uygulamanın temasında.
// Tema penceredeki "appearancePalette"tan gelir; ayrıca "ink" verilebilir.
Menu {
    id: menu
    property var ink: null
    readonly property var look: ink || (contentItem && contentItem.Window.window && contentItem.Window.window.appearancePalette) || null

    padding: 6
    margins: 8
    overlap: 4
    cascade: true
    delegate: GMenuItem {}   // alt menülerin satırları

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 110; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 140; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 80 }
    }

    // Satırlar Column'da: gizli satırlar yer kaplamaz ve görünürlük değişince yerleşim hemen
    // yenilenir. Varsayılan ListView gizlenip açılan satırlarda yazıları üst üste bindiriyordu.
    contentItem: Item {
        implicitWidth: {
            let w = 0
            for (let i = 0; i < rows.children.length; i++)
                if (rows.children[i].visible) w = Math.max(w, rows.children[i].implicitWidth)
            return w
        }
        implicitHeight: rows.implicitHeight
        Column {
            id: rows
            width: parent.width
            Repeater { model: menu.contentModel }
        }
    }

    // Alt menü satırını gizle/göster (görünmeyen satır yer kaplamaz)
    function showSubMenu(sub, shown) {
        for (let i = 0; i < count; i++) {
            const it = itemAt(i)
            if (it && it.subMenu === sub) { it.visible = shown; it.height = shown ? it.implicitHeight : 0 }
        }
    }

    background: Item {
        implicitWidth: 290
        Rectangle {
            id: card
            anchors.fill: parent
            radius: 14
            color: menu.look ? menu.look.card : "#ffffff"
            border.color: menu.look ? menu.look.border : "#22000000"
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: menu.look && menu.look.dark ? "#a0000000" : "#38202838"
                shadowBlur: 0.7
                shadowVerticalOffset: 4
                autoPaddingEnabled: true
            }
        }
    }
}
