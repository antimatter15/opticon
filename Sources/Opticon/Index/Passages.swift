import Foundation
import SQLite3

/// Passages: the lines of a recording that read on from one another down a block of text, so
/// that a sentence the screen wrapped can be found whole. Made as a recording is sealed.
///
/// The text on screen is kept a line at a time (a line is what stays the same as a page scrolls;
/// PackStore.swift), and a line is where the window's width happened to break a sentence: a
/// phrase with a line's end in it is in no line. Which line follows which isn't in what was read:
/// it's worked out here, when a recording is sealed, from where the lines were. Two lines are
/// linked when one was seen right under the other (the same left edge, or set in a little; the
/// same size of text; less than a line's height between them) on the same frames; a line's
/// successor is the line most often right under it, if it's also the line most often right above
/// that one; and a passage is a chain of such links. A paragraph that was never on screen whole
/// (it scrolled past) is one passage all the same: each link was seen.
///
/// A sealed recording has each passage's lines one after another, in the order
/// they're read (so the text of a recording reads on, and a passage is a stretch of line
/// numbers). A passage is indexed whole: one document of `passage_fts_<part>` (its lines one
/// after another, numbered as its first line is), and its lines aren't in the lines' index too:
/// each line of a recording is in the index once, alone or with the lines it's read with.
/// `seg_passages` says where a recording's passages begin and how many words each of their lines
/// is, so what's found in one is known to be on these lines. Asked for a word or a phrase, a
/// passage answers with the lines it's on (a phrase over a line's end: the lines it's over);
/// asked for more (AND, NOT, NEAR), with the lines that match as lines do, or that a phrase is
/// over and that match read as one line (`PackStore.PassageQuery`). So a search finds in a
/// passage's lines what it would had each been indexed alone, and what's over their ends besides.
///
/// What's wrong with it, and can't be told from places alone: stacked things that aren't prose
/// (a list's items, a table's rows, lines of code) chain too. That costs room, not much else: a
/// phrase is seldom the end of one row and the start of the next. And a line that's read several
/// ways (it's being typed, or read wrongly now and then) is in a chain by one of them.
///
/// On a library of 17,073 recordings (2.35M frames, 23.6M lines), by the rules as they are:
/// 2.30M passages of 6.99M lines (30% of lines, 42% of words). Sealed with them, the lines' index
/// is 259 MB, the passages' 160 MB and where they are 14 MB: 432 MB where the lines' index alone
/// was 413 (the file 1,355 MB for 1,340: a hundredth more; the text and the boxes are a little
/// smaller for being in reading order), and sealing the library takes some 200 s for 161. (Set
/// beside the same library sealed without them, which could be done while this was being tried.)
/// That copy, asked the same 1,330 things that have no phrase (words, starts of
/// words, AND, OR, NOT, NEAR, `^`), finds as many lines of each recording on the same frames
/// every time, and the app's search the same frames; of 650 phrases, 129 find more with
/// passages (what's over line ends) and none less.
///
/// What it costs is time, where the words asked for are in passages: which line each is on has
/// to be read from the passage, where a line indexed alone is its own answer. In milliseconds,
/// without passages and with: a word that's everywhere 12 and 24 ("the": 17 and 32); a word 3.2
/// and 5.6; two words of a line 2.2 and 3.0; a phrase 1.6 and 1.9; a word and not another 2.8
/// and 5.5; `^word` 2.1 and 4.0. What's asked of each line again is the slow part still: NEAR
/// 3.1 and 37, `(a OR b) AND c` 2.5 and 27 (a third of a second, and nearly one, at worst: for
/// words that are everywhere). The app's search (frames, for a query of a word or a few, many
/// of them common) 27 and 41; its 84 timed searches whole, 12.8 s and 13.9. From a terminal, a
/// statement for a word few lines have takes 1 ms longer, for "error" 5, for "the" 15.
///
/// (How the time was got down from 63 ms for a word that's everywhere: what's done with a
/// matching passage is done inside the statement (`passage_each`), not on its rows as they come
/// back; where passages are is read forwards, a recording after another, not looked up for each
/// (Apple's SQLite makes two system calls each time a statement is begun again); a passage that
/// isn't wanted is passed in a step (its lines' words are a byte each); and what's in hand as
/// rows come is in memory of its own, where it isn't checked each time it's touched.)
///
/// (Tried first: every line in the lines' index as well, and passages in theirs besides. Nothing
/// was slower but a phrase, by a millisecond or two, and the file was 188 MB larger, not 15.)
///
/// Which rules to link by was tried against the line ends the text itself says are wraps: the
/// two words before the end and the two after are, somewhere else in the library, four words
/// running in one line (2,550 such, of 66,505 pairs of lines looked at in a sixteenth of the
/// recordings; of lines taken at random, 0.5%). They aren't all the wraps there are, and lean
/// to what's shown in more than one place (titles, code); found: the same four words are over a
/// line end some passage of the recording reads across. The words in passages are what the
/// index's size goes by.
///
///   the same left edge, the upper line 0.7 of the lower's width and 8 heights wide   39% found, 26% of words
///   the same left edge                                                               56%, 37%
///   that, or set in by up to 2 heights, and 2 heights wide (as it is)                61%, 42%
///   that, or centred, a gap up to 1.3 heights, text 1.4 times the size, any width    66%, 51%
///
/// Reading on to a line's likeliest next when that line's likeliest line before is another (and
/// the other way) finds 78% by the loosest rules, with 93% of words in documents: not worth it.
/// What the loosest still leave out is mostly a wider gap between the lines than 1.3 heights, or
/// left edges further apart; and what was never seen one under the other can't be linked at all.
extension PackStore {
  struct PassageRules {
    /// The lower line's left edge is within this much of the upper's (of the screen's width).
    var edge = 0.006
    /// The gap between them, in the upper line's heights: from this (overlapping a little) to this.
    var closest = -0.35, farthest = 0.9
    /// One line's height at most this many times the other's (the same size of text).
    var size = 1.25
    /// The upper line is at least this much of the lower's width (a line that wraps fills its
    /// block). 0: whatever its width: a third of the wraps there are to find are left out by 0.7.
    var fill = 0.0
    /// The upper line is at least this many of its own heights wide (of the screen's width, to
    /// its height of the screen's height): a number in a margin isn't a line that wrapped. 0: any.
    var width = 2.0
    /// Or the lower line's left edge is up to this many heights from the upper's (a list item's
    /// first line begins at its bullet, a paragraph's is set in), if one of the two is over the
    /// other for at least `over` of the narrower's width. 0: the same left edge only.
    var indent = 2.0
    var over = 0.6
    /// Or their middles are within `edge` of each other, twice over (text that's centred).
    var centred = false
  }

