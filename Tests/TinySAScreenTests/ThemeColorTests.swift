import AppKit
import SwiftUI
import XCTest

@testable import TinySAScreen

/// Settings › Appearance › Theme color (`ThemeColor`): the Mac's own theme colour unless one of the Mac's palette
/// is chosen for tinySA Screen alone, and everything drawn in the theme colour follows the choice.
@MainActor
final class ThemeColorTests: XCTestCase {
  private var kept: [String: Any?] = [:]
  private var keptGlass = false
  private let keys = [
    Preferences.Key.themeColor, Preferences.Key.theme, Preferences.Key.peakColor, Preferences.Key.peakLabelColor,
  ]

  override func setUp() async throws {
    await MainActor.run {
      for key in keys { kept[key] = Preferences.defaults.object(forKey: key) }
      keptGlass = ToolbarLook.glass
    }
  }

  override func tearDown() async throws {
    await MainActor.run {
      for key in keys {
        if let value = kept[key] ?? nil { Preferences.defaults.set(value, forKey: key) } else { Preferences.defaults.removeObject(forKey: key) }
      }
      ToolbarLook.glass = keptGlass
    }
  }

  private func rgb(_ color: NSColor, dark: Bool = true) -> [Int] {
    var parts: [Int] = []
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
      let c = color.usingColorSpace(.sRGB)!
      parts = [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
    }
    return parts
  }

