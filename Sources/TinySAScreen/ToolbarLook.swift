import AppKit
import MachO

/// The toolbar's look: macOS 13's (the app keeps it, see scripts/build-app.sh), with larger words and symbols, bright
/// while the window is the one in front and dimmer behind, as macOS draws the toolbars of apps in its current look. In
/// macOS 13's look a bordered toolbar button's words stay grey in front too, whatever color they're given, so the
/// buttons with words are borderless, in an outline of their own like that border (`OutlinedToolbarItem`).
@MainActor
enum ToolbarLook {
  /// The app has macOS 26's look, Liquid Glass: it runs on macOS 26 or later and was built with that SDK or a later
  /// one (macOS gives an app the look of the SDK it says it was built with). The toolbar's buttons are then segments of
  /// the system's own segmented controls, a group to a glass platter (`GlassSegments`), and the window's content runs
  /// under its title bar. Otherwise the look from before, with the outlines drawn here.
  static var glass: Bool = {
    guard #available(macOS 26.0, *) else { return false }
    return (builtWithSDK ?? 0) >= 26
  }()

  /// The major version of the macOS SDK the running program says it was built with (its `LC_BUILD_VERSION`).
  nonisolated static let builtWithSDK: Int? = {
    guard let header = _dyld_get_image_header(0) else { return nil }
    let raw = UnsafeRawPointer(header)
    guard raw.load(as: UInt32.self) == MH_MAGIC_64 else { return nil }
    var command = raw + MemoryLayout<mach_header_64>.size
    for _ in 0..<raw.load(as: mach_header_64.self).ncmds {
      let load = command.load(as: load_command.self)
      if load.cmd == UInt32(LC_BUILD_VERSION) {
        return Int(command.load(as: build_version_command.self).sdk >> 16)
      }
      command += Int(load.cmdsize)
    }
    return nil
  }()

  /// The size of the toolbar's words and symbols (macOS's own are 13 points): larger in the look from before, the
  /// system's own in macOS 26's.
  static var textSize: CGFloat { glass ? GlassSegments.textSize ?? 13 : 16 }

  /// Digits of one width, so Stop's time doesn't jiggle as it counts.
  static var font: NSFont { .monospacedDigitSystemFont(ofSize: textSize, weight: .regular) }

  #if DEBUG
    /// For the window demo: the toolbar drawn as in the window in front, while the app stays behind.
    static var drawnInFront = false
  #endif

  /// The window is the one in front: the main window of the app in front.
  static func isInFront(_ window: NSWindow?) -> Bool {
    #if DEBUG
      if drawnInFront { return true }
    #endif
    guard let window else { return false }
    return window.isMainWindow && NSApp.isActive
  }

  /// The color of a control's words and symbol: its own tint (Stop's red), else bright in the window in front, dimmer
  /// behind; dimmer still while it can't be used.
  static func ink(for control: NSControl, tint: NSColor?) -> NSColor {
    // The label color, see-through: the title bar's vibrant looks make `tertiaryLabelColor` a grey meant to be blended
    // with what's behind, and these buttons aren't (`allowsVibrancy`), so it came out darker than an outline's fill in
    // dark mode (Waterfall on while a program had the tinySA).
    guard control.isEnabled else { return NSColor.labelColor.withAlphaComponent(dimmed) }
    if let tint { return tint }
    return isInFront(control.window) ? .labelColor : .secondaryLabelColor
  }

  /// How much of the label color a button that can't be used shows.
  static let dimmed: CGFloat = 0.3

  /// A toolbar button's symbol: at the toolbar's own size in the look from before, as the system sizes it in macOS
  /// 26's.
  static func symbol(_ name: String) -> NSImage? {
    let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    if glass { return symbol }
    return symbol?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: textSize, weight: .regular))
  }

  /// The toolbar's buttons drawn again: the window came in front or went behind. All the way down: the Trace buttons
  /// are in a row of outlines.
  static func redraw(_ toolbar: NSToolbar?) {
    func redraw(_ view: NSView) {
      view.needsDisplay = true
      view.subviews.forEach(redraw)
    }
    for item in toolbar?.items ?? [] { item.view.map(redraw) }
  }

}

/// `title` in `color`.
private func inked(_ title: NSAttributedString, _ color: NSColor) -> NSAttributedString {
  let inked = NSMutableAttributedString(attributedString: title)
  inked.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: inked.length))
  return inked
}

/// A symbol in `color`: AppKit would draw a template image in its own grey. (Not a palette-coloured symbol: drawn by
/// a bordered button in a window behind, one came out all but invisible.) The symbol's shape in the color, as
/// see-through as the color is: laid over the symbol's own black instead (source atop), a dimmed color came out
/// darker, not fainter, and a disabled button's symbol all but vanished in dark mode (the Waterfall button's while a
/// program had the tinySA).
func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
  guard image.isTemplate else { return image }
  let tinted = NSImage(size: image.size, flipped: false) { rect in
    image.draw(in: rect)
    color.set()
    rect.fill(using: .sourceIn)
    return true
  }
  tinted.accessibilityDescription = image.accessibilityDescription
  return tinted
}

