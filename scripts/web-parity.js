#!/usr/bin/env node
// Checks web/prologue/js/core.js against the app: runs the inputs in build/web-ref/parity.json (written by
// `OPTICON_WEB_EXPORT=1 swift test --filter WebParityTests`) through core.js and reports every difference.
// Numbers must agree to 1e-9 (relative); strings exactly.
//
//     /opt/homebrew/bin/node scripts/web-parity.js [--all]     (--all prints every mismatch, not the first 40)
//
// Also runs in Safari's engine, from the repo's root (it has the system's exp/log/pow, as the app does, so
// the answers there agree to the last bit; V8's differ in the last bit now and then):
//
//     /System/Library/Frameworks/JavaScriptCore.framework/Versions/A/Helpers/jsc scripts/web-parity.js
const inNode = typeof require !== 'undefined';
const root = inNode ? require('path').join(__dirname, '..') + '/' : '';
const readText = inNode ? (f) => require('fs').readFileSync(root + f, 'utf8') : (f) => read(f);
const say = inNode ? console.log : print;
const argv = inNode ? process.argv : typeof scriptArgs !== 'undefined' ? scriptArgs : [];

// Only the data and core.js are loaded (core.js needs nothing from ui.js), with a bare `window`.
const sandbox = globalThis;
sandbox.window = sandbox;
for (const f of ['web/prologue/data/prologue-data.js', 'web/prologue/js/core.js']) (0, eval)(readText(f) + '\n//# sourceURL=' + f);
const web = sandbox.P, CP = web.CP, H = web.History;

// ui.js's P.smooth, copied, to check it too against the app's.
const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const uiSmooth = (x, a, b) => { if (b <= a) return x >= b ? 1 : 0; const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };

const ev = (i, k) => CP.chapters[i].events[k];
const run = {
  const: ([name]) => (name === 'chapterCount' ? CP.chapters.length : CP[name]),
  hconst: ([name]) => (name === 'chapterCounts' ? H.chapters.map((c) => c.length) : H[name]),
  locate: ([p]) => CP.locate(p),
  event: ([i, p]) => CP.event(i, p),
  time: ([p]) => CP.time(p),
  yearsAgo: ([p]) => CP.yearsAgo(p),
  cardOpacity: ([p]) => CP.cardOpacity(p),
  sunBattery: ([p]) => CP.sunBattery(p),
  yearText: ([p, s]) => CP.yearText(p, new Date(s * 1000)),
  elapsedText: ([p]) => CP.elapsedText(p),
  clock: ([p]) => CP.clock(p),
  mark: ([i]) => CP.mark(i),
  chapter: ([i]) => { const c = CP.chapters[i]; return { title: c.title, isGap: c.isGap, isEarth: c.isEarth, length: c.length, symbol: c.symbol, charts: c.charts, events: c.events.length }; },
  untilNext: ([i, k]) => CP.untilNext(i, k),
  position: ([i, k, lu]) => CP.position(i, k, lu),
  label: ([i, k]) => CP.label(ev(i, k)),
  symbol: ([i, k, fallback]) => CP.symbol(ev(i, k), fallback),
  eventT: ([i, k]) => { const e = ev(i, k); return { t: e.t, ago: e.ago, weight: e.weight, after: e.after === undefined ? null : e.after }; },
  count: ([x]) => CP.count(x),
  group: ([x]) => CP.group(x),
  agoText: ([x]) => CP.agoText(x),
  duration: ([x, short]) => CP.duration(x, short),
  phiText: ([x]) => CP.phiText(x),
  negentropy: ([x]) => CP.negentropy(x),
  superscript: ([n]) => CP.superscript(n),
  cosmicBudget: ([t]) => H.cosmicBudget(t),
  scaleFactor: ([t]) => H.scaleFactor(t),
  elements: ([t]) => H.elements(t),
  climate: ([ago]) => H.climate(ago),
  mammalBiomass: ([year]) => H.mammalBiomass(year),
  rnd: ([i, salt]) => web.rnd(i, salt),
  smooth: ([x, a, b]) => { const v = CP.smooth(x, a, b), u = uiSmooth(x, a, b); return v === u ? v : `core ${v} != ui.js ${u}`; },
};

// `rnd` takes whole numbers beyond 2^53: read those arguments exactly.
const text = readText('build/web-ref/parity.json');
const big = JSON.parse(text.replace(/\["rnd",\[(-?\d+),(-?\d+)\]/g, '["rnd",["$1","$2"]')).cases;

const TOL = 1e-9;
const same = (a, b, tol = TOL) => {
  if (typeof a === 'number' && typeof b === 'number') return a === b || Math.abs(a - b) <= tol * Math.max(Math.abs(a), Math.abs(b));
  if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object') return a === b;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ka = Object.keys(a), kb = Object.keys(b);
  return ka.length === kb.length && ka.every((k) => k in b && same(a[k], b[k], tol));
};

const counts = {}, bad = {}, mismatches = [];
let exact = 0;
for (const [f, rawArgs, want] of big) {
  const args = f === 'rnd' ? rawArgs.map((s) => BigInt(s)) : rawArgs;
  counts[f] = (counts[f] || 0) + 1;
  let got;
  try { got = run[f](args); } catch (e) { got = 'THROWS ' + e.message; }
  if (got === undefined) got = null;
  if (same(got, want, 0)) exact++;
  if (!same(got, want)) { bad[f] = (bad[f] || 0) + 1; mismatches.push({ f, args: rawArgs, want, got }); }
}
const all = argv.includes('--all');
for (const m of all ? mismatches : mismatches.slice(0, 40)) say(`${m.f}(${JSON.stringify(m.args).slice(1, -1)})\n   app: ${JSON.stringify(m.want)}\n   web: ${JSON.stringify(m.got)}`);
say(Object.keys(counts).map((f) => `${f} ${counts[f] - (bad[f] || 0)}/${counts[f]}`).join('  '));
say(`${big.length} cases, ${mismatches.length} mismatches (${exact} identical to the last bit)`);
if (inNode) process.exit(mismatches.length ? 1 : 0);
else if (mismatches.length) quit(1);
