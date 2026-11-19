// @vitest-environment happy-dom
// An error or notice card takes the focus, for keyboard users, but shows no
// focus ring until the keyboard is used, as the popup does.

import { ProgressCard, focusQuietly, noticeCard } from '../../src/content/ui/progress';
import { OVERLAY_CSS } from '../../src/content/ui/styles';

function key(target: EventTarget, k: string) {
  const e = new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true, composed: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
}

describe('a card that takes the focus', () => {
  it('an error focuses its button with no ring, and the ring shows once a key is pressed', () => {
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 0);
    card.error('Couldn’t capture this area', 'Try a smaller area.', () => undefined);
    const button = document.activeElement as HTMLElement;
    expect(button.textContent).toBe('Try again');
    expect(card.el.hasAttribute('data-quiet-focus')).toBe(true);
    key(window, 'Tab');
    expect(card.el.hasAttribute('data-quiet-focus')).toBe(false);
    card.el.remove();
  });

  it('a notice does the same', () => {
    const card = noticeCard('CreativeVault isn’t open', 'Open it on your Mac.', () => undefined);
    document.body.append(card);
    focusQuietly(card.querySelector<HTMLButtonElement>('.cv-btn-secondary'), card);
    expect((document.activeElement as HTMLElement).textContent).toBe('Close');
    expect(card.hasAttribute('data-quiet-focus')).toBe(true);
    key(window, 'Enter');
    expect(card.hasAttribute('data-quiet-focus')).toBe(false);
    card.remove();
  });

  it('the overlay hides the ring inside a quiet card only', () => {
    expect(OVERLAY_CSS.replace(/\s+/g, ' ')).toContain('[data-quiet-focus] :focus-visible { outline: none; }');
  });
});
