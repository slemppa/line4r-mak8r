import { CircleDot, Plus } from "lucide-react";
import { useState } from "react";
import { api } from "../lib/api";
import { useApp, useQuery } from "../lib/store";
import type { IssueTab } from "../lib/types";
import { IssueList, patchGroups } from "../components/IssueList";
import { AreaIcon } from "../components/icons";
import { Button, EmptyState, Header, Skeleton, Tabs, WideLabel } from "../components/ui";

export function IssuesView({ areaId }: { areaId?: string }) {
  const storageKey = `paja.tab.${areaId ?? "mine"}`;
  const [tab, setTabState] = useState<IssueTab>(() => (localStorage.getItem(storageKey) as IssueTab) || "active");
  const setTab = (t: IssueTab) => {
    localStorage.setItem(storageKey, t);
    setTabState(t);
  };
  const setSheet = useApp((s) => s.setSheet);
  const navigate = useApp((s) => s.navigate);
  const sidebar = useQuery("sidebar", api.sidebar);
  const area = sidebar.data?.areas.find((a) => a.id === areaId);
  const { data, mutate } = useQuery(`issues:${areaId}:${tab}`, () => api.issues(tab, areaId));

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
                { label: "Issues" },
              ]
            : [{ label: "My issues" }]
        }
      >
        <Tabs
          id={`issues-${areaId ?? "mine"}`}
          value={tab}
          onChange={setTab}
          options={[
            { value: "active", label: "Active" },
            { value: "backlog", label: "Backlog" },
            { value: "all", label: "All" },
          ]}
        />
        <Button size="sm" variant="ghost" onClick={() => setSheet({ kind: "newIssue", areaId })}>
          <Plus size={14} className="max-md:size-5" /> <WideLabel>New issue</WideLabel>
        </Button>
      </Header>
      <div className="flex-1 overflow-y-auto">
        {!data ? (
          <Skeleton />
        ) : (
          <IssueList
            groups={data}
            showArea={!areaId}
            onPatch={(id, p) => mutate((g) => patchGroups(g, id, p))}
            defaultCollapsed={tab === "all" ? ["done", "canceled"] : []}
            emptyState={
              <EmptyState
                icon={<CircleDot size={28} strokeWidth={1.5} />}
                title={tab === "backlog" ? "Backlog is empty" : "No issues here"}
                hint="Issues you and Claude create show up here. Press C to create one."
                action={
                  <Button variant="primary" onClick={() => setSheet({ kind: "newIssue", areaId })}>
                    <Plus size={14} /> New issue
                  </Button>
                }
              />
            }
          />
        )}
      </div>
    </>
  );
}
