import AppKit
import ApplicationServices
import Foundation

/// One mouse event, in global screen points (top-left origin) with its time.
struct InputEvent: Sendable, Equatable {
  enum Kind: String, Sendable { case move, drag, down, up, scroll }
  var kind: Kind
  var time: TimeInterval        // Unix seconds
  var x: CGFloat
  var y: CGFloat
  var button: Int = 0           // 0 left, 1 right, 2+ other (clicks and drags)
  var clicks: Int = 0           // click count for `down` (2 = double-click)
  var dx: CGFloat = 0           // scroll amount (points for trackpads, lines for wheels)
  var dy: CGFloat = 0
  var precise = false           // scroll from a trackpad / Magic Mouse
  /// What was clicked, from Accessibility: role and title, e.g. "AXButton Send". Filled in shortly after.
  var target: String?
  /// Event-time ownership; never inferred later from the next screenshot's window layout.
  var ownerPID: pid_t?
  var windowID: CGWindowID?
}

/// Watches the mouse system-wide (movement, drags, clicks, scrolling) between screenshots, so each
/// frame can store what the pointer did since the previous one. Never watches the keyboard.
/// Movement that can be reproduced by straight-line interpolation is thinned out (see `simplify`).
final class InputRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var events: [InputEvent] = []
  /// Where the pointer has been in the last few minutes (moves and drags, as kept for frames: nothing over what
  /// isn't recorded), for splitting what's said into the microphone at what was pointed at (`PointedSplit`). Not
  /// taken by frames, and never stored.
  private var recentPath: [PointedSplit.Sample] = []
  private static let pathKept: TimeInterval = 300
  private var monitor: Any?
  private var localMonitor: Any?
  private let targetQueue = DispatchQueue(label: "opticon.input.targets", qos: .utility)
  /// Whether what happens over a window may be kept; `fresh` (a press) asks for nothing reused.
  var shouldRecord: @MainActor (ScreenWindows.Window, _ fresh: Bool) -> Bool = { _, _ in false }
  /// Never keep more than this many raw events (a long stretch with no frame being taken).
  private static let maxBuffered = 20_000
  /// Scroll events this close together are added up into one.
  private static let scrollMerge: TimeInterval = 0.05

  var isRunning: Bool { monitor != nil }

  func start() {
    guard monitor == nil else { return }
    let mask: NSEvent.EventTypeMask = [
      .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
      .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
      .scrollWheel,
    ]
    monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] e in
      MainActor.assumeIsolated { self?.record(e) }
    }
    // A global monitor is given only what's sent to other apps. While Opticon is the active app (its transcript window
    // open, Settings), the mouse's events are sent to it, over other apps' windows too: none were kept, a frame's trail
    // empty however much the mouse moved. They're seen here (what's over Opticon's own windows is still left out).
    localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] e in
      MainActor.assumeIsolated { self?.record(e) }
      return e
    }
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    localMonitor = nil
    lock.withLock { events.removeAll(); recentPath.removeAll() }
  }

  /// Drops everything buffered (e.g. recording was paused, so none of it belongs to a frame).
  func discard() { lock.withLock { events.removeAll(); recentPath.removeAll() } }

  /// Where the pointer was between two times (of the last few minutes).
  func pointerPath(from: TimeInterval, to: TimeInterval) -> [PointedSplit.Sample] {
    lock.withLock { recentPath.filter { $0.time >= from && $0.time <= to } }
  }

  @MainActor private func record(_ e: NSEvent) {
    // Global events carry screen coordinates (bottom-left origin); flip to the window server's
    // top-left origin, which is what window bounds and display bounds use.
    // (One of Opticon's own, from the local monitor: its point in that window, on the screen.)
    let p = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? e.locationInWindow
    let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
    let x = p.x, y = primaryHeight - p.y
    guard let owner = cachedOwner(at: CGPoint(x: x, y: y), fresh: e.type == .leftMouseDown || e.type == .rightMouseDown || e.type == .otherMouseDown)
    else { return }
    // The event's own time (seconds since boot) as wall-clock time.
    let now = Date().timeIntervalSince1970 - max(0, ProcessInfo.processInfo.systemUptime - e.timestamp)
    var ev: InputEvent
    switch e.type {
    case .mouseMoved: ev = InputEvent(kind: .move, time: now, x: x, y: y)
    case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
      ev = InputEvent(kind: .drag, time: now, x: x, y: y, button: e.buttonNumber)
    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
      ev = InputEvent(kind: .down, time: now, x: x, y: y, button: e.buttonNumber, clicks: e.clickCount)
    case .leftMouseUp, .rightMouseUp, .otherMouseUp:
      ev = InputEvent(kind: .up, time: now, x: x, y: y, button: e.buttonNumber)
    case .scrollWheel:
      ev = InputEvent(kind: .scroll, time: now, x: x, y: y, dx: e.scrollingDeltaX, dy: e.scrollingDeltaY,
                      precise: e.hasPreciseScrollingDeltas)
    default: return
    }
    ev.ownerPID = owner.pid
    ev.windowID = owner.id
    lock.withLock {
      // A burst of scroll events at one spot becomes one, with the amounts added up.
      if ev.kind == .scroll, var last = events.last, last.kind == .scroll, ev.time - last.time < Self.scrollMerge,
        last.precise == ev.precise, last.windowID == ev.windowID, last.ownerPID == ev.ownerPID
      {
        last.dx += ev.dx
        last.dy += ev.dy
        last.time = ev.time
        events[events.count - 1] = last
        return
      }
      events.append(ev)
      if events.count > Self.maxBuffered { events.removeFirst(events.count - Self.maxBuffered) }
      if ev.kind == .move || ev.kind == .drag {
        recentPath.append(.init(time: ev.time, x: ev.x, y: ev.y))
        if recentPath.count > 4_096, let i = recentPath.firstIndex(where: { $0.time >= ev.time - Self.pathKept }), i > 0 {
          recentPath.removeFirst(i)
        }
      }
    }
    if ev.kind == .down { lookUpTarget(of: ev) }
  }

  /// The window list and each window's `shouldRecord` answer, reused for `reuseFor` seconds. Pointer
  /// movement sends 60–120 events a second, and each answer takes several window-list queries (the
  /// private-window and folder checks); asked per event, that was most of Opticon's CPU while the mouse
  /// moved. Presses always ask afresh. (Each frame still checks again before keeping any of it.)
  private static let reuseFor: TimeInterval = 0.1
  @MainActor private var listedAt: TimeInterval = -.infinity
  @MainActor private var listed: [ScreenWindows.Window] = []
  @MainActor private var answers: [CGWindowID: Bool] = [:]

  /// The window under the point, if what happens over it may be recorded.
  @MainActor private func cachedOwner(at point: CGPoint, fresh: Bool) -> ScreenWindows.Window? {
    let now = ProcessInfo.processInfo.systemUptime
    if fresh || now - listedAt > Self.reuseFor {
      listed = ScreenWindows.list()
      answers.removeAll()
      listedAt = now
    }
    guard let owner = listed.first(where: { $0.layer >= 0 && $0.alpha > 0 && $0.frame.contains(point) }) else { return nil }
    if let known = answers[owner.id] { return known ? owner : nil }
    let ok = shouldRecord(owner, fresh)
    answers[owner.id] = ok
    return ok ? owner : nil
  }

  /// Forgets the reused window list and answers (recording paused or resumed, or the rules changed).
  @MainActor func forgetAnswers() {
    listedAt = -.infinity
    answers.removeAll()
  }

  static func owner(at point: CGPoint) -> ScreenWindows.Window? {
    ScreenWindows.list().first { $0.layer >= 0 && $0.alpha > 0 && $0.frame.contains(point) }
  }

  /// Fills in what was clicked (off the event thread; Accessibility calls can be slow).
  private func lookUpTarget(of ev: InputEvent) {
    guard AXIsProcessTrusted() else { return }
    targetQueue.async { [weak self] in
      guard let owner = Self.owner(at: CGPoint(x: ev.x, y: ev.y)),
        owner.id == ev.windowID, owner.pid == ev.ownerPID else { return }
      guard let target = Self.element(atX: Float(ev.x), y: Float(ev.y)) else { return }
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, let current = Self.owner(at: CGPoint(x: ev.x, y: ev.y)),
            current == owner, self.shouldRecord(current, true) else { return }
          self.lock.withLock {
            guard let i = self.events.lastIndex(where: { $0.kind == .down && $0.time == ev.time }) else { return }
            self.events[i].target = SecretPatterns.scrub(target)
          }
        }
      }
    }
  }

  /// "AXButton Send" for the element at a point; nil for password fields (never describe those).
  static func element(atX x: Float, y: Float) -> String? {
    AX.limitWaiting()  // (not set here: a timeout on the system-wide element is every call's)
    let system = AXUIElementCreateSystemWide()
    var el: AXUIElement?
    guard AXUIElementCopyElementAtPosition(system, x, y, &el) == .success, let el else { return nil }
    func attr(_ name: String) -> String? { AX.value(el, name) as? String }
    let role = attr(kAXRoleAttribute) ?? ""
    if role == "AXSecureTextField" || attr(kAXSubroleAttribute) == "AXSecureTextField" { return nil }
    let label = [attr(kAXTitleAttribute), attr(kAXDescriptionAttribute), attr(kAXHelpAttribute)]
      .compactMap { $0 }.first { !$0.isEmpty }
    // Text field contents aren't a label; don't store what's typed in them.
    let isTextInput = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role)
    let text = isTextInput ? nil : label.map { String($0.prefix(80)) }
    return [role, text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ").nilIfEmpty
  }

  /// Takes the events up to `time` (removing them), keeping only those after `since`.
  func take(upTo time: TimeInterval, since: TimeInterval) -> [InputEvent] {
    lock.withLock {
      let n = events.firstIndex { $0.time > time } ?? events.count
      let taken = events[..<n].filter { $0.time > since }
      events.removeFirst(n)
      return Array(taken)
    }
  }

  // MARK: Thinning movement

  /// Removes movement points that straight-line interpolation (in time) reproduces within
  /// `tolerance` points: a steady sweep keeps its ends, a curve or a change of speed keeps the
  /// points that shape it. Clicks, scrolls and the ends of each movement run are always kept.
  static func simplify(_ events: [InputEvent], tolerance: CGFloat = 2) -> [InputEvent] {
    var out: [InputEvent] = []
    var run: [InputEvent] = []
    func flush() {
      out += thin(run, tolerance: tolerance)
      run.removeAll()
    }
    for e in events {
      if e.kind == .move || e.kind == .drag,
        run.isEmpty || (run[0].kind == e.kind && run[0].ownerPID == e.ownerPID && run[0].windowID == e.windowID) {
        run.append(e)
      } else {
        flush()
        if e.kind == .move || e.kind == .drag { run.append(e) } else { out.append(e) }
      }
    }
    flush()
    return out
  }

  /// Douglas–Peucker, where a point's error is its distance from where linear interpolation between
  /// the kept neighbors puts the pointer *at that point's time*.
  private static func thin(_ pts: [InputEvent], tolerance: CGFloat) -> [InputEvent] {
    guard pts.count > 2 else { return pts }
    var keep = [Bool](repeating: false, count: pts.count)
    keep[0] = true
    keep[pts.count - 1] = true
    var stack = [(0, pts.count - 1)]
    while let (a, b) = stack.popLast() {
      guard b > a + 1 else { continue }
      let pa = pts[a], pb = pts[b]
      let span = pb.time - pa.time
      var worst = -1, worstErr: CGFloat = 0
      for i in (a + 1)..<b {
        let f = span > 0 ? CGFloat((pts[i].time - pa.time) / span) : 0.5
        let ex = pa.x + (pb.x - pa.x) * f - pts[i].x, ey = pa.y + (pb.y - pa.y) * f - pts[i].y
        let err = (ex * ex + ey * ey).squareRoot()
        if err > worstErr { worstErr = err; worst = i }
      }
      if worstErr > tolerance, worst > 0 {
        keep[worst] = true
        stack.append((a, worst))
        stack.append((worst, b))
      }
    }
    return pts.indices.filter { keep[$0] }.map { pts[$0] }
  }

  // MARK: Storing

  /// Event codes in the stored arrays.
  static func code(_ k: InputEvent.Kind) -> Int {
    switch k {
    case .move: return 0
    case .drag: return 1
    case .down: return 2
    case .up: return 3
    case .scroll: return 4
    }
  }

  /// What's stored with a frame: a JSON list of compact integer arrays, one per event,
  ///   [E, T, X, Y, ...]
  /// E: event code (0 move, 1 drag, 2 down, 3 up, 4 scroll); T: milliseconds relative to the frame's
  /// capture (negative = before it); X, Y: position in the saved frame's pixels (outside the image =
  /// the pointer was on another display). Then by kind:
  ///   drag, up: [.., button]           down: [.., button, clicks, "target"?]
  ///   scroll:   [.., dx, dy, trackpad]  (amount in points on a trackpad (trackpad = 1), else lines)
  /// button: 0 left, 1 right, 2+ other. "target" (what was clicked, from Accessibility) is the only
  /// non-integer and only appears on clicks.
  static func json(_ events: [InputEvent], frameTime: TimeInterval, display: CGRect, frameSize: CGSize) -> String? {
    guard !events.isEmpty, display.width > 0, display.height > 0 else { return nil }
    let sx = frameSize.width / display.width, sy = frameSize.height / display.height
    func i(_ v: Double) -> String { String(Int(v.rounded())) }
    func str(_ v: String) -> String {
      (try? JSONSerialization.data(withJSONObject: v, options: .fragmentsAllowed)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }
    let items: [String] = events.map { e in
      var f = [String(code(e.kind)), i((e.time - frameTime) * 1000),
               i(Double((e.x - display.minX) * sx)), i(Double((e.y - display.minY) * sy))]
      switch e.kind {
      case .drag, .up: f.append(String(e.button))
      case .down:
        f += [String(e.button), String(max(1, e.clicks))]
        if let t = e.target { f.append(str(SecretPatterns.scrub(t))) }
      case .scroll: f += [i(Double(e.dx)), i(Double(e.dy)), e.precise ? "1" : "0"]
      case .move: break
      }
      return "[" + f.joined(separator: ",") + "]"
    }
    return "[" + items.joined(separator: ",") + "]"
  }
}

