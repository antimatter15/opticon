import AppKit
import SwiftUI

// MARK: - Chapters

/// What comes before the first recording: the history of everything up to it, played out on a
/// make-believe desktop. Scrolling back past the first frame in Playback lands here; its last stop
/// (the "epoch") is the start of your recordings, with a welcome card. Positions are axis units:
/// every event in `CosmicHistory` gets the same stretch (times its weight), whatever span of time
/// it covers.
enum CosmicPrologue {
  static let yr = 3.15576e7
  static let ageYears = 13.787e9
  static var ageSeconds: Double { ageYears * yr }
  /// Axis units per event.
  static let unit = 2.2

  enum SceneKind {
    case bigBang, firstSecond, nucleosynthesis, recombination, darkAges, firstStars, reionization, milkyWay, recycling, sun, earth
    /// Each event opens a window on this wallpaper (top-left to bottom-right colors).
    case events([Color])
    case gap, today
  }

  struct Chapter {
    let title: String
    let color: Color
    let scene: SceneKind
    /// What the notepad says, above the chapter's list of events.
    var article = ""
    var events: [CosmicEvent] = []
    /// Icon for event windows that don't match anything more specific.
    var symbol = "sparkle"
    /// Show the population chart (the human era).
    var charts = false
    var fixedLength: Double?

    var isGap: Bool { if case .gap = scene { return true } else { return false } }
    var isEarth: Bool { if case .earth = scene { return true } else { return false } }
    var length: Double { fixedLength ?? events.reduce(0) { $0 + $1.weight } * CosmicPrologue.unit }
  }

  /// How long each chapter's events last, relative to the usual.
  static let pace: [Int: Double] = [0: 0.8, 4: 0.7, 6: 0.75, 7: 0.75, 13: 0.85, 17: 0.75, 20: 0.85, 21: 0.8, 22: 2.0, 23: 1.5, 24: 2.2]

  static let chapters: [Chapter] = {
    let h = CosmicHistory.chapters
    func c(_ i: Int, _ title: String, _ color: Color, _ scene: SceneKind, symbol: String = "sparkle", charts: Bool = false, _ article: String) -> Chapter {
      // Some chapters' events get more time (the modern ones, where a lot happens in each) and
      // some less (long runs of similar events).
      let events = h[i].map { e -> CosmicEvent in
        var e = e
        e.weight *= pace[i] ?? 1
        return e
      }
      return Chapter(title: title, color: color, scene: scene, article: article, events: events, symbol: symbol, charts: charts)
    }
    return [
      c(0, "The Big Bang", Color(red: 1, green: 0.86, blue: 0.55), .bigBang, ""),
      c(1, "The first second", Color(red: 0.96, green: 0.45, blue: 0.3), .firstSecond, """
        In its first instants the universe was too hot for anything we would recognize. As it cooled, the single force it started with split into gravity, the strong and weak nuclear forces and electromagnetism, and a burst of inflation stretched it smooth.

        Matter and antimatter annihilated almost perfectly; the tiny excess of matter left over is everything that exists. Then quarks were bound into threes: two up and one down make a proton, one up and two down a neutron.
        """),
      c(2, "Big Bang nucleosynthesis", Color(red: 0.95, green: 0.66, blue: 0.25), .nucleosynthesis, """
        For a few minutes the whole universe was a nuclear reactor. Protons and neutrons fused into deuterium, and deuterium into helium-4, until expansion cooled things too much to go on.

        Almost every neutron ended up in helium: the same mix of hydrogen and helium we find in the oldest stars.
        """),
      c(3, "Recombination", Color(red: 0.9, green: 0.52, blue: 0.55), .recombination, """
        For 380,000 years the universe was a glowing fog of nuclei and free electrons, and light couldn't get far before bouncing off one.

        Once it cooled enough, electrons settled around nuclei as the first atoms, the fog cleared and light streamed free. It is still arriving, stretched into microwaves: the cosmic microwave background.
        """),
      c(4, "The Dark Ages", Color(white: 0.4), .darkAges, """
        With the fog gone there was nothing left to shine. For about a hundred million years the universe was dark, full of cooling hydrogen and helium.

        Dark matter, which doesn't interact with light at all, quietly pulled the slightly denser regions into clumps, dragging the gas with it.
        """),
      c(5, "The first stars", Color(red: 0.55, green: 0.76, blue: 1), .firstStars, """
        Gas in the densest clumps collapsed until it was hot enough to fuse hydrogen, and the first stars switched on.

        Made only of hydrogen and helium, they were likely enormous, lived fast and died in huge supernovae, scattering the first carbon, oxygen, silicon and iron.
        """),
      c(6, "Reionization", Color(red: 0.42, green: 0.52, blue: 0.95), .reionization, """
        Ultraviolet light from the first stars and galaxies stripped the electrons off the hydrogen around them again. Bubbles of ionized gas grew around each galaxy and merged until they filled the universe.
        """),
      c(7, "The Milky Way forms", Color(red: 0.66, green: 0.5, blue: 0.95), .milkyWay, """
        Galaxies grew by drawing in gas and swallowing smaller galaxies. Ours began more than 13 billion years ago, and its past is written in streams of stars from the dwarf galaxies it absorbed.
        """),
      c(8, "Stellar recycling", Color(red: 0.36, green: 0.78, blue: 0.6), .recycling, """
        Stars are element factories. They fuse light elements into heavier ones and, when they die, give that material back to space, where it becomes new stars. Generation after generation, the galaxy filled up with the periodic table.
        """),
      c(9, "The Sun is born", Color(red: 1, green: 0.78, blue: 0.2), .sun, """
        A cloud of gas and dust in the Milky Way collapsed. Most of it fell to the center and ignited as the Sun; the rest flattened into a spinning disk where dust stuck together into pebbles, rocks and planets.
        """),
      c(10, "Earth and Moon", Color(red: 0.95, green: 0.5, blue: 0.3), .earth, symbol: "globe.americas.fill", """
        Earth grew from colliding rocks, molten through and through. A Mars-sized world smashed into it, and the debris became the Moon, far closer than today. Then the surface cooled into crust, and rain filled the first oceans.
        """),
      c(11, "Microbial Earth", Color(red: 0.25, green: 0.7, blue: 0.75), .events([Color(red: 0.02, green: 0.2, blue: 0.28), Color(red: 0.05, green: 0.4, blue: 0.45)]), symbol: "circle.hexagongrid.fill", """
        For two billion years, life was single cells. Microbes learned to fix nitrogen and to harvest sunlight, and cyanobacteria began releasing oxygen, which eventually rusted the oceans, froze the planet and built the ozone layer.
        """),
      c(12, "Complex cells to the first animals", Color(red: 0.4, green: 0.75, blue: 0.5), .events([Color(red: 0.05, green: 0.22, blue: 0.2), Color(red: 0.15, green: 0.4, blue: 0.3)]), symbol: "circle.circle.fill", """
        One cell swallowed another, and the guest became the mitochondrion: the eukaryotic cell, ancestor of every plant, fungus and animal. After a long, quiet "Boring Billion", oxygen rose, the planet froze over and thawed, and the first large creatures appeared on the sea floor.
        """),
      c(13, "Paleozoic: animals and plants take over", Color(red: 0.3, green: 0.6, blue: 0.85), .events([Color(red: 0.05, green: 0.2, blue: 0.4), Color(red: 0.2, green: 0.45, blue: 0.3)]), symbol: "fish.fill", """
        Animals with eyes, shells and jaws filled the seas; plants, insects and then four-limbed vertebrates moved onto land, and forests changed the air itself. Three of the five great mass extinctions struck, the last, the Great Dying, the worst of all.
        """),
      c(14, "Mesozoic: the age of dinosaurs", Color(red: 0.55, green: 0.7, blue: 0.3), .events([Color(red: 0.15, green: 0.25, blue: 0.1), Color(red: 0.4, green: 0.38, blue: 0.18)]), symbol: "lizard.fill", """
        Dinosaurs ruled the land, pterosaurs the air and marine reptiles the seas, while small mammals scurried underfoot. Pangaea broke apart, flowers and bees appeared, and then an asteroid ended it all in a day.
        """),
      c(15, "The age of mammals, to the apes", Color(red: 0.85, green: 0.65, blue: 0.35), .events([Color(red: 0.3, green: 0.3, blue: 0.15), Color(red: 0.6, green: 0.5, blue: 0.25)]), symbol: "hare.fill", """
        With the dinosaurs gone, mammals and birds radiated into every niche: bats took to the air, whales returned to the sea, and primates took to the trees. The planet cooled, ice gathered at the poles, and our branch split from the chimpanzees'.
        """),
      c(16, "Hominins", Color(red: 0.9, green: 0.55, blue: 0.3), .events([Color(red: 0.4, green: 0.25, blue: 0.12), Color(red: 0.75, green: 0.55, blue: 0.3)]), symbol: "figure.walk", """
        Our ancestors stood up, made stone tools and tamed fire. Homo erectus walked out of Africa as ice ages came and went, and brains kept growing.
        """),
      c(17, "Homo sapiens and the late Stone Age", Color(red: 0.8, green: 0.45, blue: 0.35), .events([Color(red: 0.25, green: 0.15, blue: 0.1), Color(red: 0.55, green: 0.35, blue: 0.22)]), symbol: "flame.fill", charts: true, """
        Our species appeared in Africa, then spread across the whole planet by foot and boat, painting caves, carving figurines and taming dogs. Every other kind of human vanished. (When full language arose is the biggest gap in the record: anywhere from ~50,000 to over 500,000 years ago.)
        """),
      c(18, "Farming and the first metal", Color(red: 0.9, green: 0.75, blue: 0.3), .events([Color(red: 0.35, green: 0.3, blue: 0.12), Color(red: 0.7, green: 0.6, blue: 0.25)]), symbol: "leaf.fill", charts: true, """
        As the Ice Age ended, people in at least seven to eleven places began farming. Villages became towns and the first cities; copper and gold were worked, the wheel rolled, and writing began as bookkeeping.
        """),
      c(19, "The Bronze Age", Color(red: 0.8, green: 0.55, blue: 0.3), .events([Color(red: 0.4, green: 0.3, blue: 0.18), Color(red: 0.75, green: 0.62, blue: 0.4)]), symbol: "building.columns.fill", charts: true, """
        Bronze, writing and kings: Egypt, Mesopotamia, the Indus and China built states, pyramids, law codes and empires on trade networks spanning continents, until drought and raids brought much of it crashing down.
        """),
      c(20, "Iron Age and classical antiquity", Color(red: 0.6, green: 0.6, blue: 0.7), .events([Color(red: 0.2, green: 0.22, blue: 0.3), Color(red: 0.5, green: 0.52, blue: 0.6)]), symbol: "building.columns.fill", charts: true, """
        Cheap iron, alphabets and coins spread widely. Philosophers and prophets asked new questions, and great empires rose from Rome to Han China, linked by the Silk Roads.
        """),
      c(21, "Middle Ages to the early modern world", Color(red: 0.75, green: 0.6, blue: 0.4), .events([Color(red: 0.3, green: 0.24, blue: 0.16), Color(red: 0.62, green: 0.52, blue: 0.36)]), symbol: "book.closed.fill", charts: true, """
        Numerals with zero, printing, gunpowder and the compass spread; plagues and the Mongols swept across Eurasia. Then ships joined the world's four zones into one, with devastating consequences, and science began.
        """),
      c(22, "The industrial revolution", Color(red: 0.88, green: 0.58, blue: 0.35), .events([Color(red: 0.16, green: 0.1, blue: 0.06), Color(red: 0.42, green: 0.3, blue: 0.2)]), symbol: "gearshape.2.fill", charts: true, """
        Coal and steam unlocked hundreds of millions of years of stored sunlight. Factories, railways and revolutions remade the world; the telegraph let news outrun the fastest horse, and Maxwell showed that light is electricity and magnetism. Out of the steam engine came thermodynamics: energy is never lost, and entropy only grows. Darwin showed how life builds order anyway, and Samuel Butler wondered whether machines would do the same.
        """),
      c(23, "Flight, war and the atom", Color(red: 0.45, green: 0.6, blue: 0.95), .events([Color(red: 0.03, green: 0.05, blue: 0.15), Color(red: 0.12, green: 0.15, blue: 0.35)]), symbol: "airplane", charts: true, """
        We learned to fly, to make fertilizer out of air and to cure infections with mold, and found that the universe is expanding. Two world wars and a pandemic killed on a scale never seen before; then we split the atom, dated the Earth and put a satellite in orbit. Schrödinger asked how life keeps its order, and Shannon measured information in bits.
        """),
      c(24, computerAge, Color(red: 0.7, green: 0.5, blue: 1), .events([Color(red: 0.08, green: 0.04, blue: 0.16), Color(red: 0.25, green: 0.15, blue: 0.4)]), symbol: "cpu", charts: true, """
        Transistors shrank onto chips of silicon, doubling and doubling again. Computers learned to be shared, with daemons (named for Maxwell's demon) working in the background. Crops fed billions more, we walked on the Moon, eradicated smallpox, wired up the planet and, finally, built the web.
        """),
      Chapter(title: "Not recorded", color: .clear, scene: .gap, fixedLength: 3),
      Chapter(title: "Opticon is set up", color: .accentColor, scene: .today, fixedLength: 5),
    ]
  }()

  static let starts: [Double] = {
    var out: [Double] = [], at = 0.0
    for c in chapters { out.append(at); at += c.length }
    return out
  }()
  static var end: Double { starts.last! + chapters.last!.length }
  /// Where the welcome card is: setup finishes here, and scrolling back from the first frame starts here.
  static var epoch: Double { starts.last! + 2.5 }
  static var epochStart: Double { starts.last! }
  static var lastHistoryChapter: Int { chapters.count - 3 }

  /// The chapter at `p`, and how far through it (0...1).
  static func locate(_ p: Double) -> (index: Int, u: Double) {
    let i = max(0, (starts.lastIndex { $0 <= p }) ?? 0)
    return (i, min(1, max(0, (p - starts[i]) / chapters[i].length)))
  }

  /// The event at `p` within chapter `i`, and how far through it (0...1).
  static func event(in i: Int, at p: Double) -> (index: Int, u: Double) {
    let events = chapters[i].events
    guard !events.isEmpty else { return (0, 0) }
    var at = starts[i]
    for (k, e) in events.enumerated() {
      let len = e.weight * unit
      if p < at + len || k == events.count - 1 { return (k, min(1, max(0, (p - at) / len))) }
      at += len
    }
    return (events.count - 1, 1)
  }

  /// The event after event `k` of chapter `i` (nil after the last one).
  private static func next(_ i: Int, _ k: Int) -> CosmicEvent? {
    if k + 1 < chapters[i].events.count { return chapters[i].events[k + 1] }
    var j = i + 1
    while j < chapters.count { if let e = chapters[j].events.first { return e }; j += 1 }
    return nil
  }

  /// When the recorded history's last event ends and the gap begins (years ago).
  static var historyEndAgo: Double { 2026 - 1996 }

  /// Seconds after the Big Bang at `p`: between one event and the next, on a log scale of time
  /// since the Big Bang for the earliest ones and of years ago for the rest.
  static func time(at p: Double) -> Double {
    let (i, u) = locate(p)
    switch chapters[i].scene {
    case .today: return ageSeconds
    case .gap: return ageSeconds - historyEndAgo * (1 - u) * yr
    default: break
    }
    let (k, lu) = event(in: i, at: p)
    let e0 = chapters[i].events[k]
    if let e1 = next(i, k) {
      if e0.after != nil, e1.after != nil {
        let a = e0.t, b = e1.t
        if a <= 0 { return b * lu }
        return exp(log(a) + (log(b) - log(a)) * lu)
      }
      let a = max(e0.ago, 1e-9), b = max(e1.ago, 1e-9)
      return ageSeconds - exp(log(a) + (log(b) - log(a)) * lu) * yr
    }
    let a = e0.ago, b = historyEndAgo
    return ageSeconds - exp(log(a) + (log(b) - log(a)) * lu) * yr
  }

  static func yearsAgo(at p: Double) -> Double { max(0, ageYears - time(at: p) / yr) }

  /// The prologue position of chapter `i`'s event `k`, `lu` of the way through it.
  static func position(chapter i: Int, event k: Int, lu: Double) -> Double {
    let events = chapters[i].events
    guard events.indices.contains(k) else { return starts[i] }
    let before = events[..<k].reduce(0) { $0 + $1.weight } * unit
    return starts[i] + before + lu * events[k].weight * unit
  }

  /// How visible the welcome card is at `p` (it comes in at the start of the last stop).
  static func cardOpacity(_ p: Double) -> Double { smooth(p, epochStart - 0.6, epochStart + 0.8) }

  // MARK: Text

