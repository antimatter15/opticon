import AVFoundation
import CommonCrypto
import SQLite3
import XCTest
@testable import Opticon

/// Importing a Rewind library: reading its encrypted database, making its 30-frames-a-second videos
/// play at Opticon's 15, and bringing frames, text, contexts and stars into the index.
final class RewindImportTests: XCTestCase {
  private func tempFolder(_ name: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-\(name)-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    return folder
  }

  // MARK: Video timing

  /// A video like Rewind's: `count` frames at 30 a second (20 ticks of 600 each), frame i a flat gray
  /// of `level(i)`, with frame reordering on as theirs have.
  private func writeVideo(_ url: URL, count: Int) throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: 640, AVVideoHeightKey: 360,
      AVVideoCompressionPropertiesKey: [AVVideoAllowFrameReorderingKey: true, AVVideoMaxKeyFrameIntervalKey: 30],
    ])
    input.mediaTimeScale = 600
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
      kCVPixelBufferWidthKey as String: 640, kCVPixelBufferHeightKey as String: 360,
    ])
    writer.add(input)
    XCTAssertTrue(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    for i in 0..<count {
      var buffer: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adaptor.pixelBufferPool), &buffer)
      let pb = try XCTUnwrap(buffer)
      CVPixelBufferLockBaseAddress(pb, [])
      let ctx = try XCTUnwrap(CGContext(data: CVPixelBufferGetBaseAddress(pb), width: 640, height: 360, bitsPerComponent: 8,
                                        bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
      ctx.setFillColor(gray: Self.level(i), alpha: 1)
      ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
      CVPixelBufferUnlockBaseAddress(pb, [])
      while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
      XCTAssertTrue(adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i * 20), timescale: 600)))
    }
    input.markAsFinished()
    let done = expectation(description: "written")
    writer.finishWriting { done.fulfill() }
    wait(for: [done], timeout: 30)
    XCTAssertEqual(writer.status, .completed)
  }

  private static func level(_ frame: Int) -> CGFloat { CGFloat(frame + 1) / 12 }

  /// How bright each of the first `count` frames of `url` is, taking frame i to be at i/`fps` s
  /// (15: where Opticon looks for it). Rewind's chunks have no extension, which AVFoundation won't
  /// open, so one is looked at through a copy that has.
  private func brightness(of url: URL, frames count: Int, fps: Int32 = SegmentFormat.playbackFPS) throws -> [CGFloat] {
    var readable = url
    if url.pathExtension.isEmpty {
      readable = try tempFolder("look").appendingPathComponent("video.mp4")
      try FileManager.default.copyItem(at: url, to: readable)
    }
    let gen = AVAssetImageGenerator(asset: AVURLAsset(url: readable))
    gen.requestedTimeToleranceBefore = .zero
    gen.requestedTimeToleranceAfter = .zero
    return try (0..<count).map { index in
      let image = try gen.copyCGImage(at: CMTime(value: CMTimeValue(index), timescale: fps), actualTime: nil)
      var pixel = [UInt8](repeating: 0, count: 4)
      let ctx = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      return CGFloat(pixel[0]) / 255
    }
  }

  /// `shown` (frames as Opticon finds them) are the frames `original` held, in order, each one
  /// plainly a different frame from the next.
  private func assertSameFrames(_ shown: [CGFloat], as original: [CGFloat], file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(shown.count, original.count, file: file, line: line)
    for (i, (a, b)) in zip(shown, original).enumerated() {
      XCTAssertEqual(a, b, accuracy: 0.01, "frame \(i)", file: file, line: line)
      if i > 0 { XCTAssertGreaterThan(b - original[i - 1], 0.04, "frames \(i - 1) and \(i) can be told apart", file: file, line: line) }
    }
  }

  func testRetimingPutsEachFrameWhereOpticonLooksForIt() throws {
    let url = try tempFolder("retime").appendingPathComponent("chunk.mp4")
    try writeVideo(url, count: 9)
    let original = try brightness(of: url, frames: 9, fps: 30)
    let before = try Data(contentsOf: url)
    XCTAssertEqual(try MP4Timing.setFrameRate(of: url, to: 15), 9)
    let after = try Data(contentsOf: url)
    XCTAssertEqual(after.count, before.count, "only header fields are rewritten")
    XCTAssertLessThan(zip(before, after).filter { $0 != $1 }.count, 32, "the video data isn't touched")
    XCTAssertEqual(AVURLAsset(url: url).duration.seconds, 9.0 / 15, accuracy: 0.001)
    assertSameFrames(try brightness(of: url, frames: 9), as: original)
    // Again: already there, nothing written.
    XCTAssertEqual(try MP4Timing.setFrameRate(of: url, to: 15), 9)
    XCTAssertEqual(try Data(contentsOf: url), after)
  }

  func testRetimingLeavesAFileItCantReadAlone() throws {
    let url = try tempFolder("retime").appendingPathComponent("notes.txt")
    try Data("not a video at all, just some text".utf8).write(to: url)
    XCTAssertThrowsError(try MP4Timing.setFrameRate(of: url, to: 15))
    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "not a video at all, just some text")
  }

  // MARK: The encrypted database

  private func exec(_ db: OpaquePointer?, _ sql: String, file: StaticString = #filePath, line: UInt = #line) {
    var err: UnsafeMutablePointer<CChar>?
    if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
      XCTFail("\(err.map { String(cString: $0) } ?? "?") in \(sql.prefix(60))", file: file, line: line)
      sqlite3_free(err)
    }
  }

  private func values(_ url: URL, _ sql: String) -> [String] {
    var db: OpaquePointer?
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return ["can't open"] }
    defer { sqlite3_close_v2(db) }
    var s: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { return [String(cString: sqlite3_errmsg(db))] }
    defer { sqlite3_finalize(s) }
    var out: [String] = []
    while sqlite3_step(s) == SQLITE_ROW { out.append(sqlite3_column_text(s, 0).map { String(cString: $0) } ?? "") }
    return out
  }

  /// SQLCipher 4's keys for a passphrase and salt, and one page encrypted its way: what a real
  /// SQLCipher would have written. (Written out here from its documented format, apart from the
  /// decryptor being tested.)
  private struct Cipher {
    var salt: [UInt8]
    var key = [UInt8](repeating: 0, count: 32)
    var macKey = [UInt8](repeating: 0, count: 32)

    init(passphrase: String, salt: [UInt8]) {
      self.salt = salt
      let phrase = Array(passphrase.utf8).map { CChar(bitPattern: $0) }
      CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), phrase, phrase.count, salt, salt.count,
                           CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 256_000, &key, 32)
      let macSalt = salt.map { $0 ^ 0x3a }
      CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), key.map { CChar(bitPattern: $0) }, 32, macSalt, macSalt.count,
                           CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 2, &macKey, 32)
    }

    func encrypt(_ page: [UInt8], number: UInt32) -> [UInt8] {
      let skip = number == 1 ? 16 : 0, size = 4096 - 80 - skip
      let iv = (0..<16).map { _ in UInt8.random(in: 0...255) }
      var body = [UInt8](repeating: 0, count: size)
      var moved = 0
      CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), 0, key, 32, iv, Array(page[skip..<(skip + size)]), size, &body, size, &moved)
      var signed = body + iv
      withUnsafeBytes(of: number.littleEndian) { signed.append(contentsOf: $0) }
      var mac = [UInt8](repeating: 0, count: 64)
      CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA512), macKey, 32, signed, signed.count, &mac)
      return (number == 1 ? salt : []) + body + iv + mac
    }
  }

  func testDecryptsASQLCipherDatabaseWithItsWriteAheadLog() throws {
    let folder = try tempFolder("cipher")
    let plain = folder.appendingPathComponent("plain.sqlite3")
    // A database laid out as SQLCipher's are: 4096-byte pages, the last 80 bytes of each kept free.
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(plain.path, &db), SQLITE_OK)
    var reserve: Int32 = 80
    XCTAssertEqual(sqlite3_file_control(db, nil, SQLITE_FCNTL_RESERVE_BYTES, &reserve), SQLITE_OK)
    exec(db, "PRAGMA page_size = 4096; PRAGMA journal_mode = WAL; PRAGMA wal_autocheckpoint = 0")
    exec(db, "CREATE TABLE note(id INTEGER PRIMARY KEY, body TEXT)")
    exec(db, "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 400) INSERT INTO note SELECT i, 'checkpointed ' || i || ' ' || hex(randomblob(60)) FROM n")
    exec(db, "PRAGMA wal_checkpoint(TRUNCATE)")
    // These stay in the log (the connection is still open when the files are copied).
    exec(db, "WITH RECURSIVE n(i) AS (SELECT 401 UNION ALL SELECT i + 1 FROM n WHERE i < 700) INSERT INTO note SELECT i, 'logged ' || i || ' ' || hex(randomblob(60)) FROM n")
    exec(db, "UPDATE note SET body = 'rewritten in the log' WHERE id = 7")
    let main = [UInt8](try Data(contentsOf: plain))
    let log = [UInt8](try Data(contentsOf: URL(fileURLWithPath: plain.path + "-wal")))
    sqlite3_close_v2(db)
    XCTAssertEqual(main.count % 4096, 0)
    XCTAssertEqual(main[20], 80, "pages have their 80 reserved bytes")
    XCTAssertGreaterThan(log.count, 32 + 24 + 4096)

    let cipher = Cipher(passphrase: "correct horse", salt: (0..<16).map { UInt8($0 * 7 + 3) })
    var encrypted: [UInt8] = []
    for n in 0..<(main.count / 4096) { encrypted += cipher.encrypt(Array(main[(n * 4096)..<((n + 1) * 4096)]), number: UInt32(n + 1)) }
    // The log: each frame's page encrypted the same way, and the running checksum redone over it.
    func be(_ b: [UInt8], _ at: Int) -> UInt32 { b[at..<(at + 4)].reduce(0) { $0 << 8 | UInt32($1) } }
    let bigEndian = be(log, 0) == 0x377f_0683
    var s0 = be(log, 24), s1 = be(log, 28)
    func sum(_ bytes: [UInt8]) {
      for i in stride(from: 0, to: bytes.count, by: 8) {
        let a = Array(bytes[i..<(i + 4)]), b = Array(bytes[(i + 4)..<(i + 8)])
        s0 = s0 &+ (bigEndian ? be(a, 0) : be(a.reversed(), 0)) &+ s1
        s1 = s1 &+ (bigEndian ? be(b, 0) : be(b.reversed(), 0)) &+ s0
      }
    }
    var encryptedLog = Array(log[0..<32])
    var at = 32
    while at + 24 + 4096 <= log.count {
      var head = Array(log[at..<(at + 24)])
      let page = cipher.encrypt(Array(log[(at + 24)..<(at + 24 + 4096)]), number: be(head, 0))
      sum(Array(head[0..<8]))
      sum(page)
      for (i, v) in [s0, s1].enumerated() { for k in 0..<4 { head[16 + i * 4 + k] = UInt8(truncatingIfNeeded: v >> UInt32(24 - 8 * k)) } }
      encryptedLog += head + page
      at += 24 + 4096
    }
    let source = folder.appendingPathComponent("db-enc.sqlite3"), sourceLog = URL(fileURLWithPath: source.path + "-wal")
    try Data(encrypted).write(to: source)
    try Data(encryptedLog).write(to: sourceLog)
    XCTAssertTrue(SQLCipher.isEncrypted(source))
    XCTAssertFalse(SQLCipher.isEncrypted(plain))
    XCTAssertTrue(SQLCipher.opens(source, passphrase: "correct horse"))
    XCTAssertFalse(SQLCipher.opens(source, passphrase: "wrong horse"))

    let out = folder.appendingPathComponent("out.sqlite3")
    let result = try SQLCipher.decrypt(database: source, wal: sourceLog, passphrase: "correct horse", to: out)
    XCTAssertEqual(result.damaged, 0)
    XCTAssertGreaterThan(result.walPages, 0)
    XCTAssertEqual(values(out, "PRAGMA integrity_check"), ["ok"])
    XCTAssertEqual(values(out, "SELECT count(*) FROM note"), ["700"], "rows that were only in the log are there")
    XCTAssertEqual(values(out, "SELECT body FROM note WHERE id = 7"), ["rewritten in the log"])
    XCTAssertEqual(values(out, "SELECT count(*) FROM note WHERE body LIKE 'logged %'"), ["300"])

    // Without the log: the database as last checkpointed.
    let older = folder.appendingPathComponent("older.sqlite3")
    try SQLCipher.decrypt(database: source, wal: nil, passphrase: "correct horse", to: older)
    XCTAssertEqual(values(older, "SELECT count(*) FROM note"), ["400"])

    XCTAssertThrowsError(try SQLCipher.decrypt(database: source, wal: sourceLog, passphrase: "wrong horse",
                                               to: folder.appendingPathComponent("no.sqlite3")))
    // A page damaged on disk is reported, not passed off as data.
    var broken = encrypted
    broken[4096 * 3 + 100] ^= 0xff
    let brokenURL = folder.appendingPathComponent("broken.sqlite3")
    try Data(broken).write(to: brokenURL)
    XCTAssertEqual(try SQLCipher.decrypt(database: brokenURL, wal: nil, passphrase: "correct horse",
                                         to: folder.appendingPathComponent("b.sqlite3")).damaged, 1)
  }

  // MARK: A library

  /// A Rewind folder with one video of four frames, two seconds apart from `start`: the first two
  /// show the same text, the third was never read, the fourth is starred and shows something else.
  private func makeRewindLibrary(start: String = "2024-01-05T18:30:00.250") throws -> URL {
    let rewind = try tempFolder("rewind")
    let chunk = rewind.appendingPathComponent("chunks/202401/05/cabc123")
    try FileManager.default.createDirectory(at: chunk.deletingLastPathComponent(), withIntermediateDirectories: true)
    try writeVideo(chunk, count: 4)
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(rewind.appendingPathComponent("db.sqlite3").path, &db), SQLITE_OK)
    defer { sqlite3_close_v2(db) }
    exec(db, """
      CREATE TABLE video(id INTEGER PRIMARY KEY, height INTEGER, width INTEGER, path TEXT, frameRate REAL);
      CREATE TABLE segment(id INTEGER PRIMARY KEY, bundleID TEXT, startDate TEXT, endDate TEXT, windowName TEXT, browserUrl TEXT);
      CREATE TABLE frame(id INTEGER PRIMARY KEY, createdAt TEXT, segmentId INTEGER, videoId INTEGER, videoFrameIndex INTEGER, isStarred INTEGER DEFAULT 0);
      CREATE TABLE node(id INTEGER PRIMARY KEY, frameId INTEGER, nodeOrder INTEGER, textOffset INTEGER, textLength INTEGER,
                        leftX REAL, topY REAL, width REAL, height REAL, windowIndex INTEGER);
      CREATE INDEX index_node_on_frameid ON node(frameId);
      CREATE TABLE doc_segment(docid INTEGER UNIQUE, segmentId INTEGER, frameId INTEGER);
      CREATE INDEX index_doc_segment_on_frameid_docid ON doc_segment(frameId, docid);
      CREATE TABLE searchRanking_content(id INTEGER PRIMARY KEY, c0, c1, c2);
      INSERT INTO video VALUES (1, 360, 640, '202401/05/cabc123', 30.0);
      INSERT INTO segment VALUES (5, 'com.example.Ledger', '\(start)', '\(start)', 'Quarterly budget', 'https://example.com/budget/q3'),
                                 (6, 'com.example.Ledger', '\(start)', '\(start)', NULL, NULL);
      INSERT INTO frame(id, createdAt, segmentId, videoId, videoFrameIndex, isStarred) VALUES
        (11, '\(start)', 5, 1, 0, 0),
        (12, strftime('%Y-%m-%dT%H:%M:%f', '\(start)', '+2 seconds'), 5, 1, 1, 0),
        (13, strftime('%Y-%m-%dT%H:%M:%f', '\(start)', '+4 seconds'), 5, 1, 2, 0),
        (14, strftime('%Y-%m-%dT%H:%M:%f', '\(start)', '+6 seconds'), 6, 1, 3, 1);
      -- The front window's text, then the rest; nodes count in characters across both ("é" is two bytes).
      INSERT INTO searchRanking_content VALUES (101, 'Café menu ', 'invoice total 42 ', 'Quarterly budget'),
                                               (102, 'Café menu ', 'invoice total 42 ', 'Quarterly budget'),
                                               (104, '', 'zebra crossing ', '');
      INSERT INTO doc_segment VALUES (101, 5, 11), (102, 5, 12), (104, 6, 14);
      INSERT INTO node(frameId, nodeOrder, textOffset, textLength, leftX, topY, width, height, windowIndex) VALUES
        (11, 0, 0, 4, 0.10, 0.20, 0.05, 0.02, 0), (11, 1, 5, 4, 0.16, 0.20, 0.05, 0.02, 0), (11, 2, 10, 16, 0.10, 0.50, 0.30, 0.02, 1),
        (12, 0, 0, 4, 0.10, 0.20, 0.05, 0.02, 0), (12, 1, 5, 4, 0.16, 0.20, 0.05, 0.02, 0), (12, 2, 10, 16, 0.10, 0.50, 0.30, 0.02, 1),
        (14, 0, 0, 14, 0.40, 0.60, 0.20, 0.02, 1);
      """)
    return rewind
  }

  func testImportsARewindLibrary() throws {
    let rewind = try makeRewindLibrary()
    let chunk = rewind.appendingPathComponent("chunks/202401/05/cabc123")
    let original = try Data(contentsOf: chunk)
    let storage = try tempFolder("storage")
    let summary = try RewindImporter(.init(rewind: rewind, storage: storage)).run()
    XCTAssertEqual(summary.videos, 1)
    XCTAssertEqual(summary.frames, 4)
    XCTAssertEqual(summary.boxes, 7)
    XCTAssertEqual(summary.unreadFrames, 1)
    XCTAssertEqual(summary.bookmarks, 1)
    XCTAssertTrue(summary.failed.isEmpty)
    XCTAssertEqual(try Data(contentsOf: chunk), original, "Rewind's own video is only read")
    XCTAssertFalse(FileManager.default.fileExists(atPath: storage.appendingPathComponent(".rewind-import").path), "the working copy is removed")

    // 18:30:00.250 UTC, as a recording made here would be named for that moment.
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let t0 = try XCTUnwrap(utc.date(from: DateComponents(year: 2024, month: 1, day: 5, hour: 18, minute: 30, second: 0))).timeIntervalSince1970 + 0.25
    let start = Date(timeIntervalSince1970: t0)
    let path = "\(SegmentFormat.dayFormatter.string(from: start))/\(SegmentFormat.timeFormatter.string(from: start)).mp4"
    let video = storage.appendingPathComponent(path)
    XCTAssertTrue(FileManager.default.fileExists(atPath: video.path))
    assertSameFrames(try brightness(of: video, frames: 4), as: try brightness(of: chunk, frames: 4, fps: 30))

    let db = try XCTUnwrap(TextDatabase(folder: storage))
    let times = db.frameTimes(segmentPath: path)
    XCTAssertEqual(times.count, 4)
    for (i, t) in times.enumerated() { XCTAssertEqual(t, t0 + Double(i) * 2, accuracy: 0.0015) }

    // Text that stayed put over two frames is one stretch, with the app, window and URL it was in.
    let hit = try XCTUnwrap(db.search("invoice total").first)
    XCTAssertEqual(hit.segmentPath, path)
    XCTAssertEqual(hit.start, t0, accuracy: 0.0015)
    XCTAssertEqual(hit.time, t0 + 2, accuracy: 0.0015)
    XCTAssertEqual(hit.app, "Ledger")
    XCTAssertEqual(hit.bundleID, "com.example.Ledger")
    XCTAssertEqual(hit.window, "Quarterly budget")
    XCTAssertEqual(hit.url, "https://example.com/budget/q3")
    XCTAssertEqual(db.search("budget").count, 1, "found by its window title too")
    // Offsets count characters, across the front window's text and the rest's.
    let boxes = db.boxes(segmentPath: path, frameIndex: 0)
    XCTAssertEqual(Set(boxes.map(\.text)), ["Café", "menu", "invoice total 42"])
    let menu = try XCTUnwrap(boxes.first { $0.text == "menu" })
    XCTAssertEqual(menu.rect.minX, 0.16, accuracy: 0.0001)
    XCTAssertEqual(menu.rect.minY, 0.20, accuracy: 0.0001)
    XCTAssertEqual(db.search("zebra").first?.frameIndex, 3)
    XCTAssertTrue(db.boxes(segmentPath: path, frameIndex: 2).isEmpty)

    // The frame Rewind never read waits for OCR; reading it makes it searchable like any other
    // (new lines go into the full-text index again once the import is over).
    let pending = db.pendingFrames(limit: 10)
    XCTAssertEqual(pending.map(\.frameIndex), [2])
    db.setText(frameID: pending[0].id, boxes: [.init(text: "read afterwards", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.02))])
    XCTAssertEqual(db.search("afterwards").first?.frameIndex, 2)
    XCTAssertNil(db.nextSegmentToCompact(), "an imported video isn't re-encoded to collapse idle stretches")

    let star = try XCTUnwrap(db.bookmarks().first)
    XCTAssertEqual(star.time, t0 + 6, accuracy: 0.0015)
    XCTAssertEqual(star.frameIndex, 3)
  }

  func testImportingAgainAddsNothing() throws {
    let rewind = try makeRewindLibrary()
    let storage = try tempFolder("storage")
    XCTAssertEqual(try RewindImporter(.init(rewind: rewind, storage: storage)).run().videos, 1)
    let again = try RewindImporter(.init(rewind: rewind, storage: storage)).run()
    XCTAssertEqual(again.videos, 0)
    XCTAssertEqual(again.alreadyImported, 1)
    let db = try XCTUnwrap(TextDatabase(folder: storage))
    XCTAssertEqual(db.stats().frames, 4)
    XCTAssertEqual(db.search("invoice").count, 1)
    XCTAssertEqual(db.bookmarks().count, 1)
    let videos = try FileManager.default.subpathsOfDirectory(atPath: storage.path).filter { $0.hasSuffix(".mp4") }
    XCTAssertEqual(videos.count, 1)
  }

  func testAVideoWhoseFileIsGoneIsLeftOut() throws {
    let rewind = try makeRewindLibrary()
    try FileManager.default.removeItem(at: rewind.appendingPathComponent("chunks/202401/05/cabc123"))
    let storage = try tempFolder("storage")
    let summary = try RewindImporter(.init(rewind: rewind, storage: storage)).run()
    XCTAssertEqual(summary.videos, 0)
    XCTAssertEqual(summary.missingFiles, 1)
    XCTAssertEqual(try XCTUnwrap(TextDatabase(folder: storage)).stats().frames, 0)
  }

  // MARK: Only what Opticon has nothing of

  /// 18:30:00.250 UTC on 5 January 2024: when `makeRewindLibrary`'s video begins.
  private var began: TimeInterval {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    return utc.date(from: DateComponents(year: 2024, month: 1, day: 5, hour: 18, minute: 30, second: 0))!.timeIntervalSince1970 + 0.25
  }

  /// A storage folder with a recording of Opticon's own already in its index, with frames at `times`.
  private func storage(recordedAt times: [TimeInterval]) throws -> (folder: URL, db: TextDatabase) {
    let folder = try tempFolder("storage")
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    for (i, time) in times.enumerated() {
      db.insertFrame(segmentPath: "2024-01-05/own.mp4", segmentStart: times[0], index: i, time: time, context: nil)
    }
    return (folder, db)
  }

  func testFramesFromTimesAlreadyRecordedAreLeftOut() throws {
    let rewind = try makeRewindLibrary()
    let chunk = rewind.appendingPathComponent("chunks/202401/05/cabc123")
    let t0 = began
    // Opticon was recording until two seconds into Rewind's video: its first two frames are from then.
    let (folder, db) = try storage(recordedAt: [t0 - 4, t0 - 2, t0, t0 + 2.5])
    let summary = try RewindImporter(.init(rewind: rewind, storage: folder, database: db)).run()
    XCTAssertEqual([summary.videos, summary.frames, summary.trimmed, summary.framesOverlapping, summary.overlapping], [1, 2, 1, 2, 0])
    XCTAssertEqual(summary.unreadFrames, 1)
    XCTAssertEqual(summary.bookmarks, 1)
    XCTAssertTrue(summary.failed.isEmpty, "\(summary.failed)")
    // The recording it became begins at the first frame brought in, and its video has those two frames alone.
    let start = Date(timeIntervalSince1970: t0 + 4)
    let path = "\(SegmentFormat.dayFormatter.string(from: start))/\(SegmentFormat.timeFormatter.string(from: start)).mp4"
    let times = db.frameTimes(segmentPath: path)
    XCTAssertEqual(times.count, 2)
    XCTAssertEqual(times[0], t0 + 4, accuracy: 0.0015)
    XCTAssertEqual(times[1], t0 + 6, accuracy: 0.0015)
    let video = folder.appendingPathComponent(path)
    let shown = try brightness(of: video, frames: 2), original = try brightness(of: chunk, frames: 4, fps: 30)
    XCTAssertEqual(shown[0], original[2], accuracy: 0.03)
    XCTAssertEqual(shown[1], original[3], accuracy: 0.03)
    XCTAssertEqual(AVURLAsset(url: video).duration.seconds, 2.0 / 15, accuracy: 0.01, "two frames, no more")
    XCTAssertEqual(db.search("zebra").first?.frameIndex, 1)
    XCTAssertTrue(db.search("invoice").isEmpty, "that was on the frames left out")
    XCTAssertEqual(db.stats().frames, 4 + 2)
    let left = try FileManager.default.contentsOfDirectory(atPath: video.deletingLastPathComponent().path)
    XCTAssertEqual(left, [video.lastPathComponent], "nothing left from making the video again")
    // Again: all of it is from times there are recordings of now.
    let again = try RewindImporter(.init(rewind: rewind, storage: folder, database: db)).run()
    XCTAssertEqual([again.videos, again.overlapping + again.alreadyImported], [0, 1])
    XCTAssertEqual(db.stats().frames, 6)
  }

  func testAVideoFromATimeAlreadyRecordedIsLeftOut() throws {
    let rewind = try makeRewindLibrary()
    let t0 = began
    // Opticon's own recording covers all of Rewind's video (and its frames are no more than a minute apart).
    let (folder, db) = try storage(recordedAt: [t0 - 30, t0 + 1, t0 + 40])
    let summary = try RewindImporter(.init(rewind: rewind, storage: folder, database: db)).run()
    XCTAssertEqual([summary.videos, summary.overlapping, summary.alreadyImported, summary.frames], [0, 1, 0, 0])
    XCTAssertEqual(db.stats().frames, 3)
    XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".mp4") }, [])
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(".rewind-import").path))
  }

  /// With the index open here already (the app's own, recording going on): each video goes in
  /// among whatever else is written, and is to be found at once.
  func testImportsIntoAnIndexThatIsOpen() throws {
    let rewind = try makeRewindLibrary()
    let t0 = began
    // (A recording of Opticon's own from another time: nothing of Rewind's is from then.)
    let (folder, db) = try storage(recordedAt: [t0 - 4000, t0 - 3998])
    // (Counted before: the count is kept up as frames come, and these come from the past.)
    XCTAssertEqual(db.stats().frames, 2)
    let version = db.structureVersion
    var reading: [Double] = [], videos: [Int] = []
    let summary = try RewindImporter(.init(rewind: rewind, storage: folder, database: db)).run(progress: { p in
      if let fraction = p.reading { reading.append(fraction) } else { videos.append(p.videos) }
    })
    XCTAssertEqual([summary.videos, summary.frames, summary.trimmed], [1, 4, 0])
    XCTAssertEqual(reading.first, 0)
    XCTAssertEqual(videos, [1])
    XCTAssertEqual(db.search("invoice total").count, 1)
    XCTAssertEqual(db.stats().frames, 2 + 4)
    XCTAssertGreaterThan(db.structureVersion, version, "what lists the frames as they come starts over")
    // And it's still written to as before.
    let id = try XCTUnwrap(db.insertFrame(segmentPath: "2024-01-05/own.mp4", segmentStart: t0 - 4000, index: 2, time: t0 - 3996, context: nil))
    db.setText(frameID: id, boxes: [.init(text: "written afterwards", rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.02))])
    XCTAssertEqual(db.search("afterwards").count, 1)
    XCTAssertEqual(db.frameTimes(segmentPath: "2024-01-05/own.mp4").count, 3)
  }

  func testARewindLibraryIsFoundByItsFiles() throws {
    let rewind = try makeRewindLibrary()
    let chunk = rewind.appendingPathComponent("chunks/202401/05/cabc123")
    let size = Int64(try XCTUnwrap(chunk.resourceValues(forKeys: [.fileSizeKey]).fileSize))
    // As the file is (made just now, not on the day its folder says): how much there is, and from which day.
    var found = try XCTUnwrap(RewindImporter.find(in: rewind))
    XCTAssertEqual(found.videos, 1)
    XCTAssertEqual(found.bytes, size)
    XCTAssertNil(found.spans)
    XCTAssertNil(found.notRecorded(.init([])))
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    XCTAssertEqual(found.oldest, utc.date(from: DateComponents(year: 2024, month: 1, day: 5)))
    // With the dates Rewind's own files have (made as the video was): when, and a guess at what there are no recordings of.
    let t0 = began
    try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSince1970: t0), .modificationDate: Date(timeIntervalSince1970: t0 + 6)], ofItemAtPath: chunk.path)
    found = try XCTUnwrap(RewindImporter.find(in: rewind))
    XCTAssertEqual(found.spans?.count, 1)
    XCTAssertEqual(try XCTUnwrap(found.oldest).timeIntervalSince1970, t0, accuracy: 1)
    XCTAssertEqual(try XCTUnwrap(found.newest).timeIntervalSince1970, t0 + 6, accuracy: 1)
    XCTAssertEqual(found.notRecorded(.init([]))?.videos, 1)
    XCTAssertEqual(found.notRecorded(.init([]))?.bytes, size)
    XCTAssertEqual(found.notRecorded(.init([(t0 - 60)...(t0 + 60)]))?.videos, 0)
    XCTAssertEqual(found.notRecorded(.init([(t0 - 9000)...(t0 - 700), (t0 + 100)...(t0 + 200)]))?.videos, 1)
    XCTAssertEqual(found.notRecorded(.init([(t0 - 9000)...(t0 - 300)]))?.videos, 0, "a video's file is begun a while after its first frame")
    // No database, or no videos: nothing's found.
    XCTAssertNil(RewindImporter.find(in: try tempFolder("empty")))
    try FileManager.default.removeItem(at: chunk)
    XCTAssertNil(RewindImporter.find(in: rewind))
  }

  func testWhenThereAreRecordings() throws {
    let (_, db) = try storage(recordedAt: [100, 102, 104])
    db.insertFrame(segmentPath: "2024-01-05/next.mp4", segmentStart: 150, index: 0, time: 150, context: nil)
    db.insertFrame(segmentPath: "2024-01-05/next.mp4", segmentStart: 150, index: 1, time: 160, context: nil)
    db.insertFrame(segmentPath: "2024-01-05/later.mp4", segmentStart: 400, index: 0, time: 400, context: nil)
    XCTAssertEqual(db.recordedStretches(joining: 60), [100...160, 400...400])
    XCTAssertEqual(db.recordedStretches(joining: 10), [100...104, 150...160, 400...400])
    let stretches = RewindImporter.Stretches(db.recordedStretches(joining: 60))
    for (time, inside) in [(99.9, false), (100, true), (130, true), (160, true), (160.1, false), (399, false), (400, true), (401, false)] {
      XCTAssertEqual(stretches.contains(time), inside, "\(time)")
    }
    XCTAssertFalse(RewindImporter.Stretches([]).contains(5))
    for (from, to, any) in [(0.0, 99.0, false), (0, 100, true), (161, 399, false), (161, 400, true), (120, 125, true), (401, 900, false), (90, 500, true)] {
      XCTAssertEqual(stretches.touches(from: from, to: to), any, "\(from) to \(to)")
    }
  }

  func testStoppingLeavesTheRestForAnotherRun() throws {
    let rewind = try makeRewindLibrary()
    let (folder, db) = try storage(recordedAt: [began - 4000])
    let stopped = try RewindImporter(.init(rewind: rewind, storage: folder, database: db)).run(stop: { true })
    XCTAssertTrue(stopped.stopped)
    XCTAssertEqual(stopped.videos, 0)
    XCTAssertEqual(try RewindImporter(.init(rewind: rewind, storage: folder, database: db)).run().videos, 1)
  }

  // MARK: Settings › Storage › Import

  /// The app's side of it: Rewind's library is found, what Opticon has nothing of is guessed at,
  /// and it's imported into the index that's open, with what came of it said at the end.
  @MainActor
  func testImportingFromSettings() async throws {
    let rewind = try makeRewindLibrary()
    let chunk = rewind.appendingPathComponent("chunks/202401/05/cabc123")
    let t0 = began
    try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSince1970: t0), .modificationDate: Date(timeIntervalSince1970: t0 + 6)], ofItemAtPath: chunk.path)
    let (folder, db) = try storage(recordedAt: [t0 - 4000, t0 - 3998])
    // (What an import that was cut short left: cleared away when Rewind's library is looked for.)
    let leftover = folder.appendingPathComponent(".rewind-import/rewind.sqlite3")
    try FileManager.default.createDirectory(at: leftover.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("left".utf8).write(to: leftover)
    let center = ImportCenter(database: { db }, storage: { folder }, rewind: rewind)
    func settle(_ what: String, until done: () -> Bool) async throws {
      for _ in 0..<600 where !done() { try await Task.sleep(nanoseconds: 20_000_000) }
      XCTAssertTrue(done(), what)
    }

    center.look()
    try await settle("looked") { !center.looking && !center.sources.isEmpty }
    var source = try XCTUnwrap(center.sources.first)
    XCTAssertEqual([source.id, source.name], ["rewind", "Rewind"])
    XCTAssertEqual(source.videos, 1)
    XCTAssertEqual(source.newVideos, 1, "from a time there are no recordings of")
    XCTAssertEqual(try XCTUnwrap(source.oldest).timeIntervalSince1970, t0, accuracy: 1)
    XCTAssertTrue(source.sharesDisk)
    XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.path))

    let told = expectation(forNotification: .opticonRecordingsImported, object: nil)
    center.start(source)
    XCTAssertTrue(center.activity.isBusy)
    try await settle("imported") { !center.activity.isBusy }
    XCTAssertEqual(center.activity, .finished("Imported 1 video (4 frames)."))
    await fulfillment(of: [told], timeout: 5)
    XCTAssertEqual(db.stats().frames, 2 + 4)
    XCTAssertEqual(db.search("invoice total").count, 1)
    // Looked for again once it's done: there's nothing of it Opticon hasn't now.
    try await settle("looked again") { !center.looking && center.sources.first?.newVideos == 0 }
    source = try XCTUnwrap(center.sources.first)
    center.start(source)
    try await settle("imported again") { !center.activity.isBusy }
    XCTAssertEqual(center.activity, .finished("Nothing new to import: Opticon already has recordings of all of those times."))
    XCTAssertEqual(db.stats().frames, 6)

    // With no library there: nothing's found; with no index open: it says so.
    let none = ImportCenter(database: { nil }, storage: { folder }, rewind: try tempFolder("no-rewind"))
    none.look()
    try await settle("looked for nothing") { !none.looking }
    XCTAssertEqual(none.sources, [])
    none.start(source)
    XCTAssertEqual(none.activity, .failed("Opticon's index isn't open, so nothing can be imported right now."))
  }

  func testWhatAnImportCameToInWords() {
    typealias Summary = RewindImporter.Summary
    XCTAssertEqual(ImportCenter.describe(Summary(videos: 3210, frames: 421_345, alreadyImported: 13_800, overlapping: 60, trimmed: 4)),
                   "Imported 3,210 videos (421,345 frames). 13,860 videos were from times Opticon already has recordings of. 4 videos were imported in part.")
    XCTAssertEqual(ImportCenter.describe(Summary(videos: 1, frames: 1)), "Imported 1 video (1 frame).")
    XCTAssertEqual(ImportCenter.describe(Summary(alreadyImported: 17_074)), "Nothing new to import: Opticon already has recordings of all of those times.")
    XCTAssertEqual(ImportCenter.describe(Summary(videos: 12, frames: 1800, missingFiles: 2, failed: [("a", "b")], stopped: true)),
                   "Imported 12 videos (1,800 frames). 3 videos couldn't be imported. Stopped before the end: import again to carry on.")
    XCTAssertEqual(ImportCenter.describe(Summary(stopped: true)), "Nothing was imported. Stopped before the end: import again to carry on.")
    XCTAssertEqual(ImportCenter.describe(Summary(alreadyImported: 17_073, missingFiles: 1, failed: [("a", "b")])),
                   "Nothing new to import: Opticon already has recordings of all of those times. 2 videos couldn't be imported.")
  }

  func testAFolderWithoutARewindDatabaseIsRefused() throws {
    let empty = try tempFolder("rewind")
    XCTAssertThrowsError(try RewindImporter(.init(rewind: empty, storage: try tempFolder("storage"))).run())
  }
}

