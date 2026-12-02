import { Download, Puzzle } from "lucide-react";
import type { CSSProperties, ReactNode } from "react";
import { cn } from "@/lib/cn";
import { INSTALL, LINKS } from "@/lib/site";

type Variant = "primary" | "secondary";
type Size = "lg" | "sm";

/*
 * Buttons. The press is quick (snappy spring) and lands back without a wobble. Hover and keyboard focus change
 * only opacity: the primary dims to 86 percent, the secondary fades in a brighter layer behind its label.
 * The icon gives a small hint of what happens: the download arrow dips, the puzzle piece turns into place.
 */
const base =
  "group/cta relative isolate inline-flex shrink-0 items-center justify-center overflow-hidden rounded-pill whitespace-nowrap select-none " +
  "transition-[opacity,scale] duration-[380ms] ease-snappy active:scale-[0.96] active:duration-150 motion-reduce:transition-none motion-reduce:active:scale-100";

const variants: Record<Variant, string> = {
  primary: "bg-inverse text-on-inverse hover:opacity-[0.86] focus-visible:opacity-[0.86]",
  secondary:
    "bg-control text-fg before:absolute before:inset-0 before:-z-10 before:bg-line-strong before:opacity-0 before:transition-opacity before:duration-[380ms] before:ease-snappy before:content-[''] hover:before:opacity-100 focus-visible:before:opacity-100",
};

/** The icon's hint on hover and keyboard focus. */
const iconMotion =
  "inline-flex transition-[translate,rotate] duration-[550ms] ease-pop motion-reduce:transition-none";

const sizes: Record<Size, string> = {
  // Landing / CTA, 52 px tall.
  lg: "min-h-[52px] gap-2 pl-6 pr-[26px] py-3.5 type-body",
  // Nav buttons, 36 px tall.
  sm: "min-h-9 gap-1.5 px-4 py-2 type-label tracking-[-0.02em]",
};

export function Cta({
  href,
  variant,
  size = "lg",
  icon,
  children,
  className,
  onClick,
}: {
  href: string;
  variant: Variant;
  size?: Size;
  icon?: ReactNode;
  children: ReactNode;
  className?: string;
  onClick?: () => void;
}) {
  return (
    <a href={href} onClick={onClick} className={cn(base, variants[variant], sizes[size], className)}>
      {icon}
      <span>{children}</span>
    </a>
  );
}

/**
 * The two actions used across the page: Download for Mac (primary) and Get the Chrome extension (secondary). The
 * labels say what happens (founder, 30 Nov 2026): the app comes from the GitHub release and is not notarised, and the
 * extension is not in the Chrome Web Store, so it loads in Developer mode. InstallNote, under the hero's buttons, offers
 * the one line installer and the README's steps for the first open.
 */
export function DownloadCta({ size = "lg", className, onClick }: { size?: Size; className?: string; onClick?: () => void }) {
  return (
    <Cta
      href={LINKS.downloadMac}
      variant="primary"
      size={size}
      className={className}
      onClick={onClick}
      icon={
        <span className={cn(iconMotion, "group-hover/cta:translate-y-0.5 group-focus-visible/cta:translate-y-0.5")}>
          <Download size={16} strokeWidth={2} aria-hidden="true" />
        </span>
      }
    >
      Download for Mac
    </Cta>
  );
}

export function ChromeCta({
  size = "lg",
  className,
  onClick,
  label,
}: {
  size?: Size;
  className?: string;
  onClick?: () => void;
  /**
   * A shorter label where the row is narrow: "Chrome extension" in the nav and in the open source card. By default it
   * reads "Get the Chrome extension", and "Chrome extension" below 375 px, where the longer label would touch the pill.
   */
  label?: string;
}) {
  return (
    <Cta
      href={LINKS.addToChrome}
      variant="secondary"
      size={size}
      className={className}
      onClick={onClick}
      icon={
        <span className={cn(iconMotion, "group-hover/cta:-rotate-12 group-focus-visible/cta:-rotate-12")}>
          <Puzzle size={16} strokeWidth={2} aria-hidden="true" />
        </span>
      }
    >
      {label ?? (
        <span>
          <span className="max-[375px]:hidden">Get the </span>Chrome extension
        </span>
      )}
    </Cta>
  );
}

const noteLink = "underline underline-offset-4 transition-colors duration-200 hover:text-fg-2 focus-visible:text-fg-2";

/**
 * The line under the hero's two actions: what the download needs, and both ways in. Install with one command jumps to
 * the install box in the open source card (INSTALL in lib/site.ts); a copy downloaded in a browser is signed ad hoc and
 * not notarised, so macOS stops its first open, and the second link opens the README's steps to allow it (README, Open
 * the app the first time). One line from 768 px and two at most on phones: below 375 px the note drops "and open
 * source", which would push it to a third line (the open source section says it in full).
 */
export function InstallNote({ className, style }: { className?: string; style?: CSSProperties }) {
  return (
    <p className={cn("type-caption text-pretty text-center text-fg-3", className)} style={style}>
      Free<span className="max-[374px]:hidden"> and open source</span>, for macOS 14 or later.{" "}
      <a href={`#${INSTALL.anchor}`} className={noteLink}>
        Install with one command
      </a>
      , or{" "}
      <a href={LINKS.installSteps} className={noteLink}>
        see how to allow the download
      </a>
      .
    </p>
  );
}
