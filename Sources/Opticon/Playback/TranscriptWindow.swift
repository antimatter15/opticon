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

  /// `openMoment`: opens Playback at a moment (a thumbnail in the summary was clicked).
  func show(around time: TimeInterval, database: TextDatabase?, openMoment: @escaping (TimeInterval, CGRect?) -> Void) {
    window?.close()
    // A model of its own (Playback's goes away when Playback closes), with only the captions loaded.
    let model = PlaybackModel()
    model.database = database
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

  func windowWillClose(_ notification: Notification) {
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
