'use strict';
// Gezer eşitleme sunucusu (LifeOS Yönetim Paneli / avukathesap.com için).
//
// Sunucu içerik görmez: cihazlar her şeyi halka anahtarıyla (ChaCha20-Poly1305)
// şifreler; burada yalnız şifreli bloklar, sürüm numaraları ve cihaz kimlikleri durur.
// Ek paket gerekmez. Kurulum (yonetim/server.js, "// Auth check" satırından ÖNCE):
//
//   if (await require('./lib/gezer-sync.cjs').handle(req, res)) return;
//
// Veri dizini: GEZER_SYNC_DIR (ön tanımlı <panel>/data/gezer-sync), 0700.
// Protokol: Gezer deposunda docs/AKIS-PROTOKOLU.md

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const PREFIX = '/api/gezer/v1';
const DIR = process.env.GEZER_SYNC_DIR || path.join(__dirname, '..', 'data', 'gezer-sync');
const LIMIT = {
  body: 10 * 1024 * 1024,      // tek istek
  blob: 8 * 1024 * 1024,       // tek şifreli blok (yer imleri + notlar)
  item: 96 * 1024,             // tek paylaşım
  group: 64 * 1024 * 1024,     // bir halkanın toplam bloğu
  devices: 24,
  blobs: 64,
  items: 500,
  itemAgeMs: 30 * 24 * 3600 * 1000,
  inviteMs: 10 * 60 * 1000,
  idleGroupMs: 365 * 24 * 3600 * 1000,
};
const RE = {
  group: /^[0-9a-f]{32}$/,
  device: /^[0-9a-f]{16}$/,
  key: /^(lib|vault|tabs-[0-9a-f]{16})$/,
  b64: /^[A-Za-z0-9+/]+={0,2}$/,
  secret: /^[A-Za-z0-9_-]{16,64}$/,
};

class SyncError extends Error {
  constructor(message, status = 400, extra = {}) { super(message); this.status = status; this.extra = extra; }
}

// ── yardımcılar ─────────────────────────────────────────────────────────────
const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex');
const rand = (n) => crypto.randomBytes(n);
const now = () => Date.now();
const same = (a, b) => {
  const x = Buffer.from(String(a)); const y = Buffer.from(String(b));
  return x.length === y.length && crypto.timingSafeEqual(x, y);
};

function sealed(value, max) {
  if (typeof value !== 'string' || value.length < 40 || value.length > max * 1.4 || !RE.b64.test(value))
    throw new SyncError('Şifreli veri geçersiz.');
  return value;
}
function shortSealed(value) { return value === undefined || value === '' ? '' : sealed(value, 1024); }
function platform(value) { return ['linux', 'android'].includes(value) ? value : 'linux'; }

