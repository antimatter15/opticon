import SwiftUI

/// The universe's first nine billion years, told as a new Mac's Setup Assistant: after the BIOS has
/// booted (the Big Bang), one window in the middle of the screen walks through setting the universe
/// up, a page per event. Looking for a previous universe to copy from, the four forces, how much
/// space to have (inflation), migrating matter and antimatter, agreeing to the Standard Model,
/// picking elements, the first picture (the microwave background), Dark Mode (the Dark Ages), and so
/// on to choosing a star and its brightness. It closes when there's an Earth to put a desktop on.
enum SetupAssistant {
  /// The chapters (indices into `CosmicPrologue.chapters`) it runs through.
  static let chapters = 1...9
  static let size = CGSize(width: 660, height: 480)
  static let blue = Color(red: 0.04, green: 0.48, blue: 1)

  enum Kind {
    case quick, forces, display, antimatter, terms, elements, picture, look, analytics, transparency, airdrop
    case location, merge, update, storage, star, timeZone, family, brightness, finishing
  }

  struct Page {
    let kind: Kind
    let chapter, event: Int
    /// The part of its event it's up for (events with two pages split it).
    var from = 0.0
    let symbol: String
    var tint = SetupAssistant.blue
    let title: String
    let body: String
    /// The link at the bottom left.
    var link: String?
    var back = "Back"
    var next = "Continue"
    /// What the pointer clicks to go on: the link instead of the main button.
    var viaLink = false
    /// Everything else written on the page (for search).
    var extra: [String] = []

    var searchText: [String] { ["Setup Assistant", title, body] + extra + [link, back, next].compactMap { $0 }.filter { !$0.isEmpty } }
  }

  static let pages: [Page] = [
    Page(kind: .quick, chapter: 1, event: 0, symbol: "sparkle.magnifyingglass", title: "Quickly Set Up Universe",
         body: "Bring your previous universe near this one to copy its laws, constants and contents. Make sure it is updated to the latest version of physics.",
         link: "Not now", viaLink: true, extra: Quick.strings),
    Page(kind: .forces, chapter: 1, event: 0, from: 0.5, symbol: "atom", title: "Forces",
         body: "Forces let the contents of your universe act on each other. It came with one. As it cools, that one separates into four; you can't customize them later.",
         extra: Forces.tiles.flatMap { [$0.name, $0.does, $0.when] } + [Forces.caption]),
    Page(kind: .display, chapter: 1, event: 1, symbol: "display", title: "Display",
         body: "Choose how much room your universe has. You can't change this later.", extra: DisplayOptions.names + [DisplayOptions.caption]),
    Page(kind: .antimatter, chapter: 1, event: 2, symbol: "square.and.arrow.down.on.square.fill", title: "Migration Assistant",
         body: "Matter and antimatter were made in almost equal amounts, and they can't be stored together. How do you want to transfer your contents?",
         extra: Antimatter.options + [Antimatter.done]),
    Page(kind: .terms, chapter: 1, event: 3, symbol: "doc.plaintext.fill", title: "Terms and Conditions",
         body: "Please read the Standard Model carefully. By continuing, your universe agrees to be bound by it.",
         back: "Disagree", next: "Agree", extra: Terms.searchText),
    Page(kind: .elements, chapter: 2, event: 0, symbol: "square.grid.3x3.fill", title: "Select Your Elements",
         body: "The universe is hot enough to fuse nuclei for about 17 minutes. Choose from what's available.",
         extra: Elements.rows.map { "\($0.name): \($0.note)" }),
    Page(kind: .picture, chapter: 3, event: 0, symbol: "camera.fill", title: "Take a Picture for Your Universe",
         body: "The first atoms have formed, the fog of loose electrons has cleared, and light can travel at last. Hold still.",
         link: "This picture can't be retaken", extra: Picture.details.map { "\($0.0): \($0.1)" }),
    Page(kind: .look, chapter: 4, event: 0, symbol: "circle.lefthalf.filled", title: "Choose Your Look",
         body: "Select an appearance for your universe.", extra: Look.options.flatMap { [$0.name, $0.note] } + [Look.caption]),
    Page(kind: .analytics, chapter: 5, event: 0, symbol: "chart.bar.xaxis", title: "Universe Analytics",
         body: "The first stars are on. Help improve later stars by sharing what's left behind when one quits unexpectedly.",
         next: "Share", extra: Analytics.report.map { "\($0.0) \($0.1)" } + [Analytics.share]),
    Page(kind: .transparency, chapter: 6, event: 0, symbol: "eye.fill", title: "Transparency",
         body: "Starlight is stripping the electrons back off the hydrogen between the galaxies. Space is turning clear, this time for good.",
         extra: [Transparency.toggle]),
    Page(kind: .airdrop, chapter: 6, event: 1, symbol: "dot.radiowaves.left.and.right", title: "“JWST” Would Like to Share a Photo",
         body: "It was sent 13.5 billion years ago and has only just arrived.", back: "Decline", next: "Accept",
         extra: AirDropPhoto.details.map { "\($0.0): \($0.1)" }),
    Page(kind: .location, chapter: 7, event: 0, symbol: "location.fill", title: "Enable Location Services",
         body: "Allow your universe to work out where you are. A street address will be available in about 13 billion years.",
         link: "About Location Services & Privacy…", extra: Location.strings),
    Page(kind: .merge, chapter: 7, event: 1, symbol: "square.and.arrow.down.on.square.fill", title: "Migration Assistant",
         body: "Transfer the stars of another galaxy to this one.", next: "Merge", extra: Merge.strings),
    Page(kind: .update, chapter: 8, event: 0, symbol: "gearshape.2.fill", tint: Color(white: 0.5), title: "Software Update",
         body: "Elements 2.0 is available for your universe. It is made inside stars and delivered when they die.",
         next: "Install", extra: Update.notes.map { "\($0.0): \($0.1)" }),
    Page(kind: .storage, chapter: 8, event: 1, symbol: "internaldrive.fill", tint: Color(white: 0.5), title: "Storage",
         body: "Your universe is almost full of System Data.", link: "Manage…", extra: Storage.parts.map { "\($0.name) \($0.note)" } + [Storage.caption]),
    Page(kind: .star, chapter: 9, event: 0, symbol: "sun.max.fill", tint: .orange, title: "Select Your Star",
         body: "A cloud of gas and dust left by nine billion years of earlier stars is ready to collapse.",
         extra: Stars.rows.map { "\($0.name): \($0.life)" } + [Stars.caption]),
    Page(kind: .timeZone, chapter: 9, event: 1, symbol: "clock.fill", title: "Set the Date and Time",
         body: "The first solid grains have formed. Every clock in this Solar System counts from here.", extra: TimeZero.strings),
    Page(kind: .family, chapter: 9, event: 2, symbol: "person.2.fill", title: "Set Up Family Sharing",
         body: "Jupiter joined first, within a few million years, and is the organizer. It divides the family in two.",
         extra: Family.planets.map(\.name) + Family.strings),
    Page(kind: .brightness, chapter: 9, event: 3, symbol: "sun.min.fill", tint: .orange, title: "Brightness",
         body: "The Sun is now fusing hydrogen steadily.", extra: [Brightness.caption]),
    Page(kind: .finishing, chapter: 9, event: 3, from: 0.6, symbol: "globe.americas.fill", title: "Setting Up Your Planet…",
         body: "This may take a hundred million years. Don't turn off your star.", back: "", next: ""),
  ]

