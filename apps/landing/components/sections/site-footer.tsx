import { AppIcon } from "@/components/ui/app-icon";
import { LINKS } from "@/lib/site";

const FOOTER_LINKS = [
  { href: LINKS.source, label: "Source on GitHub" },
  { href: LINKS.privacy, label: "Privacy" },
  { href: LINKS.terms, label: "Terms" },
  { href: LINKS.contact, label: "Contact" },
];

export function SiteFooter() {
  return (
    <footer id="footer" className="px-5 pb-9 pt-4 md:px-10 md:py-5">
      <div className="flex flex-col items-center gap-3.5 md:flex-row md:justify-between">
        <p className="type-caption flex items-center gap-2 text-fg-2 md:gap-2.5">
          <AppIcon size={20} />
          <span>
            CreativeVault, made by DesignCheer. Built by{" "}
            <a href={LINKS.author} className="underline underline-offset-4 transition-colors duration-200 hover:text-fg focus-visible:text-fg">
              Antonio Bortone
            </a>
          </span>
        </p>
        {/* Wraps only in the stacked phone layout; in the row the credit gives way and breaks inside its own box. */}
        <ul className="flex flex-wrap items-center justify-center gap-x-4 md:shrink-0 md:flex-nowrap md:gap-x-6">
          {FOOTER_LINKS.map((l) => (
            <li key={l.label}>
              <a
                href={l.href}
                className="type-caption inline-flex min-h-11 min-w-11 items-center justify-center text-fg-2 transition-colors duration-200 hover:text-fg focus-visible:text-fg md:min-h-0 md:min-w-0"
              >
                {l.label}
              </a>
            </li>
          ))}
        </ul>
      </div>
    </footer>
  );
}
