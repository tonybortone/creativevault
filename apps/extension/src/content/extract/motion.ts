// Reads the timing of motion on an element and its children: CSS
// transitions and animations from computed styles, running animations from
// the Web Animations API, and a hint when JavaScript moves things frame by
// frame (those cannot be read as a recipe).

import type { SaveMotion } from '@creativevault/core';
import { baseSelector, splitSelectors } from './cssText';
import type { LoadedSheets } from './css';

export interface MotionDetail {
  kind: 'transition' | 'animation' | 'web-animation';
  element: string;
  name?: string;
  properties: string[];
  duration: number; // ms
  delay: number; // ms
  easing: string;
  iterations?: number | 'infinite';
  trigger: 'hover' | 'focus' | 'load' | 'loop' | 'state' | 'script';
}

export interface MotionReport {
  details: MotionDetail[];
  /** Style attribute changes seen while watching, a sign of JavaScript animation. */
  scriptedChanges: number;
  main?: SaveMotion;
}

function toMs(value: string): number {
  const v = value.trim();
  if (v.endsWith('ms')) return parseFloat(v);
  if (v.endsWith('s')) return parseFloat(v) * 1000;
  return parseFloat(v) || 0;
}

/** Splits a comma list that may contain cubic-bezier(a, b, c, d). */
function list(value: string): string[] {
  const out: string[] = [];
  let depth = 0;
  let cur = '';
  for (const c of value) {
    if (c === '(') depth++;
    if (c === ')') depth--;
    if (c === ',' && depth === 0) {
      out.push(cur.trim());
      cur = '';
    } else cur += c;
  }
  if (cur.trim()) out.push(cur.trim());
  return out;
}

const at = <T>(arr: T[], i: number): T => arr[i % arr.length]!;

