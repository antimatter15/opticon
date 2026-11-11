import AppKit

/// The running apps, listed once and kept until an app starts or quits. Asking the system about
/// every app takes several milliseconds, and the privacy checks ask before every frame and more.
enum RunningApps {
  struct App: Sendable {
    let pid: pid_t
    let bundleID: String?
    let name: String?
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var kept: (apps: [App], at: Date)?
  /// Counts apps starting and quitting: a list made across one isn't kept.
  nonisolated(unsafe) private static var changes = 0
  /// A kept list is made again after this long whatever happened (in case a start or quit went unnoticed).
  private static let maxAge: TimeInterval = 10

  private static let observing: Void = {
    let nc = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
      nc.addObserver(forName: name, object: nil, queue: nil) { _ in
        lock.withLock {
          kept = nil
          changes += 1
        }
      }
    }
  }()

  static func all() -> [App] {
    _ = observing
    let (list, before) = lock.withLock { () -> ([App]?, Int) in
      if let k = kept, Date().timeIntervalSince(k.at) < maxAge { return (k.apps, changes) }
      return (nil, changes)
    }
    if let list { return list }
    let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.map {
      App(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier, name: $0.localizedName)
    }
    lock.withLock { if changes == before { kept = (apps, Date()) } }
    return apps
  }

  /// The process of the running app with this bundle ID, if any.
  static func pid(of bundleID: String) -> pid_t? { all().first { $0.bundleID == bundleID }?.pid }
}
