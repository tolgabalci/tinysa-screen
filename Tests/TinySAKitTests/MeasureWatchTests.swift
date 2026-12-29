import XCTest

@testable import TinySAKit

/// A menu closed on the tinySA may have started a measurement, which its panel says only once it's drawn, after the graph.
final class MeasureWatchTests: XCTestCase {
  func testThePanelIsReadOnceItStaysAfterAMenu() {
    var count = MeasureWatch.Count()
    XCTAssertFalse(count.picture(.graph, panel: 1))
    XCTAssertFalse(count.waiting, "no menu yet")
    XCTAssertFalse(count.picture(.menu, panel: 1))
    XCTAssertFalse(count.picture(.numberKeypad, panel: 1))
    XCTAssertTrue(count.waiting)
    // The graph drawn, the panel not yet; then the panel with PASS in it.
    XCTAssertFalse(count.picture(.graph, panel: 1))
    XCTAssertFalse(count.picture(.graph, panel: 2))
    XCTAssertTrue(count.picture(.graph, panel: 2))
    count.read(after: count.covers)
    XCTAssertFalse(count.waiting)
    XCTAssertFalse(count.picture(.graph, panel: 3), "a panel that changes with no menu is no concern of this")
  }

  func testAPanelThatChangesEachPictureIsReadAllTheSame() {
    var count = MeasureWatch.Count()
    _ = count.picture(.menu, panel: 0)
    XCTAssertEqual((1...4).map { count.picture(.graph, panel: $0) }, [false, false, false, true])
  }

  func testAMenuOpenedWhileThePanelIsReadWaitsAgain() {
    var count = MeasureWatch.Count()
    _ = count.picture(.menu, panel: 0)
    _ = count.picture(.graph, panel: 1)
    XCTAssertTrue(count.picture(.graph, panel: 1))
    let read = count.covers
    _ = count.picture(.menu, panel: 0)
    _ = count.picture(.graph, panel: 1)
    count.read(after: read)
    XCTAssertTrue(count.waiting)
  }

  /// The tinySA's own panels: −3dB WIDTH told as its menu closes, before anything waits no longer.
  func testTheMeasurementIsToldBeforeTheWaitEnds() throws {
    let watch = MeasureWatch()
    let told = expectation(description: "told")
    watch.onRead = { [unowned watch] name in
      XCTAssertEqual(name, "−3 dB Width")
      XCTAssertTrue(watch.waiting)
      told.fulfill()
    }
    let measuring = try Fixture.screen("screen-measure-pass.png")
    watch.picture(measuring, cover: .menu)
    XCTAssertFalse(watch.mayBeMeasure, "DELETE in the menu is the person's")
    watch.picture(try Fixture.screen("screen-measure-off.png"), cover: .graph)
    XCTAssertTrue(watch.mayBeMeasure)
    watch.picture(measuring, cover: .graph)
    watch.picture(measuring, cover: .graph)
    wait(for: [told], timeout: 60)
  }
}
