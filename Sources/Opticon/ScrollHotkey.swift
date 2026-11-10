import AppKit
import ApplicationServices
import CoreGraphics

/// Global ⌘⇧-scroll gesture. Uses an event tap (needs Accessibility) so the triggering scroll
/// is swallowed instead of also scrolling the app underneath; falls back to a passive monitor.
@MainActor
final class ScrollHotkey {
  /// Called with the scroll delta (positive = back in time). Return true to swallow the event.
  var onTrigger: (CGFloat) -> Bool = { _ in false }
  /// Called with every other scroll (no ⌘⇧: the keys were let go while the swipe coasts on). Return
  /// true to swallow it, so it doesn't reach the app underneath while Playback is still opening.
  var onOtherScroll: (CGFloat) -> Bool = { _ in false }

  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var monitor: Any?
  private(set) var mode: Mode = .off

  enum Mode { case off, eventTap, passiveMonitor }

  static var hasAccessibility: Bool { AXIsProcessTrusted() }

  static func requestAccessibility() {
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
  }

  func start() {
    stop()
    if Self.hasAccessibility, installTap() {
      mode = .eventTap
      return
    }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
      MainActor.assumeIsolated {
        guard let self, Self.matches(e.modifierFlags) else { return }
        _ = self.onTrigger(playbackDelta(dy: e.scrollingDeltaY, dx: e.scrollingDeltaX, precise: e.hasPreciseScrollingDeltas))
      }
    }
    mode = .passiveMonitor
  }

  func stop() {
    if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    tap = nil
    source = nil
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    mode = .off
  }

  private func installTap() -> Bool {
    let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
    let info = Unmanaged.passUnretained(self).toOpaque()
    guard let tap = CGEvent.tapCreate(
      tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
      eventsOfInterest: mask, callback: scrollTapCallback, userInfo: info)
    else { return false }
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    self.tap = tap
    self.source = src
    return true
  }

  fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      return Unmanaged.passUnretained(event)
    }
    guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }
    let dy = CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1))
    let dx = CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2))
    let precise = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
    let delta = playbackDelta(dy: dy, dx: dx, precise: precise)
    let swallow = Self.matches(NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue)))
      ? onTrigger(delta) : onOtherScroll(delta)
    return swallow ? nil : Unmanaged.passUnretained(event)
  }

  private static func matches(_ flags: NSEvent.ModifierFlags) -> Bool {
    let f = flags.intersection([.command, .shift, .option, .control])
    return f == [.command, .shift]
  }
}

private func scrollTapCallback(
  proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  guard let userInfo else { return Unmanaged.passUnretained(event) }
  let hotkey = Unmanaged<ScrollHotkey>.fromOpaque(userInfo).takeUnretainedValue()
  // Installed on the main run loop, so we're on the main thread.
  return MainActor.assumeIsolated { hotkey.handle(type: type, event: event) }
}
