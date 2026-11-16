// CosmicArtifacts.swift, the middle third of its views: FlyerCAD, TelephoneSchematic, DeclarationDoc,
// GitGraph / PrimateGit, WallAlert, PrintQueue, WalletApp.
(function () {
  const P = window.P, { V, H, Z, Sym, Spacer, div } = P;
  /// P.T, moved down by what these windows' pictures from the app show it to be off by at a size (P.T puts every
  /// size half a point up; at these sizes the app's text sits lower). Drop this if ui.js learns it.
  const textNudge = { 8.5: 0.5, 9: 0.5, 11: 0.5, 12: 0.5, 13: 0.5, 14: 0.5, 15: 0.5, 24: 0.5 };
  const T = (s, o = {}) => {
    const n = textNudge[o.size === undefined ? 13 : o.size];
    return n ? P.T(s, Object.assign({}, o, { style: Object.assign({ top: -0.5 + n }, o.style) })) : P.T(s, o);
  };
  const smooth = P.smooth;

  // ---- private helpers

  /// The width of a line of text (cached: views are rebuilt every frame).
  const widths = new Map();
  const tw = (s, size = 13, weight = 'regular', design = 'default', extra) => {
    const key = [s, size, weight, design, extra && extra.digits ? 1 : 0, extra && extra.italic ? 1 : 0].join('|');
    let w = widths.get(key);
    if (w === undefined) { w = P.textWidth(s, size, weight, design, extra); widths.set(key, w); }
    return w;
  };
  /// What a Canvas's resolved text measures as: the app's widths come out a hair (about 0.25%) under WebKit's,
  /// rounded up to the pixel. (Fitted to the label boxes in the app's pictures of the git graph.)
  const measured = (s, size, weight, design, extra) => Math.ceil(tw(s, size, weight, design, extra) * 0.9975 * 2) / 2;
  /// A single line of text on its own width, rounded up to the pixel as SwiftUI sizes a Text.
  const Tn = (s, o = {}) => T(s, Object.assign({}, o, { nowrap: true, style: Object.assign({ width: Math.ceil(tw(String(s), o.size, o.weight, o.design, o) * 2 - 0.001) / 2, flex: 'none', overflow: 'visible' }, o.style) }));

  /// A shape's .stroke(color, lineWidth:) as an overlay: centred on the edge of its (position: relative) parent.
  const strokeOverlay = (color, w = 1, radius = 0) => div({ position: 'absolute', left: -w / 2, top: -w / 2, right: -w / 2, bottom: -w / 2, border: `${w}px solid ${color}`, borderRadius: radius === '50%' ? '50%' : radius ? radius + w / 2 : 0, pointerEvents: 'none' });
  /// The same for a line width that isn't whole pixels on both sides (1.5): drawn as a shape so it's antialiased as the app's is.
  const svgStroke = (color, w, circle) => {
    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns, 'svg');
    svg.setAttribute('style', 'position:absolute;left:0;top:0;width:100%;height:100%;overflow:visible;pointer-events:none');
    const shape = document.createElementNS(ns, circle ? 'ellipse' : 'rect');
    const attrs = circle ? { cx: '50%', cy: '50%', rx: '50%', ry: '50%' } : { x: 0, y: 0, width: '100%', height: '100%' };
    for (const k in attrs) shape.setAttribute(k, attrs[k]);
    shape.setAttribute('fill', 'none'); shape.setAttribute('stroke', color); shape.setAttribute('stroke-width', w);
    svg.appendChild(shape);
    return svg;
  };
  /// .frame(width:height:) around a child, centred.
  const frame = (w, h, kid, style) => div(Object.assign({ width: w, height: h, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, style), kid);
  /// Label(title, systemImage:): the symbol, then the title, 8 apart; the symbol takes about 4% more room than the
  /// symbol table says (both fitted to the app's pictures).
  const Label = (text, symbol, o, spacing = 8) => H({ spacing, style: { color: o.color } }, frame(P.symSize(symbol, o.size, o.weight)[0] * 1.04, null, Sym(symbol, { size: o.size, weight: o.weight })), Tn(text, o));

  /// Text drawn into a canvas (ctx.draw(Text, at:, anchor:)): its box centred vertically on y; anchor 'leading' | 'center' | 'trailing'.
  const canvasFont = (o) => `${o.italic ? 'italic ' : ''}${P.weight(o.weight)} ${o.size || 13}px ${P.family(o.design)}`;
  const ctext = (ctx, s, x, y, o) => {
    ctx.save();
    ctx.font = canvasFont(o);
    ctx.fillStyle = o.color;
    ctx.textBaseline = 'alphabetic';
    const m = ctx.measureText(s);
    const by = y - P.lineHeight(o.size || 13, o.design === 'serif' ? 'serif' : 'default') / 2 + m.fontBoundingBoxAscent + (o.dy || 0);
    if (o.digits) {
      // (.monospacedDigit(): a canvas can't ask for tabular figures, so each character goes where the page would put it.)
      const total = tw(s, o.size, o.weight, o.design, o);
      let x0 = o.anchor === 'center' ? x - total / 2 : o.anchor === 'trailing' ? x - total : x;
      ctx.textAlign = 'left';
      for (let i = 0; i < s.length; i++) {
        const adv = tw(s.slice(0, i + 1), o.size, o.weight, o.design, o) - (i ? tw(s.slice(0, i), o.size, o.weight, o.design, o) : 0);
        ctx.fillText(s[i], x0 + (/[0-9]/.test(s[i]) ? (adv - ctx.measureText(s[i]).width) / 2 : 0), by);
        x0 += adv;
      }
    } else {
      // (Fitted to the app's pictures: its box for monospaced text is the width rounded up to the pixel, the ink at the leading end.)
      const slack = o.design === 'monospaced' && (o.anchor === 'center' || o.anchor === 'trailing') ? Math.ceil(m.width * 2) / 2 - m.width : 0;
      ctx.textAlign = o.anchor === 'center' ? 'center' : o.anchor === 'trailing' ? 'right' : 'left';
      ctx.fillText(s, x - (o.anchor === 'center' ? slack / 2 : slack), by);
    }
    ctx.restore();
  };
  const lines = (ctx, pts, color, width, extra) => {
    ctx.save();
    ctx.beginPath();
    pts.forEach((p, k) => (k ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1])));
    if (extra) Object.assign(ctx, extra);
    ctx.strokeStyle = color; ctx.lineWidth = width; ctx.stroke();
    ctx.restore();
  };
  const rect = (ctx, x, y, w, h, fill, stroke, lw) => {
    if (fill) { ctx.fillStyle = fill; ctx.fillRect(x, y, w, h); }
    if (stroke) { ctx.strokeStyle = stroke; ctx.lineWidth = lw; ctx.strokeRect(x, y, w, h); }
  };

  // ---- FlyerCAD

  const FlyerCAD = (() => {
    const fabric = [0.93, 0.9, 0.8], wood = P.rgb(0.55, 0.42, 0.28);
    const p = [];
    const panel = (x0, x1, y0, y1, z) => p.push({ points: [[x0, y0, z], [x1, y0, z], [x1, y1, z], [x0, y1, z]], fill: fabric, width: 1 });
    const rod = (a, b, w = 1) => p.push({ points: [a, b], fill: null, width: w });
    for (let bay = 0; bay < 8; bay++) {
      const x0 = -6.15 + bay * 12.3 / 8, x1 = x0 + 12.3 / 8;
      panel(x0, x1, -1, 1, 0);
      panel(x0, x1, -1, 1, 1.9);
    }
    for (let k = 0; k <= 8; k++) {
      const x = -6 + k * 1.5;
      rod([x, 0.85, 0], [x, 0.85, 1.9]);
      rod([x, -0.85, 0], [x, -0.85, 1.9]);
    }
    panel(-2.4, 2.4, 2.7, 3.4, 0.45);
    panel(-2.4, 2.4, 2.7, 3.4, 1.05);
    for (const x of [-0.75, 0.75]) {
      rod([x, 3.05, 0.45], [x, 3.05, 1.05]);
      rod([x, 1, 1.9], [x, 3.05, 1.05]);
      rod([x, 3.05, 0.45], [x, 2.2, -0.55], 1.5);
      rod([x, 2.2, -0.55], [x, -1.2, -0.55], 1.5);
      rod([x, 0.85, 0], [x, 0.85, -0.55]);
      rod([x, -0.85, 0], [x, -0.85, -0.55]);
    }
    for (const x of [-0.3, 0.3]) p.push({ points: [[x, -3.0, 0.2], [x, -3.6, 0.2], [x, -3.6, 1.9], [x, -3.0, 1.9]], fill: fabric, width: 1 });
    rod([0, -1, 0], [0, -3.3, 0.2]);
    rod([0, -1, 1.9], [0, -3.3, 1.9]);
    const g = (w) => [w, w, w];
    p.push({ points: [[0.25, -0.35, 0.02], [0.85, -0.35, 0.02], [0.85, 0.4, 0.02], [0.25, 0.4, 0.02]], fill: g(0.45), width: 1 });
    p.push({ points: [[0.25, -0.35, 0.45], [0.85, -0.35, 0.45], [0.85, 0.4, 0.45], [0.25, 0.4, 0.45]], fill: g(0.55), width: 1 });
    p.push({ points: [[0.25, -0.35, 0.02], [0.85, -0.35, 0.02], [0.85, -0.35, 0.45], [0.25, -0.35, 0.45]], fill: g(0.5), width: 1 });
    p.push({ points: [[0.85, -0.35, 0.02], [0.85, 0.4, 0.02], [0.85, 0.4, 0.45], [0.85, -0.35, 0.45]], fill: g(0.4), width: 1 });
    for (const x of [-1.6, 1.6]) rod([0.55, -0.2, 0.3], [x, -1.25, 0.95]);
    return { parts: p, fabric, wood };
  })();

  const cadRed = P.rgb(0.75, 0.2, 0.15);
  const cadRibbon = () => V({ spacing: 0, style: { alignSelf: 'stretch', background: P.white(0.9) } },
    H({ spacing: 14, style: { alignSelf: 'stretch', padding: '0 8px', height: 50 } },
      [['cube', 'Insert\nComponents'], ['link', 'Mate'], ['square.grid.3x3', 'Linear\nPattern'], ['arrow.up.and.down.and.arrow.left.and.right', 'Move\nComponent'],
        ['scissors', 'Section\nView'], ['ruler', 'Measure'], ['scalemass', 'Mass\nProperties'], ['wind', 'Flow\nSimulation']].map(([symbol, label]) =>
        V({ spacing: 2, style: { width: 58 } },
          frame(null, 18, Sym(symbol, { size: 15, color: cadRed })),
          T(label, { size: 8.5, align: 'center', color: P.white(0.2) }))),
      Spacer()),
    H({ spacing: 0, style: { alignSelf: 'stretch', background: P.white(0.8) } },
      ['Assembly', 'Layout', 'Sketch', 'Evaluate', 'Simulation'].map((tab) =>
        frame(null, 18, Tn(tab, { size: 10, weight: tab === 'Assembly' ? 'semibold' : 'regular', color: P.white(0.15) }), { padding: '0 10px', background: tab === 'Assembly' ? P.white(0.97) : 'transparent' })),
      Spacer()));

  const cadTree = (t) => {
    const rows = [
      ['cube.fill', 'Flyer I  (Default)', 0], ['clock', 'History', 1], ['ruler', 'Sensors', 1], ['a.square', 'Annotations', 1],
      ['square', 'Front Plane', 1], ['square', 'Top Plane', 1], ['square', 'Right Plane', 1], ['scope', 'Origin', 1],
      ['rectangle.fill', 'Wing, upper <spruce, muslin>', 1], ['rectangle.fill', 'Wing, lower', 1], ['line.3.horizontal', 'Strut ×18', 1],
      ['rectangle.fill', 'Elevator (canard)', 1], ['rectangle.portrait.fill', 'Rudder ×2', 1], ['fanblades.fill', 'Propeller ×2', 1],
      ['engine.combustion.fill', 'Engine, 4 cyl, 12 hp', 1], ['figure.pool.swim', 'Pilot (prone)', 1], ['link', 'Mates', 1],
    ];
    // (Wide enough for its longest name, which was cut short.)
    return V({ align: 'leading', spacing: 3, style: { padding: 8, width: 194, alignSelf: 'stretch', background: P.white(0.97), position: 'relative', flex: 'none' } },
      rows.map((row, k) => H({ spacing: 5, style: { paddingLeft: row[2] * 10, maxWidth: '100%', opacity: smooth(t, 0.02 * k, 0.02 * k + 0.1) } },
        frame(13, null, Sym(row[0], { size: 9, color: k === 0 ? cadRed : P.rgb(0.2, 0.4, 0.7) })),
        T(row[1], { size: 10, weight: k === 0 ? 'semibold' : 'regular', color: P.white(0.12), lineLimit: 1, style: { flex: '0 1 auto' } }))),
      div({ position: 'absolute', right: 0, top: 0, bottom: 0, width: 1, background: P.white(0.75) }));
  };

  const cadViewport = (t, W, Hh) => P.Canvas(W, Hh, (ctx, w, h) => {
    const yaw = 0.55 + 0.9 * t, pitch = 0.42;
    const scale = Math.min(w / 14, h / 8.4);
    const cx = w / 2, cy = h * 0.6;
    const turned = (q) => {
      const x = q[0] * Math.cos(yaw) - q[1] * Math.sin(yaw), y = q[0] * Math.sin(yaw) + q[1] * Math.cos(yaw);
      return { x, depth: y * Math.cos(pitch) - q[2] * Math.sin(pitch), up: q[2] * Math.cos(pitch) + y * Math.sin(pitch) };
    };
    const point = (q) => { const v = turned(q); return [cx + v.x * scale, cy - v.up * scale]; };
    const parts = FlyerCAD.parts.slice();
    for (const x of [-1.6, 1.6]) {
      const a = t * 40 * (x < 0 ? 1 : -1);
      parts.push({ points: [[x + 1.3 * Math.cos(a), -1.3, 0.95 + 1.3 * Math.sin(a)], [x - 1.3 * Math.cos(a), -1.3, 0.95 - 1.3 * Math.sin(a)]], fill: null, width: 3 });
    }
    const sorted = parts.map((part) => [part, part.points.map((q) => turned(q).depth).reduce((a, b) => a + b, 0) / part.points.length]).sort((a, b) => (a[1] > b[1] ? -1 : b[1] > a[1] ? 1 : 0));
    const edge = P.white(0.18);
    for (const [part] of sorted) {
      ctx.beginPath();
      part.points.map(point).forEach((q, k) => (k ? ctx.lineTo(q[0], q[1]) : ctx.moveTo(q[0], q[1])));
      if (part.fill) {
        ctx.closePath();
        ctx.fillStyle = P.arr(part.fill, 0.92); ctx.fill();
        ctx.strokeStyle = P.white(0.18, 0.7); ctx.lineWidth = 0.7; ctx.lineCap = 'butt'; ctx.stroke();
      } else {
        ctx.strokeStyle = part.width > 2 ? FlyerCAD.wood : edge; ctx.lineWidth = part.width; ctx.lineCap = 'round'; ctx.stroke();
      }
    }
    ctx.lineCap = 'butt';
    const a = point([-6.15, 1.5, 1.9]), b = point([6.15, 1.5, 1.9]);
    ctx.beginPath();
    ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]);
    for (const [tip, e] of [[a, point([-6.15, 1.05, 1.9])], [b, point([6.15, 1.05, 1.9])]]) { ctx.moveTo(tip[0], tip[1]); ctx.lineTo(e[0], e[1]); }
    ctx.strokeStyle = P.rgb(0.2, 0.35, 0.7); ctx.lineWidth = 0.8; ctx.stroke();
    const mid = point([0, 1.5, 1.9]);
    const bw = measured('12.29 m', 10, 'regular', 'default', { digits: true }), bh = P.lineHeight(10);
    ctx.beginPath(); ctx.roundRect(mid[0] - bw / 2 - 3, mid[1] - bh / 2 - 1, bw + 6, bh + 2, 2);
    ctx.fillStyle = P.rgb(0.94, 0.96, 1); ctx.fill();
    ctext(ctx, '12.29 m', mid[0], mid[1], { size: 10, digits: true, color: P.rgb(0.15, 0.3, 0.65), anchor: 'center' });
    const o = [30, h - 30];
    for (const [axis, color, name] of [[[1, 0, 0], P.sys('red'), 'X'], [[0, 1, 0], P.sys('green'), 'Y'], [[0, 0, 1], P.sys('blue'), 'Z']]) {
      const v = turned(axis);
      const tip = [o[0] + v.x * 20, o[1] - v.up * 20];
      lines(ctx, [o, tip], color, 1.5);
      ctext(ctx, name, tip[0] + (tip[0] - o[0]) * 0.3, tip[1] + (tip[1] - o[1]) * 0.3, { size: 8, weight: 'bold', color, anchor: 'center' });
    }
    ctext(ctx, 'Kitty Hawk, 17 December 1903 · first flight: 12 s, 37 m', w - 10, h - 12, { size: 10, color: P.white(0.3), anchor: 'trailing' });
  }, { background: `linear-gradient(180deg, ${P.rgb(0.86, 0.9, 0.96)}, ${P.rgb(0.97, 0.98, 1)})` });

  P.artifacts.flyerCAD = (a, t) => {
    const [W, Hh] = a.size;
    return V({ spacing: 0, style: { background: P.white(0.92) } },
      cadRibbon(),
      H({ spacing: 0, style: { alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, alignItems: 'stretch' } }, cadTree(t), cadViewport(t, W - 194, Hh - 68 - 20)),
      H({ spacing: 14, style: { alignSelf: 'stretch', padding: '0 10px', height: 20, background: P.white(0.86), color: P.white(0.3) } },
        Tn('Fully Defined', { size: 10 }), Tn('Editing Assembly', { size: 10 }), Spacer(),
        Tn('Span 12.29 m · Mass 274 kg · 12 hp', { size: 10 }), Tn('MKS', { size: 10 })));
  };

  // ---- TelephoneSchematic

  const schStrip = (symbols, vertical) => {
    const icons = symbols.map((name) => frame(22, 22, Sym(name, { size: 11, color: P.white(0.3) })));
    return vertical
      ? V({ spacing: 2, style: { padding: '6px 0', width: 30, alignSelf: 'stretch', background: P.white(0.9), flex: 'none' } }, icons, Spacer())
      : H({ spacing: 2, style: { padding: '0 6px', height: 30, alignSelf: 'stretch', background: P.white(0.9), flex: 'none' } }, icons, Spacer());
  };

  const schSheet = (t, W, Hh) => P.Canvas(W, Hh, (ctx, w, h) => {
    const wire = P.rgb(0, 0.52, 0), symbol = P.rgb(0.52, 0, 0), body = P.rgb(1, 1, 0.76), ref = P.rgb(0, 0.42, 0.42), note = P.rgb(0, 0, 0.62);
    const symbol7 = P.rgb(0.52, 0, 0, 0.7);
    ctx.fillStyle = P.white(0.72);
    for (let i = 0; 10 + i * 12.7 < w; i++) for (let j = 0; 10 + j * 12.7 < h; j++) ctx.fillRect(10 + i * 12.7, 10 + j * 12.7, 1, 1);
    rect(ctx, 6, 6, w - 12, h - 12, null, symbol7, 1);

    // (The receiver's side stops short of the frame by the width of its notes, which are to its right.)
    const left = w * 0.14, right = w * 0.78, top = h * 0.36, bottom = h * 0.68;
    const midY = (top + bottom) / 2;
    const line = (pts, color, width = 1.6) => lines(ctx, pts, color, width);
    const text = (s, at, color, o = {}) => ctext(ctx, s, at[0], at[1], { size: o.size || 10, design: 'monospaced', color, anchor: o.anchor || 'leading', italic: o.italic });
    const mkX0 = left + (right - left) * 0.16, mkX1 = mkX0 + 54;
    line([[left, midY - 16], [left, top], [mkX0, top]], wire);
    line([[mkX1, top], [right, top], [right, midY - 26]], wire);
    line([[right, midY + 26], [right, bottom], [left, bottom], [left, midY + 16]], wire);

    [-12, -4, 4, 12].forEach((dy, k) => {
      const half = k % 2 === 0 ? 13 : 7;
      line([[left - half, midY + dy], [left + half, midY + dy]], symbol, k % 2 === 0 ? 1.4 : 3);
    });
    line([[left, midY - 16], [left, midY - 12]], symbol);
    line([[left, midY + 12], [left, midY + 16]], symbol);
    text('+', [left + 16, midY - 15], symbol);
    text('BT1', [left - 20, midY - 6], ref, { anchor: 'trailing' });
    text('Battery', [left - 20, midY + 7], ref, { anchor: 'trailing' });

    const mk = { minX: mkX0, minY: top - 9, maxX: mkX1, maxY: top + 9 };
    rect(ctx, mk.minX, mk.minY, mkX1 - mkX0, 18, body, symbol, 1.4);
    line([[mk.minX + 6, mk.maxY + 12], [mk.maxX - 8, mk.minY - 12]], symbol, 1.2);
    line([[mk.maxX - 16, mk.minY - 11], [mk.maxX - 8, mk.minY - 12], [mk.maxX - 10, mk.minY - 4]], symbol, 1.2);
    text('MK1', [mk.minX, mk.minY - 34], ref);
    text('Liquid transmitter', [mk.minX, mk.minY - 22], ref);
    text('needle on a diaphragm, in acid water', [mk.minX - 4, mk.maxY + 22], ref, { size: 8.5 });

    ctx.beginPath();
    for (let k = 0; k < 4; k++) ctx.arc(right, midY - 19.5 + k * 13, 6.5, -Math.PI / 2, Math.PI / 2, false);
    ctx.strokeStyle = symbol; ctx.lineWidth = 1.4; ctx.stroke();
    line([[right - 6, midY - 26], [right - 6, midY + 26]], symbol, 1);
    text('LS1', [right + 16, midY - 12], ref);
    text('Receiver', [right + 16, midY], ref);
    text('magnet + reed', [right + 16, midY + 12], ref, { size: 8.5 });

    const wall = (mkX1 + right) / 2 + 20;
    ctx.save();
    ctx.setLineDash([5, 4]);
    lines(ctx, [[wall, top - 46], [wall, bottom + 22]], P.rgb(0, 0, 0.62, 0.6), 1);
    ctx.restore();
    text("Bell's laboratory", [wall - 8, bottom + 16], note, { size: 9, anchor: 'trailing' });
    text("Mr. Watson's room", [wall + 8, bottom + 16], note, { size: 9 });

    text('“Mr. Watson—come here—I want to see you.”', [left - 26, top - 62], note, { size: 11, italic: true });
    const sent = smooth(t, 0.15, 0.7);
    if (sent > 0 && sent < 1) {
      const x0 = mkX1 + (right - mkX1 - 30) * sent;
      const pts = [];
      for (let k = 0; k <= 30; k++) pts.push([x0 + k, top - Math.sin(k / 30 * 4 * Math.PI) * 6 * Math.sin(k / 30 * Math.PI)]);
      lines(ctx, pts, P.sys('orange'), 2);
    }
    if (sent >= 1) { text('heard, every word:', [right + 16, midY + 30], note, { size: 9, italic: true }); text('he came', [right + 16, midY + 41], note, { size: 9, italic: true }); }

    const bx = w - 6 - 214, by = h - 6 - 50;
    rect(ctx, bx, by, 214, 50, P.white(0.98), symbol7, 1);
    line([[bx, by + 17], [bx + 214, by + 17]], symbol7, 0.7);
    line([[bx, by + 34], [bx + 214, by + 34]], symbol7, 0.7);
    text('Title: The first telephone call', [bx + 6, by + 9], symbol, { size: 9 });
    text('A. G. Bell · 5 Exeter Place, Boston', [bx + 6, by + 26], symbol, { size: 8.5 });
    text('Date: 1876-03-10   Rev: 1   Sheet 1/1', [bx + 6, by + 42], symbol, { size: 8.5 });
  }, { background: P.rgb(0.96, 0.96, 0.94) });

  P.artifacts.telephoneSchematic = (a, t) => {
    const [W, Hh] = a.size;
    const st = (s) => Tn(s, { size: 10, digits: true });
    return V({ spacing: 0, style: { background: P.white(0.93) } },
      schStrip(['doc', 'folder', 'square.and.arrow.down', 'printer', 'arrow.uturn.backward', 'arrow.uturn.forward', 'magnifyingglass',
        'plus.magnifyingglass', 'minus.magnifyingglass', 'arrow.up.left.and.arrow.down.right', 'checklist', 'list.number', 'cpu'], false),
      H({ spacing: 0, style: { alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, alignItems: 'stretch' } },
        schStrip(['square.grid.3x3', 'ruler', 'cursorarrow.rays', 'eye'], true),
        schSheet(t, W - 60, Hh - 50),
        schStrip(['cursorarrow', 'triangle', 'bolt', 'line.diagonal', 'arrow.right.to.line', 'tag', 'circle.fill', 'xmark', 'textformat'], true)),
      H({ spacing: 14, style: { alignSelf: 'stretch', padding: '0 10px', height: 20, background: P.white(0.88), color: P.white(0.3) } },
        st('Z 1.40'), st('X 127.00  Y 88.90'), st('grid 1.27'), Spacer(), st('mm'), st('ERC: 0 errors, 0 warnings')));
  };

  // ---- DeclarationDoc

  const Decl = {
    jefferson: P.rgb(0.1, 0.45, 0.9), franklin: P.rgb(0.1, 0.6, 0.3), adams: P.rgb(0.85, 0.3, 0.5),
    before: 'We hold these truths to be ', first: 'sacred & undeniable', second: 'self-evident',
    after: ', that all men are created equal, that they are endowed by their Creator with certain unalienable Rights, that among these are Life, Liberty and the pursuit of Happiness.',
  };
  const declSentence = (t) => {
    const span = (s, style) => P.el('span', { style }, s);
    const plain = (s, style) => span(s, Object.assign({ color: '#000' }, style));
    // An editor's caret, with their name on a flag over it. It takes no room in the sentence: the caret is a bar between
    // two letters, and the flag is in the gap between this line and the one above. (As words of the sentence, which they
    // were, the caret and the name pushed the rest of the line along, and the flag covered the words above it.)
    const cursor = (name, color) => P.el('span', { style: { position: 'relative', display: 'inline-block', width: 0, height: '1em', verticalAlign: '-0.15em' } },
      P.el('span', { style: { position: 'absolute', left: -0.75, top: 0, bottom: 0, width: 1.5, background: color } }),
      P.el('span', { style: { position: 'absolute', left: -0.75, bottom: 'calc(100% - 2px)', height: 8.5, lineHeight: '8.5px', padding: '0 3px', borderRadius: '2px 2px 2px 0', whiteSpace: 'nowrap',
        fontFamily: P.family('default'), fontSize: 7.5, fontWeight: 600, color: '#fff', background: color } }, name));
    const draft = Decl.before + Decl.first + Decl.after;
    const typed = Math.round(draft.length * Math.min(1, Math.max(0, (t - 0.03) / 0.52)));
    const head = Decl.before.length, phraseEnd = head + Decl.first.length;
    const selecting = t >= 0.4 && t < 0.5, replacing = t >= 0.5 && t < 0.64, replaced = t >= 0.64;
    const franklinTyped = replaced ? Decl.second.length : replacing ? Math.round(Decl.second.length * (t - 0.5) / 0.12) : 0;
    const out = [plain(draft.slice(0, Math.min(typed, head)))];
    if (typed > head) {
      const style = {};
      if (selecting) style.background = P.rgb(0.1, 0.6, 0.3, 0.3);
      if (replacing) { style.textDecoration = 'line-through'; style.color = P.white(0.55); }
      if (!replaced) out.push(plain(Decl.first.slice(0, Math.min(typed, phraseEnd) - head), style));
      if (franklinTyped > 0) out.push(plain(Decl.second.slice(0, franklinTyped), replacing ? { color: Decl.franklin } : {}));
      if (t >= 0.4) out.push(cursor('Franklin', Decl.franklin));
    }
    if (typed > phraseEnd) {
      const rest = Decl.after.slice(0, typed - phraseEnd);
      const life = rest.indexOf('Life');
      if (t >= 0.7 && life >= 0) out.push(plain(rest.slice(0, life)), cursor('Adams', Decl.adams), plain(rest.slice(life)));
      else out.push(plain(rest));
    }
    out.push(cursor('Jefferson', Decl.jefferson));
    return P.el('div', { style: { fontFamily: 'Georgia', fontSize: 15, lineHeight: '22px', whiteSpace: 'pre-wrap', alignSelf: 'stretch', margin: '-2px 0 -3px' } }, out);
  };

  P.artifacts.declarationDoc = (a, t) => {
    const tool = (s) => Tn(s, { size: 11 });
    // (In the app these symbols, sized by the row's font, take about 4% more room than the symbol table says: fitted to its picture.)
    const ic = (s) => frame(P.symSize(s, 11)[0] * 1.04, null, Sym(s, { size: 11 }));
    return V({ spacing: 0 },
      H({ spacing: 10, style: { alignSelf: 'stretch', padding: '0 12px', height: 48, background: '#fff', flex: 'none' } },
        frame(P.symSize('doc.text.fill', 22)[0] - 0.25, null, Sym('doc.text.fill', { size: 22, color: Decl.jefferson })),   // (a hair narrower in the app's picture)
        V({ align: 'leading', spacing: 2 },
          H({ spacing: 6 },
            Tn('Declaration of Independence', { size: 14, color: '#000' }),
            Sym('star', { size: 10, color: P.white(0.4) }),
            Tn(t > 0.9 ? 'All changes saved · 4 July 1776' : 'Saving…', { size: 10, color: P.white(0.45) })),
          H({ spacing: 10 }, ['File', 'Edit', 'View', 'Insert', 'Format', 'Tools', 'Help'].map((m) => Tn(m, { size: 11, color: P.white(0.2) })))),
        Spacer(),
        H({ spacing: 0 },
          [['TJ', Decl.jefferson, 0.0], ['BF', Decl.franklin, 0.4], ['JA', Decl.adams, 0.7], ['+2', P.white(0.55), 0.0]].map(([who, color, from], k) =>
            frame(24, 24, Tn(who, { size: 9, weight: 'bold', color: '#fff' }), { background: color, borderRadius: '50%', position: 'relative', marginLeft: k ? -6 : 0, opacity: t >= from ? 1 : 0.25 }))
            .map((n) => (n.appendChild(svgStroke('#fff', 1.5, true)), n))),
        div({ padding: '6px 12px', background: Decl.jefferson, borderRadius: 999 }, Label('Share', 'lock.fill', { size: 11, weight: 'semibold', color: '#fff' }))),
      div({ alignSelf: 'stretch', background: '#fff', paddingBottom: 6, flex: 'none' },
        H({ spacing: 12, style: { margin: '0 8px', padding: '0 6px', height: 28, borderRadius: 14, background: P.rgb(0.93, 0.95, 0.98), color: P.white(0.25) } },
          ['arrow.uturn.backward', 'arrow.uturn.forward', 'printer'].map(ic),
          tool('100%'), tool('Normal text'), tool('Caslon'), tool('11'),
          ['bold', 'italic', 'underline', 'paintbrush.pointed', 'link', 'text.alignleft', 'list.bullet'].map(ic),
          Spacer(),
          Label('Editing', 'pencil', { size: 11 }))),
      H({ align: 'top', spacing: 12, style: { alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, padding: '12px 16px 0', background: P.rgb(0.94, 0.95, 0.96) } },
        V({ align: 'leading', spacing: 12, style: { flex: '1 1 0', minWidth: 0, alignSelf: 'stretch', padding: '22px 30px', background: '#fff', position: 'relative' } },
          P.el('div', { style: { fontFamily: 'Georgia', fontSize: 13, fontWeight: 600, lineHeight: '15px', color: '#000', textAlign: 'center', alignSelf: 'stretch', whiteSpace: 'pre-wrap' } },
            'A Declaration by the Representatives of the UNITED STATES OF AMERICA, in General Congress assembled.'),
          declSentence(t),
          strokeOverlay(P.white(0.82), 1)),
        div({ paddingTop: 60, opacity: smooth(t, 0.46, 0.52), flex: 'none' },
          V({ align: 'leading', spacing: 5, style: { padding: 9, width: 150, background: '#fff', borderRadius: 8, boxShadow: '0 1px 6px rgba(0,0,0,0.15)' } },
            H({ spacing: 6 },
              frame(18, 18, Tn('BF', { size: 8, weight: 'bold', color: '#fff' }), { background: Decl.franklin, borderRadius: '50%' }),
              Tn('Benjamin Franklin', { size: 10, weight: 'semibold', color: '#000' })),
            T('Replace: “sacred & undeniable” with “self-evident”', { size: 10, color: P.white(0.2) }),
            T(t >= 0.64 ? '✓ Accepted by\nThomas Jefferson' : 'Suggestion', { size: 9, color: t >= 0.64 ? Decl.franklin : P.white(0.5) })))));
  };

  // ---- GitGraph, PrimateGit

  const gitLanes = () => [P.sys('red'), P.rgb(0.85, 0, 0.85), P.rgb(1, 0.55, 0), P.rgb(0, 0.6, 0.1)];
  const GitGraph = (commits, shownIn, size) => {
    const [W, Hh] = size;
    const graph = P.Canvas(W, Hh - 20, (ctx, w, h) => {
      const all = commits, lanes = gitLanes();
      const shown = Math.max(1, Math.min(all.length, shownIn));
      const row = Math.min(21, (h - 6) / all.length);
      const lane = 15;
      const y = (k) => 4 + (shown - 1 - k + 0.5) * row;
      const x = (l) => 13 + l * lane;
      const authorX = w - 150;
      const reach = all.map((c) => c.lane);
      all.forEach((commit, c) => {
        if (c >= shown) return;
        for (const p of commit.parents) {
          const far = Math.max(commit.lane, all[p].lane);
          for (let k = p; k <= c; k++) reach[k] = Math.max(reach[k], far);
        }
      });
      all.forEach((commit, c) => {
        if (c >= shown) return;
        commit.parents.forEach((p, n) => {
          const parent = all[p];
          ctx.beginPath();
          ctx.moveTo(x(commit.lane), y(c));
          if (parent.lane === commit.lane) ctx.lineTo(x(parent.lane), y(p));
          else if (n === 0) { ctx.lineTo(x(commit.lane), y(p) - row); ctx.lineTo(x(parent.lane), y(p)); }
          else { ctx.lineTo(x(parent.lane), y(c) + row); ctx.lineTo(x(parent.lane), y(p)); }
          ctx.strokeStyle = lanes[Math.max(commit.lane, parent.lane) % lanes.length];
          ctx.lineWidth = 2; ctx.lineJoin = 'round'; ctx.stroke();
        });
      });
      ctx.lineJoin = 'miter';
      all.forEach((commit, c) => {
        if (c >= shown) return;
        const head = c === shown - 1;
        const ax = x(commit.lane), ay = y(c);
        ctx.beginPath(); ctx.arc(ax, ay, 4, 0, Math.PI * 2);
        ctx.fillStyle = head ? P.sys('yellow') : P.rgb(0, 0, 0.9); ctx.fill();
        ctx.strokeStyle = '#000'; ctx.lineWidth = 1; ctx.stroke();
        let textX = x(reach[c]) + 12;
        const box = (s, color) => {
          const bw = measured(s, 10, 'semibold');
          rect(ctx, textX, ay - 7.5, bw + 8, 15, color, '#000', 1);
          ctext(ctx, s, textX + 4, ay, { size: 10, weight: 'semibold', color: '#000' });
          textX = textX + bw + 8 + 6;
        };
        if (commit.tag) box(commit.tag, P.rgb(1, 1, 0.2));
        if (commit.branch) box(commit.branch, P.rgb(0.2, 0.9, 0.2));
        if (head) {
          const mw = measured(commit.message, 11);
          ctx.fillStyle = P.rgb(0.2, 0.4, 0.75);
          ctx.fillRect(textX - 3, ay - 8, Math.min(mw + 6, authorX - textX - 2), 16);
        }
        ctx.save();
        ctx.beginPath(); ctx.rect(0, 0, authorX - 6, h); ctx.clip();
        ctext(ctx, commit.message, textX, ay, { size: 11, color: head ? '#fff' : '#000' });
        ctx.restore();
        ctext(ctx, commit.author, authorX + 6, ay, { size: 10, color: P.white(0.25) });
      });
      ctx.fillStyle = P.white(0.75);
      ctx.fillRect(authorX, 0, 1, h);
    }, { background: '#fff' });
    return V({ spacing: 0, style: { background: '#fff' } },
      H({ spacing: 14, style: { alignSelf: 'stretch', padding: '0 8px', height: 20, background: P.white(0.9), position: 'relative', flex: 'none' } },
        ['File', 'Edit', 'View', 'Help'].map((s) => Tn(s, { size: 11, color: '#000' })), Spacer(),
        div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 1, background: P.white(0.6) })),
      graph);
  };

  const gc = (lane, parents, message, author, tag, branch) => ({ lane, parents, message, author, tag: tag || null, branch: branch || null });
  const PrimateGit = {
    commits: [
      gc(0, [], 'Initial commit: Purgatorius, squirrel-sized, up a tree (~66 Ma)', 'a K–Pg survivor', 'primates'),
      gc(0, [0], 'Add grasping hands, nails for claws, eyes that face forward (~56 Ma)', 'the first true primates'),
      gc(1, [1], 'Fork: keep the wet nose; add a comb made of teeth', 'Strepsirrhini', null, 'lemurs-lorises'),
      gc(0, [1], 'Dry nose. Remove vitamin C synthesis (known issue: scurvy)', 'Haplorhini', 'dry-noses'),
      gc(2, [3], 'Fork: eyes each as big as the brain; night shift', 'Tarsiiformes', null, 'tarsiers'),
      gc(0, [3], 'Bigger brain; daytime; live in troops (~45–40 Ma)', 'Anthropoidea', 'monkeys'),
      gc(3, [5], 'Fork: raft across the Atlantic to South America (~35 Ma)', 'Platyrrhini', null, 'new-world-monkeys'),
      gc(0, [5], 'Full colour vision, to tell ripe fruit from unripe', 'Catarrhini'),
      gc(1, [7], 'Fork: keep the tail (~30–25 Ma)', 'Cercopithecoidea', null, 'old-world-monkeys'),
      gc(0, [7], 'Remove tail (~25 Ma)', 'Hominoidea', 'apes'),
      gc(2, [9], 'Fork: Proconsul and kin, across Africa (~20 Ma; abandoned)', 'Proconsulidae', null, 'proconsul'),
      gc(3, [9], 'Fork: very long arms; swing, and sing duets (~20–17 Ma)', 'Hylobatidae', null, 'gibbons'),
      gc(0, [9], 'Bigger body, bigger brain, slower childhood', 'Hominidae', 'great-apes'),
      gc(1, [12], 'Fork: stay in Asia, stay in the trees (~16–13 Ma)', 'Ponginae', null, 'orangutans'),
      gc(2, [13], 'Fork: Gigantopithecus, 3 m tall, eats bamboo (abandoned ~300 ka)', 'Ponginae', null, 'gigantopithecus'),
      gc(0, [12], 'The African apes (~10 Ma)', 'Homininae'),
      gc(3, [15], 'Fork: the largest primate alive; mostly salad (~10–8 Ma)', 'Gorillini', null, 'gorillas'),
      gc(0, [15], 'Last ancestor shared with the chimpanzees (~7–6 Ma)', 'unknown'),
      gc(1, [17], 'Fork: chimpanzees (bonobos fork from these, ~2 Ma)', 'Panini', null, 'chimps-bonobos'),
      gc(0, [17], 'WIP: stand up', 'Hominini', 'hominins', 'main'),
    ],
    /// How many commits there are by the end of each event the graph is shown at.
    stages: { 0: 1, 5: 7, 7: 10, 8: 11, 9: 12, 10: 15, 11: 17, 12: 20 },
    range(stage) {
      const to = this.stages[stage] !== undefined ? this.stages[stage] : this.commits.length;
      const before = Object.keys(this.stages).filter((k) => +k < stage).map((k) => this.stages[k]);
      return [before.length ? Math.max(...before) : 0, to];
    },
    /// The commits added at this stage.
    searchText(stage) {
      const [from, to] = this.range(stage);
      return this.commits.slice(from, to).flatMap((c) => [c.message, c.author, c.tag || '', c.branch || '']).filter((s) => s);
    },
  };
  P.x.GitGraph = GitGraph;
  P.x.PrimateGit = PrimateGit;
  P.x.FlyerCAD = FlyerCAD;

  P.artifacts.primateGit = (a, t) => {
    const [from, to] = PrimateGit.range(a.args[0]);
    return GitGraph(PrimateGit.commits, from + Math.ceil((to - from) * Math.min(1, t / 0.7)), a.size);
  };

  // ---- WallAlert

  const wallCheck = (on, dim, text) => {
    const boxNode = frame(12, 12, on ? Sym('checkmark', { size: 8, weight: 'bold', color: dim ? P.white(0.55) : '#000' }) : null, { background: dim ? P.white(0.92) : '#fff', position: 'relative' });
    boxNode.appendChild(strokeOverlay(P.white(dim ? 0.65 : 0.25), 1));
    return H({ align: 'top', spacing: 7, style: { alignSelf: 'stretch' } },
      div({ paddingTop: 2, flex: 'none' }, boxNode),
      T(text, { size: 11, color: dim ? P.white(0.5) : '#000', style: { flex: '1 1 0' } }));
  };

  P.artifacts.wallAlert = (a, t) => {
    const k = (s) => Tn(s, { size: 11, color: '#000' });
    const body = (s) => T(s, { size: 11, color: '#000', style: { alignSelf: 'stretch' } });
    const allow = frame(null, 22, Label('Allow access', 'shield.lefthalf.filled', { size: 11, color: '#000' }), { padding: '0 12px', background: P.white(0.9), position: 'relative' });
    allow.appendChild(svgStroke(P.rgb(0, 0.45, 0.85), 1.5));
    const cancel = frame(null, 22, k('Cancel'), { padding: '0 22px', background: P.white(0.9), position: 'relative' });
    cancel.appendChild(strokeOverlay(P.white(0.65), 1));
    return V({ align: 'leading', spacing: 0, style: { justifyContent: 'center' } },
      H({ spacing: 12, style: { alignSelf: 'stretch', padding: '0 14px', height: 62, flex: 'none', background: `linear-gradient(90deg, ${P.rgb(0.05, 0.33, 0.42)}, ${P.rgb(0.1, 0.5, 0.45)})` } },
        frame(P.symSize('shield.lefthalf.filled', 30)[0] - 0.5, null, Sym('shield.lefthalf.filled', { size: 30, color: '#fff' })),   // (half a point narrower in the app's picture)
        T('The Great Wall has blocked some features of this horde', { size: 15, color: '#fff' }),
        Spacer()),
      V({ align: 'leading', spacing: 9, style: { alignSelf: 'stretch', flex: '1 0 auto', padding: '10px 14px', background: '#fff' } },
        // (The app's typesetter won't leave "frontiers." alone on the last line: it breaks at the hyphen.)
        body('The Great Wall has blocked some features of the Xiongnu on all northern and north-\nwestern frontiers.'),
        H({ align: 'top', spacing: 14, style: { paddingLeft: 40, opacity: smooth(t, 0.05, 0.2) } },
          frame(44, 44, Sym('figure.equestrian.sports', { size: 28, color: P.rgb(0.75, 0.35, 0.1) })),
          div({ display: 'grid', gridTemplateColumns: 'auto auto', columnGap: 18, rowGap: 5, justifyItems: 'start', alignItems: 'center' },
            k('Name:'), k('Xiongnu'), k('Publisher:'), k('Modu Chanyu, steppe confederation'), k('Path:'), k('N:\\steppe\\ordos\\raid.exe'))),
        body('Begun under Qin, 221 BCE, by joining older walls; rebuilt for 1,800 years. Allow the Xiongnu to communicate on these networks:'),
        V({ align: 'leading', spacing: 6, style: { paddingLeft: 14, alignSelf: 'stretch' } },
          wallCheck(true, true, 'Private networks, such as border markets and marriage alliances. The wall is already configured for this network type.'),
          wallCheck(t > 0.6, false, 'Public networks, such as the Silk Road and the capital (not recommended because these networks often have silk and grain)')),
        T('What are the risks of allowing a horde through a wall?', { size: 11, underline: true, color: P.rgb(0, 0.3, 0.75), style: { marginTop: 2 } }),
        Spacer(),
        div({ alignSelf: 'stretch', height: 1, background: P.white(0.85), flex: 'none' }),
        H({ spacing: 8, style: { alignSelf: 'stretch' } }, Spacer(), allow, cancel)));
  };

  // ---- PrintQueue

  const ink = (a) => (P.dark ? P.white(1, a) : P.white(0, a));
  const separator = () => ink(0.1);   // (Divider's colour, read off the app's picture)
  const pqDivider = (lead = 0) => div({ alignSelf: 'stretch', height: 1, marginLeft: lead, background: separator(), flex: 'none' });
  const pqJob = (name, detail, status, progress, by) => H({ spacing: 10, style: { alignSelf: 'stretch', padding: '8px 14px' } },
    frame(24, null, Sym('doc.richtext', { size: 18, color: P.Desk.text(0.6) })),
    V({ align: 'leading', spacing: 3, style: progress !== null ? { width: 260 } : {} },
      T(name, { size: 12, weight: 'medium', color: P.Desk.text(), lineLimit: 1 }),
      T(detail, { size: 10, color: P.sys('secondary'), lineLimit: 1 }),
      // ProgressView(value:): 20 points of room, an 8-point bar. In the app's picture (a window that isn't key) the
      // fill is gray, not the tint, and it's 0.8 pt short of value × width but never under 4: measured, not derived.
      progress !== null && div({ alignSelf: 'stretch', height: 20, position: 'relative', flex: 'none' },
        div({ position: 'absolute', left: 0, right: 0, top: 6, height: 8, borderRadius: 4, background: ink(0.08), boxShadow: `inset 0 0 0 0.5px ${ink(0.035)}` }),
        div({ position: 'absolute', left: 0, top: 6, height: 8, borderRadius: 4, width: Math.max(4, progress * 260 - 0.8), background: P.dark ? P.white(170 / 255) : P.white(0.45) }))),
    Spacer(),
    V({ align: 'trailing', spacing: 3 },
      Tn(status, { size: 11, color: status === 'Printing' ? P.sys('blue') : P.sys('secondary') }),
      Tn(by, { size: 10, color: P.sys('secondary') })));

  P.artifacts.printQueue = (a, t) => {
    const done = smooth(t, 0.05, 0.95);
    const copy = Math.max(1, Math.round(done * 180));
    return V({ align: 'leading', spacing: 0, style: { background: P.Desk.gray(0.12) } },
      H({ spacing: 12, style: { alignSelf: 'stretch', padding: 14 } },
        frame(46, null, Sym('printer.fill', { size: 30, color: P.Desk.text(0.75) })),
        V({ align: 'leading', spacing: 2 },
          Tn('Gutenberg Press', { size: 15, weight: 'semibold', color: P.Desk.text() }),
          Tn(done < 1 ? `Printing copy ${copy} of about 180` : 'Idle', { size: 11, color: P.sys('secondary') }),
          Tn('Mainz · movable metal type · about 6 pages an hour', { size: 10, color: P.sys('secondary') })),
        Spacer(),
        ['pause.fill', 'gearshape'].map((symbol) => frame(28, 24, Sym(symbol, { size: 12, color: P.Desk.text(0.7) }), { borderRadius: 5, background: P.Desk.text(0.1) }))),
      pqDivider(),
      pqJob('Biblia Latina (42 lines per page).pdf', '1,286 pages · 2 volumes · paper and vellum', done < 1 ? 'Printing' : 'Completed', done, 'J. Gutenberg'),
      pqDivider(48),
      pqJob('Türkenkalender for 1455.pdf', '6 leaves · a warning about the Turks, in German', 'Waiting', null, 'J. Gutenberg'),
      pqDivider(48),
      pqJob('Indulgence form (fill in name).pdf', '1 page · thousands of copies · for Pope Nicholas V', 'Completed 1454', null, 'the Church'),
      pqDivider(48),
      pqJob('Donatus, Ars minor.pdf', '28 pages · Latin grammar for schoolboys', 'Completed', null, 'J. Gutenberg'),
      Spacer(),
      H({ spacing: 14, style: { alignSelf: 'stretch', padding: '0 14px', height: 26, background: P.Desk.gray(0.16), color: P.Desk.text(0.7), flex: 'none' } },
        Label('Ink: oil-based, lampblack', 'drop.fill', { size: 10 }),
        Spacer(),
        Tn('Before this: one Bible, one scribe, about three years', { size: 10, color: P.sys('secondary') })));
  };

  // ---- WalletApp

  /// LinearGradient(.topLeading → .bottomTrailing) on a w × h box: SwiftUI runs it along the diagonal itself
  /// (CSS's "to bottom right" doesn't, unless the box is square).
  const diagonal = (w, h, colors) => `linear-gradient(${(Math.atan2(w, -h) * 180) / Math.PI}deg, ${colors.join(', ')})`;
  /// .shadow(color: .black.opacity(0.35), radius: 4, y: -1) falls from every layer of the card: the plate, its edge, the words, the symbol.
  const walletShadow = '0 -1px 8px rgba(0,0,0,0.35)';
  const walletCard = (title, detail, colors, dark, symbol, extra) => {
    const node = H({ align: 'top', style: Object.assign({ color: dark ? 'rgba(0,0,0,0.8)' : '#fff', padding: '10px 14px 0', minHeight: 150, alignSelf: 'stretch', borderRadius: 12, position: 'relative',
      background: diagonal(328, 150, colors), boxShadow: walletShadow, textShadow: walletShadow }, extra) },
      V({ align: 'leading', spacing: 2 }, Tn(title, { size: 13, weight: 'semibold' }), Tn(detail, { size: 10, opacity: 0.8 })),
      Spacer(),
      div({ filter: 'drop-shadow(0 -1px 8px rgba(0,0,0,0.35))', flex: 'none', width: P.symSize(symbol, 15)[0] * 1.04, display: 'flex', justifyContent: 'center' }, Sym(symbol, { size: 15 })),   // (around the symbol, not on it: a mask would cut the shadow off)
      strokeOverlay('rgba(255,255,255,0.25)', 1, 12));
    return node;
  };

  P.artifacts.wallet = (a, t) => {
    // As the window opens the cards come up from its bottom edge, one after another: the front one first, then the stack.
    const rise = (k) => { const x = smooth(t, 0.03 + 0.045 * k, 0.2 + 0.045 * k); return 1 - (1 - x) * (1 - x); };
    const photo = P.Img('lydian', { style: { width: 58, height: 58, borderRadius: '50%', position: 'relative', flex: 'none' } });
    photo.appendChild(strokeOverlay('rgba(0,0,0,0.3)', 1, '50%'));
    const front = div({ position: 'relative', alignSelf: 'stretch', transform: `translateY(${440 * (1 - rise(0))}px) scale(${0.96 + 0.04 * smooth(t, 0, 0.2)})`, transformOrigin: '50% 0', display: 'flex', flexDirection: 'column', flex: 'none' },
      walletCard('Lydian stater', 'Electrum (gold and silver) · Sardis', [P.rgb(0.95, 0.82, 0.45), P.rgb(0.72, 0.55, 0.2)], true, 'wave.3.right'),
      H({ align: 'bottom', style: { position: 'absolute', left: 0, right: 0, bottom: 0, padding: 14, color: 'rgba(0,0,0,0.8)', textShadow: 'none' } },
        V({ align: 'leading', spacing: 2 },
          Tn('KING ALYATTES', { size: 9, weight: 'semibold', opacity: 0.7 }),
          Tn('•••• ~600 BCE', { size: 14, weight: 'medium', digits: true }),
          Tn('⅓ stater = 4.7 g, stamped with a lion', { size: 10, opacity: 0.8 })),
        Spacer(),
        photo));
    const abs = (n, dy, k) => { P.style(n, { position: 'absolute', left: 0, right: 0, top: dy, height: 150, transform: `translateY(${(170 - dy) * (1 - rise(k))}px)` }); return n; };
    return V({ align: 'leading', spacing: 10, style: { padding: '16px 16px 0', background: '#000' } },
      H({ style: { alignSelf: 'stretch' } }, Tn('Wallet', { size: 24, weight: 'bold', color: '#fff' }), Spacer(), Sym('plus.circle.fill', { size: 22, color: 'rgba(255,255,255,0.85)' })),
      front,
      T(t > 0.5 ? 'Paid: 1 stater · about a month\'s pay' : 'Hold near a merchant in Sardis to pay', { size: 11, color: 'rgba(255,255,255,0.7)', align: 'center', style: { alignSelf: 'stretch' } }),
      Spacer(),
      div({ alignSelf: 'stretch', height: 150, position: 'relative', overflow: 'hidden', flex: 'none' },
        abs(walletCard('Silver by weight: the shekel', 'Mesopotamia · from ~2500 BCE', [P.white(0.8), P.white(0.5)], true, 'scalemass.fill'), 0, 1),
        abs(walletCard('Cowrie shells', 'China, India, Africa · from ~1200 BCE', [P.rgb(0.93, 0.88, 0.78), P.rgb(0.75, 0.65, 0.5)], true, 'seal.fill'), 44, 2),
        abs(walletCard('Spade and knife money', 'Bronze · Zhou China · ~650 BCE', [P.rgb(0.25, 0.45, 0.4), P.rgb(0.12, 0.25, 0.22)], false, 'hammer.fill'), 88, 3)));
  };

  // The app's text is drawn with macOS's ordinary font smoothing (stems a touch heavier), where base.css asks for
  // plain antialiasing: these windows match the app's pictures much more closely with it back on.
  for (const name of ['flyerCAD', 'telephoneSchematic', 'declarationDoc', 'primateGit', 'wallAlert', 'printQueue', 'wallet']) {
    const make = P.artifacts[name];
    P.artifacts[name] = (a, t) => { const node = make(a, t); node.style.webkitFontSmoothing = 'subpixel-antialiased'; return node; };
  }
})();
