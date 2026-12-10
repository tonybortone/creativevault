// The "Aa" samples of the fonts a page uses, drawn in the page without loading anything.

/** Quotes a family name for CSS. */
export function cssFamily(family: string): string {
  return `"${family.replace(/["\\]/g, '')}", system-ui`;
}

/**
 * The style of an "Aa" sample in a font the page uses: a weight of it the page has already
 * loaded (or one that needs no file), so drawing the sample never makes the page download
 * another font file, with the site's cookies. Empty when none is ready: the system font.
 */
export function fontSampleStyle(family: string, weights: readonly number[] = [], fonts: Pick<FontFaceSet, 'check'> = document.fonts): string {
  const name = cssFamily(family);
  for (const weight of [600, ...weights, 400]) {
    try {
      if (fonts.check(`${weight} 20px ${name}`, 'Aa')) return `font-family: ${name}; font-weight: ${weight}`;
    } catch {
      return '';
    }
  }
  return '';
}
