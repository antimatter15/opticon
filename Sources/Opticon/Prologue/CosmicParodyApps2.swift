import SwiftUI

// More windows in the history under made-up names: a one-star review, a question-and-answer site, a
// project plan, an old paint program, an app store's "What's New". `t` is how far through the event
// it is (0…1).

private func typed(_ s: String, _ f: Double) -> String { String(s.prefix(Int((Double(s.count) * min(max(f, 0), 1)).rounded()))) }

/// The complaint tablet to Ea-nasir (Ur, about 1750 BCE) as a one-star review on a business listing.
struct CopperReview: View {
  let t: Double
  private static let red = Color(red: 0.83, green: 0.14, blue: 0.14)
  private static let complaint = "What do you take me for, that you treat somebody like me with such contempt? You said you would give my messenger fine quality copper ingots. You put ingots which were not good before him and said: “If you want to take them, take them; if you do not want to take them, go away!” I have sent messengers through enemy territory to collect my money, and you sent them back empty-handed. Several times. I shall select the ingots individually in my own yard, and I shall exercise against you my right of rejection."

  private func stars(_ n: Int, size: CGFloat) -> some View {
    HStack(spacing: 2) {
      ForEach(0..<5, id: \.self) { k in
        Image(systemName: "star.fill").font(.system(size: size * 0.62, weight: .bold)).foregroundStyle(.white)
          .frame(width: size, height: size).background(RoundedRectangle(cornerRadius: 3).fill(k < n ? Self.red : Color(white: 0.8)))
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Text("yalp").font(.system(size: 17, weight: .black, design: .rounded)).foregroundStyle(.white)
        HStack { Text("copper ingots").foregroundStyle(.black); Spacer(); Text("Ur, Mesopotamia").foregroundStyle(Color(white: 0.45)) }
          .font(.system(size: 10.5)).padding(.horizontal, 8).frame(height: 22).background(RoundedRectangle(cornerRadius: 3).fill(.white))
      }
      .padding(.horizontal, 14).frame(height: 38).background(Self.red)
      VStack(alignment: .leading, spacing: 5) {
        Text("Ea-nasir Fine Copper").font(.system(size: 20, weight: .heavy)).foregroundStyle(.black)
        HStack(spacing: 6) {
          stars(1, size: 15)
          Text("1.0 · \(t > 0.75 ? 3 : 2) tablets").font(.system(size: 10.5)).foregroundStyle(Color(white: 0.35))
        }
        Text("Metals importer · Dilmun trade · Ur · Unclaimed").font(.system(size: 10.5)).foregroundStyle(Color(white: 0.4))
      }
      .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
      Rectangle().fill(Color(white: 0.88)).frame(height: 1)
      VStack(alignment: .leading, spacing: 10) {
        review("Nanni", "Ur · 1 review · c. 1750 BCE", typed(Self.complaint, smooth(t, 0.05, 0.7)), "cuneiform on clay · 11.6 × 5 cm")
        if t > 0.75 {
          review("Arbituram", "Ur · 2 reviews", "Why have you not given me the copper? If you do not give it, I will recall your pledges.", nil)
            .opacity(smooth(t, 0.75, 0.82))
        }
        if t > 0.88 {
          HStack(alignment: .top, spacing: 6) {
            Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 9)).foregroundStyle(Color(white: 0.5))
            Text("The owner has not responded. He did keep every one of these tablets in his house, where they were found 3,700 years later.")
              .font(.system(size: 10)).foregroundStyle(Color(white: 0.35)).fixedSize(horizontal: false, vertical: true)
          }
          .padding(8).background(RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.95))).opacity(smooth(t, 0.88, 0.95))
        }
        Spacer(minLength: 0)
      }
      .padding(16)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.white)
  }

  private func review(_ name: String, _ about: String, _ text: String, _ medium: String?) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Circle().fill(Color(red: 0.72, green: 0.5, blue: 0.3)).frame(width: 30, height: 30)
        .overlay(Text(String(name.prefix(1))).font(.system(size: 13, weight: .bold)).foregroundStyle(.white))
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(name).font(.system(size: 11.5, weight: .bold)).foregroundStyle(Color(red: 0.05, green: 0.35, blue: 0.6))
          Text(about).font(.system(size: 9.5)).foregroundStyle(Color(white: 0.45))
        }
        HStack(spacing: 6) {
          stars(1, size: 11)
          if let medium { Text(medium).font(.system(size: 9)).foregroundStyle(Color(white: 0.5)) }
        }
        Text(text).font(.system(size: 11)).foregroundStyle(.black).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// Fire, as a question on a programmers' question-and-answer site: asked, answered, and closed as a duplicate.
