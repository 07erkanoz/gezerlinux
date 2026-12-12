export const CHANNEL = 'avukatos-uyap-v1'

/**
 * `ping` DESTEKLEDİĞİ AKIŞLARI BİLDİRİR — 0.1.4'ten itibaren.
 *
 * ÖLÇÜLDÜ (18 Eylül 2026): 0.1.0 ve 0.1.3 `ping`e AYNI cevabı veriyordu
 * (`{ok:true, version:1}`). Oysa 0.1.0 yalnız MOBİL akışı tanıyor; portal
 * (web) akışını `state` uzunluğundan ve `redirect_uri`den reddediyor.
 * Uygulama ikisini ayırt edemediği için mağazadaki eski eklentiyle
 * "Eklentiyle bağlan" düğmesini portal sekmesinde de gösteriyordu; deneme
 * başarısız olup elle aktarıma düşüyordu. Kullanıcı hiçbir zaman "bu
 * eklenti eski" cümlesini görmüyor, yalnız çalışmayan bir düğme görüyordu.
 *
 * PROTOKOL SÜRÜMÜ ARTMIYOR: eski uygulama `version === 1` bekliyor ve onu
 * kırmak, yeni eklentiyi eski sayfada kullanılmaz yapardı. Yetenek AYRI bir
 * alanda taşınıyor; alan yoksa uygulama "yalnız mobil" varsayıyor
 * (`uyapEklenti.eklentiDestekliyor`).
 */
const AUTH = 'https://giris.turkiye.gov.tr/OAuth2AuthorizationServer/AuthorizationController'
const CLIENT = '27e1dfc0-8536-11e4-b4a9-0800200c9a66'
/** UETS'in e-Devlet istemcisi — `/v1/auth/_edevlet` başlangıcından ölçüldü (6 Ekim 2026). */
const UETS_CLIENT = '3eb20db1-e7a9-441e-9535-9a4f6d0da604'
/** PTT UETS portalı: e-Devlet → UETS geri çağrısı → BURAYA `?state=` ile döner. */
export const UETS_PORTAL = 'https://ptt.etebligat.gov.tr'

// UYAP'IN İKİ AKIŞI VAR ve parametreleri AYNI DEĞİL (2026-09-18 ölçüldü).
// Eklenti yalnız mobil dönüşünü tanıyordu; web kanalıyla bağlanan kullanıcı
// adresi elle kopyalamak zorunda kalıyordu.
//
//   mobil : redirect mobilws…/avukat.html · scope 'Kimlik-Dogrula;Ad-Soyad'
//           loginTypeIndex '1' · state BİZİM ürettiğimiz nonce (32+ hane)
//   web   : redirect avukat.uyap.gov.tr/login.uyap · scope 'Kimlik-Dogrula'
//           loginTypeIndex '2' (mobil imza) | '3' (e-imza)
//           state PORTALIN `random`ı — mobil imzada HER SEFERİNDE "0"
//
// STATE ENTROPİSİ WEB'DE YOK ve bu bilinçli bir kabul: eklentinin ASIL bağı
// state değil, KENDİ AÇTIĞI SEKME (`event.tabId !== f.loginTabId` → atla) ve
// tek-kullanımlık `callback` alanı. Saldırgan eklentinin açtığı sekmede
// gezinme üretemez; state ikinci katman olarak kalır ve akışı eşler.
// Gevşetme YALNIZ web profilinde, mobil profilin 32 haneli kuralı DURUYOR.
//
// UETS (0.3.0, SORUN1 §10): e-Devlet → `api.etebligat.gov.tr/v1/auth/_edevlet`
// (UETS'in KENDİ geri çağrısı — dokunulmaz, kodu UETS işler) → PTT portalı
// `ptt.etebligat.gov.tr/…?state=…`. PTT'nin sayfası `state`i görünce takası
// KENDİSİ yapıyordu; AvukatOS sunucusu da aynı `state` ile takas denediği için
// iki tamamlayıcı yarışıyordu. Eklenti PORTAL sayfasını yükleme öncesi yakalar
// (yalnız kendi açtığı sekmede ve yalnız bu akışın `state`i için): PTT'nin
// otomatik takası çalışmaz, tek tamamlayıcı AvukatOS sunucusudur.
const PROFILLER = [
  {
    ad: 'mobil',
    callback: 'https://mobilws.uyap.gov.tr/portaldmz/avukat.html',
    client: CLIENT,
    scope: 'Kimlik-Dogrula;Ad-Soyad',
    loginTypeIndex: ['1'],
    state: /^[\w-]{32,256}$/,
    parametreSayisi: 6,
    izin: ['https://mobilws.uyap.gov.tr/portaldmz/avukat.html*'],
  },
  {
    ad: 'web',
    callback: 'https://avukat.uyap.gov.tr/login.uyap',
    client: CLIENT,
    scope: 'Kimlik-Dogrula',
    loginTypeIndex: ['2', '3'],
    state: /^[\w-]{1,256}$/,
    parametreSayisi: 6,
    izin: ['https://avukat.uyap.gov.tr/login.uyap*'],
  },
  {
    ad: 'uets',
    callback: 'https://api.etebligat.gov.tr/v1/auth/_edevlet',
    client: UETS_CLIENT,
    scope: 'Kimlik-Dogrula',
    loginTypeIndex: null,
    state: /^[\w-]{16,256}$/,
    parametreSayisi: 5,
    izin: [`${UETS_PORTAL}/*`],
    // Yakalanan adres geri çağrı DEĞİL, sonrasındaki portal sayfası.
    portal: UETS_PORTAL,
  },
]

