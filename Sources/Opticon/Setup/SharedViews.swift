import AppKit
import CoreAudio
import SwiftUI

/// Polls permission state once a second while a setup/settings window is open.
@MainActor
final class PermissionState: ObservableObject {
  @Published var screenRecording = CGPreflightScreenCaptureAccess()
  @Published var accessibility = ScrollHotkey.hasAccessibility
  @Published var chromeInstalled = IncognitoMonitor.isChromeInstalled
  @Published var chromeAccess: Bool?   // nil = Chrome not running, can't tell
  @Published var launchAtLogin = LaunchAtLogin.isEnabled
  /// Apple Events to Finder (for excluded folders). nil until checked or while no folder is excluded.
  @Published var finderAccess: FinderAccess?

  enum FinderAccess: Equatable { case granted, notAsked, denied }

  private var timer: Timer?
  private weak var incognito: IncognitoMonitor?

  init(incognito: IncognitoMonitor) {
    self.incognito = incognito
    refresh()
  }

  func startPolling() {
    guard timer == nil else { return }
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  func stopPolling() {
    timer?.invalidate()
    timer = nil
  }

  func refresh() {
    set(\.screenRecording, CGPreflightScreenCaptureAccess())
    set(\.accessibility, ScrollHotkey.hasAccessibility)
    set(\.chromeInstalled, IncognitoMonitor.isChromeInstalled)
    // Asked off the main thread: the system call can hang.
    if let incognito {
      Task { [weak self] in
        let granted = await incognito.permissionGranted()
        self?.set(\.chromeAccess, granted)
      }
    } else {
      set(\.chromeAccess, nil)
    }
    set(\.launchAtLogin, LaunchAtLogin.isEnabled)
    if Settings.shared.excludedFolders.isEmpty {
      set(\.finderAccess, nil)
    } else {
      Task { [weak self] in
        let status = await Task.detached { FinderQuery.permission(askUser: false) }.value
        self?.set(\.finderAccess, Self.finderAccess(status))
      }
    }
  }

  nonisolated static func finderAccess(_ status: OSStatus) -> FinderAccess {
    switch status {
    case noErr: return .granted
    case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
    default: return .denied
    }
  }

  /// Shows the "Opticon wants to control Finder" prompt (if it hasn't been answered), else opens
  /// System Settings › Automation.
  func requestFinderAccess() {
    Task { [weak self] in
      let status = await Task.detached { FinderQuery.permission(askUser: true) }.value
      let access = Self.finderAccess(status)
      self?.set(\.finderAccess, access)
      if access == .denied { Permissions.openAutomationSettings() }
    }
  }

  private func set<T: Equatable>(_ kp: ReferenceWritableKeyPath<PermissionState, T>, _ v: T) {
    if self[keyPath: kp] != v { self[keyPath: kp] = v }
  }
}

struct StatusPill: View {
  let ok: Bool
  var okText = "Granted"
  var notOkText = "Not granted"

  var body: some View {
    HStack(spacing: 5) {
      Circle().fill(ok ? Color.green : Color.orange).frame(width: 7, height: 7)
      Text(ok ? okText : notOkText).font(.caption.weight(.medium))
    }
    .padding(.horizontal, 8).padding(.vertical, 3)
    .background(Capsule().fill(Color.primary.opacity(0.06)))
  }
}

struct FolderPicker: View {
  @Binding var folder: URL

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "folder.fill").foregroundStyle(Color.accentColor)
      Text(ExcludedFolders.abbreviated(folder.path))
        .lineLimit(1).truncationMode(.middle)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button("Choose…") { choose() }
    }
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Use Folder"
    panel.message = "New recordings will be saved here. Existing recordings stay in the previous folder; choose it again to browse them."
    panel.directoryURL = folder.deletingLastPathComponent()
    NSApp.activate(ignoringOtherApps: true)
    if panel.runModal() == .OK, let url = panel.url { folder = url }
  }
}

/// Rough disk use per day for the selected interval and quality: the HEVC video plus the search index.
/// Measured on a MacBook (Standard, every 2 s, Nov 2026): 11–22 KB per 1668×1080 frame, ~14 KB on
/// average, i.e. ~8 KB per megapixel; the index added ~20% on top. Rounded up for busier screens
/// (video, lots of scrolling). Recording usually runs 12+ hours a day, not 8.
/// Whether the disk has room for the recordings the chosen settings will keep (setup's Storage step).
enum StorageFit {
  /// Free space on the disk `folder` is (or will be) on, as the system counts it for files the user
  /// asked for (it includes space it can clear); nil if it can't be read.
  static func freeBytes(at folder: URL) -> Int64? {
    // The folder may not exist yet: ask about the nearest one that does.
    var url = folder.standardizedFileURL
    while !FileManager.default.fileExists(atPath: url.path), url.path != "/" { url.deleteLastPathComponent() }
    return try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
  }

