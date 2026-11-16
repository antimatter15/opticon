// CosmicArtifacts.swift, the last third of its views (from FarmGame on), and the two views of the early
// Earth the scenes draw directly (EarlyWeatherView, EarthBirthView).
(function () {
  const P = window.P, { V, H, Z, T, Sym, Spacer, div } = P;
  const smooth = P.smooth;

  // ---- helpers of this file

  /// `.overlay(shape.stroke(color, lineWidth: w))`: a line centred on the edge of the box it's put in (which must be positioned).
  const stroke = (color, w, radius) => div({ position: 'absolute', inset: -w / 2, border: `${w}px solid ${color}`, borderRadius: radius + w / 2, pointerEvents: 'none', boxSizing: 'border-box' });
  /// Text made of runs: [[text, color], …] (Text + Text). Options as P.T's.
  const runs = (parts, o) => T(parts.filter((p) => p[0] !== '').map((p) => P.el('span', { style: { color: p[1] } }, p[0])), o);
  /// Label(text, systemImage:) at a font: the symbol, then the title.
  const Label = (text, symbol, o = {}) => {
    const size = o.size === undefined ? 13 : o.size;
    // (The stack's baseline is the title's: the symbol is centred on the line, and doesn't count.)
    return H({ align: 'firstTextBaseline', spacing: o.spacing === undefined ? labelGap(size) : o.spacing, style: Object.assign({ color: o.color }, o.style) },
      Sym(symbol, { size, weight: o.weight, style: { alignSelf: 'center' } }), T(text, { size, weight: o.weight, nowrap: o.nowrap, lineLimit: o.lineLimit }));
  };
  const labelGap = (size) => 8;
  /// ctx.draw(Text(…), at:, anchor:) in a canvas: the text's box (its line) centred on the point, or its leading/trailing edge there.
  const font = (o) => `${o.italic ? 'italic ' : ''}${P.weight(o.weight)} ${o.size || 13}px ${P.family(o.design)}`;
  const ctxText = (ctx, str, x, y, o = {}) => {
    ctx.font = font(o);
    ctx.fillStyle = o.color || '#fff';
    ctx.textAlign = o.anchor === 'leading' ? 'left' : o.anchor === 'trailing' ? 'right' : 'center';
    ctx.textBaseline = 'alphabetic';
    const m = ctx.measureText('Ag');
    const up = (m.fontBoundingBoxAscent - m.fontBoundingBoxDescent) / 2;
    if (o.digits) {
      // (.monospacedDigit(): every digit as wide as a zero.)
      const cell = ctx.measureText('0').width, chars = [...str];
      ctx.textAlign = 'center';
      let x0 = o.anchor === 'leading' ? x : o.anchor === 'trailing' ? x - cell * chars.length : x - (cell * chars.length) / 2;
      for (const ch of chars) { ctx.fillText(ch, x0 + cell / 2, y + up + (o.dy || 0)); x0 += cell; }
    } else ctx.fillText(str, x, y + up + (o.dy || 0));
  };
  const ellipse = (ctx, x, y, w, h) => { ctx.beginPath(); ctx.ellipse(x + w / 2, y + h / 2, w / 2, h / 2, 0, 0, 2 * Math.PI); };
  const roundRect = (ctx, x, y, w, h, r) => {
    r = Math.min(r, w / 2, h / 2);
    ctx.beginPath(); ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r); ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r); ctx.closePath();
  };
  const chars = (s) => Array.from(s);
  /// How wide a wrapping text is in SwiftUI when it has `max` to wrap in: as wide as its longest line (CSS would take all of `max`).
  const wrappedWidth = (text, max, size, weight, design, extra) => {
    let widest = 0;
    for (const para of text.split('\n')) {
      let line = '';
      for (const word of para.split(' ')) {
        const next = line ? line + ' ' + word : word;
        if (line && P.textWidth(next, size, weight, design, extra) > max) { widest = Math.max(widest, P.textWidth(line, size, weight, design, extra)); line = word; } else line = next;
      }
      widest = Math.max(widest, P.textWidth(line, size, weight, design, extra));
    }
    return Math.min(max, Math.ceil(widest * 2) / 2);
  };
  /// A line of text drawn `scale` times its size, as .minimumScaleFactor draws it: the same letters and spacing, smaller
  /// (a smaller font size alone would be set looser, so the spacing is corrected to the scaled width).
  const scaledText = (text, size, weight, scale, o = {}) => {
    if (scale >= 1) return T(text, Object.assign({ size, weight, nowrap: true }, o));
    const want = P.textWidth(text, size, weight, o.design, o) * scale, has = P.textWidth(text, size * scale, weight, o.design, o);
    return T(text, Object.assign({ size: size * scale, weight, nowrap: true, tracking: (want - has) / Math.max(1, chars(text).length) }, o));
  };
  /// The scale at which a line of text is `width` wide, no less than minScale and no more than 1.
  const fitScale = (text, size, weight, width, minScale, o) => P.clamp(width / P.textWidth(text, size, weight, o && o.design, o), minScale, 1);

  /// The width of a text that takes two lines when it has `max`: SwiftUI breaks it so the lines are as even as can be, and the
  /// text is as wide as the longer one. null when it fits on one line (or wouldn't on two).
  const twoLineWidth = (text, max, size, weight) => {
    if (P.textWidth(text, size, weight) <= max) return null;
    const words = text.split(' ');
    let best = null;
    for (let i = 1; i < words.length; i++) {
      const w = Math.max(P.textWidth(words.slice(0, i).join(' '), size, weight), P.textWidth(words.slice(i).join(' '), size, weight));
      if (w <= max && (best === null || w < best)) best = w;
    }
    return best === null ? null : Math.ceil(best * 2) / 2 + 0.5;
  };

  // ---- RemindersApp
  P.artifacts.reminders = (a, t) => {
    const [list, items] = a.args;
    const done = (k) => t > 0.15 + 0.17 * k;
    const count = items.filter((_, k) => done(k)).length;
    const orange = P.sys('orange');
    const left = String(items.length - count);
    // (A Spacer in a stack is never narrower than 8.)
    const fit = a.size[0] - 44 - 8 - P.textWidth(left, 22, 'bold', 'default', { digits: true });
    // The title shrinks (minimumScaleFactor) to the width it has, and also to the height the stack offers it (so it is
    // smaller even when it would fit).
    const rowH = Math.max(P.symSize('circle', 18)[1], P.lineHeight(15)), titleH = P.lineHeight(22);
    // (Fitted to the app's pictures of the two lists, both of four items, not derived: alone (270 high) the title is
    // 24 tall, on the desk (248 high) 20.7. `tight` is the old rule's room, zero at 270 with four items.)
    const tight = 270 - a.size[1] + 33 * (items.length - 4);
    const offer = 24 - 0.15 * tight;
    const scale = Math.min(fitScale(list, 22, 'bold', fit, 0.7), P.clamp(offer / titleH, 0.7, 1));
    return V({ align: 'leading', spacing: 12, style: { padding: 22, background: P.Desk.gray(0.12), justifyContent: 'flex-start' } },
      H({ align: 'firstTextBaseline', spacing: 0, style: { alignSelf: 'stretch', color: orange, minHeight: titleH + (scale < 1 ? 0.5 : 0) } },
        scaledText(list, 22, 'bold', scale, { style: { flex: 'none' } }), Spacer(8), T(left, { size: 22, weight: 'bold', digits: true })),
      T(count + ' Completed', { size: 11, color: P.sys('secondary'), style: { marginTop: -8 } }),
      items.map((item, k) => H({ spacing: 10, style: { height: Math.round(rowH) } },
        Sym(done(k) ? 'checkmark.circle.fill' : 'circle', { size: 18, color: done(k) ? orange : P.sys('gray') }),
        T(item, { size: 15, color: P.Desk.text(done(k) ? 0.5 : 1), strike: done(k) }))),
      Spacer());
  };

  // ---- FarmGame: FertileCrescent, a social farming game with the Neolithic for its farm (pictures: crescent-*.png)
  const crops = [['Wheat', 'wheat'], ['Barley', 'barley'], ['Lentils', 'lentils'], ['Peas', 'peas']];
  const animals = [['Sheep', 'sheep'], ['Goat', 'goat'], ['Cattle', 'cattle'], ['Pig', 'pig']];
  const Farm = {
    brown: P.rgb(0.36, 0.2, 0.07), wood: 'linear-gradient(180deg, rgb(176, 112, 56), rgb(122, 72, 32))', cream: P.rgb(1, 0.96, 0.82),
    // The plots: a 4 x 4 diamond grid on the lawn (its centre, and half a plot's width and height).
    ox: 292, oy: 150, hw: 36, hh: 18,
    // Where the animals stand (their feet), in and by the pen at the right.
    pen: [[520, 150, 40], [574, 140, 38], [532, 196, 48], [580, 198, 42]],
  };
  const sprite = (key, x, feet, h, style) => {
    const [iw, ih] = Farm.sizes[key] || [128, 128], w = (h * iw) / ih;
    return P.Img('crescent-' + key + '.png', { fit: 'fit', style: Object.assign({ position: 'absolute', left: x - w / 2, top: feet - h, width: w, height: h }, style) });
  };
  Farm.sizes = { sprout: [134, 128], wheat: [128, 128], barley: [133, 128], lentils: [127, 128], peas: [113, 128], sheep: [156, 150], goat: [129, 150], cattle: [212, 150], pig: [181, 150], farmer: [177, 320] };
  P.artifacts.farmGame = (a, t) => {
    const stage = a.args[0], w = a.size[0], h = a.size[1];
    // How far each plot has grown: 0 bare, 1 and 2 sprouting, 3 ripe. (Row j is one crop; they come up a row at a time.)
    const growth = (i, j) => {
      if (stage > 0) return 3;
      const start = 0.05 + 0.1 * j + 0.03 * i;
      return Math.max(0, Math.min(3, Math.trunc((t - start) / 0.14) + (t > start ? 1 : 0) - 1));
    };
    const ready = stage > 0 || growth(3, 0) === 3;
    const { ox, oy, hw, hh } = Farm;
    const center = (i, j) => [ox + (i - j) * hw, oy + (i + j) * hh];
    // The soil: diamonds with furrows, drawn under everything that stands on it.
    const soil = P.Canvas(w, h, (ctx) => {
      for (let j = 0; j < 4; j++) for (let i = 0; i < 4; i++) {
        const [cx, cy] = center(i, j);
        const d = (inset) => { ctx.beginPath(); ctx.moveTo(cx, cy - hh + inset); ctx.lineTo(cx + hw - inset * 2, cy); ctx.lineTo(cx, cy + hh - inset); ctx.lineTo(cx - hw + inset * 2, cy); ctx.closePath(); };
        d(1); ctx.fillStyle = P.rgb(0.36, 0.22, 0.1); ctx.fill();
        d(2.5); ctx.fillStyle = P.rgb(0.55, 0.35, 0.17); ctx.fill();
        for (const f of [-0.5, -0.17, 0.17, 0.5]) {
          ctx.beginPath(); ctx.moveTo(cx - hw * 0.5 + f * hw, cy - hh * 0.5 + f * hh); ctx.lineTo(cx + hw * 0.5 + f * hw, cy + hh * 0.5 + f * hh);
          ctx.strokeStyle = P.rgb(0.4, 0.24, 0.1, 0.6); ctx.lineWidth = 1.2; ctx.stroke();
        }
      }
    }, { position: 'absolute', left: 0, top: 0 });
    // What grows on it, back to front.
    const plants = [];
    for (let s = 0; s <= 6; s++) for (let j = 0; j < 4; j++) {
      const i = s - j;
      if (i < 0 || i > 3) continue;
      const g = growth(i, j), [cx, cy] = center(i, j);
      if (g <= 0) continue;
      const key = g === 3 ? crops[j][1] : 'sprout', size = g === 1 ? 16 : g === 2 ? 24 : 36;
      for (const [dx, dy] of [[-12, -2], [12, -2], [0, 6]]) plants.push(sprite(key, cx + dx, cy + dy + 4, size));
    }
    const labels = crops.map((c, j) => { const [cx, cy] = center(0, j);
      return T(c[0], { size: 9, weight: 'heavy', color: '#fff', nowrap: true, style: { position: 'absolute', right: w - (cx - hw * 0.75), top: cy - hh - 8, textShadow: '0 1px 2px rgba(0,0,0,0.7)' } }); });
    // The animals, when they move in.
    const herd = stage > 0 ? animals.map((an, k) => { const [x, y, size] = Farm.pen[k], shown = smooth(t, 0.12 + 0.12 * k, 0.22 + 0.12 * k);
      return shown > 0 ? sprite(an[1], x + Math.sin(t * 20 + k) * 2, y, size, { opacity: shown, filter: 'drop-shadow(0 2px 1px rgba(0,0,0,0.3))' }) : null; }) : [];
    const farmer = sprite('farmer', 470, 262, 84, { filter: 'drop-shadow(0 3px 2px rgba(0,0,0,0.3))' });
    // The bar along the top: the logo, coins and level on the left, the population and the year on the right.
    const bar = (icon, text, o = {}) => H({ spacing: 5, style: { height: 22, padding: '0 9px 0 4px', borderRadius: 11, background: 'linear-gradient(180deg, rgb(70, 140, 220), rgb(30, 90, 170))', boxShadow: '0 0 0 1.5px #fff, 0 2px 3px rgba(0,0,0,0.3)', flex: 'none' } },
      fr({ width: 18, height: 18 }, T(icon, { size: 13, nowrap: true })), T(text, { size: 10.5, weight: 'heavy', color: '#fff', nowrap: true, style: { textShadow: '0 1px 1px rgba(0,0,0,0.4)' } }), o.after || null);
    const level = stage > 0 ? 'Level 3 · Herder' : ready ? 'Level 2 · Farmer' : 'Level 1 · Forager';
    const top = H({ spacing: 7, style: { position: 'absolute', left: 6, right: 8, top: 4, alignItems: 'flex-start' } },
      P.Img('crescent-logo.png', { fit: 'fit', style: { width: 120, height: 61, flex: 'none', filter: 'drop-shadow(0 2px 2px rgba(0,0,0,0.35))' } }),
      V({ align: 'leading', spacing: 6, style: { paddingTop: 6 } },
        H({ spacing: 7 }, bar('🪙', 'not invented yet'), bar('⭐', level))),
      Spacer(),
      H({ spacing: 7, style: { paddingTop: 6 } }, bar('👥', '5,000,000'), bar('📅', stage > 0 ? '~8500 BCE' : '~9500 BCE')));
    // The tutorial's farmer, with what's new.
    const pop = smooth(t, stage > 0 ? 0.3 : 0.55, stage > 0 ? 0.4 : 0.65);
    const bubble = ready ? H({ align: 'top', spacing: 0, style: { position: 'absolute', left: 8, bottom: 72, opacity: Math.min(1, pop * 3), transform: `scale(${0.9 + 0.1 * pop})`, transformOrigin: '0 100%' } },
      div({ width: 54, height: 54, flex: 'none', borderRadius: 27, overflow: 'hidden', background: 'linear-gradient(180deg, rgb(255, 236, 170), rgb(240, 190, 90))', boxShadow: '0 0 0 2.5px #fff, 0 2px 4px rgba(0,0,0,0.35)', position: 'relative', zIndex: 1 },
        P.Img('crescent-farmer.png', { fit: 'fill', position: 'center top', style: { position: 'absolute', left: -4, top: 4, width: 62, height: 112 } })),
      V({ align: 'leading', spacing: 4, style: { marginLeft: -8, marginTop: 6, padding: '7px 11px 8px 16px', borderRadius: 10, background: Farm.cream, boxShadow: `0 0 0 2px ${P.rgb(0.6, 0.4, 0.15)}, 0 3px 6px rgba(0,0,0,0.3)` } },
        T(stage > 0 ? 'New neighbors moved in!' : 'Your wheat is ready!', { size: 12, weight: 'heavy', color: Farm.brown, nowrap: true }),
        T(stage > 0 ? 'Sheep, goats, cattle and pigs' : 'Harvest, and stay for next year?', { size: 10, color: Farm.brown, nowrap: true }),
        div({ padding: '3px 16px', marginTop: 2, borderRadius: 99, background: 'linear-gradient(180deg, rgb(120, 200, 60), rgb(60, 150, 30))', boxShadow: '0 0 0 1.5px #fff' },
          T(stage > 0 ? 'Feed' : 'Harvest', { size: 11, weight: 'heavy', color: '#fff', nowrap: true })))) : null;
    // The wooden bar along the bottom: neighbours (the animals, once they've come), then the seeds.
    const card = (k) => {
      const an = stage > 0 ? animals[k] : null, shown = an ? smooth(t, 0.12 + 0.12 * k, 0.22 + 0.12 * k) : 0;
      const tint = ['rgb(255, 214, 230)', 'rgb(214, 240, 200)', 'rgb(214, 232, 255)', 'rgb(255, 240, 200)'][k];
      return V({ spacing: 0, style: { width: 50, height: 46, flex: 'none', borderRadius: 5, background: tint, boxShadow: '0 0 0 1.5px rgb(90, 50, 20)', justifyContent: 'center', position: 'relative' } },
        shown > 0 ? [P.Img('crescent-' + an[1] + '.png', { fit: 'fit', style: { width: 40, height: 30, flex: 'none', opacity: shown } }), T(an[0], { size: 8, weight: 'heavy', color: Farm.brown, nowrap: true, opacity: shown })]
          : [T('Add', { size: 8, weight: 'heavy', color: P.rgb(0.55, 0.45, 0.35), nowrap: true }), T('Neighbor', { size: 8, weight: 'heavy', color: P.rgb(0.55, 0.45, 0.35), nowrap: true })]);
    };
    const seed = (c) => V({ spacing: 0, style: { width: 42, height: 46, flex: 'none', borderRadius: 5, background: Farm.cream, boxShadow: '0 0 0 1.5px rgb(90, 50, 20)', justifyContent: 'center' } },
      P.Img('crescent-' + c[1] + '.png', { fit: 'fit', style: { width: 30, height: 30, flex: 'none' } }), T(c[0], { size: 8, weight: 'heavy', color: Farm.brown, nowrap: true }));
    const tray = H({ spacing: 5, style: { position: 'absolute', left: 6, right: 6, bottom: 5, height: 58, padding: '0 6px', borderRadius: 8, background: Farm.wood, boxShadow: 'inset 0 0 0 2px rgb(90, 50, 20), 0 2px 5px rgba(0,0,0,0.35)' } },
      [0, 1, 2, 3].map(card), Spacer(), crops.map(seed));
    const issue = div({ position: 'absolute', right: 12, bottom: 68 }, T('Known issue: you can\'t stop playing', { size: 9, weight: 'semibold', color: '#fff', nowrap: true, style: { textShadow: '0 1px 2px rgba(0,0,0,0.7)' } }));
    return div({ position: 'relative', overflow: 'hidden', width: w, height: h, flex: 'none' },
      P.Img('crescent-farm', { style: { position: 'absolute', left: 0, top: 0, width: w, height: h } }),
      soil, plants, labels, herd, farmer, top, bubble, issue, tray);
  };
  /// .frame(width:height:) around one thing, centred.
  const fr = (style, ...kids) => div(Object.assign({ display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, style), ...kids);

  // ---- MegafaunaTerminal
  const megafauna = [
    ['prompt', 'rm -rfv --no-preserve-animals /dev/*', ''],
    ['removed', '/dev/diprotodon', 'Australia, ~45 ka'],
    ['removed', '/dev/giant_kangaroo', 'Australia, ~45 ka'],
    ['removed', '/dev/cave_bear', 'Europe, ~24 ka'],
    ['removed', '/dev/woolly_rhino', 'Eurasia, ~14 ka'],
    ['removed', '/dev/dire_wolf', 'Americas, ~13 ka'],
    ['removed', '/dev/mastodon', 'North America, ~11 ka'],
    ['removed', '/dev/ground_sloth', 'Americas, ~11 ka'],
    ['removed', '/dev/sabretooth', 'Americas, ~10 ka'],
    ['removed', '/dev/glyptodon', 'South America, ~10 ka'],
    ['removed', '/dev/mammoth', '~10 ka; Wrangel Island until ~4 ka'],
    ['removed', '/dev/irish_elk', 'Eurasia, ~7.7 ka'],
    ['error', 'rm: /dev/wolf: Resource busy (in use by \'dog\', pid 1)', ''],
    ['error', 'rm: /dev/horse: removed from /americas only', ''],
    ['prompt', 'du --genera-lost /megafauna', ''],
    ['output', 'Australia 88%   S America 83%   N America 72%   Eurasia 36%   Africa 18%', ''],
    ['prompt', 'git blame', ''],
    ['comment', '# disputed: the climate, sapiens, or both', ''],
    ['prompt', '', ''],
  ];
  P.artifacts.megafaunaTerminal = (a, t) => {
    const shown = Math.max(1, Math.ceil(megafauna.length * Math.min(1, t / 0.85)));
    const o = { size: 11.5, design: 'monospaced', nowrap: true };
    const row = ([kind, text, note], last) => {
      if (kind === 'prompt') return runs([['sapiens@earth', P.rgb(0.45, 0.85, 0.45)], [' ~ % ', P.white(0.6)], [text, '#fff'], [last ? '█' : '', P.white(0.8)]],
        Object.assign({}, o, { style: { paddingTop: text === '' || text.startsWith('rm') ? 0 : 6 } }));
      if (kind === 'removed') return H({ spacing: 0 },
        runs([['removed ', P.rgb(0.95, 0.4, 0.35)], [`'${text}'`, P.white(0.85)]], Object.assign({}, o, { style: { width: 250, flex: 'none' } })),
        T('# ' + note, Object.assign({}, o, { color: P.white(0.45) })));
      return T(text, Object.assign({}, o, { color: kind === 'error' ? P.rgb(0.95, 0.8, 0.35) : kind === 'output' ? P.white(0.85) : P.white(0.5) }));
    };
    return V({ align: 'leading', spacing: 2.5, style: { padding: 12, background: P.rgb(0.07, 0.08, 0.1), justifyContent: 'flex-start', overflow: 'hidden' } },
      megafauna.slice(0, shown).map((line, k) => row(line, k === shown - 1)));
  };

  // ---- FindMyApp
  const findMyItems = [
    ['hammer.fill', 'Copper axe', 'With Ötzi'],
    ['figure.archery', 'Yew longbow', 'Unfinished'],
    ['arrow.up.right', 'Quiver', '14 arrows · 2 finished'],
    ['suit.diamond.fill', 'Flint dagger', 'With Ötzi'],
    ['flame.fill', 'Ember carrier', 'Out of charge'],
    ['hat.cap.fill', 'Bearskin cap', 'With Ötzi'],
  ];
  P.x.FindMyApp = { images: ['otzi-map'] };
  P.artifacts.findMy = (a, t) => {
    const [name, place] = a.args, [W, Ht] = a.size;
    const found = smooth(t, 0.5, 0.6), isFound = found > 0.5;
    const green = P.sys('green'), blue = P.sys('blue');
    const avatar = (side) => div({ width: side, height: side, borderRadius: '50%', flex: 'none', display: 'flex', alignItems: 'center', justifyContent: 'center',
      background: `linear-gradient(180deg, ${P.rgb(0.75, 0.5, 0.3)}, ${P.rgb(0.5, 0.3, 0.18)})`, filter: `saturate(${0.25 + 0.75 * found})` },
      T(chars(name)[0], { size: side * 0.48, weight: 'bold', color: '#fff', nowrap: true }));
    const label = (text, spaced, x, y) => T(text, { size: spaced ? 11 : 9.5, weight: 'semibold', tracking: spaced ? 4 : 0, nowrap: true,
      color: P.rgb(0.3, 0.3, 0.36, spaced ? 0.6 : 0.9), style: { position: 'absolute', left: x, top: y, transform: 'translate(-50%, -50%)', textShadow: '0 0 3px #fff' } });
    const action = (symbol, text, on) => Label(text, symbol, { size: 10, weight: 'medium', nowrap: true, color: on ? '#fff' : P.Desk.text(0.9),
      style: { padding: '5px 8px', borderRadius: 99, background: on ? blue : P.Desk.text(0.12), flex: 'none' } });
    const side = V({ align: 'leading', spacing: 5, style: { padding: 10, width: 192, alignSelf: 'stretch', background: P.Desk.gray(0.16), flex: 'none', justifyContent: 'flex-start' } },
      H({ spacing: 0, style: { padding: 2, borderRadius: 7, background: P.Desk.text(0.07), alignSelf: 'stretch', marginBottom: 4 } },
        ['People', 'Devices', 'Items'].map((tab) => div({ flex: '1 1 0', padding: '4px 0', borderRadius: 5, background: P.Desk.text(tab === 'People' ? 0.18 : 0), display: 'flex', justifyContent: 'center' },
          T(tab, { size: 10.5, weight: 'medium', color: P.Desk.text(tab === 'People' ? 1 : 0.6), nowrap: true })))),
      H({ spacing: 8, style: { padding: 7, borderRadius: 7, background: P.sys('blue', 0.55), alignSelf: 'stretch' } },
        avatar(30),
        V({ align: 'leading', spacing: 1 },
          T(name, { size: 12.5, weight: 'semibold', color: P.Desk.text(), nowrap: true }),
          T(isFound ? 'Found, 5,300 years on' : 'No location found', { size: 10, color: isFound ? green : P.Desk.text(0.55), nowrap: true }))),
      T('WITH ' + name.toUpperCase(), { size: 9.5, weight: 'semibold', color: P.Desk.text(0.45), nowrap: true, style: { paddingTop: 8, paddingLeft: 4 } }),
      findMyItems.map(([symbol, title, status]) => H({ spacing: 8, style: { padding: '2px 5px' } },
        div({ width: 24, height: 24, borderRadius: '50%', background: P.Desk.text(0.12), display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' },
          Sym(symbol, { size: 11, color: P.Desk.text(0.85) })),
        V({ align: 'leading', spacing: 0 },
          T(title, { size: 11.5, weight: 'medium', color: P.Desk.text(), nowrap: true }),
          T(status, { size: 9.5, color: P.Desk.text(0.5), nowrap: true })))));
    const w = W - 192, h = Ht, pinX = w * 0.5, pinY = h * 0.56;
    const pulse = (t * 5) % 1;
    const at = (x, y, node) => { P.style(node, { position: 'absolute', left: x, top: y, transform: 'translate(-50%, -50%)' }); return node; };
    const cardW = Math.min(360, w - 24);
    const map = div({ position: 'relative', flex: '1 1 0', alignSelf: 'stretch', overflow: 'hidden', background: P.rgb(0.86, 0.88, 0.84) },
      P.Img('otzi-map', { style: { position: 'absolute', left: 0, top: 0, width: w, height: h } }),
      P.Canvas(w, h, (ctx) => {
        const ys = [0.40, 0.44, 0.40, 0.47, 0.52, 0.50, 0.53, 0.50, 0.52, 0.47, 0.50];
        ctx.beginPath();
        ys.forEach((y, k) => { const x = (w * k) / (ys.length - 1); if (k === 0) ctx.moveTo(x, h * y); else ctx.lineTo(x, h * y); });
        ctx.strokeStyle = P.rgb(0.55, 0.3, 0.6, 0.75); ctx.lineWidth = 1.5; ctx.lineJoin = 'round'; ctx.setLineDash([7, 4, 2, 4]); ctx.stroke();
      }, { position: 'absolute', left: 0, top: 0 }),
      label('AUSTRIA', true, w * 0.8, h * 0.16), label('ITALY', true, w * 0.82, h * 0.64),
      label('▲ Fineilspitze 3,514 m', false, w * 0.2, h * 0.33), label('Tisenjoch 3,210 m', false, w * 0.66, h * 0.47),
      at(pinX, pinY, div({ width: 74, height: 74, borderRadius: '50%', background: P.sys('green', 0.22 * found) })),
      at(pinX, pinY, div({ width: 34 + 70 * pulse, height: 34 + 70 * pulse, position: 'relative' }, stroke(P.sys('green', (1 - pulse) * found), 2, 999))),
      at(pinX, pinY - 22, V({ spacing: -3 },
        div({ position: 'relative', width: 34, height: 34 }, avatar(34), P.style(stroke('#fff', 3, 999), { boxShadow: '0 2px 8px rgba(0,0,0,0.35)' })),
        Sym('arrowtriangle.down.fill', { size: 10, color: '#fff' }))),
      at(12 + cardW / 2, h - 62, V({ align: 'leading', spacing: 6, style: { padding: 11, width: cardW, color: P.Desk.text(), borderRadius: 12, opacity: smooth(t, 0.08, 0.18),
        background: P.dark ? P.white(0.15, 0.96) : P.white(1 - 0.15 * 0.5, 0.96), boxShadow: '0 3px 16px rgba(0,0,0,0.3)' } },
        H({ align: 'firstTextBaseline', style: { alignSelf: 'stretch' } },
          T(name, { size: 16, weight: 'bold', nowrap: true }), Spacer(),
          Label(isFound ? 'Found' : 'Lost Mode', isFound ? 'checkmark.circle.fill' : 'lock.fill', { size: 10, weight: 'semibold', color: isFound ? green : P.sys('red'), nowrap: true })),
        T(place, { size: 11, nowrap: true }),
        T(isFound ? 'Found 19 September 1991 by two hikers, 92 m inside Italy' : 'Last seen ~3300 BCE · No signal for 5,291 years', { size: 10.5, color: P.Desk.text(0.6), lineLimit: 1 }),
        H({ spacing: 6 },
          action('speaker.wave.2.fill', 'Play Sound'), action('arrow.triangle.turn.up.right.diamond.fill', 'Directions'),
          action(isFound ? 'bell.badge.fill' : 'bell.fill', isFound ? 'Notified' : 'Notify When Found', true)))));
    return H({ spacing: 0, style: { alignItems: 'stretch' } }, side, map);
  };

  // ---- ActivityApp
  // Britain's work, 1700 to 1840, as Activity Monitor's Energy tab: who does it (a rough share of the country's
  // mechanical work, in per cent), the processes that start as the event goes (the cotton mills from Arkwright's
  // Cromford, 1771; the railways from the Liverpool and Manchester, 1830), and along the bottom the graph of it,
  // steam climbing past the horses about 1820.
  const Activity = (P.x.Activity = {
    years: [1700, 1760, 1790, 1810, 1830, 1840],
    rows: [
      ['Steam engines (coal)', 'flame.fill', [0, 5, 12, 22, 38, 46], 1712],
      ['Horses', 'hare.fill', [45, 45, 40, 34, 26, 20], 0],
      ['People', 'figure.walk', [30, 25, 20, 16, 12, 10], 0],
      ['Water wheels', 'drop.fill', [15, 15, 15, 12, 9, 7], 0],
      ['Windmills', 'wind', [10, 10, 7, 6, 4, 3], 0],
      ['Cotton mills (Manchester)', 'gearshape.2.fill', [0, 0, 6, 10, 9, 9], 1771],
      ['Railways', 'smoke.fill', [0, 0, 0, 0, 2, 5], 1830],
    ],
  });
  /// The year at `t`: 1700 at the start, 1840 by the end.
  Activity.year = (t) => 1700 + 140 * smooth(t, 0.06, 0.86);
  /// A row's share (per cent) in `year`.
  Activity.share = (row, year) => {
    const ys = Activity.years, v = row[2];
    if (year <= ys[0]) return v[0];
    for (let k = 1; k < ys.length; k++) if (year <= ys[k]) { const f = (year - ys[k - 1]) / (ys[k] - ys[k - 1]); return v[k - 1] + (v[k] - v[k - 1]) * f; }
    return v[v.length - 1];
  };
  P.artifacts.activity = (a, t) => {
    const W = a.size[0], year = Activity.year(t), Y = Math.floor(year);
    const running = Activity.rows.filter((r) => year >= r[3]);
    const sorted = running.slice().sort((x, y) => Activity.share(y, year) - Activity.share(x, year));
    const bar = W - 28 - 18 - 8 - 168 - 8 - 44 - 8;
    const head = { size: 10.5, weight: 'semibold', color: P.Desk.text(0.6), nowrap: true };
    const steamColor = P.sys('orange'), horseColor = P.sys('blue');
    // The graph: every process's share from 1700 to now, steam and horses bold, the rest faint.
    const gw = W - 28, gh = 64;
    const graph = P.Canvas(gw, gh + 12, (ctx) => {
      const x = (y) => ((y - 1700) / 140) * gw, y = (s) => gh - (s / 50) * (gh - 4);
      ctx.strokeStyle = P.Desk.text(0.08); ctx.lineWidth = 1;
      for (const s of [0, 25, 50]) { ctx.beginPath(); ctx.moveTo(0, y(s) + 0.5); ctx.lineTo(gw, y(s) + 0.5); ctx.stroke(); }
      for (const yr of [1700, 1750, 1800, 1840]) {
        ctx.beginPath(); ctx.moveTo(x(yr) + 0.5, 0); ctx.lineTo(x(yr) + 0.5, gh); ctx.stroke();
        ctxText(ctx, String(yr), Math.min(gw - 2, Math.max(2, x(yr))), gh + 6, { size: 8, color: P.Desk.text(0.45), digits: true, anchor: yr === 1700 ? 'leading' : yr === 1840 ? 'trailing' : 'center' });
      }
      for (const r of Activity.rows.slice().reverse()) {
        const steam = r === Activity.rows[0], horse = r === Activity.rows[1];
        ctx.beginPath();
        for (let yr = 1700, n = 0; yr <= year; yr += 1, n++) { const px = x(yr), py = y(Activity.share(r, yr)); if (n) ctx.lineTo(px, py); else ctx.moveTo(px, py); }
        ctx.strokeStyle = steam ? steamColor : horse ? horseColor : P.Desk.text(0.25); ctx.lineWidth = steam || horse ? 1.8 : 1; ctx.lineJoin = 'round'; ctx.stroke();
        if (steam) {   // (and the area under it, as the app fills its graph)
          ctx.lineTo(x(year), gh); ctx.lineTo(0, gh); ctx.closePath(); ctx.fillStyle = P.sys('orange', 0.18); ctx.fill();
        }
      }
      // Where steam passes the horses.
      if (year > 1822) {
        ctx.globalAlpha = smooth(year, 1822, 1828);
        ctx.beginPath(); ctx.arc(x(1820), y(30), 3, 0, 2 * Math.PI); ctx.fillStyle = steamColor; ctx.fill();
        ctxText(ctx, 'steam passes horses', x(1820) - 6, y(30) + 8, { size: 8.5, weight: 'semibold', color: P.Desk.text(0.7), anchor: 'trailing' });
        ctx.globalAlpha = 1;
      }
      ctx.beginPath(); ctx.moveTo(x(year), 0); ctx.lineTo(x(year), gh); ctx.strokeStyle = P.Desk.text(0.4); ctx.lineWidth = 1; ctx.stroke();
    });
    return V({ spacing: 0, style: { background: P.Desk.gray(0.12), alignItems: 'stretch', justifyContent: 'flex-start' } },
      H({ style: { padding: 4, justifyContent: 'center', background: P.Desk.gray(0.2) } },
        ['CPU', 'Memory', 'Energy', 'Disk', 'Network'].map((tab) => T(tab, { size: 11, weight: tab === 'Energy' ? 'semibold' : 'regular', nowrap: true,
          style: { padding: '3px 10px', borderRadius: 5, background: tab === 'Energy' ? P.Desk.text(0.15) : 'transparent' } }))),
      H({ spacing: 8, style: { padding: '3px 14px' } },
        div({ width: 18, flex: 'none' }), T('Process Name', Object.assign({ style: { width: 168, flex: 'none' } }, head)), T('Energy Impact', Object.assign({ style: { width: 70, flex: 'none' }, align: 'trailing' }, head)),
        Spacer(), T('Since', Object.assign({}, head))),
      sorted.map((r, k) => {
        const steam = r === Activity.rows[0], share = Activity.share(r, year);
        const fresh = r[3] > 1700 && year - r[3] < 8;   // (a process just started is picked, a moment, as a new one is)
        return H({ spacing: 8, style: { padding: '2px 14px', background: fresh ? P.sys('blue', 0.35 * (1 - (year - r[3]) / 8)) : k % 2 === 0 ? P.Desk.text(0.04) : 'transparent', color: P.Desk.text() } },
          div({ width: 18, display: 'flex', justifyContent: 'center', flex: 'none' }, Sym(r[1], { size: 11, weight: r[1] === 'smoke.fill' ? 'medium' : 'regular', color: steam ? steamColor : P.Desk.text(0.7) })),
          T(r[0], { size: 11.5, nowrap: true, style: { width: 168, flex: 'none' } }),
          T(share.toFixed(0), { size: 11.5, digits: true, align: 'trailing', nowrap: true, style: { width: 44, flex: 'none' } }),
          div({ width: bar - 26, height: 8, flex: 'none' }, div({ width: (bar - 26) * share / 50, height: 8, borderRadius: 3, background: steam ? steamColor : r === Activity.rows[1] ? horseColor : P.Desk.text(0.3) })),
          T(r[3] > 1700 ? String(r[3]) : '—', { size: 10, digits: true, color: P.Desk.text(0.45), nowrap: true, align: 'trailing', style: { width: 26, flex: 'none' } }));
      }),
      Spacer(),
      V({ align: 'leading', spacing: 2, style: { padding: '4px 14px 3px', borderTop: '1px solid ' + P.Desk.text(0.1), background: P.Desk.gray(0.16) } },
        H({ spacing: 8, style: { alignSelf: 'stretch' } },
          T('ENERGY IMPACT', { size: 9, weight: 'semibold', color: P.Desk.text(0.5), nowrap: true }),
          H({ spacing: 3 }, div({ width: 7, height: 7, borderRadius: 2, background: steamColor }), T('Steam', { size: 9, color: P.Desk.text(0.6), nowrap: true })),
          H({ spacing: 3 }, div({ width: 7, height: 7, borderRadius: 2, background: horseColor }), T('Horses', { size: 9, color: P.Desk.text(0.6), nowrap: true })),
          Spacer(),
          T(year >= 1838 ? '1840 · Britain: coal output up about fivefold' : `${Y} · Britain`, { size: 9.5, digits: true, color: P.Desk.text(0.6), nowrap: true })),
        graph));
  };

  // ---- NewsApp
  /// Text in .custom("Times New Roman", size:): its line is the font's ascent and descent, each rounded to a point, with the baseline that far down.
  const times = (text, size, bold, extra = {}) => {
    const asc = Math.round(0.891 * size), lh = asc + Math.round(0.216 * size), gap = extra.lineSpacing || 0;
    const style = Object.assign({ lineHeight: lh + gap + 'px', top: asc - ((lh - 1.107 * size) / 2 + 0.891 * size), marginTop: -gap / 2, marginBottom: -gap / 2 }, extra.style);
    return T(text, Object.assign({ size, weight: bold ? 'bold' : 'regular', design: '"Times New Roman", Times, serif', color: '#000' }, extra, { lineSpacing: 0, style }));
  };
  // The Press, as the loudest kind of paper would run it: a red masthead, a ticker, a splash headline over a
  // lurid picture, and a sidebar of quizzes, polls and other things you won't believe. What Butler wrote is his
  // own words (a.args), set as the story.
  const Tabloid = P.x.Tabloid = {
    sections: ['NEWS', 'MACHINES', 'SHEEP', 'SCANDAL', 'MR DARWIN', 'QUIZZES', 'WIN A COW'],
    ticker: ['Steam engine declines to comment', 'Sheep “not worried”', 'Luddites: “We TOLD you”', 'Is YOUR loom looking at you funny?', 'Telegraph “just a fad”, says man with pigeon'],
    kicker: 'EXCLUSIVE · A SHEEP FARMER WRITES',
    headline: 'MACHINES ARE EVOLVING… AND SOON THEY WON’T NEED US',
    pictured: 'PICTURED: a machine, gaining ground',
    byline: 'By CELLARIUS (Samuel Butler, 27, sheep farmer)  ·  2,417 furious letters',
    quiz: ['QUIZ', 'Which machine will take YOUR job?', ['Spinning jenny', 'Threshing machine', 'Steam locomotive', 'All of them']],
    trending: [
      ['press-ape', 'You won’t BELIEVE who Mr Darwin says your great-grandfather was'],
      ['press-underground', 'Londoners now riding trains UNDERGROUND. On purpose'],
      ['press-loom', '17 signs your loom is plotting against you (No. 9 will SHOCK you)'],
    ],
    poll: ['POLL', 'Should machines get the vote?', [['Yes', 0.12], ['Never', 0.31], ['Women first, surely', 0.57]]],
    advert: ['ADVERTISEMENT', 'LUDD & SONS HAMMERS', '“Smash a frame today.” From 2s 6d.'],
    images: ['press-machines', 'press-loom', 'press-ape', 'press-underground'],
  };
  P.artifacts.news = (a, t) => {
    const [masthead, items] = a.args;
    const [dateline, title] = items[0], paragraphs = items.slice(1).map((x) => x[1]);
    const red = 'rgb(226, 0, 26)', yellow = 'rgb(255, 230, 0)', ink = '#111';
    const sans = (text, size, weight, o = {}) => T(text, Object.assign({ size, weight, color: ink }, o, { style: Object.assign({ top: 0 }, o.style) }));
    const shown = (from) => smooth(t, from, from + 0.08);
    const tag = (text, bg = red, fg = '#fff') => div({ padding: '1.5px 5px', background: bg, flex: 'none', display: 'flex' }, sans(text, 8.5, 'heavy', { color: fg, nowrap: true }));
    const sideW = 204, mainW = a.size[0] - sideW - 24 - 14;

    const head = H({ spacing: 10, style: { height: 48, padding: '0 12px', background: red, flex: 'none', position: 'relative', overflow: 'hidden' } },
      P.el('div', { style: { font: `italic 900 33px ${P.family('default')}`, letterSpacing: '-1.6px', color: '#fff', whiteSpace: 'nowrap', textTransform: 'uppercase', lineHeight: '48px', textShadow: '2px 2px 0 rgba(0,0,0,0.25)' } }, masthead),
      V({ align: 'leading', spacing: 1 },
        sans(dateline.split(' · ')[0].toUpperCase(), 8.5, 'bold', { color: '#fff', nowrap: true }),
        sans('ONE PENNY  ·  PRINTED FIRST, CHECKED LATER', 7.5, 'semibold', { color: 'rgba(255,255,255,0.8)', nowrap: true })),
      Spacer(),
      div({ padding: '4px 9px', background: yellow, transform: 'rotate(-5deg)', boxShadow: '2px 2px 0 rgba(0,0,0,0.3)', flex: 'none', display: 'flex' }, sans('WORLD EXCLUSIVE', 11, 'black', { nowrap: true })));
    const nav = H({ spacing: 13, style: { height: 20, padding: '0 12px', background: ink, flex: 'none' } },
      Tabloid.sections.map((x, k) => sans(x, 8.5, 'bold', { color: k === 1 ? yellow : '#fff', nowrap: true })), Spacer());
    // The ticker slides along as the event goes by.
    const ticker = H({ spacing: 0, style: { height: 19, background: yellow, flex: 'none', overflow: 'hidden' } },
      div({ alignSelf: 'stretch', display: 'flex', alignItems: 'center', padding: '0 8px', background: red, flex: 'none', position: 'relative', zIndex: 1 }, sans('BREAKING', 9, 'black', { color: '#fff', nowrap: true })),
      div({ flex: '1 1 0', minWidth: 0, overflow: 'hidden', display: 'flex' },
        H({ spacing: 0, style: { flex: 'none', transform: `translateX(${10 - 260 * t}px)` } },
          Tabloid.ticker.concat(Tabloid.ticker).map((x) => sans(x.toUpperCase() + '   ●   ', 9, 'bold', { nowrap: true, style: { whiteSpace: 'pre' } })))));

    const story = (text, from) => times(text, 11.5, false, { lineSpacing: 1.5, opacity: shown(from) });
    const main = V({ align: 'leading', spacing: 7, style: { width: mainW, flex: 'none', alignItems: 'stretch' } },
      H({ spacing: 6 }, tag(Tabloid.kicker), sans(title.toUpperCase(), 8.5, 'heavy', { color: red, nowrap: true }), Spacer()),
      P.el('div', { style: { font: `900 27px ${P.family('default')}`, letterSpacing: '-1.1px', lineHeight: '27px', color: ink, textTransform: 'uppercase', opacity: shown(0.04) } }, Tabloid.headline),
      div({ position: 'relative', height: 182, flex: 'none', background: '#222', overflow: 'hidden', opacity: shown(0.1) },
        P.Img('press-machines', { style: { position: 'absolute', left: 0, top: 0, width: '100%', height: '100%' } }),
        div({ position: 'absolute', left: 0, bottom: 8, display: 'flex' }, tag(Tabloid.pictured, yellow, ink))),
      sans(Tabloid.byline, 8.5, 'semibold', { color: 'rgba(0,0,0,0.55)', nowrap: true }),
      story(paragraphs[0], 0.2),
      div({ padding: '8px 10px', background: ink, borderLeft: `5px solid ${red}`, opacity: shown(0.42), transform: `translateY(${6 * (1 - shown(0.42))}px)` },
        sans('“' + paragraphs[1] + '”', 12, 'heavy', { color: yellow, lineSpacing: 1 })),
      story(paragraphs[2], 0.62));

    const card = (kids, from) => V({ align: 'leading', spacing: 5, style: { alignItems: 'stretch', padding: 8, background: '#fff', boxShadow: 'inset 0 0 0 1px rgba(0,0,0,0.1)', opacity: shown(from) } }, kids);
    const [quizTag, quizTitle, answers] = Tabloid.quiz, [pollTag, pollTitle, votes] = Tabloid.poll;
    const side = V({ align: 'leading', spacing: 8, style: { width: sideW, flex: 'none', alignItems: 'stretch' } },
      card([
        H({ spacing: 6 }, tag(quizTag, yellow, ink), Spacer()),
        sans(quizTitle, 12.5, 'heavy'),
        div({ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 4 }, answers.map((x, k) => div({ padding: '4px 5px', borderRadius: 3, background: k === 3 ? red : 'rgba(0,0,0,0.07)', display: 'flex', justifyContent: 'center' },
          sans(x, 8.5, 'bold', { color: k === 3 ? '#fff' : ink, nowrap: true }))))], 0.16),
      V({ align: 'leading', spacing: 6, style: { alignItems: 'stretch', opacity: shown(0.3) } },
        H({ spacing: 5 }, Sym('flame.fill', { size: 10, color: red }), sans('TRENDING', 9.5, 'black', { color: red, nowrap: true }), div({ flex: '1 1 0', height: 2, background: red })),
        Tabloid.trending.map(([key, text], k) => H({ spacing: 7, align: 'top', style: { alignItems: 'flex-start' } },
          div({ position: 'relative', width: 54, height: 54, flex: 'none', background: '#222', overflow: 'hidden' },
            P.Img(key, { style: { position: 'absolute', left: 0, top: 0, width: '100%', height: '100%' } }),
            div({ position: 'absolute', left: 0, top: 0, width: 15, height: 15, background: red, display: 'flex', alignItems: 'center', justifyContent: 'center' }, sans(String(k + 1), 9, 'black', { color: '#fff', nowrap: true }))),
          sans(text, 10.5, 'bold', { style: { flex: '1 1 0', minWidth: 0 } })))),
      card([
        H({ spacing: 6 }, tag(pollTag), Spacer()),
        sans(pollTitle, 11.5, 'heavy'),
        votes.map(([label, share]) => div({ position: 'relative', height: 17, background: 'rgba(0,0,0,0.07)', display: 'flex', alignItems: 'center', overflow: 'hidden' },
          div({ position: 'absolute', left: 0, top: 0, bottom: 0, width: share * smooth(t, 0.5, 0.9) * 100 + '%', background: yellow }),
          H({ spacing: 4, style: { position: 'relative', flex: '1 1 0', padding: '0 5px' } }, sans(label, 8.5, 'bold', { nowrap: true }), Spacer(),
            sans(Math.round(share * smooth(t, 0.5, 0.9) * 100) + '%', 8.5, 'heavy', { digits: true, nowrap: true }))))], 0.46),
      // An advertisement, for the other side of the argument.
      V({ spacing: 2, style: { alignItems: 'center', padding: '7px 8px', background: yellow, border: `1.5px dashed ${ink}`, opacity: shown(0.7) } },
        sans(Tabloid.advert[0], 6.5, 'bold', { color: 'rgba(0,0,0,0.55)', nowrap: true }),
        sans(Tabloid.advert[1], 13, 'black', { nowrap: true }),
        sans(Tabloid.advert[2], 8.5, 'semibold', { align: 'center', style: { textAlign: 'center' } })));

    return V({ spacing: 0, style: { background: '#fff', alignItems: 'stretch', justifyContent: 'flex-start', overflow: 'hidden' } },
      head, nav, ticker,
      H({ spacing: 0, align: 'top', style: { alignItems: 'flex-start', padding: '10px 12px', gap: 0, background: 'rgb(246, 246, 244)', flex: '1 1 0', minHeight: 0, justifyContent: 'space-between' } }, main, side));
  };

  // ---- CalculatorApp
  P.artifacts.calculator = (a, t) => {
    const [keys, result, name] = a.args, rounds = name.startsWith('Babylonian');
    const all = chars(keys);
    const typed = all.slice(0, Math.trunc(all.length * smooth(t, 0.05, 0.5) + 0.5));
    const done = t > 0.6;
    const rows = [['AC', '±', '%', '÷'], ['7', '8', '9', '×'], ['4', '5', '6', '−'], ['1', '2', '3', '+'], ['0', '.', '⌫', '=']];
    const radius = rounds ? 3 + 17 * smooth(t, 0.62, 0.92) : 20;
    return V({ spacing: 8, style: { padding: 14, background: P.white(0.1), justifyContent: 'center' } },
      T(done ? result : typed.length ? typed.join('') : '0', { size: 44, weight: 'light', digits: true, color: '#fff', align: 'trailing', nowrap: true, minScale: 0.4, fitWidth: a.size[0] - 28, style: { alignSelf: 'stretch' } }),
      rows.map((row) => H({ spacing: 8 }, row.map((k) => {
        const pressed = (k === '=' && t > 0.55 && t < 0.62) || (typed[typed.length - 1] === k && !done);
        return div({ width: 48, height: 40, position: 'relative', display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' },
          div({ position: 'absolute', left: 4, top: 0, width: 40, height: 40, borderRadius: radius, background: '÷×−+='.includes(k) ? P.sys('orange', pressed ? 0.6 : 1) : P.white(pressed ? 0.55 : 0.3) }),
          T(k, { size: 18, weight: 'medium', color: '#fff', nowrap: true }));
      }))));
  };

  // ---- MusicApp: the first music there's any trace of, in Winamp (2.x, its classic skin): the player, and its playlist.
  const WA = {
    lcd: '#00e000', dim: '#1d5c1d', mono: '600 12px ui-monospace, SFMono-Regular, Menlo, monospace',
    body: 'linear-gradient(180deg, #44445c 0%, #2a2a3e 45%, #1c1c2b 100%)',
    ridges: 'repeating-linear-gradient(180deg, #c9a95a 0 1px, #5e4c22 1px 2px, transparent 2px 4px)',
    key: 'linear-gradient(180deg, #e2e2ea 0%, #b6b6c4 55%, #8e8e9e 100%)',
  };
  const waBox = (style, ...kids) => div(Object.assign({ position: 'absolute', boxSizing: 'border-box' }, style), ...kids);
  /// A sunken black panel, as the skin draws its displays.
  const waWell = (style, ...kids) => waBox(Object.assign({ background: '#000', boxShadow: 'inset 1px 1px 0 #0b0b12, inset -1px -1px 0 #6a6a84', overflow: 'hidden' }, style), ...kids);
  /// The skin's title bars: ridged gold either side of the name.
  const waTitle = (name, style) => waBox(Object.assign({ left: 0, right: 0, top: 0, height: 16, background: 'linear-gradient(180deg, #2f2f45, #1b1b28)', display: 'flex', alignItems: 'center', gap: 8, padding: '0 6px' }, style),
    div({ flex: '1 1 0', height: 8, background: WA.ridges }),
    div({ font: '700 9px Helvetica, Arial, sans-serif', letterSpacing: '2.5px', color: '#e6e6ee', whiteSpace: 'pre' }, name),
    div({ flex: '1 1 0', height: 8, background: WA.ridges }),
    ...[0, 1, 2].map(() => div({ width: 8, height: 8, flex: 'none', background: WA.key, boxShadow: 'inset -1px -1px 0 #55556a' })));
  /// The transport buttons' glyphs, drawn (the skin's are a few pixels each).
  const waGlyph = (kind) => {
    const ink = '#1a1a26', tri = (w, h, left) => div({ width: w, height: h, background: ink, clipPath: left ? 'polygon(100% 0, 0 50%, 100% 100%)' : 'polygon(0 0, 100% 50%, 0 100%)' });
    const bar = (w, h) => div({ width: w, height: h, background: ink });
    const row = (...kids) => div({ display: 'flex', alignItems: 'center', gap: 1 }, ...kids);
    return { prev: row(bar(2, 10), tri(7, 10, true), tri(7, 10, true)), play: tri(9, 11), pause: row(bar(3, 10), div({ width: 2 }), bar(3, 10)), stop: bar(10, 10),
      next: row(tri(7, 10), tri(7, 10), bar(2, 10)), eject: div({ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 2 }, div({ width: 10, height: 6, background: ink, clipPath: 'polygon(50% 0, 100% 100%, 0 100%)' }), bar(10, 2)) }[kind];
  };
  P.artifacts.music = (a, t) => {
    const [track, artist, photo] = a.args;
    const who = artist.split(',')[0], where = artist.slice(who.length + 2);
    const W = a.size[0], H = a.size[1], main = 172;
    // What it says, scrolling along its display, as Winamp's title does.
    const title = `1. ${who} - ${track} (${where}) *** `;
    const cw = 7.2, tw = title.length * cw, shift = (t * 900) % tw;
    const secs = Math.floor(t * 192), clock = `${String(Math.floor(secs / 60)).padStart(2, '0')}:${String(secs % 60).padStart(2, '0')}`;
    // The spectrum analyser: 19 bars, a falling peak over each.
    const bars = Array.from({ length: 19 }, (_, k) => {
      const v = Math.abs(Math.sin(t * 47 + k * 0.61) * Math.sin(k * 1.27 + t * 17)) * (1 - k / 30);
      const h = Math.round(2 + 30 * v), peak = Math.round(2 + 30 * Math.max(v, Math.abs(Math.sin(t * 47 + k * 0.61 - 0.4) * Math.sin(k * 1.27 + t * 17 - 0.15)) * (1 - k / 30)));
      return div({ position: 'relative', width: 6, height: 32, flex: 'none' },
        div({ position: 'absolute', left: 0, bottom: 0, width: 6, height: h, background: 'linear-gradient(0deg, #13a313 0%, #c8d81c 60%, #e8401c 100%)', backgroundSize: '6px 32px', backgroundPosition: 'bottom' }),
        div({ position: 'absolute', left: 0, bottom: peak + 1, width: 6, height: 1, background: '#9a9aaa' }));
    });
    const field = (value, unit, width) => div({ display: 'flex', alignItems: 'center', gap: 4 },
      waWell({ position: 'relative', width, height: 15, display: 'flex', alignItems: 'center', justifyContent: 'flex-end', padding: '0 4px', font: WA.mono, fontSize: 11, color: WA.lcd }, value),
      div({ font: '700 9px Helvetica, Arial, sans-serif', color: '#cfcfdc', letterSpacing: '0.5px' }, unit));
    const lamp = (text, lit) => div({ font: '700 9px Helvetica, Arial, sans-serif', letterSpacing: '0.5px', color: lit ? WA.lcd : WA.dim, textShadow: lit ? '0 0 4px rgba(0,224,0,0.6)' : 'none' }, text);
    const slider = (left, top, width, at, colour) => waBox({ left, top, width, height: 12 },
      waBox({ left: 0, right: 0, top: 3, height: 6, background: colour, boxShadow: 'inset 1px 1px 0 rgba(0,0,0,0.6)' }),
      waBox({ left: (width - 14) * at, top: 0, width: 14, height: 12, background: WA.key, boxShadow: 'inset -1px -1px 0 #55556a, inset 1px 1px 0 #fff' }));
    const toggle = (text, lit) => div({ width: 26, height: 13, display: 'flex', alignItems: 'center', justifyContent: 'center', background: WA.key, boxShadow: 'inset -1px -1px 0 #55556a, inset 1px 1px 0 #fff', font: '700 8px Helvetica, Arial, sans-serif', color: lit ? '#0a7a0a' : '#3a3a4a' }, text);
    const key = (kind, pressed, width = 34) => div({ width, height: 24, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none', background: pressed ? 'linear-gradient(180deg, #8e8e9e, #b6b6c4)' : WA.key,
      boxShadow: pressed ? 'inset 1px 1px 0 #55556a' : 'inset -1px -1px 0 #55556a, inset 1px 1px 0 #fff' }, waGlyph(kind));
    // The playlist: the one track there is, and what was (or wasn't) around it.
    const rows = [[`1. ${who} - ${track}`, clock + '/03:12', true], ['2. Unknown - Drum (none survives)', '--:--'], ['3. Neanderthals - Untitled (no recordings)', '--:--'], ['4. Everyone - Singing (older than anyone knows)', '??:??']];
    const list = H - main - 16;
    return div({ position: 'relative', width: W, height: H, background: '#0d0d16', overflow: 'hidden', userSelect: 'none', boxShadow: '0 0 0 1px #05050a, 0 12px 36px rgba(0,0,0,0.5)' },
      // The player.
      waBox({ left: 0, top: 0, width: W, height: main, background: WA.body, boxShadow: 'inset 0 -1px 0 #0b0b12' },
        waTitle('WINAMP'),
        waWell({ left: 10, top: 24, width: 188, height: 80 },
          waBox({ left: 9, top: 13, width: 0, height: 0, borderLeft: '7px solid ' + WA.lcd, borderTop: '4.5px solid transparent', borderBottom: '4.5px solid transparent' }),
          waBox({ left: 26, top: 2, font: '700 32px ui-monospace, SFMono-Regular, Menlo, monospace', letterSpacing: '1px', color: WA.lcd, textShadow: '0 0 6px rgba(0,224,0,0.55)', lineHeight: '38px' }, clock),
          waBox({ left: 8, bottom: 5, display: 'flex', alignItems: 'flex-end', gap: 3 }, bars)),
        waWell({ left: 208, top: 24, width: W - 218, height: 20 },
          waBox({ left: 4 - shift, top: 0, height: 20, display: 'flex', alignItems: 'center', font: WA.mono, color: WA.lcd, whiteSpace: 'pre' }, title + title)),
        waBox({ left: 208, top: 52, display: 'flex', alignItems: 'center', gap: 12 },
          field('1', 'kbps', 30), field('40', 'kHz', 26), lamp('mono', true), lamp('stereo', false)),
        slider(208, 78, 150, 0.74, 'linear-gradient(90deg, #13a313, #c8d81c 70%, #e8401c)'),
        slider(366, 78, 64, 0.5, 'linear-gradient(90deg, #c8d81c, #13a313 50%, #c8d81c)'),
        waBox({ left: W - 70, top: 77, display: 'flex', gap: 4 }, toggle('EQ', false), toggle('PL', true)),
        // The seek bar.
        waBox({ left: 10, top: 112, width: W - 20, height: 12, background: '#11111c', boxShadow: 'inset 1px 1px 0 #000, inset -1px -1px 0 #55556a' },
          waBox({ left: (W - 20 - 44) * P.clamp(t, 0, 1), top: 0, width: 44, height: 12, background: WA.key, boxShadow: 'inset -1px -1px 0 #55556a, inset 1px 1px 0 #fff' })),
        waBox({ left: 10, top: 134, display: 'flex', alignItems: 'center', gap: 2 },
          key('prev'), key('play', t < 0.97), key('pause'), key('stop'), key('next'), div({ width: 8 }), key('eject', false, 30)),
        waBox({ left: 262, top: 139, display: 'flex', gap: 4 }, toggle('SHUF', false), toggle('REP', true)),
        // The logo's place, bottom right: a bolt.
        waBox({ right: 12, top: 132, width: 28, height: 28, borderRadius: 14, background: 'radial-gradient(circle at 35% 30%, #fff3b0, #e0a020 60%, #8a5a0a)', boxShadow: '0 0 0 2px #1b1b28, 0 0 0 3px #6a6a84', display: 'flex', alignItems: 'center', justifyContent: 'center' },
          div({ width: 10, height: 16, background: '#2a1a00', clipPath: 'polygon(60% 0, 0 58%, 45% 58%, 30% 100%, 100% 38%, 55% 38%)' }))),
      // The playlist editor.
      waBox({ left: 0, top: main, width: W, height: H - main, background: WA.body },
        waTitle('WINAMP PLAYLIST'),
        waWell({ left: 8, top: 20, width: list - 8, height: list - 8 }, P.Img(photo, { style: { width: '100%', height: '100%', objectFit: 'cover', display: 'block', opacity: 0.92 } })),
        waWell({ left: list + 6, top: 20, right: 8, height: list - 8, padding: '3px 0' },
          rows.map(([name, time, current]) => div({ display: 'flex', alignItems: 'center', height: 18, padding: '0 6px', gap: 8, background: current ? '#0000c6' : 'transparent', font: '600 11px Helvetica, Arial, sans-serif', color: current ? '#fff' : WA.lcd },
            div({ flex: '1 1 0', minWidth: 0, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }, name),
            div({ flex: 'none', font: WA.mono, fontSize: 11 }, time))))));
  };

  // ---- VoiceMemoApp
  P.artifacts.voiceMemo = (a, t) => {
    const two = (n) => String(n).padStart(2, '0');
    return V({ spacing: 14, style: { color: P.Desk.text(), background: P.Desk.gray(0.1), justifyContent: 'center' } },
      T(a.args[0], { size: 18, weight: 'semibold', nowrap: true }),
      T('4 October 1957 · 20.005 MHz', { size: 11, color: P.sys('secondary'), nowrap: true }),
      H({ spacing: 2, style: { height: 50 } }, Array.from({ length: 70 }, (_, k) => {
        const phase = (k * 0.05 + t * 3) % 0.6;
        return div({ width: 3, height: phase < 0.3 ? 40 : 3, borderRadius: 1, background: P.sys('red'), flex: 'none' });
      })),
      T(`00:${two(Math.trunc(t * 30))}.${two(Math.trunc(t * 3000) % 100)}`, { size: 26, weight: 'light', digits: true, nowrap: true }),
      T('beep… beep… beep…', { size: 12, color: P.sys('secondary'), nowrap: true }));
  };

  // ---- DiffApp
  const diffRuns = [[3], [1, 1], [2], [2, 0], [3], [0, 1], [2], [1, 1], [2]];   // [n] the same on both sides; [left, right] a difference
  const bases = ['A', 'C', 'G', 'T'];
  const M64 = (1n << 64n) - 1n;
  const diffLines = new Map();
  const diffLine = (seed) => {
    let line = diffLines.get(seed);
    if (!line) {
      line = [];
      for (let k = 0; k < 34; k++) {
        let hh = (BigInt(seed * 1000 + k + 1) * 0x9E3779B97F4A7C15n) & M64;
        hh ^= hh >> 29n; hh = (hh * 0xBF58476D1CE4E5B9n) & M64; hh ^= hh >> 32n;
        line.push(bases[Number(hh % 4n)]);
      }
      diffLines.set(seed, line);
    }
    return line;
  };
  P.artifacts.diff = (a, t) => {
    const [left, right, verdict] = a.args, [W, Ht] = a.size;
    const headH = Math.ceil(Math.max(P.lineHeight(11), P.symSize('arrow.left.arrow.right', 11)[1])) + 12, namesH = P.lineHeight(11) + 8, verdictH = P.lineHeight(17) + 20;
    const ch = Ht - headH - namesH - verdictH;
    const canvas = P.Canvas(W, ch, (ctx, w, h) => {
      const gutter = 44, rowH = 15, top = 8, pane = (w - gutter) / 2, leftX = 0, rightX = pane + gutter, numW = 26;
      const mono = { size: 10.5, design: 'monospaced' };
      ctx.font = font(mono);
      const charW = ctx.measureText('A').width;
      const blue = [0.35, 0.55, 1], red = [1, 0.35, 0.35], green = [0.3, 0.8, 0.4];
      ctx.fillStyle = P.Desk.gray(0.16); ctx.fillRect(pane, 0, gutter, h);
      const text = (cs, x, y, number, color, marks, mark) => {
        ctxText(ctx, String(number), x + numW - 4, y + rowH / 2, { size: 9, digits: true, color: P.Desk.text(0.3), anchor: 'trailing' });
        if (marks) for (const m of marks) { roundRect(ctx, x + numW + 4 + m * charW - 0.5, y + 1, charW + 1, rowH - 2, 2); ctx.fillStyle = mark; ctx.fill(); }
        ctxText(ctx, cs.join(''), x + numW + 4, y + rowH / 2, Object.assign({ color, anchor: 'leading', dy: -0.5 }, mono));
      };
      let l = 0, r = 0, seed = 0, diff = 0;
      for (const run of diffRuns) {
        if (run.length === 1) {
          for (let n = 0; n < run[0]; n++) {
            const cs = diffLine(seed);
            text(cs, leftX, top + l * rowH, l + 1, P.Desk.text(0.75));
            text(cs, rightX, top + r * rowH, r + 1, P.Desk.text(0.75));
            l++; r++; seed++;
          }
          continue;
        }
        const [nl, nr] = run;
        const shown = smooth(t, 0.08 + 0.14 * diff, 0.16 + 0.14 * diff);
        diff++;
        const c = nl === 0 ? green : nr === 0 ? red : blue, col = (o) => P.rgb(c[0], c[1], c[2], o);
        const ly0 = top + l * rowH, ly1 = ly0 + nl * rowH, ry0 = top + r * rowH, ry1 = ry0 + nr * rowH;
        ctx.fillStyle = col(0.22 * shown);
        if (nl > 0) ctx.fillRect(leftX, ly0, pane, ly1 - ly0);
        if (nr > 0) ctx.fillRect(rightX, ry0, pane, ry1 - ry0);
        ctx.fillStyle = col(shown);
        if (nl === 0) ctx.fillRect(leftX, ly0 - 1, pane, 2);
        if (nr === 0) ctx.fillRect(rightX, ry0 - 1, pane, 2);
        const gl = pane, gr = pane + gutter, mid = pane + gutter / 2;
        ctx.beginPath();
        ctx.moveTo(gl, ly0 - (nl === 0 ? 1 : 0));
        ctx.bezierCurveTo(mid, ly0, mid, ry0, gr, ry0 - (nr === 0 ? 1 : 0));
        ctx.lineTo(gr, ry1 + (nr === 0 ? 1 : 0));
        ctx.bezierCurveTo(mid, ry1, mid, ly1, gl, ly1 + (nl === 0 ? 1 : 0));
        ctx.closePath();
        ctx.fillStyle = col(0.35 * shown); ctx.fill();
        ctx.strokeStyle = col(0.9 * shown); ctx.lineWidth = 1; ctx.stroke();
        for (let n = 0; n < Math.max(nl, nr); n++) {
          const cs = diffLine(seed), other = cs.slice();
          const marks = nl > 0 && nr > 0 ? [...new Set([((seed * 7) % 30) + 2, ((seed * 11) % 30) + 3])] : [];
          for (const m of marks) other[m] = bases[(bases.indexOf(cs[m]) + 2) % 4];
          if (n < nl) text(cs, leftX, ly0 + n * rowH, l + n + 1, P.Desk.text(0.9), marks, col(0.55 * shown));
          if (n < nr) text(nl > 0 ? other : cs, rightX, ry0 + n * rowH, r + n + 1, P.Desk.text(0.9), marks, col(0.55 * shown));
          seed++;
        }
        l += nl; r += nr;
      }
    }, { background: P.Desk.gray(0.1) });
    const nameT = (s) => T(s, { size: 11, weight: 'semibold', color: P.Desk.text(0.85), align: 'center', nowrap: true, style: { flex: '1 1 0' } });
    return V({ spacing: 0, style: { alignItems: 'stretch', justifyContent: 'flex-start' } },
      H({ style: { padding: '6px 10px', background: P.Desk.gray(0.2), height: headH } },
        Label('4 differences', 'arrow.left.arrow.right', { size: 11, color: P.Desk.text(0.7), nowrap: true }), Spacer(),
        T('Actions: Choose left', { size: 11, color: P.Desk.text(0.5), nowrap: true })),
      H({ spacing: 0, style: { padding: '4px 0', background: P.Desk.gray(0.16) } }, nameT(left), div({ width: 44, height: 1, flex: 'none' }), nameT(right)),
      canvas,
      div({ background: P.Desk.gray(0.18), padding: 10, opacity: smooth(t, 0.7, 0.8), display: 'flex', justifyContent: 'center' },
        T(verdict, { size: 17, weight: 'semibold', color: P.Desk.text(), nowrap: true })));
  };

  // ---- CodeApp
  const codeKeywords = new Set(['law', 'if', 'else', 'return', 'let', 'var', 'func', 'true', 'false']);
  const isLetter = (c) => /\p{L}/u.test(c), isNumber = (c) => /\p{N}/u.test(c);
  /// One line, coloured: [[text, colour], …].
  const highlight = (line) => {
    const r = line.indexOf('//');
    if (r >= 0) return highlight(line.slice(0, r)).concat([[line.slice(r), P.rgb(0.42, 0.6, 0.33)]]);
    const out = [];
    let word = '';
    const flush = (next) => {
      if (!word) return;
      const first = chars(word)[0];
      const color = codeKeywords.has(word) ? P.rgb(0.78, 0.47, 0.86) : isNumber(first) ? P.rgb(0.71, 0.81, 0.66) : first === '.' ? P.rgb(0.31, 0.76, 0.85)
        : next === '(' ? P.rgb(0.86, 0.86, 0.67) : P.rgb(0.61, 0.86, 1);
      out.push([word, color]);
      word = '';
    };
    const cs = chars(line);
    cs.forEach((ch, n) => {
      if (isLetter(ch) || isNumber(ch) || (ch === '.' && word === '' && n + 1 < cs.length && isLetter(cs[n + 1]))) word += ch;
      else { flush(ch); out.push([ch, P.white(0.8)]); }
    });
    flush(null);
    return out;
  };
  P.artifacts.code = (a, t) => {
    const [file, language, code] = a.args;
    const cs = chars(code);
    const typed = cs.slice(0, Math.trunc(cs.length * smooth(t, 0.03, 0.85))).join('');
    const folder = file.startsWith('luca/') ? ['luca', 'CHANGELOG (empty)'] : file.startsWith('diamond-sutra/') ? ['diamond-sutra', 'sutra.txt'] : ['babylon', 'ur-nammu.law'];
    const all = typed.split('\n');
    const first = Math.max(0, all.length - 26);
    const lines = all.slice(first);
    const mono = { size: 14, design: 'monospaced', nowrap: true };
    const lh = P.lineHeight(14, 'monospaced');
    return H({ spacing: 0, style: { alignItems: 'stretch', overflow: 'hidden' } },
      // (The column is as wide as its widest row, and centred in the sidebar: .frame(width:) centres.)
      div({ padding: 10, width: 150, flex: 'none', background: P.rgb(0.15, 0.15, 0.16), display: 'flex', justifyContent: 'center', alignItems: 'flex-start' }, V({ align: 'leading', spacing: 6, style: { flex: 'none' } },
        T('EXPLORER', { size: 10, weight: 'semibold', color: P.white(0.55), nowrap: true }),
        Label(folder[0], 'chevron.down', { size: 11, color: P.white(0.75), nowrap: true }),
        Label(file.split('/').pop(), 'doc.text', { size: 11, color: '#fff', nowrap: true, style: { padding: '3px 4px', borderRadius: 3, background: P.white(1, 0.1) } }),
        Label(folder[1], 'doc.text', { size: 11, color: P.white(0.6), nowrap: true }))),
      V({ spacing: 0, style: { flex: '1 1 0', minWidth: 0, alignItems: 'stretch' } },
        H({ spacing: 0, style: { background: P.rgb(0.17, 0.17, 0.18) } },
          T(file, { size: 11, color: '#fff', nowrap: true, style: { padding: '6px 12px', background: P.rgb(0.12, 0.12, 0.13) } })),
        H({ align: 'top', spacing: 10, style: { padding: 10, flex: '1 1 0', minHeight: 0, background: P.rgb(0.12, 0.12, 0.13), overflow: 'hidden' } },
          V({ align: 'trailing', spacing: 2 }, Array.from({ length: Math.max(1, lines.length) }, (_, n) => T(String(first + n + 1), Object.assign({ color: P.white(n === lines.length - 1 ? 0.8 : 0.4) }, mono)))),
          V({ align: 'leading', spacing: 2 }, lines.map((line, n) => runs(highlight(line).concat([[n === lines.length - 1 && Math.trunc(t * 20) % 2 === 0 ? '▏' : '', '#fff']]),
            // (An empty line is as tall as any other: its number in the gutter stays beside it.)
            Object.assign({ style: { height: lh } }, mono))))),
        H({ style: { padding: '3px 10px', background: P.rgb(0, 0.48, 0.8), color: '#fff' } },
          T(language, { size: 10, nowrap: true }), Spacer(),
          T(`Ln ${all.length}, Col ${chars(all[all.length - 1] || '').length + 1}`, { size: 10, digits: true, nowrap: true }), T('UTF-8', { size: 10, nowrap: true }))));
  };

  // ---- math, LatexApp
  /// Swift's math(_:size:): _{…} subscripts and ^{…} superscripts, in a serif italic. A P.T (opts as its; color and so on).
  const math = (s, size, o = {}) => {
    const parts = [];
    let rest = s;
    for (;;) {
      const i = rest.search(/[_^]/);
      if (i < 0) break;
      parts.push(rest.slice(0, i));
      const sub = rest[i] === '_';
      let after = rest.slice(i + 1), piece;
      const close = after.indexOf('}');
      if (after[0] === '{' && close >= 0) { piece = after.slice(1, close); after = after.slice(close + 1); }
      else { piece = chars(after).slice(0, 1).join(''); after = after.slice(piece.length); }
      // (baselineOffset: up for a superscript, down for a subscript.)
      parts.push(P.el('span', { style: { fontSize: size * 0.62, position: 'relative', top: sub ? size * 0.22 : -size * 0.38 } }, piece));
      rest = after;
    }
    parts.push(rest);
    return T(parts.filter((p) => p !== ''), Object.assign({ size, design: 'serif', italic: true, nowrap: true }, o));
  };
  P.x.math = math;
  const paper = P.rgb(0.96, 0.94, 0.89);
  /// ProgressView().controlSize(.mini): the spinner, standing still.
  const spinner = (side, color) => P.Canvas(side, side, (ctx) => {
    for (let k = 0; k < 8; k++) {
      const an = (k / 8) * 2 * Math.PI - Math.PI / 2;
      ctx.beginPath();
      ctx.moveTo(side / 2 + Math.cos(an) * side * 0.24, side / 2 + Math.sin(an) * side * 0.24);
      ctx.lineTo(side / 2 + Math.cos(an) * side * 0.46, side / 2 + Math.sin(an) * side * 0.46);
      ctx.strokeStyle = color(0.12 + 0.3 * (k / 7)); ctx.lineWidth = side * 0.1; ctx.lineCap = 'round'; ctx.stroke();
    }
  });
  // Boltzmann's paper as a TeX document: the source typed in, a compile (its log scrolling where the PDF will be),
  // then the page: a title, the formula, a few lines of what it says, and his grave in Vienna's Zentralfriedhof,
  // drawn, with the formula carved over his bust. (He never wrote it in this form: Planck did, in 1900, and named k.)
  const Latex = (P.x.Latex = {
    title: 'On the Relation between the Second Law and Probability',
    body: [
      'A gas can be arranged, molecule by molecule, in W different ways that look the same from outside.',
      'The more ways a state can happen, the likelier it is; so the gas drifts toward the states with the most.',
      'Entropy measures that count: S grows as its logarithm, and heat runs downhill because disorder is the likely thing.',
    ],
    note: 'Written this way by Planck in 1900, who named the constant k after him.',
    log: ['This is TeX, Version 3.141592653', '(./entropy.tex', 'LaTeX2e <1877-10-11>', '(article.cls  Document Class: article)', '(amsmath.sty)', '(./grave.tex', ' Zentralfriedhof, Vienna: 1 bust, marble)', 'Overfull \\hbox (molecules) in paragraph 2', '[1]', 'Output written on entropy.pdf (1 page).'],
  });
  Latex.typed = (t) => smooth(t, 0.03, 0.5);
  Latex.compiling = (t) => t > 0.5 && t < 0.66;
  /// His grave: a tall plinth, his bust on it, and the formula on the stone above.
  const grave = (w, h, formula) => P.Canvas(w, h, (ctx) => {
    const cx = w / 2, stone = '#e9e7e2', shade = '#c9c5bd', ink = 'rgba(40,36,30,0.85)';
    // The tall stone behind, with the formula across its top.
    ctx.fillStyle = '#d8d4cc'; ctx.fillRect(cx - w * 0.36, 6, w * 0.72, h - 22);
    ctx.strokeStyle = 'rgba(0,0,0,0.25)'; ctx.lineWidth = 0.6; ctx.strokeRect(cx - w * 0.36 + 0.5, 6.5, w * 0.72 - 1, h - 23);
    ctx.font = `italic ${Math.round(w * 0.105)}px ${P.family('serif')}`; ctx.fillStyle = 'rgba(30,30,30,0.8)'; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillText(formula, cx, 20);
    // The bust: shoulders, neck, head with his beard.
    const by = h * 0.47;
    ctx.fillStyle = stone; ctx.strokeStyle = ink; ctx.lineWidth = 0.7;
    ctx.beginPath(); ctx.moveTo(cx - w * 0.24, by + h * 0.12); ctx.quadraticCurveTo(cx - w * 0.22, by - h * 0.02, cx - w * 0.07, by - h * 0.03);
    ctx.lineTo(cx + w * 0.07, by - h * 0.03); ctx.quadraticCurveTo(cx + w * 0.22, by - h * 0.02, cx + w * 0.24, by + h * 0.12); ctx.closePath(); ctx.fill(); ctx.stroke();
    ctx.beginPath(); ctx.ellipse(cx, by - h * 0.13, w * 0.1, h * 0.1, 0, 0, 2 * Math.PI); ctx.fill(); ctx.stroke();
    // His hair, swept back, and the full beard down over his collar.
    ctx.fillStyle = shade; ctx.beginPath(); ctx.ellipse(cx, by - h * 0.19, w * 0.1, h * 0.045, 0, Math.PI, 2 * Math.PI); ctx.fill();
    ctx.beginPath(); ctx.moveTo(cx - w * 0.095, by - h * 0.13); ctx.quadraticCurveTo(cx - w * 0.1, by + h * 0.02, cx, by + h * 0.05); ctx.quadraticCurveTo(cx + w * 0.1, by + h * 0.02, cx + w * 0.095, by - h * 0.13);
    ctx.quadraticCurveTo(cx, by - h * 0.08, cx - w * 0.095, by - h * 0.13); ctx.fill(); ctx.strokeStyle = 'rgba(40,36,30,0.35)'; ctx.stroke();
    ctx.fillStyle = 'rgba(40,36,30,0.45)'; ctx.fillRect(cx - w * 0.05, by - h * 0.145, w * 0.025, 1); ctx.fillRect(cx + w * 0.025, by - h * 0.145, w * 0.025, 1);
    // The plinth, and the name on it.
    const py = by + h * 0.12;
    const g = ctx.createLinearGradient(cx - w * 0.27, 0, cx + w * 0.27, 0); g.addColorStop(0, '#f2f0eb'); g.addColorStop(1, shade);
    ctx.fillStyle = g; ctx.fillRect(cx - w * 0.27, py, w * 0.54, h - 16 - py); ctx.strokeRect(cx - w * 0.27 + 0.5, py + 0.5, w * 0.54 - 1, h - 17 - py);
    ctx.font = `600 ${Math.max(5.5, w * 0.06)}px ${P.family('serif')}`; ctx.fillStyle = 'rgba(40,36,30,0.75)';
    ctx.fillText('LUDWIG', cx, py + 10); ctx.fillText('BOLTZMANN', cx, py + 18);
    ctx.font = `${Math.max(5, w * 0.05)}px ${P.family('serif')}`; ctx.fillText('1844 – 1906', cx, py + 26);
    // The gravel, and a little green either side.
    ctx.fillStyle = '#b9b3a6'; ctx.fillRect(0, h - 16, w, 16);
    ctx.fillStyle = '#7f9a6a'; for (const x of [6, w - 20]) { ctx.beginPath(); ctx.ellipse(x + 7, h - 18, 9, 7, 0, 0, 2 * Math.PI); ctx.fill(); }
  });
  P.artifacts.latex = (a, t) => {
    const [file, author, source, typeset, caption] = a.args;
    const code = ['\\documentclass{article}', '\\usepackage{amsmath}', `\\title{${Latex.title}}`, `\\author{${author}}`, '\\begin{document}', '\\maketitle', '',
      Latex.body[0].slice(0, 34) + '…', '', '\\begin{align*}'].concat(source.map((s) => '  ' + s + ' \\\\'),
      ['\\end{align*}', '', `\\footnote{${Latex.note.slice(0, 26)}…}`, '\\input{grave}  % Zentralfriedhof', '\\end{document}']).join('\n');
    const cs = chars(code);
    const typed = cs.slice(0, Math.trunc(cs.length * Latex.typed(t))).join('');
    const compiling = Latex.compiling(t), compiled = t >= 0.66, half = a.size[0] / 2, paneH = a.size[1] - 38;
    // The log, a line at a time, scrolled to its end.
    const logLines = Latex.log.slice(0, Math.max(1, Math.ceil(Latex.log.length * smooth(t, 0.5, 0.64))));
    const log = V({ align: 'leading', spacing: 2, style: { padding: 10, alignSelf: 'stretch', flex: '1 1 0', justifyContent: 'flex-end', overflow: 'hidden', background: P.rgb(0.1, 0.1, 0.12) } },
      logLines.map((l) => T(l, { size: 9.5, design: 'monospaced', nowrap: true, color: /^Overfull/.test(l) ? P.rgb(0.95, 0.75, 0.3) : /^Output/.test(l) ? P.rgb(0.5, 0.9, 0.55) : P.white(0.75) })));
    const serif = (s, size, o = {}) => T(s, Object.assign({ size, design: 'serif', color: '#000' }, o));
    const textW = half - 28 - 96 - 10;
    const page = H({ spacing: 10, align: 'top', style: { width: '50%', flex: 'none', padding: '12px 14px 0', background: paper, opacity: smooth(t, 0.66, 0.7) } },
      V({ align: 'leading', spacing: 5, style: { width: textW, flex: 'none' } },
        serif(Latex.title, 11, { weight: 'bold', style: { width: textW } }),
        T(author, { size: 9, design: 'serif', color: P.white(0.35), nowrap: true }),
        div({ alignSelf: 'center', padding: '3px 0' }, typeset.map((line) => math(line, 19, { color: '#000' }))),
        Latex.body.map((s) => serif(s, 8.5, { color: P.white(0.15), style: { width: textW } })),
        div({ width: 40, height: 0.5, background: P.white(0.5), marginTop: 2 }),
        serif('¹ ' + Latex.note, 7, { color: P.white(0.4), style: { width: textW } })),
      V({ spacing: 3, style: { width: 96, flex: 'none' } },
        grave(96, 150, typeset[0] || 'S = k log W'),
        serif(caption, 7, { color: P.white(0.4), italic: true, align: 'center', style: { width: 96 } })));
    return V({ spacing: 0, style: { alignItems: 'stretch' } },
      H({ style: { padding: 10, background: P.Desk.gray(0.2), color: P.Desk.text() } },
        T(file, { size: 12, weight: 'semibold', nowrap: true }), Spacer(),
        compiled ? T('1 page · 1 warning', { size: 10.5, color: P.Desk.text(0.55), nowrap: true, style: { marginRight: 10 } }) : null,
        H({ spacing: 6, style: { padding: '5px 10px', borderRadius: 6, background: P.rgb(0.2, 0.55, 0.3, compiling ? 0.6 : 1) } },
          compiling ? spinner(10, (o) => P.Desk.text(o)) : Sym('arrow.clockwise', { size: 12, weight: 'semibold' }), T(compiling ? 'Compiling…' : 'Recompile', { size: 12, weight: 'semibold', nowrap: true }))),
      H({ spacing: 0, style: { flex: '1 1 0', minHeight: 0, alignItems: 'stretch' } },
        div({ width: '50%', flex: 'none', padding: 10, background: P.rgb(0.12, 0.13, 0.17), overflow: 'hidden', display: 'flex', flexDirection: 'column', justifyContent: 'flex-start' },
          T(typed + (compiled || compiling || Math.trunc(t * 24) % 2 === 1 ? '' : '▍'), { size: 9.5, design: 'monospaced', color: P.rgb(0.85, 0.9, 1), style: { maxHeight: paneH - 20 } })),
        compiled ? page : compiling ? V({ spacing: 0, style: { width: '50%', flex: 'none', alignItems: 'stretch' } }, log)
          : V({ spacing: 0, style: { width: '50%', flex: 'none', background: paper, justifyContent: 'center' } }, T('PDF', { size: 11, color: P.white(0.6) }))));
  };

  // ---- CallApp
  P.artifacts.call = (a, t) => {
    const [, people, chat] = a.args, W = a.size[0];
    const speaker = Math.trunc(t * 8) % Math.max(1, people.length);
    const cols = people.length > 4 ? 3 : 2, cellH = people.length > 4 ? 124 : 140, cellW = (W - 24 - 8 * (cols - 1)) / cols;
    const tints = [P.rgb(0.75, 0.55, 0.4), P.rgb(0.6, 0.55, 0.5), P.rgb(0.55, 0.5, 0.6), P.rgb(0.7, 0.55, 0.48)];
    const hasPicture = (key) => /^call-/.test(key);
    const cell = (p, k) => {
      const joined = t > 0.05 + (0.5 / Math.max(1, people.length)) * k;
      const fill = { position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center' };
      let inside;
      if (joined && p[0] === 'camera-off') inside = div(Object.assign({ gap: 6 }, fill),
        div({ width: 54, height: 54, borderRadius: '50%', background: P.rgb(0.35, 0.4, 0.75), display: 'flex', alignItems: 'center', justifyContent: 'center' }, T(chars(p[1])[0], { size: 26, weight: 'semibold', color: '#fff' })),
        Sym('video.slash.fill', { size: 11, color: P.white(1, 0.5) }));
      else if (joined && hasPicture(p[0])) inside = P.Img(p[0], { style: { position: 'absolute', inset: 0, borderRadius: 8 } });
      else if (joined) inside = div(fill, Sym(p[0], { size: 60, color: tints[k % 4] }));
      else inside = div(fill, T('Joining…', { size: 12, color: P.sys('secondary') }));
      return div({ position: 'relative', height: cellH, borderRadius: 8, background: P.white(0.2), minWidth: 0 },
        inside,
        H({ spacing: 4, style: { position: 'absolute', left: 6, bottom: 6, maxWidth: 'calc(100% - 12px)', padding: '3px 6px', borderRadius: 99, background: 'rgba(0,0,0,0.5)', color: '#fff' } },
          Sym(k === speaker && joined ? 'mic.fill' : 'mic.slash.fill', { size: 9 }),
          T(p[1], { size: 11, weight: 'medium', style: { width: twoLineWidth(p[1], cellW - 24 - 4 - P.symSize('mic.slash.fill', 9)[0], 11, 'medium') } })),
        k === speaker && joined && stroke(P.sys('green'), 2, 8));
    };
    return V({ spacing: 8, style: { padding: 12, background: P.white(0.1), justifyContent: 'center', alignItems: 'stretch' } },
      div({ display: 'grid', gridTemplateColumns: `repeat(${cols}, minmax(0, 1fr))`, gap: 8 }, people.map(cell)),
      H({}, T(chat, { size: 12, color: '#fff', style: { padding: 8, borderRadius: 8, background: P.sys('blue', 0.8), opacity: smooth(t, 0.6, 0.75) } })),
      H({ spacing: 16, style: { justifyContent: 'center' } },
        ['mic.fill', 'video.fill', 'rectangle.on.rectangle', 'message.fill'].map((s) => div({ width: 34, height: 34, borderRadius: '50%', background: P.white(0.25), display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, Sym(s, { size: 14, color: '#fff' }))),
        T('Leave', { size: 12, weight: 'semibold', color: '#fff', nowrap: true, style: { padding: '8px 14px', borderRadius: 99, background: P.sys('red') } })));
  };

  // ---- MailApp
  const inboxes = {
    'James Clerk Maxwell': ['1867', [['William Thomson', 'I shall call him a demon'], ['P. G. Tait', 'Re: Re: quaternions']]],
    'Fernando Corbató': ['1963', [['Operations', 'The 7094 is down for maintenance at 2 am'], ['ARPA', 'Re: Project MAC funding']]],
    'Imperator Caesar Augustus': ['27 BCE', [['The Senate', 'Re: Re: titles (how about “Augustus”?)'], ['Livia', 'Dinner. And do stop saying “restored”']]],
  };
  P.artifacts.mail = (a, t) => {
    const [from, subject, text] = a.args;
    const [year, others] = inboxes[from] || ['1956', [['Caltech', 'Lab budget'], ['Ethyl Corp.', 'Re: your lead claims']]];
    const secondary = P.sys('secondary');
    return H({ spacing: 0, style: { alignItems: 'stretch' } },
      V({ align: 'leading', spacing: 0, style: { width: 220, flex: 'none', background: P.Desk.gray(0.15), justifyContent: 'flex-start', alignItems: 'stretch' } },
        [[from, subject, true]].concat(others.map((o) => [o[0], o[1], false])).map((m, k) => V({ align: 'leading', spacing: 2, style: { padding: 10, color: P.Desk.text(), background: k === 0 && t >= 0.2 ? P.sys('ns:accent', 0.6) : 'transparent' } },
          H({ style: { alignSelf: 'stretch' } },
            m[2] && t < 0.2 && div({ width: 7, height: 7, borderRadius: '50%', background: P.sys('blue'), flex: 'none' }),
            T(m[0], { size: 12, weight: 'semibold', style: { textWrap: 'balance' } }), Spacer(8), T(year, { size: 10, color: secondary, nowrap: true })),
          T(m[1], { size: 11, color: secondary })))),
      V({ align: 'leading', spacing: 10, style: { padding: 16, flex: '1 1 0', minWidth: 0, color: P.Desk.text(), background: P.Desk.gray(0.11), opacity: smooth(t, 0.2, 0.35), justifyContent: 'flex-start' } },
        T(subject, { size: 18, weight: 'bold' }),
        T('From: ' + from, { size: 11, color: secondary }),
        div({ height: 1, alignSelf: 'stretch', background: P.sys('ns:separator') }),
        T(text, { size: 14, lineSpacing: 4 })));
  };

  // ---- EarlyWeatherView
  P.x.weatherSize = [360, 440];
  const wx = (temp, sky, symbol, o2, uv) => ({ temp, sky, symbol, o2, uv });
  const wxMagma = wx(230, 'Magma ocean, cooling', 'flame.fill', 'none', 'Extreme');
  const wxSteam = wx(150, 'Steam', 'cloud.fog.fill', 'none', 'Extreme');
  const wxRain = wx(90, 'Rain for millions of years', 'cloud.heavyrain.fill', 'none', 'Extreme');
  // (One for each event of the Microbial Earth, in order.)
  const wxStates = [
    wx(40, 'Hazy', 'sun.haze.fill', 'none', 'Extreme'), wx(40, 'Hazy', 'sun.haze.fill', 'none', 'Extreme'),
    wx(45, 'Meteor showers', 'sparkles', 'none', 'Extreme'),
    wx(32, 'Hazy', 'sun.haze.fill', 'none', 'Extreme'),
    wx(28, 'Methane haze', 'smoke.fill', 'none', 'Extreme'),
    wx(26, 'Methane haze', 'smoke.fill', 'trace', 'Extreme'),
    wx(20, 'Clearing', 'sun.max.fill', '~1%', 'Very high'), wx(-40, 'Snow', 'snowflake', '~1%', 'High'), wx(15, 'Clear', 'sun.max.fill', '~1%', 'Low'),
  ];
  const wxOxidation = 6;   // the Great Oxidation's place among them: the sky turns blue and the oceans rust from here on
  /// Swift's .rounded() (halves away from zero).
  const rounded = (x) => Math.sign(x) * Math.round(Math.abs(x));
  P.x.EarlyWeatherView = { states: wxStates };
  P.views.earlyWeather = (event, lu) => {
    const s = wxStates, early = [wxMagma, wxSteam, wxRain];
    const a = event < 0 ? early[Math.max(0, 3 + event)] : s[Math.min(event, s.length - 1)];
    const prev = event <= -3 ? { temp: 1200 } : event < 0 ? early[2 + event] : event === 0 ? wxRain : s[Math.min(event, s.length - 1) - 1];
    const temp = rounded(prev.temp + (a.temp - prev.temp) * smooth(lu, 0.05, 0.6));
    const cold = a.temp < 0;
    const row = (symbol, label, value) => H({ style: { alignSelf: 'stretch' } },
      Label(label, symbol, { size: 11, nowrap: true, style: { opacity: 0.85 } }), Spacer(), T(value, { size: 12, weight: 'semibold', nowrap: true }));
    const colors = event === -3 ? [[0.75, 0.25, 0.1], [0.95, 0.55, 0.2]] : cold ? [[0.45, 0.6, 0.85], [0.75, 0.85, 0.95]] : event >= wxOxidation ? [[0.3, 0.55, 0.9], [0.55, 0.75, 0.95]] : [[0.8, 0.55, 0.35], [0.9, 0.72, 0.5]];
    return V({ spacing: 4, style: { padding: 16, color: '#fff', background: `linear-gradient(180deg, ${P.arr(colors[0])}, ${P.arr(colors[1])})`, justifyContent: 'center' } },
      T('Earth', { size: 20, weight: 'medium', nowrap: true }),
      T(String(temp).replace('-', '−').replace('−', '-') + '°', { size: 60, weight: 'thin', digits: true, nowrap: true }),
      Label(a.sky, a.symbol, { size: 13, weight: 'medium', nowrap: true }),
      Spacer(6),
      V({ spacing: 8, style: { padding: 12, borderRadius: 12, background: P.white(1, 0.15), alignSelf: 'stretch' } },
        row('aqi.medium', 'Oxygen', a.o2),
        row('sun.max.trianglebadge.exclamationmark', 'UV index', a.uv),
        row('sun.min.fill', 'Sun', '~80% of today\'s brightness'),
        row('drop.fill', 'Oceans', event === -3 ? 'none yet' : event === -2 ? 'the first water' : event === -1 ? 'filling' : 'global, iron-rich' + (event >= wxOxidation ? ', rusting' : ''))));
  };

  // ---- EarthBirthView
  const noiseCache = new Map();
  const noise = (i, salt) => {
    const key = i * 4096 + salt;
    let v = noiseCache.get(key);
    if (v === undefined) {
      let z = (BigInt(i * 7919 + salt * 104729 + 31) + 0x9E3779B97F4A7C15n) & M64;
      z = ((z ^ (z >> 30n)) * 0xBF58476D1CE4E5B9n) & M64;
      z = ((z ^ (z >> 27n)) * 0x94D049BB133111EBn) & M64;
      z ^= z >> 31n;
      v = Number(z >> 11n) / 9007199254740992;
      noiseCache.set(key, v);
    }
    return v;
  };
  const disc = (ctx, x, y, r, fill) => { if (!(r > 0)) return; ctx.beginPath(); ctx.arc(x, y, r, 0, 2 * Math.PI); ctx.fillStyle = fill; ctx.fill(); };
  const radial = (ctx, cx, cy, r, colors) => { const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, r); colors.forEach((c, k) => g.addColorStop(k / (colors.length - 1), c)); return g; };
  const orange = () => P.data.systemColors[P.dark ? 'dark' : 'light'].swiftuiOrange;
  /// EarthBirthView.paint(ctx, size, u:, time:, stars:): the young Earth at `u`, into a canvas of w × h points.
  const paintEarth = (ctx, w, h, u, time, stars = true) => {
    const or = orange(), orangeA = (o) => P.arr(or, o);
    if (stars) for (let k = 0; k < 80; k++) disc(ctx, w * noise(k, 1), h * noise(k, 2), 0.6 + noise(k, 3), P.white(1, 0.25 + 0.5 * noise(k, 4)));
    const shrunk = smooth(u, 0.4, 0.5);
    const cx = w * 0.5, cy = h * 0.5 - 2 * shrunk;
    const R0 = Math.min(w, h) * (0.3 + 0.11 * shrunk);
    const grow = smooth(u, 0, 0.18);
    const R = R0 * (0.65 + 0.35 * grow);
    const oceans = smooth(u, 0.78, 0.96);
    const labels = 1 - smooth(u, 0.4, 0.46);

    if (u < 0.2) {
      for (let k = 0; k < 18; k++) {
        const t0 = noise(k, 5) * 0.16, f = smooth(u, t0, t0 + 0.04);
        if (!(f > 0 && f < 1)) continue;
        const an = noise(k, 6) * 2 * Math.PI;
        const fx = cx + Math.cos(an) * R0 * 2.4, fy = cy + Math.sin(an) * R0 * 2.4, tx = cx + Math.cos(an) * R, ty = cy + Math.sin(an) * R;
        disc(ctx, fx + (tx - fx) * f, fy + (ty - fy) * f, R0 * 0.04, P.white(0.6));
      }
    }

    const moonAngle = 2.3 + (u - 0.4) * 9;
    const moonDist = R0 * (1.75 + 0.6 * smooth(u, 0.45, 1)) * (1 - 0.38 * shrunk);
    const orbX = cx + Math.cos(moonAngle) * moonDist, orbY = cy + Math.sin(moonAngle) * moonDist * 0.35;
    const settle = smooth(u, 0.7, 0.85);
    const parkX = cx + R0 * 1.18, parkY = cy - R0 * 0.78;
    const moonX = orbX + (parkX - orbX) * settle, moonY = orbY + (parkY - orbY) * settle;
    const moonR = R0 * 0.27 * smooth(u, 0.38, 0.44) * (1 - 0.25 * settle);
    const moonBehind = Math.sin(moonAngle) < 0 && settle < 0.5;
    const moonFade = 1 - smooth(u, 0.86, 0.97);
    const drawMoon = () => {
      if (!(u > 0.38 && moonFade > 0)) return;
      ctx.save(); ctx.globalAlpha = moonFade;
      disc(ctx, moonX, moonY, moonR, radial(ctx, moonX - moonR * 0.4, moonY - moonR * 0.4, moonR * 1.6, [P.white(0.85), P.white(0.45)]));
      ctx.restore();
    };
    if (moonBehind) drawMoon();

    const molten = Math.max(0.35 * (1 - smooth(u, 0.12, 0.22)), smooth(u, 0.3, 0.33) * (1 - smooth(u, 0.45, 0.62)));
    disc(ctx, cx, cy, R * 1.1, orangeA(0.3 * molten));
    disc(ctx, cx, cy, R, radial(ctx, cx - R * 0.3, cy - R * 0.3, R * 1.4, [P.rgb(0.62, 0.5, 0.38), P.rgb(0.42, 0.32, 0.24), P.rgb(0.2, 0.15, 0.12)]));
    ctx.save();
    ctx.beginPath(); ctx.arc(cx, cy, R, 0, 2 * Math.PI); ctx.clip();
    const spin = time * 0.02;
    const onSurface = (k, salt) => [cx + (((noise(k, salt) * 2.4 + spin) % 2.4) - 1.2) * R, cy + (noise(k, salt + 1) * 2 - 1) * R * 0.85];
    for (let k = 0; k < 22; k++) { const p = onSurface(k, 7); disc(ctx, p[0], p[1], R * (0.1 + 0.16 * noise(k, 9)), P.rgb(0.3, 0.22, 0.16, 0.6)); }
    ctx.save(); ctx.globalAlpha = molten;
    disc(ctx, cx, cy, R, radial(ctx, cx - R * 0.3, cy - R * 0.3, R * 1.4, [P.rgb(1, 0.85, 0.4), P.rgb(0.95, 0.35, 0.1), P.rgb(0.45, 0.08, 0.05)]));
    ctx.restore();
    const comets = 9;
    for (let k = 0; k < comets; k++) {
      const land = 0.64 + 0.034 * k, sea = smooth(u, land, land + 0.12);
      if (!(sea > 0)) continue;
      const p = onSurface(k, 20);
      disc(ctx, p[0], p[1], R * (0.12 + 0.55 * sea), P.rgb(0.15, 0.4, 0.8, 0.85));
    }
    const oceanFill = smooth(u, 0.85, 0.98);
    disc(ctx, cx, cy, R, P.rgb(0.15, 0.4, 0.8, 0.75 * oceanFill));
    if (oceanFill > 0) for (let k = 0; k < 5; k++) { const p = onSurface(k, 40); disc(ctx, p[0], p[1], R * (0.18 + 0.12 * noise(k, 42)), P.rgb(0.45, 0.36, 0.26, oceanFill)); }
    disc(ctx, cx + R * 0.9, cy + R * 0.2, R * 1.4, 'rgba(0,0,0,0.35)');
    ctx.restore();
    ctx.beginPath(); ctx.arc(cx, cy, R, 0, 2 * Math.PI); ctx.strokeStyle = P.rgb(0.6, 0.8, 1, 0.2 + 0.4 * oceans); ctx.lineWidth = 2; ctx.stroke();
    for (let k = 0; k < comets; k++) {
      const land = 0.64 + 0.034 * k, f = smooth(u, land - 0.05, land);
      if (!(f > 0 && f < 1)) continue;
      const target = onSurface(k, 20), an = noise(k, 21) * 2 * Math.PI;
      const fx = target[0] + Math.cos(an) * R0 * 2.5, fy = target[1] + Math.sin(an) * R0 * 2.5;
      const px = fx + (target[0] - fx) * f, py = fy + (target[1] - fy) * f;
      const ex = px + Math.cos(an) * R0 * 0.5, ey = py + Math.sin(an) * R0 * 0.5;
      const g = ctx.createLinearGradient(px, py, ex, ey); g.addColorStop(0, P.white(1, 0.9)); g.addColorStop(1, 'rgba(0,0,0,0)');   // (.clear is a transparent black)
      ctx.beginPath(); ctx.moveTo(px, py); ctx.lineTo(ex, ey); ctx.strokeStyle = g; ctx.lineWidth = Math.max(2, R0 * 0.04); ctx.stroke();
      disc(ctx, px, py, Math.max(2, R0 * 0.03), P.rgb(0.85, 0.95, 1));
    }
    if (u > 0.6 && u < 0.8) ctxText(ctx, 'comets and icy bodies bring water', cx, h - 12, { dy: -0.5, size: 11, weight: 'medium', color: P.white(1, 0.8 * smooth(u, 0.62, 0.66)) });

    const conX = cx - R * 0.75, conY = cy - R * 0.6;
    if (u > 0.16 && u < 0.31) {
      const f = smooth(u, 0.16, 0.3);
      const fx = cx - R0 * 2.6, fy = cy - R0 * 1.9, px = fx + (conX - fx) * f, py = fy + (conY - fy) * f, tr = R0 * 0.5;
      ctx.beginPath(); ctx.moveTo(fx, fy); ctx.lineTo(px, py); ctx.strokeStyle = orangeA(0.25); ctx.lineWidth = tr * 0.6; ctx.stroke();
      disc(ctx, px, py, tr, radial(ctx, px - tr * 0.3, py - tr * 0.3, tr * 1.5, [P.rgb(0.75, 0.65, 0.55), P.rgb(0.35, 0.28, 0.24)]));
      ctxText(ctx, 'Theia', px, py - tr - 12, { size: 13, weight: 'semibold', color: P.white(1, labels) });
    }
    const flash = smooth(u, 0.29, 0.31) * (1 - smooth(u, 0.31, 0.37));
    if (flash > 0) disc(ctx, conX, conY, R0 * (0.4 + 1.6 * smooth(u, 0.29, 0.36)), radial(ctx, conX, conY, R0 * 2, [P.white(1, flash), orangeA(0.6 * flash), 'rgba(0,0,0,0)']));
    if (u > 0.3 && u < 0.45) {
      const spray = smooth(u, 0.3, 0.35), ring = smooth(u, 0.34, 0.39), gather = smooth(u, 0.39, 0.44);
      for (let k = 0; k < 90; k++) {
        const an = noise(k, 10) * 2 * Math.PI;
        const ox = conX + Math.cos(an) * R0 * (0.3 + 1.2 * noise(k, 11)) * spray, oy = conY + Math.sin(an) * R0 * (0.3 + 1.0 * noise(k, 11)) * spray;
        const ra = (k / 90) * 2 * Math.PI;
        const rx = cx + Math.cos(ra) * moonDist * (0.9 + 0.2 * noise(k, 12)), ry = cy + Math.sin(ra) * moonDist * 0.35;
        let px = ox + (rx - ox) * ring, py = oy + (ry - oy) * ring;
        px += (moonX - px) * gather; py += (moonY - py) * gather;
        disc(ctx, px, py, 1.6 + 1.6 * noise(k, 13), P.rgb(1, 0.7 + 0.3 * noise(k, 14), 0.4, 1 - 0.5 * gather));
      }
    }
    if (!moonBehind) drawMoon();
    if (u > 0.4) ctxText(ctx, 'Moon', moonX, moonY - moonR - 12, { size: 13, weight: 'semibold', color: P.white(1, labels * moonFade) });
  };
  P.x.EarthBirthView = { paint: paintEarth, noise };
  /// The clock the young Earth turns by (seconds, as the app's: since 2001, wrapping every 10,000).
  const earthClock = () => (Date.now() / 1000 - 978307200) % 10000;
  let earthBox = [640, 480];   // the size of the box it was last drawn in, for when the caller doesn't say
  /// EarthBirthView(u:). It fills its box; pass the box's size ([w, h], in points) when you know it, which the scenes do.
  /// `time` stops the clock (for pictures).
  P.views.earthBirth = (u, size, time) => {
    const [w, h] = size || earthBox;
    const canvas = P.Canvas(w, h, (ctx, cw, ch) => paintEarth(ctx, cw, ch, u, time === undefined || time === null ? earthClock() : time), { width: '100%', height: '100%' });
    const box = div({ position: 'relative', background: P.rgb(0.03, 0.05, 0.12), overflow: 'hidden' }, canvas);
    if (!size) requestAnimationFrame(() => {
      // (No size given: measure the box once it's on the page, and draw again if it isn't the size assumed.)
      const live = canvas.isConnected ? canvas : null, r = live && live.parentNode.getBoundingClientRect();
      if (!r || !r.width || !r.height) return;
      const scale = live.offsetWidth ? r.width / live.parentNode.offsetWidth : 1;
      const bw = live.parentNode.offsetWidth, bh = live.parentNode.offsetHeight;
      if (scale && (Math.abs(bw - live._w) > 0.5 || Math.abs(bh - live._h) > 0.5)) {
        earthBox = [bw, bh]; live._w = bw; live._h = bh; live.width = Math.round(bw * 2); live.height = Math.round(bh * 2); P.paint(live);
      }
    });
    return box;
  };
})();
