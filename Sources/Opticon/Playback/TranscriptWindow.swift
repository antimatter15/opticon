import AppKit
import Combine
import SwiftUI

/// A transcript in a window of its own, popped out of Playback: the same card, outside the full-screen
/// view, so it can stay open beside other work. It keeps reading in lines as they're said and transcribed
/// (and names and refinements as they're stored). One at a time: popping out another replaces it.
@MainActor
final class TranscriptWindowController: NSObject, NSWindowDelegate {
  static let shared = TranscriptWindowController()

  private var window: NSWindow?
  private var model: PlaybackModel?
  private var closing: AnyCancellable?
  /// The screen at the picked line, in a panel beside the window, level with the line.
  private var preview: NSPanel?
  private var previewing: AnyCancellable?

  /// `openMoment`: opens Playback at a moment (a thumbnail in the summary was clicked).
  /// `live`: Open Live Transcript: it keeps taking what's said (`PlaybackModel.followsLive`).
  func show(around time: TimeInterval, database: TextDatabase?, live: Bool = false, openMoment: @escaping (TimeInterval, CGRect?) -> Void) {
    window?.close()
    // A model of its own (Playback's goes away when Playback closes), with only the captions loaded.
    let model = PlaybackModel()
    model.database = database
    model.followsLive = live
    model.openMoment = openMoment
    model.loadStandaloneTranscript(around: time)
    self.model = model

    let host = NSHostingController(rootView: StandaloneTranscript(model: model))
    let window = NSWindow(contentViewController: host)
    window.title = "Transcript"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.contentMinSize = CGSize(width: 480, height: 280)
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = NSColor(white: 0.12, alpha: 1)
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.setContentSize(StandaloneTranscript.size)
    window.center()
    self.window = window
    // The card's own close button (and Esc) clear the transcript: that closes the window.
    closing = model.$transcriptTime.dropFirst().sink { [weak self] time in
      if time == nil { DispatchQueue.main.async { self?.window?.close() } }
    }
    previewing = model.$linePreview.removeDuplicates().sink { [weak self] line in
      DispatchQueue.main.async { self?.showPreview(line) }
    }
    // To the front, over whatever app is active (Opticon usually isn't: Playback doesn't activate it).
    // A menu bar app's windows can't take the keyboard: while this one is open Opticon is an ordinary
    // app (in the Dock and the app switcher), like while Settings is.
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
    // (Activation can land a moment later; make sure the window is key once it has.)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak window] in
      guard let window, window.isVisible else { return }
      NSApp.activate(ignoringOtherApps: true)
      window.makeKeyAndOrderFront(nil)
    }
  }

  func close() { window?.close() }

  var isOpen: Bool { window?.isVisible == true }

  /// The preview beside the window, level with the picked line (to the right, or the left if there's no room);
  /// gone with no line picked, several, or the line scrolled out of sight.
  private func showPreview(_ line: PlaybackModel.LinePreview?) {
    guard let line, let window, let model, let content = window.contentView,
          line.y > 0, line.y < content.bounds.height else {
      preview?.orderOut(nil)
      return
    }
    let panel = preview ?? {
      let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
      p.isOpaque = false
      p.backgroundColor = .clear
      p.hasShadow = true
      p.hidesOnDeactivate = false
      preview = p
      return p
    }()
    // (One view, given the new moment: shown at once, its picture filled in when it's read.)
    if let host = panel.contentView as? NSHostingView<LinePreviewView> {
      // (Not for the same line growing as it's said: the preview stays as it was while it's looked at.)
      if host.rootView.time != line.time || host.rootView.apps != line.apps || host.rootView.microphone != line.microphone {
        host.rootView = LinePreviewView(model: model, time: line.time, end: line.end, source: line.source, apps: line.apps,
                                        microphone: line.microphone)
      }
    } else {
      panel.contentView = NSHostingView(rootView: LinePreviewView(model: model, time: line.time, end: line.end,
                                                                  source: line.source, apps: line.apps, microphone: line.microphone))
    }
    let size = LinePreviewView.size
    // The line's middle, on the screen. SwiftUI's y is from the top of the window's content; the content view
    // (an NSHostingView) is flipped, counting from the top too, so it's used as it is.
    let local = NSPoint(x: 0, y: content.isFlipped ? line.y : content.bounds.height - line.y)
    let mid = window.convertPoint(toScreen: content.convert(local, to: nil)).y
    let visible = window.screen?.visibleFrame ?? .infinite
    var x = window.frame.maxX + 10
    if x + size.width > visible.maxX { x = window.frame.minX - 10 - size.width }
    let y = min(max(mid - size.height / 2, visible.minY + 8), visible.maxY - size.height - 8)
    panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
    panel.orderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    previewing = nil
    if let preview { window?.removeChildWindow(preview); preview.orderOut(nil) }
    preview = nil
    closing = nil
    model = nil
    window = nil
    // Back to a menu bar app, unless another window (Settings, Bookmarks) is still open.
    (NSApp.delegate as? AppDelegate)?.windowsChanged()
  }
}

private struct StandaloneTranscript: View {
  @ObservedObject var model: PlaybackModel
  static let size = CGSize(width: 640, height: 520)

