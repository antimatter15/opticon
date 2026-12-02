// The page's shell and everything you can do in it: the timeline along the bottom (PrologueTimeline), the
// welcome card where the recordings begin (PrologueWelcomeCard), searching the history (CosmicSearch.swift),
// and the parts of Playback that apply before the first recording (PlaybackWindow.swift: PlaybackView's
// layout, PlaybackModel.setPrologue / scroll / search / selection / escape, the search panel, the yellow
// boxes over matches, the click hint, picking a range and a region).
//
// All interaction state lives in one object, `S`; `shell(S, now)` is a pure function from it to the DOM,
// morphed into the page at most once per animation frame. Nothing is kept in nodes: events are delegated
// from the root and find what they hit through data-act attributes.
//
//   P.app.start(root, {position, query})  takes over the page; resolves once the first complete draw is up
//   P.app.position / P.app.setPosition(p) where the history is (PlaybackModel.prologue / setPrologue)
//   (the rest of P.app is listed at the end of the file)
(function () {
  const P = window.P;
  const { div, el, T, H, V, Sym, Spacer } = P;

  // ---- what needs the app, and so does nothing here ---------------------------------------------------
  // Closing Playback (the ✕ and Esc with nothing left to back out of), "Ask Claude" and its agent picker,
  // Copy Image / Copy Text / Bookmark of a selected region, Save Video / Copy Video of a picked range, and
  // the recordings after the end of history (scrolling forward stops at the end, as it does in the app
  // while nothing has been recorded).
  const INERT = new Set(['ask-pick', 'task-copy', 'copy-image', 'copy-text', 'bookmark', 'save-video', 'copy-video']);

  // ---- the state ----------------------------------------------------------------------------------------
  const DEFAULT_SPAN = 200;            // PlaybackModel.defaultPrologueSpan
  const BOTTOM_CHROME = 250;           // PlaybackModel.bottomChromeHeight
  const HUD = 74;                      // PrologueTimeline's height (what measuringHeight reports)
  /// Its height here, as the desk is told it (P.Stage.hud): the same on every screen.
  const hud = () => (P.Stage ? P.Stage.hud(S.w) : HUD);
  const S = {
    p: 0,                              // PlaybackModel.prologue
    tasks: [],                         // what the agent has been asked (askAgent): [{id, prompt, asked, started, found, collapsed}]
    land: 0,                           // how far the landing page is scrolled (points); landHeight() and it's gone
    span: DEFAULT_SPAN,                // PlaybackModel.prologueSpan (the app never changes it: no pinch in the history)
    query: '',                         // PlaybackModel.query
    hits: [],                          // PlaybackModel.hits
    selectedHit: null,                 // PlaybackModel.selectedHit
    resultsDismissed: false,
    highlights: [],                    // PlaybackModel.prologueHighlights: [x, y, w, h] normalized, top-left
    hoverX: null,                      // PrologueTimeline.hoverX
    clip: null,                        // PlaybackModel.prologueClip: [lower, upper]
    selection: null,                   // PlaybackModel.selection: [x, y, w, h] normalized
    selectionCorner: 'bottomRight',
    chromeCollapsed: false,
    clickHint: null,                   // {x, y, at (ms), until (ms)}: PlaybackModel.clickHintShown / clickHintAt
    searchOffset: [0, 0],              // PlaybackModel.searchOffset
    searchDrag: [0, 0],                // SearchPanel's dragging
    focused: true,                     // the search field has the keyboard
    w: 1440, h: 900,
    epochDate: new Date(),             // (The date of the first recording; there is none here: now.)
  };

  // ---- CosmicSearch.swift --------------------------------------------------------------------------------
  const segmenter = typeof Intl !== 'undefined' && Intl.Segmenter ? new Intl.Segmenter(undefined, { granularity: 'grapheme' }) : null;
  /// A string's Characters, as Swift counts them.
  const characters = (s) => (segmenter ? Array.from(segmenter.segment(s), (x) => x.segment) : Array.from(s));

  /// Folding for [.caseInsensitive, .diacriticInsensitive]: the folded text and, for each of its UTF-16 units,
  /// the index in `s` of the Character it came from.
  const foldChar = (c) => c.normalize('NFD').replace(/\p{M}+/gu, '').toLowerCase();
  const foldCache = new Map();
  const folded = (s) => {
    let f = foldCache.get(s);
    if (f) return f;
    const chars = characters(s);
    let text = '';
    const from = [];
    for (let i = 0; i < chars.length; i++) {
      const c = foldChar(chars[i]);
      for (let k = 0; k < c.length; k++) from.push(i);
      text += c;
    }
    f = { text, from, chars };
    if (foldCache.size < 20000) foldCache.set(s, f);
    return f;
  };
  const foldWord = (w) => { let out = ''; for (const c of characters(w)) out += foldChar(c); return out; };

  /// text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) as [first, past-the-last] Characters, or null.
  const rangeOf = (s, word) => {
    const w = foldWord(word);
    if (!w) return null;
    const f = folded(s);
    let at = f.text.indexOf(w);
    // (A match has to start and end on a Character's edge.)
    while (at >= 0) {
      const end = at + w.length;
      const startsClean = at === 0 || f.from[at - 1] !== f.from[at];
      const endsClean = end === f.text.length || f.from[end - 1] !== f.from[end];
      if (startsClean && endsClean) return [f.from[at], f.from[end - 1] + 1];
      at = f.text.indexOf(w, at + 1);
    }
    return null;
  };
  const matches = (text, words) => words.every((w) => rangeOf(text, w) !== null);

  /// Every piece of text inside an artifact (its titles, lines, captions…), skipping picture names: what
  /// Swift's Mirror walk collects, from the exported values ({case, args, labels} is an enum's payload).
  const isKey = /^[a-z0-9-]+$/;
  const strings = (value, out = []) => {
    if (typeof value === 'string') { if (!isKey.test(value)) out.push(value); return out; }
    if (Array.isArray(value)) { for (const v of value) strings(v, out); return out; }
    if (value && typeof value === 'object') {
      if (typeof value.case === 'string' && Object.keys(value).every((k) => k === 'case' || k === 'args' || k === 'labels')) {
        if (value.args) strings(value.args, out);
        return out;
      }
      for (const k of Object.keys(value)) strings(value[k], out);
    }
    return out;
  };

  /// A bit of `text` around the first match, with the match in [brackets] (shown bold).
  const snippet = (text, word) => {
    const flat = text.replace(/\n/g, ' ').replace(/\[/g, '(').replace(/\]/g, ')');
    const r = rangeOf(flat, word);
    if (!r) return flat;
    const chars = folded(flat).chars;
    const before = chars.slice(Math.max(0, r[0] - 40), r[0]), after = chars.slice(r[1], r[1] + 60);
    return (before.length === 40 ? '…' : '') + before.join('') + '[' + chars.slice(r[0], r[1]).join('') + ']' + after.join('') + (after.length === 60 ? '…' : '');
  };

  /// Everything searchable at chapter i's event k, in the order the app looks through it.
  const textsCache = new Map();
  const textsOf = (i, k) => {
    const key = i * 1000 + k;
    // (Only kept once every file that adds to it has loaded.)
    if (textsCache.has(key)) return textsCache.get(key);
    const CP = P.CP, c = CP.chapters[i], e = c.events[k];
    const X = P.x || {};
    let complete = true;
    const texts = [`${e.when}: ${e.text}`];
    const a = ((P.data.artifacts || {})[i] || {})[k];
    if (a) { strings(a.args || [], texts); texts.push(...(a.searchText || [])); }
    if (X.EarlyDialog && X.EarlyDialog.table) {
      const d = (X.EarlyDialog.table[i] || {})[k];
      if (d) texts.push(...(d.searchText || []));
    } else complete = false;
    if (i === 0) { if (X.BIOSBoot && X.BIOSBoot.searchText) texts.push(...X.BIOSBoot.searchText); else complete = false; }
    if (P.Setup && P.Setup.chapters) {
      const ch = P.Setup.chapters;
      const inside = ch.contains ? ch.contains(i) : i >= ch[0] && i <= ch[ch.length - 1];
      if (inside) { try { texts.push(...P.Setup.searchText(i, k)); } catch (err) { complete = false; } }
    } else complete = false;
    const n = ((P.data.notifications || {})[i] || {})[k];
    if (n) texts.push(`${n[0]}: ${n[2]}`);
    // (The Wi-Fi menu the cursor opens, at the event it's opened at.)
    if (X.WifiMenu && X.WifiMenu.here) { if (X.WifiMenu.here(i, k)) texts.push(...X.WifiMenu.searchText); } else complete = false;
    const XA = X.XtinctionApp;
    const post = (p) => `${p.name} ${p.handle}: ${p.text}`;
    if (i === 12) { if (XA) texts.push(...XA.posts.filter((p) => p.stage === k).map(post)); else complete = false; }
    if (a && a.case === 'xtinction') {
      if (XA) {
        const stage = a.args[0];
        if (stage === XA.iceAge) texts.push(...XA.posts.filter((p) => p.stage === stage).map(post));
        texts.push(...(XA.culls[stage] || []).map((x) => `${x.name} ${x.handle}` + (x.note !== null && x.note !== undefined ? ` · ${x.note}` : '')));
      } else complete = false;
    }
    if (k === 0) texts.push(c.title, c.article);
    if (complete) textsCache.set(key, texts);
    return texts;
  };

  /// CosmicPrologue.search(query): matches, newest first, one per event at most (60 at most).
  /// Each is {frameIndex, app, snippet, prologue, when, id}: TextDatabase.SearchHit's parts that the history fills in.
  const search = (query) => {
    const CP = P.CP;
    const words = query.split(/\s+/u).filter((w) => w.length);
    if (!words.length || !CP) return [];
    const hits = [];
    for (let i = CP.chapters.length - 1; i >= 0; i--) {
      const c = CP.chapters[i];
      if (!c.events.length || i > CP.lastHistoryChapter) continue;
      let at = CP.starts[i];
      const positions = [];
      for (const e of c.events) { positions.push(at + e.weight * CP.unit * 0.5); at += e.weight * CP.unit; }
      for (let k = c.events.length - 1; k >= 0; k--) {
        const text = textsOf(i, k).find((t) => matches(t, words));
        if (text === undefined) continue;
        const p = positions[k];
        hits.push({ frameIndex: i * 1000 + k, app: c.title, snippet: snippet(text, words[0]), prologue: p, when: CP.yearText(p, new Date()),
          id: `prologue#${i * 1000 + k}#0.0#false#false#${p}` });
        if (hits.length >= 60) return hits;
      }
    }
    return hits;
  };

  // ---- TextDatabase.searchTerms / queryTerms / isSearchable (Database.swift) ---------------------------------
  const searchTerms = (raw) => raw.toLowerCase().split(/[^\p{L}\p{M}\p{N}]+/u).filter((t) => t.length);
  /// The words actually searched: single letters and digits are skipped; a single non-Latin character is kept.
  const queryTerms = (raw) => searchTerms(raw).filter((t) => characters(t).length >= 2 || /[^\x00-\x7f]/.test(t));
  const isSearchable = (raw) => queryTerms(raw).length > 0;

  // ---- MatchWords (TextIndex.swift): which words of a line a search's words pick out ---------------------
  const MatchWords = (() => {
    const small = new Set(('a an the to of in on at by as is it be or and not no for but if so do we he she me my us am are was has had his her its our ' +
      'you all any can did get him how may new now one out see two who up that this with from have what when will your they them then than been were').split(' '));
    const isSmall = (p, terms) => small.has(terms[p]) && new Set(terms).size > 1;
    /// The words ([start, end) in UTF-16 units), and which of the query's words (by place in it) each one matches.
    const words = (text, terms) => {
      const wanted = terms.map(foldWord);
      const out = [];
      const re = /(?:[\p{L}\p{N}]\p{M}*)+/gu;
      let m;
      while ((m = re.exec(text))) {
        const word = foldWord(m[0]);
        const which = [];
        for (let p = 0; p < wanted.length; p++) if (isSmall(p, terms) ? word === wanted[p] : word.startsWith(wanted[p])) which.push(p);
        out.push({ range: [m.index, m.index + m[0].length], terms: which });
      }
      return out;
    };
    const closeBy = (ws, terms) => {
      const reach = new Set(terms).size + 1;
      return ws.map((w, n) => {
        if (!w.terms.length) return 0;
        const found = new Set();
        for (let m = Math.max(0, n - reach); m <= Math.min(ws.length - 1, n + reach); m++) for (const p of ws[m].terms) found.add(terms[p]);
        return found.size;
      });
    };
    const ranges = (text, terms, near) => {
      const ws = words(text, terms), close = closeBy(ws, terms);
      const out = [];
      ws.forEach((w, n) => { if (w.terms.some((p) => !isSmall(p, terms) || near <= 1 || close[n] >= near)) out.push(w.range); });
      return out;
    };
    const near = (texts, terms) => {
      let most = 0;
      for (const text of texts) {
        const ws = words(text, terms);
        closeBy(ws, terms).forEach((count, n) => { if (ws[n].terms.some((p) => isSmall(p, terms))) most = Math.max(most, count); });
      }
      return most < 2 ? 0 : Math.max(2, Math.trunc((most * 2 + 2) / 3));
    };
    return { small, ranges, near };
  })();

  // ---- the model (PlaybackModel, while in the history) ---------------------------------------------------
  let highlightTimer = null;
  /// PlaybackModel.refreshPrologueHighlights: the boxes go at once, and come back once the scene has stopped
  /// moving for 0.3 s (the app reads the words off a picture of the scene then; here they're found in the DOM).
  const refreshHighlights = () => {
    if (highlightTimer) { clearTimeout(highlightTimer); highlightTimer = null; }
    if (S.highlights.length) { S.highlights = []; invalidate(); }
    if (!queryTerms(S.query).length || !isSearchable(S.query)) return;
    highlightTimer = setTimeout(() => { highlightTimer = null; findHighlights(); }, 300);
  };
  const findHighlights = () => {
    flush();
    S.highlights = locateHighlights(queryTerms(S.query));
    invalidate();
  };

  /// PlaybackModel.setPrologue. (Past the end there would be the recordings: there are none.)
  const setPrologue = (p) => {
    if (!isFinite(p)) return;
    const CP = P.CP;
    const next = p > CP.end ? CP.end : Math.max(0, p);
    if (S.selection && p !== S.p) setSelection(null);
    if (next === S.p) return;
    // (Going anywhere in the history, by the timeline or a search, leaves the landing page: all but its last section.)
    if (!S.noLanding) { const z = landSizes(); S.land = next >= LAND_P ? z.total : z.lastTop + (next / LAND_P) * (z.total - z.lastTop); }
    S.p = next;
    refreshHighlights();
    invalidate();
  };

  /// PlaybackModel.scroll(delta:precise:): positive delta moves back in time.
  const scroll = (delta, precise) => {
    // The landing page comes before the history: it scrolls away first, and comes back at the very beginning.
    const total = landHeight();
    if (!S.noLanding && (S.land < total || (S.p <= LAND_P && delta > 0))) {
      const px = -delta * (precise ? 1 : 60), next = S.land + px;
      setLand(next);
      if (next <= total) return;
      delta = -(next - total) / (precise ? 1 : 60);
    }
    setPrologue(S.p - delta * (precise ? 0.02 : 0.6) * S.span / DEFAULT_SPAN);
  };
  /// The landing page has a stretch of the timeline of its own, before the Big Bang: LAND_UNITS of the axis.
  /// Its last section (the download button alone on the page) scrolls away over the first LAND_P of the history,
  /// so the BIOS comes up behind it. axis() is where the playhead is counting the landing page (negative on
  /// it); goAxis(u) goes there.
  const LAND_UNITS = 14, LAND_P = 1.3;
  const landP = (land) => { const z = landSizes(); return LAND_P * P.clamp((land - z.lastTop) / (z.total - z.lastTop), 0, 1); };
  const axis = () => { const z = landSizes(); return S.land < z.lastTop ? -(1 - S.land / z.lastTop) * LAND_UNITS : S.p; };
  const goAxis = (u) => {
    if (u >= 0) { setPrologue(u); return; }
    setLand((1 + Math.max(-LAND_UNITS, u) / LAND_UNITS) * landSizes().lastTop);
  };
  /// How far the landing page has been scrolled, in points: 0 is its top, landHeight() is gone (the history).
  /// Where the landing page's own scroller last was (or was last put): see flush.
  let landScrolled = 0;
  const landScroll = (e) => {
    const n = e.target;
    if (!n || !n.classList || !n.classList.contains('ld-scroller') || !n._synced) return;
    landScrolled = Math.min(landHeight(), Math.max(0, n.scrollTop));
    setLand(landScrolled);
  };
  /// Where the page was (how far down the landing page, the moment in the history and the zoom), kept across
  /// a reload of this tab (see start).
  const PLACE_KEY = 'opticon.place';
  const savedPlace = () => {
    try {
      const at = JSON.parse(sessionStorage.getItem(PLACE_KEY) || 'null');
      return at && isFinite(at.land) && isFinite(at.p) && isFinite(at.span) ? at : null;
    } catch (e) { return null; }
  };
  const savePlace = () => {
    try { sessionStorage.setItem(PLACE_KEY, JSON.stringify({ land: Math.round(S.land), p: S.p, span: S.span })); } catch (e) {}
  };
  /// Where on the landing page a link's #name is (how far down, in points), or null if it names nothing there:
  /// #history, its last part ("Before your first recording, there was everything else."), and #top.
  const landAt = (hash) => {
    const name = String(hash || '').replace(/^#/, '').toLowerCase();
    return name === 'history' ? landSizes().lastTop : name === 'top' ? 0 : null;
  };
  const setLand = (y) => {
    const next = Math.min(landHeight(), Math.max(0, y));
    if (next === S.land) return;
    S.land = next;
    const p = landP(next);
    if (p !== S.p) { if (S.selection) setSelection(null); S.p = p; refreshHighlights(); }
    invalidate();
  };

  /// ScrollAxisLock: a scroll that's clearly along one axis counts along that axis alone.
  const axisLock = {
    last: -Infinity, travelled: [0, 0], wheel: false,
    weights() {
      const total = this.travelled[0] + this.travelled[1];
      if (!(total > 0)) return [1, 1];
      const sure = this.wheel ? 1 : Math.min(1, total / 14);
      const weight = (share) => 1 - sure * (1 - P.smooth(share, 0.35, 0.65));
      return [weight(this.travelled[0] / total), weight(this.travelled[1] / total)];
    },
    /// dy, dx as NSEvent's scrollingDeltaY / scrollingDeltaX; `now` in seconds.
    delta(dy, dx, precise, began, now) {
      if (began || now - this.last > 0.25) this.travelled = [0, 0];
      this.last = now;
      this.wheel = !precise;
      this.travelled[0] += Math.abs(dx);
      this.travelled[1] += Math.abs(dy);
      const [h, v] = this.weights();
      return v * -dy + h * (precise ? dx : -dx);
    },
  };

  /// The query changed (PlaybackModel.query's didSet and scheduleSearch).
  const setQuery = (q) => {
    q = String(q === null || q === undefined ? '' : q);
    if (q === S.query) return;
    S.query = q;
    S.resultsDismissed = false;
    const trimmed = q.replace(/^ +| +$/g, '');
    S.hits = isSearchable(trimmed) ? search(trimmed) : [];
    S.selectedHit = null;
    listAnchor = 'bottom';
    refreshHighlights();
    invalidate();
  };
  const selectHit = (i) => {
    if (!(i >= 0 && i < S.hits.length)) return;
    S.selectedHit = i;
    listAnchor = 'selected';
    setPrologue(S.hits[i].prologue);
    invalidate();
  };
  /// The next older match (↑), or newer with `backwards` (↓); ↓ from the newest un-highlights it.
  const nextHit = (backwards = false) => {
    if (!S.hits.length) return;
    S.resultsDismissed = false;
    invalidate();
    if (S.selectedHit === null) { if (!backwards) selectHit(0); return; }
    if (backwards) { if (S.selectedHit === 0) S.selectedHit = null; else selectHit(S.selectedHit - 1); }
    else selectHit(Math.min(S.hits.length - 1, S.selectedHit + 1));
  };
  /// Return outside the field: picks the first result if none is picked yet.
  const submitSearch = () => { if (S.selectedHit === null && S.hits.length) selectHit(0); };
  /// Return in the field: with a result highlighted, puts the results away (keeping the query); otherwise
  /// the app asks the agent, if one is installed (none here), or else picks the first result.
  const submitSearchOrAsk = () => {
    if (S.selectedHit !== null) { S.resultsDismissed = true; invalidate(); return; }
    if (!askAgent()) submitSearch();
  };

  // ---- asking the agent (PlaybackModel.askAgent, AgentRunner): on the web a stand-in, which goes through the
  // motions the real one does and answers with what the history itself has on the question.
  const TASK_STEPS = [
    [0, 'info', () => 'Reading the Opticon skill…'],
    [1.1, 'tool', (t) => `sqlite3 opticon.sqlite "select time, app, snippet(frames_fts) from frames_fts where frames_fts match '${t.terms.join(' ')}'"`],
    [2.5, 'tool', () => 'sqlite3 opticon.sqlite "select time, text from captions order by time desc limit 40"'],
    [3.7, 'thinking', () => 'Looking at what was on screen at those moments…'],
    [4.9, 'tool', () => 'ffmpeg -ss 00:00:42 -i 16-02-00.mp4 -frames:v 1 moment.png'],
  ];
  const TASK_SECONDS = 6.2;
  let taskTimer = null, taskCount = 0;
  const taskElapsed = (t, now) => Math.min(TASK_SECONDS, (now - t.started) / 1000);
  const taskDone = (t, now) => (now - t.started) / 1000 >= TASK_SECONDS;
  /// Runs the query through the agent; its progress and answer show next to the search bar. False if there's nothing to ask.
  const askAgent = () => {
    const q = S.query.replace(/^\s+|\s+$/g, '');
    if (q === '') return false;
    // What the history has on it: the best few moments for the question's words (the longest words first).
    const terms = queryTerms(q).slice().sort((a, b) => b.length - a.length);
    const found = [], seen = new Set();
    for (const hits of [isSearchable(q) ? search(q) : []].concat(terms.filter((t) => isSearchable(t)).map((t) => search(t)))) {
      for (const h of hits) { if (found.length < 3 && !seen.has(h.prologue)) { seen.add(h.prologue); found.push(h); } }
    }
    S.tasks.push({ id: ++taskCount, prompt: q, terms: terms.length ? terms : [q], asked: new Date(), started: Date.now(), found, collapsed: false });
    if (S.tasks.length > 4) S.tasks.shift();
    setQuery('');   // sent: the bar is ready for the next search or question
    // (It moves by the clock, not by the position: draw again while one is running.)
    if (!taskTimer) taskTimer = setInterval(() => {
      const now = Date.now();
      if (!S.tasks.some((t) => !taskDone(t, now - 400))) { clearInterval(taskTimer); taskTimer = null; }
      invalidate();
    }, 200);
    invalidate();
    return true;
  };
  const removeTask = (id) => { S.tasks = S.tasks.filter((t) => t.id !== id); invalidate(); };
  const toggleTask = (id) => { const t = S.tasks.find((x) => x.id === id); if (t && taskDone(t, Date.now())) { t.collapsed = !t.collapsed; invalidate(); } };

  const setChromeCollapsed = (collapsed) => {
    if (collapsed === S.chromeCollapsed) return;
    S.chromeCollapsed = collapsed;
    if (!collapsed) S.focused = true;   // (the field takes the keyboard when it appears)
    invalidate();
  };
  const setSelection = (r) => {
    S.selection = r;
    if (r === null && S.chromeCollapsed) setChromeCollapsed(false);
    invalidate();
  };
  /// A drag across the desktop, from a to b (normalized).
  const dragSelection = (a, b) => {
    S.selectionCorner = (b[1] >= a[1] ? 'bottom' : 'top') + (b[0] >= a[0] ? 'Right' : 'Left');
    setSelection([Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.abs(a[0] - b[0]), Math.abs(a[1] - b[1])]);
    if (Math.max(a[1], b[1]) * S.h > S.h - BOTTOM_CHROME) setChromeCollapsed(true);
  };
  const endDragSelection = () => {
    const s = S.selection;
    if (s && (s[2] * S.w < 6 || s[3] * S.h < 6)) setSelection(null);
  };
  /// A plain click on the history: clears a selection, or (with none) shows the hint for a moment.
  const clickedScreen = (x, y) => {
    if (S.selection) { setSelection(null); return; }
    const now = performance.now();
    S.clickHint = { x, y, at: now, until: now + 200 + 2200 };
    invalidate();
  };
  const clearClip = () => { if (S.clip) { S.clip = null; invalidate(); } };
  /// On a small screen (a phone) there's no search bar: it would take up too much of it.
  const searchHidden = () => (P.Stage ? P.Stage.searchHidden(S.w, S.h) : S.w < 600 || S.h < 560);
  const focusSearch = () => {
    if (searchHidden()) return;
    if (S.chromeCollapsed) { setSelection(null); setChromeCollapsed(false); }
    S.focused = true;
    invalidate();
  };
  /// Esc: backs out of the topmost thing (a selection, a picked range, the search), one per press. False when
  /// there's nothing left but to close Playback (which a web page can't).
  const escape = () => {
    if (S.selection) setSelection(null);
    else if (S.clip) clearClip();
    else if (S.query !== '') setQuery('');
    else return false;
    return true;
  };

  /// "1844 – 1903 · 12 s" (PlaybackModel.clipSummary, ClipExporter.historyFrameCount).
  const clipSummary = (r) => {
    const seconds = Math.min(180, (r[1] - r[0]) / 1.5);
    const frames = Math.max(1, Math.trunc(seconds * 30));
    return `${P.CP.yearText(r[0], S.epochDate)} – ${P.CP.yearText(r[1], S.epochDate)} · ${Math.round(frames / 30)} s`;
  };

  // ---- the matches on the desktop (HighlightLocator, from the DOM) ------------------------------------------
  /// Where the query's words are on the scene as drawn: [x, y, w, h] normalized, top-left. The app reads the
  /// words off a picture of the scene with Vision (a line at a time); here each piece of text in the scene is a
  /// line, and a word counts if it can be seen (not faded out, clipped away or under another window).
  const locateHighlights = (terms) => {
    if (!terms.length || !sceneNode || !sceneNode.isConnected) return [];
    const box = sceneHost.getBoundingClientRect();
    if (!(box.width > 0 && box.height > 0)) return [];
    const info = new Map();
    /// How opaque an element is with everything around it, where it's clipped to, and how big it's drawn.
    const seen = (e) => {
      if (e === sceneHost || !e) return { opacity: 1, clip: [box.left, box.top, box.right, box.bottom], shown: true };
      let s = info.get(e);
      if (s) return s;
      const up = seen(e.parentElement);
      const cs = getComputedStyle(e);
      let clip = up.clip;
      if (cs.overflowX !== 'visible' || cs.overflowY !== 'visible' || (cs.clipPath && cs.clipPath !== 'none')) {
        const r = e.getBoundingClientRect();
        clip = [Math.max(clip[0], r.left), Math.max(clip[1], r.top), Math.min(clip[2], r.right), Math.min(clip[3], r.bottom)];
      }
      s = { opacity: up.opacity * parseFloat(cs.opacity === '' ? 1 : cs.opacity), clip, shown: up.shown && cs.display !== 'none' && cs.visibility !== 'hidden',
        fontSize: parseFloat(cs.fontSize) || 13, lineHeight: parseFloat(cs.lineHeight) || 0, color: cs.color };
      info.set(e, s);
      return s;
    };
    const lines = [];
    const walker = document.createTreeWalker(sceneNode, NodeFilter.SHOW_TEXT);
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
      if (!/\S/.test(n.data) || !n.parentElement) continue;
      const s = seen(n.parentElement);
      if (!s.shown || s.opacity < 0.25) continue;
      lines.push(n);
    }
    const near = MatchWords.near(lines.map((n) => n.data), terms);
    const out = [];
    const range = document.createRange();
    for (const n of lines) {
      const found = MatchWords.ranges(n.data, terms, near);
      if (!found.length) continue;
      const parent = n.parentElement, s = seen(parent);
      for (const [a, b] of found) {
        range.setStart(n, a); range.setEnd(n, b);
        for (const r of range.getClientRects()) {
          if (!(r.width > 0.5 && r.height > 0.5)) continue;
          // Clipped away (scrolled out of its window, cut off by an ellipsis)?
          const x0 = Math.max(r.left, s.clip[0]), x1 = Math.min(r.right, s.clip[2]), y0 = Math.max(r.top, s.clip[1]), y1 = Math.min(r.bottom, s.clip[3]);
          if (x1 - x0 < r.width * 0.5 || y1 - y0 < r.height * 0.5) continue;
          // Under another window?
          const cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
          let top = null;
          for (const e of document.elementsFromPoint(cx, cy)) { if (sceneNode.contains(e)) { top = e; break; } }
          if (top && top !== sceneNode && !(parent.contains(top) || top.contains(parent))) {
            // (Something drawn over the text that belongs to the same window part is fine: an overlay, a tint.)
            let shared = parent;
            for (let d = 0; d < 3 && shared.parentElement && shared !== sceneNode; d++) shared = shared.parentElement;
            if (!shared.contains(top)) continue;
          }
          // Vision's box hugs the word: a little taller than the font's size (as drawn) and a little wider than its letters.
          const scale = s.lineHeight > 0 ? r.height / s.lineHeight : 1;
          const letters = s.fontSize * scale * GLYPH_BOX;
          const y = r.top + (r.height - letters) / 2 + s.fontSize * scale * GLYPH_SHIFT;
          out.push([(x0 - 1.5 - box.left) / box.width, (y - box.top) / box.height, (x1 - x0 + 3) / box.width, letters / box.height]);
        }
      }
    }
    return out;
  };
  /// The height of the box Vision gives a word, as a share of the font size, and how far below the line's
  /// middle its middle is (fitted to the app's pictures).
  let GLYPH_BOX = 1.12, GLYPH_SHIFT = 0.13;

  // ---- drawing ---------------------------------------------------------------------------------------------
  const css = `
    .tl-mat { -webkit-backdrop-filter: blur(30px) saturate(1.8) brightness(0.75); backdrop-filter: blur(30px) saturate(1.8) brightness(0.75); background: rgba(52, 40, 40, 0.37); }
    .tl-mat.tl-hint { background: rgba(30, 30, 30, 0.82); }
    .tl-field { -webkit-appearance: none; appearance: none; border: 0; outline: 0; background: transparent; margin: 0; padding: 0; min-width: 0;
      -webkit-user-select: text; user-select: text; cursor: text; }
    .tl-field::placeholder { color: var(--tl-placeholder); -webkit-text-fill-color: var(--tl-placeholder); opacity: 1; }
    .tl-scroll { overflow-x: hidden; overflow-y: auto; scrollbar-width: none; overscroll-behavior: contain; }
    .tl-scroll::-webkit-scrollbar { display: none; }
    .tl-tool { background: rgba(255, 255, 255, 0.08); }
    .tl-tool:hover { background: var(--tl-accent); }
    .tl-tool:hover .tl-short { color: rgba(255, 255, 255, 0.75) !important; }
    .tl-tool.tl-off, .tl-tool.tl-off:hover { background: rgba(255, 255, 255, 0.08); opacity: 0.4; }
    .tl-tool.tl-off:hover .tl-short { color: inherit !important; }
    .tl-nub { background: rgb(33, 33, 33); color: rgba(255, 255, 255, 0.8); }
    .tl-nub:hover { background: rgb(56, 56, 56); color: #fff; }
    .tl-ask.tl-dim { background: rgba(255, 255, 255, 0.1); }
    .tl-ask.tl-dim:hover { background: rgba(255, 255, 255, 0.16); }
    .tl-ask.tl-lit { background: var(--tl-accent-40); }
    .tl-ask.tl-lit:hover { background: var(--tl-accent-55); }
    .tl-grab { cursor: grab; }
    [data-act="band"] { touch-action: none; }
    /* On a touch screen: no blurring of what's behind (a phone redraws it for every frame of a scroll). */
    .tl-lite .tl-mat { -webkit-backdrop-filter: none; backdrop-filter: none; background: rgba(40, 33, 33, 0.9); }
    .tl-lite .ld-panel, .tl-lite .tl-task { -webkit-backdrop-filter: none; backdrop-filter: none; }
    .tl-task { background: rgba(22, 22, 24, 0.93); -webkit-backdrop-filter: blur(20px); backdrop-filter: blur(20px); }
    .tl-moment { cursor: pointer; }
    .tl-moment:hover { background: rgba(255, 255, 255, 0.13) !important; }
    .ld-scroller { position: absolute; left: 0; top: 0; overflow-x: hidden; overflow-y: scroll; pointer-events: auto; touch-action: pan-y; overscroll-behavior: none; scrollbar-width: none; -webkit-overflow-scrolling: touch; }
    .ld-scroller::-webkit-scrollbar { display: none; }
    .ld-page { position: relative; color: #fff; }
    .ld-back { position: absolute; inset: 0; background: rgba(0, 0, 0, 0.3); pointer-events: none; }
    .ld-section { display: flex; align-items: center; justify-content: center; }
    .ld-col { display: flex; flex-direction: column; align-items: flex-start; }
    /* The first screen's rain of windows from the history (wide screens): each falls at its own pace, from above the
       screen to below it, and starts again; the nearer ones bigger, brighter and faster. Faded in at the top and out
       at the bottom. Without motion (if that's asked for), they stay where they are. */
    .ld-rain { position: absolute; top: 0; right: 0; overflow: hidden; pointer-events: none; -webkit-user-select: none; user-select: none; }
    .ld-rain { animation: ld-rain-in 1.6s ease-out; }
    @keyframes ld-rain-in { from { opacity: 0; } to { opacity: 1; } }
    .ld-drop { position: absolute; top: 0; will-change: transform; pointer-events: auto; }
    /* Over a window of the rain: where they're from, and how to get there. */
    .ld-rain-tip { position: fixed; z-index: 1000; pointer-events: none; display: flex; align-items: center; gap: 6px; padding: 6px 11px; border-radius: 9px;
      background: rgba(28, 28, 30, 0.92); box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.12), 0 8px 24px rgba(0, 0, 0, 0.4); color: rgba(255, 255, 255, 0.9);
      font: 500 12.5px -apple-system, BlinkMacSystemFont, sans-serif; white-space: nowrap; opacity: 0; transition: opacity 0.15s ease-out; }
    .ld-rain-tip.ld-on { opacity: 1; }
    .ld-rain-tip::after { content: ''; position: absolute; left: var(--caret, 50%); top: 100%; margin-left: -6px; border: 6px solid transparent; border-top-color: rgba(28, 28, 30, 0.92); }
    .ld-rain-tip.ld-below::after { top: auto; bottom: 100%; border-top-color: transparent; border-bottom-color: rgba(28, 28, 30, 0.92); }
    .ld-drop > div { transform-origin: 0 0; }
    /* The page's words can be picked and copied (the pictures beside them are drawings, and stay as they are). */
    /* The page's words can be selected and copied, as on any page (a click on its empty parts lets a selection go); its pictures can't. */
    .ld-page { -webkit-user-select: text; user-select: text; cursor: auto; }
    .ld-page .ld-button, .ld-page img, .ld-page .ld-badge, .ld-page .ld-show { -webkit-user-select: none; user-select: none; cursor: default; }
    .ld-page ::selection { background: rgba(120, 150, 255, 0.45); }
    .ld-panel { padding: 40px 44px; margin: 0 -44px; box-sizing: content-box; border-radius: 22px; background: rgba(0, 0, 0, 0.78); -webkit-backdrop-filter: blur(14px); backdrop-filter: blur(14px); }
    .ld-icon { width: 96px; height: 96px; display: block; margin-left: -8px; }
    .ld-name { font-size: 15px; font-weight: 600; letter-spacing: 0.02em; color: rgba(255, 255, 255, 0.55); margin-top: 18px; }
    .ld-title { font-size: clamp(34px, 5.2vw, 60px); line-height: 1.05; font-weight: 700; letter-spacing: -0.02em; margin-top: 8px; text-wrap: balance; }
    /* The first section's heading, as the link preview has it (scripts/og-image.html): heavier, tighter, "Everything." in the timeline's colours. */
    .ld-title.ld-hero { font-size: clamp(40px, 6vw, 72px); line-height: 0.98; font-weight: 800; letter-spacing: -0.035em; }
    .ld-short .ld-icon { width: 64px; height: 64px; margin-left: -5px; }
    .ld-short .ld-name { margin-top: 10px; }
    .ld-short .ld-lead { font-size: 16px; margin-top: 12px; }
    .ld-short .ld-row { margin-top: 18px; }
    .ld-short .ld-scroll { margin-top: 22px; }
    .ld-grad { background: linear-gradient(90deg, #ffd98c, #f2805c 55%, #c58cff); -webkit-background-clip: text; background-clip: text; color: transparent; }
    .ld-grad::selection { color: #fff; }
    .ld-title.ld-small { font-size: clamp(28px, 3.8vw, 44px); margin-top: 0; }
    .ld-lead { font-size: clamp(16px, 1.6vw, 20px); line-height: 1.5; color: rgba(255, 255, 255, 0.7); margin-top: 20px; max-width: 640px; text-wrap: pretty; }
    .ld-row { display: flex; align-items: center; gap: 16px; margin-top: 30px; flex-wrap: wrap; }
    .ld-note { font-size: 13px; color: rgba(255, 255, 255, 0.45); }
    .ld-button { display: inline-flex; align-items: center; gap: 7px; flex: none; height: 30px; padding: 0 13px; border-radius: 15px; background: var(--tl-accent); color: #fff; font-size: 13px; font-weight: 600; text-decoration: none; white-space: nowrap; cursor: pointer; pointer-events: auto; }
    .ld-button.ld-big { height: 42px; padding: 0 20px; border-radius: 21px; font-size: 15px; gap: 9px; }
    .ld-button:hover { filter: brightness(1.15); }
    .ld-button:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }
    .ld-scroll { display: flex; align-items: center; gap: 8px; margin-top: 56px; font-size: 13px; color: rgba(255, 255, 255, 0.45); }
    .ld-wide { display: grid; align-items: center; }
    .ld-feature { display: flex; gap: 24px; align-items: flex-start; }
    .ld-show { display: flex; align-items: center; min-width: 0; }
    .ld-show-in { display: flex; align-items: center; justify-content: center; transform-origin: 0 0; }
    .ld-search { display: flex; flex-direction: column; justify-content: flex-end; }
    .ld-aside { display: flex; align-items: flex-start; gap: 10px; max-width: 320px; font-size: 14px; line-height: 1.5; color: rgba(255, 255, 255, 0.45); }
    .ld-aside .sym { margin-top: 4px; }
    .ld-screen { width: min(100%, 560px); border-radius: 12px; background: #15151a; box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.1), 0 20px 60px rgba(0, 0, 0, 0.5); position: relative; padding-bottom: 26px; }
    .ld-screen-bar { display: flex; gap: 7px; padding: 11px 12px; border-bottom: 1px solid rgba(255, 255, 255, 0.07); }
    .ld-screen-body { display: flex; flex-direction: column; gap: 11px; padding: 18px 22px 6px; }
    .ld-picked { position: relative; margin: 4px -8px; padding: 10px 12px; }
    .ld-picked-text { font: 12px/1.6 ui-monospace, SFMono-Regular, Menlo, monospace; color: rgba(255, 255, 255, 0.85); white-space: pre; overflow: hidden; }
    .ld-picked-text::first-line { color: #ff8a80; }
    .ld-cross { position: absolute; width: 17px; height: 17px; margin: -8.5px 0 0 -8.5px; pointer-events: none; background: linear-gradient(#fff, #fff) center / 1.5px 100% no-repeat, linear-gradient(#fff, #fff) center / 100% 1.5px no-repeat; filter: drop-shadow(0 0 1px #000); }
    .ld-spin { flex: none; border-radius: 50%; border: 2px solid rgba(255, 255, 255, 0.18); border-top-color: rgba(255, 255, 255, 0.85); animation: ld-spin 0.8s linear infinite; }
    @keyframes ld-spin { to { transform: rotate(360deg); } }
    .ld-running { box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.18), 0 16px 50px rgba(0, 0, 0, 0.5); }
    .ld-ants { position: absolute; left: 0; top: 0; pointer-events: none; background:
      repeating-linear-gradient(90deg, #fff 0 6px, transparent 6px 10px) top / 100% 1.5px no-repeat, repeating-linear-gradient(90deg, #fff 0 6px, transparent 6px 10px) bottom / 100% 1.5px no-repeat,
      repeating-linear-gradient(0deg, #fff 0 6px, transparent 6px 10px) left / 1.5px 100% no-repeat, repeating-linear-gradient(0deg, #fff 0 6px, transparent 6px 10px) right / 1.5px 100% no-repeat,
      linear-gradient(rgba(255, 255, 255, 0.06), rgba(255, 255, 255, 0.06)); }
    .ld-tools { position: absolute; right: 0; top: calc(100% + 8px); display: flex; z-index: 1; }
    .ld-card { border-radius: 12px; background: rgb(31, 31, 31); box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.1), 0 16px 50px rgba(0, 0, 0, 0.5); color: rgba(255, 255, 255, 0.85); min-width: 0; }
    .ld-pipe { width: min(100%, 620px); border-radius: 16px; padding: 12px 16px 12px; border: 1.5px dashed rgba(255, 255, 255, 0.3); position: relative; background: rgba(0, 0, 0, 0.35); }
    .ld-pipe-title { display: flex; align-items: center; gap: 6px; font-size: 12px; font-weight: 600; color: rgba(255, 255, 255, 0.7); }
    .ld-pipe-flow { display: flex; align-items: center; gap: 8px; margin-top: 6px; }
    .ld-pipe-rows { flex: 1 1 0; min-width: 0; display: flex; flex-direction: column; gap: 14px; }
    .ld-pipe-label { display: flex; align-items: center; gap: 6px; font-size: 11px; font-weight: 600; letter-spacing: 0.06em; text-transform: uppercase; color: rgba(255, 255, 255, 0.4); margin-bottom: 6px; }
    .ld-pipe-chips { display: flex; align-items: stretch; gap: 4px; }
    .ld-chip { flex: 1 1 auto; min-width: min-content; /* (never narrower than its name) */ padding: 8px 7px; border-radius: 9px; background: rgba(255, 255, 255, 0.07); box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.09); display: flex; flex-direction: column; gap: 3px; }
    .ld-chip b { font-size: 11px; font-weight: 600; color: #fff; white-space: nowrap; letter-spacing: -0.01em; }
    .ld-chip span { font-size: 10.5px; line-height: 1.3; color: rgba(255, 255, 255, 0.5); }
    .ld-arrow { flex: none; align-self: center; color: rgba(255, 255, 255, 0.3); }
    .ld-db { flex: none; width: 84px; padding: 16px 8px 12px; border-radius: 12px 12px 16px 16px; background: rgba(10, 132, 255, 0.16); box-shadow: inset 0 0 0 1px rgba(10, 132, 255, 0.5); display: flex; flex-direction: column; gap: 4px; align-items: center; text-align: center; position: relative; }
    .ld-db-top { position: absolute; left: 0; right: 0; top: 0; height: 10px; border-radius: 12px 12px 50% 50%; background: rgba(10, 132, 255, 0.35); }
    .ld-db b { font-size: 13px; color: #fff; }
    .ld-db span { font-size: 10.5px; line-height: 1.3; color: rgba(255, 255, 255, 0.6); }
    .ld-guard-label { margin-top: 14px; }
    .ld-guards { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 6px; }
    .ld-chip.ld-guard { flex-direction: row; align-items: flex-start; gap: 7px; min-width: 0; background: rgba(255, 69, 58, 0.1); box-shadow: inset 0 0 0 1px rgba(255, 105, 97, 0.28); }
    .ld-guard-icon { flex: none; width: 16px; height: 15px; display: flex; align-items: center; justify-content: center; color: rgba(255, 140, 130, 0.95); }
    .ld-guard-text { min-width: 0; display: flex; flex-direction: column; gap: 3px; }
    .ld-pipe-foot { margin-top: 12px; font-size: 12px; color: rgba(255, 255, 255, 0.45); }
    .ld-transcript { width: min(100%, 620px); border-radius: 14px; }
    .ld-thead { display: flex; align-items: center; gap: 8px; padding: 12px 16px; border-bottom: 1px solid rgba(255, 255, 255, 0.1); white-space: nowrap; overflow: hidden; }
    .ld-thead b { font-size: 13px; font-weight: 700; color: #fff; }
    .ld-thead > span { font-size: 12px; color: rgba(235, 235, 245, 0.6); overflow: hidden; text-overflow: ellipsis; }
    .ld-tbutton { flex: none; display: flex; align-items: center; gap: 5px; height: 22px; padding: 0 8px; border-radius: 6px; background: rgba(255, 255, 255, 0.1); font-size: 12px; }
    .ld-lines { padding: 6px 0 8px; min-height: 196px; }
    .ld-line { display: flex; align-items: baseline; gap: 12px; padding: 6px 16px; }
    .ld-line.ld-now { background: rgba(255, 255, 255, 0.1); }
    .ld-time { flex: none; width: 70px; text-align: right; font-size: 11px; font-variant-numeric: tabular-nums; color: rgba(235, 235, 245, 0.6); }
    .ld-who { flex: none; width: 58px; display: flex; align-items: baseline; justify-content: space-between; font-size: 14px; color: #fff; }
    .ld-said { flex: 1 1 0; min-width: 0; font-size: 14px; line-height: 1.3; }
    /* "Speak to the point": the microphone on, what's said and the screen at each line in turn (the pointer's trail
       circling what's meant), then all of it copied and pasted to an agent. */
    .ld-speak { width: 600px; display: flex; flex-direction: column; gap: 10px; }
    .ld-speak-top { display: flex; align-items: center; gap: 8px; font-size: 12px; color: rgba(255, 255, 255, 0.6); }
    .ld-pill { display: inline-flex; align-items: center; gap: 6px; height: 24px; padding: 0 10px; border-radius: 12px; background: rgba(255, 255, 255, 0.1); font-size: 12px; font-weight: 600; color: #fff; white-space: nowrap; }
    .ld-pill.ld-live { background: rgba(255, 69, 58, 0.22); box-shadow: inset 0 0 0 1px rgba(255, 69, 58, 0.5); }
    .ld-pill.ld-lit { background: var(--tl-accent); }
    /* The transcript on the left, a line a row; beside each (as the app shows it beside the transcript's window) the
       screen at that line. */
    .ld-speak-rows { display: flex; align-items: flex-start; gap: 12px; }
    .ld-stream { flex: 1 1 0; min-width: 0; display: flex; flex-direction: column; overflow: hidden; }
    .ld-sline { flex: none; padding: 12px 14px; display: flex; flex-direction: column; gap: 5px; }
    .ld-sline.ld-now { background: rgba(255, 255, 255, 0.1); }
    .ld-sline + .ld-sline { border-top: 1px solid rgba(255, 255, 255, 0.08); }
    .ld-sline-head { display: flex; align-items: baseline; gap: 8px; font-size: 14px; color: #fff; }
    .ld-sline-head span { font-size: 11px; font-variant-numeric: tabular-nums; color: rgba(235, 235, 245, 0.6); }
    .ld-sline .ld-said { flex: none; font-size: 13.5px; line-height: 1.35; color: #fff; }
    .ld-previews { flex: none; width: 262px; display: flex; flex-direction: column; gap: 10px; }
    .ld-preview-slot { flex: none; }
    /* The screen at a line, as the transcript shows it beside the line (LinePreviewView): a card of its own, the
       picture with the pointer's trail on it, and under it when it was and where. */
    .ld-preview { position: relative; padding: 8px; border-radius: 10px; background: rgb(36, 36, 36); box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.12), 0 6px 18px rgba(0, 0, 0, 0.45); }
    .ld-preview::before { content: ''; position: absolute; left: -5px; top: var(--at, 22px); transition: top 0.25s ease; width: 10px; height: 10px; background: rgb(36, 36, 36); transform: rotate(45deg); box-shadow: inset 1px -1px 0 rgba(255, 255, 255, 0.12); }
    .ld-preview svg { display: block; width: 100%; height: auto; border-radius: 6px; }
    .ld-preview-foot { display: flex; align-items: center; gap: 6px; margin-top: 6px; font-size: 11px; color: rgba(235, 235, 245, 0.6); white-space: nowrap; font-variant-numeric: tabular-nums; }
    .ld-preview-foot i { font-style: normal; display: inline-flex; align-items: center; gap: 4px; padding: 1px 6px; border-radius: 5px; background: rgba(255, 255, 255, 0.1); color: rgba(255, 255, 255, 0.8); }
    .ld-speak-foot { display: flex; align-items: center; gap: 10px; }
    .ld-paste { flex: 1 1 0; min-width: 0; padding: 9px 12px; display: flex; align-items: center; gap: 8px; border-radius: 10px; font-size: 12px; }
    .ld-paste b { font-weight: 600; color: #fff; white-space: nowrap; }
    .ld-paste span { color: rgba(255, 255, 255, 0.6); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .ld-paste i { flex: none; font-style: normal; padding: 2px 6px; border-radius: 5px; background: rgba(255, 255, 255, 0.12); color: rgba(255, 255, 255, 0.85); white-space: nowrap; }
    .ld-agents { width: min(100%, 640px); display: grid; grid-template-columns: minmax(0, 11fr) minmax(0, 10fr); gap: 12px; align-items: start; }
    .ld-agents-side { display: flex; flex-direction: column; gap: 12px; min-width: 0; }
    /* The two halves of what agents do, each its own picture: a task answered; the daemons, and what they send. */
    .ld-ask { width: 400px; box-sizing: border-box; }
    .ld-watch { width: 440px; display: flex; flex-direction: column; gap: 12px; }
    /* (A notification, as the Mac shows one: narrower, to the right, and a little over the list it came from.) */
    .ld-notice { align-self: flex-end; width: 310px; box-sizing: border-box; margin: -16px -22px 0 0; position: relative; z-index: 1; padding: 10px 12px; display: flex; align-items: center; gap: 10px; border-radius: 16px; background: rgb(58, 58, 62); box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.14), 0 10px 30px rgba(0, 0, 0, 0.55); }
    .ld-notice img { flex: none; display: block; }
    .ld-notice-when { flex: none; align-self: flex-start; font-size: 11px; color: rgba(235, 235, 245, 0.5); }
    .ld-task { padding: 12px; display: flex; flex-direction: column; gap: 10px; background: rgba(28, 28, 30, 0.95); }
    .ld-task-head, .ld-daemon, .ld-report { display: flex; align-items: flex-start; gap: 8px; }
    .ld-task-title { flex: 1 1 0; min-width: 0; display: flex; flex-direction: column; gap: 2px; }
    .ld-task-title b { font-size: 13px; font-weight: 600; color: #fff; line-height: 1.25; }
    .ld-task-title span { font-size: 11px; color: rgba(235, 235, 245, 0.6); line-height: 1.3; }
    .ld-task-head .ld-task-title span { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 10.5px; }
    .ld-slot { flex: none; display: flex; align-items: center; justify-content: center; }
    .ld-task-title span { font-variant-numeric: tabular-nums; }
    .ld-round { flex: none; width: 20px; height: 20px; border-radius: 10px; background: rgba(255, 255, 255, 0.1); display: flex; align-items: center; justify-content: center; color: rgba(255, 255, 255, 0.7); }
    .ld-step { display: flex; align-items: center; gap: 6px; font: 10.5px ui-monospace, SFMono-Regular, Menlo, monospace; color: rgba(235, 235, 245, 0.5); white-space: nowrap; overflow: hidden; }
    .ld-step span { overflow: hidden; text-overflow: ellipsis; }
    .ld-answer { font-size: 13px; line-height: 1.4; }
    .ld-bars { display: flex; flex-direction: column; gap: 6px; }
    .ld-bar { display: flex; align-items: center; gap: 8px; font-size: 11px; color: rgba(235, 235, 245, 0.6); }
    .ld-bar span { flex: none; width: 38px; }
    .ld-bar div { flex: 1 1 0; height: 10px; }
    .ld-bar i { display: block; height: 100%; border-radius: 3px; }
    .ld-report-link { display: flex; align-items: center; gap: 6px; font-size: 13px; color: var(--tl-accent); text-decoration: underline; }
    .ld-daemons { padding: 12px; display: flex; flex-direction: column; gap: 12px; background: rgb(33, 33, 33); }
    .ld-daemons-head { display: flex; align-items: center; gap: 6px; font-size: 13px; color: #fff; }
    .ld-report { padding: 12px; align-items: center; background: rgba(28, 28, 30, 0.95); }
    .ld-guides { width: 600px; display: flex; flex-direction: column; gap: 12px; }
    .ld-stack { position: relative; height: 412px; }
    /* Every report the same size, overlapping; cut off at the foot, as a page would go on. */
    .ld-rep-card { position: absolute; left: 0; top: 0; width: 340px; height: 400px; border-radius: 12px; overflow: hidden; cursor: pointer; transform-origin: 0 50%;
      transition: transform 0.45s cubic-bezier(0.2, 0.8, 0.2, 1), filter 0.45s; box-shadow: 0 16px 50px rgba(0, 0, 0, 0.5); }
    .ld-rep-card > .ld-rep { height: 100%; box-sizing: border-box; position: relative; background: var(--rep-bg); }
    .ld-rep-card > .ld-rep::after { content: ''; position: absolute; left: 0; right: 0; bottom: 0; height: 56px; background: linear-gradient(transparent, var(--rep-bg)); pointer-events: none; }
    .ld-rep-card:hover { filter: brightness(1.08) !important; }
    /* A report as it came out, in its dark style (the two agents wrote different ones). */
    .ld-rep { border-radius: 12px; padding: 14px 15px 12px; box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.1); min-width: 0; font: 10px/1.5 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; }
    .ld-rep h1 { font-size: 15px; line-height: 1.2; font-weight: 700; margin: 0 0 5px; }
    .ld-rep h2 { display: flex; gap: 6px; align-items: baseline; font-size: 11.5px; line-height: 1.25; font-weight: 700; margin: 10px 0 4px; }
    .ld-rep p { margin: 0 0 7px; }
    .ld-rep img { display: block; width: 100%; height: auto; border-radius: 6px; }
    .ld-rep u { text-decoration: none; }
    .ld-rep-cap { font-size: 8.5px; margin: 5px 0 0 !important; }
    .ld-rep-tf { --rep-bg: #161618; background: #161618; color: #f2f2f4; }
    .ld-rep-tf .ld-rep-sub, .ld-rep-tf .ld-rep-cap { color: #a1a1a8; }
    .ld-rep-tf u { color: #5aa9ff; }
    .ld-rep-tf h2 i { flex: none; width: 16px; height: 16px; border-radius: 8px; background: #5aa9ff; color: #fff; font-size: 9px; font-style: normal; font-weight: 600; display: inline-flex; align-items: center; justify-content: center; transform: translateY(-1px); }
    .ld-rep-tf img { box-shadow: 0 0 0 1px #3a3a40; }
    .ld-rep-pf { --rep-bg: #1c2530; background: #1c2530; color: #e5eaf0; font-size: 9.5px; }
    .ld-rep-pf h1 { font-size: 14px; margin-top: 3px; }
    .ld-rep-pf h2 { font-size: 11.5px; padding-top: 8px; border-top: 1px solid rgba(220, 226, 232, 0.15); }
    .ld-rep-eyebrow { color: #e0763a; font-size: 7.5px; font-weight: 750; letter-spacing: 1.4px; }
    .ld-rep-pf .ld-rep-cap { color: #adbdcc; }
    .ld-rep-pf u { color: #83bdff; }
    .ld-rep-pf img { box-shadow: 0 0 0 1px #3a4652; }
    .ld-rep-fs { --rep-bg: #1c1c1e; background: #1c1c1e; color: #f2f2f4; }
    .ld-rep-fs .ld-rep-sub { color: #a1a1a8; }
    .ld-rep-fs u { color: #f08a3c; }
    .ld-rep-fs h2 { padding-bottom: 3px; border-bottom: 1.5px solid #e8590c; margin-top: 8px; }
    .ld-rep-step { display: flex; flex-direction: column; gap: 7px; padding: 8px; border-radius: 8px; background: #2a2a2d; }
    .ld-rep-step b { font-size: 11px; display: flex; align-items: center; gap: 5px; margin-bottom: 3px; }
    .ld-rep-step b i { flex: none; width: 14px; height: 14px; border-radius: 7px; background: #e8590c; color: #fff; font-size: 8.5px; font-style: normal; display: inline-flex; align-items: center; justify-content: center; }
    .ld-rep-lora { --rep-bg: #161618; background: #161618; color: #f2f2f4; }
    .ld-rep-lora .ld-rep-sub { color: #a1a1a8; }
    .ld-rep-lora u { color: #3ccf96; }
    .ld-rep-lora h2 { padding-bottom: 3px; border-bottom: 1px solid #3a3a40; }
    .ld-rep-lora table { border-collapse: collapse; width: 100%; font-size: 9px; }
    .ld-rep-lora th { text-align: left; font-weight: 600; color: #f2f2f4; background: #232326; padding: 4px 5px; }
    .ld-rep-lora td { padding: 4px 5px; border-bottom: 1px solid #2e2e33; vertical-align: top; }
    .ld-rep-day { --rep-bg: #1e1e1e; background: #1e1e1e; color: #e8e8ea; }
    .ld-rep-day .ld-rep-sub { color: #9a9aa0; }
    .ld-rep-day u { color: #7ab7ff; }
    .ld-rep-day h2 { font-size: 11px; padding-bottom: 3px; border-bottom: 1px solid rgba(136, 136, 136, 0.27); margin: 8px 0 6px; }
    .ld-rep-tiles { display: grid; grid-template-columns: repeat(3, 1fr); gap: 5px; margin-bottom: 7px; }
    .ld-rep-tiles div { background: #2a2a2a; border-radius: 6px; padding: 5px 7px; display: flex; flex-direction: column; }
    .ld-rep-tiles b { font-size: 13px; color: #fff; }
    .ld-rep-tiles span { font-size: 8.5px; color: #a1a1a8; }
    .ld-rep-day img { border-radius: 0; }
    .ld-rep-legend { display: flex; flex-wrap: wrap; gap: 3px 9px; font-size: 8.5px; color: #c8c8cc; margin-top: 4px; }
    .ld-rep-legend span { display: flex; align-items: center; gap: 3px; }
    .ld-rep-legend i { width: 7px; height: 7px; border-radius: 1.5px; }
    .ld-rep-bars { display: flex; flex-direction: column; gap: 4px; }
    .ld-rep-bars div { display: grid; grid-template-columns: 82px 1fr 40px; align-items: center; gap: 8px; font-size: 9px; }
    .ld-rep-bars span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .ld-rep-bars i { display: block; height: 8px; border-radius: 2px; min-width: 2px; }
    .ld-rep-bars em { font-style: normal; text-align: right; color: #c8c8cc; }
    .ld-gformats { display: flex; align-items: center; gap: 4px; white-space: nowrap; font-size: 10.5px; color: rgba(235, 235, 245, 0.55); padding: 0 2px; }
    .ld-gformats b { font-weight: 600; font-size: 10px; color: rgba(255, 255, 255, 0.85); padding: 3px 6px; border-radius: 10px; background: rgba(255, 255, 255, 0.1); }
    .ld-badge { flex: none; width: 60px; height: 60px; border-radius: 16px; display: flex; align-items: center; justify-content: center; background: rgba(255, 255, 255, 0.07); box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.1); color: var(--tl-accent); }
    .ld-count { font: 600 12px ui-monospace, SFMono-Regular, Menlo, monospace; color: rgba(255, 255, 255, 0.35); letter-spacing: 0.08em; }
    .ld-head { font-size: clamp(22px, 2.4vw, 30px); line-height: 1.15; font-weight: 700; letter-spacing: -0.01em; margin-top: 6px; }
    .ld-body { font-size: 16px; line-height: 1.55; color: rgba(255, 255, 255, 0.65); margin-top: 10px; max-width: 600px; text-wrap: pretty; }
    .ld-inline { color: var(--tl-accent); text-decoration: none; pointer-events: auto; cursor: pointer; font-weight: 600; }
    .ld-inline:hover { text-decoration: underline; }
    .ld-more { margin-top: 12px; font-size: 15px; }
    /* "Open source": the repository as a card (all of it a link to it). */
    .ld-repo { display: flex; flex-direction: column; gap: 10px; width: 440px; padding: 18px 20px; box-sizing: border-box; text-decoration: none; pointer-events: auto; cursor: pointer; }
    .ld-repo:hover { filter: brightness(1.12); }
    .ld-repo-name { display: flex; align-items: center; gap: 8px; font-size: 16px; color: var(--tl-accent); }
    .ld-repo-name b { font-weight: 700; }
    .ld-repo-name i { margin-left: auto; font-style: normal; font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 10px; box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.2); color: rgba(255, 255, 255, 0.6); }
    .ld-repo p { margin: 0; font-size: 13px; line-height: 1.45; color: rgba(255, 255, 255, 0.7); }
    .ld-repo-foot { display: flex; align-items: center; gap: 14px; font-size: 12px; color: rgba(255, 255, 255, 0.6); }
    .ld-repo-foot u { display: inline-block; width: 10px; height: 10px; border-radius: 5px; background: #f05138; margin-right: 5px; }
    .ld-repo-foot span:last-child { margin-left: auto; display: inline-flex; align-items: center; gap: 4px; color: #fff; font-weight: 600; }
    .ld-link { color: inherit; text-decoration: none; pointer-events: auto; cursor: pointer; }
    .ld-link:hover { color: #fff; text-decoration: underline; }
    @media (max-width: 560px) { .ld-feature { flex-direction: column; gap: 16px; } }
  `;
  /// The app's icon, as scripts/make-icon.swift draws it (a drawing, so it's sharp at any size).
  const ICON = "data:image/svg+xml,%3Csvg%20xmlns=%22http://www.w3.org/2000/svg%22%20viewBox=%220%200%20100%20100%22%3E%3Cdefs%3E%3ClinearGradient%20id=%22g%22%20x1=%220%22%20y1=%220%22%20x2=%220%22%20y2=%221%22%3E%3Cstop%20offset=%220%22%20stop-color=%22%232e3045%22/%3E%3Cstop%20offset=%221%22%20stop-color=%22%230d0d17%22/%3E%3C/linearGradient%3E%3C/defs%3E%3Crect%20x=%2210%22%20y=%2210%22%20width=%2280%22%20height=%2280%22%20rx=%2218%22%20fill=%22url(%23g)%22/%3E%3Ccircle%20cx=%2250%22%20cy=%2250%22%20r=%2224%22%20fill=%22none%22%20stroke=%22%23fff%22%20stroke-opacity=%220.92%22%20stroke-width=%224.4%22/%3E%3Cg%20stroke=%22%23fff%22%20stroke-width=%221.76%22%20stroke-linecap=%22round%22%3E%3Cpath%20d=%22M79.28%2050.00L82.64%2050.00%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M75.36%2035.36L78.27%2033.68%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M64.64%2024.64L66.32%2021.73%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M50.00%2020.72L50.00%2017.36%22%20stroke-opacity=%220.9%22/%3E%3Cpath%20d=%22M35.36%2024.64L33.68%2021.73%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M24.64%2035.36L21.73%2033.68%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M20.72%2050.00L17.36%2050.00%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M24.64%2064.64L21.73%2066.32%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M35.36%2075.36L33.68%2078.27%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M50.00%2079.28L50.00%2082.64%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M64.64%2075.36L66.32%2078.27%22%20stroke-opacity=%220.35%22/%3E%3Cpath%20d=%22M75.36%2064.64L78.27%2066.32%22%20stroke-opacity=%220.35%22/%3E%3C/g%3E%3Ccircle%20cx=%2250%22%20cy=%2250%22%20r=%2210.2%22%20fill=%22%23ff4745%22/%3E%3C/svg%3E";
  const white = (a) => P.white(1, a);
  /// A system colour as Playback sees it: always the dark one (PlaybackView sets the dark scheme on everything
  /// but the desktop, which follows the Mac's appearance).
  const sys = (name, a = 1) => {
    const table = (P.data.systemColors || {}).dark || {};
    const c = table['swiftui' + name[0].toUpperCase() + name.slice(1)] || table[name];
    return c ? P.arr(c, a) : white(0.55 * a);
  };
  const accent = (a = 1) => { const t = (P.data.systemColors || {}).dark || {}; return P.arr(t.accent || [0, 0.478, 1, 1], a); };
  /// Text on a material is vibrant: the primary a little brighter than elsewhere, the secondary and tertiary
  /// added to what's behind (measured from the app's pictures). `m.primary` is a colour; `m.secondary` and
  /// `m.tertiary` are styles for P.T / P.Sym.
  const onMaterial = () => ({ primary: white(0.905), secondary: { color: white(0.49), mixBlendMode: 'plus-lighter' }, tertiary: { color: white(0.25), mixBlendMode: 'plus-lighter' } });
  /// The material itself, behind a view's content (a layer of its own, so the content can blend with the desktop).
  const material = (radius) => { const n = abs({ inset: 0, borderRadius: radius, pointerEvents: 'none' }); n.className = 'tl-mat'; return n; };
  /// .overlay(shape.strokeBorder(color)): a line just inside the edge.
  const border = (color, w = 1) => ({ boxShadow: `inset 0 0 0 ${w}px ${color}` });
  const abs = (style, ...kids) => div(Object.assign({ position: 'absolute' }, style), ...kids);
  const slot = (style, ...kids) => div(Object.assign({ position: 'absolute', left: 0, top: 0 }, style), ...kids);
  const act = (node, name, extra) => { node.setAttribute('data-act', name); if (extra) for (const k in extra) node.setAttribute('data-' + k, extra[k]); return node; };

  /// Where PrologueWelcomeCard is in the app ("You're all set"): on the web, where to get the app.
  const DOWNLOAD = 'https://opticon-updates.s3.amazonaws.com/Opticon.dmg';
  const downloadButton = (label, big) => el('a', { href: DOWNLOAD, class: 'ld-button' + (big ? ' ld-big' : ''), draggable: 'false' },
    Sym('arrow.down.circle.fill', { size: big ? 17 : 15 }), el('span', null, label));
  const welcomeCard = () => {
    const secondary = sys('secondary');
    const small = S.w < 640;
    return V({ align: 'leading', spacing: 18, style: Object.assign({ width: Math.min(600, S.w - 24), padding: small ? 20 : 26, borderRadius: 20, background: P.white(0.09, 0.94) }, { boxShadow: `inset 0 0 0 1px ${white(0.1)}, 0 10px 60px rgba(0,0,0,0.5)` }) },
      H({ spacing: 14, style: { alignSelf: 'stretch' } },
        el('img', { src: ICON, width: 56, height: 56, draggable: 'false', style: { width: 56, height: 56, display: 'block' } }),
        V({ align: 'leading', spacing: 4, style: { flex: '1 1 0', minWidth: 0 } },
          T('The rest is yours', { size: 26, weight: 'bold' }),
          T('This is where your own recordings would begin. Opticon remembers your screen from here on, and it all stays on your Mac.', { size: 13, color: secondary }))),
      (small ? V : H)({ align: small ? 'leading' : undefined, spacing: small ? 10 : 14, style: { alignSelf: 'stretch' } },
        downloadButton('Download Opticon for Mac', true),
        T('macOS 14 or later. Open the disk image and drag Opticon to Applications.', { size: 12, color: secondary, style: small ? { alignSelf: 'stretch' } : { flex: '1 1 0' } })),
      div({ alignSelf: 'stretch', height: 1, background: sys('separator'), position: 'relative' }, abs({ inset: 0, background: white(0.08) })),
      T('Scroll back to see how we got here.', { size: 12, color: secondary }));
  };

  // ---- the landing page: what Opticon is, before the history starts --------------------------------------
  const FEATURES = [
    ['magnifyingglass', 'Search everything you have seen', 'Every frame is read on your Mac, so any word that was ever on your screen can be found again: that error message, the document you closed, the link from last week. Results jump straight to the moment, with the match highlighted.'],
    ['rectangle.dashed', 'Take it with you', 'Drag across a past screen to select a region, then copy its text or the image, or bookmark it. Pick a stretch of the timeline and save it as a video.'],
    ['eye.slash', 'Private by design', 'Recording, reading and transcribing all happen on your Mac, with Apple’s frameworks and open models. Recording pauses by itself for private browsing windows, password managers and any apps, websites or folders you choose. It’s optimized to keep its impact on battery life to a minimum.'],
    ['captions.bubble', 'Captions for what you hear', 'Speech your Mac plays, and your side of a call, is transcribed on device, with each speaker told apart. It shows as subtitles in Playback and as a transcript you can copy, and a meeting can be turned into a summary and a cleaned-up transcript, informed by what was on your screen at the time, so names and terms come out right.'],
    ['terminal', 'Ask, and you shall receive', 'Ask Claude Code or Codex a question from the search bar and it answers from your own history, with charts and a full report when there is a lot to say. The agents run on your Mac, directly with your own Claude or ChatGPT subscription, or with a local model: nothing goes through us.'],
    ['eye', 'Watch or schedule', 'Ask to be told when something happens, or for something every evening, and the agent leaves a daemon behind: a small script that checks your history every minute, or on a schedule. It notifies you or posts a report by itself, and wakes the agent only when something needs its judgment. Pause, change or delete each one in Playback.'],
    ['list.number', 'Document it after the fact', 'Did something once and now need to explain it? A coworker asks how you set something up, or you need to write up a bug with exactly what happened: ask for a guide to something you’ve already been through, and it’s written from your recordings. Every step in order, screenshots cropped to what matters with the button to click outlined, the settings you actually used, and a link back to each moment. As a page, a PDF, a Google Doc or Notion.'],
    ['mic', 'Speak to the point', 'Pick Start Microphone in the menu bar and talk while you point: say what should change, and circle it with the mouse. What you say is transcribed on your Mac, with the screen at each line and the pointer’s trail drawn on it. Then Copy Recent Transcript puts it all on the clipboard, your words with the screenshots between them, to paste into Claude or Codex.'],
    // (A feature's fourth: what follows its words, here a link.)
    ['chevron.left.forwardslash.chevron.right', 'Open source', 'You wouldn’t be seeing everything if you couldn’t see the code. So all of Opticon is on GitHub, for you and your agents to read: exactly how it records, what it keeps and what it leaves out. Build it yourself, or have an agent change it.',
      () => el('a', { href: REPO, class: 'ld-inline', target: '_blank', rel: 'noopener', draggable: 'false' }, 'github.com/antimatter15/opticon')],
  ];
  const REPO = 'https://github.com/antimatter15/opticon';
  // What's beside each feature's words: a picture of the thing (none of it does anything).

  /// A piece of a past screen with a region dragged out on it, and the toolbar that comes with one.
  /// How far a feature's picture has played, 0 to 1: it plays as its section scrolls up the screen (from its
  /// middle coming clear of the timeline to its middle a third of the way down), and stays played after.
  const showProgress = (i) => {
    const z = landSizes();
    const y = (z.tops[i] + z.centres[i] - S.land) / Math.max(1, S.h);   // where the picture's middle is on the screen (0 top, 1 bottom)
    return P.clamp((1 - (z.foot + 40) / Math.max(1, S.h) - y) / 0.46, 0, 1);
  };
  const part = (t, a, b) => P.clamp((t - a) / (b - a), 0, 1);
  const spinner = (size) => el('div', { class: 'ld-spin', style: { width: size, height: size } });
  /// A piece of a past screen: a region is dragged out on it, and the toolbar that comes with one appears.
  const showSelection = () => {
    const t = showProgress(1), drag = P.smooth(t, 0.1, 0.7), tools = P.smooth(t, 0.74, 0.86);
    const line = (w, o = 0.16) => div({ height: 8, width: w, borderRadius: 4, background: white(o) });
    return el('div', { class: 'ld-screen' },
      el('div', { class: 'ld-screen-bar' }, div({ width: 9, height: 9, borderRadius: 5, background: white(0.2) }), div({ width: 9, height: 9, borderRadius: 5, background: white(0.2) }), div({ width: 9, height: 9, borderRadius: 5, background: white(0.2) })),
      el('div', { class: 'ld-screen-body' },
        line('62%', 0.3), line('92%'), line('84%'), line('88%'),
        el('div', { class: 'ld-picked' },
          el('div', { class: 'ld-picked-text' }, 'Error: ENOSPC: no space left on device, write\n    at Object.writeSync (node:fs:920:3)\n    at SegmentWriter.flush (writer.js:214:12)'),
          t > 0.1 && el('div', { class: 'ld-ants', style: { width: drag * 100 + '%', height: drag * 100 + '%' } }),
          // The pointer, at the corner being dragged (gone once the drag has ended).
          t > 0.02 && tools < 1 && el('div', { class: 'ld-cross', style: { left: drag * 100 + '%', top: drag * 100 + '%', opacity: 1 - tools } }),
          // The toolbar, where the app puts it: under the corner the drag ended at, its edge on the selection's.
          el('div', { class: 'ld-tools', style: { opacity: tools, transform: `translateY(${(1 - tools) * 6}px)` } }, capsule({},
            toolButton('Copy Image', 'photo', '⌘C', 'copy-image'), toolButton('Copy Text', 'text.viewfinder', '⇧⌘C', 'copy-text'), toolButton('Bookmark', 'bookmark', '⌘B', 'bookmark'),
            toolClose('none', 'Clear selection (Esc)')))),
        line('76%'), line('58%')));
  };
  /// What Opticon looks out for and leaves out (Settings: "Never record these apps, websites and folders", and
  /// "Redact API keys and tokens", which is off until it's turned on).
  const GUARDS = [
    ['eye.slash', 'Private windows', 'Incognito and private browsing'],
    ['lock.shield', 'Password managers', '1Password, Keychain and others'],
    ['key.fill', 'API keys and tokens', 'painted over, if you turn it on'],
    ['photo.fill', 'Hidden photos', 'Hidden and Recently Deleted'],
    ['app.dashed', 'Apps you choose', 'and websites'],
    ['folder.fill', 'Folders you choose', 'while open in Finder']];
  /// What runs where: everything that reads the screen and the sound, inside the Mac. The boxes come in along
  /// the way the data goes.
  const showPipeline = () => {
    const t = showProgress(2);
    const at = (k) => ({ opacity: P.smooth(t, 0.05 + k * 0.16, 0.2 + k * 0.16), transform: `translateY(${(1 - P.smooth(t, 0.05 + k * 0.16, 0.2 + k * 0.16)) * 6}px)` });
    const chip = (name, role, k) => el('div', { class: 'ld-chip', style: at(k) }, el('b', null, name), el('span', null, role));
    const arrow = (k) => el('div', { class: 'ld-arrow', style: at(k) }, Sym('chevron.right', { size: 10, weight: 'bold' }));
    const row = (symbol, label, chips) => el('div', { class: 'ld-pipe-row' },
      el('div', { class: 'ld-pipe-label' }, Sym(symbol, { size: 13, weight: 'medium' }), el('span', null, label)),
      el('div', { class: 'ld-pipe-chips' }, chips.map((c, i) => [i > 0 && arrow(i), chip(c[0], c[1], i)])));
    return el('div', { class: 'ld-pipe' },
      el('div', { class: 'ld-pipe-title' }, Sym('lock.fill', { size: 11, weight: 'semibold' }), el('span', null, 'On your Mac')),
      el('div', { class: 'ld-pipe-flow' },
        el('div', { class: 'ld-pipe-rows' },
          row('display', 'Screen', [['ScreenCaptureKit', 'frames, kept as HEVC video'], ['Accessibility', 'the app’s own text'], ['Apple Vision', 'reads the rest (OCR)']]),
          row('waveform', 'Sound (optional)', [['Core Audio tap', 'what the Mac plays; your mic, only during meetings'], ['WebRTC AEC3', 'echo cancellation'], ['SpeechAnalyzer', 'Apple’s speech to text'], ['pyannote', 'who spoke when']])),
        arrow(4),
        el('div', { class: 'ld-db', style: at(4) }, el('div', { class: 'ld-db-top' }), el('b', null, 'SQLite'), el('span', null, 'FTS5 search index, in your folder'))),
      // What never gets that far: recording pauses for these (and keys are painted over in what is kept).
      el('div', { class: 'ld-pipe-label ld-guard-label', style: at(1.2) }, Sym('hand.raised', { size: 13, weight: 'medium' }), el('span', null, 'Redaction: never recorded')),
      el('div', { class: 'ld-guards' }, GUARDS.map(([symbol, name, role], i) => el('div', { class: 'ld-chip ld-guard', style: at(1.5 + i * 0.4) },
        el('div', { class: 'ld-guard-icon' }, Sym(symbol, { size: 13, weight: 'medium' })),
        el('div', { class: 'ld-guard-text' }, el('b', null, name), el('span', null, role))))),
      el('div', { class: 'ld-pipe-foot', style: { opacity: P.smooth(t, 0.85, 1) } }, 'Leaves your Mac: nothing, unless you ask an agent a question.'));
  };
  /// The Transcript window (TranscriptCard), live: lines arrive in order, the newest a word at a time (and
  /// dimmer while it's still being said).
  const TRANSCRIPT = [
    ['4:02:15 PM', 'Priya', 0, 'Okay, I think that’s everyone. Can you all see my screen?'],
    ['4:02:21 PM', 'Me', 2, 'Yes, we can see it.'],
    ['4:02:26 PM', 'Priya', 0, 'Great. So the export is failing for anything longer than three minutes, and I think it’s the segment writer.'],
    ['4:02:41 PM', 'Tomás', 1, 'It is. It ran out of disk on the build machine last night, I have the error somewhere.'],
    ['4:02:49 PM', 'Me', 2, 'I can find it, give me a second.'],
  ].map((l) => l.concat([l[3].split(' ')]));
  const TRANSCRIPT_WORDS = TRANSCRIPT.reduce((n, l) => n + l[4].length, 0);
  const showTranscript = () => {
    const t = showProgress(3), colors = ['rgb(140, 212, 255)', 'rgb(255, 179, 214)', '#fff'];
    let left = Math.round(part(t, 0.04, 0.96) * TRANSCRIPT_WORDS);
    const lines = [];
    for (const [time, name, who, text, words] of TRANSCRIPT) {
      if (left <= 0) break;
      const said = Math.min(left, words.length), live = said < words.length || (left === said && t < 0.96);
      left -= said;
      lines.push(el('div', { class: 'ld-line' + (live ? ' ld-now' : '') },
        el('span', { class: 'ld-time' }, time),
        el('span', { class: 'ld-who' }, el('b', null, name), who === 2 && Sym('mic.fill', { size: 11, color: 'rgba(255,255,255,0.7)' })),
        el('span', { class: 'ld-said', style: { color: colors[who], opacity: live ? 0.6 : 1 } }, said < words.length ? words.slice(0, said).join(' ') : text)));
    }
    const button = (symbol, label) => el('div', { class: 'ld-tbutton' }, Sym(symbol, { size: 12 }), el('span', null, label));
    return el('div', { class: 'ld-card ld-transcript' },
      el('div', { class: 'ld-thead' }, Sym('captions.bubble', { size: 15, color: 'rgba(235,235,245,0.6)' }), el('b', null, 'Transcript'), el('span', null, 'Nov 10, 4:02 PM – 4:31:15 PM'),
        el('div', { style: { flex: '1 1 0' } }), button('sparkles', 'Refine'), button('doc.on.doc', 'Copy All')),
      el('div', { class: 'ld-lines' }, lines));
  };
  // (What the two pictures below share: a round button, and an icon in a box of one size whichever it is: a spinner
  // and the symbol it turns into are different widths.)
  const round = (symbol) => el('div', { class: 'ld-round' }, Sym(symbol, { size: 9, weight: 'semibold' }));
  const iconBox = (w, h, node) => el('div', { class: 'ld-slot', style: { width: w, height: h } }, node);
  /// An agent's task (AgentTasksView): it runs (a spinner, its counts going up), then settles with what it found.
  const showAgents = () => {
    const t = showProgress(4);
    const run = part(t, 0.05, 0.6), done = run >= 1, settle = P.smooth(t, 0.6, 0.8);
    const bars = [['Xcode', 0.92, '#5C8CFA'], ['Safari', 0.58, '#FA9E45'], ['Figma', 0.41, '#59C78C'], ['Mail', 0.2, '#E8617A']];
    const steps = Math.max(1, Math.ceil(run * 5)), seconds = Math.round(run * 42);
    const stepText = ['Reading the Opticon skill…', 'sqlite3 opticon.sqlite "select app, count(*) …"', 'sqlite3 opticon.sqlite "select text from captions …"', 'Looking at 4:02 PM on screen…', 'Writing report.html…'][steps - 1];
    return el('div', { class: 'ld-card ld-task ld-ask' + (done ? '' : ' ld-running') },
      el('div', { class: 'ld-task-head' }, iconBox(18, 18, done ? Sym('sparkles', { size: 15, color: 'var(--tl-accent)' }) : spinner(14)),
        el('div', { class: 'ld-task-title' }, el('b', null, 'How did I spend my time today?'), el('span', null, `4:02 PM · Claude Code · ${steps} step${steps === 1 ? '' : 's'} · 0:${String(seconds).padStart(2, '0')}`)),
        round('doc.on.doc'), round('chevron.down'), round('xmark')),
      el('div', { class: 'ld-step' }, iconBox(14, 12, Sym(steps === 1 || steps > 3 ? 'brain' : 'terminal', { size: 11 })), el('span', null, done ? 'sqlite3 opticon.sqlite "select app, count(*) …"' : stepText)),
      done && el('div', { class: 'ld-answer', style: { opacity: settle } }, 'Mostly the export bug: 3 h 40 m in Xcode, with a call at 4:02 PM.'),
      done && el('div', { class: 'ld-bars' }, bars.map(([name, share, color]) => el('div', { class: 'ld-bar' }, el('span', null, name), el('div', null, el('i', { style: { width: share * settle * 100 + '%', background: color } }))))),
      done && el('div', { class: 'ld-report-link', style: { opacity: P.smooth(t, 0.78, 0.9) } }, Sym('doc.text.fill', { size: 12, color: 'var(--tl-accent)' }), el('span', null, 'Weekly time report')));
  };
  /// The daemons (AgentTasksView's list): each checks now and then (a spinner), one notifies (the notification comes
  /// up), another posts its report (its line says so).
  const showDaemons = () => {
    const t = showProgress(5);
    const daemon = (busy, title, status) => el('div', { class: 'ld-daemon' }, iconBox(20, 16, busy ? spinner(13) : Sym('eye.fill', { size: 14, color: '#30d158' })),
      el('div', { class: 'ld-task-title' }, el('b', null, title), el('span', null, status)), round('pause.fill'), round('trash'));
    const checking = (a, b) => t > a && t < b;
    const scrolling = checking(0.12, 0.3), evening = checking(0.5, 0.68);
    const daemons = el('div', { class: 'ld-card ld-daemons' },
      el('div', { class: 'ld-daemons-head' }, Sym('eye.fill', { size: 12 }), el('b', null, 'Daemons')),
      daemon(scrolling, 'Yell at me when I doomscroll',
        scrolling ? 'Checks every minute · checking…' : t >= 0.3 ? 'Checks every minute · notified you 1 time' : 'Checks every minute · nothing to report yet'),
      daemon(evening, 'Evening follow-ups report',
        evening ? 'Checks every day at 6 PM · checking…' : t >= 0.68 ? 'Checks every day at 6 PM · posted a report' : 'Checks every day at 6 PM · nothing to report yet'));
    const come = (a) => { const o = P.smooth(t, a, a + 0.12); return { opacity: o, transform: `translateY(${(1 - o) * 8}px)` }; };
    // What one did: a notification (sent by the script itself).
    const notice = el('div', { class: 'ld-card ld-notice', style: come(0.3) }, el('img', { src: ICON, width: 30, height: 30, draggable: 'false' }),
      el('div', { class: 'ld-task-title' }, el('b', null, 'That’s 40 minutes of scrolling'), el('span', null, 'You opened it “for a second” at 3:20 PM.')), el('span', { class: 'ld-notice-when' }, 'now'));
    return el('div', { class: 'ld-watch' }, daemons, notice);
  };
  /// Reports agents wrote from what was recorded, as they came out (their report.html, each in its own dark style;
  /// their words, cut short where marked, and their pictures), stacked: two guides to something done (TestFlight,
  /// PreForm), one put together from a video watched and a page read (Form Studio Wash+Cure), some research (LoRa
  /// modules looked at) and a daily report. All the same size, overlapping; a click
  /// on the one in front sends it to the back, and a click on one behind brings it forward. They also go round by
  /// themselves (reportCycle).
  const REPORT = (() => {
    const cap = (cls, ...kids) => el('p', { class: 'ld-rep-cap' }, ...kids);
    const img = (src, alt) => el('img', { src, alt, draggable: 'false' });
    return [
      () => el('div', { class: 'ld-rep ld-rep-tf' },
        el('h1', null, 'How to ship a build to TestFlight external testers'),
        el('p', { class: 'ld-rep-sub' }, 'Based on how you released Unibrows 1.0 (18) on Mon Nov 9 and 1.0 (19) on Wed Nov 11, 2026. Each screenshot is from your screen recording; click one to open that moment in Playback. · ', el('u', null, 'PDF')),
        el('h2', null, el('i', null, '5'), 'Add the external group and say what to test'),
        el('p', null, 'Click the blue + next to the build’s groups, tick ', el('b', null, 'External Beta Testers'), ' and confirm (', el('b', null, 'Add Group'), '). A “What to Test” sheet follows…'),
        img('land/testflight-what-to-test.jpg', 'App Store Connect’s What to Test sheet'),
        cap(0, 'Nov 9, 9:23 AM. Build 18’s notes: “New absolute positioning HID driver, iPhone Duo support, faster operations”.')),
      () => el('div', { class: 'ld-rep ld-rep-pf' },
        el('div', { class: 'ld-rep-eyebrow' }, 'YOUR RECORDED WORKFLOW'),
        el('h1', null, 'Onshape → PreForm', el('br', null), 'Export and print a part'),
        el('h2', null, '4. Orient and fit the parts'),
        el('p', null, 'Select each model and use ', el('b', null, 'Orient'), ' and its rotation controls to tilt it. Your recorded setup angles both case halves above the platform…'),
        img('land/preform-orient.jpg', 'PreForm with both case halves tilted on the build platform, outlined'),
        cap(0, 'Nov 19, 12:25 AM · ', el('u', null, 'View original recording'))),
      () => el('div', { class: 'ld-rep ld-rep-fs' },
        el('h1', null, 'Post-processing Form Studio 1 prints with Form Studio Wash+Cure'),
        el('p', { class: 'ld-rep-sub' }, 'Sources: the Formlabs Support video ', el('i', null, 'How to Post-Process Form Studio 1 Prints'), ', which you watched today at 5:14 PM (', el('u', null, 'jump to it'), '), and the ', el('u', null, 'Form Studio Wash+Cure product page'), ', which you viewed at 3:08 PM.'),
        el('h2', null, '1 · Wash'),
        el('div', { class: 'ld-rep-step' }, img('land/formstudio-wash.jpg', 'The wash dial set to 10:00'),
          el('div', null, el('b', null, el('i', null, '4'), 'Set the time and start'),
            el('p', null, 'Turn the dial to your resin’s wash time, then press the dial to start. The impeller underneath stirs the solvent hard around the parts. When the wash ends, the unit chimes and shows ', el('b', null, 'End'), '.')))),
      () => el('div', { class: 'ld-rep ld-rep-lora' },
        el('h1', null, 'LoRa modules & Meshtastic devices you looked at'),
        el('p', { class: 'ld-rep-sub' }, 'From your Opticon history · Wednesday, Nov 18, 2026, 2:05–3:40 PM · ', el('u', null, 'PDF')),
        el('p', null, 'All of it happened today, in two sessions. From ', el('b', null, '2:05 to 2:12 PM'), ' you browsed ready-made Meshtastic devices; between ', el('b', null, '3:10 and 3:40 PM'), ' you looked at bare LoRa ', el('i', null, 'modules'), '.'),
        el('h2', null, 'At a glance'),
        el('table', null, el('tr', null, ['Item', 'Maker', 'Price seen', 'When'].map((h) => el('th', null, h))),
          [['R1 Neo', 'muzi works', '$89.00', '2:05 PM'], ['ThinkNode M1', 'Elecrow', '~$60.40', '2:05 PM'], ['MeshPocket', 'Heltec', '$49–59', '2:05 PM'],
            ['WisMesh Tag', 'RAKwireless', '$39.00', '2:07 PM'], ['Wio Tracker L2 Pro', 'Seeed', '$69.90', '2:10 PM'], ['Wio-E5', 'Seeed (JLCPCB)', '$7.80', '3:10 PM'],
            ['Wio-SX1262', 'Seeed', '$4.39', '3:39 PM']].map((r) => el('tr', null, r.map((c, k) => el('td', null, k === 3 ? el('u', null, c) : c)))))),
      () => el('div', { class: 'ld-rep ld-rep-day' },
        el('h1', null, 'Daily report — Tuesday, November 17, 2026'),
        el('p', { class: 'ld-rep-sub' }, 'Generated Nov 18, 6:13 AM from Opticon · ', el('u', null, 'PDF')),
        el('div', { class: 'ld-rep-tiles' }, [['12h 47m', 'active screen time'], ['10', 'work sessions'], ['15', 'apps used']].map(([n, l]) => el('div', null, el('b', null, n), el('span', null, l)))),
        el('p', null, 'Most of the day went to ', el('b', null, 'Google Chrome'), ' (10h 50m), ', el('b', null, 'Messages'), ' (38m)… Top websites: youtube.com (5h 22m), turns.dev (2h 35m)…'),
        el('h2', null, 'Activity by hour'),
        img('land/daily-hours.svg', 'Activity by hour: a bar for each hour of the day, coloured by app'),
        el('div', { class: 'ld-rep-legend' }, [['Google Chrome', '#4e79a7'], ['Messages', '#f28e2b'], ['PreForm', '#59a14f'], ['iTerm2', '#e15759'], ['Zoom', '#76b7b2'],
          ['Signal', '#edc948'], ['Opticon', '#b07aa1'], ['Other', '#9c755f']].map(([name, color]) => el('span', null, el('i', { style: { background: color } }), name))),
        el('h2', null, 'Time per website'),
        el('div', { class: 'ld-rep-bars' }, [['youtube.com', 1, '5h 22m'], ['turns.dev', 0.481, '2h 35m'], ['x.com', 0.18, '58m'], ['claude.ai', 0.087, '28m'], ['opticon.observer', 0.037, '12m']].map(([name, share, time], k) =>
          el('div', null, el('span', null, name), el('i', { style: { width: share * 100 + '%', background: ['#4e79a7', '#f28e2b', '#59a14f', '#e15759', '#76b7b2'][k] } }), el('em', null, time))))),
    ];
  })();
  /// Which report is where in the stack (the first in front); kept as it's clicked, so drawing it again keeps it.
  let reportOrder = REPORT.map((_, i) => i);
  /// Where a card goes in the stack, `fan` (0 to 1) of the way out from all on top of one another.
  const reportPlace = (depth, fan) => ({
    transform: `translate(${depth * 62 * fan}px, ${depth * 8 * fan}px) rotate(${depth * 1.6 * fan}deg) scale(${1 - depth * 0.035})`,
    zIndex: String(REPORT.length - depth), filter: depth ? `brightness(${1 - depth * 0.1})` : 'none',
  });
  /// Moves the reports to where reportOrder puts them, in whichever stack is on the page. `fan`: how far they're
  /// fanned out (worked out now: the page may have scrolled since they were drawn).
  const placeReports = (stack, fan = P.smooth(showProgress(6), 0.15, 0.6)) => {
    for (const card of stack.querySelectorAll('.ld-rep-card')) Object.assign(card.style, reportPlace(reportOrder.indexOf(+card.dataset.report), fan));
  };
  /// The reports go round by themselves, the one in front to the back every few seconds, once scrolling has fanned
  /// them out, while the stack is on the screen and the pointer isn't over any of them; a click puts it off for a
  /// while. Not if motion isn't wanted.
  const REPORT_EVERY = 4000;
  let reportTimer = null, reportNext = 0, reportHovered = false;
  const reportCycle = () => {
    if (reportTimer || (window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches)) return;
    reportNext = Date.now() + REPORT_EVERY;
    reportTimer = setInterval(() => {
      const stack = document.querySelector('.ld-stack');
      if (!stack) { clearInterval(reportTimer); reportTimer = null; return; }
      const r = stack.getBoundingClientRect(), seen = r.bottom > 0 && r.top < window.innerHeight && !document.hidden;
      const fanned = P.smooth(showProgress(6), 0.15, 0.6) > 0.99;
      // (Held back while hovered, out of sight or not fanned out yet, so the one in front has its full time once
      // it's looked at again.)
      if (!seen || !fanned || reportHovered) { reportNext = Math.max(reportNext, Date.now() + REPORT_EVERY / 2); return; }
      if (Date.now() < reportNext) return;
      reportOrder = reportOrder.slice(1).concat(reportOrder[0]);
      placeReports(stack);
      reportNext = Date.now() + REPORT_EVERY;
    }, 250);
  };
  const showGuides = () => {
    // (The one in front is always there, the others hidden behind it; scrolling fans them out.)
    const t = showProgress(6), fan = P.smooth(t, 0.15, 0.6);
    const cards = REPORT.map((draw, i) => el('div', { class: 'ld-rep-card', 'data-report': String(i) }, draw()));
    const stack = el('div', { class: 'ld-stack' }, cards);
    placeReports(stack, fan);
    // (Whether the pointer is over the reports. The stack's own box is only as tall as the cards, which overlap it.)
    stack.addEventListener('pointerenter', () => { reportHovered = true; });
    stack.addEventListener('pointerleave', () => { reportHovered = false; });
    cards.forEach((card, i) => card.addEventListener('click', () => {
      // The one in front goes to the back; one behind comes to the front (the ones before it going round behind).
      const at = reportOrder.indexOf(i);
      reportOrder = at === 0 ? reportOrder.slice(1).concat(reportOrder[0]) : reportOrder.slice(at).concat(reportOrder.slice(0, at));
      placeReports(stack);
      reportNext = Date.now() + REPORT_EVERY * 2;
    }));
    reportCycle();
    const formats = el('div', { class: 'ld-gformats', style: { opacity: P.smooth(t, 0.6, 0.85) } },
      el('span', null, 'Click one to bring it forward · Saved as'), ['Page', 'PDF', 'Google Doc', 'Notion'].map((f) => el('b', null, f)));
    return el('div', { class: 'ld-guides' }, stack, formats);
  };
  /// "Speak to the point": the microphone started from the menu bar, then what's said and the screen at each line in
  /// turn, the pointer's trail circling what's meant on it (as a transcript copied with screenshots has it), and the
  /// lot copied and pasted to an agent. It plays as its section scrolls up.
  /// The screen at a line, in the card the transcript shows it in: a piece of an app's window (dark, a document's
  /// toolbar) with the pointer's trail on it as Playback draws it (MouseTrail: cyan, two points wide as it's shown here, fainter the
  /// longer before the capture), and under it when it was and the app.
  const speakShot = (trail, length, drawn, cursor, time) => {
    const W = 470, H = 300, cyan = 'rgb(100, 210, 255)';   // (a card about as square as the app's: 340 by 236)
    const button = (x, w, label, fill, ink) => `<rect x="${x}" y="42" width="${w}" height="24" rx="6" fill="${fill}"/><text x="${x + w / 2}" y="58" font-size="11" font-weight="600" text-anchor="middle" fill="${ink}">${label}</text>`;
    const bar = (x, y, w, o) => `<rect x="${x}" y="${y}" width="${w}" height="6" rx="3" fill="#fff" opacity="${o}"/>`;
    const shown = length * drawn, old = length * 0.38;   // (the first loop: older, so fainter)
    const svg = `<svg viewBox="0 0 ${W} ${H}" xmlns="http://www.w3.org/2000/svg" font-family="-apple-system, system-ui, sans-serif">
      <rect width="${W}" height="${H}" fill="#1c1c1e"/><rect width="${W}" height="24" fill="#2c2c2e"/>
      <circle cx="12" cy="12" r="4" fill="#ff5f57"/><circle cx="25" cy="12" r="4" fill="#febc2e"/><circle cx="38" cy="12" r="4" fill="#28c840"/>
      <text x="${W / 2}" y="16" font-size="10" font-weight="600" text-anchor="middle" fill="#98989d">Q3 report</text>
      <text x="16" y="59" font-size="15" font-weight="700" fill="#f2f2f7">Q3 report</text>
      ${button(226, 74, 'Comment', '#3a3a3c', '#e5e5ea')}${button(382, 72, 'Share', '#0a84ff', '#fff')}
      <text x="438" y="84" font-size="9" fill="#8e8e93" text-anchor="middle">Export…</text>
      ${bar(16, 100, 250, 0.16)}${bar(274, 100, 80, 0.1)}${bar(16, 116, 190, 0.1)}${bar(214, 116, 120, 0.16)}${bar(16, 132, 300, 0.1)}
      <rect x="16" y="154" width="438" height="130" rx="8" fill="#fff" opacity="0.05"/>
      ${[52, 78, 64, 96, 84, 108, 72].map((h, n) => `<rect x="${40 + n * 58}" y="${270 - h}" width="34" height="${h}" rx="4" fill="${n === 5 ? '#0a84ff' : '#fff'}" opacity="${n === 5 ? 0.9 : 0.16}"/>`).join('')}
      <path d="${trail}" fill="none" stroke="${cyan}" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round" opacity="0.35"
        stroke-dasharray="${length}" stroke-dashoffset="${(length - shown).toFixed(1)}"/>
      <path d="${trail}" fill="none" stroke="${cyan}" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"
        stroke-dasharray="0 ${old.toFixed(1)} ${Math.max(0, shown - old).toFixed(1)} ${length * 2}"/>
      ${drawn > 0.02 ? `<path transform="translate(${cursor[0]} ${cursor[1]}) scale(0.9)" d="M0 0 L0 14 L4 10.5 L6.6 16.5 L9 15.4 L6.5 9.6 L11.5 9.6 Z" fill="#000" stroke="#fff" stroke-width="1.2" stroke-linejoin="round"/>` : ''}
      </svg>`;
    return el('div', { class: 'ld-preview' }, el('div', { html: svg }),
      // (No room in a card this narrow for "Click to open in Playback": the app leaves it out too.)
      el('div', { class: 'ld-preview-foot' }, el('span', null, time), el('i', null, Sym('mic.fill', { size: 9 }), el('span', null, 'Pages'))));
  };
  const SPEAK = [
    ['4:12:03 PM', 'This Export link is way too easy to miss down here.'],
    ['4:12:09 PM', 'Make it a proper button up here, right next to Share.'],
  ].map((l) => l.concat([l[1].split(' ')]));
  const showSpeak = () => {
    const t = showProgress(7);
    const said = (i, a, b) => {
      const words = SPEAK[i][2], n = Math.round(part(t, a, b) * words.length);
      return n >= words.length ? SPEAK[i][1] : words.slice(0, n).join(' ');
    };
    // (A line's row is there from the start, empty, so nothing moves as it's said.)
    // The line the screen beside is of: the one being said, then the last (as the app shows the picked line's).
    const picked = t < 0.4 ? 0 : 1;
    const line = (i, a, b) => el('div', { class: 'ld-sline' + (t > a && picked === i ? ' ld-now' : ''), style: { opacity: t > a ? 1 : 0 } },
      el('div', { class: 'ld-sline-head' }, el('b', null, 'Me'), Sym('mic.fill', { size: 11, color: 'rgba(255,255,255,0.7)' }), el('span', null, SPEAK[i][0])),
      el('div', { class: 'ld-said', style: { opacity: t < b ? 0.6 : 1 } }, said(i, a, b)));
    // The pointer's trail, all of it on the one screen: round the link it's about (as the first line is said), then
    // from there up to where it should go, and round that (the second).
    // (Drawn by hand: neither loop closes on itself or keeps one radius; each overshoots where it began.)
    const trail = 'M 416 77 C 423 67 447 65 459 71 C 471 78 467 90 452 93 C 435 96 413 94 410 85 C 408 76 421 69 439 68 C 450 68 459 71 463 76'
      + ' C 468 84 410 88 384 72 C 372 62 368 40 349 34 C 330 29 319 45 323 59 C 328 75 353 81 367 70 C 379 60 373 41 357 35 C 348 32 339 35 334 40';
    const length = 489, first = 187 / length;   // (measured: all of it, and the share of it that's the first loop)
    // (The screen comes up beside the second line as it's said: the first loop is drawn by then, the second follows.)
    const drawn = first * P.smooth(t, 0.42, 0.52) + (1 - first) * P.smooth(t, 0.54, 0.74);
    const shot = speakShot(trail, length, drawn, drawn > first + 0.01 ? [334, 40] : [463, 76], SPEAK[1][0]);
    shot.style.setProperty('--at', '103px');
    const copied = t > 0.8;
    return el('div', { class: 'ld-speak' },
      el('div', { class: 'ld-speak-top' },
        el('div', { class: 'ld-pill' + (t > 0.03 ? ' ld-live' : '') }, Sym(t > 0.03 ? 'mic.fill' : 'mic', { size: 11 }), el('span', null, t > 0.03 ? 'Microphone on' : 'Start Microphone'))),
      el('div', { class: 'ld-speak-rows' },
        el('div', { class: 'ld-card ld-stream' }, line(0, 0.05, 0.25), line(1, 0.4, 0.58)),
        el('div', { class: 'ld-previews', style: { opacity: P.smooth(t, 0.4, 0.5) } }, shot)),
      el('div', { class: 'ld-speak-foot', style: { opacity: P.smooth(t, 0.74, 0.8) } },
        el('div', { class: 'ld-pill' + (copied ? ' ld-lit' : '') }, Sym('doc.on.doc', { size: 11 }), el('span', null, 'Copy Recent Transcript')),
        Sym('arrow.right', { size: 12, weight: 'semibold', color: 'rgba(255,255,255,0.5)' }),
        el('div', { class: 'ld-card ld-paste', style: { opacity: P.smooth(t, 0.84, 0.94) } },
          Sym('sparkles', { size: 12, color: 'var(--tl-accent)' }), el('b', null, 'Claude'),
          el('span', null, '“This Export link is way too easy to miss…”'), el('i', null, '2 lines'), el('i', null, '2 screenshots'))));
  };
  /// "Open source": the repository, as a card that opens it.
  const showRepo = () => {
    const t = showProgress(8), o = P.smooth(t, 0.1, 0.4);
    return el('a', { href: REPO, target: '_blank', rel: 'noopener', draggable: 'false', class: 'ld-card ld-repo', style: { opacity: 0.25 + 0.75 * o, transform: `translateY(${(1 - o) * 8}px)` } },
      el('div', { class: 'ld-repo-name' }, Sym('chevron.left.forwardslash.chevron.right', { size: 14, weight: 'medium' }),
        el('span', null, 'antimatter15 / ', el('b', null, 'opticon')), el('i', null, 'Public')),
      el('p', null, 'A menu-bar app for macOS that records your screen every few seconds and lets you scroll back through time or search anything you have seen. It all stays on your Mac.'),
      el('div', { class: 'ld-repo-foot' }, el('span', null, el('u'), 'Swift'), el('span', null, 'macOS 14 or later'),
        el('span', null, 'View on GitHub', Sym('arrow.up.right', { size: 10, weight: 'bold' }))));
  };
  const LAND_SHOWS = [null, showSelection, showPipeline, showTranscript, showAgents, showDaemons, showGuides, showSpeak, showRepo];

  /// Beside "Search everything you have seen": the search bar as a picture. A query types itself in as the
  /// section scrolls into view (its results coming up as they would), and stays once it has.
  const DEMO_QUERY = 'asteroid';
  const showSearch = () => {
    const q = DEMO_QUERY.slice(0, Math.floor(DEMO_QUERY.length * part(showProgress(0), 0.05, 0.8) + 0.001));
    const width = SHOW_W;
    const panel = searchPanel(Object.assign({}, S, { query: q, hits: isSearchable(q) ? search(q).slice(0, 3) : [], selectedHit: null, resultsDismissed: false, searchDrag: [0, 0], searchOffset: [0, 0] }), true, true);
    Object.assign(panel.style, { position: 'relative', left: 'auto', bottom: 'auto', width: width + 'px' });
    panel.removeAttribute('title');
    for (const n of [panel, ...panel.querySelectorAll('[data-act]')]) n.removeAttribute('data-act');
    // (Results grow upwards from the field, as they do on the screen: the field keeps its place.)
    return el('div', { class: 'ld-search', style: { height: 3 * 50 + 1 + 40 } }, panel);
  };
  LAND_SHOWS[0] = showSearch;

  /// The landing page's measurements for this window. Wide: each feature's words with its picture beside them.
  /// Under 900 points: the picture below the words. A picture is drawn 600 points wide and scaled to the room
  /// (`scale`), so its height is known without measuring anything.
  const SHOW_W = 600, SHOW_H = [191, 286, 400, 262, 230, 192, 452, 280, 150];
  /// The first section's words under its heading, and its last line.
  const LEAD = 'Scroll back to any moment, or search for anything you’ve ever seen on your screen, or heard on a call. It all stays private on your Mac.';
  const HINT = 'Scroll to see what it does, then keep going: the timeline starts at the Big Bang';
  let landCache = null;
  const landSizes = () => {
    const w = S.w, h = S.h;
    if (landCache && landCache.w === w && landCache.h === h) return landCache;
    const stacked = w < 900, narrow = w < 560, margin = narrow ? 24 : 48;
    const col = Math.min(1180, w - 2 * margin), gap = stacked ? 28 : 56;
    const textW = stacked ? col : ((col - gap) * 5) / 11, showW = stacked ? col : ((col - gap) * 6) / 11;
    const scale = Math.min(1, showW / SHOW_W);
    // (Under the page's foot: the timeline, and the search bar where there is one.)
    const foot = searchHidden() ? hud() + 32 : 150;
    // The first section fills the screen, between the menu bar and the foot. On a phone held upright it's the
    // screen's height exactly wherever its words fit that (they're then in the middle of what's left between the
    // menu bar and the timeline, as far from the one as from the other), and where they don't, as tall as they
    // are, to be scrolled: not a fixed height taller than the screen, which put them low, with the last line under
    // the timeline. How tall the words are is worked out here, near enough, from what the styles give each
    // (.ld-short, on a screen under 640 points tall, is the tighter of the two).
    let hero = Math.max(520, h), heroPad = [34, foot];
    if (narrow) {
      const short = h < 640, colW = Math.min(760, w - 2 * margin);
      const heading = short ? P.clamp(Math.min(0.06 * w, 0.09 * h), 34, 72) : P.clamp(0.06 * w, 40, 72);
      const leadLines = Math.ceil((LEAD.length * 8.2) / Math.min(640, colW)), hintLines = Math.ceil((HINT.length * 6.4) / (colW - 21));
      const rowWraps = 196 + 16 + 106 > colW;   // (the button, and what's said beside it)
      const words = (short ? 64 + 28 : 96 + 36) + 8 + 2 * heading * 0.98 + (short ? 12 : 20) + leadLines * 24
        + (short ? 18 : 30) + 42 + (rowWraps ? 32 : 0) + (short ? 22 : 56) + hintLines * 15.6;
      heroPad = [34 + 16, hud() + 16];
      hero = Math.max(h, Math.ceil(heroPad[0] + words + heroPad[1]));
    }
    const last = Math.max(520, h);
    const tops = [], heights = [], centres = [];
    let top = hero;
    FEATURES.forEach(([, title, text, more], i) => {
      let height = Math.max(380, Math.round(h * 0.58)), centre = height / 2;
      if (stacked) {
        // (How tall the words are, near enough: they and the picture are centred in the section together.)
        const headSize = P.clamp(0.024 * w, 22, 30), bodyW = textW - (narrow ? 0 : 84);
        const words = (narrow ? 76 : 0) + 22 + Math.ceil((title.length * headSize * 0.56) / bodyW) * headSize * 1.15 + 10 + Math.ceil((text.length * 7.7) / bodyW) * 24.8;
        const picture = SHOW_H[i] * scale, extra = more ? 34 : 0;   // (a link under the words)
        height = Math.round(36 + words + extra + gap + picture + 36);
        centre = height - 36 - picture / 2;
      }
      tops.push(top); heights.push(height); centres.push(centre);
      top += height;
    });
    // The first screen's rain of windows, where there's room for it beside the words: they move to the left of the
    // column the features below line up in, and the windows fall down the rest.
    const rain = w >= 1060 && h >= 560;
    const heroLeft = rain ? Math.max(margin, (w - col) / 2) : 0, heroW = rain ? Math.min(600, Math.round(w * 0.46)) : 0;
    const rainLeft = heroLeft + heroW + 40;
    return (landCache = { w, h, stacked, narrow, margin, col, gap, scale, foot, hero, heroPad, last, tops, heights, centres, lastTop: top, total: top + last,
      rain, heroLeft, heroW, rainLeft });
  };
  const landHeight = () => landSizes().total;
  /// The page itself, lifted by how far it has been scrolled; under it, the history at its first moment.
  // The page is long and mostly still: each part is built again only when it changes (its key does), and
  // otherwise just named, for P.morph to leave as it is (data-keep). `landLive` is what's on the page now.
  const landLive = new Map();
  const kept = (slot, key, attrs, build) => {
    const fresh = landLive.get(slot) !== key;
    landLive.set(slot, key);
    return el('div', Object.assign({ 'data-keep': key }, attrs), fresh ? build() : null);
  };
  /// Windows from the history that fall down the first screen, beside its words (chapter.event in P.data.artifacts):
  /// the most colourful and the easiest to tell at a glance, from the first cells to the Moon.
  const RAIN = ['9.0', '10.3', '10.5', '11.0', '13.4', '14.1', '14.2', '15.10', '15.12', '15.13', '16.2', '16.4', '16.9', '17.8', '18.3', '18.10', '19.13', '20.0', '20.5', '21.2', '21.3', '21.10', '22.0', '22.1', '22.3', '23.1'];
  /// The rain: each window drawn once, as it is at the end of its event, small, and falling by CSS (nothing is
  /// drawn again as it falls). Where each falls, how big and how fast is the same on every visit (P.rnd).
  const rainView = (z) => {
    const width = z.w - z.rainLeft, height = z.h, stage = P.Stage([z.w, z.h]);
    const drops = [];
    // Two layers, for depth: far back, smaller, dimmer windows falling slowly; in front, bigger ones falling faster,
    // passing over them. In a layer, the windows are scattered over a sheet as wide as the room and much taller than
    // the screen, each somewhere of its own (a place is tried again until it's clear of the others by a margin, the
    // sheet's top and bottom counting as one: it loops), and the whole sheet falls at one speed. So in a layer they're
    // spread out irregularly and never catch up with one another; between the layers, they cross.
    const still = !!(window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches);
    const LAYERS = [
      { scale: [0.3, 0.12], speed: 15, opacity: 0.55, fill: 0.45, pad: 24 },   // behind
      { scale: [0.5, 0.22], speed: 30, opacity: 1, fill: 0.42, pad: 34 },      // in front
    ];
    LAYERS.forEach((layer, depth) => {
      const items = [];
      RAIN.forEach((key, i) => {
        // (A third of them behind, the rest in front.)
        if ((i % 3 === 1) !== (depth === 0)) return;
        const [c, e] = key.split('.'), art = (P.data.artifacts[c] || {})[e];
        if (!art) return;
        const scale = Math.min(layer.scale[0] + layer.scale[1] * P.rnd(i, 71), (width * 0.62) / art.size[0]);
        items.push({ key, art, i, scale, ww: art.size[0] * scale, wh: art.size[1] * scale });
      });
      if (!items.length) return;
      const pad = layer.pad;
      const tallest = Math.max(...items.map((d) => d.wh)), top = -tallest - 20;
      const area = items.reduce((n, d) => n + (d.ww + pad) * (d.wh + pad), 0);
      let length = Math.max(height + tallest + 40, area / (width * layer.fill));
      // Bigger ones first (they're the hardest to fit); if one won't go anywhere, the sheet grows and they're placed again.
      const order = items.slice().sort((a, b) => b.ww * b.wh - a.ww * a.wh);
      for (let round = 0; round < 12; round++) {
        const placed = [];
        const clear = (x, y, d) => placed.every((o) => [-length, 0, length].every((shift) =>
          x + d.ww + pad <= o.x || o.x + o.ww + pad <= x || y + d.wh + pad <= o.y + shift || o.y + shift + o.wh + pad <= y));
        let fits = true;
        for (const d of order) {
          let spot = null;
          for (let tries = 0; tries < 300 && !spot; tries++) {
            const x = P.rnd(d.i * 31 + tries, 90 + round) * Math.max(0, width - d.ww), y = P.rnd(d.i * 31 + tries, 120 + round) * length;
            if (clear(x, y, d)) spot = { x, y };
          }
          if (!spot) { fits = false; break; }
          Object.assign(d, spot);
          placed.push(d);
        }
        if (fits) break;
        length *= 1.12;
      }
      items.forEach(({ key, art, i, scale, ww, wh, x, y }) => {
        if (x === undefined) return;
        const draw = (t) => P.desktopWindow(P.Win({ id: 'rain-' + key, title: art.title, size: art.size, center: [art.size[0] / 2, art.size[1] / 2],
          content: { case: 'artifact', args: [art, t, null] }, bare: art.case === 'music' || art.case === 'clippy' }), stage);
        const win = draw(1);
        if (!win) return;
        // Each plays its event over and over as it falls (rainPlay), from its own place in it.
        const inner = el('div', { style: { width: art.size[0], height: art.size[1], transform: `scale(${scale})` } }, win);
        inner._rain = { draw, period: 7 + 5 * P.rnd(i, 75), offset: P.rnd(i, 76), shown: 1 };
        const node = el('div', { class: 'ld-drop', style: { left: Math.round(x), width: ww, height: wh, zIndex: depth, opacity: layer.opacity } }, inner);
        // The fall: a transform from fixed numbers, which the browser runs off the page's own thread (CSS variables in
        // keyframes would keep it on it, and it would stutter whenever the page has work to do). Without motion, it
        // stays where it would be.
        if (still) node.style.transform = `translateY(${Math.round(top + y)}px)`;
        else node.animate([{ transform: `translateY(${top}px)` }, { transform: `translateY(${top + length}px)` }],
          { duration: (length / layer.speed) * 1000, iterations: Infinity, iterationStart: y / length, easing: 'linear' });
        rainHover(node);
        drops.push({ node });
      });
    });
    rainPlay();
    return drops.map((d) => d.node);
  };
  /// Hovering a window of the rain says what it is: a piece of the history further down the page. The tooltip is
  /// pinned to the window (above it, or below it if there's no room) and falls with it.
  let rainTip = null, rainTipOn = null, rainTipFrame = 0, rainPointer = [0, 0];
  const rainTipHide = () => {
    if (rainTip) rainTip.classList.remove('ld-on');
    rainTipOn = null;
    cancelAnimationFrame(rainTipFrame);
  };
  const rainTipFollow = () => {
    const node = rainTipOn;
    if (!node || !node.isConnected) { rainTipHide(); return; }
    const r = node.getBoundingClientRect();
    // (A window that's fallen out from under a pointer that stays still isn't told the pointer has left.)
    const [px, py] = rainPointer;
    if (px < r.left || px > r.right || py < r.top || py > r.bottom) { rainTipHide(); return; }
    const w = rainTip.offsetWidth, h = rainTip.offsetHeight, gap = 9;
    const below = r.top - gap - h < 40;   // (not up under the menu bar)
    const x = P.clamp(r.left + r.width / 2 - w / 2, 8, window.innerWidth - w - 8);
    rainTip.style.left = Math.round(x) + 'px';
    rainTip.style.top = Math.round(below ? r.bottom + gap : r.top - gap - h) + 'px';
    rainTip.classList.toggle('ld-below', below);
    rainTip.style.setProperty('--caret', Math.round(P.clamp(r.left + r.width / 2 - x, 14, w - 14)) + 'px');
    rainTipFrame = requestAnimationFrame(rainTipFollow);
  };
  const rainHover = (node) => {
    node.addEventListener('pointerenter', (e) => {
      if (!rainTip) {
        rainTip = el('div', { class: 'ld-rain-tip' }, Sym('chevron.down', { size: 11, weight: 'semibold' }),
          el('span', null, 'Scroll down to see everything, starting with the Big Bang'));
        document.body.appendChild(rainTip);
        // (Scrolled, the window has gone from under the pointer, but that's only noticed when the pointer next moves.)
        document.addEventListener('scroll', rainTipHide, true);
      }
      rainPointer = [e.clientX, e.clientY];
      cancelAnimationFrame(rainTipFrame);
      rainTipOn = node;
      rainTip.classList.add('ld-on');
      rainTipFollow();
    });
    node.addEventListener('pointermove', (e) => { rainPointer = [e.clientX, e.clientY]; });
    node.addEventListener('pointerleave', () => { if (rainTipOn === node) rainTipHide(); });
  };
  /// The rain's windows move: each plays its event (what's typed, what comes up, what changes) from the start
  /// to the end, rests on the end a while, and plays again. A few times a second, only those on the screen, a
  /// third of them at a time, and not at all if motion isn't wanted; it stops once the rain is gone.
  let rainTimer = null;
  const rainPlay = () => {
    if (rainTimer || (window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches)) return;
    let next = 0;
    rainTimer = setInterval(() => {
      const box = document.querySelector('.ld-rain');
      if (!box) { clearInterval(rainTimer); rainTimer = null; return; }
      if (document.hidden) return;
      const start = performance.now(), now = start / 1000, room = box.getBoundingClientRect();
      const all = box.querySelectorAll('.ld-drop > div');
      // In turn, from where the last tick stopped, until about 5 ms have gone (a window takes a few to draw): the
      // page keeps scrolling smoothly, and those on the screen move a few times a second.
      for (let k = 0; k < all.length && performance.now() - start < 5; k++) {
        const inner = all[next++ % all.length], r = inner._rain;
        if (!r || r.still) continue;
        const b = inner.getBoundingClientRect();
        if (b.bottom < room.top || b.top > room.bottom) continue;
        // Played over the first 70% of its period, then held at the end.
        const phase = (now / r.period + r.offset) % 1;
        const t = Math.round(Math.min(1, phase / 0.7) * 60) / 60;
        if (t === r.shown) continue;
        r.shown = t;
        const began = performance.now(), drawn = r.draw(Math.max(0.02, t));
        if (drawn && inner.firstChild) P.morph(inner.firstChild, drawn);
        // (One that's slow to draw on this machine, a game drawn on a canvas, say, stays still from now on.)
        if (performance.now() - began > 12) r.still = true;
      }
    }, 100);
  };

  const landing = (S) => {
    const z = landSizes();
    if (S.land >= z.total) { landLive.clear(); return null; }
    const size = `${S.w}x${S.h}`;
    const p = (cls, text) => el('div', { class: cls }, text);
    const colW = Math.min(760, S.w - 2 * (z.narrow ? 24 : 32));
    // On a short screen (a laptop's browser with its bars, an iPad in landscape) the first section is drawn smaller, to
    // fit between the menu bar and the timeline: its heading sized by the height too. (`safe`: if it still doesn't fit,
    // it runs on down the page, where it can be scrolled to, not up under the menu bar.)
    const short = S.h < 640;
    // (With the rain beside it, the first section's words are on the left.)
    const section = (height, kids) => kept('hero', 'hero|' + size, { class: 'ld-section', style: Object.assign({ height, paddingTop: z.heroPad[0], paddingBottom: z.heroPad[1], alignItems: 'safe center' },
      z.rain ? { justifyContent: 'flex-start', paddingLeft: z.heroLeft, boxSizing: 'border-box' } : null) }, () => el('div', { class: 'ld-col' + (short ? ' ld-short' : ''), style: { width: z.rain ? z.heroW : colW } }, kids()));
    // (In from under the menu bar, and gone before the search bar and the timeline at the foot of the screen.)
    const fade = `linear-gradient(to bottom, transparent 20px, #000 ${Math.round(S.h * 0.16)}px, #000 ${S.h - z.foot - 90}px, transparent ${S.h - z.foot}px)`;
    const rainStyle = { left: z.rainLeft, height: S.h, WebkitMaskImage: fade, maskImage: fade };
    // (Once what draws the history's windows has loaded: the first screen comes up without waiting for it. Its place
    // among the page's parts is taken from the start, so the parts after it keep theirs when it comes.)
    const rain = z.rain && (P.everything ? kept('rain', 'rain|' + size, { class: 'ld-rain', style: rainStyle }, () => rainView(z))
      : el('div', { 'data-keep': 'rain-waiting' }));
    // A feature's picture: drawn at its own size, scaled to the room.
    const show = (i) => el('div', { style: { width: SHOW_W * z.scale, height: SHOW_H[i] * z.scale, flex: 'none' } },
      el('div', { class: 'ld-show-in', style: { width: SHOW_W, height: SHOW_H[i], transform: z.scale === 1 ? null : `scale(${z.scale})` } }, LAND_SHOWS[i] ? LAND_SHOWS[i]() : null));
    // Once the last section is alone on the page, the history (the BIOS) comes up behind it.
    const gone = P.smooth(S.land, z.lastTop, z.lastTop + z.last * 0.45);
    // Behind the page: the desktop as it is today (Opticon's own, purple), with its menu bar over the page. It
    // goes as the history comes up, which starts in the dark.
    const stage = P.Stage([S.w, S.h]), CP = P.CP, clock = CP.clock(CP.end), sun = { percent: 54, left: null };   // (an ordinary battery: the Sun's countdown belongs to the history)
    const layer = (frame) => { const n = P.sceneLayer(frame, stage, clock, sun, 1); n.style.pointerEvents = 'none'; return n; };
    const over = { position: 'absolute', left: 0, top: 0, width: S.w, height: S.h, pointerEvents: 'none', opacity: 1 - gone, display: gone < 1 ? 'block' : 'none' };
    const backdrop = kept('back', 'back|' + size, { style: over }, () => [layer(Object.assign(P.Scenes.today(stage), { menu: 0 })), el('div', { class: 'ld-back' })]);
    // (The menu bar is at the top of the page, and scrolls away with it.)
    const menu = kept('menu', 'menu|' + size, { style: { position: 'absolute', left: 0, top: 0, width: S.w, height: S.h, pointerEvents: 'none', overflow: 'hidden' } }, () => layer(Object.assign(P.Scenes.today(stage), { black: 0, today: 0 })));
    const page = el('div', { class: 'ld-page', 'data-act': 'land', style: { width: S.w } },
      rain,
      section(z.hero, () => [
        el('img', { src: ICON, width: 96, height: 96, draggable: 'false', class: 'ld-icon' }),
        p('ld-name', 'Opticon'),
        el('div', { class: 'ld-title ld-hero', style: short ? { fontSize: P.clamp(Math.min(0.06 * S.w, 0.09 * S.h), 34, 72) } : null }, 'You Can See', el('br'), el('span', { class: 'ld-grad' }, 'Everything.')),
        p('ld-lead', LEAD),
        el('div', { class: 'ld-row' }, downloadButton('Download for Mac', true), p('ld-note', 'macOS 14 or later')),
        el('div', { class: 'ld-scroll' }, Sym('chevron.down', { size: 13, weight: 'semibold' }), el('span', null, HINT))]),
      // (A picture's key has how far it has played, in 400ths: off the screen that's 0 or 1, and it's left alone.
      // The words beside it are kept apart from it, so text selected there stays selected as the picture plays.)
      FEATURES.map(([symbol, title, text, more], i) => el('div', { class: 'ld-section', style: { height: z.heights[i] } },
        el('div', { class: 'ld-wide', style: { width: z.col, gap: z.gap, gridTemplateColumns: z.stacked ? 'minmax(0, 1fr)' : 'minmax(0, 5fr) minmax(0, 6fr)' } },
          kept('t' + i, `t${i}|${size}`, { class: 'ld-feature' }, () => [
            el('div', { class: 'ld-badge' }, Sym(symbol, { size: 24, weight: 'medium' })),
            el('div', { class: 'ld-text' }, p('ld-count', String(i + 1).padStart(2, '0')), p('ld-head', title), p('ld-body', text), more && el('div', { class: 'ld-more' }, more()))]),
          kept('f' + i, `f${i}|${size}|${Math.round(showProgress(i) * 400)}`, { class: 'ld-show', style: { justifyContent: z.stacked ? 'flex-start' : 'center' } }, () => show(i))))),
      kept('last', 'last|' + size, { class: 'ld-section', style: { height: z.last, paddingBottom: z.foot } }, () => el('div', { class: 'ld-col ld-panel', style: z.narrow ? { width: colW - 28, padding: '26px 22px', margin: '0 -8px' } : { width: colW } },
        p('ld-title ld-small', 'Before your first recording, there was everything else.'),
        p('ld-lead', 'Until you’ve recorded something, your timeline has nothing in it. So we filled it in with the history of the universe: 13.8 billion years, as it might have looked on a Mac desktop. It works the same way Playback does. Keep scrolling to try it.'),
        el('div', { class: 'ld-row' }, downloadButton('Download Opticon', true), p('ld-note', 'macOS 14 or later')))),
      menu);
    // The page scrolls as any page does (the browser's own scrolling, with its momentum): S.land follows where it is.
    // (The room after it is the screen's height: scrolled to the end, the page has gone and the history is all there is.)
    const scroller = el('div', { class: 'ld-scroller', style: { width: S.w, height: S.h } }, page, el('div', { style: { height: S.h, pointerEvents: 'none' } }));
    return [backdrop, scroller];
  };
  P.views.welcomeCard = welcomeCard;

  /// PrologueTimeline: the bottom band.
  const LAND_COLOR = 'rgba(235, 235, 245, 0.85)';
  const timeline = (S) => {
    const CP = P.CP, p = S.p, span = S.span, w = S.w, chapters = CP.chapters, last = chapters.length - 1;
    const tp = axis(), onLanding = tp < 0;
    const x = (unit) => ((unit - (tp - span / 2)) / span) * w;
    const m = onMaterial();

    // The date (or, in the first billion years, the time since the Big Bang) and how long ago.
    const early = CP.time(p) < 1e9 * CP.yr && CP.locate(p).index < last;
    // (A phone held upright has the one row too, with the chapter's name in it over the playhead, and less room in
    // it: the time since the Big Bang is said as the menu bar's clock says it, "t + 380,000 yr".)
    const phone = w < 560;
    const rowTexts = [onLanding ? 'Landing Page' : early ? (phone ? CP.clock(p) : CP.elapsedText(p)) : CP.yearText(p, S.epochDate),
      w >= 620 && (onLanding ? 'Before the Big Bang' : early ? CP.agoText(CP.yearsAgo(p)) : CP.elapsedText(p))];
    // (What there's no room for is left out: how long ago, where it would run under the chapter's name over the
    // playhead; the link, on a screen so narrow that the date reaches it.)
    const dateW = 16 + P.textWidth(rowTexts[0], 13, 'semibold', 'default', { digits: true }), linkW = P.textWidth('Download Opticon', 12);
    if (rowTexts[1]) {
      const name = onLanding ? 'Landing Page' : chapters[CP.locate(Math.min(Math.max(0, p), CP.end - 0.001)).index].title;
      if (dateW + 8 + P.textWidth(rowTexts[1], 13) + 10 > w / 2 - (Math.ceil(P.textWidth(name, 12, 'semibold')) + 33) / 2) rowTexts[1] = false;
    }

    // The tooltip: the chapter's name, centered over the hovered point (or the playhead), kept on screen, its pointer
    // touching the bar.
    const hovered = S.hoverX !== null ? tp - span / 2 + (S.hoverX / Math.max(1, w)) * span : tp;
    const hi = CP.locate(Math.min(Math.max(0, hovered), CP.end - 0.001)).index;
    const before = hovered < 0;
    const hx = S.hoverX !== null ? S.hoverX : w / 2;
    const beyond = hovered >= CP.end;
    const tipText = before ? 'Landing Page' : beyond ? 'Nothing recorded yet' : chapters[hi].title;
    const tipFull = Math.ceil(P.textWidth(tipText, 12, 'semibold')) + 33;
    let tipW = tipFull, tipX = Math.max(0, Math.min(hx - tipW / 2, w - tipW));
    let date = true, link = dateW + 14 <= w - 16 - linkW;
    if (phone) {
      // On a phone the date, the name and the link are seldom all short enough for the row.
      const linkLeft = w - 16 - linkW;
      // Where they are (over the playhead, the name is nearer the longer of the other two, the link mostly): the
      // name is moved towards the middle of the room between them, by 12 points at most, its pointer staying on the
      // playhead, and all three are there if that leaves 10 points either side of it.
      const even = P.clamp(dateW + (linkLeft - dateW - tipW) / 2, Math.max(tipX - 12, hx + 11 - tipW), Math.min(tipX + 12, hx - 11));
      if (link && S.hoverX === null && even >= dateW + 10 && even + tipW + 10 <= linkLeft) tipX = even;
      else {
        // Where they aren't, the name stays over the playhead: it begins right of the date, as far over as its
        // pointer still reaches the playhead (a date too long even for that isn't shown), and it's cut short where
        // the screen ends. The link is there when the name leaves it room (under the pointer, say).
        if (tipX < dateW + 10) {
          if (dateW + 10 <= hx - 11) tipX = dateW + 10;
          else date = false;
        }
        tipW = Math.min(tipW, w - 6 - tipX);
        link = link && date && tipX + tipW + 10 <= linkLeft;
      }
    }
    const timeRow = abs({ left: 16, right: 16, top: 9.5, height: 24, display: 'flex', alignItems: 'center', pointerEvents: 'none' },
      H({ align: 'firstTextBaseline', spacing: 8, style: { flex: '1 1 0', minWidth: 0 } },
        date && T(rowTexts[0], { size: 13, weight: 'semibold', digits: true, nowrap: true }),
        date && rowTexts[1] && T(rowTexts[1], { size: 13, nowrap: true, style: m.secondary }),
        Spacer(),
        link && el('a', { href: DOWNLOAD, class: 'ld-link', draggable: 'false', style: Object.assign({ fontSize: 12, whiteSpace: 'pre' }, m.secondary) }, 'Download Opticon')));

    // Where chapters start. Zoomed out they crowd together: a label is skipped when it would overlap the one
    // after it (and, as in the app, there are none until the start of the recordings is in sight).
    const shown = new Set();
    let lastX = -Infinity;
    for (let i = last; i >= 0; i--) {
      const lx = x(CP.starts[i]);
      const text = i === last ? 'day' : CP.mark(i);
      if (!(text !== '' && lx > -80 && lx < w + 80)) continue;
      if (i === last || lastX - lx >= 64) { shown.add(i); lastX = lx; }
    }
    const labelRow = () => abs({ left: 0, top: 8, width: w, height: 12, overflow: 'hidden', pointerEvents: 'none' },
      chapters.map((c, i) => shown.has(i) && T(i === last ? dayFormat(S.epochDate) : CP.mark(i), { size: 10, weight: i === last ? 'medium' : 'regular', digits: true, nowrap: true,
        style: Object.assign({ position: 'absolute', left: x(CP.starts[i]) - P.textWidth(i === last ? dayFormat(S.epochDate) : CP.mark(i), 10, i === last ? 'medium' : 'regular', 'default', { digits: true }) / 2, top: 6 - P.lineHeight(10) / 2 - 0.5 },
          i === last ? { color: m.primary } : m.secondary) })));
    // (.blurredUnderEnds: where the date row's two ends lie over the labels, they're blurred, so they don't read through its text.)
    const endL = date ? 16 + P.textWidth(rowTexts[0], 13, 'semibold', 'default', { digits: true }) + (rowTexts[1] ? 8 + P.textWidth(rowTexts[1], 13) : 0) + 28 : 0;
    const endR = link ? 16 + linkW + 28 : 0;
    const eA = Math.min(endL, w / 2), eB = Math.min(endL + 16, w / 2), eC = Math.max(w - endR - 16, w / 2), eD = Math.max(w - endR, w / 2);
    const ends = (on, off) => { const g = `linear-gradient(to right, ${on} ${eA}px, ${off} ${eB}px, ${off} ${eC}px, ${on} ${eD}px)`; return { maskImage: g, WebkitMaskImage: g }; };
    const labels = abs({ left: 0, top: 18, width: w, height: 28, pointerEvents: 'none' },
      abs(Object.assign({ inset: 0 }, ends('transparent', '#000')), labelRow()),
      abs(Object.assign({ inset: 0, filter: 'blur(3px)' }, ends('#000', 'transparent')), labelRow()));

    const canvas = P.Canvas(w, 34, (ctx, cw, ch) => {
      // The landing page's stretch, before the history.
      // A stretch of the bar. Where a run of them begins or ends (the very start, either side of the gap) its
      // corners are rounded, like a day's lump on the recordings' timeline zoomed out.
      const stretch = (x0, width, left, right) => {
        const y = (ch - 18) / 2, r = Math.min(4, width / 2);
        if (!(left || right) || !ctx.roundRect) { ctx.fillRect(x0, y, width, 18); return; }
        ctx.beginPath();
        ctx.roundRect(x0, y, width, 18, [left ? r : 0, right ? r : 0, right ? r : 0, left ? r : 0]);
        ctx.fill();
      };
      // The landing page's stretch, before the history.
      const l0 = x(-LAND_UNITS), l1 = x(0);
      if (l1 > 0 && l0 < w) {
        ctx.fillStyle = LAND_COLOR; stretch(l0, Math.max(1.5, l1 - l0 - 1.5), true, false);
        ctx.fillStyle = white(0.35); ctx.fillRect(l0, 0, 1, 9);
      }
      chapters.forEach((c, i) => {
        if (c.isGap) return;
        const x0 = x(CP.starts[i]), x1 = x(CP.starts[i] + c.length);
        if (!(x1 > 0 && x0 < w)) return;
        ctx.fillStyle = P.arr(c.color, 0.85);
        const first = i > 0 && chapters[i - 1].isGap,   // (the very first follows the landing page's stretch)
        last = i + 1 < chapters.length && chapters[i + 1].isGap;
        // (The last of a run takes its whole length: the 1.5-point break is between neighbours.)
        stretch(x0, Math.max(1.5, x1 - x0 - (last ? 0 : 1.5)), first, last);
      });
      // Your recordings, from the end of the history on (none here).
      const xr = x(CP.end);
      if (xr < w) { ctx.fillStyle = white(0.12); ctx.fillRect(xr, (ch - 18) / 2, w - xr, 18); }
      // Ticks at each chapter's start, and smaller ones at each event.
      const events = (w / span) * CP.unit >= 3;
      chapters.forEach((c, i) => {
        let at = CP.starts[i];
        const tx = x(at);
        if (tx > -2 && tx < w + 2) { ctx.fillStyle = white(0.35); ctx.fillRect(tx, 0, 1, 9); }
        if (!events) return;
        ctx.fillStyle = white(0.2);
        for (let k = 0; k < c.events.length - 1; k++) {
          at += c.events[k].weight * CP.unit;
          const ex = x(at);
          if (ex > -2 && ex < w + 2) ctx.fillRect(ex, 0, 1, 4);
        }
      });
    }, { position: 'absolute', left: 0, top: 0, pointerEvents: 'none' });

    // The range picked for a video.
    let clip = null;
    if (S.clip) {
      const x0 = Math.max(0, x(S.clip[0])), x1 = Math.min(w, x(S.clip[1]));
      if (x1 > x0) clip = abs(Object.assign({ left: x0, top: 0, width: Math.max(2, x1 - x0), height: 34, background: accent(0.4) }, border(accent(), 1.5)));
    }
    // The tooltip (where it is was worked out with the date's row, above; a name cut short ends in an ellipsis).
    const tooltip = H({ spacing: 6, style: { position: 'absolute', left: tipX, top: -31, width: tipW, boxSizing: 'border-box', padding: '5px 9px', borderRadius: 7, background: P.white(0.12), pointerEvents: 'none' } },
      div({ width: 9, height: 9, borderRadius: 2, flex: 'none', background: before ? LAND_COLOR : beyond ? white(0.6) : P.arr(chapters[hi].color) }),
      T(tipText, tipW < tipFull ? { size: 12, weight: 'semibold', lineLimit: 1 } : { size: 12, weight: 'semibold', nowrap: true }),
      abs({ left: Math.max(5, Math.min(hx - tipX - 6, tipW - 17)), top: 'calc(100% - 0.5px)', width: 12, height: 6.5, background: P.white(0.12), clipPath: 'polygon(0 0, 100% 0, 50% 100%)' }));
    const bar = act(abs({ left: 0, top: 40, width: w, height: 34 },
      canvas,
      slot({ pointerEvents: 'none' }, clip),
      abs({ left: w / 2 - 1.5, top: 2, width: 3, height: 30, borderRadius: 1.5, background: '#fff', boxShadow: '0 0 4px rgba(0,0,0,0.33)', pointerEvents: 'none' }),
      tooltip), 'bar');
    // (The whole band can be dragged, not only the bar: 'band' is the bar's drag without its click, which jumps.)
    return act(abs({ left: 0, bottom: 0, width: w, height: hud(), pointerEvents: 'auto', color: m.primary }, material(0), timeRow, labels, bar), 'band');
  };
  const days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  /// DateFormatter "EEE MMM d"
  const dayFormat = (d) => `${days[d.getDay()]} ${months[d.getMonth()]} ${d.getDate()}`;

  /// HitRow's snippet: FTS-style [markers] in bold yellow.
  const snippetText = (s) => {
    const kids = [];
    let rest = s.replace(/\n/g, ' ');
    for (;;) {
      const open = rest.indexOf('[');
      if (open < 0) break;
      kids.push(rest.slice(0, open));
      const after = rest.slice(open + 1);
      const close = after.indexOf(']');
      if (close < 0) { rest = after; break; }
      kids.push(el('span', { style: { fontWeight: 700, color: sys('yellow') } }, after.slice(0, close)));
      rest = after.slice(close + 1);
    }
    kids.push(rest);
    const t = T('', { size: 13, lineLimit: 1 });
    for (const k of kids) if (k !== '') t.appendChild(k instanceof Node ? k : document.createTextNode(k));
    return t;
  };
  const hitRow = (hit, i, selected, m) => act(div({ height: 50, padding: '7px 14px', display: 'flex', alignItems: 'center', background: selected ? accent(0.35) : 'transparent', flex: 'none' },
    V({ align: 'leading', spacing: 3, style: { flex: '1 1 0', minWidth: 0 } },
      H({ spacing: 6, style: { alignSelf: 'stretch' } },
        Sym('sparkles', { size: 11, style: Object.assign({ backgroundColor: m.secondary.color }, m.secondary) }),
        T(hit.when, { size: 11, weight: 'semibold', digits: true, nowrap: true }),
        T(`· ${hit.app}`, { size: 11, lineLimit: 1, style: m.secondary }),
        Spacer()),
      snippetText(hit.snippet))), 'hit', { i });

  /// AgentAskButton, as it looks with the agents installed (it can't ask anything here).
  const askButton = (dimmed, m) => {
    const node = H({ spacing: 0, style: { borderRadius: 6, color: dimmed ? sys('secondary') : m.primary, flex: 'none' } },
      act(H({ spacing: 4, style: { padding: '0 5px 0 8px', height: 22 } }, Sym('sparkles', { size: 11, weight: 'semibold' }), T('Ask Claude', { size: 12, weight: 'medium', nowrap: true })), 'ask'),
      div({ width: 1, height: 14, background: white(0.18) }),
      act(div({ width: 20, height: 22, display: 'flex', alignItems: 'center', justifyContent: 'center' }, Sym('chevron.down', { size: 9, weight: 'bold' })), 'ask-pick'));
    node.className = 'h tl-ask ' + (dimmed ? 'tl-dim' : 'tl-lit');
    node.title = dimmed ? 'Type a question, then Return to ask Claude Code' : 'Ask Claude Code about your screen history (Return)';
    return node;
  };

  /// AgentTaskCard: a question to the agent, running (a spinner, the step it's on) or done (its answer).
  const taskCard = (t, now, width) => {
    const secondary = sys('secondary'), tertiary = white(0.3);
    const done = taskDone(t, now), elapsed = taskElapsed(t, now);
    const reached = TASK_STEPS.filter((s) => elapsed >= s[0]), step = reached[reached.length - 1];
    const tools = reached.filter((s) => s[1] === 'tool').length;
    const hh = t.asked.getHours(), asked = `${((hh + 11) % 12) + 1}:${String(t.asked.getMinutes()).padStart(2, '0')} ${hh < 12 ? 'AM' : 'PM'}`;
    const subtitle = [asked, 'Claude Code'].concat(tools ? [tools === 1 ? '1 step' : `${tools} steps`] : [], [`0:${String(Math.floor(elapsed)).padStart(2, '0')}`]).join(' · ');
    const iconButton = (symbol, name, help, turned) => {
      const n = act(div({ width: 20, height: 20, borderRadius: 10, background: white(0.1), display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none', color: secondary, transform: turned ? 'rotate(180deg)' : null },
        Sym(symbol, { size: 10, weight: 'bold' })), name, { i: t.id });
      n.title = help;
      return n;
    };
    const clamp = (lines) => ({ alignSelf: 'stretch', display: '-webkit-box', webkitBoxOrient: 'vertical', webkitLineClamp: lines, overflow: 'hidden' });
    const header = H({ align: 'top', spacing: 8, style: { alignSelf: 'stretch' } },
      div({ width: 16, height: 16, marginTop: 1, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, done ? Sym('sparkles', { size: 13, color: accent() }) : el('div', { class: 'ld-spin', style: { width: 13, height: 13 } })),
      act(V({ align: 'leading', spacing: 2, style: { flex: '1 1 0', minWidth: 0 } },
        T(t.prompt, { size: 13, weight: 'semibold', style: clamp(t.collapsed ? 1 : 3) }),
        T(subtitle, { size: 11, digits: true, color: secondary, nowrap: true })), 'task-toggle', { i: t.id }),
      div({ display: done ? 'block' : 'none', flex: 'none' }, iconButton('doc.on.doc', 'task-copy', 'Copy the answer')),
      div({ display: done ? 'block' : 'none', flex: 'none' }, iconButton('chevron.down', 'task-toggle', t.collapsed ? 'Show the answer' : 'Collapse', t.collapsed)),
      iconButton('xmark', 'task-close', done ? 'Dismiss' : 'Stop'));
    // Running: the step it's on, one line (StepTicker).
    const ticker = !done && step && H({ spacing: 6, style: { alignSelf: 'stretch', height: 16, marginTop: 8, overflow: 'hidden' } },
      div({ width: 12, display: 'flex', justifyContent: 'center', flex: 'none', color: tertiary }, Sym({ thinking: 'brain', tool: 'terminal', text: 'text.bubble', info: 'info.circle' }[step[1]], { size: 9, weight: 'semibold' })),
      T(step[2](t), { size: step[1] === 'tool' ? 11 : 12, design: step[1] === 'tool' ? 'monospaced' : undefined, italic: step[1] === 'thinking', color: secondary, lineLimit: 1, style: { flex: '1 1 0', minWidth: 0 } }));
    // Done: the answer. Here, the moments of the history that have the question's words, each a way to go there.
    const moment = (h) => {
      const n = act(H({ spacing: 8, align: 'top', style: { alignSelf: 'stretch', padding: '6px 8px', borderRadius: 8, background: white(0.07) } },
        div({ paddingTop: 2, color: 'rgb(140, 199, 255)', flex: 'none' }, Sym('clock', { size: 11, weight: 'medium' })),
        V({ align: 'leading', spacing: 1, style: { flex: '1 1 0', minWidth: 0 } },
          T(h.when, { size: 12, weight: 'semibold', digits: true, color: 'rgb(140, 199, 255)', nowrap: true }),
          T(String(h.snippet).replace(/[\[\]]/g, ''), { size: 12, color: white(0.85), style: clamp(2) }))), 'task-moment', { p: h.prologue });
      n.className = 'h tl-moment';
      n.title = 'Go to this moment';
      return n;
    };
    const answer = done && !t.collapsed && V({ align: 'leading', spacing: 8, style: { alignSelf: 'stretch', marginTop: 8 } },
      T(t.found.length ? 'Here is where the history of the universe has that:' : 'Nothing in the history of the universe mentions that.', { size: 13, style: { alignSelf: 'stretch' } }),
      t.found.map(moment),
      el('div', { style: Object.assign(P.font(11), { color: secondary, lineHeight: '15px', alignSelf: 'stretch' }) },
        'A stand-in for the real thing. On your Mac, Claude Code answers from your own recordings, with moments, charts and reports. ',
        el('a', { href: DOWNLOAD, class: 'ld-link', draggable: 'false', style: { color: 'rgb(140, 199, 255)' } }, 'Download Opticon')));
    const card = act(V({ align: 'leading', spacing: 0, style: Object.assign({ width, padding: 12, borderRadius: 12, position: 'relative', pointerEvents: 'auto', color: sys('primary'), flex: 'none' },
      border(white(done ? 0.08 : 0.18))) }, header, ticker, answer), 'none');
    card.className = 'v tl-task';
    return card;
  };
  /// AgentTasksColumn: to the right of the search bar, bottoms lined up (above it where there's no room beside it);
  /// the newest at the bottom. It moves with the bar.
  const tasksColumn = (S, now) => {
    if (!S.tasks.length || S.chromeCollapsed || searchHidden()) return null;
    const panelW = Math.min(600, S.w - 24), left = (S.w - panelW) / 2 + S.searchOffset[0] + S.searchDrag[0], bottom = HUD + 16 - (S.searchOffset[1] + S.searchDrag[1]);
    const beside = left + panelW + 12 + 380 <= S.w - 8, width = beside ? 380 : Math.min(380, S.w - 24);
    return V({ align: 'leading', spacing: 8, style: Object.assign({ position: 'absolute', width, maxHeight: Math.max(240, S.h - 320), overflow: 'hidden', justifyContent: 'flex-end' },
      beside ? { left: left + panelW + 12, bottom } : { left: Math.max(12, Math.min(S.w - width - 12, left + panelW - width)), bottom: bottom + 40 + 8 }) },
      S.tasks.map((t) => taskCard(t, now, width)));
  };

  /// SearchPanel: the field, with the matching moments above it (the newest next to it).
  const searchPanel = (S, demo, solid) => {
    // (Its material is a shape filled behind it, not the view's own background: the text on it isn't vibrant.)
    const m = { primary: sys('primary'), secondary: { color: sys('secondary') }, placeholder: white(0.82), typed: white(0.98) };
    const showList = !S.resultsDismissed && S.hits.length > 0 && S.query !== '';
    const none = !S.resultsDismissed && !showList && isSearchable(S.query);
    const rows = [];
    if (showList) for (let i = S.hits.length - 1; i >= 0; i--) rows.push(hitRow(S.hits[i], i, S.selectedHit === i, m));
    const list = act(div({ height: showList ? Math.min(320, S.hits.length * 50) : 0, display: showList ? 'flex' : 'none', flexDirection: 'column', alignSelf: 'stretch' }, rows), 'list');
    list.className = 'tl-scroll';
    const nothing = div({ display: none ? 'block' : 'none', padding: '10px 14px', alignSelf: 'stretch' }, T('No matches', { size: 13, style: m.secondary }));
    const divider = div({ display: showList || none ? 'block' : 'none', height: 1, alignSelf: 'stretch', background: sys('separator') });
    // (The prompt is drawn here, not by the field: WebKit dims a placeholder whatever colour it's given.)
    const input = div({ flex: '1 1 0', minWidth: 0, position: 'relative', height: P.lineHeight(15) },
      T(Math.min(600, S.w - 24) < 430 && !demo ? 'Search the history' : 'Search the history of the universe', { size: 15, color: m.placeholder, nowrap: true, style: { position: 'absolute', left: 0, top: 0, pointerEvents: 'none', display: S.query === '' ? 'block' : 'none' } }),
      demo ? el('div', { style: Object.assign(P.font(15), { position: 'absolute', left: 0, top: 0, color: m.typed, whiteSpace: 'pre', lineHeight: P.lineHeight(15) + 'px' }) }, S.query) : el('input', { class: 'tl-field', type: 'text', 'aria-label': 'Search the history of the universe', 'data-act': 'field', spellcheck: 'false', autocomplete: 'off', autocorrect: 'off', autocapitalize: 'off',
        style: Object.assign(P.font(15), { position: 'absolute', left: 0, top: 0, width: '100%', color: m.typed, caretColor: accent(), height: P.lineHeight(15) }) }));
    const empty = S.query.replace(/^ +| +$/g, '') === '';
    const onResult = S.selectedHit !== null && S.hits.length > 0;
    const field = H({ spacing: 8, style: { padding: '10px 14px', alignSelf: 'stretch' } },
      act(Sym('magnifyingglass', { size: 13, style: Object.assign({ backgroundColor: m.secondary.color }, m.secondary) }), 'search-move'),
      input,
      slot({ position: 'static', display: S.query !== '' ? 'block' : 'none' }, act(Sym('xmark.circle.fill', { size: 13, style: Object.assign({ backgroundColor: m.secondary.color }, m.secondary) }), 'clear')),
      askButton(empty || onResult, m));
    const panelW = Math.min(600, S.w - 24);   // (the app's is 600; a phone is narrower)
    // (Positioned, so they're drawn over the material behind them: a browser otherwise paints a row's highlight under it.)
    for (const n of [list, nothing, divider, field]) n.style.position = 'relative';
    const panel = act(V({ spacing: 0, style: { position: 'absolute', left: (S.w - panelW) / 2 + S.searchOffset[0] + S.searchDrag[0], bottom: HUD + 16 - (S.searchOffset[1] + S.searchDrag[1]), width: panelW,
      pointerEvents: 'auto', color: m.primary, '--tl-placeholder': m.placeholder } },
      // (Over the landing page's words the material alone is too thin to read on.)
      // (Always there, shown or not: were it to come and go, the field after it would be made anew and lose the keyboard.)
      abs({ inset: 0, borderRadius: 12, background: 'rgba(20, 20, 24, 0.96)', pointerEvents: 'none', display: solid ? 'block' : 'none' }), material(12), list, nothing, divider, field), 'search-move');
    panel.className = 'v tl-grab';
    panel.title = 'Drag to move · double-click to put back';
    if (demo) {
      // The demonstration: nothing in it answers, and a caret stands after what has been "typed".
      panel.style.pointerEvents = 'none';
      input.appendChild(div({ position: 'absolute', left: P.textWidth(S.query, 15) + 1, top: 1, width: 1.5, height: P.lineHeight(15) - 2, background: accent(), borderRadius: 1 }));
    }
    return panel;
  };

  /// A toolbar's button (ToolbarButton); `name` is what it would do in the app.
  const toolButton = (title, symbol, shortcut, name, enabled = true) => {
    const node = act(H({ spacing: 5, style: Object.assign(P.font(12, 'medium'), { padding: '0 9px', height: 26, borderRadius: 6, flex: 'none' }) },
      Sym(symbol, { size: 12, weight: 'medium' }), T(title, { size: 12, weight: 'medium', nowrap: true }),
      el('div', { class: 't tl-short', style: Object.assign(P.font(11, 'regular', 'monospaced'), { color: sys('secondary'), whiteSpace: 'pre', position: 'relative', top: -0.5 }) }, shortcut)), name);
    node.className = 'h tl-tool' + (enabled ? '' : ' tl-off');
    node.title = `${title} (${shortcut})`;
    return node;
  };
  const toolWidth = (title, symbol, shortcut) => 18 + P.symSize(symbol, 12, 'medium')[0] + 5 + P.textWidth(title, 12, 'medium') + 5 + P.textWidth(shortcut, 11, 'regular', 'monospaced');
  const toolClose = (name, help) => { const n = act(div({ width: 26, height: 26, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none' }, Sym('xmark', { size: 11, weight: 'semibold' })), name); n.title = help; return n; };
  const capsule = (style, ...kids) => act(H({ spacing: 6, style: Object.assign({ padding: 5, borderRadius: 9, background: P.white(0.13), color: white(0.85), pointerEvents: 'auto' }, border(white(0.12)), style) }, ...kids), 'none');
  const summary = (text) => T(text, { size: 12, color: white(0.55), digits: true, nowrap: true, style: { padding: '0 6px' } });
  const summaryWidth = (text) => 12 + P.textWidth(text, 12, 'regular', 'default', { digits: true });

  /// SelectionOverlay: the rubber band, a dimmed surround and its toolbar.
  const selectionOverlay = (S) => {
    const sel = S.selection;
    if (!sel) return null;
    const r = { x: sel[0] * S.w, y: sel[1] * S.h, w: sel[2] * S.w, h: sel[3] * S.h };
    const gap = 8, bottomChrome = S.chromeCollapsed ? 44 : BOTTOM_CHROME;
    const text = S.clip ? clipSummary(S.clip) : null;
    const widths = S.clip ? [summaryWidth(text), toolWidth('Save Video', 'square.and.arrow.down', '⌘S'), toolWidth('Copy Video', 'film', '⌘C'), 26]
      : [toolWidth('Copy Image', 'photo', '⌘C'), toolWidth('Copy Text', 'text.viewfinder', '⇧⌘C'), toolWidth('Bookmark', 'bookmark', '⌘B'), 26];
    const tw = 10 + widths.reduce((a, b) => a + b, 0) + 6 * (widths.length - 1), th = 36;
    const right = /Right$/.test(S.selectionCorner), bottom = /^bottom/.test(S.selectionCorner);
    let tx = right ? r.x + r.w - tw : r.x, ty;
    if (bottom) { ty = r.y + r.h + gap; if (ty + th > S.h - bottomChrome) ty = r.y + r.h - th - gap; }
    else { ty = r.y - th - gap; if (ty < gap) ty = r.y + gap; }
    tx = Math.min(Math.max(tx, gap), S.w - tw - gap);
    ty = Math.min(Math.max(ty, gap), S.h - th - gap);
    return [
      abs({ left: r.x, top: r.y, width: r.w, height: r.h, boxShadow: '0 0 0 20000px rgba(0,0,0,0.35)', pointerEvents: 'none' }),
      P.Canvas(Math.max(1, r.w), Math.max(1, r.h), (ctx, w, h) => {
        ctx.strokeStyle = '#fff'; ctx.lineWidth = 1.5; ctx.setLineDash([6, 4]);
        ctx.strokeRect(0.75, 0.75, Math.max(0, w - 1.5), Math.max(0, h - 1.5));
      }, { position: 'absolute', left: r.x, top: r.y, pointerEvents: 'none' }),
      capsule({ position: 'absolute', left: tx, top: ty },
        S.clip ? [summary(text), toolButton('Save Video', 'square.and.arrow.down', '⌘S', 'save-video'), toolButton('Copy Video', 'film', '⌘C', 'copy-video')]
          : [toolButton('Copy Image', 'photo', '⌘C', 'copy-image'), toolButton('Copy Text', 'text.viewfinder', '⇧⌘C', 'copy-text'), toolButton('Bookmark', 'bookmark', '⌘B', 'bookmark', false)],
        toolClose('sel-close', 'Clear selection (Esc)')),
    ];
  };
  /// ClipToolbar: the picked range's actions, centred on the screen (no region selected: the whole screen).
  const clipToolbar = (S) => {
    if (!S.clip || S.selection) return null;
    return abs({ inset: 0, display: 'flex', alignItems: 'center', justifyContent: 'center', pointerEvents: 'none' },
      capsule({}, summary(clipSummary(S.clip)), toolButton('Save Video', 'square.and.arrow.down', '⌘S', 'save-video'), toolButton('Copy Video', 'film', '⌘C', 'copy-video'),
        toolClose('clip-close', 'Clear the time range (Esc)')));
  };

  /// MatchHighlight: a yellow box with a bright pulse running round its outline (a lap every 4 s).
  const matchHighlight = (rect, S, now) => {
    const pad = 10;
    const w = rect[2] * S.w + 6, h = rect[3] * S.h + 4;
    const position = ((now / 1000 - 978307200) / 4) % 1;
    return P.Canvas(w + pad * 2, h + pad * 2, (ctx) => {
      ctx.translate(pad, pad);
      const round = (inset, r) => { ctx.beginPath(); ctx.roundRect(inset, inset, Math.max(0, w - inset * 2), Math.max(0, h - inset * 2), Math.max(0, Math.min(r, (w - inset * 2) / 2, (h - inset * 2) / 2))); };
      ctx.save();
      ctx.shadowColor = 'rgba(255,255,0,0.6)'; ctx.shadowBlur = 12;
      ctx.fillStyle = 'rgba(255,255,0,0.3)'; round(0, 3); ctx.fill();
      ctx.strokeStyle = 'rgba(255,255,0,0.7)'; ctx.lineWidth = 2; round(1, 2); ctx.stroke();
      ctx.restore();
      // The pulse: near-white at the head, easing into the outline's colour toward the tail.
      const iw = w - 2.5, ih = h - 2.5, r = Math.max(0, Math.min(1.75, iw / 2, ih / 2));
      const sides = [iw - 2 * r, ih - 2 * r], arc = (Math.PI / 2) * r, length = 2 * (sides[0] + sides[1]) + 4 * arc;
      /// The point `f` of the way round the inset outline (clockwise from the top edge's left end).
      const point = (f) => {
        let d = (f - Math.floor(f)) * length;
        const corner = (cx, cy, a0) => { const a = a0 + (d / Math.max(arc, 1e-9)) * (Math.PI / 2); return [cx + r * Math.cos(a), cy + r * Math.sin(a)]; };
        if (d <= sides[0]) return [1.25 + r + d, 1.25]; d -= sides[0];
        if (d <= arc) return corner(1.25 + iw - r, 1.25 + r, -Math.PI / 2); d -= arc;
        if (d <= sides[1]) return [1.25 + iw, 1.25 + r + d]; d -= sides[1];
        if (d <= arc) return corner(1.25 + iw - r, 1.25 + ih - r, 0); d -= arc;
        if (d <= sides[0]) return [1.25 + iw - r - d, 1.25 + ih]; d -= sides[0];
        if (d <= arc) return corner(1.25 + r, 1.25 + ih - r, Math.PI / 2); d -= arc;
        if (d <= sides[1]) return [1.25, 1.25 + ih - r - d]; d -= sides[1];
        return corner(1.25 + r, 1.25 + r, Math.PI);
      };
      ctx.lineWidth = 3; ctx.lineCap = 'butt';
      for (let i = 0; i < 18; i++) {
        const fade = 1 - i / 18, k = 0.6 * fade * fade;
        const from = position - (i + 1) * 0.011, len = 0.011 * 1.05;
        ctx.strokeStyle = P.rgb(1, 1, 0.35 + 0.65 * k, 0.25 + 0.75 * fade);
        ctx.beginPath();
        for (let s = 0; s <= 6; s++) { const [px, py] = point(from + (len * s) / 6); if (s === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py); }
        ctx.stroke();
      }
    }, { position: 'absolute', left: rect[0] * S.w - 3 - pad, top: rect[1] * S.h - 2 - pad, pointerEvents: 'none' });
  };

  /// ClickHint: "esc to exit · Drag to select a region", just below the pointer for a moment after a click.
  const clickHint = (S, now) => {
    const c = S.clickHint;
    if (!c || now >= c.until + 350) return null;
    const fadeIn = Math.min(1, (now - c.at) / 200), fadeOut = Math.min(1, Math.max(0, (now - c.until) / 350));
    const opacity = now < c.until ? 1 - (1 - fadeIn) * (1 - fadeIn) : 1 - fadeOut * fadeOut;
    const x = Math.min(Math.max(c.x, 330 / 2 + 12), S.w - 330 / 2 - 12), y = Math.min(Math.max(c.y + 38, 40), S.h - 40);
    const dim = white(0.55);
    const key = div(Object.assign({ padding: '3px 7px', borderRadius: 5, background: white(0.12) }, border(white(0.2))), T('esc', { size: 12, weight: 'medium', nowrap: true }));
    const node = H({ spacing: 10, style: Object.assign({ position: 'absolute', left: x, top: y, transform: 'translate(-50%, -50%)', padding: '10px 16px', borderRadius: 20, color: white(0.85), opacity,
      pointerEvents: 'none' }, { boxShadow: `inset 0 0 0 1px ${white(0.12)}, 0 4px 24px rgba(0,0,0,0.35)` }) },
      key, T('to exit', { size: 13, color: dim, nowrap: true }), T('·', { size: 13, color: white(0.25), nowrap: true }),
      Sym('rectangle.dashed', { size: 13, color: dim }), T('Drag to select a region', { size: 13, color: dim, nowrap: true }));
    node.className = 'h tl-mat tl-hint';
    return node;
  };

  /// What's left of the search bar and timeline while a selection needs the space: click to restore.
  const chromeNub = (S) => {
    const node = act(div({ position: 'absolute', left: '50%', bottom: 10, transform: 'translateX(-50%)', height: 24, padding: '0 12px', borderRadius: 12, display: 'flex', alignItems: 'center',
      pointerEvents: 'auto' }, Sym('chevron.up', { size: 10, weight: 'bold' })), 'nub');
    node.style.boxShadow = `inset 0 0 0 1px ${white(0.15)}`;
    node.className = 'tl-nub';
    node.title = 'Show search and timeline';
    return node;
  };

  /// Everything over the desktop (PlaybackView's content, in the history), as a function of the state.
  /// The children are always the same seven layers, so morphing keeps each one's nodes (the field above all).
  const shell = (S, now, wall) => {
    const card = P.CP.cardOpacity(S.p);
    const full = { position: 'absolute', left: 0, top: 0, width: S.w, height: S.h };
    return div(Object.assign({ overflow: 'hidden', '--tl-accent': accent(), '--tl-accent-40': accent(0.4), '--tl-accent-55': accent(0.55), color: sys('primary') }, full),
      // PrologueSelectionLayer: clicks and drags on the desktop, the matches, the selection, the picked range.
      act(div(full,
        slot({ pointerEvents: 'none' }, S.highlights.map((r) => matchHighlight(r, S, wall))),
        slot({}, selectionOverlay(S)),
        slot({ width: S.w, height: S.h, pointerEvents: 'none' }, clipToolbar(S))), 'desk'),
      // The welcome card, where the recordings begin.
      div(Object.assign({ display: 'flex', alignItems: 'center', justifyContent: 'center', pointerEvents: 'none' }, full),
        card > 0 && div({ transform: `translateY(-40px) scale(${0.96 + 0.04 * card})`, opacity: card, pointerEvents: 'auto' }, welcomeCard())),
      // PlaybackEdgeGlow: a dark vignette round the edges.
      abs({ inset: -22, border: '44px solid #000', filter: 'blur(20px)', opacity: 0.55, pointerEvents: 'none' }),
      div(Object.assign({ pointerEvents: 'none' }, full), clickHint(S, now)),
      // The landing page, over the desktop (and under the search bar and the timeline) until it's scrolled away.
      // (A stacking order of its own: what's given a z-index in it, the fanned reports, stays under them too.)
      div(Object.assign({ pointerEvents: 'none', overflow: 'hidden', isolation: 'isolate' }, full), landing(S)),
      div(Object.assign({ pointerEvents: 'none' }, full), !S.chromeCollapsed && !searchHidden() && searchPanel(S, false, S.land < landSizes().lastTop)),
      div(Object.assign({ pointerEvents: 'none' }, full), S.chromeCollapsed ? chromeNub(S) : timeline(S)),
      div(Object.assign({ pointerEvents: 'none' }, full), tasksColumn(S, wall)));
  };

  // ---- putting it on the page -------------------------------------------------------------------------------
  let root = null, sceneHost = null, sceneNode = null, shellNode = null;
  let drawnScene = null;          // "p|w|h" of the scene on the page
  let sceneStale = false;         // pictures have loaded since it was drawn
  let scheduled = false, started = false;
  let listAnchor = null;          // the results list has to scroll: 'bottom' (new results) or 'selected'
  let assetsAsked = 0, assetsWaited = 0;

  /// The desktop at a position (scenes.js), or a stand-in until that file is there.
  const buildScene = () => {
    if (typeof P.sceneView === 'function') {
      try { return P.sceneView(S.p, S.w, S.h); } catch (err) { console.warn('sceneView failed', err); }
    }
    const i = P.CP.locate(S.p).index;
    return div({ width: S.w, height: S.h, background: '#0b0b10', display: 'flex', alignItems: 'center', justifyContent: 'center' },
      T(P.CP.chapters[i].title, { size: 28, weight: 'bold', color: white(0.25) }));
  };

  /// Draws what the state says, now.
  const flush = () => {
    scheduled = false;
    if (!root) return;
    const key = `${S.p}|${S.w}|${S.h}`;
    if (key !== drawnScene || sceneStale) {
      drawnScene = key; sceneStale = false;
      const fresh = buildScene();
      sceneNode = sceneNode && sceneNode.isConnected ? P.morph(sceneNode, fresh) : (sceneHost.replaceChildren(fresh), fresh);
      // Pictures a canvas asked for arrive later: draw again once they're in.
      if (assetsAsked !== assetsWaited) {
        const asked = assetsAsked;
        assetsWaited = asked;
        P.assetsReady().then(() => { sceneStale = true; invalidate(); });
      }
    }
    // Embedded in the app: the desktop alone (the timeline, the search bar and the welcome card are the app's own).
    if (S.embedded) return;
    const fresh = shell(S, performance.now(), Date.now());
    shellNode = shellNode && shellNode.isConnected ? P.morph(shellNode, fresh) : (root.appendChild(fresh), fresh);
    // What morphing can't carry: the field's text and focus, and where the list is scrolled to.
    const field = shellNode.querySelector('input[data-act="field"]');
    if (field) {
      if (field.value !== S.query) field.value = S.query;
      if (S.focused && document.activeElement !== field) field.focus({ preventScroll: true });
    }
    // The landing page's scroller: put where S.land says when that was changed by anything but its own scrolling.
    const scroller = shellNode.querySelector('.ld-scroller');
    if (scroller && (!scroller._synced || Math.abs(S.land - landScrolled) > 0.01)) { scroller._synced = true; landScrolled = S.land; scroller.scrollTop = S.land; }
    const list = shellNode.querySelector('[data-act="list"]');
    if (list && listAnchor) {
      if (listAnchor === 'bottom') list.scrollTop = list.scrollHeight;
      else if (S.selectedHit !== null) {
        const row = list.querySelector(`[data-act="hit"][data-i="${S.selectedHit}"]`);
        if (row) list.scrollTop = row.offsetTop - list.offsetTop - (list.clientHeight - row.offsetHeight) / 2;
      }
      listAnchor = null;
    }
    // The matches' pulse and the click hint move with the clock.
    const t = performance.now();
    if (S.clickHint && t >= S.clickHint.until + 350) S.clickHint = null;
    if (S.highlights.length || S.clickHint) invalidate();
  };
  const invalidate = () => {
    if (scheduled || !started) return;
    scheduled = true;
    let done = false;
    const run = () => { if (done) return; done = true; if (scheduled) flush(); };
    requestAnimationFrame(run);
    setTimeout(run, 60);   // (a page that isn't on screen gets no animation frames)
  };

  // ---- events ------------------------------------------------------------------------------------------------
  let drag = null;   // what the pointer is doing since it went down: {kind, id (the pointer's), …}
  // The fingers on the screen. A drag is one finger's, from when it goes down to when it lifts: what any other does
  // meanwhile isn't part of it, and a second finger down ends it with nothing done (two fingers are a pinch, which
  // here does nothing, not a drag). Taken together as one drag, it leapt from finger to finger at every move, at
  // what looked like a great speed: letting go then threw the timeline to its start or its end.
  const fingers = new Set();
  const dropDrag = () => { drag = null; S.searchDrag = [0, 0]; invalidate(); };
  const actOf = (target) => { const e = target && target.closest ? target.closest('[data-act]') : null; return e ? [e.getAttribute('data-act'), e] : [null, null]; };
  const barX = (e) => { const bar = shellNode.querySelector('[data-act="bar"]'); return bar ? e.clientX - bar.getBoundingClientRect().left : 0; };

  const pointerDown = (e) => {
    if (e.button !== 0) return;
    if (e.pointerType === 'touch') {
      // (The first finger down is the only one: whatever was thought to be down before it has gone, heard of or not.)
      if (e.isPrimary) fingers.clear();
      fingers.add(e.pointerId);
      if (fingers.size > 1) { stopGlide(); if (drag) dropDrag(); return; }
    }
    const [name, node] = actOf(e.target);
    // (Clicking anywhere but the field leaves the keyboard where it is, as in the app.)
    if (e.target.closest && e.target.closest('a[href]')) return;
    stopGlide();
    if (name === 'land') return;   // (the landing page scrolls by itself)
    if (e.pointerType === 'touch' && (name === 'desk' || name === null)) {
      const local = root.getBoundingClientRect();
      drag = { kind: 'touch', id: e.pointerId, name, x: e.clientX, y: e.clientY, start: [e.clientX - local.left, e.clientY - local.top], moved: false, v: 0, t: e.timeStamp };
      return;
    }
    if (name !== 'field') e.preventDefault(); else S.focused = true;
    const local = root.getBoundingClientRect();
    const at = [e.clientX - local.left, e.clientY - local.top];
    if (name === 'bar' || name === 'band') {
      // PrologueTimeline's DragGesture(minimumDistance: 0): pans, or (shift held when it began) picks a range.
      const w = Math.max(1, S.w);
      drag = { kind: 'bar', p0: axis(), startX: barX(e), startClient: e.clientX, panned: false, picking: e.shiftKey, w, band: name === 'band' };
      barChanged(e);
    } else if (name === 'desk') {
      drag = { kind: 'desk', start: at, moved: false };
    } else if (name === 'search-move') {
      drag = { kind: 'search', start: [e.clientX, e.clientY], moved: false };
    } else if (name) {
      drag = { kind: 'press', name, node };
    }
    if (drag) drag.id = e.pointerId;
  };
  const barChanged = (e) => {
    const d = drag, w = d.w, x = barX(e), dx = e.clientX - d.startClient, p = S.p, span = S.span, CP = P.CP;
    if (d.picking) {
      // Shift-drag: the range dragged over. Shift-click: from the playhead to the click.
      const where = (x) => Math.min(CP.end, Math.max(0, axis() - span / 2 + (Math.min(Math.max(0, x), w) / w) * span));
      const end = where(x), start = Math.abs(dx) < 3 ? p : where(d.startX);
      S.clip = Math.abs(start - end) < 0.05 ? null : [Math.min(start, end), Math.max(start, end)];
      invalidate();
      return;
    }
    if (!(d.panned || Math.abs(dx) >= 3)) return;
    d.panned = true;
    goAxis(d.p0 - (dx / w) * span);
  };
  const pointerMove = (e) => {
    // onContinuousHover on the bar.
    if (shellNode) {
      const bar = shellNode.querySelector('[data-act="bar"]');
      const over = bar && e.target && bar.contains(e.target);
      const hx = over ? barX(e) : null;
      if (hx !== S.hoverX) { S.hoverX = hx; invalidate(); }
    }
    if (!drag || e.pointerId !== drag.id) return;
    if (drag.kind === 'touch') {
      const d = drag, dx = e.clientX - d.x, dy = e.clientY - d.y;
      if (!d.moved && Math.hypot(e.clientX - d.x, e.clientY - d.y) < 6) return;
      d.moved = true;
      // Up the screen, or to the left, goes on; whichever way the finger is mostly going.
      const delta = Math.abs(dy) >= Math.abs(dx) ? dy : dx, dt = Math.max(1, e.timeStamp - d.t);
      d.v = 0.6 * d.v + 0.4 * (delta / dt);
      d.x = e.clientX; d.y = e.clientY; d.t = e.timeStamp;
      scroll(delta, true);
      return;
    }
    if (drag.kind === 'bar') barChanged(e);
    else if (drag.kind === 'desk') {
      const local = root.getBoundingClientRect();
      const at = [e.clientX - local.left, e.clientY - local.top];
      if (!drag.moved && Math.hypot(at[0] - drag.start[0], at[1] - drag.start[1]) < 4) return;
      drag.moved = true;
      const norm = (pt) => [P.clamp(pt[0] / Math.max(1, S.w), 0, 1), P.clamp(pt[1] / Math.max(1, S.h), 0, 1)];
      dragSelection(norm(drag.start), norm(at));
    } else if (drag.kind === 'search') {
      const t = [e.clientX - drag.start[0], e.clientY - drag.start[1]];
      if (!drag.moved && Math.hypot(t[0], t[1]) < 2) return;
      drag.moved = true;
      S.searchDrag = t;
      invalidate();
    }
  };
  // After a finger lets go, the scroll carries on and slows (a touch screen's momentum: a trackpad brings its own).
  let glide = null;
  const stopGlide = () => { if (glide) { cancelAnimationFrame(glide); glide = null; } };
  const startGlide = (v) => {
    let last = performance.now();
    const step = (now) => {
      const dt = Math.min(50, now - last);
      last = now;
      scroll(v * dt, true);
      v *= Math.pow(0.996, dt);
      glide = Math.abs(v) > 0.03 ? requestAnimationFrame(step) : null;
    };
    glide = requestAnimationFrame(step);
  };
  const pointerUp = (e) => {
    fingers.delete(e.pointerId);
    const d = drag;
    if (!d || e.pointerId !== d.id) return;
    drag = null;
    if (d.kind === 'touch') {
      if (!d.moved) { if (d.name === 'desk') clickedScreen(d.start[0], d.start[1]); }
      else if (e.timeStamp - d.t < 80 && Math.abs(d.v) > 0.15) startGlide(d.v);
      return;
    }
    if (d.kind === 'bar') {
      if (!d.picking && !d.panned && !d.band) goAxis(axis() - S.span / 2 + (barX(e) / d.w) * S.span);
    } else if (d.kind === 'desk') {
      if (d.moved) endDragSelection(); else clickedScreen(d.start[0], d.start[1]);
    } else if (d.kind === 'search') {
      if (d.moved) {
        // Kept on screen.
        const x = S.searchOffset[0] + S.searchDrag[0], y = S.searchOffset[1] + S.searchDrag[1];
        const maxX = Math.max(0, S.w / 2 - 320);
        S.searchOffset = [Math.min(Math.max(x, -maxX), maxX), Math.min(Math.max(y, -(S.h - 260)), 120)];
      }
      S.searchDrag = [0, 0];
      invalidate();
    } else if (d.kind === 'press') {
      const [name, node] = actOf(e.target);
      if (name !== d.name) return;
      if (name === 'hit') selectHit(+node.getAttribute('data-i'));
      else if (name === 'clear') setQuery('');
      else if (name === 'sel-close') setSelection(null);
      else if (name === 'clip-close') clearClip();
      else if (name === 'nub') setChromeCollapsed(false);
      else if (name === 'ask') { if (!askAgent()) focusSearch(); }
      else if (name === 'task-close') removeTask(+node.getAttribute('data-i'));
      else if (name === 'task-toggle') toggleTask(+node.getAttribute('data-i'));
      else if (name === 'task-moment') setPrologue(+node.getAttribute('data-p'));
      // (INERT: the rest need the app.)
    }
  };
  const doubleClick = (e) => {
    const [name] = actOf(e.target);
    if (name === 'search-move' && (S.searchOffset[0] || S.searchOffset[1])) { S.searchOffset = [0, 0]; invalidate(); }
  };

  /// A wheel event as the app's (delta, precise): NSEvent's scrollingDelta is the other way up from the DOM's,
  /// and a mouse wheel's notches count as lines there.
  const wheelDelta = (e) => {
    const lines = e.deltaMode === 1;
    const notched = !lines && e.deltaMode === 0 && e.wheelDeltaY !== undefined && ((e.wheelDeltaY !== 0 && e.wheelDeltaY % 120 === 0 && e.wheelDeltaX === 0) || (e.wheelDeltaX !== 0 && e.wheelDeltaX % 120 === 0 && e.wheelDeltaY === 0))
      && e.deltaY * -3 !== e.wheelDeltaY;
    const precise = !(lines || notched || e.deltaMode === 2);
    let dy, dx;
    if (precise) { dy = -e.deltaY; dx = -e.deltaX; }
    else if (lines) { dy = -e.deltaY; dx = -e.deltaX; }
    else if (notched) { dy = e.wheelDeltaY / 120; dx = e.wheelDeltaX / 120; }
    else { dy = -e.deltaY / 100; dx = -e.deltaX / 100; }
    // (A mouse held with shift scrolls sideways; so does the app's.)
    // On the web, scrolling down the page goes on (through the landing page, then forward in time): the other
    // way up from the app, where scrolling down goes back.
    return { delta: axisLock.delta(-dy, precise ? dx : -dx, precise, false, e.timeStamp / 1000), precise };
  };
  const wheel = (e) => {
    // Over the landing page: the browser scrolls it.
    if (!e.ctrlKey && e.target && e.target.closest && e.target.closest('.ld-scroller')) return;
    e.preventDefault();
    // A pinch (ctrl + wheel in a browser): the history's timeline keeps one zoom, as in the app.
    if (e.ctrlKey) return;
    // Over the results, when there are more than fit: the scroll is theirs.
    const list = e.target && e.target.closest ? e.target.closest('[data-act="list"]') : null;
    if (list && list.scrollHeight > list.clientHeight + 1) { list.scrollTop += e.deltaY; return; }
    const { delta, precise } = wheelDelta(e);
    scroll(delta, precise);
  };

  const keyDown = (e) => {
    const inField = e.target && e.target.getAttribute && e.target.getAttribute('data-act') === 'field';
    const cmd = e.metaKey || e.ctrlKey, key = e.key;
    const lower = typeof key === 'string' ? key.toLowerCase() : '';
    if (S.land < landHeight() && !cmd && !inField) {
      if (key === '/') { e.preventDefault(); focusSearch(); return; }
      const step = { ArrowDown: 80, ArrowUp: -80, PageDown: S.h * 0.9, PageUp: -S.h * 0.9, ' ': (e.shiftKey ? -1 : 1) * S.h * 0.9, End: Infinity, Home: -Infinity }[key];
      if (step !== undefined) { e.preventDefault(); setLand(S.land + step); return; }
      return;
    }
    if (key === 'Escape') { e.preventDefault(); escape(); return; }
    if (cmd && lower === 'f') { e.preventDefault(); focusSearch(); return; }
    // ⌘B bookmarks a selection (not in the history); ⌘S / ⌘C save or copy a picked range or a selection: the app's.
    if (cmd && !e.shiftKey && (lower === 's' || lower === 'c') && S.clip) { e.preventDefault(); return; }
    if (cmd && lower === 'b' && S.selection) { e.preventDefault(); return; }
    if (cmd && lower === 'c' && S.selection) { e.preventDefault(); return; }
    if (cmd && lower === 'k') return;
    if (key === 'Enter') { e.preventDefault(); if (inField) submitSearchOrAsk(); else submitSearch(); return; }
    // ↑/↓ are for moving through search results only (from the field), never through time.
    if (key === 'ArrowUp') { e.preventDefault(); if (inField) nextHit(); return; }
    if (key === 'ArrowDown') { e.preventDefault(); if (inField) nextHit(true); return; }
    if (key === 'ArrowLeft' || key === 'ArrowRight') { if (!inField) e.preventDefault(); return; }
    if (!inField && key === '/') { e.preventDefault(); focusSearch(); }
  };
  const input = (e) => { if (e.target && e.target.getAttribute('data-act') === 'field') setQuery(e.target.value); };
  const focusChange = () => {
    const field = shellNode && shellNode.querySelector('input[data-act="field"]');
    S.focused = !!field && document.activeElement === field;
  };
  const resize = () => {
    const r = root.getBoundingClientRect();
    const w = r.width || window.innerWidth, h = r.height || window.innerHeight;
    if (w === S.w && h === S.h) return;
    const past = S.land >= landHeight();
    S.w = w; S.h = h;
    S.land = past ? landHeight() : Math.min(S.land, landHeight() - 1);
    refreshHighlights();
    invalidate();
  };

  /// Takes over the page: draws the history at `position` (the welcome card where the recordings begin, if
  /// none is given: where the app opens it after setup) with `query` searched, and resolves once it's all up.
  const start = async (rootNode, opts = {}) => {
    root = rootNode;
    if (!document.getElementById('tl-style')) document.head.appendChild(el('style', { id: 'tl-style' }, css));
    // (To know when a canvas's pictures have been asked for: ui.js doesn't say.)
    if (!P.asset.__counted) {
      const asset = P.asset, seen = new Set();
      P.asset = (path) => { if (!seen.has(path)) { seen.add(path); assetsAsked++; } return asset(path); };
      P.asset.__counted = true;
    }
    root.style.background = '#000';
    root.style.touchAction = 'none';
    landLive.clear();
    if (window.matchMedia && window.matchMedia('(pointer: coarse)').matches) root.classList.add('tl-lite');
    root.replaceChildren();
    sceneHost = div({ position: 'absolute', left: 0, top: 0, right: 0, bottom: 0, overflow: 'hidden' });
    root.appendChild(sceneHost);
    sceneNode = null; shellNode = null; drawnScene = null;
    const r = root.getBoundingClientRect();
    S.w = r.width || window.innerWidth; S.h = r.height || window.innerHeight;
    const CP = P.CP, q = P.query;
    const given = !(opts.position === null || opts.position === undefined || !isFinite(opts.position));
    S.p = given ? Math.min(CP.end, Math.max(0, opts.position)) : 0;
    // Opened without a moment: the landing page, then the history from its beginning. (?land=<points> for a picture.)
    S.embedded = !!opts.embedded;
    S.noLanding = given || S.embedded;
    S.land = S.noLanding ? landHeight() : 0;
    if (!S.noLanding && q && q.get('land')) setLand(+q.get('land'));
    // A link to a part of the page (#history: "Before your first recording, there was everything else.").
    else if (!S.noLanding && landAt(location.hash) !== null) setLand(landAt(location.hash));
    // Reloaded part way down the landing page, or in the history after it: back where it was, at the same zoom.
    // (The landing page's scroller is a box of its own, not the page, so the browser doesn't put it back
    // itself.) Kept for this tab only, as a page's scroll is.
    else if (!S.noLanding) {
      const at = savedPlace();
      if (at) {
        if (at.span > 0) S.span = at.span;
        setLand(at.land);
        if (at.land >= landHeight() && at.p > S.p) setPrologue(at.p);
      }
    }
    // For pictures of a state (not part of the app): ?span= &hover=x &clip=a,b &select=x,y,w,h &corner= &click=x,y &pick=i
    const numbers = (name) => (q && q.get(name) ? q.get(name).split(',').map(Number) : null);
    if (numbers('span')) S.span = numbers('span')[0];
    if (numbers('hover')) S.hoverX = numbers('hover')[0];
    if (numbers('clip')) S.clip = numbers('clip');
    started = true;
    if (opts.query) setQuery(opts.query);
    if (numbers('pick')) selectHit(numbers('pick')[0]);
    if (numbers('select')) { const s = numbers('select'); dragSelection([s[0], s[1]], [s[0] + s[2], s[1] + s[3]]); if (q.get('corner')) S.selectionCorner = q.get('corner'); }
    if (numbers('click')) { clickedScreen(...numbers('click')); S.clickHint.at -= 1000; S.clickHint.until += 3600e3; }

    // (Embedded in the app, the app takes every event: only the window's size is followed.)
    if (S.embedded) window.addEventListener('resize', resize);
    else {
    root.addEventListener('pointerdown', pointerDown);
    window.addEventListener('pointermove', pointerMove);
    window.addEventListener('pointerup', pointerUp);
    window.addEventListener('pointercancel', (e) => { fingers.delete(e.pointerId); dropDrag(); });
    root.addEventListener('pointerleave', () => { if (S.hoverX !== null) { S.hoverX = null; invalidate(); } });
    root.addEventListener('dblclick', doubleClick);
    root.addEventListener('wheel', wheel, { passive: false });
    root.addEventListener('scroll', landScroll, true);   // (scrolling doesn't bubble: caught on the way down)
    if (!S.noLanding) window.addEventListener('pagehide', savePlace);
    for (const name of ['gesturestart', 'gesturechange', 'gestureend']) root.addEventListener(name, (e) => e.preventDefault());
    // (The landing page keeps the browser's menu: its text can be selected, and that's where Copy is.)
    root.addEventListener('contextmenu', (e) => { const name = actOf(e.target)[0]; if (name !== 'field' && name !== 'land') e.preventDefault(); });
    root.addEventListener('dragstart', (e) => e.preventDefault());
    window.addEventListener('keydown', keyDown);
    root.addEventListener('input', input);
    root.addEventListener('focusin', focusChange);
    root.addEventListener('focusout', focusChange);
    window.addEventListener('resize', resize);
    // (A link to a part of the page followed while it's open.)
    window.addEventListener('hashchange', () => { const y = landAt(location.hash); if (y !== null && !S.noLanding) setLand(y); });
    }

    flush();
    await P.assetsReady();
    sceneStale = true;
    flush();
    await P.assetsReady();
    if (highlightTimer) { clearTimeout(highlightTimer); highlightTimer = null; findHighlights(); }
    flush();
  };

  /// The page's shell.
  ///   start(root, {position, query}) → Promise     takes over `root`
  ///   position, setPosition(p)                      where the history is (axis units; setPrologue)
  ///   span, setSpan(units)                          axis units across the screen (the app keeps 200)
  ///   query, setQuery(text), hits, selectedHit      the search; hits are {frameIndex, app, snippet, prologue, when}
  ///   search(text)                                  CosmicPrologue.search
  ///   selectHit(i), nextHit(backwards), submitSearch(), submitSearchOrAsk(), escape()
  ///   scroll(delta, precise)                        PlaybackModel.scroll (positive goes back in time)
  ///   highlights, findHighlights()                  the yellow boxes: [x, y, w, h] normalized
  ///   state                                         the one object all of it lives in
  ///   flush()                                       draw now (instead of on the next frame)
  P.app = {
    start, state: S, flush, invalidate,
    /// Draws the desktop again (more of what draws it has loaded since).
    refresh: () => { sceneStale = true; invalidate(); },
    get position() { return S.p; },
    setPosition: setPrologue, setPrologue,
    get span() { return S.span; },
    setSpan: (units) => { if (units > 0) { S.span = units; invalidate(); } },
    get query() { return S.query; },
    setQuery,
    get hits() { return S.hits; },
    get selectedHit() { return S.selectedHit; },
    get highlights() { return S.highlights; },
    search, selectHit, nextHit, submitSearch, submitSearchOrAsk, escape, scroll, focusSearch,
    clickedScreen, dragSelection, endDragSelection, setSelection, clearClip, setChromeCollapsed,
    findHighlights, locateHighlights, clipSummary,
    queryTerms, isSearchable, searchTerms, MatchWords, textsOf, strings, snippet, axisLock, wheelDelta, inert: INERT,
    tune: (box, shift) => { GLYPH_BOX = box; GLYPH_SHIFT = shift; },
  };
})();
