#!/usr/bin/env node
// Line4r – paikallinen Linear-tyylinen issue-hallinta.
// Ei ulkoisia riippuvuuksia: pelkkä Node.js (>=18).

const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const { execFile } = require('child_process');

const PORT = Number(process.env.LINE4R_PORT || 4747);
const HOST_OVERRIDE = process.env.LINE4R_HOST || null;
const PUBLIC_DIR = path.join(__dirname, 'public');

function defaultDataDir() {
  if (process.env.LINE4R_DATA_DIR) return process.env.LINE4R_DATA_DIR;
  if (process.platform === 'darwin') {
    return path.join(os.homedir(), 'Library', 'Application Support', 'Line4r');
  }
  return path.join(os.homedir(), '.line4r');
}

const DATA_DIR = defaultDataDir();
const DATA_FILE = path.join(DATA_DIR, 'data.json');
const BACKUP_DIR = path.join(DATA_DIR, 'backups');
const CONFIG_FILE = path.join(DATA_DIR, 'config.json');

const STATUSES = ['backlog', 'todo', 'in_progress', 'in_review', 'done', 'canceled'];
const PROJECT_STATUSES = ['planned', 'active', 'paused', 'completed'];

const now = () => new Date().toISOString();
const uid = () => crypto.randomBytes(8).toString('hex');

// ---------------------------------------------------------------- data

function seed() {
  const t = now();
  const projects = [
    { key: 'IHM', name: 'Ihmi', icon: '🧠', color: '#8b5cf6' },
    { key: 'ARK', name: 'Arkimatka', icon: '🧭', color: '#10b981' },
    { key: 'SISU', name: 'Sisu the Hedgehog', icon: '🦔', color: '#f59e0b' },
    { key: 'YT', name: 'YouTube', icon: '▶️', color: '#ef4444' },
  ].map((p, i) => ({
    id: uid(), ...p, description: '', status: 'active', order: i,
    issueCounter: 0, targetDate: null, createdAt: t, updatedAt: t,
  }));
  const labels = [
    ['Bugi', '#ef4444'], ['Ominaisuus', '#8b5cf6'], ['Idea', '#f59e0b'],
    ['Sisältö', '#3b82f6'], ['Design', '#ec4899'], ['Markkinointi', '#10b981'],
  ].map(([name, color]) => ({ id: uid(), name, color }));

  const data = {
    version: 1, projects, labels, issues: [], comments: [], activity: [], docs: [],
  };
  const welcome = createIssue(data, {
    projectId: projects[0].id,
    title: 'Tervetuloa Line4riin 👋',
    status: 'todo',
    priority: 3,
    labelIds: [labels[2].id],
    description: [
      '## Pikanäppäimet',
      '',
      '- `C` – uusi issue',
      '- `⌘K` – komentopaletti (haku ja toiminnot)',
      '- `/` – suodata näkymää',
      '- `J` / `K` – liiku listassa, `Enter` avaa',
      '- `V` – vaihda lista ↔ taulu',
      '- `S` / `P` / `L` – vaihda avoimen issuen tila / prioriteetti / tunnisteet',
      '- `Esc` – sulje',
      '',
      '## Vinkit',
      '',
      '- [x] Projektit löytyvät sivupalkista',
      '- [ ] Raahaa kortteja taulunäkymässä tilasta toiseen',
      '- [ ] Kirjoita projektin muistiinpanot **Dokumentit**-välilehdelle',
      '- [ ] Varmuuskopio: Asetukset → Vie JSON',
    ].join('\n'),
  });
  void welcome;
  return data;
}

let db;

function load() {
  fs.mkdirSync(BACKUP_DIR, { recursive: true });
  if (fs.existsSync(DATA_FILE)) {
    db = JSON.parse(fs.readFileSync(DATA_FILE, 'utf8'));
    for (const k of ['projects', 'labels', 'issues', 'comments', 'activity', 'docs']) {
      if (!Array.isArray(db[k])) db[k] = [];
    }
  } else {
    db = seed();
    save();
  }
  dailyBackup();
}

