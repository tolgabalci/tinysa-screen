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
    XCTAssertNotEqual(rgb(Look.accent), orange, "checkmarks and switches keep the app's blue")

    Preferences.themeColor = .macOS
    XCTAssertEqual(rgb(ThemeColor.color), rgb(.controlAccentColor))
    XCTAssertEqual(rgb(Look.accentFill()), rgb(.controlAccentColor))
    XCTAssertEqual(rgb(PeakOverlay().ringColor), rgb(.controlAccentColor))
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

  // MARK: In Settings

  /// Appearance is the first section and the one Settings opens on.
  func testAppearanceIsTheFirstSection() {
    XCTAssertEqual(SettingsSection.allCases.first, .appearance)
    XCTAssertEqual(SettingsChoice().section, .appearance)
    XCTAssertEqual(
      SettingsSection.allCases, [.appearance, .recording, .gifs, .peaks, .setup, .bands, .clicks])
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
