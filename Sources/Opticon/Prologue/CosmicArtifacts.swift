import AppKit
import SwiftUI

// MARK: - Which events get an artifact

/// For the events that most deserve it (from Microbial Earth on), a mock app on the make-believe
/// desktop that tells the story: a photo in Photos, a Finder folder of stone tools, the Bible in an
/// e-reader, Morse's first message in Messages, Snowball Earth in Weather, a mass extinction as
/// "Empty Trash?". Each plays out as you scroll through its event. Other events are left to the
/// notepad and the globe.
enum Artifact {
  case photo(String, title: String, date: String, place: String)
  case finder(String, [String], preview: String?)
  case book(String, String, String)
  /// Who, the conversation, when, and the app (Messages, or an older relative).
  case messages(String, [(mine: Bool, text: String)], String, app: String = "Messages")
  case safari(String)
  case weather(String, from: Int, to: Int, cold: Bool, String)
  case maps(String, String, String, String)
  case ledger(String, [(String, String)])
  case translate(String, String, String)
  case contact(String, String, [(String, String)], photo: String)
  /// A friend request popping up, on a social site of the 2000s: who it's from, a line about them,
  /// a few facts, their picture. It's accepted as the event goes on.
  case friendRequest(String, String, [(String, String)], photo: String)
  case findMy(String, String, String)
  case update(String, String, [String])
  case trash(String, [String])
  /// A calculator: what's keyed in, the answer, and what the calculator is called (its window's title).
  case calculator(String, String, String)
  /// Activity Monitor's Energy tab: where the power comes from, steam overtaking muscle.
  case activity
  /// Stocks: a price chart (ticker, name, (year, price) points, note).
  case stocks(String, String, [(Double, Double)], String)
  /// A news app's front page: masthead, then (date, headline) items. An item with no date is a
  /// paragraph of the article above it, set as body text.
  case news(String, [(String, String)])
  case textEdit(String, String)
  case music(String, String, photo: String)
  /// xtinction.com in a browser at event `k` of the Mesozoic: the feed scrolling on as things happen,
  /// then (at the impact) the asteroid's DM, in a window of its own, and the great unfollowing.
  case xtinction(Int)
  /// The asteroid's DM, in a browser window of its own (opened over xtinction.com at the impact).
  case xtinctionDM
  /// Rover, the helper dog from Microsoft Bob (1995), sitting on the desktop and offering to help.
  case rover
  case voiceMemo(String)
  case diff(String, String, String)
  case reminders(String, [String])
  case preview(String, photo: String)
  /// A video call: participants (symbol, name), and a chat line.
  case call(String, [(String, String)], String)
  /// Mail: from, subject, body.
  case mail(String, String, String)
  /// A code editor (dark, monospace, syntax-highlighted): file name, language, the code.
  case code(String, String, String)
  /// A print queue: the Gutenberg press working through the Bible, with the jobs before and after it.
  case printQueue
  /// A wallet app holding the first money: the Lydian coin in front, older kinds of money behind it.
  case wallet
  // Familiar kinds of app and site, each for one event (CosmicParodyApps.swift).
  case sealSign, homeListing, originSearch, classified, marketTerminal, datingCard, pullRequest, tripReceipt, caravanOrder
  /// More of the same (CosmicParodyApps2.swift): a one-star review, a Q&A site, a project plan, an old
  /// paint program, an app store's "What's New".
  case copperReview, fireQuestion, templeGantt, cavePaint, whatsNew, flatPack
  /// In place of photographs and update panels (CosmicParodyApps3.swift).
  case workAnniversary, airQuality, stepCounter, flightTracker, relativeMatch, launchSlide, farmingPaywall, glyphKeyboard, oracleConsole, closedPlace, revolutionShows
  /// The stone tools as a supply catalogue, with this many product families so far.
  case toolCatalog(Int)
  /// The Cambrian animals as a creature-collecting game (0: the explosion; 1: the Burgess Shale).
  case creatureDex(Int)
  /// The Black Death as a scareware popup.
  case plaguePopup
  /// The Principia as an open-courseware lecture video.
  case newtonLecture
  /// The Louisiana Purchase as a payment in a pay-your-friends app.
  case landPayment
  /// A mass extinction as a transfer to the professor in the creature-collecting game (0: Ordovician; 1: Permian).
  case dexTransfer(Int)
  /// One of the popups that open over the Black Death's warning.
  case plagueMini(Int)
  /// A terminal: the Ice Age's giant animals deleted one by one with a single careless command.
  case megafaunaTerminal
  /// The Great Pyramid drawn in four-viewport 3D modelling software (CosmicWindows.swift).
  case cad
  /// CosmicParodyApps4.swift: an image challenge, an air-quality reading, a crossing's status page; and
  /// Boltzmann's document turning into Shannon's (which isn't placed like the rest: see `Scenes.addArtifact`).
  case captcha, coalAir, bridgeStatus, entropyDoc
  /// The Moon as an insurance claim; life as an app from an unidentified developer.
  case moonClaim, gatekeeper
  /// A little farming game: plots of the first crops growing (stage 0), then the first herd in its
  /// pen as well (stage 1).
  case farmGame(Int)
  /// The Great Wall as a firewall's security alert: it has blocked the Xiongnu; allow access, or cancel.
  case wallAlert
  /// The French Revolution as a repository's history in a commit-graph viewer: the Ancien Régime at the
  /// bottom, branches for the National Assembly, the wars, the Terror and Napoleon, merging up to the Empire.
  case revolutionGit
  /// The Declaration of Independence being drafted in a shared online document: the committee's cursors
  /// in it at once, typing and editing.
  case declarationDoc
  /// A schematic editor with the circuit of the first telephone call: battery, liquid transmitter, the
  /// wire to the next room, the receiver.
  case telephoneSchematic
  /// A CAD program with a model of the 1903 Wright Flyer open, turning slowly.
  case flyerCAD
  /// The Late Bronze Age Collapse as a service status page: kingdom after kingdom goes from Operational
  /// to Outage, with the incident's updates below.
  case statusPage(Int = 1)
  /// The primates' family tree in a commit-graph viewer, grown as far as the event it's shown at (an
  /// event index of the age of mammals; see `PrimateGit.stages`).
  case primateGit(Int)
  /// Copernicus as a settings pane: "Centre of the universe" switched from Earth to Sun.
  case heliocentric
  /// The Columbian Exchange as a file transfer between the Old World and the New: crops and animals
  /// each way, and the diseases one way.
  case exchange
  /// The Phoenician alphabet as a typeface in a font manager: its 22 letters, and what it replaces.
  case fontBook
  /// Al-Khwarizmi's worked example (x² + 10x = 39, by completing the square) as a computer-algebra notebook.
  case notebook
  /// A board of pinned pictures and notes, "Cave wall ideas": Chauvet's lions among the animals that
  /// were painted, a bone flute, and tips on pigment and lighting.
  case pinboard
  /// Athenian democracy as a poll: this year's ostracism.
  case poll
  /// The thinkers of ~800 to 200 BCE in a group chat (they never met).
  case thinkersChat
  /// A LaTeX editor: file, author line, source lines, how they typeset (with _{…} and ^{…}), a caption.
  case latex(String, String, [String], [String], String)

  /// Which app this is: events using the same app share its window.
  var app: String {
    switch self {
    case .photo: return "photos"
    case .finder: return "finder"
    case .book(let t, _, _): return "books-" + t  // each book its own window
    case .messages(_, _, _, let app): return app.lowercased()
    case .safari: return "safari"
    case .weather(let place, _, _, _, _): return "weather-" + place  // each place its own window, side by side
    case .maps: return "maps"
    case .ledger: return "numbers"
    case .translate: return "translate"
    case .contact: return "contacts"
    case .friendRequest: return "friendrequest"
    case .findMy: return "findmy"
    case .update: return "update"
    case .trash: return "trash"
    case .calculator: return "calculator"
    case .activity: return "activity"
    case .stocks: return "stocks"
    case .news: return "news"
    case .textEdit(let t, _): return "textedit-" + t  // each document its own window
    case .music: return "music"
    case .voiceMemo: return "voicememos"
    case .diff: return "filemerge"
    case .reminders: return "reminders"
    case .preview: return "preview"
    case .call: return "call"
    case .mail: return "mail"
    case .latex: return "latex"
    case .code: return "code"
    case .flyerCAD: return "cad"
    case .telephoneSchematic: return "schematic"
    case .declarationDoc: return "shareddoc"
    case .revolutionGit, .primateGit: return "gitk"
    case .statusPage: return "status"
    case .poll: return "poll"
    case .thinkersChat: return "groupchat"
    case .pinboard: return "pinboard"
    case .notebook: return "notebook"
    case .fontBook: return "fontbook"
    case .heliocentric: return "settings"
    case .exchange: return "transfer"
    case .wallAlert: return "wallalert"
    case .printQueue: return "printqueue"
    case .wallet: return "wallet"
    case .sealSign: return "sealsign"
    case .homeListing: return "listing"
    case .originSearch: return "websearch"
    case .classified: return "classified"
    case .marketTerminal: return "market"
    case .datingCard: return "dating"
    case .pullRequest: return "pullrequest"
    case .tripReceipt: return "receipt"
    case .caravanOrder: return "order"
    case .megafaunaTerminal: return "terminal"
    case .copperReview: return "review"
    case .fireQuestion: return "qa"
    case .templeGantt: return "plan"
    case .cavePaint: return "paint"
    case .whatsNew: return "appstore"
    case .flatPack: return "preview"
    case .workAnniversary: return "network"
    case .airQuality: return "weather"
    case .stepCounter: return "fitness"
    case .flightTracker: return "flights"
    case .relativeMatch: return "relatives"
    case .launchSlide: return "keynote"
    case .farmingPaywall: return "paywall"
    case .glyphKeyboard: return "messages"
    case .oracleConsole: return "workbench"
    case .closedPlace: return "maps"
    case .revolutionShows: return "streaming"
    case .toolCatalog: return "catalog"
    case .creatureDex: return "creaturedex"
    case .plaguePopup: return "scareware"
    case .newtonLecture: return "courseware"
    case .landPayment: return "payments"
    case .dexTransfer: return "creaturedex"
    case .plagueMini(let n): return "scareware-\(n)"
    case .cad: return "cad"
    case .captcha: return "captcha"
    case .moonClaim: return "claim"
    case .gatekeeper: return "gatekeeper"
    case .coalAir: return "air"
    case .bridgeStatus: return "bridge"
    case .entropyDoc: return Artifact.carriedApp
    case .farmGame: return "farmgame"
    case .xtinction: return "xtinction"
    case .xtinctionDM: return "xtinction-dm"
    case .rover: return "rover"
    }
  }

  var title: String {
    switch self {
    case .photo: return "Photos"
    case .finder(let folder, _, _): return folder
    case .book(let t, _, _): return t
    case let .messages(who, _, _, app): return "\(app) — \(who)"
    case .safari: return "Safari"
    case .weather: return "Weather"
    // (A journey on foot is an activity in a fitness tracker, not directions.)
    case let .maps(_, _, mode, _): return mode == "Walking" ? "Strawva — Activity" : "Maps"
    case .ledger(let t, _): return "\(t).numbers"
    case .translate: return "Translate"
    case .contact: return "Contacts"
    case .friendRequest: return "Friend Request"
    case .findMy: return "Find My"
    case .update: return "Software Update"
    case .trash: return "Trash"
    case .calculator(_, _, let name): return name
    case .activity: return "Activity Monitor — Energy"
    case .stocks: return "Stocks"
    case .news(let masthead, _): return masthead
    case .textEdit(let t, _): return "\(t).txt"
    case .music: return "Music"
    case .voiceMemo: return "Voice Memos"
    case .diff: return "FileMerge"
    case .reminders: return "Reminders"
    case .preview(let t, _): return t
    case .call(let t, _, _): return t
    case .mail: return "Mail"
    case .latex(let file, _, _, _, _): return "TeX — \(file)"
    case .code(let file, _, _): return "\(file) — Code"
    case .flyerCAD: return "Flyer I.asm — Wright Cycle Works"
    case .telephoneSchematic: return "telephone.sch — Schematic Editor"
    case .declarationDoc: return "Declaration of Independence — Docs"
    case .revolutionGit: return "gitk: france"
    case .primateGit: return "gitk: primates"
    case .statusPage: return "Bronze Age Status"
    case .poll: return "Ostrakon — Polls"
    case .thinkersChat: return "Messages — New ways of thinking"
    case .pinboard: return "Pinstone — Cave wall ideas"
    case .notebook: return "Untitled-1.nb — Tungsten Language"
    case .fontBook: return "Font Book"
    case .heliocentric: return "System Settings"
    case .exchange: return "columbus — rsync — 104×28"
    case .wallAlert: return "Great Wall Security Alert"
    case .printQueue: return "Gutenberg Press — Print Queue"
    case .wallet: return "Wallet"
    case .sealSign: return "SealSign — Magna Carta.pdf"
    case .homeListing: return "Xillow — Çatalhöyük homes for sale"
    case .originSearch: return "how did life begin — Ooze Search"
    case .classified: return "primordial list: rooms & shares"
    case .marketTerminal: return "OIL Cmdty — Terminal"
    case .datingCard: return "Spark"
    case .pullRequest: return "Reform indulgences, and 94 other things · Pull Request #95"
    case .tripReceipt: return "Mageller"
    case .caravanOrder: return "Your Orders — Silk Road"
    case .megafaunaTerminal: return "sapiens — -zsh — 88×26"
    case .copperReview: return "Ea-nasir Fine Copper — Ur — yalp"
    case .fireQuestion: return "How do I make fire? — LogStackOverflow"
    case .templeGantt: return "Göbekli Tepe.plan"
    case .cavePaint: return "lascaux.bmp - Paint"
    case .whatsNew: return "App Store"
    case .flatPack: return "STÖNHENJ assembly instructions.pdf"
    case .workAnniversary: return "linkedbefore"
    case .airQuality: return "Air Quality"
    case .stepCounter: return "Fitness"
    case .flightTracker: return "SkyRadar — live"
    case .relativeMatch: return "23andUs — DNA Relatives"
    case .launchSlide: return "Launch Event.key"
    case .farmingPaywall: return "Farming Plus"
    case .glyphKeyboard: return "Messages"
    case .oracleConsole: return "Oracle Bone Database"
    case .closedPlace: return "Maps"
    case .revolutionShows: return "Tricolore — Home"
    case .toolCatalog: return "McMastodon-Carve"
    case .creatureDex: return "Cambrian GO"
    case .plaguePopup: return "WARNING!!! Your continent may be infected — PestScan 1347 (FREE)"
    case .newtonLecture: return "Lecture 2: Laws of Motion — Trinity OCW"
    case .landPayment: return "Vendôme"
    case .dexTransfer: return "Cambrian GO"
    case .plagueMini(let n): return PlagueMini.all[n % PlagueMini.all.count].title
    case .cad: return "great_pyramid_final_FINAL.3dm — Hippo 3D"
    case .captcha: return "Security check"
    case .moonClaim: return "Claim #1 — Giant Impact Mutual"
    case .gatekeeper: return "Gatekeeper"
    case .coalAir: return "Air Quality"
    case .bridgeStatus: return "Beringia Land Bridge — Crossing Status"
    case .entropyDoc: return "TeX — \(EntropyDoc.shannon.file)"
    case .farmGame: return "Farmvilla"
    case .xtinction: return "Xtinction — the everything app"
    case .xtinctionDM: return "Asteroid (@10km_rock) — Xtinction"
    case .rover: return "Rover"
    }
  }

  var size: CGSize {
    switch self {
    case .photo, .preview: return CGSize(width: 600, height: 440)
    case .finder: return CGSize(width: 620, height: 380)
    case .book: return CGSize(width: 440, height: 520)
    case .messages: return CGSize(width: 400, height: 410)
    case .safari: return CGSize(width: 620, height: 440)
    case .weather: return Artifact.weatherSize
    case .maps: return CGSize(width: 600, height: 420)
    case .ledger: return CGSize(width: 580, height: 330)
    case .translate: return CGSize(width: 580, height: 280)
    case .contact: return CGSize(width: 440, height: 420)
    case .friendRequest: return CGSize(width: 430, height: 290)
    case .findMy: return CGSize(width: 640, height: 420)
    case .update: return CGSize(width: 520, height: 340)
    case .trash: return CGSize(width: 520, height: 360)
    case .calculator: return CGSize(width: 260, height: 400)
    case .activity: return CGSize(width: 540, height: 280)
    case .stocks: return CGSize(width: 480, height: 340)
    case .news: return CGSize(width: 500, height: 420)
    case .textEdit: return CGSize(width: 540, height: 360)
    case .music: return CGSize(width: 520, height: 300)
    case .voiceMemo: return CGSize(width: 440, height: 260)
    case .diff: return CGSize(width: 640, height: 400)
    case .xtinction: return CGSize(width: 640, height: 720)  // the whole height of the scene (scaled to fit)
    case .xtinctionDM: return CGSize(width: 400, height: 430)
    case .rover: return CGSize(width: 430, height: 270)
    case .reminders: return CGSize(width: 360, height: 270)
    case .call: return CGSize(width: 600, height: 420)
    case .mail: return CGSize(width: 620, height: 380)
    case .latex, .entropyDoc: return CGSize(width: 680, height: 290)  // one size: Boltzmann's document turns into Shannon's in place
    case .code: return CGSize(width: 900, height: 640)  // big: it takes over the desk while it's open
    case .flyerCAD: return CGSize(width: 700, height: 470)
    case .telephoneSchematic: return CGSize(width: 660, height: 440)
    case .declarationDoc: return CGSize(width: 680, height: 360)
    case .revolutionGit, .primateGit: return CGSize(width: 700, height: 446)
    case .statusPage: return CGSize(width: 600, height: 520)
    case .poll: return CGSize(width: 460, height: 370)
    case .thinkersChat: return CGSize(width: 420, height: 500)
    case .pinboard: return CGSize(width: 620, height: 500)
    case .notebook: return CGSize(width: 560, height: 410)
    case .fontBook: return CGSize(width: 620, height: 310)
    case .heliocentric: return CGSize(width: 640, height: 330)
    case .exchange: return CGSize(width: 700, height: 420)
    case .wallAlert: return CGSize(width: 540, height: 372)
    case .printQueue: return CGSize(width: 560, height: 360)
    case .wallet: return CGSize(width: 360, height: 500)
    case .sealSign: return CGSize(width: 660, height: 400)
    case .homeListing: return CGSize(width: 660, height: 400)
    case .originSearch: return CGSize(width: 560, height: 420)
    case .classified: return CGSize(width: 520, height: 430)
    case .marketTerminal: return CGSize(width: 600, height: 420)
    case .datingCard: return CGSize(width: 340, height: 520)
    case .pullRequest: return CGSize(width: 600, height: 470)
    case .tripReceipt: return CGSize(width: 520, height: 500)
    case .caravanOrder: return CGSize(width: 600, height: 420)
    case .megafaunaTerminal: return CGSize(width: 640, height: 420)
    case .copperReview: return CGSize(width: 560, height: 430)
    case .fireQuestion: return CGSize(width: 600, height: 480)
    case .templeGantt: return CGSize(width: 720, height: 366)
    case .cavePaint: return CGSize(width: 640, height: 440)
    case .whatsNew: return CGSize(width: 520, height: 400)
    case .flatPack: return CGSize(width: 660, height: 472)
    case .workAnniversary: return CGSize(width: 460, height: 470)
    case .airQuality: return Artifact.weatherSize   // a weather card like the others
    case .stepCounter: return CGSize(width: 340, height: 350)
    case .flightTracker: return CGSize(width: 640, height: 380)
    case .relativeMatch: return CGSize(width: 520, height: 300)
    case .launchSlide: return CGSize(width: 900, height: 500)
    case .farmingPaywall: return CGSize(width: 380, height: 340)
    case .glyphKeyboard: return CGSize(width: 360, height: 440)
    case .oracleConsole: return CGSize(width: 720, height: 360)
    case .closedPlace: return CGSize(width: 420, height: 470)
    case .revolutionShows: return CGSize(width: 720, height: 390)
    case .toolCatalog: return CGSize(width: 700, height: 440)
    case .creatureDex: return CGSize(width: 350, height: 525)
    case .plaguePopup: return CGSize(width: 520, height: 236)
    case .newtonLecture: return CGSize(width: 640, height: 400)
    case .landPayment: return CGSize(width: 370, height: 480)
    case .dexTransfer: return CGSize(width: 350, height: 470)
    case .plagueMini: return CGSize(width: 290, height: 78)
    case .cad: return CGSize(width: 900, height: 580)
    case .captcha: return CGSize(width: 360, height: 500)
    case .moonClaim: return CGSize(width: 560, height: 452)
    case .gatekeeper: return CGSize(width: 300, height: 352)
    case .coalAir: return CGSize(width: 560, height: 330)
    case .bridgeStatus: return CGSize(width: 600, height: 400)
    case .farmGame: return CGSize(width: 600, height: 430)
    }
  }
}

extension Artifact {
  /// The app of the one window that stays open from one chapter into the next (see `Scenes.addArtifact`).
  static let carriedApp = "latex-carried"
  /// Every weather card is this shape (the early Earth's too, scaled down to fit under the globe).
  static let weatherSize = CGSize(width: 360, height: 440)

  /// What's written in this window beyond the strings it's made from (see `Artifacts.windowText`), for search.
  var searchText: [String] {
    switch self {
    case .statusPage: return BronzeStatus.searchText
    case .heliocentric: return HeliocentricSettings.searchText
    case .exchange: return ExchangeTransfer.searchText
    case .pinboard: return CaveBoard.searchText
    case .notebook: return AlJabrNotebook.searchText
    case .cad: return PyramidCAD.searchText
    case .captcha: return AnimalCaptcha.searchText
    case .moonClaim: return MoonClaim.searchText
    case .gatekeeper: return Gatekeeper.searchText
    case .coalAir: return CoalAir.searchText
    case .bridgeStatus: return BridgeStatus.searchText
    case .entropyDoc: return EntropyDoc.searchText
    case .flatPack: return FlatPack.searchText
    case .fontBook: return PhoenicianFont.searchText
    case .poll: return AthensPoll.searchText
    case .thinkersChat: return ThinkersChat.searchText
    case .primateGit(let stage): return PrimateGit.searchText(stage)
    case let .maps(from, to, mode, _):
      guard mode == "Walking", let a = MapsApp.activity(from, to) else { return [] }
      return ["Strawva", a.athlete, a.title, a.award, "Distance \(a.distance)", "Pace \(a.pace)"]
    case .revolutionGit: return RevolutionGit.searchText
    case .revolutionShows: return RevolutionShows.searchText
    case .toolCatalog: return ToolCatalog.searchText
    case .creatureDex: return CreatureDex.searchText
    case .newtonLecture: return NewtonLecture.searchText
    case .landPayment: return LandPayment.searchText
    case .dexTransfer: return DexTransfer.searchText
    // Windows whose wording is in their views: gathered by scripts/gen-prologue-search.py.
    case .findMy: return ParodySearch.text["FindMyApp"] ?? []
    case .weather(let place, _, _, _, _): return (WeatherApp.details[place] ?? []).flatMap { [$0.0, $0.2, $0.3] }
    case .sealSign: return ParodySearch.text["SealSignDoc"] ?? []
    case .homeListing: return ParodySearch.text["HomeListing"] ?? []
    case .originSearch: return ParodySearch.text["OriginSearch"] ?? []
    case .classified: return ParodySearch.text["Classified"] ?? []
    case .marketTerminal: return ParodySearch.text["MarketTerminal"] ?? []
    case .datingCard: return ParodySearch.text["DatingCard"] ?? []
    case .pullRequest: return ParodySearch.text["PullRequest"] ?? []
    case .tripReceipt: return ParodySearch.text["TripReceipt"] ?? []
    case .caravanOrder: return ParodySearch.text["CaravanOrder"] ?? []
    case .copperReview: return ParodySearch.text["CopperReview"] ?? []
    case .fireQuestion: return ParodySearch.text["FireQuestion"] ?? []
    case .templeGantt: return ParodySearch.text["TempleGantt"] ?? []
    case .cavePaint: return ParodySearch.text["CavePaint"] ?? []
    case .whatsNew: return ParodySearch.text["WhatsNew"] ?? []
    case .ledger: return ParodySearch.text["SheetApp"] ?? []
    case .workAnniversary: return ParodySearch.text["WorkAnniversary"] ?? []
    case .airQuality: return ParodySearch.text["AirQuality"] ?? []
    case .stepCounter: return ParodySearch.text["StepCounter"] ?? []
    case .flightTracker: return ParodySearch.text["FlightTracker"] ?? []
    case .relativeMatch: return ParodySearch.text["RelativeMatch"] ?? []
    case .launchSlide: return ParodySearch.text["LaunchSlide"] ?? []
    case .farmingPaywall: return ParodySearch.text["FarmingPaywall"] ?? []
    case .oracleConsole: return ParodySearch.text["OracleConsole"] ?? []
    case .closedPlace: return ParodySearch.text["ClosedPlace"] ?? []
    case .plaguePopup: return ParodySearch.text["PlaguePopup"] ?? []
    case .megafaunaTerminal: return ParodySearch.text["MegafaunaTerminal"] ?? []
    case .farmGame: return ParodySearch.text["FarmGame"] ?? []
    default: return Artifacts.windowText[app] ?? []
    }
  }
}

enum Artifacts {
  /// Documents' pages: warm paper, not a glaring white next to the dark apps.
  static let paper = Color(red: 0.96, green: 0.94, blue: 0.89)

  private static let tools16a = ["Lomekwi flake.stone", "Lomekwi hammerstone.stone"]
  private static let tools16b = tools16a + ["Oldowan chopper.stone", "Acheulean handaxe.stone"]
  private static let tools17a = tools16b + ["Levallois flake.stone"]
  private static let tools17b = tools17a + ["Arrowhead (Grotte Mandrin).stone"]
  private static let tools17c = tools17b + ["Bone needle.bone"]

  /// Chapter (index into `CosmicPrologue.chapters`) → event index → artifact.
  static let cambrian = ["Anomalocaris", "Opabinia", "Hallucigenia", "Wiwaxia", "Marrella", "Pikaia", "Trilobites", "Brachiopods", "Sponges", "Comb jellies", "Priapulid worms", "Lobopodians"]

