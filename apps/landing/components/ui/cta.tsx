import { Download, Puzzle } from "lucide-react";
import type { ReactNode } from "react";
import { cn } from "@/lib/cn";
import { LINKS } from "@/lib/site";

type Variant = "primary" | "secondary";
type Size = "lg" | "sm";

const base =
  "inline-flex shrink-0 items-center justify-center rounded-pill whitespace-nowrap select-none " +
  "transition-[background-color,opacity,transform] duration-500 ease-spring active:scale-[0.97] motion-reduce:transition-none motion-reduce:active:scale-100";

const variants: Record<Variant, string> = {
  primary: "bg-inverse text-on-inverse hover:opacity-[0.86] focus-visible:opacity-[0.86]",
  secondary: "bg-control text-fg hover:bg-line-strong focus-visible:bg-line-strong",
};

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

/** The two actions used across the page: Download for Mac (primary) and Add to Chrome (secondary). */
export function DownloadCta({ size = "lg", className, onClick }: { size?: Size; className?: string; onClick?: () => void }) {
  return (
    <Cta
      href={LINKS.downloadMac}
      variant="primary"
      size={size}
      className={className}
      onClick={onClick}
      icon={<Download size={16} strokeWidth={2} aria-hidden="true" />}
    >
      Download for Mac
    </Cta>
  );
}

export function ChromeCta({ size = "lg", className, onClick }: { size?: Size; className?: string; onClick?: () => void }) {
  return (
    <Cta
      href={LINKS.addToChrome}
      variant="secondary"
      size={size}
      className={className}
      onClick={onClick}
      icon={<Puzzle size={16} strokeWidth={2} aria-hidden="true" />}
    >
      Add to Chrome
    </Cta>
  );
}