struct FireQuestion: View {
  let t: Double
  private static let orange = Color(red: 0.96, green: 0.5, blue: 0.14)
  private static let link = Color(red: 0.04, green: 0.45, blue: 0.8)

  private func votes(_ n: String, accepted: Bool = false) -> some View {
    VStack(spacing: 2) {
      Image(systemName: "arrowtriangle.up.fill").font(.system(size: 13)).foregroundStyle(Color(white: 0.7))
      Text(n).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(white: 0.3))
      Image(systemName: "arrowtriangle.down.fill").font(.system(size: 13)).foregroundStyle(Color(white: 0.7))
      if accepted { Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(Color(red: 0.2, green: 0.6, blue: 0.3)).padding(.top, 3) }
    }
    .frame(width: 44)
  }

  private func tag(_ s: String) -> some View {
    Text(s).font(.system(size: 9.5)).foregroundStyle(Color(red: 0.2, green: 0.4, blue: 0.6)).padding(.horizontal, 5).frame(height: 17)
      .background(RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.88, green: 0.93, blue: 0.97)))
  }

  private func comment(_ text: String, _ who: String) -> some View {
    (Text(text + " – ").foregroundStyle(Color(white: 0.25)) + Text(who).foregroundStyle(Self.link))
      .font(.system(size: 9.5)).fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, 3).overlay(alignment: .top) { Rectangle().fill(Color(white: 0.9)).frame(height: 1) }
  }

  var body: some View {
    let closed = t > 0.7
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 5) {
        Image(systemName: "flame.fill").font(.system(size: 13)).foregroundStyle(Self.orange)
        (Text("log").font(.system(size: 13)) + Text("stack").font(.system(size: 13)) + Text("overflow").font(.system(size: 13, weight: .bold))).foregroundStyle(.black)
        Spacer()
        Text("Ask Question").font(.system(size: 10, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 8).frame(height: 22)
          .background(RoundedRectangle(cornerRadius: 3).fill(Self.link))
      }
      .padding(.horizontal, 14).frame(height: 36)
      .background(Color(white: 0.97)).overlay(alignment: .top) { Rectangle().fill(Self.orange).frame(height: 3) }
      VStack(alignment: .leading, spacing: 8) {
        Text("How do I make fire?" + (closed ? " [duplicate]" : "")).font(.system(size: 17)).foregroundStyle(.black)
        Text("Asked 400,000 years ago · Viewed by everyone, eventually").font(.system(size: 9.5)).foregroundStyle(Color(white: 0.45))
        Rectangle().fill(Color(white: 0.88)).frame(height: 1)
        if closed {
          VStack(alignment: .leading, spacing: 3) {
            Text("This question already has answers here:").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.black)
            Text("How do I keep a fire going once lightning starts one?  (asked 1,000,000 years ago, Wonderwerk Cave)").font(.system(size: 10.5)).foregroundStyle(Self.link)
            Text("Closed 400,000 years ago.").font(.system(size: 9.5)).foregroundStyle(Color(white: 0.4))
          }
          .padding(9).frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 4).fill(Color(red: 1, green: 0.97, blue: 0.86)))
          .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(red: 0.9, green: 0.8, blue: 0.45)))
          .opacity(smooth(t, 0.7, 0.78))
        }
        HStack(alignment: .top, spacing: 6) {
          votes(t < 0.2 ? "0" : t < 0.45 ? "12" : "8,041")
          VStack(alignment: .leading, spacing: 6) {
            Text("I have two sticks, dry grass and a piece of flint. Waiting for lightning works but is not reproducible. Rubbing the sticks gets them warm and then my arms give out.\nWhat I've tried: shouting at it. Expected: fire. Actual: no fire.")
              .font(.system(size: 11)).foregroundStyle(.black).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) { tag("fire"); tag("sticks"); tag("cooking"); tag("pleistocene"); Spacer()
              Text("heidelbergensis_400ka").font(.system(size: 9.5)).foregroundStyle(Self.link) }
            if t > 0.2 { comment("Why do you want fire? What are you actually trying to do? Raw food is fine.", "neanderthal_dad").opacity(smooth(t, 0.2, 0.27)) }
            if t > 0.32 { comment("Works on my savanna.", "erectus").opacity(smooth(t, 0.32, 0.39)) }
          }
        }
        if t > 0.45 {
          VStack(alignment: .leading, spacing: 6) {
            Text("1 Answer").font(.system(size: 12.5)).foregroundStyle(.black)
            HStack(alignment: .top, spacing: 6) {
              votes("400k", accepted: true)
              VStack(alignment: .leading, spacing: 5) {
                Text("Spin one stick against the other, faster, into the dry grass, and blow. Then cook everything. Cooked food gives more energy for less chewing, and the brain is an expensive organ. You will also want it for light, warmth, and keeping the lions back.")
                  .font(.system(size: 11)).foregroundStyle(.black).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
                if t > 0.58 { comment("This changed my life. And my jaw.", "sapiens").opacity(smooth(t, 0.58, 0.65)) }
              }
            }
          }
          .opacity(smooth(t, 0.45, 0.53))
        }
        Spacer(minLength: 0)
      }
      .padding(14)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.white)
  }
}

