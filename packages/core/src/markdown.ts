// Copy for AI Markdown, docs/spec.md section 5. Shared so the MCP server and
// the extension produce the same text the Mac app does.

import type { Save } from './types';

export interface CopyForAIOptions {
  html?: string;
  css?: string;
  /** Include the code blocks. Default true. */
  code?: boolean;
  /** Mention that a screenshot is attached. Default true when the save has one. */
  screenshot?: boolean;
}

function fence(lang: string, body: string): string {
  // Use a fence longer than any backtick run inside the body.
  const longest = Math.max(2, ...[...body.matchAll(/`+/g)].map((m) => m[0].length));
  const ticks = '`'.repeat(longest + 1);
  return `${ticks}${lang}\n${body.trimEnd()}\n${ticks}`;
}

export function copyForAI(save: Save, options: CopyForAIOptions = {}): string {
  const lines: string[] = [`## ${save.title} (${save.kind})`, `Source: ${save.source.url}`];
  if (save.fonts?.length) {
    const fonts = save.fonts.flatMap((f) => (f.weights?.length ? f.weights.map((w) => `${f.family} ${w}`) : [f.family]));
    lines.push(`Fonts: ${fonts.join(', ')}`);
  }
  if (save.colours?.length) lines.push(`Colours: ${save.colours.map((c) => c.hex).join(', ')}`);
  if (save.motion) {
    const m = save.motion;
    const parts = [
      m.duration !== undefined ? `${m.duration} ms` : '',
      m.easing ?? '',
      m.delay ? `delay ${m.delay}` : '',
      m.properties?.length ? `on ${m.properties.join(', ')}` : '',
      m.trigger ? `trigger ${m.trigger}` : '',
    ].filter(Boolean);
    if (parts.length) lines.push(`Motion: ${parts.join(', ')}`);
  }
  if (save.note) lines.push(`Note: ${save.note}`);
  if (options.code !== false) {
    if (options.html) lines.push(fence('html', options.html));
    if (options.css) lines.push(fence('css', options.css));
  }
  const screenshot = options.screenshot ?? Boolean(save.files?.screenshot);
  if (screenshot) lines.push('Screenshot: attached');
  return `${lines.join('\n')}\n`;
}