let saveTimer = null;
function save() {
  const tmp = DATA_FILE + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(db, null, 2));
  fs.renameSync(tmp, DATA_FILE);
}
function scheduleSave() {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(save, 150);
}
function flush() {
  if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; save(); }
}

function dailyBackup() {
  try {
    const day = now().slice(0, 10);
    const target = path.join(BACKUP_DIR, `data-${day}.json`);
    if (!fs.existsSync(target) && fs.existsSync(DATA_FILE)) fs.copyFileSync(DATA_FILE, target);
    const files = fs.readdirSync(BACKUP_DIR).filter((f) => f.startsWith('data-')).sort();
    while (files.length > 30) fs.unlinkSync(path.join(BACKUP_DIR, files.shift()));
  } catch (e) {
    console.error('Varmuuskopio epäonnistui:', e.message);
  }
}
setInterval(dailyBackup, 60 * 60 * 1000).unref();

// ---------------------------------------------------------------- domain

class HttpError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

const find = (coll, id) => {
  const item = db[coll].find((x) => x.id === id);
  if (!item) throw new HttpError(404, 'Ei löytynyt');
  return item;
};

function logActivity(issueId, text) {
  db.activity.push({ id: uid(), issueId, text, createdAt: now() });
}

function createIssue(data, input) {
  const project = data.projects.find((p) => p.id === input.projectId);
  if (!project) throw new HttpError(400, 'Projekti puuttuu');
  const title = String(input.title || '').trim();
  if (!title) throw new HttpError(400, 'Otsikko puuttuu');
  project.issueCounter = (project.issueCounter || 0) + 1;
  const status = STATUSES.includes(input.status) ? input.status : 'backlog';
  const t = now();
  const sameStatus = data.issues.filter((i) => i.status === status);
  const issue = {
    id: uid(),
    projectId: project.id,
    number: project.issueCounter,
    title,
    description: String(input.description || ''),
    status,
    priority: clampPriority(input.priority),
    labelIds: Array.isArray(input.labelIds) ? input.labelIds : [],
    dueDate: input.dueDate || null,
    estimate: input.estimate ?? null,
    parentId: input.parentId || null,
    order: sameStatus.length ? Math.min(...sameStatus.map((i) => i.order || 0)) - 1 : 0,
    createdAt: t,
    updatedAt: t,
    completedAt: status === 'done' ? t : null,
  };
  data.issues.push(issue);
  data.activity.push({ id: uid(), issueId: issue.id, text: 'loi issuen', createdAt: t });
  return issue;
}

function clampPriority(p) {
  const n = Number(p);
  return Number.isInteger(n) && n >= 0 && n <= 4 ? n : 0;
}

const STATUS_NAMES = {
  backlog: 'Backlog', todo: 'Tehtävä', in_progress: 'Työn alla',
  in_review: 'Tarkistuksessa', done: 'Valmis', canceled: 'Peruttu',
};
const PRIORITY_NAMES = ['Ei prioriteettia', 'Kiireellinen', 'Korkea', 'Keskitaso', 'Matala'];

