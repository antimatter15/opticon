import AppKit
import Foundation

/// Recordings other apps have left on this Mac, and bringing them into Opticon (Settings ›
/// Storage › Import): Rewind's, Coast's, Dayflow's and Screenpipe's (`ImportApp`), each found in
/// its own folder and imported into the index the app has open, while recording goes on.
@MainActor
final class ImportCenter: ObservableObject {
  /// An app whose recordings are here.
  struct Source: Identifiable, Equatable {
    let id: String
    var app: ImportApp
    var name: String
    /// The app itself, for its icon if it's still installed.
    var bundleID: String
    var videos: Int
    /// What its videos take on disk.
    var bytes: Int64
    var oldest: Date?
    var newest: Date?
    /// A guess, from when its videos' files were made, at how many are from times Opticon has no
    /// recordings of, and their size; nil: not known until it's imported.
    var newVideos: Int?
    var newBytes: Int64?
    /// Whether its videos can share their space on disk with Opticon's copies (the same APFS
    /// volume), rather than being copied.
    var sharesDisk = true
  }

  enum Activity: Equatable {
    case idle
    /// Reading the other app's database (how far: 0…1), before anything is brought in.
    case reading(Double)
    /// `day`: the day being imported ("2024-03-05").
    case importing(videos: Int, total: Int, day: String, frames: Int)
    case stopping
    /// Done: what came of it, in words.
    case finished(String)
    case failed(String)

    var isBusy: Bool {
      switch self {
      case .reading, .importing, .stopping: return true
      default: return false
      }
    }
  }

  @Published var sources: [Source] = []
  /// Looking for other apps' recordings (a moment: their folders are listed).
  @Published var looking = false
  @Published var activity: Activity = .idle
  /// The source `activity` is about (one is imported at a time).
  @Published var current: String?

  private let database: () -> TextDatabase?
  private let storage: () -> URL
  private var folders: [ImportApp: URL]
  private var stopping: StopFlag?

  /// `database`: the index the app has open, as it is when asked. `storage`: its storage folder.
  /// `folders`: where to look for each app's library.
  init(database: @escaping () -> TextDatabase?, storage: @escaping () -> URL, folders: [ImportApp: URL] = ImportApp.defaultFolders) {
    self.database = database
    self.storage = storage
    self.folders = folders
  }

  /// Looking for Rewind's library alone, there.
  convenience init(database: @escaping () -> TextDatabase?, storage: @escaping () -> URL, rewind: URL) {
    self.init(database: database, storage: storage, folders: [.rewind: rewind])
  }

  /// What's happening with a source: the import, if it's that one's.
  func activity(of source: Source) -> Activity {
    current == source.id ? activity : .idle
  }

