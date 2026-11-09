/* Line4r – käyttöliittymä (vanilla JS, ei build-vaihetta) */
'use strict';

// ============================================================ vakiot
const STATUSES = [
  { id: 'backlog', name: 'Backlog' },
  { id: 'todo', name: 'Tehtävä' },
  { id: 'in_progress', name: 'Työn alla' },
  { id: 'in_review', name: 'Tarkistuksessa' },
  { id: 'done', name: 'Valmis' },
  { id: 'canceled', name: 'Peruttu' },
];
const LIST_ORDER = ['in_progress', 'in_review', 'todo', 'backlog', 'done', 'canceled'];
const PRIORITIES = [
  { id: 0, name: 'Ei prioriteettia' },
  { id: 1, name: 'Kiireellinen' },
  { id: 2, name: 'Korkea' },
  { id: 3, name: 'Keskitaso' },
  { id: 4, name: 'Matala' },
];
const PRIORITY_SORT = [5, 1, 2, 3, 4]; // "ei prioriteettia" viimeiseksi
const PROJECT_STATUSES = [
  { id: 'planned', name: 'Suunnitteilla' },
  { id: 'active', name: 'Aktiivinen' },
  { id: 'paused', name: 'Tauolla' },
  { id: 'completed', name: 'Valmis' },
];
const COLORS = ['#5e6ad2', '#8b5cf6', '#ec4899', '#ef4444', '#f97316', '#f59e0b', '#eab308', '#10b981', '#14b8a6', '#06b6d4', '#3b82f6', '#6b7280'];
const SORTS = [
  { id: 'manual', name: 'Manuaalinen' },
  { id: 'priority', name: 'Prioriteetti' },
  { id: 'updated', name: 'Päivitetty' },
  { id: 'created', name: 'Luotu' },
  { id: 'due', name: 'Eräpäivä' },
];

// ============================================================ tila
const S = {
  db: { projects: [], issues: [], labels: [], comments: [], activity: [], docs: [] },
  route: { name: 'all' },
  selectedId: null,
  focusId: null,
  visible: [],
  filter: { q: '', priority: null, labelId: null, projectId: null },
  collapsed: new Set(['canceled']),
  editingDesc: false,
};

const store = {
  get(k, d) { try { const v = localStorage.getItem('line4r.' + k); return v == null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem('line4r.' + k, JSON.stringify(v)); } catch {} },
};
S.collapsed = new Set(store.get('collapsed', ['canceled']));

// ============================================================ apu
const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
const esc = (s) => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');
const byId = (coll, id) => S.db[coll].find((x) => x.id === id);
const project = (id) => byId('projects', id);
const issueKey = (i) => `${project(i.projectId)?.key || '?'}-${i.number}`;
const statusName = (id) => STATUSES.find((s) => s.id === id)?.name || id;
const isMac = /Mac|iPhone|iPad/.test(navigator.platform);
const MOD = isMac ? '⌘' : 'Ctrl';

function relTime(iso) {
  const d = (Date.now() - new Date(iso).getTime()) / 1000;
  if (d < 60) return 'juuri nyt';
  if (d < 3600) return `${Math.floor(d / 60)} min sitten`;
  if (d < 86400) return `${Math.floor(d / 3600)} h sitten`;
  if (d < 86400 * 7) return `${Math.floor(d / 86400)} pv sitten`;
  return fmtDate(iso);
}
function fmtDate(iso) {
  const d = new Date(iso);
  const sameYear = d.getFullYear() === new Date().getFullYear();
  return d.toLocaleDateString('fi-FI', { day: 'numeric', month: 'short', ...(sameYear ? {} : { year: 'numeric' }) });
}
function dueInfo(due, status) {
  if (!due) return null;
  const today = new Date(); today.setHours(0, 0, 0, 0);
  const d = new Date(due + 'T00:00:00');
  const diff = Math.round((d - today) / 86400000);
  const open = !['done', 'canceled'].includes(status);
  let cls = '';
  if (open && diff < 0) cls = 'overdue';
  else if (open && diff <= 2) cls = 'soon';
  const label = diff === 0 ? 'Tänään' : diff === 1 ? 'Huomenna' : diff === -1 ? 'Eilen' : fmtDate(due);
  return { cls, label };
}
function debounce(fn, ms) {
  let t;
  const f = (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); };
  f.flush = (...a) => { clearTimeout(t); fn(...a); };
  return f;
}
function autosize(el) { el.style.height = 'auto'; el.style.height = el.scrollHeight + 'px'; }

// ============================================================ ikonit
const ICON = {
  status(id, size = 14) {
    const c = `var(--st-${id})`;
    const s = size, r = 6, cx = 7, cy = 7;
    const wrap = (inner) => `<svg width="${s}" height="${s}" viewBox="0 0 14 14" class="st-icon" aria-label="${esc(statusName(id))}">${inner}</svg>`;
    switch (id) {
      case 'backlog': return wrap(`<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${c}" stroke-width="1.6" stroke-dasharray="2.2 1.9"/>`);
      case 'todo': return wrap(`<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${c}" stroke-width="1.6"/>`);
      case 'in_progress': return wrap(`<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${c}" stroke-width="1.6"/><path d="M7 3.2 A3.8 3.8 0 0 1 7 10.8 Z" fill="${c}"/>`);
      case 'in_review': return wrap(`<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${c}" stroke-width="1.6"/><path d="M7 3.2 A3.8 3.8 0 1 1 3.2 7 L7 7 Z" fill="${c}"/>`);
      case 'done': return wrap(`<circle cx="${cx}" cy="${cy}" r="6.8" fill="${c}"/><path d="M4.3 7.2 6.2 9 9.8 5.2" fill="none" stroke="var(--bg)" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>`);
      case 'canceled': return wrap(`<circle cx="${cx}" cy="${cy}" r="6.8" fill="${c}"/><path d="M4.9 4.9 9.1 9.1M9.1 4.9 4.9 9.1" stroke="var(--bg)" stroke-width="1.6" stroke-linecap="round"/>`);
    }
    return '';
  },
  priority(p, size = 14) {
    const w = (inner) => `<svg width="${size}" height="${size}" viewBox="0 0 16 16" aria-label="${esc(PRIORITIES[p]?.name)}">${inner}</svg>`;
    if (p === 1) return w(`<rect x="1" y="1" width="14" height="14" rx="3.5" fill="#f2994a"/><path d="M8 4v5" stroke="#fff" stroke-width="2" stroke-linecap="round"/><circle cx="8" cy="11.8" r="1.1" fill="#fff"/>`);
    if (p === 0) return w(`<g fill="var(--muted)"><rect x="1.5" y="7.25" width="3" height="1.5" rx=".6"/><rect x="6.5" y="7.25" width="3" height="1.5" rx=".6"/><rect x="11.5" y="7.25" width="3" height="1.5" rx=".6"/></g>`);
    const on = { 2: 3, 3: 2, 4: 1 }[p];
    const bar = (i, h) => `<rect x="${1.5 + i * 5}" y="${14 - h}" width="3" height="${h}" rx="1" fill="${i < on ? 'var(--text-2)' : 'var(--border-strong)'}"/>`;
    return w(bar(0, 6) + bar(1, 9) + bar(2, 12));
  },
  svg: (d, size = 16, extra = '') => `<svg width="${size}" height="${size}" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" ${extra}>${d}</svg>`,
};
const I = {
  plus: ICON.svg('<path d="M8 3v10M3 8h10"/>', 14),
  search: ICON.svg('<circle cx="7" cy="7" r="4.5"/><path d="m10.5 10.5 3 3"/>', 14),
  list: ICON.svg('<path d="M3 4h10M3 8h10M3 12h10"/>', 14),
  board: ICON.svg('<rect x="2" y="2.5" width="3.5" height="11" rx="1"/><rect x="6.25" y="2.5" width="3.5" height="7" rx="1"/><rect x="10.5" y="2.5" width="3.5" height="9" rx="1"/>', 14),
  inbox: ICON.svg('<path d="M2.5 9.5 4 3.5h8l1.5 6v3h-11z"/><path d="M2.5 9.5h3l1 1.5h3l1-1.5h3"/>', 15),
  layers: ICON.svg('<path d="m8 2 6 3-6 3-6-3z"/><path d="m2 8 6 3 6-3"/><path d="m2 11 6 3 6-3"/>', 15),
  target: ICON.svg('<circle cx="8" cy="8" r="5.5"/><circle cx="8" cy="8" r="2.5"/>', 15),
  box: ICON.svg('<path d="M2.5 5 8 2l5.5 3v6L8 14l-5.5-3z"/><path d="M2.5 5 8 8l5.5-3M8 8v6"/>', 15),
  close: ICON.svg('<path d="m4 4 8 8M12 4l-8 8"/>', 14),
  trash: ICON.svg('<path d="M3 4.5h10M6.5 4.5V3h3v1.5M4.5 4.5l.6 8.5h5.8l.6-8.5"/>', 14),
  gear: ICON.svg('<path d="M2.5 4.5h7M12.5 4.5h1M2.5 11.5h1M6.5 11.5h7"/><circle cx="11" cy="4.5" r="1.5"/><circle cx="5" cy="11.5" r="1.5"/>', 15),
  moon: ICON.svg('<path d="M13 9.5A5.5 5.5 0 0 1 6.5 3a5.5 5.5 0 1 0 6.5 6.5z"/>', 15),
  sun: ICON.svg('<circle cx="8" cy="8" r="3"/><path d="M8 1.5v1.5M8 13v1.5M1.5 8H3M13 8h1.5M3.4 3.4l1 1M11.6 11.6l1 1M3.4 12.6l1-1M11.6 4.4l1-1"/>', 15),
  caret: ICON.svg('<path d="m4.5 6 3.5 3.5L11.5 6"/>', 12),
  tag: ICON.svg('<path d="M2.5 2.5h5l6 6-5 5-6-6z"/><circle cx="5.3" cy="5.3" r=".9"/>', 14),
  cal: ICON.svg('<rect x="2.5" y="3.5" width="11" height="10" rx="1.5"/><path d="M2.5 6.5h11M5.5 2v3M10.5 2v3"/>', 13),
  doc: ICON.svg('<path d="M4 2h5l3 3v9H4z"/><path d="M9 2v3h3M6 8.5h4M6 11h4"/>', 15),
  sub: ICON.svg('<path d="M4 3v6.5a1.5 1.5 0 0 0 1.5 1.5H12"/><path d="m9.5 8.5 2.5 2.5-2.5 2.5"/>', 12),
  edit: ICON.svg('<path d="M10.5 2.5 13.5 5.5 6 13H3v-3z"/>', 14),
  link: ICON.svg('<path d="M7 9a3 3 0 0 0 4.2 0l2-2a3 3 0 0 0-4.2-4.2l-.7.7M9 7a3 3 0 0 0-4.2 0l-2 2A3 3 0 0 0 7 13.2l.7-.7"/>', 14),
  est: ICON.svg('<path d="M8 2.5 13.5 8 8 13.5 2.5 8z"/>', 13),
  check: ICON.svg('<path d="m3.5 8.5 3 3 6-7"/>', 14),
  overview: ICON.svg('<rect x="2.5" y="2.5" width="11" height="11" rx="2"/><path d="M5.5 10.5v-2M8 10.5v-5M10.5 10.5V7.5"/>', 14),
};
const labelPill = (l) => `<span class="label-pill"><i style="background:${esc(l.color)}"></i>${esc(l.name)}</span>`;

