import SwiftUI

// Windows that replace plain photographs and "software update" panels: a spreadsheet, a work
// anniversary, an air-quality alert, a step counter, a flight tracker, a relatives match, a launch
// slide, a subscription offer, a symbol keyboard, a database console, a place that has closed.
// `t` is how far through the event it is (0…1).

private let ink = Color(white: 0.1), faint = Color(white: 0.45)

/// The Uruk accounts as a spreadsheet: toolbar, formula bar, lettered columns, numbered rows, sheet tabs.
struct SheetApp: View {
  let title: String
  let rows: [(String, String)]
  let t: Double
  private static let green = Color(red: 0.13, green: 0.55, blue: 0.3)
  private static let signs = ["𒊺", "𒇻", "𒁉", "𒍑", "𒆳"]
  private static let widths: [CGFloat] = [150, 70, 70, 70, 150]

  private func cell(_ s: String, _ col: Int, bold: Bool = false, right: Bool = false, selected: Bool = false, fill: Color = .white) -> some View {
    Text(s).font(.system(size: 11.5, weight: bold ? .semibold : .regular)).monospacedDigit().foregroundStyle(ink).lineLimit(1)
      .padding(.horizontal, 5).frame(width: Self.widths[col], height: 21, alignment: right ? .trailing : .leading)
      .background(fill).overlay(Rectangle().stroke(Color(white: 0.85), lineWidth: 0.5))
      .overlay(Rectangle().stroke(Self.green, lineWidth: selected ? 2 : 0))
  }

  private func head(_ s: String, width: CGFloat, on: Bool = false) -> some View {
    Text(s).font(.system(size: 10)).foregroundStyle(on ? Self.green : faint).frame(width: width, height: 19)
      .background(on ? Color(red: 0.86, green: 0.93, blue: 0.88) : Color(white: 0.94)).overlay(Rectangle().stroke(Color(white: 0.82), lineWidth: 0.5))
  }

  var body: some View {
    let shown = Int(Double(rows.count) * smooth(t, 0.1, 0.7) + 0.5)
    let done = t > 0.78
    let sel = done ? rows.count + 2 : min(shown + 1, rows.count + 1)   // the selected row (1-based)
    let formula = done ? "=COUNTA(A2:A\(rows.count + 1)) & \" items · 0 stories\"" : shown > 0 ? rows[min(shown, rows.count) - 1].0 : "Item"
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        ForEach(["arrow.uturn.backward", "arrow.uturn.forward", "paintbrush", "bold", "italic", "underline", "text.alignleft", "dollarsign", "percent", "sum", "chart.bar", "line.3.horizontal.decrease"], id: \.self) {
          Image(systemName: $0).font(.system(size: 11)).foregroundStyle(Color(white: 0.3))
        }
        Spacer()
        Text("Share").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 10).frame(height: 20).background(RoundedRectangle(cornerRadius: 4).fill(Self.green))
      }
      .padding(.horizontal, 10).frame(height: 30).background(Color(white: 0.96))
      HStack(spacing: 0) {
        Text("\(done ? "A" : "A")\(sel)").font(.system(size: 10.5)).foregroundStyle(ink).frame(width: 46, height: 22).overlay(Rectangle().stroke(Color(white: 0.82), lineWidth: 0.5))
        Text("fx").font(.system(size: 11, design: .serif)).italic().foregroundStyle(faint).frame(width: 26)
        Text(formula).font(.system(size: 11)).foregroundStyle(ink).lineLimit(1)
        Spacer()
      }
      .frame(height: 22).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.82), lineWidth: 0.5))
      VStack(spacing: 0) {
        HStack(spacing: 0) {
          head("", width: 30)
          ForEach(0..<5, id: \.self) { head(["A", "B", "C", "D", "E"][$0], width: Self.widths[$0], on: $0 == 0) }
        }
        HStack(spacing: 0) {
          head("1", width: 30, on: sel == 1)
          ForEach(Array(["Item", "Amount", "Unit", "Sign", "Received by"].enumerated()), id: \.offset) { k, s in
            cell(s, k, bold: true, selected: sel == 1 && k == 0, fill: Color(red: 0.9, green: 0.95, blue: 0.91))
          }
        }
        ForEach(0..<(rows.count + 3), id: \.self) { k in
          let filled = k < shown, parts = k < rows.count ? rows[k].1.split(separator: " ", maxSplits: 1).map(String.init) : []
          HStack(spacing: 0) {
            head("\(k + 2)", width: 30, on: sel == k + 2)
            if k < rows.count {
              cell(filled ? rows[k].0 : "", 0, selected: sel == k + 2)
              cell(filled ? parts[0] : "", 1, right: true)
              cell(filled ? (parts.count > 1 ? parts[1] : "head") : "", 2)
              cell(filled ? Self.signs[k % 5] : "", 3)
              cell(filled ? "Kushim" : "", 4)
            } else if k == rows.count && done {
              cell("\(rows.count) items · 0 stories", 0, bold: true, selected: true)
              cell("", 1); cell("", 2); cell("", 3); cell("", 4)
            } else {
              ForEach(0..<5, id: \.self) { cell("", $0) }
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Spacer(minLength: 0)
      HStack(spacing: 0) {
        Image(systemName: "plus").font(.system(size: 10)).foregroundStyle(faint).frame(width: 30)
        ForEach(Array(["Temple of Inanna", "Rations", "Owed"].enumerated()), id: \.offset) { k, s in
          Text(s).font(.system(size: 10.5, weight: k == 0 ? .semibold : .regular)).foregroundStyle(k == 0 ? Self.green : faint)
            .padding(.horizontal, 12).frame(height: 22).background(k == 0 ? Color.white : .clear)
        }
        Spacer()
        Text("Kushim: perhaps the first name ever written").font(.system(size: 9.5)).foregroundStyle(faint).padding(.trailing, 10)
          .opacity(smooth(t, 0.8, 0.92))
      }
      .frame(height: 22).background(Color(white: 0.93))
    }
    .background(Color.white)
  }
}

/// Stromatolites as a work anniversary on a professional network.
struct WorkAnniversary: View {
  let t: Double
  private static let blue = Color(red: 0.04, green: 0.4, blue: 0.76)
  var body: some View {
    let likes = Int(3_480 * smooth(t, 0.3, 0.9))
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        HStack(spacing: 2) {
          Text("linked").font(.system(size: 15, weight: .heavy)).foregroundStyle(ink)
          Text("before").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white).padding(.horizontal, 3).frame(height: 18).background(RoundedRectangle(cornerRadius: 3).fill(Self.blue))
        }
        Spacer()
        ForEach(["house.fill", "person.2.fill", "briefcase.fill", "bell.fill"], id: \.self) { Image(systemName: $0).font(.system(size: 12)).foregroundStyle(faint) }
      }
      .padding(.horizontal, 14).frame(height: 34).background(Color.white)
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 9) {
          Circle().fill(Color(red: 0.2, green: 0.55, blue: 0.5)).frame(width: 38, height: 38).overlay(Image(systemName: "circle.hexagongrid.fill").foregroundStyle(.white))
          VStack(alignment: .leading, spacing: 1) {
            Text("Cyanobacteria").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(ink)
            Text("Photosynthesis at Shark Bay · 3.48 billion years · Open to nothing").font(.system(size: 9.5)).foregroundStyle(faint)
          }
        }
        Text("Celebrating 3.48 billion years in the same role. Same mat, same shallow water, same job: sunlight in, sugar out, one thin layer of rock a year. Never promoted. Never needed to be. 🪨")
          .font(.system(size: 11.5)).foregroundStyle(ink).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        ZStack(alignment: .bottomLeading) {
          Group { if let img = ProloguePhotos.image("stromatolites") { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) } else { Color.gray } }
            .frame(maxWidth: .infinity).frame(height: 150).clipped()
          Text("🎉  Work anniversary").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 9).frame(height: 24)
            .background(Capsule().fill(Self.blue)).padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        Text("👏 \(likes.formatted())  ·  \(t > 0.6 ? 2 : 1) comment\(t > 0.6 ? "s" : "")").font(.system(size: 10)).foregroundStyle(faint)
        Divider()
        comment("Archaea", "Congrats! Still no nucleus?")
        if t > 0.6 { comment("Eukaryote (recruiter)", "Love this. Would you be open to moving inside one of our cells? Remote-friendly.").opacity(smooth(t, 0.6, 0.68)) }
      }
      .padding(14).background(Color.white).padding(.top, 8)
      Spacer(minLength: 0)
    }
    .background(Color(red: 0.95, green: 0.94, blue: 0.92))
  }
  private func comment(_ who: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(who).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(ink)
      Text(text).font(.system(size: 10.5)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
    }
    .padding(7).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.95)))
  }
}

