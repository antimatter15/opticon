import AppKit
import ApplicationServices
import Foundation

/// What was on screen besides pixels: the frontmost app, its window, the browser URL,
/// and every visible window. Stored once per distinct context.
struct AppContext: Codable, Hashable, Sendable {
  struct VisibleWindow: Codable, Hashable, Sendable {
    let app: String
    let title: String?
  }

  var app: String?
  var bundleID: String?
  var window: String?
  var url: String?
  /// The file open in the front window (Accessibility's AXDocument), as a path (or URL if not a file).
  var document: String? = nil
  var windows: [VisibleWindow] = []
  /// The front window's bounds: global screen points (top-left origin) when read, then normalized to
  /// the frame by the recorder. Stored on the frame, not in `contexts` (it changes as windows move).
  var windowFrame: CGRect? = nil

  var isEmpty: Bool { app == nil && window == nil && url == nil && windows.isEmpty }
}

/// Reads the current AppContext. Uses Accessibility (window titles, web-area URLs) when
/// granted, and Screen Recording window titles / Chrome Apple Events as fallbacks.
final class ContextReader: @unchecked Sendable {
  static let browsers: Set<String> = [
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
    "com.apple.Safari", "com.apple.SafariTechnologyPreview",
    "company.thebrowser.Browser",  // Arc
    "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    "org.mozilla.firefox", "app.zen-browser.zen", "com.openai.atlas", "ai.perplexity.comet",
  ]
  static var chromiumBundleIDs: Set<String> { chromium }

  /// The page URL shown in a browser window (its web area), bounded search.
  static func webAreaURL(in window: AXUIElement) -> String? { findWebAreaURL(in: window) }

  private static let chromium: Set<String> = [
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
    "company.thebrowser.Browser", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi",
    "com.operasoftware.Opera", "com.openai.atlas", "ai.perplexity.comet",
  ]

  private let lock = NSLock()
  private var axEnabledPIDs = Set<pid_t>()
  /// URL lookups walk the AX tree, so reuse a result while the window title is unchanged.
  private var urlCache: (pid: pid_t, title: String?, url: String?, at: Date)?

  private let queue = DispatchQueue(label: "opticon.context", qos: .utility)
  private var busy = false  // guarded by `lock`

  /// Reads the context on its own queue, giving up after `timeout`. If a previous read is still
  /// stuck, returns nil right away instead of queueing more work behind it.
  /// Context plus (optionally) the frontmost app's on-screen text from Accessibility.
  struct Snapshot: Sendable {
    var context: AppContext
    var text: [AXTextItem] = []
    /// The front app's frontmost window (window server ID), if known.
    var frontWindowID: CGWindowID?
  }

