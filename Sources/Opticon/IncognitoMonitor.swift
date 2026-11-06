import AppKit
import ApplicationServices
import Carbon
import Combine
import Foundation

/// Watches browsers for private windows: Chrome Incognito, Safari Private Browsing, Firefox
/// Private Browsing (and Chromium/Firefox relatives).
///
/// Every supported browser marks private windows in the window title, so detection reads titles:
/// - Firefox: "Page — Private Browsing" (in the system window list; needs no extra permission)
/// - Safari: "Page, Private Browsing" (accessibility title)
/// - Chrome: "Page - Google Chrome (Incognito)" (accessibility title)
///
/// It's event-driven rather than polled: accessibility notifications (window created, focus
/// changed), app launch/quit and Space changes trigger a re-check, plus a cheap 5 s safety net.
/// Each captured frame compares the browsers' window list (cheap, never blocks); if windows
/// changed and haven't been checked yet, that frame is skipped. Titles are read on a background
/// queue, since an unresponsive app can make accessibility calls hang.
@MainActor
final class IncognitoMonitor: ObservableObject {
  enum Status: Equatable {
    case clear               // no supported browser has a private window
    case incognitoOpen       // a private window is open (see `privateBrowser`, `privateWindowVisible`)
    case needsPermission     // a browser is running that we can't check (fail safe: treated as private)
    case checking            // browser windows changed and haven't been checked yet (frames are skipped)
    case unresponsive        // a browser hasn't answered for a while (fail safe: treated as private)
  }

  @Published private(set) var status: Status = .clear
  /// Which browser has the private window, for the menu ("Safari", "Google Chrome", …).
  @Published private(set) var privateBrowser: String?
  /// What permission is missing when `status == .needsPermission`.
  @Published private(set) var missingPermission: String?
  /// The private windows while `status == .incognitoOpen`; nil if one couldn't be located (then it
  /// counts as visible: fail closed).
  private(set) var privateWindowIDs: Set<CGWindowID>?

  /// A private window can be seen right now: on screen and not entirely covered by other windows.
  /// Recording pauses only then (a covered, minimized or other-Space one is left out of the frame).
  var privateWindowVisible: Bool {
    guard status == .incognitoOpen else { return false }
    guard let ids = privateWindowIDs else { return true }
    return !ScreenWindows.uncovered(ScreenWindows.list()) { ids.contains($0.id) }.isEmpty
  }

  nonisolated static let chromeBundleIDs = [
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
  ]

  private static let answerTimeout: TimeInterval = 3

  private var timer: Timer?
  private let worker = DispatchQueue(label: "opticon.private-windows", qos: .userInitiated)
  private let chromeQuery = ChromeQuery()
  private var checkedFingerprint: [CGWindowID]?
  private var checkStartedAt: Date?
  private var recheckRequested = false
  private var observers: [pid_t: AXObserver] = [:]
  private var workspaceTokens: [NSObjectProtocol] = []

