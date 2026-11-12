import Foundation

/// The history of everything before your recordings, as a list of events in order. Each event has
/// a representative time (seconds after the Big Bang for the first million years, otherwise years
/// before 2026) and gets the same stretch of the prologue's timeline. Ranges in `when` are as
/// written; `ago` picks a point in them that keeps the list in order.
struct CosmicEvent {
  enum Effect { case none, extinction(Double), ice, impact, flash }

  let when: String
  let text: String
  /// Years before 2026.
  let ago: Double
  /// Seconds after the Big Bang, for the earliest events (where `ago` can't tell them apart).
  var after: Double?
  /// Share of the timeline (1 = a normal event).
  var weight = 1.0
  var effect = Effect.none

  /// Seconds after the Big Bang.
  var t: Double { after ?? (CosmicPrologue.ageSeconds - ago * CosmicPrologue.yr) }
}

private let yr = 3.15576e7
private let now = 2026.0

private func E(_ when: String, _ ago: Double, _ text: String, weight: Double = 1, effect: CosmicEvent.Effect = .none) -> CosmicEvent {
  CosmicEvent(when: when, text: text, ago: ago, weight: weight, effect: effect)
}

/// Seconds after the Big Bang.
private func S(_ when: String, after: Double, _ text: String, weight: Double = 1) -> CosmicEvent {
  CosmicEvent(when: when, text: text, ago: CosmicPrologue.ageYears - after / yr, after: after, weight: weight)
}

/// A calendar year (negative = BCE).
private func Y(_ when: String, _ year: Double, _ text: String, weight: Double = 1, effect: CosmicEvent.Effect = .none) -> CosmicEvent {
  E(when, now - year, text, weight: weight, effect: effect)
}

