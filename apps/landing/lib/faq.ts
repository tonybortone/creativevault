import { FEATURES, isComing } from "./features";

/**
 * Questions. Only the first answer is written in Figma; the other six are drafted from docs/scope.md
 * and docs/spec.md and need a final read before launch (see the app README).
 * Answers describe what ships today. Anything that depends on a version reads it from the feature status list
 * (lib/features.ts), so the FAQ and the page always say the same thing.
 */

const AI_APPS = isComing("connectAi")
  ? `Connecting AI apps to your library directly comes in version ${FEATURES.connectAi.release}.`
  : "You can also connect Claude, ChatGPT, Gemini or Cursor to your library once.";

const MOTION = isComing("motionTiming")
  ? `Animations, with their timing, come in version ${FEATURES.motionTiming.release}.`
  : "Animations keep their timing when they are CSS animations or transitions.";

export const FAQ: Array<{ q: string; a: string }> = [
  {
    q: "Is it a way to copy websites?",
    a: "No. It is a reference library for your own work. Save what inspires you, learn from it and make something new.",
  },
  {
    q: "Where are my saves stored?",
    a: "In a folder on your Mac that you choose. Every save is a set of plain files, so you can open it, back it up or move it like any other file. We never receive your saves.",
  },
  {
    q: "Which AI apps does it work with?",
    a: `Paste any save into any AI chat with Copy for AI, code included. ${AI_APPS}`,
  },
  {
    q: "What happens after 20 free saves?",
    a: "Your saves stay yours and keep working. To save more, unlock CreativeVault once for 49 €. There is no subscription.",
  },
  {
    q: "Can I use it on more than one Mac?",
    a: "Yes. One licence works on up to 3 Macs. If you keep your library in iCloud Drive, which is optional, Apple syncs it to all of them.",
  },
  {
    q: "Does it work on Windows?",
    a: "Not yet. CreativeVault is a Mac app with a helper for Chrome.",
  },
  {
    q: "Can it save every website?",
    a: `Most of them. Sections, fonts, colours, images and links save from any page you can open in Chrome. ${MOTION}`,
  },
];
