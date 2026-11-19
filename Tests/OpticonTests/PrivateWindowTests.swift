import XCTest
@testable import Opticon

final class PrivateWindowTests: XCTestCase {
  typealias D = PrivateWindowDetector

  func testRealTitlesFromEachBrowser() {
    // Captured from Safari 26.5, Firefox 157 and Chrome on this Mac.
    XCTAssertTrue(D.isPrivateTitle("Example Domain, Private Browsing", kind: .safari))
    XCTAssertTrue(D.isPrivateTitle("Start Page, Private Browsing", kind: .safari))
    XCTAssertFalse(D.isPrivateTitle("Start Page", kind: .safari))
    XCTAssertTrue(D.isPrivateTitle("Example Domain — Private Browsing", kind: .firefox))
    XCTAssertFalse(D.isPrivateTitle("Mozilla Firefox", kind: .firefox))
    XCTAssertTrue(D.isPrivateTitle("Example Domain - Google Chrome (Incognito)", kind: .chromium))
    XCTAssertFalse(D.isPrivateTitle("(31) Sessions · turns.dev - Google Chrome - Alex", kind: .chromium))
  }

  func testPagesThatMerelyMentionPrivateBrowsingDontCount() {
    XCTAssertFalse(D.isPrivateTitle("How Private Browsing works - Wikipedia - Google Chrome - Alex", kind: .chromium))
    XCTAssertFalse(D.isPrivateTitle("Private Browsing in Safari - Apple Support", kind: .safari))
    XCTAssertFalse(D.isPrivateTitle("Incognito mode (Incognito) explained — Mozilla Firefox", kind: .firefox))
  }

  func testFastWindowIDListMatchesTheFullList() throws {
    let fast = Set(try XCTUnwrap(WindowIDs.all()))
    let full = Set((CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? [])
      .compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
    XCTAssertFalse(fast.isEmpty)
    // Windows come and go between the two calls; they should be nearly identical.
    XCTAssertGreaterThan(Double(fast.intersection(full).count) / Double(max(fast.count, full.count)), 0.95)
  }

  func testBrowserKinds() {
    XCTAssertEqual(D.kind(of: "com.apple.Safari"), .safari)
    XCTAssertEqual(D.kind(of: "org.mozilla.firefox"), .firefox)
    XCTAssertEqual(D.kind(of: "com.google.Chrome"), .chromium)
    XCTAssertEqual(D.kind(of: "com.brave.Browser"), .chromium)
    XCTAssertNil(D.kind(of: "com.apple.finder"))
    XCTAssertTrue(D.isPrivateTitle("Example - Brave (Private)", kind: .chromium))
    XCTAssertTrue(D.isPrivateTitle("Example - [InPrivate] - Microsoft Edge", kind: .chromium))
  }
}

final class LocalizedPrivateWindowTests: XCTestCase {
  typealias D = PrivateWindowDetector
  typealias M = PrivateTitleMarkers

  func testSafariMarkersInEveryLanguage() throws {
    let markers = M.safari()
    try XCTSkipIf(markers.isEmpty, "Safari.framework's strings aren't here")
    XCTAssertTrue(D.isPrivateTitle("Example Domain, navigation privée", kind: .safari, markers: markers))
    XCTAssertTrue(D.isPrivateTitle("Navigation privée", kind: .safari, markers: markers))
    XCTAssertTrue(D.isPrivateTitle("Example Domain, „Privates Surfen“", kind: .safari, markers: markers))
    XCTAssertFalse(D.isPrivateTitle("La navigation privée expliquée", kind: .safari, markers: markers))
  }

  func testChromeMarkersFromItsResourcePacks() throws {
    let app = URL(fileURLWithPath: "/Applications/Google Chrome.app")
    try XCTSkipUnless(FileManager.default.fileExists(atPath: app.path), "Chrome isn't installed")
    let markers = M.chromium(app)
    XCTAssertTrue(D.isPrivateTitle("Example Domain - Google Chrome (Navigation privée)", kind: .chromium, markers: markers))
    XCTAssertTrue(D.isPrivateTitle("Example Domain - Google Chrome (anonym)", kind: .chromium, markers: markers))
    XCTAssertFalse(D.isPrivateTitle("Example Domain - Google Chrome - Alex", kind: .chromium, markers: markers))
    XCTAssertFalse(D.isPrivateTitle("Navigation privée — guide (Wikipédia)", kind: .chromium, markers: markers))
  }

  func testFirefoxMarkersFromFluent() {
    let fr = """
      browser-main-private-window-title = { PLATFORM() ->
          [macos] Navigation privée de { -brand-full-name }
         *[other] Navigation privée de { -brand-full-name }
      }
      browser-main-private-suffix-for-content = Navigation privée
      """
    let markers = M.firefoxMarkers(ftl: fr)
    XCTAssertTrue(D.isPrivateTitle("Example Domain — Navigation privée", kind: .firefox, markers: markers))
    XCTAssertTrue(D.isPrivateTitle("Navigation privée de Mozilla Firefox", kind: .firefox, markers: markers))
    XCTAssertFalse(D.isPrivateTitle("Mozilla Firefox", kind: .firefox, markers: markers))
  }

  func testFirefoxMarkersFromTheInstalledApp() throws {
    let app = URL(fileURLWithPath: "/Applications/Firefox.app")
    try XCTSkipUnless(FileManager.default.fileExists(atPath: app.path), "Firefox isn't installed")
    let markers = M.firefox(app)
    XCTAssertFalse(markers.isEmpty)
    XCTAssertTrue(D.isPrivateTitle("Example Domain — Private Browsing", kind: .firefox, markers: markers))
  }

