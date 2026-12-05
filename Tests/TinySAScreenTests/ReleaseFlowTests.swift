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
