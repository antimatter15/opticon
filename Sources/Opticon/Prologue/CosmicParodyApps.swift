import SwiftUI

// Windows in the history that borrow the look of a familiar kind of app or site (a signing service, a
// home listing, a search engine, classifieds, a market terminal, a dating app, a pull request, a ride
// receipt, an order page), each under a made-up name, for one event apiece. `t` is how far through the
// event it is (0…1): things are typed, sealed, matched, shipped as it goes.

private func photo(_ key: String) -> some View {
  Group {
    if let img = ProloguePhotos.image(key) {
      Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
    } else {
      Color(white: 0.3)
    }
  }
}

/// Magna Carta, 1215, in a document-signing service: the charter on the left with a "Seal here" tag,
/// the parties down the right. The king seals it partway through; the Pope declines.
struct SealSignDoc: View {
  let t: Double
  private static let yellow = Color(red: 1, green: 0.8, blue: 0.1)

  var body: some View {
    let sealed = t > 0.5
    VStack(spacing: 0) {
      HStack {
        Text("SealSign").font(.system(size: 13, weight: .heavy)).foregroundStyle(.black)
        Text(sealed ? "Completed: Magna Carta.pdf" : "Please review and seal: Magna Carta.pdf").font(.system(size: 11)).foregroundStyle(.black.opacity(0.8))
        Spacer()
        Text(sealed ? "DONE" : "FINISH").font(.system(size: 10, weight: .heavy)).foregroundStyle(sealed ? Color.white : .black.opacity(0.4))
          .padding(.horizontal, 12).frame(height: 22).background(RoundedRectangle(cornerRadius: 3).fill(sealed ? Color(red: 0.15, green: 0.4, blue: 0.85) : Color.black.opacity(0.1)))
      }
      .padding(.horizontal, 12).frame(height: 34).background(Self.yellow)
      HStack(alignment: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 7) {
          Text("MAGNA CARTA").font(.custom("Times New Roman", size: 15).bold()).frame(maxWidth: .infinity)
          Text("John, by the grace of God King of England, to his archbishops, bishops, abbots, earls, barons… greeting.")
            .font(.custom("Times New Roman", size: 11)).italic()
          Text("39. No free man shall be seized or imprisoned, or stripped of his rights or possessions… except by the lawful judgement of his equals or by the law of the land.")
            .font(.custom("Times New Roman", size: 11.5))
          Text("40. To no one will we sell, to no one deny or delay right or justice.").font(.custom("Times New Roman", size: 11.5))
          HStack(spacing: 8) {
            if !sealed {
              HStack(spacing: 3) { Text("Seal here").font(.system(size: 10, weight: .heavy)); Image(systemName: "arrowtriangle.right.fill").font(.system(size: 8)) }
                .foregroundStyle(.black).padding(.horizontal, 7).frame(height: 20).background(Self.yellow)
            }
            ZStack {
              RoundedRectangle(cornerRadius: 3).stroke(sealed ? Color.clear : Self.yellow, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])).frame(width: 120, height: 46)
              if sealed {
                Circle().fill(Color(red: 0.6, green: 0.1, blue: 0.08)).frame(width: 44, height: 44)
                  .overlay(Text("JOHN\nREX").font(.system(size: 8, weight: .heavy)).multilineTextAlignment(.center).foregroundStyle(Color(red: 0.95, green: 0.75, blue: 0.6)))
                  .overlay(Circle().stroke(Color(red: 0.4, green: 0.05, blue: 0.05), lineWidth: 2))
                  .scaleEffect(0.8 + 0.2 * smooth(t, 0.5, 0.58))
              }
            }
            if sealed { Text("Sealed (not signed) at Runnymede,\n15 June 1215").font(.system(size: 9)).foregroundStyle(Color(white: 0.4)) }
          }
          .padding(.top, 4)
          Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white).overlay(Rectangle().stroke(Color(white: 0.8)))
        .padding(10)
        VStack(alignment: .leading, spacing: 8) {
          Text("PARTIES").font(.system(size: 9, weight: .heavy)).foregroundStyle(Color(white: 0.45))
          party("King John", sealed ? "Sealed, under duress" : "Needs to seal", sealed ? "checkmark.circle.fill" : "circle", sealed ? .green : Color(white: 0.6))
          party("25 barons", "Completed · will enforce it", "checkmark.circle.fill", .green)
          party("Pope Innocent III", t > 0.8 ? "Declined: annulled it, 24 Aug 1215" : "Waiting", t > 0.8 ? "xmark.circle.fill" : "clock", t > 0.8 ? .red : Color(white: 0.6))
          Spacer(minLength: 0)
          Text("63 clauses · reissued 1216, 1217, 1225 · three clauses still law in England").font(.system(size: 9)).foregroundStyle(Color(white: 0.45))
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).frame(width: 190, alignment: .leading).frame(maxHeight: .infinity, alignment: .top)
        .background(Color(white: 0.96))
      }
      .background(Color(white: 0.9))
    }
  }

  private func party(_ name: String, _ status: String, _ symbol: String, _ color: Color) -> some View {
    HStack(alignment: .top, spacing: 6) {
      Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(color)
      VStack(alignment: .leading, spacing: 1) {
        Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.black)
        Text(status).font(.system(size: 9.5)).foregroundStyle(Color(white: 0.4)).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// Çatalhöyük as a home for sale on a listings site: the photo, a price in barley, the facts.
struct HomeListing: View {
  let t: Double
  private static let blue = Color(red: 0, green: 0.42, blue: 1)

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Text("Xillow").font(.system(size: 16, weight: .heavy)).foregroundStyle(Self.blue)
        ForEach(["Buy", "Rent", "Barter", "Elders"], id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(Color(white: 0.25)) }
        Spacer()
        Text("Saved homes").font(.system(size: 11)).foregroundStyle(Color(white: 0.25))
      }
      .padding(.horizontal, 14).frame(height: 36).background(Color.white)
      .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.85)).frame(height: 1) }
      HStack(alignment: .top, spacing: 14) {
        ZStack(alignment: .topLeading) {
          photo("catalhoyuk").frame(width: 280, height: 300).clipped()
          Text("For sale · 1,400 years on Xillow").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
            .padding(.horizontal, 7).frame(height: 18).background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.65))).padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        VStack(alignment: .leading, spacing: 6) {
          Text("40 baskets of barley").font(.system(size: 22, weight: .bold)).foregroundStyle(.black)
          (Text("3").bold() + Text(" rooms   ") + Text("0").bold() + Text(" doors   ") + Text("0").bold() + Text(" windows   ") + Text("25").bold() + Text(" m²"))
            .font(.system(size: 12)).foregroundStyle(.black)
          Text("Roof 114, Çatalhöyük, Konya Plain").font(.system(size: 11)).foregroundStyle(Color(white: 0.35))
          Text("Hearthimate: priceless (money not invented)").font(.system(size: 10)).foregroundStyle(Self.blue)
          Divider()
          ForEach(Array([("ladder", "Entry by roof ladder; streets not included"), ("square.grid.2x2", "Shared walls on all four sides"),
                         ("flame", "Hearth and oven; smoke leaves by the front door"), ("paintpalette", "Original wall art: bulls, leopards, a volcano"),
                         ("bed.double", "Ancestors under the sleeping platform (stay with the home)"), ("figure.walk", "Walk score: 100, on roofs")].enumerated()), id: \.offset) { k, row in
            HStack(alignment: .top, spacing: 7) {
              Image(systemName: row.0).font(.system(size: 10)).foregroundStyle(Color(white: 0.4)).frame(width: 14)
              Text(row.1).font(.system(size: 10.5)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
            }
            .opacity(smooth(t, 0.08 + 0.07 * Double(k), 0.16 + 0.07 * Double(k)))
          }
          Spacer(minLength: 0)
          HStack(spacing: 8) {
            Text("Ask the elders").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 26).background(RoundedRectangle(cornerRadius: 5).fill(Self.blue))
            Text("Tour (bring a ladder)").font(.system(size: 11, weight: .bold)).foregroundStyle(Self.blue).padding(.horizontal, 12).frame(height: 26)
              .overlay(RoundedRectangle(cornerRadius: 5).stroke(Self.blue))
          }
        }
      }
      .padding(14)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
    }
  }
}