enum CosmicHistory {
  /// Events by chapter (same order as `CosmicPrologue.chapters`, without the gap and the welcome card).
  static let chapters: [[CosmicEvent]] = [
    // The Big Bang
    [S("13.8 Ga", after: 0, "Big Bang (13.787 ± 0.020 billion years ago): space, time and energy begin expanding from a hot, dense state", weight: 3.6)],
    // The first second
    [S("10⁻⁴³ to 10⁻¹² s after", after: 1e-43, "The four fundamental forces separate as the universe cools", weight: 1.2),
     S("10⁻³⁶ to 10⁻³² s after", after: 1e-36, "Inflation: space swells by a factor of at least 10²⁶ in an instant; tiny ripples in it will grow into galaxies", weight: 1.2),
     S("First fraction of a second", after: 1e-11, "Matter beats antimatter: about 1 extra matter particle per billion pairs survives annihilation", weight: 1.2),
     S("~1 µs to 1 s after", after: 1e-6, "Quarks bind into protons and neutrons", weight: 2.4)],
    // Nucleosynthesis
    [S("~3 to 20 min after", after: 180, "The first atomic nuclei form: about 75% hydrogen and 25% helium by mass, a trace of lithium, and nothing heavier", weight: 4.5)],
    // Recombination
    [S("~50,000 yr after", after: 5e4 * yr, "Matter overtakes light as most of what the universe is made of", weight: 1.6),
     S("~380,000 yr after", after: 3.8e5 * yr, "The first atoms form as the universe cools to ~3,000 K. It turns transparent, and the light set free is still arriving today: the cosmic microwave background", weight: 3)],
    // Dark Ages
    [S("0.38 to ~100 Myr after", after: 4e5 * yr, "The Dark Ages: no stars yet. Dark matter (five times the ordinary kind) clumps, and gas falls in after it", weight: 3.6)],
    // First stars
    [S("~100 to 200 Myr after", after: 1e8 * yr, "The first stars: pure hydrogen and helium, tens to hundreds of times the Sun's mass, gone in a few million years. Their explosions make the first heavy elements", weight: 4.5)],
    // Reionization
    [S("~150 Myr to 1 Gyr after", after: 1.5e8 * yr, "Starlight strips the electrons back off the hydrogen between galaxies (reionization), finishing about a billion years in", weight: 2.6),
     S("~280 to 300 Myr after", after: 2.9e8 * yr, "The earliest galaxies seen so far, by the James Webb Space Telescope", weight: 1.6)],
    // Milky Way
    [E("~13 Ga", 13e9, "Oldest Milky Way stars form", weight: 2.2),
     E("~10 Ga", 10e9, "The Milky Way swallows a dwarf galaxy, Gaia-Enceladus: its last big merger", weight: 2.2)],
    // Stellar recycling
    [E("~13 to 4.6 Ga", 8e9, "Generations of stars forge the periodic table: exploding giants make oxygen, silicon and calcium; exploding white dwarfs most of the iron; red giants carbon and nitrogen; colliding neutron stars gold, platinum and uranium", weight: 3),
     E("~6 to 5 Ga", 5.5e9, "Dark energy takes over and the expansion starts speeding up (today: 68% dark energy, 27% dark matter, 5% ordinary matter)", weight: 1.6)],
    // The Sun
    [E("~4.6 Ga", 4.6e9, "A gas cloud, enriched by 9 billion years of earlier stars, collapses (perhaps nudged by a nearby supernova). The Sun is born in a cluster of thousands of stars", weight: 2.4),
     E("4.568 Ga", 4.568e9, "The oldest solid grains in the Solar System, still found in meteorites: its \"time zero\""),
     E("Within ~1 to 4 Myr", 4.566e9, "Jupiter's core forms, splitting the inner and outer Solar System", weight: 1.2),
     E("~4.55 to 4.5 Ga", 4.53e9, "The Sun starts steadily fusing hydrogen, about 30% dimmer than today")],
    // Earth and Moon
    [E("~4.55 to 4.5 Ga", 4.525e9, "Earth builds up from colliding rocks; its iron sinks to form the core within ~30 million years"),
     E("~4.51 to 4.45 Ga", 4.48e9, "Giant impact: Mars-sized Theia strikes proto-Earth and the debris disk forms the Moon; the day lasts a few hours and the Moon orbits a few Earth radii away (now 60)", effect: .impact),
     E("~4.5 to 4.4 Ga", 4.45e9, "The magma ocean cools into a first crust; volcanoes and impacts supply the first atmosphere"),
     E("4.40 Ga", 4.40e9, "Oldest known mineral: Jack Hills zircon, Western Australia"),
     E("~4.4 to 4.3 Ga", 4.35e9, "Oceans of liquid water (the oxygen in those zircons records it)")],
    // Microbial Earth
    [E("Before ~4.2 Ga", 4.25e9, "Life begins. Nobody knows how yet (leading ideas: self-copying RNA, hot springs on the sea floor)"),
     E("~4.2 Ga", 4.2e9, "LUCA, the last common ancestor of everything alive today: already a complete, working cell"),
     E("~4.1 Ga", 4.1e9, "Carbon that may have come from living things, sealed in a zircon crystal"),
     E("4.0 Ga", 4.0e9, "The oldest rocks still intact: the Acasta Gneiss, Canada"),
     E("~4.1 to 3.8 Ga", 3.95e9, "A late storm of asteroid impacts across the inner Solar System (if it happened: the evidence is from Moon rocks)", effect: .impact),
     E("~4.0 to 3.5 Ga", 3.75e9, "Life's first great split: bacteria and archaea"),
     E("~3.7 Ga", 3.7e9, "What may be mats of microbes, fossilized at Isua, Greenland"),
     E("3.48 Ga", 3.48e9, "The oldest fossils everyone accepts: layered microbial mats (stromatolites), Pilbara, Australia"),
     E("~3.5 to 3.4 Ga", 3.45e9, "Microbes live on sunlight: an early photosynthesis that releases no oxygen"),
     E("By ~3.2 Ga", 3.2e9, "Microbes learn to pull nitrogen out of the air"),
     E("~3.2 to 2.5 Ga", 3.0e9, "Plate tectonics gets going and continents grow; weathering rock starts soaking up CO₂, steadying the climate"),
     E("~3.0 to 2.7 Ga", 2.85e9, "Cyanobacteria invent oxygenic photosynthesis"),
     E("2.5 Ga", 2.5e9, "Archean eon ends; Proterozoic begins"),
     E("~2.43 to 2.1 Ga", 2.43e9, "The Great Oxidation: oxygen builds up in the air, and the iron dissolved in the oceans rusts out as banded rock"),
     E("~2.4 to 2.1 Ga", 2.4e9, "The planet freezes, perhaps the first Snowball Earth, as oxygen destroys the methane that kept it warm", effect: .ice),
     E("~2.4 to 2.0 Ga", 2.3e9, "Ozone layer forms, shielding the surface from ultraviolet light")],
    // Complex cells to the first animals
    [E("~2.0 to 1.6 Ga", 1.9e9, "Complex cells (eukaryotes): one microbe swallows a bacterium, which becomes the mitochondrion"),
     E("~1.8 Ga", 1.8e9, "Supercontinent Columbia (Nuna) assembles"),
     E("~1.8 to 0.8 Ga", 1.75e9, "The \"Boring Billion\": stable climate, low oxygen, slow evolutionary change"),
     E("~1.65 Ga", 1.65e9, "The oldest clear fossils of complex cells"),
     E("~1.5 Ga or earlier", 1.5e9, "A complex cell swallows a cyanobacterium, which becomes the chloroplast: algae, the start of the plants"),
     E("~1.1 Ga", 1.1e9, "Supercontinent Rodinia assembles (breaks up ~750 Ma)"),
     E("~1.05 Ga", 1.05e9, "Bangiomorpha, a red alga: the earliest clear evidence of sex, and of bodies made of several kinds of cell"),
     E("~1.0 Ga", 1.0e9, "What may be the earliest fossil fungi (Arctic Canada)"),
     E("~1.0 to 0.5 Ga", 0.95e9, "Earth's inner core may start to freeze solid about now, strengthening the magnetic field"),
     E("~800 to 650 Ma", 8.0e8, "The first animals, by the evidence of DNA; sponges are probably the earliest"),
     E("~800 to 540 Ma", 7.9e8, "Oxygen climbs toward modern levels and finally reaches the deep ocean"),
     E("717 to 635 Ma", 7.17e8, "Snowball Earth, twice (717–660 and ~650–635 Ma): ice may have reached the equator", effect: .ice),
     E("~575 to 539 Ma", 5.75e8, "The first large living things: the Ediacarans (Dickinsonia grew up to 1.4 m across)"),
     E("~560 to 550 Ma", 5.6e8, "The first animals with a front, a back and a gut: they leave trails and burrows"),
     E("~550 Ma", 5.5e8, "The first hard skeletons (Cloudina)")],
    // Paleozoic
    [E("538.8 Ma", 5.388e8, "Cambrian explosion begins: most animal phyla appear within ~20 to 25 Myr, with eyes, shells and predators"),
     E("~521 Ma", 5.21e8, "Trilobites appear"),
     E("~518 Ma", 5.18e8, "First vertebrates: jawless fish (Haikouichthys, Myllokunmingia; Chengjiang, China)"),
     E("~508 Ma", 5.08e8, "Burgess Shale fauna (British Columbia)"),
     E("~485 to 445 Ma", 4.85e8, "Sea life diversifies enormously: the Ordovician radiation"),
     E("~470 Ma", 4.7e8, "The first land plants, small and moss-like, living in partnership with fungi"),
     E("445 to 443 Ma", 4.45e8, "End-Ordovician mass extinction, ~85% of marine species (Big Five #1)", effect: .extinction(0.85)),
     E("~440 Ma", 4.4e8, "Fish with jaws"),
     E("~430 Ma", 4.3e8, "Plants with veins to carry water (Cooksonia): they can grow upward"),
     E("~428 Ma", 4.28e8, "Oldest known land animal: the millipede Pneumodesmus (Scotland)"),
     E("419 to 359 Ma", 4.19e8, "Devonian \"Age of Fishes\"; lobe-finned fish with lungs"),
     E("~395 Ma", 3.95e8, "Footprints that may be the first four-legged animal's (Zachełmie, Poland)"),
     E("~385 Ma", 3.85e8, "First forests (Archaeopteris; Cairo, New York fossil forest); roots weather rock and draw down CO₂"),
     E("~375 Ma", 3.75e8, "Tiktaalik, a \"fishapod\": a fish with a neck, lungs and limb-like fins"),
     E("~372 Ma", 3.72e8, "Late Devonian mass extinction (Big Five #2)", effect: .extinction(0.5)),
     E("~365 Ma", 3.65e8, "Animals with four limbs (Ichthyostega, Acanthostega); the first seed plants"),
     E("~359 Ma", 3.59e8, "Another extinction ends the Devonian", effect: .extinction(0.4)),
     E("359 to 299 Ma", 3.58e8, "Carboniferous coal forests; oxygen peaks at ~30 to 35%; Meganeura griffinflies reach ~70 cm wingspans"),
     E("~335 to 300 Ma", 3.35e8, "Supercontinent Pangaea assembles"),
     E("~325 Ma", 3.25e8, "Winged insects: the first flight on Earth"),
     E("~312 Ma", 3.12e8, "Eggs that survive on dry land (Hylonomus, the first amniote)"),
     E("~310 Ma", 3.10e8, "Those egg-layers split in two: the line to mammals, and the line to reptiles and birds"),
     E("~305 Ma", 3.05e8, "Carboniferous rainforest collapse"),
     E("299 to 252 Ma", 2.99e8, "Permian: our side of that split rules the land (sail-backed Dimetrodon and its successors)"),
     E("251.9 Ma", 2.519e8, "End-Permian \"Great Dying\": Siberian Traps volcanism kills ~80 to 90% of marine species and ~70% of land vertebrate species, the worst extinction ever (Big Five #3)", effect: .extinction(0.9))],
    // Mesozoic
    [E("~248 Ma", 2.48e8, "Ichthyosaurs: reptiles return to the sea"),
     E("~233 to 231 Ma", 2.32e8, "First definite dinosaurs (Eoraptor, Herrerasaurus; Argentina)"),
     E("~228 Ma", 2.28e8, "Pterosaurs: first flying vertebrates"),
     E("~225 to 205 Ma", 2.15e8, "The first near-mammals: small, furry, nocturnal (Morganucodon by ~205 Ma)"),
     E("~201 Ma", 2.015e8, "Pangaea starts to tear apart, with vast eruptions along the rift"),
     E("201.4 Ma", 2.014e8, "End-Triassic extinction, ~75% of species (Big Five #4); dinosaurs become dominant", effect: .extinction(0.75)),
     E("201 to 145 Ma", 2.0e8, "Jurassic: giant sauropods (Brachiosaurus, ~154 to 150 Ma); the Atlantic Ocean opens"),
     E("~170 to 140 Ma", 1.7e8, "Ants evolve: insect colonies that work as one"),
     E("~160 Ma", 1.6e8, "The mammals split into placentals and marsupials (dated from DNA)"),
     E("~150 Ma", 1.5e8, "Archaeopteryx: birds descend from feathered theropod dinosaurs"),
     E("~130 Ma", 1.3e8, "The first flowers appear, and evolve together with the insects that pollinate them"),
     E("~120 Ma", 1.2e8, "Bees evolve from wasps"),
     E("~100 Ma", 1.0e8, "Flowering plants dominate many land ecosystems"),
     E("~70 Ma", 7.0e7, "Grasses present (found in dinosaur dung, India)"),
     E("68 to 66 Ma", 6.8e7, "Tyrannosaurus rex, Triceratops"),
     E("~66.3 to 65.5 Ma", 6.63e7, "Deccan Traps flood-basalt eruptions, India"),
     E("66.04 Ma", 6.604e7, "A 10 km asteroid hits Chicxulub, Yucatán. Wildfires and years of darkness kill ~75% of species: every dinosaur except the birds, the pterosaurs, the great sea reptiles and the ammonites (Big Five #5)", weight: 1.5, effect: .extinction(0.8))],
    // Age of mammals to the apes
    [E("~66 to 65 Ma", 6.59e7, "Purgatorius, a primate relative, appears right at the boundary"),
     E("66 to 56 Ma", 6.4e7, "Mammals and birds radiate into the niches the dinosaurs left"),
     E("56 Ma", 5.6e7, "A sudden hot spell, 5 to 8 °C warmer (the Paleocene–Eocene Thermal Maximum); the first true primates"),
     E("~52 Ma", 5.2e7, "Bats: flight evolves for the fourth and last time"),
     E("~50 Ma", 5.0e7, "Whales begin evolving from land mammals (Pakicetus); India collides with Asia and the Himalaya starts rising"),
     E("~45 to 40 Ma", 4.5e7, "The ancestors of monkeys and apes"),
     E("34 Ma", 3.4e7, "Antarctica freezes over, and a long global cooling begins", effect: .ice),
     E("~30 to 25 Ma", 2.8e7, "Apes split from the Old World monkeys"),
     E("~20 Ma", 2.0e7, "Apes of many kinds spread across Africa and Eurasia (Proconsul among them)"),
     E("~20 to 17 Ma", 1.9e7, "Gibbons split from the great-ape line"),
     E("~16 to 13 Ma", 1.5e7, "Orangutans split"),
     E("~10 to 8 Ma", 9e6, "Gorillas split"),
     E("~8 to 6 Ma", 7.5e6, "Grasslands spread; East Africa dries out as the Rift Valley rises"),
     E("~7 to 6 Ma", 7.1e6, "Human and chimpanzee lineages split (DNA ~98.8% identical)")],
    // Hominins
    [E("~7 Ma", 7.0e6, "Sahelanthropus tchadensis (Chad): possibly bipedal, ~360 cc brain"),
     E("~6 Ma", 6.0e6, "Orrorin tugenensis (Kenya)"),
     E("5.8 to 4.4 Ma", 5.8e6, "Ardipithecus (\"Ardi\", 4.4 Ma)"),
     E("~4.2 Ma", 4.2e6, "Australopithecus anamensis"),
     E("3.9 to 2.9 Ma", 3.9e6, "Australopithecus afarensis: fully bipedal, 400 to 500 cc brain; \"Lucy\" dates to 3.2 Ma"),
     E("3.66 Ma", 3.66e6, "Laetoli footprints (Tanzania)"),
     E("3.3 Ma", 3.3e6, "Oldest stone tools (Lomekwi 3, Kenya), older than Homo: the Paleolithic begins"),
     E("~3 Ma", 3.0e6, "Isthmus of Panama closes, joining the Americas and rerouting ocean currents"),
     E("2.8 Ma", 2.8e6, "Earliest Homo (Ledi-Geraru jaw, Ethiopia)"),
     E("~2.7 to 1.2 Ma", 2.7e6, "Paranthropus, robust-jawed hominins, coexist with Homo"),
     E("2.6 Ma", 2.6e6, "Quaternary ice ages begin; Oldowan stone tools", effect: .ice),
     E("~2.0 to 1.9 Ma", 1.95e6, "Homo erectus: modern body proportions, 600 to 1,100 cc brain"),
     E("~1.8 Ma", 1.8e6, "H. erectus leaves Africa (Dmanisi, Georgia), later reaching Java and China"),
     E("1.76 Ma", 1.76e6, "Acheulean handaxes"),
     E("~1.2 to 0.8 Ma", 1.2e6, "The ice ages change rhythm: from every 41,000 years to every 100,000"),
     E("~1.0 Ma", 1.0e6, "Earliest evidence of controlled fire (Wonderwerk Cave, South Africa)"),
     E("~930 to 813 ka", 9.3e5, "Our ancestors may have dwindled to about 1,300 breeding adults (a 2023 study)"),
     E("~750 to 550 ka", 7.5e5, "Our lineage splits from the ancestors of Neanderthals and Denisovans"),
     E("~700 to 300 ka", 7.0e5, "Big-brained humans across Africa and Europe (Homo heidelbergensis and kin)"),
     E("~430 ka", 4.3e5, "Sima de los Huesos, Spain: early Neanderthal-lineage fossils"),
     E("~400 ka", 4.0e5, "Habitual fire use; cooking likely routine"),
     E("~335 to 236 ka", 3.35e5, "Homo naledi (South Africa)")],
    // Homo sapiens
    [E("~315 to 300 ka", 3.15e5, "Homo sapiens (Jebel Irhoud, Morocco), ~1,350 cc brain, evolving across Africa"),
     E("~300 ka", 3.0e5, "Middle Stone Age: stone flakes struck to a planned shape (Levallois tools)"),
     E("~300 to 40 ka", 2.99e5, "Neanderthals in Europe and Asia make similar tools (the Mousterian)"),
     E("~180 ka", 1.8e5, "Early H. sapiens outside Africa (Misliya, Israel); these early forays leave little lasting ancestry"),
     E("~170 ka", 1.7e5, "Clothing (dated from when body lice split from head lice)"),
     E("~145 ka", 1.45e5, "Shell beads (Bizmoune Cave, Morocco): oldest known ornaments"),
     E("~130 to 115 ka", 1.3e5, "Last Interglacial, slightly warmer than today"),
     E("~100 to 75 ka", 1.0e5, "Engraved ochre and shell beads, Blombos Cave (South Africa)"),
     E("~100 to 50 ka", 9.9e4, "Homo floresiensis (\"hobbit\", Flores) and Homo luzonensis (Philippines)"),
     E("~74 ka", 7.4e4, "Toba supereruption, Sumatra: the largest in two million years", effect: .flash),
     E("~65 to 50 ka", 6.5e4, "Humans reach Australia, by boat"),
     E("~60 to 50 ka", 6.0e4, "Main out-of-Africa dispersal of modern humans"),
     E("~54 ka", 5.4e4, "Modern humans briefly in France (Grotte Mandrin), with likely arrowheads"),
     E("~51 ka", 5.1e4, "Oldest known figurative art: pig painting, Sulawesi"),
     E("~50 to 45 ka", 5.0e4, "Interbreeding with Neanderthals (~1 to 2% of non-African DNA) and Denisovans (~4 to 6% in Papuans)"),
     E("~50 to 12 ka", 4.99e4, "Upper Paleolithic: blades, bone needles, sewn clothing, ornaments, cave art"),
     E("~50 to 10 ka", 4.98e4, "Most of the giant animals of Australia and the Americas die out, soon after people arrive", effect: .extinction(0.35)),
     E("~45 to 40 ka", 4.5e4, "Modern humans spread across Europe and Asia"),
     E("~40 ka", 4.0e4, "Neanderthals extinct; first figurines and instruments (Hohlenstein-Stadel lion-man, bone flutes; Germany)"),
     E("~36 ka", 3.6e4, "Chauvet Cave paintings (France)"),
     E("~30 to 15 ka", 3.0e4, "Dogs domesticated from wolves (firmly by ~15 ka)"),
     E("~26 to 19 ka", 2.6e4, "Last Glacial Maximum: sea level ~120 m lower; Bering land bridge exposed", effect: .ice),
     E("~23 to 21 ka", 2.3e4, "Human footprints at White Sands, New Mexico: perhaps the first Americans"),
     E("~20 ka", 2.0e4, "Oldest known pottery (Xianrendong Cave, China)"),
     E("~17 ka", 1.7e4, "Lascaux Cave paintings (France)"),
     E("~16 to 14.5 ka", 1.6e4, "Firm settlement of the Americas (Monte Verde, Chile ~14.5 ka)"),
     E("~15 to 11.5 ka", 1.5e4, "Natufians (Levant): first semi-settled villages, harvesting wild cereals"),
     E("~12.9 to 11.7 ka", 1.29e4, "Younger Dryas cold snap", effect: .ice)],
    // Farming and the first metal
    [Y("~9700 BCE", -9700, "Holocene begins: the Ice Age ends and climate becomes unusually stable"),
     Y("~9600 BCE", -9600, "Göbekli Tepe (Turkey): monumental stone enclosures built by foragers"),
     Y("~9500 to 8500 BCE", -9500, "Farming begins in the Fertile Crescent (wheat, barley, lentils, peas); world population ~5 million"),
     Y("~8500 BCE", -8500, "Sheep, goats, cattle and pigs domesticated in the Near East"),
     Y("~8000 BCE", -8000, "Jericho builds walls and a tower; squash domesticated in Mexico; millet farming in northern China"),
     Y("~7100 to 5700 BCE", -7100, "Çatalhöyük (Turkey), a town of several thousand people"),
     Y("~7000 BCE", -7000, "Rice farming on the Yangtze; maize domesticated from teosinte (Mexico); farming in New Guinea and at Mehrgarh (South Asia)"),
     Y("~5500 BCE", -5500, "Irrigation farming in Mesopotamia; farmers spread across central Europe"),
     Y("~5000 BCE", -5000, "Copper is smelted from ore (Serbia, Iran): the Copper Age begins"),
     Y("~4500 BCE", -4500, "Varna gold hoard (Bulgaria): earliest worked-gold treasure and visible social rank"),
     Y("~4000 BCE", -4000, "Uruk (Mesopotamia) grows into the first city, later ~40,000 to 80,000 people"),
     Y("~4000 to 3000 BCE", -3999, "Animals become more than meat: milk, wool, and muscle to pull the plow"),
     Y("~3500 BCE", -3500, "Wheel and wheeled vehicles"),
     Y("~3400 to 3200 BCE", -3400, "Sumerian cuneiform: first writing, starting as bookkeeping"),
     Y("~3300 BCE", -3301, "Ötzi the Iceman dies in the Alps, carrying a copper axe")],
    // Bronze Age
    [Y("~3300 BCE", -3300, "Bronze Age begins in the Near East: copper hardened with tin, which is traded from as far as Afghanistan and Cornwall"),
     Y("~3250 to 3200 BCE", -3250, "Egyptian hieroglyphs"),
     Y("~3100 BCE", -3100, "Egypt unified under the First Dynasty"),
     Y("~3000 BCE", -3000, "Yamnaya steppe herders expand, replacing much of Europe's ancestry and likely spreading Indo-European languages; Stonehenge begun"),
     Y("~3000 BCE", -2999, "Bantu expansion across Africa begins (runs to ~500 CE); Austronesian seafarers begin leaving Taiwan"),
     Y("~2600 to 1900 BCE", -2600, "Indus Valley cities (Harappa, Mohenjo-daro)"),
     Y("~2560 BCE", -2560, "Great Pyramid of Giza"),
     Y("~2334 BCE", -2334, "Akkadian Empire under Sargon: the first empire"),
     Y("~2200 BCE", -2200, "Domestic horses spread from the steppe; a long drought strains Akkad and Egypt's Old Kingdom"),
     Y("~2100 BCE", -2100, "Code of Ur-Nammu: oldest surviving law code"),
     Y("~2000 BCE", -2000, "Spoke-wheeled chariots (Sintashta, Russian steppe)"),
     Y("~1900 to 1500 BCE", -1900, "Erlitou culture: bronze casting in China"),
     Y("~1800 BCE", -1800, "Babylonian base-60 mathematics (origin of 60-minute hours)"),
     Y("~1754 BCE", -1754, "Code of Hammurabi"),
     Y("~1600 to 1046 BCE", -1600, "Shang dynasty China; oracle-bone writing by ~1250 BCE"),
     Y("~1400 to 1200 BCE", -1400, "Hittites work iron in Anatolia"),
     Y("~1350 to 800 BCE", -1350, "Lapita voyagers settle Remote Oceania (Vanuatu, Fiji, Tonga, Samoa)"),
     Y("~1200 BCE", -1201, "Olmec civilization rises in Mesoamerica"),
     Y("~1200 to 1150 BCE", -1200, "Late Bronze Age Collapse: Hittites, Mycenaeans and Ugarit fall amid drought, \"Sea Peoples\" raids and trade breakdown", effect: .extinction(0.5))],
    // Iron Age and classical antiquity
    [Y("~1200 to 1000 BCE", -1199, "Iron Age begins in the Near East: iron ore is common, so metal tools and weapons spread widely"),
     Y("~1050 BCE", -1050, "Phoenician alphabet"),
     Y("1046 BCE", -1046, "Zhou dynasty replaces the Shang in China"),
     Y("~1000 to 500 BCE", -1000, "Ironworking in sub-Saharan Africa (Nok culture, Nigeria)"),
     Y("~800 BCE", -800, "Iron reaches central Europe (Hallstatt culture); Greek alphabet adapted from Phoenician"),
     Y("~800 to 200 BCE", -799, "New ways of thinking, within a few centuries: the Hebrew prophets, the Buddha, Confucius, Socrates"),
     Y("776 BCE", -776, "First recorded Olympic Games"),
     Y("753 BCE", -753, "Traditional founding of Rome"),
     Y("~600 BCE", -600, "First coins (Lydia)"),
     Y("550 BCE", -550, "Achaemenid Persian Empire under Cyrus the Great"),
     Y("508 BCE", -508, "Athenian democracy"),
     Y("~500 BCE", -500, "Cast iron in China"),
     Y("334 to 323 BCE", -334, "Alexander's conquests create the Hellenistic world"),
     Y("~322 to 185 BCE", -322, "Maurya Empire in India; Ashoka spreads Buddhism (~260 BCE)"),
     Y("221 BCE", -221, "Qin unifies China"),
     Y("206 BCE to 220 CE", -206, "Han dynasty; paper refined by Cai Lun (~105 CE)"),
     Y("~130 BCE", -130, "Silk Roads open after Zhang Qian's missions, linking China to the Mediterranean"),
     Y("1st c. BCE to 1st c. CE", -50, "Roman conquest ends the Iron Age across much of Europe"),
     Y("27 BCE", -27, "Augustus founds the Roman Empire"),
     Y("~1 CE", 1, "World population ~200 to 300 million"),
     Y("~30 CE", 30, "Crucifixion of Jesus; Christianity begins to spread"),
     Y("~250 to 900 CE", 250, "Classic Maya civilization"),
     Y("~320 to 550 CE", 320, "Gupta India"),
     Y("476 CE", 476, "Fall of the Western Roman Empire")],
    // Middle Ages to the early modern world
    [Y("~500 to 630", 500, "Indian decimal place-value numerals with zero (Aryabhata, Brahmagupta)"),
     Y("541 to 549", 541, "Plague of Justinian", effect: .extinction(0.3)),
     Y("610 to 632", 610, "Muhammad founds Islam; caliphates reach Spain and Central Asia by ~750"),
     Y("618 to 907", 618, "Tang dynasty; woodblock printing (oldest dated printed book, the Diamond Sutra, 868)"),
     Y("~750 to 1250", 750, "Islamic Golden Age: algebra (al-Khwarizmi, ~820); Greek science preserved and extended"),
     Y("~793 to 1066", 793, "Viking Age: Norse raiders, traders and settlers, from Russia to Newfoundland"),
     Y("~850", 850, "Gunpowder (Tang China)"),
     Y("~1000 to 1200", 1000, "Polynesians settle Hawaii and Rapa Nui (Easter Island)"),
     Y("1021", 1021, "Norse at L'Anse aux Meadows, Newfoundland: first Europeans in the Americas"),
     Y("~1040", 1040, "Movable type (Bi Sheng, China)"),
     Y("~1100", 1100, "Magnetic compass used for navigation (China)"),
     Y("1206 to 1368", 1206, "Mongol Empire, the largest contiguous land empire by ~1279"),
     Y("~1250 to 1300", 1250, "Māori settle New Zealand: the last major landmass reached by humans"),
     Y("1347 to 1351", 1347, "Black Death kills ~30 to 50% of Europe", effect: .extinction(0.4)),
     Y("1405 to 1433", 1405, "Zheng He's treasure fleets reach East Africa"),
     Y("1428 and 1438", 1428, "Aztec Triple Alliance and Inca Empire founded"),
     Y("~1440", 1440, "Gutenberg's printing press"),
     Y("1492", 1492, "Columbus reaches the Americas: the four world zones join and the Columbian Exchange begins"),
     Y("1498", 1498, "Vasco da Gama reaches India by sea"),
     Y("1500s to 1600s", 1500, "Introduced diseases cut Indigenous American populations by ~50 to 90%", effect: .extinction(0.4)),
     Y("1500s to 1860s", 1501, "Atlantic slave trade forcibly transports ~12.5 million Africans"),
     Y("1517", 1517, "Protestant Reformation splits Western Christianity"),
     Y("1519 to 1522", 1519, "Magellan–Elcano expedition circles the globe"),
     Y("1543", 1543, "Copernicus publishes the Sun-centered model"),
     Y("1609 to 1610", 1609, "Galileo's telescope observations"),
     Y("~1650 to 1800", 1650, "The Enlightenment: reason, evidence and individual rights"),
     Y("1687", 1687, "Newton's Principia"),
     Y("1712", 1712, "Newcomen steam engine")],
    // The industrial revolution
    [Y("~1760 to 1840", 1760, "Industrial Revolution, Britain first: coal, steam and factories tap ~300 million years of stored sunlight"),
     Y("1776", 1776, "Watt steam engines enter commercial use; American independence; Adam Smith's Wealth of Nations"),
     Y("1789", 1789, "French Revolution: the Declaration of the Rights of Man"),
     Y("1824", 1824, "Carnot's Reflections on the Motive Power of Fire: no heat engine can beat a limit set only by its hot and cold temperatures. Thermodynamics begins"),
     Y("1844", 1844, "Morse's telegraph line: information outruns people for the first time"),
     Y("1850 to 1865", 1850, "The laws of thermodynamics (Clausius, Kelvin): energy is never made or lost, and heat won't flow from cold to hot by itself. Clausius names the measure of that one-way street entropy"),
     Y("1859", 1859, "First commercial oil well (Pennsylvania)"),
     Y("1859", 1859.9, "Darwin's On the Origin of Species: every living thing descends from earlier ones, shaped by natural selection. Order with no designer"),
     Y("1863", 1863, "Darwin among the Machines: from a New Zealand sheep station, Samuel Butler writes that machines are evolving too, far faster than we are, and may one day not need us"),
     Y("1865", 1865, "Maxwell's equations unify electricity, magnetism and light"),
     Y("1867", 1867, "Maxwell's demon: Maxwell imagines a tiny being that sorts fast molecules from slow by opening a door, making order for free. Why it can't takes a century to settle"),
     Y("1876 to 1882", 1876, "Telephone, practical light bulb, first central power station"),
     Y("1877", 1877, "Boltzmann: entropy counts the ways atoms can be arranged. Disorder wins because there are so many more ways to be disordered")],
    // Flight, war and the atom
    [Y("1903", 1903, "The Wright brothers fly: 12 seconds, 37 meters"),
     Y("1905 and 1915", 1905, "Einstein's relativity: space and time are one fabric, and mass bends it"),
     Y("1909 to 1913", 1909, "Haber–Bosch synthetic fertilizer, which now feeds roughly half of humanity"),
     Y("1914 to 1918", 1914, "World War I: industrial warfare kills about 20 million", effect: .flash),
     Y("1918 to 1920", 1918, "Influenza pandemic kills tens of millions", effect: .extinction(0.25)),
     Y("1927", 1927, "World population reaches 2 billion"),
     Y("1928", 1928, "Penicillin: Fleming notices a mold killing bacteria. Antibiotics follow"),
     Y("1929", 1929, "Hubble shows the universe is expanding"),
     Y("1939 to 1945", 1939, "World War II, ~70 to 85 million dead", effect: .flash),
     Y("1944", 1944, "Schrödinger's What Is Life?: everything runs down into disorder, yet living things stay ordered, by taking in order (food, sunlight) and shedding disorder as heat and waste. He calls it feeding on \"negative entropy\", later shortened to negentropy"),
     Y("1945", 1945, "Nuclear weapons: the Trinity test, then Hiroshima and Nagasaki", effect: .flash),
     Y("1947", 1947, "The transistor: a switch with no moving parts, the building block of every chip"),
     Y("1948", 1948, "Shannon's information theory: the bit, and a measure of information with the same formula as entropy"),
     Y("1956", 1956, "Clair Patterson measures the age of the Earth: 4.55 billion years"),
     Y("1957", 1957, "Sputnik: the first artificial satellite")],
    // The computer age
    [Y("1960s", 1960, "The Green Revolution: new crops and fertilizer multiply harvests"),
     Y("1961", 1961, "Landauer: erasing a bit of information must give off heat. That is what stops Maxwell's demon: to keep sorting, it has to forget"),
     Y("1963", 1963, "MIT's Project MAC: many people share one computer at once. Its programmers call the programs that work tirelessly in the background daemons, after Maxwell's demon"),
     Y("1965", 1965, "The afterglow of the Big Bang is found: the cosmic microwave background"),
     Y("1969", 1969, "Apollo 11 Moon landing; ARPANET, the internet's precursor"),
     Y("1970s", 1973, "The Standard Model of particle physics: every known particle and three of the four forces"),
     Y("1980", 1980, "Smallpox is declared eradicated: the first disease wiped out on purpose"),
     Y("1989 to 1991", 1989, "The World Wide Web: Tim Berners-Lee's proposal at CERN, then the first website"),
     Y("1995", 1995, "The internet reaches ordinary homes, and computers try to be friendly: Microsoft Bob, with its helper dog, Rover"),
     Y("1996", 1996, "Dolly the sheep: the first mammal cloned from an adult cell")],
  ]

