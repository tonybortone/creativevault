// Styles for everything CreativeVault draws on a page. Sizes come from the
// Figma frames "28 Extension / Select and save", "29 ... Found on this
// page", "31 ... Saved" and "26 ... How it works". Colours are tokens only.

import { DERIVED_TOKENS, tokensForShadow } from '../../ui/tokens';

/**
 * Code text: SF Mono, the system's monospaced face, never Geist Mono (the brand
 * lock). Chrome may not resolve ui-monospace, so SF Mono is named next and
 * Menlo, the system's other monospaced face, last.
 */
export const CODE_FONT_FAMILY = 'ui-monospace, "SF Mono", SFMono-Regular, Menlo, monospace';
export const CODE_FONT = `400 12px/1.5 ${CODE_FONT_FAMILY}`;

const COMPONENTS = /* css */ `
:host {
  all: initial;
  font: var(--cv-text-label);
  color: var(--cv-text-primary);
  -webkit-font-smoothing: antialiased;
  /* Always dark (overlay.ts sets data-theme="dark" on the host). */
  color-scheme: dark;
}
*, *::before, *::after { box-sizing: border-box; }
button { font: inherit; color: inherit; background: none; border: 0; margin: 0; padding: 0; cursor: pointer; }
button:focus-visible, input:focus-visible, [tabindex]:focus-visible {
  outline: 2px solid var(--cv-accent-blue-solid);
  outline-offset: 2px;
}
/* A card focuses its button as it appears: no ring until a key is pressed. */
[data-quiet-focus] :focus-visible { outline: none; }
.cv-icon { display: inline-flex; flex: none; line-height: 0; }
.cv-visually-hidden {
  position: absolute; width: 1px; height: 1px; padding: 0; margin: -1px;
  overflow: hidden; clip: rect(0 0 0 0); white-space: nowrap; border: 0;
}
.cv-layer { position: fixed; inset: 0; pointer-events: none; }
.cv-layer > * { pointer-events: auto; }
.cv-passive-layer { position: fixed; inset: 0; pointer-events: none; }
.cv-passive-layer * { pointer-events: none !important; }
.cv-shield { position: fixed; inset: 0; pointer-events: auto; cursor: crosshair; background: transparent; visibility: visible; }
.cv-shield[hidden] { display: none; }
/* During a screenshot, our UI not marked to stay (Overlay.hideForShot) is out of the picture, all of it at once. */
.cv-layer[data-shooting] > :not([data-shot]), .cv-layer[data-shooting] > :not([data-shot]) *,
.cv-passive-layer[data-shooting] > :not([data-shot]), .cv-passive-layer[data-shooting] > :not([data-shot]) * { visibility: hidden !important; }

/* Selection ---------------------------------------------------------- */
.cv-hl {
  /* Placed by transform from highlight.ts, which glides it on a spring. */
  position: absolute; left: 0; top: 0;
  border: 2px solid var(--cv-accent-blue-solid);
  background: color-mix(in srgb, var(--cv-accent-blue-solid) 7%, transparent);
  border-radius: 12px;
  will-change: transform, width, height;
  transition: border-color var(--cv-fast) var(--cv-ease), background-color var(--cv-fast) var(--cv-ease);
  animation: cv-fade var(--cv-fast) var(--cv-ease);
}
.cv-hl[data-state="saved"] {
  border-color: var(--cv-accent-green-solid);
  background: color-mix(in srgb, var(--cv-accent-green-solid) 7%, transparent);
}
.cv-label {
  position: absolute; left: 0; top: 0;
  display: flex; align-items: center;
  padding: 4px 8px;
  border-radius: 8px;
  will-change: transform;
  transition: background-color var(--cv-fast) var(--cv-ease);
  animation: cv-fade var(--cv-fast) var(--cv-ease);
  background: var(--cv-accent-blue-strong);
  color: var(--cv-on-accent);
  font: var(--cv-text-caption);
  white-space: nowrap;
}
.cv-label[data-state="saved"] { background: var(--cv-accent-green-strong); }
.cv-hint {
  position: absolute; left: 0; top: 0;
  display: flex; align-items: center; gap: 12px;
  padding: 4px 12px 4px 8px;
  border-radius: 12px;
  background: var(--cv-toast-bg);
  white-space: nowrap;
  will-change: transform;
  animation: cv-fade var(--cv-move) var(--cv-ease);
}
.cv-hint-item { display: flex; align-items: center; gap: 4px; }
.cv-key {
  padding: 2px 6px; border-radius: 5px;
  background: var(--cv-toast-key);
  color: var(--cv-on-toast);
  font: var(--cv-text-micro);
}
.cv-hint-word { color: var(--cv-on-toast-muted); font: var(--cv-text-caption); }

/* Capture bar -------------------------------------------------------- */
.cv-bar {
  position: absolute; left: 50%; bottom: 24px; transform: translateX(-50%);
  display: flex; gap: 4px; padding: 4px; width: max-content;
  border-radius: 20px;
  background: var(--cv-toast-bg);
  box-shadow: 0 12px 32px color-mix(in srgb, var(--cv-surface-toast) 30%, transparent);
  animation: cv-rise-bar var(--cv-move) var(--cv-ease);
}
.cv-bar button {
  min-height: 32px; padding: 8px 16px; border-radius: 16px; white-space: nowrap;
  font: var(--cv-text-caption); line-height: 16px;
  color: var(--cv-on-toast-muted);
  transition: background-color var(--cv-fast) var(--cv-ease), color var(--cv-fast) var(--cv-ease);
}
.cv-bar button:hover, .cv-bar button:focus-visible { color: var(--cv-on-toast); }
.cv-bar button[aria-pressed="true"] { background: var(--cv-toast-pill-bg); color: var(--cv-toast-pill-text); }
.cv-bar button:active { transform: scale(0.97); }
.cv-bar { align-items: center; }
.cv-bar-rule { width: 1px; height: 20px; margin: 0 4px; background: var(--cv-toast-key); flex: none; }
.cv-bar .cv-bar-done { color: var(--cv-on-toast); }
.cv-bar { transition: opacity var(--cv-move) var(--cv-ease), transform var(--cv-move) var(--cv-ease); }
/* Area: a dashed frame just outside the rectangle, eight handles, and the label with Save. */
.cv-area {
  /* Line and corners as areaFrame.ts says (LINE, RADIUS; while recording, recordingLine): the recorder looks for them in the tab's picture. */
  position: absolute; left: 0; top: 0;
  border: 2px dashed var(--cv-accent-blue-solid);
  border-radius: 4px;
  pointer-events: none;
}
.cv-area-handle {
  position: absolute; width: 10px; height: 10px; margin: -6px 0 0 -6px;
  border-radius: 50%; background: #fff; border: 2px solid var(--cv-accent-blue-solid);
}
.cv-area-handle[data-at="nw"] { left: 0; top: 0; }
.cv-area-handle[data-at="n"] { left: 50%; top: 0; }
.cv-area-handle[data-at="ne"] { left: 100%; top: 0; }
.cv-area-handle[data-at="e"] { left: 100%; top: 50%; }
.cv-area-handle[data-at="se"] { left: 100%; top: 100%; }
.cv-area-handle[data-at="s"] { left: 50%; top: 100%; }
.cv-area-handle[data-at="sw"] { left: 0; top: 100%; }
.cv-area-handle[data-at="w"] { left: 0; top: 50%; }
.cv-area-label {
  position: absolute; left: 0; top: 0;
  display: flex; align-items: center; gap: 8px;
  padding: 4px 4px 4px 8px; border-radius: 8px;
  background: var(--cv-accent-blue-strong); color: var(--cv-on-accent);
  font: var(--cv-text-caption); white-space: nowrap;
}
.cv-area[data-recording] { border-style: solid; border-color: var(--cv-accent-red-solid); }
.cv-area[data-recording] .cv-area-handle { display: none; }
.cv-area-label[data-recording] { background: var(--cv-accent-red-strong); padding-right: 8px; }
/* Motion: the bar once a part or an area is chosen, and while it records. */
.cv-bar[data-place="top"] { top: 24px; bottom: auto; }
.cv-rec { display: inline-flex; align-items: center; gap: 8px; padding: 0 12px; color: var(--cv-on-toast); font: var(--cv-text-caption); font-variant-numeric: tabular-nums; }
.cv-rec-dot { width: 8px; height: 8px; border-radius: 50%; background: var(--cv-accent-red-solid); animation: cv-rec-pulse 1.2s var(--cv-ease) infinite alternate; }
@keyframes cv-rec-pulse { to { opacity: 0.35; } }
@media (prefers-reduced-motion: reduce) { .cv-rec-dot { animation: none; } }
.cv-area-save {
  min-height: 24px; padding: 2px 10px; border-radius: 6px;
  background: var(--cv-on-accent); color: var(--cv-accent-blue-strong); font: var(--cv-text-caption); font-weight: 600;
}
.cv-area-save[hidden] { display: none; }
.cv-shield[data-cursor] { cursor: var(--cv-area-cursor, crosshair); }
/* The bars: a hairline inside the edge and a soft shadow, so they read on light and dark pages alike.
   Buttons give a little under the press. The bars rise in, and drop out (a copy, see Overlay.dropOut). */
.cv-bar {
  --cv-bar-hairline: color-mix(in srgb, var(--cv-on-toast) 12%, transparent);
  --cv-bar-hover: color-mix(in srgb, var(--cv-on-toast) 10%, transparent);
  box-shadow: inset 0 0 0 1px var(--cv-bar-hairline), 0 12px 32px color-mix(in srgb, var(--cv-surface-toast) 30%, transparent), 0 2px 6px color-mix(in srgb, var(--cv-surface-toast) 14%, transparent);
}
.cv-bar button { transition: background-color var(--cv-fast) var(--cv-ease), color var(--cv-fast) var(--cv-ease), transform var(--cv-fast) var(--cv-ease); }
.cv-bar[data-closing] { transform: translate(-50%, 12px); transition: opacity var(--cv-fast) var(--cv-ease), transform var(--cv-fast) var(--cv-ease) !important; }

/* Capture bar: 44 px tall, rounded ends, everything on a 4 px grid. The pick modes are a segmented
   group of equal cells with one light pill that slides to the chosen mode (transform only); the
   instant actions are quieter; Done sits apart with a fill of its own. */
.cv-capture-bar { height: 44px; padding: 4px; gap: 4px; border-radius: 22px; }
.cv-capture-bar button {
  display: inline-flex; align-items: center; justify-content: center; gap: 8px;
  height: 36px; min-height: 36px; padding: 0 12px; border-radius: 18px;
  font: var(--cv-text-caption); line-height: 16px;
}
.cv-bar-icon { width: 16px; height: 16px; }
.cv-bar-icon svg { display: block; }
.cv-bar-modes { position: relative; display: grid; grid-auto-flow: column; grid-auto-columns: 1fr; }
/* Whole pixel cells on the 4 px grid: every label fits in 96 px, so the equal cells come out 96 px exactly. */
.cv-bar-modes > button { min-width: 96px; padding: 0 8px; }
.cv-bar-modes > * { grid-row: 1; }
.cv-bar-modes > button:nth-of-type(1) { grid-column: 1; }
.cv-bar-modes > button:nth-of-type(2) { grid-column: 2; }
.cv-bar-modes > button:nth-of-type(3) { grid-column: 3; }
.cv-bar-modes > button:nth-of-type(4) { grid-column: 4; }
.cv-bar-modes > button { position: relative; z-index: 1; color: color-mix(in srgb, var(--cv-on-toast) 88%, transparent); }
.cv-bar-pill {
  grid-column: 1; border-radius: 18px; pointer-events: none;
  background: var(--cv-toast-pill-bg);
  box-shadow: 0 1px 3px color-mix(in srgb, var(--cv-surface-toast) 35%, transparent);
  transform: translateX(calc(var(--cv-pill, 0) * 100%));
  transition: transform var(--cv-move) var(--cv-ease), opacity var(--cv-fast) var(--cv-ease), scale var(--cv-fast) var(--cv-ease);
}
.cv-bar-modes:not([data-pill]) .cv-bar-pill { opacity: 0; }
/* Pressing the chosen mode presses its pill with it. */
.cv-bar-modes:has(> button[aria-pressed="true"]:active) > .cv-bar-pill { scale: 0.97; }
.cv-capture-bar .cv-bar-modes > button[aria-pressed="true"] { background: transparent; color: var(--cv-toast-pill-text); }
.cv-capture-bar button:not([aria-pressed="true"]):hover { background: var(--cv-bar-hover); color: var(--cv-on-toast); }
.cv-bar-group button .cv-bar-icon { opacity: 0.8; }
.cv-capture-bar .cv-bar-done { background: color-mix(in srgb, var(--cv-on-toast) 12%, transparent); color: var(--cv-on-toast); }
/* The pixel or two that rounds the bar to an even width goes before Done, where it cannot be seen. */
.cv-capture-bar > .cv-bar-done { margin-left: auto; }
.cv-capture-bar .cv-bar-done:hover { background: color-mix(in srgb, var(--cv-on-toast) 18%, transparent); }
.cv-capture-bar .cv-bar-rule { height: 20px; margin: 0 4px; }
/* Narrow windows: first the instant actions show icons only (the pick modes keep their words), then
   every item does (the tip still names each one), then the second group folds into More. */
.cv-capture-bar[data-short] .cv-bar-group button,
.cv-capture-bar[data-compact] button { width: 36px; min-width: 36px; padding: 0; }
.cv-capture-bar[data-short] .cv-bar-group button .cv-bar-label,
.cv-capture-bar[data-compact] button:not([role="menuitem"]) .cv-bar-label {
  position: absolute; width: 1px; height: 1px; padding: 0; margin: -1px;
  overflow: hidden; clip: rect(0 0 0 0); white-space: nowrap; border: 0;
}
.cv-bar-group { display: contents; }
.cv-bar-group[hidden], .cv-bar-more[hidden] { display: none; }
.cv-bar-more-wrap { position: relative; display: contents; }
.cv-bar[data-folded] .cv-bar-more-wrap { display: inline-flex; }
.cv-bar-menu {
  position: absolute; bottom: calc(100% + 12px); left: 50%; transform: translateX(-50%);
  display: flex; flex-direction: column; gap: 4px; padding: 4px; min-width: 192px;
  border-radius: 20px; background: var(--cv-toast-bg);
  box-shadow: inset 0 0 0 1px var(--cv-bar-hairline), 0 12px 32px color-mix(in srgb, var(--cv-surface-toast) 30%, transparent);
  transform-origin: bottom center;
  animation: cv-menu-in var(--cv-fast) var(--cv-ease);
}
.cv-bar-menu[hidden] { display: none; }
.cv-capture-bar .cv-bar-menu button { width: auto; padding: 0 12px; justify-content: flex-start; text-align: left; white-space: nowrap; }
/* The tip above the bar: the item's name and its key. It glides from one button to the next. */
.cv-bar-tip {
  position: absolute; left: 0; bottom: calc(100% + 8px);
  display: flex; align-items: center; gap: 8px;
  padding: 4px 4px 4px 12px; border-radius: 12px;
  background: var(--cv-toast-bg); color: var(--cv-on-toast);
  box-shadow: inset 0 0 0 1px var(--cv-bar-hairline), 0 8px 20px color-mix(in srgb, var(--cv-surface-toast) 24%, transparent);
  font: var(--cv-text-micro); white-space: nowrap; pointer-events: none;
  transform: translateX(calc(var(--cv-tip-x, 0px) - 50%));
  transition: transform var(--cv-fast) var(--cv-ease);
  animation: cv-tip-in var(--cv-fast) var(--cv-ease);
}
.cv-bar-tip[data-instant] { transition: none; }
.cv-bar-tip[hidden], .cv-bar-tip kbd[hidden] { display: none; }
.cv-bar-tip kbd {
  min-width: 20px; height: 20px; padding: 0 6px; border-radius: 8px;
  display: inline-grid; place-items: center;
  background: var(--cv-toast-key); color: var(--cv-on-toast); font: var(--cv-text-micro);
}
.cv-bar-tip:has(kbd[hidden]), .cv-bar-tip[data-keyless] { padding-right: 12px; }
/* In Motion the tip sits beside the bar, inside the bar's own band, so it is never in the video. */
.cv-motion-bar .cv-bar-tip { left: calc(100% + 8px); bottom: auto; top: 50%; transform: translateY(-50%); transition: none; gap: 4px; }
.cv-motion-bar .cv-bar-tip > span { margin-right: 4px; }
/* Save to opens where the bar is; the bar steps back while it is open. */
.cv-bar[data-away] { opacity: 0; transform: translateX(-50%) scale(0.96); pointer-events: none; }
/* A card at the bottom right sits above the bar's band while the bar is there, so they never overlap. */
.cv-layer > .cv-card { transition: opacity var(--cv-move) var(--cv-ease), transform var(--cv-move) var(--cv-ease), translate var(--cv-move) var(--cv-ease); }
.cv-layer:has(> .cv-capture-bar:not([data-away])) > .cv-card,
.cv-layer > .cv-card[data-raised] { translate: 0 -56px; }

/* Save to picker ------------------------------------------------------ */
/* One panel: what is being saved (a selection or a code block), the search, the spaces, the keys.
   A hairline inside the edge and a soft shadow, as the bar has, so it reads on light and dark pages.
   Rows 36 px, as the bar's buttons. */
.cv-picker {
  --cv-picker-line: color-mix(in srgb, var(--cv-text-primary) 10%, transparent);
  --cv-picker-row: 36px;
  position: absolute; width: 320px; display: flex; flex-direction: column;
  overflow: hidden;
  border-radius: 16px;
  background: var(--cv-surface-page);
  box-shadow: inset 0 0 0 1px var(--cv-picker-line), 0 16px 40px color-mix(in srgb, var(--cv-surface-toast) 32%, transparent), 0 2px 8px color-mix(in srgb, var(--cv-surface-toast) 16%, transparent);
  transform-origin: top left;
  animation: cv-pop var(--cv-move) var(--cv-ease);
}
/* At the bar, bottom centre, where the bar was. Once a key filters, its top holds still (SpacePicker.pin). */
.cv-picker[data-place="bar"] {
  left: 50%; bottom: 24px; transform: translateX(-50%);
  transform-origin: bottom center;
  animation: cv-pop-centre var(--cv-move) var(--cv-ease);
}
.cv-search {
  display: flex; align-items: center; gap: 8px;
  height: 48px; padding: 0 12px 0 16px; flex: none;
  box-shadow: inset 0 -1px 0 0 var(--cv-line-hairline);
  transition: box-shadow var(--cv-fast) var(--cv-ease);
}
.cv-search > .cv-icon { color: var(--cv-text-tertiary); transition: color var(--cv-fast) var(--cv-ease); }
/* Focus in the field (WCAG 2.4.7): the line under it turns 2 px and light, the glass lights up,
   and the caret blinks. Focus on the clear button or elsewhere puts the line back. */
.cv-search:has(input:focus) { box-shadow: inset 0 -2px 0 0 var(--cv-text-tertiary); }
.cv-search:has(input:focus) > .cv-icon { color: var(--cv-text-primary); }
.cv-search input:focus-visible { outline: none; }
.cv-search input {
  flex: 1; min-width: 0; height: 100%; padding: 0; border: 0; background: transparent;
  font: var(--cv-text-labelRegular); color: var(--cv-text-primary);
  caret-color: var(--cv-accent-blue-solid);
}
.cv-search input::placeholder { color: var(--cv-text-tertiary); }
/* Nothing to clear while the field is empty. */
.cv-search:has(input:placeholder-shown) .cv-clear { display: none; }
.cv-clear {
  /* A 24 px target (WCAG 2.5.8) around the 20 px circle. */
  width: 24px; height: 24px; padding: 2px; border-radius: 12px; flex: none;
  display: inline-flex; align-items: center; justify-content: center;
  background: var(--cv-surface-control); background-clip: content-box; color: var(--cv-text-secondary);
}
.cv-clear:hover { color: var(--cv-text-primary); }
/* Key caps: the esc hint in the field and the keys in the line at the bottom. */
.cv-picker-key {
  display: inline-grid; place-items: center; flex: none; vertical-align: middle;
  min-width: 20px; height: 20px; padding: 0 5px; border-radius: 6px;
  background: var(--cv-surface-control); color: var(--cv-text-secondary);
  font: var(--cv-text-micro); line-height: 20px; font-variant-numeric: tabular-nums;
}
.cv-esc { color: var(--cv-text-tertiary); }
.cv-list { display: flex; flex-direction: column; min-height: 0; }
.cv-options {
  display: flex; flex-direction: column; gap: 2px; margin: 0; padding: 6px; list-style: none;
  /* Seven rows and half of the next, which says there are more. */
  max-height: calc(7.5 * (var(--cv-picker-row) + 2px) + 10px);
  overflow-y: auto; overscroll-behavior: contain; scrollbar-width: thin;
}
.cv-option {
  display: flex; align-items: center; gap: 12px; flex: none;
  height: var(--cv-picker-row); padding: 0 12px 0 14px; border-radius: 10px;
  color: var(--cv-text-secondary); font: var(--cv-text-labelRegular);
  cursor: pointer;
  transition: background-color var(--cv-fast) var(--cv-ease), color var(--cv-fast) var(--cv-ease), transform var(--cv-fast) var(--cv-ease);
}
/* The lit row (the mouse over it, or the arrows on it): a soft fill, its words and count brighten. */
.cv-option[aria-selected="true"] { background: color-mix(in srgb, var(--cv-text-primary) 10%, transparent); color: var(--cv-text-primary); }
.cv-option:active { transform: scale(0.98); }
/* As Save to opens, its first rows arrive one after another, 24 ms apart. */
.cv-picker[data-stagger] .cv-option { animation: cv-row-in var(--cv-move) var(--cv-ease) both; }
.cv-picker[data-stagger] .cv-option:nth-child(2) { animation-delay: 24ms; }
.cv-picker[data-stagger] .cv-option:nth-child(3) { animation-delay: 48ms; }
.cv-picker[data-stagger] .cv-option:nth-child(4) { animation-delay: 72ms; }
.cv-picker[data-stagger] .cv-option:nth-child(5) { animation-delay: 96ms; }
.cv-picker[data-stagger] .cv-option:nth-child(n+6) { animation-delay: 120ms; }
.cv-option .cv-name { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
/* While searching, the letters that match stand out. */
.cv-option mark { background: none; color: var(--cv-text-primary); font-weight: 600; }
.cv-count { flex: none; font: var(--cv-text-labelRegular); font-variant-numeric: tabular-nums; color: var(--cv-text-tertiary); transition: color var(--cv-fast) var(--cv-ease); }
.cv-option[aria-selected="true"] .cv-count { color: var(--cv-text-secondary); }
/* The space's colour, as a small dot in a 16 px column, so names line up with the New space plus. */
.cv-space-dot { width: 16px; height: 16px; flex: none; display: inline-grid; place-items: center; }
.cv-space-dot::before { content: ""; width: 8px; height: 8px; border-radius: 4px; background: var(--cv-accent-blue-solid); }
.cv-space-dot[data-colour="green"]::before { background: var(--cv-accent-green-solid); }
.cv-space-dot[data-colour="orange"]::before { background: var(--cv-accent-orange-solid); }
.cv-space-dot[data-colour="pink"]::before { background: var(--cv-accent-pink-solid); }
.cv-space-dot[data-colour="purple"]::before { background: var(--cv-accent-purple-solid); }
.cv-space-dot[data-colour="red"]::before { background: var(--cv-accent-red-solid); }
.cv-space-dot[data-colour="teal"]::before { background: var(--cv-accent-teal-solid); }
.cv-space-dot[data-colour="yellow"]::before { background: var(--cv-accent-yellow-solid); }
.cv-space-dot[data-colour="indigo"]::before { background: var(--cv-accent-indigo-solid); }
.cv-space-dot[data-colour="neutral"]::before { background: var(--cv-text-tertiary); }
.cv-option-new .cv-icon { color: var(--cv-text-tertiary); }
.cv-option-new[aria-selected="true"] .cv-icon { color: var(--cv-text-primary); }
/* The folder icons elsewhere (Found on this page's space button) keep their colours. */
.cv-folder { color: var(--cv-accent-blue-solid); flex: none; }
.cv-folder[data-colour="green"] { color: var(--cv-accent-green-solid); }
.cv-folder[data-colour="orange"] { color: var(--cv-accent-orange-solid); }
.cv-folder[data-colour="pink"] { color: var(--cv-accent-pink-solid); }
.cv-folder[data-colour="purple"] { color: var(--cv-accent-purple-solid); }
.cv-folder[data-colour="red"] { color: var(--cv-accent-red-solid); }
.cv-folder[data-colour="teal"] { color: var(--cv-accent-teal-solid); }
.cv-folder[data-colour="yellow"] { color: var(--cv-accent-yellow-solid); }
.cv-folder[data-colour="indigo"] { color: var(--cv-accent-indigo-solid); }
.cv-folder[data-colour="neutral"] { color: var(--cv-text-secondary); }
/* The line at the bottom: what Return does on the left, the other keys on the right. */
.cv-list-footer {
  /* "Save to <space>" has the first line to itself, so a name is never cut for the keys; the keys
     take the second line, so the footer keeps one height while the lit row changes. */
  display: flex; flex-wrap: wrap; align-items: center; gap: 4px 12px; flex: none;
  min-height: 40px; padding: 8px 12px 8px 16px;
  border-top: 1px solid var(--cv-line-hairline);
  font: var(--cv-text-micro); color: var(--cv-text-tertiary);
}
.cv-list-footer:empty { display: none; }
.cv-list-footer > span { line-height: 20px; white-space: nowrap; }
.cv-list-save { flex: 1 1 100%; min-width: 0; overflow: hidden; text-overflow: ellipsis; }
/* Many number keys (1, 3, 4 … picks) wrap inside their line rather than run past the panel's edge. */
.cv-list-footer > .cv-list-keys { flex: 0 1 auto; min-width: 0; margin-left: auto; white-space: normal; text-align: right; }
.cv-list-empty { display: flex; align-items: center; justify-content: center; text-align: center; min-height: var(--cv-picker-row); padding: 8px 12px; font: var(--cv-text-caption); color: var(--cv-text-tertiary); }

/* Cards: progress, saved, errors ------------------------------------- */
.cv-card {
  position: absolute; right: 24px; bottom: 24px;
  width: 320px;
  display: flex; flex-direction: column; gap: 16px;
  padding: 20px;
  border-radius: 24px;
  border: 1px solid var(--cv-line-hairline);
  background: var(--cv-surface-page);
  box-shadow: var(--cv-shadow-panel);
  transform-origin: bottom right;
  animation: cv-slide-up var(--cv-slide) var(--cv-ease);
  transition: opacity var(--cv-move) var(--cv-ease), transform var(--cv-move) var(--cv-ease);
}
/* A card that takes another card's place mid save arrives with no entrance. */
.cv-card[data-instant] { animation: none; }
.cv-card[data-leaving] { opacity: 0; transform: translateY(16px) scale(0.98); }

/* Saved: the card becomes the receipt toast (its shape change is a FLIP in progress.ts). */
.cv-card[data-state="saved"] {
  width: 340px;
  padding: 12px; gap: 12px; border-radius: 20px;
}
.cv-body { display: flex; flex-direction: column; gap: 16px; }
/* The receipt line may take two lines rather than cut a word. */
.cv-card[data-state="saved"] .cv-sub { white-space: normal; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; }
.cv-card[data-state="saved"] .cv-title-row { gap: 12px; }
.cv-receipt-actions { display: flex; align-items: center; gap: 8px; }
.cv-dots { flex: 1; min-width: 0; display: flex; gap: 4px; padding-left: 4px; }
.cv-dot { width: 12px; height: 12px; border-radius: 6px; box-shadow: inset 0 0 0 1px var(--cv-line-hairline); }
.cv-btn-small { min-height: 32px; padding: 6px 12px; }
.cv-close-small { width: 24px; height: 24px; border-radius: 12px; align-self: flex-start; color: var(--cv-text-tertiary); }
/* The preview lifting off the page into the toast: one layer, transform and opacity only. */
.cv-ghost {
  position: fixed; margin: 0; z-index: 1; pointer-events: none;
  transform-origin: 0 0; will-change: transform, opacity;
  border-radius: 12px; object-fit: cover;
  box-shadow: var(--cv-shadow-panel);
}
.cv-saved-thumb[data-landing] { opacity: 0; }
.cv-saved-thumb { transition: opacity var(--cv-fast) var(--cv-ease); }
/* Closing: everything fades together instead of vanishing. */
[data-closing] { opacity: 0 !important; pointer-events: none !important; transition: opacity var(--cv-fast) var(--cv-ease) !important; }
.cv-picker[data-closing="shrink"], .cv-card[data-closing="shrink"] { scale: 0.98; transition: opacity var(--cv-fast) var(--cv-ease), scale var(--cv-fast) var(--cv-ease) !important; }
.cv-card[data-closing] { transform: translateY(12px); transition: opacity var(--cv-fast) var(--cv-ease), transform var(--cv-fast) var(--cv-ease), scale var(--cv-fast) var(--cv-ease) !important; }
.cv-hint-message { color: var(--cv-on-toast); }
.cv-saved-thumb {
  width: 48px; height: 48px; flex: none; overflow: hidden;
  display: inline-flex; align-items: center; justify-content: center;
  border-radius: 12px; border: 1px solid var(--cv-line-hairline);
  background: var(--cv-surface-raised); color: var(--cv-text-primary);
}
.cv-saved-thumb img { width: 100%; height: 100%; object-fit: cover; }
.cv-saved-thumb[data-kind="icon"] img, .cv-saved-thumb[data-kind="favicon"] img { width: 28px; height: 28px; object-fit: contain; }
.cv-saved-thumb .cv-aa-tile { font-size: 20px; font-weight: 600; line-height: 24px; }
.cv-saved-thumb .cv-chips { display: grid; grid-template-columns: 1fr 1fr; width: 100%; height: 100%; }
.cv-title-row { display: flex; align-items: center; gap: 12px; }
.cv-title-text { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 2px; }
.cv-headline { font: var(--cv-text-headline); letter-spacing: -0.11px; color: var(--cv-text-primary); }
.cv-sub { font: var(--cv-text-caption); color: var(--cv-text-tertiary); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
/* The save fill: one rounded bar, moved by transform alone (progress.ts), blue while saving and
   green once the save has landed. Then a check draws in beside the headline. */
.cv-meter { position: relative; height: 8px; border-radius: 4px; overflow: hidden; background: var(--cv-surface-control); }
.cv-meter-fill {
  /* No radius and no layer of its own: the track's clip rounds it, and whole pixel moves keep it seamless. */
  position: absolute; inset: 0;
  background: var(--cv-accent-blue-solid);
  transform: translateX(-100%);
  transition: background-color var(--cv-move) var(--cv-ease);
}
/* Green that holds at least 3:1 against the track and the card, in light and dark. */
.cv-card[data-fill="full"] .cv-meter-fill { background: var(--cv-accent-green-strong); }
.cv-meter-check {
  width: 28px; height: 28px; border-radius: 14px; flex: none;
  display: inline-flex; align-items: center; justify-content: center;
  background: var(--cv-accent-green-strong); color: var(--cv-surface-page);
  opacity: 0; transform: scale(0.6);
  transition: opacity var(--cv-fast) var(--cv-ease), transform var(--cv-slide) var(--cv-ease);
}
.cv-card[data-fill="full"] .cv-meter-check { opacity: 1; transform: none; }
.cv-wipe, .cv-wipe-in { display: inline-flex; line-height: 0; }
.cv-wipe { overflow: hidden; }
.cv-card[data-fill="full"] .cv-wipe { animation: cv-wipe var(--cv-slide) var(--cv-ease) 60ms both; }
.cv-card[data-fill="full"] .cv-wipe-in { animation: cv-wipe-in var(--cv-slide) var(--cv-ease) 60ms both; }
@keyframes cv-wipe { from { transform: translateX(-100%); } }
@keyframes cv-wipe-in { from { transform: translateX(100%); } }
.cv-parts { display: flex; flex-direction: column; gap: 8px; padding: 12px 0 0; border-top: 1px solid var(--cv-line-hairline); margin: 0; list-style: none; }
.cv-part { display: flex; align-items: center; gap: 12px; font: var(--cv-text-caption); color: var(--cv-text-primary); }
.cv-part > span:nth-child(2) { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.cv-part .cv-done { color: var(--cv-accent-green-strong); opacity: 0; transform: scale(0.6); transition: opacity var(--cv-fast) var(--cv-ease), transform var(--cv-move) var(--cv-ease); }
.cv-part[data-done] .cv-done { opacity: 1; transform: none; }
.cv-part[data-tone="info"] .cv-done { color: var(--cv-text-tertiary); }
.cv-part[data-kind="section"] > .cv-icon:first-child { color: var(--cv-accent-blue-solid); }
.cv-part[data-kind="fonts"] > .cv-icon:first-child { color: var(--cv-accent-indigo-solid); }
.cv-part[data-kind="colours"] > .cv-icon:first-child { color: var(--cv-accent-pink-solid); }
.cv-part[data-kind="motion"] > .cv-icon:first-child { color: var(--cv-accent-purple-solid); }
.cv-part[data-kind="image"] > .cv-icon:first-child { color: var(--cv-accent-green-solid); }
.cv-part[data-kind="page"] > .cv-icon:first-child { color: var(--cv-accent-orange-solid); }
.cv-part[data-kind="link"] > .cv-icon:first-child { color: var(--cv-accent-teal-solid); }

.cv-banner {
  display: flex; align-items: center; gap: 12px;
  padding: 12px;
  border-radius: 12px;
  border: 1px solid var(--cv-accent-blue-soft);
  background: var(--cv-accent-blue-tint);
}
.cv-banner .cv-icon { color: var(--cv-accent-blue-solid); }
.cv-banner[data-tone="error"] { border-color: var(--cv-accent-red-soft); background: var(--cv-accent-red-tint); }
.cv-banner[data-tone="error"] .cv-icon { color: var(--cv-accent-red-solid); }
.cv-banner-text { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 2px; }
.cv-banner-title { font: var(--cv-text-label); color: var(--cv-text-primary); }
.cv-banner-detail { font: var(--cv-text-caption); color: var(--cv-text-secondary); }
.cv-actions { display: flex; gap: 8px; justify-content: flex-end; }

/* Buttons ------------------------------------------------------------- */
.cv-btn {
  display: inline-flex; align-items: center; justify-content: center; gap: 6px;
  padding: 8px 16px; border-radius: 999px;
  font: var(--cv-text-label); letter-spacing: -0.28px; white-space: nowrap;
  min-height: 36px;
  transition: transform var(--cv-fast) var(--cv-ease), background-color var(--cv-fast) var(--cv-ease), opacity var(--cv-fast) var(--cv-ease);
}
.cv-btn:active:not(:disabled) { transform: scale(0.97); }
.cv-btn-primary { background: var(--cv-surface-inverse); color: var(--cv-text-on-inverse); }
.cv-btn-primary:disabled { opacity: 0.4; cursor: default; }
.cv-btn-secondary {
  background: var(--cv-surface-page); color: var(--cv-text-primary);
  border: 1px solid var(--cv-line-hairline); box-shadow: var(--cv-shadow-hairline);
}
.cv-btn-block { width: 100%; }

/* Found on this page --------------------------------------------------- */
.cv-panel {
  position: absolute; top: 0; right: 0; bottom: 0;
  width: 380px; max-width: 100vw;
  display: flex; flex-direction: column; gap: 16px;
  padding: 20px;
  background: var(--cv-surface-page);
  border-left: 1px solid var(--cv-line-hairline);
  box-shadow: -8px 0 30px color-mix(in srgb, var(--cv-surface-toast) 10%, transparent);
  overflow-y: auto;
  transition: transform var(--cv-slide) var(--cv-ease), opacity var(--cv-slide) var(--cv-ease);
}
.cv-panel[data-entering] { transform: translateX(24px); opacity: 0; }
.cv-panel-head { display: flex; align-items: center; gap: 12px; }
.cv-favicon { width: 24px; height: 24px; border-radius: 5px; flex: none; object-fit: cover; background: var(--cv-surface-raised); }
.cv-panel-title { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 1px; }
.cv-panel-title strong { font: var(--cv-text-callout); color: var(--cv-text-primary); }
.cv-panel-title span { font: var(--cv-text-caption); color: var(--cv-text-tertiary); }
.cv-close {
  width: 32px; height: 32px; border-radius: 8px; flex: none;
  display: inline-flex; align-items: center; justify-content: center;
  color: var(--cv-text-secondary);
}
.cv-close:hover, .cv-close:focus-visible { background: var(--cv-surface-raised); }
.cv-close, .cv-space-button, .cv-clear { transition: background-color var(--cv-fast) var(--cv-ease), transform var(--cv-fast) var(--cv-ease); }
.cv-close:active, .cv-space-button:active, .cv-clear:active { transform: scale(0.97); }
.cv-group { display: flex; flex-direction: column; gap: 4px; }
.cv-group-title { font: var(--cv-text-label); color: var(--cv-text-secondary); margin: 0 0 4px; }
.cv-font-row {
  display: flex; align-items: center; gap: 12px; width: 100%; text-align: left;
  padding: 8px 12px; border-radius: 12px;
  background: var(--cv-surface-raised);
}
.cv-check {
  width: 20px; height: 20px; border-radius: 6px; flex: none;
  display: inline-flex; align-items: center; justify-content: center;
  border: 1.5px solid var(--cv-line-strong);
  color: var(--cv-on-solid);
}
.cv-check .cv-icon { visibility: hidden; }
[aria-checked="true"] > .cv-check { background: var(--cv-accent-blue-solid); border-color: var(--cv-accent-blue-solid); }
[aria-checked="true"] > .cv-check .cv-icon { visibility: visible; }
/* A colour turned off steps back, so what will be saved is clear. */
.cv-swatch[aria-pressed="false"] { opacity: 0.35; transform: scale(0.92); }
.cv-aa { font-size: 20px; font-weight: 600; line-height: 24px; width: 30px; flex: none; color: var(--cv-text-primary); overflow: hidden; }
.cv-font-text { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 1px; }
.cv-font-text strong { font: var(--cv-text-label); color: var(--cv-text-primary); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.cv-font-text span { font: var(--cv-text-caption); color: var(--cv-text-tertiary); }
.cv-swatches { display: flex; flex-wrap: wrap; gap: 8px 4px; }
.cv-swatch-item { display: inline-flex; flex-direction: column; align-items: center; gap: 4px; width: 56px; }
.cv-swatch-hex { font: var(--cv-text-micro); color: var(--cv-text-tertiary); font-variant-numeric: tabular-nums; }
.cv-swatch {
  width: 36px; height: 36px; border-radius: 8px; padding: 4px;
  transition: transform var(--cv-fast) var(--cv-ease), opacity var(--cv-fast) var(--cv-ease);
  display: inline-flex; align-items: flex-end; justify-content: flex-end;
  border: 1px solid color-mix(in srgb, var(--cv-text-primary) 8%, transparent);
}
.cv-swatch .cv-tickmark {
  width: 14px; height: 14px; border-radius: 7px;
  display: inline-flex; align-items: center; justify-content: center;
  background: var(--cv-surface-page); color: var(--cv-accent-blue-solid);
  visibility: hidden;
}
.cv-swatch[aria-pressed="true"] .cv-tickmark { visibility: visible; }
.cv-spacer { flex: 1; min-height: 8px; }
.cv-save-to { display: flex; align-items: center; gap: 8px; position: relative; }
.cv-save-to > span { flex: 1; font: var(--cv-text-labelRegular); color: var(--cv-text-secondary); }
.cv-space-button {
  display: inline-flex; align-items: center; gap: 8px;
  min-height: 32px; padding: 4px 12px; border-radius: 12px;
  border: 1px solid var(--cv-line-hairline);
  font: var(--cv-text-label); color: var(--cv-text-primary);
}
.cv-space-button .cv-chevron { color: var(--cv-text-secondary); }
.cv-popover { position: absolute; right: 0; bottom: calc(100% + 8px); width: 320px; z-index: 1; }
.cv-empty-note { font: var(--cv-text-caption); color: var(--cv-text-tertiary); }

/* How it works ------------------------------------------------------------ */
.cv-scrim {
  position: absolute; inset: 0;
  display: flex; align-items: center; justify-content: center;
  padding: 24px;
  background: var(--cv-scrim);
}
.cv-dialog {
  width: 760px; max-width: 100%; max-height: 100%; overflow-y: auto;
  display: flex; flex-direction: column; align-items: center; gap: 24px;
  padding: 32px;
  animation: cv-rise var(--cv-move) var(--cv-ease);
  border-radius: 24px;
  background: var(--cv-surface-page);
  box-shadow: var(--cv-shadow-panel);
  text-align: center;
}
.cv-dialog h2 { margin: 0; font: var(--cv-text-title); letter-spacing: -0.32px; color: var(--cv-text-primary); }
.cv-dialog p { margin: 0; }
.cv-lead { font: var(--cv-text-body); color: var(--cv-text-secondary); }
.cv-steps { display: flex; gap: 16px; width: 100%; text-align: left; }
.cv-step { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 12px; }
.cv-illus { position: relative; height: 120px; border-radius: 14px; background: var(--cv-surface-raised); overflow: hidden; }
.cv-step-title { display: flex; align-items: center; gap: 8px; font: var(--cv-text-callout); color: var(--cv-text-primary); }
.cv-step-num {
  width: 24px; height: 24px; border-radius: 12px; flex: none;
  display: inline-flex; align-items: center; justify-content: center;
  background: var(--cv-surface-inverse); color: var(--cv-text-on-inverse); font: var(--cv-text-micro);
}
.cv-step-text { font: var(--cv-text-labelRegular); color: var(--cv-text-secondary); }
.cv-mini-cards { position: absolute; left: 50%; top: 28px; transform: translateX(-50%); display: flex; gap: 8px; }
.cv-mini-card { width: 54px; height: 64px; border-radius: 8px; background: var(--cv-surface-page); }
.cv-mini-card[data-active] { border: 2px solid var(--cv-accent-blue-solid); background: var(--cv-accent-blue-tint); animation: cv-how-outline 4s var(--cv-ease) infinite; }
.cv-mini-cursor { position: absolute; left: calc(50% + 1px); top: 66px; width: 28px; height: 28px; animation: cv-how-cursor 4s var(--cv-ease) infinite; }
.cv-mini-space {
  position: absolute; left: 50%; top: 28px; transform: translateX(-50%);
  display: flex; align-items: center; gap: 6px; padding: 5px 10px 5px 8px; border-radius: 10px;
  background: var(--cv-surface-page); font: var(--cv-text-caption); color: var(--cv-text-primary); white-space: nowrap;
  animation: cv-how-drop 4s var(--cv-ease) infinite;
}
.cv-mini-bar {
  position: absolute; left: 50%; top: 72px; transform: translateX(-50%);
  display: flex; gap: 3px; padding: 4px; border-radius: 14px; background: var(--cv-toast-bg);
}
.cv-mini-bar span { padding: 5px 9px; border-radius: 10px; font: var(--cv-text-micro); color: var(--cv-on-toast); white-space: nowrap; }
.cv-mini-bar span:first-child { background: var(--cv-toast-pill-bg); color: var(--cv-toast-pill-text); }
.cv-thumbs { position: absolute; left: 50%; top: 30px; transform: translateX(-50%); display: flex; gap: 4px; }
.cv-thumb { width: 56px; height: 36px; border-radius: 6px; overflow: hidden; background: var(--cv-surface-page); line-height: 0; animation: cv-how-fan 4s var(--cv-ease) infinite; }
.cv-thumb:first-child { --cv-fan: 6px; }
.cv-thumb:last-child { --cv-fan: -6px; }
/* How it works, as a gentle loop: the pointer glides onto the middle card, its outline shows,
   the space chip drops in, the saved thumbs fan out. Transform and opacity only. */
@keyframes cv-how-cursor { 0%, 10% { transform: translate(48px, 26px); opacity: 0; } 35%, 80% { transform: none; opacity: 1; } 100% { transform: none; opacity: 0; } }
@keyframes cv-how-outline { 0%, 30% { opacity: 0; } 42%, 88% { opacity: 1; } 100% { opacity: 0; } }
@keyframes cv-how-drop { 0%, 20% { transform: translate(-50%, -8px); opacity: 0; } 36%, 86% { transform: translateX(-50%); opacity: 1; } 100% { transform: translateX(-50%); opacity: 0; } }
@keyframes cv-how-fan { 0%, 30% { transform: translateX(var(--cv-fan, 0)); } 50%, 100% { transform: none; } }
.cv-thumb svg { width: 56px; height: 35px; }
.cv-stripes { display: flex; height: 35px; }
.cv-stripes span { flex: 1; }
.cv-copy-chip {
  position: absolute; left: 50%; top: 80px; transform: translateX(-50%);
  display: flex; align-items: center; gap: 5px; padding: 5px 10px 5px 8px; border-radius: 12px;
  background: var(--cv-surface-inverse); color: var(--cv-text-on-inverse); font: var(--cv-text-micro); white-space: nowrap;
}
.cv-shortcuts { display: flex; flex-wrap: wrap; justify-content: center; gap: 16px; padding: 8px 16px; border-radius: 12px; background: var(--cv-surface-raised); }
.cv-shortcut { display: flex; align-items: center; gap: 6px; font: var(--cv-text-caption); color: var(--cv-text-secondary); }
.cv-kbd {
  padding: 1px 5px; border-radius: 5px;
  border: 1px solid var(--cv-line-hairline); background: var(--cv-surface-raised);
  font: var(--cv-text-micro); color: var(--cv-text-tertiary);
}
.cv-buttons { display: flex; gap: 8px; }

/* Every shortcut: the ? sheet over the page, and the same list in How it works. */
.cv-keys-scrim { background: color-mix(in srgb, var(--cv-scrim) 60%, transparent); }
.cv-keys-sheet {
  width: 640px; max-width: 100%; max-height: 100%; overflow-y: auto;
  display: flex; flex-direction: column; gap: 16px; padding: 24px;
  border-radius: 20px; background: var(--cv-surface-page); box-shadow: var(--cv-shadow-panel);
  animation: cv-rise var(--cv-move) var(--cv-ease);
}
.cv-keys-head { display: flex; align-items: center; justify-content: space-between; gap: 16px; }
.cv-keys-head h2 { margin: 0; font: var(--cv-text-callout); color: var(--cv-text-primary); }
.cv-keys-groups { display: grid; grid-template-columns: repeat(auto-fill, minmax(180px, 1fr)); gap: 16px 24px; text-align: left; width: 100%; }
.cv-keys-title { margin: 0 0 8px; font: var(--cv-text-micro); color: var(--cv-text-tertiary); }
.cv-keys-list { margin: 0; padding: 0; list-style: none; display: flex; flex-direction: column; gap: 6px; }
.cv-keys-row { display: flex; align-items: center; gap: 8px; font: var(--cv-text-caption); color: var(--cv-text-secondary); }
.cv-keys-caps { display: inline-flex; align-items: center; gap: 4px; flex: none; }
.cv-keys-join { font: var(--cv-text-micro); color: var(--cv-text-tertiary); }
.cv-how-keys { width: 100%; text-align: left; }
.cv-how-keys > summary { cursor: pointer; font: var(--cv-text-caption); color: var(--cv-text-secondary); text-align: center; list-style-position: inside; }
.cv-how-keys[open] > summary { margin-bottom: 16px; }
.cv-fineprint { font: var(--cv-text-caption); color: var(--cv-text-tertiary); }

/* Save to for a selection or a code block: the kind, the text, Save as, results. The top of the panel, above the search. */
.cv-picker-head {
  display: flex; flex-direction: column; gap: 8px; padding: 16px 16px 12px; flex: none;
  border-bottom: 1px solid var(--cv-line-hairline);
}
.cv-kind-chip {
  align-self: flex-start; display: inline-flex; align-items: center; gap: 6px;
  padding: 2px 8px 2px 6px; border-radius: 999px;
  background: var(--cv-surface-raised); color: var(--cv-text-secondary);
  font: var(--cv-text-micro); text-transform: uppercase; letter-spacing: 0.04em;
}
.cv-kind-chip[data-kind="prompt"] .cv-icon { color: var(--cv-accent-yellow-solid); }
.cv-kind-chip[data-kind="code"] .cv-icon { color: var(--cv-accent-blue-solid); }
.cv-excerpt {
  margin: 0; font: var(--cv-text-caption); color: var(--cv-text-secondary);
  display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden;
  white-space: pre-wrap; overflow-wrap: anywhere;
}
.cv-excerpt[data-kind="code"] { font: ${CODE_FONT}; -webkit-line-clamp: 3; }
.cv-save-as { display: flex; align-items: center; gap: 8px; font: var(--cv-text-caption); color: var(--cv-text-tertiary); }
.cv-segments { display: inline-flex; padding: 2px; gap: 2px; border-radius: 999px; background: var(--cv-surface-control); }
.cv-segment { min-height: 24px; padding: 2px 12px; border-radius: 999px; font: var(--cv-text-caption); color: var(--cv-text-secondary); }
.cv-segment[aria-checked="true"] { background: var(--cv-surface-page); color: var(--cv-text-primary); box-shadow: var(--cv-shadow-hairline); }
.cv-results { display: flex; align-items: center; gap: 8px; font: var(--cv-text-caption); color: var(--cv-text-secondary); cursor: pointer; }
.cv-results input { width: 16px; height: 16px; margin: 0; accent-color: var(--cv-accent-blue-solid); }
.cv-results-thumbs { display: inline-flex; gap: 4px; margin-left: auto; }
.cv-results-thumbs img, .cv-results-thumbs .cv-thumb-empty { width: 40px; height: 40px; border-radius: 8px; object-fit: cover; border: 1px solid var(--cv-line-hairline); }
.cv-results-thumbs .cv-thumb-empty { display: block; background: var(--cv-surface-control); }
.cv-link { align-self: flex-start; min-height: 24px; font: var(--cv-text-caption); color: var(--cv-accent-blue-text); text-decoration: underline; text-underline-offset: 2px; }
.cv-saved-thumb .cv-text-tile { padding: 4px; font: var(--cv-text-micro); color: var(--cv-text-secondary); overflow: hidden; line-height: 1.2; }
.cv-saved-thumb .cv-code-tile { display: flex; flex-direction: column; align-items: center; gap: 2px; font: 400 10px/1.2 ${CODE_FONT_FAMILY}; color: var(--cv-accent-blue-solid); }

/* Motion ---------------------------------------------------------------- */
@keyframes cv-fade { from { opacity: 0; } }
@keyframes cv-rise { from { opacity: 0; transform: translateY(8px) scale(0.98); } }
@keyframes cv-rise-bar { from { opacity: 0; transform: translate(-50%, 12px); } }
@keyframes cv-rise-centre { from { opacity: 0; transform: translate(-50%, 8px); } }
@keyframes cv-slide-up { from { opacity: 0; transform: translateY(16px); } }
@keyframes cv-pop { from { opacity: 0; transform: translateY(6px) scale(0.96); } }
@keyframes cv-pop-centre { from { opacity: 0; transform: translate(-50%, 6px) scale(0.96); } }
@keyframes cv-row-in { from { opacity: 0; transform: translateY(4px); } }
@keyframes cv-menu-in { from { opacity: 0; translate: 0 6px; scale: 0.96; } }
@keyframes cv-tip-in { from { opacity: 0; translate: 0 4px; } }

/* Reduced motion: things fade, nothing moves or scales. */
@media (prefers-reduced-motion: reduce) {
  .cv-hl, .cv-label, .cv-hint, .cv-bar, .cv-picker, .cv-card, .cv-card[data-state="saved"], .cv-dialog, .cv-keys-sheet, .cv-bar-menu, .cv-bar-tip, .cv-picker[data-stagger] .cv-option { animation-name: cv-fade !important; }
  .cv-picker[data-stagger] .cv-option { animation-delay: 0ms !important; }
  .cv-card[data-instant] { animation: none !important; }
  .cv-hl, .cv-card, .cv-panel, .cv-part .cv-done, .cv-btn, .cv-swatch, .cv-meter-check, .cv-bar button, .cv-option, .cv-close, .cv-space-button, .cv-clear, .cv-layer > .cv-card { transition-property: opacity, background-color, border-color, color !important; }
  .cv-card[data-leaving], .cv-card[data-closing], .cv-panel[data-entering], .cv-part .cv-done, .cv-meter-check { transform: none; }
  .cv-btn:active, .cv-bar button:active, .cv-option:active, .cv-close:active, .cv-space-button:active, .cv-clear:active { transform: none; }
  .cv-bar-modes:has(> button[aria-pressed="true"]:active) > .cv-bar-pill { scale: none; }
  /* The pill and the tip move at once; the save fill does not animate; the check simply shows. */
  .cv-bar-pill, .cv-bar-tip { transition: opacity var(--cv-fast) var(--cv-ease) !important; }
  .cv-meter-fill { transition: none; }
  .cv-card[data-fill="full"] .cv-wipe, .cv-card[data-fill="full"] .cv-wipe-in { animation: none; }
  .cv-bar[data-closing] { transform: translateX(-50%); }
  .cv-picker[data-closing="shrink"], .cv-card[data-closing="shrink"] { scale: none; }
  .cv-mini-card[data-active], .cv-mini-cursor, .cv-mini-space, .cv-thumb { animation: none !important; }
  .cv-bar[data-away] { transform: translateX(-50%); }
}
`;

export const OVERLAY_CSS = [
  tokensForShadow(),
  DERIVED_TOKENS(':host', ':host(:not([data-theme="light"]))', ':host([data-theme="dark"])'),
  COMPONENTS,
].join('\n');