  /// The page up at `lu` of the way through an event, and how far through its own time it is.
  static func at(_ chapter: Int, _ event: Int, _ lu: Double) -> (index: Int, t: Double) {
    let mine = pages.indices.filter { pages[$0].chapter == chapter && pages[$0].event == event }
    guard let index = mine.last(where: { pages[$0].from <= lu }) ?? mine.first else {
      // (An event without a page of its own keeps the one before it up.)
      let before = pages.indices.last { (pages[$0].chapter, pages[$0].event) < (chapter, event) } ?? 0
      return (before, 0.5)
    }
    let from = pages[index].from
    let to = mine.first { $0 > index }.map { pages[$0].from } ?? 1
    return (index, min(1, max(0, (lu - from) / (to - from))))
  }

  /// Everything written on an event's pages.
  static func searchText(_ chapter: Int, _ event: Int) -> [String] {
    pages.filter { $0.chapter == chapter && $0.event == event }.flatMap(\.searchText)
  }

  /// When the button that leaves a page is held down.
  static func pressed(_ t: Double) -> Bool { t > 0.9 && t < 0.97 }

  /// Where the pointer is on the window (from its top-left corner): it rests off to the side while a
  /// page plays, then goes to the button that moves on.
  static func cursor(_ index: Int, _ t: Double) -> CGPoint {
    func target(_ p: Page) -> CGPoint {
      p.viaLink ? CGPoint(x: 52, y: size.height - 25) : CGPoint(x: size.width - 60, y: size.height - 25)
    }
    let rest = CGPoint(x: size.width * 0.8, y: size.height * 0.84)
    let from = index > 0 ? target(pages[index - 1]) : rest
    let a = smooth(t, 0, 0.16), b = pages[index].next.isEmpty ? 0 : smooth(t, 0.74, 0.88)
    let mid = CGPoint(x: from.x + (rest.x - from.x) * a, y: from.y + (rest.y - from.y) * a)
    let to = target(pages[index])
    return CGPoint(x: mid.x + (to.x - mid.x) * b, y: mid.y + (to.y - mid.y) * b)
  }

  /// A stable pseudo-random number in 0..<1.
  static func noise(_ i: Int, _ salt: Int) -> Double {
    var z = UInt64(bitPattern: Int64(i &* 7919 &+ salt &* 104_729 &+ 4321)) &+ 0x9E37_79B9_7F4A_7C15
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return Double(z % 100_000) / 100_000
  }
}

/// The Setup Assistant's window at one moment.
struct SetupAssistantView: View {
  let chapter, event: Int
  /// How far through the event.
  let lu: Double

  var body: some View {
    let (index, t) = SetupAssistant.at(chapter, event, lu)
    let page = SetupAssistant.pages[index]
    // Each page slides in from the right and fades out as the next is asked for.
    let shown = smooth(t, 0, 0.05) * (1 - smooth(t, 0.965, 1))
    VStack(spacing: 0) {
      VStack(spacing: 9) {
        Image(systemName: page.symbol).font(.system(size: 38)).foregroundStyle(page.tint).frame(height: 46)
        Text(page.title).font(.system(size: 23, weight: .bold)).multilineTextAlignment(.center)
        Text(page.body).font(.system(size: 12.5)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: 500)
        widget(page.kind, t).frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .padding(.top, 26).padding(.horizontal, 30).padding(.bottom, 10)
      .opacity(shown)
      .offset(x: 24 * (1 - smooth(t, 0, 0.05)))
      Rectangle().fill(Desk.text(0.12)).frame(height: 1)
      HStack(spacing: 8) {
        if let link = page.link {
          Text(link).font(.system(size: 12.5)).foregroundStyle(SetupAssistant.blue.opacity(page.viaLink && SetupAssistant.pressed(t) ? 0.5 : 1))
        }
        Spacer()
        if !page.back.isEmpty { SetupButton(label: page.back, dim: page.kind == .terms || index == 0) }
        if !page.next.isEmpty { SetupButton(label: page.next, main: true, pressed: !page.viaLink && SetupAssistant.pressed(t), dim: page.viaLink) }
      }
      .padding(.horizontal, 18)
      .frame(height: 50)
      .opacity(shown)
    }
    .foregroundStyle(Desk.text)
    .background(Desk.gray(0.14))
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Desk.text(0.16)))
    .compositingGroup()
    .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
  }

  @ViewBuilder private func widget(_ kind: SetupAssistant.Kind, _ t: Double) -> some View {
    switch kind {
    case .quick: Quick(t: t)
    case .forces: Forces(t: t)
    case .display: DisplayOptions(t: t)
    case .antimatter: Antimatter(t: t)
    case .terms: Terms(t: t)
    case .elements: Elements(t: t)
    case .picture: Picture(t: t)
    case .look: Look(t: t)
    case .analytics: Analytics(t: t)
    case .transparency: Transparency(t: t)
    case .airdrop: AirDropPhoto(t: t)
    case .location: Location(t: t)
    case .merge: Merge(t: t)
    case .update: Update(t: t)
    case .storage: Storage(t: t)
    case .star: Stars(t: t)
    case .timeZone: TimeZero(t: t)
    case .family: Family(t: t)
    case .brightness: Brightness(t: t)
    case .finishing: Finishing(t: t)
    }
  }
}

// MARK: - Shared parts

private struct SetupButton: View {
  let label: String
  var main = false
  var pressed = false
  var dim = false
  var body: some View {
    Text(label).font(.system(size: 12.5)).foregroundStyle(main && pressed ? Color.white : Desk.text(dim ? 0.3 : 1))
      .padding(.horizontal, 14).frame(minWidth: 68).frame(height: 26)
      .background(RoundedRectangle(cornerRadius: 6).fill(main && pressed ? SetupAssistant.blue : Desk.gray(0.3)))
      .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Desk.text(0.12)))
  }
}