  /// One line seen right under another: for how many frames, and the smallest gap between them
  /// (in the steps boxes are kept in).
  struct Link {
    var upper: Int, lower: Int
    var frames: Int
    var gap: Int
  }

  /// Every pair of lines seen one right under the other. `counts[i]` sightings of line i, their
  /// runs of frames and boxes one after another (as a recording's parts have them).
  static func links(counts: [Int], runs: [(f0: Int, n: Int)], boxes: [(x: UInt16, y: UInt16, w: UInt16, h: UInt16)],
                    rules: PassageRules = PassageRules()) -> [Link] {
    struct Seen {
      var line: Int
      var from: Int, to: Int  // frames: from, up to but not `to`
      var x: Int, y: Int, w: Int, h: Int
    }
    var seen: [Seen] = []
    seen.reserveCapacity(runs.count)
    var at = 0
    for (line, count) in counts.enumerated() {
      for k in at..<(at + count) where k < boxes.count {
        seen.append(Seen(line: line, from: runs[k].f0, to: runs[k].f0 + runs[k].n, x: Int(boxes[k].x), y: Int(boxes[k].y), w: Int(boxes[k].w), h: Int(boxes[k].h)))
      }
      at += count
    }
    // (A box's 65,536 steps are the screen and a quarter: 52,428 to the screen's width or height.)
    let edge = max(1, Int(rules.edge * 52428))
    // By how far down they begin: what's right under a line begins in a narrow band below it.
    let order = seen.indices.sorted { (seen[$0].y, $0) < (seen[$1].y, $1) }
    let tops = order.map { seen[$0].y }
    var found: [Int: (frames: Int, gap: Int)] = [:]
    for a in seen where a.h > 0 && (rules.width <= 0 || Double(a.w) >= rules.width * Double(a.h)) {
      let nearest = Int(rules.closest * Double(a.h)), farthest = Int(rules.farthest * Double(a.h))
      let from = a.y + a.h + nearest, to = a.y + a.h + farthest
      var low = 0, high = tops.count
      while low < high {
        let mid = (low + high) / 2
        if tops[mid] < from { low = mid + 1 } else { high = mid }
      }
      while low < tops.count, tops[low] <= to {
        let b = seen[order[low]]
        low += 1
        let together = min(a.to, b.to) - max(a.from, b.from)
        guard together > 0, b.line != a.line, b.h > 0 else { continue }
        let apart = abs(b.x - a.x)
        var aligned = apart <= edge
        if !aligned, rules.indent > 0, Double(apart) <= rules.indent * Double(min(a.h, b.h)) {
          aligned = Double(min(a.x + a.w, b.x + b.w) - max(a.x, b.x)) >= rules.over * Double(min(a.w, b.w))
        }
        if !aligned, rules.centred { aligned = abs((2 * a.x + a.w) - (2 * b.x + b.w)) <= 4 * edge }
        guard aligned else { continue }
        guard Double(max(a.h, b.h)) <= rules.size * Double(min(a.h, b.h)) else { continue }
        guard Double(a.w) >= rules.fill * Double(b.w) else { continue }
        let gap = b.y - (a.y + a.h)
        let key = a.line << 32 | b.line
        if let known = found[key] {
          found[key] = (known.frames + together, min(known.gap, gap))
        } else {
          found[key] = (together, gap)
        }
      }
    }
    return found.map { Link(upper: $0.key >> 32, lower: $0.key & 0xffff_ffff, frames: $0.value.frames, gap: $0.value.gap) }
      .sorted { ($0.upper, $0.lower) < ($1.upper, $1.lower) }
  }

  /// For each of `lines` lines, the line most often seen right under it (the closer, of two as
  /// often) and the one most often right above it; -1: none.
  static func nearest(lines: Int, links: [Link]) -> (under: [Int], above: [Int]) {
    var under = [Int](repeating: -1, count: lines), above = [Int](repeating: -1, count: lines)
    var underBest = [(frames: Int, gap: Int)](repeating: (0, 0), count: lines), aboveBest = underBest
    func better(_ l: Link, than best: (frames: Int, gap: Int), taken: Bool) -> Bool {
      !taken || l.frames > best.frames || (l.frames == best.frames && l.gap < best.gap)
    }
    for l in links where l.upper < lines && l.lower < lines {
      if better(l, than: underBest[l.upper], taken: under[l.upper] >= 0) {
        under[l.upper] = l.lower
        underBest[l.upper] = (l.frames, l.gap)
      }
      if better(l, than: aboveBest[l.lower], taken: above[l.lower] >= 0) {
        above[l.lower] = l.upper
        aboveBest[l.lower] = (l.frames, l.gap)
      }
    }
    return (under, above)
  }

