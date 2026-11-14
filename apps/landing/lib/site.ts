/**
 * Site wide settings. Change these in one place before launch.
 *
 * SITE_URL is used for canonical links, the sitemap and absolute Open Graph URLs.
 * Set NEXT_PUBLIC_SITE_URL at build time once the domain is chosen.
 */
export const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL ?? "https://creativevault.app").replace(/\/$/, "");

export const SITE_NAME = "CreativeVault";

export const SITE_TITLE = "CreativeVault: save any part of any website for your AI";

export const SITE_DESCRIPTION =
  "Save sections, colours, fonts and animation timing from any website, with their code, in a private library on your Mac. Paste any save into Claude, ChatGPT or any AI chat. Free for 20 saves, then 49 € once.";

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
  { href: "#what-you-can-save", label: "What you can save" },
  { href: "#how-it-works", label: "How it works" },
  { href: "#your-ai", label: "Your AI" },
  { href: "#pricing", label: "Pricing" },
  { href: "#questions", label: "Questions" },
] as const;
