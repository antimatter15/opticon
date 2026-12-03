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
    let (newScale, scaleOverflow) = fps.multipliedReportingOverflow(by: layout.frameTicks)
    guard !scaleOverflow, newScale > 0, newScale <= Int(UInt32.max) else { throw Failure(description: "\(file.lastPathComponent): frame rate out of range") }
    if newScale == layout.mediaScale { return layout.frames }

    // Durations in the movie's time scale stretch by old/new (rounded up, so the last frame isn't cut).
    func stretched(_ ticks: UInt64) throws -> UInt64 {
      let scale = UInt64(newScale)
      let (hi, lo) = ticks.multipliedFullWidth(by: UInt64(layout.mediaScale))
      let (sumLo, carry) = lo.addingReportingOverflow(scale - 1)
      let (sumHi, hiOverflow) = hi.addingReportingOverflow(carry ? 1 : 0)
      guard !hiOverflow, sumHi < scale else {
        throw Failure(description: "\(file.lastPathComponent): duration out of range")
      }
      return scale.dividingFullWidth((high: sumHi, low: sumLo)).quotient
    }
    write(UInt64(newScale), at: layout.mediaScaleAt, bytes: 4, into: &moov)
    for field in layout.movieDurations {
      let old = read(moov, at: field.at, bytes: field.bytes)
      let new = try stretched(old)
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
    while at <= range.upperBound - 8 {
      var rawSize = read(b, at: at, bytes: 4)
      let type = String(decoding: b[(at + 4)..<(at + 8)], as: UTF8.self)
      var head = 8
      if rawSize == 1 {
        guard at <= range.upperBound - 16 else { break }
        rawSize = read(b, at: at + 8, bytes: 8)
        head = 16
      } else if rawSize == 0 {
        rawSize = UInt64(range.upperBound - at)
      }
      guard rawSize >= UInt64(head), rawSize <= UInt64(range.upperBound - at) else { break }
      let size = Int(rawSize)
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
    func duration(of box: Box, timeScaleFirst: Bool) throws -> (at: Int, bytes: Int) {
      guard box.body.count >= 4 else { throw Failure(description: "\(name): truncated \(box.type)") }
      let wide = moov[box.body.lowerBound] == 1
      // (tkhd has a track ID and 4 reserved bytes where the others have a time scale.)
      let skip = 4 + (wide ? 16 : 8) + (timeScaleFirst ? 4 : 8)
      let width = wide ? 8 : 4
      guard box.body.count >= skip + width else { throw Failure(description: "\(name): truncated \(box.type)") }
      return (box.body.lowerBound + skip, width)
    }
    let movieDuration = try duration(of: mvhd, timeScaleFirst: true)
    layout.movieDurations.append(movieDuration)
    let movieScale = Int(read(moov, at: movieDuration.at - 4, bytes: 4))

    /// What the edit list plays in all, in the movie's time scale (nil: no edit list, so everything).
    var shown: UInt64?
    let trackBoxes = boxes(moov, in: track.body)
    guard let tkhd = trackBoxes.first(where: { $0.type == "tkhd" }), let mdia = trackBoxes.first(where: { $0.type == "mdia" })
    else { throw Failure(description: "\(name): incomplete track") }
    layout.movieDurations.append(try duration(of: tkhd, timeScaleFirst: false))
    if let edts = trackBoxes.first(where: { $0.type == "edts" }),
      let elst = boxes(moov, in: edts.body).first(where: { $0.type == "elst" }) {
      // [version+flags 4][count 4] then per edit: [duration][media time][rate 4], 32 or 64 bits wide.
      guard elst.body.count >= 8 else { throw Failure(description: "\(name): bad edit list") }
      let wide = moov[elst.body.lowerBound] == 1
      let count = Int(read(moov, at: elst.body.lowerBound + 4, bytes: 4))
      let entry = wide ? 20 : 12
      let (needed, mulOverflow) = count.multipliedReportingOverflow(by: entry)
      guard !mulOverflow, needed <= elst.body.count - 8 else { throw Failure(description: "\(name): bad edit list") }
      for i in 0..<count {
        let at = elst.body.lowerBound + 8 + i * entry
        layout.movieDurations.append((at, wide ? 8 : 4))
        // An edit that plays nothing for a while (media time -1) would put every later frame off its place.
        let from = read(moov, at: at + (wide ? 8 : 4), bytes: wide ? 8 : 4)
        guard from != (wide ? UInt64.max : UInt64(UInt32.max)) else { throw Failure(description: "\(name): a gap in its edit list isn't supported") }
        let (sum, addOverflow) = (shown ?? 0).addingReportingOverflow(read(moov, at: at, bytes: wide ? 8 : 4))
        guard !addOverflow else { throw Failure(description: "\(name): edit list duration overflow") }
        shown = sum
      }
    }

    let mediaBoxes = boxes(moov, in: mdia.body)
    guard let mdhd = mediaBoxes.first(where: { $0.type == "mdhd" }), let hdlr = mediaBoxes.first(where: { $0.type == "hdlr" }),
      let minf = mediaBoxes.first(where: { $0.type == "minf" })
    else { throw Failure(description: "\(name): incomplete track") }
    guard hdlr.body.count >= 12, String(decoding: moov[(hdlr.body.lowerBound + 8)..<(hdlr.body.lowerBound + 12)], as: UTF8.self) == "vide"
    else { throw Failure(description: "\(name): not a video track") }
    guard mdhd.body.count >= 4 else { throw Failure(description: "\(name): truncated mdhd") }
    let mdhdOffset = 4 + (moov[mdhd.body.lowerBound] == 1 ? 16 : 8)
    guard mdhd.body.count >= mdhdOffset + 4 else { throw Failure(description: "\(name): truncated mdhd") }
    layout.mediaScaleAt = mdhd.body.lowerBound + mdhdOffset
    layout.mediaScale = Int(read(moov, at: layout.mediaScaleAt, bytes: 4))

    guard let stbl = boxes(moov, in: minf.body).first(where: { $0.type == "stbl" }),
      let stts = boxes(moov, in: stbl.body).first(where: { $0.type == "stts" })
    else { throw Failure(description: "\(name): no frame timing") }
    // [version+flags 4][count 4] then runs of [frames 4][ticks each 4].
    guard stts.body.count >= 8 else { throw Failure(description: "\(name): no frames") }
    let runs = Int(read(moov, at: stts.body.lowerBound + 4, bytes: 4))
    let (runsBytes, runsOverflow) = runs.multipliedReportingOverflow(by: 8)
    guard runs > 0, !runsOverflow, runsBytes <= stts.body.count - 8 else { throw Failure(description: "\(name): no frames") }
    var lengths: [Int: Int] = [:]  // ticks → how many frames last that long
    var held = 0
    for i in 0..<runs {
      let at = stts.body.lowerBound + 8 + i * 8
      let frames = Int(read(moov, at: at, bytes: 4)), ticks = Int(read(moov, at: at + 4, bytes: 4))
      let (newHeld, heldOverflow) = held.addingReportingOverflow(frames)
      let (newLen, lenOverflow) = lengths[ticks, default: 0].addingReportingOverflow(frames)
      guard !heldOverflow, !lenOverflow else { throw Failure(description: "\(name): frame count overflow") }
      lengths[ticks] = newLen
      held = newHeld
    }
    layout.frameTicks = lengths.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? 0
    guard layout.frameTicks > 0, layout.mediaScale > 0, movieScale > 0 else { throw Failure(description: "\(name): bad frame timing") }
    if let shown {
      // What's played, in the track's ticks, is so many frames (to the nearest: scales rarely divide evenly).
      let ticks = Double(shown) * Double(layout.mediaScale) / Double(movieScale)
      let estimated = (ticks / Double(layout.frameTicks)).rounded()
      guard estimated.isFinite, estimated >= 0 else { throw Failure(description: "\(name): bad frame timing") }
      layout.frames = estimated >= Double(held) ? held : Int(estimated)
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
    while at <= fileSize - 8 {
      let got = pread(fd, &head, 16, off_t(at))
      guard got >= 8 else { return nil }
      var rawSize = read(head, at: 0, bytes: 4)
      var minSize: UInt64 = 8
      if rawSize == 1 {
        guard got == 16 else { return nil }
        rawSize = read(head, at: 8, bytes: 8)
        minSize = 16
      } else if rawSize == 0 {
        rawSize = UInt64(fileSize - at)
      }
      guard rawSize >= minSize, rawSize <= UInt64(fileSize - at) else { return nil }
      let size = Int(rawSize)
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
