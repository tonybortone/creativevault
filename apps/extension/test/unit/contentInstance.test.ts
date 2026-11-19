// @vitest-environment happy-dom
// The content script once per page, and a new one after the extension was
// reloaded or updated: the old copy's line to Chrome is cut, so the new one
// takes the page over and the old one's UI goes.

import { TAKEOVER_EVENT, contextInvalidated, linkAlive, oldCopyLeft, takeOver } from '../../src/content/instance';

type Win = Window & { __creativevault?: unknown };

describe('the content script on a page', () => {
  beforeEach(() => {
    document.body.innerHTML = '';
    delete (window as Win).__creativevault;
  });

  it('runs on a page that has none', () => {
    const me = { alive: () => true };
    expect(takeOver(window as Win, me)).toBe(true);
    expect((window as Win).__creativevault).toBe(me);
  });

  it('does not run twice next to a live copy', () => {
    const live = { alive: () => true };
    (window as Win).__creativevault = live;
    const host = document.createElement('div');
    host.setAttribute('data-creativevault', '');
    document.body.append(host);
    expect(takeOver(window as Win, { alive: () => true })).toBe(false);
    expect((window as Win).__creativevault).toBe(live);
    expect(host.isConnected).toBe(true);
  });

  it('takes over from a copy whose extension was reloaded: its UI goes, and it hears it should stop', () => {
    (window as Win).__creativevault = { alive: () => false };
    const host = document.createElement('div');
    host.setAttribute('data-creativevault', '');
    document.body.append(host);
    const heard: string[] = [];
    document.addEventListener(TAKEOVER_EVENT, () => heard.push('takeover'));
    const me = { alive: () => true };
    expect(takeOver(window as Win, me)).toBe(true);
    expect(host.isConnected).toBe(false);
    expect(heard).toEqual(['takeover']);
    expect((window as Win).__creativevault).toBe(me);
  });

  it('takes over from a copy Chrome left in another isolated world, which left nothing on this window', () => {
    const host = document.createElement('div');
    host.setAttribute('data-creativevault', '');
    document.body.append(host);
    const heard: string[] = [];
    document.addEventListener(TAKEOVER_EVENT, () => heard.push('takeover'));
    expect(takeOver(window as Win, { alive: () => true })).toBe(true);
    expect(host.isConnected).toBe(false);
    expect(heard).toEqual(['takeover']);
  });

  it('takes over from a copy of an older build, which only left true behind', () => {
    (window as Win).__creativevault = true;
    expect(takeOver(window as Win, { alive: () => true })).toBe(true);
  });

  it('a copy that hears it should stop and takes its UI away leaves nothing behind', () => {
    const host = document.createElement('div');
    host.setAttribute('data-creativevault', '');
    document.body.append(host);
    const listener = () => host.remove();
    document.addEventListener(TAKEOVER_EVENT, listener);
    expect(takeOver(window as Win, { alive: () => true })).toBe(true);
    document.removeEventListener(TAKEOVER_EVENT, listener);
    expect(oldCopyLeft()).toBe(false);
  });

  it('a copy from a build before the takeover (814176c or earlier) keeps its UI up: it may still hold the page’s clicks', () => {
    // It never hears the takeover, so its UI is still there afterwards: it was in use when the extension was updated.
    const host = document.createElement('div');
    host.setAttribute('data-creativevault', '');
    document.body.append(host);
    expect(takeOver(window as Win, { alive: () => true })).toBe(true);
    expect(host.isConnected).toBe(false);
    expect(oldCopyLeft()).toBe(true);
  });

  it('an old copy that was idle, with no UI on the page, is no trouble', () => {
    (window as Win).__creativevault = true;
    expect(takeOver(window as Win, { alive: () => true })).toBe(true);
    expect(oldCopyLeft()).toBe(false);
  });

  it('knows a cut line when it sees one', () => {
    expect(contextInvalidated(new Error('Extension context invalidated.'))).toBe(true);
    expect(contextInvalidated('Error: Extension context invalidated.')).toBe(true);
    expect(contextInvalidated(new Error('Could not establish connection. Receiving end does not exist.'))).toBe(false);
    expect(linkAlive({ id: 'mlpepodlbdlfobmbcnfmamochhhnohgg' })).toBe(true);
    // Chrome leaves chrome.runtime in place with no id once the extension was reloaded.
    expect(linkAlive({ id: undefined })).toBe(false);
    expect(linkAlive(undefined)).toBe(false);
    expect(
      linkAlive({
        get id(): string {
          throw new Error('Extension context invalidated.');
        },
      }),
    ).toBe(false);
  });
});
