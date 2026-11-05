import AVFoundation
import CoreImage
import Foundation

/// Exports a stretch of the recording as one video: the frames captured between two times, taken
/// from however many segment files they span, optionally cropped to a region of the screen. The
/// result plays like the recording does (a timelapse at `SegmentFormat.playbackFPS`, each frame one
/// capture), encoded as HEVC in an .mp4.
enum ClipExporter {
  enum ExportError: Error, LocalizedError {
    case noFrames, cannotExport(String)
    var errorDescription: String? {
      switch self {
      case .noFrames: return "There are no frames in that range."
      case .cannotExport(let s): return "Couldn't export the clip (\(s))."
      }
    }
  }

  /// Frames captured inside `range`.
  static func frameCount(_ frames: [FrameRef], in range: ClosedRange<TimeInterval>) -> Int {
    frames.reduce(0) { $0 + (range.contains($1.time) ? 1 : 0) }
  }

  /// `crop`: normalized region (top-left origin) of the screen to keep; nil for the whole frame.
  static func export(segments: [Segment], frames: [FrameRef], range: ClosedRange<TimeInterval>,
                     crop: CGRect?, to url: URL) async throws {
    // Frame-index runs per segment, in time order.
    var runs: [(segment: Int, first: Int, last: Int)] = []
    for f in frames where range.contains(f.time) {
      if let last = runs.last, last.segment == f.segment, f.index == last.last + 1 {
        runs[runs.count - 1].last = f.index
      } else {
        runs.append((f.segment, f.index, f.index))
      }
    }
    guard !runs.isEmpty else { throw ExportError.noFrames }

    let fps = SegmentFormat.playbackFPS
    let composition = AVMutableComposition()
    guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
      throw ExportError.cannotExport("no video track")
    }
    var cursor = CMTime.zero
    var naturalSize = CGSize.zero
    for run in runs {
      let asset = AVURLAsset(url: segments[run.segment].url)
      guard let source = try await asset.loadTracks(withMediaType: .video).first else { continue }
      if naturalSize == .zero { naturalSize = try await source.load(.naturalSize) }
      let start = CMTime(value: CMTimeValue(run.first), timescale: fps)
      let duration = CMTime(value: CMTimeValue(run.last - run.first + 1), timescale: fps)
      try track.insertTimeRange(CMTimeRange(start: start, duration: duration), of: source, at: cursor)
      cursor = cursor + duration
    }
    guard cursor > .zero, naturalSize.width > 0 else { throw ExportError.noFrames }

    try? FileManager.default.removeItem(at: url)
    guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHEVCHighestQuality) else {
      throw ExportError.cannotExport("no exporter")
    }
    session.outputURL = url
    session.outputFileType = .mp4
    if let crop, crop.width > 0, crop.height > 0 {
      // Even pixel sizes keep the encoder happy.
      let w = max(2, (crop.width * naturalSize.width / 2).rounded() * 2)
      let h = max(2, (crop.height * naturalSize.height / 2).rounded() * 2)
      let video = AVMutableVideoComposition(asset: composition) { request in
        let src = request.sourceImage
        let e = src.extent
        // Core Image's origin is bottom-left.
        let r = CGRect(x: e.minX + crop.minX * e.width, y: e.minY + (1 - crop.maxY) * e.height,
                       width: crop.width * e.width, height: crop.height * e.height)
        let out = src.cropped(to: r)
          .transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
          .transformed(by: CGAffineTransform(scaleX: w / max(1, r.width), y: h / max(1, r.height)))
        request.finish(with: out, context: nil)
      }
      video.renderSize = CGSize(width: w, height: h)
      video.frameDuration = CMTime(value: 1, timescale: fps)
      session.videoComposition = video
    }
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      session.exportAsynchronously { done.resume() }
    }
    if session.status != .completed {
      throw ExportError.cannotExport(session.error?.localizedDescription ?? "status \(session.status.rawValue)")
    }
  }

  /// "Opticon 2026-11-05 12.03–12.10", for file names.
  static func name(for range: ClosedRange<TimeInterval>) -> String {
    let d = DateFormatter()
    d.dateFormat = "yyyy-MM-dd HH.mm"
    let t = DateFormatter()
    t.dateFormat = "HH.mm"
    let a = Date(timeIntervalSince1970: range.lowerBound), b = Date(timeIntervalSince1970: range.upperBound)
    let sameDay = Calendar.current.isDate(a, inSameDayAs: b)
    return "Opticon \(d.string(from: a))–\(sameDay ? t.string(from: b) : d.string(from: b))"
  }
}