function groupDir(group) { return path.join(DIR, group); }
function readJson(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return fallback; }
}
function writeJson(file, value) {
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  const tmp = `${file}.${process.pid}.${rand(4).toString('hex')}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(value), { mode: 0o600 });
  fs.renameSync(tmp, file);
}
function loadMeta(group) {
  const meta = readJson(path.join(groupDir(group), 'meta.json'), null);
  if (!meta) throw new SyncError('Eşitleme halkası bulunamadı.', 404);
  return meta;
}
const saveMeta = (group, meta) => writeJson(path.join(groupDir(group), 'meta.json'), meta);
const blobFile = (group, key) => path.join(groupDir(group), 'blobs', `${key}.json`);
const itemsFile = (group) => path.join(groupDir(group), 'items.json');

function issueToken(group, device) {
  const secret = rand(32).toString('base64url');
  return { token: `${group}.${device}.${secret}`, hash: sha(secret) };
}

// Basit hız sınırı (IP başına, bellekte)
const buckets = new Map();
function limit(ip, kind, max, windowMs) {
  const k = `${kind}|${ip}`; const t = now();
  const list = (buckets.get(k) || []).filter((x) => t - x < windowMs);
  if (list.length >= max) throw new SyncError('Çok fazla deneme. Biraz sonra tekrar dene.', 429);
  list.push(t); buckets.set(k, list);
  if (buckets.size > 20000) buckets.clear();
}
// Başlıklara yalnız yerel ya da özel ağdan gelen bağlantıda güvenilir: ters
// proxy (ör. Docker'daki Caddy, kaynak 10.0.0.1) oradan bağlanır. İnternetten
// doğrudan gelen biri başlık uydursa bile kendi adresiyle sayılır.
function trustedProxy(addr) {
  const a = String(addr).replace(/^::ffff:/, '');
  return a === '::1' || /^127\./.test(a) || /^10\./.test(a) || /^192\.168\./.test(a)
    || /^172\.(1[6-9]|2\d|3[01])\./.test(a) || /^f[cd][0-9a-f]{2}:/i.test(a);
}
function clientIp(req) {
  const remote = req.socket.remoteAddress || '';
  if (!trustedProxy(remote)) return remote;
  // X-Real-IP'yi proxy kendisi yazar (Caddy: header_up X-Real-IP {remote_host}),
  // istemcinin gönderdiğini ezer. X-Forwarded-For'da ise ilk öğe istemcinin
  // uydurabileceği değerdir; proxy'nin eklediği son öğe alınır.
  const real = String(req.headers['x-real-ip'] || '').trim();
  const fwd = String(req.headers['x-forwarded-for'] || '').split(',').map((s) => s.trim()).filter(Boolean).pop();
  // X-Real-IP de özel bir adressa (ör. Cloudflare Tüneli'nin yerel ucu) asıl
  // istemciyi Cloudflare'in başlığı taşır.
  if (real && !trustedProxy(real)) return real;
  return String(req.headers['cf-connecting-ip'] || '').trim() || fwd || real || remote;
}

function body(req) {
  return new Promise((resolve, reject) => {
    const chunks = []; let size = 0;
    const timer = setTimeout(() => reject(new SyncError('İstek zaman aşımına uğradı.', 408)), 30000);
    req.on('data', (c) => {
      size += c.length;
      if (size > LIMIT.body) { clearTimeout(timer); reject(new SyncError('İstek çok büyük.', 413)); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => {
      clearTimeout(timer);
      try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}')); }
      catch { reject(new SyncError('Geçersiz JSON.')); }
    });
    req.on('error', () => { clearTimeout(timer); reject(new SyncError('Bağlantı kesildi.')); });
  });
}

function authenticate(req) {
  const m = /^Bearer ([0-9a-f]{32})\.([0-9a-f]{16})\.([A-Za-z0-9_-]{40,64})$/.exec(req.headers.authorization || '');
  if (!m) throw new SyncError('Kimlik doğrulanamadı.', 401);
  const [, group, device, secret] = m;
  let meta;
  try { meta = loadMeta(group); } catch { throw new SyncError('Kimlik doğrulanamadı.', 401); }
  const dev = meta.devices.find((d) => d.id === device);
  if (!dev || !same(dev.tokenHash, sha(secret))) throw new SyncError('Kimlik doğrulanamadı.', 401);
  if (now() - (dev.lastSeen || 0) > 30000) { dev.lastSeen = now(); saveMeta(group, meta); }
  return { group, device, meta };
}

function newDevice(meta, input) {
  if (meta.devices.length >= LIMIT.devices) throw new SyncError('Bu halkada çok fazla cihaz var.', 409);
  let id; do { id = rand(8).toString('hex'); } while (meta.devices.some((d) => d.id === id));
  const { token, hash } = issueToken(meta.group, id);
  meta.devices.push({ id, tokenHash: hash, name: shortSealed(input.name), platform: platform(input.platform), created: now(), lastSeen: now() });
  return { device: id, token };
}

function groupSize(group, meta, exceptKey) {
  return Object.entries(meta.blobs).reduce((n, [k, b]) => n + (k === exceptKey ? 0 : b.size || 0), 0);
}

// ── uçlar ───────────────────────────────────────────────────────────────────
const routes = {
  // Yeni halka; isteyen cihaz ilk üyedir.
  'POST /group': async (req, input) => {
    limit(clientIp(req), 'group', 10, 3600 * 1000);
    if (!RE.group.test(input.group || '')) throw new SyncError('Halka kimliği geçersiz.');
    if (fs.existsSync(groupDir(input.group))) throw new SyncError('Bu halka zaten var.', 409);
    const meta = { v: 1, group: input.group, created: now(), devices: [], invites: [], blobs: {}, seq: 0 };
    const out = newDevice(meta, input);
    saveMeta(input.group, meta);
    return out;
  },

  // Eşleştirme daveti: QR'daki tek kullanımlık giriş anahtarının özeti saklanır.
  'POST /invite': async (req, input, auth) => {
    if (!RE.secret.test(input.secret || '')) throw new SyncError('Davet anahtarı geçersiz.');
    const t = now();
    auth.meta.invites = auth.meta.invites.filter((i) => i.expires > t).slice(-4);
    auth.meta.invites.push({ hash: sha(input.secret), expires: t + LIMIT.inviteMs, by: auth.device });
    saveMeta(auth.group, auth.meta);
    return { expires: t + LIMIT.inviteMs };
  },

  'POST /join': async (req, input) => {
    limit(clientIp(req), 'join', 20, 10 * 60 * 1000);
    if (!RE.group.test(input.group || '') || !RE.secret.test(input.secret || ''))
      throw new SyncError('Eşleştirme kodu geçersiz.');
    let meta;
    try { meta = loadMeta(input.group); } catch { throw new SyncError('Eşleştirme kodu geçersiz ya da süresi dolmuş.', 403); }
    const h = sha(input.secret); const t = now();
    const invite = meta.invites.find((i) => i.expires > t && same(i.hash, h));
    if (!invite) throw new SyncError('Eşleştirme kodu geçersiz ya da süresi dolmuş.', 403);
    meta.invites = meta.invites.filter((i) => i !== invite && i.expires > t);
    const out = newDevice(meta, input);
    saveMeta(input.group, meta);
    return out;
  },

  'GET /state': async (req, input, auth) => ({
    devices: auth.meta.devices.map((d) => ({ id: d.id, name: d.name, platform: d.platform, lastSeen: d.lastSeen })),
    blobs: Object.fromEntries(Object.entries(auth.meta.blobs).map(([k, b]) => [k, { ver: b.ver, at: b.at, by: b.by }])),
    seq: auth.meta.seq,
    me: auth.device,
  }),

  'POST /device': async (req, input, auth) => {
    const dev = auth.meta.devices.find((d) => d.id === auth.device);
    dev.name = shortSealed(input.name);
    saveMeta(auth.group, auth.meta);
    return {};
  },

  'DELETE /device': async (req, input, auth) => {
    const id = input.id || auth.device;
    if (!RE.device.test(id)) throw new SyncError('Cihaz kimliği geçersiz.');
    const meta = auth.meta;
    if (!meta.devices.some((d) => d.id === id)) return {};
    meta.devices = meta.devices.filter((d) => d.id !== id);
    const tabs = `tabs-${id}`;
    if (meta.blobs[tabs]) { delete meta.blobs[tabs]; fs.rmSync(blobFile(auth.group, tabs), { force: true }); }
    if (meta.devices.length === 0) { fs.rmSync(groupDir(auth.group), { recursive: true, force: true }); return { deleted: true }; }
    saveMeta(auth.group, meta);
    return {};
  },

  'GET /blob': async (req, input, auth) => {
    if (!RE.key.test(input.key || '')) throw new SyncError('Anahtar geçersiz.');
    const b = auth.meta.blobs[input.key];
    if (!b) throw new SyncError('Kayıt yok.', 404);
    const stored = readJson(blobFile(auth.group, input.key), null);
    if (!stored) throw new SyncError('Kayıt okunamadı.', 500);
    return { ver: b.ver, at: b.at, by: b.by, data: stored.data };
  },

  // Sürüm denetimli yazma: base güncel sürüm değilse 409 + güncel sürüm.
  // Sekme blokları (tabs-<cihaz>) yalnız o cihazca, sürüm denetimsiz (base: -1) yazılır.
  'PUT /blob': async (req, input, auth) => {
    const key = input.key || '';
    if (!RE.key.test(key)) throw new SyncError('Anahtar geçersiz.');
    if (key.startsWith('tabs-') && key !== `tabs-${auth.device}`) throw new SyncError('Başka cihazın sekmeleri yazılamaz.', 403);
    const data = sealed(input.data, LIMIT.blob);
    const meta = auth.meta; const cur = meta.blobs[key];
    const curVer = cur ? cur.ver : 0;
    if (!key.startsWith('tabs-') && Number(input.base) !== curVer) throw new SyncError('Daha yeni bir sürüm var.', 409, { ver: curVer });
    if (!cur && Object.keys(meta.blobs).length >= LIMIT.blobs) throw new SyncError('Çok fazla kayıt.', 409);
    if (groupSize(auth.group, meta, key) + data.length > LIMIT.group) throw new SyncError('Eşitleme alanı doldu.', 413);
    const ver = curVer + 1;
    writeJson(blobFile(auth.group, key), { data });
    meta.blobs[key] = { ver, at: now(), by: auth.device, size: data.length };
    saveMeta(auth.group, meta);
    return { ver };
  },

  'POST /items': async (req, input, auth) => {
    const data = sealed(input.data, LIMIT.item);
    const target = input.target ? String(input.target) : '';
    if (target && !RE.device.test(target)) throw new SyncError('Hedef cihaz geçersiz.');
    const t = now(); const meta = auth.meta;
    const items = readJson(itemsFile(auth.group), []).filter((i) => t - i.at < LIMIT.itemAgeMs);
    meta.seq += 1;
    items.push({ seq: meta.seq, by: auth.device, at: t, target, data });
    writeJson(itemsFile(auth.group), items.slice(-LIMIT.items));
    saveMeta(auth.group, meta);
    return { seq: meta.seq };
  },

  'GET /items': async (req, input, auth) => {
    const after = Math.max(0, Number(input.after) || 0);
    const items = readJson(itemsFile(auth.group), [])
      .filter((i) => i.seq > after && (!i.target || i.target === auth.device || i.by === auth.device))
      .slice(0, 200)
      .map(({ seq, by, at, data }) => ({ seq, by, at, data }));
    return { items, seq: auth.meta.seq };
  },
};
const PUBLIC = new Set(['POST /group', 'POST /join']);

// Bir yıl hiç görülmeyen halkaları sil (günde bir).
function sweep() {
  let groups = [];
  try { groups = fs.readdirSync(DIR).filter((g) => RE.group.test(g)); } catch { return; }
  const t = now();
  for (const g of groups) {
    const meta = readJson(path.join(groupDir(g), 'meta.json'), null);
    const last = meta ? Math.max(meta.created || 0, ...meta.devices.map((d) => d.lastSeen || 0)) : 0;
    if (!meta || t - last > LIMIT.idleGroupMs) fs.rmSync(groupDir(g), { recursive: true, force: true });
  }
}
let sweeper = null;

async function handle(req, res) {
  const url = new URL(req.url, 'http://localhost');
  if (!url.pathname.startsWith(PREFIX + '/')) return false;
  if (!sweeper) { sweeper = setInterval(sweep, 24 * 3600 * 1000); sweeper.unref(); }
  const send = (status, data) => {
    res.writeHead(status, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    });
    res.end(JSON.stringify(data));
  };
  try {
    const name = `${req.method} ${url.pathname.slice(PREFIX.length)}`;
    const route = routes[name];
    if (!route) throw new SyncError('Bulunamadı.', 404);
    fs.mkdirSync(DIR, { recursive: true, mode: 0o700 });
    const auth = PUBLIC.has(name) ? null : authenticate(req);
    const query = Object.fromEntries(url.searchParams);
    const input = ['POST', 'PUT'].includes(req.method) ? { ...query, ...(await body(req)) } : query;
    // Gövde beklenirken başka bir cihaz meta.json'u değiştirmiş olabilir: bayat kopyayı yazmamak için
    // yeniden okunur. Bundan sonrası eşzamanlıdır (rotalarda await yok), okuma-değiştirme-yazma bölünmez.
    if (auth && input !== query) {
      try { auth.meta = loadMeta(auth.group); } catch { throw new SyncError('Kimlik doğrulanamadı.', 401); }
      if (!auth.meta.devices.some((d) => d.id === auth.device)) throw new SyncError('Kimlik doğrulanamadı.', 401);
    }
    send(200, { ok: true, ...(await route(req, input, auth)) });
  } catch (err) {
    if (err instanceof SyncError) send(err.status, { ok: false, error: err.message, ...err.extra });
    else { console.error('[gezer-sync]', err && err.message); send(500, { ok: false, error: 'Sunucu hatası.' }); }
  }
  return true;
}

module.exports = { handle, _internal: { sweep, clientIp, LIMIT, DIR } };
