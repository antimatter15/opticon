import AppKit
import Sparkle

/// Keeps Opticon up to date without any windows: Sparkle checks the appcast (Info.plist's
/// SUFeedURL) in the background, downloads a new version quietly, and then it waits. The menu bar
/// menu says an update is ready ("Restart to Update"); picking that installs and relaunches,
/// otherwise it installs when Opticon next quits. Nothing pops up, even if a check fails.
///
/// This is a Sparkle "user driver": Sparkle asks it what to show at each step, and it answers
/// without showing anything, remembering just enough for the menu.
final class UpdateController: NSObject, SPUUserDriver {
  static let shared = UpdateController()

  enum State: Equatable {
    case idle
    /// A newer version (display version) is downloading.
    case downloading(String)
    /// Downloaded and verified: installs on quit, or now from the menu.
    case ready(String)
  }

  private(set) var state = State.idle {
    didSet { if state != oldValue { onChange?() } }
  }
  /// Called on the main thread when `state` changes (the status item updates its menu).
  var onChange: (() -> Void)?

  private var updater: SPUUpdater?
  /// The menu's "Restart to Update" was picked: say yes to installing at the next step.
  private var installRequested = false

  /// Starts background checks, in the built app (where Info.plist names a feed); not in tests.
  func start() {
    guard updater == nil, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
    let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: nil)
    updater.automaticallyChecksForUpdates = true
    do {
      try updater.start()
      self.updater = updater
    } catch {
      NSLog("Opticon: updates unavailable: \(error.localizedDescription)")
    }
  }

  /// From the menu: install the downloaded update and relaunch.
  func installAndRelaunch() {
    guard case .ready = state, let updater else { return }
    installRequested = true
    // Picks the downloaded update back up; the answers below then say "install".
    updater.checkForUpdates()
  }

  // MARK: SPUUserDriver

  func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
    // Always check (it's how Opticon gets fixes); never send a system profile.
    reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
  }

  func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

  func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
    let version = appcastItem.displayVersionString
    switch state.stage {
    case .notDownloaded:
      // Fetch it quietly.
      self.state = .downloading(version)
      reply(.install)
    case .downloaded, .installing:
      self.state = .ready(version)
      reply(installRequested ? .install : .dismiss)
    @unknown default:
      reply(.dismiss)
    }
  }

  func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
  func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

  func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
    acknowledgement()
  }

  func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
    NSLog("Opticon: update check failed: \(error.localizedDescription)")
    if case .downloading = state { state = .idle }
    installRequested = false
    acknowledgement()
  }

  func showDownloadInitiated(cancellation: @escaping () -> Void) {}
  func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
  func showDownloadDidReceiveData(ofLength length: UInt64) {}
  func showDownloadDidStartExtractingUpdate() {}
  func showExtractionReceivedProgress(_ progress: Double) {}

  func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
    if case .downloading(let v) = state { state = .ready(v) }
    // Dismissing leaves it to install when Opticon quits; the menu can ask for it sooner.
    reply(installRequested ? .install : .dismiss)
  }

  func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {}

  func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
    state = .idle
    acknowledgement()
  }

  func showUpdateInFocus() {}

  func dismissUpdateInstallation() {
    // The session ended; a downloaded update stays ready (it installs on quit).
    if case .downloading = state { state = .idle }
    installRequested = false
  }
}
