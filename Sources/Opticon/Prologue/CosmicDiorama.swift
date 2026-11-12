import SwiftUI

// MARK: - What each event does

/// From Microbial Earth on, what each event does to the globe beside the scene (routes, empires,
/// plagues, supercontinents, ice) and to the family tree and brain-size gadgets. The scene itself
/// is a vignette (see `Vignettes`).
enum Diorama {
  enum MapAct {
    /// Through named places (see `places`).
    case route([String], Color)
    case spread(String, Double, Color, String)
    case plague(String)
    case dot(String, String)
    // The geologic globe:
    case assemble(String), rift(String), bombard, core, iceCaps, collide(String), join(String)
    /// The asteroid that ended the Cretaceous, coming in and striking Chicxulub.
    case impact
  }

  enum Act {
    case map(MapAct)
    case tree(String)
    case brain(Double)
  }

  /// Where the end-Cretaceous asteroid landed (the Yucatán, about where it was then), and when in its
  /// event: after the asteroid's last message on xtinction.com, before the unfollowing.
  static let chicxulub = (lon: -68.5, lat: 21.0)
  static let impactAt = 0.47

  /// Chapters with a map: the drifting continents (geologic) or the world (human).
  static func hasMap(_ chapter: Int) -> Bool { chapter >= 11 }
  static func geologic(_ chapter: Int) -> Bool { chapter <= 15 }
  static func gadget(_ chapter: Int) -> String? {
    switch chapter {
    case 15: return "Family Tree"
    default: return nil
    }
  }

  /// Per chapter (index into `CosmicPrologue.chapters`), per event: what it does to the globe and gadgets.
  static let acts: [Int: [[Act]]] = [
    11: [
      [],
      [],
      [],
      [.map(.dot("canada", "Acasta Gneiss"))],
      [.map(.bombard)],
      [],
      [],
      [],
      [],
      [],
      [.map(.assemble("first continents"))],
      [],
      [],
      [],
      [.map(.iceCaps)],
      [],
    ],
    12: [
      [],
      [.map(.assemble("Columbia"))],
      [],
      [],
      [],
      [.map(.assemble("Rodinia"))],
      [],
      [],
      [.map(.core)],
      [],
      [],
      [.map(.iceCaps)],
      [],
      [],
      [],
    ],
    13: [
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [.map(.assemble("Pangaea"))],
      [],
      [],
      [],
      [],
      [],
      [],
    ],
    14: [
      [],
      [],
      [],
      [],
      [.map(.rift("Pangaea"))],
      [],
      [.map(.rift("Atlantic"))],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [],
      [.map(.impact)],  // the asteroid, at Chicxulub
    ],
    15: [
      [.tree("primates")],
      [],
      [],
      [],
      [.map(.collide("India"))],
      [.tree("monkeys & apes")],
      [.map(.iceCaps)],
      [.tree("apes ⟷ Old World monkeys")],
      [],
      [.tree("gibbons")],
      [.tree("orangutans")],
      [.tree("gorillas")],
      [],
      [.tree("chimpanzees ⟷ humans")],
    ],
    16: [
      [.brain(360)],
      [],
      [.brain(350)],
      [.brain(380)],
      [.brain(450)],
      [],
      [],
      [.map(.join("Panama"))],
      [.brain(600)],
      [],
      [],
      [.brain(900)],
      [.map(.route(["eastAfrica", "levant", "georgia", "india", "java"], .orange)), .map(.route(["india", "china"], .orange))],
      [],
      [],
      [],
      [],
      [.tree("Neanderthals & Denisovans"), .map(.spread("europe", 0.06, .purple, "Neanderthal ancestors"))],
      [.brain(1200)],
      [],
      [],
      [.brain(550)],
    ],
    17: [
      [.brain(1350), .map(.dot("morocco", "Jebel Irhoud"))],
      [],
      [],
      [.map(.route(["eastAfrica", "levant"], .orange))],
      [],
      [],
      [],
      [],
      [.map(.dot("flores", "Flores")), .map(.dot("philippines", "Luzon"))],
      [],
      [.map(.route(["eastAfrica", "arabia", "india", "java", "australia"], .yellow))],
      [.map(.route(["eastAfrica", "levant", "persia", "india", "china"], .orange))],
      [.map(.route(["levant", "turkey", "france"], .orange))],
      [],
      [.tree("Neanderthal + Denisovan genes")],
      [],
      [],
      [.map(.route(["levant", "europe", "britain"], .orange)), .map(.route(["persia", "siberia"], .orange))],
      [],
      [],
      [],
      [.map(.iceCaps), .map(.dot("beringia", "land bridge"))],
      [.map(.dot("newmexico", "White Sands"))],
      [],
      [],
      [.map(.route(["siberia", "beringia", "alaska", "newmexico", "mexico", "peru", "chile"], .yellow))],
      [],
      [],
    ],
    18: [
      [],
      [],
      [.map(.spread("mesopotamia", 0.05, .yellow, "Fertile Crescent"))],
      [],
      [],
      [],
      [.map(.dot("yangtze", "rice")), .map(.dot("mexico", "maize")), .map(.dot("newguinea", "farming"))],
      [],
      [],
      [],
      [.map(.dot("mesopotamia", "Uruk"))],
      [],
      [],
      [],
      [.map(.dot("alps", "Ötzi"))],
    ],
    19: [
      [.map(.route(["afghanistan", "mesopotamia", "egypt"], Color(red: 0.8, green: 0.55, blue: 0.25))), .map(.route(["cornwall", "france", "greece", "turkey"], Color(red: 0.8, green: 0.55, blue: 0.25)))],
      [],
      [.map(.spread("egypt", 0.04, .yellow, "Egypt"))],
      [.map(.route(["steppe", "germany", "france", "britain"], .orange))],
      [.map(.route(["nigeria", "eastAfrica", "southAfrica"], .orange)), .map(.route(["taiwan", "philippines", "newguinea"], .cyan))],
      [.map(.dot("indus", "Indus cities"))],
      [],
      [.map(.spread("mesopotamia", 0.06, .red, "Akkad"))],
      [],
      [],
      [],
      [.map(.dot("china", "Erlitou"))],
      [],
      [],
      [.map(.spread("china", 0.05, .red, "Shang"))],
      [],
      [.map(.route(["newguinea", "vanuatu", "fiji", "samoa"], .cyan))],
      [.map(.dot("mexico", "Olmec"))],
      [],
    ],
    20: [
      [],
      [],
      [.map(.spread("china", 0.06, .orange, "Zhou"))],
      [.map(.dot("nigeria", "Nok"))],
      [.map(.dot("greece", "Greek alphabet"))],
      [],
      [],
      [.map(.dot("rome", "Rome"))],
      [],
      [.map(.spread("persia", 0.09, .purple, "Persia"))],
      [],
      [],
      [.map(.route(["greece", "turkey", "egypt", "persia", "indus"], .yellow))],
      [.map(.spread("india", 0.08, .orange, "Maurya"))],
      [.map(.spread("china", 0.07, .red, "Qin"))],
      [.map(.spread("china", 0.09, .red, "Han"))],
      [.map(.route(["china", "mongolia", "afghanistan", "persia", "levant", "rome"], .yellow))],
      [.map(.spread("france", 0.07, .red, "Rome"))],
      [],
      [],
      [.map(.spread("levant", 0.08, .white, "Christianity"))],
      [.map(.dot("mesoamerica", "Maya"))],
      [.map(.spread("india", 0.07, .yellow, "Gupta"))],
      [],
    ],
    21: [
      [],
      [.map(.plague("constantinople"))],
      [.map(.spread("mecca", 0.12, .green, "Islam"))],
      [.map(.dot("china", "Tang"))],
      [],
      [.map(.route(["scandinavia", "britain", "iceland", "newfoundland"], .cyan))],
      [],
      [.map(.route(["tahiti", "hawaii"], .cyan)), .map(.route(["tahiti", "rapanui"], .cyan))],
      [.map(.route(["iceland", "newfoundland"], .cyan))],
      [],
      [],
      [.map(.spread("mongolia", 0.16, .orange, "Mongol Empire"))],
      [.map(.route(["tahiti", "newzealand"], .cyan))],
      [.map(.plague("europe"))],
      [.map(.route(["china", "java", "india", "eastAfricaCoast"], .yellow))],
      [.map(.spread("mexico", 0.05, .orange, "Aztec")), .map(.spread("peru", 0.06, .yellow, "Inca"))],
      [],
      [.map(.route(["spain", "caribbean"], .yellow))],
      [.map(.route(["spain", "westAfrica", "capeGoodHope", "eastAfricaCoast", "calicut"], .yellow))],
      [.map(.plague("mexico")), .map(.plague("peru"))],
      [.map(.route(["westAfrica", "brazil"], .red)), .map(.route(["westAfrica", "caribbean"], .red))],
      [.map(.spread("germany", 0.05, .orange, "Protestant Reformation"))],
      [.map(.route(["spain", "brazil", "straitMagellan", "philippines", "capeGoodHope", "spain"], .yellow))],
      [],
      [],
      [],
      [],
      [],
    ],
    // The industrial revolution: where each thing happened.
    22: [
      [.map(.dot("manchester", "Manchester"))],
      [.map(.dot("glasgow", "Watt, Glasgow")), .map(.dot("philadelphia", "Philadelphia"))],
      [.map(.dot("paris", "Paris"))],
      [.map(.dot("paris", "Carnot, Paris"))],
      [.map(.route(["washington", "baltimore"], .yellow)), .map(.dot("washington", "Washington"))],
      [.map(.dot("berlin", "Clausius, Berlin")), .map(.dot("glasgow", "Kelvin, Glasgow"))],
      [.map(.dot("titusville", "Titusville"))],
      [.map(.dot("downe", "Darwin, Down House"))],
      [.map(.dot("christchurch", "Butler, Canterbury, New Zealand"))],
      [.map(.dot("london", "Maxwell, London"))],
      [.map(.dot("glenlair", "Maxwell, Glenlair"))],
      [.map(.dot("boston", "Bell, Boston")), .map(.dot("menloPark", "Edison, Menlo Park"))],
      [.map(.dot("graz", "Boltzmann, Graz"))],
    ],
    // Flight, war and the atom.
    23: [
      [.map(.dot("kittyHawk", "Kitty Hawk"))],
      [.map(.dot("bern", "Einstein, Bern"))],
      [.map(.dot("oppau", "Haber–Bosch, Oppau"))],
      [.map(.dot("sarajevo", "Sarajevo")), .map(.dot("somme", "Western Front"))],
      [.map(.plague("kansas")), .map(.plague("france")), .map(.plague("india"))],
      [],
      [.map(.dot("london", "Fleming, London"))],
      [.map(.dot("mountWilson", "Hubble, Mount Wilson"))],
      [.map(.dot("normandy", "Normandy")), .map(.dot("stalingrad", "Stalingrad")), .map(.dot("pearlHarbor", "Pearl Harbor"))],
      [.map(.dot("dublin", "Schrödinger, Dublin"))],
      [.map(.dot("trinity", "Trinity")), .map(.dot("hiroshima", "Hiroshima"))],
      [.map(.dot("murrayHill", "Bell Labs"))],
      [.map(.dot("murrayHill", "Shannon, Bell Labs"))],
      [.map(.dot("pasadena", "Patterson, Caltech"))],
      [.map(.dot("baikonur", "Baikonur"))],
    ],
    // The computer age.
    24: [
      [.map(.dot("sonora", "Sonora")), .map(.dot("punjab", "Punjab"))],
      [.map(.dot("yorktown", "Landauer, IBM Research"))],
      [.map(.dot("mit", "Project MAC, MIT"))],
      [.map(.dot("holmdel", "Holmdel horn antenna"))],
      [.map(.dot("capeCanaveral", "Cape Canaveral")), .map(.route(["ucla", "sri"], .cyan))],
      [.map(.dot("cern", "CERN"))],
      [.map(.dot("merka", "Merka: the last case"))],
      [.map(.dot("cern", "CERN: the web"))],
      [.map(.dot("redmond", "Redmond"))],
      [.map(.dot("roslin", "Roslin, Scotland"))],
    ],
  ]

