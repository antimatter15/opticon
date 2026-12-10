import AppKit
import os
import SwiftUI

/// State for the full-screen playback: the frames of the recordings around where it is (a window of a few days,
/// moved as it goes: `PlaybackWindow` below), the one being shown, decoding, text search and range deletion.
@MainActor
final class PlaybackModel: ObservableObject {
  /// How long each part of opening took, in the system log (`log stream --predicate 'subsystem == "com.eponymous.opticon"
  /// AND category == "open"'`): from the gesture to the frame, the timeline and the calendar's shading.
  final class OpenTiming: Sendable {
    static let log = Logger(subsystem: "com.eponymous.opticon", category: "open")
    let started = Date()
    private let marked = OSAllocatedUnfairLock<Set<String>>(initialState: [])
    /// Logs `step` (once) with the milliseconds since opening began.
    func mark(_ step: String) {
      guard marked.withLock({ $0.insert(step).inserted }) else { return }
      let ms = Int(Date().timeIntervalSince(started) * 1000)
      Self.log.notice("\(step, privacy: .public) \(ms, privacy: .public) ms")
    }
  }
  var openTiming: OpenTiming?
  @Published private(set) var segments: [Segment] = []
  @Published private(set) var frames: [FrameRef] = []
  @Published private(set) var position: Int = 0 {
    didSet { if position != oldValue, !otherScreens.isEmpty { refreshStandIns() } }
  }

  // MARK: The window (Playback holds only the recordings around where it is)

  /// The time Playback holds every frame of: the recordings with a frame in it, whole (some of their frames reach
  /// past it). Moved, keeping the frame shown, when Playback goes near its edge or past it.
  private(set) var windowRange: ClosedRange<TimeInterval>?
  /// The first and last frame of all the recordings (not just the window's).
  @Published private(set) var libraryFirst: TimeInterval?
  @Published private(set) var libraryLast: TimeInterval?
  /// Each recording's display, by path (all of them: a few thousand rows).
  var displayOfPath: [String: String] = [:]
  private var windowTask: Task<Void, Never>?
  /// A read-only connection of the window's own (to the same index).
  private var windowReader: TextDatabase?
  /// And one for the timeline's runs (not the app's shared one, which other reads can hold for seconds).
  private var timelineReader: TextDatabase?
  /// Counts the windows put in (what was worked out from an earlier one isn't used).
  private(set) var windowGeneration = 0
  /// Recordings outside the window looked for (search results): whether each one's file is there.
  private var recordingsSeen: [String: Bool] = [:]
  /// Where the window is being moved to (a seek waits for it).
  private var windowTarget: TimeInterval?

  // MARK: Several screens (PlaybackScreens.swift)

  /// The other connected screens Playback also shows (their displays' UUIDs), each with its display's latest frame.
  @Published var otherScreens: [String] = []
  /// The display of the screen Playback (and its timeline) is on.
  var mainScreenDisplay: String?
  /// Each display's name, by UUID.
  var displayNames: [String: String] = [:]
  /// Which display each segment is of (by index, as `segments`).
  var segmentDisplay: [String?] = []
  /// Each shown display's frames, by index into `frames`, in order.
  var displayFrames: [String: [Int]] = [:]
  /// What a screen that isn't showing the current frame shows: its display's latest frame at or before it.
  @Published var standIns: [String: StandIn] = [:]
  var standInTasks: [String: Task<Void, Never>] = [:]
  var displayFramesTask: Task<Void, Never>?
  let standInDecoder = FrameDecoder(keepsFrames: true)
  @Published private(set) var image: CGImage?
  @Published private(set) var loading = true
  /// Set once the first frame is on screen; the backdrop stays opaque from then on.
  @Published private(set) var hasShownFrame = false
  /// Only show a spinner if loading takes long enough to notice.
  @Published private(set) var loadingIsSlow = false

  // Search
  @Published var query = "" {
    didSet {
      guard query != oldValue else { return }
      bookmarks?.filter = query  // in bookmarks mode the search bar filters the grid
      resultsDismissed = false
      scheduleSearch()
      wantsFullRead()
      if prologue != nil { refreshPrologueHighlights() }
    }
  }
  /// What's typed has wrapped onto a second line (or has one of its own): it's a question, not a search. No results
  /// then, and ↑/↓ move between its lines.
  @Published var queryWraps = false {
    didSet { if queryWraps != oldValue { scheduleSearch() } }
  }
  @Published private(set) var hits: [TextDatabase.SearchHit] = []
  /// When the query was on screen, for the timeline.
  @Published private(set) var matchRanges: [ClosedRange<TimeInterval>] = []
  @Published private(set) var searching = false
  /// The last search to finish found nothing. Kept while the next one runs (it changes only when that
  /// one has an answer), so "No matches" doesn't blink off and on with every key typed.
  @Published private(set) var noMatches = false
  @Published var selectedHit: Int?
  /// Return on a highlighted result put the list away (the query stays); typing or ↑/↓ bring it back.
  @Published var resultsDismissed = false
  /// Normalized, top-left-origin rects of query matches on the current frame.
  @Published private(set) var highlights: [CGRect] = []
  @Published private(set) var context: AppContext?
  /// The page's address as it appears on the frame shown (a browser's address bar), and the URL: hovering
  /// it highlights it, and clicking opens the page.
  @Published private(set) var pageLink: (rect: CGRect, url: URL)?
  /// Option held: every text box on the frame and what's stored about it, drawn over it.
  @Published var debugOverlay = false {
    didSet { if debugOverlay != oldValue { refreshOverlay() } }
  }
  @Published private(set) var debugBoxes: [TextDatabase.TextBox] = []
  @Published private(set) var debugInfo: [(key: String, value: String)] = []
  /// The mouse input stored with the frame (what the pointer did since the frame before), for the debug view.
  @Published private(set) var mouseTrail: [InputRecorder.StoredEvent] = []
  /// The frame `mouseTrail` is for (it's only drawn over that one).
  @Published private(set) var mouseTrailPosition: Int?
  private var trailTask: Task<Void, Never>?

  /// Leaves Playback and opens `url` in the browser.
  func openLink(_ url: URL) {
    dismiss?()
    NSWorkspace.shared.open(url)
  }
  @Published var focusSearchToken = 0

  // Region selection (normalized, top-left origin, in frame coordinates)
  @Published var selection: CGRect? {
    didSet {
      // The search bar and timeline come back once there's no selection to keep clear.
      if selection == nil, chromeCollapsed { setChromeCollapsed(false) }
    }
  }
  /// Search bar + timeline tucked away into a nub because a selection reached under them.
  @Published private(set) var chromeCollapsed = false

  /// Height at the bottom of the screen covered by the search bar and timeline.
  static let bottomChromeHeight: CGFloat = 250

  /// The timeline panel is tucked away because a search match on the frame is under it (the
  /// search bar stays, so typing goes on). It comes back when no match is under it.
  @Published private(set) var timelineHidden = false

  /// Height at the bottom of the screen covered by the timeline panel alone.
  static let timelineHeight: CGFloat = 190

  func setTimelineHidden(_ hidden: Bool) {
    guard hidden != timelineHidden else { return }
    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { timelineHidden = hidden }
  }

  /// Hides the timeline while any of `matches` (rects in screen points) is under it, and brings it
  /// back otherwise. The search bar stays where it is.
  func makeRoom(forMatches matches: [CGRect], in size: CGSize) {
    // Brought back by hand for these very matches: leave it up.
    if let kept = timelineKeptFor, kept == matches { return }
    timelineKeptFor = nil
    lastMatches = matches
    setTimelineHidden(matches.contains { $0.maxY > size.height - Self.timelineHeight })
  }

  private var lastMatches: [CGRect] = []
  /// The matches the timeline was shown over by hand (clicking the nub); others hide it again.
  private var timelineKeptFor: [CGRect]?

  /// The nub was clicked: show the timeline over the current matches.
  func showTimelineAnyway() {
    timelineKeptFor = lastMatches
    setTimelineHidden(false)
  }

  func setChromeCollapsed(_ collapsed: Bool) {
    guard collapsed != chromeCollapsed else { return }
    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { chromeCollapsed = collapsed }
  }
  /// The corner of the selection where the drag ended (where the mouse is), for placing the toolbar.
  @Published var selectionCorner: SelectionCorner = .bottomRight
  @Published private(set) var copyFeedback: String?

  /// A click on the screen (not a drag): a moment's reminder of what to do instead.
  @Published private(set) var clickHintShown = false
  /// Where the click was (window coordinates), to show the hint beside the pointer.
  @Published private(set) var clickHintAt = CGPoint.zero
  private var clickHintTask: Task<Void, Never>?

