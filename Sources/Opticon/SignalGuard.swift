import AppKit
import ApplicationServices
import Foundation

/// Spots Signal Desktop showing disappearing messages (beta): the open chat has the timer on (its
/// header shows a duration like "8 hours"), or a message sent while a timer was on is still in view
/// (it comes after a "timer set" notice with no "timer off" since). Read through Accessibility from
/// Signal's interface; message text is never read.
enum SignalDisappearing {
  static let bundleID = "org.whispersystems.signal-desktop"

  /// Signal's class names (its web UI exposes them to Accessibility).
  static let timelineClass = "module-timeline__messages"
  static let headerPrefix = "module-ConversationHeader"
  static let timerOnClass = "SystemMessage__contents--icon-timer"
  static let timerOffClass = "SystemMessage__contents--icon-timer-disabled"
  static let messageClass = "module-message__container"

  /// A duration as Signal writes the timer ("8 hours", "1 day", "30 seconds", "4 weeks"), English UI.
  private static let duration = try! NSRegularExpression(
    pattern: #"\b\d+\s*(?:seconds?|minutes?|hours?|days?|weeks?)\b"#, options: .caseInsensitive)

  static func isDuration(_ s: String) -> Bool {
    duration.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
  }

  /// One element of the window: its classes, its own text (only read inside the header), its children.
  struct Node {
    var classes: [String]
    var text: () -> String
    var children: () -> [Node]
  }

  enum Verdict: Equatable {
    case disappearing
    case clear
    /// The chat couldn't be read (its header or message list wasn't found: Signal is slow to answer,
    /// mid-render, or showing something else). Treated like `disappearing` (fail closed).
    case unknown
  }

  /// Whether `window` shows a disappearing-messages chat or message. Walks at most `limit` elements.
  static func verdict(_ window: Node, limit: Int = 6000) -> Verdict {
    var seen = 0
    var timerOn = false   // inside the timeline: the latest timer notice so far turned it on
    var found = false, sawHeader = false, sawTimeline = false
    func walk(_ n: Node, inTimeline: Bool, inHeader: Bool) {
      guard !found, seen < limit else { return }
      seen += 1
      let timeline = inTimeline || n.classes.contains(timelineClass)
      let header = inHeader || n.classes.contains { $0.hasPrefix(headerPrefix) }
      sawTimeline = sawTimeline || timeline
      sawHeader = sawHeader || header
      if header, isDuration(n.text()) { found = true; return }
      if timeline {
        if n.classes.contains(timerOffClass) { timerOn = false }
        else if n.classes.contains(timerOnClass) { timerOn = true }
        else if n.classes.contains(messageClass), timerOn { found = true; return }
      }
      for child in n.children() { walk(child, inTimeline: timeline, inHeader: header) }
    }
    walk(window, inTimeline: false, inHeader: false)
    if found { return .disappearing }
    // Only a fully read chat (header and messages both found, the walk not cut short) counts as clear.
    return sawHeader && sawTimeline && seen < limit ? .clear : .unknown
  }

  static func shows(_ window: Node, limit: Int = 6000) -> Bool { verdict(window, limit: limit) != .clear }

  /// A node backed by an Accessibility element.
  static func node(_ el: AXUIElement) -> Node {
    Node(classes: (attr(el, "AXDOMClassList") as? [String]) ?? [],
         text: { [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute].compactMap { attr(el, $0) as? String }.joined(separator: " ") },
         children: { ((attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []).map(node) })
  }

  static func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
  }
}

/// Decides, right before each capture, which of Signal's windows show disappearing messages. Fails
/// closed: Signal windows count when they can't be checked (no Accessibility, too slow, or just after
/// asking Signal to build its accessibility tree).
final class SignalGuard: @unchecked Sendable {
  private let queue = DispatchQueue(label: "opticon.signal-guard", qos: .userInitiated)
  private let lock = NSLock()
  private var busy = false
  /// Signal processes asked to build their accessibility tree (Electron only does when asked).
  private var enabledPIDs = Set<pid_t>()

  /// IDs of Signal's on-screen windows that show disappearing messages (or can't be checked).
  func blockedWindows(timeout: TimeInterval = 0.6) async -> Set<CGWindowID> {
    guard let signal = NSRunningApplication.runningApplications(withBundleIdentifier: SignalDisappearing.bundleID).first
    else { return [] }
    let pid = signal.processIdentifier
    let onScreen = Self.onScreenWindows(pid: pid)
    guard !onScreen.isEmpty else { return [] }
    guard AXIsProcessTrusted() else { return onScreen }
    let start = lock.withLock { () -> Bool in
      guard !busy else { return false }
      busy = true
      return true
    }
    guard start else { return onScreen }  // a previous check is stuck: play safe
    return await withCheckedContinuation { (c: CheckedContinuation<Set<CGWindowID>, Never>) in
      let once = OnceFlag()
      queue.async { [self] in
        let result = check(pid: pid, onScreen: onScreen)
        lock.withLock { busy = false }
        if once.claim() { c.resume(returning: result) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if once.claim() { c.resume(returning: onScreen) }
      }
    }
  }

  private func check(pid: pid_t, onScreen: Set<CGWindowID>) -> Set<CGWindowID> {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.4)
    let first = lock.withLock { enabledPIDs.insert(pid).inserted }
    if first {
      AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      return onScreen  // the tree is still being built: this check can't be trusted yet
    }
    let windows = (SignalDisappearing.attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    guard !windows.isEmpty else { return onScreen }
    var out = Set<CGWindowID>()
    for w in windows {
      let id = WebsiteGuard.windowID(of: w)
      guard id.map({ onScreen.contains($0) }) ?? true else { continue }  // off screen: nothing to check
      if SignalDisappearing.shows(SignalDisappearing.node(w)) {
        if let id { out.insert(id) } else { return onScreen }  // can't tell which window: all of them
      }
    }
    return out
  }

  private static func onScreenWindows(pid: pid_t) -> Set<CGWindowID> {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var out = Set<CGWindowID>()
    for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
      if let id = w[kCGWindowNumber as String] as? CGWindowID { out.insert(id) }
    }
    return out
  }
}
