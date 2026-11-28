// Lucide icons (ISC, see src/ui/icons/LUCIDE-LICENSE) exported from Figma
// (src/ui/icons/*.svg, unchanged files). Their strokes are fixed colours in the
// export; here they follow the text colour so tokens decide the colour in light
// and dark mode. The built extension carries the notice in THIRD_PARTY_NOTICES.txt.

import { SPACE_COLOURS } from '@creativevault/core';
import appIcon from './icons/app-icon.svg?raw';
import arrowUpRight from './icons/arrow-up-right.svg?raw';
import check from './icons/check.svg?raw';
import chevronDown from './icons/chevron-down.svg?raw';
import code from './icons/code.svg?raw';
import crosshair from './icons/crosshair.svg?raw';
import cursorArrow from './icons/cursor-arrow.svg?raw';
import download from './icons/download.svg?raw';
import droplet from './icons/droplet.svg?raw';
import folder from './icons/folder.svg?raw';
import help from './icons/help.svg?raw';
import image from './icons/image.svg?raw';
import info from './icons/info.svg?raw';
import layers from './icons/layers.svg?raw';
import layout from './icons/layout.svg?raw';
import link from './icons/link.svg?raw';
import mousePointer from './icons/mouse-pointer.svg?raw';
import play from './icons/play.svg?raw';
import plus from './icons/plus.svg?raw';
import previewAnimation from './icons/preview-animation.svg?raw';
import previewSection from './icons/preview-section.svg?raw';
import search from './icons/search.svg?raw';
import settings from './icons/settings.svg?raw';
import type from './icons/type.svg?raw';
import x from './icons/x.svg?raw';
import xCircle from './icons/x-circle.svg?raw';
import phArrowUpRight from './icons/phosphor/arrow-up-right.svg?raw';
import phCheck from './icons/phosphor/check.svg?raw';
import phCheckCircle from './icons/phosphor/check-circle.svg?raw';
import phDotsThree from './icons/phosphor/dots-three.svg?raw';
import phFileText from './icons/phosphor/file-text.svg?raw';
import phFolderSimple from './icons/phosphor/folder-simple.svg?raw';
import phImage from './icons/phosphor/image.svg?raw';
import phInfo from './icons/phosphor/info.svg?raw';
import phLayout from './icons/phosphor/layout.svg?raw';
import phLink from './icons/phosphor/link.svg?raw';
import phPlay from './icons/phosphor/play.svg?raw';
import phScan from './icons/phosphor/scan.svg?raw';
import phTextAa from './icons/phosphor/text-aa.svg?raw';
import phWarning from './icons/phosphor/warning.svg?raw';

const LINE_ICONS = {
  'arrow-up-right': arrowUpRight,
  check,
  'chevron-down': chevronDown,
  code,
  crosshair,
  download,
  droplet,
  help,
  image,
  info,
  layers,
  layout,
  link,
  'mouse-pointer': mousePointer,
  play,
  plus,
  search,
  settings,
  type,
  x,
  'x-circle': xCircle,
} as const;

export type IconName = keyof typeof LINE_ICONS;

function prepare(svg: string, size?: number): string {
  let out = svg
    .replace(/\sstroke="(?!none)[^"]*"/g, ' stroke="currentColor"')
    .replace(/\sfill="(?!none)[^"]*"/g, ' fill="currentColor"')
    .replace(/\sstyle="display: block;"/, '')
    .replace(/\spreserveAspectRatio="none"/, '')
    .replace(/<svg /, '<svg aria-hidden="true" focusable="false" ');
  if (size) out = out.replace(/\swidth="\d+(\.\d+)?"/, ` width="${size}"`).replace(/\sheight="\d+(\.\d+)?"/, ` height="${size}"`);
  return out;
}

const cache = new Map<string, string>();

/** A line icon as an SVG string coloured by `currentColor`. */
export function icon(name: IconName, size?: number): string {
  const key = `${name}@${size ?? ''}`;
  let svg = cache.get(key);
  if (!svg) {
    svg = prepare(LINE_ICONS[name], size);
    cache.set(key, svg);
  }
  return svg;
}

/**
 * Space folder in its colour: stroke from accent solid, body from accent soft.
 * A colour the tokens do not have shows as neutral, never as a guessed accent.
 */
export function folderIcon(colour: string, size = 16): string {
  const safe = (SPACE_COLOURS as readonly string[]).includes(colour) ? colour : 'neutral';
  const body = safe === 'neutral' ? 'var(--cv-surface-control)' : `var(--cv-accent-${safe}-soft)`;
  return folder
    .replace(/\sstroke="[^"]*"/, ' stroke="currentColor"')
    .replace(/\sfill="[^"]*"/, ` style="fill: ${body}"`)
    .replace(/\sstyle="display: block;"/, '')
    .replace(/\spreserveAspectRatio="none"/, '')
    .replace(/\swidth="16"/, ` width="${size}"`)
    .replace(/\sheight="16"/, ` height="${size}"`)
    .replace(/<svg /, `<svg aria-hidden="true" focusable="false" class="cv-folder" data-colour="${safe}" `);
}

/**
 * Phosphor Icons, regular weight (MIT, src/ui/icons/phosphor/LICENSE), the
 * set the Mac app draws with. Only the icons used are vendored; their fill is
 * currentColor.
 */
const PHOSPHOR = {
  'arrow-up-right': phArrowUpRight,
  check: phCheck,
  'check-circle': phCheckCircle,
  'dots-three': phDotsThree,
  'file-text': phFileText,
  'folder-simple': phFolderSimple,
  image: phImage,
  info: phInfo,
  layout: phLayout,
  link: phLink,
  play: phPlay,
  scan: phScan,
  'text-aa': phTextAa,
  warning: phWarning,
} as const;

export type PhosphorName = keyof typeof PHOSPHOR;

/** A Phosphor icon as an SVG string coloured by `currentColor`. */
export function phosphor(name: PhosphorName, size = 16): string {
  const key = `ph:${name}@${size}`;
  let svg = cache.get(key);
  if (!svg) {
    svg = PHOSPHOR[name]
      .trim()
      .replace(/\swidth="16"/, ` width="${size}"`)
      .replace(/\sheight="16"/, ` height="${size}"`)
      .replace(/<svg /, '<svg aria-hidden="true" focusable="false" ');
    cache.set(key, svg);
  }
  return svg;
}

/** Illustrations from the How it works dialog, used as they are. */
export const illustrations = { cursorArrow, previewSection, previewAnimation };

/** The app icon (Kept card): white tile, black glyph, drawn as an asset. */
export function appIconSvg(size: number): string {
  return appIcon
    .replace('width="26"', `width="${size}"`)
    .replace('height="26"', `height="${size}"`)
    .replace('<svg ', '<svg aria-hidden="true" focusable="false" ');
}