/// The Great Oxidation as an air-quality alert: oxygen climbs from nothing into the red.
struct AirQuality: View {
  let t: Double
  /// The other readings: the gas, its level, which way it's heading, and what that means.
  static let gases: [(String, String, String, String)] = [
    ("METHANE", "Falling", "arrow.down.right", "Oxygen destroys it. It was keeping Earth warm"),
    ("OZONE", "New", "arrow.up.right", "A sunscreen layer starts to form"),
    ("FORECAST", "Ice", "snowflake", "Less methane: a global freeze follows"),
  ]
  var body: some View {
    let f = smooth(t, 0.1, 0.85)
    let level: (String, Color) = f < 0.25 ? ("Good", .green) : f < 0.5 ? ("Moderate", .yellow) : f < 0.75 ? ("Unhealthy", .orange) : ("Hazardous", Color(red: 0.6, green: 0.1, blue: 0.35))
    VStack(alignment: .leading, spacing: 10) {
      Text("AIR QUALITY · EARTH").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(String(format: "%.2f%%", 2 * f)).font(.system(size: 44, weight: .light)).monospacedDigit().foregroundStyle(.white)
        Text("oxygen").font(.system(size: 15)).foregroundStyle(.white.opacity(0.8))
      }
      Text(level.0 + (f < 0.25 ? "" : " for nearly everything alive")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
      GeometryReader { g in
        ZStack(alignment: .leading) {
          Capsule().fill(LinearGradient(colors: [.green, .yellow, .orange, .red, Color(red: 0.5, green: 0.1, blue: 0.4)], startPoint: .leading, endPoint: .trailing)).frame(height: 6)
          Circle().fill(.white).frame(width: 12, height: 12).overlay(Circle().stroke(.black.opacity(0.3))).offset(x: (g.size.width - 12) * f)
        }
      }
      .frame(height: 12)
      Text("Primary pollutant: O₂, a waste gas from cyanobacteria. It is corrosive and poisons most existing life. Sensitive groups (all anaerobes) should move to mud, deep water, or somebody's gut.")
        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.85)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 7) {
        ForEach(Array(Self.gases.enumerated()), id: \.offset) { k, gas in
          VStack(alignment: .leading, spacing: 2) {
            Text(gas.0).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 3) {
              Text(gas.1).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
              Image(systemName: gas.2).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.8))
            }
            Text(gas.3).font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
          }
          .padding(8).frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
          .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.14)))
          .opacity(smooth(t, 0.3 + 0.1 * Double(k), 0.4 + 0.1 * Double(k)))
        }
      }
      Spacer(minLength: 0)
      HStack(spacing: 6) {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
        Text("Also: the iron dissolved in the oceans is rusting out and settling as red bands. Forecast: this continues for 200 million years.")
          .font(.system(size: 10.5)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
      }
      .padding(9).background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.25))).opacity(smooth(t, 0.6, 0.72))
    }
    .padding(18)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(LinearGradient(colors: [Color(red: 0.25, green: 0.4, blue: 0.55), level.1.opacity(0.75)], startPoint: .top, endPoint: .bottom))
  }
}

/// Tiktaalik in a step counter: the first few steps anyone took.
struct StepCounter: View {
  let t: Double
  var body: some View {
    let steps = Int(4 * smooth(t, 0.15, 0.75) + 0.3)
    VStack(spacing: 12) {
      HStack { Text("Activity").font(.system(size: 19, weight: .bold)).foregroundStyle(.white); Spacer(); Text("Tiktaalik · 375 Ma").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5)) }
      ZStack {
        Circle().stroke(Color.red.opacity(0.2), lineWidth: 16)
        Circle().trim(from: 0, to: Double(steps) / 4 * 0.04 + 0.002).stroke(Color(red: 1, green: 0.2, blue: 0.35), style: StrokeStyle(lineWidth: 16, lineCap: .round)).rotationEffect(.degrees(-90))
        VStack(spacing: 0) {
          Text("\(steps)").font(.system(size: 54, weight: .bold, design: .rounded)).foregroundStyle(.white)
          Text("STEPS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
        }
      }
      .frame(width: 150, height: 150)
      Text("Goal: 10,000").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
      if steps >= 4 {
        HStack(spacing: 8) {
          Image(systemName: "trophy.fill").foregroundStyle(.yellow)
          VStack(alignment: .leading, spacing: 1) {
            Text("New record: most steps by a vertebrate").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
            Text("Previous record: 0. Achieved with fins, wrists, a neck and lungs.").font(.system(size: 10)).foregroundStyle(.white.opacity(0.65))
          }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.1)))
      }
      Spacer(minLength: 0)
    }
    .padding(18).background(Color.black)
  }
}

/// Meganeura on a live flight tracker: the only thing in the air.
struct FlightTracker: View {
  let t: Double
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 9) {
        Text("MGN300").font(.system(size: 20, weight: .heavy)).foregroundStyle(.white)
        Text("Meganeura monyi").font(.system(size: 11)).foregroundStyle(Color(red: 1, green: 0.8, blue: 0.2))
        ForEach([("FROM", "Coal swamp"), ("TO", "Other coal swamp"), ("ALTITUDE", "3 m"), ("WINGSPAN", "70 cm"), ("AIRFRAME", "Griffinfly, 4 wings"), ("OXYGEN", "about 30% (today: 21%)")], id: \.0) { k, v in
          VStack(alignment: .leading, spacing: 0) {
            Text(k).font(.system(size: 8, weight: .semibold)).foregroundStyle(.white.opacity(0.45))
            Text(v).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
          }
        }
        Spacer(minLength: 0)
        Text("Aircraft in the sky: insects only.\nBirds: due in 150 million years.").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.6))
      }
      .padding(14).frame(width: 190, alignment: .leading).frame(maxHeight: .infinity).background(Color(white: 0.13))
      Canvas { c, s in
        c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(red: 0.16, green: 0.3, blue: 0.24)))
        for k in 0..<9 {   // swamp pools
          let x = s.width * CGFloat((k * 37 % 100)) / 100, y = s.height * CGFloat((k * 61 % 100)) / 100
          c.fill(Path(ellipseIn: CGRect(x: x - 30, y: y - 14, width: 70 + CGFloat(k % 3) * 20, height: 30 + CGFloat(k % 2) * 14)), with: .color(Color(red: 0.12, green: 0.24, blue: 0.3)))
        }
        func at(_ u: Double) -> CGPoint { CGPoint(x: s.width * (0.1 + 0.8 * u), y: s.height * (0.7 - 0.4 * u + 0.12 * sin(u * 9))) }
        var path = Path(); path.move(to: at(0))
        let f = smooth(t, 0.05, 0.95)
        for k in 1...60 where Double(k) / 60 <= f { path.addLine(to: at(Double(k) / 60)) }
        c.stroke(path, with: .color(Color(red: 1, green: 0.8, blue: 0.2)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        let p = at(f), q = at(min(f + 0.02, 1))
        var plane = c; plane.translateBy(x: p.x, y: p.y); plane.rotate(by: .radians(atan2(q.y - p.y, q.x - p.x)))
        var body = Path(); body.addRoundedRect(in: CGRect(x: -16, y: -1.5, width: 28, height: 3), cornerSize: CGSize(width: 1.5, height: 1.5))
        for dx in [2.0, 8.0] { body.addEllipse(in: CGRect(x: dx - 3, y: -17, width: 6, height: 34)) }
        plane.fill(body, with: .color(Color(red: 1, green: 0.8, blue: 0.2)))
      }
    }
  }
}

/// Dimetrodon as a match on a DNA-relatives service.
struct RelativeMatch: View {
  let t: Double
  private func row(_ name: String, _ relation: String, _ note: String, _ pct: Double, _ photo: String?, _ symbol: String) -> some View {
    HStack(spacing: 10) {
      Group {
        if let photo, let img = ProloguePhotos.image(photo) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
        else { Color(white: 0.85).overlay(Image(systemName: symbol).foregroundStyle(faint)) }
      }
      .frame(width: 42, height: 42).clipShape(Circle())
      VStack(alignment: .leading, spacing: 1) {
        Text(name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(ink)
        Text(relation).font(.system(size: 10.5)).foregroundStyle(Color(red: 0.45, green: 0.25, blue: 0.6))
        Text(note).font(.system(size: 9.5)).foregroundStyle(faint)
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 3) {
        Capsule().fill(Color(white: 0.88)).frame(width: 70, height: 5).overlay(alignment: .leading) { Capsule().fill(Color(red: 0.55, green: 0.3, blue: 0.7)).frame(width: 70 * pct) }
        Text(pct > 0 ? "same branch" : "no match").font(.system(size: 9)).foregroundStyle(faint)
      }
    }
    .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(.white))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack { Text("23andUs").font(.system(size: 15, weight: .heavy)).foregroundStyle(Color(red: 0.45, green: 0.25, blue: 0.6)); Spacer(); Text("DNA Relatives").font(.system(size: 10.5)).foregroundStyle(faint) }
      Text("You have 1 new relative").font(.system(size: 17, weight: .bold)).foregroundStyle(ink)
      row("Dimetrodon", "Great-uncle, about 100 million times removed", "Synapsid · Texas · 295 million years ago · has a sail", 0.6 * smooth(t, 0.15, 0.5), "dimetrodon", "pawprint.fill")
      if t > 0.55 { row("Every dinosaur", "Not your family. Common mistake", "Split from your line 20 million years before this", 0, nil, "xmark").opacity(smooth(t, 0.55, 0.65)) }
      if t > 0.78 {
        Text("What you share: one opening in the skull behind each eye, and teeth of different shapes for different jobs. It's why you have incisors and molars.")
          .font(.system(size: 10.5)).foregroundStyle(ink).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 2).opacity(smooth(t, 0.78, 0.88))
      }
      Spacer(minLength: 0)
    }
    .padding(16).background(Color(red: 0.96, green: 0.94, blue: 0.98))
  }
}

/// Homo sapiens announced in a presentation app: the slide navigator down the left, the slide being
/// shown in the middle (the deck is stepped through as the event goes on), presenter notes below.
struct LaunchSlide: View {
  let t: Double
  private static let specs = [("1,350 cc", "brain"), ("20 W", "to run it"), ("∞", "things to say"), ("0", "fur, mostly")]
  private static let notes = ["Pause. Let them wait 3.5 billion years.", "Hold for applause (clapping not invented yet).", "If asked about Neanderthals: “a valued partner”.",
                              "Do NOT promise a date for the other continents.", "Leave this one up. Don't mention the childbirth trade-off."]
  private static let base = CGSize(width: 480, height: 270)

