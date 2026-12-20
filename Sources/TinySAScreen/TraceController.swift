import os
import AppKit
import TinySAKit

/// The analyzer's four traces from the title bar: a button for each (Trace 1 to Trace 4, with the trace's colour) and
/// its menu, the same in View › Traces and the title bar's overflow menu. Each menu starts with Reset tinySA Setup.
/// Trace 1 is tinySA Screen's: its menu shows how it is, kept live by the app (Make Trace 1 Live when it isn't). Trace
/// 2's menu marks Max Decay as recommended (Trace 2 holds the tinySA Markers' peaks while they're chosen, and Trace 3
/// takes Max Decay); Trace 4 is the person's. The Max Decay button shows or hides whichever trace has Max Decay
/// (`DecayButton`). What the traces are comes from the set-up keeper (`SetupKeeper`): read as the analyzer is found,
/// after its own menu closes, and as a Trace menu opens.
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

  /// Items found again by their tags, to be updated in place (also while their menu is open).
  private enum Tag {
    static let note = 101
    static let noteGap = 102
    static let other = 103
    static let makeLive = 104
    static let reset = 105
  }

  private let session: Session
  private let keeper: SetupKeeper
  private let view: ScreenView
  /// The four buttons, Trace 1 first.
  private var buttons: [ToolbarButton] = []
  private var traceMenus: [TraceMenu] = []
  /// View › Traces, and the overflow menu's Traces: each trace's menu, and Reset tinySA Setup.
  private var listMenus: [NSMenu] = []
  private var reading = false
  /// When the latest read asked here came back.
  private var readAt = Date.distantPast

  var status = Status(source: "", note: nil, controllable: false) {
    didSet {
      if status != oldValue { refresh() }
    }
  }
  /// Why the traces can't be changed now though the analyzer is there: a program holds it.
  var locked: () -> String? = { nil }
  /// The trace the analyzer's own markers hold their peaks on, left as it is while they do (Trace 2; Trace 3 before
  /// 1.7.0), or nil.
  var keptTrace: () -> Int? = { nil }
  /// Reset tinySA Setup, chosen from a menu.
  var onReset: (() -> Void)?
  /// Make Trace 1 Live, chosen from its menu.
  var onMakeTraceOneLive: (() -> Void)?
  /// Whether a read waits for now (programs' sessions at work, whose sweeps it would cut): it's made once they end.
  var deferRead: () -> Bool = { false }

  /// The title bar's Max Decay button: on while Max Decay's trace shows, its click the app's (`AppDelegate`).
  let decayButton = ToolbarButton()
  /// A click's hide (true) or show (false) on its way to the tinySA: the button shows it at once.
  var decayAsked: Bool? {
    didSet { if decayAsked != oldValue { updateDecay() } }
  }

  /// The traces' colours, as the analyzer draws them: yellow, green, magenta, red. Their dots in a light window have
  /// the colours its picture has them in (`LightPicture.traces`).
  static let colours: [NSColor] = [(255, 255, 0), (64, 255, 64), (255, 0, 255), (255, 64, 64)].map {
    NSColor(srgbRed: CGFloat($0.0) / 255, green: CGFloat($0.1) / 255, blue: CGFloat($0.2) / 255, alpha: 1)
  }
  nonisolated static let colourNames = ["yellow", "green", "magenta", "red"]

  init(session: Session, keeper: SetupKeeper, view: ScreenView, menuBarMenu: NSMenu?) {
    self.session = session
    self.keeper = keeper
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
    listMenus = [menuBarMenu, NSMenu(title: "Traces"), NSMenu(title: "Traces")].compactMap { $0 }
    for menu in listMenus { fillList(menu, dots: menu !== menuBarMenu) }
    togetherButton.title = "Traces"
    togetherButton.bezelStyle = .texturedRounded
    togetherButton.imagePosition = .imageLeading
    togetherButton.imageHugsTitle = true
    togetherButton.font = .systemFont(ofSize: ToolbarLook.textSize)
    togetherButton.menuOnPress = listMenus[listMenus.count - 1]
    togetherButton.target = self
    togetherButton.action = #selector(showMenu(_:))
    togetherButton.setAccessibilityLabel("Traces")
    togetherButton.setAccessibilityRole(.popUpButton)
    decayButton.title = "Max Decay"
    decayButton.image = Self.decayGlyph
    decayButton.bezelStyle = .texturedRounded
    decayButton.imagePosition = .imageLeading
    decayButton.imageHugsTitle = true
    decayButton.font = ToolbarLook.font
    decayButton.setButtonType(.pushOnPushOff)
    decayButton.setAccessibilityLabel("Max Decay")  // also when it shows its picture alone
    refresh()
  }

  /// The title bar's four buttons, side by side, a little apart (or the one Traces button standing for them): one row,
  /// however often the toolbar asks for it.
  func makeView() -> NSView { ToolbarLook.glass ? segments : row }
  /// In macOS 26's look: the four as segments of one control on one glass platter, each with its menu's chevron, or
  /// the one Traces button's segment in their place.
  private lazy var segments: GlassSegments = {
    togetherButton.isHidden = !together
    for button in buttons { button.isHidden = together }
    return GlassSegments(buttons + [togetherButton])
  }()
  private lazy var fourItems = buttons.map { OutlinedToolbarItem($0) }
  private lazy var row: NSStackView = {
    let stack = NSStackView(views: fourItems + [togetherItem])
    stack.orientation = .horizontal
    stack.spacing = 2
    stack.detachesHiddenViews = true
    togetherItem.isHidden = true
    return stack
  }()

  /// The title bar's overflow menu's Traces (the toolbar's own fallback, not meant to be needed).
  var overflowMenu: NSMenu { listMenus[listMenus.count - 2] }

  /// One Traces button in place of the four, when the title bar hasn't room for them: its menu has each trace's menu
  /// and Reset tinySA Setup (as View › Traces has). Never a » menu.
  var together = false {
    didSet {
      guard together != oldValue else { return }
      if ToolbarLook.glass { return show(together: together) }
      for item in row.arrangedSubviews { item.isHidden = (item === togetherItem) != together }
    }
  }

  /// The four buttons say T1 to T4, when the title bar is short of room (before they give way to one Traces button);
  /// VoiceOver still names them Trace 1 to Trace 4.
  var short = false {
    didSet {
      guard short != oldValue else { return }
      name(short: short)
    }
  }

  /// In macOS 26's look: the one Traces button's segment, or the four's.
  private func show(together: Bool) {
    togetherButton.isHidden = !together
    for button in buttons { button.isHidden = together }
  }

  private func name(short: Bool) {
    for (i, button) in buttons.enumerated() {
      let title = short ? "T\(i + 1)" : "Trace \(i + 1)"
      if button.title != title { button.title = title }
    }
  }

  /// The row's width with the four buttons (their words short or not) or the one, whatever it shows now: measured
  /// without hiding or showing a button (one with the keyboard's or VoiceOver's focus would lose it).
  func rowWidth(together wanted: Bool, short wantedShort: Bool) -> CGFloat {
    if ToolbarLook.glass {
      // The control's own width with those segments: put as asked, measured, and put back before anything is drawn.
      if wantedShort != short { name(short: wantedShort) }
      if wanted != together { show(together: wanted) }
      defer {
        if wantedShort != short { name(short: short) }
        if wanted != together { show(together: together) }
      }
      return segments.drawnWidth()
    }
    if wanted { return togetherItem.fittingSize.width }
    if wantedShort != short { name(short: wantedShort) }
    defer { if wantedShort != short { name(short: short) } }
    let widths = fourItems.map(\.fittingSize.width)
    return widths.reduce(0, +) + row.spacing * CGFloat(widths.count - 1)
  }

  /// The one button standing for the four.
  let togetherButton = ToolbarButton()
  private lazy var togetherItem = OutlinedToolbarItem(togetherButton)

  /// The traces can be read and set from here: a tinySA Ultra, live over USB (not a feeder's pictures).
  var available: Bool {
    status.tunable && status.feeder == nil && status.note == nil && status.instrument != .nanoVNA
  }

  /// The traces as last read or followed; nil while not known.
  var state: AnalyzerTraces.State? {
    #if DEBUG
      if let pictured { return pictured }
    #endif
    return available ? keeper.state.traces : nil
  }
  #if DEBUG
    /// The traces as the showcase's pictures show them (TINYSA_SCREEN_SHOWCASE_TRACES), where no analyzer is read.
    var pictured: AnalyzerTraces.State? {
      didSet { refresh() }
    }
  #endif

  /// Why the traces can't be set now, or nil.
  var unavailableReason: String? {
    if available { return locked() }
    if let feeder = status.feeder { return "\(feeder) is using the tinySA. Set traces in \(feeder)." }
    if status.controllable { return "Traces need a tinySA Ultra." }
    return "Traces need a tinySA connected by USB."
  }

  /// Why the window's peaks can't follow trace 1 now: it's off, or on in another mode (on, its mode not read, isn't
  /// counted). Nil while it's live or not known.
  /// SUBTRACT (`subtract`, the panel's "Norm.") counts too: Trace 1 shows another trace taken from it. So does FREEZE
  /// (`frozen`, seen from the pictures): Trace 1 stays as it was.
  static func traceOneProblem(_ trace: AnalyzerTraces.Trace?, subtract: Bool = false, frozen: Bool = false) -> String? {
    guard let trace else { return nil }
    if !trace.on { return "off" }
    if let mode = trace.mode, mode != .live { return "in \(mode.name)" }
    if subtract { return "showing SUBTRACT" }
    if frozen { return "frozen" }
    return nil
  }

  /// Trace 1's problem as the keeper knows it.
  var traceOneProblem: String? {
    Self.traceOneProblem(
      state?[1], subtract: available && keeper.state.panel?.subtract == true,
      frozen: available && keeper.state.traceOneFrozen == true)
  }

  /// The commands that make Trace 1 live: on, CALC OFF, not frozen, and SUBTRACT off where the panel shows it.
  var traceOneLiveCommands: [String] {
    AnalyzerTraces.traceOneLive + (keeper.state.panel?.subtract == true ? ["trace 1 subtract 2"] : [])
  }

  // MARK: Reading

  /// The set-up read from the analyzer, off the main thread; its keeper tells what changed. `why`: what asked for it,
  /// in the log.
  private static let setupLog = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "setup")

  func read(for why: String) {
    // Put off while programs' sessions work (a program's hold too): read once they've all ended.
    // Each read left out says why in the log ("setup"): one a keypad's closing asked for was never seen there
    // (bench, build 929, 2026-12-15).
    let skipped =
      !available ? "the traces not available" : reading ? "a read under way" : deferRead() ? "put off for programs"
      : locked().map { "a program holds the tinySA: \($0)" }
    if let skipped {
      Self.setupLog.notice("setup read (\(why, privacy: .public)): not read, \(skipped, privacy: .public)")
      return
    }
    reading = true
    let keeper = keeper
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      _ = keeper.read(for: why)
      DispatchQueue.main.async {
        self?.reading = false
        self?.readAt = Date()
      }
    }
  }

  // MARK: Setting

  /// Commands for the traces, the keeper following them; `then` once they went.
  func send(_ commands: [String], then: (() -> Void)? = nil) {
    if let reason = unavailableReason { return view.flash(reason) }
    guard !commands.isEmpty else { return }
    let keeper = keeper
    session.send(commands) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        switch result {
        case .success(let replies):
          if let refused = zip(commands, replies).lazy.compactMap({ AnalyzerConsole.refusal($1, to: $0) }).first {
            self.view.flash("Couldn't change all of the tinySA's traces. \(refused.reason)")
            keeper.mayHaveChanged()
            self.read(for: "a trace command refused")
          } else {
            keeper.followed(commands, ours: true)
            then?()
          }
        case .failure(let error):
          self.view.flash("Couldn't change the tinySA's traces. \(error)")
          keeper.mayHaveChanged()
        }
      }
    }
  }

  @objc private func choose(_ sender: NSMenuItem) {
    guard let choice = sender.representedObject as? Choice else { return }
    if choice.trace == keptTrace() {
      return view.flash(
        "The tinySA's markers hold their peaks on Trace \(choice.trace). To change it, turn the markers off in the "
          + "Peaks menu.")
    }
    send(choice.mode.map { AnalyzerTraces.show(choice.trace, $0) } ?? AnalyzerTraces.off(choice.trace))
  }

  @objc private func resetChosen(_ sender: Any?) { onReset?() }
  @objc private func makeLiveChosen(_ sender: Any?) { onMakeTraceOneLive?() }

  // MARK: Menus and buttons

  @objc private func showMenu(_ sender: ToolbarButton) {
    sender.showMenu()
  }

  private func makeTraceMenu(_ n: Int) -> TraceMenu {
    let menu = TraceMenu(title: "Trace \(n)")
    menu.trace = n
    menu.delegate = self
    menu.autoenablesItems = false
    let reset = NSMenuItem(title: "Reset tinySA Setup", action: #selector(resetChosen(_:)), keyEquivalent: "")
    Shortcut.reset.apply(to: reset)
    reset.target = self
    reset.tag = Tag.reset
    reset.toolTip = Self.resetTip
    menu.addItem(reset)
    menu.addItem(.separator())
    // Why it can't be set, that tinySA Screen keeps it live, or that the markers hold it: shown only then.
    let note = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    note.isEnabled = false
    note.tag = Tag.note
    menu.addItem(note)
    let gap = NSMenuItem.separator()
    gap.tag = Tag.noteGap
    menu.addItem(gap)
    menu.addItem(choiceItem("Off", Choice(trace: n, mode: nil)))
    menu.addItem(.separator())
    for mode in AnalyzerTraces.Mode.offered {
      let recommended = n == 2 && mode == .maxDecay
      menu.addItem(choiceItem(mode.name + (recommended ? " (Recommended)" : ""), Choice(trace: n, mode: mode)))
    }
    // A mode set at the analyzer that the console can't set (a table): shown, chosen, while the trace has it.
    let other = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    other.isEnabled = false
    other.isHidden = true
    other.tag = Tag.other
    menu.addItem(other)
    if n == 1 {
      let makeLive = NSMenuItem(title: "Make Trace 1 Live", action: #selector(makeLiveChosen(_:)), keyEquivalent: "")
      makeLive.target = self
      makeLive.tag = Tag.makeLive
      makeLive.toolTip = "Turns Trace 1 on with CALC OFF and unfreezes it. Peak hold follows this trace."
      makeLive.isHidden = true
      menu.addItem(makeLive)
    }
    traceMenus.append(menu)
    return menu
  }

  private func choiceItem(_ title: String, _ choice: Choice) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
    item.target = self
    item.representedObject = choice
    if let mode = choice.mode {
      item.toolTip =
        "\(mode.name): \(mode.meaning)."
        + (mode.holds ? " Choose it again to start over." : "")
        + " On the tinySA: TRACE › CALC › \(mode.analyzerName)."
    } else {
      item.toolTip = "Turns the trace off. On the tinySA: TRACE › ENABLE."
    }
    return item
  }

  /// View › Traces, or the overflow menu's: Reset tinySA Setup, then each trace's menu. In the toolbar's (`dots`), each
  /// trace that shows has a dot in the theme colour (`DotMenuItem`), so the one Traces button's menu says which show
  /// without opening each. The menu bar's stay the Mac's.
  private func fillList(_ menu: NSMenu, dots: Bool) {
    menu.removeAllItems()
    let reset = NSMenuItem(title: "Reset tinySA Setup", action: #selector(resetChosen(_:)), keyEquivalent: "")
    Shortcut.reset.apply(to: reset)
    reset.target = self
    reset.toolTip = Self.resetTip
    menu.addItem(reset)
    menu.addItem(.separator())
    for n in 1...AnalyzerTraces.count {
      let holder = dots ? DotMenuItem(title: "Trace \(n)", action: nil, keyEquivalent: "") : NSMenuItem(
        title: "Trace \(n)", action: nil, keyEquivalent: "")
      holder.tag = n
      holder.submenu = makeTraceMenu(n)
      menu.addItem(holder)
    }
  }

  static let resetTip =
    "Sets up the tinySA as in Settings › Recommended Setup, changing only what differs and always making Trace 1 "
    + "live."

  /// A trace's menu is opening: its choices shown as the traces were, and the set-up read again (unless just read: a
  /// trace's menu opening from View › Traces, say).
  func menuWillOpen(_ menu: NSMenu) {
    if let menu = menu as? TraceMenu { update(menu) }
    if Date().timeIntervalSince(readAt) > 2 { read(for: "a Trace menu opened") }
  }

  /// The menus and buttons as the traces are: filled now, not only as they open, so they read right to VoiceOver.
  func refresh() {
    for menu in traceMenus { update(menu) }
    for (i, button) in buttons.enumerated() { update(button, trace: i + 1) }
    updateDots()
    updateTogether()
    updateDecay()
  }

  // MARK: Max Decay

  /// The Max Decay button as the tinySA shows Max Decay's trace now (Trace 2, or Trace 3 while the tinySA's markers
  /// hold their peaks on Trace 2).
  var decay: DecayButton {
    let n = AnalyzerTraces.decayTrace(keeping: keptTrace())
    return DecayButton(trace: n, state: state?[n], unavailable: unavailableReason, asked: decayAsked)
  }

  /// The Max Decay button as `decay` has it: pressed in while the trace shows, dimmed where it can't be set, its
  /// tooltip naming the trace. Each set only when it changes (a tooltip set again would go from under the pointer).
  func updateDecay() {
    let decay = decay
    let state: NSControl.StateValue = decay.on ? .on : .off
    if decayButton.state != state { decayButton.state = state }
    if decayButton.isEnabled != decay.enabled { decayButton.isEnabled = decay.enabled }
    let tip = decay.tip
    if decayButton.toolTip != tip { decayButton.toolTip = tip }
    decayButton.setAccessibilityValue(decay.accessibilityValue)
  }

  /// A peak held, then fading: the Max Decay button's picture, in the toolbar's ink, as each look draws it.
  static var decayGlyph: NSImage { ToolbarLook.glass ? glassDecayGlyph : ownDecayGlyph }

  private static let ownDecayGlyph: NSImage = {
    let image = LineIcon.decay.image()
    image.accessibilityDescription = "Max Decay"
    return image
  }()

  /// In macOS 26's look, beside the system's symbols: the fall fainter as it goes.
  private static let glassDecayGlyph: NSImage = {
    let image = NSImage(size: NSSize(width: 17, height: 17), flipped: false) { _ in
      let rise = NSBezierPath()
      rise.move(to: NSPoint(x: 1, y: 2.5))
      rise.line(to: NSPoint(x: 3.5, y: 2.5))
      rise.line(to: NSPoint(x: 6.5, y: 14.5))
      rise.line(to: NSPoint(x: 8.5, y: 14.5))
      rise.lineWidth = 1.7
      rise.lineCapStyle = .round
      rise.lineJoinStyle = .round
      NSColor.black.setStroke()
      rise.stroke()
      // The fall, fainter as it goes.
      var from = NSPoint(x: 8.5, y: 14.5)
      let steps = 8
      for i in 1...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let to = NSPoint(x: 8.5 + 7.5 * t, y: 2.5 + 12 * (exp(-2.2 * t) - exp(-2.2) * t))
        let piece = NSBezierPath()
        piece.move(to: from)
        piece.line(to: to)
        piece.lineWidth = 1.7
        piece.lineCapStyle = .round
        NSColor.black.withAlphaComponent(1 - 0.7 * t).setStroke()
        piece.stroke()
        from = to
      }
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Max Decay"
    return image
  }()

  /// Each trace's item in the toolbar's Traces menus on (its dot) while the trace shows, off while it's off or not
  /// known. Set as the traces change, from the toolbar, the analyzer or a program, so an open menu follows too.
  private func updateDots() {
    for menu in listMenus {
      for case let item as DotMenuItem in menu.items {
        let state: NSControl.StateValue = self.state?[item.tag].on == true ? .on : .off
        guard item.state != state else { continue }
        item.state = state
        item.view?.needsDisplay = true
      }
    }
  }

  /// The one Traces button: Trace 1's warning when it isn't live, else the live trace and the green; each trace's
  /// state in its tooltip.
  private func updateTogether() {
    let image = traceOneProblem == nil ? Self.togetherGlyph : Self.warning
    if togetherButton.image !== image { togetherButton.image = image }
    var lines = (1...AnalyzerTraces.count).map { n in
      "Trace \(n) (\(Self.colourNames[n - 1])) "
        + ((state?[n]).map { "is \($0.description)" } ?? "hasn't been read yet")
    }
    if let problem = traceOneProblem { lines.append("Peak hold needs Trace 1 live, and it's \(problem).") }
    lines.append(
      "Shows each trace's menu and Reset tinySA Setup. Replaces the four Trace buttons when the window is "
        + "narrow.")
    if let reason = unavailableReason { lines.append(reason) }
    let tip = lines.joined(separator: "\n")
    if togetherButton.toolTip != tip { togetherButton.toolTip = tip }
    togetherButton.setAccessibilityValue(traceOneProblem.map { "Trace 1 is \($0)" } ?? "")
  }

  /// The one Traces button's picture: two traces in the toolbar's ink, or in macOS 26's look the live trace under the
  /// green, as the analyzer draws them recommended.
  private static var togetherGlyph: NSImage { ToolbarLook.glass ? glassTogetherGlyph : ownTogetherGlyph }
  private static let ownTogetherGlyph = LineIcon.traces.image()
  private static let glassTogetherGlyph: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
      for (colour, lift) in [(colours[0], CGFloat(-2.5)), (colours[1], CGFloat(2.5))] {
        let path = NSBezierPath()
        let points: [(CGFloat, CGFloat)] = [(1.5, 5), (5, 5.5), (7.5, 12.5), (10, 4), (12.5, 7.5), (16.5, 6.5)]
        path.move(to: NSPoint(x: points[0].0, y: points[0].1 + lift))
        for point in points.dropFirst() { path.line(to: NSPoint(x: point.0, y: point.1 + lift)) }
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        NSColor(white: 0, alpha: 0.45).setStroke()
        path.lineWidth = 3.2
        path.stroke()
        colour.setStroke()
        path.lineWidth = 1.8
        path.stroke()
      }
      return true
    }
    image.isTemplate = false
    return image
  }()

  private func update(_ menu: TraceMenu) {
    let n = menu.trace
    let trace = state?[n]
    let reason = unavailableReason
    let kept = keptTrace() == n
    let problem = n == 1 ? traceOneProblem : nil
    let note: String?
    if let reason {
      note = reason
    } else if kept {
      note = "Used by the tinySA's markers. Turn them off in the Peaks menu."
    } else if n == 1 {
      note = problem.map { "Trace 1 is \($0). Peak hold needs it live." }
        ?? "Kept live for Peak hold"
    } else {
      note = nil
    }
    if let item = menu.item(withTag: Tag.note) {
      item.title = note ?? ""
      item.isHidden = note == nil
    }
    menu.item(withTag: Tag.noteGap)?.isHidden = note == nil
    // Trace 1 is set only by Make Trace 1 Live; the others while the analyzer can be reached.
    let settable = reason == nil && !kept && n != 1
    // Max Decay is recommended on Trace 2, or on Trace 3 while the tinySA's markers hold their peaks on Trace 2.
    let decay = AnalyzerTraces.decayTrace(keeping: keptTrace())
    for item in menu.items {
      guard let choice = item.representedObject as? Choice else { continue }
      if choice.mode == .maxDecay {
        let title = AnalyzerTraces.Mode.maxDecay.name + (n == decay ? " (Recommended)" : "")
        if item.title != title { item.title = title }
      }
      item.isEnabled = settable
      let chosen = choice.mode == nil ? trace?.on == false : (trace?.on == true && trace?.mode == choice.mode)
      item.state = chosen ? .on : .off
    }
    if let other = menu.item(withTag: Tag.other) {
      if let trace, trace.on, let mode = trace.mode, mode.command == nil {
        other.title = mode.name
        other.toolTip = "Set on the tinySA with TRACE › CALC › \(mode.analyzerName)."
        other.state = .on
        other.isHidden = false
      } else {
        other.isHidden = true
      }
    }
    if let makeLive = menu.item(withTag: Tag.makeLive) {
      makeLive.isHidden = problem == nil
      makeLive.isEnabled = reason == nil
    }
    menu.item(withTag: Tag.reset)?.isEnabled = reason == nil
  }

  private func update(_ button: ToolbarButton, trace n: Int) {
    let trace = state?[n]
    let on = trace?.on == true
    if button.state != (on ? .on : .off) { button.state = on ? .on : .off }
    let problem = n == 1 ? traceOneProblem : nil
    let image = problem == nil ? Self.glyph(n, on: on || trace == nil) : Self.warning
    if button.image !== image { button.image = image }
    let now = trace.map { "is \($0.description)" } ?? "hasn't been read from the tinySA yet"
    var tip = "Trace \(n) (\(Self.colourNames[n - 1])) \(now)."
    switch n {
    case 1:
      tip +=
        problem == nil
        ? " Kept live for Peak hold."
        : " Peak hold needs it live. To make it live, choose Make Trace 1 Live from its menu, or turn on Peak hold."
    case 2:
      tip +=
        " Max Decay is recommended. It holds each peak for a moment, then lets it fade. It's hidden while peaks are "
        + "held for under a minute, unless shown with the Max Decay button. With Peaks › tinySA Markers, it holds their "
        + "peaks in Max Hold instead."
    case 3: tip += " With Peaks › tinySA Markers, it shows Max Decay in place of Trace 2."
    default: break
    }
    tip += "\nOn the tinySA, TRACE › TRACE \(n) selects it, ENABLE turns it on or off, and CALC sets how it's drawn."
    if let reason = unavailableReason { tip += "\n\n" + reason }
    if button.toolTip != tip { button.toolTip = tip }
    button.setAccessibilityValue(trace?.description ?? "not read yet")
  }

  /// Trace 1 not live: a warning in place of its colour.
  private static var warning: NSImage { ToolbarLook.glass ? glassWarning : ownWarning }

  /// The app's own triangle, in an orange that shows on light and dark.
  private static let ownWarning: NSImage = {
    let triangle = LineIcon.warning.image()
    let image = NSImage(size: triangle.size, flipped: false) { rect in
      triangle.draw(in: rect)
      NSColor(srgbRed: 0.93, green: 0.53, blue: 0.16, alpha: 1).set()
      rect.fill(using: .sourceIn)
      return true
    }
    image.isTemplate = false
    image.accessibilityDescription = "Not live"
    return image
  }()

  /// The system's symbol, in macOS 26's look.
  private static let glassWarning: NSImage = {
    let symbol =
      NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Not live")?
      .withSymbolConfiguration(
        NSImage.SymbolConfiguration(pointSize: ToolbarLook.textSize - 2, weight: .regular)
          .applying(NSImage.SymbolConfiguration(paletteColors: [.black, .systemOrange])))
      ?? NSImage()
    symbol.isTemplate = false
    return symbol
  }()

  /// A dot in the trace's colour as the window's picture has it, light or dark, with a thin rim around
  /// it, a white one in a light window, so it shows on a button that's on; fainter while the trace is off. AppKit draws
  /// it again as the window's appearance changes.
  static func glyph(_ n: Int, on: Bool) -> NSImage {
    if ToolbarLook.glass { return glassGlyph(n, on: on) }
    let key = n * 2 + (on ? 1 : 0)
    if let image = glyphs[key] { return image }
    let image = NSImage(size: NSSize(width: 12, height: 20), flipped: false) { _ in
      let light = !Look.isDark(NSAppearance.currentDrawing())
      let colour = light ? LightPicture.nsColor(LightPicture.traces[n - 1]) : colours[n - 1]
      let alpha: CGFloat = on ? 1 : 0.3
      let dot = NSBezierPath(ovalIn: NSRect(x: 1.25, y: 5.25, width: 9.5, height: 9.5))
      colour.withAlphaComponent(alpha).setFill()
      dot.fill()
      NSColor(white: light ? 1 : 0, alpha: (light ? 0.9 : 0.3) * alpha).setStroke()
      dot.lineWidth = light ? 1 : 0.5
      dot.stroke()
      return true
    }
    image.isTemplate = false
    glyphs[key] = image
    return image
  }
  /// In macOS 26's look a little trace in the trace's colour, outlined so the yellow shows on a light title bar;
  /// fainter while it's off.
  private static func glassGlyph(_ n: Int, on: Bool) -> NSImage {
    let key = 100 + n * 2 + (on ? 1 : 0)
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