  /// Places on the world map, as (longitude, latitude).
  static let places: [String: (Double, Double)] = [
    "berlin": (13.4, 52.52), "glenlair": (-3.95, 55.0), "graz": (15.44, 47.07), "dublin": (-6.26, 53.35),
    "downe": (0.05, 51.33), "christchurch": (172.64, -43.53),
    "yorktown": (-73.8, 41.27), "mit": (-71.09, 42.36),
    "redmond": (-122.1, 47.7), "roslin": (-3.2, 55.9),
    "eastAfrica": (36, 0), "southAfrica": (25, -30), "morocco": (-7, 32), "levant": (35, 32), "france": (2, 46),
    "europe": (12, 50), "georgia": (44, 42), "china": (110, 33), "java": (110, -7), "flores": (121, -8),
    "philippines": (122, 13), "australia": (134, -25), "siberia": (125, 63), "beringia": (-172, 64), "alaska": (-150, 62),
    "newmexico": (-106, 33), "chile": (-72, -40), "mexico": (-99, 19), "mesoamerica": (-90, 17), "peru": (-75, -12),
    "mesopotamia": (45, 32), "egypt": (31, 27), "indus": (68, 27), "india": (78, 20), "greece": (23, 38),
    "rome": (12, 42), "persia": (53, 32), "arabia": (45, 22), "turkey": (33, 39), "steppe": (50, 50),
    "britain": (-2, 53), "cornwall": (-5, 50), "afghanistan": (66, 34), "taiwan": (121, 24), "fiji": (178, -18),
    "vanuatu": (168, -16), "samoa": (-172, -14), "hawaii": (-157, 20), "rapanui": (-109, -27), "newzealand": (174, -41),
    "tahiti": (-149, -17), "scandinavia": (12, 62), "newfoundland": (-55, 50), "iceland": (-19, 65), "caribbean": (-70, 20),
    "westAfrica": (-5, 10), "brazil": (-45, -10), "calicut": (76, 11), "capeGoodHope": (18, -34), "eastAfricaCoast": (40, -4),
    "spain": (-4, 40), "straitMagellan": (-70, -53), "mongolia": (105, 47), "constantinople": (29, 41), "germany": (10, 51),
    "nigeria": (8, 9), "yangtze": (112, 30), "newguinea": (143, -6), "alps": (11, 46), "mecca": (40, 21), "canada": (-115, 65), "panama": (-80, 9),
    // The modern chapters' places.
    "manchester": (-2.24, 53.48), "glasgow": (-4.25, 55.86), "philadelphia": (-75.17, 39.95), "paris": (2.35, 48.86),
    "washington": (-77.04, 38.9), "baltimore": (-76.61, 39.29), "titusville": (-79.67, 41.63), "london": (-0.13, 51.51),
    "boston": (-71.06, 42.36), "menloPark": (-74.33, 40.56), "kittyHawk": (-75.7, 36.06), "bern": (7.45, 46.95),
    "oppau": (8.4, 49.5), "sarajevo": (18.41, 43.86), "somme": (2.7, 50.0), "kansas": (-97, 38.5), "mountWilson": (-118.06, 34.22),
    "normandy": (-0.6, 49.3), "stalingrad": (44.5, 48.7), "pearlHarbor": (-157.95, 21.36), "trinity": (-106.48, 33.68),
    "hiroshima": (132.46, 34.39), "murrayHill": (-74.4, 40.68), "pasadena": (-118.14, 34.15), "baikonur": (63.34, 45.92),
    "sonora": (-109.9, 27.5), "punjab": (75.5, 31), "holmdel": (-74.17, 40.37), "capeCanaveral": (-80.6, 28.5),
    "ucla": (-118.44, 34.07), "sri": (-122.18, 37.46), "cern": (6.05, 46.23), "merka": (44.77, 1.71),
  ]

}

