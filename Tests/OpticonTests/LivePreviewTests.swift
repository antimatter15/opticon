import AVFoundation
import XCTest
@testable import Opticon

final class LivePreviewTests: XCTestCase {
  func testPrivacyDiscardDropsRecognitionAlreadyInFlight() {
    let started = expectation(description: "recognition started")
    let release = DispatchSemaphore(value: 0)
    let emitted = OSAllocatedCounter()
    let transcriber = CaptionTranscriber(recognition: { _, _, _ in
      started.fulfill()
      _ = release.wait(timeout: .now() + 5)
      return ([("private speech", 0, 1)], .sfSpeechRecognizer)
    })
    transcriber.embedSpeakers = false
    transcriber.onCaptions = { _ in emitted.add() }
    transcriber.append(speech(), at: Date())
    transcriber.flush()
    wait(for: [started], timeout: 2)
    transcriber.discard()
    transcriber.waitUntilCollected()
    release.signal()
    transcriber.waitUntilDone()
    XCTAssertEqual(emitted.value, 0)
  }

  private func speech() -> AVAudioPCMBuffer {
    let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24000)!
    buffer.frameLength = 24000
    for i in 0..<24000 { buffer.floatChannelData![0][i] = i % 2 == 0 ? 0.2 : -0.2 }
    return buffer
  }

  func testFinalChunkSupersedesQueuedPreview() {
    let started = expectation(description: "recognizer occupied")
    let release = DispatchSemaphore(value: 0)
    let blocker = CaptionTranscriber(recognition: { _, _, _ in
      started.fulfill()
      _ = release.wait(timeout: .now() + 5)
      return ([], .sfSpeechRecognizer)
    })
    blocker.embedSpeakers = false
    blocker.append(speech(), at: Date())
    blocker.flush()
    wait(for: [started], timeout: 1)
    let calls = OSAllocatedCounter()
    let final = expectation(description: "final caption preserved")
    let target = CaptionTranscriber(recognition: { _, _, _ in
      calls.add()
      return ([("Hello", 0, 1)], .sfSpeechRecognizer)
    })
    target.embedSpeakers = false
    target.wantsLive = { true }
    target.onCaptions = { lines in
      XCTAssertEqual(lines.map(\.text), ["Hello"])
      final.fulfill()
    }
    target.append(speech(), at: Date())
    target.flush()
    // Wait for collection/flush, without waiting for the occupied recognition queue.
    target.waitUntilCollected()
    release.signal()
    target.waitUntilDone()
    wait(for: [final], timeout: 1)
    XCTAssertEqual(calls.value, 1, "do not recognize a preview whose final is already waiting")
  }
}
