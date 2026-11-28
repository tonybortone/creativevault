// Builds save objects (schema/save.schema.json) and the files that go with
// them, then hands them to the background, which talks to the Mac app.

import {
  LIBRARY_FILES,
  codeTitle,
  createSave,
  extensionFor,
  filesBytes,
  promptSkill,
  promptTitle,
  type FontFile,
  type FontEntry,
  type PaletteEntry,
  type Save,
  type SaveFilesPayload,
  type SaveKind,
  type SaveMotion,
} from '@creativevault/core';
import type { HostSaveReply, Rect, ShotReply, ToBackground } from '../shared/messages';
import type { RecordingPoster } from '../shared/tabVideo';
import { send } from './instance';
import type { SectionCapture } from './extract/section';
import type { SelectionCapture } from './selection';
import { postAround } from './post';

export interface Built {
  save: Save;
  files: SaveFilesPayload;
  bytes: number;
}

function pageInfo() {
  return { url: location.href, pageTitle: document.title };
}

/**
 * Where a part came from: the page, or the post it sits in when the page is
 * a feed (x.com/home): the link around the post's time stamp, on the same
 * site, so Open and Copy for AI reach the post. The page's title stays.
 */
function partInfo(part: Element | null | undefined) {
  const permalink = part?.isConnected ? postAround(part)?.permalink : null;
  return { ...pageInfo(), ...(permalink ? { url: permalink } : {}) };
}

function fileList(files: SaveFilesPayload) {
  return {
    preview: files.preview ? LIBRARY_FILES.preview : undefined,
    screenshot: files.screenshot ? LIBRARY_FILES.screenshot : undefined,
    html: files.html ? LIBRARY_FILES.html : undefined,
    css: files.css ? LIBRARY_FILES.css : undefined,
  };
}

/** Decoded bytes, as the app counts them: data URLs, text and font lists. */
const sizeOf = (files: SaveFilesPayload): number => filesBytes(files);

const toFonts = (fonts: FontEntry[]) => fonts.map((f) => ({ family: f.family, weights: f.weights, usage: f.usage }));
const toColours = (colours: PaletteEntry[]) => colours.map((c) => ({ name: c.name, hex: c.hex, role: c.role, coverage: c.coverage }));

/**
 * A Motion save's pictures from its own recording: preview.webp and
 * screenshot.png are a frame of the video (the recorder's poster), and the
 * box is the recorded rectangle, the whole of that picture, as for an Area.
 * Null when the recorder kept no frame: the save then takes a screenshot.
 */
export function recordingShot(poster: RecordingPoster | undefined, area: Rect): ShotReply | null {
  if (!poster) return null;
  const width = Math.round(area.width);
  const height = Math.round(area.height);
  return {
    ok: true,
    preview: poster.preview,
    screenshot: poster.screenshot,
    bytes: poster.bytes,
    width: poster.width,
    height: poster.height,
    box: { x: 0, y: 0, width, height, scrollX: Math.round(area.x), scrollY: Math.round(area.y), viewportWidth: width, viewportHeight: height },
  };
}

export function buildPartSave(input: {
  kind: SaveKind;
  space: string;
  capture: SectionCapture;
  shot: ShotReply | null;
  motion?: SaveMotion;
  /** The part on the page: a part in a post links to the post. */
  part?: Element | null;
}): Built {
  const files: SaveFilesPayload = { html: input.capture.html, css: input.capture.css };
  if (input.shot?.ok) {
    if (input.shot.screenshot) files.screenshot = input.shot.screenshot;
    files.preview = input.shot.preview;
  }
  const save = createSave({
    kind: input.kind,
    title: input.capture.title,
    ...partInfo(input.part),
    space: input.space,
    files: fileList(files),
    // Where it is on screenshot.png when there is one, else its size.
    box: (input.shot?.ok && input.shot.box) || input.capture.box,
    fonts: toFonts(input.capture.fonts),
    colours: toColours(input.capture.colours.slice(0, 8)),
    motion: input.motion,
  });
  return { save, files, bytes: sizeOf(files) };
}

export function buildImageSave(input: {
  kind: 'image' | 'icon';
  space: string;
  title: string;
  shot: ShotReply | null;
  html?: string;
  /** The original file (data URL), for image saves. The app writes image.<ext>. */
  image?: string | null;
  box: { width: number; height: number };
  /** The image on the page: one in a post links to the post. */
  part?: Element | null;
}): Built {
  const files: SaveFilesPayload = {};
  if (input.kind === 'image' && input.image) files.image = input.image;
  if (input.shot?.ok) {
    if (input.shot.screenshot) files.screenshot = input.shot.screenshot;
    files.preview = input.shot.preview;
  }
  if (input.html) files.html = input.html;
  const box = (input.shot?.ok && input.shot.box) || input.box;
  const save = createSave({ kind: input.kind, title: input.title, ...partInfo(input.part), space: input.space, files: fileList(files), box });
  return { save, files, bytes: sizeOf(files) };
}

