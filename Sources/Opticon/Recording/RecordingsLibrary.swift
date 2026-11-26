import AVFoundation
import AppKit
import Foundation

struct Segment {
  let url: URL
  let start: Date
  let end: Date
  let frameTimes: [TimeInterval]
  /// The frame number (in the video) of the first of `frameTimes`: 0, unless frames at its start were removed.
  var firstIndex: Int = 0
}

/// A single captured frame, addressed by segment + index inside the video. (Kept small: there's one
/// per frame ever recorded.)
struct FrameRef {
  let time: TimeInterval
  private let segment32: Int32
  private let index32: Int32
  var segment: Int { Int(segment32) }
  var index: Int { Int(index32) }

  init(time: TimeInterval, segment: Int, index: Int) {
    self.time = time
    segment32 = Int32(segment)
    index32 = Int32(index)
  }
}

/// Recordings as Playback holds them (a window of them, `RecordingsLibrary.window`): segments and their frames, oldest first.
struct RecordingsList: Sendable {
  var segments: [Segment] = []
  var frames: [FrameRef] = []
  /// Each segment's file size.
  var sizes: [Int64] = []
}

enum RecordingsLibrary {
  /// All recorded segments under `folder`, oldest first: the frames in the index whose video file
  /// is on disk. Segments with no frames are skipped.
  static func loadSegments(in folder: URL, db: TextDatabase?) -> [Segment] {
    guard let db else { return [] }
    var result: [Segment] = []
    for (path, times) in db.segmentFrameTimes() {
      guard let first = times.first, let last = times.last else { continue }
      let file = folder.appendingPathComponent(path)
      guard FileManager.default.fileExists(atPath: file.path) else { continue }  // file gone
      result.append(Segment(url: file, start: Date(timeIntervalSince1970: first), end: Date(timeIntervalSince1970: last),
                            frameTimes: times))
    }
    return result.sorted { $0.start < $1.start }
  }

  /// Same result as loadSegments(...).suffix(limit), reading frame times only for recent files.
  /// Page past missing videos instead of letting them displace candidates that can be repaired.
  static func loadRecentSegments(in folder: URL, db: TextDatabase, limit: Int) -> [Segment] {
    guard limit > 0 else { return [] }
    var result: [Segment] = [], seen: Set<String> = []
    let pageSize = max(32, limit)
    var offset = 0
    while result.count < limit {
      let paths = db.recentSegmentPaths(limit: pageSize, offset: offset)
      if paths.isEmpty { break }
      offset += paths.count
      for path in paths where seen.insert(path).inserted {
        let file = folder.appendingPathComponent(path)
        guard FileManager.default.fileExists(atPath: file.path) else { continue }
        let times = db.frameTimes(segmentPath: path)
        guard let first = times.first, let last = times.last else { continue }
        result.append(Segment(url: file, start: Date(timeIntervalSince1970: first),
                              end: Date(timeIntervalSince1970: last), frameTimes: times))
        if result.count == limit { break }
      }
      if paths.count < pageSize { break }
    }
    return result.reversed()
  }

  static func frames(for segments: [Segment]) -> [FrameRef] {
    var out: [FrameRef] = []
    out.reserveCapacity(segments.reduce(0) { $0 + $1.frameTimes.count })
    for (si, seg) in segments.enumerated() {
      for (fi, t) in seg.frameTimes.enumerated() {
        out.append(FrameRef(time: t, segment: si, index: seg.firstIndex + fi))
      }
    }
    // Segments can overlap by a hair if the clock moves; keep it monotonic for binary search.
    sortByTime(&out)
    return out
  }

  /// Sorts frames by time; they nearly always are already, which is quick to see.
  private static func sortByTime(_ frames: inout [FrameRef]) {
    var sorted = true
    for i in frames.indices.dropFirst() where frames[i].time < frames[i - 1].time {
      sorted = false
      break
    }
    if !sorted { frames.sort { $0.time < $1.time } }
  }

  // MARK: The window Playback holds