  /// The passages links make of `lines` lines: each a chain of two lines or more, in reading
  /// order; a line is in one at most. A link holds if the lower line is the one most often right
  /// under the upper (the closer, of two as often) and the upper the one most often right above it.
  static func passages(lines: Int, links: [Link]) -> [[Int]] {
    let (under, above) = nearest(lines: lines, links: links)
    func next(_ line: Int) -> Int? {
      let n = under[line]
      return n >= 0 && above[n] == line ? n : nil
    }
    var out: [[Int]] = []
    var used = [Bool](repeating: false, count: lines)
    for first in 0..<lines where !used[first] {
      // (A chain begins at a line that isn't the next of another.)
      if above[first] >= 0, next(above[first]) == first { continue }
      var chain = [first]
      used[first] = true
      while let n = next(chain[chain.count - 1]), !used[n] {
        chain.append(n)
        used[n] = true
      }
      if chain.count > 1 { out.append(chain) }
    }
    return out
  }
}

// MARK: Asking the passages

extension PackStore {
  /// A phrase found in a passage over the end of a line: which recording, and the lines it's on
  /// (their places among the recording's lines, in reading order).
  struct Crossing: Equatable {
    var segment: Int64
    /// The number of the recording's first line in the index.
    var first: Int64
    var lines: [Int]
  }

  /// What a connection's `passage_each` hands each passage a query matches to, while a query is
  /// being asked (FTS5 says where a query's phrases are in a row only to a function of its own
  /// kind, from inside the statement: so what's to be done with each row is done there).
  final class PassageSink {
    var each: ((UnsafePointer<Fts5ExtensionApi>, OpaquePointer) -> Void)?
  }

  /// Gives a connection `passage_each(<table>)`, which hands the row to the connection's sink.
  @discardableResult
  static func offerPassages(on store: Store) -> Bool {
    if store.offersPassages { return true }
    var api: UnsafeMutablePointer<fts5_api>?
    var s: OpaquePointer?
    guard sqlite3_prepare_v2(store.db, "SELECT fts5(?1)", -1, &s, nil) == SQLITE_OK else { return false }
    "fts5_api_ptr".withCString { kind in
      withUnsafeMutablePointer(to: &api) { place in
        sqlite3_bind_pointer(s, 1, place, kind, nil)
        sqlite3_step(s)
      }
    }
    sqlite3_finalize(s)
    guard let api, let create = api.pointee.xCreateFunction else { return false }
    store.offersPassages = create(api, "passage_each", Unmanaged.passUnretained(store.sink).toOpaque(), { api, fts, context, _, _ in
      if let api, let fts, let data = api.pointee.xUserData?(fts) {
        Unmanaged<PackStore.PassageSink>.fromOpaque(data).takeUnretainedValue().each?(api, fts)
      }
      sqlite3_result_int(context, 0)
    }, nil) == SQLITE_OK
    return store.offersPassages
  }

  /// How an FTS5 expression is answered for the lines of passages. A passage is one document, so
  /// FTS5 says which passages match; which of a passage's lines do (as a line indexed alone
  /// would) is told from where the expression's phrases are in it.
  enum PassageAsk: Equatable {
    /// A word or a phrase, or several any of which will do (OR): each line one is on matches,
    /// and the lines one is over.
    case any
    /// Several, every one wanted (AND, or one after another): a line with all of them on it
    /// matches, and the lines a phrase is over if all are on those.
    case all
    /// One word or phrase, as the first of its line (`^word`): each line one begins matches, and
    /// the lines one that begins a line is over. `query`: it, without the `^`.
    case first(query: String)
    /// Some wanted, and one not (`a b NOT c`): a line with all of the first `wanted` and without
    /// the last matches. `query`: what the passages' index is asked, which says where the
    /// unwanted one is too (the wanted, then the first of them again, then the unwanted).
    case except(wanted: Int, query: String)
    /// Anything else (NEAR, `^`, a column, brackets, AND with OR, more than one NOT): FTS5 is asked again of
    /// each line that has any of it, alone, and of the lines a phrase is over read as one.
    /// `candidates`: what the passages' index is asked first. The expression, when a line can
    /// only match in a passage that does; its words and phrases, any of them, when a passage
    /// that doesn't match may have lines that do (it has what the expression says NOT to, on
    /// another line; or `^`: it doesn't begin as the line does). `near`: it has NEAR, of which
    /// FTS5 doesn't say every place in a document that has dozens (see `passageLines`).
    case other(candidates: String, near: Bool)
  }

