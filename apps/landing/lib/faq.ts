import { comingPhrase, isComing } from "./features";

/**
 * Questions. Only the first answer is written in Figma; the others are drafted from docs/scope.md and docs/spec.md
 * and need a final read before launch (see the app README).
 * Answers describe what ships today. Anything that depends on a version reads it from the feature status list
 * (lib/features.ts), so the FAQ and the page always say the same thing, and nothing writes a version by hand.
 * The answer about more than one Mac claims only what is true today: plain files in a folder, which can live in iCloud Drive.
 */

/** Said once the AI connection ships; until then it is named only in "What is coming next?". */
const AI_APPS_SHIPPED = isComing("connectAi") ? "" : "You can also connect them to your library once.";

const MOTION = isComing("motionTiming")
  ? `Animations, with their timing, are ${comingPhrase("motionTiming")}.`
  : "Animations keep their timing when they are CSS animations or transitions.";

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
    a: "No. It is a reference library for your own work. Save what inspires you, learn from it and make something new.",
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
    a: "Words in titles, notes, code and pictures, a colour as a hex code such as #FE4A34 or a word such as red, or a font such as Anton. Each result says why it matched.",
    shown: !isComing("search"),
  },
  {
    q: "Which AI apps does it work with?",
    a: join(
      "Any of them. Copy for AI puts a save on your clipboard as what it is, ready to paste into Claude, ChatGPT, Gemini or Cursor. A section comes with its code, fonts, colours and a screenshot. An animation comes as its video and link, and a post or an article as its title, link and picture.",
      AI_APPS_SHIPPED,
    ),
    shown: true,
  },
  {
    q: "Is it free?",
    a: "Yes. CreativeVault is free and open source under the GNU GPL, version 3 or later. There is no save limit, no account and no subscription.",
    shown: true,
  },
  {
    q: "Can it save every website?",
    a: join("Most of them. Sections, fonts, colours, images and links save from any page you can open in Chrome.", MOTION),
    shown: true,
  },
  {
    q: "What is coming next?",
    a: COMING_NEXT,
    shown: COMING_NEXT.length > 0,
  },
  {
    q: "Does it work on Windows?",
    a: "Not yet. CreativeVault is a Mac app with a helper for Chrome.",
    shown: true,
  },
];

export const FAQ: Array<{ q: string; a: string }> = QUESTIONS.filter((x) => x.shown).map(({ q, a }) => ({ q, a }));