/// The spokes that go round while something's being looked for. (Drawn here: the system's doesn't
/// draw when the scene is rendered to an image.)
private struct SetupSpinner: View {
  let t: Double
  var size: CGFloat = 16
  var body: some View {
    Canvas { ctx, s in
      let n = 8, phase = Int(t * 90) % n
      for k in 0..<n {
        let a = Double(k) / Double(n) * 2 * .pi - .pi / 2
        var p = Path()
        p.move(to: CGPoint(x: s.width / 2 + cos(a) * s.width * 0.22, y: s.height / 2 + sin(a) * s.height * 0.22))
        p.addLine(to: CGPoint(x: s.width / 2 + cos(a) * s.width * 0.46, y: s.height / 2 + sin(a) * s.height * 0.46))
        ctx.stroke(p, with: .color(Desk.text(0.15 + 0.7 * Double((k - phase + n) % n) / Double(n))), style: StrokeStyle(lineWidth: s.width * 0.11, lineCap: .round))
      }
    }
    .frame(width: size, height: size)
  }
}

private struct SetupBar: View {
  let value: Double
  var tint = SetupAssistant.blue
  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Desk.text(0.14))
        Capsule().fill(tint).frame(width: max(0, g.size.width * min(1, value)))
      }
    }
    .frame(height: 6)
  }
}

/// A white box with a border, like the lists and text boxes in Setup Assistant.
private struct SetupBox<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    content
      .background(Desk.gray(0.05))
      .clipShape(RoundedRectangle(cornerRadius: 6))
      .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Desk.text(0.2)))
  }
}

/// An option to pick, as a card with a blue ring when it's the one chosen.
private struct SetupCard<Content: View>: View {
  let selected: Bool
  @ViewBuilder var content: Content
  var body: some View {
    content
      .clipShape(RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? SetupAssistant.blue : Desk.text(0.18), lineWidth: selected ? 3 : 1))
  }
}

private func setupCaption(_ s: String) -> some View {
  Text(s).font(.system(size: 11.5)).foregroundStyle(Desk.text(0.6)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: 480)
}

// MARK: - The pages

/// Looking for another universe to copy from. There isn't one.
private struct Quick: View {
  let t: Double
  static let looking = "Looking for nearby universes…", none = "No other universes found."
  static let small = "This universe will be associated with itself. Its matter, energy and information will be stored locally, since there is nowhere else to put them."
  static let how = "See how your data is conserved…"
  static let strings = [looking, none, small, how]
  var body: some View {
    VStack(spacing: 6) {
      Spacer()
      HStack(spacing: 9) {
        if t < 0.6 { SetupSpinner(t: t) } else { Image(systemName: "xmark.circle.fill").foregroundStyle(Desk.text(0.4)) }
        Text(t < 0.6 ? Self.looking : Self.none).font(.system(size: 14))
      }
      Spacer()
      Image(systemName: "person.2.fill").font(.system(size: 15)).foregroundStyle(SetupAssistant.blue)
      Text(Self.small).font(.system(size: 10.5)).foregroundStyle(Desk.text(0.55)).multilineTextAlignment(.center).frame(maxWidth: 440)
      Text(Self.how).font(.system(size: 10.5)).foregroundStyle(SetupAssistant.blue)
    }
  }
}

/// Four tiles (as Accessibility has Vision, Motor, Hearing and Cognitive): the forces, coming apart
/// from one in the order they did.
private struct Forces: View {
  let t: Double
  static let tiles: [(symbol: String, name: String, does: String, when: String, at: Double)] = [
    ("arrow.down.to.line", "Gravity", "holds planets, stars and galaxies together", "separate from 10⁻⁴³ s", 0.14),
    ("link", "Strong", "holds quarks and nuclei together", "separate from 10⁻³⁶ s", 0.34),
    ("arrow.triangle.2.circlepath", "Weak", "lets one particle turn into another", "separate from 10⁻¹² s", 0.56),
    ("bolt.fill", "Electromagnetic", "light, chemistry and everything you can touch", "separate from 10⁻¹² s", 0.56),
  ]
  static let caption = "All four have separated by a trillionth of a second after the start."
  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        ForEach(Self.tiles.indices, id: \.self) { k in
          let tile = Self.tiles[k]
          let on = smooth(t, tile.at, tile.at + 0.1)
          VStack(spacing: 5) {
            Image(systemName: tile.symbol).font(.system(size: 24, weight: .light)).frame(height: 30)
            Text(tile.name).font(.system(size: 12.5, weight: .semibold))
            Text(tile.does).font(.system(size: 9.5)).foregroundStyle(Desk.text(0.6)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(tile.when).font(.system(size: 9.5, weight: .medium)).foregroundStyle(SetupAssistant.blue)
          }
          .padding(.horizontal, 7).padding(.vertical, 10)
          .frame(width: 132, height: 132)
          .background(RoundedRectangle(cornerRadius: 9).fill(Desk.gray(0.04)))
          .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Desk.text(0.14)))
          .opacity(0.22 + 0.78 * on)
          .scaleEffect(0.94 + 0.06 * on)
        }
      }
      setupCaption(t < 0.14 ? "One unified force, for now." : Self.caption)
    }
  }
}

