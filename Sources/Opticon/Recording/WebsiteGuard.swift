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
/// paused for. Reads each window's page URL through Accessibility.
final class WebsiteGuard: @unchecked Sendable {
  private let worker = BoundedWorker(label: "opticon.website-guard", qos: .userInitiated)
  /// Per window: (title when read, URL, when) — the URL is re-read when the title changes. `misses`:
  /// reads in a row that found no URL.
  private var cache: [CGWindowID: (title: String, url: String?, at: Date, misses: Int)] = [:]
  /// A window with no URL is only taken to have none (for as long as one with a URL is) once this many
  /// reads in a row found none: the first ones can come back empty because the browser was busy, or
  /// (Chromium) was still building the tree it was just asked for, with an excluded site on screen.
  private static let missesBeforeKept = 3
  private var accessibilityEnabledPIDs = Set<pid_t>()

  /// Window IDs to leave out. nil means "couldn't check in time": the caller should skip the frame.
  func blockedWindows(sites: [String]) async -> Set<CGWindowID>? {
    let timeout: TimeInterval = 0.4
    guard !sites.isEmpty else { return [] }
    let browsers = RunningApps.all().filter { $0.bundleID.map(ContextReader.browsers.contains) ?? false }
    guard !browsers.isEmpty else { return [] }
    let windows = ScreenWindows.list()
    let visible = Self.onScreenWindows(pids: Set(browsers.map(\.pid)), windows: windows)
    guard !visible.isEmpty else { return [] }
    // Without Accessibility the page URLs can't be read: leave out every browser window rather
    // than risk recording an excluded site.
    guard AXIsProcessTrusted() else { return Set(visible.keys) }
    let pids = browsers.map { ($0.pid, $0.bundleID ?? "") }
    let visiblePIDs = Set(windows.filter { visible[$0.id] != nil }.map(\.pid))
    return await worker.run(timeout: timeout, ifBusy: nil, ifLate: nil) { [self] in
      check(pids: pids.filter { visiblePIDs.contains($0.0) }, visible: visible, sites: sites)
    }
  }

  /// nil: a browser with a window on screen didn't say what its windows are (busy), so what they show
  /// isn't known.
  private func check(pids: [(pid_t, String)], visible: [CGWindowID: String], sites: [String]) -> Set<CGWindowID>? {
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
      else { return nil }
      for w in windows {
        guard let id = Self.windowID(of: w), let title = visible[id] else { continue }
        let url: String?
        if let c = cache[id], c.title == title, Date().timeIntervalSince(c.at) < 10,
          c.url != nil || c.misses >= Self.missesBeforeKept
        {
          url = c.url
        } else {
          url = ContextReader.webAreaURL(in: w)
          let before = cache[id].flatMap { $0.title == title ? $0.misses : nil } ?? 0
          cache[id] = (title, url, Date(), url == nil ? before + 1 : 0)
        }
        if ExcludedSites.matches(url, sites: sites) { blocked.insert(id) }
      }
    }
    if cache.count > 200 { cache = cache.filter { visible[$0.key] != nil } }
    return blocked
  }

  /// On-screen, normal-level windows of the given apps: ID → title.
  private static func onScreenWindows(pids: Set<pid_t>, windows: [ScreenWindows.Window]) -> [CGWindowID: String] {
    var out: [CGWindowID: String] = [:]
    for w in windows where w.layer == 0 && pids.contains(w.pid) { out[w.id] = w.title }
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
