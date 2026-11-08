// Pikatesti: käynnistää palvelimen väliaikaisella datalla ja kokeilee API:n.
const { spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const assert = require('assert');
const http = require('http');

// Pyyntö vieraalla Host-otsakkeella = "muu laite" palvelimen näkökulmasta
function remote(method, url, { body, cookie } = {}) {
  return new Promise((resolve, reject) => {
    const data = body ? JSON.stringify(body) : null;
    const req = http.request({ host: '127.0.0.1', port: PORT, method, path: url, headers: {
      Host: 'puhelin.example:' + PORT, 'Content-Type': 'application/json', ...(cookie ? { Cookie: cookie } : {}),
    } }, (res) => {
      let buf = '';
      res.on('data', (c) => (buf += c));
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, json: JSON.parse(buf || '{}') }));
    });
    req.on('error', reject);
    if (data) req.write(data);
    req.end();
  });
}

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'line4r-test-'));
const PORT = 4799;
const srv = spawn(process.execPath, [path.join(__dirname, '..', 'server.js')], {
  env: { ...process.env, LINE4R_DATA_DIR: dir, LINE4R_PORT: String(PORT) }, stdio: 'inherit',
});
const base = `http://127.0.0.1:${PORT}`;
const call = async (method, url, body) => {
  const r = await fetch(base + url, { method, headers: { 'Content-Type': 'application/json' }, body: body && JSON.stringify(body) });
  const j = await r.json();
  if (!r.ok) throw Object.assign(new Error(j.error), { status: r.status });
  return j;
};

(async () => {
  try {
    for (let i = 0; i < 50; i++) { try { await call('GET', '/api/health'); break; } catch { await new Promise((r) => setTimeout(r, 100)); } }
    const s = await call('GET', '/api/state');
    assert.deepStrictEqual(s.projects.map((p) => p.name), ['Ihmi', 'Arkimatka', 'Sisu the Hedgehog', 'YouTube']);
    const yt = s.projects.find((p) => p.key === 'YT');
    const a = await call('POST', '/api/issues', { projectId: yt.id, title: 'Video 1', status: 'todo', priority: 2 });
    assert.strictEqual(a.number, 1);
    const b = await call('POST', '/api/issues', { projectId: yt.id, title: 'Thumbnail', parentId: a.id });
    assert.strictEqual(b.number, 2);
    const u = await call('PATCH', `/api/issues/${a.id}`, { status: 'done' });
    assert.ok(u.completedAt);
    await call('POST', `/api/issues/${a.id}/comments`, { body: 'Hyvä!' });
    await assert.rejects(call('POST', '/api/issues', { projectId: yt.id, title: '' }), /Otsikko/);
    await assert.rejects(call('POST', '/api/projects', { name: 'Dup', key: 'YT' }), /käytössä/);
    const p = await call('POST', '/api/projects', { name: 'Podcast' });
    assert.strictEqual(p.key, 'POD');
    const d = await call('POST', '/api/docs', { projectId: p.id, title: 'Jaksot' });
    await call('PATCH', `/api/docs/${d.id}`, { body: '- [ ] jakso 1' });
    await call('DELETE', `/api/issues/${a.id}`);
    const s2 = await call('GET', '/api/state');
    assert.ok(!s2.issues.some((i) => i.id === b.id), 'alaissue poistuu yläissuen mukana');
    assert.ok(!s2.comments.some((c) => c.issueId === a.id));
    // CSRF-suoja: väärä Content-Type hylätään
    const bad = await fetch(base + '/api/projects', { method: 'POST', body: 'name=x', headers: { 'Content-Type': 'text/plain' } });
    assert.strictEqual(bad.status, 415);
    await new Promise((r) => setTimeout(r, 300));
    const disk = JSON.parse(fs.readFileSync(path.join(dir, 'data.json'), 'utf8'));
    assert.ok(disk.projects.some((x) => x.key === 'POD'), 'data tallentuu levylle');

    // --- etäkäyttö ja kirjautuminen
    assert.strictEqual((await call('GET', '/api/state')).isLocal, true);
    assert.strictEqual((await remote('GET', '/api/state')).status, 401, 'muu laite ilman kirjautumista estetään');
    assert.strictEqual((await remote('POST', '/api/login', { body: { code: 'VAARA-KOODI' } })).status, 401);
    const cfg = await call('GET', '/api/remote');
    assert.match(cfg.code, /^[A-Z2-9]{5}-[A-Z2-9]{5}$/);
    assert.strictEqual(cfg.enabled, false);
    const ok = await remote('POST', '/api/login', { body: { code: cfg.code.toLowerCase().replace('-', ' ') } });
    assert.strictEqual(ok.status, 200);
    const cookie = ok.headers['set-cookie'][0].split(';')[0];
    const st = await remote('GET', '/api/state', { cookie });
    assert.strictEqual(st.status, 200);
    assert.strictEqual(st.json.isLocal, false);
    assert.strictEqual((await remote('GET', '/api/remote', { cookie })).status, 403, 'koodia ei näytetä muille laitteille');
    assert.strictEqual((await remote('PATCH', `/api/docs/${d.id}`, { cookie, body: { title: 'Puhelimelta' } })).status, 200);
    for (let i = 0; i < 10; i++) await remote('POST', '/api/login', { body: { code: 'x' } });
    assert.strictEqual((await remote('POST', '/api/login', { body: { code: cfg.code } })).status, 429, 'raaka voima estetään');
    await call('POST', '/api/remote/reset', {});
    assert.strictEqual((await remote('GET', '/api/state', { cookie })).status, 401, 'reset kirjaa laitteet ulos');
    await call('POST', '/api/remote', { enabled: true });
    await new Promise((r) => setTimeout(r, 300));
    assert.strictEqual((await call('GET', '/api/remote')).enabled, true, 'palvelin vastaa uudelleenkäynnistyksen jälkeen');
    await call('POST', '/api/remote', { enabled: false });
    await new Promise((r) => setTimeout(r, 300));
    assert.strictEqual((await call('GET', '/api/health')).ok, true);

    console.log('✅ Kaikki testit läpi');
  } catch (e) {
    console.error('❌', e);
    process.exitCode = 1;
  } finally {
    srv.kill();
    fs.rmSync(dir, { recursive: true, force: true });
  }
})();
