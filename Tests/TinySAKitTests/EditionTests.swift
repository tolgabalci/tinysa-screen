import Foundation
import XCTest

@testable import TinySAKit

/// The app's two editions (`Edition`): the name and bundle ID kept in one place, for the program and its build scripts.
final class EditionTests: XCTestCase {
  private var root: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  }

  func testThisBuildsEdition() {
    #if STORE_EDITION
      XCTAssertEqual(Edition.current, .store)
    #else
      XCTAssertEqual(Edition.current, .download)
    #endif
    XCTAssertEqual(Edition.name, Edition.current.name)
    XCTAssertEqual(Edition.store.name, "tinySA Screen")
  }

  /// The download keeps its bundle ID, so its settings are found again and a new version takes the old one's place. The
  /// store's is another, so both can be installed, with no "tinysa" in it: a bundle ID can't change once it's in the
  /// store, and the app's name may have to.
  func testTheBundleIDs() {
    XCTAssertEqual(Edition.download.bundleIdentifier, "io.github.tolgabalci.tinysa-screen")
    XCTAssertEqual(Edition.store.bundleIdentifier, "com.tolgabalci.analyzerscreen")
  }

  #if !STORE_EDITION
    /// What programs know the app by isn't its name: a feeder says it lent the analyzer to "tinySA Screen", in the
    /// folder of that name, whatever the edition is called.
    func testWhatProgramsMatchOnStays() {
      XCTAssertEqual(Integration.ownName, "tinySA Screen")
      XCTAssertTrue(Integration.feedFolder.path.hasSuffix("Library/Caches/tinySA Screen"))
    }
  #endif

  /// The build scripts read the names and bundle IDs out of Edition.swift (scripts/edition.sh).
  func testTheBuildScriptsReadTheSame() throws {
    for edition in Edition.allCases {
      XCTAssertEqual(try script("\(edition)", "name"), edition.name)
      XCTAssertEqual(try script("\(edition)", "bundleIdentifier"), edition.bundleIdentifier)
    }
  }

  /// The store edition's program with the other look goes on in the app's sandbox after the hand-over (`LookChoice`),
  /// so it's signed to inherit it and nothing else: with entitlements of its own macOS stops it there. The app itself
  /// may use the tinySA's port, Downloads and the folders picked, kept as bookmarks, and has no network.
  func testTheStoreEditionsSigning() throws {
    func keys(_ file: String) throws -> Set<String> {
      let data = try Data(contentsOf: root.appendingPathComponent("packaging/store/\(file).entitlements"))
      let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Bool])
      XCTAssertFalse(plist.values.contains(false), file)
      return Set(plist.keys.map { $0.replacingOccurrences(of: "com.apple.security.", with: "") })
    }
    XCTAssertEqual(try keys("second-look"), ["app-sandbox", "inherit"])
    XCTAssertEqual(
      try keys("tinysa-screen"),
      [
        "app-sandbox", "device.serial", "files.downloads.read-write", "files.user-selected.read-write",
        "files.bookmarks.app-scope",
      ])
    let build = try String(contentsOf: root.appendingPathComponent("scripts/build-store.sh"), encoding: .utf8)
    XCTAssertTrue(
      build.contains("--identifier \"$IDENTIFIER\" --entitlements packaging/store/second-look.entitlements"), "signed with it")
    XCTAssertTrue(build.contains("scripts/check-store.sh \"$app\""), "and every app signed checked for it")
  }

  private func script(_ edition: String, _ what: String) throws -> String {
    let bash = Process()
    bash.executableURL = URL(fileURLWithPath: "/bin/bash")
    bash.arguments = ["-c", "source scripts/edition.sh; edition \(edition) \(what)"]
    bash.currentDirectoryURL = root
    let output = Pipe()
    bash.standardOutput = output
    try bash.run()
    let said = output.fileHandleForReading.readDataToEndOfFile()
    bash.waitUntilExit()
    return String(decoding: said, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// No message in the source names the app by hand: what's seen takes the name from `Edition`. The names that stay
  /// (folders, settings' keys, threads and files' marks) are listed.
  func testNoNameWrittenByHand() throws {
    let stay = [
      "NSToolbar", "setFrame", "panelReads", "headerMark", "thread.name", "DispatchQueue(label:", "hold 1", "ownName",
      "Library/Caches/tinySA Screen", "Pictures/tinySA Screen MCP", "tinySA Screen frames", "tinySA Screen GIF ",
    ]
    let sources = root.appendingPathComponent("Sources")
    let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    for case let file as URL in files where file.pathExtension == "swift" && file.lastPathComponent != "Edition.swift" {
      for (i, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
        let code = line.trimmingCharacters(in: .whitespaces)
        guard code.contains("tinySA Screen"), !code.hasPrefix("//"),
          !stay.contains(where: line.contains)
        else { continue }
        // The name in a comment after the code is fine.
        if let comment = code.range(of: " // "), !code[..<comment.lowerBound].contains("tinySA Screen") { continue }
        XCTFail("\(file.lastPathComponent):\(i + 1) names the app itself: \(code)")
      }
    }
  }
}
