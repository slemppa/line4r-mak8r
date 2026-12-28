import { useEffect, useState } from "react";
import { connection, errorText } from "../lib/api";
import { useApp } from "../lib/store";
import type { ConnectionStatus } from "../lib/types";
import { Button, Field, Sheet, inputClass } from "./ui";

/** Valinta: tämän koneen oma kanta vai palvelin. Tallennettua avainta ei koskaan näytetä. */
export function ConnectionSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const status = useApp((s) => s.connection);
  const setConnection = useApp((s) => s.setConnection);
  const [url, setUrl] = useState("");
  const [key, setKey] = useState("");
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<{ ok: boolean; text: string } | null>(null);
  const onServer = status?.mode === "server";

  useEffect(() => {
    if (!open) return;
    setUrl(status?.url ?? "");
    setKey("");
    setResult(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  const attempt = async (action: () => Promise<string | null>) => {
    if (busy) return;
    setBusy(true);
    setResult(null);
    try {
      const text = await action();
      if (text) setResult({ ok: true, text });
    } catch (e) {
      setResult({ ok: false, text: errorText(e) });
    }
    setBusy(false);
  };

  const test = () =>
    attempt(async () => {
      await connection.test(url, key);
      return "The server answered and accepted the key.";
    });

  const apply = (change: () => Promise<ConnectionStatus>) =>
    attempt(async () => {
      const next = await change();
      const switched = next.mode !== status?.mode || next.url !== status?.url;
      setConnection(next);
      setKey("");
      if (next.error) throw new Error(next.error);
      if (switched) {
        // Eri kanta, eri tunnisteet: aloita puhtaalta pöydältä.
        useApp.getState().navigate({ kind: "myIssues" });
        window.location.reload();
        return null;
      }
      return "Saved.";
    });

  // Tallennettu avain kelpaa vain samaan osoitteeseen.
  const ready = !!url.trim() && (!!key.trim() || (onServer && url.trim() === status?.url));

  return (
    <Sheet open={open} onClose={onClose} title="Server" width={520}>
      <form
        className="space-y-4 overflow-y-auto px-5 pb-5"
        onSubmit={(e) => {
          e.preventDefault();
          if (ready) void apply(() => connection.useServer(url, key));
        }}
      >
        <p className="text-[13px] text-muted">
          {onServer
            ? "Paja uses the data on your server. This computer’s own data is untouched."
            : "Paja uses the data on this computer. Connect to your own Paja server to share the same data with Claude on your phone and the web."}
        </p>
        <Field label="Server address">
          <input
            autoFocus
            value={url}
            onChange={(e) => setUrl(e.target.value)}
            placeholder="https://paja.example.com"
            autoCapitalize="off"
            autoCorrect="off"
            spellCheck={false}
            className={inputClass}
          />
        </Field>
        <Field label="Key">
          <input
            type="password"
            value={key}
            onChange={(e) => setKey(e.target.value)}
            placeholder={onServer ? "Saved. Leave empty to keep it." : ""}
            autoComplete="off"
            className={inputClass}
          />
          <span className="text-[11.5px] text-faint">Stored in this computer’s keychain.</span>
        </Field>
        <p className="text-[12.5px] text-muted">Data isn’t copied between this computer and the server when you switch.</p>
        {result && (
          <p role="status" className={result.ok ? "text-[12.5px] text-success" : "selectable text-[12.5px] text-danger"}>
            {result.text}
          </p>
        )}
        <div className="flex justify-end gap-2 pt-1">
          {onServer && (
            <Button type="button" variant="danger" className="mr-auto" disabled={busy} onClick={() => apply(connection.useLocal)}>
              Use this computer’s data
            </Button>
          )}
          <Button type="button" disabled={busy || !ready} onClick={test}>
            Test connection
          </Button>
          <Button type="submit" variant="primary" disabled={busy || !ready}>
            {onServer ? "Save" : "Use server"}
          </Button>
        </div>
      </form>
    </Sheet>
  );
}
