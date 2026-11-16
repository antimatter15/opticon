// CosmicParodyApps3.swift: a spreadsheet, a work anniversary, an air-quality alert, a step counter, a flight
// tracker, a relatives match, a slides app, a subscription offer, a database console, a closed place, a
// streaming service, a tool catalogue, a creature-collecting game (and its transfers), scareware, a lecture,
// a payments feed. (GlyphKeyboard isn't used any more.)
(function () {
  const P = window.P, { V, H, Spacer, div, smooth } = P;
  const ink = P.white(0.1), faint = P.white(0.45);
  // The system font's named weights aren't at the round CSS numbers: measured against AppKit, .medium is 510,
  // .semibold 590, .heavy 860 and .black 1000 on WebKit's weight axis (ui.js has 500, 600, 800, 900).
  const exact = { medium: 510, semibold: 590, heavy: 860, black: 1000 };
  const wt = (w) => exact[w] || P.weight(w);
  // P.T draws every text half a point above where CSS would put it; in the app's pictures text of these sizes sits
  // where CSS puts it (it depends on how the font's ascent rounds at each size). Read off the pictures.
  const lineWidths = new Map();
  const lower = new Set([8.5, 9, 11, 12, 12.5, 13, 15]);
  const T = (text, o = {}) => {
    if (exact[o.weight]) o = Object.assign({}, o, { weight: exact[o.weight] });
    if (lower.has(o.size === undefined ? 13 : o.size) && !(o.style && o.style.top !== undefined)) o = Object.assign({}, o, { style: Object.assign({ top: 0 }, o.style) });
    // A single line is as wide as SwiftUI makes it: its width rounded up to whole pixels (which adds up along a row).
    if (o.nowrap && typeof text === 'string' && text && !(o.style && (o.style.width !== undefined || o.style.flex))) {
      const key = text + '|' + o.size + '|' + o.weight + '|' + o.design + '|' + !!o.italic + '|' + (o.tracking || 0) + '|' + !!o.digits;
      let w = lineWidths.get(key);
      if (w === undefined) { w = Math.ceil(P.textWidth(text, o.size, o.weight, o.design, o) * 2 - 0.01) / 2; lineWidths.set(key, w); }
      o = Object.assign({}, o, { style: Object.assign({ width: w, flex: 'none' }, o.style) });
    }
    return P.T(text, o);
  };

  // SwiftUI lays a symbol out in a box of whole pixels (its size rounded up to the half point), the drawing centred in
  // it. (`wider`: a few come out half a point wider still in the app's pictures.)
  const Sym = (name, o = {}) => {
    const node = P.Sym(name, o), w = parseFloat(node.style.width), h = parseFloat(node.style.height);
    if (!(w > 0)) return node;
    const size = `${w}px ${h}px`;
    return P.style(node, { width: Math.ceil(w * 2 - 1e-6) / 2 + (o.wider || 0), height: Math.ceil(h * 2 - 1e-6) / 2, webkitMaskSize: size, maskSize: size, webkitMaskPosition: 'center', maskPosition: 'center' });
  };

  // ---- private helpers
  /// .frame(width:height:alignment:) around one thing: a box that centres (or aligns) what's in it.
  const fr = (style, ...kids) => div(Object.assign({ display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, style), ...kids);
  /// .overlay(Shape().stroke(color, lineWidth: w)): centred on the edge of the (position: relative) box it's put in,
  /// with the antialiasing SwiftUI gives a line that doesn't land on whole pixels (at 2 pixels per point).
  const stroke = (color, w = 1, radius = 0, alpha = 1) => {
    if (!(w > 0)) return null;
    const ring = (half, a) => div({ position: 'absolute', inset: -half, border: `${half * 2}px solid ${color}`, borderRadius: radius ? radius + half : 0, opacity: a, pointerEvents: 'none' });
    const whole = Math.floor(w + 1e-9) / 2, part = (w / 2 - whole) / 0.5;
    const out = [];
    if (part > 0.01) out.push(ring(whole + 0.5, alpha * part));
    if (whole > 0) out.push(ring(whole, alpha));
    return out;
  };
  /// Text + Text: one piece of a text with its own font and colour.
  const span = (text, o = {}) => P.el('span', { style: { fontSize: o.size, fontWeight: o.weight ? wt(o.weight) : null, color: o.color, fontFamily: o.design ? P.family(o.design) : null } }, text);
  /// Label(title, systemImage:): the symbol, then the title.
  const Label = (text, symbol, o = {}) => H({ spacing: o.spacing === undefined ? 8 : o.spacing, style: Object.assign({ color: o.color }, o.style) }, Sym(symbol, { size: o.size, weight: o.weight, style: o.symStyle }), T(text, { size: o.size, weight: o.weight, nowrap: true }));
  // (A mid grey that shows on a white page and a dark one alike: these pages keep their own colours whatever the appearance.)
  const Divider = () => div({ height: 1, alignSelf: 'stretch', flex: 'none', background: 'rgba(128, 128, 128, 0.25)' });
  /// A SwiftUI Text is as wide as its longest line once wrapped (CSS gives a wrapped block all the width there is):
  /// the width `text` takes when it has `max` points to wrap in. Measured on the page once, then remembered.
  const widths = new Map();
  const wrapWidth = (text, o, max) => {
    const key = text + '|' + JSON.stringify(o) + '|' + max;
    let w = widths.get(key);
    if (w === undefined) {
      const node = T(text, o);
      P.style(node, { position: 'absolute', left: -99999, top: 0, width: max, visibility: 'hidden' });
      document.body.appendChild(node);
      const range = document.createRange(); range.selectNodeContents(node);
      let a = Infinity, b = -Infinity;
      for (const r of range.getClientRects()) { if (r.width > 0) { a = Math.min(a, r.left); b = Math.max(b, r.right); } }
      node.remove();
      w = b > a ? Math.min(max, Math.ceil((b - a) * 2 - 0.01) / 2) : max;
      widths.set(key, w);
    }
    return w;
  };
  /// Text at a size that isn't a whole or half point (sizes worked out from a width): SwiftUI gives its lines the
  /// height of the half point below (P.lineHeight rounds to the nearest).
  const lhf = (size) => P.lineHeight(Math.floor(size * 2 + 1e-6) / 2);
  const TF = (text, o) => T(text, Object.assign({}, o, { style: Object.assign({ lineHeight: lhf(o.size) + 'px' }, o.style) }));
  /// SwiftUI doesn't leave one word alone on the second line of a two-line text: it brings the word before it down
  /// too, unless the lone word is a long one. `text` with that line break written in, when it has `max` points to wrap
  /// in. (Read off the app's pictures: every two-line text there does it, bar one whose last word fills 43% of the
  /// line; the widest that was moved fills 27%. A longer paragraph that ends in a lone word keeps it.)
  const breaks = new Map();
  const noOrphan = (text, o, max) => {
    const key = text + '|' + JSON.stringify(o) + '|' + max;
    let out = breaks.get(key);
    if (out === undefined) {
      const width = (s) => P.textWidth(s, o.size, wt(o.weight), o.design, o);
      const words = text.split(' '), lines = [[]];
      for (const word of words) {
        const line = lines[lines.length - 1];
        if (line.length && width(line.concat(word).join(' ')) > max) lines.push([word]); else line.push(word);
      }
      out = text;
      if (lines.length === 2 && lines[1].length === 1 && lines[0].length > 1 && width(lines[1][0]) < 0.35 * max) out = lines[0].slice(0, -1).join(' ') + '\n' + lines[0][lines[0].length - 1] + ' ' + lines[1][0];
      breaks.set(key, out);
    }
    return out;
  };
  /// .lineLimit(2): `text` cut to two lines of `max` points, ending "…" where SwiftUI ends it (straight after the last
  /// character that fits; WebKit's own line clamp keeps a space before the dots).
  const clamp2 = (text, o, max) => {
    const key = '2|' + text + '|' + JSON.stringify(o) + '|' + max;
    let out = breaks.get(key);
    if (out === undefined) {
      const width = (s) => P.textWidth(s, o.size, wt(o.weight), o.design, o);
      out = text;
      if (!text.includes('\n')) {
        const words = text.split(' ');
        let n = 1;
        while (n < words.length && width(words.slice(0, n + 1).join(' ')) <= max) n++;
        const rest = words.slice(n).join(' ');
        if (width(rest) > max) {
          let k = rest.length;
          while (k > 0 && width(rest.slice(0, k).trimEnd() + '…') > max) k--;
          out = words.slice(0, n).join(' ') + '\n' + rest.slice(0, k).trimEnd() + '…';
        }
      }
      breaks.set(key, out);
    }
    return out;
  };
  /// A Text that wraps within `max` points and is then only as wide as its longest line.
  // (SwiftUI also doesn't leave a single word alone on the last line of a short text: where the app's picture shows
  // that, the line break is written into the string here.)
  const TW = (text, o, max) => T(text, Object.assign({}, o, { style: Object.assign({ width: wrapWidth(text, o, max), flex: 'none' }, o.style) }));
  /// The colours of a SwiftUI gradient. SwiftUI mixes neighbouring colours perceptually (in Oklab), and their
  /// opacities separately; CSS mixes in sRGB, premultiplied. So each span is spelled out in small steps.
  /// colors: [r, g, b, a?] each (0…1), evenly spaced; returns a list of CSS stops ("rgba(…) 12.5%").
  const toLin = (v) => (v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)), toS = (v) => (v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(Math.max(v, 0), 1 / 2.4) - 0.055);
  const oklab = (c) => {
    const r = toLin(c[0]), g = toLin(c[1]), b = toLin(c[2]);
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b), m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b), s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
  };
  const unoklab = (L) => {
    const l = (L[0] + 0.3963377774 * L[1] + 0.2158037573 * L[2]) ** 3, m = (L[0] - 0.1055613458 * L[1] - 0.0638541728 * L[2]) ** 3, s = (L[0] - 0.0894841775 * L[1] - 1.291485548 * L[2]) ** 3;
    return [toS(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s), toS(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s), toS(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s)];
  };
  const stopCache = new Map();
  const stops = (colors, from = 0, to = 100, unit = '%') => {
    const key = JSON.stringify([colors, from, to, unit]);
    let out = stopCache.get(key);
    if (!out) {
      const labs = colors.map(oklab), parts = [], n = 12, spans = colors.length - 1;
      for (let i = 0; i < spans; i++) for (let k = i === 0 ? 0 : 1; k <= n; k++) {
        const u = k / n, c = unoklab([0, 1, 2].map((j) => P.mix(labs[i][j], labs[i + 1][j], u)));
        const a0 = colors[i][3] === undefined ? 1 : colors[i][3], a1 = colors[i + 1][3] === undefined ? 1 : colors[i + 1][3];
        parts.push(`${P.rgb(c[0], c[1], c[2], P.mix(a0, a1, u))} ${+(from + ((to - from) * (i + u)) / spans).toFixed(3)}${unit}`);
      }
      out = parts.join(', '); stopCache.set(key, out);
    }
    return out;
  };
  /// LinearGradient(colors:startPoint:endPoint:) as a CSS background ('180deg' is top to bottom, '90deg' leading to trailing).
  const linear = (angle, ...colors) => `linear-gradient(${angle}, ${stops(colors)})`;
  const sysRGB = (name, a = 1) => P.data.systemColors[P.dark ? 'dark' : 'light']['swiftui' + name[0].toUpperCase() + name.slice(1)].slice(0, 3).concat(a);
  const grouped = (n) => n.toLocaleString('en-US');
  const photo = (key, style, o) => P.Img(key, Object.assign({ style: Object.assign({ flex: 'none' }, style) }, o));

  // ---- SheetApp
  const Sheet = { green: P.rgb(0.13, 0.55, 0.3), signs: ['𒊺', '𒇻', '𒁉', '𒍑', '𒆳'], widths: [162, 76, 76, 76, 160] };   // (with the row numbers' 30, the sheet's whole width: the grid reaches the window's edge)
  P.artifacts.ledger = (a, t) => {
    const rows = a.args[1];
    const cell = (s, col, o = {}) => div({ position: 'relative', display: 'flex', alignItems: 'center', justifyContent: o.right ? 'flex-end' : 'flex-start', flex: 'none', width: Sheet.widths[col], height: 21, padding: '0 5px', background: o.fill || '#fff' },
      T(s, { size: 11.5, weight: o.bold ? 'semibold' : 'regular', digits: true, color: ink, lineLimit: 1 }), stroke(P.white(0.85), 0.5), o.selected ? stroke(Sheet.green, 2) : null);
    const head = (s, width, on) => fr({ position: 'relative', width, height: 19, background: on ? P.rgb(0.86, 0.93, 0.88) : P.white(0.94) }, T(s, { size: 10, color: on ? Sheet.green : faint, nowrap: true }), stroke(P.white(0.82), 0.5));
    const shown = Math.floor(rows.length * smooth(t, 0.1, 0.7) + 0.5);
    const done = t > 0.78;
    const sel = done ? rows.length + 2 : Math.min(shown + 1, rows.length + 1);
    const formula = done ? `=COUNTA(A2:A${rows.length + 1}) & " items · 0 stories"` : shown > 0 ? rows[Math.min(shown, rows.length) - 1][0] : 'Item';
    const body = [];
    for (let k = 0; k < rows.length + 3; k++) {
      const filled = k < shown;
      let parts = [];
      if (k < rows.length) { const s = rows[k][1], i = s.indexOf(' '); parts = i < 0 ? [s] : [s.slice(0, i), s.slice(i + 1)]; }
      let cells;
      if (k < rows.length) cells = [cell(filled ? rows[k][0] : '', 0, { selected: sel === k + 2 }), cell(filled ? parts[0] : '', 1, { right: true }), cell(filled ? (parts.length > 1 ? parts[1] : 'head') : '', 2), cell(filled ? Sheet.signs[k % 5] : '', 3), cell(filled ? 'Kushim' : '', 4)];
      else if (k === rows.length && done) cells = [cell(`${rows.length} items · 0 stories`, 0, { bold: true, selected: true }), cell('', 1), cell('', 2), cell('', 3), cell('', 4)];
      else cells = [0, 1, 2, 3, 4].map((c) => cell('', c));
      body.push(H({ spacing: 0 }, head(String(k + 2), 30, sel === k + 2), cells));
    }
    return V({ spacing: 0, style: { background: '#fff', alignItems: 'stretch' } },
      H({ spacing: 14, style: { padding: '0 10px', height: 30, background: P.white(0.96), position: 'relative' } },
        ['arrow.uturn.backward', 'arrow.uturn.forward', 'paintbrush', 'bold', 'italic', 'underline', 'text.alignleft', 'dollarsign', 'percent', 'sum', 'chart.bar', 'line.3.horizontal.decrease'].map((s) => Sym(s, { size: 11, color: P.white(0.3), wider: /uturn|italic/.test(s) ? 0.5 : 0, style: { position: 'relative', top: 0.5 } })),
        Spacer(),
        fr({ height: 20, padding: '0 10px', borderRadius: 4, background: Sheet.green }, T('Share', { size: 10.5, weight: 'medium', color: '#fff', nowrap: true }))),
      H({ spacing: 0, style: { height: 22, background: '#fff', position: 'relative' } },
        fr({ width: 46, height: 22, position: 'relative' }, T('A' + sel, { size: 10.5, color: ink, nowrap: true, style: { top: 0 } }), stroke(P.white(0.82), 0.5)),
        fr({ width: 26 }, T('fx', { size: 11, design: 'serif', italic: true, color: faint, nowrap: true, style: { top: 0 } })),
        T(formula, { size: 11, color: ink, lineLimit: 1, style: { top: 0 } }),
        Spacer(),
        stroke(P.white(0.82), 0.5)),
      V({ spacing: 0, align: 'leading' },
        H({ spacing: 0 }, head('', 30), [0, 1, 2, 3, 4].map((k) => head('ABCDE'[k], Sheet.widths[k], k === 0))),
        H({ spacing: 0 }, head('1', 30, sel === 1), ['Item', 'Amount', 'Unit', 'Sign', 'Received by'].map((s, k) => cell(s, k, { bold: true, selected: sel === 1 && k === 0, fill: P.rgb(0.9, 0.95, 0.91) }))),
        body),
      Spacer(),
      H({ spacing: 0, style: { height: 22, background: P.white(0.93), position: 'relative' } },
        fr({ width: 30 }, Sym('plus', { size: 10, color: faint })),
        ['Temple of Inanna', 'Rations', 'Owed'].map((s, k) => fr({ height: 22, padding: '0 12px', background: k === 0 ? '#fff' : null }, T(s, { size: 10.5, weight: k === 0 ? 'semibold' : 'regular', color: k === 0 ? Sheet.green : faint, nowrap: true }))),
        Spacer(),
        div({ paddingRight: 10, flex: 'none' }, T('Kushim: perhaps the first name ever written', { size: 9.5, color: faint, nowrap: true, opacity: smooth(t, 0.8, 0.92) }))));
  };

  // ---- WorkAnniversary
  P.artifacts.workAnniversary = (a, t) => {
    const blue = P.rgb(0.04, 0.4, 0.76);
    const likes = Math.floor(3480 * smooth(t, 0.3, 0.9));
    const comment = (who, text) => V({ align: 'leading', spacing: 1, style: { padding: 7, alignSelf: 'stretch', borderRadius: 6, background: P.white(0.95) } },
      T(who, { size: 10.5, weight: 'semibold', color: ink }), T(text, { size: 10.5, color: ink }));
    const second = comment('Eukaryote (recruiter)', 'Love this. Would you be open to moving inside one of our cells? Remote-friendly.');
    second.style.opacity = smooth(t, 0.6, 0.68);
    // The page is as wide as its window and no taller: the picture is cropped to the room it has (as wide as the text,
    // 124 tall). At its whole 150 it made the page wider than the window, leaving margins of 5 points instead of 14, and,
    // with both comments, taller, cutting off the top of the header and the bottom of the last comment.
    const wide = a.size[0], tall = 124;
    return div({ position: 'relative', overflow: 'hidden' }, V({ align: 'leading', spacing: 0, style: { position: 'absolute', top: 0, bottom: 0, left: Math.round(a.size[0] - wide) / 2, width: wide, justifyContent: 'flex-start', background: P.rgb(0.95, 0.94, 0.92) } },
      H({ spacing: 8, style: { padding: '0 14px', height: 34, background: '#fff', alignSelf: 'stretch' } },
        H({ spacing: 2 }, T('linked', { size: 15, weight: 'heavy', color: ink, nowrap: true }),
          fr({ height: 18, padding: '0 3px', borderRadius: 3, background: blue }, T('before', { size: 13, weight: 'heavy', color: '#fff', nowrap: true }))),
        Spacer(),
        ['house.fill', 'person.2.fill', 'briefcase.fill', 'bell.fill'].map((s) => Sym(s, { size: 12, color: faint, wider: /person|briefcase/.test(s) ? -0.5 : 0 }))),
      V({ align: 'leading', spacing: 10, style: { padding: 14, background: '#fff', marginTop: 8, alignSelf: 'stretch' } },
        H({ spacing: 9 },
          fr({ width: 38, height: 38, borderRadius: 19, background: P.rgb(0.2, 0.55, 0.5) }, Sym('circle.hexagongrid.fill', { color: '#fff' })),
          V({ align: 'leading', spacing: 1 }, T('Cyanobacteria', { size: 12.5, weight: 'semibold', color: ink }), T('Photosynthesis at Shark Bay · 3.48 billion years · Open to nothing', { size: 9.5, color: faint }))),
        T('Celebrating 3.48 billion years in the same role. Same mat, same shallow water, same job: sunlight in, sugar out, one thin layer of rock a year. Never promoted. Never needed to be. 🪨', { size: 11.5, color: ink, lineSpacing: 2 }),
        div({ position: 'relative', alignSelf: 'stretch', height: tall, borderRadius: 6, overflow: 'hidden', flex: 'none' },
          photo('stromatolites', { width: '100%', height: tall }),
          fr({ position: 'absolute', left: 8, bottom: 8, height: 24, padding: '0 9px', borderRadius: 12, background: blue }, T('🎉  Work anniversary', { size: 11, weight: 'bold', color: '#fff', nowrap: true }))),
        T(`👏 ${grouped(likes)}  ·  ${t > 0.6 ? 2 : 1} comment${t > 0.6 ? 's' : ''}`, { size: 10, color: faint }),
        Divider(),
        comment('Archaea', 'Congrats! Still no nucleus?'),
        t > 0.6 ? second : null),
      Spacer()));
  };

  // ---- AirQuality
  // One window from the Great Oxidation to the Carboniferous (Scenes.air in scenes.js keeps it open): its reading follows
  // the time on the screen (`a.ago`, years ago), and what it says, the age it's in.
  /// Oxygen in the air, % (today 21), by millions of years ago: a rough line through the estimates, with the Boring
  /// Billion's wobbles (it's poorly known; flat, the window would stop moving for a whole chapter).
  const OXYGEN = [[2500, 0], [2430, 0], [2400, 2], [2300, 2.4], [2200, 3.1], [2050, 1.7], [1900, 1.3], [1750, 0.9], [1500, 1.4],
    [1300, 1], [1100, 1.6], [1000, 1.2], [800, 1.9], [717, 3.5], [635, 9], [575, 12], [539, 13], [500, 14], [445, 15.5], [420, 17],
    [375, 19.5], [358, 21], [350, 29], [336, 35], [0, 35]];
  const oxygenAt = (ago) => {
    const m = ago / 1e6;
    if (m >= OXYGEN[0][0]) return OXYGEN[0][1];
    for (let k = 1; k < OXYGEN.length; k++) {
      const [m1, o1] = OXYGEN[k], [m0, o0] = OXYGEN[k - 1];
      if (m >= m1) return o0 + (o1 - o0) * ((m0 - m) / (m0 - m1));
    }
    return OXYGEN[OXYGEN.length - 1][1];
  };
  /// What the window says in each age: [from (years ago, inclusive), level, its colour, line, panels, alert].
  /// (The ages start where the history's events do: the first eukaryotes, the first animals, the Cambrian, the coal forests.)
  const AIR_AGES = [
    [Infinity, null, null, 'Primary pollutant: O₂, a waste gas from cyanobacteria. It is corrosive and poisons most existing life. Sensitive groups (all anaerobes) should move to mud, deep water, or somebody\'s gut.',
      [['METHANE', 'Falling', 'arrow.down.right', 'bold', 'Oxygen destroys it. It was keeping Earth warm'],
        ['OZONE', 'New', 'arrow.up.right', 'bold', 'A sunscreen layer starts to form'],
        ['FORECAST', 'Ice', 'snowflake', 'bold', 'Less methane: a global freeze follows']],
      'Also: the iron dissolved in the oceans is rusting out and settling as red bands. Forecast: this continues for 200 million years.'],
    [1.9e9, 'Unhealthy for anaerobes', 'orange',   // (as the Great Oxidation left it: Unhealthy)
      'Stuck at a few percent of today\'s, and it will be for a billion years. The deep ocean has none at all and smells of rotten eggs. Complex cells cope; nothing bigger has tried.',
      [['METHANE', 'Low', 'arrow.down.right', 'bold', 'Mostly gone since the Great Oxidation'],
        ['OZONE', 'Thin', 'sun.max.fill', 'medium', 'Takes the edge off the Sun'],
        ['FORECAST', 'Same', 'arrow.left.and.right', 'regular', 'No change expected for ages']],
      'Also: the new complex cells breathe it, with mitochondria. Forecast: little happens until about 800 million years ago.'],
    [0.8e9, 'Moderate, and rising', [0.75, 0.6, 0.1, 0.75], 'Oxygen is climbing again, and some of it is reaching the deep sea. For the first time there is enough to run something with muscles.',
      [['OXYGEN', 'Rising', 'arrow.up.right', 'bold', 'Several times the Boring Billion\'s'],
        ['ICE', 'Twice', 'snowflake', 'bold', 'Two Snowball Earths, then a thaw'],
        ['OCEANS', 'Breathable', 'drop.fill', 'regular', 'Even the deep sea gets some']],
      'Forecast: an explosion of animal life, about 539 million years ago.'],
    [538.8e6, 'Good for animals', [0.15, 0.55, 0.3, 0.75], 'Close to today\'s. Big, busy animals breathe easily, and the ozone layer is thick enough to make the land safe to live on.',
      [['OZONE', 'Thick', 'sun.max.fill', 'medium', 'The land is safe from ultraviolet'],
        ['LAND', 'Green', 'leaf.fill', 'semibold', 'Plants, then forests, come ashore'],
        ['FORECAST', 'Rising', 'arrow.up.right', 'bold', 'The forests are on their way']],
      'Forecast: nothing can rot wood yet. Expect the forests to pile up, and oxygen to go off the scale.'],
    [358e6, 'Off the scale', [0.8, 0.3, 0.1, 0.8], 'Coal swamp, Pangaea. Higher than at any time since, and far above today\'s 21%. Good day to be an arthropod.',
      [['FIRE', 'Extreme', 'flame.fill', 'semibold', 'Even wet wood burns'],
        ['INSECTS', 'Huge', 'ant.fill', 'regular', 'Griffinflies 70 cm across'],
        ['TREES', 'Not rotting', 'tree.fill', 'regular', 'Nothing can digest wood yet']],
      'Also: millipedes 2.5 m long. Pollen: none. Flowers are 200 million years away.'],
  ];
  P.x.AirQuality = { oxygenAt, ages: AIR_AGES };
  P.artifacts.airQuality = (a, t) => {
    // (Every text here sits where CSS puts it, half a point under P.T's place: read off the app's picture.)
    const U = (text, o) => T(text, Object.assign({}, o, { style: Object.assign({ top: 0 }, o.style) }));
    // (Drawn on its own, as in artifact.html, it plays the Great Oxidation over `t`.)
    const ago = a.ago !== undefined ? a.ago : 2.43e9 - 0.03e9 * smooth(t, 0.1, 0.85);
    const oxygen = oxygenAt(ago);
    const age = AIR_AGES.filter((x) => ago <= x[0] || x[0] === Infinity).pop();
    const [, label, colour, line, panels, alertText] = age;
    // In the Great Oxidation the level is for the life there was (anaerobes): it goes from Good to Hazardous by 2%.
    const level = label ? [label, typeof colour === 'string' ? sysRGB(colour, 0.75) : colour] : oxygen < 0.5 ? ['Good', sysRGB('green', 0.75)] : oxygen < 1 ? ['Moderate', sysRGB('yellow', 0.75)] : oxygen < 1.5 ? ['Unhealthy', sysRGB('orange', 0.75)] : ['Hazardous', [0.6, 0.1, 0.35, 0.75]];
    const W = 360 - 36;
    // The bar is the oxygen itself, from none to the Carboniferous's 35% (square-rooted: the first 2% get a fair share).
    const along = Math.sqrt(Math.min(1, oxygen / 35)), today = Math.sqrt(21 / 35);
    // (Things fade in only the first time it opens; after that it's open, and they're there.)
    const first = a.ago === undefined || a.opening;
    return V({ align: 'leading', spacing: 10, style: { padding: 18, background: linear('180deg', [0.25, 0.4, 0.55], level[1]) } },
      T('AIR QUALITY · EARTH', { size: 10, weight: 'semibold', color: P.white(1, 0.7) }),
      H({ align: 'firstTextBaseline', spacing: 8, style: { paddingTop: 0.5, marginBottom: -0.5 } },   // (where the app puts a 44 pt line)
        U(oxygen.toFixed(2) + '%', { size: 44, weight: 'light', digits: true, color: '#fff', nowrap: true }),
        U('oxygen', { size: 15, color: P.white(1, 0.8), nowrap: true })),
      U(level[0] + (label || oxygen < 0.5 ? '' : ' for nearly everything alive'), { size: 15, weight: 'semibold', color: '#fff' }),
      div({ position: 'relative', height: 12, alignSelf: 'stretch', flex: 'none' },
        div({ position: 'absolute', left: 0, right: 0, top: 3, height: 6, borderRadius: 3, background: linear('90deg', [0.35, 0.45, 0.6], sysRGB('blue'), sysRGB('green'), sysRGB('yellow'), sysRGB('red')) }),
        // (Today's level, for comparison.)
        div({ position: 'absolute', left: (W - 2) * today, top: 0, width: 2, height: 12, borderRadius: 1, background: P.white(1, 0.55) }),
        div({ position: 'absolute', left: (W - 12) * along, top: 0, width: 12, height: 12, borderRadius: 6, background: '#fff' }, stroke(P.rgb(0, 0, 0, 0.3), 1, 6))),
      U(line, { size: 11, color: P.white(1, 0.85), lineSpacing: 2 }),
      H({ spacing: 7, style: { alignSelf: 'stretch' } },
        panels.map((gas, k) => V({ align: 'leading', spacing: 2, style: { padding: 8, flex: 'none', width: Math.round(((k + 1) * (W + 7)) / 3 * 2) / 2 - Math.round((k * (W + 7)) / 3 * 2) / 2 - 7, minWidth: 0, minHeight: 64, justifyContent: 'flex-start', borderRadius: 9, background: P.white(1, 0.14), opacity: first ? smooth(t, 0.3 + 0.1 * k, 0.4 + 0.1 * k) : 1 } },
          U(gas[0], { size: 9, weight: 'semibold', color: P.white(1, 0.7) }),
          H({ spacing: 3 }, U(gas[1], { size: 14, weight: 'semibold', color: '#fff', nowrap: true }), Sym(gas[2], { size: 9, weight: gas[3], color: P.white(1, 0.8) })),
          U(gas[4], { size: 8.5, color: P.white(1, 0.8), lineLimit: 2 })))),
      Spacer(),
      H({ spacing: 6, style: { padding: 9, borderRadius: 8, background: P.rgb(0, 0, 0, 0.25), opacity: first ? smooth(t, 0.6, 0.72) : 1 } },
        Sym('exclamationmark.triangle.fill', { color: P.sys('yellow'), wider: 0.5 }),
        TW(alertText, { size: 10.5, color: '#fff' }, W - 18 - 6 - P.symSize('exclamationmark.triangle.fill')[0])));
  };

  // ---- StepCounter
  P.artifacts.stepCounter = (a, t) => {
    const steps = Math.floor(4 * smooth(t, 0.15, 0.75) + 0.3);
    // (The stack's parts are 10 apart, not 12: at 12 the record's second line had 2 points too few for its two lines
    // on the desk, and was cut short with an ellipsis.)
    return V({ spacing: 10, style: { padding: 18, background: '#000' } },
      H({ style: { alignSelf: 'stretch' } }, T('Activity', { size: 19, weight: 'bold', color: '#fff' }), Spacer(), T('Tiktaalik · 375 Ma', { size: 10.5, color: P.white(1, 0.5) })),
      fr({ width: 150, height: 150, position: 'relative' },
        P.Canvas(170, 170, (c) => {
          c.lineWidth = 16;
          c.strokeStyle = P.sys('red', 0.2); c.beginPath(); c.arc(85, 85, 75, 0, Math.PI * 2); c.stroke();
          c.strokeStyle = P.rgb(1, 0.2, 0.35); c.lineCap = 'round'; c.beginPath();
          c.arc(85, 85, 75, -Math.PI / 2, -Math.PI / 2 + ((steps / 4) * 0.04 + 0.002) * Math.PI * 2); c.stroke();
        }, { position: 'absolute', left: -10, top: -10 }),
        V({ spacing: 0, style: { position: 'relative' } },
          T(String(steps), { size: 54, weight: 'bold', design: 'rounded', color: '#fff', nowrap: true, style: { top: 0 } }),
          T('STEPS', { size: 11, weight: 'semibold', color: P.white(1, 0.6), nowrap: true }))),
      T('Goal: 10,000', { size: 11, color: P.white(1, 0.5) }),
      steps >= 4 ? H({ spacing: 8, style: { padding: 10, alignSelf: 'stretch', borderRadius: 10, background: P.white(1, 0.1) } },
        Sym('trophy.fill', { color: P.sys('yellow'), wider: -0.5 }),
        V({ align: 'leading', spacing: 1, style: { flex: '1 1 0', minWidth: 0 } },
          T('New record: most steps by a vertebrate', { size: 11.5, weight: 'semibold', color: '#fff' }),
          T('Previous record: 0. Achieved with fins, wrists, a neck and lungs.', { size: 10, color: P.white(1, 0.65) }))) : null,
      Spacer());
  };

  // ---- RelativeMatch
  P.artifacts.relativeMatch = (a, t) => {
    const purple = P.rgb(0.45, 0.25, 0.6);
    const row = (name, relation, note, pct, picture, symbol) => H({ spacing: 10, style: { padding: 10, borderRadius: 8, background: '#fff', alignSelf: 'stretch' } },
      picture ? photo(picture, { width: 42, height: 42, borderRadius: 21 }) : fr({ width: 42, height: 42, borderRadius: 21, background: P.white(0.85) }, Sym(symbol, { color: faint })),
      V({ align: 'leading', spacing: 1 }, T(name, { size: 12.5, weight: 'semibold', color: ink }), T(relation, { size: 10.5, color: purple }), T(note, { size: 9.5, color: faint })),
      Spacer(),
      V({ align: 'trailing', spacing: 3 },
        div({ width: 70, height: 5, borderRadius: 2.5, background: P.white(0.88), flex: 'none', position: 'relative' }, div({ position: 'absolute', left: 0, top: 0, height: 5, width: 70 * pct, borderRadius: Math.min(2.5, 35 * pct), background: P.rgb(0.55, 0.3, 0.7) })),
        T(pct > 0 ? 'same branch' : 'no match', { size: 9, color: faint })));
    const second = t > 0.55 ? row('Every dinosaur', 'Not your family. Common mistake', 'Split from your line 20 million years before this', 0, null, 'xmark') : null;
    if (second) second.style.opacity = smooth(t, 0.55, 0.65);
    return V({ align: 'leading', spacing: 9, style: { padding: 16, background: P.rgb(0.96, 0.94, 0.98) } },
      H({ style: { alignSelf: 'stretch' } }, T('23andUs', { size: 15, weight: 'heavy', color: purple }), Spacer(), T('DNA Relatives', { size: 10.5, color: faint })),
      T('You have 1 new relative', { size: 17, weight: 'bold', color: ink }),
      row('Dimetrodon', 'Great-uncle, about 100 million times removed', 'Synapsid · Texas · 295 million years ago · has a sail', 0.6 * smooth(t, 0.15, 0.5), 'dimetrodon', 'pawprint.fill'),
      second,
      t > 0.78 ? T('What you share: one opening in the skull behind each eye, and teeth of different shapes for different jobs. It\'s why you have incisors and molars.', { size: 10.5, color: ink, lineSpacing: 2, opacity: smooth(t, 0.78, 0.88), style: { paddingTop: 2 } }) : null,
      Spacer());
  };

  // ---- LaunchSlide
  const Launch = {
    specs: [['1,350 cc', 'brain'], ['20 W', 'to run it'], ['∞', 'things to say'], ['0', 'fur, mostly']],
    notes: ['Pause. Let them wait 3.5 billion years.', 'Hold for applause (clapping not invented yet).', 'If asked about Neanderthals: “a valued partner”.', 'Do NOT promise a date for the other continents.', 'Leave this one up. Don\'t mention the childbirth trade-off.'],
    base: [480, 270],
  };
  const silver = { background: linear('180deg', [1, 1, 1], [0.55, 0.55, 0.55]), webkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent', webkitTextFillColor: 'transparent' };
  // RadialGradient(colors: [Color(white: 0.24), .black], startRadius: 5, endRadius: 300) as the app draws it: the gray
  // at each radius, measured from its picture (the app's mixing of these two doesn't follow a formula I could find).
  const slideGlow = [[5, 61.2], [30, 54.55], [37.5, 52.51], [45, 50.44], [52.5, 48.37], [60, 46.26], [67.5, 44.14], [75, 41.99], [82.5, 39.8], [90, 37.59], [97.5, 35.35], [105, 33.07], [112.5, 30.75], [120, 28.4], [127.5, 25.98], [135, 23.55], [142.5, 21.04], [150, 18.48], [157.5, 16.8], [165, 15.57], [172.5, 14.33], [180, 13.07], [187.5, 11.79], [195, 10.49], [202.5, 9.19], [210, 7.95], [217.5, 6.8], [225, 6.03], [232.5, 5.42], [240, 4.82], [247.5, 4.22], [255, 3.61], [262.5, 3.02], [270, 2.4], [300, 0]].map(([r, g]) => `rgb(${g},${g},${g}) ${r}px`).join(', ');
  // (The stroke on the slide's text: the app's text has font smoothing, which WebKit drops inside a scaled layer;
  // a hairline outline thickens it by about as much.)
  const slide = (k) => {
    let content;
    if (k === 0) content = T('One more thing.', { size: 30, weight: 'medium', color: P.white(1, 0.85), nowrap: true, style: { top: 0 } });
    else if (k === 1) content = V({ spacing: 10 },
      T('Homo sapiens', { size: 46, weight: 'semibold', nowrap: true, style: silver }),
      T('The thinnest skull we’ve ever made.', { size: 16, color: P.white(1, 0.7), nowrap: true }));
    else if (k === 2) content = V({ align: 'leading', spacing: 9 },
      T('vs. the previous model', { size: 13, color: P.white(1, 0.55), nowrap: true }),
      [['Language', 1.0, 'full'], ['Throwing arm', 0.85, 'better'], ['Brow ridge', 0.2, 'removed'], ['Strength', 0.45, 'worse, honestly']].map(([name, f, note]) => H({ spacing: 8 },
        T(name, { size: 13, weight: 'medium', color: '#fff', nowrap: true, style: { width: 100, flex: 'none' } }),
        div({ width: 190 * f, height: 10, borderRadius: 5, flex: 'none', background: linear('90deg', [0.3, 0.6, 1], [0.6, 0.4, 1]) }),
        T(note, { size: 11, color: P.white(1, 0.6), nowrap: true }))));
    else if (k === 3) content = V({ spacing: 8 },
      T('Available now in Africa.', { size: 30, weight: 'semibold', color: '#fff', nowrap: true, style: { top: -0.1 } }),
      T('Other continents coming soon.', { size: 16, color: P.white(1, 0.65), nowrap: true, style: { top: -0.9 } }));
    else content = V({ spacing: 9, style: { alignSelf: 'stretch', flex: '1 1 0' } },
      T('Homo sapiens', { size: 40, weight: 'semibold', nowrap: true, style: Object.assign({ top: 0 }, silver) }),
      T('The thinnest skull we’ve ever made.', { size: 14, color: P.white(1, 0.7), nowrap: true, style: { top: -0.15 } }),
      H({ spacing: 28, style: { paddingTop: 10 } }, Launch.specs.map((s) => V({ spacing: 2 },
        T(s[0], { size: 24, weight: 'bold', design: 'rounded', color: '#fff', nowrap: true, style: { top: -0.1 } }),
        T(s[1], { size: 10.5, color: P.white(1, 0.55), nowrap: true })))),
      H({ style: { alignSelf: 'stretch', padding: '22px 18px 0', color: P.white(1, 0.45) } },
        T('Available now in Africa. Other continents coming soon.', { size: 8.5, nowrap: true, style: { top: -0.4 } }), Spacer(), T('Jebel Irhoud, Morocco · ~300,000 years ago', { size: 8.5, nowrap: true, style: { top: -0.4 } })));
    const inner = k < 4 ? content : div({ display: 'flex', flexDirection: 'column', justifyContent: 'center', alignSelf: 'stretch', flex: '1 1 0' }, (content.style.flex = 'none', content));
    return fr({ width: 480, height: 270, webkitTextStroke: '0.15px', background: `radial-gradient(circle 300px at center, ${slideGlow})` },
      inner);
  };
  const scaledSlide = (k, width, style) => {
    const f = width / 480, s = slide(k);
    P.style(s, { transform: `scale(${f})`, transformOrigin: '0 0', position: 'absolute', left: 0, top: 0 });
    return div(Object.assign({ width, height: 270 * f, position: 'relative', flex: 'none' }, style), s);
  };
  P.artifacts.launchSlide = (a, t) => {
    const now = Math.min(4, Math.floor(smooth(t, 0.3, 0.8) * 4.999));
    const tool = (symbol, name) => V({ spacing: 2, style: { width: 46, flex: 'none', color: P.white(0.82) } },
      fr({ height: 15 }, Sym(symbol, { size: 13 })), T(name, { size: 8.5, nowrap: true }));
    const cw = a.size[0] - 124 - 118, ch = a.size[1] - 43 - 31;
    const w = Math.min(cw - 28, ((ch - 20) * 480) / 270);
    const label = (s) => T(s, { size: 9, color: P.white(0.6) });
    return V({ spacing: 0, style: { background: 'rgb(25,25,25)', alignItems: 'stretch' } },
      H({ spacing: 0, style: { padding: '0 8px', height: 42, flex: 'none', background: P.white(0.2) } },
        tool('sidebar.left', 'View'), tool('plus.magnifyingglass', 'Zoom'), tool('plus.rectangle', 'Add Slide'),
        Spacer(), tool('play.fill', 'Play'), Spacer(),
        tool('tablecells', 'Table'), tool('chart.pie', 'Chart'), tool('textformat', 'Text'), tool('square.on.circle', 'Shape'), tool('photo', 'Media'),
        Spacer(), tool('paintbrush', 'Format'), tool('sparkles', 'Animate'), tool('doc', 'Document')),
      div({ height: 1, background: '#000', flex: 'none' }),
      H({ spacing: 0, style: { alignItems: 'stretch', flex: '1 1 0', minHeight: 0 } },
        V({ spacing: 7, style: { padding: '9px 0', width: 124, flex: 'none', background: P.white(0.15) } },
          [0, 1, 2, 3, 4].map((k) => H({ align: 'bottom', spacing: 5 },
            T(String(k + 1), { size: 9, weight: 'medium', color: P.white(k === now ? 1 : 0.6), align: 'center', nowrap: true, style: { width: 10, flex: 'none', top: 0.5 } }),
            div({ position: 'relative', flex: 'none' }, scaledSlide(k, 92, { borderRadius: 2, overflow: 'hidden' }), k === now ? stroke(P.rgb(1, 0.75, 0.1), 2.5, 3) : null))),
          Spacer()),
        V({ spacing: 0, style: { flex: '1 1 0', minWidth: 0, alignItems: 'stretch', background: 'rgb(25,25,25)' } },   // (Color(white: 0.1) is 25.5: the app draws 25)
          fr({ flex: '1 1 0' }, scaledSlide(now, w, { boxShadow: '0 0 12px rgba(0,0,0,0.5)' })),
          div({ height: 1, background: '#000', flex: 'none' }),
          div({ display: 'flex', alignItems: 'center', height: 30, flex: 'none', padding: '0 10px', background: P.white(0.17) }, T(Launch.notes[now], { size: 10.5, color: P.white(0.8), nowrap: true }))),
        V({ align: 'leading', spacing: 9, style: { padding: 9, width: 118, flex: 'none', background: P.white(0.17) } },
          H({ spacing: 0, style: { alignSelf: 'stretch', borderRadius: 4, overflow: 'hidden' } },
            ['In', 'Action', 'Out'].map((s) => fr({ flex: '1 1 0', height: 18, background: P.white(s === 'In' ? 0.4 : 0.25) }, T(s, { size: 9, weight: 'medium', color: '#fff', nowrap: true, style: { top: 0 } })))),
          label('Effect'),
          div({ display: 'flex', alignItems: 'center', alignSelf: 'stretch', height: 20, flex: 'none', padding: '0 7px', borderRadius: 4, background: P.white(0.3) }, T('Evolve  ⌄', { size: 10.5, color: '#fff', nowrap: true })),
          label('Duration'),
          T('6,000,000 yr', { size: 10.5, digits: true, color: '#fff' }),
          label('Delivery'),
          T('By mutation', { size: 10.5, color: '#fff' }),
          Spacer())));
  };

  // ---- FarmingPaywall
  P.artifacts.farmingPaywall = (a, t) => {
    const subscribed = t > 0.55, gold = P.rgb(1, 0.85, 0.3);
    const W = a.size[0] - 40;
    return V({ spacing: 11, style: { padding: 20, background: linear('180deg', [0.25, 0.4, 0.2], [0.1, 0.16, 0.1]) } },
      T([span('Farming', { weight: 'semibold', color: P.white(1, 0.7) }), span(' PLUS', { weight: 'heavy', color: gold })], { size: 13, nowrap: true, style: { top: 0 } }),
      T('Get more from your animals', { size: 21, weight: 'bold', color: '#fff' }),
      V({ align: 'leading', spacing: 7, style: { padding: '4px 0' } },
        [['drop.fill', 'Milk, cheese and yoghurt, daily'], ['scissors', 'Wool: a new coat every spring'], ['arrow.left.and.right', 'Oxen pull the plow, so one family farms ten times the land'], ['cart.fill', 'Carts. Somebody else carries it']].map(([s, text]) => H({ spacing: 8 },
          fr({ width: 16 }, Sym(s, { size: 11, color: gold })), TW(text, { size: 11.5, color: '#fff' }, W - 24)))),
      fr({ alignSelf: 'stretch', height: 36, borderRadius: 18, background: subscribed ? P.sys('green', 0.7) : gold }, T(subscribed ? 'Subscribed ✓' : 'Start free trial', { size: 13, weight: 'bold', color: subscribed ? '#fff' : '#000', nowrap: true, style: { top: 0 } })),
      T('Then: dawn to dusk, every day, forever. Cancel anytime*', { size: 10, color: P.white(1, 0.6) }),
      Spacer(),
      T('*Cancellation is not available. Your population now depends on it. Also included at no extra charge: taxes, landlords, measles.', { size: 8.5, color: P.white(1, 0.45), align: 'center', opacity: 0.4 + 0.6 * smooth(t, 0.7, 0.85), style: { top: 0 } }));
  };

  // ---- OracleConsole
  const Oracle = {
    query: "SELECT day, question, crack, what_happened\nFROM   divinations\nWHERE  king = '武丁 Wu Ding'\nORDER  BY heat DESC;",
    rows: [
      ['癸巳', 'Will it rain?', 'auspicious', 'It rained'],
      ['甲申', "The king's toothache: is Father Geng the cause?", 'yes', 'Offered him a dog'],
      ['癸酉', 'Will the next ten days be free of disaster?', 'auspicious', "Day 2: the king's chariot overturned"],
      ['辛未', 'Should Lady Hao lead 13,000 against the Tufang?', 'auspicious', 'She won'],
    ],
    widths: [35, 263, 67, 0],   // (each as wide as the longest thing in it, so nothing is cut short; the last column takes the rest, which is enough for its own)
    orange: [0.85, 0.4, 0.15],
    keywords: new Set(['SELECT', 'FROM', 'WHERE', 'ORDER', 'BY', 'DESC']),
  };
  P.artifacts.oracleConsole = (a, t) => {
    const chars = Array.from(Oracle.query);
    const typed = chars.slice(0, Math.floor(chars.length * smooth(t, 0.05, 0.45))).join('');
    const ran = t > 0.55, shown = ran ? Math.min(Oracle.rows.length, Math.floor(Oracle.rows.length * smooth(t, 0.58, 0.85) + 0.5)) : 0;
    const line = (style) => div(Object.assign({ background: P.white(0.8), flex: 'none' }, style));
    const tree = (s, symbol, indent, on) => div({ display: 'flex', alignSelf: 'stretch', padding: `2px 0 2px ${indent}px`, background: on ? P.rgb(0.2, 0.45, 0.85) : null },
      Label(s, symbol, { size: 10.5, color: on ? '#fff' : ink, spacing: 7, style: { position: 'relative', top: 0.5 } }));
    const highlighted = (code) => code.split(' ').map((word, k) => {
      const bare = word.replace(/^\n+|\n+$/g, '');
      const color = Oracle.keywords.has(bare) ? P.rgb(0.1, 0.3, 0.8) : word.includes("'") || word.includes('Wu') || word.includes('Ding') ? P.rgb(0.7, 0.2, 0.1) : ink;
      return span((k === 0 ? '' : ' ') + word, { color });
    });
    const col = (k, height, bg, edge, text) => div({ display: 'flex', alignItems: 'center', position: 'relative', height, padding: '0 6px', background: bg, minWidth: 0, flex: Oracle.widths[k] > 0 ? 'none' : '1 1 0', width: Oracle.widths[k] > 0 ? Oracle.widths[k] : null }, text, stroke(P.white(edge), 0.5));
    return V({ spacing: 0, style: { background: '#fff', alignItems: 'stretch' } },
      H({ spacing: 12, style: { padding: '0 10px', height: 32, flex: 'none', background: P.white(0.94) } },
        ['folder', 'square.and.arrow.down', 'cylinder.split.1x2', 'tablecells', 'magnifyingglass'].map((s) => Sym(s, { size: 12, color: P.white(0.35) })),
        line({ width: 1, height: 16 }),
        fr({ height: 21, padding: '0 9px', borderRadius: 4, background: P.arr(Oracle.orange, t > 0.48 && t < 0.56 ? 0.6 : 1) }, Label('Heat', 'flame.fill', { size: 10.5, weight: 'semibold', color: '#fff' })),
        Sym('stop.fill', { size: 11, color: P.white(0.7) }),
        Spacer(),
        T('ancestors@anyang · connected', { size: 9.5, color: P.rgb(0.1, 0.5, 0.2), nowrap: true })),
      line({ height: 1 }),
      H({ spacing: 0, style: { alignItems: 'stretch', flex: '1 1 0', minHeight: 0 } },
        V({ align: 'leading', spacing: 0, style: { width: 153, flex: 'none', background: P.white(0.97) } },
          T('SCHEMAS', { size: 8.5, weight: 'semibold', color: faint, style: { padding: '5px 0 5px 8px' } }),
          tree('ancestors', 'cylinder.fill', 8), tree('Tables', 'folder.fill', 20), tree('divinations', 'tablecells', 32, true), tree('ox_scapulae', 'tablecells', 32),
          tree('turtle_plastrons', 'tablecells', 32), tree('sacrifices', 'tablecells', 32), tree('Views', 'folder.fill', 20), tree('harvest_forecast', 'eye', 32),
          tree('Stored Rituals', 'folder.fill', 20), tree('drill_and_scorch()', 'function', 32),
          Spacer()),
        line({ width: 1 }),
        V({ align: 'leading', spacing: 0, style: { flex: '1 1 0', minWidth: 0, background: '#fff', alignItems: 'stretch' } },
          H({ spacing: 0, style: { background: P.white(0.9) } },
            fr({ height: 22, padding: '0 12px', background: '#fff' }, T('Query 1', { size: 10, weight: 'medium', color: ink, nowrap: true })),
            fr({ height: 22, padding: '0 12px' }, T('rain_tomorrow.sql', { size: 10, color: faint, nowrap: true })),
            Spacer()),
          H({ align: 'top', spacing: 8, style: { padding: 8, height: 78, flex: 'none', background: '#fff' } },
            T('1\n2\n3\n4', { size: 11, design: 'monospaced', color: P.white(0.65), align: 'trailing' }),
            T(highlighted(typed), { size: 11, design: 'monospaced', style: { flex: '1 1 0' } })),
          line({ height: 1 }),
          div({ display: 'flex', alignItems: 'center', height: 20, flex: 'none', padding: '0 8px' }, T('Result Grid', { size: 9.5, weight: 'semibold', color: faint, nowrap: true })),
          H({ spacing: 0 }, ['day', 'question', 'crack 卜', 'what_happened'].map((h, k) => col(k, 20, P.white(0.92), 0.82, T(h, { size: 10, weight: 'semibold', color: ink, nowrap: true })))),
          Oracle.rows.slice(0, shown).map((row, r) => H({ spacing: 0 }, row.map((s, k) => col(k, 21, r % 2 === 0 ? '#fff' : P.white(0.965), 0.88, T(s, { size: 10.5, color: k === 3 && r === 2 ? P.rgb(0.75, 0.15, 0.1) : ink, lineLimit: 1 }))))),
          Spacer())),
      line({ height: 1 }),
      H({ style: { padding: '0 10px', height: 20, flex: 'none', background: P.white(0.94) } },
        T(ran ? `${shown} rows carved · medium: ox scapula · 0.4 s per crack` : 'Ready. Drill the bone, apply heat, read the cracks.', { size: 9.5, color: faint, nowrap: true }),
        Spacer(),
        T('王 = king · the oldest Chinese writing, ~1250 BCE', { size: 9.5, color: faint, nowrap: true, opacity: smooth(t, 0.86, 0.95) })));
  };

  // ---- ClosedPlace
  P.artifacts.closedPlace = (a, t) => {
    const review = (who, when, text, opacity) => V({ align: 'leading', spacing: 1, style: { opacity } },
      T([span(who, { size: 10.5, weight: 'semibold', color: ink }), span('  ' + when, { size: 9.5, color: faint })], { size: 10.5 }),
      T(text, { size: 10.5, color: ink }));
    return V({ align: 'leading', spacing: 0, style: { background: '#fff' } },
      div({ position: 'relative', alignSelf: 'stretch', height: 170, flex: 'none', overflow: 'hidden' },
        photo('tikal', { width: '100%', height: 170 }),
        fr({ position: 'absolute', left: 8, bottom: 8, height: 18, padding: '0 7px', borderRadius: 9, background: P.rgb(0, 0, 0, 0.55) }, T('1 of 3,000 structures', { size: 9.5, color: '#fff', nowrap: true }))),
      V({ align: 'leading', spacing: 6, style: { padding: 14, alignSelf: 'stretch' } },
        T('Tikal', { size: 20, weight: 'semibold', color: ink, style: { top: -0.5 } }),
        T('4.6 ★★★★★ (was)  ·  City-state  ·  Petén, Guatemala', { size: 10.5, color: faint }),
        T(t > 0.4 ? 'Permanently closed' : 'Open · Closes ~900 CE', { size: 12, weight: 'semibold', color: t > 0.4 ? P.rgb(0.8, 0.15, 0.1) : P.rgb(0.1, 0.5, 0.2) }),
        P.style(Divider(), { marginBottom: -0.5 }),
        review("K'awiil", '600 years ago', 'Six great temples, ball courts, reservoirs for the dry season. Would rule again.'),
        t > 0.55 ? review('Farmer', 'last visit ~850 CE', "Third drought in a row. Reservoirs fouled. The kings keep building. We're leaving.", smooth(t, 0.55, 0.65)) : null,
        t > 0.8 ? review('The jungle', 'owner since ~900 CE', 'Took it back. No complaints for 1,000 years.', smooth(t, 0.8, 0.9)) : null),
      Spacer());
  };

  // ---- RevolutionShows
  const shows = [
    ['show-ancien', 'Ancien Régime', '1589–1789 · 8 seasons · Costume drama', 'One family, one palace, 28 million extras. Cancelled when the audience stormed the set.'],
    ['show-bastille', '1789', 'Limited series · Based on true events', 'A locked-out assembly swears the Tennis Court Oath, a fortress holding seven prisoners falls, and so does everything else.'],
    ['show-wars', 'Levée en Masse', '1792–1802 · War epic', 'Every king in Europe invades. France answers by drafting everybody.'],
    ['show-terror', 'The Terror', '1793–94 · 1 season · Thriller', 'The Committee of Public Safety makes no one safe. The showrunner is written out in the finale.'],
    ['show-directory', 'The Directory', '1795–99 · Political drama', 'Five directors, no direction. Critics call it corrupt and forgettable.'],
    ['show-napoleon', 'Napoleon', '1799–1815 · Spin-off', 'An artillery officer from Corsica ends the Republic in order to save it. Cancelled, then renewed for 100 days.'],
  ].map(([key, title, meta, blurb]) => ({ key, title, meta, blurb }));
  P.artifacts.revolutionShows = (a, t) => {
    const red = P.rgb(0.9, 0.1, 0.13);
    const f = smooth(t, 0.04, 0.96) * shows.length, now = Math.min(Math.floor(f), shows.length - 1), show = shows[now];
    const cover = (style) => div(Object.assign({ position: 'absolute', inset: 0 }, style));
    return V({ align: 'leading', spacing: 0, style: { background: P.white(0.08) } },
      div({ position: 'relative', alignSelf: 'stretch', height: 250, flex: 'none', overflow: 'hidden' },
        photo(show.key, { position: 'absolute', inset: 0 }),
        cover({ background: 'linear-gradient(90deg, rgba(0,0,0,0.85), rgba(0,0,0,0.1), rgba(0,0,0,0))' }),
        cover({ background: `linear-gradient(180deg, ${P.white(0.08, 0)}, ${P.white(0.08, 0)} 50%, ${P.white(0.08)})` }),
        H({ spacing: 14, style: { position: 'absolute', left: 0, right: 0, top: 0, padding: '11px 16px 0' } },
          T('TRICOLORE', { size: 16, weight: 'black', color: red, nowrap: true }),
          ['Home', 'Series', 'Monarchies', 'Republics', 'My List'].map((s) => T(s, { size: 10.5, weight: s === 'Home' ? 'semibold' : 'regular', color: P.white(1, s === 'Home' ? 1 : 0.7), nowrap: true })),
          Spacer(),
          Sym('magnifyingglass', { size: 11, color: '#fff' }),
          fr({ width: 18, height: 18, borderRadius: 3, background: P.rgb(0.2, 0.4, 0.8) }, T('L', { size: 10, weight: 'bold', color: '#fff' }))),
        V({ align: 'leading', spacing: 6, style: { position: 'absolute', left: 16, top: 62 } },
          T('S E R I E S', { size: 8.5, weight: 'bold', color: P.white(1, 0.7), nowrap: true }),
          T(show.title, { size: 30, weight: 800, design: 'serif', color: '#fff', nowrap: true, style: { top: 0.5 } }),
          H({ spacing: 6 },
            T(`${98 - now * 7}% Match`, { size: 10, weight: 'bold', color: P.rgb(0.3, 0.85, 0.4), nowrap: true }),
            T(show.meta, { size: 10, color: P.white(1, 0.8), nowrap: true }),
            div({ position: 'relative', padding: '0 3px' }, T('18+', { size: 8.5, color: P.white(1, 0.8), nowrap: true }), stroke(P.white(1, 0.5), 1))),
          T(noOrphan(show.blurb, { size: 11 }, 300), { size: 11, color: '#fff', lineSpacing: 1.5, style: { width: 300, flex: 'none' } }),
          H({ spacing: 8, style: { paddingTop: 2 } },
            fr({ height: 26, padding: '0 14px', borderRadius: 4, background: '#fff' }, Label('Play', 'play.fill', { size: 11, weight: 'bold', color: '#000' })),
            fr({ height: 26, padding: '0 12px', borderRadius: 4, background: P.white(1, 0.25) }, Label('More Info', 'info.circle', { size: 11, weight: 'semibold', color: '#fff' }))))),
      T('Trending now in France', { size: 12, weight: 'bold', color: '#fff', style: { padding: '8px 0 6px 16px' } }),
      H({ spacing: 6, style: { padding: '0 16px', alignSelf: 'stretch' } },
        shows.map((s, k) => {
          const watched = P.clamp(f - k, 0, 1);
          return V({ align: 'leading', spacing: 3, style: { flex: '1 1 0', minWidth: 0 } },
            div({ position: 'relative', alignSelf: 'stretch', height: 66, flex: 'none', opacity: k > now ? 0.55 : 1 },
              div({ position: 'absolute', inset: 0, borderRadius: 3, overflow: 'hidden' },
                photo(s.key, { position: 'absolute', inset: 0 }),
                watched >= 1 ? fr({ position: 'absolute', right: 3, top: 3, height: 12, padding: '0 4px', background: red }, T(k === 5 ? 'EXILED' : 'CANCELLED', { size: 7, weight: 'heavy', color: '#fff', nowrap: true })) : null,
                div({ position: 'absolute', left: 0, bottom: 0, height: 2.5, width: watched * 100 + '%', background: red })),
              k === now ? stroke('#fff', 1.5, 3) : null),
            T(s.title, { size: 9, weight: 'medium', color: P.white(1, 0.8), lineLimit: 1 }));
        })),
      Spacer());
  };

  // ---- ToolCatalog
  const families = [
    ['tool-hammerstone', 'Hammerstones', 'For striking. Doubles as the anvil. Lomekwi, Kenya, 3.3 million years ago: older than our genus.',
      [['3300K11', 'Fist', 'Basalt cobble', 'Pick one up'], ['3300K12', 'Two-hand', 'Basalt cobble', 'Pick one up']]],
    ['tool-flake', 'Flakes, Sharp', 'One razor edge. Cuts hide and meat. Not resharpenable: strike another.',
      [['3300K21', '4 cm', 'Basalt', '1 strike'], ['3300K22', '8 cm', 'Phonolite', '1 strike']]],
    ['tool-chopper', 'Choppers, Oldowan', 'A cobble with an edge knocked onto it. Opens bones for marrow. 2.6 million years ago.',
      [['2600K31', '9 cm', 'Quartzite', '5 strikes']]],
    ['tool-handaxe', 'Handaxes, Acheulean', 'Two faces, one point, symmetrical. In stock, unchanged, for 1.5 million years. No revisions planned.',
      [['1760K41', '12 cm', 'Flint', '20 min'], ['1760K42', '18 cm', 'Flint', '40 min'], ['1760K43', '25 cm', 'Lava', '1 hr']]],
    ['tool-levallois', 'Prepared Cores, Levallois', 'Shape the core first, then strike off a finished flake. Requires planning ahead. 300,000 years ago.',
      [['0300K51', 'Core, 10 cm', 'Flint', '30 min'], ['0300K52', 'Flake, from above', 'Flint', '1 strike']]],
    ['tool-point', 'Arrow Points', 'Tiny, for a bow. Grotte Mandrin, France, 54,000 years ago. Bow sold separately.',
      [['0054K61', '2 cm', 'Flint', '10 min']]],
    ['tool-needle', 'Needles, Eyed', 'Bone, with a drilled eye. For fitted clothing; opens up cold climates. About 40,000 years ago.',
      [['0040K71', '7 cm', 'Bird bone', '1 evening']]],
  ].map(([key, name, about, rows]) => ({ key, name, about, rows }));
  P.artifacts.toolCatalog = (a, t) => {
    const yellow = [1, 0.86, 0.2], green = P.rgb(0.16, 0.32, 0.24), link = P.rgb(0.1, 0.3, 0.6);
    const count = Math.min(Math.max(a.args[0], 1), families.length), fresh = smooth(t, 0.15, 0.45);
    const list = [];
    for (let k = count - 1; k >= 0; k--) {
      const f = families[k], isNew = k === count - 1;
      // (SwiftUI's opacity fades each layer on its own: the picture's white square, the tag and the rows' stripes
      // all thin out separately, where one CSS opacity on the row would fade them as one picture.)
      const op = isNew ? 0.3 + 0.7 * fresh : 1;
      const cellT = (s, style, color) => T(s, { size: 9.5, digits: true, color: color || ink, nowrap: true, opacity: op, style });
      list.push(H({ align: 'top', spacing: 9, style: { padding: '5px 10px', background: isNew ? P.arr(yellow, (0.25 * (1 - fresh) + 0.08) * op) : null } },
        photo(f.key, { width: 46, height: 46, opacity: op }, { fit: 'fit' }),
        V({ align: 'leading', spacing: 2, style: { width: 215, flex: 'none' } },
          H({ spacing: 5 }, T(f.name, { size: 11.5, weight: 'bold', color: ink, nowrap: true, opacity: op }),
            isNew ? fr({ height: 12, padding: '0 4px', background: P.rgb(0.8, 0.2, 0.1, op) }, T('NEW', { size: 7.5, weight: 'heavy', color: '#fff', nowrap: true, opacity: op })) : null),
          T(clamp2(noOrphan(f.about, { size: 9.5 }, 215), { size: 9.5 }, 215), { size: 9.5, color: P.white(0.3), opacity: op })),
        V({ spacing: 0, style: { flex: '1 1 0', minWidth: 0, alignItems: 'stretch' } },
          f.rows.slice(0, isNew ? 3 : 1).map((row, r) => H({ spacing: 0, style: { padding: '0 4px', height: 15, background: r % 2 === 0 ? P.white(0.94, op) : P.white(1, op) } },
            cellT(row[1], { width: 78, flex: 'none' }), cellT(row[2], { flex: '1 1 0' }), cellT(row[0], { width: 52, flex: 'none' }, link), cellT(row[3], { width: 62, flex: 'none', textAlign: 'right' }))))));
      list.push(div({ height: 0.5, flex: 'none', background: P.white(0.85) }));
    }
    return V({ spacing: 0, style: { background: '#fff', alignItems: 'stretch', justifyContent: 'center' } },
      H({ spacing: 10, style: { padding: '0 10px', height: 32, flex: 'none', background: P.arr(yellow) } },
        T('McMASTODON-CARVE', { size: 13, weight: 'heavy', color: green, nowrap: true }),
        H({ style: { flex: '1 1 0', padding: '0 7px', height: 21, background: '#fff', position: 'relative' } },
          T(families[count - 1].name.toLowerCase(), { size: 10.5, color: ink, nowrap: true }), Spacer(), Sym('magnifyingglass', { size: 10, color: faint }), stroke(P.white(0.5), 0.5)),
        T('ORDER', { size: 9.5, weight: 'bold', color: green, nowrap: true }),
        T('ORDER HISTORY', { size: 9.5, weight: 'bold', color: green, nowrap: true })),
      H({ align: 'top', spacing: 0, style: { alignItems: 'stretch', flex: '1 0 auto' } },
        V({ align: 'leading', spacing: 5, style: { padding: 9, width: 128, flex: 'none', background: green } },
          T('Choose a Category', { size: 9.5, weight: 'bold', color: '#fff' }),
          ['Hammering', 'Cutting', 'Chopping', 'Butchering', 'Core Preparation', 'Projectiles', 'Sewing'].map((s, k) => T(s, { size: 10, weight: k === count - 1 ? 'bold' : 'regular', color: P.white(1, k < count ? 1 : 0.35) })),
          div({ height: 1, alignSelf: 'stretch', flex: 'none', margin: '2px 0', background: P.white(1, 0.3) }),
          ['Fastening and Joining', 'Metals: not yet', 'Power Transmission: you'].map((s) => T(s, { size: 10, color: P.white(1, 0.35) })),
          Spacer(),
          T(`Over ${count} products.\nDelivery: walk there.`, { size: 9, color: P.white(1, 0.7) })),
        V({ align: 'leading', spacing: 0, style: { flex: '1 1 0', minWidth: 0, alignItems: 'stretch', background: '#fff' } }, list, Spacer())));
  };

  // ---- CreatureDex
  const creatures = [
    ['dex-trilobite', 'Trilobite', 'Arthropod', 70, 'Armoured, with eyes of calcite crystal. Will be around for 270 million years.'],
    ['dex-sponge', 'Vauxia', 'Sponge', 80, 'Does not move. Does not need to.'],
    ['dex-brachiopod', 'Lamp Shell', 'Brachiopod', 30, 'Two shells on a stalk. Filters the water for a living.'],
    ['dex-combjelly', 'Comb Jelly', 'Ctenophore', 40, 'Rows of beating combs that shimmer. Possibly the oldest animal line of all.'],
    ['dex-priapulid', 'Ottoia', 'Priapulid', 80, 'Lives in a burrow. Ambush predator. Occasional cannibal.'],
    ['dex-lobopodian', 'Aysheaia', 'Lobopodian', 50, 'A worm with legs. Cousin of the velvet worms.'],
    ['dex-anomalocaris', 'Anomalocaris', 'Arthropod kin', 380, 'Apex predator, the size of a house cat. Everything else here is prey.'],
    ['dex-pikaia', 'Pikaia', 'Chordate', 40, 'Has a rod down its back. Evolves into fish, and eventually you.'],
    ['dex-wiwaxia', 'Wiwaxia', 'Mollusc kin', 50, 'A slug in scale armour with blades on top.'],
    ['dex-hallucigenia', 'Hallucigenia', 'Lobopodian', 30, 'First reconstructed upside down and back to front. Sorry.'],
    ['dex-opabinia', 'Opabinia', 'Arthropod kin', 70, 'Five eyes and a claw on a hose. The room laughed when it was first shown, in 1972.'],
    ['dex-marrella', 'Marrella', 'Arthropod', 20, 'The lace crab: the most common animal in the Burgess Shale.'],
  ].map(([key, name, kind, cp, about]) => ({ key, name, kind, cp, about }));
  const Dex = {
    teal: [0.1, 0.62, 0.62], navy: P.rgb(0.08, 0.2, 0.35),
    columns: [[0.022, 0.246], [0.261, 0.488], [0.502, 0.735], [0.750, 0.978]],
    rows: [[0.164, 0.352], [0.361, 0.539], [0.547, 0.728]],
    card: { x: 0.022, y: 0.739, width: 0.956, height: 0.155 },
    pill: { x: 0.325, y: 0.110, width: 0.363, height: 0.044 },
  };
  P.artifacts.creatureDex = (a, t) => {
    const stage = a.args[0], w = a.size[0], h = a.size[1];
    const caught = stage === 0 ? Math.min(8, 1 + Math.floor(7.99 * smooth(t, 0.05, 0.9))) : Math.min(12, 9 + Math.floor(3.99 * smooth(t, 0.05, 0.75)));
    const latest = creatures[caught - 1];
    const kids = [photo('cambrian-go', { position: 'absolute', left: 0, top: 0, width: w, height: h }, { fit: 'stretch' })];
    for (let k = caught; k < 12; k++) {
      const c = Dex.columns[k % 4], r = Dex.rows[Math.floor(k / 4)];
      kids.push(fr({ position: 'absolute', left: w * c[0], top: h * r[0], width: w * (c[1] - c[0]), height: h * (r[1] - r[0]), borderRadius: w * 0.03, background: P.rgb(0.8, 0.93, 0.94) },
        TF('?', { size: w * 0.11, weight: 'black', design: 'rounded', color: P.arr(Dex.teal, 0.45), nowrap: true, style: { top: 0 } }),
        TF('#' + String(k + 1).padStart(3, '0'), { size: w * 0.03, weight: 'bold', design: 'rounded', color: P.arr(Dex.teal, 0.6), nowrap: true, style: { position: 'absolute', left: '50%', bottom: h * 0.012 + 0.5, top: 'auto', transform: 'translateX(-50%)' } })));
    }
    if (caught < 12) {
      const ph = h * Dex.pill.height, tag = (s, c) => div({ padding: '2px 6px', borderRadius: 99, background: c, flex: 'none' }, TF(s, { size: w * 0.026, weight: 'heavy', design: 'rounded', color: '#fff', nowrap: true }));
      kids.push(fr({ position: 'absolute', left: w * Dex.pill.x, top: h * Dex.pill.y, width: w * Dex.pill.width, height: ph, borderRadius: ph / 2, background: P.rgb(0.07, 0.5, 0.56) },
        stroke(P.rgb(0.6, 0.9, 0.9), 1.5, ph / 2),
        TF(`CAUGHT ${caught} / 12`, { size: w * 0.042, weight: 'heavy', design: 'rounded', color: '#fff', nowrap: true })));
      const textW = w * (Dex.card.width - 0.06 - 0.2 - 0.03);
      // Three rows, which is what the card is tall enough for with room round them: "Gotcha!" and the points, the name with
      // its kind beside it, and two lines about the creature. (As four, with the kind on a row of its own, the first touched
      // the card's top and the last line was cut off at its bottom.) The name shrinks to leave the kind its room.
      const about = { size: w * 0.028, weight: 'medium', design: 'rounded' };
      const kinds = [latest.kind.toUpperCase(), 'WATER'];
      const kindsW = kinds.reduce((sum, s) => sum + Math.ceil(P.textWidth(s, w * 0.026, 'heavy', 'rounded')) + 12, 0) + 4;
      kids.push(H({ spacing: w * 0.03, style: { position: 'absolute', left: w * Dex.card.x, top: h * Dex.card.y, width: w * Dex.card.width, height: h * Dex.card.height, padding: `0 ${w * 0.03}px`, borderRadius: w * 0.035, background: '#fff' } },
        photo(latest.key, { width: w * 0.2, height: w * 0.2 }, { fit: 'fit' }),
        V({ align: 'leading', spacing: 1, style: { flex: '1 1 0', minWidth: 0 } },
          H({ align: 'firstTextBaseline', style: { alignSelf: 'stretch' } },
            TF('Gotcha!', { size: w * 0.038, weight: 'heavy', design: 'rounded', color: P.arr(Dex.teal), nowrap: true }), Spacer(),
            TF('CP ' + latest.cp, { size: w * 0.044, weight: 'heavy', design: 'rounded', color: Dex.navy, nowrap: true })),
          H({ spacing: 7, style: { alignSelf: 'stretch' } },
            TF(latest.name, { size: w * 0.054, weight: 'heavy', design: 'rounded', color: Dex.navy, lineLimit: 1, minScale: 0.7, fitWidth: textW - kindsW - 7, style: { flex: 'none' } }),
            H({ spacing: 4, style: { flex: 'none' } }, tag(kinds[0], P.rgb(0.93, 0.55, 0.2)), tag(kinds[1], P.rgb(0.25, 0.6, 0.9)))),
          TF(noOrphan(latest.about, about, textW), { size: w * 0.028, weight: 'medium', design: 'rounded', color: ink, lineLimit: 2, style: { marginTop: 1 } }))));
    }
    return div({ position: 'relative', overflow: 'hidden' }, kids);
  };

  // ---- PlaguePopup
  const cities = [['Caffa', '1346'], ['Messina', 'Oct 1347'], ['Marseille', 'Jan 1348'], ['Florence', 'Mar 1348'], ['Paris', 'Jun 1348'], ['London', 'Sep 1348'], ['Bergen', '1349'], ['Moscow', '1352']];
  const face = P.rgb(0.83, 0.82, 0.78);
  P.artifacts.plaguePopup = (a, t) => {
    const navy = P.rgb(0, 0, 0.5);
    const scan = smooth(t, 0.05, 0.75), found = Math.floor(cities.length * scan + 0.3);
    const flash = Math.floor(t * 40) % 2 === 0;
    const blocks = [];
    for (let k = 0; k < Math.floor(scan * 18); k++) blocks.push(div({ width: (230 - 40) / 18, height: 11, flex: 'none', background: navy }));
    const rows = [];
    for (let k = 0; k < found; k++) rows.push(H({ style: { alignSelf: 'stretch' } },
      T('C:\\EUROPE\\' + cities[k][0].toUpperCase(), { size: 9.5, design: 'monospaced', color: '#000', nowrap: true }), Spacer(),
      T('INFECTED', { size: 9.5, weight: 'heavy', design: 'monospaced', color: P.sys('red'), nowrap: true })));
    const RW = a.size[0] - 20 - 230 - 10;
    return V({ spacing: 7, style: { padding: 10, background: face, justifyContent: 'flex-start' } },
      div({ alignSelf: 'stretch', padding: '3px 0', background: P.sys('yellow'), display: 'flex', justifyContent: 'center', flex: 'none' },
        T('⚠ (1) VIRUS DETECTED: Black Death ⚠', { size: 19, design: 'Impact', color: flash ? P.sys('red') : P.rgb(0.7, 0, 0), nowrap: true, style: { lineHeight: '23px', top: 0 } })),
      H({ align: 'top', spacing: 10, style: { alignSelf: 'stretch' } },
        V({ align: 'leading', spacing: 2, style: { width: 230, flex: 'none' } },
          T(`Scanning Europe…  ${Math.floor(scan * 100)}%`, { size: 10.5, weight: 'bold', color: '#000', nowrap: true }),
          div({ alignSelf: 'stretch', height: 15, flex: 'none' }, div({ position: 'relative', display: 'flex', gap: 2, padding: 2, background: '#fff' }, blocks, stroke(P.rgb(0, 0, 0, 0.6), 1))),
          rows),
        V({ align: 'leading', spacing: 4, style: { flex: '1 1 0', minWidth: 0 } },
          T('Threats found: ' + grouped(Math.floor(25000000 * scan)), { size: 11, weight: 'heavy', color: P.sys('red') }),
          T('Source: fleas.exe, bundled with rats.dll, arrived by ship from Caffa. (Technically a bacterium. This popup lies.)', { size: 10, design: '"Comic Sans MS"', color: '#000', style: { lineHeight: '14px', top: 0 } }),
          fr({ position: 'relative', alignSelf: 'stretch', height: 24, background: P.rgb(0, 0.6, 0.1) }, T(flash ? '▶ CLEAN NOW ◀' : '▷ CLEAN NOW ◁', { size: 12, weight: 'heavy', color: '#fff', nowrap: true }), stroke('#fff', 1.5)),
          T('Download FREE remedies: posies · bloodletting · a beak mask · flee the city · blame someone', { size: 9, underline: true, color: P.rgb(0, 0, 0.8) }),
          T('Effectiveness: 0%.  Actual cure: antibiotics, shipping in\n600 years.', { size: 8.5, color: P.white(0.3) }))),
      Spacer());
  };

  // ---- NewtonLecture
  const Newton = {
    laws: [
      'Law I. Every body perseveres in its state of rest, or of uniform motion in a right line, unless it is compelled to change that state by forces impressed thereon.',
      'Law II. The alteration of motion is ever proportional to the motive force impressed, and is made in the direction of the right line in which that force is impressed.',
      'Law III. To every action there is always opposed an equal reaction.',
      'And the same force that drops an apple holds the Moon. Problem set 1 is the Solar System.',
    ],
    lectures: [['1', 'Definitions: mass, motion, force', '41:10'], ['2', 'Axioms, or Laws of Motion', '50:13'], ['3', 'Orbits, and why they are ellipses', '1:12:40'],
      ['4', 'Bodies in resisting fluids', '58:02'], ['5', 'The System of the World', '1:31:55'], ['6', 'The tides. Comets. The shape of the Earth', '1:04:20']],
    crimson: [0.64, 0.12, 0.2],
  };
  P.artifacts.newtonLecture = (a, t) => {
    const crimson = P.arr(Newton.crimson);
    // Paused, halfway through: what's on the screen is one still picture, so nothing plays.
    const f = 0.5, law = Math.min(3, Math.floor(f * 4));
    const seconds = Math.floor(f * 3013), time = Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0');
    const gw = 400 - 18, side = a.size[0] - 401;
    // The picture is aspect-fit in what the column has left under the header and above the two lines of caption.
    const capH = 14 + P.lineHeight(13) + 2 + 2 * P.lineHeight(9.5);
    const vh = Math.min(300, Math.max(0, a.size[1] - 33 - capH)), vw = vh * 4 / 3;
    return V({ spacing: 0, style: { background: '#fff', alignItems: 'stretch' } },
      H({ spacing: 8, style: { padding: '0 12px', height: 32, flex: 'none', background: '#fff' } },
        fr({ height: 20, padding: '0 5px', background: crimson }, T('Trinity', { size: 13, weight: 'heavy', color: '#fff', nowrap: true })),
        T('OCW', { size: 13, weight: 'heavy', color: ink, nowrap: true }),
        Spacer(),
        T('Courses  ·  About  ·  Give', { size: 10, color: faint, nowrap: true })),
      div({ height: 1, flex: 'none', background: P.white(0.85) }),
      H({ align: 'top', spacing: 0, style: { alignItems: 'stretch', flex: '1 1 0', minHeight: 0 } },
        V({ align: 'leading', spacing: 0, style: { width: 400, flex: 'none', justifyContent: 'flex-start' } },
          div({ position: 'relative', width: 400, height: vh, flex: 'none', background: '#000' },
            photo('newton-lecture', { position: 'absolute', left: (400 - vw) / 2, top: 0, width: vw, height: vh }, { fit: 'stretch' }),
            div({ position: 'absolute', left: 22, right: 22, bottom: 30, display: 'flex', justifyContent: 'center' },
              div({ padding: '3px 6px', background: P.rgb(0, 0, 0, 0.75) }, TW(Newton.laws[law], { size: 10.5, weight: 'medium', color: '#fff', align: 'center', lineSpacing: 1 }, 400 - 44 - 12))),
            V({ spacing: 3, style: { position: 'absolute', left: 0, right: 0, bottom: 0, padding: '0 9px 5px', alignItems: 'stretch', background: 'linear-gradient(180deg, rgba(0,0,0,0), rgba(0,0,0,0.7))' } },
              div({ position: 'relative', height: 9, flex: 'none' },
                div({ position: 'absolute', left: 0, right: 0, top: 3, height: 3, borderRadius: 1.5, background: P.white(1, 0.35) }),
                div({ position: 'absolute', left: 0, top: 3, height: 3, width: gw * f, borderRadius: 1.5, background: crimson }),
                div({ position: 'absolute', left: gw * f - 4.5, top: 0, width: 9, height: 9, borderRadius: 4.5, background: crimson })),
              H({ spacing: 9, style: { color: '#fff' } },
                Sym('play.fill', { size: 10 }), Sym('speaker.wave.2.fill', { size: 10 }),
                T(`${time} / 50:13`, { size: 9.5, digits: true, nowrap: true }),
                Spacer(),
                div({ position: 'relative', padding: '0 3px' }, T('CC', { size: 8.5, weight: 'heavy', nowrap: true }), stroke('#fff', 1)),
                T('2×', { size: 9.5, weight: 'heavy', color: P.rgb(1, 0.8, 0.3), nowrap: true }), Sym('arrow.up.left.and.arrow.down.right', { size: 10 })))),
          V({ align: 'leading', spacing: 2, style: { padding: '7px 10px' } },
            T('Lecture 2: Axioms, or Laws of Motion', { size: 13, weight: 'bold', color: ink }),
            T('Natural Philosophy I  ·  Prof. Isaac Newton  ·  Michaelmas term, 1687  ·  \nLanguage: Latin', { size: 9.5, color: faint }))),
        div({ width: 1, flex: 'none', background: P.white(0.85) }),
        V({ align: 'leading', spacing: 0, style: { flex: '1 1 0', minWidth: 0, background: P.white(0.975) } },
          T('LECTURE VIDEOS', { size: 9, weight: 'heavy', color: crimson, style: { padding: '9px 10px 5px' } }),
          Newton.lectures.map((l, k) => H({ align: 'top', spacing: 6, style: { padding: '5px 10px', alignSelf: 'stretch', background: k === 1 ? P.arr(Newton.crimson, 0.08) : null } },
            Sym(k === 1 ? 'play.circle.fill' : k === 0 ? 'checkmark.circle' : 'circle', { size: 11, color: k === 1 ? crimson : faint }),
            V({ align: 'leading', spacing: 1, style: { flex: '0 1 auto', minWidth: 0 } },
              T(`${l[0]}. ${l[1]}`.replace('of the Earth', 'of\nthe Earth'), { size: 10.5, weight: k === 1 ? 'semibold' : 'regular', color: ink }),
              T(l[2], { size: 9, digits: true, color: faint })))),
          Spacer(),
          T('Prerequisite: the calculus (invented for\nthis course).\nAttendance: often nobody. He lectured to\nthe walls.', { size: 9, color: faint, style: { padding: 10 } }))));
  };

  // ---- LandPayment
  P.artifacts.landPayment = (a, t) => {
    const blue = [0, 0.55, 0.9];
    const bold = (s) => span(s, { weight: 'bold' });
    const item = (initials, color, who, note, amount, when, opacity) => H({ align: 'top', spacing: 9, style: { padding: '8px 12px', alignSelf: 'stretch', opacity } },
      fr({ width: 30, height: 30, borderRadius: 15, background: color }, T(initials, { size: 11, weight: 'bold', color: '#fff', nowrap: true })),
      V({ align: 'leading', spacing: 2, style: { flex: '1 1 0', minWidth: 0 } },
        H({ align: 'top', style: { alignSelf: 'stretch', gap: 0 } },
          T(who, { size: 11.5, color: ink }), Spacer(amount ? 12 : 4),
          amount ? T(amount, { size: 11.5, weight: 'semibold', color: P.rgb(0.8, 0.2, 0.2), nowrap: true, style: { flex: 'none' } }) : null),
        T(when + '  ·  🌐', { size: 9, color: faint }),
        T(note, { size: 12, color: ink })));
    const comment = (who, text, opacity) => T([span(who + '  ', { weight: 'semibold' }), text], { size: 10.5, color: ink, opacity, style: { alignSelf: 'stretch' } });
    const sent = t > 0.36;
    return V({ spacing: 0, style: { background: '#fff', alignItems: 'stretch' } },
      H({ style: { padding: '0 12px', height: 38, flex: 'none', background: P.arr(blue), color: '#fff' } },
        Sym('line.3.horizontal', { size: 13 }), Spacer(),
        T('vendôme', { size: 17, weight: 'heavy', design: 'rounded', italic: true, nowrap: true }), Spacer(),
        Sym('square.and.pencil', { size: 13 })),
      H({ spacing: 0 }, ['globe', 'person.2.fill', 'person.fill'].map((s) => fr({ flex: '1 1 0', height: 26, position: 'relative' },
        Sym(s, { size: 11, color: s === 'globe' ? P.arr(blue) : faint }),
        s === 'globe' ? div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 2, background: P.arr(blue) }) : null))),
      Divider(),
      sent ? [V({ align: 'leading', spacing: 0, style: { background: P.arr(blue, 0.06), opacity: smooth(t, 0.36, 0.44) } },
        item('TJ', P.rgb(0.45, 0.3, 0.6), [bold('Thomas Jefferson'), ' paid\n', bold('Napoleon Bonaparte')], '🐊🌽🦬  Louisiana (all of it)', '− $15,000,000', '30 April 1803'),
        V({ align: 'leading', spacing: 5, style: { padding: '0 12px 9px 51px', alignSelf: 'stretch' } },
          T(`❤️ ${grouped(Math.floor(5000000 * smooth(t, 0.4, 0.95)))}   💬 ${t > 0.86 ? 4 : t > 0.74 ? 3 : t > 0.62 ? 2 : t > 0.5 ? 1 : 0}`, { size: 10, color: faint }),
          t > 0.5 ? comment('James Monroe', 'we were only sent to buy New Orleans 😬', smooth(t, 0.5, 0.56)) : null,
          t > 0.62 ? comment('Napoleon', 'merci. need it for a war with Britain. Haiti\nwent badly', smooth(t, 0.62, 0.68)) : null,
          t > 0.74 ? comment('Spain', 'that was not his to sell??', smooth(t, 0.74, 0.8)) : null,
          t > 0.86 ? comment('Everyone already living there', 'nobody asked us', smooth(t, 0.86, 0.92)) : null)), Divider()] : null,
      t > 0.2 ? [item('BB', P.rgb(0.2, 0.5, 0.4), [bold('Barings Bank'), ' paid ', bold('Napoleon Bonaparte')], 'financing 🤝 (yes, a London bank, mid-war)', null, '1803', smooth(t, 0.2, 0.28)), Divider()] : null,
      t > 0.04 ? [item('NB', P.rgb(0.75, 0.25, 0.2), [bold('Napoleon Bonaparte'), ' charged ', bold('Spain')], 'Louisiana back pls 🙏', null, '1800', smooth(t, 0.04, 0.12)), Divider()] : null,
      Spacer());
  };

  // ---- PlagueMini
  const minis = [
    ['INFECTED: Messina', '⚠️', 'Messina has (1) plague!', '12 galleys from Caffa. Click OK to panic.', 'OK'],
    ['You are a WINNER!!', '🎉', 'Congratulations!', 'You are the 1,000,000th victim. Claim your prize.', 'CLAIM'],
    ['INFECTED: Florence', '⚠️', 'Florence has (1) plague!', 'Boccaccio is already writing about it.', 'OK'],
    ['Hot singles?', '🔥', 'Flagellants in YOUR area', 'They are walking to your town right now.', 'MEET'],
    ['Humours Alert', '🩸', 'Your humours are unbalanced!', 'Download more leeches (free trial).', 'BLEED'],
    ['INFECTED: Paris', '⚠️', 'Paris has (1) plague!', 'The university blames a conjunction of Saturn.', 'OK'],
    ['Doctors HATE him', '🌼', 'One weird trick: posies', 'Local man fills beak mask with herbs.', 'SEE HOW'],
    ['INFECTED: London', '⚠️', 'London has (1) plague!', 'Back again in 1361, 1369, 1665…', 'OK'],
    ['Speed up your PC', '🐀', 'rats.dll is running slowly', '34 fleas found. Remove now?', 'REMOVE'],
    ['INFECTED: Bergen', '⚠️', 'Bergen has (1) plague!', 'Arrived on a ship with nobody alive aboard.', 'OK'],
    ['Final notice', '☠', 'Your feudal contract has expired', 'Too few peasants left. Wages are rising.', 'RENEW'],
    ['INFECTED: Moscow', '⚠️', 'Moscow has (1) plague!', 'Detected 1352.', 'OK'],
  ].map(([title, icon, head, line, button]) => ({ title, icon, head, line, button }));
  const plagueMini = (index, width = 290, height = 78) => {
    const p = minis[index % minis.length];
    const head = { size: 11.5, weight: 'bold', color: p.icon === '⚠️' ? '#000' : P.rgb(0.75, 0, 0) }, line = { size: 9.5, color: '#000' };
    const room = width - 18 - Math.ceil(P.textWidth(p.icon, 24) * 2) / 2 - 24 - (Math.ceil(P.textWidth(p.button, 9.5, wt('semibold')) * 2) / 2 + 14);
    // The headline isn't fixedSize: when two lines of it don't fit over the line below (which is), it gets one and is cut short.
    const wraps = (text, o) => {
      let n = 1, line = '';
      for (const word of text.split(' ')) { const next = line ? line + ' ' + word : word; if (line && P.textWidth(next, o.size, wt(o.weight)) > room) { n++; line = word; } else line = next; }
      return n;
    };
    const tight = wraps(p.head, head) > 1 && 2 * P.lineHeight(11.5) + 2 + wraps(p.line, line) * P.lineHeight(9.5) > height - 18;
    return H({ spacing: 8, style: { padding: 9, background: face } },
      T(p.icon, { size: 24, nowrap: true }),
      V({ align: 'leading', spacing: 2, style: { flex: '0 1 auto', minWidth: 0 } },
        tight ? T(p.head, Object.assign({ lineLimit: 1, style: { width: room, flex: 'none' } }, head)) : T(noOrphan(p.head, head, room), head),
        T(noOrphan(p.line, line, room), line)),
      Spacer(),
      fr({ position: 'relative', height: 19, padding: '0 7px', background: face }, T(p.button, { size: 9.5, weight: 'semibold', color: '#000', nowrap: true }), stroke(P.rgb(0, 0, 0, 0.6), 1)));
  };
  P.artifacts.plagueMini = (a, t) => plagueMini(a.args[0], a.size ? a.size[0] : 290, a.size ? a.size[1] : 78);
  P.artifactMeta = P.artifactMeta || {};
  P.artifactMeta.plagueMini = (args) => ({ app: 'scareware-' + args[0], title: minis[args[0] % minis.length].title, size: [290, 78] });

  // ---- DexTransfer
  const transfers = [
    { share: '85% of marine species', line: "An ice age, then a sudden thaw. Send them over, I'll take very good care of them.", cause: 'End of the Ordovician · 445 million years ago',
      going: [['dex-brachiopod', 'Lamp Shells', 'most'], ['dex-trilobite', 'Trilobites', 'many'], ['dex-graptolite', 'Graptolites', 'nearly all'], ['dex-conodont', 'Conodonts', 'many']] },
    { share: '90% of marine species, 70% of land vertebrates', line: 'Siberia has been erupting for a million years. This is my largest transfer yet!', cause: 'End of the Permian · 252 million years ago',
      going: [['dex-trilobite', 'Trilobites', 'all, for good'], ['dex-coral', 'Horn Corals', 'all'], ['dex-blastoid', 'Blastoids', 'all'], ['dex-synapsid', 'Synapsids', 'most'], ['dex-griffinfly', 'Giant Insects', 'all']] },
  ];
  const vacancies = [
    ['Fish with jaws: the seas are yours', 'Reefs: rebuilding, new management', 'Plants: try the land'],
    ['Archosaurs: dinosaurs start here', 'A few small synapsids: become mammals', 'Recovery time: about 10 million years'],
  ];
  P.artifacts.dexTransfer = (a, t) => {
    const stage = Math.min(a.args[0], 1), W = a.size[0];
    const teal = P.arr(Dex.teal), navy = Dex.navy;
    const e = transfers[stage], pressed = t > 0.5, gone = smooth(t, 0.55, 0.85);
    const n = e.going.length > 4 ? 5 : 4, cw = (W - 24 - 6 * (n - 1)) / n;
    const after = vacancies[stage], shown = smooth(t, 0.82, 0.9);
    return V({ spacing: 9, style: { background: linear('180deg', [0.16, 0.66, 0.75], [0.05, 0.42, 0.55]) } },
      div({ height: 56, alignSelf: 'stretch', flex: 'none', overflow: 'hidden' }, photo('cambrian-go', { width: W, height: W * 1.5 }, { fit: 'stretch' })),
      H({ align: 'top', spacing: 8, style: { padding: '0 12px', alignSelf: 'stretch' } },
        div({ position: 'relative', width: 60, height: 60, flex: 'none' }, photo('dex-professor', { width: 60, height: 60, borderRadius: 30 }), stroke('#fff', 2.5, 30)),
        V({ align: 'leading', spacing: 2, style: { padding: 8, flex: '1 1 0', minWidth: 0, borderRadius: 11, background: '#fff' } },
          T('PROFESSOR EXTINCTION', { size: 8.5, weight: 'heavy', design: 'rounded', color: teal }),
          T(pressed && gone >= 1 ? "Wonderful. You won't be seeing these again. Lots of vacancies now!" : e.line, { size: 10.5, weight: 'medium', design: 'rounded', color: navy }))),
      V({ spacing: 2, style: { padding: '0 12px' } },
        T(`Transfer ${e.share}?`, { size: 13.5, weight: 'heavy', design: 'rounded', color: '#fff', align: 'center', style: { top: 0 } }),
        T(e.cause, { size: 9, weight: 'semibold', design: 'rounded', color: P.white(1, 0.8) })),
      div({ display: 'grid', gridTemplateColumns: `repeat(${n}, ${cw}px)`, gap: 6, padding: '0 12px', alignSelf: 'stretch', flex: 'none' },
        e.going.map((c, k) => {
          const out = P.clamp(gone * e.going.length - k, 0, 1);
          return div({ position: 'relative' },
            out > 0 ? div({ position: 'absolute', inset: 0, opacity: out, color: P.white(1, 0.75), display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 2 },
              Sym('plus', { size: 13, weight: 'heavy', style: { position: 'relative', top: 0.5 } }), T('VACANT', { size: 7.5, weight: 'heavy', design: 'rounded', nowrap: true, style: { top: 0 } }),
              dashed(cw, 9, 5 + 46 + 1 + P.lineHeight(8.5) + 1 + P.lineHeight(7.5) + 5)) : null,
            // (SwiftUI's opacity fades each layer on its own, not the card as one picture: the creature's white square
            // and the tick show against the fading card.)
            V({ spacing: 1, style: { position: 'relative', padding: '5px 2px', borderRadius: 9, background: P.white(1, 1 - out), alignItems: 'center', transform: `translateY(${-30 * out}px) scale(${1 - 0.5 * out})` } },
              photo(c[0], { alignSelf: 'stretch', height: 46, opacity: 1 - out }, { fit: 'fit' }),
              T(c[1], { size: 8.5, weight: 'bold', design: 'rounded', color: navy, lineLimit: 1, minScale: 0.7, fitWidth: cw - 4, opacity: 1 - out }),
              T(c[2], { size: 7.5, weight: 'medium', design: 'rounded', color: P.rgb(0.8, 0.25, 0.2), nowrap: true, opacity: 1 - out }),
              div({ position: 'absolute', right: 3, top: 3, borderRadius: 99, background: P.white(1, 1 - out) }, Sym('checkmark.circle.fill', { size: 11, color: teal, style: { opacity: 1 - out } }))));
        })),
      V({ align: 'leading', spacing: 4, style: { padding: 9, margin: '0 12px', alignSelf: 'stretch', borderRadius: 11, background: '#fff', opacity: shown, transform: `translateY(${8 * (1 - shown)}px)` } },
        T('NOW HIRING', { size: 8.5, weight: 'heavy', design: 'rounded', color: teal }),
        after.map((line) => H({ align: 'firstTextBaseline', spacing: 5.5 },
          Sym('sparkles', { size: 8, color: P.sys('orange'), style: { marginBottom: -1.5 } }),
          T(line, { size: 10, weight: 'medium', design: 'rounded', color: navy })))),
      Spacer(),
      T('You will receive:  🍬 0 Candy.   This cannot be undone.', { size: 9.5, weight: 'semibold', design: 'rounded', color: P.white(1, 0.9) }),
      fr({ position: 'relative', width: 180, height: 34, borderRadius: 17, marginBottom: 12, background: gone >= 1 ? P.white(0.5) : P.rgb(0.9, 0.25, 0.25), transform: t > 0.47 && t < 0.53 ? 'scale(0.94)' : null, clipPath: 'inset(-3px 0px)' },   // (the app's picture has the outline cut off flat at the sides)
        stroke('#fff', 2, 17),
        T(gone >= 1 ? 'TRANSFERRED' : 'TRANSFER', { size: 13, weight: 'heavy', design: 'rounded', color: '#fff', nowrap: true, style: { position: 'relative' } })));
  };
  /// RoundedRectangle(cornerRadius: r).stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) over the whole of its (positioned) parent.
  function dashed(width, r, height) {
    const w = width, h = height || 0;
    // The outline as a path that starts where SwiftUI's does, so the dashes fall in the same places.
    const seg = {
      top: `L${w - r} 0A${r} ${r} 0 0 1 ${w} ${r}`, right: `L${w} ${h - r}A${r} ${r} 0 0 1 ${w - r} ${h}`,
      bottom: `L${r} ${h}A${r} ${r} 0 0 1 0 ${h - r}`, left: `L0 ${r}A${r} ${r} 0 0 1 ${r} 0`,
    };
    const starts = { tl: [`M${r} 0`, 'top', 'right', 'bottom', 'left'], tm: [`M${w / 2} 0`, 'top', 'right', 'bottom', 'left', `L${w / 2} 0`], rm: [`M${w} ${h / 2}`, 'right', 'bottom', 'left', 'top', `L${w} ${h / 2}`],
      bm: [`M${w / 2} ${h}`, 'bottom', 'left', 'top', 'right', `L${w / 2} ${h}`], lm: [`M0 ${h / 2}`, 'left', 'top', 'right', 'bottom', `L0 ${h / 2}`], tr: [`M${w} ${r}`, 'right', 'bottom', 'left', 'top'], br: [`M${w - r} ${h}`, 'bottom', 'left', 'top', 'right'], bl: [`M0 ${h - r}`, 'left', 'top', 'right', 'bottom'] };
    const d = starts.rm.map((k) => seg[k] || k).join('');
    return P.el('div', { style: { position: 'absolute', inset: 0, pointerEvents: 'none' }, html:
      `<svg width="${w}" height="${h}" style="position:absolute;left:0;top:0;overflow:visible"><path d="${d}" fill="none" stroke="rgba(255,255,255,0.6)" stroke-width="1.5" stroke-dasharray="4 3"/></svg>` });
  }

  // The app's pictures of these windows (build/web-ref/art) have macOS's font smoothing in their text: slightly
  // heavier strokes than the page's default (antialiased) gives. Every window here matches better with it.
  for (const name of ['ledger', 'workAnniversary', 'airQuality', 'stepCounter', 'relativeMatch', 'launchSlide', 'farmingPaywall', 'oracleConsole', 'closedPlace',
    'revolutionShows', 'toolCatalog', 'creatureDex', 'plaguePopup', 'newtonLecture', 'landPayment', 'plagueMini', 'dexTransfer']) {
    const make = P.artifacts[name];
    P.artifacts[name] = (a, t) => { const node = make(a, t); node.style.webkitFontSmoothing = 'subpixel-antialiased'; return node; };
  }
  P.views.plagueMini = (n, t) => P.artifacts.plagueMini({ args: [n] }, t);

  // ---- what other files read
  P.x.PlagueMini = { all: minis };
  P.x.CreatureDex = { creatures, images: creatures.map((c) => c.key).concat(['cambrian-go']) };
  P.x.DexTransfer = { events: transfers, vacancies, images: ['dex-professor', 'cambrian-go'].concat(...transfers.map((e) => e.going.map((g) => g[0]))) };
  P.x.RevolutionShows = { shows, images: shows.map((s) => s.key) };
  P.x.ToolCatalog = { families, images: families.map((f) => f.key) };
  P.x.NewtonLecture = { images: ['newton-lecture'] };
  // (So pictures a later moment shows are already loaded when it comes.)
  for (const key of [...P.x.CreatureDex.images, ...P.x.DexTransfer.images, ...P.x.RevolutionShows.images, ...P.x.ToolCatalog.images, 'newton-lecture', 'stromatolites', 'dimetrodon', 'tikal']) P.asset('img/' + key + '.jpg');
})();
