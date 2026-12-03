import AppKit
import SwiftUI

// The parts of the history before your recordings that are the app's own (the history itself is
// web/prologue, shown in a web view: PrologueWeb.swift).

// MARK: - The welcome card

/// At the start of your recordings: setup is done, and how to get in and out of Playback.
struct PrologueWelcomeCard: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 14) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
        VStack(alignment: .leading, spacing: 4) {
          Text("You're all set").font(.system(size: 26, weight: .bold))
          Text("Opticon is remembering your screen from here on. It all stays on this Mac.")
            .font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      instruction(keys: ["⇧", "⌘"], extra: "+ scroll sideways",
                  text: "To open Playback, hold Shift-Command and scroll horizontally on the trackpad.")
      instruction(keys: ["drag"], extra: "on the screen",
                  text: "Drag across the screen to select a region, then copy it (⌘C) or bookmark it (⌘B).")
      instruction(keys: ["esc"], extra: nil, text: "Press Esc to leave Playback.")
      Divider().overlay(Color.white.opacity(0.08))
      Text("This is where your recordings begin. Scroll back to see how we got here.")
        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .padding(26)
    .frame(width: 600)
    .background(RoundedRectangle(cornerRadius: 20).fill(Color(white: 0.09).opacity(0.94)))
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(0.1)))
    // (As one layer: the whole thing casts the shadow. Drawn to an image, each part inside would
    // otherwise cast its own.)
    .compositingGroup()
    .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
  }

  private func instruction(keys: [String], extra: String?, text: String) -> some View {
    HStack(spacing: 12) {
      HStack(spacing: 4) {
        ForEach(keys, id: \.self) { k in
          Text(k)
            .font(.system(size: 15, weight: .medium))
            .frame(minWidth: 30, minHeight: 28)
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.18)))
        }
        if let extra { Text(extra).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize() }
      }
      .frame(width: 200, alignment: .leading)
      Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
    }
  }
}

// MARK: - The timeline before your recordings

/// The bottom band while in the prologue: the same look as the recordings' timeline, with a stretch
/// per chapter sliding under a fixed playhead, and your recordings continuing off to the right.
struct PrologueTimeline: View {
  @ObservedObject var model: PlaybackModel
  @State private var hoverX: CGFloat?
  @State private var dragStart: Double?
  @State private var panned = false
  /// This drag picks a range (shift held when it began) rather than panning.
  @State private var pickingRange: Bool?
  /// Axis units across the screen (pinch to zoom).
  private var span: Double { model.prologueSpan }

  var body: some View {
    let p = model.prologue ?? CosmicPrologue.epoch
    ZStack(alignment: .topLeading) {
      timeRow(p)
        .frame(height: 24)
        .padding(.horizontal, 16)
        .offset(y: -2.5)  // level with the tooltip
      VStack(spacing: 2) {
        Color.clear.frame(height: 12)  // (the chapters' labels: drawn behind, below)
        GeometryReader { geo in bar(p, size: geo.size) }
          .frame(height: 34)
      }
      .padding(.top, 14)  // (PlaybackHUD.labelLane)
    }
    .padding(.top, 12)
    .frame(maxWidth: .infinity)
    .labelsBehind(top: 12 + 14) { GeometryReader { geo in labels(p, width: geo.size.width) }.clipped() }
    .background(.ultraThinMaterial)
  }

  private func x(_ unit: Double, _ p: Double, _ width: CGFloat) -> CGFloat {
    CGFloat((unit - (p - span / 2)) / span) * width
  }