  static let table: [Int: [Int: Artifact]] = [
    10: [
      1: .moonClaim,
    ],
    11: [
      0: .gatekeeper,
      7: .workAnniversary,
      13: .airQuality,
    ],
    12: [
      0: .classified,
      1: .reminders("Things that happened, 1.8–0.8 Ga", ["Not much", "Still not much", "Oxygen stays low", "Climate stays stable"]),
      2: .messages("Cyanobacterium", [(false, "hey, can I move in?"), (true, "what do you bring?"), (false, "I turn sunlight into sugar ☀️"),
                                       (true, "deal. you're a chloroplast now 🌱")], "~1.5 billion years ago"),
      7: .weather("Earth", from: 5, to: -50, cold: true, "Snowball Earth: ice to the equator"),
      8: .captcha,
      4: .datingCard,
    ],
    13: [
      0: .creatureDex(0),
      1: .whatsNew,
      3: .creatureDex(1),
      6: .dexTransfer(0),
      11: .stepCounter,
      14: .coalAir,
      16: .flightTracker,
      19: .relativeMatch,
      20: .dexTransfer(1),
    ],
    14: [
      5: .xtinction(5),
      0: .xtinction(0), 1: .xtinction(1), 2: .xtinction(2), 3: .xtinction(3), 7: .xtinction(7), 8: .xtinction(8),
      10: .xtinction(10), 12: .xtinction(12), 13: .xtinction(13), 15: .xtinction(15), 16: .xtinction(16),
    ],
    15: [
      2: .weather("Arctic Ocean", from: 10, to: 23, cold: false, "Paleocene–Eocene Thermal Maximum: +5 to 8 °C"),
      6: .weather("Antarctica", from: 10, to: -20, cold: true, "The Antarctic ice sheet forms"),
      13: .diff("human.genome", "chimpanzee.genome", "98.8% identical"),
      0: .primateGit(0), 5: .primateGit(5), 7: .primateGit(7), 8: .primateGit(8), 9: .primateGit(9), 10: .primateGit(10),
      11: .primateGit(11), 12: .primateGit(12),
      4: .messages("Pakicetus", [(false, "thinking of moving back to the sea"), (true, "we JUST got out"), (false, "the fish is better. also, I'm going to be enormous 🐋")], "~50 million years ago"),
    ],
    16: [
      2: .contact("Lucy", "Australopithecus afarensis · AL 288-1", [("lived", "~3.2 million years ago"), ("found", "24 November 1974, Hadar, Ethiopia"), ("height", "~1.1 m"), ("brain", "~400–500 cc"), ("named after", "“Lucy in the Sky with Diamonds”")], photo: "lucy"),
      4: .toolCatalog(2),
      6: .weather("Northern Hemisphere", from: 12, to: -5, cold: true, "The Quaternary ice ages begin"),
      9: .toolCatalog(4),
      12: .fireQuestion,
    ],
    17: [
      0: .launchSlide,
      1: .toolCatalog(5),
      6: .maps("Sunda", "Sahul (Australia)", "Boat", "≥ 90 km of open sea"),
      8: .toolCatalog(6),
      10: .call("Eurasia, ~50,000 years ago", [("camera-off", "Homo sapiens"), ("call-neanderthal", "Neanderthal"), ("call-denisovan", "Denisovan"), ("call-floresiensis", "Homo floresiensis"), ("call-luzonensis", "Homo luzonensis"), ("call-denny", "Denny (Neanderthal × Denisovan)")], "Today, non-Africans carry ~1–2% Neanderthal DNA; Papuans ~4–6% Denisovan."),
      11: .toolCatalog(7),
      13: .music("Flute", "Unknown, Hohle Fels, ~40,000 years ago", photo: "flute"),
      12: .megafaunaTerminal,
      16: .bridgeStatus,
      15: .friendRequest("Dog", "Canis familiaris · formerly a wolf", [("Lives near", "your fire, since ~30,000 to 15,000 years ago"),
                  ("Interests", "leftovers, the hunt, you"), ("Oldest grave", "Bonn-Oberkassel, ~14,000 years ago, buried with two people")], photo: "c-dog"),
      18: .cavePaint,
      19: .maps("Siberia", "the Americas", "Walking", "across Beringia"),
    ],
    18: [
      0: .weather("Fertile Crescent", from: 5, to: 18, cold: false, "The Holocene: a long, stable climate"),
      1: .templeGantt,
      2: .farmGame(0),
      3: .farmGame(1),
      4: .homeListing,
      5: .reminders("Crops, elsewhere", ["Rice (Yangtze)", "Maize (Mexico)", "Bananas (New Guinea)", "Millet (northern China)"]),
      9: .farmingPaywall,
      11: .ledger("Uruk accounts", [("Barley", "30 gur"), ("Sheep", "54"), ("Beer rations", "120 jars"), ("Workers", "18"), ("Dates", "5 gur")]),
      12: .findMy("Ötzi", "Tisenjoch, Ötztal Alps · 3,210 m", "Last seen ~3300 BCE · found 19 September 1991"),
    ],
    19: [
      3: .flatPack,
      6: .cad,
      9: .calculator("60 × 60", "3,600", "Babylonian Calculator"),
      10: .code("hammurabi.law", "Akkadian · Cuneiform", """
        // Code of Hammurabi, Babylon, c. 1754 BCE
        // (laws 196–199, after L. W. King's 1910 translation)

        law 196 {
          if man.putsOut(eye: of(.man)) {
            man.eye.putOut()          // an eye for an eye
          }
        }

        law 197 {
          if man.breaks(bone: of(.man)) {
            man.bone.break()
          }
        }

        law 198 {
          if man.putsOut(eye: of(.freedMan)) || man.breaks(bone: of(.freedMan)) {
            man.pay(gold: .mina(1))
          }
        }

        law 199 {
          if man.putsOut(eye: of(.slave)) || man.breaks(bone: of(.slave)) {
            man.pay(half: slave.value)
          }
        }
        """),
      11: .copperReview,
      12: .oracleConsole,
      14: .statusPage(0),
      15: .statusPage(1),
    ],
    20: [
      0: .statusPage(2),
      1: .fontBook,
      7: .poll,
      5: .wallet,
      10: .wallAlert,
      12: .caravanOrder,
      13: .mail("Imperator Caesar Augustus", "We’ve updated our terms of service", "Dear citizen,\n\nThe Republic is restored. Nothing is changing for you. The Senate still meets, the consuls are still elected, and I hold no office that did not exist before.\n\nI will simply also be First Citizen, commander of every legion, and, since this morning, “Augustus”. Please do not call me king.\n\nBy continuing to live here you accept these terms."),
      15: .book("The Bible (King James Version)", "John 1", "In the beginning was the Word, and the Word was with God, and the Word was God.\n\nThe same was in the beginning with God.\n\nAll things were made by him; and without him was not any thing made that was made.\n\nIn him was life; and the life was the light of men.\n\nAnd the light shineth in darkness; and the darkness comprehended it not."),
      16: .closedPlace,
    ],
    21: [
      3: .notebook,
      14: .printQueue,
      18: .pullRequest,
      19: .tripReceipt,
      20: .heliocentric,
      16: .exchange,
      23: .newtonLecture,
      9: .sealSign,
      11: .plaguePopup,
    ],
    22: [
      0: .activity,
      7: .marketTerminal,
      1: .declarationDoc,
      2: .revolutionShows,
      3: .landPayment,
      5: .messages("Baltimore", [(false, ".-- .... .- -   .... .- - ....   --. --- -..   .-- .-. --- ..- --. .... -"), (true, "huh?"), (false, "What hath God wrought"), (false, "Not bad for a portrait painter, eh? Twenty years at the easel and nobody wanted my Gallery of the Louvre.")], "Friday 24 May 1844", app: "iTelegraph"),
      12: .telephoneSchematic,
      13: .latex("boltzmann.tex", "Ludwig Boltzmann, 1877", [
        "S = k \\log W",
      ], ["S = k log W"], "Entropy counts the arrangements. It is carved on his gravestone in Vienna."),
      9: .news("The Press", [("Christchurch, 13 June 1863 · a letter signed Cellarius (Samuel Butler)", "Darwin among the Machines"),
                             ("", "Day by day, however, the machines are gaining ground upon us; day by day we are becoming more subservient to them; more men are daily bound down as slaves to tend them, more men are daily devoting the energies of their whole lives to the development of mechanical life."),
                             ("", "Every machine of every sort should be destroyed by the well-wisher of his species. Let there be no exceptions made, no quarter shown; let us at once go back to the primeval condition of the race."),
                             ("", "If it be urged that this is impossible under the present condition of human affairs, this at once proves that the mischief is already done, that our servitude has commenced in good earnest, that we have raised a race of beings whom it is beyond our power to destroy, and that we are not only enslaved but are absolutely acquiescent in our bondage.")]),
    ],
    23: [
      2: .calculator("N₂ + 3H₂", "2NH₃", "Haber-Bosch Calculator"),
      0: .flyerCAD,
      7: .photo("hubble", title: "Nearly every dot is a galaxy", date: "Hubble Ultra Deep Field · light up to 13 billion years old", place: "Hubble Space Telescope"),
      10: .photo("trinity", title: "Trinity", date: "16 July 1945, 5:29 am", place: "Jornada del Muerto, New Mexico"),
      14: .voiceMemo("Sputnik 1"),
      9: .book("What Is Life? · Erwin Schrödinger, 1944", "6. Order, Disorder and Entropy", "A living organism continually increases its entropy … and thus tends to approach the dangerous state of maximum entropy, which is death. It can only keep aloof from it, i.e. alive, by continually drawing from its environment negative entropy.\n\nWhat an organism feeds upon is negative entropy. Or, to put it less paradoxically, the essential thing in metabolism is that the organism succeeds in freeing itself from all the entropy it cannot help producing while alive."),
      12: .entropyDoc,  // (Boltzmann's document from the chapter before, still open: it turns into Shannon's)
    ],
    24: [
      3: .messages("Houston", [(false, "Houston, Tranquility Base here. The Eagle has landed."), (true, "Roger, Tranquility. We copy you on the ground. You got a bunch of guys about to turn blue. We're breathing again. Thanks a lot.")], "Sunday 20 July 1969, 20:17 UTC"),
      6: .safari("http://info.cern.ch/hypertext/WWW/TheProject.html"),
      7: .rover,
    ],
  ]

  /// What's written in the windows that are drawn by hand (not from the table's own strings), by app,
  /// so search finds it too. (Copied from the views: keep in step with them.)
  static let windowText: [String: [String]] = [
    "wallalert": ["The Great Wall has blocked some features of this horde", "The Great Wall has blocked some features of the Xiongnu on all northern and north-western frontiers.", "Name:", "Xiongnu", "Publisher:", "Modu Chanyu, steppe confederation", "Path:", "N:\\\\steppe\\\\ordos\\\\raid.exe", "Begun under Qin, 221 BCE, by joining older walls; rebuilt for 1,800 years. Allow the Xiongnu to communicate on these networks:", "Private networks, such as border markets and marriage alliances. The wall is already configured for this network type.", "Public networks, such as the Silk Road and the capital (not recommended because these networks often have silk and grain)", "What are the risks of allowing a horde through a wall?", "Allow access", "Cancel"],
    "printqueue": ["Gutenberg Press", "Mainz · movable metal type · about 6 pages an hour", "Biblia Latina (42 lines per page).pdf", "1,286 pages · 2 volumes · paper and vellum", "Printing", "Completed", "J. Gutenberg", "Türkenkalender for 1455.pdf", "6 leaves · a warning about the Turks, in German", "Waiting", "Indulgence form (fill in name).pdf", "1 page · thousands of copies · for Pope Nicholas V", "Completed 1454", "the Church", "Donatus, Ars minor.pdf", "28 pages · Latin grammar for schoolboys", "Ink: oil-based, lampblack", "Before this: one Bible, one scribe, about three years"],
    "wallet": ["Wallet", "Lydian stater", "Electrum (gold and silver) · Sardis", "KING ALYATTES", "•••• ~600 BCE", "⅓ stater = 4.7 g, stamped with a lion", "Paid: 1 stater · about a month's pay", "Hold near a merchant in Sardis to pay", "Silver by weight: the shekel", "Mesopotamia · from ~2500 BCE", "Cowrie shells", "China, India, Africa · from ~1200 BCE", "Spade and knife money", "Bronze · Zhou China · ~650 BCE", "Coming soon: Athens's silver owl (~510 BCE) · paper money, China (~1000 CE)"],
    "shareddoc": ["We hold these truths to be", "sacred & undeniable", ", that all men are created equal, that they are endowed by their Creator with certain unalienable Rights, that among these are Life, Liberty and the pursuit of Happiness.", "Franklin", "Adams", "Jefferson", "Declaration of Independence", "All changes saved · 4 July 1776", "Saving…", "Insert", "Format", "Tools", "Share", "Normal text", "Caslon", "Editing", "A Declaration by the Representatives of the UNITED STATES OF AMERICA, in General Congress assembled.", "Benjamin Franklin", "Replace: “sacred & undeniable” with “self-evident”", "✓ Accepted by Thomas Jefferson", "Suggestion"],
    "schematic": ["Z 1.40", "X 127.00  Y 88.90", "grid 1.27", "ERC: 0 errors, 0 warnings", "Battery", "Liquid transmitter", "needle on a diaphragm, in acid water", "Receiver", "magnet + reed", "Bell's laboratory", "Mr. Watson's room", "“Mr. Watson—come here—I want to see you.”", "heard, every word: he came", "Title: The first telephone call", "A. G. Bell · 5 Exeter Place, Boston", "Date: 1876-03-10   Rev: 1   Sheet 1/1"],
    "cad": ["Fully Defined", "Editing Assembly", "Span 12.29 m · Mass 274 kg · 12 hp", "Insert Components", "Linear Pattern", "Move Component", "Section View", "Measure", "Mass Properties", "Flow Simulation", "Assembly", "Layout", "Sketch", "Evaluate", "Simulation", "Flyer I  (Default)", "History", "Sensors", "Annotations", "Front Plane", "Top Plane", "Right Plane", "Origin", "Wing, upper <spruce, muslin>", "Wing, lower", "Strut ×18", "Elevator (canard)", "Rudder ×2", "Propeller ×2", "Engine, 4 cyl, 12 hp", "Pilot (prone)", "Mates", "12.29 m", "Kitty Hawk, 17 December 1903 · first flight: 12 s, 37 m"],
    "rover": ["Search the history of the universe", "Go back to the Big Bang", "Start recording my own history", "Nothing. Good dog.", "Hi, I'm Rover! What would you like to do?"],
    "activity": ["Steam engines (coal)", "Horses", "People", "Water wheels", "Windmills", "Memory", "Energy", "Network", "Process Name", "Energy Impact", "Steam", "1760 · Britain", "1840 · Britain: coal output up about fivefold"],
  ]

  /// Desktop notifications, for the few events that are best told as one: (app, symbol, message). Sparingly:
  /// one that only restates its event isn't worth the interruption.
  static let notifications: [Int: [Int: (String, String, String)]] = [
    6: [1: ("AirDrop", "dot.radiowaves.left.and.right", "“JWST” would like to share a photo of a galaxy. It was sent 13.5 billion years ago and has only just arrived.")],
    10: [1: ("Collision Alert", "exclamationmark.triangle.fill", "Mars-sized object Theia on course for impact.")],
    11: [4: ("Meteor Shower", "sparkles", "Heavy bombardment expected for the next few hundred million years."),
         5: ("Family Sharing", "person.2.fill", "Bacteria and Archaea now have separate accounts."),
         15: ("Weather", "sun.max.fill", "UV index lowered: the new ozone layer is up.")],
    12: [5: ("Messages", "message.fill", "Fungi joined the conversation."),
         9: ("Fitness", "figure.walk", "First animal to move with purpose: a burrowing worm."),
         10: ("Security Update", "shield.fill", "Skeletons are now available.")],
    13: [4: ("App Store", "square.grid.2x2.fill", "Hundreds of new sea creatures are available."),
         7: ("Security Update", "shield.fill", "Jaws are now available. Everything else: take note."),
         8: ("Find My", "location.fill", "A millipede was found on land: the first animal ashore."),
         12: ("Storage", "internaldrive.fill", "Reef builders deleted. About half of sea species are gone."),
         13: ("Fitness", "figure.walk", "Limbs unlocked: four of them."),
         15: ("Maps", "map.fill", "New supercontinent: Pangaea. All the land is now one place."),
         16: ("Air Traffic", "airplane", "First flight on Earth: insects take off.")],
    14: [5: ("Xtinction", "person.fill.xmark", "~75% of species have deactivated their accounts."),
         16: ("Xtinction", "envelope.fill", "@10km_rock: meet at Chicxulub? ☄️")],
    15: [1: ("Real Estate", "house.fill", "Now vacant: every niche the dinosaurs held."),
         3: ("Air Traffic", "airplane", "Bats: flight evolves for the fourth and last time.")],
    16: [1: ("Fitness", "figure.walk", "Stand goal met: Ardi walks upright (and still climbs)."),
         10: ("Population", "person.3.fill", "Breeding population: about 1,300?")],
    17: [2: ("Wardrobe", "tshirt.fill", "Clothing is now a thing. (We know because the lice moved in.)"),
         3: ("Wallet", "sparkles", "First jewellery: shell beads. Status is now visible."),
         9: ("Photos", "photo.fill", "New memory: a pig, painted on a cave wall in Sulawesi."),
         12: ("Terminal", "terminal.fill", "rm finished: most big mammals of Australia and the Americas removed. 2 could not be removed."),
         16: ("Farming On Hold", "thermometer.snowflake", "Farming will resume when Earth returns to normal temperature."),
         17: ("Home", "cup.and.saucer.fill", "Pottery: you can now boil soup.")],
    18: [7: ("Wallet", "crown.fill", "Gold. Some graves now hold far more of it than others."),
         10: ("Transport", "circle.dashed", "New: the wheel.")],
    19: [0: ("Supply Chain", "shippingbox.fill", "Bronze needs tin. Nearest tin: Afghanistan."),
         5: ("Home", "drop.fill", "Indus cities: now with drains and indoor bathrooms."),
         7: ("News", "crown.fill", "Sargon of Akkad: the first emperor of anything."),
         8: ("Transport", "car.fill", "Upgrade: the wheel now has spokes. And a horse.")],
    20: [4: ("Maps", "mappin.and.ellipse", "New place: Rome. Founders, by tradition: two brothers and a wolf."),
         8: ("Maps", "map.fill", "Alexander has named about twenty cities Alexandria."),
         14: ("Population", "person.3.fill", "About one person in four lives under Rome; about another one in four under the Han."),
         17: ("Calendar", "calendar", "Rome (western branch) has closed. The eastern branch stays open another 977 years.")],
    21: [5: ("Home", "flame.fill", "Alchemists looking for an elixir of immortality have invented gunpowder."),
         7: ("Compass", "location.north.fill", "Now pointing north."),
         10: ("Maps", "map.fill", "New Zealand reached. That was the last big one."),
         18: ("Comments", "text.bubble.fill", "Wittenberg: 95 comments were posted on a church door."),
         24: ("Hardware", "gearshape.fill", "Newcomen's engine burns coal to pump water out of coal mines.")],
    24: [3: ("Wi-Fi", "wifi", "Networks: UCLA, SRI, UCSB, Utah. First message sent: \"LO\". It crashed before \"LOGIN\"."),
         5: ("Health", "checkmark.seal.fill", "Smallpox eradicated."),
         8: ("Photos", "photo.on.rectangle", "Duplicate found: 1 sheep.")],
  ]
}

/// The pictures in the artifacts (Resources/Prologue), with their credits in credits.json.
enum ProloguePhotos {
  private static var cache: [String: NSImage] = [:]

  static func folder() -> URL? {
    if let u = Bundle.main.url(forResource: "Prologue", withExtension: nil) { return u }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/Prologue")
    return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
  }

  static func image(_ key: String) -> NSImage? {
    if let img = cache[key] { return img }
    guard let u = folder()?.appendingPathComponent("\(key).jpg"), let img = NSImage(contentsOf: u) else { return nil }
    cache[key] = img
    return img
  }

  struct Credit: Decodable { let title: String; let author: String; let license: String; let url: String }
  static let credits: [String: Credit] = {
    guard let u = folder()?.appendingPathComponent("credits.json"), let d = try? Data(contentsOf: u) else { return [:] }
    return (try? JSONDecoder().decode([String: Credit].self, from: d)) ?? [:]
  }()
}

// MARK: - The apps

/// An artifact `t` of the way through its event; if the app was showing something else before
/// (`previous`), that crossfades into this, as if the app moved on to the next thing.
struct ArtifactView: View {
  let artifact: Artifact
  let t: Double
  var previous: Artifact?

  var body: some View {
    ZStack {
      // (Not when the page simply scrolls on.)
      let fade = previous != nil && !Self.continuous(artifact)
      if let previous, fade, t < 0.2 { Self.content(previous, 1) }
      Self.content(artifact, t).opacity(fade ? smooth(t, 0.02, 0.15) : 1)
    }
  }

  static func continuous(_ a: Artifact) -> Bool {
    switch a {
    case .xtinction, .primateGit: return true  // (the page scrolls on; the history grows)
    default: return false
    }
  }

  @ViewBuilder
  static func content(_ artifact: Artifact, _ t: Double) -> some View {
    switch artifact {
    case let .photo(key, title, date, place): PhotosApp(key: key, title: title, date: date, place: place, t: t)
    case let .finder(folder, items, preview): FinderApp(folder: folder, items: items, preview: preview, t: t)
    case let .book(title, chapter, text): BooksApp(title: title, chapter: chapter, text: text, t: t)
    case let .messages(who, lines, when, app): MessagesApp(who: who, lines: lines, when: when, app: app, t: t)
    case .safari(let url): SafariApp(url: url, t: t)
    case let .weather(place, from, to, cold, note): WeatherApp(place: place, from: from, to: to, cold: cold, note: note, t: t)
    case let .maps(from, to, mode, eta): MapsApp(from: from, to: to, mode: mode, eta: eta, t: t)
    case let .ledger(title, rows): SheetApp(title: title, rows: rows, t: t)
    case let .translate(source, language, result): TranslateApp(source: source, language: language, result: result, t: t)
    case let .contact(name, subtitle, fields, photo): ContactApp(name: name, subtitle: subtitle, fields: fields, photo: photo, t: t)
    case let .friendRequest(name, subtitle, fields, photo): FriendRequest(name: name, subtitle: subtitle, fields: fields, photo: photo, t: t)
    case let .findMy(name, place, seen): FindMyApp(name: name, place: place, seen: seen, t: t)
    case let .update(name, version, notes): UpdateApp(name: name, version: version, notes: notes, t: t)
    case let .trash(message, items): TrashApp(message: message, items: items, t: t)
    case let .calculator(keys, result, name): CalculatorApp(keys: keys, result: result, rounds: name.hasPrefix("Babylonian"), t: t)
    case let .textEdit(title, text): TextEditApp(title: title, text: text, t: t)
    case .activity: ActivityApp(t: t)
    case let .stocks(ticker, name, points, note): StocksApp(ticker: ticker, name: name, points: points, note: note, t: t)
    case let .news(masthead, items): NewsApp(masthead: masthead, items: items, t: t)
    case let .music(track, artist, photo): MusicApp(track: track, artist: artist, photo: photo, t: t)
    case .xtinction(let stage): XtinctionApp(stage: stage, t: t)
    case .xtinctionDM: XtinctionApp(stage: XtinctionApp.dmStage, t: t, messages: true)
    case .rover: RoverView(t: t)
    case .voiceMemo(let title): VoiceMemoApp(title: title, t: t)
    case let .diff(a, b, verdict): DiffApp(a: a, b: b, verdict: verdict, t: t)
    case let .reminders(list, items): RemindersApp(list: list, items: items, t: t)
    case let .preview(doc, photo): PreviewApp(doc: doc, photo: photo, t: t)
    case let .call(_, people, chat): CallApp(people: people, chat: chat, t: t)
    case let .mail(from, subject, body): MailApp(from: from, subject: subject, text: body, t: t)
    case let .latex(file, author, source, typeset, caption): LatexApp(file: file, author: author, source: source, typeset: typeset, caption: caption, t: t)
    case let .code(file, language, code): CodeApp(file: file, language: language, code: code, t: t)
    case .flyerCAD: FlyerCAD(t: t)
    case .telephoneSchematic: TelephoneSchematic(t: t)
    case .declarationDoc: DeclarationDoc(t: t)
    case .revolutionGit: RevolutionGit(t: t)
    case .primateGit(let stage): PrimateGit(stage: stage, t: t)
    case .statusPage(let stage): BronzeStatus(stage: stage, t: t)
    case .poll: AthensPoll(t: t)
    case .thinkersChat: ThinkersChat(t: t)
    case .pinboard: CaveBoard(t: t)
    case .notebook: AlJabrNotebook(t: t)
    case .fontBook: PhoenicianFont(t: t)
    case .heliocentric: HeliocentricSettings(t: t)
    case .exchange: ExchangeTransfer(t: t)
    case .wallAlert: WallAlert(t: t)
    case .printQueue: PrintQueue(t: t)
    case .wallet: WalletApp(t: t)
    case .sealSign: SealSignDoc(t: t)
    case .homeListing: HomeListing(t: t)
    case .originSearch: OriginSearch(t: t)
    case .classified: Classified(t: t)
    case .marketTerminal: MarketTerminal(t: t)
    case .datingCard: DatingCard(t: t)
    case .pullRequest: PullRequest(t: t)
    case .tripReceipt: TripReceipt(t: t)
    case .caravanOrder: CaravanOrder(t: t)
    case .megafaunaTerminal: MegafaunaTerminal(t: t)
    case .copperReview: CopperReview(t: t)
    case .fireQuestion: FireQuestion(t: t)
    case .templeGantt: TempleGantt(t: t)
    case .cavePaint: CavePaint(t: t)
    case .whatsNew: WhatsNew(t: t)
    case .flatPack: FlatPack(t: t)
    case .workAnniversary: WorkAnniversary(t: t)
    case .airQuality: AirQuality(t: t)
    case .stepCounter: StepCounter(t: t)
    case .flightTracker: FlightTracker(t: t)
    case .relativeMatch: RelativeMatch(t: t)
    case .launchSlide: LaunchSlide(t: t)
    case .farmingPaywall: FarmingPaywall(t: t)
    case .glyphKeyboard: GlyphKeyboard(t: t)
    case .oracleConsole: OracleConsole(t: t)
    case .closedPlace: ClosedPlace(t: t)
    case .revolutionShows: RevolutionShows(t: t)
    case .toolCatalog(let stage): ToolCatalog(stage: stage, t: t)
    case .creatureDex(let stage): CreatureDex(stage: stage, t: t)
    case .plaguePopup: PlaguePopup(t: t)
    case .newtonLecture: NewtonLecture(t: t)
    case .landPayment: LandPayment(t: t)
    case .dexTransfer(let stage): DexTransfer(stage: stage, t: t)
    case .plagueMini(let n): PlagueMini(index: n)
    case .cad: PyramidCAD(t: t)
    case .captcha: AnimalCaptcha(t: t)
    case .moonClaim: MoonClaim(t: t)
    case .gatekeeper: Gatekeeper(t: t)
    case .coalAir: CoalAir(t: t)
    case .bridgeStatus: BridgeStatus(t: t)
    case .entropyDoc: EntropyDoc(t: t)
    case .farmGame(let stage): FarmGame(stage: stage, t: t)
    }
  }
}

private struct Sidebar<Content: View>: View {
  @ViewBuilder let content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 6) { content; Spacer() }
      .padding(12)
      .frame(width: 150)
      .frame(maxHeight: .infinity)
      .background(Desk.gray(0.16))
  }
}

private struct SidebarRow: View {
  let symbol: String
  let text: String
  var selected = false
  var body: some View {
    HStack(spacing: 7) {
      Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(.blue).frame(width: 16)
      Text(text).font(.system(size: 12)).foregroundStyle(Desk.text(0.9)).lineLimit(1)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 6).padding(.vertical, 4)
    .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Desk.text(0.14) : .clear))
  }
}

private struct PhotoImage: View {
  let key: String
  var fill = true
  var body: some View {
    if let img = ProloguePhotos.image(key) {
      Image(nsImage: img).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
    } else {
      Color(white: 0.2).overlay(Image(systemName: "photo").font(.system(size: 40)).foregroundStyle(.secondary))
    }
  }
}

private struct PhotosApp: View {
  let key, title, date, place: String
  let t: Double
  var body: some View {
    HStack(spacing: 0) {
      Sidebar {
        Text("Photos").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        SidebarRow(symbol: "photo.on.rectangle", text: "Library")
        // (Each picture comes up as a memory, the way Photos resurfaces old ones with a title of its own.)
        SidebarRow(symbol: "sparkles", text: "Memories", selected: true)
        SidebarRow(symbol: "mappin.and.ellipse", text: "Places")
        Text("Albums").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 8)
        SidebarRow(symbol: "rectangle.stack", text: "Earth's history")
      }
      ZStack(alignment: .bottomLeading) {
        GeometryReader { g in
          PhotoImage(key: key)
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
        }
        VStack(alignment: .leading, spacing: 3) {
          Text("MEMORY").font(.system(size: 9, weight: .bold)).kerning(1).foregroundStyle(.white.opacity(0.7))
          Text(title).font(.system(size: 17, weight: .bold)).fixedSize(horizontal: false, vertical: true)
          Label(date, systemImage: "calendar").font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
          Label(place, systemImage: "mappin.and.ellipse").font(.system(size: 11))
          if let c = ProloguePhotos.credits[key] {
            Text("\(c.author.isEmpty ? "Wikimedia Commons" : c.author) · \(c.license)").font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
          }
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
        .opacity(smooth(t, 0.15, 0.3))
        .offset(y: 20 * (1 - smooth(t, 0.15, 0.3)))
      }
      .background(Color.black)
    }
  }
}

private struct FinderApp: View {
  let folder: String
  let items: [String]
  let preview: String?
  let t: Double
  var body: some View {
    let shown = max(1, min(items.count, Int(Double(items.count) * smooth(t, 0.05, 0.7)) + (items.count > 6 ? 0 : 1)))
    let newest = shown - 1
    HStack(spacing: 0) {
      Sidebar {
        Text("Favorites").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        SidebarRow(symbol: "desktopcomputer", text: "Desktop")
        SidebarRow(symbol: "doc", text: "Documents")
        SidebarRow(symbol: "folder.fill", text: folder, selected: true)
        SidebarRow(symbol: "trash", text: "Trash")
      }
      VStack(spacing: 0) {
        HStack {
          Text("Name").font(.system(size: 11, weight: .semibold)).foregroundStyle(Desk.text)
          Spacer()
          Text("\(shown) items").font(.system(size: 11)).foregroundStyle(Desk.text(0.55))
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Desk.gray(0.2))
        // (Not a ScrollView: those draw nothing when the scene is rendered to an image, for copies and video.)
        VStack(spacing: 0) {
          ForEach(0..<shown, id: \.self) { k in
            HStack(spacing: 8) {
              Image(systemName: items[k].hasSuffix(".bone") ? "line.diagonal" : items[k].hasSuffix(".stone") ? "triangle.fill" : "doc.fill")
                .font(.system(size: 12)).foregroundStyle(k == newest ? .white : Color(red: 0.75, green: 0.65, blue: 0.5)).frame(width: 18)
              Text(items[k]).font(.system(size: 12)).foregroundStyle(Desk.text).lineLimit(1)
              Spacer()
              if k == newest { Text("New").font(.system(size: 9, weight: .bold)).foregroundStyle(Desk.text).padding(.horizontal, 5).padding(.vertical, 2).background(Capsule().fill(.blue)) }
            }
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(k == newest ? Color.blue.opacity(0.7) : (k % 2 == 0 ? Desk.text(0.03) : .clear))
          }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
      }
      .background(Desk.gray(0.12))
      if let preview {
        VStack(spacing: 8) {
          PhotoImage(key: preview, fill: false).frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 8))
          Text("Quick Look").font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(width: 200)
        .background(Desk.gray(0.15))
        .opacity(smooth(t, 0.3, 0.5))
      }
    }
  }
}