  /// A plain click on the frame or the history: clears a selection, or (with none) shows the hint.
  func clickedScreen(at point: CGPoint) {
    if selection != nil {
      selection = nil
      return
    }
    clickHintAt = point
    clickHintTask?.cancel()
    withAnimation(.easeOut(duration: 0.2)) { clickHintShown = true }
    clickHintTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 2_200_000_000)
      guard !Task.isCancelled else { return }
      withAnimation(.easeIn(duration: 0.35)) { self?.clickHintShown = false }
    }
  }
  private var feedbackTask: Task<Void, Never>?

  // Deletion
  @Published var deleting = false {
    didSet { if deleting != oldValue { deleteMessage = nil } }  // an old error doesn't carry over
  }
  @Published var pendingDeleteRange: ClosedRange<Date>? {
    didSet { if pendingDeleteRange != oldValue { loadDeleteEdges() } }
  }
  /// The stretches "Exclude & Delete" would remove (an app's or website's frames), for the timeline.
  @Published var pendingDeleteStretches: [ClosedRange<TimeInterval>] = []
  /// The delete card opens on "Oldest" (asked for from the menu, when the disk is nearly full).
  var deletingOldest = false
  /// The delete card opens with this app or website picked (asked for from the menu: "Exclude chase.com…").
  @Published var deletingTarget: ExclusionTarget?
  @Published private(set) var deleteMessage: String?

  var database: TextDatabase?

  /// Set while the full-screen bookmarks grid is showing.
  @Published private(set) var bookmarks: BookmarksModel?

  func toggleBookmarks() {
    if bookmarks != nil {
      bookmarks = nil
      return
    }
    guard let database else { return }
    let m = BookmarksModel(db: database, folder: folder)
    m.openInPlayback = { [weak self] b in
      self?.bookmarks = nil
      self?.show(bookmarkAt: b.time, region: b.region)
    }
    m.onEscape = { [weak self] in self?.bookmarks = nil }
    m.filter = query
    selection = nil
    bookmarks = m
  }

  /// (A range, whether coarse, a stop, progress.)
  var performDelete: ((ClosedRange<Date>, Bool, StopFlag, @escaping @MainActor (Double) -> Void) async -> String?)?
  /// How far a delete of a time range has got (0…1) while it runs.
  @Published private(set) var deleteProgress: Double?
  var performExclude: ((ExclusionTarget, Bool, StopFlag, @escaping @MainActor (Double) -> Void) async -> String?)?
  /// Set to stop the delete under way (what it's done by then stays done).
  private var deleteStop: StopFlag?
  /// Stop was pressed and the delete is stopping.
  @Published private(set) var stoppingDelete = false
  /// How far along "Exclude & Delete" is (0…1) while it runs.
  @Published private(set) var excludeProgress: Double?
  /// Closes Playback (set by the controller).
  var dismiss: (() -> Void)?

  // Timeline: which app/site was in front, for the day being shown
  struct AppRun: Identifiable {
    let start: TimeInterval
    var end: TimeInterval
    let key: String          // site for browsers, else app; "Unknown" when not recorded
    let app: String?
    var id: TimeInterval { start }
  }
  /// How much the timeline shows at first: an hour of active time, centered on the playhead.
  nonisolated static let defaultTimelineSpan: TimeInterval = 3600
  /// How much it shows now, in axis seconds (active time plus the squeezed breaks). Pinch to change.
  @Published var timelineSpan: TimeInterval = PlaybackModel.defaultTimelineSpan
  /// Zoomed out past this, the timeline loads and labels whole days around the shown one.
  nonisolated static let wideSpan: TimeInterval = 4 * 3600
  /// Recorded, active time in the loaded runs (idle and gaps cut out), for the timeline's axis.
  @Published private(set) var activeTime: [ClosedRange<TimeInterval>] = []
  let timelineAxes = TimelineAxisCache()
  private var pinchBase: TimeInterval?
  @Published private(set) var dayRuns: [AppRun] = []
  /// Bookmarks on the day being shown, for the timeline.
  @Published private(set) var dayBookmarks: [TextDatabase.Bookmark] = []
  /// Stretches on the shown day where the screen didn't change (compacted to first/last frame).
  @Published private(set) var dayIdle: [ClosedRange<TimeInterval>] = []
  /// Copying from a selection also bookmarks it (Settings).
  var bookmarkCopies = true
  /// Palette index per key for the loaded runs: each one's own (`AppPalette.preferred`), the same every day.
  @Published private(set) var dayColors: [String: Int] = [:]
  /// The clock time the runs before the latest load covered; runs outside it fade in (`runsArrived`).
  private(set) var runsCoveredBefore: ClosedRange<TimeInterval>?
  private var runsCovered: ClosedRange<TimeInterval>?
  @Published private(set) var runsArrived: Date?
  private var runsFadeTask: Task<Void, Never>?
  nonisolated static let runsFade: TimeInterval = 0.3
  private var loadedRunsDay: TimeInterval?
  private var loadedRunsWide = false
  private var runsTask: Task<Void, Never>?

  // Indexing progress
  @Published private(set) var indexTotal = 0
  @Published private(set) var indexPending = 0
  /// Why indexing isn't running right now (battery, Low Power Mode, turned off), if it isn't.
  @Published private(set) var indexPausedReason: String?
  /// The frame shown still needs a full-quality read (not read yet, or read fast on battery).
  @Published private(set) var frameAwaitsFullRead = false

  /// Frames given a full read here, or being given one ("segment path#index").
  private var fullReadsAsked = Set<String>()
  private var fullReadTask: Task<Void, Never>?

  /// Someone is looking closely at the frame Playback rests on (the pointer moves over it, or a search
  /// is being typed): if its text was only read the quick way (on battery) or not yet, read it in full
  /// now, whatever the power, so the page's address can be clicked and its words found.
  func wantsFullRead() {
    guard frameAwaitsFullRead, fullReadTask == nil, prologue == nil, bookmarks == nil, let db = database,
      frames.indices.contains(position)
    else { return }
    let pos = position, ref = frames[pos]
    let path = relativePaths[ref.segment], key = "\(path)#\(ref.index)"
    guard !fullReadsAsked.contains(key) else { return }
    fullReadTask = Task { [weak self] in
      defer { self?.fullReadTask = nil }
      // Only a frame that's stayed on: not each one passed while moving through time.
      try? await Task.sleep(nanoseconds: 400_000_000)
      guard let self, self.position == pos, let image = self.currentImage else { return }
      self.fullReadsAsked.insert(key)
      let boxes = await VisionWorker.shared.run(key: "full-read", timeout: 30) {
        try? TileOCREngine().recognize(image, context: nil, level: .accurate)
      }
      guard let boxes, let boxes else { return }
      let stored = await Task.detached(priority: .userInitiated) {
        // (With what Accessibility gave when the frame was captured, if it was kept for this.)
        let kept = db.keptAXText(segmentPath: path, frameIndex: ref.index)
        let done = db.setFullText(segmentPath: path, frameIndex: ref.index, boxes: TextIndexer.merged(boxes, kept))
        if done { db.dropKeptAXText(segmentPath: path, frameIndex: ref.index) }
        return done
      }.value
      if stored, self.position == pos { self.refreshOverlay() }
    }
  }

  /// Why indexing is paused, as Playback says it: a power reason ("waiting for power", Low Power Mode)
  /// only on frames that are waiting for it; others (text reading off) on every frame.
  var shownPausedReason: String? {
    guard let r = indexPausedReason else { return nil }
    return r.localizedCaseInsensitiveContains("power") && !frameAwaitsFullRead ? nil : r
  }
  @Published private(set) var indexETA: TimeInterval?
  var pausedReason: () -> String? = { nil }
  private var indexPoll: Task<Void, Never>?
  private var rateSamples: [(at: Date, pending: Int)] = []

  var indexFraction: Double {
    indexTotal == 0 ? 1 : Double(indexTotal - indexPending) / Double(indexTotal)
  }
  private(set) var folder: URL = Settings.shared.storageFolder
  private var relativePaths: [String] = []
  private var segmentByPath: [String: Int] = [:]

  private let decoder = FrameDecoder(keepsFrames: true)
  private var decoding = false
  private var pendingPosition: Int?
  /// The decode loop running (a newer one replaces one that got stuck), and when its current frame started.
  private var decodeGeneration = 0
  private var decodeStarted: Date?
  private var scrollAccumulator: CGFloat = 0
  /// The recordings have been listed (`load` finished at least once).
  private var loaded = false
  /// Scrolling that arrived before then, applied once they are.
  private var scrollBeforeLoaded: CGFloat?
  private var scrollBeforeLoadedPrecise = true
  private var searchTask: Task<Void, Never>?
  private var overlayTask: Task<Void, Never>?

  /// Transcribed speech from the Mac's audio on the day shown.
  @Published private(set) var dayCaptions: [Caption] = [] {
    didSet {
      mergedTranscript = nil
      refreshSpeakers()
    }
  }
  /// The day's meetings (named transcripts, from Refine Transcript): they set where transcripts start and end.
  @Published private(set) var dayMeetings: [Meeting] = [] {
    didSet { if dayMeetings != oldValue { mergedTranscript = nil } }
  }
  /// Voices named in the two weeks before or after the day shown (condensed): they suggest names on this day too.
  private var namedVoices = VoiceProfiles() {
    didSet { refreshSpeakers() }
  }
  /// Names for the day's speakers: given to lines, or suggested for others of the same voice.
  @Published private(set) var speakerNames = SpeakerNames() {
    didSet { nameCache = [:] }
  }
  /// A line's name (given or suggested), remembered: working out a suggestion compares the line's voice
  /// with every named voice, and a transcript asks for each line's name again whenever it redraws.
  private var nameCache: [String: (name: String, kind: SpeakerNames.Kind)?] = [:]
  func speakerName(for c: Caption) -> (name: String, kind: SpeakerNames.Kind)? {
    let key = "\(c.id)|\(c.rowIDs.count)|\(c.speaker ?? -1)|\(c.speakerName ?? "")|\(c.speakerNameSource?.rawValue ?? "")"
    if let known = nameCache[key] { return known }
    let name = speakerNames.name(for: c)
    nameCache[key] = .some(name)
    return name
  }
  /// Each speaker's color (a slot in `CaptionText.speakerColors`), from their voice.
  @Published private(set) var speakerSlots: [Int: Int] = [:] {
    didSet { refreshSpeakers() }
  }

  /// The day `speakerColors` were worked out for (the start of `captionRange`).
  private var coloredDay: TimeInterval?
  private var speakersTask: Task<Void, Never>?

  /// Works the names and colors out again, in the background: each of the day's lines is compared with every named
  /// voice, seconds of it on a day of thousands of lines, which held up scrolling into the day. While it's still the
  /// same day (more lines came in, or a name was given), a name that has a color keeps it. (Several changes at once
  /// are one refresh: the newest asked for wins.)
  private func refreshSpeakers() {
    let captions = dayCaptions, history = namedVoices, slots = speakerSlots, day = captionRange?.lo
    let keeping = day == coloredDay ? speakerColors.byName : [:]
    speakersTask?.cancel()
    speakersTask = Task { [weak self] in
      let (names, colors) = await Task.detached(priority: .userInitiated) { () -> (SpeakerNames, SpeakerColors) in
        let names = SpeakerNames(captions, history: history)
        return (names, SpeakerColors(slots: slots, captions: captions, names: names, keeping: keeping))
      }.value
      guard let self, !Task.isCancelled else { return }
      self.speakerNames = names
      self.speakerColors = colors
      self.coloredDay = day
    }
  }
  /// Colors for the day's lines: by name where they have one (given or suggested), else by voice.
  @Published private(set) var speakerColors = SpeakerColors()

  /// A monitor whose record is open (what it has reported and what its agent did), like a transcript.
  @Published var monitorShown: AgentTask?

  /// The transcript card is open around this moment (a caption was clicked).
  @Published var transcriptTime: TimeInterval? {
    didSet {
      mergedTranscript = nil
      if transcriptTime != oldValue {
        transcriptSelection = []
        transcriptTab = .transcript
      }
    }
  }
  /// The transcript card shows the lines, or the summary of the agent that refined them.
  enum TranscriptTab: Hashable { case transcript, summary }
  @Published var transcriptTab = TranscriptTab.transcript

  /// Opens the transcript at `time` (the frame there too), on its lines.
  func openTranscript(at time: TimeInterval) {
    seek(toTime: time + 0.5)
    transcriptTab = .transcript
    // (The card fades in, as it does when opened from a caption; the frame behind it just changes.)
    withAnimation(.easeOut(duration: 0.25)) { transcriptTime = time }
    if captionRange.map({ time >= $0.lo && time < $0.hi }) != true {
      loadTranscriptDay(around: time)
    }
  }
  /// Lines picked in the transcript card (`Caption.id`s), for ⌘C.
  /// In the transcript's own window, one line picked: its moment, and how far down the window it is (points from
  /// the top of the window's content), for the preview of the screen beside the window (TranscriptWindowController).
  struct LinePreview: Equatable {
    var time: TimeInterval
    /// When the line ends (its speaker's turn): the preview shows halfway, with the mouse over all of it.
    var end: TimeInterval
    var y: CGFloat
    /// Where the line came from: the microphone or what the Mac played, and the apps (bundle IDs; nil: unknown).
    var source: Caption.Source = .system
    var apps: [String]? = nil
    /// The microphone's name, for a line from it (nil: unknown, or what the Mac played).
    var microphone: String? = nil
  }
  @Published var linePreview: LinePreview?
  @Published var transcriptSelection: Set<String> = [] {
    didSet { if transcriptSelection != oldValue { selectTimeOfTranscriptSelection() } }
  }

  /// Several lines picked in the transcript: the time they span becomes the range picked on the timeline
  /// (to save as video, or to delete), as if shift-dragged there.
  private func selectTimeOfTranscriptSelection() {
    guard !isStandalone, transcriptSelection.count >= 2 else { return }
    let picked = transcriptLines.filter { transcriptSelection.contains($0.id) }
    guard picked.count >= 2, let from = picked.map(\.start).min(), let to = picked.map(\.end).max() else { return }
    let start = withinRecordings(from), end = withinRecordings(to)
    if start < end { clipRange = start...end }
  }

  /// The transcript card's lines (consecutive lines by the same speaker shown as one).
  var transcriptLines: [Caption] { openTranscript?.lines ?? [] }
  /// The meeting the open transcript is, if it's one (its title and summary).
  var transcriptMeeting: Meeting? { openTranscript?.meeting }

  private var openTranscript: Transcripts.Transcript? {
    guard let time = transcriptTime else { return nil }
    if let known = mergedTranscript { return known }
    var t = transcriptAround(time) ?? Transcripts.Transcript(lines: [])
    if followsLive, let first = t.lines.first?.start { t.lines = captionsWithLive.filter { $0.start >= first } }
    t.lines = Caption.mergedBySpeaker(t.lines, gestures: gestures(during: t.lines))
    mergedTranscript = t
    return t
  }
  /// What the pointer circled while the microphone's lines of a transcript were said, when Opticon was the one
  /// recording it (Start Microphone: talking about what's on the screen), so each thing pointed at keeps a line of
  /// its own. Nothing otherwise (a call: lines are joined by who's speaking, as ever).
  private func gestures(during lines: [Caption]) -> [PointedSplit.Gesture] {
    let said = lines.filter { $0.source == .microphone && ($0.apps ?? []).contains("com.eponymous.opticon") }
    guard let db = database, let from = said.first?.start, let to = said.map(\.end).max() else { return [] }
    // (At most the last two hours of it.)
    return PointedSplit.gestures(in: db.pointerPath(from: max(from, to - 7_200) - 2, to: to + 1))
  }

  /// `transcriptLines`, kept until the captions, the live lines or the moment change: joining lines by
  /// speaker compares voices, and the views ask for the lines every time anything on the model changes
  /// (each step of a drag over lines, for one).
  private var mergedTranscript: Transcripts.Transcript?

  /// Copies the transcript's selected lines (or, with `all`, every line). False if there was nothing to copy.
  @discardableResult
  func copyTranscript(all: Bool = false) -> Bool {
    let lines = transcriptLines
    let picked = all ? lines : lines.filter { transcriptSelection.contains($0.id) }
    guard !picked.isEmpty else { return false }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(Caption.transcriptText(picked, numberingFrom: lines, names: speakerNames), forType: .string)
    return true
  }

  /// While the transcript is copied with its screenshots: how far along (0...1).
  @Published private(set) var copyingScreenshots: Double?
  private var screenshotCopy: Task<Void, Never>?

  /// Copies the transcript (`all`, or the picked lines) as rich text with the screen at each line, its mouse trail drawn
  /// on: pasted into Notes, Pages, Mail or a document on the web, the pictures come too (and as plain text, the lines).
  /// A screen the same as the one before isn't shown again.
  func copyTranscriptWithScreenshots(all: Bool = true) {
    let lines = transcriptLines
    let picked = all ? lines : lines.filter { transcriptSelection.contains($0.id) }
    guard !picked.isEmpty else { return }
    let texts = Caption.transcriptLines(picked, numberingFrom: lines, names: speakerNames)
    screenshotCopy?.cancel()
    copyingScreenshots = 0
    screenshotCopy = Task { [weak self] in
      var shots: [CGImage?] = []
      var last: (frameTime: TimeInterval, print: [UInt8])?
      for (i, c) in picked.enumerated() {
        guard let self, !Task.isCancelled else { return }
        var shot: CGImage?
        // (As beside the transcript: the screen halfway through the line, the mouse over all of it.)
        if let found = await self.preview(at: Self.previewTime(c), maxPixels: 1600, span: c.start...max(c.start, c.end)) {
          let print = Self.fingerprint(found.image)
          // (The same screen as the line before's, but something else on it pointed at while this was said: shown
          // again, with this line's trail.)
          let pointed = Self.pointed(found.trail, from: found.solidFrom, frameSize: found.frameSize)
          let same = !pointed && (last.map { $0.frameTime == found.frameTime || Self.alike($0.print, print) } ?? false)
          if !same {
            shot = Self.withTrail(found.image, frameSize: found.frameSize, trail: found.trail, solidFrom: found.solidFrom)
            last = (found.frameTime, print)
          }
        }
        shots.append(shot)
        self.copyingScreenshots = Double(i + 1) / Double(picked.count)
      }
      guard let self, !Task.isCancelled else { return }
      let copied = await Task.detached(priority: .userInitiated) { Self.richTranscript(texts: texts, shots: shots) }.value
      // As rich text, for documents (Notes, Pages, Mail, Google Docs); and as files, for what takes pictures only as
      // files (a chat with an AI in the browser or its app: the rich text's pictures are left out there): the
      // transcript, each line followed by the name of the picture taken at it, and the pictures.
      let item = NSPasteboardItem()
      if let rtfd = copied.rtfd { item.setData(rtfd, forType: .rtfd) }
      item.setString(copied.html, forType: .html)
      item.setString(copied.text, forType: .string)
      var items = [item]
      if let files = copied.files, let first = files.first {
        item.setString(first.absoluteString, forType: .fileURL)
        for url in files.dropFirst() {
          let file = NSPasteboardItem()
          file.setString(url.absoluteString, forType: .fileURL)
          items.append(file)
        }
      }
      let pb = NSPasteboard.general
      pb.clearContents()
      pb.writeObjects(items)
      self.copyingScreenshots = nil
    }
  }

  /// Whether the pointer did something worth seeing during a line (the trail from `from`, in milliseconds from the
  /// frame): it moved a twentieth of the frame's diagonal or more, or pressed.
  nonisolated static func pointed(_ trail: [InputRecorder.StoredEvent], from: Int?, frameSize: CGSize) -> Bool {
    let during = trail.filter { $0.ms >= (from ?? Int.min) }
    if during.contains(where: { $0.kind == .down }) { return true }
    let moves = during.filter { $0.kind == .move || $0.kind == .drag }
    var path = 0.0
    for (a, b) in zip(moves, moves.dropFirst()) { path += hypot(b.x - a.x, b.y - a.y) }
    return path >= 0.05 * hypot(frameSize.width, frameSize.height)
  }

  /// A tiny grey picture of a screenshot, to tell whether the next one shows the same.
  nonisolated private static func fingerprint(_ image: CGImage) -> [UInt8] {
    let side = 24
    var bytes = [UInt8](repeating: 0, count: side * side)
    bytes.withUnsafeMutableBytes { buf in
      guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
      ctx.interpolationQuality = .medium
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    return bytes
  }

  /// Nearly the same screen (a cursor's blink or a clock's tick apart).
  nonisolated private static func alike(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    guard a.count == b.count, !a.isEmpty else { return false }
    let changed = zip(a, b).filter { abs(Int($0) - Int($1)) > 12 }.count
    return Double(changed) / Double(a.count) < 0.01
  }

  /// The screenshot with the mouse's trail drawn over it, as in the preview beside the transcript.
  /// A transcript line's screen: about halfway through it (someone talking), not as they began.
  nonisolated static func previewTime(_ line: Caption) -> TimeInterval { line.start + max(0.5, (line.end - line.start) / 2) }

  private static func withTrail(_ image: CGImage, frameSize: CGSize, trail: [InputRecorder.StoredEvent], solidFrom: Int? = nil) -> CGImage {
    guard !trail.isEmpty else { return image }
    let size = CGSize(width: image.width, height: image.height)
    let view = ZStack {
      Image(decorative: image, scale: 1).resizable().frame(width: size.width, height: size.height)
      MouseTrail(events: trail, imageSize: frameSize, frame: CGRect(origin: .zero, size: size), solidFrom: solidFrom)
    }
    .frame(width: size.width, height: size.height)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    return renderer.cgImage ?? image
  }

  /// The lines, each followed by its screenshot (if any): as RTFD and HTML, the pictures in JPEG, and as plain text.
  nonisolated private static func richTranscript(texts: [String], shots: [CGImage?]) -> (rtfd: Data?, html: String, text: String, files: [URL]?) {
    let rich = NSMutableAttributedString()
    var html = "<meta charset=\"utf-8\"><div style=\"font-family: -apple-system, Helvetica, sans-serif\">"
    let font = NSFont.systemFont(ofSize: 13)
    func escape(_ s: String) -> String {
      s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
    // (The files in a folder of their own, the last copy's taken away: what's pasted is read from them then.)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Opticon Transcript", isDirectory: true)
    try? FileManager.default.removeItem(at: folder)
    let wrote = (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil
    var listed: [String] = [], pictures: [URL] = []
    for (i, text) in texts.enumerated() {
      rich.append(NSAttributedString(string: text + "\n", attributes: [.font: font]))
      html += "<p>\(escape(text))</p>"
      listed.append(text)
      guard i < shots.count, let shot = shots[i],
            let jpeg = NSBitmapImageRep(cgImage: shot).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
      else { continue }
      let name = String(format: "Screen %02d.jpg", pictures.count + 1)
      let url = folder.appendingPathComponent(name)
      if wrote, (try? jpeg.write(to: url)) != nil {
        pictures.append(url)
        listed.append("[\(name)]")
      }
      let file = FileWrapper(regularFileWithContents: jpeg)
      file.preferredFilename = name
      let attachment = NSTextAttachment(fileWrapper: file)
      // (Shown at half its pixels: a Retina screen's points.)
      attachment.bounds = CGRect(x: 0, y: 0, width: CGFloat(shot.width) / 2, height: CGFloat(shot.height) / 2)
      rich.append(NSAttributedString(attachment: attachment))
      rich.append(NSAttributedString(string: "\n\n", attributes: [.font: font]))
      html += "<p><img src=\"data:image/jpeg;base64,\(jpeg.base64EncodedString())\" width=\"\(shot.width / 2)\" height=\"\(shot.height / 2)\"></p>"
    }
    html += "</div>"
    let transcript = folder.appendingPathComponent("Transcript.txt")
    let files = wrote && !pictures.isEmpty && (try? (listed.joined(separator: "\n") + "\n").write(to: transcript, atomically: true, encoding: .utf8)) != nil
      ? [transcript] + pictures : nil
    return (rich.rtfd(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]), html, texts.joined(separator: "\n"), files)
  }

  /// Names the speaker of these caption rows (the user's name: ground truth; nil removes it). Other
  /// lines of the same voice then suggest it.
  func nameSpeaker(_ name: String?, rows: [Int64]) {
    let name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
    let given = name?.isEmpty == false ? name : nil
    let rowSet = Set(rows)
    dayCaptions = dayCaptions.map { c in
      guard c.rowIDs.contains(where: rowSet.contains) else { return c }
      var c = c
      c.speakerName = given
      c.speakerNameSource = given == nil ? nil : .user
      return c
    }
    let db = database
    DispatchQueue.global(qos: .userInitiated).async { db?.setSpeakerName(given, source: .user, rows: rows) }
  }

  /// Asks an agent to clean up these lines' text and name their speakers (Refine Transcript).
  func refineTranscript(_ lines: [Caption]) {
    TranscriptRefinements.shared.refine(lines, storage: folder, database: database)
  }

  /// The day's captions read again (an agent stored refined text or names, or more was just said and
  /// transcribed): the loaded range only.
  func reloadCaptions() {
    guard let db = database, let range = captionRange else { return }
    Task {
      // (The same day, with more said: everyone keeps the color they have.)
      let shown = speakerSlots
      let (captions, slots, meetings) = await Task.detached(priority: .userInitiated) {
        let captions = Caption.markingMusic(db.captions(from: range.lo, to: range.hi), sounds: db.sounds(from: range.lo, to: range.hi))
        return (captions, Caption.speakerSlots(captions, slots: CaptionText.speakerColors.count, keeping: shown),
                db.meetings(from: range.lo, to: range.hi))
      }.value
      guard captionRange?.lo == range.lo else { return }
      dayMeetings = meetings
      dayCaptions = captions
      speakerSlots = slots
    }
  }

  /// More speech was transcribed and stored: an open transcript takes the new lines in, if they're in
  /// the day it has loaded.
  func captionsAdded() {
    guard transcriptTime != nil, let range = captionRange else { return }
    let now = Date().timeIntervalSince1970
    if now >= range.lo, now < range.hi + 60 { reloadCaptions() }
  }

  /// A transcript in a window of its own (outside Playback): no recordings are loaded, just the day's
  /// captions around `time`, which keep coming in as more is said.
  private(set) var isStandalone = false
  /// Opened as the live transcript (Open Live Transcript): it goes on taking what's said, from its transcript's first
  /// line on, however long the pauses (which would otherwise start another transcript, the window stuck on this one).
  var followsLive = false {
    didSet { mergedTranscript = nil }
  }
  /// Opens the transcript shown in a window of its own (set by Playback; nil in that window).
  var popOutTranscript: ((TimeInterval) -> Void)?

  func loadStandaloneTranscript(around time: TimeInterval) {
    isStandalone = true
    loadTranscriptDay(around: time)
  }

  private var transcriptLoadGeneration = 0

  private func loadTranscriptDay(around time: TimeInterval) {
    transcriptLoadGeneration += 1
    let generation = transcriptLoadGeneration
    guard let db = database else { return }
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: time))
    let lo = day.timeIntervalSince1970, hi = (Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)).timeIntervalSince1970
    captionRange = (lo, hi)
    dayCaptions = []
    dayMeetings = []
    Task {
      let (captions, slots, named, meetings) = await Task.detached(priority: .userInitiated) {
        let captions = Caption.markingMusic(db.captions(from: lo, to: hi), sounds: db.sounds(from: lo, to: hi))
        let named = VoiceProfiles(db.namedCaptions(from: lo - PlaybackModel.voiceMemory, to: lo)
                                  + db.namedCaptions(from: hi, to: hi + PlaybackModel.voiceMemory))
        return (captions, Caption.speakerSlots(captions, slots: CaptionText.speakerColors.count), named,
                db.meetings(from: lo, to: hi))
      }.value
      guard transcriptLoadGeneration == generation, isStandalone || transcriptTime == time,
        captionRange?.lo == lo, database === db else { return }
      namedVoices = named
      dayMeetings = meetings
      dayCaptions = captions
      speakerSlots = slots
      transcriptTime = time
    }
  }
  /// How far from the day shown named voices count (their names suggested for the same voice), either way.
  nonisolated static let voiceMemory: TimeInterval = 14 * 86_400

  /// The time range `dayCaptions` was read for.
  private var captionRange: (lo: TimeInterval, hi: TimeInterval)?

  func selectAllTranscript() { transcriptSelection = Set(transcriptLines.map(\.id)) }
  /// Where the user dragged the search bar, from its usual place. The model is made fresh each time
  /// Playback opens, so the bar always starts back in its usual place.
  @Published var searchOffset: CGSize = .zero

  /// What's being said right now and not stored yet (`LiveCaptions`), while a transcript is open.
  @Published var liveCaptions: [Caption] = [] {
    didSet { mergedTranscript = nil }
  }

  /// The day's lines, and after them what's being said right now: the live lines not yet covered by
  /// stored ones of their source (a finished chunk's lines take the place of its live ones).
  private var captionsWithLive: [Caption] {
    guard !liveCaptions.isEmpty, let range = captionRange else { return dayCaptions }
    var stored: [Caption.Source: TimeInterval] = [:]
    for c in dayCaptions { stored[c.source] = max(stored[c.source] ?? 0, c.end) }
    let fresh = liveCaptions.filter { $0.start >= range.lo && $0.start < range.hi && $0.start >= (stored[$0.source] ?? 0) - 0.3 }
    return fresh.isEmpty ? dayCaptions : (dayCaptions + fresh).sorted { $0.start < $1.start }
  }

  /// The transcript around `time`: the meeting it's in, or else the stretch of speech with no long gap.
  func transcriptAround(_ time: TimeInterval) -> Transcripts.Transcript? {
    Transcripts.around(time, lines: captionsWithLive, meetings: dayMeetings)
  }

  /// The lines of the transcript around `time`.
  func transcript(around time: TimeInterval) -> [Caption] { transcriptAround(time)?.lines ?? [] }

  /// What was being said around the frame shown: lines overlapping the time since the previous
  /// capture (frames are seconds apart, so a line said in between still shows), newest last.
  var captionsNow: [Caption] {
    guard var t = currentTime?.timeIntervalSince1970 else { return [] }
    // A search result that's something said, just picked: the line that matched. (The frame it's shown
    // with is the first one captured after it began, which can be seconds later, when the next thing is
    // already being said.)
    if let i = selectedHit, hits.indices.contains(i), hits[i].fromCaption, abs(hits[i].time - t) < 0.05 {
      t = hits[i].start + 0.25
    }
    // Consecutive lines by one speaker read as one (their name once), as in the transcript.
    return Caption.mergedBySpeaker(Array(dayCaptions.filter { $0.end >= t - 2.5 && $0.start <= t + 0.5 }.suffix(2)))
  }

  /// Bookmarks on the frame shown.
  var bookmarksOnFrame: [TextDatabase.Bookmark] {
    guard frames.indices.contains(position) else { return [] }
    let ref = frames[position]
    let path = relativePaths.indices.contains(ref.segment) ? relativePaths[ref.segment] : ""
    return dayBookmarks.filter { $0.segmentPath == path && abs($0.time - ref.time) < 0.05 }
  }

  /// Regions bookmarked on the frame shown (outlined on it).
  var bookmarkRegionsOnFrame: [CGRect] { bookmarksOnFrame.map(\.region) }

  /// A bookmark's note is being typed in: Playback's own keys stand aside.
  var editingBookmarkNote = false

  /// Sets the note on a bookmark (typed beside its region): here at once, in the index in the background.
  func setBookmarkNote(id: Int64, note: String) {
    if let i = dayBookmarks.firstIndex(where: { $0.id == id }) {
      let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
      dayBookmarks[i].note = trimmed.isEmpty ? nil : trimmed
    }
    guard let db = database else { return }
    Task.detached(priority: .utility) { db.setBookmarkNote(id: id, note: note) }
  }

  /// Before the first recording: where Playback is in the history of everything (a position on
  /// `CosmicPrologue`'s axis), or nil while showing recordings. Scrolling back past the first frame
  /// goes here; scrolling forward past its end comes back to the first frame.
  @Published private(set) var prologue: Double? {
    didSet {
      // Into or out of the history: search what's there instead (and drop a range from the other side).
      if (oldValue == nil) != (prologue == nil) {
        if !query.isEmpty { scheduleSearch() }
        if prologue == nil { prologueClip = nil } else { clipRange = nil }
      }
    }
  }
  /// How much of the history the prologue's timeline shows (axis units across the screen).
  @Published var prologueSpan: Double = PlaybackModel.defaultPrologueSpan
  /// (Wide enough that a chapter is a fraction of the screen; scrolling at this zoom goes as far as it
  /// always has.)
  nonisolated static let defaultPrologueSpan: Double = 200

  func setPrologue(_ p: Double) {
    // A selection belongs to the moment it was drawn on.
    if selection != nil, p != prologue { selection = nil }
    defer { if p != lastHighlightedPrologue { refreshPrologueHighlights() } }
    if p > CosmicPrologue.end {
      guard !frames.isEmpty else { prologue = CosmicPrologue.end; return }
      prologue = nil
      // The very first recording (the window is moved there if it isn't on it).
      if let first = libraryFirst, !windowCovers(first) { seek(toTime: first) } else { seek(to: 0) }
    } else {
      prologue = max(0, p)
    }
  }

  /// Fully zoomed out, the timeline spans about a week of active time (the week up to the shown day).
  var maxTimelineSpan: TimeInterval {
    let cal = Calendar.current
    let day = cal.startOfDay(for: currentTime ?? Date())
    let week = (0..<7).compactMap { cal.date(byAdding: .day, value: -$0, to: day) }
      .reduce(0) { $0 + (dayActivity[$1] ?? 0) }
    return max(2 * Self.wideSpan, week * 1.1)
  }

  /// A trackpad pinch, as the total magnification so far: pinching in (negative) zooms the
  /// timeline out toward a week, pinching out zooms back in.
  func pinch(total: CGFloat, ended: Bool) {
    guard bookmarks == nil else { return }
    // (Not in the history before your recordings: its timeline keeps one zoom.)
    guard prologue == nil else { return }
    let base = pinchBase ?? timelineSpan
    pinchBase = ended ? nil : base
    setTimelineSpan(base * exp(-3 * Double(total)))
  }

  func setTimelineSpan(_ span: TimeInterval) {
    timelineSpan = min(max(span, 10 * 60), maxTimelineSpan)
    // Zoomed out far enough to need the neighboring days (or back in): load them.
    if Self.loadsWide(timelineSpan), !loadedRunsWide { refreshRuns() }
    // (Zoomed out, the window holds more either side: widened now, before scrolling reaches its edge.)
    keepWindowAround()
  }

  /// Recorded time per local day (keyed by the day's midnight), for the calendar's shading.
  @Published private(set) var dayActivity: [Date: TimeInterval] = [:]

  /// Works out `dayActivity` for every day there are recordings (in the background; the calendar's shading and the
  /// week's zoom fill in once it's there). Kept between opens: only from the last day counted on is read again, unless
  /// recordings were removed or added out of order since (then all of it).
  func refreshDayActivity() {
    guard let db = database else { return }
    let folder = self.folder
    Task { [weak self] in
      // (Read on a connection of its own: the first time it reads every frame's time, and the timeline mustn't wait.)
      let days = await Task.detached(priority: .utility) {
        Self.dayActivity(db: db, reading: TextDatabase.readOnly(folder: folder) ?? db)
      }.value
      guard let self else { return }
      let first = self.dayActivity.isEmpty
      self.openTiming?.mark("day activity")
      self.dayActivity = days
      // (The timeline's runs were loaded without knowing which days are recorded: again, reaching across gaps.)
      if first, !days.isEmpty { self.refreshRuns(force: true) }
    }
  }

  private struct ActivityKept {
    /// The index it's of (`TextDatabase.instance`: not its address, which a later one can have).
    let db: UUID
    let version: Int
    /// The start of the last day counted: it's counted again (more may have been recorded that day).
    let lastDay: TimeInterval
    let days: [Date: TimeInterval]
  }
  nonisolated private static let activityKept = OSAllocatedUnfairLock<ActivityKept?>(initialState: nil)

  /// `reading`: the connection to read on (the same index as `db`, which says whether what's kept is still right).
  nonisolated static func dayActivity(db: TextDatabase, reading: TextDatabase? = nil) -> [Date: TimeInterval] {
    let id = db.instance, version = db.structureVersion
    // What's kept is right up to the day of the earliest frame changed since (the frames inside inactive stretches are
    // taken out about every half hour, nearly always today's): only from there is it counted again, not from the
    // first frame, 2.7 million of them read, most of a second when they weren't in memory.
    var kept = activityKept.withLock { k in k.flatMap { $0.db == id ? $0 : nil } }
    if let k = kept, k.version != version {
      let changed = db.changedFrom(since: k.version)
      if changed == -.greatestFiniteMagnitude {
        kept = nil
      } else {
        // (A frame counts the time to the next, at most `activityCap`, and the very last 2 s: a change can change what
        // the frames up to that much before it count, and with the newest taken out, what the one left last counts.)
        let reach = min(changed - activityCap, (reading ?? db).lastFrameTime() ?? changed)
        let day = reach.isFinite
          ? Calendar.current.startOfDay(for: Date(timeIntervalSince1970: reach)).timeIntervalSince1970 : k.lastDay
        let from = min(k.lastDay, day)
        kept = ActivityKept(db: id, version: version, lastDay: from,
                            days: k.days.filter { $0.key.timeIntervalSince1970 < from })
      }
    }
    let times = (reading ?? db).frameTimes(since: kept?.lastDay ?? -Double.greatestFiniteMagnitude)
    var days = kept?.days ?? [:]
    for (day, seconds) in dailyActivity(times: times) { days[day] = seconds }
    let lastDay = times.last.map { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: $0)).timeIntervalSince1970 }
      ?? kept?.lastDay ?? -Double.greatestFiniteMagnitude
    activityKept.withLock { $0 = ActivityKept(db: id, version: version, lastDay: lastDay, days: days) }
    return days
  }

  /// Time covered by each day's frames: the gap to the next frame, capped so breaks and
  /// unrecorded stretches don't count.
  nonisolated static func dailyActivity(_ frames: [FrameRef]) -> [Date: TimeInterval] {
    dailyActivity(times: frames.map(\.time))
  }

  nonisolated static let activityCap: TimeInterval = 10

  nonisolated static func dailyActivity(times frames: [TimeInterval]) -> [Date: TimeInterval] {
    let cap = activityCap
    let cal = Calendar.current
    var out: [Date: TimeInterval] = [:]
    // The calendar is asked once per day, not once per frame (there can be millions).
    var day = Date.distantPast, dayStart = TimeInterval.infinity, dayEnd = -TimeInterval.infinity, total: TimeInterval = 0
    for (i, t) in frames.enumerated() {
      if t < dayStart || t >= dayEnd {
        if total > 0 { out[day, default: 0] += total }
        total = 0
        day = cal.startOfDay(for: Date(timeIntervalSince1970: t))
        dayStart = day.timeIntervalSince1970
        dayEnd = cal.date(byAdding: .day, value: 1, to: day)?.timeIntervalSince1970 ?? dayStart + 86400
      }
      total += i + 1 < frames.count ? min(cap, max(0, frames[i + 1] - t)) : 2
    }
    if total > 0 { out[day, default: 0] += total }
    return out
  }

  /// Goes to `day`, at the same time of day as the frame shown if that day has a frame near it
  /// (otherwise the nearest frame that day). Does nothing for a day with no recordings.
  func jump(toDay day: Date) {
    let cal = Calendar.current
    let start = cal.startOfDay(for: day)
    guard let end = cal.date(byAdding: .day, value: 1, to: start), dayActivity[start] != nil else { return }
    let timeOfDay = currentTime.map { $0.timeIntervalSince(cal.startOfDay(for: $0)) } ?? 12 * 3600
    seek(toTime: start.timeIntervalSince1970 + timeOfDay, within: start.timeIntervalSince1970...end.timeIntervalSince1970)
  }

  var currentTime: Date? {
    frames.indices.contains(position) ? Date(timeIntervalSince1970: frames[position].time) : nil
  }

  /// Shows the newest frame right away as Playback opens (the recorder still has it in memory), so
  /// there's something on screen, and under the pointer, before the recordings are even listed.
  func showWhileOpening(_ newest: CGImage) {
    guard image == nil, prologue == nil else { return }
    image = newest
    hasShownFrame = true
  }

  /// `startAt`: asked once the recordings are listed; the moment to open at instead of the newest frame.
  func load(folder: URL, startAt: () -> TimeInterval? = { nil }) async {
    self.folder = folder
    loading = true
    let slowTimer = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 400_000_000)
      if !Task.isCancelled, self?.loading == true, self?.image == nil { self?.loadingIsSlow = true }
    }
    defer { slowTimer.cancel() }
    guard let db = database else {
      loading = false
      loaded = true
      image = nil
      return
    }
    // Only the recordings around where it opens (the newest, or the moment asked for): not every frame there is.
    openTiming?.mark("load")
    // The window, and what opening needs before it, are read on a connection of their own: the app's shared one can
    // be busy with other reads for seconds (after a pause, opening waited 1.6 s behind them for three 2 ms queries),
    // and moving the window shouldn't wait behind the timeline's reads either.
    if windowReader == nil || timelineReader == nil {
      (windowReader, timelineReader) = await Task.detached(priority: .userInitiated) {
        (TextDatabase.readOnly(folder: folder), TextDatabase.readOnly(folder: folder))
      }.value
    }
    let windowDB = windowReader ?? db, span = timelineSpan
    let timing = openTiming
    let (first, last, displays) = await Task.detached(priority: .userInitiated) {
      let first = windowDB.firstFrameTime(), last = windowDB.lastFrameTime()
      timing?.mark("library's ends")
      return (first, last, windowDB.segmentDisplays())
    }.value
    openTiming?.mark("displays")
    libraryFirst = first
    libraryLast = last
    displayOfPath = Dictionary(displays.map { ($0.path, $0.uuid) }, uniquingKeysWith: { a, _ in a })
    for d in displays { if let n = d.name { displayNames[d.uuid] = n } }
    let start = startAt()
    // (Opening on the history before the recordings: the first recording comes next, so the window is there.)
    if let anchor = prologue != nil ? first : start ?? last {
      let (around, list) = await Task.detached(priority: .userInitiated) { () -> (ClosedRange<TimeInterval>, RecordingsList) in
        let around = Self.windowRange(around: anchor, span: span, in: windowDB)
        return (around, RecordingsLibrary.window(in: folder, db: windowDB, from: around.lowerBound, to: around.upperBound))
      }.value
      openTiming?.mark("window read (\(list.frames.count) frames)")
      applyWindow(list, covering: around)
    } else {
      applyWindow(RecordingsList(), covering: nil)
    }
    refreshDayActivity()
    let frs = frames
    loading = false
    if frs.isEmpty { image = nil }
    loaded = true
    if prologue == nil {
      seek(to: start.map(index(nearest:)) ?? max(0, frs.count - 1))
      // Scrolling done while it was opening counts from the newest frame.
      if let held = scrollBeforeLoaded {
        scrollBeforeLoaded = nil
        scroll(delta: held, precise: scrollBeforeLoadedPrecise)
      }
    } else if !frs.isEmpty {
      // Opening on the prologue: the first frame comes next.
      position = 0
      requestDecode(0)
    }
    // The timeline's runs, without waiting for the first frame to decode.
    refreshRuns()
    refreshSuggestions()
    openTiming?.mark("loaded")
    // (Listed again, e.g. after a delete: the other screens' frames are found again.)
    if !otherScreens.isEmpty { indexDisplayFrames() }
  }

  func seek(to index: Int) {
    guard !frames.isEmpty else { return }
    if prologue != nil { prologue = nil }
    let clamped = min(max(0, index), frames.count - 1)
    // A selection belongs to the frame it was drawn on.
    if clamped != position { selection = nil }
    position = clamped
    requestDecode(clamped)
    // (Now, not once the frame has decoded: scrolling into another day starts loading its runs at once.)
    refreshRuns()
    keepWindowAround()
  }

  func seek(toTime t: TimeInterval) {
    // Outside the window: move it there first (the frame shown stays until it's in).
    let t = withinRecordings(t)
    if windowRange != nil, !windowCovers(t) {
      moveWindow(to: t) { [weak self] in self?.seek(toTime: t) }
      return
    }
    guard !frames.isEmpty else { return }
    seek(to: index(nearest: t))
  }

  /// Seeks to the frame nearest `t` among those inside `range` (the day shown on the timeline);
  /// does nothing if that day has no frames, rather than jumping to another day.
  func seek(toTime t: TimeInterval, within range: ClosedRange<TimeInterval>) {
    if windowRange != nil, !(windowCovers(range.lowerBound) && windowCovers(range.upperBound)) {
      moveWindow(to: t) { [weak self] in
        guard let self, self.windowCovers(range.lowerBound), self.windowCovers(range.upperBound) else { return }
        self.seek(toTime: t, within: range)
      }
      return
    }
    guard !frames.isEmpty else { return }
    let lo = index(nearest: range.lowerBound), hi = index(nearest: range.upperBound)
    let inDay = (lo...hi).filter { range.contains(frames[$0].time) }
    guard let first = inDay.first, let last = inDay.last else { return }
    seek(to: min(max(index(nearest: t), first), last))
  }

  func index(nearest t: TimeInterval) -> Int {
    var lo = 0, hi = frames.count - 1
    while lo < hi {
      let mid = (lo + hi) / 2
      if frames[mid].time < t { lo = mid + 1 } else { hi = mid }
    }
    if lo > 0, abs(frames[lo - 1].time - t) < abs(frames[lo].time - t) { lo -= 1 }
    return lo
  }

  func step(_ delta: Int) {
    var target = position + delta
    // Not past the frames the window holds all of onto a long recording's few beyond them (days on, the days between
    // not there yet): at the edge until the window has moved, which it's already doing.
    if let held = heldFrames {
      if delta < 0, position >= held.lowerBound, target < held.lowerBound, held.lowerBound > 0 { target = held.lowerBound }
      if delta > 0, position <= held.upperBound, target > held.upperBound, held.upperBound < frames.count - 1 { target = held.upperBound }
    }
    seek(to: target)
  }

  // MARK: Moving the window

  /// How much either side of a moment the window holds.
  nonisolated static let windowPad: TimeInterval = 2 * 86_400
  /// Closer than this to the window's edge (where there are recordings beyond it), it's moved to be around the frame
  /// shown again.
  nonisolated static let windowMargin: TimeInterval = 18 * 3600

  nonisolated static func windowRange(around t: TimeInterval, span: TimeInterval = defaultTimelineSpan) -> ClosedRange<TimeInterval> {
    let pad = pad(span)
    return (t - pad)...(t + pad)
  }

  /// How much either side the window holds at a zoom (`timelineSpan`): zoomed out, scrolling covers more time, so
  /// three times what the timeline spans (at least `windowPad`).
  nonisolated static func pad(_ span: TimeInterval) -> TimeInterval { max(windowPad, 3 * span) }
  /// How near its edge the window is moved again: half of what it holds either side.
  nonisolated static func margin(_ span: TimeInterval) -> TimeInterval { max(windowMargin, pad(span) / 2) }
  /// And in frames: as many as a couple of seconds of fast scrolling go through at this zoom (zoomed out, a scroll goes
  /// through hundreds at a time). Where little was recorded, days of it can be a few frames, gone in one scroll.
  nonisolated static func frameMargin(_ span: TimeInterval) -> Int {
    let pointsPerFrame = 4 * min(1, defaultTimelineSpan / span)
    return Int(scrollAhead / pointsPerFrame)
  }
  /// How many points of scrolling the frame margin is (0 in tests of the window by days alone, on a few frames).
  nonisolated(unsafe) static var scrollAhead: Double = 2000

  /// The window around `t` as it's read: `windowPad` either side, and each end reaching on to the nearest frame beyond
  /// it, however far off (a gap of days with nothing recorded, or between this Mac's recordings and an imported
  /// library's): so the frame before the window's first (and after its last) is always in it, and going a frame at a
  /// time crosses any gap. (Only that frame's recording comes along: there's nothing else in a gap.)
  nonisolated static func windowRange(around t: TimeInterval, span: TimeInterval = defaultTimelineSpan,
                                       in db: TextDatabase) -> ClosedRange<TimeInterval> {
    let plain = windowRange(around: t, span: span)
    // (And a pad's worth of time on beyond that frame: across a gap, scrolling carries on while the next window is read.)
    let pad = pad(span)
    var before = db.lastFrameTime(before: plain.lowerBound).map { $0 - pad } ?? plain.lowerBound
    var after = db.firstFrameTime(after: plain.upperBound).map { $0 + pad } ?? plain.upperBound
    // (And twice the frame margin either side at least, however long ago that reaches: the margin's worth of scrolling
    // after it's moved, before it's moved again.)
    let frames = 2 * frameMargin(span)
    if frames > 0 {
      before = min(before, db.frameTime(frames, before: t) ?? db.firstFrameTime() ?? before)
      after = max(after, db.frameTime(frames, after: t) ?? db.lastFrameTime() ?? after)
    }
    return min(plain.lowerBound, before)...max(plain.upperBound, after)
  }

  /// Whether the window holds every frame at `t` (all of them between its ends).
  func windowCovers(_ t: TimeInterval) -> Bool { windowRange?.contains(t) ?? false }

  /// Puts in a window's recordings, keeping what the frame-numbered state pointed at (the frame shown, the one being
  /// decoded, the picture's, the trail's) on the same frames.
  private func applyWindow(_ list: RecordingsList, covering range: ClosedRange<TimeInterval>?) {
    // (Each by its recording and frame number, and time to find it again quickly.)
    func key(_ i: Int?) -> (url: URL, index: Int, time: TimeInterval)? {
      guard let i, frames.indices.contains(i), segments.indices.contains(frames[i].segment) else { return nil }
      return (segments[frames[i].segment].url, frames[i].index, frames[i].time)
    }
    let current = key(position), shown = key(imagePosition), trail = key(mouseTrailPosition), pending = key(pendingPosition)
    segments = list.segments
    frames = list.frames
    segmentSizes = list.sizes
    relativePaths = list.segments.map { RecordingEditor.relativePath($0.url, in: folder) }
    segmentByPath = Dictionary(relativePaths.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
    segmentDisplay = relativePaths.map { displayOfPath[$0] }
    windowRange = range
    windowGeneration += 1
    func find(_ k: (url: URL, index: Int, time: TimeInterval)?) -> Int? {
      guard let k, !frames.isEmpty else { return nil }
      let near = index(nearest: k.time)
      // (Frames at the same time on two displays sit side by side: look a little either way.)
      for i in max(0, near - 8)...min(frames.count - 1, near + 8)
      where frames[i].index == k.index && segments[frames[i].segment].url == k.url { return i }
      return nil
    }
    let wasPosition = position
    if let current { position = find(current) ?? index(nearest: current.time) }
    imagePosition = find(shown)
    mouseTrailPosition = find(trail)
    if pending != nil { pendingPosition = find(pending) }
    copyWhenShown = nil
    if !otherScreens.isEmpty { indexDisplayFrames() }
    if position != wasPosition { refreshRuns() }
    // (A decode under way when the window changed is ignored when it's done: ask again for the frame shown.)
    if prologue == nil, frames.indices.contains(position), imagePosition != position { requestDecode(position) }
  }

  /// Moves the window to be around `t` (reading its recordings in the background), then runs `then`. A newer move
  /// replaces one still under way.
  private func moveWindow(to t: TimeInterval, then: (@MainActor () -> Void)? = nil) {
    guard let db = windowReader ?? database else { return }
    windowTask?.cancel()
    windowTarget = t
    let folder = self.folder, span = timelineSpan
    windowTask = Task { [weak self] in
      let (around, list) = await Task.detached(priority: .userInitiated) { () -> (ClosedRange<TimeInterval>, RecordingsList) in
        let around = Self.windowRange(around: t, span: span, in: db)
        return (around, RecordingsLibrary.window(in: folder, db: db, from: around.lowerBound, to: around.upperBound))
      }.value
      guard let self, !Task.isCancelled else { return }
      self.applyWindow(list, covering: around)
      self.windowTarget = nil
      self.windowTask = nil
      then?()
    }
  }

  /// Near the window's edge, with recordings beyond it: move it to be around the frame shown, in the background.
  private func keepWindowAround() {
    guard windowTask == nil, let r = windowRange, frames.indices.contains(position), let held = heldFrames else { return }
    let t = frames[position].time
    let first = frames[held.lowerBound].time, last = frames[held.upperBound].time
    let moreBefore = (libraryFirst ?? r.lowerBound) < r.lowerBound, moreAfter = (libraryLast ?? r.upperBound) > r.upperBound
    let margin = Self.margin(timelineSpan), frameMargin = Self.frameMargin(timelineSpan)
    // (How near the first and last frames it holds all of, not its ends: those can be far into a gap with nothing in
    // it. In time and in frames.)
    if (moreBefore && (position < held.lowerBound || t - first < margin || position - held.lowerBound < frameMargin))
      || (moreAfter && (position > held.upperBound || last - t < margin || held.upperBound - position < frameMargin)) {
      moveWindow(to: t)
    }
  }

  /// The frames the window holds every one of (those between its ends), by index. Before and after them it can have a
  /// few more: those of a recording reaching in from beyond its ends (one that went on for days, the Mac asleep in
  /// between), without the other recordings' frames from those days.
  var heldFrames: ClosedRange<Int>? {
    guard let r = windowRange, !frames.isEmpty else { return frames.isEmpty ? nil : 0...(frames.count - 1) }
    let moreBefore = (libraryFirst ?? r.lowerBound) < r.lowerBound, moreAfter = (libraryLast ?? r.upperBound) > r.upperBound
    let lo = moreBefore ? Self.firstIndex(in: frames) { $0 >= r.lowerBound } : 0
    let hi = moreAfter ? Self.firstIndex(in: frames) { $0 > r.upperBound } - 1 : frames.count - 1
    return lo <= hi ? lo...hi : nil
  }

  /// Whether a recording's file is there (one in the window is; others are looked at once and remembered): search
  /// results from recordings whose file is gone aren't shown.
  func recordingExists(_ path: String) -> Bool {
    if segmentByPath[path] != nil { return true }
    if let known = recordingsSeen[path] { return known }
    let there = FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path)
    recordingsSeen[path] = there
    return there
  }

  /// Whether the frame shown is the very first or last of all the recordings (not just of the window).
  private var atLibraryStart: Bool {
    position == 0 && (libraryFirst.map { f in frames.first.map { $0.time <= f } ?? true } ?? true)
  }

  /// Positive delta moves back in time.
  func scroll(delta: CGFloat, precise: Bool) {
    // Still opening (the recordings aren't listed yet): hold the scrolling until they are. Taken now,
    // with no frames, a swipe back would count as going past the first one, into the history before
    // the recordings, and Playback would open at the beginning instead of the newest frame.
    if !loaded, prologue == nil {
      scrollBeforeLoaded = (scrollBeforeLoaded ?? 0) + delta
      scrollBeforeLoadedPrecise = precise
      return
    }
    if let p = prologue {
      scrollAccumulator = 0
      // Zoomed out, each point of scrolling covers proportionally more history.
      setPrologue(p - Double(delta) * (precise ? 0.02 : 0.6) * prologueSpan / Self.defaultPrologueSpan)
      return
    }
    // Back past the first frame of all (or with nothing recorded yet): into the prologue. (At the window's first frame
    // with more before it, the window is already on its way there.)
    if delta > 0, frames.isEmpty || atLibraryStart {
      scrollAccumulator += delta
      if scrollAccumulator > (precise ? 24 : 3) {
        scrollAccumulator = 0
        setPrologue(CosmicPrologue.end)
      }
      return
    }
    // Zoomed out, each point of scrolling covers proportionally more frames.
    let zoom = CGFloat(min(1, Self.defaultTimelineSpan / timelineSpan))
    let pointsPerFrame: CGFloat = (precise ? 4 : 0.5) * zoom
    scrollAccumulator += delta
    let steps = Int(scrollAccumulator / pointsPerFrame)
    guard steps != 0 else { return }
    scrollAccumulator -= CGFloat(steps) * pointsPerFrame
    step(-steps)
  }

  /// Decodes the frame at `index` (or, if more requests come in meanwhile, only the latest of them). The
  /// request is recorded before the decode loop runs, so one made just after another (opening Playback at
  /// a bookmark: the newest frame, then the bookmark's) is never lost to the earlier one.
  private func invalidateDecode() {
    decodeGeneration += 1
    pendingPosition = nil
    decoding = false
    decodeStarted = nil
    copyWhenShown = nil
  }

  private func requestDecode(_ index: Int) {
    pendingPosition = index
    // One decode loop at a time; one stuck on a frame for over 4 s is replaced (its result is ignored).
    if decoding, let started = decodeStarted, Date().timeIntervalSince(started) < 4 { return }
    if decoding, decodeStarted == nil { return }  // started, not yet on a frame
    decodeGeneration += 1
    let generation = decodeGeneration
    decoding = true
    decodeStarted = nil
    Task {
      while generation == decodeGeneration, let t = pendingPosition {
        pendingPosition = nil
        guard frames.indices.contains(t) else { continue }
        let ref = frames[t]
        // (The segment as listed now: the list can be replaced, by a delete, while the frame is decoded.)
        guard segments.indices.contains(ref.segment) else { continue }
        let seg = segments[ref.segment]
        decodeStarted = Date()
        var decoded = await decoder.image(segment: seg, index: ref.index)
        if decoded == nil, generation == decodeGeneration {
          // The file may have been replaced while open, or the frame's time rounds just past it: read it
          // afresh, allowing a frame either side.
          decoder.forget(seg.url)
          decoded = await decoder.image(segment: seg, index: ref.index, exact: false)
          if decoded == nil { NSLog("Opticon: couldn't decode frame \(ref.index) of \(seg.url.path)") }
        }
        guard generation == decodeGeneration else { return }
        // Only show it if it's still the frame wanted (not when another request came in meanwhile, and
        // not one from a list of recordings that has been replaced since).
        if let img = decoded, t == position, frames.indices.contains(t), frames[t].time == ref.time,
          segments.indices.contains(ref.segment), segments[ref.segment].url == seg.url {
          image = img
          if !hasShownFrame {
            openTiming?.mark("first frame")
            // Faded in by the view (opacity only, scoped there), not withAnimation, which would
            // also animate any layout change in the same update.
            hasShownFrame = true
            loadingIsSlow = false
          }
          imagePosition = t
          // (A copy asked for while this frame was still on its way.)
          if let copy = copyWhenShown, copy.position == t { copyWhenShown = nil; copy.run() } else { copyWhenShown = nil }
          refreshTrail()
          refreshOverlay()
          refreshRuns()
        }
      }
      if generation == decodeGeneration {
        decoding = false
        decodeStarted = nil
      }
    }
  }

  // MARK: Search

  private func scheduleSearch() {
    searchTask?.cancel()
    let q = query.trimmingCharacters(in: .whitespaces)
    // Single letters match nearly everything: wait for something more specific.
    // The two are searched apart: in the history before your recordings, only the history (by the history's
    // own page, which has all of it in memory); in the recordings, only the recordings.
    guard !q.isEmpty, !queryWraps, TextDatabase.isSearchable(q), prologue == nil, let db = database else {
      let inHistory = prologue != nil && !queryWraps && TextDatabase.isSearchable(q)
      if !inHistory { hits = [] }  // (in the history, the last results stay up until the new ones are in)
      matchRanges = []
      makeRoom(forMatches: [], in: .zero)
      selectedHit = nil
      searching = false
      noMatches = false
      refreshOverlay()
      guard inHistory else { return }
      searchTask = Task { [weak self] in
        let found = await PrologueWebPage.shared.search(q)
        guard let self, !Task.isCancelled, self.prologue != nil, self.query.trimmingCharacters(in: .whitespaces) == q else { return }
        self.hits = found
        self.selectedHit = nil
        self.refreshOverlay()
      }
      return
    }
    searching = true
    searchTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 220_000_000)
      if Task.isCancelled { return }
      // (Given up as soon as the next keystroke replaces it, so searches don't queue up behind each other.)
      let flag = SearchCancellation()
      // Shows results (keeping the same one selected if it's still there: they can land after ↑/↓ was pressed).
      let show: @MainActor ([TextDatabase.SearchHit], [ClosedRange<TimeInterval>], Bool) -> Void = { [weak self] h, t, final in
        guard let self, !flag.isCancelled, self.query.trimmingCharacters(in: .whitespaces) == q, self.prologue == nil else { return }
        let previous = self.selectedHit.flatMap { self.hits.indices.contains($0) ? self.hits[$0].id : nil }
        // (Agents' answers, reports and monitors, and named transcripts, first, newest first.)
        let found = h.filter { $0.fromCaption || $0.item != nil || self.recordingExists($0.segmentPath) }
        self.hits = (Self.taskHits(q) + found.filter { $0.item != nil }).sorted { $0.time > $1.time } + found.filter { $0.item == nil }
        self.matchRanges = t
        self.selectedHit = previous.flatMap { id in self.hits.firstIndex { $0.id == id } }
        if final { self.searching = false }
        if !self.hits.isEmpty || final { self.noMatches = self.hits.isEmpty }
        self.refreshOverlay()
      }
      // What the recent recordings turn up is shown at once; the rest of the history follows.
      let whole = SearchCancellation()  // (set once the whole answer is in: a late early one isn't shown over it)
      let (h, t) = await withTaskCancellationHandler {
        await Task.detached(priority: .userInitiated) {
          db.searchAll(q, cancelled: { flag.isCancelled }, early: { recent in
            Task { @MainActor in if !whole.isCancelled { show(recent.hits, recent.ranges, false) } }
          })
        }.value
      } onCancel: { flag.cancel() }
      guard !Task.isCancelled else { return }
      whole.cancel()
      show(h, t, true)
    }
  }

  /// Agents' answers, reports and monitors whose title or text has every word of `q`, newest first. (Not ones asked in
  /// the history before the recordings, which stay there, nor Refine Transcript's: their transcripts are found.)
  static func taskHits(_ q: String) -> [TextDatabase.SearchHit] {
    let terms = TextDatabase.queryTerms(q)
    return AgentRunner.shared.tasks.reversed().compactMap { task in
      guard task.prologue == nil, task.transcript == nil, task.state == .done || task.monitor != nil else { return nil }
      let id = task.id.string, at = task.asked.timeIntervalSince1970
      let item: TextDatabase.SearchHit.Item = task.monitor != nil ? .monitor(id) : task.report != nil ? .report(id) : .answer(id)
      return TextDatabase.namedHit(title: task.monitor?.title ?? task.prompt, text: task.answer?.plainText ?? "", terms: terms,
                                   start: at, end: at, item: { _ in item })
    }
  }

  /// Picks a result: Playback shows its moment, or for something with a name of its own its day. `opening` (it was
  /// clicked, or Return was pressed on it): what it is opens too: a transcript (a line said, or a named one), an
  /// agent's answer unfolded, a report (what it points at), a monitor's record. Moving onto it with ↑/↓ doesn't.
  func selectHit(_ i: Int, opening: Bool = false) {
    guard hits.indices.contains(i) else { return }
    selectedHit = i
    let hit = hits[i]
    if let item = hit.item {
      if case .monitor = item {} else { seek(toTime: hit.start) }
      if opening { open(item, at: hit.start) }
      return
    }
    if let p = hit.prologue {
      setPrologue(p)
      return
    }
    if hit.fromCaption {
      if opening { openTranscript(at: hit.start) } else { seek(toTime: hit.time) }
      if hit.segmentPath.isEmpty { invalidateDecode(); image = nil; imagePosition = nil }
      return
    }
    seek(toTime: hit.bookmarkTime ?? hit.time)
  }

  /// Whether a result has something to open beyond its moment (`selectHit(opening:)`).
  private func opens(_ hit: TextDatabase.SearchHit) -> Bool { hit.item != nil || hit.fromCaption }

  private func open(_ item: TextDatabase.SearchHit.Item, at time: TimeInterval) {
    func task(_ id: String) -> AgentTask? { AgentRunner.shared.tasks.first { $0.id.string == id } }
    switch item {
    case .transcript(let summary):
      openTranscript(at: time)
      if summary { transcriptTab = .summary }
    case .answer(let id):
      // (On its day, where a folded answer shows.)
      if let t = task(id) { withAnimation(AgentTaskCard.spring) { t.collapsed = false } }
    case .report(let id):
      if let url = task(id)?.report { ReportRow.open(url, model: self) }
    case .monitor(let id):
      if let t = task(id) { withAnimation(.easeOut(duration: 0.2)) { monitorShown = t } }
    }
  }

  /// Return in search: picks the first result if none is picked yet; otherwise opens the one picked, if it's
  /// something to open (moving between results is ↑/↓).
  func submitSearch() {
    if let i = selectedHit {
      if hits.indices.contains(i), opens(hits[i]) { selectHit(i, opening: true) }
      return
    }
    guard !hits.isEmpty else { return }
    selectHit(0)
  }

  /// Return in search: with a result highlighted, opens it if it's something to open (a transcript, an answer, a
  /// report…), and puts the results away (keeping the query); otherwise asks the agent picked next to the search bar,
  /// if one is installed (not while filtering bookmarks), or else picks the first result.
  func submitSearchOrAsk() {
    if let i = selectedHit {
      if hits.indices.contains(i), opens(hits[i]) { selectHit(i, opening: true) }
      resultsDismissed = true
      return
    }
    if !askAgent() { submitSearch() }
  }

  /// Runs the query through the agent (Claude Code or Codex); its progress and answer show next to the
  /// search bar.
  @discardableResult
  func askAgent() -> Bool {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let runner = AgentRunner.shared
    guard bookmarks == nil, !q.isEmpty, runner.activeAgent != nil else { return false }
    let selected = prologue == nil ? AgentPrompt.Selected(region: selection, range: clipRange) : .init()
    runner.submit(q, storage: folder, viewing: viewedTime, selected: selected, history: historyContext)
    query = ""  // sent: the bar is ready for the next search or question
    return true
  }

  /// In the history before the recordings: where, and what's shown there (for the agent).
  private var historyContext: (position: Double, description: String)? {
    guard let p = prologue else { return nil }
    let (i, _) = CosmicPrologue.locate(min(p, CosmicPrologue.end - 0.001))
    guard CosmicPrologue.chapters.indices.contains(i) else { return nil }
    let chapter = CosmicPrologue.chapters[i]
    var text = "\(CosmicPrologue.yearText(at: p, epochDate: Date())), in the chapter “\(chapter.title)”"
    if !chapter.events.isEmpty {
      let (k, _) = CosmicPrologue.event(in: i, at: p)
      if chapter.events.indices.contains(k) { text += ", at the event “\(chapter.events[k].when): \(chapter.events[k].text)”" }
    }
    return (p, text)
  }

  // MARK: Suggested actions

  /// A question offered as a pill above the empty search bar, asked of the agent when clicked.
  struct SuggestedAction: Identifiable, Equatable {
    /// Also what marks it handled, so it isn't offered again (per meeting, per day, per week).
    let id: String
    let title: String
    let prompt: String
  }

  /// At most this many pills at a time, most specific first.
  static let maxSuggestions = 2

  /// What's offered now: a recent meeting's transcript, Friday afternoon's weekly time report, an
  /// evening's day summary. Refreshed when Playback opens.
  @Published private(set) var suggestions: [SuggestedAction] = []

  static let meetingLookback: TimeInterval = 6 * 3600
  private static let handledKey = "handledSuggestions"

  private static var handled: [String] { UserDefaults.standard.stringArray(forKey: handledKey) ?? [] }

  func refreshSuggestions() {
    guard Settings.shared.suggestedActions else { return setSuggestions([]) }
    let now = Date()
    let recordedToday = dayActivity[Calendar.current.startOfDay(for: now)].map { $0 > 15 * 60 } ?? false
    let timed = Self.timedSuggestions(now: now, recordedToday: recordedToday)
    let s = Settings.shared
    // Meetings only with captions on: that's what a transcript comes from.
    guard s.captureAudio || s.captureMeetingAudio, let db = database else { return setSuggestions(timed) }
    let since = now.timeIntervalSince1970 - Self.meetingLookback
    setSuggestions(timed)
    Task {
      let meeting = await Task.detached(priority: .utility) { db.recentMeeting(since: since) }.value
      self.setSuggestions((meeting.map { [Self.meetingSuggestion($0, now: now)] } ?? []) + timed)
    }
  }

  private func setSuggestions(_ list: [SuggestedAction]) {
    let handled = Set(Self.handled)
    suggestions = Array(list.filter { !handled.contains($0.id) }.prefix(Self.maxSuggestions))
  }

  /// The pills are on screen (an agent to ask, nothing typed, not in bookmarks).
  var suggestionsShown: Bool {
    !suggestions.isEmpty && query.isEmpty && bookmarks == nil && AgentRunner.shared.activeAgent != nil
  }

  /// Shows given suggestions (screenshots and tests).
  func showSuggestionsForPreview(_ list: [SuggestedAction]) { suggestions = list }

  /// Asks the agent, and doesn't offer this one again.
  func runSuggestion(_ action: SuggestedAction) {
    AgentRunner.shared.submit(action.prompt, storage: folder, viewing: viewedTime, history: historyContext)
    UserDefaults.standard.set(Array((Self.handled + [action.id]).suffix(100)), forKey: Self.handledKey)
    withAnimation(.easeOut(duration: 0.2)) { suggestions.removeAll { $0.id == action.id } }
  }

  /// Friday from noon: the week's time report. Other evenings from 5 PM, after a day with some
  /// recording: a summary of the day.
  nonisolated static func timedSuggestions(now: Date, recordedToday: Bool, calendar: Calendar = .current) -> [SuggestedAction] {
    let weekday = calendar.component(.weekday, from: now)  // 1 = Sunday … 6 = Friday
    let hour = calendar.component(.hour, from: now)
    let day = DateFormatter()
    day.dateFormat = "yyyy-MM-dd"
    day.calendar = calendar
    day.timeZone = calendar.timeZone
    if weekday == 6, hour >= 12 {
      let week = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
      return [SuggestedAction(
        id: "week-\(week.yearForWeekOfYear ?? 0)-\(week.weekOfYear ?? 0)", title: "Weekly time report",
        prompt: "Give me a time report for this week (Monday until now): hours per app and per website as bar "
          + "charts, how it compares with last week, and the main things I worked on each day.")]
    }
    if weekday != 6, hour >= 17, recordedToday {
      return [SuggestedAction(
        id: "day-\(day.string(from: now))", title: "Summarize my day",
        prompt: "Summarize my day: what I worked on and when, time per app as a chart, and the highlights "
          + "(decisions, things I read or wrote, anything left unfinished).")]
    }
    return []
  }

  nonisolated static func meetingSuggestion(_ m: MeetingDetector.Sighting, now: Date = Date()) -> SuggestedAction {
    SuggestedAction(id: "meeting-\(Int(m.start))", title: "Transcribe recent \(m.app) meeting",
                    prompt: meetingPrompt(m, now: now))
  }

  nonisolated static func meetingPrompt(_ m: MeetingDetector.Sighting, now: Date = Date()) -> String {
    let start = Date(timeIntervalSince1970: m.start), end = Date(timeIntervalSince1970: m.end)
    let day = DateFormatter(), time = TimeFormat.minutes
    day.dateFormat = "MMM d"
    let when = (Calendar.current.isDate(start, inSameDayAs: now) ? "today" : "on " + day.string(from: start))
      + ", \(time.string(from: start))–\(time.string(from: end))"
    return "Transcribe my recent \(m.app) meeting (\(when)): the transcript with who said what. I'm the microphone; "
      + "tell the others apart by their voices (speaker embeddings), then name them from the call window in the frames "
      + "(name tiles, who's highlighted while speaking), other text on screen and what's said, and say how sure you are. "
      + "Then a short summary and action items by person."
  }

  private let thumbnailDecoder = FrameDecoder()

  /// The frame nearest `time` (cropped to `region`, normalized top-left, if given), scaled down for a thumbnail.
  func thumbnail(at time: TimeInterval, region: CGRect?) async -> CGImage? {
    let maxPixels: CGFloat = 720
    let decoded: CGImage?
    if frames.isEmpty || !windowCovers(time) {
      // No recordings loaded (a transcript in its own window), or not that moment's: the frame is looked up in the index.
      guard let db = database else { return nil }
      let folder = folder
      guard let found = await Task.detached(priority: .userInitiated, operation: { db.nearestFrame(to: time) }).value else { return nil }
      let url = folder.appendingPathComponent(found.path)
      var image = await thumbnailDecoder.image(url: url, index: found.index)
      // (Its reader may have been opened when the file, still being written, was shorter.)
      if image == nil { thumbnailDecoder.forget(url); image = await thumbnailDecoder.image(url: url, index: found.index) }
      decoded = image
    } else {
      let ref = frames[index(nearest: time)]
      guard segments.indices.contains(ref.segment) else { return nil }
      let seg = segments[ref.segment]
      var image = await thumbnailDecoder.image(segment: seg, index: ref.index)
      if image == nil {
        thumbnailDecoder.forget(seg.url)
        image = await thumbnailDecoder.image(segment: seg, index: ref.index)
      }
      decoded = image
    }
    guard let full = decoded else { return nil }
    // (Cropped and scaled off the main thread: a full frame resampled there is a hitch, and a summary
    // shows several at once.)
    return await Task.detached(priority: .userInitiated) {
      Self.scaledDown(full, region: region, maxPixels: maxPixels)
    }.value
  }

  /// A preview of the moment with what the mouse did in the seconds before it (the transcript window's): the picture
  /// scaled down, the full frame's size (the trail is in its pixels), the trail's events, and when the frame shown was
  /// captured. The newest moments are in the video still being written: its reader is opened again in case the file
  /// has grown since, and if the frame still can't be read (not written out yet, the last half-minute or so), the
  /// newest frame before it that can be is shown.
  /// `maxPixels`: the picture's longest side, at most.
  /// `span`: a transcript line's (someone talking): the trail is the mouse over all of it, and the seconds before it
  /// (`MouseTrail.reach`, fading in); `solidFrom` is where the line starts, in the trail's milliseconds from the frame.
  /// Without one, the seconds before the frame.
  /// `early`: the frame nearest the time couldn't be read yet (not written out), so an earlier one is shown: worth
  /// asking again in a moment.
  func preview(at time: TimeInterval, maxPixels: CGFloat = 720, span: ClosedRange<TimeInterval>? = nil) async
    -> (image: CGImage, frameSize: CGSize, trail: [InputRecorder.StoredEvent], frameTime: TimeInterval, solidFrom: Int?,
        early: Bool)?
  {
    guard let db = database else { return nil }
    // The frames to try, newest first: the one nearest the time, then the ones before it.
    var candidates: [(path: String, index: Int, time: TimeInterval)] = []
    if frames.isEmpty || !windowCovers(time) {
      guard let found = await Task.detached(priority: .userInitiated, operation: { db.nearestFrame(to: time) }).value else { return nil }
      candidates = [found]
    } else {
      var i = index(nearest: time)
      while i >= 0, candidates.count < 40 {
        let ref = frames[i]
        if relativePaths.indices.contains(ref.segment) { candidates.append((relativePaths[ref.segment], ref.index, ref.time)) }
        i -= 1
      }
    }
    var reopened = Set<String>()
    var tries = 0
    while tries < 40 {
      let frame: (path: String, index: Int, time: TimeInterval)
      if tries < candidates.count {
        frame = candidates[tries]
      } else if frames.isEmpty || !windowCovers(time), let last = candidates.last,
        let earlier = await Task.detached(priority: .userInitiated, operation: { db.nearestFrame(to: last.time, beforeOnly: true) }).value {
        candidates.append(earlier)
        frame = earlier
      } else {
        return nil
      }
      tries += 1
      let url = folder.appendingPathComponent(frame.path)
      var decoded = await thumbnailDecoder.image(url: url, index: frame.index)
      if decoded == nil, !reopened.contains(frame.path) {
        // (The reader may have been opened when the file was shorter.)
        reopened.insert(frame.path)
        thumbnailDecoder.forget(url)
        decoded = await thumbnailDecoder.image(url: url, index: frame.index)
      }
      guard let full = decoded else { continue }
      let early = frame.time < candidates[0].time
      return await Task.detached(priority: .userInitiated) {
        let parts = span.map { s in
          db.inputSpan(segmentPath: frame.path, frameIndex: frame.index, from: s.lowerBound - MouseTrail.reach, to: s.upperBound)
        } ?? db.inputBefore(segmentPath: frame.path, frameIndex: frame.index, reach: MouseTrail.reach)
        var trail = parts.flatMap { part in
          InputRecorder.stored(part.json).map { e in
            var e = e
            e.ms += part.offset
            return e
          }
        }.sorted { $0.ms < $1.ms }
        var solidFrom: Int?
        if let span {
          // (Milliseconds from the frame; the frames read reach a little past the line's end.)
          let lo = Int(((span.lowerBound - MouseTrail.reach - frame.time) * 1000).rounded(.down))
          let hi = Int(((span.upperBound - frame.time) * 1000).rounded(.up))
          trail = trail.filter { $0.ms >= lo && $0.ms <= hi }
          solidFrom = Int(((span.lowerBound - frame.time) * 1000).rounded())
        }
        return (Self.scaledDown(full, region: nil, maxPixels: maxPixels), CGSize(width: full.width, height: full.height), trail,
                frame.time, solidFrom, early)
      }.value
    }
    return nil
  }

  nonisolated private static func scaledDown(_ full: CGImage, region: CGRect?, maxPixels: CGFloat) -> CGImage {
    var img = full
    if let r = region { img = full.cropping(toNormalized: r) ?? full }
    let scale = min(1, maxPixels / CGFloat(max(img.width, img.height)))
    guard scale < 1 else { return img }
    let w = max(1, Int(CGFloat(img.width) * scale)), h = max(1, Int(CGFloat(img.height) * scale))
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return img }
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage() ?? img
  }

  /// The next older match (↑), or newer with `backwards` (↓); ↓ from the newest (next to the field)
  /// un-highlights it, so Return asks the agent again.
  func nextHit(backwards: Bool = false) {
    guard !hits.isEmpty else { return }
    resultsDismissed = false
    guard let cur = selectedHit else {
      if !backwards { selectHit(0) }
      return
    }
    if backwards {
      if cur == 0 { selectedHit = nil } else { selectHit(cur - 1) }
    } else {
      selectHit(min(hits.count - 1, cur + 1))
    }
  }

  /// Makes Playback the key window again (set by the controller): after a text field elsewhere in it
  /// (naming a speaker) goes away, keys must still come here.
  var makeKey: (() -> Void)?

  func reclaimFocus() {
    makeKey?()
    focusSearch()
  }

  func focusSearch() {
    // The search bar isn't on screen while it's tucked into the nub: bring it back first
    // (its field takes focus when it appears).
    if chromeCollapsed {
      selection = nil
      setChromeCollapsed(false)
    }
    focusSearchToken += 1
  }

  /// Loads the current frame's app/window/URL and the boxes of words matching the query.
  /// Loads the mouse's trail for the frame shown (one query: its input and that of the frames on its display in the
  /// seconds before it). On its own, as soon as the frame is shown, so it isn't held up by, or dropped with, the
  /// rest of the frame's details when frames go by quickly (playing, scrubbing).
  private func refreshTrail() {
    trailTask?.cancel()
    guard let db = database, frames.indices.contains(position), relativePaths.indices.contains(frames[position].segment) else {
      mouseTrail = []
      mouseTrailPosition = nil
      return
    }
    let pos = position, path = relativePaths[frames[position].segment], index = frames[position].index
    trailTask = Task { [weak self] in
      // (While scrolling, only where it stops: a query a frame, gone by, would hold up what the next one needs.)
      try? await Task.sleep(nanoseconds: 40_000_000)
      guard !Task.isCancelled else { return }
      let trail = await Task.detached(priority: .userInitiated) {
        db.inputBefore(segmentPath: path, frameIndex: index, reach: MouseTrail.reach).flatMap { part in
          InputRecorder.stored(part.json).map { e in
            var e = e
            e.ms += part.offset
            return e
          }
        }.sorted { $0.ms < $1.ms }
      }.value
      guard let self, !Task.isCancelled else { return }
      self.mouseTrail = trail
      self.mouseTrailPosition = pos
    }
  }

  private func refreshOverlay() {
    overlayTask?.cancel()
    guard let db = database, frames.indices.contains(position) else {
      highlights = []
      context = nil
      pageLink = nil
      debugBoxes = []
      debugInfo = []
      return
    }
    let ref = frames[position]
    let path = relativePaths[ref.segment]
    let terms = TextDatabase.queryTerms(query)
    let pos = position
    let frameImage = image
    let debug = debugOverlay
    overlayTask = Task { [weak self] in
      // Database lookups are quick; do them first so the app/URL chip updates right away.
      let (ctx, lines, awaits, link, debugBoxes, debugInfo) = await Task.detached(priority: .userInitiated) {
        () -> (AppContext?, [TextDatabase.TextBox], Bool, (rect: CGRect, url: URL)?, [TextDatabase.TextBox], [(key: String, value: String)]) in
        let ctx = db.context(segmentPath: path, frameIndex: ref.index)
        let page = ctx?.url.flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0 : nil }
        // The text is needed for search matches, finding the page's address on the frame, and the debug view.
        let boxes = terms.isEmpty && page == nil && !debug ? [] : db.boxes(segmentPath: path, frameIndex: ref.index)
        let awaits = db.awaitsFullRead(segmentPath: path, frameIndex: ref.index) ?? false
        let link = page.flatMap { url in
          // The browser's window: the front one, or (when that's a strip, like a download bar) the nearest full-size one.
          let window = ctx?.windowFrame.flatMap { $0.height > 0.3 ? $0 : nil }
            ?? db.nearestLargeWindow(segmentPath: path, frameIndex: ref.index)
          return PageLink.find(in: boxes, url: url.absoluteString, rough: awaits, window: window).map { (rect: $0, url: url) }
        }
        var info: [(key: String, value: String)] = []
        if debug {
          info = db.frameDebugInfo(segmentPath: path, frameIndex: ref.index)
          if let c = ctx {
            info += [("app", [c.app, c.bundleID.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")),
                     ("title", c.window ?? "—"), ("url", c.url ?? "—"), ("document", c.document ?? "—")]
            info += c.windows.enumerated().map { (key: $0.offset == 0 ? "visible" : "", value: $0.element.app + ($0.element.title.map { ": \($0)" } ?? "")) }
          }
          info.append(("address", link.flatMap { l in boxes.first { $0.rect == l.rect }?.text } ?? "not found on the frame"))
        }
        let input = debug ? db.frameInput(segmentPath: path, frameIndex: ref.index).map(InputRecorder.stored) ?? [] : []
        if debug, !input.isEmpty {
          let clicks = input.filter { $0.kind == .down }.count, scrolls = input.filter { $0.kind == .scroll }.count
          let span = Double((input.map(\.ms).max() ?? 0) - (input.map(\.ms).min() ?? 0)) / 1000
          info.append(("mouse", "\(input.count) events over \(String(format: "%.1f", span))s · \(clicks) click\(clicks == 1 ? "" : "s") · \(scrolls) scroll\(scrolls == 1 ? "" : "s")"))
        }
        return (ctx, terms.isEmpty ? [] : boxes, awaits, link, debug ? boxes : [], info)
      }.value
      guard let self, !Task.isCancelled, self.position == pos else { return }
      self.context = ctx
      self.pageLink = link
      self.debugBoxes = debugBoxes
      self.debugInfo = debugInfo
      self.frameAwaitsFullRead = awaits
      guard !terms.isEmpty else {
        self.highlights = []
        return
      }
      // The lines with matches on this frame were read before (typing more of the query, the results
      // coming in): the exact boxes at once, so they don't jump to rough ones and back.
      let frameKey = "\(path)#\(ref.index)"
      if let exact = await Task.detached(priority: .userInitiated, operation: {
        HighlightLocator.locateIfRead(lines: lines, terms: terms, frame: frameKey)
      }).value {
        guard !Task.isCancelled, self.position == pos else { return }
        self.highlights = exact
        return
      }
      // Rough boxes immediately, exact ones once scrubbing pauses.
      self.highlights = PlaybackModel.matchRects(lines, terms: terms)
      guard let frameImage else { return }
      try? await Task.sleep(nanoseconds: 150_000_000)
      guard !Task.isCancelled, self.position == pos else { return }
      let exact = await VisionWorker.shared.run(key: "highlight") {
        HighlightLocator.locate(in: frameImage, lines: lines, terms: terms, frame: frameKey)
      }
      guard let exact, !Task.isCancelled, self.position == pos else { return }
      self.highlights = exact
    }
  }

  /// Approximates each match's rect inside its OCR line by character position.
  /// (Which words: `MatchWords.ranges`. `near` nil: decided from these lines.)
  nonisolated static func matchRects(_ boxes: [TextDatabase.TextBox], terms: [String], near: Int? = nil) -> [CGRect] {
    let near = near ?? MatchWords.near(for: boxes.map(\.text), terms: terms)
    var out: [CGRect] = []
    for b in boxes {
      let n = max(1, b.text.count)
      for r in MatchWords.ranges(in: b.text, terms: terms, near: near) {
        let start = b.text.distance(from: b.text.startIndex, to: r.lowerBound)
        let len = b.text.distance(from: r.lowerBound, to: r.upperBound)
        out.append(CGRect(x: b.rect.minX + b.rect.width * CGFloat(start) / CGFloat(n),
                          y: b.rect.minY,
                          width: b.rect.width * CGFloat(len) / CGFloat(n),
                          height: b.rect.height))
      }
    }
    return out
  }

  // MARK: Copy from a selection

  /// Which frame `image` shows. It lags `position` while the next frame decodes (or if decoding
  /// it failed); copying and bookmarking only use it when they match.
  private var imagePosition: Int?
  /// The frame the picture shown is of.
  var imageShownPosition: Int? { imagePosition }
  private var currentImage: CGImage? {
    if prologue != nil { return prologueImage() }
    return imagePosition == position ? image : nil
  }

  /// The size the history's scene is drawn at (the screen), for copying from it.
  var prologueSceneSize: CGSize = .zero

  /// Search matches on the history's scene (normalized, top-left), found by its page in what it has drawn
  /// once it stops moving: the same yellow boxes as on a recording.
  @Published private(set) var prologueHighlights: [CGRect] = []
  private var prologueHighlightTask: Task<Void, Never>?
  private var lastHighlightedPrologue: Double?

  func refreshPrologueHighlights() {
    prologueHighlightTask?.cancel()
    prologueHighlights = []
    lastHighlightedPrologue = prologue
    let terms = TextDatabase.queryTerms(query)
    guard let p = prologue, !terms.isEmpty, TextDatabase.isSearchable(query) else { return }
    let q = query
    prologueHighlightTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 300_000_000)
      guard let self, !Task.isCancelled, self.prologue == p, self.query == q else { return }
      PrologueWebPage.shared.show(p)
      let found = await PrologueWebPage.shared.highlights(q)
      guard !Task.isCancelled, self.prologue == p, self.query == q else { return }
      self.prologueHighlights = found
    }
  }

  /// The history's scene at the moment shown, at the screen's resolution, for copying a selection from (as
  /// an image, or its text read off it like a recording's): a picture of its page, taken when a selection is
  /// drawn (`takeProloguePicture`), since taking one takes a moment.
  private func prologueImage() -> CGImage? {
    guard let p = prologue, let shot = prologuePicture, shot.position == p else { return nil }
    return shot.image
  }
  private var prologuePicture: (position: Double, image: CGImage)?
  private var prologuePictureTask: Task<Void, Never>?
  /// A copy of the selection to make once the frame at `position` has been decoded and is showing.
  private var copyWhenShown: (position: Int, run: @MainActor () -> Void)?
  /// The moment a picture is being taken of, if one is.
  private var prologuePicturePending: Double?

  /// Takes the picture `prologueImage` hands out, of the history as it's showing.
  func takeProloguePicture() {
    guard let p = prologue, prologuePicture?.position != p, prologuePicturePending != p else { return }
    prologuePictureTask?.cancel()
    prologuePicturePending = p
    prologuePictureTask = Task { [weak self] in
      defer { if let self, self.prologuePicturePending == p { self.prologuePicturePending = nil } }
      PrologueWebPage.shared.show(p)
      let image = await PrologueWebPage.shared.snapshot(scale: PlaybackController.screen?.backingScaleFactor ?? 2)
      guard let self, !Task.isCancelled, let image, self.prologue == p else { return }
      self.prologuePicture = (p, image)
    }
  }

  /// In the history, the picture a copy is made from may still be on its way (it's asked for when the
  /// selection is drawn, and a quick ⌘C gets there first): true if so, and `then` runs once it has come.
  private func awaitingProloguePicture(_ then: @escaping @MainActor () -> Void) -> Bool {
    // (A recording's frame that's still being decoded: the copy is made when it shows.)
    if prologue == nil, currentImage == nil, selection != nil, frames.indices.contains(position) {
      copyWhenShown = (position, then)
      return true
    }
    guard let p = prologue, prologueImage() == nil else { return false }
    takeProloguePicture()
    let task = prologuePictureTask
    Task { [weak self] in
      await task?.value
      guard let self, self.prologue == p else { return }
      guard self.prologueImage() != nil else { NSSound.beep(); return }
      then()
    }
    return true
  }

  /// The size the history's scene is drawn at: as on screen, or the screen's before it has been shown.
  private var prologueRenderSize: CGSize {
    prologueSceneSize.width > 0 ? prologueSceneSize : (PlaybackController.screen?.frame.size ?? CGSize(width: 1440, height: 900))
  }

  /// The moment of the recordings being looked at, for a question to an agent (none in the history).
  private var viewedTime: Date? { prologue == nil ? currentTime : nil }

  /// The selected part of the current frame at full recorded resolution.
  func selectedImage() -> CGImage? {
    selection.flatMap { croppedImage($0) }
  }

  /// A region (normalized) of the current frame at full recorded resolution.
  private func croppedImage(_ sel: CGRect) -> CGImage? {
    currentImage?.cropping(toNormalized: sel)
  }

  /// Puts an image on the clipboard.
  private func copyToClipboard(_ image: CGImage) {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let png = rep.representation(using: .png, properties: [:]) else { return }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setData(png, forType: .png)
    pb.setData(rep.tiffRepresentation, forType: .tiff)  // for apps that only paste TIFF
  }

  func copySelectionAsImage() {
    if awaitingProloguePicture({ [weak self] in self?.copySelectionAsImage() }) { return }
    guard let cropped = selectedImage() else { return }
    if bookmarkCopies { addBookmark(kind: .image) }
    // Close first so it feels instant; encoding the PNG is quick but needn't hold the UI.
    dismiss?()
    copyToClipboard(cropped)
  }

  /// Closes Playback immediately and puts a *promise* of the text on the clipboard: reading it
  /// takes a moment, and a paste made before it's ready waits for it instead of getting stale
  /// clipboard contents. Beeps if the selection turns out to contain no text.
  func copySelectionAsText() {
    if awaitingProloguePicture({ [weak self] in self?.copySelectionAsText() }) { return }
    guard let img = currentImage, let sel = selection else {
      NSSound.beep()  // the frame shown isn't decoded yet
      return
    }
    let bookmarkID = bookmarkCopies ? addBookmark(kind: .text, readText: false) : nil
    let db = database
    dismiss?()
    TextClipboardPromise.copy {
      let text = SelectionText.read(img, region: sel)
      if let bookmarkID, !text.isEmpty { db?.setBookmarkText(id: bookmarkID, text: text) }
      return text
    }
  }

  /// Copies a bookmarked region of this frame as an image. It's a bookmark already, so no new
  /// one is made; Playback closes like any other copy.
  func copyBookmarkedRegionAsImage(_ region: CGRect) {
    guard let cropped = croppedImage(region) else {
      NSSound.beep()
      return
    }
    dismiss?()
    copyToClipboard(cropped)
  }

  /// Copies the text in a bookmarked region of this frame.
  func copyBookmarkedRegionAsText(_ region: CGRect) {
    guard let img = currentImage else {
      NSSound.beep()
      return
    }
    dismiss?()
    TextClipboardPromise.copy { SelectionText.read(img, region: region) }
  }

  /// Deletes the bookmark of `region` on this frame (from its toolbar): gone from the frame and the
  /// timeline at once, and from the index in the background. Playback stays open.
  func deleteBookmarkedRegion(_ region: CGRect) {
    guard frames.indices.contains(position), let db = database else { return }
    let ref = frames[position]
    let path = relativePaths.indices.contains(ref.segment) ? relativePaths[ref.segment] : ""
    let gone = dayBookmarks.filter { $0.segmentPath == path && abs($0.time - ref.time) < 0.05 && $0.region == region }
    guard !gone.isEmpty else { return }
    let ids = gone.map(\.id)
    dayBookmarks.removeAll { ids.contains($0.id) }
    showFeedback("Bookmark deleted")
    // (Off the main thread: the index may be busy with a long write. The timeline's marks are read again after.)
    Task {
      await Task.detached(priority: .userInitiated) { for id in ids { db.deleteBookmark(id: id) } }.value
      self.refreshRuns(force: true)
    }
  }

  /// The one bookmarked region ⌘C / ⇧⌘C act on: only when nothing is selected and the frame has
  /// exactly one bookmark (with several it would be a guess).
  var shortcutBookmarkRegion: CGRect? {
    guard selection == nil else { return nil }
    let regions = bookmarkRegionsOnFrame
    return regions.count == 1 ? regions[0] : nil
  }

  /// Bookmarks the selected region of this frame; Playback stays open.
  func bookmarkSelection() {
    guard selection != nil, addBookmark(kind: .bookmark) != nil else { return }
    selection = nil
    showFeedback("Bookmarked")
  }

  /// Saves the selection as a bookmark and (unless the caller will) reads its text in the background.
  @discardableResult
  private func addBookmark(kind: TextDatabase.Bookmark.Kind, readText: Bool = true) -> Int64? {
    guard prologue == nil, let db = database, let sel = selection, frames.indices.contains(position) else { return nil }
    let ref = frames[position]
    guard let id = db.addBookmark(segmentPath: relativePaths[ref.segment], time: ref.time, region: sel, kind: kind) else { return nil }
    if readText, let img = currentImage {
      // On the UI Vision queue (never the shared pool); a unique key so it's never skipped.
      Task {
        let text = await VisionWorker.shared.run(key: "bookmark-\(id)", timeout: 30) { SelectionText.read(img, region: sel) } ?? ""
        // (Not from the main thread: the write waits its turn behind the indexer's.)
        if !text.isEmpty { await Task.detached(priority: .utility) { db.setBookmarkText(id: id, text: text) }.value }
      }
    }
    refreshRuns(force: true)
    return id
  }

  /// Jumps to a bookmark and shows its region selected.
  func show(bookmarkAt time: TimeInterval, region: CGRect) {
    seek(toTime: time)
    selection = region
    selectionCorner = .bottomRight
  }

  /// Goes to a moment, selecting `region` if given.
  func show(moment time: TimeInterval, region: CGRect?) {
    // (From a transcript in its own window: Playback opens there.)
    if let openMoment { return openMoment(time, region) }
    if let region { show(bookmarkAt: time, region: region) } else { seek(toTime: time) }
  }
  /// Opens Playback at a moment, for a model that isn't Playback's own (the transcript window's).
  var openMoment: ((TimeInterval, CGRect?) -> Void)?

  // MARK: Video clips

  /// A stretch of time picked on the timeline (shift-click or shift-drag), to save or copy as video.
  @Published var clipRange: ClosedRange<TimeInterval>? {
    didSet {
      if clipRange != oldValue {
        loadClipEdges()
        countClipOutsideWindow()
      }
    }
  }
  /// How many frames a range reaching outside the window has (counted in the index; 0 until then).
  @Published private(set) var clipFramesOutside: (range: ClosedRange<TimeInterval>, count: Int)?
  private var clipCountTask: Task<Void, Never>?

  private func countClipOutsideWindow() {
    clipCountTask?.cancel()
    guard let r = clipRange, !(windowCovers(r.lowerBound) && windowCovers(r.upperBound)), let db = database else { return }
    clipCountTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 60_000_000)
      guard !Task.isCancelled else { return }
      let n = await Task.detached(priority: .userInitiated) { db.frameCount(from: r.lowerBound, to: r.upperBound) }.value
      guard let self, !Task.isCancelled, self.clipRange == r else { return }
      self.clipFramesOutside = (r, n)
    }
  }
  /// The first and last frames inside the range (time and picture), shown at the range's ends on the timeline.
  @Published private(set) var clipEdges: [(time: TimeInterval, image: CGImage?)] = []
  private var clipEdgesTask: Task<Void, Never>?

  /// What the delete card opens set to: the range picked on the timeline, if there is one; else the
  /// few minutes before (and `around` seconds after) the frame shown.
  func rangeToDelete(before: TimeInterval? = nil, around: TimeInterval = 0) -> ClosedRange<Date>? {
    if let r = clipRange { return Date(timeIntervalSince1970: r.lowerBound)...Date(timeIntervalSince1970: r.upperBound) }
    return currentTime.map { $0.addingTimeInterval(-(before ?? around))...$0.addingTimeInterval(around) }
  }

  /// `t`, kept between the first and the last recorded frame: a range's ends don't go past the timeline's.
  func withinRecordings(_ t: TimeInterval) -> TimeInterval {
    guard let first = libraryFirst ?? frames.first?.time, let last = libraryLast ?? frames.last?.time else { return t }
    return min(max(t, first), last)
  }

  private func loadClipEdges() {
    loadEdges(of: clipRange, task: \.clipEdgesTask, into: \.clipEdges)
  }

  /// The same for the range about to be deleted (its ends can be dragged on the timeline too).
  @Published private(set) var deleteEdges: [(time: TimeInterval, image: CGImage?)] = []
  private var deleteEdgesTask: Task<Void, Never>?

  private func loadDeleteEdges() {
    loadEdges(of: pendingDeleteRange.map { $0.lowerBound.timeIntervalSince1970...$0.upperBound.timeIntervalSince1970 },
              task: \.deleteEdgesTask, into: \.deleteEdges)
  }

  private typealias RangeEdges = [(time: TimeInterval, image: CGImage?)]

  private func loadEdges(of range: ClosedRange<TimeInterval>?, task: ReferenceWritableKeyPath<PlaybackModel, Task<Void, Never>?>,
                         into edges: ReferenceWritableKeyPath<PlaybackModel, RangeEdges>) {
    self[keyPath: task]?.cancel()
    guard let r = range else {
      self[keyPath: edges] = []
      return
    }
    // Frames are sorted by time: binary search for the first inside and the first after.
    func firstIndex(_ pred: (TimeInterval) -> Bool) -> Int {
      var lo = 0, hi = frames.count
      while lo < hi {
        let mid = (lo + hi) / 2
        if pred(frames[mid].time) { hi = mid } else { lo = mid + 1 }
      }
      return lo
    }
    // (Ends outside the window: their frames are looked up in the index, and their pictures read from the files.)
    if !(windowCovers(r.lowerBound) && windowCovers(r.upperBound)), let db = database {
      let folder = self.folder
      self[keyPath: task] = Task { [weak self] in
        try? await Task.sleep(nanoseconds: 60_000_000)
        guard let self, !Task.isCancelled else { return }
        let ends = await Task.detached(priority: .userInitiated) { () -> [(path: String, index: Int, time: TimeInterval)] in
          let first = db.firstFrameTime(after: r.lowerBound - 0.001).flatMap { $0 <= r.upperBound ? $0 : nil }
          let last = db.lastFrameTime(before: r.upperBound + 0.001).flatMap { $0 >= r.lowerBound ? $0 : nil }
          let times = first.flatMap { f in last.map { [f, $0] } } ?? [db.nearestFrame(to: r.lowerBound)?.time].compactMap { $0 }
          return times.compactMap { db.nearestFrame(to: $0) }
        }.value
        guard !Task.isCancelled else { return }
        let shown = self[keyPath: edges]
        self[keyPath: edges] = ends.enumerated().map { i, f in (f.time, shown.indices.contains(i) ? shown[i].image : nil) }
        var out: RangeEdges = []
        for f in ends.count == 1 ? [ends[0], ends[0]] : ends {
          out.append((f.time, await self.decoder.image(url: folder.appendingPathComponent(f.path), index: f.index)))
        }
        if !Task.isCancelled { self[keyPath: edges] = out }
      }
      return
    }
    var a = firstIndex { $0 >= r.lowerBound }, b = firstIndex { $0 > r.upperBound } - 1
    guard !frames.isEmpty else {
      self[keyPath: edges] = []
      return
    }
    // (No frame inside, as while an end is dragged across a gap: the nearest one, so the labels stay to drag.)
    if a > b {
      a = min(max(a, 0), frames.count - 1)
      b = a
    }
    let refs = [frames[a], frames[b]]
    let targets: [(segment: Segment, index: Int, time: TimeInterval)] = refs.compactMap { f in
      guard segments.indices.contains(f.segment) else { return nil }
      return (segments[f.segment], f.index, f.time)
    }
    // Times right away; pictures once the range stops changing for a moment (dragging).
    let shown = self[keyPath: edges]
    self[keyPath: edges] = refs.enumerated().map { i, f in (f.time, shown.indices.contains(i) ? shown[i].image : nil) }
    self[keyPath: task] = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 60_000_000)
      guard let self, !Task.isCancelled else { return }
      var out: RangeEdges = []
      for t in targets {
        let img = await self.decoder.image(segment: t.segment, index: t.index)
        out.append((t.time, img))
      }
      if !Task.isCancelled { self[keyPath: edges] = out }
    }
  }
  @Published private(set) var exportingClip = false

  /// A stretch of the history picked on its timeline (shift-click or shift-drag), in its axis units.
  @Published var prologueClip: ClosedRange<Double>?
  /// A range is picked (of recordings or of the history), with video to save or copy.
  var hasClip: Bool { clipRange != nil || prologueClip != nil }

  /// A drag across the picture, from `a` to `b` (normalized): the selection so far. `bottom` is how far
  /// down the view it reaches: under the search bar and timeline pushes them out of the way.
  func dragSelection(from a: CGPoint, to b: CGPoint, bottom: CGFloat, viewHeight: CGFloat) {
    switch (b.x >= a.x, b.y >= a.y) {
    case (true, true): selectionCorner = .bottomRight
    case (false, true): selectionCorner = .bottomLeft
    case (true, false): selectionCorner = .topRight
    case (false, false): selectionCorner = .topLeft
    }
    selection = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    if bottom > viewHeight - Self.bottomChromeHeight { setChromeCollapsed(true) }
  }

  /// The drag ended: a tiny box (on a picture this size) is almost certainly an accident.
  func endDragSelection(pictureSize: CGSize) {
    if let s = selection, s.width * pictureSize.width < 6 || s.height * pictureSize.height < 6 { selection = nil }
    if selection != nil, prologue != nil { takeProloguePicture() }
  }

  /// Stops the delete under way: the recordings done by then stay deleted; the one being re-encoded is left as it was.
  func stopDeleting() {
    guard let deleteStop, excludeProgress != nil || deleteProgress != nil else { return }
    deleteStop.set()
    stoppingDelete = true
  }

  /// Puts the delete card away without deleting (or stops the delete under way).
  func cancelDelete() {
    if excludeProgress != nil || deleteProgress != nil { return stopDeleting() }
    deleting = false
    deletingOldest = false
    deletingTarget = nil
    pendingDeleteRange = nil
    pendingDeleteStretches = []
  }

  /// Esc: backs out of the topmost thing (the delete card, the transcript, bookmarks, an export, a
  /// selection, a clip range, the search), one per press. False when there's nothing left but to close
  /// Playback. From the search field, bookmarks' filter is cleared before leaving them.
  func escape(fromSearchField: Bool) -> Bool {
    if deleting {
      cancelDelete()
    } else if transcriptTime != nil {
      transcriptTime = nil
    } else if monitorShown != nil {
      monitorShown = nil
    } else if bookmarks != nil {
      if fromSearchField, !query.isEmpty { query = "" } else { toggleBookmarks() }
    } else if exportingClip {
      cancelClipExport()
    } else if selection != nil {
      selection = nil
    } else if hasClip {
      clearClip()
    } else if !query.isEmpty {
      query = ""
    } else {
      return false
    }
    return true
  }
  func clearClip() {
    clipRange = nil
    prologueClip = nil
  }

  var clipFrameCount: Int {
    if let r = prologueClip { return ClipExporter.historyFrameCount(r) }
    guard let r = clipRange else { return 0 }
    if windowCovers(r.lowerBound), windowCovers(r.upperBound) { return ClipExporter.frameCount(frames, in: r) }
    return clipFramesOutside.flatMap { $0.range == r ? $0.count : nil } ?? 0
  }

  /// "2:09:00 PM – 2:39:00 PM · 30 frames"; in the history "1844 – 1903 · 12 s"
  var clipSummary: String {
    if let r = prologueClip {
      let year = { CosmicPrologue.yearText(at: $0, epochDate: self.libraryFirst.map { Date(timeIntervalSince1970: $0) } ?? Date()) }
      return "\(year(r.lowerBound)) – \(year(r.upperBound)) · \(Int((Double(clipFrameCount) / Double(ClipExporter.historyFPS)).rounded())) s"
    }
    guard let r = clipRange else { return "" }
    let f = TimeFormat.seconds
    let n = clipFrameCount
    return "\(f.string(from: Date(timeIntervalSince1970: r.lowerBound))) – \(f.string(from: Date(timeIntervalSince1970: r.upperBound))) · \(n == 1 ? "1 frame" : "\(n) frames")"
  }

  /// Save the clip (cropped to the selection, if there is one) where the user picks.
  func saveClip() {
    guard hasClip, !exportingClip, clipFrameCount > 0 else { return }
    let crop = selection
    let range = clipRange, history = prologueClip
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.mpeg4Movie]
    panel.nameFieldStringValue = clipName + ".mp4"
    panel.canCreateDirectories = true
    // Above Playback, which covers the screen at screen-saver level.
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    panel.begin { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        guard let self else { return }
        self.clipExportIsCopy = false
        self.clipExport = Task { _ = await self.exportClip(range, history: history, crop: crop, to: url, copy: false) }
      }
    }
  }

  private var clipExport: Task<Void, Never>?
  private var clipExportIsCopy = false

  /// Stops the export in progress (Esc).
  func cancelClipExport() { clipExport?.cancel() }

  /// Playback is closing: a video being made for the clipboard is dropped (it would land there
  /// unannounced, whenever it finished, over whatever had been copied since). One being saved to a
  /// file carries on.
  func playbackClosing() {
    if clipExportIsCopy { clipExport?.cancel() }
  }

  /// Export the clip to a temporary file and put that file on the clipboard (paste into Finder,
  /// Messages, Slack…).
  func copyClip() {
    guard hasClip, !exportingClip, clipFrameCount > 0 else { return }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Opticon Clips", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent(clipName + ".mp4")
    let range = clipRange, history = prologueClip, crop = selection
    // Unlike other copies, Playback stays up until the video is made (it can take a while: the
    // progress shows by the buttons, and Esc cancels), then closes with it on the clipboard.
    clipExportIsCopy = true
    clipExport = Task {
      if await exportClip(range, history: history, crop: crop, to: url, copy: true) { dismiss?() }
    }
  }

  private var clipName: String {
    if let r = prologueClip {
      let year = { CosmicPrologue.yearText(at: $0, epochDate: Date()).replacingOccurrences(of: ",", with: "") }
      return "Opticon history \(year(r.lowerBound))–\(year(r.upperBound))"
    }
    return clipRange.map(ClipExporter.name(for:)) ?? "Opticon"
  }

  /// True if the video was made (and copied or saved).
  private func exportClip(_ range: ClosedRange<TimeInterval>?, history: ClosedRange<Double>?, crop: CGRect?, to url: URL, copy: Bool) async -> Bool {
    exportingClip = true
    showFeedback("Exporting video…", sticky: true)
    defer { exportingClip = false }
    do {
      if let history {
        // The history isn't recorded: each frame is drawn, the way it's shown.
        try await ClipExporter.exportHistory(history, size: prologueRenderSize, crop: crop, to: url) { [weak self] done in
          self?.showFeedback("Exporting video… \(Int(done * 100))%", sticky: true)
        }
      } else if let range {
        // (A range reaching outside the window: its recordings are read for it.)
        var list = RecordingsList(segments: segments, frames: frames, sizes: [])
        if !(windowCovers(range.lowerBound) && windowCovers(range.upperBound)), let db = database {
          let folder = self.folder
          list = await Task.detached(priority: .userInitiated) {
            RecordingsLibrary.window(in: folder, db: db, from: range.lowerBound, to: range.upperBound)
          }.value
        }
        try await ClipExporter.export(segments: list.segments, frames: list.frames, range: range, crop: crop, to: url) { [weak self] done in
          self?.showFeedback("Exporting video… \(Int(done * 100))%", sticky: true)
        }
      }
      try Task.checkCancellation()
      if copy {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
        showFeedback("Copied video")
      } else {
        showFeedback("Saved video")
      }
      return true
    } catch is CancellationError {
      try? FileManager.default.removeItem(at: url)
      showFeedback("Export cancelled")
    } catch {
      showFeedback(error.localizedDescription)
    }
    return false
  }

  private func showFeedback(_ msg: String, sticky: Bool = false) {
    feedbackTask?.cancel()
    copyFeedback = msg
    guard !sticky else { return }
    feedbackTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 1_400_000_000)
      if !Task.isCancelled { self?.copyFeedback = nil }
    }
  }

  // MARK: Deletion

  /// Video file size of each segment, for estimating what a delete frees.
  private var segmentSizes: [Int64] = []

  /// Roughly how much disk space deleting `range` frees: each segment's file size times the
  /// share of its frames in the range (frames differ in size, so this is an estimate).
  func bytesIn(_ range: ClosedRange<Date>) -> Int64 {
    let lo = range.lowerBound.timeIntervalSince1970, hi = range.upperBound.timeIntervalSince1970
    var total: Double = 0
    for (i, seg) in segments.enumerated() where i < segmentSizes.count {
      guard seg.end.timeIntervalSince1970 >= lo, seg.start.timeIntervalSince1970 <= hi, !seg.frameTimes.isEmpty else { continue }
      // (A segment wholly inside the range, which most are, needs no counting.)
      let inside = seg.start.timeIntervalSince1970 >= lo && seg.end.timeIntervalSince1970 <= hi
      let inRange = inside ? seg.frameTimes.count : seg.frameTimes.lazy.filter { $0 >= lo && $0 <= hi }.count
      total += Double(segmentSizes[i]) * Double(inRange) / Double(seg.frameTimes.count)
    }
    return Int64(total)
  }

  /// What deleting `range` removes, as the delete card shows it: frames and roughly how many bytes. Inside the window
  /// at once; otherwise once `estimate(_:)` has counted it in the index (nil until then).
  /// `coarse`: the whole recordings with a frame in it go (every frame of them, and their files).
  func deleteFigures(_ range: ClosedRange<Date>, coarse: Bool = false) -> (frames: Int, bytes: Int64)? {
    if windowCovers(range.lowerBound.timeIntervalSince1970), windowCovers(range.upperBound.timeIntervalSince1970) {
      return coarse ? wholeRecordings(in: range) : (framesIn(range), bytesIn(range))
    }
    return deleteEstimate.flatMap { $0.range == range ? (coarse ? $0.whole : ($0.frames, $0.bytes)) : nil }
  }

  /// The recordings with a frame in `range` (among those held): how many frames they have, and their files' size.
  func wholeRecordings(in range: ClosedRange<Date>) -> (frames: Int, bytes: Int64) {
    let lo = range.lowerBound.timeIntervalSince1970, hi = range.upperBound.timeIntervalSince1970
    var frames = 0, bytes: Int64 = 0
    for (i, seg) in segments.enumerated() where seg.frameTimes.contains(where: { $0 >= lo && $0 <= hi }) {
      frames += seg.frameTimes.count
      if i < segmentSizes.count { bytes += segmentSizes[i] }
    }
    return (frames, bytes)
  }

  @Published private(set) var deleteEstimate: (range: ClosedRange<Date>, frames: Int, bytes: Int64, whole: (frames: Int, bytes: Int64))?

  /// Counts a range reaching outside the window in the index (its frames, and its recordings' share of their files).
  func estimate(_ range: ClosedRange<Date>) async {
    let lo = range.lowerBound.timeIntervalSince1970, hi = range.upperBound.timeIntervalSince1970
    guard !(windowCovers(lo) && windowCovers(hi)), let db = database else { return }
    let folder = self.folder
    let figures = await Task.detached(priority: .userInitiated) { () -> (Int, Int64, (frames: Int, bytes: Int64)) in
      let shares = db.recordingShares(from: lo, to: hi)
      var sizes: [String: Int64] = [:]
      for dir in Set(shares.map { ($0.path as NSString).deletingLastPathComponent }) {
        let url = dir.isEmpty ? folder : folder.appendingPathComponent(dir, isDirectory: true)
        for f in (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey])) ?? [] {
          sizes[dir.isEmpty ? f.lastPathComponent : dir + "/" + f.lastPathComponent] = Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
      }
      let bytes = shares.reduce(0.0) { sum, s in sum + Double(sizes[s.path] ?? 0) * Double(s.inRange) / Double(max(1, s.total)) }
      let whole = (shares.reduce(0) { $0 + $1.total }, shares.reduce(Int64(0)) { $0 + (sizes[$1.path] ?? 0) })
      return (shares.reduce(0) { $0 + $1.inRange }, Int64(bytes), whole)
    }.value
    guard !Task.isCancelled else { return }
    deleteEstimate = (range, figures.0, figures.1, figures.2)
  }

  /// The time of the frame `offset` frames after the oldest, and how many frames there are (the delete card's
  /// "oldest recordings").
  func oldestFrames(share: Double) async -> (first: TimeInterval, end: TimeInterval?)? {
    guard let db = database, let first = libraryFirst else { return nil }
    return await Task.detached(priority: .userInitiated) { () -> (TimeInterval, TimeInterval?) in
      let total = db.frameCount(from: -Double.greatestFiniteMagnitude, to: Double.greatestFiniteMagnitude)
      let n = min(total, Int((share * Double(total)).rounded()))
      return (first, n == 0 ? nil : db.frameTime(atOffset: n - 1))
    }.value
  }

  /// When every frame was captured (for an app's or site's stretches among them); read from the index.
  func allFrameTimes() async -> [TimeInterval] {
    guard let db = database else { return [] }
    return await Task.detached(priority: .userInitiated) { db.frameTimes(since: -Double.greatestFiniteMagnitude) }.value
  }

  func framesIn(_ range: ClosedRange<Date>) -> Int {
    let lo = range.lowerBound.timeIntervalSince1970, hi = range.upperBound.timeIntervalSince1970
    // (Frames are in time order: two binary searches, not a pass over every frame.)
    return max(0, Self.firstIndex(in: frames) { $0 > hi } - Self.firstIndex(in: frames) { $0 >= lo })
  }

  /// The index of the first of `frames` (in time order) whose time passes `pred`; their count if none does.
  nonisolated static func firstIndex(in frames: [FrameRef], where pred: (TimeInterval) -> Bool) -> Int {
    var lo = 0, hi = frames.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if pred(frames[mid].time) { hi = mid } else { lo = mid + 1 }
    }
    return lo
  }

  // MARK: App runs

  /// Reloads the app/site runs when the shown day changes (or when forced, as inference fills in).
  func refreshRuns(force: Bool = false) {
    guard let db = timelineReader ?? database, let t = currentTime else { return }
    let cal = Calendar.current
    let start = cal.startOfDay(for: t)
    let end = cal.date(byAdding: .day, value: 1, to: start)!
    let dayKey = start.timeIntervalSince1970
    // Wide once zoomed out halfway to it, so the days are loading before they're on screen; and it
    // stays wide for the day (zooming back in needs nothing more).
    let wide = Self.loadsWide(timelineSpan) || (loadedRunsWide && loadedRunsDay == dayKey)
    guard force || loadedRunsDay != dayKey || loadedRunsWide != wide else { return }
    let wasWide = loadedRunsWide
    loadedRunsDay = dayKey
    loadedRunsWide = wide
    // As many recorded days either side as fill what the timeline can show (however far apart they are: across a
    // gap of weeks with nothing recorded, the recordings on its far side), from the per-day activity.
    let needed = wide ? maxTimelineSpan * 1.2 : 8 * 3600
    let reach = recordedDays(around: start, needed: needed)
    // (Loaded half as far again, so moving on a day or two still finds it all there.)
    let loadReach = recordedDays(around: start, needed: needed * 1.6)
    // What's loaded already reaches that far both ways (moving on a day, scrolling): the runs stay as they are, and
    // only the new day's captions are read.
    let keepRuns: Bool = {
      guard !force, wide == wasWide, let covered = runsCovered, let from = reach.from, let to = reach.to else { return false }
      return covered.lowerBound <= min(from, start.timeIntervalSince1970) && covered.upperBound >= max(to, end.timeIntervalSince1970)
    }()
    runsTask?.cancel()
    runsTask = Task { [weak self] in
      // The timeline first: the day's captions (for the transcript and its strip) after it, which it doesn't need.
      let loaded = keepRuns ? nil : await Task.detached(priority: .userInitiated) {
        let lo = start.timeIntervalSince1970, hi = end.timeIntervalSince1970
        // The timeline shows a window around the playhead, so it reaches into the neighboring
        // days (a week each way when zoomed out): load a margin on each side. Colors go by
        // just this day.
        let pad: TimeInterval = wide ? 8 * 86_400 : 8 * 3600
        // The axis squeezes unrecorded time, so the neighboring recordings can be further off than the
        // margin (asleep overnight): reach back to the last one before the day and on to the next one
        // after it, and a margin beyond each. Without them the time before the day's first recording
        // would be laid out as plain clock time: an empty stretch, with no midnight in it.
        let before = db.lastFrameTime(before: lo) ?? lo, after = db.firstFrameTime(after: hi) ?? hi
        let from = min(min(lo, before) - pad, loadReach.from ?? .infinity)
        let to = max(max(hi, after) + pad, loadReach.to ?? -.infinity)
        let r = PlaybackModel.buildRuns(db.appSamples(from: from, to: to))
        let l = PlaybackModel.busiestKeys(r)
        return (r, l, db.bookmarks(from: from, to: to), db.idlePeriods(from: from, to: to), from...to)
      }.value
      guard let self, !Task.isCancelled, self.loadedRunsDay == dayKey else { return }
      if let (runs, keys, marks, idle, covered) = loaded {
      self.dayBookmarks = marks
      self.dayIdle = idle
      self.dayRuns = runs
      self.openTiming?.mark("timeline runs")
      self.activeTime = TimelineAxis.splitAtMidnights(TimelineAxis.activeTime(runs: runs.map { ($0.start, $0.end) }, idle: idle))
      self.dayColors = Dictionary(keys.map { ($0, AppPalette.preferred($0)) }, uniquingKeysWith: { a, _ in a })
      // What wasn't on the strip before fades in rather than popping in.
      if !force, covered != self.runsCovered {
        self.runsCoveredBefore = self.runsCovered
        self.runsArrived = Date()
        self.runsFadeTask?.cancel()
        self.runsFadeTask = Task { [weak self] in
          try? await Task.sleep(nanoseconds: UInt64(Self.runsFade * 1.2 * 1e9))
          if !Task.isCancelled { self?.runsArrived = nil }
        }
      }
      self.runsCovered = covered
      }
      let captions = await Task.detached(priority: .userInitiated) {
        let lo = start.timeIntervalSince1970, hi = end.timeIntervalSince1970
        let captions = Caption.markingMusic(db.captions(from: lo, to: hi), sounds: db.sounds(from: lo, to: hi))
        return (captions, Caption.speakerSlots(captions, slots: CaptionText.speakerColors.count), db.meetings(from: lo, to: hi))
      }.value
      guard !Task.isCancelled, self.loadedRunsDay == dayKey else { return }
      let thisDay = { self.transcriptTime.map { $0 >= start.timeIntervalSince1970 && $0 < end.timeIntervalSince1970 } ?? true }
      if thisDay() {
        self.dayMeetings = captions.2
        self.dayCaptions = captions.0
        self.captionRange = (start.timeIntervalSince1970, end.timeIntervalSince1970)
        self.speakerSlots = captions.1
      }
      // The voices named on the days around, for suggesting who's speaking in the transcript: after the timeline, which
      // doesn't need them (read and condensed off the main thread; only the profiles are kept). Before the day and
      // after it: naming someone later also suggests their name on earlier days.
      let lo = start.timeIntervalSince1970, hi = end.timeIntervalSince1970
      let named = await Task.detached(priority: .utility) {
        VoiceProfiles(db.namedCaptions(from: lo - PlaybackModel.voiceMemory, to: lo)
                      + db.namedCaptions(from: hi, to: hi + PlaybackModel.voiceMemory))
      }.value
      guard !Task.isCancelled, self.loadedRunsDay == dayKey, thisDay() else { return }
      self.namedVoices = named
    }
  }

  /// From the start of the earliest day and to the end of the latest that, with the days between with recordings,
  /// have `needed` of recorded time before `day` and after it (nil on a side with no recordings, or before the per-day
  /// activity is in).
  func recordedDays(around day: Date, needed: TimeInterval) -> (from: TimeInterval?, to: TimeInterval?) {
    guard !dayActivity.isEmpty else { return (nil, nil) }
    let days = dayActivity.keys.sorted()
    let cal = Calendar.current
    var from: TimeInterval?, to: TimeInterval?
    var total: TimeInterval = 0
    for d in days.reversed() where d < day {
      total += dayActivity[d] ?? 0
      from = d.timeIntervalSince1970
      if total >= needed { break }
    }
    total = 0
    for d in days where d > day {
      total += dayActivity[d] ?? 0
      to = cal.date(byAdding: .day, value: 1, to: d)?.timeIntervalSince1970
      if total >= needed { break }
    }
    return (from, to)
  }

  /// Zoomed out this far, the runs are loaded for the days around the shown one.
  nonisolated static func loadsWide(_ span: TimeInterval) -> Bool { span > wideSpan / 2 }

  /// How opaque a run is while new runs fade in: those over time the strip didn't have before, from 0 to 1.
  func runOpacity(_ r: AppRun, now: Date) -> Double {
    guard let arrived = runsArrived else { return 1 }
    if let before = runsCoveredBefore, before.contains(r.start), before.contains(r.end) { return 1 }
    return min(1, max(0, now.timeIntervalSince(arrived) / Self.runsFade))
  }

  /// Groups consecutive frames with the same app/site. A gap of over 2 minutes ends a run.
  nonisolated static func buildRuns(_ samples: [TextDatabase.AppSample]) -> [AppRun] {
    let maxGap: TimeInterval = 120
    var runs: [AppRun] = []
    for (i, s) in samples.enumerated() {
      let key = ContextInference.key(app: s.app, url: s.url) ?? "Unknown"
      // Each frame stands for the time until the next one (capped), so runs have real width.
      let next = i + 1 < samples.count ? samples[i + 1].time : s.time + 2
      let until = next - s.time <= maxGap ? next : s.time + 10
      if var last = runs.last, last.key == key, s.time - last.end <= maxGap {
        last.end = until
        runs[runs.count - 1] = last
      } else {
        runs.append(AppRun(start: s.time, end: until, key: key, app: s.app))
      }
    }
    return runs
  }

  /// The apps and sites of these runs, the one with the most time first (it gets first pick of a color).
  nonisolated static func busiestKeys(_ runs: [AppRun]) -> [String] {
    var totals: [String: TimeInterval] = [:]
    for r in runs where r.key != "Unknown" { totals[r.key, default: 0] += r.end - r.start }
    return totals.sorted { $0.value > $1.value }.map(\.key)
  }

  // MARK: Indexing progress

  func startIndexPolling() {
    indexPoll?.cancel()
    indexPoll = Task { [weak self] in
      var tick = 0
      // Nothing is read again while nothing has been written (recording is paused under Playback, so
      // that's most of the time): the counts only change, and the day only gains apps, captions or
      // bookmarks, when the index does.
      var counted: Int?, runsAt: Int?
      var stats = (frames: 0, pending: 0, fast: 0, lines: 0)
      while !Task.isCancelled {
        guard let self, let db = self.database else { return }
        let version = await Task.detached(priority: .utility) { db.dataVersion() }.value
        if tick == 0 { runsAt = version }
        // (Every minute regardless: frames count once they've settled, a minute after they're taken.)
        if version == nil || version != counted || tick % 30 == 0 {
          stats = await Task.detached(priority: .utility) { db.stats(includingLines: false) }.value
          counted = version
        }
        // Fast-read frames still need a full-quality read, so they count as remaining work.
        self.updateIndex(total: stats.frames, pending: stats.pending + stats.fast)
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        // Inference keeps filling in apps for imported frames; pick that up now and then.
        tick += 1
        if tick % 8 == 0, version == nil || version != runsAt {
          self.refreshRuns(force: true)
          runsAt = version
        }
      }
    }
  }

  func stopIndexPolling() {
    indexPoll?.cancel()
    indexPoll = nil
  }

  private func updateIndex(total: Int, pending: Int) {
    indexTotal = total
    indexPending = pending
    indexPausedReason = pending > 0 ? pausedReason() : nil
    // ETA from how fast the backlog shrank over the last minute.
    let now = Date()
    rateSamples.append((now, pending))
    rateSamples.removeAll { now.timeIntervalSince($0.at) > 60 }
    if let first = rateSamples.first, now.timeIntervalSince(first.at) >= 6, first.pending > pending, indexPausedReason == nil {
      let perSecond = Double(first.pending - pending) / now.timeIntervalSince(first.at)
      indexETA = Double(pending) / perSecond
    } else if pending == 0 || indexPausedReason != nil {
      indexETA = nil
    }
  }

  /// The recordings with a frame showing `target`, as Coarse deletes them: how many there are, how many frames they
  /// have in all, and their files' size (read off the main thread).
  func wholeRecordings(showing target: ExclusionTarget) async -> (recordings: Int, frames: Int, bytes: Int64) {
    guard let db = database else { return (0, 0, 0) }
    let folder = self.folder
    return await Task.detached(priority: .userInitiated) { () -> (Int, Int, Int64) in
      let found = db.recordings(showing: target)
      return (found.count, found.reduce(0) { $0 + $1.frames }, Self.fileSizes(found.map(\.path), in: folder).values.reduce(0, +))
    }.value
  }

  /// The size of each of `paths` (relative to `folder`) that's there, each folder they're in listed once.
  nonisolated static func fileSizes(_ paths: [String], in folder: URL) -> [String: Int64] {
    let wanted = Set(paths)
    var sizes: [String: Int64] = [:]
    for dir in Set(paths.map { ($0 as NSString).deletingLastPathComponent }) {
      let url = dir.isEmpty ? folder : folder.appendingPathComponent(dir, isDirectory: true)
      for f in (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey])) ?? [] {
        let path = dir.isEmpty ? f.lastPathComponent : dir + "/" + f.lastPathComponent
        if wanted.contains(path) { sizes[path] = Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
      }
    }
    return sizes
  }

  /// When every frame showing `target` was captured (read off the main thread).
  func frameTimes(showing target: ExclusionTarget) async -> Set<TimeInterval> {
    guard let db = database else { return [] }
    return await Task.detached(priority: .userInitiated) { Set(db.frameTimes(showing: target)) }.value
  }

  /// Roughly how much video the frames at `times` take up: by the window's recordings' share of their files where
  /// they're there, and at the window's average size of a frame for the rest.
  func bytes(of times: Set<TimeInterval>) -> Int64 {
    var total: Double = 0, counted = 0
    var bytes = 0.0, frameCount = 0
    for (i, seg) in segments.enumerated() where i < segmentSizes.count && !seg.frameTimes.isEmpty {
      let n = seg.frameTimes.lazy.filter(times.contains).count
      total += Double(segmentSizes[i]) * Double(n) / Double(seg.frameTimes.count)
      counted += n
      bytes += Double(segmentSizes[i])
      frameCount += seg.frameTimes.count
    }
    let perFrame = frameCount > 0 ? bytes / Double(frameCount) : 0
    return Int64(total + perFrame * Double(max(0, times.count - counted)))
  }

  /// Stops recording an app or website and removes every frame of it.
  /// `coarse`: the whole recordings it's in go, instead of each re-encoded without it.
  func excludeAndDelete(_ target: ExclusionTarget, coarse: Bool = false) async {
    guard let performExclude, excludeProgress == nil, deleteProgress == nil else { return }
    excludeProgress = 0
    let stop = StopFlag()
    deleteStop = stop
    let error = await performExclude(target, coarse, stop) { [weak self] p in self?.excludeProgress = p }
    excludeProgress = nil
    deleteStop = nil
    stoppingDelete = false
    await finishDelete(error: error)
  }

  /// `coarse`: the whole recordings with a frame in `range` go, instead of each re-encoded without those frames.
  func delete(_ range: ClosedRange<Date>, coarse: Bool = false) async {
    guard let performDelete, deleteProgress == nil, excludeProgress == nil else { return }
    deleteMessage = "Deleting…"
    deleteProgress = 0
    let stop = StopFlag()
    deleteStop = stop
    let error = await performDelete(range, coarse, stop) { [weak self] p in
      if self?.deleteProgress != nil { self?.deleteProgress = p }
    }
    deleteProgress = nil
    deleteStop = nil
    stoppingDelete = false
    await finishDelete(error: error)
  }

  /// After recordings were removed: says what went wrong, or puts the card away and reloads what's left.
  private func finishDelete(error: String?) async {
    let keepTime = currentTime?.timeIntervalSince1970
    deleteMessage = error
    if error == nil { deleting = false }
    // (A range picked on the timeline that the delete took, or took part of, is gone with it.)
    if let clip = clipRange, let gone = pendingDeleteRange,
      gone.lowerBound.timeIntervalSince1970 <= clip.upperBound, gone.upperBound.timeIntervalSince1970 >= clip.lowerBound
    {
      clipRange = nil
    }
    if !pendingDeleteStretches.isEmpty { clipRange = nil }  // (an app or site's frames, wherever they were)
    pendingDeleteRange = nil
    pendingDeleteStretches = []
    image = nil
    imagePosition = nil
    invalidateDecode()
    selection = nil
    decoder.reset()  // edited videos were replaced on disk
    loadedRunsDay = nil
    let q = query
    // (Read again around where it was: the window there, and the per-day activity, without what's gone.)
    await load(folder: folder) { keepTime }
    if !q.isEmpty { scheduleSearch() }
  }
}

