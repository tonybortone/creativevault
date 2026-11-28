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
  ? "Save sections, colours, fonts and animation timing from any website, with their code, in a private library on your Mac. Paste any save into any AI chat. Free and open source."
  : "Save sections, colours, fonts and animation timing from any website, with their code, in a private library on your Mac. Find any save by colour, font or words. Free and open source.";

/**
 * Where the buttons go. The source is public on GitHub, and both downloads live on its latest release.
 * The Chrome extension is not in the Chrome Web Store, so Add to Chrome opens the install steps in the README.
 * Privacy and Terms are still placeholders. Plain strings, so test/launch.test.mjs can read them.
 */
export const LINKS = {
  downloadMac: "https://github.com/tonybortone/creativevault/releases/latest",
  addToChrome: "https://github.com/tonybortone/creativevault#add-the-extension-to-chrome",
  source: "https://github.com/tonybortone/creativevault",
  author: "https://github.com/tonybortone",
  privacy: "#privacy",
  terms: "#terms",
  contact: "mailto:hello@designcheer.com",
} as const;

/** Sections linked from the nav, in page order. */
export const NAV_LINKS = [
  { href: "#how-it-works", label: "How it works" },
  { href: "#what-you-can-save", label: "What you can save" },
  { href: "#open-source", label: "Open source" },
  { href: "#questions", label: "Questions" },
] as const;