  static func ask(for expression: String) -> PassageAsk {
    enum Token: Equatable {
      case operand(String), and, or, not
      case special(Unicode.Scalar)
    }
    // (What FTS5 takes as a word outside quotes.)
    func isWord(_ c: Unicode.Scalar) -> Bool { c.value > 127 || c == "_" || (c.value >= 48 && c.value <= 57) || (c.value | 32 >= 97 && c.value | 32 <= 122) }
    var tokens: [Token] = []
    let scalars = Array(expression.unicodeScalars)
    var i = 0
    while i < scalars.count {
      let c = scalars[i]
      if c == " " || c == "\t" || c == "\n" || c == "\r" {
        i += 1
      } else if c == "\"" {
        // A string: to its closing quote (two together inside it are one of its own).
        var string = "\""
        i += 1
        while i < scalars.count {
          if scalars[i] == "\"" {
            guard i + 1 < scalars.count, scalars[i + 1] == "\"" else { break }
            string += "\"\""
            i += 2
          } else {
            string.unicodeScalars.append(scalars[i])
            i += 1
          }
        }
        string += "\""
        i += 1
        if i < scalars.count, scalars[i] == "*" {
          string += "*"
          i += 1
        }
        tokens.append(.operand(string))
      } else if isWord(c) {
        var word = ""
        while i < scalars.count, isWord(scalars[i]) {
          word.unicodeScalars.append(scalars[i])
          i += 1
        }
        switch word {
        case "AND": tokens.append(.and)
        case "OR": tokens.append(.or)
        case "NOT": tokens.append(.not)
        default:
          if i < scalars.count, scalars[i] == "*" {
            word += "*"
            i += 1
          }
          tokens.append(.operand(word))
        }
      } else {
        tokens.append(.special(c))
        i += 1
      }
    }
    var operands = 0, special = false, adjacent = false
    for (k, token) in tokens.enumerated() {
      switch token {
      case .operand:
        operands += 1
        if k > 0, case .operand = tokens[k - 1] { adjacent = true }
      case .special: special = true
      default: break
      }
    }
    if !special, !tokens.contains(.not), operands <= 64 {
      if operands <= 1 { return .any }
      if !tokens.contains(.or) { return .all }
      if !tokens.contains(.and), !adjacent { return .any }
    }
    if tokens.count == 2, tokens[0] == .special("^"), case .operand(let operand) = tokens[1] { return .first(query: operand) }
    // `a AND b NOT c`: one NOT, one thing after it, and before it only what's all wanted.
    if !special, !tokens.contains(.or), operands >= 2, operands <= 62, tokens.count >= 3, tokens[tokens.count - 2] == .not,
       tokens.dropLast(2).allSatisfy({ $0 != .not }), case .operand(let unwanted) = tokens[tokens.count - 1] {
      let wanted = tokens.dropLast(2).compactMap { token -> String? in
        if case .operand(let operand) = token { return operand }
        return nil
      }
      // (Before NOT there's an operand last, not a dangling AND: FTS5 has read the expression already.)
      if !wanted.isEmpty, case .operand = tokens[tokens.count - 3] {
        return .except(wanted: wanted.count, query: "(" + wanted.joined(separator: " AND ") + ") AND (" + wanted[0] + " OR " + unwanted + ")")
      }
    }
    var near = false
    for (k, token) in tokens.enumerated() where token == .operand("NEAR") && k + 1 < tokens.count && tokens[k + 1] == .special("(") { near = true }
    guard tokens.contains(.not) || tokens.contains(.special("^")) else { return .other(candidates: expression, near: near) }
    var kept: [String] = []
    var braces = 0
    for (k, token) in tokens.enumerated() {
      if token == .special("{") { braces += 1 }
      if token == .special("}") { braces = max(0, braces - 1) }
      guard case .operand(let operand) = token, braces == 0 else { continue }
      let next = k + 1 < tokens.count ? tokens[k + 1] : nil, previous = k > 0 ? tokens[k - 1] : nil
      // (Not a column's name, how near, or NEAR itself.)
      if next == .special(":") || previous == .special(",") || (operand == "NEAR" && next == .special("(")) { continue }
      kept.append(operand)
    }
    return .other(candidates: kept.isEmpty ? expression : kept.joined(separator: " OR "), near: near)
  }

  /// Room for values, added to without what an array asks itself each time (is it mine alone,
  /// is it being changed elsewhere): millions are added in a query for a word that's everywhere.
  struct Grown<T> {
    private(set) var base: UnsafeMutablePointer<T>
    var count = 0
    private var capacity: Int

    init(capacity: Int) {
      base = .allocate(capacity: capacity)
      self.capacity = capacity
    }

    @inline(__always)
    mutating func append(_ value: T) {
      if count == capacity { reserve(count + 1) }
      (base + count).initialize(to: value)
      count += 1
    }

    mutating func reserve(_ least: Int) {
      guard least > capacity else { return }
      let larger = max(least, capacity * 2)
      let moved = UnsafeMutablePointer<T>.allocate(capacity: larger)
      moved.moveInitialize(from: base, count: count)
      base.deallocate()
      base = moved
      capacity = larger
    }

    func free() { base.deallocate() }
  }

  /// One part of the index's passages being asked an FTS5 expression: what's done with each
  /// passage that matches, and the lines found. See `PassageAsk`.
  ///
  /// What's in hand as the rows come is kept in memory of its own (`State`), not in this
  /// object's properties: it's read and changed for every place a word is found, and a class's
  /// properties are checked each time they're touched.
  final class PassageQuery {
    private struct State {
      // How it's asked (`PassageAsk`, as numbers): 0 one word or phrase; 1 any of several; 2 one
      // as the first of its line; 3 all; 4 some and not another (`wanted` of them); 5 to be
      // asked again (`near`: with NEAR in it); 6 only what's over a line's end is kept (`over`).
      var mode = 0, wanted = 0
      var near = false
      /// How many words each of the query's phrases is (read at the first row).
      var sizes = Grown<Int32>(capacity: 8)
      var sized = false

      // Where passages are (`seg_passages`), read as the rows come: in order, a recording's one
      // after another, so the statement goes forward a recording at a time (or is asked afresh,
      // for one far on), and a recording's are read once, forwards, where SQLite has them.
      var statement: OpaquePointer?
      var stepping = false
      /// The recording in hand: its lines are numbered `first..<end`; the line it was looked for by.
      var first: Int64 = 0, end: Int64 = 0, sought: Int64 = 0
      /// What's kept of it; where its passages begin in that and how many there are; where the
      /// next to read is, the line after the last one read, and how many are still to read.
      var base: UnsafePointer<UInt8>?
      var baseCount = 0
      var begin = 0, total = 0, at = 0, next: Int64 = 0, left = 0

