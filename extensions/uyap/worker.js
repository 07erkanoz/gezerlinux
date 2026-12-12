import {
  CHANNEL, PROFIL_ADLARI, YETENEKLER, IZIN_DESENLERI, allowedSender, validateFlow,
  callbackUrl, owns, donusKurali, profilIzni, uetsDonusu,
} from './protocol.mjs'

const SURUM = chrome.runtime.getManifest().version

// Serialize mutations (including navigation and close events). Session storage
// survives MV3 worker suspension, but never persists tokens/codes to disk/sync.
let queue = Promise.resolve()
function serial(fn) {
  const task = queue.then(fn)
  queue = task.catch(() => {})
  return task
}
const key = (id) => `flow:${id}`
async function flows() {
  const all = await chrome.storage.session.get(null)
  return Object.entries(all).filter(([k]) => k.startsWith('flow:'))
}
const kaydet = (k, f) => chrome.storage.session.set({ [k]: f })

/**
 * HATA = makinece okunur `kod` + avukatın okuyacağı cümle (0.2.0).
 *
 * 0.1.x BÜTÜN hataları tek bir genel cümleye indiriyordu; uygulama geçici bir
 * aksaklığı ("eklenti bir an yanıt vermedi") kalıcı olandan ("akış yok")
 * ayıramıyor, TEK bir başarısız yoklamada otomatik aktarımı bırakıp
 * kopyala-yapıştıra düşüyordu.
 */
class EklentiHatasi extends Error {
  constructor(kod, mesaj) { super(mesaj); this.kod = kod }
}
const hata = (kod, mesaj) => new EklentiHatasi(kod, mesaj)
const AKIS_YOK = 'Giriş kapandı veya süresi doldu. Elle devam edebilir ya da yeniden başlatabilirsiniz.'

// ── İZİN ─────────────────────────────────────────────────────────────────────
// İsteğe bağlı izin (bkz. `IZIN_DESENLERI`). Karar `storage.local`da yalnız
// "evet/hayır" olarak durur; reddeden kullanıcıya her girişte yeniden sorulmaz.
// 0.3.0: `profil` verilirse YALNIZ o akışın dönüş adresinin izni sorulur;
// UETS izni eklenince UYAP iznini önceden vermiş kullanıcının UYAP yakalaması
// "izin yok"a düşmesin.
async function izinVar(profil) {
  const origins = profil ? profilIzni(profil) : IZIN_DESENLERI
  if (!origins.length) return false
  try { return await chrome.permissions.contains({ origins }) } catch { return false }
}
async function izinKarari() {
  try { return (await chrome.storage.local.get('izin_karari')).izin_karari || null } catch { return null }
}

// ── YÖNLENDİRME KURALI ───────────────────────────────────────────────────────
async function yeniKuralId() {
  const { kural_sayac: n = 0 } = await chrome.storage.session.get('kural_sayac')
  const id = (n % 1_000_000) + 1
  await chrome.storage.session.set({ kural_sayac: id })
  return id
}
async function kuralKur(f) {
  if (f.kuralId) return
  const id = await yeniKuralId()
  await chrome.declarativeNetRequest.updateSessionRules({
    removeRuleIds: [id],
    addRules: [donusKurali(f.profil, f.loginTabId, id, chrome.runtime.getURL('donus.html'), f.state)],
  })
  f.kuralId = id
}
async function kuralKaldir(f) {
  if (!f?.kuralId) return
  await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: [f.kuralId] }).catch(() => {})
  f.kuralId = null
}

// ── ROZET ────────────────────────────────────────────────────────────────────
// Eklentinin ne yaptığı simgeden görünür: bekliyor · alındı · hata.
const ROZET = {
  bekliyor: { text: '…', color: '#1a56db' },
  alindi: { text: '✓', color: '#157a52' },
  hata: { text: '!', color: '#c0322b' },
}
function rozet(durum) {
  const r = ROZET[durum]
  try {
    chrome.action?.setBadgeText({ text: r ? r.text : '' })?.catch?.(() => {})
    if (r) chrome.action?.setBadgeBackgroundColor({ color: r.color })?.catch?.(() => {})
  } catch { /* rozet süs; arızası akışı etkilemez */ }
}
async function rozetiTazele() {
  const aktif = (await flows()).map(([, f]) => f).filter((f) => !f.sahipsiz)
  rozet(aktif.some((f) => f.hata) ? 'hata'
    : aktif.some((f) => f.callback) ? 'alindi'
      : aktif.length ? 'bekliyor' : null)
}

