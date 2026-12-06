import AppKit
import CoreGraphics
import Foundation
import os
@preconcurrency import ScreenCaptureKit

/// Something excluded is on screen, so recording pauses (no frame is taken) until it's gone.
enum ExclusionReason: Equatable {
  case app             // an app on the never-record list
  case passwordManager
  case website         // a browser window showing an excluded site
  case privatePhotos   // Photos showing its Hidden or Recently Deleted album
  case trash           // a Finder window showing the Trash
  case overview        // Mission Control or App Exposé, with any of the above (or a private window) among its thumbnails

  var title: String {
    switch self {
    case .app: return "Paused — Excluded app on screen"
    case .passwordManager: return "Paused — Password manager on screen"
    case .website: return "Paused — Excluded website on screen"
    case .privatePhotos: return "Paused — Private Photos album on screen"
    case .trash: return "Paused — Trash open in Finder"
    case .overview: return "Paused — Mission Control showing a private window"
    }
  }
}

/// The display a frame was captured from, as stored with it.
struct DisplayInfo: Sendable, Hashable {
  /// Persistent across reboots and reconnects (unlike the CGDirectDisplayID).
  var uuid: String
  var cgID: CGDirectDisplayID
  var name: String?

  init(uuid: String, cgID: CGDirectDisplayID, name: String?) {
    self.uuid = uuid
    self.cgID = cgID
    self.name = name
  }

  @MainActor init?(_ id: CGDirectDisplayID) {
    guard let ref = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
      let str = CFUUIDCreateString(nil, ref) as String?
    else { return nil }
    uuid = str
    cgID = id
    name = NSScreen.screens.first {
      ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == id
    }?.localizedName
  }
}

/// Takes a screenshot of the display being worked on (`DisplayChoice`) every `captureInterval` seconds
/// and appends it to that display's current HEVC segment.
@MainActor
final class ScreenRecorder {
  /// Called right before each capture and again before the frame is written (then with the window list read for the
  /// other checks made at that moment, to judge from the same one). Returning false drops the frame (used for the
  /// incognito check).
  var gate: (_ windows: [ScreenWindows.Window]?) -> Bool = { _ in true }
  var onError: (String?) -> Void = { _ in }
  /// Called on every tick that gets to check: what excluded thing is on screen (no frame was taken),
  /// or nil (recording). The timer keeps running while something is, so recording resumes on its own.
  var onExclusion: (ExclusionReason?) -> Void = { _ in }
  /// Windows showing an excluded folder (they pause recording while visible; covered, they're left out).
  var excludedWindows: () -> Set<CGWindowID> = { [] }

  private(set) var isRunning = false
  private var timer: Timer?
  private var captureInFlight = false
  /// When the capture in flight began, and which one it is: one that never returns (the capture
  /// service stuck after a display change or wake) is given up on, so recording doesn't stop for good.
  private var captureStartedAt = Date.distantPast
  private var captureGeneration = 0
  private(set) var captureIsStuck = false
  private static let captureTimeout: TimeInterval = 20

  private var cachedContent: SCShareableContent?
  private var contentFetchedAt: Date = .distantPast
  private let ownPID = ProcessInfo.processInfo.processIdentifier
  private let contextReader = ContextReader()
  /// The app (and page) in front at the last capture, and when: what the tray offers to exclude.
  private let latestFront = OSAllocatedUnfairLock<(context: AppContext, at: Date)?>(initialState: nil)

  /// The app in front at the last capture, from the last half minute (nil otherwise).
  var recentFrontContext: AppContext? {
    latestFront.withLock { $0 }.flatMap { Date().timeIntervalSince($0.at) < 30 ? $0.context : nil }
  }
  private let photosGuard = PhotosGuard()
  /// Keeps the menu bar's capture indicator lit between frames.
  private let indicator = IndicatorHelper()
  private let websiteGuard = WebsiteGuard()

  let sink = SegmentSink()
  /// Mouse movement, clicks and scrolling between frames (stored with each frame).
  let input = InputRecorder()
  /// Input up to this time has been handed to a frame (or dropped).
  private var inputTakenUpTo: TimeInterval = 0

