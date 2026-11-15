import Foundation

/// The Playback timeline's horizontal axis: recorded, active time laid end to end, with idle
/// stretches and unrecorded gaps squeezed down to a small fixed width ("breaks").
///
/// Positions are in "axis seconds": one second of active time is one axis second, and each break
/// takes whatever width `breakWidth` gives it. Times inside a break map proportionally across it,
/// and times beyond the first or last segment map one to one (nothing there is loaded).
struct TimelineAxis {
  struct Segment: Equatable {
    var start: TimeInterval
    var end: TimeInterval
    /// Where the segment starts on the axis.
    var at: Double = 0
  }

  private(set) var segments: [Segment]

  /// `active` must be sorted and non-overlapping. `breakWidth(previousEnd, nextStart)` is the
  /// width of the break between two segments, in axis seconds.
  init(active: [ClosedRange<TimeInterval>], breakWidth: (TimeInterval, TimeInterval) -> Double) {
    var out: [Segment] = []
    var at = 0.0
    for r in active {
      if let last = out.last { at += breakWidth(last.end, r.lowerBound) }
      out.append(Segment(start: r.lowerBound, end: r.upperBound, at: at))
      at += r.upperBound - r.lowerBound
    }
    segments = out
  }

  /// The last segment starting at or before `t` (segments must be non-empty).
  private func segmentIndex(time t: TimeInterval) -> Int {
    var lo = 0, hi = segments.count - 1
    while lo < hi {
      let mid = (lo + hi + 1) / 2
      if segments[mid].start <= t { lo = mid } else { hi = mid - 1 }
    }
    return lo
  }

  /// Position of time `t` on the axis.
  func position(_ t: TimeInterval) -> Double {
    guard let first = segments.first, let last = segments.last else { return t }
    if t <= first.start { return first.at - (first.start - t) }
    if t >= last.end { return last.at + (last.end - last.start) + (t - last.end) }
    let i = segmentIndex(time: t)
    let s = segments[i]
    if t <= s.end { return s.at + (t - s.start) }
    // In the break after it: spread proportionally across the break's width.
    let end = s.at + (s.end - s.start), next = segments[i + 1]
    let frac = (t - s.end) / max(1e-9, next.start - s.end)
    return end + frac * (next.at - end)
  }

  /// The time at axis position `p` (the inverse of `position`).
  func time(_ p: Double) -> TimeInterval {
    guard let first = segments.first, let last = segments.last else { return p }
    if p <= first.at { return first.start - (first.at - p) }
    let lastEnd = last.at + (last.end - last.start)
    if p >= lastEnd { return last.end + (p - lastEnd) }
    var lo = 0, hi = segments.count - 1
    while lo < hi {
      let mid = (lo + hi + 1) / 2
      if segments[mid].at <= p { lo = mid } else { hi = mid - 1 }
    }
    let s = segments[lo]
    let end = s.at + (s.end - s.start)
    if p <= end { return s.start + (p - s.at) }
    let next = segments[lo + 1]
    let frac = (p - end) / max(1e-9, next.at - end)
    return s.end + frac * (next.start - s.end)
  }

  /// Whether `t` falls in recorded, active time (not in a break).
  func isActive(_ t: TimeInterval) -> Bool {
    guard !segments.isEmpty else { return true }
    let s = segments[segmentIndex(time: t)]
    return s.start <= t && t <= s.end
  }

  /// The break (unrecorded or inactive stretch between two segments) containing `t`, if any.
  func breakAround(_ t: TimeInterval) -> ClosedRange<TimeInterval>? {
    guard let first = segments.first, let last = segments.last, t > first.start, t < last.end else { return nil }
    let i = segmentIndex(time: t)
    guard t > segments[i].end, i + 1 < segments.count else { return nil }
    return segments[i].end...segments[i + 1].start
  }

  /// Splits stretches that run past midnight, so each day is its own lump on the axis.
  static func splitAtMidnights(_ active: [ClosedRange<TimeInterval>], calendar cal: Calendar = .current) -> [ClosedRange<TimeInterval>] {
    var out: [ClosedRange<TimeInterval>] = []
    for r in active {
      var start = r.lowerBound
      while let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date(timeIntervalSince1970: start)))?.timeIntervalSince1970,
            next < r.upperBound {
        if next > start { out.append(start...next) }
        start = next
      }
      out.append(start...r.upperBound)
    }
    return out
  }

  /// Recorded time: the runs joined where they touch, minus inactive periods.
  static func activeTime(runs: [(start: TimeInterval, end: TimeInterval)], idle: [ClosedRange<TimeInterval>],
                         join: TimeInterval = 1) -> [ClosedRange<TimeInterval>] {
    var merged: [ClosedRange<TimeInterval>] = []
    for r in runs.sorted(by: { $0.start < $1.start }) where r.end > r.start {
      if let last = merged.last, r.start <= last.upperBound + join {
        merged[merged.count - 1] = last.lowerBound...max(last.upperBound, r.end)
      } else {
        merged.append(r.start...r.end)
      }
    }
    let idle = idle.sorted { $0.lowerBound < $1.lowerBound }
    var out: [ClosedRange<TimeInterval>] = []
    var j = 0
    for m in merged {
      var start = m.lowerBound
      while j < idle.count, idle[j].upperBound <= start { j += 1 }
      var k = j
      while k < idle.count, idle[k].lowerBound < m.upperBound {
        if idle[k].lowerBound > start { out.append(start...idle[k].lowerBound) }
        start = max(start, idle[k].upperBound)
        k += 1
      }
      if start < m.upperBound { out.append(start...m.upperBound) }
    }
    return out
  }
}

/// The three timeline strips and each scrub position share the same projection until its inputs
/// change. Retain a few widths because the strips need not have exactly the same layout.
@MainActor
final class TimelineAxisCache {
  private struct Key: Hashable {
    let span: Double, maximumSpan: Double, width: Double
    let calendar: Calendar
  }
  private var active: [ClosedRange<TimeInterval>] = []
  private var entries: [Key: TimelineAxis] = [:]
  private(set) var builds = 0

  func axis(active: [ClosedRange<TimeInterval>], span: Double, maximumSpan: Double,
            width: Double, calendar: Calendar = .current) -> TimelineAxis {
    if self.active != active {
      self.active = active
      entries.removeAll(keepingCapacity: true)
    }
    let key = Key(span: span, maximumSpan: maximumSpan, width: max(1, width), calendar: calendar)
    if let axis = entries[key] { return axis }
    let base = PlaybackModel.defaultTimelineSpan
    let zoom = min(1, max(0, log(span / base) / log(max(1.0001, maximumSpan / base))))
    let axis = TimelineAxis(active: active) { end, next in
      let crosses = !calendar.isDate(Date(timeIntervalSince1970: end - 0.001), inSameDayAs: Date(timeIntervalSince1970: next))
      return TimelineWindow.breakPoints(zoom: zoom, crossesMidnight: crosses) * span / key.width
    }
    if entries.count >= 4 { entries.removeAll(keepingCapacity: true) }
    entries[key] = axis
    builds += 1
    return axis
  }
}