/// A button's cell drawing its words and symbol in the toolbar's ink.
final class InkedButtonCell: NSButtonCell {
  override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
    guard let button = controlView as? NSButton else {
      return super.drawTitle(title, withFrame: frame, in: controlView)
    }
    let ink = MainActor.assumeIsolated { ToolbarLook.ink(for: button, tint: button.contentTintColor) }
    return super.drawTitle(inked(title, ink), withFrame: frame, in: controlView)
  }

  override func drawImage(_ image: NSImage, withFrame frame: NSRect, in controlView: NSView) {
    guard let button = controlView as? NSButton, image.isTemplate else {
      return super.drawImage(image, withFrame: frame, in: controlView)
    }
    let ink = MainActor.assumeIsolated { ToolbarLook.ink(for: button, tint: button.contentTintColor) }
    // A symbol's frame here is its alignment box, which the symbol overhangs: drawn whole around it, in the ink. A copy
    // fitted to the frame lost the foot of Reset's arrow, the edges of Record's ring and the Pointer's rays.
    let box = image.alignmentRect
    guard box.width > 0, box.height > 0 else {
      return super.drawImage(tinted(image, ink), withFrame: frame, in: controlView)
    }
    let (across, down) = (frame.width / box.width, frame.height / box.height)
    let above = controlView.isFlipped ? image.size.height - box.maxY : box.minY
    let whole = NSRect(
      x: frame.minX - box.minX * across, y: frame.minY - above * down, width: image.size.width * across,
      height: image.size.height * down)
    tinted(image, ink).draw(
      in: pixelAligned(whole), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
  }
}

/// `rect` moved to the nearest whole pixel of what it's drawn into. A symbol's alignment box is often a half point tall
/// (11.5 for the toolbar's), which put the symbols half a pixel off on a 1x screen, every line across them blurred.
func pixelAligned(_ rect: NSRect) -> NSRect {
  guard let context = NSGraphicsContext.current?.cgContext else { return rect }
  let device = context.convertToDeviceSpace(rect.origin)
  let snapped = context.convertToUserSpace(CGPoint(x: device.x.rounded(), y: device.y.rounded()))
  return NSRect(origin: snapped, size: rect.size)
}

/// A toolbar button in the toolbar's ink: with words, borderless, a little room either side of them, inside an
/// `OutlinedToolbarItem`; a symbol alone, as AppKit draws it.
final class ToolbarButton: NSButton {
  override class var cellClass: AnyClass? {
    get { InkedButtonCell.self }
    set {}
  }

  /// Its colors as given, not blended into the title bar's.
  override var allowsVibrancy: Bool { false }

  override var intrinsicContentSize: NSSize {
    let size = super.intrinsicContentSize
    // A symbol alone in AppKit's own border (the pointer's, the pen's): snug, 3 points less either side.
    guard !isBordered else { return snug ? NSSize(width: size.width - 6, height: size.height) : size }
    return NSSize(width: size.width + (snug ? 8 : 16), height: max(size.height, 28))
  }

  /// Less room either side of its words or picture: for the narrowest title bar.
  var snug = false {
    didSet { if snug != oldValue { invalidateIntrinsicContentSize() } }
  }

  // The outline around it shows it on, or pressed.
  override var state: NSControl.StateValue {
    didSet {
      superview?.needsDisplay = true
      if state != oldValue { segments?.sync() }
    }
  }

  /// In macOS 26's look the button isn't in the window: it's the model of one segment of the system's segmented
  /// control (`GlassSegments`), which shows its words, picture, tooltip and state as they change here, sends its action
  /// and shows its menu.
  weak var segments: GlassSegments?
  /// Stays on once clicked, until clicked again (a push-on-push-off button).
  private(set) var isToggle = false

  override func setButtonType(_ type: NSButton.ButtonType) {
    super.setButtonType(type)
    isToggle = type == .pushOnPushOff || type == .toggle || type == .onOff
  }

  override var title: String {
    didSet { if title != oldValue { segments?.sync() } }
  }
  override var image: NSImage? {
    didSet { if image !== oldValue { segments?.sync() } }
  }
  override var imagePosition: NSControl.ImagePosition {
    didSet { if imagePosition != oldValue { segments?.sync() } }
  }
  override var isEnabled: Bool {
    didSet { if isEnabled != oldValue { segments?.sync() } }
  }
  override var isHidden: Bool {
    didSet { if isHidden != oldValue { segments?.sync() } }
  }
  override var toolTip: String? {
    didSet { if toolTip != oldValue { segments?.sync() } }
  }
  override var contentTintColor: NSColor? {
    didSet { if contentTintColor != oldValue { segments?.sync() } }
  }

  /// Drawn pressed until then at least, so that a quick click shows too.
  private var pressedUntil = Date.distantPast
  /// The outline shows it pressed: while the mouse is down on it, and a moment after.
  var showsPressed: Bool { isHighlighted || Date() < pressedUntil }

