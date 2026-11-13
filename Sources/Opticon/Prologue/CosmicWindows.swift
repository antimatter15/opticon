import SwiftUI

// More of the make-believe desktop's windows (see `Artifact`): a service status page for the Late Bronze
// Age Collapse, Copernicus as a settings pane, the Columbian Exchange as a file transfer, and the screen
// the universe starts up on.

/// The Late Bronze Age Collapse (~1200 to 1150 BCE) as a service status page: the kingdoms of the
/// eastern Mediterranean, which traded and wrote to each other as one system, go from Operational to
/// Outage one after another as the event goes on; below, the incident's updates.
struct BronzeStatus: View {
  let t: Double

  private enum Level { case up, degraded, down }
  /// Name, what happened, how it ends up, and when in the event (0…1) it gets there.
  private static let services: [(name: String, detail: String, level: Level, at: Double)] = [
    ("Tin supply (Afghanistan → the Mediterranean)", "No tin, no bronze", .down, 0.12),
    ("Ugarit", "Last message: “the enemy's ships came; my cities were burned.” Never rebuilt", .down, 0.22),
    ("Hittite Empire", "Hattusa burned and abandoned, ~1180 BCE", .down, 0.31),
    ("Mycenaean palaces", "Pylos, Mycenae, Tiryns destroyed; writing lost in Greece for 400 years", .down, 0.40),
    ("Cyprus copper", "Cities sacked; smelting carries on at a fraction", .degraded, 0.48),
    ("Egypt (New Kingdom)", "Repels the Sea Peoples at the Delta, ~1177 BCE; loses its empire", .degraded, 0.56),
    ("Assyria", "Shrinks back to its heartland", .degraded, 0.63),
    ("Phoenician ports (Tyre, Byblos)", "Still trading. They'll have an alphabet for you shortly", .up, 2),
  ]
  private static let updates: [(label: String, text: String, at: Double)] = [
    ("Investigating", "Drought, earthquakes, famine, and raiders the Egyptians call the Sea Peoples.", 0.2),
    ("Identified", "No single cause. Every kingdom depended on all the others.", 0.55),
    ("Update", "Estimated time to recovery: about 400 years.", 0.74),
  ]

  static let searchText = ["status.bronze-age.net", "Bronze Age Status", "Major outage", "Outage", "Degraded", "Operational"]
    + services.flatMap { [$0.name, $0.detail] } + updates.map { "\($0.label): \($0.text)" }

  private static let green = Color(red: 0.18, green: 0.65, blue: 0.32), amber = Color(red: 0.9, green: 0.58, blue: 0.1), red = Color(red: 0.84, green: 0.22, blue: 0.2)

  private func level(_ k: Int) -> Level { t >= Self.services[k].at ? Self.services[k].level : .up }

  var body: some View {
    let levels = Self.services.indices.map(level)
    let down = levels.filter { $0 == .down }.count, hurt = levels.filter { $0 != .up }.count
    let banner: (String, Color) = down >= 3 ? ("Major outage", Self.red) : hurt > 0 ? ("Partial outage", Self.amber) : ("All systems operational", Self.green)
    VStack(spacing: 0) {
      BrowserBar(url: "status.bronze-age.net")
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Bronze Age Status").font(.system(size: 17, weight: .bold))
          Spacer()
          Text("Eastern Mediterranean · ~1200 to 1150 BCE").font(.system(size: 10)).foregroundStyle(Color(white: 0.45))
        }
        HStack(spacing: 8) {
          Image(systemName: banner.1 == Self.green ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
          Text(banner.0).font(.system(size: 13, weight: .semibold))
          Spacer()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 6).fill(banner.1))
        VStack(spacing: 0) {
          ForEach(Self.services.indices, id: \.self) { k in
            let s = Self.services[k], l = levels[k]
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              VStack(alignment: .leading, spacing: 1) {
                Text(s.name).font(.system(size: 12, weight: .medium))
                if l != .up || s.level == .up {
                  Text(s.detail).font(.system(size: 10)).foregroundStyle(Color(white: 0.4)).lineLimit(1).minimumScaleFactor(0.8)
                }
              }
              Spacer(minLength: 6)
              Text(l == .down ? "Outage" : l == .degraded ? "Degraded" : "Operational")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(l == .down ? Self.red : l == .degraded ? Self.amber : Self.green)
            }
            .padding(.horizontal, 10).frame(height: 31)
            .overlay(alignment: .bottom) { if k < Self.services.count - 1 { Rectangle().fill(Color(white: 0.88)).frame(height: 1) } }
          }
        }
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(white: 0.82)))
        VStack(alignment: .leading, spacing: 4) {
          ForEach(Array(Self.updates.enumerated()), id: \.offset) { _, u in
            (Text(u.label + " — ").bold() + Text(u.text)).font(.system(size: 11))
              .fixedSize(horizontal: false, vertical: true)
              .opacity(smooth(t, u.at, u.at + 0.08))
          }
        }
        Spacer(minLength: 0)
      }
      .foregroundStyle(.black)
      .padding(.horizontal, 16).padding(.vertical, 12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }
}

/// A browser's toolbar, under the window's title bar and of a piece with it (light or dark with the
/// Mac): back and forward, the address in its field (a lock for a secure page), and share.
struct BrowserBar: View {
  let url: String
  var secure = true
  /// How far the page has loaded (0…1): a thin blue line under the bar until it's done.
  var load = 1.0

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "chevron.left")
        Image(systemName: "chevron.right").opacity(0.4)
        HStack(spacing: 5) {
          Image(systemName: secure ? "lock.fill" : "lock.open").font(.system(size: 9)).foregroundStyle(Desk.text(0.5))
          Text(url).font(.system(size: 11)).foregroundStyle(Desk.text(0.9)).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 7).fill(Desk.text(0.09)))
        Image(systemName: "arrow.clockwise")
        Image(systemName: "square.and.arrow.up")
      }
      .font(.system(size: 12, weight: .medium)).foregroundStyle(Desk.text(0.6))
      .padding(.horizontal, 12).frame(height: 38)
      .background(Desk.gray(0.22))
      .overlay(alignment: .bottom) { Rectangle().fill(Desk.text(0.12)).frame(height: 1) }
      GeometryReader { g in Rectangle().fill(Color.blue).frame(width: g.size.width * load, height: 2).opacity(load < 1 ? 1 : 0) }.frame(height: 2)
    }
  }
}

/// Copernicus's De revolutionibus (1543) as a settings pane: "Centre of the universe", switched from
/// Earth (Ptolemy's arrangement, the default for 1,400 years) to the Sun as the event goes on, with
/// the planets rearranging in the preview.
struct HeliocentricSettings: View {
  let t: Double
  /// When in the event the cursor clicks "Sun", and where that radio button is in the window (as a
  /// fraction of its size, from its center).
  static let clickAt = 0.5
  static let sunRadio = CGPoint(x: -0.196, y: -0.068)

  static let searchText = ["Solar System", "Centre of the universe", "Earth: Ptolemy, the default since ~150 CE", "Sun: Copernicus, De revolutionibus, 1543",
                           "Keep orbits perfectly circular (Kepler changes this in 1609.)", "Privacy & Heresy", "Calendar (Julian)", "Astrology",
                           "Astronomy must restart for this to take effect (about 150 years).", "This setting was blocked by your administrator from 1616 to 1835."]

