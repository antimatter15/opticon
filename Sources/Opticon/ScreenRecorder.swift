import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

/// Something excluded is on screen, so recording pauses (no frame is taken) until it's gone.
enum ExclusionReason: Equatable {
  case app             // an app on the never-record list
  case passwordManager
  case website         // a browser window showing an excluded site
  case privatePhotos   // Photos showing its Hidden or Recently Deleted album
  case trash           // a Finder window showing the Trash

  var title: String {
    switch self {
    case .app: return "Paused — Excluded app on screen"
    case .passwordManager: return "Paused — Password manager on screen"
    case .website: return "Paused — Excluded website on screen"
    case .privatePhotos: return "Paused — Private Photos album on screen"
    case .trash: return "Paused — Trash open in Finder"
    }
  }
}

/// Takes a screenshot of the display under the mouse every `captureInterval` seconds and
/// appends it to the current HEVC segment.
@MainActor
final class ScreenRecorder {
  /// Called right before each capture and again before the frame is written.
  /// Returning false drops the frame (used for the incognito check).
  var gate: () -> Bool = { true }
  var onError: (String?) -> Void = { _ in }
  /// Called on every tick that gets to check: what excluded thing is on screen (no frame was taken),
  /// or nil (recording). The timer keeps running while something is, so recording resumes on its own.
  var onExclusion: (ExclusionReason?) -> Void = { _ in }

  private(set) var isRunning = false
  private var timer: Timer?
  private var captureInFlight = false

