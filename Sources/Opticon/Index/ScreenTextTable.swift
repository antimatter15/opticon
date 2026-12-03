import Foundation
import SQLite3

/// `screen_text`: the text on screen as rows, for SQL, once it's in packs and no longer in
/// tables of its own (`AgentIndex`: the MCP server's `sql` tool, `Opticon --sql`, `OpticonQuery`). A
/// row for each stretch of time a line was on screen at a place, as `line_spans` joined to
/// `lines` had them:
///
///     screen_text(segment_id, start, end, text, x, y, w, h, line, query HIDDEN)
///
/// `line`: the line's place among its recording's lines, from 0. A sealed recording's lines are
/// in the order they're read (a passage's one after another: Passages.swift), so `ORDER BY line`
/// reads its text on; and every stretch of one line has the same `line`, so they're counted or
/// grouped by it without their text being read. It's a place, not a name: another recording's
/// line 3 is another line, and an open recording's lines are in the order they were first seen
/// until it's sealed.
///
/// It's made as it's read, from the sealed recordings' parts and the frames of open ones, so
/// what a query says about which rows it wants decides how much is read:
/// - `WHERE query = 'kubernetes deploy*'`: lines that match, in FTS5's own syntax, as
///   `lines_fts MATCH` took it (`"exact phrase"`, `word*`, `a OR b`, `NEAR(a b)`, `NOT`). The
///   index has a document for each line of a sealed recording, with each word's place in it, so
///   FTS5 itself says which lines match; then only those lines' runs of frames are read, and
///   their text if it's asked for. (An open recording's lines aren't in the index: those that
///   could match, by the query's words, are put in an FTS5 table of their own for the moment.)
/// - `WHERE segment_id = ?`: one recording.
/// - `WHERE start <= ? AND "end" >= ?`, `WHERE start >= ?`, `WHERE "end" <= ?` (any of them): the
///   recordings that overlap those times.
/// - `ORDER BY start` (or `start DESC`): rows come in that order, the recordings read one after
///   another, so with a LIMIT only the first few are read at all.
/// - A column that isn't asked for isn't read: counting rows reads no text, and a row's place is
///   only unpacked for `x`, `y`, `w` or `h`.
/// - none of these: every recording is read (seconds on a large library, and millions of rows).
enum ScreenTextTable {
  struct Row {
    var segment: Int64
    /// The line's place among its recording's lines.
    var line: Int
    /// Which sighting of the recording.
    var sighting: Int
    var start: Double, end: Double
    var text: String?
    var rect: CGRect?
  }

  /// A recording to read rows from.
  struct Job {
    var segment: Int64
    /// Where a sealed recording's lines are; nil: an open recording.
    var place: PackStore.Place?
    /// The lines wanted, by their places in the recording, in order; nil: every line.
    var lines: [Int]?
    /// Its first and last frames' times.
    var start: Double, end: Double
  }

  enum Order {
    case any, ascending, descending
  }

  /// What a cursor is in the middle of.
  final class Reading {
    let owner: AgentIndex
    var jobs: [Job] = []
    var next = 0
    /// How many recordings are read at once: few to begin with (a LIMIT may want no more), then more.
    var batch = 8
    /// The rows ready to give.
    var rows: [Row] = []
    var at = 0
    /// Rows read that can't be given yet: a recording still to read could have one that comes first.
    var held: [Row] = []
    var order = Order.any
    var wantsText = true, wantsBoxes = true
    /// Whether a row's times are read at all (asked for, compared, or what rows are in order of).
    var wantsTimes = true
    /// One recording was asked for by number: it's kept on the connection (a join asks row after row).
    var one = false
    var query: String?
    /// What went wrong asking FTS5 (the query's syntax, mostly).
    var failure: String?
    /// What's asked of a row's times: `start <= startAtMost`, `end >= endAtLeast` (what's on screen
    /// during a stretch), and `start >= startAtLeast`, `end <= endAtMost` (what began or ended in one).
    var startAtMost = Double.infinity, endAtLeast = -Double.infinity
    var startAtLeast = -Double.infinity, endAtMost = Double.infinity

    /// Whether a recording (or a row) from `start` to `end` could be asked for.
    func couldHave(from start: Double, to end: Double) -> Bool {
      start <= startAtMost && end >= endAtLeast && end >= startAtLeast && start <= endAtMost
    }

    init(owner: AgentIndex) { self.owner = owner }

