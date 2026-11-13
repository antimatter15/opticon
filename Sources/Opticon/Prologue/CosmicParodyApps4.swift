import SwiftUI

// More windows in place of a photograph or a weather card (see CosmicParodyApps.swift), and the one
// document that stays open across two chapters: Boltzmann's formula, which becomes Shannon's.

/// Dickinsonia as an image challenge: "select all squares with an animal". For seventy years the
/// right answer was anyone's guess (a lichen, a giant protist, a failed experiment); in 2018
/// cholesterol in the fossils settled it. First it's skipped ("try again"), then every square is ticked.
struct AnimalCaptcha: View {
  let t: Double
  private static let blue = Color(red: 0.29, green: 0.56, blue: 0.89)
  static let searchText = ["Select all squares with", "an animal", "If there are none, click skip", "Please try again.", "SKIP", "VERIFY",
                           "Verified: animal", "Cholesterol found in the fossil (2018). Time to solve: 71 years.", "I'm not a lichen", "Dickinsonia · described 1947"]

  var body: some View {
    let retry = t > 0.22 && t < 0.42
    let picked = Int(9 * smooth(t, 0.44, 0.74) + 0.001)
    let verified = t > 0.82
    // The order the squares are ticked in: the middle of the fossil first.
    let order = [4, 1, 7, 3, 5, 0, 2, 6, 8]
    VStack(spacing: 6) {
      VStack(alignment: .leading, spacing: 1) {
        Text("Select all squares with").font(.system(size: 12))
        Text("an animal").font(.system(size: 22, weight: .bold))
        Text("If there are none, click skip").font(.system(size: 11))
      }
      .foregroundStyle(.white).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Self.blue)
      GeometryReader { geo in
        let side = (min(geo.size.width, geo.size.height) - 4) / 3
        ZStack {
          VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { row in
              HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { column in
                  let k = row * 3 + column, on = order.prefix(picked).contains(k)
                  // One picture cut into nine: each square shows its own part of it.
                  Color(white: 0.85).frame(width: side, height: side)
                    .overlay(alignment: .topLeading) {
                      if let img = ProloguePhotos.image("dickinsonia") {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                          .frame(width: side * 3 + 4, height: side * 3 + 4).clipped()
                          .offset(x: -CGFloat(column) * (side + 2), y: -CGFloat(row) * (side + 2))
                      }
                    }
                    .clipped()
                    .scaleEffect(on ? 0.86 : 1)
                    .overlay(alignment: .topLeading) {
                      if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(.white, Self.blue).offset(x: 1, y: 1) }
                    }
                }
              }
            }
          }
          if verified {
            VStack(spacing: 5) {
              Image(systemName: "checkmark.circle.fill").font(.system(size: 40)).foregroundStyle(.white, Color(red: 0.1, green: 0.62, blue: 0.3))
              Text("Verified: animal").font(.system(size: 15, weight: .bold)).foregroundStyle(.black)
              Text("Cholesterol found in the fossil (2018). Time to solve: 71 years.").font(.system(size: 10)).foregroundStyle(Color(white: 0.3)).multilineTextAlignment(.center)
            }
            .padding(12).frame(width: side * 2.4).background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.93)))
            .opacity(smooth(t, 0.82, 0.9))
          }
        }
        .frame(width: side * 3 + 4, height: side * 3 + 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      HStack(spacing: 10) {
        ForEach(["arrow.clockwise", "headphones", "info.circle"], id: \.self) { Image(systemName: $0).font(.system(size: 13)).foregroundStyle(Color(white: 0.45)) }
        Text(retry ? "Please try again." : "Dickinsonia · described 1947").font(.system(size: 10, weight: retry ? .semibold : .regular))
          .foregroundStyle(retry ? Color(red: 0.8, green: 0.1, blue: 0.1) : Color(white: 0.5))
        Spacer()
        Text(picked == 0 ? "SKIP" : "VERIFY").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
          .frame(width: 78, height: 30).background(RoundedRectangle(cornerRadius: 3).fill(Self.blue.opacity(t > 0.16 && t < 0.22 || t > 0.76 && t < 0.82 ? 0.6 : 1)))
      }
      .padding(.horizontal, 4)
    }
    .padding(7)
    .background(Color.white)
  }
}

