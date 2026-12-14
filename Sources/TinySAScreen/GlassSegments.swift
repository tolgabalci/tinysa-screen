import AppKit
import OSLog

/// A group of the toolbar's buttons in macOS 26's look: the system's own segmented control, a segment to a button, which
/// the toolbar puts on one glass platter, its dividers, its hover and press, its menu chevrons and the pill behind a
/// segment that's on all the system's. Nothing of the glass is drawn here.
///
/// The buttons themselves (`ToolbarButton`) stay out of the window and are the segments' models: the rest of the app
/// sets their words, pictures, tooltips and states as it always did, and each change shows in its segment at once
/// (`sync`). A click on a segment turns a toggle on or off and sends its button's action, from the button. A hidden
/// button has no segment (Clear Peaks while the hold is off, the four Trace buttons while one stands for them).
///
/// On is the system's selected segment in the system's accent, with no colour set for it here: every button that's on
/// follows the theme colour of Settings › Appearance, and changes with it at once. A button with a tint that's on
/// takes its tint (Stop's red while recording).
@MainActor
final class GlassSegments: NSSegmentedControl {
  private let buttons: [ToolbarButton]
  /// The buttons with a segment, in their order: those not hidden.
  private(set) var shown: [ToolbarButton] = []
  /// A menu of a segment's began to show during the press going on, so its button's action needn't show it.
  private var menuShownByPress = false
  private var pressing = false
  /// Each button's picture as named for VoiceOver: the picture it was made from (kept, so it's the same one), its name
  /// and the named copy.
  private var pictures: [ObjectIdentifier: (from: NSImage, label: String, image: NSImage)] = [:]

  init(_ buttons: [ToolbarButton]) {
    self.buttons = buttons
    super.init(frame: .zero)
    trackingMode = .selectAny  // each segment on or off on its own: kept as the buttons' states say
    segmentDistribution = .fit
    target = self
    action = #selector(pressed(_:))
    for button in buttons { button.segments = self }
    NotificationCenter.default.addObserver(
      self, selector: #selector(menuBegan(_:)), name: NSMenu.didBeginTrackingNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(themeColorChanged(_:)), name: ThemeColor.didChange, object: nil)
    sync()
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// The words' size where it isn't the system's own (13 points, which the toolbar gives the control): the hidden
  /// setting `toolbarTextSize`, 11 to 18 points, read as the app starts, for trying a larger one
  /// (`defaults write io.github.tolgabalci.tinysa-screen toolbarTextSize 15`). In debug builds
  /// TINYSA_SCREEN_TOOLBAR_TEXT too.
  static let textSize: CGFloat? = {
    var asked = Preferences.defaults.double(forKey: "toolbarTextSize")
    #if DEBUG
      if let tried = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TOOLBAR_TEXT"].flatMap(Double.init) {
        asked = tried
      }
    #endif
    return (11...18).contains(asked) ? CGFloat(asked) : nil
  }()

  /// The segments as the buttons are now. Only what changed is set: a tooltip set again would go from under the
  /// pointer, and Stop's time changes every second.
  func sync() {
    let shown = buttons.filter { !$0.isHidden }
    if shown != self.shown {
      self.shown = shown
      segmentCount = shown.count
    }
    steadyDigits()
    var tint: NSColor?
    var resized = false
    for (i, button) in shown.enumerated() {
      // Each button its words or its picture alone, as it's told: the words go one button at a time as the room runs
      // out, in the order the toolbar always gave them up, so none goes out of its turn.
      let alone = button.imagePosition == .imageOnly || button.title.isEmpty
      let picture = button.image.map { self.picture($0, for: button) }
      if image(forSegment: i) !== picture {
        setImage(picture, forSegment: i)
        resized = true
      }
      let words = alone ? "" : button.title
      if label(forSegment: i) != words {
        setLabel(words, forSegment: i)
        resized = true
      }
      if width(forSegment: i) != 0 { setWidth(0, forSegment: i) }  // as wide as its words and picture
      // Drawn as it's shown: a segment that can't be used draws its picture at about half strength.
      if isEnabled(forSegment: i) != button.drawnEnabled { setEnabled(button.drawnEnabled, forSegment: i) }
      if toolTip(forSegment: i) != button.toolTip { setToolTip(button.toolTip, forSegment: i) }
      if menu(forSegment: i) !== button.menuOnPress { setMenu(button.menuOnPress, forSegment: i) }
      let chevron = button.menuOnPress != nil
      if showsMenuIndicator(forSegment: i) != chevron {
        setShowsMenuIndicator(chevron, forSegment: i)
        resized = true
      }
      let on = button.state == .on
      if isSelected(forSegment: i) != on { setSelected(on, forSegment: i) }
      if on, let own = button.contentTintColor { tint = own }
    }
    // No colour of its own leaves the system's: the accent, which the system keeps to the Mac's theme colour as it
    // changes. A theme colour chosen for this app alone (`ThemeColor`) is set, the only way a segment that's on
    // takes another colour.
    let wanted = tint ?? ThemeColor.chosen.fixed
    if selectedSegmentBezelColor != wanted { selectedSegmentBezelColor = wanted }
    if resized { invalidateIntrinsicContentSize() }
  }

  /// Digits of one width, in the system's font at the size the toolbar gave the control: Stop's time doesn't change the
  /// segment's width as it counts, which would move every button left of it each second.
  private func steadyDigits() {
    let size = Self.textSize ?? font?.pointSize ?? NSFont.systemFontSize
    let steady = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
    if font?.fontName != steady.fontName || font?.pointSize != size { font = steady }
  }

  /// Each button told its segment was laid out again, for what it places over its segment.
  override func layout() {
    super.layout()
    for button in shown { button.segmentLaidOut() }
  }

  /// The toolbar sets the control's size and font as it takes it in: the digits' font again after.
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    steadyDigits()
    invalidateIntrinsicContentSize()
  }

