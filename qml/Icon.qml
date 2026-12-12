import QtQuick

Item {
    id: icon
    property string name: ""
    property color color: "#16191e"
    property int size: 16
    property real strokeWidth: 1.65

    implicitWidth: size
    implicitHeight: size
    width: implicitWidth
    height: implicitHeight

    readonly property string hexColor: {
        const r = Math.round(color.r * 255).toString(16).padStart(2, "0")
        const g = Math.round(color.g * 255).toString(16).padStart(2, "0")
        const b = Math.round(color.b * 255).toString(16).padStart(2, "0")
        return "#" + r + g + b
    }

    readonly property string body: {
        switch (name) {
            case "back": return '<path d="M15 18l-6-6 6-6"/>'
            case "forward": return '<path d="M9 18l6-6-6-6"/>'
            case "reload": return '<path d="M21 12a9 9 0 1 1-2.64-6.36"/><path d="M21 3v6h-6"/>'
            case "stop": return '<path d="M18 6L6 18M6 6l12 12"/>'
            case "close": return '<path d="M17 7L7 17M7 7l10 10"/>'
            case "plus": return '<path d="M12 5v14M5 12h14"/>'
            case "sidebar": return '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M9 4v16"/>'
            case "home": return '<path d="M3 10.5L12 3l9 7.5"/><path d="M5 9.5V20a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V9.5"/>'
            case "lock": return '<rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>'
            case "settings": return '<circle cx="12" cy="12" r="3"/><path d="M10 3h4l.6 2.5 1.5.9 2.5-.7 2 3.5-1.9 1.8v2l1.9 1.8-2 3.5-2.5-.7-1.5.9L14 21h-4l-.6-2.5-1.5-.9-2.5.7-2-3.5 1.9-1.8v-2L3.4 9.2l2-3.5 2.5.7 1.5-.9z"/>'
            case "monitor": return '<rect x="3" y="4" width="18" height="13" rx="2"/><path d="M12 17v4M8 21h8"/>'
            case "image": return '<rect x="3" y="3" width="18" height="18" rx="3"/><circle cx="9" cy="9" r="1.5"/><path d="m4 17 5-4 3 2 4-5 4 5"/>'
            case "mail": return '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m4 7 8 6 8-6"/>'
            case "scales": return '<path d="M12 3v17M7 21h10M4 7h16M5 7l-3 7h6L5 7Zm14 0-3 7h6l-3-7ZM2 14a3 3 0 0 0 6 0m8 0a3 3 0 0 0 6 0"/>'
            case "courthouse": return '<path d="M3 9h18L12 3 3 9Zm2 1v7m5-7v7m4-7v7m5-7v7M4 18h16M2 21h20"/>'
            case "warning": return '<path d="M12 9v4M12 17h.01"/><path d="M10.3 3.9L1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/>'
            case "search": return '<circle cx="11" cy="11" r="7"/><path d="M21 21l-4.35-4.35"/>'
            case "star": return '<path d="M12 2.8l2.9 5.9 6.5.9-4.7 4.6 1.1 6.5L12 17.6 6.2 20.7l1.1-6.5-4.7-4.6 6.5-.9z"/>'
            case "star-filled": return '<path fill="currentColor" d="M12 2.8l2.9 5.9 6.5.9-4.7 4.6 1.1 6.5L12 17.6 6.2 20.7l1.1-6.5-4.7-4.6 6.5-.9z"/>'
            case "reader": return '<path d="M12 6C9 4 6 4 3 5v13c3-1 6-1 9 1 3-2 6-2 9-1V5c-3-1-6-1-9 1v13"/>'
            case "key": return '<circle cx="8" cy="15" r="4"/><path d="M11 12l9-9M17 6l2 2M14.5 8.5l2 2"/>'
            case "incognito": return '<path d="M3 11h18"/><path d="M5 11l1.8-5.2A2 2 0 0 1 8.7 4.5h6.6a2 2 0 0 1 1.9 1.3L19 11"/><circle cx="8" cy="16.5" r="2.5"/><circle cx="16" cy="16.5" r="2.5"/><path d="M10.5 16.5h3"/>'
            case "split": return '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M12 4v16"/>'
            case "download": return '<path d="M12 4v11"/><path d="M7 11l5 5 5-5"/><path d="M5 20h14"/>'
            case "extensions": return '<path d="M14 4a2 2 0 1 1 4 0v2h2a1 1 0 0 1 1 1v4h-2a2 2 0 1 0 0 4h2v4a1 1 0 0 1-1 1h-4v-2a2 2 0 1 0-4 0v2H5a1 1 0 0 1-1-1v-4h2a2 2 0 1 0 0-4H4V7a1 1 0 0 1 1-1h5V4a2 2 0 1 1 4 0"/>'
            case "shield": return '<path d="M12 3l7 3v5c0 5-3.5 8.5-7 10-3.5-1.5-7-5-7-10V6l7-3z"/>'
            case "sun": return '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>'
            case "moon": return '<path d="M20.5 14.5A8.5 8.5 0 1 1 9.5 3.5a6.8 6.8 0 0 0 11 11z"/>'
            case "history": return '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l3 2"/>'
            case "note": return '<path d="M6 3h9l5 5v13a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z"/><path d="M14 3v6h6M8 13h8M8 17h5"/>'
            case "bell": return '<path d="M18 8a6 6 0 0 0-12 0c0 7-3 8-3 8h18s-3-1-3-8"/><path d="M13.7 21a2 2 0 0 1-3.4 0"/>'
            case "trash": return '<path d="M4 7h16M10 11v6M14 11v6M6 7l1 13a1 1 0 0 0 1 1h8a1 1 0 0 0 1-1l1-13M9 7V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v3"/>'
            case "copy": return '<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15H4a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v1"/>'
            case "volume": return '<path d="M11 5L6 9H3v6h3l5 4V5z"/><path d="M15.5 8.5a5 5 0 0 1 0 7M18.5 6a8.5 8.5 0 0 1 0 12"/>'
            case "mute": return '<path d="M11 5L6 9H3v6h3l5 4V5z"/><path d="M22 9l-6 6M16 9l6 6"/>'
            case "minimize": return '<path d="M5 12h14"/>'
            case "fullscreen": return '<path d="M9 3H3v6m12-6h6v6M3 15v6h6m12-6v6h-6"/>'
            case "fullscreen-exit": return '<path d="M3 9h6V3m12 6h-6V3M9 21v-6H3m12 6v-6h6"/>'
            case "maximize": return '<rect x="5" y="5" width="14" height="14" rx="1.5"/>'
            case "restore": return '<rect x="5" y="8" width="11" height="11" rx="1.5"/><path d="M8 8V6a1 1 0 0 1 1-1h9a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1h-2"/>'
            case "globe": return '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18"/>'
            case "workspace": return '<rect x="3" y="3" width="8" height="8" rx="2"/><rect x="13" y="3" width="8" height="8" rx="2"/><rect x="3" y="13" width="8" height="8" rx="2"/><rect x="13" y="13" width="8" height="8" rx="2"/>'
            case "pdf": return '<path d="M6 3h9l5 5v13a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z"/><path d="M14 3v6h6"/>'
            case "bookmarks": return '<path d="M6 3h12a1 1 0 0 1 1 1v17l-7-4.5L5 21V4a1 1 0 0 1 1-1z"/>'
            case "video": return '<rect x="2.5" y="5.5" width="14" height="13" rx="2.5"/><path d="M16.5 10l5-3v10l-5-3"/>'
            case "music": return '<path d="M9 18V5l11-2v13"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="17.5" cy="16" r="2.5"/>'
            case "file": return '<path d="M6 3h8l5 5v13a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z"/><path d="M14 3v5h5"/>'
            case "archive": return '<rect x="3" y="4" width="18" height="5" rx="1"/><path d="M5 9v10a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V9M10 13h4"/>'
            case "app": return '<rect x="4" y="4" width="16" height="16" rx="4"/><path d="M9 12h6M12 9v6"/>'
            case "pause": return '<path d="M8 5v14M16 5v14"/>'
            case "play": return '<path d="M7 4.5v15l12-7.5z"/>'
            case "folder": return '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'
            case "flow": return '<path d="M4 7h11a4 4 0 0 1 0 8H8"/><path d="M11 12l-3 3 3 3"/><circle cx="4" cy="7" r="1.5"/>'
            case "devices": return '<rect x="2" y="4" width="14" height="10" rx="1.5"/><path d="M6 18h6M9 14v4"/><rect x="17" y="8" width="5" height="11" rx="1.2"/>'
            case "phone": return '<rect x="7" y="2.5" width="10" height="19" rx="2.2"/><path d="M11 18.5h2"/>'
            case "share": return '<circle cx="18" cy="5" r="2.5"/><circle cx="6" cy="12" r="2.5"/><circle cx="18" cy="19" r="2.5"/><path d="M8.2 10.8l7.6-4.4M8.2 13.2l7.6 4.4"/>'
            case "link": return '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1"/><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"/>'
            case "send": return '<path d="M21 3L10 14"/><path d="M21 3l-7 18-4-7-7-4z"/>'
            case "retry": return '<path d="M3 12a9 9 0 0 1 15.4-6.4L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-15.4 6.4L3 16"/><path d="M3 21v-5h5"/>'
            case "focus": return '<path d="M4 9V5a1 1 0 0 1 1-1h4M15 4h4a1 1 0 0 1 1 1v4M20 15v4a1 1 0 0 1-1 1h-4M9 20H5a1 1 0 0 1-1-1v-4"/><circle cx="12" cy="12" r="2.5"/>'
            case "speed": return '<path d="M4 18a8 8 0 1 1 16 0"/><path d="M12 18l4-6"/>'
            case "check": return '<path d="M5 12.5l4.5 4.5L19 7.5"/>'
            case "info": return '<circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5h.01"/>'
            case "qr": return '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3h-3zM20 14v.01M14 20h.01M17 17h4v4h-4"/>'
            case "image-off": return '<rect x="3" y="3" width="18" height="18" rx="3"/><path d="M4 4l16 16"/>'
            default: return '<circle cx="12" cy="12" r="6"/>'
        }
    }

    Image {
        anchors.fill: parent
        sourceSize: Qt.size(icon.size * 2, icon.size * 2)
        fillMode: Image.PreserveAspectFit
        source: icon.name === "" ? "" :
            "data:image/svg+xml;utf8," + encodeURIComponent(
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" color="'
                + icon.hexColor + '" stroke="' + icon.hexColor + '" stroke-width="' + icon.strokeWidth
                + '" stroke-linecap="round" stroke-linejoin="round">' + icon.body + '</svg>'
            )
    }
}
