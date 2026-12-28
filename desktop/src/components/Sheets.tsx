import clsx from "clsx";
import { Box, Calendar, ChevronRight, CornerLeftUp, Hourglass } from "lucide-react";
import { useEffect, useMemo, useRef, useState } from "react";
import { api } from "../lib/api";
import { AREA_COLORS, AREA_ICONS, PROJECT_STATUSES, issueStatusTitle, priorityTitle, projectStatusTitle } from "../lib/meta";
import { run, useApp, useQuery } from "../lib/store";
import type { IssueStatus, Priority, ProjectStatus } from "../lib/types";
import { AreaIcon, PriorityIcon, ProjectStatusIcon, StatusIcon } from "./icons";
import { priorityOptions, statusOptions } from "./IssueList";
import { ConnectionSheet } from "./ConnectionSheet";
import { Button, DateOverlay, Field, Kbd, Picker, Pill, Sheet, inputClass } from "./ui";
import { MOD } from "./Sidebar";
import { shortDate } from "../lib/dates";

export function Sheets() {
  const sheet = useApp((s) => s.sheet);
  const setSheet = useApp((s) => s.setSheet);
  const close = () => setSheet(null);
  return (
    <>
      <NewIssueSheet open={sheet?.kind === "newIssue"} onClose={close} />
      <NewProjectSheet open={sheet?.kind === "newProject"} onClose={close} />
      <AreaSheet open={sheet?.kind === "newArea" || sheet?.kind === "editArea"} onClose={close} />
      <NewDocSheet open={sheet?.kind === "newDoc"} onClose={close} />
      <ConnectClaudeSheet />
      <ConnectionSheet open={sheet?.kind === "connection"} onClose={close} />
    </>
  );
}

function useAreas() {
  return useQuery("sidebar", api.sidebar).data?.areas ?? [];
}

function AreaPicker({ areaId, onChange }: { areaId: string; onChange: (id: string) => void }) {
  const areas = useAreas();
  const area = areas.find((a) => a.id === areaId);
  return (
    <Picker
      options={areas.map((a) => ({ value: a.id, label: a.name, hint: a.key, icon: <AreaIcon icon={a.icon} color={a.color} /> }))}
      value={areaId}
      placeholder="Choose area…"
      onSelect={onChange}
      trigger={
        <button className="inline-flex h-[26px] items-center gap-1.5 rounded-md px-2 text-[12.5px] max-md:h-10 max-md:px-3 font-medium text-ink shadow-[0_0_0_1px_var(--line)] hover:bg-hover">
          {area ? <AreaIcon icon={area.icon} color={area.color} size={13} /> : null}
          {area ? area.key : "Area"}
        </button>
      }
    />
  );
}

function NewIssueSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const sheet = useApp((s) => s.sheet);
  const navigate = useApp((s) => s.navigate);
  const route = useApp((s) => s.route);
  const areas = useAreas();
  const [areaId, setAreaId] = useState("");
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [status, setStatus] = useState<IssueStatus>("todo");
  const [priority, setPriority] = useState<Priority>(0);
  const [projectId, setProjectId] = useState<string | null>(null);
  const [parentId, setParentId] = useState<string | null>(null);
  const [dueDate, setDueDate] = useState<string | null>(null);
  const [another, setAnother] = useState(false);
  const titleRef = useRef<HTMLTextAreaElement>(null);
  const projects = useQuery(`projects:${areaId}`, () => (areaId ? api.projects(areaId) : Promise.resolve([])));

  useEffect(() => {
    if (!open || sheet?.kind !== "newIssue") return;
    const fromRoute =
      route.kind === "area" || route.kind === "areaIssues" ? route.areaId : route.kind === "projects" || route.kind === "docs" ? route.areaId : undefined;
    setAreaId(sheet.areaId ?? fromRoute ?? areas[0]?.id ?? "");
    setTitle("");
    setDescription("");
    setStatus((sheet.status as IssueStatus) ?? "todo");
    setPriority(0);
    setProjectId(sheet.projectId ?? null);
    setParentId(sheet.parentId ?? null);
    setDueDate(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  const project = projects.data?.find((p) => p.id === projectId);
  const area = areas.find((a) => a.id === areaId);

  const submit = async () => {
    if (!title.trim() || !areaId) return;
    const created = await run(() =>
      api.createIssue({
        areaId,
        title: title.trim(),
        description,
        status,
        priority,
        projectId: project ? projectId : null,
        cycleId: null,
        parentId,
        labelIds: [],
        dueDate,
      }),
    );
    if (!created) return;
    if (another) {
      setTitle("");
      setDescription("");
      titleRef.current?.focus();
    } else {
      onClose();
      if (!parentId && !projectId) navigate({ kind: "issue", id: created.id });
    }
  };

  return (
    <Sheet
      open={open}
      onClose={onClose}
      title="New issue"
      width={680}
      breadcrumb={
        <>
          <AreaPicker areaId={areaId} onChange={(id) => (setAreaId(id), setProjectId(null))} />
          <ChevronRight size={13} className="text-faint" />
        </>
      }
    >
      <div
        className="flex min-h-0 flex-1 flex-col"
        onKeyDown={(e) => {
          if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
            e.preventDefault();
            submit();
          }
        }}
      >
        {parentId && (
          <div className="mx-5 mb-1 flex items-center gap-1.5 text-[12px] text-muted">
            <CornerLeftUp size={12} /> Sub-issue
          </div>
        )}
        <div className="flex-1 overflow-y-auto px-5">
          <textarea
            ref={titleRef}
            autoFocus
            rows={1}
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter" && !e.metaKey && !e.ctrlKey) e.preventDefault();
            }}
            placeholder="Issue title"
            className="title-input w-full resize-none bg-transparent text-[18px] font-semibold tracking-[-0.01em] text-ink outline-none placeholder:text-faint"
          />
          <textarea
            value={description}
            rows={5}
            onChange={(e) => setDescription(e.target.value)}
            placeholder="Add description… (Markdown)"
            className="mt-1 w-full resize-none bg-transparent text-[13.5px] leading-relaxed text-ink outline-none placeholder:text-faint"
          />
        </div>
        <div className="flex flex-wrap items-center gap-1.5 px-5 pb-3 pt-1">
          <Picker
            options={statusOptions}
            value={status}
            placeholder="Change status…"
            onSelect={setStatus}
            trigger={
              <Pill>
                <StatusIcon status={status} />
                {issueStatusTitle[status]}
              </Pill>
            }
          />
          <Picker
            options={priorityOptions}
            value={priority}
            placeholder="Set priority…"
            onSelect={setPriority}
            trigger={
              <Pill>
                <PriorityIcon priority={priority} />
                {priority === 0 ? "Priority" : priorityTitle[priority]}
              </Pill>
            }
          />
          <Picker
            options={[
              { value: null as string | null, label: "No project", icon: <Box size={14} className="text-faint" /> },
              ...(projects.data ?? []).map((p) => ({ value: p.id as string | null, label: p.name, icon: <ProjectStatusIcon status={p.status} /> })),
            ]}
            value={projectId}
            placeholder="Set project…"
            onSelect={setProjectId}
            trigger={
              <Pill>
                {project ? <ProjectStatusIcon status={project.status} /> : <Box size={13} className="text-faint" />}
                <span className="truncate">{project?.name ?? "Project"}</span>
              </Pill>
            }
          />
          <label className="relative">
            <Pill type="button" className="pointer-events-none">
              <Calendar size={13} className="text-faint" />
              {dueDate ? shortDate(dueDate) : "Due date"}
            </Pill>
            <DateOverlay label="Due date" value={dueDate ?? ""} onChange={(v) => setDueDate(v || null)} />
          </label>
        </div>
        <div className="flex items-center gap-3 border-t border-line px-5 py-3">
          <label className="flex items-center gap-2 text-[12.5px] text-muted max-md:min-h-10 max-md:text-[14px]">
            <input type="checkbox" checked={another} onChange={(e) => setAnother(e.target.checked)} className="accent-[var(--accent)]" />
            Create more
          </label>
          {!area && <span className="text-[12px] text-danger">Create an area first.</span>}
          <Button variant="primary" className="ml-auto" disabled={!title.trim() || !areaId} onClick={submit}>
            Create issue <Kbd className="border-white/25 bg-white/15 text-white">{MOD}↵</Kbd>
          </Button>
        </div>
      </div>
    </Sheet>
  );
}

function NewProjectSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const sheet = useApp((s) => s.sheet);
  const navigate = useApp((s) => s.navigate);
  const areas = useAreas();
  const [areaId, setAreaId] = useState("");
  const [name, setName] = useState("");
  const [status, setStatus] = useState<ProjectStatus>("shaping");
  const [appetite, setAppetite] = useState("");
  const [target, setTarget] = useState("");

  useEffect(() => {
    if (!open || sheet?.kind !== "newProject") return;
    setAreaId(sheet.areaId ?? areas[0]?.id ?? "");
    setName("");
    setStatus("shaping");
    setAppetite("");
    setTarget("");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  const submit = async () => {
    if (!name.trim() || !areaId) return;
    const p = await run(() =>
      api.createProject({ areaId, name: name.trim(), status, appetite: appetite.trim() || null, targetDate: target || null }),
    );
    if (p) {
      onClose();
      navigate({ kind: "project", id: p.id });
    }
  };

  return (
    <Sheet
      open={open}
      onClose={onClose}
      title="New project"
      width={600}
      breadcrumb={
        <>
          <AreaPicker areaId={areaId} onChange={setAreaId} />
          <ChevronRight size={13} className="text-faint" />
        </>
      }
    >
      <form
        onSubmit={(e) => {
          e.preventDefault();
          submit();
        }}
      >
        <div className="px-5">
          <input
            autoFocus
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Project name"
            className="title-input w-full bg-transparent text-[18px] font-semibold tracking-[-0.01em] text-ink outline-none placeholder:text-faint"
          />
          <p className="mt-1 text-[12.5px] text-faint">A brief with seven sections (Problem, Appetite, Scope…) is created for you.</p>
        </div>
        <div className="flex flex-wrap items-center gap-1.5 px-5 pb-3 pt-4">
          <Picker
            options={PROJECT_STATUSES.map((s) => ({ value: s, label: projectStatusTitle[s], icon: <ProjectStatusIcon status={s} /> }))}
            value={status}
            onSelect={setStatus}
            trigger={
              <Pill type="button">
                <ProjectStatusIcon status={status} />
                {projectStatusTitle[status]}
              </Pill>
            }
          />
          <span className="inline-flex h-[26px] items-center gap-1.5 rounded-md px-2 max-md:h-10 shadow-[0_0_0_1px_var(--line)]">
            <Hourglass size={13} className="text-faint" />
            <input
              value={appetite}
              onChange={(e) => setAppetite(e.target.value)}
              placeholder="Appetite, e.g. 2 weeks"
              className="w-[150px] bg-transparent text-[12.5px] text-ink outline-none placeholder:text-faint"
            />
          </span>
          <label className="relative">
            <Pill type="button" className="pointer-events-none">
              <Calendar size={13} className="text-faint" />
              {target ? shortDate(target) : "Target date"}
            </Pill>
            <DateOverlay label="Target date" value={target} onChange={setTarget} />
          </label>
        </div>
        <div className="flex items-center justify-end gap-2 border-t border-line px-5 py-3">
          <Button type="button" variant="ghost" onClick={onClose}>
            Cancel
          </Button>
          <Button type="submit" variant="primary" disabled={!name.trim() || !areaId}>
            Create project
          </Button>
        </div>
      </form>
    </Sheet>
  );
}

function suggestKey(name: string): string {
  const letters = name
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toUpperCase()
    .replace(/[^A-Z0-9 ]/g, "");
  const words = letters.split(/\s+/).filter(Boolean);
  if (words.length > 1) return words.map((w) => w[0]).join("").slice(0, 5);
  return (words[0] ?? "").slice(0, 4);
}

function AreaSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const sheet = useApp((s) => s.sheet);
  const navigate = useApp((s) => s.navigate);
  const areas = useAreas();
  const editing = sheet?.kind === "editArea" ? areas.find((a) => a.id === sheet.areaId) : undefined;
  const [name, setName] = useState("");
  const [key, setKey] = useState("");
  const [keyTouched, setKeyTouched] = useState(false);
  const [color, setColor] = useState(AREA_COLORS[0]);
  const [icon, setIcon] = useState(AREA_ICONS[0]);

  useEffect(() => {
    if (!open) return;
    setName(editing?.name ?? "");
    setKey(editing?.key ?? "");
    setKeyTouched(!!editing);
    setColor(editing?.color ?? AREA_COLORS[areas.length % AREA_COLORS.length]);
    setIcon(editing?.icon ?? AREA_ICONS[0]);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  const effectiveKey = keyTouched ? key : suggestKey(name);
  const keyValid = useMemo(() => /^[A-Z][A-Z0-9]{1,4}$/.test(effectiveKey), [effectiveKey]);

  const submit = async () => {
    if (!name.trim() || !keyValid) return;
    if (editing) {
      const ok = await run(() => api.updateArea(editing.id, { name: name.trim(), key: effectiveKey, color, icon }));
      if (ok) onClose();
    } else {
      const a = await run(() => api.createArea({ name: name.trim(), key: effectiveKey, color, icon }));
      if (a) {
        onClose();
        navigate({ kind: "area", areaId: a.id });
      }
    }
  };

  return (
    <Sheet open={open} onClose={onClose} title={editing ? "Edit area" : "New area"} width={480}>
      <form
        className="space-y-4 px-5 pb-5"
        onSubmit={(e) => {
          e.preventDefault();
          submit();
        }}
      >
        <div className="flex items-center gap-3">
          <div className="grid h-11 w-11 shrink-0 place-items-center rounded-[11px] transition-colors" style={{ background: `${color}1f`, boxShadow: `inset 0 0 0 1px ${color}40` }}>
            <AreaIcon icon={icon} color={color} size={22} />
          </div>
          <input
            autoFocus
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Area name, e.g. Sisu"
            className="flex-1 bg-transparent text-[18px] font-semibold text-ink outline-none placeholder:text-faint"
          />
        </div>
        <Field label="Key (issue prefix)">
          <input
            value={effectiveKey}
            onChange={(e) => {
              setKeyTouched(true);
              setKey(e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 5));
            }}
            placeholder="SISU"
            className={clsx(inputClass, "font-mono uppercase")}
          />
          <span className="text-[11.5px] text-faint">
            Issues will be numbered <span className="font-mono text-muted">{effectiveKey || "KEY"}-1</span>,{" "}
            <span className="font-mono text-muted">{effectiveKey || "KEY"}-2</span>…
            {editing && ""}
          </span>
        </Field>
        <Field label="Icon">
          <div className="flex flex-wrap gap-1">
            {AREA_ICONS.map((i) => (
              <button
                type="button"
                key={i}
                onClick={() => setIcon(i)}
                className={clsx("grid h-8 w-8 place-items-center rounded-md transition max-md:h-11 max-md:w-11", icon === i ? "bg-selected shadow-[0_0_0_1px_var(--line-strong)]" : "hover:bg-hover")}
              >
                <AreaIcon icon={i} color={icon === i ? color : "var(--muted)"} size={16} />
              </button>
            ))}
          </div>
        </Field>
        <Field label="Color">
          <div className="flex gap-2 max-md:flex-wrap max-md:gap-3">
            {AREA_COLORS.map((c) => (
              <button
                type="button"
                key={c}
                onClick={() => setColor(c)}
                className="grid h-6 w-6 place-items-center rounded-full max-md:h-8 max-md:w-8 transition-transform hover:scale-110"
                style={{ background: c, boxShadow: color === c ? `0 0 0 2px var(--surface), 0 0 0 4px ${c}` : undefined }}
              />
            ))}
          </div>
        </Field>
        <div className="flex justify-end gap-2 pt-1">
          {editing && (
            <Button
              type="button"
              variant="danger"
              className="mr-auto"
              onClick={async () => {
                const done = await run(() => api.archiveArea(editing.id));
                if (done === undefined) return;
                onClose();
                navigate({ kind: "myIssues" });
              }}
            >
              Archive area
            </Button>
          )}
          <Button type="button" variant="ghost" onClick={onClose}>
            Cancel
          </Button>
          <Button type="submit" variant="primary" disabled={!name.trim() || !keyValid}>
            {editing ? "Save" : "Create area"}
          </Button>
        </div>
      </form>
    </Sheet>
  );
}

function NewDocSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const sheet = useApp((s) => s.sheet);
  const navigate = useApp((s) => s.navigate);
  const areas = useAreas();
  const [title, setTitle] = useState("");
  const [areaId, setAreaId] = useState("");
  useEffect(() => {
    if (!open || sheet?.kind !== "newDoc") return;
    setTitle("");
    setAreaId(sheet.areaId ?? areas[0]?.id ?? "");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);
  const submit = async () => {
    if (!title.trim() || sheet?.kind !== "newDoc") return;
    const d = await run(() => api.saveDoc({ areaId: areaId || null, projectId: sheet.projectId ?? null, title: title.trim(), body: "" }));
    if (d) {
      onClose();
      navigate({ kind: "doc", id: d.id });
    }
  };
  return (
    <Sheet
      open={open}
      onClose={onClose}
      title="New document"
      width={520}
      breadcrumb={
        <>
          <AreaPicker areaId={areaId} onChange={setAreaId} />
          <ChevronRight size={13} className="text-faint" />
        </>
      }
    >
      <form
        className="px-5 pb-4"
        onSubmit={(e) => {
          e.preventDefault();
          submit();
        }}
      >
        <input
          autoFocus
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          placeholder="Document title"
          className="title-input w-full bg-transparent text-[18px] font-semibold text-ink outline-none placeholder:text-faint"
        />
        <div className="mt-4 flex justify-end gap-2">
          <Button type="button" variant="ghost" onClick={onClose}>
            Cancel
          </Button>
          <Button type="submit" variant="primary" disabled={!title.trim()}>
            Create document
          </Button>
        </div>
      </form>
    </Sheet>
  );
}

/** Ohjeet Paja-MCP:n kytkemiseen Claude Desktopiin ja Claude Codeen. */
export function ConnectClaudeSheet() {
  const sheet = useApp((s) => s.sheet);
  const setSheet = useApp((s) => s.setSheet);
  const server = useApp((s) => (s.connection?.mode === "server" ? s.connection.url : null));
  const open = sheet?.kind === "connectClaude";
  const [info, setInfo] = useState<Awaited<ReturnType<typeof api.info>>>(null);
  const [copied, setCopied] = useState<string | null>(null);
  useEffect(() => {
    if (open) api.info().then(setInfo).catch(() => setInfo(null));
  }, [open]);
  const isWin = info ? info.platform === "windows" : /Win/.test(navigator.platform);
  const mcp = info?.mcpPath ?? (isWin ? "C:\\Users\\<you>\\AppData\\Local\\Paja\\paja-mcp.exe" : "/Applications/Paja.app/Contents/MacOS/paja-mcp");
  const desktopConfig = JSON.stringify({ mcpServers: { paja: { command: mcp } } }, null, 2);
  const codeCommand = server
    ? `claude mcp add --scope user --transport http paja ${server}/mcp --header "Authorization: Bearer <key>"`
    : `claude mcp add --scope user paja -- "${mcp}"`;
  const configPath = isWin ? "%APPDATA%\\Claude\\claude_desktop_config.json" : "~/Library/Application Support/Claude/claude_desktop_config.json";
  const copy = (id: string, text: string) => {
    navigator.clipboard.writeText(text).then(() => {
      setCopied(id);
      window.setTimeout(() => setCopied(null), 1400);
    });
  };
  const Block = ({ id, text }: { id: string; text: string }) => (
    <div className="group relative">
      <pre className="selectable whitespace-pre-wrap break-all rounded-[8px] bg-alt px-3 py-2.5 font-mono text-[11.5px] leading-relaxed text-ink shadow-[0_0_0_1px_var(--line)]">{text}</pre>
      <Button size="sm" className="absolute right-1.5 top-1.5 opacity-0 transition group-hover:opacity-100 pointer-coarse:static pointer-coarse:mt-2 pointer-coarse:opacity-100" onClick={() => copy(id, text)}>
        {copied === id ? "Copied" : "Copy"}
      </Button>
    </div>
  );
  return (
    <Sheet open={open} onClose={() => setSheet(null)} title="Connect Claude" width={600}>
      <div className="space-y-5 overflow-y-auto px-5 pb-5 text-[13px] text-muted">
        <p>
          {server ? "Paja uses your server, so connect Claude to the same address." : "Paja ships with an MCP server."} Once
          connected, Claude can read and update your areas, projects and issues, and its changes show up in your Inbox.
        </p>
        <div className="space-y-2">
          <div className="font-medium text-ink">Claude Code</div>
          {server && (
            <p>
              Replace <span className="font-mono text-[12px] text-ink">&lt;key&gt;</span> with the server key. If Claude already uses
              this computer’s Paja, remove it first with <span className="selectable font-mono text-[12px] text-ink">claude mcp remove --scope user paja</span>.
            </p>
          )}
          <Block id="code" text={codeCommand} />
        </div>
        {server ? (
          <div className="space-y-2">
            <div className="font-medium text-ink">Claude on the web, phone and desktop</div>
            <p>Add a custom connector in Claude’s settings with this address. Choose “API key” as the sign-in method and send it as “Authorization: Bearer”.</p>
            <Block id="web" text={`${server}/mcp`} />
          </div>
        ) : (
          <div className="space-y-2">
            <div className="font-medium text-ink">Claude Desktop</div>
            <p>
              Add this to <span className="selectable font-mono text-[12px] text-ink">{configPath}</span> and restart Claude:
            </p>
            <Block id="desktop" text={desktopConfig} />
          </div>
        )}
        {info && !server && (
          <p className="text-[12px] text-faint">
            Database: <span className="selectable font-mono">{info.dbPath}</span>
          </p>
        )}
      </div>
    </Sheet>
  );
}
