// The flows on the page: pick a part, choose a space, save; the Found on
// this page panel; whole page and link saves; the How it works dialog.

import { describeHostError, sourceDomain, type HostError, type Space } from '@creativevault/core';
import { TAB_LEFT, type HostSpacesReply, type PickMode, type PopupAction, type ShotReply, type ToBackground } from '../shared/messages';
import { collectColours, collectFonts } from './extract/collect';
import { cleanCopy } from './extract/html';
import { watchScriptedMotion } from './extract/motion';
import { capturePage } from './extract/page';
import { captureSection, titleFor } from './extract/section';
import { buildColoursSave, buildFontsSave, buildImageSave, buildLinkSave, buildPageSave, buildPartSave, sendSave, type Built } from './saves';
import { pageFavicon } from './favicon';
import { collectFontFiles } from './fontFiles';
import { originalImageFile, originalImageShot, pageMetas, pagePictureShot, svgIconShot } from './media';
import { linkKind } from '../shared/pagePicture';
import { screenshotElement, screenshotView, screenshotViewport } from './screenshot';
import { CaptureBar, type BarItem } from './ui/captureBar';
import { FoundPanel } from './ui/foundPanel';
import { Highlight } from './ui/highlight';
import { howItWorks } from './ui/howItWorks';
import { Overlay } from './ui/overlay';
import { ProgressCard, noticeCard, type Part, type SavedThumb } from './ui/progress';
import { SpacePicker } from './ui/spacePicker';
import { plural } from '../ui/dom';

type State = 'idle' | 'picking' | 'choosing' | 'saving' | 'panel' | 'dialog';

const MODE_LABEL: Record<PickMode, string> = { section: 'Section', motion: 'Motion', image: 'Image', icon: 'Icon' };
const BLOCKING_EVENTS = ['pointerdown', 'pointerup', 'mousedown', 'mouseup', 'click', 'auxclick', 'dblclick'] as const;

function send<T>(message: ToBackground): Promise<T> {
  return chrome.runtime.sendMessage(message) as Promise<T>;
}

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
  return /url\(/.test(getComputedStyle(el).backgroundImage);
}

function outermostSvg(el: Element): Element | null {
  let svg = el.closest('svg');
  while (svg?.parentElement?.closest('svg')) svg = svg.parentElement.closest('svg');
  return svg;
}

const MEDIA = new Set(['IMG', 'PICTURE', 'VIDEO', 'CANVAS']);

/**
 * The target at a point, from every element there, top first. Images and
 * icons are often under a transparent link or overlay, so those modes look
 * through the stack for the picture itself before anything else.
 */
export function targetInStack(stack: Element[], mode: PickMode): Element | null {
  if (mode === 'image' || mode === 'icon') {
    for (const el of stack) {
      const media = MEDIA.has(el.tagName) || el instanceof SVGSVGElement;
      if (media) {
        const t = targetFor(el, mode);
        if (t) return t;
      }
    }
  }
  return targetFor(stack[0] ?? null, mode);
}