  private func timeRow(_ p: Double) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        // In the first billion years every date reads "13,787,000,000 BC": lead with the time since the
        // Big Bang instead, which is what changes.
        if CosmicPrologue.time(at: p) < 1e9 * CosmicPrologue.yr, CosmicPrologue.locate(p).index < CosmicPrologue.chapters.count - 1 {
          Text(CosmicPrologue.elapsedText(at: p)).font(.system(size: 13, weight: .semibold).monospacedDigit())
          Text(CosmicPrologue.agoText(CosmicPrologue.yearsAgo(at: p))).font(.system(size: 13)).foregroundStyle(.secondary)
        } else {
          Text(CosmicPrologue.yearText(at: p, epochDate: epochDate)).font(.system(size: 13, weight: .semibold).monospacedDigit())
          Text(CosmicPrologue.elapsedText(at: p)).font(.system(size: 13)).foregroundStyle(.secondary)
        }
      }
      .fixedSize()
      .reportingEndWidth(left: true)
      Spacer()
      Text(model.frames.isEmpty ? "Esc to close" : "Scroll forward for your recordings")
        .font(.system(size: 12)).foregroundStyle(.secondary)
        .fixedSize()
        .reportingEndWidth(left: false)
    }
  }

  private var epochDate: Date { (model.libraryFirst ?? model.frames.first?.time).map { Date(timeIntervalSince1970: $0) } ?? Date() }

  private func labels(_ p: Double, width: CGFloat) -> some View {
    let chapters = CosmicPrologue.chapters
    // Zoomed out, chapters crowd together: skip labels that would overlap the one before (the
    // start of your recordings always gets its label).
    var shown = Set<Int>()
    var lastX = -CGFloat.infinity
    for i in chapters.indices.reversed() {
      let lx = x(CosmicPrologue.starts[i], p, width)
      let text = i == chapters.count - 1 ? "day" : CosmicPrologue.mark(i)
      guard !text.isEmpty, lx > -80, lx < width + 80 else { continue }
      if i == chapters.count - 1 || lastX - lx >= 64 { shown.insert(i); lastX = lx }
    }
    // The tooltip lies over this row (the labels are behind it), and is a little shorter than they are: a label going
    // by underneath would show as a sliver of white along its bottom edge. So a label fades out as it nears the
    // tooltip, and is gone while it's under it.
    let hovered = hoverX.map { p - span / 2 + Double($0 / max(1, width)) * span } ?? p
    let tipW = ceil((tooltipTitle(hovered >= CosmicPrologue.end ? nil : CosmicPrologue.locate(min(hovered, CosmicPrologue.end - 0.001)).index) as NSString)
      .size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width) + 33
    let tipX = max(0, min((hoverX ?? width / 2) - tipW / 2, width - tipW))
    return ZStack(alignment: .topLeading) {
      ForEach(Array(chapters.enumerated()), id: \.offset) { i, c in
        let lx = x(CosmicPrologue.starts[i], p, width)
        let text = i == chapters.count - 1 ? Self.dayFormat.string(from: epochDate) : CosmicPrologue.mark(i)
        if shown.contains(i) {
          let weight: NSFont.Weight = i == chapters.count - 1 ? .medium : .regular
          let half = (text as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: weight)]).width / 2
          let clear = max(tipX - (lx + half), (lx - half) - (tipX + tipW))
          Text(text)
            .font(.system(size: 10, weight: i == chapters.count - 1 ? .medium : .regular).monospacedDigit())
            .foregroundStyle(i == chapters.count - 1 ? .primary : .secondary)
            .fixedSize()
            .opacity(Double(min(1, max(0, clear / 10))))
            .position(x: lx, y: 6)
        }
      }
    }
  }

  private static let dayFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE MMM d"; return f }()

  private func bar(_ p: Double, size: CGSize) -> some View {
    let w = size.width
    let hovered = hoverX.map { p - span / 2 + Double($0 / max(1, w)) * span } ?? p
    let (hi, _) = CosmicPrologue.locate(min(hovered, CosmicPrologue.end - 0.001))
    let hx = hoverX ?? w / 2
    return ZStack(alignment: .topLeading) {
      Canvas { ctx, sz in
        let chapters = CosmicPrologue.chapters
        for (i, c) in chapters.enumerated() where !c.isGap && CosmicPrologue.starts.indices.contains(i) {
          let x0 = x(CosmicPrologue.starts[i], p, w), x1 = x(CosmicPrologue.starts[i] + c.length, p, w)
          guard x1 > 0, x0 < w else { continue }
          // Where a run of chapters begins or ends (the very start, either side of the gap) its corners are
          // rounded, like a day's lump on the recordings' timeline zoomed out. (The last of a run takes its whole
          // length: the 1.5-point break is between neighbours.)
          let first = i == 0 || chapters[i - 1].isGap, last = i + 1 < chapters.count && chapters[i + 1].isGap
          let rect = CGRect(x: x0, y: (sz.height - 18) / 2, width: max(1.5, x1 - x0 - (last ? 0 : 1.5)), height: 18)
          let r = min(4, rect.width / 2)
          let shape = UnevenRoundedRectangle(cornerRadii: .init(topLeading: first ? r : 0, bottomLeading: first ? r : 0, bottomTrailing: last ? r : 0, topTrailing: last ? r : 0))
          ctx.fill(shape.path(in: rect), with: .color(c.color.opacity(0.85)))
        }
        // Your recordings, from the end of the prologue on.
        let xr = x(CosmicPrologue.end, p, w)
        if xr < w {
          ctx.fill(Path(CGRect(x: xr, y: (sz.height - 18) / 2, width: w - xr, height: 18)),
                   with: .color(model.frames.isEmpty ? Color.white.opacity(0.12) : Color.white.opacity(0.35)))
        }
        // Ticks at each chapter's start, and smaller ones at each event.
        for (i, c) in CosmicPrologue.chapters.enumerated() where CosmicPrologue.starts.indices.contains(i) {
          var at = CosmicPrologue.starts[i]
          let tx = x(at, p, w)
          if tx > -2 && tx < w + 2 { ctx.fill(Path(CGRect(x: tx, y: 0, width: 1, height: 9)), with: .color(Color.white.opacity(0.35))) }
          // (Event ticks only while they're far enough apart to tell apart.)
          for e in c.events.dropLast() where Double(w) / span * CosmicPrologue.unit >= 3 {
            at += e.weight * CosmicPrologue.unit
            let ex = x(at, p, w)
            if ex > -2 && ex < w + 2 { ctx.fill(Path(CGRect(x: ex, y: 0, width: 1, height: 4)), with: .color(Color.white.opacity(0.2))) }
          }
        }
      }
      .allowsHitTesting(false)
      // The range picked for a video.
      if let r = model.prologueClip {
        let x0 = max(0, x(r.lowerBound, p, w)), x1 = min(w, x(r.upperBound, p, w))
        if x1 > x0 {
          Rectangle().fill(Color.accentColor.opacity(0.4))
            .overlay(Rectangle().strokeBorder(Color.accentColor, lineWidth: 1.5))
            .frame(width: max(2, x1 - x0), height: size.height)
            .offset(x: x0)
            .allowsHitTesting(false)
        }
      }
      Capsule().fill(Color.white).frame(width: 3, height: 30).shadow(radius: 2)
        .offset(x: w / 2 - 1.5, y: 2)
        .allowsHitTesting(false)
      // The tooltip: centered over the hovered point (or the playhead), kept on screen, its pointer touching the bar.
      let index = hovered >= CosmicPrologue.end || !CosmicPrologue.chapters.indices.contains(hi) ? nil : hi
      let tipW = ceil((tooltipTitle(index) as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width) + 33
      let tipX = max(0, min(hx - tipW / 2, w - tipW))
      tooltip(index)
        .frame(width: tipW)
        .overlay(alignment: .bottomLeading) {
          TooltipPointer().offset(x: max(5, min(hx - tipX - TooltipPointer.size.width / 2, tipW - 17)), y: TooltipPointer.size.height)
        }
        .offset(x: tipX, y: -31)
        .allowsHitTesting(false)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .contentShape(Rectangle())
    .onContinuousHover { phase in
      switch phase {
      case .active(let pt): hoverX = pt.x
      case .ended: hoverX = nil
      }
    }
    .gesture(DragGesture(minimumDistance: 0)
      .onChanged { v in
        if dragStart == nil { dragStart = p }
        if pickingRange == nil { pickingRange = NSEvent.modifierFlags.contains(.shift) }
        if pickingRange == true {
          // Shift-drag: the range dragged over. Shift-click: from the playhead to the click.
          let at = { (x: CGFloat) in min(CosmicPrologue.end, max(0, p - span / 2 + Double(min(max(0, x), w) / max(1, w)) * span)) }
          let end = at(v.location.x)
          let start = abs(v.translation.width) < 3 ? p : at(v.startLocation.x)
          model.prologueClip = abs(start - end) < 0.05 ? nil : min(start, end)...max(start, end)
          return
        }
        guard panned || abs(v.translation.width) >= 3, let p0 = dragStart else { return }
        panned = true
        model.setPrologue(p0 - Double(v.translation.width / max(1, w)) * span)
      }
      .onEnded { v in
        if pickingRange != true, !panned { model.setPrologue(p - span / 2 + Double(v.location.x / max(1, w)) * span) }
        dragStart = nil
        panned = false
        pickingRange = nil
      })
  }

  private func tooltipTitle(_ index: Int?) -> String {
    index.flatMap { CosmicPrologue.chapters.indices.contains($0) ? CosmicPrologue.chapters[$0].title : nil }
      ?? (model.frames.isEmpty ? "Nothing recorded yet" : "Your recordings")
  }

  @ViewBuilder
  private func tooltip(_ index: Int?) -> some View {
    let title = tooltipTitle(index)
    let color = index.flatMap { CosmicPrologue.chapters.indices.contains($0) ? CosmicPrologue.chapters[$0].color : nil }
      ?? Color.white.opacity(0.6)
    HStack(spacing: 6) {
      RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
      Text(title).font(.system(size: 12, weight: .semibold)).fixedSize()
    }
    .padding(.horizontal, 9).padding(.vertical, 5)
    .frame(maxWidth: .infinity)
    .background(RoundedRectangle(cornerRadius: 7).fill(TooltipPointer.color))
  }
}
