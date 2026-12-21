import AppKit
import ObjectiveC

/// The window's own menus in its look (`Look`): the toolbar buttons' menus, the side list's popups and its rows' menu,
/// and Settings' popups. Each is still an `NSMenu`, so the keyboard, VoiceOver, scrolling and the screen's edges work
/// as in any menu. The app draws the rows (`MenuRow`): the row under the pointer in a grey with round corners, the
/// checkmark at the right in the accent, shortcuts in the lighter ink. The menu bar's menus stay the Mac's.
@MainActor
enum MenuLook {
  /// A row's height, the room either side of the rows' fill, and inside it.
  static let rowHeight: CGFloat = 26
  static let inset: CGFloat = 5
  static let padding: CGFloat = 9
  /// The room at a row's right for its checkmark, or its submenu's chevron, and for a `DotMenuItem`'s dot before it.
  static let markWidth: CGFloat = 22
  static let dotWidth: CGFloat = 14
  static var font: NSFont { .systemFont(ofSize: Look.textSize) }
  static var keyFont: NSFont { .systemFont(ofSize: Look.smallTextSize) }

  private static let keeperKey = UnsafeRawPointer(UnsafeMutablePointer<UInt8>.allocate(capacity: 1))

  /// `menu` takes the look, its submenus too, now and each time it opens (its delegate still fills it first).
  /// In macOS 26's look the menus stay the system's, their checkmarks in the theme colour chosen for the app alone
  /// (`glassChecks`).
  static func adopt(_ menu: NSMenu) {
    let keeper: MenuKeeper
    if let kept = objc_getAssociatedObject(menu, keeperKey) as? MenuKeeper {
      keeper = kept
    } else {
      keeper = MenuKeeper()
      objc_setAssociatedObject(menu, keeperKey, keeper, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
    // Its own delegate (the Band menu's, a Trace menu's) goes on filling it, through the keeper.
    if menu.delegate !== keeper {
      keeper.inner = menu.delegate
      menu.delegate = keeper
    }
    dress(menu)
  }

  static func keeper(of menu: NSMenu?) -> MenuKeeper? {
    menu.flatMap { objc_getAssociatedObject($0, keeperKey) as? MenuKeeper }
  }

  /// Every item a row of the app's, all as wide as the widest needs. In macOS 26's look, the system's rows.
  static func dress(_ menu: NSMenu) {
    if ToolbarLook.glass { return glassChecks(menu) }
    var rows: [MenuRow] = []
    for item in menu.items where !item.isSeparatorItem {
      if let submenu = item.submenu { adopt(submenu) }
      if item is DotMenuItem, item.onStateImage !== dot() { item.onStateImage = dot() }
      if item.view == nil {
        let row = MenuRow(frame: NSRect(x: 0, y: 0, width: 120, height: rowHeight))
        row.autoresizingMask = [.width]
        item.view = row
        RowMenuItem.take(item)
      }
      guard let row = item.view as? MenuRow else { continue }
      row.toolTip = item.toolTip
      row.needsDisplay = true
      if !item.isHidden { rows.append(row) }
    }
    let width = max(rows.map { $0.wanted(for: $0.enclosingMenuItem) }.max() ?? 0, menu.minimumWidth, 120)
    for row in rows where row.frame.width != width || row.frame.height != rowHeight {
      row.setFrameSize(NSSize(width: width, height: rowHeight))
    }
  }

  /// In macOS 26's look, the system's menus with their checkmarks in a theme colour chosen for tinySA Screen alone
  /// (Settings › Appearance › Theme color), as every other option that's on is: the system drew them white. With
  /// macOS Theme Color they stay the system's, which shows on the system's highlight, itself in the Mac's colour.
  /// A `DotMenuItem` has its dot instead.
  static func glassChecks(_ menu: NSMenu) {
    let check = glassCheck(ThemeColor.chosen)
    for item in menu.items where !item.isSeparatorItem {
      if let submenu = item.submenu { adopt(submenu) }
      let mark = item is DotMenuItem ? dot() : check
      if item.onStateImage !== mark { item.onStateImage = mark }
    }
  }

  private static var dots: [String: NSImage] = [:]

  /// A `DotMenuItem`'s mark while it's on: a small dot in the theme colour, taken towards the ink until it stands 3 to
  /// 1 against the menu (`Look.checkmark`, as the checkmarks are), with a thin dark rim that keeps it in sight on a row
  /// highlighted in the same colour. Made again for another theme colour or look.
  static func dot() -> NSImage {
    let key = "\(ThemeColor.chosen) \(ToolbarLook.glass)"
    if let made = dots[key] { return made }
    let glass = ToolbarLook.glass
    let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
      // The system's menus in macOS 26's look are dark whatever the Mac's appearance.
      let fill = glass ? Look.legible(ThemeColor.color, on: NSColor(white: 0.17, alpha: 1)) : Look.checkmark
      let dot = NSBezierPath(ovalIn: NSRect(x: rect.midX - 3.5, y: rect.midY - 3.5, width: 7, height: 7))
      fill.setFill()
      dot.fill()
      NSColor(white: 0, alpha: 0.35).setStroke()
      dot.lineWidth = 0.75
      dot.stroke()
      return true
    }
    image.isTemplate = false
    image.accessibilityDescription = "On"
    dots[key] = image
    return image
  }

  /// The dot on a row the app's own menu highlights, in the row's words' colour (`colour`): the dot in the theme
  /// colour would stand on its own darker shade.
  static func dot(on colour: NSColor) -> NSImage {
    let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
      colour.setFill()
      NSBezierPath(ovalIn: NSRect(x: rect.midX - 3.5, y: rect.midY - 3.5, width: 7, height: 7)).fill()
      return true
    }
    image.accessibilityDescription = "On"
    return image
  }

