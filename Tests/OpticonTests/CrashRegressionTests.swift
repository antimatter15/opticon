import AVFoundation
import CoreAudio
import Foundation
import SQLite3
import XCTest
@testable import Opticon

final class CrashRegressionTests: XCTestCase {
  private func tempFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-crash-test-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    return folder
  }

  func testMarkdownEmptyLinkBlockDoesNotCrash() {
    let rendered = MarkdownText.attributed("[](https://example.com)\n\nNext paragraph\n\n# [](https://example.com)\n\nAfter heading")
    XCTAssertTrue(rendered.string.contains("Next paragraph"))
    XCTAssertTrue(rendered.string.contains("After heading"))
  }

  func testNonFiniteNumbersRejectedInAgentAnswerAndDeepLink() {
    XCTAssertNil(AgentAnswer.time("inf"))
    XCTAssertNil(AgentAnswer.time("nan"))
    XCTAssertNil(AgentAnswer.time(Double.infinity))
    XCTAssertNil(AgentAnswer.time(Double.nan))
    XCTAssertNil(OpticonLink.parse(URL(string: "opticon://playback?t=inf")!))
    XCTAssertNil(OpticonLink.parse(URL(string: "opticon://playback?t=nan")!))

    let link = OpticonLink.parse(URL(string: "opticon://playback?t=1760000000&crop=inf,0,0.5,0.5")!)
    XCTAssertNotNil(link)
    XCTAssertNil(link?.region)

    let answer = AgentAnswer.parse(#"{"blocks":[{"type":"pie","title":"T","data":[{"label":"A","value":"inf"},{"label":"B","value":"nan"},{"label":"C","value":10}]}]}"#)
    if case .pie(_, _, let data) = answer.blocks.first {
      XCTAssertEqual(data.map(\.label), ["C"])
    } else {
      XCTFail("Expected pie chart block with only finite datum")
    }
  }

  func testReadOnlyMissingDatabaseDoesNotDoubleClose() throws {
    let folder = try tempFolder()
    for _ in 0..<20 {
      XCTAssertNil(TextDatabase.readOnly(folder: folder))
    }
  }

  func testConcurrentAgentIndexOpensDoNotTriggerExclusivityCrash() throws {
    let folder = try tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    _ = db.insertFrame(segmentPath: "2026-11-01/00-00-00.mp4", segmentStart: 1000, index: 0, time: 1000, context: nil)
    let group = DispatchGroup()
    let ok = NSLock()
    var successes = 0
    for _ in 0..<16 {
      group.enter()
      DispatchQueue.global(qos: .userInitiated).async {
        defer { group.leave() }
        if let idx = AgentIndex(folder: folder.path),
          (try? idx.run("SELECT count(*) FROM frames")) != nil
        {
          ok.withLock { successes += 1 }
        }
      }
    }
    group.wait()
    XCTAssertEqual(successes, 16)
  }

  func testTileOCREngineReadingOrderStrictWeakOrdering() {
    var boxes: [TextDatabase.TextBox] = []
    for i in 0..<60 {
      boxes.append(.init(text: "b\(i)", rect: CGRect(x: Double(60 - i) * 0.01, y: Double(i) * 0.004, width: 0.05, height: 0.01)))
    }
    let ordered = TileOCREngine.readingOrder(boxes)
    XCTAssertEqual(ordered.count, boxes.count)
    XCTAssertEqual(Set(ordered.map(\.text)), Set(boxes.map(\.text)))
  }

  func testAXStoreNullOrEmptyBlobDoesNotCrash() throws {
    let folder = try tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let id = try XCTUnwrap(db.insertFrame(segmentPath: "seg.mp4", segmentStart: 100, index: 0, time: 100, context: nil))
    var handle: OpaquePointer?
    let axPath = FileManager.default.fileExists(atPath: folder.appendingPathComponent("opticon-recent.sqlite").path)
      ? folder.appendingPathComponent("opticon-recent.sqlite").path
      : folder.appendingPathComponent("opticon.sqlite").path
    XCTAssertEqual(sqlite3_open(axPath, &handle), SQLITE_OK)
    defer { sqlite3_close(handle) }
    XCTAssertEqual(sqlite3_exec(handle, "INSERT OR REPLACE INTO frame_ax(frame_id, items) VALUES (\(id), X'')", nil, nil, nil), SQLITE_OK)
    XCTAssertTrue(db.keptAXText(frameID: id).isEmpty)
  }

  func testPackStoreTruncatedAndCorruptBlobsDoNotCrash() {
    // Unterminated varints (high bit set on every byte) and huge counts
    let badInputs: [[UInt8]] = [
      [0xff],
      [0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff],
      [0x05, 0x7f, 0x41],
      [0x01, 0x01, 0x41, 0x7f],
      [0x7f, 0x7f, 0x7f],
    ]
    for bad in badInputs {
      _ = PackStore.unpack(bad)
      _ = PackStore.placedBoxes(in: bad, at: 0)
      _ = PackStore.decode(boxes: bad)
      _ = PackStore.decode(boxes: bad, against: [])
      _ = PackStore.decode(frame: bad)
      var texts = PackStore.Texts()
      _ = PackStore.decode(numbered: bad, &texts)
      _ = PackStore.decode(numbered: bad, against: [], &texts)
      _ = PackStore.Parts(bad)
      let runs = PackStore.Runs.Table(bad)
      _ = runs.runs(of: 0) { _, _ in }
      runs.runs(ofSorted: [0, 1]) { _, _, _, _ in }
      _ = runs.all()
      bad.withUnsafeBytes { raw in
        _ = PackStore.plain(raw)
        _ = PackStore.TextChunks.Chunk(raw)
      }
      bad.withUnsafeBufferPointer { buf in
        _ = PackStore.times(buf, frames: 10)
      }
    }
    XCTAssertTrue(PackStore.decompress([1, 2, 3], -5, raw: 10).isEmpty)

    // Negative sighting length / out-of-order f0 in Writer.varint / seal must not trap
    let badSighting = PackStore.Sighting(line: 0, f0: 0, n: -3, x: 0, y: 0, w: 0, h: 0)
    let sealed = PackStore.seal(times: [100.0], lines: [(text: "hello", sightings: [badSighting])])
    XCTAssertFalse(sealed.bytes.isEmpty)
  }

  func testRedactionIBANAndConcurrentPIIDoNotCrash() {
    XCTAssertFalse(SecretPatterns.isIBAN("de89370400440532013000")) // lowercase
    XCTAssertFalse(SecretPatterns.isIBAN("ÜÜ89370400440532013000")) // non-ASCII

    let group = DispatchGroup()
    for i in 0..<12 {
      group.enter()
      DispatchQueue.global(qos: .userInitiated).async {
        defer { group.leave() }
        for j in 0..<25 {
          _ = SecretPatterns.ranges(in: "Visit 1600 Amphitheatre Parkway, Mountain View, CA 94043 (#\(i)-\(j))", kinds: .pii)
        }
      }
    }
    group.wait()
  }

  func testSegmentWriterRejectsZeroDimensions() throws {
    let url = try tempFolder().appendingPathComponent("zero.mp4")
    XCTAssertNil(SegmentWriter(url: url, width: 0, height: 100))
    XCTAssertNil(SegmentWriter(url: url, width: 100, height: 0))
    XCTAssertNil(SegmentWriter(url: url, width: -2, height: -2))
  }

  func testMP4TimingRejectsMalformedBoxesWithoutCrashing() throws {
    let folder = try tempFolder()
    func box(_ type: String, _ body: [UInt8]) -> [UInt8] {
      let size = UInt32(8 + body.count).bigEndian
      var out = withUnsafeBytes(of: size) { Array($0) }
      out.append(contentsOf: type.utf8)
      out.append(contentsOf: body)
      return out
    }
    // 1. Oversized 64-bit box size at top level (previously trapped Int(UInt64.max))
    var hugeTop: [UInt8] = [0, 0, 0, 1] + Array("moov".utf8) + Array(repeating: 0xff, count: 8)
    let f1 = folder.appendingPathComponent("huge64.mp4")
    try Data(hugeTop).write(to: f1)
    XCTAssertThrowsError(try MP4Timing.setFrameRate(of: f1, to: 15))
    hugeTop.removeAll()

    // 2. Truncated mvhd inside moov
    let truncMoov = box("moov", box("mvhd", [0, 0, 0, 0]) + box("trak", []))
    let f2 = folder.appendingPathComponent("trunc-mvhd.mp4")
    try Data(truncMoov).write(to: f2)
    XCTAssertThrowsError(try MP4Timing.setFrameRate(of: f2, to: 15))

    // 3. Truncated elst & stts
    let validMvhd = box("mvhd", Array(repeating: 0, count: 20))
    let validTkhd = box("tkhd", Array(repeating: 0, count: 24))
    let badElst = box("edts", box("elst", [1, 0, 0]))
    let trak = box("trak", validTkhd + badElst + box("mdia", []))
    let f3 = folder.appendingPathComponent("trunc-elst.mp4")
    try Data(box("moov", validMvhd + trak)).write(to: f3)
    XCTAssertThrowsError(try MP4Timing.setFrameRate(of: f3, to: 15))
  }

  func testPointedSplitBackwardTimestampsDoNotCrash() {
    let samples = [
      PointedSplit.Sample(time: 1000.0, x: 10, y: 10),
      PointedSplit.Sample(time: 999.0, x: 50, y: 50),
      PointedSplit.Sample(time: 1002.0, x: 100, y: 100),
    ]
    _ = PointedSplit.gestures(in: samples)
  }

  func testSpeakerDiarizerNonFiniteRangeAndMisalignedDataDoNotCrash() {
    let res = SpeakerDiarizer.Result(voices: [[1, 0]], activity: [[1.0], [0.5]], evidence: [2])
    XCTAssertNil(res.speaker(from: .nan, to: 1.0))
    XCTAssertNil(res.speaker(from: 0.0, to: .infinity))
    XCTAssertNil(res.speaker(from: -.infinity, to: .nan))

    let raw = SpeakerDiarizer.data([Float](repeating: 0.25, count: SpeakerDiarizer.dimensions))
    var padded = Data([0xAA])
    padded.append(raw)
    let misaligned = padded.subdata(in: 1..<padded.count)
    let vec = SpeakerDiarizer.vector(misaligned)
    XCTAssertEqual(vec?.count, SpeakerDiarizer.dimensions)
    XCTAssertEqual(vec?.first ?? -1, 0.25, accuracy: 0.0001)
  }

  func testMicrophoneDeinterleavedAndInterleavedRMSDoNotCrash() throws {
    let fmt = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
    let asbd = AudioStreamBasicDescription(
      mSampleRate: 48_000,
      mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsNonInterleaved,
      mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
      mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
    )
    var ch0 = [Float](repeating: 0.5, count: 64)
    var ch1 = [Float](repeating: 0.5, count: 4) // smaller than ch0!
    let listPtr = AudioBufferList.allocate(maximumBuffers: 2)
    defer { free(listPtr.unsafeMutablePointer) }
    ch0.withUnsafeMutableBytes { b0 in
      ch1.withUnsafeMutableBytes { b1 in
        listPtr[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(b0.count), mData: b0.baseAddress)
        listPtr[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(b1.count), mData: b1.baseAddress)
        XCTAssertNil(MicrophoneCapture.deinterleaved(listPtr.unsafePointer, from: asbd, to: fmt))
      }
    }

    let interleavedFmt = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: true))
    let buf = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: interleavedFmt, frameCapacity: 16))
    buf.frameLength = 16
    if let p = buf.floatChannelData?[0] {
      for i in 0..<32 { p[i] = 0.5 }
    }
    XCTAssertEqual(CaptionTranscriber.rms(buf), 0.5, accuracy: 0.001)
  }

  func testScriptRuntimeExecBrokenPipeDoesNotCrash() {
    let code = """
      const r = require('child_process').spawnSync('true', [], { input: 'a'.repeat(256 * 1024) });
      console.log('status=' + r.status);
      """
    var out = ""
    let status = ScriptRuntime.run(code, name: "pipe-test.js", output: { out += $0 }, errors: { _ in })
    XCTAssertEqual(status, 0)
    XCTAssertTrue(out.contains("status=0"))
  }
}
