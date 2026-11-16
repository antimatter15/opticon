// CosmicParodyApps4.swift: AnimalCaptcha, CoalAir, BridgeStatus, EntropyDoc, MoonClaim, Gatekeeper.
(function () {
  const P = window.P, { V, H, Z, T, Sym, Spacer, div } = P;
  /// P.T lifts its text half a point, which is where most of the app's text lands; the lines that don't, say so.
  const down = { top: 0 };
  /// SwiftUI's .semibold and .heavy are 590 and 860 on San Francisco's weight axis, not CSS's 600 and 800: with these
  /// the glyphs and their spacing are the app's. (Text only: P.Sym looks its masks up by name.)
  const semibold = 590, heavy = 860;
  const lh = (s, d) => P.lineHeight(s, d);
  /// The app draws its text with macOS's font smoothing (heavier strokes, most of all light on dark); the page's
  /// default is plain antialiasing. Each window here asks for the app's.
  const smooth = { webkitFontSmoothing: 'subpixel-antialiased' };

  // ---- private helpers

  /// How WebKit wraps `text` in `maxW` points: {width: of the longest line, without the spaces that hang
  /// off its end (a SwiftUI Text is as wide as its lines; a CSS block isn't), lines: [[first word, last word]…], words}.
  let wrapper = null;
  const slack = 1;   // (the app fits a line that is a hair too long by WebKit's measure)
  const wrapCache = new Map();
  const wrapped = (text, maxW, size, weight, design, italic, breakSpace) => {
    const key = [text, maxW, size, weight, design, italic, breakSpace].join('|');
    let r = wrapCache.get(key);
    if (r) return r;
    if (!wrapper) {
      wrapper = document.createElement('div');
      wrapper.style.cssText = 'position:absolute;left:-99999px;top:0;visibility:hidden;white-space:pre-wrap;overflow-wrap:anywhere;';
      document.body.appendChild(wrapper);
    }
    Object.assign(wrapper.style, { width: maxW + (breakSpace ? slack : 0) + 'px', fontSize: size + 'px', fontWeight: P.weight(weight), fontFamily: P.family(design), fontStyle: italic ? 'italic' : 'normal' });
    wrapper.textContent = text;
    const node = wrapper.firstChild, range = document.createRange();
    const words = [], lines = [];
    let lo = Infinity, hi = -Infinity, top = null, split = false;
    const re = /\S+/g;
    for (let m; node && (m = re.exec(text));) {
      range.setStart(node, m.index); range.setEnd(node, m.index + m[0].length);
      const rects = range.getClientRects();
      if (rects.length > 1) split = true;   // (a word too long for the line, broken inside)
      for (const b of rects) { lo = Math.min(lo, b.left); hi = Math.max(hi, b.right); }
      const y = rects.length ? Math.round(rects[0].top) : top;
      if (y !== top) { lines.push([words.length, words.length]); top = y; } else lines[lines.length - 1][1] = words.length;
      words.push([m.index, m.index + m[0].length]);
    }
    // (breakSpace: a line that was broken keeps the space it was broken at in its width, and the width goes to the
    // nearest whole point. The app's centred serif caption does that; its other text doesn't.)
    let width = hi > lo ? Math.min(maxW, Math.ceil(hi - lo)) : 0;
    if (breakSpace && words.length) {
      let widest = 0;
      lines.forEach((ln, k) => {
        const end = k + 1 < lines.length ? words[lines[k + 1][0]][0] : words[ln[1]][1];
        widest = Math.max(widest, P.textWidth(text.slice(words[ln[0]][0], end), size, weight, design, { italic }));
      });
      width = Math.min(maxW, Math.ceil((split ? hi - lo : widest) - 0.5));
    }
    r = { width, lines, words };
    if (wrapCache.size > 4000) wrapCache.clear();
    wrapCache.set(key, r);
    return r;
  };
  const wrapWidth = (...args) => wrapped(...args).width;
  /// The text as the app breaks it: where two lines would leave one word alone on the second, the word
  /// before it is brought down too (TextKit's "push out" line breaking, which SwiftUI's Text uses).
  const pushOut = (text, maxW, size, weight, design, italic) => {
    const r = wrapped(text, maxW, size, weight, design, italic);
    if (r.lines.length !== 2 || r.lines[1][0] !== r.lines[1][1] || r.lines[0][1] - r.lines[0][0] < 2) return text;
    const w = r.words[r.lines[0][1]];
    return text.slice(0, w[0]).replace(/\s+$/, '') + '\n' + text.slice(w[0]);
  };

  /// A single line of Text in the box SwiftUI gives it: as wide as its glyphs, rounded up to a whole point
  /// (which is what places a trailing line on the app's pixels; a centred one is centred on its glyphs).
  const L = (text, o = {}) => T(text, Object.assign({}, o, { nowrap: true, style: Object.assign({ width: Math.ceil(P.textWidth(String(text), o.size, o.weight, o.design, o) - 0.01), flex: 'none' }, o.style) }));

  /// A single centred line (it never wraps; its glyphs are centred exactly).
  const C = (text, o = {}) => T(text, Object.assign({}, o, { nowrap: true }));

  /// A two-colour (palette) filled-circle symbol: the mark in `mark`, the disc in `fill`.
  const disc = (name, size, mark, fill) => {
    const [w, h] = P.symSize(name, size);
    return div({ position: 'relative', width: w, height: h, flex: 'none' },
      div({ position: 'absolute', left: w * 0.14, top: h * 0.14, width: w * 0.72, height: h * 0.72, borderRadius: '50%', background: mark }),
      Sym(name, { size, color: fill, style: { position: 'absolute', left: 0, top: 0 } }));
  };

  /// BrowserBar (CosmicWindows.swift), a private copy.
  const BrowserBar = (url, load = 1, secure = true) => {
    const c = P.Desk.text(0.6), s = { size: 12, weight: 'medium', color: c };
    return V({ spacing: 0, style: { alignSelf: 'stretch', flex: 'none' } },
      H({ spacing: 12, style: { alignSelf: 'stretch', height: 38, padding: '0 12px', background: P.Desk.gray(0.22), position: 'relative' } },
        Sym('chevron.left', s), Sym('chevron.right', Object.assign({}, s, { style: { opacity: 0.4 } })),
        H({ spacing: 5, style: { flex: '1 1 0', minWidth: 0, height: 24, padding: '0 10px', justifyContent: 'center', borderRadius: 7, background: P.Desk.text(0.09) } },
          Sym(secure ? 'lock.fill' : 'lock.open', { size: 9, color: P.Desk.text(0.5) }),
          T(url, { size: 11, color: P.Desk.text(0.9), lineLimit: 1, style: down })),
        Sym('arrow.clockwise', Object.assign({}, s, { style: { position: 'relative', left: -0.5 } })), Sym('square.and.arrow.up', Object.assign({}, s, { style: { position: 'relative', left: -0.5 } })),
        div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 1, background: P.Desk.text(0.12) })),
      div({ alignSelf: 'stretch', height: 2 }, div({ width: load * 100 + '%', height: 2, background: P.sys('blue'), opacity: load < 1 ? 1 : 0 })));
  };

  /// math (CosmicArtifacts.swift): _{…} subscripts and ^{…} superscripts in a serif italic. A private copy.
  const math = (s, size, color, extra = 0) => {
    const kids = [];
    let rest = s;
    for (;;) {
      const i = rest.search(/[_^]/);
      if (i < 0) break;
      kids.push(rest.slice(0, i));
      const sub = rest[i] === '_';
      let after = rest.slice(i + 1), piece;
      const close = after.indexOf('}');
      if (after[0] === '{' && close >= 0) { piece = after.slice(1, close); after = after.slice(close + 1); } else { piece = after.slice(0, 1); after = after.slice(1); }
      kids.push(P.el('span', { style: { fontSize: size * 0.62, position: 'relative', top: sub ? size * 0.22 : -size * 0.38 } }, piece));
      rest = after;
    }
    kids.push(rest);
    return P.el('div', { class: 't', style: Object.assign(P.font(size, 'regular', 'serif'), { fontStyle: 'italic', whiteSpace: 'pre', color, position: 'relative', top: 0, height: P.lineHeight(size, 'serif') + extra }) }, ...kids);
  };

  /// SetupAssistant.noise (CosmicSetup.swift), a private copy.
  const M64 = (1n << 64n) - 1n;
  const mixer = (x) => {
    x = (x + 0x9E3779B97F4A7C15n) & M64;
    x = ((x ^ (x >> 30n)) * 0xBF58476D1CE4E5B9n) & M64;
    x = ((x ^ (x >> 27n)) * 0x94D049BB133111EBn) & M64;
    x ^= x >> 31n;
    return Number(x % 100000n) / 100000;
  };
  const setupNoise = (i, salt) => mixer(BigInt.asUintN(64, BigInt(i) * 7919n + BigInt(salt) * 104729n + 4321n));

  /// Two colours ([r, g, b] 0…1, sRGB) mixed in Oklab, as SwiftUI's gradients are.
  const toLin = (v) => (v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)), toS = (v) => (v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055);
  const oklab = (c) => {
    const r = toLin(c[0]), g = toLin(c[1]), b = toLin(c[2]);
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b), m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b), s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
  };
  const oklabMix = (c1, c2, f) => {
    const A = oklab(c1), B = oklab(c2), L = A[0] + (B[0] - A[0]) * f, a = A[1] + (B[1] - A[1]) * f, b = A[2] + (B[2] - A[2]) * f;
    const l = Math.pow(L + 0.3963377774 * a + 0.2158037573 * b, 3), m = Math.pow(L - 0.1055613458 * a - 0.0638541728 * b, 3), s = Math.pow(L - 0.0894841775 * a - 1.291485548 * b, 3);
    return P.rgb(toS(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s), toS(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s), toS(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s));
  };

  // ---- AnimalCaptcha
  const captchaBlue = (a = 1) => P.rgb(0.29, 0.56, 0.89, a);
  P.artifacts.captcha = (a, t) => {
    const retry = t > 0.22 && t < 0.42;
    const picked = Math.floor(9 * P.smooth(t, 0.44, 0.74) + 0.001);
    const verified = t > 0.82;
    const order = [4, 1, 7, 3, 5, 0, 2, 6, 8].slice(0, picked);
    const W = a.size[0] - 14, Hh = a.size[1] - 14;
    const headH = 24 + lh(12) + lh(22) + lh(11) + 2;
    const geoH = Hh - headH - 30 - 12;
    const side = (Math.min(W, geoH) - 4) / 3, S = side * 3 + 4;
    const tiles = [];
    for (let row = 0; row < 3; row++) for (let column = 0; column < 3; column++) {
      const k = row * 3 + column, on = order.includes(k);
      tiles.push(div({ position: 'absolute', left: column * (side + 2), top: row * (side + 2), width: side, height: side },
        div({ position: 'absolute', inset: 0, overflow: 'hidden', background: P.white(0.85), transform: on ? 'scale(0.86)' : null },
          P.Img('dickinsonia', { style: { position: 'absolute', left: -column * (side + 2), top: -row * (side + 2), width: S, height: S } })),
        on && div({ position: 'absolute', left: 1.5, top: 1.5 },   // (1, 1 from the corner; the app lands it on the next half point)
          disc('checkmark.circle.fill', 15, '#fff', captchaBlue()))));
    }
    const flash = (t > 0.16 && t < 0.22) || (t > 0.76 && t < 0.82);
    return V({ spacing: 6, style: Object.assign({ padding: 7, background: '#fff' }, smooth) },
      V({ align: 'leading', spacing: 1, style: { alignSelf: 'stretch', padding: 12, background: captchaBlue(), color: '#fff' } },
        T('Select all squares with', { size: 12, style: down }), T('an animal', { size: 22, weight: 'bold' }), T('If there are none, click skip', { size: 11, style: down })),
      div({ alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, position: 'relative' },
        div({ position: 'absolute', left: (W - S) / 2, top: (geoH - S) / 2, width: S, height: S },
          tiles,
          verified && V({ spacing: 5, style: { position: 'absolute', left: '50%', top: '50%', transform: 'translate(-50%, -50%)', width: Math.ceil(side * 2.4), padding: 12, borderRadius: 8, background: P.white(1, 0.93), opacity: P.smooth(t, 0.82, 0.9) } },
            disc('checkmark.circle.fill', 40, '#fff', P.rgb(0.1, 0.62, 0.3)),
            C('Verified: animal', { size: 15, weight: 'bold', color: '#000', style: { top: 0 } }),
            T('Cholesterol found in the fossil (2018). Time to solve: 71 years.', { size: 10, color: P.white(0.3), align: 'center', style: { top: 0 } })))),
      H({ spacing: 10, style: { alignSelf: 'stretch', padding: '0 4px' } },
        ['arrow.clockwise', 'headphones', 'info.circle'].map((s) => Sym(s, { size: 13, color: P.white(0.45) })),
        T(retry ? 'Please try again.' : 'Dickinsonia · described 1947', { size: 10, weight: retry ? semibold : 'regular', color: retry ? P.rgb(0.8, 0.1, 0.1) : P.white(0.5), nowrap: true, style: { left: -0.5 } }),
        Spacer(),
        H({ style: { width: 78, height: 30, justifyContent: 'center', borderRadius: 3, background: captchaBlue(flash ? 0.6 : 1) } },
          C(picked === 0 ? 'SKIP' : 'VERIFY', { size: 12, weight: 'bold', color: '#fff', style: down }))));
  };

  // ---- CoalAir
  const coalRows = [
    ['flame.fill', [0.9, 0.3, 0.1], 'Fire danger: Extreme', 'Wet wood burns. Lightning starts fires in swamps.'],
    ['ant.fill', [0.55, 0.35, 0.7], 'Insect size: Very large', 'Griffinflies 70 cm across. Millipedes 2.5 m long.'],
    ['tree.fill', [0.15, 0.55, 0.3], 'Trees: falling over, not rotting', 'Nothing can digest wood yet. Expect coal.'],
    ['camera.macro', [0.85, 0.6, 0.1], 'Pollen: None', 'Flowers are 200 million years away.'],
  ];
  P.artifacts.coalAir = (a, t) => {
    const f = P.smooth(t, 0.06, 0.5);
    const oxygen = 21 + 14 * f;
    const off = f > 0.62;
    const pad = 8, G = 138 + pad * 2;
    const gauge = P.Canvas(G, G, (ctx) => {
      const c = G / 2, r = 69, a0 = (135 * Math.PI) / 180, full = 1.5 * Math.PI;
      ctx.translate(0, -0.5);   // (the column lands on a half point; a canvas only on whole ones)
      ctx.lineWidth = 12; ctx.lineCap = 'round';
      ctx.strokeStyle = P.white(1, 0.18);
      ctx.beginPath(); ctx.arc(c, c, r, a0, a0 + full); ctx.stroke();
      const g = ctx.createConicGradient(a0, c, c);
      // (SwiftUI mixes a gradient's colours perceptually, in Oklab; a canvas mixes them in sRGB. So: many stops.)
      const cols = ['Green', 'Yellow', 'Orange', 'Red'].map((n) => P.data.systemColors[P.dark ? 'dark' : 'light']['swiftui' + n]);
      for (let k = 0; k < 3; k++) for (let j = 0; j <= 12; j++) g.addColorStop(Math.min(0.75, 0.25 * (k + j / 12)), oklabMix(cols[k], cols[k + 1], j / 12));
      g.addColorStop(0.875, P.arr(cols[3])); g.addColorStop(0.875, P.arr(cols[0])); g.addColorStop(1, P.arr(cols[0]));
      ctx.strokeStyle = g;
      ctx.beginPath(); ctx.arc(c, c, r, a0, a0 + full * Math.min(1, oxygen / 30)); ctx.stroke();
    }, { position: 'absolute', left: -pad, top: -pad });
    return H({ spacing: 16, style: Object.assign({ padding: 16, background: `linear-gradient(180deg, ${P.rgb(0.12, 0.3, 0.24)}, ${P.rgb(0.3, 0.36, 0.16)})` }, smooth) },
      V({ spacing: 8, style: { width: 160 } },
        div({ position: 'relative', width: 138, height: 138, display: 'flex', alignItems: 'center', justifyContent: 'center' },
          gauge,
          V({ spacing: 0, style: { position: 'relative' } },
            C(oxygen.toFixed(0) + '%', { size: 38, weight: semibold, design: 'rounded', digits: true, color: '#fff', style: down }),
            C('oxygen', { size: 12, color: P.white(1, 0.75), style: { top: 0 } }))),
        H({ style: { height: 20, padding: '0 9px', borderRadius: 10, background: off ? P.sys('red', 0.8) : P.white(1, 0.18) } },
          C(off ? 'Off the scale' : 'Today: 21%', { size: 11, weight: semibold, color: '#fff', style: down })),
        C('Good day to be an arthropod.', { size: 10.5, italic: true, color: P.white(1, 0.8), opacity: P.smooth(t, 0.8, 0.9) })),
      // (In the middle of the window's height, like the dial beside it: at the top, a quarter of the window was empty under it.)
      V({ align: 'leading', spacing: 9, style: { flex: '1 1 0', minWidth: 0 } },
        T('AIR · COAL SWAMP, PANGAEA', { size: 10, weight: semibold, color: P.white(1, 0.65) }),
        coalRows.map((row, k) => H({ align: 'top', spacing: 9, style: { alignSelf: 'stretch', padding: 8, borderRadius: 9, background: P.rgb(0, 0, 0, 0.22), opacity: P.smooth(t, 0.3 + 0.11 * k, 0.38 + 0.11 * k) } },
          H({ style: { width: 26, height: 26, justifyContent: 'center', borderRadius: 13, background: P.arr(row[1]) } }, Sym(row[0], { size: 13, color: '#fff' })),
          V({ align: 'leading', spacing: 1, style: { flex: '0 1 auto', minWidth: 0 } },
            T(row[2], { size: 12, weight: semibold, color: '#fff', style: down }),
            T(row[3], { size: 10.5, color: P.white(1, 0.75) }))))));
  };

  // ---- BridgeStatus
  const bridgeNavy = P.rgb(0.08, 0.2, 0.38);
  const bridgeRows = [
    ['Width', '1,600 km, north to south'],
    ['Toll', 'None'],
    ['Surface', 'Grass (mammoth steppe). Sea level 120 m below normal'],
    ['Eastbound', 'Bison, mammoths, people (on foot, expect delays of several thousand years)'],
    ['Westbound', 'Horses, camels'],
    ['Exit south', 'CLOSED: two ice sheets across the road. Reopens in ~5,000 years'],
    ['Planned works', 'Permanent closure in ~8,000 years (sea-level rise). No replacement is planned'],
  ];
  P.artifacts.bridgeStatus = (a, t) => {
    return V({ spacing: 0, style: smooth },
      BrowserBar('beringia-bridge.gov/status', P.smooth(t, 0, 0.1)),
      H({ style: { alignSelf: 'stretch', height: 34, padding: '0 14px', background: bridgeNavy, color: '#fff' } },
        Sym('road.lanes', { size: 14 }),
        T('BERINGIA LAND BRIDGE AUTHORITY', { size: 12, weight: 'bold', tracking: 0.5, nowrap: true, style: { top: 0 } }),
        Spacer(),
        L('Updated: Last Glacial Maximum', { size: 9.5, opacity: 0.75 })),
      V({ align: 'leading', spacing: 10, style: { alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, padding: 14, background: '#fff' } },
        H({ spacing: 12, style: { alignSelf: 'stretch' } },
          V({ align: 'leading', spacing: 1 },
            T('Crossing status', { size: 10, color: P.white(0.4) }),
            T('Siberia ⇄ Alaska', { size: 17, weight: 'bold', color: '#000' })),
          Spacer(),
          H({ spacing: 6, style: { height: 32, padding: '0 14px', borderRadius: 6, background: P.rgb(0.1, 0.6, 0.3), color: '#fff' } },
            div({ width: 8, height: 8, borderRadius: 4, background: '#fff' }),
            L('OPEN', { size: 15, weight: heavy, style: down }))),
        V({ spacing: 0, style: { alignSelf: 'stretch', position: 'relative' } },
          bridgeRows.map((row, k) => {
            const alert = k >= 5;
            return H({ align: 'top', spacing: 10, style: { alignSelf: 'stretch', padding: '5px 8px', background: alert ? P.rgb(1, 0.95, 0.82) : k % 2 === 0 ? P.white(0.96) : '#fff', opacity: P.smooth(t, 0.12 + 0.09 * k, 0.2 + 0.09 * k) } },
              T(row[0], { size: 10.5, weight: semibold, color: P.white(0.3), style: { width: 84, flex: 'none' } }),
              T(row[1], { size: 10.5, weight: alert ? 590 : 'regular', color: alert ? P.rgb(0.7, 0.25, 0) : '#000', style: { flex: '0 1 auto' } }),
              Spacer());
          }),
          div({ position: 'absolute', inset: -0.5, border: '1px solid ' + P.white(0.85), pointerEvents: 'none' })),
        T('Next crossing after closure: 1728, by ship (V. Bering)', { size: 9.5, italic: true, color: P.white(0.45), opacity: P.smooth(t, 0.84, 0.92) }),
        Spacer()));
  };

  // ---- EntropyDoc
  const EntropyDoc = {
    // (One file, entropy.tex, all along: what's in it is rewritten, not what it's called.)
    boltzmann: { file: 'entropy.tex', author: 'Ludwig Boltzmann, 1877', source: '  S = k \\log W \\\\', formula: 'S = k log W',
      caption: 'Entropy counts the arrangements. It is carved on his gravestone in Vienna.' },
    shannon: { file: 'entropy.tex', author: 'Claude Shannon, 1948', source: '  H = -\\sum_i p_i \\log_2 p_i \\\\', formula: 'H = −Σ pᵢ log₂ pᵢ',
      caption: "Boltzmann's formula again, now measuring messages. The unit is the bit." },
    naming: 'Why “entropy”? Von Neumann told him to: the formula already had that name in physics, and “no one really knows what entropy really is, so in a debate you will always have the advantage.”',
    renamed: 0.88,
  };
  EntropyDoc.searchText = [EntropyDoc.shannon.file, EntropyDoc.shannon.author, EntropyDoc.shannon.source, EntropyDoc.shannon.formula, EntropyDoc.shannon.caption, EntropyDoc.naming, 'Recompile', '\\documentclass{article}', '\\begin{align*}'];
  const hashCache = new Map();
  /// EntropyDoc.hash: the 64-bit arithmetic exactly.
  const entropyHash = (a, b, c = 0) => {
    const key = a * 4096 * 8 + b * 8 + c;
    let v = hashCache.get(key);
    if (v === undefined) {
      const x = BigInt.asUintN(64, (BigInt(a) * 73856093n) ^ (BigInt(b) * 19349663n) ^ (BigInt(c) * 83492791n));
      v = mixer(x);
      if (hashCache.size > 20000) hashCache.clear();
      hashCache.set(key, v);
    }
    return v;
  };
  EntropyDoc.hash = entropyHash;
  const letters = Array.from('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ');
  const noisy = (t, old, neu, id) => {
    const rise = P.smooth(t, 0.06, 0.42), fall = P.smooth(t, 0.5, 0.9);
    const a = Array.from(old), b = Array.from(neu);
    const tick = Math.trunc(t * 40);
    let out = '';
    for (let j = 0; j < Math.max(a.length, b.length); j++) {
      const was = j < a.length ? a[j] : ' ', will = j < b.length ? b[j] : ' ';
      if (fall > 0 && entropyHash(id, j, 1) < fall * 1.02) { out += will; continue; }
      if (entropyHash(id, j, 2) < rise * 0.92 || (fall > 0 && was !== will)) {
        if (was === ' ' && will === ' ' && entropyHash(id, j, 3) < 0.6) out += ' ';
        else out += letters[Math.trunc(entropyHash(id + tick, j, 4) * letters.length)];
      } else out += was;
    }
    return out;
  };
  EntropyDoc.noisy = noisy;
  P.x.EntropyDoc = EntropyDoc;
  P.artifacts.entropyDoc = (a, t) => {
    const o = EntropyDoc.boltzmann, n = EntropyDoc.shannon;
    const head = ['\\documentclass{article}', '\\begin{document}', '\\begin{align*}'], tail = ['\\end{align*}', '\\end{document}'];
    const lines = head.map((s, k) => noisy(t, s, s, 10 + k)).concat([noisy(t, o.source, n.source, 20)], tail.map((s, k) => noisy(t, s, s, 30 + k)));
    const busy = t > 0.04 && t < 0.92;
    const half = a.size[0] / 2, inner = half - 28;
    const caption = noisy(t, o.caption, n.caption, 4), formula = noisy(t, o.formula, n.formula, 3);
    return V({ spacing: 0, style: smooth },
      H({ style: { alignSelf: 'stretch', padding: 10, background: P.Desk.gray(0.2), color: P.Desk.text() } },
        T(n.file, { size: 12, weight: semibold, nowrap: true, style: { top: 0 } }),
        Spacer(),
        H({ spacing: 6, style: { padding: '5px 10px', borderRadius: 6, background: P.rgb(0.2, 0.55, 0.3, busy ? 0.6 : 1), color: P.Desk.text() } },
          Sym('arrow.clockwise', { size: 12, weight: 'semibold', style: { transform: `rotate(${busy ? (t * 2880) % 360 : 0}deg)` } }),
          C('Recompile', { size: 12, weight: semibold, style: down }))),
      H({ spacing: 0, align: 'top', style: { alignSelf: 'stretch', flex: '1 1 0', minHeight: 0 } },
        div({ width: half, alignSelf: 'stretch', flex: 'none', padding: 10, overflow: 'hidden', background: P.rgb(0.12, 0.13, 0.17) },
          T(lines.join('\n'), { size: 11, design: 'monospaced', color: P.rgb(0.85, 0.9, 1), nowrap: true, style: { top: 0 } })),
        V({ spacing: 14, style: { width: half, alignSelf: 'stretch', flex: 'none', padding: '26px 14px 0', background: P.rgb(0.96, 0.94, 0.89) } },
          C(noisy(t, o.author, n.author, 2), { size: 11, design: 'serif', color: P.white(0.35) }),
          t >= 0.91 ? math('H = −Σ p_{i} log_{2} p_{i}', 24, '#000', 3.5)   // (the subscripts make the line 3.5 points taller)
           
            : T(formula, { size: 24, design: 'serif', italic: true, color: '#000', lineLimit: 1, style: { top: 0, flex: 'none', maxWidth: 'none', width: Math.min(inner, Math.ceil(P.textWidth(formula, 24, 'regular', 'serif', { italic: true }) - 0.5)) } }),
          T(caption, { size: 11, design: 'serif', color: P.white(0.4), style: { marginTop: 6, width: wrapWidth(caption, inner, 11, 'regular', 'serif', false, true) + slack, marginRight: -slack, flex: 'none', overflowWrap: 'anywhere' } }),
          Spacer(),
          div({ alignSelf: 'stretch', position: 'relative', paddingTop: 6, marginBottom: 10, opacity: P.smooth(t, 0.92, 0.97) },
            div({ position: 'absolute', left: 0, right: 0, top: 0, height: 0.5, background: P.white(0.75) }),
            T(EntropyDoc.naming, { size: 10, design: 'serif', italic: true, color: P.white(0.4), style: { top: 0 } })))));
  };

  // ---- MoonClaim
  const MoonClaim = {
    banner: 'If you or a loved one are a rocky planet injured by a head-on collision with a Mars-sized object, you may be entitled to a Moon from a class action settlement.',
    notice: 'Reminder Notice',
    records: 'Records show you are a class member and have not yet submitted a claim.',
    deadline: 'Submit your claim by the end of the Hadean.',
    button: 'Submit Your Claim',
    ids: 'Here is your Unique ID and PIN information to submit your claim:',
    id: 'PLANET-3',
    eligible: 'You may be eligible for a payment from a 1 Moon settlement in a class action lawsuit, Rocky Planets v. Theia, over a collision with a Mars-sized object that had been sharing your orbit. It hit about 4.5 billion years ago, at about 9 km a second.',
    who: 'Who Is Included in the Settlement Class?',
    included: 'The “Proto-Earth Settlement Class” consists of all rocky planets, still under construction, whose surface was melted to a magma ocean, part of whose mantle is now in orbit as a ring of debris, and whose day is now about 5 hours. Theia denies wrongdoing, and no longer exists.',
    received: 'Claim received',
    thanks: 'Thank you. No further action is needed. Your payment has been issued:',
    settlement: '1 Moon',
    terms: 'Assembled from the debris and delivered into orbit a few Earth radii away. Includes tides and a steadier tilt. It will drift off at 3.8 cm a year; this is not covered.',
  };
  MoonClaim.searchText = [MoonClaim.banner, MoonClaim.notice, MoonClaim.records, MoonClaim.deadline, MoonClaim.button, MoonClaim.ids, 'UniqueID', 'PIN', MoonClaim.id, MoonClaim.eligible, MoonClaim.who,
    MoonClaim.included, MoonClaim.received, MoonClaim.thanks, 'Payment', MoonClaim.settlement, MoonClaim.terms];
  P.x.MoonClaim = MoonClaim;
  /// When the claim is submitted (scenes.js has the cursor press the button then), as a share of the event.
  MoonClaim.submitAt = 0.6;
  // A class action settlement notice, as they come by e-mail: the banner, the reminder and its button, the ID and
  // (blacked out) PIN, the small print. Pressing the button turns the reminder into the payment: one Moon.
  P.artifacts.moonClaim = (a, t) => {
    const W = a.size[0];
    const ink = P.white(0.12), blue = P.rgb(0.1, 0.16, 0.84), link = P.rgb(0.08, 0.18, 0.7), yellow = P.rgb(0.98, 0.84, 0.16);
    const green = (o = 1) => P.rgb(0.1, 0.5, 0.2, o);
    const mid = (text, o = {}) => T(text, Object.assign({ size: 11, align: 'center' }, o, { style: Object.assign({ maxWidth: 330, textAlign: 'center' }, o.style) }));
    const crater = (d, x, y, o) => div({ position: 'absolute', left: 21 + x - d / 2, top: 21 + y - d / 2, width: d, height: d, borderRadius: '50%', background: P.white(0.5, o) });
    const at = MoonClaim.submitAt, pressed = t >= at - 0.02 && t < at, done = P.smooth(t, at, at + 0.06);
    const cell = (kid, o = {}) => div(Object.assign({ padding: '3px 8px', border: '1px solid ' + P.white(0.35), width: 66, flex: 'none', height: 21, boxSizing: 'border-box', display: 'flex', alignItems: 'center', justifyContent: 'center', marginLeft: -1, marginTop: -1 }, o), kid);
    // The reminder: what's asked for, the button, and what to fill in.
    const reminder = V({ spacing: 0, style: { position: 'absolute', left: 0, right: 0, top: 0, opacity: 1 - done, alignItems: 'center' } },
      mid(MoonClaim.notice, { weight: 'bold', underline: true, opacity: P.smooth(t, 0.06, 0.12) }),
      mid(MoonClaim.records, { weight: 'bold', opacity: P.smooth(t, 0.1, 0.16), style: { maxWidth: 300, marginTop: 9 } }),
      mid(MoonClaim.deadline, { size: 12, weight: 'bold', color: link, opacity: P.smooth(t, 0.16, 0.22), style: { marginTop: 7 } }),
      div({ marginTop: 10, padding: '8px 18px', borderRadius: 3, background: yellow, filter: pressed ? 'brightness(0.85)' : null, opacity: P.smooth(t, 0.2, 0.26), flex: 'none' }, T(MoonClaim.button, { size: 11.5, weight: 'bold', color: P.white(0.1), nowrap: true })),
      mid(MoonClaim.ids, { size: 10.5, opacity: P.smooth(t, 0.28, 0.34), style: { marginTop: 12, maxWidth: 400 } }),
      V({ spacing: 0, style: { marginTop: 8, opacity: P.smooth(t, 0.32, 0.38), flex: 'none' } },
        H({ spacing: 0 }, cell(T('UniqueID', { size: 9.5, weight: 'bold', nowrap: true })), cell(T('PIN', { size: 9.5, weight: 'bold', nowrap: true }))),
        H({ spacing: 0 }, cell(T(MoonClaim.id, { size: 9.5, digits: true, nowrap: true })), cell(div({ width: 40, height: 11, background: '#000', borderRadius: 2, transform: 'rotate(-2deg)' })))));
    // The payment.
    // (In the middle of the room it shares with the reminder, which is taller: at the top, it left a blank under it.)
    const payment = V({ spacing: 0, style: { position: 'absolute', left: 0, right: 0, top: '50%', transform: 'translateY(-50%)', opacity: done, alignItems: 'center' } },
      H({ spacing: 6 }, Sym('checkmark.circle.fill', { size: 15, color: green() }), T(MoonClaim.received, { size: 14, weight: 'bold', color: green(), nowrap: true })),
      mid(MoonClaim.thanks, { style: { marginTop: 8, maxWidth: 380 } }),
      H({ align: 'top', spacing: 12, style: { position: 'relative', padding: 10, marginTop: 12, width: 400, boxSizing: 'border-box', borderRadius: 7, background: P.rgb(0.93, 0.96, 0.93), flex: 'none',
        opacity: P.smooth(t, at + 0.1, at + 0.18), transform: `scale(${0.96 + 0.04 * P.smooth(t, at + 0.1, at + 0.18)})` } },
        div({ position: 'absolute', inset: -0.5, borderRadius: 7.5, border: '1px solid ' + green(0.5), pointerEvents: 'none' }),
        div({ position: 'relative', width: 42, height: 42, flex: 'none' },
          div({ position: 'absolute', inset: 0, borderRadius: '50%', background: `radial-gradient(circle 30px at 35% 30%, ${P.white(0.95)} ${100 / 30}%, ${P.white(0.6)} 100%)` }),
          crater(9, -6, -5, 0.5), crater(6, 8, 6, 0.5), crater(5, 3, -11, 0.4)),
        V({ align: 'leading', spacing: 2, style: { flex: '1 1 0', minWidth: 0 } },
          P.el('div', { class: 't', style: Object.assign(P.font(12, 'bold'), { whiteSpace: 'pre', position: 'relative', top: 0 }) }, 'Payment: ', P.el('span', { style: { color: green() } }, MoonClaim.settlement)),
          T(MoonClaim.terms, { size: 10.5, color: P.white(0.3) }))));
    return V({ align: 'leading', spacing: 0, style: Object.assign({ background: '#fff', color: ink, position: 'relative', overflow: 'hidden', alignItems: 'stretch' }, smooth) },
      div({ padding: '13px 30px', background: blue, flex: 'none', display: 'flex', justifyContent: 'center' },
        T(MoonClaim.banner, { size: 14.5, weight: 'bold', color: '#fff', align: 'center', style: { textAlign: 'center', maxWidth: 470 } })),
      div({ position: 'relative', height: 190, margin: '14px 0 0', flex: 'none' }, reminder, payment),
      div({ height: 1, margin: '0 24px', background: P.rgb(0.6, 0.7, 0.9), flex: 'none', opacity: P.smooth(t, 0.36, 0.42) }),
      V({ align: 'leading', spacing: 7, style: { padding: '10px 28px 0', opacity: P.smooth(t, 0.38, 0.46) } },
        T(MoonClaim.eligible, { size: 10.5 }),
        T(MoonClaim.who, { size: 12, weight: 'bold', color: link, align: 'center', style: { alignSelf: 'center', textAlign: 'center' } }),
        T(MoonClaim.included, { size: 10.5 })),
      Spacer());
  };

  // ---- Gatekeeper
  const Gatekeeper = {
    title: '“Life” can’t be opened because it is from an unidentified developer.',
    message: 'Nobody knows who made it, or how. Leading theories: RNA that copies itself; hot springs on the sea floor. The universe cannot check it for anything.',
    source: '“Earth” made this file from water, rock and energy, some time before 4.2 billion years ago.',
    buttons: ['Open Anyway', 'Move to Trash', 'Cancel'],
    opening: 'Opening “Life”…',
    clicked: 0.62,
  };
  Gatekeeper.searchText = [Gatekeeper.title, Gatekeeper.message, Gatekeeper.source, Gatekeeper.opening, 'It is copying itself.'].concat(Gatekeeper.buttons);
  P.x.Gatekeeper = Gatekeeper;
  const cellSpots = [];
  for (let k = 0; k < 260; k++) cellSpots.push([0.04 + 0.92 * setupNoise(k, 21), 0.08 + 0.84 * setupNoise(k, 22)]);
  P.artifacts.gatekeeper = (a, t) => {
    const open = t >= Gatekeeper.clicked;
    const W = a.size[0] - 36, Hh = a.size[1] - 24;
    const [tw, th] = P.symSize('exclamationmark.triangle.fill', 20);
    const icon = div({ position: 'relative', width: 58, height: 58, marginTop: 4, flex: 'none' },
      div({ position: 'absolute', inset: 0, borderRadius: 13, background: `linear-gradient(180deg, ${P.rgb(0.45, 0.85, 0.55)}, ${P.rgb(0.1, 0.55, 0.45)})`, display: 'flex', alignItems: 'center', justifyContent: 'center' },
        Sym('circle.hexagongrid.fill', { size: 30, color: '#fff', style: { position: 'relative', left: 0.5, top: 0.5 } })),
      div({ position: 'absolute', left: 58 - tw + 6, top: 58 - th + 4, opacity: open ? 0 : 1, filter: 'drop-shadow(0 1px 1px rgba(0,0,0,0.4))' },
        Sym('exclamationmark.triangle.fill', { size: 20, color: P.sys('yellow') })));
    const kids = [icon];
    if (open) {
      const n = Math.min(40, Math.trunc(((t - Gatekeeper.clicked) / (0.9 - Gatekeeper.clicked)) * 40));
      const ch = Math.max(1, Hh - 62 - 9 * 4 - lh(13) - lh(11) - 6 - lh(20));
      kids.push(
        C(Gatekeeper.opening, { size: 13, weight: 'bold', style: { top: 0 } }),
        C('It is copying itself.', { size: 11, color: P.Desk.text(0.75), style: { top: 0 } }),
        C(Math.pow(2, n).toLocaleString('en-US') + ' ' + (n === 0 ? 'copy' : 'copies'), { size: 20, weight: semibold, digits: true, style: { marginTop: 6 } }),
        P.Canvas(W, ch, (ctx, w, h) => {
          const cells = Math.min(260, Math.trunc(Math.pow(2, Math.min(n, 9))));
          ctx.fillStyle = P.rgb(0.2, 0.65, 0.45, 0.75);
          for (let k = 0; k < cells; k++) {
            ctx.beginPath(); ctx.ellipse(w * cellSpots[k][0], h * cellSpots[k][1], 3.5, 2.5, 0, 0, Math.PI * 2); ctx.fill();
          }
        }));
    } else {
      const accent = (o = 1) => P.sys('accent', o);
      // (Measured: the app's accent colour at 0.7 comes out with a little red in it.)
      const ac = P.data.systemColors[P.dark ? 'dark' : 'light'].accent, pressedAccent = P.rgb(Math.max(ac[0], 0.085), ac[1], ac[2], 0.7);
      kids.push(
        T(Gatekeeper.title, { size: 13, weight: 'bold', align: 'center', style: { top: 0 } }),
        T(Gatekeeper.message, { size: 11, align: 'center', color: P.Desk.text(0.8), style: { top: 0 } }),
        T(Gatekeeper.source, { size: 10, align: 'center', color: P.Desk.text(0.55) }),
        Spacer(2),
        V({ spacing: 6, style: { alignSelf: 'stretch' } }, Gatekeeper.buttons.map((b, k) => {
          const pressed = k === 0 && t > Gatekeeper.clicked - 0.06;
          return H({ style: { alignSelf: 'stretch', height: 25, justifyContent: 'center', borderRadius: 6, background: k === 2 ? accent() : pressed ? pressedAccent : P.Desk.text(0.14) } },
            C(b, { size: 12, weight: k === 2 ? semibold : 'regular', color: pressed || k === 2 ? '#fff' : P.Desk.text(), style: down }));
        })));
    }
    return V({ spacing: 9, style: Object.assign({ padding: '12px 18px', background: P.Desk.gray(0.14), color: P.Desk.text(), justifyContent: 'center' /* (on the desk it doesn't quite fit: it sticks out equally above and below) */ }, smooth) }, kids);
  };
})();
