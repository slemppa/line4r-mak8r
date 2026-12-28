import clsx from "clsx";
import { AnimatePresence, motion } from "motion/react";
import { ChevronRight, Plus } from "lucide-react";
import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { api } from "../lib/api";
import { dueTone, shortDate } from "../lib/dates";
import { ISSUE_STATUSES, PRIORITIES, issueStatusTitle, priorityTitle } from "../lib/meta";
import { run, useApp } from "../lib/store";
import type { IssueGroup, IssueNode, IssuePatch, IssueStatus, Priority } from "../lib/types";
import { PriorityIcon, StatusIcon } from "./icons";
import { Picker, type PickerOption } from "./ui";

export const statusOptions: PickerOption<IssueStatus>[] = ISSUE_STATUSES.map((s, i) => ({
  value: s,
  label: issueStatusTitle[s],
  icon: <StatusIcon status={s} />,
  shortcut: String(i + 1),
}));

export const priorityOptions: PickerOption<Priority>[] = PRIORITIES.map((p, i) => ({
  value: p,
  label: priorityTitle[p],
  icon: <PriorityIcon priority={p} />,
  shortcut: String(i),
}));

/** Muuttaa issueta optimistisesti: `apply` päivittää paikallisen datan heti, tallennus jälkikäteen. */
export function updateIssue(id: string, patch: IssuePatch, apply?: () => void) {
  apply?.();
  return run(() => api.updateIssue(id, patch), patch.description ?? patch.title ?? undefined);
}

export function isTypingTarget(t: EventTarget | null): boolean {
  const el = t as HTMLElement | null;
  if (!el) return false;
  return el.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(el.tagName);
}

/** Pikanäppäimet ovat käytössä vain, kun mikään modaali, paletti tai kenttä ei ole aktiivinen. */
export function shortcutsBlocked(e: KeyboardEvent): boolean {
  const s = useApp.getState();
  return (
    isTypingTarget(e.target) ||
    s.sheet !== null ||
    s.palette ||
    s.picker !== null ||
    e.defaultPrevented ||
    document.querySelector("[data-radix-popper-content-wrapper]") !== null
  );
}

function flatten(nodes: IssueNode[], depth = 0, out: { node: IssueNode; depth: number }[] = []) {
  for (const n of nodes) {
    out.push({ node: n, depth });
    flatten(n.children, depth + 1, out);
  }
  return out;
}

function patchNode(nodes: IssueNode[], id: string, patch: IssuePatch): IssueNode[] {
  return nodes.map((n) =>
    n.issue.id === id
      ? { ...n, issue: { ...n.issue, ...(patch as object) } }
      : { ...n, children: patchNode(n.children, id, patch) },
  );
}

export function patchGroups(groups: IssueGroup[] | undefined, id: string, patch: IssuePatch) {
  return groups?.map((g) => ({ ...g, issues: patchNode(g.issues, id, patch) }));
}

