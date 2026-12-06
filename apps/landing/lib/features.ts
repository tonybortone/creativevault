/**
 * What ships in which version: the one feature status list for the landing page.
 * The FAQ and the page copy read from here (the Coming tags and the FAQ lines about what comes next), so they
 * cannot contradict each other. A test checks that no copy writes a version number by hand.
 * When a feature ships, set its `release` to CURRENT_RELEASE: its tag goes away and the FAQ changes with it.
 *
 * `release` is a version ("0.1", the current release, or a later one once it is chosen) or "later" (no version
 * chosen yet; its tag reads "Coming soon"). Versions follow the app's own: 0.1.0 is release "0.1".
 * Keep each feature on one line: the test reads them with a regular expression.
 *
 * Checked against v0.1.1 on 30 Nov: motion saves keep the timing of CSS and Web Animations API animations, or record a
 * short video of up to 30 seconds; posts and videos save as ideas with their link.
 * Connecting AI apps is built into the Mac app (its MCP helper, Settings › AI apps) and ships with the next app
 * release, so it stays "later" until that release. Only apps that can start a helper on the Mac connect, so the
 * name says Claude and Cursor, never ChatGPT.
 * Search by colour, font and the words in pictures ships: it is in the released app (SearchIndex, the reason chips),
 * and the founder marked it shipped on 30 Nov.
 */
export const CURRENT_RELEASE = "0.1";

export const FEATURES = {
  sections: { name: "Sections and whole pages, with their HTML and CSS", release: "0.1" },
  motionTiming: { name: "The timing of CSS animations and transitions", release: "0.1" },
  colours: { name: "Colour palettes, exported as CSS, Tailwind, JSON or Figma variables", release: "0.1" },
  fonts: { name: "Fonts, with their weights", release: "0.1" },
  images: { name: "Images, and icons as SVG files", release: "0.1" },
  links: { name: "Links", release: "0.1" },
  posts: { name: "Posts and videos, as ideas with their link", release: "0.1" },
  copyForAi: { name: "Copy for AI, into any AI chat", release: "0.1" },
  connectAi: { name: "Connecting Claude, Cursor and other AI apps to your library", release: "later" },
  search: { name: "Search by colour, font and the words in pictures", release: "0.1" },
} as const satisfies Record<string, { name: string; release: `${number}.${number}` | "later" }>;

export type FeatureId = keyof typeof FEATURES;

/** True while a feature is not in the current release. */
export function isComing(id: FeatureId): boolean {
  return FEATURES[id].release !== CURRENT_RELEASE;
}

/** "Coming in 0.2" once a version is chosen, or "Coming soon", while the feature is not out yet; otherwise null. */
export function comingLabel(id: FeatureId): string | null {
  if (!isComing(id)) return null;
  const release: string = FEATURES[id].release;
  return release === "later" ? "Coming soon" : `Coming in ${release}`;
}

/** The label inside a sentence: "coming in 0.2" or "coming soon". Empty once the feature has shipped. */
export function comingPhrase(id: FeatureId): string {
  const label = comingLabel(id);
  return label ? label.charAt(0).toLowerCase() + label.slice(1) : "";
}
