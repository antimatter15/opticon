import Compression
import Foundation
import SQLite3

/// Another way to keep what was on screen than the tables the app began with (`lines`,
/// `line_spans` and their indexes). `TextDatabase` seals finished recordings into it (see
/// `TextStore.swift`: beside the old tables at first, to compare, then in their place).
/// `PackStoreTests` and `TextStoreTwinTests` check it against the old tables on made-up
/// recordings; `TextStoreProbe` measures both on a real library.
///
/// **The idea.** A finished recording never changes, so everything about its text can be written
/// once, small, in the order it's read, instead of as rows that every frame touches. And what's
/// asked of it is asked two ways: for whole screens (what's on a frame; a common word's every
/// appearance), and for a line or two out of millions (a rare word, a phrase, the newest thirty
/// of anything). So a recording is kept in parts that are read apart (PackParts.swift), under an
/// index that answers for a single line:
///
/// - **An index with a document a line** (`line_fts_<part>`, contentless FTS5 with each word's
///   place): the lines of a recording, each once. FTS5 itself says which lines match, exactly as
///   it did for `lines_fts`: phrases, NEAR, OR, NOT, `word*`. Lines are numbered one after another
///   as recordings are sealed (a line's number is its rowid), so a word's postings are differences
///   of a byte or two, and a small table (`seg_lines`) says which recording each number is in.
/// - **Each line's runs of frames** (`seg_sight`, `Runs`): a sighting is "from frame f0 for n
///   frames" (every span starts and ends on a frame, so no times are needed), with a directory
///   every sixteen lines: one line's runs are a few bytes read, not the recording's whole.
/// - **The lines' text in chunks** (`seg_text`, `TextChunks`): each compressed on its own and cut
///   to fill a page of the file, keyed by its first line's number: a line's text is one row and
///   some eight kilobytes to unpack.
/// - **Each sighting's box** (`seg_boxes`): 13-bit positions as differences, compressed whole;
///   read only when a place is asked for, or for everything on screen at a frame.
/// - **Frame times** (`seg_times`): a few hundred bytes a recording, read when it's needed.
/// - **Parts.** The index is several FTS5 tables, each 2,048 recordings. A search runs them at
///   once: FTS5 merges every word that starts with a prefix before it gives any rows, so one big
///   table makes a common prefix slow. A part that's full is made one piece, once.
/// - **Frames not sealed yet** keep their text as one small blob each (RecentStore.swift: a file
///   of their own with small pages): written when the frame is read, searched by reading. Sealing
///   turns a recording's frames into its parts and its lines' documents in one transaction, by
///   the app's own rules for what's one sighting.
///
/// A search for words: the index gives each word's lines, their runs give the frames, and words
/// on screen together are an AND of per-recording frame bitmaps (`Search`). SQL (`screen_text`,
/// ScreenTextTable.swift): the index gives the lines, and only those lines' runs, and their text
/// if it's selected, are read; rows come in order of time when that's asked, so a LIMIT reads the
/// newest recordings alone.
///
/// **Measured** on a library of 2.35 million frames (17,074 recordings, 57.3 million sightings;
/// 23.6 million lines counted a recording at a time, 11.3 million different ones), through the
/// app's own code (`TextStoreProbe`, an M2, warm):
///
///                                       as it was       this
///   the text and its indexes            7,848 MB        1,069 MB (the index of lines 414, text 297,
///                                                       boxes 228, runs 120, times 10)
///   the whole file                      8,118 MB        1,340 MB (frames and their indexes, 233 MB,
///                                                       are as they were)
///   the whole of what Playback asks, 84 searches (common words to rare, pairs, small words):
///     all of them                       112.4 s         13.6 s; the same results and stretches of
///                                                       time for all 84, and none slower than it was
///     "invoice"                         1.5 s           170 ms
///     "github"                          8.1 s           240 ms
///     "the"                             19.7 s          354 ms
///     "to be or not to be"              497 ms          295 ms
///   written per frame, sealing included 195 KB          12.4 KB (its row 2.4, its text 5.9, sealing 4.1)
///   sealing the library                                 182 s, then 22 s to drop the old tables
///   a frame's boxes (2,351 frames)      the same boxes, all of them, to 1/8192 of the screen
///
/// What agents ask in SQL, the same statement each way in one process (`lines_fts` joined to
/// `line_spans`, or `screen_text`), the same rows:
///
///                                       as it was       this
///   the newest 30 with app and window (the skill's recipe):
///     "kubernetes" (1,362 rows in all)  4.1 ms          2.1 ms
///     "error NOT github" (89,377)       147 ms          4.3 ms
///     "the" (2.2 million)               3.1 s           29 ms
///   the last week's rows with text:
///     "invoice OR receipt" (339)        18 ms           1.8 ms
///     "the" (92,553)                    13.4 s          110 ms
///   every row with its text:
///     "kubernetes" (1,362)              2.0 ms          5.4 ms
///     "github" (198,746)                5.7 s           258 ms
///   how many rows:
///     "kubernetes"                      0.24 ms         2.2 ms
///     "the"                             427 ms          227 ms
///   what's on screen at 235 moments     61 ms           40 ms
///
/// Of 70 such statements 48 are faster and 22 slower: the slower ones all ask for every row of a
/// word a few hundred recordings have (a count, or each row), which the tables answered from one
/// index and this answers a recording at a time (5 microseconds each, 60 with boxes): 2 to 80 ms
/// where it was 0.2 to 30. From a terminal (`OpticonQuery --sql`, a process a statement), against
/// `sqlite3` on the tables: a statement that reads nothing 5.2 ms against 3.5; "kubernetes"
/// counted 12.5 against 4.5; its newest 30, 9.9 against 8.1; "the", the newest 30, 43 ms against
/// 2.4 s. (The app's own program takes 10 ms longer to start than `OpticonQuery`: why there is one.)
///
/// **With a recording open** (half an hour at most, 900 frames), a statement asked of a
/// connection just opened reads that recording's frames, which aren't in the index: 18 ms more
/// when it asks for words (the frames are read for their lines; none could match), 35 to 40 ms
/// when it asks for rows of it (its sightings are worked out). The tables had those lines indexed
/// as they were captured, which is where 160 KB a frame went. A connection kept open (the MCP
/// server's) does it once for each new frame.
///
/// **What it gives up.**
/// - Text is no longer rows: `lines` and `line_spans` can't be queried by the sqlite3 tool
///   (`OpticonQuery --sql`, `Opticon --sql` and the MCP server's `sql` tool offer `screen_text` and
///   `frames` in their place).
/// - A statement that asks for every row of a rare word, or counts them, takes a few milliseconds
///   longer than it did, and one asked while a recording is open, up to 40 ms longer (above).
/// - A box is kept to 1/8192 of the screen, and one hanging more than an eighth of the screen
///   off an edge, or wider than the screen and a quarter, is cut to that (19 of 57 million).
/// - A recording can have at most 65,536 frames (the app's have up to 900, or 1,800 at a frame a
///   second).
///
/// **Other shapes tried**, same library, same answers:
/// - *A document for each run of frames* (every line on screen for exactly those frames, no word
///   places: what this was before): the index 241 MB, and a word's postings were its answer
///   (which frames), with nothing else read: "the" 250 ms for the whole of what Playback asks
///   where it's 354 now. But it couldn't answer for a line: SQL had each candidate recording
///   unpacked and its lines given to FTS5 a second time (0.2 to 5 s a statement), and a query of
///   small words read thousands of recordings (0.8 s for "to be or not to be").
/// - A recording's text, runs and boxes compressed as one blob (512 MB for the three, where
///   apart they're 645; a line's text then costs the whole recording unpacked, 150 KB).
/// - Text in chunks of other sizes: two to a page 85 MB more for half the unpacking; a recording's
///   text whole 40 MB less. Lines sorted before they're cut: 8% smaller chunks, for an order of
///   lines that then has to be kept as well. zlib: smaller in small chunks, 2.4 times slower to unpack.
/// - Runs so that a line on screen for the frames of one of the 8 or 64 lines before it is a
///   byte, or with lines on screen for the same frames put together: 92 to 102 MB where it's 113
///   (compressed whole: 50, and then a recording's runs are unpacked for a line).
/// - Several recordings in a row sharing their lines (Rewind's are five minutes each): six
///   together have 79% of the lines they have apart, forty-eight 66%: not worth packs that span recordings.
/// - Earlier: `line_spans` with `end` in its index (857 KB written a frame); small integer rows
///   kept by line, WITHOUT ROWID (1.6 GB, "the" 1.1 s); a document per sighting (1.35 GB); rowids
///   that say where a run is (an index twice the size); a prefix index instead of parts (400 MB
///   more for the same speed); LZMA (four times slower to open); a dictionary of lines per day.
/// A box's edges as plain numbers, by the rectangle's own fields: what CoreGraphics offers for
/// this (`minX`, `width`) would have every program that reads the index load CoreGraphics, and
/// `OpticonQuery` is to start in a couple of milliseconds. (Boxes here have their origin at the
/// top left and sizes that aren't negative.)
extension CGRect {
  var left: Double { Double(origin.x) }
  var top: Double { Double(origin.y) }
  var across: Double { Double(size.width) }
  var down: Double { Double(size.height) }

  init(left: Double, top: Double, across: Double, down: Double) {
    self.init(origin: CGPoint(x: CGFloat(left), y: CGFloat(top)), size: CGSize(width: CGFloat(across), height: CGFloat(down)))
  }
}

enum PackStore {
  static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  /// The version of the format recordings are sealed in: how a recording's parts are laid out in
  /// the store's tables, and what sealing works out for them (which lines read on from which,
  /// and so the order they're kept in and what's a document of the index). Each sealed recording
  /// says which it was sealed in (`seg_times.version`; in a file from before that was kept,
  /// they're all the first). A change to either is a new number here, and then:
  ///
  /// - A recording sealed in an older one is sealed again, one at a time in the background
  ///   (`TextDatabase.resealNext`, from the indexer's idle loop): from the old tables while the
  ///   index still has them, else from its own pack (`Store.reseal`), which is read as the
  ///   version it was sealed in keeps it. So what reads a version's parts (`Store.pack`, and what
  ///   a search and `delete` read) stays, told apart by the recording's version, for as long as
  ///   `oldestReadable` says that version can be read. Sealed again, a recording is in the
  ///   newest part of the index: the parts that leaves empty are dropped (`Store.dropEmptyPart`),
  ///   and the file made again without their room. (A library of 17,074 recordings, 2.35 million
  ///   frames: 153 s to seal them all again from their packs, 9 ms each.)
  /// - What's sealed in a version older than `oldestReadable` can't be read: an index that still
  ///   has the old tables discards what's sealed (`Store.discardAll`) and seals it all again from
  ///   them; one that hasn't isn't opened.
  /// - A build that finds a recording sealed in a newer version than it knows doesn't open the
  ///   index (nor search it, nor answer SQL on it), rather than misread it.
  static let version = 1
  /// The oldest version whose recordings can still be read here: searched, and sealed again from.
  static let oldestReadable = 1

  // MARK: Frames on screen

  /// When something was on screen in one recording: `v` has a bit per frame it's visible at, `c` a
  /// bit per frame from which it stays through to the next (one sighting covers both).
  struct Bits: Equatable {
    var v: [UInt64]
    var c: [UInt64]

    init(frames: Int) {
      let words = (frames + 63) / 64
      v = [UInt64](repeating: 0, count: words)
      c = [UInt64](repeating: 0, count: words)
    }

    /// Seen from frame `f0` for `n` frames in one stretch.
    mutating func add(_ f0: Int, _ n: Int) {
      var i = f0
      let stop = f0 + n
      while i < stop, i >> 6 < v.count {
        let bit = i & 63
        let take = min(64 - bit, stop - i)
        let mask: UInt64 = take == 64 ? ~0 : ((1 << UInt64(take)) - 1) << UInt64(bit)
        v[i >> 6] |= mask
        // (Joined to the next frame: all but the run's last.)
        c[i >> 6] |= i + take == stop ? mask & ~(1 << UInt64((stop - 1) & 63)) : mask
        i += take
      }
    }

    mutating func and(_ other: Bits) {
      for i in v.indices {
        v[i] &= i < other.v.count ? other.v[i] : 0
        c[i] &= i < other.c.count ? other.c[i] : 0
      }
    }

    var isEmpty: Bool { !v.contains { $0 != 0 } }
  }

  struct Stretch: Equatable {
    var start: TimeInterval
    var end: TimeInterval
  }

  /// The runs of frames in `bits` (first and last frame of each): frames one sighting after
  /// another covers without a break.
  static func runs(_ b: Bits, frames: Int) -> [(first: Int, last: Int)] {
    var out: [(first: Int, last: Int)] = []
    var open: Int?
    for i in 0..<min(frames, b.v.count * 64) {
      let on = b.v[i >> 6] >> UInt64(i & 63) & 1 == 1
      if on, open == nil { open = i }
      if let from = open, !(on && b.c[i >> 6] >> UInt64(i & 63) & 1 == 1) {
        out.append((from, on ? i : i - 1))
        open = nil
      }
    }
    if let from = open { out.append((from, min(frames, b.v.count * 64) - 1)) }
    return out
  }

  /// The stretches of time in `bits`, as the timeline shows them: stretches closer than `gap`
  /// seconds are one (`TextDatabase.rangeGap`).
  static func stretches(_ bits: [Int64: Bits], times: [Int64: [TimeInterval]], gap: TimeInterval = 5) -> [Stretch] {
    var out: [Stretch] = []
    for (seg, b) in bits {
      guard let t = times[seg] else { continue }
      var open: Int?
      for i in 0..<min(t.count, b.v.count * 64) {
        let on = b.v[i >> 6] >> UInt64(i & 63) & 1 == 1
        if on, open == nil { open = i }
        if let from = open, !(on && b.c[i >> 6] >> UInt64(i & 63) & 1 == 1) {
          out.append(Stretch(start: t[from], end: t[on ? i : i - 1]))
          open = nil
        }
      }
    }
    out.sort { $0.start < $1.start }
    var grouped: [Stretch] = []
    for r in out {
      if let last = grouped.last, r.start - last.end <= gap {
        if r.end > last.end { grouped[grouped.count - 1].end = r.end }
      } else {
        grouped.append(r)
      }
    }
    return grouped
  }

  /// A result: a stretch of time something was on screen, and its last frame (where Playback goes).
  struct Hit: Equatable {
    var start: TimeInterval
    var end: TimeInterval
    var segment: Int64
    var frame: Int
  }

  /// The results a search lists: stretches closer than `gap` seconds are one
  /// (`TextDatabase.resultGap`), newest first, at most `limit`.
  static func hits(_ bits: [Int64: Bits], times: [Int64: [TimeInterval]], gap: TimeInterval = 120, limit: Int = 300) -> [Hit] {
    var all: [Hit] = []
    for (seg, b) in bits {
      guard let t = times[seg] else { continue }
      var open: Int?
      for i in 0..<min(t.count, b.v.count * 64) {
        let on = b.v[i >> 6] >> UInt64(i & 63) & 1 == 1
        if on, open == nil { open = i }
        if let from = open, !(on && b.c[i >> 6] >> UInt64(i & 63) & 1 == 1) {
          all.append(Hit(start: t[from], end: t[on ? i : i - 1], segment: seg, frame: on ? i : i - 1))
          open = nil
        }
      }
    }
    all.sort { $0.start < $1.start }
    var grouped: [Hit] = []
    for h in all {
      if let last = grouped.last, h.start - last.end <= gap {
        if h.end >= last.end {
          grouped[grouped.count - 1].end = h.end
          grouped[grouped.count - 1].segment = h.segment
          grouped[grouped.count - 1].frame = h.frame
        }
      } else {
        grouped.append(h)
      }
    }
    return Array(grouped.reversed().prefix(limit))
  }

  // MARK: Bytes

  struct Writer {
    var bytes: [UInt8] = []

    mutating func varint(_ v: Int) {
      var x = UInt64(max(0, v))
      while x >= 0x80 {
        bytes.append(UInt8(x & 0x7f) | 0x80)
        x >>= 7
      }
      bytes.append(UInt8(x))
    }

    mutating func u16(_ v: UInt16) {
      bytes.append(UInt8(v & 0xff))
      bytes.append(UInt8(v >> 8))
    }

    mutating func f64(_ v: Double) {
      withUnsafeBytes(of: v.bitPattern.littleEndian) { bytes.append(contentsOf: $0) }
    }

    /// Frame times, exactly: the first, then each one's difference from the one before as the
    /// numbers they're stored as (a couple of seconds on is a few million steps: three or four bytes).
    init(times t: [TimeInterval]) {
      f64(t.first ?? 0)
      for i in t.indices.dropFirst() {
        let d = Int64(bitPattern: t[i].bitPattern) &- Int64(bitPattern: t[i - 1].bitPattern)
        var x = UInt64(bitPattern: (d << 1) ^ (d >> 63))
        while x >= 0x80 {
          bytes.append(UInt8(x & 0x7f) | 0x80)
          x >>= 7
        }
        bytes.append(UInt8(x))
      }
    }

    init() {}
  }

  /// Frame times as `Writer(times:)` wrote them.
  static func times(_ bytes: UnsafeBufferPointer<UInt8>, frames: Int) -> [TimeInterval] {
    guard let base = bytes.baseAddress, bytes.count >= 8, frames > 0 else { return [] }
    var r = Reader(base, count: bytes.count)
    var t = [r.f64()]
    t.reserveCapacity(min(frames, bytes.count))
    for _ in 1..<frames {
      guard r.at < bytes.count else { break }
      let z = r.varint64()
      guard !r.overflow else { break }
      let d = Int64(bitPattern: (z >> 1) ^ (0 &- (z & 1)))
      t.append(Double(bitPattern: UInt64(bitPattern: Int64(bitPattern: t[t.count - 1].bitPattern) &+ d)))
    }
    return t
  }