  private static let grouped: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.maximumFractionDigits = 0
    return f
  }()

  /// How long after this event the next one comes ("140,000 years", "3 minutes"), so the stretch each
  /// step covers shows. nil for the last event, and where two events share a date (the gap between them
  /// only keeps them in order).
  static func untilNext(chapter i: Int, event k: Int) -> String? {
    let events = chapters[i].events
    guard events.indices.contains(k) else { return nil }
    let next = k + 1 < events.count ? events[k + 1] : (i + 1 <= lastHistoryChapter ? chapters[i + 1].events.first : nil)
    guard let next else { return nil }
    let gap = next.t - events[k].t  // seconds
    guard gap > 0 else { return nil }
    let age = max(1, ageSeconds - events[k].t)
    if events[k].t > yr, gap / age < 0.0005 { return nil }
    func round2(_ x: Double) -> Double {
      guard x > 0 else { return 0 }
      let m = pow(10, floor(log10(x)) - 1)
      return (x / m).rounded() * m
    }
    func plural(_ x: Double, _ unit: String) -> String { "\(group(x)) \(unit)\(x == 1 ? "" : "s")" }
    if gap < 1e-6 { return "far less than a millionth of a second" }
    if gap < 1 { return "less than a second" }
    if gap < 90 { return plural(gap.rounded(), "second") }
    if gap < 5400 { return plural((gap / 60).rounded(), "minute") }
    let years = gap / yr
    if years < 0.95 { return plural(max(1, (gap / 86_400).rounded()), "day") }
    if years < 1000 { return plural(max(1, years.rounded()), "year") }
    if years < 1e6 { return "\(group(round2(years))) years" }
    if years < 1e9 { let m = round2(years / 1e6); return "\(m == m.rounded() ? group(m) : String(format: "%.1f", m)) million years" }
    return String(format: "%.1f billion years", years / 1e9)
  }

  static let computerAge = "The computer age"
  /// The chapter the Earth forms in: before it, the desktop has no apps yet, only dialogs.
  static let firstEarthChapter = 10
  /// The Sun as the battery, at prologue position `p`: the share of its roughly 10-billion-year
  /// hydrogen-burning life still ahead (it lit about 4.6 billion years ago: 54% today), and how long
  /// that is. nil before the Sun.
  static func sunBattery(at p: Double) -> (percent: Int, left: String)? {
    let born = 4.6e9, life = 10e9
    let ago = yearsAgo(at: p)
    guard ago <= born else { return nil }
    let remaining = life - (born - ago)
    return (Int((remaining / life * 100).rounded()), String(format: "%.1f billion years until empty", remaining / 1e9))
  }
  /// "2,300", "1.2 million", "134 billion".
  static func count(_ x: Double) -> String {
    func short(_ v: Double, _ unit: String) -> String { (v >= 100 ? String(format: "%.0f", v) : String(format: "%.1f", v).replacingOccurrences(of: ".0", with: "")) + " " + unit }
    return x >= 1e9 ? short(x / 1e9, "billion") : x >= 1e6 ? short(x / 1e6, "million") : group(x)
  }

  static func group(_ x: Double) -> String { grouped.string(from: NSNumber(value: x)) ?? "\(Int(x))" }

  /// "13,787,000,000 BC", "3300 BC", "1492", or the date of the first recording at the last stop.
  static func yearText(at p: Double, epochDate: Date) -> String {
    let (i, _) = locate(p)
    if i == chapters.count - 1 {
      let f = DateFormatter()
      f.dateFormat = "MMMM d, yyyy"
      return f.string(from: epochDate)
    }
    let ago = yearsAgo(at: p)
    let year = 2026 - ago
    if year >= 1 { return "\(Int(year))" }
    let bc = 1 - year
    let rounded = ago >= 1e9 ? (bc / 1e6).rounded() * 1e6 : ago >= 1e5 ? (bc / 1000).rounded() * 1000 : ago >= 1e4 ? (bc / 100).rounded() * 100 : bc.rounded()
    return "\(group(rounded)) BC"
  }

  static func superscript(_ n: Int) -> String {
    let map: [Character: String] = ["-": "⁻", "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
    return String(n).map { map[$0] ?? String($0) }.joined()
  }

  /// "10⁻³⁶ seconds after the Big Bang", "66 million years ago", …
  static func elapsedText(at p: Double) -> String {
    let (i, _) = locate(p)
    if i == chapters.count - 1 { return "The beginning of your recordings" }
    let t = time(at: p)
    if t < 1e9 * yr { return duration(t, short: false) + " after the Big Bang" }
    return agoText(yearsAgo(at: p))
  }

  static func agoText(_ ago: Double) -> String {
    if ago >= 1e9 { return String(format: "%.2f billion years ago", ago / 1e9) }
    if ago >= 1e7 { return "\(group(ago / 1e6)) million years ago" }
    if ago >= 1e6 { return String(format: "%.1f million years ago", ago / 1e6) }
    if ago >= 1e4 { return "\(group((ago / 100).rounded() * 100)) years ago" }
    return "\(group(ago.rounded())) years ago"
  }

  /// The menu bar clock: "t + 10⁻³⁶ s", "t + 380,000 yr", "66 Ma", "1492", …
  static func clock(at p: Double) -> String {
    let t = time(at: p)
    if t < 1e9 * yr { return "t + " + duration(t, short: true) }
    let ago = yearsAgo(at: p)
    if ago >= 1e9 { return String(format: "%.2f Ga", ago / 1e9) }
    if ago >= 1e6 { return String(format: "%.1f Ma", ago / 1e6) }
    if ago >= 1e4 { return "\(group(ago / 1000)) ka" }
    return yearText(at: p, epochDate: Date())
  }

  /// A short label for where a chapter starts on the timeline: "1 µs", "3 min", "4.6 Ga", "1760", …
  static func mark(_ i: Int) -> String {
    guard let e = chapters[i].events.first else { return "" }
    if i == 0 { return "Big Bang" }
    if let a = e.after { return duration(a, short: true) }
    if e.ago >= 1e9 { return String(format: "%.1f Ga", e.ago / 1e9) }
    if e.ago >= 1e6 { return "\(group(e.ago / 1e6)) Ma" }
    if e.ago >= 1e4 { return "\(group(e.ago / 1000)) ka" }
    let year = 2026 - e.ago
    return year < 1 ? "\(group(1 - year)) BC" : "\(Int(year))"
  }

  private static func plural(_ n: Double, _ unit: String) -> String {
    let s = group(n)
    return s == "1" ? "1 \(unit)" : "\(s) \(unit)s"
  }

  /// Seconds after the Big Bang, written out ("10⁻³⁶ seconds", "3 minutes", "2.24 billion years")
  /// or short ("10⁻³⁶ s", "3 min", "2.24 Gyr").
  static func duration(_ t: Double, short: Bool) -> String {
    if t <= 0 { return short ? "0 s" : "0 seconds" }
    if t < 1e-3 {
      let exp = superscript(Int(floor(log10(max(t, 1e-45)))))
      return short ? "10\(exp) s" : "10\(exp) seconds"
    }
    if t < 1 { return short ? "\(group(t * 1000)) ms" : plural((t * 1000).rounded(), "millisecond") }
    if t < 120 { return short ? "\(group(t)) s" : plural(t.rounded(), "second") }
    if t < 7200 { return short ? "\(group(t / 60)) min" : plural((t / 60).rounded(), "minute") }
    let y = t / yr
    if y < 1e6 { return short ? "\(group(y)) yr" : plural(y.rounded(), "year") }
    if y < 1e9 { return short ? "\(group(y / 1e6)) Myr" : "\(group(y / 1e6)) million years" }
    return String(format: short ? "%.2f Gyr" : "%.2f billion years", y / 1e9)
  }

  /// The free-energy rate density of the most complex system around `ago` years ago (nil before stars).
  static func negentropy(ago: Double) -> (system: String, phi: Double)? {
    CosmicHistory.negentropy.last { $0.ago >= ago }.map { ($0.system, $0.phi) }
  }

  /// "2", "20,000", "1.6 × 10⁶"
  static func phiText(_ phi: Double) -> String {
    if phi >= 1e6 {
      let e = Int(floor(log10(phi)))
      return String(format: "%.1f × 10", phi / pow(10, Double(e))) + superscript(e)
    }
    return group(phi)
  }

  /// Short label for an event's window: its text up to the first colon, semicolon or parenthesis.
  static func label(_ e: CosmicEvent) -> String {
    var s = e.text
    for sep in [":", ";", " (", ", "] { if let r = s.range(of: sep) { s = String(s[..<r.lowerBound]) } }
    return s.count > 44 ? String(s.prefix(42)) + "…" : s
  }

  /// An icon for an event's window, from what it's about.
  static func symbol(_ e: CosmicEvent, fallback: String) -> String {
    let words = Set(e.text.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty })
    let text = e.text.lowercased()
    func any(_ w: [String]) -> Bool { w.contains { words.contains($0) } }
    func has(_ w: [String]) -> Bool { w.contains { text.contains($0) } }
    switch e.effect {
    case .extinction: return has(["plague", "death", "influenza", "disease"]) ? "cross.case.fill" : "flame.fill"
    case .ice: return "snowflake"
    case .impact: return "sparkle"
    default: break
    }
    if has(["war"]) && any(["war"]) { return "shield.fill" }
    if has(["nuclear"]) { return "atom" }
    if has(["web", "arpanet", "internet"]) { return "network" }
    if has(["transistor"]) { return "cpu" }
    if has(["moon landing", "sputnik"]) { return "moon.stars.fill" }
    if has(["flight", "wright"]) && !has(["bat"]) { return "airplane" }
    if has(["telegraph", "telephone"]) { return "phone.fill" }
    if has(["steam", "industrial", "oil well", "coal"]) && !has(["forests"]) { return "gearshape.2.fill" }
    if has(["penicillin", "smallpox", "plague", "pandemic"]) { return "cross.case.fill" }
    if has(["telescope", "copernicus", "galileo", "hubble", "newton", "relativity", "cosmic microwave", "patterson"]) { return "sparkles" }
    if has(["population"]) { return "person.3.fill" }
    if has(["printing", "movable type", "printed"]) { return "book.fill" }
    if has(["writing", "cuneiform", "hieroglyph", "alphabet", "oracle-bone"]) { return "scroll.fill" }
    if has(["law code", "code of"]) { return "scroll.fill" }
    if has(["numerals", "mathematics", "algebra"]) { return "function" }
    if has(["coins"]) { return "dollarsign.circle.fill" }
    if has(["islam", "christianity", "reformation", "axial", "buddhism", "enlightenment"]) { return "sun.max.fill" }
    if has(["empire", "dynasty", "unified", "unifies", "conquest", "revolution", "democracy", "independence"]) { return "crown.fill" }
    if has(["voyag", "seafar", "fleet", "expedition", "boat", "by sea", "reaches", "settle", "polynesian", "norse", "columbus"]) { return "sailboat.fill" }
    if has(["city", "town", "village", "jericho", "pyramid", "stonehenge", "göbekli", "rome"]) { return "building.2.fill" }
    if has(["olympic"]) { return "figure.run" }
    if has(["silk road", "trade", "slave"]) { return "arrow.left.arrow.right" }
    if has(["copper", "bronze", "iron", "metal", "gold"]) { return "hammer.fill" }
    if has(["wheel", "chariot", "horse"]) { return "circle.dashed" }
    if has(["pottery"]) { return "cup.and.saucer.fill" }
    if has(["painting", "art", "figurines", "ornament", "beads", "ochre"]) { return "paintbrush.fill" }
    if has(["clothing"]) { return "tshirt.fill" }
    if has(["dogs"]) { return "pawprint.fill" }
    if has(["fire", "cooking", "supereruption", "volcanism", "eruptions", "traps"]) { return "flame.fill" }
    if has(["tools", "handaxe", "arrowhead", "blades"]) { return "hammer.fill" }
    if has(["footprints", "trackways", "bipedal", "dispersal", "spread", "leaves africa", "outside africa"]) { return "figure.walk" }
    if has(["fish", "vertebrates", "fishapod"]) { return "fish.fill" }
    if has(["bird", "archaeopteryx"]) { return "bird.fill" }
    if any(["dinosaurs", "reptiles", "ichthyosaurs", "pterosaurs", "tetrapods", "amniotes", "synapsids", "tyrannosaurus", "sauropods", "tiktaalik"]) { return "lizard.fill" }
    if any(["insects", "ants", "bees", "millipede", "trilobites", "griffinflies"]) { return "ant.fill" }
    if any(["mammals", "mammaliaforms", "whales", "bats", "primates", "apes", "gorillas", "orangutans", "gibbons", "chimpanzee", "proconsul", "purgatorius", "megafauna"]) { return "hare.fill" }
    if has(["homo", "hominin", "australopithecus", "ardipithecus", "sahelanthropus", "orrorin", "paranthropus", "neanderthal", "humans", "lineage"]) { return "figure.stand" }
    if has(["plant", "forest", "alga", "flower", "grass", "cereal", "wheat", "rice", "maize", "farming", "crop", "fertilizer", "domesticated", "chloroplast", "photosynthesis"]) { return "leaf.fill" }
    if has(["fungi"]) { return "allergens" }
    if has(["oxygen", "ozone", "atmosphere", "greenhouse"]) { return "wind" }
    if has(["ocean", "water"]) { return "drop.fill" }
    if has(["continent", "pangaea", "rodinia", "columbia", "tectonics", "isthmus", "himalaya", "rocks", "crust", "mineral", "core"]) { return "mountain.2.fill" }
    if has(["warming", "interglacial", "holocene", "climate"]) { return "thermometer.sun.fill" }
    if has(["cell", "bacteri", "archae", "luca", "life", "eukaryote", "mitochond", "stromatolite", "fossils", "sex", "skeletons", "biota", "animals", "sponges", "nitrogen"]) { return "circle.hexagongrid.fill" }
    return fallback
  }
}

/// 0 below `a`, 1 above `b`, eased in between.
func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double {
  let t = min(max((x - a) / (b - a), 0), 1)
  return t * t * (3 - 2 * t)
}

/// A stable pseudo-random number in 0..<1 for (i, salt), so scenes look the same every time.
private func rnd(_ i: Int, _ salt: Int) -> Double {
  var z = UInt64(bitPattern: Int64(i &* 7919 &+ salt &* 104_729 &+ 12345)) &+ 0x9E37_79B9_7F4A_7C15
  z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
  z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
  z ^= z >> 31
  return Double(z >> 11) / Double(1 << 53)
}

private func mix(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
  CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
}

private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

// MARK: - A scene: a desktop at one moment

private enum WinContent {
  case symbol(String, String?, Color)
  case particle(String, Color)
  case star(Color)
  case galaxy(Double)
  /// A dwarf galaxy: a small, armless clump of stars (its seed).
  case dwarfGalaxy(Double)
  case cloud(Double)
  case sun
  case planet(Color)
  case elements
  case periodic(Int)
  case text(String, String)
  case darkMatter
  /// Chapter, event in it, and how far through that event.
  case notes(Int, Int, Double)
  /// Prologue position.
  case monitor(Double)
  case chart(ChartKind, Double)
  /// Symbol, label, accent.
  case event(String, String, Color)
  /// Cooled (0 molten … 1 crust), oceans (0…1).
  case earth(Double, Double)
  /// Chapter, event, how far through it.
  /// What the app shows, how far through its event, and what it showed before (to crossfade from).
  case artifact(Artifact, Double, Artifact?)
  /// The Earth and Moon chapter's globe, `u` of the way through it.
  case earthBirth(Double)
  /// Microbial Earth's Weather window: event, how far through it.
  case weather11(Int, Double)
  case map(Int, Int, Double)
  case gadget(Int, Int, Double)
  /// A dialog of the early universe, and how far through its event.
  case dialog(EarlyDialog, Double)
  /// The Setup Assistant: chapter, event, how far through it.
  case setup(Int, Int, Double)
}

enum ChartKind { case population, mammals, elements, climate, compute }

private extension Win {
  var onTop: Bool { paper || topmost }
}

private struct Win: Identifiable {
  let id: String
  var title: String
  var center: CGPoint
  var size: CGSize
  var content: WinContent
  var opacity = 1.0
  var scale = 1.0
  var glow: Color?
  var dashed = false
  /// A light, paper-like window (the notepad).
  var paper = false
  /// Drawn over fog, flashes and frost (the notepad, monitor and charts).
  var topmost = false
  /// Not a window at all: something sitting on the desktop (Rover), drawn without a frame or title bar.
  var bare = false
}

private struct Note {
  let title: String
  let body: String
  let symbol: String
  let shown: Double
}

private struct SceneFrame {
  var black = 1.0
  var plasma = 0.0
  var cmb = 0.0
  var stars = 0.0
  var today = 0.0
  var windows: [Win] = []
  var bang: Double?
  /// The start-up screen before the Big Bang (how far through that chapter).
  var bios: Double?
  var fog = 0.0
  var photons: Double?
  var bubbles: [(CGPoint, CGFloat)] = []
  var bubbleFog = 0.0
  var rings: [(CGPoint, CGFloat, Double)] = []
  var flash = 0.0
  var menu = 1.0
  var app = "Universe"
  var cursor: CGPoint?
  var waitCursor = false
  var note: Note?
  /// A wallpaper gradient (top-left to bottom-right) and a big faint emblem on it.
  var gradient: [Color]?
  var gradientAlpha = 1.0
  /// A desktop picture for the era (in Resources/Prologue).
  var wallpaper: String?
  /// The desktop picture before this one, and how far it has given way (0…1): for a chapter that
  /// carries on the desk of the one before, where only the picture changes.
  var wallpaperBefore: String?
  var wallpaperMix = 1.0
  /// Windows of the app in use: drawn above everything else on the desk, the globe included.
  var front: Set<String> = []
  var emblem: String?
  /// Frost over everything (ice ages), a red flash (extinctions), an incoming asteroid (0...1).
  var frost = 0.0
  var redFlash = 0.0
  var impact: Double?
}

/// Where things go: normalized coordinates within the part of the screen clear of the menu bar
/// and the timeline.
private struct Stage {
  let size: CGSize
  static let notesWidth: CGFloat = 340
  var area: CGRect { CGRect(x: 40, y: 56, width: max(200, size.width - 80 - Self.notesWidth - 24), height: max(100, size.height - 56 - 170)) }
  private var column: CGFloat { size.width - Self.notesWidth - 28 }
  /// The Negentropy Monitor, top right.
  var monitor: CGRect { CGRect(x: column, y: 50, width: Self.notesWidth, height: 104) }
  static let chartHeight: CGFloat = 128
  /// The notepad: down the right side, under the monitor (leaving room for `charts` charts below).
  func notes(charts: Int, tracker: Bool = false) -> CGRect {
    let top = monitor.maxY + 10
    let bottom = area.maxY - CGFloat(charts) * (Self.chartHeight + 10) - (tracker ? Self.trackerHeight + 10 : 0)
    return CGRect(x: column, y: top, width: Self.notesWidth, height: max(160, bottom - top))
  }
  /// The diorama (left), its map (top right of the scene) and gadget (below the map).
  var world: CGRect { CGRect(x: area.minX, y: area.minY + 4, width: area.width * 0.64, height: area.height * 0.94) }
  var map: CGRect { CGRect(x: area.minX + area.width * 0.67, y: area.minY + 4, width: area.width * 0.33, height: area.height * 0.44) }
  var gadget: CGRect { CGRect(x: area.minX + area.width * 0.67, y: map.maxY + 14, width: area.width * 0.33, height: area.height * 0.26) }
  /// The climate gadget: always just under the globe, so it never moves.
  var climate: CGRect { gadget }
  /// A chapter's own gadget (the family tree) when the climate one is showing: below it.
  var lowerGadget: CGRect {
    let y = gadget.maxY + 12
    return CGRect(x: gadget.minX, y: y, width: gadget.width, height: min(gadget.height, area.maxY - y))
  }
  var population: CGRect { CGRect(x: column, y: area.maxY - 2 * Self.chartHeight - 10, width: Self.notesWidth, height: Self.chartHeight) }
  var mammals: CGRect { CGRect(x: column, y: area.maxY - Self.chartHeight, width: Self.notesWidth, height: Self.chartHeight) }
  static let trackerHeight: CGFloat = 92
  /// The compute tracker (the computer age): a strip just above the world population.
  var compute: CGRect { CGRect(x: column, y: population.minY - 10 - Self.trackerHeight, width: Self.notesWidth, height: Self.trackerHeight) }
  /// Where a dialog comes up: the middle of the scene, a little above center (as dialogs sit on a Mac).
  var popup: CGPoint { CGPoint(x: area.midX, y: area.minY + area.height * 0.44) }
  func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: area.minX + x * area.width, y: area.minY + y * area.height) }
  var center: CGPoint { p(0.5, 0.5) }
}

private enum Scenes {
  /// Chapter `i` at `u` of the way through (prologue position `p`), with the notepad, the
  /// Negentropy Monitor and, in the human era, the charts down the right side.
  static func frame(_ i: Int, _ u: Double, _ p: Double, _ s: Stage) -> SceneFrame {
    let chapter = CosmicPrologue.chapters[i]
    var f = scene(i, u, p, s)
    // Before there's an Earth, where the story is told by dialogs: what would slide in as a notification
    // comes up as one of those instead, in the middle of the scene. (Later chapters keep their
    // notifications.)
    if i < CosmicPrologue.firstEarthChapter, !SetupAssistant.chapters.contains(i), let n = f.note {
      let d = EarlyDialog(note: n.title, symbol: n.symbol, tint: NoteBanner.colors(n.title)[0], text: n.body)
      f.windows.append(Win(id: "note-\(n.title)", title: d.app, center: s.popup, size: d.size, content: .dialog(d, 1),
                           opacity: n.shown, scale: 0.94 + 0.06 * n.shown, topmost: true))
      f.note = nil
    }
    // Not during the Big Bang itself (just the dot in the dark), nor on the welcome card.
    guard i > 0, !chapter.events.isEmpty else { return f }
    let (k, lu) = CosmicPrologue.event(in: i, at: p)
    // Mammal biomass from the age of mammals on; world population too in the human era.
    let mammals = i >= 15 && i <= CosmicPrologue.lastHistoryChapter
    // Compute, in the computer age: how many transistors fit on one chip.
    let compute = chapter.title == CosmicPrologue.computerAge
    var r = s.notes(charts: (chapter.charts ? 1 : 0) + (mammals ? 1 : 0), tracker: compute)
    // As tall as what's written, no taller (easing to the new height as the next event comes in).
    let fit = { (e: Int) in min(r.height, NotesContent.height(chapter: i, current: e, width: r.width) + 22) }
    let h = k == 0 ? fit(0) : fit(k - 1) + (fit(k) - fit(k - 1)) * smooth(lu, 0, 0.12)
    r.size.height = h
    f.windows.append(Win(id: "notes", title: "Notes", center: CGPoint(x: r.midX, y: r.midY), size: r.size,
                         content: .notes(i, k, lu), paper: true))
    // The early universe's dialogs: at the bottom of the scene, over whatever is going on in it.
    if let d = EarlyDialog.table[i]?[k] {
      let open = smooth(lu, d.at, d.at + 0.08) * (1 - smooth(lu, 0.9, 0.98))
      let size = d.size
      f.windows.append(Win(id: "dialog-\(i)-\(k)", title: d.app, center: s.popup,
                           size: size, content: .dialog(d, lu), opacity: open, scale: 0.94 + 0.06 * open, topmost: true))
    }
    let m = s.monitor
    f.windows.append(Win(id: "monitor", title: "Negentropy Monitor", center: CGPoint(x: m.midX, y: m.midY), size: m.size,
                         content: .monitor(p), topmost: true))
    let ago = CosmicPrologue.yearsAgo(at: p)
    if chapter.charts {
      f.windows.append(Win(id: "population", title: "World Population", center: CGPoint(x: s.population.midX, y: s.population.midY),
                           size: s.population.size, content: .chart(.population, ago), topmost: true))
    }
    if compute {
      f.windows.append(Win(id: "compute", title: "Moore Progress", center: CGPoint(x: s.compute.midX, y: s.compute.midY),
                           size: s.compute.size, content: .chart(.compute, ago), topmost: true))
    }
    if mammals {
      f.windows.append(Win(id: "mammals", title: "Mammals by Weight", center: CGPoint(x: s.mammals.midX, y: s.mammals.midY),
                           size: s.mammals.size, content: .chart(.mammals, ago), topmost: true))
    }
    return f
  }

