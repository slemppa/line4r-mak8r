import * as Dialog from "@radix-ui/react-dialog";
import { useState } from "react";
import { errorText, session } from "../lib/api";
import { useApp } from "../lib/store";
import { PajaLogo } from "./Sidebar";
import { Button, Field, inputClass } from "./ui";

/**
 * Kirjautuminen selaimessa. Dialogi peittää näkymän kokonaan, mutta näkymä ja siinä kesken oleva
 * teksti jäävät sen alle ja tulevat takaisin, kun istunto on taas voimassa.
 */
export function SignIn() {
  const open = useApp((s) => s.signedOut);
  const [key, setKey] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async () => {
    if (busy || !key.trim()) return;
    setBusy(true);
    setError(null);
    try {
      await session.signIn(key);
      setKey("");
    } catch (e) {
      setError(errorText(e));
    }
    setBusy(false);
  };

  return (
    <Dialog.Root open={open}>
      <Dialog.Portal>
        <Dialog.Content
          className="fixed inset-0 z-[70] grid place-items-center overflow-y-auto bg-bg p-6 outline-none"
          onKeyDown={(e) => e.stopPropagation()}
        >
          <form
            className="w-full max-w-[340px] space-y-5"
            onSubmit={(e) => {
              e.preventDefault();
              void submit();
            }}
          >
            <div className="flex items-center gap-3">
              <PajaLogo size={36} />
              <div>
                <Dialog.Title className="text-[18px] font-semibold tracking-[-0.01em] text-ink">Sign in to Paja</Dialog.Title>
                <Dialog.Description className="text-[13px] text-muted">Use your server key.</Dialog.Description>
              </div>
            </div>
            {/* Salasanojen hallinta tallentaa avaimen tällä nimellä. */}
            <input type="text" name="username" autoComplete="username" value="paja" readOnly tabIndex={-1} aria-hidden className="sr-only" />
            <Field label="Key">
              <input
                type="password"
                name="password"
                autoComplete="current-password"
                autoFocus
                value={key}
                onChange={(e) => setKey(e.target.value)}
                aria-invalid={!!error}
                className={inputClass}
              />
            </Field>
            {error && (
              <p role="alert" className="selectable text-[13px] text-danger">
                {error}
              </p>
            )}
            <Button type="submit" variant="primary" className="w-full" disabled={busy || !key.trim()}>
              {busy ? "Signing in…" : "Sign in"}
            </Button>
          </form>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}
