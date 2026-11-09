#!/usr/bin/env node
// Line4r MCP -palvelin: antaa Clauden (Claude Desktop / Claude Code) lukea ja
// muokata Line4rin projekteja, issueita ja dokumentteja.
//
// Kulkee stdio-yhteydellä (JSON-RPC 2.0, rivi per viesti) eikä tarvitse
// riippuvuuksia. Puhuu paikalliselle Line4r-palvelimelle (http://localhost:4747)
// ja käynnistää sen tarvittaessa itse.
//
// Tärkeää: stdout on varattu MCP-viesteille – lokit vain stderriin.

'use strict';
const { spawn } = require('child_process');
const path = require('path');
const readline = require('readline');

const PORT = Number(process.env.LINE4R_PORT || 4747);
const BASE = process.env.LINE4R_URL || `http://127.0.0.1:${PORT}`;
const log = (...a) => process.stderr.write('[line4r-mcp] ' + a.join(' ') + '\n');

// ------------------------------------------------------------ API-asiakas

let serverStarting = null;
async function ensureServer() {
  try {
    const r = await fetch(BASE + '/api/health');
    if (r.ok) return;
  } catch {}
  if (process.env.LINE4R_URL) throw new Error(`Line4r ei vastaa osoitteessa ${BASE}`);
  if (!serverStarting) {
    serverStarting = (async () => {
      log('Line4r-palvelin ei ole käynnissä – käynnistetään');
      const child = spawn(process.execPath, [path.join(__dirname, 'server.js')], {
        detached: true, stdio: 'ignore', env: { ...process.env, LINE4R_PORT: String(PORT) },
      });
      child.unref();
      for (let i = 0; i < 50; i++) {
        await new Promise((r) => setTimeout(r, 100));
        try { if ((await fetch(BASE + '/api/health')).ok) return; } catch {}
      }
      throw new Error('Line4r-palvelinta ei saatu käyntiin');
    })().finally(() => { serverStarting = null; });
  }
  await serverStarting;
}

