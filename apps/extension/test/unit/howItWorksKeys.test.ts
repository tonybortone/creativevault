// @vitest-environment happy-dom
// How it works names every shortcut, the new ones too, in a list that opens
// under the three steps; Tab keeps to the dialog's buttons and that list.

import { howItWorks } from '../../src/content/ui/howItWorks';
import { SHORTCUTS } from '../../src/content/keys';

function press(target: Element, key: string, shiftKey = false) {
  const e = new KeyboardEvent('keydown', { key, shiftKey, bubbles: true, cancelable: true, composed: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
}

describe('How it works', () => {
  it('lists every shortcut, by where it works', () => {
    const scrim = howItWorks('⌃⇧C', () => undefined, () => undefined);
    const keys = scrim.querySelector('[data-testid="cv-how-keys"]')!;
    expect(keys.tagName).toBe('DETAILS');
    expect(keys.querySelector('summary')!.textContent).toBe('Every keyboard shortcut');
    const text = keys.textContent ?? '';
    for (const group of SHORTCUTS) {
      expect(text).toContain(group.title);
      for (const s of group.shortcuts) expect(text).toContain(s.text);
    }
    for (const k of ['R', 'T', 'S', 'C', 'O', 'N', '?']) expect([...keys.querySelectorAll('kbd')].map((kbd) => kbd.textContent)).toContain(k);
  });

  it('Tab goes from Skip to Try it to the list and back', () => {
    const scrim = howItWorks(null, () => undefined, () => undefined);
    document.body.replaceChildren(scrim);
    const [skip, tryIt] = [...scrim.querySelectorAll<HTMLButtonElement>('.cv-buttons button')];
    const summary = scrim.querySelector('summary')!;
    skip!.focus();
    press(skip!, 'Tab');
    expect(document.activeElement).toBe(tryIt);
    press(tryIt!, 'Tab');
    expect(document.activeElement).toBe(summary);
    press(summary, 'Tab');
    expect(document.activeElement).toBe(skip);
    press(skip!, 'Tab', true);
    expect(document.activeElement).toBe(summary);
  });
});
