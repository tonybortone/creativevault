// Design tokens from packages/tokens (generated from Figma). The popup uses
// them as they are; the in-page overlay lives in a shadow root, where :root
// does not match, so the selectors are moved to :host.

import tokensCss from '../../../../packages/tokens/dist/tokens.css?raw';

export const TOKENS_CSS = tokensCss;

export function tokensForShadow(css: string = tokensCss): string {
  return css
    .replace(/:root:not\(\[data-theme="light"\]\)/g, ':host(:not([data-theme="light"]))')
    .replace(/:root\[data-theme="dark"\]/g, ':host([data-theme="dark"])')
    .replace(/:root/g, ':host');
}

// Colours the design uses that are not single tokens: the dark toast bar,
// text on it, and text on solid accents. Built from tokens so they follow
// light and dark mode.
export const DERIVED_TOKENS = (scope: string, darkScope: string, forcedDark: string) => `
${scope} {
  --cv-toast-bg: color-mix(in srgb, var(--cv-surface-toast) 94%, transparent);
  --cv-on-toast: var(--cv-text-on-inverse);
  --cv-on-toast-muted: color-mix(in srgb, var(--cv-text-on-inverse) 75%, transparent);
  --cv-toast-key: color-mix(in srgb, var(--cv-text-on-inverse) 16%, transparent);
  --cv-toast-pill-bg: var(--cv-surface-page);
  --cv-toast-pill-text: var(--cv-text-primary);
  --cv-on-accent: var(--cv-text-on-inverse);
  --cv-on-solid: var(--cv-text-on-inverse);
  --cv-accent-blue-strong: var(--cv-accent-blue-text);
  --cv-accent-green-strong: var(--cv-accent-green-text);
  --cv-accent-red-strong: var(--cv-accent-red-text);
  --cv-scrim: color-mix(in srgb, var(--cv-surface-toast) 45%, transparent);
  /* One motion language: one curve, three lengths. */
  --cv-ease: cubic-bezier(0.22, 1, 0.36, 1);
  --cv-fast: 160ms;
  --cv-move: 220ms;
  --cv-slide: 280ms;
}
@media (prefers-color-scheme: dark) {
  ${darkScope} {
    --cv-on-toast: var(--cv-text-primary);
    --cv-on-toast-muted: color-mix(in srgb, var(--cv-text-primary) 75%, transparent);
    --cv-toast-key: color-mix(in srgb, var(--cv-text-primary) 16%, transparent);
    --cv-toast-pill-bg: var(--cv-surface-inverse);
    --cv-toast-pill-text: var(--cv-text-on-inverse);
    --cv-on-accent: var(--cv-text-on-inverse);
    --cv-on-solid: var(--cv-surface-inverse);
    --cv-accent-blue-strong: var(--cv-accent-blue-solid);
    --cv-accent-green-strong: var(--cv-accent-green-solid);
    --cv-accent-red-strong: var(--cv-accent-red-solid);
  }
}
${forcedDark} {
  --cv-on-toast: var(--cv-text-primary);
  --cv-on-toast-muted: color-mix(in srgb, var(--cv-text-primary) 75%, transparent);
  --cv-toast-key: color-mix(in srgb, var(--cv-text-primary) 16%, transparent);
  --cv-toast-pill-bg: var(--cv-surface-inverse);
  --cv-toast-pill-text: var(--cv-text-on-inverse);
  --cv-on-accent: var(--cv-text-on-inverse);
  --cv-on-solid: var(--cv-surface-inverse);
  --cv-accent-blue-strong: var(--cv-accent-blue-solid);
  --cv-accent-green-strong: var(--cv-accent-green-solid);
  --cv-accent-red-strong: var(--cv-accent-red-solid);
}
`;