// MARK: - The state of a world at a moment

private func seeded(_ i: Int, _ salt: Int) -> Double {
  var z = UInt64(bitPattern: Int64(i &* 7919 &+ salt &* 104_729 &+ 777)) &+ 0x9E37_79B9_7F4A_7C15
  z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
  z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
  z ^= z >> 31
  return Double(z >> 11) / Double(1 << 53)
}

struct DioramaState {
  struct Route { var points: [String]; var color: Color; var progress: Double; var current: Bool }
  struct Spread {
    var place: String; var radius: Double; var color: Color; var label: String; var progress: Double; var current: Bool
    /// How long ago (in events, with the fraction of this one) it was the news: past ones fade out.
    var age: Double = 0
  }

  var routes: [Route] = []
  var spreads: [Spread] = []
  /// Places: (place, label, how far shown, events since it was the news).
  var dots: [(String, String, Double, Double)] = []
  var plagues: [(String, Double)] = []
  /// The geologic globe: how close the continents are (0 apart … 1 one supercontinent), and its name.
  var together = 0.3
  var supercontinent: String?
  var bombard: Double?
  var core = 0.0, iceCaps = 0.0
  var collide: (String, Double)?
  var join: (String, Double)?
  /// The end-Cretaceous asteroid: how far through its event.
  var impact: Double?
  var branches: [(String, Double)] = []
  /// Where the globe should face (longitude) and how firmly (0 free spinning … 1 facing it).
  var focus: (lon: Double, weight: Double)?
  var brain = 0.0

  /// Builds chapter `i` up to event `k`, `lu` of the way through it.
  static func build(_ i: Int, _ k: Int, _ lu: Double) -> DioramaState {
    var st = DioramaState()
    st.together = i == 13 ? 0.3 : i == 14 ? 1 : i == 15 ? 0.2 : 0.3
    if i == 14 { st.supercontinent = "Pangaea" }
    // While Pangaea gathers and breaks up, keep the Atlantic side in view.
    if i == 13 || i == 14 { st.focus = (-15, 1) }
    guard let events = Diorama.acts[i], !events.isEmpty else { return st }
    for j in 0...min(k, events.count - 1) {
      let current = j == k
      let born = current ? smooth(lu, 0.05, 0.55) : 1
      let bump = current ? smooth(lu, 0.05, 0.3) * (1 - smooth(lu, 0.75, 1)) : 0
      for act in events[j] {
        switch act {
        case .map(let m):
          let prog = current ? smooth(lu, 0.05, 0.8) : 1
          switch m {
          case let .route(points, color): st.routes.append(Route(points: points, color: color, progress: prog, current: current))
          case let .spread(place, r, color, label):
            st.spreads.append(Spread(place: place, radius: r, color: color, label: label, progress: prog, current: current,
                                     age: Double(k - j) + (current ? 0 : lu)))
          case .plague(let place): if current { st.plagues.append((place, lu)) }
          case let .dot(place, label): st.dots.append((place, label, prog, Double(k - j) + (current ? 0 : lu)))
          case .assemble(let name):
            st.together += (1 - st.together) * prog
            st.supercontinent = name
            if current { st.focus = (-15, max(st.focus?.weight ?? 0, smooth(lu, 0, 0.2))) }
          case .rift(let name):
            st.together += (0.25 - st.together) * prog
            st.supercontinent = prog > 0.5 ? nil : st.supercontinent
            if current {
              st.join = (name + " opens", lu)
              st.focus = (-15, max(st.focus?.weight ?? 0, smooth(lu, 0, 0.2)))
            }
          case .bombard: if current { st.bombard = lu }
          case .core: st.core = current ? smooth(lu, 0.05, 0.3) * (1 - smooth(lu, 0.85, 1)) : 0
          case .iceCaps: st.iceCaps = current ? bump : 0
          case .collide(let name):
            st.collide = (name, prog)
            if current { st.focus = (80, smooth(lu, 0, 0.2)) }
          case .join(let name): st.join = (name, prog)
          case .impact:
            // (The globe turns to where it lands.)
            if current {
              st.impact = lu
              st.focus = (Diorama.chicxulub.lon, smooth(lu, 0, 0.2))
            }
          }
        case .tree(let label): st.branches.append((label, born))
        case .brain(let cc): st.brain += (cc - st.brain) * born
        }
      }
    }
    return st
  }
}

// MARK: - Drawing

private extension GraphicsContext {
  func symbol(_ name: String, _ color: Color, at p: CGPoint, size: CGFloat, flip: Bool = false, angle: Double = 0, opacity: Double = 1) {
    guard opacity > 0.01, size > 0.5 else { return }
    var c = self
    c.opacity *= opacity
    c.translateBy(x: p.x, y: p.y)
    if angle != 0 { c.rotate(by: .radians(angle)) }
    if flip { c.scaleBy(x: -1, y: 1) }
    var img = c.resolve(Image(systemName: name))
    img.shading = .color(color)
    let s = img.size
    let k = size / max(1, max(s.width, s.height))
    c.draw(img, in: CGRect(x: -s.width * k / 2, y: -s.height * k / 2, width: s.width * k, height: s.height * k))
  }

  func text(_ s: String, at p: CGPoint, size: CGFloat = 10, color: Color = .white, weight: Font.Weight = .semibold, opacity: Double = 1) {
    guard opacity > 0.01 else { return }
    var c = self
    c.opacity *= opacity
    c.draw(Text(s).font(.system(size: size, weight: weight)).foregroundColor(color), at: p, anchor: .center)
  }

  func circle(_ c: CGPoint, _ r: CGFloat, _ color: Color) {
    fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
  }

  func ring(_ c: CGPoint, _ r: CGFloat, _ color: Color, _ width: CGFloat = 2) {
    stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(color), lineWidth: width)
  }
}

// MARK: - The map

/// The Earth as a globe beside each world. Up to the age of mammals it shows the continents where
/// they were at the moment shown (reconstructed coastlines, drifting as time moves); in the human
/// era, today's coastlines with routes, empires and plagues drawn on it. It turns to face what's
/// happening.
struct DioramaMap: View {
  let chapter: Int
  let event: Int
  let lu: Double

