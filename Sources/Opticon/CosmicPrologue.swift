import AppKit
import SwiftUI

// MARK: - Chapters

/// What comes before the first recording: the history of everything up to it, played out on a
/// make-believe desktop. Scrolling back past the first frame in Playback lands here; its last stop
/// (the "epoch") is the start of your recordings, with a welcome card. Positions are axis units:
/// each chapter takes `length` of them, whatever span of cosmic time it covers.
enum CosmicPrologue {
  static let yr = 3.15576e7
  static let ageYears = 13.787e9
  static var ageSeconds: Double { ageYears * yr }

  struct Chapter {
    let title: String
    /// Label on the timeline at its start.
    let mark: String
    let color: Color
    let length: Double
    /// Seconds after the Big Bang, at its start and end.
    let from: Double
    let to: Double
    var isGap = false
  }

  static let chapters: [Chapter] = [
    Chapter(title: "The Big Bang", mark: "Big Bang", color: Color(red: 1, green: 0.86, blue: 0.55), length: 8, from: 0, to: 1e-6),
    Chapter(title: "Quarks bind into protons and neutrons", mark: "1 µs", color: Color(red: 0.96, green: 0.45, blue: 0.3), length: 10, from: 1e-6, to: 1),
    Chapter(title: "Big Bang nucleosynthesis", mark: "10 s", color: Color(red: 0.95, green: 0.66, blue: 0.25), length: 10, from: 10, to: 1200),
    Chapter(title: "Recombination", mark: "370,000 yr", color: Color(red: 0.9, green: 0.52, blue: 0.55), length: 10, from: 3.7e5 * yr, to: 3.8e5 * yr),
    Chapter(title: "The Dark Ages", mark: "380,000 yr", color: Color(white: 0.4), length: 8, from: 3.8e5 * yr, to: 1e8 * yr),
    Chapter(title: "The first stars (Population III)", mark: "100 Myr", color: Color(red: 0.55, green: 0.76, blue: 1), length: 10, from: 1e8 * yr, to: 2e8 * yr),
    Chapter(title: "Reionization", mark: "200 Myr", color: Color(red: 0.42, green: 0.52, blue: 0.95), length: 9, from: 2e8 * yr, to: 1e9 * yr),
    Chapter(title: "The Milky Way forms", mark: "1 Gyr", color: Color(red: 0.66, green: 0.5, blue: 0.95), length: 10, from: 1e9 * yr, to: 5e9 * yr),
    Chapter(title: "Stellar recycling", mark: "5 Gyr", color: Color(red: 0.36, green: 0.78, blue: 0.6), length: 10, from: 5e9 * yr, to: 9.2e9 * yr),
    Chapter(title: "The Sun is born", mark: "9.2 Gyr", color: Color(red: 1, green: 0.78, blue: 0.2), length: 11, from: 9.2e9 * yr, to: 9.219e9 * yr),
    Chapter(title: "Not recorded", mark: "", color: .clear, length: 3, from: 9.219e9 * yr, to: ageSeconds, isGap: true),
    Chapter(title: "Opticon is set up", mark: "", color: .accentColor, length: 5, from: ageSeconds, to: ageSeconds),
  ]

