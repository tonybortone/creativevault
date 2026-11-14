// Messages between the popup, the content script and the background worker.

import type { ErrorReply, ListSpacesReply, PingReply, Save, SaveFilesPayload, SaveReply } from '@creativevault/core';

export type PickMode = 'section' | 'motion' | 'image' | 'icon';

/** What the popup asks for. */
export type PopupAction =
  | { action: 'pick'; mode: PickMode }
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
  | { type: 'host:save'; save: Save; files: SaveFilesPayload }
  | { type: 'shot:single'; clip: Rect; dpr: number; viewportWidth: number; radii?: Corners }
  | { type: 'shot:begin'; width: number; height: number; dpr: number; radii?: Corners; previewHeight?: number }
  | { type: 'image:fetch'; url: string }
  | { type: 'image:original'; url: string }
  | { type: 'favicon:fetch'; urls: string[] }
  | { type: 'shot:part'; clip: Rect; destY: number; viewportWidth: number }
  | { type: 'shot:end' }
  | { type: 'shot:cancel' }
  | { type: 'shortcut:get' }
  | { type: 'storage:firstRunDone' }
  | { type: 'storage:lastSpace'; folder: string };

export type ToContent =
  | { type: 'cv:ping' }
  | ({ type: 'cv:run' } & PopupAction)
  | { type: 'cv:extract'; selector: string; kind?: string; withImages?: boolean };

export interface ShotResult {
  ok: true;
  /** data:image/png;base64 */
  screenshot: string;
  /** data:image/webp;base64, the same image at most 2400 px on the long side */
  preview: string;
  bytes: number;
  width: number;
  height: number;
}

export type ShotReply = ShotResult | { ok: false; error: string };

/** The original file of an image, as a data URL for files.image. */
export type OriginalReply = { ok: true; data: string } | { ok: false };

/** The error when the tab being saved is no longer the one in front. */
export const TAB_LEFT = 'tab-left';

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

export type HostSpacesReply = ListSpacesReply | ErrorReply;
export type HostSaveReply = SaveReply | ErrorReply;
export type HostPingReply = PingReply | ErrorReply;
