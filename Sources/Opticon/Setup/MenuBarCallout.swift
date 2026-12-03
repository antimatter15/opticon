import AppKit
import Combine
import SwiftUI

/// Where Opticon's menu bar icon is, and whether it can be seen. With a full menu bar, macOS puts the icons that
/// don't fit behind the camera notch (at its edge) or off the screen altogether, and says so only in the icon's
/// window: it's not visible on screen. (While the menu bar itself is hidden, full screen or set to hide, every
/// icon is out of sight: that doesn't count.)
@MainActor
final class MenuBarIcon: ObservableObject {
  static let shared = MenuBarIcon()
  /// The icon's frame on screen; nil when it can't be seen.
  @Published private(set) var frame: NSRect?
  /// The menu bar is showing but the icon isn't on it.
  @Published private(set) var hidden = false

  private weak var window: NSWindow?
  private var bag = Set<AnyCancellable>()

  /// Watches the icon's window (its occlusion changes as icons come and go, and as apps with longer menus come to
  /// the front and push icons off).
  func watch(_ window: NSWindow?) {
    self.window = window
    bag.removeAll()
    let center = NotificationCenter.default
    var changes: [AnyPublisher<Void, Never>] = [
      center.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in () }.eraseToAnyPublisher(),
      NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
        .map { _ in () }.eraseToAnyPublisher(),
    ]
    if let window {
      changes.append(center.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: window)
        .map { _ in () }.eraseToAnyPublisher())
      changes.append(center.publisher(for: NSWindow.didMoveNotification, object: window).map { _ in () }.eraseToAnyPublisher())
    }
    // (Moments later too: the menu bar is laid out again after the change is announced.)
    Publishers.MergeMany(changes)
      .flatMap { Publishers.Merge(Just(()), Just(()).delay(for: .seconds(0.5), scheduler: RunLoop.main)) }
      .receive(on: RunLoop.main)
      .sink { [weak self] in self?.update() }
      .store(in: &bag)
    update()
  }

  func update() {
    let seen = Self.visibleFrame(of: window)
    if frame != seen { frame = seen }
    let isHidden = seen == nil && NSMenu.menuBarVisible()
    if hidden != isHidden { hidden = isHidden }
  }

  /// The window's frame if it's on a screen, not behind the notch, and not covered.
  static func visibleFrame(of window: NSWindow?) -> NSRect? {
    guard let window, window.isVisible else { return nil }
    let f = window.frame
    guard f.width > 0, let screen = NSScreen.screens.first(where: { $0.frame.intersects(f) }) else { return nil }
    if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
      f.midX > left.maxX, f.midX < right.minX
    {
      return nil  // under the notch
    }
    return window.occlusionState.contains(.visible) ? f : nil
  }
}

/// A bubble that floats under the menu bar icon and points at it: on the last step of setup, what clicking it does.
/// With the icon hidden (a full menu bar), it says so instead, under the middle of the menu bar.
@MainActor
final class MenuBarCallout {
  static let shared = MenuBarCallout()
  private var panel: NSPanel?
  private var bag = Set<AnyCancellable>()

  func show() {
    if panel == nil {
      let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      p.isOpaque = false
      p.backgroundColor = .clear
      p.hasShadow = false
      p.level = .statusBar
      p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
      p.ignoresMouseEvents = true
      p.isReleasedWhenClosed = false
      p.animationBehavior = .none
      panel = p
    }
    MenuBarIcon.shared.$frame.combineLatest(MenuBarIcon.shared.$hidden)
      .receive(on: RunLoop.main)
      .sink { [weak self] frame, hidden in self?.place(icon: frame, hidden: hidden) }
      .store(in: &bag)
    MenuBarIcon.shared.update()
  }

  func hide() {
    bag.removeAll()
    panel?.orderOut(nil)
  }