  /// What the notepad on the right says during each chapter.
  static let articles: [String] = [
    """
    About 13.8 billion years ago, everything we can see today was packed into a space far smaller than an atom, unimaginably hot and dense. Then it began to expand.

    In the first sliver of a second, space itself swelled enormously (cosmic inflation), smoothing everything out and stretching tiny quantum ripples into the seeds of every galaxy to come.
    """,
    """
    For the first millionth of a second, the universe was a seething soup of quarks and gluons, far too hot for anything to hold together.

    As it expanded and cooled, the strong force bound quarks into threes: two up and one down make a proton; one up and two down make a neutron. Each trio carries one of each "color" charge: red, green and blue.
    """,
    """
    Between about ten seconds and twenty minutes after the Big Bang, the whole universe was a nuclear reactor.

    Protons and neutrons fused into deuterium, and deuterium into helium-4, until expansion cooled things too much to go on. Almost every neutron ended up in helium. The result was about 75% hydrogen and 25% helium by mass, with a trace of lithium: the same mix we find in the oldest stars today.
    """,
    """
    For 380,000 years the universe was a glowing fog of nuclei and free electrons. Light couldn't get far before bouncing off an electron.

    Once it cooled to about 3,000 degrees, electrons settled around nuclei, forming the first neutral atoms. The fog cleared and light streamed free. That light is still arriving, stretched into microwaves: the cosmic microwave background.
    """,
    """
    With the fog gone, there was nothing left to shine. For about a hundred million years the universe was dark, filled with cooling hydrogen and helium.

    But dark matter, which doesn't interact with light at all, was quietly at work. Its gravity pulled the slightly denser regions into clumps, dragging the gas along with it.
    """,
    """
    Around 100 to 200 million years after the Big Bang, gas in the densest clumps collapsed until it was hot enough to fuse hydrogen, and the first stars switched on.

    These Population III stars were made only of hydrogen and helium and were likely enormous, perhaps hundreds of times the mass of the Sun. They lived fast and died in huge supernovae, scattering the first carbon, oxygen, silicon and iron into space.
    """,
    """
    Ultraviolet light from the first stars and galaxies was energetic enough to strip the electrons off the hydrogen around them again.

    Bubbles of ionized gas grew around each galaxy and merged, and by about a billion years after the Big Bang they filled the universe. The last of the neutral hydrogen fog between galaxies was gone.
    """,
    """
    Galaxies grew by drawing in gas and swallowing smaller galaxies. Ours began forming more than 13 billion years ago.

    Its past is written in streams of stars: about 10 billion years ago it merged with a dwarf galaxy astronomers call Gaia–Enceladus, and it is still pulling in the Sagittarius dwarf today. Its thin spiral disk took shape over the billions of years in between.
    """,
    """
    Stars are element factories. They fuse light elements into heavier ones, and when they die, gently as planetary nebulae or violently as supernovae, they give that material back to space.

    New stars form from the enriched gas, and the cycle repeats. Generation after generation (with help from colliding neutron stars, for elements like gold), the galaxy filled up with carbon, oxygen, iron and the rest of the periodic table.
    """,
    """
    About 4.6 billion years ago, a cloud of gas and dust in the Milky Way collapsed, possibly squeezed by the shockwave of a nearby supernova.

    Most of it fell to the center and ignited as the Sun. The rest flattened into a spinning disk, where dust stuck together into pebbles, rocks and eventually planets, including a small rocky one, third from the Sun.
    """,
  ]

  static let starts: [Double] = {
    var out: [Double] = [], at = 0.0
    for c in chapters { out.append(at); at += c.length }
    return out
  }()
  static var end: Double { starts.last! + chapters.last!.length }
  /// Where the welcome card is: setup finishes here, and scrolling back from the first frame starts here.
  static var epoch: Double { starts.last! + 2.5 }
  static var epochStart: Double { starts.last! }

  /// The chapter at `p`, and how far through it (0...1).
  static func locate(_ p: Double) -> (index: Int, u: Double) {
    let i = max(0, (starts.lastIndex { $0 <= p }) ?? 0)
    return (i, min(1, max(0, (p - starts[i]) / chapters[i].length)))
  }

