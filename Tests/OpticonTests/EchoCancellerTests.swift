import AVFoundation
import XCTest
@testable import Opticon

final class EchoCancellerTests: XCTestCase {
  private func speech(_ text: String, voice: String) throws -> [Float] {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    p.arguments = ["-v", voice, "-o", url.path, text]
    try p.run()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw XCTSkip("voice \(voice) not installed") }
    let file = try AVAudioFile(forReading: url)
    let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buf)
    return SpeakerDiarizer.mono16k([buf])
  }

  private func energy(_ x: ArraySlice<Float>) -> Float { x.reduce(0) { $0 + $1 * $1 } / Float(max(1, x.count)) }

  /// The speakers' sound heard by the mic (delayed, quieter, with some room echo) is mostly removed,
  /// and someone talking over it is kept.
  func testRemovesSpeakerEchoAndKeepsTheUser() throws {
    let sr = 16000
    var far = try speech("""
      Good afternoon everyone. Let's start with a quick update on the launch, then go through the open \
      questions from last week, and finish with the plan for the next sprint and who owns what.
      """, voice: "Daniel")
    far = Array(far.prefix(sr * 12))
    let user = try speech("Sorry to interrupt, I have a question about the launch date.", voice: "Samantha")
    let n = far.count
    let userStart = sr * 7
    // What the mic hears: the speakers 40 ms later at half volume with a couple of reflections, plus the user.
    var echo = [Float](repeating: 0, count: n), mine = [Float](repeating: 0, count: n)
    for i in 0..<n {
      for (delay, gain) in [(640, Float(0.5)), (900, 0.2), (1400, 0.08)] where i >= delay { echo[i] += gain * far[i - delay] }
    }
    for i in 0..<min(user.count, n - userStart) { mine[userStart + i] = 0.8 * user[i] }
    let mic = zip(echo, mine).map { $0 + $1 }

    let ec = try XCTUnwrap(EchoCanceller())
    let t0: TimeInterval = 1_000_000
    var out: [Float] = []
    // Reference in small buffers (like the system tap), mic in bigger ones (like the input tap),
    // the reference always a little ahead.
    var r = 0, m = 0
    while m < n {
      while r < min(n, m + 2048) {
        let k = min(512, n - r)
        ec.addReferenceSamples(Array(far[r..<r + k]), at: t0 + Double(r) / Double(sr))
        r += k
      }
      let k = min(1360, n - m)
      if let (buf, _) = ec.processSamples(Array(mic[m..<m + k]), at: t0 + Double(m) / Double(sr), drain: false) {
        out += UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength))
      }
      m += k
    }
    if let (buf, _) = ec.drain() { out += UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength)) }
    XCTAssertEqual(out.count, n - n % 160)

    // Echo only (after a couple of seconds to adapt): how much is removed.
    let echoOnly = (sr * 3)..<userStart
    let erle = 10 * log10(energy(mic[echoOnly]) / max(1e-12, energy(out[echoOnly])))
    // Talking over it: how much of the user's voice is left (0 dB = all of it).
    let both = userStart..<min(n - n % 160, userStart + user.count)
    let kept = 10 * log10(energy(out[both]) / max(1e-12, energy(mine[both])))
    print(String(format: "echo removed %.1f dB, user level kept %.1f dB", erle, kept))
    XCTAssertGreaterThan(erle, 10)
    XCTAssertGreaterThan(kept, -6)
  }
}