  private func radio(_ on: Bool, _ title: String, _ note: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      ZStack {
        Circle().stroke(Desk.text(0.45), lineWidth: 1).frame(width: 13, height: 13)
        if on { Circle().fill(Color.accentColor).frame(width: 13, height: 13); Circle().fill(.white).frame(width: 5, height: 5) }
      }
      .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.system(size: 13))
        Text(note).font(.system(size: 10)).foregroundStyle(Desk.text(0.55))
      }
    }
  }

  var body: some View {
    // (The radio button flips when the cursor clicks it; the preview takes a moment to rearrange.)
    let chosen = t >= Self.clickAt
    let sun = smooth(t, Self.clickAt, Self.clickAt + 0.2)  // 0 Earth in the middle … 1 the Sun
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 3) {
        ForEach([("gearshape", "General"), ("calendar", "Calendar (Julian)"), ("moon.stars", "Astrology"), ("sun.max", "Solar System"), ("lock", "Privacy & Heresy")], id: \.1) { row in
          HStack(spacing: 7) {
            Image(systemName: row.0).font(.system(size: 11)).frame(width: 16)
            Text(row.1).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 0)
          }
          .foregroundStyle(row.1 == "Solar System" ? Color.white : Desk.text(0.85))
          .padding(.horizontal, 8).frame(height: 24)
          .background(RoundedRectangle(cornerRadius: 5).fill(row.1 == "Solar System" ? Color.accentColor : .clear))
        }
        Spacer()
      }
      .padding(10)
      .frame(width: 172)
      .frame(maxHeight: .infinity)
      .background(Desk.gray(0.17))
      VStack(alignment: .leading, spacing: 12) {
        Text("Solar System").font(.system(size: 17, weight: .semibold))
        HStack(alignment: .top, spacing: 16) {
          VStack(alignment: .leading, spacing: 9) {
            Text("Centre of the universe").font(.system(size: 12, weight: .semibold))
            radio(!chosen, "Earth", "Ptolemy · the default since ~150 CE")
            radio(chosen, "Sun", "Copernicus · De revolutionibus, 1543")
            HStack(spacing: 7) {
              ZStack {
                RoundedRectangle(cornerRadius: 3).fill(Color.accentColor).frame(width: 13, height: 13)
                Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
              }
              Text("Keep orbits perfectly circular").font(.system(size: 12))
            }
            .padding(.top, 4)
            Text("(Kepler changes this in 1609.)").font(.system(size: 10)).foregroundStyle(Desk.text(0.55)).padding(.leading, 20)
          }
          Spacer(minLength: 0)
          Orbits(sun: sun, turn: t)
            .frame(width: 176, height: 176)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.black))
        }
        Spacer(minLength: 0)
        VStack(alignment: .leading, spacing: 4) {
          Label("Astronomy must restart for this to take effect (about 150 years).", systemImage: "arrow.clockwise")
          Label("This setting was blocked by your administrator from 1616 to 1835.", systemImage: "lock.fill")
        }
        .font(.system(size: 11)).foregroundStyle(Desk.text(0.7))
        .opacity(smooth(t, 0.62, 0.74))
      }
      .foregroundStyle(Desk.text)
      .padding(18)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Desk.gray(0.12))
    }
  }

  /// The two arrangements, one fading into the other: everything circling the Earth, or the planets
  /// (the Earth among them, with its Moon) circling the Sun.
  private struct Orbits: View {
    let sun: Double
    let turn: Double
    private static let yellow = Color(red: 1, green: 0.82, blue: 0.25), blue = Color(red: 0.3, green: 0.6, blue: 1)

    var body: some View {
      Canvas { ctx, size in
        // (The first orbit starts clear of the body in the middle and its name.)
        let c = CGPoint(x: size.width / 2, y: size.height / 2), inner: CGFloat = 14, step = (min(size.width, size.height) / 2 - 8 - inner) / 7
        func draw(_ bodies: [(String, Color, CGFloat)], centre: (String, Color), opacity: Double) {
          guard opacity > 0.01 else { return }
          var g = ctx
          g.opacity = opacity
          for (n, b) in bodies.enumerated() {
            let r = inner + step * CGFloat(n + 1)
            g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.22)), lineWidth: 0.7)
            let a = Double(n) * 2.4 + turn * 2.2 / Double(n + 1)
            let at = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            g.fill(Path(ellipseIn: CGRect(x: at.x - b.2, y: at.y - b.2, width: 2 * b.2, height: 2 * b.2)), with: .color(b.1))
            g.draw(Text(b.0).font(.system(size: 7)).foregroundColor(.white.opacity(0.75)), at: CGPoint(x: at.x, y: at.y - b.2 - 5))
          }
          g.fill(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(centre.1))
          g.draw(Text(centre.0).font(.system(size: 7, weight: .bold)).foregroundColor(.white), at: CGPoint(x: c.x, y: c.y + 11))
        }
        let grey = Color(white: 0.7), rust = Color(red: 0.9, green: 0.45, blue: 0.3), tan = Color(red: 0.85, green: 0.7, blue: 0.5)
        draw([("Moon", grey, 2), ("Mercury", grey, 2), ("Venus", tan, 2.5), ("Sun", Self.yellow, 4), ("Mars", rust, 2.5), ("Jupiter", tan, 3.5), ("Saturn", tan, 3)],
             centre: ("Earth", Self.blue), opacity: 1 - sun)
        draw([("Mercury", grey, 2), ("Venus", tan, 2.5), ("Earth", Self.blue, 2.5), ("Mars", rust, 2.5), ("Jupiter", tan, 3.5), ("Saturn", tan, 3)],
             centre: ("Sun", Self.yellow), opacity: sun)
      }
    }
  }
}

/// The Columbian Exchange (from 1492) as a sync between two servers in a terminal, the Old World and
/// the New: crops and animals going each way, a progress bar a line as the event goes on, and the
/// diseases that went one way.
struct ExchangeTransfer: View {
  let t: Double

  /// Name, to the New World (else to the Old), a disease, and when in the event (0…1) it starts.
  private static let items: [(name: String, west: Bool, disease: Bool, at: Double)] = [
    ("maize.seed", false, false, 0.04), ("horses", true, false, 0.08), ("potatoes.tuber", false, false, 0.12),
    ("wheat.seed", true, false, 0.16), ("tomatoes", false, false, 0.20), ("cattle, pigs, sheep", true, false, 0.24),
    ("cacao.bean", false, false, 0.28), ("sugarcane", true, false, 0.32), ("chillies", false, false, 0.36),
    ("honeybees", true, false, 0.40), ("tobacco.leaf", false, false, 0.44),
    ("smallpox", true, true, 0.50), ("measles, flu, typhus", true, true, 0.56),
  ]

  static let searchText = ["rsync -av --progress --both-ways old-world:/ new-world:/", "NO IMMUNITY",
                           "rsync: warning: 2 items had no immunity at the destination: half to nine-tenths of the people there die",
                           "sent: potatoes and maize now feed Europe, Africa and China; horses remake the Plains",
                           "rsync: this transfer can't be cancelled or undone"] + items.map(\.name)

  var body: some View {
    let amber = Color(red: 0.95, green: 0.8, blue: 0.35), red = Color(red: 0.95, green: 0.4, blue: 0.35)
    VStack(alignment: .leading, spacing: 2.5) {
      (Text("columbus@old-world").foregroundColor(Color(red: 0.45, green: 0.85, blue: 0.45)) + Text(" ~ % ").foregroundColor(Color(white: 0.6))
        + Text("rsync -av --progress --both-ways old-world:/ new-world:/").foregroundColor(.white))
      Text("building file list ... 2 worlds, apart for 15,000 years").foregroundStyle(Color(white: 0.55))
      ForEach(Self.items.indices, id: \.self) { k in
        let item = Self.items[k]
        if t >= item.at - 0.02 {
          let done = smooth(t, item.at, item.at + 0.22)
          let cells = 22, full = Int((done * Double(cells)).rounded(.down))
          let bar = String(repeating: "=", count: max(0, full - (done < 1 && full > 0 ? 1 : 0))) + (done < 1 && full > 0 ? ">" : "") + String(repeating: " ", count: cells - full)
          let color: Color = item.disease ? red : item.west ? Color(red: 0.45, green: 0.7, blue: 1) : Color(red: 0.45, green: 0.85, blue: 0.45)
          HStack(spacing: 0) {
            Text(item.west ? "→ new-world  " : "← old-world  ").foregroundStyle(color)
            Text(item.name).foregroundStyle(item.disease ? red : Color(white: 0.9)).frame(width: 170, alignment: .leading)
            Text("[" + bar + "]").foregroundStyle(color)
            Text(String(format: " %3d%%  ", Int(done * 100))).foregroundStyle(Color(white: 0.85))
            Text(done < 1 ? "" : item.disease ? "NO IMMUNITY" : "done").foregroundStyle(item.disease ? red : Color(white: 0.5))
          }
        }
      }
      if t > 0.7 {
        VStack(alignment: .leading, spacing: 2.5) {
          Text("rsync: warning: 2 items had no immunity at the destination: half to nine-tenths of the people there die").foregroundStyle(red)
            .fixedSize(horizontal: false, vertical: true)
          Text("sent: potatoes and maize now feed Europe, Africa and China; horses remake the Plains").foregroundStyle(Color(white: 0.75))
            .fixedSize(horizontal: false, vertical: true)
          Text("rsync: this transfer can't be cancelled or undone").foregroundStyle(amber)
          (Text("columbus@old-world").foregroundColor(Color(red: 0.45, green: 0.85, blue: 0.45)) + Text(" ~ % ").foregroundColor(Color(white: 0.6)) + Text("█").foregroundColor(Color(white: 0.8)))
        }
        .padding(.top, 5)
        .opacity(smooth(t, 0.7, 0.78))
      }
      Spacer(minLength: 0)
    }
    .font(.system(size: 11, design: .monospaced))
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color(red: 0.07, green: 0.08, blue: 0.1))
  }
}

