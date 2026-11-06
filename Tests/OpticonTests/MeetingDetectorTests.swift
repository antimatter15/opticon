import XCTest
@testable import Opticon

final class MeetingDetectorTests: XCTestCase {
  func testRecognizesMeetingApps() {
    XCTAssertEqual(MeetingDetector.label(bundleID: "us.zoom.xos", url: nil, windowsJSON: nil), "Zoom")
    XCTAssertEqual(MeetingDetector.label(bundleID: "Cisco-Systems.Spark", url: nil, windowsJSON: nil), "Webex")
    XCTAssertEqual(MeetingDetector.label(bundleID: "com.apple.FaceTime", url: nil, windowsJSON: nil), "FaceTime")
    XCTAssertEqual(MeetingDetector.label(bundleID: "com.google.Chrome", url: "https://meet.google.com/abc-defg-hij", windowsJSON: nil), "Google Meet")
    XCTAssertNil(MeetingDetector.label(bundleID: "com.google.Chrome", url: "https://meet.google.com/", windowsJSON: nil), "landing page")
    XCTAssertEqual(MeetingDetector.label(bundleID: "com.apple.Safari", url: "https://app.zoom.us/wc/123/join", windowsJSON: nil), "Zoom")
    // A meeting window on screen while another app is in front.
    XCTAssertEqual(MeetingDetector.label(bundleID: "com.apple.dt.Xcode", url: nil,
                                         windowsJSON: #"[{"app":"zoom.us","title":"Zoom Meeting"}]"#), "Zoom")
    XCTAssertNil(MeetingDetector.label(bundleID: "com.apple.dt.Xcode", url: nil,
                                       windowsJSON: #"[{"app":"zoom.us","title":"Zoom Workplace"}]"#), "Zoom's home window")
    XCTAssertNil(MeetingDetector.label(bundleID: "com.apple.dt.Xcode", url: "https://example.com", windowsJSON: "[]"))
  }

  func testLatestMeetingIsOneStretch() {
    // Newest first: a Zoom call 100–1300, and an earlier one (−3000 to −2950) over the gap.
    let frames: [(time: TimeInterval, app: String)] = [(1300, "Zoom"), (1000, "Zoom"), (700, "Zoom"), (100, "Zoom"),
                                                       (-2950, "Zoom"), (-3000, "Zoom")]
    XCTAssertEqual(MeetingDetector.latest(frames, gap: 600), .init(app: "Zoom", start: 100, end: 1300))
    XCTAssertNil(MeetingDetector.latest([]))
  }

  func testShortMeetingsAreSkipped() {
    // A 2-minute FaceTime at 5000 after a 30-minute Zoom call ending at 3000: the Zoom call.
    let frames: [(time: TimeInterval, app: String)] = [(5120, "FaceTime"), (5000, "FaceTime"),
                                                       (3000, "Zoom"), (2500, "Zoom"), (2000, "Zoom"), (1600, "Zoom"),
                                                       (1200, "Zoom")]
    XCTAssertEqual(MeetingDetector.latest(frames), .init(app: "Zoom", start: 1200, end: 3000))
    // Only a short one: nothing.
    XCTAssertNil(MeetingDetector.latest([(400, "FaceTime"), (200, "FaceTime")]))
  }

  func testFindsMeetingInDatabase() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opticon-meet-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = try XCTUnwrap(TextDatabase(folder: folder))
    let zoom = AppContext(app: "zoom.us", bundleID: "us.zoom.xos", window: "Zoom Meeting", url: nil)
    let xcode = AppContext(app: "Xcode", bundleID: "com.apple.dt.Xcode", window: "Main.swift", url: nil)
    for i in 0..<10 {
      db.insertFrame(segmentPath: "d/s.mp4", segmentStart: 1000, index: i, time: 1000 + Double(i) * 60, context: i < 8 ? zoom : xcode)
    }
    XCTAssertEqual(db.recentMeeting(since: 0), .init(app: "Zoom", start: 1000, end: 1420))
    XCTAssertNil(db.recentMeeting(since: 1450), "only Xcode since then")
  }

  func testPrompt() {
    let now = Date()
    let start = Calendar.current.startOfDay(for: now).addingTimeInterval(14 * 3600)
    let p = PlaybackModel.meetingPrompt(.init(app: "Zoom", start: start.timeIntervalSince1970,
                                              end: start.timeIntervalSince1970 + 2700), now: now)
    XCTAssertTrue(p.hasPrefix("Transcribe my recent Zoom meeting (today, 2:00 PM–2:45 PM)"), p)
    XCTAssertTrue(p.contains("action items"))
  }
}
