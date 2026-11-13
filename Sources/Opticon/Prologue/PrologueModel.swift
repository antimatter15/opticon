import Foundation
import JavaScriptCore
import SwiftUI

/// What comes before the first recording: the history of everything up to it, played out on a make-believe
/// desktop. Scrolling back past the first frame in Playback lands here; its last stop (the "epoch") is the
/// start of your recordings, with a welcome card. Positions are axis units: every event gets the same
/// stretch (times its weight), whatever span of time it covers.
///
/// The history itself is web/prologue (see PrologueWeb.swift). This is its model as the app's own parts need
/// it (the timeline, the agent's context): the chapters, and the text for a moment. Nothing is worked out
/// here: every answer comes from web/prologue/js/core.js, run on web/prologue/data/prologue-data.js.
enum CosmicPrologue {
  struct Event {
    let weight: Double
    /// "538.8 Ma", and what happened.
    let when: String
    let text: String
  }

  struct Chapter {
    let title: String
    let color: Color
    let length: Double
    /// The stretch between the history's last event and the start of your recordings.
    let isGap: Bool
    let events: [Event]
  }

  // MARK: core.js

  private static let context: JSContext? = {
    guard let folder = PrologueWeb.folder, let js = JSContext() else { return nil }
    js.exceptionHandler = { _, error in NSLog("Opticon: the history's model: \(error?.toString() ?? "?")") }
    js.evaluateScript("var window = this;")
    for file in ["data/prologue-data.js", "js/core.js"] {
      let url = folder.appendingPathComponent(file)
      guard let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
      js.evaluateScript(source, withSourceURL: url)
    }
    return js
  }()
  /// `P.CP`: CosmicPrologue as core.js has it.
  private static let cp: JSValue? = context?.objectForKeyedSubscript("P")?.objectForKeyedSubscript("CP")
  /// (One thread at a time: the timeline asks from the main thread, a video's name may not.)
  private static let lock = NSRecursiveLock()

  private static func call(_ name: String, _ args: [Any]) -> JSValue? {
    lock.lock(); defer { lock.unlock() }
    return cp?.invokeMethod(name, withArguments: args)
  }
  private static func number(_ name: String) -> Double {
    lock.lock(); defer { lock.unlock() }
    return cp?.objectForKeyedSubscript(name)?.toDouble() ?? 0
  }
  private static func text(_ name: String, _ args: Any...) -> String {
    guard let v = call(name, args), v.isString else { return "" }
    return v.toString()
  }

  // MARK: The chapters

  static let yr = number("yr")
  /// Axis units per event.
  static let unit = number("unit")

  static let chapters: [Chapter] = {
    lock.lock(); defer { lock.unlock() }
    guard let list = cp?.objectForKeyedSubscript("chapters")?.toArray() as? [[String: Any]] else { return [] }
    let double = { (v: Any?) in (v as? NSNumber)?.doubleValue ?? 0 }
    return list.enumerated().map { i, c in
      let rgba = (c["color"] as? [NSNumber])?.map(\.doubleValue) ?? [0, 0, 0, 0]
      let events = (c["events"] as? [[String: Any]] ?? []).map {
        Event(weight: double($0["weight"]), when: $0["when"] as? String ?? "", text: $0["text"] as? String ?? "")
      }
      return Chapter(
        title: c["title"] as? String ?? "",
        // (The last stop is the app's own colour, whatever it's set to on this Mac.)
        color: i == list.count - 1 || rgba.count < 4 ? .accentColor : Color(red: rgba[0], green: rgba[1], blue: rgba[2]).opacity(rgba[3]),
        length: double(c["length"]), isGap: (c["isGap"] as? NSNumber)?.boolValue ?? false, events: events)
    }
  }()

  static let starts: [Double] = {
    lock.lock(); defer { lock.unlock() }
    return (cp?.objectForKeyedSubscript("starts")?.toArray() as? [NSNumber])?.map(\.doubleValue) ?? []
  }()
  static let end = number("end")
  /// Where the welcome card is: setup finishes here, and scrolling back from the first frame starts here.
  static let epoch = number("epoch")
  static let epochStart = number("epochStart")

  /// The chapter at `p`, and how far through it (0...1).
  static func locate(_ p: Double) -> (index: Int, u: Double) { pair(call("locate", [p])) }

  /// The event at `p` within chapter `i`, and how far through it (0...1).
  static func event(in i: Int, at p: Double) -> (index: Int, u: Double) { pair(call("event", [i, p])) }

  private static func pair(_ v: JSValue?) -> (index: Int, u: Double) {
    lock.lock(); defer { lock.unlock() }
    guard let v, v.isObject else { return (0, 0) }
    return (Int(v.objectForKeyedSubscript("index").toInt32()), v.objectForKeyedSubscript("u").toDouble())
  }

  /// Seconds after the Big Bang at `p`.
  static func time(at p: Double) -> Double { call("time", [p])?.toDouble() ?? 0 }
  static func yearsAgo(at p: Double) -> Double { call("yearsAgo", [p])?.toDouble() ?? 0 }

  /// The prologue position of chapter `i`'s event `k`, `lu` of the way through it.
  static func position(chapter i: Int, event k: Int, lu: Double) -> Double { call("position", [i, k, lu])?.toDouble() ?? 0 }

  /// How visible the welcome card is at `p` (it comes in at the start of the last stop).
  static func cardOpacity(_ p: Double) -> Double { call("cardOpacity", [p])?.toDouble() ?? 0 }

  // MARK: Text

  /// "13,787,000,000 BC", "3300 BC", "1492", or the date of the first recording at the last stop.
  static func yearText(at p: Double, epochDate: Date) -> String {
    lock.lock(); defer { lock.unlock() }
    guard let context, let date = JSValue(object: epochDate, in: context) else { return "" }
    return text("yearText", p, date)
  }
  /// "10⁻³⁶ seconds after the Big Bang", "66 million years ago", …
  static func elapsedText(at p: Double) -> String { text("elapsedText", p) }
  static func agoText(_ ago: Double) -> String { text("agoText", ago) }
  /// Where chapter `i` starts, short: "1 µs", "3 min", "4.6 Ga", "1760", …
  static func mark(_ i: Int) -> String { text("mark", i) }
}
