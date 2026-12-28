import * as Popover from "@radix-ui/react-popover";
import * as Dialog from "@radix-ui/react-dialog";
import { Command } from "cmdk";
import clsx from "clsx";
import { motion } from "motion/react";
import { ArrowLeft, Check, ChevronRight, Menu, X } from "lucide-react";
import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { forwardRef, useState, type ButtonHTMLAttributes, type ReactNode } from "react";
import { goBack, useApp } from "../lib/store";

export const spring = { type: "spring", stiffness: 520, damping: 42, mass: 0.9 } as const;

export function Kbd({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <kbd
      className={clsx(
        "inline-grid pointer-coarse:hidden max-md:hidden h-[18px] min-w-[18px] place-items-center rounded-[5px] border border-line bg-surface px-1 font-sans text-[10.5px] font-medium text-muted",
        className,
      )}
    >
      {children}
    </kbd>
  );
}

type ButtonProps = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: "primary" | "secondary" | "ghost" | "danger";
  size?: "sm" | "md";
};

export const Button = forwardRef<HTMLButtonElement, ButtonProps>(function Button(
  { variant = "secondary", size = "md", className, ...rest },
  ref,
) {
  return (
    <button
      ref={ref}
      className={clsx(
        "inline-flex select-none items-center justify-center gap-1.5 whitespace-nowrap rounded-[7px] font-medium transition-[background,box-shadow,color,transform] duration-150 active:scale-[0.98] disabled:pointer-events-none disabled:opacity-45",
        size === "sm" ? "h-[26px] px-2.5 text-[12px] max-md:h-10 max-md:min-w-10 max-md:text-[14px]" : "h-[30px] px-3 text-[13px] max-md:h-11 max-md:px-4 max-md:text-[15px]",
        variant === "primary" &&
          "bg-accent text-white shadow-[inset_0_1px_0_rgba(255,255,255,0.18),0_1px_2px_rgba(0,0,0,0.2)] hover:brightness-110",
        variant === "secondary" &&
          "bg-surface text-ink shadow-[0_0_0_1px_var(--line),0_1px_2px_rgba(0,0,0,0.04)] hover:bg-hover",
        variant === "ghost" && "text-muted hover:bg-hover hover:text-ink",
        variant === "danger" && "text-danger hover:bg-hover",
        className,
      )}
      {...rest}
    />
  );
});

/** Napin teksti, josta puhelimen yläpalkkiin mahtuu vain kuvake. Ruudunlukija lukee tekstin silti. */
export function WideLabel({ children }: { children: ReactNode }) {
  return <span className="max-md:sr-only">{children}</span>;
}

export function IconButton({ className, ...rest }: ButtonHTMLAttributes<HTMLButtonElement>) {
  return (
    <button
      className={clsx(
        "grid h-7 w-7 place-items-center rounded-md text-muted transition-colors hover:bg-hover hover:text-ink max-md:h-10 max-md:w-10",
        className,
      )}
      {...rest}
    />
  );
}

/** Segmentoidut välilehdet, joissa valinta liukuu jousella. */
export function Tabs<T extends string>({
  value,
  onChange,
  options,
  id,
}: {
  value: T;
  onChange: (v: T) => void;
  options: { value: T; label: string; count?: number }[];
  id: string;
}) {
  return (
    <div className="flex items-center gap-0.5 max-md:order-last max-md:-mx-1 max-md:basis-full max-md:overflow-x-auto max-md:px-1 max-md:pb-1.5 max-md:pt-px">
      {options.map((o) => (
        <button
          key={o.value}
          onClick={() => onChange(o.value)}
          className={clsx(
            "relative h-[26px] rounded-md px-2.5 text-[12.5px] font-medium transition-colors max-md:h-10 max-md:flex-1 max-md:text-[14px]",
            value === o.value ? "text-ink" : "text-muted hover:text-ink",
          )}
        >
          {value === o.value && (
            <motion.span
              layoutId={`tab-${id}`}
              transition={spring}
              className="absolute inset-0 rounded-md bg-surface shadow-[0_0_0_1px_var(--line),0_1px_2px_rgba(0,0,0,0.05)]"
            />
          )}
          <span className="relative flex items-center justify-center gap-1.5">
            {o.label}
            {o.count !== undefined && <span className="text-faint tabular-nums">{o.count}</span>}
          </span>
        </button>
      ))}
    </div>
  );
}

