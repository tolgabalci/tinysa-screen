import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The window's labels tell the Ref level hold the room they need near the graph's top, as each layout placed them.
/// No window is shown: the overlay draws into a layer of its own.
@MainActor
final class LabelRoomReportTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  /// Peaks at `rows` (columns 120, 220, …), on a graph 29 pixels a division, +10 dBm at its top.
  private func state(rows peakRows: [Int]) -> PeakHold.State {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 250, count: 450)
    var peaks: [PeakHold.Peak] = []
    for (i, row) in peakRows.enumerated() {
      let column = 120 + 100 * i
      for d in -6...6 { rows[column - 30 + d] = row + abs(d) * 8 }
      var peak = PeakHold.Peak(column: column, row: row, time: start)
      peak.number = i + 1
      peak.frequency = scale.frequency(column: column, of: graph)
      peak.level = scale.level(atRow: Double(row))
      peaks.append(peak)
    }
    var state = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: start, count: 450), scale: scale, peaks: peaks, since: start,
      window: 60)
    state.peaks = peaks
    return state
  }

  func testTheLabelsNearTheTopAreReported() {
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    var reported: [ReferenceHold.LabelRoom?] = []
    overlay.labelRoom = { reported.append($0) }
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    parent.addSublayer(overlay.layer)
    // One peak 6 rows under the top, one far down: only the first is near the top.
    overlay.show(state(rows: [6, 200]), in: parent.bounds, scale: 2, contentsScale: 2)
    let room = try? XCTUnwrap(reported.last ?? nil)
    XCTAssertEqual(room?.needs.count, 1)
    if let need = room?.needs.first {
      XCTAssertEqual(need.level, 10 - 6 * 10.0 / 29, accuracy: 0.01)
      XCTAssertGreaterThan(need.pixels, 6 + PeakLabels.labelGap)
    }
    // Shown as a box, or no peaks: no labels to make room for.
    overlay.readouts = .box
    overlay.show(state(rows: [6, 200]), in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertNil(reported.last ?? nil)
    overlay.readouts = .labels
    overlay.show(nil, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertNil(reported.last ?? nil)
  }
}