  /// Seconds after the Big Bang at `p` (log scale within a chapter: its stretch of time is vast).
  static func time(at p: Double) -> Double {
    let (i, u) = locate(p)
    let c = chapters[i]
    if c.from == c.to { return c.from }
    if c.isGap { return c.from + (c.to - c.from) * u }
    let lo = max(c.from, 1e-43)
    return lo * pow(c.to / lo, u)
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

  static func group(_ x: Double) -> String { grouped.string(from: NSNumber(value: x)) ?? "\(Int(x))" }

  /// "13,787,000,000 BC", or the date of the first recording at the last stop.
  static func yearText(at p: Double, epochDate: Date) -> String {
    let (i, _) = locate(p)
    if i == chapters.count - 1 {
      let f = DateFormatter()
      f.dateFormat = "MMMM d, yyyy"
      return f.string(from: epochDate)
    }
    let ago = ageYears - time(at: p) / yr
    let rounded = ago > 1e7 ? (ago / 1000).rounded() * 1000 : ago.rounded()
    return "\(group(rounded)) BC"
  }

  private static func superscript(_ n: Int) -> String {
    let map: [Character: String] = ["-": "⁻", "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
    return String(n).map { map[$0] ?? String($0) }.joined()
  }

  /// "10⁻³⁶ seconds after the Big Bang", "380,000 years after the Big Bang", …
  static func elapsedText(at p: Double) -> String {
    let (i, _) = locate(p)
    if i == chapters.count - 1 { return "The beginning of your recordings" }
    return duration(time(at: p), short: false) + " after the Big Bang"
  }

  /// The menu bar clock: "t + 10⁻³⁶ s", "t + 380,000 yr", …
  static func clock(at p: Double) -> String { "t + " + duration(time(at: p), short: true) }

  private static func plural(_ n: Double, _ unit: String) -> String {
    let s = group(n)
    return s == "1" ? "1 \(unit)" : "\(s) \(unit)s"
  }

  /// Seconds after the Big Bang, written out ("10⁻³⁶ seconds", "3 minutes", "2.24 billion years")
  /// or short ("10⁻³⁶ s", "3 min", "2.24 Gyr").
  static func duration(_ t: Double, short: Bool) -> String {
    if t < 1e-3 {
      let exp = superscript(Int(floor(log10(max(t, 1e-43)))))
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

  static var gapYears: Double { (chapters[chapters.count - 2].to - chapters[chapters.count - 2].from) / yr }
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
  case cloud(Double)
  case sun
  case planet(Color)
  case elements
  case periodic(Int)
  case text(String, String)
  case darkMatter
  case notes(String, String)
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
}

/// Where things go: normalized coordinates within the part of the screen clear of the menu bar
/// and the timeline.
private struct Stage {
  let size: CGSize
  static let notesWidth: CGFloat = 340
  var area: CGRect { CGRect(x: 40, y: 56, width: max(200, size.width - 80 - Self.notesWidth - 24), height: max(100, size.height - 56 - 170)) }
  /// The notepad: down the right side, below where notifications appear.
  var notes: CGRect {
    let top: CGFloat = 132
    return CGRect(x: size.width - Self.notesWidth - 28, y: top, width: Self.notesWidth, height: min(400, max(160, area.maxY - top)))
  }
  func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: area.minX + x * area.width, y: area.minY + y * area.height) }
  var center: CGPoint { p(0.5, 0.5) }
}

private enum Scenes {
  static func frame(_ i: Int, _ u: Double, _ s: Stage, clock: String) -> SceneFrame {
    var f = scene(i, u, s)
    if i < CosmicPrologue.articles.count {
      let r = s.notes
      f.windows.append(Win(id: "notes", title: "Notes — \(CosmicPrologue.chapters[i].title)", center: CGPoint(x: r.midX, y: r.midY),
                           size: r.size, content: .notes(CosmicPrologue.chapters[i].title, CosmicPrologue.articles[i]),
                           opacity: i == 0 ? smooth(u, 0.04, 0.14) : 1, paper: true))
    }
    return f
  }

  static func scene(_ i: Int, _ u: Double, _ s: Stage) -> SceneFrame {
    switch i {
    case 0: return bigBang(u, s)
    case 1: return hadrons(u, s)
    case 2: return nucleosynthesis(u, s)
    case 3: return recombination(u, s)
    case 4: return darkAges(u, s)
    case 5: return firstStars(u, s)
    case 6: return reionization(u, s)
    case 7: return milkyWay(u, s)
    case 8: return recycling(u, s)
    case 9: return sun(u, s)
    default: return today(s)
    }
  }

  // 0. A dot appears in the dark and blows up into everything.
  static func bigBang(_ u: Double, _ s: Stage) -> SceneFrame {
    var f = SceneFrame()
    f.bang = u
    f.plasma = smooth(u, 0.82, 1)
    f.menu = smooth(u, 0.88, 1)
    if u > 0.92 { f.cursor = s.p(0.5, 0.55) }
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
    } else {
      f.cursor = s.p(0.5 + 0.1 * sin(u * 5), 0.5)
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
    f.cursor = u < 0.3 ? mix(groupCenter(2, s), groupCenter(3, s), smooth(u, 0.06, 0.26)) : mix(s.center, s.p(0.86, 0.4), smooth(u, 0.65, 0.8))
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
    f.fog = 0.8 * (1 - smooth(u, 0.55, 0.8))
    f.photons = u
    let n = smooth(u, 0.8, 0.86)
    if n > 0 { f.note = Note(title: "Universe", body: "The fog has cleared. Light can travel freely now.", symbol: "sun.max.fill", shown: n) }
    f.cursor = s.p(0.7, 0.75)
    return f
  }

  static let clumps: [(Double, Double)] = [(0.22, 0.42), (0.52, 0.34), (0.8, 0.62)]

  static func atomWins(_ s: Stage, gather: Double, dim: Double, scale: Double) -> [Win] {
    let homes: [(String, CGPoint, Int)] = [("Hydrogen atom", groupCenter(0, s), 0), ("Hydrogen atom", groupCenter(4, s), 0),
                                          ("Hydrogen atom", groupCenter(1, s), 1), ("Helium atom", s.center, 1),
                                          ("Hydrogen atom", groupCenter(7, s), 2)]
    return homes.enumerated().map { i, h in
      let c = clumps[h.2]
      let target = CGPoint(x: s.p(c.0, c.1).x + Double(i % 2 == 0 ? -40 : 40), y: s.p(c.0, c.1).y + Double(i % 3) * 20 - 20)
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
      let target = CGPoint(x: s.p(c.0, c.1).x + (i % 2 == 0 ? -70 : 70), y: s.p(c.0, c.1).y + (i % 2 == 0 ? 30 : -30))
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
    f.cursor = s.p(0.62, 0.7)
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
    let n = smooth(u, 0.82, 0.88)
    if n > 0 { f.note = Note(title: "Universe", body: "Reionization complete. The fog has lifted for good.", symbol: "sparkles", shown: n) }
    f.cursor = s.p(0.45, 0.6)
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
                  content: .galaxy(u * 3 + Double(k)), opacity: (1 - smooth(u, t0 + 0.08, t0 + 0.1)) * smooth(u, 0, 0.1), scale: 1 - 0.6 * t)
      if u >= t0 && u < t0 + 0.1 { cursor = CGPoint(x: w.center.x + 12, y: w.center.y - w.size.height * w.scale / 2 + 10) }
      f.windows.append(w)
    }
    f.cursor = cursor ?? s.p(0.75, 0.8)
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
    f.cursor = s.p(0.86, 0.75)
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
    let size = born ? CGSize(width: 230, height: 180)
      : CGSize(width: mix(560, 230, collapse), height: mix(360, 180, collapse))
    let sunCenter = CGPoint(x: s.center.x + jolt, y: s.center.y)
    f.windows.append(Win(id: "cloud", title: born ? "The Sun" : (u > 0.42 ? "Protostar" : "Molecular cloud"), center: sunCenter, size: size,
                         content: born ? .sun : .cloud(smooth(u, 0.3, 0.55)), opacity: fade,
                         glow: born ? Color.orange.opacity(0.7) : nil))
    for (k, p) in planets.enumerated() {
      let a = smooth(u, 0.6 + 0.035 * Double(k), 0.7 + 0.035 * Double(k))
      guard a > 0 else { continue }
      let rx = s.area.width * (0.17 + 0.042 * Double(k)), ry = s.area.height * (0.26 + 0.03 * Double(k))
      let angle = Double(k) * 1.3 + (u - 0.6) * 9 / pow(1 + Double(k) * 0.6, 1.5)
      let big = k == 4 || k == 5
      f.windows.append(Win(id: "planet\(k)", title: p.0, center: CGPoint(x: sunCenter.x + rx * cos(angle), y: sunCenter.y + ry * sin(angle)),
                           size: CGSize(width: big ? 104 : 86, height: big ? 66 : 54), content: .planet(p.1), opacity: a, scale: 0.5 + 0.5 * a))
    }
    f.cursor = s.p(0.8, 0.82)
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

  var body: some View {
    GeometryReader { geo in
      let stage = Stage(size: geo.size)
      let (i, u) = CosmicPrologue.locate(position)
      let clock = CosmicPrologue.clock(at: position)
      ZStack {
        Color.black
        if CosmicPrologue.chapters[i].isGap {
          // "4.57 billion years later…": the Sun's scene gives way to today's desktop.
          SceneLayer(frame: Scenes.frame(9, 1, stage, clock: clock), stage: stage, clock: clock)
            .opacity(1 - smooth(u, 0.1, 0.6))
          SceneLayer(frame: Scenes.today(stage), stage: stage, clock: clock)
            .opacity(smooth(u, 0.4, 1))
          Text("\(CosmicPrologue.group((CosmicPrologue.gapYears / 1e6).rounded() * 1e6)) years later…")
            .font(.system(size: 46, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(red: 1, green: 0.85, blue: 0.3))
            .shadow(color: .black.opacity(0.8), radius: 6, y: 3)
            .rotationEffect(.degrees(-3))
            .scaleEffect(0.9 + 0.1 * smooth(u, 0, 0.3))
            .opacity(smooth(u, 0.02, 0.2) * (1 - smooth(u, 0.85, 1)))
            .position(stage.center)
        } else {
          SceneLayer(frame: Scenes.frame(i, u, stage, clock: clock), stage: stage, clock: clock)
          // A quick crossfade from the end of the chapter before.
          if i > 0, u < 0.05, !CosmicPrologue.chapters[i - 1].isGap {
            SceneLayer(frame: Scenes.frame(i - 1, 1, stage, clock: clock), stage: stage, clock: clock)
              .opacity(1 - u / 0.05)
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
      ForEach(frame.windows.filter { !$0.paper }) { w in
        DesktopWindow(win: w).position(w.center)
      }
      if frame.fog > 0 || frame.photons != nil {
        FogLayer(fog: frame.fog, photons: frame.photons, stage: stage)
      }
      ForEach(Array(frame.rings.enumerated()), id: \.offset) { _, r in
        Circle().stroke(Color.white.opacity(0.7 * r.2), lineWidth: 6).blur(radius: 3)
          .frame(width: 2 * r.1, height: 2 * r.1).position(r.0)
      }
      if let b = frame.bang { BigBangDot(u: b, size: stage.size) }
      if frame.flash > 0 { Color.white.opacity(frame.flash) }
      // The notepad stays readable over the fog and flashes.
      ForEach(frame.windows.filter(\.paper)) { w in
        DesktopWindow(win: w).position(w.center)
      }
      if let n = frame.note { NoteBanner(note: n).position(x: stage.size.width - 200 + (1 - n.shown) * 420, y: 80) }
      FakeMenuBar(app: frame.app, clock: clock, width: stage.size.width).opacity(frame.menu)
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

  var body: some View {
    HStack(spacing: 18) {
      Image(systemName: "sparkle").font(.system(size: 13, weight: .semibold))
      Text(app).font(.system(size: 13, weight: .bold))
      ForEach(["File", "Edit", "Spacetime", "Window", "Help"], id: \.self) { Text($0).font(.system(size: 13)) }
      Spacer()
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

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: note.symbol)
        .font(.system(size: 16))
        .foregroundStyle(.white)
        .frame(width: 34, height: 34)
        .background(RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [.orange, .pink], startPoint: .top, endPoint: .bottom)))
      VStack(alignment: .leading, spacing: 2) {
        Text(note.title).font(.system(size: 13, weight: .semibold))
        Text(note.body).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(12)
    .frame(width: 360)
    .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.16).opacity(0.95)))
    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.1)))
    .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
    .foregroundStyle(.white)
    .opacity(note.shown)
  }
}

private struct DesktopWindow: View {
  let win: Win

  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        HStack(spacing: 6) {
          Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
          Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
          Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25))
          Spacer()
        }
        .frame(height: 9)
        .padding(.horizontal, 9)
        Text(win.title).font(.system(size: 11, weight: .semibold))
          .foregroundStyle(win.paper ? Color.black.opacity(0.7) : .white.opacity(0.85)).lineLimit(1).padding(.leading, 50).padding(.trailing, 10)
      }
      .frame(height: 22)
      .background(win.paper ? Color(white: 0.9) : Color(white: 0.22))
      WindowContentView(content: win.content)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
    .background(win.paper ? Color(red: 1, green: 0.99, blue: 0.95) : win.dashed ? Color(white: 0.06).opacity(0.5) : Color(white: 0.12))
    .clipShape(RoundedRectangle(cornerRadius: 10))
    .overlay(
      RoundedRectangle(cornerRadius: 10)
        .strokeBorder(Color.white.opacity(win.dashed ? 0.35 : 0.14), style: StrokeStyle(lineWidth: 1, dash: win.dashed ? [5, 4] : []))
    )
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
    case .notes(let title, let body):
      VStack(alignment: .leading, spacing: 12) {
        Text(title).font(.system(size: 18, weight: .bold, design: .serif))
        Text(body).font(.system(size: 13.5, design: .serif)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(Color(white: 0.13))
      .padding(18)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
      Text(name).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).frame(width: 64, alignment: .leading)
      GeometryReader { g in
        Capsule().fill(color).frame(width: max(3, g.size.width * share))
      }
      .frame(height: 8)
      Text(label ?? "\(Int(share * 100))%").font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.6)).frame(width: 34, alignment: .trailing)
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
        let color: Color = i >= lit ? Color.white.opacity(0.08)
          : i < 2 ? Color(red: 0.95, green: 0.7, blue: 0.3) : Color(red: 0.4, green: 0.7, blue: 1).opacity(0.85)
        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
      }
    }
  }
}