/// The Carboniferous in an air-quality app whose scale was made for pollution, not for too much of
/// a good thing: oxygen at 35% (21% today), and what that does to fires and to insects.
struct CoalAir: View {
  let t: Double
  private static let rows: [(symbol: String, color: Color, title: String, text: String)] = [
    ("flame.fill", Color(red: 0.9, green: 0.3, blue: 0.1), "Fire danger: Extreme", "Wet wood burns. Lightning starts fires in swamps."),
    ("ant.fill", Color(red: 0.55, green: 0.35, blue: 0.7), "Insect size: Very large", "Griffinflies 70 cm across. Millipedes 2.5 m long."),
    ("tree.fill", Color(red: 0.15, green: 0.55, blue: 0.3), "Trees: falling over, not rotting", "Nothing can digest wood yet. Expect coal."),
    ("camera.macro", Color(red: 0.85, green: 0.6, blue: 0.1), "Pollen: None", "Flowers are 200 million years away."),
  ]
  static let searchText = ["AIR · COAL SWAMP, PANGAEA", "35%", "oxygen", "Today: 21%", "Off the scale", "Good day to be an arthropod."] + rows.flatMap { [$0.title, $0.text] }

  var body: some View {
    let f = smooth(t, 0.06, 0.5)
    let oxygen = 21 + 14 * f
    HStack(spacing: 16) {
      VStack(spacing: 8) {
        ZStack {
          Circle().trim(from: 0, to: 0.75).stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(135))
          Circle().trim(from: 0, to: 0.75 * min(1, oxygen / 30)).stroke(AngularGradient(colors: [.green, .yellow, .orange, .red], center: .center, startAngle: .degrees(0), endAngle: .degrees(270)), style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(135))
          VStack(spacing: 0) {
            Text(String(format: "%.0f%%", oxygen)).font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
            Text("oxygen").font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
          }
        }
        .frame(width: 138, height: 138)
        Text(f > 0.62 ? "Off the scale" : "Today: 21%").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
          .padding(.horizontal, 9).frame(height: 20).background(Capsule().fill(f > 0.62 ? Color.red.opacity(0.8) : Color.white.opacity(0.18)))
        Text("Good day to be an arthropod.").font(.system(size: 10.5)).italic().foregroundStyle(.white.opacity(0.8)).opacity(smooth(t, 0.8, 0.9))
      }
      .frame(width: 160)
      VStack(alignment: .leading, spacing: 9) {
        Text("AIR · COAL SWAMP, PANGAEA").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.65))
        ForEach(Array(Self.rows.enumerated()), id: \.offset) { k, row in
          HStack(alignment: .top, spacing: 9) {
            Image(systemName: row.symbol).font(.system(size: 13)).foregroundStyle(.white).frame(width: 26, height: 26).background(Circle().fill(row.color))
            VStack(alignment: .leading, spacing: 1) {
              Text(row.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
              Text(row.text).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
            }
          }
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 9).fill(Color.black.opacity(0.22)))
          .opacity(smooth(t, 0.3 + 0.11 * Double(k), 0.38 + 0.11 * Double(k)))
        }
        Spacer(minLength: 0)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(LinearGradient(colors: [Color(red: 0.12, green: 0.3, blue: 0.24), Color(red: 0.3, green: 0.36, blue: 0.16)], startPoint: .top, endPoint: .bottom))
  }
}

/// The Bering land bridge as the status page of the authority that runs a crossing: open, no toll,
/// the traffic each way, the exit that's blocked by ice, and the closure that's coming.
struct BridgeStatus: View {
  let t: Double
  private static let navy = Color(red: 0.08, green: 0.2, blue: 0.38)
  private static let rows: [(String, String)] = [
    ("Width", "1,600 km, north to south"),
    ("Toll", "None"),
    ("Surface", "Grass (mammoth steppe). Sea level 120 m below normal"),
    ("Eastbound", "Bison, mammoths, people (on foot, expect delays of several thousand years)"),
    ("Westbound", "Horses, camels"),
    ("Exit south", "CLOSED: two ice sheets across the road. Reopens in ~5,000 years"),
    ("Planned works", "Permanent closure in ~8,000 years (sea-level rise). No replacement is planned"),
  ]
  static let searchText = ["beringia-bridge.gov/status", "BERINGIA LAND BRIDGE AUTHORITY", "Crossing status", "OPEN", "Siberia ⇄ Alaska", "Updated: Last Glacial Maximum", "Next crossing after closure: 1728, by ship (V. Bering)"] + rows.flatMap { [$0.0, $0.1] }

