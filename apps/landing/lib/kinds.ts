import type { Kind } from "@/components/ui/kind-tag";

/**
 * The rows of the kinds browser (specs/landing-bento.md 4.2): one tab per kind of save, each with one real preview.
 * Sections and Animations are videos of the real Chrome extension on a real page: picking a section, and recording
 * the moving ticker with Motion › Record (the founder asked on 30 Nov 2026 for an animation that moves). The others are
 * stills of the app's detail of a real save. Their alt text comes from lib/captured.json (it names what the capture holds).
 * Each row says what that kind of save keeps in the released app and extension: Motion records video up to
 * 30 seconds (docs/spec.md, section 3) and a link keeps its title and sharing picture. The kind chip is the app's
 * own kind for the save shown (SaveKind.displayName). There is no Posts and videos tab: its only real example was a
 * Dribbble shot, someone else's work, so the founder left it out on 30 Nov 2026 (the FAQ still names posts).
 */
export type KindRow = {
  id: string;
  label: string;
  kind: Kind;
  title: string;
  line: string;
  media: { type: "video"; name: string; label: string } | { type: "still"; name: string };
};

export const KIND_ROWS: KindRow[] = [
  {
    id: "sections",
    label: "Sections",
    kind: "section",
    title: "Sections, with their code",
    line: "Any part of a page, or the whole page, with its HTML and CSS.",
    media: {
      type: "video",
      name: "kind-section",
      label:
        "The CreativeVault Chrome extension on designcheer.com: the hero is outlined, then saved to Inspiration with its code, colours and fonts.",
    },
  },
  {
    id: "animations",
    label: "Animations",
    kind: "animation",
    title: "Animations, as short videos",
    line: "Record any part of a page for up to 30 seconds. CSS animations keep their duration, delay and easing too.",
    media: {
      type: "video",
      name: "kind-animation",
      label:
        "The CreativeVault Chrome extension on designcheer.com: the moving ticker is outlined in Motion, recorded for a few seconds, then saved to Motion as a video.",
    },
  },
  {
    id: "colours",
    label: "Colours",
    kind: "colour",
    title: "Colours, ready to export",
    line: "A site's palette as CSS, Tailwind, JSON, Figma variables or Adobe swatches.",
    media: { type: "still", name: "kind-colours" },
  },
  {
    id: "fonts",
    label: "Fonts",
    kind: "font",
    title: "Fonts, with their weights",
    line: "Every font a page uses, from the headings to the small print.",
    media: { type: "still", name: "kind-fonts" },
  },
  {
    id: "images",
    label: "Images and icons",
    kind: "image",
    title: "Images and icons",
    line: "Pictures as the page serves them, and icons as SVG files.",
    media: { type: "still", name: "kind-images" },
  },
  {
    id: "links",
    label: "Links",
    kind: "link",
    title: "Links, with their picture",
    line: "The address, with the page's title and its picture.",
    media: { type: "still", name: "kind-links" },
  },
];