function updateIssue(issue, patch) {
  const t = now();
  if ('title' in patch) {
    const title = String(patch.title).trim();
    if (title && title !== issue.title) issue.title = title;
  }
  if ('description' in patch) issue.description = String(patch.description);
  if ('status' in patch && STATUSES.includes(patch.status) && patch.status !== issue.status) {
    logActivity(issue.id, `muutti tilan: ${STATUS_NAMES[issue.status]} → ${STATUS_NAMES[patch.status]}`);
    issue.status = patch.status;
    issue.completedAt = patch.status === 'done' ? t : null;
  }
  if ('priority' in patch) {
    const p = clampPriority(patch.priority);
    if (p !== issue.priority) {
      logActivity(issue.id, `muutti prioriteetin: ${PRIORITY_NAMES[p]}`);
      issue.priority = p;
    }
  }
  if ('projectId' in patch && patch.projectId !== issue.projectId) {
    const project = find('projects', patch.projectId);
    project.issueCounter = (project.issueCounter || 0) + 1;
    issue.projectId = project.id;
    issue.number = project.issueCounter;
    logActivity(issue.id, `siirsi projektiin ${project.name}`);
  }
  if ('labelIds' in patch && Array.isArray(patch.labelIds)) issue.labelIds = patch.labelIds;
  if ('dueDate' in patch) issue.dueDate = patch.dueDate || null;
  if ('estimate' in patch) issue.estimate = patch.estimate === '' ? null : patch.estimate ?? null;
  if ('parentId' in patch) {
    if (patch.parentId === issue.id) throw new HttpError(400, 'Issue ei voi olla oma alaissuensa');
    issue.parentId = patch.parentId || null;
  }
  if ('order' in patch && Number.isFinite(Number(patch.order))) issue.order = Number(patch.order);
  issue.updatedAt = t;
  return issue;
}

function deleteIssue(id) {
  const ids = new Set([id]);
  // poista myös alaissuet rekursiivisesti
  let grew = true;
  while (grew) {
    grew = false;
    for (const i of db.issues) {
      if (i.parentId && ids.has(i.parentId) && !ids.has(i.id)) { ids.add(i.id); grew = true; }
    }
  }
  db.issues = db.issues.filter((i) => !ids.has(i.id));
  db.comments = db.comments.filter((c) => !ids.has(c.issueId));
  db.activity = db.activity.filter((a) => !ids.has(a.issueId));
}

function sanitizeKey(key) {
  return String(key || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6);
}

// ---------------------------------------------------------------- etäkäyttö (puhelin yms.)