  private var cachedContent: SCShareableContent?
  private var contentFetchedAt: Date = .distantPast
  private let ownPID = ProcessInfo.processInfo.processIdentifier
  private let contextReader = ContextReader()
  private let photosGuard = PhotosGuard()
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
    if settings.recordInput { input.start() }
    inputTakenUpTo = Date().timeIntervalSince1970
    scheduleTimer()
    tick()
  }

  /// The "record mouse input" setting changed.
  func inputSettingChanged() {
    if isRunning, settings.recordInput { input.start() } else { input.stop() }
  }

  func stop() {
    guard isRunning else { return }
    isRunning = false
    input.stop()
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

  var activeSegmentURL: URL? { sink.activeSegmentURL }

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
    guard isRunning, !captureInFlight else { return }
    guard CGPreflightScreenCaptureAccess() else {
      onError("Screen Recording permission is missing")
      return
    }
    guard gate() else {
      // Paused (private window, locked screen…): what the mouse does now belongs to no frame.
      input.discard()
      inputTakenUpTo = Date().timeIntervalSince1970
      return
    }
    captureInFlight = true
    Task { [weak self] in
      await self?.capture()
      self?.captureInFlight = false
    }
  }

  private func capture() async {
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
      guard let display = displayUnderMouse(in: content) else {
        contentFetchedAt = .distantPast
        return
      }
      // Opticon itself is never captured. Excluded apps (e.g. 1Password) pause recording while one of
      // their windows is on screen (below); they're also left out of the image, for what that check
      // skips (menu bar icons, small popups).
      let hidden = content.applications.filter {
        $0.processID == ownPID || mustHide($0.bundleIdentifier, $0.applicationName)
      }
      let filter = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])

      // Anything excluded on screen (any display) pauses recording: no frame until it's gone.
      let sites = settings.excludedSites
      guard let siteWindows = await websiteGuard.blockedWindows(sites: sites) else { return }  // couldn't check: skip frame
      let reason: ExclusionReason?
      if let pid = Self.visibleWindowOwners().first(where: { $0 != ownPID && hidden.map(\.processID).contains($0) }) {
        let app = NSRunningApplication(processIdentifier: pid)
        if hidePhotos && app?.bundleIdentifier == PhotosSensitiveDetector.bundleID {
          reason = .privatePhotos
        } else if Settings.isExcluded(app?.bundleIdentifier, name: app?.localizedName, in: excludedIDs) {
          reason = .app
        } else {
          reason = .passwordManager
        }
      } else if !siteWindows.isEmpty {
        reason = .website
      } else if privateOn && !TrashGuard.windows().isEmpty {
        reason = .trash
      } else {
        reason = nil
      }
      onExclusion(reason)
      if reason != nil {
        input.discard()
        inputTakenUpTo = Date().timeIntervalSince1970
        return
      }

      let size = outputSize(for: display)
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
                                       skipText: [])
      let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
      var snapshot = await snap
      // The front browser moved to an excluded site during the capture: drop the frame (the next
      // tick pauses).
      if ExcludedSites.matches(snapshot?.context.url, sites: sites) { return }
      // The front window's bounds, in the frame's coordinates (normalized, top-left origin) like text
      // positions; a window on another display ends up outside 0–1.
      if let r = snapshot?.context.windowFrame {
        let d = CGDisplayBounds(display.displayID)
        snapshot?.context.windowFrame = d.width > 0 && d.height > 0
          ? CGRect(x: (r.minX - d.minX) / d.width, y: (r.minY - d.minY) / d.height,
                   width: r.width / d.width, height: r.height / d.height)
          : nil
      }
      let context = snapshot?.context

      // State may have changed while we were capturing (paused, incognito window opened).
      guard isRunning, gate() else {
        input.discard()
        return
      }
      let inputJSON = takeInput(upTo: capturedAt.timeIntervalSince1970, display: display.displayID,
                                frameSize: CGSize(width: size.width, height: size.height),
                                hiddenPIDs: Set(hidden.map(\.processID)), hiddenWindows: [])
      let folder = settings.storageFolder
      sink.append(image, capturedAt: capturedAt, folder: folder, context: context, axText: snapshot?.text ?? [],
                  input: inputJSON)
      onError(nil)
    } catch {
      NSLog("Opticon: capture failed: \(error.localizedDescription)")
      contentFetchedAt = .distantPast
      onError("Capture failed: \(error.localizedDescription)")
    }
  }

  /// The mouse input since the last frame, as stored with this one. Events over windows that are
  /// left out of the image (excluded apps, password managers, excluded sites, the Trash, Opticon)
  /// are dropped, so nothing is recorded about what happens in them.
  private func takeInput(upTo time: TimeInterval, display: CGDirectDisplayID, frameSize: CGSize,
                         hiddenPIDs: Set<pid_t>, hiddenWindows: Set<CGWindowID>) -> String? {
    guard input.isRunning else { return nil }
    let since = max(inputTakenUpTo, time - settings.captureInterval * 2 - 1)
    inputTakenUpTo = time
    let hiddenRects = Self.windowRects(pids: hiddenPIDs, ids: hiddenWindows)
    let events = input.take(upTo: time, since: since).filter { e in
      !hiddenRects.contains { $0.contains(CGPoint(x: e.x, y: e.y)) }
    }
    return InputRecorder.json(InputRecorder.simplify(events), frameTime: time, display: CGDisplayBounds(display),
                              frameSize: frameSize)
  }

  /// On-screen bounds (global, top-left origin) of windows owned by `pids` or listed in `ids`.
  private static func windowRects(pids: Set<pid_t>, ids: Set<CGWindowID>) -> [CGRect] {
    guard !pids.isEmpty || !ids.isEmpty else { return [] }
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { w in
      let pid = w[kCGWindowOwnerPID as String] as? pid_t ?? -1
      let id = w[kCGWindowNumber as String] as? CGWindowID ?? 0
      guard pids.contains(pid) || ids.contains(id),
        let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b)
      else { return nil }
      return r
    }
  }

  /// Owners of real windows on screen (any display), front to back: normal windows and floating
  /// panels, not menu bar icons (status items), the menu bar itself or tiny windows.
  private static func visibleWindowOwners() -> [pid_t] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var out: [pid_t] = []
    for w in list {
      let layer = w[kCGWindowLayer as String] as? Int ?? 0
      guard layer >= 0, layer != Int(CGWindowLevelForKey(.statusWindow)), layer != Int(CGWindowLevelForKey(.mainMenuWindow)),
        let pid = w[kCGWindowOwnerPID as String] as? pid_t, !out.contains(pid),
        (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
        let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
        r.width >= 50, r.height >= 50
      else { continue }
      out.append(pid)
    }
    return out
  }

  /// Processes with a normal window on screen.
  private static func onScreenPIDs() -> Set<pid_t> {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return Set(list.compactMap { w in
      (w[kCGWindowLayer as String] as? Int) == 0 ? w[kCGWindowOwnerPID as String] as? pid_t : nil
    })
  }

  private func shareableContent() async throws -> SCShareableContent {
    if let c = cachedContent, Date().timeIntervalSince(contentFetchedAt) < 60 { return c }
    let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    cachedContent = c
    contentFetchedAt = Date()
    return c
  }

  private func displayUnderMouse(in content: SCShareableContent) -> SCDisplay? {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    let id = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    return content.displays.first { $0.displayID == id } ?? content.displays.first
  }

  private func outputSize(for display: SCDisplay) -> (width: Int, height: Int) {
    let mode = CGDisplayCopyDisplayMode(display.displayID)
    var w = mode?.pixelWidth ?? display.width * 2
    var h = mode?.pixelHeight ?? display.height * 2
    if let maxH = settings.quality.maxHeight, h > maxH {
      w = Int((Double(w) * Double(maxH) / Double(h)).rounded())
      h = maxH
    }
    // HEVC wants even dimensions.
    return (w & ~1, h & ~1)
  }
}

