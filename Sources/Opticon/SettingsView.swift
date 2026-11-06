import UniformTypeIdentifiers
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
  case general, privacy, audio, storage, playback, agents, about
  var id: String { rawValue }

  var title: String {
    switch self {
    case .general: return "General"
    case .privacy: return "Privacy"
    case .audio: return "Audio"
    case .storage: return "Storage"
    case .playback: return "Playback"
    case .agents: return "Agents"
    case .about: return "About"
    }
  }

  var symbol: String {
    switch self {
    case .general: return "gearshape"
    case .privacy: return "hand.raised"
    case .audio: return "waveform"
    case .storage: return "internaldrive"
    case .playback: return "play.rectangle"
    case .agents: return "sparkles"
    case .about: return "info.circle"
    }
  }
}

struct SettingsView: View {
  @ObservedObject var settings: Settings
  @ObservedObject var perms: PermissionState
  @ObservedObject var controller: RecordingController
  @ObservedObject var status: IndexStatus
  let runSetup: () -> Void
  var deleteAll: () -> Void = {}
  /// Window height (renders use a taller one to show everything).
  var height: CGFloat = 680
  /// The tab shown (the last one used).
  @AppStorage("settingsTab") var tab: SettingsTab = .general

  @State private var usage: Int64?
  @State private var loginError: String?

  var body: some View {
    VStack(spacing: 0) {
      tabBar
      Divider()
      Form {
        switch tab {
        case .general: general
        case .privacy: privacy
        case .audio: audio
        case .storage: storage
        case .playback: playback
        case .agents: agents
        case .about: about
        }
      }
      .formStyle(.grouped)
    }
    .frame(width: 520, height: height)
    .onDisappear { status.stopPolling() }
    .onAppear {
      status.startPolling()
      perms.startPolling()
      computeUsage()
    }
    .onChange(of: settings.storageFolder) { _, _ in computeUsage() }
    // Deleting finishes after the confirmation alerts close; measure again once it has.
    .onReceive(NotificationCenter.default.publisher(for: .opticonRecordingsDeleted)) { _ in computeUsage() }
  }

  // MARK: Tabs

  @ViewBuilder private var general: some View {
    Section("Recording") {
      HStack {
        Text("Status")
        Spacer()
        Text(controller.state.title).foregroundStyle(.secondary)
      }
      Picker("Capture", selection: $settings.captureInterval) {
        ForEach(Settings.intervalOptions, id: \.self) { Text(Settings.label(forInterval: $0)).tag($0) }
      }
      Picker("Quality", selection: $settings.quality) {
        ForEach(CaptureQuality.allCases) { Text($0.label).tag($0) }
      }
      Toggle(isOn: $settings.recordInput) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Record mouse clicks, movement and scrolling")
          Text("Stored with each frame. Nothing is kept for windows that aren't recorded, and the keyboard is never watched.")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      if !perms.screenRecording {
        HStack {
          Text("Screen Recording access is off").foregroundStyle(.orange)
          Spacer()
          GrantPermissionButton(kind: .screenRecording) { _ in perms.refresh() }
        }
      }
    }
    Section("General") {
      Toggle("Open at login", isOn: Binding(
        get: { perms.launchAtLogin },
        set: { on in
          loginError = LaunchAtLogin.set(on)
          perms.refresh()
        }))
      if let loginError {
        Text(loginError).font(.caption).foregroundStyle(.orange)
      }
      if LaunchAtLogin.needsApproval {
        HStack {
          Text("Approve Opticon in Login Items").foregroundStyle(.orange)
          Spacer()
          Button("Open") { LaunchAtLogin.openLoginItemsSettings() }
        }
      }
      Button("Run Setup Again…", action: runSetup)
    }
  }

