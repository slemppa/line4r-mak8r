import type { Actor, IssueStatus, Priority, ProjectStatus } from "./types";

/** Pajalla on yksi käyttäjä. Arvo `sami` on tietokannan vanha vakio, jota ei näytetä. */
export const actorName: Record<Actor, string> = { sami: "You", claude: "Claude" };

export const ISSUE_STATUSES: IssueStatus[] = ["backlog", "todo", "inProgress", "inReview", "done", "canceled"];
export const PROJECT_STATUSES: ProjectStatus[] = ["backlog", "shaping", "shaped", "inProgress", "done", "canceled"];
export const PRIORITIES: Priority[] = [0, 1, 2, 3, 4];

export const issueStatusTitle: Record<IssueStatus, string> = {
  backlog: "Backlog",
  todo: "Todo",
  inProgress: "In Progress",
  inReview: "In Review",
  done: "Done",
  canceled: "Canceled",
};

export const projectStatusTitle: Record<ProjectStatus, string> = {
  backlog: "Backlog",
  shaping: "Shaping",
  shaped: "Shaped",
  inProgress: "In Progress",
  done: "Done",
  canceled: "Canceled",
};

export const priorityTitle: Record<Priority, string> = {
  0: "No priority",
  1: "Urgent",
  2: "High",
  3: "Medium",
  4: "Low",
};

export const STATUS_COLOR = {
  grey: "var(--faint)",
  progress: "#F2C94C",
  review: "#4CB782",
  shaping: "#8B5CF6",
  done: "#5E6AD2",
} as const;

export const issueStatusColor = (s: IssueStatus): string =>
  ({
    backlog: STATUS_COLOR.grey,
    todo: STATUS_COLOR.grey,
    inProgress: STATUS_COLOR.progress,
    inReview: STATUS_COLOR.review,
    done: STATUS_COLOR.done,
    canceled: STATUS_COLOR.grey,
  })[s];

export const projectStatusColor = (s: ProjectStatus): string =>
  ({
    backlog: STATUS_COLOR.grey,
    shaping: STATUS_COLOR.shaping,
    shaped: STATUS_COLOR.done,
    inProgress: STATUS_COLOR.progress,
    done: STATUS_COLOR.review,
    canceled: STATUS_COLOR.grey,
  })[s];

export const AREA_COLORS = ["#5e6ad2", "#8b5cf6", "#ec4899", "#ef4444", "#f59e0b", "#4cb782", "#3b82f6", "#6b7280"];

export const AREA_ICONS = [
  "square.grid.2x2",
  "pawprint",
  "hammer",
  "film",
  "music.note",
  "book",
  "house",
  "briefcase",
  "leaf",
  "paintbrush",
  "camera",
  "gamecontroller",
];

export const BRIEF_SECTIONS = ["Problem", "Appetite", "Scope", "Out of scope", "Done when", "Dependencies", "Open questions"];

const LEGACY_SECTIONS: Record<string, string> = {
  ongelma: "Problem",
  "ei scopessa": "Out of scope",
  "valmis kun": "Done when",
  riippuvuudet: "Dependencies",
  "avoimet kysymykset": "Open questions",
};

/** Jäsentää briefin `## Osio` -otsikoiden mukaan; tuntemattomat osiot palautetaan erikseen. */
export function parseBrief(md: string): { sections: Record<string, string>; extra: { title: string; body: string }[] } {
  const sections: Record<string, string> = {};
  const extra: { title: string; body: string }[] = [];
  let current: { title: string; lines: string[] } | null = null;
  const preamble: string[] = [];
  const flush = () => {
    if (!current) return;
    const body = current.lines.join("\n").trim();
    const canonical =
      BRIEF_SECTIONS.find((s) => s.toLowerCase() === current!.title.toLowerCase()) ??
      LEGACY_SECTIONS[current.title.toLowerCase()];
    if (canonical) sections[canonical] = sections[canonical] ? `${sections[canonical]}\n\n${body}` : body;
    else extra.push({ title: current.title, body });
  };
  for (const line of md.split("\n")) {
    const m = /^##\s+(.+?)\s*$/.exec(line);
    if (m) {
      flush();
      current = { title: m[1], lines: [] };
    } else if (current) current.lines.push(line);
    else preamble.push(line);
  }
  flush();
  const pre = preamble.join("\n").trim();
  if (pre) extra.unshift({ title: "", body: pre });
  return { sections, extra };
}

/** Kokoaa briefin takaisin markdowniksi vakio-osioiden järjestyksessä. */
export function serializeBrief(sections: Record<string, string>, extra: { title: string; body: string }[]): string {
  const parts: string[] = [];
  const pre = extra.find((e) => e.title === "");
  if (pre) parts.push(pre.body);
  for (const s of BRIEF_SECTIONS) parts.push(`## ${s}\n${(sections[s] ?? "").trim()}`.trimEnd());
  for (const e of extra) if (e.title) parts.push(`## ${e.title}\n${e.body}`.trimEnd());
  return parts.join("\n\n") + "\n";
}
