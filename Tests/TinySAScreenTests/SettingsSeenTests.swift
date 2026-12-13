import XCTest

@testable import TinySAScreen

/// The app's settings handler runs when one of the app's settings changes, and not when AppKit saves the window's
/// frame, which it does at every step of a drag by the title bar (`SettingsSeen`).
final class SettingsSeenTests: XCTestCase {
  func testTheFirstLookAndARealChangeCount() {
    var seen = SettingsSeen()
    let settings: [String: Any] = ["peakHold": true, "sideList": false, "peakWindow": 60]
    XCTAssertTrue(seen.changed(settings), "the first time: everything is new")
    XCTAssertFalse(seen.changed(settings))
    var changed = settings
    changed["peakWindow"] = 300
    XCTAssertTrue(seen.changed(changed))
    XCTAssertFalse(seen.changed(changed))
    changed["sideList"] = nil
    XCTAssertTrue(seen.changed(changed), "a setting removed (back to its default)")
    changed["gifSpeed"] = 10
    XCTAssertTrue(seen.changed(changed), "a setting added")
  }

  /// The window's saved frame changing, as it does all through a drag, isn't a change of the app's settings. Nor is
  /// any other key of AppKit's.
  func testAppKitsKeysDoNotCount() {
    var seen = SettingsSeen()
    var settings: [String: Any] = [
      "peakHold": true, "NSWindow Frame tinySA Screen": "-1300 200 1130 709 -3440 0 3440 1410 ",
    ]
    XCTAssertTrue(seen.changed(settings))
    for x in stride(from: -1290, through: 200, by: 10) {
      settings["NSWindow Frame tinySA Screen"] = "\(x) 200 1130 709 -3440 0 3440 1410 "
      XCTAssertFalse(seen.changed(settings), "the frame saved at \(x)")
    }
    settings["NSNavLastRootDirectory"] = "~/Movies"
    settings["NSToolbar Configuration tinySA Screen"] = ["TB Display Mode": 2]
    XCTAssertFalse(seen.changed(settings))
    settings[WindowPlace.key] = ["frame": "{{-1300, 200}, {1130, 709}}", "display": 2]
    XCTAssertFalse(seen.changed(settings), "the window's place, saved as a move ends")
    settings["peakHold"] = false
    XCTAssertTrue(seen.changed(settings), "one of the app's own, with AppKit's beside it")
  }

  /// A hold's level, written as it steps on the frames queue, reaches the settings on the main thread, so nothing
  /// that follows a settings change runs off it (it deadlocked the window in 1.8.0), and it's no settings change.
  func testAHoldsLevelIsWrittenOnTheMainThreadAndIsNoSettingsChange() throws {
    let path = NSTemporaryDirectory() + "settings-seen-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: path))
    defer {
      defaults.removePersistentDomain(forName: path)
      for file in [path, path + ".plist"] { try? FileManager.default.removeItem(atPath: file) }
    }
    var onMain: Bool?
    let observer = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification, object: defaults, queue: nil
    ) { _ in onMain = Thread.isMainThread }
    defer { NotificationCenter.default.removeObserver(observer) }
    var seen = SettingsSeen()
    XCTAssertTrue(seen.changed(defaults.dictionaryRepresentation()))
    let written = expectation(description: "written")
    DispatchQueue.global().async {
      AppDelegate.remember(20, Preferences.Key.attenuationHeld, defaults: defaults)
      AppDelegate.remember(-10, Preferences.Key.referenceHeld, defaults: defaults)
      DispatchQueue.main.async { written.fulfill() }
    }
    wait(for: [written], timeout: 5)
    XCTAssertEqual(defaults.double(forKey: Preferences.Key.attenuationHeld), 20)
    XCTAssertEqual(defaults.double(forKey: Preferences.Key.referenceHeld), -10)
    XCTAssertEqual(onMain, true, "the write, and so its notification, on the main thread")
    XCTAssertFalse(seen.changed(defaults.dictionaryRepresentation()), "a hold's level isn't a setting")
  }

  /// None of the app's own settings has a name AppKit's keys would hide: the settings it registers, as it
  /// registers them.
  func testNoSettingOfTheAppsBeginsWithNS() throws {
    final class Registered: UserDefaults {
      var keys: Set<String> = []
      override func register(defaults registrationDictionary: [String: Any]) {
        keys.formUnion(registrationDictionary.keys)
      }
    }
    let name = "SettingsSeenTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(Registered(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    Preferences.register(in: defaults)
    XCTAssertGreaterThan(defaults.keys.count, 20)
    for key in defaults.keys { XCTAssertFalse(key.hasPrefix("NS"), key) }
  }
}
