// The model of the history: CosmicPrologue.swift's `enum CosmicPrologue` (where a position is, clocks, text)
// as P.CP, CosmicHistory.swift's tables and functions as P.History, and the free functions rnd and mix.
// Same names and argument order as the Swift (positional); a tuple comes back as an object with the
// tuple's labels, an optional as null. Checked number by number against the app: scripts/web-parity.js.
// Plain script; needs only P.data (data/prologue-data.js). Doesn't depend on any other js file.
(function () {
  const root = typeof window !== 'undefined' ? window : globalThis;
  const P = (root.P = root.P || {});
  const D = P.data;

  // ---- Swift's number formatting
  /// Double.rounded(): to the nearest whole number, halves away from zero.
  const rounded = (x) => (x < 0 ? -Math.round(-x) : Math.round(x));
  /// Int(x): towards zero.
  const int = (x) => Math.trunc(x);
  /// String(format: "%.<d>f", x): the exact binary value rounded to d places, exact ties to even (C's printf).
  /// (toFixed is also exact, but takes ties up.)
  const fixed = (x, d) => {
    if (!isFinite(x)) return x !== x ? 'nan' : x < 0 ? '-inf' : 'inf';
    if (Math.abs(x) >= 1e21) return BigInt(x).toString() + (d > 0 ? '.' + '0'.repeat(d) : '');
    const neg = x < 0 || Object.is(x, -0);
    const long = Math.abs(x).toFixed(Math.min(100, d + 41));
    const dot = long.indexOf('.');
    const rest = long.slice(dot + 1 + d);
    let out;
    if (rest[0] === '5' && /^0*$/.test(rest.slice(1))) {
      // An exact tie: to even.
      let digits = long.slice(0, dot) + long.slice(dot + 1, dot + 1 + d);
      if ((digits.charCodeAt(digits.length - 1) - 48) % 2 === 1) digits = (BigInt(digits) + 1n).toString().padStart(digits.length, '0');
      out = d > 0 ? digits.slice(0, digits.length - d) + '.' + digits.slice(digits.length - d) : digits;
    } else out = Math.abs(x).toFixed(d);
    return (neg ? '-' : '') + out;
  };
  /// The decimal digits of a double as NumberFormatter sees it (the shortest that round-trip): [whole, fraction].
  const digitsOf = (a) => {
    let s = String(a);
    const e = s.indexOf('e');
    if (e < 0) { const dot = s.indexOf('.'); return dot < 0 ? [s, ''] : [s.slice(0, dot), s.slice(dot + 1)]; }
    const exp = Number(s.slice(e + 1));
    s = s.slice(0, e);
    const dot = s.indexOf('.');
    const whole = dot < 0 ? s : s.slice(0, dot), frac = dot < 0 ? '' : s.slice(dot + 1);
    if (exp >= 0) {
      const all = whole + frac;
      const at = whole.length + exp;
      return at >= all.length ? [all + '0'.repeat(at - all.length), ''] : [all.slice(0, at), all.slice(at)];
    }
    return ['0', '0'.repeat(-exp - 1) + whole + frac];
  };
  const groupCache = new Map();
  /// NumberFormatter, .decimal, no fraction digits (en_US): thousands separated by commas, halves to even.
  const group = (x) => {
    if (Object.is(x, -0)) return '-0';
    const hit = groupCache.get(x);
    if (hit !== undefined) return hit;
    if (x !== x) return 'NaN';
    if (x === Infinity) return '+∞';
    if (x === -Infinity) return '-∞';
    const neg = x < 0 || Object.is(x, -0);
    let [whole, frac] = digitsOf(Math.abs(x));
    if (frac.length) {
      const up = frac[0] > '5' || (frac[0] === '5' && (/[1-9]/.test(frac.slice(1)) || (whole.charCodeAt(whole.length - 1) - 48) % 2 === 1));
      if (up) whole = (BigInt(whole) + 1n).toString();
    }
    let out = '';
    for (let i = whole.length; i > 0; i -= 3) out = whole.slice(Math.max(0, i - 3), i) + (out ? ',' + out : '');
    out = (neg ? '-' : '') + out;
    if (groupCache.size > 5000) groupCache.clear();
    groupCache.set(x, out);
    return out;
  };
  /// Characters, as Swift counts them (grapheme clusters).
  const segmenter = typeof Intl !== 'undefined' && Intl.Segmenter ? new Intl.Segmenter(undefined, { granularity: 'grapheme' }) : null;
  const characters = (s) => (segmenter ? Array.from(segmenter.segment(s), (x) => x.segment) : Array.from(s));

  // ---- CosmicHistory
  const now = 2026;
  const rows = (labels, table) => table.map((r) => { const o = {}; labels.forEach((l, i) => (o[l] = r[i])); return o; });
  const H = (P.History = {});
  /// Events by chapter (without the gap and the welcome card). Their weights are already paced (CosmicPrologue.chapters').
  H.chapters = D.chapters.slice(0, D.chapters.length - 2).map((c) => c.events);
  /// [{year, people}]
  H.population = rows(['year', 'people'], [
    [-300000, 1e5], [-100000, 3e5], [-70000, 1.5e5], [-50000, 5e5], [-25000, 1e6],
    [-10000, 4e6], [-8000, 5e6], [-5000, 5e6], [-4000, 7e6], [-3000, 14e6], [-2000, 27e6], [-1000, 50e6],
    [-500, 100e6], [-200, 150e6], [1, 200e6], [200, 210e6], [500, 200e6], [1000, 275e6], [1200, 400e6],
    [1340, 450e6], [1400, 375e6], [1500, 460e6], [1600, 550e6], [1700, 610e6], [1800, 980e6], [1850, 1.26e9],
    [1900, 1.65e9], [1927, 2.0e9], [1950, 2.5e9], [1960, 3.0e9], [1974, 4.0e9], [1987, 5.0e9], [1999, 6.0e9],
    [2011, 7.0e9], [2022, 8.0e9],
  ]);
  /// [{year, transistors, chip}]
  H.chips = rows(['year', 'transistors', 'chip'], [
    [1961, 4, "Fairchild's first integrated circuits"], [1965, 64, "Moore's 1965 chart"],
    [1971, 2300, 'Intel 4004'], [1974, 4500, 'Intel 8080'], [1978, 29000, 'Intel 8086'],
    [1982, 134000, 'Intel 80286'], [1985, 275000, 'Intel 80386'], [1989, 1.18e6, 'Intel 80486'],
    [1993, 3.1e6, 'Intel Pentium'], [1997, 7.5e6, 'Pentium II'], [2000, 42e6, 'Pentium 4'],
    [2006, 291e6, 'Core 2 Duo'], [2008, 731e6, 'Core i7'], [2012, 5e9, 'Xeon Phi'],
    [2017, 19.2e9, 'AMD Epyc'], [2022, 114e9, 'Apple M1 Ultra'], [2023, 134e9, 'Apple M2 Ultra'],
  ]);
  /// [{ago, co2, temp}]
  const climate = rows(['ago', 'co2', 'temp'], [
    [5.4e8, 4500, 26], [4.45e8, 3000, 17], [4.0e8, 2000, 24], [3.6e8, 1000, 20], [3.0e8, 300, 14],
    [2.52e8, 2000, 30], [2.0e8, 1500, 24], [1.5e8, 1200, 22], [9.0e7, 1000, 28], [6.6e7, 600, 22],
    [5.6e7, 1500, 28], [5.0e7, 1000, 26], [3.4e7, 600, 20], [1.5e7, 400, 18], [3.0e6, 380, 16],
    [2.6e6, 280, 15], [2.0e4, 185, 8], [1.0e4, 260, 14], [276, 280, 13.8], [126, 296, 13.9],
    [76, 311, 14.0], [46, 339, 14.2], [26, 370, 14.5], [1, 425, 15.3],
  ]);
  /// The table behind climate(ago) (Swift's `static let climate`, which shares the function's name).
  H.climateTable = climate;
  /// climate(ago:) -> {co2, temp} | null
  H.climate = (ago) => {
    const c = climate;
    if (!(ago <= c[0].ago)) return null;
    for (let i = 0; i + 1 < c.length; i++) {
      const a = c[i], b = c[i + 1];
      if (ago <= a.ago && ago >= b.ago) {
        const f = (Math.log(a.ago) - Math.log(Math.max(ago, 1))) / (Math.log(a.ago) - Math.log(b.ago));
        return { co2: a.co2 + (b.co2 - a.co2) * f, temp: a.temp + (b.temp - a.temp) * f };
      }
    }
    const l = c[c.length - 1];
    return { co2: l.co2, temp: l.temp };
  };
  /// [{year, wild, livestock}]
  H.mammals = rows(['year', 'wild', 'livestock'], [
    [-100000, 0.04, 0], [-50000, 0.04, 0], [-10000, 0.03, 0], [-8000, 0.03, 0.0002], [-3000, 0.029, 0.002],
    [1, 0.028, 0.005], [1500, 0.025, 0.01], [1800, 0.022, 0.02], [1900, 0.015, 0.035], [1950, 0.01, 0.05],
    [2000, 0.0075, 0.09], [2026, 0.007, 0.1],
  ]);
  H.omegaR = 9.1e-5; H.omegaC = 0.265; H.omegaB = 0.049; H.omegaL = 0.685;
  H.hubbleTime = 4.558e17;
  /// cosmicBudget(seconds:) -> {radiation, darkMatter, matter, darkEnergy}
  H.cosmicBudget = (t) => {
    const a = H.scaleFactor(t);
    const r = H.omegaR / (a * a * a * a), c = H.omegaC / (a * a * a), b = H.omegaB / (a * a * a), l = H.omegaL;
    const total = r + c + b + l;
    return { radiation: r / total, darkMatter: c / total, matter: b / total, darkEnergy: l / total };
  };
  // (log10 a, log10 t) from a = 1e-15 to 1, for interpolating a(t).
  const expLa = new Float64Array(3001), expLt = new Float64Array(3001);
  (function () {
    const n = 3000;
    let prev = 1e-15;
    let t = ((prev * prev) / (2 * Math.sqrt(H.omegaR))) * H.hubbleTime;
    for (let k = 0; k <= n; k++) {
      const la = -15 + (15 * k) / n;
      const a = Math.pow(10, la);
      if (k > 0) {
        const mid = Math.sqrt(a * prev);
        const h = Math.sqrt(H.omegaR / Math.pow(mid, 4) + (H.omegaC + H.omegaB) / Math.pow(mid, 3) + H.omegaL);
        t += ((a - prev) / (mid * h)) * H.hubbleTime;
      }
      expLa[k] = la; expLt[k] = Math.log10(t);
      prev = a;
    }
  })();
  /// scaleFactor(seconds:) -> a
  H.scaleFactor = (t) => {
    const lt = Math.log10(Math.max(t, 1e-30));
    const last = expLt.length - 1;
    if (lt <= expLt[0]) return Math.pow(10, expLa[0] + (lt - expLt[0]) / 2);
    if (lt >= expLt[last]) return 1;
    let lo = 0, hi = last;
    while (hi - lo > 1) {
      const mid = (lo + hi) >> 1;
      if (expLt[mid] <= lt) lo = mid; else hi = mid;
    }
    const f = (lt - expLt[lo]) / Math.max(1e-12, expLt[hi] - expLt[lo]);
    return Math.pow(10, expLa[lo] + (expLa[hi] - expLa[lo]) * f);
  };
  const lg = (x, a, b) => Math.min(1, Math.max(0, (Math.log10(Math.max(x, 1e-30)) - Math.log10(a)) / (Math.log10(b) - Math.log10(a))));
  const metals = [[1e8, 0], [1.8e8, 1e-7], [5e8, 1e-4], [2e9, 0.002], [9.2e9, 0.0142]];
  /// elements(seconds:) -> {hydrogen, helium, heavier, neutrons}
  H.elements = (t) => {
    if (t < 1) {
      const n = 0.5 - 0.36 * lg(t, 1e-6, 1);
      return { hydrogen: 1 - n, helium: 0, heavier: 0, neutrons: n };
    }
    if (t < 180) {
      const n = 0.14 - 0.015 * lg(t, 1, 180);
      return { hydrogen: 1 - n, helium: 0, heavier: 0, neutrons: n };
    }
    if (t < 1200) {
      const f = lg(t, 180, 1200);
      const he = 0.247 * f, n = 0.125 * (1 - f);
      return { hydrogen: 1 - he - n, helium: he, heavier: 0, neutrons: n };
    }
    const years = t / 3.15576e7;
    const points = metals;
    let z = 0.0;
    if (years >= points[points.length - 1][0]) z = points[points.length - 1][1];
    for (let i = 0; i + 1 < points.length; i++) {
      const a = points[i], b = points[i + 1];
      if (years >= a[0] && years < b[0]) {
        const f = lg(years, a[0], b[0]);
        z = a[1] <= 0 ? b[1] * f : Math.exp(Math.log(a[1]) + (Math.log(b[1]) - Math.log(a[1])) * f);
      }
    }
    const he = 0.247 + 1.6 * z;
    return { hydrogen: 1 - he - z, helium: he, heavier: z, neutrons: 0 };
  };
  H.humanCarbonKg = 7.9;
  /// mammalBiomass(year:) -> {hominids, livestock, wild}
  H.mammalBiomass = (year) => {
    const m = H.mammals;
    let wild = m[0].wild, stock = m[0].livestock;
    if (year >= m[m.length - 1].year) { wild = m[m.length - 1].wild; stock = m[m.length - 1].livestock; }
    for (let i = 0; i + 1 < m.length; i++) {
      const a = m[i], b = m[i + 1];
      if (year >= a.year && year < b.year) {
        const f = (year - a.year) / (b.year - a.year);
        wild = a.wild + (b.wild - a.wild) * f;
        stock = a.livestock + (b.livestock - a.livestock) * f;
      }
    }
    const pop = H.population;
    let people = year < pop[0].year ? pop[0].people * Math.max(0.05, 1 - (pop[0].year - year) / 90000) : pop[pop.length - 1].people;
    for (let i = 0; i + 1 < pop.length; i++) {
      const a = pop[i], b = pop[i + 1];
      if (year >= a.year && year < b.year) {
        people = Math.exp(Math.log(a.people) + ((Math.log(b.people) - Math.log(a.people)) * (year - a.year)) / (b.year - a.year));
      }
    }
    if (year > 66e6 * -1 && year < -300000) people = 0;
    const apes = year < -17e6 ? 0 : year < 1900 ? 5e6 : 5e6 - 4.5e6 * Math.min(1, (year - 1900) / 120);
    return { hominids: ((people + apes) * H.humanCarbonKg) / 1e12, livestock: stock, wild: Math.max(0, wild - (apes * H.humanCarbonKg) / 1e12) };
  };
  /// [{ago, system, phi}]
  H.negentropy = rows(['ago', 'system', 'phi'], [
    [13.69e9, 'Stars', 2],
    [4.54e9, 'Planet Earth (climate)', 75],
    [3.45e9, 'Photosynthetic life', 900],
    [5.388e8, 'Animals', 2e4],
    [1.95e6, 'Human brain', 1.5e5],
    [now - 1760, 'Industrial society', 5e5],
    [now - 1950, 'Technological society', 1.6e6],
  ]);
  /// [{ago, name, phi}]
  H.societies = rows(['ago', 'name', 'phi'], [
    [3e5, 'Hunter-gatherers with fire', 4e4],
    [1.1e4, 'Farmers', 1e5],
    [now - 1760, 'Industrial', 5e5],
    [now - 1950, 'Technological', 2e6],
  ]);

  // ---- CosmicPrologue
  const CP = (P.CP = {});
  const yr = (CP.yr = 3.15576e7);
  const ageYears = (CP.ageYears = 13.787e9);
  const ageSeconds = (CP.ageSeconds = ageYears * yr);
  const unit = (CP.unit = 2.2);
  CP.pace = { 0: 0.8, 4: 0.7, 6: 0.75, 7: 0.75, 13: 0.85, 17: 0.75, 20: 0.85, 21: 0.8, 22: 2.0, 23: 1.5, 24: 2.2 };
  /// The chapters, as exported from the app: {title, color [r,g,b,a], scene {case, args}, article,
  /// events [{when, text, ago, after (null or seconds), weight (paced), effect {case, args}, t}], symbol,
  /// charts, fixedLength, isGap, isEarth, length, start}.
  const chapters = (CP.chapters = D.chapters);
  const starts = (CP.starts = D.starts);
  const count = chapters.length;
  CP.end = starts[count - 1] + chapters[count - 1].length;
  CP.epoch = starts[count - 1] + 2.5;
  const epochStart = (CP.epochStart = starts[count - 1]);
  const lastHistoryChapter = (CP.lastHistoryChapter = count - 3);
  CP.historyEndAgo = 2026 - 1996;
  CP.computerAge = 'The computer age';
  CP.firstEarthChapter = 10;
  const today = chapters.map((c) => c.scene.case === 'today'), gap = chapters.map((c) => c.scene.case === 'gap');
  // Where each event starts and how long it is (axis units), accumulated exactly as the Swift loops do.
  const eventLen = chapters.map((c) => c.events.map((e) => e.weight * unit));
  const eventAt = chapters.map((c, i) => { let at = starts[i]; return c.events.map((e, k) => { const a = at; at += eventLen[i][k]; return a; }); });
  const before = chapters.map((c) => { let sum = 0; return c.events.map((e) => { const b = sum * unit; sum += e.weight; return b; }); });

  /// locate(p) -> {index, u}: the chapter at p, and how far through it (0…1).
  CP.locate = (p) => {
    let i = 0;
    for (let j = count - 1; j >= 0; j--) if (starts[j] <= p) { i = j; break; }
    return { index: i, u: Math.min(1, Math.max(0, (p - starts[i]) / chapters[i].length)) };
  };
  /// event(in: i, at: p) -> {index, u}: the event at p within chapter i, and how far through it (0…1).
  CP.event = (i, p) => {
    const n = chapters[i].events.length;
    if (!n) return { index: 0, u: 0 };
    const at = eventAt[i], len = eventLen[i];
    for (let k = 0; k < n; k++) {
      if (p < at[k] + len[k] || k === n - 1) return { index: k, u: Math.min(1, Math.max(0, (p - at[k]) / len[k])) };
    }
    return { index: n - 1, u: 1 };
  };
  /// next(i, k) -> the event after event k of chapter i, or null after the last one. (Private in Swift.)
  const next = (CP.next = (i, k) => {
    if (k + 1 < chapters[i].events.length) return chapters[i].events[k + 1];
    for (let j = i + 1; j < count; j++) if (chapters[j].events.length) return chapters[j].events[0];
    return null;
  });
  const has = (x) => x !== null && x !== undefined;
  /// time(at: p) -> seconds after the Big Bang at p.
  CP.time = (p) => {
    const { index: i, u } = CP.locate(p);
    if (today[i]) return ageSeconds;
    if (gap[i]) return ageSeconds - CP.historyEndAgo * (1 - u) * yr;
    const { index: k, u: lu } = CP.event(i, p);
    const e0 = chapters[i].events[k];
    const e1 = next(i, k);
    if (e1) {
      if (has(e0.after) && has(e1.after)) {
        const a = e0.t, b = e1.t;
        if (a <= 0) return b * lu;
        return Math.exp(Math.log(a) + (Math.log(b) - Math.log(a)) * lu);
      }
      const a = Math.max(e0.ago, 1e-9), b = Math.max(e1.ago, 1e-9);
      return ageSeconds - Math.exp(Math.log(a) + (Math.log(b) - Math.log(a)) * lu) * yr;
    }
    const a = e0.ago, b = CP.historyEndAgo;
    return ageSeconds - Math.exp(Math.log(a) + (Math.log(b) - Math.log(a)) * lu) * yr;
  };
  /// yearsAgo(at: p)
  CP.yearsAgo = (p) => Math.max(0, ageYears - CP.time(p) / yr);
  /// position(chapter: i, event: k, lu:) -> the position of chapter i's event k, lu of the way through it.
  CP.position = (i, k, lu) => {
    const events = chapters[i].events;
    if (!(k >= 0 && k < events.length)) return starts[i];
    return starts[i] + before[i][k] + lu * events[k].weight * unit;
  };
  const smooth = (x, a, b) => { const t = Math.min(Math.max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t); };
  /// cardOpacity(p): how visible the welcome card is.
  CP.cardOpacity = (p) => smooth(p, epochStart - 0.6, epochStart + 0.8);

  // -- text
  /// untilNext(chapter: i, event: k) -> "140,000 years", "3 minutes", … or null.
  const untilCache = new Map();
  CP.untilNext = (i, k) => {
    const key = i * 4096 + k;
    let out = untilCache.get(key);
    if (out === undefined) { out = untilNext(i, k); untilCache.set(key, out); }
    return out;
  };
  const untilNext = (i, k) => {
    if (!chapters[i]) return null;
    const events = chapters[i].events;
    if (!(Number.isInteger(k) && k >= 0 && k < events.length)) return null;
    const nx = k + 1 < events.length ? events[k + 1] : i + 1 <= lastHistoryChapter ? chapters[i + 1].events[0] || null : null;
    if (!nx) return null;
    const gapS = nx.t - events[k].t;
    if (!(gapS > 0)) return null;
    const age = Math.max(1, ageSeconds - events[k].t);
    if (events[k].t > yr && gapS / age < 0.0005) return null;
    const round2 = (x) => {
      if (!(x > 0)) return 0;
      const m = Math.pow(10, Math.floor(Math.log10(x)) - 1);
      return rounded(x / m) * m;
    };
    const plural = (x, u) => `${group(x)} ${u}${x === 1 ? '' : 's'}`;
    if (gapS < 1e-6) return 'far less than a millionth of a second';
    if (gapS < 1) return 'less than a second';
    if (gapS < 90) return plural(rounded(gapS), 'second');
    if (gapS < 5400) return plural(rounded(gapS / 60), 'minute');
    const years = gapS / yr;
    if (years < 0.95) return plural(Math.max(1, rounded(gapS / 86400)), 'day');
    if (years < 1000) return plural(Math.max(1, rounded(years)), 'year');
    if (years < 1e6) return `${group(round2(years))} years`;
    if (years < 1e9) { const m = round2(years / 1e6); return `${m === rounded(m) ? group(m) : fixed(m, 1)} million years`; }
    return fixed(years / 1e9, 1) + ' billion years';
  };
  /// sunBattery(at: p) -> {percent, left} | null (before the Sun).
  CP.sunBattery = (p) => {
    const born = 4.6e9, life = 10e9;
    const ago = CP.yearsAgo(p);
    if (!(ago <= born)) return null;
    const remaining = life - (born - ago);
    return { percent: int(rounded((remaining / life) * 100)), left: fixed(remaining / 1e9, 1) + ' billion years until empty' };
  };
  /// count(x) -> "2,300", "1.2 million", "134 billion".
  CP.count = (x) => {
    const short = (v, u) => (v >= 100 ? fixed(v, 0) : fixed(v, 1).split('.0').join('')) + ' ' + u;
    return x >= 1e9 ? short(x / 1e9, 'billion') : x >= 1e6 ? short(x / 1e6, 'million') : group(x);
  };
  /// group(x) -> "13,787,000,000" (whole, halves to even).
  CP.group = group;
  const dateFormat = typeof Intl !== 'undefined' ? new Intl.DateTimeFormat('en-US', { month: 'long', day: 'numeric', year: 'numeric' }) : null;
  /// yearText(at: p, epochDate: Date) -> "13,787,000,000 BC", "3300 BC", "1492", or the date of the first recording at the last stop.
  CP.yearText = (p, epochDate) => {
    const i = CP.locate(p).index;
    if (i === count - 1) return dateFormat.format(epochDate || new Date());
    const ago = CP.yearsAgo(p);
    const year = 2026 - ago;
    if (year >= 1) return String(int(year));
    const bc = 1 - year;
    const r = ago >= 1e9 ? rounded(bc / 1e6) * 1e6 : ago >= 1e5 ? rounded(bc / 1000) * 1000 : ago >= 1e4 ? rounded(bc / 100) * 100 : rounded(bc);
    return `${group(r)} BC`;
  };
  const supers = { '-': '⁻', 0: '⁰', 1: '¹', 2: '²', 3: '³', 4: '⁴', 5: '⁵', 6: '⁶', 7: '⁷', 8: '⁸', 9: '⁹' };
  /// superscript(n) -> "⁻³⁶"
  CP.superscript = (n) => { let out = ''; for (const ch of String(n)) out += supers[ch] || ch; return out; };
  /// elapsedText(at: p) -> "10⁻³⁶ seconds after the Big Bang", "66 million years ago", …
  CP.elapsedText = (p) => {
    const i = CP.locate(p).index;
    if (i === count - 1) return 'The beginning of your recordings';
    const t = CP.time(p);
    if (t < 1e9 * yr) return CP.duration(t, false) + ' after the Big Bang';
    return CP.agoText(CP.yearsAgo(p));
  };
  /// agoText(ago)
  CP.agoText = (ago) => {
    if (ago >= 1e9) return fixed(ago / 1e9, 2) + ' billion years ago';
    if (ago >= 1e7) return `${group(ago / 1e6)} million years ago`;
    if (ago >= 1e6) return fixed(ago / 1e6, 1) + ' million years ago';
    if (ago >= 1e4) return `${group(rounded(ago / 100) * 100)} years ago`;
    return `${group(rounded(ago))} years ago`;
  };
  /// clock(at: p) -> the menu bar clock: "t + 10⁻³⁶ s", "t + 380,000 yr", "66.0 Ma", "1492", …
  CP.clock = (p) => {
    const t = CP.time(p);
    if (t < 1e9 * yr) return 't + ' + CP.duration(t, true);
    const ago = CP.yearsAgo(p);
    if (ago >= 1e9) return fixed(ago / 1e9, 2) + ' Ga';
    if (ago >= 1e6) return fixed(ago / 1e6, 1) + ' Ma';
    if (ago >= 1e4) return `${group(ago / 1000)} ka`;
    return CP.yearText(p, new Date());
  };
  /// mark(i) -> where chapter i starts, short: "1 µs", "3 min", "4.6 Ga", "1760", …
  CP.mark = (i) => {
    const e = chapters[i].events[0];
    if (!e) return '';
    if (i === 0) return 'Big Bang';
    if (has(e.after)) return CP.duration(e.after, true);
    if (e.ago >= 1e9) return fixed(e.ago / 1e9, 1) + ' Ga';
    if (e.ago >= 1e6) return `${group(e.ago / 1e6)} Ma`;
    if (e.ago >= 1e4) return `${group(e.ago / 1000)} ka`;
    const year = 2026 - e.ago;
    return year < 1 ? `${group(1 - year)} BC` : String(int(year));
  };
  const plural = (n, u) => { const s = group(n); return s === '1' ? `1 ${u}` : `${s} ${u}s`; };
  /// 10 to the n, exactly as the literal 1e<n> is.
  const pow10 = (n) => Number('1e' + n);
  /// duration(t, short) -> seconds after the Big Bang, written out ("10⁻³⁶ seconds", "3 minutes",
  /// "2.24 billion years") or short ("10⁻³⁶ s", "3 min", "2.24 Gyr").
  CP.duration = (t, short) => {
    if (t <= 0) return short ? '0 s' : '0 seconds';
    if (t < 1e-3) {
      const x = Math.max(t, 1e-45);
      let e = Math.floor(Math.log10(x));
      if (pow10(e + 1) <= x) e += 1;  // a log10 that is a hair under at an exact power of ten
      const exp = CP.superscript(e);
      return short ? `10${exp} s` : `10${exp} seconds`;
    }
    if (t < 1) return short ? `${group(t * 1000)} ms` : plural(rounded(t * 1000), 'millisecond');
    if (t < 120) return short ? `${group(t)} s` : plural(rounded(t), 'second');
    if (t < 7200) return short ? `${group(t / 60)} min` : plural(rounded(t / 60), 'minute');
    const y = t / yr;
    if (y < 1e6) return short ? `${group(y)} yr` : plural(rounded(y), 'year');
    if (y < 1e9) return short ? `${group(y / 1e6)} Myr` : `${group(y / 1e6)} million years`;
    return fixed(y / 1e9, 2) + (short ? ' Gyr' : ' billion years');
  };
  /// negentropy(ago:) -> {system, phi} | null (before stars).
  CP.negentropy = (ago) => {
    const n = H.negentropy;
    for (let j = n.length - 1; j >= 0; j--) if (n[j].ago >= ago) return { system: n[j].system, phi: n[j].phi };
    return null;
  };
  /// phiText(phi) -> "2", "20,000", "1.6 × 10⁶"
  CP.phiText = (phi) => {
    if (phi >= 1e6) {
      const e = int(Math.floor(Math.log10(phi)));
      return fixed(phi / Math.pow(10, e), 1) + ' × 10' + CP.superscript(e);
    }
    return group(phi);
  };
  /// label(e) -> a short label for an event's window: its text up to the first colon, semicolon or parenthesis.
  const labelCache = new Map();
  CP.label = (e) => {
    let out = labelCache.get(e.text);
    if (out !== undefined) return out;
    let s = e.text;
    for (const sep of [':', ';', ' (', ', ']) { const at = s.indexOf(sep); if (at >= 0) s = s.slice(0, at); }
    const chars = characters(s);
    out = chars.length > 44 ? chars.slice(0, 42).join('') + '…' : s;
    labelCache.set(e.text, out);
    return out;
  };
  /// symbol(e, fallback) -> an icon for an event's window, from what it's about.
  const symbolCache = new Map();
  CP.symbol = (e, fallback) => {
    let hit = symbolCache.get(e);
    if (hit === undefined) { hit = symbolFor(e); symbolCache.set(e, hit); }
    return hit === null ? fallback : hit;
  };
  const symbolFor = (e) => {
    const text = e.text.toLowerCase();
    const words = new Set(text.split(/[^\p{L}\p{M}]+/u).filter((w) => w.length));
    const any = (w) => w.some((x) => words.has(x));
    const has = (w) => w.some((x) => text.includes(x));
    switch (e.effect && e.effect.case) {
      case 'extinction': return has(['plague', 'death', 'influenza', 'disease']) ? 'cross.case.fill' : 'flame.fill';
      case 'ice': return 'snowflake';
      case 'impact': return 'sparkle';
      default: break;
    }
    if (has(['war']) && any(['war'])) return 'shield.fill';
    if (has(['nuclear'])) return 'atom';
    if (has(['web', 'arpanet', 'internet'])) return 'network';
    if (has(['transistor'])) return 'cpu';
    if (has(['moon landing', 'sputnik'])) return 'moon.stars.fill';
    if (has(['flight', 'wright']) && !has(['bat'])) return 'airplane';
    if (has(['telegraph', 'telephone'])) return 'phone.fill';
    if (has(['steam', 'industrial', 'oil well', 'coal']) && !has(['forests'])) return 'gearshape.2.fill';
    if (has(['penicillin', 'smallpox', 'plague', 'pandemic'])) return 'cross.case.fill';
    if (has(['telescope', 'copernicus', 'galileo', 'hubble', 'newton', 'relativity', 'cosmic microwave', 'patterson'])) return 'sparkles';
    if (has(['population'])) return 'person.3.fill';
    if (has(['printing', 'movable type', 'printed'])) return 'book.fill';
    if (has(['writing', 'cuneiform', 'hieroglyph', 'alphabet', 'oracle-bone'])) return 'scroll.fill';
    if (has(['law code', 'code of'])) return 'scroll.fill';
    if (has(['numerals', 'mathematics', 'algebra'])) return 'function';
    if (has(['coins'])) return 'dollarsign.circle.fill';
    if (has(['islam', 'christianity', 'reformation', 'axial', 'buddhism', 'enlightenment'])) return 'sun.max.fill';
    if (has(['empire', 'dynasty', 'unified', 'unifies', 'conquest', 'revolution', 'democracy', 'independence'])) return 'crown.fill';
    if (has(['voyag', 'seafar', 'fleet', 'expedition', 'boat', 'by sea', 'reaches', 'settle', 'polynesian', 'norse', 'columbus'])) return 'sailboat.fill';
    if (has(['city', 'town', 'village', 'jericho', 'pyramid', 'stonehenge', 'göbekli', 'rome'])) return 'building.2.fill';
    if (has(['olympic'])) return 'figure.run';
    if (has(['silk road', 'trade', 'slave'])) return 'arrow.left.arrow.right';
    if (has(['copper', 'bronze', 'iron', 'metal', 'gold'])) return 'hammer.fill';
    if (has(['wheel', 'chariot', 'horse'])) return 'circle.dashed';
    if (has(['pottery'])) return 'cup.and.saucer.fill';
    if (has(['painting', 'art', 'figurines', 'ornament', 'beads', 'ochre'])) return 'paintbrush.fill';
    if (has(['clothing'])) return 'tshirt.fill';
    if (has(['dogs'])) return 'pawprint.fill';
    if (has(['fire', 'cooking', 'supereruption', 'volcanism', 'eruptions', 'traps'])) return 'flame.fill';
    if (has(['tools', 'handaxe', 'arrowhead', 'blades'])) return 'hammer.fill';
    if (has(['footprints', 'trackways', 'bipedal', 'dispersal', 'spread', 'leaves africa', 'outside africa'])) return 'figure.walk';
    if (has(['fish', 'vertebrates', 'fishapod'])) return 'fish.fill';
    if (has(['bird', 'archaeopteryx'])) return 'bird.fill';
    if (any(['dinosaurs', 'reptiles', 'ichthyosaurs', 'pterosaurs', 'tetrapods', 'amniotes', 'synapsids', 'tyrannosaurus', 'sauropods', 'tiktaalik'])) return 'lizard.fill';
    if (any(['insects', 'ants', 'bees', 'millipede', 'trilobites', 'griffinflies'])) return 'ant.fill';
    if (any(['mammals', 'mammaliaforms', 'whales', 'bats', 'primates', 'apes', 'gorillas', 'orangutans', 'gibbons', 'chimpanzee', 'proconsul', 'purgatorius', 'megafauna'])) return 'hare.fill';
    if (has(['homo', 'hominin', 'australopithecus', 'ardipithecus', 'sahelanthropus', 'orrorin', 'paranthropus', 'neanderthal', 'humans', 'lineage'])) return 'figure.stand';
    if (has(['plant', 'forest', 'alga', 'flower', 'grass', 'cereal', 'wheat', 'rice', 'maize', 'farming', 'crop', 'fertilizer', 'domesticated', 'chloroplast', 'photosynthesis'])) return 'leaf.fill';
    if (has(['fungi'])) return 'allergens';
    if (has(['oxygen', 'ozone', 'atmosphere', 'greenhouse'])) return 'wind';
    if (has(['ocean', 'water'])) return 'drop.fill';
    if (has(['continent', 'pangaea', 'rodinia', 'columbia', 'tectonics', 'isthmus', 'himalaya', 'rocks', 'crust', 'mineral', 'core'])) return 'mountain.2.fill';
    if (has(['warming', 'interglacial', 'holocene', 'climate'])) return 'thermometer.sun.fill';
    if (has(['cell', 'bacteri', 'archae', 'luca', 'life', 'eukaryote', 'mitochond', 'stromatolite', 'fossils', 'sex', 'skeletons', 'biota', 'animals', 'sponges', 'nitrogen'])) return 'circle.hexagongrid.fill';
    return null;
  };

  // ---- the free functions after the enum
  /// Swift's smooth, as the app has it (ui.js's P.smooth is the same for b > a).
  CP.smooth = smooth;
  if (!P.smooth) P.smooth = smooth;
  if (!P.clamp) P.clamp = (x, a, b) => Math.min(b, Math.max(a, x));
  /// rnd(i, salt): a stable pseudo-random number in 0..<1 for two whole numbers (64-bit wrapping maths, as the Swift).
  const M64 = (1n << 64n) - 1n;
  const rndCache = new Map();
  P.rnd = (i, salt) => {
    let row = rndCache.get(salt);
    if (!row) { if (rndCache.size > 4096) rndCache.clear(); rndCache.set(salt, (row = new Map())); }
    let v = row.get(i);
    if (v !== undefined) return v;
    let z = (BigInt(i) * 7919n + BigInt(salt) * 104729n + 12345n + 0x9e3779b97f4a7c15n) & M64;
    z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & M64;
    z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & M64;
    z ^= z >> 31n;
    v = Number(z >> 11n) / 9007199254740992;
    if (row.size > 65536) row.clear();
    row.set(i, v);
    return v;
  };
  CP.rnd = P.rnd;
  /// mix(a, b, t): for numbers, and for points as {x, y} or [x, y] (Swift has both overloads).
  P.mix = (a, b, t) => {
    if (typeof a === 'number') return a + (b - a) * t;
    if (Array.isArray(a)) return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
    return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t };
  };
  CP.mix = P.mix;
  // For the parity check (scripts/web-parity.js): Swift's String(format: "%.<d>f") and rounded().
  CP.fixed = fixed;
  CP.rounded = rounded;
})();
