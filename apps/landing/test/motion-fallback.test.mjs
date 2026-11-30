// The motion system on engines without CSS linear() easing (Safari before 17.2, Chrome before 113, Firefox before
// 112). There the Web Animations API throws on a linear() easing, and a throw inside a React update blanks the page.
// These checks run lib/motion.ts itself, compiled with TypeScript, without a browser.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const source = readFileSync(path.join(root, "lib/motion.ts"), "utf8");
const js = ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
}).outputText;

/** A fresh copy of lib/motion.ts each time, so the once only support check starts undecided. */
let copies = 0;
const load = () => import(`data:text/javascript;base64,${Buffer.from(`${js}\n// copy ${++copies}\n`).toString("base64")}`);

const motion = await load();
const NAMES = ["smooth", "snappy", "pop", "gentle", "float"];

/** The points of a linear() curve, evenly spaced from 0 to 1 (none of the springs gives stop positions). */
const pointsOf = (easing) => easing.match(/^linear\((.*)\)$/)[1].split(",").map(Number);
const linearAt = (points, x) => {
  const f = x * (points.length - 1);
  const i = Math.min(points.length - 2, Math.floor(f));
  return points[i] + (points[i + 1] - points[i]) * (f - i);
};
const bezierOf = (easing) => easing.match(/^cubic-bezier\(([^)]*)\)$/)?.[1].split(",").map(Number);
const curve = ([x1, y1, x2, y2], s) => [
  3 * (1 - s) ** 2 * s * x1 + 3 * (1 - s) * s * s * x2 + s ** 3,
  3 * (1 - s) ** 2 * s * y1 + 3 * (1 - s) * s * s * y2 + s ** 3,
];
const bezierAt = (p, x) => {
  let lo = 0;
  let hi = 1;
  for (let k = 0; k < 40; k++) {
    const mid = (lo + hi) / 2;
    if (curve(p, mid)[0] < x) lo = mid;
    else hi = mid;
  }
  return curve(p, (lo + hi) / 2)[1];
};
const SAMPLES = Array.from({ length: 1001 }, (_, i) => i / 1000);

/** An element on an engine without linear(): it throws on such an easing, as Safari 16.4 to 17.1 does. */
const oldEngineElement = () => {
  const calls = [];
  return {
    calls,
    animate(keyframes, options) {
      const refused = [options?.easing, ...keyframes.map((k) => k.easing)].find((e) => typeof e === "string" && e.includes("linear("));
      if (refused) throw new TypeError(`'${refused.slice(0, 20)}...' is not a valid value for easing`);
      calls.push(options);
      return { options, cancel() {} };
    },
  };
};

test("every spring has a cubic bezier stand in, with both x values between 0 and 1", () => {
  assert.deepEqual(Object.keys(motion.springFallbacks).sort(), Object.keys(motion.cssSprings).sort());
  assert.deepEqual(Object.keys(motion.cssSprings).sort(), [...NAMES].sort());
  for (const name of NAMES) {
    const p = bezierOf(motion.springFallbacks[name]);
    assert.ok(p && p.length === 4 && p.every(Number.isFinite), `${name}: a cubic-bezier() with four numbers`);
    assert.ok(p[0] >= 0 && p[0] <= 1 && p[2] >= 0 && p[2] <= 1, `${name}: x1 and x2 within 0 to 1, or the curve is invalid`);
  }
});

test("each stand in follows its spring closely and never overshoots more than the spring does", () => {
  for (const name of NAMES) {
    const points = pointsOf(motion.cssSprings[name].easing);
    const p = bezierOf(motion.springFallbacks[name]);
    const gap = Math.max(...SAMPLES.map((x) => Math.abs(bezierAt(p, x) - linearAt(points, x))));
    // lib/motion.ts promises 3.2 percent of the travel at most, 5.4 for pop.
    assert.ok(gap <= (name === "pop" ? 0.054 : 0.032), `${name}: the stand in strays ${gap.toFixed(4)} from the spring`);
    const peak = Math.max(...SAMPLES.map((s) => curve(p, s)[1]));
    assert.ok(peak <= Math.max(...points) + 0.001, `${name}: the stand in peaks at ${peak.toFixed(4)}, above its spring`);
  }
});