private struct BooksApp: View {
  let title, chapter, text: String
  let t: Double
  var body: some View {
    let chars = Array(text)
    let shown = Int(Double(chars.count) * smooth(t, 0.05, 0.85))
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(title).font(.system(size: 11)).foregroundStyle(Color(white: 0.45))
        Spacer()
        Image(systemName: "textformat.size").foregroundStyle(Color(white: 0.45))
      }
      Text(chapter).font(.system(size: 22, weight: .semibold, design: .serif)).foregroundStyle(Color(white: 0.12))
      // Read along: the text that's been "read" is dark, the rest light.
      (Text(String(chars.prefix(shown))).foregroundColor(Color(white: 0.1)) + Text(String(chars.dropFirst(shown))).foregroundColor(Color(white: 0.7)))
        .font(.system(size: 16, design: .serif)).lineSpacing(5)
      Spacer()
      HStack { Spacer(); Text("\(Int(1 + 3 * t)) of 1,189").font(.system(size: 10)).foregroundStyle(Color(white: 0.5)); Spacer() }
    }
    .padding(26)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color(red: 0.98, green: 0.96, blue: 0.9))
  }
}

private struct MessagesApp: View {
  let who: String
  let lines: [(mine: Bool, text: String)]
  let when: String
  var app = "Messages"
  let t: Double
  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: 4) {
        Circle().fill(LinearGradient(colors: [Color(white: 0.6), Color(white: 0.4)], startPoint: .top, endPoint: .bottom))
          .frame(width: 40, height: 40)
          .overlay(Text(String(who.prefix(1))).font(.system(size: 18, weight: .semibold)).foregroundStyle(Desk.text))
        Text(who).font(.system(size: 12, weight: .semibold)).foregroundStyle(Desk.text)
      }
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity)
      .background(Desk.gray(0.17))
      VStack(spacing: 10) {
        Text(when).font(.system(size: 10)).foregroundStyle(.secondary).padding(.top, 10)
        ForEach(Array(lines.enumerated()), id: \.offset) { k, line in
          let start = 0.1 + min(0.4, 0.68 / Double(max(1, lines.count - 1))) * Double(k)
          let typing = t > start && t < start + 0.15
          let shown = t >= start + 0.15
          if typing || shown {
            HStack {
              if line.mine { Spacer(minLength: 50) }
              Group {
                if shown { Text(line.text).font(.system(size: 14)) } else { Text("• • •").font(.system(size: 14, weight: .bold)).opacity(0.6) }
              }
              .foregroundStyle(Desk.text)
              .padding(.horizontal, 12).padding(.vertical, 8)
              .background(RoundedRectangle(cornerRadius: 16).fill(line.mine ? Color.blue : Desk.gray(0.28)))
              .scaleEffect(shown ? 1 : 0.9, anchor: line.mine ? .trailing : .leading)
              if !line.mine { Spacer(minLength: 50) }
            }
            if shown, line.mine, k == lines.lastIndex(where: { $0.mine }) {
              Text(k == lines.count - 1 ? "Delivered" : "Read").font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, -6).padding(.trailing, 4)
            }
          }
        }
        Spacer()
        HStack {
          Text(app == "Messages" ? "Message" : app).font(.system(size: 12)).foregroundStyle(.secondary)
          Spacer()
          Image(systemName: "arrow.up.circle.fill").font(.system(size: 16)).foregroundStyle(Desk.text(0.3))
        }
        .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 5)
        .background(Capsule().stroke(Desk.text(0.2)))
      }
      .padding(12)
    }
    .background(Desk.gray(0.1))
  }
}

private struct SafariApp: View {
  let url: String
  let t: Double
  var body: some View {
    let load = smooth(t, 0.05, 0.4)
    VStack(spacing: 0) {
      BrowserBar(url: url, secure: false, load: load)
      VStack(alignment: .leading, spacing: 12) {
        Text("World Wide Web").font(.custom("Times New Roman", size: 30).bold())
        Text("The WorldWideWeb (W3) is a wide-area hypermedia information retrieval initiative aiming to give universal access to a large universe of documents.")
          .font(.custom("Times New Roman", size: 15))
        ForEach(Array(["What's out there?", "Help", "Software Products", "Technical", "Bibliography", "People", "History"].enumerated()), id: \.offset) { k, link in
          Text(link).font(.custom("Times New Roman", size: 15)).foregroundStyle(.blue).underline()
            .opacity(smooth(t, 0.4 + 0.05 * Double(k), 0.45 + 0.05 * Double(k)))
        }
        Spacer()
      }
      .foregroundStyle(.black)
      .padding(24)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
      .opacity(smooth(t, 0.3, 0.45))
    }
    .background(Color.white)
  }
}

private struct WeatherApp: View {
  let place: String
  let from, to: Int
  let cold: Bool
  let note: String
  let t: Double
  /// The conditions under each place's temperature: what it measures, a symbol, the reading, a line about it.
  static let details: [String: [(String, String, String, String)]] = [
    "Earth": [("Ice cover", "snowflake", "Pole to equator", "The oceans freeze over, perhaps entirely"),
              ("Albedo", "sun.max", "Very high", "White ice sends the sunlight back, so it gets colder"),
              ("CO₂", "smoke.fill", "Building up", "Volcanoes keep going; no rain to wash it out"),
              ("Thaw", "thermometer.sun", "In ~60 Myr", "Once enough CO₂ collects. Then it happens again")],
    "Arctic Ocean": [("Sea surface", "water.waves", "Bath-warm", "Subtropical water at the pole"),
                     ("Ice caps", "snowflake.slash", "None", "No permanent ice anywhere on Earth"),
                     ("Carbon", "smoke.fill", "Thousands of Gt", "Released within a few thousand years"),
                     ("On shore", "leaf.fill", "Palms", "And relatives of crocodiles")],
    "Antarctica": [("CO₂", "arrow.down.right", "Falling", "Below what the ice needs to grow"),
                   ("Ice sheet", "snowflake", "Continent-wide", "Forests here until now"),
                   ("Ocean", "arrow.triangle.2.circlepath", "Circling", "A cold current now rings the continent"),
                   ("Sea level", "water.waves.and.arrow.down", "Dropping", "Tens of metres, into the ice")],
    "Northern Hemisphere": [("Ice sheets", "snowflake", "Advancing", "Across Canada and Scandinavia"),
                            ("Cycle", "arrow.triangle.2.circlepath", "41,000 yr", "Set by the tilt of Earth's axis"),
                            ("Sea level", "water.waves.and.arrow.down", "Up to −120 m", "At the coldest; land bridges open"),
                            ("Africa", "sun.dust.fill", "Drying", "Forest gives way to savanna")],
    "Fertile Crescent": [("Ice age", "checkmark.circle", "Over", "Ended about 11,700 years ago"),
                         ("Sea level", "water.waves.and.arrow.up", "+120 m", "Since the coldest; coasts redrawn"),
                         ("Seasons", "calendar", "Reliable", "For the first time in 100,000 years"),
                         ("Wild wheat", "leaf.fill", "Ripe", "A good time to stay in one place")],
  ]
  var body: some View {
    let temp = Int((Double(from) + Double(to - from) * smooth(t, 0.1, 0.8)).rounded())
    VStack(spacing: 6) {
      Text(place).font(.system(size: 22, weight: .medium))
      Text("\(temp)°").font(.system(size: 72, weight: .thin)).monospacedDigit()
      Label(cold ? "Snow" : to >= 22 ? "Hot and humid" : "Clear and mild", systemImage: cold ? "snowflake" : "sun.max.fill").font(.system(size: 14, weight: .medium))
      Text(note).font(.system(size: 12)).multilineTextAlignment(.center).opacity(0.85).padding(.horizontal, 20)
      Spacer(minLength: 8)
      if let tiles = Self.details[place] {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
          ForEach(Array(tiles.enumerated()), id: \.offset) { k, tile in
            VStack(alignment: .leading, spacing: 2) {
              Label(tile.0.uppercased(), systemImage: tile.1).font(.system(size: 8.5, weight: .semibold)).opacity(0.7)
              Text(tile.2).font(.system(size: 17, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
              Text(tile.3).font(.system(size: 9.5)).opacity(0.85).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(9).frame(maxWidth: .infinity, minHeight: 68, maxHeight: 68, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.15)))
            .opacity(smooth(t, 0.2 + 0.1 * Double(k), 0.3 + 0.1 * Double(k)))
          }
        }
        .padding(.horizontal, 16)
      }
      HStack(spacing: 14) {
        ForEach(0..<5, id: \.self) { k in
          VStack(spacing: 6) {
            Text(["Now", "+1k yr", "+10k", "+100k", "+1 Myr"][k]).font(.system(size: 10)).opacity(0.8)
            Image(systemName: cold ? (k < 2 ? "cloud.snow.fill" : "snowflake") : "sun.max.fill").font(.system(size: 16))
            Text("\(to + (cold ? -k * 2 : k))°").font(.system(size: 12, weight: .medium)).monospacedDigit()
          }
        }
      }
      .padding(.vertical, 10).frame(maxWidth: .infinity)
      .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.15)))
      .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 16)
    }
    .foregroundStyle(.white)
    .padding(.top, 18)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(LinearGradient(colors: cold ? [Color(red: 0.45, green: 0.6, blue: 0.85), Color(red: 0.75, green: 0.85, blue: 0.95)]
                                             : [Color(red: 0.95, green: 0.5, blue: 0.25), Color(red: 0.98, green: 0.75, blue: 0.4)],
                               startPoint: .top, endPoint: .bottom))
  }
}

private struct MapsApp: View {
  let from, to, mode, eta: String
  let t: Double

  /// Each journey's way, as (longitude, latitude) waypoints, unwrapped across the date line.
  static func route(_ from: String, _ to: String) -> [(Double, Double)] {
    switch (from, to) {
    case ("East Africa", "Java"):
      return [(38, 4), (41, 10), (43.4, 12.8), (46, 14), (50, 15.8), (54, 17.5), (57, 20), (58.5, 23), (60, 25.5), (64, 25.8), (67.5, 25),
              (70.5, 22.5), (73, 19), (75, 15), (77, 11), (79, 10), (80.5, 14), (82.5, 17), (86, 20.5), (89, 22.5), (92, 22), (94.5, 18),
              (97, 16), (98.5, 12), (99.5, 8), (101, 5), (103, 2), (104, -1), (106, -4.5), (108, -6.8), (110.5, -7.3)]
    case ("Sunda", "Sahul (Australia)"):
      return [(110, -7.4), (116, -8.6), (120, -9.5), (124.5, -9.8), (128, -12.5), (131, -15)]
    case ("East Africa", "Asia"):
      return [(38, 7), (41, 10.5), (43.4, 12.8), (46, 14), (50, 15.8), (54, 17.5), (57, 20), (58.5, 23), (60, 25.5), (64, 25.8), (67.5, 25.5),
              (72, 25), (77, 25), (83, 25.5), (88, 25), (93, 24.5), (97, 24), (100, 23)]
    case ("Siberia", "the Americas"):
      return [(135, 63), (155, 65), (172, 66), (191, 66), (203, 64), (212, 60), (225, 57), (233, 51), (237, 45), (244, 39)]
    case ("New Guinea", "Samoa"):
      return [(147, -6), (155, -6), (160, -9), (167, -15), (178, -18), (184.5, -21), (188.3, -13.8)]
    case ("Chang'an", "Rome"):
      return [(108.9, 34.3), (103.8, 36.1), (94.7, 40.1), (82, 41.5), (75.9, 39.5), (67, 39.7), (59.6, 36.3), (51.4, 35.7), (44.4, 33.3),
              (38, 35), (35.8, 34.5), (28, 35), (20, 37.5), (15.6, 38.2), (12.5, 41.9)]
    case ("Tahiti", "Hawaii"):
      return [(-149.4, -17.6), (-150.5, -8), (-152.5, 2), (-154.5, 12), (-155.5, 19.6)]
    case ("Palos, Spain", "the Bahamas"):
      return [(-6.9, 37.2), (-12, 32), (-17.2, 28.1), (-30, 27), (-50, 26.5), (-66, 25.5), (-74.5, 24.1)]
    case ("Seville", _):  // westward around the world, home from the east (same place, a world over)
      return [(-6, 37.4), (-17, 28), (-25, 10), (-35, -8), (-40, -23), (-55, -38), (-66, -52.5), (-75, -53), (-82, -40), (-100, -20), (-140, -5),
              (-180, 10), (-215.2, 13.4), (-236, 10.3), (-232.6, 0.8), (-236, -9), (-250, -12), (-280, -22), (-320, -36), (-341.5, -35.5),
              (-352, -22), (-365, -2), (-382, 12), (-380, 28), (-366, 37.4)]
    default:
      return [(0, 0), (20, 10)]
    }
  }
  /// A journey on foot, as a fitness tracker would log it: who, what they called it, how far, how fast,
  /// and what it earned. (Distances are along the route drawn; the pace is that over the time it took.)
  struct Activity {
    let athlete, title, distance, time, pace, award: String
  }
  static func activity(_ from: String, _ to: String) -> Activity? {
    switch (from, to) {
    case ("East Africa", "Java"):
      return Activity(athlete: "Homo erectus", title: "Morning Walk (went a bit further than planned)", distance: "13,000 km", time: "200,000 yr",
                      pace: "65 m / yr", award: "First hominin out of Africa")
    case ("East Africa", "Asia"):
      return Activity(athlete: "Homo sapiens", title: "Out, and not back", distance: "9,000 km", time: "10,000 yr",
                      pace: "0.9 km / yr", award: "Beat Homo erectus on this segment by 190,000 years")
    case ("Siberia", "the Americas"):
      return Activity(athlete: "The first Americans", title: "Walk across a land bridge (closing soon)", distance: "11,000 km", time: "a few thousand yr",
                      pace: "a few km / yr", award: "Local Legend: Beringia. The segment floods in 5,000 years")
    default:
      return nil
    }
  }
  private static let strive = Color(red: 0.99, green: 0.32, blue: 0.0)

  var body: some View {
    let go = smooth(t, 0.1, 0.85)
    let activity = mode == "Walking" ? Self.activity(from, to) : nil
    let line: Color = activity != nil ? Self.strive : .blue
    ZStack(alignment: .bottom) {
      Canvas { ctx, size in
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.66, green: 0.81, blue: 0.93)))
        // Mercator, fitted around the route (above the card at the bottom).
        let way = Self.route(from, to)
        let merc = { (lat: Double) in log(tan(.pi / 4 + max(-80, min(80, lat)) * .pi / 360)) * 180 / .pi }
        var lo = (x: way.map(\.0).min()!, y: way.map { merc($0.1) }.min()!)
        var hi = (x: way.map(\.0).max()!, y: way.map { merc($0.1) }.max()!)
        let minSpan = 24.0
        if hi.x - lo.x < minSpan { let c = (lo.x + hi.x) / 2; lo.x = c - minSpan / 2; hi.x = c + minSpan / 2 }
        if hi.y - lo.y < minSpan * 0.6 { let c = (lo.y + hi.y) / 2; lo.y = c - minSpan * 0.3; hi.y = c + minSpan * 0.3 }
        let view = CGRect(x: 30, y: 36, width: size.width - 60, height: size.height - 36 - 96)
        let k = min(Double(view.width) / (hi.x - lo.x), Double(view.height) / (hi.y - lo.y))
        let cx = (lo.x + hi.x) / 2, cy = (lo.y + hi.y) / 2
        let pt = { (lon: Double, lat: Double) in
          CGPoint(x: Double(view.midX) + (lon - cx) * k, y: Double(view.midY) - (merc(lat) - cy) * k)
        }
        // Visible longitudes and latitudes, to skip land far off screen (drawn again a world
        // away when the route crosses the date line).
        let lonLo = cx - Double(size.width) / 2 / k - 2, lonHi = cx + Double(size.width) / 2 / k + 2
        var land = Path()
        for shift in [-720.0, -360, 0, 360] where lonHi > -180 + shift && lonLo < 180 + shift {
          for poly in WorldLand.polygons {
            guard let first = poly.points.first, first.0 + shift > lonLo - 20, first.0 + shift < lonHi + 20 else { continue }
            land.addLines(poly.points.map { pt($0.0 + shift, $0.1) })
            land.closeSubpath()
          }
        }
        ctx.fill(land, with: .color(Color(red: 0.94, green: 0.92, blue: 0.86)))
        ctx.stroke(land, with: .color(Color(red: 0.82, green: 0.8, blue: 0.72).opacity(0.0)), lineWidth: 0.5)
        // The route, smoothed through its waypoints.
        let ps = way.map { pt($0.0, $0.1) }
        var route = Path()
        route.move(to: ps[0])
        for n in 1..<ps.count {
          if n == ps.count - 1 { route.addQuadCurve(to: ps[n], control: n > 1 ? ps[n - 1] : ps[n]) ; break }
          let mid = CGPoint(x: (ps[n].x + ps[n + 1].x) / 2, y: (ps[n].y + ps[n + 1].y) / 2)
          if n == 1 { route.addLine(to: CGPoint(x: (ps[0].x + ps[1].x) / 2, y: (ps[0].y + ps[1].y) / 2)) }
          route.addQuadCurve(to: mid, control: ps[n])
        }
        let sea = mode != "Walking" && mode != "Caravan"
        ctx.stroke(route, with: .color(.white), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
        ctx.stroke(route, with: .color(line.opacity(0.18)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round, dash: sea ? [2, 9] : []))
        ctx.stroke(route.trimmedPath(from: 0, to: go), with: .color(line), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        let a = ps.first!, b = ps.last!
        ctx.fill(Path(ellipseIn: CGRect(x: a.x - 7, y: a.y - 7, width: 14, height: 14)), with: .color(.green))
        ctx.fill(Path(ellipseIn: CGRect(x: b.x - 7, y: b.y - 7, width: 14, height: 14)), with: .color(.red))
        if let tip = route.trimmedPath(from: 0, to: max(0.001, go)).currentPoint {
          ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 9, y: tip.y - 9, width: 18, height: 18)), with: .color(.white))
          ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 6, y: tip.y - 6, width: 12, height: 12)), with: .color(line))
        }
        func label(_ text: String, at p: CGPoint, below: Bool) {
          let t = ctx.resolve(Text(text).font(.system(size: 12, weight: .semibold)).foregroundColor(.black))
          let m = t.measure(in: CGSize(width: 300, height: 40))
          let c = CGPoint(x: min(max(p.x, m.width / 2 + 8), size.width - m.width / 2 - 8), y: p.y + (below ? 20 : -20))
          ctx.fill(Path(roundedRect: CGRect(x: c.x - m.width / 2 - 6, y: c.y - m.height / 2 - 2, width: m.width + 12, height: m.height + 4), cornerRadius: 6),
                   with: .color(.white.opacity(0.85)))
          ctx.draw(t, at: c)
        }
        let loop = hypot(a.x - b.x, a.y - b.y) < 30
        label(from, at: a, below: false)
        if !loop { label(to, at: b, below: b.y > a.y) }
      }
      if let a = activity {
        // The activity: who and what, then the numbers, then what it earned once it's done.
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 9) {
            Image(systemName: "figure.walk").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
              .frame(width: 30, height: 30).background(Circle().fill(Self.strive))
            VStack(alignment: .leading, spacing: 0) {
              Text(a.athlete).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(white: 0.4))
              Text(a.title).font(.system(size: 14, weight: .bold)).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Label(go < 1 ? "Recording" : "Kudos", systemImage: go < 1 ? "record.circle" : "hand.thumbsup.fill")
              .font(.system(size: 10, weight: .semibold)).foregroundStyle(go < 1 ? Self.strive : .white)
              .padding(.horizontal, 9).frame(height: 22)
              .background(Capsule().fill(go < 1 ? Color.clear : Self.strive)).overlay(Capsule().stroke(Self.strive))
          }
          HStack(alignment: .top, spacing: 22) {
            ForEach([("Distance", a.distance), ("Time", a.time), ("Pace", a.pace)], id: \.0) { stat in
              VStack(alignment: .leading, spacing: 0) {
                Text(stat.0).font(.system(size: 9)).foregroundStyle(Color(white: 0.45))
                Text(stat.1).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black)
              }
            }
            Spacer(minLength: 0)
          }
          Label(a.award, systemImage: "trophy.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(Self.strive).lineLimit(1).minimumScaleFactor(0.8)
            .opacity(smooth(t, 0.82, 0.92))
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
        .padding(10)
      } else {
      HStack(spacing: 12) {
        Image(systemName: mode == "Walking" ? "figure.walk" : mode == "Caravan" ? "shippingbox.fill" : mode == "Around the world" ? "globe" : "sailboat.fill")
          .font(.system(size: 20)).foregroundStyle(.white).frame(width: 40, height: 40).background(Circle().fill(.blue))
        VStack(alignment: .leading, spacing: 2) {
          Text(eta).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
          Text("\(mode) · \(from) → \(to)").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
        }
        Spacer()
        Text(go < 1 ? "Go" : "Arrived").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
          .padding(.horizontal, 14).padding(.vertical, 7).background(Capsule().fill(go < 1 ? Color.green : .gray))
      }
      .padding(12)
      .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.15)))
      .padding(12)
      }
    }
  }
}

/// xtinction.com, the everything app, late in the Cretaceous: the dinosaurs posting away (while
/// the Deccan Traps erupt), then a DM from an asteroid, and unfollowing everyone who won't make it
/// from the cards over their names in the feed.
/// (The birds stay: they're the dinosaurs that survive.)
struct XtinctionApp: View {
  let stage: Int
  let t: Double
  /// The window the asteroid's DM opens in: just the conversation, no sidebar.
  var messages = false

  struct Account { let name, handle, image: String; var survives = false; var note: String? = nil }
  static let following: [Account] = [
    Account(name: "T. rex", handle: "@apex_rex", image: "x-trex"),
    Account(name: "Triceratops", handle: "@trike_life", image: "x-triceratops"),
    Account(name: "Velociraptor", handle: "@raptor_ceo", image: "x-velociraptor"),
    Account(name: "Pteranodon", handle: "@wingspan7m", image: "x-pteranodon"),
    Account(name: "Mosasaurus", handle: "@deep_end", image: "x-mosasaurus"),
    Account(name: "Ammonite", handle: "@coiled", image: "x-ammonite"),
    Account(name: "Little Bird", handle: "@tiny_dino", image: "x-bird", survives: true, note: "birds are dinosaurs too 🐦"),
  ]
  /// The extinctions, as unfollowings: who goes (and who stays) at each. Each has a post in the feed.
  static let culls: [Int: [Account]] = [
    // End-Triassic.
    5: [
      Account(name: "Conodont", handle: "@conodont", image: "x-conodont", note: nil),
      Account(name: "Phytosaur", handle: "@not_a_croc", image: "x-phytosaur"),
      Account(name: "Metoposaurus", handle: "@big_amphibian", image: "x-metoposaurus"),
      Account(name: "Eoraptor", handle: "@eoraptor", image: "x-eoraptor", survives: true, note: "dinosaurs: suddenly in charge 🦖"),
      Account(name: "Morganucodon", handle: "@tiny_mammal", image: "x-morganucodon", survives: true, note: "still on the night shift 🌙"),
    ],
    // End-Cretaceous.
    dmStage: following,
    // The Ice Age megafauna, as people spread (Stone Age).
    iceAge: [
      Account(name: "Woolly mammoth", handle: "@mammuthus", image: "x-mammoth"),
      Account(name: "Ground sloth", handle: "@megatherium", image: "x-sloth"),
      Account(name: "Cave bear", handle: "@ursus_spelaeus", image: "x-cavebear"),
      Account(name: "Sabre-tooth", handle: "@smilodon", image: "x-smilodon"),
      Account(name: "Diprotodon", handle: "@giant_wombat", image: "x-diprotodon"),
      Account(name: "Wolf", handle: "@canis_lupus", image: "x-wolf", survives: true, note: "became your dog 🐕"),
    ],
  ]
  /// The Ice Age cull's stage (apart from the Mesozoic's events).
  static let iceAge = 100

  var body: some View {
    let load = stage == Self.posts.first!.stage || stage == Self.iceAge || messages ? smooth(t, 0.02, messages ? 0.1 : 0.2) : 1
    VStack(spacing: 0) {
      BrowserBar(url: messages ? "xtinction.com/messages/10km_rock" : "xtinction.com/home", load: load)
      if messages {
        dm.background(Color.black)
      } else {
        HStack(spacing: 0) {
          sidebar
          Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
          // (Pinned to the top and cut off at the bottom, however long the page. The asteroid's DM is in
          // a window of its own, and the unfollowing happens right here in the feed.)
          Color.black.overlay(alignment: .top) { feed }
          .clipped()
        }
        .background(Color.black)
      }
    }
    .foregroundStyle(.white)
  }

  private var sidebar: some View {
    VStack(spacing: 22) {
      Image(systemName: "xmark").font(.system(size: 19, weight: .black))
      ForEach(Array(["house.fill", "magnifyingglass", "bell", "envelope", "person"].enumerated()), id: \.offset) { k, icon in
        Image(systemName: icon).font(.system(size: 17))
          .foregroundStyle(k == 0 ? Color.blue : .white)
          .overlay(alignment: .topTrailing) {
            if k == 3 && stage == Self.dmStage - 1 && t > 0.85 {
              Circle().fill(Color.blue).frame(width: 9, height: 9).offset(x: 4, y: -3)
            }
          }
      }
      Spacer()
    }
    .padding(.top, 12).frame(width: 52)
  }

