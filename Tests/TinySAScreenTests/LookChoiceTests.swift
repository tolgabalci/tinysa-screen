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
    XCTAssertEqual(AppAppearance.allCases.map(\.name), ["System", "Light", "Dark"])
    let name = "tinysa-screen-tests-appearance-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    Preferences.register(in: defaults)
    XCTAssertEqual(defaults.string(forKey: Preferences.Key.appearance), "system")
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

  func testLiquidGlassIsOnUntilTurnedOff() throws {
    let name = "tinysa-screen-tests-look-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    Preferences.register(in: defaults)
    XCTAssertTrue(defaults.bool(forKey: Preferences.Key.liquidGlass))
  }

  /// The two copies' names are what `scripts/build-app.sh` puts in the app.
  func testTheCopiesNamesAreTheBuildScripts() throws {
    let script = try String(
      contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
    XCTAssertTrue(script.contains("Contents/MacOS/\(LookChoice.ownCopy)\""))
    XCTAssertTrue(script.contains("Contents/MacOS/\(LookChoice.glassCopy)\""))
  }
}