  /// A menu's checkmark is in the theme colour and can be seen: 3 to 1 against the menu in both appearances, for
  /// every choice and for the Mac's own. A colour that stands so already is itself (blue, in light), and one that
  /// doesn't keeps its hue, darker on the white menu (yellow stood 1.5 to 1) or lighter on the dark one.
  @MainActor func testAMenusCheckmarkCanBeSeenInEveryThemeColour() {
    func stands(dark: Bool) -> CGFloat {
      var ratio: CGFloat = 0
      NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
        ratio = Look.contrast(Look.checkmark, Look.raised)
      }
      return ratio
    }
    for choice in ThemeColor.allCases {
      Preferences.themeColor = choice
      for dark in [false, true] {
        XCTAssertGreaterThanOrEqual(stands(dark: dark), 2.99, "\(choice) \(dark ? "dark" : "light")")
      }
    }
    Preferences.themeColor = .blue
    XCTAssertEqual(rgb(Look.checkmark, dark: false), [0, 122, 255], "as it is where it can be seen")
    XCTAssertEqual(rgb(Look.checked, dark: false), [0, 122, 255])
    Preferences.themeColor = .yellow
    XCTAssertEqual(rgb(Look.checked, dark: false), [255, 199, 38], "a switch keeps the colour itself")
    XCTAssertEqual(rgb(Look.checkmark, dark: true), [255, 198, 0], "and so does the mark on the dark menu")
    let mark = rgb(Look.checkmark, dark: false)
    XCTAssertTrue(mark[0] > mark[1] && mark[1] > mark[2] && mark[0] < 255, "still yellow, darker: \(mark)")
  }

  /// The choices, in the menu's order: the Mac's own first, named for where it comes from, then the Mac's palette.
  func testTheChoices() {
    XCTAssertEqual(
      ThemeColor.allCases.map(\.name),
      ["macOS Theme Color", "Blue", "Purple", "Pink", "Red", "Orange", "Yellow", "Green", "Graphite"])
    XCTAssertNil(ThemeColor.macOS.fixed, "the Mac's own: whatever it is, followed as it changes")
    for choice in ThemeColor.allCases.dropFirst() { XCTAssertNotNil(choice.fixed, choice.rawValue) }
    XCTAssertEqual(rgb(ThemeColor.pink.fixed!), [247, 79, 158])
    XCTAssertEqual(rgb(ThemeColor.blue.fixed!), [0, 122, 255])
    XCTAssertEqual(rgb(ThemeColor.purple.fixed!, dark: false), [149, 61, 150], "as the Mac has it in light")
    XCTAssertEqual(rgb(ThemeColor.purple.fixed!, dark: true), [165, 80, 167], "and in dark")
    XCTAssertEqual(Preferences.Key.themeColor, "themeColor")
  }

  /// What's drawn in the theme colour takes the choice: a button that's on and a chosen row, the circles, the
  /// labels where their colour is Theme Color, a highlighted row of the side list. Back at the Mac's own, they're
  /// the Mac's again.
  func testEverythingInTheThemeColourFollowsTheChoice() {
    Preferences.themeColor = .orange
    let orange = [247, 130, 27]
    XCTAssertEqual(ThemeColor.chosen, .orange)
    XCTAssertEqual(rgb(ThemeColor.color), orange)
    XCTAssertEqual(rgb(Look.accentFill()), orange, "a toolbar button that's on, a chosen row")
    XCTAssertNotEqual(rgb(Look.accentFill(hovering: true)), orange, "lighter under the pointer")
    XCTAssertEqual(rgb(PeakOverlay().ringColor), orange, "the circles around the list's peaks")
    XCTAssertEqual(rgb(PeakColor.accent.color), orange, "the labels, where their colour is Theme Color")
    XCTAssertEqual(PeakColor.accent.gifColor, PeakColor.look(ThemeColor.orange.fixed!), "and in a GIF made now")
    XCTAssertEqual(rgb(ThemeColor.selection), [201, 96, 3], "a highlighted row in macOS 26's look: the shade the system gives it")
    XCTAssertEqual(rgb(ThemeColor.selection, dark: false), [217, 107, 10])
    XCTAssertEqual(rgb(PeakColor.cyan.color), rgb(PeakColor.cyan.color), "a fixed colour stays")
    XCTAssertEqual(rgb(Look.checked), orange, "a switch that's on and a checkmark, as every option that's on")

    Preferences.themeColor = .macOS
    XCTAssertEqual(rgb(ThemeColor.color), rgb(.controlAccentColor))
    XCTAssertEqual(rgb(Look.accentFill()), rgb(.controlAccentColor))
    XCTAssertEqual(rgb(PeakOverlay().ringColor), rgb(.controlAccentColor))
    XCTAssertEqual(rgb(Look.checked), rgb(.controlAccentColor))
    XCTAssertEqual(rgb(ThemeColor.selection), rgb(.selectedContentBackgroundColor))
  }

  /// In macOS 26's look a segment that's on has no colour set while the theme colour is the Mac's own, so the
  /// system keeps it to the Mac's, and has the choice's colour set once one is chosen. A button with a colour of
  /// its own (Stop's red) keeps it.
  func testGlassSegmentsTakeAChosenThemeColour() {
    Preferences.themeColor = .macOS
    let (first, second) = (ToolbarButton(), ToolbarButton())
    first.title = "Decay"
    second.title = "Waterfall"
    first.state = .on
    let segments = GlassSegments([first, second])
    XCTAssertNil(segments.selectedSegmentBezelColor, "the system's own, which follows the Mac")
    Preferences.themeColor = .green
    ThemeColor.changed()
    XCTAssertEqual(segments.selectedSegmentBezelColor.map { rgb($0) }, [98, 186, 70])
    first.contentTintColor = .systemRed
    segments.sync()
    XCTAssertEqual(segments.selectedSegmentBezelColor, .systemRed, "a button's own colour stands")
    first.contentTintColor = nil
    Preferences.themeColor = .macOS
    ThemeColor.changed()
    XCTAssertNil(segments.selectedSegmentBezelColor)
  }

  /// The peaks' picture is drawn again as the choice changes, its labels in the new colour.
  func testThePeaksAreDrawnAgainAsTheChoiceChanges() {
    Preferences.themeColor = .macOS
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
    let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: true)
    window.contentView = view
    let before = view.peakDraws
    Preferences.themeColor = .purple
    ThemeColor.changed()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    XCTAssertGreaterThan(view.peakDraws, before)
    XCTAssertFalse(window.isVisible, "never shown")
  }

  // MARK: Text selection

  /// The selection's fill of the text being typed in `field`, once it has the keyboard.
  private func selection(in field: NSTextField, of window: NSWindow) throws -> NSColor {
    window.makeFirstResponder(nil)
    XCTAssertTrue(window.makeFirstResponder(field))
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    return try XCTUnwrap(editor.selectedTextAttributes[.backgroundColor] as? NSColor)
  }

  /// Text selected in a text field of the app's is in the theme colour's own shade, as the system would give that
  /// colour (pale in light, dim in dark), each time a field begins editing (AppKit sets the system's afresh then),
  /// and as the choice changes while one is being typed in. With the Mac's own colour it's the system's.
  func testSelectedTextIsInTheThemeColoursShade() throws {
    let window = ThemedWindow(
      contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let field = NSTextField(string: "902.000")
    field.frame = NSRect(x: 20, y: 40, width: 200, height: 24)
    window.contentView?.addSubview(field)
    Preferences.themeColor = .orange
    XCTAssertEqual(rgb(try selection(in: field, of: window), dark: false), [253, 218, 187])
    XCTAssertEqual(rgb(try selection(in: field, of: window), dark: true), [137, 102, 71], "the second time too")
    // The choice changes while the field is being typed in.
    Preferences.themeColor = .blue
    ThemeColor.changed()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    XCTAssertEqual(rgb(try XCTUnwrap(editor.selectedTextAttributes[.backgroundColor] as? NSColor)), [63, 99, 139])
    XCTAssertNotNil(editor.selectedTextAttributes[.foregroundColor], "the words' own colour as the system set it")
    Preferences.themeColor = .macOS
    XCTAssertEqual(try selection(in: field, of: window), NSColor.selectedTextBackgroundColor, "the Mac's own: the system's")
    XCTAssertFalse(window.isVisible, "never shown")
    // Every choice has its shade, lighter than the colour in light and darker in dark.
    for choice in ThemeColor.allCases.dropFirst() {
      let shade = try XCTUnwrap(choice.fixedTextSelection, choice.rawValue)
      XCTAssertGreaterThan(rgb(shade, dark: false).reduce(0, +), rgb(shade, dark: true).reduce(0, +), choice.rawValue)
    }
    XCTAssertNil(ThemeColor.macOS.fixedTextSelection)
  }

  /// Every window of the app's gives the text being typed in it the colour, and so does a field in an alert, which
  /// is in a window of the system's.
  func testEveryTextFieldOfTheAppsHasTheThemedEditor() throws {
    XCTAssertTrue(SettingsWindow().make(on: NSRect(x: 0, y: 0, width: 1440, height: 900)) is ThemedWindow)
    let main: NSWindow = MainWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
    XCTAssertTrue(main is ThemedWindow)
    let picker: NSWindow = PickerWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
    XCTAssertTrue(picker is ThemedWindow)
    // A SwiftUI text field, as the editor's Save to and the band list's boxes are, has an editor of SwiftUI's own
    // (it takes no other): that one gets the colour.
    let host = NSHostingController(rootView: TextField("Folder", text: .constant("~/Desktop")).frame(width: 200))
    let hosted = ThemedWindow(contentViewController: host)
    hosted.contentView?.layoutSubtreeIfNeeded()
    func textField(in view: NSView?) -> NSTextField? {
      guard let view else { return nil }
      if let field = view as? NSTextField, field.isEditable { return field }
      for sub in view.subviews { if let found = textField(in: sub) { return found } }
      return nil
    }
    let swiftUIField = try XCTUnwrap(textField(in: hosted.contentView), "SwiftUI's text field is an NSTextField")
    Preferences.themeColor = .pink
    XCTAssertEqual(rgb(try selection(in: swiftUIField, of: hosted), dark: true), [137, 87, 110])
    XCTAssertEqual(rgb(try selection(in: swiftUIField, of: hosted), dark: true), [137, 87, 110], "each time it begins")
    // An alert's window isn't the app's: the field itself gives its editor the colour.
    Preferences.themeColor = .green
    let plain = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let field = ThemedTextField(string: "915 MHz")
    field.frame = NSRect(x: 20, y: 40, width: 200, height: 24)
    plain.contentView?.addSubview(field)
    XCTAssertEqual(rgb(try selection(in: field, of: plain), dark: true), [92, 118, 84])
  }

  // MARK: In Settings

  /// Appearance is the first section and the one Settings opens on.
  func testAppearanceIsTheFirstSection() {
    XCTAssertEqual(SettingsSection.allCases.first, .appearance)
    XCTAssertEqual(SettingsChoice().section, .appearance)
    XCTAssertEqual(
      SettingsSection.allCases, [.appearance, .recording, .gifs, .peaks, .sounds, .setup, .device, .bands, .clicks])
  }

  /// The three Peaks settings in Appearance are the Peaks section's own: a row in either sets the one value. In
  /// Appearance their names say they're the peaks'.
  func testThePeaksSettingsAreOneSettingInTwoPlaces() {
    let view = SettingsView(choice: SettingsChoice())
    Preferences.defaults.set(PeakColor.cyan.rawValue, forKey: Preferences.Key.peakColor)
    view.lineColorChoice.wrappedValue = PeakColor.green.rawValue
    XCTAssertEqual(Preferences.peakColor, .green, "the line colour the window reads")
    view.labelColorChoice.wrappedValue = PeakColor.white.rawValue
    XCTAssertEqual(Preferences.peakLabelColor, .white)
    view.labelColorChoice.wrappedValue = PeakColor.accent.rawValue
    XCTAssertEqual(Preferences.peakLabelColor, .accent)
    XCTAssertEqual(SettingsView.peaksLineColorName, "Peaks line color")
    XCTAssertEqual(SettingsView.peaksSideListTextSizeName, "Peaks side list text size")
    XCTAssertEqual(SettingsView.peaksLabelColorName, "Peaks label color")
    XCTAssertEqual(SettingsView.sideListTextSizeName, "Side list text size", "its short name in Peaks")
  }

  /// A popup's colour dots show in its menu in macOS 27's menus too, which hide items' pictures unless they ask
  /// (1.8.0: the Theme color menu had no dots in Liquid Glass).
  func testAPopupsColourDotsShowInItsMenu() {
    let choices = ThemeColor.allCases.map { PopupChoice($0.rawValue, $0.name, image: $0.swatch) }
    let menu = SettingPopup<String>.menu(choices, chosen: ThemeColor.macOS.rawValue, target: MenuTarget())
    XCTAssertTrue(menu.items.allSatisfy { $0.image != nil })
    #if compiler(>=6.4)
      if #available(macOS 27.0, *) { XCTAssertTrue(menu.items.allSatisfy { $0.preferredImageVisibility == .visible }) }
    #endif
  }

  /// In macOS 26's look the window's menus are the system's, their checkmarks in a theme colour chosen for the app
  /// alone (1.8.0: they were white), and the system's own with macOS Theme Color.
  func testGlassMenusCheckInTheThemeColor() {
    ToolbarLook.glass = true
    let menu = NSMenu()
    let item = menu.addItem(withTitle: "Labels", action: nil, keyEquivalent: "")
    item.state = .on
    let system = NSMenuItem().onStateImage
    Preferences.defaults.set(ThemeColor.green.rawValue, forKey: Preferences.Key.themeColor)
    MenuLook.adopt(menu)
    XCTAssertNil(item.view, "the system's row")
    XCTAssertNotNil(item.onStateImage)
    XCTAssertFalse(item.onStateImage === system, "the check in green")
    XCTAssertEqual(item.onStateImage?.isTemplate, false, "not a template, which the system's menus draw white")
    Preferences.defaults.set(ThemeColor.macOS.rawValue, forKey: Preferences.Key.themeColor)
    MenuLook.dress(menu)
    XCTAssertTrue(item.onStateImage === system, "the system's own with the Mac's colour")
    let blue = ThemeColor.blue.fixed!
    XCTAssertTrue(MenuLook.glassCheck(.blue, accent: blue) === system, "Blue on a Mac in blue: the system's own")
    XCTAssertFalse(MenuLook.glassCheck(.green, accent: blue) === system)
  }

  /// Words on the theme colour as the system draws them: dark on Yellow, white on the rest at full strength; on a
  /// highlighted row, the darker shade, white (1.8.0: always white on full strength, poor on Yellow).
  func testWordsOnTheThemeColorAreTheSystems() {
    for colour in ThemeColor.allCases where colour != .macOS {
      Preferences.defaults.set(colour.rawValue, forKey: Preferences.Key.themeColor)
      XCTAssertEqual(ThemeColor.takesDarkWords, colour == .yellow, "\(colour)")
      XCTAssertEqual(Look.onAccent == Look.darkOnAccent, colour == .yellow, "\(colour)")
      XCTAssertEqual(rgb(ThemeColor.selection), rgb(colour.fixedSelection!), "\(colour): rows on the darker shade")
    }
    XCTAssertTrue(ThemeColor.isYellow(ThemeColor.yellow.fixed!))
    XCTAssertFalse(ThemeColor.isYellow(ThemeColor.orange.fixed!))
    XCTAssertFalse(ThemeColor.isYellow(ThemeColor.green.fixed!))
  }

  /// One dot a colour, kept: the popup tells its pictures apart by which one it is, and a dot made afresh could take
  /// the place of the one before in memory and pass for it (1.8.0: Label color's Theme Color dot lagged a change).
  func testOneSwatchAColour() {
    XCTAssertTrue(ThemeColor.green.swatch === ThemeColor.green.swatch)
    XCTAssertFalse(ThemeColor.green.swatch === ThemeColor.yellow.swatch)
    Preferences.defaults.set(ThemeColor.yellow.rawValue, forKey: Preferences.Key.themeColor)
    XCTAssertTrue(PeakColor.accent.swatch === ThemeColor.yellow.swatch, "Theme Color's dot is the theme colour's")
    Preferences.defaults.set(ThemeColor.green.rawValue, forKey: Preferences.Key.themeColor)
    XCTAssertTrue(PeakColor.accent.swatch === ThemeColor.green.swatch)
  }

  /// The Theme row shows the theme in force and stores the one chosen.
  func testTheThemeRowStoresTheChoice() {
    Preferences.defaults.removeObject(forKey: Preferences.Key.theme)
    let view = SettingsView(choice: SettingsChoice())
    XCTAssertEqual(view.themeChoice.wrappedValue, Preferences.theme.rawValue)
    view.themeChoice.wrappedValue = AppTheme.light.rawValue
    XCTAssertEqual(Preferences.defaults.string(forKey: Preferences.Key.theme), "light")
    XCTAssertEqual(Preferences.theme, .light)
    XCTAssertEqual(Preferences.appearance, .light)
    XCTAssertFalse(Preferences.liquidGlass)
    view.themeChoice.wrappedValue = AppTheme.auto.rawValue
    XCTAssertEqual(Preferences.appearance, .system, "Auto: as the Mac is")
    XCTAssertTrue(SettingsView.themeTip(glassOffered: true).contains("restarts"))
    XCTAssertFalse(SettingsView.themeTip(glassOffered: false).contains("Liquid Glass"), "not named where it can't be had")
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))  // the restart's question isn't asked: no other copy
  }
}
