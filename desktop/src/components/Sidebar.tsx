import * as Dialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import { AnimatePresence, motion } from "motion/react";
import {
  ChevronRight,
  CircleDot,
  FileText,
  Inbox,
  Layers,
  LogOut,
  Moon,
  PencilRuler,
  Plus,
  Search,
  SquarePen,
  Sun,
  SunMoon,
  Box,
  RefreshCcw,
  Server,
} from "lucide-react";
import type { ReactNode } from "react";
import { api, isTauri, session } from "../lib/api";
import { run, useApp, useIsPhone, useQuery, type Route } from "../lib/store";
import { AreaIcon, ClaudeMark } from "./icons";
import { Kbd, spring } from "./ui";

const isMac = typeof navigator !== "undefined" && /Mac/.test(navigator.platform);
export const MOD = isMac ? "⌘" : "Ctrl";

function routeMatches(route: Route, target: Route): boolean {
  if (route.kind !== target.kind) return false;
  return JSON.stringify(route) === JSON.stringify(target);
}

function NavItem({
  icon,
  label,
  target,
  count,
  badge,
  indent = false,
}: {
  icon: ReactNode;
  label: string;
  target: Route;
  count?: number;
  badge?: boolean;
  indent?: boolean;
}) {
  const route = useApp((s) => s.route);
  const navigate = useApp((s) => s.navigate);
  const active = routeMatches(route, target);
  return (
    <button
      onClick={() => navigate(target)}
      className={clsx(
        "no-drag group relative flex h-[28px] w-full items-center gap-2.5 rounded-[7px] pr-2 text-[13px] transition-colors max-md:h-11 max-md:text-[15px]",
        indent ? "pl-[30px]" : "pl-2",
        active ? "text-ink" : "text-muted hover:bg-hover hover:text-ink",
      )}
    >
      {active && (
        <motion.span
          layoutId="sidebar-active"
          transition={spring}
          className="absolute inset-0 rounded-[7px] bg-selected"
        />
      )}
      <span className={clsx("relative grid w-4 place-items-center", active ? "text-ink" : "text-faint group-hover:text-muted")}>
        {icon}
      </span>
      <span className="relative flex-1 truncate text-left">{label}</span>
      {count !== undefined && count > 0 && (
        <span
          className={clsx(
            "relative min-w-[18px] rounded-full px-1.5 text-center text-[11px] font-medium tabular-nums",
            badge ? "bg-accent text-white" : "text-faint",
          )}
        >
          {count}
        </span>
      )}
    </button>
  );
}

function SectionTitle({ children, action }: { children: ReactNode; action?: ReactNode }) {
  return (
    <div className="group flex h-7 items-center px-2 pt-3 max-md:mt-2 max-md:h-10 max-md:pr-0 max-md:pt-0 text-[11.5px] font-medium text-faint">
      <span className="flex-1">{children}</span>
      {action}
    </div>
  );
}