  /// Slide `k` at its natural size (480 × 270).
  @ViewBuilder private func slide(_ k: Int) -> some View {
    ZStack {
      RadialGradient(colors: [Color(white: 0.24), .black], center: .center, startRadius: 5, endRadius: 300)
      switch k {
      case 0:
        Text("One more thing.").font(.system(size: 30, weight: .medium)).foregroundStyle(.white.opacity(0.85))
      case 1:
        VStack(spacing: 10) {
          Text("Homo sapiens").font(.system(size: 46, weight: .semibold)).foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.55)], startPoint: .top, endPoint: .bottom))
          Text("The thinnest skull we’ve ever made.").font(.system(size: 16)).foregroundStyle(.white.opacity(0.7))
        }
      case 2:
        VStack(alignment: .leading, spacing: 9) {
          Text("vs. the previous model").font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
          ForEach([("Language", 1.0, "full"), ("Throwing arm", 0.85, "better"), ("Brow ridge", 0.2, "removed"), ("Strength", 0.45, "worse, honestly")], id: \.0) { name, f, note in
            HStack(spacing: 8) {
              Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).frame(width: 100, alignment: .leading)
              Capsule().fill(LinearGradient(colors: [Color(red: 0.3, green: 0.6, blue: 1), Color(red: 0.6, green: 0.4, blue: 1)], startPoint: .leading, endPoint: .trailing)).frame(width: 190 * f, height: 10)
              Text(note).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            }
          }
        }
      case 3:
        VStack(spacing: 8) {
          Text("Available now in Africa.").font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
          Text("Other continents coming soon.").font(.system(size: 16)).foregroundStyle(.white.opacity(0.65))
        }
      default:
        // The overview the deck ends (and rests) on: the name, the line, the numbers.
        VStack(spacing: 9) {
          Text("Homo sapiens").font(.system(size: 40, weight: .semibold)).foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.55)], startPoint: .top, endPoint: .bottom))
          Text("The thinnest skull we’ve ever made.").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
          HStack(spacing: 28) {
            ForEach(Array(Self.specs.enumerated()), id: \.offset) { _, s in
              VStack(spacing: 2) {
                Text(s.0).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text(s.1).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55))
              }
            }
          }
          .padding(.top, 10)
          HStack {
            Text("Available now in Africa. Other continents coming soon.")
            Spacer()
            Text("Jebel Irhoud, Morocco · ~300,000 years ago")
          }
          .font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.45)).padding(.horizontal, 18).padding(.top, 22)
        }
      }
    }
    .frame(width: Self.base.width, height: Self.base.height)
  }

  private func scaled(_ k: Int, width: CGFloat) -> some View {
    let f = width / Self.base.width
    return slide(k).scaleEffect(f).frame(width: width, height: Self.base.height * f)
  }

  private func tool(_ symbol: String, _ name: String) -> some View {
    VStack(spacing: 2) {
      Image(systemName: symbol).font(.system(size: 13)).frame(height: 15)
      Text(name).font(.system(size: 8.5))
    }
    .foregroundStyle(Color(white: 0.82)).frame(width: 46)
  }

  var body: some View {
    let now = min(4, Int(smooth(t, 0.3, 0.8) * 4.999))  // reaches the overview by 0.7 or so, and stays on it
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        tool("sidebar.left", "View"); tool("plus.magnifyingglass", "Zoom"); tool("plus.rectangle", "Add Slide")
        Spacer()
        tool("play.fill", "Play")
        Spacer()
        tool("tablecells", "Table"); tool("chart.pie", "Chart"); tool("textformat", "Text"); tool("square.on.circle", "Shape"); tool("photo", "Media")
        Spacer()
        tool("paintbrush", "Format"); tool("sparkles", "Animate"); tool("doc", "Document")
      }
      .padding(.horizontal, 8).frame(height: 42).background(Color(white: 0.2))
      Rectangle().fill(.black).frame(height: 1)
      HStack(spacing: 0) {
        VStack(spacing: 7) {
          ForEach(0..<5, id: \.self) { k in
            HStack(alignment: .bottom, spacing: 5) {
              Text("\(k + 1)").font(.system(size: 9, weight: .medium)).foregroundStyle(Color(white: k == now ? 1 : 0.6)).frame(width: 10)
              scaled(k, width: 92).clipShape(RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(red: 1, green: 0.75, blue: 0.1), lineWidth: k == now ? 2.5 : 0))
            }
          }
          Spacer(minLength: 0)
        }
        .padding(.vertical, 9).frame(width: 124).background(Color(white: 0.15))
        VStack(spacing: 0) {
          GeometryReader { g in
            let w = min(g.size.width - 28, (g.size.height - 20) * Self.base.width / Self.base.height)
            scaled(now, width: w).shadow(color: .black.opacity(0.5), radius: 6).id(now)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
          Rectangle().fill(.black).frame(height: 1)
          Text(Self.notes[now]).font(.system(size: 10.5)).foregroundStyle(Color(white: 0.8)).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).frame(height: 30).background(Color(white: 0.17))
        }
        .background(Color(white: 0.1))
        VStack(alignment: .leading, spacing: 9) {
          HStack(spacing: 0) {
            ForEach(["In", "Action", "Out"], id: \.self) { s in
              Text(s).font(.system(size: 9, weight: .medium)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 18).background(s == "In" ? Color(white: 0.4) : Color(white: 0.25))
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: 4))
          Text("Effect").font(.system(size: 9)).foregroundStyle(Color(white: 0.6))
          Text("Evolve  ⌄").font(.system(size: 10.5)).foregroundStyle(.white).padding(.horizontal, 7).frame(maxWidth: .infinity, alignment: .leading).frame(height: 20).background(RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.3)))
          Text("Duration").font(.system(size: 9)).foregroundStyle(Color(white: 0.6))
          Text("6,000,000 yr").font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.white)
          Text("Delivery").font(.system(size: 9)).foregroundStyle(Color(white: 0.6))
          Text("By mutation").font(.system(size: 10.5)).foregroundStyle(.white)
          Spacer(minLength: 0)
        }
        .padding(9).frame(width: 118).background(Color(white: 0.17))
      }
    }
    .background(Color(white: 0.1))
  }
}

/// Milk, wool and the plow as a subscription offer that can't be cancelled.
struct FarmingPaywall: View {
  let t: Double
  var body: some View {
    let subscribed = t > 0.55
    VStack(spacing: 11) {
      Text("Farming").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.7)) + Text(" PLUS").font(.system(size: 13, weight: .heavy)).foregroundStyle(Color(red: 1, green: 0.85, blue: 0.3))
      Text("Get more from your animals").font(.system(size: 21, weight: .bold)).foregroundStyle(.white)
      VStack(alignment: .leading, spacing: 7) {
        ForEach([("drop.fill", "Milk, cheese and yoghurt, daily"), ("scissors", "Wool: a new coat every spring"), ("arrow.left.and.right", "Oxen pull the plow, so one family farms ten times the land"),
                 ("cart.fill", "Carts. Somebody else carries it")], id: \.0) { s, text in
          HStack(spacing: 8) { Image(systemName: s).font(.system(size: 11)).foregroundStyle(Color(red: 1, green: 0.85, blue: 0.3)).frame(width: 16); Text(text).font(.system(size: 11.5)).foregroundStyle(.white) }
        }
      }
      .padding(.vertical, 4)
      Text(subscribed ? "Subscribed ✓" : "Start free trial").font(.system(size: 13, weight: .bold)).foregroundStyle(subscribed ? .white : .black)
        .frame(maxWidth: .infinity).frame(height: 36).background(RoundedRectangle(cornerRadius: 18).fill(subscribed ? Color.green.opacity(0.7) : Color(red: 1, green: 0.85, blue: 0.3)))
      Text("Then: dawn to dusk, every day, forever. Cancel anytime*").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
      Spacer(minLength: 0)
      Text("*Cancellation is not available. Your population now depends on it. Also included at no extra charge: taxes, landlords, measles.")
        .font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.45)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .opacity(0.4 + 0.6 * smooth(t, 0.7, 0.85))
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(LinearGradient(colors: [Color(red: 0.25, green: 0.4, blue: 0.2), Color(red: 0.1, green: 0.16, blue: 0.1)], startPoint: .top, endPoint: .bottom))
  }
}

/// Hieroglyphs as a message typed from a symbol keyboard.
struct GlyphKeyboard: View {
  let t: Double
  private static let glyphs = Array("𓋹𓍑𓋴𓂀𓆣𓅓𓇋𓈖𓉐𓊪𓃒𓆓𓏏𓄿𓅱𓃭𓆑𓎛𓀀𓁐𓇳𓆛𓅃𓊖")
  private static let message = Array("𓋹𓍑𓋴")
  var body: some View {
    let typed = Int(3 * smooth(t, 0.2, 0.6) + 0.3), sent = t > 0.7
    VStack(spacing: 0) {
      VStack(alignment: .trailing, spacing: 4) {
        Text("Pharaoh").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity)
        Spacer(minLength: 0)
        if sent {
          Text(String(Self.message)).font(.system(size: 30)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.1, green: 0.5, blue: 1)))
          Text("Delivered · “life, prosperity, health”, written after every mention of the king").font(.system(size: 9)).foregroundStyle(.white.opacity(0.5))
        }
        HStack {
          Text(sent ? "" : String(Self.message.prefix(typed))).font(.system(size: 18)).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)).foregroundStyle(typed == 3 && !sent ? Color(red: 0.1, green: 0.5, blue: 1) : .gray)
        }
        .padding(.horizontal, 10).frame(height: 30).overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.25)))
      }
      .padding(12).frame(maxHeight: .infinity)
      VStack(alignment: .leading, spacing: 5) {
        Text("FREQUENTLY USED").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.white.opacity(0.45))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 8), spacing: 2) {
          ForEach(Array(Self.glyphs.enumerated()), id: \.offset) { k, g in
            Text(String(g)).font(.system(size: 21)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 30)
              .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(k < typed && !sent ? 0.3 : 0.08)))
          }
        }
        Text("700 more  ·  no vowels  ·  reads either direction").font(.system(size: 9)).foregroundStyle(.white.opacity(0.45)).frame(maxWidth: .infinity)
      }
      .padding(10).background(Color(white: 0.16))
    }
    .background(Color(white: 0.08))
  }
}

/// Shang oracle bones as a database workbench: the schema down the side, a query in the editor, and
/// the answers (and what then happened) in the grid below.
struct OracleConsole: View {
  let t: Double
  private static let query = "SELECT day, question, crack, what_happened\nFROM   divinations\nWHERE  king = '武丁 Wu Ding'\nORDER  BY heat DESC;"
  private static let rows: [[String]] = [
    ["癸巳", "Will it rain?", "auspicious", "It rained"],
    ["甲申", "The king's toothache: is Father Geng the cause?", "yes", "Offered him a dog"],
    ["癸酉", "Will the next ten days be free of disaster?", "auspicious", "Day 2: the king's chariot overturned"],
    ["辛未", "Should Lady Hao lead 13,000 against the Tufang?", "auspicious", "She won"],
  ]
  private static let widths: [CGFloat] = [44, 250, 76, 0]
  private static let orange = Color(red: 0.85, green: 0.4, blue: 0.15)
  private static let keywords: Set<String> = ["SELECT", "FROM", "WHERE", "ORDER", "BY", "DESC"]