/// The screen the universe starts up on, in the manner of a PC's BIOS: grey monospaced text on black,
/// counting its memory and checking its parts, line by line as the Big Bang chapter begins (`u` of the
/// way through it); it fades as the dot of light in the middle blows up into everything.
struct BIOSBoot: View {
  let u: Double
  let size: CGSize

  /// Text, and when (0…1 of the chapter) the line comes up.
  private static let lines: [(text: String, at: Double)] = [
    ("Cosmos Modular BIOS v13.787, An Entropy Star Ally", 0.01),
    ("Copyright (C) 13,787,000,000 BCE, No One In Particular", 0.01),
    ("", 0.01),
    ("SINGULARITY(TM) CPU at 10^32 K", 0.05),
    ("Memory Test :", 0.08),
    ("", 0.08),
    ("Detecting fundamental forces  ... 1 found (unified)", 0.17),
    ("Detecting dimensions          ... 3 space, 1 time", 0.20),
    ("Speed of light                ... 299,792,458 m/s (locked)", 0.23),
    ("Matter / antimatter parity    ... MISMATCH, 1 part per billion (ignored)", 0.26),
    ("Initial entropy               ... LOW (it will never be this low again)", 0.29),
    ("System clock                  ... 00:00:00   no earlier time found", 0.32),
    ("", 0.32),
    ("Booting from hot, dense state ...", 0.36),
  ]

  static let searchText = lines.map(\.text).filter { !$0.isEmpty } + ["Memory Test: 10^80 particles OK", "Press DEL to enter SETUP, ESC to skip inflation"]

  var body: some View {
    let scale = max(0.7, min(1.5, size.width / 1400))
    let font = Font.system(size: 16 * scale, design: .monospaced)
    // (Counted up as the lines appear: 10^80, about how many particles there will be.)
    let counted = Int((80 * smooth(u, 0.08, 0.16)).rounded())
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 5 * scale) {
        ForEach(Self.lines.indices, id: \.self) { k in
          let line = Self.lines[k]
          Text(line.text == "Memory Test :" ? "Memory Test :  10^\(counted) particles" + (counted == 80 ? " OK" : "") : line.text.isEmpty ? " " : line.text)
            .opacity(u >= line.at ? 1 : 0)
        }
      }
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: 5 * scale) {
        Text("Press DEL to enter SETUP, ESC to skip inflation")
        Text("13.787-Ga-LCDM-H0=67.4-00")
      }
      .opacity(u >= 0.01 ? 1 : 0)
    }
    .font(font)
    .foregroundStyle(Color(white: 0.72))
    .padding(.horizontal, 56 * scale).padding(.vertical, 48 * scale)
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .opacity(1 - smooth(u, 0.6, 0.72))
  }
}

/// A board of pins, the way people collect pictures for a room they're doing up: "Cave wall ideas", for
/// Chauvet Cave (~36,000 years ago), in photographs of the paintings themselves: its lions are the big
/// pin; around them the horses, a rhinoceros, an owl traced with a finger, a hand stencil, a bone flute, and notes on how it was done (all true: the charcoal, the blown-pigment hand
/// stencils, the scraped walls, the lamps). Pins drop in one by one as the event goes on.
struct CaveBoard: View {
  let t: Double

  private enum Pin {
    /// A picture (in Resources/Prologue), its height on the board, and its caption.
    case photo(String, CGFloat, String)
    /// A note on a coloured card: title, text.
    case note(String, String, Color)
  }
  private static let ochre = Color(red: 0.72, green: 0.33, blue: 0.16), soot = Color(red: 0.2, green: 0.19, blue: 0.18), clay = Color(red: 0.62, green: 0.5, blue: 0.36)
  private static let columns: [[Pin]] = [
    [.photo("cave-lions", 128, "The lions, Chauvet Cave. Charcoal on limestone, ~36,000 years ago"),
     .note("Prep the wall", "Scrape it back to clean white rock first. The charcoal shows much better.", clay),
     .photo("cave-owl", 100, "Owl, drawn with a finger in the soft wall. No pigment needed")],
    [.photo("chauvet", 100, "Horses, aurochs, rhinos: all on one wall"),
     .note("Palette", "Red: ochre. Black: pine charcoal. That's the palette.", ochre),
     .photo("flute", 78, "Vulture-bone flute, for the opening"),
     .note("Lighting", "Animal-fat lamps. The flicker makes the herds move.", soot)],
    [.note("DIY hand stencil", "Hand on wall. Blow pigment through a hollow bone. Remove hand.", ochre),
     .photo("cave-hand", 86, "Like this"),
     .photo("cave-rhino", 88, "Woolly rhinoceros. Shade along the belly for depth"),
     .note("Subjects", "Lions, rhinos, mammoths, bears. Hardly ever people.", clay)],
  ]

  static let searchText = ["Cave wall ideas", "a board by Homo sapiens"] + columns.flatMap { $0 }.flatMap { pin -> [String] in
    switch pin {
    case let .photo(_, _, caption): return [caption]
    case let .note(title, text, _): return ["\(title): \(text)"]
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Circle().fill(Color(red: 0.8, green: 0.15, blue: 0.15)).frame(width: 20, height: 20)
          .overlay(Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.white))
        Text("Cave wall ideas").font(.system(size: 15, weight: .bold))
        Text("11 pins · a board by Homo sapiens").font(.system(size: 11)).foregroundStyle(Desk.text(0.55))
        Spacer()
        Text("Follow").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
          .padding(.horizontal, 12).frame(height: 24).background(Capsule().fill(Color(red: 0.8, green: 0.15, blue: 0.15)))
      }
      .padding(.horizontal, 14).frame(height: 44)
      HStack(alignment: .top, spacing: 10) {
        ForEach(Self.columns.indices, id: \.self) { c in
          VStack(spacing: 10) {
            ForEach(Self.columns[c].indices, id: \.self) { r in
              // (Dropping in a column at a time, top to bottom.)
              let at = 0.04 + 0.07 * Double(r * 3 + c)
              pin(Self.columns[c][r])
                .opacity(smooth(t, at, at + 0.08))
                .offset(y: 10 * (1 - smooth(t, at, at + 0.08)))
            }
            Spacer(minLength: 0)
          }
          .frame(maxWidth: .infinity)
        }
      }
      .padding(.horizontal, 12).padding(.bottom, 10)
    }
    .foregroundStyle(Desk.text)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Desk.gray(0.12))
    .clipped()
  }

  @ViewBuilder
  private func pin(_ p: Pin) -> some View {
    switch p {
    case let .photo(key, height, caption):
      VStack(alignment: .leading, spacing: 4) {
        Group {
          if let img = ProloguePhotos.image(key) {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
          } else {
            Desk.gray(0.25)
          }
        }
        .frame(maxWidth: .infinity).frame(height: height).clipped()
        .clipShape(RoundedRectangle(cornerRadius: 10))
        Text(caption).font(.system(size: 10, weight: .medium)).fixedSize(horizontal: false, vertical: true)
        if let c = ProloguePhotos.credits[key] {
          Text("\(c.author.isEmpty ? "Wikimedia Commons" : c.author) · \(c.license)").font(.system(size: 7)).foregroundStyle(Desk.text(0.45)).lineLimit(1)
        }
      }
    case let .note(title, text, color):
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.system(size: 11, weight: .bold))
        Text(text).font(.system(size: 10)).fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(.white)
      .padding(9)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 10).fill(color))
    }
  }
}