/// The origin of life as a web search: the question typed out, the suggestions, and then no answer,
/// only the leading guesses.
struct OriginSearch: View {
  let t: Double
  private static let query = "how did life begin"
  private static let colors: [Color] = [Color(red: 0.26, green: 0.52, blue: 0.96), Color(red: 0.92, green: 0.26, blue: 0.21), Color(red: 0.98, green: 0.74, blue: 0.02), Color(red: 0.2, green: 0.66, blue: 0.33)]

  var body: some View {
    let typed = String(Self.query.prefix(Int((Double(Self.query.count) * min(1, t / 0.35)).rounded())))
    let searched = t > 0.5
    VStack(spacing: 10) {
      HStack(spacing: 0) {
        ForEach(Array("Ooze".enumerated()), id: \.offset) { k, ch in
          Text(String(ch)).font(.system(size: searched ? 26 : 44, weight: .semibold, design: .rounded)).foregroundStyle(Self.colors[k % 4])
        }
      }
      .padding(.top, searched ? 4 : 26)
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Color(white: 0.5))
        Text(typed + (searched ? "" : "|")).font(.system(size: 13)).foregroundStyle(.black)
        Spacer()
        Image(systemName: "mic.fill").font(.system(size: 11)).foregroundStyle(Self.colors[0])
      }
      .padding(.horizontal, 14).frame(width: 420, height: 34)
      .background(Capsule().fill(Color.white).shadow(color: .black.opacity(0.18), radius: 3, y: 1))
      if !searched {
        if typed.count > 6 {
          VStack(alignment: .leading, spacing: 7) {
            ForEach(["how did life begin", "how did life begin on earth", "how did life begin rna or metabolism first", "how did life begin vents or ponds", "how did life begin so quickly"], id: \.self) { s in
              HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundStyle(Color(white: 0.6))
                (Text(typed).foregroundColor(.black) + Text(String(s.dropFirst(min(typed.count, s.count)))).bold().foregroundColor(.black)).font(.system(size: 12))
              }
            }
          }
          .padding(12).frame(width: 420, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 10).fill(Color.white).shadow(color: .black.opacity(0.15), radius: 3, y: 1))
        }
        HStack(spacing: 10) {
          ForEach(["Ooze Search", "I'm Feeling Lucky"], id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(Color(white: 0.2)).padding(.horizontal, 12).frame(height: 26).background(RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.95))) }
        }
        .padding(.top, 4)
      } else {
        VStack(alignment: .leading, spacing: 9) {
          Text("About 0 results (4.2 billion years)").font(.system(size: 10)).foregroundStyle(Color(white: 0.45))
          (Text("Did you mean: ").foregroundColor(.red) + Text("nobody knows yet").bold().italic().foregroundColor(Self.colors[0])).font(.system(size: 13))
          ForEach(Array([("RNA world · hypothesis", "A molecule that both stores instructions and does chemistry starts copying itself. Proteins and DNA come later."),
                         ("Sea-floor hot springs · hypothesis", "Mineral chimneys with a steady supply of energy and hydrogen: metabolism first, in rock pores."),
                         ("Warm little ponds · hypothesis", "Pools on land that dry out and refill, concentrating the ingredients. Darwin's guess, 1871."),
                         ("What everyone agrees on", "By ~4.2 billion years ago there was LUCA: already a complete, working cell.")].enumerated()), id: \.offset) { k, r in
            VStack(alignment: .leading, spacing: 1) {
              Text(r.0).font(.system(size: 13)).foregroundStyle(Color(red: 0.1, green: 0.05, blue: 0.67))
              Text(r.1).font(.system(size: 10.5)).foregroundStyle(Color(white: 0.3)).fixedSize(horizontal: false, vertical: true)
            }
            .opacity(smooth(t, 0.55 + 0.07 * Double(k), 0.62 + 0.07 * Double(k)))
          }
        }
        .frame(width: 440, alignment: .leading)
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.white)
  }
}

