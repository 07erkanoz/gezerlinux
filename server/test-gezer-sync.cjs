'use strict';
// node server/test-gezer-sync.cjs — sunucu modülünü geçici dizinde uçtan uca dener.
// GEZER_TEST_PORT verilirse sunucu açık kalır (Gezer istemcisiyle elle deneme için).
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');

process.env.GEZER_SYNC_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'gezer-sync-'));
const { handle, _internal } = require('./gezer-sync.cjs');

// İstemci IP'si: hız sınırı ters proxy arkasında kullanıcı başına işlemeli
{
  const ip = (remoteAddress, headers = {}) => _internal.clientIp({ socket: { remoteAddress }, headers });
  assert.equal(ip('10.0.0.1', { 'x-real-ip': '203.0.113.5' }), '203.0.113.5', 'Docker ağ geçidindeki Caddy');
  assert.equal(ip('::ffff:127.0.0.1', { 'x-real-ip': '203.0.113.5' }), '203.0.113.5');
  assert.equal(ip('198.51.100.7', { 'x-real-ip': '203.0.113.5' }), '198.51.100.7', 'doğrudan gelen başlık uyduramaz');
  assert.equal(ip('10.0.0.1', { 'x-forwarded-for': '1.1.1.1, 203.0.113.9' }), '203.0.113.9', 'XFF: proxy\'nin eklediği son öğe');
  assert.equal(ip('10.0.0.1', { 'x-real-ip': '127.0.0.1', 'cf-connecting-ip': '203.0.113.8' }), '203.0.113.8', 'Cloudflare Tüneli');
  assert.equal(ip('10.0.0.1'), '10.0.0.1');
}

const server = http.createServer(async (req, res) => {
  if (!(await handle(req, res))) { res.writeHead(404); res.end(); }
});

const fake = (n = 64) => crypto.randomBytes(n).toString('base64');

async function call(base, method, p, token, body) {
  const r = await fetch(base + '/api/gezer/v1' + p, {
    method,
    headers: { 'content-type': 'application/json', ...(token ? { authorization: 'Bearer ' + token } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  return { status: r.status, json: await r.json() };
}

server.listen(Number(process.env.GEZER_TEST_PORT || 0), '127.0.0.1', async () => {
  const base = `http://127.0.0.1:${server.address().port}`;
  if (process.env.GEZER_TEST_PORT) { console.log('dinleniyor:', base, process.env.GEZER_SYNC_DIR); return; }
  try {
    const group = crypto.randomBytes(16).toString('hex');
    const a = await call(base, 'POST', '/group', '', { group, name: fake(), platform: 'linux' });
    assert.equal(a.status, 200); assert.ok(a.json.token);
    assert.equal((await call(base, 'POST', '/group', '', { group })).status, 409);

    // Davet olmadan katılım reddedilir
    assert.equal((await call(base, 'POST', '/join', '', { group, secret: 'x'.repeat(24) })).status, 403);
    const secret = crypto.randomBytes(18).toString('base64url');
    assert.equal((await call(base, 'POST', '/invite', a.json.token, { secret })).status, 200);
    const b = await call(base, 'POST', '/join', '', { group, secret, name: fake(), platform: 'android' });
    assert.equal(b.status, 200);
    assert.equal((await call(base, 'POST', '/join', '', { group, secret })).status, 403, 'davet tek kullanımlık');

    // Sürüm denetimli yazma
    assert.equal((await call(base, 'PUT', '/blob?key=lib', a.json.token, { base: 0, data: fake(200) })).json.ver, 1);
    const conflict = await call(base, 'PUT', '/blob?key=lib', b.json.token, { base: 0, data: fake(200) });
    assert.equal(conflict.status, 409); assert.equal(conflict.json.ver, 1);
    assert.equal((await call(base, 'PUT', '/blob?key=lib', b.json.token, { base: 1, data: fake(200) })).json.ver, 2);
    assert.equal((await call(base, 'GET', '/blob?key=lib', a.json.token)).json.ver, 2);

    // Sekmeler yalnız sahibince
    assert.equal((await call(base, 'PUT', `/blob?key=tabs-${a.json.device}`, b.json.token, { base: -1, data: fake() })).status, 403);
    assert.equal((await call(base, 'PUT', `/blob?key=tabs-${b.json.device}`, b.json.token, { base: -1, data: fake() })).status, 200);

    // Paylaşımlar ve hedef
    await call(base, 'POST', '/items', a.json.token, { data: fake(), target: '' });
    await call(base, 'POST', '/items', a.json.token, { data: fake(), target: 'ffffffffffffffff' });
    const items = await call(base, 'GET', '/items?after=0', b.json.token);
    assert.equal(items.json.items.length, 1, 'başkasına giden öğe görünmemeli');

    const state = await call(base, 'GET', '/state', a.json.token);
    assert.equal(state.json.devices.length, 2);
    assert.ok(state.json.blobs.lib && state.json.blobs[`tabs-${b.json.device}`]);

    // Yetkisiz, bozuk ve çıkarılmış cihaz
    assert.equal((await call(base, 'GET', '/state', a.json.token.slice(0, -2) + 'xx')).status, 401);
    assert.equal((await call(base, 'PUT', '/blob?key=../x', a.json.token, { base: 0, data: fake() })).status, 400);
    assert.equal((await call(base, 'DELETE', `/device?id=${b.json.device}`, a.json.token)).status, 200);
    assert.equal((await call(base, 'GET', '/state', b.json.token)).status, 401);
    const last = await call(base, 'DELETE', '/device', a.json.token);
    assert.equal(last.json.deleted, true, 'son cihaz çıkınca halka silinir');
    assert.ok(!fs.existsSync(path.join(process.env.GEZER_SYNC_DIR, group)));
    console.log('gezer-sync: tüm denemeler geçti');
  } catch (e) {
    console.error(e); process.exitCode = 1;
  } finally {
    server.close();
    fs.rmSync(process.env.GEZER_SYNC_DIR, { recursive: true, force: true });
  }
});