  private func avatar(_ image: String, _ size: CGFloat) -> some View {
    Group {
      if let img = ProloguePhotos.image(image) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) } else { Color.gray }
    }
    .frame(width: size, height: size).clipShape(Circle())
  }

  /// The card that opens over a name in the feed: who it is and a Following button, which turns to
  /// Unfollow under the pointer and to Follow once clicked. A survivor's is left alone.
  private func card(_ u: Turn) -> some View {
    let p = (t - u.from) / u.length
    let state = u.who.survives || p < 0.5 ? 0 : p < 0.65 ? 1 : 2
    return VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top) {
        avatar(u.who.image, 44)
        Spacer()
        Text(["Following", "Unfollow", "Follow"][state]).font(.system(size: 11, weight: .bold))
          .foregroundStyle(state == 2 ? Color.black : state == 1 ? .red : .white)
          .padding(.horizontal, 12).padding(.vertical, 5)
          .background(Capsule().fill(state == 2 ? Color.white : state == 1 ? Color.red.opacity(0.15) : .clear))
          .overlay(Capsule().strokeBorder(state == 1 ? Color.red.opacity(0.6) : Color.white.opacity(state == 2 ? 0 : 0.35)))
      }
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 4) {
          Text(state == 2 ? "Blocked: \(u.who.name)" : u.who.name).font(.system(size: 13, weight: .bold))
          Image(systemName: "checkmark.seal.fill").font(.system(size: 10)).foregroundStyle(.blue)
        }
        Text(u.who.handle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
      }
      if let note = u.who.note { Text(note).font(.system(size: 12)) }
    }
    .padding(12).frame(width: 240, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 14).fill(Color.black))
    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.22)))
    .shadow(color: .white.opacity(0.22), radius: 8)
    .opacity(smooth(p, 0.2, 0.35) * (1 - smooth(p, 0.88, 1)))
  }

  private func post(_ p: Post, shown: Double, unfollowed: Bool = false) -> some View {
    let who = p.image.map { Account(name: p.name, handle: p.handle, image: $0) }
    let name = p.name, handle = p.handle, text = p.text, photo = p.photo, stats = p.likes
    let symbol: String? = nil
    return HStack(alignment: .top, spacing: 10) {
      if let who { avatar(who.image, 36) } else {
        Image(systemName: symbol ?? (p.handle == "@the_colony" ? "ant.fill" : "flame.fill")).font(.system(size: 16)).foregroundStyle(.white)
          .frame(width: 36, height: 36).background(Circle().fill(LinearGradient(colors: p.handle == "@the_colony" ? [Color(white: 0.45), Color(white: 0.2)] : [.orange, .red], startPoint: .top, endPoint: .bottom)))
      }
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 4) {
          Text(unfollowed ? "Blocked: \(name)" : name).font(.system(size: 12, weight: .bold))
          Image(systemName: "checkmark.seal.fill").font(.system(size: 10)).foregroundStyle(.blue)
          Text("\(handle) · \(p.when)").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
        }
        Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        if let photo, let img = ProloguePhotos.image(photo) {
          Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(height: 130).frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        HStack(spacing: 22) {
          Label("", systemImage: "bubble.left"); Label("", systemImage: "arrow.2.squarepath"); Label(stats, systemImage: "heart")
        }
        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).labelStyle(.titleAndIcon)
      }
    }
    .padding(.horizontal, 12).padding(.vertical, 9)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .frame(height: p.height, alignment: .top)
    .saturation(unfollowed ? 0 : 1)
    .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
    .opacity(shown * (unfollowed ? 0.4 : 1)).offset(y: 10 * (1 - shown))
  }

  /// A post, and the event it goes up at.
  struct Post {
    let stage: Int
    let name, handle: String
    let image: String?  // nil: the Deccan Traps' flame
    let when, text: String
    var photo: String? = nil
    let likes: String
    var height: CGFloat { photo == nil ? 84 : 230 }
  }
  static let dmStage = 16
  static let posts: [Post] = [
    Post(stage: 0, name: "Ichthyosaur", handle: "@back2sea", image: "x-ichthyosaur", when: "248 Ma", text: "reptile, but make it ocean 🌊 legs are so Permian", likes: "8.2K"),
    Post(stage: 1, name: "Eoraptor", handle: "@eoraptor", image: "x-eoraptor", when: "231 Ma", text: "f1rst p0st!!1 🦖", likes: "12"),
    Post(stage: 2, name: "Pterosaur", handle: "@wingspan7m", image: "x-pteranodon", when: "228 Ma", text: "WE CAN FLY. first vertebrates in the air, no big deal 🪽", likes: "3.4K"),
    Post(stage: 3, name: "Conodont", handle: "@conodont", image: "x-conodont", when: "210 Ma", text: "300 million years of being mostly teeth. feeling good about the next 300 🦷", likes: "5.1K"),
    Post(stage: 3, name: "Phytosaur", handle: "@not_a_croc", image: "x-phytosaur", when: "208 Ma", text: "for the last time: NOT a crocodile 🐊", likes: "940"),
    Post(stage: 3, name: "Metoposaurus", handle: "@big_amphibian", image: "x-metoposaurus", when: "206 Ma", text: "is it me or is the pond lower every year 💧", likes: "310"),
    Post(stage: 3, name: "Morganucodon", handle: "@tiny_mammal", image: "x-morganucodon", when: "205 Ma", text: "night shift again 🌙 hiding from dinosaurs til further notice. someday this will pay off", likes: "88"),
    Post(stage: 7, name: "Brachiosaurus", handle: "@long_neck", image: "x-brachiosaurus", when: "152 Ma", text: "can't see my feet from up here. is something biting them? 🐜", likes: "21K"),
    Post(stage: 7, name: "Ant", handle: "@the_colony", image: nil, when: "150 Ma", text: "we're a superorganism now. we will outlast all of you", likes: "1M"),
    Post(stage: 8, name: "Morganucodon", handle: "@tiny_mammal", image: "x-morganucodon", when: "160 Ma", text: "family update: the kids are splitting into placentals and marsupials 👶🦘", likes: "240"),
    Post(stage: 10, name: "Archaeopteryx", handle: "@archae0pteryx", image: "x-archaeopteryx", when: "150 Ma", text: "feathered, flying, technically a dinosaur. ask me anything 🪶", likes: "45K"),
    Post(stage: 12, name: "Bee", handle: "@buzz", image: "x-bee", when: "100 Ma", text: "flowers EVERYWHERE now 🌸 best era ever, no notes", likes: "9.9K"),
    Post(stage: 13, name: "Titanosaur", handle: "@long_neck", image: "x-brachiosaurus", when: "70 Ma", text: "pov: 66 million years from now someone finds grass in my poop and calls it science 💩", likes: "33K"),
    Post(stage: 15, name: "T. rex", handle: "@apex_rex", image: "x-trex", when: "67 Ma", text: "arms day 💪 (it's every day)", likes: "41K"),
    Post(stage: 15, name: "Triceratops", handle: "@trike_life", image: "x-triceratops", when: "66 Ma", text: "golden hour with the herd 🌿 #LateCretaceous", photo: "x-post", likes: "88K"),
    Post(stage: 15, name: "Velociraptor", handle: "@raptor_ceo", image: "x-velociraptor", when: "66 Ma", text: "Feathers are the future. A thread 🧵 1/47", likes: "2.1K"),
    Post(stage: 15, name: "Mosasaurus", handle: "@deep_end", image: "x-mosasaurus", when: "66 Ma", text: "top of the food chain, bottom of the sea 🌊 nothing can touch me", likes: "19K"),
    Post(stage: 15, name: "Ammonite", handle: "@coiled", image: "x-ammonite", when: "66 Ma", text: "340 million years of spirals. never going out of style 🐚", likes: "7.7K"),
    Post(stage: 15, name: "Little Bird", handle: "@tiny_dino", image: "x-bird", when: "66 Ma", text: "small, feathered, eats seeds. nobody notices me 🐦", likes: "3"),
    Post(stage: 15, name: "Deccan Traps", handle: "@deccan_traps", image: nil, when: "66 Ma", text: "erupting in India for the next ~700,000 years. sorry about the air 🌋", likes: "666"),
    Post(stage: 15, name: "Pteranodon", handle: "@wingspan7m", image: "x-pteranodon", when: "66 Ma", text: "anyone else seeing a really bright star lately?? ✨", likes: "12K"),
    // The Ice Age's feed (its own page: see `feed`).
    Post(stage: iceAge, name: "Woolly mammoth", handle: "@mammuthus", image: "x-mammoth", when: "40 ka", text: "steppe as far as the trunk can reach ❄️ life is good", likes: "14K"),
    Post(stage: iceAge, name: "Ground sloth", handle: "@megatherium", image: "x-sloth", when: "30 ka", text: "four tonnes. nothing here has ever tried to eat me 🦥", likes: "6.2K"),
    Post(stage: iceAge, name: "Cave bear", handle: "@ursus_spelaeus", image: "x-cavebear", when: "30 ka", text: "found a great cave. some two-legged things keep drawing on the walls 🎨", likes: "2.8K"),
    Post(stage: iceAge, name: "Sabre-tooth", handle: "@smilodon", image: "x-smilodon", when: "20 ka", text: "teeth too big to close my mouth. zero regrets", likes: "31K"),
    Post(stage: iceAge, name: "Diprotodon", handle: "@giant_wombat", image: "x-diprotodon", when: "45 ka", text: "biggest marsupial ever, nbd. new neighbours just arrived by boat 🛶", likes: "1.1K"),
    Post(stage: iceAge, name: "Wolf", handle: "@canis_lupus", image: "x-wolf", when: "20 ka", text: "the two-legs leave bones by their fire. going to see how close I can sit 🔥", likes: "450"),
  ]
  /// Every picture the page uses.
  static var images: [String] { culls.values.flatMap { $0.map(\.image) } + posts.compactMap(\.image) + ["x-asteroid", "x-post"] }
  /// One account's turn at an extinction: its card opens over its name in the feed (on `post`), and unless
  /// it survives, the card's button is clicked.
  private struct Turn { let post: Int; let who: Account; let from, length: Double }
  /// At an extinction, everyone who won't make it is unfollowed from the feed, one after another down the
  /// page; then the survivors' cards say why they're still here.
  private func turns(in posts: [Post]) -> [Turn] {
    guard let cull = Self.culls[stage] else { return [] }
    // (At the impact, once the asteroid's DM has closed; in the Ice Age, once the posts are up.)
    let start = stage == Self.dmStage ? 0.5 : stage == Self.iceAge ? 0.45 : 0.15
    let found = cull.compactMap { who in posts.lastIndex { $0.handle == who.handle }.map { (post: $0, who: who) } }
    let ordered = found.filter { !$0.who.survives }.sorted { $0.post < $1.post } + found.filter { $0.who.survives }.sorted { $0.post < $1.post }
    // (Done by 0.86: the impact is its section's last event, and the desktop fades out after that.)
    let length = min(0.14, (0.86 - start) / Double(max(1, ordered.count)))
    return ordered.enumerated().map { Turn(post: $1.post, who: $1.who, from: start + length * Double($0), length: length) }
  }

  private var feed: some View {
    // (The Ice Age's feed is its own: the dinosaurs' posts are long gone.)
    let posts = Self.posts.filter { stage == Self.iceAge ? $0.stage == stage : $0.stage <= stage }
    // This event's posts come in one after another; the page scrolls to keep the newest in view.
    let mine = posts.indices.filter { posts[$0].stage == stage }
    func shown(_ n: Int) -> Double {
      guard let j = mine.firstIndex(of: n) else { return 1 }
      let step = (Self.culls[stage] == nil ? 0.6 : 0.25) / Double(max(1, mine.count))
      return smooth(t, 0.1 + step * Double(j), 0.1 + step * Double(j) + 0.08)
    }
    let view: CGFloat = 540
    var tops: [CGFloat] = [], height: CGFloat = 0
    for n in posts.indices {
      tops.append(height)
      height += posts[n].height * CGFloat(shown(n))
    }
    let bottom = max(0, height - view)
    // The page scrolls to each account as its turn comes.
    let turns = turns(in: posts)
    func rest(_ u: Turn) -> CGFloat { min(bottom, max(0, tops[u.post] - 50)) }
    var scroll = bottom
    for (j, u) in turns.enumerated() where t >= u.from {
      let before = j == 0 ? bottom : rest(turns[j - 1])
      scroll = before + (rest(u) - before) * CGFloat(smooth(t, u.from, u.from + 0.25 * u.length))
    }
    let unfollowed = Set(turns.filter { !$0.who.survives && t > $0.from + 0.65 * $0.length }.map(\.who.handle))
    let turn = turns.last { t >= $0.from }
    return VStack(spacing: 0) {
      HStack(spacing: 0) {
        Text("For you").font(.system(size: 12, weight: .bold)).frame(maxWidth: .infinity)
        Text("Following").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)).frame(maxWidth: .infinity)
      }
      .padding(.vertical, 10).background(Color.black).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
      .zIndex(1)
      // Compose.
      HStack(spacing: 10) {
        Image(systemName: "person.crop.circle.fill").font(.system(size: 30)).foregroundStyle(Color(white: 0.45))
        Text("What's happening?").font(.system(size: 15)).foregroundStyle(.white.opacity(0.4))
        Spacer()
        Text("Post").font(.system(size: 12, weight: .bold)).foregroundStyle(.black.opacity(0.6))
          .padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(Color.white.opacity(0.5)))
      }
      .padding(.horizontal, 12).frame(height: 58).background(Color.black)
      .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
      .zIndex(1)
      VStack(spacing: 0) {
        ForEach(posts.indices, id: \.self) { n in post(posts[n], shown: shown(n), unfollowed: unfollowed.contains(posts[n].handle)) }
      }
      .overlay(alignment: .topLeading) {
        if let turn { card(turn).offset(x: 56, y: tops[turn.post] + 30) }
      }
      .offset(y: -scroll)
    }
    .clipped()
  }

  private var dm: some View {
    let lines: [(mine: Bool, text: String)] = [(false, "hey 👋"), (false, "u up?"), (false, "meet at Chicxulub? ☄️"), (true, "where's that??"), (false, "you'll know when you see me")]
    return VStack(spacing: 0) {
      HStack(spacing: 10) {
        avatar("x-asteroid", 34)
        VStack(alignment: .leading, spacing: 1) {
          HStack(spacing: 4) {
            Text("Asteroid").font(.system(size: 13, weight: .bold))
            Image(systemName: "checkmark.seal.fill").font(.system(size: 10)).foregroundStyle(.blue)
          }
          Text("@10km_rock · 20 km/s and closing").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
        }
        Spacer()
      }
      .padding(12).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
      VStack(spacing: 8) {
        ForEach(Array(lines.enumerated()), id: \.offset) { k, line in
          let shown = smooth(t, 0.04 + 0.075 * Double(k), 0.07 + 0.075 * Double(k))
          HStack {
            if line.mine { Spacer() }
            Text(line.text).font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 7)
              .background(RoundedRectangle(cornerRadius: 16).fill(line.mine ? Color.blue : Color(white: 0.2)))
            if !line.mine { Spacer() }
          }
          .opacity(shown).offset(y: 6 * (1 - shown))
        }
        // They're typing…
        if t > 0.3 && t < 0.34 {
          HStack {
            Text("• • •").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.6))
              .padding(.horizontal, 12).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.2)))
            Spacer()
          }
        }
        Spacer()
      }
      .padding(14)
      // The message box: the reply types out here before it's sent.
      let reply = lines[3].text
      let typing = t > 0.17 && t < 0.265 ? String(reply.prefix(Int(Double(reply.count) * min(1, (t - 0.17) / 0.08)))) : ""
      HStack(spacing: 12) {
        Image(systemName: "photo").foregroundStyle(.blue)
        Image(systemName: "face.smiling").foregroundStyle(.blue)
        HStack(spacing: 0) {
          Text(typing.isEmpty ? "Start a new message" : typing).font(.system(size: 13))
            .foregroundStyle(typing.isEmpty ? Color.white.opacity(0.4) : .white)
          if !typing.isEmpty { Rectangle().fill(Color.blue).frame(width: 1.5, height: 15) }
          Spacer()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.14)))
        Image(systemName: "paperplane.fill").foregroundStyle(typing.isEmpty ? Color.blue.opacity(0.4) : .blue)
      }
      .font(.system(size: 14))
      .padding(12)
      .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
    }
    .frame(maxHeight: .infinity)
  }
}

/// Rover, Microsoft Bob's helper dog (1995): no window, just a dog on the desktop with a speech balloon,
/// asking what you'd like to do. (The balloon is pale yellow in any appearance, as it was.)
private struct RoverView: View {
  let t: Double

  var body: some View {
    let options = ["Search the history of the universe", "Go back to the Big Bang", "Start recording my own history", "Nothing. Good dog."]
    let greeting = Array("Hi, I'm Rover! What would you like to do?")
    let typed = String(greeting.prefix(Int(Double(greeting.count) * smooth(t, 0.08, 0.3))))
    HStack(alignment: .bottom, spacing: 4) {
      VStack(alignment: .leading, spacing: 7) {
        Text(typed).font(.system(size: 14, weight: .semibold))
        ForEach(Array(options.enumerated()), id: \.offset) { k, option in
          let shown = smooth(t, 0.32 + 0.07 * Double(k), 0.38 + 0.07 * Double(k))
          HStack(spacing: 6) {
            Circle().fill(Color(red: 0.2, green: 0.4, blue: 0.8)).frame(width: 7, height: 7)
            Text(option).font(.system(size: 12.5)).underline(k == 2 && t > 0.75)
          }
          .opacity(shown)
        }
      }
      .foregroundStyle(Color(white: 0.1))
      .padding(14)
      .frame(width: 290, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 1, green: 0.97, blue: 0.8)))
      .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.black.opacity(0.55), lineWidth: 1.5))
      .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
      .opacity(smooth(t, 0.04, 0.1))
      .padding(.bottom, 70)
      // The dog, wagging a little.
      Image(systemName: "dog.fill")
        .font(.system(size: 92))
        .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.82, blue: 0.35), Color(red: 0.9, green: 0.6, blue: 0.15)], startPoint: .top, endPoint: .bottom))
        .shadow(color: .black.opacity(0.5), radius: 4, y: 3)
        .rotationEffect(.degrees(3 * sin(t * 40)), anchor: .bottom)
        .scaleEffect(x: -1, y: 1)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }
}

private struct LedgerApp: View {
  let title: String
  let rows: [(String, String)]
  let t: Double
  var body: some View {
    let shown = Int(Double(rows.count) * smooth(t, 0.1, 0.8) + 0.5)
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(.black).padding(14)
      Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
        GridRow {
          Text("Item").bold().frame(width: 200, alignment: .leading)
          Text("Amount").bold().frame(width: 140, alignment: .leading)
          Text("Tablet").bold().frame(width: 100, alignment: .leading)
        }
        .padding(6).background(Color(white: 0.9))
        ForEach(0..<shown, id: \.self) { k in
          GridRow {
            Text(rows[k].0).frame(width: 200, alignment: .leading)
            Text(rows[k].1).monospacedDigit().frame(width: 140, alignment: .leading)
            Text(["𒊺", "𒇻", "𒁉", "𒍑", "𒆳"][k % 5]).frame(width: 100, alignment: .leading)
          }
          .padding(6)
          .background(k % 2 == 0 ? Color.white : Color(white: 0.96))
        }
      }
      .font(.system(size: 13))
      .foregroundStyle(.black)
      .padding(.horizontal, 14)
      Spacer()
      Text("Writing began as bookkeeping.").font(.system(size: 11)).foregroundStyle(Color(white: 0.4)).padding(14).opacity(smooth(t, 0.8, 0.95))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Artifacts.paper)
  }
}

private struct TranslateApp: View {
  let source, language, result: String
  let t: Double
  var body: some View {
    let chars = Array(result)
    let typed = String(chars.prefix(Int(Double(chars.count) * smooth(t, 0.35, 0.8))))
    HStack(spacing: 1) {
      VStack(alignment: .leading, spacing: 10) {
        Text(language).font(.system(size: 12, weight: .semibold)).foregroundStyle(.blue)
        Text(source).font(.system(size: 54)).foregroundStyle(Desk.text).opacity(smooth(t, 0.05, 0.25))
        Spacer()
      }
      .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Desk.gray(0.16))
      VStack(alignment: .leading, spacing: 10) {
        Text("English").font(.system(size: 12, weight: .semibold)).foregroundStyle(.blue)
        Text(typed).font(.system(size: 26, weight: .medium)).foregroundStyle(Desk.text)
        Spacer()
      }
      .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Desk.gray(0.2))
    }
  }
}

private struct ContactApp: View {
  let name, subtitle: String
  let fields: [(String, String)]
  let photo: String
  let t: Double
  var body: some View {
    VStack(spacing: 10) {
      PhotoImage(key: photo).frame(width: 96, height: 96).clipShape(Circle()).overlay(Circle().stroke(.white.opacity(0.3)))
        .scaleEffect(0.8 + 0.2 * smooth(t, 0, 0.2))
      Text(name).font(.system(size: 24, weight: .semibold)).foregroundStyle(Desk.text)
      Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
      VStack(alignment: .leading, spacing: 8) {
        ForEach(Array(fields.enumerated()), id: \.offset) { k, f in
          HStack(alignment: .firstTextBaseline) {
            Text(f.0).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
            Text(f.1).font(.system(size: 13)).foregroundStyle(Desk.text)
          }
          .opacity(smooth(t, 0.2 + 0.1 * Double(k), 0.3 + 0.1 * Double(k)))
        }
      }
      .padding(.top, 6)
      Spacer()
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Desk.gray(0.12))
  }
}

/// A friend request, the way a social site of the 2000s showed one: a blue bar across the top, a square
/// picture, a blue name, Confirm and Not Now. It's confirmed partway through the event.
private struct FriendRequest: View {
  let name, subtitle: String
  let fields: [(String, String)]
  let photo: String
  let t: Double
  private static let blue = Color(red: 0.23, green: 0.35, blue: 0.6)

  var body: some View {
    let accepted = t > 0.55
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Text("packbook").font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
        Spacer()
        Image(systemName: "person.2.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(accepted ? 0.6 : 1))
          .overlay(alignment: .topTrailing) {
            if !accepted {
              Text("1").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                .frame(width: 14, height: 14).background(Circle().fill(.red)).offset(x: 8, y: -7)
            }
          }
          .padding(.trailing, 8)
      }
      .padding(.horizontal, 14).frame(height: 36)
      .background(Self.blue)
      VStack(alignment: .leading, spacing: 10) {
        Text(accepted ? "You are now friends" : "Friend request").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(white: 0.35))
        HStack(alignment: .top, spacing: 12) {
          PhotoImage(key: photo).frame(width: 84, height: 84).clipped()
            .overlay(Rectangle().stroke(Color.black.opacity(0.15)))
            .scaleEffect(0.9 + 0.1 * smooth(t, 0, 0.15))
          VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 17, weight: .bold)).foregroundStyle(Self.blue)
            Text(subtitle).font(.system(size: 11)).foregroundStyle(Color(white: 0.4))
            if accepted {
              Label("Friends", systemImage: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(white: 0.3))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.9)))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(white: 0.75)))
                .padding(.top, 4)
            } else {
              HStack(spacing: 6) {
                Text("Confirm").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                  .padding(.horizontal, 12).padding(.vertical, 5)
                  .background(RoundedRectangle(cornerRadius: 3).fill(Self.blue.opacity(t > 0.45 ? 0.7 : 1)))
                Text("Not Now").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(white: 0.25))
                  .padding(.horizontal, 12).padding(.vertical, 5)
                  .background(RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.9)))
                  .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(white: 0.75)))
              }
              .padding(.top, 4)
            }
          }
        }
        Rectangle().fill(Color.black.opacity(0.1)).frame(height: 1)
        VStack(alignment: .leading, spacing: 5) {
          ForEach(Array(fields.enumerated()), id: \.offset) { k, f in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
              Text(f.0 + ":").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(white: 0.4)).frame(width: 82, alignment: .trailing)
              Text(f.1).font(.system(size: 11)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
            }
            .opacity(smooth(t, 0.15 + 0.1 * Double(k), 0.25 + 0.1 * Double(k)))
          }
        }
        Spacer(minLength: 0)
      }
      .padding(14)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
    }
    .background(Color.white)
  }
}

/// A solid-modeling program of the kind engineers use (a ribbon of tools, a feature tree down the left, a
/// pale graded viewport with a view triad) with the 1903 Wright Flyer as an assembly, turning slowly:
/// two wings and their struts, the elevator out in front, twin rudders behind, two pusher propellers.
private struct FlyerCAD: View {
  let t: Double

  /// A flat piece (filled, outlined) or a rod, in meters: x along the span, y forward, z up.
  private struct Part {
    var points: [(Double, Double, Double)]
    var fill: Color?
    var width: CGFloat = 1
  }

  private static let fabric = Color(red: 0.93, green: 0.9, blue: 0.8)
  private static let wood = Color(red: 0.55, green: 0.42, blue: 0.28)

  private static let parts: [Part] = {
    var p: [Part] = []
    func panel(_ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double, _ z: Double) {
      p.append(Part(points: [(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], fill: fabric))
    }
    func rod(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ w: CGFloat = 1) { p.append(Part(points: [a, b], fill: nil, width: w)) }
    // The wings: 12.29 m across, about 2 m deep, 1.9 m apart, in bays so they sort from back to front.
    for bay in 0..<8 {
      let x0 = -6.15 + Double(bay) * 12.3 / 8, x1 = x0 + 12.3 / 8
      panel(x0, x1, -1, 1, 0)
      panel(x0, x1, -1, 1, 1.9)
    }
    // Struts between them, front and rear.
    for k in 0...8 {
      let x = -6 + Double(k) * 1.5
      rod((x, 0.85, 0), (x, 0.85, 1.9))
      rod((x, -0.85, 0), (x, -0.85, 1.9))
    }
    // The elevator, out in front on its booms; the skids run back under the wings.
    panel(-2.4, 2.4, 2.7, 3.4, 0.45)
    panel(-2.4, 2.4, 2.7, 3.4, 1.05)
    for x in [-0.75, 0.75] {
      rod((x, 3.05, 0.45), (x, 3.05, 1.05))
      rod((x, 1, 1.9), (x, 3.05, 1.05))
      rod((x, 3.05, 0.45), (x, 2.2, -0.55), 1.5)
      rod((x, 2.2, -0.55), (x, -1.2, -0.55), 1.5)
      rod((x, 0.85, 0), (x, 0.85, -0.55))
      rod((x, -0.85, 0), (x, -0.85, -0.55))
    }
    // Twin rudders behind.
    for x in [-0.3, 0.3] {
      p.append(Part(points: [(x, -3.0, 0.2), (x, -3.6, 0.2), (x, -3.6, 1.9), (x, -3.0, 1.9)], fill: fabric))
    }
    rod((0, -1, 0), (0, -3.3, 0.2))
    rod((0, -1, 1.9), (0, -3.3, 1.9))
    // The engine (12 hp) beside where the pilot lies, on the lower wing.
    p.append(Part(points: [(0.25, -0.35, 0.02), (0.85, -0.35, 0.02), (0.85, 0.4, 0.02), (0.25, 0.4, 0.02)], fill: Color(white: 0.45)))
    p.append(Part(points: [(0.25, -0.35, 0.45), (0.85, -0.35, 0.45), (0.85, 0.4, 0.45), (0.25, 0.4, 0.45)], fill: Color(white: 0.55)))
    p.append(Part(points: [(0.25, -0.35, 0.02), (0.85, -0.35, 0.02), (0.85, -0.35, 0.45), (0.25, -0.35, 0.45)], fill: Color(white: 0.5)))
    p.append(Part(points: [(0.85, -0.35, 0.02), (0.85, 0.4, 0.02), (0.85, 0.4, 0.45), (0.85, -0.35, 0.45)], fill: Color(white: 0.4)))
    // The chains out to the propeller shafts.
    for x in [-1.6, 1.6] { rod((0.55, -0.2, 0.3), (x, -1.25, 0.95)) }
    return p
  }()

  var body: some View {
    VStack(spacing: 0) {
      ribbon
      HStack(spacing: 0) {
        tree
        viewport
      }
      HStack(spacing: 14) {
        Text("Fully Defined")
        Text("Editing Assembly")
        Spacer()
        Text("Span 12.29 m · Mass 274 kg · 12 hp")
        Text("MKS")
      }
      .font(.system(size: 10)).foregroundStyle(Color(white: 0.3))
      .padding(.horizontal, 10).frame(height: 20)
      .background(Color(white: 0.86))
    }
    .background(Color(white: 0.92))
  }

  private var ribbon: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        ForEach([("cube", "Insert\nComponents"), ("link", "Mate"), ("square.grid.3x3", "Linear\nPattern"), ("arrow.up.and.down.and.arrow.left.and.right", "Move\nComponent"),
                 ("scissors", "Section\nView"), ("ruler", "Measure"), ("scalemass", "Mass\nProperties"), ("wind", "Flow\nSimulation")], id: \.1) { symbol, label in
          VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(Color(red: 0.75, green: 0.2, blue: 0.15)).frame(height: 18)
            Text(label).font(.system(size: 8.5)).multilineTextAlignment(.center).foregroundStyle(Color(white: 0.2)).lineSpacing(-1)
          }
          .frame(width: 58)
        }
        Spacer()
      }
      .padding(.horizontal, 8).frame(height: 50)
      HStack(spacing: 0) {
        ForEach(["Assembly", "Layout", "Sketch", "Evaluate", "Simulation"], id: \.self) { tab in
          Text(tab).font(.system(size: 10, weight: tab == "Assembly" ? .semibold : .regular)).foregroundStyle(Color(white: 0.15))
            .padding(.horizontal, 10).frame(height: 18)
            .background(tab == "Assembly" ? Color(white: 0.97) : Color.clear)
        }
        Spacer()
      }
      .background(Color(white: 0.8))
    }
    .background(Color(white: 0.9))
  }

  private var tree: some View {
    let rows: [(String, String, Int)] = [
      ("cube.fill", "Flyer I  (Default)", 0), ("clock", "History", 1), ("ruler", "Sensors", 1), ("a.square", "Annotations", 1),
      ("square", "Front Plane", 1), ("square", "Top Plane", 1), ("square", "Right Plane", 1), ("scope", "Origin", 1),
      ("rectangle.fill", "Wing, upper <spruce, muslin>", 1), ("rectangle.fill", "Wing, lower", 1), ("line.3.horizontal", "Strut ×18", 1),
      ("rectangle.fill", "Elevator (canard)", 1), ("rectangle.portrait.fill", "Rudder ×2", 1), ("fanblades.fill", "Propeller ×2", 1),
      ("engine.combustion.fill", "Engine, 4 cyl, 12 hp", 1), ("figure.pool.swim", "Pilot (prone)", 1), ("link", "Mates", 1),
    ]
    return VStack(alignment: .leading, spacing: 3) {
      ForEach(Array(rows.enumerated()), id: \.offset) { k, row in
        HStack(spacing: 5) {
          Image(systemName: row.0).font(.system(size: 9)).foregroundStyle(k == 0 ? Color(red: 0.75, green: 0.2, blue: 0.15) : Color(red: 0.2, green: 0.4, blue: 0.7)).frame(width: 13)
          Text(row.1).font(.system(size: 10, weight: k == 0 ? .semibold : .regular)).foregroundStyle(Color(white: 0.12)).lineLimit(1)
        }
        .padding(.leading, CGFloat(row.2) * 10)
        .opacity(smooth(t, 0.02 * Double(k), 0.02 * Double(k) + 0.1))
      }
      Spacer(minLength: 0)
    }
    .padding(8)
    .frame(width: 176, alignment: .leading)
    .frame(maxHeight: .infinity)
    .background(Color(white: 0.97))
    .overlay(alignment: .trailing) { Rectangle().fill(Color(white: 0.75)).frame(width: 1) }
  }

  private var viewport: some View {
    Canvas { ctx, size in
      // Turning slowly about the vertical, seen from a little above.
      let yaw = 0.55 + 0.9 * t, pitch = 0.42
      let scale = min(size.width / 14, size.height / 8.4)
      let center = CGPoint(x: size.width / 2, y: size.height * 0.6)
      func turned(_ q: (Double, Double, Double)) -> (x: Double, depth: Double, up: Double) {
        let x = q.0 * cos(yaw) - q.1 * sin(yaw), y = q.0 * sin(yaw) + q.1 * cos(yaw)
        // (Seen from above: what's farther is higher on the screen, and what's higher is nearer.)
        return (x, y * cos(pitch) - q.2 * sin(pitch), q.2 * cos(pitch) + y * sin(pitch))
      }
      func point(_ q: (Double, Double, Double)) -> CGPoint {
        let v = turned(q)
        return CGPoint(x: center.x + CGFloat(v.x) * scale, y: center.y - CGFloat(v.up) * scale)
      }
      // The propellers turn (two blades each, 2.6 m).
      var parts = Self.parts
      for x in [-1.6, 1.6] {
        let a = t * 40 * (x < 0 ? 1 : -1)
        parts.append(Part(points: [(x + 1.3 * cos(a), -1.3, 0.95 + 1.3 * sin(a)), (x - 1.3 * cos(a), -1.3, 0.95 - 1.3 * sin(a))], fill: nil, width: 3))
      }
      // Farthest first.
      let sorted = parts.map { part -> (Part, Double) in
        (part, part.points.map { turned($0).depth }.reduce(0, +) / Double(part.points.count))
      }.sorted { $0.1 > $1.1 }
      let edge = Color(white: 0.18)
      for (part, _) in sorted {
        var path = Path()
        path.addLines(part.points.map(point))
        if let fill = part.fill {
          path.closeSubpath()
          ctx.fill(path, with: .color(fill.opacity(0.92)))
          ctx.stroke(path, with: .color(edge.opacity(0.7)), lineWidth: 0.7)
        } else {
          ctx.stroke(path, with: .color(part.width > 2 ? Self.wood : edge), style: StrokeStyle(lineWidth: part.width, lineCap: .round))
        }
      }
      // The span, dimensioned along the upper wing's leading edge: a line just off it, ticked at the tips.
      let a = point((-6.15, 1.5, 1.9)), b = point((6.15, 1.5, 1.9))
      var dim = Path()
      dim.move(to: a); dim.addLine(to: b)
      for (tip, edge) in [(a, point((-6.15, 1.05, 1.9))), (b, point((6.15, 1.05, 1.9)))] { dim.move(to: tip); dim.addLine(to: edge) }
      ctx.stroke(dim, with: .color(Color(red: 0.2, green: 0.35, blue: 0.7)), lineWidth: 0.8)
      let mid = point((0, 1.5, 1.9))
      let label = ctx.resolve(Text("12.29 m").font(.system(size: 10).monospacedDigit()).foregroundColor(Color(red: 0.15, green: 0.3, blue: 0.65)))
      let box = label.measure(in: size)
      ctx.fill(Path(roundedRect: CGRect(x: mid.x - box.width / 2 - 3, y: mid.y - box.height / 2 - 1, width: box.width + 6, height: box.height + 2), cornerRadius: 2),
               with: .color(Color(red: 0.94, green: 0.96, blue: 1)))
      ctx.draw(label, at: mid)
      // The view triad, bottom left.
      let o = CGPoint(x: 30, y: size.height - 30)
      for (axis, color, name) in [((1.0, 0.0, 0.0), Color.red, "X"), ((0.0, 1.0, 0.0), Color.green, "Y"), ((0.0, 0.0, 1.0), Color.blue, "Z")] {
        let v = turned(axis)
        let tip = CGPoint(x: o.x + CGFloat(v.x) * 20, y: o.y - CGFloat(v.up) * 20)
        var p = Path()
        p.move(to: o); p.addLine(to: tip)
        ctx.stroke(p, with: .color(color), lineWidth: 1.5)
        ctx.draw(Text(name).font(.system(size: 8, weight: .bold)).foregroundColor(color), at: CGPoint(x: tip.x + (tip.x - o.x) * 0.3, y: tip.y + (tip.y - o.y) * 0.3))
      }
      ctx.draw(Text("Kitty Hawk, 17 December 1903 · first flight: 12 s, 37 m").font(.system(size: 10)).foregroundColor(Color(white: 0.3)),
               at: CGPoint(x: size.width - 10, y: size.height - 12), anchor: .trailing)
    }
    .background(LinearGradient(colors: [Color(red: 0.86, green: 0.9, blue: 0.96), Color(red: 0.97, green: 0.98, blue: 1)], startPoint: .top, endPoint: .bottom))
  }
}

