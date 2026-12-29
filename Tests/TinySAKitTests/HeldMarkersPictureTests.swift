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

  /// A strong burst's sweep with the waterfall on: its line is all white, and the waterfall's newest line, on the graph's
  /// bottom row, is yellow under the burst's sides at some -45 dBm. The burst is read whole, those columns too.
  func testABurstIsReadWholeOverTheWaterfall() throws {
    let screen = try Fixture.screen("screen-915-burst-waterfall.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let yellow = (0..<40).filter { Graph.isTrace(screen.pixels[graph.bottom * screen.width + graph.left + $0]) }
    XCTAssertEqual(yellow, [6, 11, 23], "the waterfall's yellow, on each side of the burst and beside it")
    let runs = graph.traceRuns(on: screen, whiteHidesLive: true)
    // One line from point to point: each column's run touches the next one's.
    for c in 4..<25 {
      let run = try XCTUnwrap(runs[c]), next = try XCTUnwrap(runs[c + 1])
      XCTAssertTrue(run.top <= next.bottom + 1 && next.top <= run.bottom + 1, "column \(c): \(run) then \(next)")
    }
  }

  /// After a burst Traces 2 and 3 are white on each other down its side. Where that touches the live trace's noise at
  /// the side's foot, or covers it there, the live trace is still the noise: the burst isn't seen again.
  func testAHeldPeaksSideIsntTheLiveTrace() throws {
    for (name, column, white, live) in [
      ("screen-915-side-over-noise.png", 74, 141, 204), ("screen-915-side-over-white.png", 413, 173, 207),
    ] {
      let screen = try Fixture.screen(name)
      let graph = try XCTUnwrap(Graph.find(on: screen))
      let x = graph.left + column
      XCTAssertTrue((white...white + 20).allSatisfy { Graph.isWhite(screen.pixels[$0 * screen.width + x]) }, name)
      XCTAssertEqual(graph.traceRuns(on: screen, whiteHidesLive: true)[column]?.top, live, name)
    }
  }

  /// A short signal, one point wide, comes in all white down to its own yellow: a top of the live trace, with its line
  /// going on down in the columns beside it, whatever a hold draws above it.
  func testAShortSignalIsTheLiveTrace() {
    let runs: [(top: Int, bottom: Int)?] = [(209, 214), (183, 208), (162, 185), (182, 211), (212, 213)]
    let under: [(top: Int, bottom: Int)?] = [nil, (204, 208), (183, 185), (205, 211), nil]
    for hold in [false, true] {
      let live = Graph.liveOnly(runs, under: under) { _, _ in hold }
      XCTAssertEqual(live.map { $0?.top }, [209, 183, 162, 182, 212], "a hold above it: \(hold)")
    }
  }

  /// A marker on Trace 1 (MEASURE's, or marker 1 after a reset) writes its readout in yellow at the graph's top, and
  /// below it the live trace may be all white, under holds that meet it everywhere in the noise: the text isn't the
  /// live trace there, which is the white below.
  func testYellowReadoutsOverWhiteNoiseArentTheLiveTrace() throws {
    var screen = try Fixture.screen("screen-915-markers-white.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let textBottom = graph.gridRows[2]
    let black = Snapshot.pixel(r: 0, g: 0, b: 0)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    let white = Snapshot.pixel(r: 255, g: 255, b: 255)
    let noise = graph.bottom - 20
    let columns = (graph.left + 10)..<(graph.left + 40)
    for x in columns {
      for y in graph.top...graph.bottom { screen.pixels[y * screen.width + x] = black }
      // Two strokes of a glyph, then the noise all white.
      for y in [graph.top + 4, graph.top + 5, graph.top + 11] { screen.pixels[y * screen.width + x] = yellow }
      for y in noise...(noise + 2) { screen.pixels[y * screen.width + x] = white }
    }
    XCTAssertLessThan(graph.top + 11, textBottom)
    let rows = graph.traceRows(on: screen, whiteHidesLive: true)
    for x in columns { XCTAssertEqual(rows[x - graph.left], noise, "column \(x): the white noise, not the text") }
  }
}
