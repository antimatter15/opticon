import AppKit
import Combine
import Foundation

/// Combines the user's pause toggle, the incognito and excluded-folder checks, sleep/lock and permissions into
/// one state, and starts/stops the recorder to match.
@MainActor
final class RecordingController: ObservableObject {
  enum State: Equatable {
    case recording
    case pausedByUser
    case pausedIncognito
    case pausedChromePermission
    case pausedChromeUnresponsive
    case pausedFolder             // an excluded folder is open in Finder
    case pausedExcluded           // an excluded app, website, Photos album or the Trash is on screen
    case pausedFinderPermission   // can't ask Finder which folders are open
    case pausedFinderUnresponsive
    case pausedSystem           // asleep, locked, screensaver
    case pausedLowPower         // Low Power Mode is on, and set to pause recording
    case pausedPlayback           // Playback is open
    case pausedDiskFull           // under 1 GB free where the recordings go
    case needsScreenPermission
    case notSetUp

    var isRecording: Bool { self == .recording }

    var title: String {
      switch self {
      case .recording: return "Recording"
      case .pausedByUser: return "Paused"
      case .pausedIncognito: return "Paused — Private window on screen"
      case .pausedChromePermission: return "Paused — can't check for private windows"
      case .pausedChromeUnresponsive: return "Paused — a browser isn't responding"
      case .pausedFolder: return "Paused — Excluded folder open in Finder"
      case .pausedExcluded: return "Paused — Excluded content on screen"
      case .pausedFinderPermission: return "Paused — can't check Finder for excluded folders"
      case .pausedFinderUnresponsive: return "Paused — Finder isn't responding"
      case .pausedSystem: return "Paused — Mac asleep or locked"
      case .pausedLowPower: return "Paused — Low Power Mode"
      case .pausedPlayback: return "Screenshots paused — Playback is open"
      case .pausedDiskFull: return "Paused — disk almost full"
      case .needsScreenPermission: return "Screen Recording permission needed"
      case .notSetUp: return "Setup not finished"
      }
    }
  }

  @Published private(set) var state: State = .notSetUp
  /// Why nothing is being saved although recording is on (the screen can't be captured, or the folder
  /// can't be written), for the menu; nil while frames are being saved.
  @Published private(set) var problem: String?
  private var captureFailures = 0, saveFailures = 0
  private var captureProblem: String?, saveProblem: String?
  /// One failed capture or frame happens (a display changing, the encoder busy); several in a row is a problem.
  private static let failuresBeforeProblem = 3
  /// What excluded thing is on screen while `state == .pausedExcluded` (the recorder keeps checking).
  @Published private(set) var exclusion: ExclusionReason?

  let recorder = ScreenRecorder()
  let incognito = IncognitoMonitor()
  let folders = FolderMonitor()
  private let settings = Settings.shared
  private var systemPauseReasons = Set<String>()
  private var systemPaused: Bool { !systemPauseReasons.isEmpty }
  private var screenPermission = CGPreflightScreenCaptureAccess()
  private var bag = Set<AnyCancellable>()
  private var resumeTimer: Timer?
  private let audioWebsites = WebsiteGuard()
  private let audioPhotos = PhotosGuard()