/// Larger Text, Default or More Space: inflation picks More Space, by a factor of 10²⁶.
private struct DisplayOptions: View {
  let t: Double
  static let names = ["Larger Text", "Default", "More Space"]
  static let caption = "More Space: everything is now at least 10²⁶ times bigger. That took 10⁻³² seconds. Tiny ripples were scaled up too, and will grow into galaxies."
  var body: some View {
    let chosen = t < 0.22 ? 1 : 2
    let swell = smooth(t, 0.28, 0.75)
    VStack(spacing: 12) {
      HStack(spacing: 16) {
        ForEach(0..<3, id: \.self) { k in
          VStack(spacing: 6) {
            SetupCard(selected: k == chosen) {
              Canvas { ctx, size in
                let cells = k == 0 ? 3.0 : k == 1 ? 6 : 12 + 60 * swell
                let step = size.width / cells
                var p = Path()
                var x = step
                while x < size.width { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                var y = step
                while y < size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                ctx.stroke(p, with: .color(SetupAssistant.blue.opacity(0.55)), lineWidth: 0.6)
              }
              .frame(width: 150, height: 96)
              .background(Desk.gray(0.04))
            }
            Text(Self.names[k]).font(.system(size: 12, weight: k == chosen ? .semibold : .regular))
          }
        }
      }
      setupCaption(Self.caption).opacity(smooth(t, 0.3, 0.42))
    }
  }
}

/// Keep matter, antimatter or both: both, and they annihilate, all but one part in a billion.
private struct Antimatter: View {
  let t: Double
  static let options = ["Keep matter only", "Keep antimatter only", "Keep both, and let them sort it out"]
  static let done = "Done. For every billion pairs destroyed, one particle of matter was left over. Those leftovers are everything there will ever be."
  var body: some View {
    let fill = smooth(t, 0.22, 0.72)
    VStack(alignment: .leading, spacing: 9) {
      ForEach(Self.options.indices, id: \.self) { k in
        HStack(spacing: 8) {
          ZStack {
            Circle().fill(k == 2 ? SetupAssistant.blue : Desk.gray(0.04)).overlay(Circle().strokeBorder(Desk.text(k == 2 ? 0 : 0.3)))
            if k == 2 { Circle().fill(.white).frame(width: 6, height: 6) }
          }
          .frame(width: 15, height: 15)
          Text(Self.options[k]).font(.system(size: 13))
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        SetupBar(value: fill)
        Text(fill < 1 ? "Resolving conflicts… \(CosmicPrologue.group((1e9 * fill).rounded())) pairs annihilated" : Self.done)
          .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Desk.text(0.7)).fixedSize(horizontal: false, vertical: true)
      }
      .padding(.top, 10)
      .opacity(smooth(t, 0.16, 0.24))
    }
    .frame(width: 400, alignment: .leading)
  }
}

/// The licence: the Standard Model and the constants (CODATA 2022), scrolled through before agreeing.
private struct Terms: View {
  let t: Double

  enum Line {
    case head(String), text(String), formula(String), row(String, String)
  }
  static let lines: [Line] = [
    .head("STANDARD MODEL OF PARTICLE PHYSICS: LICENCE AGREEMENT"),
    .text("IMPORTANT: BY EXISTING IN THIS UNIVERSE YOU AGREE TO THE FOLLOWING TERMS."),
    .head("1. Symmetry"),
    .text("The licensed forces follow the gauge group SU(3) × SU(2) × U(1). The last two are supplied joined together and come apart during setup."),
    .head("2. The Lagrangian"),
    .formula("ℒ = −¼ F_{μν}F^{μν} + iψ̄D̸ψ + ψ̄_{i} y_{ij} ψ_{j} φ + h.c. + |D_{μ}φ|^{2} − V(φ)"),
    .text("Everything that happens is this, applied repeatedly."),
    .head("3. Particles supplied"),
    .row("Quarks", "up, down, charm, strange, top, bottom"),
    .row("Leptons", "electron, muon, tau, and a neutrino for each"),
    .row("Force carriers", "photon, 8 gluons, W⁺, W⁻, Z"),
    .row("Mass", "1 Higgs boson"),
    .text("Three generations of matter are supplied. Only the first is needed for everyday use."),
    .head("4. Confinement"),
    .text("Quarks are licensed in groups of three, or as a quark with an antiquark. They may not be used individually. Attempting to remove one creates more quarks."),
    .head("5. Conservation"),
    .text("Energy, momentum, angular momentum and electric charge are conserved. No refunds."),
    .head("6. Constants (CODATA 2022). Set at the factory; no reason is given."),
    .row("c", "299 792 458 m/s (exact)"),
    .row("h", "6.626 070 15 × 10⁻³⁴ J s (exact)"),
    .row("e", "1.602 176 634 × 10⁻¹⁹ C (exact)"),
    .row("k", "1.380 649 × 10⁻²³ J/K (exact)"),
    .row("G", "6.674 30(15) × 10⁻¹¹ m³ kg⁻¹ s⁻²"),
    .row("α⁻¹", "137.035 999 177(21)"),
    .row("mₑ", "9.109 383 7139(28) × 10⁻³¹ kg"),
    .row("mₚ", "1.672 621 925 95(52) × 10⁻²⁷ kg"),
    .row("mₚ/mₑ", "1836.152 673 426(32)"),
    .row("ε₀", "8.854 187 8188(14) × 10⁻¹² F/m"),
    .row("R∞", "10 973 731.568 157(12) m⁻¹"),
    .head("7. Exclusions"),
    .text("Gravity is not covered by this agreement. Nor are dark matter, dark energy, or the reason there is more matter than antimatter. Neutrinos are stated to have no mass; this is known to be wrong."),
    .head("8. Term"),
    .text("This agreement is effective from 10⁻¹² seconds and cannot be terminated."),
  ]
  static let searchText: [String] = lines.map {
    switch $0 {
    case let .head(s), let .text(s), let .formula(s): return s
    case let .row(a, b): return "\(a) = \(b)"
    }
  }
  /// How tall the whole text is, and the box it scrolls in.
  static let height: CGFloat = 702, box: CGFloat = 178

  var body: some View {
    let scroll = (Self.height - Self.box) * CGFloat(smooth(t, 0.08, 0.8))
    SetupBox {
      VStack(alignment: .leading, spacing: 5) {
        ForEach(Self.lines.indices, id: \.self) { k in
          switch Self.lines[k] {
          case .head(let s): Text(s).font(.system(size: 10.5, weight: .bold)).padding(.top, k == 0 ? 0 : 5)
          case .text(let s): Text(s).font(.system(size: 10.5)).fixedSize(horizontal: false, vertical: true)
          case .formula(let s): math(s, size: 13).frame(maxWidth: .infinity).padding(.vertical, 2)
          case let .row(a, b):
            HStack(spacing: 0) {
              Text(a).font(.system(size: 10.5, weight: .medium)).frame(width: 96, alignment: .leading)
              Text(b).font(.system(size: 10.5).monospacedDigit())
            }
          }
        }
      }
      .padding(.horizontal, 12).padding(.vertical, 9)
      .frame(width: 520, height: Self.height, alignment: .topLeading)
      .offset(y: -scroll)
      .frame(width: 520, height: Self.box, alignment: .top)
      .clipped()
      .overlay(alignment: .topTrailing) {
        // The scroller.
        Capsule().fill(Desk.text(0.3)).frame(width: 5, height: Self.box * Self.box / Self.height)
          .offset(x: -3, y: 3 + (Self.box - 6 - Self.box * Self.box / Self.height) * CGFloat(smooth(t, 0.08, 0.8)))
      }
    }
  }
}

/// A list to pick from (as the list of countries is): hydrogen, helium and a trace of lithium can be
/// had; the rest need stars.
private struct Elements: View {
  let t: Double
  static let rows: [(name: String, note: String, at: Double?)] = [
    ("Hydrogen", "75% by mass", 0.12), ("Helium", "25%", 0.3), ("Lithium", "a trace", 0.46),
    ("Beryllium", "falls apart; try again inside a star", nil), ("Carbon", "requires a star", nil), ("Oxygen", "requires a star", nil),
    ("Iron", "requires an exploding star", nil), ("Gold", "requires two neutron stars to collide", nil),
  ]
  var body: some View {
    let fill = smooth(t, 0.1, 0.82)
    VStack(spacing: 10) {
      SetupBox {
        VStack(spacing: 0) {
          ForEach(Self.rows.indices, id: \.self) { k in
            let row = Self.rows[k]
            let on = row.at.map { t >= $0 } ?? false
            HStack(spacing: 7) {
              Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(SetupAssistant.blue).opacity(on ? 1 : 0)
              Text(row.name).font(.system(size: 12))
              Spacer()
              Text(row.note).font(.system(size: 11)).foregroundStyle(Desk.text(0.55))
            }
            .padding(.horizontal, 9).frame(height: 19)
            .opacity(row.at == nil ? 0.45 : 1)
          }
        }
        .frame(width: 400)
        .padding(.vertical, 3)
      }
      VStack(spacing: 5) {
        SetupBar(value: fill, tint: .orange)
        Text(fill < 1 ? "Installing… about \(max(1, Int((17 * (1 - fill)).rounded(.up)))) minutes remaining" : "Installed. The universe is now too cool to make any more.")
          .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Desk.text(0.65))
      }
      .frame(width: 400)
    }
  }
}