/// Athenian democracy (508 BCE) as a poll: this year's ostracism. Each citizen scratches a name on a
/// piece of broken pot (an ostrakon); if 6,000 vote, whoever has the most leaves Athens for ten years.
/// The bars fill as the event goes on. (Aristides and Themistocles were both ostracized, in 482 and
/// about 471 BCE; the remark about "the Just" is Plutarch's story of a voter who couldn't write.)
struct AthensPoll: View {
  let t: Double

  private static let options: [(name: String, note: String, share: Double)] = [
    ("Themistocles", "too clever by half", 0.41),
    ("Aristides", "“I'm tired of hearing him called the Just”", 0.34),
    ("Megacles", "his family again", 0.17),
    ("Nobody, they're all fine", "", 0.08),
  ]
  static let searchText = ["The Assembly · Athens", "Who should leave Athens for ten years?", "Ostracism: scratch a name on a piece of broken pot.",
                           "6,000 votes needed. Whoever gets the most goes, no trial, property untouched.",
                           "Eligible to vote: adult male citizens. Not eligible: women, slaves, foreigners (most of Athens)."]
    + options.flatMap { [$0.name, $0.note] }

  var body: some View {
    let counted = smooth(t, 0.1, 0.7)
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: "building.columns.fill").font(.system(size: 18)).foregroundStyle(Color.accentColor)
        Text("The Assembly · Athens").font(.system(size: 12, weight: .semibold)).foregroundStyle(Desk.text(0.7))
        Spacer()
        Text("Poll").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
          .padding(.horizontal, 7).frame(height: 17).background(Capsule().fill(Color.accentColor))
      }
      Text("Who should leave Athens for ten years?").font(.system(size: 16, weight: .bold))
      VStack(spacing: 7) {
        ForEach(Self.options.indices, id: \.self) { k in
          let o = Self.options[k]
          ZStack(alignment: .leading) {
            GeometryReader { g in
              RoundedRectangle(cornerRadius: 6).fill(Desk.text(0.07))
              RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(k == 0 ? 0.55 : 0.28)).frame(width: g.size.width * o.share * counted)
            }
            HStack(spacing: 6) {
              Text(o.name).font(.system(size: 12, weight: k == 0 ? .bold : .medium))
              if !o.note.isEmpty { Text(o.note).font(.system(size: 10)).foregroundStyle(Desk.text(0.55)).lineLimit(1) }
              Spacer(minLength: 4)
              Text("\(Int((o.share * counted * 100).rounded()))%").font(.system(size: 12, weight: .semibold).monospacedDigit())
            }
            .padding(.horizontal, 9)
          }
          .frame(height: 28)
        }
      }
      Text("\(Int(6_214 * counted).formatted()) votes · 6,000 needed · closes at sunset")
        .font(.system(size: 11).monospacedDigit()).foregroundStyle(Desk.text(0.6))
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: 3) {
        Text("Ostracism: scratch a name on a piece of broken pot. Whoever gets the most goes, no trial, property untouched.")
        Text("Eligible to vote: adult male citizens. Not eligible: women, slaves, foreigners (most of Athens).").foregroundStyle(Desk.text(0.55))
      }
      .font(.system(size: 10)).fixedSize(horizontal: false, vertical: true)
      .opacity(smooth(t, 0.6, 0.75))
    }
    .foregroundStyle(Desk.text)
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Desk.gray(0.12))
  }
}

/// "New ways of thinking" (~800 to 200 BCE) as a group chat between people who never met, each saying
/// the thing they're known for; Socrates answers a statement with a question and is removed from the
/// group (399 BCE). Messages come in one by one as the event goes on.
struct ThinkersChat: View {
  let t: Double

  /// Who (nil: a line about the group itself), their colour, and what they say.
  private static let lines: [(who: String?, color: Color, text: String)] = [
    ("Amos", Color(red: 0.75, green: 0.5, blue: 0.2), "Let justice roll down like waters, and righteousness like an ever-flowing stream."),
    ("Confucius", Color(red: 0.8, green: 0.25, blue: 0.2), "Is it not pleasant to learn with a constant perseverance and application?"),
    ("The Buddha", Color(red: 0.9, green: 0.6, blue: 0.1), "Wanting things is where the suffering comes from. Including wanting to win this chat."),
    ("Laozi", Color(red: 0.3, green: 0.6, blue: 0.5), "Those who know do not speak. Those who speak do not know."),
    ("Socrates", Color(red: 0.3, green: 0.45, blue: 0.85), "Interesting. But what do you all mean by “pleasant”? By “know”? By “justice”?"),
    ("Socrates", Color(red: 0.3, green: 0.45, blue: 0.85), "I only ask because I know that I know nothing."),
    (nil, .gray, "Athens removed Socrates from the group · 399 BCE"),
  ]
  static let searchText = ["New ways of thinking", "5 people · none of whom ever met"] + lines.flatMap { [$0.who ?? "", $0.text] }.filter { !$0.isEmpty }

  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: 2) {
        Text("New ways of thinking").font(.system(size: 13, weight: .semibold))
        Text("5 people · none of whom ever met").font(.system(size: 10)).foregroundStyle(Desk.text(0.55))
      }
      .frame(maxWidth: .infinity).frame(height: 44)
      .background(Desk.gray(0.2))
      VStack(alignment: .leading, spacing: 7) {
        ForEach(Self.lines.indices, id: \.self) { k in
          let line = Self.lines[k]
          let at = 0.05 + 0.105 * Double(k)
          Group {
            if let who = line.who {
              VStack(alignment: .leading, spacing: 2) {
                // (A name only when the speaker changes.)
                if k == 0 || Self.lines[k - 1].who != who {
                  Text(who).font(.system(size: 10, weight: .semibold)).foregroundStyle(line.color).padding(.leading, 10)
                }
                Text(line.text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                  .padding(.horizontal, 10).padding(.vertical, 6)
                  .background(RoundedRectangle(cornerRadius: 13).fill(Desk.text(0.1)))
              }
              .frame(maxWidth: 330, alignment: .leading)
            } else {
              Text(line.text).font(.system(size: 10)).foregroundStyle(Desk.text(0.5)).frame(maxWidth: .infinity)
            }
          }
          .opacity(smooth(t, at, at + 0.07))
          .offset(y: 8 * (1 - smooth(t, at, at + 0.07)))
        }
        Spacer(minLength: 0)
      }
      .padding(12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .foregroundStyle(Desk.text)
    .background(Desk.gray(0.12))
  }
}

/// A dialog the desktop puts up in the universe's first nine billion years, where the story is told by
/// windows flying about and there's no app to open: an installer for the first elements, a screenshot
/// of the oldest light, a display gone to sleep, a star that quit unexpectedly, a merge to confirm.
struct EarlyDialog {
  /// The window's title, its icon (an SF Symbol) and the icon's colour.
  let app: String
  let symbol: String
  var tint = Color.accentColor
  let title: String
  let message: String
  var buttons: [String] = []
  /// A bar under the message: filling as the event goes on, or held at a level.
  var progress: Progress = .none
  enum Progress { case none, filling, level(Double) }
  /// A picture in place of the icon (in Resources/Prologue).
  var photo: String?
  /// When in the event (0…1) it comes up.
  var at = 0.12
  /// Labelled facts under the message (a dialog with a picture is larger and has room for them).
  var details: [(String, String)] = []

  /// A dialog for what would otherwise be a notification: the app as the window's name, the first
  /// sentence as the title, the rest under it.
  init(note app: String, symbol: String, tint: Color, text: String) {
    self.app = app
    self.symbol = symbol
    self.tint = tint
    if let dot = text.range(of: ". "), text.distance(from: text.startIndex, to: dot.lowerBound) > 8 {
      title = String(text[..<dot.upperBound]).trimmingCharacters(in: .whitespaces)
      message = String(text[dot.upperBound...])
    } else {
      title = text
      message = ""
    }
    buttons = ["OK"]
  }

