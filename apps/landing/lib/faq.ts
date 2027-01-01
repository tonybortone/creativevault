import { comingPhrase, isComing } from "./features";

/**
 * Questions. The first answer started in Figma; the others are drafted from docs/scope.md and docs/spec.md
 * and need a final read before launch (see the app README).
 * Answers describe what ships today. Anything that depends on a version reads it from the feature status list
 * (lib/features.ts), so the FAQ and the page always say the same thing, and nothing writes a version by hand.
 * The answer about more than one Mac claims only what is true today: plain files in a folder, which can live in iCloud Drive.
 * Where the facts come from: the pages that cannot be captured are the extension's own list
 * (apps/extension/src/shared/restricted.ts, and its help text "Works on most websites"); the browsers are the app's
 * list (apps/mac ChromiumBrowser.all), named as in the message it shows when none is installed
 * (ChromiumBrowser.noneInstalledMessage), and a Mac test checks that both name every browser; the search answer follows SearchIndex.swift
 * and its reason labels; Copy for AI follows docs/spec.md, section 4; Copy for Figma and Copy for Webflow follow docs/spec.md, section 4
 * (shown on the founder's word, 30 Nov 2026). The install answer follows scripts/install.sh as INSTALL in lib/site.ts
 * describes it, and the extension's step follows the README, Add the extension to Chrome.
 */

/** Said once the AI connection ships; until then it is named only in "What is coming next?". */
const AI_APPS_SHIPPED = isComing("connectAi") ? "" : "You can also connect them to your library once.";

/** Motion records the part of the page or the area picked, as video (docs/spec.md, section 3). */
const MOTION = isComing("motionTiming")
  ? `Saving animations is ${comingPhrase("motionTiming")}.`
  : "Animations save as a short video of the part of the page you choose, up to 30 seconds, and keep their duration, delay and easing when CSS or the Web Animations API runs them.";

/** What is still to come, one sentence per feature, in this order. Empty once everything has shipped. */
const COMING_NEXT = [
  isComing("search") ? `Search by colour, font and the words in pictures is ${comingPhrase("search")}.` : "",
  isComing("connectAi") ? `Connecting Claude, ChatGPT, Gemini or Cursor to your library directly is ${comingPhrase("connectAi")}.` : "",
]
  .filter(Boolean)
  .join(" ");

const join = (...parts: string[]) => parts.filter(Boolean).join(" ");

const QUESTIONS: Array<{ q: string; a: string; shown: boolean }> = [
  {
    q: "Is it a way to copy websites?",
    a: "It keeps the real code of the sections you save, so you can learn from it. What you publish should be your own work.",
    shown: true,
  },
  {
    q: "Can my AI install it for me?",
    a: "Yes. Ask Claude Code, Codex or Cursor to run the install command on this page, or paste it in Terminal yourself. It downloads the latest release from GitHub, checks it against the release's checksums, puts CreativeVault in Applications and opens it. The Chrome extension still needs one step in your browser, which the app's setup walks you through.",
    shown: true,
  },
  {
    q: "Can I paste a save into Figma or Webflow?",
    a: "Yes. Copy for Figma and Copy for Webflow turn a section, a page or an animation into layers you can edit: boxes and real text. Copy for Figma cuts the pictures from the save's own screenshot; Copy for Webflow keeps them as links to the website they came from, so Webflow loads them from there. When a save cannot make good layers, Copy for Figma pastes its picture instead and says why. Copy for Webflow works in the Webflow Designer in Chrome, Arc, Edge or Brave.",
    shown: true,
  },
  {
    q: "Where are my saves stored?",
    a: "In a folder on your Mac that you choose. Every save is a set of plain files you can open, back up or move. CreativeVault never receives your saves, and there is no account.",
    shown: true,
  },
  {
    q: "Can I use it on more than one Mac?",
    a: "Yes. Install it on every Mac you use. Your library is plain files in a folder you choose, in iCloud Drive if you like.",
    shown: true,
  },
  {
    q: "What can I search for?",
    a: "Words in titles, notes, code and pictures, a colour as a hex code such as #FE4A34 or a word such as red, or a font such as Anton. A save found by its colour, a font or the words in a picture carries a small chip that says why, such as colour 96% or text in image.",
    shown: !isComing("search"),
  },
  {
    q: "Which AI apps does it work with?",
    a: join(
      "Any of them. Copy for AI puts a save on your clipboard, ready to paste into Claude, ChatGPT, Gemini or Cursor. A section comes with its code, fonts, colours and a screenshot. An animation comes as its video file and its link, and some chats keep only the video. Links, posts and videos come as their title, link and picture.",
      AI_APPS_SHIPPED,
    ),
    shown: true,
  },
  {
    q: "Which browsers does it work with?",
    a: "Chrome, Arc, Brave, Dia, Edge, Opera, Opera GX, Vivaldi and Chromium on a Mac, and the test builds of Chrome, Brave, Edge, Opera and Vivaldi. Safari and Firefox are not supported.",
    shown: true,
  },
  {
    q: "Is it free?",
    a: "Yes. CreativeVault is free and open source under the GNU GPL, version 3 or later. There is no save limit, no account and no subscription.",
    shown: true,
  },
  {
    q: "Can it save every website?",
    a: join(
      "Almost all of them. Sections, fonts, colours, images and links save from the websites you visit. Chrome's own pages, the Chrome Web Store and PDFs cannot be captured, and neither can some protected videos.",
      MOTION,
    ),
    shown: true,
  },
  {
    q: "What is coming next?",
    a: COMING_NEXT,
    shown: COMING_NEXT.length > 0,
  },
  {
    q: "Does it work on Windows?",
    a: "No. CreativeVault is a Mac app with a Chrome extension.",
    shown: true,
  },
];

export const FAQ: Array<{ q: string; a: string }> = QUESTIONS.filter((x) => x.shown).map(({ q, a }) => ({ q, a }));
