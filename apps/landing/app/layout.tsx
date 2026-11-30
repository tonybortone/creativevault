import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import { OG_LOCALE, SITE_DESCRIPTION, SITE_NAME, SITE_TITLE, SITE_URL } from "@/lib/site";
import "./globals.css";

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: SITE_TITLE,
  description: SITE_DESCRIPTION,
  applicationName: SITE_NAME,
  authors: [{ name: "DesignCheer" }],
  creator: "DesignCheer",
  keywords: [
    "save website sections",
    "save web animations",
    "colour palette from website",
    "design inspiration library",
    "Mac app",
    "Chrome extension",
    "Copy for AI",
  ],
  alternates: { canonical: "/" },
  openGraph: {
    type: "website",
    url: "/",
    siteName: SITE_NAME,
    title: SITE_TITLE,
    description: SITE_DESCRIPTION,
    locale: OG_LOCALE,
  },
  twitter: {
    card: "summary_large_image",
    title: SITE_TITLE,
    description: SITE_DESCRIPTION,
  },
  robots: { index: true, follow: true },
};

/*
 * The page without JavaScript:
 * the scroll reveals show their content as it is. Only the reveal wrappers and their items (data-reveal-item) are
 * forced visible, never the inline rest frames inside the bento cards, so the loops still read right;
 * every FAQ answer is open, as the first one is with JavaScript (questions.tsx);
 * the kinds browser lists the title and line of every row (kind-tabs.tsx);
 * controls and labels that need JavaScript (data-needs-js) are hidden.
 */
const NO_SCRIPT = [
  "[data-reveal],[data-reveal-item]{opacity:1!important;transform:none!important;filter:none!important}",
  "[data-faq-answer]{grid-template-rows:1fr!important;margin-top:-.75rem!important}",
  "@media (min-width:48rem){[data-faq-answer]{margin-top:-1.25rem!important}}",
  "[data-faq-answer] p{opacity:1!important;translate:none!important}",
  "[data-kind-captions]{display:flex!important;flex-direction:column;gap:1.25rem}",
  "[data-kind-sizer]{visibility:visible!important}",
  "[data-kind-caption],[data-needs-js]{display:none!important}",
  "[data-kinds]{grid-template-columns:1fr!important}",
].join("");

export const viewport: Viewport = {
  themeColor: "#121212",
  colorScheme: "dark",
  width: "device-width",
  initialScale: 1,
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" data-theme="dark">
      <head>
        {/* The fallback for a page without JavaScript (NO_SCRIPT above). */}
        <noscript>
          <style>{NO_SCRIPT}</style>
        </noscript>
      </head>
      <body>{children}</body>
    </html>
  );
}
