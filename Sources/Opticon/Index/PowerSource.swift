import Foundation
import IOKit.ps

enum PowerSource {
  /// True when the Mac is running on its battery (not connected to power). Desktops: always false.
  static func isOnBattery() -> Bool {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
    else { return false }
    return (type as String) == kIOPSBatteryPowerValue
  }
}
