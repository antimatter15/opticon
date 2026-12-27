import Charts
import SwiftUI

/// In the search bar while something is typed: "✦ Ask Claude | ⌄". The left part runs the query
/// through the agent (as Return does); the chevron picks which agent. Drawn in SwiftUI, not as an
/// NSMenu, since menus open below Playback's screen-saver-level panel.
struct AgentAskButton: View {
  @ObservedObject var runner: AgentRunner
  /// Nothing typed yet: shown quieter.
  var dimmed = false
  /// The agent menu is open (the bar hides what would draw over it).
  @Binding var picking: Bool
  let ask: () -> Void
  @State private var hovered = false
  /// Where a click doesn't close the agent menu: the button and the menu.
  @State private var inside = ClickRegions()

  var body: some View {
    if let agent = runner.activeAgent {
      HStack(spacing: 0) {
        Button(action: ask) {
          HStack(spacing: 4) {
            Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
            Text("Ask \(agent.shortName)").font(.system(size: 12, weight: .medium))
          }
          .padding(.leading, 8).padding(.trailing, runner.availableAgents.count > 1 ? 5 : 8)
          .frame(height: 22)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(dimmed ? "Type a question, then Return to ask \(agent.name)" : "Ask \(agent.name) about your screen history (Return)")
        if runner.availableAgents.count > 1 {
          Rectangle().fill(Color.white.opacity(0.18)).frame(width: 1, height: 14)
          Button { picking.toggle() } label: {
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
              .frame(width: 20, height: 22)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .help("Choose the agent")
        }
      }
      .background(RoundedRectangle(cornerRadius: 6)
        .fill(dimmed ? Color.white.opacity(hovered ? 0.16 : 0.1) : Color.accentColor.opacity(hovered ? 0.55 : 0.4)))
      .foregroundStyle(dimmed ? .secondary : .primary)
      .onHover { hovered = $0 }
      .background(ClickRegion(regions: inside))
      .overlay(alignment: .bottomTrailing) {
        if picking {
          picker
            .background(ClickRegion(regions: inside))
            .fixedSize()
            .alignmentGuide(.bottom) { d in d[.top] - 8 }  // above the bar
            .transition(.opacity)
        }
      }
      // As a menu: a click anywhere else closes it (and does nothing more), and so does Escape.
      .onChange(of: picking) { _, open in
        if open { inside.watch { picking = false } } else { inside.stop() }
      }
      .onDisappear { inside.stop() }
    }
  }

  private var picker: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(runner.availableAgents) { a in
        Button {
          runner.selectedAgent = a
          picking = false
        } label: {
          HStack(spacing: 8) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
              .opacity(runner.activeAgent == a ? 1 : 0)
            Text(a.shortName).font(.system(size: 13))
            Spacer(minLength: 12)
          }
          .padding(.horizontal, 10).padding(.vertical, 5)
          .contentShape(Rectangle())
        }
        .buttonStyle(PickerRowStyle())
      }
    }
    .padding(4)
    .frame(minWidth: 150)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.16)))
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.12)))
    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
  }

  private struct PickerRowStyle: ButtonStyle {
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
      configuration.label
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(hovered || configuration.isPressed ? 0.6 : 0)))
        .onHover { hovered = $0 }
    }
  }
}

/// The views a click is inside of, and a watch for one outside them all (or Escape) while a menu drawn in SwiftUI is
/// open: what an NSMenu does for itself.
@MainActor
final class ClickRegions {
  private let views = NSHashTable<NSView>.weakObjects()
  private var monitor: Any?

  func add(_ view: NSView) { views.add(view) }

  /// Whether a mouse-down is in one of the views.
  func contains(_ event: NSEvent) -> Bool {
    views.allObjects.contains { view in
      view.window != nil && view.window === event.window
        && view.bounds.contains(view.convert(event.locationInWindow, from: nil))
    }
  }

  /// `dismiss` at the next mouse-down outside the views, or Escape. In the views' own window the click (or the key)
  /// goes no further; in another window it does what it would.
  func watch(_ dismiss: @escaping () -> Void) {
    stop()
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
      guard let self else { return event }
      if event.type == .keyDown {
        guard event.keyCode == 53 else { return event }
        dismiss()
        return nil
      }
      if self.contains(event) { return event }
      let own = self.views.allObjects.contains { $0.window != nil && $0.window === event.window }
      dismiss()
      return own ? nil : event
    }
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }
}

/// Behind a view: marks its frame as inside (see ClickRegions). It takes no clicks itself.
struct ClickRegion: NSViewRepresentable {
  let regions: ClickRegions

  final class Passthrough: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }

  func makeNSView(context: Context) -> NSView {
    let view = Passthrough()
    regions.add(view)
    return view
  }

  func updateNSView(_ view: NSView, context: Context) { regions.add(view) }
}

/// The agent tasks, stacked upward from the search bar's bottom edge, to its right: progress while they
/// run, answers once they're done.
struct AgentTasksColumn: View {
  @ObservedObject var runner: AgentRunner
  @ObservedObject var model: PlaybackModel
  static let width: CGFloat = 380
  /// The whole column folded away into a pill (the caret above it); kept across launches. (A @State, saved by hand:
  /// a change to an @AppStorage value doesn't carry the animation it was made with.)
  @State private var folded = UserDefaults.standard.bool(forKey: Self.foldedKey)
  static let foldedKey = "agentTasksFolded"

  /// The cards showing here now (as AgentTaskSlot decides).
  private var shownTasks: [AgentTask] { runner.tasks.filter { AgentTaskSlot.shows($0, model: model) } }

  var body: some View {
    let shown = shownTasks
    Group {
      if !shown.isEmpty {
        // Folding, the cards roll down into the bar (hidden from the top down, not moved or shrunk) and the pill
        // rises into place; unfolding, the other way.
        // (The column stays in place either way: its height animates to nothing and back, clipped from the top, as
        // a card folds its answer. The pill sits at its bottom.)
        ZStack(alignment: .bottomLeading) {
          VStack(alignment: .leading, spacing: 6) {
            caret
            column
          }
          .frame(height: folded ? 0 : nil, alignment: .bottom)
          .clipped()
          .opacity(folded ? 0 : 1)
          .allowsHitTesting(!folded)
          .accessibilityHidden(folded)
          foldedPill(shown)
            .opacity(folded ? 1 : 0)
            .offset(y: folded ? 0 : 8)
            .allowsHitTesting(folded)
            .accessibilityHidden(!folded)
        }
      }
    }
    // A task started while it's folded opens it, so its progress shows.
    .onChange(of: runner.activeTasks.count) { old, new in if new > old { setFolded(false) } }
  }

  private var column: some View {
    // Grows with its cards up to a limit, then scrolls (newest at the bottom, by the search bar).
    let maxHeight = max(240, (PlaybackController.screen?.visibleFrame.height ?? 900) - 350)
    return ScrollView(showsIndicators: false) {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(runner.tasks) { task in
          AgentTaskSlot(task: task, model: model) { withAnimation(AgentTaskCard.spring) { runner.remove(task) } }
        }
      }
    }
    .defaultScrollAnchor(.bottom)
    // As tall as its cards, up to the limit: sized with them in the same pass, so when a card folds the column moves
    // with it. (It was measured after the cards changed and then followed them with a spring of its own, a frame late:
    // the cards moved, then the column, a double bounce.)
    .frame(width: Self.width)
    .frame(maxHeight: maxHeight, alignment: .bottom)
    .fixedSize(horizontal: false, vertical: true)
  }

  /// The caret above the cards: folds them away.
  private var caret: some View {
    Button { setFolded(true) } label: {
      Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
        .frame(width: 22, height: 16)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .focusEffectDisabled()
    .foregroundStyle(.secondary)
    .help("Hide these")
  }

  /// Folded: what's there in a word, and the caret to bring it back.
  private func foldedPill(_ shown: [AgentTask]) -> some View {
    let running = shown.contains { $0.state == .running || $0.state == .queued }
    let busy = shown.filter { $0.state == .running || $0.state == .queued }.count
    let transcripts = shown.filter { $0.transcript != nil && $0.state.isFinished }.count
    let reports = shown.filter { $0.report != nil }.count
    let others = shown.count - busy - transcripts - reports
    let parts = (busy > 0 ? ["\(busy) running"] : []) + [(others, "answer"), (transcripts, "transcript"), (reports, "report")]
      .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
    return Button { setFolded(false) } label: {
      HStack(spacing: 6) {
        if running { ProgressView().controlSize(.mini).scaleEffect(0.8) } else { Image(systemName: "sparkles").font(.system(size: 10)) }
        Text(parts.joined(separator: " · ")).font(.system(size: 11, weight: .medium)).lineLimit(1).fixedSize()
        Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold))
      }
      .padding(.horizontal, 10).frame(height: 24)
      .background(Capsule().fill(Color.black.opacity(0.6)))
      
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .focusEffectDisabled()
    .foregroundStyle(.secondary)
    .frame(width: Self.width, alignment: .bottomLeading)
    .help("Show them")
  }

  static let fold = Animation.spring(response: 0.38, dampingFraction: 0.86)

  private func setFolded(_ f: Bool) {
    guard f != folded else { return }
    UserDefaults.standard.set(f, forKey: Self.foldedKey)
    withAnimation(Self.fold) { folded = f }
  }
}

/// A task's card, unless it's collapsed and was asked on another day than the one Playback shows
/// (collapsed answers stay with their day, or with the history if asked there; expanded and running
/// ones show everywhere).
private struct AgentTaskSlot: View {
  @ObservedObject var task: AgentTask
  @ObservedObject var model: PlaybackModel
  let remove: () -> Void

  private var shown: Bool { Self.onItsDay(task, model: model) }