export interface PickerOption<T> {
  value: T;
  label: string;
  icon?: ReactNode;
  hint?: string;
  shortcut?: string;
}

const isTouch = () => window.matchMedia("(pointer: coarse)").matches;

/** Läpinäkyvä päivämääräkenttä näkyvän napin päällä. Selaimessa napautus avaa kalenterin. */
export function DateOverlay({ label, value, onChange }: { label: string; value: string; onChange: (v: string) => void }) {
  return (
    <input
      type="date"
      aria-label={label}
      value={value}
      onChange={(e) => onChange(e.target.value)}
      onClick={(e) => {
        if ("__TAURI_INTERNALS__" in window) return;
        try {
          e.currentTarget.showPicker();
        } catch {
          /* selain avaa kalenterin itse */
        }
      }}
      className="absolute inset-0 h-full w-full min-w-0 opacity-0"
    />
  );
}

/** Popover + hakukenttä + valinnat: Linearin ominaisuusvalitsin. */
export function Picker<T>({
  trigger,
  options,
  value,
  onSelect,
  placeholder = "Filter…",
  open: controlledOpen,
  onOpenChange,
  align = "start",
  multi = false,
  selected,
  footer,
}: {
  trigger: ReactNode;
  options: PickerOption<T>[];
  value?: T;
  onSelect: (v: T) => void;
  placeholder?: string;
  open?: boolean;
  onOpenChange?: (open: boolean) => void;
  align?: "start" | "end" | "center";
  multi?: boolean;
  selected?: T[];
  footer?: ReactNode;
}) {
  const [innerOpen, setInnerOpen] = useState(false);
  const [search, setSearch] = useState("");
  const open = controlledOpen ?? innerOpen;
  const setOpen = onOpenChange ?? setInnerOpen;
  return (
    <Popover.Root
      open={open}
      onOpenChange={(o) => {
        if (!o) setSearch("");
        setOpen(o);
      }}
    >
      <Popover.Trigger asChild>{trigger}</Popover.Trigger>
      <Popover.Portal>
        <Popover.Content
          align={align}
          sideOffset={6}
          collisionPadding={12}
          className="z-50 w-[248px] overflow-hidden rounded-[10px] bg-surface shadow-pop outline-none data-[state=open]:animate-[pop-in_140ms_cubic-bezier(.2,.8,.2,1)]"
          onKeyDown={(e) => e.stopPropagation()}
          // Kosketuslaitteella haku ei avaa näppäimistöä listan päälle.
          onOpenAutoFocus={(e) => isTouch() && e.preventDefault()}
        >
          <Command loop>
            <Command.Input
              autoFocus={!isTouch()}
              value={search}
              onValueChange={setSearch}
              onKeyDown={(e) => {
                // Tyhjässä haussa numero valitsee suoraan (S → 3 = In Progress).
                const hit = search === "" ? options.find((o) => o.shortcut === e.key) : undefined;
                if (hit) {
                  e.preventDefault();
                  onSelect(hit.value);
                  if (!multi) {
                    setSearch("");
                    setOpen(false);
                  }
                }
              }}
              placeholder={placeholder}
              className="h-9 w-full border-b max-md:h-11 border-line bg-transparent px-3 text-[13px] text-ink outline-none placeholder:text-faint"
            />
            <Command.List className="max-h-[300px] overflow-y-auto overscroll-contain p-1 max-md:max-h-[min(320px,45dvh)]">
              <Command.Empty className="px-2.5 py-3 text-[12.5px] text-faint">No results</Command.Empty>
              {options.map((o, i) => {
                const isOn = multi ? selected?.includes(o.value) : value === o.value;
                return (
                  <Command.Item
                    key={i}
                    value={`${o.label} ${o.hint ?? ""} ${i}`}
                    onSelect={() => {
                      onSelect(o.value);
                      if (!multi) {
                    setSearch("");
                    setOpen(false);
                  }
                    }}
                    className="flex h-8 cursor-default items-center gap-2.5 rounded-md px-2 text-[13px] max-md:h-11 max-md:text-[15px] text-ink data-[selected=true]:bg-hover"
                  >
                    {multi && (
                      <span
                        className={clsx(
                          "grid h-3.5 w-3.5 place-items-center rounded-[4px] border",
                          isOn ? "border-accent bg-accent text-white" : "border-line-strong",
                        )}
                      >
                        {isOn && <Check size={10} strokeWidth={3} />}
                      </span>
                    )}
                    {o.icon}
                    <span className="flex-1 truncate">{o.label}</span>
                    {o.hint && <span className="text-[11.5px] text-faint">{o.hint}</span>}
                    {!multi && isOn && <Check size={14} className="text-muted" />}
                    {o.shortcut && <span className="pointer-coarse:hidden w-3 text-center text-[11px] text-faint">{o.shortcut}</span>}
                  </Command.Item>
                );
              })}
            </Command.List>
            {footer}
          </Command>
        </Popover.Content>
      </Popover.Portal>
    </Popover.Root>
  );
}

