import AVFoundation
import Foundation
import os

/// A source of microphone audio for meeting captions.
protocol MicrophoneSource: AnyObject {
  var onBuffer: ((AVAudioPCMBuffer, Date) -> Void)? { get set }
  /// Whether audio is arriving.
  var isHealthy: Bool { get }
  func start() throws
  func stop()
}

extension MicrophoneCapture: MicrophoneSource {}

/// How the microphone is captured during a call.
enum MicrophoneMode: String, Sendable {
  /// The ordinary way (`MicrophoneCapture`).
  case plain
  /// With Apple's voice processing, in the helper process (`VoiceProcessedMicrophone`).
  case voiceProcessed

  /// Which to use while a call is on.
  ///
  /// While an app captures the built-in microphone with voice processing (FaceTime, WhatsApp…), macOS
  /// gives ordinary captures near-silence, and only a capture that uses voice processing too hears the
  /// user. But turning voice processing on beside a calling app that *doesn't* use it can break that
  /// app's microphone, so it's used only when both signs are there:
  /// - `callUsesVoiceProcessing`: the app holding the microphone shows voice processing's signature;
  /// - `inputChannelsRaised`: the microphone has more channels than usual (how the built-in one looks
  ///   while voice processing is live; AirPods don't change and aren't silenced, so they stay plain).
  /// Once on, only the calling app's signature keeps it on: the channel count is then raised by
  /// Opticon's own helper too. `failed`: the helper didn't deliver audio during this call.
  static func choose(current: MicrophoneMode?, callUsesVoiceProcessing: Bool, inputChannelsRaised: Bool,
                     failed: Bool) -> MicrophoneMode {
    guard !failed, callUsesVoiceProcessing else { return .plain }
    if current == .voiceProcessed { return .voiceProcessed }
    return inputChannelsRaised ? .voiceProcessed : .plain
  }
}

/// Splits the helper's output into frames:
/// UInt32 sample count · Float64 sample rate · Float64 Unix time of the first sample · Float32 samples.
struct MicHelperStream {
  struct Frame: Equatable {
    var sampleRate: Double
    var time: TimeInterval
    var samples: [Float]
  }

  static let headerSize = 20
  private var pending = Data()
  /// Something that isn't a frame arrived; nothing after it can be trusted.
  private(set) var isCorrupt = false

  mutating func append(_ data: Data) -> [Frame] {
    guard !isCorrupt else { return [] }
    pending.append(data)
    var frames: [Frame] = []
    var offset = 0
    pending.withUnsafeBytes { raw in
      while raw.count - offset >= Self.headerSize {
        let count = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        let rate = raw.loadUnaligned(fromByteOffset: offset + 4, as: Float64.self)
        let time = raw.loadUnaligned(fromByteOffset: offset + 12, as: Float64.self)
        guard count > 0, count <= 1_000_000, rate >= 8000, rate <= 384_000, time.isFinite else {
          isCorrupt = true
          return
        }
        guard raw.count - offset >= Self.headerSize + count * 4 else { return }
        var samples = [Float](repeating: 0, count: count)
        samples.withUnsafeMutableBytes {
          $0.copyMemory(from: UnsafeRawBufferPointer(rebasing: raw[(offset + Self.headerSize)..<(offset + Self.headerSize + count * 4)]))
        }
        frames.append(Frame(sampleRate: rate, time: time, samples: samples))
        offset += Self.headerSize + count * 4
      }
    }
    if isCorrupt { pending = Data() } else if offset > 0 { pending.removeSubrange(pending.startIndex..<(pending.startIndex + offset)) }
    return frames
  }
}

/// The microphone with voice processing on, captured by the `OpticonMicHelper` process (it can't be
/// done in this one: voice processing here silences the system audio tap). See `MicrophoneMode`.
final class VoiceProcessedMicrophone: MicrophoneSource, @unchecked Sendable {
  /// (Set from the main thread, called where the helper's output is read: kept under a lock.)
  var onBuffer: ((AVAudioPCMBuffer, Date) -> Void)? {
    get { handlerLock.withLock { handler } }
    set { handlerLock.withLock { handler = newValue } }
  }
  private let handlerLock = NSLock()
  private var handler: ((AVAudioPCMBuffer, Date) -> Void)?

  private var process: Process?
  private var stdin: Pipe?
  private struct State {
    var stream = MicHelperStream()
    var frames = 0
    var lastFrame: Date?
    var ended = false
    var formats: [Double: AVAudioFormat] = [:]
  }
  private let state = OSAllocatedUnfairLock(initialState: State())
  private var startedAt = Date()

  /// Next to Opticon's own executable (in the app, and in a development build).
  static var helperURL: URL? {
    guard let url = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("OpticonMicHelper"),
      FileManager.default.isExecutableFile(atPath: url.path)
    else { return nil }
    return url
  }

  enum HelperError: LocalizedError {
    case missing
    var errorDescription: String? { "the microphone helper is missing from the app" }
  }

  /// The helper's process, to leave out when looking for other apps using the microphone.
  var pid: pid_t? { process?.isRunning == true ? process?.processIdentifier : nil }

  /// Whether audio is arriving: false once the helper has quit, hasn't delivered anything a few
  /// seconds after starting, or stopped delivering.
  var isHealthy: Bool {
    let (frames, last, ended) = state.withLock { ($0.frames, $0.lastFrame, $0.ended) }
    if ended || process?.isRunning != true { return false }
    let now = Date()
    if frames == 0 { return now.timeIntervalSince(startedAt) < 5 }
    return now.timeIntervalSince(last ?? now) < 5
  }

  func start() throws {
    guard let url = Self.helperURL else { throw HelperError.missing }
    let p = Process()
    p.executableURL = url
    let input = Pipe(), output = Pipe()
    p.standardInput = input   // closing it (or Opticon going away) makes the helper quit
    p.standardOutput = output
    p.standardError = FileHandle.nullDevice
    output.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      // The end of the helper's output. Stop watching first, even if this object is already gone
      // (it's released as soon as the call ends, before the helper exits): a handler left on a
      // closed pipe is called again and again without pause.
      if data.isEmpty {
        handle.readabilityHandler = nil
        self?.state.withLock { $0.ended = true }
        return
      }
      self?.received(data)
    }
    try p.run()
    startedAt = Date()
    process = p
    stdin = input
  }

  func stop() {
    onBuffer = nil
    try? stdin?.fileHandleForWriting.close()
    stdin = nil
    if let p = process, p.isRunning {
      // It quits on its own when its input closes; make sure of it.
      DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if p.isRunning { p.terminate() } }
    }
    process = nil
  }

  deinit { stop() }

  private func received(_ data: Data) {
    let buffers: [(AVAudioPCMBuffer, Date)] = state.withLock { s in
      let frames = s.stream.append(data)
      if s.stream.isCorrupt { s.ended = true }
      guard !frames.isEmpty else { return [] }
      s.frames += frames.count
      s.lastFrame = Date()
      return frames.compactMap { f in
        if s.formats[f.sampleRate] == nil {
          s.formats[f.sampleRate] = AVAudioFormat(standardFormatWithSampleRate: f.sampleRate, channels: 1)
        }
        guard let format = s.formats[f.sampleRate],
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(f.samples.count)),
          let channel = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(f.samples.count)
        f.samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: f.samples.count) }
        return (buffer, Date(timeIntervalSince1970: f.time))
      }
    }
    guard !buffers.isEmpty, let onBuffer else { return }
    for (buffer, time) in buffers { onBuffer(buffer, time) }
  }
}
