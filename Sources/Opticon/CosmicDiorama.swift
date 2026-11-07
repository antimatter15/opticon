import SwiftUI

// MARK: - What each event does

/// From Microbial Earth on, each chapter of the prologue is a little world (a diorama) where every
/// event visibly happens: creatures swim in, forests grow, cities rise, ships sail, extinctions
/// knock things over. What an event adds stays for the rest of the chapter; what it shows (an
/// impact, writing on a tablet, a rocket launch) plays while it's the current event.
enum Diorama {
  enum Style { case microscope, nature, savanna, town, city }

  enum Zone { case cell, sea, floor, land, sky, canopy }

  enum Thing {
    case stromatolite, crystal, sponge, dickinsonia, cloudina, hyphae, fossilBed, tree, volcano
    case huts, houses, walls, tower, ziggurat, pyramid, stepPyramid, stoneCircle, temple, head, greatWall, stele
    case field(Color), canal, factory, derrick, towers, powerLines, painting(String)
  }

  enum Show {
    case impact, eruption, divide, diverge, engulf(Color), bubbles(Color, String), nitrogen, rays
    case glyphs(String, Color), strike(String), smelt(Color), fire, footprints, crawlOut, hatch, morph(String, String)
    case counter(String), orbits, telescope, apple, spacetime, mushroom, rocket, network, browser, penicillin
    case virusGone, satellite, lightsOn, airplane, piston, crowd, ballots, runners, coins, compass, fireworks
    case press, thinkers, antenna, chip, dating, receding, clock60, plow, wheel, treasure, zzz, bottleneck
    case collapse, thermometer(Bool), virus, war
  }

  enum Env { case oxygen(Double), ozone, rust, green(Double), grass, ice, warm, drought, night, smog }

  enum MapAct {
    /// Through named places (see `places`).
    case route([String], Color)
    case spread(String, Double, Color, String)
    case plague(String)
    case dot(String, String)
    // The geologic globe:
    case assemble(String), rift(String), bombard, core, iceCaps, collide(String), join(String)
  }

  enum Act {
    case add(String, Color, Zone, n: Int = 1, size: CGFloat = 26, label: String? = nil)
    case thing(Thing, String? = nil)
    case show(Show)
    case env(Env)
    /// Kills this share of what's alive (creatures, people; things too when `things`).
    case kill(Double, things: Bool = false)
    case map(MapAct)
    case tree(String)
    case brain(Double)
  }

  static func style(_ chapter: Int) -> Style {
    switch chapter {
    case 11, 12: return .microscope
    case 13, 14, 15: return .nature
    case 16, 17: return .savanna
    case 22: return .city
    default: return .town
    }
  }

  /// Chapters with a map: the drifting continents (geologic) or the world (human).
  static func hasMap(_ chapter: Int) -> Bool { chapter >= 11 }
  static func geologic(_ chapter: Int) -> Bool { chapter <= 15 }
  static func gadget(_ chapter: Int) -> String? {
    switch chapter {
    case 15: return "Family Tree"
    case 16, 17: return "Brain Size"
    default: return nil
    }
  }

  static let clay = Color(red: 0.72, green: 0.55, blue: 0.4)
  static let papyrus = Color(red: 0.9, green: 0.82, blue: 0.6)
  static let paper = Color(red: 0.96, green: 0.94, blue: 0.88)
  static let stone = Color(red: 0.6, green: 0.6, blue: 0.58)
  static let bronze = Color(red: 0.8, green: 0.5, blue: 0.2)
  static let iron = Color(red: 0.55, green: 0.58, blue: 0.62)

