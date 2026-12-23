# Gezer masaüstü

LifeOS için masaüstü tarayıcısı. Adres çözümleme ve oturum saklama Rust, arayüz Qt Quick, web motoru Chromium tabanlı Qt WebEngine ile çalışır.

**Ayarlar → Görünüm → Tarayıcı düzeni** altında Klasik ve Odak bulunur. Klasik düzen sekmeleri ve adres çubuğunu üstte tutar. Odak düzeni sayfaya alan açar. Üst kenara gelince veya **Ctrl+L** ile yüzen çubuk görünür. **F11** her iki düzende de tam ekranı açar ve kapatır. **Ctrl+B** çalışma alanı panelini açar. Sayfa üzerinde orta tuşa basıp fareyi hareket ettirerek otomatik kaydırma yapılabilir.

Videonun üstüne gelince çıkan **Ayrı pencerede oynat** düğmesi (ya da **Ctrl+Shift+E**) videoyu küçük, bağımsız bir pencereye taşır. Oynatma kesilmez, başka sekmelerde gezilebilir. Pencere Plasma'da üstte kalır.

Açık, koyu ve sistem teması seçilebilir. Mica, Plasma’daki geçerli resim duvar kâğıdını kullanır. Hazır arka planlar ve yerel görseller de desteklenir. Ayarlardan sekme önizlemeleri ve arka plan sekmelerini uyutma yönetilir.

Sekmeler, çalışma alanları ve görünüm tercihleri bu cihazda saklanır. Gizli sekmeler ayrı bir bellek içi web profili kullanır. Şifre kasası, onay verilen hesapları kaydeder ve aynı kökende doldurur. Otomatik giriş kayıt başına açılabilir.

AvukatOS, Gezer’in yerleşik köprüsü üzerinden UYAP web, UYAP mobil ve UETS e-Devlet dönüşlerini alır. Tarayıcı dönüşü uygulamaya teslim eder. Oturumu AvukatOS sunucusu tamamlar.

## Öne çıkanlar

- **Reklam engelleyici:** Brave'in [adblock-rust](https://github.com/brave/adblock-rust) motoru.
  - EasyList, EasyPrivacy, AdGuard Türkçe ve uBlock listelerini kaynaklarından indirir, 1–4 günde bir yeniler
    (`~/.cache/gezer/engel`); çevrimdışıyken yerleşik alan adı listesi çalışır;
  - istekleri engeller, reklam kutularını gizler, YouTube için uBlock betiklerini kullanır;
  - betik paketi sabit sürümdür ve SHA-256 ile doğrulanır (`src/filters.rs`);
  - adres çubuğundaki site denetiminden site başına kapatılır.
- **Ana sayfa:** günün saatini izleyen "Ufuk" manzarası ya da kendi görselin (sağ alttaki **Arka plan**
  düğmesi veya resmi sayfaya sürükleyip bırakma), sitelerin kendi simgeleri, saat ve
  "diğer cihazlarda kaldığın yer". Kısayollara sağ tıklayıp gizleyebilir ya da yan yana açabilirsin.
- **Yer imleri:** adres çubuğundaki düğme ve **Ctrl+Shift+O**. Ayarlardan yer imleri çubuğu açılır.
- **Odak düzeni (Ctrl+Shift+F):**
  - üst kenarda kısa bekleyince çubuk açılır, Esc gizler;
  - kapalıyken ince bir tutamak sayfa değişince site adını gösterir;
  - yüklenirken üstte ince bir çizgi görünür.
- **İndirme yöneticisi (Ctrl+J):**
  - dosyayı 16 parçaya kadar bölerek indirir, duraklatıp sürdürür, kopan indirmeyi tekrar dener;
  - açılışta yarım kalanlardan devam eder;
  - sayfadaki video ve sesi yakalar. Akış siteleri için yt-dlp, MP3 için ffmpeg gerekir.
  - **Ctrl+Shift+J** adresten indirir.
- **Gezer Akış ve eşitleme (Ctrl+Shift+S):**
  - telefon veya başka bir LifeOS bilgisayarla bir kez QR ile eşleşilir;
  - yer imleri, alıntı ve notlar, açık sekmeler ve paylaşımlar LifeOS sunucusu
    (avukathesap.com) üzerinden, uçtan uca şifreli eşitlenir;
  - ayrıntı: [docs/AKIS-PROTOKOLU.md](docs/AKIS-PROTOKOLU.md).
- **Varsayılan tarayıcı:**
  - başka uygulamalardan gelen adresler var olan pencerede açılır;
  - `mailto:`, `zoommtg:` gibi bağlantılar sorularak ilgili uygulamaya gider;
  - açılır giriş (OAuth) pencereleri iş bitince kapanır.
- **Çok sekmede hız:**
  - sekme şeridi sanallaştırılmıştır;
  - arka plan sekmeleri 60 saniye sonra dondurulur;
  - sınırı aşanlar bellekten boşaltılır (Ayarlar › Performans).

Kaynak depodan derleme ve paketleme

```bash
cargo run --locked
makepkg
```

## Yeni sürüm yayımlamak

Gezer, LifeOS Mağaza'da `lifeos-gezer` paketi olarak bulunur ve bu depodaki `vX.Y.Z` etiketlerinden derlenir.

```bash
tools/surum.sh 0.5.1
```

Bu komut sürümü yazar, commit eder, `v0.5.1` etiketini koyar ve gönderir. LifeOS paket deposundaki "Gezer sürümü"
işi yeni etiketi 20 dakika içinde bulur, paketi derletip imzalar. Kurulu bilgisayarlar güncellemeyi Mağaza'nın
Güncellemeler bölümünden (ya da `pacman -Syu` ile) alır.