/// The first complex cell as a classified ad: a big microbe looking for a small one to move in.
struct Classified: View {
  let t: Double
  private static let link = Color(red: 0.33, green: 0.1, blue: 0.55)

  var body: some View {
    let filled = t > 0.6
    VStack(alignment: .leading, spacing: 8) {
      (Text("primordial list").bold() + Text("  >  the oceans  >  housing  >  rooms & shares")).font(.system(size: 11)).foregroundStyle(Self.link)
      Rectangle().fill(Color(white: 0.8)).frame(height: 1)
      HStack(spacing: 6) {
        ForEach(["reply", "prohibited", "favorite", "hide"], id: \.self) { Text($0).font(.system(size: 10)).foregroundStyle(Self.link).padding(.horizontal, 7).frame(height: 18).overlay(Rectangle().stroke(Color(white: 0.7))) }
        Spacer()
        Text("posted: ~2 billion years ago").font(.system(size: 10)).foregroundStyle(Color(white: 0.4))
      }
      Text("Roommate wanted: must make ATP. Rent free, permanent - (the cytoplasm)").font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
        .fixedSize(horizontal: false, vertical: true)
      Text("Large, easygoing archaeon seeks one small oxygen-breathing bacterium to move in. You turn food into energy; I handle everything else: shelter, groceries, defense.\n\nNo lease. This is forever. You may keep a little of your own DNA. You'll be copied whenever I am.\n\nNo chloroplasts (yet). Serious replies only. Do NOT contact me with unsolicited engulfing; I'll do the engulfing.")
        .font(.custom("Times New Roman", size: 13)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 2) {
        Text("• private room: yes (two membranes)").font(.system(size: 11))
        Text("• compensation: sugar, oxygen, a future").font(.system(size: 11))
        Text("• post id: 1.9e9").font(.system(size: 11))
      }
      .foregroundStyle(Color(white: 0.3))
      if filled {
        (Text("FILLED. ").bold().foregroundColor(Color(red: 0.1, green: 0.5, blue: 0.15))
          + Text("Roommate now goes by “mitochondrion”. Every animal, plant and fungus since lives this way.").foregroundColor(.black))
          .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
          .padding(8).background(Color(red: 0.9, green: 0.97, blue: 0.88)).opacity(smooth(t, 0.6, 0.68))
      }
      Spacer(minLength: 0)
    }
    .padding(14)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.white)
  }
}

/// The first oil boom on a trading terminal: black, amber and green, a price chart, quotes and a wire.
struct MarketTerminal: View {
  let t: Double
  private static let amber = Color(red: 1, green: 0.65, blue: 0.1)
  private static let prices: [(Double, Double)] = [(1859, 20), (1860, 9.59), (1861, 0.49), (1862, 1.05), (1863, 3.15), (1864, 8.06), (1865, 6.59)]
  private static let wire: [(String, String)] = [
    ("27 AUG 1859", "DRAKE STRIKES OIL AT 69.5 FT, TITUSVILLE PA"), ("1860", "HUNDREDS OF WELLS ALONG OIL CREEK; OUTPUT FLOODS MARKET"),
    ("1861", "CRUDE AT 49 CENTS: THE BARREL NOW COSTS MORE THAN THE OIL"), ("1862", "KEROSENE LAMPS REPLACE WHALE OIL IN NORTHERN HOMES"),
    ("1865", "PITHOLE CITY: 15,000 PEOPLE WHERE THERE WAS A FARM IN JANUARY"),
  ]

