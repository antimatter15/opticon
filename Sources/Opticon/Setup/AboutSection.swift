import AppKit
import SwiftUI

/// What this copy of Opticon is: its version and build, the commit it was built from, and the Mac
/// it's running on, as rows and as text to paste into a report.
struct VersionInfo {
  struct Row: Identifiable {
    let label: String
    let value: String
    var id: String { label }
  }

  let version: String
  let build: String
  let rows: [Row]

  init(bundle: Bundle = .main) {
    let info = bundle.infoDictionary ?? [:]
    version = info["CFBundleShortVersionString"] as? String ?? "?"
    build = info["CFBundleVersion"] as? String ?? "?"
    var rows = [Row(label: "Version", value: version), Row(label: "Build", value: build)]
    // The build number is when it was built (yyyyMMddHHmm).
    let stamp = DateFormatter()
    stamp.locale = Locale(identifier: "en_US_POSIX")
    stamp.dateFormat = "yyyyMMddHHmm"
    if let built = stamp.date(from: build) {
      rows.append(Row(label: "Built", value: built.formatted(date: .abbreviated, time: .shortened)))
    }
    if let commit = info["OpticonCommit"] as? String { rows.append(Row(label: "Commit", value: commit)) }
    let os = ProcessInfo.processInfo.operatingSystemVersion
    let osBuild = Self.sysctl("kern.osversion").map { " (\($0))" } ?? ""
    rows.append(Row(label: "macOS", value: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)\(osBuild)"))
    let chip = Self.sysctl("machdep.cpu.brand_string") ?? "?"
    let memory = ProcessInfo.processInfo.physicalMemory / (1 << 30)
    rows.append(Row(label: "Mac", value: "\(Self.sysctl("hw.model") ?? "?") · \(chip) · \(memory) GB"))
    if let feed = info["SUFeedURL"] as? String { rows.append(Row(label: "Updates from", value: feed)) }
    self.rows = rows
  }

  /// All of it as text, a row a line ("Version: 0.5.6").
  var text: String {
    (["Opticon \(version) (\(build))"] + rows.map { "\($0.label): \($0.value)" }).joined(separator: "\n")
  }

  private static func sysctl(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var bytes = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
    let value = String(cString: bytes)
    return value.isEmpty ? nil : value
  }
}

/// Settings › About: the app, its version, a button that looks for a new one (and, once one has
/// downloaded, restarts into it), and the version details.
struct AboutSection: View {
  @ObservedObject var updates: UpdateController
  let info: VersionInfo
  @State private var copied = false

  var body: some View {
    Section {
      HStack(spacing: 14) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
        VStack(alignment: .leading, spacing: 3) {
          Text("Opticon").font(.title3.weight(.semibold))
          Text("Version \(info.version) (\(info.build))").font(.callout).foregroundStyle(.secondary)
            .textSelection(.enabled)
        }
        Spacer()
      }
      .padding(.vertical, 4)
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 4) {
          Text(status).fixedSize(horizontal: false, vertical: true)
          if case .downloading = updates.state {
            downloadProgress
          } else if let when = updates.lastCheckDate {
            Text("Last checked \(when.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 12)
        updateButton
      }
    }

    Section("Version Info") {
      ForEach(info.rows) { row in
        HStack(alignment: .firstTextBaseline) {
          Text(row.label)
          Spacer(minLength: 16)
          Text(row.value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            .textSelection(.enabled)
            .lineLimit(2).truncationMode(.middle)
        }
      }
      HStack {
        Spacer()
        Button(copied ? "Copied" : "Copy Version Info") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(info.text, forType: .string)
          copied = true
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
        }
      }
    }
  }

  /// The download as it comes (then unpacking it): a bar, and how much of how much.
  @ViewBuilder private var downloadProgress: some View {
    if let extracting = updates.extracting {
      ProgressView(value: extracting)
      Text("Preparing to install…").font(.caption).foregroundStyle(.secondary)
    } else if let d = updates.downloaded, let expected = d.expected {
      ProgressView(value: Double(min(d.received, expected)), total: Double(expected))
      Text("\(formatBytes(Int64(d.received))) of \(formatBytes(Int64(expected)))").font(.caption).foregroundStyle(.secondary)
        .monospacedDigit()
    } else {
      // (How big it is isn't known yet, or it's a download that began before this window opened.)
      ProgressView().progressViewStyle(.linear)
      Text(updates.downloaded.map { "\(formatBytes(Int64($0.received))) so far" } ?? "Starting…").font(.caption).foregroundStyle(.secondary)
    }
  }

  private var status: String {
    switch updates.state {
    case .downloading(let v): return "Downloading Opticon \(v)…"
    case .ready(let v): return "Opticon \(v) is ready to install."
    case .idle: break
    }
    switch updates.check {
    case .checking: return "Checking for updates…"
    case .upToDate: return "Opticon is up to date."
    case .failed(let why): return "Couldn't check for updates: \(why)"
    case .idle: return updates.isAvailable ? "Opticon checks for updates by itself and installs them when it quits." : "Updates aren't available in this build."
    }
  }

  @ViewBuilder private var updateButton: some View {
    if case .ready = updates.state {
      Button("Restart to Update") { updates.installAndRelaunch() }
        .buttonStyle(.borderedProminent)
    } else if updates.check == .checking {
      ProgressView().controlSize(.small)
    } else if case .downloading = updates.state {
      EmptyView()
    } else {
      Button("Check for Updates") { updates.checkNow() }
        .disabled(!updates.isAvailable || updates.state != .idle)
    }
  }
}