/// The account picture: the oldest light there is, taken as the fog clears.
private struct Picture: View {
  let t: Double
  static let details: [(String, String)] = [
    ("Taken", "380,000 years after the start, at about 3,000 K"),
    ("Now", "stretched by the expansion from orange light to microwaves: 2.7 K"),
    ("Evenness", "the same in every direction to 1 part in 100,000"),
    ("Those speckles", "slightly denser spots: the seeds of every galaxy"),
    ("First opened", "1965, by Penzias and Wilson in New Jersey, who first blamed pigeons in the antenna"),
  ]
  var body: some View {
    let taken = t >= 0.36
    HStack(spacing: 22) {
      ZStack {
        if taken, let img = ProloguePhotos.image("cmb") {
          Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).scaleEffect(1.5)
        } else {
          RadialGradient(colors: [Color(red: 1, green: 0.8, blue: 0.45), Color(red: 0.9, green: 0.4, blue: 0.15)], center: .center, startRadius: 0, endRadius: 90)
          Text(t < 0.12 ? "3" : t < 0.24 ? "2" : "1").font(.system(size: 44, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.9))
        }
        Color.white.opacity(smooth(t, 0.33, 0.36) * (1 - smooth(t, 0.36, 0.48)))
      }
      .frame(width: 150, height: 150)
      .clipShape(Circle())
      .overlay(Circle().strokeBorder(Desk.text(0.25), lineWidth: 2))
      VStack(alignment: .leading, spacing: 5) {
        ForEach(Self.details.indices, id: \.self) { k in
          (Text(Self.details[k].0 + ": ").font(.system(size: 11.5, weight: .semibold)) + Text(Self.details[k].1).font(.system(size: 11.5)).foregroundColor(Desk.text(0.75)))
            .fixedSize(horizontal: false, vertical: true)
            .opacity(smooth(t, 0.42 + 0.07 * Double(k), 0.48 + 0.07 * Double(k)))
        }
      }
      .frame(width: 330, alignment: .leading)
    }
  }
}

/// Light, Dark or Auto. Light isn't available: there are no stars.
private struct Look: View {
  let t: Double
  static let options: [(name: String, note: String)] = [
    ("Light", "Unavailable: no light sources found"), ("Dark", "Nothing shines for the next 100 million years"),
    ("Auto", "Switches to Light when there are stars"),
  ]
  static let caption = "Dark matter (five times the ordinary kind) keeps running in the background, pulling the gas into clumps."
  var body: some View {
    let chosen = t < 0.18 ? -1 : 1
    VStack(spacing: 12) {
      HStack(alignment: .top, spacing: 16) {
        ForEach(0..<3, id: \.self) { k in
          VStack(spacing: 5) {
            SetupCard(selected: k == chosen) {
              ZStack {
                if k == 2 {
                  HStack(spacing: 0) { Color(white: 0.92); Color(white: 0.1) }
                } else {
                  Color(white: k == 0 ? 0.92 : 0.1)
                }
                // A little window on each.
                RoundedRectangle(cornerRadius: 4).fill(Color(white: k == 0 ? 1 : k == 1 ? 0.22 : 0.5))
                  .frame(width: 84, height: 50).shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                if k == 0 { Image(systemName: "nosign").font(.system(size: 30)).foregroundStyle(Color(white: 0.45)) }
              }
              .frame(width: 150, height: 92)
              .opacity(k == 0 ? 0.6 : 1)
            }
            Text(Self.options[k].name).font(.system(size: 12, weight: k == chosen ? .semibold : .regular))
            Text(Self.options[k].note).font(.system(size: 10)).foregroundStyle(Desk.text(0.55)).multilineTextAlignment(.center)
              .fixedSize(horizontal: false, vertical: true).frame(width: 150)
          }
        }
      }
      setupCaption(Self.caption).opacity(smooth(t, 0.3, 0.45))
    }
  }
}

/// The crash report of the first star to go.
private struct Analytics: View {
  let t: Double
  static let report: [(String, String)] = [
    ("Process:", "Star (Population III) [1]"),
    ("Made of:", "hydrogen and helium, nothing else"),
    ("Mass:", "a few hundred Suns"),
    ("Uptime:", "3,000,000 years"),
    ("Exception:", "OUT_OF_FUEL (core collapse)"),
    ("Termination:", "supernova"),
    ("Recovered:", "carbon, oxygen, silicon, iron"),
  ]
  static let share = "Share crash data with future stars (they will be made of it)"
  var body: some View {
    VStack(spacing: 10) {
      SetupBox {
        VStack(alignment: .leading, spacing: 3) {
          ForEach(Self.report.indices, id: \.self) { k in
            HStack(spacing: 0) {
              Text(Self.report[k].0).frame(width: 96, alignment: .leading).foregroundStyle(Desk.text(0.55))
              Text(Self.report[k].1)
            }
            .font(.system(size: 11, design: .monospaced))
            .opacity(t >= 0.4 + 0.05 * Double(k) ? 1 : 0)
          }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(width: 420, alignment: .leading)
      }
      HStack(spacing: 7) {
        RoundedRectangle(cornerRadius: 3.5).fill(SetupAssistant.blue).frame(width: 14, height: 14)
          .overlay(Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white))
        Text(Self.share).font(.system(size: 12))
      }
      .opacity(smooth(t, 0.7, 0.78))
    }
    .overlay(alignment: .top) {
      Text("Waiting for a star to quit…").font(.system(size: 12)).foregroundStyle(Desk.text(0.5)).opacity(t < 0.4 ? 1 : 0).padding(.top, 50)
    }
  }
}