      /// Of the passage in hand: where each line ends (in words from its start); which phrases
      /// each line has (a bit each); where the phrases are (twos: which phrase, the word it begins at).
      var ends = Grown<Int32>(capacity: 64)
      var has = Grown<UInt64>(capacity: 64)
      var places = Grown<Int32>(capacity: 64)

      /// The lines found, in order as they come unless `unsorted`.
      var found = Grown<Int64>(capacity: 1024)
      var last: Int64 = -1
      var unsorted = false
      /// What FTS5 is to be asked again: lines; and stretches of lines to read as one (twos: the
      /// first line's number, how many), which is also what's over a line's end (mode 6).
      var alone = Grown<Int64>(capacity: 16)
      var over = Grown<Int64>(capacity: 16)
    }

    private let store: Store
    private let expression: String
    let ask: PassageAsk
    private let state: UnsafeMutablePointer<State>

    /// `crossings`: not the lines that match, but each place a phrase is over a line's end (`spans`).
    init(store: Store, expression: String, crossings: Bool = false) {
      self.store = store
      self.expression = expression
      ask = PackStore.ask(for: expression)
      state = .allocate(capacity: 1)
      state.initialize(to: State())
      switch ask {
      case .any: state.pointee.mode = 1
      case .first: state.pointee.mode = 2
      case .all: state.pointee.mode = 3
      case .except(let wanted, _):
        state.pointee.mode = 4
        state.pointee.wanted = wanted
      case .other(_, let near):
        state.pointee.mode = 5
        state.pointee.near = near
      }
      if crossings { state.pointee.mode = 6 }
      state.pointee.statement = try? store.prepared("SELECT last, passages FROM seg_passages WHERE last >= ?1 ORDER BY last")
    }

    deinit {
      close()
      state.pointee.sizes.free()
      state.pointee.ends.free()
      state.pointee.has.free()
      state.pointee.places.free()
      state.pointee.found.free()
      state.pointee.alone.free()
      state.pointee.over.free()
      state.deinitialize(count: 1)
      state.deallocate()
    }

    /// What the passages' index is asked.
    var query: String {
      if state.pointee.mode == 6 { return expression }
      switch ask {
      case .any, .all: return expression
      case .first(let query), .except(_, let query): return query
      case .other(let candidates, _): return candidates
      }
    }

    /// Lets go of the recording in hand (its row of `seg_passages` is held while it's read).
    func close() {
      state.pointee.base = nil
      state.pointee.stepping = false
      if let statement = state.pointee.statement { sqlite3_reset(statement) }
    }

    /// A number as `Writer.varint` writes it.
    @inline(__always)
    private static func number(_ p: UnsafePointer<UInt8>, _ at: inout Int, _ limit: Int) -> Int {
      guard at < limit else { return 0 }
      let b = p[at]
      at += 1
      if b < 0x80 { return Int(b) }
      var x = Int(b & 0x7f), shift = 7
      while at < limit && shift < 63 {
        let b = p[at]
        at += 1
        x |= Int(b & 0x7f) << shift
        if b < 0x80 { return x }
        shift += 7
      }
      return x
    }

    /// The recording a line is in becomes the one in hand, if it has passages.
    private static func locate(_ s: UnsafeMutablePointer<State>, _ row: Int64) {
      s.pointee.base = nil
      guard let statement = s.pointee.statement else { return }
      // (A few recordings on: a step each. Further, or back: asked for.)
      var found = false
      if s.pointee.stepping, row >= s.pointee.end, row - s.pointee.end <= 32_768 {
        while sqlite3_step(statement) == SQLITE_ROW {
          if sqlite3_column_int64(statement, 0) >= row {
            found = true
            break
          }
        }
        if !found { s.pointee.stepping = false }
      }
      if !found {
        sqlite3_reset(statement)
        sqlite3_bind_int64(statement, 1, row)
        guard sqlite3_step(statement) == SQLITE_ROW else {
          sqlite3_reset(statement)
          s.pointee.stepping = false
          s.pointee.first = .max
          s.pointee.end = .max
          s.pointee.sought = row
          return
        }
        s.pointee.stepping = true
      }
      let last = sqlite3_column_int64(statement, 0)
      s.pointee.end = last + 1
      s.pointee.sought = row
      let byteCount = Int(sqlite3_column_bytes(statement, 1))
      guard let p = sqlite3_column_blob(statement, 1), byteCount > 0 else {
        s.pointee.first = last + 1
        return
      }
      let bytes = p.assumingMemoryBound(to: UInt8.self)
      var at = 0
      let lines = number(bytes, &at, byteCount)
      s.pointee.total = number(bytes, &at, byteCount)
      s.pointee.first = last - Int64(lines) + 1
      s.pointee.base = bytes
      s.pointee.baseCount = byteCount
      s.pointee.begin = at
      s.pointee.at = at
      s.pointee.next = s.pointee.first
      s.pointee.left = s.pointee.total
    }

