import clsx from "clsx";
import { motion } from "motion/react";
import { Box, CheckCircle2, PencilRuler, Plus } from "lucide-react";
import { useState } from "react";
import { api } from "../lib/api";
import { shortDate } from "../lib/dates";
import { projectStatusTitle } from "../lib/meta";
import { useApp, useQuery } from "../lib/store";
import type { ProjectRow, ProjectStatus } from "../lib/types";
import { AreaIcon, ProgressRing, ProjectStatusIcon } from "../components/icons";
import { Button, EmptyState, Header, Skeleton, Tabs, WideLabel } from "../components/ui";

type Filter = "active" | "planned" | "completed" | "all";
const FILTERS: Record<Filter, ProjectStatus[]> = {
  active: ["inProgress"],
  planned: ["backlog", "shaping", "shaped"],
  completed: ["done", "canceled"],
  all: ["inProgress", "shaped", "shaping", "backlog", "done", "canceled"],
};

export function ProjectsView({ areaId }: { areaId?: string }) {
  const navigate = useApp((s) => s.navigate);
  const setSheet = useApp((s) => s.setSheet);
  const [filter, setFilter] = useState<Filter>("all");
  const sidebar = useQuery("sidebar", api.sidebar);
  const area = sidebar.data?.areas.find((a) => a.id === areaId);
  const { data } = useQuery(`projectRows:${areaId}`, () => api.projectRows(areaId));
  const rows = (data ?? [])
    .filter((r) => FILTERS[filter].includes(r.project.status))
    .sort((a, b) => FILTERS.all.indexOf(a.project.status) - FILTERS.all.indexOf(b.project.status));
  const count = (f: Filter) => (data ?? []).filter((r) => FILTERS[f].includes(r.project.status)).length;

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
                { label: "Projects" },
              ]
            : [{ label: "Projects" }]
        }
      >
        <Tabs
          id="projects"
          value={filter}
          onChange={setFilter}
          options={[
            { value: "all", label: "All", count: count("all") },
            { value: "active", label: "Active", count: count("active") },
            { value: "planned", label: "Planned", count: count("planned") },
            { value: "completed", label: "Completed", count: count("completed") },
          ]}
        />
        <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "newProject", areaId })}>
          <Plus size={14} className="max-md:size-5" /> <WideLabel>New project</WideLabel>
        </Button>
      </Header>
      <div className="flex-1 overflow-y-auto">
        {!data ? (
          <Skeleton />
        ) : rows.length === 0 ? (
          <EmptyState
            icon={<Box size={28} strokeWidth={1.5} />}
            title="No projects"
            hint="Projects collect issues toward one outcome. Shape a brief first, then build."
            action={
              <Button variant="primary" onClick={() => setSheet({ kind: "newProject", areaId })}>
                <Plus size={14} /> New project
              </Button>
            }
          />
        ) : (
          <ProjectTable rows={rows} showArea={!areaId} />
        )}
      </div>
    </>
  );
}

export function ProjectTable({ rows, showArea = true }: { rows: ProjectRow[]; showArea?: boolean }) {
  const navigate = useApp((s) => s.navigate);
  return (
    <div className="pb-6">
      <div className="sticky top-0 z-10 grid h-[32px] grid-cols-[minmax(0,1fr)_120px_100px_90px_120px] items-center gap-4 border-b border-line bg-alt/80 px-5 text-[11.5px] font-medium text-faint backdrop-blur-md max-md:hidden">
        <span>Name</span>
        <span>Status</span>
        <span>Appetite</span>
        <span>Target</span>
        <span>Progress</span>
      </div>
      {rows.map((r, i) => (
        <motion.button
          key={r.project.id}
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          transition={{ delay: Math.min(i * 0.015, 0.2) }}
          onClick={() => navigate({ kind: "project", id: r.project.id })}
          className="grid h-[46px] w-full grid-cols-[minmax(0,1fr)_120px_100px_90px_120px] items-center gap-4 border-b border-line/50 px-5 text-left text-[13px] transition-colors hover:bg-hover max-md:h-14 max-md:grid-cols-[minmax(0,1fr)_auto] max-md:px-4 max-md:text-[15px]"
        >
          <span className="flex min-w-0 items-center gap-2.5">
            <ProjectStatusIcon status={r.project.status} size={15} />
            <span className="truncate font-medium text-ink">{r.project.name}</span>
            {showArea && <span className="shrink-0 truncate text-[12px] text-faint">{r.areaName}</span>}
          </span>
          <span className="text-muted max-md:hidden">{projectStatusTitle[r.project.status]}</span>
          <span className="truncate text-muted max-md:hidden">{r.project.appetite || <span className="text-faint">—</span>}</span>
          <span className="text-muted max-md:hidden">{r.project.targetDate ? shortDate(r.project.targetDate) : <span className="text-faint">—</span>}</span>
          <span className="flex items-center gap-2">
            <ProgressRing done={r.done} total={r.total} />
            <span className="tabular-nums text-muted">
              {r.total === 0 ? <span className="text-faint">No issues</span> : `${Math.round((r.done / r.total) * 100)}%`}
            </span>
          </span>
        </motion.button>
      ))}
    </div>
  );
}

