import AppKit
import ApplicationServices
import CoreGraphics

/// Global ⌘⇧-scroll gesture. Uses an event tap (needs Accessibility) so the triggering scroll
/// is swallowed instead of also scrolling the app underneath; falls back to a passive monitor.
///
/// The tap sees every scroll on the Mac before the app it's for, and that app waits for the answer.
/// So it's served on a thread of its own, which lets ordinary scrolling through without asking the
/// main thread: when Opticon is busy, scrolling elsewhere doesn't stutter. Only the gesture itself
/// (and the rest of its swipe) is decided on the main thread.
@MainActor
final class ScrollHotkey {
  /// Called with the scroll delta (positive = back in time). Return true to swallow the event.
  var onTrigger: (CGFloat) -> Bool = { _ in false }
  /// Called with other scrolls that follow the gesture (no ⌘⇧: the keys were let go while the swipe
  /// coasts on), until one isn't swallowed. Return true to swallow it, so it doesn't reach the app
  /// underneath while Playback is still opening.
  var onOtherScroll: (CGFloat) -> Bool = { _ in false }
  /// Called with trackpad pinches while `capturesPinch` is on. Return true to swallow the event.
  var onPinch: (NSEvent) -> Bool = { _ in false }
  /// Playback is up: pinches are for its timeline. They're taken here because the system sends a
  /// pinch to the app in front, and with Playback up that's still the app underneath (Playback's
  /// window doesn't make Opticon the active app): the pinch zoomed that app's page, unseen, and
  /// not the timeline.
  var capturesPinch: Bool {
    get { context.capturesPinch }
    set { context.capturesPinch = newValue }
  }

  private var monitor: Any?
  private let context = TapContext()

  static var hasAccessibility: Bool { AXIsProcessTrusted() }

  init() { context.owner = self }

  deinit {
    context.tearDown()
  }

  func start() {
    stop()
    if Self.hasAccessibility, installTap() {
      return
    }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
      MainActor.assumeIsolated {
        guard let self, Self.matches(e.modifierFlags) else { return }
        _ = self.onTrigger(ScrollAxisLock.shared.delta(dy: e.scrollingDeltaY, dx: e.scrollingDeltaX, precise: e.hasPreciseScrollingDeltas,
                                                       began: e.phase == .began))
      }
    }
  }

  func stop() {
    context.tearDown()
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }

  private func installTap() -> Bool {
    let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue) | CGEventMask(1 << gestureEventType)
    let retained = Unmanaged.passRetained(context)
    guard let tap = CGEvent.tapCreate(
      tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
      eventsOfInterest: mask, callback: scrollTapCallback, userInfo: retained.toOpaque())
    else {
      retained.release()
      return false
    }
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    let runLoop = Self.tapRunLoop
    context.install(tap: tap, source: src, runLoop: runLoop, retained: retained)
    CFRunLoopAddSource(runLoop, src, .commonModes)
    CFRunLoopWakeUp(runLoop)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
  }

  /// The run loop of the tap's thread (started the first time a tap is installed; it lives as long as the app).
  private static let tapRunLoop: CFRunLoop = {
    final class Box: @unchecked Sendable { var loop: CFRunLoop? }
    let box = Box(), ready = DispatchSemaphore(value: 0)
    let thread = Thread {
      box.loop = CFRunLoopGetCurrent()
      // A run loop with nothing to wait for returns at once; this keeps it going between taps.
      RunLoop.current.add(NSMachPort(), forMode: .common)
      ready.signal()
      CFRunLoopRun()
    }
    thread.name = "opticon.scroll-tap"
    thread.qualityOfService = .userInteractive
    thread.start()
    ready.wait()
    return box.loop!
  }()

  /// On the main thread: what to do with a scroll the tap asked about. True to swallow it.
  fileprivate func decide(gesture: Bool, dy: CGFloat, dx: CGFloat, precise: Bool) -> Bool {
    let delta = ScrollAxisLock.shared.delta(dy: dy, dx: dx, precise: precise)
    return gesture ? onTrigger(delta) : onOtherScroll(delta)
  }

  nonisolated fileprivate static func matches(_ flags: NSEvent.ModifierFlags) -> Bool {
    let f = flags.intersection([.command, .shift, .option, .control])
    return f == [.command, .shift]
  }
}