  func start() {
    guard timer == nil else { return }
    // Safety net only; the real triggers are the notifications below and each captured frame.
    var ticks = 0
    let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        ticks += 1
        _ = self?.refresh(force: ticks % 6 == 0)  // full re-check every 30 s
      }
    }
    t.tolerance = 1
    RunLoop.main.add(t, forMode: .common)
    timer = t

    let nc = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                 NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
      workspaceTokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.syncObservers()
          self?.axNotification()
        }
      })
    }
    syncObservers()
    refresh(force: true)
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    for t in workspaceTokens { NSWorkspace.shared.notificationCenter.removeObserver(t) }
    workspaceTokens.removeAll()
    for (_, o) in observers {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .defaultMode)
    }
    observers.removeAll()
    status = .clear
  }

  /// Kept for callers.
  @discardableResult
  func refreshIfStale(maxAge: TimeInterval = 0.5) -> Status { refresh() }

  /// Non-blocking. Returns the status to use right now; starts a background check when the
  /// browsers' windows changed (or when forced by a notification).
  @discardableResult
  func refresh(force: Bool = false) -> Status {
    let browsers = runningBrowsers()
    guard !browsers.isEmpty else {
      checkedFingerprint = nil
      set(.clear, browser: nil)
      return status
    }
    let fingerprint = windowFingerprint(pids: Set(browsers.map(\.pid)))

    if let started = checkStartedAt {
      if Date().timeIntervalSince(started) > Self.answerTimeout { set(.unresponsive, browser: nil) }
      if force || fingerprint != checkedFingerprint { recheckRequested = true }
      // Windows changed while the check was running: the new ones aren't covered by it.
      if fingerprint != checkedFingerprint, status == .clear { set(.checking, browser: nil) }
      return status
    }
    guard force || fingerprint != checkedFingerprint else { return status }
    // Unchecked windows: don't record until we know what they are.
    if fingerprint != checkedFingerprint, status == .clear { set(.checking, browser: nil) }
    check(browsers, fingerprint: fingerprint)
    return status
  }

  private func check(_ browsers: [RunningBrowser], fingerprint: [CGWindowID]) {
    checkStartedAt = Date()
    let axTrusted = AXIsProcessTrusted()
    let chromeQuery = chromeQuery
    worker.async {
      let result = PrivateWindowDetector.evaluate(browsers, axTrusted: axTrusted, chromeQuery: chromeQuery)
      DispatchQueue.main.async {
        MainActor.assumeIsolated { [weak self] in
          guard let self else { return }
          self.checkStartedAt = nil
          switch result {
          case .clear:
            self.set(.clear, browser: nil)
            self.checkedFingerprint = fingerprint
          case .privateWindow(let name, let ids):
            self.privateWindowIDs = ids
            self.set(.incognitoOpen, browser: name)
            self.checkedFingerprint = fingerprint
          case .cannotCheck(let what):
            self.missingPermission = what
            self.set(.needsPermission, browser: nil)
            self.checkedFingerprint = nil
          case .unreadable, .untitled:
            // Couldn't read every window's title (busy browser, or a window too new to have one):
            // don't record until it can be read. A browser that stays unreadable shows as
            // unresponsive; windows that stay untitled can't be private ones and are accepted.
            self.unreadableStreak += 1
            if result == .untitled, self.unreadableStreak > Self.maxUntitledRetries {
              self.set(.clear, browser: nil)
              self.checkedFingerprint = fingerprint
            } else {
              self.set(self.unreadableStreak > Self.maxUnreadableRetries ? .unresponsive : .checking, browser: nil)
              self.checkedFingerprint = nil
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                MainActor.assumeIsolated { _ = self?.refresh(force: true) }
              }
            }
          }
          if result != .unreadable, result != .untitled { self.unreadableStreak = 0 }
          if self.recheckRequested {
            self.recheckRequested = false
            self.refresh(force: true)
          }
        }
      }
    }
  }

  private var unreadableStreak = 0
  private static let maxUntitledRetries = 4
  private static let maxUnreadableRetries = 6

  private func set(_ s: Status, browser: String?) {
    if status != s { status = s }
    if privateBrowser != browser { privateBrowser = browser }
    if s != .needsPermission, missingPermission != nil { missingPermission = nil }
  }

  // MARK: Accessibility notifications

  /// One AX observer per running browser: new windows, focus moving (e.g. when a window closes).
  private func syncObservers() {
    guard AXIsProcessTrusted() else { return }
    let pids = Set(runningBrowsers().map(\.pid))
    for (pid, o) in observers where !pids.contains(pid) {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .defaultMode)
      observers[pid] = nil
    }
    for pid in pids where observers[pid] == nil {
      var observer: AXObserver?
      guard AXObserverCreate(pid, privateWindowAXCallback, &observer) == .success, let observer else { continue }
      let app = AXUIElementCreateApplication(pid)
      let refcon = Unmanaged.passUnretained(self).toOpaque()
      // Not title changes: Chrome retitles windows constantly, and a window's private mode is
      // fixed when it opens.
      for n in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
        AXObserverAddNotification(observer, app, n as CFString, refcon)
      }
      CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
      observers[pid] = observer
    }
  }

  private var coalesceScheduled = false

  /// Bursts of notifications (opening a window fires several) become one check, plus one a
  /// second later in case the new window's title wasn't set yet.
  fileprivate func axNotification() {
    guard !coalesceScheduled else { return }
    coalesceScheduled = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.coalesceScheduled = false
        self.refresh(force: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
          MainActor.assumeIsolated { _ = self?.refresh(force: true) }
        }
      }
    }
  }

  // MARK: Helpers

  struct RunningBrowser: Sendable {
    let pid: pid_t
    let bundleID: String
    let name: String
  }

  private func runningBrowsers() -> [RunningBrowser] {
    NSWorkspace.shared.runningApplications.compactMap { app in
      guard let id = app.bundleIdentifier, !app.isTerminated, PrivateWindowDetector.kind(of: id) != nil else { return nil }
      return RunningBrowser(pid: app.processIdentifier, bundleID: id, name: app.localizedName ?? id)
    }
  }

  /// Window ID → (owner pid, is a normal-level window). Window IDs are never reused while
  /// the system is up, so entries only need adding (and pruning when windows go away).
  private var windowOwners: [CGWindowID: (pid: pid_t, normal: Bool)] = [:]

  /// Sorted IDs of every browser window, including minimized and off-screen ones. Uses the
  /// ID-only window list (cheap) and describes only windows it hasn't seen before.
  private func windowFingerprint(pids: Set<pid_t>) -> [CGWindowID] {
    guard !pids.isEmpty, let ids = WindowIDs.all() else { return [] }
    let unknown = ids.filter { windowOwners[$0] == nil }
    if !unknown.isEmpty {
      var ptrs: [UnsafeRawPointer?] = unknown.map { UnsafeRawPointer(bitPattern: UInt($0)) }
      let arr = ptrs.withUnsafeMutableBufferPointer { CFArrayCreate(nil, $0.baseAddress, $0.count, nil) }
      if let arr, let info = CGWindowListCreateDescriptionFromArray(arr) as? [[String: Any]] {
        for w in info {
          guard let id = w[kCGWindowNumber as String] as? CGWindowID, let pid = w[kCGWindowOwnerPID as String] as? pid_t
          else { continue }
          windowOwners[id] = (pid, (w[kCGWindowLayer as String] as? Int) == 0)
        }
      }
    }
    if windowOwners.count > ids.count * 2 + 500 {
      let live = Set(ids)
      windowOwners = windowOwners.filter { live.contains($0.key) }
    }
    return ids.filter { id in windowOwners[id].map { $0.normal && pids.contains($0.pid) } ?? false }.sorted()
  }

  var isChromeRunning: Bool {
    NSWorkspace.shared.runningApplications.contains { Self.chromeBundleIDs.contains($0.bundleIdentifier ?? "") }
  }

  static var isChromeInstalled: Bool {
    chromeBundleIDs.contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
  }

  /// Triggers the macOS "Opticon wants to control Google Chrome" prompt (only used as a fallback
  /// when Accessibility is off). Returns true when access is granted.
  func requestPermission() async -> Bool {
    let ids = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).filter { Self.chromeBundleIDs.contains($0) }
    guard !ids.isEmpty else { return false }
    let results = await Task.detached { ids.map { ChromeQuery.permission(for: $0, askUser: true) } }.value
    refresh(force: true)
    return results.allSatisfy { $0 == noErr }
  }

  /// Whether Chrome automation is allowed, without blocking: nil if Chrome isn't running or the
  /// system didn't answer within a second.
  func permissionGranted() async -> Bool? {
    let ids = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).filter { Self.chromeBundleIDs.contains($0) }
    guard !ids.isEmpty else { return nil }
    return await ChromeQuery.withTimeout(1) {
      ids.allSatisfy { ChromeQuery.permission(for: $0, askUser: false) == noErr }
    } ?? nil
  }
}

