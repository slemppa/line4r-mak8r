import { create } from "zustand";
import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { errorText, isOffline, isTauri } from "./api";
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
  /** Puhelimen sivuvalikko. */
  menu: boolean;
  /** Selaimen istunto on päättynyt: kirjautuminen peittää näkymän, mutta näkymä jää taustalle. */
  signedOut: boolean;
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
  setMenu: (open: boolean) => void;
  setSignedOut: (signedOut: boolean) => void;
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

/**
 * Monesko Pajan näkymä nykyinen on selaimen historiassa. Ensimmäinen on 1, ja sen alla on tyhjä
 * paikka 0, jotta takaisin-ele voi sulkea ikkunan myös ensimmäisessä näkymässä. Säilyy latauksen yli.
 */
const depth = (): number => (window.history.state as { depth?: number } | null)?.depth ?? 0;

/** Takaisin tai suoraan avatusta näkymästä listaan. Puhelimen yläpalkin nuoli. */
export function goBack() {
  const s = useApp.getState();
  if (depth() > 1) s.back();
  else s.navigate({ kind: "myIssues" }, { replace: true });
}

const PHONE = "(width < 860px)";

/** Puhelimen asettelu. Raja on sama kuin Tailwindin `md`; työpöytäikkuna on aina leveämpi. */
export function useIsPhone(): boolean {
  return useSyncExternalStore(
    (notify) => {
      const mq = window.matchMedia(PHONE);
      mq.addEventListener("change", notify);
      return () => mq.removeEventListener("change", notify);
    },
    () => window.matchMedia(PHONE).matches,
  );
}

const sameRoute = (a: Route, b: Route) => JSON.stringify(a) === JSON.stringify(b);

export const useApp = create<AppState>((set, get) => ({
  route: stored<Route>("paja.route", { kind: "myIssues" }),
  history: [],
  revision: 0,
  sheet: null,
  palette: false,
  menu: false,
  signedOut: false,
  picker: null,
  error: null,
  unsaved: null,
  connection: null,
  theme: stored<Theme>("paja.theme", "system"),
  expandedAreas: stored<Record<string, boolean>>("paja.expandedAreas", {}),
  navigate: (route, opts) => {
    const { route: current, history } = get();
    set({ menu: false });
    if (sameRoute(current, route)) return;
    save("paja.route", route);
    if (!isTauri) {
      if (opts?.replace) window.history.replaceState({ route, depth: depth() }, "");
      else window.history.pushState({ route, depth: depth() + 1 }, "");
    }
    set({
      route,
      history: opts?.replace ? history : [...history.slice(-50), current],
      picker: null,
    });
  },
  back: () => {
    if (!isTauri) {
      if (depth() > 1) window.history.back(); // jatkuu funktiossa `followBrowserHistory`
      return;
    }
    const { history } = get();
    const prev = history[history.length - 1];
    if (!prev) return;
    save("paja.route", prev);
    set({ route: prev, history: history.slice(0, -1) });
  },
  bump: () => set((s) => ({ revision: s.revision + 1 })),
  setSheet: (sheet) => set({ sheet, menu: false }),
  setPalette: (palette) => set({ palette, menu: false }),
  setMenu: (menu) => set({ menu }),
  setSignedOut: (signedOut) => set({ signedOut }),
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

/** Selaimen ja puhelimen takaisin-ele liikkuu Pajan näkymissä eikä poistu sivulta. */
export function followBrowserHistory(): () => void {
  if (isTauri) return () => undefined;
  const { route } = useApp.getState();
  if (depth() === 0) {
    window.history.replaceState({ route, depth: 0 }, "");
    window.history.pushState({ route, depth: 1 }, "");
  } else window.history.replaceState({ route, depth: depth() }, "");
  const onPop = (e: PopStateEvent) => {
    const s = useApp.getState();
    const route = (e.state as { route?: Route } | null)?.route;
    if (s.signedOut || s.sheet || s.palette || s.menu) {
      // Ele sulkee ensin päällimmäisen ikkunan, mutta ei kirjautumista eikä sen alla olevaa tekstiä.
      // Näkymä pysyy, joten sen paikka historiassa palautetaan.
      window.history.pushState({ route: s.route, depth: depth() + 1 }, "");
      if (!s.signedOut) useApp.setState({ sheet: null, palette: false, menu: false });
    } else if (depth() === 0) {
      window.history.back(); // ensimmäisestä näkymästä poistutaan sivulta
    } else if (route) {
      save("paja.route", route);
      useApp.setState({ route, picker: null });
    }
  };
  window.addEventListener("popstate", onPop);
  return () => window.removeEventListener("popstate", onPop);
}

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