// ── SON SONUÇ ────────────────────────────────────────────────────────────────
// Açılır pencere için: yalnız akış türü, sonuç ve zaman. Kod/state YAZILMAZ.
async function sonucYaz(f, sonuc) {
  try { await chrome.storage.local.set({ son: { profil: f.profil, sonuc, zaman: Date.now() } }) } catch { /* yok say */ }
}

function durumu(f) {
  if (f.callback) return 'alindi'
  if (f.hata) return 'hata'
  if (f.sekmeKapandi) return 'sekme_kapali'
  return 'bekliyor'
}

async function akisSil(k, f) {
  await chrome.storage.session.remove(k)
  await kuralKaldir(f)
}

async function cleanup() {
  let silindi = false
  for (const [k, f] of await flows()) {
    if (f.expires > Date.now()) continue
    await akisSil(k, f)
    if (!f.sahipsiz) await sonucYaz(f, 'suresi_doldu')
    silindi = true
  }
  if (silindi) await rozetiTazele()
}

/** Dönüşü akışa işle ve avukatı uygulamaya geri getir — iki yakalama yolu da buradan geçer. */
async function donusuKaydet(k, f, url) {
  if (f.callback) return true
  const app = await chrome.tabs.get(f.tabId).catch(() => null)
  if (!app || !app.url || new URL(app.url).origin !== f.origin) {
    await akisSil(k, f)
    return false
  }
  f.callback = url
  await kaydet(k, f)
  await chrome.tabs.update(f.tabId, { active: true }).catch(() => {})
  await chrome.windows.update(app.windowId, { focused: true }).catch(() => {})
  return true
}

// ── UYGULAMADAN GELENLER (AvukatOS sayfası, köprü üzerinden) ─────────────────
async function baslat(m, sender) {
  let input
  try { input = validateFlow(m.flow) } catch (e) { throw hata('gecersiz', e.message) }
  const k = key(input.flow_id)
  const old = (await chrome.storage.session.get(k))[k]
  if (old) {
    if (!owns(old, sender)) throw hata('baska_sekme', 'Akış başka sekmeye ait.')
    return { ok: true }
  }
  // UYGULAMA YENİLENDİYSE eski akış sahipsiz kaldı (bkz. `navigation`); aynı
  // sekmeden başlayan yeni giriş onun yerini alır.
  for (const [ek, ef] of await flows()) {
    if (ef.sahipsiz && ef.tabId === sender.tab.id) await akisSil(ek, ef)
  }
  const active = await flows()
  if (active.some(([, f]) => f.tabId === sender.tab.id)) throw hata('mesgul', 'Bu sekmede devam eden bir giriş var.')
  if (active.length >= 10) throw hata('cok_akis', 'Çok fazla açık giriş var.')
  const izin = await izinVar(input.profil)
  // İzin yoksa ve daha önce reddedilmediyse ilk giriş, eklentinin kendi
  // sayfasında bir kez sorar (izin isteği kullanıcı tıklaması ister).
  const sor = !izin && (await izinKarari()) !== 'hayir'
  const tab = await chrome.tabs.create({ url: 'about:blank', active: true })
  const f = { ...input, tabId: sender.tab.id, documentId: sender.documentId,
    origin: new URL(sender.url).origin, loginTabId: tab.id,
    // HANGİ DÖNÜŞ ADRESİ BEKLENİYOR: mobil ve web akışları farklı
    // adrese dönüyor; akış başlarken sabitlenir, navigasyonda
    // yalnız O adres kabul edilir.
    callbackUrl: input.donusAdresi, kuralId: null }
  try {
    if (izin) await kuralKur(f)
    await kaydet(k, f)
    await chrome.alarms.create('cleanup', { periodInMinutes: 1 })
    await chrome.tabs.update(tab.id, { url: sor
      ? chrome.runtime.getURL(`baslat.html?akis=${encodeURIComponent(f.flow_id)}`)
      : f.loginUrl })
  } catch (e) {
    await chrome.storage.session.remove(k)
    await kuralKaldir(f)
    await chrome.tabs.remove(tab.id).catch(() => {})
    throw e
  }
  await rozetiTazele()
  return { ok: true, yakalama: izin ? 'tam' : sor ? 'soruluyor' : 'temel' }
}

/**
 * GİRİŞ SEKMESİNE GİT — kapandıysa AYNI akışla yeniden aç.
 *
 * Uygulama eskiden "e-Devlet girişini aç" bağlantısıyla İKİNCİ bir sekme
 * açtırıyordu; eklenti yalnız kendi açtığı sekmeyi izlediği için orada biten
 * girişin dönüşü kaçıyor ve adres elle kopyalanmak zorunda kalıyordu.
 */