  @MainActor static func onItsDay(_ task: AgentTask, model: PlaybackModel) -> Bool {
    guard task.collapsed else { return true }
    // Asked in the history before the recordings: it stays there (and others stay out of it).
    if task.prologue != nil || model.prologue != nil { return task.prologue != nil && model.prologue != nil }
    guard let day = model.currentTime else { return true }
    // (Its own day: when it was asked, or for a refined transcript the transcript's, not the day it was refined.)
    return Calendar.current.isDate(task.placed, inSameDayAs: day)
  }

  /// Whether a task has a card in the column now: a daemon only while it waits for the user's OK, anything else on
  /// its day (see `shown`).
  @MainActor static func shows(_ task: AgentTask, model: PlaybackModel) -> Bool {
    task.monitor != nil && task.report == nil ? !task.permissionRequests.isEmpty : onItsDay(task, model: model)
  }

  var body: some View {
    if let url = task.report {
      // A report a monitor posted, on its day (like a folded answer): click to open it, X to dismiss it.
      if shown {
        ReportRow(task: task, url: url, model: model, remove: remove)
          .transition(.move(edge: .trailing).combined(with: .opacity))
      }
    } else if task.monitor != nil {
      // A daemon isn't listed here, on any day (it's in the Daemons list, by the time row), except while it waits for
      // the user to allow something.
      if !task.permissionRequests.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 6) {
            Image(systemName: "eye.fill").font(.system(size: 11)).foregroundStyle(.green)
            Text(task.monitor?.title ?? task.prompt).font(.system(size: 13, weight: .semibold)).lineLimit(1)
          }
          PermissionRequestsView(task: task)
        }
        .padding(12)
        .frame(width: AgentTasksColumn.width, alignment: .leading)
        .background(AgentCardBackground())
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.18)))
        .transition(.move(edge: .trailing).combined(with: .opacity))
      }
    } else if shown {
      AgentTaskCard(task: task, model: model, remove: remove)
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }
  }
}

struct AgentTaskCard: View {
  @ObservedObject var task: AgentTask
  @ObservedObject var model: PlaybackModel
  let remove: () -> Void
  /// Just copied: the copy button shows a checkmark for a moment.
  @State private var copied = false
  @State private var handCursor = false
  /// A follow-up being typed under the answer.
  @State private var reply = ""
  @FocusState private var replying: Bool

  /// For collapsing and expanding (and the column following along).
  static let spring = Animation.spring(response: 0.36, dampingFraction: 0.88)

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      if !task.permissionRequests.isEmpty {
        PermissionRequestsView(task: task).padding(.top, 10)
      }
      switch task.state {
      // (With follow-ups, the conversation stays while the next answer comes: below.)
      case .queued where task.followUps.isEmpty:
        Text("Waiting for the task before it…").font(.system(size: 12)).foregroundStyle(.secondary)
          .padding(.top, 8)
      case .running where task.followUps.isEmpty:
        progress.padding(.top, 8)
      case .done, .queued, .running:
        // (Folded away while a follow-up is answered: what it's doing still shows.)
        if task.collapsed, task.isFollowUp, task.state == .running { progress.padding(.top, 8) }
        if let answer = task.answer {
          reveal(!task.collapsed) {
            VStack(alignment: .leading, spacing: 10) {
              if task.followUps.isEmpty {
                AgentAnswerView(answer: answer, model: model)
              } else {
                conversation(answer)
              }
              if task.canFollowUp { replyField }
            }
          }
        }
      case .failed(let message):
        reveal(!task.collapsed) {
          Text(message).font(.system(size: 12)).foregroundStyle(.red.opacity(0.9))
            .lineLimit(8).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      case .cancelled:
        EmptyView()
      }
      if task.state == .running || task.showsSteps {
        reveal(task.showsSteps && !task.collapsed) { stepLog }
      }
    }
    .padding(12)
    .frame(width: AgentTasksColumn.width, alignment: .leading)
    // Collapsed, the whole card is one click target for expanding it (its buttons still do their own thing).
    .contentShape(RoundedRectangle(cornerRadius: 12))
    .onTapGesture {
      if opensTranscript { return openTranscript() }
      guard task.collapsed, collapsible else { return }
      withAnimation(Self.spring) { task.collapsed = false }
    }
    .onHover { inside in
      // Pointing hand over a collapsed card; always popped on the way out (it may have expanded since).
      if inside, !handCursor, opensTranscript || (task.collapsed && collapsible) {
        NSCursor.pointingHand.push()
        handCursor = true
      } else if !inside, handCursor {
        NSCursor.pop()
        handCursor = false
      }
    }
    .onChange(of: task.collapsed) { _, collapsed in
      if !collapsed, handCursor {
        NSCursor.pop()
        handCursor = false
      }
    }
    .help(opensTranscript ? "Open the transcript" : task.collapsed && collapsible ? "Show the answer" : "")
    .background(AgentCardBackground())
    // (Links: a lighter blue than the system's, which is hard to read on the dark card.)
    .tint(Color(red: 0.55, green: 0.78, blue: 1))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(task.state == .running ? 0.18 : 0.08)))
  }

  /// The answer and the follow-ups under it, in one scroll view (not one each). A new question, and its answer
  /// when it comes, are scrolled to the top.
  private func conversation(_ answer: AgentAnswer) -> some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          AgentAnswerView(answer: answer, model: model, scrolls: false)
          followUpThread
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      // (As tall as it is, up to the limit, sized in the same pass as the card: see AgentTasksColumn.)
      .frame(maxHeight: Self.conversationHeight)
      .fixedSize(horizontal: false, vertical: true)
      .onAppear { proxy.scrollTo(Self.followUpID(task.followUps.count - 1), anchor: .top) }
      .onChange(of: task.followUps.count) { _, n in
        withAnimation { proxy.scrollTo(Self.followUpID(n - 1), anchor: .top) }
      }
      .onChange(of: task.followUps.last?.answer ?? task.followUps.last?.failure) { _, _ in
        withAnimation { proxy.scrollTo(Self.followUpID(task.followUps.count - 1), anchor: .top) }
      }
    }
  }

  private static let conversationHeight: CGFloat = 560
  private static func followUpID(_ i: Int) -> String { "follow-up-\(i)" }

  /// The follow-ups asked under the answer, each with its answer (or, for the last, the agent working on it).
  @ViewBuilder private var followUpThread: some View {
    ForEach(Array(task.followUps.enumerated()), id: \.offset) { i, f in
      VStack(alignment: .leading, spacing: 8) {
        Divider().opacity(0.5)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 10)).foregroundStyle(.secondary)
          Text(f.question).font(.system(size: 13, weight: .semibold)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let answer = task.followUpAnswer(i) {
          AgentAnswerView(answer: answer, model: model, scrolls: false)
        } else if let failure = f.failure {
          Text(failure).font(.system(size: 12)).foregroundStyle(failure == "Stopped." ? Color.secondary : Color.red.opacity(0.9))
            .lineLimit(8).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if i == task.followUps.count - 1 {
          if task.state == .queued {
            Text("Waiting for the task before it…").font(.system(size: 12)).foregroundStyle(.secondary)
          } else {
            progress
          }
        }
      }
      .id(Self.followUpID(i))
    }
  }

  /// Under the answer: a follow-up question, sent to the same agent, which picks up where it left off.
  private var replyField: some View {
    let empty = reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return HStack(alignment: .bottom, spacing: 8) {
      TextField("Ask a follow-up…", text: $reply, axis: .vertical)
        .textFieldStyle(.plain).font(.system(size: 13))
        .lineLimit(1...6)
        .frame(minHeight: 20)
        .focused($replying)
        .onSubmit(sendReply)
      Button(action: sendReply) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)).frame(height: 20) }
        .buttonStyle(.plain)
        .foregroundStyle(empty ? Color.secondary : Color.accentColor)
        .disabled(empty)
        .help("Send to \(task.agent.name)")
    }
    .padding(.horizontal, 10).padding(.vertical, 7)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(replying ? 0.2 : 0.08)))
  }

  private func sendReply() {
    guard AgentRunner.shared.followUp(task, reply, storage: model.folder) else { return }
    reply = ""
  }

  /// It has an answer to fold away: finished, or answering a follow-up (the answers before it are there).
  private var collapsible: Bool {
    (task.state.isFinished && task.state != .cancelled && !opensTranscript) || (task.isFollowUp && !task.state.isFinished)
  }

  /// A finished Refine Transcript task: a click opens its transcript (its answer is the summary there),
  /// rather than unfolding the answer here.
  private var opensTranscript: Bool { task.transcript != nil && task.state == .done }

  private func openTranscript() {
    guard let t = task.transcript else { return }
    task.collapsed = true
    model.openTranscript(at: t)
  }

  /// Content that folds away: it stays in place (so it isn't rebuilt and re-measured on the way back)
  /// and its height animates between nothing and its full size, clipped, fading as it goes.
  private func reveal<Content: View>(_ shown: Bool, @ViewBuilder _ content: () -> Content) -> some View {
    content()
      .padding(.top, 8)
      .frame(height: shown ? nil : 0, alignment: .top)
      .clipped()
      .opacity(shown ? 1 : 0)
      .allowsHitTesting(shown)
      .accessibilityHidden(!shown)
  }

  private var header: some View {
    HStack(alignment: .top, spacing: 8) {
      statusIcon.frame(width: 16, height: 16).padding(.top, 1)
      // An expanded answer's question can be selected (collapse with the chevron); otherwise a
      // click on it opens the card (or a running task's steps).
      if titleSelectable {
        titleBlock.textSelection(.enabled)
      } else {
        titleBlock
          .contentShape(Rectangle())
          .onTapGesture { opensTranscript ? openTranscript() : toggle() }
      }
      if let answer = task.latestAnswer, task.state == .done {
        iconButton(copied ? "checkmark" : "doc.on.doc", help: task.followUps.isEmpty ? "Copy the answer" : "Copy the last answer") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(answer.plainText, forType: .string)
          withAnimation(.easeOut(duration: 0.15)) { copied = true }
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { withAnimation { copied = false } }
        }
      }
      if collapsible {
        // One chevron that turns over (down = collapse, up = expand).
        iconButton("chevron.down", rotation: task.collapsed ? 180 : 0,
                   help: task.collapsed ? "Show the answer" : "Collapse") { toggle() }
      }
      // (Stopping a follow-up stops just that: the answers before it stay.)
      if task.isFollowUp && !task.state.isFinished {
        iconButton("stop.fill", help: "Stop the follow-up") { AgentRunner.shared.stopFollowUp(task) }
      } else {
        iconButton("xmark", help: task.state.isFinished ? "Dismiss" : "Stop") { remove() }
      }
    }
  }

  private var titleSelectable: Bool {
    task.state.isFinished && task.state != .cancelled && !task.collapsed && !opensTranscript
  }

  private var titleBlock: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(task.prompt)
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(task.collapsed ? 1 : 3)
      TimelineView(.periodic(from: .now, by: 1)) { _ in
        Text(subtitle).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func toggle() {
    withAnimation(Self.spring) {
      if collapsible { task.collapsed.toggle() } else if task.state == .running { task.showsSteps.toggle() }
    }
  }

  private func iconButton(_ symbol: String, rotation: Double = 0, help: String,
                          action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 10, weight: .bold))
        .rotationEffect(.degrees(rotation))
        .frame(width: 20, height: 20)
        .background(Circle().fill(Color.white.opacity(0.1)))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(.secondary)
    .help(help)
  }

  @ViewBuilder private var statusIcon: some View {
    switch task.state {
    case .queued: Image(systemName: "clock").foregroundStyle(.secondary)
    case .running: ProgressView().controlSize(.small).scaleEffect(0.8)
    // (A finished transcript is marked as speech, not as an answer.)
    case .done: Image(systemName: task.monitor != nil ? "eye.fill" : task.transcript != nil ? "waveform" : "sparkles").foregroundStyle(Color.accentColor)
    case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
    case .cancelled: Image(systemName: "stop.circle").foregroundStyle(.secondary)
    }
  }

  private var subtitle: String {
    // When it was asked (a refined transcript: when the transcript starts), then who answered and how.
    var parts = [TimeFormat.minutes.string(from: task.placed), task.agent.name]
    let toolSteps = task.steps.filter { $0.kind == .tool }.count
    if toolSteps > 0 { parts.append(toolSteps == 1 ? "1 step" : "\(toolSteps) steps") }
    if task.started != nil { parts.append(Self.clock(task.elapsed)) }
    switch task.state {
    case .queued: parts.append("Queued")
    case .cancelled: parts.append("Stopped")
    case .failed: parts.append("Failed")
    default: break
    }
    return parts.joined(separator: " · ")
  }

  static func clock(_ t: TimeInterval) -> String {
    let s = Int(t)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
  }

  /// The latest thing the agent did; click the header for all of them.
  @ViewBuilder private var progress: some View {
    if !task.showsSteps, let step = task.latestStep {
      StepTicker(step: step)
    }
  }

  private var stepLog: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 6) {
        ForEach(task.steps) { StepRow(step: $0) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .defaultScrollAnchor(.bottom)
    .frame(maxHeight: 220)
  }
}

