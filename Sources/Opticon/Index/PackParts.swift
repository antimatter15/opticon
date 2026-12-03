import Compression
import Foundation

/// The parts of a sealed recording kept so that each can be read without the others, and one
/// line's without the rest (PackStore.swift says what a recording's lines and sightings are):
///
/// - **Runs** (`Runs`): each line's runs of frames, with a small directory every `step` lines, so a
///   line's runs are found by reading a few bytes and not the recording's whole. A line that's on
///   screen for exactly the frames the line before it is (a screenful comes and goes together) is
///   one byte.
/// - **Text** (`TextChunks`): the lines' text in chunks, each compressed on its own and cut to fill
///   a page of the file: a line's text is one row to read and some eight kilobytes to unpack.
/// - **Boxes**: each sighting's place, a column at a time as differences (as a pack had them),
///   compressed whole: read when a place is asked for, or for everything on screen at a frame.
extension PackStore {
  // MARK: A recording in parts

  /// A recording unpacked (what `unpack` reads), taken apart into what's kept apart.
  struct Parts {
    /// Each line's text.
    var lines: [[UInt8]] = []
    /// How many sightings each line has, and their runs of frames one after another.
    var counts: [Int] = []
    var runs: [(f0: Int, n: Int)] = []
    /// Each sighting's box: four columns of differences, as they are in the recording unpacked.
    var boxes: [UInt8] = []

    init(_ bytes: [UInt8]) {
      guard !bytes.isEmpty else { return }
      bytes.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        var r = Reader(base, count: buf.count)
        let n = r.varint()
        guard !r.overflow, n >= 0, n <= buf.count else { return }
        lines.reserveCapacity(n)
        for _ in 0..<n {
          let length = r.varint()
          guard let slice = r.slice(length) else { lines = []; return }
          lines.append(Array(slice))
        }
        counts.reserveCapacity(n)
        for _ in 0..<n {
          let k = r.varint()
          guard !r.overflow, k >= 0, k <= buf.count else { lines = []; counts = []; runs = []; return }
          counts.append(k)
          var f = 0
          for _ in 0..<k {
            let df = r.varint(), dn = r.varint()
            guard !r.overflow, df >= 0, dn >= 0 else { lines = []; counts = []; runs = []; return }
            f += df
            runs.append((f, dn + 1))
          }
        }
        guard r.at <= buf.count else { lines = []; counts = []; runs = []; return }
        boxes = Array(UnsafeBufferPointer(rebasing: buf[r.at...]))
      }
    }

    /// Put together again from its parts: the recording unpacked, byte for byte.
    static func bytes(lines: [[UInt8]], counts: [Int], runs: [(f0: Int, n: Int)], boxes: [UInt8]) -> [UInt8] {
      var w = Writer()
      w.varint(lines.count)
      for l in lines {
        w.varint(l.count)
        w.bytes.append(contentsOf: l)
      }
      var at = 0
      for k in counts {
        w.varint(k)
        var f = 0
        for r in runs[at..<(at + k)] {
          w.varint(r.f0 - f)
          w.varint(r.n - 1)
          f = r.f0
        }
        at += k
      }
      w.bytes.append(contentsOf: boxes)
      return w.bytes
    }