    /// Moves to the next row, reading recordings until some have any. False at the end.
    func advance() -> Bool {
      at += 1
      while at >= rows.count {
        guard failure == nil, next < jobs.count || !held.isEmpty else {
          rows = []
          at = 0
          return false
        }
        fill()
        at = 0
      }
      return true
    }

    /// Reads the next recordings: the sealed ones several at once on connections of their own
    /// when there are many, the open ones here.
    private func fill() {
      let from = next, to = min(jobs.count, next + batch)
      next = to
      batch = min(256, batch * 4)
      var loaded = [[Row]](repeating: [], count: to - from)
      let sealed = (from..<to).filter { jobs[$0].place != nil }
      // (Connections of their own for a great many: worth opening for hundreds of recordings, or once they're open.)
      if sealed.count >= (owner.isWarm ? 32 : 256), let search = owner.search() {
        loaded.withUnsafeMutableBufferPointer { out in
          nonisolated(unsafe) let out = out
          search.perform(sealed.count) { i, store in out[sealed[i] - from] = self.rows(sealed: self.jobs[sealed[i]], with: store) }
        }
      } else if let store = owner.store {
        for i in sealed { loaded[i - from] = rows(sealed: jobs[i], with: store, kept: one) }
      }
      for i in from..<to where jobs[i].place == nil { loaded[i - from] = rows(open: jobs[i]) }
      switch order {
      case .any:
        rows = loaded.count == 1 ? loaded[0] : loaded.flatMap { $0 }
      case .descending:
        // (Recordings are read latest-ending first: what's still to read has no row that starts after the next one ends.)
        for some in loaded { held += some }
        held.sort { $0.start > $1.start }
        let bound = next < jobs.count ? jobs[next].end : -Double.infinity
        let ready = held.firstIndex { $0.start < bound } ?? held.count
        rows = Array(held[..<ready])
        held.removeFirst(ready)
      case .ascending:
        // (Earliest-starting first: what's still to read has no row that starts before the next one does.)
        for some in loaded { held += some }
        held.sort { $0.start < $1.start }
        let bound = next < jobs.count ? jobs[next].start : Double.infinity
        let ready = held.firstIndex { $0.start > bound } ?? held.count
        rows = Array(held[..<ready])
        held.removeFirst(ready)
      }
    }

    /// A sealed recording's rows: the wanted lines' runs of frames, and (asked for) their text and places.
    private func rows(sealed job: Job, with store: PackStore.Store, kept: Bool = false) -> [Row] {
      guard let place = job.place else { return [] }
      // (Times only if they're read: counting rows needs none.)
      var times: [TimeInterval] = []
      let recording: PackStore.Recording
      if kept {
        guard let known = owner.recording(job.segment) else { return [] }
        (recording, times) = known
      } else {
        guard let read = PackStore.Recording(place, in: store) else { return [] }
        recording = read
        if wantsTimes {
          guard let t = store.times(of: job.segment) else { return [] }
          times = t
        }
      }
      let table = recording.runs
      var out: [Row] = []
      let timed = wantsTimes
      func take(_ line: Int, _ sighting: Int, _ f0: Int, _ n: Int) {
        guard timed else {
          out.append(Row(segment: job.segment, line: line, sighting: sighting, start: 0, end: 0, text: nil, rect: nil))
          return
        }
        guard f0 + n <= times.count else { return }
        let start = times[f0], end = times[f0 + n - 1]
        guard start <= startAtMost, end >= endAtLeast, start >= startAtLeast, end <= endAtMost else { return }
        out.append(Row(segment: job.segment, line: line, sighting: sighting, start: start, end: end, text: nil, rect: nil))
      }
      if let lines = job.lines { table.runs(ofSorted: lines, take) } else { table.runs(ofSorted: 0..<place.lines, take) }
      guard !out.isEmpty else { return out }
      if wantsText {
        // (Rows are in order of line: a line's text is made once.)
        var line = -1
        var text: String?
        for i in out.indices {
          if out[i].line != line {
            line = out[i].line
            text = recording.text(of: line, in: store)
          }
          out[i].text = text
        }
      }
      if wantsBoxes {
        for i in out.indices {
          let b = recording.box(of: out[i].sighting, in: store)
          out[i].rect = PackStore.Box(text: "", x: b.x, y: b.y, w: b.w, h: b.h).rect
        }
      }
      return out
    }