  func testPhotosAlbumsInEveryLanguage() {
    let items = PhotosSensitiveDetector.sensitiveItems
    XCTAssertTrue(items.isSuperset(of: ["Hidden", "Recently Deleted"]))
    XCTAssertTrue(items.contains("Masquées"), "French Hidden")
    XCTAssertTrue(items.contains("Zuletzt gelöscht"), "German Recently Deleted")
    XCTAssertFalse(items.contains("Library"))
  }

  func testOneBrowserList() {
    for id in ["org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "io.gitlab.librewolf-community",
               "net.waterfox.waterfox", "org.chromium.Chromium", "com.openai.atlas", "ai.perplexity.comet"] {
      XCTAssertTrue(ContextReader.browsers.contains(id), id)
      XCTAssertNotNil(D.kind(of: id), id)
    }
    XCTAssertEqual(ContextReader.chromiumBundleIDs, Set(ContextReader.browsers.filter { D.kind(of: $0) == .chromium }))
  }
}

final class ExcludedAppsTests: XCTestCase {
  func testUserListMatchesAppAndItsHelpersOnly() {
    let list = ["com.1password.1password"]
    XCTAssertTrue(Settings.isExcluded("com.1password.1password", in: list))
    XCTAssertTrue(Settings.isExcluded("com.1password.1password.helper", in: list))
    XCTAssertFalse(Settings.isExcluded("com.1password.1passwordx", in: list))   // look-alike, not a helper
    XCTAssertFalse(Settings.isExcluded(nil, in: list))
  }

  func testPasswordManagersByIDAndName() {
    func pm(_ id: String?, _ name: String?) -> Bool { Settings.isExcluded(id, name: name, in: [], passwordManagers: true) }
    XCTAssertTrue(pm("com.1password.1password", "1Password"))
    XCTAssertTrue(pm("com.apple.Passwords", "Passwords"))
    XCTAssertTrue(pm("com.apple.keychainaccess", "Keychain Access"))
    XCTAssertTrue(pm("com.bitwarden.desktop", "Bitwarden"))
    XCTAssertTrue(pm("org.keepassxc.keepassxc", "KeePassXC"))
    XCTAssertTrue(pm("com.example.unknown-build", "Bitwarden Beta"))   // caught by name
    XCTAssertFalse(pm("com.example.smith", "Passwordsmith"))           // not a prefix match on words
    XCTAssertFalse(pm("com.example.keeperton", "Keeperton"))
    XCTAssertFalse(pm("com.google.Chrome", "Google Chrome"))
    // Toggle off: only the user's own list applies.
    XCTAssertFalse(Settings.isExcluded("com.bitwarden.desktop", name: "Bitwarden", in: [], passwordManagers: false))
  }
}

final class ExcludedSitesTests: XCTestCase {
  func testNormalizesWhatPeopleType() {
    XCTAssertEqual(ExcludedSites.normalize("chase.com"), "chase.com")
    XCTAssertEqual(ExcludedSites.normalize("  https://www.Chase.com/login?x=1 "), "chase.com")
    XCTAssertEqual(ExcludedSites.normalize("secure.bank.co.uk"), "secure.bank.co.uk")
    XCTAssertNil(ExcludedSites.normalize("not a site"))
    XCTAssertNil(ExcludedSites.normalize("localhost"))
  }

  func testMatchesDomainAndSubdomainsOnly() {
    let sites = ["chase.com"]
    XCTAssertTrue(ExcludedSites.matches("https://chase.com/", sites: sites))
    XCTAssertTrue(ExcludedSites.matches("https://secure.chase.com/accounts", sites: sites))
    XCTAssertTrue(ExcludedSites.matches("www.chase.com", sites: sites))
    XCTAssertFalse(ExcludedSites.matches("https://notchase.com", sites: sites))
    XCTAssertFalse(ExcludedSites.matches("https://chase.com.evil.example", sites: sites))
    XCTAssertFalse(ExcludedSites.matches(nil, sites: sites))
    XCTAssertFalse(ExcludedSites.matches("https://chase.com", sites: []))
  }

  /// Windows checked before are answered for without asking the browser; any new one isn't.
  func testWindowsAlreadyCheckedNeedNoAsking() {
    var known = CheckedWindows()
    XCTAssertNil(known.answer(for: [1]), "nothing checked yet")
    XCTAssertEqual(known.answer(for: []), CheckedWindows.Answer(privateOnes: []), "no windows: nothing private")
    known.learn([1, 2, 3], privateOnes: [], browser: nil)
    XCTAssertEqual(known.answer(for: [1, 3]), CheckedWindows.Answer(privateOnes: []), "one closed")
    XCTAssertNil(known.answer(for: [1, 2, 3, 4]), "a new window could be a private one")
    known.learn([1, 2, 3, 4], privateOnes: [4], browser: "Google Chrome")
    XCTAssertEqual(known.answer(for: [1, 4]), CheckedWindows.Answer(privateOnes: [4], browser: "Google Chrome"))
    XCTAssertEqual(known.answer(for: [2]), CheckedWindows.Answer(privateOnes: []), "the private one closed")
    // Gone windows are forgotten: one with the same ID later is new.
    known.keep(only: [1])
    XCTAssertEqual(known.clear, [1])
    XCTAssertTrue(known.privateOnes.isEmpty)
    XCTAssertNil(known.answer(for: [1, 4]))
  }
}
