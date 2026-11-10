import Speech
import SwiftUI

/// Settings › Speech recognition: the language, the engines on this Mac and which one captions use.
/// The newer engine's model downloads by itself (when captions first need it, or a language is
/// picked here); its progress shows here, with a button to try again if it failed.
@MainActor
final class CaptionEngines: ObservableObject {
  enum Newer: Equatable {
    case needsNewerMacOS
    case checking
    case unsupported
    case notDownloaded
    /// Progress 0…1, or nil when it isn't known (another app is downloading it).
    case downloading(Double?)
    case installed
    case failed(String)
  }

  @Published private(set) var newer: Newer = .checking
  /// The older recognizer can transcribe this language on this Mac.
  @Published private(set) var olderAvailable: Bool
  @Published private(set) var locale: Locale
  /// Languages either engine can transcribe on this Mac (identifier, name), by name.
  @Published private(set) var languages: [(id: String, name: String)] = []
  private var poll: Task<Void, Never>?
  /// Shown as is, never looked up (for rendering each state).
  private let fixed: Bool

  init(locale: Locale = CaptionLanguage.locale) {
    self.locale = locale
    olderAvailable = Self.olderSupports(locale)
    fixed = false
  }

  private static func olderSupports(_ locale: Locale) -> Bool {
    SFSpeechRecognizer(locale: locale)?.supportsOnDeviceRecognition == true
  }

  /// Switches to another language (Settings' picker) and looks up the engines for it.
  func use(_ locale: Locale) {
    guard locale.identifier != self.locale.identifier else { return }
    poll?.cancel()
    self.locale = locale
    olderAvailable = Self.olderSupports(locale)
    newer = .checking
    refresh()
    // Get the newer model for it now, so captions in this language use it from the start.
    Task {
      if #available(macOS 26, *), case .notDownloaded = await ModernSpeech.shared.availability(for: locale),
        locale.identifier == self.locale.identifier
      {
        download()
      }
    }
  }

  /// Finds the languages either engine can do on this Mac (once).
  func loadLanguages() {
    guard languages.isEmpty, !fixed else { return }
    Task {
      var ids = Set<String>()
      let older = SFSpeechRecognizer.supportedLocales()
      let onDevice = await Task.detached(priority: .utility) {
        older.filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }.map(\.identifier)
      }.value
      ids.formUnion(onDevice)
      if #available(macOS 26, *), SpeechTranscriber.isAvailable {
        ids.formUnion(await SpeechTranscriber.supportedLocales.map(\.identifier))
      }
      let display = Locale.current
      // One entry per language (en-US and en_US are the same).
      var seen = Set<String>()
      languages = ids.map { $0.replacingOccurrences(of: "-", with: "_") }
        .filter { seen.insert($0).inserted }
        .map { (id: $0, name: display.localizedString(forIdentifier: $0) ?? $0) }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
  }

  init(showing newer: Newer, olderAvailable: Bool = true, locale: Locale = .current) {
    self.locale = locale
    self.newer = newer
    self.olderAvailable = olderAvailable
    fixed = true
  }

  var language: String { locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier }

  func refresh() {
    guard !fixed else { return }
    guard #available(macOS 26, *) else {
      newer = .needsNewerMacOS
      return
    }
    let locale = locale
    Task {
      let a = await ModernSpeech.shared.availability(for: locale)
      guard locale.identifier == self.locale.identifier else { return }
      let ours = ModernSpeech.shared.downloadProgress(for: locale)
      switch a {
      case .unsupported: newer = .unsupported
      case .installed: newer = .installed
      case .notDownloaded where ours == nil:
        if case .failed = newer { return }  // keep showing why, with Try Again
        newer = .notDownloaded
      case .notDownloaded, .downloading:
        newer = .downloading(ours)
      }
      // Watch it while it isn't settled (downloading, here or elsewhere, or about to start).
      if newer != .installed, newer != .unsupported {
        poll?.cancel()
        poll = Task {
          try? await Task.sleep(for: .milliseconds(300))
          if !Task.isCancelled { refresh() }
        }
      }
    }
  }

  func download() {
    guard #available(macOS 26, *), !fixed else { return }
    newer = .downloading(0)
    let locale = locale
    Task {
      do {
        try await ModernSpeech.shared.download(for: locale)
      } catch {
        if locale.identifier == self.locale.identifier { newer = .failed(error.localizedDescription) }
        return
      }
      refresh()
    }
    refresh()
  }

  func stop() { poll?.cancel() }
}

