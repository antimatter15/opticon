import AppKit
import SwiftUI

/// Playback across several screens. When more than one of the screens connected now shows a display that was
/// recorded in the last day, Playback opens on each of them: every screen shows its own display as it was at the
/// moment Playback is at (that display's latest frame at or before it), and the current frame (with search
/// highlights, the mouse's trail and the selection) is on the screen of the display it was recorded on. A frame of
/// a display that isn't connected now is shown on the screen Playback opened on, with the timeline, as always.

/// A screen's picture while the current frame is on another: its display's latest frame at or before the moment.
struct StandIn {
  let index: Int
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
    let since = now.addingTimeInterval(-86_400)
    let recent = Set(segments.indices.compactMap { i in segments[i].end >= since ? segmentDisplay[i] : nil })
    let shown = connected.filter(recent.contains)
    otherScreens = shown.count >= 2 ? shown.filter { $0 != main } : []
    indexDisplayFrames()
    refreshStandIns()
  }

  /// Lists each shown display's frames (again after the recordings are listed again).
  func indexDisplayFrames() {
    var wanted = Set(otherScreens)
    if let main = mainScreenDisplay { wanted.insert(main) }
    var lists: [String: [Int]] = [:]
    guard !otherScreens.isEmpty else { displayFrames = [:]; return }
    for i in frames.indices {
      if let d = display(of: i), wanted.contains(d) { lists[d, default: []].append(i) }
    }
    displayFrames = lists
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
  /// latest frame at or before it (decoded a moment later, the newest asked for winning, while scrubbing).
  func refreshStandIns() {
    guard !otherScreens.isEmpty, frames.indices.contains(position) else { return }
    let currentDisplay = display(of: position)
    var wanted = otherScreens.filter { $0 != currentDisplay }
    // (The main screen needs one only while the current frame is on another screen.)
    if let main = mainScreenDisplay, let d = currentDisplay, otherScreens.contains(d) { wanted.append(main) }
    for uuid in wanted {
      guard let index = latestFrame(of: uuid, atOrBefore: position) else {
        standInTasks[uuid]?.cancel()
        standIns[uuid] = nil
        continue
      }
      if standIns[uuid]?.index == index { continue }
      standInTasks[uuid]?.cancel()
      let ref = frames[index]
      guard segments.indices.contains(ref.segment) else { continue }
      let segment = segments[ref.segment]
      standInTasks[uuid] = Task { [weak self] in
        // (While scrubbing, only where it stops.)
        try? await Task.sleep(nanoseconds: 40_000_000)
        guard let self, !Task.isCancelled else { return }
        var image = await self.standInDecoder.image(segment: segment, index: ref.index)
        if image == nil, !Task.isCancelled {
          self.standInDecoder.forget(segment.url)
          image = await self.standInDecoder.image(segment: segment, index: ref.index, exact: false)
        }
        guard !Task.isCancelled, let image else { return }
        self.standIns[uuid] = StandIn(index: index, time: ref.time, image: image)
      }
    }
  }

  /// Playback closed: what the other screens held goes.
  func clearScreens() {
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
          label(time: model.imageShownPosition.map { model.frames[$0].time }, current: true)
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
