import Foundation

/// Spots meeting apps (Zoom, Webex, Teams, FaceTime, Google Meet in a browser, …) in recent recordings,
/// for Playback's "Transcribe recent meeting" suggestion.
enum MeetingDetector {
  /// A stretch of time a meeting app was in front or on screen.
  struct Sighting: Equatable, Sendable {
    let app: String
    let start: TimeInterval
    let end: TimeInterval
  }

  private static let bundleIDs: [String: String] = [
    "us.zoom.xos": "Zoom",
    "com.cisco.webexmeetingsapp": "Webex", "com.webex.meetingmanager": "Webex", "Cisco-Systems.Spark": "Webex",
    "com.microsoft.teams2": "Microsoft Teams", "com.microsoft.teams": "Microsoft Teams",
    "com.apple.FaceTime": "FaceTime",
    "com.skype.skype": "Skype",
    "com.logmein.goto": "GoTo Meeting", "com.logmein.GoToMeeting": "GoTo Meeting",
    "com.ringcentral.RingCentralMeetings": "RingCentral",
  ]

  /// Visible windows' owners (from `windows_json`); Zoom only counts with a meeting window open
  /// (its home window can stay up all day).
  private static func windowLabel(app: String, title: String?) -> String? {
    switch app {
    case "zoom.us":
      let t = title?.lowercased() ?? ""
      return t.contains("meeting") || t.contains("webinar") ? "Zoom" : nil
    case "FaceTime": return title == nil ? nil : "FaceTime"  // a call window, not just the app
    case "Webex", "Cisco Webex Meetings": return "Webex"
    case "Microsoft Teams": return title.map { $0.lowercased().contains("meeting") || $0.contains("|") } == true ? "Microsoft Teams" : nil
    default: return nil
    }
  }

  /// Meetings in a browser, by URL.
  private static func urlLabel(_ url: String) -> String? {
    guard let u = URL(string: url), let host = u.host?.lowercased() else { return nil }
    let path = u.path
    if host == "meet.google.com", path.count > 4 { return "Google Meet" }  // a meeting code, not the landing page
    if host.hasSuffix("zoom.us"), path.contains("/wc/") || path.hasPrefix("/j/") { return "Zoom" }
    if host.hasSuffix("webex.com"), path.contains("/meet") || path.contains("wbxmjs") || path.contains("/join") { return "Webex" }
    if host == "teams.microsoft.com" || host == "teams.live.com", url.contains("meetup-join") || url.contains("/meet") { return "Microsoft Teams" }
    if host == "whereby.com", path.count > 1 { return "Whereby" }
    return nil
  }

  /// Which meeting app a recorded context shows, if any.
  static func label(bundleID: String?, url: String?, windowsJSON: String?) -> String? {
    if let id = bundleID, let name = bundleIDs[id] { return name }
    if let url, let name = urlLabel(url) { return name }
    if let j = windowsJSON?.data(using: .utf8),
      let windows = try? JSONDecoder().decode([AppContext.VisibleWindow].self, from: j)
    {
      for w in windows { if let name = windowLabel(app: w.app, title: w.title) { return name } }
    }
    return nil
  }

  /// Meetings shorter than this aren't suggested (a quick call, or a meeting app glanced at).
  static let minDuration: TimeInterval = 5 * 60

  /// The latest meeting stretch from `frames` (time, label), newest first, lasting more than
  /// `minDuration`: frames of a meeting app less than `gap` apart are one meeting.
  static func latest(_ frames: [(time: TimeInterval, app: String)], gap: TimeInterval = 600,
                     minDuration: TimeInterval = minDuration) -> Sighting? {
    var i = frames.startIndex
    while i < frames.endIndex {
      let newest = frames[i]
      var start = newest.time
      var j = i + 1
      while j < frames.endIndex, start - frames[j].time <= gap {
        if frames[j].app == newest.app { start = frames[j].time }
        j += 1
      }
      if newest.time - start > minDuration { return Sighting(app: newest.app, start: start, end: newest.time) }
      i = j
    }
    return nil
  }
}
