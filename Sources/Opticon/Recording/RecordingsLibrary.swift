import AVFoundation
import AppKit
import Foundation

struct Segment {
  let url: URL
  let start: Date
  let end: Date
  let frameTimes: [TimeInterval]
}

/// A single captured frame, addressed by segment + index inside the video.
struct FrameRef {
  let time: TimeInterval
  let segment: Int
  let index: Int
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

  static func frames(for segments: [Segment]) -> [FrameRef] {
    var out: [FrameRef] = []
    out.reserveCapacity(segments.reduce(0) { $0 + $1.frameTimes.count })
    for (si, seg) in segments.enumerated() {
      for (fi, t) in seg.frameTimes.enumerated() {
        out.append(FrameRef(time: t, segment: si, index: fi))
      }
    }
    // Segments can overlap by a hair if the clock moves; keep it monotonic for binary search.
    out.sort { $0.time < $1.time }
    return out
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
  static func removeAllVideos(in folder: URL, except active: [URL] = []) {
    let keep = Set(active.map(\.standardizedFileURL))
    let fm = FileManager.default
    for day in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    where SegmentFormat.dayFormatter.date(from: day.lastPathComponent) != nil {
      for f in (try? fm.contentsOfDirectory(at: day, includingPropertiesForKeys: nil)) ?? []
      where !keep.contains(f.standardizedFileURL) {
        try? fm.removeItem(at: f)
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

  /// Forgets cached generators: their files may have been replaced by an edit.
  func reset() {
    generators.removeAll()
    order.removeAll()
  }

  func image(segment: Segment, index: Int, exact: Bool = true) async -> CGImage? {
    await image(url: segment.url, index: index, exact: exact)
  }

  /// The frame at `index`; not `exact`: the nearest within a frame either side (a fallback).
  func image(url: URL, index: Int, exact: Bool = true) async -> CGImage? {
    let gen = generator(for: url, exact: exact)
    let slack = exact ? CMTime.zero : CMTime(value: 1, timescale: SegmentFormat.playbackFPS)
    gen.requestedTimeToleranceBefore = slack
    gen.requestedTimeToleranceAfter = slack
    let time = CMTime(value: CMTimeValue(index), timescale: SegmentFormat.playbackFPS)
    return try? await gen.image(at: time).image
  }

  /// Drops the cached reader of one file (it may have been replaced since it was opened).
  func forget(_ url: URL) {
    generators[url] = nil
    order.removeAll { $0 == url }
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