// ============================================================ API
async function api(method, url, body) {
  const res = await fetch(url, {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const json = await res.json().catch(() => ({}));
  if (res.status === 401 && json.login) { showLogin(); throw new Error(json.error); }
  if (!res.ok) throw new Error(json.error || `Virhe ${res.status}`);
  return json;
}

// ------------------------------------------------------------ kirjautuminen (muut laitteet)
function showLogin(message) {
  if ($('#login')) return;
  document.body.insertAdjacentHTML('beforeend', `
    <div id="login" class="login">
      <form class="login-box">
        <div class="ws-logo" style="width:44px;height:44px;font-size:22px;border-radius:12px">L</div>
        <h2>Line4r</h2>
        <p class="muted">Syötä koodi, jonka näet Macilla kohdassa<br><b>Asetukset → Puhelin ja muut laitteet</b>.</p>
        <input id="login-code" class="text-input" placeholder="XXXXX-XXXXX" autocomplete="one-time-code" autocapitalize="characters" spellcheck="false">
        <div id="login-err" class="login-err">${esc(message || '')}</div>
        <button class="btn primary" style="justify-content:center;padding:9px">Kirjaudu</button>
      </form>
    </div>`);
  const input = $('#login-code');
  input.focus();
  $('#login form').addEventListener('submit', async (e) => {
    e.preventDefault();
    try {
      await login(input.value);
      location.reload();
    } catch (err) { $('#login-err').textContent = err.message; }
  });
}
async function login(code) {
  const res = await fetch('/api/login', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ code }) });
  const json = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(json.error || 'Kirjautuminen epäonnistui');
}
async function refresh() {
  S.db = await api('GET', '/api/state');
}
// Suorita muutos, lataa tila uudelleen ja piirrä.
async function mutate(method, url, body, opts = {}) {
  try {
    const result = await api(method, url, body);
    await refresh();
    render(opts);
    return result;
  } catch (e) {
    toast(e.message, { error: true });
    await refresh().catch(() => {});
    render();
    throw e;
  }
}
const patchIssue = (id, patch, opts) => mutate('PATCH', `/api/issues/${id}`, patch, opts);

function toast(msg, { error = false, action, onAction, ms = 3500 } = {}) {
  const el = document.createElement('div');
  el.className = 'toast' + (error ? ' err' : '');
  el.innerHTML = `<span>${esc(msg)}</span>${action ? `<button>${esc(action)}</button>` : ''}`;
  if (action) el.querySelector('button').onclick = () => { el.remove(); onAction(); };
  $('#toasts').appendChild(el);
  setTimeout(() => el.remove(), ms);
}

// ============================================================ reititys
function parseRoute() {
  const h = decodeURIComponent(location.hash.replace(/^#\/?/, ''));
  const parts = h.split('/').filter(Boolean);
  if (!parts.length) return { name: 'all' };
  if (['all', 'active', 'backlog', 'projects'].includes(parts[0])) return { name: parts[0] };
  if (parts[0] === 'p' && parts[1]) {
    const p = S.db.projects.find((x) => x.key === parts[1]);
    if (!p) return { name: 'all' };
    const tab = parts[2] || 'issues';
    return { name: 'project', projectId: p.id, tab, docId: parts[3] || null };
  }
  if (parts[0] === 'i' && parts[1]) {
    const [key, num] = parts[1].split('-');
    const p = S.db.projects.find((x) => x.key === key);
    const issue = p && S.db.issues.find((i) => i.projectId === p.id && i.number === Number(num));
    if (issue) {
      S.selectedId = issue.id;
      return { name: 'project', projectId: p.id, tab: 'issues' };
    }
  }
  return { name: 'all' };
}
function go(hash) {
  if (location.hash === hash) { S.route = parseRoute(); render(); } else location.hash = hash;
}
window.addEventListener('hashchange', () => {
  setDrawer(false);
  S.route = parseRoute();
  S.focusId = null;
  S.filter.projectId = null;
  render();
});
const projectHash = (p, tab) => `#/p/${p.key}${tab && tab !== 'issues' ? '/' + tab : ''}`;

// ============================================================ suodatus
function layoutKey() {
  const r = S.route;
  return r.name === 'project' ? 'layout.' + r.projectId : 'layout.' + r.name;
}
const getLayout = () => store.get(layoutKey(), 'list');
const getSort = () => store.get('sort', 'manual');

function scopeIssues() {
  const r = S.route;
  let list = S.db.issues;
  if (r.name === 'project') list = list.filter((i) => i.projectId === r.projectId);
  if (r.name === 'active') list = list.filter((i) => ['todo', 'in_progress', 'in_review'].includes(i.status));
  if (r.name === 'backlog') list = list.filter((i) => i.status === 'backlog');
  return list;
}
function filteredIssues() {
  const f = S.filter;
  const q = f.q.trim().toLowerCase();
  return scopeIssues().filter((i) => {
    if (f.priority != null && i.priority !== f.priority) return false;
    if (f.labelId && !i.labelIds.includes(f.labelId)) return false;
    if (f.projectId && i.projectId !== f.projectId) return false;
    if (q && !(i.title.toLowerCase().includes(q) || issueKey(i).toLowerCase().includes(q) || i.description.toLowerCase().includes(q))) return false;
    return true;
  });
}
function sortIssues(list) {
  const s = getSort();
  const cmp = {
    manual: (a, b) => (a.order ?? 0) - (b.order ?? 0) || b.createdAt.localeCompare(a.createdAt),
    priority: (a, b) => PRIORITY_SORT[a.priority] - PRIORITY_SORT[b.priority] || (a.order ?? 0) - (b.order ?? 0),
    updated: (a, b) => b.updatedAt.localeCompare(a.updatedAt),
    created: (a, b) => b.createdAt.localeCompare(a.createdAt),
    due: (a, b) => (a.dueDate || '9999').localeCompare(b.dueDate || '9999'),
  }[s] || ((a, b) => 0);
  return [...list].sort(cmp);
}
function groupByStatus(list, order) {
  return order.map((st) => ({ status: st, items: sortIssues(list.filter((i) => i.status === st)) }));
}

// ============================================================ render
function render(opts = {}) {
  renderSidebar();
  if (!opts.skipMain) renderMain();
  if (!opts.skipPanel) renderPanel();
}
// Mobiili: valikkonappi jokaisen näkymän yläpalkkiin
function addMenuButton() {
  const bar = $('#main .topbar');
  if (bar && !$('.menu-toggle', bar)) {
    bar.insertAdjacentHTML('afterbegin', `<button class="icon-btn menu-toggle" data-act="drawer" title="Valikko">${ICON.svg('<path d="M2.5 4h11M2.5 8h11M2.5 12h11"/>', 18)}</button>`);
  }
}
function setDrawer(open) { document.body.classList.toggle('drawer-open', open); }

function renderSidebar() {
  const r = S.route;
  const counts = (fn) => S.db.issues.filter(fn).length;
  const navItem = (hash, icon, label, active, count) =>
    `<a class="nav-item${active ? ' active' : ''}" href="${hash}">${icon}<span>${esc(label)}</span>${count != null ? `<span class="count">${count}</span>` : ''}</a>`;
  const projects = [...S.db.projects].sort((a, b) => (a.order ?? 0) - (b.order ?? 0));
  const theme = document.documentElement.dataset.theme;
  $('#sidebar').innerHTML = `
    <div class="ws-head"><div class="ws-logo">L</div><span class="grow">Line4r</span>
      <button class="icon-btn" data-act="new-issue" title="Uusi issue (C)">${ICON.svg('<path d="M10.5 2.5 13.5 5.5 6 13H3v-3z"/>', 15)}</button>
    </div>
    <button class="search-btn" data-act="palette">${I.search}<span class="grow">Hae tai komento…</span><kbd>${MOD}K</kbd></button>
    ${navItem('#/all', I.layers, 'Kaikki issuet', r.name === 'all', counts((i) => !['done', 'canceled'].includes(i.status)))}
    ${navItem('#/active', I.target, 'Aktiiviset', r.name === 'active', counts((i) => ['todo', 'in_progress', 'in_review'].includes(i.status)))}
    ${navItem('#/backlog', I.inbox, 'Backlog', r.name === 'backlog', counts((i) => i.status === 'backlog'))}
    ${navItem('#/projects', I.box, 'Projektit', r.name === 'projects')}
    <div class="nav-section"><span>Projektit</span><button class="icon-btn" data-act="new-project" title="Uusi projekti">${I.plus}</button></div>
    ${projects.map((p) => {
      const on = r.name === 'project' && r.projectId === p.id;
      const open = S.db.issues.filter((i) => i.projectId === p.id && !['done', 'canceled'].includes(i.status)).length;
      return `
        <a class="nav-item${on && r.tab === 'issues' ? ' active' : ''}" href="${projectHash(p)}" draggable="true" data-proj="${p.id}">
          <span class="emoji">${esc(p.icon)}</span><span>${esc(p.name)}</span><span class="count">${open || ''}</span>
        </a>
        ${on ? `
          <a class="nav-item sub${r.tab === 'overview' ? ' active' : ''}" href="${projectHash(p, 'overview')}">Yleiskatsaus</a>
          <a class="nav-item sub${r.tab === 'docs' ? ' active' : ''}" href="${projectHash(p, 'docs')}">Dokumentit <span class="count">${S.db.docs.filter((d) => d.projectId === p.id).length || ''}</span></a>
        ` : ''}`;
    }).join('')}
    <div class="sidebar-foot">
      <button class="icon-btn" data-act="settings" title="Asetukset">${I.gear}</button>
      <button class="icon-btn" data-act="theme" title="Vaihda teema">${theme === 'dark' ? I.sun : I.moon}</button>
    </div>`;

  // projektien järjestäminen raahaamalla
  $$('#sidebar [data-proj]').forEach((el) => {
    el.addEventListener('dragstart', (e) => { e.dataTransfer.setData('text/proj', el.dataset.proj); e.dataTransfer.effectAllowed = 'move'; });
    el.addEventListener('dragover', (e) => { if (e.dataTransfer.types.includes('text/proj')) e.preventDefault(); });
    el.addEventListener('drop', async (e) => {
      const from = e.dataTransfer.getData('text/proj');
      if (!from || from === el.dataset.proj) return;
      e.preventDefault();
      const ids = projects.map((p) => p.id).filter((id) => id !== from);
      ids.splice(ids.indexOf(el.dataset.proj), 0, from);
      for (let i = 0; i < ids.length; i++) await api('PATCH', `/api/projects/${ids[i]}`, { order: i });
      await refresh(); render();
    });
  });
}

function topbar(title, extra = '') {
  return `<div class="topbar"><h1>${title}</h1>${extra}<div class="spacer"></div>
    <button class="btn primary" data-act="new-issue">${I.plus} Uusi issue</button></div>`;
}

function renderMain() {
  const r = S.route;
  const main = $('#main');
  if (r.name === 'projects') renderProjects(main);
  else if (r.name === 'project' && r.tab === 'overview') renderOverview(main);
  else if (r.name === 'project' && r.tab === 'docs') renderDocs(main);
  else renderIssues(main);
  addMenuButton();
}

// ------------------------------------------------------------ issues-näkymä
function viewTitle() {
  const r = S.route;
  if (r.name === 'project') {
    const p = project(r.projectId);
    return `<span>${esc(p.icon)}</span>${esc(p.name)}`;
  }
  return { all: 'Kaikki issuet', active: 'Aktiiviset', backlog: 'Backlog' }[r.name] || '';
}

function renderIssues(main) {
  const layout = getLayout();
  const r = S.route;
  const f = S.filter;
  const prevQ = document.activeElement?.id === 'filter-q';
  const caret = prevQ ? document.activeElement.selectionStart : null;
  const lbl = f.labelId && byId('labels', f.labelId);
  const fp = f.projectId && project(f.projectId);
  const projTabs = r.name === 'project' ? `<div class="tabs">
      <button class="tab active">Issuet</button>
      <a class="tab" href="${projectHash(project(r.projectId), 'overview')}" style="text-decoration:none">Yleiskatsaus</a>
      <a class="tab" href="${projectHash(project(r.projectId), 'docs')}" style="text-decoration:none">Dokumentit</a></div>` : '';

  main.innerHTML = `
    ${topbar(viewTitle(), projTabs + `
      <div class="seg" style="margin-left:8px">
        <button data-layout="list" class="${layout === 'list' ? 'on' : ''}" title="Lista (V)">${I.list} Lista</button>
        <button data-layout="board" class="${layout === 'board' ? 'on' : ''}" title="Taulu (V)">${I.board} Taulu</button>
      </div>`)}
    <div class="filterbar">
      <input id="filter-q" class="filter-input" placeholder="Suodata… (/)" value="${esc(f.q)}">
      <button class="chip${f.priority != null ? ' on' : ''}" data-filter="priority">${f.priority != null ? ICON.priority(f.priority) + esc(PRIORITIES[f.priority].name) + `<span class="x">✕</span>` : 'Prioriteetti'}</button>
      <button class="chip${lbl ? ' on' : ''}" data-filter="label">${lbl ? labelPill(lbl) + `<span class="x">✕</span>` : 'Tunniste'}</button>
      ${r.name !== 'project' ? `<button class="chip${fp ? ' on' : ''}" data-filter="project">${fp ? esc(fp.icon + ' ' + fp.name) + `<span class="x">✕</span>` : 'Projekti'}</button>` : ''}
      <div style="flex:1"></div>
      <button class="chip" data-filter="sort">Järjestys: ${esc(SORTS.find((s) => s.id === getSort())?.name)}</button>
    </div>
    <div class="content" id="content"></div>`;

  const list = filteredIssues();
  const content = $('#content');
  if (!scopeIssues().length) {
    content.innerHTML = `<div class="empty"><div class="big">✨</div><div>Ei vielä issueita täällä.</div>
      <button class="btn primary" data-act="new-issue">${I.plus} Luo ensimmäinen issue</button><div class="small">tai paina <kbd>C</kbd></div></div>`;
    S.visible = [];
  } else if (layout === 'board') {
    renderBoard(content, list);
  } else {
    renderList(content, list);
  }

  const q = $('#filter-q');
  q.addEventListener('input', () => { S.filter.q = q.value; renderMainKeepFilter(); });
  q.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') { q.value = ''; S.filter.q = ''; q.blur(); renderMainKeepFilter(); }
    if (e.key === 'Enter' || e.key === 'ArrowDown') { q.blur(); if (S.visible[0]) { S.focusId = S.visible[0].id; highlightFocus(); } }
  });
  if (prevQ) { q.focus(); q.setSelectionRange(caret, caret); }
}
function renderMainKeepFilter() { renderMain(); }

