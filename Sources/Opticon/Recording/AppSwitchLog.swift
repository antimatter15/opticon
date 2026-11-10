import AppKit

/// Logs each change of the frontmost app the moment it happens (frames are seconds apart, so they
/// miss quick switches and blur when one happened), into `app_switches`. Only while recording: when
/// recording stops, or an excluded app (or Opticon itself) comes to the front, a row with no app
/// marks that nothing is known from then on.
@MainActor
final class AppSwitchLog {
  private let database: () -> TextDatabase?
  private let settings: Settings
  /// What was last logged, so the same thing isn't logged twice ("" = nothing recorded).
  private var last: String?

  var recording = false {
    didSet {
      guard recording != oldValue else { return }
      if recording { log(NSWorkspace.shared.frontmostApplication) } else { logGap() }
    }
  }

  init(database: @escaping () -> TextDatabase?, settings: Settings? = nil) {
    self.database = database
    self.settings = settings ?? .shared
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] note in
      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      MainActor.assumeIsolated {
        guard let self, self.recording else { return }
        self.log(app)
      }
    }
  }

  private func log(_ app: NSRunningApplication?) {
    guard let app else { return logGap() }
    let unrecorded = app.processIdentifier == ProcessInfo.processInfo.processIdentifier
      || Settings.isExcluded(app.bundleIdentifier, name: app.localizedName, in: settings.excludedApps,
                             passwordManagers: settings.excludePasswordManagers)
    if unrecorded { return logGap() }
    let key = app.bundleIdentifier ?? app.localizedName ?? "?"
    guard key != last else { return }
    last = key
    let db = database(), name = app.localizedName, id = app.bundleIdentifier, t = Date().timeIntervalSince1970
    DispatchQueue.global(qos: .utility).async { db?.addAppSwitch(time: t, app: name, bundleID: id) }
  }

  private func logGap() {
    guard last != "" else { return }
    last = ""
    let db = database(), t = Date().timeIntervalSince1970
    DispatchQueue.global(qos: .utility).async { db?.addAppSwitch(time: t, app: nil, bundleID: nil) }
  }
}