async function odakla(k, f) {
  let tab = await chrome.tabs.get(f.loginTabId).catch(() => null)
  if (tab) {
    await chrome.tabs.update(tab.id, { active: true })
    await chrome.windows.update(tab.windowId, { focused: true }).catch(() => {})
    return { ok: true }
  }
  if (f.callback) return { ok: true }
  tab = await chrome.tabs.create({ url: 'about:blank', active: true })
  await kuralKaldir(f)
  f.loginTabId = tab.id
  f.sekmeKapandi = false
  if (await izinVar(f.profil)) await kuralKur(f)
  await kaydet(k, f)
  await chrome.tabs.update(tab.id, { url: f.loginUrl })
  await rozetiTazele()
  return { ok: true, yenidenAcildi: true }
}

async function uygulamaIslemi(m, sender) {
  if (!allowedSender(sender)) throw hata('kaynak', 'İzin verilmeyen kaynak.')
  await cleanup()
  // YETENEK BİLDİRİMİ: `version` PROTOKOL sürümü ve 1'de kalıyor (eski
  // uygulama ona bakıyor); desteklenen akışlar ve yetenekler AYRI alanlarda.
  // Alan yoksa uygulama "yalnız mobil" varsayıyor — 0.1.0/0.1.3 öyleydi.
  if (m.action === 'ping') {
    return { ok: true, version: 1, profiller: PROFIL_ADLARI, surum: SURUM, yetenekler: YETENEKLER }
  }
  if (m.action === 'start') return baslat(m, sender)
  if (typeof m.flowId !== 'string') throw hata('akis_yok', 'Akış bulunamadı.')
  const k = key(m.flowId)
  const f = (await chrome.storage.session.get(k))[k]
  if (!f || f.sahipsiz || !owns(f, sender)) throw hata('akis_yok', AKIS_YOK)
  if (m.action === 'poll') {
    return { ok: true, url: f.callback || null, durum: durumu(f), ...(f.hata ? { error: f.hata } : {}) }
  }
  if (m.action === 'focus') return odakla(k, f)
  if (m.action === 'cancel' || m.action === 'finish') {
    const bitti = m.action === 'finish' && !!f.callback
    await akisSil(k, f)
    await sonucYaz(f, bitti ? 'aktarildi' : 'iptal')
    // Keep the callback tab available for manual recovery unless the server
    // has acknowledged a successful exchange through the web application.
    if (bitti) {
      await chrome.tabs.remove(f.loginTabId).catch(() => {})
      rozet('alindi')
      setTimeout(() => { void serial(rozetiTazele).catch(() => {}) }, 4000)
    } else {
      await rozetiTazele()
    }
    return { ok: true }
  }
  throw hata('islem', 'Geçersiz işlem.')
}

// ── EKLENTİNİN KENDİ SAYFALARINDAN GELENLER ─────────────────────────────────
function icSayfaMi(sender) {
  return sender?.id === chrome.runtime.id && typeof sender.url === 'string'
    && sender.url.startsWith(chrome.runtime.getURL(''))
}

async function popupDurumu() {
  const aktif = (await flows()).map(([, f]) => f).filter((f) => !f.sahipsiz)
  let son = null
  try { son = (await chrome.storage.local.get('son')).son || null } catch { /* yok say */ }
  return {
    ok: true, surum: SURUM, izin: await izinVar(), izinKarari: await izinKarari(),
    akislar: aktif.map((f) => ({ profil: f.profil, durum: durumu(f),
      kalanSn: Math.max(0, Math.round((f.expires - Date.now()) / 1000)) })),
    son,
  }
}

/** İzin açılır pencereden ya da Chrome ayarlarından değişti: açık akışlara uygula. */
async function izinDegisti() {
  const izin = await izinVar()
  try { await chrome.storage.local.set({ izin_karari: izin ? 'evet' : 'hayir' }) } catch { /* yok say */ }
  for (const [k, f] of await flows()) {
    if (f.sahipsiz || f.callback) continue
    const izin = await izinVar(f.profil)
    if (izin && !f.kuralId) await kuralKur(f).catch(() => {})
    else if (!izin && f.kuralId) await kuralKaldir(f)
    else continue
    await kaydet(k, f)
  }
}

/**
 * Yönlendirilen dönüş (`donus.html`). Akış SEKMEDEN bulunur: sayfa ancak
 * eklentinin açtığı giriş sekmesinde, o sekmeye bağlı kuralla açılabilir.
 */
