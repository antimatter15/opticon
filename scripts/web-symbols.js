// Run in the page (scripts/web-symbols.sh does, with build/webshot): draws the whole web history, every event at
// a spread of moments and at a desktop's and a phone's size, the landing page all the way down, and the search
// bar, selection, range and agent-task states, and returns every symbol file asked for ("sym/name@weight.svg").
(function () {
  const used = new Set(), asset = P.asset;
  P.asset = (path) => { if (/^sym\//.test(path)) used.add(path); return asset(path); };
  const CP = P.CP, S = P.app.state;
  const moments = []; for (let n = 0; n <= 50; n++) moments.push(Math.min(0.995, Math.max(0.005, n / 50)));
  for (const [w, h, every] of [[1440, 900, 1], [390, 844, 5], [1100, 800, 5]]) {
    P.data.chapters.forEach((chapter, c) => {
      const events = Math.max(1, chapter.events.length);
      for (let e = 0; e < events; e++) moments.forEach((lu, n) => { if (n % every === 0) P.sceneView(CP.position(c, e, lu), w, h); });
    });
    P.sceneView(CP.end, w, h); P.sceneView(CP.epoch, w, h);
  }
  // The shell: the landing page from top to bottom, then the history with everything the bar can show.
  const total = 12000;
  S.noLanding = false;
  for (let y = 0; y <= total; y += 40) { S.land = y; P.app.flush(); }
  P.app.setPosition(300);
  P.app.setQuery('stone'); P.app.selectHit(1); P.app.flush();
  P.app.setQuery('zzzzzz'); P.app.flush();
  P.app.setQuery('how did the asteroid end it'); P.app.submitSearchOrAsk(); P.app.flush();
  S.tasks.forEach((t) => { t.started -= 60000; }); P.app.flush();
  S.tasks.forEach((t) => { t.collapsed = true; }); P.app.flush();
  P.app.setQuery('');
  P.app.dragSelection([0.2, 0.2], [0.5, 0.5]); P.app.flush(); P.app.endDragSelection(); P.app.flush();
  S.clip = [280, 300]; P.app.flush();
  P.app.setSelection(null); P.app.flush();
  S.clip = null; P.app.setChromeCollapsed(true); P.app.flush(); P.app.setChromeCollapsed(false);
  P.app.clickedScreen(400, 300); P.app.flush();
  P.app.setPosition(CP.end); P.app.flush();
  return JSON.stringify([...used].sort());
})()
