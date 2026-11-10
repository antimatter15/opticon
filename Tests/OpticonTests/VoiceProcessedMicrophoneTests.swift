import XCTest
@testable import Opticon

final class VoiceProcessedMicrophoneTests: XCTestCase {
  private func frame(_ samples: [Float], rate: Double = 48000, time: Double = 1000) -> Data {
    var d = Data()
    var count = UInt32(samples.count), rate = rate, time = time
    withUnsafeBytes(of: &count) { d.append(contentsOf: $0) }
    withUnsafeBytes(of: &rate) { d.append(contentsOf: $0) }
    withUnsafeBytes(of: &time) { d.append(contentsOf: $0) }
    samples.withUnsafeBufferPointer { d.append($0) }
    return d
  }

  func testStreamSplitsFramesHoweverTheyArrive() {
    let a = frame([0.1, 0.2, 0.3]), b = frame([0.5], rate: 16000, time: 1001.5)
    let all = a + b
    // In one piece.
    var s = MicHelperStream()
    XCTAssertEqual(s.append(all), [.init(sampleRate: 48000, time: 1000, samples: [0.1, 0.2, 0.3]),
                                   .init(sampleRate: 16000, time: 1001.5, samples: [0.5])])
    // A byte at a time.
    var t = MicHelperStream()
    var got: [MicHelperStream.Frame] = []
    for byte in all { got += t.append(Data([byte])) }
    XCTAssertEqual(got.count, 2)
    XCTAssertEqual(got.last?.samples, [0.5])
    // Split inside a header and inside the samples.
    var u = MicHelperStream()
    XCTAssertEqual(u.append(all.prefix(7)).count, 0)
    XCTAssertEqual(u.append(all.dropFirst(7).prefix(20)).count, 0)
    XCTAssertEqual(u.append(all.dropFirst(27)).count, 2)
    XCTAssertFalse(u.isCorrupt)
  }

  func testStreamStopsAtGarbage() {
    var s = MicHelperStream()
    XCTAssertEqual(s.append(Data(repeating: 0xFF, count: 64)).count, 0)
    XCTAssertTrue(s.isCorrupt)
    XCTAssertEqual(s.append(frame([0.1])).count, 0)
  }

  /// Voice processing only beside a calling app that uses it, and only when the microphone shows it.
  func testModeFollowsTheCallingApp() {
    func choose(_ current: MicrophoneMode?, vp: Bool, raised: Bool, failed: Bool = false) -> MicrophoneMode {
      MicrophoneMode.choose(current: current, callUsesVoiceProcessing: vp, inputChannelsRaised: raised, failed: failed)
    }
    // FaceTime on the built-in microphone: both signs.
    XCTAssertEqual(choose(nil, vp: true, raised: true), .voiceProcessed)
    XCTAssertEqual(choose(.plain, vp: true, raised: true), .voiceProcessed)
    // AirPods: FaceTime uses voice processing, but the microphone is unchanged (and isn't silenced).
    XCTAssertEqual(choose(nil, vp: true, raised: false), .plain)
    // A calling app that doesn't use it (its microphone could break): never, whatever the channels say.
    XCTAssertEqual(choose(nil, vp: false, raised: true), .plain)
    XCTAssertEqual(choose(.plain, vp: false, raised: false), .plain)
    // Once on, it stays while the app's sign is there (the channel count is then partly Opticon's doing)…
    XCTAssertEqual(choose(.voiceProcessed, vp: true, raised: false), .voiceProcessed)
    // …and goes off as soon as the app stops.
    XCTAssertEqual(choose(.voiceProcessed, vp: false, raised: true), .plain)
    // The helper failed during this call.
    XCTAssertEqual(choose(.voiceProcessed, vp: true, raised: true, failed: true), .plain)
    XCTAssertEqual(choose(nil, vp: true, raised: true, failed: true), .plain)
  }
}