extension InputRecorder {
  /// One event as stored with a frame (see `json`): its time relative to the frame's capture and its place in the
  /// frame's pixels.
  struct StoredEvent: Equatable, Sendable {
    var kind: InputEvent.Kind
    var ms: Int
    var x: Double, y: Double
    var button = 0, clicks = 0
    var target: String?
    var dx = 0.0, dy = 0.0
    var trackpad = false
  }

  /// What `json` wrote, read back (nothing for what can't be read).
  static func stored(_ json: String) -> [StoredEvent] {
    guard let data = json.data(using: .utf8), let rows = try? JSONSerialization.jsonObject(with: data) as? [[Any]] else { return [] }
    let kinds: [InputEvent.Kind] = [.move, .drag, .down, .up, .scroll]
    return rows.compactMap { row in
      func num(_ i: Int) -> Double? { row.indices.contains(i) ? (row[i] as? NSNumber)?.doubleValue : nil }
      guard let code = num(0).map(Int.init), kinds.indices.contains(code), let ms = num(1), let x = num(2), let y = num(3) else { return nil }
      var e = StoredEvent(kind: kinds[code], ms: Int(ms), x: x, y: y)
      switch e.kind {
      case .drag, .up: e.button = Int(num(4) ?? 0)
      case .down:
        e.button = Int(num(4) ?? 0)
        e.clicks = Int(num(5) ?? 1)
        e.target = row.indices.contains(6) ? row[6] as? String : nil
      case .scroll:
        e.dx = num(4) ?? 0
        e.dy = num(5) ?? 0
        e.trackpad = (num(6) ?? 0) != 0
      case .move: break
      }
      return e
    }
  }
}

private extension String {
  var nilIfEmpty: String? { isEmpty ? nil : self }
}
