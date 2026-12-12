// The flows on the page: pick a part, choose a space, save; the Found on
// this page panel; whole page and link saves; the How it works dialog.

import {
  FILE_LIMITS,
  appAcceptsKind,
  decodedBytes,
  describeHostError,
  detectLanguage,
  fitFiles,
  languageName,
  sourceDomain,
  textTooLong,
  toolForDomain,
  toolName,
  type HostError,
  type Space,
} from '@creativevault/core';
import { TAB_LEFT, type Rect, type AppOpenReply, type HostCreateSpaceReply, type HostPingReply, type HostSpacesReply, type PickMode, type PopupAction, type ShotReply, type ThumbReply, type ToBackground } from '../shared/messages';
import { collectColours, collectFonts } from './extract/collect';
import { cleanCopy } from './extract/html';
import { watchScriptedMotion } from './extract/motion';
import { capturePage } from './extract/page';
import { captureSection, titleFor } from './extract/section';
import { buildCodeSave, buildColoursSave, buildFontsSave, buildImageSave, buildLinkSave, buildPageSave, buildPartSave, buildPromptSave, recordingShot, sendSave, type Built } from './saves';
import { codeBlockFor, readCodeBlock, type CodeBlockCapture } from './extract/codeBlock';
import { readSelection, type SelectionCapture } from './selection';
import { fitResults, pictureThumb, picturesNear } from './results';
import { pageFavicon } from './favicon';
import { collectFontFiles } from './fontFiles';
import { originalImageFile, originalImageShot, pageMetas, pagePictureShot, svgIconShot } from './media';
import { linkKind } from '../shared/pagePicture';
import { postAround, postCover } from './post';
import { onPage, pageSize, screenshotArea, screenshotElement, screenshotView, screenshotViewport, type WindowPicture } from './screenshot';
import { CaptureBar, type BarItem } from './ui/captureBar';
import { FoundPanel } from './ui/foundPanel';
import { Highlight } from './ui/highlight';
import { howItWorks } from './ui/howItWorks';
import { Overlay } from './ui/overlay';
import { ProgressCard, focusQuietly, lineCard, noticeCard, type Part, type SavedThumb } from './ui/progress';
import { liftAndLand, receiptCopiedNote, receiptCopyText, receiptNote, receiptParts, receiptSwatches } from './ui/receipt';
import { SpacePicker, type PickerHeader } from './ui/spacePicker';
import { plural } from '../ui/dom';
import { blockAround, motionHint, sectionTarget } from './picking';
import { elementsThroughFrames, isSvg, styleOf } from './frames';
import { MAX_AREA_HEIGHT, MIN_AREA, adjust, areaLabel, bigEnough, clampTo, contains, cutTo, edgeScroll, fromPoints, handleAt, intersect, nudge, rounded, toClient, toPage, type Handle, type Point } from './area';
import { AreaFrame, LABEL_ROOM } from './ui/areaFrame';
import { BAND, MotionBar, SHADOW } from './ui/motionBar';
import { clock, endReason, endWords, inVisualViewport, recordedRect, recordingLabel, scrollToRecord, timeIsUp, type RecordingEnd } from '../shared/recording';
import { inField, plainKey } from './keys';
import { shortcutSheet } from './ui/shortcutSheet';
import { backgroundRecorder, recordSharedTab, type RecorderLink, type SharedStart } from './recorderLink';
import type { FrameMark } from '../shared/calibrate';
import { runtimeAlive, send } from './instance';
import { SCROLL_STILL_MS, scrollsWindow, wheelDelta, wheelPath } from './scrolling';
import type { StopReply } from '../background/recording';

/** How the page is pinch zoomed now: where the visual viewport is in the window, and its scale. */
function visualZoom(): { offsetLeft: number; offsetTop: number; scale: number } {
  const vv = window.visualViewport;
  return { offsetLeft: vv?.offsetLeft ?? 0, offsetTop: vv?.offsetTop ?? 0, scale: vv?.scale ?? 1 };
}

/** The tab hidden this long mid recording ends it: a browser may hide it for a moment while it is still on screen. */
const HIDDEN_GRACE_MS = 700;

/** How long the refresh line stays on a page an old copy may still hold. */
const REFRESH_LINE_MS = 6000;

/** A save's card comes on screen after its first screenshot, or after this long when there is none sooner. */
const CARD_MS = 300;

type State = 'idle' | 'picking' | 'choosing' | 'saving' | 'panel' | 'dialog' | 'motion' | 'recording';
/** In Motion, a press that moves this far draws an area instead of clicking a part. */
const DRAG_START = 6;

/** After a save: where the picture lifts from, and whether picking carries on. */
interface DeliverOptions {
  onSaved?: () => void;
  /** The part saved: its preview lifts from here into the toast. */
  from?: Element;
  /** Go back to picking in this mode, to save the next thing in one click. */
  resume?: PickMode;
  /** Replaces the receipt's extra line, for example when no motion was found. */
  note?: string | null;
  /** The save came from selected text: errors never say to press ↓. */
  context?: 'selection';
}

/** What the app said when picking started: the spaces, the last space used and the kinds it writes. */
interface Prefetched {
  result: { ok: true; spaces: Space[] } | { ok: false; error: HostError };
  preferred: string | null;
  /** The kinds the app writes, from its ping; none means the ten every app writes. */
  kinds?: string[];
}

const MODE_LABEL: Record<PickMode, string> = { section: 'Section', area: 'Area', motion: 'Motion', image: 'Image', icon: 'Icon' };
/** The pointer over an Area's handle: the cursor that says what a drag does. */
const AREA_CURSORS: Record<Handle, string> = { nw: 'nwse-resize', se: 'nwse-resize', ne: 'nesw-resize', sw: 'nesw-resize', n: 'ns-resize', s: 'ns-resize', e: 'ew-resize', w: 'ew-resize', move: 'move' };
const BLOCKING_EVENTS = ['pointerdown', 'pointerup', 'mousedown', 'mouseup', 'click', 'auxclick', 'dblclick'] as const;

async function lastSpace(): Promise<string | null> {
  try {
    const { lastSpace: v } = await chrome.storage.local.get('lastSpace');
    return typeof v === 'string' ? v : null;
  } catch {
    return null;
  }
}

function visible(el: Element): boolean {
  const r = el.getBoundingClientRect();
  if (r.width < 2 || r.height < 2) return false;
  const cs = getComputedStyle(el);
  return cs.display !== 'none' && cs.visibility !== 'hidden';
}

