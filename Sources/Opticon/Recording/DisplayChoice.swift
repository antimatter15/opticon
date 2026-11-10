import AppKit
import CoreGraphics

/// Which display to capture, with several connected: the one being worked on.
enum DisplayChoice {
  /// The keyboard goes to the focused window and the pointer acts where it is, so whichever was used
  /// last says where the user is: typing in a window on one display with the pointer parked on
  /// another captures the window; moving, clicking or scrolling over the other display captures that.
  /// With neither used for a while the choice simply stays (the order of the two doesn't change).
  ///
  /// - `focus`: the display with the front app's front window (nil if unknown).
  /// - `pointer`: the display under the pointer.
  static func choose(focus: CGDirectDisplayID?, pointer: CGDirectDisplayID?,
                     secondsSinceKey: TimeInterval, secondsSincePointer: TimeInterval) -> CGDirectDisplayID? {
    guard let focus, let pointer, focus != pointer else { return pointer ?? focus }
    return secondsSinceKey < secondsSincePointer ? focus : pointer
  }

  /// The choice right now.
  @MainActor static func current(ownPID: pid_t) -> CGDirectDisplayID? {
    let pointer = displayUnderPointer()
    // One display: nothing to choose (and nothing to look up).
    guard NSScreen.screens.count > 1 else { return pointer }
    func since(_ types: [CGEventType]) -> TimeInterval {
      types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? .infinity
    }
    return choose(focus: focusDisplay(ownPID: ownPID), pointer: pointer,
                  secondsSinceKey: since([.keyDown]),
                  secondsSincePointer: since([.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel]))
  }

  @MainActor static func displayUnderPointer() -> CGDirectDisplayID? {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    return screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
  }

  /// The display holding (most of) the front app's front window.
  @MainActor static func focusDisplay(ownPID: pid_t) -> CGDirectDisplayID? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID,
      let window = ScreenWindows.list().first(where: { $0.pid == app.processIdentifier && $0.layer == 0 && ScreenWindows.isReal($0) })
    else { return nil }
    return display(containing: window.frame)
  }

  /// The display a rectangle (global, top-left origin) is mostly on.
  static func display(containing rect: CGRect) -> CGDirectDisplayID? {
    var count: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &count)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetActiveDisplayList(count, &ids, &count)
    return mostOverlapping(rect, among: ids.prefix(Int(count)).map { ($0, CGDisplayBounds($0)) })
  }

  static func mostOverlapping<ID>(_ rect: CGRect, among displays: [(ID, CGRect)]) -> ID? {
    var best: ID?
    var bestArea: CGFloat = 0
    for (id, bounds) in displays {
      let shared = bounds.intersection(rect)
      guard !shared.isNull else { continue }
      let area = shared.width * shared.height
      if area > bestArea {
        best = id
        bestArea = area
      }
    }
    return best
  }

  /// What's in front on a display, for labelling a frame of it when the focused window is on another
  /// one: the frontmost real window that's mostly on it.
  static func frontWindow(on display: CGRect, excluding hidden: Set<pid_t>) -> ScreenWindows.Window? {
    ScreenWindows.list().first { w in
      // Ordinary windows only: not the Dock, overlays or floating panels.
      guard w.layer == 0, ScreenWindows.isReal(w), !hidden.contains(w.pid) else { return false }
      let shared = w.frame.intersection(display)
      if shared.isNull { return false }
      let sharedArea = shared.width * shared.height, area = w.frame.width * w.frame.height
      return sharedArea > area / 2
    }
  }
}
