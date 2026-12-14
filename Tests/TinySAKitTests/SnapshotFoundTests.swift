import ImageIO
import XCTest

@testable import TinySAKit

/// What's worked out from a frame's pixels (`Snapshot.found`): once for all who look at the frame, and never kept past
/// a change to its pixels.
final class SnapshotFoundTests: XCTestCase {
  private func screen() throws -> Snapshot {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/screen-915.png")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil).flatMap(Snapshot.init))
  }

  /// A copy of a frame has the graph and trace rows its original found. A frame whose pixels change finds them again:
  /// with its graph's grid gone, there's no graph, and with the trace moved, its rows follow.
  func testWhatsFoundFollowsThePixels() throws {
    let original = try screen()
    let graph = try XCTUnwrap(Graph.find(on: original))
    let rows = graph.traceRows(on: original)
    let copy = original
    XCTAssertEqual(Graph.find(on: copy), graph)
    XCTAssertEqual(graph.traceRows(on: copy), rows)
    XCTAssertTrue(copy.found === original.found, "found once for both")
    XCTAssertEqual(copy, original)
    // The live trace moved: one column of the graph cleared, and a yellow pixel put high in it.
    var moved = original
    let column = try XCTUnwrap(rows.indices.first { (rows[$0] ?? 0) > graph.top + 20 })
    let x = graph.left + column
    let black = UInt32(0xFF00_0000).littleEndian
    for y in graph.top...graph.bottom { moved.pixels[y * moved.width + x] = black }
    moved.pixels[(graph.top + 10) * moved.width + x] = UInt32(0xFF00_FFFF).littleEndian
    XCTAssertFalse(moved.found === original.found, "new pixels, found anew")
    XCTAssertNotEqual(graph.traceRows(on: moved)[column], rows[column], "the rows follow the pixels")
    XCTAssertEqual(graph.traceRows(on: original), rows, "the original keeps its own")
    // No grid: no graph.
    var blank = original
    blank.pixels = [UInt32](repeating: UInt32(0xFF00_0000).littleEndian, count: blank.pixels.count)
    XCTAssertNil(Graph.find(on: blank))
    XCTAssertEqual(Graph.find(on: original), graph)
  }
}