  /// Per chapter (index into `CosmicPrologue.chapters`), per event: what it does.
  static let acts: [Int: [[Act]]] = [
    11: [
      [.show(.bubbles(.orange, "hydrothermal vent")), .add("circle.fill", Color(red: 0.6, green: 0.8, blue: 0.5), .cell, n: 1, size: 18, label: "first cell?")],
      [.add("circle.fill", Color(red: 0.55, green: 0.85, blue: 0.6), .cell, n: 3, size: 22, label: "LUCA"), .show(.divide)],
      [.thing(.crystal, "zircon with carbon?")],
      [.map(.dot("canada", "Acasta Gneiss"))],
      [.map(.bombard), .show(.impact)],
      [.show(.diverge), .add("circle.fill", Color(red: 0.4, green: 0.7, blue: 1), .cell, n: 4, size: 20, label: "Bacteria"), .add("circle.fill", Color(red: 1, green: 0.55, blue: 0.4), .cell, n: 4, size: 20, label: "Archaea")],
      [.thing(.stromatolite, "Isua?")],
      [.thing(.stromatolite, "Pilbara stromatolites"), .thing(.stromatolite)],
      [.show(.rays), .add("circle.fill", Color(red: 0.7, green: 0.4, blue: 0.85), .cell, n: 4, size: 20, label: "purple bacteria")],
      [.show(.nitrogen)],
      [.map(.assemble("first continents"))],
      [.show(.bubbles(Color(red: 0.6, green: 0.9, blue: 1), "O₂")), .add("circle.fill", Color(red: 0.25, green: 0.75, blue: 0.4), .cell, n: 6, size: 20, label: "cyanobacteria")],
      [.show(.counter("Archean → Proterozoic"))],
      [.env(.oxygen(0.6)), .env(.rust)],
      [.env(.ice), .map(.iceCaps), .kill(0.3)],
      [.env(.ozone), .show(.rays)],
    ],
    12: [
      [.show(.engulf(Color(red: 1, green: 0.5, blue: 0.4))), .add("circle.circle.fill", Color(red: 0.95, green: 0.75, blue: 0.5), .cell, n: 2, size: 34, label: "eukaryote")],
      [.map(.assemble("Columbia"))],
      [.show(.zzz)],
      [.thing(.fossilBed, "eukaryote fossils")],
      [.show(.engulf(Color(red: 0.3, green: 0.8, blue: 0.35))), .add("circle.circle.fill", Color(red: 0.4, green: 0.8, blue: 0.45), .cell, n: 2, size: 32, label: "alga")],
      [.map(.assemble("Rodinia"))],
      [.add("circle.grid.cross.fill", Color(red: 0.9, green: 0.35, blue: 0.4), .cell, n: 2, size: 34, label: "Bangiomorpha"), .show(.divide)],
      [.thing(.hyphae, "fungi")],
      [.map(.core)],
      [.thing(.sponge, "sponge")],
      [.env(.oxygen(1)), .show(.bubbles(Color(red: 0.6, green: 0.9, blue: 1), "O₂"))],
      [.env(.ice), .map(.iceCaps), .kill(0.4)],
      [.thing(.dickinsonia, "Dickinsonia"), .thing(.dickinsonia)],
      [.show(.footprints), .add("scribble", Color(red: 0.9, green: 0.75, blue: 0.6), .floor, n: 2, size: 26, label: "burrowers")],
      [.thing(.cloudina, "Cloudina"), .thing(.cloudina)],
    ],
    13: [
      [.add("ant.fill", Color(red: 0.75, green: 0.6, blue: 0.45), .floor, n: 3, size: 22), .add("fish.fill", Color(red: 0.8, green: 0.5, blue: 0.7), .sea, n: 3, size: 24), .add("tornado", Color(red: 0.7, green: 0.8, blue: 0.6), .sea, n: 2, size: 20, label: "Cambrian explosion")],
      [.add("ant.fill", Color(red: 0.6, green: 0.5, blue: 0.4), .floor, n: 4, size: 26, label: "trilobites")],
      [.add("fish.fill", Color(red: 0.6, green: 0.75, blue: 0.9), .sea, n: 3, size: 20, label: "jawless fish")],
      [.thing(.fossilBed, "Burgess Shale")],
      [.add("fish.fill", Color(red: 0.95, green: 0.7, blue: 0.4), .sea, n: 3, size: 18), .add("staroflife.fill", Color(red: 0.95, green: 0.5, blue: 0.5), .floor, n: 3, size: 18, label: "biodiversification")],
      [.env(.green(0.25)), .add("leaf.fill", Color(red: 0.4, green: 0.7, blue: 0.3), .land, n: 4, size: 14, label: "first land plants")],
      [.env(.ice), .kill(0.85)],
      [.add("fish.fill", Color(red: 0.4, green: 0.55, blue: 0.75), .sea, n: 3, size: 34, label: "jawed fish")],
      [.add("leaf.fill", Color(red: 0.3, green: 0.75, blue: 0.35), .land, n: 4, size: 20, label: "Cooksonia")],
      [.add("ant.fill", Color(red: 0.55, green: 0.35, blue: 0.25), .land, n: 1, size: 22, label: "millipede")],
      [.add("fish.fill", Color(red: 0.45, green: 0.7, blue: 0.6), .sea, n: 5, size: 30, label: "Age of Fishes")],
      [.show(.footprints)],
      [.env(.green(0.7)), .thing(.tree, "first forests"), .thing(.tree), .thing(.tree)],
      [.show(.crawlOut)],
      [.kill(0.5)],
      [.add("lizard.fill", Color(red: 0.45, green: 0.6, blue: 0.35), .land, n: 2, size: 28, label: "tetrapods")],
      [.kill(0.4)],
      [.thing(.tree, "coal forests"), .thing(.tree), .thing(.tree), .add("ant.fill", Color(red: 0.4, green: 0.8, blue: 0.9), .sky, n: 1, size: 40, label: "Meganeura")],
      [.map(.assemble("Pangaea"))],
      [.add("ladybug.fill", Color(red: 0.9, green: 0.6, blue: 0.3), .sky, n: 3, size: 18, label: "winged insects")],
      [.show(.hatch), .add("lizard.fill", Color(red: 0.6, green: 0.65, blue: 0.4), .land, n: 1, size: 24, label: "Hylonomus")],
      [.show(.diverge), .add("lizard.fill", Color(red: 0.75, green: 0.5, blue: 0.4), .land, n: 1, size: 26, label: "synapsids"), .add("lizard.fill", Color(red: 0.4, green: 0.7, blue: 0.5), .land, n: 1, size: 26, label: "sauropsids")],
      [.env(.drought), .kill(0.3, things: true)],
      [.add("lizard.fill", Color(red: 0.8, green: 0.45, blue: 0.3), .land, n: 2, size: 38, label: "Dimetrodon")],
      [.thing(.volcano, "Siberian Traps"), .show(.eruption), .kill(0.9, things: true)],
    ],
    14: [
      [.add("lizard.fill", Color(red: 0.4, green: 0.55, blue: 0.85), .sea, n: 2, size: 40, label: "ichthyosaurs")],
      [.add("lizard.fill", Color(red: 0.85, green: 0.55, blue: 0.3), .land, n: 2, size: 32, label: "first dinosaurs")],
      [.add("bird.fill", Color(red: 0.7, green: 0.5, blue: 0.4), .sky, n: 2, size: 30, label: "pterosaurs")],
      [.add("hare.fill", Color(red: 0.7, green: 0.6, blue: 0.5), .land, n: 2, size: 14, label: "mammaliaforms")],
      [.map(.rift("Pangaea")), .thing(.volcano, "CAMP"), .show(.eruption)],
      [.kill(0.75)],
      [.add("lizard.fill", Color(red: 0.55, green: 0.65, blue: 0.45), .land, n: 1, size: 80, label: "Brachiosaurus"), .map(.rift("Atlantic"))],
      [.add("ant.fill", Color(red: 0.5, green: 0.3, blue: 0.2), .land, n: 5, size: 10, label: "ants")],
      [.show(.diverge), .add("hare.fill", Color(red: 0.75, green: 0.6, blue: 0.45), .land, n: 2, size: 16, label: "placentals & marsupials")],
      [.show(.morph("lizard.fill", "bird.fill")), .add("bird.fill", Color(red: 0.5, green: 0.6, blue: 0.75), .sky, n: 1, size: 26, label: "Archaeopteryx")],
      [.add("camera.macro", Color(red: 0.95, green: 0.5, blue: 0.7), .land, n: 4, size: 18, label: "flowers")],
      [.add("ladybug.fill", Color(red: 0.95, green: 0.8, blue: 0.2), .sky, n: 3, size: 14, label: "bees")],
      [.env(.green(1)), .add("camera.macro", Color(red: 0.95, green: 0.75, blue: 0.3), .land, n: 6, size: 16)],
      [.env(.grass)],
      [.add("lizard.fill", Color(red: 0.8, green: 0.3, blue: 0.25), .land, n: 1, size: 60, label: "T. rex"), .add("lizard.fill", Color(red: 0.45, green: 0.6, blue: 0.4), .land, n: 1, size: 50, label: "Triceratops")],
      [.thing(.volcano, "Deccan Traps"), .show(.eruption)],
      [.show(.impact), .kill(0.8)],
    ],
    15: [
      [.add("hare.fill", Color(red: 0.6, green: 0.45, blue: 0.35), .canopy, n: 1, size: 18, label: "Purgatorius"), .tree("primates")],
      [.add("hare.fill", Color(red: 0.7, green: 0.55, blue: 0.4), .land, n: 4, size: 24, label: "mammals"), .add("bird.fill", Color(red: 0.4, green: 0.6, blue: 0.8), .sky, n: 3, size: 20, label: "birds")],
      [.env(.warm), .show(.thermometer(true))],
      [.env(.night), .add("bird.fill", Color(white: 0.25), .sky, n: 3, size: 22, label: "bats")],
      [.add("fish.fill", Color(red: 0.4, green: 0.5, blue: 0.7), .sea, n: 1, size: 70, label: "whales"), .map(.collide("India"))],
      [.add("hare.fill", Color(red: 0.6, green: 0.4, blue: 0.3), .canopy, n: 2, size: 22, label: "anthropoids"), .tree("monkeys & apes")],
      [.env(.ice), .map(.iceCaps), .show(.thermometer(false))],
      [.tree("apes ⟷ Old World monkeys")],
      [.add("figure.stand", Color(red: 0.5, green: 0.38, blue: 0.28), .canopy, n: 1, size: 26, label: "Proconsul")],
      [.tree("gibbons")],
      [.tree("orangutans")],
      [.tree("gorillas")],
      [.env(.grass), .env(.drought)],
      [.tree("chimpanzees ⟷ humans")],
    ],
    16: [
      [.add("figure.stand", Color(red: 0.45, green: 0.32, blue: 0.22), .land, n: 1, size: 34, label: "Sahelanthropus"), .brain(360)],
      [.add("figure.stand", Color(red: 0.5, green: 0.36, blue: 0.25), .land, n: 1, size: 34, label: "Orrorin")],
      [.add("figure.stand", Color(red: 0.55, green: 0.4, blue: 0.28), .canopy, n: 1, size: 32, label: "Ardi"), .brain(350)],
      [.add("figure.walk", Color(red: 0.55, green: 0.4, blue: 0.3), .land, n: 1, size: 36, label: "anamensis"), .brain(380)],
      [.add("figure.walk", Color(red: 0.6, green: 0.45, blue: 0.32), .land, n: 2, size: 36, label: "Lucy"), .brain(450)],
      [.show(.footprints)],
      [.show(.strike("triangle.fill"))],
      [.map(.join("Panama"))],
      [.add("figure.walk", Color(red: 0.62, green: 0.46, blue: 0.33), .land, n: 1, size: 40, label: "Homo"), .brain(600)],
      [.add("figure.stand", Color(red: 0.45, green: 0.33, blue: 0.25), .land, n: 1, size: 44, label: "Paranthropus")],
      [.env(.ice), .show(.strike("diamond.fill"))],
      [.add("figure.walk", Color(red: 0.65, green: 0.48, blue: 0.35), .land, n: 2, size: 48, label: "H. erectus"), .brain(900)],
      [.map(.route(["eastAfrica", "levant", "georgia", "india", "java"], .orange)), .map(.route(["india", "china"], .orange))],
      [.show(.strike("drop.fill"))],
      [.env(.ice), .show(.thermometer(false))],
      [.show(.fire)],
      [.show(.bottleneck), .kill(0.5)],
      [.tree("Neanderthals & Denisovans"), .map(.spread("europe", 0.06, .purple, "Neanderthal ancestors"))],
      [.add("figure.walk", Color(red: 0.6, green: 0.45, blue: 0.35), .land, n: 2, size: 46, label: "heidelbergensis"), .brain(1200)],
      [.thing(.fossilBed, "Sima de los Huesos")],
      [.show(.fire), .add("flame.fill", .orange, .land, n: 1, size: 26, label: "cooking")],
      [.add("figure.stand", Color(red: 0.45, green: 0.35, blue: 0.3), .land, n: 1, size: 32, label: "H. naledi"), .brain(550)],
    ],
    17: [
      [.add("figure.walk", Color(red: 0.7, green: 0.5, blue: 0.38), .land, n: 2, size: 46, label: "Homo sapiens"), .brain(1350), .map(.dot("morocco", "Jebel Irhoud"))],
      [.show(.strike("seal.fill"))],
      [.add("figure.stand", Color(red: 0.55, green: 0.45, blue: 0.4), .land, n: 1, size: 48, label: "Neanderthal"), .show(.strike("triangle.fill"))],
      [.map(.route(["eastAfrica", "levant"], .orange))],
      [.add("tshirt.fill", Color(red: 0.6, green: 0.45, blue: 0.3), .land, n: 1, size: 22, label: "clothing")],
      [.show(.treasure)],
      [.env(.warm), .show(.thermometer(true))],
      [.thing(.painting("number"), "engraved ochre")],
      [.add("figure.stand", Color(red: 0.6, green: 0.45, blue: 0.35), .land, n: 1, size: 24, label: "H. floresiensis"), .map(.dot("flores", "Flores")), .map(.dot("philippines", "Luzon"))],
      [.thing(.volcano, "Toba"), .show(.eruption)],
      [.map(.route(["eastAfrica", "arabia", "india", "java", "australia"], .yellow)), .add("sailboat.fill", Color(red: 0.8, green: 0.65, blue: 0.45), .sea, n: 1, size: 30, label: "to Australia")],
      [.map(.route(["eastAfrica", "levant", "persia", "india", "china"], .orange)), .add("figure.walk", Color(red: 0.7, green: 0.5, blue: 0.38), .land, n: 3, size: 40, label: "out of Africa")],
      [.map(.route(["levant", "turkey", "france"], .orange))],
      [.thing(.painting("hare.fill"), "Sulawesi pig")],
      [.tree("Neanderthal + Denisovan genes"), .show(.diverge)],
      [.show(.strike("line.diagonal")), .add("bag.fill", Color(red: 0.55, green: 0.42, blue: 0.3), .land, n: 1, size: 20, label: "Upper Paleolithic")],
      [.add("hare.fill", Color(red: 0.45, green: 0.35, blue: 0.28), .land, n: 2, size: 56, label: "megafauna"), .kill(0.35)],
      [.map(.route(["levant", "europe", "britain"], .orange)), .map(.route(["persia", "siberia"], .orange))],
      [.kill(0.5), .add("music.note", Color(red: 0.95, green: 0.85, blue: 0.6), .sky, n: 3, size: 20, label: "bone flutes")],
      [.thing(.painting("hare.fill"), "Chauvet horses")],
      [.show(.morph("hare.fill", "pawprint.fill")), .add("pawprint.fill", Color(red: 0.75, green: 0.6, blue: 0.45), .land, n: 1, size: 22, label: "dog")],
      [.env(.ice), .map(.iceCaps), .map(.dot("beringia", "land bridge"))],
      [.show(.footprints), .map(.dot("newmexico", "White Sands"))],
      [.add("cup.and.saucer.fill", Color(red: 0.75, green: 0.5, blue: 0.35), .land, n: 1, size: 22, label: "pottery")],
      [.thing(.painting("tortoise.fill"), "Lascaux bull")],
      [.map(.route(["siberia", "beringia", "alaska", "newmexico", "mexico", "peru", "chile"], .yellow))],
      [.thing(.huts, "Natufian village"), .add("leaf.fill", Color(red: 0.85, green: 0.75, blue: 0.35), .land, n: 3, size: 16, label: "wild cereals")],
      [.env(.ice), .show(.thermometer(false))],
    ],
    18: [
      [.env(.warm), .show(.thermometer(true))],
      [.thing(.stoneCircle, "Göbekli Tepe")],
      [.thing(.field(Color(red: 0.9, green: 0.78, blue: 0.35)), "wheat & barley"), .map(.spread("mesopotamia", 0.05, .yellow, "Fertile Crescent"))],
      [.add("cloud.fill", .white, .land, n: 3, size: 20, label: "sheep & goats"), .add("hare.fill", Color(red: 0.55, green: 0.4, blue: 0.3), .land, n: 1, size: 30, label: "cattle")],
      [.thing(.walls, "Jericho"), .thing(.tower)],
      [.thing(.houses, "Çatalhöyük")],
      [.thing(.field(Color(red: 0.5, green: 0.8, blue: 0.4)), "rice & maize"), .map(.dot("yangtze", "rice")), .map(.dot("mexico", "maize")), .map(.dot("newguinea", "farming"))],
      [.thing(.canal, "irrigation")],
      [.show(.smelt(bronze))],
      [.show(.treasure)],
      [.thing(.ziggurat, "Uruk"), .thing(.houses), .map(.dot("mesopotamia", "Uruk"))],
      [.show(.plow)],
      [.show(.wheel)],
      [.show(.glyphs("𒀭𒈗𒆠𒂗𒄀", clay))],
      [.add("figure.walk", Color(red: 0.55, green: 0.4, blue: 0.3), .land, n: 1, size: 36, label: "Ötzi"), .env(.ice), .map(.dot("alps", "Ötzi"))],
    ],
    19: [
      [.show(.smelt(bronze)), .map(.route(["afghanistan", "mesopotamia", "egypt"], bronze)), .map(.route(["cornwall", "france", "greece", "turkey"], bronze))],
      [.show(.glyphs("𓀀𓂀𓃾𓆣𓋹", papyrus))],
      [.map(.spread("egypt", 0.04, .yellow, "Egypt")), .add("crown.fill", .yellow, .sky, n: 1, size: 26, label: "pharaoh")],
      [.map(.route(["steppe", "germany", "france", "britain"], .orange)), .thing(.stoneCircle, "Stonehenge")],
      [.map(.route(["nigeria", "eastAfrica", "southAfrica"], .orange)), .map(.route(["taiwan", "philippines", "newguinea"], .cyan))],
      [.thing(.houses, "Mohenjo-daro"), .map(.dot("indus", "Indus cities"))],
      [.thing(.pyramid, "Great Pyramid")],
      [.map(.spread("mesopotamia", 0.06, .red, "Akkad")), .add("crown.fill", .orange, .sky, n: 1, size: 26, label: "Sargon")],
      [.add("figure.equestrian.sports", Color(red: 0.55, green: 0.4, blue: 0.3), .land, n: 1, size: 40, label: "horse"), .env(.drought)],
      [.thing(.stele, "Ur-Nammu"), .show(.glyphs("𒀀𒈾𒂗", clay))],
      [.show(.wheel), .add("figure.equestrian.sports", Color(red: 0.6, green: 0.45, blue: 0.3), .land, n: 1, size: 40, label: "chariot")],
      [.show(.smelt(bronze)), .map(.dot("china", "Erlitou"))],
      [.show(.clock60)],
      [.thing(.stele, "Hammurabi"), .show(.glyphs("𒄩𒄠𒈬𒊏𒁉", stone))],
      [.show(.glyphs("王 日 月 雨 大", Color(red: 0.92, green: 0.88, blue: 0.75))), .map(.spread("china", 0.05, .red, "Shang"))],
      [.show(.smelt(iron))],
      [.map(.route(["newguinea", "vanuatu", "fiji", "samoa"], .cyan)), .add("sailboat.fill", Color(red: 0.8, green: 0.65, blue: 0.45), .sea, n: 1, size: 28, label: "Lapita canoe")],
      [.thing(.head, "Olmec head"), .map(.dot("mexico", "Olmec"))],
      [.show(.collapse), .kill(0.5, things: true), .add("sailboat.fill", Color(red: 0.4, green: 0.35, blue: 0.3), .sea, n: 2, size: 26, label: "Sea Peoples")],
    ],
    20: [
      [.show(.smelt(iron))],
      [.show(.glyphs("𐤀𐤁𐤂𐤃𐤄𐤅", papyrus)), .add("sailboat.fill", Color(red: 0.6, green: 0.3, blue: 0.5), .sea, n: 1, size: 28, label: "Phoenicians")],
      [.map(.spread("china", 0.06, .orange, "Zhou"))],
      [.show(.smelt(iron)), .map(.dot("nigeria", "Nok"))],
      [.show(.glyphs("Α Β Γ Δ Ε", paper)), .map(.dot("greece", "Greek alphabet"))],
      [.show(.thinkers)],
      [.show(.runners)],
      [.thing(.temple, "Rome"), .map(.dot("rome", "Rome"))],
      [.show(.coins)],
      [.map(.spread("persia", 0.09, .purple, "Persia")), .add("crown.fill", .purple, .sky, n: 1, size: 24, label: "Cyrus")],
      [.show(.ballots)],
      [.show(.smelt(iron))],
      [.map(.route(["greece", "turkey", "egypt", "persia", "indus"], .yellow))],
      [.map(.spread("india", 0.08, .orange, "Maurya")), .add("circle.dashed", .orange, .sky, n: 1, size: 26, label: "Ashoka's wheel")],
      [.thing(.greatWall, "Great Wall"), .map(.spread("china", 0.07, .red, "Qin"))],
      [.show(.glyphs("紙 書 漢", paper)), .map(.spread("china", 0.09, .red, "Han"))],
      [.map(.route(["china", "mongolia", "afghanistan", "persia", "levant", "rome"], .yellow))],
      [.map(.spread("france", 0.07, .red, "Rome"))],
      [.thing(.temple, "Augustus"), .add("crown.fill", .red, .sky, n: 1, size: 26, label: "Augustus")],
      [.show(.counter("~250 million people"))],
      [.map(.spread("levant", 0.08, .white, "Christianity"))],
      [.thing(.stepPyramid, "Maya"), .map(.dot("mesoamerica", "Maya"))],
      [.map(.spread("india", 0.07, .yellow, "Gupta"))],
      [.show(.collapse), .kill(0.4, things: true)],
    ],
    21: [
      [.show(.glyphs("० १ २ ३ ४", paper))],
      [.map(.plague("constantinople")), .show(.virus), .kill(0.3)],
      [.map(.spread("mecca", 0.12, .green, "Islam"))],
      [.show(.press), .map(.dot("china", "Tang"))],
      [.show(.glyphs("x² + 10x = 39", paper))],
      [.map(.route(["scandinavia", "britain", "iceland", "newfoundland"], .cyan)), .add("sailboat.fill", Color(red: 0.5, green: 0.35, blue: 0.25), .sea, n: 2, size: 30, label: "longships")],
      [.show(.fireworks)],
      [.map(.route(["tahiti", "hawaii"], .cyan)), .map(.route(["tahiti", "rapanui"], .cyan))],
      [.map(.route(["iceland", "newfoundland"], .cyan))],
      [.show(.press)],
      [.show(.compass)],
      [.map(.spread("mongolia", 0.16, .orange, "Mongol Empire")), .add("figure.equestrian.sports", Color(red: 0.55, green: 0.4, blue: 0.3), .land, n: 2, size: 40, label: "Mongols")],
      [.map(.route(["tahiti", "newzealand"], .cyan))],
      [.map(.plague("europe")), .show(.virus), .kill(0.4)],
      [.map(.route(["china", "java", "india", "eastAfricaCoast"], .yellow)), .add("sailboat.fill", Color(red: 0.75, green: 0.3, blue: 0.25), .sea, n: 1, size: 50, label: "treasure ship")],
      [.thing(.stepPyramid, "Tenochtitlan"), .map(.spread("mexico", 0.05, .orange, "Aztec")), .map(.spread("peru", 0.06, .yellow, "Inca"))],
      [.show(.press), .thing(.houses, "printing")],
      [.map(.route(["spain", "caribbean"], .yellow)), .add("sailboat.fill", Color(red: 0.6, green: 0.45, blue: 0.3), .sea, n: 3, size: 30, label: "Columbus")],
      [.map(.route(["spain", "westAfrica", "capeGoodHope", "eastAfricaCoast", "calicut"], .yellow))],
      [.map(.plague("mexico")), .map(.plague("peru")), .show(.virus)],
      [.map(.route(["westAfrica", "brazil"], .red)), .map(.route(["westAfrica", "caribbean"], .red)), .show(.counter("~12.5 million people enslaved"))],
      [.show(.glyphs("95 Theses", paper))],
      [.map(.route(["spain", "brazil", "straitMagellan", "philippines", "capeGoodHope", "spain"], .yellow))],
      [.show(.orbits)],
      [.show(.telescope)],
      [.show(.thinkers), .add("books.vertical.fill", Color(red: 0.7, green: 0.5, blue: 0.35), .land, n: 1, size: 26, label: "Enlightenment")],
      [.show(.apple)],
      [.show(.piston), .thing(.factory, "Newcomen engine")],
    ],
    22: [
      [.thing(.factory, "mills"), .thing(.factory), .env(.smog)],
      [.show(.piston), .add("book.fill", Color(red: 0.6, green: 0.45, blue: 0.3), .land, n: 1, size: 20, label: "Wealth of Nations")],
      [.show(.crowd)],
      [.thing(.powerLines, "telegraph"), .show(.network)],
      [.thing(.derrick, "oil well")],
      [.show(.lightsOn), .thing(.towers, "power station")],
      [.show(.airplane)],
      [.show(.spacetime)],
      [.thing(.factory, "Haber–Bosch"), .thing(.field(Color(red: 0.45, green: 0.8, blue: 0.35)), "fertilized fields")],
      [.show(.war), .kill(0.2)],
      [.show(.virus), .kill(0.25)],
      [.show(.counter("2,000,000,000 people"))],
      [.show(.penicillin)],
      [.show(.receding)],
      [.show(.war), .kill(0.3, things: true)],
      [.show(.mushroom)],
      [.show(.chip)],
      [.show(.dating)],
      [.show(.satellite)],
      [.thing(.field(Color(red: 0.5, green: 0.85, blue: 0.3)), "Green Revolution"), .thing(.towers)],
      [.show(.antenna)],
      [.show(.rocket), .show(.network)],
      [.show(.virusGone)],
      [.show(.browser)],
    ],
  ]