/// Göbekli Tepe as a project plan: the temple's bars finish long before the village's begin.
struct TempleGantt: View {
  let t: Double
  /// A task: name, who's on it, start and end (years BCE), its color, and whether it's the temple's work.
  private static let tasks: [(String, String, Double, Double, Color)] = [
    ("Quarry 5 m limestone pillars", "foragers", 9600, 9300, .orange),
    ("Carve foxes, boars, vultures", "foragers", 9550, 9000, .orange),
    ("Raise the great enclosures", "foragers", 9500, 8800, .orange),
    ("Feasts for the workforce", "foragers", 9500, 8200, .orange),
    ("Domesticate wheat", "unassigned", 8800, 8300, .green),
    ("Herd sheep and goats", "unassigned", 8500, 8000, .green),
    ("Build a village", "blocked", 8300, 7500, .blue),
    ("Invent pottery", "not started", 7000, 6500, .blue),
    ("Invent writing", "not started", 3400, 3200, .blue),
  ]
  private static let from = 9800.0, to = 3000.0

  var body: some View {
    let now = Self.from - smooth(t, 0.05, 0.95) * (Self.from - Self.to)
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "chart.bar.doc.horizontal").font(.system(size: 12)).foregroundStyle(Color(red: 0.2, green: 0.5, blue: 0.3))
        Text("Göbekli Tepe: Project Plan").font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
        Spacer()
        Text("Budget: none · Staff: ~500 hunter-gatherers · Farmers: 0").font(.system(size: 9.5)).foregroundStyle(Color(white: 0.4))
      }
      .padding(.horizontal, 12).frame(height: 30).background(Color(white: 0.95))
      Rectangle().fill(Color(white: 0.82)).frame(height: 1)
      GeometryReader { g in
        let left: CGFloat = 250, rowH: CGFloat = 27, top: CGFloat = 22
        let x = { (year: Double) in left + (g.size.width - left - 10) * (Self.from - year) / (Self.from - Self.to) }
        ZStack(alignment: .topLeading) {
          ForEach(Array(stride(from: 9000.0, through: 3000, by: -1000)), id: \.self) { y in
            Rectangle().fill(Color(white: 0.9)).frame(width: 1, height: g.size.height).offset(x: x(y))
            Text("\(Int(y)) BCE").font(.system(size: 8.5)).foregroundStyle(Color(white: 0.45)).offset(x: x(y) + 3, y: 5)
          }
          ForEach(Array(Self.tasks.enumerated()), id: \.offset) { k, task in
            let y = top + CGFloat(k) * rowH
            let done = min(max((task.2 - now) / (task.2 - task.3), 0), 1)
            let width = max(x(task.3) - x(task.2), 5)
            Rectangle().fill(k % 2 == 0 ? Color(white: 0.975) : .white).frame(width: g.size.width, height: rowH).offset(y: y)
            Text(task.0).font(.system(size: 10.5)).foregroundStyle(.black).frame(width: 168, alignment: .leading).offset(x: 10, y: y + 7)
            Text(done >= 1 ? "done" : done > 0 ? task.1 == "foragers" ? "foragers" : "in progress" : task.1)
              .font(.system(size: 9)).foregroundStyle(task.1 == "blocked" && done == 0 ? Color.red : Color(white: 0.45))
              .frame(width: 66, alignment: .leading).offset(x: 180, y: y + 8)
            RoundedRectangle(cornerRadius: 3).fill(task.4.opacity(0.22)).frame(width: width, height: 13).offset(x: x(task.2), y: y + 7)
            RoundedRectangle(cornerRadius: 3).fill(task.4.opacity(0.85)).frame(width: max(width * done, done > 0 ? 3 : 0), height: 13).offset(x: x(task.2), y: y + 7)
          }
          Rectangle().fill(Color(white: 0.82)).frame(width: 1, height: g.size.height).offset(x: left - 6)
          Rectangle().fill(Color.red.opacity(0.8)).frame(width: 1.5, height: g.size.height - 16).offset(x: x(now), y: 16)
          Text("today").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 4).frame(height: 13)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color.red.opacity(0.85))).offset(x: x(now) - 16, y: 16)
          Text("⚠︎ Dependency error: “Build a village” was scheduled after “Raise the great enclosures”. Temple first, houses later.")
            .font(.system(size: 9.5)).foregroundStyle(Color(red: 0.6, green: 0.35, blue: 0))
            .padding(.horizontal, 8).frame(height: 20).background(RoundedRectangle(cornerRadius: 3).fill(Color(red: 1, green: 0.95, blue: 0.8)))
            .offset(x: 10, y: top + CGFloat(Self.tasks.count) * rowH + 8).opacity(smooth(t, 0.3, 0.4))
        }
      }
    }
    .background(Color.white)
  }
}

