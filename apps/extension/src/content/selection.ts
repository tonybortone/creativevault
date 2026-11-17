// The selected text, for a Prompt or Code save (save-kinds 3.2): from a frame
// (Chrome's selectionText), a focused text field, or the page's selection.
// The shortcut saves a selection only when it is clearly one (three words or a
// line break, not a search box, on screen); otherwise picking starts. The menu
// always saves what was right clicked.

import { looksLikeCode, type LanguageId } from '@creativevault/core';
import { codeBlockFor, readCodeBlock } from './extract/codeBlock';

export interface SelectionCapture {
  text: string;
  guess: 'prompt' | 'code';
  /** From the code block around the selection (3.3). */
  language: { id: LanguageId; from: 'page' | 'file' | 'detected' } | null;
  fileName: string | null;
  /** #L12-L40 on a GitHub file view. */
  lineAnchor: string | null;
  /** Where the selection is, for results (3.4) and the lift into the receipt. */
  anchor: Element | null;
  /** True when the text came from Chrome's selectionText: line breaks are lost. */
  flattened: boolean;
}

export type Measure = (target: Range | Element) => DOMRect;

const TEXT_INPUTS = new Set(['text', 'search', 'url']);

/** CR LF and CR become LF, a non breaking space a space, and blank lines at either end go. */
export function cleanSelection(text: string): string {
  return text
    .replace(/\r\n?/g, '\n')
    .replace(/ /g, ' ')
    .replace(/^([ \t]*\n)+/, '')
    .replace(/(\n[ \t]*)+$/, '');
}

/** A field that holds what the user typed, never a password or a card number. */
function readableField(el: Element | null): el is HTMLTextAreaElement | HTMLInputElement {
  if (!el) return false;
  if ((el.getAttribute('autocomplete') ?? '').toLowerCase().startsWith('cc-')) return false;
  if (el.tagName === 'TEXTAREA') return true;
  if (el.tagName !== 'INPUT') return false;
  return TEXT_INPUTS.has(((el as HTMLInputElement).type || 'text').toLowerCase());
}

function inSearch(el: Element | null): boolean {
  if (!el) return false;
  if (el.tagName === 'INPUT' && (el as HTMLInputElement).type === 'search') return true;
  return Boolean(el.closest('[role="search"], form[role="search"]'));
}

function onScreen(rect: DOMRect, win: Window): boolean {
  return rect.width + rect.height > 0 && rect.bottom > 0 && rect.right > 0 && rect.top < win.innerHeight && rect.left < win.innerWidth;
}

function elementOf(node: Node | null): Element | null {
  if (!node) return null;
  return node.nodeType === Node.ELEMENT_NODE ? (node as Element) : node.parentElement;
}

export function readSelection(
  doc: Document,
  opts: { via: 'shortcut' | 'menu'; frameText?: string; measure?: Measure; display?: (el: Element) => string },
): SelectionCapture | null {
  const win = doc.defaultView ?? window;
  const measure: Measure = opts.measure ?? ((t) => t.getBoundingClientRect());
  let raw = '';
  let anchor: Element | null = null;
  let target: Range | Element | null = null;
  let flattened = false;

  if (opts.frameText) {
    // A selection in a frame the page cannot read; a stale one in the top page never wins.
    raw = opts.frameText;
    flattened = true;
  } else {
    const active = doc.activeElement;
    if (readableField(active) && typeof active.selectionStart === 'number' && active.selectionEnd! > active.selectionStart) {
      raw = active.value.slice(active.selectionStart, active.selectionEnd!);
      anchor = active;
      target = active;
    } else {
      const selection = doc.getSelection();
      if (selection && !selection.isCollapsed && selection.rangeCount) {
        const range = selection.getRangeAt(0);
        anchor = elementOf(range.commonAncestorContainer);
        // Our own overlay's text is never a selection to save.
        if (anchor?.closest('[data-creativevault]')) return null;
        raw = selection.toString();
        target = range;
      }
    }
  }

  const text = cleanSelection(raw);
  if (!text.trim()) return null;

  if (opts.via === 'shortcut' && !flattened) {
    const clear = text.includes('\n') || text.trim().split(/\s+/).length >= 3;
    if (!clear || inSearch(anchor) || (target && !onScreen(measure(target), win))) return null;
  }

  const block = anchor ? codeBlockFor(anchor, { display: opts.display }) : null;
  if (block) {
    const read = readCodeBlock(block, doc.location ?? undefined, { display: opts.display });
    return { text, guess: 'code', language: read.language, fileName: read.fileName, lineAnchor: read.lineAnchor, anchor, flattened };
  }
  return { text, guess: looksLikeCode(text) ? 'code' : 'prompt', language: null, fileName: null, lineAnchor: null, anchor, flattened };
}
