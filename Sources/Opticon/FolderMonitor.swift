import AppKit
import Foundation

/// Folders the user never wants recorded (subfolders included), and whether a path is in one.
enum ExcludedFolders {
  /// A folder as stored and compared: absolute, symlinks resolved ("/private/tmp" and "/tmp"
  /// compare equal), no trailing slash, precomposed Unicode.
  static func normalize(_ path: String) -> String {
    var p = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL.path
    while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
    return p.precomposedStringWithCanonicalMapping
  }

  /// The excluded folder `path` is (or is inside), if any. Case-insensitive, like the default Mac disk.
  static func match(_ path: String?, folders: [String]) -> String? {
    guard let path, !path.isEmpty, !folders.isEmpty else { return nil }
    let p = normalize(path).lowercased()
    return folders.first { f in
      let f = normalize(f).lowercased()
      return f == "/" || p == f || p.hasPrefix(f + "/")
    }
  }

  static func contains(_ path: String?, folders: [String]) -> Bool { match(path, folders: folders) != nil }

  /// "/Users/kevin/Documents/Taxes" → "~/Documents/Taxes".
  static func abbreviated(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
}

/// Watches Finder for a visible window showing an excluded folder (or a folder inside one); recording
/// pauses while there is one. Windows entirely covered by others, minimized or on other Spaces don't
/// count (covered ones are left out of the image instead, see `excludedWindows`).
///
/// Finder says what folder a window shows only over Apple Events (Accessibility exposes the items'
/// URLs but not the folder's, so an empty folder is invisible to it). Asking costs about 30 ms, so
/// Finder is asked only when it's the frontmost app (where folders change) or when its on-screen
/// windows' IDs or titles changed since the last answer (opened, closed, shown, or moved to another
/// folder). Windows that changed and haven't been checked yet hold off recording (`checking`) until
/// they are. Whether they're covered is worked out every second from the window list, without asking.
@MainActor
final class FolderMonitor: ObservableObject {
  enum Status: Equatable {
    case clear            // no visible Finder window shows an excluded folder
    case folderOpen       // one does
    case needsPermission  // a Finder window is visible but Opticon may not ask Finder (fail safe: treated as open)
    case checking         // Finder's windows changed and haven't been checked yet (frames are skipped)
    case unresponsive     // Finder hasn't answered for a while (fail safe: treated as open)
  }

  @Published private(set) var status: Status = .clear
  /// On-screen Finder windows showing an excluded folder, visible or not: left out of the image.
  private(set) var excludedWindows: Set<CGWindowID> = []

  nonisolated static let finderBundleID = "com.apple.finder"
  private static let answerTimeout: TimeInterval = 3
  private static let maxFailures = 4

  private let worker = DispatchQueue(label: "opticon.excluded-folders", qos: .userInitiated)
  private let finder = FinderQuery()
  private var timer: Timer?
  private var activationToken: NSObjectProtocol?
  /// The last answer: for the windows in `checkedFingerprint`, the folder each shows (nil: not a
  /// folder), or nil when Opticon may not ask Finder.
  private var answer: [CGWindowID: String?]?
  private var checkedFingerprint: [String]?
  private var checkStartedAt: Date?
  private var recheckRequested = false
  private var failures = 0

