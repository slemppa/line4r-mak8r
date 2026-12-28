// Yksi kutsupiste: Tauri-sovelluksessa `invoke("api")`, selaimessa HTTP (paja-server tai kehityksessä paja-devserver).

import * as web from "./web";
import type {
  ActivityItem,
  ActivityTarget,
  AppInfo,
  Area,
  AreaOverview,
  Comment,
  ConnectionStatus,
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
  return web.request<T>("POST", `/api/${cmd}`, args);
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

  // Kirjoitus (tekijä on aina käyttäjä)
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

async function invokeApp<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  const { invoke } = await import("@tauri-apps/api/core");
  return invoke<T>(cmd, args);
}

/** Palvelimen asetukset. Vain Tauri-sovelluksessa; avain kulkee vain sovellukseen päin. */
export const connection = {
  status: () => invokeApp<ConnectionStatus>("connection_status"),
  test: (url: string, key: string) => invokeApp<null>("connection_test", { url, key }),
  useServer: (url: string, key: string) => invokeApp<ConnectionStatus>("connection_use_server", { url, key }),
  useLocal: () => invokeApp<ConnectionStatus>("connection_use_local"),
};

/** Selaimen istunto. Avain lähetetään vain kirjautuessa eikä jää selaimen muistiin. */
export const session = {
  signIn: (key: string) => web.request<null>("POST", "/session", { key }),
  signOut: () => web.request<null>("DELETE", "/session"),
};

export const errorText = (e: unknown): string => (e instanceof Error ? e.message : String(e));

/** Palvelin ei vastannut tai ei hyväksynyt avainta (ks. `paja_remote::OFFLINE`). */
export const isOffline = (message: string): boolean => message.startsWith("Not connected: ");

/** Kertoo yhteyden tilan heti ja aina, kun se muuttuu. */
export function subscribeConnection(onStatus: (status: ConnectionStatus) => void): () => void {
  if (!isTauri) return web.onStatus(onStatus);
  let cancelled = false;
  let unlisten: (() => void) | undefined;
  void import("@tauri-apps/api/event").then(async ({ listen }) => {
    const stop = await listen<ConnectionStatus>("paja://connection", (e) => onStatus(e.payload));
    if (cancelled) return stop();
    unlisten = stop;
    const status = await connection.status();
    if (!cancelled) onStatus(status);
  });
  return () => {
    cancelled = true;
    unlisten?.();
  };
}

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
  return web.onChange(onChange);
}

/** Kutsuu `onSession(false)`, kun palvelin ei enää tunne istuntoa, ja `true`, kun se taas tuntee. */
export const subscribeSession = (onSession: (signedIn: boolean) => void): (() => void) =>
  isTauri ? () => undefined : web.onSession(onSession);
