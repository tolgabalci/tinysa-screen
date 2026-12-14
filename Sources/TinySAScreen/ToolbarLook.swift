import AppKit
import MachO

/// The toolbar's look, in the app's own look (`Look`): buttons with no outline, their words and line icons in one
/// ink, bright while the window is the one in front and dimmer behind. A button fills while the pointer is over it,
/// more while it's on, most while it's pressed (`OutlinedToolbarItem`), and stays bare otherwise. The app draws all of
/// it, in macOS 13's title bar, so the look is the same on every macOS. In macOS 26's look (`glass`) the system draws
/// the buttons instead (`GlassSegments`).
@MainActor
enum ToolbarLook {
  /// The app has macOS 26's look, Liquid Glass: it runs on macOS 26 or later and the running program says it was built
  /// with that SDK or a later one (macOS gives a program the look of the SDK it says it was built with, and
  /// `LookChoice` starts the copy that says the one wanted). The toolbar's buttons are then segments of
  /// the system's own segmented controls, a group to a glass platter (`GlassSegments`), and the window's content runs
  /// under its title bar. Otherwise the app's own look, drawn here.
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

  /// The size of the toolbar's words: the system's own in macOS 26's look, the app's in its own.
  static var textSize: CGFloat { glass ? GlassSegments.textSize ?? 13 : Look.textSize }

  /// Digits of one width, so Stop's time doesn't jiggle as it counts.
  static var font: NSFont { .monospacedDigitSystemFont(ofSize: textSize, weight: .regular) }

  /// A button's height, and a button with its picture alone is as wide.
  static let height: CGFloat = 28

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

  /// The color of a control's words and icon: white on the accent while it's on, else its own tint (Stop's red), else
  /// bright in the window in front, dimmer behind; dimmer still while it can't be used.
  static func ink(for control: NSControl, tint: NSColor?) -> NSColor {
    guard (control as? ToolbarButton)?.drawnEnabled ?? control.isEnabled else { return dimmedInk }
    if (control.superview as? OutlinedToolbarItem)?.accented == true { return Look.onAccent }
    if let tint { return tint }
    return isInFront(control.window) ? Look.text : Look.secondary
  }

  /// The ink of a button that can't be used: see-through, so it draws fainter on whatever is under it.
  static let dimmedInk = Look.ink(0.9 * Look.dimmed, dark: 0.93 * Look.dimmed)

  /// The toolbar's icon for an SF Symbol's name: the symbol itself, as the system sizes it, in macOS 26's look, and one
  /// of the app's own line icons in its own.
  static func symbol(_ name: String) -> NSImage? {
    if glass { return NSImage(systemSymbolName: name, accessibilityDescription: nil) }
    if let icon = LineIcon.named(name) { return icon.image() }
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
      .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: textSize, weight: .light))
  }

  /// The toolbar's buttons drawn again: the window came in front or went behind. All the way down: the Trace buttons
  /// are in a row.
  static func redraw(_ toolbar: NSToolbar?) {
    func redraw(_ view: NSView) {
      view.needsDisplay = true
      view.subviews.forEach(redraw)
    }
    for item in toolbar?.items ?? [] { item.view.map(redraw) }
  }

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

/// A toolbar button's cell: its icon and its words laid out and drawn here, in the toolbar's ink. Nothing of AppKit's
/// own button is drawn, so the look doesn't change with the macOS it runs on.
final class InkedButtonCell: NSButtonCell {
  /// A click turns a toggle on or off, and leaves a button that acts as it was: AppKit turned any of them on, and a
  /// button drawn on shows it (1.8.0: Record stayed filled after a recording was stopped from the File menu).
  override func setNextState() {
    guard (controlView as? ToolbarButton)?.isToggle ?? true else { return }
    super.setNextState()
  }

  override func drawInterior(withFrame frame: NSRect, in controlView: NSView) {
    guard let button = controlView as? ToolbarButton else { return super.drawInterior(withFrame: frame, in: controlView) }
    MainActor.assumeIsolated {
      let ink = ToolbarLook.ink(for: button, tint: button.contentTintColor)
      let parts = button.parts(in: button.bounds)
      if let image = button.image, let place = parts.image {
        // On whole pixels: a line icon's strokes sit on quarter points, sharp at one and two pixels a point.
        tinted(image, ink).draw(
          in: pixelAligned(place), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      }
      if let place = parts.title {
        button.inkedTitle(ink).draw(at: pixelAligned(NSRect(origin: place, size: .zero)).origin)
      }
    }
  }

  override func drawBezel(withFrame frame: NSRect, in controlView: NSView) {}

  // The keyboard's focus: a ring around the whole button, its corners round as the button's fill.
  override func focusRingMaskBounds(forFrame cellFrame: NSRect, in controlView: NSView) -> NSRect {
    controlView.bounds
  }

  override func drawFocusRingMask(withFrame cellFrame: NSRect, in controlView: NSView) {
    let corner: CGFloat = controlView.bounds.height >= 28 ? 8 : 6
    NSBezierPath(roundedRect: controlView.bounds, xRadius: corner, yRadius: corner).fill()
  }
}

/// `rect` moved to the nearest whole pixel of what it's drawn into. A picture half a pixel off on a 1x screen has
/// every line across it blurred.
func pixelAligned(_ rect: NSRect) -> NSRect {
  guard let context = NSGraphicsContext.current?.cgContext else { return rect }
  let device = context.convertToDeviceSpace(rect.origin)
  let snapped = context.convertToUserSpace(CGPoint(x: device.x.rounded(), y: device.y.rounded()))
  return NSRect(origin: snapped, size: rect.size)
}

/// A toolbar button in the toolbar's ink, with no outline of its own: an icon, words, or both, a little room either
/// side. `OutlinedToolbarItem` around it shows the pointer over it, a press, and on.
class ToolbarButton: NSButton {
  override class var cellClass: AnyClass? {
    get { InkedButtonCell.self }
    set {}
  }

