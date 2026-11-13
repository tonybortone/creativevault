// Folder rules from docs/spec.md section 1.
//
//   spaces/<space folder>/<yyyy-mm-dd>-<slug>-<short id>/save.json
//
// Save folder names start with the date and a slug, then a short unique id,
// so they sort well in Finder.

const MAX_SLUG = 48;
const SHORT_ID = 10;

/** Lower case, ASCII letters and digits joined by single hyphens. */
export function slugify(text: string, max: number = MAX_SLUG): string {
  const slug = text
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/&/g, ' and ')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
  if (slug.length <= max) return slug;
  const cut = slug.slice(0, max);
  const lastHyphen = cut.lastIndexOf('-');
  return (lastHyphen > max / 2 ? cut.slice(0, lastHyphen) : cut).replace(/-+$/, '');
}

/** yyyy-mm-dd in the local time zone of the date given. */
export function localDate(date: Date): string {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function saveFolderName(input: { title: string; id: string; createdAt: Date }): string {
  const slug = slugify(input.title) || 'save';
  return `${localDate(input.createdAt)}-${slug}-${input.id.slice(-SHORT_ID).toLowerCase()}`;
}

/** Space folder name from a space name, for example "Brand moodboard" to "brand-moodboard". */
export function spaceFolderName(name: string): string {
  return slugify(name) || 'space';
}

export const LIBRARY_FILES = {
  library: 'library.json',
  spaces: 'spaces',
  space: 'space.json',
  save: 'save.json',
  preview: 'preview.webp',
  screenshot: 'screenshot.png',
  html: 'code/index.html',
  css: 'code/styles.css',
  cache: '.creativevault',
} as const;