function rowHtml(i, { showProject }) {
  const p = project(i.projectId);
  const labels = i.labelIds.map((id) => byId('labels', id)).filter(Boolean);
  const due = dueInfo(i.dueDate, i.status);
  const parent = i.parentId && byId('issues', i.parentId);
  const subs = S.db.issues.filter((x) => x.parentId === i.id);
  const subsDone = subs.filter((x) => x.status === 'done').length;
  return `<div class="row${S.focusId === i.id ? ' focused' : ''}${S.selectedId === i.id ? ' selected' : ''}" data-issue="${i.id}">
    <button class="hit" data-menu="priority" title="Prioriteetti">${ICON.priority(i.priority)}</button>
    <span class="key">${esc(issueKey(i))}</span>
    <button class="hit" data-menu="status" title="Tila">${ICON.status(i.status)}</button>
    <span class="title">${parent ? `<span class="parent">${esc(parent.title)} › </span>` : ''}${esc(i.title)}</span>
    <span class="meta">
      ${subs.length ? `<span class="sub-count" title="Alaissuet">${I.sub}${subsDone}/${subs.length}</span>` : ''}
      ${labels.map(labelPill).join('')}
      ${due ? `<span class="due ${due.cls}">${I.cal}${esc(due.label)}</span>` : ''}
      ${showProject ? `<span class="proj-pill">${esc(p?.icon)} ${esc(p?.name)}</span>` : ''}
      ${i.estimate != null && i.estimate !== '' ? `<span class="due" title="Arvio">${I.est}${esc(i.estimate)}</span>` : ''}
      <span class="date" title="Luotu ${esc(new Date(i.createdAt).toLocaleString('fi-FI'))}">${esc(fmtDate(i.createdAt))}</span>
    </span>
  </div>`;
}

function renderList(content, list) {
  const showProject = S.route.name !== 'project';
  const groups = groupByStatus(list, LIST_ORDER).filter((g) => g.items.length);
  S.visible = groups.filter((g) => !S.collapsed.has(g.status)).flatMap((g) => g.items);
  if (!groups.length) {
    content.innerHTML = `<div class="empty"><div class="big">🔍</div>Ei suodatusta vastaavia issueita.</div>`;
    return;
  }
  content.innerHTML = groups.map((g) => {
    const col = S.collapsed.has(g.status);
    return `<div class="group-head${col ? ' collapsed' : ''}" data-group="${g.status}">
        <span class="caret">${I.caret}</span>${ICON.status(g.status)}<span>${esc(statusName(g.status))}</span>
        <span class="count">${g.items.length}</span><span class="grow"></span>
        <button class="icon-btn" data-act="new-issue" data-status="${g.status}" title="Uusi issue tähän tilaan">${I.plus}</button>
      </div>
      ${col ? '' : g.items.map((i) => rowHtml(i, { showProject })).join('')}`;
  }).join('');
}

function renderBoard(content, list) {
  const showProject = S.route.name !== 'project';
  const cols = groupByStatus(list, STATUSES.map((s) => s.id));
  S.visible = cols.flatMap((c) => c.items);
  content.innerHTML = `<div class="board">${cols.map((c) => `
    <div class="col${c.items.length ? '' : ' empty-col'}" data-col="${c.status}">
      <div class="col-head">${ICON.status(c.status)}<span>${esc(statusName(c.status))}</span><span class="count">${c.items.length}</span>
        <span class="grow"></span><button class="icon-btn" data-act="new-issue" data-status="${c.status}" title="Uusi issue">${I.plus}</button></div>
      <div class="col-body">${c.items.map((i) => cardHtml(i, showProject)).join('')}</div>
    </div>`).join('')}</div>`;
  setupBoardDnD(content);
}

function cardHtml(i, showProject) {
  const p = project(i.projectId);
  const labels = i.labelIds.map((id) => byId('labels', id)).filter(Boolean);
  const due = dueInfo(i.dueDate, i.status);
  const subs = S.db.issues.filter((x) => x.parentId === i.id);
  return `<div class="card${S.focusId === i.id ? ' focused' : ''}" draggable="true" data-issue="${i.id}">
    <div class="top"><span>${esc(issueKey(i))}</span><span class="grow"></span>${showProject ? `<span>${esc(p?.icon)}</span>` : ''}</div>
    <div class="ttl"><button class="hit" data-menu="status" style="margin:-1px 0 0 -3px">${ICON.status(i.status)}</button><span>${esc(i.title)}</span></div>
    <div class="bottom">
      <button class="hit" data-menu="priority" style="border:1px solid var(--border-strong);padding:2px 4px">${ICON.priority(i.priority, 13)}</button>
      ${labels.map(labelPill).join('')}
      ${due ? `<span class="due ${due.cls}">${I.cal}${esc(due.label)}</span>` : ''}
      ${subs.length ? `<span class="sub-count due">${I.sub}${subs.filter((x) => x.status === 'done').length}/${subs.length}</span>` : ''}
    </div>
  </div>`;
}

function setupBoardDnD(root) {
  let dragId = null;
  const marker = document.createElement('div');
  marker.className = 'drop-marker';
  $$('.card', root).forEach((card) => {
    card.addEventListener('dragstart', (e) => {
      dragId = card.dataset.issue;
      e.dataTransfer.setData('text/issue', dragId);
      e.dataTransfer.effectAllowed = 'move';
      requestAnimationFrame(() => card.classList.add('dragging'));
    });
    card.addEventListener('dragend', () => { card.classList.remove('dragging'); marker.remove(); $$('.col', root).forEach((c) => c.classList.remove('drag-over')); });
  });
  const afterEl = (body, y) => {
    const cards = $$('.card:not(.dragging)', body);
    return cards.find((c) => { const b = c.getBoundingClientRect(); return y < b.top + b.height / 2; }) || null;
  };
  $$('.col', root).forEach((col) => {
    const body = $('.col-body', col);
    col.addEventListener('dragover', (e) => {
      if (!dragId) return;
      e.preventDefault();
      $$('.col', root).forEach((c) => c.classList.toggle('drag-over', c === col));
      const after = afterEl(body, e.clientY);
      if (after) body.insertBefore(marker, after); else body.appendChild(marker);
    });
    col.addEventListener('drop', async (e) => {
      if (!dragId) return;
      e.preventDefault();
      const after = afterEl(body, e.clientY);
      marker.remove();
      const status = col.dataset.col;
      const siblings = $$('.card:not(.dragging)', body).map((c) => byId('issues', c.dataset.issue));
      const idx = after ? siblings.findIndex((s) => s.id === after.dataset.issue) : siblings.length;
      const prev = siblings[idx - 1], next = siblings[idx];
      let order;
      if (prev && next) order = ((prev.order ?? 0) + (next.order ?? 0)) / 2;
      else if (prev) order = (prev.order ?? 0) + 1;
      else if (next) order = (next.order ?? 0) - 1;
      else order = 0;
      const id = dragId; dragId = null;
      if (getSort() !== 'manual') store.set('sort', 'manual');
      await patchIssue(id, { status, order });
    });
  });
}

function highlightFocus() {
  $$('#content [data-issue]').forEach((el) => el.classList.toggle('focused', el.dataset.issue === S.focusId));
  const el = $(`#content [data-issue="${S.focusId}"]`);
  el?.scrollIntoView({ block: 'nearest' });
}

// ------------------------------------------------------------ projektit
function projectStats(pid) {
  const issues = S.db.issues.filter((i) => i.projectId === pid);
  const by = Object.fromEntries(STATUSES.map((s) => [s.id, issues.filter((i) => i.status === s.id).length]));
  const total = issues.length - by.canceled;
  const pct = total ? Math.round((by.done / total) * 100) : 0;
  return { issues, by, total, pct };
}
function progressBar(st) {
  if (!st.total) return `<div class="progress"></div>`;
  const seg = (id) => st.by[id] ? `<div style="width:${(st.by[id] / st.total) * 100}%;background:var(--st-${id})"></div>` : '';
  return `<div class="progress">${seg('done')}${seg('in_review')}${seg('in_progress')}</div>`;
}

