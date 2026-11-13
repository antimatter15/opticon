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
    const liked = t >= hitAt + 0.02;
    const tabs = 46;
    const fh = (W * 4) / 3, top = Math.max(0, (Hh - tabs - fh) / 2 - 6);
    const shadow = '0 1px 2px rgba(0,0,0,0.6)';
    const text = (s, o = {}) => T(s, Object.assign({ size: 11.5, color: white() }, o, { style: Object.assign({ textShadow: shadow }, o.style) }));
    // The rail on the right: who made it, then the buttons with their counts.
    const likes = Math.round(1902 * smooth(t, from, to)) + (liked ? 1 : 0);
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
      button('heart.fill', likes.toLocaleString('en-US'), { color: liked ? 'rgb(254, 44, 85)' : white(), style: { transform: `scale(${1 + 0.35 * smooth(t, hitAt + 0.02, hitAt + 0.04) * (1 - smooth(t, hitAt + 0.04, hitAt + 0.08))})` } }),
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
    const pop = smooth(t, hitAt, hitAt + 0.03) * (1 - smooth(t, hitAt + 0.07, hitAt + 0.12));
    const heart = Sym('heart.fill', { size: 78, color: 'rgb(254, 44, 85)', style: { position: 'absolute', left: W / 2 - 44, top: top + fh / 2 - 36, opacity: pop, transform: `scale(${0.6 + 0.5 * pop}) rotate(-12deg)`, filter: 'drop-shadow(0 2px 8px rgba(0,0,0,0.5))' } });
    const tab = (symbol, label, on) => V({ spacing: 2, style: { flex: '1 1 0' } }, Sym(symbol, { size: 15, color: white(on ? 1 : 0.6) }), T(label, { size: 9, color: white(on ? 1 : 0.6), nowrap: true }));
    const plus = div({ flex: '1 1 0', display: 'flex', justifyContent: 'center' },
      div({ width: 38, height: 25, borderRadius: 8, background: '#fff', boxShadow: '-3px 0 0 rgb(32, 213, 236), 3px 0 0 rgb(254, 44, 85)', display: 'flex', alignItems: 'center', justifyContent: 'center' },
        Sym('plus', { size: 12, weight: 'bold', color: '#000' })));
    return div(Object.assign({ position: 'relative', background: '#000', overflow: 'hidden', color: '#fff' }, full),
      // (The same frame behind, out of focus, where the picture doesn't reach.)
      filmFrame(n, { position: 'absolute', left: -30, top: -30, right: -30, bottom: tabs - 30, filter: 'blur(18px) brightness(0.55)' }),
      filmFrame(n, { position: 'absolute', left: 0, top, width: W, height: fh }),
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
        Sym('checkmark.circle', { size: 11, color: ink(0.5) }),
        T('Check Spelling While Typing', { size: 10.5, color: ink(0.6), nowrap: true }), Spacer(),
        T(`Learned words: ${count.toLocaleString('en-US')}`, { size: 10.5, weight: 'semibold', color: ink(0.75), digits: true, nowrap: true }),
        T('· first recorded in his plays', { size: 10.5, color: ink(0.45), nowrap: true })),
      menu);
  };
  P.views.spellcheck = (t) => P.artifacts.spellcheck({ size: SP_SIZE }, t);
})();
