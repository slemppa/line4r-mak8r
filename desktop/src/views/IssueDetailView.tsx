import clsx from "clsx";
import { motion } from "motion/react";
import {
  Archive,
  Box,
  Calendar,
  CornerLeftUp,
  Flag,
  Gavel,
  MessageSquare,
  Plus,
  RefreshCcw,
  Tag,
  TrendingUp,
  X,
} from "lucide-react";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { api } from "../lib/api";
import { dateTime, relative, shortDate } from "../lib/dates";
import { issueStatusTitle, priorityTitle } from "../lib/meta";
import { run, useApp, useIsPhone, useQuery } from "../lib/store";
import type { ActivityItem, Comment, CommentKind, IssueDetail, IssuePatch } from "../lib/types";
import { priorityOptions, shortcutsBlocked, statusOptions, updateIssue } from "../components/IssueList";
import { AreaIcon, Avatar, PriorityIcon, ProjectStatusIcon, StatusIcon } from "../components/icons";
import { Button, DateOverlay, Header, Kbd, Markdown, Picker, Skeleton, WideLabel } from "../components/ui";
import { MOD } from "../components/Sidebar";

export function IssueDetailView({ id }: { id: string }) {
  const navigate = useApp((s) => s.navigate);
  const { data, mutate, error } = useQuery(`issue:${id}`, () => api.issueDetail(id));
  const activity = useQuery(`activity:issue:${id}`, () => api.activityFor("issue", id, 30));
  const setPicker = useApp((s) => s.setPicker);
  const picker = useApp((s) => s.picker);
  const phone = useIsPhone();

  const patch = (p: IssuePatch) =>
    updateIssue(id, p, () =>
      mutate((d) => (d ? { ...d, node: { ...d.node, issue: { ...d.node.issue, ...(p as object) } } } : d)),
    );

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (shortcutsBlocked(e) || e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key === "s") {
        e.preventDefault();
        setPicker({ kind: "status", issueId: id });
      } else if (e.key === "p") {
        e.preventDefault();
        setPicker({ kind: "priority", issueId: id });
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [id, setPicker]);

  if (error) return <div className="p-8 text-[13px] text-danger">{error}</div>;
  if (!data) return <Skeleton />;
  const { node, area } = data;
  const issue = node.issue;
  const properties = (
    <PropertyPanel
      detail={data}
      patch={patch}
      statusOpen={picker?.kind === "status" && picker.issueId === id}
      priorityOpen={picker?.kind === "priority" && picker.issueId === id}
      setPickerOpen={(kind, open) => setPicker(open ? { kind, issueId: id } : null)}
    />
  );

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
            onClick: () => navigate({ kind: "areaIssues", areaId: area.id }),
          },
          ...(issue.projectId && node.projectName
            ? [{ label: node.projectName, onClick: () => navigate({ kind: "project", id: issue.projectId! }) }]
            : []),
          { label: <span className="font-mono text-[12px]">{issue.identifier}</span> },
        ]}
      >
        <Button
          size="sm"
          variant="ghost"
          onClick={async () => {
            if (issue.archivedAt) await run(() => api.restoreIssue(id));
            else {
              const done = await run(() => api.archiveIssue(id));
              if (done !== undefined) useApp.getState().back();
            }
          }}
        >
          <Archive size={13} className="max-md:size-[18px]" /> <WideLabel>{issue.archivedAt ? "Restore" : "Archive"}</WideLabel>
        </Button>
      </Header>
      <div className="flex min-h-0 flex-1">
        <div className="min-w-0 flex-1 overflow-y-auto">
          <motion.div
            key={id}
            initial={{ opacity: 0, y: 4 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.25, ease: [0.2, 0.8, 0.2, 1] }}
            className="mx-auto max-w-[760px] px-10 pb-24 pt-8 max-md:px-4 max-md:pt-5"
          >
            {data.parent && (
              <button
                onClick={() => navigate({ kind: "issue", id: data.parent!.id })}
                className="mb-3 flex items-center gap-1.5 rounded-md text-left text-[12.5px] text-muted hover:text-ink max-md:min-h-10"
              >
                <CornerLeftUp size={13} />
                <span className="font-mono text-[11.5px] text-faint">{data.parent.identifier}</span>
                {data.parent.title}
              </button>
            )}
            {issue.archivedAt && (
              <div className="mb-4 rounded-lg bg-alt px-3 py-2 text-[12.5px] text-muted shadow-[0_0_0_1px_var(--line)]">
                This issue is archived.
              </div>
            )}
            <TitleEditor key={`t-${issue.id}`} value={issue.title} onSave={(title) => patch({ title })} />
            {phone && <div className="mt-3">{properties}</div>}
            <DescriptionEditor key={`d-${issue.id}`} value={issue.description} onSave={async (description) => (await patch({ description })) !== undefined} />

            <SubIssues detail={data} />

            <div className="mt-10 border-t border-line pt-6">
              <h3 className="mb-4 text-[13px] font-medium text-ink">Activity</h3>
              <Timeline comments={data.comments} activity={activity.data ?? []} createdAt={issue.createdAt} />
              <CommentComposer issueId={id} />
            </div>
          </motion.div>
        </div>

        {!phone && <aside className="w-[264px] shrink-0 overflow-y-auto border-l border-line px-4 py-5">{properties}</aside>}
      </div>
    </>
  );
}