  /// The system's own checkmark, as a menu item has it before it's given another.
  private static let systemCheck = NSMenuItem().onStateImage

  private static var checks: [ThemeColor: NSImage] = [:]

  /// The checkmark for `choice`: the system's for the Mac's own colour, else the system's symbol in the colour,
  /// taken towards white until it stands 3 to 1 against a menu in the dark.
  static func glassCheck(_ choice: ThemeColor, accent: NSColor = .controlAccentColor) -> NSImage? {
    // The Mac's own colour, chosen or by name (Blue on a Mac in blue): the system's check, as a check in the
    // highlight's own colour vanishes on the highlighted row.
    guard let colour = choice.fixed, !alike(colour, accent) else { return systemCheck }
    if let made = checks[choice] { return made }
    let legible = Look.legible(colour, on: NSColor(white: 0.17, alpha: 1))
    var ink = colour
    NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { ink = legible.usingColorSpace(.sRGB) ?? colour }
    // Drawn into a picture of its own, not a template: a symbol with palette colours is still a template, and the
    // system's menus drew it white (1.8.0, macOS 27).
    guard
      let symbol = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "On")?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
    else { return systemCheck }
    let image = NSImage(size: symbol.size, flipped: false) { rect in
      symbol.draw(in: rect)
      ink.set()
      rect.fill(using: .sourceIn)
      return true
    }
    image.isTemplate = false
    image.accessibilityDescription = "On"
    checks[choice] = image
    return image
  }

  /// Whether two colours are the same to the eye, in sRGB: each part within 0.08.
  static func alike(_ a: NSColor, _ b: NSColor) -> Bool {
    var parts: [[CGFloat]] = []
    NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
      parts = [a, b].compactMap { $0.usingColorSpace(.sRGB).map { [$0.redComponent, $0.greenComponent, $0.blueComponent] } }
    }
    guard parts.count == 2 else { return false }
    return zip(parts[0], parts[1]).allSatisfy { abs($0 - $1) <= 0.08 }
  }

  /// A menu item's shortcut as menus show it (⌥⌘R), or nil when it has none.
  static func keyText(_ item: NSMenuItem) -> String? {
    guard !item.keyEquivalent.isEmpty else { return nil }
    var modifiers = item.keyEquivalentModifierMask
    var key = item.keyEquivalent
    // An uppercase letter is the letter with Shift.
    if key.count == 1, key != key.lowercased(), key.lowercased() != key.uppercased() {
      modifiers.insert(.shift)
      key = key.lowercased()
    }
    return Shortcut(key, modifiers.intersection([.command, .option, .control, .shift])).text
  }

  /// A section's header in a menu, over the items it heads: the system's where macOS has one (14 and later), else an
  /// item that can't be chosen. Drawn small and in the lighter ink, never highlighted (`isHeader`).
  static func header(_ title: String) -> NSMenuItem {
    let item: NSMenuItem
    if #available(macOS 14.0, *) {
      item = .sectionHeader(title: title)
    } else {
      item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    }
    item.isEnabled = false
    item.representedObject = headerMark
    return item
  }
  static let headerMark = "tinySA Screen menu header"
  static let headerFont = NSFont.systemFont(ofSize: 11, weight: .semibold)

  /// Whether an item is a section's header (`header`).
  static func isHeader(_ item: NSMenuItem) -> Bool { item.representedObject as? String == headerMark }

  /// An item's words in the look's font and inks: its title, or its attributed title with what was grey in the
  /// lighter ink (a band's span after its name). A header's small, in the lighter ink.
  static func words(_ item: NSMenuItem, ink: NSColor, lighter: NSColor) -> NSAttributedString {
    if isHeader(item) {
      return NSAttributedString(string: item.title, attributes: [.font: headerFont, .foregroundColor: Look.secondary])
    }
    guard let given = item.attributedTitle, given.length > 0 else {
      return NSAttributedString(string: item.title, attributes: [.font: font, .foregroundColor: ink])
    }
    let words = NSMutableAttributedString(string: given.string, attributes: [.font: font, .foregroundColor: ink])
    given.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: given.length)) { colour, range, _ in
      if let colour = colour as? NSColor, colour != NSColor.labelColor, colour != NSColor.controlTextColor {
        words.addAttribute(.foregroundColor, value: lighter, range: range)
      }
    }
    return words
  }
}

