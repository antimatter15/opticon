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

  // The Flyer as a CAD assembly that the window puts together: the launch rail, then each component inserted from
  // above into its place (picked in blue as it lands, and its row in the tree), then a flow simulation over it, and
  // then a motion study of the first flight, along the rail into the wind and up.
  // Metres: x along the span, y forward (into the wind), z up.
  const FlyerCAD = (() => {
    const fabric = [0.93, 0.9, 0.8], wood = P.rgb(0.55, 0.42, 0.28), spruce = [0.72, 0.58, 0.4];
    const p = [];
    let group = null;
    const panel = (x0, x1, y0, y1, z) => p.push({ group, points: [[x0, y0, z], [x1, y0, z], [x1, y1, z], [x0, y1, z]], fill: fabric, width: 1 });
    const rod = (a, b, w = 1, color) => p.push({ group, points: [a, b], fill: null, width: w, color });
    const box = (x0, x1, y0, y1, z0, z1, c) => {
      const s = (k) => c.map((v) => v * k);
      p.push({ group, points: [[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], fill: s(1.1), width: 1 });
      p.push({ group, points: [[x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1]], fill: s(0.9), width: 1 });
      p.push({ group, points: [[x0, y1, z0], [x1, y1, z0], [x1, y1, z1], [x0, y1, z1]], fill: s(0.95), width: 1 });
      p.push({ group, points: [[x0, y0, z0], [x0, y1, z0], [x0, y1, z1], [x0, y0, z1]], fill: s(0.8), width: 1 });
      p.push({ group, points: [[x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1]], fill: s(0.85), width: 1 });
    };
    // The launch rail: 60 feet of two-by-fours on the sand, which they called the Grand Junction Railroad.
    group = 'rail';
    rod([0, -5.5, -0.62], [0, 7.5, -0.62], 3.5, P.rgb(0.62, 0.5, 0.36));
    for (let y = -5; y <= 7; y += 1.5) rod([-0.25, y, -0.66], [0.25, y, -0.66], 1.2, P.rgb(0.45, 0.36, 0.26));
    // The lower wing, a bay at a time, and the skids under it.
    group = 'lower';
    for (let bay = 0; bay < 8; bay++) { const x0 = -6.15 + bay * 12.3 / 8; panel(x0, x0 + 12.3 / 8, -1, 1, 0); }
    for (const x of [-0.75, 0.75]) {
      rod([x, 3.05, 0.45], [x, 2.2, -0.55], 1.5);
      rod([x, 2.2, -0.55], [x, -1.2, -0.55], 1.5);
      rod([x, 0.85, 0], [x, 0.85, -0.55]);
      rod([x, -0.85, 0], [x, -0.85, -0.55]);
    }
    group = 'struts';
    for (let k = 0; k <= 8; k++) {
      const x = -6 + k * 1.5;
      rod([x, 0.85, 0], [x, 0.85, 1.9], 1.2, P.arr(spruce));
      rod([x, -0.85, 0], [x, -0.85, 1.9], 1.2, P.arr(spruce));
    }
    group = 'upper';
    for (let bay = 0; bay < 8; bay++) { const x0 = -6.15 + bay * 12.3 / 8; panel(x0, x0 + 12.3 / 8, -1, 1, 1.9); }
    group = 'elevator';
    panel(-2.4, 2.4, 2.7, 3.4, 0.45);
    panel(-2.4, 2.4, 2.7, 3.4, 1.05);
    for (const x of [-0.75, 0.75]) { rod([x, 3.05, 0.45], [x, 3.05, 1.05]); rod([x, 1, 1.9], [x, 3.05, 1.05]); }
    group = 'rudder';
    for (const x of [-0.3, 0.3]) p.push({ group, points: [[x, -3.0, 0.2], [x, -3.6, 0.2], [x, -3.6, 1.9], [x, -3.0, 1.9]], fill: fabric, width: 1 });
    rod([0, -1, 0], [0, -3.3, 0.2]);
    rod([0, -1, 1.9], [0, -3.3, 1.9]);
    // The engine, right of the middle, and the radiator standing on it.
    group = 'engine';
    box(0.25, 0.85, -0.35, 0.4, 0.02, 0.45, [0.45, 0.45, 0.47]);
    box(0.35, 0.75, 0.4, 0.48, 0.02, 0.75, [0.55, 0.5, 0.42]);
    // The chains, from the engine to the propellers (one crossed, so they turn opposite ways).
    group = 'props';
    for (const x of [-1.6, 1.6]) rod([0.55, -0.2, 0.3], [x, -1.25, 0.95], 0.8, P.white(0.25));
    // Orville, lying in the cradle left of the middle, so that his weight balances the engine's.
    group = 'pilot';
    box(-0.62, -0.18, -0.85, 0.55, 0.02, 0.24, [0.24, 0.24, 0.28]);
    box(-0.52, -0.28, 0.55, 0.8, 0.04, 0.28, [0.85, 0.7, 0.58]);
    box(-0.55, -0.25, 0.53, 0.84, 0.24, 0.32, [0.2, 0.18, 0.18]);
    return { parts: p, fabric, wood };
  })();
  // The tree's rows, and the component each inserts. The first eight are the document's own, there at the start.
  FlyerCAD.rows = [
    ['cube.fill', 'Flyer I  (Default)', 0], ['clock', 'History', 1], ['ruler', 'Sensors', 1], ['a.square', 'Annotations', 1],
    ['square', 'Front Plane', 1], ['square', 'Top Plane', 1], ['square', 'Right Plane', 1], ['scope', 'Origin', 1],
    ['line.3.horizontal', 'Launch rail, 18 m', 1, 'rail'], ['rectangle.fill', 'Wing, lower', 1, 'lower'], ['line.3.horizontal', 'Strut ×18', 1, 'struts'],
    ['rectangle.fill', 'Wing, upper <spruce, muslin>', 1, 'upper'], ['rectangle.fill', 'Elevator (canard)', 1, 'elevator'], ['rectangle.portrait.fill', 'Rudder ×2', 1, 'rudder'],
    ['engine.combustion.fill', 'Engine, 4 cyl, 12 hp', 1, 'engine'], ['fanblades.fill', 'Propeller ×2', 1, 'props'], ['figure.pool.swim', 'Pilot (prone)', 1, 'pilot'], ['link', 'Mates', 1],
  ];
  /// When row `k` is inserted (the document's own rows come in at once, at the start).
  FlyerCAD.at = (k) => (k < 8 ? 0.01 * k : 0.08 + (k - 8) * 0.042);
  /// What the window is doing at `t`.
  FlyerCAD.step = (t) => (t < 0.08 ? 'open' : t < FlyerCAD.at(17) + 0.02 ? 'insert' : t < 0.8 ? 'flow' : 'fly');
  /// The first flight at `t`: a roll along the rail, 12 seconds in the air (up, nose high, and back down, nose low),
  /// and a slide on the skids to a stop. How far it's gone (d) and how high (alt), in metres of the model, its pitch,
  /// and the seconds and metres of the flight itself, which count from lift-off to touchdown.
  FlyerCAD.flight = (t) => {
    const p = Math.max(0, Math.min(1, (t - 0.82) / 0.15)), u = Math.max(0, Math.min(1, (p - 0.15) / 0.7)), air = u > 0 && u < 1;
    return { d: 4.2 * (1 - (1 - p) * (1 - p)), alt: air ? 1.1 * Math.pow(Math.sin(Math.PI * u), 0.7) : 0, pitch: air ? 0.1 * Math.cos(Math.PI * u) : 0,
      secs: 12 * u, metres: 37 * u, landed: u >= 1 };
  };
  /// The component just inserted, picked while it's the newest.
  FlyerCAD.picked = (t) => { for (let k = 16; k >= 8; k--) if (t >= FlyerCAD.at(k)) return t < FlyerCAD.at(k + 1) ? k : null; return null; };

  const cadRed = P.rgb(0.75, 0.2, 0.15), cadPick = P.rgb(0.2, 0.5, 0.95);
  const cadRibbon = (t) => {
    const step = FlyerCAD.step(t), active = step === 'insert' ? 0 : step === 'flow' ? 7 : -1;
    const tab = step === 'flow' ? 'Simulation' : step === 'fly' ? 'Evaluate' : 'Assembly';
    return V({ spacing: 0, style: { alignSelf: 'stretch', background: P.white(0.9) } },
      H({ spacing: 14, style: { alignSelf: 'stretch', padding: '0 8px', height: 50 } },
        [['cube', 'Insert\nComponents'], ['link', 'Mate'], ['square.grid.3x3', 'Linear\nPattern'], ['arrow.up.and.down.and.arrow.left.and.right', 'Move\nComponent'],
          ['scissors', 'Section\nView'], ['ruler', 'Measure'], ['scalemass', 'Mass\nProperties'], ['wind', 'Flow\nSimulation']].map(([symbol, label], k) =>
          V({ spacing: 2, style: { width: 58, padding: '3px 0', borderRadius: 4, background: k === active ? P.rgb(0.85, 0.9, 0.98) : null, boxShadow: k === active ? `inset 0 0 0 1px ${P.rgb(0.55, 0.7, 0.95)}` : null } },
            frame(null, 18, Sym(symbol, { size: 15, color: cadRed })),
            T(label, { size: 8.5, align: 'center', color: P.white(0.2) }))),
        Spacer()),
      H({ spacing: 0, style: { alignSelf: 'stretch', background: P.white(0.8) } },
        ['Assembly', 'Layout', 'Sketch', 'Evaluate', 'Simulation'].map((s) =>
          frame(null, 18, Tn(s, { size: 10, weight: s === tab ? 'semibold' : 'regular', color: P.white(0.15) }), { padding: '0 10px', background: s === tab ? P.white(0.97) : 'transparent' })),
        Spacer()));
  };

  const cadTree = (t) => {
    const picked = FlyerCAD.picked(t);
    // (Wide enough for its longest name, which was cut short.)
    return V({ align: 'leading', spacing: 3, style: { padding: 8, width: 194, alignSelf: 'stretch', background: P.white(0.97), position: 'relative', flex: 'none' } },
      FlyerCAD.rows.map((row, k) => H({ spacing: 5, style: { paddingLeft: row[2] * 10 + 3, marginLeft: -3, alignSelf: 'stretch', borderRadius: 3,
        background: k === picked ? P.rgb(0.8, 0.88, 1) : null, opacity: smooth(t, FlyerCAD.at(k), FlyerCAD.at(k) + 0.03) } },
        frame(13, null, Sym(row[0], { size: 9, color: k === 0 ? cadRed : P.rgb(0.2, 0.4, 0.7) })),
        T(row[1], { size: 10, weight: k === 0 ? 'semibold' : 'regular', color: P.white(0.12), lineLimit: 1, style: { flex: '0 1 auto' } }))),
      div({ position: 'absolute', right: 0, top: 0, bottom: 0, width: 1, background: P.white(0.75) }));
  };

  /// A velocity's colour on the simulation's scale, blue (slow) through green to red (fast), for v from 0 to 1.
  const jet = (v) => {
    const c = (x) => Math.max(0, Math.min(1, 1.5 - Math.abs(4 * v - x)));
    return P.rgb(c(3), c(2), c(1));
  };

  const cadViewport = (t, W, Hh) => P.Canvas(W, Hh, (ctx, w, h) => {
    const step = FlyerCAD.step(t), picked = FlyerCAD.picked(t), pickedGroup = picked === null ? null : FlyerCAD.rows[picked][3];
    const yaw = 0.55 + 0.75 * Math.min(t, 1), pitch = 0.42;
    const scale = Math.min(w / 15, h / 9);
    let cx = w / 2, cy = h * 0.58;
    // The first flight: along the rail into the wind, then up off it, nose a little high.
    const flight = FlyerCAD.flight(t), lift = flight.alt / 1.1;
    const turned = (q) => {
      const x = q[0] * Math.cos(yaw) - q[1] * Math.sin(yaw), y = q[0] * Math.sin(yaw) + q[1] * Math.cos(yaw);
      return { x, depth: y * Math.cos(pitch) - q[2] * Math.sin(pitch), up: q[2] * Math.cos(pitch) + y * Math.sin(pitch) };
    };
    const point = (q) => { const v = turned(q); return [cx + v.x * scale, cy - v.up * scale]; };
    // Once it has landed, the view pans along the rail after it, so it ends in the middle again (and turns on round it
    // while the window is still open: past the end of its event, t goes on past 1).
    { const landing = 0.82 + 0.15 * 0.85, v = turned([0, FlyerCAD.flight(t).d * smooth(t, landing + 0.005, landing + 0.05), 0]); cx -= v.x * scale; cy += v.up * scale; }
    const flown = (q) => [q[0], q[1] + flight.d + flight.pitch * q[2], q[2] + flight.alt - flight.pitch * q[1]];
    // Each component drops into place from above as it's inserted.
    const placed = (g) => { const k = FlyerCAD.rows.findIndex((r) => r[3] === g); return smooth(t, FlyerCAD.at(k), FlyerCAD.at(k) + 0.03); };
    const shown = {};
    for (const r of FlyerCAD.rows) if (r[3]) shown[r[3]] = placed(r[3]);
    const parts = [];
    for (const part of FlyerCAD.parts) {
      const s = shown[part.group]; if (!s) continue;
      const drop = 1.8 * (1 - s) * (1 - s);
      parts.push(Object.assign({}, part, { alpha: s, points: part.points.map((q) => (part.group === 'rail' ? [q[0], q[1], q[2] + drop] : flown([q[0], q[1], q[2] + drop]))) }));
    }
    // The propellers: two blades each, turning opposite ways, a blur of a disc once the engine's running.
    if (shown.props) {
      const s = shown.props, drop = 1.8 * (1 - s) * (1 - s), spin = t < 0.82 ? t * 40 : 0.82 * 40 + (Math.min(t, 0.82 + 0.15 * 0.85) - 0.82) * 160;   // (faster for the flight; still, once it has landed)
      for (const x of [-1.6, 1.6]) {
        const a = spin * (x < 0 ? 1 : -1);
        for (const b of [0, Math.PI]) {
          const blade = (r, wd) => [x + r * Math.cos(a + b) - wd * Math.sin(a + b), -1.3, 0.95 + drop + r * Math.sin(a + b) + wd * Math.cos(a + b)];
          parts.push({ group: 'props', alpha: s, fill: [0.62, 0.46, 0.3], width: 1, points: [blade(0.08, -0.05), blade(0.8, -0.13), blade(1.3, -0.04), blade(1.3, 0.04), blade(0.8, 0.1), blade(0.08, 0.05)].map(flown) });
        }
      }
    }
    // The rail's shadow of the Flyer, on the sand, falling behind as it climbs.
    if (shown.lower) {
      const z = -0.64, dy = flight.d, s = [[-6.15, -1 + dy, z], [6.15, -1 + dy, z], [6.15, 1 + dy, z], [-6.15, 1 + dy, z]].map(point);
      ctx.save(); ctx.globalAlpha = 0.12 * shown.lower * (1 - 0.6 * lift); ctx.filter = 'blur(3px)';
      ctx.beginPath(); s.forEach((q, k) => (k ? ctx.lineTo(q[0], q[1]) : ctx.moveTo(q[0], q[1]))); ctx.closePath(); ctx.fillStyle = '#000'; ctx.fill(); ctx.restore();
    }
    const sorted = parts.map((part) => [part, part.points.map((q) => turned(q).depth).reduce((a, b) => a + b, 0) / part.points.length]).sort((a, b) => (a[1] > b[1] ? -1 : b[1] > a[1] ? 1 : 0));
    const edge = P.white(0.18);
    for (const [part] of sorted) {
      const pick = part.group === pickedGroup;
      ctx.globalAlpha = part.alpha;
      ctx.beginPath();
      part.points.map(point).forEach((q, k) => (k ? ctx.lineTo(q[0], q[1]) : ctx.moveTo(q[0], q[1])));
      if (part.fill) {
        ctx.closePath();
        ctx.fillStyle = pick ? P.rgb(0.62, 0.78, 1, 0.92) : P.arr(part.fill, 0.92); ctx.fill();
        ctx.strokeStyle = pick ? cadPick : P.white(0.18, 0.7); ctx.lineWidth = pick ? 1 : 0.7; ctx.lineCap = 'butt'; ctx.stroke();
      } else {
        ctx.strokeStyle = pick ? cadPick : part.color || (part.width > 2 ? FlyerCAD.wood : edge); ctx.lineWidth = part.width; ctx.lineCap = 'round'; ctx.stroke();
      }
    }
    ctx.globalAlpha = 1; ctx.lineCap = 'butt';
    // The span, measured, once the upper wing is on.
    if (shown.upper && step !== 'flow') {
      ctx.globalAlpha = shown.upper * (1 - smooth(t, 0.8, 0.83));
      const a = point(flown([-6.15, 1.5, 1.9])), b = point(flown([6.15, 1.5, 1.9]));
      ctx.beginPath();
      ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]);
      for (const [tip, e] of [[a, point(flown([-6.15, 1.05, 1.9]))], [b, point(flown([6.15, 1.05, 1.9]))]]) { ctx.moveTo(tip[0], tip[1]); ctx.lineTo(e[0], e[1]); }
      ctx.strokeStyle = P.rgb(0.2, 0.35, 0.7); ctx.lineWidth = 0.8; ctx.stroke();
      const mid = point(flown([0, 1.5, 1.9]));
      const bw = measured('12.29 m', 10, 'regular', 'default', { digits: true }), bh = P.lineHeight(10);
      ctx.beginPath(); ctx.roundRect(mid[0] - bw / 2 - 3, mid[1] - bh / 2 - 1, bw + 6, bh + 2, 2);
      ctx.fillStyle = P.rgb(0.94, 0.96, 1); ctx.fill();
      ctext(ctx, '12.29 m', mid[0], mid[1], { size: 10, digits: true, color: P.rgb(0.15, 0.3, 0.65), anchor: 'center' });
      ctx.globalAlpha = 1;
    }
    // The flow simulation: streamlines of the headwind coming over the wings, faster over the top, turned down behind.
    const flow = smooth(t, 0.5, 0.55) * (1 - smooth(t, 0.8, 0.84));
    if (flow > 0) {
      ctx.save(); ctx.globalAlpha = flow * 0.9; ctx.lineWidth = 1.3; ctx.lineCap = 'round';
      const grown = smooth(t, 0.5, 0.62);
      for (const x of [-5.2, -3.4, -1.1, 1.1, 3.4, 5.2]) for (const z0 of [-0.35, 0.95, 2.35]) {
        const pts = [];
        for (let n = 0; n <= 48; n++) {
          const y = 6 - 12 * (n / 48) * grown, over = Math.exp(-y * y * 1.4), behind = smooth(-y, 0.6, 4);
          const z = z0 + (z0 > 2 ? 0.25 : z0 > 0 ? 0.1 : -0.1) * over - 0.35 * behind;
          pts.push({ p: point([x, y, z]), v: 0.35 + (z0 > 2 ? 0.6 : z0 > 0 ? 0.35 : 0.1) * over + 0.05 * Math.sin(n) * 0 });
        }
        for (let n = 1; n < pts.length; n++) {
          ctx.strokeStyle = jet(pts[n].v); ctx.beginPath(); ctx.moveTo(pts[n - 1].p[0], pts[n - 1].p[1]); ctx.lineTo(pts[n].p[0], pts[n].p[1]); ctx.stroke();
        }
        // A particle riding each line.
        const k = Math.floor(((t * 30 + (x + z0) * 0.37) % 1 + 1) % 1 * (pts.length - 1));
        if (k < pts.length * grown) { ctx.fillStyle = '#fff'; ctx.beginPath(); ctx.arc(pts[k].p[0], pts[k].p[1], 1.8, 0, 2 * Math.PI); ctx.fill(); }
      }
      ctx.restore();
      // The scale, down the left, and the result, at the top right.
      ctx.save(); ctx.globalAlpha = flow;
      const lx = 14, ly = 16, lh = Math.min(120, h * 0.42);
      ctext(ctx, 'Velocity [m/s]', lx, ly, { size: 9, weight: 'semibold', color: P.white(0.25) });
      for (let n = 0; n < lh; n++) { ctx.fillStyle = jet(1 - n / lh); ctx.fillRect(lx, ly + 10 + n, 10, 1.2); }
      ctx.strokeStyle = P.white(0.4); ctx.lineWidth = 0.5; ctx.strokeRect(lx, ly + 10, 10, lh);
      [['24', 0], ['18', 0.25], ['12', 0.5], ['6', 0.75], ['0', 1]].forEach(([s, f]) => ctext(ctx, s, lx + 14, ly + 10 + f * lh, { size: 8.5, digits: true, color: P.white(0.3) }));
      const solved = smooth(t, 0.6, 0.66);
      const bx = w - 176, by = 10, rows = [['Headwind', '12 m/s'], ['Lift', solved < 1 ? 'solving…' : '3.3 kN'], ['Weight, with Orville', '3.3 kN']];
      ctx.beginPath(); ctx.roundRect(bx, by, 166, 78, 4); ctx.fillStyle = P.white(1, 0.92); ctx.fill(); ctx.strokeStyle = P.white(0.75); ctx.lineWidth = 0.6; ctx.stroke();
      ctext(ctx, 'Flow Simulation · Goals', bx + 8, by + 11, { size: 9, weight: 'semibold', color: P.white(0.2) });
      rows.forEach(([k, v], n) => { ctext(ctx, k, bx + 8, by + 26 + n * 12, { size: 9, color: P.white(0.4) }); ctext(ctx, v, bx + 158, by + 26 + n * 12, { size: 9, digits: true, color: P.white(0.15), anchor: 'trailing' }); });
      if (solved >= 1) ctext(ctx, '✓ Lift ≥ weight: it flies', bx + 8, by + 66, { size: 9, weight: 'semibold', color: P.rgb(0.1, 0.55, 0.25), });
      ctx.restore();
    }
    // The motion study's clock.
    if (step === 'fly') {
      const s = flight.secs, m = flight.metres;
      ctx.save(); ctx.globalAlpha = smooth(t, 0.8, 0.83);
      ctx.beginPath(); ctx.roundRect(w - 176, 10, 166, 40, 4); ctx.fillStyle = P.white(1, 0.92); ctx.fill(); ctx.strokeStyle = P.white(0.75); ctx.lineWidth = 0.6; ctx.stroke();
      ctext(ctx, 'Motion Study · Flight 1', w - 168, 21, { size: 9, weight: 'semibold', color: P.white(0.2) });
      ctext(ctx, flight.landed ? `${s.toFixed(1)} s   ${m.toFixed(1)} m   ✓ Landed` : `${s.toFixed(1)} s   ${m.toFixed(1)} m`, w - 168, 37, { size: 10, digits: true, color: flight.landed ? P.rgb(0.1, 0.55, 0.25) : P.white(0.15) });
      const bar = w - 168 + 88, len = 66;
      if (!flight.landed) { ctx.fillStyle = P.white(0.85); ctx.fillRect(bar, 34, len, 4); ctx.fillStyle = cadPick; ctx.fillRect(bar, 34, len * s / 12, 4); }
      ctx.restore();
    }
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
    const [W, Hh] = a.size, step = FlyerCAD.step(t);
    const status = { open: 'Opening Flyer I.asm…', insert: 'Editing Assembly', flow: t < 0.66 ? 'Flow Simulation: solving…' : 'Flow Simulation: converged', fly: FlyerCAD.flight(t).landed ? 'Motion Study: landed' : FlyerCAD.flight(t).alt > 0 ? 'Motion Study: in the air' : 'Motion Study: playing' }[step];
    return V({ spacing: 0, style: { background: P.white(0.92) } },
      cadRibbon(t),
      H({ spacing: 0, style: { alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, alignItems: 'stretch' } }, cadTree(t), cadViewport(t, W - 194, Hh - 68 - 20)),
      H({ spacing: 14, style: { alignSelf: 'stretch', padding: '0 10px', height: 20, background: P.white(0.86), color: P.white(0.3) } },
        Tn(t < FlyerCAD.at(17) ? 'Under Defined' : 'Fully Defined', { size: 10 }), Tn(status, { size: 10 }), Spacer(),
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

  // Each lineage its own colour (the main line red, as gitk draws its first lane).
  const gitLanes = () => [P.sys('red'), P.rgb(0.1, 0.45, 0.9), P.rgb(0, 0.6, 0.25), P.rgb(0.85, 0, 0.75), P.rgb(0.95, 0.5, 0),
    P.rgb(0, 0.6, 0.65), P.rgb(0.55, 0.35, 0.15), P.rgb(0.5, 0.3, 0.85), P.rgb(0.8, 0.65, 0)];
  /// gitk's graph: newest at the top, one lane per line of descent. A commit marked `alive` is a lineage still going
  /// today: its lane runs on up past the newest commit, off the top, with an arrow, the way gitk shows a line that
  /// continues out of view. The others (extinct) stop at their last commit, and their names are greyed.
  /// `rows`: how many commits the graph is laid out for (the most this window will show), so that its rows stay put as
  /// commits come in. `details` (optional): gitk's lower pane, for the newest commit, the same height throughout; the
  /// graph has the rest.
  const GitGraph = (commits, shownIn, size, rows, details) => {
    const [W, Hh] = size;
    const layout = Math.max(1, rows || commits.length);
    const graphH = details ? Hh - 20 - GitGraph.paneH : Hh - 20;
    const graph = P.Canvas(W, graphH, (ctx, w, h) => {
      const all = commits, lanes = gitLanes();
      const shown = Math.max(1, Math.min(all.length, shownIn));
      const top = 12, row = Math.min(21, (h - top - 4) / layout);
      const lane = 13;
      const y = (k) => top + (shown - 1 - k + 0.5) * row;
      const x = (l) => 14 + l * lane;
      // (An extinct lineage is grey: its lane is free again afterwards, for a later one in colour.)
      const extinct = (c) => !!(c.branch && !c.alive && c.lane);
      const color = (l, c) => (c && extinct(c) ? P.white(0.62) : lanes[l % lanes.length]);
      const authorX = w - 140;
      // (The main line is still going too: its newest commit so far runs on up, under any newer side branch.)
      let lastMain = 0;
      for (let c = 0; c < shown; c++) if (all[c].lane === 0) lastMain = c;
      const going = (commit, c) => commit.alive || c === lastMain;
      // How far right the lines reach at each row: the text starts beyond them.
      const reach = all.map((c) => c.lane);
      all.forEach((commit, c) => {
        if (c >= shown) return;
        for (const p of commit.parents) {
          const far = Math.max(commit.lane, all[p].lane);
          for (let k = p; k <= c; k++) reach[k] = Math.max(reach[k], far);
        }
        if (going(commit, c)) for (let k = c; k < shown; k++) reach[k] = Math.max(reach[k], commit.lane);
      });
      ctx.lineCap = 'round'; ctx.lineJoin = 'round'; ctx.lineWidth = 2.2;
      all.forEach((commit, c) => {
        if (c >= shown) return;
        const cx = x(commit.lane), cy = y(c);
        // Down to each parent: straight along its lane, then a curve across into the parent's.
        commit.parents.forEach((p) => {
          const parent = all[p], px = x(parent.lane), py = y(p);
          ctx.beginPath(); ctx.moveTo(cx, cy);
          if (parent.lane === commit.lane) ctx.lineTo(px, py);
          else { ctx.lineTo(cx, py - row); ctx.bezierCurveTo(cx, py - row * 0.45, px, py - row * 0.55, px, py); }
          ctx.strokeStyle = color(commit.lane || parent.lane, commit); ctx.stroke();   // (a fork's line in the fork's colour)
        });
        // Still going: on up and out of view.
        if (going(commit, c) && c < shown - 1) {
          ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(cx, 3);
          ctx.strokeStyle = color(commit.lane); ctx.stroke();
          ctx.beginPath(); ctx.moveTo(cx - 4, 7); ctx.lineTo(cx, 1.5); ctx.lineTo(cx + 4, 7); ctx.stroke();
        }
      });
      ctx.lineCap = 'butt'; ctx.lineJoin = 'miter';
      all.forEach((commit, c) => {
        if (c >= shown) return;
        const head = c === shown - 1, dead = extinct(commit);
        const ax = x(commit.lane), ay = y(c);
        ctx.beginPath(); ctx.arc(ax, ay, 4.5, 0, Math.PI * 2);
        ctx.fillStyle = head ? P.sys('yellow') : color(commit.lane, commit); ctx.fill();
        ctx.strokeStyle = '#000'; ctx.lineWidth = 1; ctx.stroke();
        let textX = x(reach[c]) + 13;
        const box = (s, fill, ink) => {
          const bw = measured(s, 10, 'semibold');
          rect(ctx, textX, ay - 7.5, bw + 8, 15, fill, dead ? P.white(0.6) : '#000', 1);
          ctext(ctx, s, textX + 4, ay, { size: 10, weight: 'semibold', color: ink || '#000' });
          textX = textX + bw + 8 + 6;
        };
        if (commit.tag) box(commit.tag, P.rgb(1, 1, 0.2));
        if (commit.branch) box(commit.branch, dead ? P.white(0.88) : P.rgb(0.2, 0.9, 0.2), dead ? P.white(0.45) : null);
        if (head) {
          const mw = measured(commit.message, 11);
          ctx.fillStyle = P.rgb(0.2, 0.4, 0.75);
          ctx.fillRect(textX - 3, ay - 8, Math.min(mw + 6, authorX - textX - 2), 16);
        }
        ctx.save();
        ctx.beginPath(); ctx.rect(0, 0, authorX - 6, h); ctx.clip();
        ctext(ctx, commit.message, textX, ay, { size: 11, color: head ? '#fff' : dead ? P.white(0.45) : '#000' });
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
      graph,
      details && details(Math.max(1, Math.min(commits.length, shownIn)) - 1));
  };
  GitGraph.paneH = 170;

  const gc = (lane, parents, message, author, tag, branch, alive) => ({ lane, parents, message, author, tag: tag || null, branch: branch || null, alive: !!alive });
  const PrimateGit = {
    commits: [
      gc(0, [], 'Initial commit: Purgatorius, squirrel-sized, up a tree (~66 Ma)', 'a K–Pg survivor', 'primates'),
      gc(0, [0], 'Add grasping hands, nails for claws, eyes that face forward (~56 Ma)', 'the first true primates'),
      gc(8, [1], 'Fork: keep the wet nose; add a comb made of teeth', 'Strepsirrhini', null, 'lemurs-lorises', true),
      gc(0, [1], 'Dry nose. Remove vitamin C synthesis (known issue: scurvy)', 'Haplorhini', 'dry-noses'),
      gc(7, [3], 'Fork: eyes each as big as the brain; night shift', 'Tarsiiformes', null, 'tarsiers', true),
      gc(0, [3], 'Bigger brain; daytime; live in troops (~45–40 Ma)', 'Anthropoidea', 'monkeys'),
      gc(6, [5], 'Fork: raft across the Atlantic to South America (~35 Ma)', 'Platyrrhini', null, 'new-world-monkeys', true),
      gc(0, [5], 'Full colour vision, to tell ripe fruit from unripe', 'Catarrhini'),
      gc(5, [7], 'Fork: keep the tail (~30–25 Ma)', 'Cercopithecoidea', null, 'old-world-monkeys', true),
      gc(0, [7], 'Remove tail (~25 Ma)', 'Hominoidea', 'apes'),
      gc(1, [9], 'Fork: Proconsul and kin, across Africa (~20 Ma; abandoned)', 'Proconsulidae', null, 'proconsul'),
      gc(4, [9], 'Fork: very long arms; swing, and sing duets (~20–17 Ma)', 'Hylobatidae', null, 'gibbons', true),
      gc(0, [9], 'Bigger body, bigger brain, slower childhood', 'Hominidae', 'great-apes'),
      gc(3, [12], 'Fork: stay in Asia, stay in the trees (~16–13 Ma)', 'Ponginae', null, 'orangutans', true),
      gc(2, [13], 'Fork: Gigantopithecus, 3 m tall, eats bamboo (abandoned ~300 ka)', 'Ponginae', null, 'gigantopithecus'),
      gc(0, [12], 'The African apes (~10 Ma)', 'Homininae'),
      gc(2, [15], 'Fork: the largest primate alive; mostly salad (~10–8 Ma)', 'Gorillini', null, 'gorillas', true),
      gc(0, [15], 'Last ancestor shared with the chimpanzees (~7–6 Ma)', 'unknown'),
      gc(1, [17], 'Fork: chimpanzees (bonobos fork from these, ~2 Ma)', 'Panini', null, 'chimps-bonobos', true),
      gc(0, [17], 'WIP: stand up', 'Hominini', 'hominins', 'main'),
    ],
    /// What each commit changed, as gitk shows it under the graph: file, then its lines (+ added, - removed).
    diffs: [
      [['body.txt', ['+size: squirrel', '+diet: insects, fruit', '+lives: up a tree']]],
      [['hands.txt', ['-claws: 5 per hand', '+nails: 5 per hand', '+grip: grasping']], ['eyes.txt', ['-facing: sideways', '+facing: forward (depth vision)']]],
      [['nose.txt', [' wet: true']], ['teeth.txt', ['+toothcomb: lower incisors, for grooming']]],
      [['nose.txt', ['-wet: true', '+wet: false']], ['metabolism.c', ['-make_vitamin_c();', '+/* eat fruit instead */']]],
      [['eyes.txt', ['-size: normal', '+size: each as big as the brain']], ['schedule.txt', ['+awake: night']]],
      [['brain.txt', ['-size: small', '+size: bigger']], ['social.txt', ['+group: troop']], ['schedule.txt', ['-awake: night', '+awake: day']]],
      [['range.txt', ['-continent: Africa', '+continent: South America (by raft)']]],
      [['eyes.txt', ['-cones: 2', '+cones: 3 (ripe red against green)']]],
      [['tail.txt', [' tail: true']], ['face.txt', ['+cheek_pouches: true']]],
      [['tail.txt', ['-tail: true', '+tail: false (coccyx kept for compatibility)']]],
      [['range.txt', ['+range: East Africa']], ['STATUS', ['+abandoned']]],
      [['arms.txt', ['-length: normal', '+length: very long', '+locomotion: brachiation']], ['voice.txt', ['+duets: true']]],
      [['body.txt', ['-size: medium', '+size: large']], ['childhood.txt', ['+length: slower, longer']]],
      [['range.txt', ['-range: Africa', '+range: Asia']], ['habitat.txt', ['+lives: in the trees, mostly alone']]],
      [['body.txt', ['+height: 3 m']], ['diet.txt', ['+diet: bamboo']], ['STATUS', ['+abandoned ~300 ka']]],
      [['range.txt', ['+range: Africa']], ['locomotion.txt', ['+knuckle_walking: true']]],
      [['body.txt', ['+size: largest primate alive']], ['diet.txt', ['+diet: mostly salad']]],
      [['README', ['+details lost: almost no fossils']]],
      [['tools.txt', ['+tools: sticks, stones']], ['social.txt', ['+politics: yes']]],
      [['posture.txt', ['-stance: four limbs', '+stance: two legs (WIP)']], ['hands.txt', ['+free: true']]],
    ],
    /// A commit's ID: 40 hex digits, the same each time.
    sha(k) { let x = (k + 1) * 2654435761 >>> 0, out = ''; for (let n = 0; n < 40; n++) { x = (x * 1103515245 + 12345) >>> 0; out += ((x >>> 16) & 15).toString(16); } return out; },
    /// gitk's lower pane for commit `k`: its ID, then its details and diff, and the files it touched.
    details(k, size, total) {
      const c = this.commits[k], diff = this.diffs[k] || [], mono = (str, o = {}) => T(str, Object.assign({ size: 9.5, design: 'monospaced', nowrap: true, color: '#000' }, o));
      const parent = c.parents.length ? c.parents[0] : null;
      let follows = null; for (let j = k - 1; j >= 0; j--) if (this.commits[j].tag) { follows = this.commits[j].tag; break; }
      const line = (l) => mono(l, { color: l[0] === '+' ? P.rgb(0, 0.5, 0) : l[0] === '-' ? P.rgb(0.75, 0, 0) : P.white(0.3) });
      const bar = H({ spacing: 6, style: { alignSelf: 'stretch', height: 22, padding: '0 8px', flex: 'none', background: P.white(0.92), borderTop: '1px solid ' + P.white(0.6), borderBottom: '1px solid ' + P.white(0.75) } },
        Tn('SHA1 ID:', { size: 10, color: '#000' }),
        div({ padding: '1px 4px', background: '#fff', boxShadow: `inset 0 0 0 1px ${P.white(0.65)}`, flex: 'none' }, mono(this.sha(k))),
        Sym('chevron.left', { size: 9, color: P.white(0.35) }), Sym('chevron.right', { size: 9, color: P.white(0.35) }),
        Spacer(),
        Tn(`Row ${k + 1} / ${total}`, { size: 10, color: P.white(0.3) }));
      const left = V({ align: 'leading', spacing: 1, style: { flex: '1 1 0', minWidth: 0, padding: '5px 8px', overflow: 'hidden', background: '#fff' } },
        mono(`Author: ${c.author}`), mono('Committer: natural selection'),
        parent !== null && mono(`Parent: ${this.sha(parent).slice(0, 12)} (${this.commits[parent].message.slice(0, 48)}${this.commits[parent].message.length > 48 ? '…' : ''})`, { color: P.rgb(0, 0.3, 0.75) }),
        mono(`Branch: ${c.branch || 'main'}${c.branch && !c.alive && c.lane ? ' (extinct)' : ''}`), follows && mono(`Follows: ${follows}`),
        [div({ height: 4 }), mono('    ' + c.message, { nowrap: false })], div({ height: 4 }),
        diff.map(([file, lines]) => [mono(`diff --git a/${file} b/${file}`, { weight: 'bold' }), lines.map(line)]));
      const right = V({ align: 'leading', spacing: 2, style: { width: 150, flex: 'none', padding: '5px 8px', borderLeft: '1px solid ' + P.white(0.75), background: '#fff' } },
        H({ spacing: 8 }, H({ spacing: 3 }, Sym('smallcircle.filled.circle', { size: 9, color: P.rgb(0.1, 0.45, 0.9) }), Tn('Patch', { size: 10, color: '#000' })),
          H({ spacing: 3 }, Sym('circle', { size: 9, color: P.white(0.4) }), Tn('Tree', { size: 10, color: '#000' }))),
        div({ height: 2 }), mono('Comments', { color: P.rgb(0, 0.3, 0.75) }), diff.map(([file]) => mono(file)));
      return V({ spacing: 0, style: { alignSelf: 'stretch', height: GitGraph.paneH, flex: 'none', minHeight: 0 } },
        bar, H({ spacing: 0, style: { alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, alignItems: 'stretch' } }, left, right));
    },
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
    // (Rows as far apart at every stage as at the last, when all the commits are in: laid out for as many as there
    // are by then, so the lines don't move closer together as commits come in.)
    const rows = Math.max(...Object.values(PrimateGit.stages), to);
    return GitGraph(PrimateGit.commits, from + Math.ceil((to - from) * Math.min(1, t / 0.7)), a.size, rows, (k) => PrimateGit.details(k, a.size, to));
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

  // ---- WalletApp: the first coins (Lydia, ~600 BCE), as a card in a phone's wallet, the older kinds of money
  // stacked behind it. (The cards' faces: wallet-*.jpg.)

  /// A card: its picture, with its name and what it is over the picture's quiet top left.
  const walletCard = (title, detail, art, dark, symbol, h, extra) => {
    const ink = dark ? 'rgba(30,20,5,0.88)' : '#fff';
    return div(Object.assign({ position: 'relative', alignSelf: 'stretch', height: h, flex: 'none', borderRadius: 13, overflow: 'hidden', boxShadow: '0 -2px 10px rgba(0,0,0,0.45)' }, extra),
      P.Img(art, { style: { position: 'absolute', inset: 0 } }),
      div({ position: 'absolute', inset: 0, background: dark ? 'linear-gradient(180deg, rgba(255,255,255,0.18), rgba(255,255,255,0) 40%)' : 'linear-gradient(180deg, rgba(0,0,0,0.35), rgba(0,0,0,0) 45%)' }),
      H({ align: 'top', style: { position: 'absolute', left: 14, right: 14, top: 10, color: ink } },
        V({ align: 'leading', spacing: 2 }, Tn(title, { size: 13, weight: 'semibold' }), Tn(detail, { size: 10, opacity: 0.8 })),
        Spacer(), Sym(symbol, { size: 15 })),
      strokeOverlay('rgba(255,255,255,0.28)', 1, 13));
  };
  const walletStack = [
    ['Silver by weight: the shekel', 'Mesopotamia · from ~2500 BCE', 'wallet-shekel', true, 'scalemass.fill'],
    ['Cowrie shells', 'China, India, Africa · from ~1200 BCE', 'wallet-cowrie', true, 'seal.fill'],
    ['Spade and knife money', 'Bronze · Zhou China · ~650 BCE', 'wallet-spade', false, 'hammer.fill'],
  ];
  const walletPayments = [
    ['Wine seller, Sardis market', 'Just now', '1 stater', 0.5],
    ['Temple of Artemis, Ephesus', 'Offering · Yesterday', '⅓ stater', -1],
    ['Royal mint, Sardis', 'Weighed and stamped · Monday', '−2% (the king\'s cut)', -1],
  ];
  P.artifacts.wallet = (a, t) => {
    const w = a.size[0], cardW = w - 32, cardH = Math.round(cardW / 1.6), peek = 44, top = 56;
    // As the window opens the cards come up from its bottom edge, one after another: the stack first, then the front one.
    const rise = (k) => { const x = smooth(t, 0.03 + 0.045 * k, 0.2 + 0.045 * k); return 1 - (1 - x) * (1 - x); };
    const stack = walletStack.map((c, k) => P.style(walletCard(c[0], c[1], c[2], c[3], c[4], cardH),
      { position: 'absolute', left: 16, right: 16, top: top + k * peek, transform: `translateY(${500 * (1 - rise(k))}px)` }));
    const frontTop = top + walletStack.length * peek, paid = t > 0.5;
    const front = walletCard('Lydian stater', 'Electrum (gold and silver) · Sardis', 'wallet-stater', true, 'wave.3.right', cardH,
      { position: 'absolute', left: 16, right: 16, top: frontTop, transform: `translateY(${500 * (1 - rise(3))}px)` });
    front.appendChild(V({ align: 'leading', spacing: 2, style: { position: 'absolute', left: 14, bottom: 12, color: 'rgba(30,20,5,0.88)' } },
      Tn('KING ALYATTES', { size: 9, weight: 'semibold', opacity: 0.7 }),
      Tn('•••• ~600 BCE', { size: 14, weight: 'medium', digits: true }),
      Tn('⅓ stater = 4.7 g, stamped with a lion', { size: 10, opacity: 0.8 })));
    // Paying: hold it near, then done.
    const hold = smooth(t, 0.22, 0.28) * (1 - smooth(t, 0.48, 0.5)), done = smooth(t, 0.5, 0.56);
    const statusTop = frontTop + cardH + 12;
    const status = div({ position: 'absolute', left: 0, right: 0, top: statusTop, height: 34 },
      hold > 0 ? H({ spacing: 7, style: { position: 'absolute', left: 0, right: 0, top: 0, justifyContent: 'center', opacity: hold } },
        div({ position: 'relative', width: 26, height: 26, flex: 'none', display: 'flex', alignItems: 'center', justifyContent: 'center' },
          div({ position: 'absolute', inset: 0, borderRadius: 13, border: '2px solid rgba(10,132,255,0.9)', transform: `scale(${0.7 + 0.3 * ((t * 6) % 1)})`, opacity: 1 - ((t * 6) % 1) }),
          Sym('wave.3.right', { size: 11, color: P.rgb(0.04, 0.52, 1) })),
        Tn('Hold near a merchant in Sardis to pay', { size: 11.5, weight: 'medium', color: 'rgba(255,255,255,0.85)' })) : null,
      done > 0 ? H({ spacing: 7, style: { position: 'absolute', left: 0, right: 0, top: 0, justifyContent: 'center', opacity: done } },
        Sym('checkmark.circle.fill', { size: 24, color: P.rgb(0.2, 0.8, 0.35) }),
        V({ align: 'leading', spacing: 0 }, Tn('Done', { size: 13, weight: 'semibold', color: '#fff' }),
          Tn('Paid: 1 stater · about a month\'s pay', { size: 10.5, color: 'rgba(255,255,255,0.7)' }))) : null,
      hold <= 0 && done <= 0 ? H({ style: { position: 'absolute', left: 0, right: 0, top: 6, justifyContent: 'center' } }, Tn('Hold near a merchant in Sardis to pay', { size: 11, color: 'rgba(255,255,255,0.7)' })) : null);
    // What it's paid for lately.
    const rows = walletPayments.filter((p) => p[3] < 0 || t > p[3]);
    const panel = V({ align: 'leading', spacing: 0, style: { position: 'absolute', left: 16, right: 16, top: statusTop + 44, padding: '10px 12px 4px', borderRadius: 12, background: P.white(0.11), opacity: smooth(t, 0.12, 0.25) } },
      Tn('Latest Transactions', { size: 13, weight: 'semibold', color: '#fff', style: { marginBottom: 4 } }),
      rows.map((p, k) => H({ spacing: 9, style: { alignSelf: 'stretch', padding: '5px 0', borderTop: k ? '0.5px solid rgba(255,255,255,0.12)' : null, opacity: p[3] < 0 ? 1 : smooth(t, p[3], p[3] + 0.06) } },
        P.Img('wallet-coin.png', { fit: 'fit', style: { width: 30, height: 30, flex: 'none', borderRadius: 7, backgroundColor: P.white(0.16), backgroundSize: '80%' } }),
        V({ align: 'leading', spacing: 1, style: { flex: '1 1 0', minWidth: 0 } }, Tn(p[0], { size: 11.5, weight: 'semibold', color: '#fff', lineLimit: 1 }), Tn(p[1], { size: 9.5, color: 'rgba(255,255,255,0.55)', lineLimit: 1 })),
        Tn(p[2], { size: 11, weight: 'medium', color: 'rgba(255,255,255,0.85)', nowrap: true }))));
    return div({ position: 'relative', overflow: 'hidden', width: w, height: a.size[1], background: '#000' },
      H({ style: { position: 'absolute', left: 16, right: 16, top: 14 } }, Tn('Wallet', { size: 24, weight: 'bold', color: '#fff' }), Spacer(), Sym('plus.circle.fill', { size: 22, color: 'rgba(255,255,255,0.85)' })),
      stack, front, status, panel);
  };

  // The app's text is drawn with macOS's ordinary font smoothing (stems a touch heavier), where base.css asks for
  // plain antialiasing: these windows match the app's pictures much more closely with it back on.
  for (const name of ['flyerCAD', 'telephoneSchematic', 'declarationDoc', 'primateGit', 'wallAlert', 'printQueue', 'wallet']) {
    const make = P.artifacts[name];
    P.artifacts[name] = (a, t) => { const node = make(a, t); node.style.webkitFontSmoothing = 'subpixel-antialiased'; return node; };
  }
})();