  /// Today's coastlines as unit vectors.
  private static let present: [[SIMD3<Double>]] = WorldLand.polygons.map { $0.points.map { PaleoCoastlines.vector($0.0, $0.1) } }

  // Each moment is a still: everything here follows the position in history, nothing the clock, so
  // the globe holds still while you look and turns only as you move through time.
  var body: some View {
    Canvas { ctx, size in
      let st = DioramaState.build(chapter, event, lu)
      // (What would otherwise drift with the clock moves with the position.)
      let time = CosmicPrologue.position(chapter: chapter, event: event, lu: lu) * 0.8
      draw(ctx, size, st, time)
    }
    .background(Color(red: 0.03, green: 0.05, blue: 0.12))
  }

  /// Where the globe faces (longitude, latitude) at this moment. Each event's view is a keyframe at
  /// its middle; the globe follows a smooth curve through them (speed changing gradually, never
  /// turning then stopping), across all the globe chapters. Only the position decides it.
  static func facing(chapter: Int, event: Int, lu: Double) -> (Double, Double) {
    let keys = keyframes
    guard keys.count > 1 else { return keys.first.map { ($0.lon, $0.lat) } ?? (0, 15) }
    let x = CosmicPrologue.position(chapter: chapter, event: event, lu: lu)
    // The segment the position falls in (held at the ends).
    guard x > keys.first!.pos else { return wrap(keys.first!.lon, keys.first!.lat) }
    guard x < keys.last!.pos else { return wrap(keys.last!.lon, keys.last!.lat) }
    var lo = 0, hi = keys.count - 1
    while hi - lo > 1 { let m = (lo + hi) / 2; if keys[m].pos <= x { lo = m } else { hi = m } }
    let i = lo
    let a = keys[i], b = keys[i + 1]
    // Hermite between the two. Latitude uses Catmull-Rom tangents (slopes from the neighbours), so
    // the speed carries smoothly through each keyframe. Longitude limits those tangents so the curve
    // never overshoots a view and swings back: it only changes direction where the views do.
    func secant(_ j: Int, _ v: (Key) -> Double) -> Double {
      guard j >= 0, j + 1 < keys.count, keys[j + 1].pos > keys[j].pos else { return 0 }
      return (v(keys[j + 1]) - v(keys[j])) / (keys[j + 1].pos - keys[j].pos)
    }
    func slope(_ j: Int, _ v: (Key) -> Double) -> Double {
      let l = keys[max(0, j - 1)], r = keys[min(keys.count - 1, j + 1)]
      return r.pos == l.pos ? 0 : (v(r) - v(l)) / (r.pos - l.pos)
    }
    func monotone(_ j: Int) -> Double {
      let m = slope(j, \.lon)
      let before = j > 0 ? secant(j - 1, \.lon) : secant(j, \.lon)
      let after = j + 1 < keys.count ? secant(j, \.lon) : before
      guard before * after > 0 else { return 0 }
      let cap = 3 * min(abs(before), abs(after))
      return max(-cap, min(cap, m))
    }
    let h = b.pos - a.pos, t = (x - a.pos) / h
    let h00 = 2 * t * t * t - 3 * t * t + 1, h10 = t * t * t - 2 * t * t + t, h01 = -2 * t * t * t + 3 * t * t, h11 = t * t * t - t * t
    let lon = h00 * a.lon + h10 * h * monotone(i) + h01 * b.lon + h11 * h * monotone(i + 1)
    let lat = h00 * a.lat + h10 * h * slope(i, \.lat) + h01 * b.lat + h11 * h * slope(i + 1, \.lat)
    return wrap(lon, max(-35, min(45, lat)))
  }

  private struct Key { let pos: Double; let lon: Double; let lat: Double }

  /// The views to pass through, for every chapter with a globe, with longitudes unwrapped so the
  /// globe keeps turning the way it was going where it can: each step goes the short way round
  /// unless going the long way (when that isn't much further) saves reversing direction.
  private static let keyframes: [Key] = {
    var raw: [(pos: Double, lon: Double, lat: Double)] = []
    for c in CosmicPrologue.chapters.indices where Diorama.hasMap(c) {
      for k in CosmicPrologue.chapters[c].events.indices {
        let v = look(c, k, 0.5)
        raw.append((CosmicPrologue.position(chapter: c, event: k, lu: 0.5), v.0, v.1))
      }
    }
    guard !raw.isEmpty else { return [] }
    // Shortest-path search over each step's two ways round. State: the way it was last turning
    // (-1, 0 none yet, +1). Cost: degrees turned, plus a penalty each time it reverses.
    let reversal = 120.0, still = 2.0
    struct Best { var cost: Double; var steps: [Double] }
    var best: [Int: Best] = [0: Best(cost: 0, steps: [])]
    for j in 1..<raw.count {
      var s = (raw[j].lon - raw[j - 1].lon).truncatingRemainder(dividingBy: 360)
      if s > 180 { s -= 360 } else if s < -180 { s += 360 }
      let options = abs(s) < still ? [s] : [s, s > 0 ? s - 360 : s + 360]
      var next: [Int: Best] = [:]
      for (dir, b) in best {
        for d in options {
          let moving = abs(d) >= still
          let newDir = moving ? (d > 0 ? 1 : -1) : dir
          let cost = b.cost + abs(d) + (moving && dir != 0 && newDir != dir ? reversal : 0)
          if next[newDir].map({ cost < $0.cost }) ?? true { next[newDir] = Best(cost: cost, steps: b.steps + [d]) }
        }
      }
      best = next
    }
    let steps = best.values.min { $0.cost < $1.cost }!.steps
    var keys = [Key(pos: raw[0].pos, lon: raw[0].lon, lat: raw[0].lat)]
    for (j, d) in steps.enumerated() {
      keys.append(Key(pos: raw[j + 1].pos, lon: keys.last!.lon + d, lat: raw[j + 1].lat))
    }
    return keys
  }()

  private static func wrap(_ lon: Double, _ lat: Double) -> (Double, Double) {
    (((lon + 180).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) - 180, lat)
  }

  /// What event `k` looks at, at `lu` of the way through; failing that, what the last earlier one in the
  /// chapter did (at its end); failing that, a slow turn with the position.
  private static func look(_ chapter: Int, _ k: Int, _ lu: Double) -> (Double, Double) {
    for j in stride(from: k, through: 0, by: -1) {
      let at = j == k ? lu : 1
      if let f = DioramaMap(chapter: chapter, event: j, lu: at).target() { return (f.0, max(-35, min(45, f.1))) }
    }
    let p = CosmicPrologue.position(chapter: chapter, event: k, lu: lu)
    return ((-p * 3 + 540).truncatingRemainder(dividingBy: 360) - 180, 15)
  }

  /// This moment's own focus, if it has one.
  private func target() -> (Double, Double)? {
    let human = !Diorama.geologic(chapter)
    let ma = human ? 0 : self.ma
    let known = ma <= Double(PaleoCoastlines.oldest)
    let slices = human ? nil : PaleoCoastlines.around(min(ma, Double(PaleoCoastlines.oldest)))
    return focus(DioramaState.build(chapter, event, lu), human: human, slices: slices, known: known).map { ($0.lon, $0.lat) }
  }

  /// Millions of years ago at this moment.
  private var ma: Double {
    let p = CosmicPrologue.position(chapter: chapter, event: event, lu: lu)
    return CosmicPrologue.yearsAgo(at: p) / 1e6
  }

