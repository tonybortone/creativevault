// The consent screen the popup shows before the extension reads any page:
// what it reads and keeps, where it goes, and an affirmative Agree.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { PRIVACY_URL, consentView } from '../../src/popup/view';
import { CONSENT_VERSION, consented, getSettings } from '../../src/shared/storage';

const repoFile = (path: string) => readFileSync(fileURLToPath(new URL(`../../../../${path}`, import.meta.url)), 'utf8');

describe('the consent screen', () => {
  const view = consentView();
  const words = [view.title, ...view.points.map((p) => p.text), view.privacy.label, view.question, view.agree, view.decline].join(' ');

  it('names what it reads and keeps, when, and where it goes', () => {
    for (const kept of ['text', 'HTML', 'CSS', 'pictures', 'fonts', 'screenshot of the page', 'recording', 'icon, address and title']) expect(words).toContain(kept);
    expect(words).toMatch(/only after you start capturing/);
    // The list of open tabs Chrome gives before a long screenshot, as PRIVACY.md says.
    expect(words).toMatch(/checks your open tabs for DevTools and keeps nothing from them/);
    expect(repoFile('PRIVACY.md')).toMatch(/Chrome's answer lists your open tabs, and the extension keeps nothing from it/);
    expect(words).toMatch(/CreativeVault app on this Mac/);
    expect(words).toMatch(/Nothing you save is sent to DesignCheer or anyone else/);
  });

  it('asks for an affirmative choice, and offers a way out that agrees to nothing', () => {
    expect(view.agree).toBe('Agree');
    expect(view.decline).toBe('Not now');
    expect(view.question).toMatch(/^Do you agree/);
  });

  it('links the same privacy policy as the Chrome Web Store listing', () => {
    expect(view.privacy.url).toBe(PRIVACY_URL);
    expect(PRIVACY_URL).toBe('https://github.com/tonybortone/creativevault/blob/main/PRIVACY.md');
    expect(repoFile('docs/chrome-web-store.md')).toContain(PRIVACY_URL);
  });

  it('writes no dashes, as every text in the project', () => {
    expect(words).not.toMatch(/[\u2012-\u2015]| - /);
  });

  it('says how pictures and fonts are fetched, and that settings stay in Chrome, as PRIVACY.md does', () => {
    expect(words).toMatch(/downloads those pictures, fonts and styles again from the site or its image and font hosts, without your cookies/);
    expect(words).toMatch(/a few settings stay in Chrome/);
    const policy = repoFile('PRIVACY.md');
    expect(policy).toMatch(/carry none of your cookies/);
    expect(policy).toMatch(/address, title and icon of the page/);
    expect(policy).toMatch(/consent screen/);
  });

  it('keeps four short points, so the screen fits the popup without scrolling', () => {
    expect(view.points).toHaveLength(4);
    for (const point of view.points) expect(point.text.length).toBeLessThanOrEqual(180);
  });
});

describe('the stored consent', () => {
  it('counts only an Agree to this version of the screen or a later one', () => {
    expect(CONSENT_VERSION).toBeGreaterThanOrEqual(1);
    expect(consented({ consent: null })).toBe(false);
    expect(consented({ consent: CONSENT_VERSION - 1 })).toBe(false);
    expect(consented({ consent: CONSENT_VERSION })).toBe(true);
    expect(consented({ consent: CONSENT_VERSION + 1 })).toBe(true);
    // Anything else in storage counts as no.
    for (const odd of [true, '1', {}, Number.NaN]) expect(consented({ consent: odd as never })).toBe(false);
  });

  it('starts with no consent after a fresh install, and keeps the other settings apart', async () => {
    const stored: Record<string, unknown> = {};
    const real = (globalThis as { chrome?: unknown }).chrome;
    (globalThis as { chrome?: unknown }).chrome = {
      storage: { local: { get: async (keys: string[]) => Object.fromEntries(keys.filter((k) => k in stored).map((k) => [k, stored[k]])) } },
    };
    try {
      expect(await getSettings()).toEqual({ firstRunDone: false, lastSpace: null, consent: null });
      stored.consent = CONSENT_VERSION;
      expect(consented(await getSettings())).toBe(true);
    } finally {
      (globalThis as { chrome?: unknown }).chrome = real;
    }
  });
});