  static func scene(_ i: Int, _ u: Double, _ p: Double, _ s: Stage) -> SceneFrame {
    var f = backdrop(i, u, p, s)
    if SetupAssistant.chapters.contains(i) { setup(&f, i, u, p, s) }
    return f
  }

  /// From the first instant until there's an Earth, the screen is a Setup Assistant: one window in
  /// the middle, a page per event, over what the universe looked like then (the glow, the fog, the
  /// dark, the stars). The pointer clicks through it.
  static func setup(_ f: inout SceneFrame, _ i: Int, _ u: Double, _ p: Double, _ s: Stage) {
    f.windows = []
    f.rings = []
    f.note = nil
    f.waitCursor = false
    f.app = "Setup Assistant"
    let (k, lu) = CosmicPrologue.event(in: i, at: p)
    let size = SetupAssistant.size
    // In the middle of the screen (not of the space left of the notepad), as small as it must be to
    // stay clear of the notepad on one side and the timeline below.
    let c = CGPoint(x: s.size.width / 2, y: s.size.height / 2)
    let scale = min(1, 2 * (s.area.maxX - 8 - c.x) / size.width, 2 * min(c.y - s.area.minY, s.area.maxY - c.y) / size.height)
    let first = i == SetupAssistant.chapters.lowerBound, last = i == SetupAssistant.chapters.upperBound
    let open = (first ? smooth(u, 0, 0.04) : 1) * (last ? 1 - smooth(u, 0.975, 1) : 1)
    f.windows.append(Win(id: "setup", title: "Setup Assistant", center: c, size: size, content: .setup(i, k, lu),
                         opacity: open, scale: scale * (0.96 + 0.04 * open), topmost: true, bare: true))
    // The photo JWST shares (a deep field: thousands of galaxies, the earliest among them) becomes the
    // picture behind everything once it has arrived, and stays until the Setup Assistant is done.
    if i > 6 || (i == 6 && k >= 1) {
      f.wallpaper = "wall-jwst"
      f.gradientAlpha = i == 6 ? smooth(lu, 0.3, 0.55) : 1
    }
    // (Anything else that comes up in these chapters is a notification, sliding in at the top right.)
    if let n = Artifacts.notifications[i]?[k] {
      f.note = Note(title: n.0, body: n.2, symbol: n.1, shown: smooth(lu, 0.08, 0.2) * (1 - smooth(lu, 0.85, 0.97)))
    }
    let (page, t) = SetupAssistant.at(i, k, lu)
    let at = SetupAssistant.cursor(page, t)
    f.cursor = CGPoint(x: c.x + (at.x - size.width / 2) * scale, y: c.y + (at.y - size.height / 2) * scale)
  }

  /// What's behind the windows in chapter `i` (and, in the chapters that aren't the Setup Assistant's,
  /// the windows too).
  static func backdrop(_ i: Int, _ u: Double, _ p: Double, _ s: Stage) -> SceneFrame {
    switch CosmicPrologue.chapters[i].scene {
    case .bigBang: return bigBang(u, s)
    case .firstSecond: return firstSecond(u, s)
    case .nucleosynthesis: return nucleosynthesis(u, s)
    case .recombination: return recombination(u, s)
    case .darkAges: return darkAges(u, s)
    case .firstStars: return firstStars(u, s)
    case .reionization: return reionization(u, s)
    case .milkyWay: return milkyWay(u, s)
    case .recycling: return recycling(u, s)
    case .sun: return sun(u, s)
    case .earth: return earth(i, u, p, s)
    case .events: return diorama(i, p, s)
    case .gap, .today: return today(s)
    }
  }

  // 1. The forces split apart, space inflates, matter and antimatter annihilate, and quarks bind.
  static func firstSecond(_ u: Double, _ s: Stage) -> SceneFrame {
    // Events by share of the chapter: forces, inflation, antimatter (1.2 each), quarks (2.4).
    let forcesEnd = 0.2, inflationEnd = 0.4, antimatterEnd = 0.6
    if u >= antimatterEnd { return hadrons((u - antimatterEnd) / (1 - antimatterEnd), s) }
    var f = SceneFrame()
    f.plasma = 0.7 + 0.3 * smooth(u, 0.2, 0.4)
    let unified = 1 - smooth(u, 0.03, 0.1)
    f.windows.append(Win(id: "unified", title: "Unified force", center: s.center, size: CGSize(width: 190, height: 110),
                         content: .symbol("1", "one force, for now", .white), opacity: unified, scale: 1 + 0.2 * (1 - unified)))
    let forces: [(String, String, Color)] = [("Gravity", "G", Color(red: 0.7, green: 0.7, blue: 1)), ("Strong force", "S", .red),
                                             ("Weak force", "W", .green), ("Electromagnetism", "EM", .yellow)]
    let split = smooth(u, 0.04, 0.17)
    let inflate = smooth(u, forcesEnd + 0.02, inflationEnd - 0.02)
    for (k, force) in forces.enumerated() {
      let a = Double(k) * .pi / 2 + .pi / 4
      let d = 180 * split
      f.windows.append(Win(id: "force\(k)", title: force.0, center: CGPoint(x: s.center.x + d * cos(a), y: s.center.y + d * sin(a) * 0.7),
                           size: CGSize(width: 150, height: 92), content: .symbol(force.1, nil, force.2),
                           // (Inflation: everything swells, and is gone before it's too big to read.)
                           opacity: split * (1 - smooth(inflate, 0.45, 0.85)), scale: 1 + 2.4 * inflate * inflate))
    }
    // Matter and antimatter pairs meet and vanish in flashes; one in a billion is left over.
    if u >= inflationEnd {
      let lu = (u - inflationEnd) / (antimatterEnd - inflationEnd)
      for k in 0..<6 {
        let row = Double(k / 3), col = Double(k % 3)
        let c = s.p(0.25 + 0.25 * col, 0.3 + 0.4 * row)
        let meet = smooth(lu, 0.05 + 0.08 * Double(k), 0.35 + 0.08 * Double(k))
        let gone = k == 4 ? 0 : smooth(meet, 0.9, 1)
        f.windows.append(Win(id: "m\(k)", title: "matter", center: CGPoint(x: c.x - 90 * (1 - meet), y: c.y), size: CGSize(width: 96, height: 62),
                             content: .particle("q", .orange), opacity: 1 - gone))
        if k != 4 {
          f.windows.append(Win(id: "a\(k)", title: "antimatter", center: CGPoint(x: c.x + 90 * (1 - meet), y: c.y), size: CGSize(width: 96, height: 62),
                               content: .particle("q̄", .purple), opacity: 1 - gone))
        }
        if meet > 0.85 && meet < 1 && k != 4 { f.rings.append((c, CGFloat(20 + 160 * (meet - 0.85) / 0.15), 1 - (meet - 0.85) / 0.15)) }
      }
    }
    return f
  }

  /// A chapter as a little world where each event happens, with a map and maybe a gadget beside it.
  static func diorama(_ i: Int, _ p: Double, _ s: Stage) -> SceneFrame {
    let chapter = CosmicPrologue.chapters[i]
    var f = SceneFrame()
    if case .events(let colors) = chapter.scene { f.gradient = colors }
    f.emblem = chapter.symbol
    let (k, lu) = CosmicPrologue.event(in: i, at: p)
    f.wallpaper = Self.wallpapers[i]
    if Self.carriesOn(i) {
      // The same desk as the chapter before: its windows stay as they are, and only the picture changes.
      let u = (p - CosmicPrologue.starts[i]) / CosmicPrologue.chapters[i].length
      f.wallpaperBefore = Self.wallpapers[i - 1]
      f.wallpaperMix = smooth(u, 0, min(0.15, 1.6 / CosmicPrologue.chapters[i].length))
    }
    if i > 0, CosmicPrologue.chapters[i - 1].isEarth {
      // Straight on from the Earth and Moon (no crossfade): space gives way to this chapter's backdrop.
      let u = (p - CosmicPrologue.starts[i]) / CosmicPrologue.chapters[i].length
      f.gradientAlpha = smooth(u, 0, 0.06)
      f.stars = 0.8 * (1 - f.gradientAlpha)
    }
    addArtifact(&f, i, k, lu, s)
    // The globe and its gadget over the apps sitting idle, under the one in use (which can spread
    // over them).
    var globe: [Win] = []
    if Diorama.hasMap(i) {
      let mr = s.map
      globe.append(Win(id: "map", title: Diorama.geologic(i) ? "Earth" : "World", center: CGPoint(x: mr.midX, y: mr.midY), size: mr.size,
                       content: .map(i, k, lu)))
    }
    if let g = Diorama.gadget(i) {
      let gr = Scenes.hasClimate(i) ? s.lowerGadget : s.gadget
      globe.append(Win(id: "gadget", title: g, center: CGPoint(x: gr.midX, y: gr.midY), size: gr.size, content: .gadget(i, k, lu)))
    }
    // CO₂ and temperature, from when there's a record of them (the Paleozoic) to today.
    if Scenes.hasClimate(i) {
      let cr = s.climate
      globe.append(Win(id: "climate", title: "Climate", center: CGPoint(x: cr.midX, y: cr.midY), size: cr.size,
                       content: .chart(.climate, CosmicPrologue.yearsAgo(at: p))))
    }
    let at = f.windows.firstIndex { f.front.contains($0.id) } ?? f.windows.count
    f.windows.insert(contentsOf: globe, at: at)
    return f
  }

  /// Each era's desktop picture: natural places that fit the time, then steam (Turner's Rain,
  /// Steam and Speed), a city skyline and a silicon wafer.
  static let wallpapers: [Int: String] = [
    11: "wall-microbial", 12: "wall-cells", 13: "wall-paleozoic", 14: "wall-mesozoic", 15: "wall-mammals",
    16: "wall-hominins", 17: "wall-sapiens", 18: "wall-farming", 19: "wall-bronze", 20: "wall-antiquity",
    21: "wall-middle", 22: "wall-industrial", 23: "wall-city", 24: "wall-wafer",
  ]

  /// (The Climate panel, CO₂ and temperature under the globe, isn't shown any more: that space is the
  /// apps' now.)
  static func hasClimate(_ i: Int) -> Bool { false }

  /// Chapters that share one desktop: their windows carry on from one to the next and close
  /// together at the end. (The Earth and Moon runs straight into Microbial Earth.)
  /// And from the Boring Billion on, all of history is one desk: windows stay open across chapter
  /// boundaries (closing only as they go stale, like any other), and just the picture behind changes.
  static let oneDesk = 12...CosmicPrologue.lastHistoryChapter
  static func section(_ i: Int) -> [Int] { i == 10 || i == 11 ? [10, 11] : oneDesk.contains(i) ? Array(oneDesk) : [i] }
  /// Whether chapter `i` keeps the desk of the one before it (so nothing fades out and back in between them).
  static func carriesOn(_ i: Int) -> Bool { i > 0 && section(i).contains(i - 1) && !CosmicPrologue.chapters[i - 1].isEarth }

  /// The chapter whose TeX window (Boltzmann's) stays open into the next one.
  static let carriedFrom = 22
  /// Where that window was in its own chapter (laying that chapter out first, if it hasn't been).
  static func carriedPlace(_ s: Stage) -> CGRect? {
    let key = "\(section(carriedFrom))-\(Int(s.size.width))x\(Int(s.size.height))"
    placeLock.lock()
    var place = placeCache[key]?["latex"]
    let known = placeCache[key] != nil
    placeLock.unlock()
    if !known {
      var scratch = SceneFrame()
      addArtifact(&scratch, carriedFrom, CosmicPrologue.chapters[carriedFrom].events.count - 1, 0.5, s)
      placeLock.lock(); place = placeCache[key]?["latex"]; placeLock.unlock()
    }
    return place
  }

  private static var placeCache: [String: [String: CGRect]] = [:]
  private static let placeLock = NSLock()
  /// Where each of a section's apps goes, worked out once per section and screen size.
  static func places(section: [Int], stage: Stage, _ make: () -> [String: CGRect]) -> [String: CGRect] {
    let key = "\(section)-\(Int(stage.size.width))x\(Int(stage.size.height))"
    placeLock.lock(); defer { placeLock.unlock() }
    if let p = placeCache[key] { return p }
    let p = make()
    placeCache[key] = p
    return p
  }

