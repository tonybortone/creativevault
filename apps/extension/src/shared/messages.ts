// Messages between the popup, the content script and the background worker.

import type { RecordingEnd } from './recording';
import type { AppTarget, CreateSpaceReply, ErrorReply, ListSpacesReply, PingReply, Save, SaveFilesPayload, SaveReply } from '@creativevault/core';
import type { FrameMark } from './calibrate';

export type PickMode = 'section' | 'area' | 'motion' | 'image' | 'icon';

/** What the popup asks for. */
export type PopupAction =
  /** toggle: from the shortcut, which ends picking when it is on, like other Mac tools. */
  | { action: 'pick'; mode: PickMode; toggle?: boolean }
  /** Save the selected text as a prompt or code. frameText: Chrome's selectionText, for a selection in a frame. */
  | { action: 'selection'; via: 'shortcut' | 'menu'; frameText?: string }
  | { action: 'found'; focus: 'fonts' | 'colours' }
  | { action: 'page' }
  | { action: 'link' }
  | { action: 'howItWorks' };

/** Corner radii in CSS pixels: top left, top right, bottom right, bottom left. */
export type Corners = [number, number, number, number];

export interface Rect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export type ToBackground =
  | { type: 'popup:state'; tabId: number }
  | ({ type: 'popup:run'; tabId: number } & PopupAction)
  | { type: 'host:ping' }
  | { type: 'host:spaces' }
  | { type: 'host:createSpace'; name: string }
  /** Opens a CreativeVault link: through the app when it can, else through Chrome. */
  | { type: 'app:open'; target: AppTarget }
  | { type: 'popup:open'; tabId: number; target: AppTarget }
  | { type: 'host:save'; save: Save; files: SaveFilesPayload }
  /** view: also send the whole visible tab as the screenshot (screenshot.png). */
  | { type: 'shot:single'; clip: Rect; dpr: number; viewportWidth: number; radii?: Corners; view?: boolean; whole?: boolean }
  /** The visible tab alone, for screenshot.png. */
  | { type: 'shot:view' }
  /** whole: the whole page, which keeps the stitched image as its screenshot. */
  | { type: 'shot:begin'; width: number; height: number; dpr: number; radii?: Corners; previewHeight?: number; whole?: boolean }
  | { type: 'image:fetch'; url: string }
  | { type: 'image:original'; url: string }
  /** A result's thumbnail for Save to, when the page may not draw the picture: fetched here without cookies. */
  | { type: 'image:thumb'; url: string }
  | { type: 'favicon:fetch'; urls: string[] }
  | { type: 'shot:part'; clip: Rect; destY: number; viewportWidth: number }
  /**
   * A part taller than the window, in one capture through Chrome's debugger, laid out at the
   * window size the person saw. clip in page coordinates: CSS pixels from the document's top
   * left. Fails when DevTools or another client is on the tab, or Chrome will not lend the
   * debugger; the page stitches then. Fails with TAB_LEFT when the tab is no longer in front.
   */
  | { type: 'shot:full'; clip: Rect; dpr: number; radii?: Corners; whole?: boolean }
  /** Motion: record the area (window coordinates) of this tab, then stop, cancel, or move it when the page scrolls. */
  /** mark: where the page draws our red frame, which the recorder finds in the tab's picture to know where the page is in it (null while hidden). */
  | { type: 'rec:start'; crop: Rect; view: { width: number; height: number }; dpr: number; mark?: FrameMark | null }
  /**
   * cover: what our bar or label covers of the area, in window coordinates, which the video keeps as it last was.
   * view: the window's CSS size now, when it changed since the recording started (a resize, a zoom).
   * mark: where the page draws our red frame now, null while it is hidden.
   */
  | { type: 'rec:crop'; crop: Rect; cover?: Rect[]; view?: { width: number; height: number }; mark?: FrameMark | null }
  /** Motion: the window is about to scroll (or our bar moved): the recorder holds its last right picture until things are still. */
  | { type: 'rec:hold' }
  | { type: 'rec:stop' }
  /** left: the page is going away (pagehide) while it records, or had just ended its recording as it went. */
  | { type: 'rec:cancel'; reason?: 'left' }
  /** From the offscreen recorder: the tab's picture ended (the browser no longer lends it), or the recorder failed (error). */
  | { type: 'rec:lost'; error?: string }
  | { type: 'shot:end' }
  | { type: 'shot:cancel' }
  | { type: 'shortcut:get' }
  | { type: 'storage:firstRunDone' }
  | { type: 'storage:lastSpace'; folder: string }
  /** From the popup page and the content script, before anything else: which build the background is from (build.ts). */
  | { type: 'worker:build' }
  /**
   * From the consent screen (the popup, or its page in a tab). open: the popup shows the screen,
   * and takes what the shortcut or the menu asked for, if no other screen did. agree: the
   * person chose Agree; windowId and pending are the popup's window and what open gave it, so
   * only that screen goes on with it, and only while its tab is the one in front of that window.
   * decline: the person chose Not now.
   */
  | { type: 'consent:open' }
  | { type: 'consent:agree'; windowId?: number; pending?: string }
  | { type: 'consent:decline' };