  private func tree(_ s: String, _ symbol: String, indent: CGFloat, on: Bool = false) -> some View {
    Label(s, systemImage: symbol).font(.system(size: 10.5)).foregroundStyle(on ? .white : ink).lineLimit(1)
      .padding(.leading, indent).padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .leading)
      .background(on ? Color(red: 0.2, green: 0.45, blue: 0.85) : .clear)
  }

  private func highlighted(_ code: String) -> Text {
    code.split(separator: " ", omittingEmptySubsequences: false).enumerated().reduce(Text("")) { text, part in
      let word = String(part.element), bare = word.trimmingCharacters(in: .newlines)
      let color: Color = Self.keywords.contains(bare) ? Color(red: 0.1, green: 0.3, blue: 0.8) : word.contains("'") || word.contains("Wu") || word.contains("Ding") ? Color(red: 0.7, green: 0.2, blue: 0.1) : ink
      return text + Text((part.offset == 0 ? "" : " ") + word).foregroundColor(color)
    }
  }

  var body: some View {
    let typed = String(Self.query.prefix(Int(Double(Self.query.count) * smooth(t, 0.05, 0.45))))
    let ran = t > 0.55, shown = ran ? min(Self.rows.count, Int(Double(Self.rows.count) * smooth(t, 0.58, 0.85) + 0.5)) : 0
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        ForEach(["folder", "square.and.arrow.down", "cylinder.split.1x2", "tablecells", "magnifyingglass"], id: \.self) { Image(systemName: $0).font(.system(size: 12)).foregroundStyle(Color(white: 0.35)) }
        Rectangle().fill(Color(white: 0.8)).frame(width: 1, height: 16)
        Label("Heat", systemImage: "flame.fill").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 9).frame(height: 21)
          .background(RoundedRectangle(cornerRadius: 4).fill(Self.orange.opacity(t > 0.48 && t < 0.56 ? 0.6 : 1)))
        Image(systemName: "stop.fill").font(.system(size: 11)).foregroundStyle(Color(white: 0.7))
        Spacer()
        Text("ancestors@anyang · connected").font(.system(size: 9.5)).foregroundStyle(Color(red: 0.1, green: 0.5, blue: 0.2))
      }
      .padding(.horizontal, 10).frame(height: 32).background(Color(white: 0.94))
      Rectangle().fill(Color(white: 0.8)).frame(height: 1)
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          Text("SCHEMAS").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(faint).padding(.leading, 8).padding(.vertical, 5)
          tree("ancestors", "cylinder.fill", indent: 8)
          tree("Tables", "folder.fill", indent: 20)
          tree("divinations", "tablecells", indent: 32, on: true)
          tree("ox_scapulae", "tablecells", indent: 32)
          tree("turtle_plastrons", "tablecells", indent: 32)
          tree("sacrifices", "tablecells", indent: 32)
          tree("Views", "folder.fill", indent: 20)
          tree("harvest_forecast", "eye", indent: 32)
          tree("Stored Rituals", "folder.fill", indent: 20)
          tree("drill_and_scorch()", "function", indent: 32)
          Spacer(minLength: 0)
        }
        .frame(width: 150).background(Color(white: 0.97))
        Rectangle().fill(Color(white: 0.8)).frame(width: 1)
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 0) {
            Text("Query 1").font(.system(size: 10, weight: .medium)).foregroundStyle(ink).padding(.horizontal, 12).frame(height: 22).background(Color.white)
            Text("rain_tomorrow.sql").font(.system(size: 10)).foregroundStyle(faint).padding(.horizontal, 12).frame(height: 22)
            Spacer()
          }
          .background(Color(white: 0.9))
          HStack(alignment: .top, spacing: 8) {
            Text("1\n2\n3\n4").font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(white: 0.65)).multilineTextAlignment(.trailing)
            highlighted(typed).font(.system(size: 11, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(8).frame(height: 78, alignment: .top).background(Color.white)
          Rectangle().fill(Color(white: 0.8)).frame(height: 1)
          Text("Result Grid").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(faint).padding(.horizontal, 8).frame(height: 20)
          HStack(spacing: 0) {
            ForEach(Array(["day", "question", "crack 卜", "what_happened"].enumerated()), id: \.offset) { k, h in
              Text(h).font(.system(size: 10, weight: .semibold)).foregroundStyle(ink).padding(.horizontal, 6)
                .frame(width: Self.widths[k] > 0 ? Self.widths[k] : nil, alignment: .leading).frame(maxWidth: Self.widths[k] > 0 ? nil : .infinity, alignment: .leading)
                .frame(height: 20).background(Color(white: 0.92)).overlay(Rectangle().stroke(Color(white: 0.82), lineWidth: 0.5))
            }
          }
          ForEach(0..<shown, id: \.self) { r in
            HStack(spacing: 0) {
              ForEach(0..<4, id: \.self) { k in
                Text(Self.rows[r][k]).font(.system(size: 10.5)).foregroundStyle(k == 3 && r == 2 ? Color(red: 0.75, green: 0.15, blue: 0.1) : ink).lineLimit(1).padding(.horizontal, 6)
                  .frame(width: Self.widths[k] > 0 ? Self.widths[k] : nil, alignment: .leading).frame(maxWidth: Self.widths[k] > 0 ? nil : .infinity, alignment: .leading)
                  .frame(height: 21).background(r % 2 == 0 ? Color.white : Color(white: 0.965)).overlay(Rectangle().stroke(Color(white: 0.88), lineWidth: 0.5))
              }
            }
          }
          Spacer(minLength: 0)
        }
        .background(Color.white)
      }
      Rectangle().fill(Color(white: 0.8)).frame(height: 1)
      HStack {
        Text(ran ? "\(shown) rows carved · medium: ox scapula · 0.4 s per crack" : "Ready. Drill the bone, apply heat, read the cracks.").font(.system(size: 9.5)).foregroundStyle(faint)
        Spacer()
        Text("王 = king · the oldest Chinese writing, ~1250 BCE").font(.system(size: 9.5)).foregroundStyle(faint).opacity(smooth(t, 0.86, 0.95))
      }
      .padding(.horizontal, 10).frame(height: 20).background(Color(white: 0.94))
    }
    .background(Color.white)
  }
}

