// Runs in the isolated world, only on the manifest's AvukatOS origins.
(() => {
  // YENİDEN ENJEKSİYONA DAYANIKLI: kurulum/güncellemede worker bu dosyayı
  // açık AvukatOS sekmelerine yeniden ekler (sayfa yenilemeden tanınma).
  // Aynı eklenti örneği iki kez eklerse ikinci dinleyici kurulmaz.
  if (globalThis.__avukatosUyapKoprusu) return
  globalThis.__avukatosUyapKoprusu = true
  const channel = 'avukatos-uyap-v1'
  const operations = new Set(['ping', 'start', 'poll', 'finish', 'cancel', 'focus'])
  // SAYFA EKLENTİYİ BEKLEMEDEN GÖRSÜN: gidiş-dönüş olmadan "kurulu, sürüm şu".
  try { document.documentElement.dataset.avukatosUyap = chrome.runtime.getManifest().version } catch { /* yok say */ }
  const canli = () => { try { return !!chrome.runtime?.id } catch { return false } }
  const dinle = async (event) => {
    const m = event.data
    if (event.source !== window || event.origin !== location.origin || !m
        || m.channel !== channel || m.direction !== 'request'
        || typeof m.id !== 'string' || m.id.length > 80 || !operations.has(m.action)) return
    // YETİM KÖPRÜ SUSAR. Eklenti güncellenince eski köprünün bağlamı ölür ama
    // dinleyicisi sayfada kalır; 0.1.x o hâlde HATA cevabı veriyordu ve bu
    // cevap yeni köprünün başarılı cevabından ÖNCE varıp akışı düşürüyordu.
    if (!canli()) { window.removeEventListener('message', dinle); return }
    let result
    try { result = await chrome.runtime.sendMessage({ channel, action: m.action, flow: m.flow, flowId: m.flowId }) }
    catch {
      if (!canli()) { window.removeEventListener('message', dinle); return }
      result = { ok: false, kod: 'eklenti_erisilemiyor',
        error: 'Eklentiye erişilemiyor. Sayfayı yenileyin veya elle devam edin.' }
    }
    window.postMessage({ channel, direction: 'response', id: m.id, result }, location.origin)
  }
  window.addEventListener('message', dinle)
})()