    /// An open recording's rows, from its frames as they are now.
    private func rows(open job: Job) -> [Row] {
      guard let r = owner.open(job.segment) else { return [] }
      var wanted: [Bool]?
      if let lines = job.lines {
        var w = [Bool](repeating: false, count: r.lines.count)
        for l in lines where l < w.count { w[l] = true }
        wanted = w
      }
      var out: [Row] = []
      for (n, s) in r.sightings.enumerated() where s.f0 + s.n <= r.times.count && (wanted?[s.line] ?? true) {
        let start = r.times[s.f0], end = r.times[s.f0 + s.n - 1]
        guard start <= startAtMost, end >= endAtLeast, start >= startAtLeast, end <= endAtMost else { continue }
        out.append(Row(segment: job.segment, line: s.line, sighting: n, start: start, end: end, text: r.lines[s.line], rect: n < r.rects.count ? r.rects[n] : nil))
      }
      return out
    }

    /// A row's text or place when it wasn't read with the row (it wasn't said to be wanted).
    func late(_ row: Row) -> Row {
      var one = [row]
      let job = jobs.first { $0.segment == row.segment }
      guard let job, job.place != nil, let store = owner.store else { return row }
      let (text, boxes, times) = (wantsText, wantsBoxes, wantsTimes)
      (wantsText, wantsBoxes, wantsTimes) = (true, true, true)
      defer { (wantsText, wantsBoxes, wantsTimes) = (text, boxes, times) }
      var only = job
      only.lines = [row.line]
      one = rows(sealed: only, with: store, kept: true).filter { $0.sighting == row.sighting }
      return one.first ?? row
    }

    /// What's to be read for what was asked: `only`, one recording; the lines that match
    /// `query`. Sets `failure` if FTS5 can't read the query.
    func plan(only: Int64?) {
      jobs = []
      next = 0
      batch = 8
      rows = []
      held = []
      at = 0
      one = only != nil
      let timed = startAtMost < .infinity || endAtLeast > -.infinity || startAtLeast > -.infinity || endAtMost < .infinity
      owner.refresh()
      // (What FTS5 won't take, it says: the index, asked below, if there is one; else asked of no lines here.)
      var asked = false
      // Sealed recordings.
      if let store = owner.store {
        if let query {
          var among: ClosedRange<Int64>?
          var matched = owner.hasParts
          if let only {
            if let place = store.lines(of: only), place.lines > 0 { among = place.first...(place.first + Int64(place.lines) - 1) } else { matched = false }
          }
          // Times asked for that few recordings are in (or none): the index is asked about those alone.
          // (Not for `word*`: FTS5 gathers every word that starts so before it looks at which lines.)
          if matched, only == nil, timed, !query.contains("*") {
            let few = store.places(beginningBy: min(startAtMost, endAtMost), endingFrom: max(endAtLeast, startAtLeast), most: 33)
            if few.count <= 32 {
              matched = false
              do {
                for place in few {
                  let lines = try owner.lines(matching: query, among: place.first...(place.first + Int64(place.lines) - 1), part: place.part)
                  asked = true
                  if !lines.isEmpty { jobs.append(Job(segment: place.segment, place: place, lines: lines.map { Int($0 - place.first) }, start: place.start, end: place.end)) }
                }
              } catch {
                failure = "\(error)"
                return
              }
            }
          }
          if matched {
            do {
              let lines = try owner.lines(matching: query, among: among)
              asked = true
              if lines.count <= 2048 || owner.search() == nil {
                // Not a great many lines: each one's recording looked up, rather than every recording's place read.
                var i = 0
                while i < lines.count {
                  guard let place = store.recording(holding: lines[i]) else {
                    i += 1
                    continue
                  }
                  var j = i
                  while j < lines.count, lines[j] < place.first + Int64(place.lines) { j += 1 }
                  jobs.append(Job(segment: place.segment, place: place, lines: lines[i..<j].map { Int($0 - place.first) }, start: place.start, end: place.end))
                  i = j
                }
              } else if let numbering = owner.search()?.numbering {
                for group in numbering.recordings(of: lines) {
                  let place = numbering.places[group.recording]
                  jobs.append(Job(segment: place.segment, place: place, lines: lines[group.lines].map { Int($0 - place.first) }, start: place.start, end: place.end))
                }
              }
            } catch {
              failure = "\(error)"
              return
            }
          }
        } else if let only {
          if let place = store.lines(of: only) { jobs.append(Job(segment: only, place: place, lines: nil, start: place.start, end: place.end)) }
        } else if timed, case let few = store.places(beginningBy: min(startAtMost, endAtMost), endingFrom: max(endAtLeast, startAtLeast), most: 513), few.count <= 512 {
          // (Times that not a great many recordings are in: those, looked up, rather than every recording's place read.)
          for place in few { jobs.append(Job(segment: place.segment, place: place, lines: nil, start: place.start, end: place.end)) }
        } else if let numbering = owner.search()?.numbering {
          for place in numbering.places { jobs.append(Job(segment: place.segment, place: place, lines: nil, start: place.start, end: place.end)) }
        }
        jobs.removeAll { !couldHave(from: $0.start, to: $0.end) }
      }
      if let query, !asked, let message = owner.expressionError(query) {
        failure = message
        return
      }
      // Open recordings: their lines aren't in the index.
      let open = owner.openRecordings().filter { only == nil || $0 == only }
      let candidates = query.flatMap { open.isEmpty ? nil : ScreenTextTable.candidates(for: $0) } ?? Candidates()
      let terms = candidates.words.map { Array($0.text.utf8) }
      for segment in open {
        // (Its times, and with a query whether any line of it could match, before its sightings are worked out: that's the long part.)
        guard let span = owner.openSpan(segment), couldHave(from: span.first, to: span.last) else { continue }
        var lines: [Int]?
        if let query {
          guard owner.openTexts(segment).contains(where: { candidates.allows(PackStore.wordStarts(in: $0, of: terms)) }) else { continue }
          guard let r = owner.open(segment) else { continue }
          // The lines that could match, by the query's words; then FTS5 says which do.
          let possible = r.lines.indices.filter { candidates.allows(PackStore.wordStarts(in: r.lines[$0], of: terms)) }
          guard !possible.isEmpty else { continue }
          switch owner.linesMatching(query, among: possible.map { r.lines[$0] }) {
          case .success(let matching): lines = zip(possible, matching).filter { $0.1 }.map(\.0)
          case .failure(let error):
            failure = error.description
            return
          }
          guard lines?.isEmpty == false else { continue }
        }
        jobs.append(Job(segment: segment, place: nil, lines: lines, start: span.first, end: span.last))
      }
      switch order {
      case .any: jobs.sort { $0.segment < $1.segment }
      case .descending: jobs.sort { $0.end > $1.end }
      case .ascending: jobs.sort { $0.start < $1.start }
      }
    }
  }