    /// The same recording with its lines in another order: `order[i]`, which of the lines is the
    /// `i`th now. `placed`: its sightings' boxes, as `PackStore.boxes` reads them (they're kept as
    /// differences from one line to the next, so they're written again).
    func reordered(_ order: [Int], placed: [(x: UInt16, y: UInt16, w: UInt16, h: UInt16)]) -> Parts {
      var starts: [Int] = []
      starts.reserveCapacity(counts.count)
      var at = 0
      for k in counts {
        starts.append(at)
        at += k
      }
      var out = Parts([])
      out.lines = order.map { lines[$0] }
      out.counts = order.map { counts[$0] }
      out.runs.reserveCapacity(runs.count)
      var moved: [(x: UInt16, y: UInt16, w: UInt16, h: UInt16)] = []
      moved.reserveCapacity(placed.count)
      for line in order {
        for k in starts[line]..<(starts[line] + counts[line]) {
          out.runs.append(runs[k])
          moved.append(k < placed.count ? placed[k] : (0, 0, 0, 0))
        }
      }
      out.boxes = PackStore.columns(of: moved, counts: out.counts)
      return out
    }
  }

  /// Sightings' boxes as `Parts.boxes` has them: a column at a time, as differences from the
  /// line's previous sighting, or for its first from the line before's first (as `seal` writes them).
  static func columns(of boxes: [(x: UInt16, y: UInt16, w: UInt16, h: UInt16)], counts: [Int]) -> [UInt8] {
    var w = Writer()
    for field in 0..<4 {
      var i = 0, previousFirst = 0
      for runs in counts {
        var previous = previousFirst
        for k in 0..<runs where i < boxes.count {
          let box = boxes[i]
          let v = Int(field == 0 ? box.x : field == 1 ? box.y : field == 2 ? box.w : box.h) >> 3
          let d = v - previous
          w.varint(d >= 0 ? d << 1 : (-d << 1) - 1)
          previous = v
          if k == 0 { previousFirst = v }
          i += 1
        }
      }
    }
    return w.bytes
  }

  /// Each sighting's box (16-bit steps, as `Box` has them), from the four columns of differences
  /// (`Parts.boxes`) and how many sightings each line has.
  static func boxes(_ bytes: [UInt8], counts: [Int]) -> [(x: UInt16, y: UInt16, w: UInt16, h: UInt16)] {
    let total = counts.reduce(0, +)
    guard total > 0 else { return [] }
    var out = [(x: UInt16, y: UInt16, w: UInt16, h: UInt16)](repeating: (0, 0, 0, 0), count: total)
    guard !bytes.isEmpty else { return out }
    // (Through pointers: this is read for every sighting of a recording, four times over.)
    out.withUnsafeMutableBufferPointer { out in
      bytes.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        counts.withUnsafeBufferPointer { counts in
          var r = Reader(base, count: buf.count)
          let end = buf.count
          for field in 0..<4 {
            var i = 0
            var previousFirst = 0
            for runs in counts {
              var previous = previousFirst
              for k in 0..<runs {
                guard r.at < end, i < total else { return }
                let z = r.varint()
                guard !r.overflow else { return }
                previous += z & 1 == 0 ? z >> 1 : -((z + 1) >> 1)
                if k == 0 { previousFirst = previous }
                let step = UInt16(truncatingIfNeeded: previous << 3)
                switch field {
                case 0: out[i].x = step
                case 1: out[i].y = step
                case 2: out[i].w = step
                default: out[i].h = step
                }
                i += 1
              }
            }
          }
        }
      }
    }
    return out
  }

  /// Bytes as they're kept: how long they are, then compressed (or as they are, if that's no smaller).
  static func kept(_ plain: [UInt8]) -> [UInt8] {
    var w = Writer()
    w.varint(plain.count)
    let small = compress(plain)
    w.bytes.append(contentsOf: !small.isEmpty && small.count < plain.count ? small : plain)
    return w.bytes
  }

  /// What `kept` was given. Nil if it doesn't unpack to the length it says.
  static func plain(_ kept: UnsafeRawBufferPointer) -> [UInt8]? {
    guard let base = kept.baseAddress, kept.count > 0 else { return nil }
    var r = Reader(base.assumingMemoryBound(to: UInt8.self), count: kept.count)
    let size = r.varint()
    let left = kept.count - r.at
    guard !r.overflow, size >= 0, left >= 0 else { return nil }
    if left == size { return Array(UnsafeRawBufferPointer(start: base + r.at, count: left)) }
    let plain = decompress(base + r.at, left, raw: size)
    return plain.count == size ? plain : nil
  }

  /// A sealed recording being read: its runs, and its boxes and text as they're first needed
  /// (each read once, with the connection given, and kept).
  final class Recording {
    let place: Place
    let runs: Runs.Table
    private var boxes: [(x: UInt16, y: UInt16, w: UInt16, h: UInt16)]?
    /// The chunks of its text read so far.
    private var chunks: [(id: Int64, chunk: TextChunks.Chunk)] = []

    init?(_ place: Place, in store: Store) {
      guard let runs = store.runs(of: place.segment) else { return nil }
      self.place = place
      self.runs = runs
    }

    convenience init?(_ segment: Int64, in store: Store) {
      guard let place = store.lines(of: segment) else { return nil }
      self.init(place, in: store)
    }

    /// A line's text (`line`: its place among the recording's lines).
    func text(of line: Int, in store: Store) -> String {
      let number = place.first + Int64(line)
      if let c = chunks.first(where: { number >= $0.id && number < $0.id + Int64($0.chunk.count) }) { return c.chunk.line(Int(number - c.id)) }
      guard let c = store.chunk(holding: number) else { return "" }
      chunks.append(c)
      return c.chunk.line(Int(number - c.id))
    }

    /// A sighting's box (`sighting`: which of the recording's, counted in the order of lines).
    func box(of sighting: Int, in store: Store) -> (x: UInt16, y: UInt16, w: UInt16, h: UInt16) {
      if boxes == nil { boxes = store.boxes(of: place.segment).map { PackStore.boxes($0, counts: runs.all().counts) } ?? [] }
      return sighting < boxes!.count ? boxes![sighting] : (0, 0, 0, 0)
    }

    /// The boxes on screen at one frame, each with the frame its sighting began at, in the order
    /// of lines: only the lines on screen then are read.
    func placedBoxes(at frame: Int, in store: Store) -> [(box: Box, since: Int)] {
      var visible: [(line: Int, sighting: Int, since: Int)] = []
      runs.runs(ofSorted: 0..<place.lines) { line, sighting, f0, n in
        if frame >= f0, frame < f0 + n { visible.append((line, sighting, f0)) }
      }
      return visible.map { v in
        let b = box(of: v.sighting, in: store)
        return (Box(text: text(of: v.line, in: store), x: b.x, y: b.y, w: b.w, h: b.h), v.since)
      }
    }
  }

  // MARK: Runs

  /// A recording's lines' runs of frames.
  ///
  ///     lines, then for every `step`th line: (bytes, sightings) since the one before, as varints;
  ///     then a line at a time: its sightings + 1 (0: the same runs as the line before; never
  ///     where the directory points), each as (first frame − the one before's, frames − 1).
  enum Runs {
    static let step = 16

    /// `counts[i]` sightings of line i, in order, their runs in `runs` one after another.
    static func encode(counts: [Int], runs: [(f0: Int, n: Int)]) -> [UInt8] {
      var data = Writer()
      var directory = Writer()
      var at = 0
      var previous: ArraySlice<(f0: Int, n: Int)> = []
      var lastOffset = 0, lastSightings = 0
      for (line, count) in counts.enumerated() {
        let mine = runs[at..<(at + count)]
        if line % step == 0 {
          directory.varint(data.bytes.count - lastOffset)
          directory.varint(at - lastSightings)
          lastOffset = data.bytes.count
          lastSightings = at
        }
        if line % step != 0, count > 0, mine.count == previous.count, zip(mine, previous).allSatisfy({ $0.f0 == $1.f0 && $0.n == $1.n }) {
          data.varint(0)
        } else {
          data.varint(count + 1)
          var f = 0
          for r in mine {
            data.varint(r.f0 - f)
            data.varint(r.n - 1)
            f = r.f0
          }
        }
        previous = mine
        at += count
      }
      var out = Writer()
      out.varint(counts.count)
      out.bytes.append(contentsOf: directory.bytes)
      out.bytes.append(contentsOf: data.bytes)
      return out.bytes
    }

    /// A recording's runs, to look lines up in.
    struct Table {
      let bytes: [UInt8]
      let lines: Int
      /// For every `step`th line: where its runs are in `bytes`, and how many sightings come before it.
      private let offsets: [Int32]
      private let before: [Int32]

      init(_ bytes: [UInt8]) {
        self.bytes = bytes
        guard !bytes.isEmpty else {
          lines = 0
          offsets = []
          before = []
          return
        }
        var lines = 0
        var offsets: [Int32] = [], before: [Int32] = []
        bytes.withUnsafeBufferPointer { buf in
          guard let base = buf.baseAddress else { return }
          var r = Reader(base, count: buf.count)
          let n = r.varint()
          let entries = (n + Runs.step - 1) / Runs.step
          guard !r.overflow, n >= 0, entries >= 0, entries <= buf.count else { return }
          offsets.reserveCapacity(entries)
          before.reserveCapacity(entries)
          var offset = 0, sightings = 0
          for _ in 0..<entries {
            let doff = r.varint(), ds = r.varint()
            guard !r.overflow, doff >= 0, ds >= 0 else { offsets = []; before = []; return }
            offset += doff
            sightings += ds
            guard offset <= buf.count else { offsets = []; before = []; return }
            offsets.append(Int32(offset))
            before.append(Int32(sightings))
          }
          for i in offsets.indices {
            let shifted = Int(offsets[i]) + r.at
            guard shifted <= buf.count else { offsets = []; before = []; return }
            offsets[i] = Int32(shifted)
          }
          lines = n
        }
        self.lines = lines
        self.offsets = offsets
        self.before = before
      }

      /// A line's runs, and which sighting of the recording (counted in the order of lines) its first is.
      func runs(of line: Int, _ each: (_ f0: Int, _ n: Int) -> Void) -> (first: Int, count: Int) {
        let block = line / Runs.step
        guard line >= 0, line < lines, offsets.indices.contains(block) else { return (0, 0) }
        return bytes.withUnsafeBufferPointer { buf in
          guard let base = buf.baseAddress else { return (0, 0) }
          var r = Reader(base, count: buf.count)
          r.at = Int(offsets[block])
          var first = Int(before[block])
          var explicit = r.at, count = 0
          for i in (block * Runs.step)...line {
            let here = r.at
            let k = r.varint()
            guard !r.overflow else { return (0, 0) }
            if k > 0 {
              explicit = here
              count = k - 1
              if i < line {
                for _ in 0..<count {
                  _ = r.varint()
                  _ = r.varint()
                  if r.overflow { return (0, 0) }
                }
              }
            }
            if i < line { first += count }
          }
          r.at = explicit
          _ = r.varint()
          var f = 0
          for _ in 0..<count {
            let df = r.varint(), dn = r.varint()
            guard !r.overflow, df >= 0, dn >= 0 else { break }
            f += df
            each(f, dn + 1)
          }
          return (first, count)
        }
      }

      /// The runs of several lines, given in order (each once): one pass over the blocks they're
      /// in. `sighting`: which sighting of the recording it is, counted in the order of lines.
      func runs(ofSorted wanted: some Sequence<Int>, _ each: (_ line: Int, _ sighting: Int, _ f0: Int, _ n: Int) -> Void) {
        guard lines > 0, !offsets.isEmpty else { return }
        bytes.withUnsafeBufferPointer { buf in
          guard let base = buf.baseAddress else { return }
          var r = Reader(base, count: buf.count)
          var block = -1
          var next = 0          // the line `r` is about to read
          var passed = 0        // sightings of the lines before `next`
          var explicit = 0, count = 0
          for line in wanted where line >= 0 && line < lines {
            if line / Runs.step != block || line < next {
              block = line / Runs.step
              guard offsets.indices.contains(block) else { return }
              r.at = Int(offsets[block])
              next = block * Runs.step
              passed = Int(before[block])
              count = 0
            }
            while next <= line {
              let here = r.at
              let k = r.varint()
              guard !r.overflow else { return }
              if k > 0 {
                explicit = here
                count = k - 1
                for _ in 0..<count {
                  _ = r.varint()
                  _ = r.varint()
                  if r.overflow { return }
                }
              }
              passed += count
              next += 1
            }
            var again = Reader(base, count: buf.count)
            again.at = explicit
            _ = again.varint()
            var f = 0
            for k in 0..<count {
              let df = again.varint(), dn = again.varint()
              guard !again.overflow, df >= 0, dn >= 0 else { return }
              f += df
              each(line, passed - count + k, f, dn + 1)
            }
          }
        }
      }

      /// Every line's runs, in order: `counts[i]` of them for line i.
      func all() -> (counts: [Int], runs: [(f0: Int, n: Int)]) {
        guard lines > 0, !offsets.isEmpty else { return ([], []) }
        var counts = [Int](repeating: 0, count: lines)
        var runs: [(f0: Int, n: Int)] = []
        runs.reserveCapacity(bytes.count / 2)
        let lines = self.lines, first = Int(offsets[0])
        bytes.withUnsafeBufferPointer { buf in
          guard let base = buf.baseAddress else { return }
          var r = Reader(base, count: buf.count)
          r.at = first
          var from = 0
          for i in 0..<lines {
            let k = r.varint()
            guard !r.overflow else { break }
            if k == 0 {
              guard i > 0 else { break }
              // (One at a time: a slice of the array itself would have it copied whole to be added to.)
              counts[i] = counts[i - 1]
              for j in 0..<counts[i] { runs.append(runs[from + j]) }
              from = runs.count - counts[i]
            } else {
              counts[i] = k - 1
              from = runs.count
              var f = 0
              for _ in 0..<(k - 1) {
                let df = r.varint(), dn = r.varint()
                guard !r.overflow, df >= 0, dn >= 0 else { return }
                f += df
                runs.append((f, dn + 1))
              }
            }
          }
        }
        return (counts, runs)
      }
    }
  }

  // MARK: Text

  /// Lines' text in chunks, each compressed on its own.
  ///
  ///     the chunk unpacked: lines, each line's length, then the lines' bytes one after another;
  ///     as it's kept: how long that is, then it compressed (or as it is, if that's no smaller).
  enum TextChunks {
    /// What a chunk may take as it's kept, to be a row that fills a page of the file and no more
    /// (a row of 4,096-byte pages keeps up to 4,061 bytes in its page; the rest is the row's own).
    /// A smaller chunk unpacks faster and compresses worse: two to a page are 85 MB more for a
    /// library whose text is 300 MB this way, and 255 MB with a recording's text whole.
    static let budget = 4050

    static func plain(_ lines: ArraySlice<[UInt8]>) -> [UInt8] {
      var w = Writer()
      w.varint(lines.count)
      for l in lines { w.varint(l.count) }
      for l in lines { w.bytes.append(contentsOf: l) }
      return w.bytes
    }

    /// Cuts lines into chunks that each take about `budget` bytes as kept: `(lines, bytes)` a chunk.
    static func cut(_ lines: [[UInt8]], budget: Int = TextChunks.budget) -> [(lines: Int, bytes: [UInt8])] {
      var out: [(lines: Int, bytes: [UInt8])] = []
      var from = 0
      // (About how many bytes of text come to the budget: learned from each chunk for the next.)
      var guess = budget * 3
      while from < lines.count {
        var best: (count: Int, bytes: [UInt8])?
        var tried = 0
        var count = 0
        while tried < 4 {
          tried += 1
          count = 0
          var raw = 0
          while from + count < lines.count, count == 0 || raw + lines[from + count].count + 1 <= guess {
            raw += lines[from + count].count + 1
            count += 1
          }
          let bytes = PackStore.kept(plain(lines[from..<(from + count)]))
          if bytes.count <= budget || count == 1 {
            if best == nil || count > best!.count { best = (count, bytes) }
            // Room for more, and more to take: a bigger guess.
            if from + count >= lines.count || bytes.count * 10 >= budget * 9 { break }
            guess = max(guess + 64, Int(Double(raw) * Double(budget) / Double(max(1, bytes.count)) * 0.97))
          } else {
            guess = max(64, Int(Double(raw) * Double(budget) / Double(bytes.count) * 0.95))
            if let found = best, found.count >= count - 1 { break }
          }
        }
        if best == nil {
          // (Nothing fit in four tries: the smallest tried, cut down a line at a time.)
          while count > 1 {
            count -= 1
            let bytes = PackStore.kept(plain(lines[from..<(from + count)]))
            if bytes.count <= budget || count == 1 {
              best = (count, bytes)
              break
            }
          }
        }
        let chosen = best ?? (1, PackStore.kept(plain(lines[from..<(from + 1)])))
        out.append((chosen.count, chosen.bytes))
        from += chosen.count
      }
      return out
    }

    /// A chunk's lines, unpacked.
    struct Chunk {
      let plain: [UInt8]
      /// Where each line begins in `plain` (and, last, where the last one ends).
      let starts: [Int32]

      init?(_ kept: UnsafeRawBufferPointer) {
        guard let plain = PackStore.plain(kept), !plain.isEmpty else { return nil }
        var starts: [Int32] = []
        let ok: Bool = plain.withUnsafeBufferPointer { buf in
          guard let base = buf.baseAddress else { return false }
          var p = Reader(base, count: buf.count)
          let n = p.varint()
          guard !p.overflow, n >= 0, n <= buf.count else { return false }
          starts.reserveCapacity(n + 1)
          var lengths = [Int](repeating: 0, count: n)
          for i in 0..<n {
            let len = p.varint()
            guard !p.overflow, len >= 0, len <= buf.count else { return false }
            lengths[i] = len
          }
          var at = p.at
          for i in 0..<n {
            guard at <= buf.count - lengths[i] else { return false }
            starts.append(Int32(at))
            at += lengths[i]
          }
          starts.append(Int32(at))
          return true
        }
        guard ok else { return nil }
        self.plain = plain
        self.starts = starts
      }

      var count: Int { starts.count - 1 }

      func line(_ i: Int) -> String {
        plain.withUnsafeBufferPointer { String(decoding: UnsafeBufferPointer(rebasing: $0[Int(starts[i])..<Int(starts[i + 1])]), as: UTF8.self) }
      }

      func bytes(_ i: Int) -> ArraySlice<UInt8> { plain[Int(starts[i])..<Int(starts[i + 1])] }
    }
  }
}