const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // ei sekoittuvia merkkejä (0/O, 1/I)
function newCode() {
  const bytes = crypto.randomBytes(10);
  const chars = [...bytes].map((b) => CODE_ALPHABET[b % CODE_ALPHABET.length]).join('');
  return chars.slice(0, 5) + '-' + chars.slice(5);
}
const normCode = (c) => String(c || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');

let config;
function loadConfig() {
  try { config = JSON.parse(fs.readFileSync(CONFIG_FILE, 'utf8')); } catch { config = {}; }
  if (typeof config.remote !== 'boolean') config.remote = false;
  if (!config.code) config.code = newCode();
  if (!Array.isArray(config.sessions)) config.sessions = [];
  saveConfig();
}
function saveConfig() {
  fs.mkdirSync(DATA_DIR, { recursive: true });
  fs.writeFileSync(CONFIG_FILE, JSON.stringify(config, null, 2), { mode: 0o600 });
}
const listenHost = () => HOST_OVERRIDE || (config.remote ? '0.0.0.0' : '127.0.0.1');

const LOOPBACK = new Set(['127.0.0.1', '::1', '::ffff:127.0.0.1']);
function isLocalRequest(req) {
  const host = (req.headers.host || '').replace(/:\d+$/, '').replace(/^\[|\]$/g, '');
  return LOOPBACK.has(req.socket.remoteAddress) && ['localhost', '127.0.0.1', '::1'].includes(host);
}
function parseCookies(req) {
  return Object.fromEntries(String(req.headers.cookie || '').split(';').map((c) => c.trim().split('=')).filter((x) => x[0]).map(([k, ...v]) => [k, decodeURIComponent(v.join('='))]));
}
function hasSession(req) {
  const t = parseCookies(req).line4r_session;
  return !!t && config.sessions.some((s) => s.hash === sha(t));
}

// Kirjautumisyritysten rajoitus (raa'an voiman esto)
const attempts = new Map();
function tooManyAttempts(ip) {
  const nowMs = Date.now();
  const list = (attempts.get(ip) || []).filter((t) => nowMs - t < 15 * 60 * 1000);
  attempts.set(ip, list);
  return list.length >= 10;
}

function addressInfo() {
  const urls = [];
  for (const [name, addrs] of Object.entries(os.networkInterfaces())) {
    for (const a of addrs || []) {
      if (a.family !== 'IPv4' || a.internal) continue;
      const [x, y] = a.address.split('.').map(Number);
      const tailscale = x === 100 && y >= 64 && y <= 127;
      urls.push({ url: `http://${a.address}:${PORT}`, label: tailscale ? 'Tailscale' : `Lähiverkko (${name})` });
    }
  }
  return urls;
}
function run(cmd, args) {
  return new Promise((resolve) => execFile(cmd, args, { timeout: 1500 }, (err, out) => resolve(err ? '' : String(out).trim())));
}
async function namedUrls() {
  const out = [];
  if (process.platform === 'darwin') {
    const local = await run('scutil', ['--get', 'LocalHostName']);
    if (local) out.push({ url: `http://${local}.local:${PORT}`, label: 'Lähiverkko (Bonjour)' });
    for (const bin of ['/Applications/Tailscale.app/Contents/MacOS/Tailscale', 'tailscale']) {
      const json = await run(bin, ['status', '--json']);
      if (!json) continue;
      try {
        const dns = JSON.parse(json).Self?.DNSName?.replace(/\.$/, '');
        if (dns) out.push({ url: `http://${dns}:${PORT}`, label: 'Tailscale (MagicDNS)' });
      } catch {}
      break;
    }
  }
  return out;
}

// ---------------------------------------------------------------- http

async function readBody(req) {
  const chunks = [];
  let size = 0;
  for await (const c of req) {
    size += c.length;
    if (size > 20 * 1024 * 1024) throw new HttpError(413, 'Liian suuri pyyntö');
    chunks.push(c);
  }
  if (!chunks.length) return {};
  try { return JSON.parse(Buffer.concat(chunks).toString('utf8')); } catch {
    throw new HttpError(400, 'Virheellinen JSON');
  }
}

function send(res, status, body) {
  const json = JSON.stringify(body);
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(json);
}

const routes = [];
const route = (method, pattern, handler, opts = {}) => {
  const keys = [];
  const re = new RegExp('^' + pattern.replace(/:(\w+)/g, (_, k) => { keys.push(k); return '([^/]+)'; }) + '$');
  routes.push({ method, re, keys, handler, ...opts });
};

route('GET', '/api/health', () => ({ ok: true, app: 'line4r' }), { public: true });
route('GET', '/api/state', (_, __, req) => ({ ...db, dataFile: DATA_FILE, isLocal: isLocalRequest(req) }));

// projektit
route('POST', '/api/projects', (_, b) => {
  const name = String(b.name || '').trim();
  if (!name) throw new HttpError(400, 'Nimi puuttuu');
  let key = sanitizeKey(b.key) || sanitizeKey(name.replace(/\s+/g, '')).slice(0, 3) || 'PRJ';
  if (db.projects.some((p) => p.key === key)) throw new HttpError(400, `Tunnus ${key} on jo käytössä`);
  const t = now();
  const project = {
    id: uid(), key, name, icon: b.icon || '📁', color: b.color || '#6366f1',
    description: String(b.description || ''), status: PROJECT_STATUSES.includes(b.status) ? b.status : 'active',
    order: db.projects.length, issueCounter: 0, targetDate: b.targetDate || null, createdAt: t, updatedAt: t,
  };
  db.projects.push(project);
  return project;
});
route('PATCH', '/api/projects/:id', (p, b) => {
  const project = find('projects', p.id);
  for (const k of ['name', 'icon', 'color', 'description', 'targetDate', 'order']) if (k in b) project[k] = b[k];
  if ('status' in b && PROJECT_STATUSES.includes(b.status)) project.status = b.status;
  if ('key' in b) {
    const key = sanitizeKey(b.key);
    if (!key) throw new HttpError(400, 'Tunnus puuttuu');
    if (db.projects.some((x) => x.key === key && x.id !== project.id)) throw new HttpError(400, `Tunnus ${key} on jo käytössä`);
    project.key = key;
  }
  project.updatedAt = now();
  return project;
});
route('DELETE', '/api/projects/:id', (p) => {
  find('projects', p.id);
  for (const i of db.issues.filter((x) => x.projectId === p.id)) deleteIssue(i.id);
  db.docs = db.docs.filter((d) => d.projectId !== p.id);
  db.projects = db.projects.filter((x) => x.id !== p.id);
  return { ok: true };
});

// issuet
route('POST', '/api/issues', (_, b) => createIssue(db, b));
route('PATCH', '/api/issues/:id', (p, b) => updateIssue(find('issues', p.id), b));
route('DELETE', '/api/issues/:id', (p) => { find('issues', p.id); deleteIssue(p.id); return { ok: true }; });

// kommentit
route('POST', '/api/issues/:id/comments', (p, b) => {
  const issue = find('issues', p.id);
  const body = String(b.body || '').trim();
  if (!body) throw new HttpError(400, 'Kommentti on tyhjä');
  const c = { id: uid(), issueId: issue.id, body, createdAt: now() };
  db.comments.push(c);
  issue.updatedAt = c.createdAt;
  return c;
});
route('DELETE', '/api/comments/:id', (p) => {
  find('comments', p.id);
  db.comments = db.comments.filter((c) => c.id !== p.id);
  return { ok: true };
});

// tunnisteet
route('POST', '/api/labels', (_, b) => {
  const name = String(b.name || '').trim();
  if (!name) throw new HttpError(400, 'Nimi puuttuu');
  const label = { id: uid(), name, color: b.color || '#6b7280' };
  db.labels.push(label);
  return label;
});
route('PATCH', '/api/labels/:id', (p, b) => {
  const l = find('labels', p.id);
  if (b.name) l.name = String(b.name).trim();
  if (b.color) l.color = b.color;
  return l;
});
route('DELETE', '/api/labels/:id', (p) => {
  find('labels', p.id);
  db.labels = db.labels.filter((l) => l.id !== p.id);
  for (const i of db.issues) i.labelIds = i.labelIds.filter((x) => x !== p.id);
  return { ok: true };
});

// dokumentit
route('POST', '/api/docs', (_, b) => {
  find('projects', b.projectId);
  const t = now();
  const doc = { id: uid(), projectId: b.projectId, title: String(b.title ?? ''), body: String(b.body || ''), createdAt: t, updatedAt: t };
  db.docs.push(doc);
  return doc;
});
route('PATCH', '/api/docs/:id', (p, b) => {
  const d = find('docs', p.id);
  if ('title' in b) d.title = String(b.title);
  if ('body' in b) d.body = String(b.body);
  d.updatedAt = now();
  return d;
});
route('DELETE', '/api/docs/:id', (p) => {
  find('docs', p.id);
  db.docs = db.docs.filter((d) => d.id !== p.id);
  return { ok: true };
});

// kirjautuminen ja etäkäyttö
route('POST', '/api/login', (_, b, req, res) => {
  const ip = req.socket.remoteAddress;
  if (tooManyAttempts(ip)) throw new HttpError(429, 'Liian monta yritystä. Odota 15 minuuttia.');
  if (normCode(b.code) !== normCode(config.code)) {
    attempts.get(ip).push(Date.now());
    throw new HttpError(401, 'Väärä koodi');
  }
  const token = crypto.randomBytes(32).toString('hex');
  config.sessions.push({ hash: sha(token), createdAt: now(), agent: String(req.headers['user-agent'] || '').slice(0, 160) });
  saveConfig();
  res.setHeader('Set-Cookie', `line4r_session=${token}; HttpOnly; SameSite=Lax; Path=/; Max-Age=${60 * 60 * 24 * 400}`);
  return { ok: true };
}, { public: true });
route('GET', '/api/remote', async () => ({
  enabled: config.remote,
  forced: !!HOST_OVERRIDE,
  code: config.code,
  devices: config.sessions.length,
  urls: config.remote || HOST_OVERRIDE ? [...(await namedUrls()), ...addressInfo()] : [],
}), { localOnly: true });
route('POST', '/api/remote', (_, b, req, res) => {
  const enabled = !!b.enabled;
  if (enabled !== config.remote) {
    config.remote = enabled;
    saveConfig();
    res.on('finish', () => relisten());
  }
  return { ok: true, enabled };
}, { localOnly: true });
route('POST', '/api/remote/reset', () => {
  config.code = newCode();
  config.sessions = [];
  saveConfig();
  return { ok: true, code: config.code };
}, { localOnly: true });

// tuonti / vienti
route('GET', '/api/export', () => db);
route('POST', '/api/import', (_, b) => {
  if (!b || !Array.isArray(b.projects) || !Array.isArray(b.issues)) throw new HttpError(400, 'Tiedosto ei ole Line4r-vienti');
  flush();
  fs.copyFileSync(DATA_FILE, path.join(BACKUP_DIR, `before-import-${Date.now()}.json`));
  db = { version: 1, labels: [], comments: [], activity: [], docs: [], ...b };
  return { ok: true };
});

const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.json': 'application/json', '.svg': 'image/svg+xml', '.png': 'image/png', '.webmanifest': 'application/manifest+json',
  '.ico': 'image/x-icon',
};