/// A schematic editor of the open-source kind (tool strips along the top and down both sides, a dotted
/// grid, green wires, dark red symbols, teal references, a title block) with the circuit Bell spoke into
/// on 10 March 1876: a battery, the liquid transmitter (a needle on a diaphragm dipping into acid water,
/// so a voice varies the resistance), the wire to the next room, and the receiver. The words travel down
/// the wire as the event goes on.
private struct TelephoneSchematic: View {
  let t: Double
  private static let wire = Color(red: 0, green: 0.52, blue: 0)
  private static let symbol = Color(red: 0.52, green: 0, blue: 0)
  private static let body = Color(red: 1, green: 1, blue: 0.76)
  private static let ref = Color(red: 0, green: 0.42, blue: 0.42)
  private static let note = Color(red: 0, green: 0, blue: 0.62)

  var body: some View {
    VStack(spacing: 0) {
      strip(["doc", "folder", "square.and.arrow.down", "printer", "arrow.uturn.backward", "arrow.uturn.forward", "magnifyingglass",
             "plus.magnifyingglass", "minus.magnifyingglass", "arrow.up.left.and.arrow.down.right", "checklist", "list.number", "cpu"], vertical: false)
      HStack(spacing: 0) {
        strip(["square.grid.3x3", "ruler", "cursorarrow.rays", "eye"], vertical: true)
        sheet
        strip(["cursorarrow", "triangle", "bolt", "line.diagonal", "arrow.right.to.line", "tag", "circle.fill", "xmark", "textformat"], vertical: true)
      }
      HStack(spacing: 14) {
        Text("Z 1.40")
        Text("X 127.00  Y 88.90")
        Text("grid 1.27")
        Spacer()
        Text("mm")
        Text("ERC: 0 errors, 0 warnings")
      }
      .font(.system(size: 10).monospacedDigit()).foregroundStyle(Color(white: 0.3))
      .padding(.horizontal, 10).frame(height: 20)
      .background(Color(white: 0.88))
    }
    .background(Color(white: 0.93))
  }

  private func strip(_ symbols: [String], vertical: Bool) -> some View {
    let icons = ForEach(symbols, id: \.self) { name in
      Image(systemName: name).font(.system(size: 11)).foregroundStyle(Color(white: 0.3)).frame(width: 22, height: 22)
    }
    return Group {
      if vertical {
        VStack(spacing: 2) { icons; Spacer(minLength: 0) }.padding(.vertical, 6).frame(width: 30).frame(maxHeight: .infinity)
      } else {
        HStack(spacing: 2) { icons; Spacer(minLength: 0) }.padding(.horizontal, 6).frame(height: 30).frame(maxWidth: .infinity)
      }
    }
    .background(Color(white: 0.9))
  }

  private var sheet: some View {
    Canvas { ctx, size in
      // The grid, and the sheet's border.
      for gx in stride(from: 10.0, to: size.width, by: 12.7) {
        for gy in stride(from: 10.0, to: size.height, by: 12.7) {
          ctx.fill(Path(CGRect(x: gx, y: gy, width: 1, height: 1)), with: .color(Color(white: 0.72)))
        }
      }
      ctx.stroke(Path(CGRect(x: 6, y: 6, width: size.width - 12, height: size.height - 12)), with: .color(Self.symbol.opacity(0.7)), lineWidth: 1)

      let left = size.width * 0.14, right = size.width * 0.86, top = size.height * 0.36, bottom = size.height * 0.68
      let midY = (top + bottom) / 2
      func line(_ pts: [CGPoint], _ color: Color, _ width: CGFloat = 1.6) {
        var p = Path()
        p.addLines(pts)
        ctx.stroke(p, with: .color(color), lineWidth: width)
      }
      func text(_ s: String, _ at: CGPoint, _ color: Color, size: CGFloat = 10, anchor: UnitPoint = .leading, italic: Bool = false) {
        var t = Text(s).font(.system(size: size, design: .monospaced)).foregroundColor(color)
        if italic { t = t.italic() }
        ctx.draw(t, at: at, anchor: anchor)
      }
      let mkX0 = left + (right - left) * 0.16, mkX1 = mkX0 + 54   // the transmitter, on the top wire
      // Wires.
      line([CGPoint(x: left, y: midY - 16), CGPoint(x: left, y: top), CGPoint(x: mkX0, y: top)], Self.wire)
      line([CGPoint(x: mkX1, y: top), CGPoint(x: right, y: top), CGPoint(x: right, y: midY - 26)], Self.wire)
      line([CGPoint(x: right, y: midY + 26), CGPoint(x: right, y: bottom), CGPoint(x: left, y: bottom), CGPoint(x: left, y: midY + 16)], Self.wire)

      // BT1: the battery (two cells).
      for (k, dy) in [-12.0, -4, 4, 12].enumerated() {
        let half: CGFloat = k % 2 == 0 ? 13 : 7
        line([CGPoint(x: left - half, y: midY + dy), CGPoint(x: left + half, y: midY + dy)], Self.symbol, k % 2 == 0 ? 1.4 : 3)
      }
      line([CGPoint(x: left, y: midY - 16), CGPoint(x: left, y: midY - 12)], Self.symbol)
      line([CGPoint(x: left, y: midY + 12), CGPoint(x: left, y: midY + 16)], Self.symbol)
      text("+", CGPoint(x: left + 16, y: midY - 15), Self.symbol)
      text("BT1", CGPoint(x: left - 20, y: midY - 6), Self.ref, anchor: .trailing)
      text("Battery", CGPoint(x: left - 20, y: midY + 7), Self.ref, anchor: .trailing)

      // MK1: the liquid transmitter, a resistance the voice varies.
      let mk = CGRect(x: mkX0, y: top - 9, width: mkX1 - mkX0, height: 18)
      ctx.fill(Path(mk), with: .color(Self.body))
      ctx.stroke(Path(mk), with: .color(Self.symbol), lineWidth: 1.4)
      line([CGPoint(x: mk.minX + 6, y: mk.maxY + 12), CGPoint(x: mk.maxX - 8, y: mk.minY - 12)], Self.symbol, 1.2)
      line([CGPoint(x: mk.maxX - 16, y: mk.minY - 11), CGPoint(x: mk.maxX - 8, y: mk.minY - 12), CGPoint(x: mk.maxX - 10, y: mk.minY - 4)], Self.symbol, 1.2)
      text("MK1", CGPoint(x: mk.minX, y: mk.minY - 34), Self.ref)
      text("Liquid transmitter", CGPoint(x: mk.minX, y: mk.minY - 22), Self.ref)
      text("needle on a diaphragm, in acid water", CGPoint(x: mk.minX - 4, y: mk.maxY + 22), Self.ref, size: 8.5)

      // LS1: the receiver, an electromagnet with a reed over it.
      var coil = Path()
      for k in 0..<4 {
        coil.addArc(center: CGPoint(x: right, y: midY - 19.5 + CGFloat(k) * 13), radius: 6.5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
      }
      ctx.stroke(coil, with: .color(Self.symbol), lineWidth: 1.4)
      line([CGPoint(x: right - 6, y: midY - 26), CGPoint(x: right - 6, y: midY + 26)], Self.symbol, 1)
      text("LS1", CGPoint(x: right + 16, y: midY - 12), Self.ref)
      text("Receiver", CGPoint(x: right + 16, y: midY), Self.ref)
      text("magnet + reed", CGPoint(x: right + 16, y: midY + 12), Self.ref, size: 8.5)

      // The wall between the two rooms.
      let wall = (mkX1 + right) / 2 + 20
      var dashed = Path()
      dashed.move(to: CGPoint(x: wall, y: top - 46)); dashed.addLine(to: CGPoint(x: wall, y: bottom + 22))
      ctx.stroke(dashed, with: .color(Self.note.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
      text("Bell's laboratory", CGPoint(x: wall - 8, y: bottom + 16), Self.note, size: 9, anchor: .trailing)
      text("Mr. Watson's room", CGPoint(x: wall + 8, y: bottom + 16), Self.note, size: 9)

      // What was said, and its trip down the wire.
      text("“Mr. Watson—come here—I want to see you.”", CGPoint(x: left - 26, y: top - 62), Self.note, size: 11, italic: true)
      let sent = smooth(t, 0.15, 0.7)
      if sent > 0, sent < 1 {
        let x0 = mkX1 + (right - mkX1 - 30) * sent
        var wave = Path()
        for k in 0...30 {
          let pt = CGPoint(x: x0 + CGFloat(k), y: top - sin(Double(k) / 30 * 4 * .pi) * 6 * sin(Double(k) / 30 * .pi))
          if k == 0 { wave.move(to: pt) } else { wave.addLine(to: pt) }
        }
        ctx.stroke(wave, with: .color(.orange), lineWidth: 2)
      }
      if sent >= 1 {
        text("heard, every word: he came", CGPoint(x: right + 16, y: midY + 30), Self.note, size: 9, italic: true)
      }

      // The title block.
      let block = CGRect(x: size.width - 6 - 214, y: size.height - 6 - 50, width: 214, height: 50)
      ctx.fill(Path(block), with: .color(Color(white: 0.98)))
      ctx.stroke(Path(block), with: .color(Self.symbol.opacity(0.7)), lineWidth: 1)
      line([CGPoint(x: block.minX, y: block.minY + 17), CGPoint(x: block.maxX, y: block.minY + 17)], Self.symbol.opacity(0.7), 0.7)
      line([CGPoint(x: block.minX, y: block.minY + 34), CGPoint(x: block.maxX, y: block.minY + 34)], Self.symbol.opacity(0.7), 0.7)
      text("Title: The first telephone call", CGPoint(x: block.minX + 6, y: block.minY + 9), Self.symbol, size: 9)
      text("A. G. Bell · 5 Exeter Place, Boston", CGPoint(x: block.minX + 6, y: block.minY + 26), Self.symbol, size: 8.5)
      text("Date: 1876-03-10   Rev: 1   Sheet 1/1", CGPoint(x: block.minX + 6, y: block.minY + 42), Self.symbol, size: 8.5)
    }
    .background(Color(red: 0.96, green: 0.96, blue: 0.94))
  }
}

/// The Declaration of Independence in a shared online document editor (a title bar with the people in
/// it and a Share button, menus, a toolbar, a white page on gray): Jefferson types the famous sentence,
/// Franklin selects "sacred & undeniable" and writes "self-evident" over it, Adams looks on. Each has a
/// cursor in his own color with his name on it.
private struct DeclarationDoc: View {
  let t: Double

  private static let jefferson = Color(red: 0.1, green: 0.45, blue: 0.9)
  private static let franklin = Color(red: 0.1, green: 0.6, blue: 0.3)
  private static let adams = Color(red: 0.85, green: 0.3, blue: 0.5)
  private static let before = "We hold these truths to be "
  private static let first = "sacred & undeniable"
  private static let second = "self-evident"
  private static let after = ", that all men are created equal, that they are endowed by their Creator with certain unalienable Rights, that among these are Life, Liberty and the pursuit of Happiness."

  /// The sentence as it stands at `t`, with everyone's cursor in it.
  private var sentence: AttributedString {
    func plain(_ s: String) -> AttributedString {
      var a = AttributedString(s)
      a.font = .custom("Georgia", size: 15)
      a.foregroundColor = .black
      return a
    }
    func cursor(_ name: String, _ color: Color) -> AttributedString {
      var bar = AttributedString("|")
      bar.font = .custom("Georgia", size: 15).weight(.bold)
      bar.foregroundColor = color
      var flag = AttributedString(" \(name) ")
      flag.font = .system(size: 8, weight: .semibold)
      flag.foregroundColor = .white
      flag.backgroundColor = color
      flag.baselineOffset = 9
      return bar + flag
    }
    // Jefferson types the whole sentence (as he first had it).
    let draft = Self.before + Self.first + Self.after
    let typed = Int((Double(draft.count) * min(1, max(0, (t - 0.03) / 0.52))).rounded())
    let head = Self.before.count, phraseEnd = head + Self.first.count
    // Franklin: selects the phrase, strikes it and types his own, then the old words go.
    let selecting = t >= 0.4 && t < 0.5, replacing = t >= 0.5 && t < 0.64, replaced = t >= 0.64
    let franklinTyped = replaced ? Self.second.count : replacing ? Int((Double(Self.second.count) * (t - 0.5) / 0.12).rounded()) : 0
    var out = plain(String(draft.prefix(min(typed, head))))
    if typed > head {
      var phrase = plain(String(Self.first.prefix(min(typed, phraseEnd) - head)))
      if selecting { phrase.backgroundColor = Self.franklin.opacity(0.3) }
      if replacing {
        phrase.strikethroughStyle = .single
        phrase.foregroundColor = Color(white: 0.55)
      }
      if !replaced { out += phrase }
      if franklinTyped > 0 {
        var new = plain(String(Self.second.prefix(franklinTyped)))
        if replacing { new.foregroundColor = Self.franklin }
        out += new
      }
      if t >= 0.4 { out += cursor("Franklin", Self.franklin) }
    }
    if typed > phraseEnd {
      let rest = String(Self.after.prefix(typed - phraseEnd))
      // Adams reads along from "Life" once it's there.
      if t >= 0.7, let life = rest.range(of: "Life") {
        out += plain(String(rest[..<life.lowerBound])) + cursor("Adams", Self.adams) + plain(String(rest[life.lowerBound...]))
      } else {
        out += plain(rest)
      }
    }
    out += cursor("Jefferson", Self.jefferson)
    return out
  }

  var body: some View {
    VStack(spacing: 0) {
      // The title, the menus, who's here, Share.
      HStack(spacing: 10) {
        Image(systemName: "doc.text.fill").font(.system(size: 22)).foregroundStyle(Self.jefferson)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text("Declaration of Independence").font(.system(size: 14)).foregroundStyle(.black)
            Image(systemName: "star").font(.system(size: 10)).foregroundStyle(Color(white: 0.4))
            Text(t > 0.9 ? "All changes saved · 4 July 1776" : "Saving…").font(.system(size: 10)).foregroundStyle(Color(white: 0.45))
          }
          HStack(spacing: 10) {
            ForEach(["File", "Edit", "View", "Insert", "Format", "Tools", "Help"], id: \.self) { m in
              Text(m).font(.system(size: 11)).foregroundStyle(Color(white: 0.2))
            }
          }
        }
        Spacer()
        HStack(spacing: -6) {
          ForEach([("TJ", Self.jefferson, 0.0), ("BF", Self.franklin, 0.4), ("JA", Self.adams, 0.7), ("+2", Color(white: 0.55), 0.0)], id: \.0) { who, color, from in
            Text(who).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
              .frame(width: 24, height: 24).background(Circle().fill(color)).overlay(Circle().stroke(.white, lineWidth: 1.5))
              .opacity(t >= from ? 1 : 0.25)
          }
        }
        Label("Share", systemImage: "lock.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
          .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Self.jefferson))
      }
      .padding(.horizontal, 12).frame(height: 48)
      .background(Color.white)
      // The toolbar.
      HStack(spacing: 12) {
        ForEach(["arrow.uturn.backward", "arrow.uturn.forward", "printer"], id: \.self) { Image(systemName: $0) }
        Text("100%")
        Text("Normal text")
        Text("Caslon")
        Text("11")
        ForEach(["bold", "italic", "underline", "paintbrush.pointed", "link", "text.alignleft", "list.bullet"], id: \.self) { Image(systemName: $0) }
        Spacer()
        Label("Editing", systemImage: "pencil")
      }
      .font(.system(size: 11)).foregroundStyle(Color(white: 0.25))
      .padding(.horizontal, 14).frame(height: 28)
      .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.93, green: 0.95, blue: 0.98)).padding(.horizontal, 8))
      .padding(.bottom, 6)
      .background(Color.white)
      // The page, and a comment in the margin.
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 12) {
          Text("A Declaration by the Representatives of the UNITED STATES OF AMERICA, in General Congress assembled.")
            .font(.custom("Georgia", size: 13).weight(.semibold)).foregroundStyle(.black).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
          Text(sentence).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 30).padding(.vertical, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
        .overlay(Rectangle().stroke(Color(white: 0.82)))
        VStack(alignment: .leading, spacing: 5) {
          HStack(spacing: 6) {
            Text("BF").font(.system(size: 8, weight: .bold)).foregroundStyle(.white).frame(width: 18, height: 18).background(Circle().fill(Self.franklin))
            Text("Benjamin Franklin").font(.system(size: 10, weight: .semibold)).foregroundStyle(.black)
          }
          Text("Replace: “sacred & undeniable” with “self-evident”").font(.system(size: 10)).foregroundStyle(Color(white: 0.2))
            .fixedSize(horizontal: false, vertical: true)
          Text(t >= 0.64 ? "✓ Accepted by Thomas Jefferson" : "Suggestion").font(.system(size: 9)).foregroundStyle(t >= 0.64 ? Self.franklin : Color(white: 0.5))
        }
        .padding(9)
        .frame(width: 150, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white).shadow(color: .black.opacity(0.15), radius: 3, y: 1))
        .padding(.top, 60)
        .opacity(smooth(t, 0.46, 0.52))
      }
      .padding(.horizontal, 16).padding(.top, 12)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color(red: 0.94, green: 0.95, blue: 0.96))
    }
  }
}

/// The French Revolution as a commit graph, the way a plain repository browser draws one: newest at the
/// top, a dot per commit on its branch's line, branches leaving and merging back, green boxes for
/// branches and yellow for tags, the author at the right. The history grows from the Ancien Régime up
/// to the Empire as the event goes on.
/// A commit in a history drawn as a graph (`GitGraph`): which column it's in, its parents (indexes of
/// earlier commits), and what's written beside it.
fileprivate struct GitCommit {
  let lane: Int
  let parents: [Int]
  let message: String
  let author: String
  var tag: String? = nil
  var branch: String? = nil
}

/// A commit-graph viewer in the style of gitk: the first `shown` commits (oldest first), newest at the top.
private struct GitGraph: View {
  let commits: [GitCommit]
  let shown: Int

  private static let lanes: [Color] = [.red, Color(red: 0.85, green: 0, blue: 0.85), Color(red: 1, green: 0.55, blue: 0), Color(red: 0, green: 0.6, blue: 0.1)]

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        ForEach(["File", "Edit", "View", "Help"], id: \.self) { Text($0) }
        Spacer()
      }
      .font(.system(size: 11)).foregroundStyle(.black)
      .padding(.horizontal, 8).frame(height: 20)
      .background(Color(white: 0.9))
      .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.6)).frame(height: 1) }
      graph
    }
    .background(Color.white)
  }

  private var graph: some View {
    Canvas { ctx, size in
      let all = commits
      // The history so far: it grows upward, newest at the top.
      let shown = max(1, min(all.count, shown))
      let row: CGFloat = min(21, (size.height - 6) / CGFloat(all.count))
      let lane: CGFloat = 15
      func y(_ k: Int) -> CGFloat { 4 + (CGFloat(shown - 1 - k) + 0.5) * row }
      func x(_ l: Int) -> CGFloat { 13 + CGFloat(l) * lane }
      let authorX = size.width - 150
      // How far right the graph reaches on each row (the text starts after it).
      var reach = all.map(\.lane)
      for (c, commit) in all.enumerated() where c < shown {
        for p in commit.parents {
          let far = max(commit.lane, all[p].lane)
          for k in p...c { reach[k] = max(reach[k], far) }
        }
      }
      // The lines: a commit to each parent. Leaving a branch, straight down its own line and across at
      // the end; a merge, across at once and then down the other's line.
      for (c, commit) in all.enumerated() where c < shown {
        for (n, p) in commit.parents.enumerated() {
          let parent = all[p]
          var path = Path()
          path.move(to: CGPoint(x: x(commit.lane), y: y(c)))
          if parent.lane == commit.lane {
            path.addLine(to: CGPoint(x: x(parent.lane), y: y(p)))
          } else if n == 0 {
            path.addLine(to: CGPoint(x: x(commit.lane), y: y(p) - row))
            path.addLine(to: CGPoint(x: x(parent.lane), y: y(p)))
          } else {
            path.addLine(to: CGPoint(x: x(parent.lane), y: y(c) + row))
            path.addLine(to: CGPoint(x: x(parent.lane), y: y(p)))
          }
          let color = Self.lanes[max(commit.lane, parent.lane) % Self.lanes.count]
          ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
      }
      // The commits: dot, labels, message, author.
      for (c, commit) in all.enumerated() where c < shown {
        let head = c == shown - 1
        let at = CGPoint(x: x(commit.lane), y: y(c))
        let dot = CGRect(x: at.x - 4, y: at.y - 4, width: 8, height: 8)
        ctx.fill(Path(ellipseIn: dot), with: .color(head ? .yellow : Color(red: 0, green: 0, blue: 0.9)))
        ctx.stroke(Path(ellipseIn: dot), with: .color(.black), lineWidth: 1)
        var textX = x(reach[c]) + 12
        func box(_ s: String, _ color: Color) {
          let label = ctx.resolve(Text(s).font(.system(size: 10, weight: .semibold)).foregroundColor(.black))
          let w = label.measure(in: size).width
          let r = CGRect(x: textX, y: at.y - 7.5, width: w + 8, height: 15)
          ctx.fill(Path(r), with: .color(color))
          ctx.stroke(Path(r), with: .color(.black), lineWidth: 1)
          ctx.draw(label, at: CGPoint(x: r.minX + 4, y: at.y), anchor: .leading)
          textX = r.maxX + 6
        }
        if let tag = commit.tag { box(tag, Color(red: 1, green: 1, blue: 0.2)) }
        if let branch = commit.branch { box(branch, Color(red: 0.2, green: 0.9, blue: 0.2)) }
        let message = ctx.resolve(Text(commit.message).font(.system(size: 11)).foregroundColor(head ? .white : .black))
        if head {
          let w = message.measure(in: size).width
          ctx.fill(Path(CGRect(x: textX - 3, y: at.y - 8, width: min(w + 6, authorX - textX - 2), height: 16)), with: .color(Color(red: 0.2, green: 0.4, blue: 0.75)))
        }
        // (A long message stops short of the author column.)
        var clipped = ctx
        clipped.clip(to: Path(CGRect(x: 0, y: 0, width: authorX - 6, height: size.height)))
        clipped.draw(message, at: CGPoint(x: textX, y: at.y), anchor: .leading)
        ctx.draw(Text(commit.author).font(.system(size: 10)).foregroundColor(Color(white: 0.25)), at: CGPoint(x: authorX + 6, y: at.y), anchor: .leading)
      }
      ctx.fill(Path(CGRect(x: authorX, y: 0, width: 1, height: size.height)), with: .color(Color(white: 0.75)))
    }
    .background(Color.white)
  }
}

private struct RevolutionGit: View {
  let t: Double

  /// Oldest first.
  private static let commits: [GitCommit] = [
    GitCommit(lane: 0, parents: [], message: "Initial commit: the Ancien Régime (absolute monarchy)", author: "House of Bourbon", tag: "ancien-régime"),
    GitCommit(lane: 0, parents: [0], message: "Treasury empty: call the Estates-General (May 1789)", author: "Louis XVI"),
    GitCommit(lane: 1, parents: [1], message: "Tennis Court Oath: we are the National Assembly", author: "Third Estate"),
    GitCommit(lane: 1, parents: [2], message: "Storm the Bastille (14 July 1789)", author: "the Paris crowd"),
    GitCommit(lane: 1, parents: [3], message: "Abolish feudalism; add Declaration of the Rights of Man", author: "National Assembly", branch: "national-assembly"),
    GitCommit(lane: 0, parents: [1, 4], message: "Merge branch 'national-assembly': constitutional monarchy", author: "National Assembly", tag: "monarchy-1791"),
    GitCommit(lane: 2, parents: [5], message: "Declare war on Austria (April 1792)", author: "Legislative Assembly"),
    GitCommit(lane: 0, parents: [5], message: "Storm the Tuileries: suspend the king (10 Aug 1792)", author: "the sans-culottes"),
    GitCommit(lane: 2, parents: [6], message: "Valmy: the invasion is stopped (20 Sept 1792)", author: "Kellermann"),
    GitCommit(lane: 0, parents: [7], message: "Abolish the monarchy (22 Sept 1792)", author: "National Convention", tag: "first-republic"),
    GitCommit(lane: 0, parents: [9], message: "Remove Louis XVI (21 Jan 1793)", author: "National Convention"),
    GitCommit(lane: 1, parents: [10], message: "Committee of Public Safety: the Terror (1793–94)", author: "Robespierre", branch: "terror"),
    GitCommit(lane: 0, parents: [10, 11], message: "Revert \"the Terror\": Thermidor (July 1794)", author: "the Convention"),
    GitCommit(lane: 0, parents: [12], message: "Constitution of Year III: five Directors (1795)", author: "the Convention", tag: "directory"),
    GitCommit(lane: 3, parents: [8], message: "Italian campaign (1796–97)", author: "Bonaparte"),
    GitCommit(lane: 3, parents: [14], message: "Egypt (1798)", author: "Bonaparte", branch: "napoleon"),
    GitCommit(lane: 0, parents: [13, 15], message: "Merge branch 'napoleon': 18 Brumaire, the Consulate (1799)", author: "Bonaparte", tag: "consulate"),
    GitCommit(lane: 2, parents: [8], message: "Peace of Amiens (1802)", author: "First Consul", branch: "revolutionary-wars"),
    GitCommit(lane: 0, parents: [16], message: "Add Civil Code (March 1804)", author: "First Consul"),
    GitCommit(lane: 0, parents: [18], message: "Crown self Emperor (2 Dec 1804)", author: "Napoleon I", tag: "empire", branch: "france"),
  ]


  static let searchText = commits.flatMap { [$0.message, $0.author, $0.tag ?? "", $0.branch ?? ""] }.filter { !$0.isEmpty }

  var body: some View {
    let all = Self.commits
    GitGraph(commits: all, shown: Int((Double(all.count) * min(1, t / 0.82)).rounded(.up)))
  }
}

/// The primates' family tree as a repository's history: our own line is the trunk, and every other
/// kind of primate is a branch forked from it, in the order they went their own way.
private struct PrimateGit: View {
  /// The event (of the age of mammals) it's shown at.
  let stage: Int
  let t: Double

