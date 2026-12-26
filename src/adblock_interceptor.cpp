#include "adblock_interceptor.h"

#include <QtCore/QByteArray>
#include <QtCore/QEvent>
#include <QtCore/QFile>
#include <QtCore/QLibraryInfo>
#include <QtCore/QTimer>
#include <QtCore/QTranslator>
#include <QtCore/QDate>
#include <QtCore/QDateTime>
#include <QtCore/QHash>
#include <QtCore/QVariant>
#include <QtNetwork/QNetworkCookie>
#include <QtWebEngineCore/QWebEngineCookieStore>
#include <QtGui/QKeyEvent>
#include <QtGui/QSurfaceFormat>
#include <QtQuick/QQuickItem>
#include <QtQuick/QQuickWindow>
#include <QtWebEngineCore/QWebEngineUrlRequestInfo>
#include <QtWebEngineCore/QWebEngineUrlRequestInterceptor>
#include <QtWebEngineQuick/QQuickWebEngineProfile>
#include <QtCore/QCoreApplication>
#include <QtCore/QPointer>
#include <QtCore/QSocketNotifier>

#include <csignal>
#include <fcntl.h>
#include <unistd.h>

extern "C" bool gezer_adblock_should_block(
    const unsigned char *url_ptr,
    size_t url_len,
    const unsigned char *page_ptr,
    size_t page_len,
    const unsigned char *kind_ptr,
    size_t kind_len,
    const unsigned char *method_ptr,
    size_t method_len);

extern "C" void gezer_media_seen(
    const unsigned char *page_ptr,
    size_t page_len,
    const unsigned char *url_ptr,
    size_t url_len,
    bool is_media_request);

namespace {

class GezerAdblockInterceptor final : public QWebEngineUrlRequestInterceptor {
public:
    explicit GezerAdblockInterceptor(QObject *parent = nullptr)
        : QWebEngineUrlRequestInterceptor(parent) {}

    void interceptRequest(QWebEngineUrlRequestInfo &info) override {
        applySiteQuirks(info);
        if (info.resourceType() == QWebEngineUrlRequestInfo::ResourceTypeMainFrame) {
            return;
        }
        const QUrl request = info.requestUrl();
        const QString scheme = request.scheme();
        const bool socket = scheme == QStringLiteral("ws") || scheme == QStringLiteral("wss");
        if (!socket && scheme != QStringLiteral("http") && scheme != QStringLiteral("https")) {
            return;
        }
        if (!socket)
            reportMedia(info, request);
        // toEncoded alan adını da ASCII (punycode) verir; kurallar bu biçimi bekler.
        const QByteArray url = request.toEncoded();
        const QByteArray page = info.firstPartyUrl().toEncoded();
        const QByteArrayView kind = ruleType(info.resourceType());
        const QByteArray method = info.requestMethod();
        const auto bytes = [](const char *p) { return reinterpret_cast<const unsigned char *>(p); };
        if (gezer_adblock_should_block(
                bytes(url.constData()), static_cast<size_t>(url.size()),
                bytes(page.constData()), static_cast<size_t>(page.size()),
                bytes(kind.data()), static_cast<size_t>(kind.size()),
                bytes(method.constData()), static_cast<size_t>(method.size()))) {
            info.block(true);
        }
    }

private:
    // Filtre listelerindeki tür adları ($script, $image, ...).
    static QByteArrayView ruleType(QWebEngineUrlRequestInfo::ResourceType type) {
        using Info = QWebEngineUrlRequestInfo;
        switch (type) {
        case Info::ResourceTypeSubFrame: return "subdocument";
        case Info::ResourceTypeStylesheet: return "stylesheet";
        case Info::ResourceTypeScript:
        case Info::ResourceTypeWorker:
        case Info::ResourceTypeSharedWorker:
        case Info::ResourceTypeServiceWorker: return "script";
        case Info::ResourceTypeImage:
        case Info::ResourceTypeFavicon: return "image";
        case Info::ResourceTypeFontResource: return "font";
        case Info::ResourceTypeObject:
        case Info::ResourceTypePluginResource: return "object";
        case Info::ResourceTypeMedia: return "media";
        case Info::ResourceTypeXhr: return "xmlhttprequest";
        case Info::ResourceTypePing: return "ping";
        case Info::ResourceTypeCspReport: return "csp_report";
        case Info::ResourceTypeWebSocket: return "websocket";
        default: return "other";
        }
    }

