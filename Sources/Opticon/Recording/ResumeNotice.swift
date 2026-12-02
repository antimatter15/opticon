import Foundation
import UserNotifications

/// A notification 30 seconds before a timed pause ends ("Recording resumes in 30 seconds"), so what's on screen then
/// isn't recorded by surprise; with a button to pause 30 minutes longer. Scheduled with the system as the pause is
/// set (it shows even if nothing in Opticon runs at that moment), and withdrawn when the pause changes or ends.
enum ResumeNotice {
  static let lead: TimeInterval = 30
  static let identifier = "opticon.resume-soon"
  static let category = "opticon.resume-soon"
  static let longerAction = "opticon.pause-longer"
  static let longerMinutes = 30

  /// Pauses longer, from the notification's button (set by the recording controller).
  @MainActor static var extend: ((Int) -> Void)?

  private static var center: UNUserNotificationCenter? {
    // Only in the app bundle (UNUserNotificationCenter crashes in test runners).
    Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil
  }

  /// When the notice should show for a pause ending at `until`: nil if there's no timed pause, or it ends too soon to
  /// warn of (it was set, or made longer, to end within the next 30 seconds).
  static func fireDate(until: Date?, now: Date = Date()) -> Date? {
    guard let until else { return nil }
    let at = until.addingTimeInterval(-lead)
    return at > now.addingTimeInterval(1) ? at : nil
  }

  /// Schedules the notice for the pause ending at `until` (replacing any earlier one), or withdraws it with none.
  static func schedule(until: Date?) {
    guard let center else { return }
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
    // (One shown for an earlier end is out of date.)
    center.removeDeliveredNotifications(withIdentifiers: [identifier])
    guard let until, let at = fireDate(until: until) else { return }
    // (Asks to send notifications the first time, if Opticon hasn't yet.)
    center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    let content = UNMutableNotificationContent()
    content.title = "Recording resumes in 30 seconds"
    content.body = "Opticon's pause ends at \(TimeFormat.minutes.string(from: until))."
    content.categoryIdentifier = category
    content.userInfo = ["resumeSoon": "1"]
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, at.timeIntervalSinceNow), repeats: false)
    center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
  }

  /// Its category, with the button (registered with the others: `AgentNotifications.setUp`).
  static var notificationCategory: UNNotificationCategory {
    UNNotificationCategory(identifier: category,
                           actions: [UNNotificationAction(identifier: longerAction, title: "Pause \(longerMinutes) Minutes Longer", options: [])],
                           intentIdentifiers: [], options: [])
  }
}