  /// Oldest first.
  private static let commits: [GitCommit] = [
    GitCommit(lane: 0, parents: [], message: "Initial commit: Purgatorius, squirrel-sized, up a tree (~66 Ma)", author: "a K–Pg survivor", tag: "primates"),
    GitCommit(lane: 0, parents: [0], message: "Add grasping hands, nails for claws, eyes that face forward (~56 Ma)", author: "the first true primates"),
    GitCommit(lane: 1, parents: [1], message: "Fork: keep the wet nose; add a comb made of teeth", author: "Strepsirrhini", branch: "lemurs-lorises"),
    GitCommit(lane: 0, parents: [1], message: "Dry nose. Remove vitamin C synthesis (known issue: scurvy)", author: "Haplorhini", tag: "dry-noses"),
    GitCommit(lane: 2, parents: [3], message: "Fork: eyes each as big as the brain; night shift", author: "Tarsiiformes", branch: "tarsiers"),
    GitCommit(lane: 0, parents: [3], message: "Bigger brain; daytime; live in troops (~45–40 Ma)", author: "Anthropoidea", tag: "monkeys"),
    GitCommit(lane: 3, parents: [5], message: "Fork: raft across the Atlantic to South America (~35 Ma)", author: "Platyrrhini", branch: "new-world-monkeys"),
    GitCommit(lane: 0, parents: [5], message: "Full colour vision, to tell ripe fruit from unripe", author: "Catarrhini"),
    GitCommit(lane: 1, parents: [7], message: "Fork: keep the tail (~30–25 Ma)", author: "Cercopithecoidea", branch: "old-world-monkeys"),
    GitCommit(lane: 0, parents: [7], message: "Remove tail (~25 Ma)", author: "Hominoidea", tag: "apes"),
    GitCommit(lane: 2, parents: [9], message: "Fork: Proconsul and kin, across Africa (~20 Ma; abandoned)", author: "Proconsulidae", branch: "proconsul"),
    GitCommit(lane: 3, parents: [9], message: "Fork: very long arms; swing, and sing duets (~20–17 Ma)", author: "Hylobatidae", branch: "gibbons"),
    GitCommit(lane: 0, parents: [9], message: "Bigger body, bigger brain, slower childhood", author: "Hominidae", tag: "great-apes"),
    GitCommit(lane: 1, parents: [12], message: "Fork: stay in Asia, stay in the trees (~16–13 Ma)", author: "Ponginae", branch: "orangutans"),
    GitCommit(lane: 2, parents: [13], message: "Fork: Gigantopithecus, 3 m tall, eats bamboo (abandoned ~300 ka)", author: "Ponginae", branch: "gigantopithecus"),
    GitCommit(lane: 0, parents: [12], message: "The African apes (~10 Ma)", author: "Homininae"),
    GitCommit(lane: 3, parents: [15], message: "Fork: the largest primate alive; mostly salad (~10–8 Ma)", author: "Gorillini", branch: "gorillas"),
    GitCommit(lane: 0, parents: [15], message: "Last ancestor shared with the chimpanzees (~7–6 Ma)", author: "unknown"),
    GitCommit(lane: 1, parents: [17], message: "Fork: chimpanzees (bonobos fork from these, ~2 Ma)", author: "Panini", branch: "chimps-bonobos"),
    GitCommit(lane: 0, parents: [17], message: "WIP: stand up", author: "Hominini", tag: "hominins", branch: "main"),
  ]

  /// How many commits there are by the end of each event the graph is shown at.
  static let stages: [Int: Int] = [0: 1, 5: 7, 7: 10, 8: 11, 9: 12, 10: 15, 11: 17, 12: 20]

  /// The commits added at this stage.
  static func searchText(_ stage: Int) -> [String] {
    let to = stages[stage] ?? commits.count, from = stages.filter { $0.key < stage }.values.max() ?? 0
    return commits[from..<to].flatMap { [$0.message, $0.author, $0.tag ?? "", $0.branch ?? ""] }.filter { !$0.isEmpty }
  }

  var body: some View {
    let to = Self.stages[stage] ?? Self.commits.count
    let from = Self.stages.filter { $0.key < stage }.values.max() ?? 0
    GitGraph(commits: Self.commits, shown: from + Int((Double(to - from) * min(1, t / 0.7)).rounded(.up)))
  }
}

/// The Great Wall as the alert a desktop firewall puts up when it has blocked a program: a colored band
/// with a shield, who was blocked (the Xiongnu, the steppe confederation the Qin joined their walls up
/// against), which networks to allow them on, a link about the risks, Allow access and Cancel.
private struct WallAlert: View {
  let t: Double
  private static let band = LinearGradient(colors: [Color(red: 0.05, green: 0.33, blue: 0.42), Color(red: 0.1, green: 0.5, blue: 0.45)], startPoint: .leading, endPoint: .trailing)

  private func check(_ on: Bool, _ dim: Bool, _ text: String) -> some View {
    HStack(alignment: .top, spacing: 7) {
      ZStack {
        Rectangle().fill(dim ? Color(white: 0.92) : .white).frame(width: 12, height: 12).overlay(Rectangle().stroke(Color(white: dim ? 0.65 : 0.25)))
        if on { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(dim ? Color(white: 0.55) : .black) }
      }
      .padding(.top, 2)
      Text(text).font(.system(size: 11)).foregroundStyle(dim ? Color(white: 0.5) : .black).fixedSize(horizontal: false, vertical: true)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "shield.lefthalf.filled").font(.system(size: 30)).foregroundStyle(.white, Color(red: 0.95, green: 0.75, blue: 0.2))
          .symbolRenderingMode(.palette)
        Text("The Great Wall has blocked some features of this horde").font(.system(size: 15)).foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 14).frame(height: 62)
      .background(Self.band)
      VStack(alignment: .leading, spacing: 9) {
        Text("The Great Wall has blocked some features of the Xiongnu on all northern and north-western frontiers.")
          .font(.system(size: 11)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
        HStack(alignment: .top, spacing: 14) {
          Image(systemName: "figure.equestrian.sports").font(.system(size: 28)).foregroundStyle(Color(red: 0.75, green: 0.35, blue: 0.1))
            .frame(width: 44, height: 44)
          Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
            GridRow { Text("Name:"); Text("Xiongnu") }
            GridRow { Text("Publisher:"); Text("Modu Chanyu, steppe confederation") }
            GridRow { Text("Path:"); Text("N:\\steppe\\ordos\\raid.exe") }
          }
          .font(.system(size: 11)).foregroundStyle(.black)
        }
        .padding(.leading, 40)
        .opacity(smooth(t, 0.05, 0.2))
        Text("Begun under Qin, 221 BCE, by joining older walls; rebuilt for 1,800 years. Allow the Xiongnu to communicate on these networks:")
          .font(.system(size: 11)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 6) {
          check(true, true, "Private networks, such as border markets and marriage alliances. The wall is already configured for this network type.")
          check(t > 0.6, false, "Public networks, such as the Silk Road and the capital (not recommended because these networks often have silk and grain)")
        }
        .padding(.leading, 14)
        Text("What are the risks of allowing a horde through a wall?").font(.system(size: 11)).underline().foregroundStyle(Color(red: 0, green: 0.3, blue: 0.75))
          .padding(.top, 2)
        Spacer(minLength: 0)
        Rectangle().fill(Color(white: 0.85)).frame(height: 1)
        HStack(spacing: 8) {
          Spacer()
          Label("Allow access", systemImage: "shield.lefthalf.filled").font(.system(size: 11)).foregroundStyle(.black)
            .padding(.horizontal, 12).frame(height: 22).background(Color(white: 0.9)).overlay(Rectangle().stroke(Color(red: 0, green: 0.45, blue: 0.85), lineWidth: 1.5))
          Text("Cancel").font(.system(size: 11)).foregroundStyle(.black)
            .padding(.horizontal, 22).frame(height: 22).background(Color(white: 0.9)).overlay(Rectangle().stroke(Color(white: 0.65)))
        }
      }
      .padding(.horizontal, 14).padding(.vertical, 10)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Color.white)
    }
  }
}

/// A printer's queue window, for Gutenberg's press in Mainz: the printer and its status at the top, then
/// the jobs. The Bible (1,286 pages, about 180 copies) is printing, its progress bar creeping along;
/// the indulgences and the schoolbook are done; the next job waits.
private struct PrintQueue: View {
  let t: Double

  var body: some View {
    let done = smooth(t, 0.05, 0.95)
    let copy = max(1, Int((done * 180).rounded()))
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "printer.fill").font(.system(size: 30)).foregroundStyle(Desk.text(0.75)).frame(width: 46)
        VStack(alignment: .leading, spacing: 2) {
          Text("Gutenberg Press").font(.system(size: 15, weight: .semibold)).foregroundStyle(Desk.text)
          Text(done < 1 ? "Printing copy \(copy) of about 180" : "Idle").font(.system(size: 11)).foregroundStyle(.secondary)
          Text("Mainz · movable metal type · about 6 pages an hour").font(.system(size: 10)).foregroundStyle(.secondary)
        }
        Spacer()
        ForEach(["pause.fill", "gearshape"], id: \.self) { symbol in
          Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(Desk.text(0.7))
            .frame(width: 28, height: 24).background(RoundedRectangle(cornerRadius: 5).fill(Desk.text(0.1)))
        }
      }
      .padding(14)
      Divider()
      job("Biblia Latina (42 lines per page).pdf", "1,286 pages · 2 volumes · paper and vellum", done < 1 ? "Printing" : "Completed", progress: done, by: "J. Gutenberg")
      Divider().padding(.leading, 48)
      job("Türkenkalender for 1455.pdf", "6 leaves · a warning about the Turks, in German", "Waiting", progress: nil, by: "J. Gutenberg")
      Divider().padding(.leading, 48)
      job("Indulgence form (fill in name).pdf", "1 page · thousands of copies · for Pope Nicholas V", "Completed 1454", progress: nil, by: "the Church")
      Divider().padding(.leading, 48)
      job("Donatus, Ars minor.pdf", "28 pages · Latin grammar for schoolboys", "Completed", progress: nil, by: "J. Gutenberg")
      Spacer(minLength: 0)
      HStack(spacing: 14) {
        Label("Ink: oil-based, lampblack", systemImage: "drop.fill")
        Spacer()
        Text("Before this: one Bible, one scribe, about three years").foregroundStyle(.secondary).lineLimit(1)
      }
      .font(.system(size: 10)).foregroundStyle(Desk.text(0.7))
      .padding(.horizontal, 14).frame(height: 26)
      .background(Desk.gray(0.16))
    }
    .background(Desk.gray(0.12))
  }

  private func job(_ name: String, _ detail: String, _ status: String, progress: Double?, by: String) -> some View {
    HStack(spacing: 10) {
      Image(systemName: "doc.richtext").font(.system(size: 18)).foregroundStyle(Desk.text(0.6)).frame(width: 24)
      VStack(alignment: .leading, spacing: 3) {
        Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(Desk.text).lineLimit(1)
        Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        if let progress {
          ProgressView(value: progress).tint(.blue).frame(maxWidth: 260)
        }
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 3) {
        Text(status).font(.system(size: 11)).foregroundStyle(status == "Printing" ? Color.blue : Color.secondary)
        Text(by).font(.system(size: 10)).foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 14).padding(.vertical, 8)
  }
}

/// A wallet app with the first money in it: the Lydian electrum coin as the card in front, and the
/// kinds of money that came before it stacked behind (their top edges showing).
private struct WalletApp: View {
  let t: Double

  private func card(_ title: String, _ detail: String, _ colors: [Color], dark: Bool, symbol: String) -> some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 13, weight: .semibold))
        Text(detail).font(.system(size: 10)).opacity(0.8)
      }
      Spacer()
      Image(systemName: symbol).font(.system(size: 15))
    }
    .foregroundStyle(dark ? Color.black.opacity(0.8) : .white)
    .padding(.horizontal, 14).padding(.top, 10)
    .frame(maxWidth: .infinity, minHeight: 150, alignment: .top)
    .background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.25)))
    .shadow(color: .black.opacity(0.35), radius: 4, y: -1)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Wallet").font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
        Spacer()
        Image(systemName: "plus.circle.fill").font(.system(size: 22)).foregroundStyle(.white.opacity(0.85))
      }
      // The coin in front.
      ZStack(alignment: .bottomLeading) {
        card("Lydian stater", "Electrum (gold and silver) · Sardis", [Color(red: 0.95, green: 0.82, blue: 0.45), Color(red: 0.72, green: 0.55, blue: 0.2)], dark: true, symbol: "wave.3.right")
        HStack(alignment: .bottom) {
          VStack(alignment: .leading, spacing: 2) {
            Text("KING ALYATTES").font(.system(size: 9, weight: .semibold)).opacity(0.7)
            Text("•••• ~600 BCE").font(.system(size: 14, weight: .medium).monospacedDigit())
            Text("⅓ stater = 4.7 g, stamped with a lion").font(.system(size: 10)).opacity(0.8)
          }
          Spacer()
          PhotoImage(key: "lydian").frame(width: 58, height: 58).clipShape(Circle()).overlay(Circle().stroke(.black.opacity(0.3)))
        }
        .foregroundStyle(Color.black.opacity(0.8))
        .padding(14)
      }
      .scaleEffect(0.96 + 0.04 * smooth(t, 0, 0.2), anchor: .top)
      Text(t > 0.5 ? "Paid: 1 stater · about a month's pay" : "Hold near a merchant in Sardis to pay")
        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity)
      // What money was before: only their top edges show.
      ZStack(alignment: .top) {
        card("Silver by weight: the shekel", "Mesopotamia · from ~2500 BCE", [Color(white: 0.8), Color(white: 0.5)], dark: true, symbol: "scalemass.fill")
        card("Cowrie shells", "China, India, Africa · from ~1200 BCE", [Color(red: 0.93, green: 0.88, blue: 0.78), Color(red: 0.75, green: 0.65, blue: 0.5)], dark: true, symbol: "seal.fill")
          .offset(y: 44)
        card("Spade and knife money", "Bronze · Zhou China · ~650 BCE", [Color(red: 0.25, green: 0.45, blue: 0.4), Color(red: 0.12, green: 0.25, blue: 0.22)], dark: false, symbol: "hammer.fill")
          .offset(y: 88)
      }
      .frame(height: 150, alignment: .top)
      .clipped()
      Text("Coming soon: Athens's silver owl (~510 BCE) · paper money, China (~1000 CE)")
        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45)).frame(maxWidth: .infinity)
      Spacer(minLength: 0)
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Color.black)
  }
}

/// A farming game of the casual, click-to-harvest kind: a slanted grid of plots on bright grass, a row
/// each of the Fertile Crescent's first crops growing from sprout to harvest, counters across the top,
/// a strip of seeds along the bottom, and a bubble when the wheat is ready. At stage 1 a pen appears
/// with the first herd animals.
private struct FarmGame: View {
  let stage: Int
  let t: Double

  private static let crops: [(name: String, grown: String)] = [("Wheat", "🌾"), ("Barley", "🌾"), ("Lentils", "🫘"), ("Peas", "🫛")]
  private static let animals: [(name: String, icon: String)] = [("Sheep", "🐑"), ("Goat", "🐐"), ("Cattle", "🐄"), ("Pig", "🐖")]

  /// How far along a plot is (0 bare soil … 3 ready), at stage 0; all ready once the animals come.
  private func growth(_ i: Int, _ j: Int) -> Int {
    if stage > 0 { return 3 }
    let start = 0.05 + 0.1 * Double(j) + 0.03 * Double(i)
    return max(0, min(3, Int((t - start) / 0.14) + (t > start ? 1 : 0) - 1))
  }

  var body: some View {
    let ready = stage > 0 || growth(3, 0) == 3
    ZStack {
      field
      // Counters.
      VStack {
        HStack(spacing: 8) {
          pill("🪙", "not invented yet")
          pill("⭐", stage > 0 ? "Level 3 · Herder" : ready ? "Level 2 · Farmer" : "Level 1 · Forager")
          Spacer()
          pill("👥", "5,000,000")
          pill("📅", stage > 0 ? "~8500 BCE" : "~9500 BCE")
        }
        Spacer()
        // Seeds, and at stage 1 the animals too.
        HStack(spacing: 6) {
          ForEach(Array(Self.crops.enumerated()), id: \.offset) { _, crop in tool(crop.grown, crop.name) }
          if stage > 0 { ForEach(Array(Self.animals.enumerated()), id: \.offset) { _, a in tool(a.icon, a.name).opacity(smooth(t, 0.1, 0.3)) } }
          Spacer()
          // (Never wider than what's left of the bar: at stage 1 the animals take most of it.)
          Text("Known issue: you can't stop playing").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            .lineLimit(1).minimumScaleFactor(0.6).padding(.trailing, 8)
        }
      }
      .padding(10)
      // The bubble.
      if ready {
        VStack(spacing: 5) {
          Text(stage > 0 ? "New neighbors moved in!" : "Your wheat is ready!").font(.system(size: 12, weight: .heavy)).foregroundStyle(Color(red: 0.35, green: 0.2, blue: 0.05))
          Text(stage > 0 ? "Sheep, goats, cattle and pigs" : "Harvest, and stay for next year?").font(.system(size: 10)).foregroundStyle(Color(red: 0.35, green: 0.2, blue: 0.05))
          Text(stage > 0 ? "Feed" : "Harvest").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(Capsule().fill(Color(red: 0.3, green: 0.7, blue: 0.15)).overlay(Capsule().stroke(.white, lineWidth: 1.5)))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 1, green: 0.95, blue: 0.75)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.6, green: 0.4, blue: 0.1), lineWidth: 2)))
        .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
        .scaleEffect(0.9 + 0.1 * smooth(t, stage > 0 ? 0.3 : 0.55, stage > 0 ? 0.4 : 0.65))   // about its own middle, before it's placed
        .position(x: 470, y: 120)
      }
    }
  }

  private func pill(_ icon: String, _ text: String) -> some View {
    HStack(spacing: 4) {
      Text(icon).font(.system(size: 12))
      Text(text).font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
    }
    .padding(.horizontal, 8).padding(.vertical, 4)
    .background(Capsule().fill(Color(red: 0.2, green: 0.4, blue: 0.75)).overlay(Capsule().stroke(.white.opacity(0.8), lineWidth: 1.5)))
  }

  private func tool(_ icon: String, _ name: String) -> some View {
    VStack(spacing: 1) {
      Text(icon).font(.system(size: 18))
      Text(name).font(.system(size: 8, weight: .heavy)).foregroundStyle(Color(red: 0.35, green: 0.2, blue: 0.05))
    }
    .frame(width: stage > 0 ? 42 : 46, height: 40)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color(red: 1, green: 0.93, blue: 0.7)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(red: 0.6, green: 0.4, blue: 0.1), lineWidth: 1.5)))
  }

  private var field: some View {
    Canvas { ctx, size in
      // Grass, in two greens.
      ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [Color(red: 0.55, green: 0.82, blue: 0.3), Color(red: 0.4, green: 0.7, blue: 0.22)]),
                                                                                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
      for k in 0..<40 {
        let x = CGFloat((k * 97) % 600) / 600 * size.width, y = CGFloat((k * 53) % 430) / 430 * size.height
        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 14, height: 5)), with: .color(Color(red: 0.35, green: 0.65, blue: 0.2).opacity(0.5)))
      }
      // The plots: a slanted 4 × 4 grid, a crop to a row, back to front.
      let hw: CGFloat = 46, hh: CGFloat = 23
      let origin = CGPoint(x: size.width * 0.36, y: size.height * 0.22)   // the same at both stages, so the field stays put when the herd arrives
      func center(_ i: Int, _ j: Int) -> CGPoint { CGPoint(x: origin.x + CGFloat(i - j) * hw, y: origin.y + CGFloat(i + j) * hh) }
      func diamond(_ c: CGPoint, _ inset: CGFloat = 3) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - hh + inset)); p.addLine(to: CGPoint(x: c.x + hw - inset * 2, y: c.y))
        p.addLine(to: CGPoint(x: c.x, y: c.y + hh - inset)); p.addLine(to: CGPoint(x: c.x - hw + inset * 2, y: c.y))
        p.closeSubpath()
        return p
      }
      for j in 0..<4 {
        for i in 0..<4 {
          let c = center(i, j)
          let g = growth(i, j)
          ctx.fill(diamond(c), with: .color(Color(red: 0.5, green: 0.33, blue: 0.16)))
          ctx.stroke(diamond(c), with: .color(Color(red: 0.36, green: 0.22, blue: 0.1)), lineWidth: 1.5)
          // Furrows.
          for f in [-0.4, 0.0, 0.4] {
            var line = Path()
            line.move(to: CGPoint(x: c.x - hw * 0.5 + CGFloat(f) * hw * 0.6, y: c.y - hh * 0.5 * (1 - CGFloat(f))))
            line.addLine(to: CGPoint(x: c.x + hw * 0.5 + CGFloat(f) * hw * 0.6, y: c.y + hh * 0.5 * (1 + CGFloat(f))))
            ctx.stroke(line, with: .color(Color(red: 0.36, green: 0.22, blue: 0.1).opacity(0.5)), lineWidth: 1)
          }
          guard g > 0 else { continue }
          let icon = g == 1 ? "🌱" : g == 2 ? "🌿" : Self.crops[j].grown
          for (dx, dy) in [(-14.0, 0.0), (10.0, -5.0), (0.0, 7.0)] {
            ctx.draw(Text(icon).font(.system(size: g == 3 ? 19 : 15)), at: CGPoint(x: c.x + dx, y: c.y + dy - 8))
          }
        }
        // The row's name, at its near end.
        let end = center(0, j)
        ctx.draw(Text(Self.crops[j].name).font(.system(size: 9, weight: .heavy)).foregroundColor(.white), at: CGPoint(x: end.x - hw * 0.62, y: end.y - hh * 0.62), anchor: .trailing)
      }
      // The farmer.
      ctx.draw(Text("🧑‍🌾").font(.system(size: 30)), at: CGPoint(x: origin.x + 4.6 * hw, y: origin.y + 1.2 * hh))
      // The pen, once there are animals.
      if stage > 0 {
        let pen = CGRect(x: size.width * 0.66, y: size.height * 0.5, width: 170, height: 110)
        ctx.fill(Path(roundedRect: pen, cornerRadius: 10), with: .color(Color(red: 0.62, green: 0.85, blue: 0.4).opacity(smooth(t, 0, 0.2))))
        var fence = Path(roundedRect: pen, cornerRadius: 10)
        for k in 1..<8 { fence.move(to: CGPoint(x: pen.minX + CGFloat(k) * pen.width / 8, y: pen.minY - 5)); fence.addLine(to: CGPoint(x: pen.minX + CGFloat(k) * pen.width / 8, y: pen.minY + 6)) }
        ctx.stroke(fence, with: .color(Color(red: 0.5, green: 0.33, blue: 0.16).opacity(smooth(t, 0, 0.2))), lineWidth: 3)
        for (k, a) in Self.animals.enumerated() {
          let shown = smooth(t, 0.12 + 0.12 * Double(k), 0.22 + 0.12 * Double(k))
          guard shown > 0 else { continue }
          let at = CGPoint(x: pen.minX + 36 + CGFloat(k % 2) * 84 + CGFloat(sin(t * 20 + Double(k))) * 4, y: pen.minY + 32 + CGFloat(k / 2) * 46)
          var icon = ctx
          icon.opacity = shown
          icon.draw(Text(a.icon).font(.system(size: 30)), at: at)
        }
      }
    }
  }
}

/// A terminal in which the giant animals of the Ice Age are deleted: `rm -rfv --no-preserve-animals
/// /dev/*`, a line per animal as it goes (where, and roughly when), the wolf refusing because it's in
/// use as a dog, then the tally by continent. The lines come as the event goes on.
private struct MegafaunaTerminal: View {
  let t: Double

  private enum Kind { case prompt, removed, error, output, comment }
  private static let lines: [(Kind, String, String)] = [
    (.prompt, "rm -rfv --no-preserve-animals /dev/*", ""),
    (.removed, "/dev/diprotodon", "Australia, ~45 ka"),
    (.removed, "/dev/giant_kangaroo", "Australia, ~45 ka"),
    (.removed, "/dev/cave_bear", "Europe, ~24 ka"),
    (.removed, "/dev/woolly_rhino", "Eurasia, ~14 ka"),
    (.removed, "/dev/dire_wolf", "Americas, ~13 ka"),
    (.removed, "/dev/mastodon", "North America, ~11 ka"),
    (.removed, "/dev/ground_sloth", "Americas, ~11 ka"),
    (.removed, "/dev/sabretooth", "Americas, ~10 ka"),
    (.removed, "/dev/glyptodon", "South America, ~10 ka"),
    (.removed, "/dev/mammoth", "~10 ka; Wrangel Island until ~4 ka"),
    (.removed, "/dev/irish_elk", "Eurasia, ~7.7 ka"),
    (.error, "rm: /dev/wolf: Resource busy (in use by 'dog', pid 1)", ""),
    (.error, "rm: /dev/horse: removed from /americas only", ""),
    (.prompt, "du --genera-lost /megafauna", ""),
    (.output, "Australia 88%   S America 83%   N America 72%   Eurasia 36%   Africa 18%", ""),
    (.prompt, "git blame", ""),
    (.comment, "# disputed: the climate, sapiens, or both", ""),
    (.prompt, "", ""),
  ]

  var body: some View {
    let shown = max(1, Int((Double(Self.lines.count) * min(1, t / 0.85)).rounded(.up)))
    VStack(alignment: .leading, spacing: 2.5) {
      ForEach(Array(Self.lines.prefix(shown).enumerated()), id: \.offset) { k, line in
        row(line.0, line.1, line.2, last: k == shown - 1)
      }
      Spacer(minLength: 0)
    }
    .font(.system(size: 11.5, design: .monospaced))
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color(red: 0.07, green: 0.08, blue: 0.1))
  }

  @ViewBuilder
  private func row(_ kind: Kind, _ text: String, _ note: String, last: Bool) -> some View {
    switch kind {
    case .prompt:
      (Text("sapiens@earth").foregroundColor(Color(red: 0.45, green: 0.85, blue: 0.45)) + Text(" ~ % ").foregroundColor(Color(white: 0.6))
        + Text(text).foregroundColor(.white) + Text(last ? "█" : "").foregroundColor(Color(white: 0.8)))
        .padding(.top, text.isEmpty || text.hasPrefix("rm") ? 0 : 6)
    case .removed:
      HStack(spacing: 0) {
        (Text("removed ").foregroundColor(Color(red: 0.95, green: 0.4, blue: 0.35)) + Text("'\(text)'").foregroundColor(Color(white: 0.85)))
          .frame(width: 250, alignment: .leading)
        Text("# " + note).foregroundColor(Color(white: 0.45))
      }
    case .error:
      Text(text).foregroundColor(Color(red: 0.95, green: 0.8, blue: 0.35))
    case .output:
      Text(text).foregroundColor(Color(white: 0.85))
    case .comment:
      Text(text).foregroundColor(Color(white: 0.5))
    }
  }
}