struct CaptionEnginesView: View {
  @StateObject private var engines: CaptionEngines
  @ObservedObject private var settings = Settings.shared

  init() { _engines = StateObject(wrappedValue: CaptionEngines()) }

  init(engines: CaptionEngines) { _engines = StateObject(wrappedValue: engines) }

  /// Separate rows (language, then each engine), for a Form section of their own.
  var body: some View {
    Group {
      Picker(selection: Binding(get: { settings.captionLanguage }, set: { id in
        settings.captionLanguage = id
        engines.use(CaptionLanguage.locale)
      })) {
        Text("System (\(Locale.current.localizedString(forIdentifier: Locale.current.identifier) ?? Locale.current.identifier))").tag("")
        if !engines.languages.isEmpty { Divider() }
        ForEach(engines.languages, id: \.id) { Text($0.name).tag($0.id) }
        // The saved choice, even before the list has loaded (or if this Mac no longer has it).
        if !settings.captionLanguage.isEmpty, !engines.languages.contains(where: { $0.id == settings.captionLanguage }) {
          Text(Locale.current.localizedString(forIdentifier: settings.captionLanguage) ?? settings.captionLanguage)
            .tag(settings.captionLanguage)
        }
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text("Language")
          Text("The language speech is transcribed in. Speech in other languages won't come out right.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      // Once for the section (on the Group it would run for each row).
      .onAppear {
        engines.refresh()
        engines.loadLanguages()
      }
      .onDisappear { engines.stop() }
      row("SpeechAnalyzer", "Apple's newer on-device model (macOS 26 and later). Much better with conversations, meetings and videos.") {
        newerStatus
      }
      row("SFSpeechRecognizer", "Apple's older on-device dictation model. Used when the newer one isn't available.") {
        olderStatus
      }
      Toggle(isOn: $settings.speakerChanges) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Detect speaker changes")
          Text("Tells voices apart moment to moment and starts a new line when someone else speaks, so quick back-and-forth isn't merged into one speaker. Off: one voice per line.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  private func row<S: View>(_ name: String, _ detail: String, @ViewBuilder status: () -> S) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.callout)
        Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 8)
      status()
    }
  }

  @ViewBuilder private var newerStatus: some View {
    switch engines.newer {
    case .needsNewerMacOS:
      Text("Needs macOS 26").font(.caption).foregroundStyle(.secondary)
    case .checking:
      ProgressView().controlSize(.small)
    case .unsupported:
      Text("Not available for \(engines.language)").font(.caption).foregroundStyle(.secondary)
    case .notDownloaded:
      Button("Download") { engines.download() }
    case .downloading(let p):
      HStack(spacing: 6) {
        if let p {
          ProgressView(value: p).frame(width: 90)
          Text("\(Int((p * 100).rounded()))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        } else {
          ProgressView().controlSize(.small)
          Text("Downloading…").font(.caption).foregroundStyle(.secondary)
        }
      }
    case .installed:
      inUse
    case .failed(let message):
      VStack(alignment: .trailing, spacing: 4) {
        Button("Try Again") { engines.download() }
        Text(message).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.trailing)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  @ViewBuilder private var olderStatus: some View {
    if !engines.olderAvailable {
      Text("Not available for \(engines.language)").font(.caption).foregroundStyle(.secondary)
    } else if engines.newer == .installed {
      Text("Fallback").font(.caption).foregroundStyle(.secondary)
    } else {
      inUse
    }
  }

  private var inUse: some View {
    Label("In use", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
  }
}