  /// World population (people) by calendar year (negative = BCE), rough consensus estimates; before
  /// farming, very rough (tens to hundreds of thousands, with a squeeze around the Toba eruption).
  static let population: [(year: Double, people: Double)] = [
    (-300_000, 1e5), (-100_000, 3e5), (-70_000, 1.5e5), (-50_000, 5e5), (-25_000, 1e6),
    (-10000, 4e6), (-8000, 5e6), (-5000, 5e6), (-4000, 7e6), (-3000, 14e6), (-2000, 27e6), (-1000, 50e6),
    (-500, 100e6), (-200, 150e6), (1, 200e6), (200, 210e6), (500, 200e6), (1000, 275e6), (1200, 400e6),
    (1340, 450e6), (1400, 375e6), (1500, 460e6), (1600, 550e6), (1700, 610e6), (1800, 980e6), (1850, 1.26e9),
    (1900, 1.65e9), (1927, 2.0e9), (1950, 2.5e9), (1960, 3.0e9), (1974, 4.0e9), (1987, 5.0e9), (1999, 6.0e9),
    (2011, 7.0e9), (2022, 8.0e9),
  ]

  /// The most transistors on one chip, as it climbed (Moore's law): the year, the count and the chip.
  static let chips: [(year: Double, transistors: Double, chip: String)] = [
    (1961, 4, "Fairchild's first integrated circuits"), (1965, 64, "Moore's 1965 chart"),
    (1971, 2_300, "Intel 4004"), (1974, 4_500, "Intel 8080"), (1978, 29_000, "Intel 8086"),
    (1982, 134_000, "Intel 80286"), (1985, 275_000, "Intel 80386"), (1989, 1.18e6, "Intel 80486"),
    (1993, 3.1e6, "Intel Pentium"), (1997, 7.5e6, "Pentium II"), (2000, 42e6, "Pentium 4"),
    (2006, 291e6, "Core 2 Duo"), (2008, 731e6, "Core i7"), (2012, 5e9, "Xeon Phi"),
    (2017, 19.2e9, "AMD Epyc"), (2022, 114e9, "Apple M1 Ultra"), (2023, 134e9, "Apple M2 Ultra"),
  ]

