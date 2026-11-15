import Foundation

/// The web browsers Opticon knows, by bundle ID, and what each is built on. The one list: reading a page's
/// URL (excluded sites), finding private windows, and asking Chrome over Apple Events all start from it.
enum Browsers {
  enum Engine: Sendable { case chromium, safari, firefox }

  static let chrome: [String] = [
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
  ]

  static let engines: [String: Engine] = {
    var out: [String: Engine] = [
      "com.apple.Safari": .safari, "com.apple.SafariTechnologyPreview": .safari,
      "org.mozilla.firefox": .firefox, "org.mozilla.firefoxdeveloperedition": .firefox, "org.mozilla.nightly": .firefox,
      "app.zen-browser.zen": .firefox, "io.gitlab.librewolf-community": .firefox, "net.waterfox.waterfox": .firefox,
      "company.thebrowser.Browser": .chromium,  // Arc
      "com.brave.Browser": .chromium, "com.microsoft.edgemac": .chromium, "com.vivaldi.Vivaldi": .chromium,
      "com.operasoftware.Opera": .chromium, "org.chromium.Chromium": .chromium,
      "com.openai.atlas": .chromium, "ai.perplexity.comet": .chromium,
    ]
    for id in chrome { out[id] = .chromium }
    return out
  }()

  static let all: Set<String> = Set(engines.keys)
  static let chromium: Set<String> = Set(engines.filter { $0.value == .chromium }.keys)

  static func engine(of bundleID: String) -> Engine? { engines[bundleID] }
}
