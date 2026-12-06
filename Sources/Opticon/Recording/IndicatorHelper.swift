import Foundation

/// Keeps macOS's screen-capture indicator (the dot by the clock) lit between frames, so it doesn't go out and come back
/// with each one, sliding the clock over every time: the `OpticonIndicatorHelper` process takes a capture of nothing
/// every fraction of a second while told to (see its main.swift, and why it's a process of its own). Told after each
/// frame to keep on a little past the next one; told to stop while no frames are taken. Not in Low Power Mode.
@MainActor
final class IndicatorHelper {
  private var process: Process?
  private var input: FileHandle?
  /// When it was last started: one that keeps quitting isn't started again more than once a minute.
  private var startedAt = Date.distantPast

  /// Next to Opticon's own executable (in the app; not in tests).
  static var helperURL: URL? {
    guard let url = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("OpticonIndicatorHelper"),
      FileManager.default.isExecutableFile(atPath: url.path)
    else { return nil }
    return url
  }

  /// After a frame: keep the indicator lit until a little past the next, `interval` from now.
  func keep(interval: TimeInterval) {
    guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { return stop() }
    send(String(format: "keep %.2f", interval + 0.5))
  }

  /// No frames for now (paused, something left out on screen): the indicator goes out.
  func stop() {
    guard process?.isRunning == true else { return }
    send("stop")
  }

  private func send(_ line: String) {
    if process?.isRunning != true {
      guard Date().timeIntervalSince(startedAt) > 60 || process == nil, start() else { return }
    }
    do {
      try input?.write(contentsOf: Data((line + "\n").utf8))
    } catch {
      // (Gone: started again next time.)
      process = nil
    }
  }

  private func start() -> Bool {
    guard let url = Self.helperURL else { return false }
    let p = Process(), pipe = Pipe()
    p.executableURL = url
    p.standardInput = pipe  // closing it (or Opticon going away) makes the helper quit
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    startedAt = Date()
    do {
      try p.run()
    } catch {
      NSLog("Opticon: the indicator helper didn't start: \(error.localizedDescription)")
      process = p
      return false
    }
    process = p
    input = pipe.fileHandleForWriting
    return true
  }
}
