import AppKit
import SwiftUI

/// Bookmarked regions, newest first.
@MainActor
final class BookmarksModel: ObservableObject {
  /// Every bookmark, newest first.
  @Published private(set) var allBookmarks: [TextDatabase.Bookmark] = []
  /// Words to look for (Playback's search bar in bookmarks mode); empty shows everything.
  @Published var filter = ""

  /// The bookmarks shown: those whose note, text, app, window title or URL contain every word of the filter.
  var bookmarks: [TextDatabase.Bookmark] {
    let terms = TextDatabase.searchTerms(filter)
    guard !terms.isEmpty else { return allBookmarks }
    return allBookmarks.filter { b in
      let haystack = [b.note, b.text, b.app, b.window, b.url].compactMap { $0 }.joined(separator: " ").lowercased()
      return terms.allSatisfy { haystack.contains($0) }
    }
  }
  @Published var selection: Set<Int64> = []
  /// Each bookmark's picture, once made. (Not published: each tile keeps its own, so one arriving
  /// doesn't lay the whole grid out again.) Shared by every list opened, so opening it again shows
  /// what was shown before at once. Bounded by size (a bookmark can be most of a 5K screen, and
  /// there can be thousands); one let go is read again from the disk when its tile next asks.
  private static let images: NSCache<NSNumber, CGImage> = {
    let c = NSCache<NSNumber, CGImage>()
    c.totalCostLimit = 256 << 20
    return c
  }()
  private var images: NSCache<NSNumber, CGImage> { Self.images }
  /// Frames being decoded right now, and tiles waiting their turn: each picture not made before
  /// needs a whole frame decoded.
  private var decoding = 0
  private var waiting: [CheckedContinuation<Void, Never>] = []
  private static let maxDecoding = 3
  /// Where each bookmark's picture is kept once made (`Bookmarks/<id>.png` in the recordings folder, full size, so a
  /// copy is as sharp as the screen was): a bookmark's frame is decoded once, not each time the list opens.
  private var keptFolder: URL { folder.appendingPathComponent("Bookmarks", isDirectory: true) }
  /// Anchor for ⇧-click range selection.
  private var anchor: Int64?

  let db: TextDatabase
  let folder: URL
  var openInPlayback: (TextDatabase.Bookmark) -> Void = { _ in }
  /// Esc with nothing selected (full-screen in Playback: go back to the frame).
  var onEscape: (() -> Void)?
  private let decoder = FrameDecoder()

  init(db: TextDatabase, folder: URL) {
    self.db = db
    self.folder = folder
  }

  var selected: [TextDatabase.Bookmark] { bookmarks.filter { selection.contains($0.id) } }

  /// The words searched for, as matches are marked (in notes, and on the pictures).
  var terms: [String] { TextDatabase.queryTerms(filter) }