  override func highlight(_ flag: Bool) {
    super.highlight(flag)
    if flag { pressedUntil = Date().addingTimeInterval(Self.shortestPress) }
    // Drawn now: while the button follows the mouse, AppKit draws nothing else in the window until it's let go.
    superview?.needsDisplay = true
    superview?.displayIfNeeded()
    let left = pressedUntil.timeIntervalSinceNow
    if !flag, left > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + left) { [weak self] in self?.superview?.needsDisplay = true }
    }
  }

  /// How long a click shows pressed at least.
  static let shortestPress: TimeInterval = 0.15

  /// A menu shown below the button as it's pressed, as a pop-up button shows its menu (Band's): its outline has the
  /// pop-up's chevron.
  var menuOnPress: NSMenu? {
    didSet { segments?.sync() }
  }

  override func mouseDown(with event: NSEvent) {
    guard menuOnPress != nil, isEnabled else { return super.mouseDown(with: event) }
    showMenu()
  }

  /// Pressed through Accessibility (VoiceOver, a test tool): a button with a menu shows it once the press has returned,
  /// the app brought forward first. Shown at once, the menu held the press until it closed, so its presser waited (and
  /// timed out), and with the app in the background the keys went to another app, not the menu.
  override func accessibilityPerformPress() -> Bool {
    guard menuOnPress != nil, isEnabled else { return super.accessibilityPerformPress() }
    if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    DispatchQueue.main.async { [weak self] in
      guard let self, self.isEnabled else { return }
      self.showMenu()
    }
    return true
  }

  /// The menu below the button's outline, the button pressed while it's open.
  func showMenu() {
    guard let menu = menuOnPress else { return }
    if let segments { return segments.showMenu(of: self) }
    let outline = superview ?? self
    highlight(true)
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: outline.isFlipped ? outline.bounds.height + 4 : -4), in: outline)
    highlight(false)
  }
}

/// A toolbar button with words, borderless, in an outline drawn here like macOS 13's toolbar border: lit while the
/// mouse is over it, filled while the button is on, darker while it's pressed; with a chevron at its right for a button
/// with a menu.
final class OutlinedToolbarItem: NSView {
  let button: ToolbarButton
  private let hasMenu: Bool
  private var trailing: NSLayoutConstraint?
  /// The mouse is over it.
  private(set) var hovering = false {
    didSet { if hovering != oldValue { needsDisplay = true } }
  }

  init(_ button: ToolbarButton) {
    self.button = button
    hasMenu = button.menuOnPress != nil
    super.init(frame: .zero)
    button.isBordered = false
    // The outline shows it on: not the cell too. A push-on-push-off cell's own on look (Max Decay's, Waterfall's)
    // drew its words and symbol darker than the outline's fill while it couldn't be used, all but hidden in dark mode.
    (button.cell as? NSButtonCell)?.showsStateBy = []
    button.translatesAutoresizingMaskIntoConstraints = false
    addSubview(button)
    let trailing = button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -chevronWidth)
    self.trailing = trailing
    NSLayoutConstraint.activate([
      button.leadingAnchor.constraint(equalTo: leadingAnchor),
      trailing,
      button.topAnchor.constraint(equalTo: topAnchor),
      button.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  /// The outline snug around the button, its chevron's room narrower too: for the narrowest title bar.
  var snug = false {
    didSet {
      guard snug != oldValue else { return }
      button.snug = snug
      trailing?.constant = -chevronWidth
      needsDisplay = true
    }
  }

  private var chevronWidth: CGFloat { hasMenu ? (snug ? 10 : 14) : 0 }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  override var allowsVibrancy: Bool { false }

  /// A press on the chevron is a press on the button.
  override func mouseDown(with event: NSEvent) {
    button.mouseDown(with: event)
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  override func mouseEntered(with event: NSEvent) { hovering = true }
  override func mouseExited(with event: NSEvent) { hovering = false }

  /// How full its outline is: pressed darkest, then on (lighter with the mouse over it), the mouse over it lightest.
  var fill: CGFloat {
    let lit = hovering && button.isEnabled
    if button.showsPressed { return 0.28 }
    if button.state == .on { return lit ? 0.19 : 0.14 }
    return lit ? 0.08 : 0
  }

  override func draw(_ dirtyRect: NSRect) {
    let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
    if fill > 0 {
      NSColor.labelColor.withAlphaComponent(fill).setFill()
      outline.fill()
    }
    NSColor.labelColor.withAlphaComponent(hovering && button.isEnabled ? 0.32 : 0.2).setStroke()
    outline.lineWidth = 1
    outline.stroke()
    guard chevronWidth > 0,
      let chevron = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
    else { return }
    let size = chevron.size
    let place = NSRect(
      x: (bounds.maxX - chevronWidth - (snug ? 2 : 4) + (chevronWidth - size.width) / 2).rounded(),
      y: ((bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height)
    tinted(chevron, ToolbarLook.ink(for: button, tint: nil)).draw(in: place)
  }
}