  /// Places on the world map, as (longitude, latitude).
  static let places: [String: (Double, Double)] = [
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
  ]

}

// MARK: - The state of a world at a moment

private func smoothstep(_ x: Double, _ a: Double, _ b: Double) -> Double { smooth(x, a, b) }

private func seeded(_ i: Int, _ salt: Int) -> Double {
  var z = UInt64(bitPattern: Int64(i &* 7919 &+ salt &* 104_729 &+ 777)) &+ 0x9E37_79B9_7F4A_7C15
  z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
  z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
  z ^= z >> 31
  return Double(z >> 11) / Double(1 << 53)
}

struct DioramaState {
  struct Actor {
    var symbol: String
    var color: Color
    var zone: Diorama.Zone
    var size: CGFloat
    var label: String?
    var seed: Int
    var born: Double
    var dying = 0.0
  }
  struct Placed {
    var thing: Diorama.Thing
    var label: String?
    var seed: Int
    var slot: Int
    var born: Double
    var dying = 0.0
  }
  struct Route { var points: [String]; var color: Color; var progress: Double; var current: Bool }
  struct Spread { var place: String; var radius: Double; var color: Color; var label: String; var progress: Double; var current: Bool }

  var actors: [Actor] = []
  var things: [Placed] = []
  var shows: [Diorama.Show] = []
  /// How far through the current event (0...1).
  var lu = 0.0
  var oxygen = 0.0, green = 0.0
  var ozone = 0.0, rust = 0.0, grass = 0.0, night = 0.0, smog = 0.0
  /// Just for the current event.
  var ice = 0.0, warm = 0.0, drought = 0.0
  var routes: [Route] = []
  var spreads: [Spread] = []
  var dots: [(String, String, Double)] = []
  var plagues: [(String, Double)] = []
  /// The geologic globe: how close the continents are (0 apart … 1 one supercontinent), and its name.
  var together = 0.3
  var supercontinent: String?
  var bombard: Double?
  var core = 0.0, iceCaps = 0.0
  var collide: (String, Double)?
  var join: (String, Double)?
  var branches: [(String, Double)] = []
  /// Where the globe should face (longitude) and how firmly (0 free spinning … 1 facing it).
  var focus: (lon: Double, weight: Double)?
  var brain = 0.0

