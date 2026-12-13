import QtQuick

QtObject {
    id: theme
    property bool dark: false
    property bool focusLayout: false
    // Sade temalar: opak, düz, cam/gradyan yok. Boşsa varsayılan cam görünümü (Açık/Koyu) kullanılır.
    property string tone: ""

    // bg: pencere zemini · strip: sekme şeridi · raised: araç çubuğu, etkin sekme, kartlar · line: çizgiler
    readonly property var tones: ({
        white: { dark: false, bg: "#ffffff", strip: "#f1f3f4", raised: "#ffffff", input: "#f1f3f4",
                 text: "#1f2328", muted: "#5f6368", subtle: "#9aa0a6", line: "#e2e5e8", accent: "#1a73e8" },
        paper: { dark: false, bg: "#f6f1e7", strip: "#ece5d6", raised: "#fbf8f1", input: "#efe8da",
                 text: "#2f2a22", muted: "#6b6152", subtle: "#9a8f7d", line: "#e0d6c2", accent: "#8a5a2b" },
        mist:  { dark: false, bg: "#eceef1", strip: "#e1e4e8", raised: "#f8f9fa", input: "#e6e9ed",
                 text: "#202428", muted: "#5c636b", subtle: "#8a9199", line: "#d4d8dd", accent: "#3b6ea8" },
        sage:  { dark: false, bg: "#edf1ea", strip: "#e1e8dd", raised: "#f7f9f5", input: "#e5ebe1",
                 text: "#232a22", muted: "#5a6656", subtle: "#8b9686", line: "#d3dccd", accent: "#3f7a4f" },
        night: { dark: true,  bg: "#202124", strip: "#18191b", raised: "#2b2c30", input: "#1d1e21",
                 text: "#e3e5e8", muted: "#a0a4aa", subtle: "#72767d", line: "#36373c", accent: "#8ab4f8" },
        black: { dark: true,  bg: "#000000", strip: "#0a0a0b", raised: "#18181a", input: "#111113",
                 text: "#e6e6e6", muted: "#9a9a9a", subtle: "#6a6a6a", line: "#262628", accent: "#8ab4f8" }
    })
    readonly property var t: tones[tone] || null
    function soft(c, a) { const k = Qt.color(c); return Qt.rgba(k.r, k.g, k.b, a) }

    // LifeOS Gün / Gece header and selection colours.
    readonly property color focusChrome: t ? t.raised : dark ? "#fa15141c" : "#faf6f4fb"
    readonly property color focusBorder: t ? t.line : dark ? "#ff393247" : "#ffd7cde9"
    readonly property color focusHandle: t ? t.subtle : dark ? "#cbb49af0" : "#b76546b0"

    readonly property color text: t ? t.text : dark ? "#eef0f4" : "#181b20"
    readonly property color muted: t ? t.muted : dark ? "#9ca3af" : "#5b6270"
    readonly property color subtle: t ? t.subtle : dark ? "#6b7280" : "#8c93a0"

    readonly property color canvas: t ? t.bg : dark ? "#101218" : "#f1f3f8"
    readonly property color tabStripBg: t ? t.strip : dark ? "#7510141e" : "#68eef2fc"
    readonly property color toolbarBg: t ? t.raised : dark ? "#9d191e2b" : "#98f9faff"
    readonly property color glass: t ? t.raised : dark ? "#c812141a" : "#c0ffffff"
    readonly property color chrome: toolbarBg
    readonly property color card: t ? t.raised : dark ? "#f21e2129" : "#f7ffffff"
    readonly property color panel: t ? t.input : dark ? "#a91a1e29" : "#a8f6f8fd"
    readonly property color inputBg: t ? t.input : dark ? "#b3101420" : "#bcecf1fa"
    readonly property color inputFocusBg: t ? t.raised : dark ? "#181b22" : "#ffffff"

    readonly property color tabActive: t ? t.raised : focusLayout ? (dark ? "#ff363047" : "#fffefdff") : (dark ? "#f0394358" : "#f9ffffff")
    readonly property color tabActiveBorder: t ? t.line : focusLayout ? focusBorder : (dark ? "#648ea6d4" : "#7f7894b9")
    readonly property color tabIdle: t ? "transparent" : dark ? "#42181d29" : "#34ffffff"
    readonly property color tabIdleBorder: t ? "transparent" : dark ? "#15ffffff" : "#1840597e"
    readonly property color tabHover: t ? (t.dark ? "#14ffffff" : "#0e000000") : dark ? "#3cffffff" : "#9effffff"
    readonly property color privateTab: dark ? "#70462f58" : "#96eee1f9"
    readonly property color hover: t ? (t.dark ? "#16ffffff" : "#0d000000") : dark ? "#19ffffff" : "#12000000"
    readonly property color pressed: t ? (t.dark ? "#26ffffff" : "#1a000000") : dark ? "#30ffffff" : "#20000000"

    readonly property color border: t ? t.line : dark ? "#2cffffff" : "#20000000"
    readonly property color hairline: t ? t.line : dark ? "#18ffffff" : "#14000000"
    readonly property color sheenTop: t ? "transparent" : dark ? "#22ffffff" : "#ccffffff"
    readonly property color sheenBottom: t ? "transparent" : dark ? "#08ffffff" : "#33ffffff"

    readonly property color accent: t ? t.accent : focusLayout ? (dark ? "#b49af0" : "#6a47c8") : (dark ? "#89a5ff" : "#375dd8")
    readonly property color accentSoft: t ? soft(t.accent, t.dark ? 0.22 : 0.12)
                                          : focusLayout ? (dark ? "#33926ee4" : "#227a55d6") : (dark ? "#334f7cff" : "#1c2f5be8")
    readonly property color secure: dark ? "#4ade80" : "#1e7a46"
    readonly property color star: "#eab308"
    readonly property color incognito: dark ? "#c084fc" : "#7e22ce"
    readonly property color danger: dark ? "#f87171" : "#dc2626"
}
