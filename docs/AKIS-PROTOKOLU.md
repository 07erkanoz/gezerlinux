# Gezer eşitleme protokolü (sürüm 1)

Gezer Linux ile Gezer Android aynı **eşitleme halkasına** katılır. Halkada yer imleri,
alıntı/notlar, açık sekmeler ("kaldığın yerden devam et") ve Akış paylaşımları
eşitlenir. Taşıyıcı LifeOS sunucusudur (ön tanımlı `https://avukathesap.com`);
sunucu modülü bu depoda `server/gezer-sync.cjs`.

**Uçtan uca şifreli.** Halka anahtarı (32 bayt) yalnız cihazlarda durur, sunucuya hiç
gitmez. Sunucu yalnız şifreli bloklar, sürüm numaraları ve cihaz kimlikleri görür.

İstemci başvuru uygulaması: `src/flow.rs` (Linux).

## Şifreleme

- Algoritma: **ChaCha20-Poly1305** (IETF, 12 bayt nonce, 16 bayt etiket).
  Android: `javax.crypto.Cipher.getInstance("ChaCha20-Poly1305")` (API 28+) ya da Tink.
- Şifreli blok metni: `base64(nonce[12] ‖ şifreli_metin ‖ etiket[16])`, standart
  base64, dolgulu.
- Her blok yeri **ek doğrulama verisine (AAD)** bağlıdır:
  `"gezer/1|<halka>|<kapsam>"` (UTF-8). Bir blok başka bir yere taşınırsa açılmaz.

| Kapsam | Ne şifreler |
| --- | --- |
| `name` | cihaz adı (UTF-8 düz metin) |
| `lib` | yer imleri ve notlar (`SyncBundle` JSON) |
| `vault` | şifre kasası (`VaultSync` JSON) |
| `tabs-<cihaz>` | o cihazın açık sekmeleri |
| `item` | tek bir Akış paylaşımı |

## Eşleştirme kodu (QR)

```
gezer-esitle://katil?s=<sunucu>&g=<halka>&k=<anahtar>&j=<giriş>
```

- `s`: sunucu kökü, `https://…`, sonunda `/` yok.
- `g`: halka kimliği, 32 küçük onaltılık karakter.
- `k`: halka anahtarı, base64url dolgusuz (43 karakter).
- `j`: tek kullanımlık giriş anahtarı, base64url, 16–64 karakter. 10 dakika geçerlidir.

Kod anahtarı taşır, bu yüzden QR yalnız ekranda gösterilir. Dışarıdan gelen bir
`gezer-esitle:` bağlantısı **kendiliğinden katılmaz**: kullanıcı "Katıl"a basar.
Başkasının halkasına katılmak yer imlerini ona göndermek demektir.

## HTTP uçları

Kök: `<sunucu>/api/gezer/v1`. Gövdeler JSON. Yanıtlar `{"ok": true, …}` ya da
`{"ok": false, "error": "Türkçe ileti"}` biçimindedir.

Kimlik doğrulama: `Authorization: Bearer <halka>.<cihaz>.<gizli>`. Belirteç `/group`
ya da `/join` yanıtında bir kez verilir. **401** gelirse cihaz halkadan çıkarılmıştır:
istemci bağlantıyı unutur, yerel verisine dokunmaz.