  init(app: String, symbol: String, tint: Color = Color.accentColor, title: String, message: String, buttons: [String] = [],
       progress: Progress = .none, photo: String? = nil, at: Double = 0.12, details: [(String, String)] = []) {
    self.app = app
    self.symbol = symbol
    self.tint = tint
    self.title = title
    self.message = message
    self.buttons = buttons
    self.progress = progress
    self.photo = photo
    self.at = at
    self.details = details
  }

  /// Larger with a picture; shorter with nothing under the title.
  var size: CGSize {
    if photo != nil { return CGSize(width: 600, height: 272) }
    if message.isEmpty { return CGSize(width: 400, height: 118) }
    // (A line or two under the title needs less room than the standard dialog.)
    if case .none = progress, message.count < 100 { return CGSize(width: Self.size.width, height: 140) }
    return Self.size
  }

  /// Chapter (index into `CosmicPrologue.chapters`) → event → its dialog.
  static let table: [Int: [Int: EarlyDialog]] = [
    2: [0: EarlyDialog(app: "Installer", symbol: "shippingbox.fill", tint: .brown, title: "Installing Elements…",
                       message: "Hydrogen 75%, helium 25%, lithium: a trace. Carbon, oxygen and the rest are not included: they need stars, which aren't available yet. About 17 minutes remaining.",
                       progress: .filling)],
    3: [0: EarlyDialog(app: "Default Apps", symbol: "arrow.left.arrow.right.circle.fill", title: "“Matter” is now the default",
                       message: "“Radiation” was the default for the first 50,000 years. This can't be changed back.", buttons: ["OK"]),
        1: EarlyDialog(app: "Screenshot", symbol: "camera.viewfinder", title: "Screenshot saved",
                       message: "The universe has just turned transparent, and this is the light set free: the oldest picture there will ever be. “Screen Shot 380,000 yr.png”.",
                       buttons: ["Show in Finder"], photo: "cmb", at: 0.45,
                       details: [("Taken", "380,000 years after the Big Bang, at about 3,000 K"),
                                 ("Now", "stretched by the expansion from orange light to microwaves: 2.7 K"),
                                 ("Evenness", "the same in every direction to 1 part in 100,000"),
                                 ("Those speckles", "slightly denser spots: the seeds of every galaxy"),
                                 ("First opened", "1965, by Penzias and Wilson in New Jersey, who first blamed pigeons in the antenna")])],
    4: [0: EarlyDialog(app: "Energy Saver", symbol: "moon.zzz.fill", tint: .indigo, title: "The display has gone to sleep",
                       message: "No light sources found. Nothing will shine for about 100 million years. Gravity is still running in the background.",
                       buttons: ["Wake When There Are Stars"])],
    5: [0: EarlyDialog(app: "Problem Report", symbol: "exclamationmark.triangle.fill", tint: .yellow, title: "A star quit unexpectedly",
                       message: "It was a few hundred times the mass of the Sun and ran out of fuel in 3 million years. The heavy elements it made were saved.",
                       buttons: ["Ignore", "Report…", "Reopen"], at: 0.6)],
    6: [0: EarlyDialog(app: "Universe", symbol: "wand.and.stars", title: "Clearing the fog…",
                       message: "Starlight is stripping the electrons back off the hydrogen between the galaxies. About 850 million years remaining.", progress: .filling),
        1: EarlyDialog(app: "AirDrop", symbol: "dot.radiowaves.left.and.right", title: "“JWST” would like to share a photo",
                       message: "Taken 13.5 billion years ago; it has only just arrived. A galaxy, 300 million years after the Big Bang.", buttons: ["Decline", "Accept"])],
    7: [1: EarlyDialog(app: "Finder", symbol: "folder.fill", title: "Merge “Gaia-Enceladus” into “Milky Way”?",
                       message: "An item named “stars” already exists in this location. The smaller galaxy's stars will be kept, on tilted orbits. This can't be undone.",
                       buttons: ["Stop", "Keep Both", "Merge"])],
    8: [0: EarlyDialog(app: "Software Update", symbol: "gearshape.2.fill", tint: .gray, title: "Elements 2.0 is available",
                       message: "Adds carbon, oxygen, silicon and iron, from stars that explode. Gold and platinum need two neutron stars to collide (sold separately).",
                       buttons: ["Later", "Install"], progress: .filling),
        1: EarlyDialog(app: "Battery", symbol: "bolt.fill", tint: .orange, title: "Using significant energy: Dark Energy",
                       message: "68% of everything, and rising. It can't be quit, and nobody knows what it is.", buttons: ["OK"], progress: .level(0.68))],
    9: [0: EarlyDialog(app: "Setup Assistant", symbol: "sun.max.fill", tint: .orange, title: "Hello. Set up your Solar System",
                       message: "A cloud of gas and dust left by nine billion years of earlier stars is ready to use. Stars: 1. Planets: to be decided.", buttons: ["Continue"]),
        1: EarlyDialog(app: "Date & Time", symbol: "clock.fill", title: "The clock has been set to zero",
                       message: "4,568,000,000 years ago: the first solid grains. Some are still out there, and will be delivered later as meteorites.", buttons: ["OK"]),
        2: EarlyDialog(app: "Disk Utility", symbol: "internaldrive.fill", tint: .gray, title: "Partition “Solar System”?",
                       message: "Jupiter will split it in two. Inner: rock and metal. Outer: gas and ice. Nothing can be moved between them afterwards.", buttons: ["Cancel", "Partition"]),
        3: EarlyDialog(app: "Displays", symbol: "sun.min.fill", tint: .orange, title: "Brightness: 70%",
                       message: "The Sun is now fusing hydrogen steadily. Auto-brightness will turn it up slowly for the next ten billion years.", progress: .level(0.7))],
  ]

  static let size = CGSize(width: 420, height: 168)
  var searchText: [String] { [app, title, message] + buttons + details.map { "\($0.0): \($0.1)" } }
}

struct EarlyDialogView: View {
  let dialog: EarlyDialog
  /// How far through its event.
  let t: Double

  var body: some View {
    HStack(alignment: .top, spacing: 13) {
      Group {
        if let key = dialog.photo, let img = ProloguePhotos.image(key) {
          Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: 220, height: 150).clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.7), lineWidth: 2))
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
        } else {
          Image(systemName: dialog.symbol).font(.system(size: 30)).foregroundStyle(dialog.tint).frame(width: 46, height: 42)
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        Text(dialog.title).font(.system(size: 13, weight: .bold)).fixedSize(horizontal: false, vertical: true)
        if !dialog.message.isEmpty {
          Text(dialog.message).font(.system(size: 11)).foregroundStyle(Desk.text(0.8)).fixedSize(horizontal: false, vertical: true)
        }
        if !dialog.details.isEmpty {
          VStack(alignment: .leading, spacing: 3) {
            ForEach(dialog.details.indices, id: \.self) { k in
              (Text(dialog.details[k].0 + ": ").font(.system(size: 10.5, weight: .semibold)) + Text(dialog.details[k].1).font(.system(size: 10.5)).foregroundColor(Desk.text(0.8)))
                .fixedSize(horizontal: false, vertical: true)
                .opacity(smooth(t, dialog.at + 0.06 + 0.05 * Double(k), dialog.at + 0.12 + 0.05 * Double(k)))
            }
          }
          .padding(.top, 2)
        }
        switch dialog.progress {
        case .none: EmptyView()
        case .filling: bar(smooth(t, dialog.at + 0.05, 0.85))
        case .level(let v): bar(v * smooth(t, dialog.at, dialog.at + 0.25))
        }
        Spacer(minLength: 0)
        if !dialog.buttons.isEmpty {
          HStack(spacing: 7) {
            Spacer()
            ForEach(dialog.buttons.indices, id: \.self) { k in
              let main = k == dialog.buttons.count - 1
              Text(dialog.buttons[k]).font(.system(size: 11, weight: main ? .semibold : .regular))
                .foregroundStyle(main ? Color.white : Desk.text)
                .padding(.horizontal, 12).frame(height: 21)
                .background(RoundedRectangle(cornerRadius: 5).fill(main ? Color.accentColor : Desk.text(0.14)))
            }
          }
        }
      }
    }
    .foregroundStyle(Desk.text)
    .padding(.horizontal, 15).padding(.vertical, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Desk.gray(0.14))
  }
  /// A progress bar. (Drawn here: the system's doesn't draw when the scene is rendered to an image.)
  private func bar(_ value: Double) -> some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Desk.text(0.14))
        Capsule().fill(dialog.tint).frame(width: max(0, g.size.width * min(1, value)))
      }
    }
    .frame(height: 6)
  }
}