export function IssueList({
  groups,
  onPatch,
  showArea = true,
  emptyState,
  defaultCollapsed = [],
  compact = false,
}: {
  groups: IssueGroup[];
  onPatch?: (id: string, patch: IssuePatch) => void;
  showArea?: boolean;
  emptyState?: ReactNode;
  defaultCollapsed?: IssueStatus[];
  compact?: boolean;
}) {
  const navigate = useApp((s) => s.navigate);
  const setSheet = useApp((s) => s.setSheet);
  const picker = useApp((s) => s.picker);
  const setPicker = useApp((s) => s.setPicker);
  const [collapsed, setCollapsed] = useState<Set<IssueStatus>>(() => new Set(defaultCollapsed));
  const [selected, setSelected] = useState<string | null>(null);
  const listRef = useRef<HTMLDivElement>(null);

  const visible = useMemo(
    () => groups.flatMap((g) => (collapsed.has(g.status) ? [] : flatten(g.issues))),
    [groups, collapsed],
  );

  const patch = (id: string, p: IssuePatch) => updateIssue(id, p, () => onPatch?.(id, p));

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (shortcutsBlocked(e) || e.metaKey || e.ctrlKey || e.altKey) return;
      const idx = visible.findIndex((v) => v.node.issue.id === selected);
      const move = (d: number) => {
        e.preventDefault();
        const next = visible[Math.max(0, Math.min(visible.length - 1, idx < 0 ? 0 : idx + d))];
        if (next) {
          setSelected(next.node.issue.id);
          listRef.current
            ?.querySelector(`[data-issue="${next.node.issue.id}"]`)
            ?.scrollIntoView({ block: "nearest" });
        }
      };
      switch (e.key) {
        case "j":
        case "ArrowDown":
          move(1);
          break;
        case "k":
        case "ArrowUp":
          move(-1);
          break;
        case "Enter":
          if (selected) {
            e.preventDefault();
            navigate({ kind: "issue", id: selected });
          }
          break;
        case "s":
          if (selected) {
            e.preventDefault();
            setPicker({ kind: "status", issueId: selected });
          }
          break;
        case "p":
          if (selected) {
            e.preventDefault();
            setPicker({ kind: "priority", issueId: selected });
          }
          break;
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [visible, selected, navigate, setPicker]);

  const total = groups.reduce((n, g) => n + countNodes(g.issues), 0);
  if (total === 0 && emptyState) return <>{emptyState}</>;

  return (
    <div ref={listRef} className="pb-6" onMouseLeave={() => undefined}>
      {groups.map((group) => {
        const isCollapsed = collapsed.has(group.status);
        const count = countNodes(group.issues);
        return (
          <section key={group.status}>
            <div
              className={clsx(
                "group sticky top-0 z-10 flex h-[34px] items-center gap-2 border-b border-line/60 bg-alt/80 px-4 backdrop-blur-md",
                compact && "h-[30px]",
                "max-md:h-11 max-md:pr-1",
              )}
            >
              <button
                onClick={() =>
                  setCollapsed((s) => {
                    const n = new Set(s);
                    if (n.has(group.status)) n.delete(group.status);
                    else n.add(group.status);
                    return n;
                  })
                }
                className="flex items-center gap-2 text-[12.5px] font-medium text-ink max-md:h-full max-md:flex-1 max-md:text-[14px]"
              >
                <ChevronRight
                  size={12}
                  className={clsx("-ml-1 text-faint transition-transform duration-200", !isCollapsed && "rotate-90")}
                />
                <StatusIcon status={group.status} />
                {issueStatusTitle[group.status]}
                <span className="font-normal tabular-nums text-faint">{count}</span>
              </button>
              <button
                onClick={() => setSheet({ kind: "newIssue", status: group.status })}
                title="New issue"
                className="ml-auto grid h-6 w-6 place-items-center rounded-md text-faint opacity-0 pointer-coarse:opacity-100 max-md:h-10 max-md:w-10 transition hover:bg-hover hover:text-ink group-hover:opacity-100"
              >
                <Plus size={14} />
              </button>
            </div>
            <AnimatePresence initial={false}>
              {!isCollapsed && (
                <motion.div
                  initial={{ height: 0, opacity: 0 }}
                  animate={{ height: "auto", opacity: 1 }}
                  exit={{ height: 0, opacity: 0 }}
                  transition={{ duration: 0.22, ease: [0.2, 0.8, 0.2, 1] }}
                  className="overflow-hidden"
                >
                  {flatten(group.issues).map(({ node, depth }) => (
                    <IssueRow
                      key={node.issue.id}
                      node={node}
                      depth={depth}
                      showArea={showArea}
                      selected={selected === node.issue.id}
                      onHover={() => setSelected(node.issue.id)}
                      onOpen={() => navigate({ kind: "issue", id: node.issue.id })}
                      onPatch={patch}
                      statusOpen={picker?.kind === "status" && picker.issueId === node.issue.id}
                      priorityOpen={picker?.kind === "priority" && picker.issueId === node.issue.id}
                      setPickerOpen={(kind, open) => setPicker(open ? { kind, issueId: node.issue.id } : null)}
                    />
                  ))}
                </motion.div>
              )}
            </AnimatePresence>
          </section>
        );
      })}
    </div>
  );
}

function countNodes(nodes: IssueNode[]): number {
  return nodes.reduce((n, x) => n + 1 + countNodes(x.children), 0);
}