private func privateWindowAXCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
                                     _ refcon: UnsafeMutableRawPointer?) {
  guard let refcon else { return }
  let monitor = Unmanaged<IncognitoMonitor>.fromOpaque(refcon).takeUnretainedValue()
  // Registered on the main run loop.
  MainActor.assumeIsolated { monitor.axNotification() }
}

/// Decides whether a browser has a private window, from window titles.
enum PrivateWindowDetector {
  enum Kind { case chromium, safari, firefox }

  enum Result: Equatable {
    case clear
    case privateWindow(String, Set<CGWindowID>?)   // browser name; the windows (nil: one couldn't be located)
    case cannotCheck(String)     // what's missing, e.g. "Accessibility access to check Safari"
    case unreadable              // a browser's windows or titles couldn't be read right now
    case untitled                // a window has no title yet (it may be opening)
  }

  static func kind(of bundleID: String) -> Kind? {
    switch bundleID {
    case "com.apple.Safari", "com.apple.SafariTechnologyPreview": return .safari
    case "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
         "app.zen-browser.zen", "io.gitlab.librewolf-community", "net.waterfox.waterfox":
      return .firefox
    case let id where IncognitoMonitor.chromeBundleIDs.contains(id): return .chromium
    case "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
         "org.chromium.Chromium", "company.thebrowser.Browser":
      return .chromium
    default: return nil
    }
  }

