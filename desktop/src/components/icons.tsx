import {
  BookOpen,
  Brain,
  Briefcase,
  Camera,
  Film,
  Gamepad2,
  Hammer,
  House,
  LayoutGrid,
  Leaf,
  Map as MapIcon,
  Music,
  Paintbrush,
  PawPrint,
  PlaySquare,
  User,
  type LucideIcon,
} from "lucide-react";
import type { Actor, IssueStatus, Priority, ProjectStatus } from "../lib/types";
import { issueStatusColor, projectStatusColor } from "../lib/meta";

/** Alueiden ikonit tallennetaan SF Symbol -niminä (Mac-version perintö). */
const SF_TO_LUCIDE: Record<string, LucideIcon> = {
  "square.grid.2x2": LayoutGrid,
  pawprint: PawPrint,
  hammer: Hammer,
  film: Film,
  "music.note": Music,
  book: BookOpen,
  house: House,
  briefcase: Briefcase,
  leaf: Leaf,
  paintbrush: Paintbrush,
  camera: Camera,
  gamecontroller: Gamepad2,
  "brain.head.profile": Brain,
  map: MapIcon,
  "play.rectangle": PlaySquare,
};

export function AreaIcon({ icon, color, size = 14 }: { icon: string; color: string; size?: number }) {
  const Icon = SF_TO_LUCIDE[icon] ?? LayoutGrid;
  return <Icon size={size} color={color} strokeWidth={2} className="shrink-0" />;
}

/** Linear-tyylinen tilaikoni: rengas, jonka täyttö kertoo vaiheen. */
export function StatusIcon({ status, size = 14 }: { status: IssueStatus; size?: number }) {
  const c = issueStatusColor(status);
  const r = 5.25;
  const circ = 2 * Math.PI * 2.6;
  return (
    <svg width={size} height={size} viewBox="0 0 14 14" className="shrink-0" aria-label={status}>
      {status === "backlog" && (
        <circle cx="7" cy="7" r={r} fill="none" stroke={c} strokeWidth="1.5" strokeDasharray="1.4 1.65" />
      )}
      {status === "todo" && <circle cx="7" cy="7" r={r} fill="none" stroke={c} strokeWidth="1.5" />}
      {(status === "inProgress" || status === "inReview") && (
        <>
          <circle cx="7" cy="7" r={r} fill="none" stroke={c} strokeWidth="1.5" />
          <circle
            cx="7"
            cy="7"
            r="2.6"
            fill="none"
            stroke={c}
            strokeWidth="5.2"
            strokeDasharray={`${circ * (status === "inProgress" ? 0.5 : 0.75)} ${circ}`}
            transform="rotate(-90 7 7)"
          />
        </>
      )}
      {status === "done" && (
        <>
          <circle cx="7" cy="7" r="6" fill={c} />
          <path d="M4.3 7.2 6.1 9 9.8 5.2" fill="none" stroke="var(--surface)" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
        </>
      )}
      {status === "canceled" && (
        <>
          <circle cx="7" cy="7" r="6" fill={c} />
          <path d="m4.9 4.9 4.2 4.2m0-4.2-4.2 4.2" stroke="var(--surface)" strokeWidth="1.5" strokeLinecap="round" />
        </>
      )}
    </svg>
  );
}

export function ProjectStatusIcon({ status, size = 14 }: { status: ProjectStatus; size?: number }) {
  const c = projectStatusColor(status);
  const fill = { backlog: 0, shaping: 0.25, shaped: 0.5, inProgress: 0.6, done: 1, canceled: 0 }[status];
  const circ = 2 * Math.PI * 2.6;
  return (
    <svg width={size} height={size} viewBox="0 0 14 14" className="shrink-0" aria-label={status}>
      <rect x="1.25" y="1.25" width="11.5" height="11.5" rx="3.5" fill="none" stroke={c} strokeWidth="1.5"
        strokeDasharray={status === "backlog" ? "1.6 1.6" : undefined} />
      {status === "canceled" ? (
        <path d="m5 5 4 4m0-4-4 4" stroke={c} strokeWidth="1.5" strokeLinecap="round" />
      ) : status === "done" ? (
        <path d="M4.4 7.1 6.2 8.9 9.6 5.3" fill="none" stroke={c} strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
      ) : fill > 0 ? (
        <circle cx="7" cy="7" r="2.6" fill="none" stroke={c} strokeWidth="5.2" strokeDasharray={`${circ * fill} ${circ}`} transform="rotate(-90 7 7)" />
      ) : null}
    </svg>
  );
}