  /// The section's apps, each in its own window in a fixed, non-overlapping layout (worked out
  /// for the whole section, so nothing moves as apps open): when an event uses an app that's
  /// already open, that window moves on to the new thing rather than opening another. Maps windows
  /// sit side by side along the bottom, so successive journeys stay in view. The cursor goes to the
  /// app being used. All close together at the end of the section. Plus the current event's
  /// notification, and in the early Earth a Weather window that stays open.
  static func addArtifact(_ f: inout SceneFrame, _ i: Int, _ k: Int, _ lu: Double, _ s: Stage) {
    let wr = s.world
    let chapters = section(i)
    let last = chapters.last!
    let closing = i == last && k == CosmicPrologue.chapters[i].events.count - 1 ? smooth(lu, 0.85, 1) : 0
    let start = f.windows.count
    defer {
      if closing > 0 {
        for n in start..<f.windows.count {
          // (Boltzmann's document stays open into the next chapter, where it becomes Shannon's.)
          if i == Self.carriedFrom, f.windows[n].id == "app-latex" { continue }
          f.windows[n].opacity *= 1 - closing
          f.windows[n].scale *= 1 - 0.12 * closing
        }
      }
    }
    typealias Use = (chapter: Int, event: Int, artifact: Artifact)
    // Every use of an app in the section, in order, and which have happened by now.
    let uses: [Use] = chapters.flatMap { c in (Artifacts.table[c] ?? [:]).keys.sorted().map { (c, $0, Artifacts.table[c]![$0]!) } }
      .filter { $0.artifact.app != Artifact.carriedApp }
    // The document carried over from the chapter before: where it was there.
    let carried = i == Self.carriedFrom + 1 ? Self.carriedPlace(s) : nil
    func happened(_ u: Use) -> Bool { u.chapter < i || (u.chapter == i && u.event <= k) }
    let early = chapters == [10, 11]
    let modal: Set<String> = ["trash", "gatekeeper"]  // dramatic one-offs: centered over everything, then gone
    let journeys = uses.filter { $0.artifact.app == "maps" }
    let stripHeight: CGFloat = journeys.isEmpty ? 0 : min(200, wr.height * 0.32)
    let area = CGRect(x: wr.minX, y: wr.minY, width: wr.width, height: wr.height - stripHeight)
    // The apps on screen after the uses up to (chapter c, event e): the four most recently used,
    // in the order they first opened (so windows keep their places). Opening a fifth closes the
    // one used longest ago.
    // Events counted through the section, to tell how long an app has sat unused.
    func ordinal(_ c: Int, _ e: Int) -> Int {
      chapters.filter { $0 < c }.reduce(0) { $0 + CosmicPrologue.chapters[$1].events.count }
        + min(e, CosmicPrologue.chapters[c].events.count - 1)
    }
    // Where the journeys' maps go, along the bottom (see below), by slot.
    let mapSlots: [CGRect] = {
      guard let size = journeys.first?.artifact.size else { return [] }
      let scale = min(1, s.area.width / size.width)
      let w = size.width * scale, h = size.height * scale
      let slots = max(1, min(journeys.count, Int(wr.width / w)))
      let gap = slots > 1 ? (wr.width - CGFloat(slots) * w) / CGFloat(slots - 1) : 0
      return (0..<slots).map { CGRect(x: wr.minX + CGFloat($0) * (w + gap), y: wr.maxY - h, width: w, height: h) }
    }()
    // (The carried document comes to the front, over whatever shares its place, at the event that changes it.)
    // (From then on it covers what's under it, in the chapters after as well.)
    let carriedCover: (rect: CGRect, chapter: Int, event: Int)? = {
      let c = Self.carriedFrom + 1
      guard i >= c, chapters.contains(c), let r = Self.carriedPlace(s),
            let turn = Artifacts.table[c]?.first(where: { $0.value.app == Artifact.carriedApp })?.key else { return nil }
      return (r, c, turn)
    }()
    /// With `places` (each app's spot), a window that has been buried closes: one that's mostly covered by
    /// windows used since it was. It was out of sight anyway, and this way it doesn't come back into view,
    /// showing something from a while ago, when what covered it closes. (It opens again when it's next used.)
    func onScreen(through c: Int, _ e: Int, buried places: [String: CGRect]? = nil) -> [String] {
      let all = uses.filter { $0.chapter < c || ($0.chapter == c && $0.event <= e) }.filter { !modal.contains($0.artifact.app) }
      let done = all.filter { $0.artifact.app != "maps" }
      var lastUse: [String: Int] = [:]
      for (n, u) in done.enumerated() { lastUse[u.artifact.app] = n }
      // (How many other apps have been used since each was.)
      let order = lastUse.values.sorted()
      let newer = lastUse.mapValues { n in order.count - 1 - (order.firstIndex(of: n) ?? 0) }
      if let places {
        func shown(_ app: String, _ size: CGSize) -> CGRect? {
          guard let r = places[app], size.width > 0, size.height > 0 else { return nil }
          let k = min(r.width / size.width, r.height / size.height, 1)
          return CGRect(x: r.midX - size.width * k / 2, y: r.midY - size.height * k / 2, width: size.width * k, height: size.height * k)
        }
        for (app, n) in lastUse {
          let use = done[n]
          guard let mine = shown(app, use.artifact.size),
                let at = all.lastIndex(where: { $0.artifact.app == app }) else { continue }
          var over: [CGRect] = []
          var journey = all[...at].filter { $0.artifact.app == "maps" }.count
          for u in all[(at + 1)...] {
            if u.artifact.app == "maps" {
              if !mapSlots.isEmpty { over.append(mapSlots[journey % mapSlots.count]) }
              journey += 1
            } else if let r = shown(u.artifact.app, u.artifact.size) {
              over.append(r)
            }
          }
          if let cc = carriedCover, (use.chapter, use.event) < (cc.chapter, cc.event), (c, e) >= (cc.chapter, cc.event) { over.append(cc.rect) }
          guard !over.isEmpty else { continue }
          var covered = 0
          let grid = 8
          for a in 0..<grid {
            for b in 0..<grid {
              let pt = CGPoint(x: mine.minX + mine.width * (CGFloat(a) + 0.5) / CGFloat(grid), y: mine.minY + mine.height * (CGFloat(b) + 0.5) / CGFloat(grid))
              if over.contains(where: { $0.contains(pt) }) { covered += 1 }
            }
          }
          if covered * 2 >= grid * grid { lastUse[app] = nil }
        }
      }
      // An app left unused for a few events closes (weather a little later, so comparisons stay
      // side by side), so stale windows don't linger and new ones find room.
      // (Stalest first, and never down to fewer than two, so the desktop doesn't empty out.)
      let now = ordinal(c, e)
      // (Documents stay open, like on a real desk, so the next one can open on top of them.)
      // An app that's coming back soon (the primates' tree, the tool catalogue: used every few events)
      // stays open in between, rather than closing and opening again.
      // (Only one whose two uses are close together: something last used ages ago doesn't come back early.)
      let returning = Set(uses.filter { u in
        guard u.chapter > c || (u.chapter == c && u.event > e), let n = lastUse[u.artifact.app] else { return false }
        return ordinal(u.chapter, u.event) - ordinal(done[n].chapter, done[n].event) <= 8
      }.map(\.artifact.app))
      // Each rule depends only on what has been used since the app was (and whether it's coming back), so a
      // window that has closed stays closed until it's used again: nothing comes back into view by itself
      // when something else closes.
      // Left unused for a few events, once two other apps have been used since (so the desk doesn't empty
      // out); or as soon as three have (the three most recently used stay).
      for (app, n) in lastUse where !returning.contains(app) {
        let document = app.hasPrefix("books-") || app.hasPrefix("textedit-")
        // (The land bridge's status stays up until the walk across it, three events on.)
        let stale = now - ordinal(done[n].chapter, done[n].event) > (document ? 5 : app.hasPrefix("weather") || app == "bridge" ? 4 : 2)
        if newer[app]! >= 3 || (stale && newer[app]! >= 2) { lastUse[app] = nil }
      }
      let recent = Array(lastUse.keys)
      // Stacked by when each was last used (the latest on top), as on a real desk: a window that was
      // in front stays in front of the older ones when attention moves on.
      return recent.sorted { lastUse[$0]! < lastUse[$1]! }
    }
    // Each app's place: picked when it first opens in the section and kept from then on, so
    // nothing rearranges when something new comes in. It goes where it covers least of what's on
    // screen at that moment (the globe and its gadget, the other apps, a journey on the map), so
    // windows spread into whatever space is free.
    var firstOrder: [String] = []
    for u in uses where u.artifact.app != "maps" && !modal.contains(u.artifact.app) && !firstOrder.contains(u.artifact.app) { firstOrder.append(u.artifact.app) }
    let room = s.area
    let places = Self.places(section: chapters, stage: s) {
      var fixed: [CGRect] = [s.map]
      if let carried { fixed.append(carried) }
      let climate = chapters.contains(where: Scenes.hasClimate)
      if climate { fixed.append(s.climate) }
      if chapters.contains(where: { Diorama.gadget($0) != nil }) { fixed.append(climate ? s.lowerGadget : s.gadget) }
      if early { fixed.append(CGRect(x: s.map.minX, y: s.map.maxY + 14, width: s.map.width, height: s.area.maxY - s.map.maxY - 14)) }
      var placed: [String: CGRect] = [:]
      for app in firstOrder {
        guard let first = uses.firstIndex(where: { $0.artifact.app == app }) else { continue }
        let use = uses[first]
        let size = uses.filter { $0.artifact.app == app }.map(\.artifact.size).max { $0.width * $0.height < $1.width * $1.height } ?? .zero
        let scale = min(room.width / size.width, room.height / size.height, 1)
        let w = size.width * scale, h = size.height * scale
        // On screen just before it opens.
        let open = use.event > 0 ? onScreen(through: use.chapter, use.event - 1) : use.chapter > chapters.first! ? onScreen(through: use.chapter - 1, Int.max) : []
        // (The globe and its gadget matter most: they're always on screen.)
        var busy = fixed.map { ($0, 8.0) } + open.compactMap { placed[$0] }.map { ($0, 1.0) }
        if let j = uses[..<first].last(where: { $0.artifact.app == "maps" }) {
          let ms = j.artifact.size, mk = min(1, room.width / ms.width)
          busy.append((CGRect(x: wr.minX, y: wr.maxY - ms.height * mk, width: ms.width * mk, height: ms.height * mk), 1.0))
        }
        var best = CGRect(x: room.minX, y: room.minY, width: w, height: h), bestCost = Double.infinity
        // Another document of the same app already open: this one opens just below and to the right of
        // it, overlapping a little, the way a Mac cascades new windows.
        let family = app.split(separator: "-").first.map(String.init) ?? app
        if ["books", "textedit"].contains(family), let sibling = open.last(where: { $0 != app && $0.hasPrefix(family + "-") }), let r = placed[sibling] {
          let x = min(max(room.minX, r.minX + 40), room.maxX - w), y = min(max(room.minY, r.minY + 32), room.maxY - h)
          placed[app] = CGRect(x: x, y: y, width: w, height: h)
          continue
        }
        let steps = 12
        for yi in 0...steps {
          for xi in 0...steps {
            let r = CGRect(x: room.minX + (room.width - w) * CGFloat(xi) / CGFloat(steps),
                           y: room.minY + (room.height - h) * CGFloat(yi) / CGFloat(steps), width: w, height: h)
            var cost = 0.0
            for (o, weight) in busy {
              let x = r.intersection(o)
              if !x.isNull { cost += weight * Double(x.width * x.height) }
            }
            cost += Double(xi + yi) * 0.001  // ties: toward the top left
            if cost < bestCost { bestCost = cost; best = r }
          }
        }
        placed[app] = best
      }
      return placed
    }
    func spot(_ app: String, _ size: CGSize) -> CGRect {
      // Rover isn't a window: he sits on the desktop, at the bottom left, under whatever's open.
      if app == Artifact.rover.app {
        let scale = min(room.width / size.width, room.height / size.height, 1)
        return CGRect(x: room.minX + 24, y: room.maxY - size.height * scale, width: size.width * scale, height: size.height * scale)
      }
      return places[app] ?? CGRect(origin: room.origin, size: size)
    }
    // Before this event and after it: apps opening fade in at their spot, the one closing (used
    // longest ago) fades out at its own.
    let before = k > 0 ? onScreen(through: i, k - 1, buried: places) : (i > chapters.first! ? onScreen(through: i - 1, Int.max, buried: places) : [])
    let after = onScreen(through: i, k, buried: places)
    let glide = smooth(lu, 0, 0.15)
    var cursorFrom: CGPoint?, cursorTo: CGPoint?
    let previousUse = uses.last { $0.chapter < i || ($0.chapter == i && $0.event < k) }
    // Windows at full size in their spot; the one in use is drawn on top.
    // (Windows not in use are stacked by `rank`, when each was last used: the latest on top, as on a real
    // desk, so a window that was in front stays in front of the older ones when attention moves on.)
    var idle: [(rank: Int, win: Win)] = []
    var onTop: [Win] = []
    func put(_ id: String, _ title: String, _ size: CGSize, _ content: WinContent, in r: CGRect, opacity: Double, current: Bool, rank: Int) {
      let scale = min(r.width / size.width, r.height / size.height, 1)
      let center = CGPoint(x: r.midX, y: r.midY)
      var win = Win(id: id, title: title, center: center, size: size, content: content, opacity: opacity, scale: scale * (0.94 + 0.06 * opacity))
      if case .artifact(.rover, _, _) = content { win.bare = true }
      if current { onTop.append(win); f.front.insert(id) } else { idle.append((win.bare ? Int.min : rank, win)) }
      // The cursor rests near the window's lower-right corner, clear of what it shows.
      if current { cursorTo = CGPoint(x: center.x + size.width * scale * 0.42, y: center.y + size.height * scale * 0.4) }
      // In the settings pane for the centre of the universe, it goes over to "Sun" and clicks it (which
      // is when the setting changes).
      if current, case .artifact(.heliocentric, _, _) = content, let rest = cursorTo {
        let radio = CGPoint(x: center.x + size.width * scale * HeliocentricSettings.sunRadio.x, y: center.y + size.height * scale * HeliocentricSettings.sunRadio.y)
        cursorTo = mix(rest, radio, smooth(lu, 0.3, 0.46))
        let click = (lu - HeliocentricSettings.clickAt) / 0.08
        if click > 0, click < 1 { f.rings.append((radio, CGFloat(5 + 20 * click), 1 - click)) }
      }
      // On the dating card, it takes hold of the card and swipes it to the right, then lets go.
      if current, case .artifact(.datingCard, _, _) = content, let rest = cursorTo {
        let hold = CGPoint(x: center.x + min(size.width * 0.44, 460 * DatingCard.swipe(lu) * 0.6) * scale, y: center.y - size.height * scale * 0.05)
        cursorTo = mix(rest, hold, smooth(lu, 0.22, 0.36) * (1 - smooth(lu, 0.6, 0.7)))
      }
    }
    for app in before.filter({ !after.contains($0) }) + after {
      // (A window opens quickly, so that it's plainly in front of what it lands on and not showing through.)
      let opacity: Double = !before.contains(app) ? smooth(lu, 0, 0.06) : !after.contains(app) ? 1 - glide : 1
      let size = (uses.last { $0.artifact.app == app && happened($0) } ?? uses.first { $0.artifact.app == app })?.artifact.size ?? .zero
      let r = spot(app, size)
      let mine = uses.filter { $0.artifact.app == app && happened($0) }
      guard let latest = mine.last else { continue }
      let current = latest.chapter == i && latest.event == k
      let previous = mine.dropLast().last
      // (It changes over from what it showed before only if it was still open: a window opening afresh
      // doesn't fade through something from ages ago.)
      put("app-\(app)", latest.artifact.title, latest.artifact.size,
          .artifact(latest.artifact, current ? lu : 1, current && before.contains(app) ? previous?.artifact : nil), in: r, opacity: opacity, current: current,
          rank: ordinal(latest.chapter, latest.event))
      if let p = previousUse, p.artifact.app == app { cursorFrom = CGPoint(x: r.midX, y: r.midY) }
    }
    // The early Earth's weather, just below the globe: from when the Earth and Moon's window has
    // shrunk into place, through all of Microbial Earth.
    if early && (i == 11 || k >= 2) {
      let size = Artifact.weatherSize   // (the same shape as the later Weather windows)
      let top = s.map.maxY + 14
      let fit = min(s.map.width / size.width, (s.area.maxY - top) / size.height, 1)
      let event = i == 11 ? k : k - 5  // −3 magma, −2 steam, −1 rain
      let open = i == 10 && k == 2 ? smooth(lu, 0.5, 0.6) : 1  // once the shrinking has settled
      f.windows.append(Win(id: "weather-early", title: "Weather", center: CGPoint(x: s.map.midX, y: top + size.height * fit / 2), size: size,
                           content: .weather11(event, lu), opacity: open, scale: fit * (0.94 + 0.06 * open)))
    }
    // Journeys along the bottom: Maps comes to the front and the route changes to the new
    // destination, in the same window. Only if two whole windows fit side by side does a second
    // one open (journeys then take turns between them).
    let shown = journeys.filter(happened)
    if let size = journeys.first?.artifact.size {
      let scale = min(1, room.width / size.width)
      let w = size.width * scale, h = size.height * scale
      let slots = max(1, min(journeys.count, Int(wr.width / w)))
      let gap = slots > 1 ? (wr.width - CGFloat(slots) * w) / CGFloat(slots - 1) : 0
      for slot in 0..<slots {
        let mine = shown.enumerated().filter { $0.offset % slots == slot }.map(\.element)
        guard let latest = mine.last else { continue }
        let r = CGRect(x: wr.minX + CGFloat(slot) * (w + gap), y: wr.maxY - h, width: w, height: h)
        let current = latest.chapter == i && latest.event == k
        // A journey's map closes a few events after it (all of history is one desk now, and the next
        // journey may be ages away); the next one opens it again.
        let linger = 3
        let age = ordinal(i, k) - ordinal(latest.chapter, latest.event)
        guard age <= linger else { continue }
        let previous = mine.dropLast().last.flatMap { ordinal(latest.chapter, latest.event) - ordinal($0.chapter, $0.event) <= linger ? $0 : nil }
        let opening = current && previous == nil
        put("maps-\(slot)", latest.artifact.title, size, .artifact(latest.artifact, current ? lu : 1, current ? previous?.artifact : nil),
            in: r, opacity: opening ? glide : age == linger ? 1 - glide : 1, current: current, rank: ordinal(latest.chapter, latest.event))
        if let p = previousUse, mine.contains(where: { $0.chapter == p.chapter && $0.event == p.event }) { cursorFrom = CGPoint(x: r.midX, y: r.midY) }
      }
    }
    // Boltzmann's document, left open from the chapter before: as he left it, until the event that
    // turns it into Shannon's (the window's title changes when the file's name has).
    if let carried, let turn = Artifacts.table[i]?.first(where: { $0.value.app == Artifact.carriedApp })?.key,
       let old = Artifacts.table[Self.carriedFrom]?.values.first(where: { if case .latex(EntropyDoc.boltzmann.file, _, _, _, _) = $0 { return true } else { return false } }) {
      let new = Artifact.entropyDoc
      if k < turn {
        put("app-\(Artifact.carriedApp)", old.title, old.size, .artifact(old, 1, nil), in: carried, opacity: 1, current: false, rank: -1)
      } else {
        let current = k == turn
        put("app-\(Artifact.carriedApp)", current && lu < EntropyDoc.renamed ? old.title : new.title, new.size, .artifact(new, current ? lu : 1, nil), in: carried, opacity: 1, current: current, rank: ordinal(i, turn))
      }
    }
    f.windows += idle.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element.win)
    f.windows += onTop
    // The asteroid's DM opens in a browser window of its own and stays open through the unfollowing. It
    // goes where it covers nothing of xtinction.com, and as little as it can of the globe and the rest.
    if case .xtinction(XtinctionApp.dmStage)? = Artifacts.table[i]?[k] {
      let dm = Artifact.xtinctionDM, page = Artifact.xtinction(XtinctionApp.dmStage)
      let r = spot(page.app, page.size)
      let scale = min(r.width / page.size.width, r.height / page.size.height, 1)
      let w = dm.size.width * scale, h = dm.size.height * scale
      var busy: [(CGRect, Double)] = [(r, 100), (s.map, 8)]
      if chapters.contains(where: Scenes.hasClimate) { busy.append((s.climate, 8)) }
      busy += after.filter { $0 != page.app }.compactMap { places[$0] }.map { ($0, 1) }
      var best = CGRect(x: room.maxX - w, y: room.maxY - h, width: w, height: h), bestCost = Double.infinity
      let steps = 16
      for yi in 0...steps {
        for xi in 0...steps {
          let c = CGRect(x: room.minX + (room.width - w) * CGFloat(xi) / CGFloat(steps),
                         y: room.minY + (room.height - h) * CGFloat(yi) / CGFloat(steps), width: w, height: h)
          var cost = 0.0
          for (o, weight) in busy {
            let x = c.intersection(o)
            if !x.isNull { cost += weight * Double(x.width * x.height) }
          }
          cost += Double(abs(c.minX - r.maxX) + abs(c.maxY - r.maxY)) * 0.01  // ties: by xtinction.com's lower right
          if cost < bestCost { bestCost = cost; best = c }
        }
      }
      let open = smooth(lu, 0, 0.05)
      f.windows.append(Win(id: "app-\(dm.app)", title: dm.title, center: CGPoint(x: best.midX, y: best.midY), size: dm.size,
                           content: .artifact(dm, lu, nil), opacity: open, scale: scale * (0.94 + 0.06 * open)))
      // The pointer is on the DM, then goes back to the feed.
      let onDM = CGPoint(x: best.minX + w * 0.8, y: best.minY + h * 0.92)
      cursorTo = cursorTo.map { mix(onDM, $0, smooth(lu, 0.44, 0.5)) } ?? onDM
    }
    if let a = Artifacts.table[i]?[k], modal.contains(a.app) {
      let r = area.insetBy(dx: area.width * 0.08, dy: area.height * 0.12)
      let scale = min(r.width / a.size.width, r.height / a.size.height, 1)
      let open = smooth(lu, 0, 0.08) * (1 - smooth(lu, 0.9, 1))
      f.windows.append(Win(id: "modal-\(i)-\(k)", title: a.title, center: CGPoint(x: r.midX, y: r.midY), size: a.size,
                           content: .artifact(a, lu, nil), opacity: open, scale: scale * (0.94 + 0.06 * open), topmost: true))
      // (On the dialog's main button; Gatekeeper's "Open Anyway" is in the middle, lower down.)
      cursorTo = a.app == "gatekeeper" ? CGPoint(x: r.midX + 30 * scale, y: r.midY + a.size.height * scale * 0.24)
        : CGPoint(x: r.midX + a.size.width * scale * 0.15, y: r.midY + a.size.height * scale * 0.1)
    }
    // The Black Death's warning breeds more popups: windows of their own, opening one after another
    // all over the desk and on top of everything, faster than they could be closed.
    if case .plaguePopup? = Artifacts.table[i]?[k] {
      let count = PlagueMini.all.count
      for n in 0..<count {
        let at = 0.2 + 0.6 * Double(n) / Double(count)
        guard lu > at else { break }
        let mini = Artifact.plagueMini(n)
        // Scattered about the warning itself, overlapping it and each other.
        let main = f.windows.first { $0.id == "app-scareware" }
        let middle = main?.center ?? CGPoint(x: area.midX, y: area.midY), spread = main?.size ?? CGSize(width: 520, height: 236)
        let fx = Double((n * 53 + 17) % 100) / 100 - 0.5, fy = Double((n * 71 + 29) % 100) / 100 - 0.5
        let open = smooth(lu, at, at + 0.03) * (1 - smooth(lu, 0.95, 1))
        f.windows.append(Win(id: "plague-\(n)", title: mini.title, center: CGPoint(x: middle.x + spread.width * 0.9 * fx, y: max(area.minY + 44, middle.y + (spread.height + 120) * 0.9 * fy)), size: mini.size,
                             content: .artifact(mini, lu, nil), opacity: open, scale: 0.85 + 0.15 * open, topmost: true))
      }
    }
    // The cursor goes over to the app being used.
    if let to = cursorTo, closing == 0 {
      let from = cursorFrom ?? CGPoint(x: wr.midX, y: wr.maxY)
      f.cursor = mix(from, to, smooth(lu, 0, 0.12))
    }
    if let n = Artifacts.notifications[i]?[k] {
      f.note = Note(title: n.0, body: n.2, symbol: n.1, shown: smooth(lu, 0.05, 0.15) * (1 - smooth(lu, 0.9, 1)))
    }
  }

  // 10. A big window on the young Earth: Theia strikes, the debris becomes the Moon; then the window
  // shrinks into the globe that stays in the corner for the rest of the story, while Earth cools
  // and its oceans fill.
  static func earth(_ i: Int, _ u: Double, _ p: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.stars = 0.8
    let (k, lu) = CosmicPrologue.event(in: i, at: p)
    // Five events, a fifth of the chapter each; the impact is the second. The window shrinks into
    // the globe's place at the start of the third.
    let shrink = smooth(u, 0.4, 0.5)
    let big = CGRect(x: s.area.minX + s.area.width * 0.1, y: s.area.minY, width: s.area.width * 0.8, height: s.area.height)
    let small = s.map
    let rect = CGRect(x: mix(Double(big.minX), Double(small.minX), shrink), y: mix(Double(big.minY), Double(small.minY), shrink),
                      width: mix(Double(big.width), Double(small.width), shrink), height: mix(Double(big.height), Double(small.height), shrink))
    f.windows.append(Win(id: "map", title: u < 0.4 ? "Proto-Earth" : "Earth", center: CGPoint(x: rect.midX, y: rect.midY), size: rect.size,
                         content: .earthBirth(u)))
    // The insurance claim for the impact is filed once Theia has struck (well into the second event),
    // over the big window; it stays where it is when that shrinks into the globe.
    let claim = 0.6
    if shrink >= 1 || k >= 2 {
      addArtifact(&f, i, k, lu, s)
    } else if k == 1, lu >= claim {
      addArtifact(&f, i, k, (lu - claim) / (1 - claim), s)
      f.note = nil
    }
    if k < 2, let n = Artifacts.notifications[i]?[k] {
      f.note = Note(title: n.0, body: n.2, symbol: n.1, shown: smooth(lu, 0.05, 0.15) * (1 - smooth(lu, 0.45, 0.6)))
    }
    return f
  }

  // 0. The universe starts up like a PC: its BIOS counts memory and checks its parts on a black screen.
  // Then a dot appears in the dark and blows up into everything.
  static func bigBang(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.bios = u
    // (The dot waits for the last line, "Booting…".)
    let b = max(0, (u - 0.4) / 0.6)
    if b > 0 { f.bang = b }
    f.plasma = smooth(b, 0.82, 1)
    f.menu = smooth(b, 0.88, 1)
    return f
  }

  // 1. Quarks (red, green and blue windows) are dragged together in threes: protons and neutrons.
  static let neutronGroups: Set<Int> = [2, 5]
  static func groupCenter(_ g: Int, _ s: Stage) -> CGPoint { s.p(0.14 + 0.24 * Double(g % 4), 0.26 + 0.48 * Double(g / 4)) }

  static func hadron(_ g: Int, _ s: Stage, at: CGPoint? = nil, title: String? = nil) -> Win {
    let neutron = neutronGroups.contains(g)
    return Win(id: "hadron\(g)", title: title ?? (neutron ? "Neutron" : "Proton"), center: at ?? groupCenter(g, s),
               size: CGSize(width: 150, height: 96),
               content: neutron ? .symbol("n", "u d d · charge 0", Color(red: 0.5, green: 0.6, blue: 0.75))
                                : .symbol("p⁺", "u u d · charge +1", Color(red: 0.95, green: 0.45, blue: 0.4)))
  }

  static func hadrons(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.plasma = 1
    let colors = [Color(red: 1, green: 0.3, blue: 0.3), Color(red: 0.3, green: 0.9, blue: 0.4), Color(red: 0.35, green: 0.55, blue: 1)]
    let move = smooth(u, 0.18, 0.62)
    let merge = smooth(u, 0.66, 0.84)
    for g in 0..<8 {
      let neutron = neutronGroups.contains(g)
      let c = groupCenter(g, s)
      for k in 0..<3 {
        let idx = g * 3 + k
        let up = neutron ? k == 0 : k < 2
        let start = s.p(0.05 + 0.9 * rnd(idx, 1), 0.05 + 0.9 * rnd(idx, 2))
        let angle = Double(k) * 2 * .pi / 3 - .pi / 2
        let r = 58 * (1 - merge)
        let target = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
        let jitter = 14 * (1 - move)
        var pos = mix(start, target, move)
        pos.x += jitter * sin(u * 70 + Double(idx))
        pos.y += jitter * cos(u * 83 + Double(idx) * 1.7)
        f.windows.append(Win(id: "q\(idx)", title: up ? "up quark" : "down quark", center: pos,
                             size: CGSize(width: 92, height: 64), content: .particle(up ? "u" : "d", colors[k]),
                             opacity: 1 - merge, scale: 1 - 0.3 * merge))
      }
      var h = hadron(g, s)
      h.opacity = merge
      h.scale = 0.6 + 0.4 * merge
      f.windows.append(h)
    }
    // Dragging the first quark into place.
    if u > 0.12 && u < 0.66 {
      let w = f.windows[0]
      f.cursor = CGPoint(x: w.center.x + 10, y: w.center.y - w.size.height / 2 + 10)
    }
    return f
  }

  // 2. A neutron and a proton make deuterium; two deuteriums make helium-4. The rest stay hydrogen.
  static func nucleosynthesis(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.plasma = 1 - 0.4 * u
    f.black = 1
    let center = s.center
    var deuterium: [Win] = []
    for (n, (a, b)) in [(2, 3), (5, 6)].enumerated() {
      let t0 = 0.06 + 0.06 * Double(n)
      let pa = groupCenter(a, s), pb = groupCenter(b, s)
      let mid = mix(pa, pb, 0.5)
      let pull = smooth(u, t0, t0 + 0.2)
      let fuse = smooth(u, t0 + 0.18, t0 + 0.28)
      for (g, p) in [(a, pa), (b, pb)] {
        var w = hadron(g, s, at: mix(p, mid, pull))
        w.opacity = 1 - fuse
        f.windows.append(w)
      }
      let toHelium = smooth(u, 0.45, 0.62)
      let heliumFuse = smooth(u, 0.6, 0.7)
      deuterium.append(Win(id: "D\(n)", title: "Deuterium", center: mix(mid, center, toHelium), size: CGSize(width: 170, height: 104),
                           content: .symbol("²H", "1 proton · 1 neutron", Color(red: 0.35, green: 0.75, blue: 0.75)),
                           opacity: fuse * (1 - heliumFuse), scale: 0.7 + 0.3 * fuse))
    }
    f.windows += deuterium
    let he = smooth(u, 0.6, 0.7)
    f.windows.append(Win(id: "He", title: "Helium-4", center: center, size: CGSize(width: 200, height: 124),
                         content: .symbol("⁴He", "2 protons · 2 neutrons", Color(red: 0.95, green: 0.75, blue: 0.3)),
                         opacity: he, scale: 0.6 + 0.4 * he, glow: he > 0 ? Color.orange.opacity(0.5 * he) : nil))
    for g in [0, 1, 4, 7] {
      f.windows.append(hadron(g, s, title: u > 0.8 ? "Hydrogen nucleus" : nil))
    }
    let el = smooth(u, 0.72, 0.82)
    f.windows.append(Win(id: "elements", title: "Elements", center: s.p(0.86, 0.5), size: CGSize(width: 250, height: 170),
                         content: .elements, opacity: el, scale: 0.85 + 0.15 * el))
    // Dragging the first neutron to its proton.
    if u > 0.06 && u < 0.26 { f.cursor = mix(groupCenter(2, s), groupCenter(3, s), smooth(u, 0.06, 0.26)) }
    return f
  }

  static let nuclei = [0, 1, 4, 7]

  // 3. Electrons zip about in a glowing fog until nuclei catch them; then the fog clears.
  static func recombination(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.plasma = 0.6 * (1 - smooth(u, 0.55, 0.85))
    f.cmb = smooth(u, 0.55, 0.85)
    var caught = [Bool](repeating: false, count: 6)
    var electrons: [Win] = []
    for i in 0..<6 {
      let c = smooth(u, 0.28 + 0.045 * Double(i), 0.5 + 0.045 * Double(i))
      caught[i] = c > 0.9
      let free = CGPoint(x: s.center.x + s.area.width * 0.42 * sin(u * 19 + Double(i) * 1.9),
                         y: s.center.y + s.area.height * 0.38 * cos(u * 27 + Double(i) * 2.6))
      let home = i < 4 ? groupCenter(nuclei[i], s) : s.center
      let target = CGPoint(x: home.x + 60, y: home.y - 30)
      electrons.append(Win(id: "e\(i)", title: "electron", center: mix(free, target, c), size: CGSize(width: 84, height: 56),
                           content: .particle("e⁻", Color(red: 0.4, green: 0.85, blue: 1)), opacity: 1 - smooth(c, 0.85, 1), scale: 1 - 0.4 * c))
    }
    for (i, g) in nuclei.enumerated() {
      var w = hadron(g, s, title: caught[i] ? "Hydrogen atom" : "Hydrogen nucleus")
      if caught[i] { w.content = .symbol("H", "1 proton · 1 electron", Color(red: 0.95, green: 0.55, blue: 0.5)) }
      f.windows.append(w)
    }
    let heliumAtom = caught[4] && caught[5]
    f.windows.append(Win(id: "He", title: heliumAtom ? "Helium atom" : "Helium-4", center: s.center, size: CGSize(width: 200, height: 124),
                         content: .symbol("He", heliumAtom ? "2 protons · 2 neutrons · 2 electrons" : "2 protons · 2 neutrons", Color(red: 0.95, green: 0.75, blue: 0.3))))
    f.windows.append(Win(id: "elements", title: "Elements", center: s.p(0.86, 0.5), size: CGSize(width: 250, height: 170),
                         content: .elements, opacity: 1 - smooth(u, 0, 0.12)))
    f.windows += electrons
    // (Foggy, but not so thick that the windows can't be read.)
    f.fog = 0.5 * (1 - smooth(u, 0.55, 0.8))
    f.photons = u
    return f
  }

  static let clumps: [(Double, Double)] = [(0.22, 0.42), (0.52, 0.34), (0.8, 0.62)]

  static func atomWins(_ s: Stage, gather: Double, dim: Double, scale: Double) -> [Win] {
    let homes: [(String, CGPoint, Int)] = [("Hydrogen atom", groupCenter(0, s), 0), ("Hydrogen atom", groupCenter(4, s), 0),
                                          ("Hydrogen atom", groupCenter(1, s), 1), ("Helium atom", s.center, 1),
                                          ("Hydrogen atom", groupCenter(7, s), 2)]
    return homes.enumerated().map { i, h in
      let c = clumps[h.2]
      // Gathered: a neat cascade on top of the clump's dark matter, one step per atom already there.
      let j = homes[..<i].filter { $0.2 == h.2 }.count
      let target = CGPoint(x: s.p(c.0, c.1).x + Double(j) * 26 - 8, y: s.p(c.0, c.1).y + Double(j) * 22 - 6)
      let helium = h.0 == "Helium atom"
      return Win(id: helium ? "He" : "hadron\([0, 4, 1, -1, 7][i])", title: h.0, center: mix(h.1, target, gather),
                 size: helium ? CGSize(width: 200, height: 124) : CGSize(width: 150, height: 96),
                 content: helium ? .symbol("He", "2 protons · 2 neutrons · 2 electrons", Color(red: 0.95, green: 0.75, blue: 0.3))
                                 : .symbol("H", "1 proton · 1 electron", Color(red: 0.95, green: 0.55, blue: 0.5)),
                 opacity: 1 - 0.55 * dim, scale: scale)
    }
  }

  static func darkMatterWins(_ s: Stage, gather: Double, opacity: Double) -> [Win] {
    (0..<6).map { i in
      let c = clumps[i / 2]
      let start = s.p(0.1 + 0.8 * rnd(i, 40), 0.1 + 0.8 * rnd(i, 41))
      // Gathered: the clump's two halos, stepped back behind where its atoms will stack.
      let target = CGPoint(x: s.p(c.0, c.1).x - (i % 2 == 0 ? 64 : 36), y: s.p(c.0, c.1).y - (i % 2 == 0 ? 50 : 28))
      return Win(id: "dm\(i)", title: "Dark matter", center: mix(start, target, gather), size: CGSize(width: 170, height: 120),
                 content: .darkMatter, opacity: opacity, dashed: true)
    }
  }

  // 4. Nothing shines. Dark matter quietly pulls the gas into clumps.
  static func darkAges(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.cmb = 1 - smooth(u, 0, 0.35)
    f.windows += darkMatterWins(s, gather: smooth(u, 0.1, 0.8), opacity: 0.55 * smooth(u, 0.05, 0.2))
    f.windows += atomWins(s, gather: smooth(u, 0.35, 0.95), dim: smooth(u, 0, 0.3), scale: 1 - 0.3 * smooth(u, 0.35, 0.95))
    let a = smooth(u, 0.15, 0.25)
    f.windows.append(Win(id: "lights", title: "Light Sources", center: s.p(0.9, 0.08), size: CGSize(width: 210, height: 96),
                         content: .text("0", "stars running"), opacity: a))
    f.cursor = s.p(0.5, 0.62)
    f.waitCursor = u > 0.2
    return f
  }

  static func starWin(_ k: Int, _ s: Stage, grow: Double) -> Win {
    let c = clumps[k]
    return Win(id: "star\(k)", title: "Star (Population III)", center: s.p(c.0, c.1),
               size: CGSize(width: 160 * (0.4 + 0.6 * grow), height: 120 * (0.4 + 0.6 * grow)),
               content: .star(Color(red: 0.75, green: 0.88, blue: 1)), opacity: grow, glow: Color(red: 0.6, green: 0.8, blue: 1).opacity(0.8 * grow))
  }

  static let ejecta: [(String, String, Color)] = [("Carbon", "C", .gray), ("Oxygen", "O", .cyan), ("Neon", "Ne", .pink),
                                                  ("Magnesium", "Mg", .green), ("Silicon", "Si", .yellow), ("Iron", "Fe", .orange)]

  static func ejectaWins(_ s: Stage, out: Double, opacity: Double) -> [Win] {
    let c = s.p(clumps[1].0, clumps[1].1)
    return ejecta.enumerated().map { k, e in
      let a = Double(k) * .pi / 3 + 0.3
      let d = 70 + out * 260
      return Win(id: "ej\(k)", title: e.0, center: CGPoint(x: c.x + d * cos(a), y: c.y + d * sin(a) * 0.8),
                 size: CGSize(width: 96, height: 64), content: .symbol(e.1, nil, e.2), opacity: opacity, scale: 0.5 + 0.5 * min(1, out * 3))
    }
  }

  // 5. The clumps light up as huge blue stars; one blows up and scatters new elements.
  static func firstStars(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.stars = 0.7 * smooth(u, 0.15, 0.6)
    let collapse = smooth(u, 0, 0.15)
    f.windows += darkMatterWins(s, gather: 1, opacity: 0.55 * (1 - collapse))
    f.windows += atomWins(s, gather: 1, dim: 1, scale: 0.7 * (1 - collapse)).map { var w = $0; w.opacity *= 1 - collapse; return w }
    var lit = 0
    for k in 0..<3 {
      let g = smooth(u, 0.05 + 0.06 * Double(k), 0.25 + 0.06 * Double(k))
      var w = starWin(k, s, grow: g)
      if k == 1 {
        let swell = smooth(u, 0.55, 0.68)
        w.scale = 1 + 0.45 * swell
        w.title = swell > 0.3 ? "Supernova!" : w.title
        w.opacity *= 1 - smooth(u, 0.66, 0.72)
      }
      if w.opacity > 0.5 { lit += 1 }
      f.windows.append(w)
    }
    let out = smooth(u, 0.68, 0.95)
    if u > 0.66 { f.windows += ejectaWins(s, out: out, opacity: smooth(u, 0.66, 0.72)) }
    f.windows.append(Win(id: "lights", title: "Light Sources", center: s.p(0.9, 0.08), size: CGSize(width: 210, height: 96),
                         content: .text("\(lit)", lit == 1 ? "star running" : "stars running")))
    let ring = smooth(u, 0.64, 0.95)
    if ring > 0 && ring < 1 { f.rings.append((s.p(clumps[1].0, clumps[1].1), CGFloat(40 + ring * 520), 1 - ring)) }
    f.flash = 0.5 * smooth(u, 0.62, 0.66) * (1 - smooth(u, 0.66, 0.76))
    return f
  }

  static let galaxySpots: [(Double, Double)] = [(0.22, 0.42), (0.8, 0.62), (0.12, 0.85), (0.6, 0.86), (0.92, 0.24)]

  static func galaxyWins(_ s: Stage, u: Double, appear: (Int) -> Double) -> [Win] {
    galaxySpots.enumerated().map { k, g in
      let a = appear(k)
      return Win(id: "gal\(k)", title: "Galaxy", center: s.p(g.0, g.1), size: CGSize(width: 150, height: 110),
                 content: .galaxy(u * 2 + Double(k)), opacity: a, scale: 0.6 + 0.4 * a, glow: Color.white.opacity(0.25 * a))
    }
  }

  // 6. Bubbles of light from the first galaxies eat away the dark fog.
  static func reionization(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.stars = 0.75
    let fade = smooth(u, 0, 0.2)
    f.windows += ejectaWins(s, out: 1 + 0.3 * fade, opacity: 1 - fade)
    for k in [0, 2] {
      var w = starWin(k, s, grow: 1)
      w.opacity = 1 - smooth(u, 0.04, 0.16)
      f.windows.append(w)
    }
    f.windows.append(Win(id: "lights", title: "Light Sources", center: s.p(0.9, 0.08), size: CGSize(width: 210, height: 96),
                         content: .text("2", "stars running"), opacity: 1 - fade))
    f.windows += galaxyWins(s, u: u) { k in k < 2 ? smooth(u, 0.04, 0.16) : smooth(u, 0.08 + 0.06 * Double(k), 0.22 + 0.06 * Double(k)) }
    let diag = hypot(s.size.width, s.size.height)
    f.bubbleFog = 0.9 * (1 - smooth(u, 0.86, 0.96))
    f.bubbles = galaxySpots.enumerated().map { k, g in (s.p(g.0, g.1), CGFloat(smooth(u, 0.08 + 0.05 * Double(k), 0.9) * diag * 0.55)) }
    return f
  }

  static let satellites = ["Gaia–Enceladus", "Sagittarius dwarf", "Kraken", "Sequoia", "Helmi streams", "Thamnos", "Dwarf galaxy"]

  static func milkyWayWin(_ s: Stage, grow: Double, rot: Double, center: CGPoint? = nil, width: Double = 0.6) -> Win {
    Win(id: "mw", title: "Milky Way", center: center ?? s.center,
        size: CGSize(width: mix(180, s.area.width * width, grow), height: mix(130, s.area.height * 0.9, grow)),
        content: .galaxy(rot), glow: Color(red: 0.7, green: 0.6, blue: 1).opacity(0.35))
  }

  // 7. Small galaxies are dragged into one that keeps growing.
  static func milkyWay(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.stars = 0.8
    let absorb = smooth(u, 0, 0.18)
    f.windows += galaxyWins(s, u: 1 + u) { _ in 1 - absorb }.map { var w = $0; w.center = mix(w.center, s.center, absorb); return w }
    f.windows.append(milkyWayWin(s, grow: smooth(u, 0.05, 0.9), rot: u * 1.5))
    var cursor: CGPoint?
    for (k, name) in satellites.enumerated() {
      let a = Double(k) * 2 * .pi / Double(satellites.count) + 0.4
      let start = s.p(0.5 + 0.46 * cos(a), 0.5 + 0.44 * sin(a))
      let t0 = 0.14 + 0.1 * Double(k)
      let t = smooth(u, t0, t0 + 0.1)
      let w = Win(id: "sat\(k)", title: name, center: mix(start, s.center, t), size: CGSize(width: 156, height: 92),
                  content: .dwarfGalaxy(Double(k)), opacity: (1 - smooth(u, t0 + 0.08, t0 + 0.1)) * smooth(u, 0, 0.1), scale: 1 - 0.6 * t)
      if u >= t0 && u < t0 + 0.1 { cursor = CGPoint(x: w.center.x + 12, y: w.center.y - w.size.height * w.scale / 2 + 10) }
      f.windows.append(w)
    }
    f.cursor = cursor
    return f
  }

  // 8. Stars are born, swell, blow up and are put back as new stars; the periodic table fills in.
  static func recycling(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.stars = 0.8
    let slide = smooth(u, 0, 0.15)
    let mw = milkyWayWin(s, grow: 1, rot: 1.5 + u * 1.5, center: mix(s.center, s.p(0.38, 0.5), slide), width: mix(0.6, 0.56, slide))
    f.windows.append(mw)
    let offsets: [(Double, Double)] = [(-0.3, -0.24), (0, -0.27), (0.3, -0.2), (-0.28, 0.22), (0.02, 0.26), (0.3, 0.22)]
    for (k, o) in offsets.enumerated() {
      var ph = u * 2.2 + Double(k) / 6
      ph -= floor(ph)
      let c = CGPoint(x: mw.center.x + o.0 * mw.size.width, y: mw.center.y + o.1 * mw.size.height)
      var title = "Star", content = WinContent.star(Color(red: 1, green: 0.95, blue: 0.75)), size = CGSize(width: 104, height: 76)
      var scale = smooth(ph, 0, 0.1), glow: Color? = Color.yellow.opacity(0.4)
      if ph > 0.55 && ph <= 0.75 {
        title = "Red giant"
        content = .star(Color(red: 1, green: 0.45, blue: 0.3))
        scale = 1 + 0.4 * smooth(ph, 0.55, 0.72)
        glow = Color.red.opacity(0.5)
      } else if ph > 0.75 {
        title = "Nebula"
        content = .cloud(0)
        size = CGSize(width: 124, height: 84)
        scale = 1 - 0.3 * smooth(ph, 0.85, 1)
        glow = Color.purple.opacity(0.4)
      }
      f.windows.append(Win(id: "slot\(k)", title: title, center: c, size: size, content: content, scale: scale, glow: glow))
    }
    let pt = smooth(u, 0.05, 0.15)
    f.windows.append(Win(id: "periodic", title: "Periodic Table", center: s.p(0.86, 0.5), size: CGSize(width: 340, height: 214),
                         content: .periodic(2 + Int(smooth(u, 0.1, 0.95) * 88)), opacity: pt, scale: 0.85 + 0.15 * pt))
    let n = smooth(u, 0.4, 0.45) * (1 - smooth(u, 0.6, 0.65))
    if n > 0 { f.note = Note(title: "Trash", body: "1 red giant was moved to the Trash and put back as a new star.", symbol: "trash.fill", shown: n) }
    return f
  }

  static let planets: [(String, Color)] = [("Mercury", .gray), ("Venus", Color(red: 0.9, green: 0.8, blue: 0.55)),
                                           ("Earth", Color(red: 0.3, green: 0.6, blue: 1)), ("Mars", Color(red: 0.9, green: 0.4, blue: 0.25)),
                                           ("Jupiter", Color(red: 0.85, green: 0.7, blue: 0.5)), ("Saturn", Color(red: 0.92, green: 0.82, blue: 0.55)),
                                           ("Uranus", Color(red: 0.55, green: 0.85, blue: 0.9)), ("Neptune", Color(red: 0.35, green: 0.45, blue: 0.95))]

  // 9. A nearby supernova squeezes a cloud of gas and dust; it collapses into the Sun, and planets spin up.
  static func sun(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.stars = 0.8
    let fade = smooth(u, 0, 0.12)
    var mw = milkyWayWin(s, grow: 1, rot: 3, center: s.p(0.38, 0.5), width: 0.56)
    mw.opacity = 1 - fade
    f.windows.append(mw)
    f.windows.append(Win(id: "periodic", title: "Periodic Table", center: s.p(0.86, 0.5), size: CGSize(width: 340, height: 214),
                         content: .periodic(90), opacity: 1 - fade))
    let ring = smooth(u, 0.04, 0.3)
    if ring > 0 && ring < 1 { f.rings.append((CGPoint(x: -0.1 * s.size.width, y: s.center.y), CGFloat(ring * s.size.width * 0.75), 1 - smooth(u, 0.22, 0.32))) }
    let jolt = 22 * smooth(u, 0.2, 0.26) * (1 - smooth(u, 0.26, 0.4))
    let collapse = smooth(u, 0.25, 0.55)
    let born = u > 0.55
    let size = born ? CGSize(width: 280, height: 210)
      : CGSize(width: mix(560, 280, collapse), height: mix(360, 210, collapse))
    let sunCenter = CGPoint(x: s.center.x + jolt, y: s.center.y)
    f.windows.append(Win(id: "cloud", title: born ? "The Sun" : (u > 0.42 ? "Protostar" : "Molecular cloud"), center: sunCenter, size: size,
                         content: born ? .sun : .cloud(smooth(u, 0.3, 0.55)), opacity: fade,
                         glow: born ? Color.orange.opacity(0.7) : nil))
    // The leftover disk: dust sticks into pebbles and planetesimals swirling around the protostar,
    // which gather into the planets.
    let disk = smooth(u, 0.32, 0.45) * (1 - smooth(u, 0.62, 0.78))
    if disk > 0 {
      for k in 0..<6 {
        // Spread evenly round a flattened ring, wide enough to clear the protostar and each other.
        let rx = s.area.width * (0.3 + 0.04 * Double(k % 2)), ry = s.area.height * (0.3 + 0.04 * Double(k % 2))
        let angle = Double(k) * .pi / 3 + u * 6
        let big = k % 2 == 0
        f.windows.append(Win(id: "pebble\(k)", title: big ? "Planetesimal" : "Pebbles", center: CGPoint(x: sunCenter.x + rx * cos(angle), y: sunCenter.y + ry * sin(angle)),
                             size: CGSize(width: 132, height: 70),
                             content: .symbol(big ? "●" : "• • •", big ? "km-sized" : "dust sticking together", Color(red: 0.8, green: 0.65, blue: 0.5)),
                             opacity: disk, scale: 0.7 + 0.3 * disk))
      }
    }
    for (k, p) in planets.enumerated() {
      let a = smooth(u, 0.6 + 0.035 * Double(k), 0.7 + 0.035 * Double(k))
      guard a > 0 else { continue }
      let rx = s.area.width * (0.17 + 0.042 * Double(k)), ry = s.area.height * (0.26 + 0.03 * Double(k))
      let angle = Double(k) * 1.3 + (u - 0.6) * 9 / pow(1 + Double(k) * 0.6, 1.5)
      let big = k == 4 || k == 5
      f.windows.append(Win(id: "planet\(k)", title: p.0, center: CGPoint(x: sunCenter.x + rx * cos(angle), y: sunCenter.y + ry * sin(angle)),
                           size: CGSize(width: big ? 104 : 86, height: big ? 66 : 54), content: .planet(p.1), opacity: a, scale: 0.5 + 0.5 * a))
    }
    return f
  }

  // 11. Today: a calm desktop (the welcome card goes over it).
  static func today(_ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.today = 1
    f.app = "Opticon"
    return f
  }
}

