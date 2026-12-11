import AVFoundation
import XCTest
@testable import Opticon

final class CaptionTests: XCTestCase {
  /// Words become lines: a new line after a pause, after a sentence once the line has some length,
  /// or when it gets long.
  /// Off unless turned on by hand: a fresh install never captures audio.
  func testCaptionsAreOffByDefault() {
    let d = UserDefaults(suiteName: "opticon-test-\(UUID())")!
    XCTAssertFalse(d.bool(forKey: "captureAudio"))
    XCTAssertFalse(d.bool(forKey: "captureMeetingAudio"))
  }

  func testWordsGroupIntoLines() {
    let words: [(text: String, start: TimeInterval, duration: TimeInterval)] = [
      ("Welcome", 0.0, 0.4), ("back", 0.45, 0.3), ("to", 0.8, 0.1), ("the", 0.95, 0.1), ("show", 1.1, 0.3),
      ("and", 1.45, 0.2), ("today", 1.7, 0.4), ("we", 2.15, 0.1), ("talk", 2.3, 0.3), ("markets.", 2.65, 0.5),
      ("First", 3.2, 0.3), ("question.", 3.55, 0.4),
      ("After", 5.5, 0.3), ("a", 5.85, 0.1), ("pause.", 6.0, 0.4),  // 1.55 s gap
    ]
    let lines = CaptionTranscriber.lines(from: words, startingAt: 1000)
    XCTAssertEqual(lines.map(\.text), ["Welcome back to the show and today we talk markets.", "First question.", "After a pause."])
    XCTAssertEqual(lines[0].start, 1000)
    XCTAssertEqual(lines[0].end, 1003.15, accuracy: 0.001)
    XCTAssertEqual(lines[2].start, 1005.5)
  }

  /// Continuous narration (no pauses) that runs past the line limit is split at a comma, not
  /// mid-phrase; a sentence end closes a line.
  func testLongLinesSplitAtNaturalPlaces() {
    // ~0.4 s per word, no pauses: "the earliest versions used calcium or magnesium metal as one electrode, and either
    // tungsten trioxide or vanadium pentoxide as the other electrode which already is objectively weird."
    let text = "the earliest versions used calcium or magnesium metal as one electrode, and either tungsten trioxide or vanadium pentoxide as the other electrode which already is objectively weird."
    var t = 0.0
    let words: [CaptionTranscriber.Word] = text.split(separator: " ").map { w in
      defer { t += 0.4 }
      return (String(w), t, 0.38)
    }
    let lines = CaptionTranscriber.lines(from: words, startingAt: 0)
    XCTAssertEqual(lines.map(\.text), [
      "the earliest versions used calcium or magnesium metal as one electrode,",
      "and either tungsten trioxide or vanadium pentoxide as the other electrode which already is objectively weird.",
    ])
    XCTAssertTrue(lines.allSatisfy { $0.end - $0.start <= 10.5 })
  }

  /// The background level follows the sound by how long it lasts, not by how many buffers it comes in:
  /// two seconds of steady sound in 10 ms buffers (the system tap's) raise it as far as in 100 ms ones.
  func testBackgroundLevelGoesByTimeNotBuffers() {
    XCTAssertEqual(CaptionTranscriber.noiseFloor(0.002, level: 0.1, seconds: 0.1), 0.002 * 0.995 + 0.1 * 0.005, accuracy: 1e-7)
    XCTAssertEqual(CaptionTranscriber.noiseFloor(0.1, level: 0.002, seconds: 0.1), 0.1 * 0.5 + 0.002 * 0.5, accuracy: 1e-7)
    var coarse: Float = 0.002, fine: Float = 0.002
    for _ in 0..<20 { coarse = CaptionTranscriber.noiseFloor(coarse, level: 0.1, seconds: 0.1) }
    for _ in 0..<200 { fine = CaptionTranscriber.noiseFloor(fine, level: 0.1, seconds: 0.01) }
    XCTAssertEqual(coarse, fine, accuracy: 1e-4)
    // Still sound after those two seconds (counted per buffer, the 10 ms ones had it as silence by then).
    XCTAssertGreaterThan(0.1, CaptionTranscriber.speechThreshold(noiseFloor: fine))
  }

  func testQuietMicrophoneSpeechCountsAsSound() {
    // Whispering into a quiet microphone (DJI Mic 3): about 0.001 over a room at 0.0004.
    let floor: Float = 0.0004
    XCTAssertGreaterThanOrEqual(0.0012, CaptionTranscriber.speechThreshold(noiseFloor: floor, source: .microphone))
    XCTAssertLessThan(0.0005, CaptionTranscriber.speechThreshold(noiseFloor: floor, source: .microphone), "the room itself")
    XCTAssertLessThan(0.0012, CaptionTranscriber.speechThreshold(noiseFloor: floor, source: .system), "unchanged for the Mac's sound")
  }

