// The keyboard shortcuts on the page, in one list: the ? sheet and How it
// works show them from here. And the one rule every new key follows: it
// never fires while the person types in a field of the page, where letters,
// arrows and Return belong to the field. In our own search (Save to), the
// number keys and N pick only while it is empty, and never one that starts a
// word of a space's name, which types so a search for it works. While Motion
// records, the page's keys are the page's: S and Return stop only on our bar.

/** One shortcut: its keys (each a combination, as alternatives) and what it does. */
export interface Shortcut {
  /** Alternatives, each a combination pressed together: [['R'], ['↵']] reads R or ↵. */
  keys: string[][];
  /** How the alternatives read: R or ↵, 1 to 9. */
  join?: 'or' | 'to';
  text: string;
}

export interface ShortcutGroup {
  title: string;
  shortcuts: Shortcut[];
}

/** Every shortcut, by where it works. */
export const SHORTCUTS: ShortcutGroup[] = [
  {
    title: 'Picking',
    shortcuts: [
      { keys: [['1'], ['7']], join: 'to', text: 'choose what to save' },
      { keys: [['↑']], text: 'bigger part' },
      { keys: [['↓']], text: 'smaller part' },
      { keys: [['←'], ['→']], join: 'or', text: 'next part' },
      { keys: [['↵']], text: 'save' },
      { keys: [['Esc']], text: 'stop' },
    ],
  },
  {
    title: 'Area',
    shortcuts: [
      { keys: [['Arrows']], text: 'move it 1 px' },
      { keys: [['⇧', 'Arrows']], text: 'move it 10 px' },
      { keys: [['⌥', 'Arrows']], text: 'resize it' },
      { keys: [['↵']], text: 'save' },
      { keys: [['Esc']], text: 'remove it' },
    ],
  },
  {
    title: 'Motion',
    shortcuts: [
      { keys: [['R'], ['↵']], join: 'or', text: 'record' },
      { keys: [['T']], text: 'save timing' },
      { keys: [['Esc']], text: 'go back' },
    ],
  },
  {
    title: 'Recording',
    shortcuts: [
      { keys: [['Esc']], text: 'stop and save' },
      { keys: [['S'], ['↵']], join: 'or', text: 'stop and save, on the bar' },
    ],
  },
  {
    title: 'Save to',
    shortcuts: [
      { keys: [['1'], ['9']], join: 'to', text: 'pick a space, with the search empty' },
      { keys: [['N']], text: 'new space' },
      { keys: [['↵']], text: 'save' },
      { keys: [['Esc']], text: 'go back' },
    ],
  },
  {
    title: 'Saved',
    shortcuts: [
      { keys: [['C']], text: 'copy for AI' },
      { keys: [['O']], text: 'open in CreativeVault' },
    ],
  },
  {
    title: 'Anywhere',
    shortcuts: [{ keys: [['?']], text: 'show these shortcuts' }],
  },
];

/** What a screen reader says for a key drawn as a symbol. */
export const KEY_NAMES: Record<string, string> = {
  '↵': 'Return',
  '↑': 'Up arrow',
  '↓': 'Down arrow',
  '←': 'Left arrow',
  '→': 'Right arrow',
  '⇧': 'Shift',
  '⌥': 'Option',
  Esc: 'Escape',
  '?': 'Question mark',
};

/** Input types where keys are not typing: buttons, boxes, pickers. */
const NOT_TYPING = new Set(['button', 'submit', 'reset', 'checkbox', 'radio', 'image', 'file', 'color']);

/** An element where keys type or adjust a value. */
export function isField(el: Element | null | undefined): boolean {
  if (!el) return false;
  const tag = el.tagName;
  if (tag === 'TEXTAREA' || tag === 'SELECT') return true;
  if (tag === 'INPUT') return !NOT_TYPING.has(((el as HTMLInputElement).type || 'text').toLowerCase());
  if ((el as HTMLElement).isContentEditable) return true;
  const editable = el.closest?.('[contenteditable]');
  if (editable && editable.getAttribute('contenteditable') !== 'false') return true;
  const role = el.getAttribute('role');
  return role === 'textbox' || role === 'searchbox' || role === 'combobox' || role === 'spinbutton';
}

/** The element that has focus, inside shadow roots too (a closed one through chrome.dom where it exists). */
function deepActive(): Element | null {
  let el: Element | null = document.activeElement;
  for (let i = 0; el && i < 16; i++) {
    const closed = typeof chrome !== 'undefined' && el instanceof HTMLElement ? chrome.dom?.openOrClosedShadowRoot?.(el) : null;
    const root = (closed ?? (el instanceof HTMLElement ? el.shadowRoot : null)) as ShadowRoot | null;
    const inner = root?.activeElement ?? null;
    if (!inner) break;
    el = inner;
  }
  return el;
}

/** Was this key pressed while the person types in a field, ours or the page's? */
export function inField(e: Event): boolean {
  const start = (e.composedPath?.()[0] ?? e.target) as Element | null;
  if (start instanceof Element && isField(start)) return true;
  return isField(deepActive());
}

/** A letter key alone: no ⌘, Ctrl or ⌥ held. Shift may be (R and r are the same key). */
export function plainKey(e: KeyboardEvent, letter: string): boolean {
  return !e.metaKey && !e.ctrlKey && !e.altKey && e.key.toLowerCase() === letter;
}