  private func place(icon: NSRect?, hidden: Bool) {
    guard let panel else { return }
    let view = MenuBarCalloutView(pointsAtIcon: icon != nil)
    let host = NSHostingView(rootView: view)
    // (Measured before it's told not to size itself: after, its fitting size is zero.)
    let size = host.fittingSize
    host.sizingOptions = []
    guard let screen = icon.flatMap({ f in NSScreen.screens.first { $0.frame.intersects(f) } }) ?? NSScreen.main ?? NSScreen.screens.first else {
      panel.orderOut(nil)
      return
    }
    let top = icon?.minY ?? (screen.frame.maxY - max(screen.safeAreaInsets.top, NSStatusBar.system.thickness) - 6)
    // Its arrow under the icon (the bubble kept on the screen); without one, under the middle of the menu bar.
    let midX = icon?.midX ?? screen.frame.midX
    var x = midX - size.width / 2
    x = min(max(x, screen.frame.minX + 8), screen.frame.maxX - size.width - 8)
    host.rootView = MenuBarCalloutView(pointsAtIcon: icon != nil, arrowX: midX - x)
    host.frame = NSRect(origin: .zero, size: size)
    panel.contentView = host
    panel.setFrame(NSRect(x: x, y: top - size.height - 2, width: size.width, height: size.height), display: true)
    if icon != nil || hidden { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
  }
}

struct MenuBarCalloutView: View {
  /// false: the icon is hidden (a full menu bar); the bubble says so and points at nothing.
  var pointsAtIcon: Bool
  /// Where the arrow is, from the bubble's left edge.
  var arrowX: CGFloat = 170
  @State private var bob = false

  static let width: CGFloat = 340
  /// Room either side for the shadow.
  static let margin: CGFloat = 14

  var body: some View {
    let arrow = pointsAtIcon ? min(max(arrowX - Self.margin, 22), Self.width - 22) : nil
    let shape = Bubble(arrowX: arrow)
    VStack(alignment: .leading, spacing: 8) {
      if pointsAtIcon {
        Label("Opticon is up here", systemImage: "arrow.up").font(.headline)
        Text("Click the icon to pause recording, or to start captioning your microphone. A right click starts or stops the microphone straight away.")
          .foregroundStyle(.secondary)
      } else {
        Label("Opticon's icon is hidden", systemImage: "menubar.rectangle").font(.headline)
        Text("Your menu bar is too full, so the icon is behind the camera. To make room, hold ⌘ and drag other icons out of the menu bar, or turn some off in System Settings › Menu Bar. Its icon is how you pause recording and start captioning your microphone.")
          .foregroundStyle(.secondary)
      }
    }
    .font(.system(size: 13))
    .fixedSize(horizontal: false, vertical: true)
    .padding(14)
    .padding(.top, pointsAtIcon ? Bubble.arrowHeight : 0)
    .frame(width: Self.width, alignment: .leading)
    // (The bubble and its arrow one shape: one fill, one outline, no seam or difference in color between them.)
    .background(shape.fill(.regularMaterial))
    .overlay(shape.stroke(Color.primary.opacity(0.1)))
    .padding(.horizontal, Self.margin)
    .padding(.bottom, 16)
    .compositingGroup()
    .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    .offset(y: pointsAtIcon && bob ? 4 : 0)
    .frame(width: Self.width + 2 * Self.margin)
    .onAppear {
      guard pointsAtIcon else { return }
      withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { bob = true }
    }
  }

  /// A rounded rectangle with an arrow on top at `arrowX` (none if nil).
  private struct Bubble: Shape {
    static let arrowHeight: CGFloat = 10
    static let arrowHalfWidth: CGFloat = 11
    var arrowX: CGFloat?
    let radius: CGFloat = 12

    func path(in rect: CGRect) -> Path {
      let top = arrowX == nil ? rect.minY : rect.minY + Self.arrowHeight
      let r = CGRect(x: rect.minX, y: top, width: rect.width, height: rect.maxY - top)
      var p = Path()
      p.move(to: CGPoint(x: r.minX + radius, y: r.minY))
      if let x = arrowX {
        p.addLine(to: CGPoint(x: rect.minX + x - Self.arrowHalfWidth, y: r.minY))
        p.addLine(to: CGPoint(x: rect.minX + x, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + x + Self.arrowHalfWidth, y: r.minY))
      }
      p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: radius)
      p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: radius)
      p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: radius)
      p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: radius)
      p.closeSubpath()
      return p
    }
  }
}