/// A running task's latest step on one line that never changes height (longer steps end in "…"); each
/// new step slides in from below, pushing the last one up.
private struct StepTicker: View {
  let step: AgentTask.Step

  var body: some View {
    ZStack(alignment: .leading) {
      HStack(spacing: 6) {
        Image(systemName: StepRow.symbol(step.kind)).font(.system(size: 9, weight: .semibold))
          .foregroundStyle(.tertiary).frame(width: 12)
        Text(step.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "))
          .font(step.kind == .tool ? .system(size: 11, design: .monospaced) : .system(size: 12))
          .italic(step.kind == .thinking)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.tail)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .id(step.id)
      .transition(.push(from: .bottom))
    }
    .frame(height: 16)
    .clipped()
    .animation(.easeOut(duration: 0.25), value: step.id)
  }
}

private struct StepRow: View {
  let step: AgentTask.Step

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary).frame(width: 12)
      Text(step.text)
        .font(step.kind == .tool ? .system(size: 11, design: .monospaced) : .system(size: 12))
        .italic(step.kind == .thinking)
        .foregroundStyle(.secondary)
        .lineLimit(6)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var symbol: String { Self.symbol(step.kind) }

  static func symbol(_ kind: AgentTask.Step.Kind) -> String {
    switch kind {
    case .thinking: return "brain"
    case .tool: return "terminal"
    case .text: return "text.bubble"
    case .info: return "info.circle"
    }
  }
}

// MARK: - Answers

struct AgentAnswerView: View {
  let answer: AgentAnswer
  @ObservedObject var model: PlaybackModel
  /// Taller answers scroll.
  var maxHeight: CGFloat = 460
  /// False: it doesn't scroll by itself (it's in a scroll view with others: a conversation).
  var scrolls = true
  @State private var contentHeight: CGFloat = 0

  /// Blocks, with runs of moments grouped into one row of thumbnails.
  private enum Group: Identifiable {
    case block(Int, AgentAnswer.Block)
    case moments(Int, [(time: TimeInterval, region: CGRect?, caption: String?)])
    var id: Int {
      switch self {
      case .block(let i, _), .moments(let i, _): return i
      }
    }
  }

  private var groups: [Group] {
    var out: [Group] = []
    for (i, b) in answer.blocks.enumerated() {
      if case let .moment(t, r, c) = b {
        if case .moments(let start, var list)? = out.last {
          list.append((t, r, c))
          out[out.count - 1] = .moments(start, list)
        } else {
          out.append(.moments(i, [(t, r, c)]))
        }
      } else if case .text(let text) = b, case .block(let first, .text(let before))? = out.last {
        // (Text straight after text is one piece of text: a selection can then run from one into the other.)
        out[out.count - 1] = .block(first, .text(before + "\n\n" + text))
      } else {
        out.append(.block(i, b))
      }
    }
    return out
  }

  @ViewBuilder var body: some View {
    if scrolls {
      ScrollView {
        content.measuringHeight { contentHeight = $0 }
      }
      .frame(height: min(maxHeight, max(contentHeight, 1)))
    } else {
      content
    }
  }

  private var content: some View {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(groups) { g in
          switch g {
          case .block(_, let b): blockView(b)
          case .moments(_, let list):
            ScrollView(.horizontal, showsIndicators: false) {
              HStack(alignment: .top, spacing: 8) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, m in
                  MomentThumbnail(time: m.time, region: m.region, caption: m.caption, model: model,
                                  wide: list.count == 1)
                }
              }
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func blockView(_ b: AgentAnswer.Block) -> some View {
    switch b {
    case .text(let s):
      MarkdownText(source: s)
    case .bars(let title, let unit, let data):
      AnswerBarChart(title: title, unit: unit, data: data,
                     colors: data.map { ChartColors.color(for: $0, dayColors: model.dayColors) ?? Color.accentColor })
    case .pie(let title, let unit, let data):
      AnswerPieChart(title: title, unit: unit, data: data,
                     colors: data.enumerated().map { i, d in
                       ChartColors.color(for: d, dayColors: model.dayColors) ?? AnswerPieChart.palette[i % AnswerPieChart.palette.count]
                     })
    case .moment:
      EmptyView()
    case .notify(let title, let text, _):
      // What a monitor sent as a notification.
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Image(systemName: "bell.fill").font(.system(size: 11)).foregroundStyle(.yellow)
        Text([title, text].compactMap { $0 }.joined(separator: ": ")).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
      }
    case .report(let title, let text, let url):
      // A report a monitor posted: click to open it.
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Image(systemName: "doc.text.fill").font(.system(size: 11)).foregroundStyle(Color.accentColor)
        Text([title, text].compactMap { $0 }.joined(separator: ": ")).font(.system(size: 13)).underline()
          .fixedSize(horizontal: false, vertical: true)
      }
      .contentShape(Rectangle())
      .onTapGesture { ReportRow.open(url, model: model) }
      .help(url.absoluteString)
    }
  }

