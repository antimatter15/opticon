// Loads the scripts of the web history, in order, and resolves P.loaded when they have all run.
// One list, so every page (index.html, artifact.html) gets the same code. A file that doesn't exist yet
// is skipped with a note in the console.
(function () {
  const P = window.P;
  P.scripts = [
    'js/core.js',        // the model: chapters, time, text (CosmicPrologue.swift's first 450 lines, CosmicHistory.swift)
    'js/scenes.js',      // laying out a desktop at a moment, and drawing it (CosmicPrologue.swift: Scenes, SceneLayer, DesktopWindow…)
    'js/early.js',       // the early universe's scenes; the notes, monitor and chart panels (CosmicPrologue.swift)
    'js/diorama.js',     // the globe (CosmicDiorama.swift, WorldLand.swift, PaleoCoastlines.swift)
    'js/setup.js',       // the Setup Assistant (CosmicSetup.swift)
    'js/artifacts-a.js', // CosmicArtifacts.swift: PhotosApp … ClippyView
    'js/artifacts-b.js', // CosmicArtifacts.swift: LedgerApp … WalletApp
    'js/artifacts-c.js', // CosmicArtifacts.swift: FarmGame … EarthBirthView
    'js/artifacts-d.js', // windows written here first: Cinématok, the Mother of all Demos
    'js/parody-1.js',    // CosmicParodyApps.swift, CosmicParodyApps2.swift
    'js/parody-3.js',    // CosmicParodyApps3.swift
    'js/parody-4.js',    // CosmicParodyApps4.swift
    'js/windows.js',     // CosmicWindows.swift
    'js/timeline.js',    // the timeline, the search bar, the welcome card, and playing (PrologueTimeline, CosmicSearch.swift, PlaybackWindow.swift)
  ];

  // What the first screen needs (the landing page, the search bar and the timeline are all drawn by these);
  // the rest draw the history's own windows and are fetched once that's up.
  P.first = ['js/core.js', 'js/scenes.js', 'js/timeline.js'];

  const fresh = /^(localhost|127\.0\.0\.1|\[::1\])$/.test(location.hostname);
  /// Fetches the scripts together and runs them in the order given.
  const load = (list) => Promise.all(list.map((src) => new Promise((done) => {
    const s = document.createElement('script');
    // (Served from this machine, a browser would keep an old copy of a file being worked on: ask for it afresh.)
    s.src = P.base + src + (fresh ? '?t=' + Date.now() : '');
    s.async = false;   // (in order, though they download at once)
    s.onload = done;
    s.onerror = () => { console.warn('not there yet: ' + src); done(); };
    document.head.appendChild(s);
  })));

  /// P.critical: the first screen's scripts have run. P.loaded: all of them have (asking for it starts the rest;
  /// a page that wants everything before it draws just awaits it, as before).
  P.critical = load(P.first);
  let all = null;
  Object.defineProperty(P, 'loaded', { get: () => all || (all = P.critical.then(() => load(P.scripts.filter((src) => !P.first.includes(src)))).then(() => { P.everything = true; })) });
})();
