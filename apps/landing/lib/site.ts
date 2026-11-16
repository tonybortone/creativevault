import { isComing } from "./features";

/**
 * Site wide settings. Change these in one place before launch.
 *
 * SITE_URL is used for canonical links, the sitemap and absolute Open Graph URLs.
 * Set NEXT_PUBLIC_SITE_URL at build time once the domain is chosen.
 */
export const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL ?? "https://creativevault.app").replace(/\/$/, "");

export const SITE_NAME = "CreativeVault";

export const SITE_TITLE = "CreativeVault: save any part of any website for your AI";

/** Describes only what ships: the search sentence appears once search is out (lib/features.ts). */
export const SITE_DESCRIPTION = isComing("search")
  ? "Save sections, colours, fonts and animation timing from any website, with their code, in a private library on your Mac. Paste any save into any AI chat. Free for 20 saves, then 49 € once."
  : "Save sections, colours, fonts and animation timing from any website, with their code, in a private library on your Mac. Find any save by colour, font or words. Free for 20 saves, then 49 € once.";

/**
 * Placeholder links until the Mac download and the Chrome Web Store listing exist.
 * They point to the pricing section so nothing breaks while the product is in progress.
 */
export const LINKS = {
  downloadMac: "#pricing",
  addToChrome: "#pricing",
  privacy: "#privacy",
  terms: "#terms",
  contact: "mailto:hello@designcheer.com",
} as const;

/** Sections linked from the nav, in page order. */
export const NAV_LINKS = [
  { href: "#how-it-works", label: "How it works" },
  { href: "#what-you-can-save", label: "What you can save" },
  { href: "#pricing", label: "Pricing" },
  { href: "#questions", label: "Questions" },
] as const;
