import QtQuick
import QtQuick.Shapes

// "Ufuk": ana sayfanın hazır manzarası. Gökyüzü, güneş/ay ve sırtlar günün saatini izler.
// Canlandırma yoktur; yalnız saat ya da boyut değişince yeniden çizilir.
Item {
    id: scene
    property date now: new Date()
    property bool dark: false

    readonly property real hour: now.getHours() + now.getMinutes() / 60
    readonly property string part: hour < 5 || hour >= 21 ? "night" : hour < 8 ? "dawn" : hour < 17 ? "day" : "dusk"
    readonly property var palettes: ({
        dawn:  { sky: ["#27396b", "#8b6390", "#f0a585"], ridges: ["#8a6a92", "#544e7d", "#2a2f57"], orb: "#ffe3c2" },
        day:   { sky: ["#1d5a9e", "#3f86c4", "#9cc9e2"], ridges: ["#6d9fbb", "#3b718c", "#1c4660"], orb: "#fff6d8" },
        dusk:  { sky: ["#242b5c", "#8c4a78", "#ee8a4a"], ridges: ["#8d4f74", "#532f5c", "#271d40"], orb: "#ffd29a" },
        night: { sky: ["#080d1f", "#131d42", "#2c3b6e"], ridges: ["#22305c", "#151e40", "#0a1026"], orb: "#e9edf8" }
    })
    readonly property var tone: palettes[part]
    readonly property bool night: part === "night"
    // Güneş 5–21, ay 21–5 arasında doğup batar. Yol sağ kenardadır: saat ve yazıların arkasına girmez.
    readonly property real travel: night ? ((hour + 3) % 24) / 8 : (hour - 5) / 16

    // Dağ sırtı: birkaç dalganın toplamı, tepeleri sivrilten bir terimle. Her açılışta aynı.
    function ridge(base, height, seed) {
        const points = []
        const step = 8
        for (let x = 0; x <= width + step; x += step) {
            const t = x / Math.max(900, width) * 6.283
            const peak = 1 - Math.abs(Math.sin(t * 1.15 + seed))
            const y = peak * 0.62 + (Math.sin(t * 2.7 + seed * 2.1) + 1) * 0.14 + (Math.sin(t * 7.3 + seed * 3.7) + 1) * 0.05
            points.push(Qt.point(x, scene.height * base - y * scene.height * height))
        }
        points.push(Qt.point(width + step, scene.height + 2), Qt.point(0, scene.height + 2), points[0])
        return points
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: scene.tone.sky[0] }
            GradientStop { position: 0.45; color: scene.tone.sky[1] }
            GradientStop { position: 0.82; color: scene.tone.sky[2] }
        }
    }

    Repeater {
        model: scene.night ? 70 : 0
        Rectangle {
            required property int index
            // Sabit dağılım: altın oran adımları kümelenmez
            x: scene.width * ((index * 0.61803) % 1)
            y: scene.height * 0.62 * ((index * 0.75488 + 0.13) % 1)
            width: index % 9 === 0 ? 3 : index % 3 === 0 ? 2 : 1.4
            height: width
            radius: width / 2
            color: "#ffffff"
            opacity: 0.35 + (index % 5) * 0.12
        }
    }

    Item {
        x: scene.width * (0.82 + 0.12 * scene.travel)
        y: scene.height * (0.66 - 0.57 * Math.sin(Math.PI * Math.max(0, Math.min(1, scene.travel))))
        scale: scene.width < 700 ? 0.6 : 1
        Repeater {
            model: [{ size: 260, alpha: 0.07 }, { size: 150, alpha: 0.12 }, { size: scene.night ? 46 : 64, alpha: 1 }]
            Rectangle {
                required property var modelData
                width: modelData.size
                height: width
                x: -width / 2
                y: -width / 2
                radius: width / 2
                color: scene.tone.orb
                opacity: modelData.alpha
            }
        }
    }

    Repeater {
        model: [{ base: 0.80, height: 0.20, seed: 0.7 }, { base: 0.90, height: 0.20, seed: 2.3 }, { base: 1.0, height: 0.17, seed: 4.4 }]
        Shape {
            id: shape
            required property var modelData
            required property int index
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillColor: scene.tone.ridges[shape.index]
                PathPolyline { path: scene.width > 0 ? scene.ridge(shape.modelData.base, shape.modelData.height, shape.modelData.seed) : [] }
            }
        }
    }

    // Koyu temada gündüz manzarası göz almasın
    Rectangle { anchors.fill: parent; color: "#000000"; opacity: scene.dark && !scene.night ? 0.28 : 0 }
}
