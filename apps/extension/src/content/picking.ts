// Rules for what the picker takes and says, kept apart from the UI so they can be tested.

import { codeBlockFor } from './extract/codeBlock';

/** Elements drawn as content, never climbed from even when they are inline. */
const REPLACED = new Set(['IMG', 'SVG', 'svg', 'VIDEO', 'CANVAS', 'PICTURE', 'IFRAME', 'INPUT', 'BUTTON', 'SELECT', 'TEXTAREA', 'OBJECT', 'EMBED']);

type Display = (el: Element) => string;
const computedDisplay: Display = (el) => getComputedStyle(el).display;

/**
 * The nearest ancestor that is not inline text (a span, a link, a bold
 * word), or the element itself. ↓ still reaches the text inside.
 */
export function blockAround(el: Element, display: Display = computedDisplay): Element {
  let e: Element = el;
  while (e.parentElement && e.parentElement !== document.body && !REPLACED.has(e.tagName) && display(e) === 'inline') e = e.parentElement;
  return e;
}

/**
 * What Section mode takes under the pointer: the code block around it when
 * the app writes code saves (codeBlocks), else the block around it as before.
 * Inline code is never a code block, so it stays text.
 */
export function sectionTarget(el: Element, opts: { codeBlocks: boolean; display?: Display } = { codeBlocks: false }): Element {
  const display = opts.display ?? computedDisplay;
  return (opts.codeBlocks ? codeBlockFor(el, { display }) : null) ?? blockAround(el, display);
}

/** The style fields Motion mode reads. */
export interface MotionStyle {
  animationName: string;
  animationDuration: string;
  animationIterationCount: string;
  transitionDuration: string;
  transitionProperty: string;
}

const longest = (list: string) =>
  Math.max(0, ...(list || '').split(',').map((v) => (v.trim().endsWith('ms') ? parseFloat(v) : parseFloat(v) * 1000)).filter((n) => Number.isFinite(n)));

/** What moves, from the style and the running animations, for the outline label in Motion mode. */
export function motionHintFrom(cs: MotionStyle, animations: { iterations: number }[]): string {
  const animated = Boolean(cs.animationName) && cs.animationName !== 'none';
  if (animations.some((a) => a.iterations === Infinity) || (animated && /infinite/.test(cs.animationIterationCount))) return 'Motion · loops';
  if (animated && longest(cs.animationDuration) > 0) return `Motion · ${Math.round(longest(cs.animationDuration))} ms animation`;
  const transition = longest(cs.transitionDuration);
  if (transition > 0 && cs.transitionProperty !== 'none') return `Motion · ${Math.round(transition)} ms transition`;
  if (animations.length) return 'Motion · scripted';
  return 'No motion here';
}

/** What moves on an element, cheaply: its style and its animations. */
export function motionHint(el: Element): string {
  const animations = typeof el.getAnimations === 'function' ? el.getAnimations().map((a) => ({ iterations: Number(a.effect?.getTiming().iterations ?? 1) })) : [];
  return motionHintFrom(getComputedStyle(el), animations);
}
