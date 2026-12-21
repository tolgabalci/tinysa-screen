import AppKit
import XCTest

@testable import TinySAScreen

/// The window's look: its line icons, the fills that tell a button's states apart, and its own menus' rows. Nothing is
/// shown.
@MainActor
final class LookTests: XCTestCase {
  /// These are of the app's own look, whatever this Mac's is: in macOS 26's the window's menus stay the system's.
  private var look = false

  override func setUp() async throws {
    try await super.setUp()
    look = ToolbarLook.glass
    ToolbarLook.glass = false
  }

  override func tearDown() async throws {
    ToolbarLook.glass = look
    try await super.tearDown()
  }

  /// How much of a 20-point icon's box its ink covers, drawn at two pixels a point.
  private func inked(_ image: NSImage) throws -> Double {
    let rep = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    rep.size = NSSize(width: 20, height: 20)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: 20, height: 20))
    NSGraphicsContext.restoreGraphicsState()
    var covered = 0.0
    for y in 0..<40 {
      for x in 0..<40 { covered += Double(rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) }
    }
    return covered / 1600
  }

  /// Every icon is a template on the 20-point grid and draws lines, not a blot: some ink, well under half its box.
  func testEveryIconDrawsThinLines() throws {
    for icon in LineIcon.allCases {
      let image = icon.image()
      XCTAssertTrue(image.isTemplate, "\(icon): a template, in whatever ink it's given")
      XCTAssertEqual(image.size, NSSize(width: 20, height: 20), "\(icon)")
      let covered = try inked(image)
      XCTAssertGreaterThan(covered, 0.03, "\(icon): something drawn")
      XCTAssertLessThan(covered, 0.45, "\(icon): lines, not a filled shape")
    }
  }

  /// An icon's stroke is the same at every size: a small chevron isn't a hairline.
  func testAnIconKeepsItsStrokeAtEverySize() throws {
    let small = try inked(LineIcon.chevronDown.image(10))
    let large = try inked(LineIcon.chevronDown.image(20))
    // Drawn into the same 20-point box: the small one's lines look twice as thick there, so it covers more.
    XCTAssertGreaterThan(small, large * 1.5)
  }

  /// The toolbar's names for its pictures each have an icon of the app's own.
  func testTheToolbarsNamesHaveIcons() {
    for name in [
      "record.circle", "stop.fill", "cursorarrow.rays", "pencil.tip", "water.waves", "arrow.counterclockwise",
      "backward", "chart.xyaxis.line", "eraser", "sidebar.right", "antenna.radiowaves.left.and.right", "film",
      "pause.fill", "play.fill", "square.and.arrow.down",
    ] {
      XCTAssertNotNil(LineIcon.named(name), name)
      XCTAssertEqual(ToolbarLook.symbol(name)?.isTemplate, true, name)
    }
  }

  /// A button's fills tell its states apart, in light and dark: none at rest, then the pointer over it, on, on with
  /// the pointer over it, and pressed, each more than the one before.
  func testTheFillsTellTheStatesApart() {
    for dark in [false, true] {
      let rest = Look.fill(on: false, hovering: false, pressed: false, dark: dark)
      let hover = Look.fill(on: false, hovering: true, pressed: false, dark: dark)
      let on = Look.fill(on: true, hovering: false, pressed: false, dark: dark)
      let onHover = Look.fill(on: true, hovering: true, pressed: false, dark: dark)
      let pressed = Look.fill(on: true, hovering: true, pressed: true, dark: dark)
      XCTAssertEqual(rest, 0, "no fill at rest")
      XCTAssertLessThan(rest, hover)
      XCTAssertLessThan(hover, on)
      XCTAssertLessThan(on, onHover)
      XCTAssertLessThan(onHover, pressed)
    }
  }

  /// A toolbar button is as tall as the toolbar's buttons are, square with its picture alone, and wider with words, a
  /// menu's chevron and less snug.
  func testAToolbarButtonsSize() {
    let button = ToolbarButton()
    button.title = "Waterfall"
    button.image = ToolbarLook.symbol("water.waves")
    button.imagePosition = .imageLeading
    button.font = ToolbarLook.font
    let worded = button.intrinsicContentSize
    XCTAssertEqual(worded.height, ToolbarLook.height)
    button.imagePosition = .imageOnly
    XCTAssertEqual(button.intrinsicContentSize, NSSize(width: ToolbarLook.height, height: ToolbarLook.height))
    XCTAssertGreaterThan(worded.width, ToolbarLook.height + 40)
    button.snug = true
    XCTAssertLessThan(button.intrinsicContentSize.width, ToolbarLook.height)
    button.snug = false
    button.imagePosition = .imageLeading
    let plain = OutlinedToolbarItem(button).fittingSize.width
    let menued = ToolbarButton()
    menued.title = "Waterfall"
    menued.image = ToolbarLook.symbol("water.waves")
    menued.imagePosition = .imageLeading
    menued.font = ToolbarLook.font
    menued.menuOnPress = NSMenu()
    XCTAssertGreaterThan(OutlinedToolbarItem(menued).fittingSize.width, plain, "room for the chevron")
  }

  // MARK: Menus

  /// What a row passes on.
  private final class PassedOn: NSResponder {
    var keys: [UInt16] = []
    override func keyDown(with event: NSEvent) { keys.append(event.keyCode) }
    override func keyUp(with event: NSEvent) { keys.append(event.keyCode) }
  }

  private final class Target: NSObject, NSMenuDelegate {
    var chosen: [String] = []
    var filled = 0
    @objc func choose(_ item: NSMenuItem) { chosen.append(item.title) }

    func menuNeedsUpdate(_ menu: NSMenu) {
      filled += 1
      menu.removeAllItems()
      for title in ["Labels", "A Longer Choice Than The Others", "Box"] {
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
      }
      menu.addItem(.separator())
    }
  }

  /// A menu that takes the look keeps its own delegate filling it, and every item gets a row, all one width, wide
  /// enough for the longest.
  func testAMenuKeepsItsDelegateAndGetsRows() throws {
    let target = Target()
    let menu = NSMenu()
    menu.delegate = target
    MenuLook.adopt(menu)
    let keeper = try XCTUnwrap(menu.delegate as? MenuKeeper)
    XCTAssertTrue(keeper.inner === target)
    keeper.menuNeedsUpdate(menu)
    XCTAssertEqual(target.filled, 1, "filled by its own delegate")
    let rows = menu.items.compactMap { $0.view as? MenuRow }
    XCTAssertEqual(rows.count, 3, "a row for each item, none for the line between")
    XCTAssertEqual(Set(rows.map(\.frame.width)).count, 1, "one width")
    XCTAssertEqual(rows[0].frame.height, MenuLook.rowHeight)
    XCTAssertGreaterThanOrEqual(rows[0].frame.width, rows[1].wanted(for: menu.items[1]))
    // Taken again, as each time its button is pressed: the same keeper, its delegate still the menu's own.
    MenuLook.adopt(menu)
    XCTAssertTrue(menu.delegate === keeper)
    XCTAssertTrue(keeper.inner === target)
  }

  /// Letting go over a row does what the item does, once, and a row that can't be used does nothing.
  func testLettingGoOverARowChoosesIt() throws {
    _ = NSApplication.shared  // a menu sends its items' actions through the app
    let target = Target()
    let menu = NSMenu()
    menu.autoenablesItems = false
    for title in ["Labels", "Box"] {
      let item = NSMenuItem(title: title, action: #selector(Target.choose(_:)), keyEquivalent: "")
      item.target = target
      menu.addItem(item)
    }
    menu.items[1].isEnabled = false
    MenuLook.adopt(menu)
    let up = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 0))
    try XCTUnwrap(menu.items[0].view as? MenuRow).mouseUp(with: up)
    try XCTUnwrap(menu.items[1].view as? MenuRow).mouseUp(with: up)
    XCTAssertEqual(target.chosen, ["Labels"])
  }

  /// Accessibility can press a row and read its name, its checkmark and whether it can be used, as a system row's. A
  /// press does what a click does, once. The menu closed with nothing chosen before (1.8.1).
  func testAccessibilityPressesARow() throws {
    _ = NSApplication.shared
    let target = Target()
    let menu = NSMenu()
    menu.autoenablesItems = false
    func item(_ title: String, _ item: NSMenuItem? = nil) -> NSMenuItem {
      let item = item ?? NSMenuItem(title: title, action: #selector(Target.choose(_:)), keyEquivalent: "")
      item.target = target
      return item
    }
    let (plain, on, off, inner) = (item("Labels"), item("Box"), item("Off"), item("Freeze"))
    on.state = .on
    off.isEnabled = false
    let dot = item("Trace 1", DotMenuItem(title: "Trace 1", action: nil, keyEquivalent: ""))
    dot.submenu = NSMenu()
    dot.submenu?.addItem(inner)
    for item in [plain, on, off, dot] { menu.addItem(item) }
    MenuLook.adopt(menu)
    // What another program is told, which has no newer names in AppKit.
    func actions(_ item: NSMenuItem) -> [String] {
      item.perform(NSSelectorFromString("accessibilityActionNames"))?.takeUnretainedValue() as? [String] ?? []
    }
    func value(_ item: NSMenuItem, _ attribute: String) -> Any? {
      item.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: attribute)?.takeUnretainedValue()
    }
    for item in [plain, on, off, dot, inner] {
      XCTAssertTrue(item.view is MenuRow, item.title)
      XCTAssertTrue(actions(item).contains(kAXPressAction), "\(item.title) offers a press")
      XCTAssertEqual(item.accessibilityTitle(), item.title)
      XCTAssertEqual(item.isAccessibilityEnabled(), item !== off, item.title)
      XCTAssertEqual(value(item, kAXEnabledAttribute) as? Bool, item !== off, item.title)
      XCTAssertEqual(value(item, kAXMenuItemMarkCharAttribute) != nil, item === on, "\(item.title): its checkmark")
    }
    for item in [on, off, inner] {
      _ = item.accessibilityPerformPress()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    XCTAssertEqual(target.chosen, ["Box", "Freeze"], "each once, and not the one that's off")
    // With no row, as in macOS 26's look and the menu bar, the item is the system's.
    plain.view = nil
    let system = NSMenuItem(title: "Labels", action: nil, keyEquivalent: "")
    XCTAssertEqual(actions(plain), actions(system))
  }

  /// The row the keyboard is on takes the keyboard, and Return, Enter and Space choose it as a click does, once. AppKit
  /// gives those keys to the open menu's first responder when the item has a view, and makes the row that only if it
  /// accepts it: before, the keys were lost and the menu stayed open with nothing chosen (1.8.1). Only the highlighted
  /// row accepts, or the menu would open with its first row highlighted. Other keys go on to the menu, and a row that's
  /// off or opens a submenu chooses nothing.
  func testTheKeyboardChoosesTheHighlightedRow() throws {
    _ = NSApplication.shared
    func key(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], up: Bool = false) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.keyEvent(
          with: up ? .keyUp : .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 1, windowNumber: 0,
          context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
    }
    let cases: [(String, NSEvent, String, [String])] = [
      ("Return", try key(36), "Box", ["Box"]), ("Enter", try key(76, .numericPad), "Box", ["Box"]),
      ("Space", try key(49), "Box", ["Box"]), ("Shift-Return", try key(36, .shift), "Box", ["Box"]),
      ("Return let go", try key(36, up: true), "Box", []), ("Escape", try key(53), "Box", []),
      ("Down arrow", try key(125), "Box", []), ("Command-Return", try key(36, .command), "Box", []),
      ("Return on a row that's off", try key(36), "Off", []), ("Return on a submenu's row", try key(36), "More", []),
    ]
    for (how, event, on, chosen) in cases {
      let target = Target()
      let menu = NSMenu()
      menu.autoenablesItems = false
      for title in ["Labels", "Box", "Off", "More"] {
        let item = NSMenuItem(title: title, action: #selector(Target.choose(_:)), keyEquivalent: "")
        item.target = target
        menu.addItem(item)
      }
      menu.items[2].isEnabled = false
      menu.items[3].submenu = NSMenu()
      MenuLook.adopt(menu)
      let keeper = try XCTUnwrap(MenuLook.keeper(of: menu))
      let item = try XCTUnwrap(menu.items.first { $0.title == on })
      let row = try XCTUnwrap(item.view as? MenuRow)
      XCTAssertFalse(row.acceptsFirstResponder, "\(how): not before it's highlighted")
      keeper.menu(menu, willHighlight: item)
      XCTAssertEqual(row.acceptsFirstResponder, item.isEnabled, "\(how): the highlighted row takes the keyboard")
      let menuSide = PassedOn()
      row.nextResponder = menuSide  // the menu's side of the responder chain, which navigates
      if event.type == .keyDown { row.keyDown(with: event) } else { row.keyUp(with: event) }
      XCTAssertEqual(target.chosen, chosen, how)
      XCTAssertEqual(menuSide.keys, chosen.isEmpty ? [event.keyCode] : [], "\(how): passed on to the menu, or not")
    }
  }

  /// A row lets go of the keyboard as the highlight leaves it and as its menu closes or opens again, since a menu's window
  /// lasts from one opening to the next and keeps its first responder (1.8.1).
  func testARowLetsGoOfTheKeyboard() throws {
    _ = NSApplication.shared
    let menu = NSMenu()
    for title in ["Labels", "Box"] { menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: "")) }
    MenuLook.adopt(menu)
    let keeper = try XCTUnwrap(MenuLook.keeper(of: menu))
    let item = menu.items[1]
    let row = try XCTUnwrap(item.view as? MenuRow)
    // Its menu's window stands in for the menu's, never shown.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView?.addSubview(row)
    for (how, leave) in [
      ("the menu closed", { keeper.menuDidClose(menu) }), ("the menu opened", { keeper.menuWillOpen(menu) }),
      ("the highlight gone", { keeper.menu(menu, willHighlight: nil) }),
    ] as [(String, () -> Void)] {
      keeper.menu(menu, willHighlight: item)
      XCTAssertTrue(window.makeFirstResponder(row), how)
      leave()
      XCTAssertFalse(window.firstResponder === row, "\(how): the row let go of the keyboard")
      XCTAssertFalse(row.acceptsFirstResponder, "\(how): and doesn't take it again")
    }
  }

  /// The keeper remembers the row the pointer or the keyboard is on, for the row to draw itself chosen.
  func testTheKeeperKnowsTheRowToDrawChosen() throws {
    let menu = NSMenu()
    menu.addItem(NSMenuItem(title: "One", action: nil, keyEquivalent: ""))
    menu.addItem(NSMenuItem(title: "Two", action: nil, keyEquivalent: ""))
    MenuLook.adopt(menu)
    let keeper = try XCTUnwrap(MenuLook.keeper(of: menu))
    keeper.menu(menu, willHighlight: menu.items[1])
    XCTAssertTrue(keeper.highlighted === menu.items[1])
    keeper.menuDidClose(menu)
    XCTAssertNil(keeper.highlighted)
  }

  /// The row the pointer or the keyboard is on is on the theme colour's darker shade with white words and a white
  /// checkmark, dark on Yellow's, in both appearances, as a highlighted row is everywhere in the app's own look. It was
  /// grey up to 1.8.0.
  func testAHighlightedRowIsOnTheThemeColoursShade() throws {
    let was = Preferences.themeColor
    defer { Preferences.themeColor = was }
    Preferences.themeColor = .green
    let item = NSMenuItem(title: "Labels", action: nil, keyEquivalent: "l")
    item.state = .on
    for (look, shade) in [(NSAppearance.Name.aqua, (77, 160, 51)), (.darkAqua, (67, 147, 42))] {
      let row = MenuRow(frame: NSRect(x: 0, y: 0, width: 200, height: MenuLook.rowHeight))
      for highlighted in [true, false] {
        row.pictured = (item, highlighted)
        let pixels = try drawnOnGrey(row, look)
        let shaded = pixels.filter { abs($0.0 - shade.0) <= 2 && abs($0.1 - shade.1) <= 2 && abs($0.2 - shade.2) <= 2 }
        let white = pixels.filter { min($0.0, $0.1, $0.2) >= 245 }
        if highlighted {
          XCTAssertGreaterThan(shaded.count, pixels.count / 2, "\(look): the row on the shade")
          XCTAssertGreaterThan(white.count, 40, "\(look): its words and mark white")
        } else {
          XCTAssertEqual(shaded.count, 0, "\(look): a row that isn't highlighted has no fill")
        }
      }
    }
    // On Yellow's shade, where white stands 2 to 1, they're dark.
    Preferences.themeColor = .yellow
    for look in [NSAppearance.Name.aqua, .darkAqua] {
      let row = MenuRow(frame: NSRect(x: 0, y: 0, width: 200, height: MenuLook.rowHeight))
      row.pictured = (item, true)
      let pixels = try drawnOnGrey(row, look)
      XCTAssertEqual(pixels.filter { min($0.0, $0.1, $0.2) >= 245 }.count, 0, "\(look): nothing white on Yellow")
      XCTAssertGreaterThan(pixels.filter { max($0.0, $0.1, $0.2) <= 40 }.count, 40, "\(look): its words and mark dark")
    }
  }

  /// `view`'s pixels in sRGB, two a point, drawn in `look` over a mid grey, which no row draws.
  private func drawnOnGrey(_ view: NSView, _ look: NSAppearance.Name) throws -> [(Int, Int, Int)] {
    let width = Int(view.bounds.width) * 2
    let height = Int(view.bounds.height) * 2
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: 2, y: 2)
    let graphics = NSGraphicsContext(cgContext: context, flipped: false)
    view.appearance = NSAppearance(named: look)
    NSAppearance(named: look)?.performAsCurrentDrawingAppearance {
      view.displayIgnoringOpacity(view.bounds, in: graphics)
    }
    let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    return (0..<(width * height)).map { (Int(bytes[$0 * 4]), Int(bytes[$0 * 4 + 1]), Int(bytes[$0 * 4 + 2])) }
  }

  /// A row shows its item's shortcut as menus do, and a band's span in the lighter ink.
  func testARowsWords() {
    let item = NSMenuItem(title: "Stop & Save Recording", action: nil, keyEquivalent: "r")
    item.keyEquivalentModifierMask = [.command, .option]
    XCTAssertEqual(MenuLook.keyText(item), "⌥⌘R")
    XCTAssertNil(MenuLook.keyText(NSMenuItem(title: "None", action: nil, keyEquivalent: "")))
    let band = NSMenuItem(title: "915 MHz", action: nil, keyEquivalent: "")
    let title = NSMutableAttributedString(string: "915 MHz")
    title.append(
      NSAttributedString(string: "   902–928 MHz", attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
    band.attributedTitle = title
    let words = MenuLook.words(band, ink: .red, lighter: .blue)
    XCTAssertEqual(words.string, "915 MHz   902–928 MHz")
    XCTAssertEqual(words.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, .red)
    XCTAssertEqual(words.attribute(.foregroundColor, at: 12, effectiveRange: nil) as? NSColor, .blue)
    XCTAssertEqual((words.attribute(.font, at: 12, effectiveRange: nil) as? NSFont)?.pointSize, Look.textSize)
  }

  /// Settings has a page for every section, each with a name and an icon.
  func testSettingsSections() {
    XCTAssertEqual(
      SettingsSection.allCases.map(\.name),
      ["Appearance", "Recording", "GIFs", "Peaks", "Peak Sounds", "Recommended Setup", "Device", "Bands", "Clicks"])
    XCTAssertEqual(Set(SettingsSection.allCases.map(\.icon)).count, SettingsSection.allCases.count)
  }
}
