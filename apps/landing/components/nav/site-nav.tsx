"use client";

import { ChevronRight, Menu, X } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta } from "@/components/ui/cta";
import { cn } from "@/lib/cn";
import { NAV_LINKS } from "@/lib/site";

/**
 * Sticky frosted nav. 76 px on desktop, 60 px on mobile.
 * Canvas at 82 percent with a 24 px blur; after the hero it turns to 72 percent with a 20 px blur.
 * Below 1100 px the links move into a menu sheet that opens from the top.
 */
export function SiteNav() {
  const [open, setOpen] = useState(false);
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
      className={cn(
        "sticky top-0 z-50 h-[var(--nav-height)] border-b border-line transition-[background-color,backdrop-filter] duration-500 ease-spring",
        scrolled ? "bg-canvas/72 backdrop-blur-[20px]" : "bg-canvas/82 backdrop-blur-[24px]",
      )}
    >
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
                className="type-label rounded-[6px] font-normal text-fg-2 transition-colors duration-200 hover:text-fg focus-visible:text-fg"
              >
                {l.label}
              </a>
            </li>
          ))}
        </ul>

        <div className="flex items-center gap-2">
          <div className="hidden items-center gap-2 md:flex">
            <ChromeCta size="sm" />
            <DownloadCta size="sm" />
          </div>
          <button
            ref={menuButton}
            type="button"
            aria-expanded={open}
            aria-controls="mobile-menu"
            aria-label="Open menu"
            onClick={() => setOpen(true)}
            className="flex size-11 items-center justify-center rounded-full border border-line text-fg transition-colors duration-500 ease-spring hover:bg-elevated min-[1100px]:hidden"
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
        hidden={!open}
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
          className="menu-sheet absolute inset-x-0 top-0 flex flex-col gap-1 rounded-b-[24px] border-b border-line bg-card pb-6 pl-5 pr-3 pt-2 shadow-[0_24px_48px_rgba(0,0,0,0.5)] md:pl-10 md:pr-7"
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
              className="flex size-11 items-center justify-center rounded-full bg-elevated text-fg transition-colors duration-500 ease-spring hover:bg-line-strong"
            >
              <X size={16} strokeWidth={2} aria-hidden="true" />
            </button>
          </div>
          <ul className="flex flex-col pr-2 pt-3">
            {NAV_LINKS.map((l) => (
              <li key={l.href}>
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
