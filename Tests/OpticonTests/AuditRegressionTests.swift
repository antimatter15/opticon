import XCTest
@testable import Opticon

final class ReviewRegressionTests: XCTestCase {
  func tempFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-review-probe-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    return folder
  }

  func testLateOCRCannotAttachDeletedTextToNewFrame() throws {
    let db = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let old = try XCTUnwrap(db.insertFrame(segmentPath: "old.mp4", segmentStart: 100, index: 0, time: 100, context: nil))
    db.deleteSegments(pathPrefix: "old.mp4")
    let fresh = try XCTUnwrap(db.insertFrame(segmentPath: "new.mp4", segmentStart: 200, index: 0, time: 200, context: nil))
    XCTAssertNotEqual(old, fresh)
    // Live OCR captured the old ID before deletion and completes after the next capture.
    db.setText(frameID: old, boxes: [.init(text: "deletedsecret", rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.1))])
    XCTAssertTrue(db.boxes(segmentPath: "new.mp4", frameIndex: 0).isEmpty, "Deleted OCR text must not be resurrected on a new frame")
  }

  @MainActor
  func testAgentDatabaseFollowsStorageFolder() throws {
    let first = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let second = try XCTUnwrap(TextDatabase(folder: tempFolder()))
    let runner = AgentRunner.shared
    runner.attachForTesting(first)
    defer { runner.attachForTesting(nil) }
    runner.attach(second)
    XCTAssertTrue(runner.database === second, "Changing storage must attach the agent runner to the new database")
  }

  func testFailedFileRemovalMustNotEraseIndexOrReportSuccess() throws {
    let folder = try tempFolder()
    let day = folder.appendingPathComponent("2026-11-01")
    try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
    let video = day.appendingPathComponent("00-00-00.mp4")
    try Data("sensitive video stand-in".utf8).write(to: video)
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let path = "2026-11-01/00-00-00.mp4"
    _ = db.insertFrame(segmentPath: path, segmentStart: 100, index: 0, time: 100, context: nil)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: day.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: day.path) }
    XCTAssertThrowsError(try RecordingEditor.apply(.init(segment: path, replacement: nil, change: .removeSegment), folder: folder, db: db))
    XCTAssertTrue(FileManager.default.fileExists(atPath: video.path), "Fixture must actually reject removal")
    XCTAssertEqual(db.frameTimes(segmentPath: path), [100], "The index must retain undeleted video for retry")
  }
}


final class SearchReviewRegressionTests: XCTestCase {
  func testReverseOCRDoesNotInventCooccurrence() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-review-search-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    var ids: [Int64] = []
    for i in 0..<3 { ids.append(try XCTUnwrap(db.insertFrame(segmentPath: "test.mp4", segmentStart: 100, index: i, time: 100 + Double(i), context: nil))) }
    for i in [2, 1, 0] {
      db.setText(frameID: ids[i], boxes: [.init(text: i == 1 ? "beta" : "alpha", rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.1))])
    }
    XCTAssertEqual(db.boxes(segmentPath: "test.mp4", frameIndex: 1).map(\.text), ["beta"])
    XCTAssertTrue(db.searchAll("alpha beta").hits.isEmpty, "These words never appeared together")
  }

  func testCaptionsRemainSearchableWithoutNearbyScreenshot() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-review-captions-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    db.addCaptions([Caption(start: 1000, end: 1005, text: "searchableconversation")])
    XCTAssertFalse(db.searchAll("searchableconversation").hits.isEmpty, "Audio captured during Playback must remain searchable without screenshots")
  }
}


final class PlaybackReviewRegressionTests: XCTestCase {
  @MainActor
  func testEscapeStopsRunningDeletion() async {
    let model = PlaybackModel()
    model.deleting = true
    let stopped = StopFlag()
    model.performDelete = { _, _, stop, _ in
      for _ in 0..<200 where !stop.isSet { try? await Task.sleep(nanoseconds: 5_000_000) }
      if stop.isSet { stopped.set() }
      return stop.isSet ? "Stopped." : nil
    }
    let operation = Task { await model.delete(Date(timeIntervalSince1970: 100)...Date(timeIntervalSince1970: 200)) }
    for _ in 0..<20 where model.deleteProgress == nil { await Task.yield() }
    XCTAssertNotNil(model.deleteProgress)
    model.cancelDelete()
    XCTAssertTrue(model.deleting, "Esc stops the delete; the card stays to say what happened")
    XCTAssertTrue(model.stoppingDelete)
    await operation.value
    XCTAssertTrue(stopped.isSet)
    XCTAssertEqual(model.deleteMessage, "Stopped.")
    XCTAssertFalse(model.stoppingDelete)
  }