  /// Title markers of private windows (English UI).
  static func isPrivateTitle(_ title: String, kind: Kind) -> Bool {
    switch kind {
    case .firefox:
      return title.hasSuffix("Private Browsing")             // "Page — Private Browsing", "Mozilla Firefox Private Browsing"
    case .safari:
      return title.hasSuffix(", Private Browsing") || title == "Private Browsing"
    case .chromium:
      return title.hasSuffix("(Incognito)")                  // Chrome: "Page - Google Chrome (Incognito)"
        || title.hasSuffix("(Private)")                       // Brave
        || title.contains("[InPrivate]") || title.hasSuffix("InPrivate")  // Edge
    }
  }

  /// Every browser's private windows (by window ID, so recording can pause only while one is visible).
  /// Fails closed: a browser that can't be checked wins over private windows found elsewhere (it always
  /// pauses), and a private window whose ID can't be found makes the IDs nil (it counts as visible).
  static func evaluate(_ browsers: [IncognitoMonitor.RunningBrowser], axTrusted: Bool, chromeQuery: ChromeQuery) -> Result {
    let cgWindows = windowTitlesByPID()
    var missing: String?
    var unreadable = false, untitled = false
    var privateName: String?
    var ids: Set<CGWindowID>? = []
    func found(_ name: String, _ id: CGWindowID?) {
      privateName = privateName ?? name
      if let id { ids?.insert(id) } else { ids = nil }
    }
    for b in browsers {
      guard let kind = kind(of: b.bundleID) else { continue }
      // System window list titles (Firefox puts the marker there; needs only Screen Recording).
      for w in cgWindows[b.pid] ?? [] where isPrivateTitle(w.title, kind: kind) { found(b.name, w.id) }
      if kind == .firefox { continue }

      if axTrusted {
        // A failed read is not "no private window": fail closed.
        guard let windows = axWindows(pid: b.pid) else { unreadable = true; continue }
        for w in windows where w.title.map({ isPrivateTitle($0, kind: kind) }) ?? false { found(b.name, w.id) }
        if windows.contains(where: { ($0.title ?? "").isEmpty }) { untitled = true }
      } else if IncognitoMonitor.chromeBundleIDs.contains(b.bundleID) {
        // No Accessibility: ask Chrome over Apple Events (the older way; it can't say which windows).
        switch chromeQuery.checkSync(bundleID: b.bundleID) {
        case .incognito: found(b.name, nil)
        case .clear: break
        case .notPermitted, .failed: missing = missing ?? "Accessibility access (or Automation access to Chrome)"
        }
      } else {
        missing = missing ?? "Accessibility access to check \(b.name)"
      }
    }
    if let missing { return .cannotCheck(missing) }
    if unreadable { return .unreadable }
    if let privateName { return .privateWindow(privateName, ids) }
    if untitled { return .untitled }
    return .clear
  }

  private static func windowTitlesByPID() -> [pid_t: [(title: String, id: CGWindowID)]] {
    guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return [:] }
    var out: [pid_t: [(title: String, id: CGWindowID)]] = [:]
    for w in list where (w[kCGWindowLayer as String] as? Int) == 0 {
      guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, let name = w[kCGWindowName as String] as? String,
        !name.isEmpty, let id = w[kCGWindowNumber as String] as? CGWindowID
      else { continue }
      out[pid, default: []].append((name, id))
    }
    return out
  }

  /// An app's windows, including minimized ones: title (nil if missing) and window ID (nil if it
  /// can't be found). nil when the window list itself can't be read. Bounded by a messaging timeout.
  private static func axWindows(pid: pid_t) -> [(title: String?, id: CGWindowID?)]? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    var value: AnyObject?
    let err = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
    if err == .noValue { return [] }  // no windows
    guard err == .success, let windows = value as? [AXUIElement] else { return nil }
    var out: [(title: String?, id: CGWindowID?)] = []
    for w in windows {
      var t: AnyObject?
      switch AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t) {
      case .success: out.append((t as? String, WebsiteGuard.windowID(of: w)))
      case .noValue, .attributeUnsupported: out.append((nil, WebsiteGuard.windowID(of: w)))
      default: return nil  // timed out / cannot complete
      }
    }
    return out
  }
}

