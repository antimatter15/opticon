import Foundation
import Combine

/// All user preferences, persisted in UserDefaults.
@MainActor
final class Settings: ObservableObject {
  static let shared = Settings()

  private let defaults = UserDefaults.standard

  static let intervalOptions: [TimeInterval] = [1, 2, 5, 10, 30]
  static let retentionOptions: [Int] = [0, 1, 3, 7, 14, 30, 90]  // days, 0 = forever

  @Published var onboardingComplete: Bool {
    didSet { defaults.set(onboardingComplete, forKey: "onboardingComplete") }
  }

  /// The setup wizard step last shown, so quitting midway (e.g. Quit & Reopen for a permission)
  /// resumes there. Cleared when setup finishes.
  @Published var onboardingStep: Int {
    didSet { defaults.set(onboardingStep, forKey: "onboardingStep") }
  }

  @Published var storageFolder: URL {
    didSet { defaults.set(storageFolder.path, forKey: "storageFolder") }
  }

  /// Seconds between captured frames.
  @Published var captureInterval: TimeInterval {
    didSet { defaults.set(captureInterval, forKey: "captureInterval") }
  }

  @Published var quality: CaptureQuality {
    didSet { defaults.set(quality.rawValue, forKey: "captureQuality") }
  }

  /// Delete recordings older than this many days. 0 keeps everything.
  @Published var retentionDays: Int {
    didSet { defaults.set(retentionDays, forKey: "retentionDays") }
  }

  /// The user's own pause toggle. Persisted so a manual pause survives restarts.
  @Published var userPaused: Bool {
    didSet { defaults.set(userPaused, forKey: "userPaused") }
  }

  /// End of a timed pause ("Pause for 15m"). nil when not on a timed pause.
  @Published var pauseUntil: Date? {
    didSet { defaults.set(pauseUntil, forKey: "pauseUntil") }
  }

  /// Pause lengths offered in the menu, in minutes.
  static let pausePresetMinutes = [30, 60]

  /// Paused until the Mac is plugged in (chosen from the menu while on battery).
  @Published var pauseUntilCharging: Bool {
    didSet { defaults.set(pauseUntilCharging, forKey: "pauseUntilCharging") }
  }

  /// Paused until the Mac next sleeps (lid closed, Sleep, displays asleep); chosen from the menu while
  /// on power. Recording carries on as usual after it wakes.
  @Published var pauseUntilSleep: Bool {
    didSet {
      defaults.set(pauseUntilSleep, forKey: "pauseUntilSleep")
      // When it was chosen: on the next launch it holds only if the Mac hasn't restarted or slept since.
      if pauseUntilSleep, !oldValue { defaults.set(Date(), forKey: "pauseUntilSleepSince") }
      if !pauseUntilSleep { defaults.removeObject(forKey: "pauseUntilSleepSince") }
    }
  }

  /// Whether a pause until sleep chosen at `since` still holds: the Mac has neither started up nor
  /// woken from sleep after it (either would have ended it, with Opticon quit or not).
  nonisolated static func pauseUntilSleepHolds(since: Date?, bootTime: Date? = SystemClock.bootTime,
                                               wakeTime: Date? = SystemClock.wakeTime) -> Bool {
    guard let since, let bootTime else { return false }
    return since > bootTime && (wakeTime.map { $0 < since } ?? true)
  }

  /// Apps whose windows are never captured (bundle IDs). Their helpers are covered too.
  @Published var excludedApps: [String] {
    didSet { defaults.set(excludedApps, forKey: "excludedApps") }
  }

  /// Website domains whose browser windows are never captured (e.g. "chase.com", subdomains too).
  @Published var excludedSites: [String] {
    didSet { defaults.set(excludedSites, forKey: "excludedSites") }
  }

  /// Folders (subfolders too) that pause recording while open in Finder, as normalized paths.
  @Published var excludedFolders: [String] {
    didSet { defaults.set(excludedFolders, forKey: "excludedFolders") }
  }

  /// Never record password managers. On by default.
  @Published var excludePasswordManagers: Bool {
    didSet { defaults.set(excludePasswordManagers, forKey: "excludePasswordManagers") }
  }