export function buildFontsSave(space: string, fonts: FontEntry[], domain: string, fontFiles: FontFile[] = []): Built {
  const save = createSave({
    kind: 'font',
    title: `Fonts from ${domain}`,
    ...pageInfo(),
    space,
    fonts: toFonts(fonts),
  });
  // The font files the page serves; the app writes them to fonts/<name>.
  const files: SaveFilesPayload = fontFiles.length ? { fonts: fontFiles } : {};
  return { save, files, bytes: sizeOf(files) };
}

export function buildColoursSave(space: string, colours: PaletteEntry[], domain: string): Built {
  const save = createSave({
    kind: 'colours',
    title: `Colours from ${domain}`,
    ...pageInfo(),
    space,
    colours: toColours(colours),
  });
  return { save, files: {}, bytes: 0 };
}

export function buildPageSave(input: { space: string; html: string; css: string; shot: ShotReply | null; fonts: FontEntry[]; colours: PaletteEntry[] }): Built {
  const files: SaveFilesPayload = { html: input.html, css: input.css };
  if (input.shot?.ok) {
    // The whole page, stitched; its box is the page's size.
    if (input.shot.screenshot) files.screenshot = input.shot.screenshot;
    files.preview = input.shot.preview;
  }
  const save = createSave({
    kind: 'page',
    title: document.title || location.hostname,
    ...pageInfo(),
    space: input.space,
    files: fileList(files),
    box: { width: document.documentElement.scrollWidth, height: document.documentElement.scrollHeight },
    fonts: toFonts(input.fonts),
    colours: toColours(input.colours.slice(0, 8)),
  });
  return { save, files, bytes: sizeOf(files) };
}

export function buildLinkSave(space: string, shot: ShotReply | null, kind: 'link' | 'post' | 'video' = 'link', title?: string): Built {
  const files: SaveFilesPayload = {};
  if (shot?.ok) files.preview = shot.preview;
  const save = createSave({ kind, title: title || document.title || location.hostname, ...pageInfo(), space, files: fileList(files) });
  return { save, files, bytes: sizeOf(files) };
}

/**
 * A Prompt save from selected text (save-kinds 3.6): the text in prompt.txt,
 * or prompt.md when it came from a Markdown file; a skill's front matter
 * names it, and makes the tool claude when the page names none.
 */
export function buildPromptSave(input: { space: string; capture: SelectionCapture; tool: string | null; results: string[]; favicon?: string }): Built {
  const { capture } = input;
  const markdown = /\.md$/i.test(capture.fileName ?? '') || /\.md$/i.test(location.pathname);
  const format = markdown ? 'markdown' : 'text';
  const skill = markdown ? promptSkill(capture.text) : null;
  const tool = input.tool ?? (skill ? 'claude' : null);
  const files: SaveFilesPayload = { text: capture.text };
  if (input.results.length) files.results = input.results;
  if (input.favicon) files.favicon = input.favicon;
  const save = createSave({
    kind: 'prompt',
    title: promptTitle(capture.text, format, skill),
    ...pageInfo(),
    space: input.space,
    files: { text: markdown ? LIBRARY_FILES.promptMarkdown : LIBRARY_FILES.promptText },
    prompt: { tool: tool ?? undefined, format, skill: skill ?? undefined },
  });
  return { save, files, bytes: sizeOf(files) };
}

/** A Code save from a code block or selected code: the text in code/snippet.<ext>, the selected lines in the address. */
export function buildCodeSave(input: {
  space: string;
  text: string;
  language: { id: string; from: string };
  fileName: string | null;
  lineAnchor: string | null;
  lines: number;
  partial: boolean;
  favicon?: string;
}): Built {
  const files: SaveFilesPayload = { text: input.text };
  if (input.favicon) files.favicon = input.favicon;
  const url = input.lineAnchor ? `${location.href.replace(/#.*$/, '')}${input.lineAnchor}` : location.href;
  const save = createSave({
    kind: 'code',
    title: codeTitle(input.text, input.language.id, input.fileName ?? undefined),
    url,
    pageTitle: document.title,
    space: input.space,
    files: { text: `${LIBRARY_FILES.snippet}.${extensionFor(input.language.id)}` },
    code: {
      language: input.language.id,
      languageFrom: input.language.from as 'page' | 'file' | 'detected' | 'user',
      fileName: input.fileName ?? undefined,
      lines: input.lines,
      partial: input.partial || undefined,
    },
  });
  return { save, files, bytes: sizeOf(files) };
}

export function sendSave(built: Built): Promise<HostSaveReply> {
  return send<HostSaveReply>({ type: 'host:save', save: built.save, files: built.files } satisfies ToBackground);
}
