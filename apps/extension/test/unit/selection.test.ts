// @vitest-environment happy-dom
// The selected text for a Prompt or Code save (save-kinds 3.2).

import { readSelection } from '../../src/content/selection';

const visible = { top: 10, left: 10, right: 300, bottom: 30, width: 290, height: 20, x: 10, y: 10, toJSON: () => ({}) } as DOMRect;
const above = { ...visible, top: -200, bottom: -180 } as DOMRect;
const display = (el: Element) => ({ PRE: 'block', P: 'block', DIV: 'block' })[el.tagName] ?? 'inline';
const env = (measure = () => visible) => ({ measure, display });

/** Selects the text of an element with the page's selection. */
function select(el: Element) {
  const range = document.createRange();
  range.selectNodeContents(el);
  const s = document.getSelection()!;
  s.removeAllRanges();
  s.addRange(range);
}

beforeEach(() => {
  document.getSelection()?.removeAllRanges();
  (document.activeElement as HTMLElement | null)?.blur?.();
});

describe('reading the selection', () => {
  it('reads a textarea and a text field, never a password or a card number', () => {
    document.body.innerHTML = '<textarea id="t">first line\nsecond line of a prompt</textarea><input id="i" value="a red fox in the snow"><input id="pw" type="password" value="hunter two is my password"><input id="cc" autocomplete="cc-number" value="4242 4242 4242 4242">';
    const t = document.getElementById('t') as HTMLTextAreaElement;
    t.focus();
    t.setSelectionRange(0, t.value.length);
    expect(readSelection(document, { via: 'menu', ...env() })).toMatchObject({ text: 'first line\nsecond line of a prompt', guess: 'prompt', flattened: false });
    const i = document.getElementById('i') as HTMLInputElement;
    i.focus();
    i.setSelectionRange(0, i.value.length);
    expect(readSelection(document, { via: 'menu', ...env() })?.text).toBe('a red fox in the snow');
    for (const id of ['pw', 'cc']) {
      const field = document.getElementById(id) as HTMLInputElement;
      field.focus();
      field.select();
      expect(readSelection(document, { via: 'menu', ...env() }), id).toBeNull();
    }
  });

  it('guesses code inside a pre, with the language the page names, and a prompt for prose', () => {
    document.body.innerHTML = '<pre><code id="c" class="language-ts">const a: number = 1;\nexport default a;</code></pre><p id="p">A cinematic portrait of a fox in neon light.</p>';
    select(document.getElementById('c')!);
    expect(readSelection(document, { via: 'menu', ...env() })).toMatchObject({ guess: 'code', language: { id: 'typescript', from: 'page' } });
    select(document.getElementById('p')!);
    expect(readSelection(document, { via: 'menu', ...env() })).toMatchObject({ guess: 'prompt', language: null });
  });

  it('ignores the overlay’s own text, and cleans line ends and blank lines', () => {
    document.body.innerHTML = '<div data-creativevault><p id="ours">Saved to a space of mine</p></div><p id="p"></p>';
    select(document.getElementById('ours')!);
    expect(readSelection(document, { via: 'menu', ...env() })).toBeNull();
    document.getElementById('p')!.textContent = '\n\nline one\r\nline two\n\n';
    select(document.getElementById('p')!);
    expect(readSelection(document, { via: 'menu', ...env() })?.text).toBe('line one\nline two');
  });

  it('takes the text of a frame first, as flattened, over a stale selection in the page', () => {
    document.body.innerHTML = '<p id="p">An old selection in the page itself</p>';
    select(document.getElementById('p')!);
    expect(readSelection(document, { via: 'menu', frameText: 'text from the frame', ...env() })).toMatchObject({ text: 'text from the frame', flattened: true });
  });
});

describe('what the shortcut counts as a selection', () => {
  it('one word is not one (picking starts); three words or a line break are', () => {
    document.body.innerHTML = '<p id="one">fox</p><p id="three">a neon fox</p><p id="lines">neon\nfox</p>';
    for (const [id, shortcut] of [['one', false], ['three', true], ['lines', true]] as const) {
      select(document.getElementById(id)!);
      expect(Boolean(readSelection(document, { via: 'shortcut', ...env() })), id).toBe(shortcut);
      // The menu saves whatever was right clicked.
      expect(Boolean(readSelection(document, { via: 'menu', ...env() })), `${id} menu`).toBe(true);
    }
  });

  it('a search box or text off screen is not one for the shortcut, but is for the menu', () => {
    document.body.innerHTML = '<input id="s" type="search" value="neon fox poster ideas"><p id="p">a neon fox poster</p>';
    const s = document.getElementById('s') as HTMLInputElement;
    s.focus();
    s.setSelectionRange(0, s.value.length);
    expect(readSelection(document, { via: 'shortcut', ...env() })).toBeNull();
    expect(readSelection(document, { via: 'menu', ...env() })?.text).toBe('neon fox poster ideas');
    s.blur();
    select(document.getElementById('p')!);
    expect(readSelection(document, { via: 'shortcut', ...env(() => above) })).toBeNull();
    expect(readSelection(document, { via: 'menu', ...env(() => above) })?.text).toBe('a neon fox poster');
  });
});