  struct Reader {
    let p: UnsafePointer<UInt8>
    let count: Int
    var at = 0
    var overflow = false

    init(_ p: UnsafePointer<UInt8>, count: Int) {
      self.p = p
      self.count = max(0, count)
    }

    mutating func varint() -> Int { Int(truncatingIfNeeded: varint64()) }

    mutating func varint64() -> UInt64 {
      var x: UInt64 = 0
      var shift: UInt64 = 0
      while true {
        guard at < count, shift < 64 else {
          overflow = true
          return 0
        }
        let b = p[at]
        at += 1
        x |= UInt64(b & 0x7f) << shift
        if b < 0x80 { return x }
        shift += 7
      }
    }

    mutating func slice(_ length: Int) -> UnsafeBufferPointer<UInt8>? {
      guard !overflow, length >= 0, at >= 0, at <= count - length else {
        overflow = true
        return nil
      }
      let out = UnsafeBufferPointer(start: p + at, count: length)
      at += length
      return out
    }

    mutating func u16() -> UInt16 {
      guard !overflow, at >= 0, at <= count - 2 else {
        overflow = true
        return 0
      }
      at += 2
      return UInt16(p[at - 2]) | UInt16(p[at - 1]) << 8
    }

    mutating func f64() -> Double {
      guard !overflow, at >= 0, at <= count - 8 else {
        overflow = true
        return 0
      }
      var bits: UInt64 = 0
      for i in 0..<8 { bits |= UInt64(p[at + i]) << UInt64(8 * i) }
      at += 8
      return Double(bitPattern: bits)
    }
  }

  static func compress(_ input: [UInt8]) -> [UInt8] {
    guard !input.isEmpty else { return [] }
    var out = [UInt8](repeating: 0, count: input.count + max(4096, input.count / 16))
    let n = compression_encode_buffer(&out, out.count, input, input.count, nil, COMPRESSION_LZFSE)
    out.removeLast(out.count - n)
    return out
  }

  static func decompress(_ p: UnsafeRawPointer?, _ count: Int, raw: Int) -> [UInt8] {
    guard raw > 0, count > 0, let p else { return [] }
    var out = [UInt8](repeating: 0, count: raw)
    let n = compression_decode_buffer(&out, raw, p.assumingMemoryBound(to: UInt8.self), count, nil, COMPRESSION_LZFSE)
    return n == raw ? out : []
  }

  // MARK: Packs

  /// A piece of text at a place. Positions are 16-bit steps of the frame's width and height (from
  /// an eighth outside it: boxes can hang over an edge); a pack keeps the top 13 bits.
  struct Box: Hashable {
    var text: String
    var x: UInt16, y: UInt16, w: UInt16, h: UInt16

    init(text: String, x: UInt16, y: UInt16, w: UInt16, h: UInt16) {
      self.text = text
      self.x = x; self.y = y; self.w = w; self.h = h
    }

    init(text: String, rect: CGRect) {
      self.init(text: text, x: Box.step(rect.left + 0.125), y: Box.step(rect.top + 0.125), w: Box.step(rect.across), h: Box.step(rect.down))
    }

    static func step(_ v: Double) -> UInt16 { UInt16(max(0, min(65535, (v * 52428).rounded()))) }

    var rect: CGRect {
      CGRect(left: Double(x) / 52428 - 0.125, top: Double(y) / 52428 - 0.125, across: Double(w) / 52428, down: Double(h) / 52428)
    }

    /// As a pack keeps it.
    var packed: Box { Box(text: text, x: x & ~7, y: y & ~7, w: w & ~7, h: h & ~7) }
  }

  struct Sighting: Equatable {
    var line: Int
    var f0: Int, n: Int
    var x: UInt16, y: UInt16, w: UInt16, h: UInt16
  }

  /// The most frames a sealed recording can have (the app's are at most 1,800: thirty minutes at a
  /// frame a second, its shortest interval; 900 at the usual two seconds).
  static let mostFrames = 1 << 16

  /// What a finished recording becomes.
  struct Sealed {
    /// First frame's time, then each frame's difference from the one before.
    var times: [UInt8]
    /// The recording unpacked, as `unpack` reads it: its lines' text, each line's runs of frames,
    /// each sighting's box. (`Store.add` keeps these apart: PackParts.swift.)
    var bytes: [UInt8]
  }

  /// Seals a recording from its lines (in the order they first appear) and each line's sightings.
  static func seal(times t: [TimeInterval], lines: [(text: String, sightings: [Sighting])]) -> Sealed {
    let tw = Writer(times: t)
    var w = Writer()
    w.varint(lines.count)
    for l in lines {
      let utf8 = Array(l.text.utf8)
      w.varint(utf8.count)
      w.bytes.append(contentsOf: utf8)
    }
    for l in lines {
      w.varint(l.sightings.count)
      var previous = 0
      for s in l.sightings {
        w.varint(max(0, s.f0 - previous))
        w.varint(max(0, s.n - 1))
        previous = s.f0
      }
    }
    // Boxes, a column at a time, as differences: from the line's previous sighting, or for its first
    // from the line before's first (lines down a page share a left edge and a height).
    for field in 0..<4 {
      var previousFirst = 0
      for l in lines {
        var previous = previousFirst
        for (k, s) in l.sightings.enumerated() {
          let v = Int(field == 0 ? s.x : field == 1 ? s.y : field == 2 ? s.w : s.h) >> 3
          let d = v - previous
          w.varint(d >= 0 ? d << 1 : (-d << 1) - 1)
          previous = v
          if k == 0 { previousFirst = v }
        }
      }
    }
    return Sealed(times: tw.bytes, bytes: w.bytes)
  }

  /// A recording's lines (in the order they first appear) and each line's sightings, from what was
  /// read on its frames (nil: a frame whose text wasn't read), deciding what's one sighting the way
  /// `TextDatabase.addLines` does while capturing: the same text within about five pixels of where
  /// it was (0.003 of the width, 0.005 of the height; it keeps the place it was first seen at), in
  /// the next frame that was read, no more than `TextDatabase.spanGap` seconds on. Of several open
  /// sightings it could be, it's the one first seen, and the others become part of it. A frame that
  /// wasn't read is taken to show what the frames either side of it both do.
  ///
  /// `links`, a number a frame: 1 where frames were deleted just before it (nothing goes on across
  /// that, as `TextDatabase.deleteFrames` leaves two spans), 2 where an inactive stretch was
  /// collapsed just before it (what's on both sides goes on, however long the stretch was).
  /// `fast`: which frames were read with fast recognition; a sighting is of one kind of reading
  /// (the app keeps fast spans apart, to replace them whole).
  static func sightings(times: [TimeInterval], frames: [[(text: String, rect: CGRect)]?], links: [Int]? = nil, fast: [Bool]? = nil)
    -> [(text: String, sightings: [Sighting])]
  {
    placedSightings(times: times, frames: frames, links: links, fast: fast).map { ($0.text, $0.sightings) }
  }

  /// The same, with each sighting's box as it was read where it was first seen (`rects`, one a
  /// sighting): what an open recording shows, before a pack rounds it.
  static func placedSightings(times: [TimeInterval], frames: [[(text: String, rect: CGRect)]?], links: [Int]? = nil, fast: [Bool]? = nil)
    -> [(text: String, sightings: [Sighting], rects: [CGRect])]
  {
    var texts = Texts()
    let numbered = frames.map { $0?.map { NumberedBox(text: texts.number($0.text), rect: $0.rect) } }
    return placedSightings(times: times, frames: numbered, texts: texts.texts, links: links, fast: fast)
  }

  /// The texts of a recording's boxes, each once, without the spaces at its ends, numbered as
  /// they're first met: a screen's lines are the same from frame to frame, and working out
  /// sightings compares them a hundred thousand times over.
  struct Texts {
    private(set) var texts: [String] = []
    /// By the text as it was read; -1: nothing but spaces.
    private var numbers: [String: Int] = [:]
    private var trimmed: [String: Int] = [:]

    mutating func number(_ read: String) -> Int {
      if let n = numbers[read] { return n }
      let text = read.trimmingCharacters(in: .whitespaces)
      var n = -1
      if !text.isEmpty {
        if let known = trimmed[text] {
          n = known
        } else {
          n = texts.count
          texts.append(text)
          trimmed[text] = n
        }
      }
      numbers[read] = n
      return n
    }
  }

  /// A box on a frame, its text by number (`Texts`).
  struct NumberedBox {
    var text: Int
    var rect: CGRect
  }

  /// The same from boxes whose texts are numbered (`texts`: each number's text).
  static func placedSightings(times: [TimeInterval], frames: [[NumberedBox]?], texts: [String], links: [Int]? = nil, fast: [Bool]? = nil)
    -> [(text: String, sightings: [Sighting], rects: [CGRect])]
  {
    struct Open {
      var at: Int  // index in `all`
      var x: Double, y: Double
    }
    var all: [(text: Int, box: Box, f0: Int, n: Int, rect: CGRect)] = []
    var gone = Set<Int>()  // sightings that became part of another
    var open: [Int: [Open]] = [:]
    var lastRead = -1
    var cut = false, joined = false  // since the last frame that was read
    for (i, read) in frames.enumerated() {
      if let links {
        if links[i] == 1 { cut = true } else if links[i] == 2 { joined = true }
      }
      guard let boxes = read else { continue }
      let continues = lastRead >= 0 && !cut && (fast.map { $0[i] == $0[lastRead] } ?? true) && (joined || times[i] - times[lastRead] <= 25)
      cut = false
      joined = false
      var still: [Int: [Open]] = [:]
      still.reserveCapacity(boxes.count)
      for b in boxes where b.text >= 0 {
        let x = b.rect.left, y = b.rect.top
        var near: [Open] = []
        if continues, let candidates = open[b.text] {
          for o in candidates where abs(o.x - x) < 0.003 && abs(o.y - y) < 0.005 { near.append(o) }
          if near.count > 1 { near.sort { $0.at < $1.at } }
        }
        if let o = near.first {
          for other in near.dropFirst() {
            all[o.at].f0 = min(all[o.at].f0, all[other.at].f0)
            gone.insert(other.at)
          }
          open[b.text]!.removeAll { candidate in near.contains { $0.at == candidate.at } }
          all[o.at].n = i - all[o.at].f0 + 1
          still[b.text, default: []].append(o)
        } else {
          still[b.text, default: []].append(Open(at: all.count, x: x, y: y))
          all.append((b.text, Box(text: "", rect: b.rect).packed, i, 1, b.rect))
        }
      }
      open = still
      lastRead = i
    }
    // Lines in the order they first appear, each with its sightings in order of time.
    var order: [Int] = []
    var byLine: [Int: [(sighting: Sighting, rect: CGRect)]] = [:]
    for (at, s) in all.enumerated() where !gone.contains(at) {
      if byLine[s.text] == nil { order.append(s.text) }
      byLine[s.text, default: []].append((Sighting(line: 0, f0: s.f0, n: s.n, x: s.box.x, y: s.box.y, w: s.box.w, h: s.box.h), s.rect))
    }
    return order.map { text in
      let sorted = byLine[text]!.sorted { $0.sighting.f0 < $1.sighting.f0 }
      return (texts[text], sorted.map(\.sighting), sorted.map(\.rect))
    }
  }

  /// The same from boxes (places already rounded to 16-bit steps: right at the edge of "the same
  /// place" that can decide differently from the places as they were read).
  static func sightings(times: [TimeInterval], frames: [[Box]?]) -> [(text: String, sightings: [Sighting])] {
    sightings(times: times, frames: frames.map { $0?.map { (text: $0.text, rect: $0.rect) } })
  }

  /// Seals a recording from its frames' boxes.
  static func seal(times: [TimeInterval], frames: [[Box]?]) -> Sealed {
    seal(times: times, lines: sightings(times: times, frames: frames))
  }

  /// A pack's lines and sightings.
  static func unpack(_ raw: [UInt8]) -> (lines: [String], sightings: [Sighting]) {
    guard !raw.isEmpty else { return ([], []) }
    return raw.withUnsafeBufferPointer { buf in
      guard let base = buf.baseAddress else { return ([], []) }
      var r = Reader(base, count: buf.count)
      let n = r.varint()
      guard !r.overflow, n >= 0, n <= buf.count else { return ([], []) }
      var lines: [String] = []
      lines.reserveCapacity(n)
      for _ in 0..<n {
        let len = r.varint()
        guard let slice = r.slice(len) else { return ([], []) }
        lines.append(String(decoding: slice, as: UTF8.self))
      }
      var sightings: [Sighting] = []
      var counts: [Int] = []
      counts.reserveCapacity(n)
      for line in 0..<n {
        let runs = r.varint()
        guard !r.overflow, runs >= 0, runs <= buf.count else { return ([], []) }
        counts.append(runs)
        var f0 = 0
        for _ in 0..<runs {
          let df = r.varint(), dn = r.varint()
          guard !r.overflow, df >= 0, dn >= 0 else { return ([], []) }
          f0 += df
          sightings.append(Sighting(line: line, f0: f0, n: dn + 1, x: 0, y: 0, w: 0, h: 0))
        }
      }
      for field in 0..<4 {
        var i = 0
        var previousFirst = 0
        for runs in counts {
          var previous = previousFirst
          for k in 0..<runs {
            let z = r.varint()
            guard !r.overflow, i < sightings.count else { return ([], []) }
            let v = previous + (z & 1 == 0 ? z >> 1 : -((z + 1) >> 1))
            previous = v
            if k == 0 { previousFirst = v }
            let step = UInt16(truncatingIfNeeded: v << 3)
            switch field {
            case 0: sightings[i].x = step
            case 1: sightings[i].y = step
            case 2: sightings[i].w = step
            default: sightings[i].h = step
            }
            i += 1
          }
        }
      }
      return (lines, sightings)
    }
  }

  /// How many sightings (a line's text, its run of frames and its box) are in one pack and not
  /// in the other, each way: both zero when they hold the same thing, in whatever order.
  /// `placed` false: whatever the boxes (only which lines, on which frames).
  static func difference(_ first: [UInt8], _ second: [UInt8], placed: Bool = true) -> (onlyFirst: Int, onlySecond: Int) {
    struct Key: Hashable {
      var text: String
      var f0: Int, n: Int
      var x: UInt16, y: UInt16, w: UInt16, h: UInt16
    }
    func counts(_ raw: [UInt8]) -> [Key: Int] {
      let (lines, sightings) = unpack(raw)
      var out: [Key: Int] = [:]
      for s in sightings {
        out[placed ? Key(text: lines[s.line], f0: s.f0, n: s.n, x: s.x, y: s.y, w: s.w, h: s.h) : Key(text: lines[s.line], f0: s.f0, n: s.n, x: 0, y: 0, w: 0, h: 0), default: 0] += 1
      }
      return out
    }
    let a = counts(first), b = counts(second)
    var onlyFirst = 0, onlySecond = 0
    for (k, n) in a { onlyFirst += max(0, n - (b[k] ?? 0)) }
    for (k, n) in b { onlySecond += max(0, n - (a[k] ?? 0)) }
    return (onlyFirst, onlySecond)
  }

  /// A sealed recording without some of its frames (`removed`, a run of frame numbers), the rest
  /// renumbered: what deleting part of a recording, or collapsing an idle stretch of it, does to its
  /// pack (the video is rewritten without those frames at the same time).
  /// - Deleted (`collapsed` false, as `TextDatabase.deleteFrames`): a sighting that went on across
  ///   them is two sightings, one before and one after.
  /// - Collapsed (as `TextDatabase.collapseIdle`: the frames strictly between two that are kept, the
  ///   screen taken not to have changed): a sighting across them is still one; one that began among
  ///   them begins at the frame kept after, one that ended among them ends at the frame kept
  ///   before, and one wholly among them is gone.
  static func removing(_ removed: Range<Int>, collapsed: Bool, times: [TimeInterval], pack raw: [UInt8]) -> (times: [TimeInterval], sealed: Sealed) {
    let (lines, sightings) = unpack(raw)
    var kept = [[Sighting]](repeating: [], count: lines.count)
    let shift = removed.count
    func moved(_ frame: Int) -> Int { frame >= removed.upperBound ? frame - shift : frame }
    for s in sightings {
      var a = s.f0, b = s.f0 + s.n - 1
      func piece(_ from: Int, _ to: Int) {
        var p = s
        p.f0 = moved(from)
        p.n = moved(to) - moved(from) + 1
        kept[s.line].append(p)
      }
      if collapsed {
        if a >= removed.lowerBound, b < removed.upperBound { continue }
        if removed.contains(a) { a = removed.upperBound }
        if removed.contains(b) { b = removed.lowerBound - 1 }
        piece(a, b)
      } else {
        if a < removed.lowerBound { piece(a, min(b, removed.lowerBound - 1)) }
        if b >= removed.upperBound { piece(max(a, removed.upperBound), b) }
      }
    }
    let left = times.enumerated().filter { !removed.contains($0.offset) }.map(\.element)
    let named = zip(lines, kept).filter { !$0.1.isEmpty }.map { (text: $0.0, sightings: $0.1.sorted { $0.f0 < $1.f0 }) }
    return (left, seal(times: left, lines: named))
  }

