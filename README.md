# Gezer masaüstü

LifeOS için ilk masaüstü denemesi. Adres çözümleme ve oturum saklama Rust, arayüz Qt Quick, web motoru Chromium tabanlı Qt WebEngine ile çalışır.

Sürümde açılıp kapanan sol panel, beyaz Mica ve saf karanlık tema, ana sayfa, sekmeler, yan yana gezinme, çalışma alanları ve etkin indirmeleri yönetme bulunur. Sol panel Ctrl+B ile de değişir. Üst çubukta mevcut pusula simgesi ve Gezer’in pencere düğmeleri bulunur. Sekme satırındaki boş alandan pencere sürüklenir. Kenar ve köşelerden boyutlandırma yapılır. Mica yüzeyleri, LifeOS duvar kâğıdının bulanık bir kopyasıyla çizilir.

Çalışma alanları, yan yana düzen, açık sekmeler, özel kısayollar ve görünüm tercihleri bu cihazda saklanır. Sayfa önizlemeleri oturum sırasında bellekte tutulur. UYAP ve UETS kısayolları ilgili siteleri açar. AvukatOS eklenti entegrasyonu, LifeOS hesabı, Android ile eşitleme ve LifeOS oynatıcı bağlantısı sonraki sürümler içindir.

Kaynak depodan derleme ve paketleme

```bash
cargo run --locked
makepkg
```