/// Clipboard text that's still being computed. The clipboard is claimed immediately; the
/// text is produced on a background thread, and a paste that arrives first blocks briefly
/// (up to 5 s) for it.
final class TextClipboardPromise: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
  /// Kept alive while it owns the clipboard (only touched on the main thread).
  nonisolated(unsafe) private static var current: TextClipboardPromise?

  private let done = DispatchSemaphore(value: 0)
  private let lock = NSLock()
  private var text: String?

  static func copy(to pb: NSPasteboard = .general, _ produce: @escaping @Sendable () -> String) {
    let promise = TextClipboardPromise()
    current = promise
    let item = NSPasteboardItem()
    item.setDataProvider(promise, forTypes: [.string])
    pb.clearContents()
    pb.writeObjects([item])
    DispatchQueue.global(qos: .userInitiated).async {
      let result = produce()
      promise.lock.withLock { promise.text = result }
      promise.done.signal()
      if result.isEmpty { DispatchQueue.main.async { NSSound.beep() } }
    }
  }

  func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
    if done.wait(timeout: .now() + 5) == .success { done.signal() }  // leave it signalled for later requests
    let value = lock.withLock { text } ?? ""
    item.setString(value, forType: .string)
  }

  func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
    DispatchQueue.main.async { if TextClipboardPromise.current === self { TextClipboardPromise.current = nil } }
  }
}

