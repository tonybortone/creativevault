import raw from "./captured.json";

/*
 * What the real capture recorded (work item L3): written by capture/build-manifest.mjs into captured.json from the
 * real app, extension and search, never by hand. Until the capture runs, captured.json is the stub
 * { "capturedAt": null } and CAPTURED is null, so every component that shows captured media renders
 * <ContentSlot /> instead. Any real site with good design may be saved; every example is the save as the app wrote it.
 */

/** A save made during the capture, with its plain title from step 3. */
export type CapturedSave = { id: string; target: string; title: string; kind: string; space: string; domain: string };

/**
 * One search result: the save, the app's reason label ("colour 100%", "font Anton 400", "text in image") and, for a
 * colour reason, the colour the app's chip shows (SearchReason.hex).
 */
export type SearchHit = { id: string; title: string; reason: string | null; hex?: string | null };

/** One step of card A: the query, when the field's icon changes, every hit in order, and the hits among the six thumbnails. */
export type SearchStep = {
  kind: "colour" | "font" | "text";
  query: string;
  /** [ms from the step's start, the colour dot's hex, or null for the magnifier]. */
  icon: Array<[number, string | null]>;
  hits: SearchHit[];
  lit: string[];
};

/** A receipt in card B, computed with capture/receipt-rules.mjs from the real save. */
export type Receipt = {
  target: string;
  space: string;
  parts: string[];
  swatches: string[];
  /** `src` is the picture's path in public without its extension; .avif and .webp both exist. */
  thumb: { kind: "image"; src: string; contain?: boolean } | { kind: "colours"; colours: string[] } | { kind: "fonts"; src: string };
  /** What receiptParts read ([{ save, files }]), recorded so a test can run the rules again. */
  inputs?: unknown[];
};

/** A rectangle as fractions of a still, 0 to 1. */
export type Box = { x: number; y: number; w: number; h: number };

export type Captured = {
  capturedAt: string;
  saves: CapturedSave[];
  search: { grid: string[]; phone: string[]; steps: SearchStep[] };
  receipts: Receipt[];
  copyForAI: { lines: string[] };
  /** The first colours of the palette save, for the hero pill sticker. */
  palette: string[];
  /** The cards in the hero still that the sentence's kinds point at. */
  heroCards: { section: Box; animation: Box; colour: Box; font: Box; image: Box };
  /** Alt text of the kinds browser stills, by tab id. */
  alt: Record<string, string>;
};

const data = raw as { capturedAt: string | null };

/** The capture, or null while it has not run. */
export const CAPTURED: Captured | null = data.capturedAt ? (data as unknown as Captured) : null;