/// Tikal as a place on a map that has permanently closed.
struct ClosedPlace: View {
  let t: Double
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ZStack(alignment: .bottomLeading) {
        Group { if let img = ProloguePhotos.image("tikal") { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) } else { Color.gray } }
          .frame(maxWidth: .infinity).frame(height: 170).clipped()
        Text("1 of 3,000 structures").font(.system(size: 9.5)).foregroundStyle(.white).padding(.horizontal, 7).frame(height: 18).background(Capsule().fill(.black.opacity(0.55))).padding(8)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Tikal").font(.system(size: 20, weight: .semibold)).foregroundStyle(ink)
        Text("4.6 ★★★★★ (was)  ·  City-state  ·  Petén, Guatemala").font(.system(size: 10.5)).foregroundStyle(faint)
        Text(t > 0.4 ? "Permanently closed" : "Open · Closes ~900 CE").font(.system(size: 12, weight: .semibold))
          .foregroundStyle(t > 0.4 ? Color(red: 0.8, green: 0.15, blue: 0.1) : Color(red: 0.1, green: 0.5, blue: 0.2))
        Divider()
        review("K'awiil", "600 years ago", "Six great temples, ball courts, reservoirs for the dry season. Would rule again.")
        if t > 0.55 { review("Farmer", "last visit ~850 CE", "Third drought in a row. Reservoirs fouled. The kings keep building. We're leaving.").opacity(smooth(t, 0.55, 0.65)) }
        if t > 0.8 { review("The jungle", "owner since ~900 CE", "Took it back. No complaints for 1,000 years.").opacity(smooth(t, 0.8, 0.9)) }
      }
      .padding(14)
      Spacer(minLength: 0)
    }
    .background(Color.white)
  }
  private func review(_ who: String, _ when: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      (Text(who).font(.system(size: 10.5, weight: .semibold)).foregroundColor(ink) + Text("  " + when).font(.system(size: 9.5)).foregroundColor(faint))
      Text(text).font(.system(size: 10.5)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// The French Revolution as the home page of a streaming service: each regime a series, the featured
/// one changing as the years go by. (The thumbnails, show-*.jpg, were generated for the app.)
struct RevolutionShows: View {
  let t: Double
  static let shows: [(key: String, title: String, meta: String, blurb: String)] = [
    ("show-ancien", "Ancien Régime", "1589–1789 · 8 seasons · Costume drama", "One family, one palace, 28 million extras. Cancelled when the audience stormed the set."),
    ("show-bastille", "1789", "Limited series · Based on true events", "A locked-out assembly swears the Tennis Court Oath, a fortress holding seven prisoners falls, and so does everything else."),
    ("show-wars", "Levée en Masse", "1792–1802 · War epic", "Every king in Europe invades. France answers by drafting everybody."),
    ("show-terror", "The Terror", "1793–94 · 1 season · Thriller", "The Committee of Public Safety makes no one safe. The showrunner is written out in the finale."),
    ("show-directory", "The Directory", "1795–99 · Political drama", "Five directors, no direction. Critics call it corrupt and forgettable."),
    ("show-napoleon", "Napoleon", "1799–1815 · Spin-off", "An artillery officer from Corsica ends the Republic in order to save it. Cancelled, then renewed for 100 days."),
  ]
  static var images: [String] { shows.map(\.key) }
  static var searchText: [String] { shows.flatMap { [$0.title, $0.meta, $0.blurb] } + ["Tricolore", "Trending now in France"] }
  private static let red = Color(red: 0.9, green: 0.1, blue: 0.13)

  private func art(_ key: String) -> some View {
    Group { if let img = ProloguePhotos.image(key) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) } else { Color(white: 0.2) } }
  }

  var body: some View {
    let f = smooth(t, 0.04, 0.96) * Double(Self.shows.count), now = min(Int(f), Self.shows.count - 1), show = Self.shows[now]
    VStack(alignment: .leading, spacing: 0) {
      ZStack(alignment: .topLeading) {
        art(show.key).frame(maxWidth: .infinity).frame(height: 250).clipped()
          .overlay(LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.1), .clear], startPoint: .leading, endPoint: .trailing))
          .overlay(LinearGradient(colors: [.clear, .clear, Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
          .id(show.key)
        HStack(spacing: 14) {
          Text("TRICOLORE").font(.system(size: 16, weight: .black)).foregroundStyle(Self.red)
          ForEach(["Home", "Series", "Monarchies", "Republics", "My List"], id: \.self) { s in
            Text(s).font(.system(size: 10.5, weight: s == "Home" ? .semibold : .regular)).foregroundStyle(.white.opacity(s == "Home" ? 1 : 0.7))
          }
          Spacer()
          Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.white)
          RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.2, green: 0.4, blue: 0.8)).frame(width: 18, height: 18).overlay(Text("L").font(.system(size: 10, weight: .bold)).foregroundStyle(.white))
        }
        .padding(.horizontal, 16).padding(.top, 11)
        VStack(alignment: .leading, spacing: 6) {
          Text("S E R I E S").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white.opacity(0.7))
          Text(show.title).font(.system(size: 30, weight: .heavy, design: .serif)).foregroundStyle(.white)
          HStack(spacing: 6) {
            Text("\(98 - now * 7)% Match").font(.system(size: 10, weight: .bold)).foregroundStyle(Color(red: 0.3, green: 0.85, blue: 0.4))
            Text(show.meta).font(.system(size: 10)).foregroundStyle(.white.opacity(0.8))
            Text("18+").font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.8)).padding(.horizontal, 3).overlay(Rectangle().stroke(.white.opacity(0.5)))
          }
          Text(show.blurb).font(.system(size: 11)).foregroundStyle(.white).lineSpacing(1.5).frame(width: 300, alignment: .leading).fixedSize(horizontal: false, vertical: true)
          HStack(spacing: 8) {
            Label("Play", systemImage: "play.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 14).frame(height: 26).background(RoundedRectangle(cornerRadius: 4).fill(.white))
            Label("More Info", systemImage: "info.circle").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 12).frame(height: 26).background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.25)))
          }
          .padding(.top, 2)
        }
        .padding(.leading, 16).padding(.top, 62)
      }
      .frame(height: 250)
      Text("Trending now in France").font(.system(size: 12, weight: .bold)).foregroundStyle(.white).padding(.leading, 16).padding(.top, 8).padding(.bottom, 6)
      HStack(spacing: 6) {
        ForEach(Array(Self.shows.enumerated()), id: \.offset) { k, s in
          let watched = min(max(f - Double(k), 0), 1)
          VStack(alignment: .leading, spacing: 3) {
            art(s.key).frame(maxWidth: .infinity).frame(height: 66).clipped()
              .overlay(alignment: .topTrailing) {
                if watched >= 1 { Text(k == 5 ? "EXILED" : "CANCELLED").font(.system(size: 7, weight: .heavy)).foregroundStyle(.white).padding(.horizontal, 4).frame(height: 12).background(Self.red).padding(3) }
              }
              .overlay(alignment: .bottom) {
                GeometryReader { g in Rectangle().fill(Self.red).frame(width: g.size.width * watched, height: 2.5).frame(maxHeight: .infinity, alignment: .bottom) }
              }
              .clipShape(RoundedRectangle(cornerRadius: 3))
              .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white, lineWidth: k == now ? 1.5 : 0))
              .opacity(k > now ? 0.55 : 1)
            Text(s.title).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
          }
        }
      }
      .padding(.horizontal, 16)
      Spacer(minLength: 0)
    }
    .background(Color(white: 0.08))
  }
}

/// The stone tools as an industrial-supply catalogue page: a dense list of product families, each with
/// a drawing, a line about it and a table of part numbers. `stage` is how many families exist yet (the
/// newest is marked). The drawings (tool-*.jpg) were generated for the app.
struct ToolCatalog: View {
  let stage: Int
  let t: Double
  /// A family: its picture, name, the line under it, and its rows (part no., size, material, price each).
  static let families: [(key: String, name: String, about: String, rows: [[String]])] = [
    ("tool-hammerstone", "Hammerstones", "For striking. Doubles as the anvil. Lomekwi, Kenya, 3.3 million years ago: older than our genus.",
     [["3300K11", "Fist", "Basalt cobble", "Pick one up"], ["3300K12", "Two-hand", "Basalt cobble", "Pick one up"]]),
    ("tool-flake", "Flakes, Sharp", "One razor edge. Cuts hide and meat. Not resharpenable: strike another.",
     [["3300K21", "4 cm", "Basalt", "1 strike"], ["3300K22", "8 cm", "Phonolite", "1 strike"]]),
    ("tool-chopper", "Choppers, Oldowan", "A cobble with an edge knocked onto it. Opens bones for marrow. 2.6 million years ago.",
     [["2600K31", "9 cm", "Quartzite", "5 strikes"]]),
    ("tool-handaxe", "Handaxes, Acheulean", "Two faces, one point, symmetrical. In stock, unchanged, for 1.5 million years. No revisions planned.",
     [["1760K41", "12 cm", "Flint", "20 min"], ["1760K42", "18 cm", "Flint", "40 min"], ["1760K43", "25 cm", "Lava", "1 hr"]]),
    ("tool-levallois", "Prepared Cores, Levallois", "Shape the core first, then strike off a finished flake. Requires planning ahead. 300,000 years ago.",
     [["0300K51", "Core, 10 cm", "Flint", "30 min"], ["0300K52", "Flake, from above", "Flint", "1 strike"]]),
    ("tool-point", "Arrow Points", "Tiny, for a bow. Grotte Mandrin, France, 54,000 years ago. Bow sold separately.",
     [["0054K61", "2 cm", "Flint", "10 min"]]),
    ("tool-needle", "Needles, Eyed", "Bone, with a drilled eye. For fitted clothing; opens up cold climates. About 40,000 years ago.",
     [["0040K71", "7 cm", "Bird bone", "1 evening"]]),
  ]
  static var images: [String] { families.map(\.key) }
  static var searchText: [String] { families.flatMap { [$0.name, $0.about] + $0.rows.flatMap { $0 } } + ["McMastodon-Carve", "Fastening and Joining", "Metals: not yet"] }
  private static let yellow = Color(red: 1, green: 0.86, blue: 0.2), green = Color(red: 0.16, green: 0.32, blue: 0.24), link = Color(red: 0.1, green: 0.3, blue: 0.6)

  var body: some View {
    let count = min(max(stage, 1), Self.families.count), fresh = smooth(t, 0.15, 0.45)
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Text("McMASTODON-CARVE").font(.system(size: 13, weight: .heavy)).foregroundStyle(Self.green)
        HStack { Text(Self.families[count - 1].name.lowercased()).font(.system(size: 10.5)).foregroundStyle(ink); Spacer(); Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundStyle(faint) }
          .padding(.horizontal, 7).frame(height: 21).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.5), lineWidth: 0.5))
        Text("ORDER").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Self.green)
        Text("ORDER HISTORY").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Self.green)
      }
      .padding(.horizontal, 10).frame(height: 32).background(Self.yellow)
      HStack(alignment: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 5) {
          Text("Choose a Category").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white)
          ForEach(Array(["Hammering", "Cutting", "Chopping", "Butchering", "Core Preparation", "Projectiles", "Sewing"].enumerated()), id: \.offset) { k, s in
            Text(s).font(.system(size: 10)).foregroundStyle(.white.opacity(k < count ? 1 : 0.35)).fontWeight(k == count - 1 ? .bold : .regular)
          }
          Rectangle().fill(.white.opacity(0.3)).frame(height: 1).padding(.vertical, 2)
          ForEach(["Fastening and Joining", "Metals: not yet", "Power Transmission: you"], id: \.self) { Text($0).font(.system(size: 10)).foregroundStyle(.white.opacity(0.35)) }
          Spacer(minLength: 0)
          Text("Over \(count) products.\nDelivery: walk there.").font(.system(size: 9)).foregroundStyle(.white.opacity(0.7))
        }
        .padding(9).frame(width: 128, alignment: .leading).frame(maxHeight: .infinity).background(Self.green)
        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(Self.families.prefix(count).enumerated().reversed()), id: \.offset) { k, f in
            let isNew = k == count - 1
            HStack(alignment: .top, spacing: 9) {
              Group { if let img = ProloguePhotos.image(f.key) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit) } else { Color(white: 0.9) } }
                .frame(width: 46, height: 46)
              VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                  Text(f.name).font(.system(size: 11.5, weight: .bold)).foregroundStyle(ink)
                  if isNew { Text("NEW").font(.system(size: 7.5, weight: .heavy)).foregroundStyle(.white).padding(.horizontal, 4).frame(height: 12).background(Color(red: 0.8, green: 0.2, blue: 0.1)) }
                }
                Text(f.about).font(.system(size: 9.5)).foregroundStyle(Color(white: 0.3)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
              }
              .frame(width: 215, alignment: .leading)
              VStack(spacing: 0) {
                ForEach(Array(f.rows.prefix(isNew ? 3 : 1).enumerated()), id: \.offset) { r, row in
                  HStack(spacing: 0) {
                    Text(row[1]).frame(width: 78, alignment: .leading)
                    Text(row[2]).frame(maxWidth: .infinity, alignment: .leading)
                    Text(row[0]).foregroundStyle(Self.link).frame(width: 52, alignment: .leading)
                    Text(row[3]).frame(width: 62, alignment: .trailing)
                  }
                  .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(ink).padding(.horizontal, 4).frame(height: 15)
                  .background(r % 2 == 0 ? Color(white: 0.94) : .white)
                }
              }
            }
            .padding(.vertical, 5).padding(.horizontal, 10)
            .background(isNew ? Self.yellow.opacity(0.25 * (1 - fresh) + 0.08) : .clear)
            .opacity(isNew ? 0.3 + 0.7 * fresh : 1)
            Rectangle().fill(Color(white: 0.85)).frame(height: 0.5)
          }
          Spacer(minLength: 0)
        }
        .background(Color.white)
      }
    }
    .background(Color.white)
  }
}

