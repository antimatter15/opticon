import AVFoundation
import AppKit
import Foundation

struct Segment {
  let url: URL
  let start: Date
  let end: Date
  let frameTimes: [TimeInterval]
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

/// The recordings as Playback lists them: every segment and frame, oldest first.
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
        out.append(FrameRef(time: t, segment: si, index: fi))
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

  // MARK: The list Playback opens with

  /// The list as last made, kept between opens of Playback: reading every frame's time out of the
  /// index takes longer the more has been recorded, and all but the newest are the same as last time.
  private final class Cache: @unchecked Sendable {
    let lock = NSLock()
    var entry: Entry?
    var lastUsed = Date.distantPast
  }

  private struct Entry {
    weak var db: TextDatabase?
    var folder: URL
    var version: Int
    /// The newest frame row in the list: frames added since have higher ids.
    var maxFrameID: Int64
    /// Where each segment (by its id in the index) is in `list.segments`.
    var segmentIndex: [Int64: Int]
    /// Segments in the index whose file is gone: left out, and their new frames too.
    var missing: Set<Int64>
    var list: RecordingsList
  }

  private static let cache = Cache()
  /// The kept list is let go this long after it was last used (it's tens of MB for months of recordings).
  static let listKeptFor: TimeInterval = 30 * 60

  /// Every segment and frame under `folder`, oldest first (segments whose video file is gone, or with
  /// no frames, are left out). After the first time, only the frames recorded since are read; anything
  /// that removes frames (deleting, collapsing idle stretches) makes the next call start over.
  static func list(in folder: URL, db: TextDatabase?) -> RecordingsList {
    guard let db else { return RecordingsList() }
    let version = db.structureVersion
    let kept = cache.lock.withLock { () -> Entry? in
      guard let e = cache.entry, e.db === db, e.folder == folder, e.version == version else { return nil }
      return e
    }
    var entry = kept.flatMap { extend($0, db: db) } ?? full(folder: folder, db: db, version: version)
    entry.version = version
    cache.lock.withLock {
      // Frames were removed while this was being read: it may be from before or after. Use it this once.
      cache.entry = db.structureVersion == version ? entry : nil
      cache.lastUsed = Date()
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + listKeptFor + 1) {
      cache.lock.withLock {
        if Date().timeIntervalSince(cache.lastUsed) > listKeptFor { cache.entry = nil }
      }
    }
    return entry.list
  }

  /// Forgets the kept list (tests; the next call reads everything).
  static func forgetList() { cache.lock.withLock { cache.entry = nil } }

  private static func fileSize(_ url: URL) -> Int64 {
    Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
  }

  private static func full(folder: URL, db: TextDatabase, version: Int) -> Entry {
    let (rows, maxID) = db.segmentFrames(afterID: 0)
    var entry = Entry(db: db, folder: folder, version: version, maxFrameID: maxID ?? 0, segmentIndex: [:], missing: [],
                      list: RecordingsList())
    var found: [(id: Int64, segment: Segment)] = []
    for row in rows {
      guard let first = row.times.first, let last = row.times.last else { continue }
      let file = folder.appendingPathComponent(row.path)
      guard FileManager.default.fileExists(atPath: file.path) else {  // file gone
        entry.missing.insert(row.id)
        continue
      }
      found.append((row.id, Segment(url: file, start: Date(timeIntervalSince1970: first),
                                    end: Date(timeIntervalSince1970: last), frameTimes: row.times)))
    }
    found.sort { $0.segment.start < $1.segment.start }
    entry.list.segments = found.map(\.segment)
    for (i, f) in found.enumerated() { entry.segmentIndex[f.id] = i }
    entry.list.frames = frames(for: entry.list.segments)
    entry.list.sizes = entry.list.segments.map { fileSize($0.url) }
    return entry
  }

  /// The kept list with the frames recorded since added; nil if they don't simply follow on from it
  /// (then everything is read again).
  private static func extend(_ kept: Entry, db: TextDatabase) -> Entry? {
    let (rows, maxID) = db.segmentFrames(afterID: kept.maxFrameID)
    guard let maxID else { return kept }
    var entry = kept
    entry.maxFrameID = maxID
    var added: [FrameRef] = []
    for row in rows where !entry.missing.contains(row.id) {
      guard let last = row.times.last else { continue }
      if let i = entry.segmentIndex[row.id] {
        // More frames of a video that was still being written.
        let old = entry.list.segments[i]
        guard row.firstIndex == old.frameTimes.count else { return nil }
        entry.list.segments[i] = Segment(url: old.url, start: old.start, end: Date(timeIntervalSince1970: last),
                                         frameTimes: old.frameTimes + row.times)
        entry.list.sizes[i] = fileSize(old.url)
        for (k, t) in row.times.enumerated() { added.append(FrameRef(time: t, segment: i, index: row.firstIndex + k)) }
      } else {
        let file = entry.folder.appendingPathComponent(row.path)
        guard FileManager.default.fileExists(atPath: file.path) else {
          entry.missing.insert(row.id)
          continue
        }
        let start = Date(timeIntervalSince1970: row.times[0])
        // A new video starts after the ones already listed (they're kept in order of their starts).
        guard row.firstIndex == 0, entry.list.segments.last.map({ $0.start <= start }) ?? true else { return nil }
        let i = entry.list.segments.count
        entry.list.segments.append(Segment(url: file, start: start, end: Date(timeIntervalSince1970: last), frameTimes: row.times))
        entry.list.sizes.append(fileSize(file))
        entry.segmentIndex[row.id] = i
        for (k, t) in row.times.enumerated() { added.append(FrameRef(time: t, segment: i, index: k)) }
      }
    }
    entry.list.frames.append(contentsOf: added)
    sortByTime(&entry.list.frames)
    return entry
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
    guard let image = try? await gen.image(at: time).image else { return nil }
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