/// Al-Khwarizmi's worked example from the book that gave algebra its name (Baghdad, about 820):
/// "a square and ten roots equal thirty-nine", solved by completing the square. Here as a "Tungsten
/// Language" notebook titled "Computer al-Jabr System" (a computer algebra system, the word algebra
/// being his al-jabr): a title, then numbered In and Out cells with their brackets down the right,
/// evaluated one after another as the event goes on. The software finds two answers; he kept one (negative numbers
/// weren't numbers yet).
struct AlJabrNotebook: View {
  let t: Double

  private enum Cell {
    case title(String, String)
    case input(String)
    case output(String)
    case text(String)
  }
  private static let cells: [Cell] = [
    .title("Computer al-Jabr System", "Muḥammad ibn Mūsā al-Khwārizmī · House of Wisdom, Baghdad · c. 820"),
    .text("A square and ten roots are equal to thirty-nine dirhams."),
    .input("eq = x^2 + 10 x == 39"),
    .output("10 x + x² == 39"),
    .text("Halve the roots: five. Multiply it by itself: twenty-five. Add it to both sides (al-jabr: “restoring”)."),
    .input("AddSides[eq, 25]"),
    .output("25 + 10 x + x² == 64"),
    .input("Factor /@ %"),
    .output("(5 + x)² == 64"),
    .input("Solve[%, x]"),
    .output("{{x → −13}, {x → 3}}"),
    .text("The root is three. (Ignore the other one: a negative number is not yet a number.)"),
  ]
  static let searchText: [String] = ["Tungsten Language"] + cells.flatMap { cell -> [String] in
    switch cell {
    case let .title(a, b): return [a, b]
    case let .input(s), let .output(s), let .text(s): return [s]
    }
  }

  private static let label = Color(red: 0.35, green: 0.45, blue: 0.7), bracket = Color(red: 0.55, green: 0.65, blue: 0.85)

  var body: some View {
    // In and Out share a number: counted as they go by.
    let numbers: [Int] = Self.cells.indices.map { k in
      Self.cells[...k].filter { if case .input = $0 { return true } else { return false } }.count
    }
    VStack(spacing: 0) {
      // The notebook's toolbar.
      HStack(spacing: 12) {
        ForEach(["File", "Edit", "Insert", "Format", "Cell", "Evaluation", "Palettes", "Help"], id: \.self) { Text($0) }
        Spacer()
        Text("Tungsten Language 1.0 · 100%").foregroundStyle(Color(white: 0.45))
      }
      .font(.system(size: 10.5)).foregroundStyle(Color(white: 0.2))
      .padding(.horizontal, 10).frame(height: 22)
      .background(Color(white: 0.93))
      .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.78)).frame(height: 1) }
      VStack(alignment: .leading, spacing: 5) {
        ForEach(Self.cells.indices, id: \.self) { k in
          let at = 0.03 + 0.07 * Double(k)
          cell(Self.cells[k], number: numbers[k])
            .opacity(smooth(t, at, at + 0.05))
        }
        Spacer(minLength: 0)
      }
      .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 10)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
    }
  }

  /// A cell, with its bracket at the right edge.
  @ViewBuilder
  private func cell(_ c: Cell, number: Int) -> some View {
    HStack(alignment: .top, spacing: 6) {
      Group {
        switch c {
        case let .title(title, subtitle):
          VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 24, weight: .regular, design: .serif)).foregroundStyle(Color(red: 0.75, green: 0.2, blue: 0.1))
            Text(subtitle).font(.system(size: 10.5, design: .serif)).foregroundStyle(Color(white: 0.4))
          }
          .padding(.leading, 6)
        case let .text(text):
          Text(text).font(.system(size: 12, design: .serif)).foregroundStyle(Color(white: 0.15)).fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 6)
        case let .input(code):
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("In[\(number)]:=").font(.system(size: 9)).foregroundStyle(Self.label).frame(width: 48, alignment: .trailing)
            Text(code).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(.black)
          }
        case let .output(result):
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Out[\(number)]=").font(.system(size: 9)).foregroundStyle(Self.label).frame(width: 48, alignment: .trailing)
            Text(result).font(.system(size: 14, design: .serif)).foregroundStyle(.black)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      // The cell bracket: a thin line with a tick at each end.
      Rectangle().fill(Self.bracket).frame(width: 1)
        .overlay(alignment: .top) { Rectangle().fill(Self.bracket).frame(width: 4, height: 1).offset(x: -2) }
        .overlay(alignment: .bottom) { Rectangle().fill(Self.bracket).frame(width: 4, height: 1).offset(x: -2) }
        .padding(.vertical, 1)
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// The Phoenician alphabet (~1050 BCE) as a typeface in a font manager: the list of installed writing
/// systems down the side, with their glyph counts, and Phoenician selected: all 22 letters, each with
/// the Latin letter that descends from it, appearing as the event goes on; underneath, the particulars.
struct PhoenicianFont: View {
  let t: Double

  /// Each letter, and what it became in the Latin alphabet (or the Greek, where Latin dropped it).
  private static let letters: [(glyph: String, became: String)] = [
    ("𐤀", "A"), ("𐤁", "B"), ("𐤂", "C G"), ("𐤃", "D"), ("𐤄", "E"), ("𐤅", "F U V W Y"), ("𐤆", "Z"), ("𐤇", "H"), ("𐤈", "Θ"), ("𐤉", "I J"), ("𐤊", "K"),
    ("𐤋", "L"), ("𐤌", "M"), ("𐤍", "N"), ("𐤎", "Ξ"), ("𐤏", "O"), ("𐤐", "P"), ("𐤑", "—"), ("𐤒", "Q"), ("𐤓", "R"), ("𐤔", "S"), ("𐤕", "T"),
  ]
  private static let fonts: [(name: String, glyphs: String)] = [
    ("Cuneiform", "600+ glyphs"), ("Egyptian Hieroglyphs", "700+ glyphs"), ("Linear B", "discontinued"), ("Oracle Bone", "4,000+ glyphs"),
    ("Phoenician", "22 glyphs"),
  ]
  private static let facts = ["22 glyphs. No vowels: supply your own (the Greeks will).",
                              "Designed by: nobody in particular. Distributed by: every ship out of Tyre and Byblos.",
                              "Licence: free to adapt. Greek, Aramaic, Hebrew, Arabic and Latin are all forks.",
                              "Can be learned in a week, which puts a lot of scribes out of work."]
  static let searchText = ["Font Book", "Phoenician Regular", "All Fonts"] + fonts.map { "\($0.name): \($0.glyphs)" } + facts

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 2) {
        Text("All Fonts").font(.system(size: 10, weight: .semibold)).foregroundStyle(Desk.text(0.5)).padding(.leading, 8).padding(.bottom, 3)
        ForEach(Self.fonts, id: \.name) { font in
          let selected = font.name == "Phoenician"
          VStack(alignment: .leading, spacing: 0) {
            Text(font.name).font(.system(size: 12, weight: selected ? .semibold : .regular)).lineLimit(1)
            Text(font.glyphs).font(.system(size: 9)).opacity(0.65)
          }
          .foregroundStyle(selected ? Color.white : Desk.text(0.85))
          .padding(.horizontal, 8).padding(.vertical, 4)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Color.accentColor : .clear))
        }
        Spacer()
      }
      .padding(10)
      .frame(width: 164)
      .frame(maxHeight: .infinity)
      .background(Desk.gray(0.17))
      VStack(alignment: .leading, spacing: 9) {
        HStack(alignment: .firstTextBaseline) {
          Text("Phoenician Regular").font(.system(size: 17, weight: .semibold))
          Spacer()
          Text("New · ~1050 BCE").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 8).frame(height: 18).background(Capsule().fill(Color.accentColor))
        }
        // The whole character set: eleven to a row.
        VStack(spacing: 5) {
          ForEach(0..<2, id: \.self) { row in
            HStack(spacing: 5) {
              ForEach(0..<11, id: \.self) { col in
                let k = row * 11 + col
                let at = 0.05 + 0.025 * Double(k)
                VStack(spacing: 1) {
                  Text(Self.letters[k].glyph).font(.system(size: 22))
                  Text(Self.letters[k].became).font(.system(size: 7, weight: .semibold)).foregroundStyle(Desk.text(0.55)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity).frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 5).fill(Desk.text(0.07)))
                .opacity(smooth(t, at, at + 0.05))
              }
            }
          }
        }
        VStack(alignment: .leading, spacing: 4) {
          ForEach(Self.facts.indices, id: \.self) { k in
            Text(Self.facts[k]).font(.system(size: 11)).foregroundStyle(Desk.text(k == 0 ? 1 : 0.75)).fixedSize(horizontal: false, vertical: true)
              .opacity(smooth(t, 0.6 + 0.07 * Double(k), 0.67 + 0.07 * Double(k)))
          }
        }
        Spacer(minLength: 0)
      }
      .foregroundStyle(Desk.text)
      .padding(16)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Desk.gray(0.12))
    }
  }
}