// MARK: - Textures

private enum Textures {
  /// The cosmic microwave background: a mottle of blue, cyan, yellow and orange.
  static let cmb: CGImage? = make(width: 480, height: 270) { ctx in
    ctx.setFillColor(CGColor(red: 0.45, green: 0.55, blue: 0.75, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 480, height: 270))
    let palette: [(CGFloat, CGFloat, CGFloat)] = [(0.1, 0.2, 0.7), (0.2, 0.6, 0.9), (0.95, 0.85, 0.3), (0.95, 0.5, 0.15), (0.8, 0.2, 0.1)]
    for i in 0..<5000 {
      let c = palette[Int(rnd(i, 7) * Double(palette.count))]
      ctx.setFillColor(CGColor(red: c.0, green: c.1, blue: c.2, alpha: 0.22))
      let r = 3 + rnd(i, 8) * 12
      ctx.fillEllipse(in: CGRect(x: rnd(i, 9) * 480 - r, y: rnd(i, 10) * 270 - r, width: 2 * r, height: 2 * r))
    }
  }

  static let starfield: CGImage? = make(width: 1600, height: 1000) { ctx in
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 1000))
    for i in 0..<1400 {
      let r = 0.3 + pow(rnd(i, 3), 4) * 1.6
      ctx.setFillColor(CGColor(red: 0.85 + 0.15 * rnd(i, 4), green: 0.88, blue: 1, alpha: 0.3 + 0.7 * rnd(i, 5)))
      ctx.fillEllipse(in: CGRect(x: rnd(i, 1) * 1600, y: rnd(i, 2) * 1000, width: 2 * r, height: 2 * r))
    }
  }

  static func make(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    draw(ctx)
    return ctx.makeImage()
  }
}