  /// What a line must have of a query's words to match it.
  indirect enum Need: Equatable {
    /// One of `Candidates.words`, by its place there.
    case word(Int)
    case all([Need]), any([Need])
  }

  /// What a query says of the words of a line that matches it, as far as that can be said
  /// without FTS5: enough to pass over most of an open recording's lines (they aren't in the
  /// index) before FTS5 is asked about the rest. Never less than what matches:
  /// - a phrase, `a + b`, `NEAR(a b)`: every word of it, in any order, anywhere in the line;
  /// - words side by side, `AND`: both sides; `OR`: either;
  /// - `a NOT b`: what `a` says (where a line hasn't a word, nothing can be looked up);
  /// - `^a`, `column : a`: what `a` says.
  struct Candidates {
    /// The query's words as the index has them; `prefix`: what starts with it (`word*`).
    var words: [(text: String, prefix: Bool)] = []
    /// nil: no word a line must have (nothing but an empty phrase): no line matches.
    var need: Need?

    /// The same as an FTS5 expression: what matches the query matches this (and more may).
    var expression: String? { need.map(text) }

    private func text(_ need: Need) -> String {
      switch need {
      case .word(let i): return "\"\(words[i].text)\"" + (words[i].prefix ? "*" : "")
      case .all(let parts): return "(" + parts.map(text).joined(separator: " AND ") + ")"
      case .any(let parts): return "(" + parts.map(text).joined(separator: " OR ") + ")"
      }
    }

    /// Whether a line could match, given which of `words` start a word of it.
    func allows(_ has: [Bool]) -> Bool { need.map { allows($0, has) } ?? false }

    private func allows(_ need: Need, _ has: [Bool]) -> Bool {
      switch need {
      case .word(let i): return has[i]
      case .all(let parts): return parts.allSatisfy { allows($0, has) }
      case .any(let parts): return parts.contains { allows($0, has) }
      }
    }
  }

  /// What a query says of a line's words (`Candidates`). The query is read as FTS5 reads it; one
  /// that can't be read that way (FTS5 won't take it either, most likely, and says so) asks for
  /// any of its words, as the start of one: nothing that matches has none of them.
  static func candidates(for query: String) -> Candidates {
    if var reader = try? QueryReader(query), let need = try? reader.whole() {
      return Candidates(words: reader.words, need: need.need)
    }
    let words = query.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
      .filter { !["AND", "OR", "NOT", "NEAR"].contains($0) }.map { (text: PackStore.folded($0), prefix: true) }.filter { !$0.text.isEmpty }
    return Candidates(words: words, need: words.count > 1 ? .any(words.indices.map { .word($0) }) : words.isEmpty ? nil : .word(0))
  }

