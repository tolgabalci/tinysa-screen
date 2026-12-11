import XCTest

@testable import TinySAScreen

/// Which look a launch has (`LookChoice`), and that a program outside an app never hands over to another.
@MainActor
final class LookChoiceTests: XCTestCase {
  func testLiquidGlassShowsWhenItsOnTheMacIsDarkAndItCanBeHad() {
    XCTAssertTrue(LookChoice.wantsGlass(setting: true, macIsDark: true, canGlass: true))
    XCTAssertFalse(LookChoice.wantsGlass(setting: false, macIsDark: true, canGlass: true), "turned off in Settings")
    XCTAssertFalse(LookChoice.wantsGlass(setting: true, macIsDark: false, canGlass: true), "the Mac is light")
    XCTAssertFalse(LookChoice.wantsGlass(setting: true, macIsDark: true, canGlass: false), "a Mac before macOS 26")
  }

  /// The tests' program isn't in an app, as a debug build isn't: it has no other copy, Settings offers no choice of
  /// look, and nothing is handed over.
  func testAProgramOutsideAnAppHasNoOtherCopy() {
    XCTAssertNil(LookChoice.programsFolder)
    XCTAssertNil(LookChoice.otherCopy)
    XCTAssertFalse(LookChoice.restartChangesLook)
    if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LOOK_OFFERED"] == nil {
      XCTAssertFalse(LookChoice.offered)
      XCTAssertFalse(SettingsSection.shown.contains(.appearance))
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