  /// Where the words searched for are on a bookmark's picture: its frame's text inside the region, the matches in it,
  /// as fractions of the region (empty when nothing's searched for).
  func matchRects(for b: TextDatabase.Bookmark) async -> [CGRect] {
    let terms = self.terms
    guard !terms.isEmpty else { return [] }
    let db = db, region = b.region
    return await Task.detached(priority: .userInitiated) { () -> [CGRect] in
      let boxes = db.boxes(segmentPath: b.segmentPath, frameIndex: b.frameIndex)
        .filter { region.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
      return PlaybackModel.matchRects(boxes, terms: terms).compactMap { r in
        let inside = r.intersection(region)
        guard !inside.isNull, region.width > 0, region.height > 0 else { return nil }
        return CGRect(x: (inside.minX - region.minX) / region.width, y: (inside.minY - region.minY) / region.height,
                      width: inside.width / region.width, height: inside.height / region.height)
      }
    }.value
  }

  func reload() {
    Task {
      let list = await onBackgroundThread { [db] in db.bookmarks() }
      allBookmarks = list
      selection = selection.filter { id in list.contains { $0.id == id } }
      // The kept pictures of bookmarks deleted since (here or in Playback) go.
      let ids = Set(list.map { "\($0.id).png" }), kept = keptFolder
      let earlier = folder.appendingPathComponent(".bookmark-images", isDirectory: true)  // (where a build of a day kept them)
      Task.detached(priority: .utility) {
        let fm = FileManager.default
        if fm.fileExists(atPath: earlier.path) {
          if fm.fileExists(atPath: kept.path) { try? fm.removeItem(at: earlier) } else { try? fm.moveItem(at: earlier, to: kept) }
        }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: kept.path)) ?? [] where name.hasSuffix(".png") && !ids.contains(name) {
          try? FileManager.default.removeItem(at: kept.appendingPathComponent(name))
        }
      }
    }
  }

  /// The bookmarked region, cropped from its frame: from memory, else as it was kept on the disk,
  /// else made from the frame (and kept).
  func image(for b: TextDatabase.Bookmark) async -> CGImage? {
    if let img = images.object(forKey: NSNumber(value: b.id)) { return img }
    let file = keptFolder.appendingPathComponent("\(b.id).png")
    if let kept = await Task.detached(priority: .userInitiated, operation: { Self.read(file) }).value {
      images.setObject(kept, forKey: NSNumber(value: b.id), cost: kept.bytesPerRow * kept.height)
      return kept
    }
    // A few at a time, in the order asked (the top of the grid first).
    if decoding >= Self.maxDecoding {
      await withCheckedContinuation { waiting.append($0) }
    } else {
      decoding += 1
    }
    defer {
      // Hand the turn to the next one waiting, if any.
      if waiting.isEmpty { decoding -= 1 } else { waiting.removeFirst().resume() }
    }
    if let img = images.object(forKey: NSNumber(value: b.id)) { return img }
    guard !Task.isCancelled,
      let frame = await decoder.image(url: folder.appendingPathComponent(b.segmentPath), index: b.frameIndex)
    else { return nil }
    guard let crop = frame.cropping(toNormalized: b.region) else { return nil }
    // A copy of just the region (a crop shares the whole frame's pixels, and would keep every
    // bookmark's full frame in memory), and kept on the disk: off the main thread, both.
    let folder = keptFolder
    let own = await Task.detached(priority: .userInitiated) { () -> CGImage in
      let own = Self.copy(crop) ?? crop
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      Self.write(own, to: file)
      return own
    }.value
    images.setObject(own, forKey: NSNumber(value: b.id), cost: own.bytesPerRow * own.height)
    return own
  }

  nonisolated private static func read(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    // (Decoded now, here, rather than when it's first drawn on the main thread.)
    return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
  }

  nonisolated private static func write(_ image: CGImage, to url: URL) {
    let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).png")
    guard let dest = CGImageDestinationCreateWithURL(temp as CFURL, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, image, nil)
    if CGImageDestinationFinalize(dest) { _ = try? FileManager.default.replaceItemAt(url, withItemAt: temp) }
    try? FileManager.default.removeItem(at: temp)
  }

  nonisolated private static func copy(_ image: CGImage) -> CGImage? {
    guard image.width > 0, image.height > 0,
      let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                          space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    ctx.interpolationQuality = .none
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return ctx.makeImage()
  }

  // MARK: Selection

  func click(_ b: TextDatabase.Bookmark, modifiers: NSEvent.ModifierFlags) {
    if modifiers.contains(.command) {
      if selection.contains(b.id) { selection.remove(b.id) } else { selection.insert(b.id) }
      anchor = b.id
    } else if modifiers.contains(.shift), let a = anchor,
      let i = bookmarks.firstIndex(where: { $0.id == a }), let j = bookmarks.firstIndex(of: b)
    {
      selection.formUnion(bookmarks[min(i, j)...max(i, j)].map(\.id))
    } else {
      selection = [b.id]
      anchor = b.id
    }
  }

  func selectAll() { selection = Set(bookmarks.map(\.id)) }

  /// Moves a single selection to the previous/next bookmark.
  func move(_ delta: Int) {
    guard !bookmarks.isEmpty else { return }
    let current = bookmarks.lastIndex { selection.contains($0.id) } ?? (delta > 0 ? -1 : bookmarks.count)
    let next = min(max(current + delta, 0), bookmarks.count - 1)
    selection = [bookmarks[next].id]
    anchor = bookmarks[next].id
  }

  // MARK: Actions on the selection

  func deleteSelected() {
    let ids = selection
    guard !ids.isEmpty else { return }
    let db = db
    // Off the main thread: the index may be busy with a long write.
    DispatchQueue.global(qos: .userInitiated).async { for id in ids { db.deleteBookmark(id: id) } }
    allBookmarks.removeAll { ids.contains($0.id) }
    selection = []
  }

  func copyImages() {
    let items = selected
    guard !items.isEmpty else { return }
    Task {
      var images: [NSImage] = []
      for b in items {
        if let cg = await image(for: b) { images.append(NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))) }
      }
      guard !images.isEmpty else { return }
      let pb = NSPasteboard.general
      pb.clearContents()
      pb.writeObjects(images)
    }
  }

  var selectionHasText: Bool { selected.contains { !($0.text ?? "").isEmpty } }

  func copyText() {
    let text = selected.compactMap { $0.text }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    guard !text.isEmpty else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }

  func showSelectedInPlayback() {
    if selected.count == 1, let b = selected.first { openInPlayback(b) }
  }
}