  /// An FTS5 query, read for what it says of a line's words. Its grammar (SQLite's fts5parse.y):
  ///
  ///     expr     := expr OR expr | expr AND expr | expr NOT expr      (NOT binds closest, OR least)
  ///               | [columns :] ( expr ) | list
  ///     list     := ([columns :] near)+                               (side by side: all of them)
  ///     near     := phrase | ^ phrase | NEAR ( phrase+ [, number] )
  ///     phrase   := string [*] (+ string [*])*
  ///     columns  := [-] string | [-] { string* }
  ///
  /// A string is a bare word or "quoted"; the index's tokenizer makes words of it (`"pull-request"`
  /// is two), and a `*` is for the last of them.
  private struct QueryReader {
    enum Token: Equatable {
      case string(String), and, or, not, open, close, openBrace, closeBrace, colon, comma, plus, star, minus, caret
    }

    struct Unreadable: Error {}

    /// (A struct, so that `try?` tells a query that asks for nothing from one that can't be read.)
    struct Read {
      var need: Need?
    }

    var tokens: [Token] = []
    var at = 0
    var words: [(text: String, prefix: Bool)] = []

    init(_ query: String) throws {
      let scalars = Array(query.unicodeScalars)
      func isBare(_ c: Unicode.Scalar) -> Bool {
        c.value >= 0x80 || c == "_" || c.value == 0x1A || (c.value >= 0x30 && c.value <= 0x39) || (c.value >= 0x41 && c.value <= 0x5A) || (c.value >= 0x61 && c.value <= 0x7A)
      }
      var i = 0
      while i < scalars.count {
        let c = scalars[i]
        i += 1
        switch c {
        case " ", "\t", "\n", "\r": continue
        case "(": tokens.append(.open)
        case ")": tokens.append(.close)
        case "{": tokens.append(.openBrace)
        case "}": tokens.append(.closeBrace)
        case ":": tokens.append(.colon)
        case ",": tokens.append(.comma)
        case "+": tokens.append(.plus)
        case "*": tokens.append(.star)
        case "-": tokens.append(.minus)
        case "^": tokens.append(.caret)
        case "\"":
          // (Up to the next quote; two together are one in the text.)
          var text = String.UnicodeScalarView()
          var closed = false
          while i < scalars.count, !closed {
            if scalars[i] != "\"" {
              text.append(scalars[i])
              i += 1
            } else if i + 1 < scalars.count, scalars[i + 1] == "\"" {
              text.append("\"")
              i += 2
            } else {
              closed = true
              i += 1
            }
          }
          guard closed else { throw Unreadable() }
          tokens.append(.string(String(text)))
        default:
          guard isBare(c) else { throw Unreadable() }
          var text = String.UnicodeScalarView([c])
          while i < scalars.count, isBare(scalars[i]) {
            text.append(scalars[i])
            i += 1
          }
          switch String(text) {
          case "AND": tokens.append(.and)
          case "OR": tokens.append(.or)
          case "NOT": tokens.append(.not)
          default: tokens.append(.string(String(text)))
          }
        }
      }
    }

    private var next: Token? { at < tokens.count ? tokens[at] : nil }

    private var nextIsString: Bool {
      if case .string? = next { return true }
      return false
    }

    /// All of them, or any: the one there is if there's only one, nil if none says anything.
    /// (Each once, and all of all of them is all of them.)
    private func joined(_ parts: [Need?], all: Bool) -> Need? {
      var saying: [Need] = []
      for case let part? in parts {
        var inner = [part]
        if all, case .all(let those) = part { inner = those }
        if !all, case .any(let those) = part { inner = those }
        for need in inner where !saying.contains(need) { saying.append(need) }
      }
      return saying.count > 1 ? (all ? .all(saying) : .any(saying)) : saying.first
    }

    mutating func whole() throws -> Read {
      let need = try either()
      guard at == tokens.count else { throw Unreadable() }
      return Read(need: need)
    }

    private mutating func either() throws -> Need? {
      var parts = [try both()]
      while next == .or {
        at += 1
        parts.append(try both())
      }
      // (A side that says nothing, an empty phrase, matches nothing: what the other says.)
      return joined(parts, all: false)
    }

    private mutating func both() throws -> Need? {
      var parts = [try without()]
      while next == .and {
        at += 1
        parts.append(try without())
      }
      return joined(parts, all: true)
    }

