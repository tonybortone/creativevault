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
  | { type: 'shot:single'; clip: Rect; dpr: number; viewportWidth: number }
  | { type: 'shot:begin'; width: number; height: number; dpr: number }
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
  /** data:image/webp;base64, 600 px wide */
  preview: string;
  bytes: number;
  width: number;
  height: number;
}

export type ShotReply = ShotResult | { ok: false; error: string };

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