/// The Cambrian explosion as a creature-collecting game on a phone: a numbered collection that fills
/// in as the animals appear, and a card for the latest catch. `stage` 0 is the explosion (the first
/// eight are caught as it goes on); stage 1 is the Burgess Shale (all twelve). The creatures
/// (dex-*.jpg) were drawn for the app.
struct CreatureDex: View {
  let stage: Int
  let t: Double
  /// A creature: its picture, name, kind, power (its length in millimetres), and a line about it.
  static let creatures: [(key: String, name: String, kind: String, cp: Int, about: String)] = [
    ("dex-trilobite", "Trilobite", "Arthropod", 70, "Armoured, with eyes of calcite crystal. Will be around for 270 million years."),
    ("dex-sponge", "Vauxia", "Sponge", 80, "Does not move. Does not need to."),
    ("dex-brachiopod", "Lamp Shell", "Brachiopod", 30, "Two shells on a stalk. Filters the water for a living."),
    ("dex-combjelly", "Comb Jelly", "Ctenophore", 40, "Rows of beating combs that shimmer. Possibly the oldest animal line of all."),
    ("dex-priapulid", "Ottoia", "Priapulid", 80, "Lives in a burrow. Ambush predator. Occasional cannibal."),
    ("dex-lobopodian", "Aysheaia", "Lobopodian", 50, "A worm with legs. Cousin of the velvet worms."),
    ("dex-anomalocaris", "Anomalocaris", "Arthropod kin", 380, "Apex predator, the size of a house cat. Everything else here is prey."),
    ("dex-pikaia", "Pikaia", "Chordate", 40, "Has a rod down its back. Evolves into fish, and eventually you."),
    ("dex-wiwaxia", "Wiwaxia", "Mollusc kin", 50, "A slug in scale armour with blades on top."),
    ("dex-hallucigenia", "Hallucigenia", "Lobopodian", 30, "First reconstructed upside down and back to front. Sorry."),
    ("dex-opabinia", "Opabinia", "Arthropod kin", 70, "Five eyes and a claw on a hose. The room laughed when it was first shown, in 1972."),
    ("dex-marrella", "Marrella", "Arthropod", 20, "The lace crab: the most common animal in the Burgess Shale."),
  ]
  static var images: [String] { creatures.map(\.key) + ["cambrian-go"] }
  static var searchText: [String] { creatures.flatMap { [$0.name, $0.kind, $0.about] } + ["Cambrian GO", "Gotcha!"] }
  private static let teal = Color(red: 0.1, green: 0.62, blue: 0.62)

  // Where things are in the picture of the screen (cambrian-go.jpg), as fractions of its size.
  private static let columns: [(Double, Double)] = [(0.022, 0.246), (0.261, 0.488), (0.502, 0.735), (0.750, 0.978)]
  private static let rows: [(Double, Double)] = [(0.164, 0.352), (0.361, 0.539), (0.547, 0.728)]
  private static let card = CGRect(x: 0.022, y: 0.739, width: 0.956, height: 0.155)
  private static let pill = CGRect(x: 0.325, y: 0.110, width: 0.363, height: 0.044)

  /// The screen is a picture generated for the app, showing all twelve caught and Marrella's card.
  /// Until then, drawn over it: the cards not caught yet, the count, and the latest catch's card.
  var body: some View {
    let caught = stage == 0 ? min(8, 1 + Int(7.99 * smooth(t, 0.05, 0.9))) : min(12, 9 + Int(3.99 * smooth(t, 0.05, 0.75)))
    let latest = Self.creatures[caught - 1]
    return GeometryReader { g in
      let w = g.size.width, h = g.size.height
      ZStack(alignment: .topLeading) {
        if let img = ProloguePhotos.image("cambrian-go") { Image(nsImage: img).resizable().interpolation(.high).frame(width: w, height: h) }
        ForEach(caught..<12, id: \.self) { k in
          let c = Self.columns[k % 4], r = Self.rows[k / 4]
          RoundedRectangle(cornerRadius: w * 0.03, style: .continuous).fill(Color(red: 0.8, green: 0.93, blue: 0.94))
            .overlay(Text("?").font(.system(size: w * 0.11, weight: .black, design: .rounded)).foregroundStyle(Self.teal.opacity(0.45)))
            .overlay(alignment: .bottom) { Text(String(format: "#%03d", k + 1)).font(.system(size: w * 0.03, weight: .bold, design: .rounded)).foregroundStyle(Self.teal.opacity(0.6)).padding(.bottom, h * 0.012) }
            .frame(width: w * (c.1 - c.0), height: h * (r.1 - r.0)).offset(x: w * c.0, y: h * r.0)
        }
        if caught < 12 {
          Capsule().fill(Color(red: 0.07, green: 0.5, blue: 0.56)).overlay(Capsule().stroke(Color(red: 0.6, green: 0.9, blue: 0.9), lineWidth: 1.5))
            .overlay(Text("CAUGHT \(caught) / 12").font(.system(size: w * 0.042, weight: .heavy, design: .rounded)).foregroundStyle(.white))
            .frame(width: w * Self.pill.width, height: h * Self.pill.height).offset(x: w * Self.pill.minX, y: h * Self.pill.minY)
          HStack(spacing: w * 0.03) {
            Group { if let img = ProloguePhotos.image(latest.key) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit) } }
              .frame(width: w * 0.2, height: w * 0.2)
            VStack(alignment: .leading, spacing: 1) {
              HStack(alignment: .firstTextBaseline) {
                Text("Gotcha!").font(.system(size: w * 0.038, weight: .heavy, design: .rounded)).foregroundStyle(Self.teal)
                Spacer()
                Text("CP \(latest.cp)").font(.system(size: w * 0.05, weight: .heavy, design: .rounded)).foregroundStyle(Color(red: 0.08, green: 0.2, blue: 0.35))
              }
              Text(latest.name).font(.system(size: w * 0.068, weight: .heavy, design: .rounded)).foregroundStyle(Color(red: 0.08, green: 0.2, blue: 0.35)).lineLimit(1).minimumScaleFactor(0.7)
              HStack(spacing: 4) {
                Text(latest.kind.uppercased()).font(.system(size: w * 0.026, weight: .heavy, design: .rounded)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2)
                  .background(Capsule().fill(Color(red: 0.93, green: 0.55, blue: 0.2)))
                Text("WATER").font(.system(size: w * 0.026, weight: .heavy, design: .rounded)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Color(red: 0.25, green: 0.6, blue: 0.9)))
              }
              Text(latest.about).font(.system(size: w * 0.028, weight: .medium, design: .rounded)).foregroundStyle(ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
          }
          .padding(.horizontal, w * 0.03)
          .frame(width: w * Self.card.width, height: h * Self.card.height)
          .background(RoundedRectangle(cornerRadius: w * 0.035, style: .continuous).fill(.white))
          .offset(x: w * Self.card.minX, y: h * Self.card.minY).id(caught)
        }
      }
    }
  }
}

/// The Black Death as a scareware popup of the early web: a flashing warning, a fake scan of Europe's
/// cities, and worthless remedies to download.
struct PlaguePopup: View {
  let t: Double
  private static let cities = [("Caffa", "1346"), ("Messina", "Oct 1347"), ("Marseille", "Jan 1348"), ("Florence", "Mar 1348"), ("Paris", "Jun 1348"), ("London", "Sep 1348"), ("Bergen", "1349"), ("Moscow", "1352")]
  private static let face = Color(red: 0.83, green: 0.82, blue: 0.78), navy = Color(red: 0, green: 0, blue: 0.5)

  var body: some View {
    let scan = smooth(t, 0.05, 0.75), found = Int(Double(Self.cities.count) * scan + 0.3)
    let flash = Int(t * 40) % 2 == 0
    VStack(spacing: 7) {
      Text("⚠ (1) VIRUS DETECTED: Black Death ⚠").font(.custom("Impact", size: 19)).foregroundStyle(flash ? Color.red : Color(red: 0.7, green: 0, blue: 0))
        .frame(maxWidth: .infinity).padding(.vertical, 3).background(Color.yellow)
      HStack(alignment: .top, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Scanning Europe…  \(Int(scan * 100))%").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.black)
          GeometryReader { g in
            HStack(spacing: 2) { ForEach(0..<Int(scan * 18), id: \.self) { _ in Rectangle().fill(Self.navy).frame(width: (g.size.width - 40) / 18, height: 11) } }
              .padding(2).frame(maxWidth: .infinity, alignment: .leading).background(Color.white).overlay(Rectangle().stroke(.black.opacity(0.6), lineWidth: 1))
          }
          .frame(height: 15)
          ForEach(0..<found, id: \.self) { k in
            HStack {
              Text("C:\\EUROPE\\" + Self.cities[k].0.uppercased()).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.black)
              Spacer()
              Text("INFECTED").font(.system(size: 9.5, weight: .heavy, design: .monospaced)).foregroundStyle(.red)
            }
          }
        }
        .frame(width: 230, alignment: .leading)
        VStack(alignment: .leading, spacing: 4) {
          Text("Threats found: \((Int(25_000_000 * scan)).formatted())").font(.system(size: 11, weight: .heavy)).foregroundStyle(.red)
          Text("Source: fleas.exe, bundled with rats.dll, arrived by ship from Caffa. (Technically a bacterium. This popup lies.)")
            .font(.custom("Comic Sans MS", size: 10)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
          Text(flash ? "▶ CLEAN NOW ◀" : "▷ CLEAN NOW ◁").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 24)
            .background(Color(red: 0, green: 0.6, blue: 0.1)).overlay(Rectangle().stroke(.white, lineWidth: 1.5))
          Text("Download FREE remedies: posies · bloodletting · a beak mask · flee the city · blame someone").font(.system(size: 9)).underline().foregroundStyle(Color(red: 0, green: 0, blue: 0.8))
            .fixedSize(horizontal: false, vertical: true)
          Text("Effectiveness: 0%.  Actual cure: antibiotics, shipping in 600 years.").font(.system(size: 8.5)).foregroundStyle(Color(white: 0.3)).fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Self.face)
  }
}