  /// Known password managers by bundle ID (and their helpers).
  nonisolated static let passwordManagerBundleIDs = [
    "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx",
    "com.apple.Passwords", "com.apple.keychainaccess",
    "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.hicknhacksoftware.MacPass",
    "com.markmcguill.strongbox.mac", "com.markmcguill.strongbox", "com.keepassium.mac",
    "com.lastpass.lastpassmacdesktop", "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal",
    "com.keepersecurity.passwordmanager", "com.callpod.keepermac.lite", "com.nordsec.nordpass",
    "me.proton.pass.electron", "in.sinew.Enpass-Desktop", "com.siber.roboform", "com.outercorner.Secrets",
  ]

  /// The password managers covered, as shown to the user.
  /// What the "Private" exclusion covers, for display.
  nonisolated static let privateContentDescription =
    "Pauses while a Chrome Incognito, Safari or Firefox private window is open, and while Photos' Hidden or Recently Deleted album or the Trash is on screen."

  nonisolated static let passwordManagerDisplayNames = [
    "1Password", "Apple Passwords", "Keychain Access", "Bitwarden", "KeePassXC", "KeePassium", "MacPass",
    "Strongbox", "LastPass", "Dashlane", "Keeper", "NordPass", "Proton Pass", "Enpass", "RoboForm", "Secrets",
  ]

  /// App names, for versions or editions whose bundle ID isn't in the list above.
  nonisolated static let passwordManagerNames = [
    "1password", "bitwarden", "keepassxc", "keepassium", "macpass", "strongbox", "lastpass", "dashlane",
    "keeper password manager", "keeper", "nordpass", "proton pass", "enpass", "roboform",
    "passwords", "keychain access", "secrets",
  ]

  /// Whether an app is excluded: on the user's list (or a helper of one), or a password manager.
  nonisolated static func isExcluded(_ bundleID: String?, name: String? = nil, in list: [String],
                                     passwordManagers: Bool = false) -> Bool {
    if let id = bundleID?.lowercased() {
      let all = passwordManagers ? list + passwordManagerBundleIDs : list
      if all.contains(where: { e in let e = e.lowercased(); return id == e || id.hasPrefix(e + ".") }) { return true }
    }
    if passwordManagers, let n = name?.lowercased() {
      // Exact names, or e.g. "1Password 7" / "Bitwarden Beta".
      if passwordManagerNames.contains(where: { n == $0 || n.hasPrefix($0 + " ") }) { return true }
    }
    return false
  }

  /// Capture what the Mac is playing and keep a transcript as captions (the audio itself isn't kept).
  @Published var captureAudio: Bool {
    didSet { defaults.set(captureAudio, forKey: "captureAudio") }
  }

  /// Caption the microphone while another app is recording from it (a meeting); the audio isn't kept.
  @Published var captureMeetingAudio: Bool {
    didSet { defaults.set(captureMeetingAudio, forKey: "captureMeetingAudio") }
  }

  /// The default microphone, by unique ID: recorded when there's no calling app's microphone to follow ("" =
  /// the Mac's input, or the built-in one while that's a Bluetooth headset's). Its name too, to
  /// show it while it isn't connected.
  @Published var microphone: String {
    didSet { defaults.set(microphone, forKey: "microphone") }
  }
  @Published var microphoneName: String {
    didSet { defaults.set(microphoneName, forKey: "microphoneName") }
  }

  /// Offer suggested questions for the agent above Playback's search bar ("Summarize my day", …).
  @Published var suggestedActions: Bool {
    didSet { defaults.set(suggestedActions, forKey: "suggestedActions") }
  }

  /// The language captions are transcribed in, as a locale identifier ("" = the system language).
  @Published var captionLanguage: String {
    didSet { defaults.set(captionLanguage, forKey: CaptionLanguage.key) }
  }

  /// Keep the raw audio captions are made from (in <storage>/Audio). For testing; off by default.
  @Published var keepRawAudio: Bool {
    didSet { defaults.set(keepRawAudio, forKey: "keepRawAudio") }
  }


  /// Paint over API keys and tokens in recordings and keep them out of the searchable text.
  @Published var redactSecrets: Bool {
    didSet { defaults.set(redactSecrets, forKey: "redactSecrets") }
  }

