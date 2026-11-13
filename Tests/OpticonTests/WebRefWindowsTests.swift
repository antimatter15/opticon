import XCTest
import SwiftUI
@testable import Opticon

/// Pictures of the views in CosmicWindows.swift that aren't artifacts (the BIOS screen, the early dialogs),
/// for checking web/prologue/js/windows.js against: build/web-ref/views/*.png.
///
///     OPTICON_WEB_EXPORT=1 swift test --filter WebRefWindowsTests
final class WebRefWindowsTests: XCTestCase {
  private static let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/web-ref/views").standardizedFileURL

  @MainActor
  private func shoot<V: View>(_ view: V, size: CGSize, to name: String) throws {
    let url = Self.build.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
    let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: .darkAqua)
    win.contentView = host
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
  }

  @MainActor
  func testRenderWindowViews() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_WEB_EXPORT"] == "1" else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    _ = NSApplication.shared
    let size = CGSize(width: 1440, height: 900)
    for u in [0.02, 0.06, 0.12, 0.3, 0.5, 0.66] {
      try shoot(BIOSBoot(u: u, size: size).background(Color.black), size: size, to: String(format: "bios@%.2f.png", u))
    }
    let small = CGSize(width: 1000, height: 640)
    try shoot(BIOSBoot(u: 0.5, size: small).background(Color.black), size: small, to: "bios-small@0.50.png")
    // (Other sizes of screen: the text's size goes with the width.)
    for (w, h) in [(900, 600), (1100, 700), (1200, 760), (1280, 800), (1360, 850), (1512, 982), (1680, 1050), (1800, 1100), (1920, 1080), (2240, 1260)] {
      let s = CGSize(width: w, height: h)
      try shoot(BIOSBoot(u: 0.5, size: s).background(Color.black), size: s, to: "bios-\(w)x\(h)@0.50.png")
    }
    // (Every width, to find where the text's line height and baseline step: OPTICON_BIOS_SWEEP=1.)
    if ProcessInfo.processInfo.environment["OPTICON_BIOS_SWEEP"] == "1" {
      for w in stride(from: 980, through: 2110, by: 10) {
        let s = CGSize(width: w, height: 400)
        try shoot(BIOSBoot(u: 0.5, size: s).background(Color.black), size: s, to: "bios-sweep/\(w).png")
      }
    }
    // The dialogs in the table, and some made up to show every part of the view.
    for (i, events) in EarlyDialog.table {
      for (k, d) in events {
        for t in [0.2, 0.6] { try shoot(EarlyDialogView(dialog: d, t: t).frame(width: d.size.width, height: d.size.height), size: d.size, to: String(format: "dialog-%d-%d@%.2f.png", i, k, t)) }
      }
    }
    let note = EarlyDialog(note: "Weather", symbol: "sun.max.fill", tint: .orange, text: "The sky is clearing. Photons can travel freely for the first time, and will for a very long while.")
    try shoot(EarlyDialogView(dialog: note, t: 1).frame(width: note.size.width, height: note.size.height), size: note.size, to: "dialog-note.png")
    let short = EarlyDialog(note: "Weather", symbol: "sun.max.fill", tint: .orange, text: "Rain.")
    try shoot(EarlyDialogView(dialog: short, t: 1).frame(width: short.size.width, height: short.size.height), size: short.size, to: "dialog-short.png")
    let photo = EarlyDialog(app: "Screenshot", symbol: "camera.fill", title: "The oldest light there is.", message: "A picture of the walls of a cave, standing in for anything at all with a picture in it.",
                            buttons: ["Cancel", "Save"], progress: .filling, photo: "chauvet", at: 0.12,
                            details: [("Taken", "36,000 years ago"), ("Medium", "Charcoal on limestone, and a very long sentence that has to wrap on to a second line of the dialog")])
    for t in [0.25, 0.6] { try shoot(EarlyDialogView(dialog: photo, t: t).frame(width: photo.size.width, height: photo.size.height), size: photo.size, to: String(format: "dialog-photo@%.2f.png", t)) }
    let level = EarlyDialog(app: "Installer", symbol: "shippingbox.fill", tint: .green, title: "Installing the first elements…",
                            message: "Hydrogen and helium, with a trace of lithium. Everything heavier will need a star, which is a long way off and is not included in this installation.",
                            buttons: ["Stop", "Continue"], progress: .level(0.75))
    try shoot(EarlyDialogView(dialog: level, t: 0.3).frame(width: level.size.width, height: level.size.height), size: level.size, to: "dialog-level.png")
  }
}
