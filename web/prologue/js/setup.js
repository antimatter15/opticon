// CosmicSetup.swift: the universe's first nine billion years as a new Mac's Setup Assistant.
// P.Setup is `enum SetupAssistant` (same member names); P.views.setupAssistant is SetupAssistantView.
(function () {
  const P = window.P, { V, H, Z, Sym, Spacer, div, smooth } = P;
  /// P.T, moved by (dx, dy) points where the app's pixel rounding puts the text elsewhere. (P.T itself lifts text by half a point.)
  /// (The system font's medium and semibold are 510 and 590 on its weight axis, not CSS's 500 and 600: the letters are a hair narrower.)
  const WEIGHT = { medium: 510, semibold: 590 };
  const T = (text, o = {}) => { const n = P.T(text, o); n.style.top = '0px'; if (WEIGHT[o.weight]) n.style.fontWeight = WEIGHT[o.weight]; if (o.dy !== undefined) n.dataset.dy = o.dy; return n; };
  const Desk = P.Desk;
  const BLUE = [0.04, 0.48, 1];
  const blue = (a = 1) => P.rgb(BLUE[0], BLUE[1], BLUE[2], a);
  const SIZE = [660, 480];

  // ---- the pages' static tables (each page struct's `static let`s)
  const Quick = {
    looking: 'Looking for nearby universes…', none: 'No other universes found.',
    small: 'This universe will be associated with itself. Its matter, energy and information will be stored locally, since there is nowhere else to put them.',
    how: 'See how your data is conserved…',
  };
  Quick.strings = [Quick.looking, Quick.none, Quick.small, Quick.how];

  const Forces = {
    tiles: [
      { symbol: 'arrow.down.to.line', name: 'Gravity', does: 'holds planets, stars and galaxies together', when: 'separate from 10⁻⁴³ s', at: 0.14 },
      { symbol: 'link', name: 'Strong', does: 'holds quarks and nuclei together', when: 'separate from 10⁻³⁶ s', at: 0.34 },
      { symbol: 'arrow.triangle.2.circlepath', name: 'Weak', does: 'lets one particle turn into another', when: 'separate from 10⁻¹² s', at: 0.56 },
      { symbol: 'bolt.fill', name: 'Electromagnetic', does: 'light, chemistry and everything you can touch', when: 'separate from 10⁻¹² s', at: 0.56 },
    ],
    caption: 'All four have separated by a trillionth of a second after the start.',
  };

  const DisplayOptions = {
    names: ['Larger Text', 'Default', 'More Space'],
    caption: 'More Space: everything is now at least 10²⁶ times bigger. That took 10⁻³² seconds. Tiny ripples were scaled up too, and will grow into galaxies.',
  };

  const Antimatter = {
    options: ['Keep matter only', 'Keep antimatter only', 'Keep both, and let them sort it out'],
    done: 'Done. For every billion pairs destroyed, one particle of matter was left over. Those leftovers are everything there will ever be.',
  };

  const head = (s) => ['head', s], text = (s) => ['text', s], formula = (s) => ['formula', s], row = (a, b) => ['row', a, b];
  const Terms = {
    lines: [
      head('STANDARD MODEL OF PARTICLE PHYSICS: LICENCE AGREEMENT'),
      text('IMPORTANT: BY EXISTING IN THIS UNIVERSE YOU AGREE TO THE FOLLOWING TERMS.'),
      head('1. Symmetry'),
      text('The licensed forces follow the gauge group SU(3) × SU(2) × U(1). The last two are supplied joined together and come apart during setup.'),
      head('2. The Lagrangian'),
      formula('ℒ = −¼ F_{μν}F^{μν} + iψ̄D̸ψ + ψ̄_{i} y_{ij} ψ_{j} φ + h.c. + |D_{μ}φ|^{2} − V(φ)'),
      text('Everything that happens is this, applied repeatedly.'),
      head('3. Particles supplied'),
      row('Quarks', 'up, down, charm, strange, top, bottom'),
      row('Leptons', 'electron, muon, tau, and a neutrino for each'),
      row('Force carriers', 'photon, 8 gluons, W⁺, W⁻, Z'),
      row('Mass', '1 Higgs boson'),
      text('Three generations of matter are supplied. Only the first is needed for everyday use.'),
      head('4. Confinement'),
      text('Quarks are licensed in groups of three, or as a quark with an antiquark. They may not be used individually. Attempting to remove one creates more quarks.'),
      head('5. Conservation'),
      text('Energy, momentum, angular momentum and electric charge are conserved. No refunds.'),
      head('6. Constants (CODATA 2022). Set at the factory; no reason is given.'),
      row('c', '299 792 458 m/s (exact)'),
      row('h', '6.626 070 15 × 10⁻³⁴ J s (exact)'),
      row('e', '1.602 176 634 × 10⁻¹⁹ C (exact)'),
      row('k', '1.380 649 × 10⁻²³ J/K (exact)'),
      row('G', '6.674 30(15) × 10⁻¹¹ m³ kg⁻¹ s⁻²'),
      row('α⁻¹', '137.035 999 177(21)'),
      row('mₑ', '9.109 383 7139(28) × 10⁻³¹ kg'),
      row('mₚ', '1.672 621 925 95(52) × 10⁻²⁷ kg'),
      row('mₚ/mₑ', '1836.152 673 426(32)'),
      row('ε₀', '8.854 187 8188(14) × 10⁻¹² F/m'),
      row('R∞', '10 973 731.568 157(12) m⁻¹'),
      head('7. Exclusions'),
      text('Gravity is not covered by this agreement. Nor are dark matter, dark energy, or the reason there is more matter than antimatter. Neutrinos are stated to have no mass; this is known to be wrong.'),
      head('8. Term'),
      text('This agreement is effective from 10⁻¹² seconds and cannot be terminated.'),
    ],
    height: 702, box: 178,
  };
  Terms.searchText = Terms.lines.map((l) => (l[0] === 'row' ? `${l[1]} = ${l[2]}` : l[1]));

  const Picture = {
    details: [
      ['Taken', '380,000 years after the start, at about 3,000 K'],
      ['Now', 'stretched by the expansion from orange light to microwaves: 2.7 K'],
      ['Evenness', 'the same in every direction to 1 part in 100,000'],
      ['Those speckles', 'slightly denser spots: the seeds of every galaxy'],
      ['First opened', '1965, by Penzias and Wilson in New Jersey, who first blamed pigeons in the antenna'],
    ],
  };

  const Look = {
    options: [
      { name: 'Light', note: 'Unavailable: no light sources found', lit: 'Now available: the first stars are on' },
      { name: 'Dark', note: 'Nothing shines for the next 100 million years', lit: 'Still most of the universe' },
      { name: 'Auto', note: 'Switches to Light when there are stars', lit: 'Switches back to Dark when the last star goes out' },
    ],
    caption: 'Dark matter (five times the ordinary kind) keeps running in the background, pulling the gas into clumps.',
    stars: "The first stars are pure hydrogen and helium, tens to hundreds of times the Sun's mass, and gone in a few million years. Their explosions make the first heavy elements.",
    dawn: 0.56,
  };
  Look.strings = Look.options.flatMap((o) => [o.name, o.note, o.lit]).concat([Look.caption, Look.stars]);

  const Transparency = { toggle: 'Reduce transparency' };

  const Location = { strings: ['Milky Way', 'Oldest stars forming now. Some of them are still shining.', 'Accuracy: within 50,000 light-years'] };

  const Merge = {
    from: 'Gaia-Enceladus', to: 'Milky Way',
    moving: 'Transferring stars…',
    done: 'Done: its last big merger. The new stars keep their old orbits, long and backwards, which is how the merger was found in 2018.',
    next: 'Next transfer: Andromeda, in a few billion years (probably).',
  };
  Merge.strings = [Merge.from, 'dwarf galaxy', Merge.to, Merge.moving, Merge.done, Merge.next];

  const Update = {
    notes: [
      ['Carbon, nitrogen', 'from red giants'],
      ['Oxygen, silicon, calcium', 'from giant stars that explode'],
      ['Iron', 'mostly from white dwarfs that explode'],
      ['Gold, platinum, uranium', 'from neutron stars that collide'],
    ],
    cells: (() => {
      const out = [[0, 0], [0, 17]];
      for (let r = 1; r <= 2; r++) { out.push([r, 0], [r, 1]); for (let c = 12; c <= 17; c++) out.push([r, c]); }
      for (let r = 3; r <= 6; r++) for (let c = 0; c <= 17; c++) out.push([r, c]);
      return out;
    })(),
  };

  const Storage = {
    parts: [
      { name: 'Dark energy', note: '68%', share: 0.68, color: () => P.rgb(0.55, 0.4, 0.95) },
      { name: 'Dark matter', note: '27%', share: 0.27, color: () => P.white(0.45) },
      { name: 'Everything else', note: '5%: stars, gas, planets, you', share: 0.05, color: () => blue() },
    ],
    caption: "System Data can't be deleted, moved or identified. The dark energy has just taken over, and is pushing everything apart faster and faster.",
  };

  const Stars = {
    rows: [
      { name: 'Blue giant', life: 'lasts 3 million years', color: P.rgb(0.55, 0.7, 1) },
      { name: 'White star', life: '1 billion years', color: P.white(0.92) },
      { name: 'Yellow dwarf', life: '10 billion years, steady', color: P.rgb(1, 0.85, 0.35) },
      { name: 'Orange dwarf', life: '30 billion years', color: P.rgb(1, 0.6, 0.3) },
      { name: 'Red dwarf', life: 'trillions of years; flares', color: P.rgb(0.95, 0.35, 0.3) },
    ],
    caption: 'Yellow dwarf: one of thousands of stars born together in the same cloud. Its siblings have since drifted off.',
  };

  const Family = {
    planets: [
      { name: 'Mercury', size: 14, color: [0.6, 0.6, 0.6] }, { name: 'Venus', size: 20, color: [0.9, 0.8, 0.55] }, { name: 'Earth', size: 21, color: [0.3, 0.6, 1] },
      { name: 'Mars', size: 16, color: [0.9, 0.4, 0.25] }, { name: 'Jupiter', size: 46, color: [0.85, 0.7, 0.5] },
      { name: 'Saturn', size: 40, color: [0.92, 0.82, 0.55] }, { name: 'Uranus', size: 30, color: [0.55, 0.85, 0.9] },
      { name: 'Neptune', size: 29, color: [0.35, 0.45, 0.95] },
    ],
    strings: ['Organizer', 'Invited', 'Inner: rock and metal', 'Outer: gas and ice', 'Nothing much crosses between the two halves afterwards.'],
  };

  // ---- enum SetupAssistant
  const page = (kind, chapter, event, symbol, title, body, more) => {
    const p = Object.assign({ kind, chapter, event, from: 0, symbol, tint: blue(), title, body, link: null, back: 'Back', next: 'Continue', viaLink: false, extra: [] }, more);
    Object.defineProperty(p, 'searchText', { enumerable: true, get() { return ['Setup Assistant', p.title, p.body].concat(p.extra, [p.link, p.back, p.next].filter((s) => s)); } });
    return p;
  };
  const pages = [
    page('quick', 1, 0, 'sparkle.magnifyingglass', 'Quickly Set Up Universe',
      'Bring your previous universe near this one to copy its laws, constants and contents. Make sure it is updated to the latest version of physics.',
      { link: 'Not now', viaLink: true, extra: Quick.strings }),
    page('forces', 1, 0, 'atom', 'Forces',
      "Forces let the contents of your universe act on each other. It came with one. As it cools, that one separates into four; you can't customize them later.",
      { from: 0.5, extra: Forces.tiles.flatMap((x) => [x.name, x.does, x.when]).concat([Forces.caption]) }),
    page('display', 1, 1, 'display', 'Display',
      "Choose how much room your universe has. You can't change this later.", { extra: DisplayOptions.names.concat([DisplayOptions.caption]) }),
    page('antimatter', 1, 2, 'square.and.arrow.down.on.square.fill', 'Migration Assistant',
      "Matter and antimatter were made in almost equal amounts, and they can't be stored together. How do you want to transfer your contents?",
      { extra: Antimatter.options.concat([Antimatter.done]) }),
    page('terms', 1, 3, 'doc.plaintext.fill', 'Terms and Conditions',
      'Please read the Standard Model carefully. By continuing, your universe agrees to be bound by it.',
      { back: 'Disagree', next: 'Agree', extra: Terms.searchText }),
    page('picture', 3, 0, 'camera.fill', 'Take a Picture for Your Universe',
      'The first atoms have formed, the fog of loose electrons has cleared, and light can travel at last. Hold still.',
      { link: "This picture can't be retaken", extra: Picture.details.map((d) => `${d[0]}: ${d[1]}`) }),
    page('look', 4, 0, 'circle.lefthalf.filled', 'Choose Your Look',
      'Select an appearance for your universe.', { extra: Look.strings }),
    page('transparency', 6, 0, 'eye.fill', 'Transparency',
      'Starlight is stripping the electrons back off the hydrogen between the galaxies. Space is turning clear, this time for good.',
      { extra: [Transparency.toggle] }),
    page('location', 7, 0, 'location.fill', 'Enable Location Services',
      'Allow your universe to work out where you are. A street address will be available in about 13 billion years.',
      { link: 'About Location Services & Privacy…', extra: Location.strings }),
    page('merge', 7, 1, 'square.and.arrow.down.on.square.fill', 'Migration Assistant',
      'Transfer the stars of another galaxy to this one.', { next: 'Merge', extra: Merge.strings }),
    page('update', 8, 0, 'gearshape.2.fill', 'Software Update',
      'Elements 2.0 is available for your universe. It is made inside stars and delivered when they die.',
      { tint: P.white(0.5), next: 'Install', extra: Update.notes.map((n) => `${n[0]}: ${n[1]}`) }),
    page('storage', 8, 1, 'internaldrive.fill', 'Storage',
      'Your universe is almost full of System Data.', { tint: P.white(0.5), link: 'Manage…', extra: Storage.parts.map((p) => `${p.name} ${p.note}`).concat([Storage.caption]) }),
    page('star', 9, 0, 'sun.max.fill', 'Select Your Star',
      'A cloud of gas and dust left by nine billion years of earlier stars is ready to collapse.',
      { tint: P.sys('orange'), extra: Stars.rows.map((r) => `${r.name}: ${r.life}`).concat([Stars.caption]) }),
    page('family', 9, 2, 'person.2.fill', 'Set Up Family Sharing',
      'Jupiter joined first, within a few million years, and is the organizer. It divides the family in two.',
      { extra: Family.planets.map((p) => p.name).concat(Family.strings) }),
    page('finishing', 9, 3, 'globe.americas.fill', 'Setting Up Your Planet…',
      "This may take a hundred million years. Don't turn off your star.", { from: 0.35, back: '', next: '' }),
  ];

  const chapters = [1, 9];
  Object.assign(chapters, { lower: 1, upper: 9, lowerBound: 1, upperBound: 9, contains: (i) => i >= 1 && i <= 9 });

  /// How many events come before (chapter, event) in the chapters it runs through.
  const ordinal = (chapter, event) => {
    let n = 0;
    for (let i = chapters.lower; i <= chapters.upper; i++) if (i < chapter) n += P.data.chapters[i].events.length;
    return n + event;
  };
  let startsCache = null;
  const starts = () => startsCache || (startsCache = pages.map((p) => ordinal(p.chapter, p.event) + p.from));

  const at = (chapter, event, lu) => {
    const s = starts(), x = ordinal(chapter, event) + lu;
    let index = 0;
    for (let i = s.length - 1; i >= 0; i--) if (s[i] <= x) { index = i; break; }
    const end = index + 1 < s.length ? s[index + 1] : ordinal(chapters.upper + 1, 0);
    return { index, t: Math.min(1, Math.max(0, (x - s[index]) / (end - s[index]))) };
  };

  const searchText = (chapter, event) => {
    const out = [];
    for (let i = at(chapter, event, 0).index; i <= at(chapter, event, 0.999).index; i++) out.push(...pages[i].searchText);
    return out;
  };

  const pressed = (t) => t > 0.9 && t < 0.97;

  const cursor = (index, t) => {
    const target = (p) => (p.viaLink ? [52, SIZE[1] - 25] : [SIZE[0] - 60, SIZE[1] - 25]);
    const rest = [SIZE[0] * 0.8, SIZE[1] * 0.84];
    const from = index > 0 ? target(pages[index - 1]) : rest;
    const a = smooth(t, 0, 0.16), b = pages[index].next === '' ? 0 : smooth(t, 0.74, 0.88);
    const mid = [from[0] + (rest[0] - from[0]) * a, from[1] + (rest[1] - from[1]) * a];
    const to = target(pages[index]);
    return [mid[0] + (to[0] - mid[0]) * b, mid[1] + (to[1] - mid[1]) * b];
  };

  /// A stable pseudo-random number in 0..<1 (64-bit wrapping arithmetic, as Swift's).
  const M64 = (1n << 64n) - 1n;
  const noiseCache = new Map();
  const noise = (i, salt) => {
    const key = i * 4096 + salt;
    let v = Number.isInteger(key) ? noiseCache.get(key) : undefined;
    if (v !== undefined) return v;
    let z = (BigInt(i) * 7919n + BigInt(salt) * 104729n + 4321n + 0x9E3779B97F4A7C15n) & M64;
    z = ((z ^ (z >> 30n)) * 0xBF58476D1CE4E5B9n) & M64;
    z = ((z ^ (z >> 27n)) * 0x94D049BB133111EBn) & M64;
    z ^= z >> 31n;
    v = Number(z % 100000n) / 100000;
    if (Number.isInteger(key) && salt >= 0 && salt < 4096 && noiseCache.size < 200000) noiseCache.set(key, v);
    return v;
  };

  P.Setup = { chapters, size: SIZE, blue: blue(), pages, at, searchText, pressed, cursor, noise };

  // ---- small helpers of this file
  /// Text + Text: runs with their own weight and colour in one paragraph. parts: [[text, {weight, color}], …]
  const Runs = (parts, o) => T(parts.map(([s, r]) => P.el('span', { style: { fontWeight: r && r.weight ? WEIGHT[r.weight] || P.weight(r.weight) : null, color: r && r.color } }, s)), o);
  /// A view with .overlay(shape.strokeBorder(color, lineWidth)): the border drawn inside, on top.
  const border = (color, width, radius) => div({ position: 'absolute', inset: 0, border: `${width}px solid ${color}`, borderRadius: radius, pointerEvents: 'none' });
  const center = (style, ...kids) => div(Object.assign({ display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, style), ...kids);

  /// .opacity(a) on a view with several things in it. SwiftUI fades each of them separately (the ones behind show
  /// through the ones in front), where CSS opacity fades the group as one picture: so the opacity goes into every
  /// colour instead, and onto the leaves that are pictures.
  const fade = (node, a) => {
    if (a >= 1) return node;
    const scale = (str) => str.replace(/rgba?\(([^)]+)\)/g, (_, inner) => { const c = inner.split(',').map(Number); return `rgba(${c[0]},${c[1]},${c[2]},${+((c.length > 3 ? c[3] : 1) * a).toFixed(4)})`; });
    if (!node.style.color) node.style.color = Desk.text();
    for (const el of [node, ...node.querySelectorAll('*')]) {
      if (el.nodeName === 'CANVAS' || el.classList.contains('img')) { el.style.opacity = (el.style.opacity === '' ? 1 : +el.style.opacity) * a; continue; }
      for (const k of ['color', 'backgroundColor', 'borderColor', 'boxShadow', 'backgroundImage', 'filter']) if (el.style[k] && el.style[k].includes('rgb')) el.style[k] = scale(el.style[k]);
    }
    return node;
  };
  /// .scaleEffect(s): put on after the pixels have been found (see `snap`).
  const scaled = (s, node) => { if (s !== 1) node.dataset.scale = s; return node; };

  // ---- shared parts
  const SetupButton = (label, { main = false, pressed = false, dim = false } = {}) =>
    center({ position: 'relative', height: 26, minWidth: 68, padding: '0 14px', borderRadius: 6, background: main && pressed ? blue() : P.dark ? P.white(0.2999) : Desk.gray(0.3) },   // (0.3 of 255 is 76.5: the app's comes out as 76.)
      T(label, { size: 12.5, color: main && pressed ? '#fff' : Desk.text(dim ? 0.3 : 1), nowrap: true }),
      border(Desk.text(0.12), 1, 6));

  const SetupSpinner = (t, size = 16) => P.Canvas(size, size, (ctx, w, h) => {
    const n = 8, phase = Math.trunc(t * 90) % n;
    ctx.lineCap = 'round'; ctx.lineWidth = w * 0.11;
    for (let k = 0; k < n; k++) {
      const a = (k / n) * 2 * Math.PI - Math.PI / 2;
      ctx.beginPath();
      ctx.moveTo(w / 2 + Math.cos(a) * w * 0.22, h / 2 + Math.sin(a) * h * 0.22);
      ctx.lineTo(w / 2 + Math.cos(a) * w * 0.46, h / 2 + Math.sin(a) * h * 0.46);
      ctx.strokeStyle = Desk.text(0.15 + (0.7 * ((k - phase + n) % n)) / n);
      ctx.stroke();
    }
  });

  const SetupBar = (value, width, tint = blue()) =>
    div({ position: 'relative', width, height: 6, flex: 'none', borderRadius: 3, background: Desk.text(0.14) },
      div({ position: 'absolute', left: 0, top: 0, height: 6, width: Math.max(0, width * Math.min(1, value)), borderRadius: 3, background: tint }));

  const SetupBox = (content) => div({ position: 'relative', flex: 'none', background: Desk.gray(0.05), borderRadius: 6, overflow: 'hidden' }, content, border(Desk.text(0.2), 1, 6));

  const SetupCard = (selected, content) => div({ position: 'relative', flex: 'none', borderRadius: 8, overflow: 'hidden' }, content, border(selected ? blue() : Desk.text(0.18), selected ? 3 : 1, 8));

  const setupCaption = (s, opacity) => T(s, { size: 11.5, color: Desk.text(0.6), align: 'center', opacity, style: { maxWidth: 480 } });

  // ---- the pages
  const widgets = {};

  widgets.quick = (t) => V({ spacing: 6, style: { alignSelf: 'stretch', height: '100%' } },
    Spacer(),
    H({ spacing: 9 },
      t < 0.6 ? SetupSpinner(t) : Sym('xmark.circle.fill', { color: Desk.text(0.4) }),
      T(t < 0.6 ? Quick.looking : Quick.none, { size: 14 })),
    Spacer(),
    Sym('person.2.fill', { size: 15, color: blue() }),
    T(Quick.small, { size: 10.5, color: Desk.text(0.55), align: 'center', style: { maxWidth: 440 } }),
    T(Quick.how, { size: 10.5, color: blue() }));

  widgets.forces = (t) => V({ spacing: 12 },
    H({ spacing: 12 }, Forces.tiles.map((tile) => {
      const on = smooth(t, tile.at, tile.at + 0.1);
      return scaled(0.94 + 0.06 * on, fade(V({ spacing: 5, style: { position: 'relative', width: 132, height: 132, padding: '10px 7px', borderRadius: 9, background: Desk.gray(0.04) } },
        center({ height: 30 }, Sym(tile.symbol, { size: 24, weight: 'light' })),
        T(tile.name, { size: 12.5, weight: 'semibold' }),
        T(tile.does, { size: 9.5, color: Desk.text(0.6), align: 'center' }),
        Spacer(),
        T(tile.when, { size: 9.5, weight: 'medium', color: blue() }),
        border(Desk.text(0.14), 1, 9)), 0.22 + 0.78 * on));
    })),
    setupCaption(t < 0.14 ? 'One unified force, for now.' : Forces.caption));

  widgets.display = (t) => {
    const chosen = t < 0.22 ? 1 : 2;
    const swell = smooth(t, 0.28, 0.75);
    return V({ spacing: 12 },
      H({ spacing: 16 }, [0, 1, 2].map((k) => V({ spacing: 6 },
        SetupCard(k === chosen, P.Canvas(150, 96, (ctx, w, h) => {
          const cells = k === 0 ? 3.0 : k === 1 ? 6 : 12 + 60 * swell;
          const step = w / cells;
          ctx.beginPath();
          for (let x = step; x < w; x += step) { ctx.moveTo(x, 0); ctx.lineTo(x, h); }
          for (let y = step; y < h; y += step) { ctx.moveTo(0, y); ctx.lineTo(w, y); }
          ctx.strokeStyle = blue(0.55); ctx.lineWidth = 0.6; ctx.stroke();
        }, { background: Desk.gray(0.04) })),
        T(DisplayOptions.names[k], { size: 12, weight: k === chosen ? 'semibold' : 'regular' })))),
      setupCaption(DisplayOptions.caption, smooth(t, 0.3, 0.42)));
  };

  const group = (x) => Math.round(x).toLocaleString('en-US', { maximumFractionDigits: 0 });

  widgets.antimatter = (t) => {
    const fill = smooth(t, 0.22, 0.72);
    return V({ align: 'leading', spacing: 9, style: { width: 400 } },
      Antimatter.options.map((o, k) => H({ spacing: 8 },
        center({ position: 'relative', width: 15, height: 15, borderRadius: '50%', background: k === 2 ? blue() : Desk.gray(0.04) },
          k === 2 ? null : border(Desk.text(0.3), 1, '50%'),
          k === 2 ? div({ width: 6, height: 6, borderRadius: '50%', background: '#fff' }) : null),
        T(o, { size: 13 }))),
      fade(V({ align: 'leading', spacing: 6, style: { paddingTop: 10, alignSelf: 'stretch' } },
        SetupBar(fill, 400),
        T(fill < 1 ? `Resolving conflicts… ${group(Math.round(1e9 * fill))} pairs annihilated` : Antimatter.done, { size: 11.5, digits: true, color: Desk.text(0.7) })), smooth(t, 0.16, 0.24)));
  };

  /// math(_:size:) of CosmicArtifacts.swift: serif italic, with _x / _{…} subscripts and ^x / ^{…} superscripts.
  const math = (s, size) => {
    const out = [];
    let rest = s;
    const run = (str) => { if (str) out.push(P.el('span', null, str)); };
    for (;;) {
      const i = rest.search(/[_^]/);
      if (i < 0) break;
      run(rest.slice(0, i));
      const sub = rest[i] === '_';
      let after = rest.slice(i + 1), piece;
      const close = after.indexOf('}');
      if (after[0] === '{' && close >= 0) { piece = after.slice(1, close); after = after.slice(close + 1); }
      else { const ch = Array.from(after)[0] || ''; piece = ch; after = after.slice(ch.length); }
      out.push(P.el('span', { style: { fontSize: size * 0.62, verticalAlign: (sub ? -size * 0.22 : size * 0.38) + 'px', lineHeight: 0 } }, piece));
      rest = after;
    }
    run(rest);
    return T(out, { size, design: 'serif', italic: true, nowrap: true, dy: -0.375 });
  };

  widgets.terms = (t) => {
    const s = smooth(t, 0.08, 0.8);
    const scroll = Math.round((Terms.height - Terms.box) * s * 2) / 2;
    const knob = (Terms.box * Terms.box) / Terms.height;
    return SetupBox(div({ position: 'relative', width: 520, height: Terms.box, overflow: 'hidden' },
      V({ align: 'leading', spacing: 5, style: { position: 'absolute', left: 0, top: 0, width: 520, height: Terms.height, padding: '9px 12px', transform: `translateY(${-scroll}px)`, webkitFontSmoothing: 'auto' } },
        Terms.lines.map((l, k) => {
          if (l[0] === 'head') return T(l[1], { size: 10.5, weight: 'bold', style: { marginTop: k === 0 ? 0 : 5 } });
          if (l[0] === 'text') return T(l[1], { size: 10.5 });
          if (l[0] === 'formula') return center({ alignSelf: 'stretch', padding: '3px 0' }, math(l[1], 13));
          return H({ spacing: 0 }, div({ width: 96, flex: 'none' }, T(l[1], { size: 10.5, weight: 'medium' })), T(l[2], { size: 10.5, digits: true }));
        })),
      div({ position: 'absolute', right: 3, top: 3 + (Terms.box - 6 - knob) * s, width: 5, height: knob, borderRadius: 2.5, background: Desk.text(0.3) })));
  };

  widgets.picture = (t) => {
    const taken = t >= 0.36;
    return H({ spacing: 22 },
      center({ position: 'relative', width: 150, height: 150, borderRadius: '50%', overflow: 'hidden' },
        taken
          ? P.Img('cmb', { style: { position: 'absolute', inset: 0, transform: 'scale(1.5)' } })
          : [div({ position: 'absolute', inset: 0, background: `radial-gradient(circle 90px at center, ${P.rgb(1, 0.8, 0.45)}, ${P.rgb(0.9, 0.4, 0.15)})` }),
            T(t < 0.12 ? '3' : t < 0.24 ? '2' : '1', { size: 44, weight: 'bold', design: 'rounded', color: P.white(1, 0.9), dy: 0.2 })],
        div({ position: 'absolute', inset: 0, background: '#fff', opacity: smooth(t, 0.33, 0.36) * (1 - smooth(t, 0.36, 0.48)) }),
        border(Desk.text(0.25), 2, '50%')),
      V({ align: 'leading', spacing: 5, style: { width: 330 } },
        Picture.details.map((d, k) => Runs([[d[0] + ': ', { weight: 'semibold' }], [d[1], { color: Desk.text(0.75) }]],
          { size: 11.5, opacity: smooth(t, 0.42 + 0.07 * k, 0.48 + 0.07 * k) }))));
  };

  widgets.look = (t) => {
    const lit = t >= Look.dawn;
    const chosen = t < 0.08 ? -1 : lit ? 0 : 1;
    return V({ spacing: 12 },
      H({ align: 'top', spacing: 16 }, [0, 1, 2].map((k) => V({ spacing: 5 },
        SetupCard(k === chosen, fade(center({ position: 'relative', width: 150, height: 92, background: k === 2 ? `linear-gradient(90deg, ${P.white(0.92)} 50%, ${P.white(0.1)} 50%)` : P.white(k === 0 ? 0.92 : 0.1) },
          div({ width: 84, height: 50, borderRadius: 4, background: P.white(k === 0 ? 1 : k === 1 ? 0.22 : 0.5), boxShadow: '0 1px 6px rgba(0,0,0,0.3)' }),
          k === 0 && !lit ? Sym('nosign', { size: 30, color: P.white(0.45), style: { position: 'absolute', left: '50%', top: '50%', transform: 'translate(-50%, -50%)' } }) : null), k === 0 && !lit ? 0.6 : 1)),
        T(Look.options[k].name, { size: 12, weight: k === chosen ? 'semibold' : 'regular' }),
        center({ width: 150 }, T(lit ? Look.options[k].lit : Look.options[k].note, { size: 10, color: Desk.text(0.55), align: 'center' }))))),
      setupCaption(lit ? Look.stars : Look.caption, smooth(t, 0.16, 0.24) * (lit ? smooth(t, Look.dawn, Look.dawn + 0.06) : 1 - smooth(t, Look.dawn - 0.05, Look.dawn))));
  };

  widgets.transparency = (t) => {
    const off = smooth(t, 0.06, 0.1), fill = smooth(t, 0.1, 0.5);
    return V({ spacing: 14 },
      H({ style: { position: 'relative', width: 400, height: 40, padding: '0 12px', borderRadius: 8, background: Desk.gray(0.05) } },
        T(Transparency.toggle, { size: 13 }),
        Spacer(),
        div({ display: 'flex', alignItems: 'center', justifyContent: off > 0.5 ? 'flex-start' : 'flex-end', flex: 'none', width: 38, height: 22, padding: 2, borderRadius: 11, background: off > 0.5 ? Desk.text(0.2) : blue() },
          div({ width: 18, height: 18, borderRadius: '50%', background: '#fff', boxShadow: '0 1px 2px rgba(0,0,0,0.25)' })),
        border(Desk.text(0.14), 1, 8)),
      fade(V({ spacing: 5, style: { width: 400 } },
        SetupBar(fill, 400),
        T(fill < 1 ? `Clearing the fog… about ${Math.round((850 * (1 - fill)) / 10) * 10} million years remaining` : 'Clear. Light can now cross the universe.',
          { size: 11.5, digits: true, color: Desk.text(0.65) })), smooth(t, 0.08, 0.12)));
  };

  /// A galaxy of dots: a bright middle and two arms.
  const SetupGalaxy = (width, height, { arms = true, turn = 0, style } = {}) => P.Canvas(width, height, (ctx, w, h) => {
    const cx = w / 2, cy = h / 2;
    const R = Math.min(w, h * 1.7) / 2;
    for (let k = 0, n = arms ? 420 : 90; k < n; k++) {
      const f = noise(k, 11);
      let a = noise(k, 12) * 2 * Math.PI, d = Math.pow(f, 1.6);
      if (arms && k % 4 !== 0) {
        a = (k % 2 === 0 ? 0 : Math.PI) + f * 5 + (noise(k, 13) - 0.5) * 0.7 + turn;
        d = 0.12 + 0.88 * f;
      }
      const x = cx + Math.cos(a) * d * R, y = cy + Math.sin(a) * d * R * 0.55;
      const r = 0.5 + 0.9 * noise(k, 14);
      ctx.fillStyle = P.rgb(0.8 + 0.2 * f, 0.85, 1 - 0.3 * f, 0.35 + 0.6 * (1 - d));
      ctx.beginPath(); ctx.arc(x, y, r, 0, 2 * Math.PI); ctx.fill();
    }
    const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, R * 0.2);
    g.addColorStop(0, 'rgba(255,255,255,0.9)'); g.addColorStop(0.5, P.rgb(1, 0.9, 0.7, 0.4)); g.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = g;
    ctx.beginPath(); ctx.ellipse(cx, cy, R * 0.2, R * 0.12, 0, 0, 2 * Math.PI); ctx.fill();
  }, style);

  widgets.location = (t) => {
    const drop = smooth(t, 0.15, 0.3);
    return H({ spacing: 18 },
      center({ position: 'relative', width: 250, height: 134, background: '#000', borderRadius: 8, overflow: 'hidden' },
        SetupGalaxy(250, 134, { turn: t * 0.6, style: { opacity: 0.4 + 0.6 * smooth(t, 0, 0.5) } }),
        div({ position: 'absolute', left: '50%', top: '50%', transform: `translate(-50%, -50%) translate(46px, ${-4 - 40 * (1 - drop)}px)`, opacity: drop, filter: 'drop-shadow(0 0 2px #000)' },
          Sym('mappin', { size: 26, color: P.sys('red') })),
        border(Desk.text(0.2), 1, 8)),
      fade(V({ align: 'leading', spacing: 5, style: { width: 220 } },
        T(Location.strings[0], { size: 15, weight: 'semibold' }),
        T(Location.strings[1], { size: 11.5, color: Desk.text(0.7) }),
        T(Location.strings[2], { size: 11.5, color: Desk.text(0.7) })), smooth(t, 0.25, 0.35)));
  };

  widgets.merge = (t) => {
    const fill = smooth(t, 0.15, 0.7);
    return V({ spacing: 10 },
      H({ spacing: 14 },
        V({ spacing: 3 },
          div({ width: 70, height: 56, background: '#000', borderRadius: 7, overflow: 'hidden' }, SetupGalaxy(70, 56, { arms: false, style: { opacity: 1 - 0.8 * fill } })),
          T(Merge.from, { size: 11.5, weight: 'medium' }),
          T('dwarf galaxy', { size: 10, color: Desk.text(0.55) })),
        H({ spacing: 5 }, [0, 1, 2, 3, 4].map((k) => div({ width: 5, height: 5, borderRadius: '50%', background: blue(), opacity: fill < 1 ? 0.25 + 0.75 * (Math.trunc(t * 60) % 5 === k ? 1 : 0) : 0.25 }))),
        V({ spacing: 3 },
          div({ width: 150, height: 86, background: '#000', borderRadius: 7, overflow: 'hidden' }, SetupGalaxy(150, 86, { turn: t })),
          T(Merge.to, { size: 11.5, weight: 'medium' }))),
      V({ spacing: 5, style: { width: 440 } },
        SetupBar(fill, 440),
        T(fill < 1 ? Merge.moving : Merge.done, { size: 11.5, color: Desk.text(0.7), align: 'center' }),
        T(Merge.next, { size: 11, color: Desk.text(0.5), opacity: smooth(t, 0.74, 0.82) })));
  };

  const roundRect = (ctx, x, y, w, h, r) => {
    ctx.beginPath();
    ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r); ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  };

  widgets.update = (t) => {
    const fill = smooth(t, 0.12, 0.85);
    const lit = 3 + Math.trunc((Update.cells.length - 3) * fill);
    return V({ spacing: 10 },
      H({ spacing: 20 },
        P.Canvas(234, 91, (ctx, width, height) => {
          const w = width / 18, h = height / 7;
          Update.cells.forEach(([r, c], n) => {
            ctx.fillStyle = n < 3 ? P.sys('orange') : n < lit ? blue() : Desk.text(0.12);
            roundRect(ctx, c * w + 0.75, r * h + 0.75, w - 1.5, h - 1.5, 1.5);
            ctx.fill();
          });
        }),
        V({ align: 'leading', spacing: 5, style: { width: 270 } },
          T("What's new", { size: 11.5, weight: 'semibold' }),
          Update.notes.map((n) => Runs([['• ' + n[0], { weight: 'medium' }], [', ' + n[1], { color: Desk.text(0.65) }]], { size: 11.5 })))),
      V({ spacing: 5, style: { width: 440 } },
        SetupBar(fill, 440),
        T(fill < 1 ? `Installing element ${Math.min(92, 3 + Math.trunc(89 * fill))} of 92…` : '92 elements installed. Updates continue for as long as stars die.',
          { size: 11.5, digits: true, color: Desk.text(0.65) })));
  };

  widgets.storage = (t) => {
    const grow = smooth(t, 0.08, 0.5);
    return V({ spacing: 11 },
      V({ align: 'leading', spacing: 5, style: { width: 540 } },
        H({ style: { alignSelf: 'stretch' } },
          T('Universe', { size: 12.5, weight: 'semibold' }),
          Spacer(),
          T('System Data: 95%', { size: 11.5, color: Desk.text(0.6) })),
        // (An HStack in a GeometryReader: when its parts and the gaps add up to more than the width, it sticks out on the right.)
        div({ position: 'relative', width: 540, height: 20, flex: 'none' },
          div({ position: 'absolute', left: 0, top: 0, height: 20, minWidth: 540, display: 'flex', gap: 1, background: Desk.text(0.12), borderRadius: 5, overflow: 'hidden' },
            Storage.parts.map((p, k) => div({ flex: 'none', width: 540 * p.share * (k === 2 ? 1 : grow), background: p.color() })),
            div({ flex: '1 1 0' }))),
        H({ spacing: 16 }, Storage.parts.map((p) => H({ spacing: 5 },
          div({ width: 8, height: 8, borderRadius: '50%', background: p.color(), flex: 'none' }),
          Runs([[p.name + ' ', { weight: 'medium' }], [p.note, { color: Desk.text(0.6) }]], { size: 11, nowrap: true }))))),
      setupCaption(Storage.caption, smooth(t, 0.4, 0.55)));
  };

  widgets.star = (t) => {
    const chosen = Math.min(2, Math.trunc(t / 0.13));
    return V({ spacing: 11 },
      SetupBox(V({ spacing: 0, style: { width: 360 } }, Stars.rows.map((r, k) =>
        H({ spacing: 8, style: { alignSelf: 'stretch', height: 21, padding: '0 9px', color: k === chosen ? '#fff' : Desk.text(), background: k === chosen ? blue() : null } },
          div({ width: 9, height: 9, borderRadius: '50%', background: r.color, border: '0.5px solid rgba(0,0,0,0.25)', flex: 'none' }),
          T(r.name, { size: 12 }),
          Spacer(),
          T(r.life, { size: 11, opacity: 0.75 }))))),
      setupCaption(Stars.caption, smooth(t, 0.34, 0.46)));
  };

  widgets.family = (t) => V({ spacing: 9 },
    H({ align: 'bottom', spacing: 0 }, Family.planets.map((p, k) => {
      const organizer = k === 4;
      const shown = organizer ? smooth(t, 0.05, 0.15) : smooth(t, 0.3 + 0.04 * k, 0.38 + 0.04 * k);
      const c = p.color;
      return [
        k === 4 ? div({ width: 1, height: 96, margin: '0 7px', background: Desk.text(0.25), opacity: smooth(t, 0.2, 0.3), flex: 'none' }) : null,
        fade(V({ spacing: 4, style: { width: 62, height: 96 } },
          Spacer(),
          div({ position: 'relative', width: p.size, height: p.size, flex: 'none', borderRadius: '50%', background: P.rgb(c[0], c[1], c[2], organizer ? 1 : 0.25) },
            P.Canvas(p.size, p.size, (ctx, w, h) => {
              // (The dashes are drawn one by one, from three o'clock round by six, as the app's circle is.)
              const r = w / 2 - 0.6, around = 2 * Math.PI * r;
              ctx.strokeStyle = P.rgb(c[0], c[1], c[2]); ctx.lineWidth = 1.2;
              for (let d = 0; d < (organizer ? 1 : around); d += 5.5) {
                ctx.beginPath(); ctx.arc(w / 2, h / 2, r, d / r, organizer ? 2 * Math.PI : Math.min(d + 3, around) / r); ctx.stroke();
              }
            })),
          T(p.name, { size: 10.5, weight: organizer ? 'semibold' : 'regular', nowrap: true }),
          T(organizer ? Family.strings[0] : Family.strings[1], { size: 9, color: organizer ? blue() : Desk.text(0.5), nowrap: true })), shown),
      ];
    })),
    H({ spacing: 0, style: { opacity: smooth(t, 0.22, 0.32) } },
      center({ width: 248 }, T(Family.strings[2], { size: 11, weight: 'medium', color: Desk.text(0.65) })),
      center({ width: 263 }, T(Family.strings[3], { size: 11, weight: 'medium', color: Desk.text(0.65) }))),
    setupCaption(Family.strings[4], smooth(t, 0.5, 0.62)));

  widgets.finishing = (t) => div({ paddingBottom: 30 }, SetupSpinner(t, 28));

  // ---- landing on the app's pixels
  /// SwiftUI measures a Text to whole pixels (half points; the width of its widest line, counting the space
  /// a wrapped line ends with), lays everything out with those sizes, and then puts each leaf's box on the
  /// nearest pixel; lines are centred (or not) inside that box, wherever that falls. WebKit lays text out in
  /// boxes as wide as their container and draws where the arithmetic lands. So once a window is built, it is
  /// laid out here (out of sight), every text is given the width the app gives it, and each leaf is moved
  /// onto the pixel the app would choose. Without this, lines sit up to half a pixel off and look blurred
  /// against the app's.
  let host = null;
  /// How much lower WebKit draws a line of this size in its box than SwiftUI does, in points.
  const DY = { 9.5: -0.5, 10: -0.5, 10.5: -0.5, 11.5: -0.5 };
  const near = (x) => Math.round(x * 2 + 1e-4) / 2;
  const up = (x) => Math.ceil(x * 2 - 1e-3) / 2;
  const snap = (root) => {
    if (!document.body) return root;
    if (!host) host = P.el('div', { style: { position: 'fixed', left: 0, top: 0, width: 0, height: 0, overflow: 'visible', visibility: 'hidden', pointerEvents: 'none' } });
    document.body.appendChild(host);
    host.appendChild(root);
    const range = document.createRange();
    const texts = [...root.querySelectorAll('.t')].filter((el) => !el.style.textOverflow);
    const lines = (el) => {
      range.selectNodeContents(el);
      const by = [];
      for (const r of range.getClientRects()) {
        const b = by.find((l) => Math.abs(l.top - r.top) < 3);
        if (b) { b.left = Math.min(b.left, r.left); b.right = Math.max(b.right, r.right); } else by.push({ top: r.top, left: r.left, right: r.right });
      }
      return by;
    };
    // It doesn't leave a word alone on a paragraph's last line: the last two words stay together.
    let measured = texts.map(lines);
    let again = false;
    texts.forEach((el, i) => {
      const node = el.lastChild && el.lastChild.nodeType === 1 ? el.lastChild.lastChild : el.lastChild;
      if (measured[i].length < 2 || !node || node.nodeType !== 3) return;
      const text = node.data, at = text.lastIndexOf(' ');
      if (at <= 0) return;
      range.setStart(node, at + 1); range.setEnd(node, at + 2 > text.length ? text.length : at + 2);
      const last = range.getBoundingClientRect();
      range.setStart(node, at - 1); range.setEnd(node, at);
      const before = range.getBoundingClientRect();
      if (last.top > before.top + 3) { node.data = text.slice(0, at) + ' ' + text.slice(at + 1); again = true; }
    });
    if (again) measured = texts.map(lines);
    const room = texts.map((el) => el.getBoundingClientRect().width);
    texts.forEach((el, i) => {
      if (!measured[i].length) return;
      // (The space a wrapped line ends with counts, but only as far as the room there is.)
      el.style.width = Math.min(up(Math.max(...measured[i].map((l) => l.right - l.left))), up(room[i])) + 'px';
      el.style.maxWidth = 'none'; el.style.flex = 'none';
    });
    const leaves = [...root.querySelectorAll('.t, canvas, .snap')];   // (Symbols are drawn where they fall.)
    const boxes = leaves.map((el) => el.getBoundingClientRect());
    leaves.forEach((el, i) => {
      const box = boxes[i];
      let dx = near(box.left) - box.left, dy = near(box.top) - box.top;
      if (el.classList.contains('t')) {
        dy += el.dataset.dy !== undefined ? +el.dataset.dy : DY[parseFloat(el.style.fontSize)] || 0;
        el.style.left = +dx.toFixed(3) + 'px'; el.style.top = +dy.toFixed(3) + 'px';
      } else {
        // (WebKit paints a canvas from a whole point unless it is transformed; a hair of a move makes it paint where it is.)
        if (el.nodeName === 'CANVAS') { dx += 0.002; dy += 0.002; }
        if (Math.abs(dx) > 1e-3 || Math.abs(dy) > 1e-3) el.style.translate = `${+dx.toFixed(3)}px ${+dy.toFixed(3)}px`;
      }
    });
    // (.scaleEffect: the app scales what it has laid out, so the scale goes on afterwards.)
    for (const el of root.querySelectorAll('[data-scale]')) el.style.transform = `scale(${el.dataset.scale})`;
    root.remove();
    host.remove();
    return root;
  };

  // ---- SetupAssistantView
  P.views.setupAssistant = (chapter, event, lu) => {
    const { index, t } = at(chapter, event, lu);
    const page = pages[index];
    // Each page slides in from the right and fades out as the next is asked for.
    const shown = smooth(t, 0, 0.05) * (1 - smooth(t, 0.965, 1));
    return snap(V({ spacing: 0, style: { position: 'relative', width: SIZE[0], height: SIZE[1], color: Desk.text(), background: Desk.gray(0.14), borderRadius: 12, overflow: 'hidden', boxShadow: '0 8px 36px rgba(0,0,0,0.5)', webkitFontSmoothing: 'auto' } },
      fade(V({ spacing: 9, style: { alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, padding: '26px 30px 10px', transform: `translateX(${24 * (1 - smooth(t, 0, 0.05))}px)` } },
        center({ height: 46 }, Sym(page.symbol, { size: 38, color: page.tint })),
        T(page.title, { size: 23, weight: 'bold', align: 'center' }),
        T(page.body, { size: 12.5, align: 'center', style: { maxWidth: 500 } }),
        center({ alignSelf: 'stretch', flex: '1 1 0', minHeight: 0 }, widgets[page.kind](t))), shown),
      div({ alignSelf: 'stretch', height: 1, flex: 'none', background: Desk.text(0.12) }),
      fade(H({ spacing: 8, style: { alignSelf: 'stretch', height: 50, padding: '0 18px' } },
        page.link ? T(page.link, { size: 12.5, color: blue(page.viaLink && pressed(t) ? 0.5 : 1), nowrap: true }) : null,
        Spacer(),
        page.back ? SetupButton(page.back, { dim: page.kind === 'terms' || index === 0 }) : null,
        page.next ? SetupButton(page.next, { main: true, pressed: !page.viaLink && pressed(t), dim: page.viaLink }) : null), shown),
      border(Desk.text(0.16), 1, 12)));
  };
})();
