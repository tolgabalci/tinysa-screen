import XCTest

/// A release stays a draft until the notarized app is in it: the Release workflow drafts it, and scripts/release.sh
/// uploads the notarized zip, then publishes, then updates the cask. With the release published by the workflow, the
/// download was its ad hoc signed build until release.sh had finished.
final class ReleaseFlowTests: XCTestCase {
  private func text(_ path: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
  }

  /// The scripts are public: none names a folder on anyone's own Mac. CI only builds, and the check script runs
  /// every test itself, then reads CI's own steps from the workflow, so the two can't drift apart.
  func testTheScriptsNameNoHomeFolder() throws {
    for script in ["check.sh", "build-app.sh", "install.sh", "release.sh", "live-check.py", "mcp-check.py",
      "standin-analyzer.py", "standin-feeder.py"]
    {
      let body = try text("scripts/\(script)")
      XCTAssertFalse(body.contains("/Users/"), script)
      XCTAssertFalse(body.contains(".claude"), script)
    }
    let check = try text("scripts/check.sh")
    let workflow = try text(".github/workflows/ci.yml")
    XCTAssertTrue(check.contains(".github/workflows/ci.yml"))
    XCTAssertTrue(workflow.contains("run: scripts/build-app.sh --zip"))
    XCTAssertFalse(check.contains("\nscripts/build-app.sh --zip\n"), "read from the workflow, not written again here")
    for step in ["swift test", "scripts/scenarios.sh --all", "python3 -m unittest discover -s integrations/python -v"] {
      XCTAssertTrue(check.contains("\"\(step)\""), step)
    }
  }

  func testTheWorkflowDraftsTheRelease() throws {
    let workflow = try text(".github/workflows/release.yml")
    let creates = workflow.components(separatedBy: "gh release create").dropFirst()
    XCTAssertEqual(creates.count, 1)
    // The command, with its continuation lines.
    let command = String(creates.first ?? "").components(separatedBy: "\n\n")[0]
    XCTAssertTrue(command.contains("--draft"), command)
    XCTAssertFalse(workflow.contains("--draft=false"), "published only by scripts/release.sh")
  }

  func testTheScriptPublishesOnlyAfterTheNotarizedUpload() throws {
    let script = try text("scripts/release.sh")
    func place(_ words: String) throws -> String.Index {
      try XCTUnwrap(script.range(of: words)?.lowerBound, "release.sh has no \"\(words)\"")
    }
    let stapled = try place("xcrun stapler staple")
    let upload = try place("gh release upload \"$TAG\" \"$ZIP\" --clobber")
    let publish = try place("gh release edit \"$TAG\" --draft=false")
    let cask = try place("Updating the Homebrew cask")
    XCTAssertLessThan(stapled, upload, "the zip uploaded has the ticket stapled in")
    XCTAssertLessThan(upload, publish, "published once the notarized zip is in the release")
    XCTAssertLessThan(publish, cask, "the cask points at a published release")
    // A release it has to make itself starts as a draft too.
    let created = try XCTUnwrap(script.range(of: "gh release create \"$TAG\"")).lowerBound
    XCTAssertTrue(script[created...].prefix(while: { $0 != "\n" }).contains("--draft"))
    XCTAssertLessThan(created, publish)
  }
}
