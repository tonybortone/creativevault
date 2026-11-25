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
  'prompt',
  'code',
  'board',
  'note',
  'book',
] as const;

export type SaveKind = (typeof SAVE_KINDS)[number];

/** The kinds every app writes, also one whose ping reply has no kinds list. */
export const LEGACY_KINDS = ['section', 'image', 'icon', 'font', 'colours', 'link', 'page', 'motion', 'post', 'video'] as const satisfies readonly SaveKind[];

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
  /** The original image, image.<ext>. */
  image?: string;
  fonts?: string[];
  /** The text of a prompt (prompt.txt or prompt.md), a code save (code/snippet.<ext>), a note (note.md) or a book's highlights (highlights.md). Readers open this path. */
  text?: string;
  /** What a prompt made, results/<n>.<ext>, in order, at most 12. */
  results?: string[];
}

export interface SaveSetting {
  key: string;
  value: string;
}

/** A variable of a prompt that has a default. Variables themselves are read from the text. */
export interface SaveVariable {
  name: string;
  default?: string;
}

export interface SaveSkill {
  name?: string;
  description?: string;
}

export interface SavePrompt {
  /** midjourney, kling, veo, runway, sora, claude, chatgpt or other (prompt.ts). Other values are kept. */
  tool?: string;
  /** The name shown when tool is other or not known. */
  toolName?: string;
  format?: 'text' | 'markdown';
  settings?: SaveSetting[];
  variables?: SaveVariable[];
  skill?: SaveSkill;
  /** The number the next result file takes. Never goes down. */
  nextResult?: number;
}

export interface SaveCode {
  /** An id from CODE_LANGUAGES (code.ts); text when not known. */
  language?: string;
  languageFrom?: 'page' | 'file' | 'detected' | 'user';
  fileName?: string;
  lines?: number;
  /** Only the lines an editor had drawn were saved. */
  partial?: boolean;
}

export interface SaveBoardItem {
  /** board/<n>.<ext> */
  file: string;
  caption?: string;
  /** Where the picture came from, http or https only. */
  sourceURL?: string;
  /** ULID of the save it was copied from. */
  from?: string;
  width?: number;
  height?: number;
}

export interface SaveBoard {
  items?: SaveBoardItem[];
  /** The number the next board picture takes. Never goes down. */
  nextNumber?: number;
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
  prompt?: SavePrompt;
  code?: SaveCode;
  board?: SaveBoard;
  book?: SaveBook;
  /** ISO 8601 date and time the text of a note or the highlights of a book last changed. Written by the Mac app. */
  editedAt?: string;
}

/** Where a book is: on the list, being read, or read. */
export const BOOK_STATUSES = ['toRead', 'reading', 'finished'] as const;
export type BookStatus = (typeof BOOK_STATUSES)[number];

/** A book, added in the Mac app. Its highlights are in files.text (highlights.md), its cover in files.preview (cover.jpg). */
export interface SaveBook {
  /** In the order the book gives them, at most 20. */
  authors?: string[];
  /** Missing reads as toRead. Another word (1 to 32 letters) is a newer app's, kept as written and read as toRead. */
  status?: BookStatus | (string & {});
  /** Calendar dates, YYYY-MM-DD. */
  startedOn?: string;
  finishedOn?: string;
  pages?: number;
  currentPage?: number;
  /** 0 to 100, for a book read by percent (an ebook with no pages). */
  percent?: number;
  /** ISBN 10 or 13, digits only (an ISBN 10 may end with X). */
  isbn?: string;
  /** The Open Library work (OL…W) or edition (OL…M) it was found as. */
  openLibrary?: string;
  /** The year it was first published. */
  year?: number;
}

/** One passage worth keeping, as highlights.md holds it (docs/spec.md). */
export interface Highlight {
  /** The passage. Empty for a note on its own. */
  text: string;
  /** The reader's own note on it. */
  note?: string;
  page?: string;
  location?: string;
  /** YYYY-MM-DD. */
  added?: string;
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
