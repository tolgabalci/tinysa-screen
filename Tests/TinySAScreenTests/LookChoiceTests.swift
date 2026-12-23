import XCTest

@testable import TinySAScreen

/// Which look a launch has (`LookChoice`), and that a program outside an app never hands over to another.
@MainActor
final class LookChoiceTests: XCTestCase {
  func testLiquidGlassShowsWhenItsOnAndItCanBeHad() {
    XCTAssertTrue(LookChoice.wantsGlass(setting: true, canGlass: true))
    XCTAssertFalse(LookChoice.wantsGlass(setting: false, canGlass: true), "turned off in Settings")
    XCTAssertFalse(LookChoice.wantsGlass(setting: true, canGlass: false), "a Mac before macOS 26")
  }

  /// Liquid Glass is always dark. The app's own look is light, dark or as the Mac is, as Settings has it.
  func testTheAppearanceWorn() throws {
    for chosen in AppAppearance.allCases {
      XCTAssertEqual(AppAppearance.worn(chosen: chosen, glass: true), .dark)
      XCTAssertEqual(AppAppearance.worn(chosen: chosen, glass: false), chosen)
    }
    XCTAssertNil(AppAppearance.system.appearance, "nothing set: the Mac's own, followed as it changes")
    XCTAssertEqual(AppAppearance.light.appearance?.name, .aqua)
    XCTAssertEqual(AppAppearance.dark.appearance?.name, .darkAqua)
  }

  /// A restart's question says what it does to a recording only while one is under way.
  func testTheRestartsNote() {
    XCTAssertEqual(AppDelegate.restartNote(recording: false), "")
    XCTAssertTrue(AppDelegate.restartNote(recording: true).contains("stops it and saves it"))
  }

