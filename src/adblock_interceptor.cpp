#include "adblock_interceptor.h"

#include <QtCore/QByteArray>
#include <QtCore/QVariant>
#include <QtWebEngineCore/QWebEngineUrlRequestInfo>
#include <QtWebEngineCore/QWebEngineUrlRequestInterceptor>
#include <QtWebEngineQuick/QQuickWebEngineProfile>

extern "C" bool gezer_adblock_should_block(
    const unsigned char *req_ptr,
    size_t req_len,
    const unsigned char *fp_ptr,
    size_t fp_len);

namespace {

class GezerAdblockInterceptor final : public QWebEngineUrlRequestInterceptor {
public:
    explicit GezerAdblockInterceptor(QObject *parent = nullptr)
        : QWebEngineUrlRequestInterceptor(parent) {}

    void interceptRequest(QWebEngineUrlRequestInfo &info) override {
        if (info.resourceType() == QWebEngineUrlRequestInfo::ResourceTypeMainFrame) {
            return;
        }
        const QByteArray req = info.requestUrl().toEncoded();
        const QByteArray fp = info.firstPartyUrl().toEncoded();
        if (gezer_adblock_should_block(
                reinterpret_cast<const unsigned char *>(req.constData()),
                static_cast<size_t>(req.size()),
                reinterpret_cast<const unsigned char *>(fp.constData()),
                static_cast<size_t>(fp.size()))) {
            info.block(true);
        }
    }
};

} // namespace

namespace GezerBridge {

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
}

} // namespace GezerBridge