// MARK: - Drawing a scene

/// The make-believe desktop at prologue position `position`, filling the screen.
struct CosmicScene: View {
  let position: Double
  /// Light or dark, whatever the Mac is set to (nil), or one of them.
  var scheme: ColorScheme? = nil
  @ObservedObject private var appearance = SystemAppearance.shared

  init(position: Double, scheme: ColorScheme? = nil) {
    self.position = position
    self.scheme = scheme
  }

  var body: some View {
    scene.environment(\.colorScheme, scheme ?? appearance.scheme)
  }

  private var scene: some View {
    GeometryReader { geo in
      let stage = Stage(size: geo.size)
      let (i, u) = CosmicPrologue.locate(position)
      let clock = CosmicPrologue.clock(at: position)
      let sun = CosmicPrologue.sunBattery(at: position)
      ZStack {
        Color.black
        if CosmicPrologue.chapters[i].isGap {
          // The last of history gives way to today's desktop.
          let last = CosmicPrologue.lastHistoryChapter
          SceneLayer(frame: Scenes.frame(last, 1, CosmicPrologue.starts[last + 1] - 0.001, stage), stage: stage, clock: clock, sun: sun)
            .opacity(1 - smooth(u, 0.1, 0.6))
          SceneLayer(frame: Scenes.today(stage), stage: stage, clock: clock, sun: sun)
            .opacity(smooth(u, 0.4, 1))
        } else {
          SceneLayer(frame: Scenes.frame(i, u, position, stage), stage: stage, clock: clock, sun: sun)
          // A quick crossfade from the end of the chapter before.
          // (Long enough to read as a scene change, not a flash.)
          // (Shorter than a chapter's first event, which mustn't be lost under the last chapter.)
          let fade = min(0.15, 1.6 / CosmicPrologue.chapters[i].length)
          // (Not from the Earth and Moon: its globe carries straight on into the next chapter.)
          // (Nor between chapters that share a desk: there the picture alone changes, in the scene itself.)
          if i > 0, u < fade, !CosmicPrologue.chapters[i - 1].isGap, !CosmicPrologue.chapters[i - 1].isEarth, !Scenes.carriesOn(i) {
            SceneLayer(frame: Scenes.frame(i - 1, 1, CosmicPrologue.starts[i] - 0.001, stage), stage: stage, clock: clock, sun: sun)
              .opacity(1 - u / fade)
          }
        }
      }
    }
    .ignoresSafeArea()
    .contentShape(Rectangle())
    .accessibilityLabel(CosmicPrologue.chapters[CosmicPrologue.locate(position).index].title)
  }
}

private struct SceneLayer: View {
  let frame: SceneFrame
  let stage: Stage
  let clock: String
  var sun: (percent: Int, left: String)? = nil

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.black.opacity(frame.black)
      if frame.plasma > 0 {
        RadialGradient(colors: [Color(red: 1, green: 0.75, blue: 0.35), Color(red: 0.9, green: 0.3, blue: 0.1), Color(red: 0.35, green: 0.05, blue: 0.05)],
                       center: .center, startRadius: 0, endRadius: max(stage.size.width, stage.size.height) * 0.7)
          .opacity(frame.plasma)
      }
      if frame.cmb > 0, let img = Textures.cmb {
        Image(decorative: img, scale: 1).resizable().interpolation(.high).opacity(frame.cmb * 0.85)
      }
      if frame.stars > 0, let img = Textures.starfield {
        Image(decorative: img, scale: 1).resizable().opacity(frame.stars)
      }
      if frame.today > 0 {
        LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.45), Color(red: 0.45, green: 0.3, blue: 0.6), Color(red: 0.95, green: 0.55, blue: 0.4)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
          .opacity(frame.today)
      }
      if frame.bubbleFog > 0 {
        Canvas { ctx, size in
          ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.08, green: 0.09, blue: 0.14).opacity(frame.bubbleFog)))
          ctx.blendMode = .destinationOut
          for (c, r) in frame.bubbles where r > 0 {
            let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [.black, .black, .black.opacity(0)]), center: c, startRadius: 0, endRadius: r))
          }
        }
        .compositingGroup()
      }
      if let g = frame.gradient {
        LinearGradient(colors: g, startPoint: .topLeading, endPoint: .bottomTrailing).opacity(frame.gradientAlpha)
      }
      if let name = frame.wallpaperBefore, frame.wallpaperMix < 1, let img = ProloguePhotos.image(name) {
        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
          .frame(width: stage.size.width, height: stage.size.height).clipped()
          .overlay(Color.black.opacity(0.18))
      }
      if let name = frame.wallpaper, let img = ProloguePhotos.image(name) {
        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
          .frame(width: stage.size.width, height: stage.size.height).clipped()
          .overlay(Color.black.opacity(0.18))  // so windows and text stand out
          .opacity(frame.gradientAlpha * frame.wallpaperMix)
      }
      if let e = frame.emblem, frame.wallpaper == nil {
        Image(systemName: e).font(.system(size: 300)).foregroundStyle(.white.opacity(0.05))
          .position(stage.p(0.5, 0.5))
      }
      ForEach(frame.windows.filter { !$0.onTop }) { w in
        DesktopWindow(win: w).position(w.center)
      }
      if frame.fog > 0 || frame.photons != nil {
        FogLayer(fog: frame.fog, photons: frame.photons, stage: stage)
      }
      ForEach(Array(frame.rings.enumerated()), id: \.offset) { _, r in
        Circle().stroke(Color.white.opacity(0.7 * r.2), lineWidth: 6).blur(radius: 3)
          .frame(width: 2 * r.1, height: 2 * r.1).position(r.0)
      }
      if let u = frame.bios { BIOSBoot(u: u, size: stage.size) }
      if let b = frame.bang { BigBangDot(u: b, size: stage.size) }
      if let impact = frame.impact { ImpactStreak(u: impact, stage: stage) }
      if frame.frost > 0 {
        LinearGradient(colors: [Color(red: 0.85, green: 0.93, blue: 1), .white, Color(red: 0.75, green: 0.88, blue: 1)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
          .opacity(frame.frost)
      }
      if frame.redFlash > 0 { Color.red.opacity(frame.redFlash) }
      if frame.flash > 0 { Color.white.opacity(frame.flash) }
      // The notepad, monitor and charts stay readable over the fog, frost and flashes.
      ForEach(frame.windows.filter(\.onTop)) { w in
        DesktopWindow(win: w).position(w.center)
      }
      if let n = frame.note { NoteBanner(note: n).position(x: stage.size.width - 28 - 180 + (1 - n.shown) * 420, y: 86) }
      FakeMenuBar(app: frame.app, clock: clock, width: stage.size.width, sun: sun).opacity(frame.menu)
      if let c = frame.cursor { FakeCursor(wait: frame.waitCursor).position(x: c.x + 8, y: c.y + 10) }
    }
    .frame(width: stage.size.width, height: stage.size.height)
    .clipped()
  }
}

private struct BigBangDot: View {
  let u: Double
  let size: CGSize

  var body: some View {
    let diag = hypot(size.width, size.height)
    // A point of light, then a blast that fills the screen.
    let grow = smooth(u, 0.3, 0.82)
    let r = 3 * pow(diag / 3, grow)
    ZStack {
      Circle()
        .fill(RadialGradient(colors: [.white, Color(red: 1, green: 0.95, blue: 0.7), Color(red: 1, green: 0.6, blue: 0.2), Color(red: 0.9, green: 0.25, blue: 0.1).opacity(0)],
                             center: .center, startRadius: 0, endRadius: r))
        .frame(width: 2 * r, height: 2 * r)
        .shadow(color: .white, radius: 4 + 30 * grow)
        .opacity(smooth(u, 0.02, 0.14))
      Color.white.opacity(smooth(u, 0.7, 0.82) * (1 - smooth(u, 0.85, 1)))
    }
    .position(x: size.width / 2, y: size.height / 2)
    .frame(width: size.width, height: size.height)
  }
}

private struct FogLayer: View {
  let fog: Double
  let photons: Double?
  let stage: Stage

  var body: some View {
    Canvas { ctx, size in
      if fog > 0 {
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 1, green: 0.6, blue: 0.3).opacity(fog)))
      }
      guard let u = photons else { return }
      // Light bounces around in the fog, then streams away once it clears.
      for i in 0..<60 {
        let home = CGPoint(x: rnd(i, 20) * size.width, y: rnd(i, 21) * size.height)
        let free = max(0, u - 0.62) * 2600
        let a = rnd(i, 22) * 2 * .pi
        let x = home.x + 18 * sin(u * 90 + Double(i)) + free * cos(a)
        let y = home.y + 18 * cos(u * 77 + Double(i) * 1.3) + free * sin(a)
        ctx.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(Color(red: 1, green: 0.95, blue: 0.6).opacity(0.9)))
      }
    }
    .allowsHitTesting(false)
  }
}

private struct FakeMenuBar: View {
  let app: String
  let clock: String
  let width: CGFloat
  /// The battery: how much of the Sun's hydrogen-burning life is left (nil before there's a Sun).
  var sun: (percent: Int, left: String)? = nil

  var body: some View {
    HStack(spacing: 18) {
      Image(systemName: "sparkle").font(.system(size: 13, weight: .semibold))
      Text(app).font(.system(size: 13, weight: .bold))
      ForEach(["File", "Edit", "Spacetime", "Window", "Help"], id: \.self) { Text($0).font(.system(size: 13)) }
      Spacer()
      if let sun {
        HStack(spacing: 5) {
          Text(sun.left).font(.system(size: 11)).opacity(0.7)
          Image(systemName: "sun.max.fill").font(.system(size: 11)).foregroundStyle(.yellow)
          Text("\(sun.percent)%").font(.system(size: 12).monospacedDigit())
          Image(systemName: sun.percent > 87 ? "battery.100" : sun.percent > 62 ? "battery.75" : "battery.50").font(.system(size: 15))
        }
        .help("Energy: the Sun")
      }
      Image(systemName: "wifi").font(.system(size: 12))
      Text(clock).font(.system(size: 13).monospacedDigit())
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 16)
    .frame(width: width, height: 26)
    .background(Color.black.opacity(0.35))
  }
}

private struct FakeCursor: View {
  let wait: Bool

  var body: some View {
    if wait {
      // The spinning rainbow wheel: nothing's happening for a hundred million years.
      Circle()
        .fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
        .frame(width: 22, height: 22)
        .overlay(Circle().stroke(Color.black.opacity(0.4), lineWidth: 1))
        .shadow(radius: 2)
    } else {
      Image(systemName: "cursorarrow")
        .font(.system(size: 22, weight: .regular))
        .foregroundStyle(.white)
        .shadow(color: .black, radius: 1)
        .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
    }
  }
}

private struct NoteBanner: View {
  let note: Note

