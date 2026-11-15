import type { Kind } from "@/components/ui/kind-tag";
import type { SlotId } from "./content";

/**
 * The rows of the kinds browser (specs/landing-bento.md 4.2): one tab per kind of save, each with one real preview.
 * Sections is the page's only video: the real helper picking a real page. The others are stills of the app's
 * detail of a real save. Their alt text comes from lib/captured.json (it names what the capture holds).
 * A row with a `slot` shows only once that slot is cleared (lib/content.ts).
 */
export type KindRow = {
  id: string;
  label: string;
  kind: Kind;
  title: string;
  line: string;
  media: { type: "video"; name: string; label: string } | { type: "still"; name: string };
  slot?: SlotId;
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
        "The CreativeVault helper in Chrome on designcheer.com: the hero is outlined, then saved to Inspiration with its code, colours and fonts.",
    },
  },
  {
    id: "animations",
    label: "Animations",
    kind: "animation",
    title: "Motion, with its timing",
    line: "The timing of CSS animations and transitions: duration, delay and easing.",
    media: { type: "still", name: "kind-animation" },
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
    kind: "icon",
    title: "Images and icons",
    line: "Pictures as the page serves them, and icons as SVG files.",
    media: { type: "still", name: "kind-images" },
  },
  {
    id: "links",
    label: "Links",
    kind: "link",
    title: "Links, nothing more",
    line: "Just the address, when that is all you need.",
    media: { type: "still", name: "kind-links" },
  },
  {
    id: "posts",
    label: "Posts and videos",
    kind: "post",
    title: "Posts and videos, as ideas",
    line: "Posts and videos kept as ideas, each with its link.",
    media: { type: "still", name: "kind-posts" },
    slot: "kinds.posts",
  },
];