  private struct Globe {
    let c: CGPoint, r: CGFloat
    let view: SIMD3<Double>, east: SIMD3<Double>, north: SIMD3<Double>

    /// Projects a point on the sphere; points on the far side are pulled onto the rim.
    func project(_ v: SIMD3<Double>) -> (CGPoint, Bool) {
      let x = (v * east).sum(), y = (v * north).sum(), z = (v * view).sum()
      if z >= 0 { return (CGPoint(x: c.x + CGFloat(x) * r, y: c.y - CGFloat(y) * r), true) }
      let len = max(1e-9, (x * x + y * y).squareRoot())
      return (CGPoint(x: c.x + CGFloat(x / len) * r, y: c.y - CGFloat(y / len) * r), false)
    }

    /// The pieces as one path (so tiles' shared edges don't show as seams).
    func path(_ pieces: [[SIMD3<Double>]]) -> Path {
      var path = Path()
      for piece in pieces {
        var any = false
        var sub = Path()
        for (k, v) in piece.enumerated() {
          let (pt, vis) = project(v)
          any = any || vis
          if k == 0 { sub.move(to: pt) } else { sub.addLine(to: pt) }
        }
        if any { sub.closeSubpath(); path.addPath(sub) }
      }
      return path
    }

    /// A line along great circles through `points`, `progress` of the way; hidden stretches skipped.
    func line(_ points: [SIMD3<Double>], progress: Double) -> (Path, CGPoint?) {
      var all: [SIMD3<Double>] = []
      for k in 1..<max(1, points.count) {
        let a = points[k - 1], b = points[k]
        let angle = acos(max(-1, min(1, (a * b).sum())))
        let n = max(2, Int(angle / 0.03))
        for s in 0..<n {
          let t = Double(s) / Double(n)
          if angle < 1e-6 { all.append(a); continue }
          all.append((a * sin((1 - t) * angle) + b * sin(t * angle)) / sin(angle))
        }
      }
      if let last = points.last { all.append(last) }
      let upto = Int(Double(all.count - 1) * progress)
      var path = Path(), started = false, tip: CGPoint?
      for (k, v) in all.enumerated() where k <= upto {
        let (pt, vis) = project(v)
        if vis { if started { path.addLine(to: pt) } else { path.move(to: pt); started = true } } else { started = false }
        if k == upto { tip = vis ? pt : nil }
      }
      return (path, tip)
    }

    /// A circle on the sphere around `center`, `radius` radians across.
    func cap(_ center: SIMD3<Double>, _ radius: Double) -> Path {
      let up = abs(center.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(1, 0, 0)
      var u = SIMD3(center.y * up.z - center.z * up.y, center.z * up.x - center.x * up.z, center.x * up.y - center.y * up.x)
      u /= max(1e-9, (u * u).sum().squareRoot())
      let w = SIMD3(center.y * u.z - center.z * u.y, center.z * u.x - center.x * u.z, center.x * u.y - center.y * u.x)
      var path = Path()
      for k in 0...36 {
        let a = Double(k) / 36 * 2 * .pi
        let (pt, _) = project(center * cos(radius) + (u * cos(a) + w * sin(a)) * sin(radius))
        if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
      }
      path.closeSubpath()
      return path
    }
  }

  /// Rough outlines (longitude, latitude) of the spreads, by label: each at its greatest extent.
  static let regions: [String: [(Double, Double)]] = [
    "Neanderthal ancestors": [(-10, 36), (-10, 44), (-5, 50), (5, 53), (15, 55), (30, 55), (45, 52), (60, 50), (75, 45), (75, 38),
                              (60, 35), (45, 33), (35, 31), (25, 35), (10, 37), (0, 36)],
    "Fertile Crescent": [(31, 30), (34, 33), (36, 36.5), (40, 37.5), (44, 37.5), (47, 35), (48, 31), (47, 29.5), (44.5, 31), (42, 33.5),
                         (39, 35), (37, 34), (35, 31.5), (33, 30)],
    "Egypt": [(29.5, 31.6), (32.5, 31.4), (32.4, 30), (31.6, 28), (32.9, 25), (33.2, 22), (31.5, 21.8), (31.2, 24), (30.4, 27.5), (30.6, 30)],
    "Akkad": [(38, 36.5), (42, 37.5), (46, 35.5), (48, 31.5), (47, 29.8), (44, 31.5), (41, 33.5), (38, 35)],
    "Shang": [(110, 32), (110, 37), (114, 38.5), (118, 37), (117, 34), (114, 32)],
    "Zhou": [(105, 33), (105, 38), (112, 40), (119, 38), (121, 35), (118, 31), (112, 30), (107, 31)],
    "Persia": [(22, 40), (26, 42), (35, 41), (42, 41), (50, 40), (60, 40), (68, 42), (72, 38), (72, 30), (68, 24), (62, 25), (56, 25.5),
               (52, 27), (48, 29.5), (44, 30), (37, 29), (34, 27), (31, 24), (25, 30), (28, 36)],
    "Maurya": [(66, 30), (70, 35), (75, 35), (80, 30), (88, 27), (92, 25), (88, 21), (84, 18), (80, 14), (77, 13), (74, 14), (72, 20),
               (68, 23), (64, 25)],
    "Qin": [(103, 30), (103, 36), (108, 40), (117, 41), (121, 40), (122, 37), (121, 31), (119, 26), (116, 23), (110, 22), (106, 25)],
    "Han": [(75, 40), (80, 43), (90, 43), (100, 42), (110, 42), (118, 42), (124, 41), (126, 38), (122, 32), (121, 28), (118, 24), (111, 21),
            (106, 18), (104, 22), (100, 25), (98, 28), (95, 35), (90, 38), (83, 38)],
    "Rome": [(-9, 37), (-9, 43), (-5, 44), (-2, 49), (-5, 50), (-4, 55.5), (0, 55), (2, 51), (6, 51.5), (8, 49), (12, 48), (16, 48),
             (20, 46), (27, 47), (30, 46), (37, 45), (41, 41), (44, 40), (43, 37), (40, 33), (36, 30), (34, 27), (33, 22), (30, 22),
             (29, 25), (25, 31), (20, 31), (15, 32), (10, 33), (10, 35), (5, 36), (-2, 35), (-6, 35)],
    "Christianity": [(-9, 37), (-9, 43), (-2, 48), (2, 51), (8, 50), (14, 47), (20, 45), (27, 45), (34, 42), (40, 41), (45, 41), (45, 38),
                     (40, 34), (36, 30), (35, 25), (38, 15), (40, 9), (36, 8), (33, 15), (31, 22), (29, 25), (25, 31), (15, 32),
                     (10, 34), (5, 36), (-2, 35), (-6, 35)],
    "Gupta": [(72, 28), (76, 31), (80, 30), (86, 27), (90, 25), (88, 22), (83, 21), (80, 20), (76, 21), (72, 22), (70, 24)],
    "Islam": [(-9, 37), (-9, 43), (-2, 43.5), (2, 42), (-1, 38), (10, 37), (11, 33), (20, 31), (25, 31.5), (30, 31.5), (33, 31.5),
              (36, 37), (40, 38), (44, 41), (48, 42), (55, 40), (60, 43), (68, 42), (73, 38), (71, 33), (70, 26), (66, 24), (58, 24),
              (55, 22), (52, 17), (45, 12.5), (43, 15), (39, 21), (35, 28), (33, 22), (31, 22), (25, 27), (15, 30), (10, 30),
              (-1, 30), (-10, 29)],
    "Mongol Empire": [(22, 49), (30, 57), (45, 58), (60, 58), (75, 55), (90, 53), (105, 53), (120, 52), (135, 48), (130, 42), (125, 40),
                      (122, 37), (121, 30), (118, 24), (110, 21), (102, 22), (98, 26), (92, 28), (80, 33), (70, 36), (62, 30), (56, 26),
                      (50, 30), (45, 32), (40, 37), (36, 40), (30, 45), (24, 46)],
    "Protestant Reformation": [(-6, 50), (-5, 58.5), (5, 62), (10, 64), (20, 68.5), (28, 70), (30, 66), (28, 60), (22, 56), (18, 54),
                               (15, 50.5), (12, 48), (8, 47), (6, 46.5), (5, 49), (3, 51.5), (1, 51)],
    "Aztec": [(-101, 21), (-97, 22), (-95, 19), (-92, 16.5), (-94, 15.5), (-97, 15.5), (-100, 17), (-102, 19)],
    "Inca": [(-80.5, -1), (-78, 1), (-75, -3), (-74, -8), (-71, -12), (-68, -15), (-66, -19), (-66, -23), (-68, -27), (-70, -33),
             (-71.5, -35), (-73, -30), (-71, -24), (-71, -18), (-76, -14), (-79, -7), (-81, -4)],
  ]