  var body: some View {
    VStack(spacing: 0) {
      BrowserBar(url: "beringia-bridge.gov/status", load: smooth(t, 0, 0.1))
      HStack {
        Image(systemName: "road.lanes").font(.system(size: 14))
        Text("BERINGIA LAND BRIDGE AUTHORITY").font(.system(size: 12, weight: .bold)).kerning(0.5)
        Spacer()
        Text("Updated: Last Glacial Maximum").font(.system(size: 9.5)).opacity(0.75)
      }
      .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 34).background(Self.navy)
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 1) {
            Text("Crossing status").font(.system(size: 10)).foregroundStyle(Color(white: 0.4))
            Text("Siberia ⇄ Alaska").font(.system(size: 17, weight: .bold)).foregroundStyle(.black)
          }
          Spacer()
          HStack(spacing: 6) {
            Circle().fill(.white).frame(width: 8, height: 8)
            Text("OPEN").font(.system(size: 15, weight: .heavy))
          }
          .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 32).background(RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.1, green: 0.6, blue: 0.3)))
        }
        VStack(spacing: 0) {
          ForEach(Array(Self.rows.enumerated()), id: \.offset) { k, row in
            let alert = k >= 5
            HStack(alignment: .top, spacing: 10) {
              Text(row.0).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color(white: 0.3)).frame(width: 84, alignment: .leading)
              Text(row.1).font(.system(size: 10.5, weight: alert ? .semibold : .regular)).foregroundStyle(alert ? Color(red: 0.7, green: 0.25, blue: 0) : .black)
                .fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 0)
            }
            .padding(.vertical, 5).padding(.horizontal, 8)
            .background(alert ? Color(red: 1, green: 0.95, blue: 0.82) : (k % 2 == 0 ? Color(white: 0.96) : Color.white))
            .opacity(smooth(t, 0.12 + 0.09 * Double(k), 0.2 + 0.09 * Double(k)))
          }
        }
        .overlay(Rectangle().stroke(Color(white: 0.85), lineWidth: 1))
        Text("Next crossing after closure: 1728, by ship (V. Bering)").font(.system(size: 9.5)).italic().foregroundStyle(Color(white: 0.45)).opacity(smooth(t, 0.84, 0.92))
        Spacer(minLength: 0)
      }
      .padding(14)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
    }
  }
}

/// Boltzmann's document (the TeX editor of `LatexApp`, as he left it in 1877), still open in 1948,
/// when it becomes Shannon's: noise creeps into every line, random letters in place of the real ones,
/// until the page is gibberish; then the noise is taken out again, letter by letter, and what's left
/// is a different author and the same formula, now about messages. At `t` 0 it is exactly the
/// compiled Boltzmann document; at 1, Shannon's.
struct EntropyDoc: View {
  let t: Double
  static let boltzmann = (file: "boltzmann.tex", author: "Ludwig Boltzmann, 1877", source: "  S = k \\log W \\\\", formula: "S = k log W",
                          caption: "Entropy counts the arrangements. It is carved on his gravestone in Vienna.")
  static let shannon = (file: "information.tex", author: "Claude Shannon, 1948", source: "  H = -\\sum_i p_i \\log_2 p_i \\\\", formula: "H = −Σ pᵢ log₂ pᵢ",
                        caption: "Boltzmann's formula again, now measuring messages. The unit is the bit.")
  /// Why Shannon called it entropy, as he told it later (Tribus and McIrvine, 1971).
  static let naming = "Why “entropy”? Von Neumann told him to: the formula already had that name in physics, and “no one really knows what entropy really is, so in a debate you will always have the advantage.”"
  static let searchText = [shannon.file, shannon.author, shannon.source, shannon.formula, shannon.caption, naming, "Recompile", "\\documentclass{article}", "\\begin{align*}"]
  /// When the file's name (and the window's title) has changed.
  static let renamed = 0.88