  /// A button's picture for its segment, named for VoiceOver as the button is (a segment with its picture alone has
  /// no other name).
  private func picture(_ image: NSImage, for button: ToolbarButton) -> NSImage {
    guard let label = button.accessibilityLabel(), !label.isEmpty, image.accessibilityDescription != label else {
      return image
    }
    let key = ObjectIdentifier(image)
    if let known = pictures[key], known.from === image, known.label == label { return known.image }
    guard let named = image.copy() as? NSImage else { return image }
    named.accessibilityDescription = label
    if pictures.count > 64 { pictures.removeAll() }
    pictures[key] = (image, label, named)
    return named
  }

  /// The segments' places on the screen, in order, as Accessibility has them (the control says them no other way).
  /// The control's one child is its cell, whose children are the segments: the cell's frame alone took every point
  /// of a platter for its first button.
  private var segmentFrames: [NSRect] {
    var elements = accessibilityChildren() ?? []
    while elements.count == 1, let inner = (elements[0] as? NSAccessibilityProtocol)?.accessibilityChildren(),
      !inner.isEmpty
    {
      elements = inner
    }
    return elements.compactMap { ($0 as? NSAccessibilityProtocol)?.accessibilityFrame() }
  }

  /// The width the system draws the control at with its segments as they are now: its own size with nothing
  /// selected or tinted, put back at once. With Stop's segment on in red, the control's size on the screen counted it
  /// about 59 points wider than the system drew it (Accessibility: Record 85 points, "Stop 0:30" 101), so the toolbar
  /// took a narrower step, or widened the window, for room it didn't need (1.8.0). A copy out of the toolbar measures
  /// another style altogether, so it's the control itself.
  func drawnWidth() -> CGFloat {
    let selected = (0..<segmentCount).filter { isSelected(forSegment: $0) }
    let bezel = selectedSegmentBezelColor
    guard !selected.isEmpty || bezel != nil else { return fittingSize.width }
    for i in selected { setSelected(false, forSegment: i) }
    selectedSegmentBezelColor = nil
    defer {
      for i in selected { setSelected(true, forSegment: i) }
      selectedSegmentBezelColor = bezel
    }
    return fittingSize.width
  }

  /// The button whose segment is at a point of the window (`segmentFrames`), or the only button.
  func button(at locationInWindow: NSPoint) -> ToolbarButton? {
    guard let window else { return nil }
    if shown.count == 1, bounds.contains(convert(locationInWindow, from: nil)) { return shown[0] }
    let frames = segmentFrames
    guard frames.count == shown.count else { return nil }
    let onScreen = window.convertPoint(toScreen: locationInWindow)
    return frames.firstIndex { $0.contains(onScreen) }.map { shown[$0] }
  }

  /// Where a button's segment is, in the control's own coordinates: where its preview points (Last recording's).
  func rect(of button: ToolbarButton) -> NSRect? {
    guard let window, let index = shown.firstIndex(of: button) else { return nil }
    if shown.count == 1 { return bounds }
    let frames = segmentFrames
    guard frames.count == shown.count else { return nil }
    return convert(window.convertFromScreen(frames[index]), from: nil)
  }

  // MARK: The pointer over a segment

  /// The button whose segment the pointer is over, told as it comes and goes (`ToolbarButton.pointerOver`).
  private weak var pointed: ToolbarButton?
  private var pointerArea: NSTrackingArea?

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let pointerArea { removeTrackingArea(pointerArea) }
    let area = NSTrackingArea(
      rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
    addTrackingArea(area)
    pointerArea = area
  }

  override func mouseEntered(with event: NSEvent) {
    super.mouseEntered(with: event)
    if event.trackingArea === pointerArea { pointer(at: event.locationInWindow) }
  }

  override func mouseMoved(with event: NSEvent) {
    super.mouseMoved(with: event)
    pointer(at: event.locationInWindow)
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    if event.trackingArea === pointerArea { pointer(at: nil) }
  }

  /// The pointer at a point of the window, or gone (nil).
  func pointer(at locationInWindow: NSPoint?) {
    // Only a platter with a button that asks is looked through: the segments' places come from Accessibility.
    guard pointed != nil || shown.contains(where: { $0.pointerOver != nil }) else { return }
    let now = locationInWindow.flatMap { button(at: $0) }
    guard now !== pointed else { return }
    pointed?.pointerOver?(false)
    pointed = now
    now?.pointerOver?(true)
  }