  private let settings = Settings.shared

  init() {
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.contentFetchedAt = .distantPast }
    }
  }

  func start() {
    guard !isRunning else { return }
    isRunning = true
    input.start()  // mouse clicks, movement and scrolling, stored with each frame
    inputTakenUpTo = Date().timeIntervalSince1970
    scheduleTimer()
    tick()
  }

  func stop() {
    guard isRunning else { return }
    isRunning = false
    captureGeneration += 1
    captureInFlight = false
    input.stop()
    indicator.stop()
    timer?.invalidate()
    timer = nil
    finishSegment()
  }

  /// Re-arm the timer after the interval setting changes.
  func intervalChanged() {
    guard isRunning else { return }
    scheduleTimer()
  }

  /// Closes the in-progress segment so it is fully readable. Returns once it's on disk.
  func finishSegment() async { await sink.finishAsync() }

  private func finishSegment() { sink.finish() }

  /// Blocks until the current segment is written. Used at app termination.
  func finishSegmentSync() { sink.finishSync() }

  private func scheduleTimer() {
    timer?.invalidate()
    let t = Timer(timeInterval: settings.captureInterval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    t.tolerance = min(0.2, settings.captureInterval * 0.1)
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  private func tick() {
    guard isRunning else { return }
    if captureInFlight {
      guard Date().timeIntervalSince(captureStartedAt) > Self.captureTimeout else { return }
      // Abandon it (whatever it returns later is dropped) and try again with a fresh window list.
      NSLog("Opticon: a capture didn't return in \(Int(Self.captureTimeout)) s; trying again")
      captureGeneration += 1
      captureInFlight = false
      captureIsStuck = true
      contentFetchedAt = .distantPast
      onError("screen capture isn't responding")
    }
    guard CGPreflightScreenCaptureAccess() else {
      onError("Screen Recording permission is missing")
      return
    }
    guard gate(nil) else {
      // Paused (private window, locked screen…): what the mouse does now belongs to no frame.
      indicator.stop()
      input.discard()
      inputTakenUpTo = Date().timeIntervalSince1970
      return
    }
    captureInFlight = true
    captureStartedAt = Date()
    let generation = captureGeneration
    Task { [weak self] in
      await self?.capture(generation)
      guard let self, self.captureGeneration == generation else { return }
      self.captureInFlight = false
    }
  }

  private func capture(_ generation: Int) async {
    let capturedAt = Date()
    do {
      var content = try await shareableContent()
      let excludedIDs = settings.excludedApps, passwordManagers = settings.excludePasswordManagers
      // Part of the "Private" exclusion: Photos showing Hidden / Recently Deleted, and Finder's Trash.
      let privateOn = settings.pauseForIncognito
      let hidePhotos = privateOn ? await photosGuard.shouldHidePhotos() : false
      func mustHide(_ bundleID: String?, _ name: String?) -> Bool {
        Settings.isExcluded(bundleID, name: name, in: excludedIDs, passwordManagers: passwordManagers)
          || (hidePhotos && bundleID == PhotosSensitiveDetector.bundleID)
      }
      // The app list is cached; an app to hide that has a window on screen but isn't in it
      // (launched or relaunched since) would be captured, so fetch a fresh list.
      let listed = Set(content.applications.map(\.processID))
      if Self.onScreenPIDs().contains(where: { pid in
        !listed.contains(pid) && NSRunningApplication(processIdentifier: pid).map { mustHide($0.bundleIdentifier, $0.localizedName) } == true
      }) {
        contentFetchedAt = .distantPast
        content = try await shareableContent()
      }
      // Opticon itself is only in the list while it has a window on screen (its menu bar item doesn't
      // count), so a list fetched before one of its windows opened (Playback, Settings) doesn't have it,
      // and that window would be captured. Fetch again; if it still isn't there, skip this frame.
      if Self.ownWindowOnScreen, !content.applications.contains(where: { $0.processID == ownPID }) {
        contentFetchedAt = .distantPast
        content = try await shareableContent()
        guard content.applications.contains(where: { $0.processID == ownPID }) || !Self.ownWindowOnScreen else {
          contentFetchedAt = .distantPast
          return
        }
      }
      // A display connected since the list was fetched isn't in it yet: fetch again rather than
      // capture some other display for the minute the list is kept.
      if let id = DisplayChoice.current(ownPID: ownPID), !content.displays.contains(where: { $0.displayID == id }) {
        contentFetchedAt = .distantPast
        content = try await shareableContent()
      }
      guard let display = displayToCapture(in: content) else {
        contentFetchedAt = .distantPast
        return
      }
      // Opticon itself is never captured. Excluded apps (e.g. 1Password) pause recording while part of
      // one of their windows is visible (below); they're always left out of the image too, so covered
      // ones don't show through a translucent window, nor do menu bar icons and small popups.
      let hidden = content.applications.filter {
        $0.processID == ownPID || mustHide($0.bundleIdentifier, $0.applicationName)
      }
      var filter = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])
      let hiddenPIDs = Set(hidden.map(\.processID))

      // Excluded websites, the Trash and excluded folders: the same, per window.
      let sites = settings.excludedSites
      guard let siteWindows = await websiteGuard.blockedWindows(sites: sites) else { return }  // couldn't check: skip frame
      guard isRunning, generation == captureGeneration else { return }
      // (One read of the windows on screen for the checks below: they judge the same moment.)
      let windows = ScreenWindows.list()
      let trashWindows = privateOn ? TrashGuard.windows(in: windows) : []
      let blockedWindows = siteWindows.union(trashWindows).union(excludedWindows())

      // Anything excluded that's visible (not entirely covered by other windows, on any display) pauses
      // recording: no frame until it's gone.
      let visible = ScreenWindows.uncovered(windows) {
        ($0.pid != ownPID && hiddenPIDs.contains($0.pid)) || siteWindows.contains($0.id) || trashWindows.contains($0.id)
      }
      // Mission Control and App Exposé draw every window small, covered or not, and their thumbnails aren't the windows
      // left out of the frame: while one is showing, no frame if anything left out has a window (minimized too, which
      // App Exposé shows).
      let overview = ScreenWindows.overviewShowing(windows)
        && (!blockedWindows.isEmpty
          || ScreenWindows.list(onScreenOnly: false).contains { $0.pid != ownPID && hiddenPIDs.contains($0.pid) && ScreenWindows.isReal($0) })
      let reason: ExclusionReason?
      if overview {
        reason = .overview
      } else if let w = visible.first(where: { hiddenPIDs.contains($0.pid) }) {
        let app = NSRunningApplication(processIdentifier: w.pid)
        if hidePhotos && app?.bundleIdentifier == PhotosSensitiveDetector.bundleID {
          reason = .privatePhotos
        } else if Settings.isExcluded(app?.bundleIdentifier, name: app?.localizedName, in: excludedIDs) {
          reason = .app
        } else {
          reason = .passwordManager
        }
      } else if visible.contains(where: { siteWindows.contains($0.id) }) {
        reason = .website
      } else if !visible.isEmpty {
        reason = .trash
      } else {
        reason = nil
      }
      onExclusion(reason)
      if reason != nil {
        indicator.stop()
        input.discard()
        inputTakenUpTo = Date().timeIntervalSince1970
        return
      }

      // Covered excluded windows are left out of the image too (a translucent window in front would
      // show them).
      if !blockedWindows.isEmpty {
        // A window list is needed for per-window exclusion; use a fresh one so it's complete.
        let fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let windows = fresh.windows.filter {
          blockedWindows.contains($0.windowID) || hiddenPIDs.contains($0.owningApplication?.processID ?? -1)
        }
        // Without the display in the fresh list the windows can't be left out: skip this frame.
        guard let freshDisplay = fresh.displays.first(where: { $0.displayID == display.displayID }) else { return }
        filter = SCContentFilter(display: freshDisplay, excludingWindows: windows)
      }

      let size = outputSize(for: display)
      guard size.width > 0, size.height > 0 else { return }
      let config = SCStreamConfiguration()
      config.width = size.width
      config.height = size.height
      config.scalesToFit = true
      config.showsCursor = true

      // Read app/window/URL while the screenshot is taken.
      let reader = contextReader
      // Bounded: AX and Apple Events can hang if an app is stuck; capture goes on without context.
      // The frontmost app's text via Accessibility is read at the same moment, to correct OCR.
      let textDisplay: CGRect? = settings.useAccessibilityText ? CGDisplayBounds(display.displayID) : nil
      async let snap = reader.snapshot(timeout: 1, excluding: settings.excludedApps,
                                       passwordManagers: settings.excludePasswordManagers,
                                       textDisplay: textDisplay,
                                       skipText: Set((hidePhotos ? [PhotosSensitiveDetector.bundleID] : [])
                                         + (blockedWindows.isEmpty ? [] : [TrashGuard.finderBundleID])),
                                       hiddenWindows: blockedWindows)
      let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
      var snapshot = await snap
      // The front browser is on an excluded site: if its window wasn't left out (the page changed
      // during capture), drop the frame; either way, don't keep its URL, title or text.
      if ExcludedSites.matches(snapshot?.context.url, sites: sites) {
        guard let front = snapshot?.frontWindowID, siteWindows.contains(front) else { return }
        snapshot?.context.url = nil
        snapshot?.context.window = nil
        snapshot?.context.document = nil
        snapshot?.context.windowFrame = nil
        snapshot?.text = []
      }
      // (Before it's relabelled with what this display shows: the focused app, wherever it is.)
      if let front = snapshot?.context { latestFront.withLock { $0 = (front, Date()) } }
      // The front window's bounds, in the frame's coordinates (normalized, top-left origin) like text
      // positions; a window on another display ends up outside 0–1.
      let bounds = CGDisplayBounds(display.displayID)
      // (nil for a display that reports no size)
      func inFrame(_ r: CGRect) -> CGRect? {
        bounds.width > 0 && bounds.height > 0 ? AXTextReader.normalize(r, in: bounds) : nil
      }
      if let r = snapshot?.context.windowFrame { snapshot?.context.windowFrame = inFrame(r) }
      // The focused window is on another display (the pointer is being used on this one): the frame
      // shows something else, so it's labelled with what's in front here instead. No URL or document:
      // those were the focused window's.
      if let r = snapshot?.context.windowFrame, !CGRect(x: 0, y: 0, width: 1, height: 1).contains(CGPoint(x: r.midX, y: r.midY)) {
        let shown = DisplayChoice.frontWindow(on: bounds, excluding: hiddenPIDs.union([ownPID]))
        let app = shown.flatMap { NSRunningApplication(processIdentifier: $0.pid) }
        snapshot?.context.app = app?.localizedName
        snapshot?.context.bundleID = app?.bundleIdentifier
        snapshot?.context.window = shown.map(\.title).flatMap { $0.isEmpty ? nil : $0 }
        snapshot?.context.url = nil
        snapshot?.context.document = nil
        snapshot?.context.windowFrame = shown.flatMap { inFrame($0.frame) }
      }
      let context = snapshot?.context

      // State may have changed while we were capturing (paused, incognito window opened, Mission Control opened over
      // something left out).
      // (One read of the windows on screen for these checks and the mouse's, as before the screenshot.)
      let after = ScreenWindows.list()
      let leftOut = !blockedWindows.isEmpty || !hiddenPIDs.subtracting([ownPID]).isEmpty
      guard isRunning, generation == captureGeneration, gate(after), !(leftOut && ScreenWindows.overviewShowing(after)) else {
        input.discard()
        return
      }
      captureIsStuck = false
      let inputJSON = takeInput(upTo: capturedAt.timeIntervalSince1970, display: display.displayID,
                                frameSize: CGSize(width: size.width, height: size.height),
                                hiddenPIDs: hiddenPIDs, hiddenWindows: blockedWindows, windows: after)
      let folder = settings.storageFolder
      sink.append(image, capturedAt: capturedAt, folder: folder, context: context, axText: snapshot?.text ?? [],
                  input: inputJSON, display: DisplayInfo(display.displayID))
      indicator.keep(interval: settings.captureInterval)
      onError(nil)
    } catch {
      guard generation == captureGeneration else { return }
      NSLog("Opticon: capture failed: \(error.localizedDescription)")
      contentFetchedAt = .distantPast
      onError("the screen can't be captured (\(error.localizedDescription))")
    }
  }

  /// The mouse input since the last frame, as stored with this one. Events over windows that are
  /// left out of the image (excluded apps, password managers, excluded sites, the Trash, Opticon)
  /// are dropped, so nothing is recorded about what happens in them.
  private func takeInput(upTo time: TimeInterval, display: CGDirectDisplayID, frameSize: CGSize,
                         hiddenPIDs: Set<pid_t>, hiddenWindows: Set<CGWindowID>, windows: [ScreenWindows.Window]) -> String? {
    guard input.isRunning else { return nil }
    let since = max(inputTakenUpTo, time - settings.captureInterval * 2 - 1)
    inputTakenUpTo = time
    // Only what happened on the captured display: the rest (the pointer was on another display for
    // part of the interval) has no place in this frame.
    let bounds = CGDisplayBounds(display)
    let events = Self.keptInput(input.take(upTo: time, since: since), hiddenPIDs: hiddenPIDs, hiddenWindows: hiddenWindows,
                                windows: windows).filter { bounds.contains(CGPoint(x: $0.x, y: $0.y)) }
    return InputRecorder.json(InputRecorder.simplify(events), frameTime: time, display: bounds,
                              frameSize: frameSize)
  }

  /// What the mouse did that's kept with a frame: not over a window left out of it (an excluded app's, a private one…),
  /// nor where one of those is now in front of the window it was over. Each event knows the window it was over when
  /// it happened; a left-out window only behind that one (1Password's, under the browser) doesn't take it away: all
  /// that was in its rectangle, covered or not, was dropped, the trail cut off at its edge. (Over a window that's
  /// gone since: dropped wherever a left-out window is.) `windows`: front to back, as `ScreenWindows.list()`.
  static func keptInput(_ events: [InputEvent], hiddenPIDs: Set<pid_t>, hiddenWindows: Set<CGWindowID>,
                        windows: [ScreenWindows.Window]) -> [InputEvent] {
    let hidden = windows.enumerated().filter { hiddenPIDs.contains($0.element.pid) || hiddenWindows.contains($0.element.id) }
    guard !hidden.isEmpty || !hiddenPIDs.isEmpty || !hiddenWindows.isEmpty else { return events }
    var order: [CGWindowID: Int] = [:]
    for (i, w) in windows.enumerated() where order[w.id] == nil { order[w.id] = i }
    return events.filter { e in
      if let pid = e.ownerPID, hiddenPIDs.contains(pid) { return false }
      if let id = e.windowID, hiddenWindows.contains(id) { return false }
      let point = CGPoint(x: e.x, y: e.y)
      let over = e.windowID.flatMap { order[$0] } ?? .max
      return !hidden.contains { $0.offset < over && $0.element.frame.contains(point) }
    }
  }

  /// One of Opticon's own windows is on screen (not its menu bar item).
  private static var ownWindowOnScreen: Bool {
    NSApp.windows.contains { $0.isVisible && $0.alphaValue > 0 && !$0.className.contains("StatusBar") }
  }

  /// Processes with a normal window on screen.
  private static func onScreenPIDs() -> Set<pid_t> {
    Set(ScreenWindows.list().filter { $0.layer == 0 }.map(\.pid))
  }

  /// Takes one small screenshot and throws it away. Granting Screen Recording in System Settings isn't
  /// the last prompt: the first real capture brings up macOS's "requesting to bypass the system private
  /// window picker" alert, so setup does this to get that over with while the user is there.
  nonisolated static func testCapture() async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first else { throw TestCaptureError.noDisplay }
    let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
    let config = SCStreamConfiguration()
    config.width = 64
    config.height = 64
    _ = try await SCScreenshotManager.captureImage(
      contentFilter: SCContentFilter(display: display, excludingApplications: own, exceptingWindows: []),
      configuration: config)
  }

  enum TestCaptureError: LocalizedError {
    case noDisplay
    var errorDescription: String? { "No display to capture." }
  }

  private func shareableContent() async throws -> SCShareableContent {
    if let c = cachedContent, Date().timeIntervalSince(contentFetchedAt) < 60 { return c }
    let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    cachedContent = c
    contentFetchedAt = Date()
    return c
  }

  /// The display to capture: the one being worked on (see `DisplayChoice`).
  private func displayToCapture(in content: SCShareableContent) -> SCDisplay? {
    let id = DisplayChoice.current(ownPID: ownPID)
    return content.displays.first { $0.displayID == id } ?? content.displays.first
  }

  private func outputSize(for display: SCDisplay) -> (width: Int, height: Int) {
    let mode = CGDisplayCopyDisplayMode(display.displayID)
    return Self.outputSize(pixelWidth: mode?.pixelWidth ?? display.width * 2, pixelHeight: mode?.pixelHeight ?? display.height * 2,
                           maxShortSide: settings.quality.maxHeight)
  }

  /// The frame size for a display: its pixels, scaled down so the shorter side is at most the
  /// quality's limit ("1080p" is the height of a landscape display, and the width of one turned
  /// upright, which would otherwise come out a third the size).
  nonisolated static func outputSize(pixelWidth: Int, pixelHeight: Int, maxShortSide: Int?) -> (width: Int, height: Int) {
    var w = pixelWidth, h = pixelHeight
    if let limit = maxShortSide, min(w, h) > limit {
      let scale = Double(limit) / Double(min(w, h))
      w = Int((Double(w) * scale).rounded())
      h = Int((Double(h) * scale).rounded())
    }
    // HEVC wants even dimensions.
    return (w & ~1, h & ~1)
  }
}

