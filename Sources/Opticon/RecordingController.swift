import AppKit
import Combine
import Foundation

/// Combines the user's pause toggle, the incognito check, sleep/lock and permissions into
/// one state, and starts/stops the recorder to match.
@MainActor
final class RecordingController: ObservableObject {
  enum State: Equatable {
    case recording
    case pausedByUser
    case pausedIncognito
    case pausedChromePermission
    case pausedChromeUnresponsive
    case pausedSystem           // asleep, locked, screensaver
    case pausedPlayback           // Playback is open
    case needsScreenPermission
    case notSetUp

    var isRecording: Bool { self == .recording }

    var title: String {
      switch self {
      case .recording: return "Recording"
      case .pausedByUser: return "Paused"
      case .pausedIncognito: return "Paused — Private window open"
      case .pausedChromePermission: return "Paused — can't check for private windows"
      case .pausedChromeUnresponsive: return "Paused — a browser isn't responding"
      case .pausedSystem: return "Paused — screen locked"
      case .pausedPlayback: return "Paused — Playback is open"
      case .needsScreenPermission: return "Screen Recording permission needed"
      case .notSetUp: return "Setup not finished"
      }
    }
  }

  @Published private(set) var state: State = .notSetUp
  @Published private(set) var lastError: String?

  let recorder = ScreenRecorder()
  let incognito = IncognitoMonitor()
  private let settings = Settings.shared
  private var systemPauseReasons = Set<String>()
  private var systemPaused: Bool { !systemPauseReasons.isEmpty }
  private var screenPermission = CGPreflightScreenCaptureAccess()
  private var bag = Set<AnyCancellable>()
  private var permissionTimer: Timer?
  private var resumeTimer: Timer?

  init() {
    recorder.gate = { [weak self] in
      guard let self else { return false }
      // Fresh incognito check right before every frame, so nothing slips in between polls.
      if self.settings.pauseForIncognito { self.incognito.refresh() }
      self.update()
      // A browser's windows just changed and haven't been checked for private ones: skip this frame.
      if self.settings.pauseForIncognito && self.incognito.status == .checking { return false }
      return self.state == .recording
    }
    recorder.onError = { [weak self] msg in
      guard let self else { return }
      if self.lastError != msg { self.lastError = msg }
      if !CGPreflightScreenCaptureAccess() {
        self.screenPermission = false
        self.update()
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
    settings.$pauseForIncognito.dropFirst().sink { [weak self] on in
      guard let self else { return }
      on ? self.incognito.start() : self.incognito.stop()
      self.updateSoon()
    }.store(in: &bag)
    settings.$captureInterval.dropFirst().sink { [weak self] _ in
      DispatchQueue.main.async { self?.recorder.intervalChanged() }
    }.store(in: &bag)
    incognito.$status.dropFirst().sink { [weak self] _ in self?.updateSoon() }.store(in: &bag)

    observeSystem()
    if settings.pauseForIncognito { incognito.start() }

    // Notice when Screen Recording permission is granted or revoked.
    let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        let granted = CGPreflightScreenCaptureAccess()
        if granted != self.screenPermission {
          self.screenPermission = granted
          self.update()
        }
      }
    }
    RunLoop.main.add(t, forMode: .common)
    permissionTimer = t

    update()
  }

  /// Pause for a number of minutes, or indefinitely when `minutes` is nil.
  func pause(minutes: Int?) {
    if let minutes {
      settings.userPaused = false
      settings.pauseUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
    } else {
      settings.pauseUntil = nil
      settings.userPaused = true
    }
  }

  func resume() {
    settings.pauseUntil = nil
    settings.userPaused = false
  }

  /// Recording stops while Playback is on screen; otherwise it would only capture what's behind it.
  var playbackActive = false {
    didSet { if oldValue != playbackActive { update() } }
  }

  func togglePause() {
    isUserPaused ? resume() : pause(minutes: nil)
  }

  var isUserPaused: Bool { settings.userPaused || timedPauseActive }

  private var timedPauseActive: Bool {
    guard let until = settings.pauseUntil else { return false }
    return until > Date()
  }

  /// Re-arms the timer that ends a timed pause.
  private func scheduleResume() {
    resumeTimer?.invalidate()
    resumeTimer = nil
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

  /// Published values update after `willSet`, so re-evaluate on the next runloop turn.
  private func updateSoon() {
    DispatchQueue.main.async { [weak self] in self?.update() }
  }

  func update() {
    let newState: State
    if !settings.onboardingComplete {
      newState = .notSetUp
    } else if !screenPermission {
      newState = .needsScreenPermission
    } else if isUserPaused {
      newState = .pausedByUser
    } else if playbackActive {
      newState = .pausedPlayback
    } else if systemPaused {
      newState = .pausedSystem
    } else if settings.pauseForIncognito && incognito.status == .incognitoOpen {
      newState = .pausedIncognito
    } else if settings.pauseForIncognito && incognito.status == .needsPermission {
      newState = .pausedChromePermission
    } else if settings.pauseForIncognito && incognito.status == .unresponsive {
      newState = .pausedChromeUnresponsive
    } else {
      newState = .recording
    }

    if newState != state { state = newState }
    if newState == .recording {
      recorder.start()
    } else {
      recorder.stop()
    }
  }

  private func observeSystem() {
    let ws = NSWorkspace.shared.notificationCenter
    let dnc = DistributedNotificationCenter.default()

    func on(_ center: NotificationCenter, _ name: Notification.Name, _ reason: String, _ paused: Bool) {
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self else { return }
          if paused { self.systemPauseReasons.insert(reason) } else { self.systemPauseReasons.remove(reason) }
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
}