/// Owns the current SegmentWriter; every access happens on its serial queue.
final class SegmentSink: @unchecked Sendable {
  private let queue = DispatchQueue(label: "opticon.encode", qos: .utility)
  private var writer: SegmentWriter?

  /// What's stored with a frame besides the image.
  struct FrameInfo: Sendable {
    var context: AppContext?
    var axText: [AXTextItem]
    /// Mouse input since the previous frame (JSON), if recorded.
    var input: String?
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

  typealias Prepare = (CGImage, AppContext?, [AXTextItem]) -> Prepared
  typealias FramePrepared = (CGImage, URL, Date, Int, Date, FrameInfo, [TextDatabase.TextBox]?) -> Void

  /// Runs on the encode queue before a frame is written (set while redaction is on).
  private var prepare: Prepare?
  /// Called after each frame is written with the text read during `prepare`, if any.
  private var onFramePrepared: FramePrepared?

  /// Sets (or clears) the pre-save step. Applied on the encode queue, between frames.
  func setPrepare(_ prepare: Prepare?, onFramePrepared: FramePrepared?) {
    queue.async { [self] in
      self.prepare = prepare
      self.onFramePrepared = onFramePrepared
    }
  }

  /// Frames handed over but not yet written. Capturing faster than frames can be prepared (slow
  /// OCR for redaction on a big display) would otherwise pile up full-size screenshots in memory
  /// and make anything waiting on this queue (closing a segment, quitting) wait for all of them.
  private let backlogLock = NSLock()
  private var backlog = 0
  static let maxBacklog = 3

  func append(_ image: CGImage, capturedAt: Date, folder: URL, context: AppContext? = nil, axText: [AXTextItem] = [],
              input: String? = nil) {
    let accepted = backlogLock.withLock { () -> Bool in
      guard backlog < Self.maxBacklog else { return false }
      backlog += 1
      return true
    }
    guard accepted else { return }  // drop this frame; the next one comes in a moment
    queue.async { [self] in
      defer { backlogLock.withLock { backlog -= 1 } }
      var p = Prepared(image: image, ocr: nil, context: context, axText: axText)
      if let prepare { p = prepare(image, context, axText) }
      let image = p.image, context = p.context, axText = p.axText
      if let w = writer, w.needsRotation(width: image.width, height: image.height) || w.hasFailed {
        finishLocked()
      }
      if writer == nil {
        let url = SegmentFormat.newSegmentURL(in: folder, at: capturedAt)
        writer = SegmentWriter(url: url, width: image.width, height: image.height)
        if writer == nil { NSLog("Opticon: could not create segment at \(url.path)") }
      }
      if let w = writer, w.append(image) {
        if let onFramePrepared {
          onFramePrepared(image, w.url, w.startedAt, w.frameCount - 1, capturedAt,
                          FrameInfo(context: context, axText: axText, input: input), p.ocr)
        } else {
          onFrame?(image, w.url, w.startedAt, w.frameCount - 1, capturedAt, FrameInfo(context: context, axText: axText, input: input))
        }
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

  /// Path of the segment being written, so retention never deletes it.
  var activeSegmentURL: URL? { queue.sync { writer?.url } }

  /// Called (on the encode queue) after a segment is closed and readable.
  var onSegmentFinished: (() -> Void)?

  private func finishLocked() {
    guard let w = writer else { return }
    w.finish()
    writer = nil
    onSegmentFinished?()
  }
}
