// What the mini popup shows for a state, as plain data. One card for the page
// in front: its name and mark, a status line with a dot, then either Start
// capturing or a short note with a hint and at most one action. Under the card,
// the library link and the free saves. main.ts draws it; the unit tests read it.

import { describeHostError } from '@creativevault/core';
import type { PopupState } from '../shared/messages';
import { plural } from '../ui/dom';

/** What the one action does. */
export type PopupAction = 'open-extensions' | 'open-extension-details' | 'open-library';
export type NoteAction = { label: string; does: PopupAction } | null;

export interface PopupView {
  /** The card's heading: the site, or what kind of page this is, and the mark beside it. */
  site: { title: string; mark: 'favicon' | 'info' | 'app'; favicon: string | null };
  /** Under the heading, with its dot. */
  status: { tone: 'ok' | 'warn' | 'info'; text: string };
  /** "3 free saves left", only when few are left. */
  freeSaves: string | null;
  /** Start capturing, or a note in its place: one line, an optional hint, at most one action. */
  main:
    | { kind: 'start'; shortcut: string | null }
    | { kind: 'note'; testid: 'host-warning' | 'cannot-capture'; text: string; hint: string | null; action: NoteAction };
  /** The "?" (How it works), only where the page can show it. */
  help: boolean;
  /** The gear and Open library, only when CreativeVault is on this Mac. */
  app: boolean;
}

/** Free saves shown only when this many or fewer are left. */
const FEW_SAVES = 5;

/**
 * True when CreativeVault is on this Mac, so a link to it opens: it answered,
 * or it is there but did not answer this time. Not when it is missing, or when
 * this copy of the extension is not the one it lets in.
 */
export function appThere(state: PopupState): boolean {
  return state.host.ok || !['not_installed', 'other_copy'].includes(state.host.error.code);
}

function hostStatus(code: string): string {
  if (code === 'not_installed') return 'App not found';
  if (code === 'not_allowed' || code === 'other_copy') return 'App not connected';
  if (code === 'library_missing') return 'Setup not finished';
  if (code.startsWith('update_')) return 'Update needed';
  return 'App not answering';
}

/** How to go on from a page that can't be captured. */
function elsewhere(shortcut: string | null): string {
  return shortcut ? `Open any website, then press ${shortcut}.` : 'Open any website, then click this icon.';
}

/** The popup for a state and the picker's shortcut as Chrome shows it (null when none is set). */
export function popupView(state: PopupState, shortcut: string | null): PopupView {
  const app = appThere(state);
  const site = { title: state.domain || 'This tab', mark: 'favicon' as const, favicon: state.favicon };

  // Pages Chrome keeps to itself: calm, never a warning. Right after installing,
  // the page in front is usually chrome://extensions: there it says CreativeVault is ready.
  if (!state.capturable) {
    if (state.firstRun || /^chrome:\/\/extensions/.test(state.url)) {
      return {
        site: { title: 'CreativeVault is ready', mark: 'app', favicon: null },
        status: { tone: 'ok', text: 'Installed' },
        freeSaves: null,
        main: { kind: 'note', testid: 'cannot-capture', text: 'Chrome’s own pages can’t be captured.', hint: elsewhere(shortcut), action: null },
        help: false,
        app,
      };
    }
    const [title, ...rest] = (state.reason ?? 'This page can’t be captured.').split('. ');
    const file = state.url.startsWith('file:');
    return {
      site: { title: title!.replace(/\.$/, ''), mark: 'info', favicon: null },
      status: { tone: 'info', text: 'Can’t capture here' },
      freeSaves: null,
      main: {
        kind: 'note',
        testid: 'cannot-capture',
        text: rest.join('. ') || 'Open a normal website and try again.',
        hint: file ? null : elsewhere(shortcut),
        action: file ? { label: 'Open extension settings', does: 'open-extension-details' } : null,
      },
      help: false,
      app,
    };
  }

  if (!state.host.ok) {
    const code = state.host.error.code;
    const words = describeHostError({ code, message: '' });
    const action: NoteAction =
      code === 'other_copy' ? { label: 'Open Chrome extensions', does: 'open-extensions' } : app && !code.startsWith('update_extension') ? { label: 'Open CreativeVault', does: 'open-library' } : null;
    // Another copy of the extension: its own words, as the title alone would not say which.
    const text = code === 'other_copy' ? 'This copy isn’t the one CreativeVault knows.' : words.title;
    return { site, status: { tone: 'warn', text: hostStatus(code) }, freeSaves: null, main: { kind: 'note', testid: 'host-warning', text, hint: null, action }, help: true, app };
  }

  const left = state.host.freeSavesLeft;
  if (left === 0) {
    return {
      site,
      status: { tone: 'warn', text: 'Free saves used' },
      freeSaves: null,
      main: {
        kind: 'note',
        testid: 'host-warning',
        text: describeHostError({ code: 'trial_ended', message: '' }).title,
        hint: null,
        action: app ? { label: 'Open CreativeVault', does: 'open-library' } : null,
      },
      help: true,
      app,
    };
  }
  return {
    site,
    status: { tone: 'ok', text: 'Ready to capture' },
    freeSaves: typeof left === 'number' && left <= FEW_SAVES ? `${plural(left, 'free save', 'free saves')} left` : null,
    main: { kind: 'start', shortcut },
    help: true,
    app,
  };
}