  /// The boxes on screen at one frame, straight from a pack: only the lines that are on screen then
  /// are made into strings (a recording has over a thousand, a frame under a hundred).
  static func boxes(in raw: [UInt8], at frame: Int) -> [Box] { placedBoxes(in: raw, at: frame).map(\.box) }

  /// The same, each with the frame its sighting began at.
  static func placedBoxes(in raw: [UInt8], at frame: Int) -> [(box: Box, since: Int)] {
    guard !raw.isEmpty else { return [] }
    return raw.withUnsafeBufferPointer { buf in
      guard let base = buf.baseAddress else { return [] }
      var r = Reader(base, count: buf.count)
      let n = r.varint()
      guard !r.overflow, n >= 0, n <= buf.count else { return [] }
      var texts = [(at: Int, length: Int)](repeating: (0, 0), count: n)
      for i in 0..<n {
        let len = r.varint()
        let start = r.at
        guard r.slice(len) != nil else { return [] }
        texts[i] = (start, len)
      }
      // Which sightings (by their place in the pack) cover the frame, and how many each line has.
      var counts = [Int](repeating: 0, count: n)
      var visible: [(sighting: Int, line: Int, since: Int)] = []
      var ordinal = 0
      for line in 0..<n {
        let runs = r.varint()
        guard !r.overflow, runs >= 0, runs <= buf.count else { return [] }
        counts[line] = runs
        var f0 = 0
        for _ in 0..<runs {
          let df = r.varint(), dn = r.varint()
          guard !r.overflow, df >= 0, dn >= 0 else { return [] }
          f0 += df
          let length = dn + 1
          if frame >= f0, frame < f0 + length { visible.append((ordinal, line, f0)) }
          ordinal += 1
        }
      }
      guard !visible.isEmpty else { return [] }
      // The four columns of differences, read through; the wanted sightings' values kept.
      var values = [[Int]](repeating: [Int](repeating: 0, count: visible.count), count: 4)
      for field in 0..<4 {
        var i = 0, next = 0
        var previousFirst = 0
        for runs in counts {
          var previous = previousFirst
          for k in 0..<runs {
            let z = r.varint()
            guard !r.overflow else { return [] }
            previous += z & 1 == 0 ? z >> 1 : -((z + 1) >> 1)
            if k == 0 { previousFirst = previous }
            if next < visible.count, visible[next].sighting == i {
              values[field][next] = previous
              next += 1
            }
            i += 1
          }
        }
      }
      return visible.indices.map { k in
        let t = texts[visible[k].line]
        return (Box(text: String(decoding: UnsafeBufferPointer(start: base + t.at, count: t.length), as: UTF8.self),
                    x: UInt16(truncatingIfNeeded: values[0][k] << 3), y: UInt16(truncatingIfNeeded: values[1][k] << 3),
                    w: UInt16(truncatingIfNeeded: values[2][k] << 3), h: UInt16(truncatingIfNeeded: values[3][k] << 3)), visible[k].since)
      }
    }
  }

  // MARK: A frame's text, before its recording is sealed

  /// A line on a frame as it was read, exactly (what's the same place from one frame to the next
  /// is decided on these, as the app decides it; a pack rounds them when the recording is sealed).
  struct FrameBox: Hashable {
    var text: String
    var x: Double, y: Double, w: Double, h: Double

    init(text: String, rect: CGRect) {
      self.text = text
      x = rect.left
      y = rect.top
      w = rect.across
      h = rect.down
    }

    init(text: String, x: Double, y: Double, w: Double, h: Double) {
      self.text = text
      self.x = x; self.y = y; self.w = w; self.h = h
    }

    var rect: CGRect { CGRect(left: x, top: y, across: w, down: h) }
  }

  /// What a frame showed, as one compressed blob (how an open recording's text is kept).
  static func encode(boxes: [FrameBox]) -> (raw: Int, bytes: [UInt8]) {
    var w = Writer()
    w.varint(boxes.count)
    for b in boxes {
      let utf8 = Array(b.text.utf8)
      w.varint(utf8.count)
      w.bytes.append(contentsOf: utf8)
    }
    for b in boxes { w.f64(b.x) }
    for b in boxes { w.f64(b.y) }
    for b in boxes { w.f64(b.w) }
    for b in boxes { w.f64(b.h) }
    return (w.bytes.count, compress(w.bytes))
  }

  /// What a frame showed, as what's the same as on another frame (`base`: which of its boxes) and
  /// what isn't: most of a screen is where it was a few frames ago. `same`: how many were.
  static func encode(boxes: [FrameBox], against base: [FrameBox]) -> (raw: Int, bytes: [UInt8], same: Int) {
    var places: [FrameBox: [Int]] = [:]
    for (k, b) in base.enumerated().reversed() { places[b, default: []].append(k) }
    var w = Writer()
    w.varint(boxes.count)
    var new: [FrameBox] = []
    for b in boxes {
      if let k = places[b]?.popLast() {
        w.varint(k + 1)
      } else {
        w.varint(0)
        new.append(b)
      }
    }
    for b in new {
      let utf8 = Array(b.text.utf8)
      w.varint(utf8.count)
      w.bytes.append(contentsOf: utf8)
    }
    for b in new { w.f64(b.x) }
    for b in new { w.f64(b.y) }
    for b in new { w.f64(b.w) }
    for b in new { w.f64(b.h) }
    return (w.bytes.count, compress(w.bytes), boxes.count - new.count)
  }

  /// A frame's boxes from a blob written against another frame's (`base`). Nil if it doesn't fit them.
  static func decode(boxes raw: [UInt8], against base: [FrameBox]) -> [FrameBox]? {
    guard !raw.isEmpty else { return [] }
    return raw.withUnsafeBufferPointer { buf -> [FrameBox]? in
      guard let ptr = buf.baseAddress else { return nil }
      var r = Reader(ptr, count: buf.count)
      let n = r.varint()
      guard !r.overflow, n >= 0, n <= buf.count else { return nil }
      var refs: [Int] = []
      refs.reserveCapacity(n)
      for _ in 0..<n {
        let ref = r.varint()
        guard !r.overflow, ref >= 0, ref <= base.count else { return nil }
        refs.append(ref)
      }
      let fresh = refs.filter { $0 == 0 }.count
      var texts: [String] = []
      texts.reserveCapacity(fresh)
      for _ in 0..<fresh {
        let len = r.varint()
        guard let slice = r.slice(len) else { return nil }
        texts.append(String(decoding: slice, as: UTF8.self))
      }
      guard r.at <= buf.count - fresh * 32 else { return nil }
      let xs = (0..<fresh).map { _ in r.f64() }
      let ys = (0..<fresh).map { _ in r.f64() }
      let ws = (0..<fresh).map { _ in r.f64() }
      let hs = (0..<fresh).map { _ in r.f64() }
      guard !r.overflow else { return nil }
      var next = 0
      return refs.map { ref in
        if ref > 0 { return base[ref - 1] }
        defer { next += 1 }
        return FrameBox(text: texts[next], x: xs[next], y: ys[next], w: ws[next], h: hs[next])
      }
    }
  }

  /// A frame's boxes, texts numbered (`Texts`), from a blob holding them whole (`encode(boxes:)`).
  static func decode(numbered raw: [UInt8], _ texts: inout Texts) -> [NumberedBox] {
    guard !raw.isEmpty else { return [] }
    return raw.withUnsafeBufferPointer { buf in
      guard let ptr = buf.baseAddress else { return [] }
      var r = Reader(ptr, count: buf.count)
      let n = r.varint()
      guard !r.overflow, n >= 0, n <= buf.count / 32 else { return [] }
      var out: [NumberedBox] = []
      out.reserveCapacity(n)
      for _ in 0..<n {
        let length = r.varint()
        guard let slice = r.slice(length) else { return [] }
        out.append(NumberedBox(text: texts.number(String(decoding: slice, as: UTF8.self)), rect: CGRect(left: 0, top: 0, across: 0, down: 0)))
      }
      // (Four columns: every box's left edge, then every top, width and height.)
      let at = r.at
      guard at <= buf.count - n * 32 else { return [] }
      func value(_ column: Int, _ k: Int) -> Double {
        var p = Reader(ptr, count: buf.count)
        p.at = at + (column * n + k) * 8
        return p.f64()
      }
      for k in 0..<n { out[k].rect = CGRect(left: value(0, k), top: value(1, k), across: value(2, k), down: value(3, k)) }
      return out
    }
  }

  /// The same from a blob written against another frame's boxes (`encode(boxes:against:)`). Nil if it doesn't fit them.
  static func decode(numbered raw: [UInt8], against base: [NumberedBox], _ texts: inout Texts) -> [NumberedBox]? {
    guard !raw.isEmpty else { return [] }
    return raw.withUnsafeBufferPointer { buf -> [NumberedBox]? in
      guard let ptr = buf.baseAddress else { return nil }
      var r = Reader(ptr, count: buf.count)
      let n = r.varint()
      guard !r.overflow, n >= 0, n <= buf.count else { return nil }
      var out: [NumberedBox] = []
      out.reserveCapacity(n)
      var fresh: [Int] = []
      for k in 0..<n {
        let ref = r.varint()
        guard !r.overflow, ref >= 0, ref <= base.count else { return nil }
        if ref > 0 {
          out.append(base[ref - 1])
        } else {
          fresh.append(k)
          out.append(NumberedBox(text: -1, rect: CGRect(left: 0, top: 0, across: 0, down: 0)))
        }
      }
      for k in fresh {
        let length = r.varint()
        guard let slice = r.slice(length) else { return nil }
        out[k].text = texts.number(String(decoding: slice, as: UTF8.self))
      }
      let at = r.at, count = fresh.count
      guard at <= buf.count - count * 32 else { return nil }
      func value(_ column: Int, _ k: Int) -> Double {
        var p = Reader(ptr, count: buf.count)
        p.at = at + (column * count + k) * 8
        return p.f64()
      }
      for (j, k) in fresh.enumerated() { out[k].rect = CGRect(left: value(0, j), top: value(1, j), across: value(2, j), down: value(3, j)) }
      return out
    }
  }

  static func decode(boxes raw: [UInt8]) -> [FrameBox] {
    guard !raw.isEmpty else { return [] }
    return raw.withUnsafeBufferPointer { buf in
      guard let ptr = buf.baseAddress else { return [] }
      var r = Reader(ptr, count: buf.count)
      let n = r.varint()
      guard !r.overflow, n >= 0, n <= buf.count / 32 else { return [] }
      var texts: [String] = []
      texts.reserveCapacity(n)
      for _ in 0..<n {
        let len = r.varint()
        guard let slice = r.slice(len) else { return [] }
        texts.append(String(decoding: slice, as: UTF8.self))
      }
      guard r.at <= buf.count - n * 32 else { return [] }
      let xs = (0..<n).map { _ in r.f64() }
      let ys = (0..<n).map { _ in r.f64() }
      let ws = (0..<n).map { _ in r.f64() }
      return (0..<n).map { FrameBox(text: texts[$0], x: xs[$0], y: ys[$0], w: ws[$0], h: r.f64()) }
    }
  }

  static func encode(frame boxes: [Box]) -> (raw: Int, bytes: [UInt8]) {
    var w = Writer()
    w.varint(boxes.count)
    for b in boxes {
      let utf8 = Array(b.text.utf8)
      w.varint(utf8.count)
      w.bytes.append(contentsOf: utf8)
    }
    for b in boxes { w.u16(b.x); w.u16(b.y); w.u16(b.w); w.u16(b.h) }
    return (w.bytes.count, compress(w.bytes))
  }

  static func decode(frame raw: [UInt8]) -> [Box] {
    guard !raw.isEmpty else { return [] }
    return raw.withUnsafeBufferPointer { buf in
      guard let ptr = buf.baseAddress else { return [] }
      var r = Reader(ptr, count: buf.count)
      let n = r.varint()
      guard !r.overflow, n >= 0, n <= buf.count / 8 else { return [] }
      var texts: [String] = []
      texts.reserveCapacity(n)
      for _ in 0..<n {
        let len = r.varint()
        guard let slice = r.slice(len) else { return [] }
        texts.append(String(decoding: slice, as: UTF8.self))
      }
      guard r.at <= buf.count - n * 8 else { return [] }
      return texts.map { Box(text: $0, x: r.u16(), y: r.u16(), w: r.u16(), h: r.u16()) }
    }
  }