/// A menu's delegate in its own delegate's place: it lets that one fill the menu, then dresses the items, and keeps which
/// row is the one to draw as chosen.
@MainActor
final class MenuKeeper: NSObject, NSMenuDelegate {
  weak var inner: NSMenuDelegate?
  /// The item the pointer or the keyboard is on.
  private(set) weak var highlighted: NSMenuItem?
  func menuNeedsUpdate(_ menu: NSMenu) {
    inner?.menuNeedsUpdate?(menu)
    MenuLook.dress(menu)
  }

  func menuWillOpen(_ menu: NSMenu) {
    inner?.menuWillOpen?(menu)
    highlighted = nil
    Self.letGoOfKeyboard(in: menu)
    // Again: the delegate may have changed its items' words as it opens (a Trace menu's note).
    MenuLook.dress(menu)
  }

  func menuDidClose(_ menu: NSMenu) {
    highlighted = nil
    Self.letGoOfKeyboard(in: menu)
    inner?.menuDidClose?(menu)
  }

  /// No row of `menu` keeps the keyboard once it isn't highlighted: a menu's window lasts from one opening to the next
  /// and keeps its first responder.
  static func letGoOfKeyboard(in menu: NSMenu) {
    for item in menu.items {
      guard let row = item.view as? MenuRow, let window = row.window, window.firstResponder === row else { continue }
      window.makeFirstResponder(nil)
    }
  }

  func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
    inner?.menu?(menu, willHighlight: item)
    let was = highlighted
    highlighted = item
    // The highlight gone (the pointer left the menu): the row it was on lets go of the keyboard too.
    if item == nil, let row = was?.view as? MenuRow, let window = row.window, window.firstResponder === row {
      window.makeFirstResponder(nil)
    }
    for changed in [was, item] { changed?.view?.needsDisplay = true }
  }

  // What this doesn't answer itself, the menu's own delegate does.
  override func responds(to selector: Selector!) -> Bool {
    super.responds(to: selector) || ((inner as? NSObject)?.responds(to: selector) ?? false)
  }

  override func forwardingTarget(for selector: Selector!) -> Any? {
    if let inner = inner as? NSObject, inner.responds(to: selector) { return inner }
    return super.forwardingTarget(for: selector)
  }
}