// MARK: Coast, Dayflow, Screenpipe

extension RewindImportTests {
  func testTimesWithTheirZones() throws {
    func time(_ s: String) -> TimeInterval? { s.withCString { $0.withMemoryRebound(to: UInt8.self, capacity: s.utf8.count + 1, LibraryImport.time) } }
    XCTAssertEqual(try XCTUnwrap(time("2024-01-05T18:30:00.250")), began, accuracy: 0.0001)
    XCTAssertEqual(try XCTUnwrap(time("2024-01-05T18:30:00.250+00:00")), began, accuracy: 0.0001)
    XCTAssertEqual(try XCTUnwrap(time("2024-01-05 10:30:00.25-08:00")), began, accuracy: 0.0001)
    XCTAssertEqual(try XCTUnwrap(time("2024-01-05T20:30:00.250+0200")), began, accuracy: 0.0001)
    XCTAssertEqual(try XCTUnwrap(time("2024-01-05T18:30:00Z")), began - 0.25, accuracy: 0.0001)
    XCTAssertNil(time("yesterday"))
  }

  /// Dayflow: a screenshot it deleted from the middle of a video is taken out of the video too, so
  /// frame N is still the Nth brought in; it kept no text, so the frames are left to be read.
  func testDayflowsVideosWithoutTheirDeletedScreenshots() throws {
    let dayflow = try tempFolder("dayflow")
    let video = dayflow.appendingPathComponent("recordings/20240105_183000250.mp4")
    try FileManager.default.createDirectory(at: video.deletingLastPathComponent(), withIntermediateDirectories: true)
    try writeVideo(video, count: 4)
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(dayflow.appendingPathComponent("chunks.sqlite").path, &db), SQLITE_OK)
    let t0 = Int(began.rounded(.down))
    exec(db, """
      CREATE TABLE screenshots(id INTEGER PRIMARY KEY AUTOINCREMENT, captured_at INTEGER NOT NULL, file_path TEXT NOT NULL, file_size INTEGER,
        idle_seconds_at_capture INTEGER, frame_index INTEGER, is_deleted INTEGER DEFAULT 0, created_at DATETIME);
      INSERT INTO screenshots(captured_at, file_path, frame_index, is_deleted) VALUES
        (\(t0), '\(video.path)', 0, 0), (\(t0 + 10), '\(video.path)', 1, 0), (\(t0 + 20), '\(video.path)', 2, 1), (\(t0 + 30), '\(video.path)', 3, 0);
      """)
    sqlite3_close_v2(db)
    let found = try XCTUnwrap(ImportApp.dayflow.find(in: dayflow))
    XCTAssertEqual(found.videos, 1)
    XCTAssertEqual(try XCTUnwrap(found.oldest).timeIntervalSince1970, TimeInterval(t0))

