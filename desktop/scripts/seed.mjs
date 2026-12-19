// Täyttää kehityspalvelimen tietokannan esimerkkidatalla kuvakaappauksia ja kokeilua varten.
// Käyttö: PAJA_DB=/tmp/demo.sqlite cargo run -p paja-api --features devserver --bin paja-devserver
//         node scripts/seed.mjs
const base = process.env.PAJA_API ?? "http://127.0.0.1:1421/api";
async function c(cmd, args = {}) {
  const r = await fetch(`${base}/${cmd}`, { method: "POST", body: JSON.stringify(args) });
  const j = await r.json();
  if (j.error) throw new Error(`${cmd}: ${j.error}`);
  return j.ok;
}
const day = (offset) => {
  const d = new Date();
  d.setDate(d.getDate() + offset);
  return d.toISOString().slice(0, 10);
};
const issue = (areaId, title, o = {}) =>
  c("createIssue", {
    issue: {
      areaId, title, description: o.description ?? "", status: o.status ?? "todo", priority: o.priority ?? 0,
      projectId: o.projectId ?? null, cycleId: o.cycleId ?? null, parentId: o.parentId ?? null,
      labelIds: o.labelIds ?? [], dueDate: o.dueDate ?? null,
    },
  });

const paja = await c("createArea", { name: "Paja", key: "PAJA", color: "#5e6ad2", icon: "hammer" });
const sisu = await c("createArea", { name: "Sisu", key: "SISU", color: "#4cb782", icon: "pawprint" });
const studio = await c("createArea", { name: "Studio", key: "STU", color: "#ec4899", icon: "film" });

const bug = await c("createLabel", { name: "Bug", color: "#ef4444" });
const feat = await c("createLabel", { name: "Feature", color: "#8b5cf6" });
const design = await c("createLabel", { name: "Design", color: "#f59e0b" });

const cycle = await c("createCycle", { name: "Cycle 14", startsOn: day(-4), endsOn: day(9) });
await c("createCycle", { name: "Cycle 15", startsOn: day(10), endsOn: day(23) });

const win = await c("createProject", { areaId: paja.id, name: "Windows release", status: "inProgress", appetite: "3 weeks", targetDate: day(18) });
await c("saveBrief", { projectId: win.id, markdown: `## Problem
Paja only runs on macOS. Half of the people who asked for it use Windows, and Claude Desktop on Windows has no project memory.

## Appetite
Three weeks. If the UI isn't shippable by then, ship the MCP server alone.

## Scope
- Rust core shared by the app and \`paja-mcp\`
- Tauri 2 shell with Mica on Windows and vibrancy on macOS
- Installer (MSI + DMG) built in CI

## Out of scope
Sync between machines.

## Done when
A Windows user can install Paja, open it, and let Claude read their issues through MCP.

## Dependencies

## Open questions
- Do we sign the MSI from day one?` });
const shape = await c("createProject", { areaId: paja.id, name: "Weekly review", status: "shaping", appetite: "1 week" });
await c("saveBrief", { projectId: shape.id, markdown: `## Problem
Nothing nudges us to look back at the week.

## Appetite
One week.

## Scope
A generated summary doc every Friday.` });
const walk = await c("createProject", { areaId: sisu.id, name: "Morning walk routine", status: "shaped", appetite: "2 weeks", targetDate: day(30) });
await c("saveBrief", { projectId: walk.id, markdown: "## Problem\nWalks are irregular.\n\n## Appetite\nTwo weeks.\n\n## Scope\nRoute, time, gear.\n\n## Out of scope\nTraining.\n\n## Done when\nTen walks logged.\n\n## Dependencies\nNone.\n\n## Open questions\nWinter route?" });
const trailer = await c("createProject", { areaId: studio.id, name: "Short film trailer", status: "inProgress", appetite: "6 weeks", targetDate: day(40) });
await c("createProject", { areaId: studio.id, name: "Color grading LUTs", status: "backlog" });

const i1 = await issue(paja.id, "Port PajaCore to Rust", { status: "done", priority: 2, projectId: win.id, cycleId: cycle.id, labelIds: [feat.id] });
const i2 = await issue(paja.id, "Tauri shell with native window chrome", { status: "inProgress", priority: 1, projectId: win.id, cycleId: cycle.id, labelIds: [feat.id, design.id], dueDate: day(2),
  description: "Use **Mica** on Windows 11 and sidebar vibrancy on macOS.\n\n- [x] Transparent window\n- [ ] Overlay title bar on macOS\n- [ ] Custom caption buttons on Windows" });
await issue(paja.id, "Overlay title bar on macOS", { status: "inReview", priority: 3, parentId: i2.id, projectId: win.id });
await issue(paja.id, "Caption buttons on Windows", { status: "todo", priority: 3, parentId: i2.id, projectId: win.id });
await issue(paja.id, "Bundle paja-mcp as a sidecar", { status: "todo", priority: 2, projectId: win.id, cycleId: cycle.id });
await issue(paja.id, "Inbox doesn't refresh after MCP writes", { status: "inReview", priority: 1, labelIds: [bug.id], cycleId: cycle.id });
await issue(paja.id, "Sign the MSI installer", { status: "backlog", priority: 4, projectId: win.id });
await issue(paja.id, "Command palette: recent items", { status: "backlog", priority: 0, labelIds: [feat.id] });
await issue(paja.id, "Keyboard shortcut cheat sheet", { status: "todo", priority: 4, labelIds: [design.id], dueDate: day(-1) });
await issue(sisu.id, "Pick a winter route", { status: "todo", priority: 3, projectId: walk.id });
await issue(sisu.id, "Buy reflective vest", { status: "done", priority: 4, projectId: walk.id });
await issue(studio.id, "Storyboard the opening shot", { status: "inProgress", priority: 2, projectId: trailer.id, labelIds: [design.id], dueDate: day(5) });
await issue(studio.id, "Record temp voiceover", { status: "todo", priority: 3, projectId: trailer.id });
await issue(studio.id, "License the music track", { status: "canceled", priority: 0, projectId: trailer.id });

await c("addComment", { issueId: i2.id, body: "Mica looks great on Windows 11. On Windows 10 we fall back to an opaque background.", kind: "note" });
await c("addComment", { projectId: win.id, body: "Ship the MCP server first; the UI follows in the same release train.", kind: "decision" });
await c("addComment", { issueId: i1.id, body: "All 23 store tests pass on the Rust core. Schema is unchanged, so existing databases open as-is.", kind: "progress" });
await c("saveDoc", { areaId: paja.id, projectId: win.id, title: "MCP setup on Windows", body: "# MCP setup\n\nAdd this to `claude_desktop_config.json`:\n\n```json\n{ \"mcpServers\": { \"paja\": { \"command\": \"paja-mcp.exe\" } } }\n```" });
await c("saveDoc", { areaId: paja.id, title: "Design principles", body: "1. Keyboard first.\n2. Calm by default.\n3. Claude is a teammate, not a feature." });
console.log("Seeded.");