/// Owns the current SegmentWriter; every access happens on its serial queue.
final class SegmentSink: @unchecked Sendable {
  private let queue = DispatchQueue(label: "opticon.encode", qos: .utility, autoreleaseFrequency: .workItem)
  /// The open video of each display that's been captured lately (by the display's persistent ID, ""
  /// when unknown). One per display, so going back and forth between displays continues each one's
  /// video instead of starting a new file every time (a frame of another size can't join a video).
  private var writers: [String: SegmentWriter] = [:]
  private var lastAppend: [String: Date] = [:]
  /// The newest frame written (as saved: after any redaction), for Playback to show the instant it
  /// opens, before the recordings are listed and the frame is decoded from its video.
  var newestFrame: CGImage? { newest.withLock { $0 } }
  private let newest = OSAllocatedUnfairLock<CGImage?>(initialState: nil)
  /// Forgets it (recordings were deleted).
  func forgetNewestFrame() { newest.withLock { $0 = nil } }
  /// A display's video is closed once nothing has been added to it for this long.
  static let closeUnusedAfter: TimeInterval = 120

  /// What's stored with a frame besides the image.
  struct FrameInfo: Sendable {
    var context: AppContext?
    var axText: [AXTextItem]
    /// Mouse input since the previous frame (JSON).
    var input: String?
    /// The display it was captured from.
    var display: DisplayInfo?
    /// The frame's text, when the pre-save step already read it (redaction).
    var ocr: [TextDatabase.TextBox]?
  }

