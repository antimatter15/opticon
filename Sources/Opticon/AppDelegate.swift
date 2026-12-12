import AVFoundation
import AppKit
import Combine
import Speech
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, AppActions, NSWindowDelegate {
  private var controller: RecordingController!
  private var statusBar: StatusBarController!
  private var playback: PlaybackController!
  /// An opticon:// link that arrived before launch finished (clicked while Opticon wasn't running): opened
  /// once Playback exists.
  private var pendingLink: OpticonLink?
  private var hotkey = ScrollHotkey()
  /// Pending: recording resumes shortly after Playback closes.
  private var resumeAfterPlayback: DispatchWorkItem?
  private var perms: PermissionState!
  /// System audio → captions (when the setting is on).
  private var audioCaptions: AudioCaptions!
  private let captionWrites = DispatchQueue(label: "opticon.caption-writes", qos: .utility)

  private var onboardingWindow: NSWindow?
  private var settingsWindow: NSWindow?
  private var bookmarksWindow: NSWindow?
  private var bookmarks: BookmarksModel?

  /// Text index for the current storage folder (rebuilt when the folder changes).
  let indexBox = IndexerBox()
  let indexStatus = IndexStatus()
  private var bag = Set<AnyCancellable>()
  /// Other apps' recordings on this Mac, brought in from Settings › Storage › Import.
  private lazy var imports = ImportCenter(database: { [indexBox] in indexBox.indexer?.db },
                                          storage: { Settings.shared.storageFolder })
  /// Frontmost-app changes, logged as they happen while recording.
  private var appSwitches: AppSwitchLog?
  private let settings = Settings.shared

  func applicationWillFinishLaunching(_ notification: Notification) {
    // No "Emoji & Symbols" (⌃⌘Space) or "Start Dictation" added to the Edit menu by AppKit: with the
    // Playback shortcut held, the character palette would pop up over the search field.
    UserDefaults.standard.register(defaults: ["NSDisabledCharacterPaletteMenuItem": true, "NSDisabledDictationMenuItem": true])
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    installMainMenu()
    handleTerminationSignals()

    controller = RecordingController()
    perms = PermissionState(incognito: controller.incognito)
    // Updates in the background; a ready one shows in the menu bar menu.
    UpdateController.shared.start()
    playback = PlaybackController(recorder: controller.recorder)
    audioCaptions = AudioCaptions()
    audioCaptions.isAllowed = { [weak self] in self?.controller.audioAllowed() ?? false }
    // (What's said into the microphone is split into lines at what the pointer circled meanwhile.)
    audioCaptions.pointerPath = { [input = controller.recorder.input] from, to in input.pointerPath(from: from, to: to) }
    audioCaptions.checkPending = { [weak self] in self?.controller.audioCheckPending() ?? false }
    audioCaptions.checkPrivacy = { [weak self] in await self?.controller.checkAudioPrivacy() ?? false }
    audioCaptions.store = { [indexBox, captionWrites] lines in
      let db = indexBox.indexer?.db
      captionWrites.async {
        db?.addCaptions(lines)
        DispatchQueue.main.async { NotificationCenter.default.post(name: .opticonCaptionsAdded, object: nil) }
      }
    }
    audioCaptions.storeSounds = { [indexBox, captionWrites] spans in
      let db = indexBox.indexer?.db
      captionWrites.async { db?.addSounds(spans) }
    }
    audioCaptions.storedCaptions = { [indexBox] from, to in indexBox.indexer?.db.captions(from: from, to: to) }
    audioCaptions.start()
    playback.onVisibilityChange = { [weak self] visible in
      PlaybackOpenFlag.shared.isOpen = visible
      guard let self else { return }
      self.hotkey.capturesPinch = visible
      self.resumeAfterPlayback?.cancel()
      self.resumeAfterPlayback = nil
      if visible {
        self.controller.playbackActive = true
        return
      }
      // Agents' notifications held while Playback was open go out now.
      AgentRunner.shared.playbackClosed()
      // Recording resumes a moment after Playback closes, not at once: the screen is still settling
      // (windows that reacted to Playback coming and going are animating back), and a frame taken
      // then would show them half way.
      let resume = DispatchWorkItem { [weak self] in
        guard let self, !self.playback.isVisible else { return }
        self.controller.playbackActive = false
      }
      self.resumeAfterPlayback = resume
      DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: resume)
    }
    playback.database = { [weak self] in self?.indexBox.indexer?.db }
    // Clicking "Claude Code answered" opens Playback, where the answer is.
    AgentRunner.shared.openPlayback = { [weak self] in self?.playback.show() }
    AgentRunner.shared.openMonitor = { [weak self] task in self?.playback.show(monitor: task) }
    AgentRunner.shared.openReport = { url in ReportWindowController.shared.show(url) }
    ReportWindowController.shared.openMoment = { [weak self] time, region in self?.playback.show(moment: time, region: region) }
    ReportWindowController.shared.openMonitor = { [weak self] task in self?.playback.show(monitor: task) }
    AgentRunner.shared.setUpNotifications()
    AgentRunner.shared.listenForDaemonCommands()
    playback.deleteRange = { [weak self] range, coarse, stop, progress in
      await self?.deleteRecordings(range, coarse: coarse, stop: stop, progress: progress)
    }
    playback.excludeAndDelete = { [weak self] target, coarse, stop, progress in
      await self?.excludeAndDelete(target, coarse: coarse, stop: stop, progress: progress)
    }
    playback.indexPausedReason = { [weak self] in
      guard let self else { return nil }
      if !self.settings.ocrEnabled { return "text reading is off" }
      if self.settings.batteryReading == .full { return nil }
      if ProcessInfo.processInfo.isLowPowerModeEnabled { return "paused in Low Power Mode" }
      if PowerSource.isOnBattery() { return "waiting for power" }
      return nil
    }
    setUpIndexer()
    let switches = AppSwitchLog(database: { [indexBox] in indexBox.indexer?.db })
    appSwitches = switches
    controller.$state.sink { [weak switches] state in switches?.recording = state.isRecording }.store(in: &bag)
    controller.recorder.sink.onSegmentFinished = { [indexBox] in indexBox.indexer?.segmentFinished() }
    controller.recorder.sink.onFrame = { [indexBox] image, url, start, index, time, info in
      indexBox.indexer?.frameCaptured(image, segment: url, segmentStart: start, index: index, time: time,
                                      context: info.context, axText: info.axText, input: info.input, display: info.display,
                                      precomputedOCR: info.ocr)
    }
    settings.$redactSecrets.combineLatest(settings.$redactPII)
      .sink { [weak self] _, _ in
        // @Published sends before the property is set: read the kinds on the next turn.
        DispatchQueue.main.async { if let self { self.setRedaction(self.settings.redactionKinds) } }
      }.store(in: &bag)
    statusBar = StatusBarController(controller: controller, actions: self)

    hotkey.onTrigger = { [weak self] delta in
      guard let self, self.settings.playbackGestureEnabled else { return false }
      // Already up: the swipe drives Playback from here, and never reaches anything else. (Left to
      // find its own way to Playback's window, it would go to the app underneath while that window
      // is still fading in, or to the app on another display when the pointer is there: a sideways
      // swipe in a browser starts going back a page.)
      if self.playback.isVisible, self.playback.scrollsItsOwnContent { return false }
      self.playback.show(initialScroll: delta)
      return true
    }
    // The rest of a swipe after the keys are let go, while Playback is still opening.
    hotkey.onPinch = { [weak self] event in self?.playback.pinch(event) ?? false }
    hotkey.onOtherScroll = { [weak self] delta in
      guard let self, self.playback.isOpening else { return false }
      self.playback.show(initialScroll: delta)
      return true
    }
    settings.$playbackGestureEnabled.sink { [weak self] on in
      on ? self?.hotkey.start() : self?.hotkey.stop()
    }.store(in: &bag)

    // Upgrade the gesture to an event tap as soon as Accessibility is granted.
    perms.$accessibility.removeDuplicates().dropFirst().sink { [weak self] _ in
      guard let self, self.settings.playbackGestureEnabled else { return }
      DispatchQueue.main.async { self.hotkey.start() }
    }.store(in: &bag)
    // Settings/Setup poll permissions only while open; Accessibility is often granted from the
    // tray menu or System Settings with neither open, so watch for it (cheap) until it's there.
    let axWatch = Timer(timeInterval: 3, repeats: true) { [weak self] t in
      MainActor.assumeIsolated {
        guard let self else { return t.invalidate() }
        if AXIsProcessTrusted() {
          if !self.perms.accessibility { self.perms.refresh() }
          t.invalidate()
        }
      }
    }
    RunLoop.main.add(axWatch, forMode: .common)

    // Keep installed agent skills current: new app versions and a moved storage folder change their text.
    settings.$storageFolder.sink { folder in AgentSkill.refreshInstalled(storage: folder) }.store(in: &bag)
    ClaudeDesktopConnector.refreshIfInstalled()  // follow Opticon if it moved
    settings.$storageFolder.dropFirst().sink { [weak self] _ in
      guard let self else { return }
      // (An import under way was into the folder that was: it stops after the video in hand.)
      self.imports.stop()
      self.controller.maintenanceActive = true
      self.audioCaptions.stop(keep: false)
      self.controller.recorder.finishSegmentSync()
      self.controller.recorder.sink.forgetNewestFrame()
      self.playback.close()
      self.bookmarksWindow?.close()
      self.bookmarksWindow = nil
      self.bookmarks = nil
      TranscriptWindowController.shared.close()
      AgentRunner.shared.attach(nil)
      DispatchQueue.main.async {
        self.setUpIndexer()
        self.controller.maintenanceActive = false
        self.audioCaptions.start()
      }
    }.store(in: &bag)
    settings.$ocrEnabled.combineLatest(settings.$batteryReading).sink { [weak self] on, battery in
      self?.indexBox.setPolicy(enabled: on, onBattery: battery)
      if on { self?.indexBox.indexer?.runBackfillSoon() }
    }.store(in: &bag)

    try? FileManager.default.createDirectory(at: settings.storageFolder, withIntermediateDirectories: true)
    scheduleRetention()

    // First run, or the one permission Opticon can't work without is missing: show the wizard.
    if !settings.onboardingComplete || !CGPreflightScreenCaptureAccess() {
      showOnboarding()
    }
    if let link = pendingLink {
      pendingLink = nil
      playback.show(moment: link.time, region: link.region)
    }
  }

  private var signalSources: [DispatchSourceSignal] = []

  /// `kill`/`pkill` and logout send SIGTERM; route it through a normal quit so the segment is finalized.
  private func handleTerminationSignals() {
    // Writing to a subprocess that has already exited (an agent, the microphone helper) is an error to
    // handle, not a reason to die.
    signal(SIGPIPE, SIG_IGN)
    AX.limitWaiting()
    for sig in [SIGTERM, SIGINT] {
      signal(sig, SIG_IGN)
      let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
      src.setEventHandler { NSApp.terminate(nil) }
      src.resume()
      signalSources.append(src)
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    // (An import under way stops after the video in hand; importing again carries on.)
    imports.stop()
    controller.recorder.stop()
    controller.recorder.finishSegmentSync()
    audioCaptions.stopAndFinish()
  }

  /// opticon://playback?t=…&crop=… links (from agents' answers, notes, anywhere): Playback at that moment.
  func application(_ application: NSApplication, open urls: [URL]) {
    guard let link = urls.lazy.compactMap(OpticonLink.parse).first else { return }
    // (A link that launched Opticon can come before applicationDidFinishLaunching has made Playback.)
    guard let playback else { pendingLink = link; return }
    playback.show(moment: link.time, region: link.region)
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    // Launching the app again from Finder opens Settings (or setup, if it isn't finished). Clicking one
    // of its notifications "reopens" it too: that goes where the notification points, not to Settings.
    // (The click can be reported just before or just after this: wait a moment to see.)
    guard !flag else { return true }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
      guard let self, !AgentNotifications.clickedJustNow else { return }
      self.settings.onboardingComplete ? self.showSettings() : self.showOnboarding()
    }
    return true
  }

  // MARK: AppActions

  func showPlayback() { playback.show() }
  func showPlaybackToDelete(oldest: Bool) { playback.showForDeleting(oldest: oldest) }
  func showPlaybackToExclude(_ target: ExclusionTarget) { playback.showForDeleting(target: target) }

  var liveTranscriptAvailable: Bool { audioCaptions?.captionedRecently ?? false }

  var microphoneOn: Bool { audioCaptions?.micByUser ?? false }

  /// Start Microphone / Stop Microphone. Starting asks for the microphone, then speech recognition, if they
  /// haven't been asked (captions may never have been turned on); one that was turned down opens its page in
  /// System Settings instead.
  func setMicrophone(_ on: Bool) {
    guard on else { audioCaptions.setMicByUser(false); return }
    let privacy = { (pane: String) in NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) }
    let speech = { [weak self] in
      if CaptionTranscriber.isAuthorized { self?.audioCaptions.setMicByUser(true); return }
      guard SFSpeechRecognizer.authorizationStatus() == .notDetermined else { privacy("Privacy_SpeechRecognition"); return }
      CaptionTranscriber.requestAuthorization { ok in
        DispatchQueue.main.async { if ok { self?.audioCaptions.setMicByUser(true) } }
      }
    }
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
      speech()
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .audio) { granted in DispatchQueue.main.async { if granted { speech() } } }
    default:
      privacy("Privacy_Microphone")
    }
  }

  /// The transcript window, at what's being said now (it reads in lines as they're said); its thumbnails open
  /// Playback at their moment.
  func showLiveTranscript() {
    TranscriptWindowController.shared.show(around: Date().timeIntervalSince1970, database: indexBox.indexer?.db, live: true) { [weak self] time, region in
      self?.playback.show(moment: time, region: region)
    }
  }

  var recentTranscriptAvailable: Bool { audioCaptions?.captioned(within: 30 * 60) ?? false }

  /// Copy Recent Transcript: the transcript Open Live Transcript shows (what's being said, or the day's last), every
  /// line with the screen at it, as Copy Transcript with Screenshots does in the transcript. It takes a few seconds
  /// (a screenshot read and drawn for each line): the menu shows how far along; a sound when it's on the clipboard.
  private var recentTranscriptCopy: PlaybackModel?
  var copyingRecentTranscript: Double? { recentTranscriptCopy.map { $0.copyingScreenshots ?? 0 } }

  func copyRecentTranscript() {
    guard recentTranscriptCopy == nil, let db = indexBox.indexer?.db else { return }
    let model = PlaybackModel()
    model.database = db
    model.loadStandaloneTranscript(around: Date().timeIntervalSince1970)
    recentTranscriptCopy = model
    Task { @MainActor [weak self] in
      defer { self?.recentTranscriptCopy = nil }
      for _ in 0..<200 where model.transcriptLines.isEmpty { try? await Task.sleep(nanoseconds: 25_000_000) }
      guard !model.transcriptLines.isEmpty else { NSSound.beep(); return }
      model.copyTranscriptWithScreenshots(all: true)
      while model.copyingScreenshots != nil { try? await Task.sleep(nanoseconds: 50_000_000) }
      NSSound(named: "Pop")?.play()
    }
  }

  func showBookmarks() {
    guard let db = indexBox.indexer?.db else {
      let a = NSAlert()
      a.messageText = "Bookmarks aren't available"
      a.informativeText = "Opticon couldn't open its index in \(settings.storageFolder.path). Check that the folder exists and is writable (Settings › Storage)."
      NSApp.activate(ignoringOtherApps: true)
      a.runModal()
      return
    }
    if bookmarksWindow == nil {
      let model = BookmarksModel(db: db, folder: settings.storageFolder)
      model.openInPlayback = { [weak self] b in self?.playback.show(bookmark: b) }
      bookmarks = model
      bookmarksWindow = makeWindow(title: "Bookmarks", view: BookmarksView(model: model), resizable: true)
      bookmarksWindow?.setContentSize(NSSize(width: 900, height: 600))
      bookmarksWindow?.center()
    } else {
      bookmarks?.reload()
    }
    present(bookmarksWindow)
  }

  func showSettings() {
    if settingsWindow == nil {
      settingsWindow = makeWindow(
        title: "Opticon Settings",
        view: SettingsView(settings: settings, perms: perms, controller: controller, status: indexStatus,
                           runSetup: { [weak self] in
                             self?.settingsWindow?.close()
                             self?.showOnboarding()
                           },
                           deleteAll: { [weak self] in self?.confirmDeleteAll() },
                           imports: imports),
        resizable: false)
    }
    present(settingsWindow)
  }

  func showOnboarding() {
    if onboardingWindow == nil {
      var view = OnboardingView(settings: settings, perms: perms) { [weak self] login in
        guard let self else { return }
        LaunchAtLogin.set(login)
        self.settings.userPaused = false
        self.settings.onboardingComplete = true
        self.settings.onboardingStep = 0  // a later "Run Setup Again" starts at the beginning
        self.onboardingWindow?.close()
        // Show Playback where the recordings begin: the welcome card (how to get in and out of
        // Playback), with the history of everything before it to scroll back through.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
          self?.playback.show(atBeginning: true)
        }
      }
      // On the last step, a bubble under the menu bar icon says what it's for.
      view.onStep = { step in step == .finish ? MenuBarCallout.shared.show() : MenuBarCallout.shared.hide() }
      onboardingWindow = makeWindow(title: "Set up Opticon", view: view, resizable: false)
      onboardingWindow?.titlebarAppearsTransparent = true
    }
    present(onboardingWindow)
  }

  // MARK: Windows

  private func makeWindow<V: View>(title: String, view: V, resizable: Bool) -> NSWindow {
    var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
    if resizable { style.insert(.resizable) }
    let w = NSWindow(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
    w.title = title
    w.contentViewController = NSHostingController(rootView: view)
    w.isReleasedWhenClosed = false
    w.delegate = self
    w.center()
    return w
  }

  private func present(_ w: NSWindow?) {
    guard let w else { return }
    // Show in the Dock and app switcher while a window is open.
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    guard let w = notification.object as? NSWindow else { return }
    if w === settingsWindow { settingsWindow = nil }
    if w === bookmarksWindow {
      bookmarksWindow = nil
      bookmarks = nil
    }
    if w === onboardingWindow {
      onboardingWindow = nil
      MenuBarCallout.shared.hide()
    }
    windowsChanged()
  }

  /// A window closed: with none left open, Opticon goes back to being a menu bar app only.
  func windowsChanged() {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      let mine = [self.settingsWindow, self.onboardingWindow, self.bookmarksWindow].contains { $0?.isVisible == true }
      if !mine { self.perms.stopPolling() }
      if !mine && !TranscriptWindowController.shared.isOpen && !ReportWindowController.shared.isOpen { NSApp.setActivationPolicy(.accessory) }
    }
  }

  // MARK: Redaction

  /// With redaction on, each frame is read before it's saved: API keys and tokens and/or personal information are painted out
  /// of the image and scrubbed from its text, URL and title. The indexer reuses that reading.
  private func setRedaction(_ kinds: SecretPatterns.Kinds) {
    TextIndexer.scrubKinds = kinds
    let sink = controller.recorder.sink
    guard !kinds.isEmpty else {
      sink.setPrepare(nil)
      return
    }
    sink.setPrepare { [indexBox] image, context, axText, display in
      let lines = indexBox.indexer?.recognizeNow(image, app: context?.bundleID ?? context?.app, display: display)
        ?? ((try? TileOCREngine().recognize(image, context: nil)) ?? [])
      let rects = Redactor.secretRects(in: image, lines: lines, ax: axText, kinds: kinds)
      var ctx = context
      if var c = ctx {
        c.url = c.url.map { SecretPatterns.scrub($0, kinds: kinds) }
        c.window = c.window.map { SecretPatterns.scrub($0, kinds: kinds) }
        c.document = c.document.map { SecretPatterns.scrub($0, kinds: kinds) }
        c.windows = c.windows.map { .init(app: $0.app, title: $0.title.map { SecretPatterns.scrub($0, kinds: kinds) }) }
        ctx = c
      }
      return SegmentSink.Prepared(
        image: Redactor.paint(image, rects: rects),
        ocr: lines.map { TextDatabase.TextBox(text: SecretPatterns.scrub($0.text, kinds: kinds), rect: $0.rect) },
        context: ctx,
        axText: axText.map { AXTextItem(text: SecretPatterns.scrub($0.text, kinds: kinds), rect: $0.rect, isLabel: $0.isLabel) })
    }
  }

  // MARK: Text index

  private func setUpIndexer() {
    indexBox.indexer?.stop()
    let folder = settings.storageFolder
    guard let idx = TextIndexer(folder: folder) else {
      indexBox.indexer = nil
      indexStatus.indexer = nil
      AgentRunner.shared.attach(nil)
      return
    }
    let sink = controller.recorder.sink
    idx.activeSegmentPaths = { [weak idx] in sink.activeSegmentURLs.compactMap { idx?.relativePath($0) } }
    idx.mode = { [indexBox] in indexBox.mode }
    let playbackOpen = PlaybackOpenFlag.shared
    idx.holdRewrites = { playbackOpen.isOpen }
    indexBox.setPolicy(enabled: settings.ocrEnabled, onBattery: settings.batteryReading)
    indexBox.indexer = idx
    // Monitors keep watching from launch (not only once Playback has been opened).
    AgentRunner.shared.detect()
    AgentRunner.shared.attach(idx.db)
    indexStatus.indexer = idx
    idx.start()
  }

  /// Deletes recordings in `range` from disk and the index. Returns an error message on failure, or says how much
  /// went if `stop` stopped it.
  func deleteRecordings(_ range: ClosedRange<Date>, coarse: Bool = false, stop: StopFlag? = nil,
                        progress: @escaping @MainActor (Double) -> Void = { _ in }) async -> String? {
    let folder = settings.storageFolder
    let indexer = indexBox.indexer
    let db = indexer?.db
    // Capture the library before yielding; a folder change must not redirect this deletion.
    await controller.recorder.finishSegment()
    controller.recorder.sink.forgetNewestFrame()
    // On a plain thread: re-encoding can take a while and would tie up Swift's shared pool.
    let outcome = await onBackgroundThread { () -> (error: String?, until: TimeInterval, whole: [ClosedRange<TimeInterval>]) in
      defer {
        // Screenshots of deleted frames still waiting for OCR, and deleted words in the search index.
        indexer?.discardStaleSpills()
        db?.purgeDeleted()
      }
      do {
        let r = try RecordingEditor.deleteRange(range, folder: folder, db: db, coarse: coarse, stop: stop) { p in
          Task { @MainActor in progress(p) }
        }
        NSLog("Opticon: deleted \(r.framesDeleted) frames (\(r.segmentsDeleted) segments removed, \(r.segmentsTrimmed) trimmed)\(r.stopped ? ", stopped" : "")")
        return (r.stopped ? Self.stoppedMessage(r) : nil, r.doneUntil, r.wholeSpans)
      } catch {
        return (error.localizedDescription, .infinity, [])
      }
    }
    // Agent answers about that time go too (they summarize and show it): as far as it got, if it was stopped.
    let lo = range.lowerBound.timeIntervalSince1970
    let end = min(range.upperBound.timeIntervalSince1970, outcome.until.isFinite ? outcome.until - 0.0005 : .infinity)
    if end >= lo { AgentRunner.shared.purge(from: lo, to: end, db: db) }
    // (Coarse: and over the whole of each recording it deleted.)
    if !outcome.whole.isEmpty { AgentRunner.shared.purge(stretches: outcome.whole, db: db) }
    return outcome.error
  }

  /// Stops recording an app or website from now on, and removes every frame that shows it. `progress`
  /// (0…1) is reported on the main thread as videos are rewritten. Returns an error message on failure.
  func excludeAndDelete(_ target: ExclusionTarget, coarse: Bool = false, stop: StopFlag? = nil, progress: @escaping @MainActor (Double) -> Void) async -> String? {
    // Excluded first: nothing more of it is recorded while the old frames are removed.
    switch target {
    case .app(let id, _):
      if !Settings.isExcluded(id, in: settings.excludedApps) { settings.excludedApps.append(id) }
    case .site(let site):
      if !ExcludedSites.matches(site, sites: settings.excludedSites) { settings.excludedSites.append(site) }
    case .text:
      break  // (words on screen: only deleted, nothing to exclude)
    }
    await controller.recorder.finishSegment()
    controller.recorder.sink.forgetNewestFrame()
    let folder = settings.storageFolder
    let indexer = indexBox.indexer
    let db = indexer?.db
    let outcome = await onBackgroundThread { () -> (error: String?, stretches: [ClosedRange<TimeInterval>]) in
      defer {
        indexer?.discardStaleSpills()
        db?.purgeDeleted()
      }
      guard let db else { return ("The index isn't open", []) }
      do {
        let times = Set(db.frameTimes(showing: target))
        // Words: what a search finds of them said aloud goes too.
        var said: [ClosedRange<TimeInterval>] = []
        if case .text(let raw) = target { said = db.saidSpans(matching: raw) }
        let r = try RecordingEditor.deleteFrames(at: times, said: said, folder: folder, db: db, coarse: coarse, stop: stop) { p in
          Task { @MainActor in progress(p) }
        }
        // And named transcripts with them in their title or summary.
        if case .text(let raw) = target, !r.result.stopped { db.deleteMeetings(matching: raw) }
        NSLog("Opticon: excluded and deleted \(r.result.framesDeleted) frames (\(r.result.segmentsDeleted) segments removed, \(r.result.segmentsTrimmed) trimmed)\(r.result.stopped ? ", stopped" : "")")
        return (r.result.stopped ? Self.stoppedMessage(r.result) : nil, r.stretches + r.result.wholeSpans)
      } catch {
        return (error.localizedDescription, [])
      }
    }
    AgentRunner.shared.purge(stretches: outcome.stretches, db: db)
    return outcome.error
  }

  /// What a delete that was stopped says: how much it had deleted.
  nonisolated static func stoppedMessage(_ r: RecordingEditor.DeleteResult) -> String {
    "Stopped. \(r.framesDeleted.formatted()) \(r.framesDeleted == 1 ? "frame was" : "frames were") deleted; the rest are still there."
  }

  /// Settings › Delete All Recordings. Deliberately hard to do by accident: a warning with what
  /// will be lost, then typing DELETE, then a final button naming exactly what happens.
  func confirmDeleteAll() {
    let folder = settings.storageFolder
    // Adding up the folder reads every file's size: not on the main thread.
    Task {
      let bytes = await onBackgroundThread { RecordingsLibrary.totalSize(of: folder) }
      confirmDeleteAll(folder: folder, size: formatBytes(bytes))
    }
  }

  private func confirmDeleteAll(folder: URL, size: String) {
    guard settings.storageFolder == folder, !controller.maintenanceActive else { return }
    let since = indexBox.indexer?.db.firstFrameTime().map {
      " since " + DateFormatter.localizedString(from: Date(timeIntervalSince1970: $0), dateStyle: .long, timeStyle: .none)
    } ?? ""
    NSApp.activate(ignoringOtherApps: true)

    // 1. Warning with the scope.
    let warn = NSAlert()
    warn.alertStyle = .critical
    warn.messageText = "Delete all recordings?"
    warn.informativeText = "This permanently deletes every recording\(since) (\(size)), along with all searchable text, app history and agent answers. It can't be undone."
    warn.addButton(withTitle: "Cancel")
    warn.addButton(withTitle: "Continue…")
    guard warn.runModal() == .alertSecondButtonReturn else { return }

    // 2. Type DELETE.
    let confirm = NSAlert()
    confirm.alertStyle = .critical
    confirm.messageText = "Type DELETE to confirm"
    confirm.informativeText = "All \(size) of recordings will be erased."
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
    field.placeholderString = "DELETE"
    confirm.accessoryView = field
    confirm.addButton(withTitle: "Cancel")
    let erase = confirm.addButton(withTitle: "Erase All Recordings")
    erase.hasDestructiveAction = true
    confirm.window.initialFirstResponder = field
    guard confirm.runModal() == .alertSecondButtonReturn else { return }
    guard field.stringValue.trimmingCharacters(in: .whitespaces) == "DELETE" else {
      do {
        let a = NSAlert()
        a.messageText = "Nothing was deleted."
        a.informativeText = "The confirmation text didn't match."
        a.runModal()
      }
      return
    }

    // Stop writers before erasing, including libraries that contain only audio or orphan files.
    guard settings.storageFolder == folder, !controller.maintenanceActive else { return }
    imports.stop()
    controller.maintenanceActive = true
    audioCaptions.stop(keep: false)
    playback.close()
    TranscriptWindowController.shared.close()
    let indexer = indexBox.indexer, writes = captionWrites
    let db = indexer?.db
    indexer?.stop()
    AgentRunner.shared.attach(nil)
    Task {
      await controller.recorder.finishSegment()
      controller.recorder.sink.forgetNewestFrame()
      let err = await onBackgroundThread { () -> String? in
        writes.sync {}
        indexer?.waitUntilStopped()
        do { try RecordingEditor.deleteAll(folder: folder, db: db); return nil }
        catch { return error.localizedDescription }
      }
      if settings.storageFolder == folder {
        setUpIndexer()
        controller.maintenanceActive = false
        audioCaptions.start()
      }
      NotificationCenter.default.post(name: .opticonRecordingsDeleted, object: nil)
      let done = NSAlert()
      done.messageText = err == nil ? "All recordings were deleted." : "Some recordings couldn't be deleted."
      if let err { done.informativeText = err }
      done.runModal()
    }
  }

  func deleteRecent(seconds: TimeInterval) {
    let end = Date()
    Task {
      if let err = await deleteRecordings(end.addingTimeInterval(-seconds)...end) {
        NSLog("Opticon: couldn't delete the \(Int(seconds)) s before pausing: \(err)")
      }
    }
  }

  /// Tray "Delete Recordings" items. Confirms first, saying how much goes.
  func confirmDelete(last seconds: TimeInterval?, label: String) {
    let end = Date()
    let start = seconds.map { end.addingTimeInterval(-$0) } ?? Calendar.current.startOfDay(for: end)
    let folder = settings.storageFolder
    let db = indexBox.indexer?.db
    Task {
      let (frames, bytes) = await onBackgroundThread { RecordingEditor.measure(start...end, folder: folder, db: db) }
      let alert = NSAlert()
      alert.messageText = "Delete recordings from \(label)?"
      let what = frames == 0 ? "No frames are recorded then, but this removes"
        : "This removes \(frames.formatted()) \(frames == 1 ? "frame" : "frames")(about \(formatBytes(bytes))):"
      alert.informativeText = "\(what) the video, screen text, app history and agent answers about that time. It can't be undone."
      alert.alertStyle = .warning
      alert.addButton(withTitle: "Delete")
      alert.addButton(withTitle: "Cancel")
      alert.buttons.first?.hasDestructiveAction = true
      NSApp.activate(ignoringOtherApps: true)
      guard alert.runModal() == .alertFirstButtonReturn else { return }
      // (Up to now: what was recorded while the dialog was open goes too.)
      if let err = await deleteRecordings(start...Date()) {
        let a = NSAlert()
        a.messageText = "Couldn't delete everything"
        a.informativeText = err
        a.runModal()
      }
    }
  }

  // MARK: Retention

  private func scheduleRetention() {
    let run = { [weak self] in
      guard let self else { return }
      let folder = self.settings.storageFolder
      let days = self.settings.retentionDays
      let active = self.controller.recorder.sink.activeSegmentURLs
      let indexer = self.indexBox.indexer
      let db = indexer?.db
      DispatchQueue.global(qos: .utility).async {
        let removed = RecordingsLibrary.applyRetention(folder: folder, days: days, active: active)
        RecordingsLibrary.applyRetention(folder: AudioArchive.folder(in: folder), days: days)
        for day in removed { db?.deleteSegments(pathPrefix: day + "/") }
        // Captions, app switches and agent answers older than the oldest day kept.
        if days > 0, let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) {
          let end = Calendar.current.startOfDay(for: cutoff).timeIntervalSince1970
          db?.deleteCaptions(from: 0, to: end)
          db?.deleteAppSwitches(from: 0, to: end)
          DispatchQueue.main.async { MainActor.assumeIsolated { AgentRunner.shared.purge(from: 0, to: end, db: db) } }
        }
        if !removed.isEmpty {
          indexer?.discardStaleSpills()
          db?.purgeDeleted()
        }
      }
    }
    run()
    let t = Timer(timeInterval: 3600, repeats: true) { _ in MainActor.assumeIsolated { run() } }
    RunLoop.main.add(t, forMode: .common)  // (for as long as the app runs)
  }

  /// Gives windows standard Edit shortcuts (copy/paste, close, quit).
  private func installMainMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "Hide Opticon", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    appMenu.addItem(withTitle: "Quit Opticon", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu

    let editItem = NSMenuItem()
    main.addItem(editItem)
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit

    let windowItem = NSMenuItem()
    main.addItem(windowItem)
    let window = NSMenu(title: "Window")
    window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windowItem.submenu = window
    NSApp.mainMenu = main
  }

  @objc private func openSettingsFromMenu() { showSettings() }
}

/// Runs blocking work on a GCD thread and awaits it, keeping it off Swift's small shared pool.
func onBackgroundThread<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
  await withCheckedContinuation { c in
    DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: work()) }
  }
}

/// Thread-safe "is Playback open" for background work that must not rewrite files under it.
final class PlaybackOpenFlag: @unchecked Sendable {
  static let shared = PlaybackOpenFlag()
  private let lock = NSLock()
  private var open = false
  var isOpen: Bool {
    get { lock.withLock { open } }
    set { lock.withLock { open = newValue } }
  }
}