  /// With room noise on the microphone (above the fixed silence level), pauses still end a chunk.
  func testNoisyMicrophoneStillFindsPauses() throws {
    let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false))
    func buffer(level: Float) -> AVAudioPCMBuffer {
      let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
      b.frameLength = 4800  // 0.1 s
      let p = b.floatChannelData![0]
      for i in 0..<4800 { p[i] = level * (i % 2 == 0 ? 1 : -1) }  // RMS = level
      return b
    }
    let t = CaptionTranscriber(source: .microphone)
    let start = Date()
    var time = 0.0
    func feed(_ level: Float, seconds: Double) {
      for _ in 0..<Int(seconds * 10) {
        t.append(buffer(level: level), at: start.addingTimeInterval(time))
        time += 0.1
      }
    }
    feed(0.01, seconds: 3)     // room noise, well above the fixed 0.004
    feed(0.15, seconds: 2)     // speech
    feed(0.01, seconds: 2)     // back to room noise: a pause
    // The chunk ended at the pause (sent to recognition), rather than running on to the 50 s limit.
    let ended = expectation(description: "chunk")
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { ended.fulfill() }
    wait(for: [ended], timeout: 2)
    XCTAssertEqual(t.readStats().chunks, 1)
  }

  func testCaptionsAreStoredAndDeletedWithTheirTime() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-captions-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    db.addCaptions([Caption(start: 100, end: 103, text: "first line"),
                    Caption(start: 200, end: 204, text: "second line", source: .microphone)])
    XCTAssertEqual(db.captions(from: 0, to: 1000).map(\.text), ["first line", "second line"])
    XCTAssertEqual(db.captions(from: 0, to: 1000).map(\.source), [.system, .microphone])
    XCTAssertEqual(db.captions(from: 102, to: 150).map(\.text), ["first line"], "overlap counts")
    _ = try RecordingEditor.deleteRange(Date(timeIntervalSince1970: 150)...Date(timeIntervalSince1970: 250), folder: folder, db: db)
    XCTAssertEqual(db.captions(from: 0, to: 1000).map(\.text), ["first line"])
  }

  /// The apps a line came from are kept with it, unknown stays unknown, and merged lines take in both lines' apps.
  func testCaptionAppsAreStoredAndMerged() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-caption-apps-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    db.addCaptions([Caption(start: 100, end: 103, text: "played", apps: ["com.spotify.client", "com.google.Chrome"]),
                    Caption(start: 200, end: 204, text: "said", source: .microphone, apps: ["us.zoom.xos"]),
                    Caption(start: 300, end: 304, text: "unknown"),
                    Caption(start: 400, end: 404, text: "nothing noted", apps: [])])
    XCTAssertEqual(db.captions(from: 0, to: 1000).map(\.apps), [["com.spotify.client", "com.google.Chrome"], ["us.zoom.xos"], nil, nil])
    let merged = Caption.mergedBySpeaker([Caption(start: 0, end: 1, text: "a", speaker: 1, apps: ["x", "y"]),
                                          Caption(start: 1.5, end: 2, text: "b", speaker: 1, apps: ["y", "z"])])
    XCTAssertEqual(merged.map(\.apps), [["x", "y", "z"]])
  }

  /// A transcript in its own window loads the day's lines without any recordings, and takes in lines
  /// stored after it opened.
  @MainActor
  func testStandaloneTranscriptTakesInNewLines() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-popout-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    // (A minute into today at the earliest, so the lines aren't split by midnight.)
    let now = max(Date().timeIntervalSince1970, Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 + 60)
    db.addCaptions([Caption(start: now - 40, end: now - 37, text: "first line"),
                    Caption(start: now - 30, end: now - 27, text: "second line", source: .microphone)])
    let model = PlaybackModel()
    model.database = db
    model.loadStandaloneTranscript(around: now - 40)
    func wait(_ done: () -> Bool) async {
      for _ in 0..<100 where !done() { try? await Task.sleep(nanoseconds: 20_000_000) }
    }
    await wait { model.transcriptTime != nil }
    XCTAssertTrue(model.isStandalone)
    XCTAssertEqual(model.transcriptLines.map(\.text), ["first line", "second line"])

    db.addCaptions([Caption(start: now - 10, end: now - 8, text: "just said")])
    model.captionsAdded()
    await wait { model.transcriptLines.count == 3 }
    XCTAssertEqual(model.transcriptLines.last?.text, "just said")

    // What's being said right now shows at the end, until its finished line is stored in its place.
    model.liveCaptions = [Caption(start: now - 4, end: now - 2, text: "being said", source: .microphone, isLive: true)]
    XCTAssertEqual(model.transcriptLines.last?.text, "being said")
    XCTAssertEqual(model.transcriptLines.last?.isLive, true)
    db.addCaptions([Caption(start: now - 4, end: now - 1, text: "was said", source: .microphone)])
    model.captionsAdded()
    await wait { model.transcriptLines.last?.text == "was said" }
    XCTAssertEqual(model.transcriptLines.map(\.text), ["first line", "second line", "just said", "was said"], "the live line is gone once it's stored")

    // Live lines are only worked out while a transcript is open.
    XCTAssertFalse(LiveCaptions.shared.hasViewers)
    LiveCaptions.shared.set([Caption(start: now, end: now + 1, text: "nobody watching", isLive: true)], for: .system)
    XCTAssertTrue(LiveCaptions.shared.lines.isEmpty)
    LiveCaptions.shared.viewerAppeared()
    LiveCaptions.shared.set([Caption(start: now, end: now + 1, text: "watching", isLive: true)], for: .system)
    XCTAssertEqual(LiveCaptions.shared.lines.map(\.text), ["watching"])
    LiveCaptions.shared.viewerGone()
    XCTAssertTrue(LiveCaptions.shared.lines.isEmpty)
  }

  /// Search finds words that were said, pointing at the frame on screen at the time.
  func testSearchFindsCaptions() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-capsearch-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let seg = "2026-11-05/15-00-00.mp4"
    for i in 0..<5 {
      let id = try XCTUnwrap(db.insertFrame(segmentPath: seg, segmentStart: 1000, index: i, time: 1000 + Double(i) * 2,
                                            context: AppContext(app: "Google Chrome", window: "Podcast")))
      db.setText(frameID: id, boxes: [.init(text: "Episode 42", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.03))])
    }
    db.addCaptions([Caption(start: 1003, end: 1006, text: "Interest rates will probably stay high this year.")])
    let hits = db.search("interest rates")
    XCTAssertEqual(hits.count, 1)
    XCTAssertTrue(hits[0].fromCaption)
    XCTAssertEqual(hits[0].app, "Google Chrome")
    XCTAssertEqual(hits[0].frameIndex, 2, "the frame on screen when it was said (t = 1004, nearest to 1003)")
    XCTAssertTrue(hits[0].snippet.contains("[Interest] [rates]"))
    XCTAssertFalse(db.matchingRanges("interest rates").isEmpty)
    // Deleting captions takes them out of search too.
    db.deleteCaptions(from: 0, to: 2000)
    XCTAssertTrue(db.search("interest rates").isEmpty)
  }

  /// Real on-device speech recognition on spoken audio made with `say`. Opt in (it needs Speech
  /// Recognition access for the test runner): OPTICON_STT=1 swift test --filter CaptionTests
  func testTranscribesSpeech() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_STT"] == "1" else { throw XCTSkip("set OPTICON_STT=1") }
    let auth = expectation(description: "auth")
    var authorized = false
    CaptionTranscriber.requestAuthorization { ok in
      authorized = ok
      auth.fulfill()
    }
    wait(for: [auth], timeout: 30)
    try XCTSkipUnless(authorized, "Speech Recognition access isn't granted to the test runner")

    let url = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-say-\(UUID()).aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = ["-o", url.path, "Bill Ackman on opportunities in the market. The economy is doing well this year."]
    try say.run()
    say.waitUntilExit()

    let file = try AVAudioFile(forReading: url)
    let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: file.processingFormat.sampleRate,
                                             channels: 1, interleaved: false))
    let t = CaptionTranscriber()
    let got = expectation(description: "captions")
    var lines: [Caption] = []
    t.onCaptions = { l in
      lines += l
      got.fulfill()
    }
    // With a transcript open, what's been said so far comes through before the chunk is finished.
    let liveLock = NSLock()
    var live: [[Caption]] = []
    t.wantsLive = { true }
    t.onLive = { l in liveLock.withLock { live.append(l) } }
    let start = Date()
    var offset = 0.0
    var paused = false
    while file.framePosition < file.length {
      let b = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
      try file.read(into: b)
      t.append(b, at: start.addingTimeInterval(offset))
      offset += Double(b.frameLength) / format.sampleRate
      // (The audio goes in far faster than it's spoken: partway through, let the look at the chunk so
      // far come back, as it would have by then in real time.)
      if !paused, offset > 2.5 {
        paused = true
        t.waitUntilDone()
        t.waitUntilDone()
      }
    }
    t.flush()
    wait(for: [got], timeout: 60)
    let text = lines.map(\.text).joined(separator: " ").lowercased()
    print("CAPTIONS:", lines.map(\.text))
    XCTAssertTrue(text.contains("opportunities"), text)
    XCTAssertTrue(text.contains("market"), text)
    let previews = liveLock.withLock { live }
    print("LIVE:", previews.map { $0.map(\.text) })
    XCTAssertFalse(previews.isEmpty, "at least one look at the chunk while it was still being collected")
    XCTAssertTrue(previews.flatMap { $0 }.allSatisfy(\.isLive))
  }
}