  /// Told as the pointer comes over the button and leaves it, in either look: by its item in the app's own, by
  /// its segment in macOS 26's (Last recording's preview).
  var pointerOver: ((Bool) -> Void)?
  /// Told as a press on it begins, in either look.
  var pressBegan: (() -> Void)?

  override init(frame: NSRect) {
    super.init(frame: frame)
    isBordered = false
    setButtonType(.momentaryChange)
    focusRingType = .exterior
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// Its colors as given, not blended into the title bar's.
  override var allowsVibrancy: Bool { false }

  /// The room between its icon and its words.
  static let gap: CGFloat = 6

  /// The room either side of what it shows: less in the narrowest title bar, and less before a menu's chevron.
  private var padding: (leading: CGFloat, trailing: CGFloat) {
    let side: CGFloat = snug ? 4 : 8
    return (side, menuOnPress == nil ? side : 3)
  }

  /// Whether it's drawn as a button that can be used: as it is, but for Last recording while a GIF is made.
  var drawnEnabled: Bool { isEnabled }
  /// Its segment laid out again (`GlassSegments`), in macOS 26's look: for what it places over the segment.
  func segmentLaidOut() {}

  /// Its words in `ink`.
  func inkedTitle(_ ink: NSColor) -> NSAttributedString {
    NSAttributedString(
      string: title, attributes: [.font: font ?? ToolbarLook.font, .foregroundColor: ink])
  }

  private var showsImage: Bool { image != nil && imagePosition != .noImage }
  private var showsTitle: Bool { imagePosition != .imageOnly && !title.isEmpty }
  private var imageSize: NSSize { image?.size ?? .zero }

  /// Where its icon and its words go in `bounds`: side by side, centered up and down.
  func parts(in bounds: NSRect) -> (image: NSRect?, title: NSPoint?) {
    var x = bounds.minX + padding.leading
    var imagePlace: NSRect?
    if showsImage {
      // A button with its picture alone: the picture in its middle.
      if !showsTitle { x = bounds.minX + (bounds.width - imageSize.width) / 2 }
      imagePlace = NSRect(
        x: x, y: bounds.minY + (bounds.height - imageSize.height) / 2, width: imageSize.width,
        height: imageSize.height)
      x += imageSize.width + Self.gap
    }
    guard showsTitle else { return (imagePlace, nil) }
    let text = inkedTitle(.black).size()
    return (imagePlace, NSPoint(x: x, y: bounds.minY + (bounds.height - text.height) / 2))
  }

  override var intrinsicContentSize: NSSize {
    guard showsTitle else {
      // Its picture alone: a square, narrower in the narrowest title bar.
      let width = snug ? ToolbarLook.height - 4 : ToolbarLook.height
      return NSSize(width: menuOnPress == nil ? width : width - 4, height: ToolbarLook.height)
    }
    var width = padding.leading + padding.trailing + ceil(inkedTitle(.black).size().width)
    if showsImage { width += imageSize.width + Self.gap }
    return NSSize(width: width, height: ToolbarLook.height)
  }

  /// Told when a button's width changed, or it was hidden or shown: the toolbar is fitted again (`AppDelegate`
  /// ignores what changes while it measures or fits). The words of a button changed as the analyzer was found, say,
  /// left the step taken at launch until the next resize (1.8.0: a step changed as the window came forward).
  static var widthChanged: (() -> Void)?
  private var widthTold: CGFloat?

  override func invalidateIntrinsicContentSize() {
    super.invalidateIntrinsicContentSize()
    let width = intrinsicContentSize.width
    if width != widthTold {
      widthTold = width
      Self.widthChanged?()
    }
  }

  override var title: String {
    didSet {
      guard title != oldValue else { return }
      invalidateIntrinsicContentSize()
      segments?.sync()
    }
  }

  override var image: NSImage? {
    didSet {
      if image?.size != oldValue?.size { invalidateIntrinsicContentSize() }
      if image !== oldValue { segments?.sync() }
    }
  }

  override var imagePosition: NSControl.ImagePosition {
    didSet {
      guard imagePosition != oldValue else { return }
      invalidateIntrinsicContentSize()
      segments?.sync()
    }
  }

  /// Less room either side of its words or picture: for the narrowest title bar.
  var snug = false {
    didSet { if snug != oldValue { invalidateIntrinsicContentSize() } }
  }

  // The fill around it shows it on, or pressed.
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

  override var isHidden: Bool {
    didSet {
      guard isHidden != oldValue else { return }
      segments?.sync()
      Self.widthChanged?()
    }
  }
  override var toolTip: String? {
    didSet { if toolTip != oldValue { segments?.sync() } }
  }
  override var contentTintColor: NSColor? {
    didSet { if contentTintColor != oldValue { segments?.sync() } }
  }

  override var isEnabled: Bool {
    didSet {
      guard isEnabled != oldValue else { return }
      superview?.needsDisplay = true
      segments?.sync()
    }
  }

  /// Drawn pressed until then at least, so that a quick click shows too.
  private var pressedUntil = Date.distantPast
  /// The fill shows it pressed: while the mouse is down on it, and a moment after.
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

  /// A menu shown below the button as it's pressed, as a pop-up button shows its menu (Band's): the button has a
  /// chevron after its words.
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

  /// The menu below the button, in the window's look, the button pressed while it's open.
  func showMenu() {
    guard let menu = menuOnPress else { return }
    if let segments { return segments.showMenu(of: self) }
    let around = superview ?? self
    MenuLook.adopt(menu)
    highlight(true)
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: around.isFlipped ? around.bounds.height + 4 : -4), in: around)
    highlight(false)
  }
}

