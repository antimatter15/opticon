// CosmicParodyApps.swift and CosmicParodyApps2.swift: windows that borrow the look of a familiar kind of
// app or site, each under a made-up name. `t` is how far through the event it is (0…1).
(function () {
  const P = window.P, { V, H, Z, Sym, Spacer, div, smooth } = P;
  /// P.T, with two things for landing on the app's pixels: 11 pt text sits half a point lower, and `dy` nudges
  /// a text down by that much (the app rounds each text to a pixel where it falls; these are as measured).
  const T = (text, o = {}) => {
    const dy = (o.size === 11 ? 0.5 : 0) + (o.dy || 0);
    return P.T(text, dy && !(o.style && o.style.top !== undefined) ? Object.assign({}, o, { style: Object.assign({ top: -0.5 + dy }, o.style) }) : o);
  };
  const black = '#000', white = '#fff';
  const g = (w, a = 1) => P.white(w, a);

  // ---- private helpers (not in ui.js)
  /// .frame(width:height:alignment:) around children: a box that centres (or aligns) what's in it.
  const Fr = (o, ...kids) => div(Object.assign({ display: 'flex', flex: 'none', alignItems: { top: 'flex-start', bottom: 'flex-end' }[o.v] || 'center', justifyContent: { leading: 'flex-start', trailing: 'flex-end' }[o.h] || 'center', width: o.w, height: o.h_, position: 'relative' }, o.style), ...kids);
  /// Text.padding(.horizontal, ph).frame(height: h).background(…): a label in a pill or tag.
  const Pill = (node, ph, h, style, ...more) => Fr({ h_: h, style: Object.assign({ paddingLeft: ph, paddingRight: ph }, style) }, node, ...more);
  /// .overlay(shape.stroke(color, lineWidth: lw)): the line is centred on the edge. The parent must be positioned.
  const Stroke = (color, lw = 1, radius = 0) => div({ position: 'absolute', inset: -lw / 2, border: `${lw}px solid ${color}`, borderRadius: radius === 'capsule' ? 9999 : radius ? radius + lw / 2 : 0, pointerEvents: 'none' });
  /// Divider() in a VStack (a horizontal hairline) or, with `vertical`, in an HStack.
  // (A mid grey, thin: it shows on a white page and on a dark one alike. The system's separator follows the
  // appearance, and these pages keep their own colours: on a white receipt in the dark appearance it couldn't be seen.)
  const RULE = 'rgba(128, 128, 128, 0.25)';
  const Divider = (vertical, len) => vertical ? div({ width: 1, height: len, flex: 'none', background: RULE }) : div({ height: 1, alignSelf: 'stretch', flex: 'none', background: RULE });
  const Rule = (color, h = 1) => div({ height: h, alignSelf: 'stretch', flex: 'none', background: color });
  /// A run inside a Text made of several (Text + Text).
  const S = (text, style) => P.el('span', { style }, text);
  const B = (text, style) => S(text, Object.assign({ fontWeight: 700 }, style));
  /// .font(.custom("Times New Roman", size:)).
  /// (The app draws a custom font at a whole size: 11.5 comes out as 12. Line heights are as measured in the app.)
  const tnrLine = { 11: 12, 12: 14, 13: 15, 15: 17 };
  const TNR = (text, size, o = {}) => {
    size = Math.round(size);
    return T(text, Object.assign({}, o, { size, style: Object.assign({ fontFamily: '"Times New Roman", Times, serif', lineHeight: (tnrLine[size] || Math.round(size * 1.149)) + 'px', fontWeight: o.bold ? 700 : 400, top: size === 12 ? -1 : size === 13 ? 0 : -0.5, fontKerning: 'normal' }, o.style) }));
  };
  /// A VStack that fills the rest of an HStack and lets its text wrap.
  const flexV = (o, ...kids) => V(Object.assign({}, o, { style: Object.assign({ flex: '1 1 0', minWidth: 0 }, o.style) }), ...kids);
  const photo = (key, style) => P.Img(key, { style: Object.assign({ backgroundColor: g(0.3) }, style) });
  const typed = (s, f) => { const cs = Array.from(s); return cs.slice(0, Math.round(cs.length * P.clamp(f, 0, 1))).join(''); };
  const systemFont = (size, weight = 400, family = '-apple-system, system-ui') => `${P.weight(weight)} ${size}px ${family}`;
  /// ctx.draw(Text, at:, anchor:) in a canvas: the text's box (one line high) placed by its centre or its bottom.
  const canvasText = (ctx, text, x, y, o) => {
    ctx.font = systemFont(o.size, o.weight, o.family);
    ctx.fillStyle = o.color; ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic';
    const lh = P.lineHeight(o.size), asc = o.size * 0.952, desc = o.size * 0.241, pad = (lh - asc - desc) / 2;
    const top = o.anchor === 'bottom' ? y - lh : y - lh / 2;
    ctx.fillText(text, x, top + pad + asc);
  };
  /// A wrapped Text is only as wide as its longest line in SwiftUI (CSS leaves it as wide as its container):
  /// gives the text node that width, given the most it may have. Measured once per text and width.
  const wrapCache = new Map();
  let wrapBox = null;
  const shrinkWrap = (node, maxWidth) => {
    const key = maxWidth + '|' + node.style.cssText + '|' + node.innerHTML;
    let w = wrapCache.get(key);
    if (w === undefined) {
      if (!wrapBox) { wrapBox = div({ position: 'absolute', left: -99999, top: 0, visibility: 'hidden', display: 'block' }); document.body.appendChild(wrapBox); }
      const copy = node.cloneNode(true);
      wrapBox.style.width = maxWidth + 'px'; wrapBox.replaceChildren(copy);
      const range = document.createRange(); range.selectNodeContents(copy);
      let lo = Infinity, hi = -Infinity;
      for (const r of range.getClientRects()) { lo = Math.min(lo, r.left); hi = Math.max(hi, r.right); }
      w = hi > lo ? Math.min(maxWidth, Math.ceil((hi - lo) * 2) / 2) : null;
      wrapBox.replaceChildren();
      wrapCache.set(key, w);
    }
    if (w !== null) { node.style.width = w + 'px'; node.style.flex = 'none'; }
    return node;
  };
  const root = (style, ...kids) => V({ spacing: 0, align: 'leading', style: Object.assign({ alignItems: 'stretch', overflow: 'hidden' }, style) }, ...kids);

  // ---- DocuSealDoc
  const sealYellow = P.rgb(1, 0.8, 0.1);
  P.artifacts.docuSeal = (a, t) => {
    const sealed = t > 0.5;
    const party = (name, status, symbol, color) => H({ align: 'top', spacing: 6 },
      Sym(symbol, { size: 12, color }),
      flexV({ align: 'leading', spacing: 1 }, T(name, { size: 11, weight: 'semibold', color: black }), T(status, { size: 9.5, color: g(0.4) })));
    const dashed = P.Canvas(123, 49, (ctx) => {
      if (sealed) return;
      ctx.strokeStyle = sealYellow; ctx.lineWidth = 1.5; ctx.setLineDash([4, 3]);
      ctx.beginPath(); ctx.roundRect(1.5, 1.5, 120, 46, 3); ctx.stroke();
    }, { position: 'absolute', left: -1.5, top: -1.5 });
    const green = P.sys('green'), red = P.sys('red');
    return root({},
      H({ style: { padding: '0 12px', height: 34, background: sealYellow, flex: 'none' } },
        T('DocuSeal', { size: 13, weight: 'heavy', color: black }),
        T(sealed ? 'Completed: Magna Carta.pdf' : 'Please review and seal: Magna Carta.pdf', { size: 11, color: 'rgba(0,0,0,0.8)' }),
        Spacer(),
        Pill(T(sealed ? 'DONE' : 'FINISH', { size: 10, weight: 'heavy', color: sealed ? white : 'rgba(0,0,0,0.4)' }), 12, 22, { borderRadius: 3, background: sealed ? P.rgb(0.15, 0.4, 0.85) : 'rgba(0,0,0,0.1)' })),
      H({ align: 'top', spacing: 0, style: { flex: '1 1 0', minHeight: 0, background: g(0.9), alignItems: 'stretch' } },
        div({ flex: '1 1 0', minWidth: 0, padding: 10, display: 'flex' },
          V({ align: 'leading', spacing: 7, style: { flex: '1 1 0', minWidth: 0, padding: 16, background: white, position: 'relative', color: black } },
            TNR('MAGNA CARTA', 15, { bold: true, style: { alignSelf: 'center' } }),
            TNR('John, by the grace of God King of England, to his archbishops, bishops, abbots, earls, barons… greeting.', 11, { italic: true }),
            TNR('39. No free man shall be seized or imprisoned, or stripped of his rights or possessions… except by the lawful judgement of his equals or by the law of the land.', 11.5),
            TNR('40. To no one will we sell, to no one deny or delay right or justice.', 11.5, { style: { marginBottom: -1 } }),   // (measured: what follows sits a point higher in the app)
            H({ spacing: 8, style: { paddingTop: 4 } },
              !sealed && Pill(H({ spacing: 3 }, T('Seal here', { size: 10, weight: 'heavy' }), Sym('arrowtriangle.right.fill', { size: 8 })), 7, 20, { background: sealYellow, color: black }),
              Fr({ w: 120, h_: 46 }, dashed,
                sealed && Fr({ w: 44, h_: 44, style: { borderRadius: 22, background: P.rgb(0.6, 0.1, 0.08), transform: `scale(${0.8 + 0.2 * smooth(t, 0.5, 0.58)})` } },
                  T('JOHN\nREX', { size: 8, weight: 'heavy', align: 'center', color: P.rgb(0.95, 0.75, 0.6), dy: 0.5 }),
                  Stroke(P.rgb(0.4, 0.05, 0.05), 2, 'capsule'))),
              sealed && T('Sealed (not signed) at Runnymede,\n15 June 1215', { size: 9, color: g(0.4), dy: 0.5 })),
            Spacer(),
            Stroke(g(0.8), 1))),
        V({ align: 'leading', spacing: 8, style: { padding: 12, width: 190, background: g(0.96), flex: 'none' } },
          T('PARTIES', { size: 9, weight: 'heavy', color: g(0.45) }),
          party('King John', sealed ? 'Sealed, under duress' : 'Needs to seal', sealed ? 'checkmark.circle.fill' : 'circle', sealed ? green : g(0.6)),
          party('25 barons', 'Completed · will enforce it', 'checkmark.circle.fill', green),
          party('Pope Innocent III', t > 0.8 ? 'Declined: annulled it, 24 Aug 1215' : 'Waiting', t > 0.8 ? 'xmark.circle.fill' : 'clock', t > 0.8 ? red : g(0.6)),
          Spacer(),
          T('63 clauses · reissued 1216, 1217, 1225 · three clauses still law in England', { size: 9, color: g(0.45) }))));
  };

  // ---- HomeListing
  const xBlue = P.rgb(0, 0.42, 1);
  const listingRows = [['ladder', 'Entry by roof ladder; streets not included'], ['square.grid.2x2', 'Shared walls on all four sides'],
    ['flame', 'Hearth and oven; smoke leaves by the front door'], ['paintpalette', 'Original wall art: bulls, leopards, a volcano'],
    ['bed.double', 'Ancestors under the sleeping platform (stay with the home)'], ['figure.walk', 'Walk score: 100, on roofs']];
  P.artifacts.homeListing = (a, t) => root({},
    H({ spacing: 14, style: { padding: '0 14px', height: 36, background: white, flex: 'none', position: 'relative' } },
      T('Zillo', { size: 16, weight: 'heavy', color: xBlue }),
      ['Buy', 'Rent', 'Barter', 'Elders'].map((s) => T(s, { size: 11, color: g(0.25) })),
      Spacer(),
      T('Saved homes', { size: 11, color: g(0.25) }),
      div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 1, background: g(0.85) })),
    H({ align: 'top', spacing: 14, style: { padding: 14, flex: '1 1 0', minHeight: 0, background: white, alignItems: 'stretch' } },
      div({ width: 280, height: 300, flex: 'none', position: 'relative', borderRadius: 6, overflow: 'hidden', alignSelf: 'flex-start' },
        photo('catalhoyuk', { width: 280, height: 300 }),
        div({ position: 'absolute', left: 8, top: 8 }, Pill(T('For sale · 1,400 years on Zillo', { size: 9, weight: 'bold', color: white }), 7, 18, { borderRadius: 3, background: 'rgba(0,0,0,0.65)' }))),
      flexV({ align: 'leading', spacing: 6 },
        T('40 baskets of barley', { size: 22, weight: 'bold', color: black }),
        T([B('3'), ' rooms   ', B('0'), ' doors   ', B('0'), ' windows   ', B('25'), ' m²'], { size: 12, color: black }),
        T('Roof 114, Çatalhöyük, Konya Plain', { size: 11, color: g(0.35) }),
        T('Hearthimate: priceless (money not invented)', { size: 10, color: xBlue }),
        Divider(),
        listingRows.map((row, k) => H({ align: 'top', spacing: 7, style: { opacity: smooth(t, 0.08 + 0.07 * k, 0.16 + 0.07 * k), alignSelf: 'stretch' } },
          // (There's no symbol of a ladder: the first row's is drawn here, two rails and three rungs, so every row has one.)
          Fr({ w: 14, v: 'top' }, P.symbols[row[0]] ? Sym(row[0], { size: 10, color: g(0.4) })
            : row[0] === 'ladder' ? P.el('div', { style: { width: 9, height: 11, marginTop: 1, flex: 'none' }, html: `<svg width="9" height="11" viewBox="0 0 9 11" style="display:block" fill="none" stroke="${g(0.4)}" stroke-width="1" stroke-linecap="round"><path d="M2 0.6V10.4M7 0.6V10.4M2 3H7M2 5.5H7M2 8H7"/></svg>` }) : null),
          T(row[1], { size: 10.5, color: black }))),
        Spacer(),
        H({ spacing: 8 },
          Pill(T('Ask the elders', { size: 11, weight: 'bold', color: white }), 14, 26, { borderRadius: 5, background: xBlue }),
          Pill(T('Tour (bring a ladder)', { size: 11, weight: 'bold', color: xBlue }), 12, 26, {}, Stroke(xBlue, 1, 5))))));

  // ---- Classified
  const clLink = P.rgb(0.33, 0.1, 0.55);
  P.artifacts.classified = (a, t) => {
    const filled = t > 0.6;
    return V({ align: 'leading', spacing: 8, style: { padding: 14, background: white, overflow: 'hidden' } },
      T([B('primordial list'), '  >  the oceans  >  housing  >  rooms & shares'], { size: 11, color: clLink }),
      Rule(g(0.8)),
      H({ spacing: 6, style: { alignSelf: 'stretch' } },
        ['reply', 'prohibited', 'favorite', 'hide'].map((s) => Pill(T(s, { size: 10, color: clLink }), 7, 18, {}, Stroke(g(0.7), 1))),
        Spacer(),
        T('posted: ~2 billion years ago', { size: 10, color: g(0.4) })),
      T('Roommate wanted: must make ATP. Rent free, permanent - (the cytoplasm)', { size: 16, weight: 'bold', color: black }),
      TNR('Large, easygoing archaeon seeks one small oxygen-breathing bacterium to move in. You turn food into energy; I handle everything else: shelter, groceries, defense.\n\nNo lease. This is forever. You may keep a little of your own DNA. You\'ll be copied whenever I am.\n\nNo chloroplasts (yet). Serious replies only. Do NOT contact me with unsolicited engulfing; I\'ll do the engulfing.', 13, { color: black }),
      V({ align: 'leading', spacing: 2, style: { color: g(0.3) } },
        T('• private room: yes (two membranes)', { size: 11 }),
        T('• compensation: sugar, oxygen, a future', { size: 11 }),
        T('• post id: 1.9e9', { size: 11 })),
      filled && div({ padding: 8, alignSelf: 'stretch', background: P.rgb(0.9, 0.97, 0.88), opacity: smooth(t, 0.6, 0.68) },
        shrinkWrap(T([B('FILLED. ', { color: P.rgb(0.1, 0.5, 0.15) }), 'Roommate now goes by “mitochondrion”. Every animal, plant and fungus since lives this way.'], { size: 12, color: black }), a.size[0] - 28 - 16)),
      Spacer());
  };

  // ---- MarketTerminal
  const amber = P.rgb(1, 0.65, 0.1);
  const prices = [[1859, 20], [1860, 9.59], [1861, 0.49], [1862, 1.05], [1863, 3.15], [1864, 8.06], [1865, 6.59]];
  const wire = [['27 AUG 1859', 'DRAKE STRIKES OIL AT 69.5 FT, TITUSVILLE PA'], ['1860', 'HUNDREDS OF WELLS ALONG OIL CREEK; OUTPUT FLOODS MARKET'],
    ['1861', 'CRUDE AT 49 CENTS: THE BARREL NOW COSTS MORE THAN THE OIL'], ['1862', 'KEROSENE LAMPS REPLACE WHALE OIL IN NORTHERN HOMES'],
    ['1865', 'PITHOLE CITY: 15,000 PEOPLE WHERE THERE WAS A FARM IN JANUARY']];
  const related = [['WHALE OIL', '1.77/GAL', false], ['SPERM WHALES', 'FEWER', false], ['KEROSENE', '0.59/GAL', true], ['BARRELS (EMPTY)', '3.25', true], ['COAL', 'STEADY', true]];
  P.artifacts.marketTerminal = (a, t) => {
    const upTo = Math.max(1, Math.ceil(prices.length * Math.min(1, t / 0.8)));
    const now = prices[upTo - 1];
    const M = (text, color, o) => T(text, Object.assign({ size: 10.5, weight: 'medium', design: 'monospaced', color }, o));
    const green = P.sys('green'), red = P.sys('red');
    const chart = P.Canvas(270, 130, (ctx, w, h) => {
      ctx.fillStyle = g(0.25);
      for (let k = 0; k <= 4; k++) ctx.fillRect(0, (h * k) / 4, w, 0.5);
      ctx.beginPath();
      const labels = [];
      prices.slice(0, upTo).forEach((p, k) => {
        // (The years have a band of their own along the bottom, and the line stays above it; the first and the
        // last year are inside the frame, where they were cut in half by its edges.)
        const x = (k / (prices.length - 1)) * (w - 28) + 14, y = h - 18 - (p[1] / 21) * (h - 26);
        if (k === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
        labels.push([String(p[0]), x]);
      });
      // (SwiftUI draws each label as it goes and the line last.)
      for (const [s, x] of labels) canvasText(ctx, s, x, h - 3, { size: 8, family: 'ui-monospace, "SF Mono", Menlo, monospace', color: g(0.5), anchor: 'bottom' });
      ctx.strokeStyle = amber; ctx.lineWidth = 2; ctx.stroke();
    });
    return V({ align: 'leading', spacing: 6, style: { padding: 10, background: black, overflow: 'hidden' } },
      H({ spacing: 10, style: { alignSelf: 'stretch' } },
        div({ padding: '0 6px', background: amber }, M('OIL <Cmdty>', black)),
        div({ padding: '0 6px', background: P.rgb(0.2, 0.8, 0.3) }, M('GP <GO>', black)),
        M('CRUDE OIL · PENNSYLVANIA · $/BBL', amber),
        Spacer(),
        M('OIL CREEK EXCH', g(0.6))),
      H({ align: 'firstTextBaseline', spacing: 12 },
        T(now[1].toFixed(2), { size: 30, weight: 'bold', design: 'monospaced', color: upTo > 1 && now[1] < prices[upTo - 2][1] ? red : green }),
        M(String(now[0]), white),
        M('HI 20.00  LO 0.49', g(0.7))),
      H({ align: 'top', spacing: 10, style: { alignSelf: 'stretch' } },
        div({ width: 270, height: 130, flex: 'none', background: g(0.06), position: 'relative' }, chart, Stroke(g(0.3), 1)),
        flexV({ align: 'leading', spacing: 3 },
          M('RELATED', g(0.6)),
          related.map((q) => H({ style: { alignSelf: 'stretch' } },
            M(q[0], amber), Spacer(), M(q[1], white),
            Sym(q[2] ? 'arrowtriangle.up.fill' : 'arrowtriangle.down.fill', { size: 7, weight: 'medium', color: q[2] ? green : red }))))),
      div({ paddingTop: 2 }, M('NEWS', g(0.6))),
      wire.map((n, k) => k / wire.length < t / 0.8 && H({ align: 'top', spacing: 8, style: { alignSelf: 'stretch' } },
        div({ width: 78, flex: 'none' }, M(n[0], P.rgb(0.4, 0.7, 1))),
        M(n[1], white))),
      Spacer());
  };

  // ---- DatingCard
  const flameC = [P.rgb(1, 0.35, 0.4), P.rgb(1, 0.55, 0.25)];
  const flame = `linear-gradient(to bottom right, ${flameC[0]}, ${flameC[1]})`;
  const flameText = { backgroundImage: flame, webkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent', webkitTextFillColor: 'transparent' };
  const swipeAt = (t) => 0.28 * smooth(t, 0.36, 0.5) + 0.72 * smooth(t, 0.5, 0.6);
  P.x.DatingCard = { swipe: swipeAt };
  const fill = { position: 'absolute', inset: 0 };
  P.artifacts.datingCard = (a, t) => {
    const matched = t > 0.54, swipe = swipeAt(t);
    const W = a.size[0] - 20, Hh = a.size[1] - 20 - P.lineHeight(18) - 8 - 8 - 48;
    // (Its profile photo: tindr-bangio.jpg.)
    const alga = P.Img('tindr-bangio', { style: fill });
    const likeGreen = P.rgb(0.2, 0.85, 0.5);
    const card = div({ position: 'absolute', inset: 0, transformOrigin: '50% 100%', transform: `translate(${460 * swipe}px, ${-30 * swipe}px) rotate(${16 * swipe}deg)`, filter: swipe > 0 ? 'drop-shadow(0 3px 6px rgba(0,0,0,0.25))' : null },
      div({ position: 'absolute', inset: 0, borderRadius: 12, overflow: 'hidden' },
        alga,
        div(Object.assign({ background: 'linear-gradient(180deg, rgba(0,0,0,0) 50%, rgba(0,0,0,0.8) 100%)' }, fill)),
        V({ align: 'leading', spacing: 3, style: { position: 'absolute', left: 0, bottom: 0, maxWidth: '100%', padding: 12, color: white } },
          T([S('Bangiomorpha', { fontWeight: 700 }), S('  1.05 Ga', { fontSize: '15px' })], { size: 20 }),
          Label('Red alga · Arctic Canada · tide pool', 'mappin.and.ellipse', { size: 10 }),
          T('First to try this. Tired of just splitting in two: every copy the same as me. Looking for someone to shuffle genes with.', { size: 10.5 }),
          H({ spacing: 5 }, ['Multicellular', 'Two kinds of cell', 'Stays put'].map((s) => Pill(T(s, { size: 9, weight: 'semibold' }), 7, 17, { borderRadius: 9, background: 'rgba(255,255,255,0.22)' })))),
        div({ position: 'absolute', left: 18, top: 18, opacity: smooth(t, 0.38, 0.46), transform: 'rotate(-16deg)', padding: '0 10px' },
          T('LIKE', { size: 30, weight: 'heavy', color: likeGreen }), Stroke(likeGreen, 4, 6))));
    // (The match comes up as the card goes, so the empty deck behind it isn't left showing between the two.)
    const match = matched && div(Object.assign({ borderRadius: 12, overflow: 'hidden', opacity: smooth(t, 0.54, 0.6) }, fill),
      div(Object.assign({ background: flame, opacity: 0.9 }, fill)),
      div(Object.assign({ background: 'rgba(0,0,0,0.55)' }, fill)),
      V({ spacing: 6, style: Object.assign({ justifyContent: 'center' }, fill) },
        H({ spacing: 0, style: { transform: `scale(${0.7 + 0.3 * smooth(t, 0.56, 0.68)})`, marginBottom: 4 } },
          ['tindr-you', 'tindr-bangio'].map((key, k) => div({ width: 54, height: 54, borderRadius: 27, position: 'relative', flex: 'none', marginLeft: k ? -10 : 0 },
            P.Img(key, { style: { position: 'absolute', inset: 0, borderRadius: 27 } }), Stroke(white, 3, 'capsule')))),
        T("It's a Match!", { size: 30, weight: 'heavy', design: 'rounded', style: flameText }),   // (.italic() does nothing to the rounded face in the app)
        T('You and Bangiomorpha have invented sex.', { size: 12, weight: 'semibold', color: white }),
        T('Offspring will no longer be copies. Evolution just got a lot faster.', { size: 10.5, color: P.white(1, 0.8), align: 'center', style: { padding: '0 20px' } })));
    const buttons = [['xmark', P.rgb(1, 0.35, 0.4)], ['star.fill', P.rgb(0.2, 0.6, 1)], ['heart.fill', P.rgb(0.2, 0.8, 0.5)]];
    return V({ spacing: 8, style: { padding: 10, background: white, overflow: 'hidden' } },
      H({ spacing: 5 },
        Sym('flame.fill', { size: 13, style: { backgroundColor: 'transparent', backgroundImage: flame } }),
        T('tindr', { size: 18, weight: 'heavy', design: 'rounded', style: flameText })),
      div({ alignSelf: 'stretch', flex: '1 1 0', minHeight: 0, position: 'relative', overflow: 'hidden' },
        div(Object.assign({ borderRadius: 12, background: g(0.94), display: 'flex', alignItems: 'center', justifyContent: 'center' }, fill),
          V({ spacing: 6, style: { opacity: 1 - smooth(t, 0.5, 0.55) } },
            Sym('dot.radiowaves.left.and.right', { size: 26, color: g(0.7) }),
            T("There's no one else around you.\nEveryone else is still a single cell.", { size: 11, align: 'center', color: g(0.55), dy: 0.5 }))),
        card, match),
      H({ spacing: 18, style: { paddingBottom: 4 } },
        buttons.map((b, k) => Fr({ w: k === 1 ? 34 : 44, h_: k === 1 ? 34 : 44, style: { borderRadius: 22, background: white, boxShadow: '0 1px 6px rgba(0,0,0,0.2)', transform: k === 2 && t > 0.5 && t < 0.62 ? 'scale(1.2)' : null } },
          Sym(b[0], { size: k === 1 ? 13 : 17, weight: 'bold', color: b[1] })))));
  };
  /// Label(title, systemImage:) in an HStack-like row.
  /// (The gap between icon and title is as measured in the app at 10 pt: about 8.5.)
  function Label(text, symbol, o, spacing = 8.5) {
    return H({ spacing, style: o.style }, Sym(symbol, { size: o.size, weight: o.weight, color: o.color }), T(text, o));
  }

  // ---- PullRequest
  const prGreen = P.rgb(0.12, 0.53, 0.24), prRed = P.rgb(0.81, 0.13, 0.18), prPurple = P.rgb(0.51, 0.31, 0.87), prBlue = P.rgb(0.04, 0.41, 0.85);
  const mono10 = { fontFamily: P.family('monospaced'), fontSize: '10px' };
  P.artifacts.pullRequest = (a, t) => {
    const closed = t > 0.7;
    const comment = (who, when, text, shown) => V({ align: 'leading', spacing: 0, style: { alignSelf: 'stretch', position: 'relative', opacity: smooth(t, shown, shown + 0.08) } },
      Fr({ h: 'leading', style: { alignSelf: 'stretch', minHeight: 22, padding: '0 9px', background: P.rgb(0.96, 0.97, 0.98) } }, T([B(who), ' commented · ' + when], { size: 10, color: g(0.3) })),
      div({ padding: 9 }, T(text, { size: 11, color: black })),
      Stroke(g(0.82), 1, 6));
    const review = (who, what, text, color, symbol, shown) => H({ align: 'top', spacing: 7, style: { opacity: smooth(t, shown, shown + 0.08) } },
      Sym(symbol, { size: 13, color }),
      flexV({ align: 'leading', spacing: 1, style: { flex: '0 1 auto' } }, T([B(who), ' ' + what], { size: 10.5, color: g(0.2) }), T(text, { size: 11, color: black })));
    const privateTag = div({ padding: '0 6px', position: 'relative' }, T('Private', { size: 9, color: g(0.4) }), Stroke(g(0.7), 1, 'capsule'));
    return V({ align: 'leading', spacing: 8, style: { padding: 14, background: white, overflow: 'hidden' } },
      H({ spacing: 6, style: { alignSelf: 'stretch' } },
        Sym('book.closed', { size: 11, color: g(0.4) }),
        T([S('rome', { color: prBlue }), ' / ', B('doctrine', { color: prBlue })], { size: 12, color: g(0.4), dy: 0.5 }),
        privateTag,
        Spacer(),
        Label(closed ? 'Forks 1' : 'Forks 0', 'tuningfork', { size: 10, color: g(0.3) })),
      T(['Reform indulgences, and 94 other things ', S('#95', { fontWeight: 400, color: g(0.5) })], { size: 17, weight: 'semibold', color: black }),
      H({ spacing: 8 },
        Pill(Label(closed ? 'Closed' : 'Open', closed ? 'xmark.circle' : 'arrow.triangle.pull', { size: 10, weight: 'semibold', color: white }), 9, 22, { borderRadius: 11, background: closed ? prRed : prGreen }),
        T([B('mluther'), ' wants to merge 95 commits into ', S('rome:main', mono10), ' from ', S('wittenberg:theses', mono10)], { size: 10.5, color: g(0.3) })),
      Rule(g(0.85)),
      comment('mluther', '31 Oct 1517', "1. When our Lord and Master Jesus Christ said “Repent”, he willed the entire life of believers to be one of repentance.\n…\n86. Why does the pope, whose wealth is greater than that of the richest Crassus, not build St. Peter's with his own money?", 0.05),
      review('leo-x', 'requested changes · 15 June 1520', 'Recant 41 of these within sixty days.', prRed, 'xmark.circle.fill', 0.3),
      comment('mluther', '18 April 1521', 'Here I stand. I can do no other.', 0.5),
      closed ? [
        review('charles-v', 'closed this · Edict of Worms, May 1521', 'Author banned from the repository.', prRed, 'nosign', 0.7),
        H({ spacing: 6, style: { opacity: smooth(t, 0.8, 0.88) } },
          Sym('tuningfork', { size: 11, color: prPurple }),
          T([B('mluther'), ' forked this repository: ', B('protestant/doctrine'), ' · forks of the fork: Lutheran, Reformed, Anglican, …'], { size: 10.5, color: black, dy: 0.5 })),
      ] : H({ spacing: 6, style: { alignSelf: 'stretch' } },
        Sym('xmark', { size: 9, weight: 'bold', color: prRed }),
        T('1 failing check: papal approval', { size: 10.5, color: g(0.3) }),
        Spacer(),
        Pill(T('Merge pull request', { size: 10, weight: 'semibold', color: g(0.6) }), 10, 22, { borderRadius: 5, background: g(0.93) })),
      Spacer());
  };

  // ---- TripReceipt (TripMap, TripReceiptPage)
  const arrives = 0.55;
  const route = [[354, 37], [344, 28], [330, 5], [317, -23], [302, -36], [291, -53], [280, -45], [250, -18], [200, 5], [145, 13],
    [124, 10], [127, -1], [124, -10], [90, -32], [40, -40], [18, -36], [5, -15], [-22, 12], [-28, 36], [-6, 37]];
  const tripStops = [[5, 'Strait'], [10, 'Mactan'], [15, 'Cape']];
  const west = -32, east = 360, south = -60, north = 72;
  const legs = [['Seville', '10 Aug 1519', 0], ['Strait at the end of South America', 'Nov 1520', 0.265],
    ['Pacific: 99 days without fresh food', '1520–21', 0.45], ['Mactan, Philippines', '27 Apr 1521', 0.53],
    ['Spice Islands: cloves loaded', 'Nov 1521', 0.58], ['Cape of Good Hope', 'May 1522', 0.79], ['Seville', '6 Sep 1522', 1]];
  let landCache = null;
  /// The sea and the land of the trip's map, drawn once (2x) and reused.
  const landPicture = (w, h) => {
    if (landCache && landCache.w === w && landCache.h === h) return landCache.c;
    const c = document.createElement('canvas'); c.width = Math.round(w * 2); c.height = Math.round(h * 2);
    const ctx = c.getContext('2d'); ctx.scale(2, 2);
    ctx.fillStyle = P.rgb(0.68, 0.84, 0.95); ctx.fillRect(0, 0, w, h);
    ctx.fillStyle = P.rgb(0.93, 0.92, 0.88);
    for (const shift of [0, 360]) for (const poly of worldLand()) {
      ctx.beginPath();
      for (let k = 0; k < poly.length; k += 2) {
        const x = (w * (poly[k] + shift - west)) / (east - west), y = (h * (north - poly[k + 1])) / (north - south);
        if (k === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
      }
      ctx.closePath(); ctx.fill();
    }
    landCache = { w, h, c };
    return c;
  };
  const tripMap = (a, u) => {
    const ships = u < 0.22 ? 5 : u < 0.3 ? 4 : u < 0.62 ? 3 : u < 0.68 ? 2 : 1;
    const elcano = u > 0.56;
    const mw = a.size[0], mh = (mw * (north - south)) / (east - west);
    let shipAt = [0, 0];
    const map = P.Canvas(mw, mh, (c, w, h) => {
      c.drawImage(landPicture(w, h), 0, 0, w, h);
      const pts = route.map((p) => [(w * (p[0] - west)) / (east - west), (h * (north - p[1])) / (north - south)]);
      const along = u * (pts.length - 1), k = Math.min(Math.floor(along), pts.length - 2), r = along - k;
      const ship = [pts[k][0] + (pts[k + 1][0] - pts[k][0]) * r, pts[k][1] + (pts[k + 1][1] - pts[k][1]) * r];
      shipAt = ship;
      c.beginPath(); c.moveTo(ship[0], ship[1]); for (const p of pts.slice(k + 1)) c.lineTo(p[0], p[1]);
      c.strokeStyle = g(0.45); c.lineWidth = 1.5; c.setLineDash([3, 3]); c.stroke(); c.setLineDash([]);
      c.beginPath(); c.moveTo(pts[0][0], pts[0][1]); for (const p of pts.slice(1, k + 1)) c.lineTo(p[0], p[1]); c.lineTo(ship[0], ship[1]);
      c.strokeStyle = black; c.lineWidth = 2.5; c.lineCap = 'round'; c.lineJoin = 'round'; c.stroke(); c.lineCap = 'butt'; c.lineJoin = 'miter';
      const dot = (p, rad) => { c.beginPath(); c.arc(p[0], p[1], rad, 0, Math.PI * 2); c.fillStyle = black; c.fill(); };
      const label = (s, x, y) => canvasText(c, s, x, y, { size: 8.5, weight: 600, color: black });
      for (const [index, name] of tripStops) { dot(pts[index], 3); label(name, pts[index][0], pts[index][1] - 9); }
      const end = pts[pts.length - 1];
      c.fillStyle = black; c.fillRect(end[0] - 3.5, end[1] - 3.5, 7, 7);
      label('Seville', end[0] + 4, end[1] - 10);
      dot(pts[0], 3);
      label('Seville', pts[0][0] - 14, pts[0][1] - 10);
      dot(ship, 9);
    });
    const leg = (l) => {
      const reached = u >= l[2];
      return H({ spacing: 8, style: { alignSelf: 'stretch' } },
        Fr({ w: 12 }, Sym(reached ? 'checkmark.circle.fill' : 'circle', { size: 10, color: reached ? black : g(0.7) })),
        T(l[0], { size: 11, weight: reached ? 'medium' : 'regular', color: reached ? black : g(0.55), dy: -0.5 }),
        Spacer(),
        T(reached ? l[1] : '—', { size: 10, color: g(0.45) }));
    };
    return root({ background: white, position: 'absolute', inset: 0 },
      H({ style: { padding: '0 14px', height: 36, background: black, flex: 'none' } },
        T('Mageller', { size: 15, weight: 'heavy', color: white }),
        Spacer(),
        T(u < 1 ? 'Trip in progress' : 'Arrived', { size: 10.5, weight: 'semibold', color: P.white(1, 0.8) })),
      div({ position: 'relative', width: mw, height: mh, flex: 'none' }, map,
        Sym('sailboat.fill', { size: 9, color: white, style: { position: 'absolute', left: shipAt[0], top: shipAt[1], transform: 'translate(-50%, -50%)' } })),
      V({ align: 'leading', spacing: 8, style: { padding: 12, flex: '1 1 0', minHeight: 0, background: white } },
        V({ align: 'leading', spacing: 1 },
          T(u < 0.26 ? 'Heading to the Spice Islands' : u < 0.5 ? 'Crossing the Pacific: 99 days without fresh food' : u < 0.56 ? 'Stop added: Mactan' : 'Heading home, the long way', { size: 13, weight: 'bold', color: black, dy: 0.5 }),
          T(`Day ${Math.floor(1082 * u).toLocaleString('en-US')} · arriving: unknown · ships left: ${ships} of 5`, { size: 10, digits: true, color: g(0.4) })),
        Divider(),
        H({ spacing: 9, style: { alignSelf: 'stretch' } },
          Fr({ w: 34, h_: 34, style: { borderRadius: 17, background: g(0.85) } }, Sym('person.fill', { color: g(0.5) })),
          V({ align: 'leading', spacing: 1 },
            T(elcano ? 'Juan Sebastián Elcano' : 'Ferdinand Magellan', { size: 12, weight: 'semibold', color: black, dy: 0.5 }),
            T(elcano ? 'Your driver has changed · Victoria, carrack' : '★ 4.1 · Trinidad, carrack · 5 ships, about 270 crew', { size: 10, color: elcano ? P.rgb(0.75, 0.2, 0.1) : g(0.4) })),
          Spacer(),
          Pill(T('Share trip', { size: 10, weight: 'semibold', color: black }), 10, 22, { borderRadius: 11, background: g(0.92) })),
        Divider(),
        V({ align: 'leading', spacing: 5, style: { alignSelf: 'stretch' } }, legs.map(leg)),
        Spacer()));
  };
  const receiptRows = [['Distance', 'about 60,000 km, the long way round'], ['Time', '1,082 days'], ['Ships', '5 booked, 1 arrived'], ['Passengers', 'about 270 boarded, 18 arrived'],
    ['Driver', 'changed en route: now Juan Sebastián Elcano'], ['Missing', 'one day (the calendar was a day behind on arrival)']];
  const receiptStops = [['circle.fill', 'Seville', '10 Aug 1519'], ['smallcircle.filled.circle', 'Strait at the end of South America', 'Nov 1520'], ['smallcircle.filled.circle', 'Pacific: 99 days without fresh food', '1520–21'],
    ['smallcircle.filled.circle', 'Mactan, Philippines: captain got out here', '27 Apr 1521'], ['square.fill', 'Seville', '6 Sep 1522']];
  const tripReceiptPage = (t) => root({ position: 'absolute', inset: 0 },
    V({ align: 'leading', spacing: 4, style: { padding: 14, background: black, flex: 'none' } },
      T('Mageller', { size: 15, weight: 'heavy', color: white }),
      T('Thanks for sailing, Ferdinand', { size: 19, weight: 'semibold', color: white }),
      T("Here's your receipt for the trip that ended 6 September 1522.", { size: 10.5, color: P.white(1, 0.75) })),
    V({ align: 'leading', spacing: 7, style: { padding: 14, flex: '1 1 0', minHeight: 0, background: white } },
      H({ style: { alignSelf: 'stretch' } }, T('Total', { size: 20, weight: 'bold', color: black }), Spacer(), T('26 tons of cloves', { size: 20, weight: 'bold', color: black })),
      T('(which paid for all five ships)', { size: 10, color: g(0.45), style: { alignSelf: 'flex-end' } }),
      Divider(),
      receiptRows.map((r, k) => H({ align: 'top', style: { opacity: smooth(t, 0.1 + 0.045 * k, 0.12 + 0.045 * k) } },
        div({ width: 78, flex: 'none' }, T(r[0], { size: 11, color: g(0.4) })), T(r[1], { size: 11, color: black }))),
      Divider(),
      receiptStops.map((s, k) => H({ spacing: 8, style: { alignSelf: 'stretch', opacity: smooth(t, 0.4 + 0.05 * k, 0.42 + 0.05 * k) } },
        Fr({ w: 12 }, Sym(s[0], { size: 8, color: black })), T(s[1], { size: 11, color: black }), Spacer(), T(s[2], { size: 10, color: g(0.45) }))),
      Spacer(),
      H({ spacing: 4, style: { alignSelf: 'stretch' } },
        T('Rate your trip', { size: 11, weight: 'semibold', color: black }),
        [0, 1, 2, 3, 4].map((k) => Sym(k < 2 && t > 0.85 ? 'star.fill' : 'star', { size: 13, color: k < 2 && t > 0.85 ? black : g(0.6) })),
        Spacer(),
        Pill(T('Tip', { size: 10, weight: 'semibold', color: white }), 12, 22, { borderRadius: 11, background: black }))));
  P.artifacts.tripReceipt = (a, t) => {
    // The receipt comes up over the trip as a sheet, whole (fading it in let the map show through it, and the rows
    // not yet printed looked like a fault); then its lines print, one at a time.
    const page = t >= arrives && tripReceiptPage((t - arrives) / (1 - arrives));
    const up = smooth(t, arrives, arrives + 0.05);
    if (page) { page.style.transform = `translateY(${((1 - up) * 100).toFixed(2)}%)`; page.style.boxShadow = '0 -6px 18px rgba(0,0,0,0.25)'; }
    return div({ position: 'relative', overflow: 'hidden' }, t < arrives + 0.05 && tripMap(a, Math.min(1, t / arrives)), page);
  };

  // ---- CaravanOrder
  const navy = P.rgb(0.07, 0.1, 0.16), srOrange = P.rgb(1, 0.6, 0), teal = P.rgb(0, 0.55, 0.5);
  const orderStops = ['Ordered', "Chang'an", 'Dunhuang', 'Samarkand', 'Antioch', 'Rome'];
  const alsoTravelling = [['horse', 'Horses', 'from Ferghana'], ['glass', 'Glass', 'from Rome'], ['paper', 'Paper', 'from China'], ['buddha', 'Buddhism', 'from India'], ['plague', 'Plague', 'free with order']];
  // Where the stops are on the map (silkroad-map.jpg), as shares of its width and height, from east to west.
  const mapStops = [[0.893, 0.743], [0.893, 0.743], [0.793, 0.429], [0.5, 0.486], [0.227, 0.6], [0.044, 0.214]];
  /// The tracking map: the route from Chang'an to Rome, done in teal as far as the caravan has got, with the caravan on it.
  const caravanMap = (w, h, at) => {
    const pts = mapStops.map(([x, y]) => [x * w, y * h]);
    const n = Math.min(Math.floor(at), pts.length - 2), f = at - n;
    const here = [pts[n][0] + (pts[n + 1][0] - pts[n][0]) * f, pts[n][1] + (pts[n + 1][1] - pts[n][1]) * f];
    const path = (list) => list.map((p, k) => (k ? 'L' : 'M') + p[0].toFixed(1) + ' ' + p[1].toFixed(1)).join('');
    const done = pts.slice(1, n + 1).concat([here]);
    const pins = pts.slice(1).map(([x, y], k) => `<circle cx="${x}" cy="${y}" r="4" fill="${k + 1 <= at ? 'rgb(0,140,128)' : '#fff'}" stroke="${k + 1 <= at ? '#fff' : 'rgb(120,120,120)'}" stroke-width="1.5"/>`).join('');
    return div({ position: 'relative', width: w, height: h, flex: 'none', borderRadius: 6, overflow: 'hidden', boxShadow: `inset 0 0 0 1px ${g(0.85)}` },
      P.Img('silkroad-map', { fit: 'stretch', style: { position: 'absolute', inset: 0 } }),
      P.el('div', { style: { position: 'absolute', inset: 0 }, html: `<svg width="${w}" height="${h}" style="display:block">` +
        `<path d="${path(pts.slice(1))}" fill="none" stroke="rgba(90,90,90,0.55)" stroke-width="2" stroke-dasharray="4 4" stroke-linejoin="round"/>` +
        `<path d="${path(done)}" fill="none" stroke="rgb(0,140,128)" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"/>${pins}</svg>` }),
      orderStops.slice(1).map((s, k) => { const [x, y] = pts[k + 1];
        return div({ position: 'absolute', left: x - 40, top: y + 5, width: 80, display: 'flex', justifyContent: 'center' },
          T(s, { size: 8.5, weight: 'bold', color: P.rgb(0.25, 0.2, 0.1), nowrap: true, style: { textShadow: '0 0 2px #fff, 0 0 3px #fff' } })); }),
      // (Walking west: the picture faces east, so it's turned round.)
      P.Img('silkroad-camel.png', { fit: 'fit', style: { position: 'absolute', left: here[0] - 18, top: Math.max(2, here[1] - 30), width: 36, height: 27, transform: 'scaleX(-1)', filter: 'drop-shadow(0 1px 2px rgba(0,0,0,0.4))' } }));
  };
  P.artifacts.caravanOrder = (a, t) => {
    const n = orderStops.length - 1;
    const at = Math.min(n, (t / 0.85) * n);
    const logoW = P.textWidth('silk road', 17, 'heavy');
    const arrow = P.Canvas(logoW + 8, 17, (ctx) => {
      ctx.translate(4, 4);
      const w = logoW, from = [w * 0.06, 1], to = [w * 0.9, 0.5];
      ctx.beginPath(); ctx.moveTo(from[0], from[1]); ctx.quadraticCurveTo(w * 0.5, 11, to[0], to[1]);
      ctx.strokeStyle = srOrange; ctx.lineWidth = 2.2; ctx.lineCap = 'round'; ctx.stroke();
      ctx.beginPath(); ctx.moveTo(to[0] - 5.5, to[1] - 1.5); ctx.lineTo(to[0] + 1.5, to[1] - 2.5); ctx.lineTo(to[0] - 0.5, to[1] + 4.5); ctx.closePath();
      ctx.fillStyle = srOrange; ctx.fill();
    }, { position: 'absolute', left: -4, bottom: -4.5 });   // (half a point lower than the arithmetic says: where the app draws it)
    const w = a.size[0] - 28 - 20;
    const tracker = div({ height: 38, alignSelf: 'stretch', position: 'relative', flex: 'none' },
      div({ position: 'absolute', left: 10, top: 6, width: w, height: 5, borderRadius: 2.5, background: g(0.85) }),
      div({ position: 'absolute', left: 10, top: 6, width: (w * at) / n, height: 5, borderRadius: 2.5, background: teal }),
      orderStops.map((s, k) => V({ spacing: 4, style: { position: 'absolute', left: 10 + (w * k) / n - 35, top: 2, width: 70 } },
        div({ width: 13, height: 13, borderRadius: 7, background: k <= at ? teal : g(0.8), position: 'relative' }, Stroke(white, 2, 'capsule')),
        T(s, { size: 9, weight: k <= at ? 'bold' : 'regular', color: black, nowrap: true, dy: 0.5 }))));
    return root({},
      H({ spacing: 12, style: { padding: '0 12px', height: 44, background: navy, flex: 'none' } },
        div({ paddingBottom: 8, position: 'relative', flex: 'none' }, T('silk road', { size: 17, weight: 'heavy', color: white, nowrap: true }), arrow),
        H({ style: { paddingLeft: 9, height: 26, background: white, borderRadius: 4, overflow: 'hidden', flex: '1 1 0' } },
          T('silk, jade, horses, glass', { size: 11, color: g(0.45) }),
          Spacer(),
          Fr({ w: 30, h_: 26, style: { background: srOrange } }, Sym('magnifyingglass', { size: 11, color: black }))),
        T('Returns\n& Orders', { size: 9, weight: 'semibold', color: white, style: { flex: 'none' } })),
      V({ align: 'leading', spacing: 9, style: { padding: 14, flex: '1 1 0', minHeight: 0, background: white } },
        T(at >= 5 ? 'Delivered' : 'Arriving in about 18 months', { size: 18, weight: 'bold', color: at >= 5 ? P.rgb(0, 0.5, 0.25) : black }),
        caravanMap(a.size[0] - 28, 128, at),
        tracker,
        H({ align: 'top', spacing: 12, style: { alignSelf: 'stretch' } },
          P.Img('silkroad-silk', { style: { width: 74, height: 74, flex: 'none', borderRadius: 4, boxShadow: `inset 0 0 0 1px ${g(0.9)}` } }),
          flexV({ align: 'leading', spacing: 3, style: { flex: '0 1 auto' } },
            T('Silk, 1 bolt, plain weave, undyed', { size: 12, weight: 'semibold', color: P.rgb(0, 0.4, 0.6) }),
            T("Sold by: Chang'an Looms · Ships from: Han China · ~6,400 km", { size: 10, color: g(0.35) }),
            T('Carried by: nobody the whole way. Passed hand to hand, each seller adding a markup.', { size: 10, color: g(0.35) }),
            T('Price on arrival: its weight in gold, give or take', { size: 11, weight: 'semibold', color: P.rgb(0.7, 0.1, 0.1) }),
            H({ spacing: 7, style: { paddingTop: 2 } },
              Pill(T('Track package', { size: 10, weight: 'semibold', color: black }), 11, 22, { borderRadius: 11, background: P.rgb(1, 0.85, 0.1) }),
              Pill(T('Buy it again', { size: 10, color: black }), 11, 22, {}, Stroke(g(0.6), 1, 'capsule'))))),
        Divider(),
        T('Also travelling this route', { size: 11, weight: 'bold', color: black }),
        H({ spacing: 8, style: { alignSelf: 'stretch' } },
          alsoTravelling.map((i, k) => V({ spacing: 2, style: { flex: '1 1 0', padding: '5px 0', position: 'relative', opacity: smooth(t, 0.3 + 0.08 * k, 0.38 + 0.08 * k) } },
            P.Img('silkroad-' + i[0], { style: { width: 44, height: 44, flex: 'none' } }),
            T(i[1], { size: 9, weight: 'semibold', color: black }),
            T(i[2], { size: 8, color: g(0.45) }),
            Stroke(g(0.85), 1, 5)))),
        Spacer()));
  };

  // ---- CopperReview
  const yRed = P.rgb(0.83, 0.14, 0.14);
  const complaint = 'What do you take me for, that you treat somebody like me with such contempt? You said you would give my messenger fine quality copper ingots. You put ingots which were not good before him and said: “If you want to take them, take them; if you do not want to take them, go away!” I have sent messengers through enemy territory to collect my money, and you sent them back empty-handed. Several times. I shall select the ingots individually in my own yard, and I shall exercise against you my right of rejection.';
  P.artifacts.copperReview = (a, t) => {
    const stars = (n, size) => H({ spacing: 2 }, [0, 1, 2, 3, 4].map((k) => Fr({ w: size, h_: size, style: { borderRadius: 3, background: k < n ? yRed : g(0.8) } }, Sym('star.fill', { size: size * 0.62, weight: 'bold', color: white }))));
    const review = (name, about, text, medium) => H({ align: 'top', spacing: 10 },
      Fr({ w: 30, h_: 30, style: { borderRadius: 15, background: P.rgb(0.72, 0.5, 0.3) } }, T(name[0], { size: 13, weight: 'bold', color: white })),
      flexV({ align: 'leading', spacing: 3, style: { flex: '0 1 auto' } },
        H({ spacing: 6 }, T(name, { size: 11.5, weight: 'bold', color: P.rgb(0.05, 0.35, 0.6) }), T(about, { size: 9.5, color: g(0.45) })),
        H({ spacing: 6 }, stars(1, 11), medium && T(medium, { size: 9, color: g(0.5) })),
        T(text, { size: 11, color: black, lineSpacing: 1.5, style: { top: 0 } })));
    const second = t > 0.75 && review('Arbituram', 'Ur · 2 reviews', 'Why have you not given me the copper? If you do not give it, I will recall your pledges.', null);
    if (second) second.style.opacity = smooth(t, 0.75, 0.82);
    return root({ background: white },
      H({ spacing: 8, style: { padding: '0 14px', height: 38, background: yRed, flex: 'none' } },
        T('yalp', { size: 17, weight: 'black', design: 'rounded', color: white }),
        H({ style: { flex: '1 1 0', padding: '0 8px', height: 22, borderRadius: 3, background: white } },
          T('copper ingots', { size: 10.5, color: black }), Spacer(), T('Ur, Mesopotamia', { size: 10.5, color: g(0.45) }))),
      V({ align: 'leading', spacing: 5, style: { padding: '12px 16px 10px', flex: 'none' } },
        T('Ea-nasir Fine Copper', { size: 20, weight: 'heavy', color: black }),
        H({ spacing: 6 }, stars(1, 15), T(`1.0 · ${t > 0.75 ? 3 : 2} tablets`, { size: 10.5, color: g(0.35) })),
        T('Metals importer · Dilmun trade · Ur · Unclaimed', { size: 10.5, color: g(0.4) })),
      // Customers' photos (yalp-*.jpg).
      H({ spacing: 4, style: { padding: '0 16px 12px', alignSelf: 'stretch', flex: 'none' } },
        [['yalp-tablet', 'Nanni: “my complaint, in writing”'], ['yalp-ingots', '“not good” ingots'], ['yalp-shop', 'Storefront, Ur']].map(([key, caption], k) => div({ position: 'relative', flex: '1 1 0', height: 96, borderRadius: k === 0 ? '6px 0 0 6px' : k === 2 ? '0 6px 6px 0' : 0, overflow: 'hidden' },
          P.Img(key, { style: { position: 'absolute', inset: 0 } }),
          div({ position: 'absolute', left: 0, right: 0, bottom: 0, padding: '10px 6px 4px', background: 'linear-gradient(180deg, rgba(0,0,0,0), rgba(0,0,0,0.65))' }, T(caption, { size: 9, weight: 'semibold', color: white, nowrap: true })),
          k === 2 ? div({ position: 'absolute', right: 6, top: 6, padding: '2px 6px', borderRadius: 3, background: 'rgba(0,0,0,0.6)' }, T('See all 3 photos', { size: 8.5, weight: 'semibold', color: white, nowrap: true })) : null))),
      Rule(g(0.88)),
      V({ align: 'leading', spacing: 10, style: { padding: 16, flex: '1 1 0', minHeight: 0 } },
        review('Nanni', 'Ur · 1 review · c. 1750 BCE', typed(complaint, smooth(t, 0.05, 0.7)), 'cuneiform on clay · 11.6 × 5 cm'),
        second,
        t > 0.88 && H({ align: 'top', spacing: 6, style: { padding: 8, borderRadius: 4, background: g(0.95), opacity: smooth(t, 0.88, 0.95) } },
          Sym('arrowshape.turn.up.left.fill', { size: 9, color: g(0.5) }),
          shrinkWrap(T('The owner has not responded. He did keep every one of these tablets in his house, where they were found 3,700 years later.', { size: 10, color: g(0.35) }), a.size[0] - 32 - 16 - 6 - P.symSize('arrowshape.turn.up.left.fill', 9)[0])),
        Spacer()));
  };

  // ---- FireQuestion
  const soOrange = P.rgb(0.96, 0.5, 0.14), soLink = P.rgb(0.04, 0.45, 0.8);
  P.artifacts.fireQuestion = (a, t) => {
    const closed = t > 0.7;
    const votes = (n, accepted) => V({ spacing: 2, style: { width: 44, flex: 'none' } },
      Sym('arrowtriangle.up.fill', { size: 13, color: g(0.7) }),
      T(n, { size: 13, weight: 'semibold', color: g(0.3) }),
      Sym('arrowtriangle.down.fill', { size: 13, color: g(0.7) }),
      accepted && div({ paddingTop: 3 }, Sym('checkmark', { size: 15, weight: 'heavy', color: P.rgb(0.2, 0.6, 0.3) })));
    const tag = (s) => Pill(T(s, { size: 9.5, color: P.rgb(0.2, 0.4, 0.6) }), 5, 17, { borderRadius: 3, background: P.rgb(0.88, 0.93, 0.97) });
    const comment = (text, who, shown) => div({ padding: '3px 0', position: 'relative', opacity: shown },
      T([S(text + ' – ', { color: g(0.25) }), S(who, { color: soLink })], { size: 9.5 }),
      div({ position: 'absolute', left: 0, right: 0, top: 0, height: 1, background: g(0.9) }));
    return root({ background: white },
      H({ spacing: 5, style: { padding: '0 14px', height: 36, background: g(0.97), flex: 'none', position: 'relative' } },
        Sym('flame.fill', { size: 13, color: soOrange }),
        T(['logstack', B('overflow')], { size: 13, color: black }),
        Spacer(),
        Pill(T('Ask Question', { size: 10, weight: 'medium', color: white }), 8, 22, { borderRadius: 3, background: soLink }),
        div({ position: 'absolute', left: 0, right: 0, top: 0, height: 3, background: soOrange })),
      V({ align: 'leading', spacing: 8, style: { padding: 14, flex: '1 1 0', minHeight: 0 } },
        T('How do I make fire?' + (closed ? ' [duplicate]' : ''), { size: 17, color: black }),
        T('Asked 400,000 years ago · Viewed by everyone, eventually', { size: 9.5, color: g(0.45) }),
        Rule(g(0.88)),
        closed && V({ align: 'leading', spacing: 3, style: { padding: 9, alignSelf: 'stretch', borderRadius: 4, background: P.rgb(1, 0.97, 0.86), position: 'relative', opacity: smooth(t, 0.7, 0.78) } },
          T('This question already has answers here:', { size: 10.5, weight: 'semibold', color: black }),
          T('How do I keep a fire going once lightning starts one?  (asked 1,000,000 years ago, Wonderwerk Cave)', { size: 10.5, color: soLink }),
          T('Closed 400,000 years ago.', { size: 9.5, color: g(0.4) }),
          Stroke(P.rgb(0.9, 0.8, 0.45), 1, 4)),
        H({ align: 'top', spacing: 6, style: { alignSelf: 'stretch' } },
          votes(t < 0.2 ? '0' : t < 0.45 ? '12' : '8,041'),
          flexV({ align: 'leading', spacing: 6 },
            T("I have two sticks, dry grass and a piece of flint. Waiting for lightning works but is not reproducible. Rubbing the sticks gets them warm and then my arms give out.\nWhat I've tried: shouting at it. Expected: fire. Actual: no fire.", { size: 11, color: black, lineSpacing: 1.5, style: { top: 0 } }),
            H({ spacing: 4, style: { alignSelf: 'stretch' } }, tag('fire'), tag('sticks'), tag('cooking'), tag('pleistocene'), Spacer(), T('heidelbergensis_400ka', { size: 9.5, color: soLink })),
            t > 0.2 && comment('Why do you want fire? What are you actually trying to do? Raw food is fine.', 'neanderthal_dad', smooth(t, 0.2, 0.27)),
            t > 0.32 && comment('Works on my savanna.', 'erectus', smooth(t, 0.32, 0.39)))),
        t > 0.45 && V({ align: 'leading', spacing: 6, style: { opacity: smooth(t, 0.45, 0.53), alignSelf: 'stretch' } },
          T('1 Answer', { size: 12.5, color: black }),
          H({ align: 'top', spacing: 6, style: { alignSelf: 'stretch' } },
            votes('400k', true),
            flexV({ align: 'leading', spacing: 5 },
              T('Spin one stick against the other, faster, into the dry grass, and blow. Then cook everything. Cooked food gives more energy for less chewing, and the brain is an expensive organ. You will also want it for light, warmth, and keeping the lions back.', { size: 11, color: black, lineSpacing: 1.5, style: { top: 0 } }),
              t > 0.58 && comment('This changed my life. And my jaw.', 'sapiens', smooth(t, 0.58, 0.65))))),
        Spacer()));
  };

  // ---- TempleGantt
  const ganttTasks = [['Quarry 5 m limestone pillars', 'foragers', 9600, 9300, 'orange'], ['Carve foxes, boars, vultures', 'foragers', 9550, 9000, 'orange'],
    ['Raise the great enclosures', 'foragers', 9500, 8800, 'orange'], ['Feasts for the workforce', 'foragers', 9500, 8200, 'orange'],
    ['Domesticate wheat', 'unassigned', 8800, 8300, 'green'], ['Herd sheep and goats', 'unassigned', 8500, 8000, 'green'],
    ['Build a village', 'blocked', 8300, 7500, 'blue'], ['Invent pottery', 'not started', 7000, 6500, 'blue'], ['Invent writing', 'not started', 3400, 3200, 'blue']];
  const gFrom = 9800, gTo = 3000;
  P.artifacts.templeGantt = (a, t) => {
    const now = gFrom - smooth(t, 0.05, 0.95) * (gFrom - gTo);
    const gw = a.size[0], gh = a.size[1] - 31;
    const left = 250, rowH = 27, top = 22;
    // (The last year's line stops short of the edge by the width of its label, which is to its right.)
    const x = (year) => left + ((gw - left - 54) * (gFrom - year)) / (gFrom - gTo);
    const at = (px, py, style, ...kids) => div(Object.assign({ position: 'absolute', left: px, top: py }, style), ...kids);
    const kids = [];
    for (let y = 9000; y >= 3000; y -= 1000) {
      kids.push(at(x(y), 0, { width: 1, height: gh, background: g(0.9) }));
      kids.push(at(x(y) + 3, 5, {}, T(y.toLocaleString('en-US') + ' BCE', { size: 8.5, color: g(0.45), nowrap: true })));
    }
    const red = P.sys('red');
    ganttTasks.forEach((task, k) => {
      const y = top + k * rowH;
      const done = P.clamp((task[2] - now) / (task[2] - task[3]), 0, 1);
      const width = Math.max(x(task[3]) - x(task[2]), 5);
      kids.push(at(0, y, { width: gw, height: rowH, background: k % 2 === 0 ? g(0.975) : white }));
      kids.push(at(10, y + 7, { width: 168 }, T(task[0], { size: 10.5, color: black })));
      kids.push(at(180, y + 8, { width: 66 }, T(done >= 1 ? 'done' : done > 0 ? (task[1] === 'foragers' ? 'foragers' : 'in progress') : task[1], { size: 9, color: task[1] === 'blocked' && done === 0 ? red : g(0.45) })));
      kids.push(at(x(task[2]), y + 7, { width, height: 13, borderRadius: 3, background: P.sys(task[4], 0.22) }));
      kids.push(at(x(task[2]), y + 7, { width: Math.max(width * done, done > 0 ? 3 : 0), height: 13, borderRadius: 3, background: P.sys(task[4], 0.85) }));
    });
    kids.push(at(left - 6, 0, { width: 1, height: gh, background: g(0.82) }));
    kids.push(at(x(now), 16, { width: 1.5, height: gh - 16, background: P.sys('red', 0.8) }));
    kids.push(at(x(now) - 16, 16, {}, Pill(T('today', { size: 8.5, weight: 'bold', color: white, nowrap: true }), 4, 13, { borderRadius: 3, background: P.sys('red', 0.85) })));
    kids.push(at(10, top + ganttTasks.length * rowH + 8, { opacity: smooth(t, 0.3, 0.4) },
      Pill(T('⚠︎ Dependency error: “Build a village” was scheduled after “Raise the great enclosures”. Temple first, houses later.', { size: 9.5, color: P.rgb(0.6, 0.35, 0), nowrap: true }), 8, 20, { borderRadius: 3, background: P.rgb(1, 0.95, 0.8) })));
    return root({ background: white },
      H({ spacing: 10, style: { padding: '0 12px', height: 30, background: g(0.95), flex: 'none' } },
        Sym('chart.bar.doc.horizontal', { size: 12, color: P.rgb(0.2, 0.5, 0.3) }),
        T('Göbekli Tepe: Project Plan', { size: 12, weight: 'semibold', color: black }),
        Spacer(),
        T('Budget: none · Staff: ~500 hunter-gatherers · Farmers: 0', { size: 9.5, color: g(0.4) })),
      Rule(g(0.82)),
      div({ position: 'relative', flex: '1 1 0', minHeight: 0 }, kids));
  };

  // ---- CavePaint
  const face = P.rgb(0.75, 0.75, 0.75);
  const paintTools = ['rectangle.dashed', 'lasso', 'eraser', 'drop', 'eyedropper', 'magnifyingglass', 'pencil', 'paintbrush.pointed.fill',
    'sparkles', 'textformat', 'line.diagonal', 'scribble', 'rectangle', 'pentagon', 'oval', 'capsule'];
  const pigments = [g(0.1), P.rgb(0.25, 0.18, 0.14), P.rgb(0.6, 0.2, 0.1), P.rgb(0.8, 0.6, 0.25)];
  /// A raised (or sunken) edge of the old kind: light on two sides, dark on the other two (the dark drawn last).
  const Bevel = (sunken) => {
    const a = sunken ? g(0.4) : white, b = sunken ? white : g(0.4);
    return div({ position: 'absolute', inset: 0, pointerEvents: 'none', boxShadow: `inset -1px -1px 0 ${b}, inset 1px 1px 0 ${a}` });
  };
  const strokes = (() => {
    const pts = [], rows = 7, xs = [];
    for (let k = 0; k <= 20; k++) xs.push(k * 0.05);
    for (let r = 0; r < rows; r++) {
      const y = (r + 0.5) / rows;
      for (const x of r % 2 === 0 ? xs : xs.slice().reverse()) pts.push([x, y + 0.035 * Math.sin(x * 19 + r * 2)]);
    }
    return pts;
  })();
  let paintScratch = null, paintWall = null;
  P.artifacts.cavePaint = (a, t) => {
    const f = smooth(t, 0.06, 0.9);
    const cw = a.size[0] - 52 - 4 - 4, ch = a.size[1] - 20 - 40 - 22;
    const pts = strokes.map((p) => [p[0] * cw, p[1] * ch]);
    const at = f * (pts.length - 1), k = Math.min(Math.floor(at), pts.length - 2), r = at - k;
    const head = [pts[k][0] + (pts[k + 1][0] - pts[k][0]) * r, pts[k][1] + (pts[k + 1][1] - pts[k][1]) * r];
    const painting = P.Canvas(cw, ch, (ctx, w, h) => {
      const img = P.picture('lascaux');
      if (!img) return;
      const scale0 = Math.max(w / img.naturalWidth, h / img.naturalHeight), iw0 = img.naturalWidth * scale0, ih0 = img.naturalHeight * scale0;
      // The bare wall the brush hasn't reached: the same rock, its bumps and colour but none of the animals (blurred out,
      // pale), lit from one side by the lamp. (A flat colour here looked like a hole in the picture.)
      // (Blurred by drawing it tiny and back up: WebKit's canvas has no filter.)
      if (!paintWall) paintWall = document.createElement('canvas');
      const tiny = paintWall; tiny.width = 24; tiny.height = Math.max(4, Math.round(24 * h / w));
      const tc = tiny.getContext('2d'); tc.imageSmoothingQuality = 'high';
      tc.drawImage(img, (tiny.width - iw0 * tiny.width / w) / 2, (tiny.height - ih0 * tiny.height / h) / 2, iw0 * tiny.width / w, ih0 * tiny.height / h);
      ctx.save(); ctx.imageSmoothingEnabled = true; ctx.imageSmoothingQuality = 'high'; ctx.drawImage(tiny, 0, 0, w, h); ctx.restore();
      ctx.fillStyle = 'rgba(214,190,150,0.55)'; ctx.fillRect(0, 0, w, h);
      // Grain in the limestone (the same specks every time).
      for (let n = 0; n < 900; n++) {
        const r = (k) => { const v = Math.sin(n * 12.9898 + k * 78.233) * 43758.5453; return v - Math.floor(v); };
        const x = r(1) * w, y = r(2) * h, d = Math.floor(r(3) * 7);
        ctx.fillStyle = d < 3 ? 'rgba(70,50,30,0.18)' : 'rgba(255,245,225,0.22)'; ctx.fillRect(x, y, 1 + (d % 2), 1 + ((d >> 1) % 2));
      }
      const lamp = ctx.createRadialGradient(w * 0.2, h * 0.3, 0, w * 0.2, h * 0.3, w * 0.95);
      lamp.addColorStop(0, 'rgba(255,200,120,0.12)'); lamp.addColorStop(1, 'rgba(40,20,5,0.35)');
      ctx.fillStyle = lamp; ctx.fillRect(0, 0, w, h);
      if (f <= 0) return;
      // The picture, through a mask: the brush's path so far (by length), stroked wide with round ends.
      if (!paintScratch) paintScratch = document.createElement('canvas');
      const s = paintScratch; s.width = Math.round(w * 2); s.height = Math.round(h * 2);
      const m = s.getContext('2d'); m.setTransform(2, 0, 0, 2, 0, 0);
      let total = 0; const lens = [];
      for (let i = 1; i < pts.length; i++) { const l = Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]); lens.push(l); total += l; }
      let leftLen = total * f;
      m.beginPath(); m.moveTo(pts[0][0], pts[0][1]);
      for (let i = 1; i < pts.length && leftLen > 0; i++) {
        const l = lens[i - 1];
        if (l <= leftLen) m.lineTo(pts[i][0], pts[i][1]);
        else m.lineTo(pts[i - 1][0] + ((pts[i][0] - pts[i - 1][0]) * leftLen) / l, pts[i - 1][1] + ((pts[i][1] - pts[i - 1][1]) * leftLen) / l);
        leftLen -= l;
      }
      m.lineWidth = (h / 7) * 1.5; m.lineCap = 'round'; m.lineJoin = 'round'; m.strokeStyle = '#000'; m.stroke();
      m.globalCompositeOperation = 'source-in';
      const scale = Math.max(w / img.naturalWidth, h / img.naturalHeight), iw = img.naturalWidth * scale, ih = img.naturalHeight * scale;
      m.imageSmoothingQuality = 'high';
      m.drawImage(img, (w - iw) / 2, (h - ih) / 2, iw, ih);
      ctx.drawImage(s, 0, 0, w, h);
    });
    const menu = (m) => T([S(m[0], { textDecoration: 'underline' }), m.slice(1)], { size: 11, color: black });
    const status = (node, style) => Fr({ h_: 18, style }, node, Bevel(true));
    return root({ background: face },
      H({ spacing: 12, style: { padding: '0 8px', height: 20, flex: 'none' } }, ['File', 'Edit', 'View', 'Image', 'Pigments', 'Help'].map(menu), Spacer()),
      H({ spacing: 4, style: { flex: '1 1 0', minHeight: 0, alignItems: 'stretch' } },
        V({ spacing: 6, style: { width: 52, flex: 'none' } },
          div({ display: 'grid', gridTemplateColumns: '24px 24px', flex: 'none' },
            paintTools.map((s, k) => Fr({ w: 24, h_: 24, style: { background: k === 7 ? g(0.88) : face } }, Sym(s, { size: 11, color: black }), Bevel(k === 7)))),
          V({ spacing: 5, style: { padding: '5px 0', width: 42, position: 'relative', flex: 'none' } },
            [3, 5, 8].map((w) => Fr({ h_: 8, style: { padding: '0 4px', background: w === 8 ? P.rgb(0, 0, 0.5) : null } }, div({ width: 26, height: w / 2.2, borderRadius: 4, background: w === 8 ? white : black }))),
            Bevel(true)),
          Spacer()),
        div({ flex: '1 1 0', minWidth: 0, marginRight: 4, position: 'relative', overflow: 'hidden', background: P.rgb(0.82, 0.74, 0.6) },
          painting,
          f < 1 && Sym('paintbrush.pointed.fill', { size: 20, color: black, style: { position: 'absolute', left: head[0] + 9, top: head[1] - 9, transform: 'translate(-50%, -50%)', filter: 'drop-shadow(0 0 1px #fff)' } }),
          Bevel(true))),
      H({ spacing: 6, style: { padding: '0 6px', height: 40, flex: 'none' } },
        div({ width: 32, height: 32, padding: 3, position: 'relative', flex: 'none' },
          div({ position: 'absolute', left: 12, top: 12, width: 15, height: 15, background: pigments[3] }, Bevel(false)),
          div({ position: 'absolute', left: 3, top: 3, width: 15, height: 15, background: pigments[2] }, Bevel(false)),
          Bevel(true)),
        H({ spacing: 1 },
          pigments.map((p) => div({ width: 16, height: 16, background: p, position: 'relative', flex: 'none' }, Bevel(true))),
          [...Array(10)].map(() => Fr({ w: 16, h_: 16, style: { background: face } }, Bevel(true), Sym('xmark', { size: 7, color: g(0.5) })))),
        T('Blue, green: not invented', { size: 9.5, color: g(0.3) }),
        Spacer()),
      H({ spacing: 4, style: { padding: '0 4px 4px', flex: 'none' } },
        status(T('For Help, ask an elder. Brush: chewed twig. Light: one tallow lamp.', { size: 10, color: black }), { flex: '1 1 0', padding: '0 5px', justifyContent: 'flex-start' }),
        status(T('~17,000 BP', { size: 10, color: black }), { width: 84 })));
  };

  // ---- FlatPack
  const flatSteps = [[0, 0.2535, 0.08], [0.2535, 0.4805, 0.28], [0.4805, 0.7145, 0.5], [0.7145, 1, 0.74]];
  const stepsTop = 0.4;
  P.x.FlatPack = { searchText: ['STÖNHENJ', '30x', '80x', '1x', '781204', '781205', '781206', '781207', '1000x', '240 km', 'click!', '21.6', 'AA-3000-BCE-1'] };
  P.artifacts.flatPack = (a, t) => {
    const aw = a.size[0] - 20, ah = a.size[1] - 20;
    const w = Math.min(aw, ah * 1.5), h = w / 1.5;
    return Fr({ style: { background: white, flex: null } },
      div({ width: w, height: h, position: 'relative', background: white, flex: 'none' },
        P.Img('stonhenj', { fit: 'fit', position: 'left top', style: { position: 'absolute', inset: 0 } }),
        flatSteps.map((s) => div({ position: 'absolute', left: w * s[0], top: h * stepsTop, width: w * (s[1] - s[0]), height: h * (1 - stepsTop), background: white, opacity: 1 - smooth(t, s[2], s[2] + 0.12) }))));
  };

  // ---- WorldLand.swift's polygons (for the trip's map), parsed on first use.
  let landPolys = null;
  function worldLand() {
    if (!landPolys) landPolys = WORLD_LAND.split('\n').filter((l) => /^[AGEUS] /.test(l)).map((l) => Float32Array.from(l.slice(2).split(/[ ,]/).map(Number)));
    return landPolys;
  }
  // Generated from Sources/Opticon/Prologue/WorldLand.swift by build/p1/gen-worldland.py; don't edit by hand.
  /*WORLD_LAND_BEGIN*/
  const WORLD_LAND = `S -60,-79.87 -60,-80.76 -60.16,-81 -62.26,-80.86 -64.49,-80.92 -65.74,-80.59 -65.74,-80.55 -66.29,-80.26 -64.04,-80.29 -61.88,-80.39 -61.14,-79.98 -60.61,-79.63
S -60,-79.87 -59.57,-80.04 -59.87,-80.55 -60,-80.76
S -159.21,-79.5 -161.13,-79.63 -162.44,-79.28 -163.03,-78.93 -163.07,-78.87 -163.71,-78.6 -163.71,-78.6 -163.11,-78.22 -161.25,-78.38 -160.25,-78.69 -159.48,-79.05
S -45.15,-78.05 -45,-78.1 -45,-80.36 -46.51,-80.59 -48.39,-80.83 -50.48,-81.03 -52.85,-80.97 -54.16,-80.63 -53.99,-80.22 -51.85,-79.95 -50.99,-79.61 -50.36,-79.18 -49.91,-78.81 -49.31,-78.46 -48.66,-78.05 -48.66,-78.05 -48.15,-78.05 -46.66,-77.83
S -45,-78.1 -43.92,-78.48 -43.49,-79.09 -43.37,-79.52 -43.33,-80.03 -44.88,-80.34 -45,-80.36
S -121.21,-73.5 -120,-73.65 -120,-74.03 -120.23,-74.09 -121.62,-74.01 -122.62,-73.66 -122.62,-73.66 -122.41,-73.32
S -120,-73.65 -119.92,-73.66 -118.72,-73.48 -119.29,-73.83 -120,-74.03
S -125.56,-73.48 -124.03,-73.87 -124.62,-73.83 -125.91,-73.74 -127.28,-73.46 -127.28,-73.46 -126.56,-73.25
S -98.98,-71.93 -97.88,-72.07 -96.79,-71.95 -96.2,-72.52 -96.98,-72.44 -98.2,-72.48 -99.43,-72.44 -100.78,-72.5 -101.8,-72.31 -102.33,-71.89 -102.33,-71.89 -101.7,-71.72 -100.43,-71.85
S -75,-71.75 -75.01,-71.66 -75,-71.66
S -68.45,-70.96 -68.33,-71.41 -68.51,-71.8 -68.78,-72.17 -69.96,-72.31 -71.08,-72.5 -72.39,-72.48 -71.9,-72.09 -73.07,-72.23 -74.19,-72.37 -74.95,-72.07 -75,-71.75 -75,-71.66 -73.92,-71.27 -73.92,-71.27 -73.23,-71.15 -72.07,-71.19 -71.78,-70.68 -71.72,-70.31 -71.74,-69.51 -71.17,-69.04 -70.25,-68.88 -69.72,-69.25 -69.49,-69.62 -69.06,-70.07 -68.73,-70.51
S -165,-90 -167.5,-90 -170,-90 -172.5,-90 -175,-90 -177.5,-90 -180,-90 -180,-87.36 -180,-84.71 -179.94,-84.72 -179.06,-84.14 -177.26,-84.45 -177.14,-84.42 -176.86,-84.33 -176.52,-84.23 -176.23,-84.14 -176.08,-84.1 -175.93,-84.1 -175.83,-84.12 -174.38,-84.53 -173.12,-84.12 -172.89,-84.06 -169.95,-83.88 -169,-84.12 -168.53,-84.24 -167.02,-84.57 -165,-84.75 -165,-87.38
S -150,-90 -152.5,-90 -155,-90 -157.5,-90 -160,-90 -162.5,-90 -165,-90 -165,-87.38 -165,-84.75 -164.18,-84.83 -161.93,-85.14 -160,-85.26 -158.07,-85.37 -155.19,-85.1 -153.07,-85.2 -150.94,-85.3 -150,-85.42 -150,-84.3 -150.06,-84.3 -150.9,-83.9 -153.59,-83.69 -153.41,-83.24 -153.04,-82.83 -152.67,-82.45 -152.86,-82.04 -154.53,-81.77 -155.29,-81.42 -156.84,-81.1 -154.41,-81.16 -152.1,-81 -150.65,-81.34 -150,-81.23 -150,-79.34 -151.59,-79.3 -153.39,-79.16 -155.33,-79.06 -155.98,-78.69 -157.27,-78.38 -158.05,-78.03 -158.37,-76.89 -157.88,-76.99 -156.97,-77.3 -155.33,-77.2 -153.74,-77.07 -152.92,-77.5 -151.33,-77.4 -150,-77.18 -150,-77.18 -150,-79.75 -150,-82.31 -150,-84.87 -150,-87.44
S -135,-75 -135,-77.5 -135,-80 -135,-82.5 -135,-85 -135,-87.5 -135,-90 -137.5,-90 -140,-90 -142.5,-90 -145,-90 -147.5,-90 -150,-90 -150,-87.71 -150,-85.42 -148.53,-85.61 -145.89,-85.32 -143.11,-85.04 -142.89,-84.57 -144.86,-84.55 -146.83,-84.53 -148.41,-84.42 -150,-84.3 -150,-82.77 -150,-81.23 -148.87,-81.04 -147.22,-80.67 -146.42,-80.34 -146.77,-79.93 -148.06,-79.65 -149.53,-79.36 -150,-79.34 -150,-77.18 -148.75,-76.91 -147.61,-76.58 -146.1,-76.48 -146.14,-76.11 -146.5,-75.73 -146.2,-75.38 -144.91,-75.2 -144.32,-75.54 -142.79,-75.34 -141.64,-75.09 -140.21,-75.07 -139.29,-75 -137.14,-75
S -135,-75 -137.14,-75 -139.29,-75 -138.86,-74.97 -137.51,-74.73 -136.43,-74.52 -135.21,-74.3 -135,-74.32
S -120,-75 -120,-77.5 -120,-80 -120,-82.5 -120,-85 -120,-87.5 -120,-90 -122.5,-90 -125,-90 -127.5,-90 -130,-90 -132.5,-90 -135,-90 -135,-87.5 -135,-85 -135,-82.5 -135,-80 -135,-77.5 -135,-75 -132.5,-75 -130,-75 -127.5,-75 -125,-75 -122.5,-75
S -120,-75 -122.5,-75 -125,-75 -127.5,-75 -130,-75 -132.5,-75 -135,-75 -135,-74.32 -134.43,-74.36 -133.75,-74.44 -132.26,-74.3 -130.93,-74.48 -129.55,-74.46 -128.24,-74.32 -126.89,-74.42 -125.4,-74.52 -124.01,-74.48 -122.56,-74.5 -121.07,-74.52 -120,-74.49
S -105,-75 -105,-77.5 -105,-80 -105,-82.5 -105,-85 -105,-87.5 -105,-90 -107.5,-90 -110,-90 -112.5,-90 -115,-90 -117.5,-90 -120,-90 -120,-87.5 -120,-85 -120,-82.5 -120,-80 -120,-77.5 -120,-75 -117.08,-75 -114.17,-75 -111.25,-75 -108.34,-75 -107.56,-75.18 -106.15,-75.13 -105.24,-75
S -105,-75 -107.5,-75 -110,-75 -112.5,-75 -115,-75 -117.5,-75 -120,-75 -120,-74.49 -119.7,-74.48 -118.68,-74.19 -117.47,-74.03 -116.22,-74.24 -115.02,-74.07 -113.94,-73.71 -113.3,-74.03 -112.95,-74.38 -112.3,-74.71 -111.26,-74.42 -110.07,-74.79 -108.71,-74.91 -108.34,-75 -106.79,-75 -105.24,-75 -105,-74.97
S -90,-75 -90,-77.5 -90,-80 -90,-82.5 -90,-85 -90,-87.5 -90,-90 -92.5,-90 -95,-90 -97.5,-90 -100,-90 -102.5,-90 -105,-90 -105,-87.5 -105,-85 -105,-82.5 -105,-80 -105,-77.5 -105,-75 -103.25,-75 -102.02,-75.13 -100.65,-75.3 -100.28,-75 -97.71,-75 -95.14,-75 -92.57,-75
S -90,-75 -92.5,-75 -95,-75 -97.5,-75 -100,-75 -102.5,-75 -105,-75 -105,-74.97 -104.88,-74.95 -103.37,-74.99 -103.25,-75 -100.28,-75 -100.12,-74.87 -100.76,-74.54 -101.25,-74.19 -102.55,-74.11 -103.11,-73.73 -103.33,-73.36 -103.68,-72.62 -102.92,-72.75 -101.61,-72.81 -100.31,-72.75 -99.14,-72.91 -98.12,-73.21 -97.69,-73.56 -96.34,-73.62 -95.04,-73.48 -93.67,-73.28 -92.44,-73.17 -91.42,-73.4 -90.09,-73.32 -90,-73.24
S -75,-75 -75,-76.69 -75.56,-76.71 -77.24,-76.71 -76.93,-77.1 -75.4,-77.28 -75,-77.38 -75,-78.21 -76.5,-78.12 -77.93,-78.38 -77.98,-78.79 -78.02,-79.18 -76.85,-79.51 -76.63,-79.89 -75.36,-80.26 -75,-80.29 -75,-82.71 -75,-85.14 -75,-87.57 -75,-90 -77.5,-90 -80,-90 -82.5,-90 -85,-90 -87.5,-90 -90,-90 -90,-87.5 -90,-85 -90,-82.5 -90,-80 -90,-77.5 -90,-75 -87.5,-75 -85,-75 -82.5,-75 -80,-75 -77.5,-75
S -75,-75 -77.5,-75 -80,-75 -82.5,-75 -85,-75 -87.5,-75 -90,-75 -90,-73.24 -89.23,-72.56 -88.42,-73.01 -87.27,-73.19 -86.01,-73.09 -85.19,-73.48 -83.88,-73.52 -82.67,-73.64 -81.47,-73.85 -80.69,-73.48 -80.3,-73.13 -79.3,-73.52 -77.93,-73.42 -76.91,-73.64 -76.22,-73.97 -75,-73.88
S -63.87,-75 -64.35,-75.26 -65.86,-75.64 -67.19,-75.79 -68.45,-76.01 -69.8,-76.22 -70.6,-76.63 -72.21,-76.67 -73.97,-76.63 -75,-76.69 -75,-77.38 -74.28,-77.56 -73.66,-77.91 -74.77,-78.22 -75,-78.21 -75,-80.29 -73.24,-80.42 -71.44,-80.69 -70.01,-81 -68.19,-81.32 -65.7,-81.47 -63.26,-81.75 -61.55,-82.04 -60,-82.32 -60,-84.88 -60,-87.44 -60,-90 -62.5,-90 -65,-90 -67.5,-90 -70,-90 -72.5,-90 -75,-90 -75,-87.5 -75,-85 -75,-82.5 -75,-80 -75,-77.5 -75,-75 -72.22,-75 -69.44,-75 -66.66,-75
S -60,-64.24 -60.61,-64.31 -61.3,-64.54 -62.02,-64.8 -62.51,-65.09 -62.65,-65.48 -62.59,-65.86 -62.12,-66.19 -62.81,-66.43 -63.75,-66.5 -64.29,-66.84 -64.88,-67.15 -65.51,-67.58 -65.67,-67.95 -65.31,-68.37 -64.78,-68.68 -63.96,-68.91 -63.2,-69.23 -62.79,-69.62 -62.57,-69.99 -62.28,-70.38 -61.81,-70.72 -61.51,-71.09 -61.38,-72.01 -61.08,-72.38 -61,-72.77 -60.69,-73.17 -60.83,-73.7 -61.38,-74.11 -61.96,-74.44 -63.3,-74.58 -63.75,-74.93 -63.87,-75 -66.66,-75 -69.44,-75 -72.22,-75 -75,-75 -75,-73.88 -74.89,-73.87 -73.85,-73.66 -72.83,-73.4 -71.62,-73.26 -70.21,-73.15 -68.94,-73.01 -67.96,-72.79 -67.37,-72.48 -67.13,-72.05 -67.25,-71.64 -67.56,-71.25 -67.92,-70.85 -68.23,-70.46 -68.49,-70.11 -68.54,-69.72 -68.45,-69.33 -67.98,-68.95 -67.58,-68.54 -67.43,-68.15 -67.62,-67.72 -67.74,-67.33 -67.25,-66.88 -66.7,-66.58 -66.06,-66.21 -65.37,-65.9 -64.57,-65.6 -64.18,-65.17 -63.63,-64.9 -63,-64.64 -62.04,-64.58 -61.41,-64.27 -60.71,-64.07 -60,-63.97
S -60,-75 -60,-77.44 -60,-79.88 -60,-82.32 -59.69,-82.38 -58.71,-82.85 -58.22,-83.22 -57.01,-82.87 -55.36,-82.57 -53.62,-82.26 -51.54,-82 -49.76,-81.73 -47.27,-81.71 -45,-81.84 -45,-84.56 -45,-87.28 -45,-90 -47.5,-90 -50,-90 -52.5,-90 -55,-90 -57.5,-90 -60,-90 -60,-87.5 -60,-85 -60,-82.5 -60,-80 -60,-77.5 -60,-75
S -58.61,-64.15 -59.05,-64.37 -59.79,-64.21 -60,-64.24 -60,-66.93 -60,-69.62 -60,-72.31 -60,-75 -60,-75 -60,-72.24 -60,-69.49 -60,-66.73 -60,-63.97 -59.89,-63.96 -59.16,-63.7 -58.59,-63.39 -57.81,-63.27 -57.22,-63.53 -57.6,-63.86
S -45,-81.84 -44.83,-81.85 -42.81,-82.08 -42.16,-81.65 -40.77,-81.36 -38.24,-81.34 -36.27,-81.12 -34.39,-80.91 -32.31,-80.77 -30.1,-80.59 -30,-80.58 -30,-79.27 -31.62,-79.3 -33.68,-79.46 -35.64,-79.46 -35.91,-79.08 -35.78,-78.34 -35.33,-78.12 -33.9,-77.89 -32.21,-77.65 -31,-77.36 -30,-77.12 -30,-79.69 -30,-82.27 -30,-84.85 -30,-87.42 -30,-90 -32.5,-90 -35,-90 -37.5,-90 -40,-90 -42.5,-90 -45,-90 -45,-87.28 -45,-84.56
S -30,-80.58 -28.55,-80.34 -29.25,-79.99 -29.69,-79.63 -29.69,-79.26 -30,-79.27 -30,-77.12 -29.78,-77.07 -28.88,-76.67 -27.51,-76.5 -26.16,-76.36 -25.47,-76.28 -23.93,-76.24 -22.46,-76.11 -21.22,-75.91 -20.01,-75.67 -18.91,-75.44 -17.52,-75.13 -17.19,-75 -15,-75 -15,-77.5 -15,-80 -15,-82.5 -15,-85 -15,-87.5 -15,-90 -17.5,-90 -20,-90 -22.5,-90 -25,-90 -27.5,-90 -30,-90 -30,-87.64 -30,-85.29 -30,-82.93
S -17.19,-75 -16.64,-74.79 -15.7,-74.5 -15.41,-74.11 -16.47,-73.87 -16.11,-73.46 -15.45,-73.15 -15,-73.06 -15,-75
S -15,-75 -12.5,-75 -10,-75 -7.5,-75 -5,-75 -2.5,-75 0,-75 0,-77.5 0,-80 0,-82.5 0,-85 0,-87.5 0,-90 -2.5,-90 -5,-90 -7.5,-90 -10,-90 -12.5,-90 -15,-90 -15,-87.5 -15,-85 -15,-82.5 -15,-80 -15,-77.5
S -15,-75 -15,-73.06 -14.41,-72.95 -13.31,-72.72 -12.29,-72.4 -11.51,-72.01 -11.02,-71.54 -10.3,-71.27 -9.1,-71.32 -8.61,-71.66 -7.42,-71.7 -7.38,-71.32 -6.87,-70.93 -5.79,-71.03 -5.54,-71.4 -4.34,-71.46 -3.05,-71.29 -1.8,-71.17 -0.66,-71.23 -0.23,-71.64 0,-71.57 0,-73.28 0,-75 -2.5,-75 -5,-75 -7.5,-75 -10,-75 -12.5,-75
S 0,-75 2.5,-75 5,-75 7.5,-75 10,-75 12.5,-75 15,-75 15,-77.5 15,-80 15,-82.5 15,-85 15,-87.5 15,-90 12.5,-90 10,-90 7.5,-90 5,-90 2.5,-90 0,-90 0,-87.5 0,-85 0,-82.5 0,-80 0,-77.5
S 0,-75 0,-73.28 0,-71.57 0.87,-71.3 1.89,-71.13 3.02,-70.99 4.14,-70.85 5.16,-70.62 6.27,-70.46 7.14,-70.25 7.74,-69.89 8.49,-70.15 9.53,-70.01 10.25,-70.48 10.82,-70.83 11.95,-70.64 12.4,-70.25 13.42,-69.97 14.73,-70.03 15,-70.28 15,-72.64 15,-75 12.5,-75 10,-75 7.5,-75 5,-75 2.5,-75
S 15,-75 17.5,-75 20,-75 22.5,-75 25,-75 27.5,-75 30,-75 30,-77.5 30,-80 30,-82.5 30,-85 30,-87.5 30,-90 27.5,-90 25,-90 22.5,-90 20,-90 17.5,-90 15,-90 15,-87.5 15,-85 15,-82.5 15,-80 15,-77.5
S 15,-75 15,-72.64 15,-70.28 15.13,-70.4 15.95,-70.03 17.03,-69.91 18.2,-69.87 19.26,-69.89 20.38,-70.01 21.45,-70.07 21.92,-70.4 22.57,-70.7 23.67,-70.52 24.84,-70.48 25.98,-70.48 27.09,-70.46 28.09,-70.32 29.15,-70.21 30,-69.94 30,-72.47 30,-75 27.5,-75 25,-75 22.5,-75 20,-75 17.5,-75
S 30,-75 32.5,-75 35,-75 37.5,-75 40,-75 42.5,-75 45,-75 45,-77.5 45,-80 45,-82.5 45,-85 45,-87.5 45,-90 42.5,-90 40,-90 37.5,-90 35,-90 32.5,-90 30,-90 30,-87.5 30,-85 30,-82.5 30,-80 30,-77.5
S 30,-75 30,-72.47 30,-69.94 30.03,-69.93 30.97,-69.76 31.99,-69.66 32.75,-69.38 33.3,-68.84 33.87,-68.5 34.91,-68.66 35.3,-69.01 36.16,-69.25 37.2,-69.17 37.91,-69.52 38.65,-69.78 39.67,-69.54 40.02,-69.11 40.92,-68.93 41.96,-68.6 42.94,-68.46 44.11,-68.27 44.9,-68.05 45,-68.02 45,-70.35 45,-72.67 45,-75 42.5,-75 40,-75 37.5,-75 35,-75 32.5,-75
S 45,-75 47.5,-75 50,-75 52.5,-75 55,-75 57.5,-75 60,-75 60,-77.5 60,-80 60,-82.5 60,-85 60,-87.5 60,-90 57.5,-90 55,-90 52.5,-90 50,-90 47.5,-90 45,-90 45,-87.5 45,-85 45,-82.5 45,-80 45,-77.5
S 45,-75 45,-72.67 45,-70.35 45,-68.02 45.72,-67.82 46.5,-67.6 47.44,-67.72 48.34,-67.37 48.99,-67.09 49.93,-67.11 50.75,-66.88 50.95,-66.52 51.79,-66.25 52.61,-66.05 53.61,-65.9 54.53,-65.82 55.41,-65.88 56.36,-65.97 57.16,-66.25 57.26,-66.68 58.14,-67.01 58.74,-67.29 59.94,-67.41 60,-67.43 60,-69.95 60,-72.48 60,-75 57.5,-75 55,-75 52.5,-75 50,-75 47.5,-75
S 60,-75 62.5,-75 65,-75 67.5,-75 70,-75 72.5,-75 75,-75 75,-77.5 75,-80 75,-82.5 75,-85 75,-87.5 75,-90 72.5,-90 70,-90 67.5,-90 65,-90 62.5,-90 60,-90 60,-87.5 60,-85 60,-82.5 60,-80 60,-77.5
S 60,-75 60,-72.48 60,-69.95 60,-67.43 60.61,-67.68 61.43,-67.95 62.39,-68.01 63.19,-67.82 64.05,-67.41 64.99,-67.62 65.97,-67.74 66.91,-67.86 67.89,-67.93 68.89,-67.93 69.71,-68.97 69.67,-69.23 69.56,-69.68 68.6,-69.93 67.81,-70.31 67.95,-70.7 69.07,-70.68 68.93,-71.07 68.42,-71.44 67.95,-71.85 68.71,-72.17 69.87,-72.26 71.02,-72.09 71.57,-71.7 71.91,-71.32 72.45,-71.01 73.08,-70.72 73.34,-70.36 73.86,-69.87 74.49,-69.78 75,-69.76 75,-72.38 75,-75 72.5,-75 70,-75 67.5,-75 65,-75 62.5,-75
S 75,-75 77.5,-75 80,-75 82.5,-75 85,-75 87.5,-75 90,-75 90,-77.5 90,-80 90,-82.5 90,-85 90,-87.5 90,-90 87.5,-90 85,-90 82.5,-90 80,-90 77.5,-90 75,-90 75,-87.5 75,-85 75,-82.5 75,-80 75,-77.5
S 75,-75 75,-72.38 75,-69.76 75.63,-69.74 76.63,-69.62 77.64,-69.46 78.13,-69.07 78.43,-68.7 79.11,-68.33 80.09,-68.07 80.94,-67.88 81.48,-67.54 82.05,-67.37 82.78,-67.21 83.78,-67.31 84.68,-67.21 85.66,-67.09 86.75,-67.15 87.48,-66.88 87.99,-66.21 88.36,-66.48 88.83,-66.95 89.67,-67.15 90,-67.18 90,-69.78 90,-72.39 90,-75 87.5,-75 85,-75 82.5,-75 80,-75 77.5,-75
S 90,-75 92.5,-75 95,-75 97.5,-75 100,-75 102.5,-75 105,-75 105,-77.5 105,-80 105,-82.5 105,-85 105,-87.5 105,-90 102.5,-90 100,-90 97.5,-90 95,-90 92.5,-90 90,-90 90,-87.5 90,-85 90,-82.5 90,-80 90,-77.5
S 90,-75 90,-72.39 90,-69.78 90,-67.18 90.63,-67.23 91.59,-67.11 92.61,-67.19 93.55,-67.21 94.18,-67.11 95.02,-67.17 95.78,-67.39 96.68,-67.25 97.76,-67.25 98.68,-67.11 99.72,-67.25 100.38,-66.92 100.89,-66.58 101.58,-66.31 102.83,-65.56 103.48,-65.7 104.24,-65.97 104.91,-66.33 105,-66.37 105,-69.25 105,-72.12 105,-75 102.5,-75 100,-75 97.5,-75 95,-75 92.5,-75
S 105,-75 107.5,-75 110,-75 112.5,-75 115,-75 117.5,-75 120,-75 120,-77.5 120,-80 120,-82.5 120,-85 120,-87.5 120,-90 117.5,-90 115,-90 112.5,-90 110,-90 107.5,-90 105,-90 105,-87.5 105,-85 105,-82.5 105,-80 105,-77.5
S 105,-75 105,-72.12 105,-69.25 105,-66.37 106.18,-66.93 107.16,-66.95 108.08,-66.95 109.16,-66.84 110.24,-66.7 111.06,-66.43 111.74,-66.13 112.86,-66.09 113.6,-65.88 114.39,-66.07 114.9,-66.39 115.6,-66.7 116.7,-66.66 117.38,-66.92 118.58,-67.17 119.83,-67.27 120,-67.26 120,-69.84 120,-72.42 120,-75 117.5,-75 115,-75 112.5,-75 110,-75 107.5,-75
S 120,-75 122.5,-75 125,-75 127.5,-75 130,-75 132.5,-75 135,-75 135,-77.5 135,-80 135,-82.5 135,-85 135,-87.5 135,-90 132.5,-90 130,-90 127.5,-90 125,-90 122.5,-90 120,-90 120,-87.5 120,-85 120,-82.5 120,-80 120,-77.5
S 120,-75 120,-72.42 120,-69.84 120,-67.26 120.87,-67.19 121.65,-66.88 122.32,-66.56 123.22,-66.48 124.12,-66.62 125.16,-66.72 126.1,-66.56 127,-66.56 127.88,-66.66 128.8,-66.76 129.7,-66.58 130.78,-66.43 131.8,-66.39 132.94,-66.39 133.86,-66.29 134.76,-66.21 135,-65.78 135,-68.08 135,-70.39 135,-72.69 135,-75 132.5,-75 130,-75 127.5,-75 125,-75 122.5,-75
S 135,-75 137.5,-75 140,-75 142.5,-75 145,-75 147.5,-75 150,-75 150,-77.5 150,-80 150,-82.5 150,-85 150,-87.5 150,-90 147.5,-90 145,-90 142.5,-90 140,-90 137.5,-90 135,-90 135,-87.5 135,-85 135,-82.5 135,-80 135,-77.5
S 135,-75 135,-72.69 135,-70.39 135,-68.08 135,-65.78 135.03,-65.72 135.07,-65.31 135.7,-65.58 135.87,-66.03 136.21,-66.45 136.62,-66.78 137.46,-66.95 138.6,-66.9 139.91,-66.88 140.81,-66.82 142.12,-66.82 143.06,-66.8 144.37,-66.84 145.49,-66.92 146.2,-67.23 146,-67.6 146.65,-67.9 147.72,-68.13 148.84,-68.39 150,-68.54 150,-70.7 150,-72.85 150,-75 147.5,-75 145,-75 142.5,-75 140,-75 137.5,-75
S 150,-75 152.5,-75 155,-75 157.5,-75 160,-75 162.5,-75 165,-75 165,-75.12 164.96,-75.15 164.23,-75.46 163.82,-75.87 163.57,-76.24 163.47,-76.69 163.49,-77.07 164.06,-77.46 164.27,-77.83 164.74,-78.18 165,-78.2 165,-78.93 163.67,-79.12 161.77,-79.16 160.92,-79.73 160.75,-80.2 160.32,-80.57 159.79,-80.95 161.12,-81.28 161.63,-81.69 162.49,-82.06 163.71,-82.4 165,-82.69 165,-85.12 165,-87.56 165,-90 162.5,-90 160,-90 157.5,-90 155,-90 152.5,-90 150,-90 150,-87.5 150,-85 150,-82.5 150,-80 150,-77.5
S 150,-75 150,-72.85 150,-70.7 150,-68.54 150.13,-68.56 151.48,-68.72 152.5,-68.87 153.64,-68.89 154.28,-68.56 155.17,-68.84 155.93,-69.15 156.81,-69.38 158.03,-69.48 159.18,-69.6 159.67,-69.99 160.81,-70.23 161.57,-70.58 162.69,-70.74 163.84,-70.72 164.92,-70.78 165,-70.77 165,-72.89 165,-75 162.5,-75 160,-75 157.5,-75 155,-75 152.5,-75
S 165,-75 165.23,-75 165,-75.12 165,-76.66 165,-78.2 166.6,-78.32 167,-78.75 165.19,-78.91 165,-78.93 165,-80.81 165,-82.69 165.1,-82.71 166.6,-83.02 168.9,-83.34 169.4,-83.83 172.28,-84.04 172.48,-84.12 173.22,-84.41 175.99,-84.16 178.28,-84.47 180,-84.71 180,-87.36 180,-90 177.5,-90 175,-90 172.5,-90 170,-90 167.5,-90 165,-90 165,-87.5 165,-85 165,-82.5 165,-80 165,-77.5
S 165,-75 165,-72.89 165,-70.77 166.11,-70.76 167.31,-70.83 168.43,-70.97 169.46,-71.21 170.5,-71.4 171.21,-71.7 171.09,-72.09 170.56,-72.44 170.11,-72.89 169.76,-73.24 169.29,-73.66 167.98,-73.81 167.39,-74.17 166.09,-74.38 165.64,-74.77 165.23,-75
A -67.75,-53.85 -66.45,-54.45 -65.05,-54.7 -65.5,-55.2 -66.45,-55.25 -66.96,-54.9 -67.29,-55.3 -68.15,-55.61 -69.23,-55.5 -69.96,-55.2 -71.01,-55.05 -72.26,-54.5 -73.29,-53.96 -74.66,-52.84 -73.84,-53.05 -72.43,-53.72 -71.11,-54.07 -70.59,-53.62 -70.27,-52.93 -69.35,-52.52 -68.63,-52.64 -68.63,-52.64 -68.25,-53.1
A -60,-51.93 -60.7,-52.3 -61.2,-51.85 -60,-51.25 -60,-51.25
A -58.55,-51.1 -57.75,-51.55 -58.05,-51.9 -59.4,-52.2 -59.85,-51.85 -60,-51.93 -60,-51.25 -60,-51.25 -59.15,-51.5
E 70.28,-49.71 68.75,-49.77 68.72,-49.24 68.87,-48.83 68.94,-48.62 69.58,-48.94 70.53,-49.06 70.56,-49.26
U 145.4,-40.79 146.36,-41.14 146.91,-41 147.69,-40.81 148.29,-40.88 148.36,-42.06 148.02,-42.41 147.91,-43.21 147.56,-42.94 146.87,-43.63 146.66,-43.58 146.05,-43.55 145.43,-42.69 145.3,-42.03 144.72,-41.16 144.74,-40.7
U 171.13,-45 170.62,-45.91 169.83,-46.36 169.33,-46.64 168.41,-46.62 167.76,-46.29 166.68,-46.22 166.51,-45.85 167.05,-45.11 167.19,-45 169.16,-45
U 173.02,-40.92 173.25,-41.33 173.96,-40.93 174.25,-41.35 174.25,-41.77 173.88,-42.23 173.22,-42.97 172.71,-43.37 173.08,-43.85 172.31,-43.87 171.45,-44.24 171.19,-44.9 171.13,-45 169.16,-45 167.19,-45 168.3,-44.12 168.95,-43.94 169.67,-43.56 170.52,-43.03 171.13,-42.51 171.57,-41.77 171.95,-41.51 172.1,-40.96 172.8,-40.49
U 174.61,-36.16 175.34,-37.21 175.36,-36.53 175.81,-36.8 175.96,-37.56 176.76,-37.88 177.44,-37.96 178.01,-37.58 178.52,-37.7 178.27,-38.58 177.97,-39.17 177.21,-39.15 176.94,-39.45 177.03,-39.88 176.89,-40.07 176.51,-40.6 176.01,-41.29 175.24,-41.69 175.07,-41.43 174.65,-41.28 175.23,-40.46 174.9,-39.91 173.82,-39.51 173.85,-39.15 174.57,-38.8 174.74,-38.03 174.7,-37.38 174.29,-36.71 174.32,-36.53 173.84,-36.12 173.05,-35.24 172.64,-34.53 173.01,-34.45 173.55,-35.01 174.33,-35.27
U 165,-21.29 164.83,-21.15 164.17,-20.44 164.03,-20.11 164.46,-20.12 165,-20.45
U 167.12,-22.16 166.74,-22.4 166.19,-22.13 165.47,-21.68 165,-21.29 165,-20.45 165.02,-20.46 165.46,-20.8 165.78,-21.08 166.6,-21.7
U 178.37,-17.34 178.72,-17.63 178.55,-18.15 177.93,-18.29 177.38,-18.16 177.29,-17.72 177.67,-17.38 178.13,-17.5
U 179.36,-16.8 178.73,-17.01 178.6,-16.64 179.1,-16.43 179.41,-16.38 180,-16.07 180,-16.56
A -179.92,-16.5 -180,-16.56 -180,-16.07 -179.79,-16.02
U 167.84,-16.47 167.52,-16.6 167.18,-16.16 167.22,-15.89
U 167.12,-15 167.27,-15.74 167,-15.61 166.79,-15.67 166.65,-15.39 166.64,-15
U 167.11,-14.93 167.12,-15 166.64,-15 166.63,-14.63
E 45,-25.42 44.83,-25.35 44.04,-24.99 43.76,-24.46 43.7,-23.57 43.35,-22.78 43.25,-22.06 43.43,-21.34 43.89,-21.16 43.9,-20.83 44.37,-20.07 44.46,-19.44 44.23,-18.96 44.04,-18.33 43.96,-17.41 44.31,-16.85 44.45,-16.22 44.94,-16.18 45,-16.16 45,-18.47 45,-20.79 45,-23.1
E 50.35,-15 50.48,-15.23 50.38,-15.71 50.2,-16 49.86,-15.41 49.67,-15.71 49.86,-16.45 49.77,-16.88 49.5,-17.11 49.44,-17.95 49.04,-19.12 48.55,-20.5 47.93,-22.39 47.55,-23.78 47.1,-24.94 46.28,-25.18 45.41,-25.6 45,-25.42 45,-23.1 45,-20.79 45,-18.47 45,-16.16 45.5,-15.97 45.87,-15.79 46.31,-15.78 46.88,-15.21 47.16,-15 48.76,-15
E 50.06,-13.56 50.22,-14.76 50.35,-15 48.76,-15 47.16,-15 47.71,-14.59 48.01,-14.09 47.87,-13.66 48.29,-13.78 48.85,-13.09 48.86,-12.49 49.19,-12.04 49.54,-12.47 49.81,-12.9
U 120,-30 120,-31.98 120,-33.97 119.89,-33.98 119.3,-34.51 119.01,-34.46 118.51,-34.75 118.02,-35.06 117.3,-35.03 116.63,-35.03 115.56,-34.39 115.03,-34.2 115.05,-33.62 115.55,-33.49 115.71,-33.26 115.68,-32.9 115.8,-32.21 115.69,-31.61 115.16,-30.6 115,-30.03 115,-30 117.5,-30
U 120,-30 117.5,-30 115,-30 115.04,-29.46 114.64,-28.81 114.62,-28.52 114.17,-28.12 114.05,-27.33 113.48,-26.54 113.34,-26.12 113.78,-26.55 113.44,-25.62 113.94,-25.91 114.23,-26.3 114.22,-25.79 113.72,-25 113.63,-24.68 113.39,-24.38 113.5,-23.81 113.71,-23.56 113.84,-23.06 113.74,-22.48 114.15,-21.76 114.23,-22.52 114.65,-21.83 115.46,-21.5 115.95,-21.07 116.71,-20.7 117.17,-20.62 117.44,-20.75 118.23,-20.37 118.84,-20.26 118.99,-20.04 119.25,-19.95 119.81,-19.98 120,-19.92 120,-22.44 120,-24.96 120,-27.48
U 135,-30 135,-31.84 135,-33.67 134.61,-33.22 134.09,-32.85 134.27,-32.62 132.99,-32.01 132.29,-31.98 131.33,-31.5 129.54,-31.59 128.24,-31.95 127.1,-32.28 126.15,-32.22 125.09,-32.73 124.22,-32.96 124.03,-33.48 123.66,-33.89 122.81,-33.91 122.18,-34 121.3,-33.82 120.58,-33.93 120,-33.97 120,-31.98 120,-30 122.5,-30 125,-30 127.5,-30 130,-30 132.5,-30
U 135,-15 135,-17.5 135,-20 135,-22.5 135,-25 135,-27.5 135,-30 132.5,-30 130,-30 127.5,-30 125,-30 122.5,-30 120,-30 120,-27.48 120,-24.96 120,-22.44 120,-19.92 120.86,-19.68 121.4,-19.24 121.66,-18.71 122.24,-18.2 122.29,-17.8 122.31,-17.25 123.01,-16.41 123.43,-17.27 123.86,-17.07 123.5,-16.6 123.82,-16.11 124.26,-16.33 124.38,-15.57 124.93,-15.08 124.97,-15 127.48,-15 129.99,-15 132.49,-15
U 135,-15 132.49,-15 129.99,-15 127.48,-15 124.97,-15 125.17,-14.68 125.67,-14.51 125.69,-14.23 126.13,-14.35 126.14,-14.1 126.58,-13.95 127.07,-13.82 127.8,-14.28 128.36,-14.87 128.99,-14.88 129.62,-14.97 129.41,-14.42 129.89,-13.62 130.34,-13.36 130.18,-13.11 130.62,-12.54 131.22,-12.18 131.74,-12.3 132.58,-12.11 132.56,-11.6 131.82,-11.27 132.36,-11.13 133.02,-11.38 133.55,-11.79 134.39,-12.04 134.68,-11.94 135,-12.1
U 150,-30 150,-32.27 150,-34.55 150,-36.82 149.95,-37.11 150,-37.43 149.42,-37.77 148.3,-37.81 147.38,-38.22 146.92,-38.61 146.32,-39.04 145.49,-38.59 144.88,-38.42 145.03,-37.9 144.49,-38.09 143.61,-38.81 142.75,-38.54 142.18,-38.38 141.61,-38.31 140.64,-38.02 139.99,-37.4 139.81,-36.64 139.57,-36.14 139.08,-35.73 138.12,-35.61 138.45,-35.13 138.21,-34.38 137.72,-35.08 136.83,-35.26 137.35,-34.71 137.5,-34.13 137.89,-33.64 137.81,-32.9 137,-33.75 136.37,-34.09 135.99,-34.89 135.21,-34.48 135.24,-33.95 135,-33.67 135,-31.84 135,-30 137.5,-30 140,-30 142.5,-30 145,-30 147.5,-30
U 145.37,-15 145.27,-15.43 145.49,-16.29 145.64,-16.78 145.89,-16.91 146.16,-17.76 146.06,-18.28 146.39,-18.96 147.47,-19.48 148.18,-19.96 148.85,-20.39 148.72,-20.63 149.29,-21.26 149.68,-22.34 150,-22.17 150,-24.78 150,-27.39 150,-30 147.5,-30 145,-30 142.5,-30 140,-30 137.5,-30 135,-30 135,-27.5 135,-25 135,-22.5 135,-20 135,-17.5 135,-15 135.5,-15 136.3,-15.55 137.07,-15.87 137.58,-16.22 138.3,-16.81 138.59,-16.81 139.11,-17.06 139.26,-17.37 140.22,-17.71 140.88,-17.37 141.07,-16.83 141.27,-16.39 141.4,-15.84 141.7,-15.04 141.69,-15 143.53,-15
U 143.56,-13.76 143.92,-14.55 144.56,-14.17 144.89,-14.59 145.37,-14.98 145.37,-15 142.78,-15 140.19,-15 137.59,-15 135,-15 135,-12.1 135.3,-12.25 135.88,-11.96 136.26,-12.05 136.49,-11.86 136.95,-12.35 136.69,-12.89 136.31,-13.29 135.96,-13.32 136.08,-13.72 135.78,-14.22 135.43,-14.72 135.5,-15 135.5,-15 137.57,-15 139.63,-15 141.69,-15 141.56,-14.56 141.64,-14.27 141.52,-13.7 141.65,-12.94 141.84,-12.74 141.69,-12.41 141.93,-11.88 142.12,-11.33 142.14,-11.04 142.52,-10.67 142.8,-11.16 142.87,-11.78 143.12,-11.91 143.16,-12.33 143.52,-12.83 143.6,-13.4
U 150,-30 151.59,-30 153.18,-30 153.07,-30.35 153.09,-30.92 152.89,-31.64 152.45,-32.55 151.71,-33.04 151.34,-33.82 151.01,-34.31 150.71,-35.17 150.33,-35.67 150.08,-36.42 150,-36.82 150,-34.55 150,-32.27
U 150,-30 150,-27.39 150,-24.78 150,-22.17 150.08,-22.12 150.48,-22.56 150.73,-22.4 150.9,-23.46 151.61,-24.08 152.07,-24.46 152.86,-25.27 153.14,-26.07 153.16,-26.64 153.09,-27.26 153.57,-28.11 153.51,-29 153.34,-29.46 153.18,-30 151.59,-30
U 162.12,-10.48 162.4,-10.83 161.7,-10.82 161.32,-10.2 161.92,-10.45
U 120,-10.1 118.97,-9.56 119.9,-9.36 120,-9.42
U 120.72,-10.24 120.3,-10.26 120,-10.1 120,-9.42 120.43,-9.67 120.78,-9.97
U 160.85,-9.87 160.46,-9.9 159.85,-9.79 159.64,-9.64 159.7,-9.24 160.36,-9.4 160.69,-9.61
U 161.68,-9.6 161.53,-9.78 160.79,-8.92 160.58,-8.32 160.92,-8.32 161.28,-9.12
U 124.44,-10.14 123.58,-10.36 123.46,-10.24 123.55,-9.9 123.98,-9.29 124.97,-8.89 125.09,-8.66 125.95,-8.43 126.64,-8.4 126.96,-8.27 127.34,-8.4 126.97,-8.67 125.93,-9.11 125.09,-9.39
E 117.9,-8.1 118.26,-8.36 118.88,-8.28 119.13,-8.71 117.97,-8.91 117.28,-9.04 116.74,-9.03 117.08,-8.46 117.63,-8.45
E 120,-8.82 119.92,-8.81 119.92,-8.44 120,-8.42
E 122.9,-8.09 122.76,-8.65 121.25,-8.93 120,-8.82 120,-8.42 120.72,-8.24 121.34,-8.54 122.01,-8.46
E 159.88,-8.34 159.92,-8.54 159.13,-8.11 158.59,-7.75 158.21,-7.42 158.36,-7.32 158.82,-7.56 159.64,-8.02
E 157.54,-7.35 157.34,-7.4 156.9,-7.18 156.49,-6.77 156.54,-6.6 157.14,-7.02
E 108.62,-6.78 110.54,-6.88 110.76,-6.47 112.61,-6.95 112.98,-7.59 114.48,-7.78 115.71,-8.37 114.56,-8.75 113.46,-8.35 112.56,-8.38 111.52,-8.3 110.59,-8.12 109.43,-7.74 108.69,-7.64 108.28,-7.77 106.45,-7.35 106.28,-6.92 105.37,-6.85 106.05,-5.9 107.27,-5.95 108.07,-6.35 108.49,-6.42
E 134.72,-6.21 134.21,-6.9 134.11,-6.14 134.29,-5.78 134.5,-5.45 134.73,-5.74
E 155.88,-6.82 155.6,-6.92 155.17,-6.54 154.73,-5.9 154.51,-5.14 154.65,-5.04 154.76,-5.34 155.06,-5.57 155.55,-6.2 156.02,-6.54
E 150,-6.32 149.71,-6.32 148.89,-6.03 148.32,-5.75 148.4,-5.44 149.3,-5.58 149.85,-5.51 150,-5.03 150,-5.03
E 151.98,-5.48 151.46,-5.56 151.3,-5.84 150.75,-6.08 150.24,-6.32 150,-6.32 150,-5.03 150.14,-5 150.24,-5.53 150.81,-5.46 151.09,-5.11 151.65,-4.76 151.54,-4.17 152.14,-4.15 152.34,-4.31 152.32,-4.87
E 127.25,-3.46 126.87,-3.79 126.18,-3.61 125.99,-3.18 127,-3.13
E 130.47,-3.09 130.83,-3.86 129.99,-3.45 129.16,-3.36 128.59,-3.43 127.9,-3.39 128.14,-2.84 129.37,-2.8
E 153.14,-4.5 152.83,-4.77 152.64,-4.18 152.41,-3.79 151.95,-3.46 151.38,-3.04 150.66,-2.74 150.94,-2.5 151.48,-2.78 151.82,-3 152.24,-3.24 152.64,-3.66 153.02,-3.98
E 134.14,-1.15 134.42,-2.77 135,-3.1 135,-4.36 133.66,-3.54 133.37,-4.02 132.98,-4.11 132.76,-3.75 132.75,-3.31 131.99,-2.82 133.07,-2.46 133.78,-2.48 133.7,-2.21 132.23,-2.21 131.84,-1.62 130.94,-1.43 130.52,-0.94 131.87,-0.7 132.38,-0.37 133.99,-0.78
E 135,-3.1 135.46,-3.37 136.29,-2.31 137.44,-1.7 138.33,-1.7 139.18,-2.05 139.93,-2.41 141,-2.6 142.74,-3.29 144.58,-3.86 145.27,-4.37 145.83,-4.88 145.98,-5.47 147.65,-6.08 147.89,-6.61 146.97,-6.72 147.19,-7.39 148.08,-8.04 148.73,-9.1 149.31,-9.07 149.27,-9.51 150,-9.68 150,-9.71 149.74,-9.87 150,-9.98 150,-10.62 149.78,-10.39 148.92,-10.28 147.91,-10.13 147.14,-9.49 146.57,-8.94 146.05,-8.07 144.74,-7.63 143.9,-7.92 143.29,-8.25 143.41,-8.98 142.63,-9.33 142.07,-9.16 141.03,-9.12 140.14,-8.3 139.13,-8.1 138.88,-8.38 137.61,-8.41 138.04,-7.6 138.67,-7.32 138.41,-6.23 137.93,-5.39 135.99,-4.55 135.16,-4.46 135,-4.36
E 150,-9.68 150.04,-9.68 150,-9.71 150,-9.98 150.8,-10.29 150.69,-10.58 150.03,-10.65 150,-10.62
E 120,0 120,-2.81 120,-5.63 119.8,-5.67 119.37,-5.38 119.65,-4.46 119.5,-3.49 119.08,-3.49 118.77,-2.8 119.18,-2.15 119.32,-1.35 119.77,0
E 120,0 119.77,0 119.83,0.15 120,0.5
E 120.14,0 120.04,-0.52 120.94,-1.41 121.48,-0.96 123.34,-0.62 123.26,-1.08 122.82,-0.93 122.39,-1.52 121.51,-1.9 122.45,-3.19 122.27,-3.53 123.17,-4.68 123.16,-5.34 122.63,-5.63 122.24,-5.28 122.72,-4.46 121.74,-4.85 121.49,-4.57 121.62,-4.19 120.9,-3.6 120.97,-2.63 120.31,-2.93 120.39,-4.1 120.43,-5.53 120,-5.63 120,-2.81 120,0
E 125.24,1.42 124.44,0.43 123.69,0.24 122.72,0.43 121.06,0.38 120.18,0.24 120.14,0 120,0 120,0.5 120.04,0.57 120.89,1.31 121.67,1.01 122.93,0.88 124.08,0.92 125.07,1.64
E 128.03,0 127.97,-0.25 128.38,-0.78 128.1,-0.9 127.7,-0.27 127.63,0
E 128.69,1.13 128.64,0.26 128.12,0.36 128.03,0 127.63,0 127.4,1.01 127.6,1.81 127.93,2.17 128,1.63 128.59,1.54
E 105,-5.87 104.71,-5.87 103.87,-5.04 102.58,-4.22 102.16,-3.61 101.4,-2.8 100.9,-2.05 100.14,-0.65 99.46,0 101.62,0 103.79,0 103.44,-0.71 104.01,-1.06 104.37,-1.08 104.54,-1.78 104.89,-2.34 105,-2.35 105,-4.11
E 99.46,0 99.26,0.18 98.97,1.04 98.6,1.82 97.7,2.45 97.18,3.31 96.42,3.87 95.38,4.97 95.29,5.48 95.94,5.44 97.48,5.25 98.37,4.27 99.14,3.59 99.69,3.17 100.64,2.1 101.66,2.08 102.5,1.4 103.08,0.56 103.84,0.1 103.79,0 101.62,0
E 105.82,-5.85 105,-5.87 105,-4.11 105,-2.35 105.62,-2.43 106.11,-3.06 105.86,-4.31
E 117.48,0 117.52,-0.8 116.56,-1.49 116.53,-2.48 116.15,-4.01 116,-3.66 114.86,-4.11 114.47,-3.5 113.76,-3.44 113.26,-3.12 112.07,-3.48 111.7,-2.99 111.05,-3.05 110.22,-2.93 110.07,-1.59 109.57,-1.31 109.09,-0.46 109.02,0 111.84,0 114.66,0
E 117.88,1.83 119,0.9 117.81,0.78 117.48,0.1 117.48,0 114.66,0 111.84,0 109.02,0 108.95,0.42 109.07,1.34 109.66,2.01 110.4,1.66 111.17,1.85 111.37,2.7 111.8,2.89 113,3.1 113.71,3.89 114.2,4.53 114.6,4.9 115.45,5.45 116.22,6.14 116.73,6.92 117.13,6.93 117.64,6.42 117.69,5.99 118.35,5.71 119.18,5.41 119.11,5.02 118.44,4.97 118.62,4.48 117.88,4.14 117.31,3.23 118.05,2.29
E 126.38,8.41 126.48,7.75 126.54,7.19 126.2,6.27 125.83,7.29 125.36,6.79 125.68,6.05 125.4,5.58 124.22,6.16 123.94,6.89 124.24,7.36 123.61,7.83 123.3,7.42 122.83,7.46 122.09,6.9 121.92,7.19 122.31,8.03 122.94,8.32 123.49,8.69 123.84,8.24 124.6,8.51 124.76,8.96 125.47,8.99 125.41,9.76 126.22,9.29 126.31,8.78
E 81.22,6.2 80.35,5.97 79.87,6.76 79.7,8.2 80.15,9.82 80.84,9.27 81.3,8.56 81.79,7.52 81.64,6.48
A -60.94,10.11 -61.77,10 -61.95,10.09 -61.66,10.37 -61.68,10.76 -61.1,10.89 -60.9,10.86
E 123.98,10.28 123.62,9.95 123.31,9.32 123,9.02 122.38,9.71 122.59,9.98 122.84,10.26 122.95,10.88 123.5,10.94 123.34,10.27 124.08,11.23
E 118.5,9.32 117.17,8.37 117.66,9.07 118.39,9.68 118.99,10.38 119.51,11.37 119.69,10.55 119.03,10
E 121.88,11.89 122.48,11.58 123.12,11.58 123.1,11.17 122.64,10.74 122,10.44 121.97,10.91 122.04,11.42
E 125.5,12.16 125.78,11.05 125.01,11.31 125.03,10.98 125.28,10.36 124.8,10.13 124.76,10.84 124.46,10.89 124.3,11.5 124.89,11.42 124.88,11.79 124.27,12.56 125.23,12.54
E 121.53,13.07 121.26,12.21 120.83,12.7 120.32,13.47 121.18,13.43
E 120,15.18 119.92,15.41 119.88,16.36 120,16.27
E 121.54,15 121.73,14.33 122.26,14.22 122.7,14.34 123.95,13.78 123.86,13.24 124.18,13 124.08,12.54 123.3,13.03 122.93,13.55 122.67,13.19 122.03,13.78 121.13,13.64 120.63,13.86 120.68,14.27 120.99,14.53 120.69,14.76 120.56,14.4 120.07,14.97 120.06,15
E 121.32,18.5 121.94,18.22 122.25,18.48 122.34,18.22 122.17,17.81 122.52,17.09 122.25,16.26 121.66,15.93 121.51,15.12 121.54,15 120.06,15 120,15.18 120,16.27 120.29,16.03 120.39,17.6 120.72,18.51
A -65.59,18.23 -65.85,17.98 -66.6,17.98 -67.18,17.95 -67.24,18.37 -67.1,18.52 -66.28,18.51 -65.77,18.43
A -76.9,17.87 -77.21,17.7 -77.77,17.86 -78.34,18.23 -78.22,18.45 -77.8,18.52 -77.57,18.49 -76.9,18.4 -76.37,18.16 -76.2,17.89
A -72.58,19.87 -71.71,19.71 -71.59,19.88 -70.81,19.88 -70.21,19.62 -69.95,19.65 -69.77,19.29 -69.22,19.31 -69.25,19.02 -68.81,18.98 -68.32,18.61 -68.69,18.21 -69.16,18.42 -69.62,18.38 -69.95,18.43 -70.13,18.25 -70.52,18.18 -70.67,18.43 -71,18.28 -71.4,17.6 -71.66,17.76 -71.71,18.04 -72.37,18.21 -72.84,18.15 -73.45,18.22 -73.92,18.03 -74.46,18.34 -74.37,18.66 -73.45,18.53 -72.69,18.45 -72.33,18.67 -72.79,19.1 -72.78,19.48 -73.42,19.64 -73.19,19.92
E 110.34,18.68 109.48,18.2 108.66,18.51 108.63,19.37 109.12,19.82 110.21,20.1 110.79,20.08 111.01,19.7 110.57,19.26
A -155.54,19.08 -155.69,18.92 -155.94,19.06 -155.91,19.34 -156.07,19.7 -156.02,19.81 -155.85,19.98 -155.92,20.17 -155.86,20.27 -155.79,20.25 -155.4,20.08 -155.22,19.99 -155.06,19.86 -154.81,19.51 -154.83,19.45 -155.22,19.24
A -156.08,20.64 -156.41,20.57 -156.59,20.78 -156.7,20.86 -156.71,20.93 -156.61,21.01 -156.26,20.92 -156,20.76
A -156.76,21.18 -156.79,21.07 -157.33,21.1 -157.25,21.22
A -157.65,21.32 -157.71,21.26 -157.78,21.28 -158.13,21.31 -158.25,21.54 -158.29,21.58 -158.03,21.72 -157.94,21.65
A -159.35,21.98 -159.46,21.88 -159.8,22.07 -159.75,22.14 -159.6,22.24 -159.37,22.21
A -79.68,22.77 -79.28,22.4 -78.35,22.51 -77.99,22.28 -77.15,21.66 -76.52,21.21 -76.19,21.22 -75.6,21.02 -75.67,20.74 -75,20.7 -75,19.92 -75.63,19.87 -76.32,19.95 -77.76,19.86 -77.09,20.41 -77.49,20.67 -78.14,20.74 -78.48,21.03 -78.72,21.6 -79.28,21.56 -80.22,21.83 -80.52,22.04 -81.82,22.19 -82.17,22.39 -81.8,22.64 -82.78,22.69 -83.49,22.17 -83.91,22.15 -84.05,21.91 -84.55,21.8 -84.97,21.9 -84.45,22.2 -84.23,22.57 -83.78,22.79 -83.27,22.98 -82.51,23.08 -82.27,23.19 -81.4,23.12 -80.62,23.11
A -75,20.7 -74.93,20.69 -74.18,20.28 -74.3,20.05 -74.96,19.92 -75,19.92
A -77.53,23.76 -77.78,23.71 -78.03,24.29 -78.41,24.58 -78.19,25.21 -77.89,25.17 -77.54,24.34
E 121.18,22.79 120.75,21.97 120.22,22.81 120.11,23.56 120.69,24.54 121.5,25.3 121.95,25 121.78,24.39
A -77.82,26.58 -78.91,26.42 -78.98,26.79 -78.51,26.87 -77.85,26.84
A -77,26.59 -77.17,25.88 -77.36,26.01 -77.34,26.53 -77.79,26.93 -77.79,27.04
E 134.64,34.15 134.77,33.81 134.2,33.2 133.79,33.52 133.28,33.29 133.01,32.7 132.36,32.99 132.37,33.46 132.92,34.06 133.49,33.94 133.9,34.36
E 34.58,35.67 33.9,35.25 33.97,35.06 34,34.98 32.98,34.57 32.49,34.7 32.26,35.1 32.73,35.14 32.8,35.15 32.95,35.39 33.67,35.37
E 23.7,35.71 24.25,35.37 25.03,35.42 25.77,35.35 25.75,35.18 26.29,35.3 26.16,35 24.72,34.92 24.74,35.08 23.51,35.28
E 15,38.17 15,36.67 14.34,37 13.83,37.1 12.43,37.61 12.57,38.13 13.74,38.03 14.76,38.14
E 15,38.17 15.52,38.23 15.16,37.44 15.31,37.13 15.1,36.62 15,36.67
E 9.21,41.21 9.81,40.5 9.67,39.18 9.21,39.24 8.81,38.91 8.43,39.17 8.39,40.38 8.16,40.95 8.71,40.9
E 135,34.59 133.34,34.38 132.16,33.9 130.99,33.89 132,33.15 131.33,31.45 130.69,31.03 130.2,31.42 130.45,32.32 129.81,32.61 129.41,33.3 130.35,33.6 130.88,34.23 131.88,34.75 132.62,35.43 134.61,35.73 135,35.66
E 140.98,37.14 140.6,36.34 140.77,35.84 140.25,35.14 138.98,34.67 137.22,34.61 135.79,33.46 135.12,33.85 135.08,34.6 135,34.59 135,35.66 135.68,35.53 136.72,37.3 137.39,36.83 138.86,37.83 139.43,38.22 140.05,39.44 139.88,40.56 140.31,41.2 141.37,41.38 141.91,39.99 141.88,39.18 140.96,38.17
E 9.56,42.15 9.23,41.38 8.78,41.58 8.54,42.26 8.75,42.63 9.39,43.01
E 143.91,44.17 144.61,43.96 145.32,44.38 145.54,43.26 144.06,42.99 143.18,42 141.61,42.68 141.07,41.58 139.96,41.57 139.82,42.56 140.31,43.33 141.38,43.39 141.67,44.77 141.76,45 142.59,45 143.14,44.51
E 141.76,45 141.97,45.55 142.59,45
A -63.66,46.55 -62.94,46.42 -62.01,46.44 -62.5,46.03 -62.87,45.97 -64.14,46.39 -64.39,46.73 -64.01,47.04
A -61.81,49.11 -62.29,49.09 -63.59,49.4 -64.52,49.87 -64.17,49.96 -62.86,49.71 -61.84,49.29
A -123.51,48.51 -124.01,48.37 -125.66,48.83 -125.95,49.18 -126.85,49.53 -127.03,49.81 -128.06,49.99 -128.44,50.54 -128.36,50.77 -127.31,50.55 -126.7,50.4 -125.76,50.3 -125.42,49.95 -124.92,49.48 -123.92,49.06
A -56.13,50.69 -56.8,49.81 -56.14,50.15 -55.47,49.94 -55.82,49.59 -54.94,49.31 -54.47,49.56 -53.48,49.25 -53.79,48.52 -53.09,48.69 -52.96,48.16 -52.65,47.54 -53.07,46.66 -53.52,46.62 -54.18,46.81 -53.96,47.63 -54.24,47.75 -55.4,46.88 -56,46.92 -55.29,47.39 -56.25,47.63 -57.33,47.57 -59.27,47.6 -59.42,47.9 -58.8,48.25 -59.23,48.52 -58.39,49.13 -57.36,50.72 -56.74,51.29 -55.87,51.63 -55.41,51.59 -55.6,51.32
A -132.71,54.04 -132.71,54.04 -132.71,54.04 -132.71,54.04 -131.75,54.12 -132.05,52.98 -131.18,52.18 -131.58,52.18 -132.18,52.64 -132.55,53.1 -133.05,53.41 -133.24,53.85 -133.18,54.17
E 143.65,50.75 144.65,48.98 143.17,49.31 142.56,47.86 143.53,46.84 143.51,46.14 142.75,46.74 142.09,45.97 141.91,46.81 142.02,47.78 141.9,48.86 142.14,49.62 142.18,50.95 141.59,51.94 141.68,53.3 142.61,53.76 142.21,54.23 142.65,54.37 142.91,53.7 143.26,52.74 143.24,51.76
E -6.79,52.26 -8.56,51.67 -9.98,51.82 -9.17,52.86 -9.69,53.88 -8.33,54.66 -7.57,55.13 -6.73,55.17 -5.66,54.55 -6.2,53.87 -6.03,53.15
E 12.69,55.61 12.09,54.8 11.04,55.36 10.9,55.78 12.37,56.11
A -153.01,57.12 -154.01,56.73 -154.52,56.99 -154.67,57.46 -153.76,57.82 -153.23,57.97 -152.56,57.9 -152.14,57.59
E -3.01,58.63 -4.07,57.55 -3.06,57.69 -1.96,57.68 -2.22,56.87 -3.12,55.97 -2.09,55.91 -1.11,54.62 -0.43,54.46 0,53.67 0,50.77 -0.79,50.77 -2.49,50.5 -2.96,50.7 -3.62,50.23 -4.54,50.34 -5.25,49.96 -5.78,50.16 -4.31,51.21 -3.41,51.43 -4.98,51.59 -5.27,51.99 -4.22,52.3 -4.77,52.84 -4.58,53.5 -3.09,53.4 -2.95,53.98 -3.63,54.62 -4.84,54.79 -5.08,55.06 -4.72,55.51 -5.05,55.78 -5.59,55.31 -5.64,56.28 -6.15,56.79 -5.79,57.82 -5.01,58.63 -4.21,58.55
E 0,53.67 0.18,53.33 0.47,52.93 1.68,52.74 1.56,52.1 1.05,51.81 1.45,51.29 0.55,50.77 0,50.77
A -165.6,60 -165.58,59.91 -166.19,59.75 -166.85,59.94 -166.98,60
A -165.6,60 -166.98,60 -167.46,60.21 -166.47,60.38 -165.67,60.29
A -79.27,62.16 -79.66,61.63 -80.1,61.72 -80.36,62.02 -80.32,62.09 -79.93,62.39 -79.52,62.36
A -81.9,62.71 -83.07,62.16 -83.77,62.18 -83.99,62.45 -83.25,62.91 -81.88,62.9
A -171.73,63.78 -171.11,63.59 -170.49,63.69 -169.68,63.43 -168.69,63.3 -168.77,63.19 -169.53,62.98 -170.29,63.19 -170.67,63.38 -171.55,63.32 -171.79,63.41
A -85.16,65.66 -84.98,65.22 -84.46,65.37 -83.88,65.11 -82.79,64.77 -81.64,64.46 -81.55,63.98 -80.82,64.06 -80.1,63.73 -80.99,63.41 -82.55,63.65 -83.11,64.1 -84.1,63.57 -85.52,63.05 -85.87,63.64 -87.22,63.54 -86.35,64.04 -86.22,64.82 -85.88,65.74
E -15,66.48 -15,64.34 -17.79,63.68 -18.66,63.5 -19.97,63.64 -22.76,63.96 -21.78,64.4 -23.96,64.89 -22.18,65.08 -22.23,65.38 -24.33,65.61 -23.65,66.26 -22.13,66.41 -20.58,65.73 -19.06,66.28 -17.8,65.99 -16.17,66.53
E -15,66.48 -14.51,66.46 -14.74,65.81 -13.61,65.13 -14.91,64.36 -15,64.34
A -75.87,67.15 -76.99,67.1 -77.24,67.59 -76.81,68.15 -75.9,68.29 -75.11,68.01 -75.1,67.58 -75.22,67.44
A -175.01,66.58 -174.34,66.34 -174.57,67.06 -171.86,66.91 -169.9,65.98 -170.89,65.54 -172.53,65.44 -172.56,64.46 -172.96,64.25 -173.89,64.28 -174.65,64.63 -175.98,64.92 -176.21,65.36 -177.22,65.52 -178.36,65.39 -178.9,65.74 -178.69,66.11 -179.88,65.87 -179.43,65.4 -180,64.98 -180,66.97 -180,68.96 -177.55,68.2 -174.93,67.21
A -95.65,69.11 -96.27,68.76 -97.62,69.06 -98.43,68.95 -99.8,69.4 -98.92,69.71 -98.22,70.14 -97.16,69.86 -96.56,69.68 -96.26,69.49
E 180,70.83 178.9,70.78 178.73,71.1 180,71.52
A -178.69,70.89 -180,70.83 -180,71.52 -179.87,71.56 -179.02,71.56 -177.58,71.27 -177.66,71.13
A -165,60.39 -165.35,60.51 -165.35,61.07 -166.12,61.5 -165.73,62.08 -165,62.58 -165,64.45 -166.43,64.69 -166.84,65.09 -168.11,65.67 -166.71,66.09 -165,66.46 -165,67.87 -165.39,68.04 -166.76,68.36 -166.2,68.88 -165,68.91 -165,66.07 -165,63.23
A -150,60 -150,59.6 -150.61,59.37 -151.72,59.16 -151.86,59.75 -151.74,60 -152.7,60 -154.02,59.35 -153.29,58.86 -154.23,58.15 -155.31,57.73 -156.31,57.42 -156.56,56.98 -158.12,56.46 -158.43,55.99 -159.6,55.57 -160.29,55.64 -161.22,55.36 -162.24,55.02 -163.07,54.69 -164.79,54.4 -164.94,54.57 -163.85,55.04 -162.87,55.35 -161.8,55.9 -160.56,56.01 -160.07,56.42 -158.68,57.02 -158.46,57.22 -157.72,57.57 -157.55,58.33 -157.04,58.92 -158.19,58.62 -158.52,58.79 -159.06,58.42 -159.71,58.93 -159.98,58.57 -160.36,59.07 -161.35,58.67 -161.97,58.67 -162.05,59.27 -161.87,59.63 -162.52,59.99 -163.82,59.8 -164.18,60 -161.35,60 -158.51,60 -155.67,60 -152.84,60
A -150,60 -151.74,60 -151.41,60.73 -150.35,61.03 -150.62,61.28 -151.9,60.73 -152.58,60.06 -152.7,60 -155.57,60 -158.44,60 -161.31,60 -164.18,60 -164.66,60.27 -165,60.39 -165,62.58 -164.92,62.63 -164.56,63.15 -163.75,63.22 -163.07,63.06 -162.26,63.54 -161.53,63.46 -160.77,63.77 -160.96,64.22 -161.52,64.4 -160.78,64.79 -161.39,64.78 -162.45,64.56 -162.76,64.34 -163.55,64.56 -164.96,64.45 -165,64.45 -165,66.46 -164.47,66.58 -163.65,66.58 -163.79,66.08 -161.68,66.12 -162.49,66.74 -163.72,67.12 -164.43,67.62 -165,67.87 -165,68.91 -164.43,68.92 -163.17,69.37 -162.93,69.86 -161.91,70.33 -160.93,70.45 -159.04,70.89 -158.12,70.82 -156.58,71.36 -155.07,71.15 -154.34,70.7 -153.9,70.89 -152.21,70.83 -152.27,70.6 -150.74,70.43 -150,70.5 -150,67.88 -150,65.25 -150,62.63
A -135,60 -135,58.19 -135.04,58.19 -136.63,58.21 -137.8,58.5 -139.87,59.54 -140.83,59.73 -142.16,60 -143.95,60 -143.96,60 -143.96,60 -145.99,60 -148.02,60 -148.02,59.98 -148.57,59.91 -149.73,59.71 -150,59.6 -150,60 -147.5,60 -145,60 -142.5,60 -140,60 -137.5,60
A -135,60 -137.39,60 -139.77,60 -142.16,60 -142.57,60.08 -143.95,60 -143.96,60 -145.93,60.46 -147.11,60.88 -148.22,60.67 -148.02,60 -150,60 -150,62.63 -150,65.25 -150,67.88 -150,70.5 -149.72,70.53 -147.61,70.21 -145.69,70.12 -144.92,69.99 -143.59,70.15 -142.07,69.85 -140.99,69.71 -139.12,69.47 -137.55,68.99 -136.5,68.9 -135.63,69.32 -135,69.48 -135,67.11 -135,64.74 -135,62.37
A -120,45 -120,42.35 -120,39.7 -120,37.06 -120,34.41 -120.37,34.45 -120.62,34.61 -120.74,35.16 -121.71,36.16 -122.55,37.55 -122.51,37.78 -122.95,38.11 -123.73,38.95 -123.87,39.77 -124.4,40.31 -124.18,41.14 -124.21,42 -124.53,42.77 -124.14,43.71 -123.97,45 -121.98,45
A -120,60 -120,57.5 -120,55 -120,52.5 -120,50 -120,47.5 -120,45 -121.98,45 -123.97,45 -123.9,45.52 -124.08,46.86 -124.4,47.72 -124.69,48.18 -124.57,48.38 -123.12,48.04 -122.59,47.1 -122.34,47.36 -122.5,48.18 -122.84,49 -122.97,49 -124.91,49.98 -125.62,50.42 -127.44,50.83 -127.99,51.72 -127.85,52.33 -129.13,52.76 -129.31,53.56 -130.51,54.29 -130.54,54.8 -131.09,55.18 -131.97,55.5 -132.25,56.37 -133.54,57.18 -134.08,58.12 -135,58.19 -135,60 -132.5,60 -130,60 -127.5,60 -125,60 -122.5,60
A -120,60 -122.5,60 -125,60 -127.5,60 -130,60 -132.5,60 -135,60 -135,62.37 -135,64.74 -135,67.11 -135,69.48 -134.41,69.63 -132.93,69.51 -131.43,69.94 -129.79,70.19 -129.11,69.78 -128.36,70.01 -128.14,70.48 -127.45,70.38 -125.76,69.48 -124.42,70.16 -124.29,69.4 -123.06,69.56 -122.68,69.86 -121.47,69.8 -120,69.39 -120,67.05 -120,64.7 -120,62.35
A -105,30 -105,27.33 -105,24.66 -105,21.99 -105,19.33 -105.49,19.95 -105.73,20.43 -105.4,20.53 -105.5,20.82 -105.27,21.08 -105.27,21.42 -105.6,21.87 -105.69,22.27 -106.03,22.77 -106.91,23.77 -107.92,24.55 -108.4,25.17 -109.26,25.58 -109.44,25.82 -109.29,26.44 -109.8,26.68 -110.39,27.16 -110.64,27.86 -111.18,27.94 -111.76,28.47 -112.23,28.95 -112.27,29.27 -112.79,30 -114.54,30 -114.33,29.75 -113.59,29.06 -113.42,28.83 -113.27,28.75 -113.14,28.41 -112.96,28.43 -112.76,27.78 -112.46,27.53 -112.24,27.17 -111.62,26.66 -111.28,25.73 -110.99,25.29 -110.71,24.83 -110.66,24.3 -110.17,24.27 -109.77,23.81 -109.41,23.36 -109.43,23.19 -109.85,22.82 -110.03,22.82 -110.29,23.43 -110.95,24 -111.67,24.48 -112.18,24.74 -112.15,25.47 -112.3,26.01 -112.78,26.32 -113.46,26.77 -113.6,26.64 -113.85,26.9 -114.47,27.14 -115.06,27.72 -114.98,27.8 -114.57,27.74 -114.2,28.12 -114.16,28.57 -114.93,29.28 -115.52,29.56 -115.78,30 -113.09,30 -110.39,30 -107.7,30
A -105,45 -105,42.5 -105,40 -105,37.5 -105,35 -105,32.5 -105,30 -107.6,30 -110.2,30 -112.79,30 -112.81,30.02 -113.16,30.79 -113.15,31.17 -113.87,31.57 -114.21,31.52 -114.78,31.8 -114.94,31.39 -114.77,30.91 -114.67,30.16 -114.54,30 -115.78,30 -115.89,30.18 -116.26,30.84 -116.72,31.64 -117.13,32.54 -117.3,33.05 -117.94,33.62 -118.41,33.74 -118.52,34.03 -119.08,34.08 -119.44,34.35 -120,34.41 -120,37.06 -120,39.7 -120,42.35 -120,45 -117.5,45 -115,45 -112.5,45 -110,45 -107.5,45
A -105,60 -105,57.5 -105,55 -105,52.5 -105,50 -105,47.5 -105,45 -107.5,45 -110,45 -112.5,45 -115,45 -117.5,45 -120,45 -120,47.5 -120,50 -120,52.5 -120,55 -120,57.5 -120,60 -117.5,60 -115,60 -112.5,60 -110,60 -107.5,60
A -105,60 -107.5,60 -110,60 -112.5,60 -115,60 -117.5,60 -120,60 -120,62.35 -120,64.7 -120,67.05 -120,69.39 -119.94,69.38 -117.6,69.01 -116.23,68.84 -115.25,68.91 -113.9,68.4 -115.3,67.9 -113.5,67.69 -110.8,67.81 -109.95,67.98 -108.88,67.38 -107.79,67.89 -108.81,68.31 -108.17,68.65 -106.95,68.7 -106.15,68.8 -105.34,68.56 -105,68.38 -105,65.58 -105,62.79
A -90,15 -90,13.66 -90.1,13.74 -90.61,13.91 -91.23,13.93 -91.69,14.13 -92.23,14.54 -92.71,15
A -90,30 -90,29.2 -90.15,29.12 -90.88,29.15 -91.63,29.68 -92.5,29.55 -93.23,29.78 -93.85,29.71 -94.69,29.48 -95.6,28.74 -96.59,28.31 -97.14,27.83 -97.37,27.38 -97.38,26.69 -97.33,26.21 -97.14,25.87 -97.14,25.87 -97.14,25.87 -97.53,24.99 -97.7,24.27 -97.78,22.93 -97.87,22.44 -97.7,21.9 -97.39,21.41 -97.19,20.64 -96.53,19.89 -96.29,19.32 -95.9,18.83 -94.84,18.56 -94.43,18.14 -93.55,18.42 -92.79,18.52 -92.04,18.7 -91.41,18.88 -90.77,19.28 -90.53,19.87 -90.45,20.71 -90.28,21 -90,21.11 -90,19.07 -90,17.04 -90,15 -92.71,15 -93.36,15.62 -93.88,15.94 -94.69,16.2 -95.25,16.13 -96.05,15.75 -96.56,15.65 -97.26,15.92 -98.01,16.11 -98.95,16.57 -99.7,16.71 -100.83,17.17 -101.67,17.65 -101.92,17.92 -102.48,17.98 -103.5,18.29 -103.92,18.75 -104.99,19.32 -105,19.33 -105,21.99 -105,24.66 -105,27.33 -105,30 -102.5,30 -100,30 -97.5,30 -95,30 -92.5,30
A -90,45 -90,42.5 -90,40 -90,37.5 -90,35 -90,32.5 -90,30 -92.5,30 -95,30 -97.5,30 -100,30 -102.5,30 -105,30 -105,32.5 -105,35 -105,37.5 -105,40 -105,42.5 -105,45 -102.5,45 -100,45 -97.5,45 -95,45 -92.5,45
A -94.63,60 -94.68,58.95 -93.22,58.78 -92.76,57.85 -92.3,57.09 -90.9,57.28 -90,57.08 -90,54.66 -90,52.25 -90,49.83 -90,47.42 -90,45 -92.5,45 -95,45 -97.5,45 -100,45 -102.5,45 -105,45 -105,47.5 -105,50 -105,52.5 -105,55 -105,57.5 -105,60 -102.41,60 -99.82,60 -97.23,60
A -90.55,69.5 -90.55,68.48 -90,68.8 -90,66.39 -90,63.99 -90.7,63.61 -90.77,62.96 -91.93,62.84 -93.16,62.02 -94.24,60.9 -94.63,60.11 -94.63,60 -97.23,60 -99.82,60 -102.41,60 -105,60 -105,62.79 -105,65.58 -105,68.38 -104.34,68.02 -103.22,68.1 -101.45,67.65 -99.9,67.81 -98.44,67.78 -98.56,68.4 -97.67,68.58 -96.12,68.24 -96.13,67.29 -95.49,68.09 -94.68,68.06 -94.23,69.07 -95.3,69.69 -96.47,70.09 -96.39,71.19 -95.21,71.92 -93.89,71.76 -92.88,71.32 -91.52,70.19 -92.41,69.7
A -75,-45 -75,-47.39 -75,-49.77 -75,-52.16 -75.26,-51.63 -75,-51.09 -75,-51.01 -75.48,-50.38 -75.61,-48.67 -75.18,-47.71 -75,-47.58 -75,-46.77 -75.64,-46.65 -75,-46.05 -75,-45
A -75,-15 -75,-17.5 -75,-20 -75,-22.5 -75,-25 -75,-27.5 -75,-30 -75,-30 -75,-27.08 -75,-24.16 -75,-21.25 -75,-18.33 -75,-15.41 -75.24,-15.27 -75.57,-15
A -75,0 -75,-2.5 -75,-5 -75,-7.5 -75,-10 -75,-12.5 -75,-15 -75.57,-15 -76.01,-14.65 -76.42,-13.82 -76.26,-13.53 -77.11,-12.22 -78.09,-10.38 -79.04,-8.39 -79.45,-7.93 -79.76,-7.19 -80.54,-6.54 -81.25,-6.14 -80.93,-5.69 -81.41,-4.74 -81.1,-4.04 -80.3,-3.4 -79.77,-2.66 -79.99,-2.22 -80.37,-2.69 -80.97,-2.25 -80.76,-1.97 -80.93,-1.06 -80.58,-0.91 -80.4,-0.28 -80.23,0 -77.62,0
A -90,15 -87.72,15 -85.43,15 -83.15,15 -83.15,15 -83.23,14.9 -83.28,14.68 -83.18,14.31 -83.41,13.97 -83.52,13.57 -83.55,13.13 -83.5,12.87 -83.47,12.42 -83.63,12.32 -83.72,11.89 -83.65,11.63 -83.86,11.37 -83.81,11.1 -83.66,10.94 -83.4,10.4 -83.02,9.99 -82.55,9.57 -82.19,9.21 -82.21,9 -81.81,8.95 -81.71,9.03 -81.44,8.79 -80.95,8.86 -80.52,9.11 -79.91,9.31 -79.57,9.61 -79.02,9.55 -79.06,9.45 -78.5,9.42 -78.06,9.25 -77.73,8.95 -77.35,8.67 -76.84,8.64 -76.09,9.34 -75.67,9.44 -75.66,9.77 -75.48,10.62 -75,11.01 -75,8.26 -75,5.5 -75,2.75 -75,0 -77.62,0 -80.23,0 -80.02,0.36 -80.09,0.77 -79.54,0.98 -78.86,1.38 -78.99,1.69 -78.62,1.77 -78.66,2.27 -78.43,2.63 -77.93,2.7 -77.51,3.33 -77.13,3.85 -77.5,4.09 -77.31,4.67 -77.53,5.58 -77.32,5.85 -77.48,6.69 -77.88,7.22 -78.21,7.51 -78.43,8.05 -78.18,8.32 -78.44,8.39 -78.62,8.72 -79.12,9 -79.56,8.93 -79.76,8.58 -80.16,8.33 -80.38,8.3 -80.48,8.09 -80,7.55 -80.28,7.42 -80.42,7.27 -80.89,7.22 -81.06,7.82 -81.19,7.65 -81.52,7.71 -81.72,8.11 -82.13,8.18 -82.39,8.29 -82.82,8.29 -82.85,8.07 -82.97,8.23 -83.51,8.45 -83.71,8.66 -83.6,8.83 -83.63,9.05 -83.91,9.29 -84.3,9.49 -84.65,9.62 -84.71,9.91 -84.98,10.09 -84.91,9.8 -85.11,9.56 -85.34,9.83 -85.66,9.93 -85.8,10.13 -85.79,10.44 -85.66,10.75 -85.94,10.9 -85.71,11.09 -86.06,11.4 -86.53,11.81 -86.75,12.14 -87.17,12.46 -87.67,12.91 -87.56,13.06 -87.39,12.91 -87.32,12.98 -87.49,13.3 -87.79,13.38 -87.9,13.15 -88.48,13.16 -88.84,13.26 -89.26,13.46 -89.81,13.52 -90,13.66
A -90,15 -90,17.5 -90,20 -90,22.5 -90,25 -90,27.5 -90,30 -87.1,30 -84.2,30 -81.3,30 -80.98,29.18 -80.54,28.47 -80.53,28.04 -80.06,26.88 -80.09,26.21 -80.13,25.82 -80.38,25.21 -80.68,25.08 -81.17,25.2 -81.33,25.64 -81.71,25.87 -82.24,26.73 -82.71,27.5 -82.86,27.89 -82.65,28.55 -82.93,29.1 -83.71,29.94 -83.87,30 -84.3,30 -85.11,29.64 -85.29,29.69 -85.61,30 -87.55,30 -89.49,30 -89.41,29.89 -89.43,29.49 -89.22,29.29 -89.41,29.16 -89.78,29.31 -90,29.2 -90,26.5 -90,23.8 -90,21.11 -89.6,21.26 -88.54,21.49 -87.66,21.46 -87.05,21.54 -86.81,21.33 -86.85,20.85 -87.38,20.26 -87.62,19.65 -87.44,19.47 -87.59,19.04 -87.84,18.26 -88.09,18.52 -88.3,18.5 -88.3,18.35 -88.11,18.35 -88.12,18.08 -88.29,17.64 -88.2,17.49 -88.3,17.13 -88.24,17.04 -88.36,16.53 -88.55,16.27 -88.73,16.23 -88.93,15.89 -88.6,15.71 -88.52,15.86 -88.22,15.73 -88.12,15.69 -87.9,15.86 -87.62,15.88 -87.52,15.8 -87.37,15.85 -86.9,15.76 -86.44,15.78 -86.12,15.89 -86,16.01 -85.68,15.95 -85.44,15.89 -85.18,15.91 -84.98,16 -84.53,15.86 -84.37,15.84 -84.06,15.65 -83.77,15.42 -83.41,15.27 -83.15,15 -85.43,15 -87.72,15
A -90,30 -90,32.5 -90,35 -90,37.5 -90,40 -90,42.5 -90,45 -87.5,45 -85,45 -82.5,45 -80,45 -77.5,45 -75,45 -75,42.1 -75,39.2 -75.2,39.25 -75.53,39.5 -75.32,38.96 -75.08,38.78 -75.06,38.4 -75.38,38.02 -75.94,37.22 -76.03,37.26 -75.72,37.94 -76.23,38.32 -76.35,39.15 -76.54,38.72 -76.33,38.08 -76.96,38.23 -76.3,37.92 -76.26,36.97 -75.97,36.9 -75.87,36.55 -75.73,35.55 -76.36,34.81 -77.4,34.51 -78.05,33.93 -78.55,33.86 -79.06,33.49 -79.2,33.16 -80.3,32.51 -80.86,32.03 -81.34,31.44 -81.49,30.73 -81.31,30.04 -81.3,30 -83.87,30 -84.1,30.09 -84.3,30 -85.61,30 -85.77,30.15 -86.4,30.4 -87.53,30.27 -88.42,30.38 -89.18,30.32 -89.6,30.18 -89.49,30
A -90,45 -90,47.5 -90,50 -90,52.5 -90,55 -90,57.5 -90,60 -90,60 -90,57.08 -89.04,56.85 -88.04,56.47 -87.32,56 -86.07,55.72 -85.01,55.3 -83.36,55.24 -82.27,55.15 -82.44,54.28 -82.12,53.28 -81.4,52.16 -79.91,51.21 -79.14,51.53 -78.6,52.56 -79.12,54.14 -79.83,54.67 -78.23,55.14 -77.1,55.84 -76.54,56.53 -76.62,57.2 -77.3,58.05 -78.52,58.8 -77.34,59.85 -77.41,60 -75,60 -75,57.5 -75,55 -75,52.5 -75,50 -75,47.5 -75,45 -77.5,45 -80,45 -82.5,45 -85,45 -87.5,45
A -90,60 -90,62.93 -90,65.87 -90,68.8 -89.22,69.26 -88.02,68.62 -88.32,67.87 -87.35,67.2 -86.31,67.92 -85.58,68.78 -85.52,69.88 -84.1,69.81 -82.62,69.66 -81.28,69.16 -81.22,68.67 -81.96,68.13 -81.26,67.6 -81.39,67.11 -83.34,66.41 -84.74,66.26 -85.77,66.56 -86.07,66.06 -87.03,65.21 -87.32,64.78 -88.48,64.1 -89.91,64.03 -90,63.99 -90,61.99 -90,60 -87.48,60 -84.96,60 -82.44,60 -79.93,60 -77.41,60 -77.77,60.76 -78.11,62.32 -77.41,62.55 -75.7,62.28 -75,62.21 -75,60 -77.5,60 -80,60 -82.5,60 -85,60 -87.5,60
A -65.55,-45 -65.57,-45.04 -66.51,-45.04 -67.29,-45.55 -67.58,-46.3 -66.6,-47.03 -65.64,-47.24 -65.99,-48.13 -67.17,-48.7 -67.82,-49.87 -68.73,-50.26 -69.14,-50.73 -68.82,-51.77 -68.15,-52.35 -68.57,-52.3 -69.46,-52.29 -69.94,-52.54 -70.85,-52.9 -71.01,-53.83 -71.43,-53.86 -72.56,-53.53 -73.7,-52.84 -74.95,-52.26 -75,-52.16 -75,-51.09 -74.98,-51.04 -75,-51.01 -75,-49.3 -75,-47.58 -74.13,-46.94 -75,-46.77 -75,-46.05 -74.69,-45.76 -74.54,-45 -71.54,-45 -68.54,-45
A -60,-30 -60,-32.93 -60,-35.87 -60,-38.8 -61.24,-38.93 -62.34,-38.83 -62.13,-39.42 -62.33,-40.17 -62.15,-40.68 -62.75,-41.03 -63.77,-41.17 -64.73,-40.8 -65.12,-41.06 -64.98,-42.06 -64.3,-42.36 -63.76,-42.04 -63.46,-42.56 -64.38,-42.87 -65.18,-43.5 -65.33,-44.5 -65.55,-45 -68.54,-45 -71.54,-45 -74.54,-45 -74.35,-44.1 -73.24,-44.45 -72.72,-42.38 -73.39,-42.12 -73.7,-43.37 -74.33,-43.22 -74.02,-41.79 -73.68,-39.94 -73.22,-39.26 -73.51,-38.28 -73.59,-37.16 -73.17,-37.12 -72.55,-35.51 -71.86,-33.91 -71.44,-32.42 -71.67,-30.92 -71.37,-30.1 -71.38,-30 -68.53,-30 -65.69,-30 -62.84,-30
A -75,-15 -72.5,-15 -70,-15 -67.5,-15 -65,-15 -62.5,-15 -60,-15 -60,-17.5 -60,-20 -60,-22.5 -60,-25 -60,-27.5 -60,-30 -62.84,-30 -65.69,-30 -68.53,-30 -71.38,-30 -71.49,-28.86 -70.91,-27.64 -70.72,-25.71 -70.4,-23.63 -70.09,-21.39 -70.16,-19.76 -70.37,-18.35 -71.38,-17.77 -71.46,-17.36 -73.44,-16.36 -75,-15.41
A -75,-15 -75,-12.5 -75,-10 -75,-7.5 -75,-5 -75,-2.5 -75,0 -72.5,0 -70,0 -67.5,0 -65,0 -62.5,0 -60,0 -60,-2.5 -60,-5 -60,-7.5 -60,-10 -60,-12.5 -60,-15 -62.5,-15 -65,-15 -67.5,-15 -70,-15 -72.5,-15
A -75,0 -75,2.5 -75,5 -75,7.5 -75,10 -75,12.5 -75,15 -75,15 -75,13 -75,11.01 -74.91,11.08 -74.28,11.1 -74.2,11.31 -73.41,11.23 -72.63,11.73 -72.24,11.96 -71.75,12.44 -71.4,12.38 -71.14,12.11 -71.33,11.78 -71.36,11.54 -71.95,11.42 -71.62,10.97 -71.63,10.45 -72.07,9.87 -71.7,9.07 -71.26,9.14 -71.04,9.86 -71.35,10.21 -71.4,10.97 -70.16,11.38 -70.29,11.85 -69.94,12.16 -69.58,11.46 -68.88,11.44 -68.23,10.89 -68.19,10.55 -67.3,10.55 -66.23,10.65 -65.66,10.2 -64.89,10.08 -64.33,10.39 -64.32,10.64 -63.08,10.7 -61.88,10.72 -62.73,10.42 -62.39,9.95 -61.59,9.87 -60.83,9.38 -60.67,8.58 -60.15,8.6 -60,8.51 -60,5.68 -60,2.84 -60,0 -62.5,0 -65,0 -67.5,0 -70,0 -72.5,0
A -75,30 -75,32.5 -75,35 -75,37.5 -75,40 -75,42.5 -75,45 -72.41,45 -69.81,45 -67.22,45 -64.62,45 -62.03,45 -63.25,44.67 -64.25,44.27 -65.36,43.55 -66.12,43.62 -66.16,44.47 -65.04,45 -67.06,45 -66.96,44.81 -68.03,44.33 -69.06,43.98 -70.12,43.68 -70.69,43.03 -70.81,42.87 -70.83,42.34 -70.49,41.81 -70.08,41.78 -70.18,42.15 -69.88,41.92 -69.97,41.64 -70.64,41.48 -71.12,41.49 -71.86,41.32 -72.29,41.27 -72.88,41.22 -73.71,40.93 -72.24,41.12 -71.95,40.93 -73.34,40.63 -73.98,40.63 -73.95,40.75 -74.26,40.47 -73.96,40.43 -74.18,39.71 -74.91,38.94 -74.98,39.2 -75,39.2 -75,36.9 -75,34.6 -75,32.3 -75,30
A -75,45 -75,47.5 -75,50 -75,52.5 -75,55 -75,57.5 -75,60 -72.28,60 -69.56,60 -69.29,58.96 -68.37,58.8 -67.65,58.21 -66.2,58.77 -65.25,59.87 -65.06,60 -64.29,60 -63.8,59.44 -62.5,58.17 -61.4,56.97 -61.8,56.34 -60.47,55.78 -60,55.48 -60,52.87 -60,50.26 -60.03,50.24 -61.72,50.08 -63.86,50.29 -65.36,50.3 -66.4,50.23 -67.24,49.51 -68.51,49.07 -69.95,47.74 -71.1,46.82 -70.26,46.99 -68.65,48.3 -66.55,49.13 -65.06,49.23 -64.17,48.74 -65.12,48.07 -64.8,46.99 -64.47,46.24 -63.17,45.74 -61.52,45.88 -60.52,47.01 -60.45,46.28 -60,46.03 -60,45.82 -61.04,45.27 -62.03,45 -63.53,45 -65.04,45 -64.43,45.29 -66.03,45.26 -67.14,45.14 -67.06,45 -69.71,45 -72.35,45
A -75,60 -75,62.21 -74.67,62.18 -73.84,62.44 -72.91,62.11 -71.68,61.53 -71.37,61.14 -69.59,61.06 -69.62,60.22 -69.56,60 -67.31,60 -65.06,60 -64.58,60.34 -64.29,60 -66.97,60 -69.65,60 -72.32,60
A -60,-30 -57.52,-30 -55.04,-30 -52.56,-30 -50.08,-30 -50.7,-30.98 -51.58,-31.78 -52.26,-32.25 -52.71,-33.2 -53.37,-33.77 -53.81,-34.4 -54.94,-34.95 -55.67,-34.75 -56.22,-34.86 -57.14,-34.43 -57.82,-34.46 -58.43,-33.91 -58.5,-34.43 -57.23,-35.29 -57.36,-35.98 -56.74,-36.41 -56.79,-36.9 -57.75,-38.18 -59.23,-38.72 -60,-38.8 -60,-35.87 -60,-32.93
A -60,-30 -60,-27.5 -60,-25 -60,-22.5 -60,-20 -60,-17.5 -60,-15 -57.5,-15 -55,-15 -52.5,-15 -50,-15 -47.5,-15 -45,-15 -45,-17.86 -45,-20.72 -45,-23.57 -45.35,-23.8 -46.47,-24.09 -47.65,-24.89 -48.5,-25.88 -48.64,-26.62 -48.47,-27.18 -48.66,-28.19 -48.89,-28.67 -49.59,-29.22 -50.08,-30 -52.56,-30 -55.04,-30 -57.52,-30
A -60,-15 -60,-12.5 -60,-10 -60,-7.5 -60,-5 -60,-2.5 -60,0 -57.62,0 -55.23,0 -52.85,0 -50.47,0 -50.39,-0.08 -48.62,-0.24 -48.58,-1.24 -47.82,-0.58 -46.57,-0.94 -45,-1.52 -45,-4.21 -45,-6.91 -45,-9.61 -45,-12.3 -45,-15 -47.5,-15 -50,-15 -52.5,-15 -55,-15 -57.5,-15
A -60,0 -60,2.5 -60,5 -60,7.5 -60,10 -60,12.5 -60,15 -60,15 -60,12.84 -60,10.68 -60,8.51 -59.76,8.37 -59.1,8 -58.48,7.35 -58.45,6.83 -58.08,6.81 -57.54,6.32 -57.15,5.97 -55.95,5.77 -55.84,5.95 -55.03,6.03 -53.96,5.76 -53.62,5.65 -52.88,5.41 -51.82,4.57 -51.66,4.16 -51.32,4.2 -51.07,3.65 -50.51,1.9 -49.97,1.74 -49.95,1.05 -50.7,0.22 -50.47,0 -52.85,0 -55.23,0 -57.62,0
A -60,45 -60,47.62 -60,50.24 -60,52.86 -60,55.48 -59.57,55.2 -57.98,54.95 -57.33,54.63 -56.94,53.78 -56.16,53.65 -55.76,53.27 -55.68,52.15 -56.41,51.77 -57.13,51.42 -58.77,51.06 -60,50.26 -60,48.15 -60,46.03 -59.8,45.92 -60,45.82 -60,45
A -45,-15 -42.97,-15 -40.94,-15 -38.91,-15 -38.88,-15.67 -39.16,-17.21 -39.27,-17.87 -39.58,-18.26 -39.76,-19.6 -40.77,-20.9 -40.94,-21.94 -41.75,-22.37 -41.99,-22.97 -43.07,-22.97 -44.65,-23.35 -45,-23.57 -45,-20.72 -45,-17.86
A -45,-15 -45,-12.3 -45,-9.61 -45,-6.91 -45,-4.21 -45,-1.52 -44.91,-1.55 -44.42,-2.14 -44.58,-2.69 -43.42,-2.38 -41.47,-2.91 -39.98,-2.87 -38.5,-3.7 -37.22,-4.82 -36.45,-5.11 -35.6,-5.15 -35.24,-5.46 -34.9,-6.74 -34.73,-7.34 -35.13,-9 -35.64,-9.65 -37.05,-11.04 -37.68,-12.17 -38.42,-13.04 -38.67,-13.06 -38.95,-13.79 -38.91,-15 -40.94,-15 -42.97,-15
A -114.17,73.12 -114.67,72.65 -112.44,72.96 -111.05,72.45 -109.92,72.96 -109.01,72.63 -108.19,71.65 -107.69,72.07 -108.4,73.09 -107.52,73.24 -106.52,73.08 -105.4,72.67 -105,72.05 -105,70.54 -105,69.03 -105.96,69.18 -107.12,69.12 -109,68.78 -111.97,68.6 -113.31,68.54 -113.85,69.01 -115.22,69.28 -116.11,69.17 -117.34,69.96 -116.67,70.07 -115.13,70.24 -113.72,70.19 -112.42,70.37 -114.35,70.6 -116.49,70.52 -117.9,70.54 -118.43,70.91 -116.11,71.31 -117.66,71.3 -119.4,71.56 -118.56,72.31 -117.87,72.71 -115.19,73.31
A -105,72.05 -104.77,71.7 -104.46,70.99 -102.79,70.5 -100.98,70.02 -101.09,69.58 -102.73,69.5 -102.09,69.12 -102.43,68.75 -104.24,68.91 -105,69.03 -105,70.54
A -105,73.56 -105,73.05 -105.38,72.76 -106.94,73.46 -106.6,73.6 -105.26,73.64
A -105,73.56 -104.5,73.42 -105,73.05
A -76.34,73.1 -76.25,72.83 -77.31,72.86 -78.39,72.88 -79.49,72.74 -79.78,72.8 -80.88,73.33 -80.83,73.69 -80.35,73.76 -78.06,73.65
A -90,71.58 -90.21,72.24 -90,72.47
A -86.56,73.16 -85.77,72.53 -84.85,73.34 -82.32,73.75 -80.6,72.72 -80.75,72.06 -78.77,72.35 -77.82,72.75 -75.61,72.24 -75,72.03 -75,69.48 -75,66.93 -75,64.38 -77.71,64.23 -78.56,64.57 -77.9,65.31 -76.02,65.33 -75,65.39 -75,66.99 -75,68.58 -76.87,68.89 -76.23,69.15 -77.29,69.77 -78.17,69.83 -78.96,70.17 -79.49,69.87 -81.31,69.74 -83.13,69.85 -84.94,69.97 -87.06,70.26 -88.68,70.41 -89.51,70.76 -88.47,71.22 -89.89,71.22 -90,71.58 -90,72.47 -89.44,73.13 -88.41,73.54 -85.83,73.8
A -75,72.03 -74.23,71.77 -74.1,71.33 -72.24,71.56 -71.2,70.92 -68.79,70.53 -67.91,70.12 -66.97,69.19 -68.81,68.72 -66.45,68.07 -64.86,67.85 -63.42,66.93 -61.85,66.86 -62.16,66.16 -63.92,65 -65.15,65.43 -66.72,66.39 -68.02,66.26 -68.14,65.69 -67.09,65.11 -65.73,64.65 -65.32,64.38 -64.67,63.39 -65.01,62.67 -66.28,62.95 -68.78,63.75 -67.37,62.88 -66.33,62.28 -66.17,61.93 -68.88,62.33 -71.02,62.91 -72.24,63.4 -71.89,63.68 -73.38,64.19 -74.83,64.68 -74.82,64.39 -75,64.38 -75,65.39 -73.96,65.45 -74.29,65.81 -73.94,66.31 -72.65,67.28 -72.93,67.73 -73.31,68.07 -74.84,68.55 -75,68.58 -75,70.31
A -100.36,73.84 -99.16,73.63 -97.38,73.76 -97.12,73.47 -98.05,72.99 -96.54,72.56 -96.72,71.66 -98.36,71.27 -99.32,71.36 -100.01,71.74 -102.5,72.51 -102.48,72.83 -100.44,72.71 -101.54,73.36
E 143.6,73.21 142.09,73.21 140.04,73.32 139.86,73.37 140.81,73.77 142.06,73.86 143.48,73.48
A -93.2,72.77 -94.27,72.02 -95.41,72.06 -96.03,72.94 -96.02,73.44 -95.5,73.86 -94.5,74.13 -92.42,74.1 -90.51,73.86 -92,72.97
A -120.46,71.4 -123.09,70.9 -123.62,71.34 -125.93,71.87 -125.59,72.19 -124.81,73.02 -123.94,73.68 -124.92,74.29 -123.23,74.37 -121.54,74.45 -120.11,74.24 -120,74.24 -120,72.08 -120.46,71.82
A -120,74.24 -117.56,74.19 -116.58,73.9 -115.51,73.48 -116.77,73.22 -119.22,72.52 -120,72.08
E 150,75 150,74.83 149.58,74.69 147.98,74.78 146.93,75 148.47,75
E 150,75.16 150,75 148.47,75 146.93,75 146.12,75.17 146.36,75.5 148.22,75.35
E 150,75 150.49,75 150,74.83
E 150,75 150,75.16 150.73,75.08 150.49,75
A -93.64,75 -93.61,74.98 -94.16,74.59 -95.61,74.67 -96.82,74.93 -96.74,75 -95.19,75
A -93.64,75 -95.19,75 -96.74,75 -96.29,75.38 -94.85,75.65 -93.98,75.3
E 144.49,75 144.3,74.82 142.46,74.83 140.61,74.85 138.96,74.61 137.77,75 140.01,75 142.25,75
E 145.09,75.56 144.49,75 142.25,75 140.01,75 137.77,75 136.97,75.26 137.51,75.95 138.83,76.14 141.47,76.09 143.28,75.83
A -98.16,75 -98.16,75 -99.81,74.9 -100.5,75
A -98.5,76.72 -97.74,76.26 -97.7,75.74 -98.16,75 -98.16,75 -100.5,75 -100.88,75.06 -100.86,75.64 -102.5,75.56 -102.57,76.34 -101.49,76.31 -99.98,76.65 -98.58,76.59
A -106.43,75 -108.06,74.92 -109.7,74.85 -112.22,74.42 -113.74,74.39 -113.87,74.72 -112.56,75 -110.51,75 -108.47,75
A -108.21,76.2 -107.82,75.85 -106.93,76.01 -105.88,75.97 -105.7,75.48 -106.31,75.01 -106.43,75 -108.47,75 -110.51,75 -112.56,75 -111.79,75.16 -114.05,75.1 -116.31,75.04 -117.71,75.22 -116.35,76.2 -115.4,76.48 -112.59,76.14 -110.81,75.55 -109.07,75.47 -110.5,76.43 -109.58,76.79 -108.55,76.68
E 57.54,70.72 56.94,70.63 55.31,70.7 53.68,70.76 53.41,71.21 51.6,71.47 51.46,72.01 52.48,72.23 52.44,72.77 54.43,73.63 53.51,73.75 55.9,74.63 55.68,75 57.84,75 60,75 60,74.78 58.48,74.31 56.99,73.33 55.42,72.37 55.62,71.54
E 55.68,75 55.63,75.08 57.87,75.61 60,76.02 60,75 57.84,75
E 60,75 60.73,75 60,74.78
E 60,75 60,76.02 61.17,76.25 62.83,76.35 64.5,76.44 66.21,76.81 68.16,76.94 68.85,76.54 68.18,76.23 66.41,75.99 64.64,75.74 63.11,75.5 61.58,75.26 60.73,75
A -90,75 -90,74.54 -92.42,74.84 -92.52,75
A -94.68,77.1 -93.57,76.78 -91.61,76.78 -90.74,76.45 -90.97,76.07 -90,75.88 -90,75 -92.52,75 -92.77,75.39 -92.89,75.88 -93.89,76.32 -95.96,76.44 -97.12,76.75 -96.75,77.16
A -90,75 -87.47,75 -84.94,75 -82.41,75 -79.88,75 -79.83,74.92 -80.46,74.66 -81.95,74.44 -83.23,74.56 -86.1,74.41 -88.15,74.39 -89.76,74.52 -90,74.54
A -90,75 -90,75.88 -89.82,75.85 -89.19,75.61 -87.84,75.57 -86.38,75.48 -84.79,75.7 -82.75,75.78 -81.13,75.71 -80.06,75.34 -79.88,75 -82.41,75 -84.94,75 -87.47,75
A -120,76.04 -121.5,75.9 -122.85,76.12 -122.85,76.12 -121.16,76.86 -120,77.23
A -116.2,77.65 -116.34,76.88 -117.11,76.53 -118.04,76.48 -119.9,76.05 -120,76.04 -120,77.23 -119.1,77.51 -117.57,77.5
E -15,15 -15,12.98 -15,10.97 -15.13,11.04 -15.66,11.46 -16.09,11.52 -16.31,11.81 -16.31,11.96 -16.61,12.17 -16.68,12.38 -16.84,13.15 -16.71,13.6 -17.13,14.37 -17.62,14.73 -17.19,14.92 -17.13,15
E -15,15 -17.13,15 -16.7,15.62 -16.46,16.14 -16.55,16.67 -16.27,17.17 -16.15,18.11 -16.26,19.1 -16.38,19.59 -16.28,20.09 -16.54,20.57 -17.06,21 -17.02,21.42 -16.97,21.89 -16.59,22.16 -16.26,22.68 -16.33,23.02 -15.98,23.72 -15.43,24.36 -15.09,24.52 -15,24.72 -15,22.29 -15,19.86 -15,17.43
E 0,15 0,12.63 0,10.27 0,7.9 0,5.53 -0.51,5.34 -1.06,5 -1.96,4.71 -2.86,4.99 -3.31,4.98 -4.01,5.18 -4.65,5.17 -5.83,4.99 -6.53,4.71 -7.52,4.34 -7.71,4.36 -7.97,4.36 -9,4.83 -9.91,5.59 -10.77,6.14 -11.44,6.79 -11.71,6.86 -12.43,7.26 -12.95,7.8 -13.12,8.16 -13.25,8.9 -13.69,9.49 -14.07,9.89 -14.33,10.02 -14.58,10.21 -14.69,10.66 -14.84,10.88 -15,10.97 -15,12.98 -15,15 -12.5,15 -10,15 -7.5,15 -5,15 -2.5,15
E 0,30 0,27.5 0,25 0,22.5 0,20 0,17.5 0,15 -2.5,15 -5,15 -7.5,15 -10,15 -12.5,15 -15,15 -15,17.43 -15,19.86 -15,22.29 -15,24.72 -14.82,25.1 -14.8,25.64 -14.44,26.25 -13.77,26.62 -13.14,27.64 -12.62,28.04 -11.69,28.15 -10.9,28.83 -10.4,29.1 -9.56,29.93 -9.58,30 -7.18,30 -4.79,30 -2.39,30
E 0,45 0,42.5 0,40 0,37.5 0,35 0,32.5 0,30 -2.39,30 -4.79,30 -7.18,30 -9.58,30 -9.81,31.18 -9.43,32.04 -9.3,32.56 -8.66,33.24 -7.65,33.7 -6.91,34.11 -6.24,35.15 -5.93,35.76 -5.19,35.76 -4.59,35.33 -3.64,35.4 -2.6,35.18 -2.17,35.17 -1.21,35.71 -0.13,35.89 0,35.97 0,37.94 0,39.9 -0.28,39.31 0,38.9 0,38.65 -0.47,38.29 -0.68,37.64 -1.44,37.44 -2.15,36.67 -3.42,36.66 -4.37,36.68 -5,36.32 -5.38,35.95 -5.87,36.03 -6.24,36.37 -6.52,36.94 -7.45,37.1 -7.86,36.84 -8.38,36.98 -8.9,36.87 -8.75,37.65 -8.84,38.27 -9.29,38.36 -9.53,38.74 -9.45,39.39 -9.05,39.76 -8.98,40.16 -8.77,40.76 -8.79,41.18 -8.99,41.54 -9.03,41.88 -8.98,42.59 -9.39,43.03 -7.98,43.75 -6.75,43.57 -5.41,43.57 -4.35,43.4 -3.52,43.46 -1.9,43.42 -1.38,44.02 -1.29,45
E 0,45 -1.29,45 -1.19,46.01 -2.23,47.06 -2.96,47.57 -4.49,47.96 -4.59,48.68 -3.3,48.9 -1.62,48.64 -1.93,49.78 -0.99,49.35 0,49.68 0,47.34
E 15,-15 15,-17.79 15,-20.58 15,-23.37 15,-26.16 14.99,-26.12 14.74,-25.39 14.41,-23.85 14.39,-22.66 14.26,-22.11 13.87,-21.7 13.35,-20.87 12.83,-19.67 12.61,-19.05 11.79,-18.07 11.73,-17.3 11.64,-16.67 11.78,-15.79 12.08,-15
E 15,0 15,-2.5 15,-5 15,-7.5 15,-10 15,-12.5 15,-15 12.08,-15 12.12,-14.88 12.18,-14.45 12.5,-13.55 12.74,-13.14 13.31,-12.48 13.63,-12.04 13.74,-11.3 13.69,-10.73 13.39,-10.37 13.12,-9.77 12.88,-9.17 12.93,-8.96 13.24,-8.56 12.93,-7.6 12.73,-6.93 12.23,-6.29 12.32,-6.1 12.18,-5.79 11.92,-5.04 11.09,-3.98 10.07,-2.97 9.41,-2.14 8.8,-1.11 8.83,-0.78 9.05,-0.46 9.2,0 12.1,0
E 15,15 15,12.5 15,10 15,7.5 15,5 15,2.5 15,0 12.1,0 9.2,0 9.29,0.27 9.49,1.01 9.31,1.16 9.65,2.28 9.8,3.07 9.4,3.73 8.95,3.9 8.74,4.35 8.49,4.5 8.5,4.77 7.46,4.41 7.08,4.46 6.7,4.24 5.9,4.26 5.36,4.89 5.03,5.61 4.33,6.27 3.57,6.26 2.69,6.26 1.87,6.14 1.06,5.93 0,5.53 0,7.9 0,10.27 0,12.63 0,15 2.5,15 5,15 7.5,15 10,15 12.5,15
E 15,30 15,27.5 15,25 15,22.5 15,20 15,17.5 15,15 12.5,15 10,15 7.5,15 5,15 2.5,15 0,15 0,17.5 0,20 0,22.5 0,25 0,27.5 0,30 2.5,30 5,30 7.5,30 10,30 12.5,30
E 15,45 15,42.5 15,40 15,37.5 15,35 15,32.5 15,30 12.5,30 10,30 7.5,30 5,30 2.5,30 0,30 0,32.99 0,35.97 0.5,36.3 1.47,36.61 3.16,36.78 4.82,36.87 5.32,36.72 6.26,37.11 7.33,37.12 7.74,36.89 8.42,36.95 9.51,37.35 10.21,37.23 10.18,36.72 11.03,37.09 11.1,36.9 10.6,36.41 10.59,35.95 10.94,35.7 10.81,34.83 10.15,34.33 10.34,33.79 10.86,33.77 11.11,33.29 11.49,33.14 12.66,32.79 13.08,32.88 13.92,32.71 15,32.35 15,34.81 15,37.27 15,39.74 15,42.2 15,44.66 14.92,44.74 14.91,45 14.09,45 13.95,44.8 13.78,45 12.37,45 12.38,44.89 12.26,44.6 12.59,44.09 13.53,43.59 14.03,42.76 15,42.06 15,40.17 15,40.17 14.7,40.6 14.06,40.79 13.63,41.19 12.89,41.25 12.11,41.7 11.19,42.36 10.51,42.93 10.2,43.92 9.7,44.04 8.89,44.37 8.43,44.23 7.85,43.77 7.44,43.69 6.53,43.13 4.56,43.4 3.1,43.08 2.99,42.47 3.04,41.89 2.09,41.23 0.81,41.01 0.72,40.68 0.11,40.12 0,39.9 0,38.9 0.11,38.74 0,38.65 0,40.77 0,42.88 0,45 2.5,45 5,45 7.5,45 10,45 12.5,45
E 15,60 15,57.5 15,55 15,52.5 15,50 15,47.5 15,45 14.91,45 14.9,45.08 14.26,45.23 14.09,45 13.78,45 13.66,45.14 13.68,45.48 13.72,45.5 13.94,45.59 13.14,45.74 12.33,45.38 12.37,45 9.9,45 7.42,45 4.95,45 2.47,45 0,45 0,47.34 0,49.68 1.34,50.13 1.64,50.95 2.51,51.15 3.32,51.35 3.83,51.62 4.71,53.09 6.07,53.51 6.91,53.48 7.1,53.69 7.94,53.75 8.12,53.53 8.8,54.02 8.57,54.4 8.53,54.96 8.12,55.52 8.09,56.54 8.26,56.81 8.54,57.11 9.42,57.17 9.78,57.45 10.58,57.73 10.55,57.22 10.25,56.89 10.37,56.61 10.91,56.46 10.67,56.08 10.37,56.19 9.65,55.47 9.92,54.98 9.94,54.6 10.95,54.36 10.94,54.01 11.96,54.2 12.52,54.47 13.65,54.08 14.12,53.76 14.8,54.05 15,54.11 15,56.17 14.67,56.2 14.1,55.41 12.94,55.36 12.63,56.31 11.79,57.44 11.03,58.86 10.36,59.47 8.38,58.31 7.05,58.08 5.67,58.59 5.31,59.66 5.26,60 7.7,60 10.13,60 12.57,60
E 15,60 12.57,60 10.13,60 7.7,60 5.26,60 4.99,61.97 5.91,62.61 8.55,63.45 10.53,64.49 12.36,65.88 14.76,67.81 15,67.92 15,65.28 15,62.64
E 30,-30 30,-31.19 28.93,-32.17 28.22,-32.77 27.46,-33.23 26.42,-33.61 25.91,-33.67 25.78,-33.94 25.17,-33.8 24.68,-33.99 23.59,-33.79 22.99,-33.92 22.57,-33.86 21.54,-34.26 20.69,-34.42 20.07,-34.8 19.62,-34.82 19.19,-34.46 18.86,-34.44 18.42,-34 18.38,-34.14 18.24,-33.87 18.25,-33.28 17.93,-32.61 18.25,-32.43 18.22,-31.66 17.57,-30.73 17.14,-30 19.71,-30 22.28,-30 24.85,-30 27.43,-30
E 30,-15 30,-17.5 30,-20 30,-22.5 30,-25 30,-27.5 30,-30 27.43,-30 24.85,-30 22.28,-30 19.71,-30 17.14,-30 17.06,-29.88 17.06,-29.88 16.35,-28.58 15.6,-27.82 15.21,-27.09 15,-26.16 15,-23.37 15,-20.58 15,-17.79 15,-15 17.5,-15 20,-15 22.5,-15 25,-15 27.5,-15
E 30,0 30,-2.5 30,-5 30,-7.5 30,-10 30,-12.5 30,-15 27.5,-15 25,-15 22.5,-15 20,-15 17.5,-15 15,-15 15,-12.5 15,-10 15,-7.5 15,-5 15,-2.5 15,0 17.5,0 20,0 22.5,0 25,0 27.5,0
E 30,15 30,12.5 30,10 30,7.5 30,5 30,2.5 30,0 27.5,0 25,0 22.5,0 20,0 17.5,0 15,0 15,2.5 15,5 15,7.5 15,10 15,12.5 15,15 17.5,15 20,15 22.5,15 25,15 27.5,15
E 30,30 30,27.5 30,25 30,22.5 30,20 30,17.5 30,15 27.5,15 25,15 22.5,15 20,15 17.5,15 15,15 15,17.5 15,20 15,22.5 15,25 15,27.5 15,30 17.5,30 20,30 22.5,30 25,30 27.5,30
E 30,45 30,42.5 30,40 30,37.5 30,35 30,32.5 30,30 27.5,30 25,30 22.5,30 20,30 17.5,30 15,30 15,32.35 15.25,32.27 15.71,31.38 16.61,31.18 18.02,30.76 19.09,30.27 19.57,30.53 20.05,30.99 19.82,31.75 20.13,32.24 20.85,32.71 21.54,32.84 22.9,32.64 23.24,32.19 23.61,32.19 23.93,32.02 24.92,31.9 25.16,31.57 26.5,31.59 27.46,31.32 28.45,31.03 28.91,30.87 29.68,31.19 30,31.41 30,33.8 30,36.2 29.7,36.14 28.73,36.68 27.64,36.66 27.05,37.65 26.32,38.21 26.8,38.99 26.17,39.46 27.28,40.42 28.82,40.46 29.24,41.22 30,41.17 30,43.08 30,45 29.55,45 29.14,44.82 28.84,44.91 28.56,43.71 28.04,43.29 27.67,42.58 28,42.01 28.12,41.62 28.99,41.3 28.81,41.05 27.62,41 27.19,40.69 26.36,40.15 26.04,40.62 26.06,40.82 25.45,40.85 24.93,40.95 23.71,40.69 24.41,40.13 23.9,39.96 23.34,39.96 22.81,40.48 22.63,40.26 22.85,39.66 23.35,39.19 22.97,38.97 23.53,38.51 24.03,38.22 24.04,37.66 23.12,37.92 23.41,37.41 22.78,37.31 23.15,36.42 22.49,36.41 21.67,36.85 21.3,37.65 21.12,38.31 20.73,38.77 20.22,39.34 20.15,39.63 19.98,39.7 19.96,39.92 19.41,40.25 19.32,40.73 19.4,41.41 19.54,41.72 19.37,41.88 19.16,41.96 18.88,42.28 18.45,42.48 17.51,42.85 16.93,43.21 16.02,43.51 15.17,44.24 15.38,44.32 15,44.66 15,42.06 15.14,41.96 15.93,41.96 16.17,41.74 15.89,41.54 16.79,41.18 17.52,40.88 18.38,40.36 18.48,40.17 18.29,39.81 17.74,40.28 16.87,40.44 16.45,39.8 17.17,39.42 17.05,38.9 16.64,38.84 16.1,37.99 15.68,37.91 15.69,38.21 15.89,38.75 16.11,38.96 15.72,39.54 15.41,40.05 15,40.17 15,42.59 15,45 17.5,45 20,45 22.5,45 25,45 27.5,45
E 30,60 30,57.5 30,55 30,52.5 30,50 30,47.5 30,45 30,45 30,45.67 29.6,45.29 29.63,45.04 29.55,45 26.64,45 23.73,45 20.82,45 17.91,45 15,45 15,47.28 15,49.55 15,51.83 15,54.11 16.36,54.51 17.62,54.85 18.62,54.68 18.7,54.44 19.66,54.43 19.89,54.87 21.27,55.19 21.06,56.03 21.09,56.78 21.58,57.41 22.52,57.75 23.32,57.01 24.12,57.03 24.31,57.79 24.43,58.38 24.06,58.26 23.43,58.61 23.34,59.19 24.6,59.47 25.86,59.61 26.95,59.45 27.98,59.48 29.06,60 26.56,60 24.05,60 22.87,59.85 22.71,60 20.71,60 18.72,60 17.87,58.95 16.83,58.72 16.45,57.04 15.88,56.1 15,56.17 15,58.09 15,60 17.5,60 20,60 22.5,60 25,60 27.5,60
E 30,60 29.06,60 29.12,60.03 28.07,60.5 26.26,60.42 24.5,60.06 24.05,60 22.71,60 22.29,60.39 21.32,60.72 21.54,61.71 21.06,62.61 21.54,63.19 22.44,63.82 24.73,64.9 25.4,65.11 25.29,65.53 23.9,66.01 22.18,65.72 21.21,65.03 21.37,64.41 19.78,63.61 17.85,62.75 17.12,61.34 17.83,60.64 18.79,60.08 18.72,60 16.86,60 15,60 15,62.64 15,65.28 15,67.92 16.44,68.56 19.18,69.82 21.38,70.26 23.02,70.2 24.55,71.03 26.37,70.99 28.17,71.19 30,70.76 30,68.07 30,65.38 30,62.69
E 30.85,-30 30.62,-30.42 30.06,-31.14 30,-31.19 30,-30
E 40.65,-15 40.48,-15.41 40.09,-16.1 39.45,-16.72 38.54,-17.1 37.41,-17.59 36.28,-18.66 35.9,-18.84 35.2,-19.55 34.79,-19.78 34.7,-20.5 35.18,-21.25 35.37,-21.84 35.39,-22.14 35.56,-22.09 35.53,-23.07 35.37,-23.54 35.61,-23.71 35.46,-24.12 35.04,-24.48 34.22,-24.82 33.01,-25.36 32.57,-25.73 32.66,-26.15 32.92,-26.22 32.83,-26.74 32.58,-27.47 32.46,-28.3 32.2,-28.75 31.52,-29.26 31.33,-29.4 30.9,-29.91 30.85,-30 30,-30 30,-27.5 30,-25 30,-22.5 30,-20 30,-17.5 30,-15 32.66,-15 35.32,-15 37.99,-15
E 42.87,0 42.04,-0.92 41.81,-1.45 41.59,-1.68 40.88,-2.08 40.64,-2.5 40.26,-2.57 40.12,-3.28 39.8,-3.68 39.6,-4.35 39.2,-4.68 38.74,-5.91 38.8,-6.48 39.44,-6.84 39.47,-7.1 39.19,-7.7 39.25,-8.01 39.19,-8.49 39.54,-9.11 39.95,-10.1 40.32,-10.32 40.48,-10.77 40.44,-11.76 40.56,-12.64 40.6,-14.2 40.78,-14.69 40.65,-15 37.99,-15 35.32,-15 32.66,-15 30,-15 30,-12.5 30,-10 30,-7.5 30,-5 30,-2.5 30,0 32.57,0 35.15,0 37.72,0 40.3,0
E 45,15 45,12.72 44.99,12.7 44.49,12.72 44.18,12.59 43.48,12.64 43.22,13.22 43.25,13.77 43.09,14.06 42.89,14.8 42.75,15 40.44,15 41.18,14.49 41.73,13.92 42.28,13.34 42.59,13 43.08,12.7 43.32,12.39 43.29,11.97 42.72,11.74 43.15,11.46 43.47,11.28 43.67,10.86 44.12,10.45 44.61,10.44 45,10.55 45,7.59 45,4.63 45,1.67 44.07,1.05 43.14,0.29 42.87,0 40.3,0 37.72,0 35.15,0 32.57,0 30,0 30,2.5 30,5 30,7.5 30,10 30,12.5 30,15 32.5,15 35,15 37.5,15 40,15 42.5,15
E 45,30 45,27.5 45,25 45,22.5 45,20 45,17.5 45,15 42.75,15 42.6,15.21 42.81,15.26 42.7,15.72 42.82,15.91 42.78,16.35 42.65,16.77 42.35,17.08 42.27,17.47 41.75,17.83 41.22,18.67 40.94,19.49 40.25,20.17 39.8,20.34 39.14,21.29 39.02,21.99 39.07,22.58 38.49,23.69 38.02,24.08 37.48,24.29 37.15,24.86 37.21,25.08 36.93,25.6 36.64,25.83 36.25,26.57 35.64,27.38 35.13,28.06 34.63,28.06 34.79,28.61 34.83,28.96 34.96,29.36 34.92,29.5 34.64,29.1 34.43,28.34 34.15,27.82 33.92,27.65 33.59,27.97 33.14,28.42 32.42,29.85 32.32,29.76 32.73,28.71 33.35,27.7 34.1,26.14 34.47,25.6 34.8,25.03 35.69,23.93 35.49,23.75 35.53,23.1 36.69,22.2 36.87,22 37.19,21.02 36.97,20.84 37.11,19.81 37.48,18.61 37.86,18.37 38.41,18 38.99,16.84 39.27,15.92 39.81,15.44 40.44,15 37.83,15 35.22,15 32.61,15 30,15 30,17.5 30,20 30,22.5 30,25 30,27.5 30,30 32.5,30 35,30 37.5,30 40,30 42.5,30
E 45,45 45,42.5 45,40 45,37.5 45,35 45,32.5 45,30 42.5,30 40,30 37.5,30 35,30 32.5,30 30,30 30,31.41 30.1,31.47 30.98,31.56 31.69,31.43 31.96,30.93 32.19,31.26 32.99,31.02 33.77,30.97 34.27,31.22 34.56,31.55 34.49,31.61 34.75,32.07 34.96,32.83 35.1,33.08 35.13,33.09 35.48,33.91 35.98,34.61 36,34.64 35.91,35.41 36.15,35.82 35.78,36.28 36.16,36.65 35.55,36.57 34.71,36.8 34.03,36.22 32.51,36.11 31.7,36.64 30.62,36.68 30.39,36.26 30,36.2 30,38.68 30,41.17 31.15,41.09 32.35,41.74 33.51,42.02 35.17,42.04 36.91,41.34 38.35,40.95 39.51,41.1 40.37,41.01 41.55,41.54 41.7,41.96 41.45,42.65 40.88,43.01 40.32,43.13 39.96,43.44 38.68,44.28 37.54,44.66 37.04,45 35.62,45 35.24,44.94 33.88,44.36 33.33,44.56 33.53,45 36.4,45 39.27,45 42.13,45
E 45,60 45,57.5 45,55 45,52.5 45,50 45,47.5 45,45 42.35,45 39.69,45 37.04,45 36.68,45.24 37.4,45.4 38.23,46.24 37.67,46.64 39.15,47.04 39.12,47.26 38.22,47.1 37.43,47.02 36.76,46.7 35.82,46.65 34.96,46.27 35.02,45.65 35.51,45.41 36.53,45.47 36.33,45.11 35.62,45 33.53,45 33.55,45.03 32.45,45.33 32.63,45.52 33.59,45.85 33.3,46.08 31.74,46.33 31.68,46.71 30.75,46.58 30.38,46.03 30,45.67 30,48.54 30,51.4 30,54.27 30,57.13 30,60 32.5,60 35,60 37.5,60 40,60 42.5,60
E 45,60 42.5,60 40,60 37.5,60 35,60 32.5,60 30,60 30,62.69 30,65.38 30,68.07 30,70.76 31.29,70.45 30.01,70.19 31.1,69.56 32.13,69.91 33.78,69.3 36.51,69.06 38.4,68.5 40.29,67.93 41.06,67.46 41.13,66.79 40.02,66.27 38.38,66 36.15,66.38 33.92,66.76 33.18,66.63 34.81,65.9 34.94,64.41 36.23,64.11 37.01,63.85 37.14,64.33 36.52,64.78 37.18,65.14 39.59,64.52 40.44,64.76 39.76,65.5 42.09,66.48 43.02,66.42 43.95,66.07 44.53,66.76 43.7,67.35 44.19,67.95 43.45,68.57 45,68.39 45,65.6 45,62.8
E 50.57,15 49.57,14.71 48.68,14 48.24,13.95 47.94,14.01 47.35,13.59 46.72,13.4 45.88,13.35 45.63,13.29 45.41,13.03 45.14,12.95 45,12.72 45,10.55 45.56,10.7 46.65,10.82 47.53,11.13 48.02,11.19 48.38,11.38 48.95,11.41 49.27,11.43 49.73,11.58 50.26,11.68 50.73,12.02 51.11,12.02 51.13,11.75 51.04,11.17 51.05,10.64 50.83,10.28 50.55,9.2 50.07,8.08 49.45,6.8 48.59,5.34 47.74,4.22 46.56,2.86 45.56,2.05 45,1.67 45,4.34 45,7 45,9.67 45,12.33 45,15 47.79,15
E 60,30 60,27.66 60,25.32 59.62,25.38 58.53,25.61 57.4,25.74 56.97,26.97 56.49,27.14 55.72,26.96 54.72,26.48 53.49,26.81 52.48,27.58 51.52,27.87 50.85,28.81 50.2,30 49.62,30 49.58,29.99 49.55,30 48.64,30 48.57,29.93 47.97,29.98 48.18,29.53 48.09,29.31 48.42,28.55 48.81,27.69 49.3,27.46 49.47,27.11 50.15,26.69 50.21,26.28 50.11,25.94 50.24,25.61 50.53,25.33 50.66,25 50.81,24.75 50.74,25.48 51.01,26.01 51.29,26.11 51.59,25.8 51.61,25.22 51.39,24.63 51.58,24.25 51.76,24.29 51.79,24.02 52.58,24.18 53.4,24.15 54.01,24.12 54.69,24.8 55.44,25.44 56.07,26.06 56.36,26.4 56.49,26.31 56.39,25.9 56.26,25.71 56.4,24.92 56.85,24.24 57.4,23.88 58.14,23.75 58.73,23.57 59.18,22.99 59.45,22.66 59.81,22.53 59.81,22.31 59.44,21.71 59.28,21.43 58.86,21.11 58.49,20.43 58.03,20.48 57.83,20.24 57.67,19.74 57.79,19.07 57.69,18.94 57.23,18.95 56.61,18.57 56.51,18.09 56.28,17.88 55.66,17.88 55.27,17.63 55.27,17.23 54.79,16.95 54.24,17.05 53.57,16.71 53.11,16.65 52.39,16.38 52.19,15.94 52.17,15.6 51.17,15.18 50.57,15 47.79,15 45,15 45,17.5 45,20 45,22.5 45,25 45,27.5 45,30 47.5,30 50,30 52.5,30 55,30 57.5,30
E 60,45 60,42.5 60,40 60,37.5 60,35 60,32.5 60,30 57.55,30 55.1,30 52.65,30 50.2,30 50.12,30.15 49.62,30 49.55,30 48.94,30.32 48.64,30 46.82,30 45,30 45,32.5 45,35 45,37.5 45,40 45,42.5 45,45 47.5,45 50,45 52.5,45 55,45 57.5,45
E 60,60 60,57.5 60,55 60,52.5 60,50 60,47.5 60,45 57.5,45 55,45 52.5,45 50,45 47.5,45 45,45 45,47.5 45,50 45,52.5 45,55 45,57.5 45,60 47.5,60 50,60 52.5,60 55,60 57.5,60
E 60,60 57.5,60 55,60 52.5,60 50,60 47.5,60 45,60 45,62.8 45,65.6 45,68.39 46.25,68.25 46.82,67.69 45.56,67.57 45.56,67.01 46.35,66.67 47.89,66.88 48.14,67.52 50.23,68 51.97,68.43 53.72,68.86 54.47,68.81 53.49,68.2 54.73,68.1 55.44,68.44 57.32,68.47 58.8,68.88 59.94,68.28 60,68.31 60,65.54 60,62.77
E 75,15 75,12.5 74.86,12.74 74.62,13.99 74.44,14.62 74.19,15
E 75,30 75,27.5 75,25 75,22.5 75,20 75,17.5 75,15 74.19,15 73.53,15.99 73.12,17.93 72.82,19.21 72.82,20.42 72.63,21.36 71.18,20.76 70.47,20.88 69.16,22.09 69.64,22.45 69.35,22.84 68.18,23.69 67.44,23.94 67.15,24.66 66.37,25.43 64.53,25.24 62.91,25.22 61.5,25.08 60,25.32 60,27.66 60,30 62.5,30 65,30 67.5,30 70,30 72.5,30
E 75,45 75,42.5 75,40 75,37.5 75,35 75,32.5 75,30 72.5,30 70,30 67.5,30 65,30 62.5,30 60,30 60,32.5 60,35 60,37.5 60,40 60,42.5 60,45 62.5,45 65,45 67.5,45 70,45 72.5,45
E 75,60 75,57.5 75,55 75,52.5 75,50 75,47.5 75,45 72.5,45 70,45 67.5,45 65,45 62.5,45 60,45 60,47.5 60,50 60,52.5 60,55 60,57.5 60,60 62.5,60 65,60 67.5,60 70,60 72.5,60
E 75,60 72.5,60 70,60 67.5,60 65,60 62.5,60 60,60 60,62.77 60,65.54 60,68.31 61.08,68.94 60.03,69.52 60.55,69.85 63.5,69.55 64.89,69.23 66.7,68.66 68.51,68.09 69.18,68.62 68.16,69.14 68.14,69.36 66.93,69.45 67.26,69.93 66.72,70.71 66.69,71.03 68.54,71.93 69.2,72.84 69.94,73.04 72.59,72.78 72.8,72.22 71.85,71.41 72.47,71.09 72.79,70.39 72.56,69.02 73.67,68.41 73.24,67.74 71.28,66.32 72.42,66.17 72.82,66.53 73.92,66.79 74.19,67.28 75,67.73 75,67.81 74.47,68.33 74.94,68.99 73.84,69.07 73.6,69.63 74.4,70.63 73.1,71.45 74.89,72.12 74.66,72.83 75,72.85 75,70.28 75,67.71 75,65.14 75,62.57
E 80.05,15 80.23,13.84 80.29,13.01 79.86,12.06 79.86,10.36 79.34,10.31 78.89,9.55 79.19,9.22 78.28,8.93 77.94,8.25 77.54,7.97 76.59,8.9 76.13,10.3 75.75,11.31 75.4,11.78 75,12.5 75,15 77.52,15
E 90,30 90,27.32 90,24.64 90,21.97 89.85,22.04 89.7,21.86 89.42,21.97 89.03,22.06 88.89,21.69 88.21,21.7 86.98,21.5 87.03,20.74 86.5,20.15 85.06,19.48 83.94,18.3 83.19,17.67 82.19,17.02 82.19,16.56 81.69,16.31 80.79,15.95 80.32,15.9 80.03,15.14 80.05,15 77.52,15 75,15 75,17.5 75,20 75,22.5 75,25 75,27.5 75,30 77.5,30 80,30 82.5,30 85,30 87.5,30
E 90,45 90,42.5 90,40 90,37.5 90,35 90,32.5 90,30 87.5,30 85,30 82.5,30 80,30 77.5,30 75,30 75,32.5 75,35 75,37.5 75,40 75,42.5 75,45 77.5,45 80,45 82.5,45 85,45 87.5,45
E 90,60 90,57.5 90,55 90,52.5 90,50 90,47.5 90,45 87.5,45 85,45 82.5,45 80,45 77.5,45 75,45 75,47.5 75,50 75,52.5 75,55 75,57.5 75,60 77.5,60 80,60 82.5,60 85,60 87.5,60
E 90,75 90,72.5 90,70 90,67.5 90,65 90,62.5 90,60 87.5,60 85,60 82.5,60 80,60 77.5,60 75,60 75,62.58 75,65.15 75,67.73 75.05,67.76 75,67.81 75,70.33 75,72.85 75.16,72.86 75.68,72.3 75.29,71.34 76.36,71.15 75.9,71.87 77.58,72.27 79.65,72.32 81.5,71.75 80.61,72.58 80.51,73.65 82.25,73.85 84.66,73.81 86.82,73.94 86.01,74.46 86.96,75 88.48,75
E 90,75 88.48,75 86.96,75 87.17,75.12 88.32,75.14 90,75.57
E 105,15 105,12.96 105,10.92 105,8.88 104.8,9.24 105,9.73 105,9.98 104.33,10.49 103.5,10.63 103.09,11.15 102.59,12.19 101.69,12.65 100.83,12.63 100.98,13.41 100.1,13.41 100.02,12.31 99.48,10.85 99.15,9.96 99.22,9.24 99.87,9.21 100.28,8.3 100.46,7.43 101.02,6.86 101.62,6.74 102.14,6.22 102.37,6.13 102.96,5.52 103.38,4.86 103.44,4.18 103.33,3.73 103.43,3.38 103.5,2.79 103.85,2.52 104.25,1.63 104.23,1.29 103.52,1.23 102.57,1.97 101.39,2.76 101.27,3.27 100.7,3.94 100.56,4.77 100.2,5.31 100.31,6.04 100.09,6.46 99.69,6.85 99.52,7.34 98.99,7.91 98.5,8.38 98.34,7.79 98.15,8.35 98.26,8.97 98.55,9.93 98.46,10.68 98.76,11.44 98.43,12.03 98.51,13.12 98.1,13.64 97.78,14.84 97.75,15 100.17,15 102.58,15
E 105,30 105,27.5 105,25 105,22.5 105,20 105,17.5 105,15 102.58,15 100.17,15 97.75,15 97.6,16.1 97.16,16.93 96.51,16.43 95.37,15.71 94.81,15.8 94.19,16.04 94.53,17.28 94.32,18.21 93.54,19.37 93.66,19.73 93.08,19.86 92.37,20.67 92.08,21.19 92.03,21.7 91.83,22.18 91.42,22.77 90.5,22.81 90.59,22.39 90.27,21.84 90,21.97 90,24.64 90,27.32 90,30 92.5,30 95,30 97.5,30 100,30 102.5,30
E 105,45 105,42.5 105,40 105,37.5 105,35 105,32.5 105,30 102.5,30 100,30 97.5,30 95,30 92.5,30 90,30 90,32.5 90,35 90,37.5 90,40 90,42.5 90,45 92.5,45 95,45 97.5,45 100,45 102.5,45
E 105,60 105,57.5 105,55 105,52.5 105,50 105,47.5 105,45 102.5,45 100,45 97.5,45 95,45 92.5,45 90,45 90,47.5 90,50 90,52.5 90,55 90,57.5 90,60 92.5,60 95,60 97.5,60 100,60 102.5,60
E 105,75 105,72.5 105,70 105,67.5 105,65 105,62.5 105,60 102.5,60 100,60 97.5,60 95,60 92.5,60 90,60 90,62.5 90,65 90,67.5 90,70 90,72.5 90,75 92.5,75 95,75 97.5,75 100,75 102.5,75
E 105,77.11 105,75 102.5,75 100,75 97.5,75 95,75 92.5,75 90,75 90,75.57 90.26,75.64 92.9,75.77 93.23,76.05 95.86,76.14 96.68,75.92 98.92,76.45 100.76,76.43 101.04,76.86 101.99,77.29 104.35,77.7 105,77.58 105,77.18 104.71,77.13
E 108.95,15 109.34,13.43 109.2,11.67 108.37,11.01 107.22,10.36 106.41,9.53 105.16,8.6 105,8.88 105,9.73 105.08,9.92 105,9.98 105,12.49 105,15 106.97,15
E 120,30 120,28.21 120,26.41 119.59,25.74 118.66,24.55 117.28,23.62 115.89,22.78 114.76,22.67 114.15,22.22 113.81,22.55 113.24,22.05 111.84,21.55 110.79,21.4 110.44,20.34 109.89,20.28 109.63,21.01 109.86,21.4 108.52,21.72 108.05,21.55 106.72,20.7 105.88,19.75 105.66,19.06 106.43,18 107.36,16.7 108.27,16.08 108.88,15.28 108.95,15 106.97,15 105,15 105,17.5 105,20 105,22.5 105,25 105,27.5 105,30 107.5,30 110,30 112.5,30 115,30 117.5,30
E 120,45 120,42.56 120,40.12 119.64,39.9 119.02,39.25 118.04,39.2 117.53,38.74 118.06,38.06 118.88,37.9 118.91,37.45 119.7,37.16 120,37.35 120,35.78 119.66,35.61 119.15,34.91 120,34.48 120,32.24 120,30 117.5,30 115,30 112.5,30 110,30 107.5,30 105,30 105,32.5 105,35 105,37.5 105,40 105,42.5 105,45 107.5,45 110,45 112.5,45 115,45 117.5,45
E 120,60 120,57.5 120,55 120,52.5 120,50 120,47.5 120,45 117.5,45 115,45 112.5,45 110,45 107.5,45 105,45 105,47.5 105,50 105,52.5 105,55 105,57.5 105,60 107.5,60 110,60 112.5,60 115,60 117.5,60
E 112.63,75 110.15,74.48 109.4,74.18 110.64,74.04 112.12,73.79 113.02,73.98 113.53,73.34 113.97,73.59 115.57,73.75 117.17,73.67 118.78,73.59 119.02,73.12 120,73.09 120,70.47 120,67.85 120,65.23 120,62.62 120,60 117.5,60 115,60 112.5,60 110,60 107.5,60 105,60 105,62.5 105,65 105,67.5 105,70 105,72.5 105,75 107.54,75 110.09,75
E 105,77.11 106.97,76.97 107.24,76.48 108.15,76.72 111.08,76.71 113.33,76.22 114.13,75.85 113.89,75.33 112.78,75.03 112.63,75 110.09,75 107.54,75 105,75 105,77.58 106.07,77.37 105,77.18
E 120,30 121.77,30 122.09,29.83 121.94,29.02 121.68,28.23 121.13,28.14 120.4,27.05 120,26.41 120,28.21
E 120,30 120,32.5 120,35 120,37.5 120,40 120,42.5 120,45 122.5,45 125,45 127.5,45 130,45 132.5,45 135,45 135,43.52 134.87,43.4 133.54,42.81 132.91,42.8 132.28,43.28 130.94,42.55 130.78,42.22 130.4,42.28 129.97,41.94 129.67,41.6 129.71,40.88 129.19,40.66 129.01,40.49 128.63,40.19 127.97,40.03 127.53,39.76 127.5,39.32 127.39,39.21 127.78,39.05 128.35,38.61 129.21,37.43 129.46,36.78 129.47,35.63 129.09,35.08 128.19,34.89 127.39,34.48 126.49,34.39 126.37,34.93 126.56,35.68 126.12,36.73 126.86,36.89 126.17,37.75 125.69,37.94 125.57,37.75 125.28,37.67 125.24,37.86 124.98,37.95 124.71,38.11 124.99,38.55 125.22,38.67 125.13,38.85 125.39,39.39 125.32,39.55 124.74,39.66 124.27,39.93 122.87,39.64 122.13,39.17 121.05,38.9 121.59,39.36 121.38,39.75 122.17,40.42 121.64,40.95 120.77,40.59 120,40.12 120,37.35 120.82,37.87 121.71,37.48 122.36,37.45 122.52,36.93 121.1,36.65 120.64,36.11 120,35.78 120,34.48 120.23,34.36 120.62,33.38 121.23,32.46 121.91,31.69 121.89,30.95 121.26,30.68 121.5,30.14 121.77,30
E 120,45 120,47.5 120,50 120,52.5 120,55 120,57.5 120,60 122.5,60 125,60 127.5,60 130,60 132.5,60 135,60 135,57.5 135,55 135,52.5 135,50 135,47.5 135,45 132.5,45 130,45 127.5,45 125,45 122.5,45
E 120,60 120,62.62 120,65.23 120,67.85 120,70.47 120,73.09 121.6,73.03 123.2,72.97 123.26,73.74 125.38,73.56 126.98,73.57 128.59,73.04 129.05,72.4 128.46,71.98 129.72,71.19 131.29,70.79 132.25,71.84 133.86,71.39 135,71.57 135,68.67 135,65.78 135,62.89 135,60 132.5,60 130,60 127.5,60 125,60 122.5,60
E 135,45 136.69,45 135.52,43.99 135,43.52
E 135,45 135,47.5 135,50 135,52.5 135,55 135,57.5 135,60 137.5,60 140,60 142.5,60 145,60 147.5,60 150,60 150,59.63 149.78,59.66 148.54,59.16 147.02,59.25 145.49,59.34 143.84,59.19 142.2,59.04 140.58,58.06 138.96,57.09 137.04,55.91 135.13,54.73 136.7,54.6 137.19,53.98 138.16,53.76 138.8,54.25 139.9,54.19 141.35,53.09 141.38,52.24 140.6,51.24 140.51,50.05 140.06,48.45 138.55,47 138.22,46.31 136.86,45.14 136.69,45
E 135,60 135,62.89 135,65.78 135,68.67 135,71.57 135.56,71.66 137.5,71.35 138.23,71.63 139.87,71.49 139.15,72.42 140.47,72.85 142.73,72.69 144.98,72.52 147.24,72.36 149.5,72.2 150,71.85 150,68.89 150,65.93 150,62.96 150,60 147.5,60 145,60 142.5,60 140,60 137.5,60
E 150,60 152.5,60 155,60 157.5,60 160,60 162.5,60 165,60 165,59.79 164.88,59.73 163.54,59.87 163.22,59.21 162.02,58.24 162.05,57.84 163.19,57.62 163.06,56.16 162.13,56.12 161.7,55.29 162.12,54.86 160.37,54.34 160.02,53.2 158.53,52.96 158.23,51.94 156.79,51.01 156.42,51.7 155.99,53.16 155.43,55.38 155.91,56.77 156.76,57.36 156.81,57.83 158.36,58.06 160.15,59.31 161.3,60 159.06,60 156.82,60 154.58,60 154.22,59.76 155.04,59.15 152.81,58.88 151.27,58.78 151.34,59.5 150,59.63
E 150,60 150,62.96 150,65.93 150,68.89 150,71.85 150.35,71.61 152.97,70.84 154.99,70.94 157.01,71.03 159,70.87 159.83,70.45 159.71,69.72 160.94,69.44 162.28,69.64 164.05,69.67 165,69.57 165,67.18 165,64.78 165,62.39 165,60 163.15,60 161.3,60 161.87,60.34 163.67,61.14 164.47,62.55 163.26,62.47 162.66,61.64 160.12,60.54 159.3,61.77 156.72,61.43 154.58,60 152.29,60
E 165,60 167.71,60 170.43,60 170.33,59.88 170.09,60 168.54,60 167,60 166.3,59.79 166.04,60 165.48,60 165,59.79
E 165,60 165,62.39 165,64.78 165,67.18 165,69.57 165.94,69.47 167.84,69.58 169.58,68.69 170.82,69.01 170.01,69.65 170.45,70.1 172.05,69.96 173.64,69.82 175.72,69.88 178.6,69.4 180,68.96 180,66.97 180,64.98 179.99,64.97 178.71,64.53 177.41,64.61 178.31,64.08 178.91,63.25 179.37,62.98 179.49,62.57 179.23,62.3 177.36,62.52 174.57,61.77 173.68,61.65 172.15,60.95 170.7,60.34 170.43,60 170.09,60 168.9,60.57 167,60 166.04,60 165.84,60.16 165.48,60
A -93.84,77.52 -94.3,77.49 -96.17,77.56 -96.44,77.83 -94.42,77.82 -93.72,77.63
A -110.19,77.7 -112.05,77.41 -113.53,77.73 -112.72,78.05 -111.26,78.15 -109.85,78
E 24.72,77.85 22.49,77.44 20.73,77.68 21.42,77.94 20.81,78.25 22.88,78.45 23.28,78.08
A -109.66,78.6 -110.88,78.41 -112.54,78.41 -112.53,78.55 -111.5,78.85 -110.96,78.8
A -95.83,78.06 -97.31,77.85 -98.12,78.08 -98.55,78.46 -98.63,78.87 -97.34,78.83 -96.75,78.77 -95.56,78.42
A -105,78.38 -105.18,78.38 -105,78.43 -105,78.83 -105.42,78.92 -105.49,79.3 -105,79.27
A -100.06,78.32 -99.67,77.91 -101.3,78.02 -102.95,78.34 -105,78.38 -105,78.43 -104.21,78.68 -105,78.83 -105,79.27 -103.53,79.17 -100.83,78.8
E 105,78.3 102.22,78.11 99.44,77.92 101.26,79.23 102.09,79.35 102.84,79.28 105,78.8
E 105.08,78.31 105,78.3 105,78.8 105.37,78.71
E 15,77.03 13.76,77.38 14.67,77.74 13.17,78.02 11.22,78.87 10.44,79.65 13.17,80.01 13.72,79.66 15,79.67
E 18.25,79.7 19.9,79.33 21.54,78.96 19.03,78.56 18.47,77.83 17.59,77.64 17.12,76.81 15.91,76.77 15,77.03 15,79.67 15.14,79.67 15.52,80.02 16.99,80.05
E 25.45,80.41 27.41,80.06 25.92,79.52 23.02,79.4 20.08,79.57 19.9,79.84 18.46,79.86 17.37,80.32 18.91,80.46 20.46,80.6 21.91,80.36 22.92,80.66
E 45,80.59 44.85,80.59 45,80.6
E 51.14,80.55 49.79,80.42 48.89,80.34 48.75,80.18 47.59,80.01 46.5,80.25 47.07,80.56 45,80.59 45,80.6 46.8,80.77 48.32,80.78 48.52,80.51 49.1,80.75 50.04,80.92 51.52,80.7
E 99.94,78.88 97.76,78.76 94.97,79.04 93.31,79.43 92.55,80.14 91.18,80.34 93.78,81.02 95.94,81.25 97.88,80.75 100.19,79.78
A -90,78.25 -90.8,78.22 -92.88,78.34 -93.95,78.75 -93.94,79.11 -93.15,79.38 -94.97,79.37 -96.08,79.71 -96.71,80.16 -96.02,80.6 -95.32,80.91 -94.3,80.98 -94.74,81.21 -92.41,81.26 -91.13,80.72 -90,80.58
A -87.02,79.66 -85.81,79.34 -87.19,79.04 -89.04,78.29 -90,78.25 -90,80.58 -89.45,80.51 -87.81,80.32
A -90,81.16 -90.2,81.26 -91.37,81.55 -91.59,81.89 -90.1,82.08 -90,82.09
A -75,79.39 -76.91,79.32 -75.53,79.2 -76.22,79.02 -75.39,78.53 -76.34,78.18 -77.89,77.9 -78.36,77.51 -79.76,77.21 -79.62,76.98 -77.91,77.02 -77.89,76.78 -80.56,76.18 -83.17,76.45 -86.11,76.3 -87.6,76.42 -89.49,76.47 -89.62,76.95 -87.77,77.18 -88.26,77.9 -87.65,77.97 -84.98,77.54 -86.34,78.18 -87.96,78.37 -87.15,78.76 -85.38,79 -85.09,79.35 -86.51,79.74 -86.93,80.25 -84.2,80.21 -83.41,80.1 -81.85,80.46 -84.1,80.58 -85.85,80.55 -87.6,80.52 -89.37,80.86 -90,81.16 -90,82.09 -88.93,82.12 -86.97,82.28 -85.5,82.65 -84.26,82.6 -83.18,82.32 -82.42,82.86 -81.1,83.02 -79.31,83.13 -77.78,83.15 -76.25,83.17 -75.72,83.06 -75,83.11 -75,81.25
A -68.5,83.11 -65.83,83.03 -63.68,82.9 -61.85,82.63 -61.89,82.36 -64.33,81.93 -66.75,81.73 -67.66,81.5 -65.48,81.51 -67.84,80.9 -69.47,80.62 -71.18,79.8 -73.24,79.63 -73.88,79.43 -75,79.39 -75,81.25 -75,83.11 -72.83,83.23 -70.67,83.17
G -60,75.83 -61.27,76.1 -63.39,76.18 -66.06,76.13 -68.5,76.06 -69.66,76.38 -71.4,77.01 -68.78,77.32 -66.76,77.38 -68.9,77.51 -71.04,77.64 -73.3,78.04 -73.16,78.43 -71.27,78.67 -69.37,78.91 -67.54,79.15 -65.71,79.39 -65.32,79.76 -68.02,80.12 -67.15,80.52 -65.42,80.86 -63.69,81.21 -62.23,81.32 -62.65,81.77 -60.28,82.03 -60,82.05 -60,79.97 -60,77.9
G -45,75 -45,72.03 -45,69.06 -45,66.09 -45,63.12 -45,60.15 -46.26,60.85 -48.26,60.86 -49.23,61.41 -49.9,62.38 -51.63,63.63 -52.14,64.28 -52.28,65.18 -53.66,66.1 -53.3,66.84 -53.97,67.19 -52.98,68.36 -51.48,68.73 -51.08,69.15 -50.87,69.93 -52.01,69.57 -52.56,69.43 -53.46,69.28 -54.68,69.61 -54.75,70.29 -54.36,70.82 -53.43,70.84 -51.39,70.57 -53.11,71.2 -54,71.55 -55,71.41 -55.83,71.65 -54.72,72.59 -55.33,72.96 -56.12,73.65 -57.32,74.71 -58.27,75 -55.62,75 -52.96,75 -50.31,75 -47.65,75
G -45,75 -47.65,75 -50.31,75 -52.96,75 -55.62,75 -58.27,75 -58.6,75.1 -58.59,75.52 -60,75.83 -60,77.9 -60,79.97 -60,82.05 -57.21,82.19 -55.67,82.2 -54.13,82.2 -53.04,81.89 -50.39,82.44 -48,82.06 -46.6,81.99 -45,81.74 -45,81.77 -46.9,82.2 -46.76,82.63 -45,82.94 -45,80.29 -45,77.65
G -30,75 -30,72.73 -30,70.47 -30,68.2 -30.67,68.13 -31.78,68.12 -32.81,67.74 -34.2,66.68 -36.35,65.98 -37.04,65.94 -38.38,65.69 -39.81,65.46 -40.67,64.84 -40.68,64.14 -41.19,63.48 -42.82,62.68 -42.42,61.9 -42.87,61.07 -43.38,60.1 -44.79,60.04 -45,60.15 -45,63.12 -45,66.09 -45,69.06 -45,72.03 -45,75 -42.5,75 -40,75 -37.5,75 -35,75 -32.5,75
G -30,83.57 -30,82.23 -31.9,82.2 -31.4,82.02 -30,82.07 -30,79.71 -30,77.36 -30,75 -32.5,75 -35,75 -37.5,75 -40,75 -42.5,75 -45,75 -45,77.25 -45,79.49 -45,81.74 -44.52,81.66 -45,81.77 -45,82.94 -43.41,83.23 -41.65,83.2 -39.9,83.18 -38.62,83.55 -36.86,83.6 -35.09,83.65 -32.54,83.61
G -30,75 -27.61,75 -25.22,75 -22.83,75 -20.43,75 -19.37,74.3 -21.59,74.22 -20.43,73.82 -20.76,73.46 -22.17,73.31 -23.57,73.31 -22.31,72.63 -22.3,72.18 -24.28,72.6 -24.79,72.33 -23.44,72.08 -22.13,71.47 -21.75,70.66 -23.54,70.47 -24.31,70.86 -25.54,71.43 -25.2,70.75 -26.36,70.23 -23.73,70.18 -22.35,70.13 -25.03,69.26 -27.75,68.47 -30,68.2 -30,70.47 -30,72.73
G -30,75 -30,77.86 -30,80.71 -30,83.57 -27.1,83.52 -25.02,83.26 -22.93,82.99 -20.85,82.73 -22.69,82.34 -24.6,82.32 -26.52,82.3 -28.26,82.27 -30,82.23 -30,82.07 -27.86,82.13 -26.35,81.96 -24.84,81.79 -22.9,82.09 -22.07,81.73 -23.17,81.15 -20.62,81.52 -18.2,81.72 -15.77,81.91 -15,81.86 -15,80.8 -16.29,80.58 -16.85,80.35 -18.45,80.26 -20.05,80.18 -17.73,80.13 -18.9,79.4 -19.7,78.75 -19.67,77.64 -18.47,76.99 -20.04,76.94 -21.68,76.63 -19.83,76.1 -19.6,75.25 -20.67,75.16 -20.43,75 -22.83,75 -25.22,75 -27.61,75
G -15,81.86 -12.77,81.72 -12.21,81.29 -15,80.8`;
  /*WORLD_LAND_END*/
})();
