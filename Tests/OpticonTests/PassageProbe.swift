import SQLite3
import XCTest
@testable import Opticon

/// Passages (Passages.swift) on a real library: what they come to by several rules, how like
/// prose what they join is, what they take to keep and to ask, and whether their lines are found
/// as lines are.
///
///   OPTICON_BENCH_DIR=<a copy already in packs> swift test -c release -Xswiftc -enable-testing --filter PassageProbe
///
/// OPTICON_LAB_EVERY: every how many recordings (8 unless said). OPTICON_LAB_SHOW: how many
/// passages to print, to be looked at (none unless said; they're what was on screen).
final class PassageProbe: XCTestCase {
  private struct Random {
    var state: UInt64
    mutating func next(_ below: Int) -> Int {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Int((state >> 33) % UInt64(max(1, below)))
    }
  }

  private static func words(_ line: String) -> [String] {
    line.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
  }

  func testWhatPassagesThereAre() throws {
    guard let dir = ProcessInfo.processInfo.environment["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let every = ProcessInfo.processInfo.environment["OPTICON_LAB_EVERY"].flatMap(Int.init) ?? 8
    let show = ProcessInfo.processInfo.environment["OPTICON_LAB_SHOW"].flatMap(Int.init) ?? 0
    let store = try PackStore.Store(path: dir + "/opticon.sqlite", readOnly: true)
    let places = store.numbering().places
    guard !places.isEmpty else { throw XCTSkip("the index in OPTICON_BENCH_DIR isn't in packs") }
    let sample = stride(from: 0, to: places.count, by: every).map { places[$0] }
    let variants: [(name: String, rules: PackStore.PassageRules)] = [
      ("by place alone (the same left edge)", PackStore.PassageRules(fill: 0, width: 0, indent: 0)),
      ("the upper line at least 0.7 of the lower's width", PackStore.PassageRules(fill: 0.7, width: 0, indent: 0)),
      ("that, and the upper line 4 heights wide", PackStore.PassageRules(fill: 0.7, width: 4, indent: 0)),
      ("that, and 8 heights wide", PackStore.PassageRules(fill: 0.7, width: 8, indent: 0)),
      ("as it is (the same left edge or set in by up to 2 heights, 2 heights wide)", PackStore.PassageRules()),
    ]
    struct Sums {
      var lines = 0, words = 0, sightings = 0
      var links = 0, kept = 0, passages = 0, inPassages = 0, wordsInPassages = 0, longest = 0
      var lowerStartsSmall = 0, upperEndsSentence = 0, upperShort = 0
      var seams: [(String, String)] = []
      var shown: [String] = []
      var ms = 0.0
      /// Frames that pairs of lines were seen one under the other for: those read across, and those not (a line has one next line).
      var framesKept = 0, framesLeft = 0
      /// Line ends to look at, by how wide the upper line is (in its heights): under 8, and 8 or more.
      var narrow: [String] = [], wide: [String] = []
    }
    var sums = [Sums](repeating: Sums(), count: variants.count)
    var random = Random(state: 20261117)
    var apart: [(String, String)] = [], within: [(String, String, String)] = []
    for place in sample {
      let texts = store.text(from: place.first, lines: place.lines).map { String(decoding: $0, as: UTF8.self) }
      guard texts.count == place.lines, let table = store.runs(of: place.segment), let packed = store.boxes(of: place.segment) else { continue }
      let all = table.all()
      let boxes = PackStore.boxes(packed, counts: all.counts)
      let split = texts.map(Self.words)
      for (v, variant) in variants.enumerated() {
        let t = Date()
        let links = PackStore.links(counts: all.counts, runs: all.runs, boxes: boxes, rules: variant.rules)
        let passages = PackStore.passages(lines: texts.count, links: links)
        sums[v].ms += Date().timeIntervalSince(t) * 1000
        sums[v].lines += texts.count
        sums[v].words += split.reduce(0) { $0 + $1.count }
        sums[v].sightings += all.runs.count
        sums[v].links += links.count
        sums[v].passages += passages.count
        var read = Set<Int>()
        for p in passages { for (a, b) in zip(p, p.dropFirst()) { read.insert(a << 32 | b) } }
        for l in links {
          if read.contains(l.upper << 32 | l.lower) { sums[v].framesKept += l.frames } else { sums[v].framesLeft += l.frames }
        }
        // (Each line's first sighting: how wide it is, in its heights.)
        var firstBox = [Int](repeating: 0, count: texts.count)
        var k = 0
        for (line, count) in all.counts.enumerated() {
          firstBox[line] = k
          k += count
        }
        for p in passages {
          sums[v].inPassages += p.count
          sums[v].kept += p.count - 1
          sums[v].wordsInPassages += p.reduce(0) { $0 + split[$1].count }
          sums[v].longest = max(sums[v].longest, p.count)
          for (a, b) in zip(p, p.dropFirst()) {
            if let c = texts[b].first(where: { $0.isLetter }), c.isLowercase, texts[b].first?.isLetter == true { sums[v].lowerStartsSmall += 1 }
            if let c = texts[a].last(where: { !$0.isWhitespace }), ".!?:;".contains(c) { sums[v].upperEndsSentence += 1 }
            if split[a].count <= 2 { sums[v].upperShort += 1 }
            // (Some seams kept, to ask whether their two words are ever together in a line.)
            if let last = split[a].last, let first = split[b].first, last.count > 1, first.count > 1, random.next(40) == 0 { sums[v].seams.append((last, first)) }
            if show > 0, random.next(300) == 0, firstBox[a] < boxes.count, boxes[firstBox[a]].h > 0 {
              let ratio = Double(boxes[firstBox[a]].w) / Double(boxes[firstBox[a]].h)
              let seam = "…" + String(texts[a].suffix(48)) + "  ⏎  " + String(texts[b].prefix(48)) + "…"
              if ratio < 8 { if sums[v].narrow.count < show * 3 { sums[v].narrow.append(seam) } } else if sums[v].wide.count < show * 3 { sums[v].wide.append(seam) }
            }
          }
          if show > 0, random.next(60) == 0, sums[v].shown.count < show {
            sums[v].shown.append(p.map { String(texts[$0].prefix(70)) }.joined(separator: "  ⏎  "))
          }
        }
      }
      // To compare with: two lines of the recording taken at random, and two words side by side in a line.
      for _ in 0..<2 where texts.count > 4 {
        let a = random.next(texts.count), b = random.next(texts.count)
        if a != b, let last = split[a].last, let first = split[b].first, last.count > 1, first.count > 1 { apart.append((last, first)) }
        let l = random.next(texts.count)
        if split[l].count >= 2 {
          let k = random.next(split[l].count - 1)
          if split[l][k].count > 1, split[l][k + 1].count > 1 { within.append((split[l][k], split[l][k + 1], texts[l])) }
        }
      }
    }
    // Whether two words are ever one after the other inside a line, anywhere in the library (in at least `least` lines).
    let parts = store.scalar("SELECT max(part) FROM parts")
    /// (`besides`: in a line that isn't this one, nor one that says the same.)
    func together(_ pair: (String, String), besides: String? = nil) -> Bool {
      for part in 0...parts {
        guard let s = try? store.prepared("SELECT rowid FROM line_fts_\(part) WHERE line_fts_\(part) MATCH ?1 LIMIT 6") else { continue }
        sqlite3_bind_text(s, 1, "\"\(pair.0) \(pair.1)\"", -1, PackStore.transient)
        var rows: [Int64] = []
        while sqlite3_step(s) == SQLITE_ROW { rows.append(sqlite3_column_int64(s, 0)) }
        sqlite3_reset(s)
        guard let besides else {
          if !rows.isEmpty { return true }
          continue
        }
        for row in rows {
          if let c = store.chunk(holding: row), c.chunk.line(Int(row - c.id)) != besides { return true }
        }
      }
      return false
    }
    func share(_ pairs: [(String, String)]) -> String {
      let some = Array(pairs.prefix(1500))
      guard !some.isEmpty else { return "none" }
      return String(format: "%.0f%% of %d", 100 * Double(some.filter { together($0) }.count) / Double(some.count), some.count)
    }
    print("\n\(sample.count) of \(places.count) recordings; two words found side by side inside some line of the library:")
    print("  the last word of one line and the first of another taken at random: \(share(apart))")
    let others = Array(within.prefix(1500))
    print(String(format: "  two words side by side in a line, in a line that says something else too: %.0f%% of %d",
                 100 * Double(others.filter { together(($0.0, $0.1), besides: $0.2) }.count) / Double(max(1, others.count)), others.count))
    for (v, variant) in variants.enumerated() {
      let s = sums[v]
      let per = { (n: Int) in 100 * Double(n) / Double(max(1, s.kept)) }
      print("\n\(variant.name):")
      print(String(format: "  %d lines, %d pairs seen one under the other; %d passages of %d lines in all (%.1f%% of lines, %.1f%% of words; %.1f lines each, the longest %d)",
                   s.lines, s.links, s.passages, s.inPassages, 100 * Double(s.inPassages) / Double(max(1, s.lines)),
                   100 * Double(s.wordsInPassages) / Double(max(1, s.words)), Double(s.inPassages) / Double(max(1, s.passages)), s.longest))
      print(String(format: "  of the %d line ends read across: the next line begins with a small letter %.0f%%; the line ends a sentence or clause %.0f%%; the line is a word or two %.0f%%",
                   s.kept, per(s.lowerStartsSmall), per(s.upperEndsSentence), per(s.upperShort)))
      print("  the word before a line end and the word after, side by side inside some line of the library: \(share(s.seams))")
      print(String(format: "  of the frames two lines were seen one under the other, %.0f%% are of line ends read across (a line has one next line)",
                   100 * Double(s.framesKept) / Double(max(1, s.framesKept + s.framesLeft))))
      print(String(format: "  worked out in %.2f ms a recording", s.ms / Double(max(1, sample.count))))
      for line in s.shown { print("    | " + line) }
      for line in s.narrow { print("    n " + line) }
      for line in s.wide { print("    w " + line) }
    }
  }

  private func megabytes(_ store: PackStore.Store, _ like: String) -> Double {
    Double(store.scalar("SELECT coalesce(sum(pgsize), 0) FROM dbstat WHERE name LIKE '\(like)' ESCAPE '\\'")) / 1_048_576
  }

  private func spread(_ ms: [Double]) -> String {
    let sorted = ms.sorted()
    guard !sorted.isEmpty else { return "none" }
    return String(format: "%.1f ms in the middle, %.1f at the 95th of a hundred, %.1f at most", sorted[sorted.count / 2], sorted[sorted.count * 95 / 100], sorted[sorted.count - 1])
  }

  /// A real library's copy in packs (OPTICON_BENCH_DIR): what its passages come to, and asking
  /// for phrases over line ends. Only reads.
  ///
  ///   OPTICON_BENCH_DIR=<a copy in packs> swift test -c release -Xswiftc -enable-testing --filter PassageProbe/testARealLibrarysPassages
  func testARealLibrarysPassages() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let every = env["OPTICON_LAB_EVERY"].flatMap(Int.init) ?? 8
    let path = dir + "/opticon.sqlite"
    let store = try PackStore.Store(path: path, readOnly: true)
    let places = store.numbering().places
    guard !places.isEmpty, store.scalar("SELECT count(*) FROM seg_passages") > 0 else { throw XCTSkip("the index in OPTICON_BENCH_DIR isn't in packs") }
    var chains = 0, lines = 0, words = 0, longest = 0, withAny = 0
    for place in places {
      let passages = store.passages(of: place.segment)
      if !passages.isEmpty { withAny += 1 }
      chains += passages.count
      for p in passages {
        lines += p.lines.count
        words += p.words.reduce(0, +)
        longest = max(longest, p.lines.count)
      }
    }
    let allLines = Int(store.scalar("SELECT sum(lines) FROM seg_lines"))
    print(String(format: "\n%d passages of %d lines (%.1f%% of the library's %d; %d words to the index; the longest %d lines) in %d of %d recordings",
                 chains, lines, 100 * Double(lines) / Double(max(1, allLines)), allLines, words, longest, withAny, places.count))
    let whole = Double(store.scalar("SELECT page_count * page_size FROM pragma_page_count, pragma_page_size")) / 1_048_576
    print(String(format: "  the passages' index %.1f MB, which lines they're made of %.1f MB; beside the lines' index %.1f MB, their text %.1f MB; the file %.1f MB",
                 megabytes(store, "passage\\_fts%"), megabytes(store, "seg\\_passages"), megabytes(store, "line\\_fts%"), megabytes(store, "seg\\_text"), whole))

    // Phrases over line ends: the last two words of one line of a passage and the first two of the next.
    let search = try PackStore.Search(path: path)
    var random = Random(state: 20261117)
    struct Seam {
      var phrase: String
      var segment: Int64
      var upper: Int, lower: Int
    }
    var seams: [Seam] = []
    let sample = stride(from: 0, to: places.count, by: every).map { places[$0] }
    for place in sample {
      let passages = store.passages(of: place.segment)
      guard !passages.isEmpty else { continue }
      let texts = store.text(from: place.first, lines: place.lines).map { String(decoding: $0, as: UTF8.self) }
      guard texts.count == place.lines else { continue }
      for p in passages {
        for (a, b) in zip(p.lines, p.lines.dropFirst()) where random.next(40) == 0 {
          let upper = Self.words(texts[a]), lower = Self.words(texts[b])
          guard upper.count >= 2, lower.count >= 2 else { continue }
          seams.append(Seam(phrase: "\"" + (upper.suffix(2) + lower.prefix(2)).joined(separator: " ") + "\"", segment: place.segment, upper: a, lower: b))
        }
      }
    }
    if seams.count > 2000 { seams = stride(from: 0, to: seams.count, by: seams.count / 2000).prefix(2000).map { seams[$0] } }
    _ = try? search.lines(matching: "\"warming up\"")
    _ = try? search.crossings(matching: "\"warming up\"")
    var inLines: [Double] = [], over: [Double] = []
    var whereMade = 0, alsoInALine = 0, crossingsFound = 0, elsewhere = 0, failed = 0
    var some: [PackStore.Crossing] = []
    for seam in seams {
      var t = Date()
      guard let lineHits = try? search.lines(matching: seam.phrase) else {
        failed += 1
        continue
      }
      inLines.append(Date().timeIntervalSince(t) * 1000)
      t = Date()
      let found = (try? search.crossings(matching: seam.phrase)) ?? []
      over.append(Date().timeIntervalSince(t) * 1000)
      if found.contains(where: { $0.segment == seam.segment && $0.lines == [seam.upper, seam.lower] }) { whereMade += 1 }
      if !lineHits.isEmpty { alsoInALine += 1 }
      crossingsFound += found.count
      if Set(found.map(\.segment)).count > 1 { elsewhere += 1 }
      if some.count < 400, let first = found.first { some.append(first) }
    }
    let n = max(1, seams.count - failed)
    print("\n\(seams.count - failed) phrases of four words over a line end (two before it, two after), from \(sample.count) recordings:")
    print(String(format: "  found over the line end they were taken from: %d (%.1f%%)", whereMade, 100 * Double(whereMade) / Double(n)))
    print(String(format: "  found inside one line too, somewhere in the library: %d (%.0f%%); only over line ends: %d (%.0f%%)",
                 alsoInALine, 100 * Double(alsoInALine) / Double(n), n - alsoInALine, 100 * Double(n - alsoInALine) / Double(n)))
    print(String(format: "  %.1f places over a line end each; in more than one recording %.0f%%", Double(crossingsFound) / Double(n), 100 * Double(elsewhere) / Double(n)))
    print("  asking the lines' index: \(spread(inLines))")
    print("  asking the passages' index: \(spread(over))")
    var t = Date()
    var frames = 0
    for crossing in some {
      if let bits = search.frames(of: crossing) { frames += PackStore.runs(bits, frames: bits.v.count * 64).count }
    }
    print(String(format: "  the frames a phrase is on screen, for %d of them: %.2f ms each (%d stretches)", some.count, Date().timeIntervalSince(t) * 1000 / Double(max(1, some.count)), frames))

    // Phrases of words that are everywhere, and a word alone (which is never over a line end).
    print("\nwords that are everywhere:")
    for q in ["\"of the\"", "\"in the\"", "\"to the\"", "\"for the\"", "\"this is a\"", "the", "\"pull request\"", "\"sign in\""] {
      t = Date()
      let lineHits = (try? search.lines(matching: q).count) ?? -1
      let a = Date().timeIntervalSince(t) * 1000
      t = Date()
      let found = (try? search.crossings(matching: q).count) ?? -1
      print(String(format: "  %@: %d lines in %.1f ms; %d places over a line end in %.1f ms", q, lineHits, a, found, Date().timeIntervalSince(t) * 1000))
    }
  }