  /// Atmospheric CO₂ (ppm) and global mean surface temperature (°C) by years ago, rough: CO₂ broadly
  /// after Foster, Royer & Lunt (2017) and ice cores; temperature after Scotese et al. (2021).
  static let climate: [(ago: Double, co2: Double, temp: Double)] = [
    (5.4e8, 4500, 26), (4.45e8, 3000, 17), (4.0e8, 2000, 24), (3.6e8, 1000, 20), (3.0e8, 300, 14),
    (2.52e8, 2000, 30), (2.0e8, 1500, 24), (1.5e8, 1200, 22), (9.0e7, 1000, 28), (6.6e7, 600, 22),
    (5.6e7, 1500, 28), (5.0e7, 1000, 26), (3.4e7, 600, 20), (1.5e7, 400, 18), (3.0e6, 380, 16),
    (2.6e6, 280, 15), (2.0e4, 185, 8), (1.0e4, 260, 14), (276, 280, 13.8), (126, 296, 13.9),
    (76, 311, 14.0), (46, 339, 14.2), (26, 370, 14.5), (1, 425, 15.3),
  ]

  static func climate(ago: Double) -> (co2: Double, temp: Double)? {
    let c = climate
    guard ago <= c[0].ago else { return nil }
    for (a, b) in zip(c, c.dropFirst()) where ago <= a.ago && ago >= b.ago {
      let f = (log(a.ago) - log(max(ago, 1))) / (log(a.ago) - log(b.ago))
      return (a.co2 + (b.co2 - a.co2) * f, a.temp + (b.temp - a.temp) * f)
    }
    return (c.last!.co2, c.last!.temp)
  }