  /// The menu of the button at a point that has one for an Option-click or a right-click (Last recording's), its glow
  /// ended as by a press.
  private func alternateMenu(at locationInWindow: NSPoint) -> NSMenu? {
    guard let button = button(at: locationInWindow) as? LastRecordingButton, button.isEnabled,
      let menu = button.alternateMenu?()
    else { return nil }
    button.endAttention()
    button.pressBegan?()
    return menu
  }

  /// A right-click on a segment whose button has such a menu shows it.
  override func menu(for event: NSEvent) -> NSMenu? {
    alternateMenu(at: event.locationInWindow) ?? super.menu(for: event)
  }

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "clicks")

  /// A right-click (or a Control-click) on Last recording's segment: its menu, as the app's own look shows it, said
  /// in the log. The segmented control takes the press itself otherwise, and need not ask `menu(for:)`.
  override func rightMouseDown(with event: NSEvent) {
    if !contextClick(event) { super.rightMouseDown(with: event) }
  }

  /// A right-click or Control-click at a segment, as the window hands it on (`MainWindow`): Last recording's menu, and
  /// whether there was one.
  func contextClick(_ event: NSEvent) -> Bool {
    guard let menu = alternateMenu(at: event.locationInWindow) else { return false }
    Self.log.notice("Last recording: its menu from a \(event.type == .rightMouseDown ? "right-click" : "Control-click", privacy: .public)")
    NSMenu.popUpContextMenu(menu, with: event, for: self)
    return true
  }

  /// A press: the control tracks it, shows a segment's menu, and sends `pressed` as it's let go on a segment. The
  /// segments back as the buttons' states say, whatever the press left.
  override func mouseDown(with event: NSEvent) {
    // An Option-click on Last recording: its menu, not its press.
    if event.modifierFlags.contains(.option) || event.modifierFlags.contains(.control),
      let menu = alternateMenu(at: event.locationInWindow)
    {
      Self.log.notice("Last recording: its menu from an \(event.modifierFlags.contains(.option) ? "Option" : "Control", privacy: .public)-click")
      let at = convert(event.locationInWindow, from: nil)
      menu.popUp(positioning: nil, at: NSPoint(x: at.x, y: isFlipped ? bounds.height + 4 : -4), in: self)
      return
    }
    button(at: event.locationInWindow)?.pressBegan?()
    pressing = true
    menuShownByPress = false
    super.mouseDown(with: event)
    pressing = false
    sync()
  }

  @objc private func themeColorChanged(_ note: Notification) { sync() }

  @objc private func menuBegan(_ note: Notification) {
    guard pressing, let menu = note.object as? NSMenu else { return }
    if shown.contains(where: { $0.menuOnPress === menu }) { menuShownByPress = true }
  }

  /// A segment clicked (or pressed from the keyboard, or by VoiceOver): the one whose selection no longer matches its
  /// button's state.
  @objc private func pressed(_ sender: Any?) {
    defer { sync() }
    // Should the control have changed no selection, its last segment counts only for a menu: never an action sent
    // on a guess.
    let last = selectedSegment
    let clicked =
      shown.indices.first { isSelected(forSegment: $0) != (shown[$0].state == .on) }
      ?? (shown.indices.contains(last) && shown[last].menuOnPress != nil ? last : nil)
    guard let clicked else { return }
    let button = shown[clicked]
    guard button.isEnabled else { return }
    if button.menuOnPress != nil {
      // Its menu, unless the press showed it already.
      if !menuShownByPress { send(button) }
      return
    }
    if button.isToggle { button.state = button.state == .on ? .off : .on }
    send(button)
  }

  private func send(_ button: ToolbarButton) {
    guard let action = button.action else { return }
    NSApp.sendAction(action, to: button.target, from: button)
  }

  /// `button`'s menu below its segment: for a press that didn't show it (the keyboard's, VoiceOver's).
  func showMenu(of button: ToolbarButton) {
    guard let menu = button.menuOnPress, let index = shown.firstIndex(of: button) else { return }
    let below = isFlipped ? bounds.height + 6 : -6
    menu.popUp(positioning: nil, at: NSPoint(x: left(ofSegment: index), y: below), in: self)
  }

  /// About where a segment begins: the control tells no segment's frame, so by each one's words and picture.
  private func left(ofSegment index: Int) -> CGFloat {
    func weight(_ button: ToolbarButton) -> CGFloat {
      let alone = button.imagePosition == .imageOnly || button.title.isEmpty
      let words = alone ? 0 : (button.title as NSString).size(withAttributes: [.font: font ?? .systemFont(ofSize: 13)]).width
      return 30 + words + (button.menuOnPress == nil ? 0 : 12)
    }
    let weights = shown.map(weight)
    let whole = weights.reduce(0, +)
    guard whole > 0 else { return 0 }
    return bounds.width * weights.prefix(index).reduce(0, +) / whole
  }
}
