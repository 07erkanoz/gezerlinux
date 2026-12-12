#!/bin/sh
# Yeni Gezer sürümü: tools/surum.sh 0.5.1
# Sürümü Cargo.toml, Cargo.lock ve PKGBUILD'e yazar, commit eder, v0.5.1 etiketini koyar ve gönderir.
# LifeOS paket deposundaki "Gezer sürümü" işi etiketi 20 dakika içinde bulur, paketi derletir ve
# kurulu bilgisayarlar güncellemeyi LifeOS Mağaza'dan alır.
set -eu
cd "$(dirname "$0")/.."
surum=${1:?kullanım: tools/surum.sh X.Y.Z}
echo "$surum" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "Sürüm X.Y.Z biçiminde olmalı" >&2; exit 1; }
git diff --quiet && git diff --cached --quiet || { echo "Önce değişiklikleri commit edin" >&2; exit 1; }
eski=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1)
[ "$(printf '%s\n%s\n' "$eski" "$surum" | sort -V | tail -1)" = "$surum" ] && [ "$eski" != "$surum" ] ||
  { echo "$surum, şimdiki $eski sürümünden yeni olmalı" >&2; exit 1; }
sed -i "0,/^version = \"$eski\"/s//version = \"$surum\"/" Cargo.toml
sed -i "s/^pkgver=.*/pkgver=$surum/; s/^pkgrel=.*/pkgrel=1/" PKGBUILD
QT_VERSION_MAJOR=6 cargo update -q --offline -p gezer 2>/dev/null || QT_VERSION_MAJOR=6 cargo update -q -p gezer
git commit -q -m "Gezer Linux v$surum" Cargo.toml Cargo.lock PKGBUILD
git tag -a "v$surum" -m "Gezer Linux $surum"
git push -q origin HEAD "v$surum"
echo "v$surum gönderildi; LifeOS Mağaza'ya ~20 dakika içinde (derleme süresiyle birlikte) gelir."