  private static func hash(_ a: Int, _ b: Int, _ c: Int = 0) -> Double {
    var x = UInt64(truncatingIfNeeded: a &* 73_856_093 ^ b &* 19_349_663 ^ c &* 83_492_791) &+ 0x9E37_79B9_7F4A_7C15
    x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
    x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
    x ^= x >> 31
    return Double(x % 100_000) / 100_000
  }

  /// `old` on its way to `new`: each place turns to a random letter at its own moment while the noise
  /// rises (nearly all of them, by the end), and to the new text's letter at its own moment while it
  /// falls. The letters keep changing while they're noise.
  private func noisy(_ old: String, _ new: String, _ id: Int) -> String {
    let rise = smooth(t, 0.06, 0.42), fall = smooth(t, 0.5, 0.9)
    let a = Array(old), b = Array(new), letters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
    let tick = Int(t * 40)
    var out = ""
    for j in 0..<max(a.count, b.count) {
      let was: Character = j < a.count ? a[j] : " ", will: Character = j < b.count ? b[j] : " "
      if fall > 0, Self.hash(id, j, 1) < fall * 1.02 { out.append(will); continue }
      if Self.hash(id, j, 2) < rise * 0.92 || fall > 0 && was != will {
        // (Spaces and line ends past the text stay mostly empty, so the page keeps its shape.)
        if was == " " && will == " " && Self.hash(id, j, 3) < 0.6 { out.append(" ") } else { out.append(letters[Int(Self.hash(id &+ tick, j, 4) * Double(letters.count))]) }
      } else {
        out.append(was)
      }
    }
    return out
  }

  var body: some View {
    let o = Self.boltzmann, n = Self.shannon
    let head = ["\\documentclass{article}", "\\begin{document}", "\\begin{align*}"], tail = ["\\end{align*}", "\\end{document}"]
    let lines = head.enumerated().map { noisy($1, $1, 10 + $0) } + [noisy(o.source, n.source, 20)] + tail.enumerated().map { noisy($1, $1, 30 + $0) }
    let busy = t > 0.04 && t < 0.92
    VStack(spacing: 0) {
      HStack {
        Text(noisy(o.file, n.file, 1)).font(.system(size: 12, weight: .semibold))
        Spacer()
        HStack(spacing: 6) {
          Image(systemName: "arrow.clockwise").rotationEffect(.degrees(busy ? t * 2880 : 0))
          Text("Recompile")
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Desk.text)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.2, green: 0.55, blue: 0.3).opacity(busy ? 0.6 : 1)))
      }
      .foregroundStyle(Desk.text)
      .padding(10)
      .background(Desk.gray(0.2))
      HStack(spacing: 0) {
        Text(lines.joined(separator: "\n"))
          .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(red: 0.85, green: 0.9, blue: 1))
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(10)
          .background(Color(red: 0.12, green: 0.13, blue: 0.17))
        VStack(spacing: 14) {
          Text(noisy(o.author, n.author, 2)).font(.system(size: 11, design: .serif)).foregroundStyle(Color(white: 0.35))
          // (Typeset properly, with real subscripts, once the last of the noise is out.)
          if t >= 0.91 { math("H = −Σ p_{i} log_{2} p_{i}", size: 24).foregroundColor(.black) } else {
            Text(noisy(o.formula, n.formula, 3)).font(.system(size: 24, design: .serif).italic()).foregroundColor(.black).lineLimit(1)
          }
          Text(noisy(o.caption, n.caption, 4)).font(.system(size: 11, design: .serif)).foregroundStyle(Color(white: 0.4)).padding(.top, 6)
          Spacer(minLength: 0)
          // A footnote, once the page is Shannon's.
          Text(Self.naming).font(.system(size: 10, design: .serif)).italic().foregroundStyle(Color(white: 0.4))
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6).overlay(alignment: .top) { Rectangle().fill(Color(white: 0.75)).frame(height: 0.5) }
            .padding(.bottom, 10).opacity(smooth(t, 0.92, 0.97))
        }
        .padding(.top, 26).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Artifacts.paper)
      }
    }
  }
}

/// The giant impact as an insurance claim: proto-Earth files for a collision with a Mars-sized
/// object. The other party was destroyed, the damage is total, and the settlement is one Moon.
struct MoonClaim: View {
  let t: Double

