// What the saved toast says about a save, and the preview's flight from the
// page into it. The words follow the Mac app's receipt (SavedItem.receipt):
// Code · 4 colours · 2 fonts · Font files · Animation · Original image.

import { copyForAI, languageName, toolName, type Save, type SaveFilesPayload } from '@creativevault/core';
import { prefersReducedMotion } from '../../ui/dom';
import { settled, springStep, type Box } from './highlight';

export interface ReceiptItem {
  save: Save;
  files: SaveFilesPayload;
}

const count = (n: number, one: string, many: string) => (n === 1 ? `1 ${one}` : `${n} ${many}`);

/** The parts of what was saved, in the app's words. */
export function receiptParts(items: ReceiptItem[]): string[] {
  const parts: string[] = [];
  // A prompt: Prompt for Midjourney with 2 results. Code: Code · TypeScript · 24 lines.
  for (const { save, files } of items) {
    if (save.kind === 'prompt') {
      const tool = toolName(save);
      const results = files.results?.length ?? 0;
      parts.push(`Prompt${tool ? ` for ${tool}` : ''}${results ? ` with ${count(results, 'result', 'results')}` : ''}`);
    } else if (save.kind === 'code') {
      parts.push('Code', languageName(save.code?.language ?? 'text'));
      if (save.code?.lines !== undefined) parts.push(count(save.code.lines, 'line', 'lines'));
    }
  }
  if (items.some((i) => i.files.html || i.files.css)) parts.push('Code');
  const colours = new Set(items.flatMap((i) => i.save.colours?.map((c) => c.hex.toUpperCase()) ?? []));
  if (colours.size) parts.push(count(colours.size, 'colour', 'colours'));
  const fonts = new Set(items.flatMap((i) => i.save.fonts?.map((f) => f.family.toLowerCase()) ?? []));
  if (fonts.size) parts.push(count(fonts.size, 'font', 'fonts'));
  if (items.some((i) => i.files.fonts?.length)) parts.push('Font files');
  if (items.some((i) => i.save.motion)) parts.push('Animation');
  if (items.some((i) => i.files.image)) parts.push('Original image');
  else if (items.some((i) => i.files.screenshot)) parts.push('Screenshot');
  if (!parts.length && items.some((i) => ['link', 'post', 'video'].includes(i.save.kind))) parts.push('Link');
  return parts;
}

/** Up to five of the colours saved, as #RRGGBB, for the dots on the toast. */
export function receiptSwatches(items: ReceiptItem[], max = 5): string[] {
  const out: string[] = [];
  for (const c of items.flatMap((i) => i.save.colours ?? [])) {
    const hex = c.hex.toUpperCase();
    if (/^#[0-9A-F]{6}$/.test(hex) && !out.includes(hex)) out.push(hex);
    if (out.length === max) break;
  }
  return out;
}

/** The receipt's extra line for a prompt or code save: results that could not be added, lost line breaks, a part of the code. */
export function receiptNote(input: { results?: { asked: number; saved: number }; flattened?: boolean; partial?: boolean }): string | null {
  const notes: string[] = [];
  const r = input.results;
  if (r && r.saved < r.asked) {
    const missing = r.asked - r.saved;
    notes.push(`Saved ${r.saved} of ${r.asked} results. ${missing === 1 ? 'The other one couldn’t be added.' : `The other ${missing} couldn’t be added.`}`);
  }
  if (input.flattened) notes.push('Saved without line breaks. Open the embedded page on its own, then save again.');
  if (input.partial) notes.push('Only the lines on screen were saved.');
  return notes.length ? notes.join(' ') : null;
}

/**
 * What the receipt's Copy for AI puts on the clipboard, by what each save is
 * (docs/spec.md section 5): code saves and sections with their code, prompts
 * with their text and results, an animation by its link alone. A browser
 * clipboard holds no files, so an animation's video is copied from the Mac app.
 */
export function receiptCopyText(items: ReceiptItem[]): string {
  return items
    .map(({ save, files }) => copyForAI(save, { html: files.html, css: files.css, screenshot: false, text: files.text, results: files.results?.length ?? 0 }))
    .join('\n');
}

/** What the receipt says after Copy for AI when the clipboard could not take everything: an animation's video. */
export function receiptCopiedNote(items: ReceiptItem[]): string | null {
  return items.some((i) => i.save.kind === 'motion') ? 'Link copied. Open it in CreativeVault to copy the video.' : null;
}

/** The free saves line, only when few are left (3 or fewer). */
export function freeSavesNote(left: number | undefined): string | null {
  if (left === undefined || left > 3) return null;
  if (left <= 0) return 'No free saves left';
  return left === 1 ? '1 free save left' : `${left} free saves left`;
}

/**
 * Where a box stands on its way from `from` to `to`, as a transform of an
 * element laid out at `from`: translate and one scale, so the picture keeps
 * its shape, centred on the target. Exported for tests.
 */
export function flightTransform(from: Box, at: Box): string {
  const scale = Math.max(at.w / from.w, at.h / from.h);
  const x = at.x + at.w / 2 - (from.x + (from.w * scale) / 2);
  const y = at.y + at.h / 2 - (from.y + (from.h * scale) / 2);
  return `translate3d(${x.toFixed(2)}px, ${y.toFixed(2)}px, 0) scale(${scale.toFixed(4)})`;
}

/**
 * Lifts a copy of the captured picture off the page and flies it into the
 * toast's thumbnail on the outline's spring (no overshoot, about 400 ms).
 * One composited layer, transform and opacity only. Under reduced motion, or
 * when the part is off screen, the thumbnail simply fades in.
 */
export function liftAndLand(layer: HTMLElement, src: string, from: DOMRect, thumb: HTMLElement): void {
  const onScreen = from.width > 4 && from.height > 4 && from.bottom > 0 && from.right > 0 && from.top < window.innerHeight && from.left < window.innerWidth;
  // No flight: the thumbnail shows its picture at once.
  const show = () => thumb.removeAttribute('data-landing');
  if (prefersReducedMotion() || !onScreen || !/^data:image\//.test(src)) return show();
  const to = thumb.getBoundingClientRect();
  if (to.width < 4) return show();
  const ghost = document.createElement('img');
  ghost.className = 'cv-ghost';
  ghost.alt = '';
  ghost.src = src;
  const start: Box = { x: from.left, y: from.top, w: from.width, h: from.height };
  const goal: Box = { x: to.left, y: to.top, w: to.width, h: to.height };
  Object.assign(ghost.style, { left: `${start.x}px`, top: `${start.y}px`, width: `${start.w}px`, height: `${start.h}px` });
  layer.append(ghost);
  thumb.setAttribute('data-landing', '');
  let current = { ...start };
  let velocity: Box = { x: 0, y: 0, w: 0, h: 0 };
  let last = performance.now();
  const began = last;
  const land = () => {
    ghost.remove();
    thumb.removeAttribute('data-landing');
  };
  const tick = (now: number) => {
    let dt = Math.min(0.05, Math.max(0, (now - last) / 1000));
    last = now;
    while (dt > 0) {
      const step = Math.min(dt, 1 / 60);
      ({ current, velocity } = springStep(current, velocity, goal, step));
      dt -= step;
    }
    ghost.style.transform = flightTransform(start, current);
    // The last part of the way the picture hands over to the thumbnail.
    const left = Math.hypot(goal.x - current.x, goal.y - current.y) / Math.max(1, Math.hypot(goal.x - start.x, goal.y - start.y));
    ghost.style.opacity = String(Math.min(1, left * 4));
    if (settled(current, goal, velocity) || now - began > 900 || !ghost.isConnected) return land();
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
}
