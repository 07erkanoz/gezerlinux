// e-Devlet dönüşü buraya YÖNLENDİRİLİR (bkz. `donusKurali`): kod UYAP'a
// tarayıcıdan hiç gitmez ve sekmede UYAP'ın XML hata sayfası kalmaz.
import { CHANNEL, profilDonusu } from './protocol.mjs'

const $ = (id) => document.getElementById(id)
const sorgu = location.search.slice(1)
const p = new URLSearchParams(sorgu)
// KOD ADRES ÇUBUĞUNDA VE GEÇMİŞTE KALMASIN: tek kullanımlık, bellekte yeter.
history.replaceState(null, '', location.pathname)

/** Elle aktarım için UYAP'ın beklediği dönüş adresi — yalnız code + state. */
function yedekAdres() {
  const donus = profilDonusu(p.get('p'))
  const code = p.get('code')
  const state = p.get('state')
  if (!donus || !code || state === null) return null
  return `${donus}?${new URLSearchParams({ code, state })}`
}

function goster(simge, baslik, metin, yedek = false) {
  $('simge').className = `simge ${simge}`
  $('baslik').textContent = baslik
  $('metin').textContent = metin
  $('yedek').hidden = !yedek
}

$('kopyala').addEventListener('click', async () => {
  const adres = yedekAdres()
  if (!adres) return
  try {
    await navigator.clipboard.writeText(adres)
    $('kopyala').textContent = 'Kopyalandı ✓'
  } catch {
    $('kopyala').textContent = 'Kopyalanamadı'
  }
})

async function gonder() {
  let r
  try { r = await chrome.runtime.sendMessage({ channel: CHANNEL, action: 'donus', sorgu }) }
  catch { r = { ok: false, kod: 'eklenti' } }
  if (r?.ok && r.durum === 'alindi') {
    goster('tamam', 'Giriş alındı',
      r.profil === 'uets'
        ? 'AvukatOS UETS bağlantısını sunucuda tamamlıyor. Bu sekme kendiliğinden kapanacak.'
        : 'AvukatOS bağlantıyı tamamlıyor. Bu sekme kendiliğinden kapanacak.')
    return
  }
  if (r?.ok && r.durum === 'hata') {
    goster('hata', 'e-Devlet girişi tamamlanmadı',
      "AvukatOS'a dönüp girişi yeniden başlatabilirsiniz. Bu sekmeyi kapatabilirsiniz.")
    return
  }
  // AKIŞ KAPANMIŞ ya da AvukatOS sayfası yenilenmiş: kod hâlâ kullanılmadı;
  // avukat adresi kopyalayıp açık bağlantı penceresine yapıştırabilir.
  const adres = yedekAdres()
  goster('uyari', "AvukatOS'taki giriş penceresi kapanmış",
    adres
      ? "Dönüş adresini kopyalayıp AvukatOS'taki UYAP bağlantı penceresine yapıştırın. Pencere de kapandıysa girişi yeniden başlatın."
      : "AvukatOS'a dönüp girişi yeniden başlatın.",
    !!adres)
}

void gonder()