  static func markdown(_ s: String) -> AttributedString {
    (try? AttributedString(markdown: loneTildesEscaped(s), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(s)
  }

  /// `s` with each single "~" escaped: "~$300K to ~$1.25M" means about, not struck through (which takes "~~"). Left as
  /// is in `code`.
  static func loneTildesEscaped(_ s: String) -> String {
    guard s.contains("~") else { return s }
    let chars = Array(s)
    var out = "", inCode = false
    for (i, c) in chars.enumerated() {
      if c == "`" { inCode.toggle() }
      if c == "~", !inCode, (i == 0 || chars[i - 1] != "~" && chars[i - 1] != "\\"), i + 1 == chars.count || chars[i + 1] != "~" {
        out += "\\~"
      } else {
        out.append(c)
      }
    }
    return out
  }
}

/// An answer's Markdown: paragraphs, bullet and numbered lists (nested by indent), headings and tables, with
/// inline styling (bold, italics, `code`, links) inside each.
struct MarkdownText: View {
  let source: String
  private static let rendered: NSCache<NSString, NSAttributedString> = {
    let cache = NSCache<NSString, NSAttributedString>()
    cache.countLimit = 32
    cache.totalCostLimit = 4 << 20
    return cache
  }()

  enum Block: Equatable {
    case paragraph(String)
    case heading(String, level: Int)
    /// One list item: its marker ("•" or "3."), how deep it's nested, and its text.
    case item(marker: String, depth: Int, text: String)
    /// A table: its header's cells, each column's alignment, and its rows' cells (as many as the header's).
    case table(header: [String], alignments: [NSTextAlignment], rows: [[String]])
  }

  /// A table row's cells: "| a | b |" or "a | b" split at each "|" not escaped ("\|") or in `code`.
  static func cells(_ line: String) -> [String] {
    var t = Substring(line.trimmingCharacters(in: .whitespaces))
    if t.hasPrefix("|") { t = t.dropFirst() }
    if t.hasSuffix("|"), !t.hasSuffix("\\|") { t = t.dropLast() }
    var out: [String] = [], cell = "", inCode = false, escaped = false
    for c in t {
      if escaped { cell.append(c == "|" ? "|" : "\\\(c)"); escaped = false; continue }
      if c == "\\" { escaped = true; continue }
      if c == "`" { inCode.toggle() }
      if c == "|", !inCode { out.append(cell.trimmingCharacters(in: .whitespaces)); cell = ""; continue }
      cell.append(c)
    }
    if escaped { cell.append("\\") }
    out.append(cell.trimmingCharacters(in: .whitespaces))
    return out
  }

  /// The alignments a table's line under its header gives ("|---|:--:|--:|"), or nil if it isn't one.
  static func alignments(_ line: String) -> [NSTextAlignment]? {
    guard line.contains("-") else { return nil }
    var out: [NSTextAlignment] = []
    for c in cells(line) {
      let dashes = c.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
      guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
      out.append(c.hasPrefix(":") && c.hasSuffix(":") ? .center : c.hasSuffix(":") ? .right : .left)
    }
    return out
  }

  /// Splits Markdown into blocks: a list item per "- ", "* ", "+ " or "1. " line (continuation lines join
  /// it), headings for "#" lines, a table for a line with "|" over a line of dashes ("|---|---|") and the lines
  /// with "|" after it, paragraphs between blank lines.
  static func blocks(_ s: String) -> [Block] {
    var out: [Block] = []
    var para: [String] = []
    func endParagraph() {
      if !para.isEmpty { out.append(.paragraph(para.joined(separator: "\n"))) }
      para = []
    }
    let lines = s.components(separatedBy: "\n")
    var i = 0
    while i < lines.count {
      let raw = lines[i]
      i += 1
      if raw.contains("|"), i < lines.count, let aligns = alignments(lines[i]) {
        let header = cells(raw)
        if header.count == aligns.count {
          endParagraph()
          i += 1
          var rows: [[String]] = []
          while i < lines.count, lines[i].contains("|"), !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
            // (Cut or filled out to the header's width.)
            let r = cells(lines[i])
            rows.append(Array((r + Array(repeating: "", count: max(0, header.count - r.count))).prefix(header.count)))
            i += 1
          }
          out.append(.table(header: header, alignments: aligns, rows: rows))
          continue
        }
      }
      let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.isEmpty { endParagraph(); continue }
      if let h = line.firstIndex(where: { $0 != "#" }), line.hasPrefix("#"), line[h] == " " {
        endParagraph()
        out.append(.heading(String(line[h...]).trimmingCharacters(in: .whitespaces), level: line.distance(from: line.startIndex, to: h)))
        continue
      }
      if let first = line.first, "-*+•".contains(first), line.dropFirst().first == " " {
        endParagraph()
        out.append(.item(marker: "•", depth: indent / 2, text: String(line.dropFirst(2))))
        continue
      }
      let digits = line.prefix { $0.isNumber }
      if !digits.isEmpty, digits.count <= 3, line.dropFirst(digits.count).hasPrefix(". ") || line.dropFirst(digits.count).hasPrefix(") ") {
        endParagraph()
        out.append(.item(marker: "\(digits).", depth: indent / 2, text: String(line.dropFirst(digits.count + 2))))
        continue
      }
      // A line indented under a list item continues it.
      if para.isEmpty, indent >= 2, case .item(let m, let d, let t)? = out.last {
        out[out.count - 1] = .item(marker: m, depth: d, text: t + " " + line)
        continue
      }
      para.append(line)
    }
    endParagraph()
    return out
  }

  /// The blocks as one piece of text: a selection can then run from one paragraph or list item into the next
  /// (separate Text views each keep their own). Paragraphs are 6 points apart; a list item's marker hangs to the
  /// left of its text, 14 points further in for each level it's nested.
  static func attributed(_ source: String) -> NSAttributedString {
    if let cached = rendered.object(forKey: source as NSString) { return cached }
    let out = NSMutableAttributedString()
    let blocks = Self.blocks(source)
    func inline(_ text: String, size: CGFloat, weight: NSFont.Weight) -> NSMutableAttributedString {
      let styled = NSMutableAttributedString()
      let parsed = AgentAnswerView.markdown(text)
      for run in parsed.runs {
        let intent = run.inlinePresentationIntent ?? []
        var font = intent.contains(.code) ? NSFont.monospacedSystemFont(ofSize: size - 1, weight: weight)
          : NSFont.systemFont(ofSize: size, weight: intent.contains(.stronglyEmphasized) ? .semibold : weight)
        if intent.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
        if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if let link = run.link { attributes[.link] = link }
        // (A line break inside a paragraph stays inside it: a paragraph's spacing and indent are its whole text's.)
        let piece = String(parsed[run.range].characters).replacingOccurrences(of: "\n", with: "\u{2028}")
        styled.append(NSAttributedString(string: piece, attributes: attributes))
      }
      return styled
    }
    for (n, block) in blocks.enumerated() {
      let style = NSMutableParagraphStyle()
      style.paragraphSpacing = n == blocks.count - 1 ? 0 : 6
      // (After a table, as far below it as paragraphs are apart.)
      if n > 0, case .table = blocks[n - 1] { style.paragraphSpacingBefore = 6 }
      let piece: NSMutableAttributedString
      switch block {
      case .paragraph(let t):
        piece = inline(t, size: 13, weight: .regular)
      case .heading(let t, let level):
        piece = inline(t, size: level <= 1 ? 15 : level == 2 ? 14 : 13, weight: .semibold)
        style.paragraphSpacingBefore = max(style.paragraphSpacingBefore, n == 0 ? 0 : 2)
      case .table(let header, let aligns, let rows):
        out.append(table(header: header, alignments: aligns, rows: rows, last: n == blocks.count - 1, inline: inline))
        // (It ends with its last cell's line break, unless it's last: the next block starts after it.)
        continue
      case .item(let marker, let depth, let t):
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let width = max(10, ceil((marker as NSString).size(withAttributes: [.font: font]).width))
        let left = CGFloat(depth) * 14
        // The marker ends at a right-aligned stop and the text begins at the next, where its other lines begin too.
        style.tabStops = [NSTextTab(textAlignment: .right, location: left + width), NSTextTab(textAlignment: .left, location: left + width + 6)]
        style.headIndent = left + width + 6
        piece = NSMutableAttributedString(string: "\t" + marker + "\t", attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
        piece.append(inline(t, size: 13, weight: .regular))
      }
      piece.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: piece.length))
      out.append(piece)
      if n < blocks.count - 1 {
        let attrs = piece.length > 0 ? piece.attributes(at: piece.length - 1, effectiveRange: nil) : [.paragraphStyle: style]
        out.append(NSAttributedString(string: "\n", attributes: attrs))
      }
    }
    let result = NSAttributedString(attributedString: out)
    rendered.setObject(result, forKey: source as NSString, cost: source.utf16.count * 2 + result.length * 32)
    return result
  }

  /// A table, as text in a grid of cells with lines between them; the header's bold on a shaded row. Each cell is a
  /// paragraph ending in a line break (but the last if the table is the last of the text).
  private static func table(header: [String], alignments: [NSTextAlignment], rows: [[String]], last: Bool,
                            inline: (String, CGFloat, NSFont.Weight) -> NSMutableAttributedString) -> NSAttributedString {
    let table = NSTextTable()
    table.numberOfColumns = header.count
    table.collapsesBorders = true
    table.hidesEmptyCells = false
    table.setContentWidth(100, type: .percentageValueType)
    let out = NSMutableAttributedString()
    let all = [header] + rows
    for (r, row) in all.enumerated() {
      for (c, text) in row.enumerated() {
        let block = NSTextTableBlock(table: table, startingRow: r, rowSpan: 1, startingColumn: c, columnSpan: 1)
        block.setWidth(0.5, type: .absoluteValueType, for: .border)
        block.setBorderColor(NSColor.separatorColor)
        block.setWidth(3, type: .absoluteValueType, for: .padding, edge: .minY)
        block.setWidth(3, type: .absoluteValueType, for: .padding, edge: .maxY)
        block.setWidth(6, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(6, type: .absoluteValueType, for: .padding, edge: .maxX)
        if r == 0 { block.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06) }
        let style = NSMutableParagraphStyle()
        style.textBlocks = [block]
        style.alignment = alignments[c]
        let cell = inline(text, 12, r == 0 ? .semibold : .regular)
        if !(last && r == all.count - 1 && c == row.count - 1) {
          cell.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        }
        cell.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: cell.length))
        out.append(cell)
      }
    }
    return out
  }

  var body: some View {
    SelectableText(text: Self.attributed(source))
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Styled text in a text view that isn't edited or scrolled: all of it can be selected at once, links can be
/// clicked, and it's as tall as its text at the width it's given.
struct SelectableText: NSViewRepresentable {
  let text: NSAttributedString
  /// Given: text can have links of the scheme `rowScheme` (a row that's clicked, not somewhere to go), which keep
  /// their own colour, and this is called with what follows the scheme.
  var onRow: ((String) -> Void)? = nil
  static let rowScheme = "opticon-row"

  func makeNSView(context: Context) -> NSTextView {
    let view = NSTextView(usingTextLayoutManager: false)
    view.isEditable = false
    view.isSelectable = true
    view.drawsBackground = false
    view.textContainerInset = .zero
    view.textContainer?.lineFragmentPadding = 0
    view.textContainer?.widthTracksTextView = true
    view.isVerticallyResizable = false
    view.isHorizontallyResizable = false
    view.linkTextAttributes = onRow == nil ? [.foregroundColor: NSColor.linkColor, .cursor: NSCursor.pointingHand] : [.cursor: NSCursor.pointingHand]
    view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    view.textStorage?.setAttributedString(text)
    view.delegate = context.coordinator
    context.coordinator.openURL = context.environment.openURL
    context.coordinator.onRow = onRow
    return view
  }

  func updateNSView(_ view: NSTextView, context: Context) {
    // (The very text it was given last: nothing to do, and nothing to compare, which for a long record is slow.)
    if context.coordinator.shown !== text {
      if !view.attributedString().isEqual(to: text) { view.textStorage?.setAttributedString(text) }
      context.coordinator.shown = text
    }
    context.coordinator.onRow = onRow
    context.coordinator.openURL = context.environment.openURL
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  /// A link clicked goes where SwiftUI's would (Playback's handler: a moment here; anything else in its app, Playback
  /// out of the way), not straight to the system.
  final class Coordinator: NSObject, NSTextViewDelegate {
    var openURL: OpenURLAction?
    /// The text last given to the view.
    var shown: NSAttributedString?
    var onRow: ((String) -> Void)?
    /// The text last measured, at what width, and how tall it was.
    var sized: (text: NSAttributedString, width: CGFloat, height: CGFloat)?
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
      guard let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) else { return false }
      if url.scheme == SelectableText.rowScheme, let onRow {
        let row = String(url.absoluteString.dropFirst(SelectableText.rowScheme.count + 1))
        MainActor.assumeIsolated { onRow(row) }
        return true
      }
      guard let openURL else { return false }
      MainActor.assumeIsolated { openURL(url) }
      return true
    }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
    guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
    // Asked several times for each layout: the same text at the same width is as tall as it was.
    let c = context.coordinator
    if let sized = c.sized, sized.text === text, sized.width == width { return CGSize(width: width, height: sized.height) }
    let height = Self.height(of: text, width: width)
    c.sized = (text, width, height)
    return CGSize(width: width, height: height)
  }

  /// How tall the text is at a width, as the view lays it out. (Laid out by a layout manager of its own:
  /// `boundingRect(with:)` took half a second for a daemon's record of 65,000 characters, this 60 ms.)
  static func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
    let storage = NSTextStorage(attributedString: text), layout = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    layout.addTextContainer(container)
    storage.addLayoutManager(layout)
    layout.ensureLayout(for: container)
    return ceil(layout.usedRect(for: container).height)
  }
}