  var body: some View {
    let upTo = max(1, Int((Double(Self.prices.count) * min(1, t / 0.8)).rounded(.up)))
    let now = Self.prices[upTo - 1]
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 10) {
        Text("OIL <Cmdty>").foregroundStyle(.black).padding(.horizontal, 6).background(Self.amber)
        Text("GP <GO>").foregroundStyle(.black).padding(.horizontal, 6).background(Color(red: 0.2, green: 0.8, blue: 0.3))
        Text("CRUDE OIL · PENNSYLVANIA · $/BBL").foregroundStyle(Self.amber)
        Spacer()
        Text("OIL CREEK EXCH").foregroundStyle(Color(white: 0.6))
      }
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(String(format: "%.2f", now.1)).font(.system(size: 30, weight: .bold, design: .monospaced)).foregroundStyle(upTo > 1 && now.1 < Self.prices[upTo - 2].1 ? Color.red : Color.green)
        Text(String(Int(now.0))).foregroundStyle(.white)
        Text("HI 20.00  LO 0.49").foregroundStyle(Color(white: 0.7))
      }
      HStack(alignment: .top, spacing: 10) {
        Canvas { ctx, size in
          for g in 0...4 { ctx.fill(Path(CGRect(x: 0, y: size.height * CGFloat(g) / 4, width: size.width, height: 0.5)), with: .color(Color(white: 0.25))) }
          var path = Path()
          for (k, p) in Self.prices.prefix(upTo).enumerated() {
            let pt = CGPoint(x: CGFloat(k) / CGFloat(Self.prices.count - 1) * (size.width - 8) + 4, y: size.height - 6 - CGFloat(p.1 / 21) * (size.height - 12))
            if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            ctx.draw(Text(String(Int(p.0))).font(.system(size: 8, design: .monospaced)).foregroundColor(Color(white: 0.5)), at: CGPoint(x: pt.x, y: size.height - 3), anchor: .bottom)
          }
          ctx.stroke(path, with: .color(Self.amber), lineWidth: 2)
        }
        .frame(width: 270, height: 130).background(Color(white: 0.06)).overlay(Rectangle().stroke(Color(white: 0.3)))
        VStack(alignment: .leading, spacing: 3) {
          Text("RELATED").foregroundStyle(Color(white: 0.6))
          ForEach(Array([("WHALE OIL", "1.77/GAL", false), ("SPERM WHALES", "FEWER", false), ("KEROSENE", "0.59/GAL", true), ("BARRELS (EMPTY)", "3.25", true), ("COAL", "STEADY", true)].enumerated()), id: \.offset) { _, q in
            HStack {
              Text(q.0).foregroundStyle(Self.amber)
              Spacer()
              Text(q.1).foregroundStyle(.white)
              Image(systemName: q.2 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 7)).foregroundStyle(q.2 ? Color.green : .red)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      Text("NEWS").foregroundStyle(Color(white: 0.6)).padding(.top, 2)
      ForEach(Array(Self.wire.enumerated()), id: \.offset) { k, n in
        if Double(k) / Double(Self.wire.count) < t / 0.8 {
          HStack(alignment: .top, spacing: 8) {
            Text(n.0).foregroundStyle(Color(red: 0.4, green: 0.7, blue: 1)).frame(width: 78, alignment: .leading)
            Text(n.1).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      Spacer(minLength: 0)
    }
    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
    .padding(10)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.black)
  }
}

/// The first sex (a red alga, about a billion years ago) as a profile card on a dating app, and a match.
struct DatingCard: View {
  let t: Double
  private static let flame = LinearGradient(colors: [Color(red: 1, green: 0.35, blue: 0.4), Color(red: 1, green: 0.55, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)

  /// How far the card has been swiped to the right at `t` (0 at rest, 1 gone): dragged a little way
  /// first, then let go and flung off.
  static func swipe(_ t: Double) -> Double { 0.28 * smooth(t, 0.36, 0.5) + 0.72 * smooth(t, 0.5, 0.6) }

  var body: some View {
    let matched = t > 0.6
    let swipe = Self.swipe(t)
    VStack(spacing: 8) {
      HStack(spacing: 5) {
        Image(systemName: "flame.fill").foregroundStyle(Self.flame)
        Text("spark").font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(Self.flame)
      }
      ZStack {
      // What's under the card: nobody else.
      RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.94))
        .overlay(VStack(spacing: 6) {
          Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 26)).foregroundStyle(Color(white: 0.7))
          Text("There's no one else around you.\nEveryone else is still a single cell.").font(.system(size: 11)).multilineTextAlignment(.center).foregroundStyle(Color(white: 0.55))
        })
      ZStack(alignment: .bottomLeading) {
        // The profile picture: filaments of a red alga.
        Canvas { ctx, size in
          ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [Color(red: 0.1, green: 0.25, blue: 0.3), Color(red: 0.03, green: 0.1, blue: 0.14)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
          for f in 0..<7 {
            let x0 = size.width * (0.15 + 0.12 * CGFloat(f))
            for c in 0..<14 {
              let y = size.height * 0.92 - CGFloat(c) * 15
              let x = x0 + CGFloat(sin(Double(c) * 0.5 + Double(f))) * 7
              ctx.fill(Path(ellipseIn: CGRect(x: x - 6, y: y - 7, width: 12, height: 14)), with: .color(Color(red: 0.75, green: 0.2, blue: 0.3).opacity(0.85)))
              ctx.stroke(Path(ellipseIn: CGRect(x: x - 6, y: y - 7, width: 12, height: 14)), with: .color(Color(red: 0.95, green: 0.5, blue: 0.55)), lineWidth: 0.8)
            }
          }
        }
        LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
        VStack(alignment: .leading, spacing: 3) {
          (Text("Bangiomorpha").font(.system(size: 20, weight: .bold)) + Text("  1.05 Ga").font(.system(size: 15)))
          Label("Red alga · Arctic Canada · tide pool", systemImage: "mappin.and.ellipse").font(.system(size: 10))
          Text("First to try this. Tired of just splitting in two: every copy the same as me. Looking for someone to shuffle genes with.").font(.system(size: 10.5))
            .fixedSize(horizontal: false, vertical: true)
          HStack(spacing: 5) {
            ForEach(["Multicellular", "Two kinds of cell", "Stays put"], id: \.self) { Text($0).font(.system(size: 9, weight: .semibold)).padding(.horizontal, 7).frame(height: 17).background(Capsule().fill(.white.opacity(0.22))) }
          }
        }
        .foregroundStyle(.white).padding(12)
        // The stamp that comes up as it's dragged to the right.
        Text("LIKE").font(.system(size: 30, weight: .heavy)).foregroundStyle(Color(red: 0.2, green: 0.85, blue: 0.5))
          .padding(.horizontal, 10).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(red: 0.2, green: 0.85, blue: 0.5), lineWidth: 4))
          .rotationEffect(.degrees(-16)).padding(18)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .opacity(smooth(t, 0.38, 0.46))
      }
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .shadow(color: .black.opacity(0.25 * (swipe > 0 ? 1 : 0)), radius: 6, y: 3)
      // Swiped right: it tilts as it's dragged, then flies off.
      .rotationEffect(.degrees(16 * swipe), anchor: .bottom)
      .offset(x: 460 * swipe, y: -30 * swipe)
        if matched {
          ZStack {
            Self.flame.opacity(0.9)
            Color.black.opacity(0.55)
            VStack(spacing: 6) {
              HStack(spacing: -10) {
                ForEach([Color(red: 0.75, green: 0.2, blue: 0.3), Color(red: 0.3, green: 0.6, blue: 0.9)], id: \.self) { c in
                  Circle().fill(c).frame(width: 54, height: 54).overlay(Circle().stroke(.white, lineWidth: 3))
                }
              }
              .scaleEffect(0.7 + 0.3 * smooth(t, 0.6, 0.7))
              .padding(.bottom, 4)
              Text("It's a Match!").font(.system(size: 30, weight: .heavy, design: .rounded)).italic().foregroundStyle(Self.flame)
              Text("You and Bangiomorpha have invented sex.").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
              Text("Offspring will no longer be copies. Evolution just got a lot faster.").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center).padding(.horizontal, 20)
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: 12))
          .opacity(smooth(t, 0.6, 0.68))
        }
      }
      .clipped()
      HStack(spacing: 18) {
        ForEach(Array([("xmark", Color(red: 1, green: 0.35, blue: 0.4)), ("star.fill", Color(red: 0.2, green: 0.6, blue: 1)), ("heart.fill", Color(red: 0.2, green: 0.8, blue: 0.5))].enumerated()), id: \.offset) { k, b in
          Image(systemName: b.0).font(.system(size: k == 1 ? 13 : 17, weight: .bold)).foregroundStyle(b.1)
            .frame(width: k == 1 ? 34 : 44, height: k == 1 ? 34 : 44).background(Circle().fill(Color.white).shadow(color: .black.opacity(0.2), radius: 3, y: 1))
            .scaleEffect(k == 2 && t > 0.5 && t < 0.62 ? 1.2 : 1)
        }
      }
      .padding(.bottom, 4)
    }
    .padding(10)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.white)
  }
}

