import XCTest
@testable import Opticon

/// What the web version's model (web/prologue/js/core.js) is checked against: the app's own answers, for
/// a dense grid of inputs, of everything in `CosmicPrologue` and `CosmicHistory` that core.js ports.
/// `scripts/web-parity.js` runs the same inputs through core.js and reports every difference.
///
///     OPTICON_WEB_EXPORT=1 swift test --filter WebParityTests && node scripts/web-parity.js
final class WebParityTests: XCTestCase {
  private static let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../build/web-ref").standardizedFileURL

  /// A copy of CosmicPrologue.swift's private `rnd` (it can't be reached from here).
  private func rnd(_ i: Int, _ salt: Int) -> Double {
    var z = UInt64(bitPattern: Int64(i &* 7919 &+ salt &* 104_729 &+ 12345)) &+ 0x9E37_79B9_7F4A_7C15
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return Double(z >> 11) / Double(1 << 53)
  }

  func testWriteParity() throws {
    guard ProcessInfo.processInfo.environment["OPTICON_WEB_EXPORT"] == "1" else { throw XCTSkip("set OPTICON_WEB_EXPORT=1") }
    typealias CP = CosmicPrologue
    typealias H = CosmicHistory
    let null = NSNull()
    /// [function, arguments, result]
    var cases: [[Any]] = []
    func add(_ f: String, _ args: [Any], _ result: Any) { cases.append([f, args, result]) }
    func num(_ x: Double) -> Any { x.isFinite ? x : null }

    // Constants and tables.
    add("const", ["yr"], CP.yr); add("const", ["ageYears"], CP.ageYears); add("const", ["ageSeconds"], CP.ageSeconds)
    add("const", ["unit"], CP.unit); add("const", ["end"], CP.end); add("const", ["epoch"], CP.epoch); add("const", ["epochStart"], CP.epochStart)
    add("const", ["lastHistoryChapter"], CP.lastHistoryChapter); add("const", ["historyEndAgo"], CP.historyEndAgo)
    add("const", ["firstEarthChapter"], CP.firstEarthChapter); add("const", ["computerAge"], CP.computerAge)
    add("const", ["starts"], CP.starts)
    add("const", ["pace"], Dictionary(uniqueKeysWithValues: CP.pace.map { ("\($0.key)", $0.value) }))
    add("const", ["chapterCount"], CP.chapters.count)
    add("hconst", ["omegaR"], H.omegaR); add("hconst", ["omegaC"], H.omegaC); add("hconst", ["omegaB"], H.omegaB); add("hconst", ["omegaL"], H.omegaL)
    add("hconst", ["hubbleTime"], H.hubbleTime); add("hconst", ["humanCarbonKg"], H.humanCarbonKg)
    add("hconst", ["population"], H.population.map { ["year": $0.year, "people": $0.people] })
    add("hconst", ["chips"], H.chips.map { ["year": $0.year, "transistors": $0.transistors, "chip": $0.chip] as [String: Any] })
    add("hconst", ["climateTable"], H.climate.map { ["ago": $0.ago, "co2": $0.co2, "temp": $0.temp] })
    add("hconst", ["mammals"], H.mammals.map { ["year": $0.year, "wild": $0.wild, "livestock": $0.livestock] })
    add("hconst", ["negentropy"], H.negentropy.map { ["ago": $0.ago, "system": $0.system, "phi": $0.phi] as [String: Any] })
    add("hconst", ["societies"], H.societies.map { ["ago": $0.ago, "name": $0.name, "phi": $0.phi] as [String: Any] })
    add("hconst", ["chapterCounts"], H.chapters.map(\.count))

    // Positions: a dense grid, every chapter's and event's edge (and a hair either side), and beyond both ends.
    var positions: [Double] = []
    let n = 2400
    for k in 0...n { positions.append(-3 + (CP.end + 8) * Double(k) / Double(n)) }
    for (i, c) in CP.chapters.enumerated() {
      var at = CP.starts[i]
      for d in [-1e-9, 0, 1e-9, 0.01] { positions.append(at + d) }
      for e in c.events {
        for f in [0.001, 0.02, 0.1, 0.25, 0.5, 0.75, 0.9, 0.98, 0.999] { positions.append(at + e.weight * CP.unit * f) }
        at += e.weight * CP.unit
        for d in [-1e-9, 0, 1e-9] { positions.append(at + d) }
      }
    }
    positions += [CP.end, CP.epoch, CP.epochStart, CP.end - 1e-9, CP.end + 1e-9, -1e-9, 0, 1e-12, 1e-6]
    let dates = [Date(timeIntervalSince1970: 1_700_000_000), Date(timeIntervalSince1970: 1_751_400_000), Date(timeIntervalSince1970: 1_580_000_000)]
    for (j, p) in positions.enumerated() {
      let l = CP.locate(p)
      add("locate", [p], ["index": l.index, "u": l.u])
      let e = CP.event(in: l.index, at: p)
      add("event", [l.index, p], ["index": e.index, "u": e.u])
      add("time", [p], num(CP.time(at: p)))
      add("yearsAgo", [p], num(CP.yearsAgo(at: p)))
      add("cardOpacity", [p], CP.cardOpacity(p))
      if let s = CP.sunBattery(at: p) { add("sunBattery", [p], ["percent": s.percent, "left": s.left] as [String: Any]) } else { add("sunBattery", [p], null) }
      let date = dates[j % dates.count]
      add("yearText", [p, date.timeIntervalSince1970], CP.yearText(at: p, epochDate: date))
      add("elapsedText", [p], CP.elapsedText(at: p))
      add("clock", [p], CP.clock(at: p))
    }
    // The event of every chapter at positions outside it too.
    for i in CP.chapters.indices {
      for p in [-5, 0, CP.starts[i] - 3, CP.starts[i] + 1.234, CP.starts[i] + CP.chapters[i].length + 2, CP.end + 10] {
        let e = CP.event(in: i, at: p)
        add("event", [i, p], ["index": e.index, "u": e.u])
      }
    }

    // Chapters and events.
    for (i, c) in CP.chapters.enumerated() {
      add("mark", [i], CP.mark(i))
      add("chapter", [i], ["title": c.title, "isGap": c.isGap, "isEarth": c.isEarth, "length": c.length, "symbol": c.symbol, "charts": c.charts, "events": c.events.count] as [String: Any])
      for k in -1...c.events.count {
        add("untilNext", [i, k], CP.untilNext(chapter: i, event: k) ?? null as Any)
        for lu in [0, 0.3, 0.5, 1, 1.5] { add("position", [i, k, lu], CP.position(chapter: i, event: k, lu: lu)) }
      }
      for (k, e) in c.events.enumerated() {
        add("label", [i, k], CP.label(e))
        add("symbol", [i, k, c.symbol], CP.symbol(e, fallback: c.symbol))
        add("symbol", [i, k, "sparkle"], CP.symbol(e, fallback: "sparkle"))
        add("eventT", [i, k], ["t": e.t, "ago": e.ago, "weight": e.weight, "after": e.after.map { $0 as Any } ?? null] as [String: Any])
      }
    }

    // Numbers into text: every decade from 1e-46 to 1e19 with a spread of leading digits, and the ties.
    var values: [Double] = [0, 0.5, 1, 1.5, 2, 2.5, 3.5, 0.05, 0.15, 0.25, 0.35, 0.45, 0.005, 0.015, 0.025, 0.125, 0.375, 99.5, 100.5, 999.5, 1000.5, 99.95, 99.96, 9.95, 9.96, 1.05, 1.95,
                            119.9999, 120, 7199.99, 7200, 89.5, 90, 5399, 5400, 1e-3, 9.999e-4, 0.9996, 0.9994, 1e6 - 0.5, 1e6 + 0.5, 12345.5, 12346.5, 999_999.5, 1e9 - 1, 1e9, 1e7 - 1, 1e7, 1e4 - 0.5, 1e4,
                            CP.ageYears, CP.ageSeconds, 4.6e9, 2026, 2025.5, 30, 276, 266]
    for d in -46...19 {
      for m in [1.0, 1.0000001, 1.04, 1.05, 1.15, 1.25, 1.5, 1.95, 2, 2.345678, 2.5, 3.14159, 4.45, 4.5, 4.999, 5, 5.5, 6.25, 7.77, 8.5, 9.49, 9.5, 9.95, 9.995, 9.9995, 9.9999999] {
        values.append(m * pow(10, Double(d)))
      }
    }
    for x in values {
      add("count", [x], CP.count(x))
      add("group", [x], CP.group(x))
      add("agoText", [x], CP.agoText(x))
      add("duration", [x, true], CP.duration(x, short: true))
      add("duration", [x, false], CP.duration(x, short: false))
      add("phiText", [x], CP.phiText(x))
      if let v = CP.negentropy(ago: x) { add("negentropy", [x], ["system": v.system, "phi": v.phi] as [String: Any]) } else { add("negentropy", [x], null) }
    }
    for x in [-0.3, -0.5, -0.7, -1.5, -2.5, -1234.5, -1e7] { add("group", [x], CP.group(x)) }
    add("duration", [-1.0, true], CP.duration(-1, short: true)); add("duration", [-1.0, false], CP.duration(-1, short: false))
    for v in H.negentropy { add("phiText", [v.phi], CP.phiText(v.phi)) }
    for v in H.societies { add("phiText", [v.phi], CP.phiText(v.phi)) }
    for v in H.chips { add("count", [v.transistors], CP.count(v.transistors)) }
    for v in H.population { add("count", [v.people], CP.count(v.people)) }
    for k in [-1234567890, -45, -36, -10, -1, 0, 1, 7, 26, 100, 9876543210] { add("superscript", [k], CP.superscript(k)) }

    // CosmicHistory's functions.
    var seconds: [Double] = [0, 1, 180, 1200, 1e-6, CP.ageSeconds, CP.ageSeconds * 1.5]
    for k in 0...1300 { seconds.append(pow(10, -45 + 64 * Double(k) / 1300)) }
    for y in [1e8, 1.8e8, 5e8, 2e9, 9.2e9] { seconds += [y * CP.yr, y * CP.yr * 0.999999, y * CP.yr * 1.000001] }
    for t in seconds {
      let b = H.cosmicBudget(seconds: t)
      add("cosmicBudget", [t], ["radiation": b.radiation, "darkMatter": b.darkMatter, "matter": b.matter, "darkEnergy": b.darkEnergy])
      add("scaleFactor", [t], H.scaleFactor(seconds: t))
      let e = H.elements(seconds: t)
      add("elements", [t], ["hydrogen": e.hydrogen, "helium": e.helium, "heavier": e.heavier, "neutrons": e.neutrons])
    }
    var agos: [Double] = [0, 0.5, 1, 6e8] + H.climate.map(\.ago)
    for k in 0...700 { agos.append(pow(10, -1 + 10.5 * Double(k) / 700)) }
    for ago in agos {
      if let c = H.climate(ago: ago) { add("climate", [ago], ["co2": c.co2, "temp": c.temp]) } else { add("climate", [ago], null) }
    }
    var years: [Double] = H.mammals.map(\.year) + H.population.map(\.year) + [-66e6, -66e6 - 1, -66e6 + 1, -17e6, -17e6 - 1, -300_001, -299_999, 1899, 1900, 1901, 2020, 2026, 2030, 2100]
    for k in 0...600 { years.append(-pow(10, 8.5 - 8.5 * Double(k) / 600)) }
    for k in 0...420 { years.append(-100 + Double(k) * 5.13) }
    for year in years {
      let m = H.mammalBiomass(year: year)
      add("mammalBiomass", [year], ["hominids": m.hominids, "livestock": m.livestock, "wild": m.wild])
    }

    // The free functions.
    for i in [-1_000_000_007, -12345, -3, -1, 0, 1, 2, 3, 7, 10, 42, 99, 100, 255, 1000, 4096, 65537, 1_000_003, 2_147_483_647, 4_294_967_311, 1_234_567_890_123, Int.max / 7919] {
      for salt in [-99999, -7, -1, 0, 1, 2, 3, 5, 11, 17, 31, 77, 101, 999, 1234, 54321, 1_000_000, 9_007_199_254_740_991] { add("rnd", [i, salt], rnd(i, salt)) }
    }
    for i in 0..<400 { add("rnd", [i, i % 13], rnd(i, i % 13)) }
    for x in stride(from: -0.5, through: 1.5, by: 0.03125) {
      add("smooth", [x, 0.0, 1.0], smooth(x, 0, 1)); add("smooth", [x, 0.2, 0.7], smooth(x, 0.2, 0.7)); add("smooth", [x, -0.25, 1.25], smooth(x, -0.25, 1.25))
    }

    try FileManager.default.createDirectory(at: Self.build, withIntermediateDirectories: true)
    let data = try JSONSerialization.data(withJSONObject: ["cases": cases], options: [.withoutEscapingSlashes])
    try data.write(to: Self.build.appendingPathComponent("parity.json"))
    print("WebParityTests: \(cases.count) cases written")
  }
}
