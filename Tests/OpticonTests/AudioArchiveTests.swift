import AVFoundation
import XCTest
@testable import Opticon

final class AudioArchiveTests: XCTestCase {
  private func tone(seconds: Double, rate: Double = 48000) -> AVAudioPCMBuffer {
    let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    let n = AVAudioFrameCount(seconds * rate)
    let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n)!
    b.frameLength = n
    for i in 0..<Int(n) { b.floatChannelData![0][i] = 0.3 * sin(Float(i) * 0.05) }
    return b
  }

  func testDisabledArchiveDoesNotRetainAudio() {
    let archive = AudioArchive(source: .system) { nil }
    weak var kept: AVAudioPCMBuffer?
    autoreleasepool {
      let buffer = tone(seconds: 0.01)
      kept = buffer
      archive.append(buffer, at: Date())
    }
    archive.waitUntilWritten()
    XCTAssertNil(kept, "disabled archiving must not enqueue or hold audio buffers")
  }

  func testTapCopyOwnsEveryChannelAfterSourceIsReused() throws {
    guard #available(macOS 14.2, *) else { throw XCTSkip("process taps require macOS 14.2") }
    for interleaved in [false, true] {
      let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: interleaved))
      let source = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480))
      source.frameLength = 480
      let buffers = UnsafeMutableAudioBufferListPointer(source.mutableAudioBufferList)
      for (i, b) in buffers.enumerated() { memset(b.mData!, Int32(i + 1), Int(b.mDataByteSize)) }
      let copy = try XCTUnwrap(SystemAudioCapture.copy(source.audioBufferList, format: format))
      XCTAssertEqual(copy.frameLength, 480)
      for b in buffers { memset(b.mData!, 0, Int(b.mDataByteSize)) }
      for (i, b) in UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList).enumerated() {
        let bytes = b.mData!.assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(bytes[0], UInt8(i + 1))
        XCTAssertEqual(bytes[Int(b.mDataByteSize) - 1], UInt8(i + 1))
      }
    }
  }

  func testDisablingArchiveReleasesPreviouslyHeldAudio() {
    let lock = NSLock()
    var enabled = true
    let archive = AudioArchive(source: .system) {
      lock.withLock { enabled ? FileManager.default.temporaryDirectory : nil }
    }
    weak var kept: AVAudioPCMBuffer?
    autoreleasepool {
      let buffer = tone(seconds: 0.01)
      kept = buffer
      archive.append(buffer, at: Date())
    }
    archive.waitUntilWritten()
    XCTAssertNotNil(kept)
    lock.withLock { enabled = false }
    archive.append(tone(seconds: 0.01), at: Date())
    archive.waitUntilWritten()
    XCTAssertNil(kept)
  }

  /// Continuous buffers go in one file named by its first sample; a gap starts a new file; files are
  /// lossless with the right length; deleting a range removes the files overlapping it.
  func testKeepsContinuousFilesAndDeletesByRange() throws {
    let storage = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: storage) }
    let folder = AudioArchive.folder(in: storage)
    let archive = AudioArchive(source: .microphone) { folder }
    let t0 = Date(timeIntervalSince1970: 1_762_375_471.123)
    archive.append(tone(seconds: 1), at: t0)
    archive.append(tone(seconds: 1), at: t0.addingTimeInterval(1.01))  // within drift: same file
    archive.append(tone(seconds: 1), at: t0.addingTimeInterval(10))    // gap: new file
    archive.close()
    archive.waitUntilWritten()

    let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "caf" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    let names = files.map(\.lastPathComponent)
    XCTAssertTrue(names.contains("1762375471123-microphone.caf"), "\(names)")
    XCTAssertTrue(names.contains("1762375481123-microphone.caf"), "\(names)")
    let first = try AVAudioFile(forReading: files.first { $0.lastPathComponent == "1762375471123-microphone.caf" }!)
    XCTAssertEqual(Double(first.length) / first.fileFormat.sampleRate, 2, accuracy: 0.01)
    XCTAssertEqual(AudioArchive.parse("1762375471123-system.caf")?.source, .system)
    XCTAssertEqual(AudioArchive.parse("1762375471123-system.caf")?.start ?? 0, 1_762_375_471.123, accuracy: 0.0001)

    // Discarding drops only the audio still held back; what was written stays.
    let recent = Date()
    archive.append(tone(seconds: 1), at: recent)
    archive.discard()
    archive.waitUntilWritten()
    let afterDiscard = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
      .compactMap { ($0 as? URL)?.lastPathComponent }.filter { $0.hasSuffix(".caf") }
    XCTAssertEqual(afterDiscard.count, 2, "\(afterDiscard)")

    try AudioArchive.delete(from: t0.timeIntervalSince1970 + 9, to: t0.timeIntervalSince1970 + 10.5, in: storage)
    let left = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
      .compactMap { ($0 as? URL)?.lastPathComponent }.filter { $0.hasSuffix(".caf") }
    XCTAssertTrue(left.contains("1762375471123-microphone.caf"), "the first file ends before the range")
    XCTAssertFalse(left.contains("1762375481123-microphone.caf"), "overlaps the range")
  }
}