/// A menu item drawn by a `MenuRow`, for accessibility. AppKit leaves an item with a view to the view: it offers no
/// press, calls every item enabled, and a press closes the menu with nothing chosen. This one is pressed as the
/// system's are, and does what a click on its row does. With no row (macOS 26's look, the menu bar) it's the system's.
class RowMenuItem: NSMenuItem {
  /// A plain item becomes one of these in place, since the menus' owners make their items and keep hold of them. It
  /// has nothing stored of its own, so it's the same size. Another kind of item (a header) is left as it is.
  static func take(_ item: NSMenuItem) {
    guard object_getClass(item) === NSMenuItem.self else { return }
    object_setClass(item, RowMenuItem.self)
  }

  // What another program is told and asks for still comes through these three, which AppKit calls deprecated.
  @available(macOS, deprecated: 10.10)
  override func accessibilityActionNames() -> [NSAccessibility.Action] {
    view is MenuRow ? [.cancel, .press, .pick] : super.accessibilityActionNames()
  }

  /// The press is answered before it's done, as AppKit's is: what the item does may keep the app busy, as an alert does.
  @available(macOS, deprecated: 10.10)
  override func accessibilityPerformAction(_ action: NSAccessibility.Action) {
    guard let row = view as? MenuRow, [.press, .pick].contains(action), isEnabled, !hasSubmenu else {
      return super.accessibilityPerformAction(action)
    }
    DispatchQueue.main.async { row.choose() }
  }

  override func isAccessibilityEnabled() -> Bool { view is MenuRow ? isEnabled : super.isAccessibilityEnabled() }

  @available(macOS, deprecated: 10.10)
  override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
    if attribute == .enabled, view is MenuRow { return isEnabled }
    return super.accessibilityAttributeValue(attribute)
  }
}

/// A menu item whose mark while it's on is a small dot in the theme colour (`MenuLook.dot`), where a checkmark goes:
/// in the system's state column in macOS 26's look, beside a submenu's chevron in the app's own. Its state is the
/// item's own, so VoiceOver hears it checked. The one Traces button's traces that show.
final class DotMenuItem: RowMenuItem {}

/// A menu item's row, drawn by the app: an icon if the item has one, its words, its shortcut in the lighter ink, and at
/// the right a checkmark in the accent while it's on, or a chevron for a submenu. The row under the pointer, or the
/// one the keyboard is on, is on the theme colour's darker shade with round corners (`Look.selectionFill`), and all on
/// it is in the words' colour there (`Look.onSelection`, white but dark on Yellow): its words, its shortcut a little
/// less, its mark and its dot.
final class MenuRow: NSView {
  /// For pictures: drawn as the row under the pointer, and for an item that isn't in a menu.
  var pictured: (item: NSMenuItem, highlighted: Bool)?

  override var allowsVibrancy: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  /// The row the keyboard is on takes its keys. AppKit hands Return, Enter and Space to the open menu's first responder
  /// when the item under the keyboard has a view, rather than choosing the item, and makes the row first responder as
  /// it's highlighted only if the row accepts that. Otherwise the keys went to the item's own holder and were lost: the
  /// menu stayed open with nothing chosen. Only the highlighted row accepts: as the menu opens AppKit gives the keyboard
  /// to the first row that would, and highlights it.
  override var acceptsFirstResponder: Bool { pictured == nil && isHighlighted }
  override var focusRingType: NSFocusRingType {
    get { .none }
    set {}
  }

  /// Return, Enter and Space choose the row as a click does. Arrows, letters and Escape go on to the menu, and on a row
  /// that opens a submenu AppKit opens it.
  override func keyDown(with event: NSEvent) {
    guard Self.chooses(event), isHighlighted, let item = enclosingMenuItem, !item.hasSubmenu else {
      return super.keyDown(with: event)
    }
    choose()
  }

  /// Whether a key chooses the row: Return, Enter or Space, with no Command, Option or Control.
  static func chooses(_ event: NSEvent) -> Bool {
    event.type == .keyDown && [36, 49, 76].contains(event.keyCode)
      && event.modifierFlags.intersection([.command, .option, .control]).isEmpty
  }
  override func isAccessibilityElement() -> Bool { false }