  /// The disk is nearly full (under 1 GB free) and the recordings take more than 2 GB of it: deleting
  /// old ones would help. The recordings are only measured when the disk is that full.
  static func isRunningLow(folder: URL) -> Bool {
    guard let free = freeBytes(at: folder), free < 1_000_000_000 else { return false }
    return isRunningLow(freeBytes: free, recordingsBytes: RecordingsLibrary.totalSize(of: folder))
  }

  /// Too little room to go on recording: under 1 GB free. Once stopped for that, recording waits for
  /// a little more than that (1.2 GB), so it doesn't start and stop right at the line.
  static func isFull(freeBytes: Int64, wasFull: Bool) -> Bool {
    freeBytes < (wasFull ? 1_200_000_000 : 1_000_000_000)
  }

  static func isRunningLow(freeBytes: Int64, recordingsBytes: Int64) -> Bool {
    freeBytes < 1_000_000_000 && recordingsBytes > 2_000_000_000
  }

  /// What to say, and whether there's room. `retentionDays` 0 is forever: then how long the free space lasts.
  static func note(freeBytes: Int64, gbPerDay: Double, retentionDays: Int) -> (text: String, enough: Bool) {
    let freeGB = Double(freeBytes) / 1_000_000_000
    let free = String(format: freeGB < 10 ? "%.1f GB" : "%.0f GB", freeGB)
    let days = gbPerDay > 0 ? freeGB / gbPerDay : .infinity
    if retentionDays == 0 {
      // Under a month of room isn't much of "forever".
      return ("\(free) free on this disk: room for about \(duration(days: days)) of recordings.", days >= 30)
    }
    let kept = retentionDays == 1 ? "1 day" : "\(retentionDays) days"
    let need = String(format: gbPerDay * Double(retentionDays) < 10 ? "%.1f GB" : "%.0f GB", gbPerDay * Double(retentionDays))
    if days >= Double(retentionDays) {
      return ("\(free) free on this disk: enough to keep \(kept) of recordings (about \(need)).", true)
    }
    return ("Only \(free) free on this disk: keeping \(kept) of recordings needs about \(need). It would fill up in about \(duration(days: days)).",
            false)
  }

  /// "5 days", "7 months", "3 years".
  static func duration(days: Double) -> String {
    let months = days / 30.44
    if months < 1 { return days < 1.5 ? "1 day" : "\(Int(days)) days" }
    if months < 24 { return Int(months) == 1 ? "1 month" : "\(Int(months)) months" }
    return "\(Int(months / 12)) years"
  }
}

func estimatedGBPerDay(interval: TimeInterval, quality: CaptureQuality, screenPixels: CGSize? = nil) -> Double {
  let hours: Double = 8
  let kbPerMegapixel = 10.0
  let indexOverhead = 1.25
  // The frame size as captured: the main display's pixels, scaled down to the quality's height.
  let screen = screenPixels ?? NSScreen.main.map {
    CGSize(width: $0.frame.width * $0.backingScaleFactor, height: $0.frame.height * $0.backingScaleFactor)
  } ?? CGSize(width: 2880, height: 1800)
  let frame = ScreenRecorder.outputSize(pixelWidth: Int(screen.width), pixelHeight: Int(screen.height),
                                        maxShortSide: quality.maxHeight)
  let (w, h) = (Double(frame.width), Double(frame.height))
  let frames = hours * 3600 / interval
  return frames * w * h / 1_000_000 * kbPerMegapixel * indexOverhead / 1_000_000
}

func formatBytes(_ b: Int64) -> String {
  ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
}

/// "Grant…" that runs the guided System Settings flow (vendored AskForPermission): System
/// Settings opens at the right pane and a card docks beside it with Opticon's icon to drag into
/// the list. It's a styled label rather than a Button because the flow needs this view's
/// on-screen frame as the card's starting point.
struct GrantPermissionButton: View {
  let kind: PermissionKind
  var title = "Grant…"
  var prominent = false
  var onResult: (PermissionRequestResult) -> Void = { _ in }
  @State private var hover = false

  var body: some View {
    Text(title)
      .font(.system(size: 13, weight: prominent ? .semibold : .regular))
      .foregroundStyle(prominent ? Color.white : Color.primary)
      .padding(.horizontal, prominent ? 14 : 10)
      .frame(height: prominent ? 28 : 22)
      .background(
        RoundedRectangle(cornerRadius: 6)
          .fill(prominent ? Color.accentColor.opacity(hover ? 0.85 : 1) : Color.primary.opacity(hover ? 0.14 : 0.08))
      )
      .onHover { hover = $0 }
      .requestsPermission(kind) { result in
        if case .unavailable = result {
          // Not running as an app bundle, or System Settings wouldn't open: plain fallback.
          switch kind {
          case .screenRecording: Permissions.openScreenRecordingSettings()
          default: Permissions.openAccessibilitySettings()
          }
        }
        onResult(result)
      }
      .help("Opens System Settings with a guide: drag Opticon into the list")
  }
}

