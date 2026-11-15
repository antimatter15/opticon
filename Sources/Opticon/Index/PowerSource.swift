import Foundation
import IOKit.ps

enum PowerSource {
  private static let state = CachedPowerState(read: readBattery)
  private static let notification: CFRunLoopSource? = {
    guard let source = IOPSNotificationCreateRunLoopSource({ _ in state.refresh() }, nil)?.takeRetainedValue()
    else { return nil }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    state.refresh()
    return source
  }()

  /// True when the Mac is running on its battery (not connected to power). Desktops: always false.
  static func isOnBattery() -> Bool {
    // If notifications cannot be installed, retain the old live-query behavior.
    guard notification != nil else { return readBattery() }
    return state.onBattery
  }

  private static func readBattery() -> Bool {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
    else { return false }
    return (type as String) == kIOPSBatteryPowerValue
  }
}

/// Reads are frequent and cross OCR/encode queues; power notifications refresh the snapshot.
final class CachedPowerState: @unchecked Sendable {
  private let lock = NSLock()
  private let read: () -> Bool
  private var battery: Bool

  init(read: @escaping () -> Bool) {
    self.read = read
    battery = read()
  }

  var onBattery: Bool { lock.withLock { battery } }
  func refresh() { lock.withLock { battery = read() } }
}