function TitleEditor({ value, onSave }: { value: string; onSave: (v: string) => void }) {
  const [text, setText] = useState(value);
  const ref = useRef<HTMLTextAreaElement>(null);
  useEffect(() => setText(value), [value]);
  useEffect(() => autosize(ref.current), [text]);
  const commit = () => {
    const t = text.trim();
    if (t && t !== value) onSave(t);
    else setText(value);
  };
  return (
    <textarea
      ref={ref}
      rows={1}
      value={text}
      onChange={(e) => setText(e.target.value)}
      onBlur={commit}
      onKeyDown={(e) => {
        if (e.key === "Enter") {
          e.preventDefault();
          (e.target as HTMLTextAreaElement).blur();
        }
        if (e.key === "Escape") {
          setText(value);
          (e.target as HTMLTextAreaElement).blur();
        }
      }}
      className="title-input w-full resize-none overflow-hidden bg-transparent text-[24px] max-md:text-[22px] font-semibold leading-[1.25] tracking-[-0.02em] text-ink outline-none placeholder:text-faint"
      placeholder="Issue title"
    />
  );
}

export function autosize(el: HTMLTextAreaElement | null) {
  if (!el) return;
  el.style.height = "auto";
  el.style.height = `${el.scrollHeight}px`;
}

export function DescriptionEditor({
  value,
  onSave,
  placeholder = "Add description…",
  minRows = 6,
  inset = false,
}: {
  value: string;
  /** Palauttaa false, jos tallennus epäonnistui. Silloin editori ja teksti jäävät auki. */
  onSave: (v: string) => Promise<boolean>;
  placeholder?: string;
  minRows?: number;
  /** Taulukkosolussa: ei ylämarginaalia. */
  inset?: boolean;
}) {
  const [editing, setEditing] = useState(false);
  const [saving, setSaving] = useState(false);
  const [text, setText] = useState(value);
  const ref = useRef<HTMLTextAreaElement>(null);
  useEffect(() => {
    if (!editing) setText(value);
  }, [value, editing]);
  useEffect(() => {
    if (editing && ref.current) {
      autosize(ref.current);
      ref.current.focus();
    }
  }, [editing]);
  useEffect(() => autosize(ref.current), [text]);

  const save = async () => {
    if (saving) return;
    if (text !== value) {
      setSaving(true);
      const ok = await onSave(text);
      setSaving(false);
      if (!ok) return;
    }
    setEditing(false);
  };

  if (!editing) {
    return (
      <div
        onClick={(e) => {
          if ((e.target as HTMLElement).closest("a")) return;
          if (window.getSelection()?.toString()) return;
          setEditing(true);
        }}
        className={clsx("group -mx-3 min-h-[40px] cursor-text rounded-lg px-3 py-2 transition-colors hover:bg-hover/60", !inset && "mt-3")}
      >
        {value.trim() ? (
          <Markdown>{value}</Markdown>
        ) : (
          <span className="text-[13.5px] text-faint">{placeholder}</span>
        )}
      </div>
    );
  }

  return (
    <div className={clsx("-mx-3 rounded-lg bg-surface p-3", !inset && "mt-3")} style={{ boxShadow: "0 0 0 1px var(--accent), 0 0 0 4px color-mix(in srgb, var(--accent) 12%, transparent)" }} >
      <textarea
        ref={ref}
        value={text}
        rows={minRows}
        readOnly={saving}
        onChange={(e) => setText(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
            e.preventDefault();
            save();
          }
          if (e.key === "Escape") {
            e.preventDefault();
            e.stopPropagation();
            setText(value);
            setEditing(false);
          }
        }}
        placeholder="Write in Markdown…"
        className="w-full resize-none bg-transparent font-mono text-[12.5px] leading-[1.7] text-ink outline-none placeholder:text-faint"
      />
      <div className="mt-2 flex items-center gap-2">
        <span className="text-[11.5px] text-faint">Markdown supported</span>
        <div className="ml-auto flex items-center gap-1.5">
          <Button size="sm" variant="ghost" onClick={() => (setText(value), setEditing(false))}>
            Cancel
          </Button>
          <Button size="sm" variant="primary" disabled={saving} onClick={save}>
            Save <Kbd className="border-white/25 bg-white/15 text-white">{MOD}↵</Kbd>
          </Button>
        </div>
      </div>
    </div>
  );
}

