import AppKit
import XCTest

@testable import TinySAScreen

/// A test run has settings of its own. Every `swift test` on a Mac has the same standard settings, the test runner's,
/// which stay from run to run: a run stopped midway left a theme colour there and the next run's toolbar tests
/// failed, and two runs at once changed each other's. So under tests the app's settings are a file in a temporary
/// folder, the run's alone, and every setting SwiftUI reads names that store.
final class TestSettingsTests: XCTestCase {
  func testARunsSettingsAreItsOwn() throws {
    XCTAssertFalse(Preferences.defaults === UserDefaults.standard)
    XCTAssertTrue(Preferences.defaults === TestSettings.own)
    let key = "probe-\(UUID().uuidString)"
    Preferences.defaults.set("here", forKey: key)
    defer { Preferences.defaults.removeObject(forKey: key) }
    XCTAssertEqual(Preferences.defaults.string(forKey: key), "here")
    XCTAssertNil(UserDefaults.standard.object(forKey: key), "nothing of it in the settings every run shares")
    // The file is in the temporary folder, under this run's own name.
    let folder = NSTemporaryDirectory() + "tinysa-screen-tests-\(getpid())"
    var isFolder: ObjCBool = false
    XCTAssertTrue(FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder) && isFolder.boolValue)
  }

  /// Every `@AppStorage` names the app's store: one that didn't would read the shared settings under tests, and the
  /// standard ones where the command line reads the app's.
  func testEverySwiftUISettingNamesTheStore() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Sources/TinySAScreen")
    var seen = 0
    for name in try FileManager.default.contentsOfDirectory(atPath: sources.path) where name.hasSuffix(".swift") {
      let text = try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
      for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
      where line.trimmingCharacters(in: .whitespaces).hasPrefix("@AppStorage(") {
        seen += 1
        XCTAssertTrue(line.contains("store: Preferences.defaults"), "\(name):\(number + 1)")
      }
    }
    XCTAssertGreaterThan(seen, 40)
  }

  /// No test names settings of its own plainly, which leaves a file in the user's Preferences after each run: up to 1.9.0,
  /// over 8,000 of them on one Mac. `ownSettings` names a file in the run's temporary folder.
  func testNoTestLeavesSettingsBehind() throws {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    for name in try FileManager.default.contentsOfDirectory(atPath: tests.path)
    where name.hasSuffix(".swift") && name != "TestSettingsTests.swift" {
      let text = try String(contentsOf: tests.appendingPathComponent(name), encoding: .utf8)
      XCTAssertFalse(text.contains("suiteName: \""), "\(name) names settings plainly")
    }
  }
}