  /// Reads app/window/URL and, when `textDisplay` is given, the frontmost app's visible text on
  /// that display (global, top-left coordinates). Skips text for excluded apps and `skipText`.
  func snapshot(timeout: TimeInterval, excluding excluded: [String], passwordManagers: Bool,
                textDisplay: CGRect?, skipText: Set<String>, hiddenWindows: Set<CGWindowID> = []) async -> Snapshot? {
    let start = lock.withLock { () -> Bool in
      guard !busy else { return false }
      busy = true
      return true
    }
    guard start else { return nil }
    return await withCheckedContinuation { (c: CheckedContinuation<Snapshot?, Never>) in
      let once = OnceFlag()
      queue.async { [self] in
        var snap = Snapshot(context: current(excluding: excluded, passwordManagers: passwordManagers, hiddenWindows: hiddenWindows))
        snap.frontWindowID = NSWorkspace.shared.frontmostApplication.flatMap { Self.frontWindowID(pid: $0.processIdentifier) }
        if let display = textDisplay, AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication,
          front.processIdentifier != ProcessInfo.processInfo.processIdentifier,  // never index Opticon's own UI
          !Settings.isExcluded(front.bundleIdentifier, name: front.localizedName, in: excluded, passwordManagers: passwordManagers),
          !skipText.contains(front.bundleIdentifier ?? "")
        {
          snap.text = AXTextReader.read(pid: front.processIdentifier, display: display, skipWindows: hiddenWindows)
        }
        lock.withLock { busy = false }
        if once.claim() { c.resume(returning: snap) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if once.claim() { c.resume(returning: nil) }
      }
    }
  }

  func current(timeout: TimeInterval, excluding excluded: [String] = [], passwordManagers: Bool = true) async -> AppContext? {
    let start = lock.withLock { () -> Bool in
      guard !busy else { return false }
      busy = true
      return true
    }
    guard start else { return nil }
    return await withCheckedContinuation { (c: CheckedContinuation<AppContext?, Never>) in
      let once = OnceFlag()
      queue.async { [self] in
        let ctx = current(excluding: excluded, passwordManagers: passwordManagers)
        lock.withLock { busy = false }
        if once.claim() { c.resume(returning: ctx) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if once.claim() { c.resume(returning: nil) }
      }
    }
  }

  /// The app's frontmost normal window on screen (the window list is ordered front to back).
  static func frontWindowID(pid: pid_t) -> CGWindowID? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.first {
      ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
    }?[kCGWindowNumber as String] as? CGWindowID
  }

  /// Synchronous read; AX calls are bounded by a messaging timeout, Apple Events by `with timeout`.
  func current(excluding excluded: [String] = [], passwordManagers: Bool = true, hiddenWindows: Set<CGWindowID> = []) -> AppContext {
    var ctx = AppContext()
    let front = NSWorkspace.shared.frontmostApplication
    ctx.app = front?.localizedName
    ctx.bundleID = front?.bundleIdentifier
    var excludedByPID: [pid_t: Bool] = [:]
    func isExcluded(_ pid: pid_t) -> Bool {
      if let known = excludedByPID[pid] { return known }
      let app = NSRunningApplication(processIdentifier: pid)
      let v = Settings.isExcluded(app?.bundleIdentifier, name: app?.localizedName, in: excluded, passwordManagers: passwordManagers)
      excludedByPID[pid] = v
      return v
    }

    let cgWindows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    let ownPID = ProcessInfo.processInfo.processIdentifier
    var seen = Set<AppContext.VisibleWindow>()
    for w in cgWindows {
      guard (w[kCGWindowLayer as String] as? Int) == 0,
        let owner = w[kCGWindowOwnerName as String] as? String,
        let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
        !hiddenWindows.contains((w[kCGWindowNumber as String] as? CGWindowID) ?? 0),  // e.g. an excluded website
        !isExcluded(pid)  // e.g. 1Password: its window titles can name vault items
      else { continue }
      if let b = w[kCGWindowBounds as String] as? [String: CGFloat], (b["Width"] ?? 0) < 50 || (b["Height"] ?? 0) < 50 { continue }
      let title = (w[kCGWindowName as String] as? String).flatMap { $0.isEmpty ? nil : $0 }
      let vw = AppContext.VisibleWindow(app: owner, title: title)
      if seen.insert(vw).inserted { ctx.windows.append(vw) }
    }

    guard let front else { return ctx }
    let pid = front.processIdentifier
    // An excluded app in front, or Opticon itself (its windows show indexed text): keep only its name.
    if isExcluded(pid) || pid == ownPID { return ctx }
    // The front window is left out of the image (e.g. an excluded website): keep nothing about it.
    let frontCG = cgWindows.first {
      ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
    }
    if let id = frontCG?[kCGWindowNumber as String] as? CGWindowID, hiddenWindows.contains(id) { return ctx }
    ctx.windowFrame = (frontCG?[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }

    if AXIsProcessTrusted() {
      let appEl = AXUIElementCreateApplication(pid)
      AXUIElementSetMessagingTimeout(appEl, 0.25)
      if let w = Self.attr(appEl, kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() {
        let win = w as! AXUIElement
        if let id = WebsiteGuard.windowID(of: win), hiddenWindows.contains(id) { return ctx }
        ctx.window = (Self.attr(win, kAXTitleAttribute) as? String).flatMap { $0.isEmpty ? nil : $0 }
        ctx.document = Self.documentPath(Self.attr(win, kAXDocumentAttribute))
        if let id = front.bundleIdentifier, Self.browsers.contains(id) {
          ctx.url = browserURL(pid: pid, bundleID: id, app: appEl, window: win, title: ctx.window)
        }
      }
    }
    if ctx.window == nil {
      ctx.window = frontCG.flatMap { ($0[kCGWindowName as String] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    }
    if ctx.url == nil, let id = front.bundleIdentifier, IncognitoMonitor.chromeBundleIDs.contains(id) {
      ctx.url = Self.chromeURLViaAppleEvents(bundleID: id)
    }
    return ctx
  }

  private func browserURL(pid: pid_t, bundleID: String, app: AXUIElement, window: AXUIElement, title: String?) -> String? {
    if let c = lock.withLock({ urlCache }), c.pid == pid, c.title == title, Date().timeIntervalSince(c.at) < 10 {
      return c.url
    }
    // Chromium only builds its accessibility tree once asked to.
    if Self.chromium.contains(bundleID) {
      let first = lock.withLock { axEnabledPIDs.insert(pid).inserted }
      if first { AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) }
    }
    let url = Self.findWebAreaURL(in: window)
    lock.withLock { urlCache = (pid, title, url, Date()) }
    return url
  }

  /// Breadth-first search for the first AXWebArea with an AXURL, bounded in depth and size.
  private static func findWebAreaURL(in root: AXUIElement) -> String? {
    var queue: [(AXUIElement, Int)] = [(root, 0)]
    var visited = 0
    while !queue.isEmpty, visited < 600 {
      let (el, depth) = queue.removeFirst()
      visited += 1
      if (attr(el, kAXRoleAttribute) as? String) == "AXWebArea" {
        if let u = attr(el, kAXURLAttribute) {
          if let url = u as? URL { return url.absoluteString }
          if let s = u as? String { return s }
        }
      }
      guard depth < 14, let kids = attr(el, kAXChildrenAttribute) as? [AXUIElement] else { continue }
      queue.append(contentsOf: kids.map { ($0, depth + 1) })
    }
    return nil
  }

  /// AXDocument is a URL string ("file:///Users/…"); keep file paths as plain paths.
  static func documentPath(_ value: AnyObject?) -> String? {
    let raw: String? = (value as? String) ?? (value as? URL)?.absoluteString
    guard let raw, !raw.isEmpty else { return nil }
    if let u = URL(string: raw), u.isFileURL { return u.path }
    return raw
  }

  private static func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
  }

  /// Only used when Accessibility is off; needs the Chrome automation grant we already ask for.
  private static func chromeURLViaAppleEvents(bundleID: String) -> String? {
    let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
    guard let desc = target.aeDesc,
      AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, false) == noErr
    else { return nil }
    let src = """
      tell application id "\(bundleID)"
        with timeout of 1 second
          if (count of windows) is 0 then return ""
          if mode of front window is "incognito" then return ""
          return URL of active tab of front window
        end timeout
      end tell
      """
    var err: NSDictionary?
    let s = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue
    return (s?.isEmpty ?? true) ? nil : s
  }
}

// MARK: - Inferring context from OCR (for frames recorded without it, e.g. when the app info read timed out)

/// Recovers the frontmost app from the macOS menu bar (its first item is the app's name) and,
/// for browsers, the URL from the address bar, using the OCR boxes of a full-screen frame.
enum ContextInference {
  struct KnownApp {
    let name: String       // display name, e.g. "Google Chrome"
    let bundleID: String?
  }

  /// Menu-bar name (CFBundleName, lowercased) → app, from installed applications.
  static let installedApps: [String: KnownApp] = {
    var out: [String: KnownApp] = [:]
    let fm = FileManager.default
    let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                NSHomeDirectory() + "/Applications", "/Applications/Utilities"]
    for dir in dirs {
      guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
      for item in items where item.hasSuffix(".app") {
        let url = URL(fileURLWithPath: dir).appendingPathComponent(item)
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        let display = (item as NSString).deletingPathExtension
        let id = info?["CFBundleIdentifier"] as? String
        let app = KnownApp(name: display, bundleID: id)
        for key in [info?["CFBundleName"] as? String, info?["CFBundleDisplayName"] as? String, display] {
          if let k = key?.lowercased(), !k.isEmpty, out[k] == nil { out[k] = app }
        }
      }
    }
    return out
  }()

  static let browserNames: Set<String> = [
    "chrome", "google chrome", "safari", "arc", "firefox", "brave browser", "brave", "microsoft edge", "edge",
    "vivaldi", "opera", "zen", "chromium", "orion", "dia", "comet", "chatgpt atlas",
  ]

  private static let urlPattern = try! NSRegularExpression(
    pattern: #"^(?:https?://)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d+)?(?:[/?#]\S*)?$"#, options: [.caseInsensitive])

  /// Returns nil when nothing could be recognized.
  static func infer(from boxes: [TextDatabase.TextBox]) -> AppContext? {
    // The menu bar is the top ~2.5% of a full-screen capture; the app name is its leftmost item
    // after the Apple logo.
    let menu = boxes.filter { $0.rect.midY < 0.03 && $0.rect.minX < 0.2 }.sorted { $0.rect.minX < $1.rect.minX }
    guard let first = menu.first(where: { !cleaned($0.text).isEmpty }) else { return nil }
    let label = cleaned(first.text)
    let words = label.split(separator: " ").map(String.init)

    // Longest prefix of the menu text that names an installed app ("Visual Studio Code File Edit" → …).
    var app: KnownApp?
    for n in stride(from: min(4, words.count), through: 1, by: -1) {
      if let hit = installedApps[words.prefix(n).joined(separator: " ").lowercased()] {
        app = hit
        break
      }
    }
    var ctx = AppContext()
    ctx.app = app?.name ?? words.first
    ctx.bundleID = app?.bundleID
    guard ctx.app != nil else { return nil }

    let isBrowser = app?.bundleID.map { ContextReader.browsers.contains($0) } ?? false
      || browserNames.contains((ctx.app ?? "").lowercased()) || browserNames.contains(words.first?.lowercased() ?? "")
    if isBrowser {
      // The address bar sits just under the tab strip, within the top ~15%.
      let candidates = boxes.filter { $0.rect.minY > 0.02 && $0.rect.maxY < 0.16 }.sorted { $0.rect.minY < $1.rect.minY }
      for b in candidates {
        // Don't strip spaces: tab titles like "L. Trai" would turn into fake hosts.
        let t = b.text.trimmingCharacters(in: .whitespaces)
        if urlPattern.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil {
          ctx.url = t
          break
        }
      }
    }
    return ctx
  }

  /// Strips the Apple logo and other symbols OCR picks up before the app name.
  private static func cleaned(_ s: String) -> String {
    let trimmed = s.drop { !$0.isLetter && !$0.isNumber }
    return String(trimmed).trimmingCharacters(in: .whitespaces)
  }

  /// Timeline grouping key: the site for browsers, otherwise the app.
  static func key(app: String?, bundleID: String?, url: String?) -> String? {
    if let url, let host = host(of: url) { return host }
    return app
  }

  static func host(of url: String) -> String? {
    let withScheme = url.contains("://") ? url : "https://" + url
    guard var h = URLComponents(string: withScheme)?.host?.lowercased(), h.contains(".") else { return nil }
    if h.hasPrefix("www.") { h.removeFirst(4) }
    return h
  }
}
