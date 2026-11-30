// Step 7: builds lib/captured.json and every captured asset of the landing from what the run recorded, never by
// hand: each save's own files (save.json, preview.png), the app's stills from shoot-app.sh, the font receipt tile
// from save-targets.mjs, and what the real search returned (claims.sh). Started by build-manifest.sh.
//
// It stops, and prints why, when a search step has no candidate that lights the right saves (landing-bento.md 3.3),
// when a receipt's parts differ from what the extension's own receipt said, or when a file is missing.

import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assertFenced } from './fence.mjs';
import { receiptParts, receiptSwatches, savedThumb } from './receipt-rules.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const LANDING = join(HERE, '..');
const ROOT = join(LANDING, '../..');
const env = assertFenced();
const CV = env.CV;
const LIBRARY = env.CREATIVEVAULT_LIBRARY;
const RAW = join(CV, 'raw');
const REAL = join(LANDING, 'public/images/real');
mkdirSync(REAL, { recursive: true });

const read = (path) => JSON.parse(readFileSync(path, 'utf8'));
const stop = (why) => {
  console.error(`build-manifest: ${why}`);
  process.exit(1);
};
const { crops = {} } = read(join(HERE, "targets.json"));
const claimsSpec = read(join(HERE, 'claims.json'));
const saved = read(join(CV, 'targets.saved.json'));
const claims = read(join(CV, 'claims.result.json'));

/** Every save in the library by id: its folder and save.json. */
const library = new Map();
const walk = (dir, depth) => {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (!entry.isDirectory() || entry.name.startsWith('.')) continue;
    const path = join(dir, entry.name);
    if (existsSync(join(path, 'save.json'))) {
      const save = read(join(path, 'save.json'));
      library.set(save.id, { dir: path, save });
    } else if (depth < 3) walk(path, depth + 1);
  }
};
walk(join(LIBRARY, 'spaces'), 0);

const byTarget = (target) => {
  const entry = saved[target];
  if (!entry) stop(`target ${target} was not saved`);
  const found = library.get(entry.save);
  if (!found) stop(`save ${entry.save} (${target}) is not in the library`);
  return { ...found, entry };
};
const spaceNameOf = (save) => read(join(LIBRARY, 'spaces', save.space, 'space.json')).name;

// Pictures: AVIF and WebP, through ImageMagick and cwebp.
const magick = (...args) => execFileSync('magick', args, { stdio: ['ignore', 'ignore', 'inherit'] });
const webp = (input, output, quality = 80) => execFileSync('cwebp', ['-quiet', '-q', String(quality), '-m', '6', input, '-o', output]);
const tmp = (name) => join(RAW, `build-${name}.png`);