  private var item: NSMenuItem? { pictured?.item ?? enclosingMenuItem }

  private var isHighlighted: Bool {
    if let pictured { return pictured.highlighted && !MenuLook.isHeader(pictured.item) }
    guard let item = enclosingMenuItem, item.isEnabled, !MenuLook.isHeader(item) else { return false }
    if let keeper = MainActor.assumeIsolated({ MenuLook.keeper(of: item.menu) }) { return keeper.highlighted === item }
    return item.isHighlighted
  }

  /// The width the row needs for `item`.
  func wanted(for item: NSMenuItem?) -> CGFloat {
    guard let item else { return 0 }
    return MainActor.assumeIsolated {
      var width = 2 * (MenuLook.inset + MenuLook.padding) + MenuLook.markWidth
      if item is DotMenuItem { width += MenuLook.dotWidth }
      width += CGFloat(item.indentationLevel) * 12
      if let image = item.image { width += image.size.width + 8 }
      width += ceil(MenuLook.words(item, ink: .black, lighter: .black).size().width)
      if let key = MenuLook.keyText(item) {
        width += 24 + ceil(NSAttributedString(string: key, attributes: [.font: MenuLook.keyFont]).size().width)
      }
      return width
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let item else { return }
    MainActor.assumeIsolated {
      let enabled = item.isEnabled
      let highlighted = isHighlighted  // only ever an enabled row
      let ink =
        highlighted ? Look.onSelection : enabled ? Look.text : Look.ink(0.9 * Look.dimmed, dark: 0.93 * Look.dimmed)
      let lighter = highlighted ? Look.onSelection.withAlphaComponent(0.8) : enabled ? Look.secondary : ink
      if highlighted {
        Look.selectionFill().setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: MenuLook.inset, dy: 0), xRadius: 6, yRadius: 6).fill()
      }
      var x = bounds.minX + MenuLook.inset + MenuLook.padding + CGFloat(item.indentationLevel) * 12
      if let image = item.image {
        let place = NSRect(
          x: x, y: bounds.midY - image.size.height / 2, width: image.size.width, height: image.size.height)
        tinted(image, ink).draw(
          in: pixelAligned(place), from: .zero, operation: .sourceOver, fraction: enabled ? 1 : Look.dimmed,
          respectFlipped: true, hints: nil)
        x += image.size.width + 8
      }
      let words = MenuLook.words(item, ink: ink, lighter: lighter)
      let size = words.size()
      words.draw(at: pixelAligned(NSRect(x: x, y: bounds.midY - size.height / 2, width: 0, height: 0)).origin)
      var right = bounds.maxX - MenuLook.inset - MenuLook.padding
      // The mark: a submenu's chevron, or a checkmark while the item is on (a dash while it's mixed).
      let mark: (LineIcon, NSColor)? =
        item.hasSubmenu
        ? (.chevronRight, lighter)
        : item.state == .on ? (.check, highlighted ? ink : Look.checkmark)
        : item.state == .mixed ? (.minus, highlighted ? ink : Look.checkmark) : nil
      if let (icon, colour) = mark {
        let picture = icon.image(item.hasSubmenu ? 12 : 16)
        let place = NSRect(
          x: right - picture.size.width + (item.hasSubmenu ? 2 : 0), y: bounds.midY - picture.size.height / 2,
          width: picture.size.width, height: picture.size.height)
        tinted(picture, enabled ? colour : ink).draw(
          in: pixelAligned(place), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      }
      right -= MenuLook.markWidth
      if item is DotMenuItem {
        // Its dot while it's on, before the chevron: the same place in every row, as a checkmark's.
        if item.state == .on {
          let dot = highlighted ? MenuLook.dot(on: ink) : MenuLook.dot()
          let place = NSRect(
            x: right - dot.size.width + 4, y: bounds.midY - dot.size.height / 2, width: dot.size.width,
            height: dot.size.height)
          dot.draw(
            in: pixelAligned(place), from: .zero, operation: .sourceOver, fraction: enabled ? 1 : Look.dimmed,
            respectFlipped: true, hints: nil)
        }
        right -= MenuLook.dotWidth
      }
      if let key = MenuLook.keyText(item) {
        let text = NSAttributedString(string: key, attributes: [.font: MenuLook.keyFont, .foregroundColor: lighter])
        let size = text.size()
        text.draw(
          at: pixelAligned(NSRect(x: right - size.width, y: bounds.midY - size.height / 2, width: 0, height: 0)).origin)
      }
    }
  }

