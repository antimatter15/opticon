// The desktop at a moment: a port of CosmicPrologue.swift's `Stage`, `Win`, `Note`, `SceneFrame`, `enum Scenes`
// (frame, scene, setup, backdrop, firstSecond, diorama, addArtifact, earth, today…), and of the views that draw
// it: CosmicScene (P.sceneView), SceneLayer, BigBangDot, FogLayer, FakeMenuBar, FakeCursor, NoteBanner,
// DesktopWindow and WindowContentView (P.winContentView). The early universe's scene builders
// (P.Scenes.bigBang, hadrons, nucleosynthesis, … sun) and the notes/monitor/chart panels live in early.js.
//
// SHAPES (everything keeps its Swift name and defaults)
//   point {x, y} · size {width, height} · rect {x, y, width, height} (those made here also answer
//   .minX .midX .maxX .minY .midY .maxY; make one with P.Rect(x, y, w, h)) · colours are CSS strings.
//   P.Stage(size)            size as [w, h] or {width, height}: the screen's. Members (plain values unless noted):
//                            size {width, height} (the desk's own: the screen's over `scale`), screen, scale, mode
//                            ('wide' | 'tablet' | 'short' | 'narrow'), compact, area, monitor, world, map, big, weather
//                            (null where there's no room for it), gadget, climate, lowerGadget, population, mammals,
//                            compute (rects), popup, center (points), panels({population, mammals, compute}) ->
//                            {monitor, notes, population, mammals, compute} (rects, or null for what has no room),
//                            notes(charts, tracker = false) -> rect, p(x, y) -> point, fit([w, h], rect = area) -> scale.
//                            Statics: P.Stage.notesWidth 340, .chartHeight 128, .trackerHeight 92, .mode(w, h),
//                            .scaleFor(w, h), .hud(w), .searchHidden(w, h), .chrome(w, h).
//   P.Win({id, title, center, size, content, opacity = 1, scale = 1, glow = null, dashed = false,
//          paper = false, topmost = false, bare = false})      (center/size may also be given as [x, y] / [w, h])
//   P.Note({title, body, symbol, shown})
//   P.SceneFrame()           {black: 1, plasma: 0, cmb: 0, stars: 0, today: 0, windows: [], bang: null, bios: null,
//                            fog: 0, photons: null, bubbles: [] of [point, radius], bubbleFog: 0,
//                            rings: [] of [point, radius, alpha], flash: 0, menu: 1, app: 'Universe', cursor: null,
//                            cursorPicture: null (a cut-out drawn for the cursor), waitCursor: false, note: null, gradient: null (array of colours), gradientAlpha: 1,
//                            wallpaper: null, wallpaperBefore: null, wallpaperMix: 1, front: Set of window ids,
//                            emblem: null, frost: 0, redFlash: 0, impact: null, shade: null, saver: null, wifi: null}
//   a window's content       {case: 'particle', args: ['q', colour]}: WinContent's case name and its values in order.
//                            {case: 'artifact', args: [artifact, t, previousOrNull]}, {case: 'chart', args: ['population', ago]},
//                            {case: 'sun'} (args may be left out when there are none).
//   P.Scenes.<name>(…)       Swift's `Scenes.<name>` with positional arguments: frame(i, u, p, s), scene, setup(f, i, u, p, s),
//                            backdrop, firstSecond(u, s), diorama(i, p, s), addArtifact(f, i, k, lu, s), earth(i, u, p, s),
//                            today(s), hasClimate(i), section(i), carriesOn(i), carriedPlace(s), wallpapers, oneDesk, carriedFrom.
//   P.winContentView(win, stage) -> Node      WindowContentView
//   P.desktopWindow(win, stage) -> Node|null  DesktopWindow, placed at win.center (null when fully transparent)
//   P.sceneLayer(frame, stage, clock, sun, opacity = 1) -> Node
//   P.sceneView(position, width, height) -> Node   CosmicScene
//   P.CP.deskWindows(p, [w, h]) -> [{id, rect, opacity}]
(function () {
  const P = window.P;
  const smooth = P.smooth;
  const CP = () => P.CP;
  const D = () => P.data;

  // ---- geometry
  class Rect {
    constructor(x, y, width, height) { this.x = x; this.y = y; this.width = width; this.height = height; }
    get minX() { return this.x; } get minY() { return this.y; }
    get maxX() { return this.x + this.width; } get maxY() { return this.y + this.height; }
    get midX() { return this.x + this.width / 2; } get midY() { return this.y + this.height / 2; }
    get size() { return { width: this.width, height: this.height }; }
    get origin() { return { x: this.x, y: this.y }; }
  }
  const R = (P.Rect = (x, y, w, h) => new Rect(x, y, w, h));
  const pt = (x, y) => ({ x, y });
  const sz = (v) => (Array.isArray(v) ? { width: v[0], height: v[1] } : { width: v.width, height: v.height });
  const mixP = (a, b, t) => pt(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
  const mix = (a, b, t) => a + (b - a) * t;
  /// The area two rects share (null when they don't meet), as CGRect.intersection's width x height.
  const overlap = (a, b) => {
    const w = Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x), h = Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y);
    return w < 0 || h < 0 ? null : w * h;
  };
  const contains = (r, p) => p.x >= r.x && p.x < r.x + r.width && p.y >= r.y && p.y < r.y + r.height;
  /// A colour (a CSS rgba() string, or [r, g, b, a]) with its opacity multiplied.
  const alpha = (c, a) => {
    if (Array.isArray(c)) return P.arr(c, a);
    const m = /^rgba?\(([^)]+)\)$/.exec(c);
    if (!m) return c;
    const v = m[1].split(',').map(parseFloat);
    return `rgba(${v[0]},${v[1]},${v[2]},${+((v[3] === undefined ? 1 : v[3]) * a).toFixed(4)})`;
  };
  const css = (c) => (Array.isArray(c) ? P.arr(c) : c);

  // ---- the types
  // The desk is laid out one of four ways, by the room there is (in the desk's own points: see Stage.scaleFor):
  //   wide    a laptop's screen and bigger: the desk on the left, a column of the monitor, notepad and charts on the right
  //   tablet  a tablet held upright: the globe, the monitor and the notepad in a band along the top, the desk's
  //           windows below it, the charts along the bottom (under the windows)
  //   short   a phone on its side, a small browser window: the desk on the left, the notepad on the right
  //   narrow  a phone held upright: the notepad at the top, the globe below it, and the desk's windows over them
  //           from the bottom up (so what's left showing of the notepad is its top: the headline)
  // Only `wide` is something the app has. In the others what there's no room for isn't on the desk at all (the
  // monitor and the charts on a phone): it would be under everything else anyway.
  const Stage = (P.Stage = (size, o) => {
    const screen = sz(size);
    const k = o && o.scale ? o.scale : Stage.scaleFor(screen.width, screen.height);
    size = k === 1 ? screen : { width: screen.width / k, height: screen.height / k };
    const W = size.width, H = size.height;
    const mode = Stage.mode(W, H), compact = mode !== 'wide';
    // (The band along the bottom that's the timeline's and the search bar's: theirs in the screen's points, whatever the desk's scale.)
    const chrome = Stage.chrome(screen.width, screen.height) / k;
    const CH = Stage.chartHeight, TH = Stage.trackerHeight, MH = 104;
    let nw = Stage.notesWidth, area, column, world, map, big, weather, popup, monitor, minNotes = 160, gadget = null, lowerGadget = null;
    // Where the charts go: in the column under the notepad (null), or given places of their own.
    let chartPlaces = null;
    if (mode === 'wide') {
      area = R(40, 56, Math.max(200, W - 80 - nw - 24), Math.max(100, H - 56 - chrome));
      column = { x: W - nw - 28, top: 50, bottom: area.maxY };
      monitor = R(column.x, column.top, nw, MH);
      world = R(area.minX, area.minY + 4, area.width * 0.64, area.height * 0.94);
      map = R(area.minX + area.width * 0.67, area.minY + 4, area.width * 0.33, area.height * 0.44);
      gadget = R(area.minX + area.width * 0.67, map.maxY + 14, area.width * 0.33, area.height * 0.26);
      lowerGadget = R(gadget.minX, gadget.maxY + 12, gadget.width, Math.min(gadget.height, area.maxY - gadget.maxY - 12));
      big = R(area.minX + area.width * 0.1, area.minY, area.width * 0.8, area.height);
      weather = R(map.minX, map.maxY + 14, map.width, area.maxY - map.maxY - 14);
      popup = pt(area.midX, area.minY + area.height * 0.44);
    } else if (mode === 'tablet') {
      const m = 12, top = 34, bottom = H - chrome;
      nw = Math.min(nw, Math.floor((W - 3 * m) / 2));
      const band = Math.round(P.clamp((bottom - top) * 0.36, MH + 10 + 180, 350));
      column = { x: W - m - nw, top, bottom: top + band };
      monitor = R(column.x, top, nw, MH);
      map = R(m, top, column.x - 2 * m, band);
      area = R(m, top + band + m, W - 2 * m, Math.max(100, bottom - top - band - m));
      world = area; big = area;
      weather = R(area.minX, area.minY, Math.min(360, area.width * 0.5), area.height);
      popup = pt(area.midX, area.minY + area.height * 0.44);
      chartPlaces = { population: R(m, area.maxY - CH, nw, CH), mammals: R(W - m - nw, area.maxY - CH, nw, CH), compute: R(m, area.maxY - CH - 10 - TH, nw, TH) };
    } else if (mode === 'short') {
      const m = 10, top = 34, bottom = Math.max(top + 100, H - chrome);
      nw = Math.round(P.clamp(W * 0.42, 260, nw));
      column = { x: W - m - nw, top, bottom };
      minNotes = 180;
      // (The monitor only where the notepad still has room under it.)
      monitor = bottom - top >= MH + 10 + minNotes ? R(column.x, top, nw, MH) : null;
      area = R(m, top, Math.max(160, column.x - 2 * m), bottom - top);
      world = area; big = area;
      const mw = Math.min(area.width * 0.5, area.height);
      map = R(area.maxX - mw, area.minY, mw, Math.min(area.height, mw * 1.25));
      weather = R(area.minX, area.minY, area.width - mw - m, area.height);
      popup = pt(area.midX, area.midY);
    } else {
      const m = 8, top = 34, bottom = Math.max(top + 240, H - chrome);
      // (The notepad as wide as the globe and the windows under it, so the three line up.)
      nw = Math.min(440, W - 2 * m);
      const room = bottom - top, pad = Math.round(P.clamp(room * 0.4, 170, 290));
      column = { x: (W - nw) / 2, top, bottom: top + pad };
      monitor = null;
      area = R(m, top, W - 2 * m, room);
      world = R(m, top + pad + m, W - 2 * m, room - pad - m);
      map = world; big = world; weather = null;
      popup = pt(world.midX, world.midY);
      chartPlaces = {};
    }
    const p = (x, y) => pt(area.minX + x * area.width, area.minY + y * area.height);
    /// Where the monitor, the notepad and the charts go: {monitor, notes, population, mammals, compute}, each a rect, or
    /// null for one that isn't wanted or has no room. `want`: {population, mammals, compute}. In the column the
    /// charts are stacked from the bottom up (mammals, population, the tracker), and kept while the notepad over
    /// them still has `minNotes`: the tracker first, then the population, then the mammals.
    const panels = (want = {}) => {
      const out = { monitor, notes: null, population: null, mammals: null, compute: null };
      const top = monitor ? monitor.maxY + 10 : column.top;
      let bottom = column.bottom;
      const height = { population: CH, mammals: CH, compute: TH };
      if (chartPlaces) {
        for (const name of ['population', 'mammals', 'compute']) if (want[name] && chartPlaces[name]) out[name] = chartPlaces[name];
      } else {
        const kept = [];
        let used = 0;
        for (const name of ['compute', 'population', 'mammals']) {
          if (!want[name]) continue;
          if (bottom - top - used - height[name] - 10 >= minNotes) { kept.push(name); used += height[name] + 10; }
        }
        for (const name of ['mammals', 'population', 'compute']) {
          if (!kept.includes(name)) continue;
          out[name] = R(column.x, bottom - height[name], nw, height[name]);
          bottom -= height[name] + 10;
        }
      }
      out.notes = R(column.x, top, nw, Math.max(minNotes, bottom - top));
      return out;
    };
    const all = panels({ population: true, mammals: true, compute: true });
    return {
      size, screen, scale: k, mode, compact, chrome, key: `${W}x${H}@${k}`,
      area, monitor: monitor || R(column.x, column.top, nw, MH), world, map, gadget: gadget || map, climate: gadget || map, lowerGadget: lowerGadget || map, big, weather,
      population: all.population, mammals: all.mammals, compute: all.compute,
      popup, center: p(0.5, 0.5), p, panels,
      notes: (charts, tracker = false) => panels({ population: charts >= 2, mammals: charts >= 1, compute: tracker }).notes,
      /// The biggest a window of `size` ([w, h]) can be drawn in `rect`, no bigger than it is: its scale.
      fit: (size, rect = area) => Math.min(rect.width / size[0], rect.height / size[1], 1),
    };
  });
  Stage.notesWidth = 340; Stage.chartHeight = 128; Stage.trackerHeight = 92; Stage.compactBelow = 1000;
  /// The page's own furniture, which the desk keeps clear of (js/timeline.js draws it, and asks here for its sizes):
  /// the timeline along the bottom (as tall on every screen: on a phone held upright too, the date, the chapter's
  /// name and the link are one row), and the search bar over it, which a small screen doesn't have.
  Stage.hud = () => 74;
  Stage.searchHidden = (w, h) => w < 600 || h < 560;
  Stage.chrome = (w, h) => (Stage.searchHidden(w, h) ? Stage.hud(w) + 10 : 170);
  /// How much bigger than life the desk is drawn. It's a screen about the size of a laptop's (as the recordings
  /// it stands in for are pictures of one), so on a bigger screen it's shown bigger, as a recording would be,
  /// not as a few small windows far apart: no more than 960 points tall, nor less than 1536 wide once it's scaled.
  Stage.scaleFor = (w, h) => { const k = Math.min(h / 960, w / 1536); return k >= 1.05 ? k : 1; };
  Stage.mode = (w, h) => (w < 600 ? 'narrow' : h < 560 ? 'short' : w < Stage.compactBelow ? (h >= 800 ? 'tablet' : 'short') : 'wide');

  const Win = (P.Win = (w) => {
    const out = Object.assign({ id: '', title: '', center: pt(0, 0), size: { width: 0, height: 0 }, content: { case: 'darkMatter', args: [] },
      opacity: 1, scale: 1, glow: null, dashed: false, paper: false, topmost: false, bare: false }, w);
    if (Array.isArray(out.center)) out.center = pt(out.center[0], out.center[1]);
    if (Array.isArray(out.size)) out.size = sz(out.size);
    return out;
  });
  const onTop = (w) => !!(w.paper || w.topmost);
  const Note = (P.Note = (n) => Object.assign({ title: '', body: '', symbol: '', shown: 0 }, n));
  const SceneFrame = (P.SceneFrame = () => ({
    black: 1, plasma: 0, cmb: 0, stars: 0, today: 0, windows: [], bang: null, bios: null, fog: 0, photons: null, bubbles: [], bubbleFog: 0,
    rings: [], flash: 0, menu: 1, app: 'Universe', cursor: null, cursorPicture: null, waitCursor: false, note: null, gradient: null, gradientAlpha: 1,
    wallpaper: null, wallpaperBefore: null, wallpaperMix: 1, front: new Set(), emblem: null, frost: 0, redFlash: 0, impact: null,
    shade: null,  // a notice that takes over the whole display: {shown: 0…1, title, message, button}
    saver: null,  // the screen saver, over the whole display but the notepad: {shown: 0…1, u: how far through its event the history is}
    wifi: null,   // the menu bar's Wi-Fi menu: {open: 0…1, hover: 0…1 (the pointer is on the list)}
  }));
  const C = (name, ...args) => ({ case: name, args });

  // ---- small things from other files (private copies; the owner's is used when it's there)
  const carriedApp = 'latex-carried';
  const weatherSize = () => sz(P.x.weatherSize || [360, 440]);
  const setupLower = () => (P.Setup && P.Setup.chapters ? P.Setup.chapters[0] : 1), setupUpper = () => (P.Setup && P.Setup.chapters ? P.Setup.chapters[1] : 7);
  const inSetup = (i) => i >= setupLower() && i <= setupUpper();
  const Diorama = {
    hasMap: (i) => (P.Diorama && P.Diorama.hasMap ? P.Diorama.hasMap(i) : i >= 9),
    geologic: (i) => (P.Diorama && P.Diorama.geologic ? P.Diorama.geologic(i) : i <= 13),
    gadget: (i) => { const g = P.Diorama && P.Diorama.gadget ? P.Diorama.gadget(i) : null; return g === undefined ? null : g; },
  };
  const confirmButton = pt(-0.16, 0.036);  // FriendRequest's Confirm, from the window's middle, as shares of its size
  const sunRadio = pt(-0.196, -0.068), clickAt = 0.5;                                          // HeliocentricSettings
  const swipe = (t) => 0.28 * smooth(t, 0.36, 0.5) + 0.72 * smooth(t, 0.5, 0.6);                 // DatingCard.swipe
  const plagueTitles = ['INFECTED: Messina', 'You are a WINNER!!', 'INFECTED: Florence', 'Hot singles?', 'Humours Alert', 'INFECTED: Paris',
    'Doctors HATE him', 'INFECTED: London', 'Speed up your PC', 'INFECTED: Bergen', 'Final notice', 'INFECTED: Moscow'];
  const plagueAll = () => (P.x.PlagueMini && P.x.PlagueMini.all) || plagueTitles.map((title) => ({ title }));
  const meta = {
    plagueMini: (args) => { const all = plagueAll(), p = all[args[0] % all.length]; return { app: 'scareware-' + args[0], title: p.title !== undefined ? p.title : p[0], size: [290, 78] }; },
    xtinctionDM: () => ({ app: 'xtinction-dm', title: 'Asteroid (@10km_rock) — Xtinction', size: [400, 430] }),
    xtinction: () => ({ app: 'xtinction', title: 'Xtinction — the everything app', size: [640, 720] }),
  };
  /// An artifact the scene makes on the fly, with the computed properties the data file gives the others.
  const artifact = (name, args) => {
    const m = (P.artifactMeta && P.artifactMeta[name] ? P.artifactMeta[name] : meta[name])(args);
    const size = Array.isArray(m.size) ? m.size : [m.size.width, m.size.height];
    return Object.assign({ case: name, args, searchText: [] }, m, { size });
  };
  const table = (c) => D().artifacts[c] || {};
  const notification = (i, k) => { const n = (D().notifications[i] || {})[k]; return n || null; };
  /// EarlyDialog.size and EarlyDialog(note:…).
  const dialogSize = (d) => {
    if (d.size) return sz(d.size);
    if (d.photo) return { width: 600, height: 272 };
    if (!d.message) return { width: 400, height: 118 };
    const none = !d.progress || d.progress === 'none' || d.progress.case === 'none';
    if (none && [...d.message].length < 100) return { width: 420, height: 140 };
    return { width: 420, height: 168 };
  };
  const noteDialog = (app, symbol, tint, text) => {
    if (P.x.EarlyDialog && P.x.EarlyDialog.note) return P.x.EarlyDialog.note(app, symbol, tint, text);
    const dot = text.indexOf('. ');
    let title = text, message = '';
    if (dot >= 0 && [...text.slice(0, dot)].length > 8) { title = text.slice(0, dot + 2).trim(); message = text.slice(dot + 2); }
    return { app, symbol, tint, title, message, buttons: ['OK'], progress: 'none', photo: null, at: 0.12, details: [] };
  };
  const dialogTable = () => (P.x.EarlyDialog && P.x.EarlyDialog.table) || {
    15: { 13: { app: 'Farming', symbol: 'thermometer', tint: P.sys('blue'), title: 'Temperature',
      message: 'Earth needs to warm up before you can farm it.', buttons: ['Keep foraging'], progress: 'none', photo: null, at: 0.12, details: [], shade: true } },
  };

  // ---- Scenes
  const Scenes = (P.Scenes = P.Scenes || {});
  /// One of the early universe's builders (early.js); an empty frame if it isn't there.
  const theirs = (name, ...args) => (typeof Scenes[name] === 'function' ? Scenes[name](...args) : SceneFrame());

  Scenes.frame = (i, u, p, s) => {
    const chapter = CP().chapters[i];
    const f = Scenes.scene(i, u, p, s);
    if (i < CP().firstEarthChapter && !inSetup(i) && f.note) {
      const n = f.note;
      const d = noteDialog(n.title, n.symbol, noteColors(n.title)[0], n.body);
      const size = dialogSize(d);
      f.windows.push(Win({ id: 'note-' + n.title, title: d.app, center: s.popup, size, content: C('dialog', d, 1),
        opacity: n.shown, scale: s.fit([size.width, size.height]) * (0.94 + 0.06 * n.shown), topmost: true }));
      f.note = null;
    }
    if (!(i > 0 && chapter.events.length)) return f;
    const { index: k, u: lu } = CP().event(i, p);
    const mammals = i >= 13 && i <= CP().lastHistoryChapter;
    const compute = chapter.title === CP().computerAge;
    const places = s.panels({ population: chapter.charts, mammals, compute });
    const r = places.notes;
    const NC = P.x.NotesContent;
    const fit = (e) => (NC && typeof NC.height === 'function' ? Math.min(r.height, NC.height(i, e, r.width) + 22) : r.height);
    const h = k === 0 ? fit(0) : fit(k - 1) + (fit(k) - fit(k - 1)) * smooth(lu, 0, 0.12);
    r.height = h;
    f.windows.push(Win({ id: 'notes', title: 'Notes', center: pt(r.midX, r.midY), size: r.size, content: C('notes', i, k, lu), paper: true }));
    // An event in which nothing happens for so long that the screen saver comes on (`screenSaver` as its effect in the
    // data): the desk is seen as the event arrives and again as it ends, and the saver runs over it in between, under
    // the notepad, which goes on saying what the event is.
    if ((chapter.events[k].effect || {}).case === 'screenSaver') f.saver = { shown: smooth(lu, 0.14, 0.22) * (1 - smooth(lu, 0.88, 0.96)), u: lu };
    const d = (dialogTable()[i] || {})[k];
    if (d && d.shade) {
      // Over the whole display for the first half of the event, then it lifts and the event's own window is seen.
      const at = d.at === undefined ? 0.12 : d.at;
      f.shade = { shown: smooth(lu, at, at + 0.08) * (1 - smooth(lu, 0.5, 0.6)), title: d.title, message: d.message, button: d.buttons[0] || null };
    } else if (d) {
      const at = d.at === undefined ? 0.12 : d.at;
      const open = smooth(lu, at, at + 0.08) * (1 - smooth(lu, 0.9, 0.98));
      const size = dialogSize(d);
      f.windows.push(Win({ id: `dialog-${i}-${k}`, title: d.app, center: s.popup, size, content: C('dialog', d, lu),
        opacity: open, scale: s.fit([size.width, size.height]) * (0.94 + 0.06 * open), topmost: true }));
    }
    // (One the stage has no room for isn't on the desk.)
    const panel = (id, title, r, content) => { if (r) f.windows.push(Win({ id, title, center: pt(r.midX, r.midY), size: r.size, content, topmost: true })); };
    panel('monitor', 'Negentropy Monitor', places.monitor, C('monitor', p));
    const ago = CP().yearsAgo(p);
    panel('population', 'World Population', places.population, C('chart', 'population', ago));
    panel('compute', 'Moore Progress', places.compute, C('chart', 'compute', ago));
    panel('mammals', 'Mammals by Weight', places.mammals, C('chart', 'mammals', ago));
    return f;
  };

  Scenes.scene = (i, u, p, s) => {
    const f = Scenes.backdrop(i, u, p, s);
    if (inSetup(i)) Scenes.setup(f, i, u, p, s);
    return f;
  };

  Scenes.setup = (f, i, u, p, s) => {
    f.windows = [];
    f.rings = [];
    f.note = null;
    f.waitCursor = false;
    f.app = 'Setup Assistant';
    const { index: k, u: lu } = CP().event(i, p);
    const size = sz((P.Setup && P.Setup.size) || [660, 480]);
    let c = pt(s.size.width / 2, s.size.height / 2);
    const tall = (2 * Math.min(c.y - s.area.minY, s.area.maxY - c.y)) / size.height;
    let scale = Math.min(1, (2 * (s.area.maxX - 8 - c.x)) / size.width, tall);
    // On a screen too narrow to hold the wizard in its middle, beside the notepad (the app's never is), it's in
    // the middle of the desk's own room instead, as big as fits there.
    if (s.compact) { c = pt(s.world.midX, s.world.midY); scale = s.fit([size.width, size.height], s.world); }
    else if (scale < 0.9) { c = pt(s.area.midX, s.area.midY); scale = Math.min(1, (s.area.width - 16) / size.width, s.area.height / size.height); }
    const first = i === setupLower(), last = i === setupUpper();
    const open = (first ? smooth(u, 0, 0.04) : 1) * (last ? 1 - smooth(u, 0.975, 1) : 1);
    f.windows.push(Win({ id: 'setup', title: 'Setup Assistant', center: c, size, content: C('setup', i, k, lu),
      opacity: open, scale: scale * (0.96 + 0.04 * open), topmost: true, bare: true }));
    // (From the earliest galaxies seen, the last event of the chapter the first stars are in.)
    if (i > 4 || (i === 4 && k >= 2)) {
      f.wallpaper = 'wall-jwst';
      f.gradientAlpha = i === 4 ? smooth(lu, 0.5, 0.8) : 1;
    }
    const n = notification(i, k);
    if (n) f.note = Note({ title: n[0], body: n[2], symbol: n[1], shown: smooth(lu, 0.08, 0.2) * (1 - smooth(lu, 0.85, 0.97)) });
    if (P.Setup && P.Setup.at && P.Setup.cursor) {
      const page = P.Setup.at(i, k, lu);
      let at = P.Setup.cursor(page.index, page.t);
      if (Array.isArray(at)) at = pt(at[0], at[1]);
      f.cursor = pt(c.x + (at.x - size.width / 2) * scale, c.y + (at.y - size.height / 2) * scale);
    }
  };

  // A chapter whose scene is several, one after another: the event (and how far into it) each one starts at.
  const PARTS = { firstLight: [['darkAges', 0, 0], ['firstStars', 1, 0], ['reionization', 2, 0]] };
  /// The scenes of chapter `i` in turn, as [{scene, start, length}] in positions; null if it has just the one.
  Scenes.parts = (i) => {
    const chapter = CP().chapters[i], list = PARTS[chapter.scene.case];
    if (!list) return null;
    const end = CP().starts[i] + chapter.length;
    return list.map(([scene, from, lu], n) => {
      const start = CP().position(i, from, lu), next = n + 1 < list.length ? CP().position(i, list[n + 1][1], list[n + 1][2]) : end;
      return { scene, start, length: next - start };
    });
  };
  /// The one playing at position `p`, and how far through it: {scene, u, index, start, length}.
  Scenes.partAt = (i, p) => {
    const parts = Scenes.parts(i);
    let n = 0;
    for (let k = 1; k < parts.length; k++) if (p >= parts[k].start) n = k;
    return Object.assign({ index: n, u: Math.min(1, Math.max(0, (p - parts[n].start) / parts[n].length)) }, parts[n]);
  };

  Scenes.backdrop = (i, u, p, s) => {
    switch (CP().chapters[i].scene.case) {
      case 'bigBang': return theirs('bigBang', u, s);
      case 'firstSecond': return Scenes.firstSecond(u, s);
      case 'nucleosynthesis': return theirs('nucleosynthesis', u, s);
      case 'recombination': return theirs('recombination', u, s);
      case 'darkAges': return theirs('darkAges', u, s);
      case 'firstStars': return theirs('firstStars', u, s);
      case 'reionization': return theirs('reionization', u, s);
      case 'firstLight': { const part = Scenes.partAt(i, p); return theirs(part.scene, part.u, s); }
      case 'milkyWay': return theirs('milkyWay', u, s);
      case 'recycling': return theirs('recycling', u, s);
      case 'sun': return theirs('sun', u, s);
      case 'earth': return Scenes.earth(i, u, p, s);
      case 'events': return Scenes.diorama(i, p, s);
      default: return Scenes.today(s);
    }
  };

  // 1. The forces split apart, space inflates, matter and antimatter annihilate, and quarks bind.
  Scenes.firstSecond = (u, s) => {
    const forcesEnd = 0.2, inflationEnd = 0.4, antimatterEnd = 0.6;
    if (u >= antimatterEnd) return theirs('hadrons', (u - antimatterEnd) / (1 - antimatterEnd), s);
    const f = SceneFrame();
    f.plasma = 0.7 + 0.3 * smooth(u, 0.2, 0.4);
    const unified = 1 - smooth(u, 0.03, 0.1);
    f.windows.push(Win({ id: 'unified', title: 'Unified force', center: s.center, size: { width: 190, height: 110 },
      content: C('symbol', '1', 'one force, for now', P.white(1)), opacity: unified, scale: 1 + 0.2 * (1 - unified) }));
    const forces = [['Gravity', 'G', P.rgb(0.7, 0.7, 1)], ['Strong force', 'S', P.sys('red')], ['Weak force', 'W', P.sys('green')], ['Electromagnetism', 'EM', P.sys('yellow')]];
    const split = smooth(u, 0.04, 0.17);
    const inflate = smooth(u, forcesEnd + 0.02, inflationEnd - 0.02);
    forces.forEach((force, k) => {
      const a = (k * Math.PI) / 2 + Math.PI / 4;
      const d = 180 * split;
      f.windows.push(Win({ id: 'force' + k, title: force[0], center: pt(s.center.x + d * Math.cos(a), s.center.y + d * Math.sin(a) * 0.7),
        size: { width: 150, height: 92 }, content: C('symbol', force[1], null, force[2]),
        opacity: split * (1 - smooth(inflate, 0.45, 0.85)), scale: 1 + 2.4 * inflate * inflate }));
    });
    if (u >= inflationEnd) {
      const lu = (u - inflationEnd) / (antimatterEnd - inflationEnd);
      for (let k = 0; k < 6; k++) {
        const row = Math.floor(k / 3), col = k % 3;
        const c = s.p(0.25 + 0.25 * col, 0.3 + 0.4 * row);
        const meet = smooth(lu, 0.05 + 0.08 * k, 0.35 + 0.08 * k);
        const gone = k === 4 ? 0 : smooth(meet, 0.9, 1);
        f.windows.push(Win({ id: 'm' + k, title: 'matter', center: pt(c.x - 90 * (1 - meet), c.y), size: { width: 96, height: 62 },
          content: C('particle', 'q', P.sys('orange')), opacity: 1 - gone }));
        if (k !== 4) {
          f.windows.push(Win({ id: 'a' + k, title: 'antimatter', center: pt(c.x + 90 * (1 - meet), c.y), size: { width: 96, height: 62 },
            content: C('particle', 'q̄', P.sys('purple')), opacity: 1 - gone }));
        }
        if (meet > 0.85 && meet < 1 && k !== 4) f.rings.push([c, 20 + (160 * (meet - 0.85)) / 0.15, 1 - (meet - 0.85) / 0.15]);
      }
    }
    return f;
  };

  /// A chapter as a little world where each event happens, with a map and maybe a gadget beside it.
  Scenes.diorama = (i, p, s) => {
    const chapter = CP().chapters[i];
    const f = SceneFrame();
    if (chapter.scene.case === 'events') f.gradient = (chapter.scene.args[0] || []).map(css);
    f.emblem = chapter.symbol;
    const { index: k, u: lu } = CP().event(i, p);
    f.wallpaper = Scenes.wallpapers[i] || null;
    if (Scenes.carriesOn(i)) {
      const u = (p - CP().starts[i]) / chapter.length;
      f.wallpaperBefore = Scenes.wallpapers[i - 1] || null;
      f.wallpaperMix = smooth(u, 0, Math.min(0.15, 1.6 / chapter.length));
    }
    if (i > 0 && CP().chapters[i - 1].isEarth) {
      const u = (p - CP().starts[i]) / chapter.length;
      f.gradientAlpha = smooth(u, 0, 0.06);
      f.stars = 0.8 * (1 - f.gradientAlpha);
    }
    Scenes.addArtifact(f, i, k, lu, s);
    const globe = [];
    if (Diorama.hasMap(i)) {
      const mr = s.map;
      globe.push(Win({ id: 'map', title: Diorama.geologic(i) ? 'Earth' : 'World', center: pt(mr.midX, mr.midY), size: mr.size, content: C('map', i, k, lu) }));
    }
    const g = Diorama.gadget(i);
    if (g !== null) {
      const gr = Scenes.hasClimate(i) ? s.lowerGadget : s.gadget;
      globe.push(Win({ id: 'gadget', title: g, center: pt(gr.midX, gr.midY), size: gr.size, content: C('gadget', i, k, lu) }));
    }
    if (Scenes.hasClimate(i)) {
      const cr = s.climate;
      globe.push(Win({ id: 'climate', title: 'Climate', center: pt(cr.midX, cr.midY), size: cr.size, content: C('chart', 'climate', CP().yearsAgo(p)) }));
    }
    let at = f.windows.findIndex((w) => f.front.has(w.id));
    if (at < 0) at = f.windows.length;
    f.windows.splice(at, 0, ...globe);
    return f;
  };

  // The film of 1902 (Cinématok) stays open, in a place of its own left of the globe, from the event it opens at to the
  // end of Apollo 11, where it plays again beside the real flight: {artifact, from: [chapter, event], to: [chapter, event]}.
  let filmFound;
  Scenes.film = () => {
    if (filmFound !== undefined) return filmFound;
    filmFound = null;
    const to = P.x.Apollo ? P.x.Apollo.event() : null;
    for (const c of Object.keys(D().artifacts).map(Number).sort((a, b) => a - b)) for (const e of Object.keys(D().artifacts[c]).map(Number).sort((a, b) => a - b)) {
      if (!filmFound && D().artifacts[c][e].case === 'cinematok') filmFound = { artifact: D().artifacts[c][e], from: [c, e], to: to && (to[0] > c || (to[0] === c && to[1] >= e)) ? to : [c, e] };
    }
    return filmFound;
  };
  Scenes.filmPlace = (s, film) => {
    // On a small screen there's nowhere it could stay: it has a window's place while it plays (and is closed after).
    if (s.compact) {
      const k = s.fit(film.size), w = film.size[0] * k, h = film.size[1] * k;
      return s.mode === 'narrow' ? R(s.area.midX - w / 2, s.area.maxY - h, w, h) : s.mode === 'short' ? R(s.area.minX, s.area.minY, w, h) : R(s.area.midX - w / 2, s.area.minY, w, h);
    }
    const fit = Math.min(0.76, (s.area.maxY - s.map.minY) / film.size[1]), w = film.size[0] * fit, h = film.size[1] * fit;
    return R(s.map.minX - 12 - w, s.map.minY, w, h);
  };
  // The Air Quality window (airQuality, parody-3.js) stays open, in a place of its own at the left of the desk, from the
  // Great Oxidation to the Carboniferous, its reading following the time: one window, where there were two. It opens
  // at the `airQuality` artifact and comes forward again at the `coalAir` one (its last stage, and what search finds
  // there), and closes as the event after that begins: {artifact, from: [chapter, event], to, gone}.
  let airFound;
  Scenes.air = () => {
    if (airFound !== undefined) return airFound;
    airFound = null;
    let from = null, to = null;
    for (const c of Object.keys(D().artifacts).map(Number).sort((a, b) => a - b)) for (const e of Object.keys(D().artifacts[c]).map(Number).sort((a, b) => a - b)) {
      const a = D().artifacts[c][e];
      if (a.case === 'airQuality' && !from) from = { artifact: a, at: [c, e] };
      if (a.case === 'coalAir') to = [c, e];
    }
    if (!from) return airFound;
    if (!to) to = from.at;
    const gone = to[1] + 1 < CP().chapters[to[0]].events.length ? [to[0], to[1] + 1] : [to[0] + 1, 0];
    airFound = { artifact: from.artifact, from: from.at, to, gone };
    return airFound;
  };
  Scenes.airPlace = (s, air) => {
    const size = air.artifact.size, k = s.fit(size), w = size[0] * k, h = size[1] * k, room = s.area;
    // (On a small screen there's no room for it to stay: it's shown at its own two events, where a window would be.)
    if (s.compact) return s.mode === 'narrow' ? R(room.midX - w / 2, room.maxY - h, w, h) : R(room.midX - w / 2, room.minY, w, h);
    return R(room.minX, room.midY - h / 2, w, h);
  };
  Scenes.wallpapers = {
    9: 'wall-microbial', 10: 'wall-cells', 11: 'wall-paleozoic', 12: 'wall-mesozoic', 13: 'wall-mammals',
    14: 'wall-hominins', 15: 'wall-sapiens', 16: 'wall-farming', 17: 'wall-bronze', 18: 'wall-antiquity',
    19: 'wall-middle', 20: 'creation-adam', 21: 'wall-industrial', 22: 'wall-city', 23: 'wall-wafer',
  };
  Scenes.hasClimate = (i) => false;
  const deskFrom = 10, deskTo = () => CP().lastHistoryChapter;
  Object.defineProperty(Scenes, 'oneDesk', { get: () => { const a = [deskFrom, deskTo()]; return Object.assign(a, { lowerBound: a[0], upperBound: a[1], contains: (i) => i >= a[0] && i <= a[1] }); }, configurable: true });
  let deskSection = null;
  Scenes.section = (i) => {
    if (i === 8 || i === 9) return [8, 9];
    if (i >= deskFrom && i <= deskTo()) {
      if (!deskSection) { deskSection = []; for (let c = deskFrom; c <= deskTo(); c++) deskSection.push(c); }
      return deskSection;
    }
    return [i];
  };
  Scenes.carriesOn = (i) => i > 0 && Scenes.section(i).includes(i - 1) && !CP().chapters[i - 1].isEarth;
  Scenes.carriedFrom = 21;
  /// Where the carried window (Boltzmann's TeX document) was in its own chapter.
  Scenes.carriedPlace = (s) => layout(Scenes.section(Scenes.carriedFrom), s).places.latex || null;

  // Where each of a section's apps goes, worked out once per section and screen size (Swift's `places(section:stage:)`,
  // with everything else about a section that doesn't change from moment to moment). Each is a pure function of
  // the section and the size, so the answers are the same whatever order moments are visited in.
  const layouts = new Map();
  const placeCache = new Map();
  const modal = new Set(['trash', 'gatekeeper', 'permission']);
  /// An app that, when it first opens, closes another and takes its place: the captcha is passed, and Cambréon GO opens
  /// where it was.
  const replaces = { creaturedex: 'captcha' };
  const layout = (chapters, s) => {
    // (Swift keeps the places by the size in whole points; the rest is worked out afresh from the size itself.)
    const placesKey = chapters.join(',') + '-' + Math.trunc(s.size.width) + 'x' + Math.trunc(s.size.height) + '@' + s.scale;
    const key = chapters.join(',') + '-' + s.key;
    let L = layouts.get(key);
    if (L) return L;
    L = {};
    if (layouts.size > 24) layouts.clear();   // (a window being resized: every size is a layout)
    layouts.set(key, L);
    const wr = s.world, room = s.area;
    const counts = {};
    for (const c of chapters) counts[c] = CP().chapters[c].events.length;
    // Every use of an app in the section, in order.
    const uses = [];
    for (const c of chapters) {
      const t = table(c);
      for (const e of Object.keys(t).map(Number).sort((a, b) => a - b)) if (t[e].app !== carriedApp && t[e].case !== 'cinematok' && t[e].case !== 'airQuality' && t[e].case !== 'coalAir') uses.push({ chapter: c, event: e, artifact: t[e] });   // (the film and the air have places of their own: Scenes.film, Scenes.air)
    }
    const early = chapters.length === 2 && chapters[0] === 8 && chapters[1] === 9;
    const journeys = uses.filter((u) => u.artifact.app === 'maps');
    const before = {};
    { let sum = 0; for (const c of chapters) { before[c] = sum; sum += counts[c]; } }
    const ordinal = (c, e) => before[c] + Math.min(e, counts[c] - 1);
    const mapSlots = [];
    if (journeys.length) {
      const size = journeys[0].artifact.size;
      const scale = s.fit(size);
      const w = size[0] * scale, h = size[1] * scale;
      const slots = Math.max(1, Math.min(journeys.length, Math.trunc(wr.width / w)));
      const gap = slots > 1 ? (wr.width - slots * w) / (slots - 1) : 0;
      // (One alone, on a small screen: in the middle.)
      for (let n = 0; n < slots; n++) mapSlots.push(R(slots === 1 && s.compact ? wr.midX - w / 2 : wr.minX + n * (w + gap), wr.maxY - h, w, h));
    }
    const turnOf = (c) => { const t = table(c); const e = Object.keys(t).map(Number).find((e) => t[e].app === carriedApp); return e === undefined ? null : e; };
    // (The carried document's cover: from the chapter after `carriedFrom` on.)
    const coverChapter = Scenes.carriedFrom + 1;
    let cover;   // undefined until asked for; null if there's none
    const carriedCover = () => {
      if (cover !== undefined) return cover;
      cover = null;
      if (chapters.includes(coverChapter)) {
        const r = Scenes.carriedPlace(s), turn = turnOf(coverChapter);
        if (r && turn !== null) cover = { rect: r, chapter: coverChapter, event: turn };
      }
      return cover;
    };
    const memo = new Map();
    /// The apps on screen after the uses up to (chapter c, event e), bottom to top. `buried`: with the places,
    /// closing windows that are mostly covered; `i` is the chapter being drawn (for the carried document's cover).
    const onScreen = (c, e, buried, i) => {
      const cc = buried && i >= coverChapter ? carriedCover() : null;
      const mk = c + ':' + e + ':' + (buried ? (cc ? 2 : 1) : 0);
      const known = memo.get(mk);
      if (known) return known;
      const places = L.places;
      const all = uses.filter((u) => (u.chapter < c || (u.chapter === c && u.event <= e)) && !modal.has(u.artifact.app));
      const done = all.filter((u) => u.artifact.app !== 'maps');
      const lastUse = new Map();
      done.forEach((u, n) => lastUse.set(u.artifact.app, n));
      for (const app in replaces) if (lastUse.has(app)) lastUse.delete(replaces[app]);
      const order = [...lastUse.values()].sort((a, b) => a - b);
      const newer = new Map();
      for (const [app, n] of lastUse) newer.set(app, order.length - 1 - Math.max(0, order.indexOf(n)));
      if (buried) {
        const shown = (app, size) => {
          const r = places[app];
          if (!r || !(size[0] > 0 && size[1] > 0)) return null;
          const k = Math.min(r.width / size[0], r.height / size[1], 1);
          return R(r.midX - (size[0] * k) / 2, r.midY - (size[1] * k) / 2, size[0] * k, size[1] * k);
        };
        for (const [app, n] of [...lastUse]) {
          const use = done[n];
          const mine = shown(app, use.artifact.size);
          if (!mine) continue;
          let at = -1;
          for (let x = all.length - 1; x >= 0; x--) if (all[x].artifact.app === app) { at = x; break; }
          if (at < 0) continue;
          const over = [];
          let journey = 0;
          for (let x = 0; x <= at; x++) if (all[x].artifact.app === 'maps') journey++;
          for (let x = at + 1; x < all.length; x++) {
            const u = all[x];
            if (u.artifact.app === 'maps') {
              if (mapSlots.length) over.push(mapSlots[journey % mapSlots.length]);
              journey++;
            } else {
              const r = shown(u.artifact.app, u.artifact.size);
              if (r) over.push(r);
            }
          }
          if (cc && (use.chapter < cc.chapter || (use.chapter === cc.chapter && use.event < cc.event)) && (c > cc.chapter || (c === cc.chapter && e >= cc.event))) over.push(cc.rect);
          if (!over.length) continue;
          let covered = 0;
          const grid = 8;
          for (let a = 0; a < grid; a++) {
            for (let b = 0; b < grid; b++) {
              const q = pt(mine.minX + (mine.width * (a + 0.5)) / grid, mine.minY + (mine.height * (b + 0.5)) / grid);
              if (over.some((o) => contains(o, q))) covered++;
            }
          }
          // (Unless it's used again before the chapter is out: then it waits where it is, under the others, to come
          // forward again. Closing it and opening it again looked like a mistake.)
          const again = uses.some((u) => u.artifact.app === app && u.chapter === c && u.event > e) && done[lastUse.get(app)].chapter === c;
          if (covered * 2 >= grid * grid && !again) lastUse.delete(app);
        }
      }
      const now = ordinal(c, e);
      const returning = new Set();
      for (const u of uses) {
        if (!(u.chapter > c || (u.chapter === c && u.event > e))) continue;
        const n = lastUse.get(u.artifact.app);
        if (n === undefined) continue;
        // (Kept open for a use that's coming soon, or coming at all before the chapter is out: a window that closed and
        // came back within one chapter, like Cambréon GO between its catches, looked like a mistake.)
        if (ordinal(u.chapter, u.event) - ordinal(done[n].chapter, done[n].event) <= 8 || (u.chapter === c && done[n].chapter === c)) returning.add(u.artifact.app);
      }
      for (const [app, n] of [...lastUse]) {
        if (returning.has(app)) continue;
        const doc = app.startsWith('books-') || app.startsWith('textedit-');
        const stale = now - ordinal(done[n].chapter, done[n].event) > (doc ? 5 : app.startsWith('weather') || app === 'bridge' ? 4 : 2);
        if (newer.get(app) >= 3 || (stale && newer.get(app) >= 2)) lastUse.delete(app);
      }
      const out = [...lastUse.keys()].sort((a, b) => lastUse.get(a) - lastUse.get(b));
      memo.set(mk, out);
      return out;
    };
    const firstOrder = [];
    for (const u of uses) if (u.artifact.app !== 'maps' && !modal.has(u.artifact.app) && !firstOrder.includes(u.artifact.app)) firstOrder.push(u.artifact.app);

    Object.assign(L, { uses, early, journeys, ordinal, mapSlots, onScreen, turnOf, counts });

    // Each app's place: picked when it first opens in the section and kept from then on.
    if (placeCache.has(placesKey)) { L.places = placeCache.get(placesKey); return L; }
    const fixed = [s.map];
    { const film = Scenes.film(); if (film && !s.compact && chapters.some((c) => c >= film.from[0] && c <= film.to[0])) fixed.push(Scenes.filmPlace(s, film.artifact)); }
    const climate = chapters.some((c) => Scenes.hasClimate(c));
    if (climate) fixed.push(s.climate);
    if (chapters.some((c) => Diorama.gadget(c) !== null)) fixed.push(climate ? s.lowerGadget : s.gadget);
    if (early && s.weather) fixed.push(s.weather);
    const air = Scenes.air(), airRect = air && !s.compact && chapters.some((c) => c >= air.from[0] && c <= air.to[0]) ? Scenes.airPlace(s, air) : null;
    const placed = {};
    for (const app of firstOrder) {
      const first = uses.findIndex((u) => u.artifact.app === app);
      if (first < 0) continue;
      const use = uses[first];
      let size = null;
      for (const u of uses) if (u.artifact.app === app && (!size || size[0] * size[1] < u.artifact.size[0] * u.artifact.size[1])) size = u.artifact.size;
      if (!size) size = [0, 0];
      const scale = Math.min(room.width / size[0], room.height / size[1], 1);
      const w = size[0] * scale, h = size[1] * scale;
      // On a phone held upright every window has the same place: the middle of the bottom of the desk, over the globe
      // (and, the tall ones, over the notepad from its bottom up).
      if (s.mode === 'narrow') { placed[app] = R(room.midX - w / 2, room.maxY - h, w, h); continue; }
      const gone = replaces[app] && placed[replaces[app]];
      if (gone) {
        let x = Math.min(Math.max(room.minX, gone.midX - w / 2), room.maxX - w);
        const y = Math.min(Math.max(room.minY, gone.midY - h / 2), room.maxY - h);
        // (Clear of the globe, where moving left is enough for that: it's drawn over the windows.)
        const globe = s.map;
        if (globe && overlap(R(x, y, w, h), globe) !== null && globe.minX - 8 - w >= room.minX) x = Math.min(x, globe.minX - 8 - w);
        placed[app] = R(x, y, w, h);
        continue;
      }
      const open = use.event > 0 ? onScreen(use.chapter, use.event - 1, false) : use.chapter > chapters[0] ? onScreen(use.chapter - 1, Infinity, false) : [];
      const busy = fixed.map((r) => [r, 8.0]);
      if (airRect && (use.chapter < air.to[0] || (use.chapter === air.to[0] && use.event <= air.to[1]))) busy.push([airRect, 8.0]);
      // (The charts along the bottom of a tablet's desk: better left showing, where there's the room.)
      if (s.mode === 'tablet') for (const r of [s.population, s.mammals]) if (r) busy.push([r, 1.5]);
      for (const a of open) if (placed[a]) busy.push([placed[a], 1.0]);
      let j = null;
      for (let x = first - 1; x >= 0; x--) if (uses[x].artifact.app === 'maps') { j = uses[x]; break; }
      if (j) {
        const ms = j.artifact.size, mk = s.fit(ms);
        busy.push([R(wr.minX, wr.maxY - ms[1] * mk, ms[0] * mk, ms[1] * mk), 1.0]);
      }
      let best = R(room.minX, room.minY, w, h), bestCost = Infinity;
      const family = app.split('-').filter((x) => x.length)[0] || app;
      if (family === 'books' || family === 'textedit') {
        let sibling = null;
        for (let x = open.length - 1; x >= 0; x--) if (open[x] !== app && open[x].startsWith(family + '-')) { sibling = open[x]; break; }
        const r = sibling !== null ? placed[sibling] : null;
        if (r) {
          const x = Math.min(Math.max(room.minX, r.minX + 40), room.maxX - w), y = Math.min(Math.max(room.minY, r.minY + 32), room.maxY - h);
          placed[app] = R(x, y, w, h);
          continue;
        }
      }
      const steps = 12;
      for (let yi = 0; yi <= steps; yi++) {
        for (let xi = 0; xi <= steps; xi++) {
          const r = R(room.minX + ((room.width - w) * xi) / steps, room.minY + ((room.height - h) * yi) / steps, w, h);
          let cost = 0.0;
          for (const [o, weight] of busy) {
            const x = overlap(r, o);
            if (x !== null) cost += weight * x;
          }
          cost += (s.compact ? Math.abs(xi - steps / 2) + 2 * yi : xi + yi) * 0.001;
          if (cost < bestCost) { bestCost = cost; best = r; }
        }
      }
      placed[app] = best;
    }
    L.places = placed;
    placeCache.set(placesKey, placed);
    memo.clear();
    return L;
  };

  /// The section's apps, each in its own window in a fixed layout; the cursor; the notification; the early
  /// Earth's weather; journeys along the bottom; the carried document; the DM; modals; the plague's popups.
  Scenes.addArtifact = (f, i, k, lu, s) => {
    const wr = s.world;
    const chapters = Scenes.section(i);
    const last = chapters[chapters.length - 1];
    const closing = i === last && k === CP().chapters[i].events.length - 1 ? smooth(lu, 0.85, 1) : 0;
    const start = f.windows.length;
    // The document carried over from the chapter before: where it was there.
    const carried = i === Scenes.carriedFrom + 1 ? Scenes.carriedPlace(s) : null;
    const L = layout(chapters, s);
    const { uses, early, journeys, ordinal, places } = L;
    const happened = (u) => u.chapter < i || (u.chapter === i && u.event <= k);
    const stripHeight = journeys.length ? Math.min(200, wr.height * 0.32) : 0;
    const area = R(wr.minX, wr.minY, wr.width, wr.height - stripHeight);
    const room = s.area;
    const spot = (app, size) => {
      if (app === 'clippy') {
        const scale = Math.min(room.width / size[0], room.height / size[1], 1);
        return R(Math.min(room.minX + 24, room.maxX - size[0] * scale), room.maxY - size[1] * scale, size[0] * scale, size[1] * scale);
      }
      return places[app] || R(room.x, room.y, size[0], size[1]);
    };
    const before = k > 0 ? L.onScreen(i, k - 1, true, i) : i > chapters[0] ? L.onScreen(i - 1, Infinity, true, i) : [];
    const after = L.onScreen(i, k, true, i);
    const glide = smooth(lu, 0, 0.15);
    let cursorFrom = null, cursorTo = null;
    let previousUse = null;
    for (let x = uses.length - 1; x >= 0; x--) { const u = uses[x]; if (u.chapter < i || (u.chapter === i && u.event < k)) { previousUse = u; break; } }
    const idle = [];
    const top = [];
    const over = [];
    const put = (id, title, size, content, r, opacity, current, rank) => {
      const scale = Math.min(r.width / size[0], r.height / size[1], 1);
      const center = pt(r.midX, r.midY);
      const win = Win({ id, title, center, size: sz(size), content, opacity, scale: scale * (0.94 + 0.06 * opacity) });
      const a = content.args[0];
      // (Winamp draws its own frame, the skin's: no Mac title bar over it.)
      if (a.case === 'clippy' || a.case === 'music') win.bare = true;
      if (current) { top.push(win); f.front.add(id); } else idle.push({ rank: a.case === 'clippy' ? -Infinity : rank, win });
      if (current) cursorTo = pt(center.x + size[0] * scale * 0.42, center.y + size[1] * scale * 0.4);
      if (current && a.case === 'heliocentric' && cursorTo) {
        const rest = cursorTo;
        const radio = pt(center.x + size[0] * scale * sunRadio.x, center.y + size[1] * scale * sunRadio.y);
        cursorTo = mixP(rest, radio, smooth(lu, 0.3, 0.46));
        const click = (lu - clickAt) / 0.08;
        if (click > 0 && click < 1) f.rings.push([radio, 5 + 20 * click, 1 - click]);
      }
      // A friend request: the cursor goes to Confirm and presses it (the button dims at 0.45 and the two are friends at 0.55).
      if (current && a.case === 'friendRequest' && cursorTo) {
        const button = pt(center.x + size[0] * scale * confirmButton.x, center.y + size[1] * scale * confirmButton.y);
        cursorTo = mixP(cursorTo, button, smooth(lu, 0.26, 0.42));
        const click = (lu - 0.45) / 0.08;
        if (click > 0 && click < 1) f.rings.push([button, 5 + 20 * click, 1 - click]);
      }
      // The settlement notice: the cursor goes to Submit Your Claim and presses it (the notice turns into the payment at 0.6).
      if (current && a.case === 'moonClaim' && cursorTo) {
        const button = pt(center.x, center.y - size[1] * scale * 0.02);
        cursorTo = mixP(cursorTo, button, smooth(lu, 0.42, 0.56));
        const click = (lu - 0.58) / 0.08;
        if (click > 0 && click < 1) f.rings.push([button, 5 + 20 * click, 1 - click]);
      }
      // xeyes: the cursor wanders about (and out of) the window, for the eyes in it to follow.
      if (current && a.case === 'xeyes' && P.x.XEyes) {
        const q = P.x.XEyes.cursor(lu, size);
        cursorTo = pt(center.x + (q.x - size[0] / 2) * scale, center.y + (q.y + 22 - size[1] / 2) * scale);
      }
      // Displays: the cursor goes to Trichromat and picks it (the plate changes at 0.5).
      if (current && a.case === 'colorVision' && cursorTo) {
        const radio = pt(center.x + size[0] * scale * 0.114, center.y + size[1] * scale * 0.063);   // (Trichromat's picture, among the kinds of eye)
        cursorTo = mixP(cursorTo, radio, smooth(lu, 0.3, 0.46));
        const click = (lu - 0.48) / 0.08;
        if (click > 0 && click < 1) f.rings.push([radio, 5 + 20 * click, 1 - click]);
      }
      if (current && a.case === 'datingCard' && cursorTo) {
        const rest = cursorTo;
        const hold = pt(center.x + Math.min(size[0] * 0.44, 460 * swipe(lu) * 0.6) * scale, center.y - size[1] * scale * 0.05);
        cursorTo = mixP(rest, hold, smooth(lu, 0.22, 0.36) * (1 - smooth(lu, 0.6, 0.7)));
      }
    };
    for (const app of before.filter((a) => !after.includes(a)).concat(after)) {
      const mine = uses.filter((u) => u.artifact.app === app && happened(u));
      // (A window whose own event ends on its last word (`linger` in the data) stays a while into the next before it
      // goes, to be read: Pangaea's text thread. The others go as the next event begins.)
      const lingers = mine.length && mine[mine.length - 1].artifact.linger;
      const opacity = !before.includes(app) ? smooth(lu, 0, 0.06) : !after.includes(app) ? 1 - (lingers ? smooth(lu, 0.3, 0.45) : glide) : 1;
      const sized = mine.length ? mine[mine.length - 1] : uses.find((u) => u.artifact.app === app);
      const size = sized ? sized.artifact.size : [0, 0];
      const r = spot(app, size);
      if (!mine.length) continue;
      const latest = mine[mine.length - 1];
      const current = latest.chapter === i && latest.event === k;
      const previous = mine.length > 1 ? mine[mine.length - 2] : null;
      put('app-' + app, latest.artifact.title, latest.artifact.size,
        C('artifact', latest.artifact, current ? lu : 1, current && before.includes(app) && previous ? previous.artifact : null), r, opacity, current,
        ordinal(latest.chapter, latest.event));
      // (Lingering, it stays in front of what opens over its place, until it has gone.)
      if (lingers && !after.includes(app)) over.push(idle.pop().win);
      if (previousUse && previousUse.artifact.app === app) cursorFrom = pt(r.midX, r.midY);
    }
    // The early Earth's weather, just below the globe.
    // (On a phone held upright there's no room for it: it isn't there.)
    if (early && s.weather && (i === 9 || k >= 2)) {
      const size = weatherSize();
      const wr = s.weather;
      const fit = Math.min(wr.width / size.width, wr.height / size.height, 1);
      const event = i === 9 ? k : k - 5;
      const open = i === 8 && k === 2 ? smooth(lu, 0.5, 0.6) : 1;
      if (fit > 0.2) f.windows.push(Win({ id: 'weather-early', title: 'Weather', center: pt(wr.midX, wr.minY + (size.height * fit) / 2), size,
        content: C('weather11', event, lu), opacity: open, scale: fit * (0.94 + 0.06 * open) }));
    }
    // Journeys along the bottom.
    const shown = journeys.filter(happened);
    if (journeys.length) {
      const size = journeys[0].artifact.size;
      const slots = L.mapSlots.length;
      for (let slot = 0; slot < slots; slot++) {
        const mine = shown.filter((u, n) => n % slots === slot);
        if (!mine.length) continue;
        const latest = mine[mine.length - 1];
        const r = L.mapSlots[slot];
        const current = latest.chapter === i && latest.event === k;
        const linger = 3;
        const age = ordinal(i, k) - ordinal(latest.chapter, latest.event);
        if (!(age <= linger)) continue;
        let previous = mine.length > 1 ? mine[mine.length - 2] : null;
        if (previous && !(ordinal(latest.chapter, latest.event) - ordinal(previous.chapter, previous.event) <= linger)) previous = null;
        const opening = current && previous === null;
        put('maps-' + slot, latest.artifact.title, size, C('artifact', latest.artifact, current ? lu : 1, current && previous ? previous.artifact : null),
          r, opening ? glide : age === linger ? 1 - glide : 1, current, ordinal(latest.chapter, latest.event));
        if (previousUse && mine.some((u) => u.chapter === previousUse.chapter && u.event === previousUse.event)) cursorFrom = pt(r.midX, r.midY);
      }
    }
    // Boltzmann's document, left open from the chapter before, until the event that turns it into Shannon's.
    if (carried) {
      const turn = L.turnOf(i);
      const olds = table(Scenes.carriedFrom);
      const oldKey = Object.keys(olds).find((e) => olds[e].case === 'latex' && olds[e].args && olds[e].args[0] === 'entropy.tex');
      if (turn !== null && oldKey !== undefined) {
        const old = olds[oldKey], fresh = table(i)[turn];
        if (k < turn) {
          put('app-' + carriedApp, old.title, old.size, C('artifact', old, 1, null), carried, 1, false, -1);
        } else {
          const current = k === turn;
          const renamed = P.x.EntropyDoc && P.x.EntropyDoc.renamed !== undefined ? P.x.EntropyDoc.renamed : 0.88;
          put('app-' + carriedApp, current && lu < renamed ? old.title : fresh.title, fresh.size, C('artifact', fresh, current ? lu : 1, null), carried, 1, current, ordinal(i, turn));
        }
      }
    }
    // The film of 1902, open from its own event to the end of Apollo 11 (Scenes.film): it plays once, when it opens, and
    // stays as it ended, so Méliès's rocket in the Moon's eye is beside the globe while it follows the real flight (diorama.js).
    const film = Scenes.film();
    const since = (a) => i > a[0] || (i === a[0] && k >= a[1]), until = (a) => i < a[0] || (i === a[0] && k <= a[1]);
    if (film && since(film.from) && until(film.to)) {
      const first = i === film.from[0] && k === film.from[1];
      const r = Scenes.filmPlace(s, film.artifact), fit = r.width / film.artifact.size[0];
      if (s.compact ? first : fit >= 0.4 && r.minX >= area.minX - 1) {
        const open = (first ? smooth(lu, 0, 0.06) : 1) * (s.compact ? 1 - smooth(lu, 0.94, 1) : 1) * (i === film.to[0] && k === film.to[1] ? 1 - smooth(lu, 0.95, 1) : 1);
        // It plays once, when it opens, and from then on is stopped at its end: the rocket in the Moon's eye.
        const t = first ? lu : 1;
        const shown = first ? film.artifact : Object.assign({}, film.artifact, { again: true });
        const win = Win({ id: 'app-cinematok', title: film.artifact.title, center: pt(r.midX, r.midY), size: sz(film.artifact.size),
          content: C('artifact', shown, t, null), opacity: open, scale: fit * (0.94 + 0.06 * open) });
        // (In front while it plays; otherwise stacked with the rest, by when it was last used.)
        if (first) { top.push(win); f.front.add('app-cinematok'); } else idle.push({ rank: chapters.includes(film.from[0]) ? ordinal(film.from[0], film.from[1]) : -1, win });
        if (first) cursorTo = pt(r.midX + r.width * 0.3, r.midY + r.height * 0.1);
      }
    }
    // The Air Quality window, open from the Great Oxidation to the Carboniferous (Scenes.air): in front at its two events.
    const air = Scenes.air();
    if (air && since(air.from) && (until(air.to) || (i === air.gone[0] && k === air.gone[1]))) {
      const opening = i === air.from[0] && k === air.from[1], last = i === air.to[0] && k === air.to[1], going = !until(air.to);
      if (!s.compact || opening || last) {
        const r = Scenes.airPlace(s, air);
        const open = (opening ? smooth(lu, 0, 0.06) : 1) * (going ? 1 - glide : 1) * (s.compact ? 1 - smooth(lu, 0.94, 1) : 1);
        const shown = Object.assign({}, air.artifact, { ago: CP().yearsAgo(CP().position(i, k, lu)), opening });
        put('app-air', air.artifact.title, air.artifact.size, C('artifact', shown, opening || last ? lu : 1, null), r, open, opening || last,
          chapters.includes(air.from[0]) ? ordinal(air.from[0], air.from[1]) : -1);
      }
    }
    idle.map((x, n) => [x, n]).sort((a, b) => (a[0].rank !== b[0].rank ? (a[0].rank < b[0].rank ? -1 : 1) : a[1] - b[1])).forEach((x) => f.windows.push(x[0].win));
    for (const w of top) f.windows.push(w);
    for (const w of over) f.windows.push(w);
    const here = table(i)[k] || null;
    // The asteroid's DM opens in a browser window of its own.
    const dmStage = P.x.XtinctionApp && P.x.XtinctionApp.dmStage !== undefined ? P.x.XtinctionApp.dmStage : 15;
    if (here && here.case === 'xtinction' && here.args[0] === dmStage) {
      const dm = artifact('xtinctionDM', []), page = artifact('xtinction', [dmStage]);
      const r = spot(page.app, page.size);
      const scale = Math.min(r.width / page.size[0], r.height / page.size[1], 1);
      const w = dm.size[0] * scale, h = dm.size[1] * scale;
      const busy = [[r, 100], [s.map, 8]];
      if (chapters.some((c) => Scenes.hasClimate(c))) busy.push([s.climate, 8]);
      for (const a of after) if (a !== page.app && places[a]) busy.push([places[a], 1]);
      let best = R(room.maxX - w, room.maxY - h, w, h), bestCost = Infinity;
      const steps = 16;
      for (let yi = 0; yi <= steps; yi++) {
        for (let xi = 0; xi <= steps; xi++) {
          const c = R(room.minX + ((room.width - w) * xi) / steps, room.minY + ((room.height - h) * yi) / steps, w, h);
          let cost = 0.0;
          for (const [o, weight] of busy) {
            const x = overlap(c, o);
            if (x !== null) cost += weight * x;
          }
          cost += (Math.abs(c.minX - r.maxX) + Math.abs(c.maxY - r.maxY)) * 0.01;
          if (cost < bestCost) { bestCost = cost; best = c; }
        }
      }
      const open = smooth(lu, 0, 0.05);
      f.windows.push(Win({ id: 'app-' + dm.app, title: dm.title, center: pt(best.midX, best.midY), size: sz(dm.size),
        content: C('artifact', dm, lu, null), opacity: open, scale: scale * (0.94 + 0.06 * open) }));
      const onDM = pt(best.minX + w * 0.8, best.minY + h * 0.92);
      cursorTo = cursorTo ? mixP(onDM, cursorTo, smooth(lu, 0.44, 0.5)) : onDM;
    }
    // 1968, the Mother of all Demos: Engelbart's face is a small picture in the editor's corner (drawn there), and the
    // cursor is his: it goes to what he points at in the editor, and clicks it.
    // (Likewise ~1600: the cursor is Shakespeare's, teaching the spelling checker his new words.)
    if (here && (here.case === 'nlsDemo' || here.case === 'spellcheck')) {
      const N = here.case === 'nlsDemo' ? P.x.NLS : P.x.Spellcheck;
      if (N && N.pointer) {
        const r = spot(here.app, here.size);
        const scale = Math.min(r.width / here.size[0], r.height / here.size[1], 1);
        // (A point in the editor's content, which starts under its title bar.)
        const onDesk = (q) => pt(r.midX + (q.x - here.size[0] / 2) * scale, r.midY + (q.y + 22 - here.size[1] / 2) * scale);
        cursorTo = onDesk(N.pointer(lu));
        // (In 1968 the pointer is moved with the first mouse, a block of redwood: the cursor is drawn as one.)
        if (here.case === 'nlsDemo') f.cursorPicture = 'first-mouse';
        for (const c of N.clicks) {
          const click = (lu - c.t) / 0.08;
          if (click > 0 && click < 1) f.rings.push([onDesk(c.at), 5 + 20 * click, 1 - click]);
        }
      }
    }
    if (here && modal.has(here.app)) {
      const a = here;
      const dx = area.width * 0.08, dy = area.height * 0.12;
      const r = R(area.x + dx, area.y + dy, area.width - 2 * dx, area.height - 2 * dy);
      const scale = Math.min(r.width / a.size[0], r.height / a.size[1], 1);
      const open = smooth(lu, 0, 0.08) * (1 - smooth(lu, 0.9, 1));
      f.windows.push(Win({ id: `modal-${i}-${k}`, title: a.title, center: pt(r.midX, r.midY), size: sz(a.size),
        content: C('artifact', a, lu, null), opacity: open, scale: scale * (0.94 + 0.06 * open), topmost: true }));
      cursorTo = a.app === 'gatekeeper' ? pt(r.midX + 30 * scale, r.midY + a.size[1] * scale * 0.24)
        : a.app === 'permission' ? mixP(pt(r.midX + a.size[0] * scale * 0.34, r.midY + a.size[1] * scale * 0.2), pt(r.midX + a.size[0] * scale * 0.22, r.midY + a.size[1] * scale * 0.385), smooth(lu, 0.36, 0.52))   // (to OK)
        : pt(r.midX + a.size[0] * scale * 0.15, r.midY + a.size[1] * scale * 0.1);
    }
    // The Black Death's warning breeds more popups. They stay for as long as the warning's own window does, and go
    // when it goes: in front of everything while they're appearing, stacked just over it afterwards.
    const plague = uses.find((u) => u.artifact.case === 'plaguePopup');
    const warning = f.windows.find((w) => w.id === 'app-scareware');
    if (plague && warning && happened(plague)) {
      const appearing = !!here && here.case === 'plaguePopup';
      const count = plagueAll().length, minis = [];
      for (let n = 0; n < count; n++) {
        const at = 0.2 + (0.6 * n) / count;
        if (appearing && !(lu > at)) break;
        const mini = artifact('plagueMini', [n]);
        const middle = warning.center, spread = warning.size;
        const fx = ((n * 53 + 17) % 100) / 100 - 0.5, fy = ((n * 71 + 29) % 100) / 100 - 0.5;
        const open = (appearing ? smooth(lu, at, at + 0.03) : 1) * warning.opacity;
        // (On a small screen the warning is drawn smaller than it is: so are they, as close together, and all on the screen.)
        const small = s.compact ? Math.max(0.6, s.fit([spread.width, spread.height])) : 1;
        let cx = middle.x + spread.width * small * 0.9 * fx;
        if (s.compact) cx = P.clamp(cx, s.area.minX + (mini.size[0] * small) / 2, s.area.maxX - (mini.size[0] * small) / 2);
        let cy = Math.max(area.minY + 44 * small, middle.y + (spread.height + 120) * small * 0.9 * fy);
        if (s.compact) cy = Math.min(cy, s.area.maxY - (mini.size[1] * small) / 2);
        minis.push(Win({ id: 'plague-' + n, title: mini.title, center: pt(cx, cy),
          size: sz(mini.size), content: C('artifact', mini, appearing ? lu : 1, null), opacity: open, scale: small * (0.85 + 0.15 * open), topmost: appearing }));
      }
      if (appearing) f.windows.push(...minis);
      else f.windows.splice(f.windows.indexOf(warning) + 1, 0, ...minis);
    }
    // The cursor goes over to the app being used.
    if (cursorTo && closing === 0) {
      const from = cursorFrom || pt(wr.midX, wr.maxY);
      f.cursor = mixP(from, cursorTo, smooth(lu, 0, 0.12));
    }
    // 1969, the first four machines on a network: the cursor goes up to the menu bar's Wi-Fi symbol and clicks it,
    // and the networks in range are those four.
    if (WifiMenu.here(i, k) && closing === 0) {
      const icon = WifiMenu.spot(CP().clock(CP().position(i, k, lu)), s.size.width);
      const rest = f.cursor || pt(wr.midX, wr.midY);
      const up = smooth(lu, 0.38, 0.52), down = smooth(lu, 0.64, 0.76), away = smooth(lu, 0.9, 0.98);
      const onList = pt(icon.x - 40, icon.y + 86);
      f.cursor = mixP(mixP(mixP(rest, icon, up), onList, down), rest, away);
      f.wifi = { open: smooth(lu, 0.55, 0.58) * (1 - smooth(lu, 0.88, 0.92)), hover: down * (1 - away) };
    }
    const n = notification(i, k);
    if (n) f.note = Note({ title: n[0], body: n[2], symbol: n[1], shown: smooth(lu, 0.05, 0.15) * (1 - smooth(lu, 0.9, 1)) });
    // (Swift's `defer`.)
    if (closing > 0) {
      for (let x = start; x < f.windows.length; x++) {
        if (i === Scenes.carriedFrom && f.windows[x].id === 'app-latex') continue;
        if (f.windows[x].id === 'app-air' && air && i < air.to[0]) continue;
        f.windows[x].opacity *= 1 - closing;
        f.windows[x].scale *= 1 - 0.12 * closing;
      }
    }
  };

  // 10. A big window on the young Earth, which shrinks into the globe that stays in the corner.
  Scenes.earth = (i, u, p, s) => {
    const f = SceneFrame();
    f.stars = 0.8;
    const { index: k, u: lu } = CP().event(i, p);
    const shrink = smooth(u, 0.4, 0.5);
    const big = s.big;
    const small = s.map;
    const rect = R(mix(big.minX, small.minX, shrink), mix(big.minY, small.minY, shrink), mix(big.width, small.width, shrink), mix(big.height, small.height, shrink));
    f.windows.push(Win({ id: 'map', title: u < 0.4 ? 'Proto-Earth' : 'Earth', center: pt(rect.midX, rect.midY), size: rect.size, content: C('earthBirth', u) }));
    const claim = 0.6;
    if (shrink >= 1 || k >= 2) {
      Scenes.addArtifact(f, i, k, lu, s);
    } else if (k === 1 && lu >= claim) {
      Scenes.addArtifact(f, i, k, (lu - claim) / (1 - claim), s);
      f.note = null;
    }
    const n = notification(i, k);
    if (k < 2 && n) f.note = Note({ title: n[0], body: n[2], symbol: n[1], shown: smooth(lu, 0.05, 0.15) * (1 - smooth(lu, 0.45, 0.6)) });
    return f;
  };

  // 11. Today: a calm desktop (the welcome card goes over it).
  Scenes.today = (s) => {
    const f = SceneFrame();
    f.today = 1;
    f.app = 'Opticon';
    return f;
  };

  // ---- drawing
  const div = P.div;
  const full = (style, ...kids) => div(Object.assign({ position: 'absolute', left: 0, top: 0, width: '100%', height: '100%' }, style), ...kids);
  /// A gradient from the top-left corner to the bottom-right one, as SwiftUI draws it (along the diagonal itself).
  const diagonal = (colors, w, h) => `linear-gradient(${Math.atan2(w, -h)}rad, ${colors.join(', ')})`;
  /// Where a window's content would be, when what draws it isn't here. While the page is still fetching its scripts
  /// (P.everything is set when they're all in) that's a plain empty window, filled in a moment later; after that it's
  /// a mistake, and says so.
  const placeholder = (label) => (P.everything
    ? div({ width: '100%', height: '100%', background: '#402', color: '#f8c', font: '11px ui-monospace, monospace', padding: 6, boxSizing: 'border-box', overflow: 'hidden' }, 'TODO ' + label)
    : div({ width: '100%', height: '100%', background: P.dark ? 'rgb(30, 30, 32)' : 'rgb(236, 236, 236)' }));
  const complained = new Set();
  /// Another file's view, filling its space; a labelled box if it isn't there (or fails).
  const foreign = (label, fn, args) => {
    if (typeof fn !== 'function') return placeholder(label);
    let node;
    try { node = fn(...args); } catch (e) {
      if (!complained.has(label)) { complained.add(label); window.__errors.push(label + ' threw: ' + (e && e.message)); }
      return placeholder(label + ' (error)');
    }
    if (!(node instanceof Node)) return placeholder(label + ' (no node)');
    if (node.style) { if (!node.style.width) node.style.width = '100%'; if (!node.style.height) node.style.height = '100%'; }
    return node;
  };
  const X = (name, ...args) => foreign('P.x.' + name, P.x[name], args);
  const V = (name, ...args) => foreign('P.views.' + name, P.views[name], args);
  const circle = (d, style) => div(Object.assign({ width: d, height: d, borderRadius: '50%', flex: 'none' }, style));
  const centered = (style, ...kids) => div(Object.assign({ width: '100%', height: '100%', display: 'flex', alignItems: 'center', justifyContent: 'center', position: 'relative' }, style), ...kids);

  // The textures (the starfield and the microwave background), drawn once and kept as a style rule so a
  // frame only names the class. (CGContext's y runs up; the picture is shown the usual way up.)
  const textures = {};
  const texture = (name) => {
    if (textures[name]) return textures[name];
    const T = P.Textures && P.Textures[name];
    let url = null;
    if (typeof T === 'string') url = T;
    else if (T && typeof T.toDataURL === 'function') url = T.toDataURL();
    if (!url) {
      const [w, h] = name === 'cmb' ? [480, 270] : [1600, 1000];
      const c = document.createElement('canvas');
      c.width = w; c.height = h;
      const ctx = c.getContext('2d');
      const dot = (x, y, d) => { ctx.beginPath(); ctx.ellipse(x + d / 2, h - y - d / 2, d / 2, d / 2, 0, 0, 2 * Math.PI); ctx.fill(); };
      const rnd = P.rnd;
      if (name === 'cmb') {
        ctx.fillStyle = P.rgb(0.45, 0.55, 0.75); ctx.fillRect(0, 0, w, h);
        const palette = [[0.1, 0.2, 0.7], [0.2, 0.6, 0.9], [0.95, 0.85, 0.3], [0.95, 0.5, 0.15], [0.8, 0.2, 0.1]];
        for (let i = 0; i < 5000; i++) {
          const col = palette[Math.trunc(rnd(i, 7) * palette.length)];
          ctx.fillStyle = P.rgb(col[0], col[1], col[2], 0.22);
          const r = 3 + rnd(i, 8) * 12;
          dot(rnd(i, 9) * 480 - r, rnd(i, 10) * 270 - r, 2 * r);
        }
      } else {
        ctx.fillStyle = '#000'; ctx.fillRect(0, 0, w, h);
        for (let i = 0; i < 1400; i++) {
          const r = 0.3 + Math.pow(rnd(i, 3), 4) * 1.6;
          ctx.fillStyle = P.rgb(0.85 + 0.15 * rnd(i, 4), 0.88, 1, 0.3 + 0.7 * rnd(i, 5));
          dot(rnd(i, 1) * 1600, rnd(i, 2) * 1000, 2 * r);
        }
      }
      url = c.toDataURL('image/png');
    }
    const cls = 'p-texture-' + name;
    const style = document.createElement('style');
    style.textContent = `.${cls}{background-image:url("${url}");background-size:100% 100%;background-repeat:no-repeat;}`;
    document.head.appendChild(style);
    return (textures[name] = cls);
  };

  /// A full-size canvas at one pixel per point (soft things: the fog with bubbles cleared in it). P.paint draws
  /// canvases at 2x, so this one says it's half as big and draws in half units.
  const softCanvas = (w, h, draw) => {
    const node = P.el('canvas', { width: Math.max(1, Math.round(w)), height: Math.max(1, Math.round(h)), style: { position: 'absolute', left: 0, top: 0, width: w, height: h, display: 'block' } });
    node._draw = (ctx) => { ctx.save(); ctx.scale(0.5, 0.5); draw(ctx, w, h); ctx.restore(); };
    node._w = w / 2; node._h = h / 2;
    P.paint(node);
    return node;
  };

  // NoteBanner.colors
  const noteColors = (app) => {
    const c = P.rgb, g = P.white;
    switch (app) {
      case 'Health': return [c(1, 0.35, 0.45), c(0.95, 0.2, 0.35)];
      case 'Maps': case 'Find My': case 'Messages': case 'Fitness': case 'Nitrogen': case 'Moving': return [c(0.4, 0.85, 0.45), c(0.15, 0.65, 0.3)];
      case 'Weather': case 'Air Quality': case 'Air Traffic': case 'Family Sharing': case 'Transport': case 'Space': return [c(0.35, 0.7, 1), c(0.15, 0.45, 0.9)];
      case 'Calendar': case 'News': return [c(1, 0.4, 0.35), c(0.85, 0.15, 0.15)];
      case 'Compass': case 'Hardware': case 'Security Update': case 'Trash': return [g(0.6), g(0.35)];
      case 'Contacts': case 'Pets': return [c(0.75, 0.6, 0.45), c(0.55, 0.4, 0.3)];
      case 'Volcano Alert': case 'Collision Alert': case 'Supply Chain Alert': case 'Meteor Shower': return [c(1, 0.8, 0.2), c(0.95, 0.5, 0.1)];
      case 'Population': case 'Athens': case 'Matter': return [c(0.7, 0.5, 1), c(0.45, 0.3, 0.85)];
      case 'Activity': case 'Home': return [c(1, 0.6, 0.2), c(0.95, 0.4, 0.1)];
      case 'Photos': return [c(1, 0.7, 0.3), c(0.9, 0.35, 0.6)];
      case 'Xtinction': return [P.Desk.gray(0.25), c(0, 0, 0)];
      default: return [c(0.4, 0.45, 0.95), c(0.6, 0.3, 0.85)];
    }
  };
  P.x.noteColors = P.x.noteColors || noteColors;

  /// SwiftUI doesn't leave one short word alone on the second line of a two-line text: it brings the word before
  /// it down too (the rule, and its 35% limit, as in parody-3.js's noOrphan: read off the app's pictures).
  const noOrphan = (text, o, max) => {
    const width = (s) => P.textWidth(s, o.size, o.weight);
    const lines = [[]];
    for (const word of String(text).split(' ')) {
      const line = lines[lines.length - 1];
      if (line.length && width(line.concat(word).join(' ')) > max) lines.push([word]); else line.push(word);
    }
    if (lines.length === 2 && lines[1].length === 1 && lines[0].length > 1 && width(lines[1][0]) < 0.35 * max) return lines[0].slice(0, -1).join(' ') + '\n' + lines[0][lines[0].length - 1] + ' ' + lines[1][0];
    return text;
  };

  const NoteBanner = (note, stage) => {
    const colors = noteColors(note.title);
    const sym = P.symbols[note.symbol] ? P.Sym(note.symbol, { size: 16, color: P.Desk.text(1) }) : null;
    return P.H({ align: 'top', spacing: 10, style: {
      position: 'absolute', left: Math.max(stage.size.width - 28 - 180, Math.min(stage.size.width / 2, 196)) + (1 - note.shown) * 420, top: 86, transform: 'translate(-50%, -50%)',
      width: Math.min(360, stage.size.width - 8), padding: 12, borderRadius: 16, background: P.dark ? P.white(0.16, 0.95) : P.white(1 - 0.16 * 0.5, 0.95),
      boxShadow: `inset 0 0 0 1px ${P.Desk.text(0.1)}, 0 4px 20px rgba(0,0,0,0.4)`, color: P.Desk.text(1), opacity: note.shown, webkitFontSmoothing: 'subpixel-antialiased' } },
      div({ width: 34, height: 34, borderRadius: 8, background: `linear-gradient(180deg, ${colors[0]}, ${colors[1]})`, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, sym),
      P.V({ align: 'leading', spacing: 2, style: { flex: '0 1 auto', minWidth: 0, maxWidth: 282 } },
        P.T(note.title, { size: 13, weight: 'semibold', style: { top: 0 } }),
        P.T(noOrphan(note.body, { size: 12 }, 282), { size: 12, color: P.sys('secondary'), style: { top: 0 } })),
      P.Spacer(0));
  };

  /// A line of text as wide as SwiftUI makes it (its width rounded up to a whole pixel, at 2 pixels per point),
  /// and a symbol likewise (to a whole point), so a row of them lands where the app's does.
  const snugText = (text, o) => {
    const node = P.T(text, Object.assign({ nowrap: true, style: { top: 0 } }, o));
    node.style.width = Math.ceil(P.textWidth(String(text), o.size, o.weight, o.design, o) * 2 - 0.001) / 2 + 'px';
    node.style.flex = 'none';
    return node;
  };
  const snugSym = (name, o) => {
    const [w, h] = P.symSize(name, o.size, o.weight);
    return div({ width: Math.ceil(w - 0.001), height: h, flex: 'none', display: 'flex', justifyContent: 'center' }, P.Sym(name, o));
  };

  const FakeMenuBar = (app, clock, width, sun, opacity = 1) => {
    // On a screen too narrow for all of it (a phone), what there's no room for is left out, the least missed first:
    // the Sun's countdown in words, the menus from the right, the Sun's charge. `rank`: when it goes (none: never).
    const wide = (node) => parseFloat(node.style.width) || 0;
    const left = [
      { node: snugSym('sparkle', { size: 13, weight: 'semibold' }) },
      { node: snugText(app, { size: 13, weight: 'bold' }) },
      ...['File', 'Edit', 'Spacetime', 'Window', 'Help'].map((m, n) => ({ node: snugText(m, { size: 13 }), rank: 6 - n })),
    ];
    const battery = sun ? [
      sun.left && { node: snugText(sun.left, { size: 11, opacity: 0.7 }), rank: 1 },
      sun.left && { node: snugSym('sun.max.fill', { size: 11, color: P.sys('yellow') }), rank: 7 },
      sun.left && { node: snugText(sun.percent + '%', { size: 12, digits: true }), rank: 7 },
      { node: snugSym(sun.percent > 87 ? 'battery.100' : sun.percent > 62 ? 'battery.75' : 'battery.50', { size: 15 }), rank: 8 },
    ].filter(Boolean) : [];
    const right = [{ node: snugSym('wifi', { size: 12 }), rank: 9 }, { node: snugText(clock, { size: 13, digits: true }) }];
    const needs = () => 32 + left.reduce((a, x) => a + wide(x.node) + 18, 0) + (battery.length ? battery.reduce((a, x) => a + wide(x.node) + 5, -5) + 18 : 0) + right.reduce((a, x) => a + wide(x.node) + 18, -18);
    for (let rank = 1; rank <= 9 && needs() > width; rank++) for (const list of [left, battery, right]) for (let n = list.length - 1; n >= 0; n--) if (list[n].rank === rank) list.splice(n, 1);
    const kids = [left.map((x) => x.node), P.Spacer()];
    if (battery.length) kids.push(P.H({ spacing: 5 }, battery.map((x) => x.node)));
    kids.push(right.map((x) => x.node));
    // (Its opacity goes to the background and to what's on it separately, as SwiftUI's does.)
    return div({ position: 'absolute', left: 0, top: 0, width, height: 26, background: P.rgb(0, 0, 0, 0.35 * opacity) },
      P.H({ spacing: 18, style: { width, height: 26, padding: '0 16px', color: P.white(1), webkitFontSmoothing: 'subpixel-antialiased', opacity: opacity >= 1 ? null : opacity } }, ...kids));
  };

  /// The menu under the menu bar's Wi-Fi symbol, at the one moment it's opened (1969: ARPANET's first four hosts).
  const WifiMenu = (P.x.WifiMenu = {
    known: ['UCLA', 'First message sent: “LO”. It crashed before “LOGIN”.'],
    others: ['SRI', 'UCSB', 'Utah'],
    width: 330,
    /// Which event it's opened at: the one that mentions the network.
    event: null,
    here: (i, k) => {
      if (!WifiMenu.event) {
        WifiMenu.event = [-1, -1];
        CP().chapters.forEach((c, ci) => c.events.forEach((e, ek) => { if (/ARPANET/.test(e.text)) WifiMenu.event = [ci, ek]; }));
      }
      return WifiMenu.event[0] === i && WifiMenu.event[1] === k;
    },
    /// The middle of the Wi-Fi symbol in a menu bar `width` wide showing `clock` (FakeMenuBar's own arithmetic).
    spot: (clock, width) => {
      const text = Math.ceil(P.textWidth(String(clock), 13, undefined, undefined, { size: 13, digits: true }) * 2 - 0.001) / 2;
      const sym = Math.ceil(P.symSize('wifi', 12)[0] - 0.001);
      return pt(width - 16 - text - 18 - sym / 2, 13);
    },
  });
  WifiMenu.searchText = ['Wi-Fi', 'Known Network', 'Other Networks'].concat(WifiMenu.known, WifiMenu.others);
  WifiMenu.view = (state, clock, width) => {
    const at = WifiMenu.spot(clock, width), w = WifiMenu.width;
    const ink = (a = 1) => (P.dark ? P.white(1, a) : P.white(0, a));
    const dot = (on) => div({ width: 26, height: 26, borderRadius: 13, flex: 'none', display: 'flex', alignItems: 'center', justifyContent: 'center', background: on ? P.sys('blue') : ink(0.14) },
      P.Sym('wifi', { size: 12, weight: 'semibold', color: on ? P.white(1) : ink(0.85) }));
    const label = (text) => P.T(text, { size: 11, weight: 'semibold', color: ink(0.5), nowrap: true, style: { padding: '6px 9px 3px' } });
    const rule = () => div({ height: 1, margin: '5px 9px', background: ink(0.12), flex: 'none' });
    const row = (name, detail, on, lit) => P.H({ spacing: 9, style: { padding: '4px 9px', borderRadius: 7, background: lit > 0 ? ink(0.1 * lit) : 'transparent' } },
      dot(on),
      P.V({ align: 'leading', spacing: 1, style: { flex: '1 1 0', minWidth: 0 } },
        P.T(name, { size: 13, color: ink(), nowrap: true }),
        detail ? P.T(detail, { size: 10.5, color: ink(0.55) }) : null),
      on ? P.Sym('checkmark', { size: 11, weight: 'semibold', color: ink(0.8) }) : null);
    return P.V({ spacing: 0, style: {
      position: 'absolute', left: Math.min(at.x - 22, width - w - 8), top: 26 + 3 - (1 - state.open) * 4, width: w, padding: 5, alignItems: 'stretch',
      borderRadius: 12, background: P.dark ? 'rgb(40, 40, 44)' : 'rgb(244, 244, 246)',
      boxShadow: `inset 0 0 0 0.5px ${ink(0.2)}, 0 10px 34px rgba(0, 0, 0, 0.45)`, color: ink(), opacity: state.open, webkitFontSmoothing: 'subpixel-antialiased' } },
      P.H({ spacing: 8, style: { padding: '5px 9px 4px' } },
        P.T('Wi-Fi', { size: 13, weight: 'bold', color: ink(), nowrap: true }), P.Spacer(0),
        div({ width: 32, height: 19, borderRadius: 10, background: P.sys('blue'), position: 'relative', flex: 'none' },
          div({ position: 'absolute', right: 1.5, top: 1.5, width: 16, height: 16, borderRadius: 8, background: '#fff', boxShadow: '0 1px 2px rgba(0,0,0,0.3)' }))),
      rule(),
      label('Known Network'),
      row(WifiMenu.known[0], WifiMenu.known[1], true, 0),
      rule(),
      label('Other Networks'),
      WifiMenu.others.map((name, n) => row(name, null, false, n === 0 ? state.hover : 0)));
  };

  /// A notice over the whole display, everything behind it dimmed and out of focus: as a phone shows when it's
  /// too hot to use. Here it's the planet, and it's too cold (the last ice age): the thermometer is nearly empty.
  const ShadeNotice = (shade, W, H) => {
    const scale = Math.max(0.75, Math.min(1.25, W / 1440));
    const cold = 'rgb(120, 190, 255)';
    const tube = 12 * scale, bulb = 26 * scale, tall = 74 * scale;
    const thermometer = div({ position: 'relative', width: bulb, height: tall + bulb * 0.72, flex: 'none' },
      div({ position: 'absolute', left: (bulb - tube) / 2, top: 0, width: tube, height: tall + bulb * 0.3, borderRadius: tube / 2, background: P.white(1, 0.92) }),
      div({ position: 'absolute', left: 0, bottom: 0, width: bulb, height: bulb, borderRadius: '50%', background: P.white(1, 0.92) }),
      div({ position: 'absolute', left: (bulb - tube) / 2 + 2.5 * scale, bottom: bulb * 0.5, width: tube - 5 * scale, height: tall * 0.16 + bulb * 0.3, background: cold }),
      div({ position: 'absolute', left: 2.5 * scale, bottom: 2.5 * scale, width: bulb - 5 * scale, height: bulb - 5 * scale, borderRadius: '50%', background: cold }));
    return div({ position: 'absolute', left: 0, top: 0, width: W, height: H, opacity: shade.shown, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center',
      // (No blur of what's behind: a web view's picture of itself, which is what a copied selection and a video are
      // made from, doesn't draw one. It's dimmed nearly all the way instead.)
      background: 'radial-gradient(120% 95% at 22% 100%, rgba(22, 60, 112, 0.93), rgba(7, 16, 38, 0.95) 58%, rgba(3, 6, 16, 0.96))',
      color: P.white(1), webkitFontSmoothing: 'subpixel-antialiased' },
      thermometer,
      div({ height: 26 * scale, flex: 'none' }),
      P.T(shade.title, { size: 40 * scale, weight: 'regular', color: P.white(1, 0.95), nowrap: true, style: { top: 0 } }),
      div({ height: 8 * scale, flex: 'none' }),
      P.T(shade.message, { size: 21 * scale, color: P.white(1, 0.95), align: 'center', style: { top: 0, maxWidth: 300 * scale, textAlign: 'center' } }),
      shade.button ? div({ marginTop: 30 * scale, flex: 'none', height: 44 * scale, padding: `0 ${26 * scale}px`, borderRadius: 22 * scale,
        background: 'rgba(120, 170, 255, 0.24)', display: 'flex', alignItems: 'center' },
        P.T(shade.button, { size: 17 * scale, color: P.white(1, 0.95), nowrap: true, style: { top: 0 } })) : null);
  };

  /// The screen saver, over the whole display (the menu bar and the cursor too): what a screen does when nothing
  /// has happened on it for long enough. An emblem crosses the dark at 45 degrees, turning back at each edge it
  /// meets and changing colour as it does, in the manner of a disc player left on with no disc in it. Where it is
  /// follows from `u` alone (how far through the event the history is), counted back from the one moment
  /// (`cornerAt`) at which it meets two edges at once: a corner, exactly, on a screen of any size.
  /// It turns back above the timeline's band rather than under it, so every edge it meets can be seen.
  /// `notes` is the notepad's window, which the layer draws in front of the dark (it says what all this is): the
  /// emblem passes over it, and the corner it lands in is one the notepad isn't in (the top right, where it leaves that free).
  /// [the dark, the emblem]: the layer puts the notepad between them.
  const ScreenSaver = (saver, stage, opacity, notes) => {
    const W = stage.size.width, H = stage.size.height, shown = saver.shown * opacity;
    const floor = H - Stage.hud(stage.screen.width) / stage.scale;
    // The emblem: a word in heavy slanted capitals, a disc seen nearly edge on under it, and a second word spaced out below.
    const lw = P.clamp(Math.min(W, H) * 0.26, 120, 220);
    // (The capitals lean out of their own width at the top right and stand a little over their height where they're
    // round: fitted to less than the emblem's width, in a line a little taller than they are, so no edge cuts them.)
    const big = (40 * lw * 0.96) / P.textWidth('BORING', 40, 'black', 'default', { italic: true }), small = lw * 0.088;
    const wordH = big * 0.78, discH = lw * 0.15, smallH = small * 1.05, gap = lw * 0.03;
    const lh = wordH + gap + discH + gap + smallH;
    const spread = (lw * 0.84 - P.textWidth('BILLION', small, 'heavy')) / 6;
    // How far it has yet to go, along each axis, before the corner (negative once it has been there): it covers
    // the same ground whatever the screen's shape, so it turns back about five times on the way.
    const X = W - lw, Y = floor - lh, cornerAt = 0.8;
    const pad = notes ? R(notes.center.x - notes.size.width / 2 - 8, notes.center.y - notes.size.height / 2 - 8, notes.size.width + 16, notes.size.height + 16) : null;
    const [right, bottom] = [[1, 0], [0, 0], [1, 1], [0, 1]].find(([r, b]) => !pad || !overlap(R(r * X, b * Y, lw, lh), pad)) || [1, 0];
    const left = 1.25 * (X + Y) * ((cornerAt - saver.u) / (cornerAt - 0.14));
    const fold = (s, m) => { const r = ((s % (2 * m)) + 2 * m) % (2 * m); return r <= m ? r : 2 * m - r; };
    const turns = (s) => Math.floor(s / X) + Math.floor(s / Y);
    const colors = ['blue', 'green', 'yellow', 'orange', 'red', 'pink', 'purple', 'cyan'];
    const n = left >= 0 ? turns(left) : -2 - turns(-left);
    const color = P.sys(colors[((n % colors.length) + colors.length) % colors.length]);
    const face = { fontFamily: P.family('default'), fontStyle: 'italic', whiteSpace: 'pre', color, flex: 'none' };
    const emblem = div({ position: 'absolute', left: right ? X - fold(left, X) : fold(left, X), top: bottom ? Y - fold(left, Y) : fold(left, Y), width: lw, height: lh, opacity: shown,
      display: 'flex', flexDirection: 'column', alignItems: 'center', gap },
      div(Object.assign({ fontSize: big, fontWeight: 900, lineHeight: wordH + 'px', height: wordH }, face), 'BORING'),
      div({ position: 'relative', width: lw * 0.94, height: discH, borderRadius: '50%', background: color, flex: 'none' },
        div({ position: 'absolute', left: '39%', top: '36%', width: '22%', height: '28%', borderRadius: '50%', background: '#000' })),
      div(Object.assign({ fontSize: small, fontWeight: 800, lineHeight: smallH + 'px', height: smallH, letterSpacing: spread, marginRight: -spread }, face, { fontStyle: 'normal' }), 'BILLION'));
    return [div({ position: 'absolute', left: 0, top: 0, width: W, height: H, background: P.rgb(0, 0, 0, 0.9 * shown) }),
      div({ position: 'absolute', left: 0, top: 0, width: W, height: H, overflow: 'hidden', pointerEvents: 'none' }, emblem)];
  };

  const FakeCursor = (wait, c, picture) => {
    // (A picture for a cursor, a cut-out in img/<name>.png: the point is just off its top left corner, so what it's on isn't covered.)
    if (picture) {
      return div({ position: 'absolute', left: c.x + 1, top: c.y - 2, width: 44, height: 44 * (254 / 345), backgroundImage: `url("${P.asset('img/' + picture + '.png')}")`,
        backgroundSize: '100% 100%', filter: 'drop-shadow(0 0 1px rgba(0,0,0,0.6)) drop-shadow(0 2px 4px rgba(0,0,0,0.55))' });
    }
    if (wait) {
      return div({ position: 'absolute', left: c.x + 8 - 11, top: c.y + 10 - 11, width: 22, height: 22, borderRadius: '50%',
        background: `conic-gradient(from 90deg, ${['red', 'orange', 'yellow', 'green', 'cyan', 'blue', 'purple', 'red'].map((n) => P.sys(n)).join(', ')})`,
        boxShadow: 'inset 0 0 0 0.5px rgba(0,0,0,0.4), 0 0 0 0.5px rgba(0,0,0,0.4), 0 0 4px rgba(0,0,0,0.33)' });
    }
    const [w, h] = P.symSize('cursorarrow', 22, 'regular');
    return div({ position: 'absolute', left: c.x + 8 - w / 2, top: c.y + 10 - h / 2, width: w, height: h,
      filter: 'drop-shadow(0 0 1px #000) drop-shadow(0 1px 3px rgba(0,0,0,0.5))' }, P.Sym('cursorarrow', { size: 22, color: P.white(1) }));
  };

  const BigBangDot = (u, size) => {
    const diag = Math.hypot(size.width, size.height);
    const grow = smooth(u, 0.3, 0.82);
    const r = 3 * Math.pow(diag / 3, grow);
    const cx = size.width / 2, cy = size.height / 2;
    const blur = 4 + 30 * grow;
    const kids = [];
    const o = smooth(u, 0.02, 0.14);
    if (o > 0) {
      const dot = (extra) => div(Object.assign({ position: 'absolute', left: cx - r, top: cy - r, width: 2 * r, height: 2 * r, borderRadius: '50%' }, extra));
      const body = `radial-gradient(circle ${r}px at center, ${P.white(1)} 0, ${P.rgb(1, 0.95, 0.7)} 33.333%, ${P.rgb(1, 0.6, 0.2)} 66.667%, ${P.rgb(0.9, 0.25, 0.1, 0)} 100%)`;
      if (2 * r <= 700) {
        kids.push(dot({ background: body, filter: `drop-shadow(0 0 ${blur}px #fff)`, opacity: o }));
      } else {
        // (Too big to blur cheaply, and the blur is small beside it: the white glow is the dot's own shape.)
        kids.push(full({ opacity: o },
          dot({ background: `radial-gradient(circle ${r}px at center, #fff 0, #fff 66.667%, rgba(255,255,255,0) 100%)` }),
          dot({ background: body })));
      }
    }
    const flash = smooth(u, 0.7, 0.82) * (1 - smooth(u, 0.85, 1));
    if (flash > 0) kids.push(full({ background: P.white(1, flash) }));
    return full({ overflow: 'hidden' }, ...kids);
  };

  const FogLayer = (fog, photons, stage) => {
    const kids = [];
    if (photons !== null && photons !== undefined) {
      const u = photons, w = stage.size.width, h = stage.size.height;
      const c = P.rgb(1, 0.95, 0.6, 0.9);
      for (let i = 0; i < 60; i++) {
        const hx = P.rnd(i, 20) * w, hy = P.rnd(i, 21) * h;
        const free = Math.max(0, u - 0.62) * 2600;
        const a = P.rnd(i, 22) * 2 * Math.PI;
        const x = hx + 18 * Math.sin(u * 90 + i) + free * Math.cos(a);
        const y = hy + 18 * Math.cos(u * 77 + i * 1.3) + free * Math.sin(a);
        if (x < -5 || y < -5 || x > w + 5 || y > h + 5) continue;
        kids.push(div({ position: 'absolute', left: x - 2.5, top: y - 2.5, width: 5, height: 5, borderRadius: '50%', background: c }));
      }
    }
    return full({ background: fog > 0 ? P.rgb(1, 0.6, 0.3, fog) : null, overflow: 'hidden' }, ...kids);
  };

  /// DesktopWindow, at win.center. Null when it's fully transparent (nothing would be drawn).
  const DesktopWindow = (P.desktopWindow = (win, stage) => {
    if (!(win.opacity > 0)) return null;
    const w = win.size.width, h = win.size.height;
    const snap = (v) => Math.round(v * 2) / 2;   // (to whole pixels, as SwiftUI places a view)
    // (isolation: what a window's content layers inside itself stays inside it, under any window in front.)
    const at = { position: 'absolute', isolation: 'isolate', left: snap(win.center.x - w / 2), top: snap(win.center.y - h / 2), width: w, height: h,
      transform: win.scale === 1 ? null : `scale(${win.scale})`, opacity: win.opacity >= 1 ? null : win.opacity };
    if (win.bare) {
      // (A bare window isn't clipped in the app: what's wider than it shows past its edges.)
      const inside = P.winContentView(win, stage);
      if (inside.style && inside.style.overflow === 'hidden') inside.style.overflow = 'visible';
      return P.el('div', { 'data-win': win.id, style: at }, inside);
    }
    const small = w < 150;
    const d = small ? 5 : 9, gap = small ? 3 : 6, pad = small ? 5 : 9;
    const lights = [P.rgb(1, 0.37, 0.34), P.rgb(1, 0.74, 0.18), P.rgb(0.16, 0.79, 0.25)].map((c, n) =>
      div({ position: 'absolute', left: pad + n * (d + gap), top: (22 - d) / 2, width: d, height: d, borderRadius: '50%', background: c }));
    const lead = small ? 26 : 50, trail = small ? 4 : 10;
    const room = Math.max(1, w - lead - trail);
    const title = P.T(win.title, { size: 11, weight: 'semibold', color: win.paper ? P.rgb(0, 0, 0, 0.7) : P.Desk.text(0.85), lineLimit: 1, minScale: small ? 0.55 : 0.8, fitWidth: room, style: { top: 0 } });
    // (A title that fits is as wide as SwiftUI makes it: up to a whole pixel.)
    const tw = P.textWidth(win.title, 11, 'semibold');
    if (tw <= room) { title.style.width = Math.min(room, Math.ceil(tw * 2 - 0.001) / 2) + 'px'; title.style.flex = 'none'; }
    const bar = div({ position: 'relative', height: 22, flex: 'none', background: win.paper ? P.white(0.9) : P.Desk.gray(0.22), webkitFontSmoothing: 'subpixel-antialiased' },
      lights,
      div({ position: 'absolute', left: lead, right: trail, top: 0, height: 22, display: 'flex', alignItems: 'center', justifyContent: 'center' }, title));
    const content = div({ width: w, height: Math.max(0, h - 22), flex: 'none', overflow: 'hidden', position: 'relative', display: 'flex',
      alignItems: win.paper ? 'flex-start' : 'center', justifyContent: 'center' }, P.winContentView(win, stage));
    const edge = win.dashed
      ? P.el('div', { style: { position: 'absolute', left: 0, top: 0, width: w, height: h, pointerEvents: 'none' },
        html: `<svg width="${w}" height="${h}" style="display:block"><rect x="0.5" y="0.5" width="${Math.max(0, w - 1)}" height="${Math.max(0, h - 1)}" rx="9.5" fill="none" stroke="${P.white(1, 0.35)}" stroke-width="1" stroke-dasharray="5 4"/></svg>` })
      : div({ position: 'absolute', left: 0, top: 0, width: w, height: h, borderRadius: 10, border: `1px solid ${P.Desk.text(0.14)}`, pointerEvents: 'none' });
    const style = Object.assign(at, { display: 'flex', flexDirection: 'column', borderRadius: 10, overflow: 'hidden',
      background: win.paper ? P.rgb(1, 0.99, 0.95) : win.dashed ? P.white(0.06, 0.5) : P.Desk.gray(0.12) });
    if (win.dashed || win.glow) {
      // (See-through: the shadow is of what's drawn, not of the box.)
      style.overflow = null;
      const inner = div({ width: w, height: h, display: 'flex', flexDirection: 'column', borderRadius: 10, overflow: 'hidden', background: style.background, position: 'relative' }, bar, content, edge);
      style.background = null;
      style.filter = win.glow ? `drop-shadow(0 0 24px ${win.glow})` : 'drop-shadow(0 5px 10px rgba(0,0,0,0.45))';
      return P.el('div', { 'data-win': win.id, style }, inner);
    }
    style.boxShadow = '0 5px 20px rgba(0,0,0,0.45)';
    return P.el('div', { 'data-win': win.id, style }, bar, content, edge);
  });

  /// WindowContentView: what's inside a window (below the title bar), filling it.
  P.winContentView = (win, stage) => {
    const content = win.content || {}, a = content.args || [];
    const w = win.size.width, h = win.bare ? win.size.height : Math.max(0, win.size.height - 22);
    const white = P.white;
    switch (content.case) {
      case 'symbol': {
        const [big, small, color] = a;
        return P.V({ spacing: 4, style: { padding: '0 6px', maxWidth: '100%' } },
          P.T(big, { size: 30, weight: 'bold', design: 'rounded', color, nowrap: true }),
          small !== null && small !== undefined ? P.T(small, { size: 10, color: white(1, 0.6), lineLimit: 1, minScale: 0.7, fitWidth: Math.max(1, w - 12) }) : null);
      }
      case 'particle': {
        const [letter, color] = a;
        return P.Z({},
          circle(34, { background: `radial-gradient(circle 22px at center, ${color} 2px, ${alpha(color, 0.2)} 22px)`, filter: `drop-shadow(0 0 8px ${color})` }),
          P.T(letter, { size: 15, weight: 'bold', design: 'rounded', color: white(1), nowrap: true }));
      }
      case 'star': {
        const color = a[0];
        return circle(68, { background: `radial-gradient(circle 34px at center, ${white(1)} 0, ${color} 17px, ${alpha(color, 0)} 34px)`, filter: `drop-shadow(0 0 14px ${color})` });
      }
      case 'galaxy': return centered({ background: '#000' }, X('GalaxyDrawing', a[0], false));
      case 'dwarfGalaxy': return centered({ background: '#000' }, X('GalaxyDrawing', a[0], true));
      case 'cloud': {
        const core = a[0];
        const canvas = P.Canvas(w, h, (ctx, cw, ch) => {
          for (let i = 0; i < 70; i++) {
            const r = 10 + P.rnd(i, 30) * 40;
            const cx = P.rnd(i, 31) * cw, cy = P.rnd(i, 32) * ch;
            ctx.fillStyle = P.rgb(0.5 + 0.3 * P.rnd(i, 33), 0.32, 0.45 + 0.3 * P.rnd(i, 34), 0.18);
            ctx.beginPath(); ctx.arc(cx, cy, r, 0, 2 * Math.PI); ctx.fill();
          }
        }, { position: 'absolute', left: 0, top: 0, filter: 'blur(6px)' });
        return centered({ background: P.rgb(0.08, 0.05, 0.08) }, canvas,
          core > 0 ? circle(80 * core, { position: 'relative', background: `radial-gradient(circle ${40 * core}px at center, ${white(1)} 0, ${P.sys('yellow')} 50%, ${P.sys('orange', 0)} 100%)` }) : null);
      }
      case 'sun':
        return centered({ background: '#000' },
          div({ position: 'absolute', left: '50%', top: '50%', width: 200, height: 62, marginLeft: -100, marginTop: -31, borderRadius: '50%', border: `10px solid ${P.rgb(0.9, 0.6, 0.3, 0.5)}`, filter: 'blur(3px)' }),
          circle(96, { position: 'relative', background: `radial-gradient(circle 48px at center, ${white(1)} 0, ${P.rgb(1, 0.85, 0.3)} 16px, ${P.sys('orange')} 32px, ${P.sys('orange', 0)} 48px)`, filter: `drop-shadow(0 0 20px ${P.sys('orange')})` }));
      case 'planet': {
        const color = a[0];
        return circle(22, { background: `radial-gradient(circle 14px at 35% 35%, ${color} 1px, ${alpha(color, 0.6)} 14px)` });
      }
      case 'elements':
        return P.V({ align: 'leading', spacing: 8, style: { padding: 14, width: '100%' } },
          bare(X('ElementBar', 'Hydrogen', 0.75, P.rgb(0.95, 0.45, 0.4))),
          bare(X('ElementBar', 'Helium', 0.25, P.rgb(0.95, 0.75, 0.3))),
          bare(X('ElementBar', 'Lithium', 0.002, P.sys('pink'), 'trace')));
      case 'periodic': return div({ padding: 10, width: '100%', height: '100%' }, X('PeriodicTable', a[0]));
      case 'text':
        return P.V({ spacing: 2 },
          P.T(a[0], { size: 28, weight: 'bold', digits: true, color: white(1), nowrap: true }),
          P.T(a[1], { size: 11, color: white(1, 0.6), nowrap: true }));
      case 'darkMatter': return P.T("(you can't see me)", { size: 10, italic: true, color: white(1, 0.3), nowrap: true });
      case 'artifact': return foreign('P.artifactView', P.artifactView, [a[0], a[1], a[2] || null, [w, h]]);  // (the room it has: the views lay out in that, as in the app)
      case 'earthBirth': return V('earthBirth', a[0], [w, h]);   // (its Canvas is the size of the room it has)
      case 'weather11': return V('earlyWeather', a[0], a[1]);
      case 'map': return V('dioramaMap', a[0], a[1], a[2], w, h);
      case 'gadget': return V('dioramaGadget', a[0], a[1], a[2], w, h);
      case 'dialog': return V('earlyDialog', a[0], a[1]);
      case 'setup': return V('setupAssistant', a[0], a[1], a[2]);
      case 'notes': return X('NotesContent', a[0], a[1], a[2]);
      case 'monitor': return X('MonitorContent', a[0]);
      case 'chart':
        switch (a[0]) {
          case 'population': return X('ChartContent', a[1]);
          case 'mammals': return X('MammalPie', 2026 - a[1]);
          case 'elements': return X('UniverseContents', a[1]);
          case 'climate': return X('ClimateContent', a[1]);
          case 'compute': return X('ComputeTracker', 2026 - a[1]);
          default: return placeholder('chart ' + a[0]);
        }
      case 'event': {
        const [symbol, label, accent] = a;
        return P.H({ spacing: 10, style: { padding: '0 12px', width: '100%' } },
          div({ width: 34, display: 'flex', justifyContent: 'center', flex: 'none' }, P.Sym(symbol, { size: 24, color: accent })),
          P.T(label, { size: 11.5, weight: 'medium', color: white(1, 0.9), lineLimit: 3 }),
          P.Spacer(0));
      }
      case 'earth': {
        const [cool, oceans] = a;
        const ball = (c0, c1, o) => circle(140, { position: 'absolute', left: 0, top: 0, opacity: o, background: `radial-gradient(circle 80px at 40% 40%, ${c0} 4px, ${c1} 80px)` });
        return centered({ background: '#000' },
          div({ position: 'relative', width: 140, height: 140, filter: `drop-shadow(0 0 16px ${P.sys('orange', 0.6 * (1 - cool))})` },
            circle(140, { position: 'absolute', left: 0, top: 0, background: `radial-gradient(circle 80px at 40% 40%, ${P.rgb(1, 0.85, 0.4)} 4px, ${P.rgb(0.95, 0.35, 0.1)} 42px, ${P.rgb(0.4, 0.08, 0.05)} 80px)` }),
            ball(P.rgb(0.45, 0.38, 0.32), P.rgb(0.22, 0.18, 0.16), cool),
            ball(P.rgb(0.3, 0.6, 0.95), P.rgb(0.08, 0.2, 0.5), oceans * 0.9)));
      }
      default: return placeholder(String(content.case));
    }
  };
  /// (A row another file made, at its own height.)
  const bare = (node) => { if (node.style && node.style.height === '100%') node.style.height = ''; return node; };

  /// SceneLayer. `opacity` is the layer's own (a chapter giving way to the next): SwiftUI applies an opacity to
  /// each thing in a stack separately, not to the stack as one picture, so where things overlap more of the
  /// layer shows than the number says. The same is done here: every part of the layer gets the opacity itself.
  const SceneLayer = (P.sceneLayer = (frame, stage, clock, sun, opacity = 1) => {
    const W = stage.size.width, H = stage.size.height;
    const kids = [];
    const tail = [];
    // The screen saver has the notepad in front of it. Where the notepad is in front of everything anyway (the app's
    // layout) it just stays as it is while the rest goes dark; where it's under the desk's windows (a small screen)
    // it comes forward as the dark does: a second one fades in over the saver, and once that's whole the one in
    // its usual place, now covered by it, isn't drawn (so its text is on the page once, for a search to find).
    const lift = frame.saver && frame.saver.shown > 0 ? (stage.compact ? Math.min(1, 3 * frame.saver.shown) : 1) : 0;
    const lifted = (w) => (lift >= 1 && w.id === 'notes' ? Object.assign({}, w, { opacity: 0 }) : w);
    /// (A name for P.morph to know a thing by, which isn't a window or a picture and so has none of its own.)
    const named = (name, node) => { node.setAttribute('data-key', name); return node; };
    if (frame.black > 0) kids.push(full({ background: P.rgb(0, 0, 0, frame.black) }));
    if (frame.plasma > 0) {
      const r = Math.max(W, H) * 0.7;
      kids.push(full({ opacity: frame.plasma, background: `radial-gradient(circle ${r}px at center, ${P.rgb(1, 0.75, 0.35)} 0, ${P.rgb(0.9, 0.3, 0.1)} 50%, ${P.rgb(0.35, 0.05, 0.05)} 100%)` }));
    }
    if (frame.cmb > 0) kids.push(P.el('div', { class: texture('cmb'), style: { position: 'absolute', left: 0, top: 0, width: '100%', height: '100%', opacity: frame.cmb * 0.85 } }));
    if (frame.stars > 0) kids.push(P.el('div', { class: texture('starfield'), style: { position: 'absolute', left: 0, top: 0, width: '100%', height: '100%', opacity: frame.stars } }));
    if (frame.today > 0) kids.push(full({ opacity: frame.today, background: diagonal([P.rgb(0.16, 0.2, 0.45), P.rgb(0.45, 0.3, 0.6), P.rgb(0.95, 0.55, 0.4)], W, H) }));
    if (frame.bubbleFog > 0) {
      kids.push(softCanvas(W, H, (ctx, w, h) => {
        ctx.fillStyle = P.rgb(0.08, 0.09, 0.14, frame.bubbleFog);
        ctx.fillRect(0, 0, w, h);
        ctx.globalCompositeOperation = 'destination-out';
        for (const b of frame.bubbles) {
          const c = b[0], r = b[1];
          if (!(r > 0)) continue;
          const g = ctx.createRadialGradient(c.x, c.y, 0, c.x, c.y, r);
          g.addColorStop(0, 'rgba(0,0,0,1)'); g.addColorStop(0.5, 'rgba(0,0,0,1)'); g.addColorStop(1, 'rgba(0,0,0,0)');
          ctx.fillStyle = g;
          ctx.beginPath(); ctx.arc(c.x, c.y, r, 0, 2 * Math.PI); ctx.fill();
        }
        ctx.globalCompositeOperation = 'source-over';
      }));
    }
    if (frame.gradient && frame.gradient.length) kids.push(full({ opacity: frame.gradientAlpha, background: diagonal(frame.gradient.map(css), W, H) }));
    // (A picture and the shade over it, so windows and text stand out: two things, each with the opacity.)
    const picture = (name, o) => {
      kids.push(P.Img(name, { style: { position: 'absolute', left: 0, top: 0, width: W, height: H, opacity: o >= 1 ? null : o } }));
      kids.push(full({ background: P.rgb(0, 0, 0, 0.18), opacity: o >= 1 ? null : o }));
    };
    if (frame.wallpaperBefore && frame.wallpaperMix < 1) picture(frame.wallpaperBefore, 1);
    if (frame.wallpaper) {
      const o = frame.gradientAlpha * frame.wallpaperMix;
      if (o > 0) picture(frame.wallpaper, o);
    }
    if (frame.emblem && !frame.wallpaper && P.symbols[frame.emblem]) {
      const c = stage.p(0.5, 0.5), [ew, eh] = P.symSize(frame.emblem, 300);
      kids.push(P.Sym(frame.emblem, { size: 300, color: P.white(1, 0.05), style: { position: 'absolute', left: c.x - ew / 2, top: c.y - eh / 2 } }));
    }
    // On a small screen the notepad and the monitors go under the desk's windows (over the globe and its gadget).
    const panel = (w) => stage.compact && (w.id === 'notes' || w.id === 'monitor' || w.id === 'population' || w.id === 'compute' || w.id === 'mammals');
    const globe = (w) => w.id === 'map' || w.id === 'gadget' || w.id === 'climate';
    // (In a window narrower than the app's screen the desk's windows crowd the globe: it goes under them there,
    // being the one that's always on the desk. At the app's size the order is the app's.)
    if (W < 1400) {
      for (const w of frame.windows) if (!onTop(w) && globe(w)) kids.push(DesktopWindow(w, stage));
      for (const w of frame.windows) if (panel(w)) kids.push(DesktopWindow(lifted(w), stage));
      for (const w of frame.windows) if (!onTop(w) && !globe(w)) kids.push(DesktopWindow(w, stage));
    } else for (const w of frame.windows) if (!onTop(w)) kids.push(DesktopWindow(w, stage));
    if (frame.fog > 0 || (frame.photons !== null && frame.photons !== undefined)) kids.push(FogLayer(frame.fog, frame.photons, stage));
    for (const r of frame.rings) {
      const c = r[0], rad = r[1], a = r[2];
      kids.push(div({ position: 'absolute', left: c.x - rad - 3, top: c.y - rad - 3, width: 2 * rad + 6, height: 2 * rad + 6, borderRadius: '50%',
        border: `6px solid ${P.white(1, 0.7 * a)}`, filter: 'blur(3px)' }));
    }
    if (frame.bios !== null && frame.bios !== undefined) { const n = V('biosBoot', frame.bios, W, H); Object.assign(n.style, { position: 'absolute', left: '0px', top: '0px' });
      // (Under the Big Bang, which grows over it; gone once that has covered the whole screen.)
      if (frame.bang !== null && frame.bang !== undefined) n.style.opacity = String(1 - smooth(frame.bang, 0.76, 0.82));
      kids.push(n); }
    if (frame.bang !== null && frame.bang !== undefined) kids.push(BigBangDot(frame.bang, stage.size));
    if (frame.impact !== null && frame.impact !== undefined) { const n = X('ImpactStreak', frame.impact, stage); Object.assign(n.style, { position: 'absolute', left: '0px', top: '0px' }); kids.push(n); }
    if (frame.frost > 0) kids.push(full({ opacity: frame.frost, background: diagonal([P.rgb(0.85, 0.93, 1), P.white(1), P.rgb(0.75, 0.88, 1)], W, H) }));
    if (frame.redFlash > 0) kids.push(full({ background: P.sys('red', frame.redFlash) }));
    if (frame.flash > 0) kids.push(full({ background: P.white(1, frame.flash) }));
    for (const w of frame.windows) if (onTop(w) && !panel(w)) kids.push(DesktopWindow(lifted(w), stage));
    if (frame.shade && frame.shade.shown > 0) kids.push(ShadeNotice(frame.shade, W, H));
    if (frame.note && frame.note.shown > 0) kids.push(NoteBanner(frame.note, stage));
    if (frame.menu * opacity > 0) tail.push(named('menu', FakeMenuBar(frame.app, clock, W, sun, frame.menu * opacity)));
    if (frame.wifi && frame.wifi.open > 0 && frame.menu * opacity > 0) { const n = WifiMenu.view(frame.wifi, clock, W); n.style.opacity = frame.wifi.open * opacity; tail.push(n); }
    if (frame.cursor) kids.push(named('cursor', FakeCursor(frame.waitCursor, frame.cursor, frame.cursorPicture)));
    if (opacity < 1) {
      for (const k of kids) if (k) k.style.opacity = (k.style.opacity === '' ? 1 : parseFloat(k.style.opacity)) * opacity;
    }
    // (The menu bar goes under the cursor.)
    const cursor = frame.cursor ? kids.pop() : null;
    // (Laid out in the desk's own points, and shown at the stage's scale: bigger than life on a big screen.)
    const notes = lift > 0 ? frame.windows.find((w) => w.id === 'notes') || null : null;
    const [saver, emblem] = frame.saver && frame.saver.shown * opacity > 0 ? ScreenSaver(frame.saver, stage, opacity, notes) : [null, null];
    const front = notes ? DesktopWindow(Object.assign({}, notes, { opacity: notes.opacity * lift * opacity }), stage) : null;
    // What's in front of what is said with a z-index on each thing, not by their order on the page (data-stack), so
    // P.morph never has to move or remake one as others come, go and change places: a window stays the node it is
    // from when it opens to when it closes. (Remade or moved, Safari draws its pictures afresh, a moment late for a
    // big one: Cambréon GO's blinked each time a window near it came or went.)
    const all = [...kids, ...tail, cursor, saver, front, emblem].filter(Boolean);
    all.forEach((node, z) => { node.style.zIndex = z; });
    // (isolation: the numbers count among this layer's own things only, not against another layer's or the page's.)
    return P.el('div', { 'data-stack': '', style: { position: 'absolute', isolation: 'isolate', left: 0, top: 0, width: W, height: H, overflow: 'hidden',
      transform: stage.scale === 1 ? null : `scale(${stage.scale})`, transformOrigin: stage.scale === 1 ? null : '0 0' } }, all);
  });

  /// CosmicScene: the make-believe desktop at prologue position `position`, in a width x height box.
  P.sceneView = (position, width, height) => {
    const stage = Stage([width, height]);
    const { index: i, u } = CP().locate(position);
    const clock = CP().clock(position);
    const sun = CP().sunBattery(position);
    const chapters = CP().chapters, starts = CP().starts;
    const layers = [];
    const layer = (frame, opacity, whole) => {
      if (!(opacity > 0)) return;
      // (`whole`: faded as one picture, not thing by thing. A layer's things lie over one another, its black ground
      // under them all: each at half strength over another scene darkens it, where the layer at half strength is
      // just half way between the two. Two scenes with the same background then dissolve without a flicker.)
      if (whole) { const node = SceneLayer(frame, stage, clock, sun, 1); if (opacity < 1) node.style.opacity = String(opacity); layers.push(node); return; }
      layers.push(SceneLayer(frame, stage, clock, sun, Math.min(1, opacity)));
    };
    if (chapters[i].isGap) {
      const last = CP().lastHistoryChapter;
      layer(Scenes.frame(last, 1, starts[last + 1] - 0.001, stage), 1 - smooth(u, 0.1, 0.6));
      layer(Scenes.today(stage), smooth(u, 0.4, 1));
    } else {
      const now = Scenes.frame(i, u, position, stage);
      // One scene dissolves into the next: the chapter before into this one, or within a chapter of several scenes
      // (Scenes.parts), the scene before into this. Only what's behind the windows does, and the windows that are
      // in one and not the other: a window that's in both (the Setup Assistant, the notes) stays as it is now, whole,
      // where a dissolve would show it twice over, see-through, at two different moments.
      const dissolve = (before, k) => {
        const was = new Set(before.windows.map((w) => w.id)), is = new Set(now.windows.map((w) => w.id));
        const only = (windows, cursor) => Object.assign(SceneFrame(), { black: 0, menu: 0, windows }, cursor ? { cursor: now.cursor, waitCursor: now.waitCursor, cursorPicture: now.cursorPicture } : {});
        layer(Object.assign({}, before, { windows: [], cursor: null }), 1);
        layer(Object.assign({}, now, { windows: now.windows.filter((w) => !was.has(w.id)), cursor: null }), k, true);
        layer(only(before.windows.filter((w) => !is.has(w.id)), false), 1 - k, true);
        layer(only(now.windows.filter((w) => was.has(w.id)), true), 1);
      };
      const fade = Math.min(0.15, 1.6 / chapters[i].length);
      const part = Scenes.parts(i) ? Scenes.partAt(i, position) : null;
      const within = part && part.index > 0 ? Math.min(0.15 * part.length, 1.6) : 0;
      if (i > 0 && u < fade && !chapters[i - 1].isGap && !chapters[i - 1].isEarth && !Scenes.carriesOn(i)) {
        dissolve(Scenes.frame(i - 1, 1, starts[i] - 0.001, stage), u / fade);
      } else if (within > 0 && position - part.start < within) {
        const at = part.start - 0.001;
        dissolve(Scenes.frame(i, CP().locate(at).u, at, stage), (position - part.start) / within);
      } else {
        layer(now, 1);
      }
    }
    return P.el('div', { class: 'cosmic-scene', 'aria-label': chapters[i].title, style: { position: 'relative', width, height, overflow: 'hidden', background: '#000' } }, ...layers);
  };

  /// For tests: the windows on the desk at `p` (not the notepad, monitor and charts), bottom to top.
  const install = () => {
    if (!P.CP) return false;
    P.CP.deskWindows = (p, size) => {
      const { index: i, u } = P.CP.locate(p);
      const stage = Stage(size), z = stage.scale;
      return Scenes.frame(i, u, p, stage).windows.filter((w) => !onTop(w)).map((w) => {
        const sw = w.size.width * w.scale, sh = w.size.height * w.scale;
        return { id: w.id, rect: R((w.center.x - sw / 2) * z, (w.center.y - sh / 2) * z, sw * z, sh * z), opacity: w.opacity };
      });
    };
    return true;
  };
  if (!install() && P.loaded) P.loaded.then(install);
})();