/// Borderless full-screen panel that hosts the playback UI and routes scroll/keys to the model.
final class PlaybackPanel: NSPanel {
  var onScroll: ((NSEvent) -> Void)?
  var onKey: ((NSEvent) -> Bool)?
  /// Modifier keys changed (Option held alone: the debug view).
  var onFlags: ((NSEvent.ModifierFlags) -> Void)?
  /// A trackpad pinch, as the total magnification so far in this gesture (negative = pinching in…
  /// i.e. zooming out) and whether it just ended.
  var onPinch: ((CGFloat, Bool) -> Void)?
  /// The pointer moved somewhere in Playback.
  var onPointerMoved: (() -> Void)?
  private var pinchTotal: CGFloat = 0
  /// When true, scrolling goes to the views (e.g. the bookmarks grid) instead of moving through time.
  var scrollsContent: () -> Bool = { false }

  /// True when the pointer is over a list that can scroll (search results, bookmarks): the
  /// scroll is for it, not for moving through time.
  private func isOverScrollableList(_ event: NSEvent) -> Bool {
    var v = contentView?.hitTest(event.locationInWindow)
    while let view = v {
      if let sv = view as? NSScrollView, let doc = sv.documentView,
        doc.frame.height > sv.contentView.bounds.height + 1 || doc.frame.width > sv.contentView.bounds.width + 1
      {
        return true
      }
      v = view.superview
    }
    return false
  }

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  /// The text fields' editor (SwiftUI's own: it must be that class), without the system's pop-ups
  /// over the search bar: no completion list, no inline predictions, no Writing Tools button.
  override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
    let editor = super.fieldEditor(createFlag, for: object)
    if let text = editor as? NSTextView {
      text.isAutomaticTextCompletionEnabled = false
      text.isAutomaticSpellingCorrectionEnabled = false
      text.isAutomaticTextReplacementEnabled = false
      text.inlinePredictionType = .no
      if #available(macOS 15.0, *) { text.writingToolsBehavior = .none }
    }
    return editor
  }

  /// The Emoji & Symbols palette, however it's asked for (a shortcut held while swiping): not here.
  @objc func orderFrontCharacterPalette(_ sender: Any?) {}

  /// Playback's own shortcuts come first: with the search field focused (a search typed, then a
  /// region or range picked), ⌘C would otherwise go to the Edit menu's Copy and copy the field's
  /// text instead. When there's nothing of Playback's to act on, onKey declines and the field copies.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.type == .keyDown, event.modifierFlags.contains(.command),
      ["c", "s", "b", "f", "a", "k"].contains(event.charactersIgnoringModifiers?.lowercased() ?? ""),
      onKey?(event) == true
    {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  /// A pinch event, from here or straight from the event tap (see `ScrollHotkey.capturesPinch`).
  func pinch(_ event: NSEvent) {
    // A new pinch (or one whose start wasn't seen) starts from nothing.
    if event.phase == .began || event.timestamp - lastPinch > 0.5 { pinchTotal = 0 }
    lastPinch = event.timestamp
    pinchTotal += event.magnification
    let ended = event.phase == .ended || event.phase == .cancelled
    onPinch?(pinchTotal, ended)
    if ended { pinchTotal = 0 }
  }
  private var lastPinch: TimeInterval = 0

  // Catch scrolls before SwiftUI sees them, wherever the cursor is in the panel.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .mouseMoved { onPointerMoved?() }
    if event.type == .flagsChanged { onFlags?(event.modifierFlags.intersection(.deviceIndependentFlagsMask)) }
    if event.type == .magnify {
      pinch(event)
      return
    }
    if event.type == .scrollWheel, !scrollsContent(), !isOverScrollableList(event) {
      onScroll?(event)
      return
    }
    super.sendEvent(event)
  }

  override func keyDown(with event: NSEvent) {
    if onKey?(event) != true { super.keyDown(with: event) }
  }

  override func cancelOperation(_ sender: Any?) {
    if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                  context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                  isARepeat: false, keyCode: 53), onKey?(esc) == true { return }
    close()
  }
}

@MainActor
final class PlaybackController: NSObject, NSWindowDelegate {
  /// The screen Playback is open on (the one the pointer was on), for sizing things to it; the main
  /// screen when it isn't open.
  static var screen: NSScreen? { openOn ?? NSScreen.main }
  private static var openOn: NSScreen?

  private var panel: PlaybackPanel?
  /// Playback's windows on the other screens (PlaybackScreens.swift).
  private var otherPanels: [OtherScreenPanel] = []
  private var model: PlaybackModel?
  private let recorder: ScreenRecorder

  /// Told when Playback opens/closes so recording can pause meanwhile.
  var onVisibilityChange: (Bool) -> Void = { _ in }
  var database: () -> TextDatabase? = { nil }
  /// Deletes a range; returns an error message on failure.
  var deleteRange: (ClosedRange<Date>, Bool, StopFlag, @escaping @MainActor (Double) -> Void) async -> String? = { _, _, _, _ in nil }
  /// Excludes an app or website and deletes every frame of it, reporting progress (0…1); returns an
  /// error message on failure.
  var excludeAndDelete: (ExclusionTarget, Bool, StopFlag, @escaping @MainActor (Double) -> Void) async -> String? = { _, _, _, _ in nil }
  /// Why OCR isn't running right now, if it isn't.
  var indexPausedReason: () -> String? = { nil }

  var isVisible: Bool { panel?.isVisible == true }

  /// Playback is showing something that scrolls by itself (the bookmarks grid).
  var scrollsItsOwnContent: Bool { model?.bookmarks != nil }

  /// Just opened: its window may not be taking scrolls yet (it fades in, and is see-through until
  /// there's a frame to show), so they'd fall through to the app underneath.
  var isOpening: Bool {
    guard isVisible, !scrollsItsOwnContent else { return false }
    return model?.hasShownFrame != true || Date().timeIntervalSince(openedAt) < 0.4
  }
  private var openedAt = Date.distantPast

  /// The app that was in front when Playback opened; it gets focus back when Playback closes.
  private var previousApp: NSRunningApplication?

  init(recorder: ScreenRecorder) {
    self.recorder = recorder
  }

  func toggle() { isVisible ? close() : show() }

  /// Opens Playback at a bookmark, with its region selected.
  func show(bookmark: TextDatabase.Bookmark) {
    show(moment: bookmark.time, region: bookmark.region)
  }

  /// Opens Playback at a moment, with `region` (normalized, top-left) selected if given; for
  /// bookmarks and opticon:// links.
  func show(moment time: TimeInterval, region: CGRect?) {
    // Before opening: Playback then opens there, instead of on the newest frame first.
    pendingMoment = (time, region)
    if !isVisible { show() }
    if let model, !model.frames.isEmpty {
      model.show(moment: time, region: region)
      pendingMoment = nil
    }
  }

  private var pendingMoment: (time: TimeInterval, region: CGRect?)?

  /// Opens Playback (if it isn't) on a monitor's record: one of its notifications was clicked.
  func show(monitor task: AgentTask) {
    if !isVisible { show() }
    model?.monitorShown = task
  }

  /// Opens Playback with the delete card up, set to the last 5 minutes of the frame shown, or
  /// (`oldest`) to the oldest recordings.
  /// `target`: an app or website to exclude, picked on the card.
  func showForDeleting(oldest: Bool = false, target: ExclusionTarget? = nil) {
    show()
    pendingDeleting = true
    pendingDeletingOldest = oldest
    pendingDeletingTarget = target
    if let model, !model.frames.isEmpty { startDeleting(model) }
  }

  private var pendingDeleting = false
  private var pendingDeletingOldest = false
  private var pendingDeletingTarget: ExclusionTarget?

  private func startDeleting(_ model: PlaybackModel) {
    pendingDeleting = false
    model.deletingOldest = pendingDeletingOldest
    pendingDeletingOldest = false
    model.deletingTarget = pendingDeletingTarget
    pendingDeletingTarget = nil
    model.pendingDeleteRange = model.deletingTarget == nil ? model.rangeToDelete(before: 300) : nil
    model.deleting = true
  }

  /// `atBeginning`: open on the welcome card where the recordings begin (just after setup), with the
  /// history of everything before it.
  func show(initialScroll: CGFloat = 0, atBeginning: Bool = false) {
    if isVisible {
      if atBeginning { model?.setPrologue(CosmicPrologue.epoch) }
      if initialScroll != 0 { model?.scroll(delta: initialScroll, precise: true) }
      return
    }
    let mouse = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens.first else { return }
    onVisibilityChange(true)
    Self.openOn = screen

    let model = PlaybackModel()
    model.openTiming = PlaybackModel.OpenTiming()
    model.database = database()
    model.performDelete = { [weak self] range, coarse, stop, progress in await self?.deleteRange(range, coarse, stop, progress) }
    model.performExclude = { [weak self] target, coarse, stop, progress in await self?.excludeAndDelete(target, coarse, stop, progress) }
    model.pausedReason = { [weak self] in self?.indexPausedReason() }
    model.bookmarkCopies = Settings.shared.bookmarkCopies
    model.dismiss = { [weak self] in self?.close() }
    // The transcript in a window of its own: Playback (which covers the screen) gets out of its way.
    model.popOutTranscript = { [weak self] time in
      guard let self else { return }
      // Playback closes first, without handing the keyboard back to the app that was in front before
      // it opened: the transcript's window is what comes to the front now.
      self.previousApp = nil
      let database = self.database()
      self.close()
      TranscriptWindowController.shared.show(around: time, database: database) { [weak self] time, region in
        self?.show(moment: time, region: region)
      }
    }
    model.startIndexPolling()
    if atBeginning { model.setPrologue(CosmicPrologue.epoch) }
    // The newest frame at once (unless opening somewhere else: a moment, a bookmark, the beginning).
    if !atBeginning, pendingMoment == nil, let newest = recorder.sink.newestFrame { model.showWhileOpening(newest) }
    openedAt = Date()
    self.model = model
    let panel = PlaybackPanel(
      contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    // Transparent until the first frame is decoded, so opening doesn't flash black.
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    // No system window animation: a panel otherwise zooms in from slightly smaller as it appears (and
    // out as it closes), which shows as a see-through, shrunken copy of the screen over the real one.
    panel.animationBehavior = .none
    // Takes clicks and scrolls everywhere from the start, see-through or not.
    panel.ignoresMouseEvents = false
    panel.delegate = self
    // Full size from the start, and never sized to fit its content: otherwise the first layout can
    // happen at a smaller size and then grow (corner buttons sliding outward) as Playback opens.
    // A link clicked anywhere in Playback (an agent's answer, a transcript, a daemon's record): a moment in the recordings
    // is shown right here; anything else opens in its app, with Playback (which covers the screen) out of the way.
    let host = NSHostingView(rootView: PlaybackView(model: model, close: { [weak self] in self?.close() })
      .environment(\.openURL, OpenURLAction { [weak model] url in
        guard let model else { return .systemAction }
        ReportRow.open(url, model: model)
        return .handled
      }))
    host.sizingOptions = []
    host.frame = NSRect(origin: .zero, size: screen.frame.size)
    panel.setFrame(screen.frame, display: false)
    panel.contentView = host
    host.layoutSubtreeIfNeeded()
    panel.onScroll = { [weak model] e in
      model?.scroll(delta: ScrollAxisLock.shared.delta(dy: e.scrollingDeltaY, dx: e.scrollingDeltaX,
                                                       precise: e.hasPreciseScrollingDeltas, began: e.phase == .began),
                    precise: e.hasPreciseScrollingDeltas)
    }
    panel.scrollsContent = { [weak model] in model?.bookmarks != nil }
    // Pinch in to zoom the timeline out (to about a week), pinch out to zoom back in.
    panel.onPinch = { [weak model] total, ended in model?.pinch(total: total, ended: ended) }
    panel.onPointerMoved = { [weak model] in model?.wantsFullRead() }
    panel.onKey = { [weak self, weak model] e in
      guard let model else { return false }
      // Typing a bookmark's note: its keys are the note's (⌘C copies what's picked in it, not the bookmark).
      if model.editingBookmarkNote { return false }
      // ⌘K: bookmarks (and back), as in the menu bar's menu.
      if e.modifierFlags.contains(.command), !e.modifierFlags.contains(.shift), e.charactersIgnoringModifiers?.lowercased() == "k",
        model.prologue == nil || model.bookmarks != nil
      {
        model.toggleBookmarks()
        return true
      }
      if e.keyCode == 53 {
        if !model.escape(fromSearchField: false) { self?.close() }
        return true
      }
      // The bookmarks grid handles its own keys.
      if model.bookmarks != nil {
        if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "f" {
          model.focusSearch()
          return true
        }
        return false
      }
      // The delete card is up: other keys mustn't move the frame behind it.
      if model.deleting { return true }
      // The transcript is open: ⌘C copies its picked lines, ⌘A picks them all.
      if model.transcriptTime != nil, e.modifierFlags.contains(.command), !e.modifierFlags.contains(.shift) {
        switch e.charactersIgnoringModifiers?.lowercased() {
        case "c": if model.copyTranscript() { return true }
        case "a": model.selectAllTranscript(); return true
        default: break
        }
      }
      if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "f" {
        model.focusSearch()
        return true
      }
      if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers?.lowercased() == "b", model.selection != nil {
        model.bookmarkSelection()
        return true
      }
      // A time range is picked: ⌘S saves it as video, ⌘C copies the video (cropped to any selection).
      if model.hasClip, e.modifierFlags.contains(.command), !e.modifierFlags.contains(.shift) {
        switch e.charactersIgnoringModifiers?.lowercased() {
        case "s": model.saveClip(); return true
        case "c": model.copyClip(); return true
        default: break
        }
      }
      // ⌘C copies the selection as an image, ⇧⌘C as text.
      if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers?.lowercased() == "c", model.selection != nil {
        e.modifierFlags.contains(.shift) ? model.copySelectionAsText() : model.copySelectionAsImage()
        return true
      }
      if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers?.lowercased() == "c",
        let region = model.shortcutBookmarkRegion
      {
        e.modifierFlags.contains(.shift) ? model.copyBookmarkedRegionAsText(region) : model.copyBookmarkedRegionAsImage(region)
        return true
      }
      switch e.keyCode {
      case 36: model.submitSearch(); return true  // return
      case 123, 124:
        guard model.transcriptTime == nil, e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        model.step(e.keyCode == 123 ? -1 : 1)
        return true
      case 125, 126: return false
      default:
        if e.charactersIgnoringModifiers == "/" { model.focusSearch(); return true }
        return false
      }
    }
    self.panel = panel
    panel.onFlags = { [weak model] flags in model?.debugOverlay = flags == .option }
    model.makeKey = { [weak panel] in panel?.makeKey() }

    let front = NSWorkspace.shared.frontmostApplication
    previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
    // Opticon doesn't become the active app: the panel takes the keyboard on its own (it's non-activating),
    // so the app in front stays as it is. Activating would make it react to losing focus under the fade
    // (a terminal's drop-down window sliding away, popovers closing) and again when Playback closes.
    // Fade in, in place.
    panel.alphaValue = 0
    panel.makeKeyAndOrderFront(nil)
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.15
      ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
      panel.animator().alphaValue = 1
    }

    let folder = Settings.shared.storageFolder
    Task {
      // Close the in-progress segment so the last few minutes are viewable too.
      model.openTiming?.mark("panel up")
      await recorder.finishSegment()
      model.openTiming?.mark("segment finished")
      await model.load(folder: folder) { [weak self, weak model] in
        // (Only for the Playback it was asked of: not one closed and reopened while this was loading.)
        self?.model === model ? self?.pendingMoment?.time : nil
      }
      guard self.model === model else { return }
      openOtherScreens(model, main: screen)
      if initialScroll != 0 { model.scroll(delta: initialScroll, precise: true) }
      if let m = pendingMoment {
        model.show(moment: m.time, region: m.region)
        pendingMoment = nil
      }
      if pendingDeleting, !model.frames.isEmpty { startDeleting(model) }
    }
  }

