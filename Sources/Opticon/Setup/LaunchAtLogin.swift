import Foundation
import ServiceManagement

enum LaunchAtLogin {
  static var isEnabled: Bool {
    SMAppService.mainApp.status == .enabled
  }

  static var needsApproval: Bool {
    SMAppService.mainApp.status == .requiresApproval
  }

  /// Returns an error message on failure.
  @discardableResult
  static func set(_ enabled: Bool) -> String? {
    do {
      if enabled {
        if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
      } else {
        if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
      }
      return nil
    } catch {
      NSLog("Opticon: launch at login \(enabled) failed: \(error)")
      return error.localizedDescription
    }
  }

  static func openLoginItemsSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }
}