struct FindMyApp: View {
  let name, place, seen: String
  let t: Double
  static let images = ["otzi-map"]
  /// What he was carrying, and where each thing stands.
  private static let items: [(symbol: String, name: String, status: String)] = [
    ("hammer.fill", "Copper axe", "With Ötzi"),
    ("figure.archery", "Yew longbow", "Unfinished"),
    ("arrow.up.right", "Quiver", "14 arrows · 2 finished"),
    ("suit.diamond.fill", "Flint dagger", "With Ötzi"),
    ("flame.fill", "Ember carrier", "Out of charge"),
    ("hat.cap.fill", "Bearskin cap", "With Ötzi"),
  ]
  var body: some View {
    let found = smooth(t, 0.5, 0.6)
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 0) {
          ForEach(["People", "Devices", "Items"], id: \.self) { tab in
            Text(tab).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Desk.text(tab == "People" ? 1 : 0.6))
              .frame(maxWidth: .infinity).padding(.vertical, 4)
              .background(RoundedRectangle(cornerRadius: 5).fill(Desk.text(tab == "People" ? 0.18 : 0)))
          }
        }
        .padding(2).background(RoundedRectangle(cornerRadius: 7).fill(Desk.text(0.07))).padding(.bottom, 4)
        HStack(spacing: 8) {
          avatar(30, found: found)
          VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Desk.text)
            Text(found > 0.5 ? "Found, 5,300 years on" : "No location found").font(.system(size: 10)).foregroundStyle(found > 0.5 ? Color.green : Desk.text(0.55)).lineLimit(1)
          }
          Spacer(minLength: 0)
        }
        .padding(7).background(RoundedRectangle(cornerRadius: 7).fill(Color.blue.opacity(0.55)))
        Text("WITH \(name.uppercased())").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Desk.text(0.45)).padding(.top, 8).padding(.leading, 4)
        ForEach(Array(Self.items.enumerated()), id: \.offset) { _, item in
          HStack(spacing: 8) {
            Image(systemName: item.symbol).font(.system(size: 11)).foregroundStyle(Desk.text(0.85))
              .frame(width: 24, height: 24).background(Circle().fill(Desk.text(0.12)))
            VStack(alignment: .leading, spacing: 0) {
              Text(item.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Desk.text)
              Text(item.status).font(.system(size: 9.5)).foregroundStyle(Desk.text(0.5))
            }
            Spacer(minLength: 0)
          }
          .padding(.horizontal, 5).padding(.vertical, 2)
        }
        Spacer(minLength: 0)
      }
      .padding(10).frame(width: 192).frame(maxHeight: .infinity).background(Desk.gray(0.16))
      GeometryReader { geo in
        let size = geo.size, pin = CGPoint(x: size.width * 0.5, y: size.height * 0.56)
        let pulse = (t * 5).truncatingRemainder(dividingBy: 1)
        ZStack(alignment: .topLeading) {
          Group {
            if let img = ProloguePhotos.image("otzi-map") { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
            else { Color(red: 0.86, green: 0.88, blue: 0.84) }
          }
          .frame(width: size.width, height: size.height).clipped()
          // The border follows the watershed; he lay just on the southern side of it.
          Path { p in
            let ys: [CGFloat] = [0.40, 0.44, 0.40, 0.47, 0.52, 0.50, 0.53, 0.50, 0.52, 0.47, 0.50]
            for (k, y) in ys.enumerated() {
              let point = CGPoint(x: size.width * CGFloat(k) / CGFloat(ys.count - 1), y: size.height * y)
              if k == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
          }
          .stroke(Color(red: 0.55, green: 0.3, blue: 0.6).opacity(0.75), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round, dash: [7, 4, 2, 4]))
          label("AUSTRIA", spaced: true).position(x: size.width * 0.8, y: size.height * 0.16)
          label("ITALY", spaced: true).position(x: size.width * 0.82, y: size.height * 0.64)
          label("▲ Fineilspitze 3,514 m").position(x: size.width * 0.2, y: size.height * 0.33)
          label("Tisenjoch 3,210 m").position(x: size.width * 0.66, y: size.height * 0.47)
          Circle().fill(Color.green.opacity(0.22 * found)).frame(width: 74, height: 74).position(pin)
          Circle().stroke(Color.green.opacity((1 - pulse) * found), lineWidth: 2).frame(width: 34 + 70 * pulse, height: 34 + 70 * pulse).position(pin)
          VStack(spacing: -3) {
            avatar(34, found: found).overlay(Circle().stroke(.white, lineWidth: 3)).shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 10)).foregroundStyle(.white)
          }
          .position(x: pin.x, y: pin.y - 22)
          VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
              Text(name).font(.system(size: 16, weight: .bold))
              Spacer()
              Label(found > 0.5 ? "Found" : "Lost Mode", systemImage: found > 0.5 ? "checkmark.circle.fill" : "lock.fill")
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(found > 0.5 ? Color.green : Color.red)
            }
            Text(place).font(.system(size: 11))
            Text(found > 0.5 ? "Found 19 September 1991 by two hikers, 92 m inside Italy" : "Last seen ~3300 BCE · No signal for 5,291 years")
              .font(.system(size: 10.5)).foregroundStyle(Desk.text(0.6)).lineLimit(1)
            HStack(spacing: 6) {
              action("speaker.wave.2.fill", "Play Sound")
              action("arrow.triangle.turn.up.right.diamond.fill", "Directions")
              action(found > 0.5 ? "bell.badge.fill" : "bell.fill", found > 0.5 ? "Notified" : "Notify When Found", on: true)
            }
          }
          .foregroundStyle(Desk.text)
          .padding(11).frame(width: min(360, size.width - 24))
          .background(RoundedRectangle(cornerRadius: 12).fill(Desk.gray(0.15).opacity(0.96)).shadow(color: .black.opacity(0.3), radius: 8, y: 3))
          .position(x: 12 + min(360, size.width - 24) / 2, y: size.height - 62)
          .opacity(smooth(t, 0.08, 0.18))
        }
      }
      .clipped()
    }
  }

  private func avatar(_ side: CGFloat, found: Double) -> some View {
    Circle().fill(LinearGradient(colors: [Color(red: 0.75, green: 0.5, blue: 0.3), Color(red: 0.5, green: 0.3, blue: 0.18)], startPoint: .top, endPoint: .bottom))
      .frame(width: side, height: side)
      .overlay(Text(String(name.prefix(1))).font(.system(size: side * 0.48, weight: .bold)).foregroundStyle(.white))
      .saturation(0.25 + 0.75 * found)
  }

  private func label(_ text: String, spaced: Bool = false) -> some View {
    Text(text).font(.system(size: spaced ? 11 : 9.5, weight: .semibold)).tracking(spaced ? 4 : 0)
      .foregroundStyle(Color(red: 0.3, green: 0.3, blue: 0.36).opacity(spaced ? 0.6 : 0.9))
      .shadow(color: .white, radius: 1.5).fixedSize()
  }

  private func action(_ symbol: String, _ text: String, on: Bool = false) -> some View {
    Label(text, systemImage: symbol).font(.system(size: 10, weight: .medium)).lineLimit(1).fixedSize()
      .foregroundStyle(on ? Color.white : Desk.text(0.9))
      .padding(.horizontal, 8).padding(.vertical, 5)
      .background(Capsule().fill(on ? Color.blue : Desk.text(0.12)))
  }
}

private struct UpdateApp: View {
  let name, version: String
  let notes: [String]
  let t: Double
  var body: some View {
    let progress = smooth(t, 0.15, 0.75)
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 14) {
        Image(systemName: "gearshape.2.fill").font(.system(size: 40)).foregroundStyle(.gray)
        VStack(alignment: .leading, spacing: 4) {
          Text(progress < 1 ? "\(name) \(version) is available" : "\(name) is up to date").font(.system(size: 17, weight: .semibold))
          Text(progress < 1 ? (progress > 0 ? "Installing… \(Int(progress * 100))%" : "Ready to install") : "Version \(version) installed").font(.system(size: 12)).foregroundStyle(.secondary)
        }
      }
      ProgressView(value: progress).progressViewStyle(.linear).tint(.blue)
      VStack(alignment: .leading, spacing: 6) {
        Text("What's new").font(.system(size: 12, weight: .semibold))
        ForEach(Array(notes.enumerated()), id: \.offset) { k, n in
          Label(n, systemImage: k == notes.count - 1 && n.hasPrefix("Known issue") ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.system(size: 12))
            .foregroundStyle(n.hasPrefix("Known issue") ? Color.orange : Desk.text)
            .opacity(smooth(t, 0.1 + 0.1 * Double(k), 0.2 + 0.1 * Double(k)))
        }
      }
      Spacer()
    }
    .foregroundStyle(Desk.text)
    .padding(22)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Desk.gray(0.13))
  }
}

private struct TrashApp: View {
  let message: String
  let items: [String]
  let t: Double
  var body: some View {
    let emptied = smooth(t, 0.55, 0.8)
    ZStack {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(items.enumerated()), id: \.offset) { k, item in
          HStack(spacing: 8) {
            Image(systemName: "doc.fill").foregroundStyle(Color(white: 0.6))
            Text(item).font(.system(size: 12)).foregroundStyle(Desk.text)
            Spacer()
          }
          .padding(.horizontal, 14).padding(.vertical, 6)
          .opacity(1 - smooth(emptied, Double(k) * 0.12, Double(k) * 0.12 + 0.4))
        }
        Spacer()
        Text(emptied >= 1 ? "Trash is empty" : "\(items.count) items").font(.system(size: 11)).foregroundStyle(.secondary).padding(12)
      }
      .padding(.top, 10)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Desk.gray(0.12))
      // The confirmation sheet.
      VStack(spacing: 12) {
        Image(systemName: "trash.fill").font(.system(size: 34)).foregroundStyle(Desk.text)
        Text("Are you sure you want to empty the Trash?").font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center)
        Text(message + " You can't undo this action.").font(.system(size: 11)).multilineTextAlignment(.center).foregroundStyle(.secondary)
        HStack(spacing: 10) {
          Text("Cancel").frame(maxWidth: .infinity).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 6).fill(Desk.gray(0.3)))
          Text("Empty Trash").frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.blue.opacity(t > 0.45 && t < 0.55 ? 0.6 : 1)))
        }
        .font(.system(size: 12, weight: .medium))
      }
      .foregroundStyle(Desk.text)
      .padding(18)
      .frame(width: 300)
      .background(RoundedRectangle(cornerRadius: 12).fill(Desk.gray(0.2)))
      .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
      .opacity(smooth(t, 0.05, 0.15) * (1 - smooth(t, 0.5, 0.56)))
      .scaleEffect(0.95 + 0.05 * smooth(t, 0.05, 0.15))
    }
  }
}

/// Activity Monitor's Energy tab, 1760 → 1840: muscle, water and wind, then coal-fired steam
/// taking over (rough shares of Britain's mechanical power).
private struct ActivityApp: View {
  let t: Double
  var body: some View {
    let f = smooth(t, 0.1, 0.85)
    // (process, symbol, share in 1760, share in 1840)
    let rows: [(String, String, Double, Double)] = [
      ("Steam engines (coal)", "flame.fill", 0.05, 0.6), ("Horses", "hare.fill", 0.45, 0.2),
      ("People", "figure.walk", 0.25, 0.1), ("Water wheels", "drop.fill", 0.15, 0.07), ("Windmills", "wind", 0.1, 0.03),
    ]
    VStack(spacing: 0) {
      HStack {
        ForEach(["CPU", "Memory", "Energy", "Disk", "Network"], id: \.self) { tab in
          Text(tab).font(.system(size: 11, weight: tab == "Energy" ? .semibold : .regular))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5).fill(tab == "Energy" ? Desk.text(0.15) : .clear))
        }
      }
      .padding(8).frame(maxWidth: .infinity).background(Desk.gray(0.2))
      HStack {
        Text("Process Name").frame(width: 190, alignment: .leading)
        Text("Energy Impact").frame(width: 100, alignment: .trailing)
        Spacer()
      }
      .font(.system(size: 11, weight: .semibold)).foregroundStyle(Desk.text(0.6)).padding(.horizontal, 14).padding(.vertical, 6)
      ForEach(Array(rows.sorted { ($0.2 + ($0.3 - $0.2) * f) > ($1.2 + ($1.3 - $1.2) * f) }.enumerated()), id: \.element.0) { k, r in
        let share = r.2 + (r.3 - r.2) * f
        HStack(spacing: 8) {
          Image(systemName: r.1).frame(width: 18).foregroundStyle(r.0.hasPrefix("Steam") ? Color.orange : Desk.text(0.7))
          Text(r.0).frame(width: 164, alignment: .leading)
          Text(String(format: "%.0f", share * 100)).monospacedDigit().frame(width: 100, alignment: .trailing)
          GeometryReader { g in
            RoundedRectangle(cornerRadius: 3).fill(r.0.hasPrefix("Steam") ? Color.orange : Color.blue.opacity(0.7))
              .frame(width: g.size.width * share)
          }
          .frame(height: 10)
        }
        .font(.system(size: 12)).foregroundStyle(Desk.text)
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(k % 2 == 0 ? Desk.text(0.04) : .clear)
        .animation(.easeInOut(duration: 0.3), value: k)
      }
      Spacer(minLength: 0)
      Text(f < 0.5 ? "1760 · Britain" : "1840 · Britain: coal output up about fivefold")
        .font(.system(size: 11)).foregroundStyle(Desk.text(0.55)).padding(10)
    }
    .background(Desk.gray(0.12))
  }
}

/// Stocks: one ticker's price, drawn in as the years pass.
private struct StocksApp: View {
  let ticker, name: String
  let points: [(Double, Double)]
  let note: String
  let t: Double
  var body: some View {
    let f = smooth(t, 0.1, 0.8)
    let shown = max(1, Int((Double(points.count - 1) * f).rounded()) + 1)
    let last = points[min(points.count, shown) - 1]
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(ticker).font(.system(size: 22, weight: .bold))
        Text(name).font(.system(size: 12)).foregroundStyle(Desk.text(0.6))
        Spacer()
        Text(String(format: last.1 < 1 ? "$%.2f" : "$%.2f", last.1)).font(.system(size: 22, weight: .semibold).monospacedDigit())
      }
      Text(verbatim: "per barrel · \(Int(last.0))").font(.system(size: 11)).foregroundStyle(Desk.text(0.5))
      Canvas { ctx, size in
        let x0 = points.first!.0, x1 = points.last!.0
        let hi = points.map(\.1).max()!
        let pt = { (p: (Double, Double)) in CGPoint(x: CGFloat((p.0 - x0) / (x1 - x0)) * size.width, y: size.height * (1 - CGFloat(p.1 / hi)) * 0.92 + 4) }
        for g in 0...3 { ctx.fill(Path(CGRect(x: 0, y: size.height * CGFloat(g) / 3, width: size.width, height: 0.5)), with: .color(Desk.text(0.1))) }
        var line = Path()
        for (k, p) in points.prefix(shown).enumerated() { if k == 0 { line.move(to: pt(p)) } else { line.addLine(to: pt(p)) } }
        let falling = shown > 1 && points[shown - 1].1 < points[0].1
        ctx.stroke(line, with: .color(falling ? .red : .green), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        ctx.fill(Path(ellipseIn: CGRect(x: pt(last).x - 4, y: pt(last).y - 4, width: 8, height: 8)), with: .color(Desk.text))
        for (k, p) in points.enumerated() {
          ctx.draw(Text(verbatim: String(Int(p.0))).font(.system(size: 9)).foregroundColor(Desk.text(0.4)),
                   at: CGPoint(x: pt(p).x, y: size.height - 2), anchor: k == 0 ? .bottomLeading : k == points.count - 1 ? .bottomTrailing : .bottom)
        }
      }
      Text(note).font(.system(size: 11)).foregroundStyle(Desk.text(0.7)).opacity(smooth(t, 0.75, 0.9))
    }
    .foregroundStyle(Desk.text)
    .padding(16)
    .background(Desk.gray(0.04))
  }
}

/// A news app's front page: each headline arrives in turn.
private struct NewsApp: View {
  let masthead: String
  let items: [(String, String)]
  let t: Double
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(masthead).font(.custom("Times New Roman", size: 30).bold()).foregroundStyle(.black)
        .frame(maxWidth: .infinity).padding(.vertical, 10)
      Rectangle().fill(Color.black).frame(height: 2).padding(.horizontal, 16)
      ForEach(Array(items.enumerated()), id: \.offset) { k, item in
        let shown = smooth(t, 0.08 + 0.7 * Double(k) / Double(max(1, items.count)), 0.16 + 0.7 * Double(k) / Double(max(1, items.count)))
        let paragraph = item.0.isEmpty
        VStack(alignment: .leading, spacing: 3) {
          if paragraph {
            Text(item.1).font(.custom("Times New Roman", size: 14)).lineSpacing(2).foregroundStyle(.black)
              .fixedSize(horizontal: false, vertical: true)
          } else {
            Text(item.0.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(white: 0.4))
            Text(item.1).font(.custom("Times New Roman", size: k == items.count - 1 ? 20 : 17).bold()).foregroundStyle(.black)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .padding(.horizontal, 18).padding(.vertical, paragraph ? 6 : 9)
        .overlay(alignment: .bottom) { if !paragraph { Rectangle().fill(Color.black.opacity(0.12)).frame(height: 1).padding(.horizontal, 16) } }
        .opacity(shown).offset(y: 8 * (1 - shown))
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color(red: 0.97, green: 0.95, blue: 0.9))
  }
}

private struct CalculatorApp: View {
  let keys, result: String
  /// The keys start square and round into circles once = is pressed (the Babylonian one: its sixties
  /// are why a circle has 360 degrees).
  var rounds = false
  let t: Double
  var body: some View {
    let typed = String(Array(keys).prefix(Int(Double(keys.count) * smooth(t, 0.05, 0.5) + 0.5)))
    let done = t > 0.6
    VStack(spacing: 8) {
      Text(done ? result : (typed.isEmpty ? "0" : typed)).font(.system(size: 44, weight: .light)).monospacedDigit().foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.4)
      let rows = [["AC", "±", "%", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"], ["1", "2", "3", "+"], ["0", ".", "⌫", "="]]
      ForEach(0..<rows.count, id: \.self) { r in
        HStack(spacing: 8) {
          ForEach(rows[r], id: \.self) { k in
            let pressed = (k == "=" && t > 0.55 && t < 0.62) || (typed.last.map(String.init) == k && !done)
            Text(k).font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
              .frame(width: 48, height: 40)
              .background(RoundedRectangle(cornerRadius: rounds ? 3 + 17 * smooth(t, 0.62, 0.92) : 20, style: .continuous).frame(width: 40, height: 40).foregroundStyle(["÷", "×", "−", "+", "="].contains(k) ? Color.orange.opacity(pressed ? 0.6 : 1) : Color(white: pressed ? 0.55 : 0.3)))
          }
        }
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(white: 0.1))
  }
}

private struct TextEditApp: View {
  let title, text: String
  let t: Double
  var body: some View {
    let chars = Array(text)
    let shown = Int(Double(chars.count) * smooth(t, 0.05, 0.8))
    VStack(alignment: .leading) {
      (Text(String(chars.prefix(shown))) + Text(shown < chars.count && Int(t * 20) % 2 == 0 ? "|" : ""))
        .font(.system(size: chars.count < 20 ? 54 : 17, weight: chars.count < 20 ? .light : .regular, design: .serif))
        .foregroundStyle(Color(white: 0.1))
        .lineSpacing(6)
      Spacer()
    }
    .padding(30)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Artifacts.paper)
  }
}

private struct MusicApp: View {
  let track, artist, photo: String
  let t: Double
  var body: some View {
    HStack(spacing: 20) {
      PhotoImage(key: photo).frame(width: 190, height: 190).clipShape(RoundedRectangle(cornerRadius: 10)).shadow(radius: 10)
      VStack(alignment: .leading, spacing: 8) {
        Text(track).font(.system(size: 22, weight: .semibold))
        Text(artist).font(.system(size: 12)).foregroundStyle(.secondary)
        HStack(alignment: .bottom, spacing: 3) {
          ForEach(0..<26, id: \.self) { k in
            RoundedRectangle(cornerRadius: 1.5).fill(Color.pink)
              .frame(width: 4, height: 6 + 30 * CGFloat(abs(sin(t * 40 + Double(k) * 0.7) * sin(Double(k) * 1.3 + t * 13))))
          }
        }
        .frame(height: 40)
        ProgressView(value: t).tint(.pink)
        HStack(spacing: 26) {
          Image(systemName: "backward.fill"); Image(systemName: "pause.fill").font(.system(size: 24)); Image(systemName: "forward.fill")
        }
        .frame(maxWidth: .infinity)
      }
      .foregroundStyle(Desk.text)
    }
    .padding(22)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Desk.gray(0.12))
  }
}

private struct VoiceMemoApp: View {
  let title: String
  let t: Double
  var body: some View {
    VStack(spacing: 14) {
      Text(title).font(.system(size: 18, weight: .semibold))
      Text("4 October 1957 · 20.005 MHz").font(.system(size: 11)).foregroundStyle(.secondary)
      HStack(alignment: .center, spacing: 2) {
        ForEach(0..<70, id: \.self) { k in
          // Beep, pause, beep: Sputnik's 0.3-second tones.
          let phase = (Double(k) * 0.05 + t * 3).truncatingRemainder(dividingBy: 0.6)
          RoundedRectangle(cornerRadius: 1).fill(Color.red).frame(width: 3, height: phase < 0.3 ? 40 : 3)
        }
      }
      .frame(height: 50)
      Text(String(format: "00:%02d.%02d", Int(t * 30), Int(t * 3000) % 100)).font(.system(size: 26, weight: .light)).monospacedDigit()
      Text("beep… beep… beep…").font(.system(size: 12)).foregroundStyle(.secondary)
    }
    .foregroundStyle(Desk.text)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Desk.gray(0.1))
  }
}

private struct DiffApp: View {
  let a, b, verdict: String
  let t: Double

  /// Runs of lines: the same on both sides, or a difference (changed, deleted from the left, or
  /// inserted on the right) with how many lines it takes on each side.
  private enum Run { case same(Int), change(Int, Int) }
  private static let runs: [Run] = [.same(3), .change(1, 1), .same(2), .change(2, 0), .same(3), .change(0, 1), .same(2), .change(1, 1), .same(2)]
  private static let bases = Array("ACGT")
  /// A line of sequence, the same on both sides for a given seed.
  private static func line(_ seed: Int) -> [Character] {
    (0..<34).map { k in
      var h = UInt64(seed * 1000 + k + 1) &* 0x9E37_79B9_7F4A_7C15
      h ^= h >> 29; h = h &* 0xBF58_476D_1CE4_E5B9; h ^= h >> 32
      return bases[Int(h % 4)]
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Label("4 differences", systemImage: "arrow.left.arrow.right").font(.system(size: 11)).foregroundStyle(Desk.text(0.7))
        Spacer()
        Text("Actions: Choose left").font(.system(size: 11)).foregroundStyle(Desk.text(0.5))
      }
      .padding(.horizontal, 10).padding(.vertical, 6).background(Desk.gray(0.2))
      HStack(spacing: 0) {
        Text(a).frame(maxWidth: .infinity)
        Color.clear.frame(width: 44, height: 1)
        Text(b).frame(maxWidth: .infinity)
      }
      .font(.system(size: 11, weight: .semibold)).foregroundStyle(Desk.text(0.85)).padding(.vertical, 4).background(Desk.gray(0.16))
      Canvas { ctx, size in draw(&ctx, size) }
        .background(Desk.gray(0.1))
      Text(verdict).font(.system(size: 17, weight: .semibold)).foregroundStyle(Desk.text).padding(10)
        .frame(maxWidth: .infinity).background(Desk.gray(0.18)).opacity(smooth(t, 0.7, 0.8))
    }
  }

  private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
    let gutter: CGFloat = 44, rowH: CGFloat = 15, top: CGFloat = 8
    let pane = (size.width - gutter) / 2
    let leftX: CGFloat = 0, rightX = pane + gutter
    let font = Font.system(size: 10.5, design: .monospaced)
    let charW = ctx.resolve(Text("A").font(font)).measure(in: CGSize(width: 50, height: 50)).width
    let numW: CGFloat = 26
    let blue = Color(red: 0.35, green: 0.55, blue: 1), red = Color(red: 1, green: 0.35, blue: 0.35), green = Color(red: 0.3, green: 0.8, blue: 0.4)
    ctx.fill(Path(CGRect(x: pane, y: 0, width: gutter, height: size.height)), with: .color(Desk.gray(0.16)))
    func text(_ chars: [Character], x: CGFloat, y: CGFloat, number: Int, color: Color, marks: Set<Int> = [], mark: Color = .clear) {
      ctx.draw(Text("\(number)").font(.system(size: 9).monospacedDigit()).foregroundColor(Desk.text(0.3)),
               at: CGPoint(x: x + numW - 4, y: y + rowH / 2), anchor: .trailing)
      for m in marks {
        ctx.fill(Path(roundedRect: CGRect(x: x + numW + 4 + CGFloat(m) * charW - 0.5, y: y + 1, width: charW + 1, height: rowH - 2), cornerRadius: 2), with: .color(mark))
      }
      ctx.draw(Text(String(chars)).font(font).foregroundColor(color), at: CGPoint(x: x + numW + 4, y: y + rowH / 2), anchor: .leading)
    }
    var l = 0, r = 0, seed = 0, diff = 0
    for run in Self.runs {
      switch run {
      case .same(let n):
        for _ in 0..<n {
          let chars = Self.line(seed)
          text(chars, x: leftX, y: top + CGFloat(l) * rowH, number: l + 1, color: Desk.text(0.75))
          text(chars, x: rightX, y: top + CGFloat(r) * rowH, number: r + 1, color: Desk.text(0.75))
          l += 1; r += 1; seed += 1
        }
      case let .change(nl, nr):
        // Each difference lights up in turn.
        let shown = smooth(t, 0.08 + 0.14 * Double(diff), 0.16 + 0.14 * Double(diff))
        diff += 1
        let color = nl == 0 ? green : nr == 0 ? red : blue
        let ly0 = top + CGFloat(l) * rowH, ly1 = ly0 + CGFloat(nl) * rowH
        let ry0 = top + CGFloat(r) * rowH, ry1 = ry0 + CGFloat(nr) * rowH
        if nl > 0 { ctx.fill(Path(CGRect(x: leftX, y: ly0, width: pane, height: ly1 - ly0)), with: .color(color.opacity(0.22 * shown))) }
        if nr > 0 { ctx.fill(Path(CGRect(x: rightX, y: ry0, width: pane, height: ry1 - ry0)), with: .color(color.opacity(0.22 * shown))) }
        // Where one side has nothing, a line marks where the lines would go.
        if nl == 0 { ctx.fill(Path(CGRect(x: leftX, y: ly0 - 1, width: pane, height: 2)), with: .color(color.opacity(shown))) }
        if nr == 0 { ctx.fill(Path(CGRect(x: rightX, y: ry0 - 1, width: pane, height: 2)), with: .color(color.opacity(shown))) }
        // The connector across the gutter: the left side's span curving into the right's.
        var band = Path()
        let gl = pane, gr = pane + gutter, mid = pane + gutter / 2
        band.move(to: CGPoint(x: gl, y: ly0 - (nl == 0 ? 1 : 0)))
        band.addCurve(to: CGPoint(x: gr, y: ry0 - (nr == 0 ? 1 : 0)), control1: CGPoint(x: mid, y: ly0), control2: CGPoint(x: mid, y: ry0))
        band.addLine(to: CGPoint(x: gr, y: ry1 + (nr == 0 ? 1 : 0)))
        band.addCurve(to: CGPoint(x: gl, y: ly1 + (nl == 0 ? 1 : 0)), control1: CGPoint(x: mid, y: ry1), control2: CGPoint(x: mid, y: ly1))
        band.closeSubpath()
        ctx.fill(band, with: .color(color.opacity(0.35 * shown)))
        ctx.stroke(band, with: .color(color.opacity(0.9 * shown)), lineWidth: 1)
        // Changed lines differ by a letter or two (a point mutation); deleted and inserted ones
        // are whole stretches.
        for n in 0..<max(nl, nr) {
          let chars = Self.line(seed)
          var other = chars
          let marks: Set<Int> = nl > 0 && nr > 0 ? [(seed * 7) % 30 + 2, (seed * 11) % 30 + 3] : []
          for m in marks { other[m] = Self.bases[(Self.bases.firstIndex(of: chars[m])! + 2) % 4] }
          if n < nl { text(chars, x: leftX, y: ly0 + CGFloat(n) * rowH, number: l + n + 1, color: Desk.text(0.9), marks: marks, mark: color.opacity(0.55 * shown)) }
          if n < nr { text(nl > 0 ? other : chars, x: rightX, y: ry0 + CGFloat(n) * rowH, number: r + n + 1, color: Desk.text(0.9), marks: marks, mark: color.opacity(0.55 * shown)) }
          seed += 1
        }
        l += nl; r += nr
      }
    }
  }
}

private struct RemindersApp: View {
  let list: String
  let items: [String]
  let t: Double
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      let count = items.indices.filter { t > 0.15 + 0.17 * Double($0) }.count
      HStack(alignment: .firstTextBaseline) {
        Text(list).font(.system(size: 22, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
        Spacer()
        Text("\(items.count - count)").font(.system(size: 22, weight: .bold)).monospacedDigit()
      }
      .foregroundStyle(.orange)
      Text("\(count) Completed").font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, -8)
      ForEach(Array(items.enumerated()), id: \.offset) { k, item in
        let done = t > 0.15 + 0.17 * Double(k)
        HStack(spacing: 10) {
          Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 18)).foregroundStyle(done ? Color.orange : .gray)
          Text(item).font(.system(size: 15)).foregroundStyle(done ? Desk.text(0.5) : Desk.text).strikethrough(done)
        }
      }
      Spacer()
    }
    .padding(22)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Desk.gray(0.12))
  }
}

private struct PreviewApp: View {
  let doc, photo: String
  let t: Double
  var body: some View {
    HStack(spacing: 0) {
      VStack(spacing: 10) {
        ForEach(0..<3, id: \.self) { k in
          PhotoImage(key: photo).frame(width: 70, height: 90).clipped().overlay(RoundedRectangle(cornerRadius: 2).stroke(k == 0 ? Color.blue : .clear, lineWidth: 3)).opacity(k == 0 ? 1 : 0.5)
        }
        Spacer()
      }
      .padding(10).background(Desk.gray(0.16))
      GeometryReader { g in
        PhotoImage(key: photo, fill: false)
          .frame(width: g.size.width, height: g.size.height)
          .clipped()
      }
      .background(Desk.gray(0.3))
    }
  }
}

/// A dark code editor: the file is typed out with line numbers and syntax highlighting.
private struct CodeApp: View {
  let file, language, code: String
  let t: Double

  private static let keywords: Set<String> = ["law", "if", "else", "return", "let", "var", "func", "true", "false"]

