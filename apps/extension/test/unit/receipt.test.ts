// What the saved toast says, and the shape of the preview's flight into it.

import { createSave } from '@creativevault/core';
import { flightTransform, freeSavesNote, receiptCopiedNote, receiptCopyText, receiptNote, receiptParts, receiptSwatches } from '../../src/content/ui/receipt';

const base = { title: 'Hero', url: 'https://linear.app/', space: 'inspiration', now: new Date(0) };

describe('receipt', () => {
  it('names what was kept in the app’s words', () => {
    const section = {
      save: createSave({
        ...base,
        kind: 'section',
        colours: [{ hex: '#5E6AD2' }, { hex: '#0a0a0a' }, { hex: '#F7F8F8' }, { hex: '#5e6ad2' }],
        fonts: [{ family: 'Inter', weights: [400, 600] }, { family: 'Berkeley Mono' }],
      }),
      files: { html: '<div></div>', css: 'div{}', screenshot: 'data:image/png;base64,AA', preview: 'data:image/webp;base64,AA' },
    };
    expect(receiptParts([section])).toEqual(['Code', '3 colours', '2 fonts', 'Screenshot']);
    expect(receiptSwatches([section])).toEqual(['#5E6AD2', '#0A0A0A', '#F7F8F8']);
    const motion = { save: createSave({ ...base, kind: 'motion', motion: { duration: 240, easing: 'ease-out', trigger: 'hover' } }), files: { html: 'x' } };
    expect(receiptParts([motion])).toEqual(['Code', 'Animation']);
    const image = { save: createSave({ ...base, kind: 'image', colours: [{ hex: '#FF0000' }] }), files: { image: 'data:image/jpeg;base64,AA', screenshot: 'data:image/png;base64,AA' } };
    expect(receiptParts([image])).toEqual(['1 colour', 'Original image']);
    const fonts = { save: createSave({ ...base, kind: 'font', fonts: [{ family: 'Inter' }] }), files: { fonts: [{ name: 'Inter-Regular.woff2', data: 'data:font/woff2;base64,AA' }] } };
    expect(receiptParts([fonts])).toEqual(['1 font', 'Font files']);
    expect(receiptParts([{ save: createSave({ ...base, kind: 'link' }), files: {} }])).toEqual(['Link']);
    expect(receiptSwatches([{ save: createSave({ ...base, kind: 'colours', colours: Array.from({ length: 8 }, (_, i) => ({ hex: `#00000${i}` })) }), files: {} }])).toHaveLength(5);
  });

  it('mentions the free saves only when few are left', () => {
    expect(freeSavesNote(undefined)).toBeNull();
    expect(freeSavesNote(4)).toBeNull();
    expect(freeSavesNote(3)).toBe('3 free saves left');
    expect(freeSavesNote(1)).toBe('1 free save left');
    expect(freeSavesNote(0)).toBe('No free saves left');
  });

  it('flies the picture with one scale, centred on the thumbnail, so it keeps its shape', () => {
    const from = { x: 100, y: 200, w: 600, h: 300 };
    // At the start it sits where the part is.
    expect(flightTransform(from, from)).toBe('translate3d(0.00px, 0.00px, 0) scale(1.0000)');
    // At the end it covers the 48 px thumbnail, centred on it.
    const thumb = { x: 1000, y: 700, w: 48, h: 48 };
    const t = flightTransform(from, thumb);
    const [, x, y] = /translate3d\(([-\d.]+)px, ([-\d.]+)px/.exec(t)!.map(Number);
    const scale = Number(/scale\(([\d.]+)\)/.exec(t)![1]);
    expect(scale).toBeCloseTo(0.16);
    expect(from.x + x! + (from.w * scale) / 2).toBeCloseTo(1024);
    expect(from.y + y! + (from.h * scale) / 2).toBeCloseTo(724);
  });
});

describe('receipt for prompts and code', () => {
  const prompt = { ...createSave({ kind: 'prompt', title: 'Neon fox', url: 'https://www.midjourney.com/jobs/1', space: 'inspiration', now: new Date(0) }), prompt: { tool: 'midjourney', format: 'text' as const } };
  const code = { ...createSave({ kind: 'code', title: 'useDebounce', url: 'https://github.com/a/b', space: 'inspiration', now: new Date(0) }), code: { language: 'typescript', lines: 24 } };

  it('says what was kept, as 6.2 words it', () => {
    expect(receiptParts([{ save: prompt, files: { text: 'x', results: ['a', 'b'] } }])).toEqual(['Prompt for Midjourney with 2 results']);
    expect(receiptParts([{ save: { ...prompt, prompt: {} }, files: { text: 'x' } }])).toEqual(['Prompt']);
    expect(receiptParts([{ save: code, files: { text: 'x' } }])).toEqual(['Code', 'TypeScript', '24 lines']);
  });

  it('adds a line for results that could not be added, lost line breaks and a part of the code', () => {
    expect(receiptNote({ results: { asked: 2, saved: 1 } })).toBe('Saved 1 of 2 results. The other one couldn’t be added.');
    expect(receiptNote({ flattened: true })).toBe('Saved without line breaks. Open the embedded page on its own, then save again.');
    expect(receiptNote({ partial: true })).toBe('Only the lines on screen were saved.');
    expect(receiptNote({ results: { asked: 2, saved: 2 } })).toBeNull();
  });

  it('Copy for AI on the receipt copies the prompt with its secret masked and its results, and the code fenced', () => {
    const text = receiptCopyText([{ save: { ...prompt, files: { text: 'prompt.txt', results: ['results/1.png'] } }, files: { text: 'a fox sk-test-not-a-real-key-0000000000', results: ['data:image/png;base64,AA=='] } }]);
    expect(text).toContain('a fox [secret removed]');
    expect(text).toContain('Results: 1 image');
    expect(receiptCopyText([{ save: code, files: { text: 'export const x = 1;' } }])).toContain('```typescript\nexport const x = 1;\n```');
  });

  it('Copy for AI on an animation copies its link, never its code, and says how to get the video', () => {
    const motion = createSave({ ...base, kind: 'motion', url: 'https://x.com/marapod/status/1', motion: { duration: 300, easing: 'ease-out' } });
    const files = { html: '<div data-testid="videoPlayer">…</div>', css: '.r-1oszu61 { align-items: stretch }', video: 'data:video/mp4;base64,AA==' };
    const text = receiptCopyText([{ save: motion, files }]);
    expect(text).toBe('https://x.com/marapod/status/1\n');
    expect(text).not.toContain('videoPlayer');
    expect(receiptCopiedNote([{ save: motion, files }])).toBe('Link copied. Open it in CreativeVault to copy the video.');
    // Every other save copies what it says it does.
    const section = createSave({ ...base, kind: 'section' });
    expect(receiptCopiedNote([{ save: section, files: { html: '<b></b>' } }])).toBeNull();
  });
});
