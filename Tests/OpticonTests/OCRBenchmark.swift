import AVFoundation
import XCTest
@testable import Opticon

/// Times OCR on real recordings. Opt in: OPTICON_BENCH=1 swift test --filter OCRBenchmark
final class OCRBenchmark: XCTestCase {
  func testBenchmark() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_BENCH"] == "1" else { throw XCTSkip("set OPTICON_BENCH=1") }
    let folder = URL(fileURLWithPath: NSHomeDirectory() + "/Movies/Opticon")
    let segs = RecordingsLibrary.loadSegments(in: folder, db: TextDatabase(folder: folder))
    // A few segments spread across the recordings.
    let picks = [segs[segs.count / 4], segs[segs.count / 2], segs[segs.count - 3]]
    for seg in picks {
      let g = AVAssetImageGenerator(asset: AVURLAsset(url: seg.url))
      g.requestedTimeToleranceBefore = .zero
      g.requestedTimeToleranceAfter = .zero
      let n = min(40, seg.frameTimes.count)
      var images: [CGImage] = []
      for i in 0..<n {
        let sem = DispatchSemaphore(value: 0)
        g.generateCGImageAsynchronously(for: CMTime(value: CMTimeValue(i), timescale: 15)) { im, _, _ in
          if let im { images.append(im) }
          sem.signal()
        }
        sem.wait()
      }
      let engine = TileOCREngine()
      var times: [(String, Double)] = []
      for img in images {
        let before = engine.stats
        let t0 = CFAbsoluteTimeGetCurrent()
        _ = try engine.recognize(img, context: "bench")
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        let kind = engine.stats.full > before.full ? "full" : engine.stats.regional > before.regional ? "regional" : "skipped"
        times.append((kind, ms))
      }
      // Full-frame cost without the tile cache, for comparison.
      var plain: [Double] = []
      for img in images.prefix(8) {
        let e = TileOCREngine()
        let t0 = CFAbsoluteTimeGetCurrent()
        _ = try e.recognize(img, context: nil)
        plain.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
      }
      var fastMs: [Double] = []
      for img in images.prefix(8) {
        let e = TileOCREngine()
        let t0 = CFAbsoluteTimeGetCurrent()
        _ = try e.recognize(img, context: nil, level: .fast)
        fastMs.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
      }
      print(String(format: "  full frame: accurate %.0f ms vs fast %.0f ms", plain.reduce(0, +) / Double(plain.count), fastMs.reduce(0, +) / Double(fastMs.count)))
      let gap = (seg.frameTimes.last! - seg.frameTimes.first!) / Double(max(1, seg.frameTimes.count - 1))
      print("SEG \(seg.url.lastPathComponent) \(images[0].width)x\(images[0].height), ~\(Int(gap.rounded()))s between frames")
      for kind in ["full", "regional", "skipped"] {
        let ms = times.filter { $0.0 == kind }.map(\.1)
        if ms.isEmpty { continue }
        print(String(format: "  %-8@ %3d frames  avg %6.0f ms  max %6.0f ms", kind as NSString, ms.count, ms.reduce(0, +) / Double(ms.count), ms.max()!))
      }
      let all = times.map(\.1)
      print(String(format: "  overall avg %.0f ms/frame (%.1f frames/s); plain full-frame avg %.0f ms",
                   all.reduce(0, +) / Double(all.count), 1000 / (all.reduce(0, +) / Double(all.count)), plain.reduce(0, +) / Double(plain.count)))
    }
  }
}