  /// The mass of the world's mammals (gigatonnes of carbon) by calendar year: wild ones (land and
  /// sea) and livestock. Today's split follows Bar-On, Phillips & Milo (2018): humans ~0.06,
  /// livestock ~0.1, wild mammals ~0.007 Gt C, with wild land mammals down roughly sevenfold and
  /// marine mammals roughly fivefold (whaling) since the late Pleistocene. Earlier figures are rough.
  static let mammals: [(year: Double, wild: Double, livestock: Double)] = [
    (-100_000, 0.04, 0), (-50_000, 0.04, 0), (-10_000, 0.03, 0), (-8000, 0.03, 0.0002), (-3000, 0.029, 0.002),
    (1, 0.028, 0.005), (1500, 0.025, 0.01), (1800, 0.022, 0.02), (1900, 0.015, 0.035), (1950, 0.01, 0.05),
    (2000, 0.0075, 0.09), (2026, 0.007, 0.1),
  ]
  /// What the universe's energy is in, `t` seconds after the Big Bang: radiation (light and
  /// neutrinos, thinning as a⁻⁴), dark and ordinary matter (a⁻³) and dark energy (constant), with
  /// today's shares from Planck 2018 (Ωr 9.1×10⁻⁵, Ωc 0.265, Ωb 0.049, ΩΛ 0.685) and the scale
  /// factor a(t) from integrating the Friedmann equation.
  static func cosmicBudget(seconds t: Double) -> (radiation: Double, darkMatter: Double, matter: Double, darkEnergy: Double) {
    let a = scaleFactor(seconds: t)
    let r = omegaR / (a * a * a * a), c = omegaC / (a * a * a), b = omegaB / (a * a * a), l = omegaL
    let total = r + c + b + l
    return (r / total, c / total, b / total, l / total)
  }