  /// Called on the encode queue after each frame is written: image, segment URL, segment start,
  /// frame index, capture time, and what goes with it.
  var onFrame: ((CGImage, URL, Date, Int, Date, FrameInfo) -> Void)?

  /// Result of the optional pre-save step (API key redaction): the image to save, its text if it
  /// was already read, and scrubbed context / Accessibility text.
  struct Prepared {
    var image: CGImage
    var ocr: [TextDatabase.TextBox]?
    var context: AppContext?
    var axText: [AXTextItem]
  }

  typealias Prepare = (CGImage, AppContext?, [AXTextItem], DisplayInfo?) -> Prepared

  /// Called on the encode queue after each frame handed over: whether it was written, and the folder
  /// it was for (a segment that can't be created or added to: disk full, the volume gone).
  var onSaved: ((Bool, URL) -> Void)?

  /// Runs on the encode queue before a frame is written (set while redaction is on).
  private var prepare: Prepare?

  /// Sets (or clears) the pre-save step. Applied on the encode queue, between frames.
  func setPrepare(_ prepare: Prepare?) {
    queue.async { [self] in self.prepare = prepare }
  }

  /// Frames handed over but not yet written. Capturing faster than frames can be prepared (slow
  /// OCR for redaction on a big display) would otherwise pile up full-size screenshots in memory
  /// and make anything waiting on this queue (closing a segment, quitting) wait for all of them.
  private let backlogLock = NSLock()
  private var backlog = 0
  static let maxBacklog = 3

