import AVFoundation
import Foundation
import WebRTCAPM

/// Removes the speakers' sound from the microphone with WebRTC's echo canceller (AEC3), so in a call
/// on speakers the other side isn't transcribed a second time from the mic.
///
/// Only when there's echo to take out: the cleaned audio is used while the speakers are playing a sound that lasts,
/// loud enough to be heard in the microphone (`EchoGate`, deciding half a second after the fact, which is the delay
/// this adds); otherwise the microphone comes through as it was.
/// Cancelling against a short sound (a click, an alert), or before the canceller has learned the room, takes words
/// out with it: "This is a test." under a 0.3 s click came out as "This is a list." The canceller runs all the
/// time either way, so it's ready when it's needed.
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
  /// Microphone audio has come since the last reset (before, there's nothing for new audio to follow on from).
  private var started = false
  private var newestMic: TimeInterval = 0
  private var micConverter: Resampler?
  /// Whether the cleaned audio or the microphone's own is used, frame by frame.
  private var gate = EchoGate()
  /// The share of the cleaned audio in what's put out (0 the microphone's own, 1 cleaned), faded between.
  private var blend: Float = 0
  /// Frames processed and waiting for the gate's decision (it decides each half a second later): the microphone's
  /// own and the cleaned, and when the first of them starts.
  private var waiting: [(raw: [Float], clean: [Float])] = []
  /// The gate's decisions for the first of `waiting`, made as soon as it could make each (half a second on: always
  /// the same, however the audio arrives in pieces).
  private var decided: [Bool] = []
  private var waitingStart: TimeInterval = 0

  /// Off: the cleaned audio is always used (as before the gate; to compare).
  private let gated: Bool

  /// `noiseSuppression`: WebRTC's noise suppressor after the echo canceller (on in the app; off to compare).
  /// `gated`: the cleaned audio only when there's echo to take out (on in the app; off to compare).
  init?(noiseSuppression: Bool = true, gated: Bool = true) {
    self.gated = gated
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
      gate = EchoGate()
      blend = 0
      waiting.removeAll()
      decided.removeAll()
      started = false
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
    var flushed: (AVAudioPCMBuffer, Date)?
    if !samples.isEmpty {
      // (Where the audio given so far ends: the waiting buffer can be empty without the stream having jumped.)
      let end = pendingStart + Double(pending.count) / Self.sampleRate
      if !started || abs(t - end) > 0.1 {
        started = true
        // (A jump in time: what's waiting for the gate goes out now, as it is, so it keeps its own times; the new
        // audio comes out of the next call.)
        if !waiting.isEmpty { flushed = emit(all: true) }
        pending = []
        pendingStart = t
      }
      pending += samples
      newestMic = max(newestMic, t + Double(samples.count) / Self.sampleRate)
    }
    if let flushed { return flushed }
    let referenceEnd = referenceStart + Double(reference.count) / Self.sampleRate
    let frameDuration = Double(frameSize) / Self.sampleRate
    var frame = [Float](repeating: 0, count: frameSize)
    var far = [Float](repeating: 0, count: frameSize)
    var raw = [Float](repeating: 0, count: frameSize)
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
      for i in 0..<frameSize { raw[i] = pending[i] }
      gate.push(far: far, mic: raw)
      if waiting.isEmpty { waitingStart = t0 }
      waiting.append((raw, frame))
      while let d = gate.decideNext() { decided.append(d) }
      pending.removeFirst(frameSize)
      pendingStart += frameDuration
    }
    return emit(all: drain)
  }

  /// The frames the gate has decided (`all`: every one waiting), each the cleaned audio or the microphone's own,
  /// faded between, and when they start.
  private func emit(all: Bool) -> (AVAudioPCMBuffer, Date)? {
    // (From one to the other over 30 ms, not at once: a step would click.)
    let fade = Float(1 / (0.03 * Self.sampleRate)), frameDuration = Double(frameSize) / Self.sampleRate
    let outStart = waitingStart
    var out: [Float] = []
    if all { while let d = gate.decideNext(all: true) { decided.append(d) } }
    while !waiting.isEmpty, !decided.isEmpty {
      let use = decided.removeFirst()
      let (r, c) = waiting.removeFirst()
      let target: Float = use || !gated ? 1 : 0
      for i in 0..<frameSize {
        if blend < target { blend = min(target, blend + fade) } else if blend > target { blend = max(target, blend - fade) }
        out.append(blend * c[i] + (1 - blend) * r[i])
      }
      waitingStart += frameDuration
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

/// Whether there's echo worth taking out of the microphone, decided for each 10 ms from the speakers' sound (the
/// reference) and the microphone's, half a second after the fact so it can see what comes next: the canceller's
/// output is used while the speakers are playing a sound that lasts (half a second or more, its pauses under 0.2 s
/// bridged: speech, music, a call), from its very start, and loud enough that, as heard in the microphone, the speech
/// recognizer would pick it up; not for a click or an alert, which it would cut words out around. How much of the
/// speakers reaches the microphone (the coupling) is learned from moments they're loud: through the room it's some
/// 10 to 20 dB down; with headphones nothing comes through, so it's learned to be far down, and nothing is taken
/// out. Until it's learned, little is assumed to be lost on the way (6 dB), which takes out too much rather than
/// too little.
struct EchoGate {
  /// The speakers count as playing in a frame above this (dBFS).
  static let playing: Double = -60
  /// Echo heard in the microphone above this (dBFS) is enough for the recognizer to turn into words.
  static let heard: Double = -65
  /// A sound that lasts: at least this many frames from its first to its last, …
  static let lasting = 50   // 0.5 s
  /// … pauses up to this many frames long counting as part of it.
  static let bridged = 20   // 0.2 s
  /// Frames each is decided after (to see whether a sound that's starting lasts): the delay this adds.
  static let lookahead = 50
  /// The echo of a sound arrives up to this many frames after it (the room, and the audio system's buffering).
  static let echoSpan = 15  // 150 ms
  /// Once on, the cleaned audio stays in use until it's been unneeded this many frames in a row.
  static let holdOn = 50    // 0.5 s
  /// Until this many frames have taught it the coupling (dB), it's taken to be `assumedCoupling`.
  static let learnAfter = 50
  static let assumedCoupling: Double = 15
  /// Echo within this many dB of everything the microphone hears is the most of what it's hearing (no one's talking
  /// over it): taken out even from a short sound, since a word heard that way would be taken for the user's.
  static let dominates: Double = 3
  /// Frames kept from before the one being decided (enough to see a sound back to its start).
  private static let behind = 160

  /// The speakers' level in each frame (dBFS), from `first` on, and the microphone's.
  private var far: [Double] = []
  private var mic: [Double] = []
  private var first = 0
  /// The next frame to decide.
  private var next = 0
  /// How far below the speakers' level the microphone was, in frames when the speakers were loud enough to tell.
  private var couplings: [Double] = []
  private var sinceCoupling = 0
  private(set) var filtering = false
  private var unneeded = 0
  /// How much quieter the speakers' sound is in the microphone (dB): what's been learned (worked out again every
  /// half second, not every frame), or the cautious guess.
  private(set) var coupling = EchoGate.assumedCoupling

  static func level(_ x: [Float]) -> Double {
    guard !x.isEmpty else { return -120 }
    var sum: Float = 0
    for v in x { sum += v * v }
    return 10 * log10(max(Double(sum / Float(x.count)), 1e-12))
  }

  /// The next 10 ms frame of each.
  mutating func push(far farFrame: [Float], mic micFrame: [Float]) {
    far.append(Self.level(farFrame))
    let micLevel = Self.level(micFrame)
    mic.append(micLevel)
    // What the microphone is hearing of the speakers: the loudest of the last 150 ms of their sound.
    let recent = loudest(upTo: first + far.count - 1)
    if recent > -45, micLevel > -90 {
      couplings.append(recent - micLevel)
      if couplings.count > 1000 { couplings.removeFirst(couplings.count - 1000) }
      sinceCoupling += 1
      if sinceCoupling >= 50 || couplings.count == Self.learnAfter {
        sinceCoupling = 0
        // (A high percentile: frames where someone was also talking come out lower, and shouldn't count.)
        if couplings.count >= Self.learnAfter {
          let sorted = couplings.sorted()
          coupling = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.75))]
        }
      }
    }
  }

  /// Whether to use the cleaned audio for the next frame not yet decided, once enough has come after it (or, `all`,
  /// with what there is: the stream ended); nil if it can't be decided yet.
  mutating func decideNext(all: Bool = false) -> Bool? {
    let have = first + far.count
    guard next < have, all || next + Self.lookahead < have else { return nil }
    let k = next
    next += 1
    // Its echo (of the speakers' sound in the 150 ms up to it), loud enough to be heard, and from a sound that lasts
    // or the most of what the microphone hears.
    let echo = loudest(upTo: k) - coupling
    // (The microphone's loudest in the 100 ms either side: speech has gaps between its sounds, and the echo in one
    // isn't the most of what's heard.)
    var micLevel = -120.0
    for j in max(first, k - 10)...min(first + mic.count - 1, k + 10) { micLevel = max(micLevel, mic[j - first]) }
    let needed = echo > Self.heard && (echo > micLevel - Self.dominates || (max(first, k - Self.echoSpan)...k).contains { j in
      level(j) > Self.playing && level(j) - coupling > Self.heard && lasts(j)
    })
    if needed {
      filtering = true
      unneeded = 0
    } else if filtering {
      unneeded += 1
      if unneeded >= Self.holdOn { filtering = false }
    }
    // (Old frames go, in steps.)
    let excess = k - Self.behind - first
    if excess > 100 {
      far.removeFirst(excess)
      mic.removeFirst(excess)
      first += excess
    }
    return filtering
  }

  private func level(_ j: Int) -> Double { j >= first && j < first + far.count ? far[j - first] : -120 }

  private func loudest(upTo k: Int) -> Double {
    var m = -120.0
    for j in max(first, k - Self.echoSpan)...k { m = max(m, level(j)) }
    return m
  }

  /// Whether frame `j` (the speakers playing) belongs to a sound that lasts: its playing frames, pauses under
  /// `bridged` included, run on for `lasting` frames or more (what's known of it: up to `lookahead` ahead).
  private func lasts(_ j: Int) -> Bool {
    let end = first + far.count
    var start = j, stop = j
    var gap = 0, i = j - 1
    while i >= first, gap <= Self.bridged {
      if level(i) > Self.playing { start = i; gap = 0 } else { gap += 1 }
      i -= 1
    }
    gap = 0; i = j + 1
    while i < end, gap <= Self.bridged {
      if level(i) > Self.playing { stop = i; gap = 0 } else { gap += 1 }
      i += 1
      if stop - start + 1 >= Self.lasting { return true }
    }
    return stop - start + 1 >= Self.lasting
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
