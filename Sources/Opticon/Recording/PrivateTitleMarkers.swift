import AppKit

/// What a browser puts in a private window's title, in every language it has, read from the browser's own
/// localized strings (so a French Chrome's "Page - Google Chrome (Navigation privée)" is found as well as
/// the English "(Incognito)"). The English markers in `PrivateWindowDetector.isPrivateTitle` stay as well,
/// for a browser whose strings can't be read.
enum PrivateTitleMarkers {
  /// A title with these around a page title (`before` + page + `after`), or exactly `before` when `exact`.
  struct Marker: Hashable, Sendable {
    let before: String
    let after: String
    var exact = false

    func matches(_ title: String) -> Bool {
      if exact { return title == before }
      guard !(before.isEmpty && after.isEmpty), title.count > before.count + after.count else { return false }
      return title.hasPrefix(before) && title.hasSuffix(after)
    }

    /// From a format with one placeholder ("%@, Private Browsing", "$1 (Incognito)").
    static func format(_ s: String, placeholder: String) -> Marker? {
      guard let r = s.range(of: placeholder) else { return nil }
      let m = Marker(before: String(s[..<r.lowerBound]), after: String(s[r.upperBound...]))
      return m.before.isEmpty && m.after.isEmpty ? nil : m
    }
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var cache: [String: [Marker]] = [:]