function IssueRow({
  node,
  depth,
  showArea,
  selected,
  onHover,
  onOpen,
  onPatch,
  statusOpen,
  priorityOpen,
  setPickerOpen,
}: {
  node: IssueNode;
  depth: number;
  showArea: boolean;
  selected: boolean;
  onHover: () => void;
  onOpen: () => void;
  onPatch: (id: string, p: IssuePatch) => void;
  statusOpen: boolean;
  priorityOpen: boolean;
  setPickerOpen: (kind: "status" | "priority", open: boolean) => void;
}) {
  const { issue } = node;
  const done = issue.status === "done" || issue.status === "canceled";
  return (
    <div
      data-issue={issue.id}
      onMouseMove={selected ? undefined : onHover}
      onClick={onOpen}
      className={clsx(
        "group relative flex h-[38px] items-center gap-2.5 border-b border-line/40 pr-4 text-[13px] transition-colors duration-75 max-md:h-auto max-md:min-h-[52px] max-md:gap-1 max-md:py-1.5 max-md:text-[15px]",
        selected ? "bg-hover" : "",
      )}
      style={{ paddingLeft: `calc(var(--row-inset) + ${depth * 22}px)` }}
    >
      {selected && <span className="absolute inset-y-0 left-0 w-[2px] bg-accent" />}
      <span onClick={(e) => e.stopPropagation()} className="flex items-center">
        <Picker
          open={priorityOpen}
          onOpenChange={(o) => setPickerOpen("priority", o)}
          options={priorityOptions}
          value={issue.priority}
          placeholder="Set priority…"
          onSelect={(p) => onPatch(issue.id, { priority: p })}
          trigger={
            <button className="grid h-6 w-6 place-items-center rounded-md hover:bg-hover max-md:h-10 max-md:w-10" title={priorityTitle[issue.priority]}>
              <PriorityIcon priority={issue.priority} />
            </button>
          }
        />
      </span>
      {showArea || depth === 0 ? (
        <span className="w-[62px] shrink-0 truncate font-mono text-[11.5px] tabular-nums text-faint max-md:w-auto max-md:max-w-[64px]">{issue.identifier}</span>
      ) : null}
      <span onClick={(e) => e.stopPropagation()} className="flex items-center">
        <Picker
          open={statusOpen}
          onOpenChange={(o) => setPickerOpen("status", o)}
          options={statusOptions}
          value={issue.status}
          placeholder="Change status…"
          onSelect={(s) => onPatch(issue.id, { status: s })}
          trigger={
            <button className="grid h-6 w-6 place-items-center rounded-md hover:bg-hover max-md:h-10 max-md:w-10" title={issueStatusTitle[issue.status]}>
              <StatusIcon status={issue.status} />
            </button>
          }
        />
      </span>
      <span className={clsx("min-w-0 flex-1 truncate max-md:line-clamp-2 max-md:whitespace-normal", done ? "text-muted" : "text-ink")}>{issue.title}</span>
      {node.children.length > 0 && (
        <span className="flex shrink-0 items-center gap-1 rounded-full px-1.5 text-[11px] tabular-nums text-faint shadow-[0_0_0_1px_var(--line)]">
          {node.children.filter((c) => c.issue.status === "done").length}/{node.children.length}
        </span>
      )}
      <div className="hidden shrink-0 items-center gap-1.5 md:flex">
        {node.labels.slice(0, 3).map((l) => (
          <span
            key={l.id}
            className="inline-flex h-[20px] items-center gap-1.5 rounded-full px-2 text-[11.5px] text-muted shadow-[0_0_0_1px_var(--line)]"
          >
            <span className="h-[7px] w-[7px] rounded-full" style={{ background: l.color }} />
            {l.name}
          </span>
        ))}
        {node.projectName && (
          <span className="block h-[20px] max-w-[160px] truncate leading-[20px] rounded-full px-2 text-[11.5px] text-muted shadow-[0_0_0_1px_var(--line)]">
            {node.projectName}
          </span>
        )}
        {node.cycleName && (
          <span className="inline-flex h-[20px] items-center rounded-full px-2 text-[11.5px] text-muted shadow-[0_0_0_1px_var(--line)]">
            {node.cycleName}
          </span>
        )}
      </div>
      {issue.dueDate && (
        <span
          className={clsx(
            "shrink-0 text-[12px] tabular-nums",
            done ? "text-faint" : dueTone(issue.dueDate) === "overdue" ? "text-danger" : dueTone(issue.dueDate) === "soon" ? "text-warning" : "text-muted",
          )}
        >
          {shortDate(issue.dueDate)}
        </span>
      )}
      <span className="w-[46px] shrink-0 text-right text-[12px] tabular-nums text-faint max-md:hidden">{shortDate(issue.createdAt)}</span>
    </div>
  );
}