  static let omegaR = 9.1e-5, omegaC = 0.265, omegaB = 0.049, omegaL = 0.685
  /// 1/H0 for H0 = 67.7 km/s/Mpc, in seconds (~14.4 billion years).
  static let hubbleTime = 4.558e17

  /// (log10 a, log10 t) from a = 10⁻¹⁵ to 1, for interpolating a(t).
  private static let expansion: [(la: Double, lt: Double)] = {
    var out: [(Double, Double)] = []
    var t = 0.0
    let n = 3000
    var prev = 1e-15
    // Radiation-dominated start: t = a² / (2 H0 √Ωr).
    t = prev * prev / (2 * sqrt(omegaR)) * hubbleTime
    for k in 0...n {
      let la = -15 + 15 * Double(k) / Double(n)
      let a = pow(10, la)
      if k > 0 {
        let mid = sqrt(a * prev)
        let h = sqrt(omegaR / pow(mid, 4) + (omegaC + omegaB) / pow(mid, 3) + omegaL)
        t += (a - prev) / (mid * h) * hubbleTime
      }
      out.append((la, log10(t)))
      prev = a
    }
    return out
  }()

  static func scaleFactor(seconds t: Double) -> Double {
    let lt = log10(max(t, 1e-30))
    let e = expansion
    if lt <= e[0].lt { return pow(10, e[0].la + (lt - e[0].lt) / 2) }  // a ∝ t^½
    if lt >= e.last!.lt { return 1 }
    var lo = 0, hi = e.count - 1
    while hi - lo > 1 {
      let mid = (lo + hi) / 2
      if e[mid].lt <= lt { lo = mid } else { hi = mid }
    }
    let f = (lt - e[lo].lt) / max(1e-12, e[hi].lt - e[lo].lt)
    return pow(10, e[lo].la + (e[hi].la - e[lo].la) * f)
  }

