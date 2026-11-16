// CosmicWindows.swift: the Bronze Age status page, the browser's toolbar, Copernicus's settings pane, the
// Columbian Exchange as a file transfer, the BIOS screen, the Athenian poll, the early dialogs, the
// al-Jabr notebook, the Phoenician typeface and the pyramid in CAD.
(function () {
  const P = window.P, { V, H, Z, Sym, Spacer, div, smooth } = P;
  // Where a line of text sits in its box differs between SwiftUI and WebKit by half a point at some sizes
  // (measured against the app, text by text): these sizes sit where WebKit puts them, the rest half a point higher.
  const level = new Set(['8.5', '9', '11', '11m', '12', '13', '13m', '24s', '10.5s']);
  // (Core Text and WebKit measure a line within a tenth of a point of each other, which now and then falls either
  // side of a whole pixel. The lines where it does, as the app has them.)
  const widths = new Map([['Degraded|11|semibold||||', 53.5], ['Iron smelting (new)|12|medium||||', 112.5]]);
  /// The width SwiftUI gives a single line of text: what it measures, rounded up to whole pixels (so whatever
  /// follows it in a row, or is pushed against the far edge, lands where the app's does).
  const lineWidth = (text, o) => {
    const key = [text, o.size, o.weight, o.design, o.italic, o.digits, o.tracking].join('|');
    let w = widths.get(key);
    if (w === undefined) { w = Math.ceil(P.textWidth(text, o.size, o.weight, o.design, o) * 2 - 0.01) / 2; widths.set(key, w); }
    return w;
  };
  const spaces = new Map();
  const spaceWidth = (o) => {
    const key = [o.size, o.weight, o.design, o.italic].join('|');
    if (!spaces.has(key)) spaces.set(key, P.textWidth(' ', o.size, o.weight, o.design, o));
    return spaces.get(key);
  };
  const T = (text, o = {}) => {
    const style = { top: level.has((o.size || 13) + ((o.design || '')[0] || '')) ? 0 : -0.5 };
    if (o.nowrap && typeof text === 'string' && !o.minScale) { style.width = lineWidth(text, o); style.flex = 'none'; }
    // (Core Text breaks a line sooner than WebKit when a word only just fits: it wants room for the space after it
    // too. So text that may wrap is given a space less to wrap in, without changing the room it takes.)
    else if (!o.nowrap && !o.lineLimit && !o.align) { const sp = spaceWidth(o); style.paddingRight = sp; style.marginRight = -sp; }
    return P.T(text, Object.assign({}, o, { style: Object.assign(style, o.style) }));
  };
  /// A single line centred in `room` points: SwiftUI puts it on a whole pixel (a quarter point over goes right).
  const centred = (text, o, room) => {
    const w = lineWidth(text, o), odd = Math.abs((((room - w) / 2) * 2) % 1) > 0.01;
    return T(text, Object.assign({}, o, { style: Object.assign(odd ? { marginLeft: 0.5 } : {}, o.style) }));
  };
  /// The app draws its text with the system's font smoothing (heavier strokes than `antialiased`).
  const smoothed = (node) => { node.style.webkitFontSmoothing = 'auto'; return node; };
  const accent = () => P.sys('accent');

  // ---- private helpers
  /// `.frame(width:height:)` around a child, the child centred (or aligned) in it.
  const frame = (style, ...kids) => P.el('div', { style: Object.assign({ display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, style) }, ...kids);
  /// `.overlay(RoundedRectangle(cornerRadius: r).stroke(c, lineWidth: w))`: a stroke centred on the edge of its (position: relative) parent.
  const stroke = (color, w = 1, r = 0) => div({ position: 'absolute', left: -w / 2, top: -w / 2, right: -w / 2, bottom: -w / 2, border: `${w}px solid ${color}`, borderRadius: r ? r + w / 2 : 0, pointerEvents: 'none' });
  /// A symbol followed by something in a row: SwiftUI puts what follows on a whole pixel, so the symbol's box is
  /// as wide as it is to the nearest one.
  const SymR = (name, o = {}) => frame({ width: Math.round(P.symSize(name, o.size, o.weight)[0] * 2) / 2, justifyContent: 'flex-start' }, Sym(name, o));
  // The app blends translucent colours in the display's colour space (Display P3 on a Mac's own screen), WebKit in
  // sRGB: for a saturated colour over grey the two differ visibly. `p3over` is the app's result, as an opaque colour.
  const lin = (c) => (c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4));
  const enc = (l) => Math.sign(l) * (Math.abs(l) <= 0.0031308 ? Math.abs(l) * 12.92 : 1.055 * Math.pow(Math.abs(l), 1 / 2.4) - 0.055);
  const mul = (m, v) => m.map((r) => r[0] * v[0] + r[1] * v[1] + r[2] * v[2]);
  const toP3 = [[0.8224621, 0.1775380, 0], [0.0331941, 0.9668058, 0], [0.0170827, 0.0723974, 0.9105199]];
  const fromP3 = [[1.2249401, -0.2249404, 0], [-0.0420569, 1.0420571, 0], [-0.0196376, -0.0786361, 1.0982735]];
  /// `src` ([r, g, b], 0…1, sRGB) at `alpha` over the opaque `bg`.
  const p3over = (src, alpha, bg) => {
    const a = mul(toP3, src.map(lin)).map(enc), b = mul(toP3, bg.map(lin)).map(enc);
    const mixed = a.map((x, k) => x * alpha + b[k] * (1 - alpha));
    const out = mul(fromP3, mixed.map((x) => Math.sign(x) * lin(Math.abs(x)))).map(enc);
    return P.rgb(out[0], out[1], out[2]);
  };
  /// A run of a Text made of several (`Text + Text`).
  const run = (text, style) => P.el('span', { style }, text);
  /// Text drawn in a canvas with `ctx.draw(Text(…), at:)`: centred on the point.
  const canvasText = (ctx, text, x, y, size, weight, color) => {
    ctx.font = `${P.weight(weight)} ${size}px ${P.family('default')}`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic'; ctx.fillStyle = color;
    ctx.fillText(text, x, y + size * 0.355);
  };

  const canRound = !!(window.CSS && CSS.supports && CSS.supports('margin-left', 'round(nearest, 1px, 0.5px)'));

  // ---- BrowserBar(url:secure:load:)
  /// P.x.BrowserBar(url, secure = true, load = 1), or P.x.BrowserBar({url, secure, load}).
  P.x.BrowserBar = (url, secure = true, load = 1) => {
    if (url && typeof url === 'object') ({ url, secure = true, load = 1 } = url);
    const lock = secure ? 'lock.fill' : 'lock.open', group = Math.round(P.symSize(lock, 9)[0] * 2) / 2 + 5 + lineWidth(url, { size: 11 });
    const bar = H({ spacing: 12, style: { height: 38, padding: '0 12px', background: P.Desk.gray(0.22), color: P.Desk.text(0.6), position: 'relative', alignSelf: 'stretch' } },
      Sym('chevron.left', { size: 12, weight: 'medium' }),
      Sym('chevron.right', { size: 12, weight: 'medium', style: { opacity: 0.4 } }),
      // (The lock and the address are centred in the field; SwiftUI then puts them on a whole pixel, as `round()` does here.)
      div({ flex: '1 1 0', minWidth: 0, height: 24, padding: '0 10px', borderRadius: 7, background: P.Desk.text(0.09), display: 'flex', alignItems: 'center', justifyContent: canRound ? 'flex-start' : 'center', overflow: 'hidden' },
        H({ spacing: 5, style: { flex: 'none', maxWidth: '100%', marginLeft: canRound ? `max(0px, round(nearest, calc((100% - ${group}px) / 2), 0.5px))` : null } },
          SymR(lock, { size: 9, color: P.Desk.text(0.5) }),
          T(url, { size: 11, color: P.Desk.text(0.9), lineLimit: 1, style: { width: lineWidth(url, { size: 11 }), flexShrink: 1 } }))),
      Sym('arrow.clockwise', { size: 12, weight: 'medium' }),
      Sym('square.and.arrow.up', { size: 12, weight: 'medium' }),
      div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 1, background: P.Desk.text(0.12) }));
    return V({ spacing: 0, style: { alignSelf: 'stretch', alignItems: 'stretch', flex: 'none' } },
      bar,
      div({ height: 2 }, div({ width: load * 100 + '%', height: 2, background: P.sys('blue'), opacity: load < 1 ? 1 : 0 })));
  };

  // ---- BronzeStatus
  const BronzeStatus = P.x.BronzeStatus = {
    services: [
      ['Tin supply (Afghanistan → the Mediterranean)', 'No tin, no bronze', 'down', 0.12],
      ['Ugarit', 'Last message: “the enemy\'s ships came; my cities were burned.” Never rebuilt', 'down', 0.22],
      ['Hittite Empire', 'Hattusa burned and abandoned, ~1180 BCE', 'down', 0.31],
      ['Mycenaean palaces', 'Pylos, Mycenae, Tiryns destroyed; writing lost in Greece for 400 years', 'down', 0.40],
      ['Cyprus copper', 'Cities sacked; smelting carries on at a fraction', 'degraded', 0.48],
      ['Egypt (New Kingdom)', 'Repels the Sea Peoples at the Delta, ~1177 BCE; loses its empire', 'degraded', 0.56],
      ['Assyria', 'Shrinks back to its heartland', 'degraded', 0.63],
      ['Phoenician ports (Tyre, Byblos)', 'Still trading. They\'ll have an alphabet for you shortly', 'up', 2],
    ],
    updates: [
      ['Investigating', 'Drought, earthquakes, famine, and raiders the Egyptians call the Sea Peoples.', 0.2],
      ['Identified', 'No single cause. Every kingdom depended on all the others.', 0.55],
      ['Update', 'Estimated time to recovery: about 400 years.', 0.74],
    ],
    early: [
      ['Monitoring', 'Poor harvests in Anatolia. The Hittite king asks Ugarit for grain: “a matter of life or death.”', 0.25],
      ['Monitoring', 'Tin shipments from the east are late. Earthquakes reported along the coast.', 0.6],
    ],
    late: [
      ['Post-mortem', 'Bronze will not be restored at scale. Migrating to iron: the ore is everywhere, and it needs no tin.', 2.2],
      ['Post-mortem', 'Lesson: do not build every kingdom on one supply chain. (Lesson not retained.)', 2.55],
    ],
  };
  BronzeStatus.searchText = ['status.bronze-age.net', 'Bronze Age Status', 'Major outage', 'Outage', 'Degraded', 'Operational']
    .concat(BronzeStatus.services.flatMap((s) => [s[0], s[1]]), [...BronzeStatus.early, ...BronzeStatus.updates, ...BronzeStatus.late].map((u) => u[0] + ': ' + u[1]), ['Iron smelting (new)']);

  P.artifacts.statusPage = (a, t) => {
    const stage = a.args && a.args.length ? a.args[0] : 1;
    const g = stage + t;
    const S = BronzeStatus.services;
    const green = P.rgb(0.18, 0.65, 0.32), amber = P.rgb(0.9, 0.58, 0.1), red = P.rgb(0.84, 0.22, 0.2);
    const level = (k) => (g >= 1 + S[k][3] ? S[k][2] : k === 0 && g > 0.6 ? 'degraded' : 'up');
    const levels = S.map((_, k) => level(k));
    const down = levels.filter((l) => l === 'down').length, hurt = levels.filter((l) => l !== 'up').length;
    const banner = down >= 3 ? ['Major outage', red] : hurt > 0 ? ['Partial outage', amber] : ['All systems operational', green];
    const W = a.size[0] - 32;
    const all = [...BronzeStatus.early, ...BronzeStatus.updates.map((u) => [u[0], u[1], 1 + u[2]]), ...BronzeStatus.late];
    const shown = all.filter((u) => g >= u[2]).slice(stage === 2 ? -2 : -3);
    return V({ spacing: 0, style: { alignItems: 'stretch', justifyContent: 'flex-start' } },
      P.x.BrowserBar('status.bronze-age.net'),
      V({ align: 'leading', spacing: 10, style: { padding: '12px 16px', flex: '1 1 0', minHeight: 0, background: '#fff', color: '#000', alignItems: 'stretch' } },
        H({},
          T('Bronze Age Status', { size: 17, weight: 'bold', nowrap: true }),
          Spacer(),
          T('Eastern Mediterranean · ' + (stage === 0 ? '~1250 to 1200 BCE' : stage === 1 ? '~1200 to 1150 BCE' : '~1150 to 1000 BCE'), { size: 10, color: P.white(0.45), nowrap: true })),
        // (A symbol with no font of its own takes a little more or less room than P.Sym gives it: measured from the app.)
        H({ spacing: 8, style: { color: '#fff', padding: '0 12px', height: 32, borderRadius: 6, background: banner[1] } },
          banner[1] === green ? frame({ width: 14.5, justifyContent: 'flex-start' }, Sym('checkmark.circle.fill', { size: 13 }))
            : frame({ width: 16.5, justifyContent: 'flex-start' }, Sym('exclamationmark.triangle.fill', { size: 13.3, style: { position: 'relative', left: -0.2, top: 0.3 } })),
          T(banner[0], { size: 13, weight: 'semibold', nowrap: true }),
          Spacer()),
        V({ spacing: 0, style: { alignItems: 'stretch', position: 'relative' } },
          S.map((s, k) => {
            const l = levels[k];
            const label = l === 'down' ? 'Outage' : l === 'degraded' ? 'Degraded' : 'Operational';
            const detail = l !== 'up' || s[2] === 'up';
            // (A row with a second line is taller: at one height for all, its two lines touched the rules.)
            // (33: what the page has room for when every service has one, with the new row and two updates under them.)
            return frame({ height: detail ? 33 : 30, padding: '0 10px', position: 'relative', alignItems: 'center' },
              // (The status sits on the name's baseline: its 14 pt line starts a point under the name's 15 pt one.)
              H({ align: 'top', spacing: 8, style: { flex: '1 1 0', minWidth: 0 } },
                V({ align: 'leading', spacing: 1 },
                  T(s[0], { size: 12, weight: 'medium', nowrap: true }),
                  detail && T(s[1], { size: 10, color: P.white(0.4), nowrap: true, minScale: 0.8, fitWidth: W - 20 - 22 - P.textWidth(label, 11, 'semibold') })),
                Spacer(6),
                T(label, { size: 11, weight: 'semibold', nowrap: true, color: l === 'down' ? red : l === 'degraded' ? amber : green, style: { marginTop: 1 } })),
              k < S.length - 1 && div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 1, background: P.white(0.88) }));
          }),
          stroke(P.white(0.82), 1, 6)),
        stage === 2 && H({ style: { padding: '0 10px', height: 28, position: 'relative', opacity: smooth(g, 2.35, 2.45) } },
          T('Iron smelting (new)', { size: 12, weight: 'medium', nowrap: true }),
          T('Ore is common. No tin required', { size: 10, color: P.white(0.4), nowrap: true }),
          Spacer(),
          T('Operational', { size: 11, weight: 'semibold', color: green, nowrap: true }),
          stroke(P.rgb(0.18, 0.65, 0.32, 0.6), 1, 6)),
        V({ align: 'leading', spacing: 4 },
          shown.map((u) => T([run(u[0] + ' — ', { fontWeight: 700 }), u[1]], { size: 11, opacity: smooth(g, u[2], u[2] + 0.08) }))),
        Spacer(0)));
  };

  // ---- HeliocentricSettings
  const Helio = P.x.HeliocentricSettings = {
    clickAt: 0.5,
    sunRadio: [-0.196, -0.068],
    searchText: ['Solar System', 'Centre of the universe', 'Earth: Ptolemy, the default since ~150 CE', 'Sun: Copernicus, De revolutionibus, 1543',
      'Keep orbits perfectly circular (Kepler changes this in 1609.)', 'Privacy & Heresy', 'Calendar (Julian)', 'Astrology',
      'Astronomy must restart for this to take effect (about 150 years).', 'This setting was blocked by your administrator from 1616 to 1835.'],
  };
  Helio.sunRadio.x = Helio.sunRadio[0]; Helio.sunRadio.y = Helio.sunRadio[1];

  const orbits = (sun, turn) => P.Canvas(176, 176, (ctx, w, h) => {
    const cx = w / 2, cy = h / 2, inner = 14, step = (Math.min(w, h) / 2 - 8 - inner) / 7;
    const yellow = P.rgb(1, 0.82, 0.25), blue = P.rgb(0.3, 0.6, 1);
    const draw = (bodies, centre, opacity) => {
      if (!(opacity > 0.01)) return;
      ctx.save();
      ctx.globalAlpha = opacity;
      bodies.forEach((b, n) => {
        const r = inner + step * (n + 1);
        ctx.beginPath(); ctx.arc(cx, cy, r, 0, 2 * Math.PI); ctx.strokeStyle = P.white(1, 0.22); ctx.lineWidth = 0.7; ctx.stroke();
        const ang = n * 2.4 + (turn * 2.2) / (n + 1);
        const x = cx + r * Math.cos(ang), y = cy + r * Math.sin(ang);
        ctx.beginPath(); ctx.arc(x, y, b[2], 0, 2 * Math.PI); ctx.fillStyle = b[1]; ctx.fill();
        canvasText(ctx, b[0], x, y - b[2] - 5, 7, 'regular', P.white(1, 0.75));
      });
      ctx.beginPath(); ctx.arc(cx, cy, 5, 0, 2 * Math.PI); ctx.fillStyle = centre[1]; ctx.fill();
      // (Over the centre, as a planet's name is over the planet: under it, the innermost planet's name landed on it.)
      canvasText(ctx, centre[0], cx, cy - 11, 7, 'bold', '#fff');
      ctx.restore();
    };
    const grey = P.white(0.7), rust = P.rgb(0.9, 0.45, 0.3), tan = P.rgb(0.85, 0.7, 0.5);
    draw([['Moon', grey, 2], ['Mercury', grey, 2], ['Venus', tan, 2.5], ['Sun', yellow, 4], ['Mars', rust, 2.5], ['Jupiter', tan, 3.5], ['Saturn', tan, 3]], ['Earth', blue], 1 - sun);
    draw([['Mercury', grey, 2], ['Venus', tan, 2.5], ['Earth', blue, 2.5], ['Mars', rust, 2.5], ['Jupiter', tan, 3.5], ['Saturn', tan, 3]], ['Sun', yellow], sun);
  }, { background: '#000', borderRadius: 8 });

  P.artifacts.heliocentric = (a, t) => {
    const chosen = t >= Helio.clickAt;
    const sun = smooth(t, Helio.clickAt, Helio.clickAt + 0.2);
    // (The circle's `alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }` puts its top 2 pt under the title's.)
    const radio = (on, title, note) => H({ align: 'top', spacing: 8 },
      div({ width: 13, height: 13, marginTop: 2, position: 'relative', flex: 'none' },
        div({ position: 'absolute', left: -0.5, top: -0.5, width: 14, height: 14, borderRadius: 7, border: '1px solid ' + P.Desk.text(0.45) }),
        on && div({ position: 'absolute', left: 0, top: 0, width: 13, height: 13, borderRadius: 6.5, background: accent() }),
        on && div({ position: 'absolute', left: 4, top: 4, width: 5, height: 5, borderRadius: 2.5, background: '#fff' })),
      V({ align: 'leading', spacing: 1 },
        T(title, { size: 13, nowrap: true }),
        T(note, { size: 10, color: P.Desk.text(0.55), nowrap: true })));
    const label = (text, symbol) => H({ align: 'center', spacing: 8 }, SymR(symbol, { size: 11 }), T(text, { size: 11, nowrap: true }));
    return H({ spacing: 0, style: { alignItems: 'stretch' } },
      V({ align: 'leading', spacing: 3, style: { padding: 10, width: 172, background: P.Desk.gray(0.17), alignItems: 'stretch' } },
        [['gearshape', 'General'], ['calendar', 'Calendar (Julian)'], ['moon.stars', 'Astrology'], ['sun.max', 'Solar System'], ['lock', 'Privacy & Heresy']].map((row) => {
          const sel = row[1] === 'Solar System';
          return H({ spacing: 7, style: { color: sel ? '#fff' : P.Desk.text(0.85), padding: '0 8px', height: 24, borderRadius: 5, background: sel ? accent() : 'transparent' } },
            frame({ width: 16 }, Sym(row[0], { size: 11 })),
            T(row[1], { size: 12, lineLimit: 1 }),
            Spacer(0));
        }),
        Spacer()),
      V({ align: 'leading', spacing: 12, style: { color: P.Desk.text(), padding: 18, flex: '1 1 0', minWidth: 0, background: P.Desk.gray(0.12) } },
        T('Solar System', { size: 17, weight: 'semibold' }),
        H({ align: 'top', spacing: 16, style: { alignSelf: 'stretch' } },
          V({ align: 'leading', spacing: 9 },
            T('Centre of the universe', { size: 12, weight: 'semibold', nowrap: true }),
            radio(!chosen, 'Earth', 'Ptolemy · the default since ~150 CE'),
            radio(chosen, 'Sun', 'Copernicus · De revolutionibus, 1543'),
            H({ spacing: 7, style: { paddingTop: 4 } },
              frame({ width: 13, height: 13, borderRadius: 3, background: accent() }, Sym('checkmark', { size: 8, weight: 'bold', color: '#fff' })),
              T('Keep orbits perfectly circular', { size: 12, nowrap: true })),
            T('(Kepler changes this in 1609.)', { size: 10, color: P.Desk.text(0.55), nowrap: true, style: { paddingLeft: 20 } })),
          Spacer(0),
          orbits(sun, t)),
        Spacer(0),
        V({ align: 'leading', spacing: 4, style: { color: P.Desk.text(0.7), opacity: smooth(t, 0.62, 0.74) } },
          label('Astronomy must restart for this to take effect (about 150 years).', 'arrow.clockwise'),
          label('This setting was blocked by your administrator from 1616 to 1835.', 'lock.fill'))));
  };

  // ---- ExchangeTransfer
  const Exchange = P.x.ExchangeTransfer = {
    items: [
      ['maize.seed', false, false, 0.04], ['horses', true, false, 0.08], ['potatoes.tuber', false, false, 0.12],
      ['wheat.seed', true, false, 0.16], ['tomatoes', false, false, 0.20], ['cattle, pigs, sheep', true, false, 0.24],
      ['cacao.bean', false, false, 0.28], ['sugarcane', true, false, 0.32], ['chillies', false, false, 0.36],
      ['honeybees', true, false, 0.40], ['tobacco.leaf', false, false, 0.44],
      ['smallpox', true, true, 0.50], ['measles, flu, typhus', true, true, 0.56],
    ],
  };
  Exchange.searchText = ['rsync -av --progress --both-ways old-world:/ new-world:/', 'NO IMMUNITY',
    'rsync: warning: 2 items had no immunity at the destination: half to nine-tenths of the people there die',
    'sent: potatoes and maize now feed Europe, Africa and China; horses remake the Plains',
    'rsync: this transfer can\'t be cancelled or undone'].concat(Exchange.items.map((i) => i[0]));

  P.artifacts.exchange = (a, t) => {
    const amber = P.rgb(0.95, 0.8, 0.35), red = P.rgb(0.95, 0.4, 0.35), grn = P.rgb(0.45, 0.85, 0.45);
    const M = (text, color, extra) => T(text, Object.assign({ size: 11, design: 'monospaced', color }, extra));
    const prompt = (rest) => M([run('columbus@old-world', { color: grn }), run(' ~ % ', { color: P.white(0.6) }), rest], undefined, {});
    const rows = [];
    Exchange.items.forEach(([name, west, disease, at]) => {
      if (!(t >= at - 0.02)) return;
      const done = smooth(t, at, at + 0.22);
      const cells = 22, full = Math.floor(done * cells);
      const head = done < 1 && full > 0;
      const bar = '='.repeat(Math.max(0, full - (head ? 1 : 0))) + (head ? '>' : '') + ' '.repeat(cells - full);
      const color = disease ? red : west ? P.rgb(0.45, 0.7, 1) : grn;
      rows.push(H({ spacing: 0 },
        M(west ? '→ new-world  ' : '← old-world  ', color, { nowrap: true }),
        frame({ width: 170, justifyContent: 'flex-start' }, M(name, disease ? red : P.white(0.9), { nowrap: true })),
        M('[' + bar + ']', color, { nowrap: true }),
        M(' ' + String(Math.trunc(done * 100)).padStart(3, ' ') + '%  ', P.white(0.85), { nowrap: true }),
        done < 1 ? null : M(disease ? 'NO IMMUNITY' : 'done', disease ? red : P.white(0.5), { nowrap: true })));
    });
    return V({ align: 'leading', spacing: 2.5, style: { padding: 12, background: P.rgb(0.07, 0.08, 0.1), justifyContent: 'flex-start' } },
      prompt(run('rsync -av --progress --both-ways old-world:/ new-world:/', { color: '#fff' })),
      M('building file list ... 2 worlds, apart for 15,000 years', P.white(0.55)),
      rows,
      t > 0.7 && V({ align: 'leading', spacing: 2.5, style: { paddingTop: 5, opacity: smooth(t, 0.7, 0.78) } },
        // (Broken where it reads, the rest under what it's about: it's one word longer than the window, and "die" was alone on a second line.)
        M('rsync: warning: 2 items had no immunity at the destination:\n                half to nine-tenths of the people there die', red),
        M('sent: potatoes and maize now feed Europe, Africa and China; horses remake the Plains', P.white(0.75)),
        M('rsync: this transfer can\'t be cancelled or undone', amber),
        prompt(run('█', { color: P.white(0.8) }))));
  };

  // ---- BIOSBoot(u:size:)
  const BIOSBoot = P.x.BIOSBoot = {
    lines: [
      // (Its heading is up from the very first moment: the history never opens on a black screen.)
      ['Cosmos Modular BIOS v13.787, An Entropy Star Ally', 0],
      ['Copyright (C) 13,787,000,000 BCE, No One In Particular', 0],
      ['', 0],
      // (The rest come quickly, one after another, from when the landing page has gone from over them (0.06: about
      // 0.6 of the axis) to when it has scrolled away (0.13: 1.3, timeline.js's LAND_P). Over the landing page a little
      // scrolling goes a long way; and anywhere, a little scrolling should always bring another line.)
      ['SINGULARITY(TM) CPU at 10^32 K', 0.062],
      ['Memory Test :  10^80 particles OK', 0.07],   // (all at once, as the other lines come)
      ['', 0.07],
      ['Detecting fundamental forces  ... 1 found (unified)', 0.078],
      ['Detecting dimensions          ... 3 space, 1 time', 0.086],
      ['Speed of light                ... 299,792,458 m/s (locked)', 0.094],
      ['Matter / antimatter parity    ... MISMATCH, 1 part per billion (ignored)', 0.102],
      ['Initial entropy               ... LOW (it will never be this low again)', 0.11],
      ['System clock                  ... 00:00:00   no earlier time found', 0.118],
      ['', 0.118],
      ['Booting from hot, dense state ...', 0.128],
    ],
  };
  BIOSBoot.searchText = BIOSBoot.lines.map((l) => l[0]).filter((s) => s).concat(['Press DEL to enter SETUP, ESC to skip inflation']);

  /// Swift's .rounded() (half away from zero), for non-negative numbers.
  const rounded = (x) => Math.floor(x + 0.5);
  P.views.biosBoot = (u, width, height) => {
    const scale = Math.max(0.7, Math.min(1.5, width / 1400));
    const size = 16 * scale;
    const lh = BIOSBoot.lineHeight(size);
    // (Each line is put where SwiftUI puts it: at its place in the stack, rounded to the nearest pixel. Left to
    // a flexbox, WebKit rounds some of these fractions the other way.)
    const px = (y) => Math.round(y * 2) / 2;
    const padX = 56 * scale, padY = 48 * scale, pitch = lh + 5 * scale;
    // (And each line's baseline is put where the app's is: the rounded ascent under the line's top. WebKit would
    // centre the text in a line box, which at some sizes is half a point lower. The empty box in front stands on
    // the baseline, and the text is aligned to it.)
    const ascent = Math.round(0.967 * size);
    const line = (text, y, shown) => P.el('div', { style: { position: 'absolute', left: px(padX), top: px(y) + ascent - 100, height: 100, display: 'flex', alignItems: 'baseline', opacity: shown ? 1 : 0 } },
      P.el('div', { style: { width: 0, height: 100 } }),
      P.el('div', { class: 't', style: { font: `400 ${size}px ${P.family('monospaced')}`, lineHeight: lh + 'px', whiteSpace: 'pre' } }, text));
    // (It doesn't fade: the Big Bang comes up over it. scenes.js takes it away once it's covered.)
    return div({ position: 'relative', color: P.white(0.72), width, height, overflow: 'hidden' },
      BIOSBoot.lines.map(([text, at], k) => line(text === '' ? ' ' : text, padY + k * pitch, u >= at)),
      line('Press DEL to enter SETUP, ESC to skip inflation', height - padY - lh - pitch, u >= 0.01),
      line('13.787-Ga-LCDM-H0=67.4-00', height - padY - lh, u >= 0.01));
  };
  /// The height SwiftUI gives a line of SF Mono at any size (the screen's text grows with the window, so it isn't
  /// at one of the sizes in data/lineheights.js): the ascent rounded plus the descent rounded up. Measured from the
  /// app at every size from 11.2 to 24 pt in steps of 0.11 (WebRefWindowsTests, OPTICON_BIOS_SWEEP=1), which is
  /// also where the one exception comes from.
  BIOSBoot.lineHeight = (size) => Math.round(0.967 * size) + (size < 14.22 ? 3 : size < 18.96 ? 4 : size >= 21 && size < 21.31 ? 4 : 5);

  // ---- EarlyDialog and EarlyDialogView
  /// A dialog: {app, symbol, tint (a CSS colour), title, message, buttons, progress ('none' | 'filling' | {level: v}),
  /// photo, at, details: [[label, value]…], size: [w, h] (also .width/.height), searchText}.
  const EarlyDialog = P.x.EarlyDialog = {
    size: Object.assign([420, 168], { width: 420, height: 168 }),
    /// EarlyDialog(app:symbol:tint:title:message:buttons:progress:photo:at:details:)
    make: (d) => {
      const out = Object.assign({ tint: accent(), buttons: [], progress: 'none', photo: null, at: 0.12, details: [], message: '' }, d);
      if (Array.isArray(out.tint)) out.tint = P.arr(out.tint);
      const s = EarlyDialog.sizeOf(out);
      out.size = Object.assign(s, { width: s[0], height: s[1] });
      out.searchText = [out.app, out.title, out.message, ...out.buttons, ...out.details.map((x) => x[0] + ': ' + x[1])];
      return out;
    },
    /// EarlyDialog(note:symbol:tint:text:): the first sentence as the title, the rest under it.
    note: (app, symbol, tint, text) => {
      const dot = text.indexOf('. ');
      let title = text, message = '';
      if (dot >= 0 && [...text.slice(0, dot)].length > 8) { title = text.slice(0, dot + 2).replace(/^ +| +$/g, ''); message = text.slice(dot + 2); }
      return EarlyDialog.make({ app, symbol, tint, title, message, buttons: ['OK'] });
    },
    progressKind: (d) => {
      const p = d.progress;
      if (!p || p === 'none' || p.case === 'none') return ['none'];
      if (p === 'filling' || p.case === 'filling') return ['filling'];
      return ['level', typeof p === 'number' ? p : p.level !== undefined ? p.level : p.args[0]];
    },
    sizeOf: (d) => {
      if (d.photo) return [600, 272];
      if (!d.message) return [400, 118];
      if (EarlyDialog.progressKind(d)[0] === 'none' && [...d.message].length < 100) return [EarlyDialog.size[0], 140];
      return [EarlyDialog.size[0], EarlyDialog.size[1]];
    },
  };
  /// Chapter → event → its dialog.
  EarlyDialog.table = {
    // (Not a window: `shade` has it take over the whole display, as a phone that's too hot does. See scenes.js.)
    15: { 13: EarlyDialog.make({ app: 'Farming', symbol: 'thermometer', tint: P.sys('blue'), title: 'Temperature',
      message: 'Earth needs to warm up before you can farm it.', buttons: ['Keep foraging'], shade: true }) },
  };

  P.views.earlyDialog = (dialog, t) => {
    const d = dialog.size && dialog.searchText ? dialog : EarlyDialog.make(dialog);
    const bar = (value) => div({ height: 6, alignSelf: 'stretch', borderRadius: 3, background: P.Desk.text(0.14), position: 'relative', flex: 'none' },
      div({ position: 'absolute', left: 0, top: 0, bottom: 0, width: Math.max(0, Math.min(1, value)) * 100 + '%', borderRadius: 3, background: d.tint }));
    const progress = EarlyDialog.progressKind(d);
    const icon = d.photo
      ? div({ width: 220, height: 150, position: 'relative', flex: 'none', borderRadius: 6, boxShadow: '0 2px 8px rgba(0,0,0,0.3)' },
        P.Img(d.photo, { style: { width: 220, height: 150, borderRadius: 6 } }),
        stroke(P.white(1, 0.7), 2, 6))
      : frame({ width: 46, height: 42 }, Sym(d.symbol, { size: 30, color: d.tint }));
    return H({ align: 'top', spacing: 13, style: { color: P.Desk.text(), padding: '12px 15px', background: P.Desk.gray(0.14), alignItems: 'stretch' } },
      div({ flex: 'none' }, icon),
      V({ align: 'leading', spacing: 6, style: { flex: '1 1 0', minWidth: 0 } },
        T(d.title, { size: 13, weight: 'bold' }),
        d.message ? T(d.message, { size: 11, color: P.Desk.text(0.8) }) : null,
        d.details.length ? V({ align: 'leading', spacing: 3, style: { paddingTop: 2 } },
          d.details.map((x, k) => T([run(x[0] + ': ', { fontWeight: 600, color: P.Desk.text() }), x[1]],
            { size: 10.5, color: P.Desk.text(0.8), opacity: smooth(t, d.at + 0.06 + 0.05 * k, d.at + 0.12 + 0.05 * k) }))) : null,
        progress[0] === 'filling' ? bar(smooth(t, d.at + 0.05, 0.85)) : progress[0] === 'level' ? bar(progress[1] * smooth(t, d.at, d.at + 0.25)) : null,
        Spacer(0),
        d.buttons.length ? H({ spacing: 7, style: { alignSelf: 'stretch' } },
          Spacer(),
          d.buttons.map((b, k) => {
            const main = k === d.buttons.length - 1;
            return frame({ height: 21, padding: '0 12px', borderRadius: 5, background: main ? accent() : P.Desk.text(0.14) },
              T(b, { size: 11, weight: main ? 'semibold' : 'regular', color: main ? '#fff' : P.Desk.text(), nowrap: true }));
          })) : null));
  };

  // ---- AthensPoll: an ostracism, held as a poll in "Discordance" (a chat app with servers and channels: the
  // server rail, the channel list, then the channel itself).
  const Poll = P.x.AthensPoll = {
    options: [
      ['Themistocles', 'too clever by half', 0.41],
      ['Aristides', '“I\'m tired of hearing him called the Just”', 0.34],
      ['Megacles', 'his family again', 0.17],
      ['Nobody, they\'re all fine', '', 0.08],
    ],
    servers: [['Sp', '#a63d40'], ['Co', '#3d7ea6'], ['Th', '#6b8f3a'], ['Ar', '#8a5fb5']],
    // [category, [[channel, kind]]]: kind is 'text', 'locked' or 'voice'.
    channels: [
      ['AGORA', [['general', 'text'], ['grain-prices', 'text'], ['philosophy', 'text']]],
      ['THE ASSEMBLY', [['announcements', 'text'], ['ostracism', 'text'], ['generals-only', 'locked']]],
      ['VOICE', [['Pnyx', 'voice']]],
    ],
  };
  // (What a.searchText in data/prologue-data.js lists for this window: keep the two the same.)

  P.artifacts.poll = (a, t) => {
    const counted = smooth(t, 0.1, 0.7);
    // Its own colours whatever the system's appearance, as the app it's modelled on has.
    const C = { rail: '#1e1f22', side: '#2b2d31', chat: '#313338', line: '#26272b', card: '#2b2d31', edge: '#3f4147', field: '#383a40',
      text: '#dbdee1', bright: '#f2f3f5', muted: '#949ba4', dim: '#80848e', brand: '#5865f2', green: '#23a55a', gold: '#f0b232' };
    const text = (str, o = {}) => T(str, Object.assign({ size: 11, color: C.text }, o));
    // (The people have pictures, discord-*.jpg; the other servers keep their letters.)
    const faces = { Cleisthenes: 'cleisthenes', farmer_from_the_hills: 'farmer', Aristides: 'aristides', metic_from_miletus: 'metic' };
    const avatar = (letter, color, size = 30, who) => faces[who]
      ? P.Img('discord-' + faces[who], { style: { width: size, height: size, borderRadius: size / 2, flex: 'none', backgroundColor: color } })
      : frame({ width: size, height: size, borderRadius: size / 2, background: color },
        T(letter, { size: size * 0.42, weight: 'semibold', color: '#fff', nowrap: true, style: { top: 0 } }));

    // The servers: this one (picked: a white pill beside it), a few others, and the button for another.
    const rail = V({ spacing: 7, style: { width: 50, flex: 'none', background: C.rail, padding: '9px 0', alignItems: 'center' } },
      div({ position: 'relative', display: 'flex' },
        div({ position: 'absolute', left: -9, top: 5, width: 3.5, height: 24, borderRadius: 2, background: '#fff' }),
        frame({ width: 34, height: 34, borderRadius: 11, background: C.brand }, Sym('building.columns.fill', { size: 15, color: '#fff' }))),
      div({ width: 22, height: 1.5, borderRadius: 1, background: C.field, flex: 'none' }),
      Poll.servers.map(([letters, color]) => avatar(letters, color, 34)),
      frame({ width: 34, height: 34, borderRadius: 17, background: C.chat }, Sym('plus', { size: 14, color: C.green })));

    const channel = ([name, kind]) => {
      const picked = name === 'ostracism';
      return H({ spacing: 5, style: { height: 22, padding: '0 6px', margin: '0 6px', borderRadius: 4, background: picked ? '#404249' : 'transparent' } },
        frame({ width: 13 }, Sym(kind === 'voice' ? 'speaker.wave.2.fill' : kind === 'locked' ? 'lock.fill' : 'number', { size: kind === 'text' ? 11 : 9.5, weight: 'semibold', color: C.dim })),
        text(name, { size: 11, weight: picked ? 'semibold' : 'medium', color: picked ? C.bright : C.muted, nowrap: true }),
        Spacer(0),
        kind === 'voice' ? text(Math.trunc(6214 * counted).toLocaleString('en-US'), { size: 9, digits: true, color: C.dim, nowrap: true }) : null);
    };
    const side = V({ spacing: 0, style: { width: 148, flex: 'none', minHeight: 0, background: C.side, alignItems: 'stretch' } },
      H({ spacing: 4, style: { height: 36, padding: '0 11px', borderBottom: `1px solid ${C.line}`, flex: 'none' } },
        text('Athens', { size: 12.5, weight: 'bold', color: C.bright, nowrap: true }), Spacer(0), Sym('chevron.down', { size: 9, weight: 'bold', color: C.text })),
      V({ spacing: 1, style: { alignItems: 'stretch', padding: '8px 0', flex: '1 1 0', minHeight: 0 } },
        Poll.channels.map(([category, list], k) => [
          text(category, { size: 8.5, weight: 'bold', color: C.muted, nowrap: true, style: { padding: `${k ? 9 : 0}px 12px 3px`, letterSpacing: 0.3 } }),
          list.map(channel)])),
      // You, at the bottom: here, but not somebody who gets a say.
      H({ spacing: 7, style: { height: 40, padding: '0 8px', background: '#232428', flex: 'none' } },
        div({ position: 'relative', display: 'flex', flex: 'none' }, avatar('M', '#b5727c', 24, 'metic_from_miletus'),
          div({ position: 'absolute', right: -2, bottom: -2, width: 9, height: 9, borderRadius: 5, background: C.green, border: '2px solid #232428' })),
        V({ align: 'leading', spacing: 0 },
          text('metic_from_miletus', { size: 10, weight: 'semibold', color: C.bright, nowrap: true }),
          text('Foreigner · no vote', { size: 8.5, color: C.muted, nowrap: true })),
        Spacer(0)));

    // A message: who, when, and what they said (or anything else under their name).
    const message = (letter, color, name, tag, when, body, opacity = 1) => H({ spacing: 10, align: 'top', style: { alignItems: 'flex-start', opacity } },
      avatar(letter, color, 30, name),
      V({ align: 'leading', spacing: 3, style: { flex: '1 1 0', minWidth: 0, alignItems: 'stretch' } },
        H({ spacing: 5 },
          text(name, { size: 11.5, weight: 'semibold', color, nowrap: true }),
          tag ? frame({ height: 12, padding: '0 4px', borderRadius: 3, background: C.brand }, T(tag, { size: 7.5, weight: 'bold', color: '#fff', nowrap: true, style: { top: 0 } })) : null,
          text(when, { size: 8.5, color: C.dim, nowrap: true }),
          Spacer(0)),
        body));
    const option = ([name, note, share], k) => div({ height: 27, position: 'relative', borderRadius: 6, background: C.field, display: 'flex', alignItems: 'center', overflow: 'hidden', flex: 'none' },
      div({ position: 'absolute', left: 0, top: 0, bottom: 0, width: share * counted * 100 + '%', background: k === 0 ? 'rgba(88, 101, 242, 0.62)' : 'rgba(88, 101, 242, 0.3)' }),
      H({ spacing: 6, style: { padding: '0 9px', flex: '1 1 0', minWidth: 0, position: 'relative' } },
        text(name, { size: 11.5, weight: k === 0 ? 'bold' : 'medium', color: C.bright, nowrap: true }),
        note ? text(note, { size: 9.5, color: C.muted, lineLimit: 1, style: { top: 0 } }) : null,
        Spacer(4),
        k === 0 && counted > 0.98 ? Sym('checkmark.circle.fill', { size: 11, color: C.bright }) : null,
        text(rounded(share * counted * 100) + '%', { size: 11.5, weight: 'semibold', digits: true, color: C.bright, nowrap: true })));
    const poll = V({ align: 'leading', spacing: 7, style: { alignItems: 'stretch', padding: 12, borderRadius: 8, background: C.card, border: `1px solid ${C.edge}` } },
      V({ align: 'leading', spacing: 2 },
        text('Who should leave Athens for ten years?', { size: 13.5, weight: 'bold', color: C.bright }),
        text('Scratch one name on a piece of broken pot', { size: 9.5, color: C.muted })),
      V({ spacing: 5, style: { alignItems: 'stretch' } }, Poll.options.map(option)),
      text(Math.trunc(6214 * counted).toLocaleString('en-US') + ' votes · 6,000 needed · closes at sunset', { size: 9.5, digits: true, color: C.muted }));
    const said = (str) => text(str, { size: 11, color: C.text });

    const chat = V({ spacing: 0, style: { flex: '1 1 0', minWidth: 0, minHeight: 0, background: C.chat, alignItems: 'stretch' } },
      H({ spacing: 6, style: { height: 36, padding: '0 12px', borderBottom: `1px solid ${C.line}`, flex: 'none' } },
        Sym('number', { size: 13, weight: 'semibold', color: C.dim }),
        text('ostracism', { size: 12.5, weight: 'bold', color: C.bright, nowrap: true }),
        div({ width: 1, height: 14, background: C.edge, flex: 'none', margin: '0 3px' }),
        text('Whoever gets the most goes. No trial, property untouched.', { size: 9.5, color: C.muted, lineLimit: 1, style: { flex: '1 1 0', minWidth: 0 } }),
        Sym('pin.fill', { size: 11, color: C.muted }), Sym('person.2.fill', { size: 12, color: C.muted })),
      V({ spacing: 11, style: { flex: '1 1 0', minHeight: 0, padding: '12px 12px 0', alignItems: 'stretch', justifyContent: 'flex-end', overflow: 'hidden' } },
        message('C', '#e8a23d', 'Cleisthenes', 'MOD', '508 BCE', poll),
        message('f', '#7c9a5e', 'farmer_from_the_hills', null, 'Today at noon',
          said('can someone write “Aristides” on mine? never learned to write. tired of hearing him called the Just'), smooth(t, 0.42, 0.52)),
        message('A', '#5aa9d6', 'Aristides', null, 'Today at noon', said('…sure. here you go.'), smooth(t, 0.58, 0.68))),
      // Where you'd type: this channel isn't for you.
      div({ padding: '10px 12px 12px', flex: 'none', display: 'flex', opacity: 0.55 + 0.45 * smooth(t, 0.6, 0.75) },
        H({ spacing: 8, style: { flex: '1 1 0', minWidth: 0, height: 32, padding: '0 10px', borderRadius: 8, background: C.field } },
          Sym('lock.fill', { size: 10, color: C.dim }),
          text('Only @citizens vote: adult men. Not women, slaves or foreigners (most of Athens).', { size: 9.5, color: C.dim, lineLimit: 1, style: { flex: '1 1 0', minWidth: 0 } }))));
    return H({ spacing: 0, style: { alignItems: 'stretch', background: C.chat, color: C.text, overflow: 'hidden' } }, rail, side, chat);
  };

  // ---- AlJabrNotebook
  const AlJabr = P.x.AlJabrNotebook = {
    cells: [
      ['title', 'Computer al-Jabr System', 'Muḥammad ibn Mūsā al-Khwārizmī · House of Wisdom, Baghdad · c. 820'],
      ['text', 'A square and ten roots are equal to thirty-nine dirhams.'],
      ['input', 'eq = x^2 + 10 x == 39'],
      ['output', '10 x + x² == 39'],
      ['text', 'Halve the roots: five. Multiply it by itself: twenty-five. Add it to both sides (al-jabr: “restoring”).'],
      ['input', 'AddSides[eq, 25]'],
      ['output', '25 + 10 x + x² == 64'],
      ['input', 'Factor /@ %'],
      ['output', '(5 + x)² == 64'],
      ['input', 'Solve[%, x]'],
      ['output', '{{x → −13}, {x → 3}}'],
      ['text', 'The root is three. (Ignore the other one: a negative number is not yet a number.)'],
    ],
  };
  AlJabr.searchText = ['Tungsten Language'].concat(AlJabr.cells.flatMap((c) => c.slice(1)));

  P.artifacts.notebook = (a, t) => {
    const label = P.rgb(0.35, 0.45, 0.7), bracket = P.rgb(0.55, 0.65, 0.85);
    let n = 0;
    const numbers = AlJabr.cells.map((c) => (c[0] === 'input' ? ++n : n));
    const cell = (c, number) => {
      let body;
      if (c[0] === 'title') body = V({ align: 'leading', spacing: 2, style: { paddingLeft: 6 } },
        T(c[1], { size: 24, design: 'serif', color: P.rgb(0.75, 0.2, 0.1) }),
        T(c[2], { size: 10.5, design: 'serif', color: P.white(0.4) }));
      else if (c[0] === 'text') body = T(c[1], { size: 12, design: 'serif', color: P.white(0.15), style: { paddingLeft: 6 } });
      else body = H({ align: 'firstTextBaseline', spacing: 6 },
        frame({ width: 48, justifyContent: 'flex-end', alignItems: 'baseline' }, T(c[0] === 'input' ? `In[${number}]:=` : `Out[${number}]=`, { size: 9, color: label, nowrap: true, style: { top: c[0] === 'input' ? 0 : -0.5 } })),
        c[0] === 'input' ? T(c[1], { size: 13, weight: 'semibold', design: 'monospaced', color: '#000' }) : T(c[1], { size: 14, design: 'serif', color: '#000' }));
      return H({ align: 'top', spacing: 6, style: { alignSelf: 'stretch', alignItems: 'stretch' } },
        div({ flex: '1 1 0', minWidth: 0, display: 'flex', justifyContent: 'flex-start', alignItems: 'flex-start' }, body),
        div({ width: 1, margin: '1px 0', background: bracket, position: 'relative', flex: 'none' },
          div({ position: 'absolute', left: -3.5, top: 0, width: 4, height: 1, background: bracket }),
          div({ position: 'absolute', left: -3.5, bottom: 0, width: 4, height: 1, background: bracket })));
    };
    return V({ spacing: 0, style: { alignItems: 'stretch' } },
      H({ spacing: 12, style: { color: P.white(0.2), padding: '0 10px', height: 22, background: P.white(0.93), position: 'relative', flex: 'none' } },
        ['File', 'Edit', 'Insert', 'Format', 'Cell', 'Evaluation', 'Palettes', 'Help'].map((s) => T(s, { size: 10.5, nowrap: true })),
        Spacer(),
        T('Tungsten Language 1.0 · 100%', { size: 10.5, color: P.white(0.45), nowrap: true }),
        div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 1, background: P.white(0.78) })),
      V({ align: 'leading', spacing: 5, style: { padding: '10px 8px 10px 12px', flex: '1 1 0', minHeight: 0, background: '#fff', justifyContent: 'flex-start' } },
        AlJabr.cells.map((c, k) => {
          const at = 0.03 + 0.07 * k;
          const node = cell(c, numbers[k]);
          node.style.opacity = smooth(t, at, at + 0.05);
          return node;
        })));
  };

  // ---- PhoenicianFont
  const Phoenician = P.x.PhoenicianFont = {
    letters: [['𐤀', 'A'], ['𐤁', 'B'], ['𐤂', 'C G'], ['𐤃', 'D'], ['𐤄', 'E'], ['𐤅', 'F U V W Y'], ['𐤆', 'Z'], ['𐤇', 'H'], ['𐤈', 'Θ'], ['𐤉', 'I J'], ['𐤊', 'K'],
      ['𐤋', 'L'], ['𐤌', 'M'], ['𐤍', 'N'], ['𐤎', 'Ξ'], ['𐤏', 'O'], ['𐤐', 'P'], ['𐤑', '—'], ['𐤒', 'Q'], ['𐤓', 'R'], ['𐤔', 'S'], ['𐤕', 'T']],
    fonts: [['Cuneiform', '600+ glyphs'], ['Egyptian Hieroglyphs', '700+ glyphs'], ['Linear B', 'discontinued'], ['Oracle Bone', '4,000+ glyphs'], ['Phoenician', '22 glyphs']],
    facts: ['22 glyphs. No vowels: supply your own (the Greeks will).',
      'Designed by: nobody in particular. Distributed by: every ship out of Tyre and Byblos.',
      'Licence: free to adapt. Greek, Aramaic, Hebrew, Arabic and Latin are all forks.',
      'Can be learned in a week, which puts a lot of scribes out of work.'],
  };
  Phoenician.searchText = ['Font Book', 'Phoenician Regular', 'All Fonts'].concat(Phoenician.fonts.map((f) => f[0] + ': ' + f[1]), Phoenician.facts);

  P.artifacts.fontBook = (a, t) => {
    const cellW = (a.size[0] - 164 - 32 - 50) / 11;
    return H({ spacing: 0, style: { alignItems: 'stretch' } },
      V({ align: 'leading', spacing: 2, style: { padding: 10, width: 164, background: P.Desk.gray(0.17), alignItems: 'stretch' } },
        T('All Fonts', { size: 10, weight: 'semibold', color: P.Desk.text(0.5), style: { paddingLeft: 8, paddingBottom: 3 } }),
        Phoenician.fonts.map(([name, glyphs]) => {
          const selected = name === 'Phoenician';
          return V({ align: 'leading', spacing: 0, style: { color: selected ? '#fff' : P.Desk.text(0.85), padding: '4px 8px', borderRadius: 5, background: selected ? accent() : 'transparent' } },
            T(name, { size: 12, weight: selected ? 'semibold' : 'regular', lineLimit: 1 }),
            T(glyphs, { size: 9, opacity: 0.65 }));
        }),
        Spacer()),
      V({ align: 'leading', spacing: 9, style: { color: P.Desk.text(), padding: 16, flex: '1 1 0', minWidth: 0, background: P.Desk.gray(0.12), alignItems: 'stretch' } },
        H({ align: 'firstTextBaseline' },
          T('Phoenician Regular', { size: 17, weight: 'semibold', nowrap: true }),
          Spacer(),
          frame({ height: 18, padding: '0 8px', borderRadius: 9, background: accent() }, T('New · ~1050 BCE', { size: 10, weight: 'semibold', color: '#fff', nowrap: true }))),
        V({ spacing: 5, style: { alignItems: 'stretch' } },
          [0, 1].map((row) => H({ spacing: 5 },
            Array.from({ length: 11 }, (_, col) => {
              const k = row * 11 + col, at = 0.05 + 0.025 * k;
              return V({ spacing: 1, style: { flex: '1 1 0', minWidth: 0, height: 46, justifyContent: 'center', borderRadius: 5, background: P.Desk.text(0.07), opacity: smooth(t, at, at + 0.05) } },
                centred(Phoenician.letters[k][0], { size: 22, nowrap: true }, cellW),
                P.textWidth(Phoenician.letters[k][1], 7, 'semibold') > cellW
                  ? T(Phoenician.letters[k][1], { size: 7, weight: 'semibold', color: P.Desk.text(0.55), nowrap: true, minScale: 0.6, fitWidth: cellW })
                  : centred(Phoenician.letters[k][1], { size: 7, weight: 'semibold', color: P.Desk.text(0.55), nowrap: true }, cellW));
            })))),
        V({ align: 'leading', spacing: 4 },
          Phoenician.facts.map((f, k) => T(f, { size: 11, color: P.Desk.text(k === 0 ? 1 : 0.75), opacity: smooth(t, 0.6 + 0.07 * k, 0.67 + 0.07 * k), style: { top: -0.5 } }))),
        Spacer(0)));
  };

  // ---- PyramidCAD
  const CAD = P.x.PyramidCAD = (() => {
    const half = 11.5, height = 14.66, courses = 12;
    const stones = [];
    const h = height / courses;
    for (let k = 0; k < courses; k++) {
      const side = 2 * half * (1 - (k + 0.5) / courses);
      stones.push({ x: 0, y: 0, z: k * h, w: side, d: side, h, layer: 0, at: 0.1 + (0.5 * k) / courses });
    }
    stones.push({ x: 0, y: 0, z: -3.2, w: 1.4, d: 0.8, h: 0.4, layer: 2, at: 0.7 });
    stones.push({ x: 0, y: 0, z: 2.1, w: 0.6, d: 0.55, h: 0.6, layer: 2, at: 0.73 });
    stones.push({ x: 0, y: -1.6, z: 4.3, w: 1.05, d: 0.55, h: 0.6, layer: 2, at: 0.76 });
    for (const s of stones) {
      s.corners = Array.from({ length: 8 }, (_, k) => [s.x + ((k & 1) === 0 ? -1 : 1) * s.w / 2, s.y + ((k & 2) === 0 ? -1 : 1) * s.d / 2, s.z + ((k & 4) === 0 ? 0 : s.h)]);
    }
    const lines = [
      [[0, 9.7, 1.7], [0, 1.5, -3]], [[0, 1.5, -3], [0, 0.4, -3]],
      [[0, 7, 0.35], [0, 3.2, 2.1]], [[0, 3.2, 2.1], [0, 0.3, 2.1]],
      [[0, 3.2, 2.1], [0, -1.05, 4.3]], [[0, 3.2, 2.5], [0, -1.05, 4.7]],
      [[0, -1.35, 4.9], [0, 3.72, 9.92]], [[0, -1.85, 4.9], [0, -5.12, 8.12]],
    ].map((l) => ({ from: l[0], to: l[1], layer: 2, at: 0.7 }));
    const corners = [[-half, -half, 0], [half, -half, 0], [half, half, 0], [-half, half, 0]];
    corners.forEach((c, k) => {
      lines.push({ from: c, to: corners[(k + 1) % 4], layer: 1, at: 0.84 });
      lines.push({ from: c, to: [0, 0, height], layer: 1, at: 0.84 });
    });
    const cap = [[-0.9, -0.9, height - 1.15], [0.9, -0.9, height - 1.15], [0.9, 0.9, height - 1.15], [-0.9, 0.9, height - 1.15]];
    cap.forEach((c, k) => lines.push({ from: c, to: cap[(k + 1) % 4], layer: 3, at: 0.93 }));
    const out = {
      half, height, courses, stones, lines,
      edges: [[0, 1], [1, 3], [3, 2], [2, 0], [4, 5], [5, 7], [7, 6], [6, 4], [0, 4], [1, 5], [2, 6], [3, 7]],
      commands: [
        [0.02, 'Command: _Box  Limestone block, 2.5 tons'],
        [0.1, 'Command: _Array  Number of items: 2,300,000  (one every three minutes, for 20 years)'],
        [0.36, 'Command: _Orient  To: true north  Error: 0.06°  (compass: not invented)'],
        [0.7, 'Command: _BooleanDifference  Passages, Grand Gallery, 3 chambers  (client changed his mind twice)'],
        [0.84, 'Command: _Loft  Casing: white Tura limestone  Slope: 51°50\''],
        [0.93, 'Command: _Render  Tallest building on Earth for the next 3,800 years'],
      ],
      // name, colour [r, g, b], on
      layers: [
        ['Core blocks', [0.1, 0.1, 0.1], true], ['Casing', [0.1, 0.35, 0.75], true],
        ['Chambers', [0.6, 0.15, 0.5], true], ['Capstone', [0.75, 0.5, 0], true],
        ['Construction ramps', [0.6, 0.6, 0.6], false], ['Treasure', [0.6, 0.6, 0.6], false],
      ],
      note: 'Ramps: deleted after use. No backup',
      properties: ['Client: Khufu', 'Deadline: his death', 'Units: royal cubits', 'Blocks: 2,300,000'],
      status: ['CPlane', 'x 0.00', 'y 0.00', 'z 0.00', 'Royal cubits', 'Grid Snap', 'Ortho', 'Osnap: North', 'Pulley: not installed'],
    };
    out.searchText = out.commands.map((c) => c[1]).concat(out.layers.map((l) => l[0]), out.status, out.properties, ['Top', 'Perspective', 'Front', 'Right', 'Layers', out.note, 'Properties']);
    return out;
  })();

  /// `fx`: the fraction of a point the viewport's left edge is at in the window (the right-hand pair start at 399.5).
  const cadViewport = (kind, t, width, height, fx = 0) => {
    // (WebKit only puts a canvas on whole points, and stretches one whose size isn't whole: so the canvas starts
    // on the whole point before, is a whole number of points wide, and the drawing is moved by the fraction inside it.)
    const canvas = P.Canvas(Math.ceil(width + fx), Math.ceil(height), (ctx) => {
      const w = width, h = height;
      ctx.translate(fx, 0);
      const upright = kind === 'Front' || kind === 'Right';
      const scale = Math.min(w, h * (upright ? 2.2 : 1)) / 33;
      const cx = w / 2, cy = kind === 'Top' ? h / 2 : kind === 'Perspective' ? h * 0.68 : h * 0.76;
      const turn = 0.6, tilt = 0.5;
      const project = (p) => {
        const x = p[0], y = p[1], z = p[2];
        if (kind === 'Top') return [cx + x * scale, cy - y * scale];
        if (kind === 'Front') return [cx + x * scale, cy - z * scale];
        if (kind === 'Right') return [cx + y * scale, cy - z * scale];
        const rx = x * Math.cos(turn) - y * Math.sin(turn), ry = x * Math.sin(turn) + y * Math.cos(turn);
        const depth = 1 / (1 + ry * 0.012);
        return [cx + rx * scale * depth, cy - (z * Math.cos(tilt) + ry * Math.sin(tilt)) * scale * depth];
      };
      const flat = !upright;
      const ground = (a, b) => (flat ? [a, b, 0] : kind === 'Front' ? [a, 0, b] : [0, a, b]);
      const seg = (a, b) => { const p = project(a), q = project(b); ctx.moveTo(p[0], p[1]); ctx.lineTo(q[0], q[1]); };
      const lo = flat ? -20 : -4, hi = flat ? 20 : 12;
      ctx.lineCap = 'butt'; ctx.lineJoin = 'miter';
      ctx.beginPath();
      for (let k = -20; k <= 20; k += 4) seg(ground(k, lo), ground(k, hi));
      for (let k = lo; k <= hi; k += 4) seg(ground(-20, k), ground(20, k));
      ctx.strokeStyle = P.white(0.5, 0.55); ctx.lineWidth = 0.5; ctx.stroke();
      ctx.beginPath(); seg(ground(-20, 0), ground(20, 0)); ctx.strokeStyle = P.rgb(0.65, 0.2, 0.2); ctx.lineWidth = 0.8; ctx.stroke();
      ctx.beginPath(); seg(ground(0, lo), ground(0, hi)); ctx.strokeStyle = P.rgb(0.2, 0.5, 0.2); ctx.lineWidth = 0.8; ctx.stroke();
      const yellow = P.rgb(0.95, 0.85, 0);
      for (const stone of CAD.stones) {
        if (!(t >= stone.at)) continue;
        const c = stone.corners.map(project);
        ctx.beginPath();
        // (Seen square on, edges fall on top of each other or shrink to a point. Core Graphics strokes the path as
        // one shape, so such an edge is drawn once; WebKit's canvas would draw it twice, and darker. Each line once.)
        const drawn = [];
        for (const [i, j] of CAD.edges) {
          const a = c[i], b = c[j], near = (p, q) => Math.abs(p[0] - q[0]) < 1e-6 && Math.abs(p[1] - q[1]) < 1e-6;
          if (near(a, b) || drawn.some(([p, q]) => (near(a, p) && near(b, q)) || (near(a, q) && near(b, p)))) continue;
          drawn.push([a, b]);
          ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]);
        }
        const fresh = t - stone.at < 0.04 && t < 0.97;
        ctx.strokeStyle = fresh ? yellow : P.arr(CAD.layers[stone.layer][1], stone.layer === 0 && t >= 0.84 ? 0.45 : 1);
        ctx.lineWidth = fresh ? 1 : 0.6; ctx.stroke();
      }
      for (const line of CAD.lines) {
        if (!(t >= line.at)) continue;
        ctx.beginPath(); seg(line.from, line.to);
        const fresh = t - line.at < 0.04 && t < 0.97;
        ctx.strokeStyle = fresh ? yellow : P.arr(CAD.layers[line.layer][1]);
        ctx.lineWidth = line.layer === 1 || fresh ? 1 : 0.7; ctx.stroke();
      }
    }, { position: 'absolute', left: -fx, top: 0 });
    return div({ width, height, position: 'relative', overflow: 'hidden', background: P.rgb(0.62, 0.64, 0.67), flex: 'none' },
      canvas,
      div({ position: 'absolute', left: 3, top: 3, height: 14, padding: '0 5px', borderRadius: 2, display: 'flex', alignItems: 'center', background: kind === 'Perspective' ? P.rgb(0.2, 0.4, 0.75) : P.white(0.3, 0.85) },
        T(kind, { size: 8.5, weight: 'semibold', color: '#fff', nowrap: true })));
  };

  P.artifacts.cad = (a, t) => {
    const mono = (text, color) => T(text, { size: 9.5, design: 'monospaced', color, lineLimit: 1 });
    const shown = CAD.commands.filter((c) => t >= c[0]).slice(-3);
    const currentLayer = t < 0.7 ? 0 : t < 0.84 ? 2 : t < 0.93 ? 1 : 3;
    const midH = a.size[1] - 62 - 20, vw = (a.size[0] - 47 - 150 - 4 - 2) / 2, vh = (midH - 4 - 2) / 2;
    const symbols = ['cursorarrow', 'point.topleft.down.to.point.bottomright.curvepath', 'circle', 'rectangle', 'cube', 'cylinder',
      'arrow.up.and.down.and.arrow.left.and.right', 'arrow.triangle.2.circlepath', 'square.on.square', 'scissors',
      'ruler', 'circle.dotted', 'square.3.layers.3d', 'sun.max', 'hand.raised', 'magnifyingglass'];
    // (The buttons' half-point outlines are drawn in a canvas: as CSS borders WebKit would move them to whole pixels.)
    const tools = div({ width: 47, position: 'relative', flex: 'none' },
      P.Canvas(47, 8 * 21 + 5, (ctx) => {
        for (let k = 0; k < 16; k++) {
          const x = 4 + (k % 2) * 21, y = 4 + Math.floor(k / 2) * 21, r = 3;
          ctx.beginPath();
          ctx.moveTo(x + r, y); ctx.arcTo(x + 18, y, x + 18, y + 18, r); ctx.arcTo(x + 18, y + 18, x, y + 18, r); ctx.arcTo(x, y + 18, x, y, r); ctx.arcTo(x, y, x + 18, y, r); ctx.closePath();
          ctx.fillStyle = k === 4 ? P.rgb(0.75, 0.83, 0.95) : '#fff'; ctx.fill();
          ctx.strokeStyle = P.white(0.75); ctx.lineWidth = 0.5; ctx.stroke();
        }
      }, { position: 'absolute', left: 0, top: 0 }),
      V({ spacing: 3, style: { padding: 4, width: 47, justifyContent: 'flex-start', position: 'relative' } },
        Array.from({ length: 8 }, (_, r) => H({ spacing: 3 },
          [0, 1].map((c) => frame({ width: 18, height: 18 }, Sym(symbols[r * 2 + c], { size: 9, color: P.white(0.25) })))))));
    const panel = V({ align: 'leading', spacing: 0, style: { width: 150, background: P.white(0.93), alignItems: 'stretch', justifyContent: 'flex-start' } },
      frame({ height: 20, padding: '0 7px', justifyContent: 'flex-start' }, T('Layers', { size: 9.5, weight: 'bold', color: '#000' })),
      CAD.layers.map(([name, color, on], k) => {
        const current = k === currentLayer;
        return H({ spacing: 5, style: { padding: '0 6px', height: 18, background: current ? P.rgb(0.8, 0.87, 0.97) : k % 2 === 0 ? '#fff' : P.white(0.96) } },
          frame({ width: 8 }, current ? Sym('checkmark', { size: 7, weight: 'bold', color: '#000' }) : null),
          T(name, { size: 9.5, weight: current ? 'semibold' : 'regular', color: on ? '#000' : P.white(0.55), lineLimit: 1 }),
          Spacer(0),
          Sym(on ? 'lightbulb.fill' : 'lightbulb.slash', { size: 8, color: on ? P.rgb(0.9, 0.7, 0.1) : P.white(0.6) }),
          div({ width: 9, height: 9, borderRadius: 1.5, background: P.arr(color), flex: 'none' }));
      }),
      T(CAD.note, { size: 8.5, italic: true, color: P.white(0.5), style: { padding: '5px 7px 0', paddingRight: 7 + P.textWidth(' ', 8.5, 'regular', 'default', { italic: true }), marginRight: 0 } }),
      div({ height: 1, marginTop: 8, background: P.white(0.75) }),
      frame({ height: 20, padding: '0 7px', justifyContent: 'flex-start' }, T('Properties', { size: 9.5, weight: 'bold', color: '#000' })),
      V({ align: 'leading', spacing: 3, style: { padding: '0 7px' } },
        CAD.properties.map((p) => T(p, { size: 9, color: P.white(0.25) }))));
    return V({ spacing: 0, style: { background: P.white(0.9), alignItems: 'stretch' } },
      V({ align: 'leading', spacing: 1.5, style: { padding: '5px 8px 0', height: 62, background: '#fff', position: 'relative', justifyContent: 'flex-start', flex: 'none' } },
        shown.map((c) => mono(c[1], P.white(0.3))),
        mono('Command: ' + (Math.trunc(t * 16) % 2 === 0 ? '▏' : ' '), '#000'),
        div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 1, background: P.white(0.7) })),
      H({ spacing: 0, style: { alignItems: 'stretch', height: midH, flex: 'none' } },
        tools,
        V({ spacing: 2, style: { padding: 2, background: P.white(0.35) } },
          H({ spacing: 2 }, cadViewport('Top', t, vw, vh), cadViewport('Perspective', t, vw, vh, (47 + 2 + vw + 2) % 1)),
          H({ spacing: 2 }, cadViewport('Front', t, vw, vh), cadViewport('Right', t, vw, vh, (47 + 2 + vw + 2) % 1))),
        panel),
      H({ spacing: 12, style: { padding: '0 8px', height: 20, background: P.white(0.9), position: 'relative', flex: 'none' } },
        CAD.status.map((s, k) => T(s, { nowrap: true, size: 9, weight: k === 5 || k === 7 ? 'bold' : 'regular', color: k === 8 ? P.white(0.55) : P.white(0.2) })),
        Spacer(0),
        div({ position: 'absolute', left: 0, right: 0, top: 0, height: 1, background: P.white(0.7) })));
  };

  // Everything here is drawn with the system's font smoothing, as the app's text is.
  for (const k of ['statusPage', 'heliocentric', 'exchange', 'poll', 'notebook', 'fontBook', 'cad']) { const f = P.artifacts[k]; P.artifacts[k] = (a, t) => smoothed(f(a, t)); }
  for (const k of ['biosBoot', 'earlyDialog']) { const f = P.views[k]; P.views[k] = (...args) => smoothed(f(...args)); }
  { const f = P.x.BrowserBar; P.x.BrowserBar = (...args) => smoothed(f(...args)); }
})();