  static let insurer = "Giant Impact Mutual", tagline = "Planetary cover since 4.6 billion years ago"
  static let fields: [(String, String)] = [
    ("Policyholder", "Proto-Earth (rocky planet, still under construction)"),
    ("Date of loss", "About 4.5 billion years ago, 60 to 100 million years into the policy"),
    ("Type of loss", "Collision with a Mars-sized object"),
    ("Other party", "Theia. About a tenth of the policyholder's mass. Destroyed; no forwarding address"),
    ("What happened", "It had been sharing my orbit. It hit at an angle, at about 9 km a second."),
    ("Witnesses", "None. Police report: none (no police)"),
  ]
  static let damage: [(String, String)] = [
    ("Surface", "Total loss. Melted to a magma ocean"),
    ("Mantle", "Part of it is now in orbit, as a ring of debris"),
    ("Core", "Larger: the other party's iron sank into it"),
    ("Length of day", "Now about 5 hours"),
  ]
  static let settlement = "1 Moon"
  static let terms = "Assembled from the debris and delivered into orbit a few Earth radii away. Includes tides and a steadier tilt. It will drift off at 3.8 cm a year; this is not covered."
  static let stamp = "TOTAL LOSS"
  static let searchText: [String] = [insurer, tagline, "Claim #1", "Damage assessed", "Settlement", settlement, terms, stamp]
    + (fields + damage).map { "\($0.0): \($0.1)" }

