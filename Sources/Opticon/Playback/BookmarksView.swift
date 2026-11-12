import AppKit
import SwiftUI

/// Bookmarked regions, newest first.
@MainActor
final class BookmarksModel: ObservableObject {
  /// Every bookmark, newest first.
  @Published private(set) var allBookmarks: [TextDatabase.Bookmark] = []
  /// Words to look for (Playback's search bar in bookmarks mode); empty shows everything.
  @Published var filter = ""

  /// The bookmarks shown: those whose text, app, window title or URL contain every word of the filter.
  var bookmarks: [TextDatabase.Bookmark] {
    let terms = TextDatabase.searchTerms(filter)
    guard !terms.isEmpty else { return allBookmarks }
    return allBookmarks.filter { b in
      let haystack = [b.text, b.app, b.window, b.url].compactMap { $0 }.joined(separator: " ").lowercased()
      return terms.allSatisfy { haystack.contains($0) }
    }
  }
  @Published var selection: Set<Int64> = []
  /// Each bookmark's picture, once made. (Not published: each tile keeps its own, so one arriving
  /// doesn't lay the whole grid out again.)
  /// Bounded by size (a bookmark can be most of a 5K screen, and there can be thousands); one let go
  /// is made again when its tile next asks.
  private let images: NSCache<NSNumber, CGImage> = {
    let c = NSCache<NSNumber, CGImage>()
    c.totalCostLimit = 256 << 20
    return c
  }()
  /// Pictures being made right now, and tiles waiting their turn: every tile asks at once when the
  /// grid appears, and each needs a whole frame decoded.
  private var decoding = 0
  private var waiting: [CheckedContinuation<Void, Never>] = []
  private static let maxDecoding = 2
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

  func reload() {
    Task {
      let list = await onBackgroundThread { [db] in db.bookmarks() }
      allBookmarks = list
      selection = selection.filter { id in list.contains { $0.id == id } }
    }
  }

  /// The bookmarked region, cropped from its frame (cached).
  func image(for b: TextDatabase.Bookmark) async -> CGImage? {
    if let img = images.object(forKey: NSNumber(value: b.id)) { return img }
    // A couple at a time, in the order asked (the top of the grid first).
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
    // A copy of just the region: a crop shares the whole frame's pixels, and would keep every
    // bookmark's full frame in memory.
    let own = Self.copy(crop) ?? crop
    images.setObject(own, forKey: NSNumber(value: b.id), cost: own.bytesPerRow * own.height)
    return own
  }

  private static func copy(_ image: CGImage) -> CGImage? {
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
    .clipShape(RoundedRectangle(cornerRadius: 4))
    .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
    .overlay(
      RoundedRectangle(cornerRadius: 5)
        .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 3)
        .padding(-3)
    )
    .overlay(alignment: .bottomLeading) { dateLabel }
    .contentShape(Rectangle())
    .help(help)
    .task(id: bookmark.id) { image = await model.image(for: bookmark) }
  }

  /// When the bookmarked frame was captured; just the time on small tiles.
  private var dateLabel: some View {
    let date = Date(timeIntervalSince1970: bookmark.time)
    let text = size.width < 150 ? Self.timeOnly.string(from: date) : BookmarksView.timeFormat.string(from: date)
    return Text(text)
      .font(.system(size: 10, weight: .medium).monospacedDigit())
      .foregroundStyle(.white)
      .lineLimit(1)
      .fixedSize()
      .padding(.horizontal, 6).padding(.vertical, 2)
      .background(Capsule().fill(Color.black.opacity(0.6)))
      .padding(5)
      .allowsHitTesting(false)
  }

  private static let timeOnly: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "h:mm a"
    return f
  }()

  private var help: String {
    let when = BookmarksView.timeFormat.string(from: Date(timeIntervalSince1970: bookmark.time))
    return [when, bookmark.app].compactMap { $0 }.joined(separator: " · ")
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
