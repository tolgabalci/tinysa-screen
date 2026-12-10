import AppKit

/// A group of the toolbar's buttons in macOS 26's look: the system's own segmented control, a segment to a button, which
/// the toolbar puts on one glass platter, its dividers, its hover and press, its menu chevrons and the pill behind a
/// segment that's on all the system's. Nothing of the glass is drawn here.
///
/// The buttons themselves (`ToolbarButton`) stay out of the window and are the segments' models: the rest of the app
/// sets their words, pictures, tooltips and states as it always did, and each change shows in its segment at once
/// (`sync`). A click on a segment turns a toggle on or off and sends its button's action, from the button. A hidden
/// button has no segment (Clear Peaks while the hold is off, the four Trace buttons while one stands for them).
///
/// A group's segments show their words together or their pictures alone together, never mixed.
///
/// On is the system's selected segment in a neutral grey, as Finder's view switcher shows its choice: the accent colour
/// on every button that's on would shout beside the analyzer's traces. A button with a tint that's on takes its tint
/// (Stop's red while recording), the one colour in the toolbar.
@MainActor
final class GlassSegments: NSSegmentedControl {
  private let buttons: [ToolbarButton]
  /// The buttons with a segment, in their order: those not hidden.
  private(set) var shown: [ToolbarButton] = []
  /// A menu of a segment's began to show during the press going on, so its button's action needn't show it.
  private var menuShownByPress = false
  private var pressing = false
  private var pictures: [ObjectIdentifier: (label: String, image: NSImage)] = [:]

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
    sync()
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// The pill behind a segment that's on: a grey the system's white words and picture on it read well against, in
  /// light and dark (the system draws a selected segment's content white on any bezel colour).
  static let on = NSColor(name: nil) { appearance in
    let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    return dark ? NSColor(white: 1, alpha: 0.28) : NSColor(white: 0, alpha: 0.5)
  }

  /// The segments as the buttons are now.
  func sync() {
    let shown = buttons.filter { !$0.isHidden }
    if shown != self.shown {
      self.shown = shown
      segmentCount = shown.count
    }
    var tint: NSColor?
    // Words on every segment or on none: one that shows its picture alone has the rest do so too.
    let alone = shown.contains { $0.imagePosition == .imageOnly || $0.title.isEmpty }
    for (i, button) in shown.enumerated() {
      setImage(button.image.map { picture($0, for: button) }, forSegment: i)
      setLabel(alone ? "" : button.title, forSegment: i)
      setWidth(0, forSegment: i)  // as wide as its words and picture
      setEnabled(button.isEnabled, forSegment: i)
      setToolTip(button.toolTip, forSegment: i)
      setMenu(button.menuOnPress, forSegment: i)
      setShowsMenuIndicator(button.menuOnPress != nil, forSegment: i)
      let on = button.state == .on
      setSelected(on, forSegment: i)
      if on, let own = button.contentTintColor { tint = own }
    }
    selectedSegmentBezelColor = tint ?? Self.on
    invalidateIntrinsicContentSize()
  }

  /// A button's picture for its segment, named for VoiceOver as the button is (a segment with its picture alone has
  /// no other name).
  private func picture(_ image: NSImage, for button: ToolbarButton) -> NSImage {
    guard let label = button.accessibilityLabel(), !label.isEmpty, image.accessibilityDescription != label else {
      return image
    }
    let key = ObjectIdentifier(image)
    if let known = pictures[key], known.label == label { return known.image }
    guard let named = image.copy() as? NSImage else { return image }
    named.accessibilityDescription = label
    if pictures.count > 64 { pictures.removeAll() }
    pictures[key] = (label, named)
    return named
  }

  /// A press: the control tracks it, shows a segment's menu, and sends `pressed` as it's let go on a segment. The
  /// segments back as the buttons' states say, whatever the press left.
  override func mouseDown(with event: NSEvent) {
    pressing = true
    menuShownByPress = false
    super.mouseDown(with: event)
    pressing = false
    sync()
  }

  @objc private func menuBegan(_ note: Notification) {
    guard pressing, let menu = note.object as? NSMenu else { return }
    if shown.contains(where: { $0.menuOnPress === menu }) { menuShownByPress = true }
  }

  /// A segment clicked (or pressed from the keyboard, or by VoiceOver): the one whose selection no longer matches its
  /// button's state.
  @objc private func pressed(_ sender: Any?) {
    defer { sync() }
    let clicked =
      shown.indices.first { isSelected(forSegment: $0) != (shown[$0].state == .on) }
      ?? (shown.indices.contains(selectedSegment) ? selectedSegment : nil)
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
    let alone = shown.contains { $0.imagePosition == .imageOnly || $0.title.isEmpty }
    func weight(_ button: ToolbarButton) -> CGFloat {
      let words = alone ? 0 : (button.title as NSString).size(withAttributes: [.font: font ?? .systemFont(ofSize: 13)]).width
      return 30 + words + (button.menuOnPress == nil ? 0 : 12)
    }
    let weights = shown.map(weight)
    let whole = weights.reduce(0, +)
    guard whole > 0 else { return 0 }
    return bounds.width * weights.prefix(index).reduce(0, +) / whole
  }
}
