import os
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
  /// Which browser didn't answer, and how, while `status == .unresponsive` (for the menu, and the log).
  @Published private(set) var unresponsive: (browser: String?, why: String)?
  /// The private windows while `status == .incognitoOpen`; nil if one couldn't be located (then it
  /// counts as visible: fail closed).
  private(set) var privateWindowIDs: Set<CGWindowID>? = []
  /// A browser's windows have changed since they were last checked (a check is on its way): no frame
  /// until it's done, whatever the status. With a private window already open (and hidden), a new
  /// window doesn't change the status, but it may be another private one.
  private(set) var hasUncheckedWindows = false

  /// A private window can be seen right now: on screen and not entirely covered by other windows.
  /// Recording pauses only then (a covered, minimized or other-Space one is left out of the frame).
  var privateWindowVisible: Bool { privateWindowVisible(in: nil) }

  /// The same, judged from `windows` (`ScreenWindows.list()`, read for a frame's other checks too) if given.
  func privateWindowVisible(in windows: [ScreenWindows.Window]?) -> Bool {
    guard status == .incognitoOpen else { return false }
    guard let ids = privateWindowIDs else { return true }
    return !ScreenWindows.uncovered(windows ?? ScreenWindows.list()) { ids.contains($0.id) }.isEmpty
  }

  nonisolated static let chromeBundleIDs = Browsers.chrome

  /// How long a check may take before the browser counts as not answering. Only matters while it has
  /// a window that hasn't been checked (frames wait for that anyway): with only checked ones, what
  /// was found stands (`known`).
  private static let answerTimeout: TimeInterval = 10

  private var timer: Timer?
  private let worker = DispatchQueue(label: "opticon.private-windows", qos: .userInitiated)
  private let chromeQuery = ChromeQuery()
  private var checkedFingerprint: [CGWindowID]?
  /// The browser windows checked so far, and which were private: a window never becomes private
  /// (a new private one is a new window), so they needn't be asked about again.
  private var known = CheckedWindows()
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
    observers.values.forEach(Self.detach)
    observers.removeAll()
    status = .clear
    privateWindowIDs = []
    hasUncheckedWindows = false
  }

  /// Non-blocking. Returns the status to use right now; starts a background check when the
  /// browsers' windows changed (or when forced by a notification).
  @discardableResult
  func refresh(force: Bool = false) -> Status {
    let browsers = runningBrowsers()
    guard !browsers.isEmpty else {
      checkedFingerprint = nil
      known = CheckedWindows()
      hasUncheckedWindows = false
      set(.clear, browser: nil)
      return status
    }
    let fingerprint = windowFingerprint(pids: Set(browsers.map(\.pid)))
    known.keep(only: fingerprint)
    var unchecked = fingerprint != checkedFingerprint
    // Only windows already checked (one closed, say): what they are is known without asking.
    if unchecked, !force, let answer = known.answer(for: fingerprint) {
      apply(answer, fingerprint: fingerprint)
      unchecked = false
    }
    hasUncheckedWindows = unchecked

    if let started = checkStartedAt {
      if Date().timeIntervalSince(started) > Self.answerTimeout, status != .unresponsive {
        if let answer = known.answer(for: fingerprint) {
          // A recheck that's stuck on windows already checked: they're what they were.
          apply(answer, fingerprint: fingerprint)
        } else {
          // (The check is still waiting on a browser: the one it's asking now.)
          let asking = PrivateWindowDetector.asking.withLock { $0 }
          setUnresponsive(asking, String(format: "no answer in %.0f s", Date().timeIntervalSince(started)))
        }
      }
      if force || unchecked { recheckRequested = true }
      // Windows changed while the check was running: the new ones aren't covered by it.
      if unchecked, status == .clear { set(.checking, browser: nil) }
      return status
    }
    guard force || unchecked else { return status }
    // Unchecked windows: don't record until we know what they are.
    if unchecked, status == .clear { set(.checking, browser: nil) }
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
          // What was checked is known now; if the windows changed meanwhile, the re-check below says so.
          self.hasUncheckedWindows = false
          switch result {
          case .clear:
            self.known.learn(fingerprint, privateOnes: [], browser: nil)
            self.set(.clear, browser: nil)
            self.checkedFingerprint = fingerprint
          case .privateWindow(let name, let ids):
            // (Without the private windows' IDs, which windows they are isn't known: nothing is learned.)
            if let ids { self.known.learn(fingerprint, privateOnes: ids, browser: name) }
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
            if let answer = self.known.answer(for: fingerprint) {
              // Nothing new among them: the windows are what they were when they were checked.
              self.apply(answer, fingerprint: fingerprint)
              self.unreadableStreak = 0
            } else if result == .untitled, self.unreadableStreak > Self.maxUntitledRetries {
              self.known.learn(fingerprint, privateOnes: [], browser: nil)
              self.set(.clear, browser: nil)
              self.checkedFingerprint = fingerprint
            } else {
              if case .unreadable(let browser, let why) = result, self.unreadableStreak > Self.maxUnreadableRetries {
                self.setUnresponsive(browser, "\(why), \(self.unreadableStreak) times in a row")
              } else if self.status != .unresponsive {
                self.set(.checking, browser: nil)
              }
              self.checkedFingerprint = nil
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                MainActor.assumeIsolated { _ = self?.refresh(force: true) }
              }
            }
          }
          if case .unreadable = result {} else if result != .untitled { self.unreadableStreak = 0 }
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

  /// What windows already checked say: private ones among them or not.
  private func apply(_ answer: CheckedWindows.Answer, fingerprint: [CGWindowID]) {
    checkedFingerprint = fingerprint
    hasUncheckedWindows = false
    if let browser = answer.browser, !answer.privateOnes.isEmpty {
      privateWindowIDs = answer.privateOnes
      set(.incognitoOpen, browser: browser)
    } else {
      set(.clear, browser: nil)
    }
  }

  /// Unresponsive: which browser, and how (said once in the log as it starts).
  private func setUnresponsive(_ browser: String?, _ why: String) {
    if status != .unresponsive {
      NSLog("Opticon: paused: \(browser ?? "a browser") isn't answering about its windows (\(why))")
    }
    set(.unresponsive, browser: nil)
    unresponsive = (browser, why)
  }

  private func set(_ s: Status, browser: String?) {
    // The private windows are only known (and left out of frames) while one is open.
    if s != .incognitoOpen, privateWindowIDs != [] { privateWindowIDs = [] }
    if s != .unresponsive, unresponsive != nil {
      NSLog("Opticon: \(unresponsive?.browser ?? "the browser") is answering again")
      unresponsive = nil
    }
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
      Self.detach(o)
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

  private static func detach(_ observer: AXObserver) {
    CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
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
    RunningApps.all().compactMap { app in
      guard let id = app.bundleID, PrivateWindowDetector.kind(of: id) != nil else { return nil }
      return RunningBrowser(pid: app.pid, bundleID: id, name: app.name ?? id)
    }
  }

  private let windowOwners = WindowOwners()

  /// Sorted IDs of every browser window, including minimized and off-screen ones.
  /// The browsers' windows that could be browsing windows: tooltips, hover cards, a tab's preview and other popups (some
  /// 600×22, several a second as the pointer moves) are left out, or each would start a check, and audio and screen
  /// recording would wait on it. By their size now, every time (not as first seen): a window that opens small and
  /// grows is checked once it's big enough to show a page.
  private func windowFingerprint(pids: Set<pid_t>) -> [CGWindowID] {
    ScreenWindows.describe(windowOwners.normalWindows(of: pids))
      .filter { Self.couldBeBrowsingWindow($0.frame.size) }.map(\.id).sorted()
  }

  /// Big enough to show a page: Chrome's and Safari's windows can't be made smaller than a few hundred points.
  nonisolated static func couldBeBrowsingWindow(_ size: CGSize) -> Bool { size.width >= 100 && size.height >= 100 }

  static var isChromeInstalled: Bool {
    chromeBundleIDs.contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
  }

  /// Whether Chrome automation is allowed, without blocking: nil if Chrome isn't running or the
  /// system didn't answer within a second.
  func permissionGranted() async -> Bool? {
    let ids = RunningApps.all().compactMap(\.bundleID).filter { Self.chromeBundleIDs.contains($0) }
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
  typealias Kind = Browsers.Engine

  enum Result: Equatable {
    case clear
    case privateWindow(String, Set<CGWindowID>?)   // browser name; the windows (nil: one couldn't be located)
    case cannotCheck(String)     // what's missing, e.g. "Accessibility access to check Safari"
    case unreadable(String, String)  // a browser's windows or titles couldn't be read right now: which, and how
    case untitled                // a window has no title yet (it may be opening)
  }

  static func kind(of bundleID: String) -> Kind? { Browsers.engine(of: bundleID) }

  /// The browser being asked about its windows right now, if any: whom a check that's taking too long is waiting on.
  static let asking = OSAllocatedUnfairLock<String?>(initialState: nil)

  /// Title markers of private windows: the English ones, and `markers` (the browser's own, in every
  /// language it has: see PrivateTitleMarkers).
  static func isPrivateTitle(_ title: String, kind: Kind, markers: [PrivateTitleMarkers.Marker] = []) -> Bool {
    if markers.contains(where: { $0.matches(title) }) { return true }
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
    var unreadable: (String, String)?, untitled = false
    var privateName: String?
    var ids: Set<CGWindowID>? = []
    func found(_ name: String, _ id: CGWindowID?) {
      privateName = privateName ?? name
      if let id { ids?.insert(id) } else { ids = nil }
    }
    for b in browsers {
      guard let kind = kind(of: b.bundleID) else { continue }
      let markers = PrivateTitleMarkers.markers(pid: b.pid, bundleID: b.bundleID, engine: kind)
      // System window list titles (Firefox puts the marker there; needs only Screen Recording).
      for w in cgWindows[b.pid] ?? [] where isPrivateTitle(w.title, kind: kind, markers: markers) { found(b.name, w.id) }
      if kind == .firefox { continue }

      if axTrusted {
        // A failed read is not "no private window": fail closed.
        asking.withLock { $0 = b.name }
        let started = Date()
        let read = axWindows(pid: b.pid)
        asking.withLock { $0 = nil }
        let windows: [(title: String?, id: CGWindowID?)]
        switch read {
        case .success(let w): windows = w
        case .failure(let failure):
          let ms = Int(Date().timeIntervalSince(started) * 1000)
          // Chrome answers over Apple Events too (when it's allowed to be asked): "mode" of each window.
          if IncognitoMonitor.chromeBundleIDs.contains(b.bundleID) {
            asking.withLock { $0 = b.name }
            let answer = chromeQuery.checkSync(bundleID: b.bundleID)
            asking.withLock { $0 = nil }
            switch answer {
            case .incognito:
              found(b.name, nil)
              continue
            case .clear:
              continue
            case .notPermitted, .failed:
              break
            }
          }
          // Accessibility said yes, but the system refuses the calls: the grant no longer matches this copy of Opticon.
          if failure.error == .apiDisabled {
            missing = missing ?? "Accessibility access (it's on in System Settings but not working: turn Opticon off and on again there)"
          } else {
            unreadable = unreadable ?? (b.name, "\(failure.what): \(Self.describe(failure.error)) after \(ms) ms")
          }
          continue
        }
        for w in windows where w.title.map({ isPrivateTitle($0, kind: kind, markers: markers) }) ?? false { found(b.name, w.id) }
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
    if let unreadable { return .unreadable(unreadable.0, unreadable.1) }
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
  struct ReadFailure: Error {
    /// What was being read: "the window list", "a window's title".
    let what: String
    let error: AXError
  }

  /// An app's windows, including minimized ones: title (nil if missing) and window ID (nil if it
  /// can't be found); a failure when the window list or a title can't be read. Bounded by a messaging timeout.
  private static func axWindows(pid: pid_t) -> Swift.Result<[(title: String?, id: CGWindowID?)], ReadFailure> {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    var value: AnyObject?
    let err = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
    // No windows, or the app is gone (quit while being asked).
    if err == .noValue || err == .invalidUIElement { return .success([]) }
    guard err == .success, let windows = value as? [AXUIElement] else {
      return .failure(ReadFailure(what: "the window list", error: err == .success ? .failure : err))
    }
    var out: [(title: String?, id: CGWindowID?)] = []
    for w in windows {
      var t: AnyObject?
      let read = AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t)
      switch read {
      case .success: out.append((t as? String, WebsiteGuard.windowID(of: w)))
      case .noValue, .attributeUnsupported: out.append((nil, WebsiteGuard.windowID(of: w)))
      // Closed while being asked: it's no window to worry about.
      case .invalidUIElement: continue
      default: return .failure(ReadFailure(what: "a window's title (of \(windows.count) windows)", error: read))
      }
    }
    return .success(out)
  }

  /// An Accessibility error as it's read in the log.
  static func describe(_ error: AXError) -> String {
    switch error {
    case .cannotComplete: return "couldn't complete (busy or timed out)"
    case .apiDisabled: return "Accessibility refused"
    case .invalidUIElement: return "the window went away"
    case .notImplemented: return "not implemented"
    case .failure: return "failed"
    default: return "error \(error.rawValue)"
    }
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

  /// Whether Opticon may send Apple Events to an app. `askUser` shows the system prompt (blocks until
  /// it's answered, so call it off the main thread).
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

/// Runs slow checks (Accessibility, Apple Events: an unresponsive app can hang them) one at a time on
/// a queue of its own, without ever keeping the caller waiting long.
final class BoundedWorker: @unchecked Sendable {
  private let queue: DispatchQueue
  private let lock = NSLock()
  private var busy = false

  init(label: String, qos: DispatchQoS) { queue = DispatchQueue(label: label, qos: qos) }

  /// `work`'s result; `ifLate` if it takes longer than `timeout` (it carries on, and can't be
  /// cancelled); `ifBusy`, at once, if an earlier one is still running (nothing queues up behind it).
  func run<T>(timeout: TimeInterval, ifBusy: T, ifLate: T, _ work: @escaping () -> T) async -> T {
    let start = lock.withLock { () -> Bool in
      guard !busy else { return false }
      busy = true
      return true
    }
    guard start else { return ifBusy }
    return await withCheckedContinuation { (c: CheckedContinuation<T, Never>) in
      let once = OnceFlag()
      queue.async { [self] in
        let result = work()
        lock.withLock { busy = false }
        if once.claim() { c.resume(returning: result) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if once.claim() { c.resume(returning: ifLate) }
      }
    }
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
  /// Sidebar items whose contents are private: "Hidden" and "Recently Deleted" in every language Photos
  /// has (read from its frameworks' string tables), and in English whatever happens.
  static let sensitiveItems: Set<String> = {
    var out: Set<String> = ["Hidden", "Recently Deleted"]
    let tables: [(String, [String])] = [
      ("PhotosUICore.framework/Versions/A/Resources/PhotosUICore.loctable", ["PXPVSHiddenAlbumTitle", "PXPVSRecentlyDeletedAlbumTitle"]),
      ("PhotoLibraryServices.framework/Versions/A/Resources/PhotoLibraryServices.loctable", ["ALL_HIDDEN", "ALL_TRASH_BIN"]),
    ]
    for (path, keys) in tables {
      let url = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/" + path)
      guard let data = try? Data(contentsOf: url),
        let byLanguage = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
      else { continue }
      for case let table as [String: Any] in byLanguage.values {
        for key in keys { if let s = table[key] as? String, !s.isEmpty { out.insert(s) } }
      }
    }
    return out
  }()

  /// The selected sidebar item's title, or nil if it can't be read.
  static func selectedSidebarItem(pid: pid_t) -> String? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    for window in AX.elements(app, kAXWindowsAttribute) {
      // The sidebar is the window's outline; breadth-first, shallow.
      var queue: [(AXUIElement, Int)] = [(window, 0)]
      var seen = 0
      while !queue.isEmpty, seen < 400 {
        let (el, depth) = queue.removeFirst()
        seen += 1
        if (AX.value(el, kAXRoleAttribute) as? String) == "AXOutline" {
          for row in AX.elements(el, kAXSelectedRowsAttribute) {
            if let t = rowTitle(row) { return t }
          }
        }
        if depth < 8 { queue += AX.elements(el, kAXChildrenAttribute).map { ($0, depth + 1) } }
      }
    }
    return nil
  }

  private static func rowTitle(_ row: AXUIElement) -> String? {
    var queue: [(AXUIElement, Int)] = [(row, 0)]
    while !queue.isEmpty {
      let (el, d) = queue.removeFirst()
      for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
        if let s = AX.value(el, key) as? String, !s.isEmpty { return s }
      }
      if d < 3 { queue += AX.elements(el, kAXChildrenAttribute).map { ($0, d + 1) } }
    }
    return nil
  }
}

/// Decides, right before each capture, whether Photos must be left out of the frame.
final class PhotosGuard: @unchecked Sendable {
  private let worker = BoundedWorker(label: "opticon.photos-guard", qos: .userInitiated)

  /// True when Photos is on screen showing Hidden or Recently Deleted, or when that can't be
  /// ruled out in time (fail safe).
  func shouldHidePhotos() async -> Bool {
    let timeout: TimeInterval = 0.4
    guard let pid = RunningApps.pid(of: PhotosSensitiveDetector.bundleID) else { return false }
    let titles = Self.onScreenWindowTitles(pid: pid)
    guard !titles.isEmpty else { return false }  // no Photos window visible
    // (A previous check stuck, or this one late: play safe.)
    return await worker.run(timeout: timeout, ifBusy: true, ifLate: true) {
      let item = PhotosSensitiveDetector.selectedSidebarItem(pid: pid)
      // Sidebar unreadable (e.g. hidden): those albums show a blank window title, so treat blank as private.
      return item.map { PhotosSensitiveDetector.sensitiveItems.contains($0) } ?? titles.contains("")
    }
  }

  private static func onScreenWindowTitles(pid: pid_t) -> [String] {
    ScreenWindows.list().filter { $0.pid == pid && $0.layer == 0 }.map(\.title)
  }
}

/// Finder windows showing the Trash, which pause recording while on screen.
enum TrashGuard {
  static let finderBundleID = FolderMonitor.finderBundleID

  /// The Trash's window title in the user's language ("Trash", "Papelera", …).
  static let titles: Set<String> = {
    var out: Set<String> = ["Trash"]
    let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first?.path
      ?? NSHomeDirectory() + "/.Trash"
    out.insert(FileManager.default.displayName(atPath: trash))
    return out
  }()

  /// IDs of on-screen Finder windows titled like the Trash. Cheap: one window-list read, no Accessibility.
  /// `windows`: `ScreenWindows.list()`, if already read (for a frame's other checks).
  static func windows(in windows: [ScreenWindows.Window]? = nil) -> Set<CGWindowID> {
    guard let pid = RunningApps.pid(of: finderBundleID) else { return [] }
    return Set((windows ?? ScreenWindows.list()).filter { $0.pid == pid && $0.layer == 0 && isTrash(title: $0.title) }.map(\.id))
  }

  static func isTrash(title: String) -> Bool { titles.contains(title) }
}

/// Which app each window belongs to, kept so that finding some apps' windows takes only the ID-only
/// window list: windows not seen before are the only ones described. Not thread-safe.
final class WindowOwners {
  /// Window ID → (owner pid, is a normal-level window). Window IDs are never reused while
  /// the system is up, so entries only need adding (and pruning when windows go away).
  private var owners: [CGWindowID: (pid: pid_t, normal: Bool)] = [:]

  /// Sorted IDs of these apps' normal-level windows, including minimized and off-screen ones.
  func normalWindows(of pids: Set<pid_t>) -> [CGWindowID] {
    guard !pids.isEmpty, let ids = WindowIDs.all() else { return [] }
    for w in ScreenWindows.describe(ids.filter { owners[$0] == nil }) { owners[w.id] = (w.pid, w.layer == 0) }
    if owners.count > ids.count * 2 + 500 {
      let live = Set(ids)
      owners = owners.filter { live.contains($0.key) }
    }
    return ids.filter { id in owners[id].map { $0.normal && pids.contains($0.pid) } ?? false }.sorted()
  }
}

/// The browser windows that have been checked for private ones (by window ID), and what each was.
/// What a window is doesn't change: a private window is a new window (with a new ID), so a set of
/// windows all checked before can be answered for without asking the browser again.
struct CheckedWindows {
  struct Answer: Equatable {
    var privateOnes: Set<CGWindowID>
    /// The browser with the private ones, if any.
    var browser: String?
  }

  private(set) var clear: Set<CGWindowID> = []
  private(set) var privateOnes: [CGWindowID: String] = [:]

  /// What a check of `windows` found: `privateOnes` among them private (in `browser`), the rest not.
  mutating func learn(_ windows: [CGWindowID], privateOnes found: Set<CGWindowID>, browser: String?) {
    for id in windows {
      if found.contains(id) {
        privateOnes[id] = browser ?? "a browser"
        clear.remove(id)
      } else {
        clear.insert(id)
        privateOnes[id] = nil
      }
    }
    // (A private window not in the list a check started from: still private.)
    for id in found where privateOnes[id] == nil { privateOnes[id] = browser ?? "a browser" }
  }

  /// Forgets the windows that are gone (window IDs aren't used again soon, but the lists stay small).
  mutating func keep(only windows: [CGWindowID]) {
    let now = Set(windows)
    clear.formIntersection(now)
    privateOnes = privateOnes.filter { now.contains($0.key) }
  }

  /// What `windows` are, if every one of them was checked; nil if any is new.
  func answer(for windows: [CGWindowID]) -> Answer? {
    var answer = Answer(privateOnes: [])
    for id in windows {
      if clear.contains(id) { continue }
      guard let browser = privateOnes[id] else { return nil }
      answer.privateOnes.insert(id)
      answer.browser = answer.browser ?? browser
    }
    return answer
  }
}
