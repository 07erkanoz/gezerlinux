import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

ScrollView {
    id: settingsPage
    required property var hostWindow
    required property var ink
    property string section: ""

    readonly property var api: hostWindow.api
    property bool isDefault: api.default_browser_status()
    readonly property var about: { try { return JSON.parse(api.about_info()) } catch (e) { return ({}) } }
    // Sitelere bildirilen kimlik değil, motorun gerçek Chromium sürümü
    readonly property string chromium: hostWindow.engineChromium

    Component.onCompleted: Qt.callLater(function() {
        const target = section === "home" ? homeTitle : section === "downloads" ? downloadsTitle :
                       section === "about" ? aboutTitle : section === "flow" ? flowTitle : null
        if (target)
            settingsPage.contentItem.contentY = Math.max(0, target.y - 12)
    })

    component Card: Rectangle {
        default property alias content: inner.data
        Layout.fillWidth: true
        implicitHeight: inner.implicitHeight + 28
        radius: 16
        color: settingsPage.ink.glass
        border.color: settingsPage.ink.hairline
        ColumnLayout {
            id: inner
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 10
        }
    }
    component Hint: Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: settingsPage.ink.muted
        font.pixelSize: 12
    }
    component Heading: Label {
        color: settingsPage.ink.text
        font.pixelSize: 16
        font.weight: Font.DemiBold
        Layout.topMargin: 4
    }
    component Toggle: Switch {
        Layout.fillWidth: true
        palette.windowText: settingsPage.ink.text
    }

    Timer {
        id: desktopNotificationTest
        interval: 150
        repeat: true
        property int elapsed: 0
        onTriggered: {
            const result = settingsPage.api.desktop_test_result()
            if (result === 0 && ++elapsed < 40) return
            stop()
            settingsPage.hostWindow.showToast(result === 1 ? "Masaüstü hizmeti bildirimi kabul etti" :
                                              result < 0 ? "Masaüstü bildirim hizmetine ulaşılamadı" :
                                                           "Masaüstü bildirim hizmeti yanıt vermedi")
        }
    }

    contentWidth: availableWidth
    clip: true
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

    ColumnLayout {
        width: Math.min(740, settingsPage.availableWidth - 56)
        x: Math.round((settingsPage.availableWidth - width) / 2)
        spacing: 16

        Item { Layout.preferredHeight: 20 }

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                radius: 13
                color: settingsPage.ink.accentSoft
                Icon { anchors.centerIn: parent; name: "settings"; color: settingsPage.ink.accent; size: 21 }
            }

            Label {
                text: "Ayarlar"
                Layout.fillWidth: true
                color: settingsPage.ink.text
                font.pixelSize: 28
                font.weight: Font.DemiBold
            }

            ControlButton {
                ink: settingsPage.ink
                iconName: "close"
                hint: "Ayarları kapat (Esc)"
                onClicked: settingsPage.hostWindow.settingsOpen = false
            }
        }

        component SessionChoice: RowLayout {
            required property string title
            required property var choices
            required property string preference
            Layout.fillWidth: true
            Label {
                text: parent.title
                Layout.fillWidth: true
                color: settingsPage.ink.text
                wrapMode: Text.WordWrap
            }
            ComboBox {
                Layout.preferredWidth: 205
                model: parent.choices
                textRole: "label"
                valueRole: "value"
                currentIndex: model.findIndex(choice => choice.value === settingsPage.hostWindow[parent.preference])
                Accessible.name: parent.title
                onActivated: {
                    settingsPage.hostWindow[parent.preference] = currentValue
                    settingsPage.hostWindow.savePreferenceNow()
                }
            }
        }

        Label { text: "Görünüm"; color: settingsPage.ink.text; font.pixelSize: 16; font.weight: Font.DemiBold }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: appearance.implicitHeight + 32
            radius: 16
            color: settingsPage.ink.glass
            border.color: settingsPage.ink.hairline

            ColumnLayout {
                id: appearance
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                spacing: 12

                Label {
                    text: "Tarayıcı düzeni"
                    color: settingsPage.ink.text
                    font.pixelSize: 13
                    font.weight: Font.Medium
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: [
                            { value: "classic", title: "Klasik", icon: "monitor" },
                            { value: "focus", title: "Odak", icon: "fullscreen" }
                        ]
                        ControlButton {
                            required property var modelData
                            ink: settingsPage.ink
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            text: modelData.title
                            iconName: modelData.icon
                            chosen: settingsPage.hostWindow.browserLayout === modelData.value
                            onClicked: settingsPage.hostWindow.setBrowserLayout(modelData.value)
                        }
                    }
                }

                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: settingsPage.hostWindow.focusLayout
                          ? "Üst kenara gelerek veya Ctrl+L ile yüzen çubuğu aç. F11 tam ekranı açar ve kapatır."
                          : "Sekmeler ve adres çubuğu üstte sabit kalır. F11 tam ekranı açar ve kapatır."
                    color: settingsPage.ink.muted
                    font.pixelSize: 12
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: settingsPage.ink.hairline }

                Label { text: "Tema"; color: settingsPage.ink.text; font.pixelSize: 13; font.weight: Font.Medium }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: [
                            { value: "system", label: "Sistem", icon: "monitor" },
                            { value: "light", label: "Açık", icon: "sun" },
                            { value: "dark", label: "Koyu", icon: "moon" }
                        ]
                        ControlButton {
                            required property var modelData
                            ink: settingsPage.ink
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            text: modelData.label
                            iconName: modelData.icon
                            chosen: settingsPage.hostWindow.themeMode === modelData.value
                            onClicked: {
                                settingsPage.hostWindow.themeMode = modelData.value
                                settingsPage.hostWindow.savePreferenceNow()
                            }
                        }
                    }
                }

                Toggle {
                    objectName: "themeGlassBlur"
                    text: "Cam blur"
                    checked: settingsPage.hostWindow.realGlassBlur
                    onToggled: {
                        settingsPage.hostWindow.realGlassBlur = checked
                        settingsPage.hostWindow.savePreferenceNow()
                    }
                }
                Hint {
                    text: settingsPage.hostWindow.glassBlurAvailable
                          ? "Klasik ve Odak üst panelinde, seçili temanın rengiyle uygulanır."
                          : "Donanım hızlandırması kapalı. Bu oturumda düz panel kullanılıyor."
                }

                Repeater {
                    model: [
                        { title: "Bulanıklık gücü", preference: "glassBlurAmount", min: 0.15, max: 1.0 },
                        { title: "Cam matlığı", preference: "glassTintOpacity", min: 0.35, max: 0.95 }
                    ]
                    delegate: RowLayout {
                        id: glassSetting
                        required property var modelData
                        Layout.fillWidth: true
                        visible: settingsPage.hostWindow.realGlassBlur && settingsPage.hostWindow.glassBlurAvailable
                        Label {
                            text: glassSetting.modelData.title
                            color: settingsPage.ink.text
                            Layout.preferredWidth: 120
                        }
                        Slider {
                            id: glassSlider
                            Layout.fillWidth: true
                            from: glassSetting.modelData.min
                            to: glassSetting.modelData.max
                            stepSize: 0.01
                            value: settingsPage.hostWindow[glassSetting.modelData.preference]
                            Accessible.name: glassSetting.modelData.title
                            onMoved: {
                                settingsPage.hostWindow[glassSetting.modelData.preference] = value
                                settingsPage.hostWindow.queueSave()
                            }
                        }
                        Label {
                            text: "%" + Math.round(glassSlider.value * 100)
                            color: settingsPage.ink.muted
                            Layout.preferredWidth: 42
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }

                Label {
                    text: "Sade temalar — düz renk, göz yormaz"
                    color: settingsPage.ink.muted
                    font.pixelSize: 12
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    columnSpacing: 10
                    rowSpacing: 10
                    Repeater {
                        model: settingsPage.hostWindow.plainThemes
                        Button {
                            id: toneSample
                            required property var modelData
                            readonly property bool selected: settingsPage.hostWindow.themeMode === modelData.value
                            Layout.fillWidth: true
                            Layout.preferredHeight: 58
                            padding: 3
                            hoverEnabled: true
                            Accessible.name: modelData.label
                            onClicked: {
                                settingsPage.hostWindow.themeMode = modelData.value
                                settingsPage.hostWindow.savePreferenceNow()
                            }
                            background: Rectangle {
                                radius: 11
                                color: toneSample.hovered ? settingsPage.ink.hover : "transparent"
                                border.color: toneSample.selected ? settingsPage.ink.accent : settingsPage.ink.hairline
                                border.width: toneSample.selected ? 2 : 1
                            }
                            contentItem: Rectangle {
                                radius: 8
                                color: toneSample.modelData.bg
                                border.color: toneSample.modelData.dark ? "#33ffffff" : "#1a000000"
                                clip: true
                                // Sekme şeridi + etkin sekme önizlemesi
                                Rectangle {
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                                    height: 15; radius: 7
                                    color: toneSample.modelData.strip
                                    Rectangle {
                                        x: 8; y: 4; width: 34; height: 11; radius: 4
                                        color: toneSample.modelData.bg
                                    }
                                }
                                Rectangle {
                                    anchors { right: parent.right; bottom: parent.bottom; margins: 7 }
                                    width: 10; height: 10; radius: 5
                                    color: toneSample.modelData.accent
                                }
                                Label {
                                    anchors { left: parent.left; bottom: parent.bottom; margins: 6 }
                                    text: toneSample.modelData.label
                                    color: toneSample.modelData.dark ? "#e6e6e6" : "#202428"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: settingsPage.ink.hairline }

                Label { text: "Arka plan"; color: settingsPage.ink.text; font.pixelSize: 13; font.weight: Font.Medium }
                Label {
                    visible: !!settingsPage.hostWindow.themeTone
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "Sade temada arka plan düz renktir. Arka plan seçmek için Sistem, Açık ya da Koyu temaya geç."
                    color: settingsPage.ink.muted
                    font.pixelSize: 12
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    columnSpacing: 10
                    rowSpacing: 10

                    Repeater {
                        model: settingsPage.hostWindow.backgrounds
                        Button {
                            id: sample
                            required property var modelData
                            readonly property bool selected: settingsPage.hostWindow.backgroundId === modelData.id
                            Layout.fillWidth: true
                            Layout.preferredHeight: 64
                            padding: 3
                            hoverEnabled: true
                            Accessible.name: modelData.label
                            onClicked: settingsPage.hostWindow.selectBackground(modelData.id)
                            background: Rectangle {
                                radius: 11
                                color: sample.hovered ? settingsPage.ink.hover : "transparent"
                                border.color: sample.selected ? settingsPage.ink.accent :
                                              sample.visualFocus ? settingsPage.ink.muted : settingsPage.ink.hairline
                                border.width: sample.selected ? 2 : 1
                            }
                            contentItem: Rectangle {
                                radius: 8
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: sample.modelData.colors[0] }
                                    GradientStop { position: 0.55; color: sample.modelData.colors[1] }
                                    GradientStop { position: 1; color: sample.modelData.colors[2] }
                                }
                                Label {
                                    anchors { left: parent.left; bottom: parent.bottom; margins: 6 }
                                    text: sample.modelData.label
                                    color: sample.modelData.light ? "#151924" : "#ffffff"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                }

                ControlButton {
                    ink: settingsPage.ink
                    iconName: "image"
                    text: settingsPage.hostWindow.backgroundId === "image" ? "Görseli değiştir…" : "Görsel seç…"
                    chosen: settingsPage.hostWindow.backgroundId === "image"
                    onClicked: settingsPage.hostWindow.chooseWallpaper()
                }
            }
        }

        Heading { text: "Açılış ve çıkış" }
        Card {
            SessionChoice {
                title: "Açılışta göster"
                preference: "startupTabs"
                choices: [{ label: "Ana sayfa", value: "home" }, { label: "Kaldığın sekme", value: "resume" }]
            }
            SessionChoice {
                title: "Geri gelen sekmeleri yükle"
                preference: "restoreTabs"
                choices: [{ label: "Seçildiğinde", value: "lazy" }, { label: "Açılışta sırayla", value: "eager" }]
            }
            SessionChoice {
                title: "Çıkışta açık sekmeler"
                preference: "exitTabs"
                choices: [{ label: "Sakla", value: "remember" }, { label: "Kapat", value: "discard" },
                          { label: "Her çıkışta sor", value: "ask" }]
            }
            Hint { text: "Gizli sekmeler oturuma kaydedilmez. Bellek sınırı dolarsa kalan sekmeler seçildiğinde yüklenir." }
        }

        Heading { text: "Bildirimler" }
        Card {
            Label { text: "AvukatOS"; color: settingsPage.ink.text; font.weight: Font.DemiBold }
            Hint { text: settingsPage.hostWindow.avukatosNotificationStatus }
            Hint { text: "AvukatOS içinden bu cihazı bağla. Web sitesi bildirim izinlerini adres çubuğundaki site denetiminden yönetebilirsin." }
            ControlButton {
                ink: settingsPage.ink
                text: "Test bildirimi gönder"
                enabled: !desktopNotificationTest.running
                onClicked: {
                    settingsPage.api.test_desktop_notification()
                    desktopNotificationTest.elapsed = 0
                    desktopNotificationTest.start()
                }
            }
        }

        Heading { id: homeTitle; text: "Ana sayfa" }
        Card {
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Rectangle {
                    Layout.preferredWidth: 132
                    Layout.preferredHeight: 76
                    radius: 10
                    clip: true
                    color: settingsPage.ink.panel
                    border.color: settingsPage.ink.hairline
                    Image {
                        anchors.fill: parent
                        source: settingsPage.hostWindow.homeImageUrl
                        sourceSize: Qt.size(264, 152)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        visible: status === Image.Ready
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: settingsPage.hostWindow.homeImageUrl.toString() !== ""
                        color: Qt.rgba(0, 0, 0, settingsPage.hostWindow.homeDim)
                        radius: 10
                    }
                    HorizonScene {
                        anchors.fill: parent
                        visible: settingsPage.hostWindow.homeHorizon
                        dark: settingsPage.hostWindow.dark
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: settingsPage.hostWindow.homeImageUrl.toString() === "" && !settingsPage.hostWindow.homeHorizon
                        name: "image"
                        size: 24
                        color: settingsPage.ink.muted
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Label { text: "Arka plan görseli"; color: settingsPage.ink.text; font.pixelSize: 13; font.weight: Font.Medium }
                    RowLayout {
                        spacing: 6
                        ControlButton {
                            ink: settingsPage.ink
                            iconName: "image"
                            text: settingsPage.hostWindow.homeImage.toString() ? "Değiştir…" : "Görsel seç…"
                            chosen: true
                            onClicked: settingsPage.hostWindow.chooseHomeImage()
                        }
                        ControlButton {
                            ink: settingsPage.ink
                            visible: settingsPage.hostWindow.homeImage.toString() !== ""
                            iconName: "image-off"
                            text: "Kaldır"
                            onClicked: settingsPage.hostWindow.setHomeImage("")
                        }
                        ControlButton {
                            ink: settingsPage.ink
                            visible: settingsPage.hostWindow.homeImage.toString() === "" && settingsPage.hostWindow.wallpaperUrl.toString() !== ""
                            iconName: "monitor"
                            text: "Masaüstü duvar kâğıdı"
                            onClicked: settingsPage.hostWindow.setHomeImage(settingsPage.hostWindow.wallpaperUrl)
                        }
                    }
                    RowLayout {
                        visible: settingsPage.hostWindow.homeImage.toString() === ""
                        spacing: 6
                        ControlButton {
                            ink: settingsPage.ink
                            text: "Ufuk manzarası"
                            chosen: settingsPage.hostWindow.homeHorizon
                            onClicked: settingsPage.hostWindow.setHomeScene("horizon")
                        }
                        ControlButton {
                            ink: settingsPage.ink
                            text: "Düz"
                            chosen: !settingsPage.hostWindow.homeHorizon
                            onClicked: settingsPage.hostWindow.setHomeScene("plain")
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                enabled: settingsPage.hostWindow.homeImageUrl.toString() !== ""
                Label { text: "Karartma"; color: settingsPage.ink.text; font.pixelSize: 13 }
                Slider {
                    Layout.fillWidth: true
                    from: 0; to: 0.7; stepSize: 0.05
                    value: settingsPage.hostWindow.homeDim
                    onMoved: { settingsPage.hostWindow.homeDim = value; settingsPage.hostWindow.queueSave() }
                }
                Label { text: Math.round(settingsPage.hostWindow.homeDim * 100) + "%"; color: settingsPage.ink.muted; font.pixelSize: 12 }
            }
            Toggle {
                text: "Saat, tarih ve selamlama"
                checked: settingsPage.hostWindow.homeClock
                onToggled: { settingsPage.hostWindow.homeClock = checked; settingsPage.hostWindow.queueSave() }
            }
            Label {
                Layout.topMargin: 6
                text: "Ana sayfada göster"
                color: settingsPage.ink.text; font.pixelSize: 13; font.weight: Font.Medium
            }
            Toggle {
                text: "Diğer cihazlarda kaldığın yer"
                checked: settingsPage.hostWindow.homeSections["continue"] !== false
                onToggled: settingsPage.hostWindow.setHomeSection("continue", checked)
            }
            Toggle {
                text: "Açık sekmeler"
                checked: settingsPage.hostWindow.homeSections.tabs !== false
                onToggled: settingsPage.hostWindow.setHomeSection("tabs", checked)
            }
            Toggle {
                text: "Yer imleri"
                checked: settingsPage.hostWindow.homeSections.bookmarks !== false
                onToggled: settingsPage.hostWindow.setHomeSection("bookmarks", checked)
            }
            Toggle {
                text: "Kayıtlı yan yana düzenler"
                checked: settingsPage.hostWindow.homeSections.layouts !== false
                onToggled: settingsPage.hostWindow.setHomeSection("layouts", checked)
            }
            Toggle {
                text: "Açık sekmelerimi eşleşmiş cihazlarımla paylaş (onlarda \"kaldığın yer\" olarak görünür)"
                checked: settingsPage.hostWindow.shareTabs
                onToggled: { settingsPage.hostWindow.shareTabs = checked; settingsPage.hostWindow.saveNow() }
            }
            ControlButton {
                ink: settingsPage.ink
                visible: settingsPage.hostWindow.hiddenContinue.length > 0
                iconName: "retry"
                text: "Gizlenen \"kaldığın yer\" sekmelerini geri getir"
                onClicked: { settingsPage.hostWindow.hiddenContinue = []; settingsPage.hostWindow.queueSave() }
            }
            ControlButton {
                ink: settingsPage.ink
                visible: settingsPage.hostWindow.hiddenShortcuts.length > 0
                iconName: "retry"
                text: "Kaldırılan hazır kısayolları geri getir"
                onClicked: { settingsPage.hostWindow.hiddenShortcuts = []; settingsPage.hostWindow.queueSave() }
            }
        }

        Heading { text: "Genel" }
        Card {
            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Label { text: "Yer imlerini içe aktar"; color: settingsPage.ink.text; font.pixelSize: 14; font.weight: Font.Medium }
                    Hint { text: "Chrome, Brave, Edge, Opera, Vivaldi, Firefox, Zen ve diğerleri bu bilgisayarda kendiliğinden bulunur." }
                }
                ControlButton {
                    ink: settingsPage.ink
                    iconName: "bookmarks"
                    text: "Tarayıcıları tara"
                    onClicked: settingsPage.hostWindow.openImport()
                }
            }
            Label { text: "Arama motoru"; color: settingsPage.ink.text; font.pixelSize: 13; font.weight: Font.Medium }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: [
                        { id: "google", label: "Google" }, { id: "duckduckgo", label: "DuckDuckGo" },
                        { id: "bing", label: "Bing" }, { id: "yandex", label: "Yandex" },
                        { id: "startpage", label: "Startpage" }, { id: "brave", label: "Brave" }
                    ]
                    ControlButton {
                        required property var modelData
                        ink: settingsPage.ink
                        text: modelData.label
                        chosen: settingsPage.hostWindow.searchEngine === modelData.id
                        onClicked: settingsPage.hostWindow.setSearchEngine(modelData.id)
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: settingsPage.ink.hairline }
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Icon { name: settingsPage.isDefault ? "check" : "globe"; size: 18; color: settingsPage.isDefault ? settingsPage.ink.secure : settingsPage.ink.accent }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Label {
                        text: settingsPage.isDefault ? "Gezer varsayılan tarayıcı" : "Gezer varsayılan tarayıcı değil"
                        color: settingsPage.ink.text; font.pixelSize: 13; font.weight: Font.Medium
                    }
                    Hint { text: "Varsayılan olunca diğer uygulamalardaki bağlantılar, giriş (OAuth) yönlendirmeleri ve HTML dosyaları Gezer'de açılır." }
                }
                ControlButton {
                    ink: settingsPage.ink
                    visible: !settingsPage.isDefault
                    chosen: true
                    text: "Varsayılan yap"
                    onClicked: {
                        settingsPage.api.make_default_browser()
                        settingsPage.isDefault = settingsPage.api.default_browser_status()
                        settingsPage.hostWindow.showToast(settingsPage.isDefault ? "Gezer artık varsayılan tarayıcı" : "Varsayılan tarayıcı ayarlanamadı")
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: settingsPage.ink.hairline }
            Toggle {
                text: "Yer imleri çubuğunu göster (Ctrl+Shift+O: tüm yer imleri)"
                checked: settingsPage.hostWindow.bookmarksBar
                onToggled: { settingsPage.hostWindow.bookmarksBar = checked; settingsPage.hostWindow.queueSave() }
            }
        }

        Heading { id: downloadsTitle; text: "İndirmeler" }
        Card {
            Toggle {
                text: "Büyük dosyaları hızlandırılmış (çok parçalı) indir"
                checked: settingsPage.hostWindow.fastDownloads
                onToggled: { settingsPage.hostWindow.fastDownloads = checked; settingsPage.hostWindow.queueSave() }
            }
            RowLayout {
                Layout.fillWidth: true
                enabled: settingsPage.hostWindow.fastDownloads
                Label { text: "Bağlantı sayısı"; color: settingsPage.ink.text; font.pixelSize: 13 }
                Slider {
                    Layout.fillWidth: true
                    from: 1; to: 16; stepSize: 1
                    value: settingsPage.hostWindow.downloadConnections
                    onMoved: settingsPage.hostWindow.setDownloadConnections(value)
                }
                Label { text: settingsPage.hostWindow.downloadConnections; color: settingsPage.ink.muted; font.pixelSize: 12 }
            }
            Hint { text: "Klasör: " + (settingsPage.about.downloadDir || "") }
            Hint {
                text: settingsPage.about.ytdlp
                      ? ("Sayfalardan video ve ses indirme etkin (yt-dlp" + (settingsPage.about.ffmpeg ? " + ffmpeg)." : "). En iyi kalite ve MP3 için ffmpeg kurun."))
                      : "Sayfalardan video/ses indirmek için LifeOS Mağaza'dan yt-dlp kurun (doğrudan video dosyaları yine indirilebilir)."
                color: settingsPage.about.ytdlp ? settingsPage.ink.muted : settingsPage.ink.danger
            }
        }

        Heading { text: "Performans" }
        Card {
            Toggle {
                text: "Sekme önizlemeleri"
                checked: settingsPage.hostWindow.tabPreviews
                onToggled: { settingsPage.hostWindow.tabPreviews = checked; settingsPage.hostWindow.queueSave() }
            }
            Toggle {
                text: "Kullanılmayan sekmeleri uyut"
                checked: settingsPage.hostWindow.sleepTabs
                onToggled: { settingsPage.hostWindow.sleepTabs = checked; settingsPage.hostWindow.queueSave() }
            }
            RowLayout {
                Layout.fillWidth: true
                enabled: settingsPage.hostWindow.sleepTabs
                Label { text: "Bellekte tutulacak en çok sekme"; color: settingsPage.ink.text; font.pixelSize: 13 }
                Slider {
                    Layout.fillWidth: true
                    from: 3; to: 40; stepSize: 1
                    value: settingsPage.hostWindow.maxLiveTabs
                    onMoved: { settingsPage.hostWindow.maxLiveTabs = value; settingsPage.hostWindow.queueSave() }
                }
                Label { text: settingsPage.hostWindow.maxLiveTabs; color: settingsPage.ink.muted; font.pixelSize: 12 }
            }
            Hint { text: "Sınırı aşan arka plan sekmeleri bellekten boşaltılır, seçilince kaldığı yerden yüklenir. Ses çalan ve sabitlenmiş girişler korunur." }
        }

        Heading { id: flowTitle; text: "Gezer Akış" }
        Card {
            Hint { text: "Bir kez QR ile eşleştir: yer imleri, alıntı ve notlar, açık sekmeler (kaldığın yerden devam et) ve paylaşımlar telefonundaki Gezer ile diğer LifeOS bilgisayarlarında eşitlenir. Eşitleme LifeOS sunucusu (avukathesap.com) üzerinden yapılır; içerik cihazda şifrelenir, sunucu okuyamaz." }
            ControlButton {
                ink: settingsPage.ink
                iconName: "flow"
                text: "Akış ve cihazları aç"
                chosen: true
                onClicked: { settingsPage.hostWindow.settingsOpen = false; settingsPage.hostWindow.openFlow(2) }
            }
        }

        Heading { text: "Şifreler" }
        ControlButton {
            ink: settingsPage.ink
            text: "Şifre kasasını aç"
            iconName: "key"
            alignLeft: true
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            onClicked: settingsPage.hostWindow.openVault()
        }

        Heading { id: aboutTitle; text: "Hakkında" }
        Card {
            RowLayout {
                spacing: 14
                Image {
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    source: settingsPage.hostWindow.logoUrl
                    sourceSize: Qt.size(112, 112)
                    fillMode: Image.PreserveAspectFit
                }
                ColumnLayout {
                    spacing: 2
                    Label { text: "Gezer"; color: settingsPage.ink.text; font.pixelSize: 22; font.weight: Font.DemiBold }
                    Label { text: "LifeOS Linux için web tarayıcısı · sürüm " + (settingsPage.about.version || ""); color: settingsPage.ink.muted; font.pixelSize: 12 }
                }
            }
            GridLayout {
                columns: 2
                columnSpacing: 16
                rowSpacing: 4
                Label { text: "Sistem"; color: settingsPage.ink.muted; font.pixelSize: 12 }
                Label { text: settingsPage.about.os || "Linux"; color: settingsPage.ink.text; font.pixelSize: 12 }
                Label { text: "Web motoru"; color: settingsPage.ink.muted; font.pixelSize: 12 }
                Label { text: "Chromium " + settingsPage.chromium + " (Qt WebEngine)"; color: settingsPage.ink.text; font.pixelSize: 12 }
                Label { text: "Arayüz"; color: settingsPage.ink.muted; font.pixelSize: 12 }
                Label { text: "Rust + Qt Quick"; color: settingsPage.ink.text; font.pixelSize: 12 }
                Label { text: "Ayarlar klasörü"; color: settingsPage.ink.muted; font.pixelSize: 12 }
                Label { text: settingsPage.about.configDir || ""; color: settingsPage.ink.text; font.pixelSize: 12; elide: Text.ElideMiddle; Layout.maximumWidth: 420 }
            }
            Hint { text: "Gezer'in kendi sunucusu yoktur. Geçmiş, yer imleri, şifreler ve notlar bu bilgisayarda saklanır. Güncellemeler LifeOS Mağaza üzerinden gelir. Site simgeleri bir kez indirilip önbelleğe alınır." }
            RowLayout {
                spacing: 6
                ControlButton { ink: settingsPage.ink; iconName: "globe"; text: "lifeos.com.tr"; onClicked: { settingsPage.hostWindow.settingsOpen = false; settingsPage.hostWindow.addTab("https://lifeos.com.tr/", true, false, false) } }
                ControlButton { ink: settingsPage.ink; iconName: "link"; text: "Kaynak kod"; onClicked: { settingsPage.hostWindow.settingsOpen = false; settingsPage.hostWindow.addTab("https://github.com/07erkanoz/gezer", true, false, false) } }
            }
        }

        Item { Layout.preferredHeight: 24 }
    }
}