/// The Principia as a lecture on an open-courseware site: Newton at the chalkboard in the video (a
/// frame generated for the app, newton-lecture.jpg), captions of the three laws, the course's lectures
/// down the side.
struct NewtonLecture: View {
  let t: Double
  static let images = ["newton-lecture"]
  private static let laws = [
    "Law I. Every body perseveres in its state of rest, or of uniform motion in a right line, unless it is compelled to change that state by forces impressed thereon.",
    "Law II. The alteration of motion is ever proportional to the motive force impressed, and is made in the direction of the right line in which that force is impressed.",
    "Law III. To every action there is always opposed an equal reaction.",
    "And the same force that drops an apple holds the Moon. Problem set 1 is the Solar System.",
  ]
  private static let lectures = [("1", "Definitions: mass, motion, force", "41:10"), ("2", "Axioms, or Laws of Motion", "50:13"), ("3", "Orbits, and why they are ellipses", "1:12:40"),
                                 ("4", "Bodies in resisting fluids", "58:02"), ("5", "The System of the World", "1:31:55"), ("6", "The tides. Comets. The shape of the Earth", "1:04:20")]
  static var searchText: [String] { laws + lectures.map(\.1) + ["Trinity OCW", "Natural Philosophy", "Prof. Isaac Newton", "Principia (1687)"] }
  private static let crimson = Color(red: 0.64, green: 0.12, blue: 0.2)

  var body: some View {
    let f = smooth(t, 0.04, 0.96), law = min(3, Int(f * 4))
    let seconds = Int(f * 3013), time = String(format: "%d:%02d", seconds / 60, seconds % 60)
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Text("Trinity").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white).padding(.horizontal, 5).frame(height: 20).background(Self.crimson)
        Text("OCW").font(.system(size: 13, weight: .heavy)).foregroundStyle(ink)
        Spacer()
        Text("Courses  ·  About  ·  Give").font(.system(size: 10)).foregroundStyle(faint)
      }
      .padding(.horizontal, 12).frame(height: 32).background(Color.white)
      Rectangle().fill(Color(white: 0.85)).frame(height: 1)
      HStack(alignment: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          ZStack(alignment: .bottom) {
            Group { if let img = ProloguePhotos.image("newton-lecture") { Image(nsImage: img).resizable().aspectRatio(4.0 / 3, contentMode: .fit) } else { Color.black.aspectRatio(4.0 / 3, contentMode: .fit) } }
            Text(Self.laws[law]).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center).lineSpacing(1)
              .padding(.horizontal, 6).padding(.vertical, 3).background(Color.black.opacity(0.75)).padding(.horizontal, 22).padding(.bottom, 30).id(law)
            VStack(spacing: 3) {
              GeometryReader { g in
                ZStack(alignment: .leading) {
                  Capsule().fill(.white.opacity(0.35)).frame(height: 3)
                  Capsule().fill(Self.crimson).frame(width: g.size.width * f, height: 3)
                  Circle().fill(Self.crimson).frame(width: 9, height: 9).offset(x: g.size.width * f - 4.5)
                }
                .frame(maxHeight: .infinity)
              }
              .frame(height: 9)
              HStack(spacing: 9) {
                Image(systemName: "pause.fill"); Image(systemName: "speaker.wave.2.fill")
                Text("\(time) / 50:13").font(.system(size: 9.5)).monospacedDigit()
                Spacer()
                Text("CC").font(.system(size: 8.5, weight: .heavy)).padding(.horizontal, 3).overlay(Rectangle().stroke(.white, lineWidth: 1))
                Text("2×").font(.system(size: 9.5, weight: .heavy)).foregroundStyle(Color(red: 1, green: 0.8, blue: 0.3)); Image(systemName: "arrow.up.left.and.arrow.down.right")
              }
              .font(.system(size: 10)).foregroundStyle(.white)
            }
            .padding(.horizontal, 9).padding(.bottom, 5).background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
          }
          .background(Color.black)
          VStack(alignment: .leading, spacing: 2) {
            Text("Lecture 2: Axioms, or Laws of Motion").font(.system(size: 13, weight: .bold)).foregroundStyle(ink)
            Text("Natural Philosophy I  ·  Prof. Isaac Newton  ·  Michaelmas term, 1687  ·  Language: Latin").font(.system(size: 9.5)).foregroundStyle(faint)
          }
          .padding(.horizontal, 10).padding(.vertical, 7)
        }
        .frame(width: 400)
        Rectangle().fill(Color(white: 0.85)).frame(width: 1)
        VStack(alignment: .leading, spacing: 0) {
          Text("LECTURE VIDEOS").font(.system(size: 9, weight: .heavy)).foregroundStyle(Self.crimson).padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 5)
          ForEach(Array(Self.lectures.enumerated()), id: \.offset) { k, l in
            HStack(alignment: .top, spacing: 6) {
              Image(systemName: k == 1 ? "play.circle.fill" : k == 0 ? "checkmark.circle" : "circle").font(.system(size: 11)).foregroundStyle(k == 1 ? Self.crimson : faint)
              VStack(alignment: .leading, spacing: 1) {
                Text("\(l.0). \(l.1)").font(.system(size: 10.5, weight: k == 1 ? .semibold : .regular)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
                Text(l.2).font(.system(size: 9)).monospacedDigit().foregroundStyle(faint)
              }
            }
            .padding(.horizontal, 10).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading).background(k == 1 ? Self.crimson.opacity(0.08) : .clear)
          }
          Spacer(minLength: 0)
          Text("Prerequisite: the calculus (invented for this course).\nAttendance: often nobody. He lectured to the walls.")
            .font(.system(size: 9)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true).padding(10)
        }
        .background(Color(white: 0.975))
      }
    }
    .background(Color.white)
  }
}

/// The Louisiana Purchase as a payment in a pay-your-friends app's feed, with the comments under it.
struct LandPayment: View {
  let t: Double
  static let searchText = ["Vendôme", "Thomas Jefferson paid Napoleon Bonaparte", "Louisiana (all of it)", "$15,000,000", "we were only sent to buy New Orleans",
                           "828,000 square miles", "about 3 cents an acre", "Barings Bank"]
  private static let blue = Color(red: 0.0, green: 0.55, blue: 0.9)

  private func avatar(_ s: String, _ c: Color) -> some View {
    Circle().fill(c).frame(width: 30, height: 30).overlay(Text(s).font(.system(size: 11, weight: .bold)).foregroundStyle(.white))
  }

  private func item(_ initials: String, _ color: Color, _ who: Text, _ note: String, _ amount: String?, _ when: String) -> some View {
    HStack(alignment: .top, spacing: 9) {
      avatar(initials, color)
      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .top) {
          who.font(.system(size: 11.5)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 4)
          if let amount { Text(amount).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Color(red: 0.8, green: 0.2, blue: 0.2)) }
        }
        Text(when + "  ·  🌐").font(.system(size: 9)).foregroundStyle(faint)
        Text(note).font(.system(size: 12)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.horizontal, 12).padding(.vertical, 8)
  }

  private func comment(_ who: String, _ text: String) -> some View {
    (Text(who + "  ").font(.system(size: 10.5, weight: .semibold)) + Text(text).font(.system(size: 10.5))).foregroundStyle(ink)
      .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
  }

  var body: some View {
    // The feed fills from the bottom up: Napoleon gets Louisiana back (1800), finds a bank, sells.
    let sent = t > 0.36
    VStack(spacing: 0) {
      HStack {
        Image(systemName: "line.3.horizontal").foregroundStyle(.white)
        Spacer()
        Text("vendôme").font(.system(size: 17, weight: .heavy, design: .rounded)).italic().foregroundStyle(.white)
        Spacer()
        Image(systemName: "square.and.pencil").foregroundStyle(.white)
      }
      .font(.system(size: 13)).padding(.horizontal, 12).frame(height: 38).background(Self.blue)
      HStack(spacing: 0) {
        ForEach(["globe", "person.2.fill", "person.fill"], id: \.self) { s in
          Image(systemName: s).font(.system(size: 11)).foregroundStyle(s == "globe" ? Self.blue : faint).frame(maxWidth: .infinity).frame(height: 26)
            .overlay(alignment: .bottom) { Rectangle().fill(s == "globe" ? Self.blue : .clear).frame(height: 2) }
        }
      }
      Divider()
      if sent {
        VStack(alignment: .leading, spacing: 0) {
          item("TJ", Color(red: 0.45, green: 0.3, blue: 0.6), Text("Thomas Jefferson").bold() + Text(" paid ") + Text("Napoleon Bonaparte").bold(),
               "🐊🌽🦬  Louisiana (all of it)", "− $15,000,000", "30 April 1803")
          VStack(alignment: .leading, spacing: 5) {
            Text("❤️ \(Int(5_000_000 * smooth(t, 0.4, 0.95)).formatted())   💬 \(t > 0.86 ? 4 : t > 0.74 ? 3 : t > 0.62 ? 2 : t > 0.5 ? 1 : 0)").font(.system(size: 10)).foregroundStyle(faint)
            if t > 0.5 { comment("James Monroe", "we were only sent to buy New Orleans 😬").opacity(smooth(t, 0.5, 0.56)) }
            if t > 0.62 { comment("Napoleon", "merci. need it for a war with Britain. Haiti went badly").opacity(smooth(t, 0.62, 0.68)) }
            if t > 0.74 { comment("Spain", "that was not his to sell??").opacity(smooth(t, 0.74, 0.8)) }
            if t > 0.86 { comment("Everyone already living there", "nobody asked us").opacity(smooth(t, 0.86, 0.92)) }
          }
          .padding(.leading, 51).padding(.trailing, 12).padding(.bottom, 9)
        }
        .background(Self.blue.opacity(0.06)).opacity(smooth(t, 0.36, 0.44)).transition(.move(edge: .top))
        Divider()
      }
      if t > 0.2 {
      item("BB", Color(red: 0.2, green: 0.5, blue: 0.4), Text("Barings Bank").bold() + Text(" paid ") + Text("Napoleon Bonaparte").bold(),
           "financing 🤝 (yes, a London bank, mid-war)", nil, "1803").opacity(smooth(t, 0.2, 0.28))
      Divider()
      }
      if t > 0.04 {
      item("NB", Color(red: 0.75, green: 0.25, blue: 0.2), Text("Napoleon Bonaparte").bold() + Text(" charged ") + Text("Spain").bold(), "Louisiana back pls 🙏", nil, "1800").opacity(smooth(t, 0.04, 0.12))
      Divider()
      }
      Spacer(minLength: 0)
      Text("828,000 square miles · about 3 cents an acre · the United States doubles overnight").font(.system(size: 9)).foregroundStyle(faint).padding(8)
        .opacity(smooth(t, 0.88, 0.96))
    }
    .background(Color.white)
  }
}

