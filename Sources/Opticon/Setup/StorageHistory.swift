import Charts
import SwiftUI

/// Space used per day over the last month: screen recordings (that day's folder), kept raw audio
/// (Audio/<day>) and the index (the database, shared out among days by how much was indexed each day).
struct StorageDay: Identifiable, Equatable {
  let day: Date
  var recordings: Int64 = 0
  var audio: Int64 = 0
  var index: Int64 = 0
  var id: Date { day }
  var total: Int64 { recordings + audio + index }

  static let days = 30

  /// The last `days` days with nothing in them: what's shown while they're measured.
  static func empty(now: Date = Date(), calendar cal: Calendar = .current) -> [StorageDay] {
    let today = cal.startOfDay(for: now)
    return (0..<days).reversed().map { StorageDay(day: cal.date(byAdding: .day, value: -$0, to: today)!) }
  }

  /// The last `days` days (oldest first), measured from `folder`. Run off the main thread.
  static func measure(folder: URL, now: Date = Date(), calendar cal: Calendar = .current) -> [StorageDay] {
    // The day folders' own names (Gregorian, POSIX), whatever calendar the Mac is set to.
    let f = SegmentFormat.dayFormatter
    var out = empty(now: now, calendar: cal)
    for i in out.indices {
      let name = f.string(from: out[i].day)
      out[i].recordings = RecordingsLibrary.totalSize(of: folder.appendingPathComponent(name))
      out[i].audio = RecordingsLibrary.totalSize(of: folder.appendingPathComponent("Audio").appendingPathComponent(name))
    }
    // The database isn't per day: share it out by how much was indexed each day (all of history, so the
    // month's share is right even if older days are big).
    let dbSize = ["opticon.sqlite", "opticon.sqlite-wal", "opticon.sqlite-shm"]
      .map { Int64((try? folder.appendingPathComponent($0).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
      .reduce(0, +)
    if dbSize > 0, let db = TextDatabase.readOnly(folder: folder) {
      let weights = db.indexWeightByDay(since: 0)
      let all = weights.values.reduce(0, +)
      if all > 0 {
        for i in out.indices {
          out[i].index = Int64(Double(dbSize) * Double(weights[f.string(from: out[i].day)] ?? 0) / Double(all))
        }
      }
    }
    return out
  }
}

/// Settings › Storage: a bar per day for the last month (recordings, raw audio, index, stacked) and what it
/// adds up to: the daily average, the biggest day, the month, and where the retention setting puts it.
struct StorageHistoryView: View {
  let days: [StorageDay]
  /// Days recordings are kept (0: forever).
  let retentionDays: Int
  /// Still being measured: `days` are empty, and it says so.
  var loading = false
  @State private var hovered: Date?

  /// Categorical slots 1–3 of the validated palette (blue, orange, aqua), stepped for light and dark.
  private static func series(_ light: String, _ dark: String) -> Color {
    Color(nsColor: NSColor(name: nil) { a in
      NSColor(hex: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
    })
  }
  private static let kinds: [(name: String, color: Color)] = [
    ("Recordings", series("#2a78d6", "#3987e5")),
    ("Raw audio", series("#eb6834", "#d95926")),
    ("Index", series("#1baf7a", "#199e70")),
  ]

  private var used: [StorageDay] { days.filter { $0.total > 0 } }
  private var average: Int64 { used.isEmpty ? 0 : used.map(\.total).reduce(0, +) / Int64(used.count) }
  private var hasAudio: Bool { days.contains { $0.audio > 0 } }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Spacer()
        legend
      }
      chart.frame(height: 130)
        .overlay {
          if loading { Text("Calculating…").font(.caption).foregroundStyle(.secondary) }
        }
      metrics
    }
    .padding(.vertical, 4)
  }

  private var legend: some View {
    HStack(spacing: 10) {
      ForEach(Self.kinds.filter { $0.name != "Raw audio" || hasAudio }, id: \.name) { k in
        HStack(spacing: 4) {
          RoundedRectangle(cornerRadius: 2).fill(k.color).frame(width: 8, height: 8)
          Text(k.name).font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private var chart: some View {
    Chart {
      ForEach(days) { d in
        ForEach(Array([d.recordings, d.audio, d.index].enumerated()), id: \.offset) { i, bytes in
          if bytes > 0 {
            BarMark(x: .value("Day", d.day, unit: .day), y: .value("Size", Double(bytes)), width: .ratio(0.7))
              .foregroundStyle(Self.kinds[i].color)
              .cornerRadius(2)
              .opacity(hovered == nil || hovered == d.day ? 1 : 0.45)
          }
        }
      }
      if average > 0 {
        RuleMark(y: .value("Average", Double(average)))
          .foregroundStyle(Color.secondary.opacity(0.6))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
          .annotation(position: .top, alignment: .leading, spacing: 2) {
            Text("average").font(.caption2).foregroundStyle(.secondary)
          }
      }
    }
    // The whole month, empty days included (otherwise the axis shrinks to the days with recordings).
    .chartXScale(domain: (days.first?.day ?? Date())...(days.last.map { $0.day.addingTimeInterval(86_400) } ?? Date()))
    .chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
        AxisValueLabel { if let b = v.as(Double.self) { Text(b == 0 ? "0" : formatBytes(Int64(b))).font(.caption2) } }
      }
    }
    .chartXAxis {
      AxisMarks(values: .stride(by: .day, count: 7)) { _ in
        AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.caption2)
      }
    }
    .chartOverlay { proxy in
      GeometryReader { g in
        Rectangle().fill(.clear).contentShape(Rectangle())
          .onContinuousHover { phase in
            switch phase {
            case .active(let p):
              let x = p.x - (proxy.plotFrame.map { g[$0].origin.x } ?? 0)
              hovered = proxy.value(atX: x, as: Date.self).map { Calendar.current.startOfDay(for: $0) }
            case .ended:
              hovered = nil
            }
          }
      }
    }
    .overlay(alignment: .topLeading) {
      if let h = hovered, let d = days.first(where: { $0.day == h }) { tooltip(d) }
    }
  }

  private func tooltip(_ d: StorageDay) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(d.day, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()).font(.caption.weight(.semibold))
      Text("\(formatBytes(d.total)) in all").font(.caption)
      ForEach(Array(zip(Self.kinds, [d.recordings, d.audio, d.index])), id: \.0.name) { k, b in
        if b > 0 {
          HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(k.color).frame(width: 7, height: 7)
            Text("\(k.name) \(formatBytes(b))").font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }
    .padding(8)
    .background(RoundedRectangle(cornerRadius: 6).fill(.regularMaterial))
    .padding(.leading, 40)
  }

  private var metrics: some View {
    let month = days.map(\.total).reduce(0, +)
    let biggest = days.max { $0.total < $1.total }
    let used = loading ? [] : used
    let kept: String = retentionDays > 0
      ? "~\(formatBytes(average * Int64(retentionDays))) kept (\(retentionDays) days)"
      : "~\(formatBytes(average * 365)) a year (kept forever)"
    return Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
      GridRow {
        metric("Per day (average)", used.isEmpty ? "—" : formatBytes(average))
        metric("Biggest day", loading ? "—" : biggest.map { $0.total > 0 ? "\(formatBytes($0.total)), \($0.day.formatted(.dateTime.month(.abbreviated).day()))" : "—" } ?? "—")
      }
      GridRow {
        metric("Last \(StorageDay.days) days", loading ? "—" : formatBytes(month))
        metric("At this rate", used.isEmpty ? "—" : kept)
      }
    }
  }

  private func metric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.callout.monospacedDigit())
    }
  }
}

extension NSColor {
  /// "#RRGGBB".
  convenience init(hex: String) {
    let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
    self.init(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
  }
}