    let storage = try tempFolder("storage")
    let summary = try ImportApp.dayflow.run(from: dayflow, storage: storage, database: nil)
    XCTAssertEqual([summary.videos, summary.frames, summary.unreadFrames, summary.boxes, summary.trimmed], [1, 3, 3, 0, 0])
    XCTAssertTrue(summary.failed.isEmpty, "\(summary.failed)")
    let index = try XCTUnwrap(TextDatabase(folder: storage))
    let start = Date(timeIntervalSince1970: TimeInterval(t0))
    let path = "\(SegmentFormat.dayFormatter.string(from: start))/\(SegmentFormat.timeFormatter.string(from: start)).mp4"
    XCTAssertEqual(index.frameTimes(segmentPath: path), [t0, t0 + 10, t0 + 30].map(TimeInterval.init))
    let shown = try brightness(of: storage.appendingPathComponent(path), frames: 3), original = try brightness(of: video, frames: 4, fps: 30)
    XCTAssertEqual(shown[1], original[1], accuracy: 0.03)
    XCTAssertEqual(shown[2], original[3], accuracy: 0.03, "the deleted one is gone")
    XCTAssertEqual(try ImportApp.dayflow.run(from: dayflow, storage: storage, database: nil).alreadyImported, 1)
  }

  /// Coast: its text (offsets into the frame's string, boxes in pixels) and the front window's
  /// title and URL come along; a stretch deleted in Coast doesn't.
  func testCoastsTextAndWindows() throws {
    let coast = try tempFolder("coast")
    try FileManager.default.createDirectory(at: coast.appendingPathComponent("videos"), withIntermediateDirectories: true)
    try writeVideo(coast.appendingPathComponent("videos/abc123"), count: 4)
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(coast.appendingPathComponent("rem.db").path, &db), SQLITE_OK)
    let ms = Int64((began * 1000).rounded())
    exec(db, """
      CREATE TABLE application(id INTEGER PRIMARY KEY, bundle_id TEXT NOT NULL, version TEXT NOT NULL DEFAULT '', display_name TEXT);
      CREATE TABLE video(id INTEGER PRIMARY KEY, height INTEGER NOT NULL, width INTEGER NOT NULL, path TEXT NOT NULL, num_frames INTEGER NOT NULL);
      CREATE TABLE segment(id INTEGER PRIMARY KEY, start_frame_id INTEGER NOT NULL, application INTEGER, domain INTEGER, url TEXT, deleted_at REAL);
      CREATE TABLE frame(id INTEGER PRIMARY KEY, timestamp INTEGER NOT NULL, video INTEGER, video_index INTEGER, image_path TEXT, width INTEGER,
        height INTEGER, foreground TEXT, background TEXT, title TEXT, segment INTEGER);
      CREATE TABLE ocr(id INTEGER PRIMARY KEY, frame INTEGER NOT NULL, x INTEGER NOT NULL, y INTEGER NOT NULL, width INTEGER NOT NULL,
        height INTEGER NOT NULL, text_offset INTEGER NOT NULL, text_length INTEGER NOT NULL);
      CREATE TABLE window_bound(id INTEGER PRIMARY KEY, frame INTEGER NOT NULL, application INTEGER NOT NULL, window_title TEXT, x INTEGER NOT NULL,
        y INTEGER NOT NULL, width INTEGER NOT NULL, height INTEGER NOT NULL, url TEXT, is_focussed_window INTEGER);
      INSERT INTO application VALUES (1, 'com.example.Ledger', '', 'Ledger');
      INSERT INTO video VALUES (1, 360, 640, 'abc123', 4);
      INSERT INTO segment VALUES (1, 1, 1, NULL, 'https://example.com/q3', NULL), (2, 4, 1, NULL, NULL, 1795000000.0);
      INSERT INTO frame VALUES
        (1, \(ms), 1, 0, NULL, 640, 360, 'Quarterly budget invoice total', '', 'Ledger — Budget', 1),
        (2, \(ms + 2000), 1, 1, NULL, 640, 360, NULL, NULL, 'Ledger — Budget', 1),
        (3, \(ms + 4000), 1, 2, NULL, 640, 360, 'zebra crossing', ' and more', 'Ledger — Budget', 1),
        (4, \(ms + 6000), 1, 3, NULL, 640, 360, 'deleted secret', '', 'Ledger', 2),
        (5, \(ms + 8000), NULL, NULL, 'frames/unfinalized.heic', 640, 360, NULL, NULL, 'Ledger', 1);
      INSERT INTO ocr(frame, x, y, width, height, text_offset, text_length) VALUES
        (1, 64, 36, 320, 18, 0, 16), (1, 64, 72, 192, 18, 17, 13), (3, 320, 180, 128, 18, 0, 14), (3, 0, 0, 64, 18, 14, 9), (4, 0, 0, 64, 18, 0, 14);
      INSERT INTO window_bound(frame, application, window_title, x, y, width, height, url, is_focussed_window) VALUES
        (1, 1, 'Budget', 0, 0, 640, 360, 'https://example.com/q3/budget', 1), (1, 1, 'Other', 0, 0, 640, 360, NULL, 0);
      """)
    sqlite3_close_v2(db)
    XCTAssertEqual(try XCTUnwrap(ImportApp.coast.find(in: coast)).videos, 1)
    let storage = try tempFolder("storage")
    let summary = try ImportApp.coast.run(from: coast, storage: storage, database: nil)
    XCTAssertEqual([summary.videos, summary.frames, summary.boxes, summary.unreadFrames], [1, 3, 4, 1])
    XCTAssertTrue(summary.failed.isEmpty, "\(summary.failed)")
    let index = try XCTUnwrap(TextDatabase(folder: storage))
    let hit = try XCTUnwrap(index.search("invoice total").first)
    XCTAssertEqual(hit.frameIndex, 0)
    XCTAssertEqual(hit.app, "Ledger")
    XCTAssertEqual(hit.window, "Budget", "the focused window's title")
    XCTAssertEqual(hit.url, "https://example.com/q3/budget")
    XCTAssertEqual(index.search("zebra").first?.frameIndex, 2)
    XCTAssertEqual(index.context(segmentPath: hit.segmentPath, frameIndex: 2)?.window, "Ledger — Budget")
    XCTAssertTrue(index.search("secret").isEmpty, "deleted in Coast")
    XCTAssertEqual(index.frameTimes(segmentPath: hit.segmentPath).count, 3)
  }

  /// Screenpipe: the screen it recorded most, with its frames' app, window and URL (its times are UTC, written with their zone).
  func testScreenpipesMainScreen() throws {
    let screenpipe = try tempFolder("screenpipe")
    let data = screenpipe.appendingPathComponent("data/data/2024-01-05")
    try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
    try writeVideo(data.appendingPathComponent("monitor_1.mp4"), count: 4)
    try writeVideo(data.appendingPathComponent("monitor_2.mp4"), count: 2)
    let storeFolder = screenpipe.appendingPathComponent("storage/e948")
    try FileManager.default.createDirectory(at: storeFolder, withIntermediateDirectories: true)
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(storeFolder.appendingPathComponent("index.sqlite").path, &db), SQLITE_OK)
    exec(db, """
      CREATE TABLE video_chunks(id INTEGER PRIMARY KEY, file_path TEXT NOT NULL, device_name TEXT NOT NULL DEFAULT '', fps REAL);
      CREATE TABLE frames(id INTEGER PRIMARY KEY, video_chunk_id INTEGER, offset_index INTEGER NOT NULL DEFAULT 0, timestamp TIMESTAMP NOT NULL,
        name TEXT, app_name TEXT, window_name TEXT, browser_url TEXT, device_name TEXT NOT NULL DEFAULT '');
      INSERT INTO video_chunks VALUES (1, '\(data.appendingPathComponent("monitor_1.mp4").path)', 'monitor_1', 0.5),
        (2, '\(data.appendingPathComponent("monitor_2.mp4").path)', 'monitor_2', 0.5);
      INSERT INTO frames(video_chunk_id, offset_index, timestamp, app_name, window_name, browser_url, device_name) VALUES
        (1, 0, '2024-01-05T18:30:00.250+00:00', 'Ledger', 'Budget', NULL, 'monitor_1'),
        (1, 1, '2024-01-05T18:30:02.250+00:00', 'Ledger', 'Budget', NULL, 'monitor_1'),
        (1, 2, '2024-01-05T18:30:04.250+00:00', 'Safari', 'Docs', 'https://example.com/docs', 'monitor_1'),
        (1, 3, '2024-01-05T18:30:06.250+00:00', 'Safari', 'Docs', 'https://example.com/docs', 'monitor_1'),
        (2, 0, '2024-01-05T18:30:00.500+00:00', 'Finder', 'Downloads', NULL, 'monitor_2'),
        (2, 1, '2024-01-05T18:30:02.500+00:00', 'Finder', 'Downloads', NULL, 'monitor_2'),
        (NULL, 0, '2024-01-05T18:31:00.000+00:00', 'Notes', 'Picture only', NULL, 'monitor_1');
      """)
    sqlite3_close_v2(db)
    XCTAssertEqual(try XCTUnwrap(ImportApp.screenpipe.find(in: screenpipe)).videos, 1)
    let storage = try tempFolder("storage")
    let summary = try ImportApp.screenpipe.run(from: screenpipe, storage: storage, database: nil)
    XCTAssertEqual([summary.videos, summary.frames, summary.unreadFrames], [1, 4, 4])
    XCTAssertTrue(summary.failed.isEmpty, "\(summary.failed)")
    let index = try XCTUnwrap(TextDatabase(folder: storage))
    let start = Date(timeIntervalSince1970: began)
    let path = "\(SegmentFormat.dayFormatter.string(from: start))/\(SegmentFormat.timeFormatter.string(from: start)).mp4"
    let times = index.frameTimes(segmentPath: path)
    XCTAssertEqual(times.count, 4)
    XCTAssertEqual(times[3], began + 6, accuracy: 0.0015)
    XCTAssertEqual(index.context(segmentPath: path, frameIndex: 2)?.url, "https://example.com/docs")
    XCTAssertEqual(index.context(segmentPath: path, frameIndex: 0)?.app, "Ledger")
  }
}