/** Modaali-ikkuna (sheet) Linear-tyyliin. */
export function Sheet({
  open,
  onClose,
  title,
  children,
  width = 620,
  breadcrumb,
}: {
  open: boolean;
  onClose: () => void;
  title: string;
  children: ReactNode;
  width?: number;
  breadcrumb?: ReactNode;
}) {
  return (
    <Dialog.Root open={open} onOpenChange={(o) => !o && onClose()}>
      <Dialog.Portal>
        <Dialog.Overlay className="fixed inset-0 z-40 bg-black/25 backdrop-blur-[2px] data-[state=open]:animate-[fade-in_160ms_ease-out] dark:bg-black/50" />
        <Dialog.Content
          className="fixed left-1/2 top-[14vh] z-50 flex max-h-[76vh] max-md:top-[calc(env(safe-area-inset-top)+8px)] max-md:max-h-[calc(100dvh-env(safe-area-inset-top)-env(safe-area-inset-bottom)-16px)] -translate-x-1/2 flex-col overflow-hidden rounded-[14px] bg-surface shadow-pop outline-none data-[state=open]:animate-[sheet-in_220ms_cubic-bezier(.2,.8,.2,1)]"
          style={{ width: `min(${width}px, calc(100vw - var(--sheet-gap)))` }}
          onKeyDown={(e) => e.stopPropagation()}
        >
          <div className="flex h-11 shrink-0 items-center gap-2 px-4 max-md:h-13">
            {breadcrumb}
            <Dialog.Title className="text-[13px] font-medium text-ink">{title}</Dialog.Title>
            <Dialog.Description className="sr-only">{title}</Dialog.Description>
            <Dialog.Close asChild>
              <IconButton className="ml-auto -mr-1.5" aria-label="Close">
                <X size={15} />
              </IconButton>
            </Dialog.Close>
          </div>
          {children}
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}

export function Markdown({ children, className }: { children: string; className?: string }) {
  return (
    <div className={clsx("prose-paja", className)}>
      <ReactMarkdown
        remarkPlugins={[remarkGfm]}
        components={{
          a: ({ href, children }) => (
            <a
              href={href}
              onClick={(e) => {
                e.preventDefault();
                if (href) openExternal(href);
              }}
            >
              {children}
            </a>
          ),
        }}
      >
        {children}
      </ReactMarkdown>
    </div>
  );
}

async function openExternal(href: string) {
  if ("__TAURI_INTERNALS__" in window) {
    const { invoke } = await import("@tauri-apps/api/core");
    await invoke("open_url", { url: href }).catch(() => undefined);
  } else {
    window.open(href, "_blank", "noopener");
  }
}

/** Näkymän yläpalkki: leivänmuru + toiminnot. Toimii myös ikkunan raahausalueena. */
export function Header({ crumbs, children }: { crumbs: { label: ReactNode; onClick?: () => void }[]; children?: ReactNode }) {
  const kind = useApp((s) => s.route.kind);
  const setMenu = useApp((s) => s.setMenu);
  const detail = kind === "issue" || kind === "project" || kind === "doc";
  return (
    <div className="drag-region flex h-[44px] shrink-0 items-center gap-2 border-b border-line px-4 max-md:h-auto max-md:min-h-[52px] max-md:flex-wrap max-md:gap-x-1 max-md:gap-y-0 max-md:px-2">
      <IconButton className="md:hidden" aria-label={detail ? "Back" : "Menu"} onClick={() => (detail ? goBack() : setMenu(true))}>
        {detail ? <ArrowLeft size={20} /> : <Menu size={20} />}
      </IconButton>
      <nav className="no-drag flex min-w-0 items-center gap-1 text-[13px] max-md:flex-1 max-md:text-[15px]">
        {crumbs.map((c, i) => (
          <span key={i} className={clsx("flex min-w-0 items-center gap-1", i < crumbs.length - 2 && "max-md:hidden", i < crumbs.length - 1 && "max-md:max-w-[45%] max-md:shrink-0")}>
            {i > 0 && <ChevronRight size={13} className={clsx("shrink-0 text-faint", i === crumbs.length - 2 && "max-md:hidden")} />}
            {c.onClick ? (
              <button onClick={c.onClick} className="truncate rounded px-1 py-0.5 text-muted max-md:min-h-10 transition-colors hover:bg-hover hover:text-ink">
                {c.label}
              </button>
            ) : (
              <span className="truncate px-1 font-medium text-ink">{c.label}</span>
            )}
          </span>
        ))}
      </nav>
      <div className="no-drag ml-auto flex items-center gap-1.5 max-md:contents">{children}</div>
    </div>
  );
}

export function EmptyState({ icon, title, hint, action }: { icon?: ReactNode; title: string; hint?: string; action?: ReactNode }) {
  return (
    <motion.div
      initial={{ opacity: 0, y: 6 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.3, ease: [0.2, 0.8, 0.2, 1] }}
      className="flex h-full min-h-[280px] flex-col items-center justify-center gap-3 px-8 text-center"
    >
      {icon && <div className="mb-1 text-faint">{icon}</div>}
      <div className="text-[14px] font-medium text-ink">{title}</div>
      {hint && <div className="max-w-[340px] text-[12.5px] leading-relaxed text-muted">{hint}</div>}
      {action && <div className="mt-2">{action}</div>}
    </motion.div>
  );
}

export function Skeleton() {
  return (
    <div className="space-y-px p-2">
      {Array.from({ length: 8 }).map((_, i) => (
        <div key={i} className="flex h-9 items-center gap-3 px-3" style={{ opacity: 1 - i * 0.11 }}>
          <div className="h-3.5 w-3.5 rounded-full bg-alt" />
          <div className="h-3 w-12 rounded bg-alt" />
          <div className="h-3 rounded bg-alt" style={{ width: `${30 + ((i * 37) % 40)}%` }} />
        </div>
      ))}
    </div>
  );
}

export function useNav() {
  return useApp((s) => s.navigate);
}

export function Field({ label, children }: { label: string; children: ReactNode }) {
  return (
    <label className="flex flex-col gap-1.5">
      <span className="text-[11.5px] font-medium text-muted">{label}</span>
      {children}
    </label>
  );
}

export const inputClass =
  "h-8 w-full rounded-[7px] max-md:h-11 bg-surface px-2.5 text-[13px] text-ink shadow-[0_0_0_1px_var(--line)] outline-none transition-shadow placeholder:text-faint focus:shadow-[0_0_0_1px_var(--accent),0_0_0_4px_color-mix(in_srgb,var(--accent)_15%,transparent)]";

/** Pill-muotoinen ominaisuusnappi (sheettien alarivit ja detail-paneeli). */
export const Pill = forwardRef<HTMLButtonElement, ButtonHTMLAttributes<HTMLButtonElement>>(function Pill(
  { className, ...rest },
  ref,
) {
  return (
    <button
      ref={ref}
      className={clsx(
        "inline-flex h-[26px] max-w-[220px] items-center max-md:h-10 max-md:px-3 max-md:text-[14px] gap-1.5 rounded-md px-2 text-[12.5px] text-ink shadow-[0_0_0_1px_var(--line)] transition-colors hover:bg-hover",
        className,
      )}
      {...rest}
    />
  );
});