| Uç | Kimlik | Gövde / sorgu | Yanıt |
| --- | --- | --- | --- |
| `POST /group` | yok | `{group, name, platform}` | `{device, token}` |
| `POST /invite` | var | `{secret}` (QR'daki `j`) | `{expires}` |
| `POST /join` | yok | `{group, secret, name, platform}` | `{device, token}` |
| `GET /state` | var | | `{devices:[{id,name,platform,lastSeen}], blobs:{anahtar:{ver,at,by}}, seq, me}` |
| `POST /device` | var | `{name}` | cihaz adını günceller |
| `DELETE /device?id=` | var | | cihazı çıkarır; `id` yoksa kendini. Son cihaz çıkınca halka silinir |
| `GET /blob?key=` | var | | `{ver, at, by, data}` |
| `PUT /blob?key=` | var | `{base, data}` | `{ver}`; `base` güncel sürüm değilse **409** `{ver}` |
| `POST /items` | var | `{data, target}` | `{seq}` |
| `GET /items?after=` | var | | `{items:[{seq,by,at,data}], seq}` (en çok 200) |

Diğer kurallar:

- `name` alanı `name` kapsamında şifreli metindir.
- `platform` değeri `linux` ya da `android` olur.
- `group`: istemci 16 rastgele bayttan üretir (onaltılık).
- `key` alanı yalnız `lib`, `vault` ya da `tabs-<cihaz>` olabilir. `vault`, `lib` gibi sürüm denetimlidir. Sekme bloğunu yalnız sahibi
  yazar ve onda sürüm denetlenmez (`base: -1`).
- `target` boşsa paylaşım herkese gider. Bir cihaz kimliği verilirse yalnız o cihaz görür.

Sınırlar:

| Ne | Sınır |
| --- | --- |
| İstek | 10 MB |
| `lib` bloğu | 8 MB |
| Paylaşım | 96 KB |
| Cihaz | 24 |
| Paylaşım geçmişi | son 500 ve 30 gün |
| Halka oluşturma | IP başına saatte 10 |
| Katılma denemesi | IP başına 10 dakikada 20 |
| Etkinlik | bir yıl hiç görülmeyen halka silinir |

## Veri biçimleri (şifre çözülmüş)

**`vault`**: `VaultSync`. Anahtar (origin, username); origin `şema://alan[:port]`.
Uzak `updatedAt` yerelden büyükse uzak kazanır, eşitse yerel kalır. Silme mezar taşıdır
(`deleted: true`, `password: ""`). `neverSave` birleşimdir. Kasa boşsa ve sunucuda blok yoksa yazılmaz.
Sunucu eski sürümse (`vault` anahtarını 400 ile reddederse) istemci bu adımı atlar, turu düşürmez.

```json
{"version":1,
 "entries":[{"origin":"https://www.amazon.com.tr","username":"ali@ornek.com","password":"…",
             "autoLogin":false,"updatedAt":1765600000,"deleted":false}],
 "neverSave":["https://banka.example"]}
```

Yer imlerinde isteğe bağlı `pos` (ondalık; 0 ise yazılmaz): klasör içi sıra `pos` artan, sonra `updatedAt` azalan.
İstemciler tanımadıkları alanları korur.

**`lib`**: `SyncBundle`. Kayıtlar silinmez, `deleted: true` olarak işaretlenir.

```json
{"version":1,"exportedAt":1765600000,
 "bookmarks":[{"id":"…","title":"…","url":"https://…","folder":"","updatedAt":1765600000,"deleted":false}],
 "notes":[{"id":"…","url":"https://…","pageTitle":"…","quote":"…","note":"…","collection":"",
           "createdAt":1765600000,"updatedAt":1765600000,"deleted":false}],
 "continueUrls":[]}
```

Zamanlar Unix **saniyesidir**. Birleştirme kuralı:

- Yer imleri `url` ile, notlar `id` ile eşleşir.
- `(updatedAt, deleted)` çifti büyük olan kazanır, yani aynı saniyede silme kazanır.
  Bütün cihazlar bu kuralı aynen uygulamalıdır, yoksa aynı sonuca varmazlar.

**`tabs-<cihaz>`**:

```json
{"at": 1765600000000, "tabs": [{"url": "https://…", "title": "…"}]}
```

Burada `at` milisaniyedir. En çok 60 sekme gönderilir; yalnız http(s) adresleri sayılır.

**`item`**:

```json
{"id":"…","kind":"link|text|note|quote|tab","title":"…","url":"https://…","text":"…","target":"","at":1765600000000}
```

## Eşitleme turu

Tur, 60 saniyede bir ya da yerel bir değişiklikten 1,5 saniye sonra şu adımlarla çalışır:

1. `GET /state` ile cihazları ve blok sürümlerini al.
2. Giden kutusundaki paylaşımları `POST /items` ile gönder. Çevrimdışıyken kuyrukta beklerler.
3. Yer imleri ve notları eşitle:
   1. `blobs.lib.ver` bilinen sürümden farklıysa `GET /blob?key=lib` ile al, aç, yerelle birleştir.
   2. Yerel içeriğin özeti son yüklenenden farklıysa `PUT /blob?key=lib` ile `base` = bilinen sürüm olarak yükle.
   3. 409 gelirse 1. adıma dön (en çok 3 kez).
4. Kendi sekmelerin değiştiyse `PUT /blob?key=tabs-<ben>` (`base: -1`) ile yükle. Sürümü değişen diğer `tabs-*` bloklarını indir.
5. `GET /items?after=<son seq>` ile gelenleri al. Kendi gönderdiklerini atla, `target`'ı denetle.
   Gelen öğeleri temizle:
   - yalnız http(s) adresleri kabul et;
   - başlığı 300, metni 20 000 karakterle sınırla;
   - `kind` değerini beyaz listeyle denetle.

## Sunucuya kurulum (LifeOS Yönetim Paneli)

1. `server/gezer-sync.cjs` dosyasını panel deposuna `lib/gezer-sync.cjs` olarak koy.
2. `server.js` içinde `// Auth check` satırının **önüne** şunu ekle (cihazlar kendi belirteçleriyle doğrulanır):
   ```js
   if (await require('./lib/gezer-sync.cjs').handle(req, res)) return;
   ```
3. Veri dizini `data/gezer-sync` olur; `GEZER_SYNC_DIR` ile değiştirilebilir. Yedeklemeye ekle.
4. Deneme: `node server/test-gezer-sync.cjs`.
   İstemciyle uçtan uca deneme için:
   ```
   GEZER_TEST_PORT=47900 node server/test-gezer-sync.cjs &
   GEZER_SYNC_TEST=http://127.0.0.1:47900 cargo test -- --ignored e2e
   ```