/// A plain grid of bookmarked screenshots with a toolbar along the bottom.
struct BookmarksView: View {
  @ObservedObject var model: BookmarksModel
  /// Shown inside Playback: dark, translucent, no minimum size.
  var fullScreen = false
  @FocusState private var focused: Bool
  @FocusState private var searchFocused: Bool

  static let timeFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEE, MMM d · h:mm a"
    return f
  }()
  /// (Another year's: with the year.)
  static let yearTimeFormat = TimeFormat.formatter("EEE, MMM d, yyyy · h:mm a")

  /// "Wed, Nov 4 · 2:10 PM", or "Wed, Nov 4, 2025 · 2:10 PM" another year.
  static func time(_ date: Date) -> String { TimeFormat.pick(date, timeFormat, yearTimeFormat) }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        // Actual on-screen size, packed in order into the highest spot each one fits.
        SkylineLayout(spacing: 12) {
          ForEach(model.bookmarks) { b in
            BookmarkTile(model: model, bookmark: b, selected: model.selection.contains(b.id))
              .onTapGesture(count: 2) { model.openInPlayback(b) }
              .simultaneousGesture(TapGesture().onEnded { model.click(b, modifiers: NSEvent.modifierFlags) })
          }
        }
        .padding(16)
      }
      .background(fullScreen ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(nsColor: .windowBackgroundColor)))
      .contentShape(Rectangle())
      .onTapGesture { model.selection = [] }
      .overlay {
        if model.bookmarks.isEmpty && !model.allBookmarks.isEmpty {
          ContentUnavailableView("No matching bookmarks", systemImage: "magnifyingglass",
                                 description: Text("No bookmark's text, app or page contains “\(model.filter)”."))
        } else if model.bookmarks.isEmpty {
          ContentUnavailableView("No bookmarks yet", systemImage: "bookmark",
                                 description: Text("In Playback, drag over something and press Bookmark (⌘B). Anything you copy from Playback is bookmarked too."))
        }
      }

      Divider()
      HStack(spacing: 8) {
        if !fullScreen {
          // In Playback the search bar below does this; the window has its own.
          TextField("Search bookmarks", text: $model.filter)
            .textFieldStyle(.roundedBorder)
            .frame(width: 220)
            .focused($searchFocused)
            .onExitCommand { if model.filter.isEmpty { searchFocused = false } else { model.filter = "" } }
        }
        Text(!model.selection.isEmpty ? "\(model.selection.count) selected"
             : model.filter.isEmpty ? "\(model.bookmarks.count) bookmarks"
             : "\(model.bookmarks.count) of \(model.allBookmarks.count) bookmarks")
          .font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button { model.copyImages() } label: { ShortcutLabel(title: "Copy Image", symbol: "photo", shortcut: "⌘C") }
          .keyboardShortcut("c", modifiers: .command)
          .disabled(model.selection.isEmpty)
        Button { model.copyText() } label: { ShortcutLabel(title: "Copy Text", symbol: "doc.on.doc", shortcut: "⇧⌘C") }
          .keyboardShortcut("c", modifiers: [.command, .shift])
          .disabled(!model.selectionHasText)
        Button { model.showSelectedInPlayback() } label: { Label("Show", systemImage: "clock.arrow.circlepath") }
          .disabled(model.selection.count != 1)
        Button(role: .destructive) { model.deleteSelected() } label: { Label("Delete", systemImage: "trash") }
          .disabled(model.selection.isEmpty)
      }
      .controlSize(.regular)
      .padding(.horizontal, 14).padding(.vertical, 10)
      .background(fullScreen ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Color.clear))
    }
    .frame(minWidth: fullScreen ? 0 : 640, minHeight: fullScreen ? 0 : 420)
    .focusable()
    .focused($focused)
    .focusEffectDisabled()
    .onKeyPress(.leftArrow) { model.move(-1); return .handled }
    .onKeyPress(.rightArrow) { model.move(1); return .handled }
    .onKeyPress(.upArrow) { model.move(-1); return .handled }
    .onKeyPress(.downArrow) { model.move(1); return .handled }
    .onKeyPress(.return) { model.showSelectedInPlayback(); return .handled }
    .onKeyPress(.delete) { model.deleteSelected(); return .handled }
    .onKeyPress(.escape) {
      if model.selection.isEmpty, let back = model.onEscape { back() } else { model.selection = [] }
      return .handled
    }
    .onKeyPress(characters: .init(charactersIn: "f"), phases: .down) { press in
      guard press.modifiers.contains(.command), !fullScreen else { return .ignored }
      searchFocused = true
      return .handled
    }
    .onKeyPress(characters: .init(charactersIn: "a"), phases: .down) { press in
      guard press.modifiers.contains(.command) else { return .ignored }
      model.selectAll()
      return .handled
    }
    .onAppear {
      model.reload()
      focused = true
    }
  }
}