    /// How many lines the passage whose first line has this number is, with where each ends in
    /// `ends`. 0: no passage begins there.
    @inline(__always)
    private static func find(_ s: UnsafeMutablePointer<State>, _ row: Int64) -> Int {
      if row >= s.pointee.end || row < s.pointee.sought || (s.pointee.base == nil && s.pointee.end == 0) { locate(s, row) }
      guard let base = s.pointee.base, row >= s.pointee.first else { return 0 }
      let limit = s.pointee.baseCount
      if row < s.pointee.next {
        // (One before the last read: from the recording's first again.)
        s.pointee.at = s.pointee.begin
        s.pointee.next = s.pointee.first
        s.pointee.left = s.pointee.total
      }
      var at = s.pointee.at, next = s.pointee.next, left = s.pointee.left
      var count = 0
      while left > 0 && at < limit {
        var p = at
        let start = next + Int64(number(base, &p, limit))
        let coded = number(base, &p, limit)
        let lines = coded >> 1
        if start > row { break }
        left -= 1
        next = start + Int64(lines)
        if start == row {
          guard lines >= 0 else { break }
          s.pointee.ends.count = 0
          s.pointee.ends.reserve(lines)
          var before: Int32 = 0
          if coded & 1 == 0 {
            guard p <= limit - lines else { break }
            for k in 0..<lines {
              before += Int32(base[p + k])
              s.pointee.ends.append(before)
            }
            p += lines
          } else {
            for _ in 0..<lines {
              guard p < limit else { break }
              before += Int32(number(base, &p, limit))
              s.pointee.ends.append(before)
            }
          }
          at = p
          count = s.pointee.ends.count
          break
        }
        // (Past it, in a step: its lines' words are a byte each.)
        if coded & 1 == 0 {
          guard lines >= 0, p <= limit - lines else { left = 0; break }
          p += lines
        } else {
          for _ in 0..<lines {
            guard p < limit else { left = 0; break }
            _ = number(base, &p, limit)
          }
        }
        at = p
      }
      s.pointee.at = at
      s.pointee.next = next
      s.pointee.left = left
      return count
    }

    /// (Rows come in order, and a row's places in order: so do the lines, but for the lines a
    /// phrase is over, which may come before the line of a place already seen.)
    @inline(__always)
    private static func add(_ s: UnsafeMutablePointer<State>, _ line: Int64) {
      if line > s.pointee.last {
        s.pointee.found.append(line)
        s.pointee.last = line
      } else if line < s.pointee.last {
        s.pointee.found.append(line)
        s.pointee.unsorted = true
      }
    }

    /// Which line of the passage in hand a word of it is on, looking from line `from` on.
    @inline(__always)
    private static func line(_ ends: UnsafeMutablePointer<Int32>, _ count: Int, of word: Int32, from: Int = 0) -> Int {
      var at = from
      while at < count - 1, ends[at] <= word { at += 1 }
      return at
    }