/** The element a mode cares about at this spot, or null. */
export function targetFor(el: Element | null, mode: PickMode): Element | null {
  if (!el) return null;
  if (el === document.documentElement || el === document.body) return null;
  switch (mode) {
    case 'section':
    case 'motion':
      return el;
    case 'image': {
      const media = outermostSvg(el) ?? el.closest('picture,img,video,canvas');
      if (media) return media;
      let p: Element | null = el;
      while (p && p !== document.body) {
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

export class Controller {
  private overlay = new Overlay();
  private state: State = 'idle';
  private mode: PickMode = 'section';
  private highlight: Highlight | null = null;
  private bar: CaptureBar | null = null;
  private current: Element | null = null;
  private downStack: Element[] = [];
  private picker: SpacePicker | null = null;
  private panel: FoundPanel | null = null;
  private card: HTMLElement | null = null;
  private readonly listeners: [string, EventListener][] = [];
  /** Where focus was on the page before a dialog took it, given back on close. */
  private returnFocus: HTMLElement | null = null;

  run(action: PopupAction) {
    switch (action.action) {
      case 'pick':
        return this.startPicking(action.mode);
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
    this.highlight?.hide();
    this.highlight = null;
    this.bar = null;
    this.picker = null;
    this.panel = null;
    this.card = null;
    this.current = null;
    this.downStack = [];
    this.overlay.hideShield();
    this.overlay.clear();
    this.overlay.unmount();
    this.state = 'idle';
    const back = this.returnFocus;
    this.returnFocus = null;
    if (back?.isConnected) back.focus({ preventScroll: true });
  }

  private reset() {
    if (this.state !== 'idle') this.stop();
    this.overlay.mount();
  }

  private listen(type: string, fn: EventListener) {
    window.addEventListener(type, fn, true);
    this.listeners.push([type, fn]);
  }

  private removeListeners() {
    for (const [type, fn] of this.listeners) window.removeEventListener(type, fn, true);
    this.listeners.length = 0;
  }

  // Picking ---------------------------------------------------------------

  startPicking(mode: PickMode) {
    this.reset();
    this.state = 'picking';
    this.mode = mode;
    // Stays up through Save to and the save, so the screenshot never shows hover.
    this.overlay.showShield();
    this.highlight = new Highlight(this.overlay.passive);
    this.bar = new CaptureBar(
      (item) => this.chooseBarItem(item),
      () => {
        // Back from the bar to the page: focus leaves our UI.
        (document.activeElement as HTMLElement | null)?.blur?.();
        this.overlay.host.blur();
      },
    );
    this.bar.setMode(mode);
    this.overlay.layer.append(this.bar.el);

    this.listen('mousemove', (e) => this.onMove(e as MouseEvent));
    this.listen('keydown', (e) => this.onKey(e as KeyboardEvent));
    for (const type of BLOCKING_EVENTS) this.listen(type, (e) => this.onPointer(e as MouseEvent));

    const start = targetInStack(this.overlay.pageElementsAt(window.innerWidth / 2, window.innerHeight / 3), mode);
    if (start) this.setCurrent(start);
    this.overlay.announce(
      `Picking a ${MODE_LABEL[mode].toLowerCase()}. Move the mouse or use the arrow keys. Enter saves, Escape stops, Tab goes to the capture bar.`,
    );
  }

  private chooseBarItem(item: BarItem) {
    if (item === 'fonts' || item === 'colours') return this.openFound(item);
    if (item === 'page') return this.chooseSpaceThen((space) => this.savePage(space), 'Whole page');
    this.mode = item;
    this.bar?.setMode(item);
    if (this.state === 'choosing') this.backToPicking();
    const retarget = targetFor(this.current, item);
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
    const text = `${MODE_LABEL[this.mode]} · ${Math.round(r.width)} × ${Math.round(r.height)}`;
    this.highlight?.show(el, text, { hint: this.state === 'picking' });
  }

  /** Our own UI, except the shield, which stands in for the page. */
  private ownUi(e: Event): boolean {
    return this.overlay.owns(e) && !this.overlay.onShield(e);
  }

  private onMove(e: MouseEvent) {
    if (!e.isTrusted || this.state !== 'picking' || this.ownUi(e)) return;
    const el = targetInStack(this.overlay.pageElementsAt(e.clientX, e.clientY), this.mode);
    if (el && el !== this.current) {
      this.downStack = [];
      this.setCurrent(el);
    }
  }

  private onPointer(e: MouseEvent) {
    if (!e.isTrusted || this.ownUi(e)) return;
    // Clicks on the shield never reach the page, in any state.
    if (this.state !== 'picking' && !this.overlay.onShield(e)) return;
    e.preventDefault();
    e.stopImmediatePropagation();
    if (this.state === 'picking' && e.type === 'click' && e.button === 0) {
      const el = targetInStack(this.overlay.pageElementsAt(e.clientX, e.clientY), this.mode) ?? this.current;
      if (el) {
        if (el !== this.current) this.setCurrent(el);
        this.select();
      }
    }
  }

  private onKey(e: KeyboardEvent) {
    if (!e.isTrusted || this.overlay.owns(e)) return;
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
    if (e.metaKey || e.ctrlKey || e.altKey) return false;
    const cur = this.current;
    switch (e.key) {
      case 'Escape':
        this.stop();
        return true;
      case 'Enter':
        if (cur) this.select();
        return true;
      case 'ArrowUp': {
        const parent = cur?.parentElement;
        if (cur && parent && parent !== document.body && parent !== document.documentElement) {
          this.downStack.push(cur);
          this.setCurrent(parent);
          this.announceCurrent();
        }
        return true;
      }
      case 'ArrowDown': {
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

  private announceCurrent() {
    if (!this.current) return;
    const r = this.current.getBoundingClientRect();
    this.overlay.announce(`${titleFor(this.current, this.mode)}, ${Math.round(r.width)} by ${Math.round(r.height)}`);
  }

  // Choosing a space --------------------------------------------------------

  /** Asks the app every time: the call is cheap and a space made in the app meanwhile shows up. */
  private async loadSpaces(): Promise<{ ok: true; spaces: Space[] } | { ok: false; error: HostError }> {
    const reply = await send<HostSpacesReply>({ type: 'host:spaces' });
    if (reply?.ok) return reply;
    return { ok: false, error: reply?.error ?? { code: 'disconnected', message: 'No reply' } };
  }

  private select() {
    const el = this.current;
    if (!el) return;
    this.state = 'choosing';
    this.highlight?.setState(null);
    const mode = this.mode;
    this.showPicker(el.getBoundingClientRect(), (space) => this.savePart(el, mode, space), () => this.backToPicking());
  }

  private backToPicking() {
    this.picker?.el.remove();
    this.picker = null;
    this.state = 'picking';
    if (this.current) this.setCurrent(this.current);
  }

  private showPicker(near: DOMRect | null, onPick: (space: Space) => void, onCancel: () => void) {
    this.picker?.el.remove();
    const picker = new SpacePicker((space) => {
      void send({ type: 'storage:lastSpace', folder: space.folder });
      picker.el.remove();
      this.picker = null;
      onPick(space);
    }, onCancel);
    this.picker = picker;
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
    const place = () => {
      if (near) picker.placeNear(near);
      else Object.assign(picker.el.style, { left: `${Math.max(8, (window.innerWidth - 300) / 2)}px`, top: `${Math.round(window.innerHeight * 0.2)}px` });
    };
    place();
    picker.focus();
    void (async () => {
      const [result, preferred] = await Promise.all([this.loadSpaces(), lastSpace()]);
      if (this.picker !== picker) return;
      if (!result.ok) {
        picker.el.remove();
        this.picker = null;
        this.showNotice(result.error, () => this.showPicker(near, onPick, onCancel));
        return;
      }
      picker.setSpaces(result.spaces, preferred);
      place();
    })();
  }

  private chooseSpaceThen(then: (space: Space) => void, what: string) {
    this.reset();
    this.state = 'choosing';
    this.overlay.announce(`Choose a space for ${what.toLowerCase()}.`);
    this.showPicker(null, then, () => this.stop());
  }

  private showNotice(error: HostError, retry?: () => void) {
    this.card?.remove();
    const words = describeHostError(error);
    this.escapeStops();
    const card = noticeCard(words.title, words.detail, () => this.stop(), retry && error.code !== 'trial_ended' ? { label: 'Try again', run: () => {
      card.remove();
      retry();
    } } : undefined);
    this.card = card;
    this.overlay.layer.append(card);
    (card.querySelector('.cv-btn-primary, .cv-btn-secondary') as HTMLButtonElement | null)?.focus({ preventScroll: true });
  }

  // Saving ------------------------------------------------------------------

  private startCard(parts: Part[]): ProgressCard {
    this.card?.remove();
    const card = new ProgressCard(parts, () => this.stop());
    this.card = card.el;
    this.overlay.layer.append(card.el);
    return card;
  }

  private shotOptions(card?: ProgressCard, from = 30, to = 70) {
    return {
      hide: () => this.overlay.hideForShot(),
      show: () => this.overlay.showAfterShot(),
      onProgress: (f: number) => card?.setProgress(from + (to - from) * f),
    };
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

  /** Sends saves one after another and shows the result. */
  private async deliver(card: ProgressCard, builds: Built[], spaceName: string, onSaved?: () => void) {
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
        if (error.code === 'no_space') return this.chooseNewSpace(card, builds.slice(done), onSaved);
        this.escapeStops();
        const words = describeHostError(error);
        card.error(words.title, words.detail, error.code === 'trial_ended' ? undefined : () => {
          card.el.remove();
          const retryCard = this.startCard([]);
          void this.deliver(retryCard, builds.slice(done), spaceName, onSaved);
        });
        this.overlay.announce(`Not saved. ${words.title}.`);
        return;
      }
      done++;
      card.setProgress(70 + (25 * done) / builds.length);
    }
    const bytes = builds.reduce((sum, b) => sum + b.bytes + JSON.stringify(b.save).length, 0);
    const parts = card.el.querySelectorAll('.cv-part').length || builds.length;
    card.saved({ space: spaceName, parts, bytes, thumb: savedThumb(builds) });
    this.overlay.announce(`Saved to ${spaceName}.`);
    onSaved?.();
    this.state = 'idle';
    // Long enough to read the toast and see the thumbnail, then it fades.
    await card.leave(2400);
    // A new flow may have started while the card was leaving; leave it alone.
    if (this.card === card.el) this.stop();
  }

  /**
   * The space went away while saving: show the picker again with fresh spaces
   * and send the same saves, with the same ids, to the space chosen.
   */
  private chooseNewSpace(card: ProgressCard, builds: Built[], onSaved?: () => void) {
    card.el.remove();
    this.card = null;
    this.state = 'choosing';
    this.overlay.announce('That space is gone. Pick another space.');
    this.showPicker(
      null,
      (space) => {
        this.state = 'saving';
        for (const built of builds) built.save.space = space.folder;
        const retryCard = this.startCard([]);
        retryCard.setSubtitle(`to ${space.name}`);
        void this.deliver(retryCard, builds, space.name, onSaved);
      },
      () => this.stop(),
    );
  }

  private async savePart(el: Element, mode: PickMode, space: Space) {
    this.state = 'saving';
    this.removeListeners();
    this.bar?.el.remove();
    const isMedia = mode === 'image' || mode === 'icon';
    const title = titleFor(el, mode);
    const card = this.startCard([{ id: 'part', kind: isMedia ? 'image' : 'section', label: title }]);
    let current = card;
    card.setSubtitle(`to ${space.name}`);
    card.setProgress(5);

    try {
      let built: Built;
      if (isMedia) {
        const r = el.getBoundingClientRect();
        let html = el.tagName.toLowerCase() === 'svg' || el.tagName === 'IMG' || el.tagName === 'PICTURE' ? cleanCopy(el).clone.outerHTML : undefined;
        card.setProgress(30);
        // The file itself when the page lets us read it: the SVG of an icon, the original of an image.
        let shot: ShotReply | null = null;
        if (el instanceof SVGSVGElement) {
          const icon = await svgIconShot(el);
          if (icon) {
            shot = icon.shot;
            html = icon.markup;
          }
        } else {
          shot = await originalImageShot(el);
        }
        if (shot?.ok) {
          // The preview came from the file: screenshot.png is the page around it, with its box.
          const view = await screenshotView(el, this.shotOptions(card));
          if (view.ok) shot = { ...shot, ...(view.screenshot ? { screenshot: view.screenshot } : {}), bytes: shot.bytes + view.bytes, box: view.box };
          else okShot(view);
        }
        shot ??= await screenshotElement(el, this.shotOptions(card));
        // An image save also keeps the original file, as the page serves it.
        const image = mode === 'image' ? await originalImageFile(el) : null;
        built = buildImageSave({ kind: mode, space: space.folder, title, shot: okShot(shot), html, image, box: { width: r.width, height: r.height } });
      } else {
        const scripted = mode === 'motion' ? watchScriptedMotion(el) : Promise.resolve(0);
        const capture = await captureSection(el, { kind: mode });
        card.setProgress(25);
        const scriptedChanges = await scripted;
        let motion = mode === 'motion' ? capture.motion.main : undefined;
        if (mode === 'motion' && !motion && scriptedChanges > 10) motion = { trigger: 'script' };
        const extra: Part[] = [];
        if (capture.fonts.length) extra.push({ id: 'fonts', kind: 'fonts', label: `Fonts · ${plural(capture.fonts.length, 'family', 'families')}` });
        if (capture.colours.length) extra.push({ id: 'colours', kind: 'colours', label: `Colours · ${Math.min(8, capture.colours.length)}` });
        if (capture.motion.main || mode === 'motion') {
          extra.push({ id: 'motion', kind: 'motion', label: motionLabel(motion ?? capture.motion.main) });
        }
        const withParts = this.startCard([{ id: 'part', kind: 'section', label: capture.title }, ...extra]);
        // Errors from here on show on the card that is on screen.
        current = withParts;
        withParts.setSubtitle(`to ${space.name}`);
        withParts.setProgress(30);
        withParts.partDone('fonts');
        withParts.partDone('colours');
        withParts.partDone('motion');
        const shot = await screenshotElement(el, this.shotOptions(withParts));
        withParts.partDone('part');
        const kind = mode === 'motion' && motion ? 'motion' : 'section';
        built = buildPartSave({ kind, space: space.folder, capture, shot: okShot(shot), motion: kind === 'motion' ? motion : undefined });
        await this.deliver(withParts, [built], space.name, () => this.highlight?.setState('saved', `Saved to ${space.name}`));
        return;
      }
      card.partDone('part');
      await this.deliver(card, [built], space.name, () => this.highlight?.setState('saved', `Saved to ${space.name}`));
    } catch (e) {
      this.escapeStops();
      current.error('Could not read this part', e instanceof Error ? e.message : 'Try a smaller part of the page.');
    }
  }

  private async savePage(space: Space) {
    this.state = 'saving';
    this.removeListeners();
    this.highlight?.hide();
    this.bar?.el.remove();
    const card = this.startCard([{ id: 'page', kind: 'page', label: document.title || 'Whole page' }]);
    card.setSubtitle(`to ${space.name}`);
    try {
      const page = await capturePage();
      card.setProgress(25);
      const shot = await screenshotElement(document.documentElement, this.shotOptions(card, 25, 70));
      card.partDone('page');
      const built = buildPageSave({ space: space.folder, html: page.html, css: page.css, shot: okShot(shot), fonts: page.fonts, colours: page.colours });
      await this.deliver(card, [built], space.name);
    } catch (e) {
      this.escapeStops();
      card.error('Could not read this page', e instanceof Error ? e.message : 'Try again in a moment.');
    }
  }

  /** A link, or a video or post when the page is one, with the page's own picture as preview. */
  private async saveLink(space: Space) {
    this.state = 'saving';
    const metas = pageMetas();
    const kind = linkKind(location.href, metas);
    const ogTitle = metas.find((m) => m.key === 'og:title')?.content;
    const title = (kind !== 'link' && ogTitle) || document.title || ogTitle || location.hostname;
    const card = this.startCard([{ id: 'link', kind: 'link', label: title }]);
    card.setSubtitle(`to ${space.name}`);
    card.setProgress(20);
    try {
      // The picture the site chose for sharing; a screenshot of the page only when none loads.
      const shot = (await pagePictureShot(location.href, metas)) ?? (await screenshotViewport(this.shotOptions(card)));
      card.partDone('link');
      await this.deliver(card, [buildLinkSave(space.folder, okShot(shot), kind, title)], space.name);
    } catch (e) {
      this.escapeStops();
      card.error('Could not save this page', e instanceof Error ? e.message : 'Try again in a moment.');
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
    const iconLink = document.querySelector<HTMLLinkElement>('link[rel~="icon"]')?.href;
    const favicon = iconLink && /^https?:/.test(iconLink) ? iconLink : /^https?:/.test(location.origin) ? `${location.origin}/favicon.ico` : null;
    const panel = new FoundPanel(
      { domain, favicon, fonts, colours, focus },
      (selection) => void this.saveFound(selection, domain),
      () => this.stop(),
    );
    this.panel = panel;
    this.overlay.layer.append(panel.el);
    this.overlay.announce(`Found ${plural(fonts.length, 'font')} and ${plural(colours.length, 'colour')} on ${domain}.`);
    void (async () => {
      const [result, preferred] = await Promise.all([this.loadSpaces(), lastSpace()]);
      if (this.panel !== panel) return;
      if (result.ok) panel.setSpaces(result.spaces, preferred);
      else {
        panel.setSpacesError('App not connected');
        this.showNotice(result.error, () => this.openFound(focus));
      }
    })();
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
  const withPreview = builds.find((b) => b.files.preview);
  if (withPreview) return { kind: withPreview.save.kind === 'icon' ? 'icon' : 'image', src: withPreview.files.preview! };
  const colours = builds.find((b) => b.save.colours?.length && b.save.kind === 'colours')?.save.colours;
  if (colours?.length) return { kind: 'colours', hexes: colours.map((c) => c.hex) };
  const font = builds.find((b) => b.save.kind === 'font')?.save.fonts?.[0];
  if (font) return { kind: 'font', family: font.family };
  const favicon = builds.find((b) => b.files.favicon)?.files.favicon;
  return favicon ? { kind: 'favicon', src: favicon } : null;
}

/** A screenshot to save, null when there is none; stops the save when the tab left the front. */
function okShot(shot: ShotReply): ShotReply | null {
  if (!shot.ok && shot.error === TAB_LEFT) throw new Error('You switched tabs while it was saving. Stay on this page and try again.');
  return shot.ok ? shot : null;
}

function motionLabel(motion: { duration?: number; easing?: string; trigger?: string } | undefined): string {
  if (!motion) return 'No CSS motion found';
  if (motion.trigger === 'script' && motion.duration === undefined) return 'Motion runs in JavaScript';
  const trigger = motion.trigger === 'hover' ? 'Hover animation' : motion.trigger === 'loop' ? 'Looping animation' : 'Animation';
  return `${trigger} · ${motion.duration} ms`;
}