/// End to end on this Mac: plays spoken audio and captures it with the system audio tap into
/// captions. Opt in (needs audio-recording and speech access for the test runner, and plays sound):
/// OPTICON_TAP=1 swift test --filter SystemAudioTapTests
final class SystemAudioTapTests: XCTestCase {
  func testTapCapturesWhatPlays() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_TAP"] == "1" else { throw XCTSkip("set OPTICON_TAP=1") }
    guard #available(macOS 14.2, *) else { throw XCTSkip("needs macOS 14.2") }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-tap-\(UUID()).aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = ["-o", url.path, "Testing captions from the system audio tap. Quarterly results look strong."]
    try say.run()
    say.waitUntilExit()

    let capture = SystemAudioCapture()
    let transcriber = CaptionTranscriber()
    var loudest: Float = 0
    let lock = NSLock()
    var described = false
    capture.onBuffer = { b, t in
      lock.withLock {
        if !described { print("TAP format:", b.format, "frames:", b.frameLength); described = true }
        loudest = max(loudest, CaptionTranscriber.rms(b))
      }
      transcriber.append(b, at: t)
    }
    var lines: [Caption] = []
    let got = expectation(description: "captions")
    got.assertForOverFulfill = false
    transcriber.onCaptions = { l in
      lock.withLock { lines += l }
      got.fulfill()
    }
    try capture.start(excludingPIDs: [])
    let play = Process()
    play.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
    play.arguments = [url.path]
    try play.run()
    play.waitUntilExit()
    Thread.sleep(forTimeInterval: 1.5)
    capture.stop()
    transcriber.flush()
    wait(for: [got], timeout: 60)
    print("TAP loudest RMS:", loudest, "CAPTIONS:", lines.map(\.text))
    XCTAssertGreaterThan(loudest, CaptionTranscriber.silenceLevel)
    XCTAssertTrue(lines.map(\.text).joined(separator: " ").lowercased().contains("caption"))
  }
}