    // Site uyumluluk kuralları: bazı siteler QtWebEngine tabanlı tarayıcıları adıyla reddeder.
    // qutebrowser'ın varsayılan "site_specific_quirks" listesiyle aynı yaklaşım
    // (qutebrowser/browser/webengine/webenginesettings.py, issue #5182). Kural sayfanın
    // isteğin gittiği adrese göre uygulanır.
    struct SiteQuirk {
        const char *host;       // tam alan adı ya da ".ornek.com" ile alt alanlar
        bool firefox;           // Firefox kimliği
    };
    // Güncel Firefox sürümü: 146 (2025-12-09) ve sonra her dört haftada bir yeni sürüm.
    // Google eski Firefox sürümlerini de reddettiği için sabit yazılmaz. QML'deki
    // firefoxUserAgent() ile aynı hesap.
    static QByteArray firefoxUa() {
        const qint64 days = QDate(2025, 12, 9).daysTo(QDate::currentDate());
        const int major = 146 + int(qMax<qint64>(0, days) / 28);
        return QByteArrayLiteral("Mozilla/5.0 (X11; Linux x86_64; rv:") + QByteArray::number(major) +
               QByteArrayLiteral(".0) Gecko/20100101 Firefox/") + QByteArray::number(major) +
               QByteArrayLiteral(".0");
    }
    static bool hostMatches(const QString &host, const char *rule) {
        const QLatin1StringView r(rule);
        if (r.startsWith(QLatin1Char('.')))
            return host.endsWith(r) || host == r.mid(1);
        return host == r;
    }
    static void applySiteQuirks(QWebEngineUrlRequestInfo &info) {
        // Google hesabı girişi: "Bu tarayıcı veya uygulama güvenli olmayabilir" engeli.
        static const SiteQuirk quirks[] = {
            {"accounts.google.com", true},
        };
        // qutebrowser gibi yalnız hedefi bu alan olan isteklerde: sayfanın diğer sunuculara
        // giden istekleri ve sayfa içi JavaScript motorun gerçek kimliğini taşır.
        const QString page = info.requestUrl().host();
        if (page.isEmpty())
            return;
        for (const SiteQuirk &q : quirks) {
            if (hostMatches(page, q.host)) {
                if (q.firefox) {
                    static const QByteArray ua = firefoxUa();
                    info.setHttpHeader(QByteArrayLiteral("User-Agent"), ua);
                }
                return;
            }
        }
    }

    // Video / ses isteklerini indirme yöneticisine bildirir. Yalnız medya türündeki
    // istekler ve medya uzantılı adresler Rust tarafına geçer; diğerleri burada elenir.
    static void reportMedia(const QWebEngineUrlRequestInfo &info, const QUrl &request) {
        const bool mediaType = info.resourceType() == QWebEngineUrlRequestInfo::ResourceTypeMedia;
        if (!mediaType) {
            const QString path = request.path();
            const qsizetype dot = path.lastIndexOf(QLatin1Char('.'));
            if (dot < 0 || path.size() - dot > 6) {
                return;
            }
            static const QStringList exts = {
                QStringLiteral("mp4"), QStringLiteral("webm"), QStringLiteral("mkv"), QStringLiteral("mov"),
                QStringLiteral("m4v"), QStringLiteral("mp3"), QStringLiteral("m4a"), QStringLiteral("aac"),
                QStringLiteral("ogg"), QStringLiteral("opus"), QStringLiteral("flac"), QStringLiteral("wav"),
                QStringLiteral("m3u8"), QStringLiteral("mpd"), QStringLiteral("ogv"), QStringLiteral("oga"),
                QStringLiteral("flv"), QStringLiteral("3gp"), QStringLiteral("weba")};
            if (!exts.contains(path.mid(dot + 1).toLower())) {
                return;
            }
        }
        const QByteArray page = info.firstPartyUrl().toEncoded();
        const QByteArray url = request.toEncoded();
        gezer_media_seen(reinterpret_cast<const unsigned char *>(page.constData()),
                         static_cast<size_t>(page.size()),
                         reinterpret_cast<const unsigned char *>(url.constData()),
                         static_cast<size_t>(url.size()),
                         mediaType);
    }
};

// Kalıcı profilin çerezlerinin bellek içi kopyası. Chromium çerezleri kendi deposunda
// tutar; indirme yöneticisi (ayrı HTTP istemcisi) oturum gerektiren dosyalar için
// aynı çerezleri bu kopyadan alır.
class CookieJar final : public QObject {
public:
    CookieJar(QWebEngineCookieStore *store, QObject *parent) : QObject(parent) {
        connect(store, &QWebEngineCookieStore::cookieAdded, this, [this](const QNetworkCookie &c) {
            cookies.insert(keyOf(c), c);
        });
        connect(store, &QWebEngineCookieStore::cookieRemoved, this, [this](const QNetworkCookie &c) {
            cookies.remove(keyOf(c));
        });
        store->loadAllCookies();
    }

