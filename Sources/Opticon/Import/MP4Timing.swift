import Foundation

/// Changes how fast an MP4 plays without touching its video: Opticon finds frame N of a recording at
/// N / `SegmentFormat.playbackFPS` seconds, and a video recorded by something else (Rewind's are 30
/// frames a second) has its frames elsewhere. Every frame's time in an MP4 is counted in ticks of the
/// track's time scale, so changing that one number moves them all; the three durations kept in the
/// movie's own time scale (the movie's, the track's, and the edit list's) are changed to agree. Four
/// small fields in the header are rewritten in place: on a copy-on-write clone of the file, the video
/// data stays shared with the original.
enum MP4Timing {
  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  /// Makes `file` play at `fps` frames a second; returns how many frames it shows. Nothing is written
  /// if it already does. Only plain files are handled: one video track, not fragmented (anything else
  /// throws, and the file is left as it was).
  ///
  /// A file can show fewer frames than it holds: Rewind deletes frames from a video by giving it an
  /// edit list that plays around them, leaving the data where it is. Each edit says how long it plays
  /// (in the movie's time scale: stretched like the other durations) and from where in the track (in
  /// the track's own ticks: unchanged), so the same frames are shown, each for 1/`fps` s. Such files
  /// have odd frame lengths around the cuts; a frame's length is taken to be what most of them have.
  @discardableResult
  static func setFrameRate(of file: URL, to fps: Int) throws -> Int {
    let fd = open(file.path, O_RDWR)
    guard fd >= 0 else { throw Failure(description: "can't open \(file.lastPathComponent)") }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0 else { throw Failure(description: "can't read \(file.lastPathComponent)") }
    guard let (moovAt, moovSize) = topLevelBox("moov", in: fd, size: Int(info.st_size)) else {
      throw Failure(description: "\(file.lastPathComponent) has no movie header")
    }
    guard moovSize < 64 << 20 else { throw Failure(description: "\(file.lastPathComponent): movie header too large") }
    var moov = [UInt8](repeating: 0, count: moovSize)
    guard pread(fd, &moov, moovSize, off_t(moovAt)) == moovSize else { throw Failure(description: "can't read \(file.lastPathComponent)") }

    let layout = try parse(moov, name: file.lastPathComponent)
    let newScale = fps * layout.frameTicks
    guard newScale > 0, newScale <= Int(UInt32.max) else { throw Failure(description: "\(file.lastPathComponent): frame rate out of range") }
    if newScale == layout.mediaScale { return layout.frames }

    // Durations in the movie's time scale stretch by old/new (rounded up, so the last frame isn't cut).
    func stretched(_ ticks: UInt64) -> UInt64 {
      (ticks * UInt64(layout.mediaScale) + UInt64(newScale) - 1) / UInt64(newScale)
    }
    write(UInt64(newScale), at: layout.mediaScaleAt, bytes: 4, into: &moov)
    for field in layout.movieDurations {
      let old = read(moov, at: field.at, bytes: field.bytes)
      let new = stretched(old)
      guard field.bytes == 8 || new <= UInt64(UInt32.max) else { throw Failure(description: "\(file.lastPathComponent): duration out of range") }
      write(new, at: field.at, bytes: field.bytes, into: &moov)
    }
    guard pwrite(fd, moov, moovSize, off_t(moovAt)) == moovSize else { throw Failure(description: "can't write \(file.lastPathComponent)") }
    return layout.frames
  }

  // MARK: Reading the header

  private struct Layout {
    /// The track's time scale (ticks a second) and where it's written.
    var mediaScale = 0
    var mediaScaleAt = 0
    /// How many ticks each frame lasts (most of them), and how many frames are shown.
    var frameTicks = 0
    var frames = 0
    /// The durations counted in the movie's time scale: where each is and how wide.
    var movieDurations: [(at: Int, bytes: Int)] = []
  }

