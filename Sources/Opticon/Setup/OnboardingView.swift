import AppKit
import SwiftUI

enum SetupStep: Int, CaseIterable, Identifiable {
  case welcome, screen, storage, privacy, audio, playback, agents, finish
  var id: Int { rawValue }

  var title: String {
    switch self {
    case .welcome: return "Welcome"
    case .screen: return "Permissions"
    case .storage: return "Storage"
    case .privacy: return "Privacy"
    case .audio: return "Captions"
    case .playback: return "Playback"
    case .agents: return "Agents"
    case .finish: return "Finish"
    }
  }

  var symbol: String {
    switch self {
    case .welcome: return "hand.wave"
    case .screen: return "rectangle.dashed.badge.record"
    case .storage: return "externaldrive"
    case .privacy: return "eye.slash"
    case .audio: return "captions.bubble"
    case .playback: return "clock.arrow.circlepath"
    case .agents: return "terminal"
    case .finish: return "checkmark.circle"
    }
  }
}

struct OnboardingView: View {
  @ObservedObject var settings: Settings
  @ObservedObject var perms: PermissionState
  let finish: (_ launchAtLogin: Bool) -> Void
  /// The step shown (nil once setup's window is gone): the last one points out the menu bar icon.
  var onStep: (SetupStep?) -> Void = { _ in }
  @ObservedObject private var menuBarIcon = MenuBarIcon.shared

  @State var step: SetupStep = .welcome
  /// Resume at the step saved in settings (off for previews/renders that pick a step).
  var restoresProgress = true
  @State private var launchAtLogin = true
  @State private var requestedScreen = false
  /// A screenshot was actually taken (after the grant, macOS can still ask once more on the first one).
  @State private var captureVerified = false
  @State private var verifyingCapture = false
  @State private var captureError: String?
  /// Opened straight from the disk image: Get Started moves Opticon to Applications first (see AppMover).
  private let fromDiskImage = AppMover.runningFromDiskImage
  @State private var moveError: String?