/// A frame (or a region of one) from the answer; click to go there in Playback.
private struct MomentThumbnail: View {
  let time: TimeInterval
  let region: CGRect?
  let caption: String?
  @ObservedObject var model: PlaybackModel
  /// The only one in its row: use the card's width.
  let wide: Bool
  @State private var image: CGImage?
  @State private var loaded = false
  @State private var hovered = false

  private static let timeFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MMM d, h:mm:ss a"
    return f
  }()
  private static let yearTimeFormat = TimeFormat.formatter("MMM d, yyyy, h:mm:ss a")

  private var width: CGFloat { wide ? AgentTasksColumn.width - 24 : 168 }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      ZStack {
        RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))
        if let image {
          Image(decorative: image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        } else if loaded {
          Image(systemName: "photo").foregroundStyle(.tertiary)
        } else {
          ProgressView().controlSize(.small)
        }
      }
      .frame(width: width, height: thumbHeight)
      .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(hovered ? 0.9 : 0), lineWidth: 2))
      HStack(spacing: 4) {
        Image(systemName: region == nil ? "clock" : "crop").font(.system(size: 9))
        Text(TimeFormat.pick(Date(timeIntervalSince1970: time), Self.timeFormat, Self.yearTimeFormat))
      }
      .font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
      if let caption, !caption.isEmpty {
        Text(caption).font(.system(size: 11)).lineLimit(3).frame(width: width, alignment: .leading)
      }
    }
    .frame(width: width, alignment: .leading)
    .contentShape(Rectangle())
    .onHover { hovered = $0 }
    .onTapGesture {
      model.show(moment: time, region: region)
    }
    .help(region == nil ? "Go to this moment" : "Go to this moment, with the region selected")
    .task(id: "\(time)-\(String(describing: region))") {
      image = await model.thumbnail(at: time, region: region)
      loaded = true
    }
  }

  private var thumbHeight: CGFloat {
    guard let image else { return wide ? width * 0.5 : 100 }
    let h = width * CGFloat(image.height) / CGFloat(max(1, image.width))
    return min(max(h, 40), wide ? 260 : 120)
  }
}

private struct ChartTitle: View {
  let title: String?
  let unit: String?
  var body: some View {
    if let title, !title.isEmpty {
      HStack(spacing: 4) {
        Text(title).font(.system(size: 12, weight: .semibold))
        if let unit, !unit.isEmpty { Text("(\(unit))").font(.system(size: 11)).foregroundStyle(.secondary) }
      }
    }
  }
}

func formatChartValue(_ v: Double, unit: String?) -> String {
  let n = v == v.rounded() && abs(v) < 1e9 ? String(Int(v)) : String(format: abs(v) < 10 ? "%.2f" : "%.1f", v)
  guard let unit, !unit.isEmpty else { return n }
  return unit.count <= 3 ? n + unit : "\(n) \(unit)"
}

private struct AnswerBarChart: View {
  let title: String?
  let unit: String?
  let data: [AgentAnswer.Datum]
  let colors: [Color]

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ChartTitle(title: title, unit: unit)
      // Label, bar, value per row (plain views: Charts' axis labels crowd a chart this narrow).
      let top = max(data.map(\.value).max() ?? 1, .ulpOfOne)
      Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
        ForEach(Array(data.enumerated()), id: \.offset) { i, d in
          GridRow {
            Text(d.label).font(.system(size: 11)).lineLimit(1).frame(maxWidth: 120, alignment: .leading)
            GeometryReader { g in
              RoundedRectangle(cornerRadius: 3)
                .fill(colors[i].gradient)
                .frame(width: max(2, g.size.width * CGFloat(max(0, d.value) / top)))
            }
            .frame(height: 12)
            Text(formatChartValue(d.value, unit: unit))
              .font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
              .gridColumnAlignment(.trailing)
          }
        }
      }
    }
  }
}

private struct AnswerPieChart: View {
  let title: String?
  let unit: String?
  let data: [AgentAnswer.Datum]
  let colors: [Color]

  private var total: Double { max(data.reduce(0) { $0 + ($1.value.isFinite ? max(0, $1.value) : 0) }, .ulpOfOne) }

  private func percent(_ value: Double) -> Int {
    guard value.isFinite, value > 0 else { return 0 }
    let pct = value / total * 100
    return pct.isFinite ? Int(pct.rounded()) : 0
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ChartTitle(title: title, unit: unit)
      HStack(alignment: .center, spacing: 14) {
        Chart(Array(data.enumerated()), id: \.offset) { i, d in
          SectorMark(angle: .value("Value", max(0, d.value)), innerRadius: .ratio(0.55), angularInset: 1.2)
            .foregroundStyle(colors[i])
            .cornerRadius(2)
        }
        .chartLegend(.hidden)
        .frame(width: 120, height: 120)
        VStack(alignment: .leading, spacing: 4) {
          ForEach(Array(data.enumerated()), id: \.offset) { i, d in
            HStack(spacing: 6) {
              Circle().fill(colors[i]).frame(width: 8, height: 8)
              Text(d.label).font(.system(size: 11)).lineLimit(1)
              Spacer(minLength: 4)
              Text("\(formatChartValue(d.value, unit: unit)) · \(percent(d.value))%")
                .font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
            }
          }
        }
      }
    }
  }

  static let palette: [Color] = [
    Color(red: 0.36, green: 0.55, blue: 0.98), Color(red: 0.98, green: 0.62, blue: 0.27),
    Color(red: 0.35, green: 0.78, blue: 0.55), Color(red: 0.91, green: 0.38, blue: 0.48),
    Color(red: 0.66, green: 0.50, blue: 0.95), Color(red: 0.30, green: 0.78, blue: 0.85),
    Color(red: 0.93, green: 0.80, blue: 0.30), Color(red: 0.62, green: 0.62, blue: 0.66),
  ]
}

/// Colors for chart bars and slices: one the agent set, else the timeline legend's color for the app or
/// site it names (or its label is), else nil (the chart's default).
enum ChartColors {
  static func color(for d: AgentAnswer.Datum, dayColors: [String: Int]) -> Color? {
    if let c = d.color.flatMap(parse) { return c }
    if let app = d.app, !app.isEmpty { return AppPalette.color(for: timelineKey(app, dayColors) ?? app, in: dayColors) }
    return timelineKey(d.label, dayColors).map { AppPalette.color(for: $0, in: dayColors) }
  }

  /// The timeline's key for a name: an app or site in the day's legend (any case), or a website host
  /// (as the timeline writes them: lowercase, no "www.").
  static func timelineKey(_ name: String, _ dayColors: [String: Int]) -> String? {
    let s = name.trimmingCharacters(in: .whitespaces)
    if dayColors[s] != nil { return s }
    if let k = dayColors.keys.first(where: { $0.caseInsensitiveCompare(s) == .orderedSame }) { return k }
    if !s.contains(" "), s.contains("."), let host = ContextInference.host(of: s) {
      return host
    }
    return nil
  }

  /// "#RRGGBB", "#RGB" (with or without "#") or a color name.
  static func parse(_ raw: String) -> Color? {
    let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    let named: [String: Color] = [
      "red": .red, "orange": .orange, "yellow": .yellow, "green": .green, "mint": .mint, "teal": .teal,
      "cyan": .cyan, "blue": .blue, "indigo": .indigo, "purple": .purple, "pink": .pink, "brown": .brown,
      "gray": .gray, "grey": .gray, "black": .black, "white": .white,
    ]
    if let c = named[s] { return c }
    var hex = s.hasPrefix("#") ? String(s.dropFirst()) : s
    if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
    guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
    return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
  }
}

