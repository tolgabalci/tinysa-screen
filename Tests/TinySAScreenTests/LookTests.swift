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

  /// Return, Enter and Space on the highlighted row choose it, once, as the menu closes. Escape, a click elsewhere and
  /// a key from before the row was highlighted choose nothing. The calls come as AppKit makes them: the highlight taken
  /// off while the key, or already its release, is the event being handled, then the menu closed.
  func testTheKeyboardChoosesTheHighlightedRow() throws {
    _ = NSApplication.shared
    func key(_ type: NSEvent.EventType, _ code: UInt16, at time: TimeInterval) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: [], timestamp: time, windowNumber: 0, context: nil, characters: "",
          charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
    }
    let click = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 2, windowNumber: 0, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1))
    let cases: [(String, NSEvent, [String])] = [
      ("Return", try key(.keyDown, 36, at: 2), ["Box"]), ("Return let go", try key(.keyUp, 36, at: 2), ["Box"]),
      ("Enter", try key(.keyDown, 76, at: 2), ["Box"]), ("Space", try key(.keyDown, 49, at: 2), ["Box"]),
      ("Escape", try key(.keyDown, 53, at: 2), []), ("a click elsewhere", click, []),
      ("an older Return", try key(.keyDown, 36, at: 0.5), []),
    ]
    for (how, event, chosen) in cases {
      let target = Target()
      let menu = NSMenu()
      menu.autoenablesItems = false
      for title in ["Labels", "Box"] {
        let item = NSMenuItem(title: title, action: #selector(Target.choose(_:)), keyEquivalent: "")
        item.target = target
        menu.addItem(item)
      }
      MenuLook.adopt(menu)
      let keeper = try XCTUnwrap(MenuLook.keeper(of: menu))
      var now = try key(.keyDown, 125, at: 1)
      keeper.event = { now }
      keeper.menuWillOpen(menu)
      keeper.menu(menu, willHighlight: menu.items[1])
      now = event
      keeper.menu(menu, willHighlight: nil)
      XCTAssertEqual(target.chosen, [], "\(how): not before the menu has closed")
      keeper.menuDidClose(menu)
      keeper.menuDidClose(menu)
      XCTAssertEqual(target.chosen, chosen, how)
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
