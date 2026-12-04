// Native messaging client, the Can't capture rules and the manifest.

import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { createSave, describeHostError, EXTENSION_ID, EXTENSION_IDS, MAX_REQUEST_BYTES, STORE_EXTENSION_ID } from '@creativevault/core';
import { MENU_ID, MENU_TITLE, handleCommand, handleMenuClick, installMenu, type ActionDeps } from '../../src/background/actions';
import { NativeHost, errorFromChrome, type Send } from '../../src/background/native';
import { restrictedReason } from '../../src/shared/restricted';
import { PICKER_COMMAND, formatShortcut, shortcutForApp } from '../../src/shared/shortcut';

const manifest = JSON.parse(readFileSync(fileURLToPath(new URL('../../public/manifest.json', import.meta.url)), 'utf8'));
const save = () => createSave({ kind: 'link', title: 'Example', url: 'https://example.com', space: 'inspiration', now: new Date(0) });

describe('NativeHost', () => {
  it('sends each request to the CreativeVault host and parses the reply', async () => {
    const calls: [string, object][] = [];
    const send: Send = async (host, message) => {
      calls.push([host, message]);
      // An older app may still send freeSavesLeft: it is dropped.
      if ((message as { type: string }).type === 'ping') return { ok: true, version: '1', freeSavesLeft: 3 };
      if ((message as { type: string }).type === 'listSpaces') return { ok: true, spaces: [{ name: 'Inspiration', folder: 'inspiration', colour: 'blue', count: 2 }] };
      return { ok: true, id: 'X', path: 'spaces/inspiration/x' };
    };
    const host = new NativeHost(send);
    expect(await host.ping()).toEqual({ ok: true, version: '1' });
    expect(await host.listSpaces()).toMatchObject({ ok: true, spaces: [{ folder: 'inspiration', count: 2 }] });
    expect(await host.save(save(), { html: '<p>x</p>', css: '' })).toEqual({ ok: true, id: 'X', path: 'spaces/inspiration/x' });
    expect(calls.map(([h]) => h)).toEqual(['com.designcheer.creativevault', 'com.designcheer.creativevault', 'com.designcheer.creativevault']);
    expect(calls[2]![1]).toMatchObject({ type: 'save', files: { html: '<p>x</p>' } });
    expect((calls[2]![1] as { files: object }).files).not.toHaveProperty('css');
  });

  it('turns Chrome errors into contract codes', async () => {
    const fail = (text: string): Send => async () => {
      throw new Error(text);
    };
    expect(await new NativeHost(fail('Specified native messaging host not found.')).ping()).toMatchObject({ ok: false, error: { code: 'not_installed' } });
    expect(await new NativeHost(fail('Access to the specified native messaging host is forbidden.')).ping()).toMatchObject({ ok: false, error: { code: 'not_allowed' } });
    expect(await new NativeHost(fail('Native host has exited.')).ping()).toMatchObject({ ok: false, error: { code: 'disconnected' } });
    expect(errorFromChrome('Error when communicating with the native messaging host.').error.code).toBe('too_big');
  });

  it('makes spaces and opens app links through the host, checking both first', async () => {
    const sent: object[] = [];
    const reply = (value: unknown): Send => async (_host, message) => {
      sent.push(message);
      return (message as { type: string }).type === 'ping' ? { ok: true, version: '1' } : value;
    };
    const space = { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 0 };
    expect(await new NativeHost(reply({ ok: true, created: true, space })).createSpace(' Moodboard ')).toEqual({ ok: true, created: true, space });
    expect(sent).toContainEqual({ type: 'createSpace', name: 'Moodboard' });
    // Refused before anything is sent.
    expect(await new NativeHost(reply({ ok: true })).createSpace('   ')).toMatchObject({ ok: false, error: { code: 'bad_request' } });
    expect(await new NativeHost(reply({ ok: true })).open('https://example.com')).toMatchObject({ ok: false, error: { code: 'bad_request' } });
    expect(await new NativeHost(reply({ ok: true })).open('creativevault://save/01JD8ZQ4X8ABCDEFGHJKMNPQRS')).toEqual({ ok: true });
    // The shortcut rides along with the ping, when there is one.
    sent.length = 0;
    await new NativeHost(reply({})).ping('⌃⇧C');
    await new NativeHost(reply({})).ping(null);
    await new NativeHost(reply({})).ping(undefined);
    // Removed in Chrome: an empty string tells the app there is none.
    await new NativeHost(reply({})).ping('');
    expect(sent).toEqual([{ type: 'ping', shortcut: '⌃⇧C' }, { type: 'ping' }, { type: 'ping' }, { type: 'ping', shortcut: '' }]);
  });

  it('tells the app the shortcut as Chrome holds it, "" once removed, and nothing when Chrome cannot say', async () => {
    const real = (globalThis as { chrome?: unknown }).chrome;
    const withCommands = (getAll: () => Promise<unknown>) => ((globalThis as { chrome?: unknown }).chrome = { commands: { getAll } });
    try {
      withCommands(async () => [{ name: PICKER_COMMAND, shortcut: '⌃⇧C' }]);
      expect(await shortcutForApp()).toBe('⌃⇧C');
      withCommands(async () => [{ name: PICKER_COMMAND, shortcut: '' }]);
      expect(await shortcutForApp()).toBe('');
      withCommands(async () => []);
      expect(await shortcutForApp()).toBeUndefined();
      withCommands(async () => {
        throw new Error('no commands');
      });
      expect(await shortcutForApp()).toBeUndefined();
    } finally {
      (globalThis as { chrome?: unknown }).chrome = real;
    }
  });

  it('tells another copy of the extension apart from a manifest that lost our id', async () => {
    const forbidden = 'Access to the specified native messaging host is forbidden.';
    const fail: Send = async () => {
      throw new Error(forbidden);
    };
    // Chrome refuses both; only the extension's own id tells which fix works.
    expect(errorFromChrome(forbidden, EXTENSION_ID).error.code).toBe('not_allowed');
    // Every id the app lets in (the unpacked copy's, and the Chrome Web Store copy's once it exists) is
    // this extension, not another copy: an app too old to know the Store id gets "update CreativeVault".
    for (const id of EXTENSION_IDS) expect(errorFromChrome(forbidden, id).error.code).toBe('not_allowed');
    expect(EXTENSION_IDS).toContain(EXTENSION_ID);
    if (STORE_EXTENSION_ID) expect(EXTENSION_IDS).toEqual([EXTENSION_ID, STORE_EXTENSION_ID]);
    else expect(EXTENSION_IDS).toEqual([EXTENSION_ID]);
    expect(errorFromChrome(forbidden, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa').error.code).toBe('other_copy');
    expect(await new NativeHost(fail, undefined, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa').ping()).toMatchObject({ ok: false, error: { code: 'other_copy' } });
    expect(await new NativeHost(fail, undefined, EXTENSION_ID).ping()).toMatchObject({ ok: false, error: { code: 'not_allowed' } });
  });

  it('gives each Chrome error the advice from docs/messaging.md', () => {
    const words = (text: string) => describeHostError(errorFromChrome(text).error);
    // Not installed, never opened and moved all read "not found": opening the app comes first.
    expect(words('Specified native messaging host not found.').title).toBe('Open the CreativeVault app once');
    expect(words('Specified native messaging host not found.').detail).toMatch(/not installed yet\? install/i);
    expect(words('Access to the specified native messaging host is forbidden.').detail).toMatch(/open creativevault/i);
    expect(words('Access to the specified native messaging host is forbidden.').detail).toMatch(/Still not working\? Update CreativeVault\./);
    expect(describeHostError(errorFromChrome('Access to the specified native messaging host is forbidden.', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa').error).detail).toMatch(/Remove it and add the one from CreativeVault’s setup/);
    expect(words('Native host has exited.').detail).toMatch(/try again/i);
    expect(words('Error when communicating with the native messaging host.').detail).toMatch(/something smaller/i);
  });

  it('refuses to save when the app speaks another contract version', async () => {
    const sent: string[] = [];
    const host = new NativeHost(async (_h, message) => {
      sent.push((message as { type: string }).type);
      return (message as { type: string }).type === 'ping' ? { ok: true, version: '2' } : { ok: true, id: 'X', path: 'p' };
    });
    // The first save pings first, then stops: nothing is written with a mismatch.
    expect(await host.save(save(), {})).toMatchObject({ ok: false, error: { code: 'update_extension' } });
    expect(await host.listSpaces()).toMatchObject({ ok: false, error: { code: 'update_extension' } });
    expect(sent).toEqual(['ping']);
  });

  it('passes app errors through', async () => {
    const host = new NativeHost(async () => ({ ok: false, error: { code: 'write_failed', message: 'Disk full' } }));
    expect(await host.save(save(), {})).toEqual({ ok: false, error: { code: 'write_failed', message: 'Disk full' } });
  });

  it('gives up when the app does not answer', async () => {
    vi.useFakeTimers();
    try {
      const host = new NativeHost(() => new Promise(() => {}));
      const reply = host.ping();
      await vi.advanceTimersByTimeAsync(5000);
      expect(await reply).toMatchObject({ ok: false, error: { code: 'timeout' } });
    } finally {
      vi.useRealTimers();
    }
  });

  it('refuses saves over the Chrome message limit without sending', async () => {
    let sent = false;
    const host = new NativeHost(async () => {
      sent = true;
      return {};
    });
    const reply = await host.save(save(), { html: 'x'.repeat(MAX_REQUEST_BYTES) });
    expect(reply).toMatchObject({ ok: false, error: { code: 'too_big' } });
    expect(sent).toBe(false);
  });
});

describe('restrictedReason', () => {
  it.each([
    ['chrome://settings'],
    ['chrome-extension://abc/popup.html'],
    ['about:blank'],
    ['view-source:https://example.com'],
    ['https://chromewebstore.google.com/detail/x'],
    ['https://chrome.google.com/webstore/category/extensions'],
    ['data:text/html,hi'],
    ['https://example.com/report.pdf'],
    ['ftp://example.com'],
    [undefined],
  ])('blocks %s', (url) => {
    expect(restrictedReason(url)).not.toBeNull();
  });

  it.each([['https://linear.app'], ['http://localhost:3000/'], ['https://example.com/pdf-guide']])('allows %s', (url) => {
    expect(restrictedReason(url)).toBeNull();
  });

  it('asks for file access only when it is off', () => {
    expect(restrictedReason('file:///Users/me/page.html', false)?.title).toMatch(/one more step/);
    expect(restrictedReason('file:///Users/me/page.html', true)).toBeNull();
  });

  it('uses no dashes as punctuation in its words', () => {
    for (const url of ['chrome://x', 'file:///a', 'https://a.com/b.pdf', undefined]) {
      const r = restrictedReason(url)!;
      expect(`${r.title} ${r.detail}`).not.toMatch(/\s[-–—]\s/);
    }
  });
});

describe('manifest', () => {
  it('asks for the smallest set of permissions', () => {
    // debugger: only for one full size capture of a part taller than the window, then let go.
    // tabCapture and offscreen: only while Motion records an area the person chose.
    expect([...manifest.permissions].sort()).toEqual(['activeTab', 'contextMenus', 'debugger', 'nativeMessaging', 'offscreen', 'scripting', 'storage', 'tabCapture']);
    expect(manifest.host_permissions).toBeUndefined();
    expect(manifest.content_scripts).toBeUndefined();
    expect(manifest.externally_connectable).toBeUndefined();
  });

  it('fits the Chrome Web Store: a name and summary within its limits, and the Mac app named as needed', () => {
    // The Store shows the manifest's name and description as the listing's title and summary, and they can
    // only change with a new version (docs/chrome-web-store.md).
    expect(manifest.name.length).toBeLessThanOrEqual(75);
    expect(manifest.description.length).toBeLessThanOrEqual(132);
    expect(manifest.description).toMatch(/Needs the free CreativeVault app for Mac\.$/);
    expect(manifest.update_url).toBeUndefined();
  });

  it('has a key that gives the fixed extension id the host allows', () => {
    // Chrome: SHA 256 of the public key, first 16 bytes, each hex digit mapped to a..p.
    const der = Buffer.from(manifest.key, 'base64');
    const hex = createHash('sha256').update(der).digest('hex').slice(0, 32);
    const id = [...hex].map((c) => String.fromCharCode('a'.charCodeAt(0) + parseInt(c, 16))).join('');
    expect(id).toBe('mlpepodlbdlfobmbcnfmamochhhnohgg');
  });

  it('has a picker shortcut that types no character on a Mac', () => {
    // Option shortcuts type a character on most Mac layouts (Option C is a cedilla).
    expect(manifest.commands['start-picker'].suggested_key).toEqual({ default: 'Alt+Shift+C', mac: 'MacCtrl+Shift+C' });
  });

  it('shows the shortcut as Chrome reports it, one key at a time', () => {
    expect(formatShortcut('⌃⇧C')).toBe('⌃ ⇧ C');
    expect(formatShortcut('Alt+Shift+C')).toBe('Alt Shift C');
    expect(formatShortcut('')).toBeNull();
    expect(formatShortcut(undefined)).toBeNull();
  });
});

describe('the shortcut and the right click menu', () => {
  const deps = (restricted = false, consent = true) => {
    const runs: [number, unknown][] = [];
    const popups: number[] = [];
    const asks: [number, unknown][] = [];
    const d: ActionDeps = {
      run: async (tabId, action) => void runs.push([tabId, action]),
      restricted: async () => restricted,
      openPopup: async () => void popups.push(1),
      consented: async () => consent,
      askConsent: async (tabId, action) => void asks.push([tabId, action]),
    };
    return { d, runs, popups, asks };
  };
  const tab = { id: 7, url: 'https://example.com/' } as chrome.tabs.Tab;

  it('installs one menu item on selected text', async () => {
    const calls: unknown[] = [];
    await installMenu({ removeAll: async () => void calls.push('removeAll'), create: (props: object) => void calls.push(props) } as never);
    expect(calls).toEqual(['removeAll', { id: MENU_ID, title: 'Save selection to CreativeVault', contexts: ['selection'] }]);
    expect(MENU_TITLE).toBe('Save selection to CreativeVault');
  });

  it('the shortcut sends pick with toggle, as before: the page decides on its selection', async () => {
    const { d, runs } = deps();
    await handleCommand(PICKER_COMMAND, tab, d);
    await handleCommand('something-else', tab, d);
    expect(runs).toEqual([[7, { action: 'pick', mode: 'section', toggle: true }]]);
  });

  it('the menu sends selection, with Chrome’s text only for a selection in a frame', async () => {
    const { d, runs } = deps();
    await handleMenuClick({ menuItemId: MENU_ID, frameId: 0, selectionText: 'top page text', editable: false, pageUrl: '' } as chrome.contextMenus.OnClickData, tab, d);
    await handleMenuClick({ menuItemId: MENU_ID, frameId: 3, selectionText: 'frame text', editable: false, pageUrl: '' } as chrome.contextMenus.OnClickData, tab, d);
    await handleMenuClick({ menuItemId: 'other', editable: false, pageUrl: '' } as chrome.contextMenus.OnClickData, tab, d);
    expect(runs).toEqual([
      [7, { action: 'selection', via: 'menu' }],
      [7, { action: 'selection', via: 'menu', frameText: 'frame text' }],
    ]);
  });

  it('on a page Chrome keeps to itself, both open the popup and run nothing', async () => {
    const { d, runs, popups } = deps(true);
    await handleCommand(PICKER_COMMAND, tab, d);
    await handleMenuClick({ menuItemId: MENU_ID, editable: false, pageUrl: '' } as chrome.contextMenus.OnClickData, tab, d);
    expect(runs).toEqual([]);
    expect(popups).toHaveLength(2);
  });

  it('before the person agrees, both show the consent screen and read nothing, on any page', async () => {
    for (const restricted of [false, true]) {
      const { d, runs, popups, asks } = deps(restricted, false);
      await handleCommand(PICKER_COMMAND, tab, d);
      await handleMenuClick({ menuItemId: MENU_ID, frameId: 0, selectionText: 'text', editable: false, pageUrl: '' } as chrome.contextMenus.OnClickData, tab, d);
      expect(runs).toEqual([]);
      // What each asked for, to go on with after Agree, without Chrome's selectionText.
      expect(asks).toEqual([
        [7, { action: 'pick', mode: 'section', toggle: true }],
        [7, { action: 'selection', via: 'menu' }],
      ]);
      expect(popups).toEqual([]);
    }
    // A selection in a frame, which the page cannot read: nothing to go on with, it is chosen again after Agree.
    const framed = deps(false, false);
    await handleMenuClick({ menuItemId: MENU_ID, frameId: 3, selectionText: 'text in a frame', editable: false, pageUrl: '' } as chrome.contextMenus.OnClickData, tab, framed.d);
    expect(framed.asks).toEqual([[7, null]]);
    expect(framed.runs).toEqual([]);
    // Another command or menu item asks nothing.
    const { d, asks } = deps(false, false);
    await handleCommand('something-else', tab, d);
    await handleMenuClick({ menuItemId: 'other', editable: false, pageUrl: '' } as chrome.contextMenus.OnClickData, tab, d);
    expect(asks).toEqual([]);
  });

  it('describes the shortcut with the selection too', () => {
    expect(manifest.commands['start-picker'].description).toBe('Pick something on this page, or save the selected text');
  });
});

describe('NativeHost and the save kinds', () => {
  const host = (kinds?: string[]) => {
    const sent: { type: string }[] = [];
    const send: Send = async (_host, message) => {
      sent.push(message as { type: string });
      if ((message as { type: string }).type === 'ping') return { ok: true, version: '1', ...(kinds ? { kinds } : {}) };
      return { ok: true, id: 'X', path: 'spaces/inspiration/x' };
    };
    return { native: new NativeHost(send), sent };
  };
  const promptSave = () => createSave({ kind: 'prompt', title: 'Fox', url: 'https://example.com', space: 'inspiration', now: new Date(0) });

  it('sends nothing for a prompt when the app lists no kinds, and says why', async () => {
    const { native, sent } = host();
    expect(await native.save(promptSave(), { text: 'a fox' })).toMatchObject({ ok: false, error: { code: 'kind_unsupported' } });
    expect(sent.map((m) => m.type)).toEqual(['ping']);
  });

  it('sends a prompt to an app that lists it, and older kinds to any app', async () => {
    const listed = host(['section', 'prompt', 'code']);
    expect(await listed.native.save(promptSave(), { text: 'a fox' })).toMatchObject({ ok: true });
    const old = host();
    expect(await old.native.save(save(), {})).toMatchObject({ ok: true });
  });
});