function renderProjects(main) {
  const projects = [...S.db.projects].sort((a, b) => (a.order ?? 0) - (b.order ?? 0));
  main.innerHTML = `
    <div class="topbar"><h1>Projektit</h1><div class="spacer"></div>
      <button class="btn" data-act="new-project">${I.plus} Uusi projekti</button>
      <button class="btn primary" data-act="new-issue">${I.plus} Uusi issue</button></div>
    <div class="content"><div class="projects-grid">
      ${projects.map((p) => {
        const st = projectStats(p.id);
        return `<div class="pcard" data-goto="${esc(projectHash(p))}">
          <div class="ph"><div class="picon" style="background:${esc(p.color)}22">${esc(p.icon)}</div>
            <div><div class="pname">${esc(p.name)}</div><div class="pkey">${esc(p.key)}</div></div>
            <span class="status-badge">${esc(PROJECT_STATUSES.find((s) => s.id === p.status)?.name || '')}</span></div>
          <div class="pdesc">${esc(p.description || 'Ei kuvausta')}</div>
          ${progressBar(st)}
          <div class="pstats">
            <span>${st.pct}% valmis</span>
            <span>${ICON.status('in_progress', 12)} ${st.by.in_progress + st.by.in_review}</span>
            <span>${ICON.status('todo', 12)} ${st.by.todo}</span>
            <span>${ICON.status('backlog', 12)} ${st.by.backlog}</span>
            ${p.targetDate ? `<span>${I.cal} ${esc(fmtDate(p.targetDate))}</span>` : ''}
          </div>
        </div>`;
      }).join('')}
    </div></div>`;
}

function renderOverview(main) {
  const p = project(S.route.projectId);
  const st = projectStats(p.id);
  const recent = S.db.activity.filter((a) => st.issues.some((i) => i.id === a.issueId))
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt)).slice(0, 12);
  main.innerHTML = `
    ${topbar(viewTitle(), `<div class="tabs">
      <a class="tab" href="${projectHash(p)}" style="text-decoration:none">Issuet</a>
      <button class="tab active">Yleiskatsaus</button>
      <a class="tab" href="${projectHash(p, 'docs')}" style="text-decoration:none">Dokumentit</a></div>`)}
    <div class="content"><div class="overview">
      <div class="hero"><div class="picon" style="background:${esc(p.color)}22">${esc(p.icon)}</div>
        <div style="flex:1"><h2>${esc(p.name)}</h2><div class="muted">${esc(p.key)} · luotu ${esc(fmtDate(p.createdAt))}</div></div>
        <button class="btn" data-act="edit-project" data-id="${p.id}">${I.edit} Muokkaa</button></div>
      <div class="props">
        <button class="chip" data-act="project-status">${esc(PROJECT_STATUSES.find((s) => s.id === p.status)?.name)}</button>
        <label class="chip">${I.cal}<input type="date" id="proj-target" value="${esc(p.targetDate || '')}" style="border:0;background:transparent;outline:none;color:inherit"></label>
      </div>
      ${progressBar(st)}
      <div class="stat-grid">
        <div class="stat"><div class="n">${st.pct}%</div><div class="l">Valmiina</div></div>
        ${['in_progress', 'in_review', 'todo', 'backlog', 'done'].map((s) => `<div class="stat"><div class="n">${st.by[s]}</div><div class="l">${ICON.status(s, 12)} ${esc(statusName(s))}</div></div>`).join('')}
      </div>
      <div class="section-title">Kuvaus</div>
      <div id="proj-desc" class="desc md${p.description ? '' : ' placeholder'}">${p.description ? Markdown.render(p.description) : 'Lisää projektin kuvaus, tavoitteet ja linkit…'}</div>
      <div class="section-title">Viimeaikainen toiminta</div>
      <div class="timeline">${recent.length ? recent.map((a) => {
        const i = byId('issues', a.issueId);
        return `<div class="act"><span class="dot"></span><span><a href="#" data-open="${i.id}">${esc(issueKey(i))} ${esc(i.title)}</a> – ${esc(a.text)} · ${esc(relTime(a.createdAt))}</span></div>`;
      }).join('') : '<div class="muted">Ei toimintaa vielä.</div>'}</div>
    </div></div>`;

  $('#proj-target').addEventListener('change', (e) => mutate('PATCH', `/api/projects/${p.id}`, { targetDate: e.target.value || null }));
  const descEl = $('#proj-desc');
  descEl.addEventListener('click', (e) => {
    if (e.target.closest('a')) return;
    if (e.target.matches('input[data-task]')) {
      const body = Markdown.toggleTask(p.description, Number(e.target.dataset.task));
      return mutate('PATCH', `/api/projects/${p.id}`, { description: body });
    }
    const ta = document.createElement('textarea');
    ta.className = 'desc-edit';
    ta.value = p.description;
    ta.placeholder = 'Markdown on tuettu…';
    descEl.replaceWith(ta);
    ta.focus();
    const save = () => mutate('PATCH', `/api/projects/${p.id}`, { description: ta.value });
    ta.addEventListener('blur', save);
    ta.addEventListener('keydown', (ev) => { if (ev.key === 'Escape' || (ev.key === 'Enter' && (ev.metaKey || ev.ctrlKey))) ta.blur(); });
  });
}

// ------------------------------------------------------------ dokumentit
function renderDocs(main) {
  const p = project(S.route.projectId);
  const docs = S.db.docs.filter((d) => d.projectId === p.id).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  const doc = docs.find((d) => d.id === S.route.docId) || null;
  const preview = store.get('docPreview', false);
  main.innerHTML = `
    ${topbar(viewTitle(), `<div class="tabs">
      <a class="tab" href="${projectHash(p)}" style="text-decoration:none">Issuet</a>
      <a class="tab" href="${projectHash(p, 'overview')}" style="text-decoration:none">Yleiskatsaus</a>
      <button class="tab active">Dokumentit</button></div>`)}
    <div class="content"><div class="docs">
      <div class="docs-list">
        <button class="btn" style="width:100%;justify-content:center;margin-bottom:8px" data-act="new-doc">${I.plus} Uusi dokumentti</button>
        ${docs.map((d) => `<div class="doc-item${doc && d.id === doc.id ? ' active' : ''}" data-goto="#/p/${esc(p.key)}/docs/${d.id}">
          <div class="t">${esc(d.title || 'Nimetön')}</div><div class="d">${esc(relTime(d.updatedAt))}</div></div>`).join('')}
        ${!docs.length ? '<div class="muted small" style="padding:8px">Muistiinpanot, käsikirjoitukset, suunnitelmat… kaikki projektiin liittyvä teksti.</div>' : ''}
      </div>
      <div class="doc-editor">${doc ? `<div class="inner">
        <div class="doc-toolbar"><span>Päivitetty ${esc(relTime(doc.updatedAt))}</span><span class="grow"></span>
          <div class="seg"><button data-docmode="edit" class="${preview ? '' : 'on'}">Muokkaa</button><button data-docmode="preview" class="${preview ? 'on' : ''}">Esikatselu</button></div>
          <button class="icon-btn" data-act="delete-doc" data-id="${doc.id}" title="Poista">${I.trash}</button></div>
        <textarea class="title-input" id="doc-title" rows="1" placeholder="Otsikko">${esc(doc.title)}</textarea>
        ${preview ? `<div class="md" id="doc-preview">${Markdown.render(doc.body) || '<p class="muted">Tyhjä dokumentti.</p>'}</div>`
          : `<textarea class="body" id="doc-body" placeholder="Kirjoita markdownia…">${esc(doc.body)}</textarea>`}
      </div>` : `<div class="empty"><div class="big">📝</div>${docs.length ? 'Valitse dokumentti vasemmalta.' : 'Ei dokumentteja vielä.'}</div>`}</div>
    </div></div>`;

  if (!doc) {
    if (docs.length && !S.route.docId) go(`#/p/${p.key}/docs/${docs[0].id}`);
    return;
  }
  const title = $('#doc-title');
  autosize(title);
  const saveDoc = debounce(async (patch) => {
    try { await api('PATCH', `/api/docs/${doc.id}`, patch); } catch (e) { toast(e.message, { error: true }); }
  }, 400);
  const live = () => byId('docs', doc.id) || doc;
  title.addEventListener('input', () => {
    autosize(title); live().title = title.value; saveDoc({ title: title.value });
    const item = $('.doc-item.active .t'); if (item) item.textContent = title.value || 'Nimetön';
  });
  title.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); $('#doc-body')?.focus(); } });
  title.addEventListener('blur', () => saveDoc.flush({ title: title.value }));
  const body = $('#doc-body');
  if (body) {
    autosize(body);
    body.addEventListener('input', () => { autosize(body); live().body = body.value; saveDoc({ body: body.value }); });
    body.addEventListener('blur', () => saveDoc.flush({ body: body.value }));
    body.addEventListener('keydown', (e) => { if (e.key === 'Tab') { e.preventDefault(); document.execCommand('insertText', false, '  '); } });
    if (!doc.body && !doc.title) title.focus();
  }
  $('#doc-preview')?.addEventListener('click', async (e) => {
    if (!e.target.matches('input[data-task]')) return;
    await mutate('PATCH', `/api/docs/${doc.id}`, { body: Markdown.toggleTask(live().body, Number(e.target.dataset.task)) });
  });
}