  /// Builds chapter `i` up to event `k`, `lu` of the way through it.
  static func build(_ i: Int, _ k: Int, _ lu: Double) -> DioramaState {
    var st = DioramaState()
    st.lu = lu
    st.oxygen = i >= 12 ? 1 : 0.15
    st.green = i >= 14 ? 0.8 : i == 13 ? 0 : 0.5
    st.grass = i >= 16 ? 1 : 0
    st.night = i == 22 ? 1 : 0
    st.together = i == 13 ? 0.3 : i == 14 ? 1 : i == 15 ? 0.2 : 0.3
    if i == 14 { st.supercontinent = "Pangaea" }
    // While Pangaea gathers and breaks up, keep the Atlantic side in view.
    if i == 13 || i == 14 { st.focus = (-15, 1) }
    guard let events = Diorama.acts[i], !events.isEmpty else { return st }
    for j in 0...min(k, events.count - 1) {
      let current = j == k
      let born = current ? smooth(lu, 0.05, 0.55) : 1
      let bump = current ? smooth(lu, 0.05, 0.3) * (1 - smooth(lu, 0.75, 1)) : 0
      for (n, act) in events[j].enumerated() {
        switch act {
        case let .add(symbol, color, zone, count, size, label):
          for c in 0..<count {
            st.actors.append(Actor(symbol: symbol, color: color, zone: zone, size: size, label: c == 0 ? label : nil,
                                   seed: j * 1000 + n * 50 + c, born: current ? smooth(lu, 0.05 + 0.08 * Double(c), 0.45 + 0.08 * Double(c)) : 1))
          }
        case let .thing(thing, label):
          st.things.append(Placed(thing: thing, label: label, seed: j * 1000 + n, slot: st.things.count, born: born))
        case .show(let s):
          if current { st.shows.append(s) }
        case .env(let e):
          switch e {
          case .oxygen(let v): st.oxygen += (v - st.oxygen) * born
          case .ozone: st.ozone = born
          case .rust: st.rust = born
          case .green(let v): st.green += (v - st.green) * born
          case .grass: st.grass = max(st.grass, born)
          case .night: st.night = current ? bump : 0
          case .smog: st.smog = born
          case .ice: st.ice = bump
          case .warm: st.warm = bump
          case .drought: st.drought = bump
          }
        case let .kill(severity, things):
          let d = current ? smooth(lu, 0.2, 0.65) : 1
          for a in st.actors.indices where seeded(st.actors[a].seed, j) < severity && st.actors[a].seed / 1000 < j {
            st.actors[a].dying = max(st.actors[a].dying, d)
          }
          if things {
            for t in st.things.indices where seeded(st.things[t].seed, j + 7) < severity && st.things[t].seed / 1000 < j {
              st.things[t].dying = max(st.things[t].dying, d)
            }
          }
        case .map(let m):
          let prog = current ? smooth(lu, 0.05, 0.8) : 1
          switch m {
          case let .route(points, color): st.routes.append(Route(points: points, color: color, progress: prog, current: current))
          case let .spread(place, r, color, label): st.spreads.append(Spread(place: place, radius: r, color: color, label: label, progress: prog, current: current))
          case .plague(let place): if current { st.plagues.append((place, lu)) }
          case let .dot(place, label): st.dots.append((place, label, prog))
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

/// The world of chapter `chapter` at event `event`, `lu` of the way through it; `time` (seconds,
/// from the wall clock) keeps creatures moving while nothing is being scrolled.
struct DioramaView: View {
  let chapter: Int
  let event: Int
  let lu: Double

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
      Canvas { ctx, size in
        let st = DioramaState.build(chapter, event, lu)
        DioramaPainter(chapter: chapter, st: st, size: size, time: tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)).paint(ctx)
      }
    }
  }
}

private struct DioramaPainter {
  let chapter: Int
  let st: DioramaState
  let size: CGSize
  let time: Double
  var style: Diorama.Style { Diorama.style(chapter) }
  var w: CGFloat { size.width }
  var h: CGFloat { size.height }

  /// Where the ground (or the sea surface) is, as a share of the height.
  var groundY: CGFloat {
    switch style {
    case .microscope: return 0.9
    case .nature: return 0.56
    case .savanna: return 0.68
    case .town: return 0.62
    case .city: return 0.8
    }
  }
  /// Where the sea gives way to land (nature).
  var shore: CGFloat { chapter == 13 ? 0.5 : chapter == 14 ? 0.38 : 0.3 }

  func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }

  func paint(_ ctx: GraphicsContext) {
    background(ctx)
    for t in st.things { thing(ctx, t) }
    for a in st.actors { actor(ctx, a) }
    for s in st.shows { show(ctx, s) }
    overlays(ctx)
  }

  // MARK: Backgrounds

  func background(_ ctx: GraphicsContext) {
    let full = Path(CGRect(origin: .zero, size: size))
    switch style {
    case .microscope:
      let o = st.oxygen
      ctx.fill(full, with: .linearGradient(Gradient(colors: [Color(red: 0.35 - 0.25 * o, green: 0.35 + 0.1 * o, blue: 0.2 + 0.45 * o), Color(red: 0.1, green: 0.18 + 0.1 * o, blue: 0.15 + 0.3 * o)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
      // The sea floor.
      ctx.fill(Path(CGRect(x: 0, y: h * groundY, width: w, height: h * (1 - groundY))), with: .color(Color(red: 0.25, green: 0.22, blue: 0.18)))
      if st.rust > 0 {
        for b in 0..<4 {
          ctx.fill(Path(CGRect(x: 0, y: h * (groundY + 0.015 + 0.022 * CGFloat(b)), width: w, height: h * 0.01)), with: .color(Color(red: 0.7, green: 0.25, blue: 0.15).opacity(0.8 * st.rust)))
        }
        ctx.text("banded iron", at: p(0.9, 0.985), size: 9, color: .white.opacity(0.7), opacity: st.rust)
      }
      if st.ozone > 0 {
        var arc = Path()
        arc.addArc(center: p(0.5, 1.6), radius: h * 1.55, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
        ctx.stroke(arc, with: .color(Color(red: 0.6, green: 0.8, blue: 1).opacity(0.6 * st.ozone)), lineWidth: 6)
        ctx.text("ozone layer", at: p(0.5, 0.08), size: 10, color: .white.opacity(0.8), opacity: st.ozone)
      }
      // The microscope's round field of view.
      var vignette = ctx
      vignette.blendMode = .multiply
      vignette.fill(full, with: .radialGradient(Gradient(colors: [.white, .white, Color(white: 0.35)]), center: p(0.5, 0.5), startRadius: 0, endRadius: max(w, h) * 0.7))
    case .nature:
      let sky = st.night > 0 ? Color(red: 0.08, green: 0.1, blue: 0.25) : Color(red: 0.45, green: 0.65, blue: 0.9)
      ctx.fill(full, with: .linearGradient(Gradient(colors: [sky, Color(red: 0.75, green: 0.85, blue: 0.95)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * groundY)))
      if st.night > 0 { ctx.fill(full, with: .color(Color(red: 0.03, green: 0.04, blue: 0.12).opacity(0.75 * st.night))) }
      // Sea on the left, land on the right.
      ctx.fill(Path(CGRect(x: 0, y: h * groundY, width: w * shore, height: h * (1 - groundY))),
               with: .linearGradient(Gradient(colors: [Color(red: 0.15, green: 0.45, blue: 0.7), Color(red: 0.05, green: 0.15, blue: 0.35)]), startPoint: CGPoint(x: 0, y: h * groundY), endPoint: CGPoint(x: 0, y: h)))
      let land = Color(red: 0.55 - 0.25 * st.green, green: 0.45 + 0.15 * st.green, blue: 0.3 - 0.05 * st.green)
      var shoreline = Path()
      shoreline.move(to: p(shore - 0.04, 1))
      shoreline.addQuadCurve(to: p(shore + 0.03, groundY), control: p(shore - 0.02, groundY + 0.05))
      shoreline.addLine(to: p(1, groundY))
      shoreline.addLine(to: p(1, 1))
      shoreline.closeSubpath()
      ctx.fill(shoreline, with: .color(land))
      if st.grass > 0 { drawGrass(ctx, from: shore + 0.04, opacity: st.grass) }
    case .savanna:
      ctx.fill(full, with: .linearGradient(Gradient(colors: [Color(red: 0.95, green: 0.7, blue: 0.45), Color(red: 0.98, green: 0.88, blue: 0.65)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * groundY)))
      ctx.circle(p(0.2, 0.25), h * 0.08, Color(red: 1, green: 0.95, blue: 0.7))
      ctx.fill(Path(CGRect(x: 0, y: h * groundY, width: w, height: h * (1 - groundY))), with: .color(Color(red: 0.75, green: 0.6, blue: 0.3)))
      drawGrass(ctx, from: 0, opacity: 1)
      // An acacia, and a cave in the cliff at the right.
      ctx.fill(Path(CGRect(x: w * 0.3, y: h * (groundY - 0.18), width: 4, height: h * 0.18)), with: .color(Color(red: 0.35, green: 0.25, blue: 0.15)))
      ctx.fill(Path(ellipseIn: CGRect(x: w * 0.24, y: h * (groundY - 0.24), width: w * 0.13, height: h * 0.07)), with: .color(Color(red: 0.35, green: 0.45, blue: 0.2)))
      var cliff = Path()
      cliff.move(to: p(0.74, 1)); cliff.addLine(to: p(0.78, 0.25)); cliff.addLine(to: p(0.9, 0.18)); cliff.addLine(to: p(1, 0.2)); cliff.addLine(to: p(1, 1)); cliff.closeSubpath()
      ctx.fill(cliff, with: .color(Color(red: 0.55, green: 0.42, blue: 0.32)))
      ctx.fill(Path(roundedRect: CGRect(x: w * 0.8, y: h * 0.32, width: w * 0.17, height: h * (groundY - 0.32)), cornerRadius: w * 0.07), with: .color(Color(red: 0.25, green: 0.17, blue: 0.12)))
    case .town:
      ctx.fill(full, with: .linearGradient(Gradient(colors: [Color(red: 0.5, green: 0.7, blue: 0.92), Color(red: 0.85, green: 0.88, blue: 0.9)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * groundY)))
      ctx.fill(Path(CGRect(x: 0, y: h * groundY, width: w, height: h * (1 - groundY))), with: .color(Color(red: 0.6, green: 0.62, blue: 0.35)))
      // A river along the bottom, for boats.
      ctx.fill(Path(CGRect(x: 0, y: h * 0.86, width: w, height: h * 0.1)), with: .color(Color(red: 0.25, green: 0.5, blue: 0.75)))
    case .city:
      ctx.fill(full, with: .linearGradient(Gradient(colors: [Color(red: 0.03, green: 0.04, blue: 0.12), Color(red: 0.12, green: 0.12, blue: 0.3)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * groundY)))
      for s in 0..<40 { ctx.circle(p(CGFloat(seeded(s, 3)), CGFloat(seeded(s, 4)) * 0.5), 0.8, .white.opacity(0.5)) }
      ctx.circle(p(0.85, 0.15), h * 0.05, Color(white: 0.9))
      ctx.fill(Path(CGRect(x: 0, y: h * groundY, width: w, height: h * (1 - groundY))), with: .color(Color(white: 0.12)))
      if st.smog > 0 { ctx.fill(full, with: .color(Color(red: 0.4, green: 0.35, blue: 0.3).opacity(0.25 * st.smog))) }
    }
  }

  func drawGrass(_ ctx: GraphicsContext, from x0: CGFloat, opacity: Double) {
    for g in 0..<70 {
      let x = x0 + (1 - x0) * CGFloat(seeded(g, 9))
      var blade = Path()
      blade.move(to: p(x, groundY + 0.01))
      blade.addLine(to: CGPoint(x: x * w + 3 * sin(time + Double(g)), y: h * (groundY - 0.03 - 0.02 * CGFloat(seeded(g, 10)))))
      ctx.stroke(blade, with: .color(Color(red: 0.55, green: 0.6, blue: 0.25).opacity(opacity)), lineWidth: 1.5)
    }
  }

  // MARK: Actors

  func position(_ a: DioramaState.Actor) -> (CGPoint, Bool) {
    let r1 = CGFloat(seeded(a.seed, 1)), r2 = CGFloat(seeded(a.seed, 2))
    let phase = seeded(a.seed, 3) * 6.28
    let t = time * (0.15 + 0.2 * seeded(a.seed, 4)) + phase
    switch a.zone {
    case .cell:
      return (p(0.1 + 0.8 * r1 + 0.04 * CGFloat(sin(t)), 0.15 + 0.6 * r2 + 0.04 * CGFloat(cos(t * 1.3))), false)
    case .sea:
      let range = style == .nature ? shore - 0.1 : 1
      let x = 0.05 + range * (0.5 + 0.45 * CGFloat(sin(t)) * (0.5 + 0.5 * r1))
      let y = style == .town ? 0.91 : groundY + 0.08 + (0.85 - groundY) * r2
      return (p(x, y), cos(t) < 0)
    case .floor:
      let range = style == .nature ? shore - 0.08 : 0.9
      return (p(0.04 + range * (r1 + 0.03 * CGFloat(sin(t * 0.5))), style == .microscope ? groundY + 0.03 : 0.94), cos(t * 0.5) < 0)
    case .land:
      let lo = style == .nature ? shore + 0.06 : 0.05
      let hi: CGFloat = style == .savanna ? 0.72 : 0.95
      let x = lo + (hi - lo) * (0.5 + 0.5 * CGFloat(sin(t * 0.6)) * (0.4 + 0.6 * r1) * (r1 > 0.5 ? 1 : -1))
      return (CGPoint(x: x * w, y: h * groundY + 2 - a.size / 2 + 8 * r2), cos(t * 0.6) * (r1 > 0.5 ? 1 : -1) < 0)
    case .sky:
      return (p(0.1 + 0.8 * (0.5 + 0.45 * CGFloat(sin(t * 0.8 + r1 * 6))), 0.1 + 0.25 * r2 + 0.03 * CGFloat(sin(t * 3))), cos(t * 0.8 + r1 * 6) < 0)
    case .canopy:
      return (CGPoint(x: w * (0.32 + 0.04 * CGFloat(sin(t))), y: h * (groundY - 0.22)), false)
    }
  }

  func actor(_ ctx: GraphicsContext, _ a: DioramaState.Actor) {
    guard a.born > 0.01 else { return }
    var (pt, flip) = position(a)
    // Walking or swimming in from the edge as it arrives.
    if a.born < 1 {
      let from: CGPoint
      switch a.zone {
      case .sky: from = CGPoint(x: -40, y: pt.y - 30)
      case .sea: from = CGPoint(x: -40, y: pt.y)
      case .cell, .canopy: from = pt
      default: from = CGPoint(x: w + 40, y: pt.y)
      }
      pt = CGPoint(x: from.x + (pt.x - from.x) * a.born, y: from.y + (pt.y - from.y) * a.born)
      flip = a.zone == .land || a.zone == .floor
    }
    let dyingAngle = a.dying * .pi / 2
    let drop = CGFloat(a.dying) * a.size * 0.4
    let scale = a.zone == .cell || a.zone == .canopy ? a.born : 1
    ctx.symbol(a.symbol, a.color, at: CGPoint(x: pt.x, y: pt.y + drop), size: a.size * CGFloat(scale), flip: flip, angle: dyingAngle,
               opacity: (a.zone == .cell ? 1 : min(1, a.born * 2)) * (1 - 0.85 * a.dying))
    if let l = a.label, a.dying < 0.5 {
      ctx.text(l, at: CGPoint(x: pt.x, y: pt.y - a.size / 2 - 7), size: 9, color: .white, opacity: a.born * (1 - 2 * a.dying) * 0.9)
    }
  }

  // MARK: Things

  func slotX(_ t: DioramaState.Placed) -> CGFloat {
    switch style {
    case .microscope, .nature: return 0.12 + CGFloat(t.slot % 8) * 0.105 + 0.03 * CGFloat(seeded(t.seed, 5))
    case .savanna: return 0.08 + CGFloat(t.slot % 6) * 0.1
    default: return 0.08 + CGFloat(t.slot % 7) * 0.13 + 0.02 * CGFloat(seeded(t.seed, 5))
    }
  }

  func thing(_ ctx: GraphicsContext, _ t: DioramaState.Placed) {
    guard t.born > 0.01 else { return }
    var c = ctx
    c.opacity *= (1 - 0.8 * t.dying)
    let g = groundY * h
    let b = CGFloat(t.born)
    var x = slotX(t) * w
    var labelY = g - 8
    switch t.thing {
    case .stromatolite:
      x = w * (0.1 + 0.18 * CGFloat(t.slot % 5))
      for layer in 0..<5 {
        let lr = (40 - CGFloat(layer) * 6) * b
        c.fill(Path(ellipseIn: CGRect(x: x - lr, y: g - CGFloat(layer + 1) * 7 * b, width: 2 * lr, height: 14)),
               with: .color(Color(red: 0.5 + 0.06 * CGFloat(layer), green: 0.42, blue: 0.3)))
      }
      labelY = g - 44
    case .crystal:
      let cpt = p(0.75, 0.45)
      var d = Path()
      d.move(to: CGPoint(x: cpt.x, y: cpt.y - 30 * b)); d.addLine(to: CGPoint(x: cpt.x + 14 * b, y: cpt.y))
      d.addLine(to: CGPoint(x: cpt.x, y: cpt.y + 30 * b)); d.addLine(to: CGPoint(x: cpt.x - 14 * b, y: cpt.y)); d.closeSubpath()
      c.fill(d, with: .color(Color(red: 0.85, green: 0.55, blue: 0.45).opacity(0.85)))
      c.circle(cpt, 2.5 * b, .black)
      x = cpt.x; labelY = cpt.y - 40
    case .sponge:
      var v = Path()
      v.move(to: CGPoint(x: x - 10, y: g)); v.addLine(to: CGPoint(x: x - 16, y: g - 40 * b)); v.addLine(to: CGPoint(x: x + 16, y: g - 40 * b)); v.addLine(to: CGPoint(x: x + 10, y: g)); v.closeSubpath()
      c.fill(v, with: .color(Color(red: 0.9, green: 0.75, blue: 0.4)))
      labelY = g - 48
    case .dickinsonia:
      let r = CGRect(x: x - 26 * b, y: g - 6, width: 52 * b, height: 22 * b)
      c.fill(Path(ellipseIn: r), with: .color(Color(red: 0.8, green: 0.6, blue: 0.5)))
      for rib in 0..<9 { c.fill(Path(CGRect(x: r.minX + CGFloat(rib) * r.width / 9 + 2, y: r.minY + 3, width: 1, height: r.height - 6)), with: .color(.black.opacity(0.3))) }
      labelY = g - 14
    case .cloudina:
      for k in 0..<4 {
        var cone = Path()
        let y0 = g - CGFloat(k) * 9 * b
        cone.move(to: CGPoint(x: x - 8, y: y0 - 9 * b)); cone.addLine(to: CGPoint(x: x + 8, y: y0 - 9 * b)); cone.addLine(to: CGPoint(x: x, y: y0)); cone.closeSubpath()
        c.fill(cone, with: .color(Color(white: 0.85)))
      }
      labelY = g - 44
    case .hyphae:
      for k in 0..<8 {
        var th = Path()
        let start = p(0.6, 0.5)
        th.move(to: start)
        let a = Double(k) * 0.8
        th.addQuadCurve(to: CGPoint(x: start.x + 90 * b * CGFloat(cos(a)), y: start.y + 60 * b * CGFloat(sin(a))),
                        control: CGPoint(x: start.x + 40 * CGFloat(cos(a + 0.5)), y: start.y + 30 * CGFloat(sin(a + 0.5))))
        c.stroke(th, with: .color(Color(white: 0.95).opacity(0.8)), lineWidth: 1.5)
      }
      x = w * 0.6; labelY = h * 0.5 - 40
    case .fossilBed:
      c.fill(Path(CGRect(x: 0, y: h - 14, width: w, height: 14)), with: .color(Color(red: 0.45, green: 0.4, blue: 0.35).opacity(b)))
      for k in 0..<10 { c.symbol("fossil.shell.fill", Color(white: 0.85), at: CGPoint(x: w * (0.05 + 0.1 * CGFloat(k)), y: h - 7), size: 10, opacity: b) }
      x = w * 0.5; labelY = h - 22
    case .tree:
      let tx = w * (shore + 0.08 + CGFloat(t.slot % 6) * (0.9 - shore) / 6)
      let th = 70 * b
      c.fill(Path(CGRect(x: tx - 3, y: g - th, width: 6, height: th)), with: .color(Color(red: 0.4, green: 0.28, blue: 0.18)))
      c.circle(CGPoint(x: tx, y: g - th), 26 * b, Color(red: 0.15, green: 0.45, blue: 0.2))
      x = tx; labelY = g - th - 32
    case .volcano:
      let vx = w * (style == .nature ? 0.85 : 0.6)
      var cone = Path()
      cone.move(to: CGPoint(x: vx - 70, y: g)); cone.addLine(to: CGPoint(x: vx - 14, y: g - 70 * b)); cone.addLine(to: CGPoint(x: vx + 14, y: g - 70 * b)); cone.addLine(to: CGPoint(x: vx + 70, y: g)); cone.closeSubpath()
      c.fill(cone, with: .color(Color(red: 0.3, green: 0.22, blue: 0.2)))
      x = vx; labelY = g - 80 * b
    case .huts, .houses:
      let n = t.thing.isHouses ? 5 : 3
      for k in 0..<n {
        let hx = x + CGFloat(k - n / 2) * 18
        let hh = (t.thing.isHouses ? 18 : 12) * b
        c.fill(Path(CGRect(x: hx - 8, y: g - hh, width: 16, height: hh)), with: .color(Color(red: 0.8, green: 0.7, blue: 0.5)))
        if t.thing.isHouses {
          var roof = Path(); roof.move(to: CGPoint(x: hx - 10, y: g - hh)); roof.addLine(to: CGPoint(x: hx, y: g - hh - 8 * b)); roof.addLine(to: CGPoint(x: hx + 10, y: g - hh)); roof.closeSubpath()
          c.fill(roof, with: .color(Color(red: 0.6, green: 0.35, blue: 0.25)))
        } else {
          c.fill(Path(ellipseIn: CGRect(x: hx - 9, y: g - hh - 6, width: 18, height: 12)), with: .color(Color(red: 0.6, green: 0.5, blue: 0.3)))
        }
      }
      labelY = g - 34
    case .walls:
      let ww: CGFloat = 90, wh = 24 * b
      c.fill(Path(CGRect(x: x - ww / 2, y: g - wh, width: ww, height: wh)), with: .color(Color(red: 0.7, green: 0.62, blue: 0.5)))
      for k in 0..<6 { c.fill(Path(CGRect(x: x - ww / 2 + CGFloat(k) * 16, y: g - wh - 6, width: 9, height: 6)), with: .color(Color(red: 0.7, green: 0.62, blue: 0.5))) }
      labelY = g - wh - 14
    case .tower:
      c.fill(Path(CGRect(x: x - 10, y: g - 56 * b, width: 20, height: 56 * b)), with: .color(Color(red: 0.65, green: 0.58, blue: 0.46)))
      labelY = g - 64 * b
    case .ziggurat:
      for k in 0..<3 {
        let lw = (90 - CGFloat(k) * 26), lh: CGFloat = 16
        let level = min(1, max(0, b * 3 - CGFloat(k)))
        c.fill(Path(CGRect(x: x - lw / 2, y: g - CGFloat(k + 1) * lh, width: lw, height: lh)), with: .color(Color(red: 0.75, green: 0.6, blue: 0.4).opacity(level)))
      }
      labelY = g - 56
    case .pyramid, .stepPyramid:
      // Rises block row by block row.
      let rows = 10
      for r in 0..<rows where CGFloat(r) < b * CGFloat(rows) {
        let rw = 120 * (1 - CGFloat(r) / CGFloat(rows)), rh: CGFloat = 8
        c.fill(Path(CGRect(x: x - rw / 2, y: g - CGFloat(r + 1) * rh, width: rw, height: rh)),
               with: .color(t.thing.isStepPyramid ? Color(red: 0.7, green: 0.68, blue: 0.6) : Color(red: 0.88, green: 0.78, blue: 0.55)))
      }
      if !t.thing.isStepPyramid && b < 1 {
        c.symbol("figure.walk", Color(red: 0.3, green: 0.2, blue: 0.15), at: CGPoint(x: x + 70 - 30 * CGFloat(sin(time * 2)), y: g - 10), size: 18)
      }
      labelY = g - 92
    case .stoneCircle:
      for k in 0..<7 {
        let sx = x + CGFloat(k - 3) * 15
        let sh = 26 * min(1, max(0, b * 7 - CGFloat(k)))
        c.fill(Path(CGRect(x: sx - 4, y: g - sh, width: 8, height: sh)), with: .color(Color(white: 0.6)))
        if k % 2 == 0 && sh > 20 { c.fill(Path(CGRect(x: sx - 6, y: g - sh - 4, width: 22, height: 5)), with: .color(Color(white: 0.55))) }
      }
      labelY = g - 40
    case .temple:
      c.fill(Path(CGRect(x: x - 40, y: g - 6, width: 80, height: 6)), with: .color(Color(white: 0.92)))
      for k in 0..<6 where CGFloat(k) < b * 6 { c.fill(Path(CGRect(x: x - 34 + CGFloat(k) * 13, y: g - 40, width: 6, height: 34)), with: .color(Color(white: 0.92))) }
      if b > 0.9 {
        var ped = Path(); ped.move(to: CGPoint(x: x - 42, y: g - 40)); ped.addLine(to: CGPoint(x: x, y: g - 56)); ped.addLine(to: CGPoint(x: x + 42, y: g - 40)); ped.closeSubpath()
        c.fill(ped, with: .color(Color(white: 0.92)))
      }
      labelY = g - 64
    case .head:
      c.circle(CGPoint(x: x, y: g - 22 * b), 22 * b, Color(white: 0.45))
      c.fill(Path(CGRect(x: x - 12, y: g - 26 * b, width: 8, height: 3)), with: .color(.black.opacity(0.5)))
      c.fill(Path(CGRect(x: x + 4, y: g - 26 * b, width: 8, height: 3)), with: .color(.black.opacity(0.5)))
      labelY = g - 52
    case .greatWall:
      var wall = Path()
      wall.move(to: p(0.0, groundY - 0.12))
      for k in 1...10 where CGFloat(k) <= b * 10 { wall.addLine(to: p(CGFloat(k) * 0.1, groundY - 0.12 + (k % 2 == 0 ? -0.04 : 0.02))) }
      c.stroke(wall, with: .color(Color(red: 0.6, green: 0.55, blue: 0.45)), lineWidth: 6)
      x = w * 0.5; labelY = h * (groundY - 0.2)
    case .stele:
      c.fill(Path(roundedRect: CGRect(x: x - 10, y: g - 60 * b, width: 20, height: 60 * b), cornerRadius: 8), with: .color(Color(white: 0.25)))
      labelY = g - 68 * b
    case .field(let color):
      let fx = x - 60, fy = g + 6
      for r in 0..<4 {
        c.fill(Path(CGRect(x: fx, y: fy + CGFloat(r) * 7, width: 120 * b, height: 4)), with: .color(color))
      }
      labelY = g + 42
    case .canal:
      var canal = Path()
      canal.move(to: p(0.2, 0.86)); canal.addCurve(to: p(0.5, groundY + 0.02), control1: p(0.3, 0.75), control2: p(0.45, 0.72))
      c.stroke(canal.trimmedPath(from: 0, to: b), with: .color(Color(red: 0.3, green: 0.55, blue: 0.85)), lineWidth: 4)
      x = w * 0.35; labelY = h * 0.72
    case .factory:
      c.fill(Path(CGRect(x: x - 30, y: g - 30 * b, width: 60, height: 30 * b)), with: .color(Color(red: 0.35, green: 0.25, blue: 0.22)))
      for k in 0..<2 {
        let cx = x - 15 + CGFloat(k) * 26
        c.fill(Path(CGRect(x: cx - 4, y: g - 60 * b, width: 8, height: 30 * b)), with: .color(Color(red: 0.3, green: 0.22, blue: 0.2)))
        if b > 0.9 {
          for puff in 0..<4 {
            let ph = (time * 0.4 + Double(puff) / 4 + Double(k) * 0.3).truncatingRemainder(dividingBy: 1)
            c.circle(CGPoint(x: cx + CGFloat(ph) * 30, y: g - 64 - CGFloat(ph) * 50), 6 + 8 * CGFloat(ph), Color(white: 0.6).opacity(0.5 * (1 - ph)))
          }
        }
      }
      labelY = g - 70
    case .derrick:
      var d = Path()
      d.move(to: CGPoint(x: x - 18, y: g)); d.addLine(to: CGPoint(x: x, y: g - 70 * b)); d.addLine(to: CGPoint(x: x + 18, y: g))
      for k in 1..<5 { let yy = g - CGFloat(k) * 14 * b; d.move(to: CGPoint(x: x - 18 + CGFloat(k) * 3.6, y: yy)); d.addLine(to: CGPoint(x: x + 18 - CGFloat(k) * 3.6, y: yy)) }
      c.stroke(d, with: .color(Color(white: 0.7)), lineWidth: 2)
      labelY = g - 80
    case .towers:
      for k in 0..<4 {
        let tx = x + CGFloat(k - 2) * 22, th = (60 + 30 * CGFloat(seeded(t.seed + k, 6))) * b
        c.fill(Path(CGRect(x: tx - 9, y: g - th, width: 18, height: th)), with: .color(Color(white: 0.22)))
        for wy in stride(from: g - th + 6, to: g - 4, by: 8) where seeded(Int(wy) + k, t.seed) > 0.4 {
          c.fill(Path(CGRect(x: tx - 5, y: wy, width: 3, height: 3)), with: .color(Color.yellow.opacity(0.8)))
          c.fill(Path(CGRect(x: tx + 2, y: wy, width: 3, height: 3)), with: .color(Color.yellow.opacity(0.6)))
        }
      }
      labelY = g - 100
    case .powerLines:
      var wire = Path()
      for k in 0..<6 {
        let px = w * (0.05 + 0.18 * CGFloat(k))
        c.fill(Path(CGRect(x: px - 1.5, y: g - 50, width: 3, height: 50)), with: .color(Color(white: 0.5)))
        if k == 0 { wire.move(to: CGPoint(x: px, y: g - 48)) } else { wire.addQuadCurve(to: CGPoint(x: px, y: g - 48), control: CGPoint(x: px - w * 0.09, y: g - 38)) }
      }
      c.stroke(wire.trimmedPath(from: 0, to: b), with: .color(Color(white: 0.6)), lineWidth: 1)
      x = w * 0.5; labelY = g - 60
    case .painting(let sym):
      // On the cave wall, drawn stroke by stroke (revealed left to right).
      let center = p(0.885, 0.48 + 0.07 * CGFloat(t.slot % 2))
      var reveal = c
      reveal.clip(to: Path(CGRect(x: center.x - 30, y: center.y - 30, width: 60 * b, height: 60)))
      reveal.symbol(sym, Color(red: 0.75, green: 0.3, blue: 0.15), at: center, size: 38, opacity: 0.85)
      x = center.x; labelY = center.y - 30
    }
    if let l = t.label { c.text(l, at: CGPoint(x: x, y: labelY), size: 9, color: style == .city ? .white : .white, opacity: b) }
  }

  // MARK: Shows

  func show(_ ctx: GraphicsContext, _ s: Diorama.Show) {
    let u = st.lu
    let center = p(0.5, groundY * 0.55)
    let a = smooth(u, 0.05, 0.25) * (1 - smooth(u, 0.85, 1))
    switch s {
    case .impact:
      let fall = smooth(u, 0.05, 0.3)
      let from = p(1.05, -0.1), to = p(0.45, groundY)
      let pt = CGPoint(x: from.x + (to.x - from.x) * fall, y: from.y + (to.y - from.y) * fall)
      if fall < 1 {
        var trail = Path(); trail.move(to: from); trail.addLine(to: pt)
        ctx.stroke(trail, with: .color(.orange.opacity(0.7)), lineWidth: 4)
        ctx.circle(pt, 10, .orange)
      }
      let boom = smooth(u, 0.3, 0.7)
      if u > 0.3 {
        ctx.circle(to, CGFloat(boom) * w * 0.4, Color.orange.opacity(0.5 * (1 - boom)))
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.white.opacity(0.7 * smooth(u, 0.3, 0.32) * (1 - smooth(u, 0.32, 0.5)))))
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.2, green: 0.1, blue: 0.05).opacity(0.5 * smooth(u, 0.4, 0.8))))
      }
    case .eruption:
      let vx = w * (style == .nature ? 0.85 : 0.6), top = h * groundY - 70
      for k in 0..<14 {
        let ph = (u * 3 + Double(k) / 14).truncatingRemainder(dividingBy: 1)
        let ang = -Double.pi / 2 + (seeded(k, 11) - 0.5) * 1.2
        ctx.circle(CGPoint(x: vx + CGFloat(cos(ang) * ph * 90), y: top + CGFloat(sin(ang) * ph * 140 + ph * ph * 80)), 5, Color(red: 1, green: 0.4 + 0.3 * seeded(k, 12), blue: 0.1).opacity(a))
      }
      for k in 0..<6 { ctx.circle(CGPoint(x: vx + CGFloat(k * 16 - 40), y: top - 60 - CGFloat(k % 3) * 20), 26, Color(white: 0.3).opacity(0.6 * a)) }
      ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.red.opacity(0.15 * a)))
    case .divide:
      let c = p(0.5, 0.45), split = CGFloat(smooth(u, 0.2, 0.7)) * 26
      ctx.circle(CGPoint(x: c.x - split, y: c.y), 22, Color(red: 0.55, green: 0.85, blue: 0.6).opacity(a))
      ctx.circle(CGPoint(x: c.x + split, y: c.y), 22, Color(red: 0.55, green: 0.85, blue: 0.6).opacity(a))
      ctx.text("dividing", at: CGPoint(x: c.x, y: c.y - 36), size: 10, opacity: a)
    case .diverge:
      let c = p(0.5, 0.45), split = CGFloat(smooth(u, 0.2, 0.7)) * 70
      var tree = Path(); tree.move(to: CGPoint(x: c.x, y: c.y + 50)); tree.addLine(to: c)
      tree.move(to: c); tree.addLine(to: CGPoint(x: c.x - split, y: c.y - 40 * CGFloat(smooth(u, 0.2, 0.7))))
      tree.move(to: c); tree.addLine(to: CGPoint(x: c.x + split, y: c.y - 40 * CGFloat(smooth(u, 0.2, 0.7))))
      ctx.stroke(tree, with: .color(.white.opacity(0.8 * a)), lineWidth: 3)
    case .engulf(let inner):
      let c = p(0.5, 0.45)
      let swallow = CGFloat(smooth(u, 0.15, 0.6))
      ctx.circle(c, 46, Color(red: 0.95, green: 0.8, blue: 0.55).opacity(0.85 * a))
      ctx.circle(CGPoint(x: c.x - 8, y: c.y - 6), 14, Color(red: 0.6, green: 0.4, blue: 0.3).opacity(a))
      ctx.circle(CGPoint(x: c.x + 110 * (1 - swallow) + 16 * swallow, y: c.y + 14 * swallow), 12, inner.opacity(a))
      ctx.text(swallow > 0.9 ? "it stays, and becomes part of the cell" : "engulfing a smaller cell", at: CGPoint(x: c.x, y: c.y - 60), size: 10, opacity: a)
    case .bubbles(let color, let label):
      for k in 0..<24 {
        let ph = (u * 2 + seeded(k, 13)).truncatingRemainder(dividingBy: 1)
        ctx.circle(CGPoint(x: w * CGFloat(0.1 + 0.8 * seeded(k, 14)), y: h * groundY * CGFloat(1 - ph)), 3 + 3 * CGFloat(seeded(k, 15)), color.opacity(0.7 * a))
      }
      ctx.text(label, at: p(0.5, 0.12), size: 12, opacity: a)
    case .nitrogen:
      for k in 0..<8 {
        let pt = p(CGFloat(0.1 + 0.8 * seeded(k, 16)), CGFloat(0.1 + 0.3 * smooth(u, 0.1, 0.8) + 0.3 * seeded(k, 17)))
        ctx.circle(CGPoint(x: pt.x - 4, y: pt.y), 4, Color(red: 0.6, green: 0.6, blue: 1).opacity(a))
        ctx.circle(CGPoint(x: pt.x + 4, y: pt.y), 4, Color(red: 0.6, green: 0.6, blue: 1).opacity(a))
      }
      ctx.text("N₂ → NH₃", at: p(0.5, 0.12), size: 12, opacity: a)
    case .rays:
      for k in 0..<7 {
        var ray = Path(); ray.move(to: p(CGFloat(0.2 + 0.1 * Double(k)), 0)); ray.addLine(to: p(CGFloat(0.3 + 0.1 * Double(k)), groundY * CGFloat(smooth(u, 0.05, 0.5))))
        ctx.stroke(ray, with: .color(Color.yellow.opacity(0.5 * a)), lineWidth: 2)
      }
    case .glyphs(let text, let material):
      let r = CGRect(x: w * 0.3, y: h * 0.18, width: w * 0.4, height: h * 0.28)
      ctx.fill(Path(roundedRect: r, cornerRadius: 8), with: .color(material.opacity(a)))
      let chars = Array(text)
      let shown = Int(Double(chars.count) * smooth(u, 0.15, 0.75))
      ctx.text(String(chars.prefix(shown)), at: CGPoint(x: r.midX, y: r.midY), size: min(30, r.height * 0.35), color: Color(white: 0.15), weight: .medium, opacity: a)
      // The stylus (or pen) moving along.
      if shown < chars.count { ctx.symbol("pencil", Color(white: 0.2), at: CGPoint(x: r.minX + r.width * CGFloat(smooth(u, 0.15, 0.75)), y: r.midY - 20), size: 24, opacity: a) }
    case .strike(let result):
      let anvil = p(0.5, groundY - 0.02)
      let swing = abs(sin(u * 18))
      ctx.symbol("hammer.fill", Color(white: 0.75), at: CGPoint(x: anvil.x + 20, y: anvil.y - 20 - 20 * CGFloat(swing)), size: 30, angle: -0.6 + swing, opacity: a)
      ctx.fill(Path(ellipseIn: CGRect(x: anvil.x - 18, y: anvil.y - 6, width: 36, height: 12)), with: .color(Color(white: 0.5).opacity(a)))
      if swing < 0.2 { for k in 0..<6 { ctx.circle(CGPoint(x: anvil.x + CGFloat(cos(Double(k)) * 18), y: anvil.y - 10 - CGFloat(sin(Double(k)) * 10)), 2, Color.yellow.opacity(a)) } }
      ctx.symbol(result, Color(white: 0.55), at: CGPoint(x: anvil.x - 50, y: anvil.y - 6), size: 22 * CGFloat(smooth(u, 0.5, 0.8)), opacity: a)
    case .smelt(let metal):
      let f = p(0.5, groundY - 0.05)
      ctx.fill(Path(roundedRect: CGRect(x: f.x - 26, y: f.y - 30, width: 52, height: 40), cornerRadius: 10), with: .color(Color(red: 0.4, green: 0.3, blue: 0.25).opacity(a)))
      ctx.symbol("flame.fill", .orange, at: CGPoint(x: f.x, y: f.y - 44), size: 30 + 6 * CGFloat(sin(time * 8)), opacity: a)
      let glow = 1 - smooth(u, 0.5, 0.95)
      ctx.fill(Path(roundedRect: CGRect(x: f.x + 40, y: f.y, width: 40, height: 10), cornerRadius: 2),
               with: .color(Color(red: 1, green: 0.5 + 0.3 * glow, blue: 0.2).opacity(a * glow)))
      ctx.fill(Path(roundedRect: CGRect(x: f.x + 40, y: f.y, width: 40, height: 10), cornerRadius: 2), with: .color(metal.opacity(a * (1 - glow))))
    case .fire:
      let f = p(0.45, groundY)
      let grow = smooth(u, 0.05, 0.4)
      ctx.symbol("flame.fill", .orange, at: CGPoint(x: f.x, y: f.y - 18 * CGFloat(grow)), size: 40 * CGFloat(grow) + 4 * CGFloat(sin(time * 9)), opacity: a)
      ctx.circle(CGPoint(x: f.x, y: f.y - 10), 80 * CGFloat(grow), Color.orange.opacity(0.15 * a))
    case .footprints:
      let steps = Int(14 * smooth(u, 0.05, 0.8))
      for k in 0..<steps {
        let fx = w * (0.15 + 0.05 * CGFloat(k)), fy = h * (style == .microscope ? groundY + 0.04 : groundY + 0.06) + (k % 2 == 0 ? -4 : 4)
        ctx.fill(Path(ellipseIn: CGRect(x: fx, y: fy, width: 7, height: 4)), with: .color(.black.opacity(0.5 * a)))
      }
    case .crawlOut:
      let move = smooth(u, 0.1, 0.8)
      let from = p(shore - 0.12, groundY + 0.1), to = p(shore + 0.12, groundY - 0.02)
      ctx.symbol(move < 0.5 ? "fish.fill" : "lizard.fill", Color(red: 0.5, green: 0.6, blue: 0.4),
                 at: CGPoint(x: from.x + (to.x - from.x) * move, y: from.y + (to.y - from.y) * move), size: 36, flip: true, opacity: a)
      ctx.text("Tiktaalik", at: CGPoint(x: from.x + (to.x - from.x) * move, y: from.y + (to.y - from.y) * move - 28), size: 10, opacity: a)
    case .hatch:
      let e = p(0.65, groundY - 0.03)
      let crack = smooth(u, 0.2, 0.6)
      ctx.fill(Path(ellipseIn: CGRect(x: e.x - 12, y: e.y - 16, width: 24, height: 32)), with: .color(Color(white: 0.95).opacity(a * (1 - crack))))
      ctx.symbol("lizard.fill", Color(red: 0.6, green: 0.65, blue: 0.4), at: e, size: 26 * CGFloat(crack), opacity: a)
      ctx.text("an egg that survives on land", at: CGPoint(x: e.x, y: e.y - 30), size: 10, opacity: a)
    case .morph(let from, let to):
      let m = smooth(u, 0.2, 0.7)
      let c = p(0.55, groundY - 0.08)
      ctx.symbol(from, Color(red: 0.6, green: 0.55, blue: 0.4), at: c, size: 40, opacity: a * (1 - m))
      ctx.symbol(to, Color(red: 0.5, green: 0.6, blue: 0.75), at: c, size: 40, opacity: a * m)
    case .counter(let text):
      ctx.text(text, at: p(0.5, 0.3), size: 26 * CGFloat(0.8 + 0.2 * smooth(u, 0.05, 0.3)), color: .white, weight: .heavy, opacity: a)
    case .orbits:
      let sun = p(0.5, 0.38)
      ctx.circle(sun, 14, .yellow.opacity(a))
      for (k, r) in [40.0, 64, 90, 118].enumerated() {
        ctx.ring(sun, r, .white.opacity(0.3 * a), 1)
        let ang = time * (0.9 / (1 + Double(k))) + Double(k)
        ctx.circle(CGPoint(x: sun.x + CGFloat(cos(ang) * r), y: sun.y + CGFloat(sin(ang) * r)), k == 2 ? 5 : 4, (k == 2 ? Color.blue : .gray).opacity(a))
      }
      ctx.text("the Sun at the center", at: CGPoint(x: sun.x, y: sun.y + 132), size: 10, opacity: a)
    case .telescope:
      ctx.symbol("scope", .white, at: p(0.3, groundY - 0.06), size: 40, opacity: a)
      let j = p(0.65, 0.25)
      ctx.circle(j, 14, Color(red: 0.85, green: 0.7, blue: 0.5).opacity(a))
      for k in 0..<4 { ctx.circle(CGPoint(x: j.x + CGFloat(cos(time * (1.2 - 0.2 * Double(k)) + Double(k))) * CGFloat(26 + 10 * k), y: j.y), 2.5, .white.opacity(a)) }
      ctx.text("Jupiter's moons", at: CGPoint(x: j.x, y: j.y - 26), size: 10, opacity: a)
    case .apple:
      let tree = p(0.4, groundY - 0.2)
      ctx.circle(tree, 40, Color(red: 0.2, green: 0.5, blue: 0.25).opacity(a))
      let fall = smooth(u, 0.2, 0.5)
      ctx.circle(CGPoint(x: tree.x + 20, y: tree.y + 10 + CGFloat(fall) * (h * 0.2)), 5, Color.red.opacity(a))
      ctx.circle(p(0.75, 0.2), 10, Color(white: 0.85).opacity(a))
      ctx.ring(p(0.6, 0.3), 70, .white.opacity(0.3 * a), 1)
      ctx.text("F = G·m₁m₂/r²", at: p(0.7, 0.42), size: 12, opacity: a * smooth(u, 0.5, 0.7))
    case .spacetime:
      let c = p(0.5, 0.38)
      for row in -4...4 {
        var line = Path()
        for col in -10...10 {
          let x0 = CGFloat(col) * 18, y0 = CGFloat(row) * 12
          let d = hypot(x0, y0 * 1.6)
          let sag = 30 * CGFloat(smooth(u, 0.1, 0.6)) / (1 + d / 30)
          let pt = CGPoint(x: c.x + x0, y: c.y + y0 + sag)
          if col == -10 { line.move(to: pt) } else { line.addLine(to: pt) }
        }
        ctx.stroke(line, with: .color(.cyan.opacity(0.5 * a)), lineWidth: 1)
      }
      ctx.circle(CGPoint(x: c.x, y: c.y + 24 * CGFloat(smooth(u, 0.1, 0.6))), 10, .yellow.opacity(a))
    case .mushroom:
      let c = p(0.6, groundY)
      let rise = smooth(u, 0.05, 0.6)
      ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.8 * smooth(u, 0.03, 0.06) * (1 - smooth(u, 0.06, 0.25)))))
      ctx.fill(Path(CGRect(x: c.x - 10, y: c.y - 120 * CGFloat(rise), width: 20, height: 120 * CGFloat(rise))), with: .color(Color(white: 0.6).opacity(a)))
      ctx.circle(CGPoint(x: c.x, y: c.y - 130 * CGFloat(rise)), 50 * CGFloat(rise), Color(red: 0.8, green: 0.55, blue: 0.4).opacity(a))
    case .rocket:
      let launch = smooth(u, 0.1, 0.9)
      let moon = p(0.85, 0.12)
      ctx.circle(moon, 22, Color(white: 0.85).opacity(a))
      let r = CGPoint(x: w * (0.3 + 0.55 * CGFloat(launch)), y: h * groundY - (h * groundY - moon.y) * CGFloat(launch))
      ctx.symbol("airplane", .white, at: r, size: 26, angle: -0.6, opacity: a)
      ctx.circle(CGPoint(x: r.x - 14, y: r.y + 10), 6, Color.orange.opacity(a))
      if launch > 0.95 { ctx.text("“one small step”", at: CGPoint(x: moon.x, y: moon.y + 34), size: 10, opacity: a) }
    case .network:
      let nodes = (0..<7).map { k in p(0.12 + 0.12 * CGFloat(k), 0.2 + 0.18 * CGFloat(seeded(k, 20))) }
      var links = Path()
      for k in 1..<nodes.count where Double(k) < smooth(u, 0.05, 0.7) * Double(nodes.count) { links.move(to: nodes[k - 1]); links.addLine(to: nodes[k]) }
      ctx.stroke(links, with: .color(.cyan.opacity(0.7 * a)), lineWidth: 1.5)
      for n in nodes { ctx.circle(n, 4, .cyan.opacity(a)) }
      let pulse = (time * 0.5).truncatingRemainder(dividingBy: 1)
      let seg = Int(pulse * Double(nodes.count - 1))
      if seg + 1 < nodes.count {
        let f = pulse * Double(nodes.count - 1) - Double(seg)
        ctx.circle(CGPoint(x: nodes[seg].x + (nodes[seg + 1].x - nodes[seg].x) * f, y: nodes[seg].y + (nodes[seg + 1].y - nodes[seg].y) * f), 3, .white.opacity(a))
      }
    case .browser:
      let r = CGRect(x: w * 0.25, y: h * 0.12, width: w * 0.5, height: h * 0.4)
      ctx.fill(Path(roundedRect: r, cornerRadius: 6), with: .color(.white.opacity(a)))
      ctx.fill(Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: 14)), with: .color(Color(white: 0.85).opacity(a)))
      ctx.text("http://info.cern.ch", at: CGPoint(x: r.midX, y: r.minY + 7), size: 8, color: .black, weight: .regular, opacity: a)
      ctx.text("World Wide Web", at: CGPoint(x: r.midX, y: r.minY + 34), size: 14, color: .black, weight: .bold, opacity: a)
      for k in 0..<4 where Double(k) < smooth(u, 0.2, 0.8) * 4 {
        ctx.text(["What's out there?", "Help", "Software", "People"][k], at: CGPoint(x: r.midX, y: r.minY + 56 + CGFloat(k) * 16), size: 11, color: .blue, weight: .regular, opacity: a)
      }
    case .penicillin:
      let c = p(0.5, 0.4)
      ctx.ring(c, 80, .white.opacity(0.4 * a), 2)
      ctx.circle(c, 16, Color(red: 0.4, green: 0.7, blue: 0.4).opacity(a))
      let clear = smooth(u, 0.2, 0.8)
      for k in 0..<20 {
        let ang = Double(k) * 0.9, d = 30 + 45 * seeded(k, 21)
        let alive = d > 30 + 45 * clear
        ctx.circle(CGPoint(x: c.x + CGFloat(cos(ang) * d), y: c.y + CGFloat(sin(ang) * d)), 3, (alive ? Color.yellow : Color.gray).opacity(a * (alive ? 1 : 0.3)))
      }
      ctx.text("mold kills the bacteria around it", at: CGPoint(x: c.x, y: c.y - 92), size: 10, opacity: a)
    case .virusGone:
      ctx.symbol("allergens", .red, at: p(0.5, 0.35), size: 60, opacity: a)
      var x = Path(); x.move(to: p(0.42, 0.22)); x.addLine(to: p(0.58, 0.48)); x.move(to: p(0.58, 0.22)); x.addLine(to: p(0.42, 0.48))
      ctx.stroke(x.trimmedPath(from: 0, to: smooth(u, 0.3, 0.7)), with: .color(.white.opacity(a)), lineWidth: 6)
      ctx.text("smallpox: eradicated", at: p(0.5, 0.55), size: 12, opacity: a * smooth(u, 0.6, 0.8))
    case .satellite:
      let earth = p(0.5, 0.35)
      ctx.circle(earth, 34, Color(red: 0.3, green: 0.55, blue: 0.9).opacity(a))
      let ang = time * 1.5
      let sat = CGPoint(x: earth.x + CGFloat(cos(ang)) * 70, y: earth.y + CGFloat(sin(ang)) * 30)
      ctx.circle(sat, 4, .white.opacity(a))
      ctx.text("beep… beep…", at: CGPoint(x: sat.x, y: sat.y - 14), size: 9, opacity: a)
    case .lightsOn:
      let on = smooth(u, 0.1, 0.8)
      for k in 0..<60 where seeded(k, 22) < on {
        ctx.fill(Path(CGRect(x: w * CGFloat(seeded(k, 23)), y: h * (groundY - 0.25 * CGFloat(seeded(k, 24))), width: 3, height: 3)), with: .color(Color.yellow.opacity(a)))
      }
      ctx.symbol("lightbulb.fill", .yellow, at: p(0.5, 0.2), size: 36, opacity: a)
      ctx.symbol("phone.fill", .white, at: p(0.4, 0.22), size: 20, opacity: a)
    case .airplane:
      let fly = smooth(u, 0.05, 0.95)
      ctx.symbol("airplane", .white, at: p(-0.05 + 1.1 * CGFloat(fly), 0.3 - 0.1 * CGFloat(sin(fly * 3))), size: 34, opacity: a)
      ctx.text("12 seconds, 37 meters", at: p(0.5, 0.15), size: 11, opacity: a)
    case .piston:
      let c = p(0.5, groundY - 0.12)
      ctx.fill(Path(CGRect(x: c.x - 16, y: c.y - 30, width: 32, height: 60)), with: .color(Color(white: 0.4).opacity(a)))
      let stroke = CGFloat(sin(time * 4)) * 14
      ctx.fill(Path(CGRect(x: c.x - 12, y: c.y - 20 + stroke, width: 24, height: 10)), with: .color(Color(white: 0.75).opacity(a)))
      var beam = Path(); beam.move(to: CGPoint(x: c.x, y: c.y - 30)); beam.addLine(to: CGPoint(x: c.x + 60, y: c.y - 40 - stroke))
      ctx.stroke(beam, with: .color(Color(white: 0.6).opacity(a)), lineWidth: 4)
      for k in 0..<3 { ctx.circle(CGPoint(x: c.x - 20 - CGFloat(k) * 8, y: c.y - 40 - CGFloat(k) * 10), 6, .white.opacity(0.4 * a)) }
    case .crowd:
      for k in 0..<10 { ctx.symbol("figure.stand", Color(white: 0.85), at: p(0.2 + 0.06 * CGFloat(k), groundY - 0.03), size: 24, opacity: a) }
      ctx.symbol("flag.fill", .blue, at: p(0.5, groundY - 0.18), size: 34, opacity: a)
      ctx.symbol("crown.fill", .yellow, at: p(0.75, groundY - 0.25 + 0.2 * CGFloat(smooth(u, 0.4, 0.8))), size: 22, angle: smooth(u, 0.4, 0.8) * 2, opacity: a)
    case .ballots:
      let box = p(0.5, groundY - 0.04)
      ctx.fill(Path(CGRect(x: box.x - 22, y: box.y - 20, width: 44, height: 30)), with: .color(Color(red: 0.6, green: 0.45, blue: 0.3).opacity(a)))
      for k in 0..<6 {
        let ph = (u * 4 + Double(k) / 6).truncatingRemainder(dividingBy: 1)
        ctx.circle(CGPoint(x: box.x - 40 + CGFloat(k) * 16, y: box.y - 70 + CGFloat(ph) * 50), 4, Color(white: 0.95).opacity(a * (1 - ph)))
      }
      for k in 0..<6 { ctx.symbol("figure.stand", Color(white: 0.9), at: p(0.25 + 0.1 * CGFloat(k), groundY - 0.02), size: 22, opacity: a) }
    case .runners:
      for k in 0..<4 {
        let x = (u * 1.4 + Double(k) * 0.05).truncatingRemainder(dividingBy: 1.1)
        ctx.symbol("figure.run", Color(white: 0.95), at: p(CGFloat(x), groundY - 0.03), size: 28, opacity: a)
      }
    case .coins:
      for k in 0..<10 {
        let fall = smooth(u, 0.05 + 0.05 * Double(k), 0.3 + 0.05 * Double(k))
        ctx.symbol("circle.fill", Color(red: 0.9, green: 0.75, blue: 0.3), at: CGPoint(x: w * 0.5 + CGFloat(k % 3 - 1) * 10, y: h * 0.1 + (h * (groundY - 0.1) - CGFloat(k) * 5) * CGFloat(fall)), size: 16, opacity: a)
      }
    case .compass:
      let c = p(0.5, 0.38)
      ctx.ring(c, 40, .white.opacity(a), 3)
      let ang = 3 * (1 - smooth(u, 0.1, 0.7)) * sin(time * 3) - .pi / 2
      var needle = Path(); needle.move(to: c); needle.addLine(to: CGPoint(x: c.x + CGFloat(cos(ang)) * 34, y: c.y + CGFloat(sin(ang)) * 34))
      ctx.stroke(needle, with: .color(.red.opacity(a)), lineWidth: 3)
      ctx.text("N", at: CGPoint(x: c.x, y: c.y - 52), size: 12, opacity: a)
    case .fireworks:
      for k in 0..<5 {
        let ph = (u * 2 + Double(k) * 0.2).truncatingRemainder(dividingBy: 1)
        let c = p(0.2 + 0.15 * CGFloat(k), 0.25)
        for s in 0..<10 { let ang = Double(s) * 0.628; ctx.circle(CGPoint(x: c.x + CGFloat(cos(ang) * ph * 40), y: c.y + CGFloat(sin(ang) * ph * 40)), 2, [Color.red, .yellow, .orange][k % 3].opacity(a * (1 - ph))) }
      }
    case .press:
      // A wooden press: two posts, a beam with the screw, a platen that stamps down, and printed pages piling up.
      let wood = Color(red: 0.45, green: 0.32, blue: 0.2)
      let base = h * groundY, cx = w * 0.45
      for dx in [-50.0, 50.0] { ctx.fill(Path(CGRect(x: cx + CGFloat(dx) - 5, y: base - 120, width: 10, height: 120)), with: .color(wood.opacity(a))) }
      ctx.fill(Path(CGRect(x: cx - 60, y: base - 128, width: 120, height: 12)), with: .color(wood.opacity(a)))
      let down = CGFloat(abs(sin(u * 14)))
      ctx.fill(Path(CGRect(x: cx - 3, y: base - 116, width: 6, height: 30 + 22 * down)), with: .color(Color(white: 0.6).opacity(a)))
      ctx.fill(Path(CGRect(x: cx - 40, y: base - 86 + 22 * down, width: 80, height: 10)), with: .color(wood.opacity(a)))
      ctx.fill(Path(CGRect(x: cx - 45, y: base - 50, width: 90, height: 8)), with: .color(Color(white: 0.2).opacity(a)))
      ctx.fill(Path(CGRect(x: cx - 36, y: base - 56, width: 72, height: 6)), with: .color(Color(white: 0.95).opacity(a)))
      let pages = Int(10 * smooth(u, 0.1, 0.9))
      for k in 0..<pages {
        ctx.fill(Path(CGRect(x: cx + 80, y: base - 6 - CGFloat(k) * 3, width: 40, height: 3)), with: .color(Color(white: 0.95 - 0.03 * CGFloat(k % 2)).opacity(a)))
      }
      ctx.text("\(pages * 30) pages", at: CGPoint(x: cx + 100, y: base - 20 - CGFloat(pages) * 3), size: 9, opacity: a)
    case .thinkers:
      for k in 0..<3 {
        let c = p(0.3 + 0.2 * CGFloat(k), groundY - 0.04)
        ctx.symbol("figure.stand", Color(white: 0.9), at: c, size: 30, opacity: a)
        ctx.symbol("lightbulb.fill", .yellow, at: CGPoint(x: c.x, y: c.y - 34), size: 16 * CGFloat(smooth(u, 0.1 + 0.15 * Double(k), 0.3 + 0.15 * Double(k))), opacity: a)
      }
    case .antenna:
      ctx.symbol("antenna.radiowaves.left.and.right", .white, at: p(0.4, groundY - 0.1), size: 46, opacity: a)
      for k in 0..<30 { ctx.circle(p(CGFloat(seeded(k, 25)), CGFloat(seeded(k, 26)) * groundY * 0.6), 1.5, .white.opacity(0.5 * a * seeded(k + Int(time * 10), 27))) }
      ctx.text("a faint hiss from every direction: 2.725 K", at: p(0.5, 0.12), size: 11, opacity: a)
    case .chip:
      ctx.symbol("cpu", Color(red: 0.8, green: 0.8, blue: 0.6), at: p(0.5, 0.35), size: 60 * CGFloat(smooth(u, 0.05, 0.4)), opacity: a)
    case .dating:
      ctx.fill(Path(roundedRect: CGRect(x: w * 0.4, y: h * 0.25, width: w * 0.2, height: h * 0.15), cornerRadius: 10), with: .color(Color(white: 0.4).opacity(a)))
      ctx.text(String(format: "%.2f billion years", 4.55 * smooth(u, 0.1, 0.7)), at: p(0.5, 0.48), size: 14, opacity: a)
    case .receding:
      for k in 0..<8 {
        let ang = Double(k) * 0.785
        let d = 20 + 120 * smooth(u, 0.05, 0.9) * (0.5 + 0.5 * seeded(k, 28))
        ctx.symbol("hurricane", Color(red: 1, green: 0.6, blue: 0.5), at: CGPoint(x: w * 0.5 + CGFloat(cos(ang) * d), y: h * 0.35 + CGFloat(sin(ang) * d * 0.5)), size: 14, opacity: a)
      }
      ctx.text("every galaxy is moving away", at: p(0.5, 0.08), size: 11, opacity: a)
    case .clock60:
      let c = p(0.5, 0.36)
      ctx.ring(c, 44, .white.opacity(a), 2)
      for k in 0..<60 { let ang = Double(k) * .pi / 30; ctx.fill(Path(CGRect(x: c.x + CGFloat(cos(ang)) * 40, y: c.y + CGFloat(sin(ang)) * 40, width: 1.5, height: 1.5)), with: .color(.white.opacity(a))) }
      var hand = Path(); hand.move(to: c); hand.addLine(to: CGPoint(x: c.x + CGFloat(cos(u * 12 - .pi / 2)) * 36, y: c.y + CGFloat(sin(u * 12 - .pi / 2)) * 36))
      ctx.stroke(hand, with: .color(.white.opacity(a)), lineWidth: 2)
      ctx.text("60", at: CGPoint(x: c.x, y: c.y + 58), size: 14, opacity: a)
    case .plow:
      let x = w * CGFloat(0.15 + 0.6 * smooth(u, 0.05, 0.9))
      ctx.symbol("hare.fill", Color(red: 0.5, green: 0.38, blue: 0.28), at: CGPoint(x: x, y: h * groundY - 4), size: 30, flip: true, opacity: a)
      ctx.fill(Path(CGRect(x: w * 0.15, y: h * groundY + 10, width: x - w * 0.15, height: 3)), with: .color(Color(red: 0.4, green: 0.3, blue: 0.2).opacity(a)))
    case .wheel:
      let x = w * CGFloat(0.1 + 0.8 * smooth(u, 0.05, 0.95))
      let c = CGPoint(x: x, y: h * groundY - 10)
      ctx.ring(c, 10, Color(red: 0.5, green: 0.35, blue: 0.2).opacity(a), 3)
      let ang = -Double(x) / 10
      var spokes = Path()
      for k in 0..<4 { let s = ang + Double(k) * .pi / 4; spokes.move(to: CGPoint(x: c.x - CGFloat(cos(s)) * 10, y: c.y - CGFloat(sin(s)) * 10)); spokes.addLine(to: CGPoint(x: c.x + CGFloat(cos(s)) * 10, y: c.y + CGFloat(sin(s)) * 10)) }
      ctx.stroke(spokes, with: .color(Color(red: 0.5, green: 0.35, blue: 0.2).opacity(a)), lineWidth: 1.5)
      ctx.fill(Path(CGRect(x: x - 22, y: c.y - 20, width: 30, height: 10)), with: .color(Color(red: 0.6, green: 0.45, blue: 0.3).opacity(a)))
    case .treasure:
      for k in 0..<12 {
        let c = p(0.5 + 0.08 * CGFloat(cos(Double(k))), 0.4 + 0.06 * CGFloat(sin(Double(k) * 1.7)))
        ctx.symbol("sparkle", Color(red: 1, green: 0.85, blue: 0.3), at: c, size: 10 + 6 * CGFloat(abs(sin(time * 2 + Double(k)))), opacity: a)
      }
    case .zzz:
      for k in 0..<3 { ctx.text("z", at: p(0.6 + 0.04 * CGFloat(k), 0.35 - 0.06 * CGFloat(k) - 0.04 * CGFloat(sin(time + Double(k)))), size: 16 + 6 * CGFloat(k), opacity: a) }
      ctx.text("a billion quiet years", at: p(0.5, 0.15), size: 12, opacity: a)
    case .bottleneck:
      let left = Int(30 * (1 - smooth(u, 0.1, 0.7))) + 3
      for k in 0..<left { ctx.symbol("figure.stand", Color(white: 0.85), at: p(0.1 + 0.027 * CGFloat(k), 0.25), size: 14, opacity: a) }
      ctx.text("~1,300 breeding individuals?", at: p(0.5, 0.12), size: 11, opacity: a * smooth(u, 0.6, 0.8))
    case .collapse:
      ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.5, green: 0.25, blue: 0.1).opacity(0.3 * a)))
      for k in 0..<6 { ctx.symbol("flame.fill", .orange, at: p(0.1 + 0.15 * CGFloat(k), groundY - 0.05), size: 22 + 6 * CGFloat(sin(time * 7 + Double(k))), opacity: a) }
    case .thermometer(let up):
      let c = p(0.88, 0.3)
      ctx.fill(Path(roundedRect: CGRect(x: c.x - 5, y: c.y - 50, width: 10, height: 100), cornerRadius: 5), with: .color(.white.opacity(a)))
      let level = up ? 0.3 + 0.6 * smooth(u, 0.1, 0.7) : 0.8 - 0.6 * smooth(u, 0.1, 0.7)
      ctx.fill(Path(CGRect(x: c.x - 3, y: c.y + 48 - 96 * CGFloat(level), width: 6, height: 96 * CGFloat(level))), with: .color((up ? Color.red : .blue).opacity(a)))
    case .virus:
      for k in 0..<14 {
        ctx.symbol("allergens", Color(red: 0.9, green: 0.3, blue: 0.3), at: p(CGFloat(seeded(k, 30)) + 0.03 * CGFloat(sin(time + Double(k))), 0.1 + 0.4 * CGFloat(seeded(k, 31))), size: 14, opacity: a * 0.8)
      }
    case .war:
      for k in 0..<8 {
        let ph = (time * 0.7 + Double(k) * 0.37).truncatingRemainder(dividingBy: 1)
        ctx.circle(p(CGFloat(seeded(k, 32)), groundY - 0.05 * CGFloat(seeded(k, 33))), 20 * CGFloat(ph), Color.orange.opacity(a * (1 - ph)))
      }
      ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.2).opacity(0.3 * a)))
    }
  }

  // MARK: Overlays

  func overlays(_ ctx: GraphicsContext) {
    let full = Path(CGRect(origin: .zero, size: size))
    if st.ice > 0 {
      ctx.fill(full, with: .linearGradient(Gradient(colors: [Color(red: 0.88, green: 0.95, blue: 1).opacity(0.85 * st.ice), Color(red: 0.8, green: 0.9, blue: 1).opacity(0.4 * st.ice)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
      for k in 0..<20 { ctx.symbol("snowflake", .white, at: p(CGFloat(seeded(k, 40)), CGFloat((seeded(k, 41) + time * 0.05).truncatingRemainder(dividingBy: 1))), size: 10, opacity: st.ice) }
    }
    if st.warm > 0 { ctx.fill(full, with: .color(Color(red: 1, green: 0.4, blue: 0.1).opacity(0.25 * st.warm))) }
    if st.drought > 0 { ctx.fill(full, with: .color(Color(red: 0.85, green: 0.65, blue: 0.3).opacity(0.3 * st.drought))) }
  }
}

private extension Diorama.Thing {
  var isHouses: Bool { if case .houses = self { return true } else { return false } }
  var isStepPyramid: Bool { if case .stepPyramid = self { return true } else { return false } }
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
  /// Where the globe is facing, eased toward what it should face so it never jumps.
  @State private var camera = GlobeCamera()

  /// Today's coastlines as unit vectors.
  private static let present: [[SIMD3<Double>]] = WorldLand.polygons.map { $0.points.map { PaleoCoastlines.vector($0.0, $0.1) } }

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 20)) { tl in
      Canvas { ctx, size in
        let st = DioramaState.build(chapter, event, lu)
        let time = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
        draw(ctx, size, st, time)
      }
    }
    .background(Color(red: 0.03, green: 0.05, blue: 0.12))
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

  private func place(_ name: String) -> SIMD3<Double>? {
    Diorama.places[name].map { PaleoCoastlines.vector($0.0, $0.1) }
  }

  private static func lonLat(_ v: SIMD3<Double>) -> (Double, Double) {
    (atan2(v.y, v.x) * 180 / .pi, asin(max(-1, min(1, v.z))) * 180 / .pi)
  }

  /// What to face: the current event's place in the human era; the gathered land in deep time.
  private func focus(_ st: DioramaState, human: Bool, slices: (PaleoCoastlines.Slice, PaleoCoastlines.Slice, Double)?, known: Bool) -> (lon: Double, lat: Double, weight: Double)? {
    if let f = st.focus, f.lon == 80 { return (80, 20, f.weight) }
    let ramp = 1.0
    if human {
      if let route = st.routes.last(where: \.current) {
        let i = min(route.points.count - 1, Int(Double(route.points.count - 1) * route.progress + 0.5))
        if let v = place(route.points[i]) { let ll = Self.lonLat(v); return (ll.0, ll.1, ramp) }
      }
      if let sp = st.spreads.last(where: \.current), let v = place(sp.place) { let ll = Self.lonLat(v); return (ll.0, ll.1, ramp) }
      if let pl = st.plagues.last, let v = place(pl.0) { let ll = Self.lonLat(v); return (ll.0, ll.1, ramp) }
      if let dot = st.dots.last, let v = place(dot.0) { let ll = Self.lonLat(v); return (ll.0, ll.1, 0.6) }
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
    let slices = human ? nil : PaleoCoastlines.around(ma)
    let known = ma <= Double(PaleoCoastlines.oldest)

    let (lonDeg, latDeg) = camera.update(time: time, focus: focus(st, human: human, slices: slices, known: known).map { ($0.lon + 15 * sin(time * 0.25), $0.lat) })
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
    let land = Color(red: 0.5, green: 0.55, blue: 0.35)
    if human {
      ctx.fill(g.path(Self.present), with: .color(land))
    } else if slices != nil {
      // Sampled from the reconstructed land masks, blending between slices as time moves.
      let px = Int(r * 2)
      if let img = PaleoCoastlines.globeImage(ma: ma, view: g.view, east: g.east, north: g.north, size: px,
                                              color: (0.5, 0.55, 0.35), opacity: known ? 1 : 0.3) {
        ctx.draw(Image(decorative: img, scale: 1), in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
      }
    }

    // Ice, impacts, routes, empires, plagues, places.
    if st.iceCaps > 0 {
      for pole in [SIMD3<Double>(0, 0, 1), SIMD3<Double>(0, 0, -1)] {
        ctx.fill(g.cap(pole, (20 + 45 * st.iceCaps) * .pi / 180), with: .color(.white.opacity(0.75 * st.iceCaps)))
      }
    }
    if let b = st.bombard {
      for k in 0..<14 where seeded(k, 52) < b * 1.4 {
        let (pt, vis) = g.project(PaleoCoastlines.vector(seeded(k, 53) * 360 - 180, seeded(k, 54) * 120 - 60))
        if vis { ctx.circle(pt, 3 + 3 * CGFloat(seeded(k, 55)), .orange); ctx.ring(pt, 8, .orange.opacity(0.5), 1) }
      }
    }
    if let hit = st.collide {
      let (name, prog) = hit
      let (pt, vis) = g.project(PaleoCoastlines.vector(78, 14 - 12 * (1 - prog)))
      if vis { ctx.ring(pt, 10, .yellow.opacity(0.8), 2); ctx.text("\(name) meets Asia", at: CGPoint(x: pt.x, y: pt.y + 18), size: 9) }
    }
    for sp in st.spreads {
      guard let v = place(sp.place) else { continue }
      ctx.fill(g.cap(v, max(0.005, sp.radius * 2 * .pi * sp.progress)), with: .color(sp.color.opacity(sp.current ? 0.45 : 0.22)))
      let (pt, vis) = g.project(v)
      if vis && (sp.current || sp.progress >= 1) { ctx.text(sp.label, at: CGPoint(x: pt.x, y: pt.y - 10), size: 9, opacity: sp.current ? 1 : 0.6) }
    }
    for route in st.routes {
      let pts = route.points.compactMap(place)
      guard pts.count > 1 else { continue }
      let (path, tip) = g.line(pts, progress: route.progress)
      ctx.stroke(path, with: .color(route.color.opacity(route.current ? 1 : 0.4)),
                 style: StrokeStyle(lineWidth: route.current ? 2.5 : 1.5, lineCap: .round, dash: route.current ? [] : [3, 3]))
      if route.current, route.progress < 1, let tip { ctx.circle(tip, 4, route.color) }
    }
    for (name, label, prog) in st.dots {
      guard let v = place(name) else { continue }
      let (pt, vis) = g.project(v)
      guard vis else { continue }
      ctx.circle(pt, 3.5, Color.yellow.opacity(prog))
      ctx.text(label, at: CGPoint(x: pt.x, y: pt.y - 9), size: 8, opacity: prog)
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
      if !known {
        caption = "Before 1 billion years ago: not reconstructed"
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

/// The globe's view direction, eased over time toward what it should face (or spinning slowly when
/// there's nothing in particular), so changes of focus glide instead of jumping.
final class GlobeCamera {
  private var lon = 10.0, lat = 15.0
  private var last: Double?

  /// Moves toward `focus` (longitude, latitude) for the time since the last frame, and returns where it faces.
  func update(time: Double, focus: (Double, Double)?) -> (Double, Double) {
    let targetLat = focus.map { max(-35, min(45, $0.1)) } ?? 15
    guard let prev = last, time > prev - 1 else {
      // First frame: start facing the target.
      last = time
      if let f = focus { lon = f.0 }
      lat = targetLat
      return (lon, lat)
    }
    let dt = min(0.1, max(0, time - prev))
    last = time
    let ease = 1 - exp(-dt * 2)
    if let f = focus {
      var diff = (f.0 - lon).truncatingRemainder(dividingBy: 360)
      if diff > 180 { diff -= 360 } else if diff < -180 { diff += 360 }
      lon += diff * ease
    } else {
      lon -= 6 * dt  // the Earth turning west to east
    }
    lat += (targetLat - lat) * ease
    lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
    return (lon, lat)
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
        ctx.stroke(trunk, with: .color(.white.opacity(0.6)), lineWidth: 2)
        for (k, b) in st.branches.enumerated() {
          let y = size.height - 16 - CGFloat(k) * (size.height - 26) / 7
          var branch = Path()
          branch.move(to: CGPoint(x: trunkX, y: y))
          branch.addLine(to: CGPoint(x: trunkX + (size.width * 0.25) * CGFloat(b.1), y: y - 6))
          ctx.stroke(branch, with: .color(.green.opacity(0.9)), lineWidth: 2)
          ctx.draw(Text(b.0).font(.system(size: 10)).foregroundColor(.white.opacity(b.1)), at: CGPoint(x: trunkX + size.width * 0.27, y: y - 6), anchor: .leading)
        }
      } else {
        let cc = st.brain
        let maxCC = 1500.0
        let bar = CGRect(x: 12, y: size.height / 2 - 8, width: size.width - 24, height: 16)
        ctx.fill(Path(roundedRect: bar, cornerRadius: 8), with: .color(.white.opacity(0.12)))
        ctx.fill(Path(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * CGFloat(cc / maxCC), height: bar.height), cornerRadius: 8), with: .color(.pink))
        ctx.draw(Text("\(Int(cc)) cc").font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundColor(.white), at: CGPoint(x: size.width / 2, y: bar.minY - 18))
        ctx.draw(Text("chimp ~400 · modern human ~1,350").font(.system(size: 9)).foregroundColor(.white.opacity(0.5)), at: CGPoint(x: size.width / 2, y: bar.maxY + 14))
      }
    }
    .padding(6)
  }
}
