import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// A ⌘-click on a label's box is on that label's peak (`PeakOverlay.peak(at:)`): the window takes a label added by hand
/// away there, and plays the error sound for one the rule picked. As labels and as numbered tags; nothing off the
/// boxes. No window is shown: the overlay's layer is drawn into a layer of its own.
@MainActor
final class PeakOverlayHitTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  private func state() -> PeakHold.State {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 250, count: 450)
    for d in -6...6 { rows[300 - 30 + d] = 200 + abs(d) * 8 }
    var peak = PeakHold.Peak(column: 300, row: 200, time: start)
    peak.number = 1
    peak.frequency = scale.frequency(column: 300, of: graph)
    peak.level = scale.level(atRow: 200)
    peak.byHand = true
    var state = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: start, count: 450), scale: scale, peaks: [peak], since: start,
      window: 60)
    state.peaks = [peak]
    return state
  }

  func testAClickOnALabelsBoxIsOnItsPeak() {
    for readouts in [PeakLook.Readouts.labels, .numbers] {
      let parent = CALayer()
      parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
      let overlay = PeakOverlay()
      overlay.readouts = readouts
      parent.addSublayer(overlay.layer)
      overlay.show(state(), in: parent.bounds, scale: 2, contentsScale: 2)
      var hits: [(column: Int, row: Int)] = []
      for x in stride(from: 0, to: 960, by: 4) {
        for y in stride(from: 0, to: 640, by: 4) {
          if let peak = overlay.peak(at: CGPoint(x: x, y: y)) { hits.append(peak) }
        }
      }
      XCTAssertFalse(hits.isEmpty, "\(readouts): its box")
      XCTAssertTrue(hits.allSatisfy { $0 == (300, 200) }, "\(readouts): its peak's top")
      XCTAssertNil(overlay.peak(at: CGPoint(x: 100, y: 100)), "\(readouts): off it")
      overlay.show(nil, in: parent.bounds, scale: 2, contentsScale: 2)
      XCTAssertNil(overlay.peak(at: CGPoint(x: 0, y: 0)))
      XCTAssertTrue(
        stride(from: 0, to: 960, by: 8).allSatisfy { x in overlay.peak(at: CGPoint(x: x, y: 600)) == nil },
        "\(readouts): none once the hold's gone")
    }
  }
}
