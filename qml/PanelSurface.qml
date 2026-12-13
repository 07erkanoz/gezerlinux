import QtQuick
import QtQuick.Effects

// Yan panellerin ortak yüzeyi: pencere kenarından ayrık, yuvarlak köşeli, uygulamanın cam rengi ve
// hafif bir gölgesi olan "yüzen" kart. Drawer'ın padding'i (10) bu boşluğu içerikten de ayırır.
Item {
    id: root
    required property var ink
    property int inset: 10

    Rectangle {
        id: card
        anchors.fill: parent
        anchors.margins: root.inset
        radius: 20
        color: root.ink.focusChrome
        border.color: root.ink.focusBorder
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: root.ink.dark ? "#a0000000" : "#40302048"
            shadowBlur: 0.9
            shadowVerticalOffset: 6
            autoPaddingEnabled: true
        }
    }
    // Üst kenarda ince bir parlama: uygulamanın cam yüzeyleriyle aynı his
    Rectangle {
        anchors { left: card.left; right: card.right; top: card.top; margins: 1 }
        height: 60
        radius: 19
        gradient: Gradient {
            GradientStop { position: 0; color: root.ink.sheenTop }
            GradientStop { position: 1; color: "transparent" }
        }
        opacity: 0.5
    }
}
