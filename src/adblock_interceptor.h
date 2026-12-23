#pragma once

#include <QtWebEngineQuick/QQuickWebEngineProfile>

#include <QtQuick/QQuickWindow>

namespace GezerBridge {
void attachAdblock(QQuickWebEngineProfile *profile);
QString webChannelScript();
void watchWebSurface(QQuickWindow *window);
// Pencere oluşmadan önce: saydamlık (yuvarlak köşeli çerçevesiz pencere için alfa kanalı).
void prepareWindows();
// Tam ekranı açıp kapatır; pencerenin "büyütülmüş" durumu korunur.
void setWindowFullScreen(QQuickWindow *window, bool enabled);
// Odaktaki web görünümüne F24 basar: menüden/kısayoldan istenen ayrı video penceresi için sayfa
// "kullanıcı etkileşimi" ister; tuşu popout.js yakalar, site görmez.
void sendPopoutKey(QQuickWindow *window);
void installTurkishTranslations();
// Kalıcı profilin çerezlerinden verilen adres için "Cookie" başlığı (indirme yöneticisi için).
QString cookieHeader(const QString &url);
}
