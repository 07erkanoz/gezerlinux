// İLK GİRİŞTE BİR KEZ: isteğe bağlı izin burada, kullanıcı tıklamasıyla istenir
// (Chrome izin isteğini yalnız eklenti sayfasındaki bir tıklamada kabul ediyor).
// Karar verildikten sonraki girişler bu sayfayı görmeden e-Devlet'e gider.
import { CHANNEL, IZIN_DESENLERI } from './protocol.mjs'

const $ = (id) => document.getElementById(id)
const PROFIL = { web: 'UYAP Avukat Portalı (web) bağlantısı', mobil: 'UYAP Mobil bağlantısı' }

function kapali(metin) {
  $('izin').disabled = true
  $('izinsiz').disabled = true
  $('hata').hidden = false
  $('hata').textContent = metin
}

async function devam(izin) {
  $('izin').disabled = true
  $('izinsiz').disabled = true
  let r
  try { r = await chrome.runtime.sendMessage({ channel: CHANNEL, action: 'devam', izin }) } catch { r = null }
  if (!r?.ok) kapali("Bu giriş AvukatOS'ta kapanmış. AvukatOS'a dönüp yeniden başlatın.")
}

$('izin').addEventListener('click', async () => {
  let verildi = false
  try { verildi = await chrome.permissions.request({ origins: IZIN_DESENLERI }) } catch { verildi = false }
  await devam(verildi)
})
$('izinsiz').addEventListener('click', () => void devam(false))

chrome.runtime.sendMessage({ channel: CHANNEL, action: 'akis-bilgi' }).then((r) => {
  if (r?.ok) $('profil').textContent = PROFIL[r.profil] || 'UYAP bağlantısı'
  else kapali("Bu giriş AvukatOS'ta kapanmış. AvukatOS'a dönüp yeniden başlatın.")
}).catch(() => {})