  /// Looks for other apps' recordings (again): what's there, and a guess at how much of it
  /// Opticon has nothing of.
  func look() {
    guard !looking else { return }
    looking = true
    let folders = folders, db = database(), folder = storage(), busy = activity.isBusy
    DispatchQueue.global(qos: .utility).async {
      // (What an import that was cut short left behind: gigabytes, and nobody's to use.)
      if !busy { RewindImporter.removeLeftovers(in: folder) }
      var found: [Source] = []
      let recorded = db.map { LibraryImport.Stretches($0.recordedStretches(joining: LibraryImport.joining)) }
      // (Another Opticon library isn't looked for: it's imported from the folder chosen, `importOpticon(from:)`.)
      for app in ImportApp.allCases where app != .opticon {
        guard let place = folders[app], let library = app.find(in: place) else { continue }
        var source = Source(id: app.rawValue, app: app, name: app.name, bundleID: app.bundleID, videos: library.videos,
                            bytes: library.bytes, oldest: library.oldest, newest: library.newest)
        if let recorded, let guess = library.notRecorded(recorded) {
          source.newVideos = guess.videos
          source.newBytes = guess.bytes
        }
        // (Screenpipe's videos are put in plain files of their own: copied, whatever the volume.)
        source.sharesDisk = app != .screenpipe && Self.sameVolume(library.folder, folder)
        found.append(source)
      }
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self.sources = found
          self.looking = false
        }
      }
    }
  }

  /// The id of an import of another Opticon library (`current` while one is under way).
  static let opticonID = "opticon"

  /// Imports another Opticon library, from the folder chosen (it isn't listed with the apps' libraries).
  func importOpticon(from folder: URL) {
    guard !activity.isBusy else { return }
    folders[.opticon] = folder
    start(Source(id: Self.opticonID, app: .opticon, name: ImportApp.opticon.name, bundleID: ImportApp.opticon.bundleID,
                 videos: 0, bytes: 0))
  }

  /// Whether two folders are on one volume (a copy between them can share the original's space).
  nonisolated private static func sameVolume(_ a: URL, _ b: URL) -> Bool {
    guard let one = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier,
      let other = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier else { return true }
    return one.isEqual(other)
  }

  /// Brings in a source's recordings: those from times Opticon has none of its own.
  func start(_ source: Source) {
    guard !activity.isBusy else { return }
    current = source.id
    guard let db = database() else {
      activity = .failed("Opticon's index isn't open, so nothing can be imported right now.")
      return
    }
    guard let folder = folders[source.app] else { return }
    let flag = StopFlag()
    stopping = flag
    activity = .reading(0)
    let app = source.app, storage = storage()
    // (A thread of its own: it runs for minutes, mostly waiting on the disk.)
    let thread = Thread {
      let outcome: Activity
      do {
        var last = Date.distantPast
        let summary = try app.run(from: folder, storage: storage, database: db, progress: { p in
          // (Told a few times a second at most: each is a redraw.)
          let now = Date()
          guard now.timeIntervalSince(last) >= 0.2 || p.videos == p.totalVideos else { return }
          last = now
          let state: Activity = p.reading.map { .reading($0) } ?? .importing(videos: p.videos, total: p.totalVideos, day: p.day, frames: p.frames)
          DispatchQueue.main.async {
            MainActor.assumeIsolated {
              if case .stopping = self.activity { return }
              if self.stopping === flag { self.activity = state }
            }
          }
        }, stop: { flag.isSet })
        outcome = .finished(Self.describe(summary))
      } catch {
        outcome = .failed("The import didn't finish: \(error).")
      }
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard self.stopping === flag else { return }
          self.stopping = nil
          self.activity = outcome
          NotificationCenter.default.post(name: .opticonRecordingsImported, object: nil)
          self.look()
        }
      }
    }
    thread.name = "opticon.import"
    thread.qualityOfService = .utility
    thread.start()
  }

  /// Stops after the video in hand: what's been imported stays, and importing again carries on.
  func stop() {
    guard activity.isBusy, let stopping else { return }
    stopping.set()
    activity = .stopping
  }

  /// What an import came to, in a sentence or two.
  nonisolated static func describe(_ s: RewindImporter.Summary) -> String {
    func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n.formatted()) \(n == 1 ? one : many)" }
    var parts: [String] = []
    if s.videos > 0 {
      parts.append("Imported \(count(s.videos, "video", "videos")) (\(count(s.frames, "frame", "frames"))).")
    } else if !s.stopped {
      parts.append("Nothing new to import: Opticon already has recordings of all of those times.")
    } else {
      parts.append("Nothing was imported.")
    }
    let passed = s.alreadyImported + s.overlapping
    if s.videos > 0, passed > 0 {
      parts.append("\(count(passed, "video was", "videos were")) from times Opticon already has recordings of.")
    }
    if s.trimmed > 0 { parts.append("\(count(s.trimmed, "video was", "videos were")) imported in part.") }
    let lost = s.failed.count + s.missingFiles
    if lost > 0 { parts.append("\(count(lost, "video", "videos")) couldn't be imported.") }
    if s.stopped { parts.append("Stopped before the end: import again to carry on.") }
    return parts.joined(separator: " ")
  }
}

extension Notification.Name {
  /// Posted (on the main thread) when an import ends: there may be more recordings than before.
  static let opticonRecordingsImported = Notification.Name("opticonRecordingsImported")
}
