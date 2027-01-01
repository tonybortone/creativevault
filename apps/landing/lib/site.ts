import { isComing } from "./features";

/**
 * Site wide settings. Change these in one place before launch.
 *
 * SITE_URL is used for canonical links, the sitemap and absolute Open Graph URLs. next.config.ts sets
 * NEXT_PUBLIC_SITE_URL from scripts/site-url.mjs: the variable itself once a domain is bought, or the Vercel address.
 * Any other build is local, so it points at the local preview (npm start); a host build without an address fails
 * (test/launch.test.mjs). No domain is assumed: the founder owns none yet (30 Nov 2026).
 */
export const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL ?? "http://127.0.0.1:4311").replace(/\/$/, "");

export const SITE_NAME = "CreativeVault";

/** The Open Graph locale of every page: the copy is British English (colours, licence). */
export const OG_LOCALE = "en_GB";

export const SITE_TITLE = "CreativeVault: save any part of any website for your AI";

/**
 * Describes only what ships: the search sentence appears once search is out (lib/features.ts).
 * Each variant is 155 characters or fewer, so search results show it whole, and opens with "Free and open source".
 */
export const SITE_DESCRIPTION = isComing("search")
  ? "Free and open source Mac app. Save colours, fonts, animations and sections with their code from any website, and paste any save into an AI chat."
  : "Free and open source Mac app. Save colours, fonts, animations and sections with their code from any website, then find any save by colour, font or words.";

/**
 * Where the buttons go. The source is public on GitHub, and both downloads live on its latest release.
 * The Chrome extension is not in the Chrome Web Store, so Get the Chrome extension opens the install steps in the README.
 * Privacy and Terms are pages of this site (app/privacy, app/terms). Plain strings, so test/launch.test.mjs can read them.
 */
export const LINKS = {
  downloadMac: "https://github.com/tonybortone/creativevault/releases/latest",
  addToChrome: "https://github.com/tonybortone/creativevault#add-the-extension-to-chrome",
  /** The README's steps for the first open of an app that is not notarised. */
  installSteps: "https://github.com/tonybortone/creativevault#open-the-app-the-first-time",
  source: "https://github.com/tonybortone/creativevault",
  author: "https://github.com/tonybortone",
  privacy: "/privacy",
  terms: "/terms",
  contact: "mailto:hello@designcheer.com",
} as const;

/**
 * The one line installer, scripts/install.sh in the repository (founder, 30 Nov 2026). The app is signed ad hoc and
 * not notarised, so macOS stops a copy downloaded in a browser at its first open. The script checks for macOS 14 or
 * later, downloads the latest release's Mac zip and SHA256SUMS.txt with curl, checks the zip against it, puts
 * CreativeVault.app in /Applications and opens it, never with sudo. A download made with curl carries no quarantine
 * flag, so macOS does not stop that first open. The Chrome extension still needs one step in your browser.
 * The install box in the open source card (components/ui/install-command.tsx) shows the command, and the hero's note
 * links to it by `anchor`. Plain strings, so test/landing.test.mjs can read them.
 */
export const INSTALL = {
  anchor: "install",
  script: "https://raw.githubusercontent.com/tonybortone/creativevault/main/scripts/install.sh",
  command: "curl -fsSL https://raw.githubusercontent.com/tonybortone/creativevault/main/scripts/install.sh | sh",
} as const;

/** Sections linked from the nav, in page order. */
export const NAV_LINKS = [
  { href: "#how-it-works", label: "How it works" },
  { href: "#what-you-can-save", label: "What you can save" },
  { href: "#open-source", label: "Open source" },
  { href: "#questions", label: "Questions" },
] as const;