// ------------------------------------------------------------ issue-paneeli
function renderPanel() {
  const panel = $('#panel');
  const issue = S.selectedId && byId('issues', S.selectedId);
  if (!issue) { panel.hidden = true; panel.innerHTML = ''; S.selectedId = null; return; }
  panel.hidden = false;
  const p = project(issue.projectId);
  const labels = issue.labelIds.map((id) => byId('labels', id)).filter(Boolean);
  const parent = issue.parentId && byId('issues', issue.parentId);
  const subs = sortIssues(S.db.issues.filter((x) => x.parentId === issue.id));
  const timeline = [
    ...S.db.activity.filter((a) => a.issueId === issue.id).map((a) => ({ ...a, kind: 'act' })),
    ...S.db.comments.filter((c) => c.issueId === issue.id).map((c) => ({ ...c, kind: 'comment' })),
  ].sort((a, b) => a.createdAt.localeCompare(b.createdAt));

  panel.innerHTML = `
    <div class="panel-head">
      <div class="crumb"><span>${esc(p.icon)}</span><b>${esc(p.name)}</b><span>›</span><span>${esc(issueKey(issue))}</span></div>
      <button class="icon-btn" data-act="copy-link" title="Kopioi linkki">${I.link}</button>
      <button class="icon-btn" data-act="delete-issue" title="Poista issue">${I.trash}</button>
      <button class="icon-btn" data-act="close-panel" title="Sulje (Esc)">${I.close}</button>
    </div>
    <div class="panel-body">
      <div class="panel-main">
        ${parent ? `<div class="small muted" style="margin-bottom:8px">Alaissue: <a href="#" data-open="${parent.id}">${esc(issueKey(parent))} ${esc(parent.title)}</a></div>` : ''}
        <textarea id="issue-title" class="title-input" rows="1" placeholder="Otsikko">${esc(issue.title)}</textarea>
        ${S.editingDesc
          ? `<textarea id="issue-desc-edit" class="desc-edit" placeholder="Kuvaus (markdown)…">${esc(issue.description)}</textarea>`
          : `<div id="issue-desc" class="desc md${issue.description ? '' : ' placeholder'}">${issue.description ? Markdown.render(issue.description) : 'Lisää kuvaus…'}</div>`}

        <div class="section-title"><span>Alaissuet</span><span class="muted small">${subs.length ? `${subs.filter((s) => s.status === 'done').length}/${subs.length}` : ''}</span></div>
        <div class="subissues">
          ${subs.map((s) => `<div class="row" data-issue="${s.id}">
            <button class="hit" data-menu="status">${ICON.status(s.status)}</button>
            <span class="key" style="width:auto">${esc(issueKey(s))}</span>
            <span class="title" data-open="${s.id}" style="cursor:pointer">${esc(s.title)}</span>
            <button class="hit" data-menu="priority">${ICON.priority(s.priority)}</button></div>`).join('')}
          <div class="row">${I.plus}<input id="new-sub" placeholder="Lisää alaissue ja paina Enter"></div>
        </div>

        <div class="section-title">Toiminta</div>
        <div class="timeline">
          ${timeline.map((t) => t.kind === 'act'
            ? `<div class="act"><span class="dot"></span><span>${esc(t.text)} · ${esc(relTime(t.createdAt))}</span></div>`
            : `<div class="comment"><div class="who"><b>Sinä</b><span>${esc(relTime(t.createdAt))}</span><span class="grow"></span>
                <button class="icon-btn del" data-act="delete-comment" data-id="${t.id}" title="Poista kommentti">${I.trash}</button></div>
                <div class="md">${Markdown.render(t.body)}</div></div>`).join('')}
        </div>
        <div class="comment-box">
          <textarea id="comment-input" placeholder="Kirjoita kommentti…"></textarea>
          <div class="foot"><span>${MOD}+Enter</span><button class="btn" data-act="add-comment">Kommentoi</button></div>
        </div>
      </div>

      <div class="panel-props">
        <div class="prop-label">Tila</div>
        <button class="prop" data-menu="status" id="prop-status">${ICON.status(issue.status)} ${esc(statusName(issue.status))}</button>
        <div class="prop-label">Prioriteetti</div>
        <button class="prop" data-menu="priority" id="prop-priority">${ICON.priority(issue.priority)} ${esc(PRIORITIES[issue.priority].name)}</button>
        <div class="prop-label">Tunnisteet</div>
        <button class="prop" data-menu="labels" id="prop-labels">${labels.length ? labels.map(labelPill).join('') : `<span class="muted">${I.tag} Lisää tunniste</span>`}</button>
        <div class="prop-label">Projekti</div>
        <button class="prop" data-menu="project" id="prop-project"><span>${esc(p.icon)}</span> ${esc(p.name)}</button>
        <div class="prop-label">Eräpäivä</div>
        <label class="prop">${I.cal}<input type="date" id="prop-due" value="${esc(issue.dueDate || '')}" style="flex:1;width:auto"></label>
        <div class="prop-label">Arvio (pisteet / tunnit)</div>
        <label class="prop">${I.est}<input type="number" min="0" step="0.5" id="prop-est" placeholder="–" value="${esc(issue.estimate ?? '')}" style="flex:1;width:auto"></label>
        <div class="prop-label">Yläissue</div>
        <button class="prop" data-menu="parent" id="prop-parent">${parent ? `${ICON.status(parent.status)} <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap;flex:1">${esc(parent.title)}</span>` : `<span class="muted">Ei yläissueta</span>`}</button>
        <div class="prop-label" style="margin-top:22px">Luotu ${esc(new Date(issue.createdAt).toLocaleString('fi-FI', { dateStyle: 'medium', timeStyle: 'short' }))}</div>
        <div class="prop-label" style="margin-top:2px">Päivitetty ${esc(relTime(issue.updatedAt))}</div>
        ${issue.completedAt ? `<div class="prop-label" style="margin-top:2px">Valmistunut ${esc(fmtDate(issue.completedAt))}</div>` : ''}
      </div>
    </div>`;

  const title = $('#issue-title');
  autosize(title);
  requestAnimationFrame(() => autosize(title));
  const saveTitle = () => {
    const v = title.value.trim();
    if (v && v !== issue.title) { issue.title = v; patchIssue(issue.id, { title: v }, { skipPanel: true }); }
  };
  title.addEventListener('input', () => autosize(title));
  title.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); title.blur(); } });
  title.addEventListener('blur', saveTitle);

  const desc = $('#issue-desc');
  desc?.addEventListener('click', (e) => {
    if (e.target.closest('a')) return;
    if (e.target.matches('input[data-task]')) {
      return patchIssue(issue.id, { description: Markdown.toggleTask(issue.description, Number(e.target.dataset.task)) });
    }
    S.editingDesc = true;
    renderPanel();
  });
  const descEdit = $('#issue-desc-edit');
  if (descEdit) {
    autosize(descEdit);
    descEdit.focus();
    descEdit.setSelectionRange(descEdit.value.length, descEdit.value.length);
    const saveDesc = debounce(() => {
      const cur = byId('issues', issue.id) || issue;
      if (descEdit.value !== cur.description) { cur.description = descEdit.value; api('PATCH', `/api/issues/${issue.id}`, { description: descEdit.value }).catch((e) => toast(e.message, { error: true })); }
    }, 500);
    descEdit.addEventListener('input', () => { autosize(descEdit); saveDesc(); });
    descEdit.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' || (e.key === 'Enter' && (e.metaKey || e.ctrlKey))) { e.preventDefault(); e.stopPropagation(); descEdit.blur(); }
    });
    descEdit.addEventListener('blur', async () => {
      saveDesc.flush();
      S.editingDesc = false;
      await refresh();
      render();
    });
  }

  $('#new-sub').addEventListener('keydown', async (e) => {
    if (e.key !== 'Enter' || !e.target.value.trim()) return;
    const v = e.target.value.trim();
    await mutate('POST', '/api/issues', { projectId: issue.projectId, title: v, parentId: issue.id, status: 'todo' });
    $('#new-sub')?.focus();
  });
  const ci = $('#comment-input');
  ci.addEventListener('keydown', (e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); addComment(); } });
  $('#prop-due').addEventListener('change', (e) => patchIssue(issue.id, { dueDate: e.target.value || null }));
  $('#prop-est').addEventListener('change', (e) => patchIssue(issue.id, { estimate: e.target.value === '' ? null : Number(e.target.value) }));
}

async function addComment() {
  const ci = $('#comment-input');
  const body = ci?.value.trim();
  if (!body) return;
  await mutate('POST', `/api/issues/${S.selectedId}/comments`, { body });
  const box = $('#panel .panel-main');
  if (box) box.scrollTop = box.scrollHeight;
}

function openIssue(id) {
  S.selectedId = id;
  S.focusId = id;
  S.editingDesc = false;
  render();
}
function closePanel() {
  S.selectedId = null;
  S.editingDesc = false;
  render();
}

// ============================================================ popover-valikot
let activeMenu = null;
function closeMenu() { activeMenu?.close(); activeMenu = null; }

function openMenu(anchor, { items, multi = false, onSelect, placeholder = 'Suodata…', filterable = true }) {
  closeMenu();
  const prevFocus = document.activeElement;
  const root = $('#overlay-root');
  const back = document.createElement('div');
  back.className = 'backdrop';
  const menu = document.createElement('div');
  menu.className = 'menu';
  menu.innerHTML = `${filterable ? `<input class="menu-filter" placeholder="${esc(placeholder)}">` : ''}<div class="items"></div>`;
  root.append(back, menu);
  const input = $('.menu-filter', menu);
  const itemsEl = $('.items', menu);
  let idx = Math.max(0, items.findIndex((i) => i.checked));
  let shown = items;
  const draw = () => {
    const q = (input?.value || '').toLowerCase();
    shown = items.filter((i) => !q || i.label.toLowerCase().includes(q) || String(i.hint || '').toLowerCase().includes(q));
    if (idx >= shown.length) idx = shown.length - 1;
    if (idx < 0) idx = 0;
    itemsEl.innerHTML = shown.length ? shown.map((it, n) => `<div class="menu-item${n === idx ? ' active' : ''}" data-n="${n}">
      ${multi ? `<span class="check">${it.checked ? I.check : ''}</span>` : ''}${it.icon || ''}<span class="grow">${esc(it.label)}</span>
      ${!multi && it.checked ? `<span class="check">${I.check}</span>` : ''}${it.hint ? `<span class="hint">${esc(it.hint)}</span>` : ''}</div>`).join('')
      : `<div class="menu-empty">Ei tuloksia</div>`;
    $(`.menu-item[data-n="${idx}"]`, itemsEl)?.scrollIntoView({ block: 'nearest' });
  };
  const choose = (n) => {
    const it = shown[n];
    if (!it) return;
    if (multi) { it.checked = !it.checked; draw(); onSelect(it, items); } else { close(); onSelect(it); }
  };
  const position = () => {
    const r = anchor.getBoundingClientRect();
    const mh = menu.offsetHeight, mw = menu.offsetWidth;
    let top = r.bottom + 4, left = r.left;
    if (top + mh > innerHeight - 8) top = Math.max(8, r.top - mh - 4);
    if (left + mw > innerWidth - 8) left = innerWidth - mw - 8;
    menu.style.top = top + 'px'; menu.style.left = Math.max(8, left) + 'px';
  };
  const onKey = (e) => {
    if (e.key === 'ArrowDown') { e.preventDefault(); idx = Math.min(shown.length - 1, idx + 1); draw(); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); idx = Math.max(0, idx - 1); draw(); }
    else if (e.key === 'Enter') { e.preventDefault(); choose(idx); }
    else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(); }
    else if (!filterable && /^[0-9]$/.test(e.key)) { choose(Number(e.key) - 1 < 0 ? 0 : Number(e.key) - 1); }
  };
  function close() {
    back.remove(); menu.remove();
    document.removeEventListener('keydown', onKey, true);
    if (activeMenu?.close === close) activeMenu = null;
    if (prevFocus && prevFocus !== document.body && prevFocus.isConnected) prevFocus.focus({ preventScroll: true });
  }
  back.addEventListener('mousedown', close);
  itemsEl.addEventListener('mousemove', (e) => {
    const el = e.target.closest('.menu-item');
    if (el && Number(el.dataset.n) !== idx) { idx = Number(el.dataset.n); $$('.menu-item', itemsEl).forEach((x) => x.classList.toggle('active', Number(x.dataset.n) === idx)); }
  });
  itemsEl.addEventListener('click', (e) => { const el = e.target.closest('.menu-item'); if (el) choose(Number(el.dataset.n)); });
  input?.addEventListener('input', () => { idx = 0; draw(); });
  document.addEventListener('keydown', onKey, true);
  draw(); position();
  (input || menu).focus();
  activeMenu = { close };
}

// Issue-kenttien valikot
function issueMenu(kind, issue, anchor, onDone) {
  const done = onDone || ((patch) => patchIssue(issue.id, patch));
  if (kind === 'status') {
    openMenu(anchor, {
      placeholder: 'Vaihda tila…',
      items: STATUSES.map((s, n) => ({ id: s.id, label: s.name, icon: ICON.status(s.id), checked: issue.status === s.id, hint: String(n + 1) })),
      onSelect: (it) => done({ status: it.id }),
    });
  } else if (kind === 'priority') {
    openMenu(anchor, {
      placeholder: 'Vaihda prioriteetti…',
      items: [1, 2, 3, 4, 0].map((p, n) => ({ id: p, label: PRIORITIES[p].name, icon: ICON.priority(p), checked: issue.priority === p, hint: String(n + 1) })),
      onSelect: (it) => done({ priority: it.id }),
    });
  } else if (kind === 'labels') {
    const items = S.db.labels.map((l) => ({ id: l.id, label: l.name, icon: `<i style="width:8px;height:8px;border-radius:50%;background:${esc(l.color)};display:inline-block"></i>`, checked: issue.labelIds.includes(l.id) }));
    items.push({ id: '__new', label: '+ Uusi tunniste…', icon: '' });
    openMenu(anchor, {
      multi: true, placeholder: 'Tunnisteet…', items,
      onSelect: async (it, all) => {
        if (it.id === '__new') {
          closeMenu();
          const name = prompt('Uuden tunnisteen nimi');
          if (!name) return;
          const l = await api('POST', '/api/labels', { name, color: COLORS[S.db.labels.length % COLORS.length] });
          issue.labelIds = [...issue.labelIds, l.id];
          return done({ labelIds: issue.labelIds });
        }
        issue.labelIds = all.filter((x) => x.checked && x.id !== '__new').map((x) => x.id);
        done({ labelIds: issue.labelIds });
      },
    });
  } else if (kind === 'project') {
    openMenu(anchor, {
      placeholder: 'Siirrä projektiin…',
      items: S.db.projects.map((p) => ({ id: p.id, label: p.name, icon: `<span>${esc(p.icon)}</span>`, checked: issue.projectId === p.id, hint: p.key })),
      onSelect: (it) => done({ projectId: it.id }),
    });
  } else if (kind === 'parent') {
    const descendants = new Set([issue.id]);
    let grew = true;
    while (grew) { grew = false; for (const x of S.db.issues) if (x.parentId && descendants.has(x.parentId) && !descendants.has(x.id)) { descendants.add(x.id); grew = true; } }
    const items = [{ id: null, label: 'Ei yläissueta', icon: '', checked: !issue.parentId },
      ...S.db.issues.filter((x) => x.projectId === issue.projectId && !descendants.has(x.id))
        .map((x) => ({ id: x.id, label: x.title, hint: issueKey(x), icon: ICON.status(x.status), checked: issue.parentId === x.id }))];
    openMenu(anchor, { placeholder: 'Valitse yläissue…', items, onSelect: (it) => done({ parentId: it.id }) });
  }
}

// ============================================================ modaalit
function openModal(html, { onClose, onKeyDown, cls = 'modal' } = {}) {
  closeMenu();
  const root = $('#overlay-root');
  const back = document.createElement('div');
  back.className = 'backdrop dim';
  back.innerHTML = `<div class="${cls}">${html}</div>`;
  root.appendChild(back);
  const box = back.firstElementChild;
  const close = () => { back.remove(); document.removeEventListener('keydown', onKey, true); onClose?.(); };
  const onKey = (e) => {
    if (activeMenu) return;
    if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(); return; }
    onKeyDown?.(e);
  };
  document.addEventListener('keydown', onKey, true);
  back.addEventListener('mousedown', (e) => { if (e.target === back) close(); });
  return { box, close };
}
const modalOpen = () => !!$('#overlay-root .backdrop.dim');

function defaultProjectId() {
  if (S.route.name === 'project') return S.route.projectId;
  const last = store.get('lastProject');
  if (last && project(last)) return last;
  return S.filter.projectId || S.db.projects[0]?.id;
}

function newIssueModal(preset = {}) {
  if (!S.db.projects.length) { toast('Luo ensin projekti'); return newProjectModal(); }
  const draft = {
    projectId: preset.projectId || defaultProjectId(),
    status: preset.status || (S.route.name === 'backlog' ? 'backlog' : 'todo'),
    priority: 0, labelIds: [], dueDate: null, parentId: preset.parentId || null,
  };
  const { box, close } = openModal(`
    <div class="modal-head"><button class="chip" data-m="project"></button><span>›</span><span>Uusi issue</span><span class="grow"></span>
      <button class="icon-btn" data-m="close">${I.close}</button></div>
    <div class="modal-body">
      <input class="big-input" id="ni-title" placeholder="Issuen otsikko" autocomplete="off">
      <textarea class="plain" id="ni-desc" placeholder="Lisää kuvaus… (markdown)"></textarea>
      <div class="pill-row">
        <button class="chip" data-m="status"></button>
        <button class="chip" data-m="priority"></button>
        <button class="chip" data-m="labels"></button>
        <label class="chip">${I.cal}<input type="date" id="ni-due" style="border:0;background:transparent;outline:none;color:inherit;font-size:12px"></label>
      </div>
    </div>
    <div class="modal-foot"><label class="switch"><input type="checkbox" id="ni-more"${store.get('createMore', false) ? ' checked' : ''}> Luo lisää</label>
      <span class="grow"></span><span class="muted small">${MOD}+Enter</span><button class="btn primary" data-m="create">Luo issue</button></div>`,
  { onKeyDown: (e) => onKey(e) });

  const draw = () => {
    const p = project(draft.projectId);
    $('[data-m="project"]', box).innerHTML = `${esc(p.icon)} ${esc(p.key)}`;
    $('[data-m="status"]', box).innerHTML = `${ICON.status(draft.status)} ${esc(statusName(draft.status))}`;
    $('[data-m="priority"]', box).innerHTML = `${ICON.priority(draft.priority)} ${esc(draft.priority ? PRIORITIES[draft.priority].name : 'Prioriteetti')}`;
    const ls = draft.labelIds.map((id) => byId('labels', id)).filter(Boolean);
    $('[data-m="labels"]', box).innerHTML = ls.length ? ls.map(labelPill).join('') : `${I.tag} Tunnisteet`;
  };
  draw();
  const title = $('#ni-title', box);
  const desc = $('#ni-desc', box);
  title.focus();
  const fake = draft; // valikot muokkaavat draftia
  box.addEventListener('click', (e) => {
    const m = e.target.closest('[data-m]')?.dataset.m;
    if (!m) return;
    if (m === 'close') return close();
    if (m === 'create') return create();
    if (['status', 'priority', 'labels', 'project'].includes(m)) {
      issueMenu(m, fake, e.target.closest('[data-m]'), (patch) => { Object.assign(draft, patch); draw(); });
    }
  });
  function onKey(e) {
    if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); create(); }
    else if (e.key === 'Enter' && e.target === title) { e.preventDefault(); desc.focus(); }
  }
  let busy = false;
  async function create() {
    if (busy) return;
    const t = title.value.trim();
    if (!t) { title.focus(); return; }
    busy = true;
    try {
      const issue = await mutate('POST', '/api/issues', { ...draft, title: t, description: desc.value, dueDate: $('#ni-due', box).value || null });
      store.set('lastProject', draft.projectId);
      const more = $('#ni-more', box).checked;
      store.set('createMore', more);
      toast(`${issueKey(issue)} luotu`, { action: 'Avaa', onAction: () => openIssue(issue.id) });
      if (more) { title.value = ''; desc.value = ''; title.focus(); } else close();
    } finally { busy = false; }
  }
}

function projectForm(p = {}) {
  const color = p.color || COLORS[S.db.projects.length % COLORS.length];
  return `
    <div class="modal-head"><span>${p.id ? 'Muokkaa projektia' : 'Uusi projekti'}</span><span class="grow"></span><button class="icon-btn" data-m="close">${I.close}</button></div>
    <div class="modal-body">
      <div class="grid2" style="grid-template-columns: 90px 1fr 110px">
        <label class="field"><span>Ikoni</span><input class="text-input" id="pf-icon" value="${esc(p.icon || '📁')}" style="text-align:center;font-size:16px"></label>
        <label class="field"><span>Nimi</span><input class="text-input" id="pf-name" value="${esc(p.name || '')}" placeholder="esim. Podcast"></label>
        <label class="field"><span>Tunnus</span><input class="text-input" id="pf-key" value="${esc(p.key || '')}" placeholder="POD" maxlength="6" style="text-transform:uppercase"></label>
      </div>
      <div class="field"><span>Väri</span><div class="swatches">${COLORS.map((c) => `<div class="swatch${c === color ? ' on' : ''}" data-color="${c}" style="background:${c}"></div>`).join('')}</div></div>
      <div class="grid2">
        <label class="field"><span>Tila</span><select class="text-input" id="pf-status">${PROJECT_STATUSES.map((s) => `<option value="${s.id}"${(p.status || 'active') === s.id ? ' selected' : ''}>${esc(s.name)}</option>`).join('')}</select></label>
        <label class="field"><span>Tavoitepäivä</span><input type="date" class="text-input" id="pf-target" value="${esc(p.targetDate || '')}"></label>
      </div>
      <label class="field"><span>Kuvaus</span><textarea class="text-input" id="pf-desc" placeholder="Mistä projektissa on kyse?">${esc(p.description || '')}</textarea></label>
    </div>
    <div class="modal-foot">${p.id ? `<button class="btn danger" data-m="delete">${I.trash} Poista projekti</button>` : ''}<span class="grow"></span>
      <button class="btn" data-m="close">Peruuta</button><button class="btn primary" data-m="save">${p.id ? 'Tallenna' : 'Luo projekti'}</button></div>`;
}

function newProjectModal(existing) {
  const p = existing || {};
  const { box, close } = openModal(projectForm(p));
  let color = p.color || COLORS[S.db.projects.length % COLORS.length];
  const name = $('#pf-name', box), key = $('#pf-key', box);
  let keyTouched = !!p.id;
  name.focus();
  name.addEventListener('input', () => {
    if (!keyTouched) key.value = name.value.replace(/[^A-Za-z0-9]/g, '').slice(0, 3).toUpperCase();
  });
  key.addEventListener('input', () => { keyTouched = true; });
  box.addEventListener('click', async (e) => {
    const sw = e.target.closest('[data-color]');
    if (sw) { color = sw.dataset.color; $$('.swatch', box).forEach((s) => s.classList.toggle('on', s === sw)); return; }
    const m = e.target.closest('[data-m]')?.dataset.m;
    if (m === 'close') close();
    if (m === 'save') save();
    if (m === 'delete') {
      const n = S.db.issues.filter((i) => i.projectId === p.id).length;
      if (!confirm(`Poistetaanko projekti "${p.name}" ja sen ${n} issueta pysyvästi?`)) return;
      await mutate('DELETE', `/api/projects/${p.id}`);
      close();
      go('#/projects');
    }
  });
  box.addEventListener('keydown', (e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey || e.target.tagName === 'INPUT')) { e.preventDefault(); save(); } });
  async function save() {
    const body = {
      name: name.value.trim(), key: key.value.trim(), icon: $('#pf-icon', box).value.trim() || '📁', color,
      status: $('#pf-status', box).value, targetDate: $('#pf-target', box).value || null, description: $('#pf-desc', box).value,
    };
    if (!body.name) return name.focus();
    try {
      const res = await mutate(p.id ? 'PATCH' : 'POST', p.id ? `/api/projects/${p.id}` : '/api/projects', body);
      close();
      if (!p.id) go(projectHash(res));
      else if (S.route.name === 'project') go(projectHash(res, S.route.tab));
    } catch {}
  }
}

function settingsModal() {
  const { box, close } = openModal(`
    <div class="modal-head"><span>Asetukset</span><span class="grow"></span><button class="icon-btn" data-m="close">${I.close}</button></div>
    <div class="modal-body" id="settings-body"></div>
    <div class="modal-foot"><span class="grow"></span><button class="btn" data-m="close">Valmis</button></div>`);
  const draw = () => {
    $('#settings-body', box).innerHTML = `
      <div class="section-title" style="margin-top:6px">Tunnisteet</div>
      ${S.db.labels.map((l) => `<div class="settings-row" data-label="${l.id}">
        <input type="color" value="${esc(l.color)}" data-lf="color"><input class="name" value="${esc(l.name)}" data-lf="name">
        <span class="muted small">${S.db.issues.filter((i) => i.labelIds.includes(l.id)).length} issueta</span>
        <button class="icon-btn" data-m="del-label" title="Poista">${I.trash}</button></div>`).join('')}
      <div class="settings-row"><span style="width:26px"></span><input class="name" id="new-label" placeholder="+ Uusi tunniste (Enter)"></div>

      ${S.db.isLocal ? `<div class="section-title">Puhelin ja muut laitteet</div><div id="remote-box" class="muted small">Ladataan…</div>` : ''}

      <div class="section-title">Data</div>
      <p class="muted small" style="margin:0 0 10px">Kaikki tiedot tallennetaan paikallisesti tälle koneelle. Päivittäinen varmuuskopio tallentuu samaan kansioon (backups/).<br>
        <code class="path">${esc(S.db.dataFile || '')}</code></p>
      <div style="display:flex;gap:8px">
        <button class="btn" data-m="export">Vie JSON</button>
        <button class="btn" data-m="import">Tuo JSON…</button>
        <input type="file" id="import-file" accept="application/json,.json" hidden>
      </div>

      <div class="section-title">Pikanäppäimet</div>
      <div class="small muted" style="display:grid;grid-template-columns:auto 1fr;gap:6px 14px">
        <kbd>C</kbd><span>Uusi issue</span><kbd>${MOD}K</kbd><span>Komentopaletti</span><kbd>/</kbd><span>Suodata näkymää</span>
        <kbd>J</kbd><span>Seuraava</span><kbd>K</kbd><span>Edellinen</span><kbd>Enter</kbd><span>Avaa issue</span>
        <kbd>S</kbd><span>Tila</span><kbd>P</kbd><span>Prioriteetti</span><kbd>L</kbd><span>Tunnisteet</span>
        <kbd>1–6</kbd><span>Aseta tila suoraan (fokusoitu issue)</span>
        <kbd>V</kbd><span>Lista / taulu</span><kbd>G</kbd> <span>sitten A / P / B: siirry Kaikki / Projektit / Backlog</span>
        <kbd>⌫</kbd><span>Poista fokusoitu issue</span><kbd>Esc</kbd><span>Sulje</span>
      </div>`;
    const nl = $('#new-label', box);
    nl.addEventListener('keydown', async (e) => {
      if (e.key !== 'Enter' || !nl.value.trim()) return;
      await mutate('POST', '/api/labels', { name: nl.value.trim(), color: COLORS[S.db.labels.length % COLORS.length] });
      draw(); $('#new-label', box).focus();
    });
    $$('[data-lf]', box).forEach((inp) => inp.addEventListener('change', async () => {
      const id = inp.closest('[data-label]').dataset.label;
      await mutate('PATCH', `/api/labels/${id}`, { [inp.dataset.lf]: inp.value });
    }));
    $('#import-file', box).addEventListener('change', async (e) => {
      const file = e.target.files[0];
      if (!file) return;
      try {
        const json = JSON.parse(await file.text());
        if (!confirm('Tuonti korvaa kaikki nykyiset tiedot (vanha data varmuuskopioidaan). Jatketaanko?')) return;
        await mutate('POST', '/api/import', json);
        toast('Tiedot tuotu');
        close();
        go('#/all');
      } catch (err) { toast('Tuonti epäonnistui: ' + err.message, { error: true }); }
    });
  };
  draw();
  if (S.db.isLocal) drawRemote($('#remote-box', box));
  box.addEventListener('click', async (e) => {
    const m = e.target.closest('[data-m]')?.dataset.m;
    if (m === 'close') close();
    if (m === 'export') {
      const data = await api('GET', '/api/export');
      const a = document.createElement('a');
      a.href = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }));
      a.download = `line4r-${new Date().toISOString().slice(0, 10)}.json`;
      a.click();
    }
    if (m === 'import') $('#import-file', box).click();
    if (m === 'del-label') {
      const id = e.target.closest('[data-label]').dataset.label;
      if (!confirm('Poistetaanko tunniste?')) return;
      await mutate('DELETE', `/api/labels/${id}`);
      draw();
    }
  });
}

async function drawRemote(el) {
  if (!el) return;
  let r;
  try { r = await api('GET', '/api/remote'); } catch (e) { el.textContent = e.message; return; }
  const on = r.enabled || r.forced;
  const sel = Math.min(store.get('remoteUrl', 0), Math.max(0, r.urls.length - 1));
  const url = r.urls[sel]?.url;
  el.innerHTML = `
    <label class="switch" style="color:var(--text);font-size:13px;margin-bottom:8px">
      <input type="checkbox" id="remote-on"${on ? ' checked' : ''}${r.forced ? ' disabled' : ''}> Salli yhteydet muista laitteista (puhelin, tabletti, toinen kone)
    </label>
    ${!on ? `<p style="margin:4px 0 0">Nyt Line4r näkyy vain tälle Macille. Kun sallit yhteydet, avaa osoite puhelimen selaimessa (sama Wi-Fi tai Tailscale) ja syötä koodi kerran.</p>` : `
      <div class="remote-grid">
        <div>
          <div style="margin-bottom:6px">Avaa puhelimella:</div>
          ${r.urls.length ? r.urls.map((u, i) => `<label class="remote-url"><input type="radio" name="rurl" value="${i}"${i === sel ? ' checked' : ''}>
            <span><code class="path">${esc(u.url)}</code><br><span>${esc(u.label)}</span></span></label>`).join('')
            : '<div>Verkkoyhteyttä ei löytynyt.</div>'}
          <div style="margin:12px 0 4px">Kirjautumiskoodi:</div>
          <div class="code-big">${esc(r.code)}</div>
          <div style="margin-top:6px">${r.devices} laitetta kirjautuneena ·
            <a href="#" data-remote="reset">Vaihda koodi ja kirjaa kaikki ulos</a></div>
        </div>
        <div class="qr" id="qr" title="Skannaa puhelimen kameralla – kirjautuu automaattisesti"></div>
      </div>
      <p style="margin:10px 0 0">Vinkki: avaa sivu Safarissa ja valitse <b>Jaa → Lisää Koti-valikkoon</b>, niin Line4r toimii kuin oma appi.
        Kodin ulkopuolelta yhteys toimii <a href="https://tailscale.com" target="_blank" rel="noopener">Tailscalella</a> (asenna Maciin ja puhelimeen). Macin pitää olla hereillä.</p>`}`;
  $('#remote-on', el)?.addEventListener('change', async (e) => {
    try {
      await api('POST', '/api/remote', { enabled: e.target.checked });
      await new Promise((res) => setTimeout(res, 400));
      drawRemote(el);
    } catch (err) { toast(err.message, { error: true }); }
  });
  $$('input[name="rurl"]', el).forEach((i) => i.addEventListener('change', () => { store.set('remoteUrl', Number(i.value)); drawRemote(el); }));
  $('[data-remote="reset"]', el)?.addEventListener('click', async (e) => {
    e.preventDefault();
    if (!confirm('Luodaanko uusi koodi? Kaikki muut laitteet kirjataan ulos.')) return;
    await api('POST', '/api/remote/reset', {});
    drawRemote(el);
  });
  if (url) drawQr($('#qr', el), `${url}/?code=${encodeURIComponent(r.code)}`);
}

// QR-koodi: kirjasto ladataan tarvittaessa (vain Macin asetuksissa)
let qrLib;
function drawQr(el, text) {
  if (!el) return;
  const paint = () => {
    const qr = window.qrcode(0, 'M');
    qr.addData(text);
    qr.make();
    el.innerHTML = qr.createSvgTag({ cellSize: 4, margin: 2, scalable: true });
  };
  if (window.qrcode) return paint();
  qrLib = qrLib || new Promise((resolve, reject) => {
    const sc = document.createElement('script');
    sc.src = '/vendor/qrcode.js';
    sc.onload = resolve;
    sc.onerror = reject;
    document.head.appendChild(sc);
  });
  qrLib.then(paint, () => { el.innerHTML = '<span class="muted small">QR-koodia ei voitu näyttää – kirjoita osoite ja koodi käsin.</span>'; qrLib = null; });
}

// ------------------------------------------------------------ komentopaletti
function openPalette() {
  if (modalOpen()) return;
  const { box, close } = openModal(`<input id="pal-q" placeholder="Hae issueita, projekteja, dokumentteja tai komentoja…" autocomplete="off"><div class="items" id="pal-items"></div>`, { cls: 'modal palette' });
  const q = $('#pal-q', box), itemsEl = $('#pal-items', box);
  const sel = S.selectedId || S.focusId;
  const cmds = [
    { group: 'Toiminnot', label: 'Uusi issue', hint: 'C', icon: I.plus, run: () => newIssueModal() },
    { group: 'Toiminnot', label: 'Uusi projekti', icon: I.box, run: () => newProjectModal() },
    ...(S.route.name === 'project' ? [{ group: 'Toiminnot', label: 'Uusi dokumentti', icon: I.doc, run: () => newDoc() }] : []),
    ...(sel ? [
      { group: 'Toiminnot', label: 'Vaihda tila…', hint: 'S', icon: ICON.status('in_progress'), run: () => shortcutMenu('status') },
      { group: 'Toiminnot', label: 'Vaihda prioriteetti…', hint: 'P', icon: ICON.priority(2), run: () => shortcutMenu('priority') },
      { group: 'Toiminnot', label: 'Muokkaa tunnisteita…', hint: 'L', icon: I.tag, run: () => shortcutMenu('labels') },
    ] : []),
    { group: 'Toiminnot', label: 'Vaihda lista / taulu', hint: 'V', icon: I.board, run: () => toggleLayout() },
    { group: 'Toiminnot', label: 'Vaihda teema', icon: I.moon, run: () => toggleTheme() },
    { group: 'Toiminnot', label: 'Asetukset', icon: I.gear, run: () => settingsModal() },
    { group: 'Siirry', label: 'Kaikki issuet', icon: I.layers, run: () => go('#/all') },
    { group: 'Siirry', label: 'Aktiiviset', icon: I.target, run: () => go('#/active') },
    { group: 'Siirry', label: 'Backlog', icon: I.inbox, run: () => go('#/backlog') },
    { group: 'Siirry', label: 'Projektit', icon: I.box, run: () => go('#/projects') },
    ...S.db.projects.map((p) => ({ group: 'Siirry', label: p.name, hint: p.key, icon: `<span>${esc(p.icon)}</span>`, run: () => go(projectHash(p)) })),
  ];
  let idx = 0, shown = [];
  const draw = () => {
    const s = q.value.trim().toLowerCase();
    const issues = s ? S.db.issues.filter((i) => i.title.toLowerCase().includes(s) || issueKey(i).toLowerCase().includes(s))
      .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)).slice(0, 30)
      .map((i) => ({ group: 'Issuet', label: i.title, hint: issueKey(i), icon: ICON.status(i.status), run: () => { if (S.route.name === 'project' && S.route.projectId !== i.projectId) go(projectHash(project(i.projectId))); openIssue(i.id); } }))
      : [];
    const docs = s ? S.db.docs.filter((d) => d.title.toLowerCase().includes(s) || d.body.toLowerCase().includes(s)).slice(0, 10)
      .map((d) => ({ group: 'Dokumentit', label: d.title || 'Nimetön', hint: project(d.projectId)?.key, icon: I.doc, run: () => go(`#/p/${project(d.projectId).key}/docs/${d.id}`) }))
      : [];
    const c = cmds.filter((x) => !s || x.label.toLowerCase().includes(s) || (x.hint || '').toLowerCase() === s);
    shown = [...issues, ...c, ...docs];
    if (idx >= shown.length) idx = Math.max(0, shown.length - 1);
    let lastGroup = '';
    itemsEl.innerHTML = shown.map((it, n) => {
      const g = it.group !== lastGroup ? `<div class="group-label">${esc(it.group)}</div>` : '';
      lastGroup = it.group;
      return `${g}<div class="menu-item${n === idx ? ' active' : ''}" data-n="${n}">${it.icon || ''}<span class="grow">${esc(it.label)}</span>${it.hint ? `<span class="hint">${esc(it.hint)}</span>` : ''}</div>`;
    }).join('') || '<div class="menu-empty">Ei tuloksia</div>';
    $(`.menu-item[data-n="${idx}"]`, itemsEl)?.scrollIntoView({ block: 'nearest' });
  };
  const run = (n) => { const it = shown[n]; if (!it) return; close(); setTimeout(it.run, 0); };
  q.addEventListener('input', () => { idx = 0; draw(); });
  q.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowDown') { e.preventDefault(); idx = Math.min(shown.length - 1, idx + 1); draw(); }
    if (e.key === 'ArrowUp') { e.preventDefault(); idx = Math.max(0, idx - 1); draw(); }
    if (e.key === 'Enter') { e.preventDefault(); run(idx); }
  });
  itemsEl.addEventListener('click', (e) => { const el = e.target.closest('.menu-item'); if (el) run(Number(el.dataset.n)); });
  draw();
  q.focus();
}