/** Writes `${name}.avif` and `${name}.webp` from a source, resized (and cropped) to w x h. */
function picture(source, name, w, h, { crop, fit = 'cover', avif = 50 } = {}) {
  if (!existsSync(source)) stop(`missing ${source}`);
  const sized = tmp(name.replace(/\//g, '-'));
  const cropArgs = crop ? ['-crop', `${crop[2]}x${crop[3]}+${crop[0]}+${crop[1]}`, '+repage'] : [];
  const resize = fit === 'contain' ? ['-resize', `${w}x${h}`, '-background', 'none', '-gravity', 'center', '-extent', `${w}x${h}`] : ['-resize', `${w}x${h}^`, '-gravity', 'center', '-extent', `${w}x${h}`];
  magick(source, ...cropArgs, '-filter', 'Lanczos', ...resize, '-strip', `png:${sized}`);
  magick(sized, '-quality', String(avif), join(REAL, `${name}.avif`));
  webp(sized, join(REAL, `${name}.webp`));
  return sized;
}

/** The size of a PNG in pixels. */
function size(path) {
  const png = readFileSync(path);
  return [png.readUInt32BE(16), png.readUInt32BE(20)];
}

const file = (save, key) => (save.save.files?.[key] ? join(save.dir, save.save.files[key]) : null);

// The saves the landing names.
const saves = Object.keys(saved).map((target) => {
  const s = byTarget(target);
  return { id: s.save.id, target, title: s.save.title, kind: s.save.kind, space: spaceNameOf(s.save), domain: s.save.source?.domain ?? '' };
});
const idOf = (target) => byTarget(target).save.id;

// Card A: the search grid. A save with a preview shows it; a colour or font save, which has none, shows its card
// as the app draws it, cut from the library still (crops.previews).
const hero = join(RAW, 'hero-library.png');
for (const target of claimsSpec.grid) {
  const s = byTarget(target);
  const crop = crops.previews?.[target];
  const source = crop ? hero : file(s, 'preview');
  if (!source) stop(`${target} has no preview and no crops.previews entry`);
  picture(source, `thumb-${target}`, 320, 200, { crop });
  const sized = tmp(`thumb-${target}`);
  magick(sized, '-resize', '40x25!', '-strip', join(REAL, `thumb-${target}-tiny.webp`));
}

/** The app's colour query rule (SearchText.colourQuery, OKLab.canonicalHex): one word, a hex of 3, 4, 6 or 8 digits. */
function colourQuery(query) {
  const words = query.trim().split(/\s+/).filter(Boolean);
  if (words.length !== 1 || !words[0].startsWith('#')) return null;
  const digits = words[0].slice(1);
  if (![3, 4, 6, 8].includes(digits.length) || !/^[0-9a-f]+$/i.test(digits)) return null;
  const six = (digits.length <= 4 ? [...digits].map((c) => c + c).join('') : digits).slice(0, 6);
  return `#${six.toUpperCase()}`;
}

const REASON = { colour: (l) => l?.startsWith('colour '), font: (l) => l?.startsWith('font '), text: (l) => l === 'text in image' };
const gridIds = claimsSpec.grid.map(idOf);
const phoneIds = claimsSpec.phone.map(idOf);
const steps = claims.steps.map((step) => {
  for (const c of step.candidates) {
    const target = c.hits.find((h) => h.id === c.targetId);
    const lit = c.hits.filter((h) => gridIds.includes(h.id)).map((h) => h.id);
    const ok = target && REASON[step.kind](target.reason) && lit.length >= 1 && lit.length <= 4 && lit.some((id) => phoneIds.includes(id)) && (step.kind !== 'text' || c.wordRule);
    if (!ok) continue;
    const hex = colourQuery(c.query);
    const icon = [];
    let shown = null;
    for (let k = 1; k <= c.query.length; k++) {
      const now = colourQuery(c.query.slice(0, k));
      if (now !== shown) icon.push([200 + 55 * k, now]);
      shown = now;
    }
    const hits = c.hits.map((h) => ({ id: h.id, title: h.title, reason: h.reason, ...(step.kind === 'colour' && REASON.colour(h.reason) && hex ? { hex } : {}) }));
    return { kind: step.kind, query: c.query, icon, hits, lit };
  }
  console.error(JSON.stringify(step, null, 1));
  return stop(`no ${step.kind} candidate lights 1 to 4 of the six saves with the right reason; every candidate's hits are above`);
});

// Card B: five receipts, by the extension's own rules, checked against what its receipt said at save time.
const RECEIPTS = ['hero', 'palette', 'fonts', 'start', 'spark'];
const receipts = RECEIPTS.map((target) => {
  const s = byTarget(target);
  const items = [{ save: { kind: s.save.kind, colours: s.save.colours, fonts: s.save.fonts, motion: s.save.motion ? true : undefined }, files: s.save.files ?? {} }];
  const parts = receiptParts(items);
  const swatches = receiptSwatches(items);
  if (!s.entry.receipt?.includes(parts.join(' · '))) stop(`${target}: the rules say "${parts.join(' · ')}", the extension said "${s.entry.receipt}"`);
  const choice = savedThumb(items);
  let thumb;
  if (choice?.kind === 'colours') thumb = { kind: 'colours', colours: choice.hexes.slice(0, 4) };
  else if (choice?.kind === 'font') {
    picture(join(RAW, 'receipt-fonts-aa.png'), 'receipt-fonts-aa', 96, 96);
    thumb = { kind: 'fonts', src: '/images/real/receipt-fonts-aa' };
  } else if (choice) {
    const icon = choice.kind === 'icon';
    picture(join(s.dir, choice.src), `receipt-${target}`, 96, 96, { fit: icon ? 'contain' : 'cover' });
    thumb = { kind: 'image', src: `/images/real/receipt-${target}`, ...(icon ? { contain: true } : {}) };
  } else stop(`${target}: no thumbnail`);
  return { target, space: s.entry.spaceName, parts, swatches, thumb, inputs: items };
});

// The hero still, its cards for the arrival ring, the pill stickers and the palette.
const [hw, hh] = size(hero);
picture(hero, 'hero-library', 2000, 1250, { avif: 55 });
picture(hero, 'hero-library-1x', 1000, 625, { avif: 55 });
const frac = (rect) => ({ x: rect[0] / hw, y: rect[1] / hh, w: rect[2] / hw, h: rect[3] / hh });
for (const name of ['hero', 'start', 'palette', 'fonts', 'photo']) if (!crops.cards?.[name]) stop(`crops.cards.${name} is missing in targets.json`);
// The cards the hero's arrival ring can find, one per kind of the moving sentence that has a card in the still.
const heroCards = {
  section: frac(crops.cards.hero),
  animation: frac(crops.cards.start),
  colour: frac(crops.cards.palette),
  font: frac(crops.cards.fonts),
  image: frac(crops.cards.photo),
};
for (const box of Object.values(heroCards)) if ([box.x, box.y, box.w, box.h].some((v) => v < 0 || v > 1) || box.x + box.w > 1 || box.y + box.h > 1) stop('a hero card is outside the still');
// The pill stickers of the moving sentence, one per kind: a save's own preview, or its card as the app draws it in
// the library still (crops.stickers), where the preview would not read at sticker size (the wide Start button) or
// there is none (fonts).
for (const name of ['start', 'fonts']) if (!crops.stickers?.[name]) stop(`crops.stickers.${name} is missing in targets.json`);
picture(file(byTarget('hero'), 'preview'), 'sticker-section', 120, 76);
picture(hero, 'sticker-animation', 120, 76, { crop: crops.stickers.start });
picture(hero, 'sticker-font', 120, 76, { crop: crops.stickers.fonts });
picture(file(byTarget('photo'), 'preview'), 'sticker-image', 120, 76);
picture(file(byTarget('link'), 'preview'), 'sticker-link', 120, 76);
const palette = (byTarget('palette').save.colours ?? []).map((c) => c.hex.toUpperCase()).slice(0, 5);

// Card D: the folder pocket, cut from the Inspiration space still.
if (!crops.folderPocket) stop('crops.folderPocket is missing in targets.json');
picture(join(RAW, 'space-inspiration.png'), 'folder-pocket', 480, 300, { crop: crops.folderPocket });

// The kinds browser: the app's detail view of each save.
// Animations is a video of its own (record-motion.mjs), like Sections.
const KINDS = { colours: 'kind-colours', fonts: 'kind-fonts', images: 'kind-images', links: 'kind-links' };
for (const name of Object.values(KINDS)) {
  picture(join(RAW, `${name}.png`), name, 1440, 900);
  picture(join(RAW, `${name}.png`), `${name}-1x`, 720, 450);
}

// Alt text, from the saves themselves.
const list = (items) => (items.length < 2 ? items.join('') : `${items.slice(0, -1).join(', ')} and ${items.at(-1)}`);
const fromSite = (target) => byTarget(target).save.source?.domain ?? 'the web';
const fonts = (byTarget('fonts').save.fonts ?? []).map((f) => [f.family, ...(f.weights ?? (f.weight ? [f.weight] : []))].join(' '));
const alt = {
  hero: `The CreativeVault library on a Mac in dark mode: All saves as cards, each with its preview, its kind and its source, such as ${list(saves.slice(-3).reverse().map((s) => s.title))}.`,
  colours: `The detail of a colour save from ${fromSite('palette')}: ${palette.length} colours, ${list(palette)}.`,
  fonts: `The detail of a font save from ${fromSite('fonts')}: ${list(fonts)}.`,
  images: `The detail of an image save from ${fromSite('photo')}.`,
  links: `The detail of a link save from ${fromSite('link')}: its address and its picture of the page.`,
};

// The Open Graph image: the hero still on the page colour with the flat light app icon, no text. 8 bits per channel:
// the 16 bit PNG ImageMagick writes by default is over the 300 kB budget for the same picture.
const og = join(LANDING, 'app/opengraph-image.png');
const icon = join(ROOT, 'packages/tokens/assets/icon/icon-flat-light.svg');
magick('-size', '1200x630', 'xc:#121212', '(', hero, '-resize', '1040x', ')', '-geometry', '+80+140', '-composite', '(', '-background', 'none', '-density', '300', icon, '-resize', '44x44', ')', '-geometry', '+80+72', '-composite', '-depth', '8', '-strip', og);
writeFileSync(join(LANDING, 'app/opengraph-image.alt.txt'), 'The CreativeVault library on a Mac in dark mode, with real saves as cards.\n');

const captured = {
  capturedAt: new Date().toISOString(),
  saves,
  search: { grid: gridIds, phone: phoneIds, steps },
  receipts,
  copyForAI: { lines: claims.copyForAI.lines.slice(0, 3) },
  palette,
  heroCards,
  alt,
};
writeFileSync(join(LANDING, 'lib/captured.json'), `${JSON.stringify(captured, null, 2)}\n`);
console.log(`lib/captured.json: ${saves.length} saves, queries ${steps.map((s) => JSON.stringify(s.query)).join(', ')}, ${receipts.length} receipts`);
