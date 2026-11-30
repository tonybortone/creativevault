import type { Metadata } from "next";
import Link from "next/link";
import { SiteFooter } from "@/components/sections/site-footer";
import { AppIcon } from "@/components/ui/app-icon";
import { Cta } from "@/components/ui/cta";
import { SITE_NAME } from "@/lib/site";

/**
 * The 404 page's own head, so it does not repeat the home page's. Next adds `<meta name="robots" content="noindex">`
 * to every 404 by itself, so robots is cleared rather than set: that noindex is then the only robots tag, without the
 * layout's "index, follow". No canonical link, and no share card with the home page's picture: the 404 sits in the
 * root segment next to app/opengraph-image.png, which Next adds back unless images is set, so it is set to none.
 */
const title = `Page not found | ${SITE_NAME}`;
const description = "There is nothing at this address.";
export const metadata: Metadata = {
  title,
  description,
  robots: null,
  alternates: null,
  openGraph: { title, description, images: [] },
  twitter: { card: "summary", title, description, images: [] },
};

/**
 * Any address the site does not have (out/404.html; scripts/vercel-output.mjs and scripts/preview.mjs serve it with a
 * 404). The shell of Privacy and Terms on the landing canvas: a way home at the top, one line and a button home, the
 * footer. No motion and no script of its own.
 */
export default function NotFound() {
  return (
    <div className="flex min-h-dvh flex-col">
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
      <main id="main" tabIndex={-1} className="flex flex-1 items-center px-5 py-20 outline-none md:px-10 md:py-28">
        <div className="mx-auto flex max-w-[680px] flex-col items-center gap-6 text-center md:gap-8">
          <h1 className="type-section-title text-balance text-fg">Page not found</h1>
          <p className="type-lead text-pretty text-fg-2">There is nothing at this address. The link may be old, or the address may have a typo.</p>
          <Cta href="/" variant="primary">
            Go to the home page
          </Cta>
        </div>
      </main>
      <SiteFooter />
    </div>
  );
}
