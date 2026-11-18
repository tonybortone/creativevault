// @vitest-environment happy-dom
// The key hint under the outline: the first run message must not lose ⌥ Return on a code block.

import { Highlight } from '../../src/content/ui/highlight';

vi.setConfig({ testTimeout: 2000 });

function setup() {
  const parent = document.createElement('div');
  const pre = document.createElement('pre');
  const section = document.createElement('section');
  document.body.replaceChildren(parent, pre, section);
  return { parent, pre, section, highlight: new Highlight(parent) };
}
const words = (parent: HTMLElement) => parent.querySelector('.cv-hint')?.textContent ?? '';
const sectionKey = (parent: HTMLElement) => parent.querySelector('[data-hint="section"]');

describe('Highlight key hint', () => {
  it('shows ⌥ Return on a code block and takes it away on anything else', () => {
    const { parent, pre, section, highlight } = setup();
    highlight.show(pre, 'Code · TypeScript · 8 lines', { hint: true, sectionKey: true });
    expect(sectionKey(parent)).not.toBeNull();
    highlight.show(section, 'Section · 600 × 400', { hint: true, sectionKey: false });
    expect(sectionKey(parent)).toBeNull();
    expect(words(parent)).toContain('Esc');
  });

  it('keeps ⌥ Return when the outline turns into Code while the first run message shows', async () => {
    const { parent, pre, highlight } = setup();
    // The app answers after picking started: Section first, the message, then Code on the same pre.
    highlight.show(pre, 'Section · 760 × 200', { hint: true, sectionKey: false });
    highlight.flash('Hover anything, click to save it', 5);
    highlight.show(pre, 'Code · TypeScript · 8 lines', { hint: true, sectionKey: true });
    // While the message shows, it is all the row holds.
    expect(words(parent)).toBe('Hover anything, click to save it');
    // Then the row comes back, with ⌥ Return.
    await vi.waitFor(() => expect(sectionKey(parent)).not.toBeNull(), { timeout: 1000, interval: 5 });
    expect(words(parent)).toContain('Esc');
    expect(words(parent)).toContain('saves it as a section');
  });

  it('a message over an outline without the hint leaves no row behind', async () => {
    const { parent, section, highlight } = setup();
    highlight.show(section, 'Section · 600 × 400', { hint: false });
    highlight.flash('Saved', 5);
    expect(words(parent)).toBe('Saved');
    await vi.waitFor(() => expect(parent.querySelector('.cv-hint')).toBeNull(), { timeout: 1000, interval: 5 });
  });
});
