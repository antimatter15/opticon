import AppKit
import Sparkle

/// Keeps Opticon up to date without any windows: Sparkle checks the appcast (Info.plist's
/// SUFeedURL) in the background, downloads a new version quietly, and then it waits. The menu bar
/// menu says an update is ready ("Restart to Update"); picking that installs and relaunches,
/// otherwise it installs when Opticon next quits. Nothing pops up, even if a check fails.
///
/// This is a Sparkle "user driver": Sparkle asks it what to show at each step, and it answers
/// without showing anything, remembering just enough for the menu.
final class UpdateController: NSObject, SPUUserDriver, ObservableObject {
  static let shared = UpdateController()

  /// A check asked for (Settings › About › Check for Updates), and what came of it.
  enum Check: Equatable {
    case idle
    case checking
    case upToDate
    case failed(String)
  }

  enum State: Equatable {
    case idle
    /// A newer version (display version) is downloading.
    case downloading(String)
    /// Downloaded and verified: installs on quit, or now from the menu.
    case ready(String)
  }

  /// (The status item reads it each time its menu opens.)
  @Published private(set) var state = State.idle
  @Published private(set) var check = Check.idle
  /// How much of the update being downloaded has come (bytes), and how much there is (nil until known).
  @Published private(set) var downloaded: (received: UInt64, expected: UInt64?)?
  /// Unpacking the downloaded update (0…1), after the download.
  @Published private(set) var extracting: Double?
  /// When updates were last looked for (in the background or asked for).
  @Published private(set) var lastChecked: Date?

  /// When updates were last looked for, as Sparkle has it (its background checks included).
  var lastCheckDate: Date? { [updater?.lastUpdateCheckDate, lastChecked].compactMap { $0 }.max() }

  /// Whether updates can be had: the built app, with a feed (not a development build run from source).
  var isAvailable: Bool { updater != nil }

  private var updater: SPUUpdater?
  /// The menu's "Restart to Update" was picked: say yes to installing at the next step.
  private var installRequested = false

  /// Starts background checks, in the built app (where Info.plist names a feed); not in tests.
  func start() {
    guard updater == nil, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
    let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: nil)
    updater.automaticallyChecksForUpdates = true
    // Every hour (Sparkle's least; its default is a day, and the setting is kept, so it's set each launch).
    updater.updateCheckInterval = 3600
    do {
      try updater.start()
      self.updater = updater
      lastChecked = updater.lastUpdateCheckDate
    } catch {
      NSLog("Opticon: updates unavailable: \(error.localizedDescription)")
    }
  }

  /// Looks for a new version now (Settings › About). One that's found downloads quietly, as it
  /// would in the background, and is then ready to restart into.
  func checkNow() {
    guard let updater else {
      check = .failed("Updates aren't available in this build.")
      return
    }
    guard updater.canCheckForUpdates else { return }
    check = .checking
    updater.checkForUpdates()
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

  func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
    if !installRequested { check = .checking }
  }

  func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
    let version = appcastItem.displayVersionString
    lastChecked = Date()
    check = .idle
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
    lastChecked = Date()
    check = .upToDate
    acknowledgement()
  }

  func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
    NSLog("Opticon: update check failed: \(error.localizedDescription)")
    if check == .checking || downloaded != nil { check = .failed(error.localizedDescription) }
    downloaded = nil
    extracting = nil
    if case .downloading = state { state = .idle }
    installRequested = false
    acknowledgement()
  }

  func showDownloadInitiated(cancellation: @escaping () -> Void) {
    downloaded = (0, nil)
    extracting = nil
  }

  func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
    downloaded = (downloaded?.received ?? 0, expectedContentLength > 0 ? expectedContentLength : nil)
  }

  func showDownloadDidReceiveData(ofLength length: UInt64) {
    let now = (downloaded?.received ?? 0) + length
    downloaded = (now, downloaded?.expected)
  }

  func showDownloadDidStartExtractingUpdate() {
    extracting = 0
  }

  func showExtractionReceivedProgress(_ progress: Double) {
    extracting = progress
  }

  func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
    if case .downloading(let v) = state { state = .ready(v) }
    downloaded = nil
    extracting = nil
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
    downloaded = nil
    extracting = nil
  }
}