// ============================================================ toiminnot
function toggleTheme() {
  const t = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
  document.documentElement.dataset.theme = t;
  try { localStorage.setItem('line4r.theme', t); } catch {}
  renderSidebar();
}
function toggleLayout() {
  if (S.route.name === 'projects' || (S.route.name === 'project' && S.route.tab !== 'issues')) return;
  store.set(layoutKey(), getLayout() === 'list' ? 'board' : 'list');
  renderMain();
}
async function newDoc() {
  const pid = S.route.projectId;
  const d = await api('POST', '/api/docs', { projectId: pid, title: '' });
  await refresh();
  go(`#/p/${project(pid).key}/docs/${d.id}`);
  setTimeout(() => $('#doc-title')?.focus(), 30);
}
async function deleteIssue(id) {
  const issue = byId('issues', id);
  if (!issue) return;
  const subs = S.db.issues.filter((i) => i.parentId === id).length;
  if (!confirm(`Poistetaanko ${issueKey(issue)} "${issue.title}"${subs ? ` ja sen ${subs} alaissuetta` : ''}?`)) return;
  if (S.selectedId === id) S.selectedId = null;
  const idx = S.visible.findIndex((i) => i.id === id);
  await mutate('DELETE', `/api/issues/${id}`);
  S.focusId = S.visible[Math.min(idx, S.visible.length - 1)]?.id || null;
  highlightFocus();
  toast('Issue poistettu');
}
function shortcutMenu(kind) {
  const id = S.selectedId || S.focusId;
  const issue = id && byId('issues', id);
  if (!issue) return;
  const anchor = (S.selectedId && $(`#prop-${kind}`)) || $(`#content [data-issue="${id}"]`) || $('#main .topbar');
  issueMenu(kind, issue, anchor);
}