  /// Paint over personal information (card numbers, SSNs, IBANs) and keep it out of the searchable text.
  @Published var redactPII: Bool {
    didSet { defaults.set(redactPII, forKey: "redactPII") }
  }

  var redactionKinds: SecretPatterns.Kinds {
    var k: SecretPatterns.Kinds = []
    if redactSecrets { k.insert(.secrets) }
    if redactPII { k.insert(.pii) }
    return k
  }

  /// The "Private" exclusion: pause while a private browsing window is open, and leave out Photos'
  /// Hidden / Recently Deleted albums and Finder's Trash.
  @Published var pauseForIncognito: Bool {
    didSet { defaults.set(pauseForIncognito, forKey: "pauseForIncognito") }
  }

  /// Run OCR on captured frames so Playback can search screen text.
  @Published var ocrEnabled: Bool {
    didSet { defaults.set(ocrEnabled, forKey: "ocrEnabled") }
  }

  /// How much text reading to do on battery (and in Low Power Mode).
  enum BatteryReading: String, CaseIterable, Sendable {
    /// The same as on power: every frame at full quality, and the backlog too.
    case full
    /// New frames get a quick, lighter read, redone at full quality once on power.
    case quick
    /// Nothing is read until there's power.
    case wait

    var label: String {
      switch self {
      case .full: "Full quality"
      case .quick: "Balanced"
      case .wait: "Battery optimized"
      }
    }
  }
  /// (Shown as "Battery optimization".) New installs start battery optimized.
  /// How far agents (Claude Code, Codex) and the check scripts of their monitors are kept in.
  enum AgentSandbox: String, CaseIterable, Sendable, Identifiable {
    /// No network; files only in their own folder (the recordings are read-only).
    case full
    /// Anything (any file, any command, the internet, the user's MCP servers), but what isn't routine waits for the
    /// user's OK in Playback: Claude Code in auto mode, its classifier passing on what it won't allow by itself;
    /// Codex in its workspace sandbox, asking to go beyond it. A daemon's check still runs in the full sandbox.
    case ask
    /// Nothing held back: any file, any command, the internet, the user's MCP servers.
    case none
    var id: String { rawValue }
    var title: String {
      switch self {
      case .full: return "Full sandbox"
      case .ask: return "Ask me"
      case .none: return "No sandbox (dangerous)"
      }
    }
    /// The sandbox a daemon's check script runs in (nobody is there to ask, every minute).
    var forChecks: AgentSandbox { self == .ask ? .full : self }
  }
  @Published var agentSandbox: AgentSandbox {
    didSet { defaults.set(agentSandbox.rawValue, forKey: "agentSandbox") }
  }

  @Published var batteryReading: BatteryReading {
    didSet { defaults.set(batteryReading.rawValue, forKey: "batteryReading") }
  }

  /// Nothing is recorded in Low Power Mode (screen, microphone, sound): paused until it's off. Off by default.
  @Published var pauseInLowPowerMode: Bool {
    didSet { defaults.set(pauseInLowPowerMode, forKey: "pauseInLowPowerMode") }
  }

  /// Correct OCR with the text apps expose through Accessibility.
  @Published var useAccessibilityText: Bool {
    didSet { defaults.set(useAccessibilityText, forKey: "useAccessibilityText") }
  }

  /// Copying text or an image from Playback also bookmarks that region.
  @Published var bookmarkCopies: Bool {
    didSet { defaults.set(bookmarkCopies, forKey: "bookmarkCopies") }
  }

  @Published var playbackGestureEnabled: Bool {
    didSet { defaults.set(playbackGestureEnabled, forKey: "playbackGestureEnabled") }
  }

  static var defaultStorageFolder: URL {
    FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Opticon", isDirectory: true)
  }