/// The Reformation as a pull request: 95 changes proposed to the Church's main branch, review, refusal,
/// and a fork.
struct PullRequest: View {
  let t: Double
  private static let green = Color(red: 0.12, green: 0.53, blue: 0.24)
  private static let red = Color(red: 0.81, green: 0.13, blue: 0.18)
  private static let purple = Color(red: 0.51, green: 0.31, blue: 0.87)

  var body: some View {
    let closed = t > 0.7
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "book.closed").font(.system(size: 11)).foregroundStyle(Color(white: 0.4))
        (Text("rome").foregroundColor(Color(red: 0.04, green: 0.41, blue: 0.85)) + Text(" / ") + Text("doctrine").bold().foregroundColor(Color(red: 0.04, green: 0.41, blue: 0.85))).font(.system(size: 12))
        Text("Private").font(.system(size: 9)).foregroundStyle(Color(white: 0.4)).padding(.horizontal, 6).overlay(Capsule().stroke(Color(white: 0.7)))
        Spacer()
        Label(closed ? "Forks 1" : "Forks 0", systemImage: "tuningfork").font(.system(size: 10)).foregroundStyle(Color(white: 0.3))
      }
      (Text("Reform indulgences, and 94 other things ").font(.system(size: 17, weight: .semibold)) + Text("#95").font(.system(size: 17)).foregroundColor(Color(white: 0.5)))
        .foregroundStyle(.black)
      HStack(spacing: 8) {
        Label(closed ? "Closed" : "Open", systemImage: closed ? "xmark.circle" : "arrow.triangle.pull").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
          .padding(.horizontal, 9).frame(height: 22).background(Capsule().fill(closed ? Self.red : Self.green))
        (Text("mluther").bold() + Text(" wants to merge 95 commits into ") + Text("rome:main").font(.system(size: 10, design: .monospaced)) + Text(" from ") + Text("wittenberg:theses").font(.system(size: 10, design: .monospaced)))
          .font(.system(size: 10.5)).foregroundStyle(Color(white: 0.3))
      }
      Rectangle().fill(Color(white: 0.85)).frame(height: 1)
      comment("mluther", "31 Oct 1517", "1. When our Lord and Master Jesus Christ said “Repent”, he willed the entire life of believers to be one of repentance.\n…\n86. Why does the pope, whose wealth is greater than that of the richest Crassus, not build St. Peter's with his own money?", shown: 0.05)
      review("leo-x", "requested changes · 15 June 1520", "Recant 41 of these within sixty days.", Self.red, "xmark.circle.fill", shown: 0.3)
      comment("mluther", "18 April 1521", "Here I stand. I can do no other.", shown: 0.5)
      if closed {
        review("charles-v", "closed this · Edict of Worms, May 1521", "Author banned from the repository.", Self.red, "nosign", shown: 0.7)
        HStack(spacing: 6) {
          Image(systemName: "tuningfork").font(.system(size: 11)).foregroundStyle(Self.purple)
          (Text("mluther").bold() + Text(" forked this repository: ") + Text("protestant/doctrine").bold() + Text(" · forks of the fork: Lutheran, Reformed, Anglican, …")).font(.system(size: 10.5)).foregroundStyle(.black)
        }
        .opacity(smooth(t, 0.8, 0.88))
      } else {
        HStack(spacing: 6) {
          Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Self.red)
          Text("1 failing check: papal approval").font(.system(size: 10.5)).foregroundStyle(Color(white: 0.3))
          Spacer()
          Text("Merge pull request").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(white: 0.6)).padding(.horizontal, 10).frame(height: 22).background(RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.93)))
        }
      }
      Spacer(minLength: 0)
    }
    .padding(14)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.white)
  }

  private func comment(_ who: String, _ when: String, _ text: String, shown: Double) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      (Text(who).bold() + Text(" commented · " + when)).font(.system(size: 10)).foregroundStyle(Color(white: 0.3))
        .padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 22, alignment: .leading).background(Color(red: 0.96, green: 0.97, blue: 0.98))
      Text(text).font(.system(size: 11)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true).padding(9)
    }
    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(white: 0.82)))
    .opacity(smooth(t, shown, shown + 0.08))
  }

  private func review(_ who: String, _ what: String, _ text: String, _ color: Color, _ symbol: String, shown: Double) -> some View {
    HStack(alignment: .top, spacing: 7) {
      Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(color)
      VStack(alignment: .leading, spacing: 1) {
        (Text(who).bold() + Text(" " + what)).font(.system(size: 10.5)).foregroundStyle(Color(white: 0.2))
        Text(text).font(.system(size: 11)).foregroundStyle(.black)
      }
    }
    .opacity(smooth(t, shown, shown + 0.08))
  }
}

