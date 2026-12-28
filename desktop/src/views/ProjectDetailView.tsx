import clsx from "clsx";
import { motion } from "motion/react";
import { Archive, Calendar, FileText, Gavel, Hourglass, Plus } from "lucide-react";
import { useEffect, useRef, useState, type ChangeEvent, type KeyboardEvent, type ReactNode } from "react";
import { api } from "../lib/api";
import { relative, shortDate } from "../lib/dates";
import { BRIEF_SECTIONS, PROJECT_STATUSES, parseBrief, projectStatusTitle, serializeBrief } from "../lib/meta";
import { run, useApp, useIsPhone, useQuery } from "../lib/store";
import type { ProjectDetail, ProjectPatch } from "../lib/types";
import { IssueList, patchGroups } from "../components/IssueList";
import { AreaIcon, Avatar, ProgressRing, ProjectStatusIcon } from "../components/icons";
import { Button, DateOverlay, Header, Markdown, Picker, Skeleton, WideLabel } from "../components/ui";
import { CommentComposer, DescriptionEditor, Timeline, autosize } from "./IssueDetailView";

export function ProjectDetailView({ id }: { id: string }) {
  const navigate = useApp((s) => s.navigate);
  const setSheet = useApp((s) => s.setSheet);
  const { data, mutate, error } = useQuery(`project:${id}`, () => api.projectDetail(id));
  const activity = useQuery(`activity:project:${id}`, () => api.activityFor("project", id, 30));

  if (error) return <div className="p-8 text-[13px] text-danger">{error}</div>;
  if (!data) return <Skeleton />;
  const { project, area } = data;

  const patch = (p: ProjectPatch) => {
    mutate((d) => (d ? { ...d, project: { ...d.project, ...(p as object) } } : d));
    return run(() => api.updateProject(id, p), p.name ?? p.appetite ?? undefined);
  };

  return (
    <>
      <Header
        crumbs={[
          {
            label: (
              <span className="flex items-center gap-1.5">
                <AreaIcon icon={area.icon} color={area.color} size={13} />
                {area.name}
              </span>
            ),
            onClick: () => navigate({ kind: "projects", areaId: area.id }),
          },
          { label: project.name },
        ]}
      >
        <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "newIssue", areaId: area.id, projectId: id })}>
          <Plus size={14} className="max-md:size-5" /> <WideLabel>New issue</WideLabel>
        </Button>
        <Button
          size="sm"
          variant="ghost"
          aria-label="Archive"
          onClick={async () => {
            const done = await run(() => api.archiveProject(id));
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
          transition={{ duration: 0.25, ease: [0.2, 0.8, 0.2, 1] }}
          className="mx-auto max-w-[860px] px-10 pb-24 pt-8 max-md:px-4 max-md:pt-5"
        >
          <div className="mb-3 grid h-10 w-10 place-items-center rounded-[10px] bg-alt shadow-[0_0_0_1px_var(--line)]">
            <ProjectStatusIcon status={project.status} size={20} />
          </div>
          <NameEditor value={project.name} onSave={(name) => patch({ name })} />

          <div className="mt-4 flex flex-wrap items-center gap-1.5">
            <Picker
              options={PROJECT_STATUSES.map((s) => ({ value: s, label: projectStatusTitle[s], icon: <ProjectStatusIcon status={s} /> }))}
              value={project.status}
              placeholder="Change status…"
              onSelect={(status) => patch({ status })}
              trigger={
                <button className={chip}>
                  <ProjectStatusIcon status={project.status} />
                  {projectStatusTitle[project.status]}
                </button>
              }
            />
            <InlineChip
              icon={<Hourglass size={13} className="text-muted" />}
              value={project.appetite ?? ""}
              placeholder="Appetite"
              onSave={(v) => patch({ appetite: v.trim() || null })}
            />
            <label className={clsx(chip, "relative")}>
              <Calendar size={13} className="text-muted" />
              <span className={clsx(!project.targetDate && "text-faint")}>
                {project.targetDate ? shortDate(project.targetDate) : "Target date"}
              </span>
              <DateOverlay label="Target date" value={project.targetDate ?? ""} onChange={(v) => patch({ targetDate: v || null })} />
            </label>
            <span className={clsx(chip, "pointer-events-none")}>
              <ProgressRing done={data.done} total={data.total} size={14} />
              <span className="tabular-nums">
                {data.done}/{data.total}
              </span>
              <span className="text-faint">done</span>
            </span>
          </div>

          <Brief detail={data} onSave={async (md, text) => {
            mutate((d) => (d ? { ...d, project: { ...d.project, brief: md } } : d));
            return (await run(() => api.saveBrief(id, md), text)) !== undefined;
          }} />

          <Section title="Issues" count={data.total} action={
            <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "newIssue", areaId: area.id, projectId: id })}>
              <Plus size={13} /> Add issue
            </Button>
          }>
            {data.total === 0 ? (
              <div className="rounded-[10px] px-4 py-5 text-[12.5px] text-faint shadow-[0_0_0_1px_var(--line)]">No issues yet.</div>
            ) : (
              <div className="overflow-hidden rounded-[10px] shadow-[0_0_0_1px_var(--line)] [&_.sticky]:static">
                <IssueList
                  groups={data.issueGroups}
                  showArea={false}
                  compact
                  defaultCollapsed={["done", "canceled"]}
                  onPatch={(iid, p) => mutate((d) => (d ? { ...d, issueGroups: patchGroups(d.issueGroups, iid, p)! } : d))}
                />
              </div>
            )}
          </Section>

          <Section title="Decisions" count={data.decisions.length}>
            {data.decisions.length === 0 ? (
              <div className="text-[12.5px] text-faint">No decisions recorded. Mark a comment as a Decision to log it here.</div>
            ) : (
              <div className="space-y-2">
                {data.decisions.map((c) => (
                  <div key={c.id} className="flex gap-3 rounded-[10px] bg-surface px-4 py-3 shadow-[0_0_0_1px_var(--line)]" style={{ boxShadow: "0 0 0 1px var(--line), inset 3px 0 0 #5E6AD2" }}>
                    <Gavel size={14} className="mt-0.5 shrink-0 text-[#5E6AD2]" />
                    <div className="min-w-0 flex-1">
                      <Markdown className="text-[13px]">{c.body}</Markdown>
                      <div className="mt-1.5 flex items-center gap-1.5 text-[11.5px] text-faint">
                        <Avatar actor={c.author} size={14} />
                        {c.author === "claude" ? "Claude" : "Sami"} · {relative(c.createdAt)}
                      </div>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </Section>

          <Section title="Documents" count={data.docs.length} action={
            <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "newDoc", areaId: area.id, projectId: id })}>
              <Plus size={13} /> New doc
            </Button>
          }>
            {data.docs.length === 0 ? (
              <div className="text-[12.5px] text-faint">No documents.</div>
            ) : (
              <div className="grid gap-2 [grid-template-columns:repeat(auto-fill,minmax(220px,1fr))]">
                {data.docs.map((d) => (
                  <button key={d.id} onClick={() => navigate({ kind: "doc", id: d.id })} className="flex items-center gap-2.5 rounded-[10px] bg-surface px-3 py-2.5 text-left shadow-[0_0_0_1px_var(--line)] transition-colors hover:bg-hover">
                    <FileText size={15} className="shrink-0 text-muted" />
                    <div className="min-w-0">
                      <div className="truncate text-[13px] text-ink">{d.title}</div>
                      <div className="text-[11.5px] text-faint">Updated {relative(d.updatedAt)}</div>
                    </div>
                  </button>
                ))}
              </div>
            )}
          </Section>

          <Section title="Activity">
            <Timeline comments={data.comments.filter((c) => c.kind !== "decision")} activity={activity.data ?? []} createdAt={project.createdAt} />
            <CommentComposer projectId={id} />
          </Section>
        </motion.div>
      </div>
    </>
  );
}

