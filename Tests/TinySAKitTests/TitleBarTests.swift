import Foundation
import XCTest

@testable import TinySAKit

final class TitleBarTests: XCTestCase {
  /// The title names the version the build writes in the app's Info.plist: the repository's VERSION, put in the
  /// template's @VERSION@ (scripts/build-app.sh).
  func testTheTitleNamesTheVersionTheBuildWrites() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let version = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let template = try String(contentsOf: root.appendingPathComponent("Resources/Info.plist"), encoding: .utf8)
    let plist = template.replacingOccurrences(of: "@NAME@", with: Edition.name)
      .replacingOccurrences(of: "@VERSION@", with: version)
      .replacingOccurrences(of: "@BUILD@", with: "1")
    let info = try XCTUnwrap(
      PropertyListSerialization.propertyList(from: Data(plist.utf8), format: nil) as? [String: Any])
    XCTAssertEqual(TitleBar.title(info), "\(Edition.name) v\(version)")
  }

  /// Run from source, without a bundle, the app has no Info.plist: just its name.
  func testWithoutAVersionJustTheName() {
    XCTAssertEqual(TitleBar.title(nil), Edition.name)
    XCTAssertEqual(TitleBar.title([:]), Edition.name)
    XCTAssertEqual(TitleBar.title(["CFBundleName": Edition.name, "CFBundleShortVersionString": ""]), Edition.name)
  }

  /// Short of room, the title is the name over the version, in the tagline's place. What programs do with the tinySA
  /// stays the subtitle.
  func testTheShortTitleIsTheNameOverTheVersion() {
    let short = TitleBar.compact(title: "\(Edition.name) v1.8.0", subtitle: TitleBar.tagline)
    XCTAssertEqual(short.title, Edition.name)  // the download's + stays
    XCTAssertEqual(short.subtitle, "v1.8.0")
    let recording = TitleBar.subtitle(recordingFor: ["sweep-logger.py"])
    XCTAssertEqual(
      TitleBar.compact(title: "\(Edition.name) v1.8.0", subtitle: recording).subtitle, "Recording for sweep-logger.py")
    let bare = TitleBar.compact(title: Edition.name, subtitle: TitleBar.tagline)
    XCTAssertEqual(bare.title, Edition.name)
    XCTAssertEqual(bare.subtitle, "", "no version to show, and no tagline")
    XCTAssertEqual(TitleBar.compact(title: "\(Edition.name) v1.8.0-beta 2", subtitle: "").title, Edition.name)
  }

  func testTheSubtitleIsTheTaglineUnlessAProgramRecords() {
    XCTAssertEqual(TitleBar.subtitle(recordingFor: []), "The big screen your tinySA deserves")
    XCTAssertEqual(
      TitleBar.subtitle(recordingFor: ["sweep-logger.py", "an agent"]), "Recording for sweep-logger.py, an agent")
  }
}
