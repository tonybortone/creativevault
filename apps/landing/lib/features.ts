/**
 * What ships in which version: the one feature status list for the landing page.
 * The FAQ and the page copy read from here (the Coming tags and the FAQ lines about what comes next), so they
 * cannot contradict each other. A test checks that no copy writes a version number by hand.
 * When a feature ships, set its `release` to CURRENT_RELEASE: its tag goes away and the FAQ changes with it.
 *
 * `release` is "1.0", "1.1" or "later" (no version chosen yet; its tag reads "Coming soon"). Keep each feature on
 * one line: the test reads them with a regular expression.
 *
 * Checked against the build on 14 Nov: motion saves read the timing of CSS animations and transitions (no video),
 * posts and videos save as ideas with their link, and connecting AI apps (MCP, packages/mcp) is not started.
 * Search by colour, font and the words in pictures exists in the app; whether it ships in the first paid release is
 * the founder's open question 6, so it stays "later" until answered.
 */
export const CURRENT_RELEASE = "1.0";

export const FEATURES = {
  sections: { name: "Sections and whole pages, with their HTML and CSS", release: "1.0" },
  motionTiming: { name: "The timing of CSS animations and transitions", release: "1.0" },
  colours: { name: "Colour palettes, exported as CSS, Tailwind, JSON or Figma variables", release: "1.0" },
  fonts: { name: "Fonts, with their weights", release: "1.0" },
  images: { name: "Images, and icons as SVG files", release: "1.0" },
  links: { name: "Links", release: "1.0" },
  posts: { name: "Posts and videos, as ideas with their link", release: "1.0" },
  copyForAi: { name: "Copy for AI, into any AI chat", release: "1.0" },
  connectAi: { name: "Connecting Claude, ChatGPT, Gemini and Cursor to your library", release: "1.1" },
  search: { name: "Search by colour, font and the words in pictures", release: "later" },
} as const satisfies Record<string, { name: string; release: "1.0" | "1.1" | "later" }>;

export type FeatureId = keyof typeof FEATURES;

/** True while a feature is not in the current release. */
export function isComing(id: FeatureId): boolean {
  return FEATURES[id].release !== CURRENT_RELEASE;
}

/** "Coming in 1.1", or "Coming soon" when no version is chosen, while the feature is not out yet; otherwise null. */
export function comingLabel(id: FeatureId): string | null {
  if (!isComing(id)) return null;
  const release: string = FEATURES[id].release;
  return release === "later" ? "Coming soon" : `Coming in ${release}`;
}

/** The label inside a sentence: "coming in 1.1" or "coming soon". Empty once the feature has shipped. */
export function comingPhrase(id: FeatureId): string {
  const label = comingLabel(id);
  return label ? label.charAt(0).toLowerCase() + label.slice(1) : "";
}