// MARK: - Monitors

/// "2 Daemons" (what the UI calls monitors, after Maxwell's demon), at the far right of Playback's time row: the agent tasks that keep watching for
/// something (`AgentTask.Monitor`). A click lists them, to pause, resume or remove them; clicking one
/// opens its record (what it has reported and what its agent did).
struct MonitorsButton: View {
  @ObservedObject var model: PlaybackModel
  @ObservedObject private var runner = AgentRunner.shared
  @State private var open = false

  var body: some View {
    let monitors = runner.monitors
    let watching = monitors.filter { $0.monitor?.paused == false }.count
    Button { open.toggle() } label: {
      HStack(spacing: 4) {
        Image(systemName: watching > 0 ? "eye.fill" : "eye").font(.system(size: 10, weight: .semibold))
        Text("\(monitors.count) Daemon\(monitors.count == 1 ? "" : "s")").font(.system(size: 12).monospacedDigit())
      }
      .foregroundStyle(watching > 0 ? Color.white.opacity(0.85) : Color.secondary)
      .padding(.horizontal, 7).frame(height: 20)
      .background(Capsule().fill(Color.white.opacity(open ? 0.16 : 0.08)))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .help(monitors.isEmpty ? "Daemons are agent tasks that keep watching for something. None yet: ask an agent to tell you whenever something happens."
          : watching == monitors.count ? "Daemons: agent tasks watching for something in the background" : "\(watching) of \(monitors.count) watching; the rest are paused")
    .popover(isPresented: $open, arrowEdge: .top) {
      // (Dark like the rest of Playback, whatever the Mac's appearance. The popover itself is made dark,
      // not just given a dark background, so its arrow matches the rest of it.)
      MonitorList(runner: runner, show: { task in
        open = false
        withAnimation(.easeOut(duration: 0.2)) { model.monitorShown = task }
      }, suggest: { prompt in
        open = false
        runner.submit(prompt, agent: runner.commandLineAgent, storage: model.folder, viewing: nil)
      })
      .preferredColorScheme(.dark)
    }
  }
}

private struct MonitorList: View {
  @ObservedObject var runner: AgentRunner
  let show: (AgentTask) -> Void
  /// Asks the agent to set up a suggested daemon.
  let suggest: (String) -> Void

  /// Offered while there are no daemons: one click asks the agent to set it up.
  static let suggestions: [(title: String, caption: String, symbol: String, prompt: String)] = [
    ("Daily Activity Report", "Each morning, a report of what you did the day before", "doc.text.magnifyingglass",
     "Every morning, create a detailed daily report of what I did the previous day."),
    ("Daily Follow-up Report", "Each evening, what you said you'd do in meetings and messages left unanswered",
     "checklist",
     "Every evening, create a report of my follow-ups from that day: things I or others said would be done in "
       + "meetings (from the captions), and text messages I read but didn't reply to (Messages, Slack, WhatsApp and "
       + "the like, from what was on screen). For each, who it's with, what's owed, and a link to the moment."),
    ("Auto-Summarize Meetings", "After each meeting, a clean transcript with names and a summary",
     "captions.bubble",
     "Whenever a meeting or call ends (its captions pause for a few minutes, or the call window closes), refine its "
       + "transcript with opticon-refine, so it gets cleaned-up text, named speakers, a title and a summary. Only "
       + "meetings with people (calls, not videos), each once, and none I've already refined. A meeting the refinement "
       + "found to be a video, lecture or podcast (`meetings.kind`) isn't refined again."),
  ]

  var body: some View {
    let monitors = runner.monitors
    VStack(alignment: .leading, spacing: 10) {
      Text("Daemons").font(.headline)
      if monitors.isEmpty {
        ForEach(Self.suggestions, id: \.title) { s in
          SuggestedDaemonRow(title: s.title, caption: s.caption, symbol: s.symbol, disabled: runner.commandLineAgent == nil) { suggest(s.prompt) }
        }
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 8) {
            ForEach(monitors) { task in
              MonitorRow(task: task, runner: runner) { show(task) }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            }
          }
        }
        .frame(maxHeight: 420)
      }
    }
    .padding(14)
    .frame(width: 400, alignment: .leading)
  }
}

/// A daemon offered while there are none, as a row like a daemon's: a click asks the agent to set it up.
private struct SuggestedDaemonRow: View {
  let title: String
  let caption: String
  let symbol: String
  let disabled: Bool
  let action: () -> Void
  @State private var hovered = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        // (White, not the accent: blue is too dark on the popover's translucent gray.)
        Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.85)).frame(width: 18)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.system(size: 13, weight: .semibold))
          Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        Spacer(minLength: 4)
        Image(systemName: "plus.circle.fill").font(.system(size: 14))
          .foregroundStyle(Color.white.opacity(hovered && !disabled ? 1 : 0.8))
      }
      .padding(.horizontal, 10).padding(.vertical, 9)
      .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hovered ? 0.12 : 0.06)))
      .contentShape(RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .onHover { hovered = $0 }
    .help(disabled ? "Needs Claude Code or Codex (Settings › Agents)" : "Ask the agent to set this daemon up")
  }
}

/// A monitor, as it's listed (in the Monitors list, and among the agent tasks by the search bar): what
/// it watches for, how it's doing, and buttons to pause or resume and to remove it. A click anywhere
/// else on it opens its record.
extension View {
  /// Asks before a daemon is removed: its check stops for good, and its script and state go with it.
  func confirmRemoving(_ task: AgentTask, isPresented: Binding<Bool>, remove: @escaping () -> Void) -> some View {
    confirmationDialog("Remove “\(task.monitor?.title ?? task.prompt)”?", isPresented: isPresented) {
      Button("Remove Daemon", role: .destructive, action: remove)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("It stops watching, and its check script and what it has kept are deleted. This can't be undone.")
    }
  }
}

struct MonitorRow: View {
  @ObservedObject var task: AgentTask
  let runner: AgentRunner
  let open: () -> Void
  @State private var hovered = false
  @State private var confirmingRemove = false

  var body: some View {
    let m = task.monitor
    let paused = m?.paused ?? true
    let busy = task.state == .running || task.state == .queued
    HStack(alignment: .top, spacing: 8) {
      Image(systemName: paused ? "eye.slash" : "eye.fill").font(.system(size: 12))
        .foregroundStyle(busy ? Color.accentColor : paused ? Color.gray : Color.green)
        .frame(width: 18).padding(.top, 2)
      VStack(alignment: .leading, spacing: 2) {
        Text(m?.title ?? task.prompt).font(.system(size: 13, weight: .semibold)).lineLimit(2)
        Text(Self.status(task)).font(.system(size: 11)).foregroundStyle(m?.problem == nil ? Color.secondary : Color.orange)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 4)
      Self.button(paused ? "play.fill" : "pause.fill", paused ? "Resume watching" : "Pause (the check stops running)") {
        runner.setPaused(!paused, monitor: task)
      }
      Self.button("trash", "Remove this daemon") { confirmingRemove = true }
    }
    .confirmRemoving(task, isPresented: $confirmingRemove) { runner.remove(task) }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hovered ? 0.06 : 0)))
    .contentShape(Rectangle())
    .onHover { hovered = $0 }
    .onTapGesture(perform: open)
    .help("Show what it has reported and done")
  }

  static func button(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 22)
        // (White on Playback's dark cards; dark in a light window, the report viewer's.)
        .background(Circle().fill(Color.primary.opacity(0.1))).contentShape(Circle())
    }
    .buttonStyle(.plain).foregroundStyle(.secondary).help(help)
  }

  static func status(_ task: AgentTask) -> String {
    guard let m = task.monitor else { return "" }
    if task.state == .running { return "\(task.agent.name) is looking at what it reported…" }
    if task.state == .queued { return "Waiting to wake \(task.agent.name)" }
    if m.paused { return m.problem ?? "Paused" }
    var parts = ["Checks every \(every(m.interval))"]
    if let last = m.lastCheck { parts.append("checked \(ago(Date().timeIntervalSince1970 - last))") }
    let notified = m.notified ?? 0
    if notified > 0 { parts.append("notified you \(notified) time\(notified == 1 ? "" : "s")") }
    if m.wakes > 0 { parts.append("woke \(task.agent.name) \(m.wakes) time\(m.wakes == 1 ? "" : "s")") }
    if notified == 0 && m.wakes == 0 { parts.append("nothing to report yet") }
    return parts.joined(separator: " · ")
  }

  private static func every(_ seconds: TimeInterval) -> String {
    let minutes = Int((seconds / 60).rounded())
    return minutes <= 1 ? "minute" : minutes < 120 ? "\(minutes) minutes" : "\(minutes / 60) hours"
  }

  private static func ago(_ seconds: TimeInterval) -> String {
    seconds < 90 ? "just now" : seconds < 5400 ? "\(Int(seconds / 60)) min ago" : "\(Int(seconds / 3600)) h ago"
  }
}

/// A report a monitor posted, among the agent tasks in Playback on the day it was posted: its title, a line
/// about it, and where it leads. A click opens it; the X dismisses it for good.
struct ReportRow: View {
  @ObservedObject var task: AgentTask
  let url: URL
  @ObservedObject var model: PlaybackModel
  let remove: () -> Void
  @State private var hovered = false