/// A small "Beta" tag for features that are still being tuned.
struct BetaBadge: View {
  var body: some View {
    Text("BETA")
      .font(.system(size: 9, weight: .bold))
      .tracking(0.5)
      .foregroundStyle(.orange)
      .padding(.horizontal, 5).padding(.vertical, 1.5)
      .background(Capsule().fill(Color.orange.opacity(0.15)))
  }
}

/// The two redaction checkboxes, shared by setup and Settings. Each caption sits right under its title.
/// "Battery optimization": how much text reading happens on battery, as a three-stop slider with what
/// the chosen stop does under it. Used in Settings and setup.
struct BatteryOptimizationSlider: View {
  @ObservedObject var settings: Settings

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Battery optimization")
      Slider(value: Binding(
        get: { Double(Settings.BatteryReading.allCases.firstIndex(of: settings.batteryReading) ?? 2) },
        set: { settings.batteryReading = Settings.BatteryReading.allCases[min(2, max(0, Int($0.rounded())))] }),
             in: 0...2, step: 1)
        .labelsHidden()
        .accessibilityLabel("Battery optimization")
        .accessibilityValue(settings.batteryReading.label)
      // The three stops' names, under the ends and the middle of the track.
      HStack {
        Text(Settings.BatteryReading.full.label).frame(maxWidth: .infinity, alignment: .leading)
        Text(Settings.BatteryReading.quick.label).frame(maxWidth: .infinity, alignment: .center)
        Text(Settings.BatteryReading.wait.label).frame(maxWidth: .infinity, alignment: .trailing)
      }
      .font(.caption).foregroundStyle(.secondary)
    }
    .disabled(!settings.ocrEnabled)
    Text(note).font(.caption).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    if settings.batteryReading != .full, !settings.redactionKinds.isEmpty {
      Text("Redaction is on, and isn't compatible with battery optimization: text is still read from every frame before it's saved.")
        .font(.caption).foregroundStyle(.orange)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var note: String {
    switch settings.batteryReading {
    case .full: "Full quality: on battery, text is read the same as on power. This uses the most energy."
    case .quick: "Balanced: on battery, new frames get a faster, lighter read and are re-read at full quality once you're plugged in; catching up on older frames waits for power."
    case .wait: "Battery optimized: on battery, nothing is read; frames are searchable once you're plugged in. A frame you stop on in Playback is still read on the spot."
    }
  }
}

struct RedactionToggles: View {
  @ObservedObject var settings: Settings
  /// The kind asked for while battery optimization is on: it's turned on once the user agrees to
  /// read text at full quality on battery too.
  @State private var asked: ReferenceWritableKeyPath<Settings, Bool>?

  var body: some View {
    toggle("API keys and tokens", "Keys like sk-…, AKIA…, ghp_…, passwords in config files, and other long random-looking tokens.",
           \.redactSecrets)
    toggle("Personal information", "Email addresses, phone numbers, street addresses, card and bank account numbers, "
             + "Social Security and other ID numbers, passport and license numbers, dates of birth and IP addresses.",
           \.redactPII)
      .alert("Redaction isn't compatible with battery optimization", isPresented: Binding(
        get: { asked != nil }, set: { if !$0 { asked = nil } })
      ) {
        Button("Turn On Redaction") {
          settings.batteryReading = .full
          if let asked { settings[keyPath: asked] = true }
          asked = nil
        }
        Button("Cancel", role: .cancel) { asked = nil }
      } message: {
        Text("Redaction reads the text of every frame before saving it. Turning it on sets battery optimization to Full quality, which uses more energy on battery.")
      }
  }

