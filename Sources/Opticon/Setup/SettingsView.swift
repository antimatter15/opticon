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
  var measureStorage: @Sendable (URL) -> (Int64, [StorageDay]) = {
    (RecordingsLibrary.totalSize(of: $0), StorageDay.measure(folder: $0))
  }
  /// Other apps' recordings on this Mac, to bring in (Storage › Import). Nil: no such section.
  var imports: ImportCenter?
  /// The tab shown (the last one used).
  @AppStorage("settingsTab") var tab: SettingsTab = .general

  @State private var usage: Int64?
  @State private var usageTask: Task<Void, Never>?
  /// Space used per day over the last month (Storage).
  @State private var storageDays: [StorageDay] = []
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
    .onDisappear { status.stopPolling(); usageTask?.cancel() }
    .onAppear {
      status.startPolling()
      perms.startPolling()
      computeUsage()
    }
    .onChange(of: tab) { _, selected in
      if selected == .storage, usage == nil { computeUsage() }
    }
    .onChange(of: settings.storageFolder) { _, _ in computeUsage(fresh: true) }
    // Deleting finishes after the confirmation alerts close; measure again once it has.
    .onReceive(NotificationCenter.default.publisher(for: .opticonRecordingsDeleted)) { _ in computeUsage() }
    .onReceive(NotificationCenter.default.publisher(for: .opticonRecordingsImported)) { _ in computeUsage() }
  }

  // MARK: Tabs

  @ViewBuilder private var general: some View {
    // The tray menu shows whether it's recording; here only what needs doing about it.
    if !perms.screenRecording {
      Section("Recording") {
        HStack {
          Text("Screen Recording access is off").foregroundStyle(.orange)
          Spacer()
          GrantPermissionButton(kind: .screenRecording) { _ in perms.refresh() }
        }
      }
    }
    Section("Battery") {
      BatteryOptimizationSlider(settings: settings)
      VStack(alignment: .leading, spacing: 2) {
        Toggle("Pause recording in Low Power Mode", isOn: $settings.pauseInLowPowerMode)
        Text("Nothing is recorded (screen, microphone or sound) while Low Power Mode is on; recording resumes when it's off.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                         passwordManagers: $settings.excludePasswordManagers, sites: $settings.excludedSites,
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
    Section {
      if #available(macOS 14.2, *) { CaptionsToggle(settings: settings) }
      MeetingCaptionsToggle(settings: settings)
    } header: {
      Text("Captions")
    } footer: {
      // One line either way, so turning Keep raw audio on or off (below) changes the words, not the layout.
      Text(settings.keepRawAudio ? "The audio is kept too: Keep raw audio is on." : "The audio itself isn't kept, only the transcript.")
        .font(.caption).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    Section("Speech recognition") {
      CaptionEnginesView()
    }
    if settings.captureAudio || settings.captureMeetingAudio || settings.keepRawAudio {
      Section("Raw audio") {
        Toggle(isOn: $settings.keepRawAudio) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Keep raw audio")
            Text("For testing: also saves the captioned audio, compressed (AAC, 16 kHz), in the Audio folder of your recordings. Uses about 15 MB per hour for each of system audio and the microphone.")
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
      Picker("Capture", selection: $settings.captureInterval) {
        ForEach(Settings.intervalOptions, id: \.self) { Text(Settings.label(forInterval: $0)).tag($0) }
      }
      Picker("Quality", selection: $settings.quality) {
        ForEach(CaptureQuality.allCases) { Text($0.label).tag($0) }
      }
      Picker("Keep recordings for", selection: $settings.retentionDays) {
        ForEach(Settings.retentionOptions, id: \.self) { Text(Settings.label(forRetention: $0)).tag($0) }
      }
      Text(String(format: "Roughly %.1f GB per day (8 hours of use) at this capture rate and quality.",
                  estimatedGBPerDay(interval: settings.captureInterval, quality: settings.quality)))
        .font(.caption).foregroundStyle(.secondary)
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
    // (Always there, the same size: until it's measured, an empty month, so nothing below it moves.)
    Section("Last \(StorageDay.days) days") {
      StorageHistoryView(days: storageDays.isEmpty ? StorageDay.empty() : storageDays, retentionDays: settings.retentionDays,
                         loading: storageDays.isEmpty)
    }
    if let imports { ImportSection(center: imports, settings: settings) }
  }

  @ViewBuilder private var playback: some View {
    Section("Playback") {
      Toggle("⌘⇧ + trackpad swipe opens Playback", isOn: $settings.playbackGestureEnabled)
      Toggle("Bookmark anything copied from Playback", isOn: $settings.bookmarkCopies)
      HStack {
        Text("Accessibility")
        Spacer()
        StatusPill(ok: perms.accessibility)
        if !perms.accessibility { GrantPermissionButton(kind: .accessibility) { _ in perms.refresh() } }
      }
      Text("Opticon also saves the app, window title and browser URL for each frame. URLs need Accessibility access.")
        .font(.caption).foregroundStyle(.secondary)
    }
    Section("Search") {
      Toggle("Read text on screen (OCR) so Playback can search it", isOn: $settings.ocrEnabled)
      Toggle("Prefer apps' own text where available (Accessibility)", isOn: $settings.useAccessibilityText)
        .disabled(!settings.ocrEnabled)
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
      if status.pending > 0 && settings.ocrEnabled && !(PowerSource.isOnBattery() && settings.batteryReading != .full) {
        Text("Reading text in the background…").font(.caption).foregroundStyle(.secondary)
      }
    }
    Section("Suggested questions") {
      SuggestedQuestionsToggle(settings: settings)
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
    Section {
      Picker("Sandbox", selection: $settings.agentSandbox) {
        ForEach(Settings.AgentSandbox.allCases) { Text($0.title).tag($0) }
      }
    } header: {
      Text("Permissions")
    } footer: {
      // (As tall for each choice, so picking one doesn't move the page.)
      Text(sandboxNote).font(.caption).foregroundStyle(settings.agentSandbox == .none ? Color.orange : Color.secondary)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  /// What the chosen sandbox level means for questions asked from Playback and for monitors' checks.
  private var sandboxNote: String {
    switch settings.agentSandbox {
    case .full:
      return "Agents can read your recordings. Their commands run in a system sandbox, with writes limited to their task folder and temporary files, and no internet access (Grok Build's sandbox can't block the network on a Mac: only its web tools are off; OpenCode's own file tools are off, its commands in Opticon's sandbox; Antigravity's sandbox also includes the recordings folder so it can read them, with MCP and web tools denied). The agent service still receives the information needed to answer."
    case .ask:
      return "Agents can reach anything (your files, commands, the internet, your MCP servers), but they ask you first, in Playback, before anything out of the ordinary: Claude in auto mode passes on what its safety check won't allow by itself; Codex asks to go beyond its sandbox; Antigravity asks over ACP for anything beyond read-only queries and its task folder. Grok Build, Muse and OpenCode can't ask: their own safety checks decide, and refuse what they won't allow (OpenCode's commands stay in Opticon's sandbox, with the internet). Daemons' checks run in the full sandbox."
    case .none:
      return "Agents and daemons' checks run with no limits: they can change or delete any of your files, run any command, use the internet and your MCP servers, without asking. Only for agents and prompts you trust completely."
    }
  }

  @ViewBuilder private var about: some View {
    AboutSection(updates: .shared, info: VersionInfo())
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

  /// Measures the storage folder again. What was measured before stays shown until the new numbers
  /// are in (an import or a deletion only changes them), unless `fresh` (another folder).
  private func computeUsage(fresh: Bool = false) {
    usageTask?.cancel()
    if fresh {
      usage = nil
      storageDays = []
    }
    guard tab == .storage else { return }
    let folder = settings.storageFolder
    let measure = measureStorage
    usageTask = Task {
      let result = await Task.detached(priority: .utility) { measure(folder) }.value
      guard !Task.isCancelled else { return }
      usage = result.0
      storageDays = result.1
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
        if !privateContent || !passwordManagers { Divider() }
        if !privateContent {
          Button("Private Windows") { privateContent = true }
        }
        if !passwordManagers {
          Button("Password Managers") { passwordManagers = true }
        }
      }
      .fixedSize()
    }
  }

  private func builtInRow(icon: String, title: String, detail: String, help: String,
                          remove: @escaping () -> Void) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20, height: 20)
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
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
  /// The microphone was started or stopped from the menu (Start Microphone, or a right click on the icon).
  static let opticonMicrophoneChanged = Notification.Name("opticonMicrophoneChanged")
  /// Posted (on the main thread) after newly transcribed caption lines are stored: open transcripts read them in.
  static let opticonCaptionsAdded = Notification.Name("opticonCaptionsAdded")
}