  private struct Box {
    var type: String
    /// Where its contents start and end in the header.
    var body: Range<Int>
  }

  /// The boxes directly inside `range`.
  private static func boxes(_ b: [UInt8], in range: Range<Int>) -> [Box] {
    var out: [Box] = []
    var at = range.lowerBound
    while at + 8 <= range.upperBound {
      var size = Int(read(b, at: at, bytes: 4))
      let type = String(decoding: b[(at + 4)..<(at + 8)], as: UTF8.self)
      var head = 8
      if size == 1 {
        guard at + 16 <= range.upperBound else { break }
        size = Int(read(b, at: at + 8, bytes: 8))
        head = 16
      } else if size == 0 {
        size = range.upperBound - at
      }
      guard size >= head, at + size <= range.upperBound else { break }
      out.append(Box(type: type, body: (at + head)..<(at + size)))
      at += size
    }
    return out
  }

  private static func parse(_ moov: [UInt8], name: String) throws -> Layout {
    var layout = Layout()
    let top = boxes(moov, in: 0..<moov.count)
    guard top.count == 1, top[0].type == "moov" else { throw Failure(description: "\(name): unreadable movie header") }
    let inside = boxes(moov, in: top[0].body)
    guard !inside.contains(where: { $0.type == "mvex" }) else { throw Failure(description: "\(name): fragmented video isn't supported") }
    let tracks = inside.filter { $0.type == "trak" }
    guard tracks.count == 1, let track = tracks.first else { throw Failure(description: "\(name): expected one track, found \(tracks.count)") }
    guard let mvhd = inside.first(where: { $0.type == "mvhd" }) else { throw Failure(description: "\(name): no movie header") }
    // Version 0 boxes keep times in 32 bits, version 1 in 64: [version+flags 4][created][modified][time scale 4][duration].
    func duration(of box: Box, timeScaleFirst: Bool) -> (at: Int, bytes: Int) {
      let wide = moov[box.body.lowerBound] == 1
      // (tkhd has a track ID and 4 reserved bytes where the others have a time scale.)
      let skip = 4 + (wide ? 16 : 8) + (timeScaleFirst ? 4 : 8)
      return (box.body.lowerBound + skip, wide ? 8 : 4)
    }
    let movieDuration = duration(of: mvhd, timeScaleFirst: true)
    layout.movieDurations.append(movieDuration)
    let movieScale = Int(read(moov, at: movieDuration.at - 4, bytes: 4))

    /// What the edit list plays in all, in the movie's time scale (nil: no edit list, so everything).
    var shown: UInt64?
    let trackBoxes = boxes(moov, in: track.body)
    guard let tkhd = trackBoxes.first(where: { $0.type == "tkhd" }), let mdia = trackBoxes.first(where: { $0.type == "mdia" })
    else { throw Failure(description: "\(name): incomplete track") }
    layout.movieDurations.append(duration(of: tkhd, timeScaleFirst: false))
    if let edts = trackBoxes.first(where: { $0.type == "edts" }),
      let elst = boxes(moov, in: edts.body).first(where: { $0.type == "elst" }) {
      // [version+flags 4][count 4] then per edit: [duration][media time][rate 4], 32 or 64 bits wide.
      let wide = moov[elst.body.lowerBound] == 1
      let count = Int(read(moov, at: elst.body.lowerBound + 4, bytes: 4))
      let entry = wide ? 20 : 12
      guard elst.body.lowerBound + 8 + count * entry <= elst.body.upperBound else { throw Failure(description: "\(name): bad edit list") }
      for i in 0..<count {
        let at = elst.body.lowerBound + 8 + i * entry
        layout.movieDurations.append((at, wide ? 8 : 4))
        // An edit that plays nothing for a while (media time -1) would put every later frame off its place.
        let from = read(moov, at: at + (wide ? 8 : 4), bytes: wide ? 8 : 4)
        guard from != (wide ? UInt64.max : UInt64(UInt32.max)) else { throw Failure(description: "\(name): a gap in its edit list isn't supported") }
        shown = (shown ?? 0) + read(moov, at: at, bytes: wide ? 8 : 4)
      }
    }

    let mediaBoxes = boxes(moov, in: mdia.body)
    guard let mdhd = mediaBoxes.first(where: { $0.type == "mdhd" }), let hdlr = mediaBoxes.first(where: { $0.type == "hdlr" }),
      let minf = mediaBoxes.first(where: { $0.type == "minf" })
    else { throw Failure(description: "\(name): incomplete track") }
    guard hdlr.body.count >= 12, String(decoding: moov[(hdlr.body.lowerBound + 8)..<(hdlr.body.lowerBound + 12)], as: UTF8.self) == "vide"
    else { throw Failure(description: "\(name): not a video track") }
    layout.mediaScaleAt = mdhd.body.lowerBound + 4 + (moov[mdhd.body.lowerBound] == 1 ? 16 : 8)
    layout.mediaScale = Int(read(moov, at: layout.mediaScaleAt, bytes: 4))

    guard let stbl = boxes(moov, in: minf.body).first(where: { $0.type == "stbl" }),
      let stts = boxes(moov, in: stbl.body).first(where: { $0.type == "stts" })
    else { throw Failure(description: "\(name): no frame timing") }
    // [version+flags 4][count 4] then runs of [frames 4][ticks each 4].
    let runs = Int(read(moov, at: stts.body.lowerBound + 4, bytes: 4))
    guard runs > 0, stts.body.lowerBound + 8 + runs * 8 <= stts.body.upperBound else { throw Failure(description: "\(name): no frames") }
    var lengths: [Int: Int] = [:]  // ticks → how many frames last that long
    var held = 0
    for i in 0..<runs {
      let at = stts.body.lowerBound + 8 + i * 8
      let frames = Int(read(moov, at: at, bytes: 4)), ticks = Int(read(moov, at: at + 4, bytes: 4))
      lengths[ticks, default: 0] += frames
      held += frames
    }
    layout.frameTicks = lengths.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? 0
    guard layout.frameTicks > 0, layout.mediaScale > 0, movieScale > 0 else { throw Failure(description: "\(name): bad frame timing") }
    if let shown {
      // What's played, in the track's ticks, is so many frames (to the nearest: scales rarely divide evenly).
      let ticks = Double(shown) * Double(layout.mediaScale) / Double(movieScale)
      layout.frames = min(held, Int((ticks / Double(layout.frameTicks)).rounded()))
    } else {
      guard lengths.count == 1 else { throw Failure(description: "\(name): frames of different lengths") }
      layout.frames = held
    }
    return layout
  }

  /// Where a box at the file's top level starts, and its size.
  private static func topLevelBox(_ type: String, in fd: Int32, size fileSize: Int) -> (at: Int, size: Int)? {
    var at = 0
    var head = [UInt8](repeating: 0, count: 16)
    while at + 8 <= fileSize, pread(fd, &head, 16, off_t(at)) >= 8 {
      var size = Int(read(head, at: 0, bytes: 4))
      if size == 1 { size = Int(read(head, at: 8, bytes: 8)) } else if size == 0 { size = fileSize - at }
      guard size >= 8, at + size <= fileSize else { return nil }
      if String(decoding: head[4..<8], as: UTF8.self) == type { return (at, size) }
      at += size
    }
    return nil
  }

  private static func read(_ b: [UInt8], at: Int, bytes: Int) -> UInt64 {
    var v: UInt64 = 0
    for i in 0..<bytes { v = v << 8 | UInt64(b[at + i]) }
    return v
  }

  private static func write(_ v: UInt64, at: Int, bytes: Int, into b: inout [UInt8]) {
    for i in 0..<bytes { b[at + i] = UInt8(truncatingIfNeeded: v >> UInt64(8 * (bytes - 1 - i))) }
  }
}