  private init() {
    onboardingComplete = defaults.bool(forKey: "onboardingComplete")
    onboardingStep = defaults.integer(forKey: "onboardingStep")
    if let path = defaults.string(forKey: "storageFolder") {
      storageFolder = URL(fileURLWithPath: path, isDirectory: true)
    } else {
      storageFolder = Self.defaultStorageFolder
    }
    let interval = defaults.double(forKey: "captureInterval")
    captureInterval = interval > 0 ? interval : 2
    quality = CaptureQuality(rawValue: defaults.string(forKey: "captureQuality") ?? "") ?? .high
    retentionDays = defaults.object(forKey: "retentionDays") as? Int ?? 30
    userPaused = defaults.bool(forKey: "userPaused")
    pauseUntilCharging = defaults.bool(forKey: "pauseUntilCharging")
    let untilSleep = defaults.bool(forKey: "pauseUntilSleep")
      && Self.pauseUntilSleepHolds(since: defaults.object(forKey: "pauseUntilSleepSince") as? Date)
    if !untilSleep {
      defaults.removeObject(forKey: "pauseUntilSleep")
      defaults.removeObject(forKey: "pauseUntilSleepSince")
    }
    pauseUntilSleep = untilSleep
    let until = defaults.object(forKey: "pauseUntil") as? Date
    pauseUntil = (until.map { $0 > Date() } ?? false) ? until : nil
    excludedApps = defaults.stringArray(forKey: "excludedApps") ?? []
    excludedSites = defaults.stringArray(forKey: "excludedSites") ?? []
    excludedFolders = defaults.stringArray(forKey: "excludedFolders") ?? []
    excludePasswordManagers = defaults.object(forKey: "excludePasswordManagers") as? Bool ?? true
    redactSecrets = defaults.bool(forKey: "redactSecrets")  // off by default
    captureAudio = defaults.bool(forKey: "captureAudio")  // off by default
    captureMeetingAudio = defaults.bool(forKey: "captureMeetingAudio")  // off by default
    keepRawAudio = defaults.bool(forKey: "keepRawAudio")  // off by default
    microphone = defaults.string(forKey: "microphone") ?? ""
    microphoneName = defaults.string(forKey: "microphoneName") ?? ""
    captionLanguage = defaults.string(forKey: CaptionLanguage.key) ?? ""
    suggestedActions = defaults.object(forKey: "suggestedActions") as? Bool ?? true
    redactPII = defaults.bool(forKey: "redactPII")  // off by default
    pauseForIncognito = defaults.object(forKey: "pauseForIncognito") as? Bool ?? true
    ocrEnabled = defaults.object(forKey: "ocrEnabled") as? Bool ?? true
    batteryReading = defaults.string(forKey: "batteryReading").flatMap(BatteryReading.init) ?? .wait
    pauseInLowPowerMode = defaults.bool(forKey: "pauseInLowPowerMode")
    // ("internet", a level there used to be: Ask me, which reaches the internet with the user's OK.)
    agentSandbox = defaults.string(forKey: "agentSandbox").flatMap(AgentSandbox.init) ?? .ask
    useAccessibilityText = defaults.object(forKey: "useAccessibilityText") as? Bool ?? true
    bookmarkCopies = defaults.object(forKey: "bookmarkCopies") as? Bool ?? true
    playbackGestureEnabled = defaults.object(forKey: "playbackGestureEnabled") as? Bool ?? true
  }

  static func label(forInterval interval: TimeInterval) -> String {
    let s = Int(interval)
    return s == 1 ? "Every second" : "Every \(s) seconds"
  }

  static func label(forRetention days: Int) -> String {
    switch days {
    case 0: return "Forever"
    case 1: return "1 day"
    default: return "\(days) days"
    }
  }
}

enum CaptureQuality: String, CaseIterable, Identifiable {
  case standard  // 1080p
  case high      // 1440p
  case native    // full display resolution

  var id: String { rawValue }

  var label: String {
    switch self {
    case .standard: return "Standard (1080p)"
    case .high: return "High (1440p)"
    case .native: return "Native resolution"
    }
  }

  /// Max output height in pixels, nil for native.
  var maxHeight: Int? {
    switch self {
    case .standard: return 1080
    case .high: return 1440
    case .native: return nil
    }
  }
}

/// When the Mac last started up and last woke from sleep (from the kernel; nil if it can't say).
enum SystemClock {
  static var bootTime: Date? { time("kern.boottime") }
  static var wakeTime: Date? { time("kern.waketime") }

  private static func time(_ name: String) -> Date? {
    var tv = timeval()
    var size = MemoryLayout<timeval>.size
    guard sysctlbyname(name, &tv, &size, nil, 0) == 0, tv.tv_sec > 0 else { return nil }
    return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1_000_000)
  }
}
