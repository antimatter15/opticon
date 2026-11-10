import AppKit
import SwiftUI

/// Polls permission state once a second while a setup/settings window is open.
@MainActor
final class PermissionState: ObservableObject {
  @Published var screenRecording = CGPreflightScreenCaptureAccess()
  @Published var accessibility = ScrollHotkey.hasAccessibility
  @Published var chromeInstalled = IncognitoMonitor.isChromeInstalled
  @Published var chromeRunning = false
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
    set(\.chromeRunning, incognito?.isChromeRunning ?? false)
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
      Text(abbreviated(folder.path))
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
    panel.directoryURL = folder.deletingLastPathComponent()
    NSApp.activate(ignoringOtherApps: true)
    if panel.runModal() == .OK, let url = panel.url { folder = url }
  }

  private func abbreviated(_ p: String) -> String {
    (p as NSString).abbreviatingWithTildeInPath
  }
}

/// Rough disk use per day for the selected interval and quality: the HEVC video plus the search index.
/// Measured on a MacBook (Standard, every 2 s, Nov 2026): 11–22 KB per 1668×1080 frame, ~14 KB on
/// average, i.e. ~8 KB per megapixel; the index added ~20% on top. Rounded up for busier screens
/// (video, lots of scrolling). Recording usually runs 12+ hours a day, not 8.
func estimatedGBPerDay(interval: TimeInterval, quality: CaptureQuality, hours: Double = 12,
                       screenPixels: CGSize? = nil) -> Double {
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
struct RedactionToggles: View {
  @ObservedObject var settings: Settings

  var body: some View {
    toggle("API keys and tokens", "Keys like sk-…, AKIA…, ghp_…, passwords in config files, and other long random-looking tokens.",
           $settings.redactSecrets)
    toggle("Personal information", "Email addresses, phone numbers, street addresses, card and bank account numbers, "
             + "Social Security and other ID numbers, passport and license numbers, dates of birth and IP addresses.",
           $settings.redactPII)
  }

  private func toggle(_ title: String, _ caption: String, _ isOn: Binding<Bool>) -> some View {
    Toggle(isOn: isOn) {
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
          Text("Speech in audio your Mac plays, like videos, is transcribed on this Mac and shown as captions in Playback. Doesn't include any microphones. " + (settings.keepRawAudio ? "The audio is kept (Keep raw audio is on)." : "The audio isn't kept."))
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
        HStack(spacing: 6) { Text("Caption meeting audio"); BetaBadge() }
        Text("Your microphone is transcribed on this Mac only while another app, like a video call, is recording from it. Sound from your speakers is removed from it, so the other side isn't transcribed twice (this uses System Audio Recording). " + (settings.keepRawAudio ? "The audio is kept (Keep raw audio is on)." : "The audio isn't kept."))
          .font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    if let note { Text(note).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
  }
}
