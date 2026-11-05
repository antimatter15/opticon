import AVKit
import SwiftUI

/// Browse recorded segments by day and play them back.
@MainActor
final class LibraryModel: ObservableObject {
  @Published var days: [(day: Date, segments: [Segment])] = []
  @Published var selection: Segment?
  @Published var loading = false
  let player = AVPlayer()

  private let recorder: ScreenRecorder
  /// Lets the app drop index rows for a deleted segment.
  var onDeleted: ((URL) -> Void)?

  init(recorder: ScreenRecorder) {
    self.recorder = recorder
  }

  func reload() {
    loading = true
    let folder = Settings.shared.storageFolder
    let active = recorder.activeSegmentURL
    Task {
      let segs = await Task.detached { RecordingsLibrary.loadSegments(in: folder, excluding: active) }.value
      let grouped = Dictionary(grouping: segs, by: \.day)
        .map { (day: $0.key, segments: $0.value.sorted { $0.start > $1.start }) }
        .sorted { $0.day > $1.day }
      days = grouped
      loading = false
      if selection == nil || !segs.contains(where: { $0.url == selection?.url }) {
        select(grouped.first?.segments.first)
      }
    }
  }

  /// Closes the in-progress segment so it shows up in the list.
  func includeCurrent() {
    Task {
      await recorder.finishSegment()
      reload()
    }
  }

  func select(_ seg: Segment?) {
    selection = seg
    if let seg {
      player.replaceCurrentItem(with: AVPlayerItem(url: seg.url))
      player.play()
    } else {
      player.replaceCurrentItem(with: nil)
    }
  }

  func delete(_ seg: Segment) {
    if selection?.url == seg.url { select(nil) }
    try? FileManager.default.trashItem(at: seg.url, resultingItemURL: nil)
    try? FileManager.default.removeItem(at: seg.framesURL)
    onDeleted?(seg.url)
    reload()
  }
}

struct LibraryView: View {
  @ObservedObject var model: LibraryModel
  let openPlayback: () -> Void

  private static let dayFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateStyle = .full
    f.doesRelativeDateFormatting = true
    return f
  }()
  private static let timeFormat: DateFormatter = {
    let f = DateFormatter()
    f.timeStyle = .short
    return f
  }()

  var body: some View {
    NavigationSplitView {
      List(selection: Binding(get: { model.selection }, set: { model.select($0) })) {
        ForEach(model.days, id: \.day) { group in
          Section(Self.dayFormat.string(from: group.day)) {
            ForEach(group.segments) { seg in
              SegmentRow(segment: seg, timeFormat: Self.timeFormat)
                .tag(seg)
                .contextMenu {
                  Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([seg.url]) }
                  Button("Open in QuickTime") { NSWorkspace.shared.open(seg.url) }
                  Divider()
                  Button("Move to Trash", role: .destructive) { model.delete(seg) }
                }
            }
          }
        }
      }
      .overlay {
        if model.days.isEmpty && !model.loading {
          ContentUnavailableView("No recordings yet", systemImage: "film.stack",
                                 description: Text("Finished segments appear here. Use “Include current” to see the last few minutes."))
        }
      }
      .navigationSplitViewColumnWidth(min: 240, ideal: 280)
    } detail: {
      VStack(spacing: 0) {
        PlayerView(player: model.player)
        if let seg = model.selection {
          HStack {
            Text("\(Self.timeFormat.string(from: seg.start)) – \(Self.timeFormat.string(from: seg.end))")
              .font(.headline)
            Text("· \(seg.frameTimes.count) frames · \(formatBytes(seg.byteSize))")
              .foregroundStyle(.secondary)
            Spacer()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([seg.url]) }
          }
          .padding(12)
        }
      }
    }
    .toolbar {
      ToolbarItemGroup {
        Button { model.includeCurrent() } label: { Label("Include current", systemImage: "arrow.clockwise") }
          .help("Finish the segment being recorded and refresh")
        Button(action: openPlayback) { Label("Playback", systemImage: "clock.arrow.circlepath") }
          .help("Full-screen playback (⌘⇧ + scroll)")
        Button { NSWorkspace.shared.open(Settings.shared.storageFolder) } label: { Label("Open Folder", systemImage: "folder") }
      }
    }
    .frame(minWidth: 860, minHeight: 520)
    .onAppear { model.reload() }
    .onDisappear { model.player.pause() }
  }
}

private struct SegmentRow: View {
  let segment: Segment
  let timeFormat: DateFormatter
  @State private var thumb: NSImage?

  var body: some View {
    HStack(spacing: 10) {
      ZStack {
        RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08))
        if let thumb { Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill) }
      }
      .frame(width: 80, height: 50)
      .clipShape(RoundedRectangle(cornerRadius: 4))
      VStack(alignment: .leading, spacing: 2) {
        Text("\(timeFormat.string(from: segment.start)) – \(timeFormat.string(from: segment.end))")
          .font(.system(size: 13, weight: .medium))
        Text(durationText).font(.caption).foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 2)
    .task(id: segment.url) { thumb = await FrameDecoder.thumbnail(for: segment.url, maxWidth: 160) }
  }

  private var durationText: String {
    let mins = Int(segment.end.timeIntervalSince(segment.start) / 60)
    return mins < 1 ? "< 1 min" : "\(mins) min"
  }
}

private struct PlayerView: NSViewRepresentable {
  let player: AVPlayer
  func makeNSView(context: Context) -> AVPlayerView {
    let v = AVPlayerView()
    v.player = player
    v.controlsStyle = .floating
    v.showsFrameSteppingButtons = true
    return v
  }
  func updateNSView(_ v: AVPlayerView, context: Context) {}
}
