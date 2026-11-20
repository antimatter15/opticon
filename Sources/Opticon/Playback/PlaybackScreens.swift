import AppKit
import SwiftUI

/// Playback across several screens. When more than one of the screens connected now shows a display that was
/// recorded in the last day, Playback opens on each of them: every screen shows its own display as it was at the
/// moment Playback is at (that display's latest frame at or before it), and the current frame (with search
/// highlights, the mouse's trail and the selection) is on the screen of the display it was recorded on. A frame of
/// a display that isn't connected now is shown on the screen Playback opened on, with the timeline, as always.

/// A screen's picture while the current frame is on another: its display's latest frame at or before the moment.
struct StandIn {
  /// Which frame it is: its recording's file and frame number.
  let frame: String
  let time: TimeInterval
  let image: CGImage
}

extension PlaybackModel {
  /// The display a frame (by index) was recorded on, by UUID.
  func display(of index: Int) -> String? {
    guard frames.indices.contains(index), segmentDisplay.indices.contains(frames[index].segment) else { return nil }
    return segmentDisplay[frames[index].segment]
  }

  /// The other screen showing the current frame (its display's UUID), or nil when it's on the main screen.
  var currentScreen: String? {
    guard !otherScreens.isEmpty, let p = imageShownPosition, let d = display(of: p), otherScreens.contains(d) else { return nil }
    return d
  }

  /// What the main screen shows while the current frame is on another screen: its own display's latest frame.
  var mainStandIn: StandIn? {
    guard currentScreen != nil, let main = mainScreenDisplay else { return nil }
    return standIns[main]
  }

  /// Decides which other screens Playback shows (`connected`: the displays connected now, by UUID; `main`: the one
  /// Playback opened on): when two or more of them were recorded in the last day, each besides the main one.
  func setUpScreens(main: String?, connected: [String], now: Date = Date()) {
    mainScreenDisplay = main
    // (Recordings started in the last day, and a little before: one started earlier may still have been going.)
    let recent = database?.displaysRecorded(since: now.addingTimeInterval(-86_400 - 3600).timeIntervalSince1970) ?? []
    let shown = connected.filter(recent.contains)
    otherScreens = shown.count >= 2 ? shown.filter { $0 != main } : []
    indexDisplayFrames()
  }

  /// Lists each shown display's frames (again after the recordings are listed again), in the background: one pass
  /// over every frame, looking each up by its recording's slot (not its display's name), so Playback doesn't wait for
  /// it as it opens. The screens get their pictures once it's done.
  func indexDisplayFrames() {
    guard !otherScreens.isEmpty else { displayFrames = [:]; return }
    var wanted = otherScreens
    if let main = mainScreenDisplay, !wanted.contains(main) { wanted.append(main) }
    let slots = segmentDisplay.map { d in d.flatMap { wanted.firstIndex(of: $0) } ?? -1 }
    let frames = self.frames, generation = windowGeneration
    displayFramesTask?.cancel()
    displayFramesTask = Task { [weak self] in
      let lists = await Task.detached(priority: .userInitiated) { () -> [[Int]] in
        var lists = Array(repeating: [Int](), count: wanted.count)
        for i in frames.indices {
          let s = frames[i].segment
          if s < slots.count, slots[s] >= 0 { lists[slots[s]].append(i) }
        }
        return lists
      }.value
      guard let self, !Task.isCancelled, self.windowGeneration == generation else { return }
      self.displayFrames = Dictionary(uniqueKeysWithValues: zip(wanted, lists))
      self.refreshStandIns()
    }
  }