  func close() {
    closeOtherScreens()
    panel?.orderOut(nil)
    panel?.close()
  }

  /// Opens Playback on each other screen whose display was recorded in the last day too (when two or more were).
  private func openOtherScreens(_ model: PlaybackModel, main: NSScreen) {
    closeOtherScreens()
    let screens = NSScreen.screens.compactMap { s in s.displayUUID.map { ($0, s) } }
    guard screens.count > 1 else { return }
    model.setUpScreens(main: main.displayUUID, connected: screens.map(\.0))
    for uuid in model.otherScreens {
      guard let screen = screens.first(where: { $0.0 == uuid })?.1 else { continue }
      let p = OtherScreenPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      p.level = .screenSaver
      p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
      p.isOpaque = false
      p.backgroundColor = .clear
      p.hasShadow = false
      p.isReleasedWhenClosed = false
      p.animationBehavior = .none
      p.onScroll = { [weak model] e in
        model?.scroll(delta: ScrollAxisLock.shared.delta(dy: e.scrollingDeltaY, dx: e.scrollingDeltaX,
                                                         precise: e.hasPreciseScrollingDeltas, began: e.phase == .began),
                      precise: e.hasPreciseScrollingDeltas)
      }
      let host = FirstClickHostingView(rootView: OtherScreenView(model: model, display: uuid)
        .environment(\.openURL, OpenURLAction { [weak model] url in
          guard let model else { return .systemAction }
          ReportRow.open(url, model: model)
          return .handled
        }))
      host.sizingOptions = []
      host.frame = NSRect(origin: .zero, size: screen.frame.size)
      p.setFrame(screen.frame, display: false)
      p.contentView = host
      p.alphaValue = 0
      p.orderFrontRegardless()
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.15
        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
        p.animator().alphaValue = 1
      }
      otherPanels.append(p)
    }
  }

  private func closeOtherScreens() {
    for p in otherPanels {
      p.orderOut(nil)
      p.close()
    }
    otherPanels = []
    model?.clearScreens()
  }

  /// A pinch seen by the event tap: Playback's when it's up and the pointer is on its screen.
  func pinch(_ event: NSEvent) -> Bool {
    guard let panel, panel.isVisible, panel.frame.contains(NSEvent.mouseLocation) else { return false }
    panel.pinch(event)
    return true
  }

  /// Playback lost the keyboard while Opticon is still the active app and no other window of it took it
  /// (a text field in it went away): take it back, so Esc closes Playback instead of reaching the app
  /// behind. Switching to another app on purpose isn't undone (Opticon isn't active then).
  func windowDidResignKey(_ notification: Notification) {
    DispatchQueue.main.async { [weak self] in
      guard let self, let panel = self.panel, panel.isVisible, NSApp.keyWindow == nil else { return }
      // Opticon usually isn't active under Playback: then it's the app that was in front when it opened
      // that must still be in front, and not from a click (on another display).
      let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
      guard NSApp.isActive || (front == self.previousApp?.processIdentifier && NSEvent.pressedMouseButtons == 0) else { return }
      panel.makeKey()
    }
  }

  func windowWillClose(_ notification: Notification) {
    // (The other screens' windows don't have this as their delegate: only the main one's closing gets here.)
    guard (notification.object as? NSWindow) === panel else { return }
    closeOtherScreens()
    model?.playbackClosing()
    model?.stopIndexPolling()
    Self.openOn = nil
    panel = nil
    model = nil
    onVisibilityChange(false)
    restoreFocus()
  }

  /// Hands focus back to the app (and so the window) that had it before Playback opened.
  private func restoreFocus() {
    guard let app = previousApp, !app.isTerminated else { return }
    previousApp = nil
    // Only give focus back if Playback still has it (not if the user clicked into another app).
    guard NSApp.isActive else { return }
    // macOS 14+: an app may only activate another one it has explicitly yielded to.
    NSApp.yieldActivation(to: app)
    app.activate()
  }
}

/// Times as Playback writes them (local time, 12-hour).
enum TimeFormat {
  /// "4:02:15 PM"
  static let seconds = make("h:mm:ss a")
  /// "4:02 PM"
  static let minutes = make("h:mm a")
  /// "Nov 10, 4:02 PM"
  static let dayMinutes = make("MMM d, h:mm a")
  /// "Nov 10, 2024, 4:02 PM"
  static let yearDayMinutes = make("MMM d, yyyy, h:mm a")

  /// "Nov 10, 4:02 PM" this year; another year's with its year, "Nov 10, 2024, 4:02 PM".
  static func dayMinutes(_ date: Date, now: Date = Date()) -> String {
    pick(date, dayMinutes, yearDayMinutes, now: now)
  }

  /// `thisYear` for a date this year, `otherYear` (the same with the year) for one from another year.
  static func pick(_ date: Date, _ thisYear: DateFormatter, _ otherYear: DateFormatter, now: Date = Date()) -> String {
    (isThisYear(date, now: now) ? thisYear : otherYear).string(from: date)
  }

  static func isThisYear(_ date: Date, now: Date = Date()) -> Bool {
    Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: now)
  }

  /// A formatter for `format` (a fixed one, as the others here).
  static func formatter(_ format: String) -> DateFormatter { make(format) }

  /// "11:02 PM in Tokyo" ("Wed 11:02 PM in Tokyo" when it was another day there): the time a frame was
  /// captured in the time zone the Mac was set to then, when the clock there read differently from how
  /// `date` reads here. nil when it read the same, or the zone isn't known.
  static func elsewhere(_ date: Date, zone identifier: String?, here: TimeZone = .current) -> String? {
    guard let identifier, let zone = TimeZone(identifier: identifier),
      zone.secondsFromGMT(for: date) != here.secondsFromGMT(for: date)
    else { return nil }
    var there = Calendar(identifier: .gregorian), local = there
    there.timeZone = zone
    local.timeZone = here
    let sameDay = there.dateComponents([.year, .month, .day], from: date) == local.dateComponents([.year, .month, .day], from: date)
    let f = DateFormatter()
    f.timeZone = zone
    f.dateFormat = sameDay ? "h:mm a" : "EEE h:mm a"
    // "America/Los_Angeles" → "Los Angeles".
    let place = identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? identifier
    return "\(f.string(from: date)) in \(place)"
  }

  private static func make(_ format: String) -> DateFormatter {
    let f = DateFormatter()
    f.dateFormat = format
    return f
  }
}

extension CGImage {
  /// The part of the image in `region` (normalized, top-left origin), or nil if that's nothing.
  func cropping(toNormalized region: CGRect) -> CGImage? {
    let w = CGFloat(width), h = CGFloat(height)
    let px = CGRect(x: region.minX * w, y: region.minY * h, width: region.width * w, height: region.height * h).integral
      .intersection(CGRect(x: 0, y: 0, width: w, height: h))
    guard px.width >= 1, px.height >= 1 else { return nil }
    return cropping(to: px)
  }
}

// MARK: - Views

struct PlaybackView: View {
  @ObservedObject var model: PlaybackModel
  let close: () -> Void
  /// Start with the date's calendar open (for screenshots).
  var showCalendar = false
  @State private var hudHeight: CGFloat = 150
  /// The timeline has slid up into place since Playback opened (it starts below the screen's edge).
  @State private var timelineEntered = false

  var body: some View {
    content
      // An agent stored refined text or speaker names (Refine Transcript, maybe asked in an earlier Playback).
      .onReceive(TranscriptRefinements.shared.$revision.dropFirst()) { _ in model.reloadCaptions() }
      // More was said and transcribed while a transcript is open.
      .onReceive(NotificationCenter.default.publisher(for: .opticonCaptionsAdded)) { _ in model.captionsAdded() }
  }

  private var content: some View {
    ZStack {
      // Black backdrop only once there's something to show (or nothing to show at all).
      Color.black.ignoresSafeArea()
        .opacity(model.hasShownFrame ? 1 : (!model.loading && model.frames.isEmpty ? 0.85 : 0))
        .animation(.easeOut(duration: 0.12), value: model.hasShownFrame)
      // The frame (or spinner / empty state). The first frame fades in; the animation is scoped to
      // this container so nothing else (the corner buttons, search bar) animates with it.
      ZStack {
        if let standIn = model.mainStandIn {
          // The current frame is on another screen (its display's): this one shows its own display as it was then.
          StandInImage(image: standIn.image)
        } else if let img = model.image {
          FrameWithHighlights(image: img, highlights: model.highlights, bookmarks: model.bookmarkRegionsOnFrame, model: model,
                              pageLink: model.pageLink,
                              mouseTrail: model.mouseTrailPosition == model.imageShownPosition ? model.mouseTrail : [],
                              selection: model.selection,
                              debug: model.debugOverlay ? (boxes: model.debugBoxes, info: model.debugInfo) : nil)
            .transition(.opacity)
        } else if model.loading && model.loadingIsSlow {
          ProgressView().controlSize(.large).tint(.white)
        } else if !model.loading && model.frames.isEmpty {
          VStack(spacing: 12) {
            Image(systemName: "film.stack").font(.system(size: 48))
            Text("No recordings yet").font(.title2)
            Text("Frames will show up here once Opticon has captured a few.").foregroundStyle(.secondary)
          }
          .foregroundStyle(.white)
        }
      }
      .animation(.easeOut(duration: 0.12), value: model.hasShownFrame)

      // Before the first recording: the history of everything, and the welcome card where your
      // recordings begin.
      if let p = model.prologue {
        CosmicScene(position: p)
          .transition(.opacity)
        // Drag across it to select a region, to copy like a recording's. (Exactly the scene's size, so
        // what's copied and highlighted lines up with what's shown.)
        PrologueSelectionLayer(model: model)
          .ignoresSafeArea()
        let card = CosmicPrologue.cardOpacity(p)
        if card > 0 {
          PrologueWelcomeCard()
            .scaleEffect(0.96 + 0.04 * card)
            .opacity(card)
            .offset(y: -40)
        }
      }

      // A dark vignette around the recording's edges: you're in Playback, not looking at the live
      // screen. Under the controls, so it doesn't dim the timeline along the bottom.
      PlaybackEdgeGlow()

      // After a click: how to leave, and how to select.
      // (Centred just below the pointer, kept on screen.
      // The zIndex lets it fade out, not just vanish, when it's removed.)
      if model.clickHintShown {
        GeometryReader { geo in
          let hint = CGSize(width: 330, height: 40)
          let at = model.clickHintAt
          ClickHint()
            .fixedSize()
            .position(x: min(max(at.x, hint.width / 2 + 12), geo.size.width - hint.width / 2 - 12),
                      y: min(max(at.y + 38, hint.height), geo.size.height - hint.height))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transition(.opacity)
        .zIndex(10)
      }

      VStack(spacing: 0) {
        HStack(alignment: .top, spacing: 12) {
          // Close at the far left; bookmarks and delete stay at the right.
          CircleButton(symbol: "xmark", help: "Close (Esc)", action: close)
          Spacer()
          // (Not in the history before your recordings: there's nothing there to bookmark or delete.)
          if model.prologue == nil || model.bookmarks != nil {
          HStack(spacing: 10) {
            CircleButton(symbol: model.bookmarks == nil ? "bookmark" : "bookmark.fill",
                         help: model.bookmarks == nil ? "Show bookmarks (⌘K)" : "Back to Playback (Esc)",
                         active: model.bookmarks != nil) {
              model.toggleBookmarks()
            }
            .disabled(model.database == nil)
            CircleButton(symbol: "trash", help: "Delete recordings…") {
              model.pendingDeleteRange = model.rangeToDelete(around: 300)
              model.deleting = true
            }
            .disabled(model.frames.isEmpty || model.bookmarks != nil)
          }
          .transition(.opacity)
          }
        }
        .padding(20)
        if let bm = model.bookmarks {
          BookmarksView(model: bm, fullScreen: true)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 40)
            .padding(.bottom, 12)
            .transition(.opacity)
        }
        Spacer(minLength: 0)
        if !model.frames.isEmpty || model.prologue != nil {
          if model.chromeCollapsed {
            ChromeNub(model: model)
              .padding(.bottom, 10)
              .transition(.move(edge: .bottom).combined(with: .opacity))
          } else {
            // The search bar stays put; the timeline under it hides while a match is behind it.
            ZStack(alignment: .bottom) {
              VStack(spacing: 10) {
                // Speech from the Mac's audio at this moment, subtitle style (not over search results).
                if model.bookmarks == nil, model.prologue == nil, !model.captionsNow.isEmpty,
                  model.hits.isEmpty || model.query.isEmpty
                    || model.selectedHit.map { model.hits.indices.contains($0) && model.hits[$0].fromCaption } == true
                {
                  CaptionsView(lines: model.captionsNow, terms: TextDatabase.queryTerms(model.query), colors: model.speakerColors,
                               names: model.speakerNames) { c in
                    withAnimation(.easeOut(duration: 0.15)) { model.transcriptTime = c.start }
                  }
                  // Above the suggestion pills when they're showing (they float just over the search bar).
                  .padding(.bottom, model.suggestionsShown ? SuggestionPill.height + 8 : 0)
                  .transition(.opacity)
                }
                SearchPanel(model: model, close: close)
                  .frame(width: 600)
              }
              .padding(.horizontal, 40)
              .padding(.bottom, model.bookmarks == nil ? hudHeight + 16 : 28)
              if !model.timelineHidden && model.bookmarks == nil {
                ZStack(alignment: .bottom) {
                  Group {
                    if model.prologue != nil {
                      PrologueTimeline(model: model)
                    } else {
                      PlaybackHUD(model: model, showCalendar: showCalendar)
                    }
                  }
                  .measuringHeight { hudHeight = $0 }
                  // A range's start and end frames, which can be dragged: in a layer of their own that
                  // reaches above the bar (so a drag there is theirs, not the frame's region selection).
                  // (While deleting they're drawn over the shade instead.)
                  if model.prologue == nil, !model.deleting { RangeEdgeHandles(model: model) }
                }
                  // Opening Playback: the timeline slides up from the bottom edge.
                  .offset(y: timelineEntered ? 0 : hudHeight + 20)
                  .onAppear {
                    guard !timelineEntered else { return }
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { timelineEntered = true }
                  }
                  .transition(.move(edge: .bottom).combined(with: .opacity))
              } else if model.timelineHidden && model.bookmarks == nil {
                // Tucked away for a search match: a nub at the bottom brings it back.
                ChromeNub(model: model, help: "Show the timeline") { model.showTimelineAnyway() }
                  .padding(.bottom, 10)  // as low as the nub for a selection
                  .transition(.move(edge: .bottom).combined(with: .opacity))
              }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
          }
        }
      }

      if model.deleting {
        // (Not over the timeline and the range's two labels above it: its ends are dragged there.)
        // The shade reaches down to the timeline bar (no bright strip of the frame above it), but
        // the part the labels stand in isn't the shade's to click; the labels are drawn again over it.
        VStack(spacing: 0) {
          Color.black.opacity(0.45)
            .onTapGesture { model.cancelDelete() }
          Color.black.opacity(0.45).frame(height: max(0, RangeEdgeHandles.height - hudHeight + 8)).allowsHitTesting(false)
          Color.clear.frame(height: hudHeight).allowsHitTesting(false)
        }
        .ignoresSafeArea()
        VStack(spacing: 0) {
          Spacer(minLength: 0)
          RangeEdgeHandles(model: model)
        }
        .ignoresSafeArea()
        DeleteRangeCard(model: model)
      }

      if let t = model.transcriptTime {
        Color.black.opacity(0.35).ignoresSafeArea()
          .transition(.opacity)
          .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { model.transcriptTime = nil } }
        TranscriptCard(model: model, lines: model.transcriptLines, focus: t)
          .transition(.opacity.combined(with: .scale(scale: 0.98)))
      }

      if let task = model.monitorShown {
        Color.black.opacity(0.35).ignoresSafeArea()
          .transition(.opacity)
          .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { model.monitorShown = nil } }
        MonitorRecordCard(task: task, model: model)
          .transition(.opacity.combined(with: .scale(scale: 0.98)))
      }
    }
    .environment(\.colorScheme, .dark)
  }
}

/// A dark vignette just around the edges of the screen (darkest at the edge, gone within about 45 pt),
/// so Playback reads as Playback. Doesn't take clicks.
struct PlaybackEdgeGlow: View {
  var body: some View {
    // A band centered on the screen's edge (outer half off screen), blurred: dark at the edge, fading in.
    Rectangle()
      .stroke(Color.black, lineWidth: 44)
      .blur(radius: 20)
      .opacity(0.55)
      .drawingGroup()  // render the blur offscreen (it's dropped otherwise)
      .ignoresSafeArea()
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

private struct CircleButton: View {
  let symbol: String
  let help: String
  var active = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(active ? Color.white : Color.primary)
        .frame(width: 34, height: 34)
        .background(.ultraThinMaterial, in: Circle())
        .background(Circle().fill(active ? Color.accentColor : Color.clear))
    }
    .buttonStyle(.plain)
    .help(help)
  }
}

/// The frame, aspect-fit, with yellow boxes over search matches.
struct FrameWithHighlights: View {
  let image: CGImage
  let highlights: [CGRect]
  /// Bookmarked regions on this frame, outlined.
  let bookmarks: [CGRect]
  let model: PlaybackModel
  /// The page's address on the frame (clickable), and the debug view's text boxes and details (Option held).
  /// Passed in (not read from `model`, which this view doesn't observe) so it redraws when they change.
  let pageLink: (rect: CGRect, url: URL)?
  /// What the pointer did in the last few seconds before the frame (stored in the frames' pixels).
  let mouseTrail: [InputRecorder.StoredEvent]
  /// The region selected for copying (normalized): the trail isn't drawn over it, as it isn't in what's copied.
  let selection: CGRect?
  let debug: (boxes: [TextDatabase.TextBox], info: [(key: String, value: String)])?
  /// Drawn on another of Playback's screens (PlaybackScreens.swift): the timeline and the clip toolbar aren't there,
  /// so it doesn't move them out of the way or show the toolbar.
  var onOtherScreen = false

  var body: some View {
    GeometryReader { geo in
      let iw = CGFloat(image.width), ih = CGFloat(image.height)
      let scale = min(geo.size.width / iw, geo.size.height / ih)
      let fw = iw * scale, fh = ih * scale
      let ox = (geo.size.width - fw) / 2, oy = (geo.size.height - fh) / 2
      // View point → normalized frame coordinates, clamped to the frame.
      let norm: (CGPoint) -> CGPoint = { p in
        CGPoint(x: min(max((p.x - ox) / fw, 0), 1), y: min(max((p.y - oy) / fh, 0), 1))
      }
      ZStack(alignment: .topLeading) {
        Image(decorative: image, scale: 1)
          .resizable()
          .interpolation(.high)
          .frame(width: fw, height: fh)
          .offset(x: ox, y: oy)
          // A plain click on the frame clears the selection (the toolbar isn't inside this view).
          .onTapGesture(coordinateSpace: .global) { p in model.clickedScreen(at: p) }
        ForEach(Array(bookmarks.enumerated()), id: \.offset) { _, r in
          RoundedRectangle(cornerRadius: 4)
            .strokeBorder(Color.orange, lineWidth: 2.5)
            .frame(width: r.width * fw + 8, height: r.height * fh + 8)
            .overlay(alignment: .topLeading) {
              Image(systemName: "bookmark.fill")
                .font(.system(size: 11))
                .foregroundStyle(.white)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.orange))
                .offset(x: -2, y: -18)
            }
            .offset(x: ox + r.minX * fw - 4, y: oy + r.minY * fh - 4)
            .allowsHitTesting(false)
        }
        if let debug {
          OCRDebugOverlay(boxes: debug.boxes, info: debug.info, link: pageLink?.rect,
                          frame: CGRect(x: ox, y: oy, width: fw, height: fh))
            .allowsHitTesting(false)
        }
        MouseTrail(events: mouseTrail, imageSize: CGSize(width: iw, height: ih), frame: CGRect(x: ox, y: oy, width: fw, height: fh),
                   labels: debug != nil)
          .mask {
            Path { p in
              p.addRect(CGRect(origin: .zero, size: geo.size))
              if let sel = selection { p.addRect(CGRect(x: ox + sel.minX * fw, y: oy + sel.minY * fh, width: sel.width * fw, height: sel.height * fh)) }
            }
            .fill(style: FillStyle(eoFill: true))
          }
          .allowsHitTesting(false)
        if let link = pageLink {
          PageLinkArea(url: link.url, open: { model.openLink(link.url) })
            .frame(width: link.rect.width * fw + 6, height: link.rect.height * fh + 4)
            .offset(x: ox + link.rect.minX * fw - 3, y: oy + link.rect.minY * fh - 2)
        }
        // (By place in the list: a box that's already there moves to where it's found next, as the rough
        // boxes give way to exact ones, and only a new one fades in.)
        ForEach(Array(highlights.enumerated()), id: \.offset) { _, r in
          MatchHighlight(animated: highlights.count <= 8)
            .frame(width: r.width * fw + 6, height: r.height * fh + 4)
            .offset(x: ox + r.minX * fw - 3, y: oy + r.minY * fh - 2)
            .modifier(FadesIn())
            .allowsHitTesting(false)
        }
        if model.selection == nil {
          ForEach(Array(bookmarks.enumerated()), id: \.offset) { _, r in
            let rect = CGRect(x: ox + r.minX * fw - 4, y: oy + r.minY * fh - 4, width: r.width * fw + 8, height: r.height * fh + 8)
            BookmarkRegionToolbar(model: model, region: r, rect: rect, containerSize: geo.size, shortcuts: bookmarks.count == 1)
            if let b = model.bookmarksOnFrame.first(where: { $0.region == r }) {
              BookmarkNote(model: model, bookmark: b, rect: rect, containerSize: geo.size)
            }
          }
        }
        SelectionOverlay(model: model, frameRect: CGRect(x: ox, y: oy, width: fw, height: fh),
                         containerSize: geo.size)
        // A time range but no region: the whole screen is what gets saved.
        if !onOtherScreen {
          ClipToolbar(model: model)
            .frame(width: geo.size.width, height: geo.size.height)
        }
      }
      .contentShape(Rectangle())
      // A search match drawn where the timeline sits: move the timeline out of its way.
      .onAppear { if !onOtherScreen { model.makeRoom(forMatches: matchRects(ox: ox, oy: oy, fw: fw, fh: fh), in: geo.size) } }
      .onChange(of: highlights) { _, _ in
        if !onOtherScreen { model.makeRoom(forMatches: matchRects(ox: ox, oy: oy, fw: fw, fh: fh), in: geo.size) }
      }
      .onChange(of: geo.size) { _, size in
        if !onOtherScreen { model.makeRoom(forMatches: matchRects(ox: ox, oy: oy, fw: fw, fh: fh), in: size) }
      }
      .gesture(
        DragGesture(minimumDistance: 4)
          .onChanged { v in
            let a = norm(v.startLocation), b = norm(v.location)
            model.dragSelection(from: a, to: b, bottom: oy + max(a.y, b.y) * fh, viewHeight: geo.size.height)
          }
          .onEnded { _ in model.endDragSelection(pictureSize: CGSize(width: fw, height: fh)) }
      )
    }
  }
}

/// Playback's drawing of the pointer up to the frame (always, not only in the debug view): the events of it and
/// of the frames in the few seconds before it, their times relative to its capture. Its path (moves blue, drags
/// orange: moved with a button held), fainter the longer before the capture; beside a transcript line, the mouse over
/// all of the line, whole from its start and fading only before it (`solidFrom`). Neither end is marked (it
/// ends where the pointer was at the capture). Clicks are small rings (a double click's second faint; right clicks purple; in the debug view
/// labelled with what was clicked and when), scrolls arrows. Off the frame (on another display): left out.
struct MouseTrail: View {
  /// How far back the trail goes, in seconds.
  nonisolated static let reach: TimeInterval = 6
  /// Times relative to the frame's capture, in order.
  let events: [InputRecorder.StoredEvent]
  let imageSize: CGSize
  let frame: CGRect
  /// Clicks labelled with what was clicked (its Accessibility role and title) and when: the debug view only.
  var labels = false
  /// A transcript line's start (ms from the frame): the trail is whole from there on (all the time someone is talking)
  /// and fades only before it. nil: whole at the capture, fading back from it.
  var solidFrom: Int? = nil

  var body: some View {
    Canvas { ctx, _ in
      guard !events.isEmpty, imageSize.width > 0, imageSize.height > 0 else { return }
      func at(_ e: InputRecorder.StoredEvent) -> CGPoint? {
        guard e.x >= 0, e.y >= 0, e.x <= imageSize.width, e.y <= imageSize.height else { return nil }
        return CGPoint(x: frame.minX + e.x / imageSize.width * frame.width, y: frame.minY + e.y / imageSize.height * frame.height)
      }
      // How opaque, by how long before the capture: whole at it, fading to faint at the reach.
      func opacity(_ ms: Int) -> Double {
        let d = min(1, (solidFrom.map { Double(max(0, $0 - ms)) } ?? abs(Double(ms))) / (Self.reach * 1000))
        return 0.1 + 0.9 * pow(1 - d, 1.5)
      }
      // The path: smoothed through the points (Catmull-Rom, as cubic curves), in pieces of one colour and fade,
      // drawn oldest first in a layer where each replaces what's under it (no darker spots where pieces meet or the
      // path crosses itself).
      var chains: [[(p: CGPoint, e: InputRecorder.StoredEvent)]] = [[]]
      for e in events {
        guard let p = at(e) else { if !(chains.last?.isEmpty ?? true) { chains.append([]) }; continue }
        // (Moves closer together than this add nothing but wiggles.)
        // (The last is kept: the trail ends where the pointer was at the capture.)
        if e.kind == .move || e.kind == .drag, e.ms != events.last?.ms, let q = chains[chains.count - 1].last?.p,
          hypot(p.x - q.x, p.y - q.y) < 4 { continue }
        chains[chains.count - 1].append((p, e))
      }
      // Smoothed: each move or drag pulled toward its neighbours (twice) where they're close, presses, releases and
      // scrolls staying put.
      for c in chains.indices where chains[c].count > 2 {
        for _ in 0..<2 {
          let pts = chains[c].map(\.p)
          // (Not where the points are far apart: that's a real turn, not jitter.)
          for i in 1..<(pts.count - 1) where (chains[c][i].e.kind == .move || chains[c][i].e.kind == .drag)
            && hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y) < 40 && hypot(pts[i + 1].x - pts[i].x, pts[i + 1].y - pts[i].y) < 40 {
            chains[c][i].p = CGPoint(x: (pts[i - 1].x + 2 * pts[i].x + pts[i + 1].x) / 4, y: (pts[i - 1].y + 2 * pts[i].y + pts[i + 1].y) / 4)
          }
        }
      }
      ctx.drawLayer { layer in
        layer.blendMode = .copy
        let style = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        for chain in chains where chain.count > 1 {
          var piece = Path()
          var key: (drag: Bool, fade: Int)?
          func finish() {
            guard let k = key, !piece.isEmpty else { return }
            let color: Color = k.drag ? .orange : .cyan
            layer.stroke(piece, with: .color(color.opacity(Double(k.fade) / 16)), style: style)
          }
          for i in 1..<chain.count {
            let (p0, p1) = (chain[i - 1].p, chain[i].p)
            let before = chain[max(0, i - 2)].p, after = chain[min(chain.count - 1, i + 1)].p
            // (Each control point no further from its end than a third of the way to the other, so a short
            // step beside a long one doesn't overshoot into a loop.)
            let span = hypot(p1.x - p0.x, p1.y - p0.y)
            func limited(_ dx: CGFloat, _ dy: CGFloat) -> CGVector {
              let len = hypot(dx, dy), most = span / 3
              return len > most && len > 0 ? CGVector(dx: dx * most / len, dy: dy * most / len) : CGVector(dx: dx, dy: dy)
            }
            let t0 = limited((p1.x - before.x) / 6, (p1.y - before.y) / 6), t1 = limited((after.x - p0.x) / 6, (after.y - p0.y) / 6)
            let c1 = CGPoint(x: p0.x + t0.dx, y: p0.y + t0.dy)
            let c2 = CGPoint(x: p1.x - t1.dx, y: p1.y - t1.dy)
            let (pe, e) = (chain[i - 1].e, chain[i].e)
            // (Dragging: from a press, through drags, to the release; not a click's press and release in one place.)
            let dragging = span >= 2 && (e.kind == .drag || (e.kind == .up && (pe.kind == .drag || pe.kind == .down)))
            let k = (drag: dragging, fade: max(1, Int((opacity((pe.ms + e.ms) / 2) * 16).rounded())))
            if key.map({ $0.drag != k.drag || $0.fade != k.fade }) ?? true {
              finish()
              piece = Path()
              piece.move(to: p0)
              key = k
            }
            piece.addCurve(to: p1, control1: c1, control2: c2)
          }
          finish()
        }
      }
      let shown = events.compactMap { e in at(e).map { (e, $0) } }
      for (e, p) in shown {
        let o = opacity(e.ms)
        switch e.kind {
        case .down:
          // (Small and thin, so they mark the click without hiding what was clicked.)
          let color: Color = e.button == 1 ? .purple : .red
          // (A double or triple click: just a faint thinner ring close outside the first.)
          for ring in 0..<max(1, min(e.clicks, 3)) {
            let r = 5.5 + Double(ring) * 2.5
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                       with: .color(color.opacity((ring == 0 ? 0.6 : 0.25) * o)), lineWidth: ring == 0 ? 1.25 : 0.75)
          }
          guard labels else { continue }
          let label = (e.target ?? "click") + String(format: "  %+.1fs", Double(e.ms) / 1000)
          ctx.draw(Text(label).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(.white.opacity(max(o, 0.35))),
                   at: CGPoint(x: p.x + 10, y: p.y - 10), anchor: .leading)
        case .scroll:
          // (Positive dy is content moving down: the arrow points the way it moved.)
          let up = e.dy > 0
          var arrow = Path()
          arrow.move(to: CGPoint(x: p.x, y: p.y + (up ? 8 : -8)))
          arrow.addLine(to: CGPoint(x: p.x, y: p.y + (up ? -8 : 8)))
          arrow.move(to: CGPoint(x: p.x - 4, y: p.y + (up ? -4 : 4)))
          arrow.addLine(to: CGPoint(x: p.x, y: p.y + (up ? -8 : 8)))
          arrow.addLine(to: CGPoint(x: p.x + 4, y: p.y + (up ? -4 : 4)))
          ctx.stroke(arrow, with: .color(.yellow.opacity(o)), lineWidth: 1.5)
        default:
          break
        }
      }
    }
  }
}

/// Playback's debug view (Option held): every OCR text box on the frame, outlined with its text (the page
/// address it matched in blue), and what's stored about the frame in a corner.
private struct OCRDebugOverlay: View {
  let boxes: [TextDatabase.TextBox]
  let info: [(key: String, value: String)]
  let link: CGRect?
  /// Where the frame is drawn.
  let frame: CGRect

  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(Array(boxes.enumerated()), id: \.offset) { _, b in
        let isLink = link == b.rect
        let r = CGRect(x: frame.minX + b.rect.minX * frame.width, y: frame.minY + b.rect.minY * frame.height,
                       width: b.rect.width * frame.width, height: b.rect.height * frame.height)
        Rectangle()
          .strokeBorder(isLink ? Color.blue : Color.green.opacity(0.8), lineWidth: isLink ? 2 : 1)
          .background(Color.green.opacity(0.06))
          .frame(width: max(r.width, 2), height: max(r.height, 2))
          .overlay(alignment: .topLeading) {
            Text(b.text)
              .font(.system(size: 9, design: .monospaced))
              .foregroundStyle(.white)
              .lineLimit(1)
              .padding(.horizontal, 2)
              .background(isLink ? Color.blue.opacity(0.85) : Color.black.opacity(0.7))
              .fixedSize()
              .offset(y: -12)
          }
          .offset(x: r.minX, y: r.minY)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text("Debug (Option) · \(boxes.count) text boxes").font(.system(size: 11, weight: .semibold))
        ForEach(Array(info.enumerated()), id: \.offset) { _, row in
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(row.key).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
            Text(row.value).textSelection(.enabled).lineLimit(3).frame(maxWidth: 420, alignment: .leading)
          }
          .font(.system(size: 10.5, design: .monospaced))
        }
      }
      .padding(10)
      .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.82)))
      .foregroundStyle(.white)
      .fixedSize()
      // At the right, below where address bars and title bars usually are.
      .frame(width: frame.width - 24, alignment: .trailing)
      .offset(x: frame.minX + 12, y: frame.minY + frame.height * 0.16)
    }
  }
}

/// The page's address on a frame: highlighted in blue under the pointer (a pointing hand), and a click
/// opens the page in the browser (leaving Playback).
private struct PageLinkArea: View {
  let url: URL
  let open: () -> Void
  @State private var hovering = false

  var body: some View {
    ZStack {
      Color.clear.contentShape(Rectangle())
      if hovering { MatchHighlight(tint: (0.25, 0.6, 1)).transition(.opacity) }
    }
    // Set on every move: SwiftUI puts the arrow back as the pointer moves, so a cursor pushed once on entry
    // doesn't stick.
    .onContinuousHover { phase in
      switch phase {
      case .active:
        if !hovering { withAnimation(.easeOut(duration: 0.12)) { hovering = true } }
        NSCursor.pointingHand.set()
      case .ended:
        withAnimation(.easeOut(duration: 0.12)) { hovering = false }
        NSCursor.arrow.set()
      }
    }
    .onDisappear { if hovering { NSCursor.arrow.set() } }
    .onTapGesture(perform: open)
    .help("Open \(url.absoluteString)")
  }
}

/// A search match on the frame: a yellow box whose outline has a soft bright pulse gliding around it
/// at a steady pace, so it's easy to spot on a busy screen. Still if the user prefers reduced motion.
/// Fades in when it first appears, instead of being there all at once.
struct FadesIn: ViewModifier {
  var duration = 0.25
  @State private var shown = false

  func body(content: Content) -> some View {
    content
      .opacity(shown ? 1 : 0)
      .onAppear { withAnimation(.easeOut(duration: duration)) { shown = true } }
  }
}

struct MatchHighlight: View {
  /// Dense pages retain every match, using a plain outline without per-box animation clocks.
  var animated = true
  /// Yellow for search matches; blue for a link under the pointer.
  var tint: (r: Double, g: Double, b: Double) = (1, 1, 0)
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Seconds per lap. The position is a fraction of the outline's length, so the speed is the same
  /// along long and short edges.
  private static let lap = 4.0
  /// The pulse: a bright head and a tail that fades out behind it, as fractions of the outline.
  private static let segments = 18
  private static let segmentLength = 0.011

  var body: some View {
    if !animated {
      box(position: nil)
    } else if reduceMotion {
      box(position: 0.15)
    } else {
      // Redrawn ~30 times a second while on screen; the position comes from the clock, so it never jumps.
      TimelineView(.animation(minimumInterval: 1 / 30)) { context in
        box(position: (context.date.timeIntervalSinceReferenceDate / Self.lap).truncatingRemainder(dividingBy: 1))
      }
    }
  }

  private func box(position: Double?) -> some View {
    let shape = RoundedRectangle(cornerRadius: 3)
    let color = Color(.sRGB, red: tint.r, green: tint.g, blue: tint.b)
    return shape.fill(color.opacity(0.3))
      .overlay(shape.strokeBorder(color.opacity(0.7), lineWidth: 2))
      .overlay {
        if let position {
          ZStack {
            ForEach(0..<Self.segments, id: \.self) { i in
              // Near-white at the head, easing into the outline's color toward the tail.
              let fade = 1 - Double(i) / Double(Self.segments)
              let w = 0.6 * fade * fade
              Arc(from: position - Double(i + 1) * Self.segmentLength, length: Self.segmentLength * 1.05)
                .stroke(Color(red: tint.r + (1 - tint.r) * w, green: tint.g + (1 - tint.g) * w,
                              blue: max(tint.b, 0.35) + (1 - max(tint.b, 0.35)) * w).opacity(0.25 + 0.75 * fade),
                        style: StrokeStyle(lineWidth: 3, lineCap: .butt))
            }
          }
        }
      }
      .shadow(color: color.opacity(0.6), radius: 3)
  }

  /// A stretch of the (inset) outline, `from` + `length` as fractions of its length, wrapping past the end.
  private struct Arc: Shape {
    let from: Double
    let length: Double

