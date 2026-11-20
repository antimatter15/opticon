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
  /// 16 kHz AAC with the right length; deleting a range removes the files overlapping it.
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
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "aac" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    let names = files.map(\.lastPathComponent)
    // Named by the first decoded sample, the encoder's delay before the first captured one.
    func name(_ t: Date) -> String { "\(Int64(((t.timeIntervalSince1970 - AudioArchive.encoderDelay) * 1000).rounded()))-microphone.aac" }
    let firstName = name(t0), secondName = name(t0.addingTimeInterval(10))
    XCTAssertTrue(names.contains(firstName), "\(names)")
    XCTAssertTrue(names.contains(secondName), "\(names)")
    let first = try AVAudioFile(forReading: files.first { $0.lastPathComponent == firstName }!)
    XCTAssertEqual(first.fileFormat.sampleRate, 16000)
    XCTAssertEqual(first.fileFormat.streamDescription.pointee.mFormatID, kAudioFormatMPEG4AAC)
    // The encoder's delay first, then the audio, padded out to a whole packet (1024 samples).
    XCTAssertEqual(Double(first.length) / first.fileFormat.sampleRate - AudioArchive.encoderDelay, 2, accuracy: 0.07)
    XCTAssertEqual(AudioArchive.parse("1762375471123-system.aac")?.source, .system)
    XCTAssertEqual(AudioArchive.parse("1762375471123-system.caf")?.source, .system, "older lossless files")
    XCTAssertEqual(AudioArchive.parse("1762375471123-system.caf")?.start ?? 0, 1_762_375_471.123, accuracy: 0.0001)

    // Discarding drops only the audio still held back; what was written stays.
    let recent = Date()
    archive.append(tone(seconds: 1), at: recent)
    archive.discard()
    archive.waitUntilWritten()
    let afterDiscard = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
      .compactMap { ($0 as? URL)?.lastPathComponent }.filter { $0.hasSuffix(".aac") }
    XCTAssertEqual(afterDiscard.count, 2, "\(afterDiscard)")

    // (Finder's .DS_Store beside the day folders, as when the folder has been opened in Finder: not a folder to look in.)
    FileManager.default.createFile(atPath: AudioArchive.folder(in: storage).appendingPathComponent(".DS_Store").path, contents: Data([0]))
    try AudioArchive.delete(from: t0.timeIntervalSince1970 + 9, to: t0.timeIntervalSince1970 + 10.5, in: storage)
    let left = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
      .compactMap { ($0 as? URL)?.lastPathComponent }.filter { $0.hasSuffix(".aac") }
    XCTAssertTrue(left.contains(firstName), "the first file ends before the range")
    XCTAssertFalse(left.contains(secondName), "overlaps the range")
  }

  /// A click captured at a known moment decodes at the sample the file's name puts it at: the name
  /// allows for the encoder's delay, and going from 48 kHz to 16 kHz doesn't shift it.
  func testFileNameLinesUpWithDecodedSamples() throws {
    let storage = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: storage) }
    let folder = AudioArchive.folder(in: storage)
    let archive = AudioArchive(source: .system) { folder }
    let rate = 48000.0
    let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(2 * rate))!
    b.frameLength = b.frameCapacity
    for i in 0..<Int(b.frameLength) { b.floatChannelData![0][i] = 0 }
    let click = Int(0.75 * rate)
    for i in click..<click + 48 { b.floatChannelData![0][i] = i % 2 == 0 ? 0.8 : -0.8 }
    let t0 = Date(timeIntervalSince1970: 1_762_375_471.5)
    archive.append(b, at: t0)
    archive.close()
    archive.waitUntilWritten()

    let url = try XCTUnwrap(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
      .compactMap { $0 as? URL }.first { $0.pathExtension == "aac" })
    let start = try XCTUnwrap(AudioArchive.parse(url.lastPathComponent)).start
    let file = try AVAudioFile(forReading: url)
    let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buf)
    let samples = UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength))
    let peak = samples.indices.max { abs(samples[$0]) < abs(samples[$1]) }!
    let decodedAt = start + Double(peak) / file.processingFormat.sampleRate
    XCTAssertEqual(decodedAt, t0.timeIntervalSince1970 + 0.75 + 0.0005, accuracy: 0.003)
  }
}
