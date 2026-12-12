import QtQuick

QtObject {
    property bool dark: false

    readonly property color text: dark ? "#f2f2f3" : "#16191e"
    readonly property color muted: dark ? "#a1a1a8" : "#5e6570"
    readonly property color subtle: dark ? "#686870" : "#8b929d"

    readonly property color canvas: dark ? "#0c0d0f" : "#f3f4f6"
    readonly property color glass: dark ? "#c8121316" : "#b8ffffff"
    readonly property color chrome: dark ? "#d9141519" : "#ccfafbfd"
    readonly property color card: dark ? "#e81b1c20" : "#f0ffffff"
    readonly property color panel: dark ? "#cc131417" : "#c4f7f8fa"
    readonly property color inputBg: dark ? "#d61e1f24" : "#e6ffffff"
    readonly property color tabActive: dark ? "#f022242a" : "#f7ffffff"
    readonly property color tabIdle: dark ? "#521a1b20" : "#58ffffff"
    readonly property color tabHover: dark ? "#99262830" : "#a8ffffff"
    readonly property color hover: dark ? "#33ffffff" : "#18000000"
    readonly property color pressed: dark ? "#44ffffff" : "#26000000"

    readonly property color border: dark ? "#36ffffff" : "#24000000"
    readonly property color hairline: dark ? "#1cffffff" : "#14000000"
    readonly property color sheenTop: dark ? "#28ffffff" : "#d9ffffff"
    readonly property color sheenBottom: dark ? "#08ffffff" : "#44ffffff"

    readonly property color accent: "#2f5be8"
    readonly property color accentSoft: dark ? "#382f5be8" : "#222f5be8"
    readonly property color secure: dark ? "#4ade80" : "#1e7a46"
    readonly property color danger: dark ? "#f87171" : "#b3261e"
}