/// Magellan and Elcano's voyage as the receipt a ride service sends afterwards: the stops, the fare,
/// a change of driver, and a rating to give.
struct TripReceipt: View {
  let t: Double
  /// When the trip ends and the receipt arrives.
  private static let arrives = 0.55

  var body: some View {
    ZStack {
      if t < Self.arrives + 0.06 { TripMap(u: min(1, t / Self.arrives)) }
      if t >= Self.arrives { TripReceiptPage(t: (t - Self.arrives) / (1 - Self.arrives)).opacity(smooth(t, Self.arrives, Self.arrives + 0.06)) }
    }
  }
}

/// The trip while it's under way, as the ride app shows it: the route on a map of the world (drawn
/// from Seville westward all the way round to Seville), the ship on it, and the driver's card below.
private struct TripMap: View {
  let u: Double
  /// The route, as (longitude, latitude), with longitude unwrapped so it only ever decreases: it starts
  /// at Seville on the map's right edge and ends at Seville on its left.
  private static let route: [(Double, Double)] = [(354, 37), (344, 28), (330, 5), (317, -23), (302, -36), (291, -53), (280, -45), (250, -18), (200, 5), (145, 13),
                                                  (124, 10), (127, -1), (124, -10), (90, -32), (40, -40), (18, -36), (5, -15), (-22, 12), (-28, 36), (-6, 37)]
  private static let stops: [(Int, String)] = [(5, "Strait"), (10, "Mactan"), (15, "Cape")]
  private static let west = -32.0, east = 360.0, south = -60.0, north = 72.0
  /// The legs of the trip, for the list under the map: where, and how far along the route (0…1) it's reached.
  private static let legs: [(String, String, Double)] = [("Seville", "10 Aug 1519", 0), ("Strait at the end of South America", "Nov 1520", 0.265),
                                                         ("Pacific: 99 days without fresh food", "1520–21", 0.45), ("Mactan, Philippines", "27 Apr 1521", 0.53),
                                                         ("Spice Islands: cloves loaded", "Nov 1521", 0.58), ("Cape of Good Hope", "May 1522", 0.79), ("Seville", "6 Sep 1522", 1)]

