import AppKit
import ApplicationServices
import Foundation

/// Domains the user never wants recorded, and which browser windows are showing them.
enum ExcludedSites {
  /// "https://www.Chase.com/login" → "chase.com"; nil if it doesn't look like a domain.
  static func normalize(_ input: String) -> String? {
    var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !s.isEmpty else { return nil }
    if !s.contains("://") { s = "https://" + s }
    guard var host = URLComponents(string: s)?.host, host.contains("."), !host.hasSuffix(".") else { return nil }
    if host.hasPrefix("www.") { host.removeFirst(4) }
    return host
  }

  /// True when `url` (or a bare host) is on, or under, one of `sites`.
  static func matches(_ url: String?, sites: [String]) -> Bool {
    guard let url, !sites.isEmpty, let host = ContextInference.host(of: url) else { return false }
    return sites.contains { host == $0 || host.hasSuffix("." + $0) }
  }
}

/// Finds visible browser windows whose current page is on an excluded site, so they can be
/// left out of the capture. Reads each window's page URL through Accessibility.
final class WebsiteGuard: @unchecked Sendable {
  private let queue = DispatchQueue(label: "opticon.website-guard", qos: .userInitiated)
  private let lock = NSLock()
  private var busy = false
  /// Per window: (title when read, URL, when) — the URL is re-read when the title changes.
  private var cache: [CGWindowID: (title: String, url: String?, at: Date)] = [:]
  private var accessibilityEnabledPIDs = Set<pid_t>()

  /// Window IDs to leave out. nil means "couldn't check in time": the caller should skip the frame.
  func blockedWindows(sites: [String], timeout: TimeInterval = 0.4) async -> Set<CGWindowID>? {
    guard !sites.isEmpty else { return [] }
    let browsers = NSWorkspace.shared.runningApplications.filter {
      guard let id = $0.bundleIdentifier else { return false }
      return ContextReader.browsers.contains(id) && !$0.isTerminated
    }
    guard !browsers.isEmpty else { return [] }
    let visible = Self.onScreenWindows(pids: Set(browsers.map(\.processIdentifier)))
    guard !visible.isEmpty else { return [] }
    // Without Accessibility the page URLs can't be read: leave out every browser window rather
    // than risk recording an excluded site.
    guard AXIsProcessTrusted() else { return Set(visible.keys) }
    let start = lock.withLock { () -> Bool in
      guard !busy else { return false }
      busy = true
      return true
    }
    guard start else { return nil }
    let pids = browsers.map { ($0.processIdentifier, $0.bundleIdentifier ?? "") }
    return await withCheckedContinuation { (c: CheckedContinuation<Set<CGWindowID>?, Never>) in
      let once = OnceFlag()
      queue.async { [self] in
        let result = check(pids: pids, visible: visible, sites: sites)
        lock.withLock { busy = false }
        if once.claim() { c.resume(returning: result) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if once.claim() { c.resume(returning: nil) }
      }
    }
  }

  private func check(pids: [(pid_t, String)], visible: [CGWindowID: String], sites: [String]) -> Set<CGWindowID> {
    var blocked = Set<CGWindowID>()
    for (pid, bundleID) in pids {
      let app = AXUIElementCreateApplication(pid)
      AXUIElementSetMessagingTimeout(app, 0.1)
      if ContextReader.chromiumBundleIDs.contains(bundleID), accessibilityEnabledPIDs.insert(pid).inserted {
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      }
      var value: AnyObject?
      guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
        let windows = value as? [AXUIElement]
      else { continue }
      for w in windows {
        guard let id = Self.windowID(of: w), let title = visible[id] else { continue }
        let url: String?
        if let c = cache[id], c.title == title, Date().timeIntervalSince(c.at) < 10 {
          url = c.url
        } else {
          url = ContextReader.webAreaURL(in: w)
          cache[id] = (title, url, Date())
        }
        if ExcludedSites.matches(url, sites: sites) { blocked.insert(id) }
      }
    }
    if cache.count > 200 { cache = cache.filter { visible[$0.key] != nil } }
    return blocked
  }

  /// On-screen, normal-level windows of the given apps: ID → title.
  private static func onScreenWindows(pids: Set<pid_t>) -> [CGWindowID: String] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var out: [CGWindowID: String] = [:]
    for w in list {
      guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
        (w[kCGWindowLayer as String] as? Int) == 0, let id = w[kCGWindowNumber as String] as? CGWindowID
      else { continue }
      out[id] = (w[kCGWindowName as String] as? String) ?? ""
    }
    return out
  }

  /// The window server ID of an Accessibility window (`_AXUIElementGetWindow`, widely used, not in headers).
  private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
  private static let getWindow: GetWindow? = {
    guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
    return unsafeBitCast(sym, to: GetWindow.self)
  }()

  static func windowID(of element: AXUIElement) -> CGWindowID? {
    var id: CGWindowID = 0
    guard let getWindow, getWindow(element, &id) == .success, id != 0 else { return nil }
    return id
  }
}