/// Talks to Chrome over Apple Events (fallback when Accessibility is off). Only ever used from
/// one background queue.
final class ChromeQuery: @unchecked Sendable {
  enum Answer: Equatable { case incognito, clear, notPermitted, failed }

  private var scripts: [String: NSAppleScript] = [:]

  func checkSync(bundleID: String) -> Answer {
    switch Self.permission(for: bundleID, askUser: false) {
    case noErr:
      switch countIncognitoWindows(bundleID: bundleID) {
      case .some(let n) where n > 0: return .incognito
      case .some: return .clear
      case .none: return .failed
      }
    case OSStatus(procNotFound): return .clear
    default: return .notPermitted
    }
  }

  static func permission(for bundleID: String, askUser: Bool) -> OSStatus {
    let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
    guard let desc = target.aeDesc else { return OSStatus(procNotFound) }
    return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, askUser)
  }

  /// Runs `work` on a background thread and gives up waiting after `seconds` (the work itself
  /// can't be cancelled; it's abandoned).
  static func withTimeout<T: Sendable>(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> T) async -> T? {
    await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
      let once = OnceFlag()
      DispatchQueue.global(qos: .userInitiated).async {
        let v = work()
        if once.claim() { c.resume(returning: v) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
        if once.claim() { c.resume(returning: nil) }
      }
    }
  }

  private func countIncognitoWindows(bundleID: String) -> Int? {
    let script: NSAppleScript
    if let cached = scripts[bundleID] {
      script = cached
    } else {
      let source = """
        tell application id "\(bundleID)"
          with timeout of 2 seconds
            return mode of every window
          end timeout
        end tell
        """
      guard let s = NSAppleScript(source: source) else { return nil }
      var err: NSDictionary?
      s.compileAndReturnError(&err)
      if err != nil { return nil }
      scripts[bundleID] = s
      script = s
    }
    var err: NSDictionary?
    let out = script.executeAndReturnError(&err)
    if err != nil { return nil }
    let n = out.numberOfItems
    guard n > 0 else { return 0 }
    return (1...n).filter { out.atIndex($0)?.stringValue == "incognito" }.count
  }
}

/// Lets exactly one of several racing callbacks win.
final class OnceFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var done = false
  func claim() -> Bool {
    lock.withLock {
      if done { return false }
      done = true
      return true
    }
  }
}

/// `CGWindowListCreate` (IDs only, much cheaper than full window descriptions) isn't exposed to
/// Swift; it's a plain C function in CoreGraphics, so call it through dlsym.
enum WindowIDs {
  private typealias Create = @convention(c) (UInt32, UInt32) -> Unmanaged<CFArray>?
  private static let create: Create? = {
    guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreate") else { return nil }  // RTLD_DEFAULT
    return unsafeBitCast(sym, to: Create.self)
  }()

  /// Every window ID (all layers, on and off screen).
  static func all() -> [CGWindowID]? {
    guard let create, let arr = create(CGWindowListOption.optionAll.rawValue, kCGNullWindowID)?.takeRetainedValue() else {
      // Fallback: the full (slower) list.
      return (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]])?
        .compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
    }
    return (0..<CFArrayGetCount(arr)).map { i in
      CGWindowID(UInt(bitPattern: CFArrayGetValueAtIndex(arr, i)))
    }
  }
}

/// Detects Photos showing its Hidden or Recently Deleted album, from the selected sidebar item
/// (read through Accessibility). While it does, Photos' windows are left out of the capture.
enum PhotosSensitiveDetector {
  static let bundleID = "com.apple.Photos"
  /// Sidebar items whose contents are private (English UI).
  static let sensitiveItems: Set<String> = ["Hidden", "Recently Deleted"]