/// Opt-in: runs the echo canceller over kept raw audio (Settings › Keep raw audio) and writes the
/// cleaned microphone to a WAV next to it.
///   OPTICON_AEC_DIR=~/Movies/Opticon/Audio/2026-11-05 OPTICON_AEC_FROM=<unix s> OPTICON_AEC_TO=<unix s> swift test --filter KeptAudio
final class KeptAudioEchoTests: XCTestCase {
  func testCleanKeptAudio() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_AEC_DIR"] else { throw XCTSkip("set OPTICON_AEC_DIR") }
    let from = Double(env["OPTICON_AEC_FROM"] ?? "") ?? 0, to = Double(env["OPTICON_AEC_TO"] ?? "") ?? .infinity
    let sr = 16000.0
    // One timeline per source, files placed at their start times.
    func timeline(_ source: Caption.Source) throws -> [Float] {
      var out = [Float](repeating: 0, count: Int((to - from) * sr))
      for name in try FileManager.default.contentsOfDirectory(atPath: dir).sorted() {
        guard let (start, src) = AudioArchive.parse(name), src == source else { continue }
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: dir).appendingPathComponent(name)), file.length > 0,
          let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { continue }
        try file.read(into: buf)
        let s = SpeakerDiarizer.mono16k([buf])
        let offset = Int(((start - from) * sr).rounded())
        for (i, v) in s.enumerated() where offset + i >= 0 && offset + i < out.count { out[offset + i] = v }
      }
      return out
    }
    // (OPTICON_AEC_NOREF=1: as if nothing played, to see what the filter does to the voice alone; OPTICON_AEC_NS=0: without
    // the noise suppressor.)
    let mic = try timeline(.microphone)
    let far = env["OPTICON_AEC_NOREF"] == "1" ? [Float](repeating: 0, count: mic.count) : try timeline(.system)
    let ec = try XCTUnwrap(EchoCanceller(noiseSuppression: env["OPTICON_AEC_NS"] != "0", gated: env["OPTICON_AEC_GATE"] != "0"))
    var out: [Float] = []
    var i = 0
    while i < mic.count {
      let k = min(1600, mic.count - i)
      ec.addReferenceSamples(Array(far[i..<k + i]), at: from + Double(i) / sr)
      if let (b, _) = ec.processSamples(Array(mic[i..<i + k]), at: from + Double(i) / sr, drain: false) {
        out += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))
      }
      i += k
    }
    if let (b, _) = ec.drain() { out += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)) }
    // Where the speakers were loud: how much quieter the mic got.
    var before: Float = 0, after: Float = 0
    for f in stride(from: 0, to: min(out.count, mic.count) - 320, by: 320) {
      let farE = far[f..<f + 320].reduce(0) { $0 + $1 * $1 } / 320
      guard farE > 1e-4 else { continue }
      before += mic[f..<f + 320].reduce(0) { $0 + $1 * $1 }
      after += out[f..<f + 320].reduce(0) { $0 + $1 * $1 }
    }
    print(String(format: "mic energy while the speakers play: %.1f dB lower", 10 * log10(before / max(after, 1e-12))))
    let url = URL(fileURLWithPath: dir).appendingPathComponent(env["OPTICON_AEC_OUT"] ?? "cleaned-\(Int(from)).wav")
    let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr, channels: 1, interleaved: false)!
    let file = try AVAudioFile(forWriting: url, settings: fmt.settings)
    let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(out.count))!
    buf.frameLength = AVAudioFrameCount(out.count)
    out.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: out.count) }
    try file.write(from: buf)
    print("wrote \(url.path)")
  }
}

/// Opt-in: what the echo gate decides over kept audio, and why (OPTICON_AEC_DIR, _FROM, _TO as above).
final class EchoGateProbe: XCTestCase {
  func testDecisions() throws {
    let env = ProcessInfo.processInfo.environment
    guard let dir = env["OPTICON_AEC_DIR"] else { throw XCTSkip("set OPTICON_AEC_DIR") }
    let from = Double(env["OPTICON_AEC_FROM"] ?? "") ?? 0, to = Double(env["OPTICON_AEC_TO"] ?? "") ?? 0
    let sr = 16000.0
    func timeline(_ source: Caption.Source) throws -> [Float] {
      var out = [Float](repeating: 0, count: Int((to - from) * sr))
      for name in try FileManager.default.contentsOfDirectory(atPath: dir).sorted() {
        guard let (start, src) = AudioArchive.parse(name), src == source,
          let file = try? AVAudioFile(forReading: URL(fileURLWithPath: dir).appendingPathComponent(name)), file.length > 0,
          let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { continue }
        try file.read(into: buf)
        let s = SpeakerDiarizer.mono16k([buf])
        let offset = Int(((start - from) * sr).rounded())
        for (i, v) in s.enumerated() where offset + i >= 0 && offset + i < out.count { out[offset + i] = v }
      }
      return out
    }
    let mic = try timeline(.microphone), far = try timeline(.system)
    var gate = EchoGate()
    var line = ""
    var leaked: [(Double, Double, Double)] = []
    for f in 0..<(mic.count / 160) {
      let fr = Array(far[f * 160..<(f + 1) * 160]), mr = Array(mic[f * 160..<(f + 1) * 160])
      gate.push(far: fr, mic: mr)
      guard f >= EchoGate.lookahead, let on = gate.decideNext() else { continue }
      let g = f - EchoGate.lookahead
      let fl = EchoGate.level(Array(far[g * 160..<(g + 1) * 160])), ml = EchoGate.level(Array(mic[g * 160..<(g + 1) * 160]))
      if !on, fl > -40 { leaked.append((Double(g) / 100, fl, ml)) }
      line += on ? "#" : (fl > -60 ? "." : " ")
      if line.count == 100 { print(String(format: "%5.0fs ", Double(g) / 100 - 0.99) + line); line = "" }
    }
    print("coupling learned: \(gate.coupling) dB; loud speaker frames left unfiltered: \(leaked.count)")
    for l in leaked.prefix(8) { print(String(format: "  %.2fs far %.1f mic %.1f", l.0, l.1, l.2)) }
  }
}