  /// A region on the globe: inside `outline` (longitude, latitude), and within reach of where it began
  /// (`from`), the reach growing with `progress` until it covers the whole outline.
  static func regionImage(size: Int, view: SIMD3<Double>, east: SIMD3<Double>, north: SIMD3<Double>, outline: [(Double, Double)],
                          from: SIMD3<Double>, progress: Double, color: Color, opacity: Double) -> CGImage? {
    guard size > 2, progress > 0 else { return nil }
    let corners = outline.map { PaleoCoastlines.vector($0.0, $0.1) }
    let farthest = corners.map { acos(max(-1, min(1, ($0 * from).sum()))) }.max() ?? 0
    let reach = cos(min(.pi, (farthest + 0.05) * progress))
    let rgb = NSColor(color).usingColorSpace(.deviceRGB) ?? .white
    let (cr, cg, cb) = (rgb.redComponent, rgb.greenComponent, rgb.blueComponent)
    var px = [UInt8](repeating: 0, count: size * size * 4)
    for j in 0..<size {
      for i in 0..<size {
        let x = (Double(i) + 0.5) / Double(size) * 2 - 1, y = 1 - (Double(j) + 0.5) / Double(size) * 2
        let rr = x * x + y * y
        guard rr < 1 else { continue }
        let v = east * x + north * y + view * (1 - rr).squareRoot()
        guard (v * from).sum() >= reach else { continue }
        let lon = atan2(v.y, v.x) * 180 / .pi, lat = asin(max(-1, min(1, v.z))) * 180 / .pi
        // Inside the outline (even-odd ray cast).
        var inside = false
        var a = outline[outline.count - 1]
        for b in outline {
          if (b.1 > lat) != (a.1 > lat), lon < (a.0 - b.0) * (lat - b.1) / (a.1 - b.1) + b.0 { inside.toggle() }
          a = b
        }
        guard inside else { continue }
        let k = (j * size + i) * 4
        px[k] = UInt8(255 * cr * opacity); px[k + 1] = UInt8(255 * cg * opacity); px[k + 2] = UInt8(255 * cb * opacity)
        px[k + 3] = UInt8(255 * opacity)
      }
    }
    return px.withUnsafeMutableBytes { buf in
      CGContext(data: buf.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }
  }

  /// The ice sheets as seen on the globe: everything within `north` / `south` degrees of the poles.
  static func iceImage(size: Int, view: SIMD3<Double>, east: SIMD3<Double>, north up: SIMD3<Double>,
                       north: Double, south: Double, opacity: Double) -> CGImage? {
    guard size > 2, north > 0 || south > 0 else { return nil }
    var px = [UInt8](repeating: 0, count: size * size * 4)
    let soft = 4.0  // degrees of fringe
    for j in 0..<size {
      for i in 0..<size {
        let x = (Double(i) + 0.5) / Double(size) * 2 - 1, y = 1 - (Double(j) + 0.5) / Double(size) * 2
        let rr = x * x + y * y
        guard rr < 1 else { continue }
        let v = east * x + up * y + view * (1 - rr).squareRoot()
        let lat = asin(max(-1, min(1, v.z))) * 180 / .pi
        // Degrees inside each sheet (negative outside).
        let inside = max(north > 0 ? (lat - (90 - north)) : -99, south > 0 ? ((-90 + south) - lat) : -99)
        guard inside > -soft else { continue }
        let a = (inside >= 0 ? 0.92 : 0.92 * (1 + inside / soft)) * opacity
        let k = (j * size + i) * 4
        // Premultiplied RGBA, a bluish white.
        px[k] = UInt8(min(255, 242 * a)); px[k + 1] = UInt8(min(255, 247 * a)); px[k + 2] = UInt8(min(255, 255 * a)); px[k + 3] = UInt8(min(255, 255 * a))
      }
    }
    return px.withUnsafeMutableBytes { buf in
      CGContext(data: buf.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }
  }

  private func place(_ name: String) -> SIMD3<Double>? {
    Diorama.places[name].map { PaleoCoastlines.vector($0.0, $0.1) }
  }

  private static func lonLat(_ v: SIMD3<Double>) -> (Double, Double) {
    (atan2(v.y, v.x) * 180 / .pi, asin(max(-1, min(1, v.z))) * 180 / .pi)
  }

  /// What to face: the current event's place in the human era; the gathered land in deep time.
  private func focus(_ st: DioramaState, human: Bool, slices: (PaleoCoastlines.Slice, PaleoCoastlines.Slice, Double)?, known: Bool) -> (lon: Double, lat: Double, weight: Double)? {
    if let f = st.focus, f.lon == 80 { return (80, 20, f.weight) }
    if st.impact != nil, let f = st.focus { return (f.lon, Diorama.chicxulub.lat, f.weight) }
    let ramp = 1.0
    if human {
      if let route = st.routes.last(where: \.current) {
        let i = min(route.points.count - 1, Int(Double(route.points.count - 1) * route.progress + 0.5))
        if let v = place(route.points[i]) { let ll = Self.lonLat(v); return (ll.0, ll.1, ramp) }
      }
      if let sp = st.spreads.last(where: \.current), let v = place(sp.place) { let ll = Self.lonLat(v); return (ll.0, ll.1, ramp) }
      if let pl = st.plagues.last, let v = place(pl.0) { let ll = Self.lonLat(v); return (ll.0, ll.1, ramp) }
      if let dot = st.dots.last, let v = place(dot.0) { let ll = Self.lonLat(v); return (ll.0, ll.1, 0.6) }
      // Nothing happening right now: keep looking at the latest place something did, rather than
      // drifting.
      if let route = st.routes.last, let p = route.points.last, let v = place(p) { let ll = Self.lonLat(v); return (ll.0, ll.1, 0.5) }
      if let sp = st.spreads.last, let v = place(sp.place) { let ll = Self.lonLat(v); return (ll.0, ll.1, 0.5) }
      return nil
    }
    guard let (a, b, f) = slices, known else { return nil }
    var v = a.centroid * (1 - f) + b.centroid * f
    v /= max(1e-9, (v * v).sum().squareRoot())
    let ll = Self.lonLat(v)
    return (ll.0, ll.1, 1)
  }

  private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ st: DioramaState, _ time: Double) {
    let human = !Diorama.geologic(chapter)
    let ma = human ? 0 : self.ma
    let known = ma <= Double(PaleoCoastlines.oldest)
    // (Before the oldest reconstruction, its land shows through as the young Earth fades away.)
    let slices = human ? nil : PaleoCoastlines.around(min(ma, Double(PaleoCoastlines.oldest)))

    let (lonDeg, latDeg) = Self.facing(chapter: chapter, event: event, lu: lu)
    let lon0 = lonDeg * .pi / 180, lat0 = latDeg * .pi / 180
    let g = Globe(c: CGPoint(x: size.width / 2, y: size.height / 2 - 2), r: min(size.width, size.height) * 0.41,
                  view: SIMD3(cos(lat0) * cos(lon0), cos(lat0) * sin(lon0), sin(lat0)),
                  east: SIMD3(-sin(lon0), cos(lon0), 0),
                  north: SIMD3(-sin(lat0) * cos(lon0), -sin(lat0) * sin(lon0), cos(lat0)))
    let c = g.c, r = g.r

    // Space glow, then the ocean, lit from the upper left.
    ctx.circle(c, r + 6, Color(red: 0.4, green: 0.6, blue: 1).opacity(0.25))
    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
             with: .radialGradient(Gradient(colors: [Color(red: 0.2, green: 0.45, blue: 0.8), Color(red: 0.05, green: 0.18, blue: 0.42)]),
                                   center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.35), startRadius: 0, endRadius: r * 1.4))
    for lat in stride(from: -60.0, through: 60, by: 30) {
      var path = Path(); var started = false
      for lon in stride(from: -180.0, through: 180, by: 6) {
        let (pt, vis) = g.project(PaleoCoastlines.vector(lon, lat))
        if vis { if started { path.addLine(to: pt) } else { path.move(to: pt); started = true } } else { started = false }
      }
      ctx.stroke(path, with: .color(.white.opacity(0.08)), lineWidth: 0.5)
    }