/// Listens to the system audio for a few seconds without playing anything and prints how loud it
/// was (diagnostics). Opt in: OPTICON_TAP_PROBE=1 swift test --filter SystemAudioProbe
final class SystemAudioProbe: XCTestCase {
  func testListen() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_TAP_PROBE"] == "1" else { throw XCTSkip("set OPTICON_TAP_PROBE=1") }
    guard #available(macOS 14.2, *) else { throw XCTSkip("needs macOS 14.2") }
    let capture = SystemAudioCapture()
    let lock = NSLock()
    var loudest: Float = 0, buffers = 0, loud = 0
    capture.onBuffer = { b, _ in
      let r = CaptionTranscriber.rms(b)
      lock.withLock {
        buffers += 1
        loudest = max(loudest, r)
        if r >= CaptionTranscriber.silenceLevel { loud += 1 }
      }
    }
    try capture.start(excludingPIDs: [])
    Thread.sleep(forTimeInterval: 6)
    capture.stop()
    print("PROBE buffers:", buffers, "loud buffers:", loud, "loudest RMS:", loudest)
  }
}

/// Two transcribers at once (system audio + microphone during a call) in one process: do both get
/// results? Opt in: OPTICON_STT=1 swift test --filter ConcurrentTranscriberTests
final class ConcurrentTranscriberTests: XCTestCase {
  func testTwoAtOnce() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_STT"] == "1" else { throw XCTSkip("set OPTICON_STT=1") }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-two-\(UUID()).aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = ["-o", url.path, "This is an Opticon caption test. Everything is working."]
    try say.run()
    say.waitUntilExit()
    let file = try AVAudioFile(forReading: url)
    let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: file.processingFormat.sampleRate,
                                             channels: 1, interleaved: false))
    var buffers: [AVAudioPCMBuffer] = []
    while file.framePosition < file.length {
      let b = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
      try file.read(into: b)
      buffers.append(b)
    }
    let a = CaptionTranscriber(source: .system), b = CaptionTranscriber(source: .microphone)
    let lock = NSLock()
    var got: [Caption.Source: [String]] = [:]
    let done = expectation(description: "both")
    done.expectedFulfillmentCount = 2
    done.assertForOverFulfill = false
    for t in [a, b] {
      t.onCaptions = { lines in
        lock.withLock { got[lines[0].source, default: []] += lines.map(\.text) }
        done.fulfill()
      }
    }
    let start = Date()
    for (i, buf) in buffers.enumerated() {
      let at = start.addingTimeInterval(Double(i) * 0.1)
      a.append(buf, at: at)
      b.append(buf, at: at)
    }
    a.flush()
    b.flush()
    wait(for: [done], timeout: 60)
    print("TWO system:", got[.system] ?? [], "microphone:", got[.microphone] ?? [])
    XCTAssertEqual(got[.system]?.joined(separator: " "), "This is an Opticon caption test. Everything is working.")
    XCTAssertEqual(got[.microphone]?.joined(separator: " "), "This is an Opticon caption test. Everything is working.")
  }
}

