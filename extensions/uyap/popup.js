// Simgeye tıklayınca: eklenti ne yapıyor, izin durumu, son giriş.
// 0.1.x'te simge hiçbir şey göstermiyordu; avukat eklentinin çalışıp
// çalışmadığını ancak bağlantı denerken öğrenebiliyordu.
import { CHANNEL, IZIN_DESENLERI } from './protocol.mjs'

const $ = (id) => document.getElementById(id)
const PROFIL = { web: 'UYAP Portal', mobil: 'UYAP Mobil' }
const SONUC = {
  aktarildi: ['yesil', 'bağlantı kuruldu'],
  iptal: ['', 'vazgeçildi'],
  suresi_doldu: ['sari', 'süresi doldu'],
}
const AVUKATOS = ['https://avukatos.com.tr/*', 'https://www.avukatos.com.tr/*']

const sor = (action) => chrome.runtime.sendMessage({ channel: CHANNEL, action })

function satir(el, renk, ana, alt, dugme) {
  el.hidden = false
  el.replaceChildren()
  const nokta = document.createElement('span')
  nokta.className = `nokta ${renk}`
  const metin = document.createElement('span')
  metin.textContent = ana
  el.append(nokta, metin)
  if (alt || dugme) {
    const a = document.createElement('div')
    a.className = 'alt'
    if (alt) a.append(alt)
    if (dugme) {
      const b = document.createElement('button')
      b.type = 'button'
      b.textContent = dugme.metin
      b.addEventListener('click', dugme.tik)
      if (alt) a.append(document.createElement('br'))
      a.append(b)
    }
    el.append(a)
  }
}

const dakika = (sn) => (sn >= 60 ? `${Math.floor(sn / 60)} dk kaldı` : `${sn} sn kaldı`)
const saat = (t) => new Intl.DateTimeFormat('tr-TR', {
  day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit',
}).format(t)

async function goster() {
  let d
  try { d = await sor('durum') } catch { d = null }
  if (!d?.ok) {
    satir($('akis'), 'kirmizi', 'Eklentinin durumu okunamadı.', 'Chrome\'u yeniden başlatmayı deneyin.')
    return
  }
  $('surum').textContent = `v${d.surum}`

  const a = d.akislar[d.akislar.length - 1]
  if (!a) {
    satir($('akis'), '', 'Açık giriş yok.',
      "Bağlantıyı AvukatOS'taki UYAP penceresinden \"Eklentiyle bağlan\" ile başlatın.")
  } else if (a.durum === 'alindi') {
    satir($('akis'), 'yesil', `${PROFIL[a.profil]}: dönüş alındı`, 'AvukatOS bağlantıyı tamamlıyor.')
  } else if (a.durum === 'hata') {
    satir($('akis'), 'kirmizi', `${PROFIL[a.profil]}: e-Devlet girişi tamamlanmadı`,
      "AvukatOS'tan girişi yeniden başlatabilirsiniz.")
  } else {
    const kapali = a.durum === 'sekme_kapali'
    satir($('akis'), 'mavi', `${PROFIL[a.profil]}: e-Devlet girişi bekleniyor`,
      kapali ? `Giriş sekmesi kapandı · ${dakika(a.kalanSn)}` : dakika(a.kalanSn),
      { metin: kapali ? 'Giriş sekmesini yeniden aç' : 'Giriş sekmesine git',
        tik: async () => { await sor('odak').catch(() => {}); window.close() } })
  }

  if (d.izin) {
    satir($('izin'), 'yesil', 'Otomatik dönüş: tam',
      'Dönüş, UYAP sayfası yüklenmeden yakalanır.')
  } else {
    satir($('izin'), 'sari', 'Otomatik dönüş: temel',
      'Bazı girişlerde dönüş kaçabilir; tam yakalama için bir kez izin verin.',
      { metin: 'Tam yakalamayı aç', tik: async () => {
        let verildi = false
        try { verildi = await chrome.permissions.request({ origins: IZIN_DESENLERI }) } catch { /* reddedildi */ }
        if (verildi) await sor('izin-degisti').catch(() => {})
        await goster()
      } })
  }

  if (d.son) {
    const [renk, metin] = SONUC[d.son.sonuc] || ['', d.son.sonuc]
    satir($('son'), renk, `Son giriş: ${PROFIL[d.son.profil] || ''} — ${metin}`, saat(d.son.zaman))
  }
}

$('ac').addEventListener('click', async () => {
  const [acik] = await chrome.tabs.query({ url: AVUKATOS }).catch(() => [])
  if (acik) {
    await chrome.tabs.update(acik.id, { active: true })
    await chrome.windows.update(acik.windowId, { focused: true }).catch(() => {})
  } else {
    await chrome.tabs.create({ url: 'https://avukatos.com.tr/' })
  }
  window.close()
})

void goster()