    // Land: today's, or reconstructed for the time, crossfading between 10-million-year slices.
    // Bare rock until plants reach land (~470 Ma), green once forests have spread (~380 Ma).
    let green = 1 - smooth(ma, 380, 480)
    let rgb = (0.55 - 0.05 * green, 0.45 + 0.1 * green, 0.35)
    let land = Color(red: rgb.0, green: rgb.1, blue: rgb.2)
    if human {
      ctx.fill(g.path(Self.present), with: .color(land))
    } else if slices != nil {
      // Sampled from the reconstructed land masks, blending between slices as time moves.
      let px = Int(r * 2)
      if let img = PaleoCoastlines.globeImage(ma: min(ma, Double(PaleoCoastlines.oldest)), view: g.view, east: g.east,
                                              north: g.north, size: px, color: rgb, opacity: 1) {
        ctx.draw(Image(decorative: img, scale: 1), in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
      }
    }

    // Before the reconstructions begin (1 billion years ago): the same young, ocean-covered Earth the
    // Earth and Moon chapter ended on (Moon and all), blending into the reconstructed continents.
    let early = human ? 0 : smooth(ma, Double(PaleoCoastlines.oldest), Double(PaleoCoastlines.oldest) + 150)
    if early > 0 {
      var layer = ctx
      layer.opacity = early
      EarthBirthView.paint(layer, size, u: 1, time: time, stars: false)
    }

    // Ice, impacts, routes, empires, plagues, places.
    if st.iceCaps > 0 {
      // How far the ice reaches from each pole (degrees): nearly to the equator in a Snowball Earth,
      // just Antarctica when its sheet first forms, and down to ~50°N / 60°S in the ice ages.
      let reach: (north: Double, south: Double) = human ? (40, 30) : ma > 600 ? (72, 72) : ma > 5 ? (0, 26) : (40, 30)
      // Drawn pixel by pixel over the disc (like the land), so the sheets' edges are right from any
      // angle, softened over a few degrees.
      if let img = Self.iceImage(size: Int(r * 2), view: g.view, east: g.east, north: g.north,
                                 north: reach.north * st.iceCaps, south: reach.south * st.iceCaps, opacity: st.iceCaps) {
        ctx.draw(Image(decorative: img, scale: 1), in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
      }
    }
    if let b = st.bombard {
      for k in 0..<14 where seeded(k, 52) < b * 1.4 {
        let (pt, vis) = g.project(PaleoCoastlines.vector(seeded(k, 53) * 360 - 180, seeded(k, 54) * 120 - 60))
        if vis { ctx.circle(pt, 3 + 3 * CGFloat(seeded(k, 55)), .orange); ctx.ring(pt, 8, .orange.opacity(0.5), 1) }
      }
    }
    if let u = st.impact {
      let site = PaleoCoastlines.vector(Diorama.chicxulub.lon, Diorama.chicxulub.lat)
      let (pt, _) = g.project(site)
      let hit = Diorama.impactAt
      // In from the upper right, trailing fire.
      let fly = smooth(u, hit - 0.14, hit)
      if fly > 0 && u < hit {
        let from = CGPoint(x: c.x + r * 1.15, y: c.y - r * 1.2)
        let at = CGPoint(x: from.x + (pt.x - from.x) * CGFloat(fly), y: from.y + (pt.y - from.y) * CGFloat(fly))
        let tail = CGPoint(x: at.x + (from.x - pt.x) * 0.22, y: at.y + (from.y - pt.y) * 0.22)
        var trail = Path()
        trail.move(to: tail)
        trail.addLine(to: at)
        ctx.stroke(trail, with: .linearGradient(Gradient(colors: [.clear, .orange]), startPoint: tail, endPoint: at),
                   style: StrokeStyle(lineWidth: 4, lineCap: .round))
        ctx.circle(at, 7, .orange.opacity(0.5))
        ctx.circle(at, 3.5, .white)
      }
      if u >= hit {
        // The flash, the blast spreading over the globe, and the dust that follows it round.
        let dust = smooth(u, hit + 0.04, 0.9)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                 with: .color(Color(red: 0.2, green: 0.13, blue: 0.08).opacity(0.5 * dust)))
        let blast = smooth(u, hit, 0.92)
        ctx.stroke(g.cap(site, max(0.01, 1.3 * blast)), with: .color(.orange.opacity(0.85 * (1 - blast))), lineWidth: 2.5)
        let flash = 1 - smooth(u, hit, hit + 0.12)
        if flash > 0 {
          let fr = r * (0.25 + 0.5 * CGFloat(1 - flash))
          ctx.fill(Path(ellipseIn: CGRect(x: pt.x - fr, y: pt.y - fr, width: 2 * fr, height: 2 * fr)),
                   with: .radialGradient(Gradient(colors: [.white.opacity(flash), .orange.opacity(0.7 * flash), .clear]), center: pt, startRadius: 0, endRadius: fr))
        }
        ctx.circle(pt, 5, .orange)
        ctx.circle(pt, 2.5, .yellow)
        ctx.text("Chicxulub", at: CGPoint(x: pt.x, y: pt.y + 14), size: 9)
      }
    }
    if let hit = st.collide {
      let (name, prog) = hit
      let (pt, vis) = g.project(PaleoCoastlines.vector(78, 14 - 12 * (1 - prog)))
      if vis { ctx.ring(pt, 10, .yellow.opacity(0.8), 2); ctx.text("\(name) meets Asia", at: CGPoint(x: pt.x, y: pt.y + 18), size: 9) }
    }
    // Empires, faiths and cultures: their real extent (an outline of it, on land only), filling in
    // outward from where they began.
    var onLand = ctx
    if human { onLand.clip(to: g.path(Self.present)) }
    for sp in st.spreads {
      guard let v = place(sp.place) else { continue }
      // Past ones linger a few events, fading (an empire's moment passes), then are gone.
      let fade = sp.current ? 1 : max(0, 1 - (sp.age - 1) / 3)
      guard fade > 0 else { continue }
      if let outline = Self.regions[sp.label],
        let img = Self.regionImage(size: Int(r * 2), view: g.view, east: g.east, north: g.north, outline: outline,
                                   from: v, progress: sp.progress, color: sp.color, opacity: sp.current ? 0.6 : 0.32 * fade) {
        onLand.draw(Image(decorative: img, scale: 1), in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
      } else {
        ctx.fill(g.cap(v, max(0.005, sp.radius * 2 * .pi * sp.progress)), with: .color(sp.color.opacity(sp.current ? 0.6 : 0.3 * fade)))
      }
      let (pt, vis) = g.project(v)
      if vis && (sp.current || sp.progress >= 1) { ctx.text(sp.label, at: CGPoint(x: pt.x, y: pt.y - 10), size: 9, opacity: sp.current ? 1 : 0.6 * fade) }
    }
    for route in st.routes {
      let pts = route.points.compactMap(place)
      guard pts.count > 1 else { continue }
      let (path, tip) = g.line(pts, progress: route.progress)
      if route.current { ctx.stroke(path, with: .color(.black.opacity(0.35)), style: StrokeStyle(lineWidth: 5.5, lineCap: .round)) }
      ctx.stroke(path, with: .color(route.color.opacity(route.current ? 1 : 0.55)),
                 style: StrokeStyle(lineWidth: route.current ? 3.5 : 1.8, lineCap: .round, dash: route.current ? [] : [3, 3]))
      if route.current, route.progress < 1, let tip { ctx.circle(tip, 4, route.color) }
    }
    // Places: the current event's labelled; earlier ones a fading dot, then gone, so labels don't
    // pile up (two at once alternate above and below their dots).
    var labelled = 0
    for (name, label, prog, age) in st.dots {
      guard let v = place(name) else { continue }
      let (pt, vis) = g.project(v)
      guard vis else { continue }
      if age < 0.001 {
        ctx.circle(pt, 3.5, Color.yellow.opacity(prog))
        ctx.text(label, at: CGPoint(x: pt.x, y: pt.y + (labelled % 2 == 0 ? -9 : 11)), size: 8, opacity: prog)
        labelled += 1
      } else {
        let fade = max(0, 1 - age / 3)
        if fade > 0 { ctx.circle(pt, 2.5, Color.yellow.opacity(0.6 * fade)) }
      }
    }
    for (name, u) in st.plagues {
      guard let v = place(name) else { continue }
      let (pt, vis) = g.project(v)
      guard vis else { continue }
      for k in 0..<3 {
        let ph = (time * 0.6 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
        ctx.ring(pt, CGFloat(ph) * 30 * CGFloat(0.5 + u), Color.red.opacity(1 - ph), 2)
      }
    }
    if let j = st.join, let v = place("panama") {
      let (pt, vis) = g.project(v)
      if vis { ctx.ring(pt, 10 * CGFloat(j.1), .yellow, 2) }
    }

    // Night on the right-hand side.
    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
             with: .linearGradient(Gradient(colors: [.clear, .clear, .black.opacity(0.5)]), startPoint: CGPoint(x: c.x - r, y: c.y), endPoint: CGPoint(x: c.x + r, y: c.y)))
    if st.core > 0 {
      ctx.circle(c, r * 0.2 * CGFloat(st.core), Color(red: 1, green: 0.8, blue: 0.4).opacity(0.9))
      for k in 0..<4 {
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r * (0.6 + 0.15 * CGFloat(k)), y: c.y - r * 1.2, width: r * (1.2 + 0.3 * CGFloat(k)), height: r * 2.4)),
                   with: .color(.cyan.opacity(0.35 * st.core)), lineWidth: 1)
      }
    }
    ctx.ring(c, r, .white.opacity(0.2), 1)