/// The Great Pyramid being drawn in 3D modelling software of the four-viewport kind (Top, Perspective,
/// Front, Right; a command line above, tools down the left, layers on the right): the courses of
/// blocks going up, the passages and chambers cut into them, the smooth casing, the capstone.
/// Lengths are in tens of metres; y is north.
struct PyramidCAD: View {
  let t: Double

  /// A box standing at (x, y) with its foot at height z.
  private struct Stone {
    var x, y, z, w, d, h: Double
    var layer: Int
    var corners: [(Double, Double, Double)] {
      (0..<8).map { k in (x + (k & 1 == 0 ? -1 : 1) * w / 2, y + (k & 2 == 0 ? -1 : 1) * d / 2, z + (k & 4 == 0 ? 0 : h)) }
    }
    static let edges = [(0, 1), (1, 3), (3, 2), (2, 0), (4, 5), (5, 7), (7, 6), (6, 4), (0, 4), (1, 5), (2, 6), (3, 7)]
  }
  private typealias Point = (Double, Double, Double)

  private static let half = 11.5, height = 14.66, courses = 12
  /// The boxes in the order they're drawn, with the moment (0–1 of the event) each appears.
  private static let stones: [(stone: Stone, at: Double)] = {
    var out: [(Stone, Double)] = []
    let h = height / Double(courses)
    for k in 0..<courses {   // the core, course on course (210 of them really)
      let side = 2 * half * (1 - (Double(k) + 0.5) / Double(courses))
      out.append((Stone(x: 0, y: 0, z: Double(k) * h, w: side, d: side, h: h, layer: 0), 0.1 + 0.5 * Double(k) / Double(courses)))
    }
    out.append((Stone(x: 0, y: 0, z: -3.2, w: 1.4, d: 0.8, h: 0.4, layer: 2), 0.7))    // the chamber cut in the bedrock
    out.append((Stone(x: 0, y: 0, z: 2.1, w: 0.6, d: 0.55, h: 0.6, layer: 2), 0.73))  // the "Queen's Chamber"
    out.append((Stone(x: 0, y: -1.6, z: 4.3, w: 1.05, d: 0.55, h: 0.6, layer: 2), 0.76)) // the King's Chamber
    return out
  }()
  /// Lines: the passages and shafts, the casing's edges, the capstone.
  private static let lines: [(from: Point, to: Point, layer: Int, at: Double)] = {
    var out: [(Point, Point, Int, Double)] = [
      ((0, 9.7, 1.7), (0, 1.5, -3)), ((0, 1.5, -3), (0, 0.4, -3)),            // the descending passage
      ((0, 7, 0.35), (0, 3.2, 2.1)), ((0, 3.2, 2.1), (0, 0.3, 2.1)),          // the ascending passage, and the level one
      ((0, 3.2, 2.1), (0, -1.05, 4.3)), ((0, 3.2, 2.5), (0, -1.05, 4.7)),     // the Grand Gallery (floor and roof)
      ((0, -1.35, 4.9), (0, 3.72, 9.92)), ((0, -1.85, 4.9), (0, -5.12, 8.12)), // the shafts
    ].map { ($0.0, $0.1, 2, 0.7) }
    let corners: [Point] = [(-half, -half, 0), (half, -half, 0), (half, half, 0), (-half, half, 0)]
    for (k, c) in corners.enumerated() {
      out.append((c, corners[(k + 1) % 4], 1, 0.84))
      out.append((c, (0, 0, height), 1, 0.84))
    }
    let cap: [Point] = [(-0.9, -0.9, height - 1.15), (0.9, -0.9, height - 1.15), (0.9, 0.9, height - 1.15), (-0.9, 0.9, height - 1.15)]
    for (k, c) in cap.enumerated() { out.append((c, cap[(k + 1) % 4], 3, 0.93)) }
    return out
  }()

  private static let commands: [(at: Double, text: String)] = [
    (0.02, "Command: _Box  Limestone block, 2.5 tons"),
    (0.1, "Command: _Array  Number of items: 2,300,000  (one every three minutes, for 20 years)"),
    (0.36, "Command: _Orient  To: true north  Error: 0.06°  (compass: not invented)"),
    (0.7, "Command: _BooleanDifference  Passages, Grand Gallery, 3 chambers  (client changed his mind twice)"),
    (0.84, "Command: _Loft  Casing: white Tura limestone  Slope: 51°50'"),
    (0.93, "Command: _Render  Tallest building on Earth for the next 3,800 years"),
  ]
  private static let layers: [(name: String, color: Color, on: Bool)] = [
    ("Core blocks", Color(white: 0.1), true), ("Casing", Color(red: 0.1, green: 0.35, blue: 0.75), true),
    ("Chambers", Color(red: 0.6, green: 0.15, blue: 0.5), true), ("Capstone", Color(red: 0.75, green: 0.5, blue: 0), true),
    ("Construction ramps", Color(white: 0.6), false), ("Treasure", Color(white: 0.6), false),
  ]
  private static let note = "Ramps: deleted after use. No backup"
  private static let properties = ["Client: Khufu", "Deadline: his death", "Units: royal cubits", "Blocks: 2,300,000"]
  private static let status = ["CPlane", "x 0.00", "y 0.00", "z 0.00", "Royal cubits", "Grid Snap", "Ortho", "Osnap: North", "Pulley: not installed"]
  static let searchText: [String] = commands.map(\.text) + layers.map(\.name) + status + properties
    + ["Top", "Perspective", "Front", "Right", "Layers", note, "Properties"]

  private enum Viewport: String { case top = "Top", perspective = "Perspective", front = "Front", right = "Right" }

