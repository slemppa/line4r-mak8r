const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

const parse = (s: string): Date => (/^\d{4}-\d{2}-\d{2}$/.test(s) ? new Date(`${s}T00:00:00`) : new Date(s));

const startOfDay = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate());

export function dayDiff(s: string, now = new Date()): number {
  return Math.round((startOfDay(parse(s)).getTime() - startOfDay(now).getTime()) / 86_400_000);
}

/** "Mar 4" tai "Mar 4, 2025", jos vuosi on eri. */
export function shortDate(s: string, now = new Date()): string {
  const d = parse(s);
  const base = `${MONTHS[d.getMonth()]} ${d.getDate()}`;
  return d.getFullYear() === now.getFullYear() ? base : `${base}, ${d.getFullYear()}`;
}

export function dateTime(s: string): string {
  const d = parse(s);
  return `${shortDate(s)} at ${d.getHours().toString().padStart(2, "0")}:${d.getMinutes().toString().padStart(2, "0")}`;
}

export function timeOfDay(s: string): string {
  const d = parse(s);
  return `${d.getHours().toString().padStart(2, "0")}:${d.getMinutes().toString().padStart(2, "0")}`;
}

/** "just now", "5m ago", "3h ago", "yesterday", "Mar 4". */
export function relative(s: string, now = new Date()): string {
  const d = parse(s);
  const secs = Math.round((now.getTime() - d.getTime()) / 1000);
  if (secs < 60) return "just now";
  if (secs < 3600) return `${Math.floor(secs / 60)}m ago`;
  if (secs < 86_400 && startOfDay(d).getTime() === startOfDay(now).getTime()) return `${Math.floor(secs / 3600)}h ago`;
  const days = -dayDiff(s, now);
  if (days === 1) return "yesterday";
  if (days < 7) return `${days}d ago`;
  return shortDate(s, now);
}

/** Inboxin ryhmäotsikko: Today, Yesterday tai päivämäärä. */
export function dayHeading(s: string, now = new Date()): string {
  const diff = dayDiff(s, now);
  if (diff === 0) return "Today";
  if (diff === -1) return "Yesterday";
  const d = parse(s);
  return `${["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][d.getDay()]}, ${shortDate(s, now)}`;
}

export function dateRange(a: string, b: string): string {
  return `${shortDate(a)} – ${shortDate(b)}`;
}

export function todayIso(): string {
  const d = new Date();
  return `${d.getFullYear()}-${(d.getMonth() + 1).toString().padStart(2, "0")}-${d.getDate().toString().padStart(2, "0")}`;
}

export function dueTone(s: string): "overdue" | "soon" | "normal" {
  const diff = dayDiff(s);
  if (diff < 0) return "overdue";
  if (diff <= 3) return "soon";
  return "normal";
}
