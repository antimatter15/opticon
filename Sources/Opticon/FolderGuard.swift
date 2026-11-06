import AppKit
import Foundation

/// Folders the user never wants recorded (subfolders included), and whether a path is in one.
enum ExcludedFolders {
  /// A folder as stored and compared: absolute, symlinks resolved ("/tmp" → "/private/tmp"),
  /// no trailing slash, precomposed Unicode.
  static func normalize(_ path: String) -> String {
    var p = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL.path
    while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
    return p.precomposedStringWithCanonicalMapping
  }

  /// True when `path` is one of `folders` or inside one. Case-insensitive, like the default Mac disk.
  static func contains(_ path: String?, folders: [String]) -> Bool {
    guard let path, !path.isEmpty, !folders.isEmpty else { return false }
    let p = normalize(path).lowercased()
    return folders.contains { f in
      let f = normalize(f).lowercased()
      return f == "/" || p == f || p.hasPrefix(f + "/")
    }
  }

  /// "/Users/kevin/Documents/Taxes" → "~/Documents/Taxes".
  static func abbreviated(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
}

/// Finds visible Finder windows showing an excluded folder, so they can be left out of the capture.
/// Finder says what folder a window shows only over Apple Events (Accessibility exposes the items'
/// URLs but not the folder's, so an empty folder is invisible to it). Finder is asked only while it's
/// the frontmost app (where folders change) or when a visible window's title no longer matches the
/// last answer (a new window, or one that changed folder); otherwise the last answer is reused.
final class FolderGuard: @unchecked Sendable {
  static let finderBundleID = "com.apple.finder"

  private let queue = DispatchQueue(label: "opticon.folder-guard", qos: .userInitiated)
  private let lock = NSLock()
  private var busy = false  // guarded by `lock`
  /// Per window: its title when Finder was last asked, and the folder it showed (nil: not a
  /// folder, e.g. Recents, or not one of Finder's browser windows). Guarded by `lock`.
  private var known: [CGWindowID: (title: String, folder: String?)] = [:]
  private var script: NSAppleScript?  // used only on `queue`

  /// Window IDs to leave out. nil means "couldn't check in time": the caller should skip the frame.
  func blockedWindows(folders: [String], timeout: TimeInterval = 0.5) async -> Set<CGWindowID>? {
    guard !folders.isEmpty,
      let finder = NSRunningApplication.runningApplications(withBundleIdentifier: Self.finderBundleID).first
    else { return [] }
    let visible = Self.onScreenWindows(pid: finder.processIdentifier)
    guard !visible.isEmpty else { return [] }

    let finderInFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == finder.processIdentifier
    let stale = lock.withLock { visible.contains { id, title in known[id]?.title != title } }
    if !finderInFront && !stale {
      return lock.withLock { Self.blocked(visible: visible, known: known, folders: folders) }
    }

    let start = lock.withLock { () -> Bool in
      guard !busy else { return false }
      busy = true
      return true
    }
    guard start else { return nil }
    return await withCheckedContinuation { (c: CheckedContinuation<Set<CGWindowID>?, Never>) in
      let once = OnceFlag()
      queue.async { [self] in
        let result = refresh(visible: visible, folders: folders)
        lock.withLock { busy = false }
        if once.claim() { c.resume(returning: result) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if once.claim() { c.resume(returning: nil) }
      }
    }
  }

  /// Whether Finder's `window` was checked under the title it has now. If not, it may have just
  /// moved into an excluded folder: the frame should be dropped.
  func isVerified(window: CGWindowID) -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], window) as? [[String: Any]] ?? []
    let title = (list.first?[kCGWindowName as String] as? String) ?? ""
    return lock.withLock { known[window]?.title == title }
  }

  /// Asks Finder (on `queue`) and returns the windows to leave out.
  private func refresh(visible: [CGWindowID: String], folders: [String]) -> Set<CGWindowID> {
    // Without permission the folders can't be told apart: leave out every Finder window rather than
    // risk recording an excluded folder. (Never prompts here; Settings asks.)
    guard Self.permission(askUser: false) == noErr, let answer = askFinder() else {
      lock.withLock { known = [:] }
      return Set(visible.keys)
    }
    return lock.withLock {
      known = [:]
      for (id, title) in visible { known[id] = (title, answer[id] ?? nil) }
      return Self.blocked(visible: visible, known: known, folders: folders)
    }
  }

  static func blocked(visible: [CGWindowID: String], known: [CGWindowID: (title: String, folder: String?)],
                      folders: [String]) -> Set<CGWindowID> {
    // Titles of windows known to show an excluded folder. A visible window Finder didn't list but
    // titled the same (e.g. a tab, if its ID differs) is left out too.
    let excludedTitles = Set(known.values.filter { ExcludedFolders.contains($0.folder, folders: folders) }.map(\.title))
    return Set(visible.compactMap { id, title in
      if let k = known[id], ExcludedFolders.contains(k.folder, folders: folders) { return id }
      if known[id]?.folder == nil, excludedTitles.contains(title) { return id }
      return nil
    })
  }

  /// Every Finder browser window's ID (the window server's) → the folder it shows (nil when it
  /// isn't a folder, e.g. Recents or a search). Two Apple Events, about 35 ms. nil on failure.
  private func askFinder() -> [CGWindowID: String?]? {
    if script == nil {
      let s = NSAppleScript(source: """
        tell application id "\(Self.finderBundleID)"
          with timeout of 1 second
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
  static func permission(askUser: Bool) -> OSStatus {
    let target = NSAppleEventDescriptor(bundleIdentifier: finderBundleID)
    guard let desc = target.aeDesc else { return OSStatus(procNotFound) }
    return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, askUser)
  }

  /// On-screen, normal-level Finder windows: ID → title.
  private static func onScreenWindows(pid: pid_t) -> [CGWindowID: String] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var out: [CGWindowID: String] = [:]
    for w in list {
      guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
        let id = w[kCGWindowNumber as String] as? CGWindowID
      else { continue }
      out[id] = (w[kCGWindowName as String] as? String) ?? ""
    }
    return out
  }
}
