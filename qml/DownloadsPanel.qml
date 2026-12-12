import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtWebEngine

// İndirme yöneticisi: çok parçalı indirmeler, tarayıcı indirmeleri, medya (yt-dlp) ve geçmiş.
Item {
    id: panel
    required property var hostWindow
    required property var ink

    property string category: "all"
    property string stateFilter: "all"

    readonly property var categories: [
        { id: "all", label: "Tümü", icon: "download" },
        { id: "video", label: "Video", icon: "video" },
        { id: "audio", label: "Müzik", icon: "music" },
        { id: "doc", label: "Belge", icon: "file" },
        { id: "archive", label: "Arşiv", icon: "archive" },
        { id: "app", label: "Program", icon: "app" },
        { id: "image", label: "Resim", icon: "image" }
    ]

    function categoryOf(name) {
        const ext = (name || "").split(".").pop().toLowerCase()
        if (["mp4", "mkv", "webm", "avi", "mov", "m4v", "flv", "3gp", "ts", "wmv"].includes(ext)) return "video"
        if (["mp3", "m4a", "aac", "flac", "wav", "ogg", "opus", "wma"].includes(ext)) return "audio"
        if (["pdf", "doc", "docx", "odt", "xls", "xlsx", "ods", "ppt", "pptx", "odp", "txt", "rtf", "udf", "epub", "csv", "md"].includes(ext)) return "doc"
        if (["zip", "rar", "7z", "tar", "gz", "xz", "zst", "bz2", "tgz"].includes(ext)) return "archive"
        if (["deb", "rpm", "appimage", "flatpakref", "exe", "msi", "iso", "img", "apk", "run", "sh", "pkg"].includes(ext)) return "app"
        if (["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp", "heic"].includes(ext)) return "image"
        return "other"
    }

    function iconFor(cat) {
        const found = categories.find(c => c.id === cat)
        return found ? found.icon : "file"
    }

    function human(bytes) {
        if (!bytes || bytes <= 0) return "0 B"
        const units = ["B", "KB", "MB", "GB", "TB"]
        let i = 0
        let v = bytes
        while (v >= 1024 && i < units.length - 1) { v /= 1024; i++ }
        return (v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)) + " " + units[i]
    }

    function duration(sec) {
        if (!sec || sec <= 0) return ""
        const h = Math.floor(sec / 3600)
        const m = Math.floor((sec % 3600) / 60)
        const s = sec % 60
        return (h > 0 ? h + " sa " : "") + (m > 0 ? m + " dk " : "") + (h === 0 ? s + " sn" : "")
    }

    function stateLabel(item) {
        switch (item.state) {
            case "running": return item.kind === "media" ? "Medya indiriliyor" : "İndiriliyor"
            case "queued": return "Sırada"
            case "paused": return "Duraklatıldı"
            case "done": return "Tamamlandı"
            case "error": return item.error || "Hata"
            case "cancelled": return "İptal edildi"
        }
        return item.state
    }

    readonly property var jobs: {
        const all = hostWindow.dlList
        return all.filter(item => {
            if (category !== "all" && categoryOf(item.title) !== category) return false
            if (stateFilter === "active") return ["running", "queued", "paused", "error"].includes(item.state)
            if (stateFilter === "done") return item.state === "done"
            return true
        })
    }
    readonly property var liveBrowserDownloads: hostWindow.downloads.filter(d => d &&
        d.state !== WebEngineDownloadRequest.DownloadCompleted && d.state !== WebEngineDownloadRequest.DownloadCancelled)
    readonly property real totalSpeed: {
        let s = 0
        for (const j of hostWindow.dlList) if (j.state === "running") s += j.speed
        return s
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                Layout.preferredWidth: 38
                Layout.preferredHeight: 38
                radius: 12
                color: panel.ink.accentSoft
                Icon { anchors.centerIn: parent; name: "download"; size: 20; color: panel.ink.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Label { text: "İndirme yöneticisi"; color: panel.ink.text; font.pixelSize: 18; font.weight: Font.DemiBold }
                Label {
                    text: panel.hostWindow.dlActive > 0
                          ? panel.hostWindow.dlActive + " etkin · " + panel.human(panel.totalSpeed) + "/sn"
                          : "Çok parçalı hızlandırılmış indirme"
                    color: panel.ink.muted
                    font.pixelSize: 12
                }
            }
            ControlButton { ink: panel.ink; iconName: "plus"; text: "Adres"; hint: "Adresten indir (Ctrl+Shift+J)"; onClicked: panel.hostWindow.openAddDownload() }
            ControlButton { ink: panel.ink; iconName: "close"; hint: "Kapat"; onClicked: panel.hostWindow.closeDownloads() }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ControlButton { ink: panel.ink; iconName: "pause"; iconSize: 14; text: "Tümünü duraklat"; textSize: 12; onClicked: { panel.hostWindow.api.dl_pause_all(); panel.hostWindow.refreshDownloads() } }
            ControlButton { ink: panel.ink; iconName: "play"; iconSize: 14; text: "Sürdür"; textSize: 12; onClicked: { panel.hostWindow.api.dl_resume_all(); panel.hostWindow.refreshDownloads() } }
            Item { Layout.fillWidth: true }
            ControlButton { ink: panel.ink; iconName: "trash"; iconSize: 14; text: "Bitenleri temizle"; textSize: 12; onClicked: { panel.hostWindow.api.dl_clear_finished(); panel.hostWindow.refreshDownloads() } }
        }

        // Kategori çipleri
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: panel.categories
                ControlButton {
                    required property var modelData
                    ink: panel.ink
                    iconName: modelData.icon
                    iconSize: 13
                    textSize: 12
                    text: modelData.label
                    implicitHeight: 28
                    radius: 14
                    chosen: panel.category === modelData.id
                    onClicked: panel.category = modelData.id
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [{ id: "all", label: "Hepsi" }, { id: "active", label: "Süren" }, { id: "done", label: "Biten" }]
                ControlButton {
                    required property var modelData
                    ink: panel.ink
                    textSize: 12
                    implicitHeight: 26
                    text: modelData.label
                    chosen: panel.stateFilter === modelData.id
                    onClicked: panel.stateFilter = modelData.id
                }
            }
        }

        // Tarayıcının kendi yürüttüğü indirmeler (oturum gerektiren, POST ile gelen dosyalar)
        Repeater {
            model: panel.liveBrowserDownloads
            Rectangle {
                id: webRow
                required property var modelData
                readonly property bool running: modelData.state === WebEngineDownloadRequest.DownloadInProgress
                Layout.fillWidth: true
                implicitHeight: webCol.implicitHeight + 20
                radius: 12
                color: panel.ink.panel
                border.color: panel.ink.hairline
                ColumnLayout {
                    id: webCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                    spacing: 5
                    RowLayout {
                        Layout.fillWidth: true
                        Icon { name: panel.iconFor(panel.categoryOf(webRow.modelData.downloadFileName)); size: 18; color: panel.ink.accent }
                        Label { Layout.fillWidth: true; text: webRow.modelData.downloadFileName; color: panel.ink.text; elide: Text.ElideMiddle; font.pixelSize: 13; font.weight: Font.DemiBold }
                        ControlButton {
                            ink: panel.ink
                            visible: webRow.running || webRow.modelData.state === WebEngineDownloadRequest.DownloadInterrupted
                            iconName: webRow.modelData.isPaused || !webRow.running ? "play" : "pause"
                            iconSize: 14
                            hint: webRow.modelData.isPaused || !webRow.running ? "Sürdür" : "Duraklat"
                            onClicked: webRow.modelData.isPaused || !webRow.running ? webRow.modelData.resume() : webRow.modelData.pause()
                        }
                        ControlButton { ink: panel.ink; iconName: "close"; iconSize: 14; hint: "İptal"; onClicked: webRow.modelData.cancel() }
                    }
                    ProgressBar {
                        Layout.fillWidth: true
                        from: 0; to: 1
                        indeterminate: webRow.running && webRow.modelData.totalBytes <= 0
                        value: webRow.modelData.totalBytes > 0 ? webRow.modelData.receivedBytes / webRow.modelData.totalBytes : 0
                    }
                    Label {
                        text: panel.human(webRow.modelData.receivedBytes)
                              + (webRow.modelData.totalBytes > 0 ? " / " + panel.human(webRow.modelData.totalBytes) : "")
                              + " · " + (webRow.modelData.state === WebEngineDownloadRequest.DownloadInterrupted ? "Kesildi — sürdürülebilir"
                                         : webRow.modelData.isPaused ? "Duraklatıldı" : "Tarayıcı indiriyor")
                        color: panel.ink.muted
                        font.pixelSize: 11
                    }
                }
            }
        }

        Label {
            visible: panel.jobs.length === 0 && panel.liveBrowserDownloads.length === 0
            Layout.fillWidth: true
            Layout.topMargin: 30
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "Henüz indirme yok.\nBüyük dosyalar 16 bağlantıya kadar paralel indirilir; duraklatıp istediğin zaman sürdürebilirsin."
            color: panel.ink.muted
            font.pixelSize: 13
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            clip: true
            model: panel.jobs
            reuseItems: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                id: row
                required property var modelData
                readonly property bool running: modelData.state === "running"
                readonly property bool done: modelData.state === "done"
                readonly property real fraction: modelData.total > 0 ? Math.min(1, modelData.received / modelData.total) : 0
                width: ListView.view.width - 8
                implicitHeight: rowCol.implicitHeight + 20
                radius: 12
                color: rowMouse.containsMouse ? panel.ink.hover : panel.ink.panel
                border.color: modelData.state === "error" ? panel.ink.danger : panel.ink.hairline

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    onDoubleClicked: if (row.done) panel.hostWindow.api.dl_open(row.modelData.id)
                }

                ColumnLayout {
                    id: rowCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: 9
                            color: panel.ink.accentSoft
                            Icon {
                                anchors.centerIn: parent
                                name: row.modelData.kind === "media" ? (row.modelData.format === "audio" ? "music" : "video")
                                                                     : panel.iconFor(panel.categoryOf(row.modelData.title))
                                size: 17
                                color: panel.ink.accent
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Label {
                                Layout.fillWidth: true
                                text: row.modelData.title || panel.hostWindow.siteFor(row.modelData.url)
                                color: panel.ink.text
                                elide: Text.ElideMiddle
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            Label {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                color: row.modelData.state === "error" ? panel.ink.danger : panel.ink.muted
                                font.pixelSize: 11
                                text: {
                                    const m = row.modelData
                                    const size = m.total > 0 ? panel.human(m.received) + " / " + panel.human(m.total) : panel.human(m.received)
                                    if (m.state === "running") {
                                        const parts = [size, panel.human(m.speed) + "/sn"]
                                        if (m.eta > 0) parts.push(panel.duration(m.eta) + " kaldı")
                                        if (m.connections > 1) parts.push(m.connections + " bağlantı")
                                        return parts.join(" · ")
                                    }
                                    if (m.state === "done") return panel.human(m.total) + " · " + panel.hostWindow.formatEpoch(m.finished || m.created)
                                    return size + " · " + panel.stateLabel(m)
                                }
                            }
                        }
                        ControlButton {
                            ink: panel.ink
                            visible: ["running", "queued"].includes(row.modelData.state)
                            iconName: "pause"; iconSize: 14; hint: "Duraklat"
                            onClicked: { panel.hostWindow.api.dl_pause(row.modelData.id); panel.hostWindow.refreshDownloads() }
                        }
                        ControlButton {
                            ink: panel.ink
                            visible: ["paused", "error"].includes(row.modelData.state)
                            iconName: row.modelData.state === "error" ? "retry" : "play"; iconSize: 14
                            hint: row.modelData.state === "error" ? "Yeniden dene" : "Sürdür"
                            onClicked: { panel.hostWindow.api.dl_resume(row.modelData.id); panel.hostWindow.refreshDownloads() }
                        }
                        ControlButton {
                            ink: panel.ink
                            visible: row.done
                            iconName: "file"; iconSize: 14; hint: "Dosyayı aç"
                            onClicked: panel.hostWindow.api.dl_open(row.modelData.id)
                        }
                        ControlButton {
                            ink: panel.ink
                            visible: row.done || row.modelData.path !== ""
                            iconName: "folder"; iconSize: 14; hint: "Klasörde göster"
                            onClicked: panel.hostWindow.api.dl_open_folder(row.modelData.id)
                        }
                        ControlButton {
                            ink: panel.ink
                            iconName: ["running", "queued", "paused"].includes(row.modelData.state) ? "close" : "trash"
                            iconSize: 14
                            dangerHover: true
                            hint: ["running", "queued", "paused"].includes(row.modelData.state) ? "İptal et" : "Listeden kaldır"
                            onClicked: {
                                if (["running", "queued", "paused"].includes(row.modelData.state))
                                    panel.hostWindow.api.dl_cancel(row.modelData.id)
                                else
                                    panel.hostWindow.api.dl_remove(row.modelData.id, false)
                                panel.hostWindow.refreshDownloads()
                            }
                        }
                    }

                    // Parça çubuğu: her bağlantının indirdiği bölüm ayrı görünür (IDM gibi).
                    Rectangle {
                        visible: !row.done && row.modelData.state !== "cancelled"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 6
                        radius: 3
                        color: panel.ink.hairline
                        clip: true
                        Rectangle {
                            visible: row.modelData.segments.length === 0
                            height: parent.height
                            radius: 3
                            width: parent.width * row.fraction
                            color: row.modelData.state === "error" ? panel.ink.danger : panel.ink.accent
                        }
                        Repeater {
                            model: row.modelData.segments
                            Rectangle {
                                required property var modelData
                                x: parent.width * modelData[0]
                                width: Math.max(0, parent.width * (modelData[1] - modelData[0]))
                                height: parent.height
                                color: row.running ? panel.ink.accent : panel.ink.muted
                            }
                        }
                    }
                }
            }
        }
    }
}
