#pragma once

#include <QtWebEngineQuick/QQuickWebEngineProfile>

#include <QtQuick/QQuickWindow>

namespace GezerBridge {
void attachAdblock(QQuickWebEngineProfile *profile);
QString webChannelScript();
void watchWebSurface(QQuickWindow *window);
// Kalıcı profilin çerezlerinden verilen adres için "Cookie" başlığı (indirme yöneticisi için).
QString cookieHeader(const QString &url);
}
