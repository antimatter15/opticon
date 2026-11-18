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
    } header: {
      Text("Import")
    } footer: {
      Text("Brings in recordings another app made on this Mac. Only what's from times Opticon has no recordings of its own is imported, so nothing is there twice.")
        .font(.caption).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .onAppear { center.look() }
  }

  /// Imports, after seeing to it that what's imported is kept: recordings older than "Keep
  /// recordings for" are deleted, and another app's are mostly older than that.
  private func start(_ source: ImportCenter.Source) {
    let days = settings.retentionDays
    if days > 0, let oldest = source.oldest, oldest < Date().addingTimeInterval(-Double(days) * 86_400) {
      let alert = NSAlert()
      alert.messageText = "Keep recordings forever?"
      alert.informativeText = "Opticon is set to keep recordings for \(Settings.label(forRetention: days)), and most of \(source.name)'s are older than that: "
        + "they'd be deleted again after being imported. To import them, “Keep recordings for” will be set to Forever."
      alert.addButton(withTitle: "Keep Forever and Import")
      alert.addButton(withTitle: "Cancel")
      NSApp.activate(ignoringOtherApps: true)
      guard alert.runModal() == .alertFirstButtonReturn else { return }
      settings.retentionDays = 0
    }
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
