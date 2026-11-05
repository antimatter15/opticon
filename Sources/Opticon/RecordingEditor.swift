import AVFoundation
import CoreGraphics
import Foundation
import VideoToolbox

/// Rewrites segment files: deleting time ranges and repairing crash-truncated segments.
enum RecordingEditor {
  enum EditError: Error, LocalizedError {
    case cannotRead(String)
    case cannotWrite(String)
    var errorDescription: String? {
      switch self {
      case .cannotRead(let s): return "Couldn't read \(s)"
      case .cannotWrite(let s): return "Couldn't write \(s)"
      }
    }
  }

  // MARK: - Deleting ranges

  struct DeleteResult {
    var segmentsDeleted = 0
    var segmentsTrimmed = 0
    var framesDeleted = 0
  }

  /// Removes every frame captured in `range` from disk and from the text index.
  /// Segments entirely inside the range are deleted; others are re-encoded without those frames.
  static func deleteRange(_ range: ClosedRange<Date>, folder: URL, db: TextDatabase?) throws -> DeleteResult {
    var result = DeleteResult()
    let lo = range.lowerBound.timeIntervalSince1970, hi = range.upperBound.timeIntervalSince1970
    let fm = FileManager.default
    for seg in RecordingsLibrary.loadSegments(in: folder) {
      guard seg.end.timeIntervalSince1970 >= lo, seg.start.timeIntervalSince1970 <= hi else { continue }
      let keep = seg.frameTimes.indices.filter { seg.frameTimes[$0] < lo || seg.frameTimes[$0] > hi }
      let removed = seg.frameTimes.count - keep.count
      guard removed > 0 else { continue }
      let rel = relativePath(seg.url, in: folder)

      if keep.isEmpty {
        try? fm.removeItem(at: seg.url)
        try? fm.removeItem(at: seg.framesURL)
        db?.deleteSegments(pathPrefix: rel)
        result.segmentsDeleted += 1
      } else {
        let tmp = seg.url.deletingPathExtension().appendingPathExtension("rewrite.mp4")
        let tmpFrames = tmp.deletingPathExtension().appendingPathExtension(SegmentFormat.framesExtension)
        defer { try? fm.removeItem(at: tmp); try? fm.removeItem(at: tmpFrames) }
        try reencode(source: seg.url, keep: Set(keep), times: seg.frameTimes, to: tmp)
        _ = try fm.replaceItemAt(seg.url, withItemAt: tmp)
        _ = try fm.replaceItemAt(seg.framesURL, withItemAt: tmpFrames)
        db?.deleteFrames(segmentPath: rel, from: lo, to: hi)
        result.segmentsTrimmed += 1
      }
      result.framesDeleted += removed
    }
    // Remove now-empty day folders.
    if let days = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
      for d in days where SegmentFormat.dayFormatter.date(from: d.lastPathComponent) != nil {
        if (try? fm.contentsOfDirectory(atPath: d.path))?.filter({ !$0.hasPrefix(".") }).isEmpty == true {
          try? fm.removeItem(at: d)
        }
      }
    }
    return result
  }

  /// Decodes `source` and writes the frames in `keep` (by index) to a new segment at `dest`.
  /// `times[i]` is the capture time of source frame i.
  static func reencode(source: URL, keep: Set<Int>, times: [TimeInterval], to dest: URL) throws {
    let asset = AVURLAsset(url: source)
    guard let track = asset.tracks(withMediaType: .video).first,
      let reader = try? AVAssetReader(asset: asset)
    else { throw EditError.cannotRead(source.lastPathComponent) }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ])
    reader.add(output)
    guard reader.startReading() else { throw EditError.cannotRead(source.lastPathComponent) }

    var writer: SegmentWriter?
    var index = 0
    while let sample = output.copyNextSampleBuffer() {
      defer { index += 1 }
      guard keep.contains(index), index < times.count, let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
      if writer == nil {
        writer = SegmentWriter(url: dest, width: CVPixelBufferGetWidth(pb) & ~1, height: CVPixelBufferGetHeight(pb) & ~1)
        if writer == nil { throw EditError.cannotWrite(dest.lastPathComponent) }
      }
      try appendBlocking(writer!, pb, Date(timeIntervalSince1970: times[index]))
    }
    guard reader.status != .failed, let writer else { throw EditError.cannotRead(source.lastPathComponent) }
    writer.finish()
  }

  /// SegmentWriter is tuned for live capture; offline we wait for the encoder instead of dropping.
  private static func appendBlocking(_ w: SegmentWriter, _ pb: CVPixelBuffer, _ time: Date) throws {
    for _ in 0..<500 {
      if w.append(pixelBuffer: pb, capturedAt: time) { return }
      if w.hasFailed { break }
      Thread.sleep(forTimeInterval: 0.005)
    }
    throw EditError.cannotWrite(w.url.lastPathComponent)
  }

  /// After a crash, the last segment's .frames file can list frames that never made it into a
  /// video fragment. Trims the list to what decodes, or removes the segment if nothing does.
  /// Returns the number of frames dropped.
  @discardableResult
  static func repair(segment: Segment, folder: URL, db: TextDatabase?) -> Int {
    let asset = AVURLAsset(url: segment.url)
    var decodable = 0
    if let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) {
      let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
      out.alwaysCopiesSampleData = false
      reader.add(out)
      if reader.startReading() {
        while let s = out.copyNextSampleBuffer() { if CMSampleBufferGetNumSamples(s) > 0 { decodable += 1 } }
      }
    }
    let extra = segment.frameTimes.count - decodable
    guard extra > 0 else { return 0 }
    let rel = relativePath(segment.url, in: folder)
    if decodable == 0 {
      try? FileManager.default.removeItem(at: segment.url)
      try? FileManager.default.removeItem(at: segment.framesURL)
      db?.deleteSegments(pathPrefix: rel)
    } else {
      let kept = segment.frameTimes.prefix(decodable)
      try? kept.map { String(format: "%.3f\n", $0) }.joined().write(to: segment.framesURL, atomically: true, encoding: .utf8)
      if let last = kept.last { db?.deleteFrames(segmentPath: rel, from: last + 0.0005, to: .greatestFiniteMagnitude) }
    }
    NSLog("Opticon: repaired \(segment.url.lastPathComponent), dropped \(extra) undecodable frames")
    return extra
  }

  static func relativePath(_ url: URL, in folder: URL) -> String {
    let base = folder.standardizedFileURL.path + "/"
    let p = url.standardizedFileURL.path
    return p.hasPrefix(base) ? String(p.dropFirst(base.count)) : p
  }
}