async function api(method, url, body) {
  await ensureServer();
  const res = await fetch(BASE + url, {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const json = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(json.error || `HTTP ${res.status}`);
  return json;
}
const state = () => api('GET', '/api/state');

// ------------------------------------------------------------ apufunktiot

const STATUSES = {
  backlog: ['backlog'],
  todo: ['todo', 'tehtävä', 'tehtava', 'to do'],
  in_progress: ['in_progress', 'in progress', 'työn alla', 'tyon alla', 'doing', 'started'],
  in_review: ['in_review', 'in review', 'tarkistuksessa', 'review'],
  done: ['done', 'valmis', 'completed', 'tehty'],
  canceled: ['canceled', 'cancelled', 'peruttu'],
};
const STATUS_FI = { backlog: 'Backlog', todo: 'Tehtävä', in_progress: 'Työn alla', in_review: 'Tarkistuksessa', done: 'Valmis', canceled: 'Peruttu' };
const PRIORITY_FI = ['Ei prioriteettia', 'Kiireellinen', 'Korkea', 'Keskitaso', 'Matala'];
const PRIORITY_IN = {
  0: ['0', 'none', 'no priority', 'ei', 'ei prioriteettia'],
  1: ['1', 'urgent', 'kiireellinen'],
  2: ['2', 'high', 'korkea'],
  3: ['3', 'medium', 'keskitaso', 'normal'],
  4: ['4', 'low', 'matala'],
};

class UserError extends Error {}

function toStatus(v) {
  if (v == null) return undefined;
  const s = String(v).trim().toLowerCase();
  for (const [id, names] of Object.entries(STATUSES)) if (names.includes(s)) return id;
  throw new UserError(`Tuntematon tila "${v}". Sallitut: ${Object.keys(STATUSES).join(', ')}`);
}
function toPriority(v) {
  if (v == null) return undefined;
  const s = String(v).trim().toLowerCase();
  for (const [id, names] of Object.entries(PRIORITY_IN)) if (names.includes(s)) return Number(id);
  throw new UserError(`Tuntematon prioriteetti "${v}". Sallitut: urgent, high, medium, low, none (tai 0–4)`);
}
function findProject(db, ref) {
  const r = String(ref || '').trim().toLowerCase();
  const p = db.projects.find((x) => x.key.toLowerCase() === r || x.id === ref)
    || db.projects.find((x) => x.name.toLowerCase() === r)
    || db.projects.find((x) => x.name.toLowerCase().includes(r));
  if (!p) throw new UserError(`Projektia "${ref}" ei löytynyt. Projektit: ${db.projects.map((x) => `${x.name} (${x.key})`).join(', ')}`);
  return p;
}
const keyOf = (db, i) => `${db.projects.find((p) => p.id === i.projectId)?.key || '?'}-${i.number}`;
function findIssue(db, ref) {
  const r = String(ref || '').trim().toUpperCase();
  const m = r.match(/^([A-Z0-9]+)-(\d+)$/);
  const issue = m
    ? db.issues.find((i) => keyOf(db, i) === `${m[1]}-${m[2]}`)
    : db.issues.find((i) => i.id === ref);
  if (!issue) throw new UserError(`Issueta "${ref}" ei löytynyt (käytä tunnusta kuten YT-12)`);
  return issue;
}
function labelIds(db, names) {
  return (names || []).map((n) => {
    const l = db.labels.find((x) => x.name.toLowerCase() === String(n).trim().toLowerCase() || x.id === n);
    if (!l) throw new UserError(`Tunnistetta "${n}" ei ole. Olemassa: ${db.labels.map((x) => x.name).join(', ')} (luo uusi työkalulla create_label)`);
    return l.id;
  });
}
function findDoc(db, ref) {
  const d = db.docs.find((x) => x.id === ref) || db.docs.find((x) => x.title.toLowerCase() === String(ref).toLowerCase());
  if (!d) throw new UserError(`Dokumenttia "${ref}" ei löytynyt`);
  return d;
}

function issueSummary(db, i) {
  const p = db.projects.find((x) => x.id === i.projectId);
  const labels = i.labelIds.map((id) => db.labels.find((l) => l.id === id)?.name).filter(Boolean);
  return {
    key: keyOf(db, i), title: i.title, project: p?.name, status: i.status, priority: PRIORITY_FI[i.priority],
    labels, dueDate: i.dueDate || undefined, estimate: i.estimate ?? undefined,
    parent: i.parentId ? keyOf(db, db.issues.find((x) => x.id === i.parentId) || {}) : undefined,
    updatedAt: i.updatedAt,
  };
}
function issueDetail(db, i) {
  const subs = db.issues.filter((x) => x.parentId === i.id).map((x) => ({ key: keyOf(db, x), title: x.title, status: x.status }));
  return {
    ...issueSummary(db, i),
    description: i.description,
    createdAt: i.createdAt,
    completedAt: i.completedAt || undefined,
    subIssues: subs,
    comments: db.comments.filter((c) => c.issueId === i.id).map((c) => ({ id: c.id, body: c.body, createdAt: c.createdAt })),
    activity: db.activity.filter((a) => a.issueId === i.id).map((a) => `${a.createdAt.slice(0, 16).replace('T', ' ')} ${a.text}`),
  };
}

// ------------------------------------------------------------ työkalut

const str = (description) => ({ type: 'string', description });
const statusProp = { type: 'string', description: 'backlog | todo | in_progress | in_review | done | canceled (suomeksi myös: Tehtävä, Työn alla, Tarkistuksessa, Valmis, Peruttu)' };
const priorityProp = { type: 'string', description: 'urgent | high | medium | low | none (tai 1–4, 0 = ei prioriteettia)' };

const TOOLS = [
  {
    name: 'list_projects',
    description: 'Listaa Line4rin projektit ja niiden issue-määrät tiloittain.',
    inputSchema: { type: 'object', properties: {} },
    annotations: { readOnlyHint: true },
    async run() {
      const db = await state();
      return db.projects.sort((a, b) => (a.order ?? 0) - (b.order ?? 0)).map((p) => {
        const issues = db.issues.filter((i) => i.projectId === p.id);
        const by = Object.fromEntries(Object.keys(STATUSES).map((s) => [s, issues.filter((i) => i.status === s).length]));
        return { key: p.key, name: p.name, icon: p.icon, status: p.status, description: p.description || undefined, targetDate: p.targetDate || undefined, issues: by, docs: db.docs.filter((d) => d.projectId === p.id).length };
      });
    },
  },
  {
    name: 'list_issues',
    description: 'Hae issueita. Kaikki suodattimet ovat valinnaisia. Oletuksena palautetaan avoimet (ei valmiit/perutut) issuet.',
    inputSchema: {
      type: 'object',
      properties: {
        project: str('Projektin tunnus tai nimi, esim. "YT" tai "YouTube"'),
        status: { type: 'array', items: statusProp, description: 'Yksi tai useampi tila' },
        priority: priorityProp,
        label: str('Tunnisteen nimi'),
        query: str('Hakusana otsikosta tai kuvauksesta'),
        include_closed: { type: 'boolean', description: 'Ota mukaan myös valmiit ja perutut' },
        limit: { type: 'number', description: 'Enimmäismäärä (oletus 50)' },
      },
    },
    annotations: { readOnlyHint: true },
    async run(a) {
      const db = await state();
      let list = db.issues;
      if (a.project) { const p = findProject(db, a.project); list = list.filter((i) => i.projectId === p.id); }
      if (a.status?.length) { const st = [].concat(a.status).map(toStatus); list = list.filter((i) => st.includes(i.status)); }
      else if (!a.include_closed) list = list.filter((i) => !['done', 'canceled'].includes(i.status));
      if (a.priority != null) { const pr = toPriority(a.priority); list = list.filter((i) => i.priority === pr); }
      if (a.label) { const [lid] = labelIds(db, [a.label]); list = list.filter((i) => i.labelIds.includes(lid)); }
      if (a.query) { const q = a.query.toLowerCase(); list = list.filter((i) => i.title.toLowerCase().includes(q) || i.description.toLowerCase().includes(q)); }
      const order = { 1: 0, 2: 1, 3: 2, 4: 3, 0: 4 };
      list = [...list].sort((x, y) => order[x.priority] - order[y.priority] || y.updatedAt.localeCompare(x.updatedAt));
      const limit = Math.max(1, Math.min(500, Number(a.limit) || 50));
      return { total: list.length, issues: list.slice(0, limit).map((i) => issueSummary(db, i)) };
    },
  },
  {
    name: 'get_issue',
    description: 'Hae yhden issuen kaikki tiedot: kuvaus, alaissuet, kommentit ja historia.',
    inputSchema: { type: 'object', properties: { issue: str('Issuen tunnus, esim. "YT-12"') }, required: ['issue'] },
    annotations: { readOnlyHint: true },
    async run(a) { const db = await state(); return issueDetail(db, findIssue(db, a.issue)); },
  },
  {
    name: 'create_issue',
    description: 'Luo uusi issue projektiin. Kuvaus on markdownia (tehtävälistat "- [ ]" toimivat).',
    inputSchema: {
      type: 'object',
      properties: {
        project: str('Projektin tunnus tai nimi'),
        title: str('Otsikko'),
        description: str('Kuvaus (markdown)'),
        status: statusProp,
        priority: priorityProp,
        labels: { type: 'array', items: { type: 'string' }, description: 'Tunnisteiden nimet' },
        due_date: str('Eräpäivä muodossa YYYY-MM-DD'),
        estimate: { type: 'number', description: 'Arvio (pisteet tai tunnit)' },
        parent: str('Yläissuen tunnus, jos tämä on alaissue'),
      },
      required: ['project', 'title'],
    },
    async run(a) {
      const db = await state();
      const p = findProject(db, a.project);
      const parent = a.parent ? findIssue(db, a.parent) : null;
      const created = await api('POST', '/api/issues', {
        projectId: p.id, title: a.title, description: a.description || '',
        status: toStatus(a.status) || 'todo', priority: toPriority(a.priority) ?? 0,
        labelIds: labelIds(db, a.labels), dueDate: a.due_date || null, estimate: a.estimate ?? null,
        parentId: parent?.id || null,
      });
      return { created: `${p.key}-${created.number}`, title: created.title };
    },
  },
  {
    name: 'update_issue',
    description: 'Muokkaa issueta. Anna vain muutettavat kentät. Tunnisteet: "labels" korvaa kaikki, "add_labels"/"remove_labels" lisää tai poistaa.',
    inputSchema: {
      type: 'object',
      properties: {
        issue: str('Issuen tunnus, esim. "YT-12"'),
        title: str('Uusi otsikko'),
        description: str('Uusi kuvaus kokonaisuudessaan (markdown)'),
        append_description: str('Teksti, joka lisätään nykyisen kuvauksen loppuun'),
        status: statusProp,
        priority: priorityProp,
        labels: { type: 'array', items: { type: 'string' } },
        add_labels: { type: 'array', items: { type: 'string' } },
        remove_labels: { type: 'array', items: { type: 'string' } },
        due_date: { type: ['string', 'null'], description: 'YYYY-MM-DD tai null poistaa' },
        estimate: { type: ['number', 'null'] },
        project: str('Siirrä toiseen projektiin (tunnus vaihtuu)'),
        parent: { type: ['string', 'null'], description: 'Yläissuen tunnus tai null poistaa' },
      },
      required: ['issue'],
    },
    async run(a) {
      const db = await state();
      const i = findIssue(db, a.issue);
      const patch = {};
      if (a.title != null) patch.title = a.title;
      if (a.description != null) patch.description = a.description;
      if (a.append_description) patch.description = ((patch.description ?? i.description).trimEnd() + '\n\n' + a.append_description).trim();
      if (a.status != null) patch.status = toStatus(a.status);
      if (a.priority != null) patch.priority = toPriority(a.priority);
      let labels = i.labelIds;
      if (a.labels) labels = labelIds(db, a.labels);
      if (a.add_labels) labels = [...new Set([...labels, ...labelIds(db, a.add_labels)])];
      if (a.remove_labels) { const rm = labelIds(db, a.remove_labels); labels = labels.filter((x) => !rm.includes(x)); }
      if (a.labels || a.add_labels || a.remove_labels) patch.labelIds = labels;
      if ('due_date' in a) patch.dueDate = a.due_date || null;
      if ('estimate' in a) patch.estimate = a.estimate;
      if (a.project) patch.projectId = findProject(db, a.project).id;
      if ('parent' in a) patch.parentId = a.parent ? findIssue(db, a.parent).id : null;
      if (!Object.keys(patch).length) throw new UserError('Ei muutettavia kenttiä');
      await api('PATCH', `/api/issues/${i.id}`, patch);
      const db2 = await state();
      return issueSummary(db2, db2.issues.find((x) => x.id === i.id));
    },
  },
  {
    name: 'add_comment',
    description: 'Lisää kommentti issueen (markdown).',
    inputSchema: { type: 'object', properties: { issue: str('Issuen tunnus'), body: str('Kommentti') }, required: ['issue', 'body'] },
    async run(a) {
      const db = await state();
      const i = findIssue(db, a.issue);
      await api('POST', `/api/issues/${i.id}/comments`, { body: a.body });
      return { ok: true, issue: keyOf(db, i) };
    },
  },
  {
    name: 'delete_issue',
    description: 'Poista issue pysyvästi (myös sen alaissuet ja kommentit). Varmista käyttäjältä ennen käyttöä.',
    inputSchema: { type: 'object', properties: { issue: str('Issuen tunnus') }, required: ['issue'] },
    annotations: { destructiveHint: true },
    async run(a) {
      const db = await state();
      const i = findIssue(db, a.issue);
      await api('DELETE', `/api/issues/${i.id}`);
      return { deleted: keyOf(db, i), title: i.title };
    },
  },
  {
    name: 'create_project',
    description: 'Luo uusi projekti.',
    inputSchema: {
      type: 'object',
      properties: {
        name: str('Nimi'),
        key: str('Lyhyt tunnus (2–6 isoa kirjainta), esim. "POD". Oletuksena nimen alusta.'),
        icon: str('Emoji'),
        description: str('Kuvaus (markdown)'),
      },
      required: ['name'],
    },
    async run(a) {
      const p = await api('POST', '/api/projects', { name: a.name, key: a.key, icon: a.icon, description: a.description });
      return { key: p.key, name: p.name };
    },
  },
  {
    name: 'update_project',
    description: 'Muokkaa projektin nimeä, kuvausta, ikonia, tilaa tai tavoitepäivää.',
    inputSchema: {
      type: 'object',
      properties: {
        project: str('Projektin tunnus tai nimi'),
        name: str('Uusi nimi'), description: str('Uusi kuvaus (markdown)'), icon: str('Emoji'),
        status: { type: 'string', description: 'planned | active | paused | completed' },
        target_date: { type: ['string', 'null'], description: 'YYYY-MM-DD' },
      },
      required: ['project'],
    },
    async run(a) {
      const db = await state();
      const p = findProject(db, a.project);
      const patch = {};
      for (const [k, v] of [['name', a.name], ['description', a.description], ['icon', a.icon], ['status', a.status]]) if (v != null) patch[k] = v;
      if ('target_date' in a) patch.targetDate = a.target_date || null;
      const r = await api('PATCH', `/api/projects/${p.id}`, patch);
      return { key: r.key, name: r.name, status: r.status };
    },
  },
  {
    name: 'list_labels',
    description: 'Listaa käytettävissä olevat tunnisteet.',
    inputSchema: { type: 'object', properties: {} },
    annotations: { readOnlyHint: true },
    async run() { const db = await state(); return db.labels.map((l) => l.name); },
  },
  {
    name: 'create_label',
    description: 'Luo uusi tunniste.',
    inputSchema: { type: 'object', properties: { name: str('Nimi'), color: str('Väri hex-muodossa, esim. #3b82f6') }, required: ['name'] },
    async run(a) { const l = await api('POST', '/api/labels', { name: a.name, color: a.color }); return { name: l.name }; },
  },
  {
    name: 'list_docs',
    description: 'Listaa projektin dokumentit (muistiinpanot, käsikirjoitukset ym.).',
    inputSchema: { type: 'object', properties: { project: str('Projektin tunnus tai nimi (valinnainen)') } },
    annotations: { readOnlyHint: true },
    async run(a) {
      const db = await state();
      const pid = a.project ? findProject(db, a.project).id : null;
      return db.docs.filter((d) => !pid || d.projectId === pid).map((d) => ({
        id: d.id, title: d.title || 'Nimetön', project: db.projects.find((p) => p.id === d.projectId)?.name, updatedAt: d.updatedAt, length: d.body.length,
      }));
    },
  },
  {
    name: 'get_doc',
    description: 'Lue dokumentin sisältö.',
    inputSchema: { type: 'object', properties: { doc: str('Dokumentin id tai otsikko') }, required: ['doc'] },
    annotations: { readOnlyHint: true },
    async run(a) { const db = await state(); const d = findDoc(db, a.doc); return { id: d.id, title: d.title, body: d.body, updatedAt: d.updatedAt }; },
  },
  {
    name: 'save_doc',
    description: 'Luo uusi dokumentti (anna project) tai päivitä olemassa olevaa (anna doc). Sisältö on markdownia.',
    inputSchema: {
      type: 'object',
      properties: {
        doc: str('Päivitettävän dokumentin id tai otsikko'),
        project: str('Projekti, johon uusi dokumentti luodaan'),
        title: str('Otsikko'),
        body: str('Koko sisältö (korvaa vanhan)'),
        append: str('Teksti, joka lisätään loppuun'),
      },
    },
    async run(a) {
      const db = await state();
      if (a.doc) {
        const d = findDoc(db, a.doc);
        const patch = {};
        if (a.title != null) patch.title = a.title;
        if (a.body != null) patch.body = a.body;
        if (a.append) patch.body = ((patch.body ?? d.body).trimEnd() + '\n\n' + a.append).trim();
        await api('PATCH', `/api/docs/${d.id}`, patch);
        return { updated: d.id };
      }
      if (!a.project) throw new UserError('Anna joko "doc" (päivitys) tai "project" (uusi dokumentti)');
      const p = findProject(db, a.project);
      const d = await api('POST', '/api/docs', { projectId: p.id, title: a.title || '', body: a.body || a.append || '' });
      return { created: d.id, project: p.name };
    },
  },
];

// ------------------------------------------------------------ MCP (JSON-RPC stdio)

const SUPPORTED = ['2025-06-18', '2025-03-26', '2024-11-05'];
const send = (msg) => process.stdout.write(JSON.stringify(msg) + '\n');

async function handle(msg) {
  const { id, method, params } = msg;
  const reply = (result) => id !== undefined && send({ jsonrpc: '2.0', id, result });
  const fail = (code, message) => id !== undefined && send({ jsonrpc: '2.0', id, error: { code, message } });

  switch (method) {
    case 'initialize': {
      const v = SUPPORTED.includes(params?.protocolVersion) ? params.protocolVersion : SUPPORTED[0];
      return reply({
        protocolVersion: v,
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: 'line4r', version: '1.0.0' },
        instructions: 'Line4r on käyttäjän paikallinen projekti- ja issue-hallinta (kuten Linear). Issueihin viitataan tunnuksilla kuten "YT-12". Hae ensin list_projects, jos et tunne projekteja. Vastaa käyttäjälle suomeksi, jos hän kirjoittaa suomeksi.',
      });
    }
    case 'ping': return reply({});
    case 'tools/list':
      return reply({ tools: TOOLS.map(({ name, description, inputSchema, annotations }) => ({ name, description, inputSchema, ...(annotations ? { annotations } : {}) })) });
    case 'tools/call': {
      const tool = TOOLS.find((t) => t.name === params?.name);
      if (!tool) return fail(-32602, `Tuntematon työkalu: ${params?.name}`);
      try {
        const result = await tool.run(params.arguments || {});
        return reply({ content: [{ type: 'text', text: JSON.stringify(result, null, 2) }] });
      } catch (e) {
        if (!(e instanceof UserError)) log('virhe:', e.stack || e.message);
        return reply({ content: [{ type: 'text', text: 'Virhe: ' + e.message }], isError: true });
      }
    }
    default:
      if (method?.startsWith('notifications/')) return; // esim. notifications/initialized
      return fail(-32601, `Tuntematon metodi: ${method}`);
  }
}

const pending = new Set();
const rl = readline.createInterface({ input: process.stdin });
rl.on('line', (line) => {
  if (!line.trim()) return;
  let msg;
  try { msg = JSON.parse(line); } catch { return send({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } }); }
  for (const m of [].concat(msg)) {
    const job = handle(m).catch((e) => log(e.stack)).finally(() => pending.delete(job));
    pending.add(job);
  }
});
rl.on('close', async () => { await Promise.all(pending); process.exit(0); });
log(`valmis (${BASE})`);