  /// The tests' program isn't in an app, as a debug build isn't: it has no other copy, Settings offers no choice of
  /// look, and nothing is handed over.
  func testAProgramOutsideAnAppHasNoOtherCopy() {
    XCTAssertNil(LookChoice.programsFolder)
    XCTAssertNil(LookChoice.otherCopy)
    XCTAssertFalse(LookChoice.restartChangesLook)
    if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LOOK_OFFERED"] == nil {
      XCTAssertFalse(LookChoice.offered)
    }
    LookChoice.handOver()  // returns: still this program
  }

  // MARK: The theme

  /// Settings › Appearance › Theme, top to bottom: Liquid Glass first where it can be had, then Dark, Light and
  /// Auto, the Mac's own word for following it.
  func testTheThemesChoices() {
    XCTAssertEqual(AppTheme.choices(glassOffered: true).map(\.name), ["Liquid Glass (Dark)", "Dark", "Light", "Auto"])
    XCTAssertEqual(AppTheme.choices(glassOffered: false).map(\.name), ["Dark", "Light", "Auto"], "hidden where it can't be had")
    XCTAssertEqual(AppTheme.glass.appearance, .dark, "Liquid Glass is always dark")
    XCTAssertEqual(AppTheme.dark.appearance, .dark)
    XCTAssertEqual(AppTheme.light.appearance, .light)
    XCTAssertEqual(AppTheme.auto.appearance, .system, "as the Mac is, followed as it changes")
    XCTAssertEqual(AppTheme.allCases.filter(\.isGlass), [.glass])
  }

  /// The theme in force: what was chosen, and before any choice what a new user gets, Liquid Glass where it can
  /// be had and Auto elsewhere.
  func testTheThemeInForce() {
    func theme(_ stored: AppTheme?, glass: Bool? = nil, appearance: AppAppearance? = nil, offered: Bool) -> AppTheme {
      AppTheme.resolved(stored: stored, legacyGlass: glass, legacyAppearance: appearance, glassOffered: offered)
    }
    XCTAssertEqual(theme(nil, offered: true), .glass, "a new user on macOS 26")
    XCTAssertEqual(theme(nil, offered: false), .auto, "a new user where there's no Liquid Glass")
    for chosen in AppTheme.allCases {
      XCTAssertEqual(theme(chosen, glass: false, appearance: .light, offered: true), chosen, "a choice stands over the old settings")
    }
    XCTAssertEqual(theme(.glass, offered: false), .dark, "Liquid Glass chosen where it can't be had: dark, as it was")
    XCTAssertEqual(theme(.light, offered: false), .light)
  }

  /// The Liquid Glass switch and the Appearance choice of before come into the one theme, with nothing lost.
  func testTheTwoSettingsOfBeforeBecomeTheTheme() throws {
    func theme(glass: Bool?, appearance: AppAppearance?, offered: Bool) -> AppTheme {
      AppTheme.resolved(stored: nil, legacyGlass: glass, legacyAppearance: appearance, glassOffered: offered)
    }
    // Liquid Glass was on (or never touched) where it's offered: Liquid Glass, whatever Appearance said dimmed.
    XCTAssertEqual(theme(glass: true, appearance: .light, offered: true), .glass)
    XCTAssertEqual(theme(glass: nil, appearance: .system, offered: true), .glass)
    // Turned off: the Appearance chosen, System now named Auto.
    XCTAssertEqual(theme(glass: false, appearance: .light, offered: true), .light)
    XCTAssertEqual(theme(glass: false, appearance: .dark, offered: true), .dark)
    XCTAssertEqual(theme(glass: false, appearance: .system, offered: true), .auto)
    XCTAssertEqual(theme(glass: false, appearance: nil, offered: true), .auto)
    // No Liquid Glass to be had: the Appearance chosen, whatever the switch said.
    XCTAssertEqual(theme(glass: true, appearance: .dark, offered: false), .dark)
    XCTAssertEqual(theme(glass: nil, appearance: .light, offered: false), .light)
    XCTAssertEqual(theme(glass: true, appearance: nil, offered: false), .auto)

    // In the settings themselves: brought in once, where either was ever set, and never over a theme chosen.
    let name = "tinysa-screen-tests-theme-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    Preferences.register(in: defaults)
    XCTAssertNil(defaults.string(forKey: Preferences.Key.theme), "a new user: nothing written")
    XCTAssertNil(defaults.object(forKey: Preferences.Key.liquidGlass), "the old settings have no values of their own any more")
    XCTAssertNil(defaults.object(forKey: Preferences.Key.appearance))
    XCTAssertEqual(Preferences.theme(in: defaults, glassOffered: true), .glass)
    XCTAssertEqual(Preferences.theme(in: defaults, glassOffered: false), .auto)
    defaults.set(false, forKey: Preferences.Key.liquidGlass)
    defaults.set("light", forKey: Preferences.Key.appearance)
    Preferences.migrateTheme(in: defaults, glassOffered: true)
    XCTAssertEqual(defaults.string(forKey: Preferences.Key.theme), "light")
    defaults.set(true, forKey: Preferences.Key.liquidGlass)
    Preferences.migrateTheme(in: defaults, glassOffered: true)
    XCTAssertEqual(defaults.string(forKey: Preferences.Key.theme), "light", "once: the theme chosen stays")
    XCTAssertEqual(Preferences.theme(in: defaults, glassOffered: true), .light)
    XCTAssertEqual(defaults.string(forKey: Preferences.Key.themeColor), "macOS", "the theme colour starts as the Mac's own")
  }

  /// The two copies' names are what `scripts/app-bundle.sh` puts in the app.
  func testTheCopiesNamesAreTheBuildScripts() throws {
    let script = try String(
      contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/app-bundle.sh"), encoding: .utf8)
    XCTAssertTrue(script.contains("Contents/MacOS/\(LookChoice.ownCopy)\""))
    XCTAssertTrue(script.contains("Contents/MacOS/\(LookChoice.glassCopy)\""))
  }
}