// ============================================================ tapahtumat
document.addEventListener('click', async (e) => {
  const t = e.target;
  // valikot issue-riveillä / korteilla / paneelissa
  const menuBtn = t.closest('[data-menu]');
  if (menuBtn) {
    e.stopPropagation();
    const holder = menuBtn.closest('[data-issue]');
    const id = holder ? holder.dataset.issue : S.selectedId;
    const issue = byId('issues', id);
    if (issue) issueMenu(menuBtn.dataset.menu, issue, menuBtn);
    return;
  }
  const open = t.closest('[data-open]');
  if (open) { e.preventDefault(); return openIssue(open.dataset.open); }
  const gotoEl = t.closest('[data-goto]');
  if (gotoEl) return go(gotoEl.dataset.goto);

  const act = t.closest('[data-act]');
  if (act) {
    const a = act.dataset.act;
    if (a === 'new-issue') { e.stopPropagation(); setDrawer(false); return newIssueModal({ status: act.dataset.status }); }
    if (a === 'new-project') { setDrawer(false); return newProjectModal(); }
    if (a === 'edit-project') return newProjectModal(project(act.dataset.id));
    if (a === 'project-status') {
      const p = project(S.route.projectId);
      return openMenu(act, { filterable: false, items: PROJECT_STATUSES.map((s) => ({ id: s.id, label: s.name, checked: p.status === s.id })), onSelect: (it) => mutate('PATCH', `/api/projects/${p.id}`, { status: it.id }) });
    }
    if (a === 'drawer') return setDrawer(!document.body.classList.contains('drawer-open'));
    if (a === 'palette') { setDrawer(false); return openPalette(); }
    if (a === 'settings') { setDrawer(false); return settingsModal(); }
    if (a === 'theme') return toggleTheme();
    if (a === 'close-panel') return closePanel();
    if (a === 'delete-issue') return deleteIssue(S.selectedId);
    if (a === 'add-comment') return addComment();
    if (a === 'delete-comment') { if (confirm('Poistetaanko kommentti?')) await mutate('DELETE', `/api/comments/${act.dataset.id}`); return; }
    if (a === 'copy-link') {
      const i = byId('issues', S.selectedId);
      const text = `${issueKey(i)} ${i.title}`;
      navigator.clipboard?.writeText(text).then(() => toast('Kopioitu: ' + text));
      return;
    }
    if (a === 'new-doc') return newDoc();
    if (a === 'delete-doc') {
      if (!confirm('Poistetaanko dokumentti?')) return;
      await mutate('DELETE', `/api/docs/${act.dataset.id}`);
      return go(`#/p/${project(S.route.projectId).key}/docs`);
    }
  }
  const lay = t.closest('[data-layout]');
  if (lay) { store.set(layoutKey(), lay.dataset.layout); return renderMain(); }
  const dm = t.closest('[data-docmode]');
  if (dm) { document.activeElement?.blur(); store.set('docPreview', dm.dataset.docmode === 'preview'); return renderMain(); }

  const fb = t.closest('[data-filter]');
  if (fb) {
    const kind = fb.dataset.filter;
    const f = S.filter;
    if (t.closest('.x')) { if (kind === 'priority') f.priority = null; if (kind === 'label') f.labelId = null; if (kind === 'project') f.projectId = null; return renderMain(); }
    if (kind === 'priority') return openMenu(fb, { items: [1, 2, 3, 4, 0].map((p) => ({ id: p, label: PRIORITIES[p].name, icon: ICON.priority(p), checked: f.priority === p })), onSelect: (it) => { f.priority = f.priority === it.id ? null : it.id; renderMain(); } });
    if (kind === 'label') return openMenu(fb, { items: S.db.labels.map((l) => ({ id: l.id, label: l.name, icon: `<i style="width:8px;height:8px;border-radius:50%;background:${esc(l.color)};display:inline-block"></i>`, checked: f.labelId === l.id })), onSelect: (it) => { f.labelId = f.labelId === it.id ? null : it.id; renderMain(); } });
    if (kind === 'project') return openMenu(fb, { items: S.db.projects.map((p) => ({ id: p.id, label: p.name, icon: `<span>${esc(p.icon)}</span>`, checked: f.projectId === p.id })), onSelect: (it) => { f.projectId = f.projectId === it.id ? null : it.id; renderMain(); } });
    if (kind === 'sort') return openMenu(fb, { filterable: false, items: SORTS.map((s) => ({ id: s.id, label: s.name, checked: getSort() === s.id })), onSelect: (it) => { store.set('sort', it.id); renderMain(); } });
  }

  const gh = t.closest('[data-group]');
  if (gh) {
    const st = gh.dataset.group;
    S.collapsed.has(st) ? S.collapsed.delete(st) : S.collapsed.add(st);
    store.set('collapsed', [...S.collapsed]);
    return renderMain();
  }

  // klikkaus riviin / korttiin avaa issuen
  const row = t.closest('#content [data-issue]');
  if (row && !t.closest('button, input, a')) return openIssue(row.dataset.issue);
});