  /// One line, colored: comments, keywords, numbers, `.cases`, calls and plain words.
  private func highlight(_ line: String) -> Text {
    if let r = line.range(of: "//") {
      return highlight(String(line[..<r.lowerBound])) + Text(String(line[r.lowerBound...])).foregroundColor(Color(red: 0.42, green: 0.6, blue: 0.33))
    }
    var out = Text("")
    var word = ""
    func flush(next: Character?) {
      guard !word.isEmpty else { return }
      let color: Color
      if Self.keywords.contains(word) { color = Color(red: 0.78, green: 0.47, blue: 0.86) }
      else if word.first!.isNumber { color = Color(red: 0.71, green: 0.81, blue: 0.66) }
      else if word.first == "." { color = Color(red: 0.31, green: 0.76, blue: 0.85) }
      else if next == "(" { color = Color(red: 0.86, green: 0.86, blue: 0.67) }
      else { color = Color(red: 0.61, green: 0.86, blue: 1) }
      out = out + Text(word).foregroundColor(color)
      word = ""
    }
    let chars = Array(line)
    for (n, ch) in chars.enumerated() {
      if ch.isLetter || ch.isNumber || (ch == "." && word.isEmpty && n + 1 < chars.count && chars[n + 1].isLetter) {
        word.append(ch)
      } else {
        flush(next: ch)
        out = out + Text(String(ch)).foregroundColor(Color(white: 0.8))
      }
    }
    flush(next: nil)
    return out
  }

  var body: some View {
    let typed = String(code.prefix(Int(Double(code.count) * smooth(t, 0.03, 0.85))))
    // The folder the file is in (its path's first part), and the file beside it.
    let folder: (name: String, other: String) = file.hasPrefix("luca/") ? ("luca", "CHANGELOG (empty)")
      : file.hasPrefix("diamond-sutra/") ? ("diamond-sutra", "sutra.txt") : ("babylon", "ur-nammu.law")
    let all = typed.components(separatedBy: "\n")
    // Scrolled to keep the line being typed in view.
    let first = max(0, all.count - 26)
    let lines = Array(all[first...])
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text("EXPLORER").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(white: 0.55))
        Label(folder.name, systemImage: "chevron.down").font(.system(size: 11)).foregroundStyle(Color(white: 0.75))
        Label(file.components(separatedBy: "/").last ?? file, systemImage: "doc.text").font(.system(size: 11)).foregroundStyle(.white)
          .padding(.vertical, 3).padding(.horizontal, 4).background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.1)))
        Label(folder.other, systemImage: "doc.text").font(.system(size: 11)).foregroundStyle(Color(white: 0.6))
        Spacer()
      }
      .padding(10)
      .frame(width: 150)
      .frame(maxHeight: .infinity)
      .background(Color(red: 0.15, green: 0.15, blue: 0.16))
      VStack(spacing: 0) {
        HStack(spacing: 0) {
          Text(file).font(.system(size: 11)).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6).background(Color(red: 0.12, green: 0.12, blue: 0.13))
          Spacer()
        }
        .background(Color(red: 0.17, green: 0.17, blue: 0.18))
        HStack(alignment: .top, spacing: 10) {
          VStack(alignment: .trailing, spacing: 2) {
            ForEach(0..<max(1, lines.count), id: \.self) { n in
              Text("\(first + n + 1)").foregroundStyle(Color(white: n == lines.count - 1 ? 0.8 : 0.4))
            }
          }
          VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(lines.enumerated()), id: \.offset) { n, line in
              (highlight(line) + Text(n == lines.count - 1 && Int(t * 20) % 2 == 0 ? "▏" : "").foregroundColor(.white))
                .lineLimit(1)
            }
          }
          Spacer(minLength: 0)
        }
        .font(.system(size: 14, design: .monospaced))
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: 0.12, green: 0.12, blue: 0.13))
        .clipped()
        HStack {
          Text(language).font(.system(size: 10))
          Spacer()
          Text("Ln \(all.count), Col \((all.last?.count ?? 0) + 1)").font(.system(size: 10)).monospacedDigit()
          Text("UTF-8").font(.system(size: 10))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background(Color(red: 0.0, green: 0.48, blue: 0.8))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .clipped()
  }
}

/// Math with _{…} subscripts and ^{…} superscripts, typeset in a serif italic.
func math(_ s: String, size: CGFloat) -> Text {
  var out = Text("")
  var rest = Substring(s)
  while let i = rest.firstIndex(where: { $0 == "_" || $0 == "^" }) {
    out = out + Text(String(rest[..<i])).font(.system(size: size, design: .serif).italic())
    let sub = rest[i] == "_"
    var after = rest[rest.index(after: i)...]
    let piece: Substring
    if after.first == "{", let close = after.firstIndex(of: "}") {
      piece = after[after.index(after: after.startIndex)..<close]
      after = after[after.index(after: close)...]
    } else {
      piece = after.prefix(1)
      after = after.dropFirst()
    }
    out = out + Text(String(piece)).font(.system(size: size * 0.62, design: .serif).italic()).baselineOffset(sub ? -size * 0.22 : size * 0.38)
    rest = after
  }
  return out + Text(String(rest)).font(.system(size: size, design: .serif).italic())
}

/// An Overleaf-style editor: the source is typed on the left, Recompile, and the typeset page
/// appears on the right.
private struct LatexApp: View {
  let file, author: String
  let source, typeset: [String]
  let caption: String
  let t: Double
  var body: some View {
    let code = (["\\documentclass{article}", "\\begin{document}", "\\begin{align*}"] + source.map { "  " + $0 + " \\\\" } + ["\\end{align*}", "\\end{document}"]).joined(separator: "\n")
    let typed = String(code.prefix(Int(Double(code.count) * smooth(t, 0.03, 0.55))))
    let compiling = t > 0.55 && t < 0.65
    let compiled = t >= 0.65
    VStack(spacing: 0) {
      HStack {
        Text(file).font(.system(size: 12, weight: .semibold))
        Spacer()
        HStack(spacing: 6) {
          if compiling { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise") }
          Text("Recompile")
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Desk.text)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.2, green: 0.55, blue: 0.3).opacity(compiling ? 0.6 : 1)))
      }
      .foregroundStyle(Desk.text)
      .padding(10)
      .background(Desk.gray(0.2))
      HStack(spacing: 0) {
        Text(typed + (compiled || Int(t * 24) % 2 == 1 ? "" : "▍"))
          .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(red: 0.85, green: 0.9, blue: 1))
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(10)
          .background(Color(red: 0.12, green: 0.13, blue: 0.17))
        VStack(spacing: 14) {
          if compiled {
            Text(author).font(.system(size: 11, design: .serif)).foregroundStyle(Color(white: 0.35))
            ForEach(Array(typeset.enumerated()), id: \.offset) { _, line in
              math(line, size: typeset.count > 2 ? 17 : 24).foregroundColor(.black)
            }
            Text(caption).font(.system(size: 11, design: .serif)).foregroundStyle(Color(white: 0.4)).padding(.top, 6)
          } else {
            Text("PDF").font(.system(size: 11)).foregroundStyle(Color(white: 0.6))
          }
          Spacer()
        }
        .padding(.top, 26).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Artifacts.paper)
      }
    }
  }
}

private struct CallApp: View {
  let people: [(String, String)]
  let chat: String
  let t: Double
  var body: some View {
    let speaker = Int(t * 8) % max(1, people.count)
    VStack(spacing: 8) {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: people.count > 4 ? 3 : 2), spacing: 8) {
        ForEach(Array(people.enumerated()), id: \.offset) { k, p in
          let joined = t > 0.05 + 0.5 / Double(max(1, people.count)) * Double(k)
          ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.2))
            if joined, p.0 == "camera-off" {
              // Camera off: just a name.
              VStack(spacing: 6) {
                Text(String(p.1.prefix(1))).font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
                  .frame(width: 54, height: 54).background(Circle().fill(Color(red: 0.35, green: 0.4, blue: 0.75)))
                Image(systemName: "video.slash.fill").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
              }
              .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if joined, let photo = ProloguePhotos.image(p.0) {
              // A webcam feed.
              Color.clear.overlay(Image(nsImage: photo).resizable().aspectRatio(contentMode: .fill)).clipShape(RoundedRectangle(cornerRadius: 8))
            } else if joined {
              Image(systemName: p.0).font(.system(size: 60)).foregroundStyle([Color(red: 0.75, green: 0.55, blue: 0.4), Color(red: 0.6, green: 0.55, blue: 0.5), Color(red: 0.55, green: 0.5, blue: 0.6), Color(red: 0.7, green: 0.55, blue: 0.48)][k % 4])
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
              Text("Joining…").font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 4) {
              Image(systemName: k == speaker && joined ? "mic.fill" : "mic.slash.fill").font(.system(size: 9))
              Text(p.1).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3).background(Capsule().fill(.black.opacity(0.5))).padding(6)
          }
          .overlay(RoundedRectangle(cornerRadius: 8).stroke(k == speaker && joined ? Color.green : .clear, lineWidth: 2))
          .frame(height: people.count > 4 ? 124 : 140)
        }
      }
      HStack {
        Text(chat).font(.system(size: 12)).foregroundStyle(.white)
          .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(0.8)))
          .opacity(smooth(t, 0.6, 0.75))
        Spacer()
      }
      HStack(spacing: 16) {
        ForEach(["mic.fill", "video.fill", "rectangle.on.rectangle", "message.fill"], id: \.self) { s in
          Image(systemName: s).font(.system(size: 14)).foregroundStyle(.white).frame(width: 34, height: 34).background(Circle().fill(Color(white: 0.25)))
        }
        Text("Leave").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(.red))
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(white: 0.1))
  }
}

private struct MailApp: View {
  let from, subject, text: String
  let t: Double
  /// The year on the messages, and what else is in the inbox, by who the letter is from.
  private var inbox: (year: String, others: [(String, String)]) {
    switch from {
    case "James Clerk Maxwell": return ("1867", [("William Thomson", "I shall call him a demon"), ("P. G. Tait", "Re: Re: quaternions")])
    case "Fernando Corbató": return ("1963", [("Operations", "The 7094 is down for maintenance at 2 am"), ("ARPA", "Re: Project MAC funding")])
    case "Imperator Caesar Augustus": return ("27 BCE", [("The Senate", "Re: Re: titles (how about “Augustus”?)"), ("Livia", "Dinner. And do stop saying “restored”")])
    default: return ("1956", [("Caltech", "Lab budget"), ("Ethyl Corp.", "Re: your lead claims")])
    }
  }
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(([(from, subject, true)] + inbox.others.map { ($0.0, $0.1, false) }).enumerated()), id: \.offset) { k, m in
          VStack(alignment: .leading, spacing: 2) {
            HStack {
              if m.2 && t < 0.2 { Circle().fill(.blue).frame(width: 7, height: 7) }
              Text(m.0).font(.system(size: 12, weight: .semibold))
              Spacer()
              Text(inbox.year).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Text(m.1).font(.system(size: 11)).foregroundStyle(.secondary)
          }
          .foregroundStyle(Desk.text)
          .padding(10)
          .background(k == 0 && t >= 0.2 ? Color.accentColor.opacity(0.6) : Color.clear)
        }
        Spacer()
      }
      .frame(width: 220)
      .background(Desk.gray(0.15))
      VStack(alignment: .leading, spacing: 10) {
        Text(subject).font(.system(size: 18, weight: .bold))
        Text("From: \(from)").font(.system(size: 11)).foregroundStyle(.secondary)
        Divider()
        Text(text).font(.system(size: 14)).lineSpacing(4)
        Spacer()
      }
      .foregroundStyle(Desk.text)
      .padding(16)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(Desk.gray(0.11))
      .opacity(smooth(t, 0.2, 0.35))
    }
  }
}

/// Earth's conditions through Microbial Earth, in a Weather window that stays open the whole chapter:
/// temperature, sky, oxygen, UV and the young Sun, changing event by event.
struct EarlyWeatherView: View {
  let event: Int
  let lu: Double

  /// Earth and Moon, after its window has shrunk into the globe: the magma ocean cooling (event −3),
  /// steam and the first water (−2), rain filling the oceans (−1).
  private static let magma = (temp: 230.0, sky: "Magma ocean, cooling", symbol: "flame.fill", o2: "none", uv: "Extreme")
  private static let steam = (temp: 150.0, sky: "Steam", symbol: "cloud.fog.fill", o2: "none", uv: "Extreme")
  private static let rain = (temp: 90.0, sky: "Rain for millions of years", symbol: "cloud.heavyrain.fill", o2: "none", uv: "Extreme")

  /// Per event of Microbial Earth: mean temperature (°C, rough), sky, O₂, UV index.
  private static let states: [(temp: Double, sky: String, symbol: String, o2: String, uv: String)] = [
    (40, "Hazy", "sun.haze.fill", "none", "Extreme"),           // origin of life
    (40, "Hazy", "sun.haze.fill", "none", "Extreme"),           // LUCA
    (38, "Hazy", "sun.haze.fill", "none", "Extreme"),
    (38, "Hazy", "sun.haze.fill", "none", "Extreme"),
    (45, "Meteor showers", "sparkles", "none", "Extreme"),      // bombardment
    (35, "Hazy", "sun.haze.fill", "none", "Extreme"),
    (35, "Hazy", "sun.haze.fill", "none", "Extreme"),
    (32, "Hazy", "sun.haze.fill", "none", "Extreme"),
    (32, "Methane haze", "smoke.fill", "none", "Extreme"),      // anoxygenic photosynthesis
    (30, "Methane haze", "smoke.fill", "none", "Extreme"),
    (28, "Methane haze", "smoke.fill", "none", "Extreme"),
    (26, "Methane haze", "smoke.fill", "trace", "Extreme"),     // cyanobacteria
    (25, "Methane haze", "smoke.fill", "trace", "Extreme"),
    (20, "Clearing", "sun.max.fill", "~1%", "Very high"),       // Great Oxidation
    (-40, "Snow", "snowflake", "~1%", "High"),                  // Huronian
    (15, "Clear", "sun.max.fill", "~1%", "Low"),                // ozone layer
  ]

  var body: some View {
    // Event −1: the oceans forming, cooling from steam to rain.
    let s = Self.states
    let early = [Self.magma, Self.steam, Self.rain]
    let a = event < 0 ? early[max(0, 3 + event)] : s[min(event, s.count - 1)]
    let prev = event <= -3 ? (temp: 1200.0, sky: "", symbol: "", o2: "", uv: "") : event < 0 ? early[2 + event] : event == 0 ? Self.rain : s[min(event, s.count - 1) - 1]
    let temp = Int((prev.temp + (a.temp - prev.temp) * smooth(lu, 0.05, 0.6)).rounded())
    let cold = a.temp < 0
    VStack(spacing: 4) {
      Text("Earth").font(.system(size: 20, weight: .medium))
      Text("\(temp)°").font(.system(size: 60, weight: .thin)).monospacedDigit()
      Label(a.sky, systemImage: a.symbol).font(.system(size: 13, weight: .medium))
      Spacer(minLength: 6)
      VStack(spacing: 8) {
        row("aqi.medium", "Oxygen", a.o2)
        row("sun.max.trianglebadge.exclamationmark", "UV index", a.uv)
        row("sun.min.fill", "Sun", "~80% of today's brightness")
        row("drop.fill", "Oceans", event == -3 ? "none yet" : event == -2 ? "the first water" : event == -1 ? "filling" : "global, iron-rich" + (event >= 13 ? ", rusting" : ""))
      }
      .padding(12)
      .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.15)))
    }
    .foregroundStyle(.white)
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(LinearGradient(colors: event == -3 ? [Color(red: 0.75, green: 0.25, blue: 0.1), Color(red: 0.95, green: 0.55, blue: 0.2)]
                                             : cold ? [Color(red: 0.45, green: 0.6, blue: 0.85), Color(red: 0.75, green: 0.85, blue: 0.95)]
                                             : event >= 13 ? [Color(red: 0.3, green: 0.55, blue: 0.9), Color(red: 0.55, green: 0.75, blue: 0.95)]
                                             : [Color(red: 0.8, green: 0.55, blue: 0.35), Color(red: 0.9, green: 0.72, blue: 0.5)],
                               startPoint: .top, endPoint: .bottom))
  }

  private func row(_ symbol: String, _ label: String, _ value: String) -> some View {
    HStack {
      Label(label, systemImage: symbol).font(.system(size: 11)).opacity(0.85)
      Spacer()
      Text(value).font(.system(size: 12, weight: .semibold))
    }
  }
}

// MARK: - Earth and Moon

/// The young Earth through the Earth and Moon chapter (`u` from 0 to 1): it grows from colliding
/// rocks, Theia strikes, the debris rings it and gathers into the Moon, then the Earth cools and its
/// oceans fill. The window holding it shrinks into the corner globe partway through.
struct EarthBirthView: View {
  let u: Double

  private static func noise(_ i: Int, _ salt: Int) -> Double {
    var z = UInt64(bitPattern: Int64(i &* 7919 &+ salt &* 104_729 &+ 31)) &+ 0x9E37_79B9_7F4A_7C15
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return Double(z >> 11) / Double(1 << 53)
  }

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
      Canvas { ctx, size in
        let time = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
        Self.paint(ctx, size, u: u, time: time)
      }
    }
    .background(Color(red: 0.03, green: 0.05, blue: 0.12))
  }

  /// Draws the young Earth at `u` (1 = oceans, as the globe shows it until the reconstructions begin).
  static func paint(_ ctx: GraphicsContext, _ size: CGSize, u: Double, time: Double, stars: Bool = true) {
    EarthBirthView(u: u).draw(ctx, size, time, stars: stars)
  }

  private func disc(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ shading: GraphicsContext.Shading) {
    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: shading)
  }

  private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ time: Double, stars: Bool) {
    let w = size.width, h = size.height
    for k in 0..<(stars ? 80 : 0) {
      disc(ctx, CGPoint(x: w * Self.noise(k, 1), y: h * Self.noise(k, 2)), 0.6 + CGFloat(Self.noise(k, 3)), .color(.white.opacity(0.25 + 0.5 * Self.noise(k, 4))))
    }
    // Once the window has shrunk into the corner, the planet grows to just the size and place of the
    // globe that takes over in the next chapter, so the hand-off is seamless.
    let shrunk = smooth(u, 0.4, 0.5)
    let c = CGPoint(x: w * 0.5, y: h * 0.5 - 2 * CGFloat(shrunk))
    let R0 = min(w, h) * CGFloat(0.3 + 0.11 * shrunk)
    let grow = smooth(u, 0, 0.18)
    let R = R0 * CGFloat(0.65 + 0.35 * grow)
    let cool = smooth(u, 0.45, 0.75), oceans = smooth(u, 0.78, 0.96)
    let labels = 1 - smooth(u, 0.4, 0.46)

    // Accretion: rocks fall in and flash where they land.
    if u < 0.2 {
      for k in 0..<18 {
        let t0 = Self.noise(k, 5) * 0.16
        let f = smooth(u, t0, t0 + 0.04)
        guard f > 0 && f < 1 else { continue }
        let a = Self.noise(k, 6) * 2 * .pi
        let from = CGPoint(x: c.x + CGFloat(cos(a)) * R0 * 2.4, y: c.y + CGFloat(sin(a)) * R0 * 2.4)
        let to = CGPoint(x: c.x + CGFloat(cos(a)) * R, y: c.y + CGFloat(sin(a)) * R)
        disc(ctx, CGPoint(x: from.x + (to.x - from.x) * CGFloat(f), y: from.y + (to.y - from.y) * CGFloat(f)), R0 * 0.04, .color(Color(white: 0.6)))
      }
    }

    // The Moon, when it's behind the Earth.
    let moonAngle = 2.3 + (u - 0.4) * 9
    let moonDist = R0 * CGFloat(1.75 + 0.6 * smooth(u, 0.45, 1)) * CGFloat(1 - 0.38 * shrunk)
    let orbiting = CGPoint(x: c.x + CGFloat(cos(moonAngle)) * moonDist, y: c.y + CGFloat(sin(moonAngle)) * moonDist * 0.35)
    // Once the oceans come, the Moon settles off to the upper right, clear of the planet (the globe
    // that carries on into the next chapters keeps it there, not across the Earth's face).
    let settle = smooth(u, 0.7, 0.85)
    let parked = CGPoint(x: c.x + R0 * 1.18, y: c.y - R0 * 0.78)
    let moonPos = CGPoint(x: orbiting.x + (parked.x - orbiting.x) * CGFloat(settle), y: orbiting.y + (parked.y - orbiting.y) * CGFloat(settle))
    let moonR = R0 * 0.27 * CGFloat(smooth(u, 0.38, 0.44)) * CGFloat(1 - 0.25 * settle)
    let moonBehind = sin(moonAngle) < 0 && settle < 0.5
    // …and, its job done (the Moon really was drifting away), fades from view, so the young Earth
    // carries on alone into the next chapters.
    let moonFade = 1 - smooth(u, 0.86, 0.97)
    func drawMoon() {
      guard u > 0.38, moonFade > 0 else { return }
      var ctx = ctx
      ctx.opacity = moonFade
      disc(ctx, moonPos, moonR, .radialGradient(Gradient(colors: [Color(white: 0.85), Color(white: 0.45)]), center: CGPoint(x: moonPos.x - moonR * 0.4, y: moonPos.y - moonR * 0.4), startRadius: 0, endRadius: moonR * 1.6))
    }
    if moonBehind { drawMoon() }

    // The Earth: a brown, rocky ball; Theia's impact melts it, it cools back to rock, and then comets
    // and icy bodies bring water, each leaving a spreading sea, until oceans cover most of it.
    let molten = max(0.35 * (1 - smooth(u, 0.12, 0.22)), smooth(u, 0.3, 0.33) * (1 - smooth(u, 0.45, 0.62)))
    disc(ctx, c, R * 1.1, .color(Color.orange.opacity(0.3 * molten)))
    disc(ctx, c, R, .radialGradient(Gradient(colors: [Color(red: 0.62, green: 0.5, blue: 0.38), Color(red: 0.42, green: 0.32, blue: 0.24), Color(red: 0.2, green: 0.15, blue: 0.12)]),
                                    center: CGPoint(x: c.x - R * 0.3, y: c.y - R * 0.3), startRadius: 0, endRadius: R * 1.4))
    var surface = ctx
    surface.clip(to: Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)))
    let spin = time * 0.02
    func onSurface(_ k: Int, _ salt: Int) -> CGPoint {
      let x = (Self.noise(k, salt) * 2.4 + spin).truncatingRemainder(dividingBy: 2.4) - 1.2
      return CGPoint(x: c.x + CGFloat(x) * R, y: c.y + CGFloat(Self.noise(k, salt + 1) * 2 - 1) * R * 0.85)
    }
    for k in 0..<22 { disc(surface, onSurface(k, 7), R * CGFloat(0.1 + 0.16 * Self.noise(k, 9)), .color(Color(red: 0.3, green: 0.22, blue: 0.16).opacity(0.6))) }
    var hot = surface
    hot.opacity = molten
    hot.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)),
             with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.85, blue: 0.4), Color(red: 0.95, green: 0.35, blue: 0.1), Color(red: 0.45, green: 0.08, blue: 0.05)]),
                                   center: CGPoint(x: c.x - R * 0.3, y: c.y - R * 0.3), startRadius: 0, endRadius: R * 1.4))
    // Seas: each comet's landing spot floods and spreads; between them, the oceans fill.
    let comets = 9
    for k in 0..<comets {
      let land = 0.64 + 0.034 * Double(k)
      let sea = smooth(u, land, land + 0.12)
      guard sea > 0 else { continue }
      disc(surface, onSurface(k, 20), R * CGFloat(0.12 + 0.55 * sea), .color(Color(red: 0.15, green: 0.4, blue: 0.8).opacity(0.85)))
    }
    let oceanFill = smooth(u, 0.85, 0.98)
    disc(surface, c, R, .color(Color(red: 0.15, green: 0.4, blue: 0.8).opacity(0.75 * oceanFill)))
    for k in 0..<5 where oceanFill > 0 { disc(surface, onSurface(k, 40), R * CGFloat(0.18 + 0.12 * Self.noise(k, 42)), .color(Color(red: 0.45, green: 0.36, blue: 0.26).opacity(oceanFill))) }
    // Night side and air.
    disc(surface, CGPoint(x: c.x + R * 0.9, y: c.y + R * 0.2), R * 1.4, .color(.black.opacity(0.35)))
    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)), with: .color(Color(red: 0.6, green: 0.8, blue: 1).opacity(0.2 + 0.4 * oceans)), lineWidth: 2)
    // Comets and icy bodies streaking in.
    for k in 0..<comets {
      let land = 0.64 + 0.034 * Double(k)
      let f = smooth(u, land - 0.05, land)
      guard f > 0 && f < 1 else { continue }
      let target = onSurface(k, 20)
      let a = Self.noise(k, 21) * 2 * .pi
      let from = CGPoint(x: target.x + CGFloat(cos(a)) * R0 * 2.5, y: target.y + CGFloat(sin(a)) * R0 * 2.5)
      let pos = CGPoint(x: from.x + (target.x - from.x) * CGFloat(f), y: from.y + (target.y - from.y) * CGFloat(f))
      var tail = Path(); tail.move(to: pos); tail.addLine(to: CGPoint(x: pos.x + CGFloat(cos(a)) * R0 * 0.5, y: pos.y + CGFloat(sin(a)) * R0 * 0.5))
      ctx.stroke(tail, with: .linearGradient(Gradient(colors: [.white.opacity(0.9), .clear]), startPoint: pos, endPoint: CGPoint(x: pos.x + CGFloat(cos(a)) * R0 * 0.5, y: pos.y + CGFloat(sin(a)) * R0 * 0.5)), lineWidth: max(2, R0 * 0.04))
      disc(ctx, pos, max(2, R0 * 0.03), .color(Color(red: 0.85, green: 0.95, blue: 1)))
    }
    if u > 0.6 && u < 0.8 {
      ctx.draw(Text("comets and icy bodies bring water").font(.system(size: 11, weight: .medium)).foregroundColor(.white.opacity(0.8 * smooth(u, 0.62, 0.66))), at: CGPoint(x: c.x, y: h - 12))
    }

    // Theia comes in from the upper left and strikes a glancing blow.
    let contact = CGPoint(x: c.x - R * 0.75, y: c.y - R * 0.6)
    if u > 0.16 && u < 0.31 {
      let f = smooth(u, 0.16, 0.3)
      let from = CGPoint(x: c.x - R0 * 2.6, y: c.y - R0 * 1.9)
      let pos = CGPoint(x: from.x + (contact.x - from.x) * CGFloat(f), y: from.y + (contact.y - from.y) * CGFloat(f))
      let tr = R0 * 0.5
      var trail = Path(); trail.move(to: from); trail.addLine(to: pos)
      ctx.stroke(trail, with: .color(.orange.opacity(0.25)), lineWidth: tr * 0.6)
      disc(ctx, pos, tr, .radialGradient(Gradient(colors: [Color(red: 0.75, green: 0.65, blue: 0.55), Color(red: 0.35, green: 0.28, blue: 0.24)]), center: CGPoint(x: pos.x - tr * 0.3, y: pos.y - tr * 0.3), startRadius: 0, endRadius: tr * 1.5))
      ctx.draw(Text("Theia").font(.system(size: 13, weight: .semibold)).foregroundColor(.white.opacity(labels)), at: CGPoint(x: pos.x, y: pos.y - tr - 12))
    }
    // The impact: a flash, then debris spraying out, flattening into a ring, then gathering into the Moon.
    let flash = smooth(u, 0.29, 0.31) * (1 - smooth(u, 0.31, 0.37))
    if flash > 0 { disc(ctx, contact, R0 * CGFloat(0.4 + 1.6 * smooth(u, 0.29, 0.36)), .radialGradient(Gradient(colors: [.white.opacity(flash), .orange.opacity(0.6 * flash), .clear]), center: contact, startRadius: 0, endRadius: R0 * 2)) }
    if u > 0.3 && u < 0.45 {
      let spray = smooth(u, 0.3, 0.35), ring = smooth(u, 0.34, 0.39), gather = smooth(u, 0.39, 0.44)
      for k in 0..<90 {
        let a = Self.noise(k, 10) * 2 * .pi
        let out = CGPoint(x: contact.x + CGFloat(cos(a)) * R0 * CGFloat(0.3 + 1.2 * Self.noise(k, 11)) * CGFloat(spray), y: contact.y + CGFloat(sin(a)) * R0 * CGFloat(0.3 + 1.0 * Self.noise(k, 11)) * CGFloat(spray))
        let ra = Double(k) / 90 * 2 * .pi
        let onRing = CGPoint(x: c.x + CGFloat(cos(ra)) * moonDist * CGFloat(0.9 + 0.2 * Self.noise(k, 12)), y: c.y + CGFloat(sin(ra)) * moonDist * 0.35)
        var pos = CGPoint(x: out.x + (onRing.x - out.x) * CGFloat(ring), y: out.y + (onRing.y - out.y) * CGFloat(ring))
        pos = CGPoint(x: pos.x + (moonPos.x - pos.x) * CGFloat(gather), y: pos.y + (moonPos.y - pos.y) * CGFloat(gather))
        disc(ctx, pos, 1.6 + 1.6 * CGFloat(Self.noise(k, 13)), .color(Color(red: 1, green: 0.7 + 0.3 * Self.noise(k, 14), blue: 0.4).opacity(1 - 0.5 * gather)))
      }
    }
    if !moonBehind { drawMoon() }
    if u > 0.4 {
      ctx.draw(Text("Moon").font(.system(size: 13, weight: .semibold)).foregroundColor(.white.opacity(labels * moonFade)), at: CGPoint(x: moonPos.x, y: moonPos.y - moonR - 12))
    }
  }
}