private struct BookmarkTile: View {
  @ObservedObject var model: BookmarksModel
  let bookmark: TextDatabase.Bookmark
  let selected: Bool
  @State private var image: CGImage?
  /// It has come into view (or near it): only then is its picture asked for.
  @State private var seen = false
  /// Where the words searched for are on the picture (fractions of it).
  @State private var matches: [CGRect] = []

  /// The region's size as it was on screen, in points: the display's width × the region's width,
  /// with the height from the cropped image itself (the bookmark may come from another display,
  /// so the main screen's proportions can't be assumed).
  private var size: CGSize {
    let screen = PlaybackController.screen?.frame.size ?? CGSize(width: 1512, height: 982)
    let width = max(24, (bookmark.region.width * screen.width).rounded())
    if let image, image.width > 0 {
      return CGSize(width: width, height: max(24, (width * CGFloat(image.height) / CGFloat(image.width)).rounded()))
    }
    return CGSize(width: width, height: max(24, (bookmark.region.height * screen.height).rounded()))
  }

  var body: some View {
    // The picture, and under it (not over it) when it was and its note.
    VStack(alignment: .leading, spacing: 6) {
      picture
      caption
    }
    .contentShape(Rectangle())
    .help(help)
    .modifier(LoadsWhenSeen(seen: $seen))
    .task(id: seen ? bookmark.id : -1) {
      guard seen, image == nil else { return }
      image = await model.image(for: bookmark)
    }
    .task(id: seen ? "\(bookmark.id)|\(model.filter)" : "") {
      guard seen else { return }
      // (A moment after typing stops: not for every letter.)
      try? await Task.sleep(nanoseconds: 150_000_000)
      guard !Task.isCancelled else { return }
      let found = await model.matchRects(for: bookmark)
      if !Task.isCancelled { matches = found }
    }
  }

  private var picture: some View {
    ZStack {
      Rectangle().fill(Color.primary.opacity(0.05))
      if let image {
        Image(decorative: image, scale: 1).resizable().interpolation(.high)
      } else {
        ProgressView().controlSize(.small)
      }
    }
    .frame(idealWidth: size.width, idealHeight: size.height)
    .aspectRatio(size.width / size.height, contentMode: .fit)
    .overlay {
      // The words searched for, marked where they are on it, as in Playback.
      GeometryReader { g in
        ForEach(Array(matches.enumerated()), id: \.offset) { _, r in
          MatchHighlight(animated: false)
            .frame(width: r.width * g.size.width + 4, height: r.height * g.size.height + 3)
            .offset(x: r.minX * g.size.width - 2, y: r.minY * g.size.height - 1.5)
        }
      }
      .allowsHitTesting(false)
    }
    .clipShape(RoundedRectangle(cornerRadius: 4))
    .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
    .overlay(
      RoundedRectangle(cornerRadius: 5)
        .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 3)
        .padding(-3)
    )
  }

  /// When the bookmarked frame was captured (just the time on a narrow tile), and its note (its first lines; the rest
  /// is in the tile's help), as wide as the picture.
  private var caption: some View {
    let date = Date(timeIntervalSince1970: bookmark.time)
    return VStack(alignment: .leading, spacing: 3) {
      Text(size.width < 150 ? Self.timeOnly.string(from: date) : BookmarksView.time(date))
        .font(.system(size: 11).monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
      if let note = bookmark.note, !note.isEmpty {
        Label { Text(MatchMarks.text(note, terms: model.terms)).lineLimit(3) } icon: { Image(systemName: "note.text").foregroundStyle(.orange) }
          .font(.system(size: 12))
          .labelStyle(NoteLabelStyle())
      }
    }
    .frame(idealWidth: size.width, maxWidth: .infinity, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
    .padding(.horizontal, 2)
    .allowsHitTesting(false)
  }

  private static let timeOnly: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "h:mm a"
    return f
  }()

  private var help: String {
    let when = BookmarksView.time(Date(timeIntervalSince1970: bookmark.time))
    return [[when, bookmark.app].compactMap { $0 }.joined(separator: " · "), bookmark.note].compactMap { $0 }.joined(separator: "\n")
  }
}

