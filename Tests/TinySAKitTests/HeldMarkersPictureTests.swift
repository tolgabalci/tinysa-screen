import XCTest

@testable import TinySAKit

/// The live trace read from pictures with tinySA Markers on: their symbols and readouts aren't the trace, and where the
/// tinySA's holds meet the live trace at a peak it's drawn white (`Graph.traceRows`' `whiteHidesLive`).
final class HeldMarkersPictureTests: XCTestCase {
  /// Eight green markers on Trace 2, their readouts in four rows at the top, plates on the peaks: none of it is read as
  /// the live trace, which lies along the graph's bottom (the noise under it at +30 dBm). The hold that places the
  /// markers finds no peak there.
  func testGreenMarkersAndReadoutsArentTheLiveTrace() throws {
    let screen = try Fixture.screen("screen-915-markers-trace2.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let rows = graph.traceRows(on: screen, whiteHidesLive: true)
    let seen = rows.compactMap { $0 }
    XCTAssertGreaterThan(seen.count, rows.count * 9 / 10)
    XCTAssertGreaterThanOrEqual(seen.min() ?? 0, graph.bottom - 3, "nothing above the graph's bottom")
    let hold = PeakHold(readsLabels: false)
    hold.whiteHidesLive = true
    hold.know(GraphScale(level0: 30, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000), for: screen)
    hold.add(screen, at: Date())
    XCTAssertEqual(hold.state?.peaks ?? [], [])
  }

  /// Markers on Trace 3 (magenta) over Trace 2 (green): at the peak the live trace meets both, drawn white. Read as
  /// yellow alone, that column's top is missed; with `whiteHidesLive` it's the white top.
  func testTheLiveTraceHiddenUnderWhite() throws {
    let screen = try Fixture.screen("screen-915-markers-white.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let yellow = graph.traceRows(on: screen)
    let white = graph.traceRows(on: screen, whiteHidesLive: true)
    let textBottom = graph.gridRows[2]
    // The highest white below the readouts: the peak at 913.5 MHz.
    var peak: (column: Int, row: Int)?
    for x in graph.left..<graph.right {
      for y in textBottom...graph.bottom where Graph.isWhite(screen.pixels[y * screen.width + x]) {
        if y < peak?.row ?? .max { peak = (x, y) }
        break
      }
    }
    let top = try XCTUnwrap(peak)
    let i = top.column - graph.left
    XCTAssertEqual(white[i], top.row)
    XCTAssertGreaterThan(yellow[i] ?? .max, top.row + 5, "yellow alone misses the peak's top")
    // The noise, its holds meeting it all along, is seen in more columns; never lower than the yellow alone.
    XCTAssertGreaterThan(white.compactMap { $0 }.count, yellow.compactMap { $0 }.count + white.count / 4)
    for k in white.indices {
      if let w = white[k], let y = yellow[k] { XCTAssertLessThanOrEqual(w, y, "column \(k): never lower than yellow") }
    }
  }
}
