import AppKit
import TinySAKit

/// The Band menu, in the title bar and the menu bar: a click sets the analyzer's span to a band of the user's list
/// (the built-in bands until they change it); Back to the span it had before the first band chosen; Custom Span, the
/// picker over a chart of the bands in the analyzer's range; Save Current Span as a Band; and Edit Band List.
@MainActor
final class BandController: NSObject, NSMenuDelegate, NSMenuItemValidation {
  private let session: Session
  private let view: ScreenView
  private weak var window: NSWindow?
  /// The menu of the title bar's Band button, shown below it.
  let toolbarMenu = NSMenu(title: "Band")
  /// The menu bar's Band menu, and the one the title bar's overflow menu shows when the window is too narrow for it.
  private let menuBarMenu: NSMenu?
  let overflowMenu = NSMenu(title: "Band")
  /// The band list the menus were last filled with: they're filled again when it changes, not with every other
  /// setting (the window's frame is one, saved as it moves).
  private var savedBands: Data?
  var status = Status(source: "", note: nil, controllable: false) {
    didSet {
      guard status != oldValue else { return }
      // What the analyzer calls itself over USB, kept for when a program feeds its pictures (`device`).
      if status.feeder == nil, !status.source.isEmpty, status.instrument != .nanoVNA,
        Preferences.lastAnalyzerName != status.source
      {
        Preferences.lastAnalyzerName = status.source
      }
      refresh()
    }
  }
  /// The span before the first band was chosen, for Back.
  private var original: SweepRange? {
    didSet { refresh() }
  }
  private var busy = false
  /// A span being set or read here.
  var settingSpan: Bool { busy }
  /// Told each time a span set here is done (set or not), on the main thread.
  var spanSet: (() -> Void)?
  /// The span the screen's labels say, when they've been read: the picker opens there while a feeder has the analyzer,
  /// rather than borrowing it just to read its span.
  var screenSpan: () -> SweepRange? = { nil }
  /// The span the analyzer itself last gave, or was last set to: with the screen's, what says which band is the
  /// current one (`BandPreset.current`).
  var analyzerSpan: () -> SweepRange? = { nil }

  /// The band the analyzer sweeps now, if its span is one of the list's: checked in the menus.
  var currentBand: BandPreset? {
    BandPreset.current(of: Preferences.bandList.groups.flatMap { $0 }, said: analyzerSpan(), onScreen: screenSpan())
  }
  /// The band the menus have checked, to fill them again when it changes.
  private var checked: BandPreset?

  /// The span may have changed (a set-up read, the screen's labels read anew): the menus filled again if another band
  /// is the current one now, or none.
  func spanMayHaveChanged() {
    if currentBand != checked { refresh() }
  }
  /// Why the span can't be set now, though the analyzer is there: a program holds it (the window's reason to show).
  var locked: () -> String? = { nil }
  /// Run before a band's span is set, off the main thread: the tinySA's MULTI BAND turned off when it's on (a span set
  /// has no effect while it is). Left on, it returns how the set-up says so (`SetupKeeper.Outcome.multiBandLeftOn`),
  /// said in the window in place of the band.
  var prepareSpan: (@Sendable () -> String?)?
  /// The questions a quit settles: saving a band is answered Cancel by a quit.
  var quitQuestions: QuitQuestions?

  /// What the window says for a band chosen while MULTI BAND stays on, from how the set-up says it was left on: the
  /// band has no effect until it's off.
  nonisolated static func bandWaits(_ leftOn: String) -> String { "\(leftOn), then choose the band again." }