  func append(_ image: CGImage, capturedAt: Date, folder: URL, context: AppContext? = nil, axText: [AXTextItem] = [],
              input: String? = nil, display: DisplayInfo? = nil) {
    let accepted = backlogLock.withLock { () -> Bool in
      guard backlog < Self.maxBacklog else { return false }
      backlog += 1
      return true
    }
    guard accepted else { return }  // drop this frame; the next one comes in a moment
    queue.async { [self] in
      defer { backlogLock.withLock { backlog -= 1 } }
      var p = Prepared(image: image, ocr: nil, context: context, axText: axText)
      if let prepare { p = prepare(image, context, axText, display) }
      let image = p.image, context = p.context, axText = p.axText
      let key = display?.uuid ?? ""
      // Videos of displays that haven't been captured for a while are closed (readable, and safe from a crash).
      for (other, last) in lastAppend where other != key && capturedAt.timeIntervalSince(last) > Self.closeUnusedAfter {
        finishLocked(key: other)
      }
      if let w = writers[key], w.needsRotation(width: image.width, height: image.height) || w.hasFailed {
        finishLocked(key: key)
      }
      if writers[key] == nil {
        let url = SegmentFormat.newSegmentURL(in: folder, at: capturedAt)
        writers[key] = SegmentWriter(url: url, width: image.width, height: image.height)
        if writers[key] == nil { NSLog("Opticon: could not create segment at \(url.path)") }
      }
      if let w = writers[key], w.append(image) {
        lastAppend[key] = capturedAt
        newest.withLock { $0 = image }
        onFrame?(image, w.url, w.startedAt, w.frameCount - 1, capturedAt,
                 FrameInfo(context: context, axText: axText, input: input, display: display, ocr: p.ocr))
        onSaved?(true, folder)
      } else {
        if writers[key] != nil { NSLog("Opticon: could not add a frame to \(writers[key]!.url.path)") }
        onSaved?(false, folder)
      }
    }
  }

  func finish() {
    queue.async { [self] in finishLocked() }
  }

  func finishSync() {
    queue.sync { finishLocked() }
  }

  func finishAsync() async {
    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
      queue.async { [self] in
        finishLocked()
        c.resume()
      }
    }
  }

  /// The segments being written (one per display captured lately), so retention never deletes them
  /// and the index leaves them alone until they're closed.
  var activeSegmentURLs: [URL] { queue.sync { writers.values.map(\.url) } }

  /// Called (on the encode queue) after a segment is closed and readable.
  var onSegmentFinished: (() -> Void)?

  /// Closes every open segment.
  private func finishLocked() {
    for key in Array(writers.keys) { finishLocked(key: key) }
  }

  private func finishLocked(key: String) {
    lastAppend[key] = nil
    guard let w = writers.removeValue(forKey: key) else { return }
    w.finish()
    onSegmentFinished?()
  }
}
