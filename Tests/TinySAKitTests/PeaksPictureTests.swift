import XCTest

@testable import TinySAKit

/// A `peaks` picture's labels are exactly the reply's peaks, from the measured levels or the screen alike: none it
/// doesn't give (its count, its level), its numbers on them, each on the hold's line where the screen draws it.
final class PeaksPictureTests: XCTestCase {
  let graph = Graph(left: 10, right: 460, top: 20, bottom: 300, gridRows: [])
  /// +10 dBm at the top row, 0.25 dB a row; 902 to 928 MHz across.
  let scale = GraphScale(level0: 10, perRow: -0.25, start: 902_000_000, stop: 928_000_000)

  /// A held line at the noise (row 250) with two tops: column 60 at row 100 (−15 dBm) and column 210 at row 180.
  func held(scale: GraphScale?) -> PeakHold.State {
    var rows = [Int?](repeating: 250, count: graph.right - graph.left)
    rows[50] = 100
    rows[200] = 180
    let screen = [PeakHold.Peak(number: 1, column: 60, row: 100), PeakHold.Peak(number: 2, column: 210, row: 180)]
    return PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: screen, since: Date(), window: nil)
  }

  func testOnlyTheRepliesPeaksWithItsNumbers() throws {
    let first = scale.frequency(column: 60, of: graph)
    // Count 1, from the measured levels: the first top only, its exact numbers, a column off from the screen's.
    let one = Automation.picturePeaks(held(scale: scale), for: [PeakReading(frequency: first + 60_000, level: -14.97)])
    XCTAssertEqual(one.peaks.count, 1)
    let peak = try XCTUnwrap(one.peaks.first)
    XCTAssertEqual(peak.column, 60, "on the line's top")
    XCTAssertEqual(peak.row, 100)
    XCTAssertEqual(peak.frequency, first + 60_000)
    XCTAssertEqual(peak.level, -14.97)
    XCTAssertEqual(peak.number, 1)
    // A level that left none: no labels, though the screen's hold has two tops.
    XCTAssertTrue(Automation.picturePeaks(held(scale: scale), for: []).peaks.isEmpty)
    // Both, in the reply's order.
    let second = scale.frequency(column: 210, of: graph)
    let both = Automation.picturePeaks(
      held(scale: scale), for: [PeakReading(frequency: first, level: -15), PeakReading(frequency: second, level: -35)])
    XCTAssertEqual(both.peaks.map(\.column), [60, 210])
    XCTAssertEqual(both.peaks.map(\.number), [1, 2])
  }

  func testWithoutTheLabelsReadTheLineAlone() {
    let unread = Automation.picturePeaks(held(scale: nil), for: [PeakReading(frequency: 903_000_000, level: -15)])
    XCTAssertTrue(unread.peaks.isEmpty)
    XCTAssertEqual(unread.rows[50], 100, "the line kept")
  }
}