/// The words searched for, marked in a piece of text (a bookmark's note): as search matches them, on a yellow ground.
enum MatchMarks {
  static func text(_ text: String, terms: [String]) -> AttributedString {
    var out = AttributedString(text)
    guard !terms.isEmpty else { return out }
    for r in MatchWords.ranges(in: text, terms: terms, near: MatchWords.near(for: [text], terms: terms)) {
      guard let range = Range(r, in: out) else { continue }
      out[range].backgroundColor = Color.yellow.opacity(0.6)
      out[range].foregroundColor = Color.black
    }
    return out
  }
}

/// A note's icon beside its first line (the icon top-aligned, not centered on several lines).
private struct NoteLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      configuration.icon.font(.system(size: 10))
      configuration.title
    }
  }
}

/// Notes when a tile first comes into the list's view, so its picture is made only then (macOS 15
/// and later; before, every tile asks at once).
private struct LoadsWhenSeen: ViewModifier {
  @Binding var seen: Bool

  func body(content: Content) -> some View {
    if #available(macOS 15, *) {
      content.onScrollVisibilityChange(threshold: 0.01) { visible in if visible { seen = true } }
    } else {
      content.onAppear { seen = true }
    }
  }
}

/// Masonry for items of different widths: each item, in order, goes to the highest point on the
/// "skyline" where it fits (leftmost on ties). Items keep their ideal size; only ones wider than
/// the container are narrowed to fit it.
struct SkylineLayout: Layout {
  var spacing: CGFloat = 12

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 900
    let placed = place(subviews, width: width)
    return CGSize(width: width, height: placed.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let placed = place(subviews, width: bounds.width)
    for (i, r) in placed.frames.enumerated() {
      subviews[i].place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY),
                        proposal: ProposedViewSize(width: r.width, height: r.height))
    }
  }

  /// Frames for every subview, and the total height.
  func place(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
    place(sizes: subviews.map { $0.sizeThatFits(.unspecified) }, width: width)
  }

  func place(sizes: [CGSize], width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
    // The skyline: contiguous segments covering [0, width), each with the y where free space starts.
    var skyline: [(x: CGFloat, w: CGFloat, y: CGFloat)] = [(0, width, 0)]
    var frames: [CGRect] = []
    for ideal in sizes {
      var size = ideal
      if size.width > width {  // too wide for the window: narrow it, keeping its shape
        size = CGSize(width: width, height: size.height * width / size.width)
      }
      let w = min(width, size.width + spacing)  // reserve the gap to the right
      // Candidate x positions: the start of each segment.
      var best: (x: CGFloat, y: CGFloat)?
      for seg in skyline where seg.x + w <= width + 0.5 {
        let top = skyline.filter { $0.x < seg.x + w && $0.x + $0.w > seg.x }.map(\.y).max() ?? 0
        if best == nil || top < best!.y - 0.5 { best = (seg.x, top) }
      }
      let pos = best ?? (0, skyline.map(\.y).max() ?? 0)
      frames.append(CGRect(x: pos.x, y: pos.y, width: size.width, height: size.height))

      // Raise the skyline under the new item.
      let newTop = pos.y + size.height + spacing
      let a = pos.x, b = min(width, pos.x + w)
      var next: [(x: CGFloat, w: CGFloat, y: CGFloat)] = []
      for seg in skyline {
        let s0 = seg.x, s1 = seg.x + seg.w
        if s1 <= a || s0 >= b {
          next.append(seg)
          continue
        }
        if s0 < a { next.append((s0, a - s0, seg.y)) }
        if s1 > b { next.append((b, s1 - b, seg.y)) }
      }
      next.append((a, b - a, newTop))
      next.sort { $0.x < $1.x }
      // Merge neighbours at the same height.
      var merged: [(x: CGFloat, w: CGFloat, y: CGFloat)] = []
      for seg in next {
        if let last = merged.last, abs(last.y - seg.y) < 0.5, abs(last.x + last.w - seg.x) < 0.5 {
          merged[merged.count - 1].w += seg.w
        } else {
          merged.append(seg)
        }
      }
      skyline = merged
    }
    let height = max(0, (frames.map(\.maxY).max() ?? 0))
    return (frames, height)
  }
}

/// A toolbar button label with its keyboard shortcut shown after the title.
private struct ShortcutLabel: View {
  let title: String
  let symbol: String
  let shortcut: String

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: symbol)
      Text(title)
      Text(shortcut).font(.system(size: 11).monospaced()).foregroundStyle(.secondary)
    }
  }
}