  @MainActor
  func testPartialDeleteReloadsChangedFrameList() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-review-partial-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    try Data().write(to: folder.appendingPathComponent("removed.mp4"))
    db.insertFrame(segmentPath: "removed.mp4", segmentStart: 100, index: 0, time: 100, context: nil)
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    XCTAssertEqual(model.frames.count, 1)
    model.performDelete = { _, _, _, _ in
      db.deleteSegments(pathPrefix: "removed.mp4")
      return "The next segment could not be rewritten"
    }
    await model.delete(Date(timeIntervalSince1970: 100)...Date(timeIntervalSince1970: 200))
    XCTAssertTrue(model.frames.isEmpty, "Even a partial deletion changes the frame list")
  }
}

extension ReviewRegressionTests {
  func testRecoveryRetainsFailedRemovalThenRetries() throws {
    let folder = try tempFolder()
    let day = folder.appendingPathComponent("2026-11-01")
    try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
    let path = "2026-11-01/00-00-00.mp4"
    let file = folder.appendingPathComponent(path)
    try Data([1]).write(to: file)
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    db.insertFrame(segmentPath: path, segmentStart: 100, index: 0, time: 100, context: nil)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: day.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: day.path) }
    XCTAssertThrowsError(try RecordingEditor.apply(.init(segment: path, replacement: nil, change: .removeSegment), folder: folder, db: db))
    RecordingEditor.recoverInterruptedRewrites(folder: folder, db: db)
    XCTAssertEqual(db.frameTimes(segmentPath: path), [100])
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: RecordingEditor.journalFolder(folder).path).count, 1)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: day.path)
    RecordingEditor.recoverInterruptedRewrites(folder: folder, db: db)
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    XCTAssertTrue(db.frameTimes(segmentPath: path).isEmpty)
    XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: RecordingEditor.journalFolder(folder).path).isEmpty)
  }

  func testFrameIdentitySurvivesReopeningAnEmptyDatabase() throws {
    let folder = try tempFolder()
    var db = try XCTUnwrap(TextDatabase(folder: folder))
    let first = try XCTUnwrap(db.insertFrame(segmentPath: "first.mp4", segmentStart: 1, index: 0, time: 1, context: nil))
    db.deleteSegments(pathPrefix: "")
    db = try XCTUnwrap(TextDatabase(folder: folder))
    let second = try XCTUnwrap(db.insertFrame(segmentPath: "second.mp4", segmentStart: 2, index: 0, time: 2, context: nil))
    XCTAssertGreaterThan(second, first)
    db.markFailed(frameID: first)
    XCTAssertNotNil(db.pendingFrame(id: second))
  }

  func testDeleteAllHandlesCaptionOnlyAndOrphanFiles() throws {
    let folder = try tempFolder()
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    db.addCaptions([Caption(start: 100, end: 110, text: "private conversation")])
    db.addAppSwitch(time: 100, app: "App", bundleID: nil)
    let day = folder.appendingPathComponent("2026-11-01")
    try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
    let video = day.appendingPathComponent("00-00-00.mp4")
    let unrelated = day.appendingPathComponent("notes.txt")
    try Data([1]).write(to: video)
    try Data([2]).write(to: unrelated)
    for name in ["Audio", ".ocr-pending", "Agents"] {
      let subfolder = folder.appendingPathComponent(name)
      try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
      try Data([3]).write(to: subfolder.appendingPathComponent("orphan"))
    }
    XCTAssertNil(db.firstFrameTime())
    try RecordingEditor.deleteAll(folder: folder, db: db)
    XCTAssertTrue(db.captions(from: 0, to: 1000).isEmpty)
    XCTAssertTrue(db.appSwitches(from: 0, to: 1000).isEmpty)
    XCTAssertFalse(FileManager.default.fileExists(atPath: video.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
    for name in ["Audio", ".ocr-pending", "Agents"] {
      XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path))
    }
    try RecordingEditor.deleteAll(folder: folder, db: db) // idempotent
  }

  func testRestrictedClaudeCannotBypassCommandSandboxWithFileTools() throws {
    for level in [Settings.AgentSandbox.full] {
      let settings = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(AgentTask.claudeSettings(level).utf8)) as? [String: Any])
      let sandbox = try XCTUnwrap(settings["sandbox"] as? [String: Any])
      XCTAssertEqual(sandbox["enabled"] as? Bool, true)
      XCTAssertEqual(sandbox["failIfUnavailable"] as? Bool, true)
      XCTAssertEqual(sandbox["allowUnsandboxedCommands"] as? Bool, false)
      let args = AgentTask.claudePermissions(level)
      let i = try XCTUnwrap(args.firstIndex(of: "--tools"))
      let tools = Set(args[i + 1].split(separator: ","))
      XCTAssertFalse(tools.contains("Write"))
      XCTAssertFalse(tools.contains("Edit"))
      XCTAssertFalse(tools.contains("Agent"))
      XCTAssertFalse(tools.contains("WebFetch"))
      XCTAssertTrue(tools.contains("Bash"))
      let network = try XCTUnwrap(sandbox["network"] as? [String: Any])
      XCTAssertEqual(network["allowedDomains"] as? [String], [])
      XCTAssertEqual(network["deniedDomains"] as? [String], ["*"])
    }
  }

  func testMouseTargetSecretsAreRedactedBeforeStorage() throws {
    let event = InputEvent(kind: .down, time: 10, x: 5, y: 5, target: "Card 4111 1111 1111 1111")
    let json = try XCTUnwrap(InputRecorder.json([event], frameTime: 11, display: CGRect(x: 0, y: 0, width: 100, height: 100), frameSize: CGSize(width: 100, height: 100)))
    XCTAssertFalse(json.contains("4111"))
  }

  func testLegacyFirefoxLocalizedPrivateTitles() {
    let markers = PrivateTitleMarkers.firefoxMarkers(ftl: """
      browser-main-window-titles =
          .data-content-title-private = { $content-title } — { -brand-full-name } Navigation privée
      browser-main-window-titles-mac =
          .data-content-title-default = { $content-title }
          .data-content-title-private = { $content-title } — Navigation privée
      browser-main-window-default-title = { -brand-full-name }
      """)
    XCTAssertTrue(markers.contains { $0.matches("Example — Navigation privée") })
    XCTAssertFalse(markers.contains { $0.matches("Navigation privée explained") })
  }
}