  func start() {
    guard timer == nil else { return }
    // Cheap unless Finder is in front or its windows changed (see `refresh`). Runs while recording
    // is paused too, so closing or covering the folder resumes it.
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { _ = self?.refresh() }
    }
    t.tolerance = 0.3
    RunLoop.main.add(t, forMode: .common)
    timer = t
    activationToken = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { _ = self?.refresh() }
    }
    refresh(force: true)
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    if let activationToken { NSWorkspace.shared.notificationCenter.removeObserver(activationToken) }
    activationToken = nil
    checkedFingerprint = nil
    answer = nil
    excludedWindows = []
    set(.clear)
  }

  /// Non-blocking. Returns the status to use right now; asks Finder in the background when it's in
  /// front or its windows changed.
  @discardableResult
  func refresh(force: Bool = false) -> Status {
    let folders = Settings.shared.excludedFolders
    guard timer != nil, !folders.isEmpty,
      let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.finderBundleID).first
    else {
      checkedFingerprint = nil
      excludedWindows = []
      set(.clear)
      return status
    }
    let pid = app.processIdentifier
    let windows = ScreenWindows.list()
    let fingerprint = Self.fingerprint(windows, pid: pid)
    guard !fingerprint.isEmpty else {
      // No Finder windows on screen: nothing can be showing a folder.
      checkedFingerprint = fingerprint
      answer = [:]
      excludedWindows = []
      set(.clear)
      return status
    }
    let changed = fingerprint != checkedFingerprint

    if let started = checkStartedAt {
      if Date().timeIntervalSince(started) > Self.answerTimeout { set(.unresponsive) }
      if changed {
        recheckRequested = true
        if status == .clear { set(.checking) }
      }
      return status
    }
    if !changed { apply(windows: windows, pid: pid, folders: folders) }
    let finderInFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    guard force || changed || finderInFront else { return status }
    // Unchecked windows: don't record until we know what they show.
    if changed, status == .clear { set(.checking) }
    check(fingerprint: fingerprint, folders: folders)
    return status
  }

  /// Finder's folder windows on screen as "ID:title", sorted. A window that changes folder changes
  /// title, so this changes whenever what Finder shows might have.
  private static func fingerprint(_ windows: [ScreenWindows.Window], pid: pid_t) -> [String] {
    windows.filter { isFolderWindow($0, pid: pid) }.map { "\($0.id):\($0.title)" }.sorted()
  }

  /// A normal, titled Finder window (untitled ones aren't folder windows).
  private static func isFolderWindow(_ w: ScreenWindows.Window, pid: pid_t) -> Bool {
    w.pid == pid && w.layer == 0 && !w.title.isEmpty
  }

  /// Sets the status from the last answer and which Finder windows can be seen right now.
  private func apply(windows: [ScreenWindows.Window], pid: pid_t, folders: [String]) {
    let visible = Set(ScreenWindows.uncovered(windows) { Self.isFolderWindow($0, pid: pid) }.map(\.id))
    guard let answer else {
      // May not ask Finder: any visible Finder window might be showing an excluded folder.
      excludedWindows = Set(windows.filter { Self.isFolderWindow($0, pid: pid) }.map(\.id))
      set(visible.isEmpty ? .clear : .needsPermission)
      return
    }
    excludedWindows = Set(answer.compactMap { id, folder in ExcludedFolders.contains(folder, folders: folders) ? id : nil })
    set(excludedWindows.contains(where: visible.contains) ? .folderOpen : .clear)
  }

  private enum Result: Sendable { case answer([CGWindowID: String?]), noPermission, failed }

  private func check(fingerprint: [String], folders: [String]) {
    checkStartedAt = Date()
    let finder = finder
    worker.async {
      let result: Result
      if FinderQuery.permission(askUser: false) != noErr {
        result = .noPermission
      } else if let windows = finder.folders() {
        result = .answer(windows)
      } else {
        result = .failed
      }
      DispatchQueue.main.async {
        MainActor.assumeIsolated { [weak self] in self?.finish(result, fingerprint: fingerprint, folders: folders) }
      }
    }
  }

  private func finish(_ result: Result, fingerprint: [String], folders: [String]) {
    checkStartedAt = nil
    switch result {
    case .answer(let windows):
      failures = 0
      answer = windows
      checkedFingerprint = fingerprint
    case .noPermission:
      failures = 0
      answer = nil
      checkedFingerprint = fingerprint
    case .failed:
      // Finder busy (e.g. a slow network volume): try again shortly; paused meanwhile.
      failures += 1
      checkedFingerprint = nil
      set(failures > Self.maxFailures ? .unresponsive : .checking)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
        MainActor.assumeIsolated { _ = self?.refresh(force: true) }
      }
    }
    if checkedFingerprint != nil,
      let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.finderBundleID).first
    {
      apply(windows: ScreenWindows.list(), pid: app.processIdentifier, folders: folders)
    }
    if recheckRequested {
      recheckRequested = false
      refresh(force: true)
    }
  }

  private func set(_ s: Status) {
    if status != s { status = s }
  }
}

/// Asks Finder what folder each of its windows shows. Used only on FolderMonitor's queue.
final class FinderQuery: @unchecked Sendable {
  private var script: NSAppleScript?

  /// Every Finder browser window's ID (the window server's) → the folder it shows (nil when it
  /// isn't a folder, e.g. Recents or a search). Two Apple Events, about 30 ms. nil on failure.
  func folders() -> [CGWindowID: String?]? {
    if script == nil {
      let s = NSAppleScript(source: """
        tell application id "\(FolderMonitor.finderBundleID)"
          with timeout of 2 seconds
            return {id of every Finder window, URL of target of every Finder window}
          end timeout
        end tell
        """)
      var err: NSDictionary?
      s?.compileAndReturnError(&err)
      guard err == nil else { return nil }
      script = s
    }
    var err: NSDictionary?
    guard let out = script?.executeAndReturnError(&err), err == nil, out.numberOfItems == 2,
      let ids = out.atIndex(1), let urls = out.atIndex(2)
    else { return nil }
    var result: [CGWindowID: String?] = [:]
    guard ids.numberOfItems > 0 else { return result }
    for i in 1...ids.numberOfItems {
      guard let id = ids.atIndex(i)?.int32Value, id > 0 else { continue }
      let url = i <= urls.numberOfItems ? urls.atIndex(i)?.stringValue.flatMap { URL(string: $0) } : nil
      result[CGWindowID(id)] = url.flatMap { $0.isFileURL ? $0.path : nil }
    }
    return result
  }

  /// Whether Opticon may send Apple Events to Finder. `askUser` shows the system prompt (blocks
  /// until it's answered, so call it off the main thread).
  nonisolated static func permission(askUser: Bool) -> OSStatus {
    let target = NSAppleEventDescriptor(bundleIdentifier: FolderMonitor.finderBundleID)
    guard let desc = target.aeDesc else { return OSStatus(procNotFound) }
    return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, askUser)
  }
}