function SubIssues({ detail }: { detail: IssueDetail }) {
  const navigate = useApp((s) => s.navigate);
  const setSheet = useApp((s) => s.setSheet);
  const issue = detail.node.issue;
  const children = detail.children;
  const done = children.filter((c) => c.issue.status === "done").length;
  return (
    <div className="mt-8">
      <div className="mb-2 flex items-center gap-2">
        <h3 className="text-[13px] font-medium text-ink">Sub-issues</h3>
        {children.length > 0 && (
          <span className="text-[12px] tabular-nums text-faint">
            {done}/{children.length}
          </span>
        )}
        <Button
          size="sm"
          variant="ghost"
          className="ml-auto"
          onClick={() => setSheet({ kind: "newIssue", areaId: issue.areaId, parentId: issue.id, projectId: issue.projectId ?? undefined })}
        >
          <Plus size={13} /> New sub-issue
        </Button>
      </div>
      {children.length > 0 && (
        <div className="overflow-hidden rounded-[10px] shadow-[0_0_0_1px_var(--line)]">
          {children.map((c) => (
            <button
              key={c.issue.id}
              onClick={() => navigate({ kind: "issue", id: c.issue.id })}
              className="flex h-9 w-full items-center gap-2.5 border-b border-line/60 px-3 text-left text-[13px] max-md:h-12 max-md:text-[15px] last:border-b-0 hover:bg-hover"
            >
              <PriorityIcon priority={c.issue.priority} />
              <span className="w-[58px] font-mono text-[11.5px] text-faint">{c.issue.identifier}</span>
              <StatusIcon status={c.issue.status} />
              <span className={clsx("min-w-0 flex-1 truncate", c.issue.status === "done" ? "text-muted" : "text-ink")}>{c.issue.title}</span>
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

const kindMeta: Record<CommentKind, { label: string; icon: ReactNode; tint: string }> = {
  note: { label: "Comment", icon: <MessageSquare size={12} />, tint: "" },
  decision: { label: "Decision", icon: <Gavel size={12} />, tint: "#5E6AD2" },
  progress: { label: "Progress", icon: <TrendingUp size={12} />, tint: "#4CB782" },
};

export function Timeline({ comments, activity, createdAt }: { comments: Comment[]; activity: ActivityItem[]; createdAt?: string }) {
  type Entry = { at: string; comment?: Comment; act?: ActivityItem };
  const entries: Entry[] = [
    ...comments.map((c) => ({ at: c.createdAt, comment: c })),
    ...activity.filter((a) => !/comment/i.test(a.summary)).map((a) => ({ at: a.createdAt, act: a })),
  ].sort((a, b) => a.at.localeCompare(b.at));

  return (
    <div className="relative space-y-3">
      {createdAt && activity.length === 0 && (
        <div className="flex items-center gap-2.5 pl-1 text-[12px] text-faint">
          <span className="grid h-[18px] w-[18px] place-items-center">
            <span className="h-1.5 w-1.5 rounded-full bg-line-strong" />
          </span>
          Created {relative(createdAt)}
        </div>
      )}
      {entries.map((e) =>
        e.comment ? (
          <CommentCard key={e.comment.id} comment={e.comment} />
        ) : (
          <div key={e.act!.id} className="flex items-center gap-2.5 pl-1 text-[12px] text-muted">
            <Avatar actor={e.act!.actor} size={18} />
            <span className="min-w-0 flex-1 truncate max-md:whitespace-normal">
              <span className="font-medium text-ink">{e.act!.actor === "claude" ? "Claude" : "Sami"}</span>{" "}
              {e.act!.displaySummary}
            </span>
            <span className="shrink-0 text-faint" title={dateTime(e.act!.createdAt)}>
              {relative(e.act!.createdAt)}
            </span>
          </div>
        ),
      )}
    </div>
  );
}

function CommentCard({ comment }: { comment: Comment }) {
  const meta = kindMeta[comment.kind];
  return (
    <motion.div
      layout
      initial={{ opacity: 0, y: 4 }}
      animate={{ opacity: 1, y: 0 }}
      className="rounded-[10px] bg-surface px-4 py-3 shadow-[0_0_0_1px_var(--line),0_1px_2px_rgba(0,0,0,0.03)]"
      style={meta.tint ? { boxShadow: `0 0 0 1px ${meta.tint}55, inset 3px 0 0 ${meta.tint}` } : undefined}
    >
      <div className="mb-1.5 flex items-center gap-2 text-[12px]">
        <Avatar actor={comment.author} size={18} />
        <span className="font-medium text-ink">{comment.author === "claude" ? "Claude" : "Sami"}</span>
        {comment.kind !== "note" && (
          <span className="inline-flex items-center gap-1 rounded-full px-1.5 py-px text-[11px] font-medium" style={{ color: meta.tint, background: `${meta.tint}1a` }}>
            {meta.icon}
            {meta.label}
          </span>
        )}
        <span className="text-faint" title={dateTime(comment.createdAt)}>
          {relative(comment.createdAt)}
        </span>
      </div>
      <Markdown className="text-[13px]">{comment.body}</Markdown>
    </motion.div>
  );
}

export function CommentComposer({ issueId, projectId }: { issueId?: string; projectId?: string }) {
  const [body, setBody] = useState("");
  const [kind, setKind] = useState<CommentKind>("note");
  const [busy, setBusy] = useState(false);
  const ref = useRef<HTMLTextAreaElement>(null);
  useEffect(() => autosize(ref.current), [body]);
  const submit = async () => {
    if (!body.trim() || busy) return;
    setBusy(true);
    const ok = await run(() => api.addComment({ issueId, projectId, body: body.trim(), kind }));
    setBusy(false);
    if (ok) {
      setBody("");
      setKind("note");
    }
  };
  return (
    <div className="mt-5 rounded-[10px] bg-surface p-3 shadow-[0_0_0_1px_var(--line)] transition-shadow focus-within:shadow-[0_0_0_1px_var(--line-strong),0_2px_8px_rgba(0,0,0,0.05)]">
      <textarea
        ref={ref}
        value={body}
        rows={2}
        onChange={(e) => setBody(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
            e.preventDefault();
            submit();
          }
        }}
        placeholder="Write a comment…"
        className="w-full resize-none bg-transparent text-[13px] leading-relaxed text-ink outline-none placeholder:text-faint"
      />
      <div className="mt-1 flex items-center gap-1 max-md:flex-wrap max-md:gap-0.5">
        {(Object.keys(kindMeta) as CommentKind[]).map((k) => (
          <button
            key={k}
            onClick={() => setKind(k)}
            className={clsx(
              "inline-flex h-6 items-center gap-1 rounded-md px-2 text-[12px] transition-colors max-md:h-10",
              kind === k ? "bg-selected text-ink" : "text-faint hover:bg-hover hover:text-muted",
            )}
          >
            {kindMeta[k].icon}
            {kindMeta[k].label}
          </button>
        ))}
        <Button size="sm" variant={body.trim() ? "primary" : "secondary"} className="ml-auto" disabled={!body.trim() || busy} onClick={submit}>
          Comment
        </Button>
      </div>
    </div>
  );
}

function PropRow({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex min-h-[32px] min-w-0 items-center gap-2">
      <span className="w-[76px] shrink-0 text-[12px] text-faint max-md:sr-only">{label}</span>
      <div className="min-w-0 flex-1">{children}</div>
    </div>
  );
}

const propButton =
  "flex h-[28px] w-full min-w-0 max-md:h-10 max-md:text-[14px] max-md:shadow-[0_0_0_1px_var(--line)] items-center gap-2 rounded-md px-2 text-left text-[13px] text-ink transition-colors hover:bg-hover";

function PropertyPanel({
  detail,
  patch,
  statusOpen,
  priorityOpen,
  setPickerOpen,
}: {
  detail: IssueDetail;
  patch: (p: IssuePatch) => void;
  statusOpen: boolean;
  priorityOpen: boolean;
  setPickerOpen: (kind: "status" | "priority", open: boolean) => void;
}) {
  const navigate = useApp((s) => s.navigate);
  const issue = detail.node.issue;
  const project = detail.projects.find((p) => p.id === issue.projectId);
  const cycle = detail.cycles.find((c) => c.id === issue.cycleId);
  const labels = detail.labels.filter((l) => issue.labelIds.includes(l.id));
  const [newLabel, setNewLabel] = useState("");

  return (
    <div className="space-y-0.5 max-md:grid max-md:grid-cols-2 max-md:gap-2 max-md:space-y-0">
      <PropRow label="Status">
        <Picker
          open={statusOpen}
          onOpenChange={(o) => setPickerOpen("status", o)}
          options={statusOptions}
          value={issue.status}
          placeholder="Change status…"
          onSelect={(s) => patch({ status: s })}
          trigger={
            <button className={propButton}>
              <StatusIcon status={issue.status} />
              {issueStatusTitle[issue.status]}
            </button>
          }
        />
      </PropRow>
      <PropRow label="Priority">
        <Picker
          open={priorityOpen}
          onOpenChange={(o) => setPickerOpen("priority", o)}
          options={priorityOptions}
          value={issue.priority}
          placeholder="Set priority…"
          onSelect={(p) => patch({ priority: p })}
          trigger={
            <button className={propButton}>
              <PriorityIcon priority={issue.priority} />
              {priorityTitle[issue.priority]}
            </button>
          }
        />
      </PropRow>
      <PropRow label="Project">
        <Picker
          options={[
            { value: null as string | null, label: "No project", icon: <Box size={14} className="text-faint" /> },
            ...detail.projects.map((p) => ({ value: p.id as string | null, label: p.name, icon: <ProjectStatusIcon status={p.status} /> })),
          ]}
          value={issue.projectId}
          placeholder="Set project…"
          onSelect={(projectId) => patch({ projectId })}
          trigger={
            <button className={propButton}>
              {project ? <ProjectStatusIcon status={project.status} /> : <Box size={14} className="text-faint" />}
              <span className={clsx("truncate", !project && "text-faint")}>{project?.name ?? "Add to project"}</span>
            </button>
          }
        />
      </PropRow>
      <PropRow label="Cycle">
        <Picker
          options={[
            { value: null as string | null, label: "No cycle", icon: <RefreshCcw size={13} className="text-faint" /> },
            ...detail.cycles.map((c) => ({
              value: c.id as string | null,
              label: c.name,
              hint: shortDate(c.startsOn),
              icon: <RefreshCcw size={13} className="text-muted" />,
            })),
          ]}
          value={issue.cycleId}
          placeholder="Set cycle…"
          onSelect={(cycleId) => patch({ cycleId })}
          trigger={
            <button className={propButton}>
              <RefreshCcw size={13} className={cycle ? "text-muted" : "text-faint"} />
              <span className={clsx("truncate", !cycle && "text-faint")}>{cycle?.name ?? "Add to cycle"}</span>
            </button>
          }
        />
      </PropRow>
      <PropRow label="Labels">
        <Picker
          multi
          selected={issue.labelIds}
          options={detail.labels.map((l) => ({
            value: l.id,
            label: l.name,
            icon: <span className="h-2 w-2 rounded-full" style={{ background: l.color }} />,
          }))}
          placeholder="Add labels…"
          onSelect={(lid) =>
            patch({ labelIds: issue.labelIds.includes(lid) ? issue.labelIds.filter((x) => x !== lid) : [...issue.labelIds, lid] })
          }
          footer={
            <form
              className="flex items-center gap-1.5 border-t border-line p-1.5"
              onSubmit={async (e) => {
                e.preventDefault();
                const name = newLabel.trim();
                if (!name) return;
                const colors = ["#5e6ad2", "#8b5cf6", "#ec4899", "#ef4444", "#f59e0b", "#4cb782", "#3b82f6"];
                const label = await run(() => api.createLabel(name, colors[Math.floor(Math.random() * colors.length)]));
                if (!label) return;
                patch({ labelIds: [...issue.labelIds, label.id] });
                setNewLabel("");
              }}
            >
              <Tag size={13} className="ml-1 text-faint" />
              <input
                value={newLabel}
                onChange={(e) => setNewLabel(e.target.value)}
                onKeyDown={(e) => e.stopPropagation()}
                placeholder="New label…"
                className="h-7 flex-1 bg-transparent text-[12.5px] text-ink outline-none placeholder:text-faint"
              />
            </form>
          }
          trigger={
            <button className={clsx(propButton, "h-auto min-h-[28px] flex-wrap py-1 max-md:h-auto max-md:min-h-10")}>
              {labels.length === 0 && (
                <>
                  <Tag size={13} className="text-faint" />
                  <span className="text-faint">Add label</span>
                </>
              )}
              {labels.map((l) => (
                <span key={l.id} className="inline-flex h-[20px] items-center gap-1.5 rounded-full px-2 text-[11.5px] shadow-[0_0_0_1px_var(--line)]">
                  <span className="h-[7px] w-[7px] rounded-full" style={{ background: l.color }} />
                  {l.name}
                </span>
              ))}
            </button>
          }
        />
      </PropRow>
      <PropRow label="Due date">
        <div className="group relative flex items-center">
          <label className={clsx(propButton, "relative cursor-default")}>
            <Calendar size={13} className={issue.dueDate ? "text-muted" : "text-faint"} />
            <span className={clsx(!issue.dueDate && "text-faint")}>{issue.dueDate ? shortDate(issue.dueDate) : "Set due date"}</span>
            <DateOverlay label="Due date" value={issue.dueDate ?? ""} onChange={(v) => patch({ dueDate: v || null })} />
          </label>
          {issue.dueDate && (
            <button onClick={() => patch({ dueDate: null })} aria-label="Clear due date" className="absolute right-1 grid h-5 w-5 place-items-center rounded text-faint opacity-0 pointer-coarse:opacity-100 max-md:right-0 max-md:h-10 max-md:w-10 hover:bg-hover hover:text-ink group-hover:opacity-100">
              <X size={12} />
            </button>
          )}
        </div>
      </PropRow>
      <PropRow label="Area">
        <button className={propButton} onClick={() => navigate({ kind: "area", areaId: detail.area.id })}>
          <AreaIcon icon={detail.area.icon} color={detail.area.color} size={13} />
          <span className="truncate">{detail.area.name}</span>
        </button>
      </PropRow>

      <div className="!mt-5 space-y-1.5 max-md:hidden border-t border-line pt-4 text-[12px] text-faint">
        <div className="flex justify-between"><span>Created</span><span className="text-muted">{dateTime(issue.createdAt)}</span></div>
        <div className="flex justify-between"><span>Updated</span><span className="text-muted">{relative(issue.updatedAt)}</span></div>
        {issue.completedAt && (
          <div className="flex justify-between"><span>Completed</span><span className="text-muted">{dateTime(issue.completedAt)}</span></div>
        )}
      </div>
      <div className="!mt-4 flex items-center max-md:hidden gap-1.5 text-[11.5px] text-faint">
        <Flag size={11} /> <Kbd>S</Kbd> status <Kbd>P</Kbd> priority
      </div>
    </div>
  );
}