/// Reionization: "Reduce transparency" goes off, and the fog between the galaxies clears.
private struct Transparency: View {
  let t: Double
  static let toggle = "Reduce transparency"
  var body: some View {
    let off = smooth(t, 0.12, 0.2), fill = smooth(t, 0.2, 0.85)
    VStack(spacing: 14) {
      HStack {
        Text(Self.toggle).font(.system(size: 13))
        Spacer()
        ZStack(alignment: off > 0.5 ? .leading : .trailing) {
          Capsule().fill(off > 0.5 ? Desk.text(0.2) : SetupAssistant.blue)
          Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.25), radius: 1, y: 1)
        }
        .frame(width: 38, height: 22)
      }
      .padding(.horizontal, 12).frame(width: 400, height: 40)
      .background(RoundedRectangle(cornerRadius: 8).fill(Desk.gray(0.05)))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Desk.text(0.14)))
      VStack(spacing: 5) {
        SetupBar(value: fill)
        Text(fill < 1 ? "Clearing the fog… about \(Int((850 * (1 - fill) / 10).rounded()) * 10) million years remaining" : "Clear. Light can now cross the universe.")
          .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Desk.text(0.65))
      }
      .frame(width: 400)
      .opacity(smooth(t, 0.16, 0.24))
    }
  }
}

/// A photo from JWST: a faint red smudge, one of the earliest galaxies seen.
private struct AirDropPhoto: View {
  let t: Double
  static let details: [(String, String)] = [
    ("From", "JWST, a telescope 1.5 million km from Earth"),
    ("In transit", "13.5 billion years"),
    ("Subject", "a galaxy, about 290 million years after the start: among the earliest ever seen"),
    ("Colour", "sent as ultraviolet, stretched to infrared on the way"),
  ]
  var body: some View {
    HStack(spacing: 20) {
      Canvas { ctx, size in
        for k in 0..<26 {
          let c = CGPoint(x: size.width * SetupAssistant.noise(k, 1), y: size.height * SetupAssistant.noise(k, 2))
          let r = 0.5 + 1.6 * SetupAssistant.noise(k, 3)
          ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.2 + 0.5 * SetupAssistant.noise(k, 4))))
        }
        let c = CGPoint(x: size.width * 0.5, y: size.height * 0.52)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 15, y: c.y - 11, width: 30, height: 22)),
                 with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.5, blue: 0.35), Color(red: 0.85, green: 0.15, blue: 0.1).opacity(0.7), .clear]), center: c, startRadius: 0, endRadius: 15))
      }
      .frame(width: 170, height: 124)
      .background(Color.black)
      .clipShape(RoundedRectangle(cornerRadius: 7))
      .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Desk.text(0.2)))
      VStack(alignment: .leading, spacing: 6) {
        ForEach(Self.details.indices, id: \.self) { k in
          (Text(Self.details[k].0 + ": ").font(.system(size: 11.5, weight: .semibold)) + Text(Self.details[k].1).font(.system(size: 11.5)).foregroundColor(Desk.text(0.75)))
            .fixedSize(horizontal: false, vertical: true)
            .opacity(smooth(t, 0.1 + 0.1 * Double(k), 0.18 + 0.1 * Double(k)))
        }
      }
      .frame(width: 310, alignment: .leading)
    }
  }
}

/// A galaxy of dots: a bright middle and two arms.
private struct SetupGalaxy: View {
  var arms = true
  var turn = 0.0
  var body: some View {
    Canvas { ctx, size in
      let c = CGPoint(x: size.width / 2, y: size.height / 2)
      let R = min(size.width, size.height * 1.7) / 2
      for k in 0..<(arms ? 420 : 90) {
        let f = SetupAssistant.noise(k, 11)
        var a = SetupAssistant.noise(k, 12) * 2 * .pi, d = pow(f, 1.6)
        if arms, k % 4 != 0 {
          a = (k % 2 == 0 ? 0 : .pi) + f * 5 + (SetupAssistant.noise(k, 13) - 0.5) * 0.7 + turn
          d = 0.12 + 0.88 * f
        }
        let p = CGPoint(x: c.x + cos(a) * d * R, y: c.y + sin(a) * d * R * 0.55)
        let r = 0.5 + 0.9 * SetupAssistant.noise(k, 14)
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                 with: .color(Color(red: 0.8 + 0.2 * f, green: 0.85, blue: 1 - 0.3 * f).opacity(0.35 + 0.6 * (1 - d))))
      }
      ctx.fill(Path(ellipseIn: CGRect(x: c.x - R * 0.2, y: c.y - R * 0.12, width: R * 0.4, height: R * 0.24)),
               with: .radialGradient(Gradient(colors: [.white.opacity(0.9), Color(red: 1, green: 0.9, blue: 0.7).opacity(0.4), .clear]), center: c, startRadius: 0, endRadius: R * 0.2))
    }
  }
}

/// Location Services: a pin on the Milky Way, whose first stars are forming.
private struct Location: View {
  let t: Double
  static let strings = ["Milky Way", "Oldest stars forming now. Some of them are still shining.", "Accuracy: within 50,000 light-years"]
  var body: some View {
    let drop = smooth(t, 0.15, 0.3)
    HStack(spacing: 18) {
      ZStack {
        SetupGalaxy(turn: t * 0.6).opacity(0.4 + 0.6 * smooth(t, 0, 0.5))
        Image(systemName: "mappin").font(.system(size: 26)).foregroundStyle(.red).shadow(color: .black, radius: 2)
          .offset(x: 46, y: -4 - 40 * (1 - drop)).opacity(drop)
      }
      .frame(width: 250, height: 134)
      .background(Color.black)
      .clipShape(RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Desk.text(0.2)))
      VStack(alignment: .leading, spacing: 5) {
        Text(Self.strings[0]).font(.system(size: 15, weight: .semibold))
        Text(Self.strings[1]).font(.system(size: 11.5)).foregroundStyle(Desk.text(0.7)).fixedSize(horizontal: false, vertical: true)
        Text(Self.strings[2]).font(.system(size: 11.5)).foregroundStyle(Desk.text(0.7))
      }
      .frame(width: 220, alignment: .leading)
      .opacity(smooth(t, 0.25, 0.35))
    }
  }
}