/// One of the extra popups that open over the Black Death's warning, in quick succession, each a
/// window of its own (see `CosmicPrologue.addArtifact`).
struct PlagueMini: View {
  let index: Int
  /// Each popup: its title bar, its icon, its headline, its line, its button.
  static let all: [(title: String, icon: String, head: String, line: String, button: String)] = [
    ("INFECTED: Messina", "⚠️", "Messina has (1) plague!", "12 galleys from Caffa. Click OK to panic.", "OK"),
    ("You are a WINNER!!", "🎉", "Congratulations!", "You are the 1,000,000th victim. Claim your prize.", "CLAIM"),
    ("INFECTED: Florence", "⚠️", "Florence has (1) plague!", "Boccaccio is already writing about it.", "OK"),
    ("Hot singles?", "🔥", "Flagellants in YOUR area", "They are walking to your town right now.", "MEET"),
    ("Humours Alert", "🩸", "Your humours are unbalanced!", "Download more leeches (free trial).", "BLEED"),
    ("INFECTED: Paris", "⚠️", "Paris has (1) plague!", "The university blames a conjunction of Saturn.", "OK"),
    ("Doctors HATE him", "🌼", "One weird trick: posies", "Local man fills beak mask with herbs.", "SEE HOW"),
    ("INFECTED: London", "⚠️", "London has (1) plague!", "Back again in 1361, 1369, 1665…", "OK"),
    ("Speed up your PC", "🐀", "rats.dll is running slowly", "34 fleas found. Remove now?", "REMOVE"),
    ("INFECTED: Bergen", "⚠️", "Bergen has (1) plague!", "Arrived on a ship with nobody alive aboard.", "OK"),
    ("Final notice", "☠", "Your feudal contract has expired", "Too few peasants left. Wages are rising.", "RENEW"),
    ("INFECTED: Moscow", "⚠️", "Moscow has (1) plague!", "Detected 1352.", "OK"),
  ]
  private static let face = Color(red: 0.83, green: 0.82, blue: 0.78)

  var body: some View {
    let p = Self.all[index % Self.all.count]
    HStack(spacing: 8) {
      Text(p.icon).font(.system(size: 24))
      VStack(alignment: .leading, spacing: 2) {
        Text(p.head).font(.system(size: 11.5, weight: .bold)).foregroundStyle(p.icon == "⚠️" ? Color.black : Color(red: 0.75, green: 0, blue: 0))
        Text(p.line).font(.system(size: 9.5)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      Text(p.button).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 7).frame(height: 19).background(Self.face)
        .overlay(Rectangle().stroke(.black.opacity(0.6), lineWidth: 1))
    }
    .padding(9).frame(maxWidth: .infinity, maxHeight: .infinity).background(Self.face)
  }
}

/// A mass extinction, in the creature-collecting game: the animals being lost are selected and
/// transferred to Professor Extinction, who gives nothing back. `stage` 0 is the end of the Ordovician,
/// 1 the end of the Permian. (The pictures were drawn for the app.)
struct DexTransfer: View {
  let stage: Int
  let t: Double
  /// For each extinction: its headline, the professor's line, why it happened, and who goes (picture, name, how many).
  static let events: [(share: String, line: String, cause: String, going: [(String, String, String)])] = [
    ("85% of marine species", "An ice age, then a sudden thaw. Send them over, I'll take very good care of them.", "End of the Ordovician · 445 million years ago",
     [("dex-brachiopod", "Lamp Shells", "most"), ("dex-trilobite", "Trilobites", "many"), ("dex-graptolite", "Graptolites", "nearly all"), ("dex-conodont", "Conodonts", "many")]),
    ("90% of marine species, 70% of land vertebrates", "Siberia has been erupting for a million years. This is my largest transfer yet!", "End of the Permian · 252 million years ago",
     [("dex-trilobite", "Trilobites", "all, for good"), ("dex-coral", "Horn Corals", "all"), ("dex-blastoid", "Blastoids", "all"), ("dex-synapsid", "Synapsids", "most"),
      ("dex-griffinfly", "Giant Insects", "all")]),
  ]
  /// Who takes the places each extinction frees up.
  static let vacancies: [[String]] = [
    ["Fish with jaws: the seas are yours", "Reefs: rebuilding, new management", "Plants: try the land"],
    ["Archosaurs: dinosaurs start here", "A few small synapsids: become mammals", "Recovery time: about 10 million years"],
  ]
  static var images: [String] { ["dex-professor", "cambrian-go"] + events.flatMap { $0.going.map(\.0) } }
  static var searchText: [String] { events.flatMap { [$0.share, $0.line, $0.cause] + $0.going.flatMap { [$0.1, $0.2] } } + ["Professor Extinction", "Transfer", "0 Candy", "Now hiring"] + vacancies.flatMap { $0 } }
  private static let teal = Color(red: 0.1, green: 0.62, blue: 0.62), navy = Color(red: 0.08, green: 0.2, blue: 0.35)

  var body: some View {
    let e = Self.events[min(stage, 1)], pressed = t > 0.5, gone = smooth(t, 0.55, 0.85)
    VStack(spacing: 9) {
      // The game's own title, from the top of its screen.
      GeometryReader { g in
        if let img = ProloguePhotos.image("cambrian-go") {
          Image(nsImage: img).resizable().frame(width: g.size.width, height: g.size.width * 1.5).frame(width: g.size.width, height: g.size.height, alignment: .top).clipped()
        }
      }
      .frame(height: 56)
      HStack(alignment: .top, spacing: 8) {
        Group { if let img = ProloguePhotos.image("dex-professor") { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) } }
          .frame(width: 60, height: 60).clipShape(Circle()).overlay(Circle().stroke(.white, lineWidth: 2.5))
        VStack(alignment: .leading, spacing: 2) {
          Text("PROFESSOR EXTINCTION").font(.system(size: 8.5, weight: .heavy, design: .rounded)).foregroundStyle(Self.teal)
          Text(pressed && gone >= 1 ? "Wonderful. You won't be seeing these again. Lots of vacancies now!" : e.line).font(.system(size: 10.5, weight: .medium, design: .rounded)).foregroundStyle(Self.navy)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 11).fill(.white))
      }
      .padding(.horizontal, 12)
      VStack(spacing: 2) {
        Text("Transfer \(e.share)?").font(.system(size: 13.5, weight: .heavy, design: .rounded)).foregroundStyle(.white).multilineTextAlignment(.center)
        Text(e.cause).font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.8))
      }
      .padding(.horizontal, 12)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: e.going.count > 4 ? 5 : 4), spacing: 6) {
        ForEach(Array(e.going.enumerated()), id: \.offset) { k, c in
          let out = min(max(gone * Double(e.going.count) - Double(k), 0), 1)
          VStack(spacing: 1) {
            Group { if let img = ProloguePhotos.image(c.0) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit) } }.frame(height: 46)
            Text(c.1).font(.system(size: 8.5, weight: .bold, design: .rounded)).foregroundStyle(Self.navy).lineLimit(1).minimumScaleFactor(0.7)
            Text(c.2).font(.system(size: 7.5, weight: .medium, design: .rounded)).foregroundStyle(Color(red: 0.8, green: 0.25, blue: 0.2))
          }
          .padding(.vertical, 5).padding(.horizontal, 2).frame(maxWidth: .infinity).background(RoundedRectangle(cornerRadius: 9).fill(.white))
          .overlay(alignment: .topTrailing) { Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Self.teal).background(Circle().fill(.white)).padding(3) }
          .scaleEffect(1 - 0.5 * out).opacity(1 - out).offset(y: -30 * out)
          .background {
            VStack(spacing: 2) {
              Image(systemName: "plus").font(.system(size: 13, weight: .heavy))
              Text("VACANT").font(.system(size: 7.5, weight: .heavy, design: .rounded))
            }
            .foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            .opacity(out)
          }
        }
      }
      .padding(.horizontal, 12)
      // Who moves into the room that's been made.
      let after = Self.vacancies[min(stage, 1)], shown = smooth(t, 0.82, 0.9)
      VStack(alignment: .leading, spacing: 4) {
        Text("NOW HIRING").font(.system(size: 8.5, weight: .heavy, design: .rounded)).foregroundStyle(Self.teal)
        ForEach(after, id: \.self) { line in
          HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "sparkles").font(.system(size: 8)).foregroundStyle(Color.orange)
            Text(line).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(Self.navy).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .padding(9).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 11).fill(.white))
      .padding(.horizontal, 12).opacity(shown).offset(y: 8 * (1 - shown))
      Spacer(minLength: 0)
      Text("You will receive:  🍬 0 Candy.   This cannot be undone.").font(.system(size: 9.5, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.9))
      Text(gone >= 1 ? "TRANSFERRED" : "TRANSFER").font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(.white).frame(width: 180, height: 34)
        .background(Capsule().fill(gone >= 1 ? Color(white: 0.5) : Color(red: 0.9, green: 0.25, blue: 0.25)).overlay(Capsule().stroke(.white, lineWidth: 2)))
        .scaleEffect(t > 0.47 && t < 0.53 ? 0.94 : 1).padding(.bottom, 12)
    }
    .background(LinearGradient(colors: [Color(red: 0.16, green: 0.66, blue: 0.75), Color(red: 0.05, green: 0.42, blue: 0.55)], startPoint: .top, endPoint: .bottom))
  }
}