/// What's around a toolbar button: nothing at rest, and a fill with round corners while the pointer is over it, most
/// while it's pressed, and the Mac's accent while the button is on (`accented`). A button with a menu has a chevron after its words. (The name
/// is from when the buttons had outlines.)
final class OutlinedToolbarItem: NSView {
  let button: ToolbarButton
  private let hasMenu: Bool
  private var trailing: NSLayoutConstraint?
  /// The mouse is over it.
  private(set) var hovering = false {
    didSet {
      guard hovering != oldValue else { return }
      needsDisplay = true
      button.pointerOver?(hovering)
    }
  }

  init(_ button: ToolbarButton) {
    self.button = button
    hasMenu = button.menuOnPress != nil
    super.init(frame: .zero)
    button.isBordered = false
    // The fill shows it on: not the cell too.
    (button.cell as? NSButtonCell)?.showsStateBy = []
    (button.cell as? NSButtonCell)?.highlightsBy = []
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

  /// Snug around the button, its chevron's room narrower too: for the narrowest title bar.
  var snug = false {
    didSet {
      guard snug != oldValue else { return }
      button.snug = snug
      trailing?.constant = -chevronWidth
      needsDisplay = true
    }
  }

  /// The chevron, 10 points across, and the room after it.
  private var chevronWidth: CGFloat { hasMenu ? (snug ? 11 : 14) : 0 }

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

  /// How much of the ink fills it: pressed most, then on (more with the mouse over it), the mouse over it least, and
  /// none at rest.
  var fill: CGFloat {
    Look.fill(
      on: button.state == .on, hovering: hovering && button.isEnabled, pressed: button.showsPressed,
      dark: Look.isDark(effectiveAppearance))
  }

  /// On, within reach, in the window in front: filled with the Mac's accent, its words and icon white. Behind, or out
  /// of reach, a button that's on keeps the grey.
  var accented: Bool { button.state == .on && button.isEnabled && ToolbarLook.isInFront(window) }

  override func draw(_ dirtyRect: NSRect) {
    let fill = self.fill
    if accented {
      Look.accentFill(hovering: hovering, pressed: button.showsPressed).setFill()
      let corner = Look.corner(height: bounds.height)
      NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner).fill()
    } else if fill > 0 {
      let dark = Look.isDark(effectiveAppearance)
      NSColor(srgbRed: dark ? 1 : 0, green: dark ? 1 : 0, blue: dark ? 1 : 0, alpha: fill).setFill()
      let corner = Look.corner(height: bounds.height)
      NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner).fill()
    }
    guard chevronWidth > 0 else { return }
    let chevron = LineIcon.chevronDown.image(10)
    let place = NSRect(
      x: bounds.maxX - chevronWidth, y: (bounds.height - chevron.size.height) / 2,
      width: chevron.size.width, height: chevron.size.height)
    let ink = !button.isEnabled ? ToolbarLook.dimmedInk : accented ? Look.onAccent : Look.secondary
    tinted(chevron, ink).draw(
      in: pixelAligned(place), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
  }
}
