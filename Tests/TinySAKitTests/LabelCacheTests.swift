import ImageIO
import XCTest

@testable import TinySAKit

/// Labels read once known at once later, in this process or another: the reads kept on disk by their pixels'
/// fingerprint; the scale from what the analyzer says of itself, no text read.
final class LabelCacheTests: XCTestCase {
  func screen(_ name: String) throws -> Snapshot {
    let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
  }

  func testReadsAreKeptOnDiskForLater() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("labels-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let scale = GraphScale(level0: 10.5, perRow: -0.4167, start: 902_000_000, stop: 928_000_000)
    let cache = LabelCache(file: file, most: 2)
    XCTAssertNil(cache.scale(for: 1))
    cache.store(scale, for: 1)
    XCTAssertEqual(cache.scale(for: 1), scale)
    XCTAssertEqual(LabelCache(file: file).scale(for: 1), scale, "another process reads it from the disk")
    Thread.sleep(forTimeInterval: 0.01)
    cache.store(scale, for: 2)
    Thread.sleep(forTimeInterval: 0.01)
    _ = cache.scale(for: 1)  // used again: kept over 2
    Thread.sleep(forTimeInterval: 0.01)
    cache.store(scale, for: 3)
    let again = LabelCache(file: file)
    XCTAssertNotNil(again.scale(for: 1))
    XCTAssertNil(again.scale(for: 2), "the least used dropped")
    XCTAssertNotNil(again.scale(for: 3))
  }

  func testTheFingerprintIsTheSameEachTime() throws {
    let a = try screen("screen-915.png")
    let b = try screen("screen-2400.png")
    let graphA = try XCTUnwrap(Graph.find(on: a))
    let graphB = try XCTUnwrap(Graph.find(on: b))
    XCTAssertEqual(graphA.labelPrint(on: a), graphA.labelPrint(on: try screen("screen-915.png")))
    XCTAssertNotEqual(graphA.labelPrint(on: a), graphB.labelPrint(on: b), "another span: other labels")
  }

  /// The bench's screen (+10 dBm at the top, 10 dB a division, 902–928 MHz): what the analyzer says (sweep, trace)
  /// gives the scale its labels read.
  func testTheScaleFromWhatTheAnalyzerSays() throws {
    let snapshot = try screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: snapshot))
    let told = try XCTUnwrap(
      GraphScale.from(
        sweep: try XCTUnwrap(SweepRange(reply: "902000000 928000000 450")),
        trace: "1: dBm 10.000000000 10.000000000 \n2: dBm 10.000000000 10.000000000", graph: graph))
    let read = try XCTUnwrap(GraphScale.read(graph, on: snapshot))
    XCTAssertEqual(told.start, read.start)
    XCTAssertEqual(told.stop, read.stop)
    XCTAssertEqual(told.perRow, read.perRow, accuracy: 1e-9)
    XCTAssertEqual(told.level0, read.level0, accuracy: 1e-6)
    XCTAssertNil(
      GraphScale.from(sweep: SweepRange(start: 1, stop: 2), trace: "1: dBuV 10.0 10.0", graph: graph), "dBm only")
    XCTAssertNil(GraphScale.from(sweep: SweepRange(start: 1, stop: 2), trace: "trace?", graph: graph))
  }
}