extension SearchReviewRegressionTests {
  func testSpansRespectAbsenceInEveryIndexingOrder() throws {
    for middle in ["beta", ""] {
      for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = try XCTUnwrap(TextDatabase(folder: folder))
        let ids = (0..<3).map { db.insertFrame(segmentPath: "test.mp4", segmentStart: 100, index: $0, time: 100 + Double($0), context: nil)! }
        for i in order {
          let text = i == 1 ? middle : "alpha"
          db.setText(frameID: ids[i], boxes: text.isEmpty ? [] : [.init(text: text, rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.1))])
        }
        for i in 0..<3 {
          let expected = i == 1 ? middle : "alpha"
          XCTAssertEqual(db.boxes(segmentPath: "test.mp4", frameIndex: i).map(\.text), expected.isEmpty ? [] : [expected], "order \(order), frame \(i)")
        }
        XCTAssertTrue(db.searchAll("alpha beta").hits.isEmpty)
      }
    }
  }
}

extension PlaybackReviewRegressionTests {
  @MainActor
  func testCaptionOnlySearchOpensItsTranscript() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    db.addCaptions([Caption(start: 1000, end: 1005, text: "searchableconversation")])
    let model = PlaybackModel()
    model.database = db
    await model.load(folder: folder)
    model.query = "searchableconversation"
    for _ in 0..<100 where model.hits.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    XCTAssertEqual(model.hits.count, 1)
    // (Opening it, as Return or a click does: picking it with ↑/↓ only moves to its moment.)
    model.selectHit(0, opening: true)
    for _ in 0..<100 where model.transcriptLines.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
    XCTAssertEqual(model.transcriptTime, 1000)
    XCTAssertEqual(model.transcriptLines.map(\.text), ["searchableconversation"])
  }
}

extension ReviewRegressionTests {
  func testPDFRequestsCannotCrossTaskFoldersOrFollowOutsideSymlinks() throws {
    let storage = try tempFolder()
    let agents = storage.appendingPathComponent("Agents")
    let a = agents.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let b = agents.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
    let page = a.appendingPathComponent("report.html")
    let other = b.appendingPathComponent("report.pdf")
    XCTAssertNotEqual(PDFRequests.taskFolder(of: page, agents: agents), PDFRequests.taskFolder(of: other, agents: agents))
    let outside = storage.appendingPathComponent("outside.pdf")
    try Data([1]).write(to: outside)
    let link = a.appendingPathComponent("link.pdf")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
    XCTAssertNil(PDFRequests.taskFolder(of: link, agents: agents))
    XCTAssertNil(PDFRequests.taskFolder(of: agents.appendingPathComponent("bin/tool.pdf"), agents: agents))
  }
}
