import { create } from "zustand";
import { useEffect, useRef, useState } from "react";
import { errorText, isOffline } from "./api";
import type { ConnectionStatus } from "./types";

export type Route =
  | { kind: "inbox" }
  | { kind: "myIssues" }
  | { kind: "projects"; areaId?: string }
  | { kind: "shaping" }
  | { kind: "cycles" }
  | { kind: "area"; areaId: string }
  | { kind: "areaIssues"; areaId: string }
  | { kind: "docs"; areaId?: string }
  | { kind: "issue"; id: string }
  | { kind: "project"; id: string }
  | { kind: "doc"; id: string };

export type Sheet =
  | { kind: "newIssue"; areaId?: string; projectId?: string; parentId?: string; status?: string }
  | { kind: "newProject"; areaId?: string }
  | { kind: "newArea" }
  | { kind: "editArea"; areaId: string }
  | { kind: "newDoc"; areaId?: string; projectId?: string }
  | { kind: "connectClaude" }
  | { kind: "connection" }
  | null;

export type QuickPicker = { kind: "status" | "priority"; issueId: string } | null;

export type Theme = "system" | "light" | "dark";

interface AppState {
  route: Route;
  history: Route[];
  revision: number;
  sheet: Sheet;
  palette: boolean;
  picker: QuickPicker;
  error: string | null;
  /** Teksti, jota ei saatu tallennettua. Käyttäjä voi kopioida sen virhebannerista. */
  unsaved: string | null;
  connection: ConnectionStatus | null;
  theme: Theme;
  expandedAreas: Record<string, boolean>;
  navigate: (route: Route, opts?: { replace?: boolean }) => void;
  back: () => void;
  bump: () => void;
  setSheet: (sheet: Sheet) => void;
  setPalette: (open: boolean) => void;
  setPicker: (picker: QuickPicker) => void;
  setError: (error: string | null, unsaved?: string) => void;
  setConnection: (connection: ConnectionStatus) => void;
  setTheme: (theme: Theme) => void;
  toggleArea: (id: string) => void;
}

const stored = <T>(key: string, fallback: T): T => {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : fallback;
  } catch {
    return fallback;
  }
};
const save = (key: string, value: unknown) => {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    /* ignore */
  }
};

const sameRoute = (a: Route, b: Route) => JSON.stringify(a) === JSON.stringify(b);

export const useApp = create<AppState>((set, get) => ({
  route: stored<Route>("paja.route", { kind: "myIssues" }),
  history: [],
  revision: 0,
  sheet: null,
  palette: false,
  picker: null,
  error: null,
  unsaved: null,
  connection: null,
  theme: stored<Theme>("paja.theme", "system"),
  expandedAreas: stored<Record<string, boolean>>("paja.expandedAreas", {}),
  navigate: (route, opts) => {
    const { route: current, history } = get();
    if (sameRoute(current, route)) return;
    save("paja.route", route);
    set({
      route,
      history: opts?.replace ? history : [...history.slice(-50), current],
      picker: null,
    });
  },
  back: () => {
    const { history } = get();
    const prev = history[history.length - 1];
    if (!prev) return;
    save("paja.route", prev);
    set({ route: prev, history: history.slice(0, -1) });
  },
  bump: () => set((s) => ({ revision: s.revision + 1 })),
  setSheet: (sheet) => set({ sheet }),
  setPalette: (palette) => set({ palette }),
  setPicker: (picker) => set({ picker }),
  setError: (error, unsaved) => set({ error, unsaved: unsaved ?? null }),
  setConnection: (connection) => set({ connection }),
  setTheme: (theme) => {
    save("paja.theme", theme);
    set({ theme });
  },
  toggleArea: (id) =>
    set((s) => {
      const expandedAreas = { ...s.expandedAreas, [id]: !(s.expandedAreas[id] ?? false) };
      save("paja.expandedAreas", expandedAreas);
      return { expandedAreas };
    }),
}));

/**
 * Hakee dataa ja hakee uudelleen aina, kun tietokanta muuttuu (revision kasvaa).
 * Edellinen tulos pysyy näkyvissä uudelleenhaun ajan, joten näkymä ei välky.
 */
export function useQuery<T>(key: string, fetcher: () => Promise<T>): {
  data: T | undefined;
  error: string | null;
  loading: boolean;
  mutate: (update: (prev: T | undefined) => T | undefined) => void;
} {
  const revision = useApp((s) => s.revision);
  const [state, setState] = useState<{ key: string; data: T | undefined; loaded: T | undefined; error: string | null }>({
    key,
    data: undefined,
    loaded: undefined,
    error: null,
  });
  const fetcherRef = useRef(fetcher);
  fetcherRef.current = fetcher;

  useEffect(() => {
    let alive = true;
    fetcherRef
      .current()
      .then((data) => alive && setState({ key, data, loaded: data, error: null }))
      .catch((e: unknown) => {
        if (!alive) return;
        setState((s) => {
          const same = s.key === key;
          // Yhteyden katketessa näkymä jää auki (keskeneräinen teksti säilyy) ja näyttää viimeksi
          // haetun datan, ei tallentamatta jäänyttä muutosta.
          if (same && s.loaded !== undefined && isOffline(errorText(e))) return { ...s, data: s.loaded, error: null };
          return { key, data: same ? s.data : undefined, loaded: same ? s.loaded : undefined, error: String(e) };
        });
      });
    return () => {
      alive = false;
    };
  }, [key, revision]);

  const fresh = state.key === key;
  return {
    data: fresh ? state.data : undefined,
    error: fresh ? state.error : null,
    loading: !fresh || (state.data === undefined && state.error === null),
    mutate: (update) => setState((s) => ({ ...s, data: update(s.data) })),
  };
}

/**
 * Ajaa kirjoituksen, näyttää virheen bannerissa ja päivittää kaikki näkymät. Virheessä palauttaa
 * `undefined`. `text` on käyttäjän kirjoittama teksti, joka muuten katoaisi virheen mukana.
 */
export async function run<T>(action: () => Promise<T>, text?: string): Promise<T | undefined> {
  const { bump, setError } = useApp.getState();
  try {
    const result = await action();
    // Sama muutos meni nyt perille: vanha varoitus ei enää pidä paikkaansa.
    const { error, unsaved } = useApp.getState();
    if (error && unsaved === (text ?? null)) setError(null);
    bump();
    return result;
  } catch (e) {
    const message = errorText(e);
    if (isOffline(message)) setError(`Your change may not have been saved. ${message}`, text);
    else setError(message);
    bump();
    return undefined;
  }
}