    func path(in rect: CGRect) -> Path {
      let outline = RoundedRectangle(cornerRadius: 3).inset(by: 1.25).path(in: rect)
      let a = from - floor(from), b = a + length
      var p = outline.trimmedPath(from: a, to: min(b, 1))
      if b > 1 { p.addPath(outline.trimmedPath(from: 0, to: b - 1)) }
      return p
    }
  }
}

extension FrameWithHighlights {
  /// Search matches (with their outlines) in screen points.
  func matchRects(ox: CGFloat, oy: CGFloat, fw: CGFloat, fh: CGFloat) -> [CGRect] {
    highlights.map { CGRect(x: ox + $0.minX * fw - 3, y: oy + $0.minY * fh - 2, width: $0.width * fw + 6, height: $0.height * fh + 4) }
  }
}

/// Region selection over the history before your recordings: the whole screen is the "frame".
private struct PrologueSelectionLayer: View {
  @ObservedObject var model: PlaybackModel

  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      let norm: (CGPoint) -> CGPoint = { p in
        CGPoint(x: min(max(p.x / max(1, size.width), 0), 1), y: min(max(p.y / max(1, size.height), 0), 1))
      }
      ZStack(alignment: .topLeading) {
        Color.clear.contentShape(Rectangle())
          .onTapGesture(coordinateSpace: .global) { p in model.clickedScreen(at: p) }
        // Search matches, as on a recording.
        ForEach(Array(model.prologueHighlights.enumerated()), id: \.offset) { _, r in
          MatchHighlight(animated: model.prologueHighlights.count <= 8)
            .frame(width: r.width * size.width + 6, height: r.height * size.height + 4)
            .offset(x: r.minX * size.width - 3, y: r.minY * size.height - 2)
            .allowsHitTesting(false)
        }
        SelectionOverlay(model: model, frameRect: CGRect(origin: .zero, size: size), containerSize: size)
        // A range of the history but no region: the whole screen is what gets saved.
        ClipToolbar(model: model)
          .frame(width: size.width, height: size.height)
      }
      .onAppear { model.prologueSceneSize = size }
      .onChange(of: size) { _, s in model.prologueSceneSize = s }
      .gesture(
        DragGesture(minimumDistance: 4)
          .onChanged { v in
            let a = norm(v.startLocation), b = norm(v.location)
            model.dragSelection(from: a, to: b, bottom: max(a.y, b.y) * size.height, viewHeight: size.height)
          }
          .onEnded { _ in model.endDragSelection(pictureSize: size) }
      )
    }
  }
}

/// "Press esc to exit · Drag to select a region", for a moment after a click.
private struct ClickHint: View {
  var body: some View {
    HStack(spacing: 10) {
      key("esc")
      Text("to exit").foregroundStyle(.secondary)
      Text("·").foregroundStyle(.tertiary)
      Image(systemName: "rectangle.dashed").foregroundStyle(.secondary)
      Text("Drag to select a region").foregroundStyle(.secondary)
    }
    .font(.system(size: 13))
    .padding(.horizontal, 16).padding(.vertical, 10)
    .background(Capsule().fill(.ultraThinMaterial))
    .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
    .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    .environment(\.colorScheme, .dark)
  }

  private func key(_ k: String) -> some View {
    Text(k).font(.system(size: 12, weight: .medium))
      .padding(.horizontal, 7).padding(.vertical, 3)
      .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.12)))
      .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.white.opacity(0.2)))
  }
}

/// What's left of the search bar and timeline while a selection needs the space: click to restore.
private struct ChromeNub: View {
  @ObservedObject var model: PlaybackModel
  var help = "Show search and timeline"
  var action: (() -> Void)? = nil
  @State private var hover = false
  private static let fmt = TimeFormat.seconds

  var body: some View {
    Button { action.map { $0() } ?? model.setChromeCollapsed(false) } label: {
      HStack(spacing: 6) {
        Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold))
        if let t = model.currentTime {
          Text(Self.fmt.string(from: t)).font(.system(size: 11, weight: .medium).monospacedDigit())
        }
      }
      .foregroundStyle(.white.opacity(hover ? 1 : 0.8))
      .padding(.horizontal, 12).frame(height: 24)
      .background(Capsule().fill(Color(white: hover ? 0.22 : 0.13)))
      .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
    }
    .buttonStyle(.plain)
    .onHover { hover = $0 }
    .help(help)
  }
}

enum SelectionCorner {
  case topLeft, topRight, bottomLeft, bottomRight
  var isRight: Bool { self == .topRight || self == .bottomRight }
  var isBottom: Bool { self == .bottomLeft || self == .bottomRight }
}

/// The rubber band, a dimmed surround, and Copy Text / Copy Image buttons.
private struct SelectionOverlay: View {
  @ObservedObject var model: PlaybackModel
  let frameRect: CGRect
  let containerSize: CGSize

  /// Space reserved at the bottom for the search bar and timeline.
  private var bottomChrome: CGFloat { model.chromeCollapsed ? 44 : PlaybackModel.bottomChromeHeight }
  private let gap: CGFloat = 8

  private var toolbar: some View {
    HStack(spacing: 6) {
      if !model.hasClip, let fb = model.copyFeedback, model.selectionCorner.isRight {
        Text(fb).font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 4)
      }
      if model.hasClip {
        ClipSummary(model: model)
        ClipButtons(model: model)
      } else {
        ToolbarButton(title: "Copy Image", symbol: "photo", shortcut: "⌘C") { model.copySelectionAsImage() }
        ToolbarButton(title: "Copy Text", symbol: "text.viewfinder", shortcut: "⇧⌘C") { model.copySelectionAsText() }
        // (Bookmarks are of your recordings, not of the history before them.)
        ToolbarButton(title: "Bookmark", symbol: "bookmark", shortcut: "⌘B") { model.bookmarkSelection() }
          .disabled(model.prologue != nil)
      }
      ToolbarCloseButton(help: "Clear selection (Esc)") { model.selection = nil }
      if !model.hasClip, let fb = model.copyFeedback, !model.selectionCorner.isRight {
        Text(fb).font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 4)
      }
    }
    .toolbarCapsule()
  }

  /// Top-left point for the toolbar: just outside the corner where the drag ended, aligned to
  /// that side; flipped inside the selection when outside would leave the screen or cover the
  /// search bar and timeline.
  private func toolbarOrigin(for r: CGRect, size: CGSize) -> CGPoint {
    let w = size.width, h = size.height
    let corner = model.selectionCorner
    var x = corner.isRight ? r.maxX - w : r.minX
    var y: CGFloat
    if corner.isBottom {
      y = r.maxY + gap
      if y + h > containerSize.height - bottomChrome { y = r.maxY - h - gap }  // inside, bottom
    } else {
      y = r.minY - h - gap
      if y < gap { y = r.minY + gap }  // inside, top
    }
    x = min(max(x, gap), containerSize.width - w - gap)
    y = min(max(y, gap), containerSize.height - h - gap)
    return CGPoint(x: x, y: y)
  }

  var body: some View {
    if let sel = model.selection {
      let r = CGRect(x: frameRect.minX + sel.minX * frameRect.width, y: frameRect.minY + sel.minY * frameRect.height,
                     width: sel.width * frameRect.width, height: sel.height * frameRect.height)
      ZStack(alignment: .topLeading) {
        // Dim everything but the selection.
        Path { p in
          p.addRect(CGRect(origin: .zero, size: containerSize))
          p.addRect(r)
        }
        .fill(Color.black.opacity(0.35), style: FillStyle(eoFill: true))
        .allowsHitTesting(false)

        Rectangle()
          .strokeBorder(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
          .frame(width: r.width, height: r.height)
          .offset(x: r.minX, y: r.minY)
          .allowsHitTesting(false)

        // Alignment guides get the toolbar's real size, so it can sit flush with the corner.
        toolbar
          .fixedSize()
          .alignmentGuide(.leading) { d in -toolbarOrigin(for: r, size: CGSize(width: d.width, height: d.height)).x }
          .alignmentGuide(.top) { d in -toolbarOrigin(for: r, size: CGSize(width: d.width, height: d.height)).y }
      }
      .environment(\.colorScheme, .dark)
    }
  }
}

/// Save Video / Copy Video for the time range picked on the timeline.
private struct ClipButtons: View {
  @ObservedObject var model: PlaybackModel

  var body: some View {
    ToolbarButton(title: "Save Video", symbol: "square.and.arrow.down", shortcut: "⌘S") { model.saveClip() }
      .disabled(model.exportingClip)
    ToolbarButton(title: "Copy Video", symbol: "film", shortcut: "⌘C") { model.copyClip() }
      .disabled(model.exportingClip)
  }
}

/// The time range's actions, centered on the screen (no region selected: the whole screen).
private struct ClipToolbar: View {
  @ObservedObject var model: PlaybackModel

  var body: some View {
    // Only for the whole screen: with a region selected, its own toolbar has the video buttons.
    if model.hasClip, model.selection == nil { bar }
  }

  private var bar: some View {
    HStack(spacing: 6) {
      ClipSummary(model: model)
      ClipButtons(model: model)
      ToolbarCloseButton(help: "Clear the time range (Esc)") { model.clearClip() }
    }
    .toolbarCapsule()
    .environment(\.colorScheme, .dark)
    .fixedSize()
  }
}

/// The time range being exported (or how the export went), in a toolbar.
private struct ClipSummary: View {
  @ObservedObject var model: PlaybackModel

  var body: some View {
    Text(model.copyFeedback ?? model.clipSummary)
      .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
      .padding(.horizontal, 6)
  }
}

/// The ✕ at the end of a toolbar.
private struct ToolbarCloseButton: View {
  let help: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26)
    }
    .buttonStyle(.plain)
    .help(help)
  }
}

/// How wide the date row's left and right ends are.
struct EndWidthsKey: PreferenceKey {
  static let defaultValue: [CGFloat] = [0, 0]
  static func reduce(value: inout [CGFloat], nextValue: () -> [CGFloat]) {
    let n = nextValue()
    value = [max(value[0], n[0]), max(value[1], n[1])]
  }
}

/// For `blurredUnderEnds`: opaque over the two ends of a strip (or, `ends` false, over the middle), fading
/// between over `fade` points.
private struct EndsMask: View {
  let left: CGFloat
  let right: CGFloat
  let ends: Bool
  static let fade: CGFloat = 16

  var body: some View {
    GeometryReader { geo in
      let w = max(1, geo.size.width)
      let a = min(left, w / 2) / w, b = min(left + Self.fade, w / 2) / w
      let c = max(w - right - Self.fade, w / 2) / w, d = max(w - right, w / 2) / w
      let on = ends ? Color.black : Color.clear, off = ends ? Color.clear : Color.black
      LinearGradient(stops: [
        .init(color: left > 0 ? on : off, location: 0), .init(color: left > 0 ? on : off, location: a), .init(color: off, location: b),
        .init(color: off, location: c), .init(color: right > 0 ? on : off, location: d), .init(color: right > 0 ? on : off, location: 1),
      ], startPoint: .leading, endPoint: .trailing)
    }
  }
}

extension View {
  /// The timeline's labels where the date row's two ends lie over them: blurred for `left` points from the
  /// left edge and `right` from the right (the row's 16 of padding and a little more included), so they
  /// don't read through the row's text.
  func blurredUnderEnds(left: CGFloat, right: CGFloat) -> some View {
    let l = left > 0 ? left + 28 : 0, r = right > 0 ? right + 28 : 0
    return ZStack {
      mask(EndsMask(left: l, right: r, ends: false))
      blur(radius: 3).mask(EndsMask(left: l, right: r, ends: true).padding(.vertical, -8))
    }
  }

  /// Marks one end of the date row: how wide it is goes up to `labelsBehind`.
  func reportingEndWidth(left: Bool) -> some View {
    background(GeometryReader { g in Color.clear.preference(key: EndWidthsKey.self, value: left ? [g.size.width, 0] : [0, g.size.width]) })
  }

  /// The timeline's labels, `top` points down, behind everything else in the HUD (the date row and the
  /// tooltip lie over them) and blurred under the date row's two ends.
  func labelsBehind<Labels: View>(top: CGFloat, @ViewBuilder _ labels: @escaping () -> Labels) -> some View {
    backgroundPreferenceValue(EndWidthsKey.self) { widths in
      VStack(spacing: 0) {
        labels().frame(height: 12).blurredUnderEnds(left: widths[0], right: widths[1]).padding(.top, top)
        Spacer(minLength: 0)
      }
      .allowsHitTesting(false)
    }
  }

  /// Reports the view's height, when it appears and whenever it changes.
  func measuringHeight(_ report: @escaping (CGFloat) -> Void) -> some View {
    background(GeometryReader { g in
      Color.clear
        .onAppear { report(g.size.height) }
        .onChange(of: g.size.height) { _, h in report(h) }
    })
  }
}

private extension View {
  /// The dark rounded box the selection and clip toolbars sit in.
  func toolbarCapsule() -> some View {
    padding(5)
      .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.13)))
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.12)))
  }
}

private struct ToolbarButton: View {
  let title: String
  let symbol: String
  let shortcut: String
  let action: () -> Void
  @State private var hover = false
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    let hover = self.hover && enabled
    return Button(action: action) {
      HStack(spacing: 5) {
        Image(systemName: symbol)
        Text(title)
        if !shortcut.isEmpty {
          Text(shortcut)
            .font(.system(size: 11).monospaced())
            .foregroundStyle(hover ? Color.white.opacity(0.75) : Color.secondary)
        }
      }
      .font(.system(size: 12, weight: .medium))
      .padding(.horizontal, 9).frame(height: 26)
      .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Color.accentColor : Color.white.opacity(0.08)))
      .opacity(enabled ? 1 : 0.4)
    }
    .buttonStyle(.plain)
    .onHover { self.hover = $0 }
    .help(shortcut.isEmpty ? title : "\(title) (\(shortcut))")
  }
}

/// Captions of what was being said, subtitle style.
private struct CaptionsView: View {
  let lines: [Caption]
  /// Search words to pick out in the captions.
  let terms: [String]
  /// Speakers' colors (`PlaybackModel.speakerColors`).
  let colors: SpeakerColors
  /// Speakers' names (given or suggested).
  let names: SpeakerNames
  /// A line was clicked: open the full transcript there.
  let open: (Caption) -> Void
  @State private var hover = false

  var body: some View {
    VStack(spacing: 2) {
      ForEach(lines) { c in
        CaptionText.line(c, terms: terms, colors: colors, name: names.name(for: c))
          .font(.system(size: 17, weight: .medium))
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
          .lineLimit(3)
          .onTapGesture { open(c) }
      }
    }
    .padding(.horizontal, 14).padding(.vertical, 7)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(hover ? 0.85 : 0.72)))
    // No wider than the search bar under it: the agents' tasks sit beside that.
    .frame(maxWidth: 600)
    .contentShape(Rectangle())
    .onHover { hover = $0 }
    .help("Show the transcript")
    .accessibilityLabel(lines.map(\.text).joined(separator: " "))
  }
}

/// The colors of a day's speakers: lines with a name (given or suggested) take that name's color, so
/// a name looks the same everywhere, even across voice numbers; others take their voice's
/// (`Caption.speakerSlots`). A name's color is the one its voice has on most of its lines.
struct SpeakerColors: Equatable, Sendable {
  var bySpeaker: [Int: Int] = [:]
  var byName: [String: Int] = [:]

  init() {}

  /// `keeping`: the colors names already have (see `Caption.speakerSlots`); they don't change with the count.
  init(slots: [Int: Int], captions: [Caption], names: SpeakerNames, keeping: [String: Int] = [:]) {
    bySpeaker = slots
    var votes: [String: [Int: Int]] = [:]
    for c in captions where c.source == .system {
      guard let s = c.speaker, let n = names.name(for: c)?.name else { continue }
      let slot = slots[s] ?? CaptionText.fallbackSlot(s)
      votes[n, default: [:]][slot, default: 0] += 1
    }
    byName = votes.mapValues { $0.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key }
    for (name, slot) in keeping where byName[name] != nil { byName[name] = slot }
  }

  /// White for the microphone (the user); gray for what the Mac played when the speaker isn't known.
  func color(for c: Caption, name: String?) -> Color {
    guard c.source == .system else { return .white }
    if let name, let slot = byName[name] { return CaptionText.color(slot: slot) }
    return CaptionText.color(forSpeaker: c.speaker, slots: bySpeaker)
  }
}

/// Caption text in its speaker's color, with search words picked out.
enum CaptionText {
  /// Your side of a meeting: a mic, in white. What the Mac played: no icon, in the speaker's color. A line that
  /// was sung (`Caption.isMusic`) has a note before it.
  /// (gray when the speaker isn't known). With a `name`, it comes first ("Priya: …"): solid when the
  /// user gave it, faded when it's suggested (or an agent's guess). Refined text replaces the original.
  /// `showsName` false: the name only sets the color, and there's no mic (the transcript shows names, and
  /// the mic, in a column of their own).
  static func line(_ c: Caption, terms: [String], colors: SpeakerColors,
                   name: (name: String, kind: SpeakerNames.Kind)?, showsName: Bool = true) -> Text {
    let color = colors.color(for: c, name: name?.name)
    var out = Text("")
    if c.source == .microphone, showsName {
      out = Text(Image(systemName: "mic.fill")).foregroundColor(Color.white.opacity(0.7)) + Text(" ")
    }
    // Sung, not said (lyrics): a note before it, in the line's own color.
    if c.isMusic { out = out + Text(Image(systemName: "music.note")).foregroundColor(color.opacity(0.75)) + Text(" ") }
    if let name, showsName { out = out + label(name.name, kind: name.kind, color: color) + Text(" ") }
    return out + highlighted(c.text, terms: terms, color: color)
  }

  /// A speaker's name as it leads their line ("Priya:"; in the transcript's names column, without the
  /// colon): bold, faded unless the user gave it.
  static func label(_ name: String, kind: SpeakerNames.Kind, color: Color, colon: Bool = true) -> Text {
    Text(colon ? name + ":" : name).bold().foregroundColor(kind == .user ? color : color.opacity(0.5))
  }

  /// Light tints that stay readable on the captions' dark backing even over a white frame (WCAG AA,
  /// 4.5:1) and on the transcript card (7:1); see `CaptionColorTests`. No yellow: that's search hits.
  static let speakerColors: [(r: Double, g: Double, b: Double)] = [
    (0.55, 0.83, 1.00),  // sky
    (1.00, 0.70, 0.84),  // pink
    (0.56, 0.95, 0.70),  // mint
    (1.00, 0.76, 0.55),  // peach
    (0.80, 0.74, 1.00),  // lavender
    (0.55, 0.95, 0.95),  // aqua
  ]

  /// A speaker's color: their slot from their voice (`Caption.speakerSlots`), else one from their number.
  static func color(forSpeaker speaker: Int?, slots: [Int: Int] = [:]) -> Color {
    guard let speaker else { return unknownSpeaker }
    return color(slot: slots[speaker] ?? fallbackSlot(speaker))
  }

  /// A line whose speaker couldn't be told (too short, or too unlike anyone): gray. White is the user's.
  static let unknownSpeaker = Color(.sRGB, white: 0.62)

  static func fallbackSlot(_ speaker: Int) -> Int {
    ((speaker % speakerColors.count) + speakerColors.count) % speakerColors.count
  }

  static func color(slot: Int) -> Color {
    let c = speakerColors[slot % speakerColors.count]
    return Color(.sRGB, red: c.r, green: c.g, blue: c.b)
  }

  /// Words that start with a search term in bold yellow, like the result previews; the rest in `color`.
  static func highlighted(_ text: String, terms: [String], color: Color) -> Text {
    guard !terms.isEmpty else { return Text(text).foregroundColor(color) }
    // (The same words the search marks elsewhere: not "today" for "to", nor every stray "the".)
    var out = Text(""), at = text.startIndex
    for r in MatchWords.ranges(in: text, terms: terms, near: MatchWords.near(for: [text], terms: terms)) {
      out = out + Text(String(text[at..<r.lowerBound])).foregroundColor(color) + Text(String(text[r])).bold().foregroundColor(.yellow)
      at = r.upperBound
    }
    return out + Text(String(text[at...])).foregroundColor(color)
  }
}

/// The whole stretch of speech around a clicked caption: every line with its time and source; the
/// line at the frame shown is highlighted, and clicking a line goes there.
struct TranscriptCard: View {
  @ObservedObject var model: PlaybackModel
  /// Consecutive lines by the same speaker already shown as one (`PlaybackModel.transcriptLines`).
  let lines: [Caption]
  let focus: TimeInterval
  /// The line last clicked, and the frame that click went to: it stays highlighted while that
  /// frame is shown (the nearest frame can be closer to a neighboring line, or outside it).
  @State private var picked: (id: String, position: Int)?
  /// Where a ⇧-click range starts: the line last clicked (or ⌘-clicked).
  @State private var anchor: String?
  @ObservedObject private var agents = AgentRunner.shared
  @ObservedObject private var refinements = TranscriptRefinements.shared

  /// The lines to refine: the picked ones (two or more), else all of them.
  private var linesToRefine: [Caption] {
    let picked = lines.filter { model.transcriptSelection.contains($0.id) }
    return picked.count > 1 ? picked : lines
  }

  /// The task that refined these lines (most of them), whose answer is their summary.
  private var refineTask: AgentTask? {
    let ids = lines.compactMap(\.refineTask)
    guard let id = Dictionary(grouping: ids, by: { $0 }).max(by: { $0.value.count < $1.value.count })?.key else { return nil }
    return agents.tasks.first { $0.id.string == id }
  }

  /// The summary: the meeting's own (a refinement that split or merged transcripts gives each one its own),
  /// else the answer of the task that refined these lines.
  private var summary: AgentAnswer? {
    if let json = model.transcriptMeeting?.summary {
      let answer = AgentAnswer.parse(json)
      if !answer.blocks.isEmpty { return answer }
    }
    return refineTask?.answer
  }

  /// The transcript's name: its meeting's title, else the name the task that refined it gave it (refined
  /// before there were meetings). Nil while it has neither.
  private var title: String? {
    if let t = model.transcriptMeeting?.title { return t }
    guard let task = refineTask, task.state.isFinished, task.transcript != nil,
      !task.prompt.hasPrefix("Refine the transcript from") else { return nil }
    return task.prompt
  }

  /// Width of the names column: the widest name shown (so every line's text starts in one place).
  private var nameWidth: CGFloat {
    let font = NSFont.boldSystemFont(ofSize: 14)
    // (Your own lines have a mic before the name.)
    // (Each distinct name measured once, not once a line.)
    var widths: [String: CGFloat] = [:]
    var widest: CGFloat = 0
    for c in lines {
      guard let name = model.speakerName(for: c)?.name else { continue }
      let w = widths[name] ?? (name as NSString).size(withAttributes: [.font: font]).width
      widths[name] = w
      widest = max(widest, w + (c.source == .microphone ? Self.micWidth : 0))
    }
    return min(170, max(46, ceil(widest) + 2))
  }

  /// Refine (an agent cleans up the text and names the speakers) while nothing here is refined, and its
  /// progress while it runs; Transcript/Summary once it's done.
  /// Transcript or Summary, once there's a summary (a refined transcript's).
  @ViewBuilder private var tabPicker: some View {
    if let answer = summary, !answer.blocks.isEmpty {
      Picker("", selection: $model.transcriptTab) {
        Text("Transcript").tag(PlaybackModel.TranscriptTab.transcript)
        Text("Summary").tag(PlaybackModel.TranscriptTab.summary)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .fixedSize()
    }
  }

  /// The summary, when its tab is the one showing.
  private var summaryShown: AgentAnswer? {
    guard model.transcriptTab == .summary, let answer = summary, !answer.blocks.isEmpty else { return nil }
    return answer
  }

  @ViewBuilder private var refineControls: some View {
    if lines.contains(where: { $0.rowIDs.contains(where: refinements.refining.contains) }) {
      HStack(spacing: 4) {
        ProgressView().controlSize(.small)
        Text("Refining…").font(.callout).foregroundStyle(.secondary)
      }
      .help("An agent is cleaning up this transcript and working out who's speaking (see its task by the search bar)")
    } else if agents.commandLineAgent != nil, !lines.contains(where: \.isRefined) {
      let count = linesToRefine.count
      Button {
        model.refineTranscript(linesToRefine)
      } label: {
        Label(count < lines.count ? "Refine \(count) Lines" : "Refine", systemImage: "sparkles").font(.callout)
      }
      .buttonStyle(.borderless)
      .help("Have \(agents.commandLineAgent?.name ?? "an agent") clean up the text and name the speakers, from what was said and what was on screen")
    }
  }

  /// The line under the pointer (shows "Name…" on unnamed lines), and the one being named.
  @State private var hovered: String?
  @State private var naming: String?

  /// The mic in the names column (your side of a call), with the gap after it.
  private static let micWidth: CGFloat = 17

  /// The speaker's name before a line (after a mic, on your own lines), or "Name…" while the pointer is over an unnamed one: click to
  /// name them, right there (a popover would point at the wrong place once the line scrolls). A name the
  /// user gave is solid; a suggested one (same voice) is faded.
  @ViewBuilder private func nameButton(_ c: Caption) -> some View {
    let name = model.speakerName(for: c)
    let mine = c.source == .microphone
    Button { naming = c.id } label: {
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        if let name {
          CaptionText.label(name.name, kind: name.kind, color: model.speakerColors.color(for: c, name: name.name), colon: false)
            .font(.system(size: 14))
            .fixedSize(horizontal: false, vertical: true)
        } else if !mine {
          Text("Name…").font(.system(size: 12)).foregroundStyle(.secondary)
            .opacity(hovered == c.id ? 1 : 0)
        }
        // (The mic stays at the right of the column, next to the text, with or without a name.)
        if mine {
          Spacer(minLength: 0)
          Image(systemName: "mic.fill").font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.7))
        }
      }
      // (The whole cell takes the click.)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .opacity(naming == c.id ? 0 : 1)
    .help(name.map { $0.kind == .user ? "\($0.name) (named by you). Click to change." : "Probably \($0.name) (same voice). Click to confirm or change." }
          ?? "Name this speaker")
  }

  /// The panel for naming a line's speaker, over its name.
  private func nameEditor(_ c: Caption) -> some View {
    let name = model.speakerName(for: c)
    return SpeakerNameEditor(initial: name?.name ?? "", isGiven: name?.kind == .user, known: model.speakerNames.ranked(for: c)) { new in
      if let new {
        // Picked lines including this one: name them all; else just this line.
        let rows = model.transcriptSelection.contains(c.id) && model.transcriptSelection.count > 1
          ? lines.filter { model.transcriptSelection.contains($0.id) }.flatMap(\.rowIDs) : c.rowIDs
        model.nameSpeaker(new.name, rows: rows)
      }
      naming = nil
      // The name field took the keyboard; give it back to Playback (Esc must still close it).
      model.reclaimFocus()
    }
    .frame(width: 220)
    .padding(8)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.17)))
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.12)))
    .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
  }

  /// Each shown row's frame in the list (for dragging over lines to pick them).
  /// (Kept in a box, not as view state: the frames change with every scroll step, and nothing drawn
  /// depends on them, so they mustn't make the whole card draw again.)
  @State private var rowFrames = RowFrameBox()
  private final class RowFrameBox { var frames: [String: CGRect] = [:] }
  /// A drag over the lines: the line it started on, and the lines picked before it (kept with ⌘).
  @State private var drag: (start: String, kept: Set<String>)?

  private struct RowFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
      value.merge(nextValue()) { $1 }
    }
  }

  /// The line at a height in the list (the first or last one when above or below them all).
  private func line(atY y: CGFloat) -> String? {
    let shown = lines.compactMap { c in rowFrames.frames[c.id].map { (c.id, $0) } }
    if let hit = shown.first(where: { y >= $0.1.minY && y < $0.1.maxY }) { return hit.0 }
    guard let top = shown.min(by: { $0.1.minY < $1.1.minY }), let bottom = shown.max(by: { $0.1.maxY < $1.1.maxY }) else { return nil }
    return y < top.1.minY ? top.0 : y >= bottom.1.maxY ? bottom.0 : nil
  }

  /// The one line to highlight: the clicked one while its frame is shown, else the latest line
  /// that was being said at the frame shown.
  private var highlighted: String? {
    if let picked, picked.position == model.position { return picked.id }
    guard let t = model.currentTime?.timeIntervalSince1970 else { return nil }
    return lines.last { $0.start <= t + 0.5 && $0.end >= t - 2.5 }?.id
  }

  /// Copy: the icon copies what's picked (all the lines with none picked; on the Summary tab, the summary); its caret
  /// offers each of them, and the transcript with a screenshot at each line. While the screenshots are gathered, how
  /// far along. In its own window ⌘C and ⌘A are here too (in Playback, Playback takes them).
  @ViewBuilder private var copyMenu: some View {
    let picked = model.transcriptSelection.count
    if let progress = model.copyingScreenshots {
      ProgressView(value: progress).progressViewStyle(.circular).controlSize(.small)
        .help("Copying the transcript with screenshots…")
    } else {
      Menu {
        if summaryShown != nil { Button("Copy Summary") { copySummary() } }
        Button(picked > 1 ? "Copy \(picked) Lines" : "Copy Line") { model.copyTranscript() }
          .disabled(picked == 0)
        Button("Copy Transcript") { model.copyTranscript(all: true) }
        Divider()
        if picked > 0 {
          Button(picked > 1 ? "Copy \(picked) Lines with Screenshots" : "Copy Line with Screenshot") {
            model.copyTranscriptWithScreenshots(all: false)
          }
        }
        Button("Copy Transcript with Screenshots") { model.copyTranscriptWithScreenshots() }
      } label: {
        Image(systemName: "doc.on.doc").font(.callout)
      } primaryAction: {
        if summaryShown != nil { copySummary() } else { model.copyTranscript(all: picked == 0) }
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.visible)
      .fixedSize()
      .help(summaryShown != nil ? "Copy the summary"
            : picked == 0
            ? "Copy the whole transcript. Click a line to pick it, drag over lines or ⇧-click for a range, ⌘-click to add or remove lines, ⌘A for all."
            : "Copy the picked lines (⌘C)")
      .background {
        // (In its own window there's no Playback to take ⌘C and ⌘A.)
        if model.isStandalone {
          Group {
            Button("") { if summaryShown != nil { copySummary() } else { model.copyTranscript(all: picked == 0) } }
              .keyboardShortcut("c", modifiers: .command)
            Button("") { model.selectAllTranscript() }
              .keyboardShortcut("a", modifiers: .command)
          }
          .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
      }
    }
  }

  private func copySummary() {
    guard let summary = summaryShown else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(summary.plainText, forType: .string)
  }

  private static let time = TimeFormat.seconds
  /// The lines' or summary's height when there are both (the card's most, less its header).
  private static let tabbedHeight: CGFloat = 460

  var body: some View {
    let terms = TextDatabase.queryTerms(model.query)
    let current = highlighted
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Image(systemName: model.transcriptMeeting?.kind?.symbol ?? "captions.bubble").foregroundStyle(.secondary)
        Text(title ?? "Transcript").font(.headline).lineLimit(1)
          .help(title ?? "")
        if let first = lines.first, let last = lines.last {
          Text("\(TimeFormat.dayMinutes(Date(timeIntervalSince1970: first.start))) – \(Self.time.string(from: Date(timeIntervalSince1970: last.end)))")
            .font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        refineControls
        copyMenu
        tabPicker
        if !model.isStandalone, let popOut = model.popOutTranscript, let time = model.transcriptTime {
          Button { popOut(time) } label: { Image(systemName: "arrow.up.forward.square").font(.system(size: 14, weight: .medium)) }
            .buttonStyle(.plain)
            .help("Open this transcript in its own window (it keeps updating as more is said)")
        }
        // (In its own window, the window's close button does this.)
        if !model.isStandalone {
          Button { model.transcriptTime = nil } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)) }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
      }
      .padding(.horizontal, 16).padding(.vertical, 12)
      if let error = refinements.error {
        Text(error).font(.caption).foregroundStyle(.orange).padding(.horizontal, 16).padding(.bottom, 8)
      }
      Divider()
      // With a summary, both tabs get the same height, so switching between them doesn't move the card.
      let tabbed = summary.map { !$0.blocks.isEmpty } ?? false
      if model.transcriptTab == .summary, let answer = summary {
        if model.isStandalone {
          // (In its own window: as tall as the window.)
          GeometryReader { g in
            AgentAnswerView(answer: answer, model: model, maxHeight: max(100, g.size.height - 28))
              .padding(.horizontal, 16).padding(.vertical, 14)
          }
        } else {
          AgentAnswerView(answer: answer, model: model, maxHeight: Self.tabbedHeight - 28)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(height: Self.tabbedHeight, alignment: .top)
        }
      } else {
      // (Measured once here, not again for every row.)
      let nameWidth = nameWidth
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { c in
              row(c, terms: terms, isNow: c.id == current, nameWidth: nameWidth)
                .id(c.id)
                .zIndex(naming == c.id ? 1 : 0)
                .background(GeometryReader { g in
                  Color.clear.preference(key: RowFrames.self, value: [c.id: g.frame(in: .named("transcriptLines"))])
                })
                .background {
                  // (In its own window, the one line picked: where it is, for the preview of the screen beside it.)
                  if model.isStandalone, model.transcriptSelection == [c.id] {
                    GeometryReader { g in
                      let y = g.frame(in: .global).midY
                      Color.clear
                        .onAppear { model.linePreview = .init(time: c.start, end: c.end, y: y, source: c.source, apps: c.apps, microphone: c.microphone) }
                        .onChange(of: y) { _, y in model.linePreview = .init(time: c.start, end: c.end, y: y, source: c.source, apps: c.apps, microphone: c.microphone) }
                        .onDisappear { if model.linePreview?.time == c.start { model.linePreview = nil } }
                    }
                  }
                }
            }
          }
          .coordinateSpace(name: "transcriptLines")
          .onPreferenceChange(RowFrames.self) { rowFrames.frames = $0 }
          .onChange(of: model.transcriptSelection) { _, picked in if picked.count != 1 { model.linePreview = nil } }
          // Drag over lines to pick them (with ⌘, added to those already picked).
          .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named("transcriptLines"))
              .onChanged { v in
                if drag == nil, let start = line(atY: v.startLocation.y) {
                  drag = (start, NSEvent.modifierFlags.contains(.command) ? model.transcriptSelection : [])
                  anchor = start
                }
                guard let d = drag, let end = line(atY: v.location.y),
                  let i = lines.firstIndex(where: { $0.id == d.start }), let j = lines.firstIndex(where: { $0.id == end })
                else { return }
                model.transcriptSelection = d.kept.union(lines[min(i, j)...max(i, j)].map(\.id))
                proxy.scrollTo(end)  // past the top or bottom: bring the next lines in
              }
              .onEnded { _ in drag = nil }
          )
          .padding(.vertical, 6)
        }
        .modifier(EndAnchor(atEnd: lines.last.map { $0.start <= focus + 0.01 } == true))
        .onAppear {
          if let target = lines.last(where: { $0.start <= focus + 0.01 }) ?? lines.first {
            proxy.scrollTo(target.id, anchor: .center)
          }
        }
      }
      .frame(height: model.isStandalone ? nil : tabbed ? Self.tabbedHeight : nil)
      .frame(maxHeight: model.isStandalone ? .infinity : nil)
      }
    }
    .modifier(CardFrame(fillsWindow: model.isStandalone))
    // While it's open, what's being said right now is worked out and shown too.
    .onAppear { LiveCaptions.shared.viewerAppeared() }
    .onDisappear { LiveCaptions.shared.viewerGone() }
    .onReceive(LiveCaptions.shared.$lines) { model.liveCaptions = $0 }
  }

  /// Where the lines start out and what stays put as they grow. Opened on the last line, at the end; otherwise where
  /// it's scrolled to (to the line opened on): kept at the end then too, the lines being of all heights, the ones not
  /// drawn yet only guessed at, it came out at the wrong line, often the end, a long way from it. Scrolled to the end,
  /// it stays at the end as new lines come in (macOS 15 on: before, only when opened there).
  private struct EndAnchor: ViewModifier {
    let atEnd: Bool
    func body(content: Content) -> some View {
      if #available(macOS 15.0, *) {
        content
          .defaultScrollAnchor(atEnd ? .bottom : nil, for: .initialOffset)
          .defaultScrollAnchor(.bottom, for: .sizeChanges)
      } else {
        content.defaultScrollAnchor(atEnd ? .bottom : nil)
      }
    }
  }

  /// In Playback: a card of a fixed width, as tall as its lines up to a limit. In a window of its own:
  /// the window's whole content, whatever size it's dragged to.
  private struct CardFrame: ViewModifier {
    let fillsWindow: Bool

    func body(content: Content) -> some View {
      if fillsWindow {
        content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      } else {
        content
          .frame(width: 640)
          .frame(maxHeight: 520)
          .fixedSize(horizontal: false, vertical: true)
          .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.12)))
          .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.1)))
          .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
      }
    }
  }

  private func row(_ c: Caption, terms: [String], isNow: Bool, nameWidth: CGFloat) -> some View {
    // Naming: a small panel over the name and the text beside it, lined up with the names column (row
    // padding, time column, spacing). It's inside the row, which grows to hold it, so its buttons get its
    // clicks (hanging over the next rows, clicks went to them); the text doesn't move sideways.
    ZStack(alignment: .topLeading) {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(Self.time.string(from: Date(timeIntervalSince1970: c.start)))
        .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
        .frame(width: 78, alignment: .trailing)
      nameButton(c)
        .frame(width: nameWidth, alignment: .leading)
      CaptionText.line(c, terms: terms, colors: model.speakerColors, name: model.speakerName(for: c), showsName: false)
        .font(.system(size: 14))
        // (Still being said: fainter until the finished line takes its place.)
        .opacity(c.isLive ? 0.6 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .onHover { if $0 { hovered = c.id } else if hovered == c.id { hovered = nil } }
    .padding(.horizontal, 16).padding(.vertical, 6)
      if naming == c.id { nameEditor(c).padding(.leading, 16 + 78 + 12 - 8).padding(.bottom, 6) }
    }
    .background(model.transcriptSelection.contains(c.id) ? Color.accentColor.opacity(0.4)
                : isNow ? Color.white.opacity(0.1) : Color.clear)
    .contentShape(Rectangle())
    .contextMenu {
      // (In the transcript's own window: Playback isn't open behind it to go to the line's moment.)
      if model.isStandalone {
        Button("Open in Playback") { model.show(moment: c.start + 0.5, region: nil) }
        Divider()
      }
      let inSelection = model.transcriptSelection.contains(c.id) && model.transcriptSelection.count > 1
      Button(inSelection ? "Copy \(model.transcriptSelection.count) Lines" : "Copy Line") {
        if !inSelection { model.transcriptSelection = [c.id] }
        model.copyTranscript()
      }
      Button("Copy Transcript") { model.copyTranscript(all: true) }
      Divider()
      Button("Name Speaker…") { naming = c.id }
    }
    .onTapGesture {
      // Double-clicked in the transcript's own window: Playback at the line. (Told from the click's own count, not
      // a second tap gesture, which would hold every single click back to see whether a second one comes.)
      if model.isStandalone, NSApp.currentEvent?.clickCount == 2 {
        model.show(moment: c.start + 0.5, region: nil)
        return
      }
      let flags = NSEvent.modifierFlags
      if flags.contains(.shift), let a = anchor, let i = lines.firstIndex(where: { $0.id == a }),
        let j = lines.firstIndex(where: { $0.id == c.id })
      {
        model.transcriptSelection = Set(lines[min(i, j)...max(i, j)].map(\.id))
        return
      }
      anchor = c.id
      if flags.contains(.command) {
        if model.transcriptSelection.remove(c.id) == nil { model.transcriptSelection.insert(c.id) }
        return
      }
      model.transcriptSelection = [c.id]
      model.seek(toTime: c.start + 0.5)
      picked = (c.id, model.position)
    }
  }
}

