// Builds save objects (schema/save.schema.json) and the files that go with
// them, then hands them to the background, which talks to the Mac app.

import {
  LIBRARY_FILES,
  createSave,
  filesBytes,
  type FontFile,
  type FontEntry,
  type PaletteEntry,
  type Save,
  type SaveFilesPayload,
  type SaveKind,
  type SaveMotion,
} from '@creativevault/core';
import type { HostSaveReply, ShotReply, ToBackground } from '../shared/messages';
import type { SectionCapture } from './extract/section';

export interface Built {
  save: Save;
  files: SaveFilesPayload;
  bytes: number;
}

function pageInfo() {
  return { url: location.href, pageTitle: document.title };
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

export function buildPartSave(input: {
  kind: SaveKind;
  space: string;
  capture: SectionCapture;
  shot: ShotReply | null;
  motion?: SaveMotion;
}): Built {
  const files: SaveFilesPayload = { html: input.capture.html, css: input.capture.css };
  if (input.shot?.ok) {
    if (input.shot.screenshot) files.screenshot = input.shot.screenshot;
    files.preview = input.shot.preview;
  }
  const save = createSave({
    kind: input.kind,
    title: input.capture.title,
    ...pageInfo(),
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
}): Built {
  const files: SaveFilesPayload = {};
  if (input.kind === 'image' && input.image) files.image = input.image;
  if (input.shot?.ok) {
    if (input.shot.screenshot) files.screenshot = input.shot.screenshot;
    files.preview = input.shot.preview;
  }
  if (input.html) files.html = input.html;
  const box = (input.shot?.ok && input.shot.box) || input.box;
  const save = createSave({ kind: input.kind, title: input.title, ...pageInfo(), space: input.space, files: fileList(files), box });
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

export function sendSave(built: Built): Promise<HostSaveReply> {
  return chrome.runtime.sendMessage({ type: 'host:save', save: built.save, files: built.files } satisfies ToBackground) as Promise<HostSaveReply>;
}
