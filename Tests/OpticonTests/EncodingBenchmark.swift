import AVFoundation
import AppKit
import VideoToolbox
import XCTest
@testable import Opticon

/// Re-encodes a real segment with different encoder settings and reports size and random-seek
/// decode time. Opt in: OPTICON_ENCODE_BENCH=<path to an .mp4> swift test -c release --filter EncodingBenchmark
final class EncodingBenchmark: XCTestCase {
  private func cgImage(_ pb: CVPixelBuffer) -> CGImage {
    var out: CGImage?
    VTCreateCGImageFromCVPixelBuffer(pb, options: nil, imageOut: &out)
    return out!
  }

  func testEncoderSettings() async throws {
    guard let path = ProcessInfo.processInfo.environment["OPTICON_ENCODE_BENCH"] else { throw XCTSkip("set OPTICON_ENCODE_BENCH") }
    let source = URL(fileURLWithPath: path)
    // Decode every frame once.
    let asset = AVURLAsset(url: source)
    let tracks = try await asset.loadTracks(withMediaType: .video)
    let track = try XCTUnwrap(tracks.first)
    let reader = try AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(out)
    reader.startReading()
    var frames: [CVPixelBuffer] = []
    while let s = out.copyNextSampleBuffer() { if let pb = CMSampleBufferGetImageBuffer(s) { frames.append(pb) } }
    let w = CVPixelBufferGetWidth(frames[0]) & ~1, h = CVPixelBufferGetHeight(frames[0]) & ~1
    let srcSize = (try FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
    print("source: \(frames.count) frames \(w)x\(h), \(srcSize / 1024) KB")

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("enc-bench-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let variants: [(Double, Int)] = ProcessInfo.processInfo.environment["OPTICON_ENCODE_OCR"] == "1"
      ? [(0.6, 10), (0.6, 60), (0.5, 60)]
      : [(0.6, 10), (0.6, 30), (0.6, 60), (0.6, 150), (0.5, 60), (0.45, 60), (0.5, 150)]
    // OCR of a sample of source frames, to compare against.
    let sample = Array(stride(from: 5, to: frames.count, by: max(1, frames.count / 15)))
    var sourceLines: [Int: Set<String>] = [:]
    if ProcessInfo.processInfo.environment["OPTICON_ENCODE_OCR"] == "1" {
      for i in sample { sourceLines[i] = Set(try TileOCREngine().recognize(cgImage(frames[i]), context: nil).map(\.text)) }
    }
    for (q, kf) in variants {
      let url = dir.appendingPathComponent("q\(q)-kf\(kf).mp4")
      let writer = try XCTUnwrap(SegmentWriter(url: url, width: w, height: h, quality: q, keyframeInterval: kf))
      for pb in frames {
        var ok = false
        for _ in 0..<1000 where !ok {
          ok = writer.append(pixelBuffer: pb)
          if !ok { try await Task.sleep(nanoseconds: 2_000_000) }
        }
      }
      XCTAssertTrue(writer.finish())
      let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
      // Random exact seeks, like scrubbing in Playback (fresh generator each, so nothing is cached).
      var times: [Double] = []
      for i in stride(from: kf - 1, to: frames.count, by: max(1, frames.count / 12)) {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        let t0 = Date()
        _ = try await g.image(at: CMTime(value: CMTimeValue(i), timescale: SegmentFormat.playbackFPS))
        times.append(Date().timeIntervalSince(t0) * 1000)
      }
      times.sort()
      // How much of the source's text OCR still reads, word for word, after this encode.
      var agreement = ""
      if !sourceLines.isEmpty {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        var kept = 0, total = 0
        for i in sample {
          let img = try await g.image(at: CMTime(value: CMTimeValue(i), timescale: SegmentFormat.playbackFPS)).image
          let lines = Set(try TileOCREngine().recognize(img, context: nil).map(\.text))
          kept += sourceLines[i]!.intersection(lines).count
          total += sourceLines[i]!.count
          if i == sample[sample.count / 2], let dest = ProcessInfo.processInfo.environment["OPTICON_ENCODE_CROPS"] {
            let crop = img.cropping(to: CGRect(x: img.width / 4, y: img.height / 4, width: 700, height: 400))!
            let rep = NSBitmapImageRep(cgImage: crop)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dest + "/q\(q)-kf\(kf).png"))
          }
        }
        agreement = String(format: "  OCR lines identical to source: %.1f%%", 100 * Double(kept) / Double(max(1, total)))
      }
      print(String(format: "q=%.2f kf=%3d  %6d KB (%3.0f%%)  seek median %3.0f ms, worst %3.0f ms",
                   q, kf, size / 1024, 100 * Double(size) / Double(max(1, srcSize)), times[times.count / 2], times.last ?? 0) + agreement)
    }
  }
}