/// Migration Assistant again: a dwarf galaxy's stars are transferred into the Milky Way.
private struct Merge: View {
  let t: Double
  static let from = "Gaia-Enceladus", to = "Milky Way"
  static let moving = "Transferring stars…"
  static let done = "Done: its last big merger. The new stars keep their old orbits, long and backwards, which is how the merger was found in 2018."
  static let next = "Next transfer: Andromeda, in a few billion years (probably)."
  static let strings = [from, "dwarf galaxy", to, moving, done, next]
  var body: some View {
    let fill = smooth(t, 0.15, 0.7)
    VStack(spacing: 10) {
      HStack(spacing: 14) {
        VStack(spacing: 3) {
          SetupGalaxy(arms: false).opacity(1 - 0.8 * fill).frame(width: 70, height: 56).background(Color.black).clipShape(RoundedRectangle(cornerRadius: 7))
          Text(Self.from).font(.system(size: 11.5, weight: .medium))
          Text("dwarf galaxy").font(.system(size: 10)).foregroundStyle(Desk.text(0.55))
        }
        HStack(spacing: 5) {
          ForEach(0..<5, id: \.self) { k in
            Circle().fill(SetupAssistant.blue).frame(width: 5, height: 5)
              .opacity(fill < 1 ? 0.25 + 0.75 * (Int(t * 60) % 5 == k ? 1 : 0) : 0.25)
          }
        }
        VStack(spacing: 3) {
          SetupGalaxy(turn: t).frame(width: 150, height: 86).background(Color.black).clipShape(RoundedRectangle(cornerRadius: 7))
          Text(Self.to).font(.system(size: 11.5, weight: .medium))
        }
      }
      VStack(spacing: 5) {
        SetupBar(value: fill)
        Text(fill < 1 ? Self.moving : Self.done).font(.system(size: 11.5)).foregroundStyle(Desk.text(0.7))
          .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        Text(Self.next).font(.system(size: 11)).foregroundStyle(Desk.text(0.5)).opacity(smooth(t, 0.74, 0.82))
      }
      .frame(width: 440)
    }
  }
}

/// Elements 2.0: the periodic table fills in, with release notes saying which stars make what.
private struct Update: View {
  let t: Double
  static let notes: [(String, String)] = [
    ("Carbon, nitrogen", "from red giants"),
    ("Oxygen, silicon, calcium", "from giant stars that explode"),
    ("Iron", "mostly from white dwarfs that explode"),
    ("Gold, platinum, uranium", "from neutron stars that collide"),
  ]
  /// Each period's columns (the table's shape, without the two rows set apart below it).
  private static let cells: [(row: Int, col: Int)] = {
    var out: [(Int, Int)] = [(0, 0), (0, 17)]
    for r in 1...2 { out += [(r, 0), (r, 1)] + (12...17).map { (r, $0) } }
    for r in 3...6 { out += (0...17).map { (r, $0) } }
    return out
  }()
  var body: some View {
    let fill = smooth(t, 0.12, 0.85)
    let lit = 3 + Int(Double(Self.cells.count - 3) * fill)
    VStack(spacing: 10) {
      HStack(spacing: 20) {
        Canvas { ctx, size in
          let w = size.width / 18, h = size.height / 7
          for (n, cell) in Self.cells.enumerated() {
            let r = CGRect(x: CGFloat(cell.col) * w + 0.75, y: CGFloat(cell.row) * h + 0.75, width: w - 1.5, height: h - 1.5)
            ctx.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(n < 3 ? Color.orange : n < lit ? SetupAssistant.blue : Desk.text(0.12)))
          }
        }
        .frame(width: 234, height: 91)
        VStack(alignment: .leading, spacing: 5) {
          Text("What's new").font(.system(size: 11.5, weight: .semibold))
          ForEach(Self.notes.indices, id: \.self) { k in
            (Text("• " + Self.notes[k].0).font(.system(size: 11.5, weight: .medium)) + Text(", " + Self.notes[k].1).font(.system(size: 11.5)).foregroundColor(Desk.text(0.65)))
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .frame(width: 270, alignment: .leading)
      }
      VStack(spacing: 5) {
        SetupBar(value: fill)
        Text(fill < 1 ? "Installing element \(min(92, 3 + Int(89 * fill))) of 92…" : "92 elements installed. Updates continue for as long as stars die.")
          .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Desk.text(0.65))
      }
      .frame(width: 440)
    }
  }
}

/// The storage bar: 95% of everything is "System Data" nobody can identify.
private struct Storage: View {
  let t: Double
  static let parts: [(name: String, note: String, share: Double, color: Color)] = [
    ("Dark energy", "68%", 0.68, Color(red: 0.55, green: 0.4, blue: 0.95)),
    ("Dark matter", "27%", 0.27, Color(white: 0.45)),
    ("Everything else", "5%: stars, gas, planets, you", 0.05, SetupAssistant.blue),
  ]
  static let caption = "System Data can't be deleted, moved or identified. The dark energy has just taken over, and is pushing everything apart faster and faster."
  var body: some View {
    let grow = smooth(t, 0.08, 0.5)
    VStack(spacing: 11) {
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text("Universe").font(.system(size: 12.5, weight: .semibold))
          Spacer()
          Text("System Data: 95%").font(.system(size: 11.5)).foregroundStyle(Desk.text(0.6))
        }
        GeometryReader { g in
          HStack(spacing: 1) {
            ForEach(Self.parts.indices, id: \.self) { k in
              Self.parts[k].color.frame(width: g.size.width * Self.parts[k].share * (k == 2 ? 1 : grow))
            }
            Spacer(minLength: 0)
          }
          .background(Desk.text(0.12))
          .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .frame(height: 20)
        HStack(spacing: 16) {
          ForEach(Self.parts.indices, id: \.self) { k in
            HStack(spacing: 5) {
              Circle().fill(Self.parts[k].color).frame(width: 8, height: 8)
              Text(Self.parts[k].name + " ").font(.system(size: 11, weight: .medium)) + Text(Self.parts[k].note).font(.system(size: 11)).foregroundColor(Desk.text(0.6))
            }
          }
        }
      }
      .frame(width: 540)
      setupCaption(Self.caption).opacity(smooth(t, 0.4, 0.55))
    }
  }
}