/** `ping` cevabındaki yetenek listesi — uygulama buna göre düğme gösterir. */
export const PROFIL_ADLARI = PROFILLER.map((p) => p.ad)

/**
 * UYGULAMANIN SORABİLECEĞİ YETENEKLER — 0.2.0'dan itibaren (`ping.yetenekler`).
 *
 *   odak      → `focus`: giriş sekmesini öne getirir, kapandıysa AYNI akışla
 *               yeniden açar. Uygulama eskiden ikinci bir e-Devlet sekmesi
 *               açtırıyordu ve eklenti o sekmeyi izlemediği için dönüş
 *               kaçıyordu — "bazen almıyor" şikâyetinin yollarından biri.
 *   yakalama  → dönüş, yükleme BAŞLAMADAN eklenti sayfasına yönlendirilir
 *               (izin verildiyse). Kod UYAP'a tarayıcıdan hiç gitmez.
 *   hata-kodu → hata cevapları makinece okunur `kod` taşır; uygulama geçici
 *               aksaklığı ("yeniden dene") kalıcı olandan ("akış yok") ayırır.
 */
export const YETENEKLER = ['odak', 'yakalama', 'hata-kodu', 'uets']

/**
 * DÖNÜŞÜ YAKALAMA İZNİ — İSTEĞE BAĞLI, kurulumda istenmez.
 *
 * Neden gerekli: `webNavigation` yalnız gezinmenin BAŞINI ve SONUNU görür,
 * aradaki HTTP yönlendirmelerini göremez. e-Devlet → `login.uyap` (302) →
 * başka bir UYAP sayfası zincirinde dönüş adresi hiçbir olayda görünmüyor.
 * Ayrıca tarayıcı dönüş adresini YÜKLÜYOR: kullanıcının kendi UYAP oturumu
 * açıksa kodu tarayıcı kullanabilir ve sunucunun takası reddedilir; açık
 * değilse sekmede UYAP'ın `nosessionobject` XML hatası kalıyordu.
 *
 * `declarativeNetRequestWithHostAccess` uyarı göstermez ve yalnız izin
 * verilen adreslerde çalışır; izin bu iki dönüş adresiyle sınırlı. Zorunlu
 * izin olarak eklenseydi Chrome güncellemede eklentiyi KULLANICI ONAYLAYANA
 * KADAR KAPATIRDI.
 */
export const IZIN_DESENLERI = [
  'https://avukat.uyap.gov.tr/login.uyap*',
  'https://mobilws.uyap.gov.tr/portaldmz/avukat.html*',
  `${UETS_PORTAL}/*`,
]

/**
 * PROFİLİN KENDİ İZNİ (0.3.0). UETS izni eklenince bütün desenleri birden
 * istemek, UYAP iznini önceden vermiş kullanıcıda UYAP yakalamasını da
 * "izin yok"a düşürürdü. Her akış yalnız kendi dönüş adresinin iznine bakar.
 */
export function profilIzni(ad) {
  return PROFILLER.find((p) => p.ad === ad)?.izin || []
}

const regexKacis = (s) => s.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&')

/**
 * Giriş sekmesine bağlı yönlendirme kuralı (oturum kuralı, `tabIds` yalnız
 * orada destekleniyor). KULLANICININ KENDİ UYAP GİRİŞLERİNE DOKUNMAZ: kural
 * yalnız eklentinin açtığı sekmede geçerli; avukat başka bir sekmede UYAP'a
 * kendisi girerse dönüşü olduğu gibi UYAP'a gider.
 */
export function donusKurali(profilAd, tabId, id, donusSayfasi, state = '') {
  const p = PROFILLER.find((x) => x.ad === profilAd)
  if (!p) throw new Error('Tanınmayan akış.')
  if (p.portal) {
    // YALNIZ BU AKIŞIN STATE'İ: kullanıcının kendi PTT sekmeleri ve başka
    // girişler etkilenmez; kural ayrıca giriş sekmesine bağlı.
    if (!p.state.test(state)) throw new Error('Geçersiz akış.')
    return {
      id,
      priority: 1,
      condition: {
        regexFilter: `^${regexKacis(p.portal)}/[^?#]*\\?(?:[^#]*&)?state=${regexKacis(state)}(?:[&#].*)?$`,
        resourceTypes: ['main_frame'],
        tabIds: [tabId],
      },
      action: { type: 'redirect', redirect: { url: `${donusSayfasi}?p=${p.ad}&state=${encodeURIComponent(state)}` } },
    }
  }
  return {
    id,
    priority: 1,
    condition: {
      regexFilter: `^${regexKacis(p.callback)}\\?(.*)$`,
      resourceTypes: ['main_frame'],
      tabIds: [tabId],
    },
    action: { type: 'redirect', redirect: { regexSubstitution: `${donusSayfasi}?p=${p.ad}&\\1` } },
  }
}

