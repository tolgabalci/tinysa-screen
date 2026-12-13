import XCTest

@testable import TinySAKit

/// A GIF's comment read back from its file's start (`GIFComment`): what tinySA Screen writes there.
final class GIFCommentTests: XCTestCase {
  func testTheCommentIsReadFromTheFilesStart() {
    let comment = "tinySA Ultra+ ZS406 · 2026-12-12T10:42:07-08:00 to 2026-12-12T10:42:31-08:00 · tinySA Screen 1.8.0"
    // The header, its colours, the loop, the comment, before any image.
    let bytes = GIF.header(palette: [0, 0xFFFF_FFFF], width: 4, height: 4, loops: true, comment: comment)
    XCTAssertEqual(GIFComment.text(in: Data(bytes)), comment)
    XCTAssertEqual(GIFComment.text(in: Data(GIF.header(palette: [0], width: 4, height: 4, loops: false, comment: comment))), comment)
    XCTAssertNil(GIFComment.text(in: Data(GIF.header(palette: [0], width: 4, height: 4, loops: true, comment: nil))))
    XCTAssertNil(GIFComment.text(in: Data([1, 2, 3])), "not a GIF")
    XCTAssertNil(GIFComment.text(in: Data(bytes.prefix(40))), "cut short")
    // A comment longer than one block of 255 bytes comes back whole.
    let long = String(repeating: "a tinySA Ultra+ ZS406 on v1.4-345 · ", count: 30) + comment
    XCTAssertEqual(GIFComment.text(in: Data(GIF.header(palette: [0], width: 4, height: 4, loops: true, comment: long))), long)
    let recorded = GIFComment.recorded(in: long)
    XCTAssertEqual(recorded?.end.timeIntervalSince(recorded?.start ?? .distantPast), 24)
  }
}