/// What the tap's thread shares with the main thread.
private final class TapContext: @unchecked Sendable {
  private let lock = NSLock()
  private var _tap: CFMachPort?
  private var _source: CFRunLoopSource?
  private var _runLoop: CFRunLoop?
  private var _retained: Unmanaged<TapContext>?
  private var _followingGesture = false
  /// Only touched on the main thread.
  weak var owner: ScrollHotkey?

  var tap: CFMachPort? {
    get { lock.withLock { _tap } }
    set { lock.withLock { _tap = newValue } }
  }
  private var _capturesPinch = false
  var capturesPinch: Bool {
    get { lock.withLock { _capturesPinch } }
    set { lock.withLock { _capturesPinch = newValue } }
  }
  /// The gesture was just used: the scrolls after it are asked about too, until one is let through.
  var followingGesture: Bool {
    get { lock.withLock { _followingGesture } }
    set { lock.withLock { _followingGesture = newValue } }
  }

  func install(tap: CFMachPort, source: CFRunLoopSource?, runLoop: CFRunLoop, retained: Unmanaged<TapContext>) {
    lock.withLock {
      _tap = tap
      _source = source
      _runLoop = runLoop
      _retained = retained
    }
  }

  /// Disables, invalidates, and removes the tap; releases the callback's retained reference on the
  /// tap's run loop so no in-flight callback can ever dereference a freed `TapContext`.
  func tearDown() {
    let (tap, source, runLoop, retained): (CFMachPort?, CFRunLoopSource?, CFRunLoop?, Unmanaged<TapContext>?) = lock.withLock {
      let result = (_tap, _source, _runLoop, _retained)
      _tap = nil
      _source = nil
      _runLoop = nil
      _retained = nil
      _followingGesture = false
      return result
    }
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: false)
      CFMachPortInvalidate(tap)
    }
    if let source, let runLoop {
      CFRunLoopRemoveSource(runLoop, source, .commonModes)
    }
    if let retained {
      if let runLoop {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
          retained.release()
        }
        CFRunLoopWakeUp(runLoop)
      } else {
        retained.release()
      }
    }
  }
}

/// Trackpad gestures (pinch, rotate…) as the event tap sees them; `CGEventType` has no name for it.
private let gestureEventType: UInt32 = 29

/// Runs on the tap's thread.
private func scrollTapCallback(
  proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  let pass = Unmanaged.passUnretained(event)
  guard let userInfo else { return pass }
  let context = Unmanaged<TapContext>.fromOpaque(userInfo).takeUnretainedValue()
  if type == .tapDisabledByTimeout {
    if let tap = context.tap { CGEvent.tapEnable(tap: tap, enable: true) }
    return pass
  }
  if type == .tapDisabledByUserInput {
    return pass
  }
  if type.rawValue == gestureEventType {
    guard context.capturesPinch else { return pass }
    let swallow = DispatchQueue.main.sync {
      MainActor.assumeIsolated { () -> Bool in
        guard let owner = context.owner, let e = NSEvent(cgEvent: event), e.type == .magnify else { return false }
        return owner.onPinch(e)
      }
    }
    return swallow ? nil : pass
  }
  guard type == .scrollWheel else { return pass }
  let gesture = ScrollHotkey.matches(NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue)))
  // Ordinary scrolling: straight through.
  guard gesture || context.followingGesture else { return pass }
  let dy = CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1))
  let dx = CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2))
  let precise = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
  let swallow = DispatchQueue.main.sync {
    MainActor.assumeIsolated { context.owner?.decide(gesture: gesture, dy: dy, dx: dx, precise: precise) ?? false }
  }
  context.followingGesture = gesture || swallow
  return swallow ? nil : pass
}
