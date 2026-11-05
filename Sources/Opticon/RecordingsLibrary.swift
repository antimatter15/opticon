import AVFoundation
import AppKit
import Foundation

struct Segment: Identifiable, Hashable {
  let url: URL
  let start: Date
  let end: Date
  let frameTimes: [TimeInterval]
  let byteSize: Int64

  var id: URL { url }
  var framesURL: URL { url.deletingPathExtension().appendingPathExtension(SegmentFormat.framesExtension) }
  var day: Date { Calendar.current.startOfDay(for: start) }

  static func == (a: Segment, b: Segment) -> Bool { a.url == b.url && a.frameTimes.count == b.frameTimes.count }
  func hash(into h: inout Hasher) { h.combine(url) }
}

/// A single captured frame, addressed by segment + index inside the video.
struct FrameRef {
  let time: TimeInterval
  let segment: Int
  let index: Int
}

enum RecordingsLibrary {
  /// All segments under `folder`, oldest first. Segments with no frames are skipped.
  static func loadSegments(in folder: URL, excluding active: URL? = nil) -> [Segment] {
    let fm = FileManager.default
    guard let days = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
    var result: [Segment] = []
    for day in days where SegmentFormat.dayFormatter.date(from: day.lastPathComponent) != nil {
      guard let files = try? fm.contentsOfDirectory(
        at: day, includingPropertiesForKeys: [.fileSizeKey]) else { continue }
      for file in files where file.pathExtension == SegmentFormat.videoExtension {
        if let active, file.standardizedFileURL == active.standardizedFileURL { continue }
        let framesURL = file.deletingPathExtension().appendingPathExtension(SegmentFormat.framesExtension)
        guard let text = try? String(contentsOf: framesURL, encoding: .utf8) else { continue }
        let times = text.split(separator: "\n").compactMap { TimeInterval($0) }
        guard let first = times.first, let last = times.last else { continue }
        let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) ?? 0)
        result.append(Segment(
          url: file, start: Date(timeIntervalSince1970: first),
          end: Date(timeIntervalSince1970: last), frameTimes: times, byteSize: size))
      }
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

  /// Deletes recordings older than `days`. Never touches the segment currently being written.
  /// Returns the names of the day folders removed.
  @discardableResult
  static func applyRetention(folder: URL, days: Int, active: URL?) -> [String] {
    guard days > 0 else { return [] }
    let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
    let fm = FileManager.default
    guard let dayDirs = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
    var removed: [String] = []
    for dir in dayDirs {
      guard let date = SegmentFormat.dayFormatter.date(from: dir.lastPathComponent) else { continue }
      // A day folder is expired once its whole day is older than the cutoff.
      guard let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: date), endOfDay < cutoff else { continue }
      if let active, active.path.hasPrefix(dir.path) { continue }
      if (try? fm.removeItem(at: dir)) != nil { removed.append(dir.lastPathComponent) }
    }
    return removed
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

  func image(segment: Segment, index: Int, exact: Bool = true) async -> CGImage? {
    await image(url: segment.url, index: index)
  }

  func image(url: URL, index: Int, exact: Bool = true) async -> CGImage? {
    let gen = generator(for: url, exact: exact)
    let time = CMTime(value: CMTimeValue(index), timescale: SegmentFormat.playbackFPS)
    return try? await gen.image(at: time).image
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

  /// A small poster frame for list rows.
  static func thumbnail(for url: URL, maxWidth: CGFloat = 320) async -> NSImage? {
    let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    g.maximumSize = CGSize(width: maxWidth, height: maxWidth)
    g.appliesPreferredTrackTransform = true
    guard let cg = try? await g.image(at: .zero).image else { return nil }
    return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
  }
}
