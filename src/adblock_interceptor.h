#pragma once

#include <QtWebEngineQuick/QQuickWebEngineProfile>

#include <QtQuick/QQuickWindow>

namespace GezerBridge {
void attachAdblock(QQuickWebEngineProfile *profile);
QString webChannelScript();
void watchWebSurface(QQuickWindow *window);
// Pencere oluşmadan önce: saydamlık (yuvarlak köşeli çerçevesiz pencere için alfa kanalı).
void prepareWindows();
void installTurkishTranslations();
// Kalıcı profilin çerezlerinden verilen adres için "Cookie" başlığı (indirme yöneticisi için).
QString cookieHeader(const QString &url);
}
