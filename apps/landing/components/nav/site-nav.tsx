"use client";

import { ChevronRight, Menu, X } from "lucide-react";
import { useCallback, useEffect, useRef, useState, type CSSProperties } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta } from "@/components/ui/cta";
import { cn } from "@/lib/cn";
import { prefersReducedMotion } from "@/lib/motion";
import { NAV_LINKS } from "@/lib/site";

/**
 * Sticky frosted nav. 76 px on desktop, 60 px on mobile.
 * Canvas at 82 percent with a 24 px blur; after the hero it turns to 72 percent with a 20 px blur.
 * Below 1100 px the links move into a menu sheet that opens from the top. The sheet is never taller than the window
 * and scrolls on short screens (a phone on its side), so every item stays reachable. Without JavaScript the menu
 * button is hidden (data-needs-js); every section is still reached by scrolling.
 * Motion: the blur never animates (it is expensive and the change is invisible); only a canvas layer fades.
 * Links grow an underline from the centre on hover and keyboard focus. The menu sheet drops in with its links
 * 40 ms apart and lifts away on close instead of vanishing.
 */
export function SiteNav() {
  const [open, setOpen] = useState(false);
  const [closing, setClosing] = useState(false);
  const [scrolled, setScrolled] = useState(false);
  const menuButton = useRef<HTMLButtonElement>(null);
  const sheet = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > window.innerHeight * 0.6);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  const close = useCallback((returnFocus = true) => {
    setOpen(false);
    // Keep the sheet on screen for its exit (220 ms), unless the visitor asks for reduced motion.
    if (!prefersReducedMotion()) {
      setClosing(true);
      window.setTimeout(() => setClosing(false), 220);
    }
    if (returnFocus) menuButton.current?.focus();
  }, []);

  // While the menu is open: Escape closes it, Tab stays inside it, the page behind is inert.
  useEffect(() => {
    if (!open) return;
    const main = document.getElementById("main");
    const footer = document.getElementById("footer");
    main?.setAttribute("inert", "");
    footer?.setAttribute("inert", "");
    document.documentElement.style.overflow = "hidden";
    sheet.current?.querySelector<HTMLElement>("a, button")?.focus();

    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        e.preventDefault();
        close();
        return;
      }
      if (e.key !== "Tab" || !sheet.current) return;
      const items = Array.from(sheet.current.querySelectorAll<HTMLElement>("a[href], button:not([disabled])"));
      const first = items[0];
      const last = items[items.length - 1];
      if (e.shiftKey && document.activeElement === first) {
        e.preventDefault();
        last?.focus();
      } else if (!e.shiftKey && document.activeElement === last) {
        e.preventDefault();
        first?.focus();
      }
    };
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("keydown", onKey);
      main?.removeAttribute("inert");
      footer?.removeAttribute("inert");
      document.documentElement.style.overflow = "";
    };
  }, [open, close]);

  // Close the sheet if the window grows past the breakpoint where the links are inline.
  useEffect(() => {
    const mq = window.matchMedia("(min-width: 1100px)");
    const onChange = () => mq.matches && setOpen(false);
    mq.addEventListener("change", onChange);
    return () => mq.removeEventListener("change", onChange);
  }, []);

  return (
    <>
    <header
      className="sticky top-0 z-50 h-[var(--nav-height)] border-b border-line bg-canvas/72 backdrop-blur-[20px]"
    >
      {/* Over the hero the bar is a little more solid (82 percent); the extra layer fades out after it. */}
      <span
        aria-hidden="true"
        className={cn(
          "pointer-events-none absolute inset-0 -z-10 bg-canvas transition-opacity duration-[510ms] ease-spring",
          scrolled ? "opacity-0" : "opacity-[0.36]",
        )}
      />
      <nav aria-label="Main" className="flex h-full items-center justify-between pl-5 pr-3 md:pl-10 md:pr-7">
        <a href="#top" className="flex min-h-11 items-center gap-2 rounded-[8px] md:gap-2.5" aria-label="CreativeVault, back to top">
          <span className="md:hidden">
            <AppIcon size={26} />
          </span>
          <span className="hidden md:inline-flex">
            <AppIcon size={28} />
          </span>
          <span className="type-eyebrow text-fg md:text-[20px] md:font-semibold md:leading-[1.5] md:tracking-[-0.025em]">
            CreativeVault
          </span>
        </a>

        <ul className="hidden items-center gap-8 min-[1100px]:flex">
          {NAV_LINKS.map((l) => (
            <li key={l.href}>
              <a
                href={l.href}
                className="type-label relative rounded-[6px] font-normal text-fg-2 transition-colors duration-200 after:absolute after:inset-x-0 after:-bottom-1 after:h-px after:origin-center after:scale-x-0 after:bg-fg after:transition-transform after:duration-[380ms] after:ease-snappy after:content-[''] hover:text-fg hover:after:scale-x-100 focus-visible:text-fg focus-visible:after:scale-x-100 motion-reduce:after:transition-none"
              >
                {l.label}
              </a>
            </li>
          ))}
        </ul>

        <div className="flex items-center gap-2">
          <div className="hidden items-center gap-2 md:flex">
            <ChromeCta size="sm" label="Chrome extension" />
            <DownloadCta size="sm" />
          </div>
          <button
            ref={menuButton}
            type="button"
            aria-expanded={open}
            aria-controls="mobile-menu"
            aria-label="Open menu"
            data-needs-js=""
            onClick={() => setOpen(true)}
            className="flex size-11 items-center justify-center rounded-full border border-line text-fg transition-[background-color,scale] duration-[380ms] ease-snappy hover:bg-elevated focus-visible:bg-elevated active:scale-[0.92] min-[1100px]:hidden"
          >
            <Menu size={16} strokeWidth={2} aria-hidden="true" />
          </button>
        </div>
      </nav>
    </header>

      <div
        id="mobile-menu"
        role="dialog"
        aria-modal="true"
        aria-label="Menu"
        hidden={!open && !closing}
        data-state={open ? "open" : "closing"}
        className="fixed inset-0 z-50 min-[1100px]:hidden"
      >
        <button
          type="button"
          tabIndex={-1}
          aria-hidden="true"
          className="menu-scrim absolute inset-0 block h-full w-full cursor-default bg-black/60"
          onClick={() => close()}
        />
        <div
          ref={sheet}
          className="menu-sheet absolute inset-x-0 top-0 flex max-h-dvh flex-col gap-1 overflow-y-auto overscroll-contain rounded-b-[24px] border-b border-line bg-card pb-6 pl-5 pr-3 pt-2 shadow-[0_24px_48px_rgba(0,0,0,0.5)] md:pl-10 md:pr-7"
        >
          <div className="flex h-11 items-center justify-between">
            <span className="flex items-center gap-2">
              <AppIcon size={26} />
              <span className="type-eyebrow text-fg">CreativeVault</span>
            </span>
            <button
              type="button"
              aria-label="Close menu"
              onClick={() => close()}
              className="flex size-11 items-center justify-center rounded-full bg-elevated text-fg transition-[background-color,scale] duration-[380ms] ease-snappy hover:bg-line-strong focus-visible:bg-line-strong active:scale-[0.92]"
            >
              <X size={16} strokeWidth={2} aria-hidden="true" />
            </button>
          </div>
          <ul className="flex flex-col pr-2 pt-3">
            {NAV_LINKS.map((l, i) => (
              <li key={l.href} className="menu-item" style={{ "--d": `${0.06 + i * 0.04}s` } as CSSProperties}>
                <a
                  href={l.href}
                  onClick={() => close(false)}
                  className="type-card-title flex min-h-[52px] items-center justify-between border-b border-line py-3.5 text-fg"
                >
                  {l.label}
                  <ChevronRight size={16} strokeWidth={2} className="text-fg-2" aria-hidden="true" />
                </a>
              </li>
            ))}
          </ul>
          <div className="flex flex-col gap-2.5 pr-2 pt-5">
            <DownloadCta className="w-full" onClick={() => close(false)} />
            <ChromeCta className="w-full" onClick={() => close(false)} />
          </div>
        </div>
      </div>
    </>
  );
}
