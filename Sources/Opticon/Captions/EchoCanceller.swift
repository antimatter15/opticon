import AVFoundation
import Foundation
import WebRTCAPM

/// Removes the speakers' sound from the microphone with WebRTC's echo canceller (AEC3), so in a call
/// on speakers the other side isn't transcribed a second time from the mic.
///
/// Both streams come with wall-clock times (the same clock): the system audio being played is the
/// reference, and for each 10 ms of microphone audio the reference from that moment is passed in
/// first (silence where nothing was playing). AEC3 estimates the remaining delay itself. Works at
/// 16 kHz mono; the cleaned microphone audio comes back in that format. Thread-safe.
final class EchoCanceller: @unchecked Sendable {
  static let sampleRate: Double = 16000
  /// Reference audio kept for lining up with the microphone.
  static let keepReference: TimeInterval = 3
  /// Microphone audio waits up to this long for the reference covering it to arrive.
  static let maxWait: TimeInterval = 0.3

  private let apm: OpaquePointer
  private let frameSize: Int
  private let lock = NSLock()
  private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!

  private var reference: [Float] = []
  private var referenceStart: TimeInterval = 0
  private var referenceConverter: Resampler?

  private var pending: [Float] = []
  private var pendingStart: TimeInterval = 0
  private var newestMic: TimeInterval = 0
  private var micConverter: Resampler?

  init?(noiseSuppression: Bool = true) {
    guard let apm = opticon_apm_create(Int32(Self.sampleRate), noiseSuppression ? 1 : 0) else { return nil }
    self.apm = apm
    frameSize = Int(opticon_apm_frame_size(apm))
  }

  deinit { opticon_apm_destroy(apm) }

  /// What the speakers played, starting at `time`.
  func addReference(_ buffer: AVAudioPCMBuffer, at time: Date) {
    lock.withLock {
      if referenceConverter?.matches(buffer.format) != true { referenceConverter = Resampler(from: buffer.format, to: format) }
      guard let samples = referenceConverter?.convert(buffer) else { return }
      addReferenceSamples(samples, at: time.timeIntervalSince1970)
    }
  }

  /// Microphone audio starting at `time`. Returns the cleaned audio that's ready (it can lag the
  /// input by up to `maxWait`) and the time of its first sample.
  func process(_ buffer: AVAudioPCMBuffer, at time: Date) -> (AVAudioPCMBuffer, Date)? {
    lock.withLock {
      if micConverter?.matches(buffer.format) != true { micConverter = Resampler(from: buffer.format, to: format) }
      guard let samples = micConverter?.convert(buffer) else { return nil }
      return processSamples(samples, at: time.timeIntervalSince1970, drain: false)
    }
  }

  /// Processes whatever microphone audio is still waiting (the capture stopped).
  func drain() -> (AVAudioPCMBuffer, Date)? {
    lock.withLock { processSamples([], at: pendingStart + Double(pending.count) / Self.sampleRate, drain: true) }
  }

  /// Forgets both streams (a new meeting).
  func reset() {
    lock.withLock {
      reference.removeAll()
      pending.removeAll()
      referenceConverter = nil
      micConverter = nil
    }
  }

  // MARK: Samples (callers hold the lock)

  func addReferenceSamples(_ samples: [Float], at t: TimeInterval) {
    let end = referenceStart + Double(reference.count) / Self.sampleRate
    if reference.isEmpty || t < end - 0.1 || t > end + Self.keepReference {
      reference = []
      referenceStart = t
    } else if t > end + 0.01 {
      reference += [Float](repeating: 0, count: Int((t - end) * Self.sampleRate))  // a gap: silence
    }
    reference += samples
    // Trimmed in half-second steps, not every call.
    let excess = reference.count - Int(Self.keepReference * Self.sampleRate)
    if excess > Int(Self.sampleRate / 2) {
      reference.removeFirst(excess)
      referenceStart += Double(excess) / Self.sampleRate
    }
  }

  func processSamples(_ samples: [Float], at t: TimeInterval, drain: Bool) -> (AVAudioPCMBuffer, Date)? {
    if !samples.isEmpty {
      let end = pendingStart + Double(pending.count) / Self.sampleRate
      if pending.isEmpty || abs(t - end) > 0.1 {
        pending = []
        pendingStart = t
      }
      pending += samples
      newestMic = max(newestMic, t + Double(samples.count) / Self.sampleRate)
    }
    let referenceEnd = referenceStart + Double(reference.count) / Self.sampleRate
    let frameDuration = Double(frameSize) / Self.sampleRate
    let outStart = pendingStart
    var out: [Float] = []
    var frame = [Float](repeating: 0, count: frameSize)
    var far = [Float](repeating: 0, count: frameSize)
    while pending.count >= frameSize {
      let t0 = pendingStart
      // Wait for the reference covering this frame, unless it's been long enough.
      guard drain || t0 + frameDuration <= referenceEnd || newestMic - t0 > Self.maxWait else { break }
      referenceFrame(at: t0, into: &far)
      frame.withUnsafeMutableBufferPointer { f in
        for i in 0..<frameSize { f[i] = pending[i] }
        far.withUnsafeBufferPointer { r in _ = opticon_apm_analyze_reverse(apm, r.baseAddress) }
        _ = opticon_apm_process(apm, f.baseAddress)
      }
      out += frame
      pending.removeFirst(frameSize)
      pendingStart += frameDuration
    }
    guard !out.isEmpty, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(out.count)) else { return nil }
    buf.frameLength = AVAudioFrameCount(out.count)
    out.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: out.count) }
    return (buf, Date(timeIntervalSince1970: outStart))
  }

  /// The reference for [t, t + 10 ms), silence where there's none.
  private func referenceFrame(at t: TimeInterval, into far: inout [Float]) {
    let first = Int(((t - referenceStart) * Self.sampleRate).rounded())
    for i in 0..<frameSize {
      let j = first + i
      far[i] = j >= 0 && j < reference.count ? reference[j] : 0
    }
  }
}

/// Streaming sample-rate and channel conversion to 16 kHz mono float.
private final class Resampler {
  private let converter: AVAudioConverter
  private let input: AVAudioFormat
  private let output: AVAudioFormat

  init?(from input: AVAudioFormat, to output: AVAudioFormat) {
    guard let c = AVAudioConverter(from: input, to: output) else { return nil }
    c.downmix = true
    converter = c
    self.input = input
    self.output = output
  }

  func matches(_ format: AVAudioFormat) -> Bool { format == input }

  func convert(_ buffer: AVAudioPCMBuffer) -> [Float]? {
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * output.sampleRate / input.sampleRate) + 64
    guard let out = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return nil }
    var given = false
    var error: NSError?
    _ = converter.convert(to: out, error: &error) { _, status in
      if given {
        status.pointee = .noDataNow
        return nil
      }
      given = true
      status.pointee = .haveData
      return buffer
    }
    guard error == nil, let p = out.floatChannelData?[0] else { return nil }
    return Array(UnsafeBufferPointer(start: p, count: Int(out.frameLength)))
  }
}