function serveStatic(req, res) {
  let rel = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (rel === '/') rel = '/index.html';
  const file = path.normalize(path.join(PUBLIC_DIR, rel));
  if (!file.startsWith(PUBLIC_DIR)) { res.writeHead(403); return res.end(); }
  fs.readFile(file, (err, buf) => {
    if (err) {
      // SPA-fallback
      return fs.readFile(path.join(PUBLIC_DIR, 'index.html'), (e2, html) => {
        if (e2) { res.writeHead(404); return res.end('Not found'); }
        res.writeHead(200, { 'Content-Type': MIME['.html'] });
        res.end(html);
      });
    }
    res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
    res.end(buf);
  });
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  if (!url.pathname.startsWith('/api/')) return serveStatic(req, res);

  // Pääsy: Macilta itseltään (loopback + localhost-host) aina; muualta vain kirjautuneena.
  // Host-tarkistus estää DNS rebinding -hyökkäykset, JSON-vaatimus CSRF:n.
  const local = isLocalRequest(req);
  if (req.method !== 'GET' && !String(req.headers['content-type'] || '').startsWith('application/json')) {
    return send(res, 415, { error: 'Content-Type: application/json vaaditaan' });
  }

  for (const r of routes) {
    if (r.method !== req.method) continue;
    const m = url.pathname.match(r.re);
    if (!m) continue;
    if (r.localOnly && !local) return send(res, 403, { error: 'Sallittu vain Macilla' });
    if (!local && !r.public && !hasSession(req)) return send(res, 401, { error: 'Kirjautuminen vaaditaan', login: true });
    const params = Object.fromEntries(r.keys.map((k, i) => [k, decodeURIComponent(m[i + 1])]));
    try {
      const body = req.method === 'GET' ? {} : await readBody(req);
      const result = await r.handler(params, body, req, res);
      if (req.method !== 'GET' && !r.public && !r.localOnly) scheduleSave();
      return send(res, 200, result);
    } catch (e) {
      if (!(e instanceof HttpError)) console.error(e);
      return send(res, e.status || 500, { error: e.message });
    }
  }
  send(res, 404, { error: 'Tuntematon reitti' });
});

function listen() {
  const host = listenHost();
  server.listen(PORT, host, () => {
    console.log(`Line4r käynnissä: http://localhost:${PORT}` + (host === '127.0.0.1' ? ' (vain tämä kone)' : ` (myös muut laitteet, ${host})`));
  });
}
function relisten() {
  server.close(() => listen());
  server.closeAllConnections();
}

load();
loadConfig();
console.log(`Data: ${DATA_FILE}`);
listen();

for (const sig of ['SIGINT', 'SIGTERM']) {
  process.on(sig, () => { flush(); process.exit(0); });
}
process.on('exit', flush);