  private static let time = TimeFormat.minutes

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Image(systemName: url.scheme == "opticon" ? "clock.arrow.circlepath" : url.isFileURL ? "doc.text.fill" : "safari.fill")
        .font(.system(size: 12)).foregroundStyle(Color.accentColor).frame(width: 18).padding(.top, 2)
      VStack(alignment: .leading, spacing: 2) {
        Text(task.prompt).font(.system(size: 13, weight: .semibold)).lineLimit(2)
        Text("\(Self.time.string(from: task.asked)) · \(Self.place(url))").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 4)
      // A daemon's report: to the daemon that made it (its script, what it's reported, pausing it).
      if let daemon = AgentRunner.shared.daemon(of: task) {
        Button {
          withAnimation(.easeOut(duration: 0.2)) { model.monitorShown = daemon }
        } label: {
          Image(systemName: "gearshape.fill").font(.system(size: 10, weight: .bold)).frame(width: 20, height: 20)
            .background(Circle().fill(Color.white.opacity(0.1))).contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).help("Open the daemon that made this report: \(daemon.monitor?.title ?? daemon.prompt)")
      }
      Button(action: remove) {
        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 20, height: 20)
          .background(Circle().fill(Color.white.opacity(0.1))).contentShape(Circle())
      }
      .buttonStyle(.plain).foregroundStyle(.secondary).help("Dismiss this report")
    }
    .padding(10)
    .frame(width: AgentTasksColumn.width, alignment: .leading)
    .background(AgentCardBackground())
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(hovered ? 0.25 : 0.08)))
    .contentShape(Rectangle())
    .onHover { hovered = $0 }
    .onTapGesture { Self.open(url, model: model) }
    .help("Open \(url.isFileURL ? url.lastPathComponent : url.absoluteString)")
  }

  /// Where it leads, in a few words.
  static func place(_ url: URL) -> String {
    url.scheme == "opticon" ? "a moment in Playback" : url.isFileURL ? url.lastPathComponent : (url.host ?? url.absoluteString)
  }

  /// Opens what a report points at: a moment in Playback right here; a file or a web page in its app,
  /// with Playback (which covers the screen) out of the way.
  @MainActor
  static func open(_ url: URL, model: PlaybackModel) {
    if let link = OpticonLink.parse(url) {
      model.show(moment: link.time, region: link.region)
    } else if url.isFileURL, !FileManager.default.fileExists(atPath: url.path) {
      // (Its page is gone: Playback stays, rather than closing on nothing.)
      NSSound.beep()
    } else if ReportShown.views(url) {
      // A report's page: in the report viewer, a window of its own, with Playback (which covers the screen) out of
      // the way.
      model.dismiss?()
      if let open = AgentRunner.shared.openReport { open(url) } else { NSWorkspace.shared.open(url) }
    } else {
      model.dismiss?()
      NSWorkspace.shared.open(url)
    }
  }
}

/// A monitor's record, in a card over Playback (like a transcript): what its agent last said first, then
/// every event with its time: the request, what the agent did, and each run of the check.
struct MonitorRecordCard: View {
  @ObservedObject var task: AgentTask
  @ObservedObject var model: PlaybackModel
  @ObservedObject private var runner = AgentRunner.shared
  /// What the user is typing to its agent (to change what it watches for or how it behaves).
  @State private var guidance = ""
  @State private var confirmingRemove = false
  @FocusState private var typing: Bool
  /// Every check that has run, oldest first.
  @State private var checks: [MonitorLog.Entry] = []
  /// The record as it's shown: made when the daemon's steps or checks change, and which daemon it's of.
  @State private var shownRecord = NSAttributedString()
  @State private var shownFor = ""
  @State private var shownEntries: [Entry] = []
  /// The commands shown in full (their steps' IDs): the ones clicked.
  @State private var expanded: Set<String> = []