// G-sekvenssit
let gPending = 0;
document.addEventListener('keydown', (e) => {
  const tag = e.target.tagName;
  const typing = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || e.target.isContentEditable;
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); return openPalette(); }
  if (typing || activeMenu || modalOpen()) return;
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  const k = e.key;

  if (gPending && Date.now() - gPending < 1200) {
    gPending = 0;
    const map = { a: '#/all', p: '#/projects', b: '#/backlog', i: '#/active' };
    if (map[k.toLowerCase()]) { e.preventDefault(); return go(map[k.toLowerCase()]); }
  }
  if (k === 'g' || k === 'G') { gPending = Date.now(); return; }

  if (k === 'c' || k === 'C') { e.preventDefault(); return newIssueModal(); }
  if (k === '/') { e.preventDefault(); return $('#filter-q')?.focus(); }
  if (k === 'v' || k === 'V') return toggleLayout();
  if (k === 'Escape') {
    if (S.selectedId) return closePanel();
    if (S.focusId) { S.focusId = null; return highlightFocus(); }
    return;
  }
  if (k === 'j' || k === 'k' || k === 'ArrowDown' || k === 'ArrowUp') {
    if (!S.visible.length) return;
    e.preventDefault();
    const cur = S.visible.findIndex((i) => i.id === S.focusId);
    const down = k === 'j' || k === 'ArrowDown';
    const next = cur < 0 ? 0 : Math.max(0, Math.min(S.visible.length - 1, cur + (down ? 1 : -1)));
    S.focusId = S.visible[next].id;
    if (S.selectedId) openIssue(S.focusId); else highlightFocus();
    return;
  }
  if (k === 'Enter' && S.focusId) { e.preventDefault(); return openIssue(S.focusId); }
  const target = S.selectedId || S.focusId;
  if (!target) return;
  if (k === 's' || k === 'S') { e.preventDefault(); return shortcutMenu('status'); }
  if (k === 'p' || k === 'P') { e.preventDefault(); return shortcutMenu('priority'); }
  if (k === 'l' || k === 'L') { e.preventDefault(); return shortcutMenu('labels'); }
  if (/^[1-6]$/.test(k)) { e.preventDefault(); return patchIssue(target, { status: STATUSES[Number(k) - 1].id }); }
  if (k === 'Backspace' || k === 'Delete') { e.preventDefault(); return deleteIssue(target); }
});

// Synkronoi, jos sama data on auki useammassa ikkunassa
window.addEventListener('focus', async () => {
  if (S.editingDesc || document.activeElement?.matches('input, textarea')) return;
  try { await refresh(); render(); } catch {}
});

// ============================================================ käynnistys
(async function boot() {
  const params = new URLSearchParams(location.search);
  if (params.get('code')) {
    const code = params.get('code');
    history.replaceState(null, '', location.pathname + location.hash);
    try { await login(code); } catch (e) { return showLogin(e.message); }
  }
  try {
    await refresh();
  } catch (e) {
    if ($('#login')) return;
    document.body.innerHTML = `<div class="empty"><div class="big">⚠️</div>Palvelimeen ei saada yhteyttä.<div class="small">Käynnistä se komennolla <code>npm start</code></div></div>`;
    return;
  }
  S.route = parseRoute();
  render();
})();