    /// A passage that matches: its lines that do are found (or kept to be asked again).
    func row(_ api: UnsafePointer<Fts5ExtensionApi>, _ fts: OpaquePointer) {
      let s = state
      guard let row = api.pointee.xRowid?(fts) else { return }
      let count = Self.find(s, row)
      guard count > 0 else { return }
      if !s.pointee.sized {
        for phrase in 0..<(api.pointee.xPhraseCount?(fts) ?? 0) { s.pointee.sizes.append(api.pointee.xPhraseSize?(fts, phrase) ?? 1) }
        s.pointee.sized = true
        // (One word or phrase: its places are read as FTS5 has them, one after another.)
        if s.pointee.mode == 1, s.pointee.sizes.count == 1 { s.pointee.mode = 0 }
      }
      let ends = s.pointee.ends.base, sizes = s.pointee.sizes.base, phrases = s.pointee.sizes.count
      var phrase: Int32 = 0, column: Int32 = 0, word: Int32 = 0
      switch s.pointee.mode {
      case 0, 2:
        // One phrase (and, 2, only where it begins a line): its places in the passage, in order.
        guard phrases > 0 else { return }
        var places = Fts5PhraseIter()
        guard api.pointee.xPhraseFirst?(fts, 0, &places, &column, &word) == SQLITE_OK else { return }
        let size = sizes[0], first = s.pointee.mode == 2
        var from = 0
        while column >= 0 {
          from = Self.line(ends, count, of: word, from: from)
          if !first || word == (from == 0 ? 0 : ends[from - 1]) {
            let to = size > 1 ? Self.line(ends, count, of: word + size - 1, from: from) : from
            var at = from
            while at <= to {
              Self.add(s, row + Int64(at))
              at += 1
            }
          }
          api.pointee.xPhraseNext?(fts, &places, &column, &word)
        }
      case 1:
        var n: Int32 = 0
        guard api.pointee.xInstCount?(fts, &n) == SQLITE_OK else { return }
        var from = 0
        for i in 0..<n where api.pointee.xInst?(fts, i, &phrase, &column, &word) == SQLITE_OK {
          from = Self.line(ends, count, of: word, from: from)
          let size = Int(phrase) < phrases ? sizes[Int(phrase)] : 1
          let to = size > 1 ? Self.line(ends, count, of: word + size - 1, from: from) : from
          var at = from
          while at <= to {
            Self.add(s, row + Int64(at))
            at += 1
          }
        }
      case 3, 4:
        // 3: every phrase. 4: phrases 0 to wanted - 1 (the next is the first of them again,
        // there so that the one after it, which isn't wanted, is said where it is).
        var n: Int32 = 0
        guard api.pointee.xInstCount?(fts, &n) == SQLITE_OK else { return }
        var every: UInt64 = phrases >= 64 ? ~0 : (1 << UInt64(phrases)) - 1, unwanted: UInt64 = 0, wanted = phrases
        if s.pointee.mode == 4 {
          wanted = s.pointee.wanted
          every = (1 << UInt64(wanted)) - 1
          unwanted = 1 << UInt64(wanted + 1)
        }
        s.pointee.has.count = 0
        s.pointee.has.reserve(count)
        for _ in 0..<count { s.pointee.has.append(0) }
        s.pointee.places.count = 0
        let has = s.pointee.has.base
        var over = false
        var from = 0
        for i in 0..<n where api.pointee.xInst?(fts, i, &phrase, &column, &word) == SQLITE_OK {
          s.pointee.places.append(phrase)
          s.pointee.places.append(word)
          from = Self.line(ends, count, of: word, from: from)
          let size = Int(phrase) < phrases ? sizes[Int(phrase)] : 1
          if size > 1, Self.line(ends, count, of: word + size - 1, from: from) > from {
            over = over || Int(phrase) < wanted
          } else {
            has[from] |= 1 << UInt64(phrase & 63)
          }
        }
        for i in 0..<count where has[i] & every == every && has[i] & unwanted == 0 { Self.add(s, row + Int64(i)) }
        guard over else { return }
        // The lines a phrase is over, read as one: every phrase wanted is somewhere on them (and the one that isn't, nowhere).
        let places = s.pointee.places.base, placed = s.pointee.places.count
        for k in stride(from: 0, to: placed - 1, by: 2) where Int(places[k]) < wanted {
          let size = Int(places[k]) < phrases ? sizes[Int(places[k])] : 1
          guard size > 1 else { continue }
          let from = Self.line(ends, count, of: places[k + 1]), to = Self.line(ends, count, of: places[k + 1] + size - 1, from: from)
          guard to > from else { continue }
          let start = from == 0 ? 0 : ends[from - 1], end = ends[to]
          var here: UInt64 = 0
          for j in stride(from: 0, to: placed - 1, by: 2) {
            let length = Int(places[j]) < phrases ? max(1, sizes[Int(places[j])]) : 1
            if places[j + 1] >= start && places[j + 1] + length <= end { here |= 1 << UInt64(places[j] & 63) }
          }
          if here & every == every && here & unwanted == 0 { for i in from...to { Self.add(s, row + Int64(i)) } }
        }
      default:
        var n: Int32 = 0
        guard api.pointee.xInstCount?(fts, &n) == SQLITE_OK else { return }
        // Of the phrases of a NEAR, FTS5 says only the places that are near the others, and
        // where nearly all of dozens in one document are, it leaves the last few out (it writes
        // the places it keeps over the ones it's reading, and moves them when they've grown to
        // within fifteen bytes of the room there is). A passage with that many: all its lines are asked.
        if s.pointee.mode == 5, s.pointee.near, n >= 24 {
          for i in 0..<count { s.pointee.alone.append(row + Int64(i)) }
          return
        }
        var lastLine = -1, lastOver: Int64 = -1, lastLength: Int64 = 0
        var from = 0
        for i in 0..<n where api.pointee.xInst?(fts, i, &phrase, &column, &word) == SQLITE_OK {
          from = Self.line(ends, count, of: word, from: from)
          let size = Int(phrase) < phrases ? sizes[Int(phrase)] : 1
          let to = size > 1 ? Self.line(ends, count, of: word + size - 1, from: from) : from
          if to > from {
            if lastOver != row + Int64(from) || lastLength != Int64(to - from + 1) {
              lastOver = row + Int64(from)
              lastLength = Int64(to - from + 1)
              s.pointee.over.append(lastOver)
              s.pointee.over.append(lastLength)
            }
          } else if s.pointee.mode == 5, from != lastLine {
            s.pointee.alone.append(row + Int64(from))
            lastLine = from
          }
        }
      }
    }

    /// Each place a phrase was found over a line's end (asked with `crossings`): the number of
    /// the first line it's on, and how many lines.
    var spans: [(first: Int64, count: Int)] {
      let over = state.pointee.over
      return stride(from: 0, to: over.count - 1, by: 2).map { (over.base[$0], Int(over.base[$0 + 1])) }
    }

    /// When every passage that matches has been seen: what's to be asked again is, and the lines found are given, in order.
    func finish() -> Result<[Int64], Failure> {
      let s = state
      if s.pointee.mode == 5, s.pointee.alone.count > 0 || s.pointee.over.count > 0 {
        // (Their text, a chunk of lines at a time: the chunk read last is kept, the next line is mostly in it.)
        var held: (id: Int64, chunk: TextChunks.Chunk)?
        func text(_ number: Int64) -> [UInt8] {
          if held.map({ number < $0.id || number >= $0.id + Int64($0.chunk.count) }) ?? true { held = store.chunk(holding: number) }
          return held.map { Array($0.chunk.bytes(Int(number - $0.id))) } ?? []
        }
        let alone = Array(UnsafeBufferPointer(start: s.pointee.alone.base, count: s.pointee.alone.count)), joined = spans
        var texts = alone.map(text)
        for span in joined {
          var all: [UInt8] = []
          for line in 0..<span.count {
            all += text(span.first + Int64(line))
            all.append(0x0A)
          }
          texts.append(all)
        }
        switch store.judge(expression, texts) {
        case .failure(let failure): return .failure(failure)
        case .success(let matching):
          for (i, line) in alone.enumerated() where matching[i] { Self.add(s, line) }
          for (i, span) in joined.enumerated() where matching[alone.count + i] { for line in 0..<span.count { Self.add(s, span.first + Int64(line)) } }
        }
      }
      var found = Array(UnsafeBufferPointer(start: s.pointee.found.base, count: s.pointee.found.count))
      if s.pointee.unsorted {
        found.sort()
        var kept = 0
        for i in found.indices where i == 0 || found[i] != found[kept - 1] {
          found[kept] = found[i]
          kept += 1
        }
        found.removeLast(found.count - kept)
      }
      return .success(found)
    }
  }
}