async function donusAl(bulunan, m) {
  const sorgu = new URLSearchParams(typeof m.sorgu === 'string' ? m.sorgu : '')
  const profil = sorgu.get('p')
  sorgu.delete('p')
  if (!bulunan) return { ok: false, kod: 'akis_yok', error: AKIS_YOK }
  const [k, f] = bulunan
  if (f.sahipsiz) {
    return { ok: false, kod: 'uygulama_kapandi', error: 'AvukatOS sayfası bu giriş sürerken yenilendi.' }
  }
  if (profil !== f.profil) throw hata('uyusmuyor', 'Dönüş bu girişe ait değil.')
  if (f.profil === 'uets') {
    // UETS dönüşü kod taşımaz: takası sunucu `state` ile yapar. Eklenti
    // yalnız dönüşün BU akışa geldiğini kaydeder ve uygulamayı öne getirir.
    if (sorgu.get('state') !== f.state) throw hata('uyusmuyor', 'Dönüş bu girişe ait değil.')
    const kaydedildi = await donusuKaydet(k, f, `uets:${f.state}`)
    await rozetiTazele()
    if (!kaydedildi) return { ok: false, kod: 'uygulama_kapandi', error: 'AvukatOS sayfası kapanmış.' }
    return { ok: true, durum: 'alindi', profil: 'uets' }
  }
  if (!sorgu.get('code') && sorgu.get('error')) {
    // e-Devlet girişi iptal edildi ya da reddedildi: uygulama beklemeyi bırakır.
    if (sorgu.get('state') !== f.state) throw hata('uyusmuyor', 'Dönüş bu girişe ait değil.')
    f.hata = 'e-Devlet girişi tamamlanmadı. Girişi yeniden başlatabilirsiniz.'
    await kaydet(k, f)
    const app = await chrome.tabs.get(f.tabId).catch(() => null)
    if (app) await chrome.tabs.update(f.tabId, { active: true }).catch(() => {})
    await rozetiTazele()
    return { ok: true, durum: 'hata' }
  }
  const url = callbackUrl(`${f.callbackUrl}?${sorgu}`, f.state, f.callbackUrl)
  if (!url) throw hata('uyusmuyor', 'Dönüş bu girişe ait değil.')
  const kaydedildi = await donusuKaydet(k, f, url)
  await rozetiTazele()
  if (!kaydedildi) return { ok: false, kod: 'uygulama_kapandi', error: 'AvukatOS sayfası kapanmış.' }
  return { ok: true, durum: 'alindi' }
}

async function icIslem(m, sender) {
  await cleanup()
  if (m.action === 'durum') return popupDurumu()
  if (m.action === 'izin-degisti') { await izinDegisti(); return popupDurumu() }
  if (m.action === 'odak') {
    const son = (await flows()).filter(([, f]) => !f.sahipsiz).pop()
    if (!son) throw hata('akis_yok', 'Açık giriş yok.')
    return odakla(...son)
  }
  const tabId = sender.tab?.id
  const bulunan = Number.isInteger(tabId)
    ? (await flows()).find(([, f]) => f.loginTabId === tabId) || null : null
  if (m.action === 'akis-bilgi') {
    if (!bulunan) throw hata('akis_yok', AKIS_YOK)
    return { ok: true, profil: bulunan[1].profil }
  }
  if (m.action === 'devam') {
    if (!bulunan) throw hata('akis_yok', AKIS_YOK)
    const [k, f] = bulunan
    const izin = await izinVar(f.profil)
    try { await chrome.storage.local.set({ izin_karari: izin ? 'evet' : 'hayir' }) } catch { /* yok say */ }
    if (izin) await kuralKur(f)
    await kaydet(k, f)
    await chrome.tabs.update(tabId, { url: f.loginUrl })
    return { ok: true }
  }
  if (m.action === 'donus') return donusAl(bulunan, m)
  throw hata('islem', 'Geçersiz işlem.')
}

// Rozet yalnız durum DEĞİŞEN yerlerde tazelenir; her yoklamada tazelemek
// bitişteki kısa "✓"yu hemen silerdi.
const handle = (m, sender) => (icSayfaMi(sender) ? icIslem(m, sender) : uygulamaIslemi(m, sender))

chrome.runtime.onMessage.addListener((m, sender, reply) => {
  if (!m || m.channel !== CHANNEL) return false
  serial(() => handle(m, sender)).then(reply, (e) => reply(e instanceof EklentiHatasi
    ? { ok: false, kod: e.kod, error: e.message }
    : { ok: false, kod: 'beklenmeyen',
        error: 'Otomatik bağlantı sürdürülemedi. Elle devam edin veya girişi yeniden başlatın.' }))
  return true
})