  @ViewBuilder private var privacy: some View {
    Section("Never record these apps, websites and folders") {
      ExcludedAppsEditor(apps: $settings.excludedApps, privateContent: $settings.pauseForIncognito,
                         passwordManagers: $settings.excludePasswordManagers,
                           signalDisappearing: $settings.pauseForSignalDisappearing, sites: $settings.excludedSites,
                         folders: $settings.excludedFolders, onAddFolder: perms.requestFinderAccess)
      if !settings.excludedFolders.isEmpty, let access = perms.finderAccess, access != .granted {
        HStack {
          Text("Without Finder access, recording pauses whenever Finder has a window open (folders can't be told apart)")
            .foregroundStyle(.orange)
          Spacer()
          Button(access == .notAsked ? "Allow…" : "Fix…") { perms.requestFinderAccess() }
        }
      }
      if !settings.excludedSites.isEmpty && !perms.accessibility {
        HStack {
          Text("Without Accessibility, recording pauses whenever a browser window is on screen (websites can't be told apart)")
            .foregroundStyle(.orange)
          Spacer()
          GrantPermissionButton(kind: .accessibility) { _ in perms.refresh() }
        }
      }
      if settings.pauseForIncognito && !perms.accessibility {
        HStack {
          Text("Accessibility is needed to check Safari and Chrome").foregroundStyle(.orange)
          Spacer()
          GrantPermissionButton(kind: .accessibility) { _ in perms.refresh() }
        }
      }
      if settings.pauseForIncognito && perms.chromeInstalled && !perms.accessibility {
        HStack {
          Text("Chrome access")
          Spacer()
          if let ok = perms.chromeAccess {
            StatusPill(ok: ok, okText: "Allowed", notOkText: "Not allowed")
            if !ok { Button("Fix…") { Permissions.openAutomationSettings() } }
          } else {
            Text("Chrome not running").foregroundStyle(.secondary)
          }
        }
      }
    }
    Section {
      RedactionToggles(settings: settings)
    } header: {
      HStack(spacing: 6) { Text("Redaction"); BetaBadge() }
    } footer: {
      Text("Matches are blacked out in recordings and left out of search. Uses a bit more CPU.")
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private var audio: some View {
    Section("Captions") {
      if #available(macOS 14.2, *) { CaptionsToggle(settings: settings) }
      MeetingCaptionsToggle(settings: settings)
    }
    if settings.captureAudio || settings.captureMeetingAudio || settings.keepRawAudio {
      Section("Raw audio") {
        Toggle(isOn: $settings.keepRawAudio) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Keep raw audio")
            Text("For testing: also saves the captioned audio, lossless, in the Audio folder of your recordings. Uses about 100 MB per hour for each of system audio and the microphone.")
              .font(.caption).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
  }

  @ViewBuilder private var storage: some View {
    Section("Storage") {
      FolderPicker(folder: $settings.storageFolder)
      Picker("Keep recordings for", selection: $settings.retentionDays) {
        ForEach(Settings.retentionOptions, id: \.self) { Text(Settings.label(forRetention: $0)).tag($0) }
      }
      HStack {
        Text("Space used")
        Spacer()
        Text(usage.map(formatBytes) ?? "Calculating…").foregroundStyle(.secondary)
      }
      HStack {
        Spacer()
        Button("Delete All Recordings…", role: .destructive) {
          deleteAll()
        }
      }
    }
  }

  @ViewBuilder private var playback: some View {
    Section("Search") {
      Toggle("Read text on screen (OCR) so Playback can search it", isOn: $settings.ocrEnabled)
      Toggle("Prefer apps' own text where available (Accessibility)", isOn: $settings.useAccessibilityText)
        .disabled(!settings.ocrEnabled)
      Text("On battery, new frames are read with faster, lighter recognition and re-read at full quality once you're plugged in; catching up on older frames waits for power.")
        .font(.caption).foregroundStyle(.secondary)
      HStack {
        Text("Indexed")
        Spacer()
        Text(status.frames == 0 ? "No frames yet"
             : "\(status.frames - status.pending - status.fast) of \(status.frames) frames")
          .foregroundStyle(.secondary).monospacedDigit()
      }
      if status.fast > 0 && settings.ocrEnabled {
        Text("\(status.fast) frames were read quickly on battery and will be re-read at full quality when plugged in.")
          .font(.caption).foregroundStyle(.secondary)
      }
      if status.pending > 0 && settings.ocrEnabled {
        Text(TextIndexer.onBattery
             ? "Waiting for power to read the remaining frames."
             : "Reading text in the background…")
          .font(.caption).foregroundStyle(.secondary)
      }
      Text("Opticon also saves the app, window title and browser URL for each frame. URLs need Accessibility access.")
        .font(.caption).foregroundStyle(.secondary)
    }
    Section("Playback") {
      Toggle("⌘⇧ + scroll opens Playback", isOn: $settings.playbackGestureEnabled)
      Toggle("Bookmark anything copied from Playback", isOn: $settings.bookmarkCopies)
      HStack {
        Text("Accessibility")
        Spacer()
        StatusPill(ok: perms.accessibility)
        if !perms.accessibility { GrantPermissionButton(kind: .accessibility) { _ in perms.refresh() } }
      }
    }
  }

  @ViewBuilder private var agents: some View {
    Section {
      AgentIntegrationRows(settings: settings)
    } header: {
      Text("Agents")
    } footer: {
      AgentSkillsFooter(storage: settings.storageFolder)
    }
    Section("Suggested questions") {
      SuggestedQuestionsToggle(settings: settings)
    }
  }

  @ViewBuilder private var about: some View {
    Section("Acknowledgements") {
      AcknowledgementsList()
    }
  }

  /// Icons with labels across the top, like the classic macOS preferences windows.
  private var tabBar: some View {
    HStack(spacing: 2) {
      ForEach(SettingsTab.allCases) { t in
        Button { tab = t } label: {
          VStack(spacing: 3) {
            Image(systemName: t.symbol).font(.system(size: 17)).frame(height: 22)
            Text(t.title).font(.system(size: 11))
          }
          .frame(width: 66, height: 50)
          .contentShape(Rectangle())
          .foregroundStyle(tab == t ? Color.accentColor : .secondary)
          .background(RoundedRectangle(cornerRadius: 7).fill(tab == t ? Color.primary.opacity(0.08) : .clear))
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity)
  }

  private func computeUsage() {
    usage = nil
    let folder = settings.storageFolder
    Task.detached {
      let size = RecordingsLibrary.totalSize(of: folder)
      await MainActor.run { usage = size }
    }
  }
}

/// Apps whose windows are never captured. Shown with their icons; add via a file picker.
struct ExcludedAppsEditor: View {
  @Binding var apps: [String]
  /// The built-in "Private" entry: private browsing windows, Photos' private albums, the Trash.
  @Binding var privateContent: Bool
  /// The built-in "Password Managers" entry (on/off), shown as the first row of the list.
  @Binding var passwordManagers: Bool
  /// The built-in "Signal Disappearing Messages" entry (beta).
  @Binding var signalDisappearing: Bool
  /// Website domains (recording pauses while a browser window shows one).
  @Binding var sites: [String]
  /// Folders (recording pauses while Finder shows one of them or a folder inside).
  @Binding var folders: [String]
  /// Called after folders are added (to ask for Finder access).
  var onAddFolder: () -> Void = {}

  static let knownNames = ["com.agilebits.onepassword7": "1Password 7", "com.1password.1password": "1Password"]

  var body: some View {
    if privateContent {
      builtInRow(icon: "eye.slash.fill", title: "Private Windows",
                 detail: Settings.privateContentDescription,
                 help: "Record private windows") { privateContent = false }
    }
    if passwordManagers {
      builtInRow(icon: "key.fill", title: "Password Managers",
                 detail: Settings.passwordManagerDisplayNames.joined(separator: ", "),
                 help: "Record password managers") { passwordManagers = false }
    }
    if signalDisappearing {
      builtInRow(icon: "timer", title: "Signal Disappearing Messages", beta: true,
                 detail: "Pauses while Signal shows a chat with disappearing messages on, or a message sent while they were.",
                 help: "Record Signal's disappearing messages") { signalDisappearing = false }
    }
    ForEach(apps, id: \.self) { id in
      HStack(spacing: 10) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
          Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
          Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
        } else {
          Image(systemName: "app.dashed").frame(width: 20, height: 20)
          Text(Self.knownNames[id] ?? id).foregroundStyle(.secondary)
          Text("not installed").font(.caption).foregroundStyle(.tertiary)
        }
        Spacer()
        Button { apps.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
          .buttonStyle(.borderless)
          .help("Record this app again")
      }
    }
    ForEach(sites, id: \.self) { site in
      HStack(spacing: 10) {
        Image(systemName: "globe").foregroundStyle(.secondary).frame(width: 20, height: 20)
        Text(site)
        Text("and its subdomains").font(.caption).foregroundStyle(.tertiary)
        Spacer()
        Button { sites.removeAll { $0 == site } } label: { Image(systemName: "minus.circle") }
          .buttonStyle(.borderless)
          .help("Record this website again")
      }
    }
    ForEach(folders, id: \.self) { folder in
      HStack(spacing: 10) {
        // A folder that's gone (or on a disk that isn't connected) still shows as a folder.
        Image(nsImage: FileManager.default.fileExists(atPath: folder)
          ? NSWorkspace.shared.icon(forFile: folder) : NSWorkspace.shared.icon(for: .folder))
          .resizable().frame(width: 20, height: 20)
        Text(ExcludedFolders.abbreviated(folder)).lineLimit(1).truncationMode(.middle)
          .help(folder)
        Text("pauses while open in Finder").font(.caption).foregroundStyle(.tertiary).fixedSize()
        Spacer()
        Button { folders.removeAll { $0 == folder } } label: { Image(systemName: "minus.circle") }
          .buttonStyle(.borderless)
          .help("Record this folder again")
      }
    }
    HStack {
      Spacer()
      Menu("Add…") {
        Button("App…") { add() }
        Button("Website…") { addWebsite() }
        Button("Folder…") { addFolder() }
        if !privateContent || !passwordManagers || !signalDisappearing { Divider() }
        if !privateContent {
          Button("Private Windows") { privateContent = true }
        }
        if !passwordManagers {
          Button("Password Managers") { passwordManagers = true }
        }
        if !signalDisappearing {
          Button("Signal Disappearing Messages (Beta)") { signalDisappearing = true }
        }
      }
      .fixedSize()
    }
  }

  private func builtInRow(icon: String, title: String, beta: Bool = false, detail: String, help: String,
                          remove: @escaping () -> Void) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20, height: 20)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(title)
          if beta { BetaBadge() }
        }
        Text(detail)
          .font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      Button(action: remove) { Image(systemName: "minus.circle") }
        .buttonStyle(.borderless)
        .help(help)
    }
  }

  /// Asks for a domain (or a pasted URL) and adds it.
  private func addWebsite() {
    let alert = NSAlert()
    alert.messageText = "Never record a website"
    alert.informativeText = "Type a domain like chase.com, or paste a link. Its subdomains are included."
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    field.placeholderString = "example.com"
    alert.accessoryView = field
    alert.addButton(withTitle: "Add")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    NSApp.activate(ignoringOtherApps: true)
    while alert.runModal() == .alertFirstButtonReturn {
      if let domain = ExcludedSites.normalize(field.stringValue) {
        if !sites.contains(domain) { sites.append(domain) }
        return
      }
      alert.informativeText = "“\(field.stringValue)” doesn't look like a website address. Try something like chase.com."
    }
  }

  /// Picks folders; recording pauses while Finder shows one of them (or a folder inside).
  private func addFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = true
    panel.message = "Recording pauses while one of these folders, or a folder inside it, is open in Finder."
    panel.prompt = "Exclude"
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK else { return }
    for url in panel.urls {
      let path = ExcludedFolders.normalize(url.path)
      if !folders.contains(path) { folders.append(path) }
    }
    onAddFolder()
  }

  private func add() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowsMultipleSelection = true
    panel.prompt = "Exclude"
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK else { return }
    for url in panel.urls {
      if let id = Bundle(url: url)?.bundleIdentifier, !apps.contains(id) { apps.append(id) }
    }
  }
}

extension Notification.Name {
  /// Posted after Delete All Recordings finishes.
  static let opticonRecordingsDeleted = Notification.Name("opticonRecordingsDeleted")
}
