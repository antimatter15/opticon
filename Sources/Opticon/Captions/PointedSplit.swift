import Foundation

/// Where a line of speech should end because of what the pointer did while it was said: someone describing
/// what's on the screen ("this button… and this one here") circles one thing, then another, and a line that runs
/// over both is shown with one screenshot and both circles on it. Cut between them, each piece of speech has the
/// screen and the trail of what it was about.
///
/// Worked out from the microphone transcripts of late November 2026 that had the pointer moving (46 lines with
/// their words' times, read again from the archived audio). What they showed:
/// - Pointing that means something is a *gesture*: the pointer kept moving for over half a second around one
///   place (a circle, a scribble, back and forth under a word), so its path is several times the size of the
///   box it stayed in. Arriving somewhere (a long straight move) and drifting while talking aren't.
/// - People mostly pause between things they point at, so the lines (which already end at a pause or a
///   sentence's end) had one gesture each; where one had more, or began with the end of the thought before
///   ("I'm not sure, and this cloud button…", the circle starting at "and"), the place to cut was the word
///   boundary between the gestures (or just before the gesture) with the most to say for it: a sentence's end,
///   a pause, a comma followed by "this", "these", "here"….
/// - How far apart the pointer was before and after a boundary, by itself, mostly finds the pointer arriving at
///   the start of a line, not two things pointed at: so there must be a gesture on the far side of a cut.
enum PointedSplit {
  /// Where the pointer was, when (wall-clock seconds; points on the screen, or any one scale).
  struct Sample: Equatable, Sendable {
    var time: TimeInterval
    var x: Double, y: Double
  }

  /// The pointer kept to one place and kept moving: from when to when, around where, and how far from there
  /// most of it was.
  struct Gesture: Equatable {
    var start: TimeInterval, end: TimeInterval
    var x: Double, y: Double
    var radius: Double
  }

  /// Movement stops being one run after this long still.
  static let rest: TimeInterval = 0.35
  static let minDuration: TimeInterval = 0.6
  /// A gesture's path is at least this many times the diagonal of the box it's in (a circle: about 2.2 a turn).
  static let minWinding = 2.5
  static let minSize = 25.0

  static func gestures(in samples: [Sample]) -> [Gesture] {
    var runs: [[Sample]] = []
    for s in samples {
      if let last = runs.last?.last, s.time >= last.time, s.time - last.time <= rest { runs[runs.count - 1].append(s) } else { runs.append([s]) }
    }
    return runs.flatMap(places).compactMap(gesture)
  }

  /// Where the pointer mostly was in a run and how far from there it mostly got: by where it was at each
  /// twentieth of a second, so the way there, which is quick, counts for little.
  private static func place(_ run: ArraySlice<Sample>) -> (x: Double, y: Double, radius: Double)? {
    guard let first = run.first, let last = run.last else { return nil }
    var xs: [Double] = [], ys: [Double] = []
    var j = run.startIndex, t = first.time
    while t <= last.time {
      while j + 1 < run.endIndex, run[j + 1].time <= t { j += 1 }
      xs.append(run[j].x)
      ys.append(run[j].y)
      t += 0.05
    }
    guard !xs.isEmpty else { return nil }
    func median(_ v: [Double]) -> Double { let s = v.sorted(); return s[s.count / 2] }
    let mx = median(xs), my = median(ys)
    let distances = zip(xs, ys).map { hypot($0 - mx, $1 - my) }.sorted()
    // (Half the time within this, and a little over: the way in and the way out, a fifth of a short gesture's time,
    // made a circle 70 points across one of 450.)
    return (mx, my, distances[distances.count / 2] * 1.3)
  }

  /// A run of movement that went from one place to another without stopping (one thing circled, then straight to
  /// the next), as its parts: cut where what's before and what's after are furthest apart for their sizes, if
  /// that's two different places, and so on within each part.
  private static func places(_ run: [Sample]) -> [[Sample]] {
    func parts(_ r: ArraySlice<Sample>) -> [ArraySlice<Sample>] {
      guard let first = r.first, let last = r.last, last.time - first.time >= 2 * minDuration else { return [r] }
      var best: (score: Double, at: Int)?
      // (Tried every tenth of a second or so, not at every sample.)
      var next = first.time + minDuration
      for i in r.indices where r[i].time >= next && last.time - r[i].time >= minDuration {
        next = r[i].time + 0.1
        guard let a = place(r[..<i]), let b = place(r[i...]) else { continue }
        let d = hypot(a.x - b.x, a.y - b.y), sizes = max(a.radius, 15) + max(b.radius, 15)
        guard d > 1.2 * sizes, d > 80 else { continue }
        if best == nil || d / sizes > best!.score { best = (d / sizes, i) }
      }
      guard let best else { return [r] }
      return parts(r[..<best.at]) + parts(r[best.at...])
    }
    return parts(run[...]).map(Array.init)
  }