  /// How many of the line ends that are a sentence's wrap passages join, by several rules. Which
  /// are isn't known, but the text says of some: a line with another near under it (anywhere
  /// under: no rule of passages asked), where the two words before the line's end and the two
  /// after are, somewhere else in the library, four words running inside one line. Of those,
  /// which each set of rules joins; and what it joins in all. Only reads.
  ///
  ///   OPTICON_BENCH_DIR=<a copy in packs> swift test -c release -Xswiftc -enable-testing --filter PassageProbe/testWhichWrapsPassagesJoin
  func testWhichWrapsPassagesJoin() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let every = env["OPTICON_LAB_EVERY"].flatMap(Int.init) ?? 16
    // (What's said is kept in a file too, if one's named: what's printed through `swift test` loses
    // a piece now and then when there's a great deal of it.)
    var said = ""
    func say(_ line: String) {
      print(line)
      said += line + "\n"
    }
    defer { if let report = env["OPTICON_LAB_REPORT"] { try? said.write(toFile: report, atomically: true, encoding: .utf8) } }
    let oneIn = env["OPTICON_LAB_ONE_IN"].flatMap(Int.init) ?? 25
    let show = env["OPTICON_LAB_SHOW"].flatMap(Int.init) ?? 0
    let store = try PackStore.Store(path: dir + "/opticon.sqlite", readOnly: true)
    let places = store.numbering().places
    guard !places.isEmpty else { throw XCTSkip("the index in OPTICON_BENCH_DIR isn't in packs") }
    let sample = stride(from: 0, to: places.count, by: every).map { places[$0] }
    typealias Rules = PackStore.PassageRules
    let variants: [(name: String, rules: Rules)] = [
      ("the same left edge, 0.7 of the lower's width, 8 heights wide", Rules(fill: 0.7, width: 8, indent: 0)),
      ("by place alone (the same left edge, any width, however narrow beside the lower)", Rules(fill: 0, width: 0, indent: 0)),
      ("by place, 2 heights wide", Rules(fill: 0, width: 2, indent: 0)),
      ("by place, or set in by up to 2 heights", Rules(fill: 0, width: 0, indent: 2)),
      ("as it is (the same left edge or set in by up to 2 heights, 2 heights wide)", Rules()),
      ("that, 0.5 of the lower's width", Rules(fill: 0.5)),
      ("as it is, or set in by up to 3 heights, or centred", Rules(indent: 3, centred: true)),
      ("that, a gap up to 1.3 heights", Rules(farthest: 1.3, indent: 3, centred: true)),
      ("that (a gap up to 0.9), text 1.4 times the size", Rules(size: 1.4, indent: 3, centred: true)),
      ("everything loose (any width, a gap up to 1.3, text 1.4 times the size)", Rules(farthest: 1.3, size: 1.4, width: 0, indent: 3, centred: true)),
    ]
    struct Seen {
      var line: Int
      var from: Int, to: Int
      var x: Int, y: Int, w: Int, h: Int
    }
    /// A line and one near under it: the four words over the line's end; which rules join the two
    /// lines (a bit each); and which join lines of the recording that say those four words over a
    /// line end (these two, or others that read the same there: a line is often read several ways).
    /// `[0]`: by chains alone; `[1]`: each line's likeliest next also read on to, though that
    /// line's likeliest line before is another; `[2]`: and its likeliest line before read on from.
    /// `fails`: which of the first rules and of the last the two don't meet, where they come nearest to.
    struct Pair {
      var phrase: String
      var joined: Int
      var said: [Int]
      var fails: [Int]
      var text: String
    }
    var pairs: [Pair] = [], apart: [String] = []
    var random = Random(state: 20261117)
    var looseTotal = 0, allLines = 0, allWords = 0
    var ms = [Double](repeating: 0, count: variants.count)
    var inPassages = [Int](repeating: 0, count: variants.count), wordsIn = inPassages, joins = inPassages
    /// Words in passages' documents (a line read on to from two others is in two), and line ends, by `[mode][rules]`.
    var wordsBy = [[Int]](repeating: [Int](repeating: 0, count: variants.count), count: 3), endsBy = wordsBy
    func fails(_ a: Seen, _ b: Seen, _ rules: Rules) -> Int {
      let edge = max(1, Int(rules.edge * 52428))
      let gap = b.y - (a.y + a.h)
      var out = 0
      let apart = abs(b.x - a.x)
      var aligned = apart <= edge
      if !aligned, rules.indent > 0, Double(apart) <= rules.indent * Double(min(a.h, b.h)) {
        aligned = Double(min(a.x + a.w, b.x + b.w) - max(a.x, b.x)) >= rules.over * Double(min(a.w, b.w))
      }
      if !aligned, rules.centred { aligned = abs((2 * a.x + a.w) - (2 * b.x + b.w)) <= 4 * edge }
      if !aligned { out |= 1 }
      if gap < Int(rules.closest * Double(a.h)) || gap > Int(rules.farthest * Double(a.h)) { out |= 2 }
      if Double(max(a.h, b.h)) > rules.size * Double(min(a.h, b.h)) { out |= 4 }
      if Double(a.w) < rules.fill * Double(b.w) { out |= 8 }
      if rules.width > 0, Double(a.w) < rules.width * Double(a.h) { out |= 16 }
      return out
    }
    for place in sample {
      let texts = store.text(from: place.first, lines: place.lines).map { String(decoding: $0, as: UTF8.self) }
      guard texts.count == place.lines, let table = store.runs(of: place.segment), let packed = store.boxes(of: place.segment) else { continue }
      let all = table.all()
      let boxes = PackStore.boxes(packed, counts: all.counts)
      let split = texts.map(Self.words)
      allLines += texts.count
      allWords += split.reduce(0) { $0 + $1.count }
      var joined: [Int: Int] = [:]
      /// The four words over each line end read across, by mode: which rules read across it.
      var said = [[String: Int]](repeating: [:], count: 3)
      func four(_ a: Int, _ b: Int) -> String? {
        split[a].count >= 2 && split[b].count >= 2 ? (split[a].suffix(2) + split[b].prefix(2)).joined(separator: " ") : nil
      }
      for (v, variant) in variants.enumerated() {
        let t = Date()
        let links = PackStore.links(counts: all.counts, runs: all.runs, boxes: boxes, rules: variant.rules)
        let passages = PackStore.passages(lines: texts.count, links: links)
        ms[v] += Date().timeIntervalSince(t) * 1000
        for p in passages {
          inPassages[v] += p.count
          joins[v] += p.count - 1
          wordsIn[v] += p.reduce(0) { $0 + split[$1].count }
          for (a, b) in zip(p, p.dropFirst()) { joined[a << 32 | b, default: 0] |= 1 << v }
        }
        // Read on to a line's likeliest next and from its likeliest line before, whether or not the other agrees.
        let (under, above) = PackStore.nearest(lines: texts.count, links: links)
        var inSome = [Bool](repeating: false, count: texts.count)
        for p in passages { for line in p { inSome[line] = true } }
        for mode in 0..<3 { wordsBy[mode][v] += passages.reduce(0) { $0 + $1.reduce(0) { $0 + split[$1].count } } }
        for a in 0..<texts.count where under[a] >= 0 {
          let b = under[a], mutual = above[b] == a
          if let f = four(a, b) { for mode in 0..<3 where mutual || mode >= 1 { said[mode][f, default: 0] |= 1 << v } }
          for mode in 0..<3 where mutual || mode >= 1 { endsBy[mode][v] += 1 }
          // (A tail: the next line's words in this line's document too, and this line's own if it wasn't in one.)
          if !mutual { for mode in 1..<3 { wordsBy[mode][v] += split[b].count + (inSome[a] ? 0 : split[a].count) } }
        }
        for b in 0..<texts.count where above[b] >= 0 && under[above[b]] != b {
          let a = above[b]
          if let f = four(a, b) { said[2][f, default: 0] |= 1 << v }
          endsBy[2][v] += 1
          wordsBy[2][v] += split[a].count + (inSome[b] || under[b] >= 0 ? 0 : split[b].count)
        }
      }
      var seen: [Seen] = []
      var at = 0
      for (line, count) in all.counts.enumerated() {
        for k in at..<(at + count) where k < boxes.count && k < all.runs.count {
          seen.append(Seen(line: line, from: all.runs[k].f0, to: all.runs[k].f0 + all.runs[k].n, x: Int(boxes[k].x), y: Int(boxes[k].y), w: Int(boxes[k].w), h: Int(boxes[k].h)))
        }
        at += count
      }
      seen.sort { $0.y < $1.y }
      // Each pair of lines seen one near under the other (from half a height over its foot to two and a half under, and over it at all).
      var loose: [Int: [Int]] = [:]
      let first = variants[0].rules, last = variants[variants.count - 1].rules
      var low = 0
      for a in seen where a.h > 0 {
        let top = a.y + a.h - a.h / 2, bottom = a.y + a.h + a.h * 5 / 2
        while low < seen.count, seen[low].y < top { low += 1 }
        var i = low
        while i < seen.count, seen[i].y <= bottom {
          let b = seen[i]
          i += 1
          guard b.line != a.line, b.h > 0, b.x < a.x + a.w, a.x < b.x + b.w, min(a.to, b.to) > max(a.from, b.from) else { continue }
          let key = a.line << 32 | b.line
          let now = [fails(a, b, first), fails(a, b, last)]
          if let known = loose[key] {
            loose[key] = [known[0].nonzeroBitCount <= now[0].nonzeroBitCount ? known[0] : now[0], known[1].nonzeroBitCount <= now[1].nonzeroBitCount ? known[1] : now[1]]
          } else {
            loose[key] = now
          }
        }
      }
      looseTotal += loose.count
      for (key, failing) in loose.sorted(by: { $0.key < $1.key }) where random.next(oneIn) == 0 {
        guard let f = four(key >> 32, key & 0xffff_ffff) else { continue }
        pairs.append(Pair(phrase: "\"" + f + "\"", joined: joined[key] ?? 0, said: said.map { $0[f] ?? 0 }, fails: failing,
                          text: "…" + String(texts[key >> 32].suffix(44)) + "  ⏎  " + String(texts[key & 0xffff_ffff].prefix(44)) + "…"))
      }
      // To compare with: two of the recording's lines taken at random.
      for _ in 0..<4 where texts.count > 4 {
        let a = random.next(texts.count), b = random.next(texts.count)
        if a != b, split[a].count >= 2, split[b].count >= 2 { apart.append("\"" + (split[a].suffix(2) + split[b].prefix(2)).joined(separator: " ") + "\"") }
      }
    }
    let parts = store.scalar("SELECT max(part) FROM parts")
    func inALine(_ phrase: String) -> Bool {
      for part in 0...parts {
        guard let s = try? store.prepared("SELECT rowid FROM line_fts_\(part) WHERE line_fts_\(part) MATCH ?1 LIMIT 1") else { continue }
        sqlite3_bind_text(s, 1, phrase, -1, PackStore.transient)
        let found = sqlite3_step(s) == SQLITE_ROW
        sqlite3_reset(s)
        if found { return true }
      }
      return false
    }
    let t = Date()
    let chance = Array(apart.prefix(3000))
    let byChance = chance.filter(inALine).count
    let borne = pairs.map { inALine($0.phrase) }
    let wraps = zip(pairs, borne).filter { $0.1 }.map(\.0)
    say("\n\(sample.count) of \(places.count) recordings (\(allLines) lines): \(looseTotal) pairs of lines seen one near under the other, \(pairs.count) of them looked at (asked in \(Int(Date().timeIntervalSince(t))) s)")
    say(String(format: "  two lines taken at random whose four words are inside a line somewhere: %d of %d (%.1f%%)", byChance, chance.count, 100 * Double(byChance) / Double(max(1, chance.count))))
    say(String(format: "  a line and one near under it whose four words are: %d of %d (%.1f%%): wraps, by what the text says", wraps.count, pairs.count, 100 * Double(wraps.count) / Double(max(1, pairs.count))))
    for (v, variant) in variants.enumerated() {
      let joined = wraps.filter { $0.joined & 1 << v != 0 }.count
      let looked = zip(pairs, borne).filter { $0.0.joined & 1 << v != 0 }
      say("\n\(variant.name):")
      say(String(format: "  joins %d of the %d wraps (%.0f%%)", joined, wraps.count, 100 * Double(joined) / Double(max(1, wraps.count))))
      for (mode, name) in ["by chains", "and on to each line's likeliest next", "and from its likeliest line before"].enumerated() {
        let found = wraps.filter { $0.said[mode] & 1 << v != 0 }.count
        let all = zip(pairs, borne).filter { $0.0.said[mode] & 1 << v != 0 }
        say(String(format: "  %@: the wrap's four words are over a line end read across for %d (%.0f%%); %d line ends, %.1f%% of words in documents; borne out %.0f%% of %d",
                   name, found, 100 * Double(found) / Double(max(1, wraps.count)), endsBy[mode][v], 100 * Double(wordsBy[mode][v]) / Double(max(1, allWords)),
                   100 * Double(all.filter(\.1).count) / Double(max(1, all.count)), all.count))
      }
      if v == 0 || v == variants.count - 1 {
        // Of the wraps whose words aren't found even so: which rules the two lines don't meet.
        let k = v == 0 ? 0 : 1
        let lost = wraps.filter { $0.said[2] & 1 << v == 0 }
        let n = Double(max(1, wraps.count))
        say(String(format: "  not found either way: %d (%.0f%%); of them, meeting every rule (other lines were likelier for both): %d (%.0f%%)",
                   lost.count, 100 * Double(lost.count) / n, lost.filter { $0.fails[k] == 0 }.count, 100 * Double(lost.filter { $0.fails[k] == 0 }.count) / n))
        for (i, name) in ["the left edges (or what's allowed in their place)", "the gap between them", "the size of the text", "the upper line narrow beside the lower", "the upper line's width in heights"].enumerated() {
          let alone = lost.filter { $0.fails[k] == 1 << i }.count, among = lost.filter { $0.fails[k] & 1 << i != 0 }.count
          say(String(format: "    for %@: %d (%.0f%%) for that alone, %d (%.0f%%) with others", name, alone, 100 * Double(alone) / n, among, 100 * Double(among) / n))
        }
      }
      say(String(format: "  %d line ends joined in all, %.1f%% of lines and %.1f%% of words in passages; of the %d joined among those looked at, the text bears out %.0f%%",
                   joins[v], 100 * Double(inPassages[v]) / Double(max(1, allLines)), 100 * Double(wordsIn[v]) / Double(max(1, allWords)),
                   looked.count, 100 * Double(looked.filter(\.1).count) / Double(max(1, looked.count))))
      say(String(format: "  worked out in %.2f ms a recording", ms[v] / Double(max(1, sample.count))))
    }
    if show > 0 {
      // To be looked at (they're what was on screen): wraps the last rules join and the first don't, and what they join that the text doesn't bear out.
      let last = variants.count - 1
      say("\nwraps only the loosest rules join:")
      for p in wraps.filter({ $0.joined & 1 == 0 && $0.joined & 1 << last != 0 }).prefix(show) { say("    + " + p.text) }
      say("\nwraps none join:")
      for p in wraps.filter({ $0.said[2] == 0 }).prefix(show) { say("    - " + p.text) }
      say("\nwraps the first rules don't find, that meet every one of them:")
      for p in wraps.filter({ $0.said[2] & 1 == 0 && $0.fails[0] == 0 }).prefix(show) { say("    = " + p.text) }
      say("\njoined by the loosest alone, not borne out:")
      for (p, _) in zip(pairs, borne).filter({ !$0.1 && $0.0.joined & 1 == 0 && $0.0.joined & 1 << last != 0 }).prefix(show) { say("    ? " + p.text) }
    }
  }

  /// A real library's copy in packs (OPTICON_BENCH_DIR): what its index takes; whether what's
  /// asked finds a recording's lines as FTS5 does asked of each of them alone (a line of a
  /// passage is to be found by what it would be were it a document of its own; a phrase finds
  /// more: what's over line ends); and how long asking the whole library takes. Only reads.
  ///
  ///   OPTICON_BENCH_DIR=<a copy in packs> swift test -c release -Xswiftc -enable-testing --filter PassageProbe/testPassagesAnswerAsLinesAloneWould
  func testPassagesAnswerAsLinesAloneWould() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_BENCH_DIR"] else { throw XCTSkip("set OPTICON_BENCH_DIR") }
    let every = env["OPTICON_LAB_EVERY"].flatMap(Int.init) ?? 64
    let show = env["OPTICON_LAB_SHOW"] != nil
    // (Kept in a file as it's said, if one's named: something asked may take long, and what came before is to be read meanwhile.)
    var said = ""
    func say(_ line: String) {
      print(line)
      said += line + "\n"
      if let report = env["OPTICON_LAB_REPORT"] { try? said.write(toFile: report, atomically: true, encoding: .utf8) }
    }
    let search = try PackStore.Search(path: dir + "/opticon.sqlite")
    let store = try PackStore.Store(path: dir + "/opticon.sqlite", readOnly: true)
    let places = search.numbering.places
    guard !places.isEmpty else { throw XCTSkip("the index in OPTICON_BENCH_DIR isn't in packs") }
    say(String(format: "the lines' index %.1f MB, the passages' %.1f MB, where they are %.1f MB (the three %.1f MB); text %.1f MB; the file %.1f MB",
               megabytes(store, "line\\_fts%"), megabytes(store, "passage\\_fts%"), megabytes(store, "seg\\_passages"),
               megabytes(store, "line\\_fts%") + megabytes(store, "passage\\_fts%") + megabytes(store, "seg\\_passages"), megabytes(store, "seg\\_text"),
               Double(store.scalar("SELECT page_count * page_size FROM pragma_page_count, pragma_page_size")) / 1_048_576))
    var chains = 0, inChains = 0
    for place in places {
      for p in store.passages(of: place.segment) {
        chains += 1
        inChains += p.lines.count
      }
    }
    say("\(chains) passages of \(inChains) lines, of \(places.reduce(0) { $0 + $1.lines }) lines in \(places.count) recordings")

    // Things to ask, made of the library's own words: each with the recording its words are from.
    var random = Random(state: 20261117)
    typealias Line = (words: [String], place: PackStore.Place)
    var lines: [Line] = []
    var texts: [Int64: [[UInt8]]] = [:]
    for place in stride(from: 0, to: places.count, by: every).map({ places[$0] }) {
      let all = store.text(from: place.first, lines: place.lines)
      texts[place.segment] = all
      for _ in 0..<8 where !all.isEmpty {
        let words = Self.words(String(decoding: all[random.next(all.count)], as: UTF8.self)).filter { $0.count > 1 }
        if words.count >= 3 { lines.append((words, place)) }
      }
    }
    func q(_ word: String) -> String { "\"" + word + "\"" }
    func line() -> Line { lines[random.next(lines.count)] }
    func word(_ of: [String]) -> String { of[random.next(of.count)] }
    let common = ["the", "of", "to", "a", "in", "and", "is", "for", "on", "it"]
    typealias Asked = (expression: String, place: PackStore.Place)
    /// (name, what's asked, whether a phrase of several words is in it: then more may be found, over line ends)
    var asked: [(name: String, expressions: [Asked], phrases: Bool)] = []
    asked.append(("a word that's everywhere", common.map { (q($0), line().place) }, false))
    asked.append(("a word", (0..<300).map { _ in let l = line(); return (q(word(l.words)), l.place) }, false))
    asked.append(("the start of a word", (0..<100).map { _ in let l = line(); return (q(String(word(l.words).prefix(3))) + "*", l.place) }, false))
    asked.append(("two words of a line, both", (0..<200).map { _ in let l = line(); return (q(word(l.words)) + " AND " + q(word(l.words)), l.place) }, false))
    asked.append(("two words everywhere, both", (0..<20).map { _ in (q(word(common)) + " " + q(word(common)), line().place) }, false))
    asked.append(("two words of different lines, both", (0..<100).map { _ in let l = line(); return (q(word(l.words)) + " " + q(word(line().words)), l.place) }, false))
    asked.append(("either of two words", (0..<100).map { _ in let l = line(); return (q(word(l.words)) + " OR " + q(word(line().words)), l.place) }, false))
    asked.append(("a word and not another of its line", (0..<100).map { _ in let l = line(); return (q(word(l.words)) + " NOT " + q(word(l.words)), l.place) }, false))
    asked.append(("a word and not another", (0..<50).map { _ in let l = line(); return (q(word(l.words)) + " NOT " + q(word(line().words)), l.place) }, false))
    asked.append(("two words of a line near each other", (0..<100).map { _ in let l = line(); return ("NEAR(" + q(word(l.words)) + " " + q(word(l.words)) + ", 3)", l.place) }, false))
    asked.append(("a line's first word, as its first", (0..<100).map { _ in let l = line(); return ("^" + q(l.words[0]), l.place) }, false))
    asked.append(("either of two words, and a third", (0..<50).map { _ in let l = line(); return ("(" + q(word(l.words)) + " OR " + q(word(line().words)) + ") AND " + q(word(l.words)), l.place) }, false))
    asked.append(("two words running in a line", (0..<300).map { _ in let l = line(), k = random.next(l.words.count - 1); return ("\"" + l.words[k] + " " + l.words[k + 1] + "\"", l.place) }, true))
    asked.append(("three words running in a line", (0..<200).map { _ in let l = line(), k = random.next(l.words.count - 2); return ("\"" + l.words[k] + " " + l.words[k + 1] + " " + l.words[k + 2] + "\"", l.place) }, true))
    asked.append(("two words running, and another of the line", (0..<100).map { _ in let l = line(), k = random.next(l.words.count - 1); return ("\"" + l.words[k] + " " + l.words[k + 1] + "\" AND " + q(word(l.words)), l.place) }, true))
    asked.append(("two words running, and not another", (0..<50).map { _ in let l = line(), k = random.next(l.words.count - 1); return ("\"" + l.words[k] + " " + l.words[k + 1] + "\" NOT " + q(word(line().words)), l.place) }, true))
    _ = try? search.lines(matching: "\"warming\"")
    say("\nasked (ms for the whole library; lines found; in the recording its words are from, against what FTS5 says of each line alone):")
    var wrong: [Asked] = []
    for kind in asked where env["OPTICON_LAB_ONLY"].map({ kind.name.contains($0) }) ?? true {
      var ms = 0.0, found = 0, differ = 0, more = 0, failed = 0, worst = 0.0
      for one in kind.expressions {
        let t = Date()
        let all = try? search.lines(matching: one.expression)
        let took = Date().timeIntervalSince(t) * 1000
        ms += took
        worst = max(worst, took)
        // In one recording: its lines that match, and the lines FTS5 says match, each asked alone.
        let place = one.place
        guard let all, let inRecording = try? search.lines(matching: one.expression, among: place.first...(place.first + Int64(place.lines) - 1)),
          let alone = try? store.judge(one.expression, texts[place.segment] ?? []).get() else {
          failed += 1
          continue
        }
        found += all.count
        let got = Set(inRecording.map { Int($0 - place.first) }), expected = Set(alone.indices.filter { alone[$0] })
        if kind.phrases {
          // (More may be found: nothing a line has alone is lost.)
          if !expected.isSubset(of: got) {
            differ += 1
            wrong.append(one)
          } else if got.count > expected.count {
            more += 1
          }
        } else if got != expected {
          differ += 1
          wrong.append(one)
        }
      }
      let n = Double(max(1, kind.expressions.count))
      say(String(format: "  %-44@ %7.2f ms each (the longest %.1f); %d lines; %@%@", kind.name as NSString, ms / n, worst, found,
                 kind.phrases ? "\(more) of \(kind.expressions.count) found more over line ends, \(differ) lost lines" : "\(differ) of \(kind.expressions.count) differ",
                 failed > 0 ? "; \(failed) couldn't be asked" : ""))
    }
    XCTAssertTrue(wrong.isEmpty, "\(wrong.count) asked found other lines than they should")
    if show {
      // To be looked at (they're what was on screen): what was asked, and of which recording.
      for one in wrong.prefix(20) { say("    ! \(one.expression) in recording \(one.place.segment); asked as \(PackStore.ask(for: one.expression))") }
    }

    // The app's own search: the frames every word is on screen at once.
    search.small = Set(common)
    var queries: [String] = []
    for _ in 0..<60 { queries.append(word(line().words)) }
    for _ in 0..<60 { let l = line(); queries.append(word(l.words) + " " + word(l.words)) }
    for _ in 0..<30 { queries.append(word(line().words) + " " + word(line().words)) }
    for _ in 0..<20 { queries.append(word(common) + " " + word(line().words)) }
    for _ in 0..<10 { queries.append(word(common) + " " + word(common) + " " + word(common)) }
    var ms = 0.0, stretches = 0, worst = 0.0
    for query in queries {
      let t = Date()
      let frames = search.bits(query)
      let took = Date().timeIntervalSince(t) * 1000
      ms += took
      worst = max(worst, took)
      stretches += search.stretches(of: frames).count
    }
    say(String(format: "\nthe app's search, %d queries (%d stretches found): %.1f ms each (the longest %.0f)", queries.count, stretches, ms / Double(queries.count), worst))
  }

  /// Asks a copy in packs the same thing over and over, for a process to be sampled while it
  /// does (where the time goes), and says how long each asking took.
  ///
  ///   OPTICON_BENCH_DIR=<a copy in packs> OPTICON_LAB_ASK='"the"' OPTICON_LAB_SECONDS=8 swift test -c release -Xswiftc -enable-testing --filter PassageProbe/testAskingOverAndOver
  func testAskingOverAndOver() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_BENCH_DIR"], let asked = env["OPTICON_LAB_ASK"] else { throw XCTSkip("set OPTICON_BENCH_DIR and OPTICON_LAB_ASK") }
    let seconds = env["OPTICON_LAB_SECONDS"].flatMap(Double.init) ?? 8
    let search = try PackStore.Search(path: dir + "/opticon.sqlite")
    _ = try search.lines(matching: asked)
    let started = Date()
    var times: [Double] = [], lines = 0
    while Date().timeIntervalSince(started) < seconds {
      let t = Date()
      lines = try search.lines(matching: asked).count
      times.append(Date().timeIntervalSince(t) * 1000)
    }
    times.sort()
    print(String(format: "%@: %d lines; asked %d times, %.2f ms in the middle, %.2f at best", asked, lines, times.count, times[times.count / 2], times[0]))
  }
}
