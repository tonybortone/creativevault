// A line by line copy of the extension's receipt rules, so the landing's receipts (card B) say exactly what the
// extension says for the same save: receiptParts and receiptSwatches from apps/extension/src/content/ui/receipt.ts,
// and the thumbnail choice of savedThumb in apps/extension/src/content/controller.ts. build-manifest.mjs runs them
// on each captured save.json, whose `files` keys are the payload fields these rules read (html, css, fonts, image,
// screenshot, preview, favicon). Whoever changes receipt.ts or savedThumb changes this file in the same change; the
// extension's receipt-landing test (E2) fails otherwise.

const count = (n, one, many) => (n === 1 ? `1 ${one}` : `${n} ${many}`);

/** The parts of what was saved, in the app's words. items: [{ save, files }]. */
export function receiptParts(items) {
  const parts = [];
  if (items.some((i) => i.files.html || i.files.css)) parts.push('Code');
  const colours = new Set(items.flatMap((i) => i.save.colours?.map((c) => c.hex.toUpperCase()) ?? []));
  if (colours.size) parts.push(count(colours.size, 'colour', 'colours'));
  const fonts = new Set(items.flatMap((i) => i.save.fonts?.map((f) => f.family.toLowerCase()) ?? []));
  if (fonts.size) parts.push(count(fonts.size, 'font', 'fonts'));
  if (items.some((i) => i.files.fonts?.length)) parts.push('Font files');
  if (items.some((i) => i.save.motion)) parts.push('Animation');
  if (items.some((i) => i.files.image)) parts.push('Original image');
  else if (items.some((i) => i.files.screenshot)) parts.push('Screenshot');
  if (!parts.length && items.some((i) => ['link', 'post', 'video'].includes(i.save.kind))) parts.push('Link');
  return parts;
}

/** Up to five of the colours saved, as #RRGGBB, for the dots on the toast. */
export function receiptSwatches(items, max = 5) {
  const out = [];
  for (const c of items.flatMap((i) => i.save.colours ?? [])) {
    const hex = c.hex.toUpperCase();
    if (/^#[0-9A-F]{6}$/.test(hex) && !out.includes(hex)) out.push(hex);
    if (out.length === max) break;
  }
  return out;
}

/** The toast's thumbnail: the real preview, else the colours, the font or the site icon (savedThumb). */
export function savedThumb(items) {
  const withPreview = items.find((b) => b.files.preview);
  if (withPreview) return { kind: withPreview.save.kind === 'icon' ? 'icon' : 'image', src: withPreview.files.preview };
  const colours = items.find((b) => b.save.colours?.length && b.save.kind === 'colours')?.save.colours;
  if (colours?.length) return { kind: 'colours', hexes: colours.map((c) => c.hex) };
  const font = items.find((b) => b.save.kind === 'font')?.save.fonts?.[0];
  if (font) return { kind: 'font', family: font.family };
  const favicon = items.find((b) => b.files.favicon)?.files.favicon;
  return favicon ? { kind: 'favicon', src: favicon } : null;
}