  /// Let go over the row: the menu closes and the item does what it does. (A row with a submenu opens it instead, as
  /// the menu does by itself.)
  override func mouseUp(with event: NSEvent) { choose() }

  /// The menu closes and the item does what it does, for a click, a key and an accessibility press alike.
  func choose() {
    guard let item = enclosingMenuItem, item.isEnabled, !item.hasSubmenu, let menu = item.menu else { return }
    // The top menu, when this one is a submenu: all of them close.
    var top = menu
    while let above = top.supermenu { top = above }
    top.cancelTracking()
    menu.performActionForItem(at: menu.index(of: item))
  }
}

#if DEBUG
  /// A menu's rows as the app draws them, for pictures: in a frame that stands in for the system's (a menu can't be
  /// drawn without being shown), `highlighted` as the row under the pointer.
  final class MenuPicture: NSView {
    private var rows: [(view: NSView?, height: CGFloat)] = []
    static let edge: CGFloat = 5
    static let margin: CGFloat = 16

    init(_ menu: NSMenu, highlighted: Int?) {
      super.init(frame: .zero)
      MenuLook.dress(menu)
      let items = menu.items.filter { !$0.isHidden }
      let width = items.compactMap { ($0.view as? MenuRow)?.frame.width }.max() ?? 160
      var height = Self.edge
      for (i, item) in items.enumerated() {
        guard !item.isSeparatorItem else {
          rows.append((nil, 11))
          height += 11
          continue
        }
        let row = MenuRow(frame: NSRect(x: 0, y: 0, width: width, height: MenuLook.rowHeight))
        row.pictured = (item, highlighted == i)
        rows.append((row, MenuLook.rowHeight))
        addSubview(row)
        height += MenuLook.rowHeight
      }
      height += Self.edge
      setFrameSize(NSSize(width: width + 2 * Self.margin, height: height + 2 * Self.margin))
      var y = frame.height - Self.margin - Self.edge
      for row in rows {
        y -= row.height
        row.view?.setFrameOrigin(NSPoint(x: Self.margin, y: y))
      }
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func draw(_ dirtyRect: NSRect) {
      Look.window.setFill()
      bounds.fill()
      let menu = bounds.insetBy(dx: Self.margin, dy: Self.margin)
      let shape = NSBezierPath(roundedRect: menu, xRadius: 7, yRadius: 7)
      NSGraphicsContext.saveGraphicsState()
      let shadow = NSShadow()
      shadow.shadowColor = NSColor(white: 0, alpha: 0.3)
      shadow.shadowBlurRadius = 12
      shadow.shadowOffset = NSSize(width: 0, height: -4)
      shadow.set()
      Look.raised.setFill()
      shape.fill()
      NSGraphicsContext.restoreGraphicsState()
      Look.hairline.setStroke()
      shape.lineWidth = 1
      shape.stroke()
      // The lines between the groups, as the system draws them.
      var y = bounds.height - Self.margin - Self.edge
      for row in rows {
        y -= row.height
        guard row.view == nil else { continue }
        Look.hairline.setFill()
        NSRect(x: menu.minX + 14, y: (y + row.height / 2).rounded(), width: menu.width - 28, height: 1).fill()
      }
    }

    /// The picture, two pixels a point, in `look`.
    func image(_ look: NSAppearance.Name) -> CGImage? {
      appearance = NSAppearance(named: look)
      guard
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(bounds.width) * 2, pixelsHigh: Int(bounds.height) * 2,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0)
      else { return nil }
      rep.size = bounds.size
      guard let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
      var image: CGImage?
      NSAppearance(named: look)?.performAsCurrentDrawingAppearance {
        displayIgnoringOpacity(bounds, in: graphics)
        image = rep.cgImage
      }
      return image
    }
  }
#endif
