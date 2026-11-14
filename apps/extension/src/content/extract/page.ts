// Whole page: the cleaned document plus only the CSS rules the page uses.

import { collectColours, collectFonts } from './collect';
import { computedCss, cssHeader, loadSheets, rulesCss, type CssStats } from './css';
import { cleanCopy } from './html';
import { MIN_RULE_COVERAGE } from './section';

export interface PageCapture {
  html: string;
  css: string;
  cssStats: CssStats;
  fonts: ReturnType<typeof collectFonts>;
  colours: ReturnType<typeof collectColours>;
}

export async function capturePage(): Promise<PageCapture> {
  const sheets = await loadSheets();
  const root = document.documentElement;
  const copy = cleanCopy(root);
  let css = rulesCss(root, sheets, []);
  if (sheets.unreadable.length > 0 && css.stats.coverage < MIN_RULE_COVERAGE) css = await computedCss(root, copy.pairs, sheets);

  const clone = copy.clone;
  // Our own overlay is not part of the page.
  clone.querySelectorAll('[data-creativevault]').forEach((n) => n.remove());
  let head = clone.querySelector('head');
  if (!head) {
    head = document.createElement('head');
    clone.prepend(head);
  }
  const link = document.createElement('link');
  link.setAttribute('rel', 'stylesheet');
  link.setAttribute('href', 'styles.css');
  const charset = document.createElement('meta');
  charset.setAttribute('charset', 'utf-8');
  head.prepend(charset);
  if (!head.querySelector('title')) {
    const title = document.createElement('title');
    title.textContent = document.title;
    charset.after(title);
  }
  head.append(document.createComment(` Saved with CreativeVault from ${location.href.replace(/--/g, '%2D%2D')} `), link);

  return {
    html: `<!doctype html>\n${clone.outerHTML}\n`,
    css: `${cssHeader(location.href, css.stats)}\n\n${css.css}\n`,
    cssStats: css.stats,
    fonts: collectFonts(document.body ?? root),
    colours: collectColours(document.body ?? root),
  };
}
