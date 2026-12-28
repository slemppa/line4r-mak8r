import * as Dialog from "@radix-ui/react-dialog";
import { Command } from "cmdk";
import {
  Box,
  CircleDot,
  FileText,
  Inbox,
  LayoutGrid,
  Moon,
  PencilRuler,
  Plus,
  RefreshCcw,
  Search,
  SquarePen,
  Sun,
  Server,
} from "lucide-react";
import { useEffect, useState, type ReactNode } from "react";
import { api, isTauri } from "../lib/api";
import { useApp, useQuery, type Route, type Sheet } from "../lib/store";
import type { SearchHit } from "../lib/types";
import { AreaIcon } from "./icons";
import { Kbd } from "./ui";

export function CommandPalette() {
  const open = useApp((s) => s.palette);
  const setOpen = useApp((s) => s.setPalette);
  const navigate = useApp((s) => s.navigate);
  const setSheet = useApp((s) => s.setSheet);
  const setTheme = useApp((s) => s.setTheme);
  const areas = useQuery("sidebar", api.sidebar).data?.areas ?? [];
  const [query, setQuery] = useState("");
  const [hits, setHits] = useState<SearchHit[]>([]);

  useEffect(() => {
    if (!open) setQuery("");
  }, [open]);

  useEffect(() => {
    const q = query.trim();
    if (q.length < 1) {
      setHits([]);
      return;
    }
    let alive = true;
    const t = window.setTimeout(() => {
      api
        .search(q, 12)
        .then((h) => alive && setHits(h))
        .catch(() => alive && setHits([]));
    }, 90);
    return () => {
      alive = false;
      window.clearTimeout(t);
    };
  }, [query]);

  const go = (r: Route) => {
    setOpen(false);
    navigate(r);
  };
  const sheet = (s: Sheet) => {
    setOpen(false);
    // Odota, että paletti sulkeutuu, jotta fokus siirtyy lomakkeelle.
    window.setTimeout(() => setSheet(s), 10);
  };

  return (
    <Dialog.Root open={open} onOpenChange={setOpen}>
      <Dialog.Portal>
        <Dialog.Overlay className="fixed inset-0 z-40 bg-black/20 data-[state=open]:animate-[fade-in_120ms_ease-out] dark:bg-black/45" />
        <Dialog.Content
          className="fixed left-1/2 top-[16vh] z-50 w-[min(640px,calc(100vw-var(--sheet-gap)))] max-md:top-[calc(env(safe-area-inset-top)+8px)] -translate-x-1/2 overflow-hidden rounded-[14px] bg-surface shadow-pop outline-none data-[state=open]:animate-[sheet-in_180ms_cubic-bezier(.2,.8,.2,1)]"
          onKeyDown={(e) => e.stopPropagation()}
        >
          <Dialog.Title className="sr-only">Command menu</Dialog.Title>
          <Dialog.Description className="sr-only">Search issues and projects, or run a command</Dialog.Description>
          <Command loop shouldFilter={true}>
            <div className="flex items-center gap-3 border-b border-line px-4">
              <Search size={16} className="text-faint" />
              <Command.Input
                autoFocus
                value={query}
                onValueChange={setQuery}
                placeholder="Search issues and projects, or type a command…"
                className="h-[52px] min-w-0 flex-1 bg-transparent text-[15px] text-ink outline-none placeholder:text-faint"
              />
              <Kbd>esc</Kbd>
            </div>
            <Command.List className="max-h-[min(420px,60vh)] overflow-y-auto p-1.5 [&_[cmdk-group-heading]]:px-2.5 [&_[cmdk-group-heading]]:pb-1 [&_[cmdk-group-heading]]:pt-2.5 [&_[cmdk-group-heading]]:text-[11.5px] [&_[cmdk-group-heading]]:font-medium [&_[cmdk-group-heading]]:text-faint">
              <Command.Empty className="px-3 py-8 text-center text-[13px] text-faint">No results for “{query}”</Command.Empty>
              {hits.length > 0 && (
                <Command.Group heading="Results">
                  {hits.map((h) => (
                    <Item
                      key={`${h.kind}-${h.id}`}
                      value={`${h.title} ${h.subtitle} ${query}`}
                      icon={h.kind === "issue" ? <CircleDot size={15} /> : <Box size={15} />}
                      hint={h.subtitle}
                      onSelect={() => go(h.kind === "issue" ? { kind: "issue", id: h.id } : { kind: "project", id: h.id })}
                    >
                      {h.title}
                    </Item>
                  ))}
                </Command.Group>
              )}
              <Command.Group heading="Create">
                <Item icon={<SquarePen size={15} />} shortcut="C" onSelect={() => sheet({ kind: "newIssue" })}>
                  New issue
                </Item>
                <Item icon={<Box size={15} />} onSelect={() => sheet({ kind: "newProject" })}>
                  New project
                </Item>
                <Item icon={<Plus size={15} />} onSelect={() => sheet({ kind: "newArea" })}>
                  New area
                </Item>
                <Item icon={<FileText size={15} />} onSelect={() => sheet({ kind: "newDoc" })}>
                  New document
                </Item>
              </Command.Group>
              <Command.Group heading="Go to">
                <Item icon={<Inbox size={15} />} onSelect={() => go({ kind: "inbox" })}>Inbox</Item>
                <Item icon={<CircleDot size={15} />} onSelect={() => go({ kind: "myIssues" })}>My issues</Item>
                <Item icon={<Box size={15} />} onSelect={() => go({ kind: "projects" })}>Projects</Item>
                <Item icon={<PencilRuler size={15} />} onSelect={() => go({ kind: "shaping" })}>Shaping</Item>
                <Item icon={<RefreshCcw size={15} />} onSelect={() => go({ kind: "cycles" })}>Cycles</Item>
                {areas.map((a) => (
                  <Item key={a.id} icon={<AreaIcon icon={a.icon} color={a.color} size={15} />} hint={a.key} onSelect={() => go({ kind: "area", areaId: a.id })}>
                    {a.name}
                  </Item>
                ))}
              </Command.Group>
              <Command.Group heading="Preferences">
                <Item icon={<Sun size={15} />} onSelect={() => (setTheme("light"), setOpen(false))}>Light theme</Item>
                <Item icon={<Moon size={15} />} onSelect={() => (setTheme("dark"), setOpen(false))}>Dark theme</Item>
                <Item icon={<LayoutGrid size={15} />} onSelect={() => (setTheme("system"), setOpen(false))}>Match system theme</Item>
                {isTauri && <Item icon={<Server size={15} />} onSelect={() => sheet({ kind: "connection" })}>Server connection</Item>}
              </Command.Group>
            </Command.List>
          </Command>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}

function Item({
  children,
  icon,
  hint,
  shortcut,
  value,
  onSelect,
}: {
  children: ReactNode;
  icon: ReactNode;
  hint?: string;
  shortcut?: string;
  value?: string;
  onSelect: () => void;
}) {
  return (
    <Command.Item
      value={value}
      onSelect={onSelect}
      className="flex h-10 max-md:h-12 max-md:text-[15px] cursor-default items-center gap-3 rounded-[8px] px-2.5 text-[13.5px] text-ink data-[selected=true]:bg-hover"
    >
      <span className="text-muted">{icon}</span>
      <span className="flex-1 truncate">{children}</span>
      {hint && <span className="max-w-[40%] truncate text-[12px] text-faint">{hint}</span>}
      {shortcut && <Kbd>{shortcut}</Kbd>}
    </Command.Item>
  );
}