private struct GalaxyDrawing: View {
  let rotation: Double

  var body: some View {
    Canvas { ctx, size in
      let c = CGPoint(x: size.width / 2, y: size.height / 2)
      let R = min(size.width, size.height * 1.6) * 0.45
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
      instruction(keys: ["esc"], extra: nil, text: "Press Esc to leave Playback.")
      Divider().overlay(Color.white.opacity(0.08))
      Text("This is where your recordings begin. Scroll back to see how we got here.")
        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .padding(26)
    .frame(width: 600)
    .background(RoundedRectangle(cornerRadius: 20).fill(Color(white: 0.09).opacity(0.94)))
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(0.1)))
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
  /// Axis units across the screen.
  static let span = 30.0

  var body: some View {
    let p = model.prologue ?? CosmicPrologue.epoch
    ZStack(alignment: .topLeading) {
      timeRow(p)
        .frame(height: 24)
        .padding(.horizontal, 16)
        .offset(y: -6)
      VStack(spacing: 2) {
        GeometryReader { geo in labels(p, width: geo.size.width) }
          .frame(height: 12)
          .clipped()
        GeometryReader { geo in bar(p, size: geo.size) }
          .frame(height: 34)
      }
      .padding(.top, 36)
    }
    .padding(.top, 12)
    .frame(maxWidth: .infinity)
    .background(.ultraThinMaterial)
  }