  /// The latest frame of a display at or before `position` (an index into `frames`).
  func latestFrame(of display: String, atOrBefore position: Int) -> Int? {
    guard let list = displayFrames[display], !list.isEmpty else { return nil }
    var lo = 0, hi = list.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if list[mid] <= position { lo = mid + 1 } else { hi = mid }
    }
    return lo > 0 ? list[lo - 1] : nil
  }

  /// Brings each screen's picture up to the moment: the screens not showing the current frame get their display's
  /// latest frame at or before it (decoded a moment later, the newest asked for winning, while scrubbing). From the
  /// window when it's there; from the index when it isn't (the display wasn't recorded in the window's days, or
  /// only on a recording that started before them).
  func refreshStandIns() {
    guard !otherScreens.isEmpty, frames.indices.contains(position) else { return }
    let currentDisplay = display(of: position)
    let now = frames[position].time
    var wanted = otherScreens.filter { $0 != currentDisplay }
    // (The main screen needs one only while the current frame is on another screen.)
    if let main = mainScreenDisplay, let d = currentDisplay, otherScreens.contains(d) { wanted.append(main) }
    for uuid in wanted {
      var known: (url: URL, index: Int, time: TimeInterval)?
      if let i = latestFrame(of: uuid, atOrBefore: position), let lo = windowRange?.lowerBound, frames[i].time >= lo,
        segments.indices.contains(frames[i].segment) {
        known = (segments[frames[i].segment].url, frames[i].index, frames[i].time)
      }
      if let k = known, standIns[uuid]?.frame == "\(k.url.path)#\(k.index)" { continue }
      standInTasks[uuid]?.cancel()
      let db = database, folder = self.folder
      standInTasks[uuid] = Task { [weak self] in
        // (While scrubbing, only where it stops.)
        try? await Task.sleep(nanoseconds: 40_000_000)
        guard let self, !Task.isCancelled else { return }
        var frame = known
        if frame == nil, let db {
          frame = await Task.detached(priority: .userInitiated) {
            db.latestFrame(ofDisplay: uuid, atOrBefore: now).map { (folder.appendingPathComponent($0.path), $0.index, $0.time) }
          }.value
        }
        guard !Task.isCancelled else { return }
        guard let f = frame else {
          self.standIns[uuid] = nil
          return
        }
        let key = "\(f.url.path)#\(f.index)"
        if self.standIns[uuid]?.frame == key { return }
        var image = await self.standInDecoder.image(url: f.url, index: f.index)
        if image == nil, !Task.isCancelled {
          self.standInDecoder.forget(f.url)
          image = await self.standInDecoder.image(url: f.url, index: f.index, exact: false)
        }
        guard !Task.isCancelled, let image else { return }
        self.standIns[uuid] = StandIn(frame: key, time: f.time, image: image)
      }
    }
  }

  /// Playback closed: what the other screens held goes.
  func clearScreens() {
    displayFramesTask?.cancel()
    for t in standInTasks.values { t.cancel() }
    standInTasks = [:]
    standIns = [:]
    otherScreens = []
  }
}

/// What another screen shows in Playback: the current frame when it was recorded on this screen's display (with
/// its highlights, trail and selection), else this display's latest frame before it; the display's name and the
/// time of what's shown in a corner.
struct OtherScreenView: View {
  @ObservedObject var model: PlaybackModel
  let display: String

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      Color.black.ignoresSafeArea()
      if model.prologue == nil, model.bookmarks == nil {
        if model.currentScreen == display, let img = model.image {
          FrameWithHighlights(image: img, highlights: model.highlights, bookmarks: model.bookmarkRegionsOnFrame, model: model,
                              pageLink: model.pageLink,
                              mouseTrail: model.mouseTrailPosition == model.imageShownPosition ? model.mouseTrail : [],
                              selection: model.selection,
                              debug: model.debugOverlay ? (boxes: model.debugBoxes, info: model.debugInfo) : nil,
                              onOtherScreen: true)
          label(time: model.imageShownPosition.flatMap { model.frames.indices.contains($0) ? model.frames[$0].time : nil }, current: true)
        } else if let s = model.standIns[display] {
          StandInImage(image: s.image)
          label(time: s.time, current: false)
        } else if model.hasShownFrame {
          Text("Nothing recorded on \(model.displayNames[display] ?? "this display") before this")
            .font(.system(size: 14)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        PlaybackEdgeGlow()
      }
    }
    .environment(\.colorScheme, .dark)
  }

  private func label(time: TimeInterval?, current: Bool) -> some View {
    HStack(spacing: 6) {
      Circle().fill(current ? Color.accentColor : Color.white.opacity(0.35)).frame(width: 7, height: 7)
      Text(model.displayNames[display] ?? "Display").font(.system(size: 12, weight: .semibold))
      if let time {
        Text(Date(timeIntervalSince1970: time), format: .dateTime.hour().minute().second())
          .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 10).padding(.vertical, 6)
    .background(Capsule().fill(Color.black.opacity(0.6)))
    .padding(20)
    .allowsHitTesting(false)
  }
}

/// A screen's display as it was (not the current frame): the picture alone, aspect-fit.
struct StandInImage: View {
  let image: CGImage
  var body: some View {
    Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// Playback's window on another screen. It never takes the keyboard (that stays with the main one, so keys, Esc and
/// copying work as ever); scrolling over it moves through time like over the main one, and its first click counts.
final class OtherScreenPanel: NSPanel {
  var onScroll: ((NSEvent) -> Void)?
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .scrollWheel, let onScroll {
      onScroll(event)
      return
    }
    super.sendEvent(event)
  }
}

/// A hosting view whose first click acts (Playback's other screens are never key).
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSScreen {
  /// The UUID of the display this screen is, as recordings store it.
  @MainActor var displayUUID: String? {
    guard let n = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
    return DisplayInfo(CGDirectDisplayID(n.uint32Value))?.uuid
  }
}