/**
 * consent:open's reply. pending: what the shortcut or the menu asked for, now this screen's
 * alone (null when there is nothing). again: the menu's selection was in a frame, which the
 * page cannot read, so it has to be chosen again after Agree.
 */
export type ConsentOpenReply = { pending: string | null; again: boolean };

/** worker:build's reply: the background's __BUILD_ID__. A background from before this message gives no reply. */
export type WorkerBuildReply = { build: string };

/** consent:agree's reply. ran: what the shortcut or the menu asked for has started. */
export type ConsentReply = { ok: boolean; ran?: boolean };

export type ToContent =
  | { type: 'cv:ping' }
  | ({ type: 'cv:run' } & PopupAction)
  /** The background ended or lost the recording; left also reaches the tab's next page. */
  | { type: 'rec:ended'; reason: RecordingEnd }
  | { type: 'cv:extract'; selector: string; kind?: string; withImages?: boolean };

export interface ShotResult {
  ok: true;
  /**
   * data:image/png;base64 for screenshot.png: the visible tab when the part
   * was captured (the whole page for a page save). Absent when the capture
   * has no page around it, such as a picture read from its file.
   */
  screenshot?: string;
  /** data:image/webp;base64, the element alone, at most 2400 px on the long side */
  preview: string;
  bytes: number;
  width: number;
  height: number;
  /** Where the element is on the screenshot, added by the content script (SaveBox). */
  box?: PlacedBox;
}

/** The SaveBox of a part: its border box on screenshot.png, the scroll and the area shown, in CSS pixels. */
export interface PlacedBox {
  x: number;
  y: number;
  width: number;
  height: number;
  scrollX: number;
  scrollY: number;
  viewportWidth: number;
  viewportHeight: number;
}

/** The visible tab, as a PNG data URL. */
export type ViewReply = { ok: true; screenshot: string; bytes: number } | { ok: false; error: string };

/** Chrome allows two captures of the visible tab a second: they are this far apart, at least. */
export const CAPTURE_GAP_MS = 520;

export type ShotReply = ShotResult | { ok: false; error: string };

/** The original file of an image, as a data URL for files.image. */
export type OriginalReply = { ok: true; data: string } | { ok: false };

/** The error when the tab being saved is no longer the one in front. */
export const TAB_LEFT = 'tab-left';

/** A result's thumbnail, as a data URL: a small PNG, or the SVG itself. */
export type ThumbReply = { ok: true; src: string } | { ok: false };

/** A site icon: a 128 px PNG, or SVG text for the page to render (workers cannot decode SVG). */
export type FaviconReply = { ok: true; png: string } | { ok: true; svg: string } | { ok: false };

export interface PopupState {
  tabId: number;
  url: string;
  domain: string;
  favicon: string | null;
  capturable: boolean;
  /** Why not, in words for the user. */
  reason: string | null;
  host: PingReply | ErrorReply;
  firstRun: boolean;
}

/** run's error when the person has not agreed to the consent screen yet: nothing was read. */
export const NEEDS_CONSENT = 'needs-consent';

export type HostSpacesReply = ListSpacesReply | ErrorReply;
export type HostCreateSpaceReply = CreateSpaceReply | ErrorReply;
/** via: the app opened it, or Chrome handed the link to macOS. */
export type AppOpenReply = { ok: true; via: 'app' | 'chrome' } | { ok: false };
export type { AppTarget };
export type HostSaveReply = SaveReply | ErrorReply;
export type HostPingReply = PingReply | ErrorReply;