  /// Each app's icon color, as on a Mac.
  static func colors(_ app: String) -> [Color] {
    switch app {
    case "Health": return [Color(red: 1, green: 0.35, blue: 0.45), Color(red: 0.95, green: 0.2, blue: 0.35)]
    case "Maps", "Find My", "Messages", "Fitness", "Nitrogen", "Moving": return [Color(red: 0.4, green: 0.85, blue: 0.45), Color(red: 0.15, green: 0.65, blue: 0.3)]
    case "Weather", "Air Quality", "Air Traffic", "Family Sharing", "Transport", "Space": return [Color(red: 0.35, green: 0.7, blue: 1), Color(red: 0.15, green: 0.45, blue: 0.9)]
    case "Calendar", "News": return [Color(red: 1, green: 0.4, blue: 0.35), Color(red: 0.85, green: 0.15, blue: 0.15)]
    case "Compass", "Hardware", "Security Update", "Trash": return [Color(white: 0.6), Color(white: 0.35)]
    case "Contacts", "Pets": return [Color(red: 0.75, green: 0.6, blue: 0.45), Color(red: 0.55, green: 0.4, blue: 0.3)]
    case "Volcano Alert", "Collision Alert", "Supply Chain Alert", "Meteor Shower": return [Color(red: 1, green: 0.8, blue: 0.2), Color(red: 0.95, green: 0.5, blue: 0.1)]
    case "Population", "Athens", "Matter": return [Color(red: 0.7, green: 0.5, blue: 1), Color(red: 0.45, green: 0.3, blue: 0.85)]
    case "Activity", "Home": return [Color(red: 1, green: 0.6, blue: 0.2), Color(red: 0.95, green: 0.4, blue: 0.1)]
    case "Photos": return [Color(red: 1, green: 0.7, blue: 0.3), Color(red: 0.9, green: 0.35, blue: 0.6)]
    case "Xtinction": return [Desk.gray(0.25), Color.black]
    default: return [Color(red: 0.4, green: 0.45, blue: 0.95), Color(red: 0.6, green: 0.3, blue: 0.85)]
    }
  }

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: note.symbol)
        .font(.system(size: 16))
        .foregroundStyle(Desk.text)
        .frame(width: 34, height: 34)
        .background(RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: NoteBanner.colors(note.title), startPoint: .top, endPoint: .bottom)))
      VStack(alignment: .leading, spacing: 2) {
        Text(note.title).font(.system(size: 13, weight: .semibold))
        Text(note.body).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(12)
    .frame(width: 360)
    .background(RoundedRectangle(cornerRadius: 16).fill(Desk.gray(0.16).opacity(0.95)))
    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Desk.text(0.1)))
    // (As one layer: the whole thing casts the shadow. Drawn to an image, each part inside would
    // otherwise cast its own.)
    .compositingGroup()
    .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
    .foregroundStyle(Desk.text)
    .opacity(note.shown)
  }
}

private struct DesktopWindow: View {
  let win: Win

  var body: some View {
    if win.bare {
      WindowContentView(content: win.content)
        .frame(width: win.size.width, height: win.size.height)
        .scaleEffect(win.scale)
        .opacity(win.opacity)
    } else {
      framed
    }
  }

  private var framed: some View {
    VStack(spacing: 0) {
      ZStack {
        // (Small windows get small buttons, so there's room for the whole title.)
        let small = win.size.width < 150
        HStack(spacing: small ? 3 : 6) {
          Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
          Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
          Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25))
          Spacer()
        }
        .frame(height: small ? 5 : 9)
        .padding(.horizontal, small ? 5 : 9)
        Text(win.title).font(.system(size: 11, weight: .semibold))
          .foregroundStyle(win.paper ? Color.black.opacity(0.7) : Desk.text(0.85)).lineLimit(1).minimumScaleFactor(small ? 0.55 : 0.8)
          .padding(.leading, small ? 26 : 50).padding(.trailing, small ? 4 : 10)
      }
      .frame(height: 22)
      .background(win.paper ? Color(white: 0.9) : Desk.gray(0.22))
      WindowContentView(content: win.content)
        .frame(width: win.size.width, height: max(0, win.size.height - 22), alignment: win.paper ? .top : .center)
        .clipped()
    }
    .background(win.paper ? Color(red: 1, green: 0.99, blue: 0.95) : win.dashed ? Color(white: 0.06).opacity(0.5) : Desk.gray(0.12))
    .clipShape(RoundedRectangle(cornerRadius: 10))
    .overlay(
      RoundedRectangle(cornerRadius: 10)
        .strokeBorder(win.dashed ? Color.white.opacity(0.35) : Desk.text(0.14), style: StrokeStyle(lineWidth: 1, dash: win.dashed ? [5, 4] : []))
    )
    // (As one layer: the whole thing casts the shadow. Drawn to an image, each part inside would
    // otherwise cast its own.)
    .compositingGroup()
    .shadow(color: win.glow ?? .black.opacity(0.45), radius: win.glow == nil ? 10 : 24, y: win.glow == nil ? 5 : 0)
    .frame(width: win.size.width, height: win.size.height)
    .scaleEffect(win.scale)
    .opacity(win.opacity)
  }
}

private struct WindowContentView: View {
  let content: WinContent

  var body: some View {
    switch content {
    case .symbol(let big, let small, let color):
      VStack(spacing: 4) {
        Text(big).font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(color)
        if let small { Text(small).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.7) }
      }
      .padding(.horizontal, 6)
    case .particle(let letter, let color):
      ZStack {
        Circle().fill(RadialGradient(colors: [color, color.opacity(0.2)], center: .center, startRadius: 2, endRadius: 22))
          .frame(width: 34, height: 34)
          .shadow(color: color, radius: 8)
        Text(letter).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.white)
      }
    case .star(let color):
      Circle().fill(RadialGradient(colors: [.white, color, color.opacity(0)], center: .center, startRadius: 0, endRadius: 34))
        .frame(width: 68, height: 68)
        .shadow(color: color, radius: 14)
    case .galaxy(let rot):
      GalaxyDrawing(rotation: rot).background(Color.black)
    case .dwarfGalaxy(let seed):
      GalaxyDrawing(rotation: seed, dwarf: true).background(Color.black)
    case .cloud(let core):
      ZStack {
        Canvas { ctx, size in
          for i in 0..<70 {
            let r = 10 + rnd(i, 30) * 40
            let c = CGPoint(x: rnd(i, 31) * size.width, y: rnd(i, 32) * size.height)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                     with: .color(Color(red: 0.5 + 0.3 * rnd(i, 33), green: 0.32, blue: 0.45 + 0.3 * rnd(i, 34)).opacity(0.18)))
          }
        }
        .blur(radius: 6)
        if core > 0 {
          Circle().fill(RadialGradient(colors: [.white, .yellow, .orange.opacity(0)], center: .center, startRadius: 0, endRadius: 40 * core))
            .frame(width: 80 * core, height: 80 * core)
        }
      }
      .background(Color(red: 0.08, green: 0.05, blue: 0.08))
    case .sun:
      ZStack {
        Ellipse().stroke(Color(red: 0.9, green: 0.6, blue: 0.3).opacity(0.5), lineWidth: 10).blur(radius: 3).frame(width: 190, height: 52)
        Circle().fill(RadialGradient(colors: [.white, Color(red: 1, green: 0.85, blue: 0.3), .orange, .orange.opacity(0)], center: .center, startRadius: 0, endRadius: 48))
          .frame(width: 96, height: 96)
          .shadow(color: .orange, radius: 20)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.black)
    case .planet(let color):
      Circle().fill(RadialGradient(colors: [color, color.opacity(0.6)], center: UnitPoint(x: 0.35, y: 0.35), startRadius: 1, endRadius: 14))
        .frame(width: 22, height: 22)
    case .elements:
      VStack(alignment: .leading, spacing: 8) {
        ElementBar(name: "Hydrogen", share: 0.75, color: Color(red: 0.95, green: 0.45, blue: 0.4))
        ElementBar(name: "Helium", share: 0.25, color: Color(red: 0.95, green: 0.75, blue: 0.3))
        ElementBar(name: "Lithium", share: 0.002, color: .pink, label: "trace")
      }
      .padding(14)
    case .periodic(let lit):
      PeriodicTable(lit: lit).padding(10)
    case .text(let big, let small):
      VStack(spacing: 2) {
        Text(big).font(.system(size: 28, weight: .bold).monospacedDigit()).foregroundStyle(.white)
        Text(small).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
      }
    case .darkMatter:
      Text("(you can't see me)").font(.system(size: 10).italic()).foregroundStyle(.white.opacity(0.3))
    case let .artifact(a, t, previous):
      ArtifactView(artifact: a, t: t, previous: previous)
    case .earthBirth(let u):
      EarthBirthView(u: u)
    case let .weather11(k, lu):
      EarlyWeatherView(event: k, lu: lu)
    case .map(let chapter, let event, let lu):
      DioramaMap(chapter: chapter, event: event, lu: lu)
    case .gadget(let chapter, let event, let lu):
      DioramaGadget(chapter: chapter, event: event, lu: lu)
    case let .dialog(d, t):
      EarlyDialogView(dialog: d, t: t)
    case let .setup(chapter, event, lu):
      SetupAssistantView(chapter: chapter, event: event, lu: lu)
    case .notes(let chapter, let event, _):
      NotesContent(chapter: chapter, current: event)
    case .monitor(let p):
      MonitorContent(position: p)
    case .chart(.population, let ago):
      ChartContent(ago: ago)
    case .chart(.mammals, let ago):
      MammalPie(year: 2026 - ago)
    case .chart(.elements, let seconds):
      UniverseContents(seconds: seconds)
    case .chart(.climate, let ago):
      ClimateContent(ago: ago)
    case .chart(.compute, let ago):
      ComputeTracker(year: 2026 - ago)
    case .event(let symbol, let label, let accent):
      HStack(spacing: 10) {
        Image(systemName: symbol).font(.system(size: 24)).foregroundStyle(accent).frame(width: 34)
        Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.9))
          .lineLimit(3).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 12)
    case .earth(let cool, let oceans):
      ZStack {
        Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.85, blue: 0.4), Color(red: 0.95, green: 0.35, blue: 0.1), Color(red: 0.4, green: 0.08, blue: 0.05)],
                                     center: UnitPoint(x: 0.4, y: 0.4), startRadius: 4, endRadius: 80))
        Circle().fill(RadialGradient(colors: [Color(red: 0.45, green: 0.38, blue: 0.32), Color(red: 0.22, green: 0.18, blue: 0.16)],
                                     center: UnitPoint(x: 0.4, y: 0.4), startRadius: 4, endRadius: 80))
          .opacity(cool)
        Circle().fill(RadialGradient(colors: [Color(red: 0.3, green: 0.6, blue: 0.95), Color(red: 0.08, green: 0.2, blue: 0.5)],
                                     center: UnitPoint(x: 0.4, y: 0.4), startRadius: 4, endRadius: 80))
          .opacity(oceans * 0.9)
      }
      .frame(width: 140, height: 140)
      .shadow(color: Color.orange.opacity(0.6 * (1 - cool)), radius: 16)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.black)
    }
  }
}

/// The notepad: the chapter's name, the current event as its headline (with how long until the next one),
/// the chapter's article while its first event is up, and what's coming next.
private struct NotesContent: View {
  let chapter: Int
  let current: Int

  /// The events listed under the headline: the next two.
  static func upcoming(_ c: CosmicPrologue.Chapter, _ current: Int) -> Range<Int> {
    min(c.events.count, current + 1)..<min(c.events.count, current + 3)
  }

  private static var heights: [Int: CGFloat] = [:]
  private static let lock = NSLock()

  /// The height of the notepad's contents at `width`, measured with the fonts the view uses.
  static func height(chapter: Int, current: Int, width: CGFloat) -> CGFloat {
    let key = chapter * 10_000 + current
    lock.lock(); defer { lock.unlock() }
    if let h = heights[key] { return h }
    let c = CosmicPrologue.chapters[chapter]
    func serif(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
      let f = NSFont.systemFont(ofSize: size, weight: weight)
      return f.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? f
    }
    func text(_ t: String, _ font: NSFont, _ w: CGFloat, spacing: CGFloat = 0, maxLines: Int = 0) -> CGFloat {
      let para = NSMutableParagraphStyle()
      para.lineSpacing = spacing
      let r = NSAttributedString(string: t, attributes: [.font: font, .paragraphStyle: para])
        .boundingRect(with: CGSize(width: w, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
      let line = ceil(font.ascender - font.descender + font.leading) + spacing
      let lines = max(1, Int((r.height + spacing) / line + 0.5))
      return ceil(min(r.height, maxLines > 0 && lines > maxLines ? CGFloat(maxLines) * line - spacing : r.height))
    }
    let inner = width - 28
    var h: CGFloat = 14 + text(c.title, serif(14, .bold), inner)
    let e = c.events[current]
    h += 9 + 9 + 14 + 3 + text(e.text, serif(16, .semibold), inner - 20, spacing: 1) + 9
    if CosmicPrologue.untilNext(chapter: chapter, event: current) != nil { h += 4 + 13 }
    if current == 0, !c.article.isEmpty { h += 9 + text(c.article, serif(12.5, .regular), inner, spacing: 2) }
    let next = upcoming(c, current)
    if !next.isEmpty { h += 9 + 1 + 9 + 11 }
    for k in next { h += 7 + 13 + 1 + text(c.events[k].text, serif(11.5, .regular), inner, maxLines: 3) }
    h += 14 + 4
    heights[key] = h
    return h
  }

  var body: some View {
    let c = CosmicPrologue.chapters[chapter]
    let e = c.events[current]
    let next = Self.upcoming(c, current)
    VStack(alignment: .leading, spacing: 9) {
      Text(c.title).font(.system(size: 14, weight: .bold, design: .serif)).foregroundStyle(Color.black.opacity(0.55))
        .fixedSize(horizontal: false, vertical: true)
      // What's happening now, the biggest thing on the pad.
      VStack(alignment: .leading, spacing: 3) {
        Text(e.when).font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(Color.black.opacity(0.55))
        Text(e.text).font(.system(size: 16, weight: .semibold, design: .serif)).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
        if let gap = CosmicPrologue.untilNext(chapter: chapter, event: current) {
          Text("Next event: \(gap) later").font(.system(size: 10.5)).foregroundStyle(Color.black.opacity(0.5)).padding(.top, 4)
        }
      }
      .padding(.vertical, 9).padding(.horizontal, 10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 7).fill(Color.yellow.opacity(0.3)))
      if current == 0, !c.article.isEmpty {
        Text(c.article).font(.system(size: 12.5, design: .serif)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
      }
      if !next.isEmpty {
        Rectangle().fill(Color.black.opacity(0.12)).frame(height: 1)
        Text("COMING UP").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundStyle(Color.black.opacity(0.4))
        VStack(alignment: .leading, spacing: 7) {
          ForEach(next, id: \.self) { k in
            VStack(alignment: .leading, spacing: 1) {
              Text(c.events[k].when).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundStyle(Color.black.opacity(0.45))
              Text(c.events[k].text).font(.system(size: 11.5, design: .serif)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
          }
        }
        .padding(.top, -2)
        .opacity(0.55)
      }
      Spacer(minLength: 0)
    }
    .foregroundStyle(Color(white: 0.13))
    .padding(14)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .clipped()
  }
}

/// Free-energy rate density (Chaisson's Φm) of the most complex thing around, and its history so far.
private struct MonitorContent: View {
  let position: Double

  var body: some View {
    let now = CosmicPrologue.negentropy(ago: CosmicPrologue.yearsAgo(at: position))
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(now.map { CosmicPrologue.phiText($0.phi) } ?? "—")
          .font(.system(size: 22, weight: .bold).monospacedDigit()).foregroundStyle(Desk.green)
        Text("erg/s/g").font(.system(size: 10)).foregroundStyle(Desk.text(0.6))
        Text(now?.system ?? "No structure yet").font(.system(size: 11, weight: .medium)).foregroundStyle(Desk.text(0.85))
          .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        // Human societies, per person, as they climb.
        let ago = CosmicPrologue.yearsAgo(at: position)
        if let soc = CosmicHistory.societies.last(where: { $0.ago >= ago }) {
          Text("Society: \(CosmicPrologue.phiText(soc.phi)) · \(soc.name)").font(.system(size: 9)).foregroundStyle(Desk.cyan)
            .lineLimit(1).minimumScaleFactor(0.8)
        }
      }
      .frame(width: 118, alignment: .leading)
      Canvas { ctx, size in
        // log10 Φm from -1 to 7, against the prologue so far.
        let y: (Double) -> CGFloat = { size.height - CGFloat((log10($0) + 1) / 8) * size.height }
        for g in stride(from: 0.0, through: 6, by: 2) {
          ctx.fill(Path(CGRect(x: 0, y: y(pow(10, g)), width: size.width, height: 0.5)), with: .color(Desk.text(0.12)))
        }
        var path = Path()
        var started = false
        let n = 140
        for k in 0...n {
          let q = position * Double(k) / Double(n)
          guard let v = CosmicPrologue.negentropy(ago: CosmicPrologue.yearsAgo(at: q)) else { started = false; continue }
          let pt = CGPoint(x: CGFloat(k) / CGFloat(n) * size.width, y: y(v.phi))
          if started { path.addLine(to: pt) } else { path.move(to: pt); started = true }
        }
        ctx.stroke(path, with: .color(Desk.green), lineWidth: 1.5)
      }
      .background(Desk.well)
      .clipShape(RoundedRectangle(cornerRadius: 4))
    }
    .padding(10)
  }
}

/// Compute: the most transistors on one chip so far (Moore's law), and the climb from 1960 up to the
/// year shown, on a plain scale.
private struct ComputeTracker: View {
  let year: Double

  var body: some View {
    let chips = CosmicHistory.chips
    let now = chips.last { $0.year <= year }
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(now.map { CosmicPrologue.count($0.transistors) } ?? "1")
          .font(.system(size: 20, weight: .bold).monospacedDigit()).foregroundStyle(Desk.cyan)
          .lineLimit(1).minimumScaleFactor(0.7)
        Text((now?.transistors ?? 1) == 1 ? "transistor per part" : "transistors on one chip").font(.system(size: 10)).foregroundStyle(Desk.text(0.6))
        Text(now?.chip ?? "Single transistors, wired by hand").font(.system(size: 10, weight: .medium)).foregroundStyle(Desk.text(0.85))
          .lineLimit(1).minimumScaleFactor(0.8)
      }
      .frame(width: 138, alignment: .leading)
      Canvas { ctx, size in
        // Transistors on a plain (not log) scale that never changes, up to today's most, against
        // 1958…2026: flat along the bottom for decades, then straight up. The whole curve faintly, and
        // brightly up to the year shown.
        let top = chips.map(\.transistors).max() ?? 1
        let x: (Double) -> CGFloat = { CGFloat(($0 - 1958) / (2026 - 1958)) * size.width }
        let y: (Double) -> CGFloat = { size.height - 3 - CGFloat(min(1, $0 / top)) * (size.height - 8) }
        for g in [0.25, 0.5, 0.75] {
          ctx.fill(Path(CGRect(x: 0, y: y(top * g), width: size.width, height: 0.5)), with: .color(Desk.text(0.12)))
        }
        var all = Path(), sofar = Path()
        all.move(to: CGPoint(x: 0, y: y(0)))
        sofar.move(to: CGPoint(x: 0, y: y(0)))
        for c in chips {
          let pt = CGPoint(x: x(c.year), y: y(c.transistors))
          all.addLine(to: pt)
          if c.year <= year { sofar.addLine(to: pt) }
        }
        ctx.stroke(all, with: .color(Desk.text(0.2)), lineWidth: 1)
        ctx.stroke(sofar, with: .color(Desk.cyan), lineWidth: 1.5)
        if let now { ctx.fill(Path(ellipseIn: CGRect(x: x(now.year) - 3, y: y(now.transistors) - 3, width: 6, height: 6)), with: .color(Desk.cyan)) }
      }
      .background(Desk.well)
      .clipShape(RoundedRectangle(cornerRadius: 4))
    }
    .padding(10)
  }
}