    private mutating func without() throws -> Need? {
      let need = try one()
      while next == .not {
        at += 1
        // (What a line mustn't have: read, and left out.)
        let count = words.count
        _ = try one()
        words.removeSubrange(count...)
      }
      return need
    }

    private mutating func one() throws -> Need? {
      if next == .open { return try group() }
      var parts: [Need?] = []
      while true {
        if skipColumns() {
          if next == .open {
            // (`columns : ( … )` stands on its own, not in a list.)
            guard parts.isEmpty else { throw Unreadable() }
            return try group()
          }
          guard nextIsString || next == .caret else { throw Unreadable() }
        }
        guard nextIsString || next == .caret else { break }
        parts.append(try near())
      }
      guard !parts.isEmpty else { throw Unreadable() }
      return joined(parts, all: true)
    }

    private mutating func group() throws -> Need? {
      at += 1
      let need = try either()
      guard next == .close else { throw Unreadable() }
      at += 1
      return need
    }

    /// Past `text :`, `- text :`, `{a b} :`, `- {a b} :`, if that's what's next.
    private mutating func skipColumns() -> Bool {
      var i = at
      func token(_ i: Int) -> Token? { i < tokens.count ? tokens[i] : nil }
      func isString(_ i: Int) -> Bool {
        if case .string? = token(i) { return true }
        return false
      }
      if token(i) == .minus { i += 1 }
      if token(i) == .openBrace {
        i += 1
        while isString(i) { i += 1 }
        guard token(i) == .closeBrace else { return false }
        i += 1
      } else if isString(i) {
        i += 1
      } else {
        return false
      }
      guard token(i) == .colon else { return false }
      at = i + 1
      return true
    }

    private mutating func near() throws -> Need? {
      if next == .caret {
        at += 1
        return try phrase()
      }
      guard nextIsString, at + 1 < tokens.count, tokens[at + 1] == .open else { return try phrase() }
      // `NEAR(a "b c", 5)`: every word of every phrase.
      at += 2
      var parts: [Need?] = []
      while nextIsString { parts.append(try phrase()) }
      if next == .comma {
        at += 1
        guard nextIsString else { throw Unreadable() }
        at += 1
      }
      guard next == .close, !parts.isEmpty else { throw Unreadable() }
      at += 1
      return joined(parts, all: true)
    }

    private mutating func phrase() throws -> Need? {
      var parts: [Need?] = []
      while true {
        guard case .string(let text)? = next else { throw Unreadable() }
        at += 1
        let star = next == .star
        if star { at += 1 }
        let pieces = text.split(whereSeparator: { !($0.isLetter || $0.isNumber) })
        for (i, piece) in pieces.enumerated() {
          let word = (text: PackStore.folded(String(piece)), prefix: star && i == pieces.count - 1)
          guard !word.text.isEmpty else { continue }
          if let known = words.firstIndex(where: { $0 == word }) {
            parts.append(.word(known))
          } else {
            words.append(word)
            parts.append(.word(words.count - 1))
          }
        }
        guard next == .plus else { break }
        at += 1
      }
      return joined(parts, all: true)
    }
  }

  // What a plan uses of what a query says about the rows it wants (`idxNum`): constraints, in the
  // order their values are handed over; the order rows are to come in; the columns it reads.
  static let byQuery: Int32 = 1, bySegment: Int32 = 2, byStart: Int32 = 4, byEnd: Int32 = 8
  static let ascending: Int32 = 16, descending: Int32 = 32, readsText: Int32 = 64, readsBoxes: Int32 = 128, readsTimes: Int32 = 256
  static let fromStart: Int32 = 512, toEnd: Int32 = 1024

