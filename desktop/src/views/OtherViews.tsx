import clsx from "clsx";
import { motion } from "motion/react";
import { Archive, Box, FileText, Gavel, Inbox, Pencil, Plus, RefreshCcw } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { api } from "../lib/api";
import { dateRange, dayDiff, dayHeading, relative, timeOfDay, todayIso } from "../lib/dates";
import { run, useApp, useQuery } from "../lib/store";
import type { ActivityItem } from "../lib/types";
import { IssueList, patchGroups } from "../components/IssueList";
import { AreaIcon, Avatar, ProgressRing, StatusIcon } from "../components/icons";
import { actorName } from "../lib/meta";
import { Button, EmptyState, Field, Header, Markdown, Sheet, Skeleton, WideLabel, inputClass } from "../components/ui";
import { ProjectTable } from "./ProjectsView";
import { DescriptionEditor } from "./IssueDetailView";

export function CyclesView() {
  const { data, mutate } = useQuery("cycleSections", api.cycleSections);
  const [creating, setCreating] = useState(false);
  return (
    <>
      <Header crumbs={[{ label: "Cycles" }]}>
        <Button size="sm" variant="ghost" onClick={() => setCreating(true)}>
          <Plus size={14} className="max-md:size-5" /> <WideLabel>New cycle</WideLabel>
        </Button>
      </Header>
      <div className="flex-1 overflow-y-auto">
        {!data ? (
          <Skeleton />
        ) : data.length === 0 ? (
          <EmptyState
            icon={<RefreshCcw size={28} strokeWidth={1.5} />}
            title="No current or upcoming cycles"
            hint="Cycles are short, time-boxed iterations. Create one and add issues to it."
            action={
              <Button variant="primary" onClick={() => setCreating(true)}>
                <Plus size={14} /> New cycle
              </Button>
            }
          />
        ) : (
          <div className="space-y-6 py-5">
            {data.map((s) => {
              const daysLeft = dayDiff(s.cycle.endsOn);
              return (
                <section key={s.cycle.id} className="mx-5 overflow-hidden rounded-[12px] bg-surface max-md:mx-3 shadow-[0_0_0_1px_var(--line),0_1px_2px_rgba(0,0,0,0.03)]">
                  <div className="flex items-center gap-3 border-b border-line px-4 py-3">
                    <ProgressRing done={s.done} total={s.total} size={22} color={s.isCurrent ? "#F2C94C" : "#5E6AD2"} />
                    <div>
                      <div className="flex items-center gap-2 text-[14px] font-medium text-ink">
                        {s.cycle.name}
                        <span
                          className={clsx(
                            "rounded-full px-2 py-px text-[11px] font-medium",
                            s.isCurrent ? "bg-[#F2C94C]/20 text-warning" : "bg-alt text-muted",
                          )}
                        >
                          {s.isCurrent ? "Current" : "Upcoming"}
                        </span>
                      </div>
                      <div className="text-[12px] text-muted">
                        {dateRange(s.cycle.startsOn, s.cycle.endsOn)}
                        {s.isCurrent && daysLeft >= 0 && <span className="text-faint"> · {daysLeft === 0 ? "ends today" : `${daysLeft} days left`}</span>}
                      </div>
                    </div>
                    <div className="ml-auto text-right">
                      <div className="text-[18px] font-semibold tabular-nums text-ink">
                        {s.total === 0 ? 0 : Math.round((s.done / s.total) * 100)}%
                      </div>
                      <div className="text-[11.5px] tabular-nums text-faint">
                        {s.done}/{s.total} done
                      </div>
                    </div>
                  </div>
                  {s.total === 0 ? (
                    <div className="px-4 py-5 text-[12.5px] text-faint">No issues in this cycle yet.</div>
                  ) : (
                    <div className="[&_.sticky]:static">
                      <IssueList
                        groups={s.groups}
                        compact
                        defaultCollapsed={["done", "canceled"]}
                        onPatch={(id, p) =>
                          mutate((d) => d?.map((x) => (x.cycle.id === s.cycle.id ? { ...x, groups: patchGroups(x.groups, id, p)! } : x)))
                        }
                      />
                    </div>
                  )}
                </section>
              );
            })}
          </div>
        )}
      </div>
      <NewCycleSheet open={creating} onClose={() => setCreating(false)} />
    </>
  );
}

function NewCycleSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const [name, setName] = useState("");
  const [start, setStart] = useState(todayIso());
  const [end, setEnd] = useState(() => {
    const d = new Date();
    d.setDate(d.getDate() + 13);
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
  });
  const submit = async () => {
    if (!name.trim()) return;
    const ok = await run(() => api.createCycle(name.trim(), start, end));
    if (ok) {
      setName("");
      onClose();
    }
  };
  return (
    <Sheet open={open} onClose={onClose} title="New cycle" width={440}>
      <form
        className="space-y-4 px-4 pb-4"
        onSubmit={(e) => {
          e.preventDefault();
          submit();
        }}
      >
        <Field label="Name">
          <input autoFocus value={name} onChange={(e) => setName(e.target.value)} placeholder="e.g. Cycle 12" className={inputClass} />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Starts">
            <input type="date" value={start} onChange={(e) => setStart(e.target.value)} className={inputClass} />
          </Field>
          <Field label="Ends">
            <input type="date" value={end} onChange={(e) => setEnd(e.target.value)} className={inputClass} />
          </Field>
        </div>
        <div className="flex justify-end gap-2 pt-1">
          <Button type="button" variant="ghost" onClick={onClose}>
            Cancel
          </Button>
          <Button type="submit" variant="primary" disabled={!name.trim()}>
            Create cycle
          </Button>
        </div>
      </form>
    </Sheet>
  );
}

export function InboxView() {
  const navigate = useApp((s) => s.navigate);
  const { data } = useQuery("inbox", () => api.inbox(30));
  // Näkymän avaaminen kuittaa kaiken luetuksi; korostus säilyy tämän käynnin ajan.
  const [unread] = useState(() => new Set<string>());
  const marked = useRef(false);
  useEffect(() => {
    if (!data || marked.current) return;
    data.filter((a) => !a.readAt).forEach((a) => unread.add(a.id));
    marked.current = true;
    if (unread.size > 0) run(() => api.markInboxRead());
  }, [data, unread]);

  const open = async (a: ActivityItem) => {
    const target = await api.activityTarget(a.entityType, a.entityId).catch(() => null);
    if (!target) return;
    navigate(target.kind === "issue" ? { kind: "issue", id: target.id } : target.kind === "project" ? { kind: "project", id: target.id } : { kind: "doc", id: target.id });
  };

  const groups: { heading: string; items: ActivityItem[] }[] = [];
  for (const a of data ?? []) {
    const h = dayHeading(a.createdAt);
    if (groups[groups.length - 1]?.heading !== h) groups.push({ heading: h, items: [] });
    groups[groups.length - 1].items.push(a);
  }

  return (
    <>
      <Header crumbs={[{ label: "Inbox" }]}>
        <span className="text-[12px] text-faint max-md:hidden">Changes by Claude · last 30 days</span>
      </Header>
      <div className="flex-1 overflow-y-auto">
        {!data ? (
          <Skeleton />
        ) : data.length === 0 ? (
          <EmptyState
            icon={<Inbox size={28} strokeWidth={1.5} />}
            title="You're all caught up"
            hint="No changes by Claude in the last 30 days. When Claude updates issues, projects or docs through MCP, they show up here."
          />
        ) : (
          <div className="mx-auto max-w-[820px] px-6 pb-16 pt-4 max-md:px-3">
            {groups.map((g) => (
              <section key={g.heading} className="mb-6">
                <h3 className="mb-1.5 px-3 text-[11.5px] font-medium text-faint">{g.heading}</h3>
                <div className="overflow-hidden rounded-[12px] bg-surface shadow-[0_0_0_1px_var(--line),0_1px_2px_rgba(0,0,0,0.03)]">
                  {g.items.map((a, i) => {
                    const isUnread = unread.has(a.id) || !a.readAt;
                    return (
                      <motion.button
                        key={a.id}
                        initial={{ opacity: 0 }}
                        animate={{ opacity: 1 }}
                        transition={{ delay: Math.min(i * 0.02, 0.25) }}
                        onClick={() => open(a)}
                        className={clsx(
                          "relative flex w-full items-center gap-3 border-b border-line/60 px-4 py-2.5 text-left last:border-b-0 hover:bg-hover max-md:min-h-[52px]",
                          isUnread && "bg-accent-tint/40",
                        )}
                      >
                        {isUnread && <span className="absolute left-1.5 top-1/2 h-1.5 w-1.5 -translate-y-1/2 rounded-full bg-accent" />}
                        <Avatar actor={a.actor} size={20} />
                        <span className="min-w-0 flex-1 truncate text-[13px] text-ink max-md:line-clamp-2 max-md:whitespace-normal max-md:text-[15px]">{a.displaySummary}</span>
                        <span className="shrink-0 rounded-full px-1.5 text-[11px] capitalize text-faint shadow-[0_0_0_1px_var(--line)] max-md:hidden">{a.entityType}</span>
                        <span className="w-[42px] shrink-0 text-right text-[12px] tabular-nums text-faint">{timeOfDay(a.createdAt)}</span>
                      </motion.button>
                    );
                  })}
                </div>
              </section>
            ))}
          </div>
        )}
      </div>
    </>
  );
}