  /// The recordings with a frame from `lo` to `hi`, whole (every frame of each, so frame numbers and times are as
  /// they are in the files), as Playback holds them: only the stretch it's showing, not every frame there is.
  /// Recordings whose file is gone are left out.
  static func window(in folder: URL, db: TextDatabase, from lo: TimeInterval, to hi: TimeInterval) -> RecordingsList {
    let rows = db.framesAround(from: lo, to: hi)
    // Which files are there and their sizes, each folder read once.
    var sizes: [String: Int64] = [:]
    for dir in Set(rows.map { ($0.path as NSString).deletingLastPathComponent }) {
      let url = dir.isEmpty ? folder : folder.appendingPathComponent(dir, isDirectory: true)
      for f in (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey])) ?? [] {
        sizes[dir.isEmpty ? f.lastPathComponent : dir + "/" + f.lastPathComponent] =
          Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
      }
    }
    var found: [(segment: Segment, size: Int64)] = []
    for row in rows {
      guard let first = row.times.first, let last = row.times.last, let size = sizes[row.path] else { continue }
      found.append((Segment(url: folder.appendingPathComponent(row.path), start: Date(timeIntervalSince1970: first),
                            end: Date(timeIntervalSince1970: last), frameTimes: row.times, firstIndex: row.firstIndex), size))
    }
    found.sort { $0.segment.start < $1.segment.start }
    var list = RecordingsList()
    list.segments = found.map(\.segment)
    list.sizes = found.map(\.size)
    list.frames = frames(for: list.segments)
    return list
  }

  /// Deletes recordings older than `days`. Never touches the segments currently being written.
  /// Returns the names of the day folders removed.
  @discardableResult
  static func applyRetention(folder: URL, days: Int, active: [URL] = []) -> [String] {
    guard days > 0 else { return [] }
    let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
    let fm = FileManager.default
    guard let dayDirs = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
    var removed: [String] = []
    for dir in dayDirs {
      guard let date = SegmentFormat.dayFormatter.date(from: dir.lastPathComponent) else { continue }
      // A day folder is expired once its whole day is older than the cutoff.
      guard let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: date), endOfDay < cutoff else { continue }
      if active.contains(where: { $0.path.hasPrefix(dir.path) }) { continue }
      if (try? fm.removeItem(at: dir)) != nil { removed.append(dir.lastPathComponent) }
    }
    return removed
  }

  /// Deletes every video in the day folders (and folders left empty), except the one being written.
  static func removeAllVideos(in folder: URL, except active: [URL] = []) throws {
    let keep = Set(active.map(\.standardizedFileURL))
    let fm = FileManager.default
    guard fm.fileExists(atPath: folder.path) else { return }
    for day in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    where SegmentFormat.dayFormatter.date(from: day.lastPathComponent) != nil {
      for f in try fm.contentsOfDirectory(at: day, includingPropertiesForKeys: nil)
      where f.pathExtension == "mp4" && !keep.contains(f.standardizedFileURL) {
        try fm.removeItem(at: f)
      }
      if (try? fm.contentsOfDirectory(atPath: day.path))?.isEmpty == true { try? fm.removeItem(at: day) }
    }
  }

  static func totalSize(of folder: URL) -> Int64 {
    guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
    var total: Int64 = 0
    for case let url as URL in e {
      total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
    return total
  }
}

/// Decodes individual frames out of segment files, caching one generator per segment.
@MainActor
final class FrameDecoder {
  private var generators: [URL: AVAssetImageGenerator] = [:]
  private var order: [URL] = []
  /// Frames decoded lately. Getting one frame means decoding from the keyframe before it (up to a
  /// couple of seconds of video), so going back over the same stretch, or back and forth between two
  /// moments, shouldn't pay for each frame again. Bounded by size; let go under memory pressure.
  /// Only kept by the decoder that asks for it (Playback's own: thumbnails and bookmarks keep their
  /// smaller pictures themselves).
  private let recent: NSCache<NSString, CGImage> = {
    let c = NSCache<NSString, CGImage>()
    c.totalCostLimit = 64 << 20
    c.countLimit = 8
    return c
  }()
  private let keepsFrames: Bool

  init(keepsFrames: Bool = false) { self.keepsFrames = keepsFrames }

  private static func key(_ url: URL, _ index: Int) -> NSString { "\(url.path)#\(index)" as NSString }

  /// Forgets cached generators: their files may have been replaced by an edit.
  func reset() {
    generators.removeAll()
    order.removeAll()
    recent.removeAllObjects()
  }

  func image(segment: Segment, index: Int, exact: Bool = true) async -> CGImage? {
    await image(url: segment.url, index: index, exact: exact)
  }

  /// The frame at `index`; not `exact`: the nearest within a frame either side (a fallback).
  func image(url: URL, index: Int, exact: Bool = true) async -> CGImage? {
    let key = Self.key(url, index)
    if exact, keepsFrames, let kept = recent.object(forKey: key) { return kept }
    let gen = generator(for: url, exact: exact)
    let slack = exact ? CMTime.zero : CMTime(value: 1, timescale: SegmentFormat.playbackFPS)
    gen.requestedTimeToleranceBefore = slack
    gen.requestedTimeToleranceAfter = slack
    let time = CMTime(value: CMTimeValue(index), timescale: SegmentFormat.playbackFPS)
    let generation = forgotten
    guard let found = try? await gen.image(at: time) else { return nil }
    // (Asked exactly, a file still being written can answer with its last frame written so far, another moment's:
    // that's no answer.)
    if exact, found.actualTime.isNumeric,
       abs(found.actualTime.seconds - time.seconds) > 0.5 / Double(SegmentFormat.playbackFPS) { return nil }
    let image = found.image
    // (Not one read from a file that was replaced meanwhile.)
    if exact, keepsFrames, generation == forgotten {
      let cost = image.bytesPerRow * image.height
      // A fixed 64 MB holds only one 5K frame, so even alternating two neighbors decoded both
      // again. Allow a few full-resolution frames, bounded in bytes and count; copies stay sharp.
      recent.totalCostLimit = max(recent.totalCostLimit, min(192 << 20, cost * 3))
      recent.setObject(image, forKey: key, cost: cost)
    }
    return image
  }

  /// Counts the times files were forgotten: a frame being decoded across one isn't kept.
  private var forgotten = 0

  /// Drops the cached reader of one file (it may have been replaced since it was opened).
  func forget(_ url: URL) {
    generators[url] = nil
    order.removeAll { $0 == url }
    // Its frames too (the cache is by name; all of it goes, which is rare and cheap to refill).
    recent.removeAllObjects()
    forgotten += 1
  }

  private func generator(for url: URL, exact: Bool) -> AVAssetImageGenerator {
    if let g = generators[url] { return g }
    let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    g.requestedTimeToleranceBefore = .zero
    g.requestedTimeToleranceAfter = .zero
    g.appliesPreferredTrackTransform = true
    generators[url] = g
    order.append(url)
    if order.count > 6 {
      let evict = order.removeFirst()
      generators[evict] = nil
    }
    return g
  }
}