  init(session: Session, view: ScreenView, window: NSWindow, menuBarMenu: NSMenu?) {
    self.session = session
    self.view = view
    self.window = window
    self.menuBarMenu = menuBarMenu
    super.init()
    toolbarMenu.delegate = self
    menuBarMenu?.delegate = self
    overflowMenu.delegate = self
    refresh()
    NotificationCenter.default.addObserver(
      self, selector: #selector(savedBandsMayHaveChanged), name: UserDefaults.didChangeNotification, object: nil)
  }

  /// The menus filled now, not only as they open, so they read right to VoiceOver and other assistive apps.
  @objc func refresh() {
    savedBands = Preferences.defaults.data(forKey: Preferences.Key.bandList)
    fill(toolbarMenu)
    fill(overflowMenu)
    if let menuBarMenu { fill(menuBarMenu) }
  }

  @objc private func savedBandsMayHaveChanged() {
    // Posted on whichever thread wrote a setting: the menus are filled on the main thread.
    guard Thread.isMainThread else {
      DispatchQueue.main.async { [weak self] in self?.savedBandsMayHaveChanged() }
      return
    }
    if Preferences.defaults.data(forKey: Preferences.Key.bandList) != savedBands { refresh() }
  }

  /// The title bar's Band button: its menu below it, from a press (dragging to a band and letting go chooses it) or a
  /// click. A toolbar button, not a pop-up button, so its words take the toolbar's ink (`ToolbarLook`).
  func makeButton() -> ToolbarButton {
    let button = ToolbarButton()
    button.title = "Band"
    button.image = ToolbarLook.symbol("antenna.radiowaves.left.and.right")
    button.bezelStyle = .texturedRounded
    button.imagePosition = .imageLeading
    button.imageHugsTitle = true
    button.font = .systemFont(ofSize: ToolbarLook.textSize)
    button.menuOnPress = toolbarMenu
    button.target = self
    button.action = #selector(showToolbarMenu(_:))
    button.toolTip = "Sets the tinySA's span to a band."
    button.setAccessibilityLabel("Band")
    button.setAccessibilityRole(.popUpButton)
    return button
  }

  /// The Band button's menu below it (pressed with VoiceOver, say).
  @objc private func showToolbarMenu(_ sender: ToolbarButton) {
    sender.showMenu()
  }

  func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

  private func fill(_ menu: NSMenu) {
    menu.removeAllItems()
    if let reason = unavailableReason {
      let note = NSMenuItem(title: reason, action: nil, keyEquivalent: "")
      note.isEnabled = false
      menu.addItem(note)
      menu.addItem(.separator())
    }
    let current = currentBand
    checked = current
    for (i, group) in Preferences.bandList.groups.enumerated() {
      if i > 0 { menu.addItem(.separator()) }
      for band in group {
        let item = item(for: band)
        if band == current {
          item.state = .on
          item.setAccessibilityLabel("\(band.name), \(band.range.label), the current span")
        }
        menu.addItem(item)
      }
    }
    menu.addItem(.separator())
    if let original {
      let back = NSMenuItem(title: "Back to \(original.label)", action: #selector(goBack(_:)), keyEquivalent: "")
      back.target = self
      menu.addItem(back)
    }
    let custom = NSMenuItem(title: "Custom Span…", action: #selector(chooseSpan(_:)), keyEquivalent: "")
    custom.target = self
    menu.addItem(custom)
    let save = NSMenuItem(title: "Save Current Span as a Band…", action: #selector(saveCurrentSpan(_:)), keyEquivalent: "")
    save.target = self
    menu.addItem(save)
    menu.addItem(.separator())
    let edit = NSMenuItem(title: "Edit Band List…", action: #selector(editBandList(_:)), keyEquivalent: "")
    edit.target = self
    menu.addItem(edit)
  }

  /// "915 MHz (Americas): LoRa, RFID   902–928 MHz", the span in grey.
  private func item(for band: BandPreset) -> NSMenuItem {
    let item = NSMenuItem(title: band.name, action: #selector(choose(_:)), keyEquivalent: "")
    item.target = self
    item.representedObject = band
    let title = NSMutableAttributedString(string: band.name, attributes: [.font: NSFont.menuFont(ofSize: 0)])
    title.append(
      NSAttributedString(
        string: "   " + band.range.label,
        attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor]))
    item.attributedTitle = title
    item.setAccessibilityLabel("\(band.name), \(band.range.label)")
    return item
  }

  /// Why bands can't be chosen now, or nil.
  private var unavailableReason: String? {
    if status.settable { return nil }
    if let feeder = status.feeder {
      if !status.lends { return "\(feeder) is using the tinySA and doesn't lend it. Set the band in \(feeder)." }
      return status.note.map { "\(feeder) can't lend the tinySA right now. \($0)" } ?? "Bands need a tinySA Ultra."
    }
    if status.controllable { return "Bands need a tinySA Ultra." }
    return "Bands need a tinySA connected by USB."
  }

  /// What Set does while a feeder has the analyzer, said under the picker's buttons; nil over USB.
  private var borrowNote: String? {
    guard !status.tunable, status.borrowable, let feeder = status.feeder else { return nil }
    return "\(feeder) is using the tinySA. Setting the span takes it over for a few seconds."
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    // The picker and the list work without the analyzer: the chart teaches, and bands can be saved for later.
    if item.action == #selector(chooseSpan(_:)) || item.action == #selector(editBandList(_:)) { return !busy }
    return status.settable && !busy
  }

  // MARK: Custom Span

  /// The analyzer's range by its model: as it names itself over USB. While another program feeds its pictures, its
  /// USB product is all that's known ("tinySA4" for every tinySA Ultra), so what it last called itself here is used.
  var device: AnalyzerRange {
    if !status.source.hasPrefix("Pictures from"), !status.source.isEmpty { return AnalyzerRange.of(status.source) }
    let product = DeviceFinder.instruments().first { $0.instrument == .tinySA }?.product ?? ""
    return AnalyzerRange.fed(product: product, lastNamed: Preferences.lastAnalyzerName)
  }

  /// The span picker, at the span the analyzer sweeps now: read from it over USB; from the screen's labels while a
  /// feeder has it (else the last one set here).
  @objc func chooseSpan(_ sender: Any?) {
    // A program holding the analyzer: the picker opens at the span on the screen (looking is free), Set locked.
    if let lock = locked() {
      spanOnScreen { [weak self] span in
        guard let self else { return }
        self.openPicker(at: span ?? self.lastSpan, cantSet: lock)
      }
      return
    }
    guard status.tunable else {
      spanOnScreen { [weak self] span in
        guard let self else { return }
        self.openPicker(at: span ?? self.lastSpan, cantSet: self.unavailableReason)
      }
      return
    }
    busy = true
    session.sweep(nil) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        self.busy = false
        switch result {
        case let .success(change): self.openPicker(at: change.before, cantSet: nil)
        case .failure: self.openPicker(at: self.lastSpan, cantSet: nil)
        }
      }
    }
  }

  /// The last span set or read here.
  private var lastSpan: SweepRange?

  /// The span the screen's labels say, while a feeder has the analyzer: the peak hold's reading when it has one, else
  /// the latest picture's labels read now, off the main thread, however long that takes (the Mac's first read after an
  /// update takes most of a minute, minutes on a busy Mac), the window saying so past half a second. Up to 1.7 it gave
  /// up after 2 s: Custom Span opened at another span, and Save Current Span saved nothing. Else nil.
  private func spanOnScreen(_ done: @escaping (SweepRange?) -> Void) {
    if let span = screenSpan() { return done(span) }
    busy = true
    let recorder = session.recorder
    var answered = false
    func answer(_ span: SweepRange?) {
      guard !answered else { return }
      answered = true
      busy = false
      if let span { lastSpan = span }
      done(span)
    }
    let reading = "Reading the span from the screen…"
    DispatchQueue.global(qos: .userInitiated).async {
      let span = Automation.spanOnScreen(recorder.latestSnapshot())
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self.view.unflash(reading)
          answer(span)
        }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      MainActor.assumeIsolated {
        guard !answered else { return }
        self.view.flash(reading, for: 600)
      }
    }
  }

  private func openPicker(at span: SweepRange?, cantSet: String?) {
    SpanPickerWindow.show(
      over: window, device: device, span: span, cantSet: cantSet, setNote: cantSet == nil ? borrowNote : nil
    ) { [weak self] chosen in
      guard let self, let chosen else { return }
      self.apply(chosen, name: nil)
    }
  }

  @objc func editBandList(_ sender: Any?) {
    BandListWindow.shared.show(device: device)
  }

  @objc private func choose(_ sender: NSMenuItem) {
    guard let band = sender.representedObject as? BandPreset else { return }
    apply(band.range, name: band.name)
  }

  @objc private func goBack(_ sender: Any?) {
    guard let original else { return }
    apply(original, name: nil, back: true)
  }

  private func apply(_ range: SweepRange, name: String?, back: Bool = false) {
    if let lock = locked() { return view.flash(lock) }
    busy = true
    let lender = status.tunable ? nil : status.feeder
    view.flash(
      lender.map { "Setting the tinySA to \(range.label) through \($0)…" }
        ?? "Setting the tinySA to \(range.label)…")
    let (session, prepare) = (session, prepareSpan)
    DispatchQueue.global(qos: .userInitiated).async {
      let leftOn = prepare.flatMap { $0() }
      session.sweep(range) { [weak self] result in self?.applied(result, name: name, back: back, leftOn: leftOn) }
    }
  }

  /// A band's span set (or not): said in the window, and kept to go back from. `leftOn`: MULTI BAND stayed on, so the
  /// span has no effect yet, and that's said in the band's place.
  private nonisolated func applied(
    _ result: Result<SweepChange, AnalyzerError>, name: String?, back: Bool, leftOn: String? = nil
  ) {
    DispatchQueue.main.async {
      MainActor.assumeIsolated {
        self.busy = false
        self.spanSet?()
        switch result {
        case let .success(change):
          if back {
            self.original = nil
          } else if self.original == nil {
            self.original = change.before
          }
          self.lastSpan = change.after
          self.spanMayHaveChanged()  // the band set is checked, whether or not the screen's labels are read yet
          if let leftOn {
            self.view.flash(Self.bandWaits(leftOn), for: 8)
          } else {
            self.view.flash((name.map { "\($0): " } ?? (back ? "Back to " : "Span: ")) + change.after.label)
          }
        case let .failure(error):
          self.view.flash("Couldn't set the band. \(error)", for: 8)
        }
      }
    }
  }

  /// Reads the analyzer's span and saves it under a name the user gives: from the screen's labels while a feeder has
  /// the analyzer, when they've been read.
  @objc private func saveCurrentSpan(_ sender: Any?) {
    // From the screen's labels too while a program holds the analyzer: its console is the program's.
    if !status.tunable || locked() != nil {
      spanOnScreen { [weak self] span in
        guard let self else { return }
        if let span { return self.askName(for: span) }
        self.view.flash("Couldn't read the span from the screen. Try again when it's showing.")
      }
      return
    }
    busy = true
    session.sweep(nil) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        self.busy = false
        switch result {
        case let .success(change):
          self.lastSpan = change.before
          self.askName(for: change.before)
        case let .failure(error): self.view.flash("Couldn't read the span. \(error)")
        }
      }
    }
  }

  private func askName(for range: SweepRange) {
    guard let window else { return }
    let alert = NSAlert()
    alert.messageText = "Save \(range.label) as a band?"
    alert.informativeText =
      "It's added at the top of the Band menu. To move or remove it, choose Band › Edit Band List."
    let field = ThemedTextField(string: range.label)  // in the alert's own window: its selection in the theme colour
    field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
    alert.accessoryView = field
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    quitQuestions?.showing(alert, .change("the question about saving a band"), on: window)
    alert.beginSheetModal(for: window) { [weak self] response in
      self?.quitQuestions?.answered(alert)
      guard let self, response == .alertFirstButtonReturn else { return }
      let name = field.stringValue.trimmingCharacters(in: .whitespaces)
      var list = Preferences.bandList
      list.addAtTop(BandPreset(name: name.isEmpty ? range.label : name, start: range.start, stop: range.stop))
      Preferences.bandList = list
      self.view.flash("Saved the band \(name.isEmpty ? range.label : name).")
    }
  }
}
