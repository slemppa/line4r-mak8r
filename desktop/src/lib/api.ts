// Yksi kutsupiste: Tauri-sovelluksessa `invoke("api")`, selaimessa paja-devserverin HTTP-rajapinta.

import type {
  ActivityItem,
  ActivityTarget,
  AppInfo,
  Area,
  AreaOverview,
  Comment,
  CommentKind,
  Cycle,
  CycleSection,
  Doc,
  Issue,
  IssueDetail,
  IssueGroup,
  IssuePatch,
  IssueTab,
  Label,
  NewIssue,
  Project,
  ProjectDetail,
  ProjectPatch,
  ProjectRow,
  ProjectStatus,
  SearchHit,
  ShapingRow,
  SidebarSnapshot,
} from "./types";

export const isTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

async function call<T>(cmd: string, args: Record<string, unknown> = {}): Promise<T> {
  if (isTauri) {
    const { invoke } = await import("@tauri-apps/api/core");
    return invoke<T>("api", { cmd, args });
  }
  const res = await fetch(`/api/${cmd}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(args),
  });
  const body = (await res.json()) as { ok?: T; error?: string };
  if (body.error !== undefined) throw new Error(body.error);
  return body.ok as T;
}

export const api = {
  // Luku
  sidebar: () => call<SidebarSnapshot>("sidebar"),
  issues: (tab: IssueTab, areaId?: string | null) => call<IssueGroup[]>("issues", { tab, areaId }),
  areaOverview: (id: string) => call<AreaOverview>("areaOverview", { id }),
  projectRows: (areaId?: string | null) => call<ProjectRow[]>("projectRows", { areaId }),
  shapingRows: () => call<ShapingRow[]>("shapingRows"),
  cycleSections: () => call<CycleSection[]>("cycleSections"),
  inbox: (days = 30) => call<ActivityItem[]>("inbox", { days }),
  activityFor: (entityType: string, entityId: string, limit = 20) =>
    call<ActivityItem[]>("activityFor", { entityType, entityId, limit }),
  activityTarget: (entityType: string, entityId: string) =>
    call<ActivityTarget>("activityTarget", { entityType, entityId }),
  search: (query: string, limit = 20) => call<SearchHit[]>("search", { query, limit }),
  issueDetail: (id: string) => call<IssueDetail>("issueDetail", { id }),
  issueByIdentifier: (identifier: string) => call<Issue | null>("issueByIdentifier", { identifier }),
  projectDetail: (id: string) => call<ProjectDetail>("projectDetail", { id }),
  doc: (id: string) => call<Doc>("doc", { id }),
  docs: (areaId?: string | null, projectId?: string | null) => call<Doc[]>("docs", { areaId, projectId }),
  labels: () => call<Label[]>("labels"),
  cycles: () => call<Cycle[]>("cycles"),
  projects: (areaId?: string | null) => call<Project[]>("projects", { areaId }),

  // Kirjoitus (tekijä on aina Sami)
  createArea: (a: { name: string; key: string; color: string; icon: string }) => call<Area>("createArea", a),
  updateArea: (id: string, a: Partial<Pick<Area, "name" | "key" | "color" | "icon">>) =>
    call<Area>("updateArea", { id, ...a }),
  archiveArea: (id: string) => call<null>("archiveArea", { id }),
  createProject: (p: {
    areaId: string;
    name: string;
    status?: ProjectStatus;
    appetite?: string | null;
    targetDate?: string | null;
    brief?: string | null;
  }) => call<Project>("createProject", p),
  updateProject: (id: string, patch: ProjectPatch) => call<Project>("updateProject", { id, patch }),
  saveBrief: (projectId: string, markdown: string) => call<Project>("saveBrief", { projectId, markdown }),
  archiveProject: (id: string) => call<null>("archiveProject", { id }),
  createIssue: (issue: NewIssue) => call<Issue>("createIssue", { issue }),
  updateIssue: (id: string, patch: IssuePatch) => call<Issue>("updateIssue", { id, patch }),
  archiveIssue: (id: string) => call<null>("archiveIssue", { id }),
  restoreIssue: (id: string) => call<Issue>("restoreIssue", { id }),
  addComment: (c: { issueId?: string; projectId?: string; body: string; kind?: CommentKind }) =>
    call<Comment>("addComment", c),
  createLabel: (name: string, color: string) => call<Label>("createLabel", { name, color }),
  createCycle: (name: string, startsOn: string, endsOn: string) =>
    call<Cycle>("createCycle", { name, startsOn, endsOn }),
  saveDoc: (d: { id?: string; areaId?: string | null; projectId?: string | null; title: string; body: string }) =>
    call<Doc>("saveDoc", d),
  archiveDoc: (id: string) => call<null>("archiveDoc", { id }),
  markInboxRead: () => call<null>("markInboxRead"),

  info: async (): Promise<AppInfo | null> => {
    if (!isTauri) return null;
    const { invoke } = await import("@tauri-apps/api/core");
    return invoke<AppInfo>("info");
  },
};

/** Kutsuu `onChange`, kun tietokanta muuttuu (myös toisen prosessin, kuten paja-mcp:n, kirjoituksista). */
export function subscribeChanges(onChange: () => void): () => void {
  if (isTauri) {
    let unlisten: (() => void) | undefined;
    let cancelled = false;
    import("@tauri-apps/api/event").then(({ listen }) =>
      listen("paja://changed", () => onChange()).then((u) => {
        if (cancelled) u();
        else unlisten = u;
      }),
    );
    return () => {
      cancelled = true;
      unlisten?.();
    };
  }
  let last: number | null = null;
  const timer = window.setInterval(async () => {
    try {
      const res = await fetch("/api/revision");
      const { ok } = (await res.json()) as { ok: number };
      if (last !== null && ok !== last) onChange();
      last = ok;
    } catch {
      /* palvelin ei ole käynnissä */
    }
  }, 1000);
  return () => window.clearInterval(timer);
}
