// Types that mirror schema/save.schema.json. The schema is the contract;
// keep these in step with it (a unit test checks the field lists match).

export const SCHEMA_VERSION = 1 as const;

export const SAVE_KINDS = [
  'section',
  'image',
  'icon',
  'font',
  'colours',
  'link',
  'page',
  'motion',
  'post',
  'video',
] as const;

export type SaveKind = (typeof SAVE_KINDS)[number];

export interface SaveSource {
  url: string;
  domain: string;
  pageTitle?: string;
  /** Relative path to the favicon file inside the save folder. */
  favicon?: string;
}

export interface SaveFiles {
  preview?: string;
  screenshot?: string;
  html?: string;
  css?: string;
  video?: string;
  fonts?: string[];
}

/**
 * Where the element was when it was captured, in CSS pixels. width and
 * height are its border box. For a part, x and y place that box on
 * screenshot.png, measured from its top left corner (they can be negative,
 * or reach past the edges, when the part did not fit the window);
 * viewportWidth and viewportHeight are the area screenshot.png shows, so
 * its pixel width divided by viewportWidth is the scale; scrollX and scrollY
 * are the page scroll at that moment, so x + scrollX and y + scrollY place
 * the box on the whole page. A page save has width and height only.
 */
export interface SaveBox {
  width?: number;
  height?: number;
  x?: number;
  y?: number;
  scrollX?: number;
  scrollY?: number;
  viewportWidth?: number;
  viewportHeight?: number;
}

export interface SaveColour {
  name?: string;
  /** Always #RRGGBB, upper case. */
  hex: string;
  role?: string;
  /** Share of the captured area, 0 to 1. */
  coverage?: number;
}

export interface SaveFont {
  family: string;
  weights?: number[];
  usage?: string;
}

export interface SaveMotion {
  video?: string;
  /** Milliseconds. */
  duration?: number;
  easing?: string;
  delay?: string;
  properties?: string[];
  trigger?: string;
}

export interface Save {
  schemaVersion: typeof SCHEMA_VERSION;
  /** ULID. */
  id: string;
  kind: SaveKind;
  title: string;
  source: SaveSource;
  /** Space folder name, for example "inspiration". */
  space: string;
  /** ISO 8601 date and time. */
  createdAt: string;
  starred?: boolean;
  note?: string;
  files?: SaveFiles;
  box?: SaveBox;
  colours?: SaveColour[];
  fonts?: SaveFont[];
  motion?: SaveMotion;
}

/** Space colours, the same names as the accent tokens. */
export const SPACE_COLOURS = [
  'blue',
  'green',
  'orange',
  'pink',
  'purple',
  'red',
  'teal',
  'yellow',
  'indigo',
] as const;

export type SpaceColour = (typeof SPACE_COLOURS)[number];

export interface Space {
  name: string;
  /** Folder name under spaces/. */
  folder: string;
  /** An accent name, or neutral when the app sent a colour the tokens do not have. */
  colour: SpaceColour | 'neutral' | string;
  count: number;
}
