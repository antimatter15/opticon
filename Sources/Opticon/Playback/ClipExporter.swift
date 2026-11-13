import AVFoundation
import CoreImage
import Foundation
import SwiftUI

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
    // (Frames are in time order: two binary searches, not a pass over every frame.)
    func firstIndex(_ pred: (TimeInterval) -> Bool) -> Int {
      var lo = 0, hi = frames.count
      while lo < hi {
        let mid = (lo + hi) / 2
        if pred(frames[mid].time) { hi = mid } else { lo = mid + 1 }
      }
      return lo
    }
    return max(0, firstIndex { $0 > range.upperBound } - firstIndex { $0 >= range.lowerBound })
  }

  /// `crop`: normalized region (top-left origin) of the screen to keep; nil for the whole frame.
  static func export(segments: [Segment], frames: [FrameRef], range: ClosedRange<TimeInterval>,
                     crop: CGRect?, to url: URL, progress: (@MainActor @Sendable (Double) -> Void)? = nil) async throws {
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
    // How far along, a few times a second; cancelling the task stops the export.
    let watch = Task { @MainActor in
      while !Task.isCancelled {
        progress?(Double(session.progress))
        try? await Task.sleep(nanoseconds: 250_000_000)
      }
    }
    defer { watch.cancel() }
    await withTaskCancellationHandler {
      await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        session.exportAsynchronously { done.resume() }
      }
    } onCancel: {
      session.cancelExport()
    }
    if session.status == .cancelled || Task.isCancelled { throw CancellationError() }
    if session.status != .completed {
      throw ExportError.cannotExport(session.error?.localizedDescription ?? "status \(session.status.rawValue)")
    }
  }

  // MARK: The history

  /// The history plays at about this many axis units a second (an event in ~1.5 s), at this many
  /// frames a second, at most this long.
  static let historyUnitsPerSecond = 1.5
  static let historyFPS: Int32 = 30
  static let historyMaxSeconds = 180.0

  static func historyFrameCount(_ range: ClosedRange<Double>, maxSeconds: Double = historyMaxSeconds) -> Int {
    let seconds = min(maxSeconds, (range.upperBound - range.lowerBound) / historyUnitsPerSecond)
    return max(1, Int(seconds * Double(historyFPS)))
  }

  /// The history's scene at one moment, drawn at `size` points and `scale` pixels per point (by its page, off
  /// screen: see PrologueWeb.swift).
  @MainActor
  static func historyImage(at position: Double, size: CGSize, scale: CGFloat) async -> CGImage? {
    await PrologueWebPage.image(at: position, size: size, scale: scale)
  }

  /// Draws the history from `range.lowerBound` to `range.upperBound` (at `size`, cropped to `crop`)
  /// frame by frame into an HEVC .mp4. `progress` gets 0…1 along the way.
  @MainActor
  static func exportHistory(_ range: ClosedRange<Double>, size: CGSize, crop: CGRect?, to url: URL,
                            maxSeconds: Double = historyMaxSeconds, frames: Int? = nil,
                            render: ((Double) async -> CGImage?)? = nil,
                            progress: @escaping (Double) -> Void) async throws {
    let n = frames ?? historyFrameCount(range, maxSeconds: maxSeconds)
    // (The page the frames are drawn on is only kept while the video is being made.)
    defer { if render == nil { PrologueWebPage.releaseOffscreen() } }
    // At most ~1920 wide (the scene is drawn, so it's sharp at any size).
    let scale = min(2, 1920 / max(1, size.width))
    var px = CGRect(origin: .zero, size: CGSize(width: size.width * scale, height: size.height * scale))
    if let crop, crop.width > 0, crop.height > 0 {
      px = CGRect(x: crop.minX * px.width, y: crop.minY * px.height, width: crop.width * px.width, height: crop.height * px.height).integral
    }
    let w = max(2, Int(px.width / 2) * 2), h = max(2, Int(px.height / 2) * 2)

    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: w, AVVideoHeightKey: h,
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w,
      kCVPixelBufferHeightKey as String: h,
    ])
    guard writer.canAdd(input) else { throw ExportError.cannotExport("no video input") }
    writer.add(input)
    guard writer.startWriting() else { throw ExportError.cannotExport(writer.error?.localizedDescription ?? "can't write") }
    writer.startSession(atSourceTime: .zero)

    for k in 0..<n {
      if Task.isCancelled {
        writer.cancelWriting()
        throw CancellationError()
      }
      let p = range.lowerBound + (range.upperBound - range.lowerBound) * Double(k) / Double(max(1, n - 1))
      // The scene alone, or whatever `render` draws for this moment (e.g. all of Playback).
      var drawn: CGImage?
      if let render {
        drawn = await render(p)
      } else {
        drawn = await historyImage(at: p, size: size, scale: scale)
      }
      guard let full = drawn else { continue }
      // (A renderer may draw at another scale: crop in its pixels.)
      let ratio = CGFloat(full.width) / (size.width * scale)
      let src = CGRect(x: px.minX * ratio, y: px.minY * ratio, width: px.width * ratio, height: px.height * ratio).integral
      guard let img = full.cropping(to: src) else { continue }
      // (A writer that has failed, the disk full, is never ready again: give up, don't wait for it.)
      while !input.isReadyForMoreMediaData {
        guard writer.status == .writing, !Task.isCancelled else {
          writer.cancelWriting()
          if Task.isCancelled { throw CancellationError() }
          throw ExportError.cannotExport(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")
        }
        try? await Task.sleep(nanoseconds: 2_000_000)
      }
      guard let pool = adaptor.pixelBufferPool else {
        writer.cancelWriting()
        throw ExportError.cannotExport("no buffers")
      }
      var buffer: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
      guard let buffer else { continue }
      CVPixelBufferLockBaseAddress(buffer, [])
      if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: w, height: h, bitsPerComponent: 8,
                             bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
      }
      CVPixelBufferUnlockBaseAddress(buffer, [])
      guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: historyFPS)) else {
        writer.cancelWriting()
        throw ExportError.cannotExport(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")
      }
      if k % 10 == 0 {
        progress(Double(k) / Double(n))
        await Task.yield()  // keep Playback responsive while drawing
      }
    }
    input.markAsFinished()
    await writer.finishWriting()
    if writer.status != .completed {
      throw ExportError.cannotExport(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")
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