/// Lascaux painted in an old paint program: grey bevels, a toolbox, a palette of four pigments.
struct CavePaint: View {
  let t: Double
  private static let face = Color(red: 0.75, green: 0.75, blue: 0.75)
  private static let tools = ["rectangle.dashed", "lasso", "eraser", "drop", "eyedropper", "magnifyingglass", "pencil", "paintbrush.pointed.fill",
                              "sparkles", "textformat", "line.diagonal", "scribble", "rectangle", "pentagon", "oval", "capsule"]
  private static let pigments: [(String, Color)] = [("charcoal", Color(white: 0.1)), ("manganese", Color(red: 0.25, green: 0.18, blue: 0.14)),
                                                     ("red ochre", Color(red: 0.6, green: 0.2, blue: 0.1)), ("yellow ochre", Color(red: 0.8, green: 0.6, blue: 0.25))]

  /// A raised (or sunken) edge of the old kind: light on two sides, dark on the other two.
  private struct Bevel: ViewModifier {
    var sunken = false
    func body(content: Content) -> some View {
      content.overlay(GeometryReader { g in
        let w = g.size.width, h = g.size.height
        Path { p in p.move(to: CGPoint(x: 0.5, y: h)); p.addLine(to: CGPoint(x: 0.5, y: 0.5)); p.addLine(to: CGPoint(x: w, y: 0.5)) }
          .stroke(sunken ? Color(white: 0.4) : .white, lineWidth: 1)
        Path { p in p.move(to: CGPoint(x: w - 0.5, y: 0)); p.addLine(to: CGPoint(x: w - 0.5, y: h - 0.5)); p.addLine(to: CGPoint(x: 0, y: h - 0.5)) }
          .stroke(sunken ? .white : Color(white: 0.4), lineWidth: 1)
      })
    }
  }

  /// The brush's strokes over the canvas (in unit coordinates): back and forth, top to bottom.
  private static let strokes: [CGPoint] = {
    var pts: [CGPoint] = []
    let rows = 7
    for r in 0..<rows {
      let y = (Double(r) + 0.5) / Double(rows)
      let xs = stride(from: 0.0, through: 1.0, by: 0.05).map { $0 }
      for x in (r % 2 == 0 ? xs : xs.reversed()) { pts.append(CGPoint(x: x, y: y + 0.035 * sin(x * 19 + Double(r) * 2))) }
    }
    return pts
  }()

