// CosmicParodyApps3.swift: a spreadsheet, a work anniversary, an air-quality alert, a step counter, a flight
// tracker, a slides app, a subscription offer, a database console, a closed place, a
// streaming service, a tool catalogue, a stone-tool first-person shooter (OLDUVAI), a creature-collecting game (Cambréon GO, and its transfers), scareware, a lecture,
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
    const W = (a.size ? a.size[0] : 360) - 36;   // (360 wide on the desk; wider on its own, as coalAir)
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

  // The coal forests' reading on its own (as artifact.html draws it, or anything else asking for the `coalAir` window):
  // the same window at its last stage, oxygen climbing from today's 21% at the start of the Carboniferous to its peak.
  // On the desk the Air Quality window that opened at the Great Oxidation is carried here instead (Scenes.air).
  P.artifacts.coalAir = (a, t) => P.artifacts.airQuality(Object.assign({}, a, { ago: 358e6 - 22e6 * smooth(t, 0.05, 0.6), opening: true }), t);

  // ---- StepCounter
  // Tiktaalik's day: four steps out of a shallow stream onto the mud, on the ring and on the map of the walk, a chart
  // of steps by period (the first ever, in the Devonian), and the badges for what made the steps possible, each earned
  // in turn. The record comes up once the fourth step is down.
  P.artifacts.stepCounter = (a, t) => {
    const walked = 4 * smooth(t, 0.15, 0.75), steps = Math.floor(walked + 0.3), ink = P.white(1, 0.5), red = P.rgb(1, 0.2, 0.35);
    const card = (style, ...kids) => V(Object.assign({ align: 'leading', spacing: 4, style: Object.assign({ padding: 8, borderRadius: 10, background: P.white(1, 0.1), minWidth: 0 }, style) }), ...kids);
    // The walk: water at the left, the mud flat at the right, the prints going up the bank, and where it is now.
    const map = P.Canvas(184, 112, (c, w, h) => {
      c.fillStyle = '#3b2a1a'; c.fillRect(0, 0, w, h);
      c.fillStyle = 'rgba(120,90,55,0.35)'; for (let k = 0; k < 40; k++) c.fillRect((k * 37) % w, (k * 53) % h, 2, 1);   // (grit)
      const shore = (y) => 56 + 10 * Math.sin(y / 16) + 4 * Math.sin(y / 5);
      c.beginPath(); c.moveTo(0, 0); for (let y = 0; y <= h; y += 2) c.lineTo(shore(y), y); c.lineTo(0, h); c.closePath();
      const g = c.createLinearGradient(0, 0, 60, 0); g.addColorStop(0, '#1d4f7a'); g.addColorStop(1, '#2f77a8'); c.fillStyle = g; c.fill();
      c.strokeStyle = 'rgba(255,255,255,0.35)'; c.lineWidth = 1; c.beginPath(); for (let y = 0; y <= h; y += 2) (y ? c.lineTo : c.moveTo).call(c, shore(y) + 1, y); c.stroke();
      // The route, as far as it's gone: from the water, up the bank, to where it stops.
      const path = [[21, 80], [58, 70], [94, 62], [126, 54], [156, 46]];
      const along = Math.min(path.length - 1, walked);
      c.setLineDash([3, 3]); c.strokeStyle = red; c.lineWidth = 2; c.beginPath(); c.moveTo(path[0][0], path[0][1]);
      for (let k = 1; k <= Math.ceil(along); k++) { const f = Math.min(1, along - (k - 1)), p0 = path[k - 1], p1 = path[k]; c.lineTo(p0[0] + (p1[0] - p0[0]) * f, p0[1] + (p1[1] - p0[1]) * f); }
      c.stroke(); c.setLineDash([]);
      // A print for each step down: a pair, left fin and right.
      c.fillStyle = 'rgba(255,235,210,0.8)';
      for (let k = 1; k <= steps; k++) { const [x, y] = path[k]; c.beginPath(); c.ellipse(x - 2, y - 4, 2.2, 1.4, -0.3, 0, 2 * Math.PI); c.ellipse(x + 2, y + 4, 2.2, 1.4, -0.3, 0, 2 * Math.PI); c.fill(); }
      const k = Math.floor(along), f = along - k, p0 = path[k], p1 = path[Math.min(path.length - 1, k + 1)], at = [p0[0] + (p1[0] - p0[0]) * f, p0[1] + (p1[1] - p0[1]) * f];
      c.fillStyle = '#fff'; c.beginPath(); c.arc(at[0], at[1], 4.5, 0, 2 * Math.PI); c.fill(); c.fillStyle = red; c.beginPath(); c.arc(at[0], at[1], 3, 0, 2 * Math.PI); c.fill();
      c.font = `600 7.5px ${P.family('default')}`; c.fillStyle = 'rgba(255,255,255,0.75)'; c.textBaseline = 'top';
      c.fillText('STREAM', 5, 5); c.textAlign = 'right'; c.fillText('MUD FLAT', w - 5, 5);
      c.textAlign = 'left'; c.textBaseline = 'bottom'; c.fillStyle = 'rgba(255,255,255,0.55)'; c.fillText(`${(walked * 0.3).toFixed(1)} m`, w - 34, h - 4);
    }, { borderRadius: 8 });
    // Steps by period: nothing on land with a backbone in the Cambrian, the Ordovician or the Silurian.
    const periods = [['Cambrian', 0], ['Ordovician', 0], ['Silurian', 0], ['Devonian', steps]];
    const chart = card({ alignSelf: 'stretch', padding: '7px 9px' },
      H({ style: { alignSelf: 'stretch' } }, T('Steps by period', { size: 9.5, weight: 'semibold', color: P.white(1, 0.8) }), Spacer(), T('vertebrates, on land', { size: 8.5, color: ink })),
      H({ spacing: 6, align: 'bottom', style: { alignSelf: 'stretch', height: 40 } },
        periods.map(([name, n]) => V({ spacing: 2, style: { flex: '1 1 0', minWidth: 0 } },
          Spacer(),
          div({ alignSelf: 'stretch', height: n ? 4 + 22 * n / 4 : 2, borderRadius: 2, background: n ? red : P.white(1, 0.2) }),
          T(name + (n ? ` · ${n}` : ' · 0'), { size: 8, color: n ? '#fff' : ink, nowrap: true, digits: true })))));
    // The badges: the parts the walk needed, each earned as the walk gets to it.
    const badges = [['wind', 'First lungful', 'Air, gulped at the surface', 0.1], ['hand.raised', 'Wrists unlocked', 'Fin bones that bend, and push up', 0.32], ['eye.fill', 'Neck turned', 'Head moves without the body', 0.54]];
    const badgeRow = H({ spacing: 6, style: { alignSelf: 'stretch', alignItems: 'stretch' } },
      badges.map(([sym, name, note, at]) => {
        const got = smooth(t, at, at + 0.06);
        return card({ flex: '1 1 0', padding: '6px 7px', spacing: 2, background: P.white(1, 0.06 + 0.06 * got) },
          H({ spacing: 5 },
            fr({ width: 20, height: 20, borderRadius: 10, background: got > 0.5 ? P.sys('green') : P.white(1, 0.15) }, Sym(got > 0.5 ? sym : 'lock.fill', { size: 10, color: got > 0.5 ? '#000' : ink })),
            T(name, { size: 8.5, weight: 'semibold', color: got > 0.5 ? '#fff' : ink, lineLimit: 2, style: { flex: '1 1 0', minWidth: 0 } })),
          T(got > 0.5 ? note : 'Locked', { size: 7.5, color: ink, lineLimit: 2 }));
      }));
    const record = steps >= 4;
    return V({ spacing: 8, style: { padding: 16, background: '#000' } },
      H({ style: { alignSelf: 'stretch' } }, T('Activity', { size: 19, weight: 'bold', color: '#fff' }), Spacer(), T('Tiktaalik · 375 Ma', { size: 10.5, color: ink })),
      H({ spacing: 12, style: { alignSelf: 'stretch' } },
        fr({ width: 112, height: 112, position: 'relative' },
          P.Canvas(124, 124, (c) => {
            c.lineWidth = 12;
            c.strokeStyle = P.sys('red', 0.2); c.beginPath(); c.arc(62, 62, 54, 0, Math.PI * 2); c.stroke();
            c.strokeStyle = red; c.lineCap = 'round'; c.beginPath();
            c.arc(62, 62, 54, -Math.PI / 2, -Math.PI / 2 + ((steps / 4) * 0.04 + 0.002) * Math.PI * 2); c.stroke();
          }, { position: 'absolute', left: -6, top: -6 }),
          V({ spacing: 0, style: { position: 'relative' } },
            T(String(steps), { size: 40, weight: 'bold', design: 'rounded', color: '#fff', nowrap: true, style: { top: 0 } }),
            T('STEPS', { size: 9, weight: 'semibold', color: P.white(1, 0.6), nowrap: true }),
            T('Goal: 10,000', { size: 8, color: ink, nowrap: true }))),
        V({ spacing: 0, style: { flex: '1 1 0', minWidth: 0, alignItems: 'stretch' } }, map)),
      record ? H({ spacing: 8, style: { padding: '7px 10px', alignSelf: 'stretch', borderRadius: 10, background: P.white(1, 0.1), opacity: smooth(t, 0.72, 0.78) } },
        Sym('trophy.fill', { color: P.sys('yellow'), wider: -0.5 }),
        V({ align: 'leading', spacing: 1, style: { flex: '1 1 0', minWidth: 0 } },
          T('New record: most steps by a vertebrate', { size: 11, weight: 'semibold', color: '#fff' }),
          T('Previous record: 0. Achieved with fins, wrists, a neck and lungs.', { size: 9.5, color: P.white(1, 0.65) }))) : chart,
      badgeRow,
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
    return V({ spacing: 11, style: { padding: 20, paddingTop: 0, background: linear('180deg', [0.16, 0.25, 0.13], [0.1, 0.16, 0.1]) } },
      // (Its picture, paywall-hero.jpg, fading into the page below it.)
      div({ position: 'relative', alignSelf: 'stretch', height: 150, margin: '0 -20px -24px', flex: 'none' },
        P.Img('paywall-hero', { style: { position: 'absolute', inset: 0 } }),
        div({ position: 'absolute', inset: 0, background: 'linear-gradient(180deg, rgba(41,64,33,0) 45%, rgb(41,64,33) 100%)' })),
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
  // ---- McMastodon-Carve: the tool catalogue (the Homo sapiens chapter)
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


  // ---- OLDUVAI: a 1990s first-person shooter, one level per new kind of stone tool in the hominins' chapter (pictures:
  // fps-*.png, pixel art at a true low resolution). args[0] is how many kinds of tool there are by then (families above);
  // each level hands you the newest.
  const Fps = {
    levels: {
      2: { map: 'E1M1: LOMEKWI 3', when: '3.3 MILLION YEARS AGO', weapon: 'hammerstone', foe: 'hyena', face: 1, era: '3.3 MA',
        got: 'You got the HAMMERSTONE! (and a sharp flake)', after: 'The hyena backs off. You got MARROW! +25 health' },
      4: { map: 'E1M2: KOKISELEI', when: '1.76 MILLION YEARS AGO', weapon: 'handaxe', foe: 'sabretooth', face: 2, era: '1.76 MA',
        got: 'You got the HANDAXE! No upgrades for 1.5 million years', after: 'The sabre-tooth gives up. You got MEAT!' },
    },
    tools: ['hammerstone', 'flake', 'chopper', 'handaxe', 'levallois', 'point', 'needle'],
  };
  Fps.searchText = ['OLDUVAI', 'HEALTH', 'AMMO', 'ARMS', 'ERA', 'FOOD', ...Object.values(Fps.levels).flatMap((l) => [l.map, l.when, l.got, l.after])];
  /// The game's font: 5 x 7 pixel capitals, digits and a little punctuation, a row of bits per line.
  const pixFont = {
    A: '01110,10001,10001,11111,10001,10001,10001', B: '11110,10001,10001,11110,10001,10001,11110', C: '01110,10001,10000,10000,10000,10001,01110',
    D: '11110,10001,10001,10001,10001,10001,11110', E: '11111,10000,10000,11110,10000,10000,11111', F: '11111,10000,10000,11110,10000,10000,10000',
    G: '01110,10001,10000,10111,10001,10001,01111', H: '10001,10001,10001,11111,10001,10001,10001', I: '01110,00100,00100,00100,00100,00100,01110',
    J: '00111,00010,00010,00010,00010,10010,01100', K: '10001,10010,10100,11000,10100,10010,10001', L: '10000,10000,10000,10000,10000,10000,11111',
    M: '10001,11011,10101,10101,10001,10001,10001', N: '10001,10001,11001,10101,10011,10001,10001', O: '01110,10001,10001,10001,10001,10001,01110',
    P: '11110,10001,10001,11110,10000,10000,10000', Q: '01110,10001,10001,10001,10101,10010,01101', R: '11110,10001,10001,11110,10100,10010,10001',
    S: '01111,10000,10000,01110,00001,00001,11110', T: '11111,00100,00100,00100,00100,00100,00100', U: '10001,10001,10001,10001,10001,10001,01110',
    V: '10001,10001,10001,10001,10001,01010,00100', W: '10001,10001,10001,10101,10101,10101,01010', X: '10001,10001,01010,00100,01010,10001,10001',
    Y: '10001,10001,10001,01010,00100,00100,00100', Z: '11111,00001,00010,00100,01000,10000,11111',
    0: '01110,10001,10011,10101,11001,10001,01110', 1: '00100,01100,00100,00100,00100,00100,01110', 2: '01110,10001,00001,00010,00100,01000,11111',
    3: '11111,00010,00100,00010,00001,10001,01110', 4: '00010,00110,01010,10010,11111,00010,00010', 5: '11111,10000,11110,00001,00001,10001,01110',
    6: '00110,01000,10000,11110,10001,10001,01110', 7: '11111,00001,00010,00100,01000,01000,01000', 8: '01110,10001,10001,01110,10001,10001,01110',
    9: '01110,10001,10001,01111,00001,00010,01100', '!': '00100,00100,00100,00100,00100,00000,00100', '(': '00010,00100,01000,01000,01000,00100,00010',
    ')': '01000,00100,00010,00010,00010,00100,01000', '+': '00000,00100,00100,11111,00100,00100,00000', '%': '11000,11001,00010,00100,01000,10011,00011',
    ':': '00000,01100,01100,00000,01100,01100,00000', '.': '00000,00000,00000,00000,00000,01100,01100', ',': '00000,00000,00000,00000,01100,00100,01000',
    "'": '01100,00100,01000,00000,00000,00000,00000', '-': '00000,00000,00000,11111,00000,00000,00000', '∞': '00000,00000,11011,10101,11011,00000,00000',
    ' ': '00000,00000,00000,00000,00000,00000,00000',
  };
  /// Text as the game draws it, in that font (in capitals), each of its pixels `k` points square, with a hard shadow
  /// one pixel down and to the right.
  const pixText = (text, k, color, o = {}) => {
    const chars = [...text.toUpperCase()].map((c) => (pixFont[c] || pixFont[' ']).split(','));
    const cols = chars.length * 6, rows = 8;
    return P.Canvas(cols * k, rows * k, (ctx) => {
      for (const [dx, dy, fill] of [[1, 1, '#000'], [0, 0, color]]) {
        ctx.fillStyle = fill;
        chars.forEach((g, n) => g.forEach((line, y) => { for (let x = 0; x < 5; x++) if (line[x] === '1') ctx.fillRect((n * 6 + x + dx) * k, (y + dy) * k, k, k); }));
      }
    }, Object.assign({ imageRendering: 'pixelated' }, o.style));
  };
  /// The level in 3D, the way the genre did it: drawn into a buffer of chunky pixels (a third of the window's
  /// resolution) and blown up. The sky is a panorama that turns as you turn; the ground is cast row by row, a dirt
  /// track through the grass that streams past as you walk; trees, grass, rocks and bones stand in the world as
  /// flat sprites, scaled by distance and fading into the haze, so the near ones slide past faster than the far ones.
  const Fps3d = {
    palettes: {
      1: { skyTop: [62, 92, 165], skyLow: [205, 196, 178], haze: [208, 182, 150], sun: [255, 244, 200], sunAt: 0.55, sunUp: 0.42, sunR: 0.06,
        cloud: [246, 242, 232], cloudShade: [196, 196, 205], far: [150, 122, 128], mid: [168, 128, 92],
        earth: [184, 108, 58], earth2: [166, 94, 50], crack: [118, 64, 34], grass: [214, 172, 82], grass2: [168, 120, 50],
        canopy: [104, 118, 52], canopy2: [66, 80, 34], trunk: [62, 42, 30], rock: [150, 132, 118], rock2: [102, 88, 78], bone: [236, 228, 208], birds: true },
      2: { skyTop: [96, 44, 70], skyLow: [246, 150, 70], haze: [226, 132, 74], sun: [255, 214, 120], sunAt: -0.2, sunUp: 0.07, sunR: 0.1,
        cloud: [246, 132, 78], cloudShade: [170, 70, 70], far: [128, 62, 70], mid: [104, 70, 52],
        earth: [156, 84, 48], earth2: [138, 72, 42], crack: [96, 52, 30], grass: [168, 160, 62], grass2: [100, 116, 42],
        canopy: [64, 104, 40], canopy2: [36, 66, 26], trunk: [52, 34, 26], rock: [140, 110, 96], rock2: [92, 70, 60], bone: null, birds: false },
    },
    hash: (a, b = 0) => { const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return v - Math.floor(v); },
    noise: (x, y = 0) => {
      const xi = Math.floor(x), yi = Math.floor(y), xf = x - xi, yf = y - yi, u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf), h = Fps3d.hash;
      return (h(xi, yi) * (1 - u) + h(xi + 1, yi) * u) * (1 - v) + (h(xi, yi + 1) * (1 - u) + h(xi + 1, yi + 1) * u) * v;
    },
    /// The track's centre line, x as a function of z (the world is metres, z ahead).
    path: (z) => 1.8 * Math.sin(z * 0.07) + 0.8 * Math.sin(z * 0.19 + 1),
    slope: (z) => 1.8 * 0.07 * Math.cos(z * 0.07) + 0.8 * 0.19 * Math.cos(z * 0.19 + 1),
    /// How far along the track you've walked by t: on until the creature is on you, then, once it's gone, on again.
    walked: (t) => 17 * smooth(t, 0, 0.55) + 4 * smooth(t, 0.76, 1.05),
    /// The things standing in the world, the same every time: [x, z, kind, size, seed].
    props: (level) => {
      const out = [];
      for (let i = 0; i < 170; i++) {
        const h = (k) => Fps3d.hash(i * 7.31 + level * 101, k), z = -6 + i * 0.5 + h(1) * 0.5, side = h(2) < 0.5 ? -1 : 1, r = h(3);
        const kind = r < 0.16 ? 'tree' : r < 0.62 ? 'tuft' : r < 0.82 ? 'rock' : r < 0.87 && level === 1 ? 'bones' : r < 0.9 ? 'tree' : 'tuft';
        const off = kind === 'tree' ? 3.5 + h(4) * 16 : kind === 'bones' ? 3 + h(4) * 6 : 1.4 + h(4) * 9;
        out.push([Fps3d.path(z) + side * off, z, kind, 0.75 + h(5) * 0.6, h(6)]);
      }
      return out;
    },
  };
  Fps3d.cache = {};
  /// A sprite's pixel at (u, v): u across (-0.5 to 0.5), v down (0 top to 1 at the ground); a colour, or null.
  Fps3d.sprite = (kind, u, v, s, pal) => {
    const n = Fps3d.noise, x = u + 0.5;
    if (kind === 'tree') {
      // An acacia: a flat, layered crown on a forked trunk, darker underneath.
      const lean = (1 - v) * (s - 0.5) * 0.12, cy = 0.2 + s * 0.05;
      const crown = (u * u) / 0.25 + ((v - cy) * (v - cy)) / (0.11 * 0.11) * (1 + 0.6 * n(u * 9, s * 30)) < 1;
      if (crown) return v > cy + 0.03 || n(u * 22, v * 30 + s * 9) < 0.28 ? pal.canopy2 : pal.canopy;
      const fork = v > cy && v < 0.55 && (Math.abs(u - lean - (0.55 - v) * 0.5) < 0.025 || Math.abs(u - lean + (0.55 - v) * 0.6) < 0.025);
      if (fork || (v >= 0.5 && Math.abs(u - lean) < 0.035)) return pal.trunk;
      return null;
    }
    if (kind === 'tuft') {
      // Blades of different heights, alternating light and dark.
      // (Each blade leans out from the middle and tapers to its tip.)
      const b = Math.floor(x * 7), lean = (b - 3) * 0.06 * (1 - v), bx = x * 7 - b - 0.5 + lean * 7;
      const top = 1 - (0.3 + 0.7 * Fps3d.hash(b, s * 40)) * (1 - Math.abs(u) * 1.3);
      return v > top && Math.abs(bx) < 0.18 + 0.3 * (v - top) / (1 - top) ? (b % 2 ? pal.grass : pal.grass2) : null;
    }
    if (kind === 'rock') {
      const d = (u * u) / 0.25 + ((v - 1) * (v - 1)) / 0.55;
      return d < 1 ? (v < 0.7 - u * 0.4 ? pal.rock : pal.rock2) : null;
    }
    if (kind === 'bones') {
      // A ribcage lying on its side: the spine along the top, the ribs curving down and back from it, the skull at one end.
      if ((u - 0.4) * (u - 0.4) / 0.008 + (v - 0.82) * (v - 0.82) / 0.025 < 1) return pal.bone;
      if (x > 0.84) return null;
      const spine = 0.35 + 0.25 * Math.pow((x - 0.45) / 0.45, 2);
      if (v > spine && v < spine + 0.09) return pal.bone;
      const down = (v - spine) / (1 - spine);
      if (down > 0 && x > 0.05 && x < 0.78) { const k = x * 7 - 0.6 * down * down; if (k - Math.floor(k) < 0.22 && down < 0.95) return pal.bone; }
      return null;
    }
    return null;
  };
  Fps3d.sizes = { tree: [5.2, 4.6], tuft: [0.8, 0.4], rock: [1.0, 0.55], bones: [2.2, 0.6] };
  /// Draws the scene into ctx (w x h points). cam: {x, z, yaw, bob}; foe: {img, x, z, height, down, hit} or null.
  Fps3d.draw = (ctx, w, h, level, cam, foe, t) => {
    const pal = Fps3d.palettes[level], RW = Math.round(w / 3), RH = Math.round(h / 3);
    const c = Fps3d.cache;
    if (!c.buf || c.buf.width !== RW || c.buf.height !== RH) { c.buf = document.createElement('canvas'); c.buf.width = RW; c.buf.height = RH; c.over = document.createElement('canvas'); c.over.width = RW; c.over.height = RH; }
    if (!c.props || c.level !== level) { c.props = Fps3d.props(level); c.level = level; }
    const F = RW * 0.75, hor = RH * 0.46 + cam.bob, camH = 0.95;
    const dx = Math.sin(cam.yaw), dz = Math.cos(cam.yaw), rx = dz, rz = -dx;
    const img = new ImageData(RW, RH), d = img.data;
    const mix = (a, b, f) => [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f];
    const set = (D, i, col) => { D[i] = col[0]; D[i + 1] = col[1]; D[i + 2] = col[2]; D[i + 3] = 255; };
    const fogAt = (dist) => Math.pow(Math.min(1, dist / 42), 1.4);
    // The sky, by angle: so it turns with you and doesn't move as you walk (it's at infinity).
    for (let y = 0; y < Math.ceil(hor) && y < RH; y++) {
      const e = (hor - y) / F;
      for (let x = 0; x < RW; x++) {
        const th = cam.yaw + Math.atan((x - RW / 2) / F);
        let col = mix(pal.skyLow, pal.skyTop, Math.min(1, e / 0.55));
        const sd = Math.hypot(th - pal.sunAt, e - pal.sunUp);
        if (sd < pal.sunR) col = pal.sun; else if (sd < pal.sunR * 2.6) col = mix(col, pal.sun, 0.35 * (1 - (sd - pal.sunR) / (pal.sunR * 1.6)));
        const cl = Fps3d.noise(th * 7, e * 22) * 0.7 + Fps3d.noise(th * 19, e * 50) * 0.3;
        if (e > 0.08 && e < 0.42 && cl > 0.66) col = cl > 0.72 ? pal.cloud : pal.cloudShade;
        // Far mountains, then nearer hills, then trees along the horizon.
        const far = 0.035 + 0.06 * Fps3d.noise(th * 2.2 + 5) * Fps3d.noise(th * 5 + 1);
        if (e < far) col = mix(pal.far, pal.haze, 0.35);
        const mid = 0.012 + 0.03 * Fps3d.noise(th * 6 + 11);
        if (e < mid) col = mix(pal.mid, pal.haze, 0.45);
        const tk = Math.floor(th * 30), tu = th * 30 - tk;
        if (Fps3d.hash(tk, level) < 0.18) {
          const ht = 0.02 + 0.015 * Fps3d.hash(tk, 3);
          if ((e > ht * 0.7 && e < ht && Math.abs(tu - 0.5) < 0.45) || (e < ht * 0.7 && Math.abs(tu - 0.5) < 0.06)) col = mix(pal.canopy2, pal.haze, 0.5);
        }
        if (pal.birds) for (let b = 0; b < 3; b++) {
          const ba = 0.9 + b * 0.5 + Math.cos(t * 3 + b * 2) * 0.12, be = 0.3 + b * 0.04 + Math.sin(t * 3 + b * 2) * 0.03;
          const bx = (th - ba) * F, by = (e - be) * F;
          if (Math.abs(by + Math.abs(bx) * 0.4) < 0.6 && Math.abs(bx) < 2.5) col = [40, 32, 30];
        }
        set(d, (y * RW + x) * 4, col);
      }
    }
    // The ground: each row a distance, each pixel a point on the plain.
    for (let y = Math.max(0, Math.ceil(hor)); y < RH; y++) {
      const dist = (camH * F) / (y - hor + 0.5), fog = fogAt(dist);
      for (let x = 0; x < RW; x++) {
        const u = (x - RW / 2) / F, wx = cam.x + dist * (dx + rx * u), wz = cam.z + dist * (dz + rz * u);
        const off = Math.abs(wx - Fps3d.path(wz)), g = off + (Fps3d.noise(wx * 0.6, wz * 0.6) - 0.5) * 2.2;
        let col;
        if (g > 1.6) {
          const blade = Fps3d.hash(Math.floor(wx * 7), Math.floor(wz * 2.5));
          col = blade < 0.5 ? pal.grass : pal.grass2;
          if (Fps3d.noise(wx * 0.3 + 40, wz * 0.3) < 0.3) col = mix(col, pal.earth, 0.4);
        } else {
          // Dry, cracked earth: a crazed pattern of slabs.
          // (The cells of a jittered grid: a crack wherever the nearest two cell centres are about as near as each other.)
          const cx = wx * 1.3, cz = wz * 1.3, ix = Math.floor(cx), iz = Math.floor(cz);
          let d1 = 9, d2 = 9, id = 0;
          for (let a = -1; a <= 1; a++) for (let b = -1; b <= 1; b++) {
            const px = ix + a + Fps3d.hash(ix + a, iz + b), pz = iz + b + Fps3d.hash(iz + b + 17, ix + a), dd = Math.hypot(cx - px, cz - pz);
            if (dd < d1) { d2 = d1; d1 = dd; id = Fps3d.hash(ix + a + 5, iz + b); } else if (dd < d2) d2 = dd;
          }
          col = id < 0.5 ? pal.earth : pal.earth2;
          if (d2 - d1 < 0.07 && dist < 16) col = pal.crack;
          if (g > 1.2 && Fps3d.hash(Math.floor(wx * 9), Math.floor(wz * 9)) < 0.3) col = pal.grass2;
        }
        set(d, (y * RW + x) * 4, mix(col, pal.haze, fog));
      }
    }
    // The sprites, far to near; the ones nearer than the creature go over it.
    const list = [];
    for (const [px, pz, kind, s, seed] of c.props) {
      const ox = px - cam.x, oz = pz - cam.z, depth = ox * dx + oz * dz, side = ox * rx + oz * rz;
      if (depth < 0.4 || depth > 45) continue;
      list.push({ depth, side, kind, s, seed });
    }
    list.sort((a, b) => b.depth - a.depth);
    const foeDepth = foe ? (foe.x - cam.x) * dx + (foe.z - cam.z) * dz : -1;
    const drawSprite = (D, sp) => {
      const [sw, sh] = Fps3d.sizes[sp.kind], sc = F / sp.depth, fog = fogAt(sp.depth);
      const cx = RW / 2 + sp.side * sc, bottom = hor + camH * sc, W = sw * sp.s * sc, H = sh * sp.s * sc;
      const x0 = Math.max(0, Math.floor(cx - W / 2)), x1 = Math.min(RW - 1, Math.ceil(cx + W / 2)), y0 = Math.max(0, Math.floor(bottom - H)), y1 = Math.min(RH - 1, Math.ceil(bottom));
      for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
        const col = Fps3d.sprite(sp.kind, (x + 0.5 - cx) / W, (y + 0.5 - (bottom - H)) / H, sp.seed, pal);
        if (col) set(D, (y * RW + x) * 4, mix(col, pal.haze, fog));
      }
    };
    for (const sp of list) if (!(foe && sp.depth < foeDepth)) drawSprite(d, sp);
    const bctx = c.buf.getContext('2d');
    bctx.putImageData(img, 0, 0);
    // The creature, standing on the ground where it is.
    if (foe && foe.img && foeDepth > 0.3) {
      const side = (foe.x - cam.x) * rx + (foe.z - cam.z) * rz, sc = F / foeDepth;
      const fh = foe.height * sc, fw = fh * foe.img.naturalWidth / foe.img.naturalHeight;
      const fx = RW / 2 + side * sc, fy = hor + camH * sc + foe.down * fh * 0.25;
      bctx.save(); bctx.globalAlpha = 1 - foe.down; bctx.imageSmoothingEnabled = false;
      bctx.translate(fx, fy); bctx.rotate(foe.down * 0.35);
      if (foe.hit) {
        if (!c.tint) c.tint = document.createElement('canvas');
        c.tint.width = foe.img.naturalWidth; c.tint.height = foe.img.naturalHeight;
        const tc = c.tint.getContext('2d'); tc.drawImage(foe.img, 0, 0); tc.globalCompositeOperation = 'source-atop'; tc.fillStyle = 'rgba(255,60,20,0.55)'; tc.fillRect(0, 0, c.tint.width, c.tint.height);
        bctx.drawImage(c.tint, -fw / 2, -fh, fw, fh);
      } else bctx.drawImage(foe.img, -fw / 2, -fh, fw, fh);
      bctx.restore();
      const near = list.filter((sp) => sp.depth < foeDepth);
      if (near.length) {
        const o = new ImageData(RW, RH);
        for (const sp of near) drawSprite(o.data, sp);
        c.over.getContext('2d').putImageData(o, 0, 0);
        bctx.drawImage(c.over, 0, 0);
      }
    }
    ctx.save(); ctx.imageSmoothingEnabled = false; ctx.drawImage(c.buf, 0, 0, w, h); ctx.restore();
  };
  P.artifacts.olduvai = (a, t) => {
    const count = Math.min(Math.max(a.args[0], 1), families.length), L = Fps.levels[count] || Fps.levels[2];
    const w = a.size[0], h = a.size[1], hud = 62, view = h - hud;
    const px = { imageRendering: 'pixelated' };
    // Where you are: walking the track (bobbing, looking about), turning to face the creature as it charges.
    const level = Object.keys(Fps.levels).indexOf(String(count)) + 1;
    const near = smooth(t, 0.08, 0.56), hit = t > 0.58, down = smooth(t, 0.6, 0.74);
    const z = Fps3d.walked(t), moving = (t > 0.005 && t < 0.55) || (t > 0.77 && t < 1.04), phase = z * 1.9;
    const look = 0.45 * Math.sin(t * 9) * (1 - smooth(t, 0.12, 0.3)) + 0.25 * Math.sin(t * 4 + 1) * smooth(t, 0.78, 0.9);
    const cam = { x: Fps3d.path(z), z, yaw: Math.atan(Fps3d.slope(z)) + look, bob: moving ? -Math.abs(Math.sin(phase)) * 1.6 : 0 };
    // The creature, out along the track ahead, weaving as it comes.
    const fz = z + 22 - 19.3 * near;
    const foe = down < 1 ? { img: P.picture('fps-' + L.foe + '.png'), x: Fps3d.path(fz) + Math.sin(t * 9) * 1.6 * (1 - near), z: fz,
      height: L.foe === 'hyena' ? 1.1 : 1.3, down, hit: hit && t < 0.64 } : null;
    const scene = P.Canvas(w, view, (ctx, cw, ch) => Fps3d.draw(ctx, cw, ch, level, cam, foe, t), { position: 'absolute', left: 0, top: 0 });
    // The weapon: swinging in an arc as you walk, then the strike.
    const strike = smooth(t, 0.5, 0.56) * (1 - smooth(t, 0.58, 0.66));
    const ws = view * 0.62, sway = moving ? Math.cos(phase / 2) * 14 : 0, lift = moving ? Math.abs(Math.sin(phase / 2)) * 9 : 0;
    const weapon = P.Img('fps-' + L.weapon + '.png', { fit: 'fit', position: 'center bottom', style: Object.assign({ position: 'absolute', left: w / 2 - ws / 2 + 60 + sway, top: view - ws + 14 + lift,
      width: ws, height: ws, transform: `translate(${-60 * strike}px, ${-50 * strike}px) rotate(${-25 * strike}deg)`, transformOrigin: '70% 100%' }, px) });
    const flash = hit && t < 0.63 ? div({ position: 'absolute', left: 0, top: 0, width: w, height: view, background: 'rgba(255,240,180,0.25)' }) : null;
    // Messages, top left, the way the genre does them; the level's name as it starts.
    const msg = (text, from, to) => t > from && t < to ? pixText(text, 1.5, P.rgb(1, 0.85, 0.3)) : null;
    const banner = 1 - smooth(t, 0.12, 0.18);
    // The bar along the bottom: ammo, health, the arms you've got, the face, food, the era.
    const box = (label, value, o = {}) => V({ spacing: 0, style: { width: o.w, height: hud - 10, flex: o.w ? 'none' : '1 1 0', justifyContent: 'center', background: 'linear-gradient(180deg, rgb(70,58,44), rgb(48,39,29))', boxShadow: 'inset 2px 2px 0 rgba(255,255,255,0.12), inset -2px -2px 0 rgba(0,0,0,0.5)' } },
      value, pixText(label, 1.25, P.rgb(0.85, 0.78, 0.6), { style: { marginTop: 3 } }));
    const big = (s) => pixText(s, 3, P.rgb(0.85, 0.12, 0.08));
    const health = Math.round(100 - 38 * smooth(t, 0.4, 0.56) + (count === 2 ? 25 * smooth(t, 0.78, 0.82) : 0));
    const food = (count === 2 ? 0 : 1) + (t > 0.78 ? 1 : 0);
    const arms = H({ spacing: 3, style: { flexWrap: 'wrap', width: 74, justifyContent: 'center' } }, Fps.tools.map((_, k) => pixText(String(k + 1), 1.75, k < count ? P.rgb(1, 0.85, 0.3) : P.rgb(0.45, 0.4, 0.33))));
    const hurt = t > 0.4 && t < 0.56 && Math.floor(t * 40) % 2 === 0;
    const face = div({ width: 52, height: hud - 10, flex: 'none', position: 'relative', overflow: 'hidden', background: '#000', boxShadow: 'inset 0 0 0 2px rgb(40,32,24)' },
      P.Img('fps-face' + L.face + '.png', { style: Object.assign({ position: 'absolute', inset: 0, filter: hurt ? 'sepia(1) hue-rotate(-50deg) saturate(5)' : null }, px) }));
    const bar = H({ spacing: 4, style: { position: 'absolute', left: 0, right: 0, bottom: 0, height: hud, padding: '0 5px', background: 'repeating-linear-gradient(90deg, rgb(92,78,60) 0 3px, rgb(84,70,54) 3px 6px)', borderTop: '2px solid rgb(30,24,18)' } },
      box('AMMO', big('∞'), { w: 86 }), box('HEALTH', big(health + '%'), { w: 100 }), box('ARMS', arms, { w: 84 }), face,
      box('FOOD', big(String(food)), { w: 100 }),
      box('ERA', pixText(L.era, 2.5, P.rgb(0.85, 0.12, 0.08))));
    return div({ position: 'relative', overflow: 'hidden', width: w, height: h, background: '#000' },
      scene, flash, weapon,
      V({ align: 'leading', spacing: 2, style: { position: 'absolute', left: 8, top: 6 } }, msg(L.got, 0.04, 0.45), msg(L.after, 0.74, 1.01)),
      banner > 0 ? V({ spacing: 4, style: { position: 'absolute', left: 0, right: 0, top: view * 0.3, opacity: banner } },
        pixText(L.map, 4, P.rgb(0.9, 0.15, 0.1)),
        pixText(L.when, 2, P.rgb(1, 0.85, 0.3))) : null,
      bar);
  };

  // ---- CreatureDex
  // In the order they're caught: four as the game opens, the trilobite (which then asks for the camera), three more
  // with the first vertebrates, and the last four in the Burgess Shale.
  const creatures = [
    ['dex-sponge', 'Vauxia', 'Sponge', 80, 'Does not move. Does not need to.'],
    ['dex-brachiopod', 'Lamp Shell', 'Brachiopod', 30, 'Two shells on a stalk. Filters the water for a living.'],
    ['dex-combjelly', 'Comb Jelly', 'Ctenophore', 40, 'Rows of beating combs that shimmer. Possibly the oldest animal line of all.'],
    ['dex-priapulid', 'Ottoia', 'Priapulid', 80, 'Lives in a burrow. Ambush predator. Occasional cannibal.'],
    ['dex-trilobite', 'Trilobite', 'Arthropod', 70, 'Armoured, with eyes of calcite crystal. Will be around for 270 million years.'],
    ['dex-pikaia', 'Pikaia', 'Chordate', 40, 'Has a rod down its back. Evolves into fish, and eventually you.'],
    ['dex-lobopodian', 'Aysheaia', 'Lobopodian', 50, 'A worm with legs. Cousin of the velvet worms.'],
    ['dex-anomalocaris', 'Anomalocaris', 'Arthropod kin', 380, 'Apex predator, the size of a house cat. Everything else here is prey.'],
    ['dex-wiwaxia', 'Wiwaxia', 'Mollusc kin', 50, 'A slug in scale armour with blades on top.'],
    ['dex-hallucigenia', 'Hallucigenia', 'Lobopodian', 30, 'First reconstructed upside down and back to front. Sorry.'],
    ['dex-opabinia', 'Opabinia', 'Arthropod kin', 70, 'Five eyes and a claw on a hose. The room laughed when it was first shown, in 1972.'],
    ['dex-marrella', 'Marrella', 'Arthropod', 20, 'The lace crab: the most common animal in the Burgess Shale.'],
  ].map(([key, name, kind, cp, about]) => ({ key, name, kind, cp, about }));
  // Cambréon GO: every screen the same size (350 x 525 inside, under a 22-point title bar), with the game's logo at its top. The creatures are
  // cut-out pictures (dex-*.png) standing on the map or glowing on a card.
  const Go = {
    ink: P.rgb(0.27, 0.4, 0.44), soft: P.rgb(0.27, 0.4, 0.44, 0.6), teal: P.rgb(0.2, 0.62, 0.6),
    green: 'linear-gradient(90deg, rgb(168, 226, 160), rgb(62, 198, 170))', bar: P.rgb(0.42, 0.85, 0.66),
    mint: 'linear-gradient(180deg, rgb(222, 243, 228), rgb(246, 251, 248) 45%, rgb(236, 248, 241))',
    logoW: 101, logoH: 64,
    // Where the wild ones stand on the map (their feet), round the player at (175, 352).
    spots: [[82, 300], [272, 322], [112, 432], [246, 440]],
    // Weight and length, for the creature's page.
    sizes: { 'dex-marrella': ['0.5 g', '0.02 m'], 'dex-trilobite': ['45 g', '0.05 m'], 'dex-opabinia': ['8 g', '0.06 m'], 'dex-hallucigenia': ['0.1 g', '0.02 m'] },
    cp: { 'dex-graptolite': 25, 'dex-conodont': 60, 'dex-coral': 90, 'dex-blastoid': 45, 'dex-synapsid': 410, 'dex-griffinfly': 230 },
  };
  const cutout = (key) => key + '.png';
  const abs = (style, ...kids) => div(Object.assign({ position: 'absolute' }, style), ...kids);
  /// The logo, centred at the top of every screen.
  const goLogo = (w) => photo('cambreon-logo.png', { position: 'absolute', left: (w - Go.logoW) / 2, top: 5, width: Go.logoW, height: Go.logoH, filter: 'drop-shadow(0 2px 3px rgba(0, 0, 0, 0.35))' }, { fit: 'fit' });
  const goText = (s, size, weight, color, o = {}) => T(s, Object.assign({ size, weight, design: 'rounded', color, nowrap: true }, o));
  /// A pill button, the game's green.
  const goButton = (label, width, o = {}) => fr({ width, height: 34, borderRadius: 17, background: o.off ? P.white(0.8) : o.outline ? '#fff' : Go.green, position: 'relative',
    boxShadow: o.outline ? `inset 0 0 0 1.5px ${P.rgb(0.24, 0.77, 0.66)}` : '0 1px 2px rgba(0,0,0,0.15)', transform: o.pressed ? 'scale(0.94)' : null },
    goText(label, 11.5, 'heavy', o.outline ? P.rgb(0.2, 0.66, 0.58) : '#fff', { tracking: 1 }));
  /// A creature in a list: its CP, the creature on a glow, its name and its health bar.
  const goCard = (key, name, cp, width, o = {}) => div({ position: 'relative', width, height: o.note ? 96 : 86, flex: 'none', borderRadius: 6, background: o.selected ? P.rgb(0.8, 0.92, 0.82) : null, opacity: o.opacity },
    V({ spacing: 0, style: { position: 'absolute', left: 0, top: 3, width } },
      H({ align: 'firstTextBaseline', spacing: 2 }, goText('CP', 8.5, 'heavy', Go.soft), goText(String(cp), 16, 'heavy', Go.ink)),
      div({ position: 'relative', width, height: 42, flex: 'none' },
        abs({ left: width / 2 - 24, top: -3, width: 48, height: 48, borderRadius: 24, background: 'radial-gradient(closest-side, rgba(110, 226, 236, 0.7), rgba(110, 226, 236, 0))' }),
        photo(cutout(key), { position: 'absolute', left: width / 2 - 21, top: 0, width: 42, height: 42 }, { fit: 'fit' })),
      goText(name, 11, 'bold', Go.ink, { lineLimit: 1, minScale: 0.75, fitWidth: width - 6, style: { marginTop: 2 } }),
      o.note ? goText(o.note, 8.5, 'bold', P.rgb(0.85, 0.3, 0.25), { style: { marginTop: 1 } })
        : div({ width: width * 0.55, height: 3, flex: 'none', marginTop: 3, borderRadius: 1.5, background: Go.bar })),
    o.badge ? abs({ right: 4, top: 4, padding: '1px 5px', borderRadius: 99, background: P.rgb(1, 0.78, 0.2) }, goText(o.badge, 7.5, 'black', '#fff')) : null,
    o.selected ? abs({ right: 4, top: 4, borderRadius: 99, background: '#fff' }, Sym('checkmark.circle.fill', { size: 12, color: Go.teal })) : null);
  /// The search field at the top of a list.
  const goSearch = (top, w) => fr({ position: 'absolute', left: 14, top, width: w - 28, height: 26, borderRadius: 13, background: P.rgb(0.86, 0.94, 0.88), gap: 5 },
    Sym('magnifyingglass', { size: 10, weight: 'bold', color: Go.ink }), goText('Search', 11, 'bold', Go.ink));
  /// The amber orb the game catches with (and its menu button).
  const goOrb = (size, style) => div(Object.assign({ position: 'absolute', width: size, height: size, borderRadius: size / 2,
    background: 'radial-gradient(circle at 35% 30%, rgb(255, 236, 160), rgb(244, 168, 40) 45%, rgb(170, 90, 10))',
    boxShadow: `0 0 0 ${size > 30 ? 3 : 1.5}px #fff, 0 2px 6px rgba(0,0,0,0.35)` }, style));

  /// args[0]: 0, the game opening and the first four catches; 2, a trilobite turns up and is caught; 3, three more; 1, the
  /// collection filling up to twelve.
  P.artifacts.creatureDex = (a, t) => {
    const stage = a.args[0], w = a.size[0], h = a.size[1];
    if (stage === 1) return goCollection(w, h, t);
    return goMap(w, h, t, stage === 0 ? { from: 0, to: 4, splash: true } : stage === 2 ? { from: 4, to: 5, start: 0.3, appeared: true } : { from: 5, to: 8 });
  };

  /// The map: the player on the Cambrian sea floor, catching what's about. (First the loading screen.)
  function goMap(w, h, t, o) {
    const f = o.from + (o.to - o.from) * smooth(t, o.start || (o.splash ? 0.17 : 0.06), 0.97), caught = Math.min(Math.floor(f), o.to), u = f - caught;
    const kids = [photo('cambreon-map', { position: 'absolute', left: 0, top: 0, width: w, height: h }),
      abs({ left: 0, top: 0, width: w, height: 100, background: 'linear-gradient(180deg, rgba(8, 20, 60, 0.6), rgba(8, 20, 60, 0))' })];
    // The wild ones: the next three not yet caught, each in its ring.
    // (Not the trilobite while the game is opening: it turns up on its own, next.)
    const wild = [];
    for (let k = caught; wild.length < 3 && k < 12; k++) if (!(o.to === 4 && k === 4)) wild.push(k);
    for (const k of wild) {
      const [x, y] = Go.spots[k % 4], c = creatures[k], now = k === caught;
      const shrink = now ? smooth(u, 0.58, 0.72) : 0, arrive = k === wild[2] && caught < o.to ? smooth(u, 0.85, 1) : 1;
      kids.push(abs({ left: x - 29, top: y - 11, width: 58, height: 22, borderRadius: '50%', border: '2px solid rgba(255,255,255,0.85)', background: 'rgba(255,255,255,0.18)', opacity: arrive * (1 - smooth(u, 0.7, 0.8) * (now ? 1 : 0)) }));
      if (now && u > 0.1 && u < 0.6) {
        // The target ring closing in on it.
        const r = 26 - 14 * smooth(u, 0.1, 0.55), col = u < 0.3 ? 'rgb(120, 230, 90)' : u < 0.45 ? 'rgb(250, 210, 60)' : 'rgb(250, 120, 60)';
        kids.push(abs({ left: x - r, top: y - 20 - r, width: 2 * r, height: 2 * r, borderRadius: r, border: `2.5px solid ${col}` }));
      }
      kids.push(photo(cutout(c.key), { position: 'absolute', left: x - 24, top: y - 44, width: 48, height: 44, opacity: arrive * (1 - shrink), transform: `scale(${1 - 0.8 * shrink})`, transformOrigin: '50% 60%', filter: 'drop-shadow(0 3px 2px rgba(0,0,0,0.3))' }, { fit: 'fit', position: 'center bottom' }));
      if (now && u > 0.42 && u < 0.92) {
        // The orb: thrown from the bottom, it takes the creature in, wobbles and clicks shut.
        const fly = smooth(u, 0.42, 0.58), ox = P.mix(175, x, fly), oy = P.mix(h - 46, y - 20, fly) - 70 * Math.sin(Math.PI * fly);
        const wobble = u > 0.72 ? Math.sin((u - 0.72) * 60) * 14 * (1 - smooth(u, 0.82, 0.88)) : 0;
        kids.push(goOrb(18, { left: ox - 9, top: oy - 9, transform: `rotate(${wobble}deg)`, opacity: 1 - smooth(u, 0.88, 0.92) }));
      }
      if (now && u > 0.86) {
        const s = smooth(u, 0.86, 0.98);
        for (let j = 0; j < 5; j++) {
          const ang = (j / 5) * 2 * Math.PI - Math.PI / 2;
          kids.push(abs({ left: x + Math.cos(ang) * 22 * s - 4, top: y - 20 + Math.sin(ang) * 22 * s - 4, opacity: 1 - s }, Sym('sparkles', { size: 8, color: P.rgb(1, 0.9, 0.4) })));
        }
      }
    }
    // The player.
    kids.push(abs({ left: 175 - 22, top: 346, width: 44, height: 12, borderRadius: '50%', background: 'rgba(0, 10, 40, 0.35)' }),
      photo('cambreon-player.png', { position: 'absolute', left: 175 - 19, top: 352 - 98, width: 38, height: 100 }, { fit: 'fit', position: 'center bottom' }));
    // "Gotcha!", over the map's top, after each catch.
    // (Or, as one turns up, that it has. The last catch's stays: it's what the window shows once it's done.)
    const toast = u > 0.9 ? caught : caught > o.from && (u < 0.4 || caught === o.to) ? caught - 1 : -1;
    const banner = (text, opacity) => fr({ position: 'absolute', left: 0, top: 104, width: w, opacity },
      div({ padding: '4px 11px', borderRadius: 99, background: 'rgba(30, 40, 70, 0.72)' }, goText(text, 11, 'bold', '#fff')));
    if (toast >= 0) kids.push(banner(`Gotcha! ${creatures[toast].name} was caught!`, u > 0.9 ? smooth(u, 0.9, 0.95) : caught === o.to ? 1 : 1 - smooth(u, 0.32, 0.4)));
    else if (o.appeared && t < 0.3) kids.push(banner(`A wild ${creatures[o.from].name} appeared!`, smooth(t, 0.04, 0.08) * (1 - smooth(t, 0.24, 0.29))));
    // The buttons: night (top right), the player and their level (bottom left), the menu orb, what's nearby.
    kids.push(fr({ position: 'absolute', right: 10, top: 82, width: 30, height: 30, borderRadius: 15, background: 'rgba(30, 40, 80, 0.55)' }, Sym('moon.stars.fill', { size: 13, color: P.rgb(0.95, 0.92, 0.7) })),
      fr({ position: 'absolute', right: 10, top: 120, width: 30, height: 30, borderRadius: 15, background: 'rgba(255, 255, 255, 0.85)' }, Sym('globe', { size: 14, color: Go.teal })),
      div({ position: 'absolute', left: 12, bottom: 36, width: 46, height: 46, borderRadius: 23, overflow: 'hidden', background: 'rgba(120, 200, 220, 0.55)', boxShadow: '0 0 0 2px #fff' },
        photo('cambreon-player.png', { position: 'absolute', left: -6, top: 3, width: 58, height: 151 }, { fit: 'fit', position: 'center top' })),
      abs({ left: 12, bottom: 14, width: 120 },
        goText(String(5 + caught), 15, 'heavy', '#fff', { style: { textShadow: '0 1px 2px rgba(0,0,0,0.6)' } }),
        goText('BurgessShale', 9, 'bold', '#fff', { style: { textShadow: '0 1px 2px rgba(0,0,0,0.6)' } })),
      goOrb(46, { left: 175 - 23, bottom: 18 }),
      H({ spacing: 3, style: { position: 'absolute', right: 10, bottom: 18, padding: '3px 7px', borderRadius: 10, background: 'rgba(255, 255, 255, 0.88)' } },
        [3, 4, 5].map((d) => creatures[Math.min(11, caught + d)]).map((c) => photo(cutout(c.key), { width: 22, height: 22, filter: 'brightness(0) opacity(0.55)' }, { fit: 'fit' }))));
    kids.push(goLogo(w));
    // The loading screen, as the game opens.
    const splash = o.splash ? 1 - smooth(t, 0.1, 0.15) : 0;
    if (splash > 0) kids.push(div({ position: 'absolute', left: 0, top: 0, width: w, height: h, opacity: splash },
      photo('cambreon-splash', { position: 'absolute', left: 0, top: 0, width: w, height: h }),
      photo('cambreon-logo.png', { position: 'absolute', left: 35, top: 120, width: 280, height: 177, filter: 'drop-shadow(0 4px 8px rgba(0, 0, 0, 0.5))' }, { fit: 'fit' }),
      fr({ position: 'absolute', left: 30, bottom: 26, width: w - 60 },
        goText('Remember to be alert at all times. Stay aware of your surroundings: Anomalocaris is.', 10, 'semibold', P.white(1, 0.85), { nowrap: false, align: 'center' }))));
    return div({ position: 'relative', overflow: 'hidden', width: w, height: h }, kids);
  }

  /// The collection: everything caught, newest first, filling in; then the latest one's page.
  function goCollection(w, h, t) {
    const caught = 8 + Math.floor(4 * smooth(t, 0.06, 0.72)), cw = (w - 28 - 12) / 3;
    const list = creatures.slice(0, caught).reverse();
    const kids = [goLogo(w),
      H({ spacing: 0, style: { position: 'absolute', left: 0, top: 74, width: w, alignItems: 'flex-start' } },
        ['TAGS', 'CREATURES', 'EGGS'].map((s, k) => V({ spacing: 1, style: { flex: '1 1 0' } },
          goText(s, 11, 'heavy', k === 1 ? Go.ink : Go.soft, { tracking: 0.5 }),
          goText(k === 1 ? `${caught} / 12` : k === 2 ? '3 / 9' : ' ', 9.5, 'bold', k === 1 ? Go.ink : Go.soft),
          k === 1 ? div({ width: 84, height: 2, flex: 'none', marginTop: 2, borderRadius: 1, background: Go.ink }) : null))),
      goSearch(114, w),
      div({ position: 'absolute', left: 14, top: 148, display: 'grid', gridTemplateColumns: `repeat(3, ${cw}px)`, gap: 6 },
        list.map((c, k) => goCard(c.key, c.name, c.cp, cw, { badge: k === 0 && caught > 8 ? 'NEW' : null }))),
      fr({ position: 'absolute', left: 175 - 20, bottom: 12, width: 40, height: 40, borderRadius: 20, background: P.rgb(0.22, 0.6, 0.58), boxShadow: '0 0 0 2px #fff, 0 2px 5px rgba(0,0,0,0.25)' },
        Sym('xmark', { size: 14, weight: 'bold', color: '#fff' }))];
    const page = smooth(t, 0.78, 0.84);
    if (page > 0) kids.push(div({ position: 'absolute', left: 0, top: 0, width: w, height: h, opacity: page }, goPage(creatures[caught - 1], w, h)));
    return div({ position: 'relative', overflow: 'hidden', width: w, height: h, background: Go.mint }, kids);
  }

  /// A creature's own page: its CP over it on an arc, and a card of what it is.
  function goPage(c, w, h) {
    const [weight, length] = Go.sizes[c.key] || ['5 g', '0.04 m'];
    const stat = (value, label) => V({ spacing: 1, style: { flex: '1 1 0' } }, goText(value, 14, 'bold', Go.ink), goText(label, 8, 'heavy', Go.soft, { tracking: 0.5 }));
    const type = (s, color) => V({ spacing: 2 }, div({ width: 18, height: 18, flex: 'none', borderRadius: 9, background: color }), goText(s, 8, 'heavy', Go.soft, { tracking: 0.5 }));
    const arc = 0.78 * Math.PI, R = 118;
    return div({ position: 'relative', width: w, height: h, background: 'radial-gradient(circle at 50% 32%, rgb(120, 214, 220), rgb(30, 110, 150) 55%, rgb(20, 70, 110))' },
      P.el('div', { style: { position: 'absolute', left: 0, top: 0, width: w, height: 260, pointerEvents: 'none' }, html:
        `<svg width="${w}" height="260"><path d="M${175 - R} 228 A${R} ${R} 0 0 1 ${175 + R} 228" fill="none" stroke="rgba(255,255,255,0.85)" stroke-width="2"/>` +
        `<circle cx="${175 - R * Math.cos(arc)}" cy="${228 - R * Math.sin(arc)}" r="4" fill="#fff"/></svg>` }),
      goLogo(w),
      fr({ position: 'absolute', left: 0, top: 74, width: w }, H({ align: 'firstTextBaseline', spacing: 2 }, goText('CP', 12, 'heavy', '#fff'), goText(String(c.cp), 26, 'heavy', '#fff'))),
      photo(cutout(c.key), { position: 'absolute', left: 175 - 62, top: 118, width: 124, height: 110, filter: 'drop-shadow(0 6px 6px rgba(0,0,0,0.3))' }, { fit: 'fit' }),
      V({ spacing: 0, style: { position: 'absolute', left: 10, right: 10, top: 236, bottom: 0, padding: '12px 16px 0', borderRadius: '12px 12px 0 0', background: '#fff', alignItems: 'stretch' } },
        H({ spacing: 5, style: { justifyContent: 'center' } }, goText(c.name, 21, 'bold', Go.ink), Sym('pencil', { size: 12, color: Go.soft })),
        fr({ alignSelf: 'stretch', marginTop: 4 }, div({ width: 150, height: 5, borderRadius: 2.5, background: Go.bar })),
        fr({ alignSelf: 'stretch', marginTop: 2 }, goText('20 / 20 HP', 9, 'bold', Go.soft)),
        H({ spacing: 0, style: { marginTop: 10, alignItems: 'flex-end' } },
          stat(weight, 'WEIGHT'),
          H({ spacing: 10, style: { flex: '1 1 0', justifyContent: 'center' } }, type(c.kind.toUpperCase().replace(' KIN', ''), P.rgb(0.93, 0.55, 0.2)), type('WATER', P.rgb(0.35, 0.62, 0.92))),
          stat(length, 'LENGTH')),
        div({ height: 1, flex: 'none', margin: '10px 0 8px', background: P.white(0.9) }),
        goText(c.about, 10, 'medium', Go.soft, { nowrap: false, align: 'center', style: { alignSelf: 'center', maxWidth: 280 } }),
        V({ spacing: 7, style: { marginTop: 10, alignItems: 'stretch' } },
          H({ spacing: 8 }, goButton('POWER UP', 150), Spacer(), goText('🪨 3,000', 11, 'bold', Go.ink)),
          H({ spacing: 8 }, goButton('EVOLVE', 150), Spacer(), goText('needs a mutation', 10, 'bold', Go.soft)))));
  }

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
  /// The ones each transfer leaves.
  const keeps = [[['dex-combjelly', 'Comb Jellies'], ['dex-sponge', 'Sponges']], [['dex-combjelly', 'Comb Jellies']]];
  P.artifacts.dexTransfer = (a, t) => {
    const stage = Math.min(a.args[0], 1), w = a.size[0], h = a.size[1];
    const e = transfers[stage], n = e.going.length, cw = (w - 28 - 12) / 3;
    const pressed = t > 0.47 && t < 0.53, gone = smooth(t, 0.58, 0.8), done = gone >= 1;
    const cpOf = (key) => Go.cp[key] || (creatures.find((c) => c.key === key) || { cp: 50 }).cp;
    // The list, with the ones going selected.
    const cards = e.going.map((c, k) => {
      const out = P.clamp(gone * n - k, 0, 1);
      return div({ position: 'relative', width: cw, height: 96 },
        out > 0 ? div({ position: 'absolute', inset: 0, opacity: out, color: Go.soft, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 2 },
          Sym('plus', { size: 13, weight: 'heavy' }), goText('VACANT', 8, 'heavy', Go.soft), dashed(cw, 6, 96, 'rgba(69, 102, 112, 0.5)')) : null,
        div({ position: 'absolute', inset: 0, opacity: 1 - out, transform: `translateY(${-30 * out}px) scale(${1 - 0.5 * out})` },
          goCard(c[0], c[1], cpOf(c[0]), cw, { selected: true, note: c[2] })));
    }).concat(keeps[stage].map((c) => goCard(c[0], c[1], cpOf(c[0]), cw)));
    const list = [
      H({ spacing: 0, style: { position: 'absolute', left: 14, right: 14, top: 80 } },
        Sym('xmark', { size: 13, weight: 'bold', color: Go.teal }), Spacer(),
        goText(done ? 'TRANSFERRED' : `${n} SELECTED`, 10.5, 'heavy', Go.teal, { tracking: 0.5 })),
      goSearch(104, w),
      div({ position: 'absolute', left: 14, top: 140, display: 'grid', gridTemplateColumns: `repeat(3, ${cw}px)`, gap: 6, alignItems: 'start' }, cards),
      V({ spacing: 9, style: { position: 'absolute', left: 0, right: 0, bottom: 22 } },
        goButton(`TAG (${done ? 0 : n})`, w - 60),
        goButton(done ? 'TRANSFERRED' : `TRANSFER (${n})`, w - 60, { outline: !done, off: done }))];
    // "Do you want to transfer…?"
    const ask = smooth(t, 0.3, 0.34) * (1 - smooth(t, 0.54, 0.58));
    const dialog = ask > 0 ? div({ position: 'absolute', left: 0, top: 0, width: w, height: h, opacity: ask, background: 'linear-gradient(170deg, rgb(86, 186, 140), rgb(40, 110, 124))' },
      goLogo(w),
      V({ spacing: 0, style: { position: 'absolute', left: 18, right: 18, top: 150, padding: '20px 18px 14px', borderRadius: 4, background: P.white(0.98) } },
        T(`Do you want to transfer ${e.share} to the professor?`, { size: 14, weight: 'bold', design: 'rounded', color: Go.ink, align: 'center' }),
        goText(e.cause, 9.5, 'semibold', Go.soft, { style: { marginTop: 6 } }),
        T('You cannot undo this action once you transfer. You will receive 0 Candy.', { size: 11, weight: 'medium', design: 'rounded', color: Go.soft, align: 'center', style: { marginTop: 12 } }),
        div({ height: 18, flex: 'none' }),
        goButton('TRANSFER', 170, { pressed }),
        goText('CANCEL', 11, 'heavy', Go.teal, { tracking: 1, style: { marginTop: 12 } }))) : null;
    // Professor Extinction, before and after.
    const talk = (1 - smooth(t, 0.25, 0.3)) + smooth(t, 0.82, 0.87);
    const prof = talk > 0 ? div({ position: 'absolute', left: 0, top: 0, width: w, height: h, opacity: Math.min(1, talk) },
      // (What's behind fades back while the professor talks.)
      abs({ left: 0, top: 76, width: w, height: h - 76, background: 'rgba(240, 250, 244, 0.6)' }),
      photo('cambreon-professor.png', { position: 'absolute', right: -24, top: 196, width: 200, height: 311 }, { fit: 'fit', position: 'center top' }),
      V({ align: 'leading', spacing: 3, style: { position: 'absolute', left: 10, right: 10, bottom: 10, padding: '10px 12px', borderRadius: 6, background: P.white(0.98), boxShadow: '0 2px 8px rgba(0,0,0,0.2)' } },
        goText('PROFESSOR EXTINCTION', 8.5, 'heavy', Go.teal, { tracking: 0.5 }),
        T(done ? "Wonderful. You won't be seeing these again. Lots of vacancies now!" : e.line, { size: 11.5, weight: 'medium', design: 'rounded', color: Go.ink }),
        done ? [goText('NOW HIRING', 8.5, 'heavy', Go.teal, { tracking: 0.5, style: { marginTop: 5 } }),
          vacancies[stage].map((line) => H({ align: 'firstTextBaseline', spacing: 5 }, Sym('sparkles', { size: 8, color: P.sys('orange') }), T(line, { size: 10, weight: 'medium', design: 'rounded', color: Go.ink })))] : null)) : null;
    return div({ position: 'relative', overflow: 'hidden', width: w, height: h, background: Go.mint }, goLogo(w), list, prof, dialog);
  };
  /// RoundedRectangle(cornerRadius: r).stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) over the whole of its (positioned) parent.
  function dashed(width, r, height, color = 'rgba(255,255,255,0.6)') {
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
      `<svg width="${w}" height="${h}" style="position:absolute;left:0;top:0;overflow:visible"><path d="${d}" fill="none" stroke="${color}" stroke-width="1.5" stroke-dasharray="4 3"/></svg>` });
  }

  // The app's pictures of these windows (build/web-ref/art) have macOS's font smoothing in their text: slightly
  // heavier strokes than the page's default (antialiased) gives. Every window here matches better with it.
  for (const name of ['ledger', 'workAnniversary', 'airQuality', 'stepCounter', 'launchSlide', 'farmingPaywall', 'oracleConsole', 'closedPlace',
    'revolutionShows', 'toolCatalog', 'creatureDex', 'plaguePopup', 'newtonLecture', 'landPayment', 'plagueMini', 'dexTransfer']) {
    const make = P.artifacts[name];
    P.artifacts[name] = (a, t) => { const node = make(a, t); node.style.webkitFontSmoothing = 'subpixel-antialiased'; return node; };
  }
  P.views.plagueMini = (n, t) => P.artifacts.plagueMini({ args: [n] }, t);

  // ---- what other files read
  P.x.PlagueMini = { all: minis };
  const goImages = ['cambreon-logo.png', 'cambreon-splash', 'cambreon-map', 'cambreon-player.png', 'cambreon-professor.png'];
  P.x.CreatureDex = { creatures, images: creatures.map((c) => c.key + '.png').concat(goImages) };
  P.x.DexTransfer = { events: transfers, vacancies, images: goImages.concat(...transfers.map((e) => e.going.map((g) => g[0] + '.png')), 'dex-sponge.png', 'dex-combjelly.png') };
  P.x.RevolutionShows = { shows, images: shows.map((s) => s.key) };
  P.x.ToolCatalog = { families, images: families.map((f) => f.key) };
  P.x.Olduvai = { images: ['fps-level1.png', 'fps-level2.png', 'fps-face1.png', 'fps-face2.png', ...['hammerstone', 'handaxe', 'hyena', 'sabretooth'].map((k) => 'fps-' + k + '.png')], searchText: Fps.searchText };
  P.x.NewtonLecture = { images: ['newton-lecture'] };
  // (So pictures a later moment shows are already loaded when it comes.)
  for (const key of [...P.x.CreatureDex.images, ...P.x.DexTransfer.images, ...P.x.RevolutionShows.images, ...P.x.ToolCatalog.images, ...P.x.Olduvai.images, 'newton-lecture', 'stromatolites', 'tikal']) P.asset(P.imgPath(key));
})();