export function ShapingView() {
  const navigate = useApp((s) => s.navigate);
  const setSheet = useApp((s) => s.setSheet);
  const { data } = useQuery("shapingRows", api.shapingRows);
  return (
    <>
      <Header crumbs={[{ label: "Shaping" }]}>
        <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "newProject" })}>
          <Plus size={14} className="max-md:size-5" /> <WideLabel>New project</WideLabel>
        </Button>
      </Header>
      <div className="flex-1 overflow-y-auto">
        {!data ? (
          <Skeleton />
        ) : data.length === 0 ? (
          <EmptyState
            icon={<PencilRuler size={28} strokeWidth={1.5} />}
            title="Nothing being shaped"
            hint="Projects in Shaping or Shaped show up here with how complete their brief is."
          />
        ) : (
          <div className="mx-auto grid max-w-[980px] gap-3 p-6 [grid-template-columns:repeat(auto-fill,minmax(min(290px,100%),1fr))] max-md:p-4">
            {data.map((r, i) => {
              const { filled, total } = r.readiness;
              const complete = filled === total;
              return (
                <motion.button
                  key={r.project.id}
                  initial={{ opacity: 0, y: 6 }}
                  animate={{ opacity: 1, y: 0 }}
                  transition={{ delay: i * 0.03, duration: 0.3, ease: [0.2, 0.8, 0.2, 1] }}
                  onClick={() => navigate({ kind: "project", id: r.project.id })}
                  className="group flex flex-col gap-3 rounded-[12px] bg-surface p-4 text-left shadow-[0_0_0_1px_var(--line),0_1px_2px_rgba(0,0,0,0.03)] transition-[box-shadow,transform] duration-200 hover:-translate-y-px hover:shadow-[0_0_0_1px_var(--line-strong),0_8px_24px_-8px_rgba(0,0,0,0.12)]"
                >
                  <div className="flex items-center gap-2">
                    <ProjectStatusIcon status={r.project.status} size={15} />
                    <span className="text-[12px] text-faint">{r.areaName}</span>
                    <span className="ml-auto text-[11.5px] font-medium text-muted">{projectStatusTitle[r.project.status]}</span>
                  </div>
                  <div className="text-[14px] font-medium leading-snug text-ink max-md:text-[15px]">{r.project.name}</div>
                  <div className="mt-auto">
                    <div className="mb-1.5 flex items-center gap-1.5 text-[12px]">
                      {complete ? (
                        <span className="flex items-center gap-1 font-medium text-success">
                          <CheckCircle2 size={13} /> Brief is complete
                        </span>
                      ) : (
                        <span className="text-muted">
                          <span className="tabular-nums text-ink">{filled}/{total}</span> sections filled
                        </span>
                      )}
                      {r.project.appetite && <span className="ml-auto text-faint">{r.project.appetite}</span>}
                    </div>
                    <div className="flex gap-1">
                      {Array.from({ length: total }).map((_, k) => (
                        <span
                          key={k}
                          className={clsx("h-1 flex-1 rounded-full transition-colors", k < filled ? "" : "bg-line")}
                          style={k < filled ? { background: complete ? "var(--success)" : "#8B5CF6" } : undefined}
                        />
                      ))}
                    </div>
                  </div>
                </motion.button>
              );
            })}
          </div>
        )}
      </div>
    </>
  );
}