function hasBackgroundImage(el: Element): boolean {
  return /url\(/.test(styleOf(el).backgroundImage);
}

function outermostSvg(el: Element): Element | null {
  let svg = el.closest('svg');
  while (svg?.parentElement?.closest('svg')) svg = svg.parentElement.closest('svg');
  return svg;
}

const MEDIA = new Set(['IMG', 'PICTURE', 'VIDEO', 'CANVAS']);

const HINT_SESSIONS = 5;
const INTRO_SESSIONS = 3;

/** Counts picking sessions in chrome.storage.local; the count after this one. */
async function pickSessions(): Promise<number> {
  try {
    const { pickSessions: n } = await chrome.storage.local.get('pickSessions');
    const next = (typeof n === 'number' && Number.isFinite(n) ? n : 0) + 1;
    await chrome.storage.local.set({ pickSessions: next });
    return next;
  } catch {
    return 1;
  }
}

/**
 * The target at a point, from every element there, top first. Images and
 * icons are often under a transparent link or overlay, so those modes look
 * through the stack for the picture itself before anything else.
 */
export function targetInStack(stack: Element[], mode: PickMode, opts: { codeBlocks?: boolean } = {}): Element | null {
  if (mode === 'image' || mode === 'icon') {
    for (const el of stack) {
      const media = MEDIA.has(el.tagName) || isSvg(el);
      if (media) {
        const t = targetFor(el, mode);
        if (t) return t;
      }
    }
  }
  return targetFor(stack[0] ?? null, mode, opts);
}

/** The element a mode cares about at this spot, or null. */
export function targetFor(el: Element | null, mode: PickMode, opts: { codeBlocks?: boolean } = {}): Element | null {
  if (!el) return null;
  // The page itself, or the page of a frame Image mode looked into.
  if (el === el.ownerDocument.documentElement || el === el.ownerDocument.body) return null;
  switch (mode) {
    case 'area':
      // An area is drawn, not picked: nothing to outline under the pointer.
      return null;
    case 'section':
      // A code block whole when the app writes code saves; else, as for text, the block around it.
      return sectionTarget(el, { codeBlocks: Boolean(opts.codeBlocks) });
    case 'motion':
      // Text inside a block (a span, a link, a bold word) means the block; ↓ still reaches the text.
      return blockAround(el);
    case 'image': {
      const media = outermostSvg(el) ?? el.closest('picture,img,video,canvas');
      if (media) return media;
      let p: Element | null = el;
      while (p && p !== p.ownerDocument.body) {
        if (hasBackgroundImage(p)) return p;
        p = p.parentElement;
      }
      return null;
    }
    case 'icon': {
      const svg = outermostSvg(el);
      if (svg) return svg;
      const img = el.closest('img,[role="img"]');
      if (img) {
        const r = img.getBoundingClientRect();
        if (r.width <= 160 && r.height <= 160) return img;
      }
      return null;
    }
  }
}

/** What Motion records: a part of the page, or an area drawn; `recorded` is what of it is in the window, once Record cut it. */
type MotionTarget = { el: Element | null; area: Rect; recorded?: Rect };

export class Controller {
  private overlay = new Overlay();
  private state: State = 'idle';
  private mode: PickMode = 'section';
  private highlight: Highlight | null = null;
  private bar: CaptureBar | null = null;
  private current: Element | null = null;
  private downStack: Element[] = [];
  /** Area mode: the rectangle in page coordinates, and the drag drawing, resizing or moving it. */
  private area: Rect | null = null;
  /** moved: the pointer has moved since the press, so the edge scroll may start. */
  private areaDrag: { handle: Handle | 'draw'; from: Point; start: Rect | null; moved: boolean } | null = null;
  private areaFrame: AreaFrame | null = null;
  private areaPointer: Point | null = null;
  private areaScrollFrame = 0;
  /**
   * Motion: the part or area chosen to record (its rectangle in page
   * coordinates), and once Record starts, the rectangle recorded: the part of
   * it the window showed, since tab capture sees only the window.
   */
  private motionTarget: MotionTarget | null = null;
  private motionBar: MotionBar | null = null;
  /** A press in Motion, until it turns into a drag or a click. */
  private motionPress: Point | null = null;
  private motionDragged = false;
  /** A recording, and where it runs: the background's recorder, or this page on a tab the person shared. */
  private recording: { started: number; timer: ReturnType<typeof setInterval>; stopping: boolean; link: RecorderLink } | null = null;
  /**
   * Starts in a row of which the browser sent no picture of the tab through
   * the extension. After one, the next Record asks the extension first again
   * (that first frame may only have been late); after two, Record asks the
   * person to share the tab at once.
   */
  private blankStarts = 0;
  /** Record was pressed: the frame turns red before the recorder starts, so no frame of the video shows it as it was. */
  private recordLook = false;
  /** What the red frame's label says until the recorder records: it is starting, or the browser asks to share the tab. */
  private recordWaiting = 'Starting to record';
  /** A start still on its way, until it answered and, when cancelled meanwhile, was let go: the next Record waits for it. */
  private recordStarting: Promise<void> | null = null;
  /** While Motion records and the page scrolls: the timer that shows the frame again once it is still. */
  private recordScroll: ReturnType<typeof setTimeout> | null = null;
  /** Where the window was scrolled at the last scroll event of a recording: an element scrolling inside the page leaves it. */
  private recordScrolledTo: Point | null = null;
  /**
   * What the recorded rectangle sits on (the part, or the page's element at
   * the middle of an area drawn) and where the page lays it out: when the
   * window changes size, the page's layout may move it (a hero as tall as
   * the window above it), or the browser may scroll to keep it in place.
   */
  private recordAnchor: { el: Element; at: Point } | null = null;
  /** The window's size when the recorded rectangle was last worked out. */
  private recordView: { width: number; height: number } | null = null;
  /** The last wheel turn of a recording that scrolled something else than the window, which the next turns of it do too. */
  private recordWheel: { at: number; dx: number; dy: number } | null = null;
  /** The crop and cover last sent to the recorder. */
  private recordCropSent: string | null = null;
  /** The tab was hidden mid recording: it ends a moment later, unless the page is going away (pagehide) first. */
  private recordHidden: ReturnType<typeof setTimeout> | null = null;
  /** A recording ended just now as the tab was hidden: the page going away still says it was recording. */
  private recordHiddenEnded = false;
  /** An older copy may still hold this page's clicks: see oldCopyOnPage. */
  private oldCopy = false;
  /** This copy stopped for good: its extension was reloaded or updated, or a new copy took the page over. */
  private retired = false;
  /** Stops listening to the visual viewport (a pinch zoom). */
  private recordViewportOff: (() => void) | null = null;
  private picker: SpacePicker | null = null;
  /** The key hint rides along for the first few picking sessions, and for keyboard users. */
  private showKeys = true;
  private usedKeys = false;
  /** Spaces asked for as a flow starts, so Save to never shows a loading row. */
  private prefetch: Promise<Prefetched> | null = null;
  private panel: FoundPanel | null = null;
  private card: HTMLElement | null = null;
  private progress: ProgressCard | null = null;
  /** Code blocks are targets in Section mode only once the app has said it writes code saves. */
  private codeBlocks = false;
  /** Where the pointer last was while picking, to outline again once the app says code blocks count. */
  private lastPointer: { x: number; y: number } | null = null;
  /** The code block under the outline, read when the outline lands on one. */
  private currentCode: CodeBlockCapture | null = null;
  private readonly listeners: [string, EventListener, boolean][] = [];
  /** Where focus was on the page before a dialog took it, given back on close. */
  private returnFocus: HTMLElement | null = null;
  /** The ? sheet of every shortcut, while it is open, and where the focus was before it. */
  private sheet: { el: HTMLElement; back: Element | null } | null = null;
  /** While a receipt with Copy for AI and Open is on screen: its C and O keys, on the window. */
  private receiptKeys: { card: ProgressCard; keys: (e: Event) => void } | null = null;

  /**
   * A copy of the content script from an older build is still on the page
   * and may take its clicks (instance.ts). It cannot be reached, so every
   * flow asks for a refresh instead.
   */
  oldCopyOnPage() {
    this.oldCopy = true;
  }

  run(action: PopupAction) {
    if (this.oldCopy) return this.showRefresh();
    switch (action.action) {
      case 'pick': {
        // The shortcut again while picking ends it.
        if (action.toggle && (this.state === 'picking' || this.state === 'choosing')) return this.stop();
        // The shortcut with clearly selected text saves it; otherwise it starts picking.
        const selected = action.toggle && this.state === 'idle' ? readSelection(document, { via: 'shortcut' }) : null;
        if (selected) return void this.saveSelection('shortcut', selected);
        return this.startPicking(action.mode);
      }
      case 'selection':
        return void this.saveSelection(action.via, null, action.frameText);
      case 'found':
        return this.openFound(action.focus);
      case 'page':
        return this.chooseSpaceThen((space) => this.savePage(space), 'Whole page');
      case 'link':
        return this.chooseSpaceThen((space) => this.saveLink(space), 'Link');
      case 'howItWorks':
        return this.showHowItWorks();
    }
  }

  // Lifecycle -----------------------------------------------------------

  stop() {
    this.removeListeners();
    // Everything on screen fades out together (160 ms) instead of vanishing.
    this.highlight?.detach();
    this.highlight = null;
    this.bar = null;
    this.picker = null;
    this.panel = null;
    // A save that has landed keeps its card: it hurries to its receipt, so
    // Esc or Done right after a save still says where it went. Any other card
    // still waiting to show never will; one on screen fades with the rest.
    const keep = this.progress?.pending && this.progress.mounted ? this.progress : null;
    if (keep) keep.hurry();
    else if (this.progress && !this.progress.mounted) this.progress.cancel();
    this.card = keep?.el ?? null;
    this.progress = keep;
    this.current = null;
    this.downStack = [];
    this.prefetch = null;
    this.leaveArea();
    this.areaFrame = null;
    this.endRecording();
    this.motionTarget = null;
    this.motionBar = null;
    this.motionPress = null;
    this.closeSheet(false);
    this.overlay.hideShield();
    this.overlay.fadeAway(() => this.state === 'idle', keep?.el);
    this.state = 'idle';
    const back = this.returnFocus;
    this.returnFocus = null;
    if (back?.isConnected) back.focus({ preventScroll: true });
    // Esc again closes the receipt that stayed.
    if (keep) this.escapeStops();
  }

  private reset() {
    if (this.state !== 'idle') this.stop();
    this.overlay.mount();
  }

  /**
   * A new copy of the content script took the page over (the extension was
   * reloaded or updated): this one's listeners and UI go at once.
   */
  retire() {
    this.retired = true;
    this.stop();
    this.removeListeners();
    this.unwatchReceiptKeys();
    this.overlay.unmount();
  }

  /**
   * This copy lost its extension (a call said "Extension context
   * invalidated"): nothing it shows works any more, so its UI goes. A
   * recording, whose bar would count on, says why it stopped.
   */
  orphaned() {
    if (this.retired) return;
    const recording = Boolean(this.recording);
    this.retire();
    if (recording) this.showWords(endWords('updated'));
  }

  /** On the window, in the capture phase unless `options` say otherwise. */
  private listen(type: string, fn: EventListener, options: AddEventListenerOptions = { capture: true }) {
    window.addEventListener(type, fn, options);
    this.listeners.push([type, fn, Boolean(options.capture)]);
  }

  private removeListeners() {
    for (const [type, fn, capture] of this.listeners) window.removeEventListener(type, fn, capture);
    this.listeners.length = 0;
  }

  // Picking ---------------------------------------------------------------

  startPicking(mode: PickMode) {
    this.reset();
    this.state = 'picking';
    this.mode = mode;
    this.lastPointer = null;
    // Ask for the spaces now: Save to opens at once, and a problem shows before anyone picks.
    const prefetch = this.prefetchSpaces();
    void prefetch.then((p) => {
      if (this.state !== 'picking' || this.prefetch !== prefetch) return;
      const codeBlocks = appAcceptsKind({ kinds: p.kinds }, 'code');
      if (codeBlocks !== this.codeBlocks) {
        this.codeBlocks = codeBlocks;
        this.outlineCodeAgain();
      }
      if (!p.result.ok) this.blockPicking(p.result.error, () => this.startPicking(mode));
    });
    // Stays up through Save to and the save, so the screenshot never shows hover.
    this.overlay.showShield();
    this.highlight = new Highlight(this.overlay.passive);
    // Back from the bar to the page: focus leaves our UI.
    const leaveBar = () => {
      (document.activeElement as HTMLElement | null)?.blur?.();
      this.overlay.host.blur();
    };
    this.bar = new CaptureBar(
      (item) => this.chooseBarItem(item),
      leaveBar,
      // Esc in the bar does what Esc does on the page in the same state.
      () => {
        if (!this.removesArea()) leaveBar();
        this.escapeFromBar();
      },
    );
    this.bar.setMode(mode);
    this.overlay.layer.append(this.bar.el);
    // Fonts and colours, Whole page and Link fold into More when the window is narrow.
    this.bar.fit();

    this.attachPickListeners();

    this.usedKeys = false;
    void pickSessions().then((n) => {
      this.showKeys = n <= HINT_SESSIONS;
      if (this.state !== 'picking') return;
      if (this.current) this.setCurrent(this.current);
      // The very first times, one line says what to do.
      if (n <= INTRO_SESSIONS) this.highlight?.flash('Hover anything, click to save it', 3000);
    });
    const start = mode === 'area' ? null : targetInStack(this.elementsAt(window.innerWidth / 2, window.innerHeight / 3, mode), mode, { codeBlocks: this.codeBlocks });
    if (start) this.setCurrent(start);
    if (mode === 'area') this.enterArea();
    this.overlay.announce(
      `Picking a ${MODE_LABEL[mode].toLowerCase()}. Move the mouse or use the arrow keys. Enter saves, Escape stops, Tab goes to the capture bar.`,
    );
  }

  private attachPickListeners() {
    this.listen('resize', () => this.bar?.fit());
    // The area is in page coordinates: its frame follows the page as it scrolls.
    this.listen('scroll', () => {
      if (this.state === 'motion') this.renderMotion();
      else if (this.mode === 'area' || this.areaDrag) this.renderArea();
    });
    this.listen('mousemove', (e) => this.onMove(e as MouseEvent));
    // Picking cancels pointerdown, so Chrome sends no mouse events while a button is held:
    // an Area drag follows the pointer events instead.
    this.listen('pointermove', (e) => (this.areaDrag || this.motionPress) && this.onMove(e as MouseEvent));
    // A drag also ends when Chrome takes the pointer away or the window loses focus.
    this.listen('pointercancel', (e) => e.isTrusted && this.endDrag());
    this.listen('blur', (e) => e.isTrusted && e.target === e.currentTarget && this.endDrag());
    this.listen('keydown', (e) => this.onKey(e as KeyboardEvent));
    for (const type of BLOCKING_EVENTS) this.listen(type, (e) => this.onPointer(e as MouseEvent));
  }

  /**
   * After a part is saved, picking carries on in the same mode: the bar comes
   * back and the next click saves the next thing. Esc or Done ends it.
   */
  private resumePicking(mode: PickMode) {
    this.state = 'picking';
    this.mode = mode;
    this.overlay.showShield();
    if (this.bar) {
      this.bar.setMode(mode);
      this.bar.el.removeAttribute('data-away');
      if (!this.bar.el.isConnected) this.overlay.layer.append(this.bar.el);
    }
    this.attachPickListeners();
    if (mode === 'motion') {
      this.motionTarget = null;
      this.motionBar?.el.remove();
      this.leaveArea();
    }
    if (mode === 'area') {
      // The saved area is done: draw the next one.
      this.leaveArea();
      this.enterArea();
      this.overlay.announce('Saved. Drag to draw another area, Escape when done.');
      return;
    }
    this.highlight?.flash('Saved. Click to save another, Esc when done', 2000);
  }

  /** After a save that ends the flow: the page works again at once; the toast stays a while. */
  private settle() {
    this.removeListeners();
    this.overlay.hideShield();
    this.highlight?.hide();
    this.dropBar();
    // The card was raised for a bar that is not coming back: it settles to the corner.
    this.progress?.el.removeAttribute('data-raised');
    this.state = 'idle';
    this.escapeStops();
  }

  private async openSave(id: string): Promise<boolean> {
    const reply = await send<AppOpenReply>({ type: 'app:open', target: { save: id } }).catch(() => undefined);
    return Boolean(reply?.ok);
  }

  private chooseBarItem(item: BarItem) {
    if (item === 'done') return this.stop();
    if (item === 'found') return this.openFound('fonts');
    if (item === 'page') return this.chooseSpaceThen((space) => this.savePage(space), 'Whole page');
    if (item === 'link') return this.chooseSpaceThen((space) => this.saveLink(space), 'Link');
    // Leaving Area, or a Motion drag for a mode with no area: the rectangle goes.
    if ((this.mode === 'area' || this.areaDrag) && item !== 'area' && item !== this.mode) this.leaveArea();
    this.mode = item;
    this.bar?.setMode(item);
    if (this.state === 'choosing') this.backToPicking();
    if (item === 'area') {
      this.enterArea();
      this.overlay.announce('Area mode. Drag to draw an area, then press Return to save it.');
      return;
    }
    const retarget = targetFor(this.current, item, { codeBlocks: this.codeBlocks });
    if (retarget) this.setCurrent(retarget);
    else {
      this.current = null;
      this.highlight?.hide();
    }
    this.overlay.announce(`${MODE_LABEL[item]} mode.`);
  }

  private setCurrent(el: Element) {
    this.current = el;
    const r = el.getBoundingClientRect();
    // A code block in Section mode is saved as Code, and the outline says so.
    this.currentCode = this.codeBlocks && this.mode === 'section' && codeBlockFor(el) === el ? readCodeBlock(el, location) : null;
    const code = this.currentCode;
    // Motion mode says what moves here before anyone clicks.
    const text = code
      ? code.partial
        ? `Code · ${plural(code.lines, 'line', 'lines')} on screen`
        : `Code · ${languageName(code.language.id)} · ${plural(code.lines, 'line', 'lines')}`
      : this.mode === 'motion'
        ? motionHint(el)
        : `${MODE_LABEL[this.mode]} · ${Math.round(r.width)} × ${Math.round(r.height)}`;
    const hint = this.state === 'picking' && (this.showKeys || this.usedKeys);
    this.highlight?.show(el, text, { hint, sectionKey: hint && Boolean(code) });
  }

  /** Our own UI, except the shield, which stands in for the page. */
  private ownUi(e: Event): boolean {
    return this.overlay.owns(e) && !this.overlay.onShield(e);
  }

  /**
   * The pointer may reach a code block before the app has answered: once code
   * blocks count, outline again what is under it, and say Code. Only while the outline is
   * still what that point gave, never over a part chosen with the keys.
   */
  private outlineCodeAgain() {
    const at = this.lastPointer ?? { x: window.innerWidth / 2, y: window.innerHeight / 3 };
    const stack = this.elementsAt(at.x, at.y);
    if (!this.current || this.current !== targetInStack(stack, this.mode, { codeBlocks: !this.codeBlocks })) return;
    const el = targetInStack(stack, this.mode, { codeBlocks: this.codeBlocks });
    if (!el) return;
    if (el !== this.current) this.downStack = [];
    // Section mode may pick the same pre either way; its outline still turns into Code.
    this.setCurrent(el);
  }

  /**
   * Every page element at a point, top first. Image mode also looks into a
   * frame from this site under the pointer (a code playground's result), so
   * a picture there can be saved; the other modes take the frame as a whole.
   */
  private elementsAt(x: number, y: number, mode: PickMode = this.mode): Element[] {
    const stack = this.overlay.pageElementsAt(x, y);
    return mode === 'image' || mode === 'icon' ? elementsThroughFrames(stack, x, y) : stack;
  }

  private onMove(e: MouseEvent) {
    if (!e.isTrusted || this.state !== 'picking') return;
    // No button held: the release never reached us, so the drag ends here.
    if ((this.areaDrag || this.motionPress) && e.buttons === 0) return this.endDrag();
    const at = { x: e.clientX, y: e.clientY };
    if (this.areaDrag) {
      // A press alone never scrolls the page: the edge scroll waits for the pointer to move.
      if (!this.areaDrag.moved && this.areaPointer && (at.x !== this.areaPointer.x || at.y !== this.areaPointer.y)) this.areaDrag.moved = true;
      this.areaPointer = at;
      this.areaMoveTo(at);
      return;
    }
    if (this.mode === 'area') {
      if (!this.ownUi(e)) this.areaCursor(at);
      return;
    }
    // Motion: a press that moves draws an area to record.
    if (this.mode === 'motion' && this.motionPress && Math.hypot(at.x - this.motionPress.x, at.y - this.motionPress.y) >= DRAG_START) {
      this.areaDrag = { handle: 'draw', from: toPage(this.motionPress, this.scroll), start: null, moved: true };
      this.areaPointer = at;
      this.motionPress = null;
      this.motionDragged = true;
      this.current = null;
      this.highlight?.hide();
      this.areaScrollLoop();
      this.areaMoveTo(at);
      return;
    }
    if (this.ownUi(e)) return;
    this.lastPointer = { x: e.clientX, y: e.clientY };
    const el = targetInStack(this.elementsAt(e.clientX, e.clientY), this.mode, { codeBlocks: this.codeBlocks });
    if (el && el !== this.current) {
      this.downStack = [];
      this.setCurrent(el);
    }
  }

  private onPointer(e: MouseEvent) {
    if (!e.isTrusted) return;
    // A drag ends wherever the button is let go, over our own UI too.
    if (e.type === 'pointerup' && (this.areaDrag || this.motionPress)) {
      if (!this.ownUi(e)) {
        e.preventDefault();
        e.stopImmediatePropagation();
      }
      return this.endDrag();
    }
    if (this.ownUi(e)) return;
    // Clicks on the shield never reach the page, in any state.
    if (this.state !== 'picking' && !this.overlay.onShield(e)) return;
    e.preventDefault();
    e.stopImmediatePropagation();
    if (this.state === 'picking' && this.mode === 'area') {
      if (e.button !== 0) return;
      if (e.type === 'pointerdown') this.areaDown(e);
      else if (e.type === 'pointerup') this.areaUp();
      return;
    }
    if (this.state === 'picking' && this.mode === 'motion' && e.button === 0) {
      if (e.type === 'pointerdown') {
        this.motionPress = { x: e.clientX, y: e.clientY };
        this.motionDragged = false;
      } else if (e.type === 'click') {
        // The click that ends a drag chose an area already.
        if (this.motionDragged) this.motionDragged = false;
        else {
          const el = targetInStack(this.elementsAt(e.clientX, e.clientY), this.mode) ?? this.current;
          if (el) this.chooseMotion({ el });
        }
      }
      return;
    }
    if (this.state === 'picking' && e.type === 'click' && e.button === 0) {
      const el = targetInStack(this.elementsAt(e.clientX, e.clientY), this.mode, { codeBlocks: this.codeBlocks }) ?? this.current;
      if (el) {
        if (el !== this.current) this.setCurrent(el);
        void this.select(e.shiftKey, { asSection: e.altKey });
      }
    }
  }

  private onKey(e: KeyboardEvent) {
    if (!e.isTrusted) return;
    // The ? sheet first: Esc or ? closes it, wherever the focus went.
    if (this.sheet) {
      if (e.key === 'Escape' || e.key === '?') {
        e.preventDefault();
        e.stopImmediatePropagation();
        this.closeSheet();
      }
      return;
    }
    // ? shows every shortcut, from the page or from our bars, never from a field.
    // Never while the recorder starts: the sheet would be in the video.
    const starting = this.recordLook || Boolean(this.recordStarting);
    if ((this.state === 'picking' || this.state === 'motion') && !starting && e.key === '?' && !e.metaKey && !e.ctrlKey && !e.altKey && !inField(e)) {
      e.preventDefault();
      e.stopImmediatePropagation();
      this.openSheet();
      return;
    }
    // In Motion its own bar's buttons take R, T and Esc too; Return there presses the button.
    const focused = this.overlay.owns(e) ? this.overlay.focused() : null;
    const fromMotionBar = this.state === 'motion' && Boolean(this.motionBar?.el.isConnected) && Boolean(focused && this.motionBar!.el.contains(focused));
    if (this.overlay.owns(e) && !(fromMotionBar && e.key !== 'Enter' && e.key !== ' ')) return;
    if (this.state === 'motion') {
      // Return or R records; T saves a part's timing; Esc goes back to picking. Letters never in a field.
      const letter = !inField(e);
      if (e.key === 'Enter') void this.record();
      else if (letter && plainKey(e, 'r')) void this.record();
      else if (letter && plainKey(e, 't') && this.motionTarget?.el) this.saveTiming();
      else if (e.key === 'Escape') this.cancelMotion();
      else return;
      e.preventDefault();
      e.stopImmediatePropagation();
      return;
    }
    if (this.state !== 'picking') {
      if (e.key === 'Escape' && (this.state === 'choosing' || this.state === 'panel')) {
        e.preventDefault();
        this.stop();
      }
      return;
    }
    const handled = this.pickKey(e);
    if (handled) {
      e.preventDefault();
      e.stopImmediatePropagation();
    }
  }

  private pickKey(e: KeyboardEvent): boolean {
    if (e.metaKey || e.ctrlKey) return false;
    // In Area ⌥ resizes with the arrows.
    if (this.mode === 'area') return this.areaKey(e);
    // ⌥ only with Return: it saves a code block as a section.
    if (e.altKey && e.key !== 'Enter') return false;
    const cur = this.current;
    switch (e.key) {
      case 'Escape':
        this.escape();
        return true;
      case 'Enter':
        if (cur && this.mode === 'motion') this.chooseMotion({ el: cur });
        else if (cur) void this.select(e.shiftKey, { asSection: e.altKey });
        return true;
      case 'ArrowUp': {
        this.usedKeys = true;
        const parent = cur?.parentElement;
        if (cur && parent && parent !== document.body && parent !== document.documentElement) {
          this.downStack.push(cur);
          this.setCurrent(parent);
          this.announceCurrent();
        }
        return true;
      }
      case 'ArrowDown': {
        this.usedKeys = true;
        if (!cur) return true;
        const back = this.downStack.pop();
        const child = back && cur.contains(back) ? back : [...cur.children].find(visible);
        if (child) {
          this.setCurrent(child);
          this.announceCurrent();
        }
        return true;
      }
      case 'ArrowLeft':
      case 'ArrowRight': {
        if (!cur) return true;
        let sib = e.key === 'ArrowLeft' ? cur.previousElementSibling : cur.nextElementSibling;
        while (sib && !visible(sib)) sib = e.key === 'ArrowLeft' ? sib.previousElementSibling : sib.nextElementSibling;
        if (sib) {
          this.downStack = [];
          this.setCurrent(sib);
          this.announceCurrent();
        }
        return true;
      }
      case 'Tab':
        if (e.shiftKey) return false;
        this.bar?.focus();
        return true;
      default: {
        const item = CaptureBar.itemForKey(e.key);
        if (item) {
          this.chooseBarItem(item);
          return true;
        }
        return false;
      }
    }
  }

  /** Will Esc now only remove the area drawn, and keep picking? */
  private removesArea(): boolean {
    return this.state === 'picking' && this.mode === 'area' && Boolean(this.area);
  }

  /**
   * Esc with the focus in the capture bar, as onKey handles it on the page:
   * with a Motion target chosen it goes back to picking; while picking an
   * area goes first, then picking ends; Save to or a panel closes.
   */
  private escapeFromBar() {
    if (this.state === 'motion') this.cancelMotion();
    else if (this.state === 'picking') this.escape();
    else if (this.state === 'choosing' || this.state === 'panel') this.stop();
  }

  /** Esc while picking, on the page or in the bar: in Area it removes the area first; else picking ends. */
  private escape() {
    if (this.removesArea()) {
      this.leaveArea();
      this.enterArea();
      this.overlay.announce('Area removed. Drag to draw another, or Escape to stop.');
      return;
    }
    this.stop();
  }

  private announceCurrent() {
    if (!this.current) return;
    const r = this.current.getBoundingClientRect();
    this.overlay.announce(`${titleFor(this.current, this.mode)}, ${Math.round(r.width)} by ${Math.round(r.height)}`);
  }

  // Every shortcut -------------------------------------------------------------

  /** The ? sheet over the page, while picking or in Motion. Esc closes it, and picking goes on. */
  private openSheet() {
    if (this.sheet) return;
    const back = document.activeElement;
    const el = shortcutSheet(() => this.closeSheet());
    this.sheet = { el, back };
    this.overlay.layer.append(el);
    this.overlay.announce('Keyboard shortcuts. Escape closes them.');
  }

  /** Closes the ? sheet; `refocus` gives the focus back to where it was. */
  private closeSheet(refocus = true) {
    const sheet = this.sheet;
    if (!sheet) return;
    this.sheet = null;
    sheet.el.remove();
    if (refocus && sheet.back instanceof HTMLElement && sheet.back.isConnected && sheet.back !== document.body) sheet.back.focus({ preventScroll: true });
    else if (refocus) {
      (document.activeElement as HTMLElement | null)?.blur?.();
      this.overlay.host.blur();
    }
  }

  // Choosing a space --------------------------------------------------------

  /** Asks the app every time: the call is cheap and a space made in the app meanwhile shows up. */
  private async loadSpaces(): Promise<{ ok: true; spaces: Space[] } | { ok: false; error: HostError }> {
    const reply = await send<HostSpacesReply>({ type: 'host:spaces' });
    if (reply?.ok) return reply;
    return { ok: false, error: reply?.error ?? { code: 'disconnected', message: 'No reply' } };
  }

  private prefetchSpaces(): Promise<Prefetched> {
    const prefetch = (async (): Promise<Prefetched> => {
      const [ping, result, preferred] = await Promise.all([
        send<HostPingReply>({ type: 'host:ping' }).catch(() => null),
        this.loadSpaces(),
        lastSpace(),
      ]);
      return { result, preferred, kinds: ping?.ok ? ping.kinds : undefined };
    })();
    this.prefetch = prefetch;
    return prefetch;
  }

  private spacesNow(): Promise<Prefetched> {
    return this.prefetch ?? this.prefetchSpaces();
  }

  /** Picking cannot lead to a save (no app, setup not done): say so before anyone picks. */
  private blockPicking(error: HostError, retry: () => void) {
    this.removeListeners();
    this.highlight?.hide();
    this.dropBar();
    this.overlay.hideShield();
    this.state = 'idle';
    this.showNotice(error, retry);
  }

  /**
   * With one space the pick saves there at once; with more, or with Shift
   * held, Save to opens.
   */
  private async select(shift = false, opts: { asSection?: boolean } = {}) {
    const el = this.current;
    if (!el) return;
    const code = !opts.asSection && this.currentCode?.el === el ? this.currentCode : null;
    this.state = 'choosing';
    this.highlight?.setState(null);
    const mode = this.mode;
    const p = await this.spacesNow();
    if (this.state !== 'choosing' || this.current !== el) return;
    const only = p.result.ok && p.result.spaces.length === 1 && !shift ? p.result.spaces[0]! : null;
    const save = (space: Space) => (code ? this.saveCodeBlock(code, space) : this.savePart(el, mode, space));
    if (only) {
      void send({ type: 'storage:lastSpace', folder: only.folder });
      return save(only);
    }
    void this.showPicker(save, () => this.backToPicking());
  }

  private backToPicking() {
    this.picker?.el.remove();
    this.picker = null;
    this.bar?.el.removeAttribute('data-away');
    this.state = 'picking';
    if (this.mode === 'area') return this.renderArea();
    if (this.current) this.setCurrent(this.current);
  }

  // Area ------------------------------------------------------------------

  private get scroll(): Point {
    return { x: window.scrollX, y: window.scrollY };
  }

  /**
   * The page an area can cover: its content, at least the part of the window
   * it shows. Never a classic scrollbar beside it (pageSize), which would be
   * drawn into the picture as a grey strip.
   */
  private docSize() {
    const root = document.documentElement;
    const view = pageSize();
    return { width: Math.max(root.scrollWidth, view.width), height: Math.max(root.scrollHeight, view.height) };
  }

  /** Area mode: no outline under the pointer, a crosshair, and the rectangle when there is one. */
  private enterArea() {
    this.current = null;
    this.currentCode = null;
    this.highlight?.hide();
    this.overlay.shield.style.cursor = 'crosshair';
    this.renderArea();
  }

  private leaveArea() {
    this.area = null;
    this.areaDrag = null;
    cancelAnimationFrame(this.areaScrollFrame);
    this.areaFrame?.hide();
    this.overlay.shield.style.cursor = '';
  }

  private renderArea() {
    if (!this.area) return void this.areaFrame?.hide();
    this.areaFrame ??= this.newAreaFrame();
    const r = rounded(this.area);
    this.areaFrame.show(toClient(r, this.scroll), this.areaDrag ? areaLabel(r) : `${areaLabel(r)} · Return to save`, { save: !this.areaDrag });
  }

  /**
   * Area and Motion share one frame, whichever made it first: its Save does
   * what the mode on screen needs. Motion shows no Save, so there it does nothing.
   */
  private newAreaFrame(): AreaFrame {
    return new AreaFrame(this.overlay.passive, this.overlay.layer, () => {
      if (this.mode === 'area') void this.selectArea(false);
    });
  }

  private areaDown(e: MouseEvent) {
    const p = toPage({ x: e.clientX, y: e.clientY }, this.scroll);
    const handle = this.area ? handleAt(this.area, p) : null;
    this.areaDrag = handle && this.area ? { handle, from: p, start: { ...this.area }, moved: false } : { handle: 'draw', from: p, start: null, moved: false };
    this.areaPointer = { x: e.clientX, y: e.clientY };
    this.areaScrollLoop();
  }

  private areaMoveTo(client: Point) {
    const d = this.areaDrag;
    if (!d) return;
    const p = toPage(client, this.scroll);
    const next = d.handle === 'draw' ? fromPoints(d.from, p) : adjust(d.start!, d.handle, p.x - d.from.x, p.y - d.from.y);
    // Moving keeps the size and slides back inside; drawing or resizing is cut at the edge.
    this.area = d.handle === 'move' ? clampTo(next, this.docSize()) : cutTo(next, this.docSize());
    this.renderArea();
  }

  private areaUp() {
    const d = this.areaDrag;
    this.areaDrag = null;
    cancelAnimationFrame(this.areaScrollFrame);
    if (this.area && !bigEnough(this.area)) {
      // A click, or a drag too small to save: a fresh draw goes; an adjusted one keeps the minimum.
      this.area = d?.handle === 'draw' ? null : { ...this.area, width: Math.max(this.area.width, MIN_AREA), height: Math.max(this.area.height, MIN_AREA) };
    }
    this.renderArea();
    if (this.area) this.overlay.announce(`${areaLabel(rounded(this.area))}. Return saves it, Escape removes it.`);
  }

  /**
   * Ends a press or drag in progress as a release does: in Area the rectangle
   * stays, in Motion the area drawn is chosen. The edge scroll stops with it.
   */
  private endDrag() {
    this.motionPress = null;
    if (!this.areaDrag) return;
    this.areaUp();
    if (this.mode === 'motion' && this.state === 'picking' && this.area) this.chooseMotion({ el: null, area: this.area });
  }

  /** While a drag holds the pointer near the window's top or bottom, the page scrolls and the area follows. */
  private areaScrollLoop() {
    cancelAnimationFrame(this.areaScrollFrame);
    const tick = () => {
      if (!this.areaDrag || !this.areaPointer) return;
      const dy = this.areaDrag.moved ? edgeScroll(this.areaPointer.y, window.innerHeight) : 0;
      if (dy) {
        window.scrollBy({ top: dy, behavior: 'instant' as ScrollBehavior });
        this.areaMoveTo(this.areaPointer);
      }
      this.areaScrollFrame = requestAnimationFrame(tick);
    };
    this.areaScrollFrame = requestAnimationFrame(tick);
  }

  private areaCursor(client: Point) {
    const handle = this.area ? handleAt(this.area, toPage(client, this.scroll)) : null;
    this.overlay.shield.style.cursor = handle ? AREA_CURSORS[handle] : 'crosshair';
  }

  private areaKey(e: KeyboardEvent): boolean {
    // The arrows move the area drawn (1 px, 10 px with Shift), ⌥ resizes it; never in a field of the page.
    const area = this.area;
    if (area && !this.areaDrag && e.key.startsWith('Arrow') && !inField(e)) {
      const next = nudge(area, e.key, { shift: e.shiftKey, alt: e.altKey }, this.docSize());
      if (!next) return false;
      this.area = next;
      this.renderArea();
      this.overlay.announce(areaLabel(rounded(next)));
      return true;
    }
    if (e.altKey && e.key !== 'Enter') return false;
    switch (e.key) {
      case 'Escape':
        this.escape();
        return true;
      case 'Enter':
        if (this.area) void this.selectArea(e.shiftKey);
        return true;
      case 'Tab':
        if (e.shiftKey) return false;
        this.bar?.focus();
        return true;
      default: {
        const item = CaptureBar.itemForKey(e.key);
        if (item) {
          this.chooseBarItem(item);
          return true;
        }
        return false;
      }
    }
  }

  /** Save to for the area, as for a pick: with one space it saves at once, unless Shift. */
  private async selectArea(shift: boolean) {
    // Return while the button is still held: the drag ends here, as a release would.
    if (this.areaDrag) this.areaUp();
    const area = this.area ? rounded(this.area) : null;
    if (!area || !bigEnough(area) || this.state !== 'picking') return;
    this.state = 'choosing';
    const p = await this.spacesNow();
    if (this.state !== 'choosing') return;
    // The page only, never a classic scrollbar beside it, and no taller than a section.
    const cut = onPage({ ...area, height: Math.min(area.height, MAX_AREA_HEIGHT) });
    const save = (space: Space) => this.saveArea(cut, space);
    const only = p.result.ok && p.result.spaces.length === 1 && !shift ? p.result.spaces[0]! : null;
    if (only) {
      void send({ type: 'storage:lastSpace', folder: only.folder });
      return save(only);
    }
    void this.showPicker(save, () => this.backToPicking());
  }

  /** The smallest element that holds the whole area: its code is the area's code. */
  private areaContainer(area: Rect): Element {
    const client = toClient(area, this.scroll);
    const x = Math.min(Math.max(client.x + client.width / 2, 0), window.innerWidth - 1);
    const y = Math.min(Math.max(client.y + client.height / 2, 0), window.innerHeight - 1);
    for (let el: Element | null = this.overlay.pageElementsAt(x, y)[0] ?? document.body; el && el !== document.documentElement; el = el.parentElement) {
      const r = el.getBoundingClientRect();
      if (contains({ x: r.x + window.scrollX, y: r.y + window.scrollY, width: r.width, height: r.height }, area)) return el;
    }
    return document.body ?? document.documentElement;
  }

  /** The nearest heading inside the area, else "Area on <domain>". A recorded area in a post is named after the post. */
  private areaTitle(container: Element, area: Rect, kind: 'section' | 'motion' = 'section'): string {
    const post = kind === 'motion' ? postAround(container)?.title : null;
    if (post) return post;
    const headings = [...container.querySelectorAll('h1, h2, h3, h4, h5, h6')]
      .map((el) => {
        const r = el.getBoundingClientRect();
        const page = { x: r.x + window.scrollX, y: r.y + window.scrollY, width: r.width, height: r.height };
        const inside = intersect(page, area);
        return { el, top: page.y, share: inside && page.width * page.height > 0 ? (inside.width * inside.height) / (page.width * page.height) : 0 };
      })
      .filter((h) => h.share >= 0.5 && (h.el.textContent ?? '').trim())
      .sort((a, b) => a.top - b.top);
    const text = (headings[0]?.el.textContent ?? '').replace(/\s+/g, ' ').trim();
    return text ? text.slice(0, 120) : `Area on ${location.hostname.replace(/^www\./, '')}`;
  }

  // Motion: choose, record, save ---------------------------------------------

  /** A part (its border box) or an area, framed, with Record, Save timing for a part, and Cancel. */
  private chooseMotion(target: { el: Element; area?: undefined } | { el: null; area: Rect }) {
    const area = target.el ? (() => {
      const r = target.el.getBoundingClientRect();
      return { x: r.x + window.scrollX, y: r.y + window.scrollY, width: r.width, height: r.height };
    })() : target.area;
    this.motionTarget = { el: target.el, area: rounded(area) };
    this.state = 'motion';
    this.current = null;
    this.highlight?.hide();
    this.bar?.el.setAttribute('data-away', '');
    this.motionBar ??= new MotionBar(
      {
        record: () => void this.record(),
        saveTiming: () => this.saveTiming(),
        stop: () => void this.stopRecording(),
        cancel: () => (this.recording ? void this.cancelRecording() : this.cancelMotion()),
      },
      // A tip over the area while it records: the recorder keeps its last picture there.
      () => this.sendCrop(),
    );
    this.motionBar.choose(Boolean(target.el));
    if (!this.motionBar.el.isConnected) this.overlay.layer.append(this.motionBar.el);
    this.renderMotion();
    this.overlay.announce(`${target.el ? 'This part is chosen. R or Return records it, T saves its timing' : 'This area is chosen. R or Return records it'}, Escape goes back.`);
  }

  /** Places the frame, its label and the bar. True when the bar moved. */
  private renderMotion(): boolean {
    const t = this.motionTarget;
    if (!t) return false;
    this.areaFrame ??= this.newAreaFrame();
    const r = t.recorded ?? t.area;
    const client = toClient(r, this.scroll);
    const elapsed = this.recording ? performance.now() - this.recording.started : 0;
    const recording = Boolean(this.recording) || this.recordLook;
    // The bar first: the label keeps clear of it where it now is. While the
    // page scrolls under a recording the bar stays put, and moves once the
    // page is still (scrollEnded), rather than jumping with every turn.
    const moved = this.recordScroll ? false : (this.motionBar?.placeAway(client) ?? false);
    const label = this.recording ? recordingLabel(elapsed) : this.recordLook ? this.recordWaiting : `Motion · ${Math.round(r.width)} × ${Math.round(r.height)}`;
    this.areaFrame.show(client, label, { save: false, recording });
    return moved;
  }

  /** Back to picking in Motion, nothing kept. */
  private cancelMotion() {
    this.recordLook = false;
    this.motionTarget = null;
    this.motionBar?.el.remove();
    this.areaFrame?.hide();
    this.area = null;
    this.bar?.el.removeAttribute('data-away');
    this.state = 'picking';
    this.overlay.announce('Motion mode.');
  }

  /** Save timing: the chosen part's timing alone, as Motion saved it before recording came. */
  private saveTiming() {
    const el = this.motionTarget?.el;
    if (!el) return;
    this.motionBar?.el.remove();
    this.areaFrame?.hide();
    this.motionTarget = null;
    this.state = 'picking';
    this.setCurrent(el);
    void this.select(false);
  }

  /**
   * Records the chosen part or area. The page is the person's again while it
   * records (no shield), so they can hover, click and scroll in it; the frame
   * and the bar sit outside the area, so they are not in the video.
   */
  private async record() {
    const t = this.motionTarget;
    if (!t || this.recording || this.recordLook || this.state !== 'motion') return;
    // A start cancelled a moment ago may still be on its way: its cancel goes to the background before this start does.
    const before = this.recordStarting;
    if (before) {
      await before;
      if (this.motionTarget !== t || this.recording || this.recordLook || this.state !== 'motion') return;
    }
    let started!: () => void;
    const starting = (this.recordStarting = new Promise<void>((r) => (started = r)));
    try {
      await this.startRecording(t);
    } finally {
      if (this.recordStarting === starting) this.recordStarting = null;
      started();
    }
  }

  private async startRecording(t: MotionTarget) {
    // Only what is in the window can be recorded. The page stays where it is
    // when the area, as it will be recorded, is in view already; else one
    // instant scroll, the least that brings it in (never smooth, which a
    // page's own scroll-behavior would make it).
    let client = toClient(t.area, this.scroll);
    const needed = scrollToRecord(client, pageSize(), { label: LABEL_ROOM, bar: BAND });
    if (needed) {
      window.scrollBy({ left: needed.dx, top: needed.dy, behavior: 'instant' as ScrollBehavior });
      await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
      if (this.state !== 'motion' || this.motionTarget !== t) return;
      client = toClient(t.area, this.scroll);
    }
    // What is bigger than the window is cut to it: the frame, the video and the save are that rectangle.
    // The cut stops at a classic scrollbar, and leaves room outside it for the label and the bar.
    // The tab's frames are the whole window, scrollbar too, so their scale comes from `view`.
    const view = { width: window.innerWidth, height: window.innerHeight };
    const inView = recordedRect(client, pageSize(), { label: LABEL_ROOM, bar: BAND });
    const scroll = this.scroll;
    if (inView) {
      t.recorded = { ...inView, x: inView.x + scroll.x, y: inView.y + scroll.y };
      this.recordAnchor = this.anchorFor(t, inView);
      this.recordView = view;
      // The frame turns red (its handles go) and is on screen before the
      // recorder starts, so the video's very first frame is already right.
      // Its label says it is starting, until the recorder records.
      this.recordWaiting = 'Starting to record';
      this.recordLook = true;
      this.renderMotion();
      await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
      if (this.state !== 'motion' || this.motionTarget !== t) return;
    }
    const dpr = window.devicePixelRatio;
    // Where the screen shows the area, also pinch zoomed: the recorder's very first frame is cut right.
    const shownCrop = inView ? inVisualViewport(inView, visualZoom()) : null;
    let reply: SharedStart | { ok: false; error: string; reason?: RecordingEnd };
    if (!shownCrop) reply = { ok: false, error: 'The area is not in the window' };
    else if (this.blankStarts >= 2) reply = await this.recordShared(shownCrop, dpr);
    else {
      const started = await send<{ ok: true } | { ok: false; error: string; reason?: RecordingEnd }>({ type: 'rec:start', crop: shownCrop, view, dpr, mark: this.frameMark() }).catch((e: unknown) => ({ ok: false as const, error: String(e) }));
      reply = started.ok ? { ok: true, link: backgroundRecorder } : started;
      const blank = !started.ok && (('reason' in started && started.reason) || endReason(started.error)) === 'blank';
      this.blankStarts = blank ? this.blankStarts + 1 : started.ok ? 0 : this.blankStarts;
      // The browser lent the tab but sent no picture of it: this page asks
      // the person to share the tab with it instead, and records it here.
      if (!started.ok && blank && this.state === 'motion' && this.motionTarget === t) {
        console.warn('CreativeVault:', started.error);
        reply = await this.recordShared(shownCrop, dpr);
      }
    }
    this.recordLook = false;
    if (this.state !== 'motion' || this.motionTarget !== t) {
      // Cancelled while the recorder started: it must not go on recording.
      if (reply.ok) reply.link.cancel();
      return;
    }
    if (!reply.ok) {
      console.warn('CreativeVault:', reply.error);
      this.cancelMotion();
      const reason = ('reason' in reply && reply.reason) || endReason(reply.error);
      if (reason === 'again') this.showWords('Record again to share this tab', 'This browser sends no picture to extensions. Record again, then share this tab.');
      // The browser refusing the tab, or one that cannot record, say so; anything else, to start again.
      else if (reason === 'refused' || reason === 'unsupported' || reason === 'busy' || reason === 'blank' || reason === 'declined') this.showWords(endWords(reason));
      else this.showWords('Couldn’t record this area', 'Start capturing again from the CreativeVault button, then record.');
      return;
    }
    const link = reply.link;
    // The focus was on our bar (Record clicked) or on nothing of the page:
    // Stop and save takes it, so S and Return stop from there. A part of the
    // page that had it (R pressed there) keeps it, with its own keys.
    const focused = document.activeElement;
    const focusOurs = !focused || focused === document.body || focused === document.documentElement || focused === this.overlay.host;
    this.state = 'recording';
    this.removeListeners();
    this.overlay.hideShield();
    this.listen('keydown', (e) => this.recordingKey(e as KeyboardEvent));
    // The window scrolls: the frame hides while it moves, and the crop
    // follows, which holds the recorder from a moment before (AreaPainter).
    // An element scrolling inside the page (a list, a carousel) does not move
    // the area, and changes nothing here.
    this.recordScrolledTo = this.scroll;
    this.listen('scroll', () => {
      this.followLayout();
      const at = this.scroll;
      const was = this.recordScrolledTo;
      if (was && at.x === was.x && at.y === was.y) return;
      this.recordScrolledTo = at;
      this.scrolled(false);
      this.renderMotion();
      this.sendCrop();
    });
    // Just before a wheel turn scrolls the window. Never prevented here. Not
    // passive, so Chrome runs it before it moves the page; it listens after
    // the page's own listeners, which may keep the turn for themselves (a map
    // zooming, a slider), and then nothing scrolls. It works out where the
    // turn goes once per turn of the wheel, not at every event of it.
    this.listen(
      'wheel',
      (e) => {
        const w = e as WheelEvent;
        if (!w.isTrusted || w.defaultPrevented || this.recordScroll) return;
        const d = wheelDelta(w);
        if (!d) return;
        const last = this.recordWheel;
        if (last && w.timeStamp - last.at < SCROLL_STILL_MS && last.dx === d.dx && last.dy === d.dy) {
          last.at = w.timeStamp;
          return;
        }
        const openRoot = (el: Element) => (el instanceof HTMLElement ? (chrome.dom?.openOrClosedShadowRoot?.(el) ?? el.shadowRoot) : null);
        if (scrollsWindow(wheelPath(w, openRoot), d)) {
          this.recordWheel = null;
          this.scrolled(true);
        } else this.recordWheel = { at: w.timeStamp, ...d };
      },
      { passive: false },
    );
    // A zoom, a pinch or a resize: the tab's frames no longer match the crop.
    // The page may lay itself out again: the crop follows what it records.
    this.listen('resize', () => {
      this.followLayout();
      this.scrolled(true);
    });
    const viewport = window.visualViewport;
    if (viewport) {
      const changed = () => this.scrolled(true);
      viewport.addEventListener('resize', changed);
      viewport.addEventListener('scroll', changed);
      this.recordViewportOff = () => {
        viewport.removeEventListener('resize', changed);
        viewport.removeEventListener('scroll', changed);
      };
    }
    document.addEventListener('visibilitychange', this.onRecordingHidden);
    this.recording = { started: performance.now(), stopping: false, timer: setInterval(() => this.tickRecording(), 250), link };
    this.motionBar?.recording();
    if (focusOurs) this.motionBar?.focusStop();
    // The window may have changed size while the recorder started (a browser's sharing bar).
    this.followLayout();
    this.renderMotion();
    // The page may have scrolled while the recorder started: the crop follows it now, not at the next scroll.
    this.recordCropSent = null;
    this.sendCrop();
    this.overlay.announce('Recording. Escape stops and saves it, and so do S and Return on Stop and save. It stops by itself after 30 seconds.');
  }

  /** What the recorded rectangle sits on: the part, or the page's element at the middle of the area, as the window shows it now. */
  private anchorFor(t: MotionTarget, shown: Rect): { el: Element; at: Point } | null {
    // Never one of our own hosts, of which a page can hold more than one.
    const el = t.el?.isConnected ? t.el : this.overlay.pageElementsAt(shown.x + shown.width / 2, shown.y + shown.height / 2).find((e) => !e.hasAttribute('data-creativevault'));
    if (!el || el === document.documentElement || el === document.body) return null;
    return { el, at: laidOut(el) };
  }

  /**
   * The window changed size: the page may have laid itself out again, which
   * moves what is recorded on the page (a hero as tall as the window above
   * it), and the browser may have scrolled to keep it in place on screen
   * (scroll anchoring). Either way the recorded rectangle moves with what it
   * sits on, so the crop stays on it. Never a scroll of ours. A scroll alone
   * (the person's) moves nothing here: the crop follows the window as before.
   */
  private followLayout() {
    const t = this.motionTarget;
    const was = this.recordView;
    if (!t?.recorded || !was) return;
    const view = { width: window.innerWidth, height: window.innerHeight };
    if (view.width === was.width && view.height === was.height) return;
    this.recordView = view;
    const anchor = this.recordAnchor;
    if (!anchor?.el.isConnected) return;
    const at = laidOut(anchor.el);
    const dx = at.x - anchor.at.x;
    const dy = at.y - anchor.at.y;
    anchor.at = at;
    if (dx || dy) t.recorded = { ...t.recorded, x: t.recorded.x + dx, y: t.recorded.y + dy };
  }

  /**
   * Keys while Motion records: Esc stops it and saves it, as Stop and save
   * does, so nothing is lost; Cancel stays on its button. The page is the
   * person's while it records, so S and Return stop only on our bar (where
   * Record leaves the focus): on the page they are its own (a button, a
   * menu, a game). None of them while the person types in a field of the
   * page, and Return on Cancel presses Cancel.
   */
  private recordingKey(e: KeyboardEvent) {
    if (!e.isTrusted || !this.recording || e.metaKey || e.ctrlKey || e.altKey || inField(e)) return;
    if (e.key !== 'Escape') {
      // The key is on our bar when one of its buttons has the focus: the event's path cannot say so, as the root is closed.
      const bar = this.motionBar?.el;
      const focused = this.overlay.owns(e) ? this.overlay.focused() : null;
      if (!bar?.isConnected || !focused || !bar.contains(focused)) return;
      const item = focused.closest('[data-item]')?.getAttribute('data-item');
      if (e.key === 'Enter' ? item !== 'stop' : e.key.toLowerCase() !== 's') return;
    }
    e.preventDefault();
    e.stopImmediatePropagation();
    void this.stopRecording();
  }

  private tickRecording() {
    const r = this.recording;
    if (!r) return;
    // The extension was reloaded or updated under this recording: it is gone.
    if (!runtimeAlive()) return this.orphaned();
    const elapsed = performance.now() - r.started;
    this.motionBar?.setTime(clock(elapsed));
    this.renderMotion();
    if (!this.recordScroll) this.sendCrop();
    if (timeIsUp(elapsed)) void this.stopRecording();
  }

  /**
   * The window scrolls under a recording (a scroll event), or is about to
   * (`early`: a wheel turn that will scroll it), or is no longer as it was
   * when the recording started (a zoom, a pinch, a resize). The page moves
   * at once, while our frame, label and bar, and the crop, follow a little
   * later, so the tab's picture is not to be trusted until it is still
   * again: the frame and label hide where they are, the recorder holds the
   * last right picture (a scroll event moves the crop, which holds it too),
   * and once the page has been still a moment, all show again.
   */
  private scrolled(early: boolean) {
    if (!this.recording || this.recording.stopping) return;
    this.areaFrame?.conceal(true);
    if (early) this.recording.link.hold();
    if (this.recordScroll) clearTimeout(this.recordScroll);
    this.recordScroll = setTimeout(() => this.scrollEnded(), SCROLL_STILL_MS);
  }

  private scrollEnded() {
    this.recordScroll = null;
    if (!this.recording || this.recording.stopping) return;
    // The bar moves now if the area came into its band (or left it), and the
    // frame and label show again; the recorder learns what of the area they
    // cover, if anything, and holds while that reaches the screen.
    this.renderMotion();
    this.areaFrame?.conceal(false);
    this.sendCrop();
  }

  /**
   * Tells the recorder where the area is in the window, and what of it our
   * bar (with its shadow) and label cover when they have to sit over it, if
   * either changed since it was told last. Both as the screen shows them,
   * also pinch zoomed, with the window's size now: a window resized or
   * zoomed is followed, never held until it is back as it was.
   */
  private sendCrop() {
    const t = this.motionTarget;
    if (!t || !this.recording) return;
    const crop = toClient(t.recorded ?? t.area, this.scroll);
    const cover: Rect[] = [];
    const add = (r: Rect) => {
      // 2 px more each way: the tab's frames blur colour into the next pixels.
      const over = intersect({ x: Math.floor(r.x) - 2, y: Math.floor(r.y) - 2, width: Math.ceil(r.width) + 5, height: Math.ceil(r.height) + 5 }, crop);
      if (over) cover.push(over);
    };
    const bar = this.motionBar?.el;
    if (bar?.isConnected) {
      const b = bar.getBoundingClientRect();
      if (b.width > 0) add({ x: b.x - SHADOW.side, y: b.y - SHADOW.above, width: b.width + SHADOW.side * 2, height: b.height + SHADOW.above + SHADOW.below });
    }
    const tip = this.motionBar?.tipBox();
    if (tip) add({ x: tip.x, y: tip.y, width: tip.width, height: tip.height });
    const label = this.areaFrame?.label;
    if (label?.isConnected && !this.areaFrame?.concealed) {
      const l = label.getBoundingClientRect();
      if (l.width > 0) add({ x: l.x, y: l.y, width: l.width, height: l.height });
    }
    const zoom = visualZoom();
    const view = { width: window.innerWidth, height: window.innerHeight };
    const shown = { crop: inVisualViewport(crop, zoom), cover: cover.map((r) => inVisualViewport(r, zoom)), view, mark: this.frameMark() };
    const said = JSON.stringify(shown);
    if (said === this.recordCropSent) return;
    this.recordCropSent = said;
    this.recording.link.crop(shown.crop, shown.cover, shown.view, shown.mark);
  }

  /**
   * Where our red frame is drawn, as the screen shows it (also pinch zoomed),
   * and the part of the window where it can be seen: the recorder finds it
   * in the tab's picture to know where the page is there. Null while it is
   * hidden or not red.
   */
  private frameMark(): FrameMark | null {
    const drawn = this.areaFrame?.mark();
    if (!drawn || !(this.recording || this.recordLook)) return null;
    const zoom = visualZoom();
    const s = zoom.scale || 1;
    const page = pageSize();
    const window_ = { x: 0, y: 0, width: window.innerWidth, height: window.innerHeight };
    const clip = intersect(inVisualViewport({ x: 0, y: 0, ...page }, zoom), window_);
    if (!clip) return null;
    return { box: inVisualViewport(drawn.box, zoom), line: drawn.line * s, radius: drawn.radius * s, clip };
  }

  private endScrollWatch() {
    if (this.recordScroll) clearTimeout(this.recordScroll);
    this.recordScroll = null;
    this.recordWheel = null;
    this.recordScrolledTo = null;
    this.recordAnchor = null;
    this.recordView = null;
    this.recordViewportOff?.();
    this.recordViewportOff = null;
    this.areaFrame?.conceal(false);
  }

  /**
   * Switching to another tab mid recording: it stops, nothing is kept, and
   * the page says so. Only once the tab has stayed hidden a moment: a browser
   * may hide it for an instant while it is still on screen (a split view, a
   * window covered), and the page going away hides it too, just before it
   * says pagehide, which pageHidden then tells the background instead. After
   * Stop it changes nothing: the recorder lets go of the tab as it stops,
   * and a covered window turns hidden then.
   */
  private readonly onRecordingHidden = () => {
    if (document.visibilityState === 'visible' || !this.recording || this.recording.stopping || this.recordHidden) return;
    this.recordHidden = setTimeout(() => {
      this.recordHidden = null;
      if (document.visibilityState === 'visible' || !this.recording || this.recording.stopping) return;
      this.recordHiddenEnded = true;
      setTimeout(() => (this.recordHiddenEnded = false), 1000);
      void this.cancelRecording({ title: 'Recording stopped', detail: 'You switched tabs, so nothing was kept.' });
    }, HIDDEN_GRACE_MS);
  };

  /**
   * The page is going away (a reload, another page) or into Chrome's back
   * and forward cache: a recording keeps nothing, the background hears the
   * page went (so the next page says why), and a page that comes back says
   * so too.
   */
  pageHidden(persisted: boolean) {
    if (this.retired) return;
    const was = Boolean(this.recording) || this.recordHiddenEnded;
    if (this.recordHidden) clearTimeout(this.recordHidden);
    this.recordHidden = null;
    if (!was) return;
    this.recordHiddenEnded = false;
    void send({ type: 'rec:cancel', reason: 'left' }).catch(() => undefined);
    if (this.recording) this.recordingStopped(endWords(persisted ? 'navigated' : 'left'), false);
  }

  /**
   * The background ended or lost the recording (Chrome stopped lending the
   * tab, another tab records now), or this is the next page of a tab whose
   * page went away while it recorded: the bar ends at once, with the reason.
   */
  recordingEnded(reason: RecordingEnd) {
    if (this.retired) return;
    if (this.recording) {
      // Stop and save is already on its way: its own reply says what happened.
      // A recording in this page is not the background's to end.
      if (this.recording.stopping || this.recording.link.here) return;
      this.recordingStopped(endWords(reason), false);
      return;
    }
    if (reason !== 'left' || this.state !== 'idle') return;
    // Here on the next page: a reload, or another page of the same site.
    const nav = (performance.getEntriesByType('navigation')[0] as PerformanceNavigationTiming | undefined)?.type;
    this.showWords(endWords(nav === 'reload' ? 'reloaded' : nav ? 'navigated' : 'left'));
  }

  /** Stops the timers and listeners of a recording; `tell` sends the background the cancel. */
  private endRecording(tell = true) {
    const r = this.recording;
    if (!r) return;
    clearInterval(r.timer);
    this.recording = null;
    if (this.recordHidden) clearTimeout(this.recordHidden);
    this.recordHidden = null;
    this.endScrollWatch();
    document.removeEventListener('visibilitychange', this.onRecordingHidden);
    // A recording in this page always lets go of the tab; the background's hears it unless it ended it.
    if (r.link.here) r.link.cancel();
    else if (tell && !this.retired) r.link.cancel();
  }

  /** Records here, on this tab shared by the person, when the browser sent no picture of it to the extension. */
  private recordShared(crop: Rect, dpr: number): Promise<SharedStart> {
    // The browser's prompt names the website, not CreativeVault: the label says who asks, and why.
    this.recordWaiting = 'Share this tab so CreativeVault can record it';
    this.renderMotion();
    this.overlay.announce('This browser sends no picture to extensions. Share this tab so CreativeVault can record it.');
    return recordSharedTab(
      crop,
      dpr,
      (error) => {
        const r = this.recording;
        if (!r?.link.here || r.stopping) return;
        // The person stopped sharing the tab: what was recorded until then is kept.
        if (!error) return void this.stopRecording();
        console.warn('CreativeVault:', error);
        this.recordingStopped(endWords(endReason(error)), false);
      },
      () => this.frameMark(),
    );
  }

  /** A recording that kept nothing: the bar and frame go, and the page says why. */
  private recordingStopped(words: { title: string; detail: string }, tell = true) {
    this.endRecording(tell);
    this.removeListeners();
    this.motionTarget = null;
    this.motionBar?.el.remove();
    this.areaFrame?.hide();
    this.showWords(words);
  }

  private async cancelRecording(words?: { title: string; detail: string }) {
    if (!this.recording) return;
    if (words) return this.recordingStopped(words);
    this.endRecording();
    this.removeListeners();
    // Back to Motion, the same part or area still chosen.
    this.overlay.showShield();
    this.attachPickListeners();
    const t = this.motionTarget;
    this.state = 'picking';
    if (t) this.chooseMotion(t.el?.isConnected ? { el: t.el } : { el: null, area: t.area });
  }

  /** Stop and save, or the 30 seconds are up: the video, then Save to as for a pick. */
  private async stopRecording() {
    const r = this.recording;
    const t = this.motionTarget;
    if (!r || r.stopping || !t) return;
    r.stopping = true;
    clearInterval(r.timer);
    if (this.recordHidden) clearTimeout(this.recordHidden);
    this.recordHidden = null;
    this.endScrollWatch();
    const video: StopReply = await r.link.stop();
    this.recording = null;
    document.removeEventListener('visibilitychange', this.onRecordingHidden);
    this.removeListeners();
    this.motionBar?.el.remove();
    this.areaFrame?.hide();
    if (!video.ok) {
      console.warn('CreativeVault:', video.error);
      this.motionTarget = null;
      if (this.retired) return;
      this.showWords(endWords(('reason' in video && video.reason) || endReason(video.error)));
      return;
    }
    this.overlay.showShield();
    this.state = 'choosing';
    const p = await this.spacesNow();
    if (this.state !== 'choosing') return;
    const save = (space: Space) => this.saveRecording(t, video, space);
    const only = p.result.ok && p.result.spaces.length === 1 ? p.result.spaces[0]! : null;
    if (only) {
      void send({ type: 'storage:lastSpace', folder: only.folder });
      return save(only);
    }
    void this.showPicker(save, () => this.stop());
  }

  /** A Motion save with its video: files.video and motion.video, next to the timing read from the page. */
  private async saveRecording(t: { el: Element | null; area: Rect; recorded?: Rect }, video: Extract<StopReply, { ok: true }>, space: Space) {
    this.state = 'saving';
    // The save describes the rectangle recorded. A part the window cut is saved like an area of it,
    // and so is a part the page took away while it recorded (it opened a shot or the next video).
    const r = t.recorded ?? t.area;
    const part = t.el?.isConnected ? t.el : null;
    const el = part && contains(r, t.area) ? part : null;
    const container = part ?? this.areaContainer(r);
    const title = part ? titleFor(part, 'motion') : this.areaTitle(container, r, 'motion');
    const card = this.startCard([
      { id: 'part', kind: 'section', label: title },
      { id: 'motion', kind: 'motion', label: `Video · ${clock(video.ms)}` },
    ]);
    card.setSubtitle(`to ${space.name}`);
    card.setProgress(5);
    try {
      const capture = await captureSection(container, { kind: 'motion', ...(el ? {} : { within: toClient(r, this.scroll) }) });
      card.setProgress(30);
      // Its pictures are a frame of the recording itself, never a screenshot taken
      // now, after Save to, when the page may have scrolled or the player changed.
      // Only a recorder that kept no frame leaves it to a screenshot.
      const own = recordingShot(video.poster, r);
      const shot = own ?? (el ? await screenshotElement(el, this.shotOptions(card)) : await screenshotArea(r, this.shotOptions(card)));
      card.partDone('part');
      card.partDone('motion');
      const built = buildPartSave({
        kind: 'motion',
        space: space.folder,
        capture: { ...capture, title, ...(el && !own ? {} : { box: { width: r.width, height: r.height } }) },
        shot: okShot(shot),
        motion: { ...(capture.motion.main ?? {}) },
        part: part ?? container,
      });
      built.files.video = video.data;
      built.save.files = { ...built.save.files, video: `motion.${video.type === 'video/mp4' ? 'mp4' : 'webm'}` };
      built.bytes += video.bytes;
      this.motionTarget = null;
      await this.deliver(card, [built], space.name, { from: container, resume: 'motion' });
    } catch (e) {
      this.escapeStops();
      console.warn('CreativeVault:', e);
      card.error('Couldn’t save the recording', 'Record it again, or reload the page and try again.');
    }
  }

  /** An Area, saved as a Section whose picture, preview and box are exactly the rectangle. */
  private async saveArea(area: Rect, space: Space) {
    this.state = 'saving';
    this.removeListeners();
    this.dropBar();
    this.areaFrame?.hide();
    const container = this.areaContainer(area);
    const title = this.areaTitle(container, area);
    // The card comes once the area's pictures are taken, so no capture has it to hide.
    const card = this.startCard([{ id: 'part', kind: 'section', label: title }], true, true);
    card.setSubtitle(`to ${space.name}`);
    card.setProgress(5);
    try {
      const shot = await this.withPictures(card, () => screenshotArea(area, this.shotOptions(card, 5, 30, false)));
      card.partDone('part');
      const capture = await captureSection(container, { kind: 'section', within: toClient(area, this.scroll) });
      card.setProgress(40);
      const built = buildPartSave({ kind: 'section', space: space.folder, capture: { ...capture, title, box: { width: area.width, height: area.height } }, shot: okShot(shot), part: container });
      await this.deliver(card, [built], space.name, { from: container, resume: 'area' });
    } catch (e) {
      this.escapeStops();
      console.warn('CreativeVault:', e);
      if (e instanceof TabLeftError) card.error('Save stopped', 'You switched tabs while it was saving. Stay on this tab and try again.', () => void this.saveArea(area, space));
      else card.error('Couldn’t capture this area', 'Try a smaller area, or reload the page and try again.');
    }
  }

  /** Makes a space in the app. Null when it could not, with the reason on screen. */
  private async createSpace(name: string): Promise<Space | null> {
    const reply = await send<HostCreateSpaceReply>({ type: 'host:createSpace', name }).catch(() => undefined);
    if (reply?.ok) {
      void send({ type: 'storage:lastSpace', folder: reply.space.folder });
      // The next Save to lists it.
      this.prefetch = null;
      return reply.space;
    }
    this.picker?.el.remove();
    this.picker = null;
    this.showNotice(reply && !reply.ok ? reply.error : { code: 'disconnected', message: 'No reply' });
    return null;
  }

  private async showPicker(onPick: (space: Space) => void, onCancel: () => void, header?: () => PickerHeader) {
    this.picker?.el.remove();
    this.picker = null;
    const p = await this.spacesNow();
    if (!p.result.ok) {
      this.prefetch = null;
      this.showNotice(p.result.error, () => void this.showPicker(onPick, onCancel));
      return;
    }
    const picker = new SpacePicker(
      (space) => {
        void send({ type: 'storage:lastSpace', folder: space.folder });
        picker.el.remove();
        this.picker = null;
        onPick(space);
      },
      onCancel,
      (name) =>
        void this.createSpace(name).then((space) => {
          if (!space || this.picker !== picker) return;
          picker.el.remove();
          this.picker = null;
          onPick(space);
        }),
    );
    picker.setSpaces(p.result.spaces, p.preferred);
    if (header) picker.setHeader(header());
    picker.placeAtBar();
    this.picker = picker;
    // Save to opens where the bar is; the bar steps back while it is open.
    this.bar?.el.setAttribute('data-away', '');
    this.overlay.layer.append(picker.el);
    // Some pages take focus back (a dialog with a focus trap, a video player).
    // While the picker is open, keys pressed outside our UI still go to it.
    this.listen('keydown', (e) => {
      const key = e as KeyboardEvent;
      if (this.picker !== picker || !picker.el.isConnected || this.overlay.owns(key)) return;
      if (picker.takeKey(key)) {
        key.preventDefault();
        key.stopImmediatePropagation();
      }
    });
    picker.focus();
  }

  private chooseSpaceThen(then: (space: Space) => void, what: string) {
    this.reset();
    this.state = 'choosing';
    void this.spacesNow().then((p) => {
      if (this.state !== 'choosing') return;
      // One space: straight there, as for a pick.
      if (p.result.ok && p.result.spaces.length === 1) return then(p.result.spaces[0]!);
      this.overlay.announce(`Choose a space for ${what.toLowerCase()}.`);
      void this.showPicker(then, () => this.stop());
    });
  }

  private showNotice(error: HostError, retry?: () => void) {
    this.card?.remove();
    this.progress?.cancel();
    const words = describeHostError(error);
    this.escapeStops();
    const card = noticeCard(words.title, words.detail, () => this.stop(), retry ? { label: 'Try again', run: () => {
      card.remove();
      retry();
    } } : undefined);
    this.card = card;
    this.overlay.layer.append(card);
    focusQuietly(card.querySelector<HTMLButtonElement>('.cv-btn-primary, .cv-btn-secondary'), card);
  }

  // Saving ------------------------------------------------------------------

  /**
   * The progress card for a save. It comes on screen once the first
   * screenshot is taken (so it never blinks out for it), or after CARD_MS,
   * and its bar fills from there. A save that takes its pictures first
   * (`afterPictures`) shows it once they are all taken (withPictures), as a
   * picture of the whole window, or of a part as wide as the window, would
   * have to hide it. A save after which picking carries on (`raised`) shows
   * its card above the bar's band from the start, so it rises once instead
   * of moving again when the bar comes back.
   */
  private startCard(parts: Part[], raised = false, afterPictures = false): ProgressCard {
    const card: ProgressCard = new ProgressCard(parts, () => {
      // Closing an error ends the flow; closing a receipt only closes the toast.
      if (card.el.getAttribute('data-state') !== 'saved') this.stop();
    });
    if (raised) card.el.setAttribute('data-raised', '');
    const before = this.progress && this.card === this.progress.el && this.progress.saving ? this.progress : null;
    if (before) {
      // The same save with more parts: the new card takes its place, and the bar goes on.
      card.continueFrom(before, this.overlay.layer, CARD_MS);
    } else {
      // A card on screen is replaced in place; one not shown yet just goes.
      const shown = Boolean(this.card?.isConnected);
      if (this.card && shown) this.overlay.fadeOut(this.card);
      else this.progress?.cancel();
      if (afterPictures) card.mountLater(this.overlay.layer);
      else card.mountAfter(this.overlay.layer, shown ? 0 : CARD_MS);
    }
    this.card = card.el;
    this.progress = card;
    return card;
  }

  /**
   * `mount`: the card comes on screen after the first capture. A save that
   * takes its pictures first passes false, and withPictures shows it.
   */
  private shotOptions(card?: ProgressCard, from = 30, to = 70, mount = true) {
    return {
      // Only what a capture would see leaves the screen; the rest stays.
      hide: (avoid?: Rect[]) => this.overlay.hideForShot(avoid),
      show: () => {
        this.overlay.showAfterShot();
        if (mount) card?.mountNow();
      },
      onProgress: (f: number) => card?.setProgress(from + (to - from) * f),
    };
  }

  /** Takes a save's pictures, then shows its card, whatever the pictures came to. */
  private async withPictures<T>(card: ProgressCard, take: () => Promise<T>): Promise<T> {
    try {
      return await take();
    } finally {
      card.mountNow();
    }
  }

  /** The bar leaves with a short drop instead of vanishing; it is off the page at once. */
  private dropBar() {
    if (this.bar?.el.isConnected) this.overlay.dropOut(this.bar.el);
  }

  /** Escape closes an error card, wherever focus is (E5). */
  private escapeStops() {
    this.listen('keydown', (e) => {
      const key = e as KeyboardEvent;
      // Only while a card is on screen: after Try again the picker has its own Escape.
      if (!key.isTrusted || key.key !== 'Escape' || !this.card?.isConnected) return;
      key.preventDefault();
      key.stopImmediatePropagation();
      this.stop();
    });
  }

  /** Sends saves one after another and shows the receipt. */
  private async deliver(card: ProgressCard, builds: Built[], spaceName: string, opts: DeliverOptions = {}) {
    // The site icon goes with every save; the app writes favicon.png and fills source.favicon.
    const favicon = await pageFavicon();
    if (favicon) {
      for (const built of builds) {
        if (built.files.favicon) continue;
        built.files.favicon = favicon;
        built.bytes += Math.round((favicon.length * 3) / 4);
      }
    }
    let done = 0;
    for (const built of builds) {
      const reply = await sendSave(built);
      if (!reply?.ok) {
        const error = reply?.error ?? { code: 'disconnected', message: 'No reply' };
        if (error.code === 'no_space') return this.chooseNewSpace(card, builds.slice(done), opts);
        this.escapeStops();
        const words = describeHostError(error, opts.context);
        card.error(words.title, words.detail, () => {
          card.el.remove();
          const retryCard = this.startCard([], Boolean(opts.resume));
          void this.deliver(retryCard, builds.slice(done), spaceName, opts);
        });
        this.overlay.announce(`Not saved. ${words.title}.`);
        return;
      }
      done++;
      card.setProgress(70 + (25 * done) / builds.length);
    }
    // The card's bar runs on to full and the receipt follows; the page is free at once.
    const preview = builds.find((b) => b.files.preview)?.files.preview;
    const receipt = card.saved({
      space: spaceName,
      parts: receiptParts(builds),
      note: opts.note ?? null,
      swatches: receiptSwatches(builds),
      thumb: savedThumb(builds),
      open: () => this.openSave(builds[0]!.save.id),
      copy: () => copyText(receiptCopyText(builds), this.overlay.layer),
      copied: receiptCopiedNote(builds),
      landing: Boolean(preview && opts.from),
    });
    // Said once, as the save lands; the card stays quiet while its bar fills.
    this.overlay.announce(`Saved to ${spaceName}.`);
    opts.onSaved?.();
    if (opts.resume) this.resumePicking(opts.resume);
    else this.settle();
    const thumb = await receipt;
    // C and O while the receipt shows.
    if (card.el.getAttribute('data-state') === 'saved') this.watchReceiptKeys(card);
    // The picture lifts off the page and lands in the toast; with nothing to fly, the thumbnail shows at once.
    if (thumb && preview && opts.from?.isConnected) liftAndLand(this.overlay.passive, preview, opts.from.getBoundingClientRect(), thumb);
    else thumb?.removeAttribute('data-landing');
    await card.linger();
    this.unwatchReceiptKeys(card);
    // A new flow may have started meanwhile; leave it alone.
    if (this.card === card.el) {
      this.card = null;
      if (this.state === 'idle') this.stop();
    }
  }

  /**
   * The receipt's keys, C copies for AI and O opens the save, on the window
   * while it shows: while picking goes on and in Motion; once the flow ended
   * only while the pointer or the focus is on the receipt, as the page's own
   * keys are the page's again (a mail site's C, say). Never in Save to, a
   * dialog or a panel, nor while the person types in a field. A save has no
   * undo, so there is no U.
   */
  private watchReceiptKeys(card: ProgressCard) {
    this.unwatchReceiptKeys();
    const keys = (event: Event) => {
      const e = event as KeyboardEvent;
      if (!card.el.isConnected) return this.unwatchReceiptKeys(card);
      const ours = this.state === 'picking' || this.state === 'motion' || (this.state === 'idle' && card.engaged);
      if (!e.isTrusted || this.sheet || !ours) return;
      if (e.metaKey || e.ctrlKey || e.altKey || inField(e)) return;
      if (card.takeKey(e.key)) {
        e.preventDefault();
        e.stopImmediatePropagation();
      }
    };
    window.addEventListener('keydown', keys, true);
    this.receiptKeys = { card, keys };
  }

  /** Stops the receipt's keys: those of `card` only, when given, as a newer receipt may have its own. */
  private unwatchReceiptKeys(card?: ProgressCard) {
    const r = this.receiptKeys;
    if (!r || (card && r.card !== card)) return;
    window.removeEventListener('keydown', r.keys, true);
    this.receiptKeys = null;
  }

  /**
   * The space went away while saving: show the picker again with fresh spaces
   * and send the same saves, with the same ids, to the space chosen.
   */
  private chooseNewSpace(card: ProgressCard, builds: Built[], opts: DeliverOptions) {
    card.cancel();
    this.card = null;
    this.progress = null;
    this.state = 'choosing';
    this.overlay.announce('That space is gone. Pick another space.');
    // Fresh spaces: the one that was there is gone.
    this.prefetch = null;
    void this.showPicker(
      (space) => {
        this.state = 'saving';
        for (const built of builds) built.save.space = space.folder;
        const retryCard = this.startCard([], Boolean(opts.resume));
        retryCard.setSubtitle(`to ${space.name}`);
        void this.deliver(retryCard, builds, space.name, opts);
      },
      () => this.stop(),
    );
  }

  // Prompt and Code ---------------------------------------------------------

  /** A notice with words of its own, for problems no host error names. */
  /**
   * The one line for a page an old copy may still hold (oldCopyOnPage).
   * While that copy picks, its window listeners come before ours: they eat
   * every click and take Return and the first Esc. So the line has no button
   * and takes no focus, and it goes by itself; Esc still closes it once it
   * reaches us.
   */
  private showRefresh() {
    this.showLine('Refresh this page to use CreativeVault here');
  }

  /** Chrome still runs the background of an older build (shared/build.ts): the popup finishes the update. */
  updateWaiting() {
    this.showLine('CreativeVault was updated. Click it in the toolbar to finish.');
  }

  private showLine(text: string) {
    this.reset();
    this.escapeStops();
    const card = lineCard(text);
    this.card = card;
    this.overlay.layer.append(card);
    setTimeout(() => {
      if (this.card === card) this.stop();
    }, REFRESH_LINE_MS);
  }

  private showWords(title: string | { title: string; detail: string }, detail = '') {
    if (typeof title !== 'string') ({ title, detail } = title);
    this.reset();
    this.escapeStops();
    const card = noticeCard(title, detail, () => this.stop());
    this.card = card;
    this.overlay.layer.append(card);
    focusQuietly(card.querySelector<HTMLButtonElement>('.cv-btn-secondary'), card);
  }

  /**
   * Saves selected text as a Prompt or Code (save-kinds 3.2). Save to always
   * opens, with what is being saved above it; one thing is saved, then the
   * flow ends.
   */
  private async saveSelection(via: 'shortcut' | 'menu', read: SelectionCapture | null, frameText?: string) {
    const capture = read ?? readSelection(document, { via, frameText });
    if (!capture) {
      if (via === 'shortcut') return this.startPicking('section');
      return this.showWords('Nothing selected', 'Select some text on the page, then try again.');
    }
    this.reset();
    this.state = 'choosing';
    let kind: 'prompt' | 'code' = capture.guess;
    if (textTooLong(kind, capture.text)) return this.showNotice({ code: 'text_too_long', message: '' });
    // The same checks as picking, before Save to: no app, no library.
    const p = await this.spacesNow();
    if (this.state !== 'choosing') return;
    if (!p.result.ok) return this.showNotice(p.result.error);
    if (!appAcceptsKind({ kinds: p.kinds }, kind)) return this.showNotice({ code: 'kind_unsupported', message: '' });

    const tool = toolForDomain(location.hostname);
    const toolShown = tool ? toolName({ prompt: { tool } }) : null;
    // Only pictures that have loaded, each with a thumbnail the page asks nothing for.
    const offered = (capture.anchor ? picturesNear(capture.anchor) : []).flatMap((img) => {
      const thumb = pictureThumb(img);
      return thumb ? [{ img, thumb }] : [];
    });
    const pictures = offered.map((p) => p.img);
    // Read each time the header is drawn, so a thumbnail that arrives later stays.
    const thumbs: (string | null)[] = offered.map((p) => ('src' in p.thumb ? p.thumb.src : null));
    // A picture the page may not draw: an empty tile until the background brings its thumbnail.
    offered.forEach(({ thumb }, i) => {
      if (!('fetch' in thumb)) return;
      send<ThumbReply>({ type: 'image:thumb', url: thumb.fetch }).then(
        (reply) => {
          if (!reply?.ok) return;
          thumbs[i] = reply.src;
          this.picker?.refreshThumbs();
        },
        () => undefined,
      );
    });
    let withResults = thumbs.length > 0;
    const language = () => capture.language ?? { id: detectLanguage(capture.text), from: 'detected' as const };
    const lines = capture.text.split('\n').length;
    const header = (): PickerHeader => {
      const name = languageName(language().id);
      return {
        kind,
        label: kind === 'prompt' ? `PROMPT${toolShown ? ` · ${toolShown.toUpperCase()}` : ''}` : `CODE · ${name.toUpperCase()} · ${plural(lines, 'line', 'lines').toUpperCase()}`,
        spoken: kind === 'prompt' ? `Saving a prompt${toolShown ? ` for ${toolShown}` : ''}` : `Saving code, ${name}, ${plural(lines, 'line', 'lines')}`,
        excerpt: capture.text.split('\n').slice(0, kind === 'prompt' ? 2 : 3).join('\n').slice(0, 400),
        canSwitch: true,
        results: thumbs.length ? { thumbs, checked: withResults } : undefined,
        onKind: (next) => {
          kind = next;
          this.picker?.setHeader(header());
        },
        onResults: (checked) => {
          withResults = checked;
        },
        onPickInstead: () => this.startPicking('section'),
      };
    };
    this.overlay.announce(header().spoken);
    void this.showPicker((space) => void this.saveSelectionTo(space, capture, kind, kind === 'prompt' && withResults ? pictures : [], tool, language()), () => this.stop(), header);
  }

  private async saveSelectionTo(space: Space, capture: SelectionCapture, kind: 'prompt' | 'code', pictures: HTMLImageElement[], tool: string | null, language: { id: string; from: string }) {
    this.state = 'saving';
    if (textTooLong(kind, capture.text)) return this.showNotice({ code: 'text_too_long', message: '' });
    const parts: Part[] =
      kind === 'prompt'
        ? [{ id: 'prompt', kind: 'prompt', label: 'Prompt' }, ...(pictures.length ? [{ id: 'results', kind: 'results' as const, label: `Results · ${pictures.length}` }] : [])]
        : [{ id: 'code', kind: 'code', label: `Code · ${languageName(language.id)}` }];
    const card = this.startCard(parts);
    card.setSubtitle(`to ${space.name}`);
    const favicon = (await pageFavicon()) ?? undefined;
    let built: Built;
    let note: string | null;
    if (kind === 'prompt') {
      // Each picture one at a time, as its file; the budget is what the text and the site icon leave.
      const results: string[] = [];
      for (const img of pictures) {
        const reply = await send<{ ok: true; data: string } | { ok: false }>({ type: 'image:original', url: img.currentSrc || img.src }).catch(() => null);
        if (reply?.ok) results.push(reply.data);
      }
      const budget = FILE_LIMITS.total - decodedBytes(capture.text) - (favicon ? decodedBytes(favicon) : 0);
      built = buildPromptSave({ space: space.folder, capture, tool, results: fitResults(results, budget).kept, favicon });
      card.partDone('prompt');
      card.partDone('results');
    } else {
      built = buildCodeSave({ space: space.folder, text: capture.text, language, fileName: capture.fileName, lineAnchor: capture.lineAnchor, lines: capture.text.split('\n').length, partial: false, favicon });
      card.partDone('code');
    }
    // Nothing over the limits reaches the runtime message.
    built.files = fitFiles(built.files).files;
    note = receiptNote({ results: pictures.length ? { asked: pictures.length, saved: built.files.results?.length ?? 0 } : undefined, flattened: capture.flattened });
    card.setProgress(60);
    await this.deliver(card, [built], space.name, { note, context: 'selection', from: capture.anchor ?? undefined });
  }

  /** A code block picked in Section mode, saved as Code. Picking carries on afterwards, as for every pick. */
  private async saveCodeBlock(code: CodeBlockCapture, space: Space) {
    this.state = 'saving';
    const card = this.startCard([{ id: 'code', kind: 'code', label: `Code · ${languageName(code.language.id)}` }], true);
    card.setSubtitle(`to ${space.name}`);
    const built = buildCodeSave({ space: space.folder, text: code.text, language: code.language, fileName: code.fileName, lineAnchor: code.lineAnchor, lines: code.lines, partial: code.partial });
    built.files = fitFiles(built.files).files;
    card.partDone('code');
    card.setProgress(60);
    await this.deliver(card, [built], space.name, {
      onSaved: () => this.highlight?.setState('saved', `Saved to ${space.name}`),
      from: code.el,
      resume: 'section',
      note: receiptNote({ partial: code.partial }),
    });
  }

  private async savePart(el: Element, mode: PickMode, space: Space) {
    this.state = 'saving';
    this.removeListeners();
    this.dropBar();
    // Until a slow save shows its card, the outline says what is going on.
    this.highlight?.setState(null, 'Saving…');
    const isMedia = mode === 'image' || mode === 'icon';
    // Image mode keeps icons too: an SVG, or a small picture, is saved as an icon.
    const kind = isMedia ? mediaKind(el) : null;
    const title = titleFor(el, kind ?? mode);
    const saved = (opts: { note?: string } = {}): DeliverOptions => ({
      onSaved: () => this.highlight?.setState('saved', `Saved to ${space.name}`),
      from: el,
      resume: mode,
      ...opts,
    });
    // The card comes once the part's pictures are taken, so no capture has it to hide.
    const card = this.startCard([{ id: 'part', kind: isMedia ? 'image' : 'section', label: title }], true, true);
    let current = card;
    card.setSubtitle(`to ${space.name}`);
    card.setProgress(5);
    const options = (from: number, to: number) => this.shotOptions(card, from, to, false);

    try {
      let built: Built;
      if (isMedia) {
        const r = el.getBoundingClientRect();
        let html = el.tagName.toLowerCase() === 'svg' || el.tagName === 'IMG' || el.tagName === 'PICTURE' ? cleanCopy(el).clone.outerHTML : undefined;
        // The pictures first, before the card comes. A part that fits the window gives its
        // preview and screenshot.png in one capture. For a taller one only the window is taken
        // now, and its preview later only when the file cannot be read, as drawing it whole is slow.
        const fits = r.height <= pageSize().height;
        const { crop, view } = await this.withPictures(card, async (): Promise<{ crop: ShotReply | null; view: WindowPicture | null }> => {
          if (fits) {
            const crop = await screenshotElement(el, options(5, 30));
            return { crop: okShot(crop), view: crop.ok && crop.box ? { screenshot: crop.screenshot, bytes: crop.bytes, box: crop.box } : null };
          }
          const view = await screenshotView(el, options(5, 30));
          if (!view.ok) okShot(view);
          return { crop: null, view: view.ok ? view : null };
        });
        card.setProgress(30);
        // The file itself when the page lets us read it: the SVG of an icon, the original of an image.
        let shot: ShotReply | null = null;
        if (isSvg(el)) {
          const icon = await svgIconShot(el);
          if (icon) {
            shot = icon.shot;
            html = icon.markup;
          }
        } else {
          shot = await originalImageShot(el);
        }
        // The preview came from the file: screenshot.png is the page around it, with its box.
        if (shot?.ok && view) shot = { ...shot, ...(view.screenshot ? { screenshot: view.screenshot } : {}), bytes: shot.bytes + view.bytes, box: view.box };
        else if (!shot?.ok) shot = crop ?? (await screenshotElement(el, options(30, 70), view ?? undefined));
        // An image save also keeps the original file, as the page serves it.
        const image = kind === 'image' ? await originalImageFile(el) : null;
        built = buildImageSave({ kind: kind!, space: space.folder, title, shot: okShot(shot), html, image, box: { width: r.width, height: r.height }, part: el });
      } else {
        const shot = await this.withPictures(card, () => screenshotElement(el, options(5, 25)));
        okShot(shot);
        card.partDone('part');
        // The page is read once its pictures are taken: the scrolling and hiding they need must not count as motion.
        const scripted = mode === 'motion' ? watchScriptedMotion(el) : Promise.resolve(0);
        const capture = await captureSection(el, { kind: mode });
        card.setProgress(40);
        const scriptedChanges = await scripted;
        let motion = mode === 'motion' ? capture.motion.main : undefined;
        if (mode === 'motion' && !motion && scriptedChanges > 10) motion = { trigger: 'script' };
        const extra: Part[] = [];
        if (capture.fonts.length) extra.push({ id: 'fonts', kind: 'fonts', label: `Fonts · ${plural(capture.fonts.length, 'family', 'families')}` });
        if (capture.colours.length) extra.push({ id: 'colours', kind: 'colours', label: `Colours · ${Math.min(8, capture.colours.length)}` });
        if (capture.motion.main || mode === 'motion') {
          extra.push({ id: 'motion', kind: 'motion', label: motionLabel(motion ?? capture.motion.main) });
        }
        const withParts = this.startCard([{ id: 'part', kind: 'section', label: capture.title }, ...extra], true);
        // Errors from here on show on the card that is on screen.
        current = withParts;
        withParts.setSubtitle(`to ${space.name}`);
        withParts.setProgress(40);
        withParts.partDone('part');
        withParts.partDone('fonts');
        withParts.partDone('colours');
        // Motion mode on a part that does not move: saved, but as a section, and the card says so.
        withParts.partDone('motion', undefined, mode === 'motion' && !motion ? 'info' : 'done');
        const saveKind = mode === 'motion' && motion ? 'motion' : 'section';
        built = buildPartSave({ kind: saveKind, space: space.folder, capture, shot: okShot(shot), motion: saveKind === 'motion' ? motion : undefined, part: el });
        await this.deliver(withParts, [built], space.name, saved(mode === 'motion' && !motion ? { note: 'Saved as a section: no motion found' } : {}));
        return;
      }
      card.partDone('part');
      await this.deliver(card, [built], space.name, saved());
    } catch (e) {
      this.escapeStops();
      // The details are for the console; the card says what to do.
      console.warn('CreativeVault:', e);
      if (e instanceof TabLeftError) {
        current.error('Save stopped', 'You switched tabs while it was saving. Stay on this tab and try again.', () => void this.savePart(el, mode, space));
      } else current.error('Couldn’t capture this part', 'Try a smaller part, or reload the page and try again.');
    }
  }

  private async savePage(space: Space) {
    this.state = 'saving';
    this.removeListeners();
    this.highlight?.hide();
    this.dropBar();
    // The page is stitched from captures of the whole window, which the card would be in:
    // it comes once they are taken.
    const card = this.startCard([{ id: 'page', kind: 'page', label: document.title || 'Whole page' }], false, true);
    card.setSubtitle(`to ${space.name}`);
    try {
      const shot = await this.withPictures(card, () => screenshotElement(document.documentElement, this.shotOptions(card, 0, 50, false)));
      okShot(shot);
      const page = await capturePage();
      card.setProgress(70);
      card.partDone('page');
      const built = buildPageSave({ space: space.folder, html: page.html, css: page.css, shot: okShot(shot), fonts: page.fonts, colours: page.colours });
      await this.deliver(card, [built], space.name);
    } catch (e) {
      this.escapeStops();
      console.warn('CreativeVault:', e);
      if (e instanceof TabLeftError) card.error('Save stopped', 'You switched tabs while it was saving. Stay on this tab and try again.', () => void this.savePage(space));
      else card.error('Couldn’t capture this page', 'Reload the page and try again, or save one section of it.');
    }
  }

  /** A link, or a video or post when the page is one, with the page's own picture as preview. */
  private async saveLink(space: Space) {
    this.state = 'saving';
    const metas = pageMetas();
    const kind = linkKind(location.href, metas);
    const ogTitle = metas.find((m) => m.key === 'og:title')?.content;
    const title = (kind !== 'link' && ogTitle) || document.title || ogTitle || location.hostname;
    // A screenshot of the window is taken first, while the picture the site chose loads, and
    // the card comes after it: the card would be in it.
    const card = this.startCard([{ id: 'link', kind: 'link', label: title }], false, true);
    card.setSubtitle(`to ${space.name}`);
    card.setProgress(20);
    try {
      // A post's page may name no picture (x.com): its video's own cover then, never the video.
      const picture = pagePictureShot(location.href, metas, kind === 'post' || kind === 'video' ? postCover(document, location.href) : []);
      const view = await this.withPictures(card, () => screenshotViewport(this.shotOptions(card, 20, 30, false)));
      // The picture the site chose for sharing; the screenshot of the page only when none loads.
      const shot = (await picture) ?? view;
      card.partDone('link');
      await this.deliver(card, [buildLinkSave(space.folder, okShot(shot), kind, title)], space.name);
    } catch (e) {
      this.escapeStops();
      console.warn('CreativeVault:', e);
      if (e instanceof TabLeftError) card.error('Save stopped', 'You switched tabs while it was saving. Stay on this tab and try again.', () => void this.saveLink(space));
      else card.error('Couldn’t save this link', 'Reload the page and try again.');
    }
  }

  // Found on this page --------------------------------------------------------

  openFound(focus: 'fonts' | 'colours') {
    const before = document.activeElement;
    this.reset();
    this.returnFocus = before instanceof HTMLElement && before !== this.overlay.host && before !== document.body ? before : null;
    this.state = 'panel';
    this.listen('keydown', (e) => this.onKey(e as KeyboardEvent));
    const fonts = collectFonts(document.body ?? document.documentElement);
    const colours = collectColours(document.body ?? document.documentElement, 12);
    const domain = sourceDomain(location.href);
    const panel = new FoundPanel(
      { domain, fonts, colours, focus },
      (selection) => void this.saveFound(selection, domain),
      () => this.stop(),
      (name) => this.createSpace(name),
    );
    this.panel = panel;
    this.overlay.layer.append(panel.el);
    this.overlay.announce(`Found ${plural(fonts.length, 'font')} and ${plural(colours.length, 'colour')} on ${domain}.`);
    // The site icon the background fetched without the site's cookies, the same one a save keeps.
    void pageFavicon()
      .then((png) => {
        if (png && this.panel === panel) panel.showIcon(png);
      })
      .catch(() => undefined);
    void this.prefetchSpaces().then(({ result, preferred }) => {
      if (this.panel !== panel) return;
      if (result.ok) panel.setSpaces(result.spaces, preferred);
      else {
        panel.setSpacesError('App not connected');
        this.showNotice(result.error, () => this.openFound(focus));
      }
    });
  }

  private async saveFound(selection: { fonts: ReturnType<typeof collectFonts>; colours: ReturnType<typeof collectColours>; space: Space }, domain: string) {
    this.state = 'saving';
    void send({ type: 'storage:lastSpace', folder: selection.space.folder });
    this.panel?.el.remove();
    this.panel = null;
    const parts: Part[] = [];
    const builds: Built[] = [];
    // The font files the page serves, fetched before the card starts.
    const fontFiles = selection.fonts.length ? await collectFontFiles(selection.fonts.map((f) => f.family)).catch(() => []) : [];
    if (selection.fonts.length) {
      parts.push({ id: 'fonts', kind: 'fonts', label: `Fonts · ${plural(selection.fonts.length, 'family', 'families')}` });
      builds.push(buildFontsSave(selection.space.folder, selection.fonts, domain, fontFiles));
    }
    if (selection.colours.length) {
      parts.push({ id: 'colours', kind: 'colours', label: `Colours · ${selection.colours.length}` });
      builds.push(buildColoursSave(selection.space.folder, selection.colours, domain));
    }
    const card = this.startCard(parts);
    card.setSubtitle(`to ${selection.space.name}`);
    card.setProgress(40);
    await this.deliver(card, builds, selection.space.name);
  }

  // How it works --------------------------------------------------------------

  async showHowItWorks() {
    // Content scripts cannot read chrome.commands, the background can.
    const reply = await send<{ shortcut: string | null } | undefined>({ type: 'shortcut:get' }).catch(() => undefined);
    this.reset();
    this.state = 'dialog';
    const dialog = howItWorks(
      reply?.shortcut ?? null,
      () => {
        void send({ type: 'storage:firstRunDone' });
        this.startPicking('section');
      },
      () => {
        void send({ type: 'storage:firstRunDone' });
        this.stop();
      },
    );
    this.overlay.layer.append(dialog);
  }
}

/** The toast's thumbnail: the real preview, else the colours, the font or the site icon. */
function savedThumb(builds: Built[]): SavedThumb {
  const text = builds.find((b) => b.save.kind === 'prompt');
  if (text?.files.text) return { kind: 'text', text: text.files.text };
  const code = builds.find((b) => b.save.kind === 'code');
  if (code) return { kind: 'code', language: languageName(code.save.code?.language ?? 'text') };
  const withPreview = builds.find((b) => b.files.preview);
  if (withPreview) return { kind: withPreview.save.kind === 'icon' ? 'icon' : 'image', src: withPreview.files.preview! };
  const colours = builds.find((b) => b.save.colours?.length && b.save.kind === 'colours')?.save.colours;
  if (colours?.length) return { kind: 'colours', hexes: colours.map((c) => c.hex) };
  const font = builds.find((b) => b.save.kind === 'font')?.save.fonts?.[0];
  if (font) return { kind: 'font', family: font.family };
  const favicon = builds.find((b) => b.files.favicon)?.files.favicon;
  return favicon ? { kind: 'favicon', src: favicon } : null;
}

/** The user went to another tab during a capture. */
class TabLeftError extends Error {}

/** A screenshot to save, null when there is none; stops the save when the tab left the front. */
function okShot(shot: ShotReply): ShotReply | null {
  if (!shot.ok && shot.error === TAB_LEFT) throw new TabLeftError('The tab left the front during the capture.');
  return shot.ok ? shot : null;
}

/** Image mode saves an SVG, or a picture up to 160 px, as an icon. Exported for tests. */
export function mediaKind(el: Element): 'image' | 'icon' {
  if (isSvg(el)) return 'icon';
  const r = el.getBoundingClientRect();
  return el.tagName === 'IMG' && r.width <= 160 && r.height <= 160 && r.width > 0 ? 'icon' : 'image';
}

/** Copies text: the async clipboard first, then a selected textarea in our own UI. */
async function copyText(text: string, layer: HTMLElement): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    // The page may not allow the async clipboard; fall back below.
  }
  const active = document.activeElement as HTMLElement | null;
  const area = document.createElement('textarea');
  area.value = text;
  area.setAttribute('aria-hidden', 'true');
  Object.assign(area.style, { position: 'fixed', left: '-9999px', opacity: '0' });
  layer.append(area);
  area.select();
  let ok = false;
  try {
    ok = document.execCommand('copy');
  } catch {
    ok = false;
  }
  area.remove();
  active?.focus?.({ preventScroll: true });
  return ok;
}

