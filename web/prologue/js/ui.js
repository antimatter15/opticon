// The shared layer every part of the web history is written against: SwiftUI-like building blocks
// (stacks, text, symbols, pictures, canvases), the desk's colours, and the registry of windows.
// Plain script (no modules), so the pages also open from file://. Everything hangs off window.P.
(function () {
  const P = (window.P = window.P || {});
  window.__errors = window.__errors || [];
  window.addEventListener('error', (e) => window.__errors.push(String(e.message) + ' @' + (e.filename || '').split('/').pop() + ':' + e.lineno));

  // ---- numbers
  P.clamp = (x, a, b) => Math.min(b, Math.max(a, x));
  /// Swift's smooth(x, a, b): 0 before a, 1 after b, a smoothstep between. (Checked against CosmicPrologue.swift.)
  P.smooth = (x, a, b) => {
    if (b <= a) return x >= b ? 1 : 0;
    const t = P.clamp((x - a) / (b - a), 0, 1);
    return t * t * (3 - 2 * t);
  };
  P.mix = (a, b, t) => a + (b - a) * t;

  // ---- appearance and colours
  const q = new URLSearchParams(location.search);
  P.query = q;
  P.dark = q.get('scheme') ? q.get('scheme') !== 'light' : !window.matchMedia || window.matchMedia('(prefers-color-scheme: dark)').matches;
  document.documentElement.dataset.scheme = P.dark ? 'dark' : 'light';
  const c255 = (x) => Math.round(P.clamp(x, 0, 1) * 255);
  /// Color(red:green:blue:) with components 0…1, and an opacity.
  P.rgb = (r, g, b, a = 1) => `rgba(${c255(r)},${c255(g)},${c255(b)},${+a.toFixed(4)})`;
  /// Color(white:), opacity.
  P.white = (w, a = 1) => P.rgb(w, w, w, a);
  P.arr = (c, a = 1) => P.rgb(c[0], c[1], c[2], (c[3] === undefined ? 1 : c[3]) * a);
  /// A SwiftUI/AppKit system colour for the current appearance: P.sys('blue'), P.sys('secondary'), P.sys('orange', 0.5).
  /// Names: red orange yellow green mint teal cyan blue indigo purple pink brown gray primary secondary tertiary quaternary
  /// (these resolve to SwiftUI's Color.red etc.), plus ns:<name> for the AppKit NSColor.system<Name> of the same name.
  P.sys = (name, a = 1) => {
    const table = P.data.systemColors[P.dark ? 'dark' : 'light'];
    let c;
    if (name.startsWith('ns:')) c = table[name.slice(3)];
    else c = table['swiftui' + name[0].toUpperCase() + name.slice(1)] || table[name];
    if (!c) throw new Error('no system colour ' + name);
    return P.arr(c, a);
  };
  /// Desk.swift.
  P.Desk = {
    gray: (w) => (P.dark ? P.white(w) : P.white(1 - w * 0.5)),
    text: (a = 1) => (P.dark ? P.white(1, a) : P.white(0.1, a)),
    get well() { return P.dark ? P.rgb(0, 0, 0, 0.5) : P.rgb(0, 0, 0, 0.06); },
    get green() { return P.dark ? P.sys('ns:green') : P.rgb(0.1, 0.55, 0.2); },
    get co2() { return P.dark ? P.rgb(1, 0.6, 0.4) : P.rgb(0.85, 0.38, 0.1); },
    get temperature() { return P.dark ? P.rgb(0.5, 0.8, 1) : P.rgb(0.1, 0.45, 0.8); },
    get cyan() { return P.dark ? P.rgb(0, 1, 1) : P.rgb(0, 0.5, 0.7); },
  };

  // ---- assets (pictures and symbol masks), so a page knows when everything it drew has loaded
  const pending = new Map();
  P.base = (document.currentScript && document.currentScript.src.replace(/js\/ui\.js.*$/, '')) || '';
  P.asset = (path) => {
    const url = P.base + path;
    if (!pending.has(url)) {
      pending.set(url, new Promise((done) => {
        const im = new Image();
        im.onload = () => done(im);
        im.onerror = () => { window.__errors.push('missing asset ' + path); done(null); };
        im.src = url;
      }));
    }
    return url;
  };
  /// Resolves once every asset asked for so far (and the fonts) has loaded.
  P.assetsReady = async () => {
    let n = -1;
    while (n !== pending.size) { n = pending.size; await Promise.all([...pending.values()]); }
    if (document.fonts && document.fonts.ready) await document.fonts.ready;
  };
  /// The loaded <img> for a picture (Resources/Prologue/<key>.jpg), or null until it has loaded: for canvases.
  /// A picture's file: Resources/Prologue/<key>.jpg, or <key> itself when it names its type ("cambreon-logo.png").
  P.imgPath = (key) => 'img/' + key + (/\.(png|jpg)$/.test(key) ? '' : '.jpg');
  P.picture = (key) => { const url = P.asset(P.imgPath(key)); let im = P._pics.get(url); if (!im) { im = null; pending.get(url).then((x) => P._pics.set(url, x)); } return im || null; };
  P._pics = new Map();

  // ---- elements
  const unitless = new Set(['opacity', 'zIndex', 'flex', 'flexGrow', 'flexShrink', 'fontWeight', 'lineHeight', 'order', 'aspectRatio', 'scale', 'zoom', 'webkitLineClamp', 'lineClamp', 'gridColumn', 'gridRow']);
  P.style = (node, style) => {
    for (const k in style) {
      let v = style[k];
      if (v === null || v === undefined || v === false) continue;
      if (typeof v === 'number' && !unitless.has(k)) v = v + 'px';
      if (k.startsWith('--')) node.style.setProperty(k, v); else node.style[k] = v;
    }
    return node;
  };
  const add = (node, kids) => {
    for (const k of kids) {
      if (k === null || k === undefined || k === false || k === true) continue;
      if (Array.isArray(k)) add(node, k);
      else node.appendChild(k instanceof Node ? k : document.createTextNode(String(k)));
    }
  };
  /// P.el('div', {style: {...}, class: 'x', title: '…'}, child, [children], 'text')
  P.el = (tag, props, ...kids) => {
    const node = document.createElement(tag);
    if (props) for (const k in props) {
      const v = props[k];
      if (v === null || v === undefined || v === false) continue;
      if (k === 'style') P.style(node, v);
      else if (k === 'class') node.className = v;
      else if (k === 'html') node.innerHTML = v;
      else if (k.startsWith('on')) node[k] = v;
      else node.setAttribute(k, v);
    }
    add(node, kids);
    return node;
  };
  P.div = (style, ...kids) => P.el('div', { style }, ...kids);

  // SwiftUI stacks as flexboxes. Children don't shrink unless they say so (a SwiftUI child takes its ideal
  // size first); text wraps where a width is set by its container.
  const hAlign = { leading: 'flex-start', center: 'center', trailing: 'flex-end' };
  const vAlign = { top: 'flex-start', center: 'center', bottom: 'flex-end', firstTextBaseline: 'baseline', lastTextBaseline: 'last baseline' };
  /// VStack(alignment:, spacing:). opts: {spacing = 8, align = 'center' | 'leading' | 'trailing', style}
  P.V = (opts, ...kids) => P.el('div', { class: 'v', style: Object.assign({ display: 'flex', flexDirection: 'column', alignItems: hAlign[(opts && opts.align) || 'center'], gap: opts && opts.spacing !== undefined ? opts.spacing : 8 }, opts && opts.style) }, ...kids);
  /// HStack(alignment:, spacing:). opts: {spacing = 8, align = 'center' | 'top' | 'bottom' | 'firstTextBaseline', style}
  P.H = (opts, ...kids) => P.el('div', { class: 'h', style: Object.assign({ display: 'flex', flexDirection: 'row', alignItems: vAlign[(opts && opts.align) || 'center'], gap: opts && opts.spacing !== undefined ? opts.spacing : 8 }, opts && opts.style) }, ...kids);
  /// ZStack(alignment:): children on top of each other, the stack as big as the biggest. opts: {align: 'center' | 'topLeading' | 'top' | 'bottomTrailing' | …, style}
  P.Z = (opts, ...kids) => {
    const a = (opts && opts.align) || 'center';
    const y = /^top/.test(a) ? 'start' : /^bottom/.test(a) ? 'end' : 'center';
    const x = /eading$/.test(a) ? 'start' : /railing$/.test(a) ? 'end' : 'center';
    const node = P.el('div', { class: 'z', style: Object.assign({ display: 'grid', alignItems: y, justifyItems: x }, opts && opts.style) }, ...kids);
    for (const k of node.children) if (!k.style.gridArea) k.style.gridArea = '1 / 1';
    return node;
  };
  /// Spacer(minLength:)
  P.Spacer = (min = 0) => P.el('div', { class: 'spacer', style: { flex: '1 1 0', minWidth: min, minHeight: min, alignSelf: 'stretch' } });

  const weights = { ultraLight: 100, ultralight: 100, thin: 200, light: 300, regular: 400, medium: 500, semibold: 600, bold: 700, heavy: 800, black: 900 };
  P.weight = (w) => (typeof w === 'number' ? w : weights[w || 'regular']);
  const families = {
    default: '-apple-system, system-ui, "SF Pro Text", "Helvetica Neue", sans-serif',
    serif: 'ui-serif, "New York", "Iowan Old Style", Georgia, serif',
    rounded: 'ui-rounded, "SF Pro Rounded", -apple-system, system-ui, sans-serif',
    monospaced: 'ui-monospace, "SF Mono", Menlo, monospace',
  };
  P.family = (design) => families[design || 'default'] || design;
  /// The height SwiftUI gives a line of text at a size (whole points; measured in the app: data/lineheights.js).
  P.lineHeight = (size = 13, design = 'default') => {
    const table = P.lineHeights[design === 'serif' ? 'serif' : 'default'];
    const i = Math.round((size - 4) * 2);
    return i >= 0 && i < table.length ? table[i] : Math.round(size * 1.19);
  };
  let measurer = null;
  /// How wide a single line of text is, in points (works before the text is on the page).
  P.textWidth = (text, size = 13, weight = 'regular', design = 'default', extra) => {
    if (!measurer) {
      measurer = document.createElement('span');
      measurer.style.cssText = 'position:absolute;left:-99999px;top:0;visibility:hidden;white-space:pre;';
      (document.body || document.documentElement).appendChild(measurer);
    }
    measurer.style.fontSize = size + 'px'; measurer.style.fontWeight = P.weight(weight); measurer.style.fontFamily = P.family(design);
    measurer.style.fontStyle = extra && extra.italic ? 'italic' : 'normal';
    measurer.style.letterSpacing = extra && extra.tracking ? extra.tracking + 'px' : 'normal';
    measurer.style.fontVariantNumeric = extra && extra.digits ? 'tabular-nums' : 'normal';
    measurer.textContent = text;
    return measurer.getBoundingClientRect().width;
  };
  /// .font(.system(size:weight:design:)) as a style object: P.font(13, 'semibold', 'rounded')
  P.font = (size = 13, weight = 'regular', design = 'default') => ({ fontSize: size, fontWeight: P.weight(weight), fontFamily: P.family(design), lineHeight: P.lineHeight(size, design) + 'px' });
  /// Text. opts: {size = 13, weight, design: 'serif' | 'rounded' | 'monospaced' | a CSS family, color, italic,
  /// digits: true (monospacedDigit), lineLimit, align: 'leading' | 'center' | 'trailing', tracking, lineSpacing,
  /// strike, underline, opacity, nowrap (fixedSize: never wraps), style,
  /// minScale + fitWidth: .minimumScaleFactor(minScale) for a single line that has `fitWidth` points to fit in}
  P.T = (text, o = {}) => {
    if (o.minScale && o.fitWidth) {
      const w = P.textWidth(String(text), o.size, o.weight, o.design);
      if (w > o.fitWidth) o = Object.assign({}, o, { size: Math.max((o.size || 13) * o.minScale, ((o.size || 13) * o.fitWidth) / w) });
    }
    const s = Object.assign({}, P.font(o.size, o.weight, o.design), { whiteSpace: o.nowrap ? 'pre' : 'pre-wrap', color: o.color, margin: 0, position: 'relative', top: -0.5 });
    if (o.italic) s.fontStyle = 'italic';
    if (o.digits) s.fontVariantNumeric = 'tabular-nums';
    if (o.align) s.textAlign = { leading: 'left', center: 'center', trailing: 'right' }[o.align];
    if (o.tracking) s.letterSpacing = o.tracking;
    if (o.lineSpacing) { s.lineHeight = P.lineHeight(o.size, o.design) + o.lineSpacing + 'px'; s.marginTop = -o.lineSpacing / 2; s.marginBottom = -o.lineSpacing / 2; }
    if (o.strike) s.textDecoration = 'line-through';
    if (o.underline) s.textDecoration = 'underline';
    if (o.opacity !== undefined) s.opacity = o.opacity;
    if (o.lineLimit === 1) Object.assign(s, { whiteSpace: 'pre', overflow: 'hidden', textOverflow: 'ellipsis', minWidth: 0, maxWidth: '100%' });
    else if (o.lineLimit) Object.assign(s, { display: '-webkit-box', webkitLineClamp: o.lineLimit, webkitBoxOrient: 'vertical', overflow: 'hidden' });
    return P.el('div', { class: 't', style: Object.assign(s, o.style) }, text);
  };

  /// Image(systemName:) at .font(.system(size:weight:)), in the current text colour unless given one.
  /// opts: {size = 13, weight = 'regular', color, style}. Its box is the symbol's own size at that point size, as in SwiftUI.
  P.Sym = (name, o = {}) => {
    const size = o.size === undefined ? 13 : o.size;
    const w = Object.keys(weights).find((k) => weights[k] === P.weight(o.weight) && k !== 'ultraLight') || 'regular';
    const m = (P.symbols[name] || {})[w];
    if (!m) { window.__errors.push('no symbol ' + name); return P.el('div', { style: { width: size, height: size, outline: '1px solid red' }, title: name }); }
    const url = P.asset(`sym/${name}@${w}.${m[2] || 'svg'}`);  // (a drawing, or a picture where symbols.js says so)
    return P.el('div', { class: 'sym', 'data-sym': name, style: Object.assign({
      width: (m[0] * size) / 100, height: (m[1] * size) / 100, flex: 'none', backgroundColor: o.color || 'currentColor',
      webkitMaskImage: `url("${url}")`, maskImage: `url("${url}")`, webkitMaskSize: '100% 100%', maskSize: '100% 100%', webkitMaskRepeat: 'no-repeat', maskRepeat: 'no-repeat',
    }, o.style) });
  };
  /// The size in points a symbol takes at a font size and weight: [width, height].
  P.symSize = (name, size = 13, weight = 'regular') => {
    const w = Object.keys(weights).find((k) => weights[k] === P.weight(weight) && k !== 'ultraLight') || 'regular';
    const m = (P.symbols[name] || {})[w] || [100, 100];
    return [(m[0] * size) / 100, (m[1] * size) / 100];
  };

  /// A picture from Resources/Prologue (key without ".jpg", or with ".png"). opts: {fit: 'fill' (aspect fill, the default) | 'fit' | 'stretch', position, style}.
  /// Give it a size through style (or let a flex/grid parent size it).
  P.Img = (key, o = {}) => P.el('div', { class: 'img', 'data-img': key, style: Object.assign({
    backgroundImage: `url("${P.asset(P.imgPath(key))}")`, backgroundRepeat: 'no-repeat', backgroundPosition: o.position || 'center',
    backgroundSize: o.fit === 'fit' ? 'contain' : o.fit === 'stretch' ? '100% 100%' : 'cover',
  }, o.style) });

  /// A SwiftUI Canvas: draw(ctx, width, height) in points, on a 2x backing store. It's redrawn whenever the view is.
  P.Canvas = (width, height, draw, style) => {
    const node = P.el('canvas', { width: Math.max(1, Math.round(width * 2)), height: Math.max(1, Math.round(height * 2)), style: Object.assign({ width, height, flex: 'none', display: 'block' }, style) });
    node._draw = draw; node._w = width; node._h = height;
    P.paint(node);
    return node;
  };
  P.paint = (canvas) => {
    const ctx = canvas.getContext('2d');
    ctx.setTransform(2, 0, 0, 2, 0, 0);
    ctx.clearRect(0, 0, canvas._w, canvas._h);
    canvas._draw(ctx, canvas._w, canvas._h);
  };

  /// What a child is, for P.morph to find it again among its siblings wherever it has got to: a window by its id
  /// (data-win), a picture by its name (data-img), anything else by a name it was given (data-key). null for one
  /// that's known only by its place.
  const keyOf = (n) => {
    if (n.nodeType !== Node.ELEMENT_NODE) return null;
    const k = n.getAttribute('data-key');
    if (k !== null) return 'key:' + k;
    const w = n.getAttribute('data-win');
    if (w !== null) return 'win:' + w;
    const i = n.getAttribute('data-img');
    return i !== null ? 'img:' + i : null;
  };
  /// Makes `live` (what's on the page) the same as `next` (freshly built) while keeping the nodes that
  /// match, so pictures don't flash and the page doesn't jump as time moves. Canvases are redrawn in place.
  ///
  /// Children are matched by what they are where they say (keyOf), and the rest by their order. So a window keeps
  /// its node while the ones before it come and go; matched by place alone it was made again in a neighbour's node
  /// each time one did, and a big picture in it (Safari draws one in a new place a moment late) blinked.
  /// In a parent marked data-stack the children's order on the page doesn't matter (each has a z-index that says
  /// what's in front): there no node is ever moved, as moving one makes Safari draw it afresh too.
  P.morph = (live, next) => {
    if (live.nodeType !== next.nodeType || live.nodeName !== next.nodeName) { live.replaceWith(next); return next; }
    if (live.nodeType === Node.TEXT_NODE) { if (live.data !== next.data) live.data = next.data; return live; }
    if (live.nodeType !== Node.ELEMENT_NODE) return live;
    const kept = live.getAttribute('data-keep');
    for (const a of [...live.attributes]) if (!next.hasAttribute(a.name)) live.removeAttribute(a.name);
    for (const a of next.attributes) if (live.getAttribute(a.name) !== a.value) live.setAttribute(a.name, a.value);
    for (const k of Object.keys(next)) if (k.startsWith('on') || k.startsWith('_')) live[k] = next[k];
    // data-keep: what's inside is the same as last time if its key is (its own attributes were just brought up to date:
    // it can still move or fade). The caller then needn't build the inside again, and it isn't looked at here.
    if (kept !== null && kept === next.getAttribute('data-keep')) return live;
    if (live.nodeName === 'CANVAS') { live._draw = next._draw; live._w = next._w; live._h = next._h; if (live._draw) P.paint(live); return live; }
    const a = [...live.childNodes], b = [...next.childNodes];
    const keys = b.map(keyOf);
    if (!keys.some((k) => k !== null)) {
      for (let i = 0; i < b.length; i++) {
        if (i < a.length) P.morph(a[i], b[i]); else live.appendChild(b[i]);
      }
      for (let i = b.length; i < a.length; i++) a[i].remove();
      return live;
    }
    // Which live child each new one is made from: the one that is the same thing, or else (in order) the next
    // that nothing claimed.
    const was = a.map(keyOf), taken = a.map(() => false), from = b.map(() => -1);
    for (let j = 0; j < b.length; j++) {
      if (keys[j] === null) continue;
      const i = a.findIndex((n, x) => !taken[x] && was[x] === keys[j] && n.nodeName === b[j].nodeName);
      if (i >= 0) { taken[i] = true; from[j] = i; }
    }
    for (let j = 0, i = 0; j < b.length; j++) {
      if (from[j] >= 0) continue;
      while (i < a.length && taken[i]) i++;
      if (i < a.length) { taken[i] = true; from[j] = i; }
    }
    const out = b.map((n, j) => (from[j] >= 0 ? P.morph(a[from[j]], n) : n));
    a.forEach((n, i) => { if (!taken[i]) n.remove(); });
    if (live.hasAttribute('data-stack')) { for (const n of out) if (n.parentNode !== live) live.appendChild(n); return live; }
    // In the new order, moving only what isn't already where it belongs.
    let at = live.firstChild;
    for (const n of out) { if (n === at) at = at.nextSibling; else live.insertBefore(n, at); }
    return live;
  };

  // ---- the windows of the history
  /// P.artifacts[caseName] = (artifact, t) => Node. `artifact` is the entry from P.data.artifacts (case, args,
  /// labels, app, title, size, searchText); `t` is how far through its event the history is (0…1; 1 afterwards).
  /// The node must fill the window's content area (artifact.size, below the title bar): use width/height 100%.
  P.artifacts = P.artifacts || {};
  /// Other views, by name, that a page or another file may ask for: P.views.setupAssistant = (chapter, event, lu) => Node, and so on.
  P.views = P.views || {};
  /// Helpers a file shares with the others (P.x.BrowserBar = …). Looked up when drawing, so the order files load in doesn't matter.
  P.x = P.x || {};
  P.artifactContent = (artifact, t) => {
    const make = P.artifacts[artifact.case];
    if (!make) return P.div({ width: '100%', height: '100%', background: '#402', color: '#f8c', font: '12px ui-monospace', padding: 8, boxSizing: 'border-box' }, 'TODO ' + artifact.case);
    const node = make(artifact, t);
    if (!node.style.width) node.style.width = '100%';
    if (!node.style.height) node.style.height = '100%';
    return node;
  };
  /// ArtifactView (CosmicArtifacts.swift): the window's content, cross-fading from what the same app showed before.
  P.continuousArtifact = (a) => a.case === 'xtinction' || a.case === 'primateGit';
  /// `size` ([width, height], optional) is the room the content actually has: on the desk that is the window
  /// less its 22-point title bar, so less than artifact.size. The views read their room from `a.size`, as a
  /// SwiftUI view reads the size it's offered, so they are handed a copy with that size.
  P.artifactView = (artifact, t, previous, size) => {
    if (size) {
      artifact = Object.assign({}, artifact, { size: [size[0], size[1]], fullSize: artifact.size });
      if (previous) previous = Object.assign({}, previous, { size: [size[0], size[1]], fullSize: previous.size });
    }
    const fade = !!previous && !P.continuousArtifact(artifact);
    const kids = [];
    // (Each is named for P.morph: what the app showed before is the node that was showing it, and what it shows now
    // stays in its own node when the one under it goes, instead of being made again in that one.)
    const named = (node, a) => { node.setAttribute('data-key', a.case + ' ' + JSON.stringify(a.args || [])); return node; };
    if (previous && fade && t < 0.2) kids.push(named(P.artifactContent(previous, 1), previous));
    const now = named(P.artifactContent(artifact, t), artifact);
    if (fade) now.style.opacity = P.smooth(t, 0.02, 0.15);
    kids.push(now);
    const z = P.Z({ style: { width: '100%', height: '100%', overflow: 'hidden' } }, ...kids);
    return z;
  };
})();