  /// The selected sidebar item's title, or nil if it can't be read.
  static func selectedSidebarItem(pid: pid_t) -> String? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    for window in elements(app, kAXWindowsAttribute) {
      // The sidebar is the window's outline; breadth-first, shallow.
      var queue: [(AXUIElement, Int)] = [(window, 0)]
      var seen = 0
      while !queue.isEmpty, seen < 400 {
        let (el, depth) = queue.removeFirst()
        seen += 1
        if (value(el, kAXRoleAttribute) as? String) == "AXOutline" {
          for row in elements(el, kAXSelectedRowsAttribute) {
            if let t = rowTitle(row) { return t }
          }
        }
        if depth < 8 { queue += elements(el, kAXChildrenAttribute).map { ($0, depth + 1) } }
      }
    }
    return nil
  }

  private static func rowTitle(_ row: AXUIElement) -> String? {
    var queue: [(AXUIElement, Int)] = [(row, 0)]
    while !queue.isEmpty {
      let (el, d) = queue.removeFirst()
      for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
        if let s = value(el, key) as? String, !s.isEmpty { return s }
      }
      if d < 3 { queue += elements(el, kAXChildrenAttribute).map { ($0, d + 1) } }
    }
    return nil
  }

  private static func value(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
  }

  private static func elements(_ el: AXUIElement, _ name: String) -> [AXUIElement] {
    (value(el, name) as? [AXUIElement]) ?? []
  }
}

/// Decides, right before each capture, whether Photos must be left out of the frame.
final class PhotosGuard: @unchecked Sendable {
  private let queue = DispatchQueue(label: "opticon.photos-guard", qos: .userInitiated)
  private let lock = NSLock()
  private var busy = false

  /// True when Photos is on screen showing Hidden or Recently Deleted, or when that can't be
  /// ruled out in time (fail safe).
  func shouldHidePhotos(timeout: TimeInterval = 0.4) async -> Bool {
    guard let photos = NSRunningApplication.runningApplications(withBundleIdentifier: PhotosSensitiveDetector.bundleID).first
    else { return false }
    let pid = photos.processIdentifier
    let titles = Self.onScreenWindowTitles(pid: pid)
    guard !titles.isEmpty else { return false }  // no Photos window visible
    let start = lock.withLock { () -> Bool in
      guard !busy else { return false }
      busy = true
      return true
    }
    guard start else { return true }  // a previous check is stuck: play safe
    return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
      let once = OnceFlag()
      queue.async { [self] in
        let item = PhotosSensitiveDetector.selectedSidebarItem(pid: pid)
        lock.withLock { busy = false }
        // Sidebar unreadable (e.g. hidden): those albums show a blank window title, so treat blank as private.
        let hide = item.map { PhotosSensitiveDetector.sensitiveItems.contains($0) } ?? titles.contains("")
        if once.claim() { c.resume(returning: hide) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if once.claim() { c.resume(returning: true) }
      }
    }
  }

  private static func onScreenWindowTitles(pid: pid_t) -> [String] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { w in
      guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid, (w[kCGWindowLayer as String] as? Int) == 0 else { return nil }
      return (w[kCGWindowName as String] as? String) ?? ""
    }
  }
}

/// Finder windows showing the Trash, which pause recording while on screen.
enum TrashGuard {
  static let finderBundleID = "com.apple.finder"

  /// The Trash's window title in the user's language ("Trash", "Papelera", …).
  static let titles: Set<String> = {
    var out: Set<String> = ["Trash"]
    let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first?.path
      ?? NSHomeDirectory() + "/.Trash"
    out.insert(FileManager.default.displayName(atPath: trash))
    return out
  }()

  /// IDs of on-screen Finder windows titled like the Trash. Cheap: one window-list read, no Accessibility.
  static func windows() -> Set<CGWindowID> {
    guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: finderBundleID).first
    else { return [] }
    let pid = finder.processIdentifier
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var out = Set<CGWindowID>()
    for w in list {
      guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
        let id = w[kCGWindowNumber as String] as? CGWindowID,
        let title = w[kCGWindowName as String] as? String, isTrash(title: title)
      else { continue }
      out.insert(id)
    }
    return out
  }

  static func isTrash(title: String) -> Bool { titles.contains(title) }
}