/// The echo gate's rules, on made-up sound: 10 ms frames of a tone at a given level (dBFS), or silence.
final class EchoGateTests: XCTestCase {
  private func tone(_ db: Double?) -> [Float] {
    guard let db else { return [Float](repeating: 0, count: 160) }
    let a = Float(pow(10, db / 20) * sqrt(2))
    return (0..<160).map { a * sin(Float($0) * 0.3) }
  }

  /// Runs frames of (speakers, microphone) levels through a gate: its decision for each.
  private func decide(_ frames: [(Double?, Double?)], gate: inout EchoGate) -> [Bool] {
    var out: [Bool] = []
    for (far, mic) in frames {
      gate.push(far: tone(far), mic: tone(mic))
      while let d = gate.decideNext() { out.append(d) }
    }
    while let d = gate.decideNext(all: true) { out.append(d) }
    return out
  }

  /// A click from the speakers while the user talks over it is left alone ("This is a test." came out "This is a
  /// list." when it wasn't).
  func testAShortSoundUnderTheUsersVoiceIsLeftAlone() {
    var gate = EchoGate()
    let frames: [(Double?, Double?)] = Array(repeating: (nil, -35), count: 100)
      + Array(repeating: (-30, -35), count: 30) + Array(repeating: (nil, -35), count: 100)
    XCTAssertFalse(decide(frames, gate: &gate).contains(true))
  }

  /// Sound that lasts (speech, a video) is cleaned from its very first frame, not once it's gone on a while.
  func testASoundThatLastsIsCleanedFromItsStart() {
    var gate = EchoGate()
    let frames: [(Double?, Double?)] = Array(repeating: (nil, -60), count: 100) + Array(repeating: (-20, -38), count: 200)
    let d = decide(frames, gate: &gate)
    XCTAssertFalse(d[..<95].contains(true), "silence before it")
    XCTAssertTrue(d[100..<300].allSatisfy { $0 }, "all of it, from its start")
  }

  /// A short sound that's most of what the microphone hears (a word from the other side: "Yeah") is cleaned too, or
  /// it would be taken for the user's.
  func testAShortSoundTheMicrophoneHearsAloneIsCleaned() {
    var gate = EchoGate()
    let frames: [(Double?, Double?)] = Array(repeating: (nil, -70), count: 100)
      + Array(repeating: (-20, -36), count: 30) + Array(repeating: (nil, -70), count: 100)
    let d = decide(frames, gate: &gate)
    XCTAssertTrue(d[100..<130].allSatisfy { $0 })
  }

  /// With headphones nothing of the speakers reaches the microphone: once that's learned, nothing's taken out.
  func testWithHeadphonesNothingIsTakenOutOnceLearned() {
    var gate = EchoGate()
    let frames: [(Double?, Double?)] = Array(repeating: (-20, -75), count: 300) + Array(repeating: (-20, -35), count: 300)
    let d = decide(frames, gate: &gate)
    XCTAssertGreaterThan(gate.coupling, 40)
    XCTAssertFalse(d[400...].contains(true), "the user talking, the speakers playing into headphones")
  }
}
