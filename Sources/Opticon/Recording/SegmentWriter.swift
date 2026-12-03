import AVFoundation
import CoreGraphics
import Foundation

/// On-disk layout:
///   <storage>/<yyyy-MM-dd>/<HH-mm-ss>.mp4     HEVC timelapse, frame N at N / playbackFPS
///   <storage>/opticon.sqlite                  index; `frames` holds each video frame's capture time
enum SegmentFormat {
  static let playbackFPS: Int32 = 15
  /// A full frame every 60 frames (~2 min of screen at a 2 s interval). Measured on a real
  /// 30-minute segment: about a quarter smaller than every 10 frames, with identical OCR results,
  /// for a few more milliseconds per jump while scrubbing (~20 ms median). Lowering quality saved
  /// more but made small text measurably less readable, so quality stays at 0.6.
  static let keyframeInterval = 60
  static let maxSegmentDuration: TimeInterval = 30 * 60
  static let videoExtension = "mp4"

  static let dayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f
  }()

  static let timeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "HH-mm-ss"
    return f
  }()

  static func newSegmentURL(in folder: URL, at date: Date) -> URL {
    let dayDir = folder.appendingPathComponent(dayFormatter.string(from: date), isDirectory: true)
    try? FileManager.default.createDirectory(at: dayDir, withIntermediateDirectories: true)
    var url = dayDir.appendingPathComponent(timeFormatter.string(from: date))
      .appendingPathExtension(videoExtension)
    var n = 1
    while FileManager.default.fileExists(atPath: url.path) {
      url = dayDir.appendingPathComponent("\(timeFormatter.string(from: date))-\(n)")
        .appendingPathExtension(videoExtension)
      n += 1
    }
    return url
  }
}

/// One HEVC segment being appended to. Not thread-safe; owned by the recorder's encode queue.
final class SegmentWriter {
  let url: URL
  let width: Int
  let height: Int
  let startedAt = Date()
  private(set) var frameCount = 0

  private let writer: AVAssetWriter
  private let input: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private let colorSpace = CGColorSpaceCreateDeviceRGB()

  init?(url: URL, width: Int, height: Int, quality: Double = 0.6, keyframeInterval: Int = SegmentFormat.keyframeInterval) {
    guard width > 0, height > 0 else { return nil }
    // Apple Silicon encoders accept a quality target; Intel ones only a bitrate.
    let qualityMode: [String: Any] = [AVVideoQualityKey: quality, AVVideoMaxKeyFrameIntervalKey: keyframeInterval]
    let bitrateMode: [String: Any] = [
      AVVideoAverageBitRateKey: max(800_000, Int(3_000_000.0 * Double(width * height) / (1920.0 * 1080.0))),
      AVVideoMaxKeyFrameIntervalKey: keyframeInterval,
    ]
    guard let started = Self.start(url: url, width: width, height: height, rate: qualityMode)
      ?? Self.start(url: url, width: width, height: height, rate: bitrateMode)
    else { return nil }

    self.url = url
    self.width = width
    self.height = height
    self.writer = started.writer
    self.input = started.input
    self.adaptor = started.adaptor
  }

  var hasFailed: Bool { writer.status == .failed }

  private static func start(url: URL, width: Int, height: Int, rate: [String: Any])
    -> (writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor)?
  {
    try? FileManager.default.removeItem(at: url)
    guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
    // Fragmented output keeps everything up to the last fragment playable after a crash.
    // This is media time: 1 s = playbackFPS frames (~30 s of real time at a 2 s interval).
    writer.movieFragmentInterval = CMTime(seconds: 1, preferredTimescale: 600)

    var compression = rate
    compression[AVVideoAllowFrameReorderingKey] = false
    compression[AVVideoExpectedSourceFrameRateKey] = SegmentFormat.playbackFPS

    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.hevc,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: compression,
    ])
    input.expectsMediaDataInRealTime = true
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
      ])
    guard writer.canAdd(input) else { return nil }
    writer.add(input)
    guard writer.startWriting() else {
      NSLog("Opticon: startWriting failed: \(String(describing: writer.error))")
      return nil
    }
    writer.startSession(atSourceTime: .zero)
    return (writer, input, adaptor)
  }

  func needsRotation(width w: Int, height h: Int) -> Bool {
    w != width || h != height || Date().timeIntervalSince(startedAt) >= SegmentFormat.maxSegmentDuration
  }

  @discardableResult
  func append(_ image: CGImage) -> Bool {
    guard writer.status == .writing, input.isReadyForMoreMediaData,
      let buffer = makePixelBuffer(from: image)
    else { return false }
    let time = CMTime(value: CMTimeValue(frameCount), timescale: SegmentFormat.playbackFPS)
    guard adaptor.append(buffer, withPresentationTime: time) else { return false }
    frameCount += 1
    return true
  }

  /// Appends an already-decoded frame without converting it, so re-encoding doesn't shift colors.
  @discardableResult
  func append(pixelBuffer: CVPixelBuffer) -> Bool {
    guard writer.status == .writing, input.isReadyForMoreMediaData else { return false }
    let time = CMTime(value: CMTimeValue(frameCount), timescale: SegmentFormat.playbackFPS)
    guard adaptor.append(pixelBuffer, withPresentationTime: time) else { return false }
    frameCount += 1
    return true
  }

  /// Stops writing and removes what was written.
  func cancel() {
    if writer.status == .writing { writer.cancelWriting() }
    try? FileManager.default.removeItem(at: url)
  }

  /// Blocks until the file is finalized. Returns false if it couldn't be.
  /// Empty segments are deleted. A segment whose writer failed after frames were written is kept:
  /// it's fragmented, so everything up to the last fragment still plays (the index is trimmed to
  /// match by the crash repair).
  @discardableResult
  func finish() -> Bool {
    guard frameCount > 0 else {
      writer.cancelWriting()
      try? FileManager.default.removeItem(at: url)
      return false
    }
    guard writer.status == .writing else { return false }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    return writer.status == .completed
  }

  private func makePixelBuffer(from image: CGImage) -> CVPixelBuffer? {
    guard let pool = adaptor.pixelBufferPool else { return nil }
    var pb: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb) == kCVReturnSuccess,
      let buffer = pb
    else { return nil }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let ctx = CGContext(
      data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)
    else { return nil }
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
  }
}