  static let module: UnsafePointer<sqlite3_module> = {
    let ptr = UnsafeMutablePointer<sqlite3_module>.allocate(capacity: 1)
    var m = sqlite3_module()
    m.iVersion = 0
    m.xConnect = { db, aux, _, _, table, _ in
      guard sqlite3_declare_vtab(db, "CREATE TABLE x(segment_id INTEGER, start REAL, \"end\" REAL, text TEXT, x REAL, y REAL, w REAL, h REAL, line INTEGER, query HIDDEN)") == SQLITE_OK
      else { return SQLITE_ERROR }
      let t = UnsafeMutablePointer<VTab>.allocate(capacity: 1)
      t.initialize(to: VTab(base: sqlite3_vtab(), owner: aux))
      table?.pointee = UnsafeMutableRawPointer(t).assumingMemoryBound(to: sqlite3_vtab.self)
      return SQLITE_OK
    }
    m.xDisconnect = { table in
      table.map { UnsafeMutableRawPointer($0).assumingMemoryBound(to: VTab.self) }?.deallocate()
      return SQLITE_OK
    }
    m.xBestIndex = { _, info in
      guard let info else { return SQLITE_ERROR }
      var plan: Int32 = 0, values: Int32 = 0
      // (In this order: what `xFilter` is handed is in it too.)
      for (bit, column, ops) in [(byQuery, Int32(9), [SQLITE_INDEX_CONSTRAINT_EQ]), (bySegment, Int32(0), [SQLITE_INDEX_CONSTRAINT_EQ]),
                                 (byStart, Int32(1), [SQLITE_INDEX_CONSTRAINT_LE, SQLITE_INDEX_CONSTRAINT_LT]),
                                 (byEnd, Int32(2), [SQLITE_INDEX_CONSTRAINT_GE, SQLITE_INDEX_CONSTRAINT_GT]),
                                 (fromStart, Int32(1), [SQLITE_INDEX_CONSTRAINT_GE, SQLITE_INDEX_CONSTRAINT_GT]),
                                 (toEnd, Int32(2), [SQLITE_INDEX_CONSTRAINT_LE, SQLITE_INDEX_CONSTRAINT_LT])] {
        for i in 0..<Int(info.pointee.nConstraint) {
          let c = info.pointee.aConstraint[i]
          guard c.iColumn == column, c.usable != 0, ops.contains(Int32(c.op)) else { continue }
          values += 1
          info.pointee.aConstraintUsage[i].argvIndex = values
          // (The words are looked for here; the rest SQLite checks again on each row.)
          info.pointee.aConstraintUsage[i].omit = bit == byQuery ? 1 : 0
          plan |= bit
          break
        }
      }
      // Rows in order of `start`, either way, if that's all the order asked for.
      if info.pointee.nOrderBy == 1, info.pointee.aOrderBy[0].iColumn == 1 {
        plan |= info.pointee.aOrderBy[0].desc != 0 ? descending : ascending
        info.pointee.orderByConsumed = 1
      }
      let used = info.pointee.colUsed
      if used & (1 << 3) != 0 { plan |= readsText }
      if used & 0xF0 != 0 { plan |= readsBoxes }
      let times = byStart | byEnd | fromStart | toEnd
      if used & 0b110 != 0 || plan & (times | ascending | descending) != 0 { plan |= readsTimes }
      info.pointee.idxNum = plan
      // (Bounded both ways in time: a stretch. One way: everything since, or until.)
      let stretch = plan & (byStart | toEnd) != 0 && plan & (byEnd | fromStart) != 0
      info.pointee.estimatedCost = plan & bySegment != 0 ? 100 : plan & byQuery != 0 ? 10_000 : stretch ? 100_000 : plan & times != 0 ? 5_000_000 : 1_000_000_000
      info.pointee.estimatedRows = plan & bySegment != 0 ? 3_000 : plan & byQuery != 0 ? 1_000 : stretch ? 10_000 : 10_000_000
      return SQLITE_OK
    }
    m.xOpen = { table, cursor in
      guard let owner = table.map({ UnsafeMutableRawPointer($0).assumingMemoryBound(to: VTab.self) })?.pointee.owner else { return SQLITE_ERROR }
      let reading = Reading(owner: Unmanaged<AgentIndex>.fromOpaque(owner).takeUnretainedValue())
      let c = UnsafeMutablePointer<Cursor>.allocate(capacity: 1)
      c.initialize(to: Cursor(base: sqlite3_vtab_cursor(), reading: Unmanaged.passRetained(reading).toOpaque()))
      cursor?.pointee = UnsafeMutableRawPointer(c).assumingMemoryBound(to: sqlite3_vtab_cursor.self)
      return SQLITE_OK
    }
    m.xClose = { cursor in
      guard let c = cursor.map({ UnsafeMutableRawPointer($0).assumingMemoryBound(to: Cursor.self) }) else { return SQLITE_OK }
      Unmanaged<Reading>.fromOpaque(c.pointee.reading).release()
      c.deallocate()
      return SQLITE_OK
    }
    m.xFilter = { cursor, plan, _, count, values in
      guard let r = reading(cursor) else { return SQLITE_ERROR }
      var given = (0..<Int(count)).map { values?[$0] }.makeIterator()
      r.query = nil
      r.startAtMost = .infinity
      r.endAtLeast = -.infinity
      r.startAtLeast = -.infinity
      r.endAtMost = .infinity
      r.failure = nil
      var only: Int64?
      if plan & byQuery != 0, let v = given.next() { r.query = sqlite3_value_text(v).map { String(cString: $0) } ?? "" }
      if plan & bySegment != 0, let v = given.next() { only = sqlite3_value_int64(v) }
      if plan & byStart != 0, let v = given.next() { r.startAtMost = sqlite3_value_double(v) }
      if plan & byEnd != 0, let v = given.next() { r.endAtLeast = sqlite3_value_double(v) }
      if plan & fromStart != 0, let v = given.next() { r.startAtLeast = sqlite3_value_double(v) }
      if plan & toEnd != 0, let v = given.next() { r.endAtMost = sqlite3_value_double(v) }
      r.order = plan & descending != 0 ? .descending : plan & ascending != 0 ? .ascending : .any
      r.wantsText = plan & readsText != 0
      r.wantsBoxes = plan & readsBoxes != 0
      r.wantsTimes = plan & readsTimes != 0
      r.plan(only: only)
      if r.failure == nil {
        r.at = -1
        _ = r.advance()
      }
      return failed(cursor, r)
    }
    m.xNext = { cursor in
      guard let r = reading(cursor) else { return SQLITE_ERROR }
      _ = r.advance()
      return failed(cursor, r)
    }
    m.xEof = { cursor in
      guard let r = reading(cursor) else { return 1 }
      return r.at >= r.rows.count ? 1 : 0
    }
    m.xColumn = { cursor, context, column in
      guard let r = reading(cursor), r.at < r.rows.count else { return SQLITE_ERROR }
      var row = r.rows[r.at]
      // (A column that wasn't said to be read, asked for after all: read now.)
      if (column == 3 && row.text == nil) || ((4...7).contains(column) && row.rect == nil) || ((1...2).contains(column) && !r.wantsTimes) {
        row = r.late(row)
        r.rows[r.at] = row
      }
      switch column {
      case 0: sqlite3_result_int64(context, row.segment)
      case 1: sqlite3_result_double(context, row.start)
      case 2: sqlite3_result_double(context, row.end)
      case 3:
        if let text = row.text { sqlite3_result_text(context, text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) } else { sqlite3_result_null(context) }
      case 4...7:
        guard let rect = row.rect else {
          sqlite3_result_null(context)
          break
        }
        sqlite3_result_double(context, column == 4 ? rect.left : column == 5 ? rect.top : column == 6 ? rect.across : rect.down)
      case 8: sqlite3_result_int64(context, Int64(row.line))
      default:
        if let q = r.query { sqlite3_result_text(context, q, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) } else { sqlite3_result_null(context) }
      }
      return SQLITE_OK
    }
    m.xRowid = { cursor, rowid in
      guard let r = reading(cursor), r.at < r.rows.count else { return SQLITE_ERROR }
      rowid?.pointee = r.rows[r.at].segment << 32 | Int64(r.rows[r.at].sighting)
      return SQLITE_OK
    }
    ptr.initialize(to: m)
    return UnsafePointer(ptr)
  }()

