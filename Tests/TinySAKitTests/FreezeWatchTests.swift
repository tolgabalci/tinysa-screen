import XCTest

@testable import TinySAKit

/// Trace 1 frozen (TRACE › FREEZE), told from the pictures: the bench's screen, its trace kept or moved, its waterfall
/// going on.
final class FreezeWatchTests: XCTestCase {
  private let yellow: UInt32 = 0xFF00_FFFF
  private let black: UInt32 = 0xFF00_0000

  /// The bench's screen with a pixel of its waterfall in another blue each time: the analyzer drew a sweep.
  private func swept(_ screen: Snapshot, _ k: Int) -> Snapshot {
    var screen = screen
    let graph = Graph.find(on: screen)!
    let y = graph.bottom + 12
    screen.pixels[y * screen.width + graph.left + 40] = 0xFF00_0000 | UInt32(40 + k * 20) << 16
    return screen
  }

  /// The screen with Trace 1 drawn `rows` lower everywhere: a sweep of a live trace.
  private func moved(_ screen: Snapshot, by rows: Int) -> Snapshot {
    var screen = screen
    let graph = Graph.find(on: screen)!
    for x in graph.left..<graph.right {
      let ys = (graph.top...graph.bottom).filter { Graph.isTrace(screen.pixels[$0 * screen.width + x]) }
      for y in ys { screen.pixels[y * screen.width + x] = black }
      for y in ys where y + rows < graph.bottom { screen.pixels[(y + rows) * screen.width + x] = yellow }
    }
    return screen
  }

  private func at(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: 1_000_000 + seconds) }

  func testAFrozenTraceIsToldOnceItStaysWhileTheWaterfallGoesOn() throws {
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    XCTAssertNil(watch.seen(swept(screen, 0), at: at(0)))
    XCTAssertNil(watch.seen(swept(screen, 1), at: at(0.7)))
    XCTAssertNil(watch.seen(swept(screen, 2), at: at(1.4)), "Three pictures: not yet")
    XCTAssertEqual(watch.seen(swept(screen, 3), at: at(2.1)), true, "Four, over two seconds: frozen")
    XCTAssertNil(watch.seen(swept(screen, 4), at: at(2.8)), "Told once")
    XCTAssertEqual(watch.frozen, true)
    // Unfrozen: the next sweep moves it.
    XCTAssertEqual(watch.seen(moved(swept(screen, 5), by: 4), at: at(3.5)), false)
    XCTAssertEqual(watch.frozen, false)
  }

  func testALiveTraceIsLiveAtItsFirstMove() throws {
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    XCTAssertNil(watch.seen(swept(screen, 0), at: at(0)))
    XCTAssertEqual(watch.seen(moved(swept(screen, 1), by: 3), at: at(0.7)), false)
    XCTAssertNil(watch.seen(swept(screen, 2), at: at(1.4)), "Live already")
  }

  func testTheSameScreenAgainIsntFrozen() throws {
    // Nothing else changed either: a screen shown again (paused, say), not a sweep drawn with the trace kept.
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    for k in 0..<8 { XCTAssertNil(watch.seen(screen, at: at(Double(k) * 0.7))) }
    XCTAssertNil(watch.frozen)
  }

  func testFourPicturesInUnderTwoSecondsArentEnough() throws {
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    for k in 0..<4 { XCTAssertNil(watch.seen(swept(screen, k), at: at(Double(k) * 0.3))) }
    XCTAssertEqual(watch.seen(swept(screen, 4), at: at(2.0)), true)
  }

  func testATraceHeldAtTheGraphsEdgeIsntJudged() throws {
    // Out of range (signals below the bottom), a live trace is a flat line at the edge too.
    var screen = try Fixture.screen("screen-915.png")
    let graph = Graph.find(on: screen)!
    for i in screen.pixels.indices where Graph.isTrace(screen.pixels[i]) { screen.pixels[i] = black }
    for x in graph.left..<graph.right { screen.pixels[(graph.bottom - 1) * screen.width + x] = yellow }
    var watch = FreezeWatch()
    for k in 0..<8 { XCTAssertNil(watch.seen(swept(screen, k), at: at(Double(k) * 0.7))) }
    XCTAssertNil(watch.frozen)
  }

  func testAMenuOverTheGraphStartsAgain() throws {
    let screen = try Fixture.screen("screen-915.png")
    let menu = try Fixture.screen("screen-menu.png")
    var watch = FreezeWatch()
    XCTAssertNil(watch.seen(swept(screen, 0), at: at(0)))
    XCTAssertNil(watch.seen(swept(screen, 1), at: at(0.7)))
    XCTAssertNil(watch.seen(menu, at: at(1.4)))
    XCTAssertNil(watch.seen(swept(screen, 2), at: at(2.1)))
    XCTAssertNil(watch.seen(swept(screen, 3), at: at(2.8)), "Counted again from after the menu")
  }

  func testTheSetUpKnowsAFrozenTraceOneAndUnfreezesIt() {
    let live = AnalyzerTraces.State([
      .init(on: true, mode: .live), .init(on: true, mode: .maxDecay), .init(on: false, mode: .live),
      .init(on: false, mode: .live),
    ])
    let frozen = AnalyzerSetup.State(traces: live, traceOneFrozen: true)
    let differences = AnalyzerSetup.differences(frozen, items: [.trace1])
    XCTAssertEqual(differences.map(\.now), ["Trace 1 is frozen (TRACE › FREEZE)"])
    XCTAssertEqual(AnalyzerSetup.commands(for: differences, state: frozen), ["trace 1 freeze off"])
    XCTAssertEqual(AnalyzerSetup.assuming(frozen, after: ["trace 1 freeze off"]).traceOneFrozen, false)
    XCTAssertEqual(
      AnalyzerSetup.assuming(AnalyzerSetup.State(traces: live), after: ["trace 1 freeze on"]).traceOneFrozen, true)
    XCTAssertTrue(AnalyzerSetup.differences(AnalyzerSetup.State(traces: live), items: [.trace1]).isEmpty)
  }
}
