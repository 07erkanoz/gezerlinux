import QtQuick

QtObject {
    property bool dark: false

    readonly property color text: dark ? "#eef0f4" : "#181b20"
    readonly property color muted: dark ? "#9ca3af" : "#5b6270"
    readonly property color subtle: dark ? "#6b7280" : "#8c93a0"

    readonly property color canvas: dark ? "#0e1015" : "#f4f6f9"
    readonly property color tabStripBg: dark ? "#cc0c0e13" : "#bddae2ee"
    readonly property color toolbarBg: dark ? "#f21a1d24" : "#f7fafbfd"
    readonly property color glass: dark ? "#c812141a" : "#c0ffffff"
    readonly property color chrome: toolbarBg
    readonly property color card: dark ? "#f21e2129" : "#f7ffffff"
    readonly property color panel: dark ? "#d814161c" : "#d4f3f5f9"
    readonly property color inputBg: dark ? "#12141a" : "#e9edf4"
    readonly property color inputFocusBg: dark ? "#181b22" : "#ffffff"

    readonly property color tabActive: toolbarBg
    readonly property color tabIdle: "transparent"
    readonly property color tabHover: dark ? "#1fffffff" : "#66ffffff"
    readonly property color hover: dark ? "#1fffffff" : "#12000000"
    readonly property color pressed: dark ? "#30ffffff" : "#20000000"

    readonly property color border: dark ? "#2cffffff" : "#20000000"
    readonly property color hairline: dark ? "#18ffffff" : "#14000000"
    readonly property color sheenTop: dark ? "#22ffffff" : "#ccffffff"
    readonly property color sheenBottom: dark ? "#08ffffff" : "#33ffffff"

    readonly property color accent: dark ? "#4f7cff" : "#2f5be8"
    readonly property color accentSoft: dark ? "#334f7cff" : "#1c2f5be8"
    readonly property color secure: dark ? "#4ade80" : "#1e7a46"
    readonly property color star: "#eab308"
    readonly property color incognito: dark ? "#c084fc" : "#7e22ce"
    readonly property color danger: dark ? "#f87171" : "#dc2626"
}