  /// Ordinary matter by mass, `t` seconds after the Big Bang: free protons and neutrons in the first
  /// seconds (neutrons falling from half to ~1 in 7 as the universe cools and they decay), fused
  /// into helium in the first minutes (~75% hydrogen, ~25% helium, a trace of lithium), then the
  /// heavier elements stars make, up to the mix the Sun was born from (protosolar: X 0.715,
  /// Y 0.270, Z 0.0142; Asplund et al. 2009). Helium rises with them (ΔY/ΔZ ≈ 1.6).
  static func elements(seconds t: Double) -> (hydrogen: Double, helium: Double, heavier: Double, neutrons: Double) {
    let lg = { (x: Double, a: Double, b: Double) in min(1, max(0, (log10(max(x, 1e-30)) - log10(a)) / (log10(b) - log10(a)))) }
    if t < 1 {
      let n = 0.5 - 0.36 * lg(t, 1e-6, 1)
      return (1 - n, 0, 0, n)
    }
    if t < 180 {
      let n = 0.14 - 0.015 * lg(t, 1, 180)
      return (1 - n, 0, 0, n)
    }
    if t < 1200 {
      let f = lg(t, 180, 1200)
      let he = 0.247 * f, n = 0.125 * (1 - f)
      return (1 - he - n, he, 0, n)
    }
    let years = t / 3.15576e7
    let points: [(Double, Double)] = [(1e8, 0), (1.8e8, 1e-7), (5e8, 1e-4), (2e9, 0.002), (9.2e9, 0.0142)]
    var z = 0.0
    if years >= points.last!.0 { z = points.last!.1 }
    for (a, b) in zip(points, points.dropFirst()) where years >= a.0 && years < b.0 {
      let f = lg(years, a.0, b.0)
      z = a.1 <= 0 ? b.1 * f : exp(log(a.1) + (log(b.1) - log(a.1)) * f)
    }
    let he = 0.247 + 1.6 * z
    return (1 - he - z, he, z, 0)
  }

