// @vitest-environment happy-dom
// What the picker takes under the pointer, what Motion mode says, and the bar's keys.

import { blockAround, motionHintFrom, sectionTarget } from '../../src/content/picking';
import { CaptureBar } from '../../src/content/ui/captureBar';

describe('picking', () => {
  it('takes a code block whole when the app writes code saves, and the block around it otherwise', () => {
    document.body.innerHTML = '<div id="editor" class="cm-editor"><div class="cm-content"><div class="cm-line" id="line">let x = 1;</div></div></div><p id="p">Run <code id="inline">npm test</code> first.</p>';
    const byId = (id: string) => document.getElementById(id)!;
    const display = (el: Element) => ({ DIV: 'block', P: 'block' })[el.tagName] ?? 'inline';
    expect(sectionTarget(byId('line'), { codeBlocks: true, display })).toBe(byId('editor'));
    expect(sectionTarget(byId('line'), { codeBlocks: false, display })).toBe(byId('line'));
    // Inline code stays text either way.
    expect(sectionTarget(byId('inline'), { codeBlocks: true, display })).toBe(byId('p'));
    expect(sectionTarget(byId('inline'), { codeBlocks: false, display })).toBe(byId('p'));
  });

  it('takes the block around text, not a word or a link inside it', () => {
    document.body.innerHTML = '<section id="card"><p id="p">Plan <strong id="b"><a id="a" href="#">and build</a></strong> <img id="img" src="data:,"></p></section>';
    const byId = (id: string) => document.getElementById(id)!;
    // Chrome's defaults: p and section are blocks, the rest inline, unless the page says otherwise.
    const page: Record<string, string> = { P: 'block', SECTION: 'block' };
    const display = (el: Element) => (el as HTMLElement).style.display || page[el.tagName] || 'inline';
    expect(blockAround(byId('a'), display)).toBe(byId('p'));
    expect(blockAround(byId('b'), display)).toBe(byId('p'));
    expect(blockAround(byId('p'), display)).toBe(byId('p'));
    // A picture is content in its own right, even inline.
    expect(blockAround(byId('img'), display)).toBe(byId('img'));
    // A link made a block by CSS is the block.
    byId('a').style.display = 'block';
    expect(blockAround(byId('a'), display)).toBe(byId('a'));
  });

  it('says what moves on a part in Motion mode', () => {
    const still = { animationName: 'none', animationDuration: '0s', animationIterationCount: '1', transitionDuration: '0s', transitionProperty: 'all' };
    expect(motionHintFrom({ ...still, transitionDuration: '0.24s', transitionProperty: 'opacity' }, [])).toBe('Motion · 240 ms transition');
    expect(motionHintFrom({ ...still, animationName: 'spin', animationDuration: '2s', animationIterationCount: 'infinite' }, [])).toBe('Motion · loops');
    expect(motionHintFrom({ ...still, animationName: 'rise', animationDuration: '300ms' }, [])).toBe('Motion · 300 ms animation');
    expect(motionHintFrom(still, [{ iterations: Infinity }])).toBe('Motion · loops');
    expect(motionHintFrom(still, [{ iterations: 1 }])).toBe('Motion · scripted');
    expect(motionHintFrom(still, [])).toBe('No motion here');
  });

  it('numbers the bar 1 to 7: four pick modes, then the three things it saves at once', () => {
    expect(['1', '2', '3', '4', '5', '6', '7', '8'].map((k) => CaptureBar.itemForKey(k))).toEqual(['section', 'area', 'motion', 'image', 'found', 'page', 'link', null]);
    const bar = new CaptureBar(() => undefined, () => undefined);
    // More shows only when the window is too narrow.
    expect([...bar.el.querySelectorAll('button:not([hidden])')].map((b) => b.textContent)).toEqual(['Section', 'Area', 'Motion', 'Image', 'Fonts and colours', 'Whole page', 'Link', 'Done']);
    // Only the pick modes have a pressed state; Icon shows as Image.
    bar.setMode('icon');
    expect([...bar.el.querySelectorAll('button[aria-pressed="true"]')].map((b) => b.textContent)).toEqual(['Image']);
    expect(bar.el.querySelector('[data-item="done"]')!.hasAttribute('aria-pressed')).toBe(false);
  });
});