/// A list of kinds of star with how long each lasts; the yellow dwarf is the one picked.
private struct Stars: View {
  let t: Double
  static let rows: [(name: String, life: String, color: Color)] = [
    ("Blue giant", "lasts 3 million years", Color(red: 0.55, green: 0.7, blue: 1)),
    ("White star", "1 billion years", Color(white: 0.92)),
    ("Yellow dwarf", "10 billion years, steady", Color(red: 1, green: 0.85, blue: 0.35)),
    ("Orange dwarf", "30 billion years", Color(red: 1, green: 0.6, blue: 0.3)),
    ("Red dwarf", "trillions of years; flares", Color(red: 0.95, green: 0.35, blue: 0.3)),
  ]
  static let caption = "Yellow dwarf: one of thousands of stars born together in the same cloud. Its siblings have since drifted off."
  var body: some View {
    // (The highlight steps down the list to the one it settles on.)
    let chosen = min(2, Int(t / 0.13))
    VStack(spacing: 11) {
      SetupBox {
        VStack(spacing: 0) {
          ForEach(Self.rows.indices, id: \.self) { k in
            HStack(spacing: 8) {
              Circle().fill(Self.rows[k].color).frame(width: 9, height: 9).overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
              Text(Self.rows[k].name).font(.system(size: 12))
              Spacer()
              Text(Self.rows[k].life).font(.system(size: 11)).opacity(0.75)
            }
            .padding(.horizontal, 9).frame(height: 21)
            .foregroundStyle(k == chosen ? Color.white : Desk.text)
            .background(k == chosen ? SetupAssistant.blue : Color.clear)
          }
        }
        .frame(width: 360)
      }
      setupCaption(Self.caption).opacity(smooth(t, 0.34, 0.46))
    }
  }
}

/// The clock is set to zero at the first solid grains.
private struct TimeZero: View {
  let t: Double
  static let strings = ["00:00:00", "4,568,000,000 years ago", "Time Zone", "Solar System Standard Time",
                        "Some of those grains are still out there, and will be delivered later inside meteorites."]
  var body: some View {
    VStack(spacing: 9) {
      Text(Self.strings[0]).font(.system(size: 40, weight: .light).monospacedDigit())
      Text(Self.strings[1]).font(.system(size: 13, weight: .medium)).foregroundStyle(Desk.text(0.7))
      HStack {
        Text(Self.strings[2]).font(.system(size: 12.5))
        Spacer()
        Text(Self.strings[3]).font(.system(size: 12.5)).foregroundStyle(Desk.text(0.6))
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(Desk.text(0.5))
      }
      .padding(.horizontal, 12).frame(width: 380, height: 34)
      .background(RoundedRectangle(cornerRadius: 8).fill(Desk.gray(0.05)))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Desk.text(0.14)))
      .opacity(smooth(t, 0.15, 0.25))
      setupCaption(Self.strings[4]).opacity(smooth(t, 0.35, 0.47))
    }
  }
}

/// Family Sharing: Jupiter is the organizer, and splits the family into rock and metal, gas and ice.
private struct Family: View {
  let t: Double
  static let planets: [(name: String, size: CGFloat, color: Color)] = [
    ("Mercury", 14, Color(white: 0.6)), ("Venus", 20, Color(red: 0.9, green: 0.8, blue: 0.55)), ("Earth", 21, Color(red: 0.3, green: 0.6, blue: 1)),
    ("Mars", 16, Color(red: 0.9, green: 0.4, blue: 0.25)), ("Jupiter", 46, Color(red: 0.85, green: 0.7, blue: 0.5)),
    ("Saturn", 40, Color(red: 0.92, green: 0.82, blue: 0.55)), ("Uranus", 30, Color(red: 0.55, green: 0.85, blue: 0.9)),
    ("Neptune", 29, Color(red: 0.35, green: 0.45, blue: 0.95)),
  ]
  static let strings = ["Organizer", "Invited", "Inner: rock and metal", "Outer: gas and ice", "Nothing much crosses between the two halves afterwards."]
  var body: some View {
    VStack(spacing: 9) {
      HStack(alignment: .bottom, spacing: 0) {
        ForEach(Self.planets.indices, id: \.self) { k in
          let p = Self.planets[k]
          let organizer = k == 4
          let shown = organizer ? smooth(t, 0.05, 0.15) : smooth(t, 0.3 + 0.04 * Double(k), 0.38 + 0.04 * Double(k))
          if k == 4 { Rectangle().fill(Desk.text(0.25)).frame(width: 1, height: 96).padding(.horizontal, 7).opacity(smooth(t, 0.2, 0.3)) }
          VStack(spacing: 4) {
            Spacer(minLength: 0)
            Circle().fill(organizer ? AnyShapeStyle(p.color) : AnyShapeStyle(p.color.opacity(0.25)))
              .overlay(Circle().strokeBorder(p.color, style: StrokeStyle(lineWidth: 1.2, dash: organizer ? [] : [3, 2.5])))
              .frame(width: p.size, height: p.size)
            Text(p.name).font(.system(size: 10.5, weight: organizer ? .semibold : .regular))
            Text(organizer ? Self.strings[0] : Self.strings[1]).font(.system(size: 9)).foregroundStyle(organizer ? SetupAssistant.blue : Desk.text(0.5))
          }
          .frame(width: 62, height: 96)
          .opacity(shown)
        }
      }
      HStack(spacing: 0) {
        Text(Self.strings[2]).frame(width: 248)
        Text(Self.strings[3]).frame(width: 263)
      }
      .font(.system(size: 11, weight: .medium)).foregroundStyle(Desk.text(0.65))
      .opacity(smooth(t, 0.22, 0.32))
      setupCaption(Self.strings[4]).opacity(smooth(t, 0.5, 0.62))
    }
  }
}

/// The Sun's brightness: 70% of today's, turned up slowly from here on.
private struct Brightness: View {
  let t: Double
  static let caption = "70% of what it will be. Auto-brightness turns it up slowly for the next ten billion years."
  var body: some View {
    let v = 0.7 * smooth(t, 0.08, 0.45)
    VStack(spacing: 12) {
      HStack(spacing: 10) {
        Image(systemName: "sun.min.fill").font(.system(size: 14)).foregroundStyle(Desk.text(0.55))
        GeometryReader { g in
          ZStack(alignment: .leading) {
            Capsule().fill(Desk.text(0.14)).frame(height: 5)
            Capsule().fill(Color.orange).frame(width: g.size.width * v, height: 5)
            Circle().fill(.white).frame(width: 18, height: 18).shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
              .offset(x: (g.size.width - 18) * v)
          }
          .frame(maxHeight: .infinity)
        }
        .frame(width: 340, height: 20)
        Image(systemName: "sun.max.fill").font(.system(size: 19)).foregroundStyle(Desk.text(0.55))
      }
      Text("\(Int((v * 100).rounded()))%").font(.system(size: 22, weight: .semibold).monospacedDigit())
      setupCaption(Self.caption).opacity(smooth(t, 0.4, 0.55))
    }
  }
}

private struct Finishing: View {
  let t: Double
  var body: some View {
    SetupSpinner(t: t, size: 28).padding(.bottom, 30)
  }
}