test("springTiming: the linear() curve where it parses, the stand in where it does not, the same duration", () => {
  for (const name of NAMES) {
    const { duration, easing } = motion.cssSprings[name];
    assert.deepEqual(motion.springTiming(name, true), { duration, easing });
    assert.deepEqual(motion.springTiming(name, false), { duration, easing: motion.springFallbacks[name] });
  }
});

test("cssParsesLinear asks CSS.supports and never throws", () => {
  const asked = [];
  const css = (answer) => ({
    supports(property, value) {
      asked.push([property, value]);
      return answer;
    },
  });
  assert.equal(motion.cssParsesLinear(undefined), false, "no CSS object");
  assert.equal(motion.cssParsesLinear({}), false, "no CSS.supports");
  assert.equal(motion.cssParsesLinear(css(false)), false, "an engine without linear()");
  assert.equal(motion.cssParsesLinear(css(true)), true, "a current engine");
  assert.deepEqual(asked[0], ["transition-timing-function", "linear(0, 1)"]);
  const throwing = {
    supports() {
      throw new Error("refused");
    },
  };
  assert.equal(motion.cssParsesLinear(throwing), false, "a CSS.supports that throws");
});

test("support is decided once in the browser, and never on the server", async (t) => {
  const fresh = await load();
  let asked = 0;
  let answer = false;
  t.after(() => {
    delete globalThis.window;
    delete globalThis.CSS;
  });
  globalThis.CSS = {
    supports() {
      asked += 1;
      return answer;
    },
  };
  // Server rendering: no window, so nothing is asked and nothing is kept.
  assert.equal(typeof globalThis.window, "undefined");
  assert.equal(fresh.supportsLinearEasing(), true);
  assert.equal(asked, 0, "the server never asks");

  // The browser, on an engine without linear(): asked once, then the answer is kept.
  globalThis.window = globalThis;
  assert.equal(fresh.supportsLinearEasing(), false);
  answer = true;
  assert.equal(fresh.supportsLinearEasing(), false, "the first answer stays");
  assert.equal(asked, 1, "CSS.supports is asked once");
  assert.equal(fresh.springTiming("gentle").easing, fresh.springFallbacks.gentle, "the hero line gets the stand in");

  // A current engine keeps the linear() curves.
  const current = await load();
  assert.equal(current.supportsLinearEasing(), true);
  assert.equal(current.springTiming("gentle").easing, current.cssSprings.gentle.easing);
});

test("animateSafely never throws: a refused easing, a missing animate and a working engine", () => {
  const old = oldEngineElement();
  const moves = [{ transform: "translate(12px, 0px)" }, { transform: "none" }];
  // The bug: the hero line's FLIP handed linear() straight to animate, and the throw blanked the page.
  assert.throws(() => old.animate(moves, motion.springTiming("gentle", true)), TypeError);
  assert.equal(motion.animateSafely(old, moves, motion.springTiming("gentle", true)), null, "refused, so it snaps");
  // The fix: on that engine the stand in runs.
  const run = motion.animateSafely(old, moves, motion.springTiming("gentle", false));
  assert.ok(run, "the stand in runs");
  assert.equal(old.calls.at(-1).easing, motion.springFallbacks.gentle);
  assert.equal(motion.animateSafely({}, moves, { duration: 100 }), null, "no Web Animations API");
  const broken = {
    animate() {
      throw new DOMException("Offsets must be in order", "TypeError");
    },
  };
  assert.equal(motion.animateSafely(broken, moves, { duration: 100 }), null, "any other refusal");
});

/** Code without its comments. */
const withoutComments = (code) => code.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'`])\/\/.*$/gm, "$1");

test("the Web Animations calls of the motion engine and Copy for AI are guarded and read springs through springTiming", () => {
  for (const file of ["components/motion/flip.tsx", "components/motion/use-loop.ts", "components/bento/copy-for-ai.tsx"]) {
    const code = withoutComments(readFileSync(path.join(root, file), "utf8"));
    assert.doesNotMatch(code, /\.animate\(/, `${file}: every animation goes through animateSafely`);
    assert.match(code, /animateSafely\(/, `${file}: uses animateSafely`);
    assert.doesNotMatch(code, /\bcssSprings\b/, `${file}: reads springs through springTiming`);
  }
});
