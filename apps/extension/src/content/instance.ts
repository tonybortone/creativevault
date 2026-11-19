// One content script per page, and its line to the extension.
//
// When the extension is reloaded or updated, Chrome cuts the line of the copy
// already on an open page: its chrome.runtime has no id any more, and every
// call throws "Extension context invalidated". Its UI and its listeners stay
// on the page, though, and would take the clicks meant for a new copy. So a
// new copy takes the page over from one whose line is cut: it tells it to
// stop (a DOM event, which reaches it in whichever isolated world it runs),
// and removes what it drew. And a copy that finds its own line cut removes
// its UI by itself.

import type { ToBackground } from '../shared/messages';

/** What a copy leaves on the window, so the next one can tell whether it still works. */
export interface Instance {
  alive(): boolean;
}

/** A new copy took the page over: a copy whose line is cut stops when it hears this. */
export const TAKEOVER_EVENT = 'creativevault:takeover';

/** Does this chrome.runtime still reach the extension? */
export function linkAlive(runtime: { id?: string } | undefined): boolean {
  try {
    return Boolean(runtime?.id);
  } catch {
    return false;
  }
}

/** Is this Chrome saying the extension was reloaded or updated under this script? */
export function contextInvalidated(e: unknown): boolean {
  return /Extension context invalidated/i.test(e instanceof Error ? e.message : String(e));
}

/**
 * True when this copy should run on the page: there is no live copy in this
 * world. One there that lost its extension, or is from a build that left only
 * true behind (it did not answer the background, or this copy would not have
 * been injected), is taken over.
 */
export function takeOver(win: Window & { __creativevault?: unknown }, me: Instance): boolean {
  const prior = win.__creativevault;
  if (prior && typeof prior === 'object' && typeof (prior as Instance).alive === 'function') {
    let alive = false;
    try {
      alive = (prior as Instance).alive();
    } catch {
      alive = false;
    }
    if (alive) return false;
  }
  // Chrome may run the new copy in an isolated world of its own, where the old
  // one left nothing: what is already on the page is the old copy's, either way.
  win.document.dispatchEvent(new CustomEvent(TAKEOVER_EVENT));
  // A copy that heard it took its UI away. UI still there is from a build
  // before the takeover (814176c or earlier), which was in use: its window
  // listeners may still take the page's clicks, and nothing reaches them now.
  const left = [...win.document.querySelectorAll('[data-creativevault]')];
  oldCopy = left.length > 0;
  for (const host of left) host.remove();
  win.__creativevault = me;
  return true;
}

let oldCopy = false;

/** Did the takeover find a copy it could not stop, so the page needs a refresh? */
export function oldCopyLeft(): boolean {
  return oldCopy;
}

let onCut: (() => void) | null = null;

/** What this copy does once it finds its line cut: once. */
export function whenLinkCut(fn: () => void) {
  onCut = fn;
}

/** The line is cut: this copy's UI goes (whenLinkCut). */
export function linkCut() {
  const fn = onCut;
  onCut = null;
  fn?.();
}

/** Does this copy still reach the extension? */
export function runtimeAlive(): boolean {
  try {
    return linkAlive(chrome.runtime);
  } catch {
    return false;
  }
}

/** A message to the background. A cut line still rejects, and ends this copy's UI. */
export async function send<T>(message: ToBackground): Promise<T> {
  try {
    return (await chrome.runtime.sendMessage(message)) as T;
  } catch (e) {
    if (contextInvalidated(e) || !runtimeAlive()) linkCut();
    throw e;
  }
}
