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

  /// A measurement leaves Trace 2 frozen as it ends: let go once, and again only until the tinySA takes it.
  func testTraceTwoIsLetGoOnceAMeasurementEnds() {
    let watch = MeasureWatch()
    var sent: [String] = []
    var answer: Bool? = false
    var late: ((Bool) -> Void)?
    let tell = { (name: String?) in
      watch.told(name) { command, done in
        sent.append(command)
        if let answer { done(answer) } else { late = done }
      }
    }
    tell(nil)
    XCTAssertNil(watch.measuring)
    tell("SNR")
    tell("SNR")
    XCTAssertEqual(sent, [], "none has ended")
    XCTAssertEqual(watch.measuring, "SNR")
    tell(nil)
    XCTAssertNil(watch.measuring)
    XCTAssertEqual(sent, ["trace 2 freeze off"], "refused, a keypad open")
    answer = nil
    tell(nil)
    tell(nil)
    XCTAssertEqual(sent.count, 2, "sent again, once while it's on its way")
    late?(true)
    tell(nil)
    XCTAssertEqual(sent.count, 2, "let go")
    tell("OIP3")
    watch.reset()
    tell(nil)
    XCTAssertEqual(sent.count, 2, "another tinySA")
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
