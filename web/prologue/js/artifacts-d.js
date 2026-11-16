// Windows written here first (they were never Swift views): Cinématok (1902, Méliès's film as a feed of short
// videos) and the Mother of all Demos (1968: Engelbart's editor, a second person's pointer in it, and his face
// in a small picture in its corner).
(function () {
  const P = window.P, { V, H, T, Sym, Spacer, div } = P;
  const smooth = P.smooth;
  P.x = P.x || {}; P.artifactMeta = P.artifactMeta || {}; P.artifacts = P.artifacts || {}; P.views = P.views || {};
  const mix = (a, b, k) => a + (b - a) * k;
  const full = { width: '100%', height: '100%' };
  /// The height of a window's title bar: a window's content is its size less this (scenes.js).
  const BAR = 22;

  // ---- Cinématok: A Trip to the Moon, 1902

  // The film's frames, in one picture (Resources/Prologue/melies-moon.jpg): the Moon coming closer, then the
  // rocket in its eye. 30 frames of 3:4, six to a row; the rocket lands at `HIT`.
  const FILM = { key: 'melies-moon', columns: 6, rows: 5, frames: 30, hit: 18 };
  const COMMENTS = [
    ['@lumiere.freres', 'ok but ours had a real train'],
    ['@jules.verne', 'this seems familiar'],
    ['@thomas.edison', 'reposting this (without asking)'],
    ['@the.moon', 'my EYE'],
  ];
  /// One frame of the film, filling its box.
  const filmFrame = (n, style) => {
    const c = n % FILM.columns, r = Math.floor(n / FILM.columns);
    return P.el('div', { class: 'img', 'data-img': FILM.key, style: Object.assign({
      backgroundImage: `url("${P.asset('img/' + FILM.key + '.jpg')}")`, backgroundRepeat: 'no-repeat',
      backgroundSize: `${FILM.columns * 100}% ${FILM.rows * 100}%`,
      backgroundPosition: `${(c / (FILM.columns - 1)) * 100}% ${(r / (FILM.rows - 1)) * 100}%`,
    }, style) });
  };
  P.artifacts.cinematok = (a, t) => {
    const W = a.size[0], Hh = a.size[1] - BAR;
    const white = (o = 1) => P.white(1, o);
    const from = 0.06, to = 0.94;
    const u = Math.min(1, Math.max(0, (t - from) / (to - from)));
    const n = Math.min(FILM.frames - 1, Math.floor(u * FILM.frames));
    const hitAt = from + ((to - from) * FILM.hit) / FILM.frames;
    // (`a.again`: after its first showing, stopped at its end with the heart it was given.)
    const again = !!a.again, liked = again || t >= hitAt + 0.02;
    const tabs = 46;
    const fh = (W * 4) / 3, top = Math.max(0, (Hh - tabs - fh) / 2 - 6);
    const shadow = '0 1px 2px rgba(0,0,0,0.6)';
    const text = (s, o = {}) => T(s, Object.assign({ size: 11.5, color: white() }, o, { style: Object.assign({ textShadow: shadow }, o.style) }));
    // The rail on the right: who made it, then the buttons with their counts.
    const likes = again ? 1903 : Math.round(1902 * smooth(t, from, to)) + (liked ? 1 : 0);
    const button = (symbol, label, o = {}) => V({ spacing: 3 },
      Sym(symbol, { size: 23, color: o.color || white(), style: Object.assign({ filter: 'drop-shadow(0 1px 2px rgba(0,0,0,0.5))' }, o.style) }),
      text(label, { size: 10, weight: 'semibold', nowrap: true }));
    const avatar = div({ width: 40, height: 40, borderRadius: '50%', background: '#f4efe3', border: '1.5px solid #fff', position: 'relative', flex: 'none', display: 'flex', alignItems: 'center', justifyContent: 'center', marginBottom: 6 },
      Sym('moon.stars.fill', { size: 18, color: '#1b1b20' }),
      div({ position: 'absolute', left: 11, bottom: -8, width: 16, height: 16, borderRadius: '50%', background: 'rgb(254, 44, 85)', display: 'flex', alignItems: 'center', justifyContent: 'center' },
        Sym('plus', { size: 9, weight: 'bold', color: '#fff' })));
    const disc = div({ width: 30, height: 30, borderRadius: '50%', flex: 'none', transform: `rotate(${Math.round(t * 720)}deg)`,
      background: 'conic-gradient(#2a2a2e, #55555c, #2a2a2e, #55555c, #2a2a2e)', border: '5px solid #18181b', boxSizing: 'border-box' });
    const rail = V({ spacing: 13, style: { position: 'absolute', right: 8, bottom: tabs + 12 } },
      avatar,
      button('heart.fill', likes.toLocaleString('en-US'), { color: liked ? 'rgb(254, 44, 85)' : white(), style: { transform: `scale(${again ? 1 : 1 + 0.35 * smooth(t, hitAt + 0.02, hitAt + 0.04) * (1 - smooth(t, hitAt + 0.04, hitAt + 0.08))})` } }),
      button('message.fill', String(COMMENTS.filter((c, k) => t >= 0.16 + 0.19 * k).length)),
      button('bookmark.fill', '66'),
      button('arrowshape.turn.up.left.fill', 'Share', { style: { transform: 'scaleX(-1)' } }),
      disc);
    // What people are saying, one at a time, above the caption.
    const said = COMMENTS.map(([who, what], k) => {
      const at = 0.16 + 0.19 * k, shown = smooth(t, at, at + 0.03) * (1 - smooth(t, at + 0.17, at + 0.2));
      return div({ position: 'absolute', left: 10, bottom: tabs + 96, maxWidth: W - 80, padding: '5px 9px', borderRadius: 13, background: 'rgba(0,0,0,0.45)', opacity: shown, transform: `translateY(${8 * (1 - shown)}px)` },
        T([P.el('span', { style: { fontWeight: 600, color: white(0.75) } }, who + '  '), what], { size: 10.5, color: white() }));
    });
    const caption = V({ align: 'leading', spacing: 4, style: { position: 'absolute', left: 10, right: 64, bottom: tabs + 10 } },
      H({ spacing: 4 }, text('@georges.melies', { size: 12.5, weight: 'semibold', nowrap: true }), Sym('checkmark.seal.fill', { size: 10, color: 'rgb(32, 213, 236)' }),
        text('· Star Film · Montreuil', { size: 10, color: white(0.75), nowrap: true })),
      text('Le Voyage dans la Lune (1902) 🌕🚀 all practical effects. the Moon is fine'),
      text('#cinéma #trucage #moon #fyp #pourtoi', { weight: 'semibold' }),
      text('♫ original sound: none (silent film; bring a pianist)', { size: 10.5, lineLimit: 1 }));
    // The heart a double tap leaves, as the rocket lands.
    const pop = again ? 0 : smooth(t, hitAt, hitAt + 0.03) * (1 - smooth(t, hitAt + 0.07, hitAt + 0.12));
    const heart = Sym('heart.fill', { size: 78, color: 'rgb(254, 44, 85)', style: { position: 'absolute', left: W / 2 - 44, top: top + fh / 2 - 36, opacity: pop, transform: `scale(${0.6 + 0.5 * pop}) rotate(-12deg)`, filter: 'drop-shadow(0 2px 8px rgba(0,0,0,0.5))' } });
    const tab = (symbol, label, on) => V({ spacing: 2, style: { flex: '1 1 0' } }, Sym(symbol, { size: 15, color: white(on ? 1 : 0.6) }), T(label, { size: 9, color: white(on ? 1 : 0.6), nowrap: true }));
    const plus = div({ flex: '1 1 0', display: 'flex', justifyContent: 'center' },
      div({ width: 38, height: 25, borderRadius: 8, background: '#fff', boxShadow: '-3px 0 0 rgb(32, 213, 236), 3px 0 0 rgb(254, 44, 85)', display: 'flex', alignItems: 'center', justifyContent: 'center' },
        Sym('plus', { size: 12, weight: 'bold', color: '#000' })));
    return div(Object.assign({ position: 'relative', background: '#000', overflow: 'hidden', color: '#fff' }, full),
      // (The same frame behind, out of focus, where the picture doesn't reach.)
      filmFrame(n, { position: 'absolute', left: -30, top: -30, right: -30, bottom: tabs - 30, filter: 'blur(18px) brightness(0.55)' }),
      // (Its top and bottom fade into the copy behind: the bottom edge was a hard line through the middle of the caption.)
      filmFrame(n, { position: 'absolute', left: 0, top, width: W, height: fh,
        maskImage: 'linear-gradient(180deg, transparent 0, #000 22px, #000 calc(100% - 96px), transparent 100%)', webkitMaskImage: 'linear-gradient(180deg, transparent 0, #000 22px, #000 calc(100% - 96px), transparent 100%)' }),
      div({ position: 'absolute', left: 0, right: 0, bottom: tabs, height: 190, background: 'linear-gradient(180deg, rgba(0,0,0,0), rgba(0,0,0,0.7))' }),
      div({ position: 'absolute', left: 0, right: 0, top: 0, height: 70, background: 'linear-gradient(180deg, rgba(0,0,0,0.5), rgba(0,0,0,0))' }),
      H({ spacing: 14, style: { position: 'absolute', left: 0, right: 0, top: 10, justifyContent: 'center' } },
        text('Following', { size: 13, weight: 'semibold', color: white(0.65), nowrap: true }),
        V({ spacing: 3 }, text('For You', { size: 13, weight: 'bold', nowrap: true }), div({ width: 22, height: 2, borderRadius: 1, background: '#fff' }))),
      Sym('magnifyingglass', { size: 15, color: white(), style: { position: 'absolute', right: 12, top: 11 } }),
      T('Cinématok', { size: 10, weight: 'bold', color: white(0.8), style: { position: 'absolute', left: 12, top: 12, letterSpacing: 0.3 } }),
      heart, said, caption, rail,
      // How far through it is.
      div({ position: 'absolute', left: 0, bottom: tabs, height: 2, width: `${u * 100}%`, background: white(0.85) }),
      H({ spacing: 0, style: { position: 'absolute', left: 0, right: 0, bottom: 0, height: tabs, background: '#000', padding: '0 4px' } },
        tab('house.fill', 'Home', true), tab('person.2.fill', 'Friends', false), plus, tab('message.fill', 'Inbox', false), tab('person.fill', 'Profile', false)));
  };
  P.views.cinematok = (t) => P.artifacts.cinematok({ size: [330, 560] }, t);

  // ---- The Mother of all Demos, 1968

  // NLS as the audience saw it: a list of statements in an outline, in capitals, white on black. Engelbart
  // (the desktop's cursor is his) points at a statement and adds one under it, then folds a branch away and
  // back; Paxton, thirty miles off in Menlo Park, comes in with a pointer of his own and adds another.
  const NLS = (P.x.NLS = {});
  const FONT = 'Menlo, Monaco, "SF Mono", monospace', SIZE = 12.5, LINE = 19, LEFT = 22, TOP = 54;
  const SIZE_NLS = [560, 420];
  let advance = null;
  const charWidth = () => advance || (advance = P.textWidth('M'.repeat(40), SIZE, 'regular', FONT) / 40 || SIZE * 0.602);
  // When things happen (as shares of the event).
  const AT = { point: 0.15, type: [0.18, 0.32], fold: 0.44, unfold: 0.56, enter: 0.5, hisPoint: 0.7, hisType: [0.73, 0.9], leave: 0.95 };
  const typed = (text, [from, to], t) => text.slice(0, Math.round(text.length * Math.min(1, Math.max(0, (t - from) / (to - from)))));
  /// The statements on screen at `t`: [{id, level, number, text, by: who is typing it now}].
  const statements = (t) => {
    const folded = t >= AT.fold && t < AT.unfold, his = t >= AT.hisType[0];
    const rows = [
      { id: 'list', level: 0, number: '', text: 'SHOPPING LIST' },
      { id: 'produce', level: 0, number: '1', text: 'PRODUCE' },
      { id: 'carrots', level: 1, number: '1A', text: 'CARROTS' },
      { id: 'bananas', level: 1, number: '1B', text: 'BANANAS' },
      t >= AT.type[0] && { id: 'skinless', level: 2, number: '1B1', text: typed('SKINLESS', AT.type, t), by: t < AT.type[1] + 0.03 ? 'doug' : null },
      { id: 'oranges', level: 1, number: '1C', text: 'ORANGES' },
      { id: 'apples', level: 1, number: '1D', text: 'APPLES' },
      { id: 'canned', level: 0, number: '2', text: 'CANNED' },
      !folded && { id: 'bean', level: 1, number: '2A', text: 'BEAN SOUP' },
      !folded && { id: 'tomato', level: 1, number: '2B', text: 'TOMATO SOUP' },
      { id: 'sundries', level: 0, number: '3', text: 'SUNDRIES' },
      { id: 'towels', level: 1, number: '3A', text: 'PAPER TOWELS' },
      { id: 'aspirin', level: 1, number: '3B', text: 'ASPIRIN' },
      his && { id: 'noodles', level: 1, number: '3C', text: typed('NOODLES (ELBOW KIND)', AT.hisType, t), by: t < AT.hisType[1] + 0.03 ? 'bill' : null },
      { id: 'tape', level: 1, number: his ? '3D' : '3C', text: 'SCOTCH TAPE' },
    ];
    return rows.filter(Boolean);
  };
  const column = (row) => row.level * 4 + 5;
  /// Where a statement's text is at `t`, in the window's content: the point `along` (0…1) of its text.
  const spotOf = (id, t, along) => {
    const rows = statements(t), k = rows.findIndex((r) => r.id === id), row = rows[k];
    return { x: LEFT + (column(row) + row.text.length * along) * charWidth(), y: TOP + k * LINE + LINE * 0.62 };
  };
  /// Engelbart's clicks: [{t, at}], and where his pointer is at `t` (in the window's content, title bar excluded).
  Object.defineProperty(NLS, 'clicks', { get: () => [
    { t: AT.point, at: spotOf('bananas', AT.point - 0.01, 0.5) },
    { t: AT.fold, at: spotOf('canned', AT.fold - 0.01, 0.5) },
    { t: AT.unfold, at: spotOf('canned', AT.fold - 0.01, 0.5) },
  ] });
  NLS.size = SIZE_NLS;
  NLS.pointer = (t) => {
    const rest = { x: SIZE_NLS[0] * 0.64, y: (SIZE_NLS[1] - BAR) * 0.86 }, aside = { x: SIZE_NLS[0] * 0.78, y: (SIZE_NLS[1] - BAR) * 0.3 };
    const [a, b] = NLS.clicks.map((c) => c.at);
    let p = rest;
    for (const [to, from, until] of [[a, 0.05, 0.14], [b, 0.35, 0.43], [aside, 0.6, 0.67]]) {
      const k = smooth(t, from, until);
      p = { x: mix(p.x, to.x, k), y: mix(p.y, to.y, k) };
    }
    return p;
  };
  // His face, as the hall saw it beside the text: a small picture over the editor's lower right corner.
  const FACE = { width: 132, height: 168, right: LEFT, bottom: 40, frames: 8 };
  const face = (t) => {
    const open = smooth(t, 0.02, 0.08) * (1 - smooth(t, 0.95, 1));
    const step = Math.floor(t * 110) % (2 * FACE.frames - 2), frame = step < FACE.frames ? step : 2 * FACE.frames - 2 - step;
    return div({ position: 'absolute', right: FACE.right, bottom: FACE.bottom, width: FACE.width, height: FACE.height, borderRadius: 7, overflow: 'hidden', background: '#000',
      boxShadow: `0 0 0 1px ${P.rgb(0.84, 0.96, 0.88, 0.35)}, 0 6px 18px rgba(0,0,0,0.6)`, opacity: open, transform: `scale(${0.9 + 0.1 * open})`, transformOrigin: '100% 100%' },
      // (Eight frames of him talking, from the recording, side by side in one picture: forwards, then back.)
      div({ position: 'absolute', left: 0, top: 0, width: '100%', height: '100%', filter: 'grayscale(1) contrast(1.08)', backgroundImage: `url("${P.asset('img/engelbart-frames.jpg')}")`,
        backgroundSize: `${FACE.frames * 100}% 100%`, backgroundRepeat: 'no-repeat', backgroundPosition: `${(frame / (FACE.frames - 1)) * 100}% 0` }),
      div({ position: 'absolute', left: 0, right: 0, bottom: 0, height: 56, background: 'linear-gradient(180deg, rgba(0,0,0,0), rgba(0,0,0,0.8))' }),
      H({ spacing: 4, style: { position: 'absolute', left: 6, top: 6, padding: '1px 6px', borderRadius: 4, background: 'rgb(225, 40, 40)' } },
        div({ width: 5, height: 5, borderRadius: '50%', background: '#fff', flex: 'none' }), T('LIVE', { size: 8.5, weight: 'bold', color: '#fff' })),
      V({ align: 'leading', spacing: 0, style: { position: 'absolute', left: 8, right: 8, bottom: 6 } },
        T('Doug Engelbart', { size: 10.5, weight: 'semibold', color: '#fff', nowrap: true }),
        T('Brooks Hall, San Francisco', { size: 8.5, color: P.white(1, 0.75), nowrap: true })));
  };
  P.artifacts.nlsDemo = (a, t) => {
    const W = a.size[0], Hh = a.size[1] - BAR, cw = charWidth();
    const glow = P.rgb(0.84, 0.96, 0.88), amber = P.rgb(1, 0.74, 0.3);
    const mono = (s, o = {}) => P.el('div', { style: Object.assign({ position: 'absolute', font: `${o.weight || 400} ${o.size || SIZE}px ${FONT}`, lineHeight: LINE + 'px', height: LINE, whiteSpace: 'pre',
      color: o.color || glow, textShadow: `0 0 5px ${o.shadow || P.rgb(0.6, 1, 0.75, 0.45)}` }, o.style) }, s);
    const rows = statements(t);
    const lit = { bananas: t >= AT.point && t < AT.type[1] + 0.03 ? glow : null, canned: t >= AT.fold && t < AT.unfold + 0.05 ? glow : null, aspirin: t >= AT.hisPoint && t < AT.hisType[1] + 0.03 ? amber : null };
    const body = rows.map((row, k) => {
      const y = TOP + k * LINE, x = LEFT + column(row) * cw, colour = row.by === 'bill' || (row.id === 'noodles' && t < AT.hisType[1] + 0.03) ? amber : glow;
      const out = [];
      if (row.number) out.push(mono(row.number, { color: P.rgb(0.84, 0.96, 0.88, 0.55), style: { left: LEFT + row.level * 4 * cw, top: y } }));
      // (A statement that's been pointed at shows in reverse, as a selection did.)
      if (lit[row.id]) out.push(div({ position: 'absolute', left: x - 2, top: y + 2, width: row.text.length * cw + 4, height: LINE - 3, background: lit[row.id] }));
      out.push(mono(row.text, { color: lit[row.id] ? '#06100a' : colour, shadow: lit[row.id] ? 'transparent' : undefined, weight: row.id === 'list' ? 700 : 400, style: { left: x, top: y } }));
      if (row.by) out.push(div({ position: 'absolute', left: x + row.text.length * cw + 1, top: y + 3, width: cw - 1, height: LINE - 5, background: colour, boxShadow: `0 0 6px ${colour}` }));
      return out;
    });
    const command = t < AT.point ? '' : t < AT.fold ? 'INSERT STATEMENT  AFTER 1B' : t < AT.unfold ? 'SET VIEW  BRANCH 2: ONE LEVEL' : t < AT.hisPoint ? 'SET VIEW  BRANCH 2: ALL LEVELS' : 'INSERT STATEMENT  AFTER 3B';
    // Paxton's pointer: in from the right, to the end of the statement he adds to, and away at the end.
    const here = smooth(t, AT.enter, AT.enter + 0.04) * (1 - smooth(t, AT.leave, AT.leave + 0.04));
    const target = spotOf('aspirin', AT.hisPoint - 0.01, 0.6), k = smooth(t, AT.enter + 0.02, AT.hisPoint - 0.03), away = smooth(t, AT.hisType[0] - 0.01, AT.hisType[0] + 0.06);
    const px = mix(mix(W + 20, target.x, k), target.x + 150, away), py = mix(mix(Hh * 0.9, target.y, k), target.y + 8, away);
    const click = (t - AT.hisPoint) / 0.08;
    const bill = div({ position: 'absolute', left: 0, top: 0, opacity: here, pointerEvents: 'none' },
      click > 0 && click < 1 && div({ position: 'absolute', left: px - (5 + 20 * click), top: py - (5 + 20 * click), width: 2 * (5 + 20 * click), height: 2 * (5 + 20 * click), borderRadius: '50%', border: `1.5px solid ${amber}`, opacity: 1 - click, boxSizing: 'border-box' }),
      // (NLS called a pointer a "bug": a mark that points up at what it's on.)
      P.el('div', { style: { position: 'absolute', left: px - 6, top: py - 1, width: 0, height: 0, borderLeft: '6px solid transparent', borderRight: '6px solid transparent', borderBottom: `13px solid ${amber}`, filter: `drop-shadow(0 0 4px ${amber})` } }),
      mono('PAXTON', { size: 9, weight: 700, color: '#201400', shadow: 'transparent', style: { left: px + 9, top: py + 9, height: 13, lineHeight: '13px', padding: '0 4px', background: amber, borderRadius: 2 } }));
    return div(Object.assign({ position: 'relative', background: '#060908', overflow: 'hidden' }, full),
      mono('NLS', { weight: 700, style: { left: LEFT, top: 12 } }),
      mono(command, { style: { left: LEFT + 6 * cw, top: 12 } }),
      mono('SRI ARC · 9 DEC 1968', { size: 9.5, color: P.rgb(0.84, 0.96, 0.88, 0.5), style: { right: LEFT, top: 12 } }),
      div({ position: 'absolute', left: LEFT, right: LEFT, top: 38, height: 1, background: P.rgb(0.84, 0.96, 0.88, 0.25) }),
      body,
      div({ position: 'absolute', left: LEFT, right: LEFT, bottom: 32, height: 1, background: P.rgb(0.84, 0.96, 0.88, 0.25) }),
      mono('▲ ENGELBART · SAN FRANCISCO', { size: 9.5, color: P.rgb(0.84, 0.96, 0.88, 0.7), style: { left: LEFT, bottom: 8 } }),
      mono('▲ PAXTON · MENLO PARK', { size: 9.5, color: amber, shadow: P.rgb(1, 0.74, 0.3, 0.4), style: { right: LEFT, bottom: 8, opacity: smooth(t, AT.enter, AT.enter + 0.04) } }),
      face(t),
      bill,
      // (The lines of the picture tube: over his picture too.)
      div({ position: 'absolute', left: 0, top: 0, right: 0, bottom: 0, pointerEvents: 'none', background: 'repeating-linear-gradient(180deg, rgba(0,0,0,0) 0 2px, rgba(0,0,0,0.22) 2px 3px)' }));
  };
  P.views.nlsDemo = (t) => P.artifacts.nlsDemo({ size: SIZE_NLS }, t);

  // ---- Hamlet, with the spelling checker on (~1600)

  // A text editor with a play in it. Words first recorded in Hamlet are underlined in red, as any word the
  // dictionary hasn't met is; he types one more line, then right-clicks each and picks Learn Spelling.
  const SP = (P.x.Spellcheck = {});
  const SP_SIZE = [520, 400], SP_FONT = '"Iowan Old Style", "Hoefler Text", Georgia, serif', SP_PT = 16, SP_LINE = 25, SP_LEFT = 34, SP_TOP = 62;
  // [line, the new word in it (or null), where in the play]. The last is typed as you watch.
  const SP_LINES = [
    ['And now no soil nor cautel doth besmirch', 'besmirch', '1.3'],
    ['The virtue of his will.', null, ''],
    ['', null, ''],
    ['The flash and outbreak of a fiery mind,', 'outbreak', '2.1'],
    ['', null, ''],
    ['And reason panders will.', 'panders', '3.4'],
    ['', null, ''],
    ["Nay, an thou'lt mouth, I'll rant as well as thou.", 'rant', '5.1'],
  ];
  const SP_AT = { type: [0.05, 0.3], menu: 0.44, learn: 0.58, others: { outbreak: 0.68, panders: 0.76, rant: 0.84 } };
  const spWidth = (text) => P.textWidth(text, SP_PT, 'regular', SP_FONT);
  /// The middle of a new word, and its left and right ends, in the window's content.
  const spWord = (word) => {
    const k = SP_LINES.findIndex((l) => l[1] === word), line = SP_LINES[k][0], at = line.indexOf(word);
    const x0 = SP_LEFT + spWidth(line.slice(0, at)), x1 = x0 + spWidth(word);
    return { x: (x0 + x1) / 2, y: SP_TOP + k * SP_LINE + SP_LINE * 0.55, x0, x1, top: SP_TOP + k * SP_LINE };
  };
  const SP_MENU = { width: 176, row: 22, pad: 5, items: ['No Guesses Found', null, 'Ignore Spelling', 'Learn Spelling', null, 'Look Up “besmirch”', null, 'Cut', 'Copy', 'Paste'] };
  /// The menu's corner, and the middle of its Learn Spelling row.
  const spMenu = () => {
    const w = spWord('besmirch'), x = w.x + 4, y = w.y + 6;
    let dy = SP_MENU.pad, learn = 0;
    for (const item of SP_MENU.items) { if (item === 'Learn Spelling') learn = dy + SP_MENU.row / 2; dy += item === null ? 11 : SP_MENU.row; }
    return { x, y, height: dy + SP_MENU.pad, learn: { x: x + 128, y: y + learn + 2 } };
  };
  Object.defineProperty(SP, 'clicks', { get: () => [
    { t: SP_AT.menu, at: spWord('besmirch') }, { t: SP_AT.learn, at: spMenu().learn },
    ...Object.keys(SP_AT.others).map((w) => ({ t: SP_AT.others[w], at: spWord(w) })),
  ] });
  SP.size = SP_SIZE;
  SP.pointer = (t) => {
    const rest = { x: SP_SIZE[0] * 0.88, y: (SP_SIZE[1] - BAR) * 0.8 };
    let p = rest;
    const stops = SP.clicks.map((c, n) => [c.at, n === 0 ? c.t - 0.1 : c.t - 0.07, c.t - 0.015]).concat([[rest, 0.88, 0.95]]);
    for (const [to, from, until] of stops) { const k = smooth(t, from, until); p = { x: mix(p.x, to.x, k), y: mix(p.y, to.y, k) }; }
    return p;
  };
  P.artifacts.spellcheck = (a, t) => {
    const W = a.size[0], Hh = a.size[1] - BAR;
    const ink = (o = 1) => P.rgb(0.1, 0.1, 0.12, o);
    const learned = (word) => t >= (word === 'besmirch' ? SP_AT.learn : SP_AT.others[word]);
    const lastTyped = typed(SP_LINES[SP_LINES.length - 1][0], SP_AT.type, t), typing = t >= SP_AT.type[0] && t < SP_AT.type[1] + 0.03;
    const lines = SP_LINES.map(([whole, word, where], k) => {
      const text = k === SP_LINES.length - 1 ? lastTyped : whole;
      const at = word ? text.indexOf(word) : -1;
      // (Underlined once the whole word is there and until it's learned: a wavy red line, as the system draws.)
      const parts = at >= 0 && !learned(word)
        ? [text.slice(0, at), P.el('span', { style: { textDecoration: 'underline wavy rgb(255, 59, 48)', webkitTextDecoration: 'underline wavy rgb(255, 59, 48)', textDecorationThickness: '1.5px', textUnderlineOffset: '3px', textDecorationSkipInk: 'none' } }, word), text.slice(at + word.length)]
        : [text];
      const out = [P.el('div', { style: { position: 'absolute', left: SP_LEFT, top: SP_TOP + k * SP_LINE, font: `${SP_PT}px ${SP_FONT}`, lineHeight: SP_LINE + 'px', height: SP_LINE, whiteSpace: 'pre', color: ink() } }, parts)];
      if (where && (k < SP_LINES.length - 1 || lastTyped === whole)) out.push(T(where, { size: 9.5, color: ink(0.3), digits: true, style: { position: 'absolute', right: 20, top: SP_TOP + k * SP_LINE + 7 } }));
      if (k === SP_LINES.length - 1 && typing) out.push(div({ position: 'absolute', left: SP_LEFT + spWidth(lastTyped) + 1, top: SP_TOP + k * SP_LINE + 3, width: 1.5, height: SP_LINE - 6, background: ink() }));
      return out;
    });
    // The menu a right click brings up, with the row under the pointer picked out.
    const open = t >= SP_AT.menu && t < SP_AT.learn + 0.015, m = spMenu(), on = t >= SP_AT.learn - 0.04;
    let dy = SP_MENU.pad;
    const rows = SP_MENU.items.map((item) => {
      const y = dy; dy += item === null ? 11 : SP_MENU.row;
      if (item === null) return div({ position: 'absolute', left: 12, right: 12, top: y + 5, height: 1, background: ink(0.12) });
      const picked = on && item === 'Learn Spelling', off = item === 'No Guesses Found';
      return div({ position: 'absolute', left: 5, right: 5, top: y, height: SP_MENU.row, borderRadius: 5, background: picked ? 'rgb(0, 122, 255)' : 'transparent', display: 'flex', alignItems: 'center', padding: '0 9px', boxSizing: 'border-box' },
        T(item, { size: 13, color: picked ? '#fff' : ink(off ? 0.35 : 0.9), nowrap: true }));
    });
    const menu = open && div({ position: 'absolute', left: m.x, top: m.y, width: SP_MENU.width, height: m.height, borderRadius: 8, background: 'rgba(246, 246, 246, 0.97)', boxShadow: '0 0 0 0.5px rgba(0,0,0,0.25), 0 10px 30px rgba(0,0,0,0.3)' }, rows);
    const count = 1696 + ['besmirch', 'outbreak', 'panders', 'rant'].filter(learned).length;
    const tool = (symbol) => Sym(symbol, { size: 12, color: ink(0.55) });
    return div(Object.assign({ position: 'relative', background: '#fff', overflow: 'hidden' }, full),
      H({ spacing: 14, style: { position: 'absolute', left: 0, right: 0, top: 0, height: 34, padding: '0 14px', background: P.rgb(0.96, 0.96, 0.96), boxShadow: `inset 0 -1px 0 ${ink(0.12)}`, boxSizing: 'border-box' } },
        T('Iowan Old Style', { size: 11, color: ink(0.7), nowrap: true }), T('16', { size: 11, color: ink(0.7) }),
        tool('textformat'), tool('text.alignleft'), Spacer(),
        T('Hamlet, Prince of Denmark · second draft', { size: 11, color: ink(0.45), nowrap: true })),
      lines,
      H({ spacing: 6, style: { position: 'absolute', left: 0, right: 0, bottom: 0, height: 26, padding: '0 14px', background: P.rgb(0.96, 0.96, 0.96), boxShadow: `inset 0 1px 0 ${ink(0.12)}`, boxSizing: 'border-box' } },
        Sym('pencil', { size: 11, color: ink(0.5) }),
        T('Last edited: William Shakespeare', { size: 10.5, color: ink(0.6), nowrap: true }), Spacer(),
        T(`Learned words: ${count.toLocaleString('en-US')}`, { size: 10.5, weight: 'semibold', color: ink(0.75), digits: true, nowrap: true }),
        T('· first recorded in his plays', { size: 10.5, color: ink(0.45), nowrap: true })),
      menu);
  };
  P.views.spellcheck = (t) => P.artifacts.spellcheck({ size: SP_SIZE }, t);
  // ---- xeyes | xmona, ~1503: the Mona Lisa's eyes follow the cursor

  // The old X11 toy, with her eyes for its two. The picture (img/mona-eyes.jpg) is drawn with its irises painted out
  // (mona-eyes-blank.jpg), and each iris is put back from the first picture, moved toward where the cursor is and kept
  // inside the eye's opening. scenes.js moves the cursor where `XEyes.cursor` says, so the two agree.
  const XEyes = (P.x.XEyes = {});
  // In the picture's own pixels (1625 × 1000): each iris's middle and radius, and the eye's opening (middle, half width, half height).
  const EYES = [{ c: [462, 326], r: 74, open: [448, 348, 132, 54] }, { c: [1188, 314], r: 70, open: [1192, 329, 136, 49] }];   // (the opening: under the lid and its lashes, which stay put)
  // (How far an iris goes, and how soft the edges are: the iris's own, and the opening's.)
  const PICTURE = [1625, 1000], REACH = [30, 10], SOFT = 18, LID = 15;
  /// Where the cursor is at `t`, in the window's content (points from its top left; it wanders out of the window too):
  /// a slow round of the picture, side to side and up and down, with a small wiggle on top.
  XEyes.cursor = (t, size = [520, 342]) => {
    const w = size[0], h = size[1] - BAR;
    const s = Math.min(1, Math.max(0, (t - 0.12) / 0.8)), swing = smooth(s, 0, 0.12) * (1 - smooth(s, 0.9, 1));
    return {
      x: w * 0.5 + swing * (w * 0.5 * Math.sin(2 * Math.PI * 1.25 * s) + 10 * Math.sin(2 * Math.PI * 10 * s)),
      y: h * 0.55 + swing * (h * 0.46 * Math.sin(2 * Math.PI * 2 * s + 0.6) + 7 * Math.cos(2 * Math.PI * 8 * s)),
    };
  };
  /// How far the irises are moved (the picture's pixels) with the cursor at `at`: both the same way, as eyes go, by how
  /// far the cursor is from the bridge of her nose, easing off toward the edge of what they can do. Straight at it
  /// (the cursor there), they're where Leonardo put them.
  XEyes.gaze = (at, size) => {
    const k = size[0] / PICTURE[0], dx = at.x - 825 * k, dy = at.y - 320 * k;
    return [REACH[0] * Math.tanh(dx / (size[0] * 0.3)), REACH[1] * Math.tanh(dy / ((size[1] - BAR) * 0.3))];
  };
  P.artifacts.xeyes = (a, t) => {
    const W = a.size[0], k = W / PICTURE[0];
    const move = XEyes.gaze(XEyes.cursor(t, a.size), a.size);
    const url = (name) => `url("${P.asset('img/' + name + '.jpg')}")`;
    const mask = (shape, solid) => { const m = `radial-gradient(${shape} closest-side, #000 ${solid}%, transparent 100%)`; return { webkitMaskImage: m, maskImage: m }; };
    const eyes = EYES.map((e) => {
      const [ox, oy, oa, ob] = e.open, left = ox - oa - LID, top = oy - ob - LID, r = e.r + SOFT;
      // (Soft at its edges, as paint is: the opening it's kept to, and the iris itself.)
      return div(Object.assign({ position: 'absolute', left: left * k, top: top * k, width: 2 * (oa + LID) * k, height: 2 * (ob + LID) * k }, mask('ellipse', 62)),
        div(Object.assign({ position: 'absolute', left: (e.c[0] - r - left + move[0]) * k, top: (e.c[1] - r - top + move[1]) * k, width: 2 * r * k, height: 2 * r * k,
          backgroundImage: url('mona-eyes'), backgroundSize: `${W}px ${PICTURE[1] * k}px`, backgroundPosition: `${-(e.c[0] - r) * k}px ${-(e.c[1] - r) * k}px`, backgroundRepeat: 'no-repeat' },
          mask('circle', 100 * (e.r - SOFT) / r))));
    });
    return div(Object.assign({ position: 'relative', background: '#2a1a0c', overflow: 'hidden' }, full),
      div({ position: 'absolute', left: 0, top: 0, width: W, height: PICTURE[1] * k, backgroundImage: url('mona-eyes-blank'), backgroundSize: '100% 100%' }),
      eyes);
  };
  P.views.xeyes = (t) => P.artifacts.xeyes({ size: [520, 342] }, t);
  // ---- Goggle SketchUp, 1791: Bentham's Panopticon

  // The 3D modelling program, with his prison in it: a ring of cells round an inspector's lodge, cut open in front
  // (a section plane) so the inside shows. The plan is drawn with the Circle tool, the ring is pulled up out of it
  // storey by storey, then the lodge, and then the inspector's gaze goes round the cells, a beam from the lodge's
  // blinds to the column it's on.
  const Panopticon = (P.x.Panopticon = { storeys: 6, cells: 24 });
  /// What the window is doing at `t`: drawing the plan, pulling up the ring, pulling up the lodge, or looking.
  Panopticon.step = (t) => (t < 0.08 ? 'plan' : t < 0.37 ? 'ring' : t < 0.64 ? 'lodge' : 'look');
  const drawPanopticon = (ctx, w, h, t) => {
    const cx = w * 0.5, cy = h * 0.68, R = Math.min(w * 0.36, h * 0.62), squash = 0.4, r1 = R * 0.76, rt = R * 0.2;
    const plan = smooth(t, 0.005, 0.07), up = smooth(t, 0.08, 0.36), tower = smooth(t, 0.38, 0.56), roof = smooth(t, 0.54, 0.62);
    const H = h * 0.3 * up, low = Math.min(H, h * 0.035), step = Panopticon.step(t);
    const stone = '#e9e2d3', shade = '#d2c8b2', cut = '#3f3b35', edge = 'rgba(40,38,34,0.85)', pick = 'rgba(70,120,230,';
    const N = Panopticon.cells, F = Panopticon.storeys;
    const at = (r, a, z) => [cx + r * Math.cos(a), cy + r * squash * Math.sin(a) - z];
    /// The edge of a circle of radius `r` at height `z`, from angle a0 to a1 (0 to the right, π/2 nearest the eye).
    const arc = (r, z, a0, a1, move) => { for (let n = 0; n <= 40; n++) { const p = at(r, a0 + ((a1 - a0) * n) / 40, z); if (n === 0 && move) ctx.moveTo(p[0], p[1]); else ctx.lineTo(p[0], p[1]); } };
    const band = (ra, za, rb, zb, a0, a1, fill, lw = 0.8) => { ctx.beginPath(); arc(ra, za, a0, a1, true); arc(rb, zb, a1, a0, false); ctx.closePath(); ctx.fillStyle = fill; ctx.fill(); ctx.strokeStyle = edge; ctx.lineWidth = lw; ctx.stroke(); };
    const poly = (pts, fill, stroke, lw = 0.8) => { ctx.beginPath(); pts.forEach((p, n) => (n ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1]))); ctx.closePath(); if (fill) { ctx.fillStyle = fill; ctx.fill(); } if (stroke) { ctx.strokeStyle = stroke; ctx.lineWidth = lw; ctx.stroke(); } };
    /// SketchUp's cursors: an arrow with the tool's badge beside it.
    const cursor = (x, y, badge) => {
      poly([[x, y], [x, y + 13], [x + 3.4, y + 9.8], [x + 6, y + 15], [x + 8, y + 14], [x + 5.4, y + 9], [x + 9.6, y + 9]], '#fff', '#000', 1);
      ctx.save(); ctx.translate(x + 12, y + 12); ctx.strokeStyle = '#000'; ctx.fillStyle = '#fff'; ctx.lineWidth = 1.1; badge(); ctx.restore();
    };
    // Sky and ground, and the three axes from the middle.
    const horizon = h * 0.4;
    let g = ctx.createLinearGradient(0, 0, 0, horizon); g.addColorStop(0, '#9fc3e6'); g.addColorStop(1, '#e8f1f8'); ctx.fillStyle = g; ctx.fillRect(0, 0, w, horizon);
    g = ctx.createLinearGradient(0, horizon, 0, h); g.addColorStop(0, '#dfe6d6'); g.addColorStop(1, '#b7c6a4'); ctx.fillStyle = g; ctx.fillRect(0, horizon, w, h - horizon);
    const axis = (dx, dy, color) => { ctx.strokeStyle = color; ctx.lineWidth = 1; ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(cx + dx, cy + dy); ctx.stroke(); ctx.setLineDash([3, 3]); ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(cx - dx, cy - dy); ctx.stroke(); ctx.setLineDash([]); };
    axis(w, w * 0.16, '#d4302b'); axis(-w * 0.9, h * 0.52 * 0.9, '#2e9e3a'); axis(0, -h, '#2b55d4');
    // The plan on the ground: the ring and the lodge, drawn round with the Circle tool to begin with.
    const sweepPlan = 2 * Math.PI * plan;
    if (plan < 1) {
      ctx.beginPath(); arc(R, 0, -Math.PI / 2, -Math.PI / 2 + sweepPlan, true); ctx.strokeStyle = edge; ctx.lineWidth = 1; ctx.stroke();
      ctx.beginPath(); arc(r1, 0, -Math.PI / 2, -Math.PI / 2 + sweepPlan * 0.98, true); ctx.stroke();
      const o = at(0, 0, 0), e = at(R, -Math.PI / 2 + sweepPlan, 0);
      ctx.setLineDash([2, 2]); ctx.strokeStyle = 'rgba(40,38,34,0.6)'; ctx.beginPath(); ctx.moveTo(o[0], o[1]); ctx.lineTo(e[0], e[1]); ctx.stroke(); ctx.setLineDash([]);
      cursor(e[0], e[1], () => { ctx.beginPath(); ctx.arc(4, 4, 4, 0, 2 * Math.PI); ctx.fill(); ctx.stroke(); });
      ctx.font = `8.5px ${P.family ? P.family('default') : '-apple-system'}`; ctx.fillStyle = 'rgba(40,40,40,0.75)'; ctx.textBaseline = 'middle';
      ctx.fillText('Center', o[0] + 5, o[1] - 7);
    } else {
      ctx.beginPath(); arc(R, 0, 0, 2 * Math.PI, true); ctx.closePath(); ctx.fillStyle = 'rgba(233,226,211,0.55)'; ctx.fill(); ctx.strokeStyle = edge; ctx.lineWidth = 0.8; ctx.stroke();
      ctx.beginPath(); arc(r1, 0, 0, 2 * Math.PI, true); ctx.closePath(); ctx.fillStyle = '#c9cdbd'; ctx.fill(); ctx.stroke();
      // Flagstones on the yard between the ring and the lodge.
      ctx.strokeStyle = 'rgba(60,60,50,0.12)'; ctx.lineWidth = 0.6;
      for (const r of [0.4, 0.58]) { ctx.beginPath(); arc(r1 * r / 0.76 * 0.76, 0, 0, 2 * Math.PI, true); ctx.stroke(); }
    }
    // The inspector's gaze: where it is on the far half, the column of cells it's on, and the storey it's on now.
    const looking = smooth(t, 0.66, 0.72), phase = Math.max(0, (t - 0.68) / 0.3);
    const sweep = Math.PI * (1.08 + 0.84 * (0.5 - 0.5 * Math.cos(2 * Math.PI * phase)));
    const column = Math.min(N / 2 - 1, Math.floor((sweep - Math.PI) / (2 * Math.PI / N))), storey = (Math.floor(phase * 17) * 5) % F;
    if (H > 0.5) {
      // The far half of the ring: the cells' open fronts, storey on storey, each with its inmate.
      band(r1, 0, r1, H, Math.PI, 2 * Math.PI, stone);
      for (let k = 0; k < N / 2; k++) {
        const a0 = Math.PI + (Math.PI * k) / (N / 2), a1 = Math.PI + (Math.PI * (k + 1)) / (N / 2), seen = looking > 0 && k === column;
        for (let f = 0; f < F; f++) {
          const z0 = (H * f) / F, z1 = (H * (f + 1)) / F, pad = (a1 - a0) * 0.2, lit = seen && f === storey;
          if (z1 - z0 < 2) continue;
          ctx.beginPath(); arc(r1, z0 + (z1 - z0) * 0.12, a0 + pad, a1 - pad, true); arc(r1, z1 - (z1 - z0) * 0.2, a1 - pad, a0 + pad, false); ctx.closePath();
          ctx.fillStyle = lit ? `rgba(255,214,10,${0.95 * looking})` : seen ? `rgba(255,214,10,${0.4 * looking})` : 'rgba(52,48,42,0.72)'; ctx.fill();
          // The inmate, standing in the door, the same in every cell (he can't tell either).
          const s = z1 - z0, foot = at(r1, (a0 + a1) / 2 + ((k * 7 + f * 3) % 5 - 2) * 0.012, z0 + s * 0.12);
          if (s > 9) {
            ctx.fillStyle = lit ? 'rgba(60,40,0,0.9)' : 'rgba(225,215,195,0.55)';
            ctx.fillRect(foot[0] - s * 0.07, foot[1] - s * 0.46, s * 0.14, s * 0.34);
            ctx.beginPath(); ctx.arc(foot[0], foot[1] - s * 0.53, s * 0.08, 0, 2 * Math.PI); ctx.fill();
          }
        }
        ctx.beginPath(); const p0 = at(r1, a0, 0), p1 = at(r1, a0, H); ctx.moveTo(p0[0], p0[1]); ctx.lineTo(p1[0], p1[1]); ctx.strokeStyle = 'rgba(40,38,34,0.5)'; ctx.lineWidth = 0.6; ctx.stroke();
      }
      for (let f = 1; f < F; f++) { ctx.beginPath(); arc(r1, (H * f) / F, Math.PI, 2 * Math.PI, true); ctx.strokeStyle = 'rgba(40,38,34,0.5)'; ctx.lineWidth = 0.6; ctx.stroke(); }
      // The top of the wall: the face being pulled, picked in blue as SketchUp shows a selection.
      band(r1, H, R, H, Math.PI, 2 * Math.PI, shade);
      if (step === 'ring') band(r1, H, R, H, Math.PI, 2 * Math.PI, pick + '0.28)', 1.2);
      // Where the section plane cuts the ring at its two sides: the wall's thickness, from the cut up to the top.
      for (const a of [Math.PI, 0]) poly([at(r1, a, low), at(R, a, low), at(R, a, H), at(r1, a, H)], cut, edge);
      // What the inspector sees: a beam from the lodge's blinds to the cell he's on (drawn under the lodge).
      if (looking > 0) {
        const a0 = Math.PI + (Math.PI * column) / (N / 2), a1 = a0 + Math.PI / (N / 2), z0 = (H * storey) / F, z1 = (H * (storey + 1)) / F;
        const o = at(0, 0, h * 0.3 * 0.8);
        poly([o, at(r1, a0, z1), at(r1, a1, z1), at(r1, a1, z0), at(r1, a0, z0)], `rgba(255,214,10,${0.22 * looking})`);
        ctx.beginPath(); const fo = at(0, 0, 0); ctx.moveTo(fo[0], fo[1]); arc(r1, 0, a0, a1, false); ctx.closePath(); ctx.fillStyle = `rgba(255,214,10,${0.25 * looking})`; ctx.fill();
      }
    }
    // The inspector's lodge in the middle: a drum about as tall as the ring, a gallery of blinds round the top (he
    // can see out, nobody can see in), and a low roof.
    const Ht = h * 0.3 * 0.9 * tower;
    if (Ht > 0.5) {
      ctx.beginPath(); arc(rt, 0, 0, Math.PI, true); arc(rt, Ht, Math.PI, 0, false); ctx.closePath();
      g = ctx.createLinearGradient(cx - rt, 0, cx + rt, 0); g.addColorStop(0, '#f4eee0'); g.addColorStop(1, '#c9bea6'); ctx.fillStyle = g; ctx.fill(); ctx.strokeStyle = edge; ctx.lineWidth = 0.8; ctx.stroke();
      // Its floors, one to every two storeys of cells, as Bentham drew it.
      for (let f = 1; f < 3; f++) { ctx.beginPath(); arc(rt, (Ht * f) / 3, 0, Math.PI, true); ctx.strokeStyle = 'rgba(40,38,34,0.35)'; ctx.lineWidth = 0.6; ctx.stroke(); }
      ctx.beginPath(); arc(rt, Ht, 0, 2 * Math.PI, true); ctx.closePath(); ctx.fillStyle = '#e2d9c4'; ctx.fill(); ctx.strokeStyle = edge; ctx.lineWidth = 0.8; ctx.stroke();
      if (step === 'lodge') { ctx.beginPath(); arc(rt, Ht, 0, 2 * Math.PI, true); ctx.closePath(); ctx.fillStyle = pick + '0.3)'; ctx.fill(); ctx.strokeStyle = pick + '0.9)'; ctx.lineWidth = 1.2; ctx.stroke(); }
      // The gallery: a dark band of louvred blinds.
      if (Ht > 12) {
        ctx.beginPath(); arc(rt, Ht * 0.72, 0, Math.PI, true); arc(rt, Ht * 0.9, Math.PI, 0, false); ctx.closePath(); ctx.fillStyle = '#4a4339'; ctx.fill();
        ctx.strokeStyle = 'rgba(220,210,190,0.55)'; ctx.lineWidth = 0.5;
        for (let z = 0.75; z < 0.9; z += 0.035) { ctx.beginPath(); arc(rt, Ht * z, 0, Math.PI, true); ctx.stroke(); }
        for (let k = 1; k < 8; k++) { const a = (Math.PI * k) / 8, p0 = at(rt, a, Ht * 0.72), p1 = at(rt, a, Ht * 0.9); ctx.beginPath(); ctx.moveTo(p0[0], p0[1]); ctx.lineTo(p1[0], p1[1]); ctx.strokeStyle = '#d9cfba'; ctx.lineWidth = 1; ctx.stroke(); }
      }
      if (roof > 0) {
        // A cone: the eaves' near half, up to the tip, with a slate line or two down it.
        const rr = rt * 1.15, tip = [cx, cy - Ht - h * 0.09 * roof];
        ctx.beginPath(); arc(rr, Ht, 0, Math.PI, true); ctx.lineTo(tip[0], tip[1]); ctx.closePath();
        g = ctx.createLinearGradient(cx - rr, 0, cx + rr, 0); g.addColorStop(0, '#b0825e'); g.addColorStop(1, '#74492f'); ctx.fillStyle = g; ctx.fill(); ctx.strokeStyle = edge; ctx.lineWidth = 0.8; ctx.stroke();
        ctx.strokeStyle = 'rgba(40,25,15,0.3)'; ctx.lineWidth = 0.5;
        for (let k = 1; k < 6; k++) { const p = at(rr, (Math.PI * k) / 6, Ht); ctx.beginPath(); ctx.moveTo(p[0], p[1]); ctx.lineTo(tip[0], tip[1]); ctx.stroke(); }
      }
    }
    // The near half of the ring, cut off low by the section plane: its outside, and the cut itself.
    if (H > 0.5) {
      band(R, 0, R, low, 0, Math.PI, shade);
      band(r1, low, R, low, 0, Math.PI, cut);
      // The section plane's own marker, at its left: the orange square SketchUp draws, with its arrows.
      const m = at(R * 1.12, Math.PI * 0.94, low), s = 9, o = smooth(t, 0.2, 0.3);
      ctx.globalAlpha = o; poly([[m[0] - s, m[1] - s], [m[0] + s, m[1] - s], [m[0] + s, m[1] + s], [m[0] - s, m[1] + s]], 'rgba(240,140,30,0.18)', '#e8821e', 1.2);
      for (const d of [-1, 1]) { ctx.beginPath(); ctx.moveTo(m[0] + d * s, m[1]); ctx.lineTo(m[0] + d * (s + 4), m[1] - 3); ctx.lineTo(m[0] + d * (s + 4), m[1] + 3); ctx.closePath(); ctx.fillStyle = '#e8821e'; ctx.fill(); }
      ctx.globalAlpha = 1;
    }
    // Push/Pull's cursor on the face it's pulling; the eye of Look Around, last.
    if (step === 'ring') { const p = at((r1 + R) / 2, Math.PI * 1.32, H); cursor(p[0], p[1], () => { ctx.fillRect(0, 2, 9, 7); ctx.strokeRect(0, 2, 9, 7); ctx.beginPath(); ctx.moveTo(4.5, 2); ctx.lineTo(4.5, -4); ctx.moveTo(2, -1.5); ctx.lineTo(4.5, -4); ctx.lineTo(7, -1.5); ctx.stroke(); }); }
    if (step === 'lodge') { const p = at(rt * 0.5, Math.PI * 1.5, Ht); cursor(p[0], p[1], () => { ctx.fillRect(0, 2, 9, 7); ctx.strokeRect(0, 2, 9, 7); ctx.beginPath(); ctx.moveTo(4.5, 2); ctx.lineTo(4.5, -4); ctx.moveTo(2, -1.5); ctx.lineTo(4.5, -4); ctx.lineTo(7, -1.5); ctx.stroke(); }); }
    // A figure for scale, as every new model has: Jeremy, in his coat, breeches and wig, about a storey tall.
    const foot = at(R * 1.16, Math.PI * 0.3, 0), tall = h * 0.3 * 0.2;
    const u = tall / 10, X = foot[0], Y = foot[1];
    ctx.fillStyle = '#efe6d6'; ctx.fillRect(X - 1.5 * u, Y - 3.6 * u, 1.2 * u, 3.4 * u); ctx.fillRect(X + 0.3 * u, Y - 3.6 * u, 1.2 * u, 3.4 * u);   // stockings
    ctx.fillStyle = '#2b2620'; ctx.fillRect(X - 1.8 * u, Y - 0.5 * u, 1.6 * u, 0.6 * u); ctx.fillRect(X + 0.2 * u, Y - 0.5 * u, 1.6 * u, 0.6 * u);   // shoes
    poly([[X - 2 * u, Y - 8 * u], [X + 2 * u, Y - 8 * u], [X + 2.6 * u, Y - 3.2 * u], [X - 2.6 * u, Y - 3.2 * u]], '#3d5a80', 'rgba(20,30,50,0.8)', 0.5);   // coat
    ctx.fillStyle = '#e8c9a8'; ctx.beginPath(); ctx.arc(X, Y - 9 * u, 1.15 * u, 0, 2 * Math.PI); ctx.fill();
    ctx.fillStyle = '#f2f0ea'; ctx.beginPath(); ctx.arc(X, Y - 9.5 * u, 1.2 * u, Math.PI, 2 * Math.PI); ctx.fill(); ctx.fillRect(X - 1.35 * u, Y - 9.6 * u, 0.6 * u, 1.4 * u); ctx.fillRect(X + 0.75 * u, Y - 9.6 * u, 0.6 * u, 1.4 * u);   // wig
    ctx.strokeStyle = '#5b4632'; ctx.lineWidth = 0.9; ctx.beginPath(); ctx.moveTo(X + 3 * u, Y - 4.8 * u); ctx.lineTo(X + 3.4 * u, Y); ctx.stroke();   // his walking stick, Dapple
    ctx.font = `8.5px ${P.family ? P.family('default') : '-apple-system'}`; ctx.fillStyle = 'rgba(40,40,40,0.7)'; ctx.textBaseline = 'middle';
    ctx.fillText('Jeremy (for scale)', X + 4.5 * u + 4, Y - tall * 0.5);
    if (H > 0.5) { const m = at(R * 1.12, Math.PI * 0.94, low); ctx.globalAlpha = smooth(t, 0.2, 0.3); ctx.fillText('Section plane', m[0] - 26, m[1] + 18); ctx.globalAlpha = 1; }
  };
  P.artifacts.panopticon = (a, t) => {
    const W = a.size[0], side = 168, bar = 30, status = 22;
    const ink = P.white(0.15), faint = P.white(0.45), line = P.white(0.78), step = Panopticon.step(t);
    const tool = (name, on) => div({ width: 24, height: 22, borderRadius: 4, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none', background: on ? P.rgb(0.75, 0.84, 0.97) : null,
      boxShadow: on ? `inset 0 0 0 1px ${P.rgb(0.4, 0.58, 0.9)}` : null }, Sym(name, { size: 12, color: P.white(0.25) }));
    const using = { plan: 'circle', ring: 'square.3.layers.3d', lodge: 'square.3.layers.3d', look: 'eye' }[step];
    const tools = ['cursorarrow', 'eraser', 'pencil', 'rectangle', 'circle', 'square.3.layers.3d', 'arrow.up.and.down.and.arrow.left.and.right', 'arrow.triangle.2.circlepath', 'ruler', 'paintbrush', 'hand.raised', 'magnifyingglass', 'eye'];
    const row = (label, value, o = {}) => H({ align: 'top', spacing: 6, style: { alignSelf: 'stretch', opacity: o.opacity === undefined ? 1 : o.opacity } },
      T(label, { size: 9.5, color: faint, style: { width: 46, flex: 'none' } }), T(value, { size: 9.5, color: ink, weight: o.weight || 'regular', style: { flex: '1 1 0', minWidth: 0 } }));
    const storeys = Math.round(Panopticon.storeys * smooth(t, 0.08, 0.36)), floors = Math.round(3 * smooth(t, 0.38, 0.56));
    const measure = { plan: ['Radius', `${Math.round(50 * smooth(t, 0.005, 0.07))}'`], ring: ['Height', `${storeys} storey${storeys === 1 ? '' : 's'}`], lodge: ['Lodge', `${floors} floor${floors === 1 ? '' : 's'}`], look: ['Inspectors', '1 : everyone'] }[step];
    const panel = (title, ...kids) => V({ align: 'leading', spacing: 4, style: { alignSelf: 'stretch', padding: '7px 9px 9px', borderBottom: '1px solid ' + line } },
      H({ spacing: 4 }, T('▾', { size: 8, color: faint }), T(title, { size: 10, weight: 'bold', color: ink })), ...kids);
    // Tags, as SketchUp calls its layers: an eye for each, and the inspector's is hidden.
    const tag = (name, shown, o = 1) => H({ spacing: 6, style: { alignSelf: 'stretch', opacity: o } },
      div({ width: 14, display: 'flex', justifyContent: 'center', flex: 'none' }, Sym(shown ? 'eye' : 'eye.slash', { size: 9.5, weight: shown ? 'regular' : 'medium', color: shown ? P.white(0.3) : P.white(0.55) })),
      T(name, { size: 9.5, color: shown ? ink : faint }));
    // The scenes, tabs along the top of the view: one for each thing done, the current one picked.
    const scene = { plan: 0, ring: 1, lodge: 1, look: 2 }[step];
    const tabs = div({ position: 'absolute', left: 8, top: 0, display: 'flex', gap: 2 },
      ['Plan', 'Section', "Inspector's View"].map((s, k) => div({ padding: '2px 9px 3px', borderRadius: '0 0 4px 4px', background: k === scene ? P.white(0.97) : P.white(0.86, 0.85),
        boxShadow: `0 0 0 0.5px ${P.white(0.6)}` }, T(s, { size: 9, weight: k === scene ? 'semibold' : 'regular', color: k === scene ? ink : faint, nowrap: true }))));
    const hint = { plan: 'Click a center point, then a radius.', ring: 'Select a face, then pull. Each storey snaps to 10\'.', lodge: 'Select a face, then pull.', look: 'Drag to look around. Nobody can tell.' }[step];
    return V({ align: 'leading', spacing: 0, style: Object.assign({ background: P.white(0.93), color: ink, alignItems: 'stretch' }, full) },
      H({ spacing: 3, style: { height: bar, padding: '0 8px', flex: 'none', borderBottom: '1px solid ' + line, background: P.white(0.95) } },
        tools.map((n, k) => [k === 1 || k === 6 || k === 8 || k === 10 ? div({ width: 1, height: 16, background: line, margin: '0 3px', flex: 'none' }) : null, tool(n, n === using)]),
        Spacer(),
        T('Goggle SketchUp', { size: 10, weight: 'semibold', color: faint, nowrap: true })),
      H({ spacing: 0, align: 'top', style: { flex: '1 1 0', minHeight: 0, alignItems: 'stretch' } },
        div({ position: 'relative', flex: '1 1 0', minWidth: 0, overflow: 'hidden' },
          P.Canvas(W - side, a.size[1] - bar - status, (ctx, w, h) => drawPanopticon(ctx, w, h, t), { position: 'absolute', left: 0, top: 0 }),   // (a little taller than the room, which cuts it off)
          tabs),
        V({ align: 'leading', spacing: 0, style: { width: side, flex: 'none', borderLeft: '1px solid ' + line, background: P.white(0.96) } },
          div({ alignSelf: 'stretch', padding: '4px 9px', borderBottom: '1px solid ' + line, background: P.white(0.9) }, T('Default Tray', { size: 9, weight: 'semibold', color: faint })),
          panel('Entity Info',
            row('Model', 'Panopticon, or the Inspection-House', { weight: 'semibold' }),
            row('Author', 'Jeremy Bentham, 1791'),
            row('Cells', `${Panopticon.cells} round × ${Panopticon.storeys} storeys`, { opacity: smooth(t, 0.3, 0.38) }),
            row('Lodge', 'Inspection lodge, in the middle. Blinds: nobody can see in', { opacity: smooth(t, 0.5, 0.58) }),
            row('Status', 'Never built. Parliament paid Bentham £23,000 instead', { opacity: smooth(t, 0.8, 0.88) })),
          panel('Tags',
            tag('Ring of cells', true, smooth(t, 0.08, 0.12)),
            tag('Inmates', true, smooth(t, 0.2, 0.26)),
            tag('Inspection lodge', true, smooth(t, 0.38, 0.44)),
            tag('Inspector', false, smooth(t, 0.6, 0.66))),
          panel('Instructor',
            T({ plan: 'Circle: click a center, then drag out the radius. Draw one inside it for the yard.', ring: 'Push/Pull: drag a face to give it height.', lodge: 'Push/Pull: drag a face to give it height.', look: "Look Around: the inmates can't tell when the tool is in use. That is the feature." }[step], { size: 9.5, color: P.white(0.3) })),
          Spacer())),
      H({ spacing: 8, style: { height: status, padding: '0 9px', flex: 'none', borderTop: '1px solid ' + line, background: P.white(0.95) } },
        T(hint, { size: 9.5, color: faint, nowrap: true }),
        Spacer(),
        T('Measurements', { size: 9.5, color: faint, nowrap: true }),
        div({ padding: '1px 7px', minWidth: 96, background: '#fff', boxShadow: `inset 0 0 0 1px ${line}`, flex: 'none' }, T(`${measure[0]}  ${measure[1]}`, { size: 9.5, digits: true, nowrap: true }))));
  };
  P.views.panopticon = (t) => P.artifacts.panopticon({ size: [660, 440] }, t);
  // ---- "Trilobite" would like to access the Camera, ~540 Ma: the first eyes

  // The dialog the system puts up the first time an app asks for the camera. OK is pressed (scenes.js has the
  // cursor do it), and the camera is in use from then on.
  const CameraAccess = (P.x.CameraAccess = { pressedAt: 0.56 });
  P.artifacts.cameraAccess = (a, t) => {
    const Desk = P.Desk, at = CameraAccess.pressedAt, pressed = t >= at - 0.03 && t < at, on = smooth(t, at, at + 0.07);
    const button = (label, main) => div({ flex: '1 1 0', height: 28, borderRadius: 6, display: 'flex', alignItems: 'center', justifyContent: 'center',
      background: main ? P.sys('accent', pressed ? 0.7 : 1) : Desk.text(0.12) }, T(label, { size: 13, color: main ? '#fff' : Desk.text(), nowrap: true }));
    return V({ spacing: 0, style: Object.assign({ background: Desk.gray(0.16), color: Desk.text(), padding: '20px 18px 16px', boxSizing: 'border-box' }, full) },
      div({ position: 'relative', width: 58, height: 58, flex: 'none' },
        div({ position: 'absolute', inset: 0, borderRadius: 13, background: `linear-gradient(180deg, ${P.rgb(0.55, 0.57, 0.6)}, ${P.rgb(0.28, 0.29, 0.32)})`, display: 'flex', alignItems: 'center', justifyContent: 'center' },
          Sym('camera.fill', { size: 27, color: '#fff' })),
        // (The light by the lens: green once it's in use.)
        div({ position: 'absolute', right: -3, top: -3, width: 11, height: 11, borderRadius: '50%', background: P.sys('green'), boxShadow: `0 0 6px ${P.sys('green')}`, opacity: on })),
      T('“Trilobite” would like to access the Camera.', { size: 13, weight: 'bold', align: 'center', style: { marginTop: 14, textAlign: 'center', maxWidth: 230 } }),
      T('Light-sensitive patches have become eyes that form an image. Everything can now be seen: food, mates, and whatever is coming.', { size: 11, color: Desk.text(0.75), align: 'center', style: { marginTop: 8, textAlign: 'center', maxWidth: 250 } }),
      Spacer(),
      div({ position: 'relative', alignSelf: 'stretch', height: 44, flex: 'none' },
        // (The buttons go, and then what's said in their place comes: dissolved one into the other, the two were read through each other.)
        H({ spacing: 8, style: { position: 'absolute', left: 0, right: 0, top: 8, opacity: 1 - smooth(t, at, at + 0.035) } }, button('Don’t Allow', false), button('OK', true)),
        V({ spacing: 3, style: { position: 'absolute', left: 0, right: 0, top: 4, opacity: smooth(t, at + 0.035, at + 0.07) } },
          H({ spacing: 6 }, div({ width: 7, height: 7, borderRadius: '50%', background: P.sys('green'), flex: 'none' }), T('Camera in use', { size: 12, weight: 'semibold', nowrap: true })),
          T('Lenses: calcite crystal, one to a facet', { size: 10.5, color: Desk.text(0.6), nowrap: true }))));
  };
  P.views.cameraAccess = (t) => P.artifacts.cameraAccess({ size: [300, 318] }, t);

  // ---- Displays, ~35 Ma: three-colour vision

  // System Settings' Displays pane, where the colour profile goes from two cones to three (scenes.js has the cursor
  // pick it), and a test plate of the kind used for colour blindness: its figure is there all along, and can only be
  // told from the leaves round it with the third cone.
  const ColorVision = (P.x.ColorVision = { pickedAt: 0.5 });
  let plateDots = null;
  /// The plate's dots: [x, y, radius (all as shares of its width), in the figure, which shade], the same every time.
  const plate = () => {
    if (plateDots) return plateDots;
    const size = 200, mask = document.createElement('canvas'); mask.width = mask.height = size;
    const m = mask.getContext('2d'); m.fillStyle = '#000'; m.font = `900 ${size * 0.78}px -apple-system, "Helvetica Neue", Arial, sans-serif`; m.textAlign = 'center'; m.textBaseline = 'middle';
    m.fillText('3', size / 2, size * 0.54);
    const inked = m.getImageData(0, 0, size, size).data;
    let seed = 20261114; const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296; };
    const dots = [];
    for (let tries = 0; tries < 9000 && dots.length < 620; tries++) {
      const r = 0.012 + 0.022 * rnd() * rnd(), x = rnd(), y = rnd();
      if (Math.hypot(x - 0.5, y - 0.5) > 0.5 - r) continue;
      if (dots.some((d) => Math.hypot(d[0] - x, d[1] - y) < d[2] + r + 0.004)) continue;
      dots.push([x, y, r, inked[(Math.floor(y * size) * size + Math.floor(x * size)) * 4 + 3] > 128, Math.floor(rnd() * 3)]);
    }
    return (plateDots = dots);
  };
  /// A dot's colour to an eye with one kind of cone (grey), two (the figure lost among the leaves), three, or four.
  const LEAVES = [[0.45, 0.6, 0.24], [0.56, 0.66, 0.3], [0.4, 0.53, 0.27]], FRUIT = [[0.86, 0.38, 0.16], [0.9, 0.52, 0.2], [0.78, 0.3, 0.18]], DULL = [[0.5, 0.58, 0.22], [0.6, 0.63, 0.28], [0.46, 0.51, 0.24]];
  const seenAs = (inFigure, shade, cones) => {
    const c = cones >= 3 ? (inFigure ? FRUIT[shade] : LEAVES[shade]) : inFigure ? DULL[shade] : LEAVES[shade];
    if (cones === 1) { const g = 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]; return [g, g, g]; }
    return c;
  };
  const drawPlate = (ctx, w, color) => {
    ctx.beginPath(); ctx.arc(w / 2, w / 2, w / 2, 0, 2 * Math.PI); ctx.fillStyle = P.rgb(0.93, 0.92, 0.86); ctx.fill();
    for (const [x, y, r, inFigure, shade] of plate()) {
      const c = color(inFigure, shade);
      ctx.beginPath(); ctx.arc(x * w, y * w, Math.max(0.5, r * w), 0, 2 * Math.PI); ctx.fillStyle = P.rgb(c[0], c[1], c[2]); ctx.fill();
    }
  };
  // Laid out like the Displays pane: the display's picture and name at the top (here its picture is the test plate, on
  // its screen), then cards of settings. Where the pane has its row of sizes to pick from, this has kinds of eye.
  P.artifacts.colorVision = (a, t) => {
    const Desk = P.Desk, W = a.size[0], at = ColorVision.pickedAt, three = smooth(t, at, at + 0.1), picked = t >= at;
    const secondary = Desk.text(0.6), card = (...kids) => V({ align: 'leading', spacing: 0, style: { alignSelf: 'stretch', borderRadius: 10, background: Desk.text(0.06), flex: 'none' } }, ...kids);
    const rule = () => div({ height: 1, alignSelf: 'stretch', margin: '0 12px', background: Desk.text(0.1), flex: 'none' });
    const line = (title, detail, right) => H({ spacing: 10, style: { alignSelf: 'stretch', padding: '9px 12px', minHeight: 20 } },
      V({ align: 'leading', spacing: 1, style: { flex: '1 1 0', minWidth: 0 } }, T(title, { size: 12.5 }), detail ? T(detail, { size: 10.5, color: secondary }) : null), right);
    const toggle = (on) => div({ width: 30, height: 18, borderRadius: 9, flex: 'none', position: 'relative', background: on > 0.5 ? P.sys('accent') : Desk.text(0.25) },
      div({ position: 'absolute', top: 2, left: 2 + 12 * on, width: 14, height: 14, borderRadius: 7, background: '#fff', boxShadow: '0 1px 2px rgba(0,0,0,0.3)' }));
    const kinds = [['Monochromat', 1, 'night only'], ['Dichromat', 2, 'most mammals'], ['Trichromat', 3, 'monkeys, apes'], ['Tetrachromat', 4, 'birds only']];
    const chosen = picked ? 2 : 1;
    const kind = ([name, cones, note], k) => V({ spacing: 4, style: { flex: '1 1 0', minWidth: 0, opacity: cones === 4 ? 0.4 : 1 } },
      div({ position: 'relative', width: 52, height: 52, borderRadius: 9, flex: 'none', background: Desk.text(0.08), display: 'flex', alignItems: 'center', justifyContent: 'center',
        boxShadow: k === chosen ? `0 0 0 2.5px ${P.sys('accent')}` : `inset 0 0 0 1px ${Desk.text(0.12)}` },
        P.Canvas(44, 44, (ctx, w) => drawPlate(ctx, w, (f, sh) => seenAs(f, sh, cones)))),
      T(name, { size: 10.5, weight: k === chosen ? 'bold' : 'regular', nowrap: true }),
      T(note, { size: 9, color: secondary, nowrap: true }));
    const screen = 118;
    return V({ spacing: 0, style: Object.assign({ background: Desk.gray(0.14), color: Desk.text(), alignItems: 'stretch' }, full) },
      // The pane's bar: back and forward, and its name.
      H({ spacing: 10, style: { height: 38, padding: '0 14px', flex: 'none' } },
        H({ spacing: 9, style: { padding: '5px 10px', borderRadius: 14, background: Desk.text(0.07), flex: 'none' } }, Sym('chevron.left', { size: 11, weight: 'semibold' }), div({ width: 1, height: 12, background: Desk.text(0.15) }), Sym('chevron.right', { size: 11, weight: 'semibold', color: Desk.text(0.35) })),
        T('Displays', { size: 14, weight: 'semibold' })),
      // The display, and what it's showing.
      V({ spacing: 7, style: { padding: '8px 0 12px', flex: 'none', background: `linear-gradient(180deg, ${Desk.text(0.02)}, ${Desk.text(0.07)})`, borderBottom: '1px solid ' + Desk.text(0.1) } },
        div({ position: 'relative', width: screen + 46, height: screen + 12, borderRadius: 9, background: '#0c0c0e', boxShadow: `0 0 0 2px ${P.white(0.45)}, 0 5px 14px rgba(0,0,0,0.35)`, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' },
          P.Canvas(screen, screen, (ctx, w) => drawPlate(ctx, w, (f, sh) => { const x = seenAs(f, sh, 2), y = seenAs(f, sh, 3); return [mix(x[0], y[0], three), mix(x[1], y[1], three), mix(x[2], y[2], three)]; }))),
        T('Built-in Retina', { size: 12.5, weight: 'bold' }),
        T(picked ? 'Ripe fruit and young leaves now stand out from the green.' : 'Test plate: what number do you see?', { size: 10.5, color: secondary, nowrap: true })),
      V({ spacing: 9, style: { padding: '12px 16px 0', flex: '1 1 0', minHeight: 0, alignItems: 'stretch' } },
        card(H({ spacing: 4, align: 'top', style: { alignSelf: 'stretch', padding: '11px 8px 9px' } }, kinds.map(kind))),
        card(
          line('Brightness', null, H({ spacing: 7, style: { flex: 'none' } }, Sym('sun.min.fill', { size: 11, color: secondary }),
            div({ position: 'relative', width: 150, height: 14 }, div({ position: 'absolute', left: 0, right: 0, top: 5, height: 4, borderRadius: 2, background: P.sys('accent') }),
              div({ position: 'absolute', right: 0, top: 0, width: 22, height: 14, borderRadius: 7, background: '#fff', boxShadow: '0 1px 2px rgba(0,0,0,0.3)' })),
            Sym('sun.max.fill', { size: 13, color: secondary }))),
          rule(),
          line('True Colour', 'Tell red from green, automatically: ripe from unripe, young leaves from old.', toggle(three))),
        card(line('Colour profile', picked ? 'The long-wave opsin gene, copied; the copy changed at three places' : null,
          H({ spacing: 6, style: { flex: 'none' } }, T(picked ? 'Three cones: blue, green, red' : 'Two cones: blue, green', { size: 12.5, color: secondary, nowrap: true }),
            div({ width: 18, height: 18, borderRadius: 9, background: Desk.text(0.1), display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center' }, Sym('chevron.up', { size: 6, weight: 'bold' }), Sym('chevron.down', { size: 6, weight: 'bold' }))))),
        Spacer()));
  };
  P.views.colorVision = (t) => P.artifacts.colorVision({ size: [520, 536] }, t);

  // ---- Camera, 1609–10: Galileo's telescope

  // The phone's camera, pointed at Jupiter: at 1× a bright star, at 3× (the first spyglasses) no better, at 20×
  // (the telescope Galileo ground for himself) a disc with small stars in a line beside it. Then the nights of
  // January 1610 go by, and the small stars move from one side of it to the other: they go round it.
  const Galileo = (P.x.GalileoCamera = {});
  // The four moons: how far out they go (Jupiter's radii) and how long round (days), and where each was to begin with.
  const MOONS = [[5.9, 1.769, 0.9], [9.4, 3.551, 3.6], [15, 7.155, 2.1], [26.4, 16.689, 5.0]];
  const NIGHTS = ['7 January 1610', '8 January', '10 January', '11 January', '12 January', '13 January', '15 January'], NIGHT_DAYS = [0, 1, 3, 4, 5, 6, 8];
  P.artifacts.galileoCamera = (a, t) => {
    const W = a.size[0], Hh = a.size[1] - BAR, view = Hh - 96;
    const zoomIn = [smooth(t, 0.12, 0.22), smooth(t, 0.3, 0.44)];   // 1× → 3×, 3× → 20×
    const zoom = Math.exp(mix(mix(0, Math.log(3), zoomIn[0]), Math.log(20), zoomIn[1])), level = zoomIn[1] > 0.5 ? 2 : zoomIn[0] > 0.5 ? 1 : 0;
    const nights = Math.min(1, Math.max(0, (t - 0.5) / 0.42)), n = Math.min(NIGHTS.length - 1, Math.floor(nights * NIGHTS.length)), day = NIGHT_DAYS[n];
    const white = (o = 1) => P.white(1, o);
    const chip = (label, on) => div({ width: on ? 34 : 26, height: on ? 34 : 26, borderRadius: '50%', background: 'rgba(0,0,0,0.5)', display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' },
      T(label, { size: on ? 11.5 : 9.5, weight: 'semibold', color: on ? P.sys('yellow') : white(), nowrap: true, digits: true }));
    const sky = P.Canvas(W, view, (ctx, w, h) => {
      ctx.fillStyle = '#04060c'; ctx.fillRect(0, 0, w, h);
      const cx = w / 2, cy = h * 0.46;
      // The field stars, drawing apart as the view closes in.
      let seed = 1610; const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296; };
      for (let k = 0; k < 70; k++) {
        const x = (rnd() - 0.5) * w * 1.1, y = (rnd() - 0.5) * h * 1.1, b = 0.25 + 0.6 * rnd(), s = Math.pow(zoom, 0.8);
        ctx.fillStyle = white(b / Math.sqrt(s)); ctx.fillRect(cx + x * s, cy + y * s, 1.2, 1.2);
      }
      // Jupiter: a point of light, then a disc with its two dark belts.
      const r = 0.42 * zoom;   // (its radius on screen: 8 points at 20×)
      const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, Math.max(7, r * 2.6)); g.addColorStop(0, 'rgba(255,244,214,0.95)'); g.addColorStop(0.35, 'rgba(255,236,190,0.35)'); g.addColorStop(1, 'rgba(255,236,190,0)');
      ctx.fillStyle = g; ctx.beginPath(); ctx.arc(cx, cy, Math.max(7, r * 2.6), 0, 2 * Math.PI); ctx.fill();
      if (r > 2) {
        ctx.beginPath(); ctx.arc(cx, cy, r, 0, 2 * Math.PI); ctx.fillStyle = '#f1dfb8'; ctx.fill();
        ctx.save(); ctx.clip(); ctx.fillStyle = 'rgba(150,100,60,0.55)'; ctx.fillRect(cx - r, cy - r * 0.38, 2 * r, r * 0.2); ctx.fillRect(cx - r, cy + r * 0.2, 2 * r, r * 0.2); ctx.restore();
      }
      // Its moons, in a line through it: seen only with the telescope, and not when in front of it or behind.
      const seen = smooth(zoom, 9, 17);
      if (seen > 0) for (const [far, period, phase] of MOONS) {
        const angle = phase + (2 * Math.PI * day) / period, x = far * Math.sin(angle);
        if (Math.abs(x) < 1.25) continue;
        ctx.fillStyle = white(0.95 * seen); ctx.beginPath(); ctx.arc(cx + x * r, cy + 0.03 * x * r, 2, 0, 2 * Math.PI); ctx.fill();
      }
    });
    return V({ spacing: 0, style: Object.assign({ background: '#000', color: '#fff', alignItems: 'stretch' }, full) },
      div({ position: 'relative', height: view, flex: 'none', overflow: 'hidden' },
        sky,
        // The date of the night, once the nights are going by.
        div({ position: 'absolute', left: 12, top: 10, opacity: smooth(t, 0.48, 0.54) }, T(NIGHTS[n] + ' · Padua', { size: 11, weight: 'semibold', color: white(0.9), nowrap: true, style: { textShadow: '0 1px 3px #000' } })),
        H({ spacing: 7, style: { position: 'absolute', left: 0, right: 0, bottom: 10, justifyContent: 'center' } }, chip(level === 0 ? '1×' : '1', level === 0), chip(level === 1 ? '3×' : '3', level === 1), chip(level === 2 ? '20×' : '20', level === 2))),
      H({ spacing: 16, style: { height: 26, justifyContent: 'center', flex: 'none' } },
        T('VIDEO', { size: 10, weight: 'semibold', color: white(0.7), nowrap: true }), T('SIDEREUS', { size: 10, weight: 'bold', color: P.sys('yellow'), nowrap: true }), T('PHOTO', { size: 10, weight: 'semibold', color: white(0.7), nowrap: true })),
      H({ style: { flex: '1 1 0', minHeight: 0, justifyContent: 'center' } },
        div({ width: 50, height: 50, borderRadius: '50%', border: '3px solid #fff', boxSizing: 'border-box', display: 'flex', alignItems: 'center', justifyContent: 'center' },
          div({ width: 38, height: 38, borderRadius: '50%', background: '#fff' }))));
  };
  P.views.galileoCamera = (t) => P.artifacts.galileoCamera({ size: [400, 470] }, t);
  // ---- ssh into the EUNUCHS system, 1405 to 1433: Zheng He's treasure fleets

  // A terminal: a login to the palace's other operating system (the court's eunuchs ran the Ming household, and one
  // of them, Zheng He, its fleets), and a session on it, typed a command at a time.
  const Eunuchs = (P.x.Eunuchs = {});
  // [when it starts (share of the event), the command typed at the prompt (null: just output), then the lines it prints (text, colour)].
  Eunuchs.session = [
    [0.03, 'ssh zhenghe@eunuchs.forbidden-city.ming', [['EUNUCHS System V, Release 1405 (Ming) · Directorate of Palace Servants', 'dim'], ['Last login: 1403, from yongle.throne', 'dim']], 'local'],
    [0.16, 'man', [['-bash: man: command not found', 'red']]],
    [0.25, 'whoami', [['zhenghe  (admiral; born Ma He, Yunnan; in the palace since he was a boy)', 'plain']]],
    [0.35, 'ls /fleet', [['treasure-ship/  horse-ship/  supply-ship/  troop-ship/  water-tanker/', 'blue'], ['317 ships, 27,800 crew', 'dim']]],
    [0.47, 'traceroute malindi', [[' 1 nanjing   2 champa   3 malacca   4 calicut   5 hormuz   6 malindi', 'plain'], [' 7 voyages, 28 years', 'dim']]],
    [0.6, 'scp giraffe.tar emperor@nanjing:/throne/', [['giraffe.tar                         100%   (filed on arrival as: qilin)', 'green']]],
    [0.72, 'sudo ./voyage --eighth', [['zhenghe is not in the sudoers file. This incident will be reported to the scholar-officials.', 'amber']]],
    [0.83, null, [['Broadcast message from ministry-of-war (1433): voyages cancelled. Shipyards closed.', 'red'], ['rm: /fleet/logs: removed (c. 1477)', 'red'], ['Connection to eunuchs.forbidden-city.ming closed.', 'dim']]],
  ];
  Eunuchs.searchText = Eunuchs.session.flatMap(([, cmd, out]) => (cmd ? [cmd] : []).concat(out.map((o) => o[0].trim())));
  P.artifacts.eunuchsShell = (a, t) => {
    const colors = { plain: P.white(0.9), dim: P.white(0.55), red: P.rgb(0.95, 0.4, 0.35), green: P.rgb(0.45, 0.85, 0.45), blue: P.rgb(0.45, 0.7, 1), amber: P.rgb(0.95, 0.8, 0.35) };
    const span = (text, color) => P.el('span', { style: { color } }, text);
    const M = (kids, color) => T(kids, { size: 11, design: 'monospaced', color: color || colors.plain, style: { whiteSpace: 'pre-wrap' } });
    const prompt = (local) => local ? [span('yongle@throne', colors.green), span(' ~ % ', P.white(0.6))] : [span('zhenghe@eunuchs', colors.amber), span(':~$ ', P.white(0.6))];
    const rows = [];
    let waiting = true;   // (a prompt with a cursor, once the last thing has finished)
    Eunuchs.session.forEach(([at, cmd, out, where], n) => {
      if (t < at) return;
      const typing = 0.055, typed = cmd ? cmd.slice(0, Math.round(cmd.length * Math.min(1, (t - at) / typing))) : '', done = !cmd || t >= at + typing + 0.012;
      if (cmd) rows.push(M([prompt(where === 'local'), span(typed, '#fff'), done ? null : span('█', P.white(0.8))]));
      if (done) out.forEach(([text, color], k) => { if (t >= at + (cmd ? typing + 0.012 : 0) + 0.012 * k) rows.push(M(text, colors[color])); });
      waiting = done && n < Eunuchs.session.length - 1;
    });
    const closed = t >= Eunuchs.session[Eunuchs.session.length - 1][0] + 0.04;
    if (waiting || closed) rows.push(M([prompt(closed || t < Eunuchs.session[0][0] + 0.07), span('█', P.white(0.8))]));
    return V({ align: 'leading', spacing: 2.5, style: Object.assign({ padding: 12, background: P.rgb(0.07, 0.08, 0.1), justifyContent: 'flex-start', boxSizing: 'border-box' }, full) }, rows);
  };
  P.views.eunuchsShell = (t) => P.artifacts.eunuchsShell({ size: [660, 400] }, t);
})();