  var body: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      VStack(alignment: .leading, spacing: 0) {
        ScrollView {
          content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(36)
        }
        Divider()
        footer.padding(.horizontal, 24).padding(.vertical, 14)
      }
    }
    .frame(width: 760, height: 520)
    .onAppear {
      perms.startPolling()
      if restoresProgress, let saved = SetupStep(rawValue: settings.onboardingStep) { step = saved }
    }
    .onChange(of: step) { _, s in
      if restoresProgress { settings.onboardingStep = s.rawValue }
      onStep(s)
    }
    .onAppear { onStep(step) }
    .onDisappear { onStep(nil) }
  }

  // MARK: Sidebar

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        AppMark(size: 26)
        Text("Opticon").font(.title3.weight(.semibold))
      }
      .padding(.bottom, 20)

      ForEach(SetupStep.allCases) { s in
        HStack(spacing: 10) {
          ZStack {
            Circle()
              .fill(s.rawValue < step.rawValue ? Color.accentColor : (s == step ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06)))
              .frame(width: 22, height: 22)
            if s.rawValue < step.rawValue {
              Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            } else {
              Text("\(s.rawValue + 1)").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(s == step ? Color.accentColor : .secondary)
            }
          }
          Text(s.title)
            .font(.system(size: 13, weight: s == step ? .semibold : .regular))
            .foregroundStyle(s == step ? .primary : .secondary)
        }
        .padding(.vertical, 6)
      }
      Spacer()
    }
    .padding(24)
    .frame(width: 210, alignment: .leading)
    .background(Color.primary.opacity(0.03))
  }

  // MARK: Footer

  private var footer: some View {
    HStack {
      if step != .welcome {
        Button("Back") { go(-1) }
      }
      Spacer()
      if let hint = blockingHint {
        Text(hint).font(.caption).foregroundStyle(.secondary)
      }
      if step == .finish {
        Button("Start Recording") { finish(launchAtLogin) }
          .keyboardShortcut(.defaultAction)
          .controlSize(.large)
      } else {
        Button(step == .welcome ? "Get Started" : nextLabel) {
          if step == .welcome && fromDiskImage && moveError == nil { moveToApplications() }
          else if step == .screen && !captureVerified { verifyCapture() } else { go(1) }
        }
          .keyboardShortcut(.defaultAction)
          .controlSize(.large)
          .disabled(!canContinue || verifyingCapture)
      }
    }
  }

  /// Copies Opticon to Applications and opens it from there, at the next step. If it can't be (the password
  /// asked for is cancelled), says why, and Get Started then goes on from where it is.
  private func moveToApplications() {
    settings.onboardingStep = SetupStep.screen.rawValue  // where the copy carries on
    do {
      try AppMover.moveToApplicationsAndRelaunch()
    } catch {
      settings.onboardingStep = step.rawValue
      moveError = error.localizedDescription
    }
  }

  private var nextLabel: String {
    switch step {
    case .screen where perms.screenRecording && !perms.accessibility: return "Continue without Accessibility"
    default: return "Continue"
    }
  }

  private var canContinue: Bool {
    step == .screen ? perms.screenRecording : true
  }

  private var blockingHint: String? {
    guard step == .screen else { return nil }
    if !perms.screenRecording { return "Screen Recording access is required" }
    if verifyingCapture { return "Checking that Opticon can take a screenshot…" }
    return nil
  }

  /// Continue on Permissions: takes a test screenshot first, so macOS's last screen prompt ("…requesting
  /// to bypass the system private window picker…") comes up now rather than once recording starts.
  private func verifyCapture() {
    verifyingCapture = true
    captureError = nil
    Task {
      do {
        try await ScreenRecorder.testCapture()
        captureVerified = true
        verifyingCapture = false
        go(1)
      } catch {
        verifyingCapture = false
        captureError = error.localizedDescription
        perms.refresh()
      }
    }
  }

  private func go(_ d: Int) {
    if let s = SetupStep(rawValue: step.rawValue + d) {
      withAnimation(.easeInOut(duration: 0.15)) { step = s }
    }
  }

  // MARK: Steps

  @ViewBuilder private var content: some View {
    switch step {
    case .welcome: welcome
    case .screen: screen
    case .storage: storage
    case .privacy: privacy
    case .playback: playback
    case .agents: agents
    case .audio: audio
    case .finish: finishStep
    }
  }

  private var welcome: some View {
    VStack(alignment: .leading, spacing: 22) {
      AppMark(size: 64)
      VStack(alignment: .leading, spacing: 8) {
        Text("A memory for your screen").font(.system(size: 28, weight: .bold))
        Text("Opticon sits in your menu bar and captures your screen every few seconds.")
          .font(.title3).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: 14) {
        feature("lock.shield", "Stays on your Mac", "Recordings are plain video files. Nothing is uploaded.")
        feature("eye.slash", "Pauses for private windows", "Recording pauses automatically while private windows are open.")
        feature("clock.arrow.circlepath", "Play back anything", "Hold ⌘⇧ and swipe sideways on the trackpad to go back in time.")
        feature("magnifyingglass", "Search what you've seen", "Search for any text ever on your screen.")
      }
      if let moveError {
        Label(moveError + " Drag Opticon from its disk image to Applications, then open it from there.",
              systemImage: "exclamationmark.triangle")
          .font(.callout).foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
      } else if fromDiskImage {
        // Run from the disk image it would be gone once that's ejected, and couldn't open at login.
        Label("Opticon is running from its disk image. Get Started moves it to your Applications folder and opens it from there.",
              systemImage: "arrow.down.app")
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  /// Both permissions in one place: Screen Recording (required) and Accessibility (recommended),
  /// each with the guided System Settings flow.
  private var screen: some View {
    stepLayout(
      title: "Permissions",
      subtitle: "Click Grant: System Settings opens at the right place with a card beside it. Drag Opticon's icon from the card into the list."
    ) {
      card {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Screen Recording").font(.headline)
            Text("Required. Lets Opticon capture your screen. Password managers and private browsing are never recorded, and recordings stay on this Mac and are never uploaded.")
              .font(.caption).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer()
          StatusPill(ok: perms.screenRecording)
        }
        if !perms.screenRecording {
          HStack {
            GrantPermissionButton(kind: .screenRecording, title: "Grant Screen Recording", prominent: true) { _ in
              requestedScreen = true
              perms.refresh()
            }
            if requestedScreen {
              Button("Quit & Reopen") { relaunch() }
                .help("macOS sometimes only applies this permission after the app restarts")
            }
          }
          if requestedScreen {
            Text("Added Opticon but it still says “Not granted”? macOS sometimes needs the app restarted: use Quit & Reopen.")
              .font(.callout).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        } else if let captureError {
          Text("Opticon couldn't take a test screenshot (\(captureError)). If macOS asked whether Opticon may access your screen, click Allow, then Continue again. Otherwise use Quit & Reopen.")
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          Button("Quit & Reopen") { relaunch() }
        }
      }
      card {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 6) {
            Text("Accessibility").font(.headline)
            Text("Recommended. Used to detect private windows, capture browser URLs and improve OCR quality.")
              .font(.caption).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer()
          StatusPill(ok: perms.accessibility)
        }
        if !perms.accessibility {
          GrantPermissionButton(kind: .accessibility, title: "Grant Accessibility", prominent: true) { _ in perms.refresh() }
        }
      }
    }
  }

  private var storage: some View {
    stepLayout(
      title: "Where should recordings go?",
      subtitle: "Each day gets its own folder of HEVC .mp4 files you can open in QuickTime."
    ) {
      card {
        FolderPicker(folder: $settings.storageFolder)
        Picker("Capture", selection: $settings.captureInterval) {
          ForEach(Settings.intervalOptions, id: \.self) { Text(Settings.label(forInterval: $0)).tag($0) }
        }
        Picker("Quality", selection: $settings.quality) {
          ForEach(CaptureQuality.allCases) { Text($0.label).tag($0) }
        }
        Picker("Keep recordings for", selection: $settings.retentionDays) {
          ForEach(Settings.retentionOptions, id: \.self) { Text(Settings.label(forRetention: $0)).tag($0) }
        }
        Text(String(format: "Roughly %.1f GB per day (8 hours of use) at these settings.",
                    estimatedGBPerDay(interval: settings.captureInterval, quality: settings.quality)))
          .font(.caption).foregroundStyle(.secondary)
        // Whether this disk has room for that, for as long as recordings are kept.
        if let free = StorageFit.freeBytes(at: settings.storageFolder) {
          let fit = StorageFit.note(freeBytes: free,
                                    gbPerDay: estimatedGBPerDay(interval: settings.captureInterval, quality: settings.quality),
                                    retentionDays: settings.retentionDays)
          Label(fit.text, systemImage: fit.enough ? "checkmark.circle" : "exclamationmark.triangle")
            .font(.caption).foregroundStyle(fit.enough ? Color.secondary : Color.orange)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      card {
        BatteryOptimizationSlider(settings: settings)
      }
    }
  }

  private var privacy: some View {
    stepLayout(
      title: "Privacy",
      subtitle: "Things Opticon leaves out of your recordings. You can change these later in Settings."
    ) {
      card {
        Text("Never record these apps, websites and folders").font(.system(size: 13, weight: .medium))
        ExcludedAppsEditor(apps: $settings.excludedApps, privateContent: $settings.pauseForIncognito,
                           passwordManagers: $settings.excludePasswordManagers, sites: $settings.excludedSites,
                           folders: $settings.excludedFolders, onAddFolder: perms.requestFinderAccess)
        if settings.pauseForIncognito && !perms.accessibility {
          Text("Without Accessibility, Opticon stays paused whenever Safari is open, to be safe.")
            .font(.caption).foregroundStyle(.orange)
        }
        if !settings.excludedSites.isEmpty && !perms.accessibility {
          Text("Without Accessibility, recording pauses whenever a browser window is on screen, since websites can't be told apart.")
            .font(.caption).foregroundStyle(.orange)
        }
        if !settings.excludedFolders.isEmpty, let access = perms.finderAccess, access != .granted {
          HStack {
            Text("Without Finder access, recording pauses whenever Finder has a window open, since folders can't be told apart.")
              .font(.caption).foregroundStyle(.orange)
            Spacer()
            Button(access == .notAsked ? "Allow…" : "Fix…") { perms.requestFinderAccess() }.controlSize(.small)
          }
        }
      }
      card {
        HStack(spacing: 6) {
          Text("Redact").font(.system(size: 13, weight: .medium))
          BetaBadge()
        }
        Text("Black out matches in recordings and leave them out of search. Uses a bit more CPU.")
          .font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        RedactionToggles(settings: settings)
      }
    }
  }

  private var playback: some View {
    stepLayout(
      title: "Playback with ⌘⇧ + swipe",
      subtitle: "Hold Command and Shift, then swipe sideways with two fingers on the trackpad, anywhere, to open a full-screen playback of your screen. Keep swiping to go further back, type to search, drag to copy or bookmark. Esc closes it. A mouse's scroll wheel works too."
    ) {
      card {
        HStack(spacing: 14) {
          KeyCap("⌘"); KeyCap("⇧")
          Text("+").foregroundStyle(.secondary)
          FingertipSwipeIcon()
          Image(systemName: "arrow.left.and.right").foregroundStyle(.secondary)
          Spacer()
        }
      }
      card {
        Toggle("Enable the ⌘⇧-swipe gesture", isOn: $settings.playbackGestureEnabled)
        if !perms.accessibility {
          Text("Works without Accessibility, but the app under your cursor will scroll along with it.")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private var audio: some View {
    stepLayout(
      title: "Captions",
      subtitle: "Opticon can also keep a transcript of what was said (in videos your Mac plays, and in your meetings), so you can search it, not just what was on screen. You can skip this and turn it on later in Settings › Recording."
    ) {
      card {
        CaptionsToggle(settings: settings)
        Divider().padding(.vertical, 2)
        MeetingCaptionsToggle(settings: settings)
      }
      card {
        bullet("lock.shield", "Transcribed on this Mac with Apple's speech recognition; nothing is sent anywhere, and the audio itself isn't kept.")
        bullet("waveform", "System audio is only captured while something is playing, and the microphone only while another app is recording from it. Both pause for private windows and excluded apps, like the video.")
      }
    }
  }

  private func bullet(_ symbol: String, _ text: String) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: symbol).foregroundStyle(.secondary).font(.system(size: 15)).frame(width: 18, height: 18)
      Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
  }

  private var agents: some View {
    stepLayout(
      title: "Use with agents",
      subtitle: "Install a skill that teaches Claude Code or ChatGPT + Codex how to search and analyze your recordings (the folder layout, the SQLite index and how to pull frames), and a connector that lets Claude Desktop do the same. Everything stays on this Mac; agents read the files directly."
    ) {
      card {
        AgentIntegrationRows(settings: settings)
      }
      AgentSkillsFooter(storage: settings.storageFolder)
        .padding(.horizontal, 4)
    }
  }

  private var finishStep: some View {
    stepLayout(
      title: "You're all set",
      subtitle: "Opticon lives in your menu bar. The icon shows a record symbol while capturing and a pause symbol when paused."
    ) {
      if menuBarIcon.hidden {
        card {
          Label("Your menu bar is full, so Opticon's icon is hidden behind the camera", systemImage: "exclamationmark.triangle")
            .font(.headline)
          Text("Hold ⌘ and drag other icons out of the menu bar, or turn some off in System Settings › Menu Bar, to make room for it. It's how you pause recording and start captioning your microphone.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      card {
        Toggle("Open Opticon automatically when I log in", isOn: $launchAtLogin)
      }
      card {
        legend("record.circle", "Recording")
        legend("pause.circle", "Paused by you or while the screen is locked")
        legend("eye.slash.circle", "Paused because a private browsing window is open")
        legend("exclamationmark.circle", "Needs attention — click it for details")
      }
    }
  }

  // MARK: Helpers

  private func stepLayout<C: View>(title: String, subtitle: String, @ViewBuilder _ c: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 6) {
        Text(title).font(.system(size: 24, weight: .bold))
        Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      c()
    }
  }

  private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 12) { c() }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
      .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
  }

  private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(Color.accentColor).frame(width: 26)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func legend(_ symbol: String, _ text: String) -> some View {
    HStack(spacing: 10) {
      Image(systemName: symbol).font(.system(size: 16)).frame(width: 22)
      Text(text)
    }
  }
}

func relaunch() {
  let path = Bundle.main.bundlePath
  let task = Process()
  task.executableURL = URL(fileURLWithPath: "/bin/sh")
  task.arguments = ["-c", "sleep 1; open \"\(path)\""]
  try? task.run()
  NSApp.terminate(nil)
}

struct KeyCap: View {
  let label: String
  init(_ label: String) { self.label = label }
  var body: some View {
    Text(label)
      .font(.system(size: 18, weight: .medium))
      .frame(width: 38, height: 34)
      .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
      .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.15)))
  }
}

/// The app's mark: an aperture-like ring with a record dot.
struct AppMark: View {
  let size: CGFloat
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: size * 0.24)
        .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.17, blue: 0.24), Color(red: 0.06, green: 0.06, blue: 0.10)],
                             startPoint: .top, endPoint: .bottom))
      Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: size * 0.07)
        .frame(width: size * 0.62, height: size * 0.62)
      Circle().fill(Color(red: 1, green: 0.27, blue: 0.27))
        .frame(width: size * 0.26, height: size * 0.26)
    }
    .frame(width: size, height: size)
  }
}

/// SF Symbols' "rectangle.and.hand.point.up.left" with the middle finger extended too: an SVG
/// (Resources/two-finger-trackpad.svg, made by scripts/make-two-finger-icon.swift), drawn as a vector
/// template image so it takes the text color.
struct FingertipSwipeIcon: View {
  var size: CGFloat = 34  // the icon's height

  static let image: NSImage = {
    let image = NSImage(data: Data(TwoFingerTrackpadSVG.svg.utf8)) ?? NSImage()
    image.isTemplate = true
    return image
  }()
  /// The trackpad's vertical middle (it spans 0…628.9 of 873): what lines up with neighbors centered
  /// next to it, rather than the middle of the whole icon (the hand hangs below the pad).
  static let trackpadCenter: CGFloat = 314.45 / 873

  var body: some View {
    Image(nsImage: Self.image)
      .renderingMode(.template)
      .resizable()
      .aspectRatio(contentMode: .fit)
      .frame(height: size)
      .alignmentGuide(VerticalAlignment.center) { $0.height * Self.trackpadCenter }
      .accessibilityLabel("Two fingers on the trackpad")
  }
}
