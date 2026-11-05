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

    AudioArchive.delete(from: t0.timeIntervalSince1970 + 9, to: t0.timeIntervalSince1970 + 10.5, in: storage)
    let left = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
      .compactMap { ($0 as? URL)?.lastPathComponent }.filter { $0.hasSuffix(".caf") }
    XCTAssertTrue(left.contains("1762375471123-microphone.caf"), "the first file ends before the range")
    XCTAssertFalse(left.contains("1762375481123-microphone.caf"), "overlaps the range")
  }
}