  var body: some View {
    let f = smooth(t, 0.06, 0.9)
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        ForEach(["File", "Edit", "View", "Image", "Pigments", "Help"], id: \.self) { m in
          (Text(String(m.prefix(1))).underline() + Text(String(m.dropFirst()))).font(.system(size: 11)).foregroundStyle(.black)
        }
        Spacer()
      }
      .padding(.horizontal, 8).frame(height: 20)
      HStack(spacing: 4) {
        VStack(spacing: 6) {
          LazyVGrid(columns: [GridItem(.fixed(24), spacing: 0), GridItem(.fixed(24), spacing: 0)], spacing: 0) {
            ForEach(Array(Self.tools.enumerated()), id: \.offset) { k, s in
              Image(systemName: s).font(.system(size: 11)).foregroundStyle(.black).frame(width: 24, height: 24)
                .background(k == 7 ? Color(white: 0.88) : Self.face).modifier(Bevel(sunken: k == 7))
            }
          }
          VStack(spacing: 5) {
            ForEach([3.0, 5, 8], id: \.self) { w in Capsule().fill(w == 8 ? Color.white : .black).frame(width: 26, height: w / 2.2).padding(.horizontal, 4).frame(height: 8).background(w == 8 ? Color(red: 0, green: 0, blue: 0.5) : .clear) }
          }
          .padding(.vertical, 5).frame(width: 42).modifier(Bevel(sunken: true))
          Spacer(minLength: 0)
        }
        .frame(width: 52)
        GeometryReader { g in
          let pts = Self.strokes.map { CGPoint(x: $0.x * g.size.width, y: $0.y * g.size.height) }
          let at = f * Double(pts.count - 1), k = min(Int(at), pts.count - 2), r = at - Double(k)
          let head = CGPoint(x: pts[k].x + (pts[k + 1].x - pts[k].x) * r, y: pts[k].y + (pts[k + 1].y - pts[k].y) * r)
          ZStack(alignment: .topLeading) {
            Color(red: 0.82, green: 0.74, blue: 0.6)
            Group {
              if let img = ProloguePhotos.image("lascaux") { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
            }
            .frame(width: g.size.width, height: g.size.height).clipped()
            .mask(Path { p in p.addLines(pts) }.trim(from: 0, to: f)
              .stroke(style: StrokeStyle(lineWidth: g.size.height / 7 * 1.5, lineCap: .round, lineJoin: .round)))
            if f < 1 {
              Image(systemName: "paintbrush.pointed.fill").font(.system(size: 20)).foregroundStyle(.black)
                .shadow(color: .white, radius: 1).position(x: head.x + 9, y: head.y - 9)
            }
          }
          .clipped()
        }
        .modifier(Bevel(sunken: true)).padding(.trailing, 4)
      }
      HStack(spacing: 6) {
        ZStack(alignment: .topLeading) {
          Rectangle().fill(Self.pigments[3].1).frame(width: 15, height: 15).modifier(Bevel()).offset(x: 9, y: 9)
          Rectangle().fill(Self.pigments[2].1).frame(width: 15, height: 15).modifier(Bevel())
        }
        .frame(width: 26, height: 26, alignment: .topLeading).padding(3).modifier(Bevel(sunken: true))
        HStack(spacing: 1) {
          ForEach(Array(Self.pigments.enumerated()), id: \.offset) { _, p in Rectangle().fill(p.1).frame(width: 16, height: 16).modifier(Bevel(sunken: true)) }
          ForEach(0..<10, id: \.self) { _ in
            Rectangle().fill(Self.face).frame(width: 16, height: 16).modifier(Bevel(sunken: true))
              .overlay(Image(systemName: "xmark").font(.system(size: 7)).foregroundStyle(Color(white: 0.5)))
          }
        }
        Text("Blue, green: not invented").font(.system(size: 9.5)).foregroundStyle(Color(white: 0.3))
        Spacer()
      }
      .padding(.horizontal, 6).frame(height: 40)
      HStack(spacing: 4) {
        Text("For Help, ask an elder. Brush: chewed twig. Light: one tallow lamp.").font(.system(size: 10)).foregroundStyle(.black)
          .padding(.horizontal, 5).frame(maxWidth: .infinity, alignment: .leading).frame(height: 18).modifier(Bevel(sunken: true))
        Text("~17,000 BP").font(.system(size: 10)).foregroundStyle(.black).frame(width: 84, height: 18).modifier(Bevel(sunken: true))
      }
      .padding(.horizontal, 4).padding(.bottom, 4)
    }
    .background(Self.face)
  }
}

/// The trilobites as an app's page in an app store: get it, and read what's new in this version.
struct WhatsNew: View {
  let t: Double
  private static let blue = Color(red: 0.04, green: 0.48, blue: 1)
  private static let notes = ["Eyes. Real ones, with lenses made of calcite crystal", "Armour: a hard shell in three lobes, shed as you grow",
                              "Can now roll into a ball when threatened", "Legs, lots, with gills on them",
                              "Known issue: predators also updated this week"]

