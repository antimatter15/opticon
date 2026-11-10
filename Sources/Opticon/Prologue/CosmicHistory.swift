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
     S("10⁻³⁶ to 10⁻³² s after", after: 1e-36, "Inflation (hypothesized): expansion by a factor of at least 10²⁶; quantum fluctuations seed future galaxies", weight: 1.2),
     S("First fraction of a second", after: 1e-11, "Matter beats antimatter: about 1 extra matter particle per billion pairs survives annihilation", weight: 1.2),
     S("~1 µs to 1 s after", after: 1e-6, "Quarks bind into protons and neutrons", weight: 2.4)],
    // Nucleosynthesis
    [S("~3 to 20 min after", after: 180, "Big Bang nucleosynthesis: ~75% hydrogen, ~25% helium by mass, traces of lithium; nothing heavier", weight: 4.5)],
    // Recombination
    [S("~50,000 yr after", after: 5e4 * yr, "Matter overtakes radiation as the dominant component of the universe", weight: 1.6),
     S("~380,000 yr after", after: 3.8e5 * yr, "Recombination: atoms form at ~3,000 K, the universe turns transparent, and the cosmic microwave background is released (now 2.725 K)", weight: 3)],
    // Dark Ages
    [S("0.38 to ~100 Myr after", after: 4e5 * yr, "Cosmic Dark Ages: dark matter (~5× ordinary matter) clumps; gas falls into its wells", weight: 3.6)],
    // First stars
    [S("~100 to 200 Myr after", after: 1e8 * yr, "First stars (Population III): pure hydrogen and helium, tens to hundreds of solar masses, few-Myr lives; their supernovae make the first heavy elements", weight: 4.5)],
    // Reionization
    [S("~150 Myr to 1 Gyr after", after: 1.5e8 * yr, "Reionization: starlight re-ionizes intergalactic hydrogen; complete by ~1 Gyr", weight: 2.6),
     S("~280 to 300 Myr after", after: 2.9e8 * yr, "Earliest galaxies yet observed (JWST, redshift ~14)", weight: 1.6)],
    // Milky Way
    [E("~13 Ga", 13e9, "Oldest Milky Way stars form", weight: 2.2),
     E("~10 Ga", 10e9, "Milky Way absorbs the Gaia-Enceladus dwarf galaxy", weight: 2.2)],
    // Stellar recycling
    [E("~13 to 4.6 Ga", 8e9, "Generations of stars forge the periodic table: core-collapse supernovae (oxygen, silicon, calcium), Type Ia supernovae (most iron), red giants (carbon, nitrogen, barium, lead), neutron-star mergers (gold, platinum, uranium)", weight: 3),
     E("~6 to 5 Ga", 5.5e9, "Dark energy takes over and cosmic expansion begins accelerating (today ~68% dark energy, ~27% dark matter, ~5% ordinary matter)", weight: 1.6)],
    // The Sun
    [E("~4.6 Ga", 4.6e9, "A gas cloud enriched by ~9 billion years of stellar recycling collapses, possibly triggered by a nearby supernova or massive-star winds (evidence: aluminum-26 in meteorites, half-life 0.72 Myr); the Sun is born in a cluster of ~1,000 to 10,000 stars", weight: 2.4),
     E("4.568 Ga", 4.568e9, "Oldest Solar System solids (calcium-aluminum-rich inclusions): \"time zero\""),
     E("Within ~1 to 4 Myr", 4.566e9, "Jupiter's core forms, splitting the inner and outer Solar System", weight: 1.2),
     E("~4.55 to 4.5 Ga", 4.53e9, "Sun settles onto the main sequence after ~30 to 50 Myr of contraction, ~30% dimmer than today")],
    // Earth and Moon
    [E("~4.55 to 4.5 Ga", 4.525e9, "Earth accretes from colliding planetesimals; iron core separates within ~30 Myr; conventional age 4.54 Ga"),
     E("~4.51 to 4.45 Ga", 4.48e9, "Giant impact: Mars-sized Theia strikes proto-Earth and the debris disk forms the Moon; the day lasts a few hours and the Moon orbits a few Earth radii away (now 60)", effect: .impact),
     E("~4.5 to 4.4 Ga", 4.45e9, "Magma ocean cools into a first crust; early atmosphere from volcanic outgassing and impacts"),
     E("4.40 Ga", 4.40e9, "Oldest known mineral: Jack Hills zircon, Western Australia"),
     E("~4.4 to 4.3 Ga", 4.35e9, "Liquid-water oceans exist (zircon oxygen isotopes)")],
    // Microbial Earth
    [E("Before ~4.2 Ga", 4.25e9, "Origin of life: mechanism still unsolved (leading ideas: an RNA world, hydrothermal vents)"),
     E("~4.2 Ga", 4.2e9, "LUCA, the last universal common ancestor of all life (2024 genomic estimate), already a sophisticated prokaryote"),
     E("~4.1 Ga", 4.1e9, "Possible biological carbon trapped in a zircon (disputed)"),
     E("4.0 Ga", 4.0e9, "Oldest intact rocks: Acasta Gneiss, Canada; the Hadean eon ends"),
     E("~4.1 to 3.8 Ga", 3.95e9, "Late Heavy Bombardment of the inner Solar System (disputed; may be a lunar-sampling artifact)", effect: .impact),
     E("~4.0 to 3.5 Ga", 3.75e9, "Bacteria and archaea diverge"),
     E("~3.7 Ga", 3.7e9, "Possible stromatolites at Isua, Greenland (disputed)"),
     E("3.48 Ga", 3.48e9, "Oldest widely accepted fossils: stromatolites, Dresser Formation, Pilbara, Australia"),
     E("~3.5 to 3.4 Ga", 3.45e9, "Anoxygenic photosynthesis (no oxygen released) in use"),
     E("By ~3.2 Ga", 3.2e9, "Biological nitrogen fixation (isotopic evidence)"),
     E("~3.2 to 2.5 Ga", 3.0e9, "Modern-style plate tectonics begins (debated); continents grow and the silicate-weathering thermostat stabilizes climate"),
     E("~3.0 to 2.7 Ga", 2.85e9, "Cyanobacteria invent oxygenic photosynthesis"),
     E("2.5 Ga", 2.5e9, "Archean eon ends; Proterozoic begins"),
     E("~2.43 to 2.1 Ga", 2.43e9, "Great Oxidation Event: free oxygen accumulates; dissolved iron rusts out of the oceans as banded iron formations"),
     E("~2.4 to 2.1 Ga", 2.4e9, "Huronian glaciation, possibly the first Snowball Earth, as oxygen destroys the methane greenhouse", effect: .ice),
     E("~2.4 to 2.0 Ga", 2.3e9, "Ozone layer forms, shielding the surface from ultraviolet light")],
    // Complex cells to the first animals
    [E("~2.0 to 1.6 Ga", 1.9e9, "Eukaryotes: an Asgard archaeon engulfs a bacterium that becomes the mitochondrion"),
     E("~1.8 Ga", 1.8e9, "Supercontinent Columbia (Nuna) assembles"),
     E("~1.8 to 0.8 Ga", 1.75e9, "The \"Boring Billion\": stable climate, low oxygen, slow evolutionary change"),
     E("~1.65 Ga", 1.65e9, "Oldest unambiguous eukaryote fossils"),
     E("~1.5 Ga or earlier", 1.5e9, "A eukaryote engulfs a cyanobacterium that becomes the chloroplast: algae, the start of the plant lineage"),
     E("~1.1 Ga", 1.1e9, "Supercontinent Rodinia assembles (breaks up ~750 Ma)"),
     E("~1.05 Ga", 1.05e9, "Bangiomorpha, a red alga: earliest clear evidence of sex and complex multicellularity"),
     E("~1.0 Ga", 1.0e9, "Earliest fossil fungi (Ourasphaira, Arctic Canada; disputed)"),
     E("~1.0 to 0.5 Ga", 0.95e9, "Earth's solid inner core may nucleate, strengthening the magnetic field (debated)"),
     E("~800 to 650 Ma", 8.0e8, "Animals originate (molecular clocks); sponges likely first"),
     E("~800 to 540 Ma", 7.9e8, "Neoproterozoic Oxygenation Event: oxygen nears modern levels and the deep ocean oxygenates"),
     E("717 to 635 Ma", 7.17e8, "Cryogenian Snowball Earths: Sturtian (717–660 Ma) and Marinoan (~650–635 Ma), ice possibly reaching the equator", effect: .ice),
     E("~575 to 539 Ma", 5.75e8, "Ediacaran biota: first large complex organisms (Dickinsonia, up to ~1.4 m)"),
     E("~560 to 550 Ma", 5.6e8, "First bilaterian animals: trails, burrows, Kimberella"),
     E("~550 Ma", 5.5e8, "First mineralized skeletons (Cloudina)")],
    // Paleozoic
    [E("538.8 Ma", 5.388e8, "Cambrian explosion begins: most animal phyla appear within ~20 to 25 Myr, with eyes, shells and predators"),
     E("~521 Ma", 5.21e8, "Trilobites appear"),
     E("~518 Ma", 5.18e8, "First vertebrates: jawless fish (Haikouichthys, Myllokunmingia; Chengjiang, China)"),
     E("~508 Ma", 5.08e8, "Burgess Shale fauna (British Columbia)"),
     E("~485 to 445 Ma", 4.85e8, "Great Ordovician Biodiversification Event"),
     E("~470 Ma", 4.7e8, "First land plants (liverwort-like spores), partnered with root fungi (mycorrhizae)"),
     E("445 to 443 Ma", 4.45e8, "End-Ordovician mass extinction, ~85% of marine species (Big Five #1)", effect: .extinction(0.85)),
     E("~440 Ma", 4.4e8, "Jawed fish"),
     E("~430 Ma", 4.3e8, "Vascular plants (Cooksonia)"),
     E("~428 Ma", 4.28e8, "Oldest known land animal: the millipede Pneumodesmus (Scotland)"),
     E("419 to 359 Ma", 4.19e8, "Devonian \"Age of Fishes\"; lobe-finned fish with lungs"),
     E("~395 Ma", 3.95e8, "Possible tetrapod trackways (Zachełmie, Poland; disputed)"),
     E("~385 Ma", 3.85e8, "First forests (Archaeopteris; Cairo, New York fossil forest); roots weather rock and draw down CO₂"),
     E("~375 Ma", 3.75e8, "Tiktaalik, a \"fishapod\""),
     E("~372 Ma", 3.72e8, "Late Devonian (Kellwasser) extinction (Big Five #2)", effect: .extinction(0.5)),
     E("~365 Ma", 3.65e8, "Four-limbed tetrapods (Ichthyostega, Acanthostega); seed plants"),
     E("~359 Ma", 3.59e8, "Hangenberg extinction ends the Devonian", effect: .extinction(0.4)),
     E("359 to 299 Ma", 3.58e8, "Carboniferous coal forests; oxygen peaks at ~30 to 35%; Meganeura griffinflies reach ~70 cm wingspans"),
     E("~335 to 300 Ma", 3.35e8, "Supercontinent Pangaea assembles"),
     E("~325 Ma", 3.25e8, "Winged insects: the first flight on Earth"),
     E("~312 Ma", 3.12e8, "First amniotes (Hylonomus): eggs that survive on land"),
     E("~310 Ma", 3.10e8, "Amniotes split into synapsids (the mammal line) and sauropsids (reptiles and birds)"),
     E("~305 Ma", 3.05e8, "Carboniferous rainforest collapse"),
     E("299 to 252 Ma", 2.99e8, "Permian: synapsids dominate (Dimetrodon, then therapsids)"),
     E("251.9 Ma", 2.519e8, "End-Permian \"Great Dying\": Siberian Traps volcanism kills ~80 to 90% of marine species and ~70% of land vertebrate species, the worst extinction ever (Big Five #3)", effect: .extinction(0.9))],
    // Mesozoic
    [E("~248 Ma", 2.48e8, "Ichthyosaurs: reptiles return to the sea"),
     E("~233 to 231 Ma", 2.32e8, "First definite dinosaurs (Eoraptor, Herrerasaurus; Argentina)"),
     E("~228 Ma", 2.28e8, "Pterosaurs: first flying vertebrates"),
     E("~225 to 205 Ma", 2.15e8, "First mammaliaforms (Morganucodon by ~205 Ma)"),
     E("~201 Ma", 2.015e8, "Pangaea begins rifting; Central Atlantic Magmatic Province erupts"),
     E("201.4 Ma", 2.014e8, "End-Triassic extinction, ~75% of species (Big Five #4); dinosaurs become dominant", effect: .extinction(0.75)),
     E("201 to 145 Ma", 2.0e8, "Jurassic: giant sauropods (Brachiosaurus, ~154 to 150 Ma); the Atlantic Ocean opens"),
     E("~170 to 140 Ma", 1.7e8, "Ants evolve; eusocial insect colonies"),
     E("~160 Ma", 1.6e8, "Placental and marsupial mammal lineages diverge (molecular estimate)"),
     E("~150 Ma", 1.5e8, "Archaeopteryx: birds descend from feathered theropod dinosaurs"),
     E("~130 Ma", 1.3e8, "Flowering plants (angiosperms) enter the fossil record and co-evolve with pollinators"),
     E("~120 Ma", 1.2e8, "Bees evolve from wasps"),
     E("~100 Ma", 1.0e8, "Flowering plants dominate many land ecosystems"),
     E("~70 Ma", 7.0e7, "Grasses present (found in dinosaur dung, India)"),
     E("68 to 66 Ma", 6.8e7, "Tyrannosaurus rex, Triceratops"),
     E("~66.3 to 65.5 Ma", 6.63e7, "Deccan Traps flood-basalt eruptions, India"),
     E("66.04 Ma", 6.604e7, "K–Pg (formerly K–T) impact: a ~10 km carbonaceous asteroid hits Chicxulub, Yucatán (~180 to 200 km crater, ~4×10²³ J); wildfires and impact winter kill ~75% of species, including all non-avian dinosaurs, pterosaurs, mosasaurs, plesiosaurs and ammonites (Big Five #5)", weight: 1.5, effect: .extinction(0.8))],
    // Age of mammals to the apes
    [E("~66 to 65 Ma", 6.59e7, "Purgatorius, a primate relative, appears right at the boundary"),
     E("66 to 56 Ma", 6.4e7, "Mammals and birds radiate into the niches the dinosaurs left"),
     E("56 Ma", 5.6e7, "Paleocene–Eocene Thermal Maximum: ~5 to 8 °C warming; first true primates (Teilhardina)"),
     E("~52 Ma", 5.2e7, "Bats: flight evolves for the fourth and last time"),
     E("~50 Ma", 5.0e7, "Whales begin evolving from land mammals (Pakicetus); India collides with Asia and the Himalaya starts rising"),
     E("~45 to 40 Ma", 4.5e7, "Anthropoid primates, ancestors of monkeys and apes"),
     E("34 Ma", 3.4e7, "Eocene–Oligocene transition: Antarctic ice sheet forms and the long global cooling begins", effect: .ice),
     E("~30 to 25 Ma", 2.8e7, "Apes (hominoids) split from Old World monkeys (Rukwapithecus, ~25 Ma)"),
     E("~20 Ma", 2.0e7, "Proconsul; Miocene apes diversify across Africa and Eurasia"),
     E("~20 to 17 Ma", 1.9e7, "Gibbons split from the great-ape line"),
     E("~16 to 13 Ma", 1.5e7, "Orangutans split"),
     E("~10 to 8 Ma", 9e6, "Gorillas split"),
     E("~8 to 6 Ma", 7.5e6, "C₄ grasslands expand; East Africa dries as the rift valley uplifts"),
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
     E("~1.2 to 0.8 Ma", 1.2e6, "Mid-Pleistocene Transition: ice-age cycles lengthen from 41,000 to 100,000 years"),
     E("~1.0 Ma", 1.0e6, "Earliest evidence of controlled fire (Wonderwerk Cave, South Africa)"),
     E("~930 to 813 ka", 9.3e5, "Possible population bottleneck to ~1,300 breeding individuals (2023 study; disputed)"),
     E("~750 to 550 ka", 7.5e5, "Our lineage splits from the ancestors of Neanderthals and Denisovans"),
     E("~700 to 300 ka", 7.0e5, "Homo heidelbergensis-like populations in Africa and Europe"),
     E("~430 ka", 4.3e5, "Sima de los Huesos, Spain: early Neanderthal-lineage fossils"),
     E("~400 ka", 4.0e5, "Habitual fire use; cooking likely routine"),
     E("~335 to 236 ka", 3.35e5, "Homo naledi (South Africa)")],
    // Homo sapiens
    [E("~315 to 300 ka", 3.15e5, "Homo sapiens (Jebel Irhoud, Morocco), ~1,350 cc brain, evolving across Africa"),
     E("~300 ka", 3.0e5, "Middle Stone Age begins: Levallois prepared-core tools"),
     E("~300 to 40 ka", 2.99e5, "Middle Paleolithic: Levallois tools; Neanderthal Mousterian culture"),
     E("~180 ka", 1.8e5, "Early H. sapiens outside Africa (Misliya, Israel); these early forays leave little lasting ancestry"),
     E("~170 ka", 1.7e5, "Clothing (dated from when body lice split from head lice)"),
     E("~145 ka", 1.45e5, "Shell beads (Bizmoune Cave, Morocco): oldest known ornaments"),
     E("~130 to 115 ka", 1.3e5, "Last Interglacial, slightly warmer than today"),
     E("~100 to 75 ka", 1.0e5, "Engraved ochre and shell beads, Blombos Cave (South Africa)"),
     E("~100 to 50 ka", 9.9e4, "Homo floresiensis (\"hobbit\", Flores) and Homo luzonensis (Philippines)"),
     E("~74 ka", 7.4e4, "Toba supereruption, Sumatra (effect on humans debated)", effect: .flash),
     E("~65 to 50 ka", 6.5e4, "Humans reach Australia by boat (65 ka date disputed)"),
     E("~60 to 50 ka", 6.0e4, "Main out-of-Africa dispersal of modern humans"),
     E("~54 ka", 5.4e4, "Modern humans briefly in France (Grotte Mandrin), with likely arrowheads"),
     E("~51 ka", 5.1e4, "Oldest known figurative art: pig painting, Sulawesi"),
     E("~50 to 45 ka", 5.0e4, "Interbreeding with Neanderthals (~1 to 2% of non-African DNA) and Denisovans (~4 to 6% in Papuans)"),
     E("~50 to 12 ka", 4.99e4, "Upper Paleolithic: blades, bone needles, sewn clothing, ornaments, cave art"),
     E("~50 to 10 ka", 4.98e4, "Megafauna die-offs remove most large-mammal genera in Australia and the Americas (human role vs. climate debated)", effect: .extinction(0.35)),
     E("~45 to 40 ka", 4.5e4, "Modern humans spread across Europe and Asia"),
     E("~40 ka", 4.0e4, "Neanderthals extinct; first figurines and instruments (Hohlenstein-Stadel lion-man, bone flutes; Germany)"),
     E("~36 ka", 3.6e4, "Chauvet Cave paintings (France)"),
     E("~30 to 15 ka", 3.0e4, "Dogs domesticated from wolves (firmly by ~15 ka)"),
     E("~26 to 19 ka", 2.6e4, "Last Glacial Maximum: sea level ~120 m lower; Bering land bridge exposed", effect: .ice),
     E("~23 to 21 ka", 2.3e4, "White Sands footprints, New Mexico (disputed)"),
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
     Y("~5000 BCE", -5000, "Copper smelting (Belovode, Serbia; Iran): the Copper Age (Chalcolithic) begins"),
     Y("~4500 BCE", -4500, "Varna gold hoard (Bulgaria): earliest worked-gold treasure and visible social rank"),
     Y("~4000 BCE", -4000, "Uruk (Mesopotamia) grows into the first city, later ~40,000 to 80,000 people"),
     Y("~4000 to 3000 BCE", -3999, "Secondary-products revolution: milk, wool, the plow, animal traction"),
     Y("~3500 BCE", -3500, "Wheel and wheeled vehicles"),
     Y("~3400 to 3200 BCE", -3400, "Sumerian cuneiform: first writing, starting as bookkeeping"),
     Y("~3300 BCE", -3301, "Ötzi the Iceman dies in the Alps, carrying a copper axe")],
    // Bronze Age
    [Y("~3300 BCE", -3300, "Bronze Age begins in the Near East: arsenical bronze, then ~10% tin bronze, with tin traded from as far as Afghanistan and Cornwall"),
     Y("~3250 to 3200 BCE", -3250, "Egyptian hieroglyphs"),
     Y("~3100 BCE", -3100, "Egypt unified under the First Dynasty"),
     Y("~3000 BCE", -3000, "Yamnaya steppe herders expand, replacing much of Europe's ancestry and likely spreading Indo-European languages; Stonehenge begun"),
     Y("~3000 BCE", -2999, "Bantu expansion across Africa begins (runs to ~500 CE); Austronesian seafarers begin leaving Taiwan"),
     Y("~2600 to 1900 BCE", -2600, "Indus Valley cities (Harappa, Mohenjo-daro)"),
     Y("~2560 BCE", -2560, "Great Pyramid of Giza"),
     Y("~2334 BCE", -2334, "Akkadian Empire under Sargon: the first empire"),
     Y("~2200 BCE", -2200, "Modern domestic horse lineage spreads from the steppe; the 4.2-kiloyear drought strains Akkad and Egypt's Old Kingdom"),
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
     Y("~800 to 200 BCE", -799, "Axial Age: Hebrew prophets, the Buddha, Confucius (551–479 BCE), Socrates (d. 399 BCE)"),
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
     Y("~793 to 1066", 793, "Viking Age, the late Iron Age in Scandinavia"),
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
     Y("1517", 1517, "Protestant Reformation"),
     Y("1519 to 1522", 1519, "Magellan–Elcano expedition circles the globe"),
     Y("1543", 1543, "Copernicus publishes the Sun-centered model"),
     Y("1609 to 1610", 1609, "Galileo's telescope observations"),
     Y("~1650 to 1800", 1650, "Enlightenment"),
     Y("1687", 1687, "Newton's Principia"),
     Y("1712", 1712, "Newcomen steam engine")],
    // The industrial revolution
    [Y("~1760 to 1840", 1760, "Industrial Revolution, Britain first: coal, steam and factories tap ~300 million years of stored sunlight"),
     Y("1776", 1776, "Watt steam engines enter commercial use; American independence; Adam Smith's Wealth of Nations"),
     Y("1789", 1789, "French Revolution"),
     Y("1844", 1844, "Morse's telegraph line: information outruns people for the first time"),
     Y("1859", 1859, "First commercial oil well (Pennsylvania)"),
     Y("1865", 1865, "Maxwell's equations unify electricity, magnetism and light"),
     Y("1876 to 1882", 1876, "Telephone, practical light bulb, first central power station")],
    // Flight, war and the atom
    [Y("1903", 1903, "Wright brothers' powered flight"),
     Y("1905 and 1915", 1905, "Einstein's special and general relativity"),
     Y("1909 to 1913", 1909, "Haber–Bosch synthetic fertilizer, which now feeds roughly half of humanity"),
     Y("1914 to 1918", 1914, "World War I", effect: .flash),
     Y("1918 to 1920", 1918, "Influenza pandemic kills tens of millions", effect: .extinction(0.25)),
     Y("1927", 1927, "World population reaches 2 billion"),
     Y("1928", 1928, "Penicillin"),
     Y("1929", 1929, "Hubble shows the universe is expanding"),
     Y("1939 to 1945", 1939, "World War II, ~70 to 85 million dead", effect: .flash),
     Y("1945", 1945, "Nuclear weapons", effect: .flash),
     Y("1947", 1947, "Transistor"),
     Y("1956", 1956, "Patterson dates Earth to 4.55 billion years"),
     Y("1957", 1957, "Sputnik")],
    // The computer age
    [Y("1960s", 1960, "Green Revolution in crop yields"),
     Y("1965", 1965, "Cosmic microwave background discovered"),
     Y("1969", 1969, "Apollo 11 Moon landing; ARPANET, the internet's precursor"),
     Y("1970s", 1973, "The Standard Model of particle physics: every known particle and three of the four forces"),
     Y("1980", 1980, "Smallpox declared eradicated"),
     Y("1989 to 1991", 1989, "World Wide Web invented")],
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
