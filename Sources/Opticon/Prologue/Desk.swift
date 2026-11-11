import AppKit
import SwiftUI

/// The make-believe desktop's colours. They follow the Mac's appearance: dark windows, panels and
/// charts in Dark Mode, light ones in Light Mode. (Space stays black, photos stay photos, and a few
/// apps that are dark on any Mac stay dark: the code editor, the calculator, a video call, xtinction.com.)
enum Desk {
  static func dynamic(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
  }

  /// A neutral surface, given as its brightness in Dark Mode (0.12 a window, 0.2 a header…); in Light
  /// Mode it's the mirror of that, near white.
  static func gray(_ white: Double) -> Color {
    dynamic(light: NSColor(white: 1 - white * 0.5, alpha: 1), dark: NSColor(white: white, alpha: 1))
  }

  /// Text and symbols on those surfaces: white in Dark Mode, near black in Light.
  static let text = dynamic(light: NSColor(white: 0.1, alpha: 1), dark: .white)
  static func text(_ opacity: Double) -> Color { text.opacity(opacity) }

  /// The well a chart is drawn in: a darker inset in Dark Mode, a slightly grey one in Light.
  static let well = dynamic(light: NSColor(white: 0, alpha: 0.06), dark: NSColor(white: 0, alpha: 0.5))

  /// Chart colours that read on either: a bright one for dark surfaces, a deeper one for light.
  static let green = dynamic(light: NSColor(red: 0.1, green: 0.55, blue: 0.2, alpha: 1), dark: .systemGreen)
  static let co2 = dynamic(light: NSColor(red: 0.85, green: 0.38, blue: 0.1, alpha: 1), dark: NSColor(red: 1, green: 0.6, blue: 0.4, alpha: 1))
  static let temperature = dynamic(light: NSColor(red: 0.1, green: 0.45, blue: 0.8, alpha: 1), dark: NSColor(red: 0.5, green: 0.8, blue: 1, alpha: 1))
  static let cyan = dynamic(light: NSColor(red: 0, green: 0.5, blue: 0.7, alpha: 1), dark: .cyan)
}

/// Whether the Mac is in Dark Mode, kept up to date. (Read from the system setting, not from a view's
/// environment: Playback's own controls are always dark, and the history sits inside them.)
final class SystemAppearance: ObservableObject {
  static let shared = SystemAppearance()
  @Published private(set) var scheme: ColorScheme = SystemAppearance.current

  private static var current: ColorScheme {
    UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" ? .dark : .light
  }

  private init() {
    DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
      // (The setting is written just after the notification goes out.)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self?.scheme = SystemAppearance.current }
    }
  }
}