  /// Carbon in an average person (kg): ~0.06 Gt C over ~7.6 billion people.
  static let humanCarbonKg = 7.9

  /// The mammal biomass split (hominids, livestock, wild; Gt C) in calendar `year`. Hominids are
  /// the great apes (from ~17 Ma: a few million, down to ~0.5 million today) and us.
  static func mammalBiomass(year: Double) -> (hominids: Double, livestock: Double, wild: Double) {
    let m = mammals
    var wild = m[0].wild, stock = m[0].livestock
    if year >= m.last!.year { wild = m.last!.wild; stock = m.last!.livestock }
    for (a, b) in zip(m, m.dropFirst()) where year >= a.year && year < b.year {
      let f = (year - a.year) / (b.year - a.year)
      wild = a.wild + (b.wild - a.wild) * f
      stock = a.livestock + (b.livestock - a.livestock) * f
    }
    // People: the population estimates, and a few million or fewer before them.
    let pop = population
    var people = year < pop[0].year ? pop[0].people * max(0.05, 1 - (pop[0].year - year) / 90_000) : pop.last!.people
    for (a, b) in zip(pop, pop.dropFirst()) where year >= a.year && year < b.year {
      people = exp(log(a.people) + (log(b.people) - log(a.people)) * (year - a.year) / (b.year - a.year))
    }
    if year > 66e6 * -1 && year < -300_000 { people = 0 }  // before Homo sapiens
    let apes = year < -17e6 ? 0 : year < 1900 ? 5e6 : 5e6 - 4.5e6 * min(1, (year - 1900) / 120)
    return ((people + apes) * humanCarbonKg / 1e12, stock, max(0, wild - apes * humanCarbonKg / 1e12))
  }

  /// Free-energy rate density of the most complex system around (Eric Chaisson's Φm, erg/s/g),
  /// from the given number of years ago.
  static let negentropy: [(ago: Double, system: String, phi: Double)] = [
    (13.69e9, "Stars", 2),
    (4.54e9, "Planet Earth (climate)", 75),
    (3.45e9, "Photosynthetic life", 900),
    (5.388e8, "Animals", 2e4),
    (1.95e6, "Human brain", 1.5e5),
    (now - 1760, "Industrial society", 5e5),
    (now - 1950, "Technological society", 1.6e6),
  ]

  /// Human societies' free-energy rate density per person (Chaisson): it climbs through the human
  /// era while the brain stays the headline.
  static let societies: [(ago: Double, name: String, phi: Double)] = [
    (3e5, "Hunter-gatherers with fire", 4e4),
    (1.1e4, "Farmers", 1e5),
    (now - 1760, "Industrial", 5e5),
    (now - 1950, "Technological", 2e6),
  ]
}