  init() {
    recorder.input.shouldRecord = { [weak self] window, fresh in
      guard let self, self.inputAllowed(fresh: fresh), !self.playbackActive,
        window.pid != ProcessInfo.processInfo.processIdentifier,
        !self.recorder.excludedWindows().contains(window.id) else { return false }
      guard let app = NSRunningApplication(processIdentifier: window.pid) else { return false }
      let id = app.bundleIdentifier
      guard !Settings.isExcluded(id, name: app.localizedName, in: self.settings.excludedApps,
                                 passwordManagers: self.settings.excludePasswordManagers) else { return false }
      // URL and Photos album checks are asynchronous. A click can disappear before they return;
      // don't retain mouse telemetry for these surfaces when their privacy rules are enabled.
      if !self.settings.excludedSites.isEmpty, id.map(ContextReader.browsers.contains) == true { return false }
      if self.settings.pauseForIncognito, id == PhotosSensitiveDetector.bundleID { return false }
      if self.settings.pauseForIncognito, id == "com.apple.finder", TrashGuard.windows().contains(window.id) { return false }
      return true
    }
    recorder.gate = { [weak self] windows in
      guard let self else { return false }
      // Fresh incognito check right before every frame, so nothing slips in between polls.
      if self.settings.pauseForIncognito { self.incognito.refresh() }
      self.folders.refresh()
      self.update(windows: windows)
      // A browser's windows just changed and haven't been checked for private ones: skip this frame.
      if self.settings.pauseForIncognito, self.incognito.status == .checking || self.incognito.hasUncheckedWindows {
        return false
      }
      // Same for Finder's windows and excluded folders.
      if self.folders.status == .checking { return false }
      // While something excluded is on screen the recorder keeps ticking, to notice when it's gone.
      return self.state == .recording || self.state == .pausedExcluded
    }
    // Covered private windows and ones showing excluded folders are left out of the frame.
    recorder.excludedWindows = { [weak self] in
      guard let self else { return [] }
      return self.folders.excludedWindows.union(self.settings.pauseForIncognito ? self.incognito.privateWindowIDs ?? [] : [])
    }
    recorder.onExclusion = { [weak self] reason in
      guard let self, self.exclusion != reason else { return }
      self.exclusion = reason
      self.update()
    }
    recorder.onError = { [weak self] msg in
      guard let self else { return }
      if let msg {
        self.captureFailures += 1
        if self.captureFailures >= Self.failuresBeforeProblem || self.recorder.captureIsStuck { self.captureProblem = msg }
      } else {
        self.captureFailures = 0
        self.captureProblem = nil
      }
      self.refreshProblem()
      if !CGPreflightScreenCaptureAccess() {
        self.screenPermission = false
        self.update()
      }
    }
    // Frames that couldn't be written (disk full, the folder's volume gone); on the encode queue.
    recorder.sink.onSaved = { [weak self] saved, folder in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self else { return }
          if saved {
            self.saveFailures = 0
            self.saveProblem = nil
          } else {
            self.saveFailures += 1
            if self.saveFailures >= Self.failuresBeforeProblem {
              self.saveProblem = "can't save to “\(folder.lastPathComponent)”"
            }
          }
          self.refreshProblem()
        }
      }
    }

    settings.$userPaused.dropFirst().sink { [weak self] _ in self?.updateSoon() }.store(in: &bag)
    settings.$pauseUntil.sink { [weak self] _ in
      DispatchQueue.main.async {
        self?.scheduleResume()
        self?.update()
      }
    }.store(in: &bag)
    settings.$onboardingComplete.dropFirst().sink { [weak self] _ in self?.updateSoon() }.store(in: &bag)
    settings.$pauseInLowPowerMode.dropFirst().sink { [weak self] _ in self?.updateSoon() }.store(in: &bag)
    NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.update() }
    }
    settings.$pauseForIncognito.dropFirst().sink { [weak self] on in
      guard let self else { return }
      on ? self.incognito.start() : self.incognito.stop()
      self.updateSoon()
    }.store(in: &bag)
    settings.$captureInterval.dropFirst().sink { [weak self] _ in
      DispatchQueue.main.async { self?.recorder.intervalChanged() }
    }.store(in: &bag)
    incognito.$status.dropFirst().sink { [weak self] _ in self?.updateSoon() }.store(in: &bag)
    settings.$excludedFolders.sink { [weak self] list in
      guard let self else { return }
      list.isEmpty ? self.folders.stop() : self.folders.start()
      DispatchQueue.main.async { _ = self.folders.refresh(force: true) }  // the new list is set after willSet
      self.updateSoon()
    }.store(in: &bag)
    folders.$status.dropFirst().sink { [weak self] _ in self?.updateSoon() }.store(in: &bag)

    observeSystem()
    watchDiskSpace()
    if settings.pauseForIncognito { incognito.start() }

    // Notice when Screen Recording permission is granted or revoked.
    let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        // Paused until plugged in, and now it is.
        if self.settings.pauseUntilCharging, !PowerSource.isOnBattery() { self.resume() }
        let granted = CGPreflightScreenCaptureAccess()
        if granted != self.screenPermission {
          self.screenPermission = granted
          self.update()
        }
      }
    }
    RunLoop.main.add(t, forMode: .common)  // (for as long as the app runs)

    update()
  }

  /// Pause for a number of minutes, or indefinitely when `minutes` is nil.
  func pause(minutes: Int?) {
    settings.pauseUntilCharging = false
    settings.pauseUntilSleep = false
    if let minutes {
      settings.userPaused = false
      settings.pauseUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
    } else {
      settings.pauseUntil = nil
      settings.userPaused = true
    }
  }

  /// Pauses longer, from the menu while paused (its "+30m", "+1h"): a timed pause ends that much later; one that has no
  /// time of its own (until resumed, until plugged in, until sleep) becomes one ending that long from now.
  func extendPause(minutes: Int) {
    if let until = settings.pauseUntil, until > Date(), !settings.userPaused, !settings.pauseUntilCharging, !settings.pauseUntilSleep {
      settings.pauseUntil = until.addingTimeInterval(TimeInterval(minutes * 60))
    } else {
      pause(minutes: minutes)
    }
  }

  /// Pause until the Mac is connected to power (only offered while on battery).
  func pauseUntilCharging() {
    settings.userPaused = false
    settings.pauseUntil = nil
    settings.pauseUntilSleep = false
    settings.pauseUntilCharging = true
    update()
  }

  /// Pause until the Mac next goes to sleep (offered while on power).
  func pauseUntilSleep() {
    settings.userPaused = false
    settings.pauseUntil = nil
    settings.pauseUntilCharging = false
    settings.pauseUntilSleep = true
    update()
  }

  func resume() {
    settings.pauseUntilCharging = false
    settings.pauseUntilSleep = false
    settings.pauseUntil = nil
    settings.userPaused = false
  }

  /// Whether audio captions may run now: the same rules as recording (set up, not paused by the
  /// user, screen not locked or asleep, no private window in sight, excluded folder or unchecked windows), except
  /// that Playback being open doesn't stop them; Playback only pauses screenshots. A private window that's open but
  /// covered, minimized or on another Space doesn't pause them, as it doesn't pause the screen (the user's choice:
  /// one rule for both, though its sound, unlike its picture, can't be left out of what's captured).
  func audioAllowed() -> Bool {
    guard settings.onboardingComplete, !isUserPaused, !systemPaused, !lowPowerPaused, !diskFull, !maintenanceActive else { return false }
    if settings.pauseForIncognito {
      incognito.refresh()
      // (As for the screen: not while windows are being checked, or a browser can't be asked.)
      guard incognito.status == .clear || incognito.status == .incognitoOpen, !incognito.hasUncheckedWindows,
        !incognito.privateWindowVisible
      else { return false }
    }
    folders.refresh()
    return folders.status == .clear
  }

  /// Why audio captions can't run now, in a few words for the menu (Start Microphone greyed out, with this under it);
  /// nil when nothing lasting stops them. (A check under way, a browser's or Finder's windows just changed, isn't
  /// one: it's over in a moment. Excluded apps and sites on screen are checked as captions run, not here.)
  func audioPausedReason() -> String? {
    guard settings.onboardingComplete else { return "Opticon isn't set up yet" }
    if isUserPaused { return "Recording is paused" }
    if systemPaused { return "The screen is locked or asleep" }
    if lowPowerPaused { return "Low Power Mode is on" }
    if diskFull { return "The disk is full" }
    if maintenanceActive { return "Opticon is busy with the recordings" }
    if settings.pauseForIncognito {
      incognito.refresh()
      if incognito.privateWindowVisible { return "A private window is on screen" }
      switch incognito.status {
      case .needsPermission: return "Opticon can't check \(incognito.privateBrowser ?? "a browser") for private windows"
      case .unresponsive: return "\(incognito.unresponsive?.browser ?? "A browser") isn't answering"
      default: break
      }
    }
    folders.refresh()
    switch folders.status {
    case .folderOpen: return "An excluded folder is open in Finder"
    case .needsPermission: return "Opticon can't check Finder for excluded folders"
    case .unresponsive: return "Finder isn't answering"
    default: return nil
    }
  }

  /// Audio isn't allowed only because a check is under way (a browser's windows just changed and haven't been checked for
  /// private ones, or Finder's for excluded folders): nothing lasting stops it. Over in a moment either way.
  func audioCheckPending() -> Bool {
    guard audioPausedReason() == nil else { return false }
    return settings.pauseForIncognito && (incognito.status == .checking || incognito.hasUncheckedWindows)
      || folders.status == .checking
  }

  /// `audioAllowed()` for the mouse: the same answer reused for half a second (it doesn't depend on the
  /// window under the pointer, and asked ten times a second while the mouse moved it was most of the
  /// cost of watching it). A press, or anything that makes recording's state be worked out again,
  /// asks afresh; each frame checks again before keeping any input.
  private var inputAllowedAnswer: (at: TimeInterval, allowed: Bool)?
  private func inputAllowed(fresh: Bool) -> Bool {
    let now = ProcessInfo.processInfo.systemUptime
    if !fresh, let a = inputAllowedAnswer, now - a.at < 0.5 { return a.allowed }
    let allowed = audioAllowed()
    inputAllowedAnswer = (now, allowed)
    return allowed
  }

  /// Audio continues during Playback and between screenshots, so it must check exclusions itself.
  func checkAudioPrivacy() async -> Bool {
    guard audioAllowed() else { return false }
    let sites = settings.excludedSites, apps = settings.excludedApps
    let privateOn = settings.pauseForIncognito, passwords = settings.excludePasswordManagers
    let photos = privateOn ? await audioPhotos.shouldHidePhotos() : false
    guard let blocked = await audioWebsites.blockedWindows(sites: sites), audioAllowed(),
      sites == settings.excludedSites, apps == settings.excludedApps,
      privateOn == settings.pauseForIncognito, passwords == settings.excludePasswordManagers else { return false }
    let trash = privateOn ? TrashGuard.windows() : []
    let ownPID = ProcessInfo.processInfo.processIdentifier
    return ScreenWindows.uncovered(ScreenWindows.list()) { w in
      guard w.pid != ownPID else { return false }
      let app = NSRunningApplication(processIdentifier: w.pid)
      return blocked.contains(w.id) || trash.contains(w.id)
        || Settings.isExcluded(app?.bundleIdentifier, name: app?.localizedName, in: apps, passwordManagers: passwords)
        || (photos && app?.bundleIdentifier == PhotosSensitiveDetector.bundleID)
    }.isEmpty
  }

  /// Recording stops while Playback is on screen; otherwise it would only capture what's behind it.
  var maintenanceActive = false { didSet { update() } }

  var playbackActive = false {
    didSet { if oldValue != playbackActive { update() } }
  }

  var isUserPaused: Bool {
    settings.userPaused || timedPauseActive || settings.pauseUntilCharging || settings.pauseUntilSleep
  }

  private var timedPauseActive: Bool {
    guard let until = settings.pauseUntil else { return false }
    return until > Date()
  }

  /// Re-arms the timer that ends a timed pause.
  private func scheduleResume() {
    resumeTimer?.invalidate()
    resumeTimer = nil
    // (And the notification 30 s before it ends: set again, or withdrawn, with the pause.)
    ResumeNotice.extend = { [weak self] minutes in self?.extendPause(minutes: minutes) }
    ResumeNotice.schedule(until: settings.pauseUntil.flatMap { $0 > Date() ? $0 : nil })
    guard let until = settings.pauseUntil else { return }
    let t = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        if let end = self.settings.pauseUntil, end <= Date() { self.settings.pauseUntil = nil }
        self.update()
      }
    }
    RunLoop.main.add(t, forMode: .common)
    resumeTimer = t
  }

  private func refreshProblem() {
    let p = state == .recording ? saveProblem ?? captureProblem : nil
    if problem != p { problem = p }
  }

  /// Published values update after `willSet`, so re-evaluate on the next runloop turn.
  private func updateSoon() {
    DispatchQueue.main.async { [weak self] in self?.update() }
  }

  /// `windows`: `ScreenWindows.list()` if already read for a frame (its other checks judge from the same list).
  func update(windows: [ScreenWindows.Window]? = nil) {
    // (The mouse's per-window answers are reused for a moment; whatever changed may change them.)
    recorder.input.forgetAnswers()
    inputAllowedAnswer = nil
    let newState: State
    if !settings.onboardingComplete {
      newState = .notSetUp
    } else if !screenPermission {
      newState = .needsScreenPermission
    } else if isUserPaused || maintenanceActive {
      newState = .pausedByUser
    } else if playbackActive {
      newState = .pausedPlayback
    } else if systemPaused {
      newState = .pausedSystem
    } else if lowPowerPaused {
      newState = .pausedLowPower
    } else if diskFull {
      newState = .pausedDiskFull
    } else if settings.pauseForIncognito && incognito.privateWindowVisible(in: windows) {
      // Only while one can be seen: covered, minimized or on another Space, it's left out of the frame.
      newState = .pausedIncognito
    } else if settings.pauseForIncognito && incognito.status == .needsPermission {
      newState = .pausedChromePermission
    } else if settings.pauseForIncognito && incognito.status == .unresponsive {
      newState = .pausedChromeUnresponsive
    } else if folders.status == .folderOpen {
      newState = .pausedFolder
    } else if folders.status == .needsPermission {
      newState = .pausedFinderPermission
    } else if folders.status == .unresponsive {
      newState = .pausedFinderUnresponsive
    } else if exclusion != nil {
      newState = .pausedExcluded
    } else {
      newState = .recording
    }

    if newState != state { state = newState }
    // While something private or excluded is on screen the recorder keeps ticking (taking no frames),
    // to notice when it's covered or gone.
    if newState == .recording || newState == .pausedExcluded || newState == .pausedIncognito {
      recorder.start()
    } else {
      recorder.stop()
      // Checked again when recording resumes.
      if exclusion != nil { exclusion = nil }
      captureFailures = 0
      saveFailures = 0
      captureProblem = nil
      saveProblem = nil
    }
    refreshProblem()
  }

  /// Low Power Mode is on, and recording is set to pause for it: no screen, microphone or sound until it's off.
  private var lowPowerPaused: Bool {
    settings.pauseInLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled
  }

  /// The disk the recordings go to has under 1 GB free: nothing more is recorded until there's room
  /// again (the tray menu offers to delete old recordings).
  private var diskFull = false
  private var diskTimer: Timer?

  private func watchDiskSpace() {
    checkDiskSpace()
    let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.checkDiskSpace() }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    diskTimer = t
  }

  private func checkDiskSpace() {
    guard let free = StorageFit.freeBytes(at: settings.storageFolder) else { return }
    let full = StorageFit.isFull(freeBytes: free, wasFull: diskFull)
    guard full != diskFull else { return }
    diskFull = full
    update()
  }

  private func observeSystem() {
    let ws = NSWorkspace.shared.notificationCenter
    let dnc = DistributedNotificationCenter.default()

    func on(_ center: NotificationCenter, _ name: Notification.Name, _ reason: String, _ paused: Bool) {
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self else { return }
          if paused { self.systemPauseReasons.insert(reason) } else { self.systemPauseReasons.remove(reason) }
          self.watchSystemPause()
          // "Pause until sleep" ends when the Mac (or its displays) goes to sleep.
          if paused, reason == "sleep" || reason == "display", self.settings.pauseUntilSleep {
            self.settings.pauseUntilSleep = false
          }
          self.update()
        }
      }
    }
    on(ws, NSWorkspace.willSleepNotification, "sleep", true)
    on(ws, NSWorkspace.didWakeNotification, "sleep", false)
    on(ws, NSWorkspace.screensDidSleepNotification, "display", true)
    on(ws, NSWorkspace.screensDidWakeNotification, "display", false)
    on(ws, NSWorkspace.sessionDidResignActiveNotification, "session", true)
    on(ws, NSWorkspace.sessionDidBecomeActiveNotification, "session", false)
    on(dnc, .init("com.apple.screenIsLocked"), "lock", true)
    on(dnc, .init("com.apple.screenIsUnlocked"), "lock", false)
    on(dnc, .init("com.apple.screensaver.didstart"), "screensaver", true)
    on(dnc, .init("com.apple.screensaver.didstop"), "screensaver", false)
  }

  /// Checks, while a system pause is on, that the Mac is still asleep, locked or away: its ending
  /// notification can fail to come (a sleep that macOS starts and then abandons, with no wake after it),
  /// and the pause would otherwise last until Opticon quits.
  private var systemCheck: Timer?

  private func watchSystemPause() {
    guard systemPaused else {
      systemCheck?.invalidate()
      systemCheck = nil
      return
    }
    guard systemCheck == nil else { return }
    let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        if self.systemPaused, SystemActivity.plainlyInUse() {
          self.systemPauseReasons.removeAll()
          self.update()
        }
        self.watchSystemPause()
      }
    }
    t.tolerance = 1
    RunLoop.main.add(t, forMode: .common)
    systemCheck = t
  }
}

/// Whether someone is using the Mac right now, whatever notifications said: input in the last few
/// seconds, in this user's session, unlocked, with the display on and no screensaver.
enum SystemActivity {
  static func plainlyInUse(within seconds: TimeInterval = 5) -> Bool {
    let anyInput = CGEventType(rawValue: ~0)!
    guard CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) < seconds else { return false }
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    guard session[kCGSessionOnConsoleKey as String] as? Bool == true,
      session["CGSSessionScreenIsLocked"] as? Bool != true
    else { return false }
    guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return false }
    return !NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.ScreenSaver.Engine" }
  }
}

