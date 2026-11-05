import AVFoundation
import CoreGraphics
import Foundation

/// On-disk layout:
///   <storage>/<yyyy-MM-dd>/<HH-mm-ss>.mp4     HEVC timelapse, frame N at N / playbackFPS
///   <storage>/<yyyy-MM-dd>/<HH-mm-ss>.frames  one capture timestamp (unix seconds) per line
///
/// The .frames sidecar lets the playback view map each video frame back to wall-clock time.
enum SegmentFormat {
  static let playbackFPS: Int32 = 15
  static let keyframeInterval = 10
  static let maxSegmentDuration: TimeInterval = 30 * 60
  static let videoExtension = "mp4"
  static let framesExtension = "frames"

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
  private let framesHandle: FileHandle
  private let colorSpace = CGColorSpaceCreateDeviceRGB()

  var framesURL: URL { url.deletingPathExtension().appendingPathExtension(SegmentFormat.framesExtension) }

  init?(url: URL, width: Int, height: Int) {
    // Apple Silicon encoders accept a quality target; Intel ones only a bitrate.
    let qualityMode: [String: Any] = [AVVideoQualityKey: 0.6]
    let bitrateMode: [String: Any] = [
      AVVideoAverageBitRateKey: max(800_000, Int(3_000_000.0 * Double(width * height) / (1920.0 * 1080.0)))
    ]
    guard let started = Self.start(url: url, width: width, height: height, rate: qualityMode)
      ?? Self.start(url: url, width: width, height: height, rate: bitrateMode)
    else { return nil }

    let framesURL = url.deletingPathExtension().appendingPathExtension(SegmentFormat.framesExtension)
    FileManager.default.createFile(atPath: framesURL.path, contents: nil)
    guard let handle = try? FileHandle(forWritingTo: framesURL) else {
      started.writer.cancelWriting()
      return nil
    }

    self.url = url
    self.width = width
    self.height = height
    self.writer = started.writer
    self.input = started.input
    self.adaptor = started.adaptor
    self.framesHandle = handle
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
    compression[AVVideoMaxKeyFrameIntervalKey] = SegmentFormat.keyframeInterval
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
  func append(_ image: CGImage, capturedAt: Date) -> Bool {
    guard writer.status == .writing, input.isReadyForMoreMediaData,
      let buffer = makePixelBuffer(from: image)
    else { return false }
    let time = CMTime(value: CMTimeValue(frameCount), timescale: SegmentFormat.playbackFPS)
    guard adaptor.append(buffer, withPresentationTime: time) else { return false }
    frameCount += 1
    let line = String(format: "%.3f\n", capturedAt.timeIntervalSince1970)
    framesHandle.write(Data(line.utf8))
    return true
  }

  /// Appends an already-decoded frame without converting it, so re-encoding doesn't shift colors.
  @discardableResult
  func append(pixelBuffer: CVPixelBuffer, capturedAt: Date) -> Bool {
    guard writer.status == .writing, input.isReadyForMoreMediaData else { return false }
    let time = CMTime(value: CMTimeValue(frameCount), timescale: SegmentFormat.playbackFPS)
    guard adaptor.append(pixelBuffer, withPresentationTime: time) else { return false }
    frameCount += 1
    framesHandle.write(Data(String(format: "%.3f\n", capturedAt.timeIntervalSince1970).utf8))
    return true
  }

  /// Blocks until the file is finalized. Empty segments are deleted.
  func finish() {
    defer { try? framesHandle.close() }
    guard writer.status == .writing, frameCount > 0 else {
      writer.cancelWriting()
      try? FileManager.default.removeItem(at: url)
      try? FileManager.default.removeItem(at: framesURL)
      return
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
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
