import CoreGraphics
import Foundation

/// The windows on screen, and which of them can actually be seen (aren't entirely covered by
/// windows in front of them). Used to pause recording only while something excluded is visible.
enum ScreenWindows {
  struct Window: Equatable {
    let id: CGWindowID
    let pid: pid_t
    let layer: Int
    let frame: CGRect  // global, top-left origin
    let title: String
    let alpha: Double
    /// The owning app's name, if the window list gives one.
    var owner: String? = nil
  }

  /// On-screen windows (current Space, not minimized or hidden), front to back; with `onScreenOnly`
  /// false, every window (other Spaces, minimized, hidden apps too).
  static func list(onScreenOnly: Bool = true) -> [Window] {
    let options: CGWindowListOption = onScreenOnly ? [.optionOnScreenOnly, .excludeDesktopElements] : [.optionAll, .excludeDesktopElements]
    return windows(from: CGWindowListCopyWindowInfo(options, kCGNullWindowID))
  }

  /// Just these windows (those that still exist), wherever they are. Far cheaper than listing every
  /// window when only a few are wanted.
  static func describe(_ ids: [CGWindowID]) -> [Window] {
    guard !ids.isEmpty else { return [] }
    var ptrs: [UnsafeRawPointer?] = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
    let arr = ptrs.withUnsafeMutableBufferPointer { CFArrayCreate(nil, $0.baseAddress, $0.count, nil) }
    return windows(from: arr.flatMap { CGWindowListCreateDescriptionFromArray($0) })
  }

  private static func windows(from list: CFArray?) -> [Window] {
    (list as? [[String: Any]] ?? []).compactMap { w in
      guard let id = w[kCGWindowNumber as String] as? CGWindowID, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
        let b = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: b)
      else { return nil }
      return Window(id: id, pid: pid, layer: w[kCGWindowLayer as String] as? Int ?? 0, frame: frame,
                    title: w[kCGWindowName as String] as? String ?? "", alpha: w[kCGWindowAlpha as String] as? Double ?? 1,
                    owner: w[kCGWindowOwnerName as String] as? String)
    }
  }

  /// Mission Control or App Exposé is showing: every window on the Space drawn small, side by side, and those left out
  /// of a frame with them (their thumbnails aren't the windows themselves). Seen in `list()` as the system's window
  /// manager putting up its full-screen shield behind the thumbnails, and Mission Control's bar of Spaces (both well
  /// above the desktop's own windows, which the list leaves out).
  /// (Not the Dock's full-screen window: it's there whenever the Dock is in sight, an auto-hidden one shown too.)
  /// `display`: only one showing on it (global, top-left).
  static func overviewShowing(_ windows: [Window], on display: CGRect? = nil) -> Bool {
    windows.contains {
      $0.owner == "WindowManager" && ($0.title == "ExposeShieldWindow" || $0.title == "Spaces Bar")
        && display.map($0.frame.intersects) != false
    }
  }

  /// Real windows: normal windows and floating panels, not menu bar icons (status items), the menu
  /// bar itself, invisible windows or ones under 50 pt.
  static func isReal(_ w: Window) -> Bool {
    w.layer >= 0 && w.layer != Int(CGWindowLevelForKey(.statusWindow)) && w.layer != Int(CGWindowLevelForKey(.mainMenuWindow))
      && w.alpha > 0 && w.frame.width >= 50 && w.frame.height >= 50
  }

  /// The real windows matching `include` that are at least partly visible: some point of them (on a
  /// display) isn't covered by a window in front. `windows` is front to back, as `list()` returns it.
  /// Windows in front count as covering even if they're translucent (the window list can't tell).
  static func uncovered(_ windows: [Window], displays: [CGRect] = displayBounds(), where include: (Window) -> Bool) -> [Window] {
    let step: CGFloat = 12
    var out: [Window] = []
    for (i, w) in windows.enumerated() where isReal(w) && include(w) {
      let front = windows[..<i].filter {
        $0.layer >= 0 && $0.alpha > 0 && $0.frame.intersects(w.frame) && !isOverlay($0, displays: displays)
      }.map(\.frame)
      if isPartlyVisible(w.frame, coveredBy: front, displays: displays) { out.append(w) }
    }
    return out
  }

  /// A window above the ordinary ones that spans a whole display: one of the system's overlays, see-through but for
  /// what it draws on it (Notification Center's while a notification comes in, 0,0 1920×1243 at layer 23; the Dock's
  /// full-screen one). It covers nothing: counted as covering, a private window under it would seem out of sight and a
  /// frame be taken, showing it. (An app's own full-screen window is at the ordinary level, 0, and does cover.)
  static func isOverlay(_ w: Window, displays: [CGRect]) -> Bool {
    w.layer > 0 && displays.contains { w.frame.insetBy(dx: -1, dy: -1).contains($0) }
  }

  /// Samples a grid over `rect`: true if a sample on a display isn't inside any of `covers`.
  static func isPartlyVisible(_ rect: CGRect, coveredBy covers: [CGRect], displays: [CGRect]) -> Bool {
    let step: CGFloat = 12
    let r = rect.insetBy(dx: 1, dy: 1)
    guard r.width > 0, r.height > 0 else { return false }
    // Always sample the edges too, so a strip narrower than `step` along one isn't missed.
    func samples(_ lo: CGFloat, _ hi: CGFloat) -> [CGFloat] {
      Array(stride(from: lo, to: hi, by: step)) + [hi]
    }
    let xs = samples(r.minX, r.maxX), ys = samples(r.minY, r.maxY)
    for x in xs {
      for y in ys {
        let p = CGPoint(x: x, y: y)
        if displays.contains(where: { $0.contains(p) }), !covers.contains(where: { $0.contains(p) }) { return true }
      }
    }
    return false
  }

  /// Every active display's bounds (global, top-left origin).
  static func displayBounds() -> [CGRect] {
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
    return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
  }
}
