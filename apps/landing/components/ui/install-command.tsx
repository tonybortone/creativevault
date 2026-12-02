"use client";

import { Check, Copy } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { cn } from "@/lib/cn";
import { INSTALL } from "@/lib/site";

type Status = "idle" | "copied" | "selected";

/** What the Copy button says, and what it tells a screen reader, in each state. */
const LABEL: Record<Status, { text: string; name: string; status: string }> = {
  idle: { text: "Copy", name: "Copy the install command", status: "" },
  copied: { text: "Copied", name: "Copied the install command", status: "Copied the install command." },
  selected: { text: "Selected", name: "Selected the install command", status: "The install command is selected. Press Command C to copy it." },
};

/** How long the button says Copied (or Selected) before it reads Copy again. */
const RESET_MS = 2000;

/**
 * The one line installer (lib/site.ts, INSTALL) in a box of the page's own surfaces, as the bento's STAGE_PANEL and the
 * open source card: a title bar with the label and Copy, then the command in mono on one line. A command wider than the
 * box scrolls sideways under a fade at the right, with room at its end so the last characters clear the fade; the box
 * never wraps the command or widens the page. The scroller is a tab stop, so a keyboard can scroll it.
 * Copy writes the command with the Clipboard API. Where that is refused, it selects the command instead, so Command C
 * copies it, and says so. The button is 44 px tall on phones and 36 px from 768 px, as the Pause buttons are. Without
 * JavaScript Copy is hidden (data-needs-js) and the command stays selectable.
 */
export function InstallCommand({ className }: { className?: string }) {
  const command = useRef<HTMLElement>(null);
  const timer = useRef<number | undefined>(undefined);
  const [status, setStatus] = useState<Status>("idle");

  useEffect(() => () => window.clearTimeout(timer.current), []);

  const show = (next: Status) => {
    setStatus(next);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setStatus("idle"), RESET_MS);
  };

  /** Selects the command's text, so the visitor can copy it with Command C. */
  const select = () => {
    const node = command.current;
    const selection = window.getSelection();
    if (!node || !selection) return;
    const range = document.createRange();
    range.selectNodeContents(node);
    selection.removeAllRanges();
    selection.addRange(range);
  };

  const copy = async () => {
    try {
      if (!navigator.clipboard?.writeText) throw new Error("No Clipboard API");
      await navigator.clipboard.writeText(INSTALL.command);
      show("copied");
    } catch {
      select();
      show("selected");
    }
  };

  const label = LABEL[status];

  return (
    <div id={INSTALL.anchor} className={cn("flex flex-col gap-3", className)}>
      <div className="rounded-[14px] border border-line bg-elevated">
        <div className="flex items-center justify-between gap-3 border-b border-line py-1.5 pl-4 pr-1.5">
          <p className="type-caption text-fg-2">Install with one command</p>
          <button
            type="button"
            onClick={copy}
            data-needs-js=""
            aria-label={label.name}
            className="group/copy inline-flex min-h-11 shrink-0 items-center gap-1.5 rounded-pill bg-control px-3 type-caption text-fg transition-[background-color,scale] duration-[380ms] ease-snappy hover:bg-line-strong focus-visible:bg-line-strong active:scale-[0.96] active:duration-150 motion-reduce:transition-none motion-reduce:active:scale-100 md:min-h-9"
          >
            {status === "copied" ? (
              <Check size={14} strokeWidth={2.5} aria-hidden="true" className="text-green" />
            ) : (
              <Copy size={14} strokeWidth={2} aria-hidden="true" />
            )}
            {/* Copy takes the room of Copied, so the button keeps its width; Selected, the rare fallback, may widen it. */}
            <span className="grid text-left">
              {(status === "selected" ? (["selected"] as const) : (["idle", "copied"] as const)).map((s) => (
                <span key={s} aria-hidden="true" className={cn("col-start-1 row-start-1", s !== status && "invisible")}>
                  {LABEL[s].text}
                </span>
              ))}
            </span>
          </button>
        </div>
        <div className="relative">
          <div
            tabIndex={0}
            className="overflow-x-auto overscroll-x-contain rounded-b-[13px] py-3.5 pl-4 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
          >
            <p className="w-max pr-10 font-mono text-[13px] leading-5 text-fg">
              <span aria-hidden="true" className="select-none text-fg-3">
                ${" "}
              </span>
              <code ref={command}>{INSTALL.command}</code>
            </p>
          </div>
          {/* The fade sits over the scroller rather than masking it, so the focus ring stays whole. */}
          <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 w-10 rounded-br-[13px] bg-linear-to-l from-elevated" />
        </div>
      </div>
      <p className="type-caption text-pretty text-fg-3">
        Paste it in Terminal, or ask your AI, such as Claude Code, Codex or Cursor, to run it. It checks the download and
        puts CreativeVault in Applications, with no macOS warning.
      </p>
      <span role="status" className="sr-only">
        {label.status}
      </span>
    </div>
  );
}