    // RFC 6265 5.1.4: "/app" çerezi "/app" ve "/app/..." yoluna gider, "/app2" yoluna gitmez.
    static bool pathMatches(const QString &request, const QString &cookie) {
        if (!request.startsWith(cookie))
            return false;
        return request.size() == cookie.size() || cookie.endsWith(QLatin1Char('/')) ||
               request.at(cookie.size()) == QLatin1Char('/');
    }

    QString headerFor(const QUrl &url) const {
        const QString host = url.host().toLower();
        const QString path = url.path().isEmpty() ? QStringLiteral("/") : url.path();
        const bool secure = url.scheme() == QStringLiteral("https");
        const QDateTime now = QDateTime::currentDateTimeUtc();
        QStringList parts;
        for (const QNetworkCookie &c : cookies) {
            QString domain = c.domain().toLower();
            while (domain.startsWith(QLatin1Char('.'))) {
                domain.remove(0, 1);
            }
            if (domain.isEmpty() || !(host == domain || host.endsWith(QLatin1Char('.') + domain))) {
                continue;
            }
            if (!pathMatches(path, c.path().isEmpty() ? QStringLiteral("/") : c.path())) {
                continue;
            }
            if (c.isSecure() && !secure) {
                continue;
            }
            if (!c.isSessionCookie() && c.expirationDate().toUTC() < now) {
                continue;
            }
            parts << QString::fromLatin1(c.name()) + QLatin1Char('=') + QString::fromLatin1(c.value());
        }
        return parts.join(QStringLiteral("; "));
    }

private:
    static QByteArray keyOf(const QNetworkCookie &c) {
        return c.name() + '\x1f' + c.domain().toUtf8() + '\x1f' + c.path().toUtf8();
    }

    QHash<QByteArray, QNetworkCookie> cookies;
};

CookieJar *persistentJar = nullptr;

class WebSurfaceWatcher final : public QObject {
public:
    explicit WebSurfaceWatcher(QQuickWindow *window)
        : QObject(window), window(window) {
        restore.setInterval(90);
        restore.setSingleShot(true);
        connect(&restore, &QTimer::timeout, this, [this] {
            if (canDraw()) {
                this->window->setProperty("webSurfaceExposed", true);
                this->window->update();
            }
        });
        window->installEventFilter(this);
        sync();
    }

protected:
    bool eventFilter(QObject *object, QEvent *event) override {
        if (object == window && (event->type() == QEvent::Expose ||
                                 event->type() == QEvent::WindowStateChange ||
                                 event->type() == QEvent::Show ||
                                 event->type() == QEvent::Hide)) {
            sync();
        }
        return false;
    }

private:
    bool canDraw() const {
        return window->isExposed() && window->isVisible() &&
               !window->windowStates().testFlag(Qt::WindowMinimized);
    }

    void sync() {
        if (!canDraw()) {
            restore.stop();
            window->setProperty("webSurfaceExposed", false);
        } else if (!window->property("webSurfaceExposed").toBool()) {
            restore.start();
        }
    }

    QQuickWindow *window;
    QTimer restore;
};

} // namespace

namespace GezerBridge {

namespace {
int quitPipe[2] = {-1, -1};

void onQuitSignal(int) {
    const char byte = 1;
    if (quitPipe[1] >= 0) {
        [[maybe_unused]] auto n = ::write(quitPipe[1], &byte, 1);
    }
}

// SIGTERM/SIGINT/SIGHUP (oturum kapanışı, kill) gelince pencereyi düzgünce kapatır: oturum
// kaydedilir, uygulama olay döngüsünden çıkar ve profil yok edilirken Chromium çerezleri
// diske yazar. Aksi hâlde son ~30 sn'de yenilenen oturum çerezleri (ör. Google) kaybolur.
void installGracefulQuit(QQuickWindow *window) {
    if (quitPipe[0] >= 0 || ::pipe2(quitPipe, O_CLOEXEC | O_NONBLOCK) != 0) {
        return;
    }
    auto *notifier = new QSocketNotifier(quitPipe[0], QSocketNotifier::Read, QCoreApplication::instance());
    QPointer<QQuickWindow> target(window);
    QObject::connect(notifier, &QSocketNotifier::activated, notifier, [notifier, target]() {
        char buf[16];
        while (::read(quitPipe[0], buf, sizeof buf) > 0) {}
        notifier->setEnabled(false);
        if (target) {
            target->close();
        }
        QTimer::singleShot(0, QCoreApplication::instance(), &QCoreApplication::quit);
    });
    struct sigaction sa {};
    sa.sa_handler = onQuitSignal;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = SA_RESTART;
    for (int sig : {SIGTERM, SIGINT, SIGHUP}) {
        ::sigaction(sig, &sa, nullptr);
    }
}
}

namespace {

class TurkishTextEditingTranslator final : public QTranslator {
public:
    using QTranslator::QTranslator;

    bool isEmpty() const override { return false; }