/** Bu geri dönüş adresi tanıdık bir akışa mı ait? */
export function profilBul(callback) {
  return PROFILLER.find((p) => p.callback === callback) || null
}

/** Profil adından dönüş adresi (eklenti sayfası kendi adresinden kurar). */
export function profilDonusu(ad) {
  return PROFILLER.find((p) => p.ad === ad)?.callback || null
}

export const CALLBACK = PROFILLER[0].callback

export function allowedSender(sender) {
  if (sender.frameId !== 0 || !Number.isInteger(sender.tab?.id) || !sender.documentId) return false
  try {
    const u = new URL(sender.url)
    return !u.username && !u.password && [
      'https://avukatos.com.tr', 'https://www.avukatos.com.tr',
      'http://localhost:5173', 'http://127.0.0.1:5173',
    ].includes(u.origin)
  } catch { return false }
}

export function validateFlow(flow, now = Date.now()) {
  if (!flow || typeof flow.flow_id !== 'string' || !/^[\w-]{16,128}$/.test(flow.flow_id)
      || typeof flow.state !== 'string') throw new Error('Geçersiz akış.')
  const expires = Date.parse(flow.bitis)
  if (!Number.isFinite(expires) || expires <= now || expires > now + 11 * 60_000) throw new Error('Girişin süresi dolmuş.')
  const url = new URL(flow.giris_url)
  if (url.origin + url.pathname !== AUTH || url.username || url.password || url.hash) throw new Error('Geçersiz giriş adresi.')
  const profil = profilBul(url.searchParams.get('redirect_uri'))
  if (!profil) throw new Error('Tanınmayan dönüş adresi.')
  if (!profil.state.test(flow.state)) throw new Error('Geçersiz akış.')
  for (const [key, value] of Object.entries({
    client_id: profil.client, redirect_uri: profil.callback, response_type: 'code',
    state: flow.state, scope: profil.scope,
  })) {
    if (url.searchParams.getAll(key).length !== 1 || url.searchParams.get(key) !== value) throw new Error('Giriş bilgileri uyuşmuyor.')
  }
  const lti = url.searchParams.getAll('loginTypeIndex')
  if (profil.loginTypeIndex
    ? (lti.length !== 1 || !profil.loginTypeIndex.includes(lti[0]))
    : lti.length !== 0) throw new Error('Giriş bilgileri uyuşmuyor.')
  if ([...url.searchParams].length !== profil.parametreSayisi) throw new Error('Beklenmeyen giriş parametresi.')
  // ALAN ADI `callback` DEĞİL `donusAdresi`: worker'da `callback` YAKALANAN
  // dönüşü tutuyor ve akış kaydına `...input` ile yayıldığı için çakışıyordu —
  // akış daha başlarken "dönüş geldi" sanılıyordu (5 test kırıldı, yakalandı).
  return { flow_id: flow.flow_id, state: flow.state, expires,
           loginUrl: url.href, donusAdresi: profil.callback, profil: profil.ad }
}

export function callbackUrl(raw, state, callback = CALLBACK) {
  try {
    const u = new URL(raw)
    if (u.origin + u.pathname !== callback || u.username || u.password || u.hash) return null
    if (u.searchParams.getAll('state').length !== 1 || u.searchParams.get('state') !== state) return null
    const codes = u.searchParams.getAll('code')
    if (codes.length !== 1 || codes[0].length < 8 || codes[0].length > 4096) return null
    // Do not relay unrelated query parameters.
    return `${callback}?${new URLSearchParams({ code: codes[0], state })}`
  } catch { return null }
}

/**
 * UETS portal dönüşü bu akışa mı ait? (webNavigation yedeği; kural yoksa.)
 * Dönüş adresi kod taşımaz — takası sunucu `state` ile yapar; eklentinin
 * işi yalnız dönüşün geldiğini bildirmek. Dönen işaret `uets:<state>`.
 */
export function uetsDonusu(raw, state) {
  try {
    const u = new URL(raw)
    if (u.origin !== UETS_PORTAL || u.username || u.password) return null
    if (u.searchParams.getAll('state').length !== 1 || u.searchParams.get('state') !== state) return null
    return `uets:${state}`
  } catch { return null }
}

export function owns(flow, sender) {
  return flow.tabId === sender.tab.id && flow.documentId === sender.documentId
    && flow.origin === new URL(sender.url).origin
}