export function DocsView({ areaId }: { areaId?: string }) {
  const navigate = useApp((s) => s.navigate);
  const setSheet = useApp((s) => s.setSheet);
  const sidebar = useQuery("sidebar", api.sidebar);
  const area = sidebar.data?.areas.find((a) => a.id === areaId);
  const { data } = useQuery(`docs:${areaId}`, () => api.docs(areaId));
  return (
    <>
      <Header
        crumbs={
          area
            ? [
                {
                  label: (
                    <span className="flex items-center gap-1.5">
                      <AreaIcon icon={area.icon} color={area.color} size={13} />
                      {area.name}
                    </span>
                  ),
                  onClick: () => navigate({ kind: "area", areaId: area.id }),
                },
                { label: "Docs" },
              ]
            : [{ label: "Docs" }]
        }
      >
        <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "newDoc", areaId })}>
          <Plus size={14} className="max-md:size-5" /> <WideLabel>New doc</WideLabel>
        </Button>
      </Header>
      <div className="flex-1 overflow-y-auto">
        {!data ? (
          <Skeleton />
        ) : data.length === 0 ? (
          <EmptyState
            icon={<FileText size={28} strokeWidth={1.5} />}
            title="No documents"
            hint="Docs hold longer notes, research and specs that Claude can read through MCP."
            action={
              <Button variant="primary" onClick={() => setSheet({ kind: "newDoc", areaId })}>
                <Plus size={14} /> New doc
              </Button>
            }
          />
        ) : (
          <div className="pb-6">
            {data.map((d) => (
              <button
                key={d.id}
                onClick={() => navigate({ kind: "doc", id: d.id })}
                className="flex h-[52px] w-full items-center gap-3 border-b border-line/50 px-5 max-md:h-[60px] max-md:px-4 text-left hover:bg-hover"
              >
                <FileText size={16} className="shrink-0 text-muted" />
                <div className="min-w-0 flex-1">
                  <div className="truncate text-[13px] font-medium text-ink">{d.title}</div>
                  <div className="truncate text-[12px] text-faint">{d.body.replace(/[#*_`>-]/g, "").slice(0, 140) || "Empty document."}</div>
                </div>
                <span className="shrink-0 text-[12px] text-faint">{relative(d.updatedAt)}</span>
              </button>
            ))}
          </div>
        )}
      </div>
    </>
  );
}

export function DocView({ id }: { id: string }) {
  const navigate = useApp((s) => s.navigate);
  const { data, mutate, error } = useQuery(`doc:${id}`, () => api.doc(id));
  const sidebar = useQuery("sidebar", api.sidebar);
  const [title, setTitle] = useState("");
  useEffect(() => setTitle(data?.title ?? ""), [data?.title]);
  if (error) return <div className="p-8 text-[13px] text-danger">{error}</div>;
  if (!data) return <Skeleton />;
  const area = sidebar.data?.areas.find((a) => a.id === data.areaId);
  const save = async (patch: { title?: string; body?: string }) => {
    const next = { ...data, ...patch };
    mutate(() => next);
    const saved = await run(
      () => api.saveDoc({ id, areaId: next.areaId, projectId: next.projectId, title: next.title, body: next.body }),
      patch.body ?? patch.title,
    );
    return saved !== undefined;
  };
  return (
    <>
      <Header
        crumbs={[
          ...(area
            ? [
                {
                  label: (
                    <span className="flex items-center gap-1.5">
                      <AreaIcon icon={area.icon} color={area.color} size={13} />
                      {area.name}
                    </span>
                  ),
                  onClick: () => navigate({ kind: "docs", areaId: area.id }),
                },
              ]
            : []),
          ...(data.projectId ? [{ label: "Project", onClick: () => navigate({ kind: "project", id: data.projectId! }) }] : []),
          { label: data.title },
        ]}
      >
        <span className="text-[12px] text-faint max-md:hidden">Updated {relative(data.updatedAt)}</span>
        <Button
          size="sm"
          variant="ghost"
          aria-label="Archive"
          onClick={async () => {
            const done = await run(() => api.archiveDoc(id));
            if (done !== undefined) useApp.getState().back();
          }}
        >
          <Archive size={13} className="max-md:size-[18px]" />
        </Button>
      </Header>
      <div className="flex-1 overflow-y-auto">
        <motion.div
          key={id}
          initial={{ opacity: 0, y: 4 }}
          animate={{ opacity: 1, y: 0 }}
          className="mx-auto max-w-[720px] px-10 pb-24 pt-10 max-md:px-4 max-md:pt-5"
        >
          <input
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            onBlur={() => title.trim() && title !== data.title && save({ title: title.trim() })}
            onKeyDown={(e) => e.key === "Enter" && (e.target as HTMLInputElement).blur()}
            className="title-input mb-2 w-full bg-transparent text-[28px] max-md:text-[24px] font-semibold tracking-[-0.02em] text-ink outline-none"
          />
          <DescriptionEditor key={id} value={data.body} placeholder="Empty document. Click to write." minRows={16} onSave={(body) => save({ body })} />
        </motion.div>
      </div>
    </>
  );
}

export function AreaView({ areaId }: { areaId: string }) {
  const navigate = useApp((s) => s.navigate);
  const setSheet = useApp((s) => s.setSheet);
  const { data, error } = useQuery(`area:${areaId}`, () => api.areaOverview(areaId));
  if (error) return <div className="p-8 text-[13px] text-danger">{error}</div>;
  if (!data) return <Skeleton />;
  const { area } = data;
  return (
    <>
      <Header crumbs={[{ label: (
        <span className="flex items-center gap-1.5">
          <AreaIcon icon={area.icon} color={area.color} size={13} />
          {area.name}
        </span>
      ) }]}>
        <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "editArea", areaId })}>
          <Pencil size={13} className="max-md:size-[18px]" /> <WideLabel>Edit</WideLabel>
        </Button>
        <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "newIssue", areaId })}>
          <Plus size={14} className="max-md:size-5" /> <WideLabel>New issue</WideLabel>
        </Button>
      </Header>
      <div className="flex-1 overflow-y-auto">
        <motion.div initial={{ opacity: 0, y: 4 }} animate={{ opacity: 1, y: 0 }} className="mx-auto max-w-[920px] px-8 pb-20 pt-8 max-md:px-4 max-md:pt-5">
          <div className="mb-8 flex items-center gap-4">
            <div className="grid h-12 w-12 place-items-center rounded-[12px]" style={{ background: `${area.color}1f`, boxShadow: `inset 0 0 0 1px ${area.color}33` }}>
              <AreaIcon icon={area.icon} color={area.color} size={24} />
            </div>
            <div>
              <h1 className="text-[24px] font-semibold tracking-[-0.02em] text-ink">{area.name}</h1>
              <div className="font-mono text-[12px] text-faint">{area.key} · {area.issueCounter} issues created</div>
            </div>
          </div>

          <div className="mb-3 flex items-center gap-2">
            <h3 className="text-[13px] font-medium text-ink">Active projects</h3>
            <button onClick={() => navigate({ kind: "projects", areaId })} className="ml-auto text-[12px] text-muted hover:text-ink max-md:h-10 max-md:px-1 max-md:text-[14px]">View all</button>
          </div>
          {data.activeProjects.length === 0 ? (
            <div className="mb-10 flex items-center gap-3 rounded-[12px] px-4 py-4 text-[12.5px] text-faint shadow-[0_0_0_1px_var(--line)]">
              <Box size={15} /> No active projects.
              <Button size="sm" variant="ghost" className="ml-auto" onClick={() => setSheet({ kind: "newProject", areaId })}>
                <Plus size={13} /> New project
              </Button>
            </div>
          ) : (
            <div className="mb-10 overflow-hidden rounded-[12px] shadow-[0_0_0_1px_var(--line)] [&_.sticky]:static">
              <ProjectTable rows={data.activeProjects} showArea={false} />
            </div>
          )}

          <div className="mb-3 flex items-center gap-2">
            <h3 className="text-[13px] font-medium text-ink">In progress</h3>
            <span className="text-[12px] text-faint">{data.activeIssues.length}</span>
            <button onClick={() => navigate({ kind: "areaIssues", areaId })} className="ml-auto text-[12px] text-muted hover:text-ink max-md:h-10 max-md:px-1 max-md:text-[14px]">All issues</button>
          </div>
          <div className="mb-10 overflow-hidden rounded-[12px] bg-surface shadow-[0_0_0_1px_var(--line)]">
            {data.activeIssues.length === 0 ? (
              <div className="px-4 py-4 text-[12.5px] text-faint">Nothing in progress.</div>
            ) : (
              data.activeIssues.map((n) => (
                <button key={n.issue.id} onClick={() => navigate({ kind: "issue", id: n.issue.id })} className="flex h-9 w-full items-center gap-2.5 border-b border-line/60 px-4 text-left text-[13px] max-md:h-12 max-md:text-[15px] last:border-b-0 hover:bg-hover">
                  <StatusIcon status={n.issue.status} />
                  <span className="w-[58px] font-mono text-[11.5px] text-faint">{n.issue.identifier}</span>
                  <span className="min-w-0 flex-1 truncate text-ink">{n.issue.title}</span>
                  {n.projectName && <span className="truncate text-[12px] text-faint max-md:hidden">{n.projectName}</span>}
                </button>
              ))
            )}
          </div>

          <div className="mb-3 flex items-center gap-2">
            <h3 className="text-[13px] font-medium text-ink">Recent decisions</h3>
          </div>
          {data.recentDecisions.length === 0 ? (
            <div className="text-[12.5px] text-faint">No decisions yet.</div>
          ) : (
            <div className="space-y-2">
              {data.recentDecisions.map((c) => (
                <div key={c.id} className="flex gap-3 rounded-[10px] bg-surface px-4 py-3" style={{ boxShadow: "0 0 0 1px var(--line), inset 3px 0 0 #5E6AD2" }}>
                  <Gavel size={14} className="mt-0.5 shrink-0 text-[#5E6AD2]" />
                  <div className="min-w-0 flex-1">
                    <Markdown className="text-[13px]">{c.body}</Markdown>
                    <div className="mt-1.5 flex items-center gap-1.5 text-[11.5px] text-faint">
                      <Avatar actor={c.author} size={14} />
                      {actorName[c.author]} · {relative(c.createdAt)}
                    </div>
                  </div>
                </div>
              ))}
            </div>
          )}
        </motion.div>
      </div>
    </>
  );
}