/** Leveällä näytöllä kiinteä palkki, puhelimessa valikko, joka avautuu yläpalkin napista. */
export function Sidebar() {
  const phone = useIsPhone();
  const menu = useApp((s) => s.menu);
  const setMenu = useApp((s) => s.setMenu);
  if (!phone) return <SidebarContent />;
  return (
    <Dialog.Root open={menu} onOpenChange={setMenu}>
      <Dialog.Portal>
        <Dialog.Overlay className="fixed inset-0 z-40 bg-black/25 data-[state=open]:animate-[fade-in_160ms_ease-out] dark:bg-black/50" />
        <Dialog.Content
          className="fixed inset-y-0 left-0 z-50 w-[min(320px,86vw)] bg-bg pb-[env(safe-area-inset-bottom)] pl-[env(safe-area-inset-left)] pt-[env(safe-area-inset-top)] shadow-pop outline-none data-[state=open]:animate-[menu-in_220ms_cubic-bezier(.2,.8,.2,1)]"
          onOpenAutoFocus={(e) => e.preventDefault()}
        >
          <Dialog.Title className="sr-only">Menu</Dialog.Title>
          <Dialog.Description className="sr-only">Views and areas</Dialog.Description>
          <SidebarContent />
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}

async function signOut() {
  if ((await run(session.signOut)) === undefined) return;
  // Uusi lataus tyhjentää muistista kaiken haetun datan.
  localStorage.removeItem("paja.route");
  window.location.reload();
}

function SidebarContent() {
  const revision = useApp((s) => s.revision);
  const { data } = useQuery("sidebar", api.sidebar);
  const expanded = useApp((s) => s.expandedAreas);
  const toggleArea = useApp((s) => s.toggleArea);
  const setSheet = useApp((s) => s.setSheet);
  const setPalette = useApp((s) => s.setPalette);
  const theme = useApp((s) => s.theme);
  const setTheme = useApp((s) => s.setTheme);
  const connection = useApp((s) => s.connection);
  void revision;

  return (
    <aside className="drag-region flex h-full w-[244px] shrink-0 flex-col px-2.5 pb-2.5 max-md:w-full">
      {/* Macin liikennevaloille tilaa; Windowsissa oma otsikkopalkki. */}
      <div className={clsx("flex shrink-0 items-center gap-1", isTauri && isMac ? "h-[52px] pl-[82px]" : "h-[48px] pl-1.5")}>
        <div className="flex flex-1 items-center gap-2">
          <PajaLogo />
          <span className="text-[13.5px] font-semibold tracking-[-0.01em] text-ink">Paja</span>
        </div>
        <button
          onClick={() => setPalette(true)}
          title={`Search (${MOD}K)`}
          className="no-drag grid h-7 w-7 place-items-center rounded-md max-md:h-10 max-md:w-10 text-muted transition-colors hover:bg-hover hover:text-ink"
        >
          <Search size={15} />
        </button>
        <button
          onClick={() => setSheet({ kind: "newIssue" })}
          title="New issue (C)"
          className="no-drag grid h-7 w-7 place-items-center rounded-md max-md:h-10 max-md:w-10 bg-surface text-ink shadow-[0_0_0_1px_var(--line),0_1px_2px_rgba(0,0,0,0.05)] transition-colors hover:bg-hover"
        >
          <SquarePen size={14} />
        </button>
      </div>

      <div className="no-drag -mx-1 flex-1 overflow-y-auto px-1">
        <div className="space-y-px pt-1">
          <NavItem icon={<Inbox size={15} />} label="Inbox" target={{ kind: "inbox" }} count={data?.unreadInbox} badge />
          <NavItem icon={<CircleDot size={15} />} label="My issues" target={{ kind: "myIssues" }} count={data?.myIssuesCount} />
          <NavItem icon={<Box size={15} />} label="Projects" target={{ kind: "projects" }} />
          <NavItem icon={<PencilRuler size={15} />} label="Shaping" target={{ kind: "shaping" }} count={data?.shapingCount} />
          <NavItem icon={<RefreshCcw size={14} />} label="Cycles" target={{ kind: "cycles" }} />
        </div>

        <SectionTitle
          action={
            <button
              onClick={() => setSheet({ kind: "newArea" })}
              title="New area"
              className="grid h-5 w-5 place-items-center rounded text-faint opacity-0 pointer-coarse:opacity-100 max-md:h-10 max-md:w-10 transition hover:bg-hover hover:text-ink group-hover:opacity-100"
            >
              <Plus size={13} />
            </button>
          }
        >
          Areas
        </SectionTitle>
        {data && data.areas.length === 0 && (
          <button
            onClick={() => setSheet({ kind: "newArea" })}
            className="flex h-8 w-full items-center gap-2 rounded-md px-2 text-[12.5px] max-md:h-11 text-faint hover:bg-hover hover:text-muted"
          >
            <Plus size={14} /> No areas yet – create one
          </button>
        )}
        <div className="space-y-px">
          {data?.areas.map((area) => {
            const open = expanded[area.id] ?? false;
            return (
              <div key={area.id}>
                <div className="group flex h-[28px] items-center rounded-[7px] hover:bg-hover max-md:h-11">
                  <button onClick={() => toggleArea(area.id)} className="flex h-full flex-1 items-center gap-2.5 overflow-hidden pl-2 text-[13px] text-ink max-md:text-[15px]">
                    <span className="grid h-4 w-4 place-items-center rounded-[4px]" style={{ background: `${area.color}22` }}>
                      <AreaIcon icon={area.icon} color={area.color} size={11} />
                    </span>
                    <span className="truncate">{area.name}</span>
                    <ChevronRight
                      size={12}
                      className={clsx("shrink-0 text-faint transition-transform duration-200", open && "rotate-90")}
                    />
                  </button>
                  <button
                    onClick={() => setSheet({ kind: "newIssue", areaId: area.id })}
                    title={`New issue in ${area.name}`}
                    className="mr-1 grid h-5 w-5 place-items-center rounded text-faint opacity-0 pointer-coarse:opacity-100 max-md:mr-0 max-md:h-10 max-md:w-10 transition hover:bg-hover hover:text-ink group-hover:opacity-100"
                  >
                    <Plus size={13} />
                  </button>
                </div>
                <AnimatePresence initial={false}>
                  {open && (
                    <motion.div
                      initial={{ height: 0, opacity: 0 }}
                      animate={{ height: "auto", opacity: 1 }}
                      exit={{ height: 0, opacity: 0 }}
                      transition={{ duration: 0.2, ease: [0.2, 0.8, 0.2, 1] }}
                      className="space-y-px overflow-hidden"
                    >
                      <NavItem indent icon={<Layers size={14} />} label="Overview" target={{ kind: "area", areaId: area.id }} />
                      <NavItem indent icon={<CircleDot size={14} />} label="Issues" target={{ kind: "areaIssues", areaId: area.id }} />
                      <NavItem indent icon={<Box size={14} />} label="Projects" target={{ kind: "projects", areaId: area.id }} />
                      <NavItem indent icon={<FileText size={14} />} label="Docs" target={{ kind: "docs", areaId: area.id }} />
                    </motion.div>
                  )}
                </AnimatePresence>
              </div>
            );
          })}
        </div>
      </div>

      <button
        onClick={() => setSheet({ kind: "connectClaude" })}
        className="no-drag mb-1.5 flex h-8 max-md:mb-0 max-md:h-11 max-md:text-[14px] shrink-0 items-center gap-2.5 rounded-[7px] px-2 text-[12.5px] text-muted transition-colors hover:bg-hover hover:text-ink"
      >
        <ClaudeMark size={15} />
        Connect Claude
      </button>
      {isTauri && (
        <button
          onClick={() => setSheet({ kind: "connection" })}
          className="no-drag mb-1.5 flex h-8 max-md:mb-0 max-md:h-11 max-md:text-[14px] shrink-0 items-center gap-2.5 rounded-[7px] px-2 text-[12.5px] text-muted transition-colors hover:bg-hover hover:text-ink"
        >
          <Server size={15} />
          <span className="flex-1 text-left">Server</span>
          {connection?.mode === "server" && (
            <span className={clsx("text-[11.5px]", connection.error ? "text-danger" : "text-faint")}>
              {connection.error ? "Offline" : "Connected"}
            </span>
          )}
        </button>
      )}
      {!isTauri && (
        <button
          onClick={() => void signOut()}
          className="no-drag mb-1.5 flex h-8 shrink-0 items-center gap-2.5 rounded-[7px] px-2 text-[12.5px] text-muted transition-colors hover:bg-hover hover:text-ink max-md:mb-0 max-md:h-11 max-md:text-[14px]"
        >
          <LogOut size={15} />
          Sign out
        </button>
      )}
      <div className="no-drag flex shrink-0 items-center gap-1 border-t border-line/70 pt-2">
        <button
          onClick={() => setPalette(true)}
          className="flex h-7 flex-1 items-center gap-2 rounded-md px-2 text-[12px] max-md:h-10 max-md:text-[14px] text-faint transition-colors hover:bg-hover hover:text-muted"
        >
          <span>Command menu</span>
          <span className="ml-auto flex gap-0.5">
            <Kbd>{MOD}</Kbd>
            <Kbd>K</Kbd>
          </span>
        </button>
        <button
          onClick={() => setTheme(theme === "system" ? "light" : theme === "light" ? "dark" : "system")}
          title={`Theme: ${theme}`}
          className="grid h-7 w-7 place-items-center rounded-md text-faint max-md:h-10 max-md:w-10 transition-colors hover:bg-hover hover:text-ink"
        >
          {theme === "system" ? <SunMoon size={14} /> : theme === "light" ? <Sun size={14} /> : <Moon size={14} />}
        </button>
      </div>
    </aside>
  );
}

export function PajaLogo({ size = 20 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" className="shrink-0">
      <defs>
        <linearGradient id="paja-g" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#F2622D" />
          <stop offset="1" stopColor="#B04A0E" />
        </linearGradient>
      </defs>
      <rect width="20" height="20" rx="5.5" fill="url(#paja-g)" />
      <path d="M6.5 14.5V5.5h4.1a2.9 2.9 0 0 1 0 5.8H6.5" fill="none" stroke="#fff" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}