  var body: some View {
    VStack(spacing: 0) {
      // The command line: the last few commands, then the prompt.
      VStack(alignment: .leading, spacing: 1.5) {
        let shown = Self.commands.filter { t >= $0.at }.suffix(3)
        ForEach(Array(shown.enumerated()), id: \.offset) { _, c in
          Text(c.text).foregroundStyle(Color(white: 0.3)).lineLimit(1)
        }
        Text("Command: ").foregroundStyle(.black) + Text(Int(t * 16) % 2 == 0 ? "▏" : " ").foregroundStyle(.black)
        Spacer(minLength: 0)
      }
      .font(.system(size: 9.5, design: .monospaced))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 8).padding(.top, 5).frame(height: 62).background(Color.white)
      .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.7)).frame(height: 1) }
      HStack(spacing: 0) {
        tools
        VStack(spacing: 2) {
          HStack(spacing: 2) { viewport(.top); viewport(.perspective) }
          HStack(spacing: 2) { viewport(.front); viewport(.right) }
        }
        .padding(2).background(Color(white: 0.35))
        panel
      }
      HStack(spacing: 12) {
        ForEach(Array(Self.status.enumerated()), id: \.offset) { k, s in
          Text(s).fontWeight(k == 5 || k == 7 ? .bold : .regular).foregroundStyle(k == 8 ? Color(white: 0.55) : Color(white: 0.2))
        }
        Spacer(minLength: 0)
      }
      .font(.system(size: 9)).lineLimit(1)
      .padding(.horizontal, 8).frame(height: 20).background(Color(white: 0.9))
      .overlay(alignment: .top) { Rectangle().fill(Color(white: 0.7)).frame(height: 1) }
    }
    .background(Color(white: 0.9))
  }

  private var tools: some View {
    let symbols = ["cursorarrow", "point.topleft.down.to.point.bottomright.curvepath", "circle", "rectangle", "cube", "cylinder",
                   "arrow.up.and.down.and.arrow.left.and.right", "arrow.triangle.2.circlepath", "square.on.square", "scissors",
                   "ruler", "circle.dotted", "square.3.layers.3d", "sun.max", "hand.raised", "magnifyingglass"]
    return VStack(spacing: 3) {
      ForEach(0..<8, id: \.self) { r in
        HStack(spacing: 3) {
          ForEach(0..<2, id: \.self) { c in
            let k = r * 2 + c
            Image(systemName: symbols[k]).font(.system(size: 9)).foregroundStyle(Color(white: 0.25))
              .frame(width: 18, height: 18)
              .background(RoundedRectangle(cornerRadius: 3).fill(k == 4 ? Color(red: 0.75, green: 0.83, blue: 0.95) : Color.white))
              .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(white: 0.75), lineWidth: 0.5))
          }
        }
      }
      Spacer(minLength: 0)
    }
    .padding(4).frame(width: 47)
  }

  private var panel: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Layers").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 7).frame(height: 20)
      ForEach(Array(Self.layers.enumerated()), id: \.offset) { k, layer in
        let current = k == currentLayer
        HStack(spacing: 5) {
          Image(systemName: current ? "checkmark" : "").font(.system(size: 7, weight: .bold)).foregroundStyle(.black).frame(width: 8)
          Text(layer.name).font(.system(size: 9.5, weight: current ? .semibold : .regular)).foregroundStyle(layer.on ? .black : Color(white: 0.55)).lineLimit(1)
          Spacer(minLength: 0)
          Image(systemName: layer.on ? "lightbulb.fill" : "lightbulb.slash").font(.system(size: 8)).foregroundStyle(layer.on ? Color(red: 0.9, green: 0.7, blue: 0.1) : Color(white: 0.6))
          RoundedRectangle(cornerRadius: 1.5).fill(layer.color).frame(width: 9, height: 9)
        }
        .padding(.horizontal, 6).frame(height: 18)
        .background(current ? Color(red: 0.8, green: 0.87, blue: 0.97) : (k % 2 == 0 ? Color.white : Color(white: 0.96)))
      }
      Text(Self.note).font(.system(size: 8.5)).italic().foregroundStyle(Color(white: 0.5)).padding(.horizontal, 7).padding(.top, 5)
      Rectangle().fill(Color(white: 0.75)).frame(height: 1).padding(.top, 8)
      Text("Properties").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 7).frame(height: 20)
      VStack(alignment: .leading, spacing: 3) {
        ForEach(Self.properties, id: \.self) {
          Text($0).font(.system(size: 9)).foregroundStyle(Color(white: 0.25))
        }
      }
      .padding(.horizontal, 7)
      Spacer(minLength: 0)
    }
    .frame(width: 150).background(Color(white: 0.93))
  }

  /// The layer being drawn on at this point of the event.
  private var currentLayer: Int { t < 0.7 ? 0 : t < 0.84 ? 2 : t < 0.93 ? 1 : 3 }

  private func viewport(_ kind: Viewport) -> some View {
    Canvas { ctx, size in
      let scale = min(size.width, size.height * (kind == .front || kind == .right ? 2.2 : 1)) / 33
      let centre = CGPoint(x: size.width / 2, y: kind == .top ? size.height / 2 : kind == .perspective ? size.height * 0.68 : size.height * 0.76)
      let turn = 0.6, tilt = 0.5
      func project(_ p: (Double, Double, Double)) -> CGPoint {
        let (x, y, z) = p
        switch kind {
        case .top: return CGPoint(x: centre.x + x * scale, y: centre.y - y * scale)
        case .front: return CGPoint(x: centre.x + x * scale, y: centre.y - z * scale)
        case .right: return CGPoint(x: centre.x + y * scale, y: centre.y - z * scale)
        case .perspective:
          let rx = x * cos(turn) - y * sin(turn), ry = x * sin(turn) + y * cos(turn)
          let depth = 1 / (1 + ry * 0.012)
          return CGPoint(x: centre.x + rx * scale * depth, y: centre.y - (z * cos(tilt) + ry * sin(tilt)) * scale * depth)
        }
      }
      // The grid on the ground plane (or the upright plane, seen from the front and the side), and its axes.
      let flat = kind == .top || kind == .perspective
      func ground(_ a: Double, _ b: Double) -> (Double, Double, Double) {
        switch kind {
        case .top, .perspective: return (a, b, 0)
        case .front: return (a, 0, b)
        case .right: return (0, a, b)
        }
      }
      var grid = Path()
      for k in stride(from: -20.0, through: 20, by: 4) {
        grid.move(to: project(ground(k, flat ? -20 : -4))); grid.addLine(to: project(ground(k, flat ? 20 : 12)))
      }
      for k in stride(from: flat ? -20.0 : -4, through: flat ? 20 : 12, by: 4) {
        grid.move(to: project(ground(-20, k))); grid.addLine(to: project(ground(20, k)))
      }
      ctx.stroke(grid, with: .color(Color(white: 0.5).opacity(0.55)), lineWidth: 0.5)
      var xAxis = Path(), yAxis = Path()
      xAxis.move(to: project(ground(-20, 0))); xAxis.addLine(to: project(ground(20, 0)))
      yAxis.move(to: project(ground(0, flat ? -20 : -4))); yAxis.addLine(to: project(ground(0, flat ? 20 : 12)))
      ctx.stroke(xAxis, with: .color(Color(red: 0.65, green: 0.2, blue: 0.2)), lineWidth: 0.8)
      ctx.stroke(yAxis, with: .color(Color(red: 0.2, green: 0.5, blue: 0.2)), lineWidth: 0.8)
      // The blocks and the lines, as wireframes in their layer's color; what was just drawn is selected (yellow).
      let yellow = Color(red: 0.95, green: 0.85, blue: 0)
      for (stone, at) in Self.stones where t >= at {
        let c = stone.corners.map(project)
        var path = Path()
        for (a, b) in Stone.edges { path.move(to: c[a]); path.addLine(to: c[b]) }
        let fresh = t - at < 0.04 && t < 0.97
        ctx.stroke(path, with: .color(fresh ? yellow : Self.layers[stone.layer].color.opacity(stone.layer == 0 && t >= 0.84 ? 0.45 : 1)), lineWidth: fresh ? 1 : 0.6)
      }
      for line in Self.lines where t >= line.at {
        var path = Path()
        path.move(to: project(line.from)); path.addLine(to: project(line.to))
        let fresh = t - line.at < 0.04 && t < 0.97
        ctx.stroke(path, with: .color(fresh ? yellow : Self.layers[line.layer].color), lineWidth: line.layer == 1 || fresh ? 1 : 0.7)
      }
    }
    .background(Color(red: 0.62, green: 0.64, blue: 0.67))
    .overlay(alignment: .topLeading) {
      Text(kind.rawValue).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.white)
        .padding(.horizontal, 5).frame(height: 14)
        .background(RoundedRectangle(cornerRadius: 2).fill(kind == .perspective ? Color(red: 0.2, green: 0.4, blue: 0.75) : Color(white: 0.3).opacity(0.85))).padding(3)
    }
    .clipped()
  }
}
