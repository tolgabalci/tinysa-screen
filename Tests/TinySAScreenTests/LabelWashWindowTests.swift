import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Two labels new in one picture both wash in the window for all of their wash, one of them a signal labelled earlier
/// that comes back on its row's old time, live and in a Replay at 20× (its wash shorter, `LabelWash.at(speed:)`), and
/// each box drawn with its wash. No window is shown: the overlay's layer is drawn into a layer of its own.
@MainActor
final class LabelWashWindowTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  private func state(_ labels: [(number: Int, column: Int, time: TimeInterval)]) -> PeakHold.State {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 250, count: 450)
    let peaks = labels.map { label -> PeakHold.Peak in
      for d in -6...6 { rows[label.column - 30 + d] = 200 + abs(d) * 8 }
      var peak = PeakHold.Peak(column: label.column, row: 200, time: start + label.time)
      peak.number = label.number
      peak.frequency = scale.frequency(column: label.column, of: graph)
      peak.level = scale.level(atRow: 200)
      return peak
    }
    var state = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: start, count: 450), scale: scale, peaks: peaks, since: start,
      window: 60)
    state.peaks = peaks
    return state
  }

  func testTwoNewLabelsInOnePictureBothWashOneOfThemLabelledBefore() {
    for speed in [1.0, 20] {
      let parent = CALayer()
      parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
      let overlay = PeakOverlay()
      overlay.readouts = .labels
      parent.addSublayer(overlay.layer)
      // 915 MHz labelled, then its label gone to a stronger signal.
      overlay.noteLabels(
        state([(1, 100, -500), (2, 300, -600)]), continuing: false, speed: speed, at: start)
      overlay.noteLabels(state([(1, 100, -500), (2, 200, -10)]), speed: speed, at: start + 1)
      // Ten minutes on, in one picture: 915 MHz back on its row's time, and 916 MHz new, numbered as the hold does.
      let both = state([(1, 100, -500), (3, 300, -600), (2, 312, 590)])
      overlay.noteLabels(both, speed: speed, at: start + 600)
      let total = LabelWash.onScreen(speed: speed)
      XCTAssertEqual(overlay.washing, [3: total, 2: total], "at \(speed)×: both, for \(total) s")
      // The next picture, the labels renumbered: each keeps its own wash.
      let renumbered = state([(1, 100, -500), (2, 300, -600), (4, 312, 590)])
      overlay.noteLabels(renumbered, speed: speed, at: start + 601)
      XCTAssertEqual(overlay.washing, [2: total, 4: total], "at \(speed)×: renumbered")
      overlay.show(renumbered, in: parent.bounds, scale: 2, contentsScale: 2)
      var washed = 0
      func look(_ layer: CALayer) {
        if layer.name == "label background", layer.animation(forKey: "wash") != nil { washed += 1 }
        layer.sublayers?.forEach(look)
      }
      look(overlay.layer)
      XCTAssertEqual(washed, 2, "at \(speed)×: two boxes drawn washing")
    }
  }

  /// On the live screen with Peak sounds on, a new label waits for its sound to wash, then washes in the sound's shape;
  /// in Replay (as in recordings) every new label washes at once, as before.
  func testALabelWaitsForItsSoundLiveAndWashesAtOnceInReplay() {
    let overlay = PeakOverlay()
    overlay.noteLabels(state([(1, 100, -500)]), continuing: false, at: start)
    let live = overlay.noteLabels(state([(1, 100, -500), (2, 300, 5)]), at: start + 1, waits: true)
    XCTAssertEqual(live.entered.count, 1)
    XCTAssertEqual(overlay.washing, [:], "drawn plain, its wash waiting")
    let ping = PeakOverlay.gifWash.following([1, 0.5, 0], step: 0.5)
    XCTAssertTrue(overlay.startWash(live.entered[0], ping))
    XCTAssertEqual(overlay.washing, [2: 1.5], "with its sound, as long")
    let replay = PeakOverlay()
    replay.noteLabels(state([(1, 100, -500)]), continuing: false, speed: 20, at: start)
    replay.noteLabels(state([(1, 100, -500), (2, 300, 5)]), speed: 20, at: start + 1)
    XCTAssertEqual(replay.washing, [2: LabelWash.onScreen(speed: 20)], "at once")
  }
}
