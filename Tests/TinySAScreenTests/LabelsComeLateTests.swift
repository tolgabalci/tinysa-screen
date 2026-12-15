import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The owner's rule for the window's labels, laid out off the main thread: a label may come late, never be missing. On
/// the window's real path (its labels' queue, not laid out on the spot as other tests have them), with what's held
/// changing every picture and every layout taking longer than a picture, as on a busy Mac: each held peak's label is
/// drawn soon after its peak comes, and stays drawn till its peak goes. No window is shown.
@MainActor
final class LabelsComeLateTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  private func state(_ peaks: [(number: Int, column: Int)], frame: Int) -> PeakHold.State {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 250, count: 450)
    let held = peaks.map { label -> PeakHold.Peak in
      // Each picture each peak a row higher or lower than in the one before: nothing is the same twice.
      let row = 60 + (label.number * 7 + frame) % 9
      for d in -4...4 { rows[label.column - 30 + d] = row + abs(d) * 10 }
      var peak = PeakHold.Peak(column: label.column, row: row, time: start + Double(label.number))
      peak.number = label.number
      peak.frequency = scale.frequency(column: label.column, of: graph)
      peak.level = scale.level(atRow: Double(row))
      return peak
    }
    var state = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: start, count: 450), scale: scale, peaks: held, since: start,
      window: 60)
    state.peaks = held
    return state
  }

  func testALabelComesLateButNeverGoesMissing() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh label-states")
    PeakOverlay.inline = false
    // Every layout's tries 30 ms each, longer than the 20 ms between pictures.
    PeakLabels.eachTry = { Thread.sleep(forTimeInterval: 0.03) }
    defer {
      PeakOverlay.inline = true
      PeakLabels.eachTry = nil
    }
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    // A crowd that grows by a peak every few pictures, all close together, and one that goes halfway.
    let columns = [120, 150, 175, 200, 222, 245, 270, 300, 330, 360, 390, 420]
    var came: [Int: Date] = [:]
    var drawnFirst: [Int: Date] = [:]
    var longest: TimeInterval = 0
    let pictures = 150
    for frame in 0..<pictures {
      let count = min(columns.count, 2 + frame / 8)
      var peaks = (0..<count).map { (number: $0 + 1, column: columns[$0]) }
      if frame >= pictures / 2 { peaks.removeAll { $0.number == 3 } }
      let now = Date()
      for peak in peaks where came[peak.number] == nil { came[peak.number] = now }
      overlay.show(state(peaks, frame: frame), in: parent.bounds, scale: 2, contentsScale: 2)
      let drawn = overlay.labelsDrawn
      for peak in peaks {
        if drawn.contains(peak.number) {
          if drawnFirst[peak.number] == nil { drawnFirst[peak.number] = now }
        } else if let first = drawnFirst[peak.number] {
          XCTFail("picture \(frame): peak \(peak.number)'s label drawn since \(first) went missing while its peak is held")
        }
      }
      for peak in peaks where drawnFirst[peak.number] == nil {
        longest = max(longest, now.timeIntervalSince(came[peak.number] ?? now))
      }
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    for (number, at) in came {
      guard let drawn = drawnFirst[number] else {
        XCTFail("peak \(number)'s label never drawn, its peak held \(Date().timeIntervalSince(at)) s")
        continue
      }
      longest = max(longest, drawn.timeIntervalSince(at))
    }
    print(String(format: "LATEST LABEL %.2f s after its peak", longest))
    XCTAssertEqual(came.count, columns.count)
    // Late by a few layouts at most (each of several tries of 30 ms), never left waiting while the screen changes.
    XCTAssertLessThan(longest, 3)
    XCTAssertEqual(overlay.flight.waiting().filter { $0.value > 3 }, [:], "the recorder has none waiting long")
  }
}