  var body: some View {
    Group {
      if let time = model.transcriptTime {
        TranscriptCard(model: model, lines: model.transcriptLines, focus: time)
      } else {
        ProgressView().controlSize(.small)
      }
    }
    .frame(minWidth: 480, maxWidth: .infinity, minHeight: 280, maxHeight: .infinity, alignment: .top)
    .onReceive(NotificationCenter.default.publisher(for: .opticonCaptionsAdded)) { _ in model.captionsAdded() }
    .onReceive(TranscriptRefinements.shared.$revision.dropFirst()) { _ in model.reloadCaptions() }
    .onExitCommand { model.transcriptTime = nil }
    .environment(\.colorScheme, .dark)
  }
}

/// Beside the transcript's own window: the screen at the picked line's moment. Clicking it opens Playback there.
struct LinePreviewView: View {
  @ObservedObject var model: PlaybackModel
  let time: TimeInterval
  /// The line's end, as it was when the preview opened (a line being said goes on growing; this doesn't follow it).
  let end: TimeInterval
  /// Where the line came from (shown over the picture): the microphone or what the Mac played, and the apps.
  var source: Caption.Source = .system
  var apps: [String]? = nil
  /// The microphone's name, for a line from it (shown at the right of the footer).
  var microphone: String? = nil
  static let size = CGSize(width: 340, height: 236)
  /// The screen shown: halfway through the line.
  private var shown: TimeInterval { PlaybackModel.previewTime(Caption(start: time, end: end, text: "")) }
  @State private var image: CGImage?
  /// The full frame's size and the mouse's trail before it (drawn over the picture, in the frame's pixels).
  @State private var frameSize: CGSize = .zero
  @State private var trail: [InputRecorder.StoredEvent] = []
  @State private var solidFrom: Int?
  /// When the frame shown was captured: earlier than the line for the newest moments, not written out yet.
  @State private var frameTime: TimeInterval?
  /// The moment `image` is of: while another one's is read, the last one stays, dimmed, rather than a blank.
  @State private var imageTime: TimeInterval?
  @State private var looked = false

  /// When the line was said, and where from (its apps); with `device`, the microphone it was recorded from.
  private func footer(device: Bool) -> some View {
    HStack(spacing: 6) {
      Text(Date(timeIntervalSince1970: time), format: .dateTime.hour().minute().second())
        .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
      if imageTime == time, let frameTime, shown - frameTime > 8 {
        Text("· screen \(Int((shown - frameTime).rounded())) s before")
          .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
      }
      if let apps, !apps.isEmpty { LineAppsBadge(source: source, apps: apps) }
      Spacer(minLength: 0)
      if device, source == .microphone, let microphone {
        Text(microphone).font(.system(size: 11)).foregroundStyle(.secondary).truncationMode(.middle)
      }
    }
    .lineLimit(1)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ZStack {
        RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))
        if let image {
          Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            .overlay {
              GeometryReader { geo in
                MouseTrail(events: trail, imageSize: frameSize, frame: CGRect(origin: .zero, size: geo.size), solidFrom: solidFrom)
              }
              .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .opacity(imageTime == time ? 1 : 0.4)
          if imageTime != time { ProgressView().controlSize(.small) }
        } else if looked {
          Text("Nothing recorded then").font(.system(size: 12)).foregroundStyle(.secondary)
        } else {
          ProgressView().controlSize(.small)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      // (Below the picture, not over it; the microphone's name goes when there isn't room for it.)
      ViewThatFits(in: .horizontal) {
        footer(device: true)
        footer(device: false)
      }
    }
    .padding(8)
    .frame(width: Self.size.width, height: Self.size.height)
    .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.14)))
    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.12)))
    .environment(\.colorScheme, .dark)
    .contentShape(Rectangle())
    .onTapGesture { model.show(moment: shown, region: nil) }
    .task(id: time) {
      looked = false
      // A line just said is often picked before the video of its moment is written out (up to half a minute or
      // so): the newest frame that can be read shows meanwhile, and it's read again until the right one can be.
      let giveUp = Date().addingTimeInterval(90)
      while true {
        let found = await model.preview(at: shown, span: time...max(time, end))
        // (A newer line picked meanwhile: its own reading shows instead.)
        guard !Task.isCancelled else { return }
        if let found {
          (image, frameSize, trail, frameTime, solidFrom) = (found.image, found.frameSize, found.trail, found.frameTime, found.solidFrom)
          imageTime = time
        } else if imageTime != time {
          image = nil
          trail = []
        }
        looked = true
        guard found?.early == true, Date() < giveUp else { return }
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }
      }
    }
  }
}


/// The apps a line of speech came from, by icon and name, with a microphone for the microphone's lines.
struct LineAppsBadge: View {
  let source: Caption.Source
  let apps: [String]

  var body: some View {
    HStack(spacing: 4) {
      if source == .microphone { Image(systemName: "mic.fill").font(.system(size: 9)) }
      ForEach(apps.prefix(3), id: \.self) { id in
        HStack(spacing: 3) {
          if let icon = Self.icon(id) { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }
          Text(Self.name(id)).lineLimit(1)
        }
      }
      if apps.count > 3 { Text("+\(apps.count - 3)") }
    }
    .font(.system(size: 11))
    .foregroundStyle(.primary)
    .padding(.horizontal, 6).padding(.vertical, 2)
    .background(Capsule().fill(Color.white.opacity(0.1)))
  }

  /// The app's name (as the Finder shows it), or its bundle ID for a process that isn't an app.
  static func name(_ bundleID: String) -> String {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
    return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
  }

  static func icon(_ bundleID: String) -> NSImage? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
  }
}