function describe(el: Element): string {
  const id = el.id ? `#${el.id}` : '';
  const cls = (el.getAttribute('class') ?? '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map((c) => `.${c}`).join('');
  return `${el.tagName.toLowerCase()}${id}${cls}`;
}

/** Properties that :hover or :focus rules change for this element. */
function stateProperties(el: Element, sheets: LoadedSheets | null): { hover: Set<string>; focus: Set<string> } {
  const hover = new Set<string>();
  const focus = new Set<string>();
  if (!sheets) return { hover, focus };
  const visit = (rules: CSSRuleList) => {
    for (const rule of rules) {
      if (rule instanceof CSSStyleRule) {
        for (const sel of splitSelectors(rule.selectorText)) {
          const isHover = sel.includes(':hover');
          const isFocus = sel.includes(':focus');
          if (!isHover && !isFocus) continue;
          const base = baseSelector(sel);
          let hit = false;
          try {
            hit = !!base && el.matches(base);
          } catch {
            hit = false;
          }
          if (!hit) continue;
          for (let i = 0; i < rule.style.length; i++) {
            const name = rule.style[i]!;
            if (isHover) hover.add(name);
            if (isFocus) focus.add(name);
          }
        }
      } else if ('cssRules' in rule && (rule as CSSGroupingRule).cssRules) visit((rule as CSSGroupingRule).cssRules);
    }
  };
  for (const s of sheets.readable) {
    try {
      visit(s.sheet.cssRules);
    } catch {
      // ignore
    }
  }
  return { hover, focus };
}

function matchesTransition(props: Set<string>, transitionProperty: string): boolean {
  if (transitionProperty === 'all') return props.size > 0;
  for (const p of props) if (p === transitionProperty || p.startsWith(`${transitionProperty}-`)) return true;
  return false;
}

export function readMotion(root: Element, sheets: LoadedSheets | null, maxElements = 1500): MotionReport {
  const details: MotionDetail[] = [];
  const elements = [root, ...root.querySelectorAll('*')].slice(0, maxElements);

  for (const el of elements) {
    const cs = getComputedStyle(el);
    const tProps = list(cs.transitionProperty);
    const tDur = list(cs.transitionDuration).map(toMs);
    const tDelay = list(cs.transitionDelay).map(toMs);
    const tEase = list(cs.transitionTimingFunction);
    const active = tProps.map((p, i) => ({ p, d: at(tDur, i), delay: at(tDelay, i), e: at(tEase, i) })).filter((t) => t.d > 0 && t.p !== 'none');
    if (active.length) {
      const states = stateProperties(el, sheets);
      // One detail per distinct timing.
      const groups = new Map<string, MotionDetail>();
      for (const t of active) {
        const key = `${t.d}|${t.delay}|${t.e}`;
        const trigger: MotionDetail['trigger'] = matchesTransition(states.hover, t.p)
          ? 'hover'
          : matchesTransition(states.focus, t.p)
            ? 'focus'
            : 'state';
        const g = groups.get(key);
        if (g) {
          g.properties.push(t.p);
          if (trigger !== 'state') g.trigger = trigger;
        } else {
          groups.set(key, { kind: 'transition', element: describe(el), properties: [t.p], duration: t.d, delay: t.delay, easing: t.e, trigger });
        }
      }
      details.push(...groups.values());
    }

    const names = list(cs.animationName).filter((n) => n !== 'none');
    if (names.length) {
      const dur = list(cs.animationDuration).map(toMs);
      const delay = list(cs.animationDelay).map(toMs);
      const ease = list(cs.animationTimingFunction);
      const iter = list(cs.animationIterationCount);
      names.forEach((name, i) => {
        const count = at(iter, i);
        const infinite = count === 'infinite';
        details.push({
          kind: 'animation',
          element: describe(el),
          name,
          properties: [],
          duration: at(dur, i),
          delay: at(delay, i),
          easing: at(ease, i),
          iterations: infinite ? 'infinite' : parseFloat(count),
          trigger: infinite ? 'loop' : 'load',
        });
      });
    }
  }

  // Fill in animated properties from running animations, and catch
  // animations started from JavaScript with element.animate().
  for (const animation of root.getAnimations({ subtree: true })) {
    const effect = animation.effect as KeyframeEffect | null;
    const target = effect?.target;
    if (!effect || !target) continue;
    const props = new Set<string>();
    for (const frame of effect.getKeyframes()) {
      for (const k of Object.keys(frame)) if (!['offset', 'computedOffset', 'easing', 'composite'].includes(k)) props.add(k.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`));
    }
    if (animation instanceof CSSAnimation) {
      const d = details.find((x) => x.kind === 'animation' && x.name === animation.animationName && x.properties.length === 0);
      if (d) d.properties = [...props];
      continue;
    }
    if (animation instanceof CSSTransition) continue;
    const timing = effect.getTiming();
    details.push({
      kind: 'web-animation',
      element: describe(target as Element),
      properties: [...props],
      duration: typeof timing.duration === 'number' ? timing.duration : 0,
      delay: timing.delay ?? 0,
      easing: timing.easing ?? 'linear',
      iterations: timing.iterations === Infinity ? 'infinite' : timing.iterations,
      trigger: 'script',
    });
  }

  return { details, scriptedChanges: 0, main: pickMain(root, details) };
}

/** The motion that best describes the part: the root's own first, then the longest. */
function pickMain(root: Element, details: MotionDetail[]): SaveMotion | undefined {
  if (!details.length) return undefined;
  const rootName = describe(root);
  const score = (d: MotionDetail) =>
    (d.element === rootName ? 1_000_000 : 0) + (d.kind === 'animation' ? 10_000 : 0) + (d.trigger === 'hover' ? 5_000 : 0) + d.duration;
  const best = [...details].sort((a, b) => score(b) - score(a))[0]!;
  const sameTiming = details.filter((d) => d.duration === best.duration && d.easing === best.easing);
  const properties = [...new Set(sameTiming.flatMap((d) => (d.properties.length ? d.properties : d.name ? [d.name] : [])))];
  return {
    duration: Math.round(best.duration),
    easing: best.easing,
    delay: `${Math.round(best.delay)}ms`,
    properties,
    trigger: best.trigger,
  };
}

/** Watches style attribute changes for a moment. Many changes mean JavaScript animation. */
export function watchScriptedMotion(root: Element, ms = 800): Promise<number> {
  return new Promise((resolve) => {
    let count = 0;
    const observer = new MutationObserver((records) => {
      count += records.length;
    });
    observer.observe(root, { attributes: true, attributeFilter: ['style', 'transform'], subtree: true });
    setTimeout(() => {
      observer.disconnect();
      resolve(count);
    }, ms);
  });
}
