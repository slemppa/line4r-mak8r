// Rust-mallien JSON-muodot (paja-core, serde camelCase).

export type Actor = "sami" | "claude";
export type ProjectStatus = "backlog" | "shaping" | "shaped" | "inProgress" | "done" | "canceled";
export type IssueStatus = "backlog" | "todo" | "inProgress" | "inReview" | "done" | "canceled";
export type CommentKind = "note" | "decision" | "progress";
/** 0 = ei prioriteettia, 1 = urgent … 4 = low. */
export type Priority = 0 | 1 | 2 | 3 | 4;
export type IssueTab = "active" | "backlog" | "all";

export interface Area {
  id: string;
  key: string;
  name: string;
  color: string;
  icon: string;
  sortOrder: number;
  issueCounter: number;
  createdAt: string;
  updatedAt: string;
  archivedAt: string | null;
}

export interface Project {
  id: string;
  areaId: string;
  name: string;
  status: ProjectStatus;
  appetite: string | null;
  targetDate: string | null;
  brief: string;
  sortOrder: number;
  createdAt: string;
  updatedAt: string;
  archivedAt: string | null;
}

export interface Issue {
  id: string;
  areaId: string;
  areaKey: string;
  number: number;
  identifier: string;
  title: string;
  description: string;
  status: IssueStatus;
  priority: Priority;
  projectId: string | null;
  cycleId: string | null;
  parentId: string | null;
  labelIds: string[];
  dueDate: string | null;
  sortOrder: number;
  createdAt: string;
  updatedAt: string;
  completedAt: string | null;
  archivedAt: string | null;
}

export interface Comment {
  id: string;
  issueId: string | null;
  projectId: string | null;
  body: string;
  kind: CommentKind;
  author: Actor;
  createdAt: string;
  updatedAt: string;
  archivedAt: string | null;
}

export interface Label {
  id: string;
  name: string;
  color: string;
  createdAt: string;
}

export interface Cycle {
  id: string;
  name: string;
  startsOn: string;
  endsOn: string;
  createdAt: string;
}

export interface Doc {
  id: string;
  areaId: string | null;
  projectId: string | null;
  title: string;
  body: string;
  createdAt: string;
  updatedAt: string;
  archivedAt: string | null;
}

export interface IssueNode {
  issue: Issue;
  areaKey: string;
  projectName: string | null;
  cycleName: string | null;
  labels: Label[];
  children: IssueNode[];
}

export interface IssueGroup {
  status: IssueStatus;
  issues: IssueNode[];
}

export interface ProjectRow {
  project: Project;
  areaName: string;
  areaKey: string;
  done: number;
  total: number;
}

export interface ShapingRow {
  project: Project;
  areaName: string;
  readiness: { filled: number; total: number };
}

export interface ActivityItem {
  id: string;
  actor: Actor;
  entityType: string;
  entityId: string;
  summary: string;
  displaySummary: string;
  createdAt: string;
  readAt: string | null;
}

export interface SearchHit {
  kind: "issue" | "project";
  id: string;
  title: string;
  subtitle: string;
}

export interface AreaOverview {
  area: Area;
  activeProjects: ProjectRow[];
  activeIssues: IssueNode[];
  recentDecisions: Comment[];
}

export interface SidebarSnapshot {
  areas: Area[];
  unreadInbox: number;
  myIssuesCount: number;
  shapingCount: number;
  currentCycle: Cycle | null;
}

export interface CycleSection {
  cycle: Cycle;
  isCurrent: boolean;
  groups: IssueGroup[];
  done: number;
  total: number;
}

export interface ProjectDetail {
  project: Project;
  area: Area;
  issueGroups: IssueGroup[];
  done: number;
  total: number;
  decisions: Comment[];
  comments: Comment[];
  docs: Doc[];
}

export interface IssueDetail {
  node: IssueNode;
  area: Area;
  parent: Issue | null;
  children: IssueNode[];
  comments: Comment[];
  projects: Project[];
  cycles: Cycle[];
  labels: Label[];
}

export type ActivityTarget = { kind: "issue" | "project" | "doc"; id: string } | null;

export interface NewIssue {
  areaId: string;
  title: string;
  description: string;
  status: IssueStatus | null;
  priority: Priority;
  projectId: string | null;
  cycleId: string | null;
  parentId: string | null;
  labelIds: string[];
  dueDate: string | null;
}

/** `undefined` = ei muutosta, `null` = tyhjennä. */
export interface IssuePatch {
  title?: string;
  description?: string;
  status?: IssueStatus;
  priority?: Priority;
  projectId?: string | null;
  cycleId?: string | null;
  parentId?: string | null;
  labelIds?: string[];
  dueDate?: string | null;
  sortOrder?: number;
}

export interface ProjectPatch {
  name?: string;
  status?: ProjectStatus;
  appetite?: string | null;
  targetDate?: string | null;
  sortOrder?: number;
}

/** Mihin dataan sovellus on kytketty: tämän koneen kantaan vai palvelimeen. */
export interface ConnectionStatus {
  mode: "local" | "server";
  url: string | null;
  error: string | null;
}

export interface AppInfo {
  dbPath: string;
  mcpPath: string | null;
  version: string;
  platform: string;
  nativeChrome: boolean;
}