  /// Which of `words` (lowercase UTF-8) start a word of `text`, as the index's prefix match would say.
  static func wordStarts(in text: String, of words: [[UInt8]]) -> [Bool] {
    var bytes = Array(text.utf8)
    if bytes.contains(where: { $0 >= 0x80 }) {
      // Accents and other scripts: compared as the index does, and what isn't a letter or a digit there
      // (a curly quote, a dash, a non-breaking space) ends a word, as a space would.
      bytes = []
      for scalar in folded(text).unicodeScalars {
        if scalar.isASCII || CharacterSet.alphanumerics.contains(scalar) {
          bytes.append(contentsOf: String(scalar).utf8)
        } else {
          bytes.append(0x20)
        }
      }
    }
    func isWord(_ b: UInt8) -> Bool { (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b >= 0x80 }
    var found = [Bool](repeating: false, count: words.count)
    var missing = words.count
    var i = 0
    while i < bytes.count, missing > 0 {
      if isWord(bytes[i]), i == 0 || !isWord(bytes[i - 1]) {
        for (n, w) in words.enumerated() where !found[n] && i + w.count <= bytes.count {
          var same = true
          for k in 0..<w.count {
            let b = bytes[i + k]
            if (b >= 0x41 && b <= 0x5A ? b + 0x20 : b) != w[k] { same = false; break }
          }
          if same { found[n] = true; missing -= 1 }
        }
      }
      i += 1
    }
    return found
  }

  /// Which of `words` (lowercase, ASCII) start a word of `text`: how unsealed frames are searched.
  /// (ASCII only here; the app's `TextDatabase.wordStarts` folds accents as the index does.)
  static func wordStarts(_ text: UnsafeBufferPointer<UInt8>, _ words: [[UInt8]], found: inout [Bool]) {
    func isWord(_ b: UInt8) -> Bool { (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b >= 0x80 }
    var i = 0
    while i < text.count {
      if isWord(text[i]), i == 0 || !isWord(text[i - 1]) {
        for (k, w) in words.enumerated() where !found[k] && i + w.count <= text.count {
          var same = true
          for j in 0..<w.count where (text[i + j] >= 0x41 && text[i + j] <= 0x5A ? text[i + j] + 0x20 : text[i + j]) != w[j] {
            same = false
            break
          }
          if same { found[k] = true }
        }
      }
      i += 1
    }
  }

  // MARK: The store

  /// A connection to a pack store, for writing it and for reading packs.
  final class Store {
    let path: String
    private(set) var db: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    /// Recordings to a part of the index.
    let perPart: Int
    /// Whether the connection is this store's own (closed with it), or one it was given.
    private let owned: Bool
    /// Whether the store also keeps what only the prototype does: frames as runs of contexts, and
    /// the text of frames not sealed yet (the app keeps its frames in `frames`, and open
    /// recordings in a file of their own).
    private let extras: Bool

    /// The tables of sealed recordings.
    static let tables = """
      -- (`part`: which part of the index its lines are in. `version`: the version of the format
      -- it was sealed in, `PackStore.version` at the time.)
      CREATE TABLE IF NOT EXISTS seg_times(segment_id INTEGER PRIMARY KEY, frames INTEGER NOT NULL, part INTEGER NOT NULL, times BLOB NOT NULL,
                                           version INTEGER NOT NULL DEFAULT 1);
      -- Lines are numbered one after another as recordings are added: a line's number is its rowid
      -- in the index, and a chunk of text's is its first line's. `first`: a recording's first line
      -- (a recording with no text has no row here). `numbering`: the next number to give, and a
      -- count of the changes to what's sealed (a search that holds the numbers reads them again
      -- when it has moved).
      -- (Small, to be read whole: with each recording's part of the index, and its first and last frames' times.)
      CREATE TABLE IF NOT EXISTS seg_lines(first INTEGER PRIMARY KEY, segment_id INTEGER NOT NULL UNIQUE, lines INTEGER NOT NULL,
                                           sightings INTEGER NOT NULL, frames INTEGER NOT NULL, part INTEGER NOT NULL,
                                           start REAL NOT NULL, "end" REAL NOT NULL);
      CREATE TABLE IF NOT EXISTS numbering(next INTEGER NOT NULL, generation INTEGER NOT NULL DEFAULT 0);
      INSERT INTO numbering(next) SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM numbering);
      -- A recording's lines' runs of frames (`Runs`), each sighting's box (`kept`: four columns of
      -- differences), and the lines' text in chunks (`TextChunks`; `id`: its first line's number).
      CREATE TABLE IF NOT EXISTS seg_sight(segment_id INTEGER PRIMARY KEY, runs BLOB NOT NULL);
      CREATE TABLE IF NOT EXISTS seg_boxes(segment_id INTEGER PRIMARY KEY, boxes BLOB NOT NULL);
      CREATE TABLE IF NOT EXISTS seg_text(id INTEGER PRIMARY KEY, chunk BLOB NOT NULL);
      CREATE TABLE IF NOT EXISTS parts(part INTEGER PRIMARY KEY, recordings INTEGER NOT NULL);
      -- Passages (Passages.swift): the lines of a recording that read on from one another. A
      -- recording has each passage's lines one after another, in the order they're read. A passage is one
      -- document in `passage_fts_<part>`, with the number of its first line, and its lines aren't
      -- in `line_fts_<part>`: a line is in the index once, alone or with the lines it's read with.
      -- `seg_passages`, by the number of a recording's last line (so the recording a line is in
      -- is the first at or after it, and the ones after follow): how many lines the recording
      -- has, how many passages; for each, how many lines after the one before it begins; how many
      -- lines it is, doubled; and how many words each of them is to the index, a byte each (or,
      -- the doubled count plus one, each as a number of any size: a line of 255 words or more).
      CREATE TABLE IF NOT EXISTS seg_passages(last INTEGER PRIMARY KEY, passages BLOB NOT NULL);
      """

    /// Whether this connection has been given `passage_each` (Passages.swift), what that hands
    /// the passages a query matches to, and whether it has the index that lines are asked again in (`judge`).
    var offersPassages = false
    let sink = PassageSink()
    private var judges = false

    init(path: String, perPart: Int = 2048, readOnly: Bool = false) throws {
      self.path = path
      self.perPart = perPart
      owned = true
      extras = true
      guard sqlite3_open_v2(path, &db, readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
        throw Failure(description: "can't open \(path)")
      }
      sqlite3_busy_timeout(db, 5000)
      if !readOnly {
        try exec("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA secure_delete = ON")
        try exec(Self.tables)
        try keepVersions()
        try exec("""
          -- A sealed recording's frames besides their times: which context (app, window, URL) each run
          -- of them had, as (context + 1, or 0 for none; how many frames) pairs; and which recordings
          -- each context is in, to find the frames of a matching app, title or URL.
          CREATE TABLE IF NOT EXISTS seg_frames(segment_id INTEGER PRIMARY KEY, contexts BLOB NOT NULL);
          CREATE TABLE IF NOT EXISTS context_segments(context_id INTEGER NOT NULL, segment_id INTEGER NOT NULL, PRIMARY KEY(context_id, segment_id)) WITHOUT ROWID;
          -- A frame's text until its recording is sealed (id = recording << 16 | frame), with when it
          -- was captured. A plain table: a row of a kilobyte or two stays whole in its page.
          CREATE TABLE IF NOT EXISTS frame_text(id INTEGER PRIMARY KEY, time REAL NOT NULL, raw INTEGER NOT NULL, text BLOB NOT NULL);
          """)
      }
    }

    /// The sealed recordings of a database that's open already (the app's index), on its own
    /// connection: what's added or deleted here can be part of that connection's transactions
    /// (`inTransaction`). Makes the tables if `create`.
    init(adopting db: OpaquePointer?, path: String, perPart: Int = 2048, create: Bool = true) throws {
      self.path = path
      self.perPart = perPart
      owned = false
      extras = false
      self.db = db
      if create {
        try exec(Self.tables)
        try keepVersions()
      }
    }

    deinit {
      for (_, s) in statements { sqlite3_finalize(s) }
      if owned { sqlite3_close_v2(db) }
    }

    /// Lets go of the statements kept ready (before the connection is closed, or the file rebuilt).
    func forgetStatements() {
      for (_, s) in statements { sqlite3_finalize(s) }
      statements.removeAll()
    }

    func exec(_ sql: String) throws {
      var err: UnsafeMutablePointer<CChar>?
      guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
        defer { sqlite3_free(err) }
        throw Failure(description: "\(err.map { String(cString: $0) } ?? "?") in \(sql.prefix(120))")
      }
    }

    func prepared(_ sql: String) throws -> OpaquePointer {
      if let s = statements[sql] {
        sqlite3_reset(s)
        return s
      }
      var s: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else {
        throw Failure(description: "\(String(cString: sqlite3_errmsg(db))) in \(sql.prefix(120))")
      }
      statements[sql] = s
      return s
    }

    private func done(_ s: OpaquePointer) throws {
      guard sqlite3_step(s) == SQLITE_DONE else { throw Failure(description: String(cString: sqlite3_errmsg(db))) }
      sqlite3_reset(s)
    }

    func scalar(_ sql: String) -> Int64 {
      guard let s = try? prepared(sql) else { return 0 }
      defer { sqlite3_reset(s) }
      return sqlite3_step(s) == SQLITE_ROW ? sqlite3_column_int64(s, 0) : 0
    }

    /// The part of the index a new recording's documents go in: the newest, or a new one once that's full.
    private func partForNew() throws -> Int64 {
      let s = try prepared("SELECT part, recordings FROM parts ORDER BY part DESC LIMIT 1")
      var part: Int64 = -1, count = 0
      if sqlite3_step(s) == SQLITE_ROW {
        part = sqlite3_column_int64(s, 0)
        count = Int(sqlite3_column_int64(s, 1))
      }
      sqlite3_reset(s)
      if part < 0 || count >= perPart {
        // The part that's full is made one piece (as its lines were sealed it became many, and a
        // word is looked for in each): once, some twenty megabytes written for a thousand recordings.
        if part >= 0 {
          try exec("INSERT INTO line_fts_\(part)(line_fts_\(part)) VALUES('optimize')")
          try exec("INSERT INTO passage_fts_\(part)(passage_fts_\(part)) VALUES('optimize')")
        }
        part += 1
        // (A part's lines that are alone, and its passages: Passages.swift.)
        try exec("""
          CREATE VIRTUAL TABLE line_fts_\(part) USING fts5(text, content='', columnsize=0, tokenize='unicode61 remove_diacritics 2');
          CREATE VIRTUAL TABLE passage_fts_\(part) USING fts5(text, content='', columnsize=0, tokenize='unicode61 remove_diacritics 2');
          INSERT INTO parts VALUES (\(part), 0);
          """)
      }
      return part
    }

    /// Adds a sealed recording: its times, pack and run documents, and its frames' text goes. One
    /// transaction (or part of the caller's, with `inTransaction`).
    /// `contexts`: each frame's context (a row of the app's `contexts`), if they're to be kept here too.
    func add(segment: Int64, frames: Int, _ sealed: Sealed, contexts: [Int64?]? = nil, inTransaction: Bool = false) throws {
      guard frames <= PackStore.mostFrames else { throw Failure(description: "a recording of \(frames) frames is too long to seal as one") }
      if !inTransaction { try exec("BEGIN") }
      do {
        if let contexts, extras {
          var runs: [(context: Int64?, count: Int)] = []
          for c in contexts {
            if let last = runs.last, last.context == c { runs[runs.count - 1].count += 1 } else { runs.append((c, 1)) }
          }
          var w = Writer()
          var distinct = Set<Int64>()
          for r in runs {
            w.varint(Int((r.context ?? -1) + 1))
            w.varint(r.count)
            if let id = r.context { distinct.insert(id) }
          }
          let s = try prepared("INSERT INTO seg_frames VALUES (?1,?2)")
          sqlite3_bind_int64(s, 1, segment)
          sqlite3_bind_blob(s, 2, w.bytes, Int32(w.bytes.count), PackStore.transient)
          try done(s)
          let pair = try prepared("INSERT OR IGNORE INTO context_segments VALUES (?1,?2)")
          for id in distinct {
            sqlite3_bind_int64(pair, 1, id)
            sqlite3_bind_int64(pair, 2, segment)
            try done(pair)
          }
        }
        let part = try partForNew()
        var s = try prepared("INSERT INTO seg_times(segment_id, frames, part, times, version) VALUES (?1,?2,?3,?4,?5)")
        sqlite3_bind_int64(s, 1, segment)
        sqlite3_bind_int64(s, 2, Int64(frames))
        sqlite3_bind_int64(s, 3, part)
        sqlite3_bind_blob(s, 4, sealed.times, Int32(sealed.times.count), PackStore.transient)
        sqlite3_bind_int64(s, 5, Int64(PackStore.version))
        try done(s)
        var parts = Parts(sealed.bytes)
        // The lines that read on from one another (Passages.swift) are put one after another, in
        // the order they're read: where each passage begins among the recording's lines, and how
        // many lines it is. (The rest stay in the order they were first seen in, a passage where
        // the first of its lines was.)
        var together: [(start: Int, count: Int)] = []
        if !parts.lines.isEmpty {
          let placed = PackStore.boxes(parts.boxes, counts: parts.counts)
          let chains = PackStore.passages(lines: parts.lines.count, links: PackStore.links(counts: parts.counts, runs: parts.runs, boxes: placed))
          if !chains.isEmpty {
            var chainOf = [Int](repeating: -1, count: parts.lines.count)
            for (c, chain) in chains.enumerated() { for line in chain { chainOf[line] = c } }
            var order: [Int] = []
            order.reserveCapacity(parts.lines.count)
            var taken = [Bool](repeating: false, count: chains.count)
            for line in 0..<parts.lines.count {
              let c = chainOf[line]
              if c < 0 {
                order.append(line)
              } else if !taken[c] {
                taken[c] = true
                together.append((order.count, chains[c].count))
                order.append(contentsOf: chains[c])
              }
            }
            parts = parts.reordered(order, placed: placed)
          }
        }
        if parts.lines.isEmpty {
          try exec("UPDATE numbering SET generation = generation + 1")
        } else {
          // Its lines take the next numbers.
          s = try prepared("SELECT next FROM numbering")
          guard sqlite3_step(s) == SQLITE_ROW else { throw Failure(description: "no numbering") }
          let first = sqlite3_column_int64(s, 0)
          sqlite3_reset(s)
          try exec("UPDATE numbering SET next = \(first + Int64(parts.lines.count)), generation = generation + 1")
          let t = sealed.times.withUnsafeBufferPointer { PackStore.times($0, frames: frames) }
          s = try prepared("INSERT INTO seg_lines VALUES (?1,?2,?3,?4,?5,?6,?7,?8)")
          sqlite3_bind_int64(s, 1, first)
          sqlite3_bind_int64(s, 2, segment)
          sqlite3_bind_int64(s, 3, Int64(parts.lines.count))
          sqlite3_bind_int64(s, 4, Int64(parts.runs.count))
          sqlite3_bind_int64(s, 5, Int64(frames))
          sqlite3_bind_int64(s, 6, part)
          sqlite3_bind_double(s, 7, t.first ?? 0)
          sqlite3_bind_double(s, 8, t.last ?? 0)
          try done(s)
          let runs = Runs.encode(counts: parts.counts, runs: parts.runs)
          s = try prepared("INSERT INTO seg_sight VALUES (?1,?2)")
          sqlite3_bind_int64(s, 1, segment)
          sqlite3_bind_blob(s, 2, runs, Int32(runs.count), PackStore.transient)
          try done(s)
          let boxes = PackStore.kept(parts.boxes)
          s = try prepared("INSERT INTO seg_boxes VALUES (?1,?2)")
          sqlite3_bind_int64(s, 1, segment)
          sqlite3_bind_blob(s, 2, boxes, Int32(boxes.count), PackStore.transient)
          try done(s)
          s = try prepared("INSERT INTO seg_text VALUES (?1,?2)")
          var at = first
          for chunk in TextChunks.cut(parts.lines) {
            sqlite3_bind_int64(s, 1, at)
            sqlite3_bind_blob(s, 2, chunk.bytes, Int32(chunk.bytes.count), PackStore.transient)
            try done(s)
            at += Int64(chunk.lines)
          }
          // Into the index: a line that's read on from another, or to one, with those (a passage,
          // one document: Passages.swift); the rest each alone.
          var inPassage = [Bool](repeating: false, count: parts.lines.count)
          for passage in together { for line in passage.start..<(passage.start + passage.count) { inPassage[line] = true } }
          s = try prepared("INSERT INTO line_fts_\(part)(rowid, text) VALUES (?1,?2)")
          for (i, line) in parts.lines.enumerated() where !inPassage[i] {
            sqlite3_bind_int64(s, 1, first + Int64(i))
            line.withUnsafeBufferPointer { _ = sqlite3_bind_text(s, 2, UnsafeRawPointer($0.baseAddress).map { $0.assumingMemoryBound(to: CChar.self) }, Int32($0.count), PackStore.transient) }
            try done(s)
          }
          if !together.isEmpty { try addPassages(part: part, first: first, lines: parts.lines, together) }
        }
        try exec("UPDATE parts SET recordings = recordings + 1 WHERE part = \(part)")
        if extras { try exec("DELETE FROM frame_text WHERE id BETWEEN \(segment << 16) AND \((segment << 16) + 65535)") }
        if !inTransaction { try exec("COMMIT") }
      } catch {
        if !inTransaction { try? exec("ROLLBACK") }
        throw error
      }
    }

    /// Puts another pack in a sealed recording's place (some of its frames deleted or collapsed):
    /// its old documents out, the new ones in, in one transaction.
    func replace(segment: Int64, frames: Int, _ sealed: Sealed, contexts: [Int64?]? = nil) throws {
      try exec("BEGIN")
      do {
        try delete(segment: segment, inTransaction: true)
        try add(segment: segment, frames: frames, sealed, contexts: contexts, inTransaction: true)
        try exec("COMMIT")
      } catch {
        try? exec("ROLLBACK")
        throw error
      }
    }

    /// Deletes a sealed recording: its lines out of the index (FTS5 is given their text again),
    /// its text, runs, boxes and times.
    func delete(segment: Int64, inTransaction: Bool = false) throws {
      let find = try prepared("SELECT part FROM seg_times WHERE segment_id = ?1")
      sqlite3_bind_int64(find, 1, segment)
      guard sqlite3_step(find) == SQLITE_ROW else {
        sqlite3_reset(find)
        return
      }
      let part = sqlite3_column_int64(find, 0)
      sqlite3_reset(find)
      let recording = lines(of: segment)
      let texts = recording.map { text(from: $0.first, lines: $0.lines) } ?? []
      if !inTransaction { try exec("BEGIN") }
      do {
        if let recording {
          // (Its lines that are in passages aren't in the lines' index: the passages are taken out below.)
          var together = Set<Int>()
          for passage in passages(first: recording.first, lines: recording.lines) { together.formUnion(passage.lines) }
          let drop = try prepared("INSERT INTO line_fts_\(part)(line_fts_\(part), rowid, text) VALUES ('delete', ?1, ?2)")
          for (i, line) in texts.enumerated() where !together.contains(i) {
            sqlite3_bind_int64(drop, 1, recording.first + Int64(i))
            line.withUnsafeBufferPointer { _ = sqlite3_bind_text(drop, 2, UnsafeRawPointer($0.baseAddress).map { $0.assumingMemoryBound(to: CChar.self) }, Int32($0.count), PackStore.transient) }
            try done(drop)
          }
          try deletePassages(part: part, first: recording.first, texts)
          try exec("""
            DELETE FROM seg_text WHERE id >= \(recording.first) AND id < \(recording.first + Int64(recording.lines));
            DELETE FROM seg_sight WHERE segment_id = \(segment); DELETE FROM seg_boxes WHERE segment_id = \(segment);
            DELETE FROM seg_lines WHERE first = \(recording.first)
            """)
        }
        try exec("UPDATE parts SET recordings = recordings - 1 WHERE part = \(part)")
        try exec("DELETE FROM seg_times WHERE segment_id = \(segment)")
        if extras { try exec("DELETE FROM seg_frames WHERE segment_id = \(segment); DELETE FROM context_segments WHERE segment_id = \(segment)") }
        try exec("UPDATE numbering SET generation = generation + 1")
        if !inTransaction { try exec("COMMIT") }
      } catch {
        if !inTransaction { try? exec("ROLLBACK") }
        throw error
      }
    }

    // MARK: Versions (`PackStore.version`)

    /// Whether recordings here say which version they were sealed in. (A file sealed before that
    /// was kept doesn't, until it's next opened to write: they're all the first.)
    private var keepsVersions: Bool { scalar("SELECT count(*) FROM pragma_table_info('seg_times') WHERE name = 'version'") > 0 }

    /// In a file from before the version was kept, every sealed recording is the first.
    private func keepVersions() throws {
      if !keepsVersions { try exec("ALTER TABLE seg_times ADD COLUMN version INTEGER NOT NULL DEFAULT 1") }
      // (The oldest and the newest, and the next to seal again, are found without reading every recording's times.)
      try exec("CREATE INDEX IF NOT EXISTS seg_times_version ON seg_times(version)")
    }

    /// The oldest and the newest versions recordings here were sealed in (nil: nothing is sealed).
    func versions() -> (oldest: Int, newest: Int)? {
      guard keepsVersions else { return scalar("SELECT count(*) FROM (SELECT 1 FROM seg_times LIMIT 1)") > 0 ? (1, 1) : nil }
      guard let s = try? prepared("SELECT min(version), max(version) FROM seg_times") else { return nil }
      defer { sqlite3_reset(s) }
      guard sqlite3_step(s) == SQLITE_ROW, sqlite3_column_type(s, 0) != SQLITE_NULL else { return nil }
      return (Int(sqlite3_column_int64(s, 0)), Int(sqlite3_column_int64(s, 1)))
    }

    /// What keeps this build from reading what's sealed here, if anything does: it was sealed by
    /// a newer one, or in a version this one no longer reads.
    var unreadable: String? {
      guard let v = versions() else { return nil }
      if v.newest > PackStore.version {
        return "recordings in this index were sealed by a newer Opticon (format \(v.newest); this one knows up to \(PackStore.version))"
      }
      if v.oldest < PackStore.oldestReadable {
        return "recordings in this index were sealed in format \(v.oldest), which this Opticon no longer reads (it reads from \(PackStore.oldestReadable))"
      }
      return nil
    }

    /// How many recordings were sealed in an older version than this build's.
    func outdatedCount() -> Int {
      guard keepsVersions, let s = try? prepared("SELECT count(*) FROM seg_times WHERE version < ?1") else { return 0 }
      sqlite3_bind_int64(s, 1, Int64(PackStore.version))
      defer { sqlite3_reset(s) }
      return sqlite3_step(s) == SQLITE_ROW ? Int(sqlite3_column_int64(s, 0)) : 0
    }

    /// A recording that was sealed in an older version than this build's: the newest of them
    /// that isn't among `except`, or nil.
    func outdated(except: Set<Int64> = []) -> Int64? {
      guard keepsVersions, let s = try? prepared("SELECT segment_id FROM seg_times WHERE version < ?1 ORDER BY version DESC, segment_id DESC") else { return nil }
      sqlite3_bind_int64(s, 1, Int64(PackStore.version))
      defer { sqlite3_reset(s) }
      while sqlite3_step(s) == SQLITE_ROW {
        let segment = sqlite3_column_int64(s, 0)
        if !except.contains(segment) { return segment }
      }
      return nil
    }

    /// Seals a recording again from its own pack, as this build seals: its parts are read as the
    /// version it was sealed in keeps them (`pack`), taken out, and put back the way `add` does
    /// now. One transaction. What it shows, and when, is as it was.
    func reseal(segment: Int64) throws {
      let s = try prepared("SELECT frames, times FROM seg_times WHERE segment_id = ?1")
      sqlite3_bind_int64(s, 1, segment)
      guard sqlite3_step(s) == SQLITE_ROW else {
        sqlite3_reset(s)
        throw Failure(description: "recording \(segment) isn't sealed")
      }
      let frames = Int(sqlite3_column_int64(s, 0))
      let times = [UInt8](UnsafeRawBufferPointer(start: sqlite3_column_blob(s, 1), count: Int(sqlite3_column_bytes(s, 1))))
      sqlite3_reset(s)
      guard let raw = pack(segment) else { throw Failure(description: "recording \(segment)'s pack can't be read") }
      try replace(segment: segment, frames: frames, Sealed(times: times, bytes: raw), contexts: extras ? contexts(of: segment) : nil)
    }

    /// Drops one part of the index that no recording is in any more (they were all deleted, or
    /// sealed again, which puts a recording in the newest part): its two tables go, with what
    /// taking documents out one at a time had left in them. Never the newest part, which the
    /// next recording goes into. One transaction. False if there's none.
    @discardableResult
    func dropEmptyPart() throws -> Bool {
      var s = try prepared("SELECT part FROM parts WHERE recordings <= 0 AND part < (SELECT max(part) FROM parts) ORDER BY part")
      var candidates: [Int64] = []
      while sqlite3_step(s) == SQLITE_ROW { candidates.append(sqlite3_column_int64(s, 0)) }
      sqlite3_reset(s)
      for part in candidates {
        // (By the recordings themselves, too: the count is only kept up as they come and go.)
        s = try prepared("SELECT 1 FROM seg_times WHERE part = ?1 LIMIT 1")
        sqlite3_bind_int64(s, 1, part)
        let used = sqlite3_step(s) == SQLITE_ROW
        sqlite3_reset(s)
        if used { continue }
        // (Statements kept ready for its tables.)
        forgetStatements()
        try exec("BEGIN")
        do {
          try exec("DROP TABLE IF EXISTS line_fts_\(part); DROP TABLE IF EXISTS passage_fts_\(part); DELETE FROM parts WHERE part = \(part)")
          try exec("UPDATE numbering SET generation = generation + 1")
          try exec("COMMIT")
        } catch {
          try? exec("ROLLBACK")
          throw error
        }
        return true
      }
      return false
    }

    /// Takes out everything that's sealed: the store's tables and every part of the index are
    /// dropped, and the tables made again, empty. For what can't be read any more, where there's
    /// something to seal it from again. One transaction (or part of the caller's).
    func discardAll(inTransaction: Bool = false) throws {
      forgetStatements()
      var indexes: [String] = []
      let s = try prepared("""
        SELECT name FROM main.sqlite_master
        WHERE type = 'table' AND sql LIKE 'CREATE VIRTUAL TABLE%' AND (name GLOB 'line_fts_[0-9]*' OR name GLOB 'passage_fts_[0-9]*')
        """)
      while sqlite3_step(s) == SQLITE_ROW { indexes.append(String(cString: sqlite3_column_text(s, 0))) }
      // (The count of changes goes on from where it was: what was read at an earlier count is out of date.)
      let generation = scalar("SELECT generation FROM numbering")
      forgetStatements()
      if !inTransaction { try exec("BEGIN") }
      do {
        for name in indexes { try exec("DROP TABLE IF EXISTS \(name)") }
        for name in ["seg_times", "seg_lines", "seg_sight", "seg_boxes", "seg_text", "seg_passages", "parts", "numbering"] + (extras ? ["seg_frames", "context_segments"] : []) {
          try exec("DROP TABLE IF EXISTS \(name)")
        }
        try exec(Self.tables)
        try keepVersions()
        try exec("UPDATE numbering SET generation = \(generation + 1)")
        if extras {
          try exec("""
            CREATE TABLE IF NOT EXISTS seg_frames(segment_id INTEGER PRIMARY KEY, contexts BLOB NOT NULL);
            CREATE TABLE IF NOT EXISTS context_segments(context_id INTEGER NOT NULL, segment_id INTEGER NOT NULL, PRIMARY KEY(context_id, segment_id)) WITHOUT ROWID;
            """)
        }
        if !inTransaction { try exec("COMMIT") }
      } catch {
        if !inTransaction { try? exec("ROLLBACK") }
        throw error
      }
    }

    private static let placed = "segment_id, first, lines, frames, part, start, \"end\""

    private static func place(_ s: OpaquePointer) -> Place {
      Place(segment: sqlite3_column_int64(s, 0), first: sqlite3_column_int64(s, 1), lines: Int(sqlite3_column_int64(s, 2)), frames: Int(sqlite3_column_int64(s, 3)),
            part: sqlite3_column_int64(s, 4), start: sqlite3_column_double(s, 5), end: sqlite3_column_double(s, 6))
    }

    // MARK: Passages (Passages.swift)

    /// How many words each of some lines is to the index: they're put in an index of their own
    /// for the moment, which keeps each document's count, and it's read back.
    private func tokenCounts(_ lines: [[UInt8]]) throws -> [Int] {
      try exec("CREATE VIRTUAL TABLE IF NOT EXISTS temp.passage_words USING fts5(text, content='', detail=none, tokenize='unicode61 remove_diacritics 2')")
      try exec("INSERT INTO temp.passage_words(passage_words) VALUES('delete-all')")
      let insert = try prepared("INSERT INTO temp.passage_words(rowid, text) VALUES (?1,?2)")
      for (i, line) in lines.enumerated() {
        sqlite3_bind_int64(insert, 1, Int64(i + 1))
        line.withUnsafeBufferPointer { _ = sqlite3_bind_text(insert, 2, UnsafeRawPointer($0.baseAddress).map { $0.assumingMemoryBound(to: CChar.self) }, Int32($0.count), PackStore.transient) }
        try done(insert)
      }
      var counts = [Int](repeating: 0, count: lines.count)
      let s = try prepared("SELECT id, sz FROM temp.passage_words_docsize")
      while sqlite3_step(s) == SQLITE_ROW {
        let i = Int(sqlite3_column_int64(s, 0)) - 1
        guard counts.indices.contains(i), let p = sqlite3_column_blob(s, 1) else { continue }
        // (The count of the one column, as SQLite writes a number: seven bits a byte, the high ones first.)
        var n = 0
        for b in UnsafeRawBufferPointer(start: p, count: Int(sqlite3_column_bytes(s, 1))) {
          n = n << 7 | Int(b & 0x7f)
          if b < 0x80 { break }
        }
        counts[i] = n
      }
      sqlite3_reset(s)
      return counts
    }

    /// Puts a recording's passages in the index: a document a passage, its lines in reading order
    /// one to a line, numbered as its first line is; and where they are among the recording's
    /// lines (`together`: where each begins, how many lines). Those lines aren't to be in the
    /// lines' index. In the caller's transaction.
    private func addPassages(part: Int64, first: Int64, lines: [[UInt8]], _ together: [(start: Int, count: Int)]) throws {
      guard !together.isEmpty else { return }
      let words = try tokenCounts(together.flatMap { passage in (passage.start..<(passage.start + passage.count)).map { lines[$0] } })
      var directory = Writer()
      directory.varint(lines.count)
      directory.varint(together.count)
      var at = 0, after = 0
      let insert = try prepared("INSERT INTO passage_fts_\(part)(rowid, text) VALUES (?1,?2)")
      for passage in together {
        directory.varint(passage.start - after)
        let wide = words[at..<(at + passage.count)].contains { $0 > 255 }
        directory.varint(passage.count << 1 | (wide ? 1 : 0))
        var text: [UInt8] = []
        for line in passage.start..<(passage.start + passage.count) {
          if wide { directory.varint(words[at]) } else { directory.bytes.append(UInt8(words[at])) }
          at += 1
          text += lines[line]
          text.append(0x0A)
        }
        after = passage.start + passage.count
        sqlite3_bind_int64(insert, 1, first + Int64(passage.start))
        text.withUnsafeBufferPointer { _ = sqlite3_bind_text(insert, 2, UnsafeRawPointer($0.baseAddress).map { $0.assumingMemoryBound(to: CChar.self) }, Int32($0.count), PackStore.transient) }
        try done(insert)
      }
      let s = try prepared("INSERT OR REPLACE INTO seg_passages VALUES (?1,?2)")
      sqlite3_bind_int64(s, 1, first + Int64(lines.count) - 1)
      sqlite3_bind_blob(s, 2, directory.bytes, Int32(directory.bytes.count), PackStore.transient)
      try done(s)
    }

    /// Which of some texts match an FTS5 expression, each as a line of its own: FTS5 says (they're
    /// put in an index of this connection's for the moment). For what's asked of a passage's lines
    /// that the words' places in the passage don't answer (Passages.swift).
    func judge(_ expression: String, _ texts: [[UInt8]]) -> Result<[Bool], Failure> {
      var matching = [Bool](repeating: false, count: texts.count)
      guard !texts.isEmpty else { return .success(matching) }
      do {
        if !judges {
          try exec("CREATE VIRTUAL TABLE IF NOT EXISTS temp.passage_judge USING fts5(text, content='', columnsize=0, tokenize='unicode61 remove_diacritics 2')")
          judges = true
        }
        // (All of it as one piece of work: a text at a time, each is written out on its own.)
        try exec("SAVEPOINT passage_judge")
        defer { try? exec("RELEASE passage_judge") }
        try exec("INSERT INTO temp.passage_judge(passage_judge) VALUES('delete-all')")
        let insert = try prepared("INSERT INTO temp.passage_judge(rowid, text) VALUES (?1,?2)")
        for (i, text) in texts.enumerated() {
          sqlite3_bind_int64(insert, 1, Int64(i + 1))
          text.withUnsafeBufferPointer { _ = sqlite3_bind_text(insert, 2, UnsafeRawPointer($0.baseAddress).map { $0.assumingMemoryBound(to: CChar.self) }, Int32($0.count), PackStore.transient) }
          try done(insert)
        }
        let s = try prepared("SELECT rowid FROM temp.passage_judge WHERE passage_judge MATCH ?1")
        defer { sqlite3_reset(s) }
        sqlite3_bind_text(s, 1, expression, -1, PackStore.transient)
        var rc = sqlite3_step(s)
        while rc == SQLITE_ROW {
          let row = Int(sqlite3_column_int64(s, 0)) - 1
          if matching.indices.contains(row) { matching[row] = true }
          rc = sqlite3_step(s)
        }
        guard rc == SQLITE_DONE else { return .failure(Failure(description: String(cString: sqlite3_errmsg(db)))) }
        return .success(matching)
      } catch {
        return .failure(error as? Failure ?? Failure(description: "\(error)"))
      }
    }

    /// Takes a recording's passages out of the index (given their text again) and forgets them.
    /// `first`: the number of its first line; `texts`: its lines.
    private func deletePassages(part: Int64, first: Int64, _ texts: [[UInt8]]) throws {
      let passages = passages(first: first, lines: texts.count)
      guard !passages.isEmpty else { return }
      let drop = try prepared("INSERT INTO passage_fts_\(part)(passage_fts_\(part), rowid, text) VALUES ('delete', ?1, ?2)")
      for passage in passages where passage.lines.allSatisfy({ $0 < texts.count }) {
        var text: [UInt8] = []
        for line in passage.lines {
          text += texts[line]
          text.append(0x0A)
        }
        sqlite3_bind_int64(drop, 1, first + Int64(passage.lines[0]))
        text.withUnsafeBufferPointer { _ = sqlite3_bind_text(drop, 2, UnsafeRawPointer($0.baseAddress).map { $0.assumingMemoryBound(to: CChar.self) }, Int32($0.count), PackStore.transient) }
        try done(drop)
      }
      try exec("DELETE FROM seg_passages WHERE last = \(first + Int64(texts.count) - 1)")
    }

    /// A sealed recording's passages: each one's lines (their places among the recording's, one
    /// after another, in reading order), and how many words each is to the index.
    func passages(of segment: Int64) -> [(lines: [Int], words: [Int])] {
      lines(of: segment).map { passages(first: $0.first, lines: $0.lines) } ?? []
    }

    /// The same of the recording whose lines are numbered from `first`, `lines` of them.
    func passages(first: Int64, lines: Int) -> [(lines: [Int], words: [Int])] {
      guard let s = try? prepared("SELECT passages FROM seg_passages WHERE last = ?1") else { return [] }
      sqlite3_bind_int64(s, 1, first + Int64(lines) - 1)
      defer { sqlite3_reset(s) }
      guard sqlite3_step(s) == SQLITE_ROW, let p = sqlite3_column_blob(s, 0) else { return [] }
      let byteCount = Int(sqlite3_column_bytes(s, 0))
      guard byteCount > 0 else { return [] }
      let bytes = p.assumingMemoryBound(to: UInt8.self)
      var r = Reader(bytes, count: byteCount)
      _ = r.varint()
      let total = r.varint()
      guard !r.overflow, total >= 0, total <= byteCount else { return [] }
      var out: [(lines: [Int], words: [Int])] = []
      var after = 0
      for _ in 0..<total {
        let df = r.varint(), coded = r.varint()
        let count = coded >> 1
        guard !r.overflow, df >= 0, count >= 0, count <= byteCount else { break }
        let start = after + df
        var words: [Int] = []
        words.reserveCapacity(count)
        for _ in 0..<count {
          if coded & 1 == 1 {
            words.append(r.varint())
            if r.overflow { break }
          } else {
            guard r.at < byteCount else { r.overflow = true; break }
            words.append(Int(bytes[r.at]))
            r.at += 1
          }
        }
        guard !r.overflow else { break }
        out.append((Array(start..<(start + count)), words))
        after = start + count
      }
      return out
    }

    /// Where a sealed recording's lines are, if it has any.
    func lines(of segment: Int64) -> Place? {
      guard let s = try? prepared("SELECT \(Self.placed) FROM seg_lines WHERE segment_id = ?1") else { return nil }
      sqlite3_bind_int64(s, 1, segment)
      defer { sqlite3_reset(s) }
      return sqlite3_step(s) == SQLITE_ROW ? Self.place(s) : nil
    }

    /// The recordings with text that begin by `latest` and end from `earliest` on: at most `most` of them.
    func places(beginningBy latest: TimeInterval, endingFrom earliest: TimeInterval, most: Int) -> [Place] {
      guard let s = try? prepared("SELECT \(Self.placed) FROM seg_lines WHERE start <= ?1 AND \"end\" >= ?2 LIMIT ?3") else { return [] }
      sqlite3_bind_double(s, 1, latest)
      sqlite3_bind_double(s, 2, earliest)
      sqlite3_bind_int64(s, 3, Int64(most))
      defer { sqlite3_reset(s) }
      var out: [Place] = []
      while sqlite3_step(s) == SQLITE_ROW { out.append(Self.place(s)) }
      return out
    }

    /// The recording a line is in.
    func recording(holding line: Int64) -> Place? {
      guard let s = try? prepared("SELECT \(Self.placed) FROM seg_lines WHERE first <= ?1 ORDER BY first DESC LIMIT 1") else { return nil }
      sqlite3_bind_int64(s, 1, line)
      defer { sqlite3_reset(s) }
      guard sqlite3_step(s) == SQLITE_ROW else { return nil }
      let place = Self.place(s)
      return line < place.first + Int64(place.lines) ? place : nil
    }

    /// A sealed recording's lines' runs of frames.
    func runs(of segment: Int64) -> Runs.Table? {
      guard let s = try? prepared("SELECT runs FROM seg_sight WHERE segment_id = ?1") else { return nil }
      sqlite3_bind_int64(s, 1, segment)
      defer { sqlite3_reset(s) }
      guard sqlite3_step(s) == SQLITE_ROW, let p = sqlite3_column_blob(s, 0) else { return nil }
      return Runs.Table(Array(UnsafeRawBufferPointer(start: p, count: Int(sqlite3_column_bytes(s, 0)))))
    }

    /// A sealed recording's boxes: four columns of differences, a number a sighting each (`Parts.boxes`).
    func boxes(of segment: Int64) -> [UInt8]? {
      guard let s = try? prepared("SELECT boxes FROM seg_boxes WHERE segment_id = ?1") else { return nil }
      sqlite3_bind_int64(s, 1, segment)
      defer { sqlite3_reset(s) }
      guard sqlite3_step(s) == SQLITE_ROW else { return nil }
      return PackStore.plain(UnsafeRawBufferPointer(start: sqlite3_column_blob(s, 0), count: Int(sqlite3_column_bytes(s, 0))))
    }

    /// The chunk of text a line is in: its first line's number and its lines.
    func chunk(holding line: Int64) -> (id: Int64, chunk: TextChunks.Chunk)? {
      guard let s = try? prepared("SELECT id, chunk FROM seg_text WHERE id <= ?1 ORDER BY id DESC LIMIT 1") else { return nil }
      sqlite3_bind_int64(s, 1, line)
      defer { sqlite3_reset(s) }
      guard sqlite3_step(s) == SQLITE_ROW,
        let chunk = TextChunks.Chunk(UnsafeRawBufferPointer(start: sqlite3_column_blob(s, 1), count: Int(sqlite3_column_bytes(s, 1)))),
        line < sqlite3_column_int64(s, 0) + Int64(chunk.count)
      else { return nil }
      return (sqlite3_column_int64(s, 0), chunk)
    }

    /// The text of `lines` lines from the one numbered `first`, in order.
    func text(from first: Int64, lines: Int) -> [[UInt8]] {
      var out: [[UInt8]] = []
      out.reserveCapacity(lines)
      guard let s = try? prepared("SELECT id, chunk FROM seg_text WHERE id >= ?1 AND id < ?2 ORDER BY id") else { return out }
      sqlite3_bind_int64(s, 1, first)
      sqlite3_bind_int64(s, 2, first + Int64(lines))
      defer { sqlite3_reset(s) }
      while sqlite3_step(s) == SQLITE_ROW {
        guard let chunk = TextChunks.Chunk(UnsafeRawBufferPointer(start: sqlite3_column_blob(s, 1), count: Int(sqlite3_column_bytes(s, 1)))) else { continue }
        for i in 0..<chunk.count { out.append(Array(chunk.bytes(i))) }
      }
      return out
    }

    /// A sealed recording unpacked, put together from its parts (nil if it isn't sealed): what
    /// `unpack` reads, and what `add` was given, byte for byte.
    func pack(_ segment: Int64) -> [UInt8]? {
      guard let recording = lines(of: segment) else {
        // (Sealed with no text at all: no lines.)
        guard let s = try? prepared("SELECT 1 FROM seg_times WHERE segment_id = ?1") else { return nil }
        sqlite3_bind_int64(s, 1, segment)
        defer { sqlite3_reset(s) }
        return sqlite3_step(s) == SQLITE_ROW ? [0] : nil
      }
      let lines = text(from: recording.first, lines: recording.lines)
      guard lines.count == recording.lines, let table = runs(of: segment), let boxes = boxes(of: segment) else { return nil }
      let all = table.all()
      return Parts.bytes(lines: lines, counts: all.counts, runs: all.runs, boxes: boxes)
    }

    /// The boxes on screen at one frame of a sealed recording.
    func boxes(segment: Int64, frame: Int) -> [Box] {
      guard let raw = pack(segment) else { return [] }
      return PackStore.boxes(in: raw, at: frame)
    }

    /// Stores a frame's text until its recording is sealed: one row, one commit, nothing else touched.
    func put(frame: Int, of segment: Int64, time: TimeInterval, boxes: [Box]) throws {
      let blob = PackStore.encode(frame: boxes)
      let s = try prepared("INSERT OR REPLACE INTO frame_text VALUES (?1,?2,?3,?4)")
      sqlite3_bind_int64(s, 1, segment << 16 | Int64(frame))
      sqlite3_bind_double(s, 2, time)
      sqlite3_bind_int64(s, 3, Int64(blob.raw))
      sqlite3_bind_blob(s, 4, blob.bytes, Int32(blob.bytes.count), PackStore.transient)
      try done(s)
    }

    /// The frames not sealed yet, by recording, in order: each one's number, time and boxes.
    func unsealed() -> [Int64: [(frame: Int, time: TimeInterval, boxes: [Box])]] {
      var out: [Int64: [(frame: Int, time: TimeInterval, boxes: [Box])]] = [:]
      guard let s = try? prepared("SELECT id, time, raw, text FROM frame_text ORDER BY id") else { return out }
      defer { sqlite3_reset(s) }
      while sqlite3_step(s) == SQLITE_ROW {
        let id = sqlite3_column_int64(s, 0)
        let raw = PackStore.decompress(sqlite3_column_blob(s, 3), Int(sqlite3_column_bytes(s, 3)), raw: Int(sqlite3_column_int64(s, 2)))
        out[id >> 16, default: []].append((Int(id & 0xffff), sqlite3_column_double(s, 1), PackStore.decode(frame: raw)))
      }
      return out
    }

    /// When every one of `words` was on screen at once in the frames not sealed yet. Not grouped.
    func unsealedStretches(showing words: [String], matches: (String, String) -> Bool) -> [Stretch] {
      PackStore.stretches(inUnsealed: unsealed(), showing: words, matches: matches)
    }

    /// The frames not sealed yet that show every one of `words` (lowercase), by reading them:
    /// (recording, frame) pairs.
    func unsealedFrames(showing words: [String]) -> [(segment: Int64, frame: Int)] {
      guard let s = try? prepared("SELECT id, raw, text FROM frame_text") else { return [] }
      defer { sqlite3_reset(s) }
      let wanted = words.map { Array($0.utf8) }
      var out: [(Int64, Int)] = []
      while sqlite3_step(s) == SQLITE_ROW {
        let raw = PackStore.decompress(sqlite3_column_blob(s, 2), Int(sqlite3_column_bytes(s, 2)), raw: Int(sqlite3_column_int64(s, 1)))
        var found = [Bool](repeating: false, count: wanted.count)
        raw.withUnsafeBufferPointer { buf in
          guard let base = buf.baseAddress else { return }
          var r = Reader(base, count: buf.count)
          let n = r.varint()
          guard !r.overflow, n >= 0, n <= buf.count else { return }
          for _ in 0..<n {
            let len = r.varint()
            guard let slice = r.slice(len) else { return }
            PackStore.wordStarts(slice, wanted, found: &found)
          }
        }
        if !found.contains(false) {
          let id = sqlite3_column_int64(s, 0)
          out.append((id >> 16, Int(id & 0xffff)))
        }
      }
      return out
    }

    /// Each frame's context in a sealed recording (nil where it had none, or if they aren't kept here).
    func contexts(of segment: Int64) -> [Int64?] {
      guard let s = try? prepared("SELECT contexts FROM seg_frames WHERE segment_id = ?1") else { return [] }
      sqlite3_bind_int64(s, 1, segment)
      defer { sqlite3_reset(s) }
      guard sqlite3_step(s) == SQLITE_ROW, let p = sqlite3_column_blob(s, 0) else { return [] }
      let size = Int(sqlite3_column_bytes(s, 0))
      var r = Reader(p.assumingMemoryBound(to: UInt8.self), count: size)
      var out: [Int64?] = []
      while r.at < size {
        let context = Int64(r.varint()) - 1
        let rep = r.varint()
        guard !r.overflow, rep >= 0, rep <= PackStore.mostFrames else { break }
        out.append(contentsOf: [Int64?](repeating: context < 0 ? nil : context, count: rep))
      }
      return out
    }

    /// When a frame whose context is one of `wanted` was on screen (what a search of app names, window
    /// titles and URLs finds, given the contexts that match): frames a few seconds apart are one stretch,
    /// as `TextDatabase.searchAll` takes them.
    func stretches(showingContexts wanted: Set<Int64>, times: [Int64: [TimeInterval]], gap: TimeInterval = 5) -> [Stretch] {
      guard let find = try? prepared("SELECT segment_id FROM context_segments WHERE context_id = ?1") else { return [] }
      var segments = Set<Int64>()
      for id in wanted {
        sqlite3_bind_int64(find, 1, id)
        while sqlite3_step(find) == SQLITE_ROW { segments.insert(sqlite3_column_int64(find, 0)) }
        sqlite3_reset(find)
      }
      var shown: [TimeInterval] = []
      for segment in segments {
        guard let t = times[segment] else { continue }
        for (i, context) in contexts(of: segment).enumerated() where i < t.count {
          if let context, wanted.contains(context) { shown.append(t[i]) }
        }
      }
      shown.sort()
      var out: [Stretch] = []
      for time in shown {
        if let last = out.last, time - last.end <= gap { out[out.count - 1].end = time } else { out.append(Stretch(start: time, end: time)) }
      }
      return out
    }

    /// Every sealed recording's frame times.
    func frameTimes() -> [Int64: [TimeInterval]] {
      var out: [Int64: [TimeInterval]] = [:]
      guard let s = try? prepared("SELECT segment_id, frames, times FROM seg_times") else { return out }
      defer { sqlite3_reset(s) }
      while sqlite3_step(s) == SQLITE_ROW {
        guard let p = sqlite3_column_blob(s, 2) else { continue }
        let t = PackStore.times(UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: Int(sqlite3_column_bytes(s, 2))), frames: Int(sqlite3_column_int64(s, 1)))
        if !t.isEmpty { out[sqlite3_column_int64(s, 0)] = t }
      }
      return out
    }

    /// One sealed recording's frame times.
    func times(of segment: Int64) -> [TimeInterval]? {
      guard let s = try? prepared("SELECT frames, times FROM seg_times WHERE segment_id = ?1") else { return nil }
      sqlite3_bind_int64(s, 1, segment)
      defer { sqlite3_reset(s) }
      guard sqlite3_step(s) == SQLITE_ROW, let p = sqlite3_column_blob(s, 1) else { return nil }
      let t = PackStore.times(UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: Int(sqlite3_column_bytes(s, 1))), frames: Int(sqlite3_column_int64(s, 0)))
      return t.isEmpty ? nil : t
    }