  var body: some View {
    let progress = smooth(t, 0.15, 0.5), installed = t >= 0.5
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 14) {
        Group {
          if let img = ProloguePhotos.image("trilobite") { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) } else { Color.gray }
        }
        .frame(width: 92, height: 92).clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        VStack(alignment: .leading, spacing: 3) {
          Text("Trilobite").font(.system(size: 21, weight: .bold)).foregroundStyle(.primary)
          Text("Arthropoda · Cambrian Explosion Inc.").font(.system(size: 11)).foregroundStyle(.secondary)
          Spacer(minLength: 0)
          HStack(spacing: 10) {
            if installed {
              Text("OPEN").font(.system(size: 11, weight: .bold)).foregroundStyle(Self.blue).padding(.horizontal, 16).frame(height: 24).background(Capsule().fill(Color.primary.opacity(0.1)))
            } else if t > 0.15 {
              ZStack {
                Circle().stroke(Color.primary.opacity(0.15), lineWidth: 2.5)
                Circle().trim(from: 0, to: progress).stroke(Self.blue, lineWidth: 2.5).rotationEffect(.degrees(-90))
                RoundedRectangle(cornerRadius: 1.5).fill(Self.blue).frame(width: 7, height: 7)
              }
              .frame(width: 22, height: 22)
            } else {
              Text("GET").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 24).background(Capsule().fill(Self.blue))
            }
            Text("In-App Purchases: none.\nEverything is eaten raw.").font(.system(size: 8.5)).foregroundStyle(.secondary)
          }
        }
        .frame(height: 92)
        Spacer()
      }
      Divider()
      HStack(spacing: 0) {
        stat("20,000+ SPECIES", "4.8", "★★★★★")
        Divider().frame(height: 34)
        stat("AGE", "521 Ma+", "Cambrian")
        Divider().frame(height: 34)
        stat("CHART", "No. 1", "Sea Floor")
        Divider().frame(height: 34)
        stat("SIZE", "1", "trilobyte")
      }
      Divider()
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text("What's New").font(.system(size: 15, weight: .bold))
          Spacer()
          Text("Version 1.0 · 521 million years ago").font(.system(size: 10)).foregroundStyle(.secondary)
        }
        ForEach(Array(Self.notes.enumerated()), id: \.offset) { k, n in
          let shown = smooth(t, 0.5 + 0.08 * Double(k), 0.56 + 0.08 * Double(k))
          Text("•  " + n).font(.system(size: 11.5)).foregroundStyle(k == Self.notes.count - 1 ? Color.orange : .primary).opacity(shown)
        }
        Text("Supported for 270 million years. Discontinued at the end of the Permian.").font(.system(size: 9.5)).foregroundStyle(.secondary)
          .padding(.top, 3).opacity(smooth(t, 0.92, 0.98))
      }
      Spacer(minLength: 0)
    }
    .padding(18)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func stat(_ label: String, _ value: String, _ sub: String) -> some View {
    VStack(spacing: 2) {
      Text(label).font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
      Text(value).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
      Text(sub).font(.system(size: 9)).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity)
  }
}

/// Stonehenge as the wordless assembly leaflet of flat-pack furniture, open as a PDF: the parts with
/// their numbers, the little man who shouldn't do this alone and has no shop to phone, and four
/// numbered steps, which appear one after another. The page is a picture generated for the app
/// (stonhenj.jpg); the steps' frames are where they are in it.
struct FlatPack: View {
  let t: Double
  static let searchText = ["STÖNHENJ", "30x", "80x", "1x", "781204", "781205", "781206", "781207", "1000x", "240 km", "click!", "21.6", "AA-3000-BCE-1"]
  /// Each step's frame in the picture (as fractions of its width), and when it has appeared.
  private static let steps: [(from: Double, to: Double, at: Double)] = [(0, 0.2535, 0.08), (0.2535, 0.4805, 0.28), (0.4805, 0.7145, 0.5), (0.7145, 1, 0.74)]
  private static let stepsTop = 0.4

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .topLeading) {
        Color.white
        if let img = ProloguePhotos.image("stonhenj") {
          Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        }
        ForEach(Array(Self.steps.enumerated()), id: \.offset) { _, step in
          Color.white
            .frame(width: geo.size.width * (step.to - step.from), height: geo.size.height * (1 - Self.stepsTop))
            .offset(x: geo.size.width * step.from, y: geo.size.height * Self.stepsTop)
            .opacity(1 - smooth(t, step.at, step.at + 0.12))
        }
      }
    }
    .aspectRatio(1.5, contentMode: .fit)
    .padding(10)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.white)
  }
}