  /// The markers of the browser running as `pid` (kept per app and version).
  static func markers(pid: pid_t, bundleID: String, engine: Browsers.Engine) -> [Marker] {
    let url = NSRunningApplication(processIdentifier: pid)?.bundleURL
      ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    let version = url.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "CFBundleVersion") as? String } ?? ""
    let key = engine == .safari ? "safari" : (url?.path ?? bundleID) + "@" + version
    if let kept = lock.withLock({ cache[key] }) { return kept }
    let found: [Marker]
    switch engine {
    case .safari: found = safari()
    case .chromium: found = url.map(chromium) ?? []
    case .firefox: found = url.map(firefox) ?? []
    }
    lock.withLock { cache[key] = found }
    return found
  }

  // MARK: Safari: Safari.framework's Localizable.strings

  static func safari() -> [Marker] {
    let resources = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/Safari.framework/Resources")
    var out = Set<Marker>()
    for strings in localizedFiles(in: resources, named: "Localizable.strings") {
      guard let table = NSDictionary(contentsOf: strings) as? [String: String] else { continue }
      if let f = table["%@, Private Browsing"], let m = Marker.format(f, placeholder: "%@") { out.insert(m) }
      if let t = table["Private Browsing (window title)"], !t.isEmpty { out.insert(Marker(before: t, after: "", exact: true)) }
    }
    return Array(out)
  }

  // MARK: Chromium: each language's locale.pak in the app's framework

  /// The English title formats of private windows, whose resource IDs are looked up in each language.
  static let chromiumFormats: Set<String> = ["$1 (Incognito)", "$1 (Private)"]

  static func chromium(_ app: URL) -> [Marker] {
    let frameworks = app.appendingPathComponent("Contents/Frameworks")
    let fm = FileManager.default
    for framework in (try? fm.contentsOfDirectory(at: frameworks, includingPropertiesForKeys: nil)) ?? []
    where framework.pathExtension == "framework" {
      let resources = framework.appendingPathComponent("Resources")
      let english = resources.appendingPathComponent("en.lproj/locale.pak")
      guard let en = Pak(english) else { continue }
      let ids = en.ids(where: { chromiumFormats.contains($0) })
      guard !ids.isEmpty else { continue }
      var out = Set<Marker>()
      for file in localizedFiles(in: resources, named: "locale.pak") {
        guard let pak = Pak(file) else { continue }
        for id in ids { if let s = pak.string(id), let m = Marker.format(s, placeholder: "$1") { out.insert(m) } }
      }
      return Array(out)
    }
    return []
  }

  /// A Chromium resource pack (version 4 or 5): resource ID → bytes. Memory-mapped; only what's asked for is read.
  struct Pak {
    private let data: Data
    private var entries: [(id: UInt16, offset: Int)] = []
    private var aliases: [UInt16: Int] = [:]   // resource ID → index into entries

    init?(_ url: URL) {
      guard let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count >= 12 else { return nil }
      data = d
      func u16(_ at: Int) -> UInt16 { UInt16(d[d.startIndex + at]) | UInt16(d[d.startIndex + at + 1]) << 8 }
      func u32(_ at: Int) -> UInt32 { UInt32(u16(at)) | UInt32(u16(at + 2)) << 16 }
      let version = u32(0)
      let count: Int, aliasCount: Int, start: Int
      switch version {
      case 4: count = Int(u32(4)); aliasCount = 0; start = 9
      case 5: count = Int(u16(8)); aliasCount = Int(u16(10)); start = 12
      default: return nil
      }
      let end = start + (count + 1) * 6 + aliasCount * 4
      guard end <= d.count else { return nil }
      entries = (0...count).map { i in (u16(start + i * 6), Int(u32(start + i * 6 + 2))) }
      let aliasStart = start + (count + 1) * 6
      for i in 0..<aliasCount { aliases[u16(aliasStart + i * 4)] = Int(u16(aliasStart + i * 4 + 2)) }
    }

    private func bytes(at index: Int) -> Data? {
      guard index + 1 < entries.count else { return nil }
      let a = entries[index].offset, b = entries[index + 1].offset
      guard a <= b, b <= data.count else { return nil }
      return data.subdata(in: data.startIndex + a..<data.startIndex + b)
    }

    func string(_ id: UInt16) -> String? {
      let index = entries.indices.dropLast().first { entries[$0].id == id } ?? aliases[id]
      return index.flatMap(bytes(at:)).flatMap { String(data: $0, encoding: .utf8) }
    }

    func ids(where test: (String) -> Bool) -> [UInt16] {
      entries.indices.dropLast().compactMap { i in
        guard let b = bytes(at: i), b.count < 200, let s = String(data: b, encoding: .utf8), test(s) else { return nil }
        return entries[i].id
      }
    }
  }

  // MARK: Firefox: browser.ftl in each language its omni.ja has

  static func firefox(_ app: URL) -> [Marker] {
    let omni = app.appendingPathComponent("Contents/Resources/browser/omni.ja")
    guard FileManager.default.fileExists(atPath: omni.path),
      let text = run("/usr/bin/unzip", ["-p", omni.path, "localization/*/browser/browser.ftl"])
    else { return [] }
    return firefoxMarkers(ftl: text)
  }

  /// From the text of one or more browser.ftl files: the private-window suffix, and the title of a private
  /// window with no page (its macOS variant).
  static func firefoxMarkers(ftl: String) -> [Marker] {
    var out = Set<Marker>()
    let lines = ftl.components(separatedBy: "\n")
    func value(_ line: String) -> String? {
      guard let eq = line.firstIndex(of: "=") else { return nil }
      return line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
    }
    var macWindowTitles = false
    for (n, line) in lines.enumerated() {
      if !line.hasPrefix(" "), line.contains("=") {
        macWindowTitles = line.hasPrefix("browser-main-window-titles-mac ")
      }
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if macWindowTitles, trimmed.hasPrefix(".data-content-title-private ="), let template = value(trimmed),
        let marker = Marker.format(template, placeholder: "{ $content-title }"), !marker.after.contains("{") {
        out.insert(marker)
      }
      if trimmed.hasPrefix("browser-main-private-suffix-for-content "), let v = value(trimmed), !v.isEmpty, !v.contains("{") {
        out.insert(Marker(before: "", after: v))
      } else if trimmed.hasPrefix("browser-main-private-window-title ") {
        // Either a plain value, or a PLATFORM() select whose [macos] (else default) variant is taken.
        var template = value(trimmed) ?? ""
        if template.hasPrefix("{") && template.contains("PLATFORM()") {
          let variants = lines[(n + 1)...].prefix(6).map { $0.trimmingCharacters(in: .whitespaces) }
          let mac = variants.first { $0.hasPrefix("[macos]") } ?? variants.first { $0.hasPrefix("*[other]") }
          template = mac.map { String($0[$0.index(after: $0.firstIndex(of: "]")!)...]).trimmingCharacters(in: .whitespaces) } ?? ""
        }
        if let m = Marker.format(template, placeholder: "{ -brand-full-name }") { out.insert(m) }
      }
    }
    return Array(out)
  }

  // MARK: Helpers

  /// Every `<lang>.lproj/<name>` in a Resources folder.
  static func localizedFiles(in resources: URL, named name: String) -> [URL] {
    // (A framework's Resources is a symlink, which isn't listed through.)
    ((try? FileManager.default.contentsOfDirectory(at: resources.resolvingSymlinksInPath(), includingPropertiesForKeys: nil)) ?? [])
      .filter { $0.pathExtension == "lproj" }
      .map { $0.appendingPathComponent(name) }
      .filter { FileManager.default.fileExists(atPath: $0.path) }
  }

  private static func run(_ tool: String, _ args: [String]) -> String? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return data.isEmpty ? nil : String(decoding: data, as: UTF8.self)
  }
}