  private static let checkTime: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MMM d, h:mm:ss a"
    return f
  }()

  /// Its folder, in the storage folder Playback has open (a task restored after a relaunch doesn't know its own yet).
  private var folder: URL {
    AgentPrompt.agentsFolder(storage: model.folder).appendingPathComponent(task.id.string, isDirectory: true)
  }

  var body: some View {
    let m = task.monitor
    let paused = m?.paused ?? true
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: paused ? "eye.slash" : "eye.fill").foregroundStyle(paused ? Color.gray : Color.green).padding(.top, 2)
        VStack(alignment: .leading, spacing: 2) {
          Text(m?.title ?? task.prompt).font(.headline).lineLimit(2)
          Text(m == nil ? "No longer watching" : MonitorRow.status(task)).font(.callout)
            .foregroundStyle(m?.problem == nil ? Color.secondary : Color.orange)
        }
        Spacer()
        // Its folder (the check script, what it keeps between runs, the reports it wrote), in the Finder: Playback,
        // which covers the screen, out of the way.
        if FileManager.default.fileExists(atPath: folder.path) {
          MonitorRow.button("folder", "Open this daemon's folder in the Finder") {
            let folder = folder
            model.dismiss?()
            NSWorkspace.shared.open(folder)
          }
        }
        if m != nil {
          MonitorRow.button(paused ? "play.fill" : "pause.fill", paused ? "Resume watching" : "Pause (the check stops running)") {
            runner.setPaused(!paused, monitor: task)
          }
          MonitorRow.button("trash", "Remove this daemon") { confirmingRemove = true }
            .confirmRemoving(task, isPresented: $confirmingRemove) {
              model.monitorShown = nil
              runner.remove(task)
            }
        }
        Button { model.monitorShown = nil } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)) }
          .buttonStyle(.plain).help("Close (Esc)").padding(.top, 4)
      }
      .padding(.horizontal, 16).padding(.vertical, 12)
      Divider()
      if !task.permissionRequests.isEmpty {
        PermissionRequestsView(task: task).padding(.horizontal, 16).padding(.vertical, 12)
        Divider()
      }
      // What the agent last said, first (it stays put while the events under it scroll).
      if let answer = task.answer, !answer.blocks.isEmpty {
        AgentAnswerView(answer: answer, model: model, maxHeight: 170)
          .padding(.horizontal, 16).padding(.vertical, 12)
        Divider()
      }
      ScrollView {
        // One record, in order, each line with its time: the request, what the agent did, and every run of the check.
        // (As one piece of text, so a selection can run over as many of its lines as wanted.)
        // (Made once for each change to it, not each time this is drawn: `shownRecord`.)
        // A command is its summary until it's clicked, which shows the command (and again, hides it).
        SelectableText(text: shownRecord, onRow: { row in
          if expanded.contains(row) { expanded.remove(row) } else { expanded.insert(row) }
          shownRecord = Self.record(shownEntries, prompt: task.prompt, asked: task.asked, expanded: expanded)
        })
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 16).padding(.vertical, 12)
      }
      .defaultScrollAnchor(.bottom)
      if m != nil {
        Divider()
        guidanceField
      }
    }
    .frame(width: 640)
    .frame(maxHeight: 520)
    .fixedSize(horizontal: false, vertical: true)
    .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.12)))
    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.1)))
    .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
    // Read again after each check.
    .task(id: "\(task.id)-\(task.monitor?.lastCheck ?? 0)-\(task.steps.count)") {
      // What's known already, at once (the steps); then with the checks, read and put in order off the main thread.
      if shownFor != task.id.string {
        expanded = []
        shownEntries = Self.entries(steps: Array(task.steps.suffix(60)), checks: [])
        shownRecord = Self.record(shownEntries, prompt: task.prompt, asked: task.asked, expanded: expanded)
        shownFor = task.id.string
      }
      let folder = folder, steps = task.steps
      let (read, entries) = await Task.detached(priority: .userInitiated) { () -> ([MonitorLog.Entry], [Entry]) in
        let read = MonitorLog.read(folder: folder)
        return (read, Self.entries(steps: steps, checks: read))
      }.value
      guard !Task.isCancelled else { return }
      checks = read
      shownEntries = entries
      shownRecord = Self.record(entries, prompt: task.prompt, asked: task.asked, expanded: expanded)
    }
  }

  /// Guidance for the monitor's agent: what to watch for instead, a different limit, different wording. The
  /// session is resumed with it and the agent changes the script.
  private var guidanceField: some View {
    let busy = task.state == .running || task.state == .queued
    let unavailable = runner.available[task.agent] == nil
    // (The field grows with what's typed, up to six lines; Return sends.)
    return HStack(alignment: .bottom, spacing: 8) {
      Image(systemName: "sparkles").font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 20)
      TextField(busy ? "\(task.agent.name) is working on it…" : unavailable ? "\(task.agent.name) isn't available"
                : "Tell \(task.agent.name) what to change (the limit, the wording, what to watch for)…", text: $guidance, axis: .vertical)
        .textFieldStyle(.plain).font(.system(size: 13))
        .lineLimit(1...6)
        .frame(minHeight: 20)
        .focused($typing)
        .disabled(busy || unavailable)
        .onSubmit(send)
      if busy {
        ProgressView().controlSize(.small)
      } else {
        Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)).frame(height: 20) }
          .buttonStyle(.plain)
          .foregroundStyle(guidance.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : Color.accentColor)
          .disabled(guidance.trimmingCharacters(in: .whitespaces).isEmpty || unavailable)
          .help("Send to \(task.agent.name)")
      }
    }
    .padding(.horizontal, 16).padding(.vertical, 10)
  }

  private func send() {
    guard runner.instruct(task, guidance, storage: model.folder) else { return }
    guidance = ""
  }

  /// The record's lines: the agent's steps and the checks, by time. Steps from before times were kept
  /// come first, in their order. (A check's report is shown by the check; the step that repeats it isn't.)
  private enum Entry: Identifiable {
    /// What the user asked for, when they asked: the first event.
    case prompt
    case step(AgentTask.Step)
    case check(MonitorLog.Entry)
    /// A run of checks with nothing to report, as one line: the first's and last's times, and how many.
    case quiet(from: TimeInterval, to: TimeInterval, count: Int)
    var id: String {
      switch self {
      case .prompt: return "prompt"
      case .step(let s): return "s\(s.id)"
      case .check(let c): return "c\(c.time)"
      case .quiet(let from, _, _): return "q\(from)"
      }
    }
  }

  /// At most this many of the record's lines are shown, the latest (a daemon months old has thousands, which a text
  /// view takes seconds to lay out).
  private static let mostShown = 500

  nonisolated private static func entries(steps all: [AgentTask.Step], checks: [MonitorLog.Entry]) -> [Entry] {
    // (Asked of the checks once, not for every step.)
    let reported = checks.contains { $0.report != nil }, notified = checks.contains { $0.notified != nil }
    let posted = checks.contains { $0.reports != nil }
    let steps = all.filter { s in
      guard s.time != nil else { return true }
      if reported, AgentTask.isReportStep(s.text) { return false }
      if notified, s.text.hasPrefix("Check notified") { return false }
      if posted, s.text.hasPrefix("Check posted a report") { return false }
      return true
    }
    let untimed = steps.filter { $0.time == nil }.map(Entry.step)
    var timed: [(TimeInterval, Int, Entry)] = steps.enumerated().compactMap { i, s in s.time.map { ($0.timeIntervalSince1970, i, .step(s)) } }
    // (A check sorts just before the steps it set off at the same moment.)
    timed += checks.map { ($0.time, -1, .check($0)) }
    // Checks with nothing to report, one after another, are one line.
    var out = [Entry.prompt] + untimed
    for (_, _, entry) in timed.sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }) {
      if case .check(let c) = entry, c.report == nil, (c.notified ?? []).isEmpty, (c.reports ?? []).isEmpty, c.status == 0 {
        if case .quiet(let from, _, let count)? = out.last {
          out[out.count - 1] = .quiet(from: from, to: c.time, count: count + 1)
        } else {
          out.append(.quiet(from: c.time, to: c.time, count: 1))
        }
      } else {
        out.append(entry)
      }
    }
    return out
  }

  private static let clock: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "h:mm a"
    return f
  }()

  /// The record as text: a line an entry, each with its time, a symbol for what kind of thing it was, and what it
  /// says (which wraps under itself, clear of the time and the symbol).
  /// The whole record of a daemon's steps and checks, as it's shown (for tests: what the view makes in two parts).
  @MainActor static func recordText(steps: [AgentTask.Step], checks: [MonitorLog.Entry], prompt: String, asked: Date,
                                    expanded: Set<String> = []) -> NSAttributedString {
    record(entries(steps: steps, checks: checks), prompt: prompt, asked: asked, expanded: expanded)
  }

  /// Each symbol's picture in each colour, made once: the same ones in every record, so a record made again is
  /// equal to the one before where nothing changed (and nothing is laid out again), and a long one is quick to make.
  @MainActor private static var marks: [String: NSTextAttachment] = [:]

  /// A command's step as it's first shown: what it's for, in the agent's words (the line before the command), or
  /// for one with nothing said, the command's first line. Nil: the step is that short already.
  nonisolated static func summary(ofCommand text: String) -> String? {
    guard let first = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) else { return nil }
    let short = first.count > 110 ? String(first.prefix(110)) + "…" : first
    return short == text ? nil : short
  }

  @MainActor private static func record(_ all: [Entry], prompt: String, asked: Date, expanded: Set<String>) -> NSAttributedString {
    let earlier = max(0, all.count - mostShown), entries = all.suffix(mostShown)
    let out = NSMutableAttributedString()
    let style = NSMutableParagraphStyle()
    style.tabStops = [NSTextTab(textAlignment: .left, location: 125), NSTextTab(textAlignment: .left, location: 146)]
    style.headIndent = 146
    style.paragraphSpacing = 4
    func line(_ time: Date?, _ symbol: String, _ tint: NSColor, _ text: String, font: NSFont = .systemFont(ofSize: 12), color: NSColor, row: String? = nil) {
      let clicked = row.flatMap { URL(string: SelectableText.rowScheme + ":" + $0) }
      if out.length > 0 { out.append(NSAttributedString(string: "\n")) }
      let row = NSMutableAttributedString(string: (time.map(Self.checkTime.string(from:)) ?? "") + "\t",
                                          attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: NSColor.white.withAlphaComponent(0.4)])
      let key = "\(symbol)|\(tint)"
      if marks[key] == nil, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .regular).applying(.init(paletteColors: [tint]))) {
        let mark = NSTextAttachment()
        mark.image = image
        marks[key] = mark
      }
      if let mark = marks[key] { row.append(NSAttributedString(attachment: mark)) }
      // (A line break inside an entry stays inside its paragraph, which is what's indented.)
      row.append(NSAttributedString(string: "\t" + text.replacingOccurrences(of: "\n", with: "\u{2028}"), attributes: [.font: font, .foregroundColor: color]))
      row.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: row.length))
      if let clicked { row.addAttribute(.link, value: clicked, range: NSRange(location: 0, length: row.length)) }
      out.append(row)
    }
    let white = { (a: CGFloat) in NSColor.white.withAlphaComponent(a) }
    if earlier > 0 {
      // (The request first all the same, then how much was left out.)
      line(asked, "person.fill", white(0.6), prompt, font: .systemFont(ofSize: 12, weight: .medium), color: white(0.95))
      line(nil, "ellipsis", white(0.3), "\(earlier.formatted()) earlier events not shown", color: white(0.45))
    }
    for entry in entries {
      switch entry {
      case .prompt:
        // The request that set the task going, and when it was made.
        line(asked, "person.fill", white(0.6), prompt, font: .systemFont(ofSize: 12, weight: .medium), color: white(0.95))
      case .step(let step):
        // One thing the agent did. A command is the summary of it; clicked, the command itself (its first forty
        // lines), under the summary.
        let report = AgentTask.isReportStep(step.text)
        var text = step.text, row: String?, mono = false
        if step.kind == .tool, let summary = summary(ofCommand: text) {
          row = step.id.uuidString
          if expanded.contains(step.id.uuidString) {
            let lines = text.components(separatedBy: "\n")
            if lines.count > 40 { text = lines.prefix(40).joined(separator: "\n") + "\n…" }
            if text.count > 4_000 { text = String(text.prefix(4_000)) + "…" }
            mono = true
          } else {
            text = summary
          }
        }
        line(step.time, report ? "bell.fill" : step.kind == .tool ? (row == nil ? "terminal" : mono ? "chevron.down" : "chevron.right")
             : step.kind == .thinking ? "brain" : step.kind == .text ? "text.bubble" : "info.circle",
             report ? .systemYellow : white(0.4), text,
             font: mono ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 12),
             color: report ? NSColor.systemYellow.withAlphaComponent(0.95) : step.kind == .thinking ? white(0.5) : white(0.8), row: row)
      case .check(let check):
        // One run of the check script: quiet, or what it reported (which woke the agent), or how it failed.
        let notified = (check.notified ?? []).map { "Check notified you: " + $0 } + (check.reports ?? []).map { "Check posted a report: " + $0 }
        let quiet = check.report == nil && notified.isEmpty
        line(Date(timeIntervalSince1970: check.time), quiet ? "checkmark.circle" : check.status != 0 ? "exclamationmark.triangle.fill" : "bell.fill",
             quiet ? white(0.3) : check.status == 0 ? .systemYellow : .systemOrange,
             quiet ? "Check: nothing to report" : (notified + (check.report.map { ["Check reported: " + $0] } ?? [])).joined(separator: "\n"),
             color: quiet ? white(0.45) : check.status == 0 ? NSColor.systemYellow.withAlphaComponent(0.95) : .systemOrange)
      case .quiet(let from, let to, let count):
        // "Nothing to report" for a run of quiet checks: from when to when, and how many there were.
        let a = Date(timeIntervalSince1970: from), b = Date(timeIntervalSince1970: to)
        line(a, "checkmark.circle", white(0.3),
             count == 1 ? "Check: nothing to report"
             : "\(count) checks until \(Calendar.current.isDate(a, inSameDayAs: b) ? Self.clock.string(from: b) : Self.checkTime.string(from: b)): nothing to report",
             color: white(0.45))
      }
    }
    return out
  }
}

/// Behind an agent task's card: blurred like the rest of Playback's chrome, but darkened, so its light
/// text reads whatever is on the frame behind it (over a white page the blur alone is a pale gray).
struct AgentCardBackground: View {
  var body: some View {
    RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial)
      .overlay(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55)))
  }
}

/// What an agent is waiting for the user to allow (Settings › Agents › Ask me), each with its buttons: once, for the
/// rest of the task, or no. A daemon's are only for good or no (nobody is there to ask each time it runs).
struct PermissionRequestsView: View {
  @ObservedObject var task: AgentTask

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(task.permissionRequests) { r in
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 6) {
            Image(systemName: "hand.raised.fill").font(.system(size: 11)).foregroundStyle(.yellow)
            Text("\(task.agent.shortName) asks to: \(r.title)").font(.system(size: 12, weight: .semibold)).lineLimit(2)
          }
          if !r.detail.isEmpty {
            ScrollView {
              Text(r.detail).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 90).fixedSize(horizontal: false, vertical: true)
            .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.3)))
          }
          if let reason = r.reason, !reason.isEmpty {
            Text(reason).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3)
          }
          HStack(spacing: 6) {
            if task.monitor != nil {
              button("Allow for this daemon", prominent: true) { task.answer(r.id, .always) }
            } else {
              button("Allow once", prominent: true) { task.answer(r.id, .once) }
              button("Allow for this task") { task.answer(r.id, .always) }
            }
            Spacer(minLength: 0)
            button("Deny") { task.answer(r.id, .deny) }
          }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.yellow.opacity(0.35)))
      }
    }
  }

  private func button(_ title: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 11, weight: .medium)).padding(.horizontal, 8).frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 5).fill(prominent ? Color.accentColor.opacity(0.7) : Color.white.opacity(0.12)))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