/// World population, on log scales against years ago (100,000 to 1), drawn up to the moment shown.
private struct ChartContent: View {
  let ago: Double

  private var points: [(ago: Double, value: Double)] { CosmicHistory.population.map { (2026 - $0.year, $0.people) } }
  private var range: ClosedRange<Double> { 4...10 }

  /// The value at `a` years ago (log-interpolated), if the data reaches back that far.
  private func value(at a: Double) -> Double? {
    let pts = points
    guard let first = pts.first, a <= first.ago else { return nil }
    for (p0, p1) in zip(pts, pts.dropFirst()) where a <= p0.ago && a >= p1.ago {
      let f = (log(p0.ago) - log(max(a, 1))) / max(1e-9, log(p0.ago) - log(max(p1.ago, 1)))
      return exp(log(p0.value) + (log(p1.value) - log(p0.value)) * min(1, max(0, f)))
    }
    return pts.last?.value
  }

  private func caption(_ v: Double?) -> String {
    guard let v else { return "Before Homo sapiens" }
    if ago > 12_000 { return "~\(CosmicPrologue.group((v / 1e4).rounded() * 1e4)) people (rough estimate)" }
    return v >= 1e9 ? String(format: "%.2f billion people", v / 1e9) : "\(CosmicPrologue.group((v / 1e6).rounded())) million people"
  }

  var body: some View {
    let current = value(at: ago)
    VStack(alignment: .leading, spacing: 4) {
      Text(caption(current)).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(Desk.text(0.9))
      Canvas { ctx, size in
        // x: log10(years ago) from 6 (a million) at the left to 0 at the right.
        let x: (Double) -> CGFloat = { CGFloat((6 - log10(max(1, min(1e6, $0)))) / 6) * size.width }
        let lo = range.lowerBound, hi = range.upperBound
        let y: (Double) -> CGFloat = { size.height - CGFloat((log10($0) - lo) / (hi - lo)) * size.height }
        for g in stride(from: lo, through: hi, by: 1) {
          ctx.fill(Path(CGRect(x: 0, y: y(pow(10, g)), width: size.width, height: 0.5)), with: .color(Desk.text(0.1)))
        }
        for (a, label) in [(1e5, "100,000"), (1e4, "10,000"), (1e3, "1,000"), (1e2, "100"), (1e1, "10 yr ago")] {
          ctx.draw(Text(label).font(.system(size: 9)).foregroundColor(Desk.text(0.6)), at: CGPoint(x: x(a), y: size.height - 6))
        }
        // The whole curve faintly, then up to now brightly.
        var all = Path(), sofar = Path()
        let pts = points
        for (k, p) in pts.enumerated() {
          let pt = CGPoint(x: x(p.ago), y: y(p.value))
          if k == 0 { all.move(to: pt) } else { all.addLine(to: pt) }
        }
        ctx.stroke(all, with: .color(Desk.text(0.15)), lineWidth: 1)
        var started = false
        for p in pts where p.ago >= ago {
          let pt = CGPoint(x: x(p.ago), y: y(p.value))
          if started { sofar.addLine(to: pt) } else { sofar.move(to: pt); started = true }
        }
        if let v = current, started { sofar.addLine(to: CGPoint(x: x(ago), y: y(v))) }
        let color = Desk.cyan
        ctx.stroke(sofar, with: .color(color), lineWidth: 2)
        let nowX = x(ago)
        ctx.fill(Path(CGRect(x: nowX - 0.5, y: 0, width: 1, height: size.height)), with: .color(Desk.text(0.5)))
        if let v = current { ctx.fill(Path(ellipseIn: CGRect(x: nowX - 3, y: y(v) - 3, width: 6, height: 6)), with: .color(color)) }
      }
      .background(Desk.well)
      .clipShape(RoundedRectangle(cornerRadius: 4))
    }
    .padding(10)
  }
}

/// The world's mammals by weight: hominids (us and the great apes), our livestock and everything
/// else wild, as a pie that tips from all-wild to almost all ours.
private struct MammalPie: View {
  let year: Double

  var body: some View {
    let m = CosmicHistory.mammalBiomass(year: year)
    let total = max(1e-12, m.hominids + m.livestock + m.wild)
    PieChart(slices: [
      ("Wild", m.wild / total, Color(red: 0.35, green: 0.8, blue: 0.45)),
      ("Livestock", m.livestock / total, Color(red: 1, green: 0.6, blue: 0.3)),
      ("Hominids", m.hominids / total, Color.cyan),
    ], footer: m.livestock == 0 && m.hominids / total < 0.001 ? "Every mammal is wild (\(String(format: "%.3f", total)) Gt of carbon)"
         : m.livestock == 0 ? "No livestock yet: we only hunt (\(String(format: "%.3f", total)) Gt C)"
         : String(format: "%.3f Gt of carbon in all", total))
  }
}

/// Both at once, side by side and compact: all the energy there is, and what the ordinary part of
/// the matter is made of.
private struct UniverseContents: View {
  let seconds: Double

  var body: some View {
    let c = CosmicHistory.cosmicBudget(seconds: seconds)
    let e = CosmicHistory.elements(seconds: seconds)
    HStack(alignment: .center, spacing: 8) {
      PieChart(slices: [
        ("Dark energy", c.darkEnergy, Color(red: 0.55, green: 0.4, blue: 0.95)),
        ("Dark matter", c.darkMatter, Color(white: 0.45)),
        ("Atoms", c.matter, Color(red: 0.45, green: 0.65, blue: 1)),
        ("Light", c.radiation, Color(red: 1, green: 0.85, blue: 0.4)),
      ], footer: "All energy", compact: true)
      Rectangle().fill(Desk.text(0.1)).frame(width: 1)
      PieChart(slices: [
        ("Hydrogen", e.hydrogen, Color(red: 0.45, green: 0.65, blue: 1)),
        ("Helium", e.helium, Color(red: 1, green: 0.82, blue: 0.35)),
        ("Heavier", e.heavier, Color(red: 0.95, green: 0.4, blue: 0.35)),
      ] + (e.neutrons > 0 ? [("Neutrons", e.neutrons, Color(white: 0.6))] : []),
               footer: "Ordinary matter", compact: true)
    }
    .padding(.horizontal, 10).padding(.vertical, 8)
  }
}

/// CO₂ and temperature on a log-time axis (540 million years ago to now), drawn up to the moment shown.
private struct ClimateContent: View {
  let ago: Double

  var body: some View {
    let now = CosmicHistory.climate(ago: ago)
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        Text("● CO₂ in the air").font(.system(size: 9, weight: .semibold)).foregroundStyle(Desk.co2.opacity(0.85))
        Text(now.map { "≈ \(CosmicPrologue.group(($0.co2 / ($0.co2 >= 1000 ? 100 : 5)).rounded() * ($0.co2 >= 1000 ? 100 : 5))) ppm" } ?? "—")
          .font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(Desk.co2)
        Text("● Temperature").font(.system(size: 9, weight: .semibold)).foregroundStyle(Desk.temperature.opacity(0.85))
        Text(now.map { "≈ \(Int($0.temp.rounded())) °C" } ?? "—")
          .font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(Desk.temperature)
        Text("today: 425 ppm · 15 °C").font(.system(size: 8.5)).foregroundStyle(Desk.text(0.55))
      }
      .fixedSize()
      Canvas { ctx, size in
        let pts = CosmicHistory.climate
        let lo = log10(1.0), hi = log10(5.4e8)
        let x: (Double) -> CGFloat = { CGFloat((hi - log10(max(1, $0))) / (hi - lo)) * size.width }
        func line(_ value: (Double, Double, Double) -> Double, range: ClosedRange<Double>, log: Bool, color: Color) {
          let y: (Double) -> CGFloat = { v in
            let t = log ? (log10(v) - log10(range.lowerBound)) / (log10(range.upperBound) - log10(range.lowerBound))
                        : (v - range.lowerBound) / (range.upperBound - range.lowerBound)
            return size.height - 6 - CGFloat(t) * (size.height - 12)
          }
          var all = Path(), past = Path()
          for (k, p) in pts.enumerated() {
            let pt = CGPoint(x: x(p.ago), y: y(value(p.ago, p.co2, p.temp)))
            if k == 0 { all.move(to: pt) } else { all.addLine(to: pt) }
          }
          var started = false
          for p in pts where p.ago >= ago {
            let pt = CGPoint(x: x(p.ago), y: y(value(p.ago, p.co2, p.temp)))
            if started { past.addLine(to: pt) } else { past.move(to: pt); started = true }
          }
          if let c = CosmicHistory.climate(ago: ago), started {
            let v = value(ago, c.co2, c.temp)
            past.addLine(to: CGPoint(x: x(ago), y: y(v)))
            ctx.fill(Path(ellipseIn: CGRect(x: x(ago) - 3, y: y(v) - 3, width: 6, height: 6)), with: .color(color))
          }
          ctx.stroke(all, with: .color(color.opacity(0.18)), lineWidth: 1)
          ctx.stroke(past, with: .color(color), lineWidth: 1.8)
        }
        line({ _, co2, _ in co2 }, range: 150...5000, log: true, color: Desk.co2)
        line({ _, _, temp in temp }, range: 6...32, log: false, color: Desk.temperature)
        for (a, label) in [(1e8, "100 M"), (1e6, "1 M"), (1e4, "10,000"), (1e2, "100 yr ago")] {
          ctx.draw(Text(label).font(.system(size: 8.5)).foregroundColor(Desk.text(0.6)), at: CGPoint(x: min(x(a), size.width - 24), y: size.height - 1), anchor: .bottom)
        }
      }
      .background(Desk.well)
      .clipShape(RoundedRectangle(cornerRadius: 4))
    }
    .padding(8)
  }
}

/// A pie and its legend, with each slice's share.
private struct PieChart: View {
  let slices: [(String, Double, Color)]
  let footer: String
  /// Smaller, for two side by side.
  var compact = false

  private func percent(_ v: Double) -> String {
    v >= 0.995 ? "100%" : v >= 0.095 ? "\(Int((v * 100).rounded()))%" : v >= 0.001 ? String(format: "%.1f%%", v * 100)
      : v > 0 ? "<0.1%" : "—"
  }

  var body: some View {
    HStack(spacing: compact ? 7 : 14) {
      Canvas { ctx, size in
        let r = min(size.width, size.height) / 2
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        var start = -90.0
        for (_, share, color) in slices where share > 0.0005 {
          let end = start + 360 * share
          var p = Path()
          p.move(to: c)
          p.addArc(center: c, radius: r, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
          p.closeSubpath()
          ctx.fill(p, with: .color(color))
          if share < 0.999 && share > 0.01 { ctx.stroke(p, with: .color(.black.opacity(0.5)), lineWidth: 1) }
          start = end
        }
      }
      .frame(width: compact ? 46 : 92, height: compact ? 46 : 92)
      VStack(alignment: .leading, spacing: compact ? 2 : 5) {
        if compact { Text(footer).font(.system(size: 9, weight: .semibold)).foregroundStyle(Desk.text(0.55)) }
        ForEach(Array(slices.enumerated()).reversed(), id: \.offset) { _, s in
          HStack(spacing: compact ? 4 : 6) {
            RoundedRectangle(cornerRadius: 2).fill(s.2).frame(width: compact ? 7 : 10, height: compact ? 7 : 10)
            Text(s.0).font(.system(size: compact ? 9 : 11)).foregroundStyle(Desk.text(0.85)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 2)
            Text(percent(s.1)).font(.system(size: compact ? 9 : 11, weight: .semibold).monospacedDigit()).foregroundStyle(Desk.text)
          }
        }
        if !compact { Text(footer).font(.system(size: 9).monospacedDigit()).foregroundStyle(Desk.text(0.45)) }
      }
    }
    .padding(.horizontal, compact ? 0 : 14).padding(.vertical, compact ? 0 : 8)
  }
}

/// An asteroid streaking in from the top right, then the flash where it lands.
private struct ImpactStreak: View {
  let u: Double
  let stage: Stage

  var body: some View {
    let fly = smooth(u, 0, 0.22)
    let start = CGPoint(x: stage.area.maxX + 100, y: stage.area.minY - 80)
    let target = stage.p(0.45, 0.55)
    let pos = mix(start, target, fly)
    ZStack {
      if fly < 1 {
        Path { p in p.move(to: start); p.addLine(to: pos) }
          .stroke(LinearGradient(colors: [.clear, .orange], startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: 6)
          .blur(radius: 2)
        Circle().fill(RadialGradient(colors: [.white, .orange, .red.opacity(0)], center: .center, startRadius: 0, endRadius: 18))
          .frame(width: 36, height: 36).position(pos)
      }
      Color.white.opacity(0.8 * smooth(u, 0.2, 0.23) * (1 - smooth(u, 0.23, 0.45)))
    }
  }
}

private struct ElementBar: View {
  let name: String
  let share: Double
  let color: Color
  var label: String?

  var body: some View {
    HStack(spacing: 8) {
      Text(name).font(.system(size: 11)).foregroundStyle(Desk.text(0.8)).frame(width: 64, alignment: .leading)
      GeometryReader { g in
        Capsule().fill(color).frame(width: max(3, g.size.width * share))
      }
      .frame(height: 8)
      Text(label ?? "\(Int(share * 100))%").font(.system(size: 10).monospacedDigit()).foregroundStyle(Desk.text(0.6)).frame(width: 34, alignment: .trailing)
    }
  }
}

private struct PeriodicTable: View {
  let lit: Int

  /// The table's cells in reading order (row, column), 90 of them in this simplified layout.
  static let cells: [(Int, Int)] = {
    var out: [(Int, Int)] = [(0, 0), (0, 17)]
    for r in 1...2 { out += [(r, 0), (r, 1)] + (12...17).map { (r, $0) } }
    for r in 3...6 { out += (0...17).map { (r, $0) } }
    return out
  }()

  var body: some View {
    Canvas { ctx, size in
      let w = size.width / 18, h = size.height / 7
      for (i, c) in Self.cells.enumerated() {
        let rect = CGRect(x: CGFloat(c.1) * w + 1, y: CGFloat(c.0) * h + 1, width: w - 2, height: h - 2)
        let color: Color = i >= lit ? Desk.text(0.08)
          : i < 2 ? Color(red: 0.95, green: 0.7, blue: 0.3) : Color(red: 0.4, green: 0.7, blue: 1).opacity(0.85)
        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
      }
    }
  }
}

private struct GalaxyDrawing: View {
  let rotation: Double
  /// A dwarf: no arms or bright core, just a loose, lopsided clump (each one different, by `rotation`).
  var dwarf = false

  var body: some View {
    Canvas { ctx, size in
      let c = CGPoint(x: size.width / 2, y: size.height / 2)
      let R = min(size.width, size.height * 1.6) * 0.45
      if dwarf {
        let seed = Int(rotation) * 97 + 1000
        let tilt = rnd(seed, 60) * .pi, squash = 0.45 + 0.4 * rnd(seed, 61)
        for i in 0..<230 {
          // Denser toward the middle.
          let r = R * 0.55 * pow(rnd(seed + i, 62), 1.6), a = rnd(seed + i, 63) * 2 * .pi
          let x = r * cos(a), y = r * sin(a) * squash
          let p = CGPoint(x: c.x + x * cos(tilt) - y * sin(tilt), y: c.y + x * sin(tilt) + y * cos(tilt))
          let d = 1 + 1.4 * rnd(seed + i, 64)
          ctx.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)),
                   with: .color((rnd(seed + i, 65) > 0.6 ? Color(red: 1, green: 0.85, blue: 0.7) : .white).opacity(0.3 + 0.6 * rnd(seed + i, 66))))
        }
        return
      }
      ctx.fill(Path(ellipseIn: CGRect(x: c.x - R * 0.25, y: c.y - R * 0.15, width: R * 0.5, height: R * 0.3)),
               with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.8), Color(red: 1, green: 0.8, blue: 0.5).opacity(0)]),
                                     center: c, startRadius: 0, endRadius: R * 0.25))
      let n = 520
      for i in 0..<n {
        let s = Double(i) / Double(n)
        let arm = Double(i % 2) * .pi
        let a = rotation + arm + s * 4.2 + (rnd(i, 50) - 0.5) * 0.5
        let r = R * (0.1 + 0.9 * s) * (0.9 + 0.2 * rnd(i, 51))
        let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a) * 0.55)
        let d = 1 + 1.5 * rnd(i, 52)
        let blue = rnd(i, 53) > 0.5
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)),
                 with: .color((blue ? Color(red: 0.7, green: 0.8, blue: 1) : .white).opacity(0.25 + 0.65 * (1 - s))))
      }
    }
  }
}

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

  private var epochDate: Date { model.frames.first.map { Date(timeIntervalSince1970: $0.time) } ?? Date() }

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
    return ZStack(alignment: .topLeading) {
      ForEach(Array(chapters.enumerated()), id: \.offset) { i, c in
        let lx = x(CosmicPrologue.starts[i], p, width)
        let text = i == chapters.count - 1 ? Self.dayFormat.string(from: epochDate) : CosmicPrologue.mark(i)
        if shown.contains(i) {
          Text(text)
            .font(.system(size: 10, weight: i == chapters.count - 1 ? .medium : .regular).monospacedDigit())
            .foregroundStyle(i == chapters.count - 1 ? .primary : .secondary)
            .fixedSize()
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
        for (i, c) in CosmicPrologue.chapters.enumerated() where !c.isGap {
          let x0 = x(CosmicPrologue.starts[i], p, w), x1 = x(CosmicPrologue.starts[i] + c.length, p, w)
          guard x1 > 0, x0 < w else { continue }
          ctx.fill(Path(CGRect(x: x0, y: (sz.height - 18) / 2, width: max(1.5, x1 - x0 - 1.5), height: 18)), with: .color(c.color.opacity(0.85)))
        }
        // Your recordings, from the end of the prologue on.
        let xr = x(CosmicPrologue.end, p, w)
        if xr < w {
          ctx.fill(Path(CGRect(x: xr, y: (sz.height - 18) / 2, width: w - xr, height: 18)),
                   with: .color(model.frames.isEmpty ? Color.white.opacity(0.12) : Color.white.opacity(0.35)))
        }
        // Ticks at each chapter's start, and smaller ones at each event.
        for (i, c) in CosmicPrologue.chapters.enumerated() {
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
      let index = hovered >= CosmicPrologue.end ? nil : hi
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
    index.map { CosmicPrologue.chapters[$0].title } ?? (model.frames.isEmpty ? "Nothing recorded yet" : "Your recordings")
  }

  @ViewBuilder
  private func tooltip(_ index: Int?) -> some View {
    let title = tooltipTitle(index)
    let color = index.map { CosmicPrologue.chapters[$0].color } ?? Color.white.opacity(0.6)
    HStack(spacing: 6) {
      RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
      Text(title).font(.system(size: 12, weight: .semibold)).fixedSize()
    }
    .padding(.horizontal, 9).padding(.vertical, 5)
    .frame(maxWidth: .infinity)
    .background(RoundedRectangle(cornerRadius: 7).fill(TooltipPointer.color))
  }
}

extension CosmicPrologue {
  /// For tests: the windows on the desk at `p` (not the notepad, monitor and charts), bottom to top, with
  /// where each is drawn on a screen of `size` and how opaque it is.
  static func deskWindows(at p: Double, size: CGSize) -> [(id: String, rect: CGRect, opacity: Double)] {
    let (i, u) = locate(p)
    return Scenes.frame(i, u, p, Stage(size: size)).windows.filter { !$0.onTop }.map { w in
      let s = CGSize(width: w.size.width * w.scale, height: w.size.height * w.scale)
      return (w.id, CGRect(x: w.center.x - s.width / 2, y: w.center.y - s.height / 2, width: s.width, height: s.height), w.opacity)
    }
  }
}