final class CaptionMergeTests: XCTestCase {
  private func voice(_ i: Int) -> [Float] {
    var v = [Float](repeating: 0, count: 256)
    v[i] = 1
    return v
  }

  func testMergesSameSpeakerLines() {
    let a = voice(0), b = voice(1)
    let lines = [
      Caption(start: 0, end: 4, text: "Hello there.", embedding: a),
      Caption(start: 4.5, end: 8, text: "How are you?", embedding: a),
      Caption(start: 8.2, end: 8.6, text: "Yeah", embedding: nil),        // too short for a voice: joins on timing
      Caption(start: 9, end: 12, text: "I'm fine.", embedding: b),         // another voice
      Caption(start: 20, end: 23, text: "Later.", embedding: b),           // long pause
      Caption(start: 23.5, end: 25, text: "Me.", source: .microphone),     // other source
    ]
    let merged = Caption.mergedBySpeaker(lines)
    XCTAssertEqual(merged.map(\.text), ["Hello there. How are you? Yeah", "I'm fine.", "Later.", "Me."])
    XCTAssertEqual(merged[0].start, 0)
    XCTAssertEqual(merged[0].end, 8.6)
  }

  func testMergedLinesStayShort() {
    let lines = (0..<30).map { Caption(start: Double($0) * 4, end: Double($0) * 4 + 3.5, text: "w\($0)", embedding: voice(0)) }
    let merged = Caption.mergedBySpeaker(lines)
    XCTAssertGreaterThan(merged.count, 1)
    XCTAssertTrue(merged.allSatisfy { $0.end - $0.start <= 60 })
    XCTAssertEqual(merged.map(\.text).joined(separator: " "), lines.map(\.text).joined(separator: " "))
  }
}

/// The Mac's audio is measured as it arrives: Bluetooth headphones at 16 kHz while the tap says 48 kHz were taken
/// for audio three times too fast (garbled captions, the archive cut every 0.38 s).
final class RateMeterTests: XCTestCase {
  /// 10 ms buffers of `rate` audio, in real time, for `seconds`, from `start`.
  private func feed(_ m: inout RateMeter, rate: Double, seconds: Double, from start: Double = 100) {
    let frames = Int(rate / 100)
    for i in 0..<Int(seconds * 100) { m.add(frames: frames, at: start + Double(i) / 100) }
  }

  func testAudioAtTheExpectedRateIsLeftAlone() {
    var m = RateMeter(rate: 48000)
    feed(&m, rate: 48000, seconds: 10)
    XCTAssertNil(m.detected)
  }

  func testAudioAtAnotherRateIsDetected() {
    var m = RateMeter(rate: 48000)
    feed(&m, rate: 16000, seconds: 2.5)
    XCTAssertNil(m.detected, "one stretch isn't enough")
    m = RateMeter(rate: 48000)
    feed(&m, rate: 16000, seconds: 6)
    XCTAssertEqual(m.detected, 16000)
    m = RateMeter(rate: 48000)
    feed(&m, rate: 44100, seconds: 6)
    XCTAssertEqual(m.detected, 44100)
  }

  func testGapsAreNotARate() {
    var m = RateMeter(rate: 48000)
    // A second of audio, then nothing for two seconds, over and over: not a lower rate.
    for k in 0..<6 { feed(&m, rate: 48000, seconds: 1, from: 100 + Double(k) * 3) }
    XCTAssertNil(m.detected)
  }
}