  var body: some View {
    let ships = u < 0.22 ? 5 : u < 0.3 ? 4 : u < 0.62 ? 3 : u < 0.68 ? 2 : 1
    let elcano = u > 0.56
    VStack(spacing: 0) {
      HStack {
        Text("Mageller").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
        Spacer()
        Text(u < 1 ? "Trip in progress" : "Arrived").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
      }
      .padding(.horizontal, 14).frame(height: 36).background(Color.black)
      Canvas { c, size in
        func at(_ p: (Double, Double)) -> CGPoint {
          CGPoint(x: size.width * (p.0 - Self.west) / (Self.east - Self.west), y: size.height * (Self.north - p.1) / (Self.north - Self.south))
        }
        c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.68, green: 0.84, blue: 0.95)))
        for shift in [0.0, 360.0] {
          for polygon in WorldLand.polygons {
            var path = Path()
            for (k, p) in polygon.points.enumerated() {
              let q = at((p.0 + shift, p.1))
              if k == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
            path.closeSubpath()
            c.fill(path, with: .color(Color(red: 0.93, green: 0.92, blue: 0.88)))
          }
        }
        // The route: sailed so far in black, the rest dashed.
        let points = Self.route.map(at)
        let along = u * Double(points.count - 1), k = min(Int(along), points.count - 2), r = along - Double(k)
        let ship = CGPoint(x: points[k].x + (points[k + 1].x - points[k].x) * r, y: points[k].y + (points[k + 1].y - points[k].y) * r)
        var rest = Path(); rest.move(to: ship); for p in points[(k + 1)...] { rest.addLine(to: p) }
        c.stroke(rest, with: .color(Color(white: 0.45)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        var done = Path(); done.move(to: points[0]); for p in points[...k].dropFirst() { done.addLine(to: p) }; done.addLine(to: ship)
        c.stroke(done, with: .color(.black), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        for (index, name) in Self.stops {
          let p = points[index]
          c.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(.black))
          c.draw(Text(name).font(.system(size: 8.5, weight: .semibold)).foregroundColor(.black), at: CGPoint(x: p.x, y: p.y - 9))
        }
        let end = points[points.count - 1]
        c.fill(Path(CGRect(x: end.x - 3.5, y: end.y - 3.5, width: 7, height: 7)), with: .color(.black))
        c.draw(Text("Seville").font(.system(size: 8.5, weight: .semibold)).foregroundColor(.black), at: CGPoint(x: end.x + 4, y: end.y - 10))
        c.fill(Path(ellipseIn: CGRect(x: points[0].x - 3, y: points[0].y - 3, width: 6, height: 6)), with: .color(.black))
        c.draw(Text("Seville").font(.system(size: 8.5, weight: .semibold)).foregroundColor(.black), at: CGPoint(x: points[0].x - 14, y: points[0].y - 10))
        c.fill(Path(ellipseIn: CGRect(x: ship.x - 9, y: ship.y - 9, width: 18, height: 18)), with: .color(.black))
        c.draw(Text(Image(systemName: "sailboat.fill")).font(.system(size: 9)).foregroundColor(.white), at: ship)
      }
      // (A degree across is as long as a degree up, so the continents keep their shapes.)
      .aspectRatio((Self.east - Self.west) / (Self.north - Self.south), contentMode: .fit)
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          VStack(alignment: .leading, spacing: 1) {
            Text(u < 0.26 ? "Heading to the Spice Islands" : u < 0.5 ? "Crossing the Pacific: 99 days without fresh food" : u < 0.56 ? "Stop added: Mactan" : "Heading home, the long way")
              .font(.system(size: 13, weight: .bold)).foregroundStyle(.black)
            Text("Day \(Int(1082 * u)) · arriving: unknown · ships left: \(ships) of 5").font(.system(size: 10)).monospacedDigit().foregroundStyle(Color(white: 0.4))
          }
          Spacer()
        }
        Divider()
        HStack(spacing: 9) {
          Circle().fill(Color(white: 0.85)).frame(width: 34, height: 34).overlay(Image(systemName: "person.fill").foregroundStyle(Color(white: 0.5)))
          VStack(alignment: .leading, spacing: 1) {
            Text(elcano ? "Juan Sebastián Elcano" : "Ferdinand Magellan").font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
            Text(elcano ? "Your driver has changed · Victoria, carrack" : "★ 4.1 · Trinidad, carrack · 5 ships, about 270 crew").font(.system(size: 10)).foregroundStyle(elcano ? Color(red: 0.75, green: 0.2, blue: 0.1) : Color(white: 0.4))
          }
          Spacer()
          Text("Share trip").font(.system(size: 10, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 10).frame(height: 22).background(Capsule().fill(Color(white: 0.92)))
        }
        Divider()
        VStack(alignment: .leading, spacing: 5) {
          ForEach(Array(Self.legs.enumerated()), id: \.offset) { _, leg in
            let reached = u >= leg.2
            HStack(spacing: 8) {
              Image(systemName: reached ? "checkmark.circle.fill" : "circle").font(.system(size: 10)).foregroundStyle(reached ? Color.black : Color(white: 0.7)).frame(width: 12)
              Text(leg.0).font(.system(size: 11, weight: reached ? .medium : .regular)).foregroundStyle(reached ? Color.black : Color(white: 0.55))
              Spacer()
              Text(reached ? leg.1 : "—").font(.system(size: 10)).foregroundStyle(Color(white: 0.45))
            }
          }
        }
        Spacer(minLength: 0)
      }
      .padding(12).frame(maxHeight: .infinity, alignment: .top).background(Color.white)
    }
    .background(Color.white)
  }
}

/// The receipt, once the trip is over.
private struct TripReceiptPage: View {
  let t: Double

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Mageller").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
        Text("Thanks for sailing, Ferdinand").font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
        Text("Here's your receipt for the trip that ended 6 September 1522.").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.75))
      }
      .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.black)
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Text("Total").font(.system(size: 20, weight: .bold))
          Spacer()
          Text("26 tons of cloves").font(.system(size: 20, weight: .bold))
        }
        Text("(which paid for all five ships)").font(.system(size: 10)).foregroundStyle(Color(white: 0.45)).frame(maxWidth: .infinity, alignment: .trailing)
        Divider()
        ForEach(Array([("Distance", "about 60,000 km, the long way round"), ("Time", "1,082 days"), ("Ships", "5 booked, 1 arrived"), ("Passengers", "about 270 boarded, 18 arrived"),
                       ("Driver", "changed en route: now Juan Sebastián Elcano"), ("Missing", "one day (the calendar was a day behind on arrival)")].enumerated()), id: \.offset) { k, r in
          HStack(alignment: .top) {
            Text(r.0).foregroundStyle(Color(white: 0.4)).frame(width: 78, alignment: .leading)
            Text(r.1).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
          }
          .font(.system(size: 11)).opacity(smooth(t, 0.05 + 0.07 * Double(k), 0.12 + 0.07 * Double(k)))
        }
        Divider()
        ForEach(Array([("circle.fill", "Seville", "10 Aug 1519"), ("smallcircle.filled.circle", "Strait at the end of South America", "Nov 1520"), ("smallcircle.filled.circle", "Pacific: 99 days without fresh food", "1520–21"),
                       ("smallcircle.filled.circle", "Mactan, Philippines: captain got out here", "27 Apr 1521"), ("square.fill", "Seville", "6 Sep 1522")].enumerated()), id: \.offset) { k, s in
          HStack(spacing: 8) {
            Image(systemName: s.0).font(.system(size: 8)).foregroundStyle(.black).frame(width: 12)
            Text(s.1).font(.system(size: 11)).foregroundStyle(.black)
            Spacer()
            Text(s.2).font(.system(size: 10)).foregroundStyle(Color(white: 0.45))
          }
          .opacity(smooth(t, 0.4 + 0.07 * Double(k), 0.47 + 0.07 * Double(k)))
        }
        Spacer(minLength: 0)
        HStack(spacing: 4) {
          Text("Rate your trip").font(.system(size: 11, weight: .semibold)).foregroundStyle(.black)
          ForEach(0..<5, id: \.self) { k in Image(systemName: k < 2 && t > 0.85 ? "star.fill" : "star").font(.system(size: 13)).foregroundStyle(k < 2 && t > 0.85 ? Color.black : Color(white: 0.6)) }
          Spacer()
          Text("Tip").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 12).frame(height: 22).background(Capsule().fill(.black))
        }
      }
      .padding(14)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
    }
  }
}