  private func x(_ unit: Double, _ p: Double, _ width: CGFloat) -> CGFloat {
    CGFloat((unit - (p - Self.span / 2)) / Self.span) * width
  }

  private func timeRow(_ p: Double) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(CosmicPrologue.yearText(at: p, epochDate: epochDate)).font(.system(size: 13, weight: .semibold).monospacedDigit())
      Text(CosmicPrologue.elapsedText(at: p)).font(.system(size: 13)).foregroundStyle(.secondary)
      Spacer()
      Text(model.frames.isEmpty ? "Esc to close" : "Scroll forward for your recordings")
        .font(.system(size: 12)).foregroundStyle(.secondary)
    }
  }

  private var epochDate: Date { model.frames.first.map { Date(timeIntervalSince1970: $0.time) } ?? Date() }

  private func labels(_ p: Double, width: CGFloat) -> some View {
    let chapters = CosmicPrologue.chapters
    return ZStack(alignment: .topLeading) {
      ForEach(Array(chapters.enumerated()), id: \.offset) { i, c in
        let lx = x(CosmicPrologue.starts[i], p, width)
        let text = i == chapters.count - 1 ? Self.dayFormat.string(from: epochDate) : c.mark
        if !text.isEmpty, lx > -80, lx < width + 80 {
          Text(text)
            .font(.system(size: 10, weight: i == chapters.count - 1 ? .medium : .regular).monospacedDigit())
            .foregroundStyle(i == chapters.count - 1 ? .secondary : .tertiary)
            .fixedSize()
            .position(x: lx, y: 6)
        }
      }
    }
  }

  private static let dayFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE MMM d"; return f }()

  private func bar(_ p: Double, size: CGSize) -> some View {
    let w = size.width
    let hovered = hoverX.map { p - Self.span / 2 + Double($0 / max(1, w)) * Self.span } ?? p
    let (hi, _) = CosmicPrologue.locate(min(hovered, CosmicPrologue.end - 0.001))
    let hx = hoverX ?? w / 2
    return ZStack(alignment: .topLeading) {
      Rectangle().fill(Color.white.opacity(0.08))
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
        // Ticks at each chapter's start.
        for s in CosmicPrologue.starts {
          let tx = x(s, p, w)
          ctx.fill(Path(CGRect(x: tx, y: 0, width: 1, height: 8)), with: .color(Color.white.opacity(0.3)))
        }
      }
      .allowsHitTesting(false)
      Capsule().fill(Color.white).frame(width: 3, height: 30).shadow(radius: 2)
        .offset(x: w / 2 - 1.5, y: 2)
        .allowsHitTesting(false)
      tooltip(hovered >= CosmicPrologue.end ? nil : hi)
        .fixedSize()
        .offset(x: min(max(hx - 110, 0), w - 260), y: -31)
        .allowsHitTesting(false)
    }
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
        guard panned || abs(v.translation.width) >= 3, let p0 = dragStart else { return }
        panned = true
        model.setPrologue(p0 - Double(v.translation.width / max(1, w)) * Self.span)
      }
      .onEnded { v in
        if !panned { model.setPrologue(p - Self.span / 2 + Double(v.location.x / max(1, w)) * Self.span) }
        dragStart = nil
        panned = false
      })
  }

  @ViewBuilder
  private func tooltip(_ index: Int?) -> some View {
    let title = index.map { CosmicPrologue.chapters[$0].title } ?? (model.frames.isEmpty ? "Nothing recorded yet" : "Your recordings")
    let color = index.map { CosmicPrologue.chapters[$0].color } ?? Color.white.opacity(0.6)
    HStack(spacing: 6) {
      RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
      Text(title).font(.system(size: 12, weight: .semibold))
    }
    .padding(.horizontal, 9).padding(.vertical, 5)
    .background(RoundedRectangle(cornerRadius: 7).fill(Color(white: 0.12)))
  }
}
