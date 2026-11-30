import type { Metadata } from "next";
import Link from "next/link";
import { SiteFooter } from "@/components/sections/site-footer";
import { AppIcon } from "@/components/ui/app-icon";
import type { Inline, LegalDoc } from "@/lib/legal";
import { OG_LOCALE, SITE_NAME } from "@/lib/site";

const LINK = "underline underline-offset-4 transition-colors duration-200 hover:text-fg focus-visible:text-fg";

/** The page's metadata: its own title, description and canonical path. */
export function legalMetadata(doc: LegalDoc, path: string): Metadata {
  const title = `${doc.title} | ${SITE_NAME}`;
  return {
    title,
    description: doc.description,
    alternates: { canonical: path },
    openGraph: { type: "website", url: path, siteName: SITE_NAME, title, description: doc.description, locale: OG_LOCALE },
    twitter: { card: "summary", title, description: doc.description },
  };
}

function Text({ parts }: { parts: Inline[] }) {
  return parts.map((part, i) =>
    typeof part === "string" ? (
      part
    ) : (
      <a key={i} href={part.href} className={LINK}>
        {part.text}
      </a>
    ),
  );
}

/**
 * Privacy and Terms: one quiet reading column on the landing canvas, with a way home at the top and the site's footer.
 * No motion and no script of its own, so it reads the same with reduced motion or without JavaScript.
 */
export function LegalPage({ doc }: { doc: LegalDoc }) {
  return (
    <>
      <a
        href="#main"
        className="type-label sr-only rounded-pill bg-inverse px-4 py-3 text-on-inverse focus:not-sr-only focus:fixed focus:left-3 focus:top-3 focus:z-[60] focus:inline-flex focus:min-h-11 focus:items-center"
      >
        Skip to content
      </a>
      <header className="px-5 pt-5 md:px-10 md:pt-7">
        <Link href="/" className="type-label inline-flex min-h-11 items-center gap-2.5 text-fg transition-opacity duration-200 hover:opacity-80">
          <AppIcon size={24} />
          {SITE_NAME}
        </Link>
      </header>
      <main id="main" tabIndex={-1} className="px-5 pb-20 pt-12 outline-none md:px-10 md:pb-28 md:pt-20">
        <article className="mx-auto flex max-w-[680px] flex-col gap-10 md:gap-12">
          <header className="flex flex-col gap-4">
            <h1 className="type-section-title text-balance text-fg">{doc.title}</h1>
            <p className="type-caption text-fg-3">Updated {doc.updated}</p>
            <p className="type-lead text-pretty text-fg-2">
              <Text parts={doc.intro} />
            </p>
          </header>
          {doc.sections.map((section) => (
            <section key={section.heading} className="flex flex-col gap-3">
              <h2 className="type-headline text-fg">{section.heading}</h2>
              {section.paragraphs.map((parts, i) => (
                <p key={i} className="type-body text-pretty text-fg-2">
                  <Text parts={parts} />
                </p>
              ))}
            </section>
          ))}
        </article>
      </main>
      <SiteFooter />
    </>
  );
}