/// A bolt of silk ordered in Rome and shipped from Chang'an, on an online store's order page: the
/// tracker creeping west along the Silk Roads, and what else came with it.
struct CaravanOrder: View {
  let t: Double
  private static let navy = Color(red: 0.07, green: 0.1, blue: 0.16)
  private static let orange = Color(red: 1, green: 0.6, blue: 0)
  private static let stops = ["Ordered", "Chang'an", "Dunhuang", "Samarkand", "Antioch", "Rome"]

  var body: some View {
    let at = min(Double(Self.stops.count - 1), t / 0.85 * Double(Self.stops.count - 1))
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        // The store's name, with a curved arrow under it from its first letter to its last (the way from
        // one end of the road to the other).
        Text("silk road").font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
          .padding(.bottom, 8)
          .overlay(alignment: .bottom) {
            GeometryReader { g in
              let w = g.size.width, from = CGPoint(x: w * 0.06, y: 1), to = CGPoint(x: w * 0.9, y: 0.5)
              Path { p in
                p.move(to: from)
                p.addQuadCurve(to: to, control: CGPoint(x: w * 0.5, y: 11))
              }
              .stroke(Self.orange, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
              // The arrowhead, at the far end, pointing up and along.
              Path { p in
                p.move(to: CGPoint(x: to.x - 5.5, y: to.y - 1.5))
                p.addLine(to: CGPoint(x: to.x + 1.5, y: to.y - 2.5))
                p.addLine(to: CGPoint(x: to.x - 0.5, y: to.y + 4.5))
                p.closeSubpath()
              }
              .fill(Self.orange)
            }
            .frame(height: 9)
          }
        HStack {
          Text("silk, jade, horses, glass").font(.system(size: 11)).foregroundStyle(Color(white: 0.45))
          Spacer()
          Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.black).frame(width: 30, height: 26).background(Self.orange)
        }
        .padding(.leading, 9).frame(height: 26).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 4))
        Text("Returns\n& Orders").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
      }
      .padding(.horizontal, 12).frame(height: 44).background(Self.navy)
      VStack(alignment: .leading, spacing: 9) {
        Text(at >= 5 ? "Delivered" : "Arriving in about 18 months").font(.system(size: 18, weight: .bold)).foregroundStyle(at >= 5 ? Color(red: 0, green: 0.5, blue: 0.25) : .black)
        // The tracker.
        GeometryReader { g in
          let w = g.size.width - 20
          ZStack(alignment: .topLeading) {
            Capsule().fill(Color(white: 0.85)).frame(width: w, height: 5).offset(x: 10, y: 6)
            Capsule().fill(Color(red: 0, green: 0.55, blue: 0.5)).frame(width: w * at / Double(Self.stops.count - 1), height: 5).offset(x: 10, y: 6)
            ForEach(Self.stops.indices, id: \.self) { k in
              VStack(spacing: 4) {
                Circle().fill(Double(k) <= at ? Color(red: 0, green: 0.55, blue: 0.5) : Color(white: 0.8)).frame(width: 13, height: 13).overlay(Circle().stroke(.white, lineWidth: 2))
                Text(Self.stops[k]).font(.system(size: 9, weight: Double(k) <= at ? .bold : .regular)).foregroundStyle(.black).fixedSize()
              }
              .frame(width: 70).offset(x: 10 + w * CGFloat(k) / CGFloat(Self.stops.count - 1) - 35, y: 2)
            }
          }
        }
        .frame(height: 38)
        HStack(alignment: .top, spacing: 12) {
          RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [Color(red: 0.75, green: 0.1, blue: 0.2), Color(red: 0.95, green: 0.6, blue: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 74, height: 74).overlay(Image(systemName: "scroll.fill").font(.system(size: 28)).foregroundStyle(.white.opacity(0.85)))
          VStack(alignment: .leading, spacing: 3) {
            Text("Silk, 1 bolt, plain weave, undyed").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(red: 0, green: 0.4, blue: 0.6))
            Text("Sold by: Chang'an Looms · Ships from: Han China · ~6,400 km").font(.system(size: 10)).foregroundStyle(Color(white: 0.35))
            Text("Carried by: nobody the whole way. Passed hand to hand, each seller adding a markup.").font(.system(size: 10)).foregroundStyle(Color(white: 0.35))
              .fixedSize(horizontal: false, vertical: true)
            Text("Price on arrival: its weight in gold, give or take").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(red: 0.7, green: 0.1, blue: 0.1))
            HStack(spacing: 7) {
              Text("Track package").font(.system(size: 10, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 11).frame(height: 22).background(Capsule().fill(Color(red: 1, green: 0.85, blue: 0.1)))
              Text("Buy it again").font(.system(size: 10)).foregroundStyle(.black).padding(.horizontal, 11).frame(height: 22).overlay(Capsule().stroke(Color(white: 0.6)))
            }
            .padding(.top, 2)
          }
        }
        Divider()
        Text("Also travelling this route").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
        HStack(spacing: 8) {
          ForEach(Array([("🐎", "Horses", "from Ferghana"), ("🫙", "Glass", "from Rome"), ("📜", "Paper", "from China"), ("☸️", "Buddhism", "from India"), ("🦠", "Plague", "free with order")].enumerated()), id: \.offset) { k, i in
            VStack(spacing: 2) {
              Text(i.0).font(.system(size: 20))
              Text(i.1).font(.system(size: 9, weight: .semibold)).foregroundStyle(.black)
              Text(i.2).font(.system(size: 8)).foregroundStyle(Color(white: 0.45))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 5).overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(white: 0.85)))
            .opacity(smooth(t, 0.3 + 0.08 * Double(k), 0.38 + 0.08 * Double(k)))
          }
        }
        Spacer(minLength: 0)
      }
      .padding(14)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
    }
  }
}
