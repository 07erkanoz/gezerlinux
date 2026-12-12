pkgname=gezer
pkgver=0.5.0
pkgrel=1
pkgdesc='Gezer masaüstü tarayıcısı (LifeOS Linux sürümü)'
arch=(x86_64)
url='https://github.com/07erkanoz/gezerlinux'
license=(LicenseRef-Gezer)
depends=(qt6-base qt6-declarative qt6-svg qt6-webengine xdg-utils libnotify)
optdepends=('yt-dlp: akış sitelerinden (YouTube vb.) video ve ses indirme'
            'ffmpeg: indirilen videoyu birleştirme ve MP3 dönüştürme')
makedepends=(rust gcc)
# Rust's LLD cannot consume GCC LTO objects from the generated C++ bridge.
options=(!debug !lto)

# Bu geliştirme tarifi Gezer deposunun bir çalışma kopyasından derler.
build() {
  cd "$startdir"
  QT_VERSION_MAJOR=6 cargo build --release --locked --target-dir "$srcdir/target"
}

check() {
  cd "$startdir"
  QT_VERSION_MAJOR=6 cargo test --release --locked --target-dir "$srcdir/target"
}

package() {
  install -Dm755 "$srcdir/target/release/gezer" "$pkgdir/usr/bin/gezer"
  install -Dm644 "$startdir/gezer.svg" "$pkgdir/usr/share/icons/hicolor/scalable/apps/gezer.svg"
  install -Dm644 "$startdir/tr.com.lifeos.Gezer.desktop" "$pkgdir/usr/share/applications/tr.com.lifeos.Gezer.desktop"
  install -dm755 "$pkgdir/usr/share/gezer/extensions"
  cp -a "$startdir/extensions/." "$pkgdir/usr/share/gezer/extensions/"
  install -dm755 "$pkgdir/usr/share/gezer/assets"
  cp -a "$startdir/assets/." "$pkgdir/usr/share/gezer/assets/"
}
