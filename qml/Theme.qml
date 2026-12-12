import QtQuick

QtObject {
    property bool dark: false
    property bool focusLayout: false

    // LifeOS Gün / Gece header and selection colours.
    readonly property color focusChrome: dark ? "#fa15141c" : "#faf6f4fb"
    readonly property color focusBorder: dark ? "#ff393247" : "#ffd7cde9"
    readonly property color focusHandle: dark ? "#cbb49af0" : "#b76546b0"

    readonly property color text: dark ? "#eef0f4" : "#181b20"
    readonly property color muted: dark ? "#9ca3af" : "#5b6270"
    readonly property color subtle: dark ? "#6b7280" : "#8c93a0"

    readonly property color canvas: dark ? "#101218" : "#f1f3f8"
    readonly property color tabStripBg: dark ? "#7510141e" : "#68eef2fc"
    readonly property color toolbarBg: dark ? "#9d191e2b" : "#98f9faff"
    readonly property color glass: dark ? "#c812141a" : "#c0ffffff"
    readonly property color chrome: toolbarBg
    readonly property color card: dark ? "#f21e2129" : "#f7ffffff"
    readonly property color panel: dark ? "#a91a1e29" : "#a8f6f8fd"
    readonly property color inputBg: dark ? "#b3101420" : "#bcecf1fa"
    readonly property color inputFocusBg: dark ? "#181b22" : "#ffffff"

    readonly property color tabActive: focusLayout ? (dark ? "#ff363047" : "#fffefdff") : (dark ? "#f0394358" : "#f9ffffff")
    readonly property color tabActiveBorder: focusLayout ? focusBorder : (dark ? "#648ea6d4" : "#7f7894b9")
    readonly property color tabIdle: dark ? "#42181d29" : "#34ffffff"
    readonly property color tabIdleBorder: dark ? "#15ffffff" : "#1840597e"
    readonly property color tabHover: dark ? "#3cffffff" : "#9effffff"
    readonly property color privateTab: dark ? "#70462f58" : "#96eee1f9"
    readonly property color hover: dark ? "#19ffffff" : "#12000000"
    readonly property color pressed: dark ? "#30ffffff" : "#20000000"

    readonly property color border: dark ? "#2cffffff" : "#20000000"
    readonly property color hairline: dark ? "#18ffffff" : "#14000000"
    readonly property color sheenTop: dark ? "#22ffffff" : "#ccffffff"
    readonly property color sheenBottom: dark ? "#08ffffff" : "#33ffffff"

    readonly property color accent: focusLayout ? (dark ? "#b49af0" : "#6a47c8") : (dark ? "#89a5ff" : "#375dd8")
    readonly property color accentSoft: focusLayout ? (dark ? "#33926ee4" : "#227a55d6") : (dark ? "#334f7cff" : "#1c2f5be8")
    readonly property color secure: dark ? "#4ade80" : "#1e7a46"
    readonly property color star: "#eab308"
    readonly property color incognito: dark ? "#c084fc" : "#7e22ce"
    readonly property color danger: dark ? "#f87171" : "#dc2626"
}
