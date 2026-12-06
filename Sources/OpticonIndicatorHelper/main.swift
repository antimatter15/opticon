import Foundation
@preconcurrency import ScreenCaptureKit

// Keeps macOS's screen-capture indicator (the dot by the clock) lit between Opticon's frames. Each screenshot lights it,
// and macOS takes it down again about 0.3 s after one ends; with frames 2 s apart it went out and came back with each,
// sliding the clock over every time. A capture of nothing this often keeps it up. (A stream open the whole time would
// too, but brings up macOS's screen-recording item in the menu bar.)
//
// In its own process because the same capture in Opticon cost about 15 times as much: each one sets up a stream, and
// with it an audio clock, which is slow in an app that's capturing sound. This one never touches audio.
//
// Opticon starts it (so it has Opticon's Screen Recording permission) and writes a line to its stdin after each frame:
//   keep SECONDS   capture until that long from now (a little past the next frame, which says it again)
//   stop           stop now (recording paused, something left out on screen)
// It exits when stdin closes, i.e. when Opticon stops it or is gone.

/// After a capture ends, how long until the next: under the 0.3 s macOS waits before taking the dot down.
let gap: TimeInterval = 0.2

final class Keeper: @unchecked Sendable {
  private let lock = NSLock()
  private var until = Date.distantPast
  private var wake: CheckedContinuation<Void, Never>?

  func keep(_ seconds: TimeInterval) {
    lock.lock()
    until = Date().addingTimeInterval(seconds)
    let w = wake
    wake = nil
    lock.unlock()
    w?.resume()
  }

  func stop() {
    lock.lock()
    until = .distantPast
    lock.unlock()
  }

  var active: Bool {
    lock.lock()
    defer { lock.unlock() }
    return Date() < until
  }

  /// Until `keep` is said.
  func waitForKeep() async {
    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
      lock.lock()
      if Date() < until {
        lock.unlock()
        c.resume()
      } else {
        wake = c
        lock.unlock()
      }
    }
  }
}

let keeper = Keeper()

// Commands from Opticon.
Thread.detachNewThread {
  while let line = readLine() {
    let parts = line.split(separator: " ")
    switch parts.first {
    case "keep": keeper.keep(parts.count > 1 ? Double(parts[1]) ?? 3 : 3)
    case "stop": keeper.stop()
    default: break
    }
  }
  exit(0)
}

Task {
  let config = SCStreamConfiguration()
  config.width = 2
  config.height = 2
  config.showsCursor = false
  var filter: SCContentFilter?
  var filterAt = Date.distantPast
  while true {
    if !keeper.active { await keeper.waitForKeep() }
    // A display: any will do (the indicator isn't per display). Looked up again now and then, displays come and go.
    if filter == nil || Date().timeIntervalSince(filterAt) > 60 {
      if let display = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true).displays.first {
        filter = SCContentFilter(display: display, including: [SCWindow]())
        filterAt = Date()
      }
    }
    guard let filter else {
      try? await Task.sleep(for: .seconds(5))
      continue
    }
    // (macOS turns down a capture of nothing, but it counts for the indicator.)
    _ = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    try? await Task.sleep(for: .seconds(gap))
  }
}

RunLoop.main.run()
