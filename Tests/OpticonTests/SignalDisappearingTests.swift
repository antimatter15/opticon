import XCTest
@testable import Opticon

final class SignalDisappearingTests: XCTestCase {
  typealias Node = SignalDisappearing.Node

  private func node(_ classes: [String] = [], text: String = "", _ children: [Node] = []) -> Node {
    Node(classes: classes, text: { text }, children: { children })
  }
  /// A message whose text must never be read.
  private var message: Node {
    Node(classes: [SignalDisappearing.messageClass], text: { XCTFail("message text read"); return "" }, children: { [] })
  }
  private var timerOn: Node { node([SignalDisappearing.timerOnClass]) }
  private var timerOff: Node { node([SignalDisappearing.timerOffClass]) }

  private func window(header: String, timeline: [Node]) -> Node {
    node([], [
      node(["module-ConversationHeader__header--clickable"], text: header),
      node([SignalDisappearing.timelineClass], timeline),
    ])
  }

  func testHeaderTimerMeansOn() {
    XCTAssertTrue(SignalDisappearing.shows(window(header: "Alex · 8 hours", timeline: [message])))
    XCTAssertTrue(SignalDisappearing.shows(window(header: "Sam 1 day", timeline: [])))
    XCTAssertFalse(SignalDisappearing.shows(window(header: "Alex", timeline: [message, message])))
  }

  func testMessagesAfterTimerNotice() {
    // Timer on, then a message: a disappearing message is in view.
    XCTAssertTrue(SignalDisappearing.shows(window(header: "Alex", timeline: [message, timerOn, message])))
    // Turned on then off before any message: none of these disappear.
    XCTAssertFalse(SignalDisappearing.shows(window(header: "Alex", timeline: [message, timerOn, timerOff, message])))
    // A timer notice with nothing after it: nothing disappearing is visible (and the header says off).
    XCTAssertFalse(SignalDisappearing.shows(window(header: "Alex", timeline: [message, timerOn])))
    // On → messages → off: the earlier ones are still disappearing.
    XCTAssertTrue(SignalDisappearing.shows(window(header: "Alex", timeline: [timerOn, message, timerOff, message])))
  }

  func testUnreadableChatCountsAsDisappearing() {
    // No message list found (Signal slow to answer, mid-render, or another view): can't tell, so pause.
    let noTimeline = node([], [node(["module-ConversationHeader__header--clickable"], text: "Alex"), timerOn, message])
    XCTAssertEqual(SignalDisappearing.verdict(noTimeline), .unknown)
    XCTAssertTrue(SignalDisappearing.shows(noTimeline))
    // No header found either.
    XCTAssertEqual(SignalDisappearing.verdict(node([], [node([SignalDisappearing.timelineClass], [message])])), .unknown)
    // Empty tree (reads timed out).
    XCTAssertTrue(SignalDisappearing.shows(node()))
    // Fully read and nothing disappearing: clear.
    XCTAssertEqual(SignalDisappearing.verdict(window(header: "Alex", timeline: [message])), .clear)
  }

  func testDurations() {
    for s in ["8 hours", "1 day", "30 seconds", "4 weeks", "5 minutes"] { XCTAssertTrue(SignalDisappearing.isDuration(s), s) }
    for s in ["Alex", "Notes to self", "2026"] { XCTAssertFalse(SignalDisappearing.isDuration(s), s) }
  }
}

/// Runs the real guard against Signal on this Mac. Opt in: OPTICON_SIGNAL_PROBE=1. Prints counts only.
final class SignalGuardProbe: XCTestCase {
  func testProbeRunningSignal() async throws {
    guard ProcessInfo.processInfo.environment["OPTICON_SIGNAL_PROBE"] == "1" else { throw XCTSkip("set OPTICON_SIGNAL_PROBE=1") }
    print("SIGNAL AX trusted:", AXIsProcessTrusted())
    if let pid = NSRunningApplication.runningApplications(withBundleIdentifier: SignalDisappearing.bundleID).first?.processIdentifier {
      let app = AXUIElementCreateApplication(pid)
      AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      try await Task.sleep(nanoseconds: 800_000_000)
      let windows = (SignalDisappearing.attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
      for w in windows {
        print("SIGNAL window id:", WebsiteGuard.windowID(of: w).map(String.init) ?? "nil",
              "shows disappearing:", SignalDisappearing.shows(SignalDisappearing.node(w)))
      }
      print("SIGNAL AX windows:", windows.count)
    }
    if let pid = NSRunningApplication.runningApplications(withBundleIdentifier: SignalDisappearing.bundleID).first?.processIdentifier {
      let app = AXUIElementCreateApplication(pid)
      AXUIElementSetMessagingTimeout(app, 0.4)
      var tally: [String: Int] = [:]
      for _ in 0..<30 {
        for w in (SignalDisappearing.attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
          tally["\(SignalDisappearing.verdict(SignalDisappearing.node(w)))", default: 0] += 1
        }
        try await Task.sleep(nanoseconds: 300_000_000)
      }
      print("SIGNAL verdicts over 30 checks:", tally)
    }
    let guardian = SignalGuard()
    for i in 1...3 {
      let blocked = await guardian.blockedWindows()
      let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
      let pid = NSRunningApplication.runningApplications(withBundleIdentifier: SignalDisappearing.bundleID).first?.processIdentifier
      let onScreen = list.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }.count
      print("SIGNAL check \(i): \(onScreen) Signal window(s) on screen, \(blocked.count) would pause recording")
      try await Task.sleep(nanoseconds: 1_200_000_000)
    }
  }
}