/// A plain button that shows it's one: a soft highlight under the pointer, stronger while pressed.
private struct HighlightButtonStyle: ButtonStyle {
  var fullWidth = false

  func makeBody(configuration: Configuration) -> some View {
    Highlighted(configuration: configuration, fullWidth: fullWidth)
  }

  private struct Highlighted: View {
    let configuration: Configuration
    let fullWidth: Bool
    @State private var hovering = false

    var body: some View {
      configuration.label
        .padding(.horizontal, 6).padding(.vertical, 3)
        .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 5)
          .fill(Color.white.opacity(configuration.isPressed ? 0.22 : hovering ? 0.12 : 0)))
        .contentShape(RoundedRectangle(cornerRadius: 5))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.1), value: hovering)
    }
  }
}

/// Names the speaker of a transcript line, in place: type a name (Return), pick one already used, or
/// remove it; Esc cancels. `apply` gets the new name (nil inside: remove it), or nil to cancel.
private struct SpeakerNameEditor: View {
  struct Choice { let name: String? }
  let initial: String
  /// The line's name was given by the user (so it can be removed).
  let isGiven: Bool
  let known: [String]
  let apply: (Choice?) -> Void
  @State private var text = ""
  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      TextField("Name", text: $text)
        .textFieldStyle(.roundedBorder)
        .font(.system(size: 13))
        .focused($focused)
        .onSubmit {
          let t = text.trimmingCharacters(in: .whitespaces)
          apply(t.isEmpty ? (isGiven ? Choice(name: nil) : nil) : Choice(name: t))
        }
        .onExitCommand { apply(nil) }
      let others = known.filter { $0 != text && (text.isEmpty || $0.localizedCaseInsensitiveContains(text)) }.prefix(5)
      // Likeliest for this voice first.
      VStack(alignment: .leading, spacing: 1) {
        ForEach(Array(others), id: \.self) { n in
          Button { apply(Choice(name: n)) } label: { Text(n).font(.system(size: 12)) }
            .buttonStyle(HighlightButtonStyle(fullWidth: true))
        }
      }
      HStack(spacing: 4) {
        if isGiven {
          Button { apply(Choice(name: nil)) } label: { Text("Remove") }.buttonStyle(HighlightButtonStyle())
        }
        Button { apply(nil) } label: { Text("Cancel") }.buttonStyle(HighlightButtonStyle())
      }
      .font(.system(size: 11)).foregroundStyle(.secondary)
    }
    .onAppear {
      text = initial
      focused = true
    }
  }
}

/// Copy Image / Copy Text / Delete Bookmark under a bookmarked region (above it if there's no room below).
private struct BookmarkRegionToolbar: View {
  @ObservedObject var model: PlaybackModel
  let region: CGRect       // normalized
  let rect: CGRect         // on screen
  let containerSize: CGSize
  /// Show ⌘C / ⇧⌘C (they act on this region only when it's the frame's only bookmark).
  let shortcuts: Bool
  private let gap: CGFloat = 8

  var body: some View {
    buttons
    .padding(5)
    .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.13)))
    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.orange.opacity(0.5)))
    .fixedSize()
    .alignmentGuide(.leading) { d in -origin(CGSize(width: d.width, height: d.height)).x }
    .alignmentGuide(.top) { d in -origin(CGSize(width: d.width, height: d.height)).y }
    .environment(\.colorScheme, .dark)
  }

  private var buttons: some View {
    HStack(spacing: 6) {
      ToolbarButton(title: "Copy Image", symbol: "photo", shortcut: shortcuts ? "⌘C" : "") {
        model.copyBookmarkedRegionAsImage(region)
      }
      ToolbarButton(title: "Copy Text", symbol: "text.viewfinder", shortcut: shortcuts ? "⇧⌘C" : "") {
        model.copyBookmarkedRegionAsText(region)
      }
      ToolbarButton(title: "Delete", symbol: "trash", shortcut: "") {
        model.deleteBookmarkedRegion(region)
      }
    }
  }

  /// Below the region's bottom-right corner, or above its top-right if that would run into the
  /// search bar and timeline.
  private func origin(_ size: CGSize) -> CGPoint {
    let chrome = model.chromeCollapsed || model.timelineHidden ? 120 : PlaybackModel.bottomChromeHeight
    var x = rect.maxX - size.width
    var y = rect.maxY + gap
    if y + size.height > containerSize.height - chrome { y = rect.minY - size.height - gap - 20 }  // clear of the tag
    x = min(max(x, gap), containerSize.width - size.width - gap)
    y = min(max(y, gap), containerSize.height - size.height - gap)
    return CGPoint(x: x, y: y)
  }
}

/// A bookmark's note, pinned beside its region like a note in the margin (to its right, or its left where there's no
/// room): "Add note" until there is one, then the note itself on a sticky note; a click opens it for typing. Saved a
/// moment after typing stops (and when it closes); found by search. Esc or a click elsewhere closes it.
private struct BookmarkNote: View {
  @ObservedObject var model: PlaybackModel
  let bookmark: TextDatabase.Bookmark
  let rect: CGRect           // the region's outline, on screen
  let containerSize: CGSize
  @State private var text = ""
  @State private var saved = ""
  @State private var editing = false
  @State private var saving: Task<Void, Never>?
  @FocusState private var focused: Bool
  private let width: CGFloat = 220, gap: CGFloat = 10
  private static let paper = Color(red: 1, green: 0.96, blue: 0.75), ink = Color(red: 0.2, green: 0.16, blue: 0.05)

  var body: some View {
    Group {
      if editing || !text.isEmpty {
        note
      } else {
        Button { open() } label: {
          Label("Add note", systemImage: "square.and.pencil")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().fill(Color.orange))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .help("Write a note about this bookmark (search finds it)")
      }
    }
    .fixedSize()
    .alignmentGuide(.leading) { d in -origin(CGSize(width: d.width, height: d.height)).x }
    .alignmentGuide(.top) { d in -origin(CGSize(width: d.width, height: d.height)).y }
    .onAppear { load() }
    .onChange(of: bookmark.id) { _, _ in
      save()
      load()
    }
    .onDisappear {
      if focused { model.editingBookmarkNote = false }
      save()
    }
  }

  /// The sticky note: the text as it reads, or open for typing.
  private var note: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 4) {
        Image(systemName: "note.text").font(.system(size: 9, weight: .semibold))
        Text("Note").font(.system(size: 9, weight: .semibold)).textCase(.uppercase)
        Spacer()
      }
      .foregroundStyle(Self.ink.opacity(0.45))
      if editing {
        TextField("What's this about?", text: $text, axis: .vertical)
          .textFieldStyle(.plain)
          .lineLimit(1...8)
          .focused($focused)
          .onExitCommand { close() }
          .onChange(of: text) { _, _ in
            saving?.cancel()
            saving = Task {
              try? await Task.sleep(nanoseconds: 600_000_000)
              if !Task.isCancelled { save() }
            }
          }
          .onChange(of: focused) { _, now in
            model.editingBookmarkNote = now
            if !now { close() }
          }
      } else {
        // (The words searched for marked in it, as on the frame.)
        Text(MatchMarks.text(text, terms: TextDatabase.queryTerms(model.query))).lineLimit(8).frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .font(.system(size: 12))
    .foregroundStyle(Self.ink)
    .padding(.horizontal, 10).padding(.vertical, 8)
    .frame(width: width, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 7).fill(Self.paper))
    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.orange.opacity(editing ? 0.9 : 0.35), lineWidth: editing ? 1.5 : 1))
    .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
    .environment(\.colorScheme, .light)
    .contentShape(Rectangle())
    .onTapGesture { if !editing { open() } }
    .help(editing ? "" : "Click to edit")
  }

  private func open() {
    editing = true
    DispatchQueue.main.async { focused = true }
  }

  private func close() {
    focused = false
    editing = false
    save()
  }

  private func load() {
    text = bookmark.note ?? ""
    saved = text
  }

  private func save() {
    saving?.cancel()
    guard text != saved else { return }
    saved = text
    model.setBookmarkNote(id: bookmark.id, note: text)
  }

  /// Beside the region's top: to its right, or its left if there's no room, kept on screen.
  private func origin(_ size: CGSize) -> CGPoint {
    var x = rect.maxX + gap
    if x + size.width > containerSize.width - gap { x = rect.minX - gap - size.width }
    if x < gap { x = min(rect.maxX - size.width, containerSize.width - size.width - gap) }  // no room either side: inside, top right
    let y = min(max(rect.minY, gap), containerSize.height - size.height - gap)
    return CGPoint(x: max(x, gap), y: y)
  }
}

/// Search field above the timeline; results open upward. Focused as soon as Playback opens,
/// so it also handles the frame-stepping keys while empty.
struct SearchPanel: View {
  @GestureState private var dragging: CGSize = .zero

  /// Moves the whole search panel; kept on screen.
  private var move: some Gesture {
    DragGesture(minimumDistance: 2, coordinateSpace: .global)
      .updating($dragging) { v, state, _ in state = v.translation }
      .onEnded { v in
        let screen = PlaybackController.screen?.frame.size ?? CGSize(width: 1440, height: 900)
        let x = model.searchOffset.width + v.translation.width
        let y = model.searchOffset.height + v.translation.height
        let maxX = max(0, screen.width / 2 - 320)
        model.searchOffset = CGSize(width: min(max(x, -maxX), maxX),
                                    height: min(max(y, -(screen.height - 260)), 120))
      }
  }

  @ObservedObject var model: PlaybackModel
  let close: () -> Void
  @ObservedObject private var runner = AgentRunner.shared
  @FocusState private var focused: Bool
  /// The agent menu is open: the suggestion pills (drawn over the bar, where it opens) step aside.
  @State private var pickingAgent = false
  /// One line of the field's text (its 15-point system font): taller than one and a half of these, it has wrapped.
  private static let lineHeight = NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: 15))


  /// Matching moments, above the field; the newest is next to it.
  @ViewBuilder private var results: some View {
    if model.resultsDismissed {
      EmptyView()
    } else if !model.hits.isEmpty && !model.query.isEmpty && model.bookmarks == nil {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 0) {
              // Newest sits next to the field; ↑ walks up into older matches.
              // One identity per row (the hit's id). A second `.id(index)` here made the lazy
              // list reuse rows for the wrong hit, so the highlight drifted from the selection.
              ForEach(Array(model.hits.enumerated()).reversed(), id: \.element.id) { i, hit in
                HitRow(hit: hit, selected: model.selectedHit == i)
                  .contentShape(Rectangle())
                  .onTapGesture { model.selectHit(i, opening: true) }
              }
            }
          }
          // ScrollView is greedy; size it to the rows it has (~50 pt each), up to 320.
          .frame(height: min(320, CGFloat(model.hits.count) * 50))
          .defaultScrollAnchor(.bottom)
          .onChange(of: model.selectedHit) { _, i in
            if let i, model.hits.indices.contains(i) {
              withAnimation(.easeOut(duration: 0.1)) { proxy.scrollTo(model.hits[i].id, anchor: .center) }
            }
          }
        }
        Divider()
      } else if model.bookmarks == nil, model.noMatches, TextDatabase.isSearchable(model.query) {
        // Searched, nothing found: said where the results would be.
        Text("No matches")
          .font(.system(size: 13)).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 14).padding(.vertical, 10)
        Divider()
      }
  }

  var body: some View {
    VStack(spacing: 0) {
      results

      // (Lined up with the first line: a long question wraps onto more, and the icons and buttons stay put.)
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          .contentShape(Rectangle())
          .gesture(move)
        TextField(model.bookmarks != nil ? "Search bookmarks"
                    : model.prologue != nil ? "Search the history of the universe" : "Search everything you've seen",
                  text: $model.query, axis: .vertical)
          // Grows as a long question wraps, up to six lines (then scrolls), rather than sliding what's
          // typed out of sight to the left. Return still searches or asks (Option-Return is a new line).
          .lineLimit(1...6)
          // (Without it the field stayed one line tall however many the text wrapped to, scrolled to its last:
          // the first line half out of sight.)
          .fixedSize(horizontal: false, vertical: true)
          .disabled(model.deleting)
          .textFieldStyle(.plain)
          // Said to hold something AutoFill has nothing for; left unsaid, macOS offers to fill in a
          // verification code from Messages here.
          .textContentType(.flightNumber)
          .font(.system(size: 15))
          .focused($focused)
          .onSubmit { model.submitSearchOrAsk() }
          // Wrapped onto more lines, it's a question: no search results, and ↑/↓ move between its lines.
          .measuringHeight { h in
            let wraps = h > Self.lineHeight * 1.5
            if model.queryWraps != wraps { model.queryWraps = wraps }
          }
          // ↑/↓ are for moving through search results only, never through frames (and, wrapped, through its lines).
          .onKeyPress(.upArrow) {
            guard !model.queryWraps else { return .ignored }
            model.nextHit()
            return .handled
          }
          .onKeyPress(.downArrow) {
            guard !model.queryWraps else { return .ignored }
            model.nextHit(backwards: true)
            return .handled
          }
          .onExitCommand { if !model.escape(fromSearchField: true) { close() } }
        if model.searching {
          ProgressView().controlSize(.small)
        } else if !model.query.isEmpty {
          // (No result count; "No matches" shows above, where the results go.)
          if let bookmarks = model.bookmarks {
            Text(bookmarks.bookmarks.count == 1 ? "1 bookmark" : "\(bookmarks.bookmarks.count) bookmarks")
              .font(.system(size: 12)).foregroundStyle(.secondary)
          }
          Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
            .buttonStyle(.plain)
        }
        // Ask Claude Code / Codex (only when one is installed). With nothing typed it's dimmed and
        // clicking it puts the cursor in the field.
        if model.bookmarks == nil, runner.activeAgent != nil {
          let empty = model.query.trimmingCharacters(in: .whitespaces).isEmpty
          // With a result highlighted, Return is for the result, not a question: grayed out (but a
          // click still asks).
          let onResult = model.selectedHit != nil && !model.hits.isEmpty
          AgentAskButton(runner: runner, dimmed: empty || onResult, picking: $pickingAgent) {
            if empty { focused = true } else { model.askAgent() }
          }
        }
      }
      .padding(.horizontal, 14).padding(.vertical, 10)
    }
    // Drag the bar by its edges (or the magnifying glass) to move it; double-click puts it back.
    .background {
      RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .gesture(move)
        .simultaneousGesture(TapGesture(count: 2).onEnded {
          withAnimation(.easeOut(duration: 0.2)) { model.searchOffset = .zero }
        })
        .onHover { inside in inside ? NSCursor.openHand.push() : NSCursor.pop() }
        .help("Drag to move · double-click to put back")
    }
    // Suggested questions ("Transcribe recent meeting", …), centered just above the bar while nothing is typed.
    .overlay(alignment: .top) {
      if model.suggestionsShown, !pickingAgent {
        HStack(spacing: 8) {
          ForEach(model.suggestions) { action in
            SuggestionPill(title: action.title) { model.runSuggestion(action) }
          }
        }
        .fixedSize()
        .offset(y: -(SuggestionPill.height + 8))
        .transition(.opacity.combined(with: .offset(y: 6)))
      }
    }
    // Agent tasks to the right of the bar, bottoms lined up; they move with it.
    .overlay(alignment: .bottomTrailing) {
      if model.bookmarks == nil {
        AgentTasksColumn(runner: runner, model: model)
          .offset(x: AgentTasksColumn.width + 12)
      }
    }
    .offset(x: model.searchOffset.width + dragging.width, y: model.searchOffset.height + dragging.height)
    .onAppear {
      runner.detect()
      runner.attach(model.database)  // saved tasks, from earlier runs of Opticon
      // The panel becomes key just after it's shown.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }
    .onChange(of: model.focusSearchToken) { _, _ in focused = true }
    // While the delete card is up, typing and arrows go to it, not to this hidden field.
    .onChange(of: model.deleting) { _, d in focused = !d }
  }
}

/// "Indexing 18% · ~40 min left" with a progress ring.
private struct IndexingIndicator: View {
  @ObservedObject var model: PlaybackModel

  var body: some View {
    HStack(spacing: 6) {
      Text(label).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
      ZStack {
        Circle().stroke(Color.white.opacity(0.15), lineWidth: 2.5)
        Circle().trim(from: 0, to: model.indexFraction)
          // Orange: the frame shown hasn't had its full read yet (not read, or only the quick way on battery).
          .stroke(model.frameAwaitsFullRead ? Color.orange : Color.accentColor,
                  style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
          .rotationEffect(.degrees(-90))
          .animation(.easeOut(duration: 0.4), value: model.indexFraction)
      }
      .frame(width: 14, height: 14)
    }
    .help(help)
  }

  /// "1,234 Pending" (frames whose text isn't read at full quality yet), with the time left while
  /// that's being worked through. Why it isn't (battery, turned off) is in the tooltip.
  private var label: String {
    let progress = "\(model.indexPending.formatted()) Pending"
    if model.shownPausedReason == nil, let eta = model.indexETA { return "\(Self.duration(eta)) left · \(progress)" }
    return progress
  }

  private var help: String {
    let done = model.indexTotal - model.indexPending
    var s = "Text indexed for \(done.formatted()) of \(model.indexTotal.formatted()) frames."
    if model.frameAwaitsFullRead { s += " This frame hasn't had its full read yet." }
    if let r = model.shownPausedReason { s += " \(r)." }
    if !model.query.isEmpty { s += " Results may be incomplete until indexing finishes." }
    return s
  }

  /// "<1 min", "12 min", "1 hour 20 min", "4 hours".
  static func duration(_ t: TimeInterval) -> String {
    let mins = Int((t / 60).rounded())
    if mins < 1 { return "<1 min" }
    if mins < 60 { return "\(mins) min" }
    if mins < 120 {
      let m = mins - 60
      return m == 0 ? "1 hour" : "1 hour \(m) min"
    }
    return "\(Int((Double(mins) / 60).rounded())) hours"
  }

}

private struct HitRow: View {
  let hit: TextDatabase.SearchHit
  let selected: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 6) {
        // The app's icon (its name on hover); the name itself if the app isn't on this Mac.
        if let icon = AppIconCache.icon(bundleID: hit.bundleID) {
          Image(nsImage: icon).resizable().interpolation(.high).frame(width: 14, height: 14)
            .help(hit.app ?? "")
        }
        if hit.prologue != nil { Image(systemName: "sparkles").font(.system(size: 11)).foregroundStyle(.secondary) }
        Text(hit.when ?? timeLabel)
          .font(.system(size: 11, weight: .semibold).monospacedDigit())
        if let app = hit.app, AppIconCache.icon(bundleID: hit.bundleID) == nil {
          Text("· \(app)").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        if let item = hit.item {
          let (symbol, help): (String, String) = switch item {
          case .transcript: ("text.bubble", "A transcript")
          case .answer: ("sparkles", "An agent's answer")
          case .report: ("doc.text", "A report")
          case .monitor: ("eye", "A monitor")
          }
          Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(.secondary).help(help)
        }
        if hit.fromCaption {
          Image(systemName: "waveform")
            .font(.system(size: 10)).foregroundStyle(.secondary)
            .help("Said in your Mac's audio")
        }
        if hit.bookmarkTime != nil {
          Image(systemName: "bookmark.fill")
            .font(.system(size: 10)).foregroundStyle(.orange)
            .help("In a region you bookmarked")
        }
        if hit.matchedContext {
          Image(systemName: hit.url != nil ? "link" : "macwindow")
            .font(.system(size: 10)).foregroundStyle(.secondary)
            .help("Matched the window title or URL")
        }
      }
      snippet.font(.system(size: 13)).lineLimit(1)
    }
    .frame(height: 36)
    .padding(.horizontal, 14).padding(.vertical, 7)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(selected ? Color.accentColor.opacity(0.35) : Color.clear)
  }

  /// "Nov 4, 2:10 PM", or "Nov 4, 2:10 PM – 2:34 PM" when the match stayed on screen a while; with its year when it
  /// wasn't this year ("Nov 4, 2024, 2:10 PM").
  private var timeLabel: String {
    let end = TimeFormat.dayMinutes(Date(timeIntervalSince1970: hit.time))
    guard hit.time - hit.start >= 60 else { return end }
    let f = TimeFormat.minutes
    return "\(TimeFormat.dayMinutes(Date(timeIntervalSince1970: hit.start))) – \(f.string(from: Date(timeIntervalSince1970: hit.time)))"
  }

  /// Renders FTS snippet markers [like this] in bold yellow.
  private var snippet: Text {
    var result = Text("")
    var rest = Substring(hit.snippet.replacingOccurrences(of: "\n", with: " "))
    while let open = rest.firstIndex(of: "[") {
      result = result + Text(String(rest[..<open]))
      let after = rest[rest.index(after: open)...]
      guard let close = after.firstIndex(of: "]") else {
        rest = after
        break
      }
      result = result + Text(String(after[..<close])).bold().foregroundColor(.yellow)
      rest = after[after.index(after: close)...]
    }
    return result + Text(String(rest))
  }
}

private struct DeleteRangeCard: View {
  @ObservedObject var model: PlaybackModel
  @State private var from = Date()
  @State private var to = Date()
  @State private var confirming = false
  /// "Oldest": the range is the oldest recordings, up to a share of them picked with a slider
  /// (instead of two dates).
  @State private var oldest = false
  @State private var oldestShare = 0.25
  /// The app or website of the frame on screen was picked: every frame of it goes, and it's excluded
  /// from now on. `excludedTimes` is when those frames were captured, once counted.
  @State private var excluding: ExclusionTarget?
  @State private var excludedTimes: Set<TimeInterval>?
  /// Roughly how much video those frames take up (worked out once, when they're counted).
  @State private var excludedBytes: Int64 = 0
  /// The recordings with those frames, as Coarse deletes them (once counted).
  @State private var excludedWhole: (recordings: Int, frames: Int, bytes: Int64)?
  /// Whole recordings: those with a frame to delete go, every frame of them (nothing re-encoded, so it's quick).
  @State private var coarse = false
  /// The range picked, whichever way round the two times are.
  private var range: ClosedRange<Date> { min(from, to)...max(from, to) }

  var body: some View {
    let figures = model.deleteFigures(range, coarse: coarse)
    // (A range reaching outside the frames Playback holds is still being counted in the index.)
    let counting = excluding == nil ? figures == nil : excludedTimes == nil || (coarse && excludedWhole == nil)
    let count = excluding != nil ? (coarse ? excludedWhole?.frames : excludedTimes?.count) ?? 0 : figures?.frames ?? 0
    let bytes = excluding != nil ? (coarse ? excludedWhole?.bytes ?? 0 : excludedBytes) : figures?.bytes ?? 0
    // (Coarse, an app's, site's or words' recordings: "the 2,150 recordings with Messages in front, 284,897 frames in all".)
    let recordings = excludedWhole.map { "the \($0.recordings.formatted()) \($0.recordings == 1 ? "recording" : "recordings")" } ?? ""
    let running = model.excludeProgress != nil
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Image(systemName: "trash").foregroundStyle(.red)
        Text("Delete recordings").font(.title3.weight(.semibold))
      }
      Text(excluding?.excludes == false
           ? "Removes the video, screen text and app history for every moment these words were on screen. This can't be undone."
           : excluding != nil
           ? "Removes the video, screen text and app history for every moment it was in front, and never records it again. This can't be undone."
           : "Removes the video, screen text and app history for this time range. This can't be undone.")
        .font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: 8) {
        preset("This moment") { around(60) }
        preset("Last 15 min") { last(15 * 60) }
        preset("Last hour") { last(3600) }
        // The whole day you're looking at (deleting everything lives in Settings).
        preset(dayLabel) { viewedDay() }
        // To make room: the oldest recordings, as many as the slider says.
        Button {
          excluding = nil
          oldest = true
          pickOldest()
        } label: {
          Text("Oldest").fixedSize()
        }
        .controlSize(.small)
        .disabled(model.frames.isEmpty)
        // Everything from the app or website on screen, which is then excluded. (A long name is cut
        // short in the middle rather than squeezing the others.)
        if let target {
          Button { pick(target) } label: {
            Text(Self.label(target)).lineLimit(1).truncationMode(.middle)
          }
          .controlSize(.small)
          .help("Delete everything recorded from \(Self.label(target)), and stop recording it")
        }
        // Every frame with the words being searched for on screen.
        if let searched {
          Button { pick(searched) } label: {
            Text(Self.label(searched)).lineLimit(1).truncationMode(.middle)
          }
          .controlSize(.small)
          .help("Delete every frame with \(Self.label(searched)) on screen")
        }
      }
      .disabled(running)

      if let excluding {
        VStack(alignment: .leading, spacing: 8) {
          Text(!excluding.excludes
               ? (counting ? "Counting frames with \(Self.label(excluding)) on screen…"
                  : count == 0 ? "No frames have \(Self.label(excluding)) on screen."
                  : coarse ? "Removes \(recordings) with \(Self.label(excluding)) on screen, \(count.formatted()) frames in all, freeing about \(formatBytes(bytes))."
                  : "Removes all \(count) frames with \(Self.label(excluding)) on screen, freeing about \(formatBytes(bytes)).")
               : counting ? "Counting frames of \(Self.label(excluding))…"
               : count == 0 ? "No frames of \(Self.label(excluding)) are recorded. It will be excluded from now on."
               : (coarse ? "Removes \(recordings) with \(Self.label(excluding)) in front, \(count.formatted()) frames in all"
                  : "Removes all \(count) frames of \(Self.label(excluding))") + ", freeing about \(formatBytes(bytes)), and adds it to the excluded \(Self.isSite(excluding) ? "websites" : "apps").")
            .font(.callout).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
          Text(!excluding.excludes
               ? "Found the way a search finds it: on screen, in a window's title or a page's address, said aloud (those lines and the audio then) and in a transcript's title or summary. Frames whose text isn't read yet aren't included. It can still be recorded again."
               : Self.isSite(excluding)
               ? "Only frames where it was the page in front are removed. It may still be visible in frames where another window was in front of it."
               : "Only frames where it was the app in front are removed. It may still be visible in frames where another app was in front of it.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          if let p = model.excludeProgress {
            ProgressView(value: p) {
              Text("\(model.stoppingDelete ? "Stopping" : "Deleting")… \(Int((p * 100).rounded()))%").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityLabel("Removing recordings")
          }
        }
      } else if oldest {
        VStack(alignment: .leading, spacing: 6) {
          Slider(value: $oldestShare, in: 0...1) {
            Text("How much")
          } minimumValueLabel: {
            Text("None").font(.caption).foregroundStyle(.secondary)
          } maximumValueLabel: {
            Text("All").font(.caption).foregroundStyle(.secondary)
          }
          .labelsHidden()
          .accessibilityLabel("How much of the oldest recordings to delete")
          .onChange(of: oldestShare) { _, _ in pickOldest() }
          Text(count == 0 ? "Nothing selected"
               : "Removes \(Self.span.string(from: range.lowerBound, to: range.upperBound)), freeing about \(formatBytes(bytes))")
            .font(.callout).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
        }
      } else {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
          GridRow {
            Text("From").foregroundStyle(.secondary)
            DatePicker("", selection: $from, in: pickable, displayedComponents: [.date, .hourAndMinute]).labelsHidden()
          }
          GridRow {
            Text("To").foregroundStyle(.secondary)
            DatePicker("", selection: $to, in: pickable, displayedComponents: [.date, .hourAndMinute]).labelsHidden()
          }
        }
      }

      Toggle(isOn: $coarse) {
        Text("Coarse: delete the whole recordings they're in")
        Text(excluding != nil
             ? "Faster: nothing is re-encoded, but the rest of those recordings goes too, whatever was in front, with what was said and heard then."
             : "Faster: nothing is re-encoded, but the recordings at either end go whole, reaching past the range, with what was said and heard then.")
      }
      .toggleStyle(.checkbox)
      .disabled(running || model.deleteProgress != nil)

      if let msg = model.deleteMessage, model.deleteProgress == nil {
        Text(msg).font(.callout).foregroundStyle(msg == "Deleting…" ? Color.secondary : Color.orange)
      }

      HStack {
        Text(model.deleteProgress.map { "\(model.stoppingDelete ? "Stopping" : "Deleting")… \(Int(($0 * 100).rounded()))%" }
             ?? (counting ? "Counting frames…" : (count == 1 ? "1 frame" : "\(count) frames") + (count > 0 ? " · about \(formatBytes(bytes))" : "")))
          .foregroundStyle(.secondary).monospacedDigit()
          .help("Estimated video size; the actual space freed can differ a little")
        Spacer()
        if running || model.deleteProgress != nil {
          Button("Stop") { model.stopDeleting() }
            .disabled(model.stoppingDelete)
            .help("Stops after the recordings done so far: what's deleted by then stays deleted, the rest is left as it was")
        } else {
          Button("Cancel") { model.cancelDelete() }
        }
        if let excluding {
          if confirming {
            Button(!excluding.excludes ? "Delete \(count) frames"
                   : count == 0 ? "Exclude" : "Exclude & Delete \(count) frames", role: .destructive) {
              Task { await model.excludeAndDelete(excluding, coarse: coarse) }
            }
            .buttonStyle(.borderedProminent).tint(.red)
            .disabled(running)
          } else {
            Button(excluding.excludes ? "Exclude & Delete…" : "Delete…") { confirming = true }
              .buttonStyle(.borderedProminent).tint(.red)
              .disabled(counting || (!excluding.excludes && count == 0))
          }
        } else if confirming {
          Button("Delete \(count) frames", role: .destructive) {
            Task { await model.delete(range, coarse: coarse) }
          }
          .buttonStyle(.borderedProminent).tint(.red)
          .disabled(model.deleteMessage == "Deleting…")
        } else {
          Button("Delete…") { confirming = true }
            .buttonStyle(.borderedProminent).tint(.red)
            .disabled(count == 0)
        }
      }
    }
    .padding(22)
    .frame(width: 560)
    // How far the delete has got: under the buttons, in the card's bottom margin (nothing moves for it).
    .overlay(alignment: .bottom) {
      if let p = model.deleteProgress {
        ProgressView(value: p)
          .progressViewStyle(.linear)
          .padding(.horizontal, 22).padding(.bottom, 7)
          .accessibilityLabel("Deleting recordings")
      }
    }
    .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.13)))
    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.1)))
    .onAppear {
      if let r = model.pendingDeleteRange.map(withinRecordings) {
        from = r.lowerBound
        to = r.upperBound
      }
      if model.deletingOldest {
        oldest = true
        pickOldest()
      }
      if let t = model.deletingTarget { pick(t) }
    }
    .onChange(of: from) { _, _ in sync() }
    .onChange(of: to) { _, _ in sync() }
    .onChange(of: excluding) { _, e in if e == nil { model.pendingDeleteStretches = [] } }
    // Asked for again from the menu while the card is open.
    .onChange(of: model.deletingTarget) { _, t in if let t, t != excluding { pick(t) } }
    // An end of the range was dragged on the timeline: these are its dates now (and no longer "the oldest").
    // (A range reaching outside the frames Playback holds is counted in the index.)
    .task(id: range) {
      try? await Task.sleep(nanoseconds: 80_000_000)
      guard !Task.isCancelled else { return }
      await model.estimate(range)
    }
    .onChange(of: model.pendingDeleteRange) { _, dragged in
      guard let dragged, excluding == nil, dragged != range else { return }
      oldest = false
      from = dragged.lowerBound
      to = dragged.upperBound
    }
  }

  /// From the first recording to the last: the dates that can be picked.
  private var recorded: ClosedRange<Date> {
    guard let first = model.libraryFirst, let last = model.libraryLast else { return .distantPast...(.distantFuture) }
    return Date(timeIntervalSince1970: first)...Date(timeIntervalSince1970: last)
  }

  /// What the date fields accept: the recordings, and a second either side (an empty range sits just
  /// past an end, and mustn't be pulled back onto the frame there).
  private var pickable: ClosedRange<Date> {
    let all = recorded
    return all.lowerBound.addingTimeInterval(-1)...all.upperBound.addingTimeInterval(1)
  }

  /// `r` cut to the recordings: a range doesn't start before the first or end after the last. One that's
  /// wholly outside them becomes an empty one at that end (not the frame there).
  private func withinRecordings(_ r: ClosedRange<Date>) -> ClosedRange<Date> {
    let all = recorded
    if r.lowerBound > all.upperBound || r.upperBound < all.lowerBound {
      let edge = r.lowerBound > all.upperBound ? all.upperBound.addingTimeInterval(0.001) : all.lowerBound.addingTimeInterval(-0.001)
      return edge...edge
    }
    return max(r.lowerBound, all.lowerBound)...min(r.upperBound, all.upperBound)
  }

  private func sync() {
    confirming = false
    model.pendingDeleteRange = range
  }

  /// The app or website of the frame on screen, if it's known.
  private var target: ExclusionTarget? { ExclusionTarget(model.context) }

  /// The words being searched for (in the recordings, not the history or the bookmarks), if any.
  private var searched: ExclusionTarget? {
    let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard model.prologue == nil, model.bookmarks == nil, TextDatabase.isSearchable(q) else { return nil }
    return .text(q)
  }

  private static func isSite(_ t: ExclusionTarget) -> Bool {
    if case .site = t { return true }
    return false
  }

  /// "chase.com", or "Messages.app" (the app's file name; its name if it's no longer installed).
  private static func label(_ t: ExclusionTarget) -> String {
    switch t {
    case .site(let site): return site
    case .text(let words): return "“\(words)”"
    case .app(let id, let name):
      return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.lastPathComponent
        ?? (name ?? id) + ".app"
    }
  }

  private func pick(_ t: ExclusionTarget) {
    oldest = false
    confirming = false
    excluding = t
    excludedTimes = nil
    excludedWhole = nil
    model.pendingDeleteRange = nil
    Task {
      let whole = await model.wholeRecordings(showing: t)
      guard excluding == t else { return }
      excludedWhole = whole
    }
    Task {
      let times = await model.frameTimes(showing: t)
      guard excluding == t else { return }
      excludedBytes = model.bytes(of: times)
      excludedTimes = times
      let all = await model.allFrameTimes()
      guard excluding == t else { return }
      model.pendingDeleteStretches = RecordingEditor.stretches(of: times, among: all)
    }
  }

  /// "Nov 3, 9:14 AM – Nov 9, 6:02 PM".
  private static let span: DateIntervalFormatter = {
    let f = DateIntervalFormatter()
    f.dateTemplate = "MMMdjmm"
    return f
  }()

  /// Sets the range to the oldest recordings: from the first frame through the slider's share of them.
  private func pickOldest() {
    let share = oldestShare
    Task {
      guard let found = await model.oldestFrames(share: share), share == oldestShare, oldest else { return }
      from = Date(timeIntervalSince1970: found.first - 1)
      // (Nothing picked: a range that ends before the first frame.)
      to = found.end.map { Date(timeIntervalSince1970: $0 + 0.01) } ?? from
    }
  }

  private func around(_ seconds: TimeInterval) -> ClosedRange<Date>? {
    guard let t = model.currentTime else { return nil }
    return t.addingTimeInterval(-seconds)...t.addingTimeInterval(seconds)
  }

  /// "Wed, Nov 4" for the day of the frame on screen ("Wed, Nov 4, 2025" another year's: it's what's deleted).
  private var dayLabel: String {
    TimeFormat.pick(model.currentTime ?? Date(), Self.weekdayFormat, Self.weekdayYearFormat)
  }
  private static let weekdayFormat = TimeFormat.formatter("EEE, MMM d")
  private static let weekdayYearFormat = TimeFormat.formatter("EEE, MMM d, yyyy")

  private func viewedDay() -> ClosedRange<Date> {
    let cal = Calendar.current
    let start = cal.startOfDay(for: model.currentTime ?? Date())
    let end = cal.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(-0.001)
    return start...min(end, Date())
  }

  private func last(_ seconds: TimeInterval) -> ClosedRange<Date> {
    Date().addingTimeInterval(-seconds)...Date()
  }

  private func preset(_ title: String, _ range: @escaping () -> ClosedRange<Date>?) -> some View {
    Button {
      oldest = false
      excluding = nil
      if let r = range().map(withinRecordings) {
        from = r.lowerBound
        to = r.upperBound
      }
      sync()
    } label: {
      Text(title).fixedSize()
    }
    .controlSize(.small)
  }
}

private struct PlaybackHUD: View {
  @ObservedObject var model: PlaybackModel