function motionLabel(motion: { duration?: number; easing?: string; trigger?: string } | undefined): string {
  if (!motion) return 'No animation found here';
  if (motion.trigger === 'script' && motion.duration === undefined) return 'Animated by a script, timing can’t be read';
  const trigger = motion.trigger === 'hover' ? 'Hover animation' : motion.trigger === 'loop' ? 'Looping animation' : 'Animation';
  return `${trigger} · ${motion.duration} ms`;
}

/**
 * Where the page lays an element out, in page coordinates: its offsets up to
 * the page, so its transforms (and those of what it is in) never count, and
 * neither does an animation that moves it. An element not laid out by
 * offsets (SVG) is measured as the window shows it.
 */
function laidOut(el: Element): Point {
  if (!(el instanceof HTMLElement)) {
    const r = el.getBoundingClientRect();
    return { x: r.x + window.scrollX, y: r.y + window.scrollY };
  }
  let x = 0;
  let y = 0;
  let last = el;
  for (let e: HTMLElement | null = el; e; e = e.offsetParent as HTMLElement | null) {
    x += e.offsetLeft;
    y += e.offsetTop;
    last = e;
  }
  // A fixed element is laid out in the window, not the page.
  if (getComputedStyle(last).position === 'fixed') {
    x += window.scrollX;
    y += window.scrollY;
  }
  return { x, y };
}