extension PackStore.Search {
  /// Asks one part of the index's passages a query: `each` is called for every passage that
  /// matches, from inside the statement, with what says where the query's phrases are in it.
  /// `among`: only in recordings whose lines are numbered from the first of these to the last.
  /// What FTS5 says of a query it can't read, if it can't.
  static func passages(inPart part: Int64, matching query: String, among: ClosedRange<Int64>? = nil, with store: PackStore.Store,
                       _ each: @escaping (UnsafePointer<Fts5ExtensionApi>, OpaquePointer) -> Void) -> PackStore.Failure? {
    let table = "passage_fts_\(part)"
    guard PackStore.offerPassages(on: store),
      // (As something each row is tried by, which none passes: the statement is one step, and
      // the function is given the row as FTS5's own. It isn't, as what's counted.)
      let s = try? store.prepared("SELECT count(*) FROM \(table) WHERE \(table) MATCH ?1" + (among == nil ? "" : " AND rowid BETWEEN ?2 AND ?3") + " AND passage_each(\(table)) <> 0") else {
      return PackStore.Failure(description: String(cString: sqlite3_errmsg(store.db)))
    }
    sqlite3_bind_text(s, 1, query, -1, PackStore.transient)
    if let among {
      sqlite3_bind_int64(s, 2, among.lowerBound)
      sqlite3_bind_int64(s, 3, among.upperBound)
    }
    store.sink.each = each
    defer {
      store.sink.each = nil
      sqlite3_reset(s)
    }
    let rc = sqlite3_step(s)
    return rc == SQLITE_ROW || rc == SQLITE_DONE ? nil : PackStore.Failure(description: String(cString: sqlite3_errmsg(store.db)))
  }

  /// The lines of one part's passages that match an FTS5 expression: as they would had each been
  /// indexed alone, and the lines a phrase of it is over that match read as one line (a sentence
  /// the screen wrapped). Their numbers, in order. See `PackStore.PassageAsk`.
  static func passageLines(inPart part: Int64, matching expression: String, among: ClosedRange<Int64>? = nil, with store: PackStore.Store) -> Result<[Int64], PackStore.Failure> {
    let query = PackStore.PassageQuery(store: store, expression: expression)
    let failure = passages(inPart: part, matching: query.query, among: among, with: store) { api, fts in query.row(api, fts) }
    query.close()
    if let failure { return .failure(failure) }
    return query.finish()
  }

  /// In one part of the index: each place a phrase of an FTS5 expression is found over the end
  /// of a line or more, in a passage that matches the expression: `found` is given the recording
  /// and the lines the phrase is on (their places among the recording's, in reading order).
  static func crossings(inPart part: Int64, matching expression: String, among: ClosedRange<Int64>? = nil, with store: PackStore.Store,
                        _ found: (PackStore.Place, [Int]) -> Void) -> PackStore.Failure? {
    let query = PackStore.PassageQuery(store: store, expression: expression, crossings: true)
    let failure = passages(inPart: part, matching: query.query, among: among, with: store) { api, fts in query.row(api, fts) }
    query.close()
    if let failure { return failure }
    var place: PackStore.Place?
    for span in query.spans {
      if place.map({ span.first < $0.first || span.first >= $0.first + Int64($0.lines) }) ?? true { place = store.recording(holding: span.first) }
      guard let place else { continue }
      let from = Int(span.first - place.first)
      found(place, Array(from..<(from + span.count)))
    }
    return nil
  }

  /// Each place a phrase of an FTS5 expression is found over the end of a line or more, in a
  /// passage that matches the expression (the passage, which may be more than the lines the
  /// phrase is on: `lines(matching:)` is what answers as lines do), in the order of the index.
  /// The parts of the index at once, each on a connection. `among`, `parts`: as `lines(matching:)`.
  func crossings(matching expression: String, among: ClosedRange<Int64>? = nil, parts only: [Int64]? = nil) throws -> [PackStore.Crossing] {
    let parts = (only ?? self.parts).sorted()
    var results = [Result<[PackStore.Crossing], PackStore.Failure>](repeating: .success([]), count: parts.count)
    results.withUnsafeMutableBufferPointer { out in
      nonisolated(unsafe) let out = out
      perform(parts.count) { i, store in
        var found: [PackStore.Crossing] = []
        let failure = Self.crossings(inPart: parts[i], matching: expression, among: among, with: store) { place, lines in
          found.append(PackStore.Crossing(segment: place.segment, first: place.first, lines: lines))
        }
        out[i] = failure.map { .failure($0) } ?? .success(found)
      }
    }
    var all: [PackStore.Crossing] = []
    for r in results { all += try r.get() }
    return all
  }

  /// The frames of a recording at which every one of some lines is on screen: where a phrase
  /// that runs over them can be read.
  func frames(of crossing: PackStore.Crossing) -> PackStore.Bits? {
    guard let at = numbering.at[crossing.segment] else { return nil }
    let place = numbering.places[at]
    var all: PackStore.Bits?
    perform(1) { _, store in
      guard let table = store.runs(of: crossing.segment) else { return }
      for line in crossing.lines {
        var b = PackStore.Bits(frames: place.frames)
        _ = table.runs(of: line) { f0, n in b.add(f0, n) }
        if var both = all {
          both.and(b)
          all = both
        } else {
          all = b
        }
      }
    }
    return all
  }
}
