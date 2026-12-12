// Who may ask the background for what, and which saves it passes on.

import { createSave } from '@creativevault/core';
import { checkSave, senderAllowed } from '../../src/background/senders';

const ID = 'mlpepodlbdlfobmbcnfmamochhhnohgg';
const POPUP = `chrome-extension://${ID}/popup/`;
const popup = { id: ID, url: `${POPUP}index.html` };
const content = { id: ID, url: 'https://linear.app/', frameId: 0, tab: { id: 7, url: 'https://linear.app/' } };

describe('message senders', () => {
  it('takes popup actions only from the popup page', () => {
    expect(senderAllowed('popup:run', popup, ID, POPUP)).toBe(true);
    expect(senderAllowed('popup:run', content, ID, POPUP)).toBe(false);
    // The test build opens the popup as a tab page.
    expect(senderAllowed('popup:state', { ...popup, tab: { id: 3 } }, ID, POPUP)).toBe(false);
    expect(senderAllowed('popup:state', { ...popup, tab: { id: 3 } }, ID, POPUP, true)).toBe(true);
    // Opening the app from the popup, and from the toast on the page.
    expect(senderAllowed('popup:open', popup, ID, POPUP)).toBe(true);
    expect(senderAllowed('popup:open', content, ID, POPUP)).toBe(false);
    expect(senderAllowed('app:open', content, ID, POPUP)).toBe(true);
    expect(senderAllowed('host:createSpace', content, ID, POPUP)).toBe(true);
  });

  it('takes capture and save only from our content script in a top frame', () => {
    for (const type of ['host:save', 'host:spaces', 'shot:single', 'image:fetch', 'favicon:fetch', 'storage:lastSpace']) {
      expect(senderAllowed(type, content, ID, POPUP), type).toBe(true);
      expect(senderAllowed(type, popup, ID, POPUP), `${type} from the popup`).toBe(false);
      expect(senderAllowed(type, { ...content, frameId: 3 }, ID, POPUP), `${type} from a frame`).toBe(false);
    }
  });

  it('hears that the recording lost its tab only from our offscreen recorder', () => {
    const recorder = { id: ID, url: `chrome-extension://${ID}/offscreen/index.html` };
    expect(senderAllowed('rec:lost', recorder, ID, POPUP)).toBe(true);
    expect(senderAllowed('rec:lost', content, ID, POPUP)).toBe(false);
    expect(senderAllowed('rec:lost', popup, ID, POPUP)).toBe(false);
    expect(senderAllowed('rec:lost', { ...recorder, id: 'other' }, ID, POPUP)).toBe(false);
    // The recorder asks for nothing else.
    expect(senderAllowed('host:save', recorder, ID, POPUP)).toBe(false);
  });

  it('hears Agree only from the consent screen: the popup, or its page in a tab of its own', () => {
    expect(senderAllowed('consent:open', popup, ID, POPUP)).toBe(true);
    expect(senderAllowed('consent:agree', popup, ID, POPUP)).toBe(true);
    expect(senderAllowed('consent:decline', popup, ID, POPUP)).toBe(true);
    expect(senderAllowed('consent:decline', content, ID, POPUP)).toBe(false);
    // A page cannot take what the shortcut or the menu asked for.
    expect(senderAllowed('consent:open', content, ID, POPUP)).toBe(false);
    // Chrome would not open the popup, so the screen opened in a tab (popup/index.html?consent).
    expect(senderAllowed('consent:agree', { id: ID, url: `${POPUP}index.html?consent`, tab: { id: 9 } }, ID, POPUP)).toBe(true);
    // Never from a page, our own offscreen page or another extension.
    expect(senderAllowed('consent:agree', content, ID, POPUP)).toBe(false);
    expect(senderAllowed('consent:agree', { id: ID, url: `chrome-extension://${ID}/offscreen/index.html` }, ID, POPUP)).toBe(false);
    expect(senderAllowed('consent:agree', { ...popup, id: 'other' }, ID, POPUP)).toBe(false);
  });

  it('tells which build it is from to the popup page, also in a tab of its own, and to our content script', () => {
    expect(senderAllowed('worker:build', popup, ID, POPUP)).toBe(true);
    expect(senderAllowed('worker:build', { id: ID, url: `${POPUP}index.html?consent`, tab: { id: 9 } }, ID, POPUP)).toBe(true);
    expect(senderAllowed('worker:build', content, ID, POPUP)).toBe(true);
    expect(senderAllowed('worker:build', { ...content, frameId: 3 }, ID, POPUP)).toBe(false);
    expect(senderAllowed('worker:build', { ...popup, id: 'other' }, ID, POPUP)).toBe(false);
  });

  it('refuses anything from another extension', () => {
    expect(senderAllowed('host:save', { ...content, id: 'other' }, ID, POPUP)).toBe(false);
    expect(senderAllowed('popup:run', { ...popup, id: 'other' }, ID, POPUP)).toBe(false);
  });
});

describe('saves from the content script', () => {
  const save = () => createSave({ kind: 'link', title: 'Linear', url: 'https://linear.app/plan', space: 'inspiration', now: new Date(0) });

  it('passes a valid save from the page in the tab', () => {
    expect(checkSave(save(), 'https://linear.app/plan')).toBeNull();
  });

  it('refuses a save from another site or one that breaks the schema', () => {
    expect(checkSave(save(), 'https://evil.example/')).toMatchObject({ ok: false, error: { code: 'bad_request' } });
    expect(checkSave(save(), undefined)).toMatchObject({ ok: false });
    const broken = { ...save(), title: 'x'.repeat(300) };
    expect(checkSave(broken, 'https://linear.app/')).toMatchObject({ ok: false, error: { code: 'bad_request' } });
  });
});
