import SwiftUI

/// Settings › Storage › Import: the other apps whose recordings are on this Mac (Rewind, Coast,
/// Dayflow, Screenpipe), what
/// each has, and a button that brings in what Opticon has nothing of, with how far it's got.
struct ImportSection: View {
  @ObservedObject var center: ImportCenter
  @ObservedObject var settings: Settings

  var body: some View {
    Section {
      if center.sources.isEmpty {
        Text(center.looking ? "Looking for recordings from other apps…" : "No recordings from other apps were found on this Mac.")
          .foregroundStyle(.secondary)
      }
      ForEach(center.sources) { source in
        ImportSourceRow(source: source, activity: center.activity(of: source), othersBusy: center.activity.isBusy && center.current != source.id,
                        start: { start(source) }, stop: { center.stop() })
      }
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("Another Opticon library").foregroundStyle(.secondary)
          Spacer()
          if importingOpticon && center.activity.isBusy {
            Button("Stop") { center.stop() }
              .disabled(center.activity == .stopping)
          } else {
            Button("Choose…") { chooseOpticonLibrary() }
              .disabled(center.activity.isBusy)
          }
        }
        // Its import as it goes, and what came of it.
        if importingOpticon, let status = opticonStatus {
          Text(status).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
    } header: {
      Text("Import")
    } footer: {
      Text("Brings in recordings another app made on this Mac. Only what's from times Opticon has no recordings of its own is imported, so nothing is there twice.")
        .font(.caption).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .onAppear { center.look() }
  }

  /// Picks the folder of another Opticon library (an old storage folder, or one from another Mac) to import from.
  private func chooseOpticonLibrary() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.message = "Choose the folder of another Opticon library (the one with opticon.sqlite in it)."
    panel.prompt = "Choose"
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard FileManager.default.fileExists(atPath: url.appendingPathComponent("opticon.sqlite").path) else {
      let alert = NSAlert()
      alert.messageText = "That isn't an Opticon library"
      alert.informativeText = "Choose the folder with opticon.sqlite in it, where its recordings' day folders are."
      alert.runModal()
      return
    }
    // When its recordings are from (a moment: its index is read), for keeping them; then it's imported.
    Task {
      let oldest = await Task.detached(priority: .userInitiated) { ImportApp.opticon.find(in: url)?.oldest }.value
      guard keepsRecordings(from: oldest, name: "the library's") else { return }
      center.importOpticon(from: url)
    }
  }

  private var importingOpticon: Bool { center.current == ImportCenter.opticonID }

  /// The Opticon library's import in words: how far it's got, or what came of it.
  private var opticonStatus: String? {
    switch center.activity {
    case .idle: return nil
    case .reading: return "Reading its index…"
    case .importing(let videos, let total, let day, let frames):
      return "Importing \(day): \(videos.formatted()) of \(total.formatted()) videos, \(frames.formatted()) frames so far"
    case .stopping: return "Stopping after this video…"
    case .finished(let s), .failed(let s): return s
    }
  }

  /// Recordings from `oldest` on would be deleted again by "Keep recordings for": asks to keep them forever (false:
  /// not to import after all).
  private func keepsRecordings(from oldest: Date?, name: String) -> Bool {
    let days = settings.retentionDays
    guard days > 0, let oldest, oldest < Date().addingTimeInterval(-Double(days) * 86_400) else { return true }
    let alert = NSAlert()
    alert.messageText = "Keep recordings forever?"
    alert.informativeText = "Opticon is set to keep recordings for \(Settings.label(forRetention: days)), and most of \(name) are older than that: "
      + "they'd be deleted again after being imported. To import them, “Keep recordings for” will be set to Forever."
    alert.addButton(withTitle: "Keep Forever and Import")
    alert.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    guard alert.runModal() == .alertFirstButtonReturn else { return false }
    settings.retentionDays = 0
    return true
  }

  /// Imports, after seeing to it that what's imported is kept: recordings older than "Keep
  /// recordings for" are deleted, and another app's are mostly older than that.
  private func start(_ source: ImportCenter.Source) {
    guard keepsRecordings(from: source.oldest, name: "\(source.name)'s") else { return }
    center.start(source)
  }
}

/// One app's recordings: what there is, what would be imported, and the import as it goes.
struct ImportSourceRow: View {
  let source: ImportCenter.Source
  let activity: ImportCenter.Activity
  /// Another source is being imported (one at a time).
  var othersBusy = false
  var start: () -> Void = {}
  var stop: () -> Void = {}

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 10) {
        icon.frame(width: 28, height: 28)
        VStack(alignment: .leading, spacing: 3) {
          Text(source.name)
          Text(what).font(.caption).foregroundStyle(.secondary)
          Text(source.app.what)
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 8)
        if activity.isBusy {
          Button("Stop", action: stop).disabled(activity == .stopping)
        } else {
          Button("Import", action: start).disabled(othersBusy)
        }
      }
      status.padding(.leading, 38)
    }
    .padding(.vertical, 2)
  }

  @ViewBuilder private var icon: some View {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleID) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
    } else {
      Image(systemName: "clock.arrow.circlepath").font(.system(size: 20)).foregroundStyle(.secondary)
    }
  }

  /// "17,074 videos · 148 GB · Dec 8, 2023 – Apr 6, 2025"
  private var what: String {
    var parts = ["\(source.videos.formatted()) \(source.videos == 1 ? "video" : "videos")", formatBytes(source.bytes)]
    if let oldest = source.oldest, let newest = source.newest {
      let f = DateFormatter()
      f.dateStyle = .medium
      let from = f.string(from: oldest), to = f.string(from: newest)
      parts.append(from == to ? from : "\(from) – \(to)")
    }
    return parts.joined(separator: " · ")
  }

  @ViewBuilder private var status: some View {
    switch activity {
    case .idle:
      if let new = source.newVideos {
        if new == 0 {
          note("Opticon already has recordings of all of it.")
        } else if new * 1000 <= source.videos {
          // (A guess from the files' dates: a handful in thousands is as likely none.)
          note("Opticon already has recordings of nearly all of it.")
        } else {
          let room = source.sharesDisk ? "They aren't copied: they share \(source.name)'s space on disk."
            : "Copying them takes \(formatBytes(source.newBytes ?? 0))."
          note("About \(new.formatted()) \(new == 1 ? "video is" : "videos are") from times Opticon has no recordings of. \(room)")
        }
      } else {
        note("Importing finds which of them are from times Opticon has no recordings of.")
      }
    case .reading(let fraction):
      ProgressView(value: fraction)
      note("Reading \(source.name)'s database…")
    case .importing(let videos, let total, let day, let frames):
      ProgressView(value: total > 0 ? Double(videos) / Double(total) : 0)
      note("\(Self.shown(day)) · \(videos.formatted()) of \(total.formatted()) videos · \(frames.formatted()) \(frames == 1 ? "frame" : "frames") imported")
    case .stopping:
      ProgressView().controlSize(.small)
      note("Stopping after this video…")
    case .finished(let text):
      note(text)
    case .failed(let text):
      Text(text).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func note(_ text: String) -> some View {
    Text(text).font(.caption).foregroundStyle(.secondary).monospacedDigit()
      .fixedSize(horizontal: false, vertical: true)
  }

  /// A day as recordings' folders are named ("2024-03-05"), as it's read: "Mar 5, 2024".
  private static func shown(_ day: String) -> String {
    guard let date = SegmentFormat.dayFormatter.date(from: day) else { return day }
    let f = DateFormatter()
    f.dateStyle = .medium
    return f.string(from: date)
  }
}