  private static let timeFormat = TimeFormat.seconds
  private static let dayFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEEE, MMMM d"
    return f
  }()
  /// (Another year's: with the year.)
  private static let dayOfYearFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEEE, MMMM d, yyyy"
    return f
  }()

  /// The day shown above the timeline ("Friday, December 13"), with its year when that isn't this one.
  static func dayLabel(_ t: Date, now: Date = Date()) -> String {
    let cal = Calendar.current
    return (cal.component(.year, from: t) == cal.component(.year, from: now) ? dayFormat : dayOfYearFormat).string(from: t)
  }

  /// From the top padding down to the time labels. The date/time row and the tooltip share the strip above
  /// the bar with the time labels, which are blurred where they pass under the row's two ends.
  static let labelLane: CGFloat = 14

  /// The calendar under the date is open (it draws over the timeline, so the row is raised then).
  @State private var showCalendar: Bool

  init(model: PlaybackModel, showCalendar: Bool = false) {
    self.model = model
    _showCalendar = State(initialValue: showCalendar)
  }

  var body: some View {
    // Full bleed along the bottom of the screen: the date/time row, the time labels, then the bar
    // itself against the screen's edge. The date/time row shares its strip with the timeline's
    // tooltip, which is drawn over it (the timeline comes later in the stack).
    ZStack(alignment: .topLeading) {
      if let t = model.currentTime {
        timeRow(t)
          .frame(height: 24)
          .padding(.horizontal, 16)
          .offset(y: -2.5)  // level with the tooltip
          .zIndex(showCalendar ? 1 : 0)
      }
      VStack(spacing: 2) {
        Color.clear.frame(height: 12)  // (the time labels: drawn behind, below)
        DayTimeline(model: model)
          .frame(height: 34)
      }
      .padding(.top, Self.labelLane)
    }
    .padding(.top, 12)
    .frame(maxWidth: .infinity)
    .labelsBehind(top: 12 + Self.labelLane) { TimeLabels(model: model) }
    .background(.ultraThinMaterial)
    .help("Drag to scrub · ⇧-drag for a clip · Pinch to zoom")
  }

  private func timeRow(_ t: Date) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(Self.timeFormat.string(from: t)).font(.system(size: 13, weight: .semibold).monospacedDigit())
        DateWithCalendar(model: model, date: t, label: Self.dayLabel(t), showCalendar: $showCalendar)
        if let there = TimeFormat.elsewhere(t, zone: model.context?.timeZone) {
          Text("(\(there))").font(.system(size: 12)).foregroundStyle(.secondary)
            .help("The time where this was recorded")
        }
        if let note = idleNote(t) {
          Label(note, systemImage: "moon.zzz").font(.system(size: 11)).foregroundStyle(.secondary)
        }
      }
      .reportingEndWidth(left: true)
      Spacer()
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        // While frames are still being indexed, their progress takes the place of "x minutes ago".
        if model.indexPending > 0 {
          IndexingIndicator(model: model)
        } else {
          Text(relative(t)).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        // Tasks that keep watching for something, at the far right.
        MonitorsButton(model: model)
      }
      .reportingEndWidth(left: false)
    }
  }

  /// "Inactive for 2h 10m after this" on the first frame of an inactive stretch, and the
  /// reverse on its last frame.
  private func idleNote(_ d: Date) -> String? {
    let t = d.timeIntervalSince1970
    for r in model.dayIdle {
      let len = shortDuration(r.upperBound - r.lowerBound)
      if abs(r.lowerBound - t) < 0.5 { return "Inactive for \(len) after this" }
      if abs(r.upperBound - t) < 0.5 { return "After \(len) inactive" }
    }
    return nil
  }

  private func relative(_ d: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .full
    return f.localizedString(for: d, relativeTo: Date())
  }
}

/// The date in the time row. Hovering it opens a month calendar above it, shaded by how much was
/// recorded each day; clicking a day goes there.
private struct DateWithCalendar: View {
  @ObservedObject var model: PlaybackModel
  let date: Date
  let label: String
  @Binding var showCalendar: Bool
  @State private var overLabel = false
  @State private var overCard = false
  @State private var closeTask: Task<Void, Never>?

  var body: some View {
    Text(label)
      .font(.system(size: 12))
      .foregroundStyle(showCalendar ? .primary : .secondary)
      .underline(showCalendar, pattern: .dot)
      .contentShape(Rectangle())
      .onHover { overLabel = $0; update() }
      .overlay(alignment: .bottomLeading) {
        if showCalendar {
          ActivityCalendar(model: model, shownDay: date) { day in
            model.jump(toDay: day)
          }
          .onHover { overCard = $0; update() }
          .fixedSize()
          .offset(x: -12, y: -24)
          .transition(.opacity.combined(with: .offset(y: 4)))
        }
      }
  }

  /// Opens right away; closes a moment after the pointer has left both the date and the card,
  /// so crossing the gap between them doesn't close it.
  private func update() {
    closeTask?.cancel()
    if overLabel || overCard {
      if !showCalendar { withAnimation(.easeOut(duration: 0.12)) { showCalendar = true } }
    } else {
      closeTask = Task { @MainActor in
        try? await Task.sleep(nanoseconds: 250_000_000)
        if !Task.isCancelled, !overLabel, !overCard {
          withAnimation(.easeIn(duration: 0.1)) { showCalendar = false }
        }
      }
    }
  }
}

/// A month of days shaded by recorded time; days with recordings can be clicked.
private struct ActivityCalendar: View {
  @ObservedObject var model: PlaybackModel
  let shownDay: Date
  let pick: (Date) -> Void
  @State private var month: Date

  private static let cal = Calendar.current
  private static let monthFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MMMM yyyy"
    return f
  }()

  init(model: PlaybackModel, shownDay: Date, pick: @escaping (Date) -> Void) {
    self.model = model
    self.shownDay = shownDay
    self.pick = pick
    _month = State(initialValue: Self.monthStart(shownDay))
  }

  private static func monthStart(_ d: Date) -> Date {
    cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
  }

  /// The months that have recordings, oldest and newest.
  private var bounds: (first: Date, last: Date)? {
    guard let first = model.dayActivity.keys.min(), let last = model.dayActivity.keys.max() else { return nil }
    return (Self.monthStart(first), Self.monthStart(last))
  }

  /// Leading blanks then each day of the month.
  private var cells: [Date?] {
    guard let range = Self.cal.range(of: .day, in: .month, for: month) else { return [] }
    let weekday = Self.cal.component(.weekday, from: month)
    let lead = (weekday - Self.cal.firstWeekday + 7) % 7
    return Array(repeating: nil, count: lead)
      + range.compactMap { Self.cal.date(byAdding: .day, value: $0 - 1, to: month) }
  }

  var body: some View {
    let maxActivity = max(1, model.dayActivity.values.max() ?? 1)
    VStack(spacing: 8) {
      HStack {
        Button { step(-1) } label: { Image(systemName: "chevron.left") }
          .disabled(bounds.map { month <= $0.first } ?? true)
        Spacer()
        Text(Self.monthFormat.string(from: month)).font(.system(size: 12, weight: .semibold))
        Spacer()
        Button { step(1) } label: { Image(systemName: "chevron.right") }
          .disabled(bounds.map { month >= $0.last } ?? true)
      }
      .buttonStyle(.plain)

      let symbols = Self.cal.veryShortStandaloneWeekdaySymbols
      let ordered = Array(symbols[(Self.cal.firstWeekday - 1)...] + symbols[..<(Self.cal.firstWeekday - 1)])
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 3), count: 7), spacing: 3) {
        ForEach(Array(ordered.enumerated()), id: \.offset) { _, s in
          Text(s).font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
        }
        ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
          if let day {
            dayCell(day, maxActivity: maxActivity)
          } else {
            Color.clear.frame(width: 26, height: 24)
          }
        }
      }
      HStack(spacing: 4) {
        Text("Less").font(.system(size: 9)).foregroundStyle(.tertiary)
        ForEach([0.15, 0.4, 0.65, 0.9], id: \.self) { o in
          RoundedRectangle(cornerRadius: 2).fill(Color.accentColor.opacity(o)).frame(width: 9, height: 9)
        }
        Text("More").font(.system(size: 9)).foregroundStyle(.tertiary)
      }
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.12)))
    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.08)))
    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
  }

  private func dayCell(_ day: Date, maxActivity: TimeInterval) -> some View {
    let seconds = model.dayActivity[day] ?? 0
    let recorded = seconds > 0
    let isShown = Self.cal.isDate(day, inSameDayAs: shownDay)
    let isToday = Self.cal.isDateInToday(day)
    // Square-root scale, so a light day still reads as "something" next to a very busy one.
    let level = recorded ? 0.15 + 0.75 * sqrt(seconds / maxActivity) : 0
    return Button { pick(day) } label: {
      Text("\(Self.cal.component(.day, from: day))")
        .font(.system(size: 11, weight: isToday ? .bold : .regular).monospacedDigit())
        .foregroundStyle(recorded ? Color.primary : Color.secondary.opacity(0.5))
        .frame(width: 26, height: 24)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(level)))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(isShown ? Color.white : .clear, lineWidth: 1.5))
    }
    .buttonStyle(.plain)
    .disabled(!recorded)
    .help(recorded ? "\(shortDuration(seconds)) recorded" : "Nothing recorded")
  }

  private func step(_ months: Int) {
    if let m = Self.cal.date(byAdding: .month, value: months, to: month) { month = m }
  }
}

/// What the timeline shows at a given width: `model.timelineSpan` of the compressed axis (active
/// time, with idle stretches and gaps squeezed to small breaks), centered on the current frame.
struct TimelineWindow {
  let axis: TimelineAxis
  /// Axis position of the left edge, and the axis seconds shown across `width`.
  let lo: Double
  let span: Double
  let width: CGFloat

  /// Breaks within a day: a few points zoomed in, a hairline zoomed all the way out. Between days:
  /// room for the midnight line.
  static func breakPoints(zoom: Double, crossesMidnight: Bool) -> Double {
    crossesMidnight ? 14 + 12 * zoom : 8 - 6.5 * zoom
  }

  @MainActor
  init(model: PlaybackModel, width: CGFloat) {
    let span = model.timelineSpan
    axis = model.timelineAxes.axis(active: model.activeTime, span: span,
                                   maximumSpan: model.maxTimelineSpan, width: Double(width))
    let center = axis.position((model.currentTime ?? Date()).timeIntervalSince1970)
    lo = center - span / 2
    self.span = span
    self.width = width
  }

  func x(_ t: TimeInterval) -> CGFloat { xAxis(axis.position(t)) }
  func xAxis(_ p: Double) -> CGFloat { CGFloat((p - lo) / span) * width }
  func time(atX x: CGFloat) -> TimeInterval { axis.time(lo + Double(x / max(1, width)) * span) }
  /// The real times at the two edges.
  var range: ClosedRange<TimeInterval> { axis.time(lo)...axis.time(lo + span) }
  /// Seconds of axis per point, for dragging.
  var secondsPerPoint: Double { span / Double(max(1, width)) }
  var showsDays: Bool { span > PlaybackModel.wideSpan * 1.5 }

  /// Label (and tick) times: wall-clock multiples of a step that leaves room between labels,
  /// only in active time; zoomed out to days, none (the days get labels instead).
  func marks() -> [TimeInterval] {
    guard !showsDays else { return [] }
    let steps: [TimeInterval] = [300, 600, 1800, 3600, 2 * 3600, 3 * 3600, 6 * 3600]
    let step = steps.first { $0 / secondsPerPoint >= 70 } ?? steps.last!
    let r = range
    let cal = Calendar.current
    guard let start = cal.dateInterval(of: .day, for: Date(timeIntervalSince1970: r.lowerBound))?.start.timeIntervalSince1970 else { return [] }
    var out: [TimeInterval] = []
    var t = start + ((r.lowerBound - start) / step).rounded(.down) * step
    while t <= r.upperBound, out.count < 400 {
      if t >= r.lowerBound, axis.isActive(t) { out.append(t) }
      t += step
    }
    return out
  }

  /// Each day with active time on screen, with the x span of its active time.
  func days() -> [(day: Date, x0: CGFloat, x1: CGFloat)] {
    let cal = Calendar.current
    let r = range
    var out: [(Date, CGFloat, CGFloat)] = []
    for seg in axis.segments where seg.end >= r.lowerBound && seg.start <= r.upperBound {
      let day = cal.startOfDay(for: Date(timeIntervalSince1970: seg.start))
      // From the segment's own place on the axis: a time exactly at a boundary belongs to the
      // segment after it, which would stretch this lump across the break.
      let x0 = xAxis(seg.at), x1 = xAxis(seg.at + (seg.end - seg.start))
      if let last = out.last, last.0 == day {
        out[out.count - 1].2 = x1
      } else {
        out.append((day, x0, x1))
      }
    }
    return out
  }

  /// Midnights within the range (where one day ends and the next begins).
  func midnights() -> [TimeInterval] {
    let cal = Calendar.current
    let r = range
    var out: [TimeInterval] = []
    var d = cal.startOfDay(for: Date(timeIntervalSince1970: r.lowerBound))
    let end = min(r.upperBound, Date().timeIntervalSince1970)  // none in the future
    while let next = cal.date(byAdding: .day, value: 1, to: d), next.timeIntervalSince1970 <= end, out.count < 60 {
      out.append(next.timeIntervalSince1970)
      d = next
    }
    return out
  }
}

/// The day containing the current frame: recorded spans, search matches, the pending delete
/// range, and a draggable playhead.
private struct DayTimeline: View {
  @ObservedObject var model: PlaybackModel
  @State private var hoverX: CGFloat?
  /// This drag started with Shift held: it picks a time range instead of scrubbing.
  @State private var pickingRange: Bool?
  /// Where the playhead was on the axis when a drag began; dragging pans the strip from there.
  @State private var dragStartTime: TimeInterval?
  /// The drag moved far enough to be a pan rather than a click.
  @State private var panned = false

  private func run(at t: TimeInterval) -> PlaybackModel.AppRun? {
    model.dayRuns.first { $0.start <= t && t <= $0.end }
  }

  var body: some View {
    GeometryReader { geo in
      let win = TimelineWindow(model: model, width: geo.size.width)
      let range = win.range
      let x: (TimeInterval) -> CGFloat = { win.x($0) }

      // Zoomed out to days: each day is its own rounded lump, with the gaps between them showing.
      let lumps = win.showsDays ? win.days() : []
      let lumpPath: (CGSize) -> Path = { size in
        var p = Path()
        for d in lumps {
          p.addRoundedRect(in: CGRect(x: d.x0, y: (size.height - 18) / 2, width: max(3, d.x1 - d.x0), height: 18),
                           cornerSize: CGSize(width: 4, height: 4))
        }
        return p
      }
      ZStack(alignment: .leading) {
        if lumps.isEmpty {
          // (Nothing behind the bar: it sits on the HUD's own material. Clear, so the whole strip still takes the pointer.)
          Color.clear
        } else {
          Canvas { ctx, size in ctx.fill(lumpPath(size), with: .color(Color.white.opacity(0.08))) }
            .allowsHitTesting(false)
        }

        // Recorded time, colored by the app or site in front. (Redrawn every frame only while new runs fade in.)
        TimelineView(.animation(paused: model.runsArrived == nil)) { tl in
          Canvas { ctx, size in
            if !lumps.isEmpty { ctx.clip(to: lumpPath(size)) }
            for r in model.dayRuns where r.end >= range.lowerBound && r.start <= range.upperBound {
              let x0 = x(max(range.lowerBound, r.start)), x1 = x(min(range.upperBound, r.end))
              let rect = CGRect(x: x0, y: (size.height - 18) / 2, width: max(1.5, x1 - x0), height: 18)
              let o = model.runOpacity(r, now: tl.date)
              guard o > 0 else { continue }
              ctx.fill(Path(rect), with: .color(AppPalette.color(for: r.key, in: model.dayColors).opacity(o)))
            }
          }
        }
        .allowsHitTesting(false)

        // When the search matched: a band per stretch of time (at least 2 pt wide).
        Canvas { ctx, size in
          for r in model.matchRanges where r.upperBound >= range.lowerBound && r.lowerBound <= range.upperBound {
            let x0 = x(max(range.lowerBound, r.lowerBound)), x1 = x(min(range.upperBound, r.upperBound))
            ctx.fill(Path(CGRect(x: x0, y: 4, width: max(2, x1 - x0), height: size.height - 8)), with: .color(.yellow.opacity(0.85)))
          }
        }
        .allowsHitTesting(false)

        // The time range picked for a video clip.
        if let r = model.clipRange {
          let s = max(range.lowerBound, r.lowerBound), e = min(range.upperBound, r.upperBound)
          if e > s {
            Rectangle().fill(Color.accentColor.opacity(0.4))
              .overlay(Rectangle().strokeBorder(Color.accentColor, lineWidth: 1.5))
              .frame(width: max(2, x(e) - x(s)))
              .offset(x: x(s))
              .allowsHitTesting(false)
          }
        }

        // Every stretch of the app or website about to be excluded and deleted (at least 2 pt wide).
        if !model.pendingDeleteStretches.isEmpty {
          Canvas { ctx, size in
            for r in model.pendingDeleteStretches where r.upperBound >= range.lowerBound && r.lowerBound <= range.upperBound {
              let x0 = x(max(range.lowerBound, r.lowerBound)), x1 = x(min(range.upperBound, r.upperBound))
              ctx.fill(Path(CGRect(x: x0, y: 0, width: max(2, x1 - x0), height: size.height)), with: .color(.red.opacity(0.6)))
            }
          }
          .allowsHitTesting(false)
        }

        if let r = model.pendingDeleteRange {
          let s = max(range.lowerBound, r.lowerBound.timeIntervalSince1970)
          let e = min(range.upperBound, r.upperBound.timeIntervalSince1970)
          if e > s {
            Rectangle().fill(Color.red.opacity(0.45))
              .frame(width: max(2, x(e) - x(s)))
              .offset(x: x(s))
              .allowsHitTesting(false)
          }
        }

        // (The rest of today, which hasn't happened yet, is left empty: that's how the end reads.)

        // A tick at each time label, taller on the hour; a full-height line at midnight.
        ForEach(win.marks(), id: \.self) { m in
          let onHour = Calendar.current.component(.minute, from: Date(timeIntervalSince1970: m)) == 0
          Rectangle().fill(Color.white.opacity(onHour ? 0.3 : 0.15)).frame(width: 1, height: onHour ? 12 : 6)
            .offset(x: x(m), y: onHour ? -11 : -14)
            .allowsHitTesting(false)
        }
        ForEach(win.midnights(), id: \.self) { m in
          // In the middle of the break between the two days.
          Rectangle().fill(Color.white.opacity(0.55)).frame(width: 1)
            .offset(x: (x(m - 0.001) + x(m)) / 2)
            .allowsHitTesting(false)
        }

        // Bookmarks: a small flag above the bar; click to jump there with the region selected.
        ForEach(model.dayBookmarks.filter { $0.time >= range.lowerBound && $0.time <= range.upperBound }) { b in
          Button { model.show(bookmarkAt: b.time, region: b.region) } label: {
            Image(systemName: "bookmark.fill")
              .font(.system(size: 10))
              .foregroundStyle(Color.orange)
              .shadow(color: .black.opacity(0.6), radius: 1)
          }
          .buttonStyle(.plain)
          .help(bookmarkHelp(b))
          .offset(x: x(b.time) - 5, y: -15)
        }

        // Just before the first recording: the way into the history of everything before it.
        if let first = model.libraryFirst, x(first) > 150, x(first) < geo.size.width + 150 {
          Button { model.setPrologue(CosmicPrologue.end) } label: {
            Label("Before your recordings", systemImage: "chevron.left")
              .font(.system(size: 11))
              .foregroundStyle(.secondary)
              .fixedSize()
          }
          .buttonStyle(.plain)
          .help("Scroll back past the first recording for the history of everything")
          .position(x: x(first) - 80, y: 17)
        }

        if let t = model.currentTime?.timeIntervalSince1970 {
          Capsule().fill(Color.white)
            .frame(width: 3, height: 30)
            .shadow(radius: 2)
            .offset(x: x(t) - 1.5)
        }
      }
      .overlay(alignment: .topLeading) {
        // The label sits over the hovered point, or else over the playhead (following it while
        // scrubbing). Not while a clip range is up: its start and end frames are shown instead.
        let hoverX = model.clipRange != nil || model.pendingDeleteRange != nil ? nil : hoverX ?? model.currentTime.map { x($0.timeIntervalSince1970) }
        if let hx = hoverX, let gap = win.axis.breakAround(win.time(atX: hx)) {
          let idle = model.dayIdle.contains { $0.lowerBound <= gap.lowerBound + 1 && $0.upperBound >= gap.upperBound - 1 }
          let lx = min(max(hx - 80, 0), geo.size.width - 200)
          IdleHoverLabel(range: gap, idle: idle)
            .fixedSize()
            .overlay(alignment: .bottomLeading) { TooltipPointer().offset(x: hx - lx - TooltipPointer.size.width / 2, y: TooltipPointer.size.height) }
            .offset(x: lx, y: -31)  // over the time labels, pointer touching the bar
            .allowsHitTesting(false)
        } else if let hx = hoverX, let run = run(at: win.time(atX: hx)) {
          let lx = min(max(hx - 80, 0), geo.size.width - 160)
          HoverLabel(run: run, color: AppPalette.color(for: run.key, in: model.dayColors))
            .fixedSize()
            .overlay(alignment: .bottomLeading) { TooltipPointer().offset(x: hx - lx - TooltipPointer.size.width / 2, y: TooltipPointer.size.height) }
            .offset(x: lx, y: -31)  // over the time labels, pointer touching the bar
            .allowsHitTesting(false)
        }
      }
      .onContinuousHover { phase in
        switch phase {
        case .active(let p): hoverX = p.x
        case .ended: hoverX = nil
        }
      }
      .contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance: 0)
        .onChanged { v in
          let time: (CGFloat) -> TimeInterval = { win.time(atX: min(max(0, $0), geo.size.width)) }
          if pickingRange == nil {
            pickingRange = NSEvent.modifierFlags.contains(.shift)
            dragStartTime = model.currentTime?.timeIntervalSince1970
          }
          guard pickingRange == true else {
            // Dragging pans the strip under the fixed playhead, like pulling a strip of film.
            guard panned || abs(v.translation.width) >= 3, let t0 = dragStartTime else { return }
            panned = true
            // From the time the drag began at, placed on the strip as it is now: the strip is laid out
            // again when the drag reaches another day, and a place on the old one means nothing on it.
            model.seek(toTime: win.axis.time(win.axis.position(t0) - Double(v.translation.width) * win.secondsPerPoint))
            return
          }
          // Shift-drag: the range dragged over. Shift-click: from the playhead to the click.
          // (Never past the first or the last recording.)
          let end = model.withinRecordings(time(v.location.x))
          let start = model.withinRecordings(abs(v.translation.width) < 3 ? (model.currentTime?.timeIntervalSince1970 ?? end) : time(v.startLocation.x))
          model.clipRange = start == end ? nil : min(start, end)...max(start, end)
        }
        .onEnded { v in
          // A click (no pan) jumps to the clicked time, which then slides to the middle.
          if pickingRange == false, !panned {
            model.seek(toTime: win.time(atX: min(max(0, v.location.x), geo.size.width)))
          }
          pickingRange = nil
          dragStartTime = nil
          panned = false
        })
    }
  }

  /// Left edges for the start and end labels: centered over their ends, pushed apart side by side
  /// when the range is too short for both, and kept on screen.
  static func edgeLabelPositions(_ ends: [CGFloat], width: CGFloat) -> [CGFloat] {
    let w = ClipEdgeLabel.width, gap: CGFloat = 8
    var a = ends[0] - w / 2, b = ends[1] - w / 2
    if a + w + gap > b {
      let mid = (ends[0] + ends[1]) / 2
      a = mid - w - gap / 2
      b = mid + gap / 2
    }
    if a < 0 { b -= a; a = 0 }
    if b + w > width { let d = b + w - width; a -= d; b -= d }
    return [max(0, a), b]
  }

  private func bookmarkHelp(_ b: TextDatabase.Bookmark) -> String {
    let f = TimeFormat.seconds
    let what = b.text.map { " — " + String($0.prefix(80)) } ?? ""
    return "Bookmark, \(f.string(from: Date(timeIntervalSince1970: b.time)))\(what)"
  }

}

/// The start and end frames of the range about to be deleted, or else of a clip range, over its two
/// ends on the timeline; drag one to move that end. Its own layer over the timeline bar (as wide, and
/// bottom-aligned with it): the labels stand above the bar, where the bar itself isn't touched.
private struct RangeEdgeHandles: View {
  @ObservedObject var model: PlaybackModel
  /// An end of a range being dragged by its label: the range's other end, and where this one started.
  @State private var edgeDrag: (anchor: TimeInterval, x0: CGFloat)?
  /// The labels, the gap to the bar, and the bar.
  static let height = ClipEdgeLabel.height + 14 + 34

  var body: some View {
    GeometryReader { geo in
      let win = TimelineWindow(model: model, width: geo.size.width)
      if let r = model.pendingDeleteRange, model.deleteEdges.count == 2 {
        edgeLabels(model.deleteEdges, bounds: r.lowerBound.timeIntervalSince1970...r.upperBound.timeIntervalSince1970, win: win, width: geo.size.width) {
          model.pendingDeleteRange = Date(timeIntervalSince1970: $0.lowerBound)...Date(timeIntervalSince1970: $0.upperBound)
        }
      } else if let r = model.clipRange, model.pendingDeleteRange == nil, model.clipEdges.count == 2 {
        edgeLabels(model.clipEdges, bounds: r, win: win, width: geo.size.width) { model.clipRange = $0 }
      }
    }
    .frame(height: Self.height)
  }

  /// The start and end frames of a range, over its two ends. Dragging one moves that end of the range
  /// (past the other end, they trade places).
  private func edgeLabels(_ edges: [(time: TimeInterval, image: CGImage?)], bounds: ClosedRange<TimeInterval>, win: TimelineWindow,
                          width: CGFloat, set: @escaping (ClosedRange<TimeInterval>) -> Void) -> some View {
    let ends = [win.x(edges[0].time), win.x(edges[1].time)]
    let lefts = DayTimeline.edgeLabelPositions(ends, width: width)
    return ZStack(alignment: .topLeading) {
      ForEach(0..<2, id: \.self) { i in
        let e = edges[i]
        let lx = lefts[i]
        // The pointer stays over its end of the range, within the label's bottom edge.
        let px = min(max(ends[i] - lx - TooltipPointer.size.width / 2, 8), ClipEdgeLabel.width - TooltipPointer.size.width - 8)
        ClipEdgeLabel(time: e.time, image: e.image, isStart: i == 0)
          .overlay(alignment: .bottomLeading) {
            TooltipPointer().offset(x: px, y: TooltipPointer.size.height)
          }
          .contentShape(Rectangle())
          .onHover { inside in
            if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
          }
          .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { v in
              // From where this end was when the drag began (where its label points, if it's off screen).
              if edgeDrag == nil {
                edgeDrag = (anchor: i == 0 ? bounds.upperBound : bounds.lowerBound, x0: min(max(ends[i], 0), width))
              }
              guard let drag = edgeDrag else { return }
              // (Never past the first or the last recording.)
              let t = model.withinRecordings(win.time(atX: min(max(drag.x0 + v.translation.width, 0), width)))
              let anchor = model.withinRecordings(drag.anchor)
              if t != anchor { set(min(t, anchor)...max(t, anchor)) }
            }
            .onEnded { _ in edgeDrag = nil })
          .offset(x: lx)
      }
    }
  }
}

/// Stable colors per app/site so the same thing looks the same every day.
enum AppPalette {
  static let colors: [Color] = [
    Color(red: 0.30, green: 0.56, blue: 0.96), Color(red: 0.96, green: 0.55, blue: 0.24),
    Color(red: 0.36, green: 0.78, blue: 0.47), Color(red: 0.86, green: 0.36, blue: 0.52),
    Color(red: 0.62, green: 0.47, blue: 0.93), Color(red: 0.25, green: 0.77, blue: 0.80),
    Color(red: 0.93, green: 0.79, blue: 0.27), Color(red: 0.89, green: 0.40, blue: 0.33),
    Color(red: 0.55, green: 0.73, blue: 0.29), Color(red: 0.80, green: 0.52, blue: 0.85),
    Color(red: 0.45, green: 0.62, blue: 0.75), Color(red: 0.78, green: 0.63, blue: 0.47),
  ]

  /// Each key's color, from a stable hash so it's the same every day (two apps can share one).
  static func preferred(_ key: String) -> Int {
    // FNV-1a so the color doesn't change between launches (Swift's hashValue is seeded).
    var h: UInt32 = 2_166_136_261
    for b in key.lowercased().utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
    return Int(h % UInt32(colors.count))
  }

  static func color(for key: String, in map: [String: Int] = [:]) -> Color {
    if key == "Unknown" { return Color.white.opacity(0.28) }
    return colors[map[key] ?? preferred(key)]
  }
}

/// A length of time in a few characters: "5m", "2h 10m".
private func shortDuration(_ t: TimeInterval) -> String {
  let m = Int(t / 60)
  return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(max(1, m))m"
}

/// A break in the timeline: inactive (screen unchanged) or not recorded at all.
private struct IdleHoverLabel: View {
  let range: ClosedRange<TimeInterval>
  let idle: Bool
  private static let fmt = TimeFormat.minutes

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: idle ? "moon.zzz" : "pause.circle").font(.system(size: 10))
      Text(idle ? "Inactive" : "Not recorded").font(.system(size: 12, weight: .semibold))
      Text("\(Self.fmt.string(from: Date(timeIntervalSince1970: range.lowerBound)))–\(Self.fmt.string(from: Date(timeIntervalSince1970: range.upperBound))) · \(shortDuration(range.upperBound - range.lowerBound))")
        .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
    }
    .padding(.horizontal, 9).padding(.vertical, 5)
    .background(RoundedRectangle(cornerRadius: 7).fill(TooltipPointer.color))
  }
}

/// The little triangle under a timeline tooltip, pointing at the spot it describes.
struct TooltipPointer: View {
  static let size = CGSize(width: 12, height: 6)
  static let color = Color(white: 0.12)

  var body: some View {
    Path { p in
      p.move(to: .zero)
      p.addLine(to: CGPoint(x: Self.size.width, y: 0))
      p.addLine(to: CGPoint(x: Self.size.width / 2, y: Self.size.height))
      p.closeSubpath()
    }
    .fill(Self.color)
    .frame(width: Self.size.width, height: Self.size.height)
  }
}

/// One end of a clip range on the timeline: that frame, small, with its time.
private struct ClipEdgeLabel: View {
  let time: TimeInterval
  let image: CGImage?
  let isStart: Bool
  static let width: CGFloat = 168
  static let height: CGFloat = 132
  private static let fmt = TimeFormat.seconds

  var body: some View {
    VStack(spacing: 5) {
      Group {
        if let image {
          Image(decorative: image, scale: 1).resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
        } else {
          Color.white.opacity(0.06)
        }
      }
      .frame(width: Self.width - 12, height: 90)
      .clipShape(RoundedRectangle(cornerRadius: 4))
      HStack(spacing: 4) {
        Text(isStart ? "Start" : "End").font(.system(size: 11, weight: .semibold))
        Text(Self.fmt.string(from: Date(timeIntervalSince1970: time)))
          .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
      }
    }
    .padding(6)
    .frame(width: Self.width, height: Self.height)
    .background(RoundedRectangle(cornerRadius: 8).fill(TooltipPointer.color))
  }
}

private struct HoverLabel: View {
  let run: PlaybackModel.AppRun
  let color: Color
  private static let fmt = TimeFormat.minutes

  var body: some View {
    HStack(spacing: 6) {
      RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
      Text(run.key).font(.system(size: 12, weight: .semibold))
      if let app = run.app, app != run.key { Text(app).font(.system(size: 11)).foregroundStyle(.secondary) }
      Text("\(Self.fmt.string(from: Date(timeIntervalSince1970: run.start)))–\(Self.fmt.string(from: Date(timeIntervalSince1970: run.end)))")
        .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
    }
    .padding(.horizontal, 9).padding(.vertical, 5)
    .background(RoundedRectangle(cornerRadius: 7).fill(TooltipPointer.color))
  }
}

/// Times under the timeline, sliding with it: every few minutes to hours depending on the zoom
/// ("3 PM" on the hour), the date after each midnight, and zoomed out to a week, each day's name
/// under its lump.
private struct TimeLabels: View {
  @ObservedObject var model: PlaybackModel

  private struct Item: Identifiable {
    let id: String
    let x: CGFloat
    let text: String
    let strong: Bool
  }

  var body: some View {
    GeometryReader { geo in
      let win = TimelineWindow(model: model, width: geo.size.width)
      ForEach(items(win)) { item in
        Text(item.text)
          .font(.system(size: 10, weight: item.strong ? .medium : .regular).monospacedDigit())
          // (Bright enough to read over whatever the material has behind it.)
          .foregroundStyle(item.strong ? .primary : .secondary)
          .fixedSize()
          .position(x: item.x, y: 6)
          // Fade out toward the ends instead of piling up there.
          .opacity(min(1, min(item.x, geo.size.width - item.x) / 24))
      }
    }
    .clipped()
  }

  /// Day labels first (they win where labels would overlap), then times, dropping any that would
  /// crowd a label already placed.
  private func items(_ win: TimelineWindow) -> [Item] {
    let cal = Calendar.current
    var candidates: [Item] = []
    // A day's label has its year where the year changes (and on the first, if it isn't this year's), as a calendar does.
    var lastYear: Int?
    func dayText(_ day: Date) -> String {
      let year = cal.component(.year, from: day)
      defer { lastYear = year }
      let withYear = lastYear.map { $0 != year } ?? !TimeFormat.isThisYear(day)
      return (withYear ? Self.dayYearFormat : Self.dayFormat).string(from: day)
    }
    if win.showsDays {
      for d in win.days() {
        candidates.append(Item(id: "d\(d.day.timeIntervalSince1970)", x: (d.x0 + d.x1) / 2,
                               text: dayText(d.day), strong: cal.isDateInToday(d.day)))
      }
    } else {
      for m in win.midnights() {
        // At the first active time of the new day.
        let firstActive = win.axis.segments.first { $0.end > m }.map { max($0.start, m) } ?? m
        candidates.append(Item(id: "m\(m)", x: win.x(firstActive) + 30, text: dayText(Date(timeIntervalSince1970: m)), strong: true))
      }
      for t in win.marks() {
        let d = Date(timeIntervalSince1970: t)
        let onHour = cal.component(.minute, from: d) == 0
        candidates.append(Item(id: "t\(t)", x: win.x(t), text: (onHour ? Self.hourFormat : Self.minuteFormat).string(from: d), strong: onHour))
      }
    }
    var placed: [Item] = []
    for c in candidates where !placed.contains(where: { abs($0.x - c.x) < 56 }) {
      placed.append(c)
    }
    return placed
  }

  private static let hourFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "h a"; return f }()
  private static let minuteFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "h:mm"; return f }()
  private static let dayFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE MMM d"; return f }()
  private static let dayYearFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE MMM d, yyyy"; return f }()
}

/// 0 below `a`, 1 above `b`, eased in between.
func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double {
  let t = min(max((x - a) / (b - a), 0), 1)
  return t * t * (3 - 2 * t)
}

/// Positive = back in time. Vertical: scroll down goes back, up goes forward. A horizontal
/// trackpad swipe drags the timeline strip under the fixed playhead: swiping right pulls earlier
/// time into the middle. A plain mouse wheel with ⇧ held arrives as horizontal but should behave
/// like the vertical wheel, so it's flipped the same way.
func playbackDelta(dy: CGFloat, dx: CGFloat, precise: Bool) -> CGFloat {
  if abs(dy) >= abs(dx) { return -dy }
  return precise ? dx : -dx
}

/// Keeps a scroll gesture to the axis it's mostly moving along, without any sudden switch. A swipe is
/// never purely sideways or purely up and down, and taking whichever axis is larger event by event
/// makes the timeline jump whenever the other one briefly wins (its direction can be the opposite).
/// Instead the movement along each axis is added up over the gesture, and each axis counts by its share
/// of the total: an axis with most of the movement counts in full, one with little is ignored, and in
/// between it fades. At the start, before there's enough movement to tell, both count. Everything
/// changes gradually with the movement, so there's no moment where the timeline jumps. A gesture ends
/// with a new touch or a pause in the events (momentum after the fingers lift carries on).
struct ScrollAxisLock {
  enum Axis { case vertical, horizontal }
  private var last: TimeInterval = -.infinity
  /// Movement so far in the gesture along each axis (points, regardless of direction).
  private var travelled = CGSize.zero
  private var wheel = false

  /// Events further apart than this are separate gestures.
  static let gap: TimeInterval = 0.25
  /// Movement (points, both axes together) over which the gesture's direction is taken on trust.
  static let settle: CGFloat = 14
  /// An axis with less than `ignoredBelow` of the movement doesn't count; with more than `fullAbove`
  /// it counts in full.
  static let ignoredBelow = 0.35, fullAbove = 0.65

  /// The gesture Playback is following (main thread only).
  @MainActor static var shared = ScrollAxisLock()

  /// How much each axis counts right now (0…1).
  var weights: (horizontal: Double, vertical: Double) {
    let total = Double(travelled.width + travelled.height)
    guard total > 0 else { return (1, 1) }
    // (A wheel's notches come one axis at a time: no need to wait and see.)
    let sure = wheel ? 1 : min(1, total / Double(Self.settle))
    func weight(_ share: Double) -> Double {
      1 - sure * (1 - smooth(share, Self.ignoredBelow, Self.fullAbove))
    }
    return (weight(Double(travelled.width) / total), weight(Double(travelled.height) / total))
  }

  /// The axis the gesture has settled on, once it clearly has.
  var axis: Axis? {
    let w = weights
    return w.horizontal > 0.9 && w.vertical < 0.1 ? .horizontal : w.vertical > 0.9 && w.horizontal < 0.1 ? .vertical : nil
  }

  /// What `playbackDelta` gives, each axis counted by its weight. `began`: a new touch.
  mutating func delta(dy: CGFloat, dx: CGFloat, precise: Bool, began: Bool = false,
                      now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> CGFloat {
    if began || now - last > Self.gap { travelled = .zero }
    last = now
    wheel = !precise
    travelled.width += abs(dx)
    travelled.height += abs(dy)
    let w = weights
    return CGFloat(w.vertical) * -dy + CGFloat(w.horizontal) * (precise ? dx : -dx)
  }
}

/// App icons by bundle ID, looked up once each (nil for apps that aren't installed).
@MainActor
enum AppIconCache {
  private static var icons: [String: NSImage?] = [:]

  static func icon(bundleID: String?) -> NSImage? {
    guard let id = bundleID, !id.isEmpty else { return nil }
    if let cached = icons[id] { return cached }
    let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
    icons[id] = icon
    return icon
  }
}

/// A suggested question above the search bar, e.g. "Transcribe recent Zoom meeting".
private struct SuggestionPill: View {
  let title: String
  let run: () -> Void
  static let height: CGFloat = 28
  @State private var hovered = false

  var body: some View {
    Button(action: run) {
      Text(title).font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .help("Ask the agent")
    .background(Capsule().fill(.ultraThinMaterial))
    .overlay(Capsule().strokeBorder(Color.white.opacity(hovered ? 0.3 : 0.14)))
    .onHover { hovered = $0 }
    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
  }
}

/// Tells a search running on the database's queue that its results are no longer wanted.
final class SearchCancellation: @unchecked Sendable {
  private let lock = NSLock()
  private var cancelled = false
  var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
  func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}