    QString translate(const char *context, const char *sourceText, const char *, int) const override {
        if (!context || !sourceText)
            return {};
        const QByteArray ctx(context);
        const QByteArray source(sourceText);
        if (ctx == "UndoAction" && source == "Undo") return QStringLiteral("Geri Al");
        if (ctx == "RedoAction" && source == "Redo") return QStringLiteral("Yinele");
        if (ctx == "CutAction" && source == "Cut") return QStringLiteral("Kes");
        if (ctx == "CopyAction" && source == "Copy") return QStringLiteral("Kopyala");
        if (ctx == "PasteAction" && source == "Paste") return QStringLiteral("Yapıştır");
        if (ctx == "DeleteAction" && source == "Delete") return QStringLiteral("Sil");
        if (ctx == "SelectAllAction" && source == "Select All") return QStringLiteral("Tümünü Seç");
        return {};
    }
};

} // namespace

void installTurkishTranslations() {
    auto *app = QCoreApplication::instance();
    if (!app)
        return;

    const auto directory = QLibraryInfo::path(QLibraryInfo::TranslationsPath);
    for (const auto &catalog : {QStringLiteral("qtbase_tr"), QStringLiteral("qtdeclarative_tr"),
                                QStringLiteral("qtwebengine_tr")}) {
        auto *translator = new QTranslator(app);
        if (translator->load(catalog, directory))
            app->installTranslator(translator);
        else
            delete translator;
    }
    // Keep the editing menu translated on systems without Qt's catalogs and
    // when the installed catalog predates Quick Controls' Undo/Redo actions.
    app->installTranslator(new TurkishTextEditingTranslator(app));
}

void prepareWindows() {
    QQuickWindow::setDefaultAlphaBuffer(true);
    // Kare sunumu arayüz iş parçacığını bekletmesin: varsayılan aralıkta (1) pencere boyutlanırken
    // zamanın çoğu eglSwapBuffers'ta geçiyor, sayfa pencerenin gerisinde kalıyordu. Çizim hızını
    // zaten Wayland'ın kare bildirimi belirler; yırtılma olmaz.
    auto format = QSurfaceFormat::defaultFormat();
    format.setSwapInterval(0);
    QSurfaceFormat::setDefaultFormat(format);
}

void watchWebSurface(QQuickWindow *window) {
    if (window) {
        new WebSurfaceWatcher(window);
        installGracefulQuit(window);
    }
}

// showFullScreen()/showMaximized() öbür durumu siler: Wayland'da tam ekrandan dönen büyütülmüş pencere
// küçük boyutta kalıyordu. Yalnız tam ekran biti değişince pencere yöneticisi eski boyuta kendisi döner.
void setWindowFullScreen(QQuickWindow *window, bool enabled) {
    if (window) {
        window->setWindowStates(window->windowStates().setFlag(Qt::WindowFullScreen, enabled));
    }
}

void sendPopoutKey(QQuickWindow *window) {
    QPointer<QQuickItem> item(window ? window->activeFocusItem() : nullptr);
    for (auto type : {QEvent::KeyPress, QEvent::KeyRelease}) {
        if (item) {
            QKeyEvent event(type, Qt::Key_F24, Qt::NoModifier);
            QCoreApplication::sendEvent(item, &event);
        }
    }
}

QString webChannelScript() {
    QFile script(QStringLiteral(":/qtwebchannel/qwebchannel.js"));
    if (!script.open(QIODevice::ReadOnly)) {
        script.setFileName(QLibraryInfo::path(QLibraryInfo::DataPath)
                           + QStringLiteral("/webchannel/qwebchannel.js"));
        if (!script.open(QIODevice::ReadOnly)) {
            return {};
        }
    }
    return QString::fromUtf8(script.readAll());
}

void attachAdblock(QQuickWebEngineProfile *profile) {
    if (!profile) {
        return;
    }
    if (profile->property("_gezerAdblockAttached").toBool()) {
        return;
    }
    profile->setProperty("_gezerAdblockAttached", true);
    auto *interceptor = new GezerAdblockInterceptor(profile);
    profile->setUrlRequestInterceptor(interceptor);
    if (!profile->isOffTheRecord() && !persistentJar && profile->cookieStore()) {
        persistentJar = new CookieJar(profile->cookieStore(), profile);
        QObject::connect(profile, &QObject::destroyed, [] { persistentJar = nullptr; });
    }
}

QString cookieHeader(const QString &url) {
    if (!persistentJar) {
        return {};
    }
    const QUrl parsed(url);
    if (!parsed.isValid() || (parsed.scheme() != QStringLiteral("http") && parsed.scheme() != QStringLiteral("https"))) {
        return {};
    }
    return persistentJar->headerFor(parsed);
}

} // namespace GezerBridge