  private static let navy = Color(red: 0.07, green: 0.2, blue: 0.42)

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Image(systemName: "shield.lefthalf.filled").font(.system(size: 20)).foregroundStyle(.white)
        VStack(alignment: .leading, spacing: 0) {
          Text(Self.insurer).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
          Text(Self.tagline).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.75))
        }
        Spacer()
        Text("Claim #1").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
      }
      .padding(.horizontal, 14).frame(height: 44)
      .background(Self.navy)
      VStack(alignment: .leading, spacing: 5) {
        ForEach(Self.fields.indices, id: \.self) { k in
          row(Self.fields[k]).opacity(smooth(t, 0.03 + 0.06 * Double(k), 0.08 + 0.06 * Double(k)))
        }
        Text("Damage assessed").font(.system(size: 11, weight: .bold)).foregroundStyle(Self.navy).padding(.top, 5)
          .opacity(smooth(t, 0.4, 0.45))
        ForEach(Self.damage.indices, id: \.self) { k in
          row(Self.damage[k]).opacity(smooth(t, 0.43 + 0.05 * Double(k), 0.48 + 0.05 * Double(k)))
        }
        HStack(alignment: .top, spacing: 12) {
          ZStack {
            Circle().fill(RadialGradient(colors: [Color(white: 0.95), Color(white: 0.6)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: 30))
            Circle().fill(Color(white: 0.5).opacity(0.5)).frame(width: 9, height: 9).offset(x: -6, y: -5)
            Circle().fill(Color(white: 0.5).opacity(0.5)).frame(width: 6, height: 6).offset(x: 8, y: 6)
            Circle().fill(Color(white: 0.5).opacity(0.4)).frame(width: 5, height: 5).offset(x: 3, y: -11)
          }
          .frame(width: 42, height: 42)
          VStack(alignment: .leading, spacing: 2) {
            (Text("Settlement: ").font(.system(size: 12, weight: .bold)) + Text(Self.settlement).font(.system(size: 12, weight: .bold)).foregroundColor(Color(red: 0.1, green: 0.5, blue: 0.2)))
            Text(Self.terms).font(.system(size: 10.5)).foregroundStyle(Color(white: 0.3)).fixedSize(horizontal: false, vertical: true)
          }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color(red: 0.93, green: 0.96, blue: 0.93)))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(red: 0.1, green: 0.5, blue: 0.2).opacity(0.5)))
        .padding(.top, 7)
        .opacity(smooth(t, 0.72, 0.8))
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
    }
    .foregroundStyle(Color(white: 0.12))
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.white)
    .overlay(alignment: .topTrailing) {
      // The adjuster's stamp.
      let on = smooth(t, 0.62, 0.68)
      Text(Self.stamp).font(.system(size: 21, weight: .heavy, design: .monospaced)).foregroundStyle(Color(red: 0.8, green: 0.1, blue: 0.1).opacity(0.8))
        .padding(.horizontal, 9).padding(.vertical, 3)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(red: 0.8, green: 0.1, blue: 0.1).opacity(0.8), lineWidth: 3))
        .rotationEffect(.degrees(-12))
        .scaleEffect(1 + 0.6 * (1 - on))
        .opacity(on)
        .padding(.top, 214).padding(.trailing, 20)
    }
  }

  private func row(_ f: (String, String)) -> some View {
    HStack(alignment: .top, spacing: 0) {
      Text(f.0).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color(white: 0.42)).frame(width: 98, alignment: .leading)
      Text(f.1).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// Life begins as a Mac's warning about an app from nobody knows where: it can't be checked, and it's
/// opened anyway. Then it starts copying itself.
struct Gatekeeper: View {
  let t: Double

  static let title = "“Life” can’t be opened because it is from an unidentified developer."
  static let message = "Nobody knows who made it, or how. Leading theories: RNA that copies itself; hot springs on the sea floor. The universe cannot check it for anything."
  static let source = "“Earth” made this file from water, rock and energy, some time before 4.2 billion years ago."
  static let buttons = ["Open Anyway", "Move to Trash", "Cancel"]
  static let opening = "Opening “Life”…"
  static let searchText: [String] = [title, message, source, opening, "It is copying itself."] + buttons

  /// When "Open Anyway" is clicked.
  static let clicked = 0.62

  var body: some View {
    let open = t >= Self.clicked
    VStack(spacing: 9) {
      ZStack(alignment: .bottomTrailing) {
        RoundedRectangle(cornerRadius: 13)
          .fill(LinearGradient(colors: [Color(red: 0.45, green: 0.85, blue: 0.55), Color(red: 0.1, green: 0.55, blue: 0.45)], startPoint: .top, endPoint: .bottom))
          .overlay(Image(systemName: "circle.hexagongrid.fill").font(.system(size: 30)).foregroundStyle(.white))
          .frame(width: 58, height: 58)
        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 20)).foregroundStyle(.yellow)
          .shadow(color: .black.opacity(0.4), radius: 1, y: 1).offset(x: 6, y: 4)
          .opacity(open ? 0 : 1)
      }
      .padding(.top, 4)
      if open {
        let n = min(40, Int((t - Self.clicked) / (0.9 - Self.clicked) * 40))
        Text(Self.opening).font(.system(size: 13, weight: .bold))
        Text("It is copying itself.").font(.system(size: 11)).foregroundStyle(Desk.text(0.75))
        // One cell, two, four, eight…
        Text("\(CosmicPrologue.group(pow(2, Double(n)))) \(n == 0 ? "copy" : "copies")")
          .font(.system(size: 20, weight: .semibold).monospacedDigit()).padding(.top, 6)
        Canvas { ctx, size in
          let cells = min(260, Int(pow(2, Double(min(n, 9)))))
          for k in 0..<cells {
            let p = CGPoint(x: size.width * (0.04 + 0.92 * SetupAssistant.noise(k, 21)), y: size.height * (0.08 + 0.84 * SetupAssistant.noise(k, 22)))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 2.5, width: 7, height: 5)), with: .color(Color(red: 0.2, green: 0.65, blue: 0.45).opacity(0.75)))
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        Text(Self.title).font(.system(size: 13, weight: .bold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        Text(Self.message).font(.system(size: 11)).multilineTextAlignment(.center).foregroundStyle(Desk.text(0.8)).fixedSize(horizontal: false, vertical: true)
        Text(Self.source).font(.system(size: 10)).multilineTextAlignment(.center).foregroundStyle(Desk.text(0.55)).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 2)
        VStack(spacing: 6) {
          ForEach(Self.buttons.indices, id: \.self) { k in
            let pressed = k == 0 && t > Self.clicked - 0.06
            Text(Self.buttons[k]).font(.system(size: 12, weight: k == 2 ? .semibold : .regular))
              .foregroundStyle(pressed || k == 2 ? Color.white : Desk.text)
              .frame(maxWidth: .infinity).frame(height: 25)
              .background(RoundedRectangle(cornerRadius: 6).fill(k == 2 ? Color.accentColor : pressed ? Color.accentColor.opacity(0.7) : Desk.text(0.14)))
          }
        }
      }
    }
    .foregroundStyle(Desk.text)
    .padding(.horizontal, 18).padding(.vertical, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Desk.gray(0.14))
  }
}
