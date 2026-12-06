import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
  private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let controller: RecordingController
  private let actions: AppActions
  /// Pausing (from recording, not making a pause longer) also deletes this many seconds before it: what was on
  /// screen while the menu was being opened, which is likely what the pause was for.
  static let pauseTakesBack: TimeInterval = 6
  private var bag = Set<AnyCancellable>()
  private var headerItem: NSMenuItem?
  private var countdownTimer: Timer?
  /// Agent questions running or queued (badge on the icon, items in the menu).
  private var agentsActive = 0
  private let menu = NSMenu()

  /// A right click on the icon starts or stops the microphone (Start Microphone), where the menu offers that; any
  /// other click, or a right click while it doesn't (recording paused), opens the menu.
  @objc private func clicked() {
    let right = NSApp.currentEvent?.type == .rightMouseUp
    // (Not when it couldn't start: the menu says why.)
    if right, controller.state != .notSetUp, !controller.isUserPaused, actions.microphoneOn || controller.audioPausedReason() == nil {
      actions.setMicrophone(!actions.microphoneOn)
      return
    }
    // (The menu is the item's only while it's open, so the item's own clicks come here the rest of the time.)
    statusItem.menu = menu
    statusItem.button?.performClick(nil)
  }

  init(controller: RecordingController, actions: AppActions) {
    self.controller = controller
    self.actions = actions
    super.init()
    menu.delegate = self
    // A left click opens the menu; a right click starts or stops the microphone (see clicked).
    statusItem.button?.target = self
    statusItem.button?.action = #selector(clicked)
    statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseUp])
    NotificationCenter.default.publisher(for: .opticonMicrophoneChanged).sink { [weak self] _ in
      DispatchQueue.main.async { if let self { self.updateIcon(self.controller.state) } }
    }.store(in: &bag)
    controller.$state.sink { [weak self] s in self?.updateIcon(s) }.store(in: &bag)
    // Whether the icon can be seen (a full menu bar hides some behind the notch): once it's in the menu bar.
    DispatchQueue.main.async { [weak self] in MenuBarIcon.shared.watch(self?.statusItem.button?.window) }
    // A dot on the icon while agents are answering questions.
    AgentRunner.shared.$activeTasks.sink { [weak self] tasks in
      guard let self else { return }
      self.agentsActive = tasks.count
      self.updateIcon(self.controller.state)
    }.store(in: &bag)
    // The reason can change while the state stays .pausedExcluded (e.g. 1Password, then a website).
    controller.$exclusion.sink { [weak self] _ in
      DispatchQueue.main.async { if let self { self.updateIcon(self.controller.state) } }
    }.store(in: &bag)
    // Recording is on but nothing is being saved (capture failing, the folder unwritable).
    controller.$problem.removeDuplicates().sink { [weak self] _ in
      DispatchQueue.main.async { if let self { self.updateIcon(self.controller.state) } }
    }.store(in: &bag)
  }

  private func updateIcon(_ state: RecordingController.State) {
    let symbol: String
    switch state {
    // (The microphone on from the menu: its own icon, so a right click on the icon shows what it did.)
    case .recording: symbol = controller.problem != nil ? "exclamationmark.circle" : actions.microphoneOn ? "mic.circle" : "record.circle"
    case .pausedByUser, .pausedSystem, .pausedLowPower, .pausedPlayback: symbol = "pause.circle"
    case .pausedIncognito, .pausedFolder, .pausedExcluded: symbol = "eye.slash.circle"
    case .pausedChromePermission, .pausedChromeUnresponsive, .pausedFinderPermission, .pausedFinderUnresponsive,
      .needsScreenPermission, .notSetUp, .pausedDiskFull:
      symbol = "exclamationmark.circle"
    }
    let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
    var image = NSImage(systemSymbolName: symbol, accessibilityDescription: state.title)?
      .withSymbolConfiguration(config)
    if agentsActive > 0, let base = image { image = Self.badged(base) }
    image?.isTemplate = true
    statusItem.button?.image = image
    let agents = agentsActive == 0 ? "" : " · \(agentsActive) agent question\(agentsActive == 1 ? "" : "s") running"
    let mic = actions.microphoneOn ? " · listening to the microphone" : ""
    let rightClick = state != .notSetUp && !controller.isUserPaused
      ? "\nRight-click to \(actions.microphoneOn ? "stop" : "start") the microphone" : ""
    statusItem.button?.toolTip = "Opticon — \(headerTitle(state))\(mic)\(agents)\(rightClick)"
  }

  /// The icon with a dot at its top right (cut out of the icon so it reads at menu bar size).
  static func badged(_ base: NSImage) -> NSImage {
    let size = base.size
    let image = NSImage(size: size, flipped: false) { r in
      base.draw(in: r)
      let d = max(5, r.width * 0.36)
      let dot = NSRect(x: r.maxX - d, y: r.maxY - d, width: d, height: d)
      NSGraphicsContext.current?.compositingOperation = .clear
      NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
      NSGraphicsContext.current?.compositingOperation = .sourceOver
      NSColor.black.setFill()
      NSBezierPath(ovalIn: dot).fill()
      return true
    }
    image.isTemplate = true
    return image
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    let state = controller.state

    let header = NSMenuItem(title: headerTitle(state), action: nil, keyEquivalent: "")
    header.isEnabled = false
    header.image = dot(state == .recording && controller.problem == nil ? .systemRed : .systemGray)
    menu.addItem(header)
    headerItem = header

    // A new version, downloaded in the background: one click to restart into it (otherwise it
    // installs when Opticon quits). Never a window.
    switch UpdateController.shared.state {
    case .ready(let version):
      menu.addItem(item("Restart to Update to \(version)", #selector(installUpdate), icon: "arrow.down.circle.fill"))
    case .downloading(let version):
      let downloading = NSMenuItem(title: "Downloading Opticon \(version)…", action: nil, keyEquivalent: "")
      downloading.isEnabled = false
      downloading.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
      menu.addItem(downloading)
    case .idle:
      break
    }

    // Agent questions running or waiting; click to see them in Playback.
    for task in AgentRunner.shared.activeTasks.prefix(4) {
      let prompt = task.prompt.count > 40 ? String(task.prompt.prefix(39)) + "…" : task.prompt
      let title = task.state == .running
        ? "Asking \(task.agent.name): “\(prompt)” · \(AgentTaskCard.clock(task.elapsed))"
        : "Queued: “\(prompt)”"
      menu.addItem(item(title, #selector(openPlayback), icon: "sparkles"))
    }

    switch state {
    case .notSetUp:
      menu.addItem(item("Finish Setup…", #selector(showOnboarding), icon: "checklist"))
    case .needsScreenPermission:
      menu.addItem(item("Grant Screen Recording Access…", #selector(openScreenRecordingSettings), icon: "lock.open"))
    case .pausedChromePermission:
      if let what = controller.incognito.missingPermission {
        let note = NSMenuItem(title: "Needs \(what)", action: nil, keyEquivalent: "")
        note.isEnabled = false
        menu.addItem(note)
      }
      menu.addItem(item("Grant Accessibility Access…", #selector(grantAccessibility), icon: "lock.open"))
    case .pausedChromeUnresponsive:
      // How it isn't answering (for a report): it's checked for private windows before every frame.
      if let why = controller.incognito.unresponsive?.why {
        let note = NSMenuItem(title: "Checking for private windows: \(why)", action: nil, keyEquivalent: "")
        note.isEnabled = false
        menu.addItem(note)
      }
    case .pausedFinderPermission:
      menu.addItem(item("Grant Finder Access…", #selector(requestFinderAccess), icon: "lock.open"))
    default:
      break
    }

    if state != .notSetUp {
      // Paused: Resume, and the same row to pause longer (its times added on: +30m, +1h).
      let paused = controller.isUserPaused
      if paused { menu.addItem(item("Resume Recording", #selector(resume), key: "p", icon: "play.fill")) }
      do {
        // A row of pause lengths: 30m · 1h · ∞ (· until plugged in, on battery)
        menu.addItem(.sectionHeader(title: paused ? "Pause longer" : "Pause for"))
        let strip = NSMenuItem()
        let view = NSHostingView(rootView: PauseStrip(
          minutes: Settings.pausePresetMinutes,
          onBattery: PowerSource.isOnBattery(),
          extending: paused,
          onSelect: { [weak self, weak menu] minutes in
            menu?.cancelTracking()
            if paused, let minutes { self?.controller.extendPause(minutes: minutes) } else { self?.controller.pause(minutes: minutes) }
            if !paused { self?.actions.deleteRecent(seconds: Self.pauseTakesBack) }
          },
          onCharging: { [weak self, weak menu] in
            menu?.cancelTracking()
            self?.controller.pauseUntilCharging()
            if !paused { self?.actions.deleteRecent(seconds: Self.pauseTakesBack) }
          },
          onSleep: { [weak self, weak menu] in
            menu?.cancelTracking()
            self?.controller.pauseUntilSleep()
            if !paused { self?.actions.deleteRecent(seconds: Self.pauseTakesBack) }
          }))
        view.frame.size = NSSize(width: 220, height: view.fittingSize.height)
        view.autoresizingMask = [.width]  // stretch to the menu's width
        strip.view = view
        menu.addItem(strip)
      }
    }

    menu.addItem(.separator())
    // Something was said or played in the last minute: what's being said, first.
    if actions.liveTranscriptAvailable {
      menu.addItem(item("Open Live Transcript", #selector(openLiveTranscript), icon: "captions.bubble"))
    }
    // The same transcript (going on, or the last one), copied with the screen at each line. Offered for a while after
    // it ends (a call that just finished), and while it's being copied, with how far along.
    if let progress = actions.copyingRecentTranscript {
      let copying = NSMenuItem(title: "Copying Recent Transcript… \(Int(progress * 100))%", action: nil, keyEquivalent: "")
      copying.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
      menu.addItem(copying)
    } else if actions.recentTranscriptAvailable {
      let copy = item("Copy Recent Transcript", #selector(copyRecentTranscript), icon: "doc.on.doc")
      copy.toolTip = "Copy what's being said (or was last), with a screenshot of the screen at each line and the mouse's trail"
      menu.addItem(copy)
    }
    let playback = item("Playback", #selector(openPlayback), key: "r", icon: "clock.arrow.circlepath")
    playback.toolTip = "Or hold ⌘⇧ and swipe sideways on the trackpad"
    menu.addItem(playback)
    menu.addItem(item("Bookmarks…", #selector(openBookmarks), key: "k", icon: "bookmark"))
    // Captions from the microphone even when no other app is recording from it (otherwise only in meetings, with
    // their captions on). Not while recording is paused: it wouldn't listen.
    if state != .notSetUp, !controller.isUserPaused {
      let mic = actions.microphoneOn
      let toggle = item(mic ? "Stop Microphone" : "Start Microphone", #selector(toggleMicrophone), icon: mic ? "mic.slash" : "mic")
      toggle.toolTip = mic ? "Stop listening to the microphone"
        : "Caption what the microphone hears, not only while another app is recording from it"
      // It couldn't listen now (a private window on screen…): greyed out, with why. (Stop stays: it's always possible.)
      if !mic, let why = controller.audioPausedReason() {
        toggle.action = nil
        toggle.toolTip = "Can't listen now: \(why.prefix(1).lowercased() + why.dropFirst())"
        if #available(macOS 14.4, *) { toggle.subtitle = why }
      }
      menu.addItem(toggle)
    }
    menu.addItem(item("Open Recordings Folder", #selector(openFolder), icon: "folder"))
    let deleteItem = NSMenuItem(title: "Delete Recordings", action: nil, keyEquivalent: "")
    deleteItem.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
    let sub = NSMenu()
    for (title, secs) in [("Last 5 Minutes", 300.0), ("Last 15 Minutes", 900.0), ("Last Hour", 3600.0)] {
      let i = NSMenuItem(title: title, action: #selector(deleteRecent(_:)), keyEquivalent: "")
      i.target = self
      i.representedObject = secs
      sub.addItem(i)
    }
    let today = NSMenuItem(title: "Today", action: #selector(deleteRecent(_:)), keyEquivalent: "")
    today.target = self
    sub.addItem(today)
    // The website and app in front: everything recorded of them, and never again.
    let excludable = frontExclusions()
    if !excludable.isEmpty {
      sub.addItem(.separator())
      for (title, target) in excludable {
        let i = NSMenuItem(title: title, action: #selector(openPlaybackToExclude(_:)), keyEquivalent: "")
        i.target = self
        i.representedObject = target
        sub.addItem(i)
      }
    }
    sub.addItem(.separator())
    let custom = NSMenuItem(title: "Choose a Range in Playback…", action: #selector(openPlaybackToDelete), keyEquivalent: "")
    custom.target = self
    sub.addItem(custom)
    deleteItem.submenu = sub
    menu.addItem(deleteItem)
    // The disk is nearly full and recordings are a good part of what's on it: the way to make room.
    if diskIsRunningLow() {
      let old = item("Delete Old Recordings…", #selector(openPlaybackToDeleteOldest), icon: "exclamationmark.triangle")
      old.toolTip = "This disk is almost full"
      menu.addItem(old)
    }

    menu.addItem(.separator())
    menu.addItem(item("Settings…", #selector(openSettings), key: ",", icon: "gearshape"))
    menu.addItem(item("Quit Opticon", #selector(quit), key: "q", icon: "power"))
  }

  /// Whether the disk is nearly full with recordings a good part of it, as last measured. Measuring
  /// adds up every recording's size, so it's done off the main thread (and at most once a minute, only
  /// while the disk is nearly full): the menu opens with the last answer, and the next opening has the new one.
  private var runningLow = false
  private var runningLowMeasured = Date.distantPast
  private var measuringRunningLow = false

  private func diskIsRunningLow() -> Bool {
    let folder = Settings.shared.storageFolder
    guard let free = StorageFit.freeBytes(at: folder), free < 1_000_000_000 else {
      runningLow = false
      runningLowMeasured = .distantPast
      return false
    }
    if !measuringRunningLow, Date().timeIntervalSince(runningLowMeasured) > 60 {
      measuringRunningLow = true
      Task { [weak self] in
        let low = await onBackgroundThread { StorageFit.isRunningLow(folder: folder) }
        self?.runningLow = low
        self?.runningLowMeasured = Date()
        self?.measuringRunningLow = false
      }
    }
    return runningLow
  }

  /// "Exclude chase.com" for the page in the front browser (as last recorded), "Exclude Google Chrome"
  /// for the app in front; neither once it's already excluded, nor for Opticon itself.
  private func frontExclusions() -> [(String, ExclusionTarget)] {
    guard let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier,
      front.processIdentifier != ProcessInfo.processInfo.processIdentifier
    else { return [] }
    let settings = Settings.shared
    var out: [(String, ExclusionTarget)] = []
    if let context = controller.recorder.recentFrontContext, context.bundleID == id,
      let url = context.url, let site = ExcludedSites.normalize(url),
      !ExcludedSites.matches(url, sites: settings.excludedSites)
    {
      out.append(("Exclude \(site)", .site(site)))
    }
    if !Settings.isExcluded(id, name: front.localizedName, in: settings.excludedApps) {
      let name = front.localizedName ?? id
      out.append(("Exclude \(name)", .app(bundleID: id, name: name)))
    }
    return out
  }

  /// Every item gets an icon so titles share one text column (macOS adds some icons on its own).
  private func item(_ title: String, _ action: Selector, key: String = "", icon: String) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
    i.target = self
    i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
    return i
  }

  private func dot(_ color: NSColor) -> NSImage {
    NSImage(size: NSSize(width: 8, height: 8), flipped: false) { r in
      color.setFill()
      NSBezierPath(ovalIn: r).fill()
      return true
    }
  }

  @objc private func resume() { controller.resume() }
  @objc private func deleteRecent(_ sender: NSMenuItem) {
    let secs = sender.representedObject as? TimeInterval
    actions.confirmDelete(last: secs, label: secs == nil ? "today" : "the " + sender.title.lowercased())
  }

  /// Header text, with a live countdown during a timed pause.
  private func headerTitle(_ state: RecordingController.State) -> String {
    if state == .recording, let problem = controller.problem { return "Not recording — \(problem)" }
    if state == .pausedExcluded, let reason = controller.exclusion { return reason.title }
    if state == .pausedIncognito, let b = controller.incognito.privateBrowser {
      return "Paused — Private window on screen in \(b)"
    }
    if state == .pausedChromeUnresponsive, let b = controller.incognito.unresponsive?.browser {
      return "Paused — \(b) isn't responding"
    }
    if state == .pausedByUser, Settings.shared.pauseUntilCharging { return "Paused — until plugged in" }
    if state == .pausedByUser, Settings.shared.pauseUntilSleep { return "Paused — until sleep" }
    guard state == .pausedByUser, let until = Settings.shared.pauseUntil else { return state.title }
    let left = max(0, Int(ceil(until.timeIntervalSinceNow)))
    let time = left >= 3600
      ? String(format: "%d:%02d:%02d", left / 3600, left / 60 % 60, left % 60)
      : String(format: "%d:%02d", left / 60, left % 60)
    return "Paused — resumes in \(time)"
  }

  func menuWillOpen(_ menu: NSMenu) {
    let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.headerItem?.title = self.headerTitle(self.controller.state)
      }
    }
    RunLoop.main.add(t, forMode: .common)
    countdownTimer = t
  }

  func menuDidClose(_ menu: NSMenu) {
    countdownTimer?.invalidate()
    countdownTimer = nil
    statusItem.menu = nil
  }
  @objc private func openPlayback() { actions.showPlayback() }
  @objc private func openPlaybackToDelete() { actions.showPlaybackToDelete(oldest: false) }
  @objc private func openPlaybackToExclude(_ sender: NSMenuItem) {
    guard let target = sender.representedObject as? ExclusionTarget else { return }
    actions.showPlaybackToExclude(target)
  }
  @objc private func openPlaybackToDeleteOldest() { actions.showPlaybackToDelete(oldest: true) }
  @objc private func openBookmarks() { actions.showBookmarks() }
  @objc private func openLiveTranscript() { actions.showLiveTranscript() }
  @objc private func copyRecentTranscript() { actions.copyRecentTranscript() }
  @objc private func toggleMicrophone() { actions.setMicrophone(!actions.microphoneOn) }
  @objc private func openSettings() { actions.showSettings() }
  @objc private func showOnboarding() { actions.showOnboarding() }
  @objc private func openFolder() {
    let folder = Settings.shared.storageFolder
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    NSWorkspace.shared.open(folder)
  }
  @objc private func openScreenRecordingSettings() { guidedRequest(.screenRecording) }
  @objc private func grantAccessibility() { guidedRequest(.accessibility) }

  /// The guided System Settings flow, with the card flying out of the menu bar icon.
  private func guidedRequest(_ kind: PermissionKind) {
    let rect = statusItem.button?.window?.frame ?? .zero
    Task { @MainActor in
      let result = await AskForPermission.request(kind, sourceRectInScreen: rect)
      if case .unavailable = result {
        kind == .screenRecording ? Permissions.openScreenRecordingSettings() : Permissions.openAccessibilitySettings()
      }
    }
  }

  @objc private func requestFinderAccess() {
    Task.detached {
      let status = FinderQuery.permission(askUser: true)
      if PermissionState.finderAccess(status) == .denied {
        await MainActor.run { Permissions.openAutomationSettings() }
      }
    }
  }
  @objc private func quit() { NSApp.terminate(nil) }
  @objc private func installUpdate() { UpdateController.shared.installAndRelaunch() }
}

/// Row of equal-width pause buttons: [30m] [1h] [∞] and, on battery, [plug] (until plugged in) or,
/// on power, [moon] (until the Mac sleeps). While paused: [+30m] [+1h] (longer by that) and the others as they are.
struct PauseStrip: View {
  let minutes: [Int]
  var onBattery = false
  /// Already paused: the times are added on ("+30m"), the rest as they are.
  var extending = false
  let onSelect: (Int?) -> Void
  var onCharging: () -> Void = {}
  var onSleep: () -> Void = {}

  var body: some View {
    HStack(spacing: 6) {
      ForEach(minutes, id: \.self) { m in
        Segment(label: (extending ? "+" : "") + (m >= 60 && m % 60 == 0 ? "\(m / 60)h" : "\(m)m"),
                help: extending ? "Pause \(m) minutes longer" : "Pause for \(m) minutes") { onSelect(m) }
      }
      Segment(label: "∞", help: "Pause until you resume") { onSelect(nil) }
      if onBattery {
        Segment(label: "", icon: "powerplug", help: "Pause until your Mac is plugged in") { onCharging() }
      } else {
        Segment(label: "", icon: "moon", help: "Pause until your Mac sleeps (closing the lid, for example)") { onSleep() }
      }
    }
    .padding(.horizontal, 12)
    .padding(.top, 2)
    .padding(.bottom, 6)
    .frame(maxWidth: .infinity)
  }

  private struct Segment: View {
    let label: String
    var icon: String?
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
      Button(action: action) {
        Group {
          if let icon { Image(systemName: icon) } else { Text(label) }
        }
          .font(.system(size: 13, weight: .medium).monospacedDigit())
          .lineLimit(1)
          .frame(maxWidth: .infinity, minHeight: 26)
          .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(hover ? Color.accentColor : Color.primary.opacity(0.08)))
          .foregroundStyle(hover ? Color.white : Color.primary)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { hover = $0 }
      .help(help)
    }
  }
}

/// Window-opening entry points shared by the menu, hotkey and onboarding.
@MainActor
protocol AppActions: AnyObject {
  func showPlayback()
  /// Playback with the range-delete card open; `oldest`: set to delete the oldest recordings.
  func showPlaybackToDelete(oldest: Bool)
  /// Playback with the delete card open on this app or website, to delete everything of it and exclude it.
  func showPlaybackToExclude(_ target: ExclusionTarget)
  func showBookmarks()
  /// Something was being captioned in the last minute (the Mac playing audio, or the microphone in a meeting).
  var liveTranscriptAvailable: Bool { get }
  /// The transcript window, at what's being said now.
  func showLiveTranscript()
  /// Something was captioned in the last half hour: there's a recent transcript to copy.
  var recentTranscriptAvailable: Bool { get }
  /// Copies the recent transcript (what Open Live Transcript shows) with its screenshots.
  func copyRecentTranscript()
  /// While it's being copied: how far along (0...1).
  var copyingRecentTranscript: Double? { get }
  /// The microphone was started from the menu.
  var microphoneOn: Bool { get }
  func setMicrophone(_ on: Bool)
  func showSettings()
  func showOnboarding()
  /// nil = since midnight.
  func confirmDelete(last seconds: TimeInterval?, label: String)
  /// Deletes what was recorded in the last `seconds`, without asking (a pause just begun: what was on screen as
  /// the menu was reached for).
  func deleteRecent(seconds: TimeInterval)
}

enum Permissions {
  static func openScreenRecordingSettings() {
    open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
  }
  static func openAccessibilitySettings() {
    open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
  }
  static func openAutomationSettings() {
    open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
  }
  private static func open(_ s: String) {
    if let url = URL(string: s) { NSWorkspace.shared.open(url) }
  }
}