/** Prioriteetti: kolme palkkia (High/Medium/Low), urgent oranssi neliö, ei prioriteettia kolme pistettä. */
export function PriorityIcon({ priority, size = 14 }: { priority: Priority; size?: number }) {
  if (priority === 0) {
    return (
      <svg width={size} height={size} viewBox="0 0 14 14" className="shrink-0" aria-label="No priority">
        {[2.5, 7, 11.5].map((x) => (
          <rect key={x} x={x - 1} y="6.25" width="2" height="1.5" rx="0.5" fill="var(--faint)" />
        ))}
      </svg>
    );
  }
  if (priority === 1) {
    return (
      <svg width={size} height={size} viewBox="0 0 14 14" className="shrink-0" aria-label="Urgent">
        <rect x="1" y="1" width="12" height="12" rx="3" fill="var(--accent)" />
        <rect x="6.25" y="3.5" width="1.5" height="4.6" rx="0.75" fill="var(--surface)" />
        <circle cx="7" cy="10.1" r="0.95" fill="var(--surface)" />
      </svg>
    );
  }
  const active = { 2: 3, 3: 2, 4: 1 }[priority];
  return (
    <svg width={size} height={size} viewBox="0 0 14 14" className="shrink-0" aria-label="Priority">
      {[0, 1, 2].map((i) => (
        <rect
          key={i}
          x={1.5 + i * 4}
          y={9 - i * 3}
          width="3"
          height={3 + i * 3}
          rx="1"
          fill={i < active ? "var(--muted)" : "var(--line-strong)"}
          opacity={i < active ? 1 : 0.55}
        />
      ))}
    </svg>
  );
}

export function ProgressRing({ done, total, size = 16, color = "#5E6AD2" }: { done: number; total: number; size?: number; color?: string }) {
  const r = size / 2 - 1.75;
  const circ = 2 * Math.PI * r;
  const p = total === 0 ? 0 : done / total;
  return (
    <svg width={size} height={size} className="shrink-0 -rotate-90">
      <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke="var(--line)" strokeWidth="2" />
      <circle
        cx={size / 2}
        cy={size / 2}
        r={r}
        fill="none"
        stroke={color}
        strokeWidth="2"
        strokeLinecap="round"
        strokeDasharray={`${circ * p} ${circ}`}
        style={{ transition: "stroke-dasharray 400ms cubic-bezier(.2,.8,.2,1)" }}
      />
    </svg>
  );
}

/** Pieni Claude-merkki aktiviteettiriveille. */
export function ClaudeMark({ size = 14 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 16 16" className="shrink-0" aria-label="Claude">
      <rect width="16" height="16" rx="4.5" fill="#D97757" />
      <path
        d="M8 3.2v9.6M3.2 8h9.6M4.6 4.6l6.8 6.8M11.4 4.6l-6.8 6.8"
        stroke="#fff"
        strokeWidth="1.5"
        strokeLinecap="round"
      />
    </svg>
  );
}

export function Avatar({ actor, size = 18 }: { actor: Actor; size?: number }) {
  if (actor === "claude") return <ClaudeMark size={size} />;
  return (
    <span
      className="grid shrink-0 place-items-center rounded-full bg-accent text-white"
      style={{ width: size, height: size }}
    >
      <User size={size * 0.62} strokeWidth={2.4} />
    </span>
  );
}
