import AppKit
import TinySAKit

/// The analyzer's four traces from the title bar: a button for each (Trace 1 to Trace 4, with the trace's colour), its
/// menu turning the trace off or showing it live or as one of the analyzer's calculations; Reset Traces puts the four
/// as tinySA Screen expects them (Trace 1 live, Trace 2 in Max Decay, Traces 3 and 4 off). The same in View › Traces
/// and in the title bar's overflow menu. What they are is read from the analyzer over USB (`AnalyzerTraces.read`): as
/// it's found, after its own menu was open (TRACE may have been used there), as a Trace menu opens, and after a
/// program's commands that may have changed them in a way not followed from the commands.
@MainActor
final class TraceController: NSObject, NSMenuDelegate {
  /// A trace's menu: in the title bar, the overflow menu, or View › Traces.
  private final class TraceMenu: NSMenu {
    var trace = 1
  }

  /// A menu item's choice: the trace off (nil), or shown so.
  private struct Choice {
    var trace: Int
    var mode: AnalyzerTraces.Mode?
  }

  private let session: Session
  private let view: ScreenView
  /// The four buttons, Trace 1 first.
  private var buttons: [ToolbarButton] = []
  private var traceMenus: [TraceMenu] = []
  /// View › Traces, and the overflow menu's Traces: each trace's menu, and Reset Traces.
  private var listMenus: [NSMenu] = []

  /// The traces as last read or followed from the commands sent since; nil while not known.
  private(set) var state: AnalyzerTraces.State? {
    didSet {
      guard state != oldValue else { return }
      refresh()
      onChange?(state)
    }
  }
  private var reading = false
  /// When the latest read came back.
  private var readAt = Date.distantPast
  /// A read asked for while one couldn't be made (a program holding the analyzer) or while one was on its way.
  private var readWanted = false

  var status = Status(source: "", note: nil, controllable: false) {
    didSet {
      guard status != oldValue else { return }
      if !available {
        state = nil
        readWanted = true  // read again once it's there
      } else if state == nil || readWanted {
        read()
      }
      refresh()
    }
  }
  /// Why the traces can't be changed now though the analyzer is there: a program holds it.
  var locked: () -> String? = { nil }
  /// The trace the analyzer's own markers hold their peaks on, left as it is while they do (trace 3), or nil.
  var keptTrace: () -> Int? = { nil }
  /// The traces as read or changed (nil: not known): the window's peaks follow trace 1.
  var onChange: ((AnalyzerTraces.State?) -> Void)?
  /// The traces as read from the analyzer, each time: for the question asked once.
  var onRead: ((AnalyzerTraces.State) -> Void)?

  /// Why the window's peaks wait, while trace 1 is known not to be live: off, or on in another mode (on, its mode not
  /// read, isn't counted). Nil while it's live.
  static func peaksPausedNote(_ trace: AnalyzerTraces.Trace) -> String? {
    let now: String
    if !trace.on {
      now = "it's off"
    } else if let mode = trace.mode, mode != .live {
      now = "it's in \(mode.name)"
    } else {
      return nil
    }
    return "Peaks paused: they follow Trace 1 (yellow) live, and \(now) on the tinySA."
  }

  /// The traces' colours, as the analyzer draws them: yellow, green, magenta, red.
  static let colours: [NSColor] = [(255, 255, 0), (64, 255, 64), (255, 0, 255), (255, 64, 64)].map {
    NSColor(srgbRed: CGFloat($0.0) / 255, green: CGFloat($0.1) / 255, blue: CGFloat($0.2) / 255, alpha: 1)
  }
  static let colourNames = ["yellow", "green", "magenta", "red"]

  init(session: Session, view: ScreenView, menuBarMenu: NSMenu?) {
    self.session = session
    self.view = view
    super.init()
    for n in 1...AnalyzerTraces.count {
      let button = ToolbarButton()
      button.title = "Trace \(n)"
      button.bezelStyle = .texturedRounded
      button.imagePosition = .imageLeading
      button.imageHugsTitle = true
      button.font = .systemFont(ofSize: ToolbarLook.textSize)
      button.menuOnPress = makeTraceMenu(n)
      button.target = self
      button.action = #selector(showMenu(_:))
      button.setAccessibilityLabel("Trace \(n)")
      button.setAccessibilityRole(.popUpButton)
      buttons.append(button)
    }
    listMenus = [menuBarMenu, NSMenu(title: "Traces")].compactMap { $0 }
    for menu in listMenus { fillList(menu) }
    refresh()
  }

  /// The title bar's four buttons, side by side, a little apart: one row, however often the toolbar asks for it.
  func makeView() -> NSView { row }
  private lazy var row: NSView = {
    let stack = NSStackView(views: buttons.map { OutlinedToolbarItem($0) })
    stack.orientation = .horizontal
    stack.spacing = 6
    return stack
  }()

  /// The title bar's overflow menu's Traces, when the window is too narrow for the buttons.
  var overflowMenu: NSMenu { listMenus[listMenus.count - 1] }

