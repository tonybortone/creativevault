// What the mini popup shows for a state, as plain data: one status line, then
// either the Start capturing button or one line saying what is wrong with at
// most one action, and the links. main.ts draws it; the unit tests read it.

import { describeHostError } from '@creativevault/core';
import type { PopupState } from '../shared/messages';
import { plural } from '../ui/dom';

/** What the one action does. */
export type PopupAction = 'open-extensions' | 'open-library';
export type NoteAction = { label: string; does: PopupAction } | null;

export interface PopupView {
  /** The footer's status, at the left, with its dot. */
  status: { tone: 'ok' | 'warn' | 'info'; text: string };
  /** "3 free saves left", only when few are left. */
  freeSaves: string | null;
  /** Start capturing, or the line that takes its place, with at most one action. */
  main: { kind: 'start'; shortcut: string | null } | { kind: 'note'; testid: 'host-warning' | 'cannot-capture'; text: string; action: NoteAction };
  /** The "?" (How it works), only where the page can show it. */
  help: boolean;
  /** The gear and Open library ↗, only when CreativeVault is on this Mac. */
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

/** The popup for a state and the picker's shortcut as Chrome shows it (null when none is set). */
export function popupView(state: PopupState, shortcut: string | null): PopupView {
  const app = appThere(state);

  // Pages Chrome keeps to itself: calm, never a warning. Right after installing,
  // the page in front is usually chrome://extensions: there it says CreativeVault is ready.
  if (!state.capturable) {
    const ready = state.firstRun || /^chrome:\/\/extensions/.test(state.url);
    const [title, ...rest] = (state.reason ?? 'This page can’t be captured.').split('. ');
    return {
      status: { tone: 'info', text: ready ? 'CreativeVault is ready' : title!.replace(/\.$/, '') },
      freeSaves: null,
      main: {
        kind: 'note',
        testid: 'cannot-capture',
        text: ready ? (shortcut ? `Open any website and press ${shortcut}.` : 'Open any website and click this icon there.') : rest.join('. ') || 'Open a normal website and try again.',
        action: null,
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
    return { status: { tone: 'warn', text: hostStatus(code) }, freeSaves: null, main: { kind: 'note', testid: 'host-warning', text, action }, help: true, app };
  }

  const left = state.host.freeSavesLeft;
  if (left === 0) {
    return {
      status: { tone: 'warn', text: 'Free saves used' },
      freeSaves: null,
      main: { kind: 'note', testid: 'host-warning', text: describeHostError({ code: 'trial_ended', message: '' }).title, action: app ? { label: 'Open CreativeVault', does: 'open-library' } : null },
      help: true,
      app,
    };
  }
  return {
    status: { tone: 'ok', text: `Ready on ${state.domain}` },
    freeSaves: typeof left === 'number' && left <= FEW_SAVES ? `${plural(left, 'free save', 'free saves')} left` : null,
    main: { kind: 'start', shortcut },
    help: true,
    app,
  };
}