  struct VTab {
    var base: sqlite3_vtab
    var owner: UnsafeMutableRawPointer?
  }

  struct Cursor {
    var base: sqlite3_vtab_cursor
    var reading: UnsafeMutableRawPointer
  }

  /// SQLITE_OK, or, if asking FTS5 of the lines went wrong, an error with what it said (to whoever asked the query).
  static func failed(_ cursor: UnsafeMutablePointer<sqlite3_vtab_cursor>?, _ r: Reading) -> Int32 {
    guard let message = r.failure, let table = cursor?.pointee.pVtab else { return SQLITE_OK }
    sqlite3_free(table.pointee.zErrMsg)
    let bytes = Array(message.utf8CString)
    let copy = sqlite3_malloc(Int32(bytes.count))?.assumingMemoryBound(to: CChar.self)
    if let copy { bytes.withUnsafeBufferPointer { copy.update(from: $0.baseAddress!, count: bytes.count) } }
    table.pointee.zErrMsg = copy
    return SQLITE_ERROR
  }

  static func reading(_ cursor: UnsafeMutablePointer<sqlite3_vtab_cursor>?) -> Reading? {
    guard let c = cursor.map({ UnsafeMutableRawPointer($0).assumingMemoryBound(to: Cursor.self) }) else { return nil }
    return Unmanaged<Reading>.fromOpaque(c.pointee.reading).takeUnretainedValue()
  }
}
