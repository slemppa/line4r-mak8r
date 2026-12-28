import { AnimatePresence, motion } from "motion/react";
import { X } from "lucide-react";
import { useEffect } from "react";
import { isOffline, isTauri, subscribeChanges, subscribeConnection } from "./lib/api";
import { useApp, type Route } from "./lib/store";
import { Sidebar } from "./components/Sidebar";
import { CommandPalette } from "./components/CommandPalette";
import { Button } from "./components/ui";
import { Sheets } from "./components/Sheets";
import { shortcutsBlocked } from "./components/IssueList";
import { IssuesView } from "./views/IssuesView";
import { IssueDetailView } from "./views/IssueDetailView";
import { ProjectDetailView } from "./views/ProjectDetailView";
import { ProjectsView, ShapingView } from "./views/ProjectsView";
import { AreaView, CyclesView, DocView, DocsView, InboxView } from "./views/OtherViews";

function View({ route }: { route: Route }) {
  switch (route.kind) {
    case "inbox":
      return <InboxView />;
    case "myIssues":
      return <IssuesView />;
    case "areaIssues":
      return <IssuesView key={route.areaId} areaId={route.areaId} />;
    case "projects":
      return <ProjectsView key={route.areaId ?? "all"} areaId={route.areaId} />;
    case "shaping":
      return <ShapingView />;
    case "cycles":
      return <CyclesView />;
    case "area":
      return <AreaView areaId={route.areaId} />;
    case "docs":
      return <DocsView key={route.areaId ?? "all"} areaId={route.areaId} />;
    case "issue":
      return <IssueDetailView key={route.id} id={route.id} />;
    case "project":
      return <ProjectDetailView key={route.id} id={route.id} />;
    case "doc":
      return <DocView key={route.id} id={route.id} />;
  }
}

function useTheme() {
  const theme = useApp((s) => s.theme);
  useEffect(() => {
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    const apply = () => {
      const dark = theme === "dark" || (theme === "system" && mq.matches);
      document.documentElement.classList.toggle("dark", dark);
      if (isTauri) {
        import("@tauri-apps/api/window")
          .then(({ getCurrentWindow }) => getCurrentWindow().setTheme(theme === "system" ? null : theme))
          .catch(() => undefined);
      }
    };
    apply();
    mq.addEventListener("change", apply);
    return () => mq.removeEventListener("change", apply);
  }, [theme]);
}

function useGlobalShortcuts() {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const s = useApp.getState();
      const mod = e.metaKey || e.ctrlKey;
      if (mod && e.key.toLowerCase() === "k") {
        e.preventDefault();
        s.setPalette(!s.palette);
        return;
      }
      if (mod && e.key.toLowerCase() === "n") {
        e.preventDefault();
        s.setSheet(e.shiftKey ? { kind: "newProject" } : { kind: "newIssue" });
        return;
      }
      if (mod && e.key === "[") {
        e.preventDefault();
        s.back();
        return;
      }
      if (shortcutsBlocked(e) || mod || e.altKey) return;
      if (e.key === "c") {
        e.preventDefault();
        s.setSheet({ kind: "newIssue" });
      } else if (e.key === "Escape" || e.key === "Backspace") {
        if (["issue", "project", "doc"].includes(s.route.kind)) {
          e.preventDefault();
          s.back();
        }
      } else if (e.key === "/") {
        e.preventDefault();
        s.setPalette(true);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);
}

export function App() {
  const route = useApp((s) => s.route);
  const error = useApp((s) => s.error);
  const setError = useApp((s) => s.setError);
  const unsaved = useApp((s) => s.unsaved);
  const connection = useApp((s) => s.connection);
  const setConnection = useApp((s) => s.setConnection);
  const setSheet = useApp((s) => s.setSheet);
  const bump = useApp((s) => s.bump);
  useTheme();
  useGlobalShortcuts();

  useEffect(() => subscribeChanges(bump), [bump]);
  useEffect(
    () =>
      subscribeConnection((status) => {
        const before = useApp.getState().connection;
        setConnection(status);
        // Yhteys palasi: hae näkymät uudelleen.
        if (before?.error && !status.error) bump();
      }),
    [bump, setConnection],
  );
  useEffect(() => {
    // Tallentamatta jäänyt muutos näkyy, kunnes käyttäjä kuittaa sen.
    if (!error || error.startsWith("Your change")) return;
    const t = window.setTimeout(() => setError(null), 6000);
    return () => window.clearTimeout(t);
  }, [error, setError]);

  return (
    <div className="app-shell flex h-full bg-bg">
      <Sidebar />
      <main className="flex min-w-0 flex-1 py-2 pr-2">
        <div className="relative flex min-w-0 flex-1 flex-col overflow-hidden rounded-[12px] bg-surface shadow-panel">
          {connection?.error && (
            <div role="alert" className="flex shrink-0 items-center gap-3 border-b border-line bg-alt px-4 py-2 text-[12.5px] text-ink">
              <span className="text-danger">●</span>
              <span className="selectable flex-1">
                {connection.error}. {isOffline(connection.error) && "You see the data loaded last, and changes can’t be saved."}
              </span>
              <Button size="sm" onClick={() => setSheet({ kind: "connection" })}>
                Server settings
              </Button>
            </div>
          )}
          <AnimatePresence mode="wait" initial={false}>
            <motion.div
              key={JSON.stringify(route)}
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.12 }}
              className="flex min-h-0 flex-1 flex-col"
            >
              <View route={route} />
            </motion.div>
          </AnimatePresence>
        </div>
      </main>
      <CommandPalette />
      <Sheets />
      <AnimatePresence>
        {error && (
          <motion.div
            initial={{ opacity: 0, y: 12, scale: 0.98 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: 8 }}
            className="fixed bottom-5 left-1/2 z-[60] flex max-w-[560px] -translate-x-1/2 items-center gap-3 rounded-[10px] bg-surface px-4 py-2.5 text-[13px] text-ink shadow-pop"
            style={{ boxShadow: "var(--shadow-pop), inset 3px 0 0 var(--danger)" }}
          >
            <span className="text-danger">●</span>
            <span className="selectable">{error}</span>
            {unsaved && (
              <Button size="sm" onClick={() => void navigator.clipboard.writeText(unsaved)}>
                Copy text
              </Button>
            )}
            <button onClick={() => setError(null)} className="text-faint hover:text-ink">
              <X size={14} />
            </button>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