  /// The traces can be read and set from here: a tinySA Ultra, live over USB (not a feeder's pictures).
  var available: Bool {
    status.tunable && status.feeder == nil && status.note == nil && status.instrument != .nanoVNA
  }

  /// Why the traces can't be set now, or nil.
  private var unavailableReason: String? {
    if available { return locked() }
    if let feeder = status.feeder { return "\(feeder) has the tinySA: set its traces there" }
    if status.controllable { return "Traces need a tinySA Ultra" }
    return "Traces need the tinySA on USB here"
  }

  // MARK: Reading

  /// The traces read from the analyzer: now, or once it can be (a program holding it, a read on its way).
  func read() {
    guard available, locked() == nil, !reading else {
      readWanted = true
      return
    }
    reading = true
    readWanted = false
    session.send(AnalyzerTraces.read) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        self.reading = false
        if case .success(let replies) = result, self.available, let state = AnalyzerTraces.state(from: replies) {
          self.readAt = Date()
          self.state = state
          self.onRead?(state)
        }
        if self.readWanted { self.read() }
      }
    }
  }

  /// The analyzer's own menu closed: TRACE may have been used there.
  func analyzerMenuClosed() {
    read()
  }

  /// A program stopped holding the analyzer: a read it kept waiting is made.
  func lockChanged() {
    if readWanted, locked() == nil { read() }
    refresh()
  }

  /// Commands that went to the analyzer (the app's own, or a program's): the traces followed from them, or read again
  /// when they changed them another way.
  func followed(_ commands: [String]) {
    guard commands.contains(where: AnalyzerTraces.mayChange) else { return }
    guard let state, let after = AnalyzerTraces.applying(commands, to: state) else { return read() }
    self.state = after
  }

  // MARK: Setting

  /// Trace 1 live: the window's note's button while the peaks wait for it.
  func makeTraceOneLive() {
    send(AnalyzerTraces.traceOneLive)
  }

  /// The four as tinySA Screen expects them; trace 3 left as it is while the analyzer's markers hold their peaks on
  /// it. Only what differs is sent (a decay already running isn't started over).
  @objc func resetTraces(_ sender: Any?) {
    send(AnalyzerTraces.setUp(from: state, keeping: keptTrace()))
  }

  @objc private func choose(_ sender: NSMenuItem) {
    guard let choice = sender.representedObject as? Choice else { return }
    if choice.trace == keptTrace() {
      return view.flash("The tinySA's own markers hold their peaks on Trace \(choice.trace): the Peaks menu turns them off")
    }
    send(choice.mode.map { AnalyzerTraces.show(choice.trace, $0) } ?? AnalyzerTraces.off(choice.trace))
  }

  private func send(_ commands: [String]) {
    if let reason = unavailableReason { return view.flash(reason) }
    guard !commands.isEmpty else { return }
    session.send(commands) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        switch result {
        case .success(let replies):
          let refused = zip(commands, replies).lazy.compactMap { AnalyzerConsole.refusal($1, to: $0) }.first
          if let refused {
            self.view.flash("The tinySA's traces weren't all changed: \(refused.reason)")
            self.read()
          } else {
            self.followed(commands)
          }
        case .failure(let error):
          self.view.flash("The tinySA's traces couldn't be changed: \(error)")
          self.read()
        }
      }
    }
  }

  // MARK: Menus and buttons

  @objc private func showMenu(_ sender: ToolbarButton) {
    sender.showMenu()
  }

  private func makeTraceMenu(_ n: Int) -> TraceMenu {
    let menu = TraceMenu(title: "Trace \(n)")
    menu.trace = n
    menu.delegate = self
    menu.autoenablesItems = false
    // Why it can't be set, or that the markers hold it: shown only then.
    let note = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    note.isEnabled = false
    menu.addItem(note)
    menu.addItem(.separator())
    menu.addItem(choiceItem("Off", Choice(trace: n, mode: nil)))
    menu.addItem(.separator())
    for mode in AnalyzerTraces.Mode.offered { menu.addItem(choiceItem(mode.name, Choice(trace: n, mode: mode))) }
    // A mode set at the analyzer that the console can't set (a table): shown, chosen, while the trace has it.
    let other = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    other.isEnabled = false
    other.isHidden = true
    menu.addItem(other)
    menu.addItem(.separator())
    let reset = NSMenuItem(title: "Reset Traces", action: #selector(resetTraces(_:)), keyEquivalent: "")
    reset.target = self
    reset.toolTip = Self.resetTip
    menu.addItem(reset)
    traceMenus.append(menu)
    return menu
  }

  private func choiceItem(_ title: String, _ choice: Choice) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
    item.target = self
    item.representedObject = choice
    if let mode = choice.mode {
      item.toolTip =
        "\(mode.name): \(mode.meaning)"
        + (mode.holds ? ". Chosen again, it starts over" : "")
        + ". On the tinySA: TRACE › CALC › \(mode.analyzerName)"
    } else {
      item.toolTip = "The trace not drawn. On the tinySA: TRACE › ENABLE"
    }
    return item
  }

  /// View › Traces, or the overflow menu's: each trace's menu, then Reset Traces.
  private func fillList(_ menu: NSMenu) {
    menu.removeAllItems()
    for n in 1...AnalyzerTraces.count {
      let holder = NSMenuItem(title: "Trace \(n)", action: nil, keyEquivalent: "")
      holder.submenu = makeTraceMenu(n)
      menu.addItem(holder)
    }
    menu.addItem(.separator())
    let reset = NSMenuItem(title: "Reset Traces", action: #selector(resetTraces(_:)), keyEquivalent: "")
    reset.target = self
    reset.toolTip = Self.resetTip
    menu.addItem(reset)
  }

  private static let resetTip =
    "Trace 1 live (yellow), Trace 2 in Max Decay (green), Traces 3 and 4 off: as tinySA Screen expects them. "
    + "Only what differs is changed"

  /// A trace's menu is opening: its choices shown as the traces were, and the traces read again (unless just read: a
  /// trace's menu opening from View › Traces, say).
  func menuWillOpen(_ menu: NSMenu) {
    if let menu = menu as? TraceMenu { update(menu) }
    if available, locked() == nil, !reading, Date().timeIntervalSince(readAt) > 2 { read() }
  }

  /// The menus and buttons as the traces are: filled now, not only as they open, so they read right to VoiceOver.
  func refresh() {
    for menu in traceMenus { update(menu) }
    for (i, button) in buttons.enumerated() { update(button, trace: i + 1) }
  }

  private func update(_ menu: TraceMenu) {
    let n = menu.trace
    let trace = state?[n]
    let reason = unavailableReason
    let kept = keptTrace() == n
    let note =
      reason
      ?? (kept ? "Holds the tinySA's own markers' peaks: the Peaks menu turns them off" : nil)
    let items = menu.items
    guard items.count >= 4 else { return }
    items[0].title = note ?? ""
    items[0].isHidden = note == nil
    items[1].isHidden = note == nil
    let settable = reason == nil && !kept
    for item in items {
      guard let choice = item.representedObject as? Choice else { continue }
      item.isEnabled = settable
      let chosen = choice.mode == nil ? trace?.on == false : (trace?.on == true && trace?.mode == choice.mode)
      item.state = chosen ? .on : .off
    }
    let other = items[items.count - 3]
    if let trace, trace.on, let mode = trace.mode, mode.command == nil {
      other.title = mode.name
      other.toolTip = "Set at the tinySA: TRACE › CALC › \(mode.analyzerName)"
      other.state = .on
      other.isHidden = false
    } else {
      other.isHidden = true
    }
    items[items.count - 1].isEnabled = reason == nil
  }

  private func update(_ button: ToolbarButton, trace n: Int) {
    let trace = state?[n]
    let on = trace?.on == true
    if button.state != (on ? .on : .off) { button.state = on ? .on : .off }
    let image = Self.glyph(n, on: on || trace == nil)
    if button.image !== image { button.image = image }
    let now = trace.map { "is \($0.description)" } ?? "hasn't been read from the tinySA yet"
    var tip = "Trace \(n) (\(Self.colourNames[n - 1])) \(now)."
    switch n {
    case 1: tip += " tinySA Screen's peaks follow it: keep it live."
    case 2: tip += " tinySA Screen suggests it in Max Decay: each peak held for a moment, then fading."
    case 3: tip += " The tinySA's own markers hold their peaks on it (Peaks › The tinySA's Own Markers)."
    default: break
    }
    tip += "\nOn the tinySA: TRACE › TRACE \(n) picks it, ENABLE turns it on or off, CALC chooses how it's drawn."
    if let reason = unavailableReason { tip += "\n\n" + reason }
    if button.toolTip != tip { button.toolTip = tip }
    button.setAccessibilityValue(trace?.description ?? "not read yet")
  }

  /// A little trace in the trace's colour, outlined so the yellow shows on a light title bar; fainter while it's off.
  private static func glyph(_ n: Int, on: Bool) -> NSImage {
    let key = n * 2 + (on ? 1 : 0)
    if let image = glyphs[key] { return image }
    let colour = colours[n - 1]
    let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
      let path = NSBezierPath()
      let points: [(CGFloat, CGFloat)] = [(1.5, 5), (5, 5.5), (7.5, 12.5), (10, 4), (12.5, 7.5), (16.5, 6.5)]
      path.move(to: NSPoint(x: points[0].0, y: points[0].1))
      for point in points.dropFirst() { path.line(to: NSPoint(x: point.0, y: point.1)) }
      path.lineCapStyle = .round
      path.lineJoinStyle = .round
      let alpha: CGFloat = on ? 1 : 0.35
      NSColor(white: 0, alpha: 0.45 * alpha).setStroke()
      path.lineWidth = 3.6
      path.stroke()
      colour.withAlphaComponent(alpha).setStroke()
      path.lineWidth = 2
      path.stroke()
      return true
    }
    image.isTemplate = false
    glyphs[key] = image
    return image
  }
  private static var glyphs: [Int: NSImage] = [:]
}