  private func toggle(_ title: String, _ caption: String, _ kind: ReferenceWritableKeyPath<Settings, Bool>) -> some View {
    // Turning one on needs battery optimization at Full quality (asked about first); turning one off always works.
    let guarded = Binding(get: { settings[keyPath: kind] }, set: { on in
      if on, settings.batteryReading != .full {
        asked = kind
      } else {
        settings[keyPath: kind] = on
      }
    })
    return Toggle(isOn: guarded) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(caption).font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// "Caption your Mac's audio": turning it on asks for Speech Recognition access first (macOS asks
/// for audio-recording access itself the first time something plays). Used in Settings and setup.
struct CaptionsToggle: View {
  @ObservedObject var settings: Settings
  @State private var note: String?

  var body: some View {
    if #available(macOS 14.2, *) {
      Toggle(isOn: Binding(get: { settings.captureAudio }, set: { on in
        guard on else {
          settings.captureAudio = false
          return
        }
        CaptionTranscriber.requestAuthorization { ok in
          DispatchQueue.main.async {
            settings.captureAudio = ok
            note = ok ? nil : "Speech Recognition access is off. Allow Opticon in System Settings › Privacy & Security › Speech Recognition."
          }
          // Capture for a moment now, so macOS asks for audio-recording access while the user is
          // here (rather than later, out of the blue, the first time something plays).
          if ok { AudioCaptions.askForAudioAccess() }
        }
      })) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Caption your Mac's system audio")
          Text("Speech in audio your Mac plays, like videos, is transcribed on this Mac and shown as captions in Playback. Doesn't include any microphones.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      if let note { Text(note).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
    } else {
      Text("Captions need macOS 14.2 or later.").foregroundStyle(.secondary)
    }
  }
}

/// "Caption meeting audio": the microphone, transcribed only while another app is recording from it
/// (a call). Turning it on asks for Microphone and Speech Recognition access.
/// The default microphone (Settings › Audio): the one captioned when there's no calling app's microphone to follow
/// (started from the menu). During a call the calling app's microphone is always followed. The first choice (none
/// chosen) follows the Mac's input (the built-in microphone instead while that's AirPods'), shown by the name of the
/// one it would use now ("MacBook Air Microphone"). One chosen but not connected stays listed (as not connected),
/// and the first is used meanwhile.
struct MicrophonePicker: View {
  @ObservedObject var settings: Settings
  @StateObject private var devices = MicrophoneList()

  var body: some View {
    Picker(selection: Binding(get: { settings.microphone }, set: { uid in
      settings.microphone = uid
      settings.microphoneName = devices.list.first { $0.uid == uid }?.name ?? ""
    })) {
      Text(devices.list.first { $0.uid == devices.automatic }?.name ?? "Mac's Input").tag("")
      // (The one the first choice uses isn't listed again, unless it's the one chosen.)
      ForEach(devices.list.filter { $0.uid != devices.automatic || $0.uid == settings.microphone }, id: \.uid) { Text($0.name).tag($0.uid) }
      if !settings.microphone.isEmpty, !devices.list.contains(where: { $0.uid == settings.microphone }) {
        Text("\(settings.microphoneName.isEmpty ? "Microphone" : settings.microphoneName) (not connected)").tag(settings.microphone)
      }
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text("Default microphone")
        Text("Used when the microphone is turned on from the menu. Calls use the call's microphone.")
          .font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// The connected microphones and the one used when none is chosen, kept up to date as microphones come and go and
/// the Mac's input changes.
@MainActor final class MicrophoneList: ObservableObject {
  @Published private(set) var list: [(uid: String, name: String, isBuiltIn: Bool)] = AudioActivity.microphoneList()
  @Published private(set) var automatic: String? = AudioActivity.automaticMicrophone()
  private var listener: AudioObjectPropertyListenerBlock?
  private static let watched = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice].map {
    AudioObjectPropertyAddress(mSelector: $0, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
  }
  private static let queue = DispatchQueue(label: "opticon.microphone.list", qos: .utility)

  init() {
    let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      let list = AudioActivity.microphoneList(), automatic = AudioActivity.automaticMicrophone()
      DispatchQueue.main.async { self?.list = list; self?.automatic = automatic }
    }
    listener = block
    for var a in Self.watched { AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, Self.queue, block) }
  }

  deinit {
    guard let listener else { return }
    for var a in Self.watched { AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, Self.queue, listener) }
  }
}

struct MeetingCaptionsToggle: View {
  @ObservedObject var settings: Settings
  @State private var note: String?

  var body: some View {
    Toggle(isOn: Binding(get: { settings.captureMeetingAudio }, set: { on in
      guard on else {
        settings.captureMeetingAudio = false
        return
      }
      CaptionTranscriber.requestAuthorization { speech in
        MicrophoneCapture.requestAccess { mic in
          // Echo cancellation listens to what the Mac plays: ask for that access now too.
          if speech && mic { AudioCaptions.askForAudioAccess() }
          DispatchQueue.main.async {
            settings.captureMeetingAudio = speech && mic
            note = !speech ? "Speech Recognition access is off. Allow Opticon in System Settings › Privacy & Security › Speech Recognition."
              : !mic ? "Microphone access is off. Allow Opticon in System Settings › Privacy & Security › Microphone." : nil
          }
        }
      }
    })) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Caption meeting audio")
        Text("Your microphone is transcribed on this Mac only while another app, like a video call, is recording from it. Sound from your speakers is removed from it, so the other side isn't transcribed twice (this uses System Audio Recording).")
          .font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    if let note { Text(note).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
  }
}
