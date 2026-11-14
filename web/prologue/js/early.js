// CosmicPrologue.swift: the early universe's scene builders (`Scenes.bigBang` … `Scenes.sun`), `Textures`, and
// the content views NotesContent, MonitorContent, ComputeTracker, ChartContent, MammalPie, UniverseContents,
// ClimateContent, PieChart, ImpactStreak, ElementBar, PeriodicTable and GalaxyDrawing.
//
//   P.Scenes.<name>(…)      the Swift name and positional arguments; returns a SceneFrame / Win / [Win] / point
//   P.Textures.cmb, .starfield   canvases (made once, on first use) with the pixels of the Swift CGImages;
//                                P.Textures.url('cmb') is the same picture as a data URL
//   P.x.<StructName>(…)     a Node that fills the box it is put in (arguments: the struct's stored properties, in order)
//
// A view's Canvas that takes whatever room it is given (as a SwiftUI Canvas does) is a <p-canvas> here: it
// measures itself when it lands on the page (and whenever P.morph repaints it) and draws at that size.
(function () {
  const P = window.P, { V, H, Spacer, div } = P;
  // P.T, half a point lower at the sizes where the app's text sits there (measured against the app's
  // pictures: the system font at 11, 9 and 7.2 points, the serif at 11.5 and 16).
  const lowered = (o) => (o.design === 'serif' ? o.size === 11.5 || o.size === 16 : !o.design && (o.size === 11 || o.size === 9 || o.size === 7.2));
  const T = (text, o = {}) => {
    const n = P.T(text, o);
    if (lowered(o)) n.style.top = '0px';
    return n;
  };
  const smoothing = 'auto';
  /// The font size at which one line of `text` fits `width` (.lineLimit(1).minimumScaleFactor(min)).
  const fitSize = (text, size, weight, width, min, extra) => {
    let s = size;
    for (let pass = 0; pass < 3; pass++) {
      const w = P.textWidth(text, s, weight, 'default', extra);
      if (w <= width) break;
      s = Math.max(size * min, (s * width) / w - 0.01);
    }
    return s;
  };
  // The app draws into Display P3, so a see-through colour over another mixes there, not in sRGB: the
  // opaque sRGB colour that `rgb` at opacity `a` over `under` comes out as (components 0…1).
  const p3Over = (rgb, a, under) => {
    const lin = (v) => (v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4));
    const gam = (v) => (v <= 0.0031308 ? 12.92 * v : 1.055 * Math.pow(v, 1 / 2.4) - 0.055);
    const toP3 = (c) => { const [r, g, b] = c.map(lin); return [0.8225 * r + 0.1774 * g, 0.0332 * r + 0.9669 * g, 0.0171 * r + 0.0724 * g + 0.9108 * b].map(gam); };
    const x = toP3(rgb), y = toP3(under);
    const [r, g, b] = x.map((v, i) => lin(v * a + y[i] * (1 - a)));
    return P.rgb(...[1.2249 * r - 0.2247 * g, -0.042 * r + 1.0419 * g, -0.0197 * r - 0.0786 * g + 1.0979 * b].map((v) => gam(Math.max(0, v))));
  };
  const smooth = (x, a, b) => P.smooth(x, a, b);
  const rnd = (i, salt) => P.rnd(i, salt);
  const mixN = (a, b, t) => a + (b - a) * t;
  const mixP = (a, b, t) => ({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });
  const pt = (x, y) => ({ x, y });
  const sz = (width, height) => ({ width, height });

  // ---------------------------------------------------------------------------------------------
  // A canvas that fills its box.

  if (window.customElements && !customElements.get('p-canvas')) {
    customElements.define('p-canvas', class extends HTMLElement {
      connectedCallback() { const c = this.firstChild; if (c && c._draw) P.paint(c); }
    });
  }
  /// Canvas { ctx, size in … } with no frame of its own: draw(ctx, width, height) in points at whatever size
  /// the box turns out to be. `style` goes on the box (flex, background, borderRadius…).
  const FillCanvas = (draw, style) => {
    const c = P.el('canvas', { style: { position: 'absolute', left: 0, top: 0, width: '100%', height: '100%' } });
    c._w = 0; c._h = 0;
    c._draw = (ctx) => {
      const cv = ctx.canvas;
      if (!cv.isConnected) return;
      const cs = getComputedStyle(cv);
      const w = parseFloat(cs.width), h = parseFloat(cs.height);
      if (!(w > 0 && h > 0)) return;
      const pw = Math.max(1, Math.round(w * 2)), ph = Math.max(1, Math.round(h * 2));
      if (cv.width !== pw) cv.width = pw;
      if (cv.height !== ph) cv.height = ph;
      ctx.setTransform(pw / w, 0, 0, ph / h, 0, 0);
      ctx.clearRect(0, 0, w, h);
      draw(ctx, w, h);
    };
    return P.el('p-canvas', { style: Object.assign({ display: 'block', position: 'relative', overflow: 'hidden', minWidth: 0, minHeight: 0 }, style) }, c);
  };
  const fillRect = (ctx, x, y, w, h, color) => { ctx.fillStyle = color; ctx.fillRect(x, y, w, h); };
  const fillEllipse = (ctx, x, y, w, h, color) => {
    ctx.fillStyle = color; ctx.beginPath(); ctx.ellipse(x + w / 2, y + h / 2, w / 2, h / 2, 0, 0, 2 * Math.PI); ctx.fill();
  };
  const strokePath = (ctx, pts, color, width) => {
    if (pts.length < 2) return;
    ctx.beginPath();
    let pen = false;
    for (const p of pts) {
      if (p === null) { pen = false; continue; }
      if (pen) ctx.lineTo(p[0], p[1]); else { ctx.moveTo(p[0], p[1]); pen = true; }
    }
    ctx.strokeStyle = color; ctx.lineWidth = width; ctx.lineJoin = 'miter'; ctx.lineCap = 'butt'; ctx.miterLimit = 10; ctx.stroke();
  };
  /// ctx.draw(Text(label).font(.system(size:)), at:, anchor:): the text's box centred on the point, or its bottom edge there.
  const drawText = (ctx, text, x, y, size, color, anchor) => {
    const L = P.lineHeight(size);
    const top = anchor === 'bottom' ? y - L : y - L / 2;
    ctx.font = `${size}px ${P.family('default')}`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic'; ctx.fillStyle = color;
    ctx.fillText(text, x, top + (L - 1.1934 * size) / 2 + 0.9524 * size);
  };
  const log10 = Math.log10;

  // ---------------------------------------------------------------------------------------------
  // Scenes: the early universe.

  const S = (P.Scenes = P.Scenes || {});
  const winDefaults = { opacity: 1, scale: 1, glow: null, dashed: false, paper: false, topmost: false, bare: false };
  const Win = (o) => (typeof P.Win === 'function' ? P.Win(o) : Object.assign({}, winDefaults, o));
  const frameDefaults = () => ({
    black: 1, plasma: 0, cmb: 0, stars: 0, today: 0, windows: [], bang: null, bios: null, fog: 0, photons: null, bubbles: [], bubbleFog: 0,
    rings: [], flash: 0, menu: 1, app: 'Universe', cursor: null, waitCursor: false, note: null, gradient: null, gradientAlpha: 1,
    wallpaper: null, wallpaperBefore: null, wallpaperMix: 1, front: new Set(), emblem: null, frost: 0, redFlash: 0, impact: null,
  });
  const SceneFrame = () => (typeof P.SceneFrame === 'function' ? P.SceneFrame() : frameDefaults());
  const Note = (o) => (typeof P.Note === 'function' ? P.Note(o) : o);
  const member = (s, name) => (typeof s[name] === 'function' ? s[name]() : s[name]);
  const symbol = (big, small, color) => ({ case: 'symbol', args: [big, small, color] });

  // 0. The universe starts up like a PC, and at the same time a dot appears in the dark and blows up into
  // everything: over the screen's text, which is still being written as it grows (its last line at 0.55).
  S.bigBang = (u, s) => {
    const f = SceneFrame();
    f.bios = u * 0.65;
    const b = u;
    if (b > 0) f.bang = b;
    f.plasma = smooth(b, 0.82, 1);
    f.menu = smooth(b, 0.88, 1);
    return f;
  };

  // 1. Quarks are dragged together in threes: protons and neutrons.
  S.neutronGroups = new Set([2, 5]);
  S.groupCenter = (g, s) => s.p(0.14 + 0.24 * (g % 4), 0.26 + 0.48 * Math.trunc(g / 4));

  /// hadron(g, s, at = nil, title = nil)
  S.hadron = (g, s, at, title) => {
    const neutron = S.neutronGroups.has(g);
    return Win({
      id: 'hadron' + g, title: title != null ? title : neutron ? 'Neutron' : 'Proton', center: at != null ? at : S.groupCenter(g, s),
      size: sz(150, 96),
      content: neutron ? symbol('n', 'u d d · charge 0', P.rgb(0.5, 0.6, 0.75)) : symbol('p⁺', 'u u d · charge +1', P.rgb(0.95, 0.45, 0.4)),
    });
  };

  S.hadrons = (u, s) => {
    const f = SceneFrame();
    f.plasma = 1;
    const colors = [P.rgb(1, 0.3, 0.3), P.rgb(0.3, 0.9, 0.4), P.rgb(0.35, 0.55, 1)];
    const move = smooth(u, 0.18, 0.62);
    const merge = smooth(u, 0.66, 0.84);
    for (let g = 0; g < 8; g++) {
      const neutron = S.neutronGroups.has(g);
      const c = S.groupCenter(g, s);
      for (let k = 0; k < 3; k++) {
        const idx = g * 3 + k;
        const up = neutron ? k === 0 : k < 2;
        const start = s.p(0.05 + 0.9 * rnd(idx, 1), 0.05 + 0.9 * rnd(idx, 2));
        const angle = (k * 2 * Math.PI) / 3 - Math.PI / 2;
        const r = 58 * (1 - merge);
        const target = pt(c.x + r * Math.cos(angle), c.y + r * Math.sin(angle));
        const jitter = 14 * (1 - move);
        const pos = mixP(start, target, move);
        pos.x += jitter * Math.sin(u * 70 + idx);
        pos.y += jitter * Math.cos(u * 83 + idx * 1.7);
        f.windows.push(Win({ id: 'q' + idx, title: up ? 'up quark' : 'down quark', center: pos, size: sz(92, 64),
          content: { case: 'particle', args: [up ? 'u' : 'd', colors[k]] }, opacity: 1 - merge, scale: 1 - 0.3 * merge }));
      }
      const h = S.hadron(g, s);
      h.opacity = merge;
      h.scale = 0.6 + 0.4 * merge;
      f.windows.push(h);
    }
    // Dragging the first quark into place.
    if (u > 0.12 && u < 0.66) {
      const w = f.windows[0];
      f.cursor = pt(w.center.x + 10, w.center.y - w.size.height / 2 + 10);
    }
    return f;
  };

  // 2. A neutron and a proton make deuterium; two deuteriums make helium-4. The rest stay hydrogen.
  S.nucleosynthesis = (u, s) => {
    const f = SceneFrame();
    f.plasma = 1 - 0.4 * u;
    f.black = 1;
    const center = member(s, 'center');
    const deuterium = [];
    [[2, 3], [5, 6]].forEach(([a, b], n) => {
      const t0 = 0.06 + 0.06 * n;
      const pa = S.groupCenter(a, s), pb = S.groupCenter(b, s);
      const mid = mixP(pa, pb, 0.5);
      const pull = smooth(u, t0, t0 + 0.2);
      const fuse = smooth(u, t0 + 0.18, t0 + 0.28);
      for (const [g, p] of [[a, pa], [b, pb]]) {
        const w = S.hadron(g, s, mixP(p, mid, pull));
        w.opacity = 1 - fuse;
        f.windows.push(w);
      }
      const toHelium = smooth(u, 0.45, 0.62);
      const heliumFuse = smooth(u, 0.6, 0.7);
      deuterium.push(Win({ id: 'D' + n, title: 'Deuterium', center: mixP(mid, center, toHelium), size: sz(170, 104),
        content: symbol('²H', '1 proton · 1 neutron', P.rgb(0.35, 0.75, 0.75)), opacity: fuse * (1 - heliumFuse), scale: 0.7 + 0.3 * fuse }));
    });
    f.windows.push(...deuterium);
    const he = smooth(u, 0.6, 0.7);
    f.windows.push(Win({ id: 'He', title: 'Helium-4', center, size: sz(200, 124),
      content: symbol('⁴He', '2 protons · 2 neutrons', P.rgb(0.95, 0.75, 0.3)),
      opacity: he, scale: 0.6 + 0.4 * he, glow: he > 0 ? P.sys('orange', 0.5 * he) : null }));
    for (const g of [0, 1, 4, 7]) f.windows.push(S.hadron(g, s, null, u > 0.8 ? 'Hydrogen nucleus' : null));
    const el = smooth(u, 0.72, 0.82);
    f.windows.push(Win({ id: 'elements', title: 'Elements', center: s.p(0.86, 0.5), size: sz(250, 170),
      content: { case: 'elements', args: [] }, opacity: el, scale: 0.85 + 0.15 * el }));
    // Dragging the first neutron to its proton.
    if (u > 0.06 && u < 0.26) f.cursor = mixP(S.groupCenter(2, s), S.groupCenter(3, s), smooth(u, 0.06, 0.26));
    return f;
  };

  S.nuclei = [0, 1, 4, 7];

  // 3. Electrons zip about in a glowing fog until nuclei catch them; then the fog clears.
  S.recombination = (u, s) => {
    const f = SceneFrame();
    f.plasma = 0.6 * (1 - smooth(u, 0.55, 0.85));
    f.cmb = smooth(u, 0.55, 0.85);
    const caught = [false, false, false, false, false, false];
    const electrons = [];
    const center = member(s, 'center'), area = member(s, 'area');
    for (let i = 0; i < 6; i++) {
      const c = smooth(u, 0.28 + 0.045 * i, 0.5 + 0.045 * i);
      caught[i] = c > 0.9;
      const free = pt(center.x + area.width * 0.42 * Math.sin(u * 19 + i * 1.9), center.y + area.height * 0.38 * Math.cos(u * 27 + i * 2.6));
      const home = i < 4 ? S.groupCenter(S.nuclei[i], s) : center;
      const target = pt(home.x + 60, home.y - 30);
      electrons.push(Win({ id: 'e' + i, title: 'electron', center: mixP(free, target, c), size: sz(84, 56),
        content: { case: 'particle', args: ['e⁻', P.rgb(0.4, 0.85, 1)] }, opacity: 1 - smooth(c, 0.85, 1), scale: 1 - 0.4 * c }));
    }
    S.nuclei.forEach((g, i) => {
      const w = S.hadron(g, s, null, caught[i] ? 'Hydrogen atom' : 'Hydrogen nucleus');
      if (caught[i]) w.content = symbol('H', '1 proton · 1 electron', P.rgb(0.95, 0.55, 0.5));
      f.windows.push(w);
    });
    const heliumAtom = caught[4] && caught[5];
    f.windows.push(Win({ id: 'He', title: heliumAtom ? 'Helium atom' : 'Helium-4', center, size: sz(200, 124),
      content: symbol('He', heliumAtom ? '2 protons · 2 neutrons · 2 electrons' : '2 protons · 2 neutrons', P.rgb(0.95, 0.75, 0.3)) }));
    f.windows.push(Win({ id: 'elements', title: 'Elements', center: s.p(0.86, 0.5), size: sz(250, 170),
      content: { case: 'elements', args: [] }, opacity: 1 - smooth(u, 0, 0.12) }));
    f.windows.push(...electrons);
    // (Foggy, but not so thick that the windows can't be read.)
    f.fog = 0.5 * (1 - smooth(u, 0.55, 0.8));
    f.photons = u;
    return f;
  };

  S.clumps = [[0.22, 0.42], [0.52, 0.34], [0.8, 0.62]];

  /// atomWins(s, gather:, dim:, scale:)
  S.atomWins = (s, gather, dim, scale) => {
    const homes = [['Hydrogen atom', S.groupCenter(0, s), 0], ['Hydrogen atom', S.groupCenter(4, s), 0],
      ['Hydrogen atom', S.groupCenter(1, s), 1], ['Helium atom', member(s, 'center'), 1], ['Hydrogen atom', S.groupCenter(7, s), 2]];
    return homes.map((h, i) => {
      const c = S.clumps[h[2]];
      // Gathered: a neat cascade on top of the clump's dark matter, one step per atom already there.
      const j = homes.slice(0, i).filter((x) => x[2] === h[2]).length;
      const cp = s.p(c[0], c[1]);
      const target = pt(cp.x + j * 26 - 8, cp.y + j * 22 - 6);
      const helium = h[0] === 'Helium atom';
      return Win({ id: helium ? 'He' : 'hadron' + [0, 4, 1, -1, 7][i], title: h[0], center: mixP(h[1], target, gather),
        size: helium ? sz(200, 124) : sz(150, 96),
        content: helium ? symbol('He', '2 protons · 2 neutrons · 2 electrons', P.rgb(0.95, 0.75, 0.3)) : symbol('H', '1 proton · 1 electron', P.rgb(0.95, 0.55, 0.5)),
        opacity: 1 - 0.55 * dim, scale });
    });
  };

  /// darkMatterWins(s, gather:, opacity:)
  S.darkMatterWins = (s, gather, opacity) => [0, 1, 2, 3, 4, 5].map((i) => {
    const c = S.clumps[Math.trunc(i / 2)];
    const start = s.p(0.1 + 0.8 * rnd(i, 40), 0.1 + 0.8 * rnd(i, 41));
    // Gathered: the clump's two halos, stepped back behind where its atoms will stack.
    const cp = s.p(c[0], c[1]);
    const target = pt(cp.x - (i % 2 === 0 ? 64 : 36), cp.y - (i % 2 === 0 ? 50 : 28));
    return Win({ id: 'dm' + i, title: 'Dark matter', center: mixP(start, target, gather), size: sz(170, 120),
      content: { case: 'darkMatter', args: [] }, opacity, dashed: true });
  });

  // 4. Nothing shines. Dark matter quietly pulls the gas into clumps.
  S.darkAges = (u, s) => {
    const f = SceneFrame();
    f.cmb = 1 - smooth(u, 0, 0.35);
    f.windows.push(...S.darkMatterWins(s, smooth(u, 0.1, 0.8), 0.55 * smooth(u, 0.05, 0.2)));
    f.windows.push(...S.atomWins(s, smooth(u, 0.35, 0.95), smooth(u, 0, 0.3), 1 - 0.3 * smooth(u, 0.35, 0.95)));
    const a = smooth(u, 0.15, 0.25);
    f.windows.push(Win({ id: 'lights', title: 'Light Sources', center: s.p(0.9, 0.08), size: sz(210, 96),
      content: { case: 'text', args: ['0', 'stars running'] }, opacity: a }));
    f.cursor = s.p(0.5, 0.62);
    f.waitCursor = u > 0.2;
    return f;
  };

  /// starWin(k, s, grow:)
  S.starWin = (k, s, grow) => {
    const c = S.clumps[k];
    return Win({ id: 'star' + k, title: 'Star (Population III)', center: s.p(c[0], c[1]),
      size: sz(160 * (0.4 + 0.6 * grow), 120 * (0.4 + 0.6 * grow)),
      content: { case: 'star', args: [P.rgb(0.75, 0.88, 1)] }, opacity: grow, glow: P.rgb(0.6, 0.8, 1, 0.8 * grow) });
  };

  S.ejecta = [['Carbon', 'C', 'gray'], ['Oxygen', 'O', 'cyan'], ['Neon', 'Ne', 'pink'], ['Magnesium', 'Mg', 'green'], ['Silicon', 'Si', 'yellow'], ['Iron', 'Fe', 'orange']];

  /// ejectaWins(s, out:, opacity:)
  S.ejectaWins = (s, out, opacity) => {
    const c = s.p(S.clumps[1][0], S.clumps[1][1]);
    return S.ejecta.map((e, k) => {
      const a = (k * Math.PI) / 3 + 0.3;
      const d = 70 + out * 260;
      return Win({ id: 'ej' + k, title: e[0], center: pt(c.x + d * Math.cos(a), c.y + d * Math.sin(a) * 0.8),
        size: sz(96, 64), content: symbol(e[1], null, P.sys(e[2])), opacity, scale: 0.5 + 0.5 * Math.min(1, out * 3) });
    });
  };

  // 5. The clumps light up as huge blue stars; one blows up and scatters new elements.
  S.firstStars = (u, s) => {
    const f = SceneFrame();
    f.stars = 0.7 * smooth(u, 0.15, 0.6);
    const collapse = smooth(u, 0, 0.15);
    f.windows.push(...S.darkMatterWins(s, 1, 0.55 * (1 - collapse)));
    f.windows.push(...S.atomWins(s, 1, 1, 0.7 * (1 - collapse)).map((w) => { w.opacity *= 1 - collapse; return w; }));
    let lit = 0;
    for (let k = 0; k < 3; k++) {
      const g = smooth(u, 0.05 + 0.06 * k, 0.25 + 0.06 * k);
      const w = S.starWin(k, s, g);
      if (k === 1) {
        const swell = smooth(u, 0.55, 0.68);
        w.scale = 1 + 0.45 * swell;
        w.title = swell > 0.3 ? 'Supernova!' : w.title;
        w.opacity *= 1 - smooth(u, 0.66, 0.72);
      }
      if (w.opacity > 0.5) lit += 1;
      f.windows.push(w);
    }
    const out = smooth(u, 0.68, 0.95);
    if (u > 0.66) f.windows.push(...S.ejectaWins(s, out, smooth(u, 0.66, 0.72)));
    f.windows.push(Win({ id: 'lights', title: 'Light Sources', center: s.p(0.9, 0.08), size: sz(210, 96),
      content: { case: 'text', args: [String(lit), lit === 1 ? 'star running' : 'stars running'] } }));
    const ring = smooth(u, 0.64, 0.95);
    if (ring > 0 && ring < 1) f.rings.push([s.p(S.clumps[1][0], S.clumps[1][1]), 40 + ring * 520, 1 - ring]);
    f.flash = 0.5 * smooth(u, 0.62, 0.66) * (1 - smooth(u, 0.66, 0.76));
    return f;
  };

  S.galaxySpots = [[0.22, 0.42], [0.8, 0.62], [0.12, 0.85], [0.6, 0.86], [0.92, 0.24]];

  /// galaxyWins(s, u:, appear: (k) => 0…1)
  S.galaxyWins = (s, u, appear) => S.galaxySpots.map((g, k) => {
    const a = appear(k);
    return Win({ id: 'gal' + k, title: 'Galaxy', center: s.p(g[0], g[1]), size: sz(150, 110),
      content: { case: 'galaxy', args: [u * 2 + k] }, opacity: a, scale: 0.6 + 0.4 * a, glow: P.white(1, 0.25 * a) });
  });

  // 6. Bubbles of light from the first galaxies eat away the dark fog.
  S.reionization = (u, s) => {
    const f = SceneFrame();
    f.stars = 0.75;
    const fade = smooth(u, 0, 0.2);
    f.windows.push(...S.ejectaWins(s, 1 + 0.3 * fade, 1 - fade));
    for (const k of [0, 2]) {
      const w = S.starWin(k, s, 1);
      w.opacity = 1 - smooth(u, 0.04, 0.16);
      f.windows.push(w);
    }
    f.windows.push(Win({ id: 'lights', title: 'Light Sources', center: s.p(0.9, 0.08), size: sz(210, 96),
      content: { case: 'text', args: ['2', 'stars running'] }, opacity: 1 - fade }));
    f.windows.push(...S.galaxyWins(s, u, (k) => (k < 2 ? smooth(u, 0.04, 0.16) : smooth(u, 0.08 + 0.06 * k, 0.22 + 0.06 * k))));
    const size = member(s, 'size');
    const diag = Math.hypot(size.width, size.height);
    f.bubbleFog = 0.9 * (1 - smooth(u, 0.86, 0.96));
    f.bubbles = S.galaxySpots.map((g, k) => [s.p(g[0], g[1]), smooth(u, 0.08 + 0.05 * k, 0.9) * diag * 0.55]);
    return f;
  };

  S.satellites = ['Gaia–Enceladus', 'Sagittarius dwarf', 'Kraken', 'Sequoia', 'Helmi streams', 'Thamnos', 'Dwarf galaxy'];

  /// milkyWayWin(s, grow:, rot:, center: = nil, width: = 0.6)
  S.milkyWayWin = (s, grow, rot, center, width) => {
    if (width === undefined || width === null) width = 0.6;
    const area = member(s, 'area');
    return Win({ id: 'mw', title: 'Milky Way', center: center != null ? center : member(s, 'center'),
      size: sz(mixN(180, area.width * width, grow), mixN(130, area.height * 0.9, grow)),
      content: { case: 'galaxy', args: [rot] }, glow: P.rgb(0.7, 0.6, 1, 0.35) });
  };

  // 7. Small galaxies are dragged into one that keeps growing.
  S.milkyWay = (u, s) => {
    const f = SceneFrame();
    f.stars = 0.8;
    const center = member(s, 'center');
    const absorb = smooth(u, 0, 0.18);
    f.windows.push(...S.galaxyWins(s, 1 + u, () => 1 - absorb).map((w) => { w.center = mixP(w.center, center, absorb); return w; }));
    f.windows.push(S.milkyWayWin(s, smooth(u, 0.05, 0.9), u * 1.5));
    let cursor = null;
    S.satellites.forEach((name, k) => {
      const a = (k * 2 * Math.PI) / S.satellites.length + 0.4;
      const start = s.p(0.5 + 0.46 * Math.cos(a), 0.5 + 0.44 * Math.sin(a));
      const t0 = 0.14 + 0.1 * k;
      const t = smooth(u, t0, t0 + 0.1);
      const w = Win({ id: 'sat' + k, title: name, center: mixP(start, center, t), size: sz(156, 92),
        content: { case: 'dwarfGalaxy', args: [k] }, opacity: (1 - smooth(u, t0 + 0.08, t0 + 0.1)) * smooth(u, 0, 0.1), scale: 1 - 0.6 * t });
      if (u >= t0 && u < t0 + 0.1) cursor = pt(w.center.x + 12, w.center.y - (w.size.height * w.scale) / 2 + 10);
      f.windows.push(w);
    });
    f.cursor = cursor;
    return f;
  };

  // 8. Stars are born, swell, blow up and are put back as new stars; the periodic table fills in.
  S.recycling = (u, s) => {
    const f = SceneFrame();
    f.stars = 0.8;
    const slide = smooth(u, 0, 0.15);
    const mw = S.milkyWayWin(s, 1, 1.5 + u * 1.5, mixP(member(s, 'center'), s.p(0.38, 0.5), slide), mixN(0.6, 0.56, slide));
    f.windows.push(mw);
    const offsets = [[-0.3, -0.24], [0, -0.27], [0.3, -0.2], [-0.28, 0.22], [0.02, 0.26], [0.3, 0.22]];
    offsets.forEach((o, k) => {
      let ph = u * 2.2 + k / 6;
      ph -= Math.floor(ph);
      const c = pt(mw.center.x + o[0] * mw.size.width, mw.center.y + o[1] * mw.size.height);
      let title = 'Star', content = { case: 'star', args: [P.rgb(1, 0.95, 0.75)] }, size = sz(104, 76);
      let scale = smooth(ph, 0, 0.1), glow = P.sys('yellow', 0.4);
      if (ph > 0.55 && ph <= 0.75) {
        title = 'Red giant';
        content = { case: 'star', args: [P.rgb(1, 0.45, 0.3)] };
        scale = 1 + 0.4 * smooth(ph, 0.55, 0.72);
        glow = P.sys('red', 0.5);
      } else if (ph > 0.75) {
        title = 'Nebula';
        content = { case: 'cloud', args: [0] };
        size = sz(124, 84);
        scale = 1 - 0.3 * smooth(ph, 0.85, 1);
        glow = P.sys('purple', 0.4);
      }
      f.windows.push(Win({ id: 'slot' + k, title, center: c, size, content, scale, glow }));
    });
    const pT = smooth(u, 0.05, 0.15);
    f.windows.push(Win({ id: 'periodic', title: 'Periodic Table', center: s.p(0.86, 0.5), size: sz(340, 214),
      content: { case: 'periodic', args: [2 + Math.trunc(smooth(u, 0.1, 0.95) * 88)] }, opacity: pT, scale: 0.85 + 0.15 * pT }));
    const n = smooth(u, 0.4, 0.45) * (1 - smooth(u, 0.6, 0.65));
    if (n > 0) f.note = Note({ title: 'Trash', body: '1 red giant was moved to the Trash and put back as a new star.', symbol: 'trash.fill', shown: n });
    return f;
  };

  S.planets = [['Mercury', () => P.sys('gray')], ['Venus', () => P.rgb(0.9, 0.8, 0.55)], ['Earth', () => P.rgb(0.3, 0.6, 1)], ['Mars', () => P.rgb(0.9, 0.4, 0.25)],
    ['Jupiter', () => P.rgb(0.85, 0.7, 0.5)], ['Saturn', () => P.rgb(0.92, 0.82, 0.55)], ['Uranus', () => P.rgb(0.55, 0.85, 0.9)], ['Neptune', () => P.rgb(0.35, 0.45, 0.95)]];

  // 9. A nearby supernova squeezes a cloud of gas and dust; it collapses into the Sun, and planets spin up.
  S.sun = (u, s) => {
    const f = SceneFrame();
    f.stars = 0.8;
    const center = member(s, 'center'), area = member(s, 'area'), ssize = member(s, 'size');
    const fade = smooth(u, 0, 0.12);
    const mw = S.milkyWayWin(s, 1, 3, s.p(0.38, 0.5), 0.56);
    mw.opacity = 1 - fade;
    f.windows.push(mw);
    f.windows.push(Win({ id: 'periodic', title: 'Periodic Table', center: s.p(0.86, 0.5), size: sz(340, 214),
      content: { case: 'periodic', args: [90] }, opacity: 1 - fade }));
    const ring = smooth(u, 0.04, 0.3);
    if (ring > 0 && ring < 1) f.rings.push([pt(-0.1 * ssize.width, center.y), ring * ssize.width * 0.75, 1 - smooth(u, 0.22, 0.32)]);
    const jolt = 22 * smooth(u, 0.2, 0.26) * (1 - smooth(u, 0.26, 0.4));
    const collapse = smooth(u, 0.25, 0.55);
    const born = u > 0.55;
    const size = born ? sz(280, 210) : sz(mixN(560, 280, collapse), mixN(360, 210, collapse));
    const sunCenter = pt(center.x + jolt, center.y);
    f.windows.push(Win({ id: 'cloud', title: born ? 'The Sun' : u > 0.42 ? 'Protostar' : 'Molecular cloud', center: sunCenter, size,
      content: born ? { case: 'sun', args: [] } : { case: 'cloud', args: [smooth(u, 0.3, 0.55)] }, opacity: fade,
      glow: born ? P.sys('orange', 0.7) : null }));
    // The leftover disk: pebbles and planetesimals swirling around the protostar, which gather into the planets.
    const disk = smooth(u, 0.32, 0.45) * (1 - smooth(u, 0.62, 0.78));
    if (disk > 0) {
      for (let k = 0; k < 6; k++) {
        const rx = area.width * (0.3 + 0.04 * (k % 2)), ry = area.height * (0.3 + 0.04 * (k % 2));
        const angle = (k * Math.PI) / 3 + u * 6;
        const big = k % 2 === 0;
        f.windows.push(Win({ id: 'pebble' + k, title: big ? 'Planetesimal' : 'Pebbles', center: pt(sunCenter.x + rx * Math.cos(angle), sunCenter.y + ry * Math.sin(angle)),
          size: sz(132, 70), content: symbol(big ? '●' : '• • •', big ? 'km-sized' : 'dust sticking together', P.rgb(0.8, 0.65, 0.5)),
          opacity: disk, scale: 0.7 + 0.3 * disk }));
      }
    }
    S.planets.forEach((p, k) => {
      const a = smooth(u, 0.6 + 0.035 * k, 0.7 + 0.035 * k);
      if (!(a > 0)) return;
      const rx = area.width * (0.17 + 0.042 * k), ry = area.height * (0.26 + 0.03 * k);
      const angle = k * 1.3 + ((u - 0.6) * 9) / Math.pow(1 + k * 0.6, 1.5);
      const big = k === 4 || k === 5;
      f.windows.push(Win({ id: 'planet' + k, title: p[0], center: pt(sunCenter.x + rx * Math.cos(angle), sunCenter.y + ry * Math.sin(angle)),
        size: sz(big ? 104 : 86, big ? 66 : 54), content: { case: 'planet', args: [p[1]()] }, opacity: a, scale: 0.5 + 0.5 * a }));
    });
    return f;
  };

  // ---------------------------------------------------------------------------------------------
  // Textures (CGImages in Swift; a CGContext's y runs upwards, so y is flipped here).

  const textureCache = {};
  const texture = (name, width, height, draw) => {
    if (!textureCache[name]) {
      const c = document.createElement('canvas');
      c.width = width; c.height = height;
      draw(c.getContext('2d'));
      textureCache[name] = c;
    }
    return textureCache[name];
  };
  // CGColor(red:green:blue:alpha:) is a Generic RGB colour (gamma 1.8, its own primaries), and CoreGraphics
  // converts it on the way into the bitmap: the sRGB colour that ends up there. (The matrix and the gamma
  // are fitted to what CoreGraphics draws; they give its bytes to within one.)
  const generic = (r, g, b, a) => {
    const x = Math.pow(r, 1.8), y = Math.pow(g, 1.8), z = Math.pow(b, 1.8);
    const enc = (v) => (v <= 0.0031308 ? 12.92 * Math.max(0, v) : 1.055 * Math.pow(Math.min(1, v), 1 / 2.4) - 0.055);
    return P.rgb(enc(1.0253 * x - 0.0261 * y + 0.0008 * z), enc(0.0189 * x + 0.949 * y + 0.0318 * z), enc(-0.0015 * x - 0.0013 * y + 1.0028 * z), a);
  };
  const disc = (ctx, cx, cy, r) => { ctx.beginPath(); ctx.arc(cx, cy, r, 0, 2 * Math.PI); ctx.fill(); };
  const urlCache = {};
  P.Textures = {
    /// The cosmic microwave background: a mottle of blue, cyan, yellow and orange. 480 x 270.
    get cmb() {
      return texture('cmb', 480, 270, (ctx) => {
        ctx.fillStyle = generic(0.45, 0.55, 0.75, 1); ctx.fillRect(0, 0, 480, 270);
        const palette = [[0.1, 0.2, 0.7], [0.2, 0.6, 0.9], [0.95, 0.85, 0.3], [0.95, 0.5, 0.15], [0.8, 0.2, 0.1]];
        for (let i = 0; i < 5000; i++) {
          const c = palette[Math.trunc(rnd(i, 7) * palette.length)];
          ctx.fillStyle = generic(c[0], c[1], c[2], 0.22);
          const r = 3 + rnd(i, 8) * 12;
          disc(ctx, rnd(i, 9) * 480, 270 - rnd(i, 10) * 270, r);
        }
      });
    },
    /// 1600 x 1000.
    get starfield() {
      return texture('starfield', 1600, 1000, (ctx) => {
        ctx.fillStyle = '#000'; ctx.fillRect(0, 0, 1600, 1000);
        for (let i = 0; i < 1400; i++) {
          const r = 0.3 + Math.pow(rnd(i, 3), 4) * 1.6;
          ctx.fillStyle = generic(0.85 + 0.15 * rnd(i, 4), 0.88, 1, 0.3 + 0.7 * rnd(i, 5));
          disc(ctx, rnd(i, 1) * 1600 + r, 1000 - (rnd(i, 2) * 1000 + r), r);
        }
      });
    },
    /// The same picture as a data URL (for a CSS background).
    url(name) { return urlCache[name] || (urlCache[name] = P.Textures[name].toDataURL('image/png')); },
  };

  // ---------------------------------------------------------------------------------------------
  // The notepad.

  // The line heights NSAttributedString.boundingRect gives the serif system font (New York), and
  // ceil(ascender - descender + leading), at the sizes the notepad uses (measured in AppKit).
  // (New York's bold and semibold as AppKit draws them are lighter than CSS 700 and 600 of ui-serif: these match its widths.)
  const serifBold = 674, serifSemibold = 568;
  const nsSerif = { 14: { line: 16, ceil: 17, weight: serifBold }, 16: { line: 19, ceil: 20, weight: serifSemibold }, 12.5: { line: 15, ceil: 15, weight: 'regular' }, 11.5: { line: 14, ceil: 14, weight: 'regular' } };
  let lineMeasurer = null;
  const lineCountCache = new Map();
  /// How many lines `text` takes in the serif font at `size` in a column `width` wide.
  const lineCount = (text, size, width) => {
    const key = size + '|' + width + '|' + text;
    let n = lineCountCache.get(key);
    if (n !== undefined) return n;
    if (!lineMeasurer) {
      lineMeasurer = document.createElement('div');
      lineMeasurer.style.cssText = 'position:absolute;left:-99999px;top:0;visibility:hidden;white-space:pre-wrap;margin:0;padding:0;box-sizing:content-box;';
    }
    if (!lineMeasurer.isConnected) (document.body || document.documentElement).appendChild(lineMeasurer);
    const st = lineMeasurer.style;
    st.width = width + 'px'; st.fontSize = size + 'px'; st.fontWeight = P.weight(nsSerif[size].weight); st.fontFamily = P.family('serif'); st.lineHeight = '20px';
    lineMeasurer.textContent = text;
    n = Math.max(1, Math.round(lineMeasurer.getBoundingClientRect().height / 20));
    lineMeasurer.textContent = '';
    if (lineCountCache.size > 5000) lineCountCache.clear();
    lineCountCache.set(key, n);
    return n;
  };
  /// `text` as the browser breaks it in a column `width` wide, a string per line.
  const linesCache = new Map();
  const brokenLines = (text, size, weight, design, width) => {
    const key = [size, weight, design, width, text].join('|');
    let out = linesCache.get(key);
    if (out) return out;
    if (!lineMeasurer) lineCount('x', 14, 100);
    if (!lineMeasurer.isConnected) (document.body || document.documentElement).appendChild(lineMeasurer);
    const st = lineMeasurer.style;
    st.width = width + 'px'; st.fontSize = size + 'px'; st.fontWeight = P.weight(weight); st.fontFamily = P.family(design); st.lineHeight = '20px';
    lineMeasurer.textContent = text;
    const node = lineMeasurer.firstChild, range = document.createRange();
    out = [];
    let top = null, start = 0;
    const re = /\S+/g;
    let m;
    while (node && (m = re.exec(text))) {
      range.setStart(node, m.index); range.setEnd(node, m.index + 1);
      const y = Math.round(range.getBoundingClientRect().top);
      if (top !== null && y !== top) { out.push(text.slice(start, m.index)); start = m.index; }
      top = y;
    }
    out.push(text.slice(start));
    lineMeasurer.textContent = '';
    if (linesCache.size > 5000) linesCache.clear();
    linesCache.set(key, out);
    return out;
  };
  /// SwiftUI doesn't leave a short word alone on the second line of a two-line text: it brings what came before
  /// it (back to the last space or hyphen) down with it. Read off the app's pictures: every lone word of up to
  /// 10 characters was joined ("flight / on Earth", "the Sun- / centered model"), every one of 11 or more was
  /// left alone ("… invent oxygenic / photosynthesis"), and so were lone last words of texts of three lines or
  /// more. `text` with that break put in, a paragraph at a time.
  const pushedOut = (text, size, weight, width) => text.split('\n').map((par) => {
    const ls = brokenLines(par, size, weight, 'serif', width);
    if (ls.length !== 2) return par;
    const lone = ls[1].trim();
    if (/\s/.test(lone) || [...lone].length > 10) return par;
    const first = ls[0].replace(/\s+$/, '');
    const at = Math.max(first.lastIndexOf(' '), first.slice(0, -1).lastIndexOf('-')) + 1;
    if (at <= 0) return par;
    return first.slice(0, at).replace(/\s+$/, '') + '\n' + first.slice(at) + (ls[0].length > first.length ? ' ' : '') + ls[1];
  }).join('\n');
  /// The Swift's `text(_:_:_:spacing:maxLines:)`: the height boundingRect reports, cut to maxLines.
  const nsTextHeight = (t, size, w, spacing = 0, maxLines = 0) => {
    const m = nsSerif[size];
    const n = lineCount(t, size, w);
    const rh = n * m.line + (n - 1) * spacing;
    const line = m.ceil + spacing;
    const lines = Math.max(1, Math.trunc((rh + spacing) / line + 0.5));
    return Math.ceil(Math.min(rh, maxLines > 0 && lines > maxLines ? maxLines * line - spacing : rh));
  };

  /// Color.yellow.opacity(0.3) on the notepad's paper.
  const highlight = () => {
    const y = P.data.systemColors[P.dark ? 'dark' : 'light'].swiftuiYellow;
    return y ? p3Over(y.slice(0, 3), 0.3 * (y[3] === undefined ? 1 : y[3]), [1, 0.99, 0.95]) : P.sys('yellow', 0.3);
  };
  const chapterOf = (c) => (typeof c === 'number' ? P.CP.chapters[c] : c);

  // NotesContent(chapter, current)
  P.x.NotesContent = (chapter, current) => {
    const c = P.CP.chapters[chapter];
    const e = c.events[current];
    const next = P.x.NotesContent.upcoming(c, current);
    const gap = P.CP.untilNext(chapter, current);
    const black = (a) => P.rgb(0, 0, 0, a);
    // (The notepad is Stage.notesWidth wide: the columns its texts wrap in.)
    const inner = ((P.Stage && P.Stage.notesWidth) || 340) - 28;
    return V({ align: 'leading', spacing: 9, style: { padding: 14, width: '100%', height: '100%', overflow: 'hidden', color: P.white(0.13), justifyContent: 'flex-start', webkitFontSmoothing: smoothing } },
      T(pushedOut(c.title, 14, serifBold, inner), { size: 14, weight: serifBold, design: 'serif', color: black(0.55) }),
      // What's happening now, the biggest thing on the pad.
      V({ align: 'leading', spacing: 3, style: { padding: '9px 10px', alignSelf: 'stretch', background: highlight(), borderRadius: 7 } },
        T(e.when, { size: 11, weight: 'bold', digits: true, color: black(0.55) }),
        T(pushedOut(e.text, 16, serifSemibold, inner - 20), { size: 16, weight: serifSemibold, design: 'serif', lineSpacing: 1 }),
        gap != null && div({ paddingTop: 4 }, T(`Next event: ${gap} later`, { size: 10.5, color: black(0.5) }))),
      current === 0 && c.article.length > 0 && T(pushedOut(c.article, 12.5, 'regular', inner), { size: 12.5, design: 'serif', lineSpacing: 2 }),
      next.length > 0 && [
        div({ height: 1, alignSelf: 'stretch', background: black(0.12) }),
        T('COMING UP', { size: 9, weight: 'bold', tracking: 0.6, color: black(0.4) }),
        V({ align: 'leading', spacing: 7, style: { marginTop: -2, opacity: 0.55 } },
          next.map((k) => V({ align: 'leading', spacing: 1 },
            T(c.events[k].when, { size: 10, weight: 'semibold', digits: true, color: black(0.45) }),
            T(pushedOut(c.events[k].text, 11.5, 'regular', inner), { size: 11.5, design: 'serif', lineLimit: 3 })))),
      ]);
  };
  /// upcoming(chapter | chapter index, current): the events listed under the headline (the next two), as an array of
  /// indices (with lowerBound, upperBound and isEmpty, as Swift's Range).
  P.x.NotesContent.upcoming = (c, current) => {
    c = chapterOf(c);
    const lo = Math.min(c.events.length, current + 1), hi = Math.min(c.events.length, current + 3);
    const out = [];
    for (let k = lo; k < hi; k++) out.push(k);
    out.lowerBound = lo; out.upperBound = hi; out.isEmpty = lo >= hi;
    return out;
  };
  const heights = new Map();
  /// height(chapter:, current:, width:): the height of the notepad's contents at `width`.
  P.x.NotesContent.height = (chapter, current, width) => {
    const key = chapter * 10000 + current + '@' + width;
    let h = heights.get(key);
    if (h !== undefined) return h;
    const c = P.CP.chapters[chapter];
    const inner = width - 28;
    h = 14 + nsTextHeight(c.title, 14, inner);
    const e = c.events[current];
    h += 9 + 9 + 14 + 3 + nsTextHeight(e.text, 16, inner - 20, 1) + 9;
    if (P.CP.untilNext(chapter, current) != null) h += 4 + 13;
    if (current === 0 && c.article.length > 0) h += 9 + nsTextHeight(c.article, 12.5, inner, 2);
    const next = P.x.NotesContent.upcoming(c, current);
    if (next.length > 0) h += 9 + 1 + 9 + 11;
    for (const k of next) h += 7 + 13 + 1 + nsTextHeight(c.events[k].text, 11.5, inner, 0, 3);
    h += 14 + 4;
    heights.set(key, h);
    return h;
  };

  // ---------------------------------------------------------------------------------------------
  // The Negentropy Monitor and the charts.

  const well = () => ({ flex: '1 1 0', alignSelf: 'stretch', background: P.Desk.well, borderRadius: 4 });
  // (The app's text is drawn with macOS's font smoothing, which css/base.css turns off for the page
  // ("antialiased" text is about 30% lighter than the app's): these views turn it back on for themselves.)
  const fill = (style) => Object.assign({ width: '100%', height: '100%', overflow: 'visible', webkitFontSmoothing: smoothing }, style);
  const findLast = (a, f) => { for (let i = a.length - 1; i >= 0; i--) if (f(a[i])) return a[i]; return null; };

  // MonitorContent(position)
  P.x.MonitorContent = (position) => {
    const CP = P.CP;
    const ago = CP.yearsAgo(position);
    const now = CP.negentropy(ago);
    const soc = findLast(P.History.societies, (x) => x.ago >= ago);
    return H({ spacing: 12, style: fill({ padding: 10 }) },
      V({ align: 'leading', spacing: 2, style: { width: 118 } },
        T(now ? CP.phiText(now.phi) : '—', { size: 22, weight: 'bold', digits: true, color: P.Desk.green }),
        T('erg/s/g', { size: 10, color: P.Desk.text(0.6) }),
        T(now ? now.system : 'No structure yet', { size: 11, weight: 'medium', color: P.Desk.text(0.85), lineLimit: 2 }),
        // Human societies, per person, as they climb.
        // (There is never room for this line under the others in the monitor's 62 points, so SwiftUI always
        // draws it at its minimum scale, 0.8.)
        soc && T(`Society: ${CP.phiText(soc.phi)} · ${soc.name}`, { size: 9 * 0.8, color: P.Desk.cyan, lineLimit: 1 })),
      FillCanvas((ctx, w, h) => {
        // log10 Φm from -1 to 7, against the prologue so far.
        const y = (v) => h - ((log10(v) + 1) / 8) * h;
        for (let g = 0; g <= 6; g += 2) fillRect(ctx, 0, y(Math.pow(10, g)), w, 0.5, P.Desk.text(0.12));
        const pts = [];
        const n = 140;
        for (let k = 0; k <= n; k++) {
          const v = CP.negentropy(CP.yearsAgo((position * k) / n));
          if (!v) { pts.push(null); continue; }
          pts.push([(k / n) * w, y(v.phi)]);
        }
        strokePath(ctx, pts, P.Desk.green, 1.5);
      }, well()));
  };

  // ComputeTracker(year)
  P.x.ComputeTracker = (year) => {
    const CP = P.CP, chips = P.History.chips;
    const now = findLast(chips, (c) => c.year <= year);
    // The strip is Stage.trackerHeight (92) tall: 50 points for three lines that need 52, so SwiftUI shrinks
    // the number (the line with the most give) until the stack fits. Its lines: what's left after the others.
    const big = now ? CP.count(now.transistors) : '1';
    const chip = now ? now.chip : 'Single transistors, wired by hand';
    const chipSize = fitSize(chip, 10, 'medium', 138, 0.8);
    // (Measured against the app: when the chip's name fits, the number gives way, down to a 20-point line;
    // when the name is itself scaled down, the number stays 20 points and the stack overflows by a point each way.)
    const scaled = chipSize < 10;
    const room = scaled ? P.lineHeight(20) : 50 - 4 - 2 * P.lineHeight(10);
    let bigSize = P.lineHeight(20) <= room ? 20 : Math.max(14, (room + 0.45) / 1.19336);
    bigSize = Math.max(14, fitSize(big, bigSize, 'bold', 138, 0.01, { digits: true }));
    const chipLine = scaled ? Math.ceil(1.19336 * chipSize) : P.lineHeight(10);
    return H({ spacing: 12, style: fill({ padding: 10 }) },
      V({ align: 'leading', spacing: 2, style: { width: 138 } },
        T(big, { size: bigSize, weight: 'bold', digits: true, color: P.Desk.cyan, lineLimit: 1, style: { lineHeight: Math.min(P.lineHeight(20), room) + 'px' } }),
        T((now ? now.transistors : 1) === 1 ? 'transistor per part' : 'transistors on one chip', { size: 10, color: P.Desk.text(0.6) }),
        T(chip, { size: chipSize, weight: 'medium', color: P.Desk.text(0.85), lineLimit: 1, style: { lineHeight: chipLine + 'px' } })),
      FillCanvas((ctx, w, h) => {
        // Transistors on a plain (not log) scale that never changes, against 1958…2026.
        const top = Math.max(...chips.map((c) => c.transistors), -Infinity);
        const x = (v) => ((v - 1958) / (2026 - 1958)) * w;
        const y = (v) => h - 3 - Math.min(1, v / top) * (h - 8);
        for (const g of [0.25, 0.5, 0.75]) fillRect(ctx, 0, y(top * g), w, 0.5, P.Desk.text(0.12));
        const all = [[0, y(0)]], sofar = [[0, y(0)]];
        for (const c of chips) {
          const p = [x(c.year), y(c.transistors)];
          all.push(p);
          if (c.year <= year) sofar.push(p);
        }
        strokePath(ctx, all, P.Desk.text(0.2), 1);
        strokePath(ctx, sofar, P.Desk.cyan, 1.5);
        if (now) fillEllipse(ctx, x(now.year) - 3, y(now.transistors) - 3, 6, 6, P.Desk.cyan);
      }, well()));
  };

  // ChartContent(ago)
  P.x.ChartContent = (ago) => {
    const CP = P.CP;
    const points = P.History.population.map((p) => ({ ago: 2026 - p.year, value: p.people }));
    const lo = 4, hi = 10;
    /// The value at `a` years ago (log-interpolated), if the data reaches back that far.
    const value = (a) => {
      if (!points.length || !(a <= points[0].ago)) return null;
      for (let i = 0; i + 1 < points.length; i++) {
        const p0 = points[i], p1 = points[i + 1];
        if (a <= p0.ago && a >= p1.ago) {
          const f = (Math.log(p0.ago) - Math.log(Math.max(a, 1))) / Math.max(1e-9, Math.log(p0.ago) - Math.log(Math.max(p1.ago, 1)));
          return Math.exp(Math.log(p0.value) + (Math.log(p1.value) - Math.log(p0.value)) * Math.min(1, Math.max(0, f)));
        }
      }
      return points[points.length - 1].value;
    };
    const caption = (v) => {
      if (v === null) return 'Before Homo sapiens';
      if (ago > 12000) return `~${CP.group(CP.rounded(v / 1e4) * 1e4)} people (rough estimate)`;
      return v >= 1e9 ? CP.fixed(v / 1e9, 2) + ' billion people' : `${CP.group(CP.rounded(v / 1e6))} million people`;
    };
    const current = value(ago);
    return V({ align: 'leading', spacing: 4, style: fill({ padding: 10 }) },
      T(caption(current), { size: 11, weight: 'semibold', digits: true, color: P.Desk.text(0.9) }),
      FillCanvas((ctx, w, h) => {
        // x: log10(years ago) from 6 (a million) at the left to 0 at the right.
        const x = (a) => ((6 - log10(Math.max(1, Math.min(1e6, a)))) / 6) * w;
        const y = (v) => h - ((log10(v) - lo) / (hi - lo)) * h;
        for (let g = lo; g <= hi; g += 1) fillRect(ctx, 0, y(Math.pow(10, g)), w, 0.5, P.Desk.text(0.1));
        for (const [a, label] of [[1e5, '100,000'], [1e4, '10,000'], [1e3, '1,000'], [1e2, '100'], [1e1, '10 yr ago']]) {
          drawText(ctx, label, x(a), h - 6, 9, P.Desk.text(0.6));
        }
        // The whole curve faintly, then up to now brightly.
        strokePath(ctx, points.map((p) => [x(p.ago), y(p.value)]), P.Desk.text(0.15), 1);
        const sofar = points.filter((p) => p.ago >= ago).map((p) => [x(p.ago), y(p.value)]);
        if (current !== null && sofar.length) sofar.push([x(ago), y(current)]);
        const color = P.Desk.cyan;
        strokePath(ctx, sofar, color, 2);
        const nowX = x(ago);
        fillRect(ctx, nowX - 0.5, 0, 1, h, P.Desk.text(0.5));
        if (current !== null) fillEllipse(ctx, nowX - 3, y(current) - 3, 6, 6, color);
      }, well()));
  };

  // MammalPie(year)
  P.x.MammalPie = (year) => {
    const m = P.History.mammalBiomass(year);
    const total = Math.max(1e-12, m.hominids + m.livestock + m.wild);
    const f3 = P.CP.fixed(total, 3);
    return P.x.PieChart([
      ['Wild', m.wild / total, P.rgb(0.35, 0.8, 0.45)],
      ['Livestock', m.livestock / total, P.rgb(1, 0.6, 0.3)],
      ['Hominids', m.hominids / total, P.sys('cyan')],
    ], m.livestock === 0 && m.hominids / total < 0.001 ? `Every mammal is wild (${f3} Gt of carbon)`
      : m.livestock === 0 ? `No livestock yet: we only hunt (${f3} Gt C)`
      : `${f3} Gt of carbon in all`);
  };

  // UniverseContents(seconds)
  P.x.UniverseContents = (seconds) => {
    const c = P.History.cosmicBudget(seconds);
    const e = P.History.elements(seconds);
    const half = { flex: '1 1 0', minWidth: 0 };
    return H({ align: 'center', spacing: 8, style: fill({ padding: '8px 10px' }) },
      pie([
        ['Dark energy', c.darkEnergy, P.rgb(0.55, 0.4, 0.95)],
        ['Dark matter', c.darkMatter, P.white(0.45)],
        ['Atoms', c.matter, P.rgb(0.45, 0.65, 1)],
        ['Light', c.radiation, P.rgb(1, 0.85, 0.4)],
      ], 'All energy', true, half),
      div({ width: 1, alignSelf: 'stretch', background: P.Desk.text(0.1) }),
      pie([
        ['Hydrogen', e.hydrogen, P.rgb(0.45, 0.65, 1)],
        ['Helium', e.helium, P.rgb(1, 0.82, 0.35)],
        ['Heavier', e.heavier, P.rgb(0.95, 0.4, 0.35)],
      ].concat(e.neutrons > 0 ? [['Neutrons', e.neutrons, P.white(0.6)]] : []), 'Ordinary matter', true, half));
  };

  // ClimateContent(ago)
  P.x.ClimateContent = (ago) => {
    const CP = P.CP, Hi = P.History;
    const now = Hi.climate(ago);
    const co2 = P.Desk.co2, temp = P.Desk.temperature;
    const fade = (color, a) => color.replace(/,([\d.]+)\)$/, (_, x) => ',' + +(parseFloat(x) * a).toFixed(4) + ')');
    const d = now ? (now.co2 >= 1000 ? 100 : 5) : 1;
    return H({ spacing: 10, style: fill({ padding: 8 }) },
      V({ align: 'leading', spacing: 3, style: { flex: 'none' } },
        T('● CO₂ in the air', { size: 9, weight: 'semibold', color: fade(co2, 0.85), nowrap: true }),
        T(now ? `≈ ${CP.group(CP.rounded(now.co2 / d) * d)} ppm` : '—', { size: 13, weight: 'bold', digits: true, color: co2, nowrap: true }),
        T('● Temperature', { size: 9, weight: 'semibold', color: fade(temp, 0.85), nowrap: true }),
        T(now ? `≈ ${Math.trunc(CP.rounded(now.temp))} °C` : '—', { size: 13, weight: 'bold', digits: true, color: temp, nowrap: true }),
        T('today: 425 ppm · 15 °C', { size: 8.5, color: P.Desk.text(0.55), nowrap: true })),
      FillCanvas((ctx, w, h) => {
        const pts = Hi.climateTable;
        const lo = log10(1.0), hi = log10(5.4e8);
        const x = (a) => ((hi - log10(Math.max(1, a))) / (hi - lo)) * w;
        const line = (value, r0, r1, isLog, color) => {
          const y = (v) => {
            const t = isLog ? (log10(v) - log10(r0)) / (log10(r1) - log10(r0)) : (v - r0) / (r1 - r0);
            return h - 6 - t * (h - 12);
          };
          const all = pts.map((p) => [x(p.ago), y(value(p))]);
          const past = pts.filter((p) => p.ago >= ago).map((p) => [x(p.ago), y(value(p))]);
          if (now && past.length) {
            const v = value(now);
            past.push([x(ago), y(v)]);
            fillEllipse(ctx, x(ago) - 3, y(v) - 3, 6, 6, color);
          }
          strokePath(ctx, all, fade(color, 0.18), 1);
          strokePath(ctx, past, color, 1.8);
        };
        line((p) => p.co2, 150, 5000, true, co2);
        line((p) => p.temp, 6, 32, false, temp);
        for (const [a, label] of [[1e8, '100 M'], [1e6, '1 M'], [1e4, '10,000'], [1e2, '100 yr ago']]) {
          drawText(ctx, label, Math.min(x(a), w - 24), h - 1, 8.5, P.Desk.text(0.6), 'bottom');
        }
      }, well()));
  };

  const percent = (v) => (v >= 0.995 ? '100%' : v >= 0.095 ? `${Math.trunc(P.CP.rounded(v * 100))}%` : v >= 0.001 ? P.CP.fixed(v * 100, 1) + '%' : v > 0 ? '<0.1%' : '—');
  /// The PieChart's HStack itself (as wide as it is given, as tall as its contents).
  const pie = (slices, footer, compact, style) => {
    const d = compact ? 46 : 92, fs = compact ? 9 : 11;
    return H({ spacing: compact ? 7 : 14, style: Object.assign({ padding: compact ? 0 : '8px 14px' }, style) },
      P.Canvas(d, d, (ctx, w, h) => {
        const r = Math.min(w, h) / 2, cx = w / 2, cy = h / 2;
        let start = -90;
        for (const [, share, color] of slices) {
          if (!(share > 0.0005)) continue;
          const end = start + 360 * share;
          ctx.beginPath();
          ctx.moveTo(cx, cy);
          ctx.arc(cx, cy, r, (start * Math.PI) / 180, (end * Math.PI) / 180, false);
          ctx.closePath();
          ctx.fillStyle = color; ctx.fill();
          if (share < 0.999 && share > 0.01) { ctx.strokeStyle = 'rgba(0,0,0,0.5)'; ctx.lineWidth = 1; ctx.lineJoin = 'miter'; ctx.stroke(); }
          start = end;
        }
      }),
      V({ align: 'leading', spacing: compact ? 2 : 5, style: { flex: '1 1 0', minWidth: 0 } },
        compact && T(footer, { size: 9, weight: 'semibold', color: P.Desk.text(0.55), nowrap: true }),
        slices.slice().reverse().map((s) => {
          const pct = percent(s[1]);
          return H({ spacing: compact ? 4 : 6, style: { alignSelf: 'stretch' } },
            div({ width: compact ? 7 : 10, height: compact ? 7 : 10, borderRadius: 2, background: s[2], flex: 'none' }),
            T(s[0], { size: fs, color: P.Desk.text(0.85), nowrap: true, style: { flex: '0 1 auto', minWidth: 0 } }),
            Spacer(2),
            T(pct, { size: fs, weight: 'semibold', digits: true, color: P.Desk.text(), nowrap: true, style: { flex: 'none' } }));
        }),
        !compact && T(footer, { size: 9, digits: true, color: P.Desk.text(0.45), nowrap: true })));
  };

  // PieChart(slices: [[name, share, colour]], footer, compact = false)
  P.x.PieChart = (slices, footer, compact = false) =>
    div({ width: '100%', height: '100%', display: 'flex', alignItems: 'center', justifyContent: 'center', webkitFontSmoothing: smoothing },
      pie(slices.map((s) => (Array.isArray(s) ? s : [s[0], s[1], s[2]])), footer, compact, { flex: '1 1 0', minWidth: 0 }));

  // ImpactStreak(u, stage)
  P.x.ImpactStreak = (u, stage) => {
    const size = member(stage, 'size'), area = member(stage, 'area');
    const fly = smooth(u, 0, 0.22);
    const start = pt(area.x + area.width + 100, area.y - 80);
    const target = stage.p(0.45, 0.55);
    const pos = mixP(start, target, fly);
    const orange = P.sys('orange');
    const kids = [];
    if (fly < 1) {
      kids.push(P.Canvas(size.width, size.height, (ctx, w, h) => {
        const g = ctx.createLinearGradient(w, 0, 0, h);
        g.addColorStop(0, 'rgba(0,0,0,0)'); g.addColorStop(1, orange);
        ctx.beginPath(); ctx.moveTo(start.x, start.y); ctx.lineTo(pos.x, pos.y);
        ctx.strokeStyle = g; ctx.lineWidth = 6; ctx.lineCap = 'butt'; ctx.stroke();
      }, { position: 'absolute', left: 0, top: 0, filter: 'blur(2px)' }));
      kids.push(div({ position: 'absolute', left: pos.x - 18, top: pos.y - 18, width: 36, height: 36, borderRadius: '50%',
        background: `radial-gradient(circle 18px at center, ${P.white(1)}, ${orange}, ${P.sys('red', 0)})` }));
    }
    kids.push(div({ position: 'absolute', inset: 0, background: P.white(1, 0.8 * smooth(u, 0.2, 0.23) * (1 - smooth(u, 0.23, 0.45))) }));
    return div({ position: 'absolute', inset: 0, width: '100%', height: '100%', overflow: 'hidden', pointerEvents: 'none' }, ...kids);
  };

  // ElementBar(name, share, color, label = nil)
  P.x.ElementBar = (name, share, color, label) =>
    H({ spacing: 8, style: { alignSelf: 'stretch', width: '100%', webkitFontSmoothing: smoothing } },
      T(name, { size: 11, color: P.Desk.text(0.8), nowrap: true, style: { width: 64, flex: 'none' } }),
      div({ flex: '1 1 0', height: 8, minWidth: 0 }, div({ width: `max(3px, ${share * 100}%)`, height: 8, borderRadius: 4, background: color })),
      T(label != null ? label : `${Math.trunc(share * 100)}%`, { size: 10, digits: true, color: P.Desk.text(0.6), align: 'trailing', nowrap: true, style: { width: 34, flex: 'none' } }));

  /// The table's cells in reading order (row, column), 90 of them in this simplified layout.
  const cells = (() => {
    const out = [[0, 0], [0, 17]];
    for (let r = 1; r <= 2; r++) { out.push([r, 0], [r, 1]); for (let c = 12; c <= 17; c++) out.push([r, c]); }
    for (let r = 3; r <= 6; r++) for (let c = 0; c <= 17; c++) out.push([r, c]);
    return out;
  })();
  const roundedRect = (ctx, x, y, w, h, r) => {
    ctx.beginPath();
    ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r); ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  };

  // PeriodicTable(lit)
  P.x.PeriodicTable = (lit) => FillCanvas((ctx, width, height) => {
    const w = width / 18, h = height / 7;
    cells.forEach((c, i) => {
      ctx.fillStyle = i >= lit ? P.Desk.text(0.08) : i < 2 ? P.rgb(0.95, 0.7, 0.3) : P.rgb(0.4, 0.7, 1, 0.85);
      roundedRect(ctx, c[1] * w + 1, c[0] * h + 1, w - 2, h - 2, 2);
      ctx.fill();
    });
  }, { width: '100%', height: '100%' });
  P.x.PeriodicTable.cells = cells;

  // GalaxyDrawing(rotation, dwarf = false)
  P.x.GalaxyDrawing = (rotation, dwarf = false) => FillCanvas((ctx, width, height) => {
    const cx = width / 2, cy = height / 2;
    const R = Math.min(width, height * 1.6) * 0.45;
    const dot = (x, y, d, color) => { ctx.fillStyle = color; ctx.beginPath(); ctx.arc(x, y, d / 2, 0, 2 * Math.PI); ctx.fill(); };
    if (dwarf) {
      const seed = Math.trunc(rotation) * 97 + 1000;
      const tilt = rnd(seed, 60) * Math.PI, squash = 0.45 + 0.4 * rnd(seed, 61);
      for (let i = 0; i < 230; i++) {
        // Denser toward the middle.
        const r = R * 0.55 * Math.pow(rnd(seed + i, 62), 1.6), a = rnd(seed + i, 63) * 2 * Math.PI;
        const x = r * Math.cos(a), y = r * Math.sin(a) * squash;
        const d = 1 + 1.4 * rnd(seed + i, 64);
        const o = 0.3 + 0.6 * rnd(seed + i, 66);
        dot(cx + x * Math.cos(tilt) - y * Math.sin(tilt), cy + x * Math.sin(tilt) + y * Math.cos(tilt), d,
          rnd(seed + i, 65) > 0.6 ? P.rgb(1, 0.85, 0.7, o) : P.white(1, o));
      }
      return;
    }
    const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, R * 0.25);
    g.addColorStop(0, P.rgb(1, 0.95, 0.8)); g.addColorStop(1, P.rgb(1, 0.8, 0.5, 0));
    fillEllipse(ctx, cx - R * 0.25, cy - R * 0.15, R * 0.5, R * 0.3, g);
    const n = 520;
    for (let i = 0; i < n; i++) {
      const s = i / n;
      const arm = (i % 2) * Math.PI;
      const a = rotation + arm + s * 4.2 + (rnd(i, 50) - 0.5) * 0.5;
      const r = R * (0.1 + 0.9 * s) * (0.9 + 0.2 * rnd(i, 51));
      const d = 1 + 1.5 * rnd(i, 52);
      const blue = rnd(i, 53) > 0.5;
      const o = 0.25 + 0.65 * (1 - s);
      dot(cx + r * Math.cos(a), cy + r * Math.sin(a) * 0.55, d, blue ? P.rgb(0.7, 0.8, 1, o) : P.white(1, o));
    }
  }, { width: '100%', height: '100%' });
})();