function navigation(event, starting = false) {
  if (event.frameId !== 0) return
  void serial(async () => {
    await cleanup()
    for (const [k, f] of await flows()) {
      // UYGULAMA SAYFASI YENİLENDİ/YÖNLENDİ: belge bağı düştü, yoklama artık
      // yapılamaz. Akış SİLİNMEZ, SAHİPSİZ kalır: giriş sekmesindeki dönüş
      // sayfası avukata "AvukatOS kapanmış, adresi kopyala" diyebilsin diye.
      if (event.tabId === f.tabId) {
        if (starting && !f.sahipsiz) { f.sahipsiz = true; await kaydet(k, f) }
        continue
      }
      if (event.tabId !== f.loginTabId || f.callback || f.sahipsiz) continue
      if (f.profil === 'uets') {
        // KURAL YOKSA (izin verilmedi) YEDEK: PTT portalına dönüş görüldü.
        // Sekme hemen eklenti sayfasına çevrilir ki PTT'nin kendi takası
        // mümkünse çalışmasın; dönüş yine de kaydedilir.
        const isaret = uetsDonusu(event.url, f.state)
        if (!isaret) continue
        if (starting) {
          await chrome.tabs.update(f.loginTabId, {
            url: `${chrome.runtime.getURL('donus.html')}?p=uets&state=${encodeURIComponent(f.state)}`,
          }).catch(() => {})
        }
        await donusuKaydet(k, f, isaret)
        continue
      }
      const url = callbackUrl(event.url, f.state, f.callbackUrl)
      if (!url) continue
      await donusuKaydet(k, f, url)
    }
    await rozetiTazele()
  }).catch(() => {})
}

// YEDEK YOL (izin yoksa ya da kural bir sebeple uygulanmadıysa): gezinme olayları.
// HTTP 302 redirects can expose only the initial URL in onBeforeNavigate.
// The committed URL is the OAuth destination. Also capture a valid callback
// when UYAP's landing page fails to load; identity/state checks stay identical.
chrome.webNavigation.onBeforeNavigate.addListener(event => navigation(event, true))
chrome.webNavigation.onCommitted.addListener(event => navigation(event))
chrome.webNavigation.onErrorOccurred.addListener(event => navigation(event))

chrome.tabs.onRemoved.addListener((tabId) => {
  void serial(async () => {
    for (const [k, f] of await flows()) {
      if (f.tabId === tabId) { await akisSil(k, f); continue }
      if (f.loginTabId !== tabId) continue
      if (f.sahipsiz) { await akisSil(k, f); continue }
      // GİRİŞ SEKMESİ KAPANDI: akış DURUR (uygulama "yeniden aç" diyebilsin);
      // sekmeye bağlı kural kalkar.
      await kuralKaldir(f)
      if (!f.callback) f.sekmeKapandi = true
      await kaydet(k, f)
    }
    await rozetiTazele()
  }).catch(() => {})
})
chrome.alarms.onAlarm.addListener(() => { void serial(async () => { await cleanup(); await rozetiTazele() }).catch(() => {}) })
chrome.permissions?.onAdded?.addListener(() => { void serial(izinDegisti).catch(() => {}) })
chrome.permissions?.onRemoved?.addListener(() => { void serial(izinDegisti).catch(() => {}) })

// KURULUM/GÜNCELLEMEDE SAYFA YENİLEMEDEN TANINMA. Chrome, açık sekmelere
// içerik betiğini kendiliğinden eklemiyor; kullanıcı mağazadan kurup AvukatOS'a
// döndüğünde eklenti "yok" görünüyordu (22 Eylül 2026: sayfa yenilemesi de
// yetmedi, Chrome yeniden başlatılınca çalıştı).
chrome.runtime.onInstalled?.addListener(() => {
  void (async () => {
    const matches = chrome.runtime.getManifest().content_scripts?.[0]?.matches || []
    const acik = await chrome.tabs.query({ url: matches })
    for (const t of acik) {
      await chrome.scripting.executeScript({ target: { tabId: t.id }, files: ['bridge.js'] }).catch(() => {})
    }
  })().catch(() => {})
})

// Worker yeniden başladığında: hiçbir akışa ait olmayan kural kalmasın.
void serial(async () => {
  const kurallar = await chrome.declarativeNetRequest.getSessionRules().catch(() => [])
  const kullanilan = new Set((await flows()).map(([, f]) => f.kuralId).filter(Boolean))
  const yetim = kurallar.map((r) => r.id).filter((id) => !kullanilan.has(id))
  if (yetim.length) await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: yetim }).catch(() => {})
  await rozetiTazele()
}).catch(() => {})