const chip =
  "inline-flex h-[28px] items-center max-md:h-10 max-md:px-3.5 max-md:text-[14px] gap-1.5 rounded-full px-2.5 text-[12.5px] text-ink shadow-[0_0_0_1px_var(--line)] transition-colors hover:bg-hover";

function Section({ title, count, action, children }: { title: string; count?: number; action?: ReactNode; children: ReactNode }) {
  return (
    <section className="mt-10">
      <div className="mb-3 flex items-center gap-2">
        <h3 className="text-[13px] font-medium text-ink">{title}</h3>
        {count !== undefined && <span className="text-[12px] tabular-nums text-faint">{count}</span>}
        <div className="ml-auto">{action}</div>
      </div>
      {children}
    </section>
  );
}

function NameEditor({ value, onSave }: { value: string; onSave: (v: string) => void }) {
  const [text, setText] = useState(value);
  const phone = useIsPhone();
  const area = useRef<HTMLTextAreaElement>(null);
  useEffect(() => setText(value), [value]);
  useEffect(() => autosize(area.current), [text, phone]);
  const props = {
    value: text,
    "aria-label": "Project name",
    onChange: (e: ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => setText(e.target.value),
    onBlur: () => (text.trim() && text.trim() !== value ? onSave(text.trim()) : setText(value)),
    onKeyDown: (e: KeyboardEvent<HTMLInputElement | HTMLTextAreaElement>) => {
      if (e.key !== "Enter") return;
      e.preventDefault();
      e.currentTarget.blur();
    },
    className:
      "title-input w-full bg-transparent text-[26px] max-md:text-[22px] font-semibold tracking-[-0.02em] text-ink outline-none max-md:resize-none max-md:overflow-hidden max-md:leading-[1.25]",
  };
  // Kapealla näytöllä pitkä nimi rivittyy.
  return phone ? <textarea ref={area} rows={1} {...props} /> : <input {...props} />;
}

function InlineChip({ icon, value, placeholder, onSave }: { icon: ReactNode; value: string; placeholder: string; onSave: (v: string) => void }) {
  const [editing, setEditing] = useState(false);
  const [text, setText] = useState(value);
  const ref = useRef<HTMLInputElement>(null);
  useEffect(() => setText(value), [value]);
  useEffect(() => {
    if (editing) ref.current?.select();
  }, [editing]);
  if (!editing)
    return (
      <button className={chip} onClick={() => setEditing(true)}>
        {icon}
        <span className={clsx(!value && "text-faint")}>{value || placeholder}</span>
      </button>
    );
  return (
    <span className={clsx(chip, "shadow-[0_0_0_1px_var(--accent)]")}>
      {icon}
      <input
        ref={ref}
        value={text}
        placeholder="e.g. 2 weeks"
        onChange={(e) => setText(e.target.value)}
        onBlur={() => {
          setEditing(false);
          if (text !== value) onSave(text);
        }}
        onKeyDown={(e) => {
          if (e.key === "Enter") (e.target as HTMLInputElement).blur();
          if (e.key === "Escape") {
            setText(value);
            setEditing(false);
          }
        }}
        className="w-[96px] bg-transparent text-[12.5px] outline-none"
      />
    </span>
  );
}

function Brief({ detail, onSave }: { detail: ProjectDetail; onSave: (md: string, text: string) => Promise<boolean> }) {
  const { sections, extra } = parseBrief(detail.project.brief);
  const filled = BRIEF_SECTIONS.filter((s) => (sections[s] ?? "").trim()).length;
  return (
    <section className="mt-10">
      <div className="mb-3 flex items-center gap-2">
        <h3 className="text-[13px] font-medium text-ink">Brief</h3>
        <span className={clsx("text-[12px] tabular-nums", filled === BRIEF_SECTIONS.length ? "text-success" : "text-faint")}>
          {filled}/{BRIEF_SECTIONS.length}
        </span>
      </div>
      <div className="divide-y divide-line/70 overflow-hidden rounded-[12px] bg-surface shadow-[0_0_0_1px_var(--line),0_1px_2px_rgba(0,0,0,0.03)]">
        {BRIEF_SECTIONS.map((s) => (
          <div key={s} className="grid grid-cols-[132px_minmax(0,1fr)] gap-4 px-4 py-2 max-md:grid-cols-1 max-md:gap-0">
            <div className="pt-[10px] text-[12px] font-medium text-muted">{s}</div>
            <div className="min-w-0">
              <DescriptionEditor
                key={`${detail.project.id}-${s}`}
                value={sections[s] ?? ""}
                placeholder="Not written yet"
                minRows={3}
                inset
                onSave={(v) => onSave(serializeBrief({ ...sections, [s]: v }, extra), v)}
              />
            </div>
          </div>
        ))}
        {extra
          .filter((e) => e.body.trim())
          .map((e, i) => (
            <div key={i} className="grid grid-cols-[132px_minmax(0,1fr)] gap-4 px-4 py-4 max-md:grid-cols-1 max-md:gap-1">
              <div className="text-[12px] font-medium text-muted">{e.title || "Notes"}</div>
              <Markdown className="text-[13px]">{e.body}</Markdown>
            </div>
          ))}
      </div>
    </section>
  );
}
