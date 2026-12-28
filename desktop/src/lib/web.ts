// Selaimen kuljetus: pyynnöt samaan osoitteeseen, istunto evästeessä ja muutosten kysely.

import type { ConnectionStatus } from "./types";

const NOT_CONNECTED = "Not connected: ";
const POLL_MS = 2000;
const POLL_OFFLINE_MS = 5000;

function channel<T>() {
  const listeners = new Set<(value: T) => void>();
  return {
    emit: (value: T) => listeners.forEach((listener) => listener(value)),
    on: (listener: (value: T) => void) => {
      listeners.add(listener);
      return () => void listeners.delete(listener);
    },
  };
}

const statuses = channel<ConnectionStatus>();
const sessions = channel<boolean>();
const changes = channel<void>();

let linkError: string | null = null;
let signedIn = true;

const status = (): ConnectionStatus => ({
  // Kehityksessä vastaa paja-devserver, jossa ei ole MCP:tä.
  mode: import.meta.env.DEV ? "local" : "server",
  url: window.location.origin,
  error: linkError,
});

function setLink(error: string | null) {
  if (error === linkError) return;
  linkError = error;
  statuses.emit(status());
}

function setSignedIn(value: boolean) {
  if (value === signedIn) return;
  signedIn = value;
  sessions.emit(value);
}

function offline(reason: string): Error {
  setLink(NOT_CONNECTED + reason);
  return new Error(NOT_CONNECTED + reason);
}

export async function request<T>(method: string, path: string, body?: unknown, timeout = 30_000): Promise<T> {
  let res: Response;
  try {
    res = await fetch(path, {
      method,
      headers: body === undefined ? undefined : { "Content-Type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
      cache: "no-store",
      signal: AbortSignal.timeout(timeout),
    });
  } catch {
    throw offline("the server can’t be reached");
  }
  const reply = (await res.json().catch(() => null)) as { ok?: T; error?: string } | null;
  // Välityspalvelimen oma virhesivu tai kesken katkennut vastaus.
  if (!reply) throw offline(`the server didn’t answer properly (${res.status})`);
  setLink(null);
  if (path === "/session") {
    if (reply.error !== undefined) throw new Error(signInError(res.status, reply.error));
    setSignedIn(method === "POST");
  } else if (res.status === 401) {
    setSignedIn(false);
    throw new Error(`${NOT_CONNECTED}you’re signed out`);
  } else if (res.ok) {
    setSignedIn(true); // esim. kirjauduttu toisessa välilehdessä
  }
  if (reply.error !== undefined) throw new Error(reply.error);
  return reply.ok as T;
}

function signInError(code: number, message: string): string {
  if (code === 401) return "That key isn’t right.";
  if (code === 429) return "Too many wrong keys. Wait a minute and try again.";
  return message;
}

export function onStatus(listener: (status: ConnectionStatus) => void): () => void {
  listener(status());
  return statuses.on(listener);
}

export function onSession(listener: (signedIn: boolean) => void): () => void {
  listener(signedIn);
  return sessions.on(listener);
}

/** Kysyy muutoslaskuria, kun välilehti on näkyvissä, ja heti, kun se tulee taas näkyviin. */
export function onChange(listener: () => void): () => void {
  const off = changes.on(listener);
  let last: number | null = null;
  let timer: number | undefined;
  let running = false;
  let stopped = false;

  const poll = async () => {
    window.clearTimeout(timer);
    if (running || stopped || document.hidden) return;
    running = true;
    try {
      const revision = await request<number>("GET", "/api/revision", undefined, 10_000);
      if (last !== null && revision !== last) changes.emit();
      last = revision;
    } catch {
      /* tila on jo päivitetty */
    }
    running = false;
    if (!stopped) timer = window.setTimeout(poll, linkError || !signedIn ? POLL_OFFLINE_MS : POLL_MS);
  };

  document.addEventListener("visibilitychange", poll);
  window.addEventListener("online", poll);
  void poll();
  return () => {
    stopped = true;
    off();
    window.clearTimeout(timer);
    document.removeEventListener("visibilitychange", poll);
    window.removeEventListener("online", poll);
  };
}
