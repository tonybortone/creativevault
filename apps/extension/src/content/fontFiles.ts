// The font files a font save carries (files.fonts): only files the page
// itself loads through @font-face for the families saved, fetched the way
// the page may load them (same origin or CORS), at most 10 of 5 MB.

import { FILE_LIMITS, fontType, type FontFile } from '@creativevault/core';
import { fontFileName, orderFaces, pickFontSource, sniffFontExt, uniqueName, type FontExt } from '../shared/fontFiles';
import { safeFetch } from '../shared/safeFetch';
import { loadSheets } from './extract/css';

interface Face {
  family: string;
  weight: string;
  style: string;
  url: string;
  ext: FontExt;
  range: string;
}

const unquote = (s: string) => s.trim().replace(/^['"]|['"]$/g, '');

/** Every @font-face of these families in the page's stylesheets, nested @media, @supports and @import included. */
async function facesFor(families: string[]): Promise<Face[]> {
  const wanted = new Set(families.map((f) => f.toLowerCase()));
  const faces: Face[] = [];
  const seen = new Set<string>();
  const visit = (rules: CSSRuleList, base: string) => {
    for (const rule of rules) {
      if (rule instanceof CSSFontFaceRule) {
        const family = unquote(rule.style.getPropertyValue('font-family'));
        if (!wanted.has(family.toLowerCase())) continue;
        const source = pickFontSource(rule.style.getPropertyValue('src'), base);
        if (!source || seen.has(source.url)) continue;
        seen.add(source.url);
        faces.push({
          family,
          weight: rule.style.getPropertyValue('font-weight'),
          style: rule.style.getPropertyValue('font-style'),
          range: rule.style.getPropertyValue('unicode-range'),
          ...source,
        });
      } else if (rule instanceof CSSImportRule) {
        try {
          if (rule.styleSheet) visit(rule.styleSheet.cssRules, rule.styleSheet.href ?? base);
        } catch {
          // An imported sheet from another origin without CORS: skip it.
        }
      } else if ('cssRules' in rule) {
        visit((rule as CSSGroupingRule).cssRules, base);
      }
    }
  };
  for (const source of (await loadSheets()).readable) {
    try {
      visit(source.sheet.cssRules, source.base);
    } catch {
      // Not readable after all.
    }
  }
  return faces;
}

function toBase64(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(binary);
}

/** The files, ready for files.fonts. A font the page cannot fetch is left out. */
export async function collectFontFiles(families: string[]): Promise<FontFile[]> {
  if (!families.length) return [];
  const out: FontFile[] = [];
  const taken = new Set<string>();
  // Each face's Latin file first, then other subsets, so ten files cover the most faces.
  for (const face of orderFaces(await facesFor(families), FILE_LIMITS.fonts * 2)) {
    if (out.length >= FILE_LIMITS.fonts) break;
    // mode cors: only what the page itself is allowed to load.
    const file = await safeFetch(face.url, { pageUrl: location.href, max: FILE_LIMITS.font, allowData: true, mode: 'cors' });
    if (!file || file.bytes.length === 0) continue;
    // Only real font files: the app refuses bytes that are not what the name says.
    const ext = sniffFontExt(file.bytes);
    if (!ext) continue;
    const name = uniqueName(fontFileName(face.family, face.weight, face.style, ext), taken);
    out.push({ name, data: `data:${fontType(name)};base64,${toBase64(file.bytes)}` });
  }
  return out;
}