    /// Which recording each line of the index is in: the recordings that have text, in order of
    /// their first lines' numbers.
    func numbering() -> Numbering {
      var out = Numbering()
      guard let s = try? prepared("SELECT \(Self.placed) FROM seg_lines ORDER BY first") else { return out }
      defer { sqlite3_reset(s) }
      while sqlite3_step(s) == SQLITE_ROW {
        let place = Self.place(s)
        out.at[place.segment] = out.places.count
        out.places.append(place)
      }
      return out
    }
  }

  /// Where a sealed recording that has text is among the index's lines: its lines are numbered
  /// from `first`; `part`: the part of the index they're in; `start`, `end`: its first and last frames' times.
  struct Place {
    var segment: Int64
    var first: Int64
    var lines: Int
    var frames: Int
    var part: Int64
    var start: TimeInterval, end: TimeInterval
  }

  struct Numbering {
    /// In order of `first`.
    var places: [Place] = []
    /// Where a recording is in `places`.
    var at: [Int64: Int] = [:]

    /// Which of `places` the line numbered `number` is in. `from`: no earlier than this one
    /// (lines looked up in order).
    func recording(of number: Int64, from: Int = 0) -> Int {
      var low = from, high = places.count - 1
      while low < high {
        let mid = (low + high + 1) / 2
        if places[mid].first <= number { low = mid } else { high = mid - 1 }
      }
      return low
    }

    /// Lines (their numbers, in order) by the recording they're in: which of `places`, and which of `lines`.
    func recordings(of lines: [Int64]) -> [(recording: Int, lines: Range<Int>)] {
      var out: [(recording: Int, lines: Range<Int>)] = []
      guard !places.isEmpty else { return out }
      var at = 0, i = 0
      while i < lines.count {
        at = recording(of: lines[i], from: at)
        let end = places[at].first + Int64(places[at].lines)
        var j = i
        while j < lines.count, lines[j] >= places[at].first, lines[j] < end { j += 1 }
        // (A number that's no line of the recording it would be in: skipped.)
        if j == i { j = i + 1 } else { out.append((at, i..<j)) }
        i = j
      }
      return out
    }
  }

  /// When every one of `words` was on screen at once in frames that aren't sealed yet (by recording,
  /// in order), found by reading them: the sightings worked out as sealing would, then each word's
  /// lines looked for as the index would (`matches`: whether a line has a word that starts with this
  /// one, which must fold case and accents as the index's tokenizer does: `TextDatabase.wordStarts`).
  /// Not grouped.
  static func stretches(inUnsealed recordings: [Int64: [(frame: Int, time: TimeInterval, boxes: [Box])]], showing words: [String],
                        gathered: Gathered? = nil, matches: (String, String) -> Bool) -> [Stretch] {
    var out: [Stretch] = []
    for (_, frames) in recordings {
      // (Only frames that were read are here: counted one after another, as sightings are.)
      let times = frames.map(\.time)
      let lines = sightings(times: times, frames: frames.map { Optional($0.boxes) })
      var all: Bits?
      func narrow(to has: (String) -> Bool) {
        var b = Bits(frames: times.count)
        for line in lines where has(line.text) { for s in line.sightings { b.add(s.f0, s.n) } }
        if var both = all {
          both.and(b)
          all = both
        } else {
          all = b
        }
      }
      for word in words { narrow { matches($0, word) } }
      if let gathered { narrow { isGathered($0, gathered) } }
      if let all, !all.isEmpty { out += stretches([0: all], times: [0: times], gap: -1) }
    }
    return out
  }

  // MARK: Open recordings in a file of their own

  /// The frames of recordings that aren't sealed yet, in a small database beside the store, with
  /// small pages. SQLite writes whole pages, so in a file of 4,096-byte pages a frame's row and its
  /// few hundred bytes of text cost a page each, of each table and index they touch; here a page is
  /// a kilobyte, there are two tables and no indexes, and a frame's text is only what changed since
  /// the frame before (which boxes went, and the new ones) when that's the frame just read. A
  /// recording's rows are deleted when it's sealed (in the store, in a transaction of its own: if
  /// that's cut short between the two, the rows are still here and are deleted the next time).
  final class Hot {
    let path: String
    private(set) var db: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    /// The frame last read in each recording, to say what changed since.
    private var last: [Int64: (frame: Int, boxes: [Box])] = [:]

    init(path: String, pageSize: Int = 1024) throws {
      self.path = path
      guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else { throw Failure(description: "can't open \(path)") }
      sqlite3_busy_timeout(db, 5000)
      // (The page size is settled when the file is first written: before the journal mode is.)
      try exec("PRAGMA page_size = \(pageSize); PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA secure_delete = ON")
      try exec("""
        CREATE TABLE IF NOT EXISTS hot_frames(id INTEGER PRIMARY KEY, time REAL NOT NULL, context_id INTEGER);  -- id = recording << 16 | frame
        -- whole: 1 if `text` is the frame's boxes, 0 if it's what changed since the frame before
        CREATE TABLE IF NOT EXISTS hot_text(id INTEGER PRIMARY KEY, whole INTEGER NOT NULL, raw INTEGER NOT NULL, text BLOB NOT NULL);
        """)
    }

    deinit {
      for (_, s) in statements { sqlite3_finalize(s) }
      sqlite3_close_v2(db)
    }

    func exec(_ sql: String) throws {
      var err: UnsafeMutablePointer<CChar>?
      guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
        defer { sqlite3_free(err) }
        throw Failure(description: "\(err.map { String(cString: $0) } ?? "?") in \(sql.prefix(120))")
      }
    }

    private func prepared(_ sql: String) throws -> OpaquePointer {
      if let s = statements[sql] {
        sqlite3_reset(s)
        return s
      }
      var s: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw Failure(description: String(cString: sqlite3_errmsg(db))) }
      statements[sql] = s
      return s
    }

    /// A frame was captured: its row.
    func captured(frame: Int, of segment: Int64, time: TimeInterval, context: Int64? = nil) throws {
      let s = try prepared("INSERT OR REPLACE INTO hot_frames VALUES (?1,?2,?3)")
      sqlite3_bind_int64(s, 1, segment << 16 | Int64(frame))
      sqlite3_bind_double(s, 2, time)
      if let context { sqlite3_bind_int64(s, 3, context) } else { sqlite3_bind_null(s, 3) }
      guard sqlite3_step(s) == SQLITE_DONE else { throw Failure(description: String(cString: sqlite3_errmsg(db))) }
      sqlite3_reset(s)
    }

    /// A frame's text was read: what changed since the frame before, if that was the one last read
    /// here; otherwise (the first of a recording, one read out of turn, the first after a restart)
    /// all of it.
    func read(frame: Int, of segment: Int64, boxes: [Box]) throws {
      // If the frame after this one is kept as what changed since this one (this one is being read
      // again, then), it's first written out whole: what it changed from is about to change.
      let after = (segment << 16 | Int64(frame)) + 1
      let next = try prepared("SELECT whole FROM hot_text WHERE id = ?1")
      sqlite3_bind_int64(next, 1, after)
      let depends = sqlite3_step(next) == SQLITE_ROW && sqlite3_column_int64(next, 0) == 0
      sqlite3_reset(next)
      if depends, let its = frames()[segment]?.first(where: { $0.frame == frame + 1 })?.boxes {
        let all = PackStore.encode(frame: its)
        let s = try prepared("INSERT OR REPLACE INTO hot_text VALUES (?1,1,?2,?3)")
        sqlite3_bind_int64(s, 1, after)
        sqlite3_bind_int64(s, 2, Int64(all.raw))
        sqlite3_bind_blob(s, 3, all.bytes, Int32(all.bytes.count), PackStore.transient)
        guard sqlite3_step(s) == SQLITE_DONE else { throw Failure(description: String(cString: sqlite3_errmsg(db))) }
        sqlite3_reset(s)
      }
      var whole = true
      var bytes = PackStore.encode(frame: boxes)
      if let before = last[segment], before.frame == frame - 1 {
        let now = Set(boxes), was = Set(before.boxes)
        var w = Writer()
        let gone = before.boxes.indices.filter { !now.contains(before.boxes[$0]) }
        w.varint(gone.count)
        var previous = 0
        for g in gone {
          w.varint(g - previous)
          previous = g
        }
        // (A box that's there twice is kept once: sightings are of a text at a place.)
        var added: [Box] = [], seen = was
        for b in boxes where seen.insert(b).inserted { added.append(b) }
        let rest = PackStore.encode(frame: added)
        w.varint(rest.raw)
        w.bytes.append(contentsOf: rest.bytes)
        if w.bytes.count < bytes.bytes.count {
          bytes = (w.bytes.count, w.bytes)
          whole = false
        }
      }
      let s = try prepared("INSERT OR REPLACE INTO hot_text VALUES (?1,?2,?3,?4)")
      sqlite3_bind_int64(s, 1, segment << 16 | Int64(frame))
      sqlite3_bind_int64(s, 2, whole ? 1 : 0)
      sqlite3_bind_int64(s, 3, Int64(bytes.raw))
      sqlite3_bind_blob(s, 4, bytes.bytes, Int32(bytes.bytes.count), PackStore.transient)
      guard sqlite3_step(s) == SQLITE_DONE else { throw Failure(description: String(cString: sqlite3_errmsg(db))) }
      sqlite3_reset(s)
      // (What the next frame's changes are counted from: this frame's boxes as they'll be read back.)
      last[segment] = (frame, whole ? boxes : Hot.applying(bytes.bytes, to: last[segment]!.boxes))
    }

    /// A frame's boxes from the frame before's and what changed.
    private static func applying(_ change: [UInt8], to before: [Box]) -> [Box] {
      guard !change.isEmpty else { return before }
      return change.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return before }
        var r = Reader(base, count: buf.count)
        let goneCount = r.varint()
        guard !r.overflow, goneCount >= 0, goneCount <= buf.count else { return before }
        var gone = Set<Int>()
        var at = 0
        for _ in 0..<goneCount {
          at += r.varint()
          guard !r.overflow else { return before }
          gone.insert(at)
        }
        let raw = r.varint()
        guard !r.overflow, r.at <= buf.count else { return before }
        let rest = PackStore.decompress(base + r.at, buf.count - r.at, raw: raw)
        return before.indices.filter { !gone.contains($0) }.map { before[$0] } + PackStore.decode(frame: rest)
      }
    }

    /// Every open recording's frames, in order: each one's number, time and, if it was read, boxes.
    func frames() -> [Int64: [(frame: Int, time: TimeInterval, boxes: [Box]?)]] {
      var out: [Int64: [(frame: Int, time: TimeInterval, boxes: [Box]?)]] = [:]
      guard let s = try? prepared("SELECT f.id, f.time, t.whole, t.raw, t.text FROM hot_frames f LEFT JOIN hot_text t ON t.id = f.id ORDER BY f.id") else { return out }
      defer { sqlite3_reset(s) }
      var before: (segment: Int64, boxes: [Box])?
      while sqlite3_step(s) == SQLITE_ROW {
        let id = sqlite3_column_int64(s, 0), segment = id >> 16
        var boxes: [Box]?
        if sqlite3_column_type(s, 2) != SQLITE_NULL, let p = sqlite3_column_blob(s, 4) {
          let count = Int(sqlite3_column_bytes(s, 4))
          if sqlite3_column_int64(s, 2) == 1 {
            boxes = PackStore.decode(frame: PackStore.decompress(p, count, raw: Int(sqlite3_column_int64(s, 3))))
          } else if let b = before, b.segment == segment {
            boxes = Hot.applying(Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: count)), to: b.boxes)
          }
        }
        // (What changed is always counted from the frame just before, which was read.)
        before = boxes.map { (segment, $0) }
        out[segment, default: []].append((Int(id & 0xffff), sqlite3_column_double(s, 1), boxes))
      }
      return out
    }

    /// The frames that were read, as a search of unsealed frames takes them.
    func readFrames() -> [Int64: [(frame: Int, time: TimeInterval, boxes: [Box])]] {
      frames().mapValues { $0.compactMap { f in f.boxes.map { (f.frame, f.time, $0) } } }
    }

    /// A recording was sealed: its rows go.
    func clear(_ segment: Int64) throws {
      try exec("BEGIN; DELETE FROM hot_text WHERE id BETWEEN \(segment << 16) AND \((segment << 16) + 65535); DELETE FROM hot_frames WHERE id BETWEEN \(segment << 16) AND \((segment << 16) + 65535); COMMIT")
      last[segment] = nil
    }
  }

  // MARK: Small words

  /// How a query's words are looked for, as `TextDatabase.plan` has it. Words like "to" and "the"
  /// (`small`: the app's `MatchWords.small`) are on every screen: one of them among other words is
  /// left out, and with several of them some line must have most of the query's words close together.
  struct Plan {
    /// Each must be on screen, as the start of a word.
    var words: [String]
    var gathered: Gathered?
  }

  /// Some line must have at least `need` different words of `among` (a small one as the very word,
  /// another as the start of a word) with no more than `within` words between the first and the
  /// last: what the app asks of its index with NEAR.
  struct Gathered {
    var among: [(word: [UInt8], whole: Bool)]
    var need: Int
    var within: Int
    /// What the index is asked for such lines (the app's own NEAR: the index keeps each word's
    /// place in its line).
    var near: String
    /// For reading lines fast: by a byte, which of `among` (a bit each) begin with it.
    var first: [UInt8]
  }

  static func plan(_ unique: [String], small: Set<String>) -> Plan {
    let smalls = unique.count > 1 ? unique.filter(small.contains) : []
    guard !smalls.isEmpty else { return Plan(words: unique, gathered: nil) }
    let others = unique.filter { !small.contains($0) }
    guard smalls.count > 1 else { return Plan(words: others, gathered: nil) }
    let among = Array(unique.prefix(8))
    let need = max(2, Int((Double(among.count) * 0.6).rounded(.up)))
    func combinations(_ from: ArraySlice<String>, _ k: Int) -> [[String]] {
      if k == 0 { return [[]] }
      guard let first = from.first, from.count >= k else { return [] }
      return combinations(from.dropFirst(), k - 1).map { [first] + $0 } + combinations(from.dropFirst(), k)
    }
    let chosen = combinations(among[...], need).map { words in words.map { small.contains($0) ? "\"\($0)\"" : "\"\($0)\"*" } }
    let bytes = among.map { (word: Array(folded($0).utf8), whole: small.contains($0)) }
    var first = [UInt8](repeating: 0, count: 256)
    for (k, w) in bytes.enumerated() where !w.word.isEmpty { first[Int(w.word[0])] |= 1 << UInt8(k) }
    return Plan(words: others, gathered: Gathered(
      among: bytes, need: need, within: among.count + 2,
      near: chosen.map { "NEAR(" + $0.joined(separator: " ") + ", \(among.count + 2))" }.joined(separator: " OR "),
      first: first))
  }

  /// Lowercased, without accents: how the index compares words.
  static func folded(_ text: String) -> String {
    text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
  }

  /// Characters outside ASCII that end a word wherever they are and that folding leaves alone
  /// (quotes, dashes, bullets, arrows, symbols): a line with only these besides ASCII is read as it
  /// is, without being folded first (`PackStoreTests` checks every one of them is such).
  static func isKnownSeparator(_ v: UInt32) -> Bool {
    switch v {
    case 0xA0...0xA7, 0xA9, 0xAB, 0xAC, 0xAE, 0xB0, 0xB1, 0xB6, 0xB7, 0xBB, 0xBF, 0xD7, 0xF7: return true
    case 0x2000...0x200A, 0x2010...0x2027, 0x2030...0x205E: return true
    // (Not ≠, ≮ and ≯: folding makes =, < and > of them.)
    case 0x2190...0x225F, 0x2261...0x226D, 0x2270...0x23FF, 0x2500...0x26FF, 0x2700...0x2775: return true
    default: return false
    }
  }

  /// Whether a line has the query's words gathered. `last` is room for a number per word of `g.among`.
  static func isGathered(_ line: UnsafeBufferPointer<UInt8>, _ g: Gathered, _ last: inout [Int]) -> Bool {
    guard let base = line.baseAddress, line.count > 0 else { return false }
    let found = g.first.withUnsafeBufferPointer { first in
      last.withUnsafeMutableBufferPointer { scan(base, line.count, g, first.baseAddress!, $0.baseAddress!, folded: false) }
    }
    if found >= 0 { return found == 1 }
    // Accents and other scripts: compared as the index does, and what isn't a letter or a digit
    // there ends a word, as a space would (as `TextDatabase.wordStarts` reads them).
    var bytes: [UInt8] = []
    for scalar in folded(String(decoding: line, as: UTF8.self)).unicodeScalars {
      if scalar.isASCII || CharacterSet.alphanumerics.contains(scalar) {
        bytes.append(contentsOf: String(scalar).utf8)
      } else {
        bytes.append(0x20)
      }
    }
    return bytes.withUnsafeBufferPointer { t in
      g.first.withUnsafeBufferPointer { first in
        last.withUnsafeMutableBufferPointer { scan(t.baseAddress!, t.count, g, first.baseAddress!, $0.baseAddress!, folded: true) }
      }
    } == 1
  }

  /// 1: the line's words are gathered; 0: they aren't; -1 (only when not `folded`): it has
  /// characters outside ASCII that aren't known separators, and must be folded first. `folded`:
  /// the bytes are a folded line's, where anything outside ASCII is part of a word.
  @inline(__always)
  private static func scan(_ t: UnsafePointer<UInt8>, _ n: Int, _ g: Gathered, _ first: UnsafePointer<UInt8>, _ last: UnsafeMutablePointer<Int>,
                           folded: Bool) -> Int {
    @inline(__always) func isAlnum(_ b: UInt8) -> Bool { b &- 0x30 < 10 || (b | 0x20) &- 0x61 < 26 }
    // How many bytes a separator outside ASCII takes at `i`; 0 if what's there isn't one.
    @inline(__always) func separator(at i: Int) -> Int {
      let b = t[i]
      if b >= 0xC2, b <= 0xDF, i + 1 < n { return isKnownSeparator(UInt32(b & 0x1F) << 6 | UInt32(t[i + 1] & 0x3F)) ? 2 : 0 }
      if b >= 0xE0, b <= 0xEF, i + 2 < n {
        return isKnownSeparator(UInt32(b & 0x0F) << 12 | UInt32(t[i + 1] & 0x3F) << 6 | UInt32(t[i + 2] & 0x3F)) ? 3 : 0
      }
      return 0
    }
    let words = g.among.count
    for k in 0..<words { last[k] = -1_000_000 }
    // (`position`: which word of the line this is, as the index counts them.)
    var position = 0, i = 0
    while i < n {
      let b = t[i]
      if b >= 0x80, !folded {
        let skip = separator(at: i)
        if skip == 0 { return -1 }
        i += skip
        continue
      }
      guard b >= 0x80 || isAlnum(b) else {
        i += 1
        continue
      }
      var end = i + 1
      while end < n {
        let c = t[end]
        if c >= 0x80 {
          if folded {
            end += 1
            continue
          }
          if separator(at: end) == 0 { return -1 }
          break
        }
        guard isAlnum(c) else { break }
        end += 1
      }
      // (Only the words that begin with this one's first letter are compared.)
      let mask = first[Int(b >= 0x41 && b <= 0x5A ? b + 0x20 : b)]
      if mask != 0 {
        var matched = false
        for k in 0..<words where mask >> UInt8(k) & 1 == 1 {
          let word = g.among[k]
          let length = word.word.count
          guard word.whole ? end - i == length : end - i >= length else { continue }
          var same = true
          for m in 1..<max(1, length) {
            let c = t[i + m]
            if (c >= 0x41 && c <= 0x5A ? c + 0x20 : c) != word.word[m] {
              same = false
              break
            }
          }
          if same {
            last[k] = position
            matched = true
          }
        }
        if matched {
          var close = 0
          for k in 0..<words where last[k] >= position - g.within - 1 { close += 1 }
          if close >= g.need { return 1 }
        }
      }
      position += 1
      i = end
    }
    return 0
  }

  static func isGathered(_ line: String, _ g: Gathered) -> Bool {
    var last = [Int](repeating: 0, count: g.among.count)
    return Array(line.utf8).withUnsafeBufferPointer { isGathered($0, g, &last) }
  }

  /// The frames of a sealed recording at which some line has the query's words gathered, straight
  /// from its pack: the lines' text is read through, then the runs of those that do.
  static func gathered(in raw: [UInt8], frames: Int, _ g: Gathered) -> Bits? {
    guard !raw.isEmpty else { return nil }
    return raw.withUnsafeBufferPointer { buf in
      guard let base = buf.baseAddress else { return nil }
      var r = Reader(base, count: buf.count)
      let n = r.varint()
      guard !r.overflow, n >= 0, n <= buf.count else { return nil }
      var has = [Bool](repeating: false, count: n)
      var any = false
      var last = [Int](repeating: 0, count: g.among.count)
      for line in 0..<n {
        let length = r.varint()
        guard let slice = r.slice(length) else { return nil }
        if isGathered(slice, g, &last) {
          has[line] = true
          any = true
        }
      }
      guard any else { return nil }
      var bits = Bits(frames: frames)
      for line in 0..<n {
        let runs = r.varint()
        guard !r.overflow, runs >= 0, runs <= buf.count else { return nil }
        var f0 = 0
        for _ in 0..<runs {
          let df = r.varint(), dn = r.varint()
          guard !r.overflow, df >= 0, dn >= 0 else { return nil }
          f0 += df
          let length = dn + 1
          if has[line] { bits.add(f0, length) }
        }
      }
      return bits
    }
  }

  // MARK: Search

  /// Lowercase words of letters and digits, each looked for as the start of a word; a single letter
  /// or digit is skipped (as `TextDatabase.queryTerms` does: it's on nearly every screen).
  static func words(of query: String) -> [String] {
    var out: [String] = []
    for word in query.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
      let word = String(word)
      if (word.count >= 2 || word.unicodeScalars.contains { !$0.isASCII }) && !out.contains(word) { out.append(word) }
    }
    return out
  }

  /// Searches a pack store's sealed recordings: each part of the index on a connection of its own,
  /// all at once, newest first.
  final class Search {
    private let path: String
    /// Connections to read with, each used by one thread at a time; more are opened when a search
    /// has work for them (a small one is done on the first alone).
    private var connections: [Store]
    /// Newest first.
    let parts: [Int64]
    /// The app's small words (`MatchWords.small`), to look for a query's words as it does (`Plan`);
    /// empty: every word, wherever it is on screen.
    var small: Set<String> = []

    /// The count of changes to what's sealed that this was read at (`numbering.generation`): at
    /// another count, a new one is to be made.
    let generation: Int64

    private let lock = NSLock()
    /// Serializes calls that share `connections` so concurrent callers cannot race on `Store` statements.
    private let workLock = NSRecursiveLock()
    /// Which recording each line of the index is in: read when first asked for.
    private var numbered: Numbering?
    /// Frame times, read a recording at a time when first asked for, and kept (with a connection of their own).
    private var aside: Store?
    private var kept: [Int64: [TimeInterval]] = [:]
    private var keptAll = false

    init(path: String) throws {
      self.path = path
      let first = try Store(path: path, readOnly: true)
      // (Sealed by a newer build, or in a version that's no longer read: not misread.)
      if let problem = first.unreadable { throw Failure(description: problem) }
      generation = first.scalar("SELECT generation FROM numbering")
      var found: [Int64] = []
      let s = try first.prepared("SELECT part FROM parts ORDER BY part DESC")
      while sqlite3_step(s) == SQLITE_ROW { found.append(sqlite3_column_int64(s, 0)) }
      sqlite3_reset(s)
      parts = found
      connections = [first]
    }

    /// Which recording each line of the index is in.
    var numbering: Numbering {
      lock.withLock {
        if let numbered { return numbered }
        if aside == nil { aside = try? Store(path: path, readOnly: true) }
        let read = aside?.numbering() ?? Numbering()
        numbered = read
        return read
      }
    }

    /// Whether the numbering has been read (it takes a couple of milliseconds for 17,000 recordings:
    /// more than looking a few lines up one by one).
    var isNumbered: Bool { lock.withLock { numbered != nil } }

    /// A sealed recording's frame times.
    func times(of segment: Int64) -> [TimeInterval]? {
      lock.withLock {
        if let t = kept[segment] { return t }
        if aside == nil { aside = try? Store(path: path, readOnly: true) }
        let t = aside?.times(of: segment)
        kept[segment] = t
        return t
      }
    }

    /// Every sealed recording's frame times (read once, all of them, and kept).
    var allTimes: [Int64: [TimeInterval]] {
      lock.withLock {
        if !keptAll {
          if aside == nil { aside = try? Store(path: path, readOnly: true) }
          kept = aside?.frameTimes() ?? [:]
          keptAll = true
        }
        return kept
      }
    }

    /// Several recordings' frame times.
    func times(of segments: some Sequence<Int64>) -> [Int64: [TimeInterval]] {
      var out: [Int64: [TimeInterval]] = [:]
      for segment in segments { out[segment] = times(of: segment) }
      return out
    }

    /// Whether there's an index to ask at all (something is sealed).
    var hasParts: Bool { !parts.isEmpty }

    /// Whether more than the first connection is open already.
    var isWarm: Bool { lock.withLock { connections.count > 1 } }

    /// Whether a recording is sealed with text of its own.
    func has(_ segment: Int64) -> Bool { numbering.at[segment] != nil }

    /// Does `count` jobs on the connections there are for them, several at once: `body` is given a
    /// job's number and a connection that's its alone meanwhile.
    func perform(_ count: Int, _ body: (Int, Store) -> Void) {
      guard count > 0 else { return }
      workLock.withLock {
        let workers = workers(for: count)
        if workers.count == 1 {
          for i in 0..<count { body(i, workers[0]) }
          return
        }
        let next = Counter()
        withoutActuallyEscaping(body) { body in
          DispatchQueue.concurrentPerform(iterations: workers.count) { worker in
            // (One reading of the file for all of a connection's jobs: beginning and ending one for
            // each statement is what the connections would otherwise wait on each other for.)
            try? workers[worker].exec("BEGIN")
            while let i = next.take(below: count) { body(i, workers[worker]) }
            try? workers[worker].exec("COMMIT")
          }
        }
      }
    }

    /// As many connections as a job of `jobs` pieces can use.
    private func workers(for jobs: Int) -> [Store] {
      lock.withLock {
        let wanted = max(1, min(jobs, ProcessInfo.processInfo.activeProcessorCount))
        while connections.count < wanted, let more = try? Store(path: path, readOnly: true) { connections.append(more) }
        return Array(connections.prefix(wanted))
      }
    }

    /// The lines that match an FTS5 expression, as FTS5 says for each line on its own (phrases,
    /// NEAR, OR, NOT, `word*`): their numbers, in order. Throws what FTS5 says of an expression it
    /// can't read. `among`: only lines numbered from the first of these to the last (a stretch of
    /// recordings).
    func lines(matching expression: String, among: ClosedRange<Int64>? = nil, parts only: [Int64]? = nil) throws -> [Int64] {
      try workLock.withLock {
        // (In order of part: a later part's lines have higher numbers.)
        let parts = (only ?? self.parts).sorted()
        var results = [Result<[Int64], Failure>](repeating: .success([]), count: parts.count)
        // A part after another on the one connection, for as long as that's quick (a word few lines
        // have is answered before more connections could be opened); then the rest on every core.
        let first = workers(for: 1)[0]
        let started = DispatchTime.now().uptimeNanoseconds
        var done = 0
        while done < parts.count, only == nil || done == 0 {
          results[done] = Self.lines(inPart: parts[done], matching: expression, among: among, with: first)
          if case .failure(let failure) = results[done] { throw failure }
          done += 1
          if parts.count - done >= 2, DispatchTime.now().uptimeNanoseconds - started > 1_000_000 { break }
        }
        if done < parts.count {
          let from = done
          let workers = workers(for: parts.count - from)
          let next = Counter()
          results.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: workers.count) { worker in
              while let i = next.take(below: parts.count - from) {
                out[from + i] = Self.lines(inPart: parts[from + i], matching: expression, among: among, with: workers[worker])
              }
            }
          }
        }
        var all: [Int64] = []
        for r in results { all += try r.get() }
        return all
      }
    }

    /// The same of one part of the index, with a connection: its lines' numbers, in order, or what
    /// FTS5 says is wrong. The lines that are in the index alone, and the lines of passages (Passages.swift).
    static func lines(inPart part: Int64, matching expression: String, among: ClosedRange<Int64>? = nil, with store: Store) -> Result<[Int64], Failure> {
      let alone = lines(aloneInPart: part, matching: expression, among: among, with: store)
      guard case .success(let found) = alone else { return alone }
      switch passageLines(inPart: part, matching: expression, among: among, with: store) {
      case .failure(let failure): return .failure(failure)
      case .success(let more):
        guard !more.isEmpty else { return alone }
        guard !found.isEmpty else { return .success(more) }
        // (Each in order, and no line in both.)
        var all: [Int64] = []
        all.reserveCapacity(found.count + more.count)
        var i = 0, j = 0
        while i < found.count || j < more.count {
          if j == more.count || (i < found.count && found[i] < more[j]) {
            all.append(found[i])
            i += 1
          } else {
            all.append(more[j])
            j += 1
          }
        }
        return .success(all)
      }
    }

    /// The lines that are in the index alone (each a document of `line_fts_<part>`) and match.
    static func lines(aloneInPart part: Int64, matching expression: String, among: ClosedRange<Int64>? = nil, with store: Store) -> Result<[Int64], Failure> {
      let sql = among == nil ? "SELECT rowid FROM line_fts_\(part) WHERE line_fts_\(part) MATCH ?1"
        : "SELECT rowid FROM line_fts_\(part) WHERE line_fts_\(part) MATCH ?1 AND rowid BETWEEN ?2 AND ?3"
      guard let s = try? store.prepared(sql) else { return .failure(Failure(description: String(cString: sqlite3_errmsg(store.db)))) }
      defer { sqlite3_reset(s) }
      sqlite3_bind_text(s, 1, expression, -1, PackStore.transient)
      if let among {
        sqlite3_bind_int64(s, 2, among.lowerBound)
        sqlite3_bind_int64(s, 3, among.upperBound)
      }
      var found: [Int64] = []
      var rc = sqlite3_step(s)
      while rc == SQLITE_ROW {
        found.append(sqlite3_column_int64(s, 0))
        rc = sqlite3_step(s)
      }
      return rc == SQLITE_DONE ? .success(found) : .failure(Failure(description: String(cString: sqlite3_errmsg(store.db))))
    }

    /// The frames, by recording, where a line matching the FTS5 expression is on screen.
    /// `newest`: called with the newest part's frames as soon as they're known.
    func bits(matching expression: String, newest: (([Int64: Bits]) -> Void)? = nil) -> [Int64: Bits] {
      workLock.withLock {
        var results = [[Int64: Bits]](repeating: [:], count: parts.count)
        let workers = workers(for: parts.count)
        let numbering = self.numbering
        let next = Counter()
        results.withUnsafeMutableBufferPointer { out in
          nonisolated(unsafe) let out = out
          DispatchQueue.concurrentPerform(iterations: workers.count) { worker in
            try? workers[worker].exec("BEGIN")
            defer { try? workers[worker].exec("COMMIT") }
            while let i = next.take(below: parts.count) {
              let part = parts[i]
              let store = workers[worker]
              guard case .success(let lines) = Self.lines(inPart: part, matching: expression, with: store) else { continue }
              let found = Self.bits(of: lines, numbering, with: store)
              out[i] = found
              if i == 0 { newest?(found) }
            }
          }
        }
        var all: [Int64: Bits] = [:]
        for r in results { all.merge(r) { a, _ in a } }
        return all
      }
    }

    /// The frames, by recording, that lines (their numbers, in order) are on screen at: each
    /// recording's runs are read once, with `store`.
    static func bits(of lines: [Int64], _ numbering: Numbering, with store: Store) -> [Int64: Bits] {
      var found: [Int64: Bits] = [:]
      for group in numbering.recordings(of: lines) {
        let place = numbering.places[group.recording]
        guard let table = store.runs(of: place.segment) else { continue }
        var b = Bits(frames: place.frames)
        table.runs(ofSorted: lines[group.lines].lazy.map { Int($0 - place.first) }) { _, _, f0, n in b.add(f0, n) }
        if !b.isEmpty { found[place.segment] = b }
      }
      return found
    }

    /// The frames at which some line has the query's words gathered: the index keeps each word's
    /// place in its line, so it's asked just as the app asked its own (NEAR). `among`: only in
    /// these recordings. `newest`: only that many of them, the newest (a first look).
    func bits(gathered g: Gathered, among: Set<Int64>? = nil, newest: Int? = nil) -> [Int64: Bits] {
      var found = bits(matching: g.near)
      if let among { found = found.filter { among.contains($0.key) } }
      if let newest, found.count > newest {
        let kept = Set(found.keys.sorted(by: >).prefix(newest))
        found = found.filter { kept.contains($0.key) }
      }
      return found
    }

    /// The frames where the words of `query` are on screen at once, looked for as `Plan` says.
    func bits(_ query: String) -> [Int64: Bits] { bits(terms: PackStore.words(of: query)) }

    /// The same for words already taken out of a query (the app's `TextDatabase.queryTerms`).
    func bits(terms: [String]) -> [Int64: Bits] {
      var seen = Set<String>()
      let plan = PackStore.plan(terms.filter { seen.insert($0).inserted }, small: small)
      var result: [Int64: Bits]?
      func narrow(to found: [Int64: Bits]) {
        guard var current = result else {
          result = found
          return
        }
        for (seg, b) in current {
          var both = b
          if let other = found[seg] { both.and(other) }
          current[seg] = found[seg] == nil || both.isEmpty ? nil : both
        }
        result = current
      }
      for word in plan.words {
        narrow(to: bits(matching: "\"\(word)\"*"))
        if result?.isEmpty == true { return [:] }
      }
      if let g = plan.gathered { narrow(to: bits(gathered: g, among: result.map { Set($0.keys) })) }
      return result ?? [:]
    }

    /// Frames by recording as stretches of time (those no more than `gap` seconds apart are one).
    func stretches(of found: [Int64: Bits], gap: TimeInterval = 5) -> [Stretch] {
      PackStore.stretches(found, times: times(of: found.keys), gap: gap)
    }

    /// When every word of `query` was on screen at once, as the timeline shows it.
    func stretches(_ query: String) -> [Stretch] { stretches(of: bits(query)) }

    /// The same, with the frames of `store` that aren't sealed yet: everything captured so far.
    func stretches(_ query: String, unsealedIn store: Store, matches: (String, String) -> Bool) -> [Stretch] {
      stretches(query, unsealed: store.unsealed(), matches: matches)
    }

    /// The same, with frames that aren't sealed yet wherever they're kept (`Hot.readFrames`).
    func stretches(_ query: String, unsealed: [Int64: [(frame: Int, time: TimeInterval, boxes: [Box])]], matches: (String, String) -> Bool) -> [Stretch] {
      let plan = PackStore.plan(PackStore.words(of: query), small: small)
      let found = bits(query)
      let all = (stretches(of: found, gap: -1)
                 + PackStore.stretches(inUnsealed: unsealed, showing: plan.words, gathered: plan.gathered, matches: matches)).sorted { $0.start < $1.start }
      var grouped: [Stretch] = []
      for r in all {
        if let last = grouped.last, r.start - last.end <= 5 {
          if r.end > last.end { grouped[grouped.count - 1].end = r.end }
        } else {
          grouped.append(r)
        }
      }
      return grouped
    }

    private final class Counter: @unchecked Sendable {
      private let lock = NSLock()
    /// Serializes calls that share `connections` so concurrent callers cannot race on `Store` statements.
    private let workLock = NSRecursiveLock()
      private var n = 0
      func take(below limit: Int) -> Int? {
        lock.withLock {
          guard n < limit else { return nil }
          n += 1
          return n - 1
        }
      }
    }
  }

  // MARK: From the app's index

  /// One recording of an index as the app keeps it (`frames`, `lines`, `line_spans`), sealed: its
  /// frame count and what `Store.add` takes. Nil if it has no frames.
  static func sealed(index src: OpaquePointer?, segment seg: Int64) -> (frames: Int, sealed: Sealed, contexts: [Int64?])? {
    func rows(_ sql: String, _ each: (OpaquePointer) -> Void) {
      var s: OpaquePointer?
      guard sqlite3_prepare_v2(src, sql, -1, &s, nil) == SQLITE_OK, let s else { return }
      sqlite3_bind_int64(s, 1, seg)
      while sqlite3_step(s) == SQLITE_ROW { each(s) }
      sqlite3_finalize(s)
    }
    var t: [TimeInterval] = []
    var contexts: [Int64?] = []
    rows("SELECT time, context_id FROM frames WHERE segment_id = ?1 ORDER BY frame_index") {
      t.append(sqlite3_column_double($0, 0))
      contexts.append(sqlite3_column_type($0, 1) == SQLITE_NULL ? nil : sqlite3_column_int64($0, 1))
    }
    guard !t.isEmpty else { return nil }
    func frame(at time: TimeInterval) -> Int {
      var lo = 0, hi = t.count - 1
      while lo < hi {
        let mid = (lo + hi) / 2
        if t[mid] < time - 0.0005 { lo = mid + 1 } else { hi = mid }
      }
      return lo
    }
    var byLine: [Int64: (text: String, sightings: [Sighting])] = [:]
    rows("SELECT s.line_id, s.start, s.end, s.x, s.y, s.w, s.h, l.text FROM line_spans s JOIN lines l ON l.id = s.line_id WHERE s.segment_id = ?1") {
      let f0 = frame(at: sqlite3_column_double($0, 1)), f1 = frame(at: sqlite3_column_double($0, 2))
      let box = Box(text: "", rect: CGRect(left: sqlite3_column_double($0, 3), top: sqlite3_column_double($0, 4),
                                           across: sqlite3_column_double($0, 5), down: sqlite3_column_double($0, 6))).packed
      let id = sqlite3_column_int64($0, 0)
      if byLine[id] == nil { byLine[id] = (String(cString: sqlite3_column_text($0, 7)), []) }
      byLine[id]!.sightings.append(Sighting(line: 0, f0: f0, n: max(1, f1 - f0 + 1), x: box.x, y: box.y, w: box.w, h: box.h))
    }
    // Lines in the order they first show up (then down the screen).
    var lines = byLine.map { (id: $0.key, text: $0.value.text, sightings: $0.value.sightings.sorted { ($0.f0, $0.y, $0.x) < ($1.f0, $1.y, $1.x) }) }
    lines.sort { ($0.sightings[0].f0, $0.sightings[0].y, $0.sightings[0].x, $0.id) < ($1.sightings[0].f0, $1.sightings[0].y, $1.sightings[0].x, $1.id) }
    return (t.count, seal(times: t, lines: lines.map { ($0.text, $0.sightings) }), contexts)
  }

  /// Makes a pack store from an index as the app keeps it, recording by recording. `progress` is
  /// told how many are done, now and then.
  static func build(from index: String, to path: String, perPart: Int = 2048, progress: ((Int, Int) -> Void)? = nil) throws {
    var src: OpaquePointer?
    guard sqlite3_open_v2(index, &src, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw Failure(description: "can't open \(index)") }
    defer { sqlite3_close_v2(src) }
    sqlite3_exec(src, "PRAGMA cache_size = -524288", nil, nil, nil)
    let store = try Store(path: path, perPart: perPart)
    try store.exec("PRAGMA synchronous = OFF; PRAGMA cache_size = -262144")
    var ids: [Int64] = []
    var segments: OpaquePointer?
    guard sqlite3_prepare_v2(src, "SELECT DISTINCT segment_id FROM frames ORDER BY segment_id", -1, &segments, nil) == SQLITE_OK else {
      throw Failure(description: String(cString: sqlite3_errmsg(src)))
    }
    while sqlite3_step(segments) == SQLITE_ROW { ids.append(sqlite3_column_int64(segments, 0)) }
    sqlite3_finalize(segments)
    try store.exec("BEGIN")
    for (done, seg) in ids.enumerated() {
      guard let made = sealed(index: src, segment: seg) else { continue }
      try store.add(segment: seg, frames: made.frames, made.sealed, contexts: made.contexts, inTransaction: true)
      if (done + 1) % 500 == 0 {
        try store.exec("COMMIT; BEGIN")
        progress?(done + 1, ids.count)
      }
    }
    try store.exec("COMMIT; PRAGMA wal_checkpoint(TRUNCATE)")
  }

  // MARK: The schema as it is, to compare with

  /// The stretches a search for `query` finds in an index as the app keeps it, the way
  /// `TextDatabase.textIntervals` finds them: each word's spans in order of start, merged, the
  /// words' stretches intersected. (Every word counts: the app also treats small words specially.)
  static func stretchesAsItIs(index db: OpaquePointer?, _ query: String) -> [Stretch] {
    struct Iv {
      var start: Double, end: Double
      var seg: Int64
    }
    var result: [Iv]?
    for word in words(of: query) {
      var s: OpaquePointer?
      guard sqlite3_prepare_v2(db, """
        SELECT start, end, segment_id FROM line_spans
        WHERE line_id IN (SELECT rowid FROM lines_fts WHERE lines_fts MATCH ?1) ORDER BY start
        """, -1, &s, nil) == SQLITE_OK else { return [] }
      sqlite3_bind_text(s, 1, "\"\(word)\"*", -1, transient)
      var spans: [Iv] = []
      var last: [Int64: Int] = [:]
      while sqlite3_step(s) == SQLITE_ROW {
        let iv = Iv(start: sqlite3_column_double(s, 0), end: sqlite3_column_double(s, 1), seg: sqlite3_column_int64(s, 2))
        if let i = last[iv.seg], iv.start <= spans[i].end + 0.001 {
          if iv.end > spans[i].end { spans[i].end = iv.end }
        } else {
          last[iv.seg] = spans.count
          spans.append(iv)
        }
      }
      sqlite3_finalize(s)
      guard let current = result else {
        result = spans
        continue
      }
      var out: [Iv] = []
      var j0 = 0
      for a in current {
        while j0 < spans.count, spans[j0].end < a.start - 0.001 && spans[j0].start < a.start { j0 += 1 }
        var j = j0
        while j < spans.count, spans[j].start <= a.end + 0.001 {
          let b = spans[j]
          // (As `TextDatabase.intersect`: within the millisecond allowed but with no frame in common is no overlap.)
          let start = max(a.start, b.start), end = min(a.end, b.end)
          if b.end >= a.start - 0.001, b.seg == a.seg, start <= end { out.append(Iv(start: start, end: end, seg: a.seg)) }
          j += 1
        }
      }
      result = out.sorted { $0.start < $1.start }
    }
    var grouped: [Stretch] = []
    for iv in (result ?? []).sorted(by: { $0.start < $1.start }) {
      if let last = grouped.last, iv.start - last.end <= 5 {
        if iv.end > last.end { grouped[grouped.count - 1].end = iv.end }
      } else {
        grouped.append(Stretch(start: iv.start, end: iv.end))
      }
    }
    return grouped
  }
}
