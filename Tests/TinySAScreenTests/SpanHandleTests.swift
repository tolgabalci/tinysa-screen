import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// Custom Span's handles take a double click as the recording editor's do: the second press on a handle within the
/// Mac's double-click time takes that end to the chart's edge, and the other end stays. No window is shown.
@MainActor
final class SpanHandleTests: XCTestCase {
  private let t0 = Date(timeIntervalSinceReferenceDate: 1000)
  private var soon: TimeInterval { NSEvent.doubleClickInterval / 2 }
  private var late: TimeInterval { NSEvent.doubleClickInterval + 0.1 }

  /// 902 to 928 MHz with the chart showing 300 MHz to 1 GHz, as the picker opens on 915 MHz's band.
  private func picker() -> SpanModel {
    let model = SpanModel(
      device: AnalyzerRange.of("tinySA ULTRA+ ZS406"), span: SweepRange(start: 902_000_000, stop: 928_000_000),
      cantSet: nil)
    model.show(300e6, 1e9)
    return model
  }

  func testADoubleClickOnTheLeftHandleTakesTheStartToTheChartsLeftEdge() {
    let model = picker()
    XCTAssertFalse(model.pressed(.start, at: t0), "the first press")
    XCTAssertEqual(model.start, 902_000_000, "a single click leaves it")
    XCTAssertTrue(model.pressed(.start, at: t0.addingTimeInterval(soon)))
    XCTAssertEqual(model.start, 300_000_000)
    XCTAssertEqual(model.stop, 928_000_000, "the other handle stays")
  }

  func testADoubleClickOnTheRightHandleTakesTheStopToTheChartsRightEdge() {
    let model = picker()
    XCTAssertFalse(model.pressed(.stop, at: t0))
    XCTAssertEqual(model.stop, 928_000_000)
    XCTAssertTrue(model.pressed(.stop, at: t0.addingTimeInterval(soon)))
    XCTAssertEqual(model.stop, 1_000_000_000)
    XCTAssertEqual(model.start, 902_000_000)
  }

  /// With the whole range on the chart, the edges are the analyzer's own.
  func testTheEdgesStayInTheAnalyzersRange() {
    let model = picker()
    model.showAll()
    _ = model.pressed(.start, at: t0)
    XCTAssertTrue(model.pressed(.start, at: t0.addingTimeInterval(soon)))
    _ = model.pressed(.stop, at: t0.addingTimeInterval(1))
    XCTAssertTrue(model.pressed(.stop, at: t0.addingTimeInterval(1 + soon)))
    XCTAssertEqual(model.start, model.device.low)
    XCTAssertEqual(model.stop, model.device.high)
  }

  /// Presses too far apart, on the two handles, or with a press elsewhere between, are single clicks and drags, which
  /// go on as before.
  func testOtherPressesAreSingleClicks() {
    let model = picker()
    XCTAssertFalse(model.pressed(.start, at: t0))
    XCTAssertFalse(model.pressed(.start, at: t0.addingTimeInterval(late)), "too late")
    XCTAssertFalse(model.pressed(.stop, at: t0.addingTimeInterval(late + soon)), "the other handle")
    XCTAssertFalse(model.pressed(nil, at: t0.addingTimeInterval(late + 2 * soon)), "between the handles")
    XCTAssertFalse(model.pressed(.stop, at: t0.addingTimeInterval(late + 3 * soon)), "after a press elsewhere")
    XCTAssertEqual(model.start, 902_000_000)
    XCTAssertEqual(model.stop, 928_000_000)
    model.setStart(905_000_000)  // as a drag of the left handle does
    XCTAssertEqual(model.start, 905_000_000)
  }

  /// The press after a double click starts over, in both windows' handles.
  func testThePressAfterADoubleClickStartsOver() {
    var presses = HandlePresses<Int>()
    XCTAssertFalse(presses.double(1, at: t0))
    XCTAssertTrue(presses.double(1, at: t0.addingTimeInterval(soon)))
    XCTAssertFalse(presses.double(1, at: t0.addingTimeInterval(2 * soon)), "a third press")
    XCTAssertTrue(presses.double(1, at: t0.addingTimeInterval(3 * soon)), "and a fourth makes another")
  }
}