  private static func gesture(_ run: [Sample]) -> Gesture? {
    guard let first = run.first, let last = run.last, last.time - first.time >= minDuration else { return nil }
    guard let (mx, my, radius) = place(run[...]) else { return nil }
    // The part of the run at that place (the way in and the way out left off).
    let reach = radius * 1.5 + 20
    guard let a = run.firstIndex(where: { hypot($0.x - mx, $0.y - my) <= reach }),
      let b = run.lastIndex(where: { hypot($0.x - mx, $0.y - my) <= reach }), b - a >= 4
    else { return nil }
    let core = run[a...b]
    guard core[b].time - core[a].time >= minDuration else { return nil }
    var path = 0.0
    for i in a..<b { path += hypot(run[i + 1].x - run[i].x, run[i + 1].y - run[i].y) }
    let width = (core.map(\.x).max() ?? 0) - (core.map(\.x).min() ?? 0), height = (core.map(\.y).max() ?? 0) - (core.map(\.y).min() ?? 0)
    let diagonal = hypot(width, height)
    guard diagonal >= minSize, path / diagonal >= minWinding else { return nil }
    return Gesture(start: core[a].time, end: core[b].time, x: mx, y: my, radius: max(radius, 15))
  }

  /// Two gestures at different things: further apart than they're big.
  static func distinct(_ a: Gesture, _ b: Gesture) -> Bool {
    let d = hypot(a.x - b.x, a.y - b.y)
    return d > 1.2 * (a.radius + b.radius) && d > 80
  }

  typealias Word = (text: String, start: TimeInterval, duration: TimeInterval)

  private static let pointing: Set<String> = ["this", "that", "these", "those", "here", "there"]
  /// After "that", these make it "…is that it…", not "that button".
  private static let afterThat: Set<String> = ["it", "i", "we", "you", "they", "he", "she", "there", "this", "the", "a", "is", "was"]

  private static func plain(_ word: String) -> String { String(word.lowercased().filter(\.isLetter)) }
  private static func endsSentence(_ w: String) -> Bool { w.hasSuffix(".") || w.hasSuffix("?") || w.hasSuffix("!") }
  private static func endsClause(_ w: String) -> Bool { w.hasSuffix(",") || w.hasSuffix(";") || w.hasSuffix(":") || w.hasSuffix("—") }

  /// What there is to say for ending a line after word `k`: how good a place it is, the pause there, and whether
  /// what follows starts by pointing ("this", "these", "here"… among its first four words).
  private static func boundary(_ words: [Word], after k: Int) -> (score: Double, pause: TimeInterval, points: Bool) {
    let pause = words[k + 1].start - (words[k].start + words[k].duration)
    let next = words[(k + 1)..<min(words.count, k + 6)].map { plain($0.text) }
    let points = next.prefix(4).enumerated().contains { i, w in
      w == "that" ? (i + 1 < next.count && !afterThat.contains(next[i + 1])) : pointing.contains(w)
    }
    let score = (endsSentence(words[k].text) ? 3 : endsClause(words[k].text) ? 1.5 : 0) + min(max(pause, 0), 0.8) * 2.5 + (points ? 1 : 0)
    return (score, pause, points)
  }

  /// The words (of one line, with wall-clock times) after which the line should end: indices into `words`.
  /// Nothing for a line with no gesture in it, or one gesture it's all about.
  static func cuts(_ words: [Word], gestures all: [Gesture], minPart: Int = 12) -> [Int] {
    guard words.count >= 3, let first = words.first, let last = words.last else { return [] }
    let a = first.start, b = last.start + last.duration
    let gestures = all.filter { min($0.end, b) - max($0.start, a) >= 0.4 }
    guard !gestures.isEmpty else { return [] }
    func length(_ r: Range<Int>) -> Int { words[r].map(\.text).joined(separator: " ").count }
    var cuts: [Int] = [], from = 0
    func fits(_ k: Int) -> Bool { k >= from && length(from..<(k + 1)) >= minPart && length((k + 1)..<words.count) >= minPart }

    // What's said before the first gesture, when it's the end of something else: cut where the gesture starts, at a
    // sentence's end, a pause or a comma, before "this…".
    let g = gestures[0]
    if g.start - a >= 1 {
      var best: (score: Double, k: Int)?
      for k in 0..<(words.count - 1) where fits(k) {
        let end = words[k].start + words[k].duration
        guard end >= g.start - 2, end <= g.start + 0.4 else { continue }
        let at = boundary(words, after: k)
        // (What follows has to start by pointing: "…for a single device. Uh, which is just absurd." with a circle
        // begun at "which" is one thought.)
        guard at.points, endsSentence(words[k].text) || at.pause >= 0.3 || endsClause(words[k].text) else { continue }
        if best == nil || at.score > best!.score { best = (at.score, k) }
      }
      if let best {
        cuts.append(best.k)
        from = best.k + 1
      }
    }
    // Two gestures at different things: cut between them, at the best place there (or the nearest good one).
    for (g, h) in zip(gestures, gestures.dropFirst()) where distinct(g, h) {
      var best: (score: Double, k: Int)?
      for k in from..<(words.count - 1) where fits(k) {
        let t = (words[k].start + words[k].duration + words[k + 1].start) / 2
        guard t > g.start + 0.3, t < h.end - 0.3 else { continue }
        let between = t >= g.end - 0.4 && t <= h.start + 0.4
        let score = boundary(words, after: k).score + (between ? 2 : -2 * min(abs(t - g.end), abs(t - h.start)))
        if best == nil || score > best!.score { best = (score, k) }
      }
      if let best, best.score > 0 {
        cuts.append(best.k)
        from = best.k + 1
      }
    }
    return cuts
  }
}
