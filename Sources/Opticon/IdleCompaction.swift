import AVFoundation
import CoreVideo
import Foundation

/// Finds long stretches where the screen didn't really change (nobody at the computer, a
/// static page) and compacts them: only the first and last frame are kept, and the time in
/// between is recorded as inactive.
enum IdleCompactor {
  struct Config {
    /// Shortest stretch worth compacting.
    var minDuration: TimeInterval = 120
    /// A block counts as changed when its average brightness moved by more than this (0-255).
    var blockThreshold: Int = 10
    /// Frames are "the same screen" when at most this fraction of blocks changed
    /// (the cursor, a clock or a blinking caret stay under it).
    var maxChangedFraction: Double = 0.01
    /// A capture gap longer than this ends a stretch (the computer wasn't being recorded).
    var maxGap: TimeInterval = 30
  }

  /// Low-resolution brightness signature: the mean luma of each 8×8 block of a ~256 px-wide frame.
  struct Signature {
    let blocks: [UInt8]
  }

  static let signatureWidth = 256

  /// Decodes a segment at low resolution and returns a signature per frame.
  static func signatures(of url: URL) -> [Signature]? {
    let asset = AVURLAsset(url: url)
    guard let track = asset.tracks(withMediaType: .video).first,
      let reader = try? AVAssetReader(asset: asset)
    else { return nil }
    let size = track.naturalSize
    let w = signatureWidth
    let h = max(8, Int((CGFloat(w) * size.height / max(1, size.width)).rounded()) & ~7)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: w,
      kCVPixelBufferHeightKey as String: h,
    ])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    guard reader.startReading() else { return nil }
    var out: [Signature] = []
    while let sample = output.copyNextSampleBuffer() {
      guard let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
      out.append(signature(pb))
    }
    return reader.status == .failed ? nil : out
  }

  private static func signature(_ pb: CVPixelBuffer) -> Signature {
    CVPixelBufferLockBaseAddress(pb, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), bpr = CVPixelBufferGetBytesPerRow(pb)
    guard let base = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) else { return Signature(blocks: []) }
    let bw = w / 8, bh = h / 8
    var blocks = [UInt8](repeating: 0, count: bw * bh)
    for by in 0..<bh {
      for bx in 0..<bw {
        var sum = 0
        for y in (by * 8)..<(by * 8 + 8) {
          let row = base + y * bpr + bx * 8 * 4
          for x in 0..<8 {
            let p = row + x * 4  // BGRA
            sum += (Int(p[2]) * 77 + Int(p[1]) * 150 + Int(p[0]) * 29) >> 8
          }
        }
        blocks[by * bw + bx] = UInt8(sum / 64)
      }
    }
    return Signature(blocks: blocks)
  }

  /// Fraction of blocks that changed noticeably between two signatures.
  static func changedFraction(_ a: Signature, _ b: Signature, threshold: Int) -> Double {
    guard a.blocks.count == b.blocks.count, !a.blocks.isEmpty else { return 1 }
    var n = 0
    for i in a.blocks.indices where abs(Int(a.blocks[i]) - Int(b.blocks[i])) > threshold { n += 1 }
    return Double(n) / Double(a.blocks.count)
  }

  /// Index ranges (first...last) of stretches where every frame matches the stretch's first frame.
  static func staticRuns(_ sigs: [Signature], times: [TimeInterval], config: Config = Config()) -> [ClosedRange<Int>] {
    let n = min(sigs.count, times.count)
    guard n > 2 else { return [] }
    var runs: [ClosedRange<Int>] = []
    var start = 0
    func close(_ end: Int) {
      if end - start >= 2, times[end] - times[start] >= config.minDuration { runs.append(start...end) }
    }
    for j in 1..<n {
      let same = times[j] - times[j - 1] <= config.maxGap
        && changedFraction(sigs[start], sigs[j], threshold: config.blockThreshold) <= config.maxChangedFraction
      if !same {
        close(j - 1)
        start = j
      }
    }
    close(n - 1)
    return runs
  }

  /// Checks one finished segment and compacts its inactive stretches. Returns frames removed.
  @discardableResult
  static func compact(segmentPath: String, folder: URL, db: TextDatabase, config: Config = Config()) throws -> Int {
    let url = folder.appendingPathComponent(segmentPath)
    let framesURL = url.deletingPathExtension().appendingPathExtension(SegmentFormat.framesExtension)
    guard let text = try? String(contentsOf: framesURL, encoding: .utf8) else {
      db.markCompacted(segmentPath: segmentPath)
      return 0
    }
    let times = text.split(separator: "\n").compactMap { TimeInterval($0) }
    guard let sigs = signatures(of: url) else {
      db.markCompacted(segmentPath: segmentPath)
      return 0
    }
    let runs = staticRuns(sigs, times: times, config: config)
    guard !runs.isEmpty else {
      db.markCompacted(segmentPath: segmentPath)
      return 0
    }
    var drop = Set<Int>()
    for r in runs { drop.formUnion((r.lowerBound + 1)..<r.upperBound) }
    let keep = Set(times.indices).subtracting(drop)

    // Rewrite the video with only the kept frames, then swap it in.
    let fm = FileManager.default
    let tmp = url.deletingPathExtension().appendingPathExtension("compact.mp4")
    let tmpFrames = tmp.deletingPathExtension().appendingPathExtension(SegmentFormat.framesExtension)
    defer { try? fm.removeItem(at: tmp); try? fm.removeItem(at: tmpFrames) }
    try RecordingEditor.reencode(source: url, keep: keep, times: times, to: tmp)
    _ = try fm.replaceItemAt(url, withItemAt: tmp)
    _ = try fm.replaceItemAt(framesURL, withItemAt: tmpFrames)
    db.collapseIdle(segmentPath: segmentPath, stretches: runs.map { (times[$0.lowerBound], times[$0.upperBound]) })
    return drop.count
  }
}