    // Caption: the time and, in deep time, the supercontinent of the day.
    var caption: String?
    if !human {
      if early >= 1 {
        caption = nil
      } else if !known {
        caption = "Rodinia assembling · \(Int(ma.rounded())) million years ago"
      } else {
        let name = ma >= 750 ? "Rodinia" : ma >= 600 ? "Rodinia breaking up" : ma > 335 ? "Gondwana" : ma >= 175 ? "Pangaea" : ma >= 100 ? "Pangaea breaking up" : nil
        caption = (name.map { "\($0) · " } ?? "") + "\(Int(ma.rounded())) million years ago"
      }
    }
    if st.core > 0 { caption = "inner core & magnetic field" }
    if let j = st.join { caption = j.0 }
    if let caption { ctx.text(caption, at: CGPoint(x: c.x, y: size.height - 9), size: 10, opacity: 0.9) }
  }
}

/// The ape family tree (a branch per split) or a hominin brain-size gauge.
struct DioramaGadget: View {
  let chapter: Int
  let event: Int
  let lu: Double

  var body: some View {
    let st = DioramaState.build(chapter, event, lu)
    Canvas { ctx, size in
      if chapter == 15 {
        let trunkX = size.width * 0.15
        var trunk = Path()
        trunk.move(to: CGPoint(x: trunkX, y: size.height - 8))
        trunk.addLine(to: CGPoint(x: trunkX, y: 10))
        ctx.stroke(trunk, with: .color(Desk.text(0.6)), lineWidth: 2)
        for (k, b) in st.branches.enumerated() {
          let y = size.height - 16 - CGFloat(k) * (size.height - 26) / 7
          var branch = Path()
          branch.move(to: CGPoint(x: trunkX, y: y))
          branch.addLine(to: CGPoint(x: trunkX + (size.width * 0.25) * CGFloat(b.1), y: y - 6))
          ctx.stroke(branch, with: .color(.green.opacity(0.9)), lineWidth: 2)
          ctx.draw(Text(b.0).font(.system(size: 10)).foregroundColor(Desk.text(b.1)), at: CGPoint(x: trunkX + size.width * 0.27, y: y - 6), anchor: .leading)
        }
      } else {
        let cc = st.brain
        let maxCC = 1500.0
        let bar = CGRect(x: 12, y: size.height / 2 - 8, width: size.width - 24, height: 16)
        ctx.fill(Path(roundedRect: bar, cornerRadius: 8), with: .color(Desk.text(0.12)))
        ctx.fill(Path(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * CGFloat(cc / maxCC), height: bar.height), cornerRadius: 8), with: .color(.pink))
        ctx.draw(Text("\(Int(cc)) cc").font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundColor(Desk.text), at: CGPoint(x: size.width / 2, y: bar.minY - 18))
        ctx.draw(Text("chimp ~400 · modern human ~1,350").font(.system(size: 9)).foregroundColor(Desk.text(0.5)), at: CGPoint(x: size.width / 2, y: bar.maxY + 14))
      }
    }
    .padding(6)
  }
}
