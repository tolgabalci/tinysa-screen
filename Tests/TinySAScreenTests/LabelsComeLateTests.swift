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

  /// While its layout is worked out, each label is drawn as the window last drew it (`PeakOverlay.asItWas`): a label
  /// beside its peak with no arrow, none. It had one there for the 3 to 15 ms till the layout came, a flash between its
  /// side and its peak (915 MHz at 08:31, build 1057). A label away with an arrow keeps its arrow, and one the window
  /// drew where it was kept (`PeakLabels.notBack`), not where its layout went, stays there.
  func testALabelWaitingForItsLayoutIsDrawnAsItWasDrawn() {
    let held = state([(number: 1, column: 200), (number: 2, column: 300), (number: 3, column: 420)], frame: 0)
    let scale: CGFloat = 2
    let gap = PeakLabels.labelGap
    let tops = held.peaks.map { CGPoint(x: (CGFloat($0.column) + 0.5) * scale, y: (CGFloat($0.row) + 0.5) * scale) }
    let size = CGSize(width: 80, height: 40)
    // Beside its peak, to its right, level with its top.
    let beside = CGRect(
      x: tops[0].x + CGFloat(gap) * scale, y: tops[0].y - size.height / 2, width: size.width, height: size.height)
    // High over its peak, with an arrow down to it.
    let high = CGRect(x: tops[1].x - size.width / 2, y: tops[1].y - 200, width: size.width, height: size.height)
    // Laid out right above its peak, drawn kept higher, with an arrow.
    let laidOut = CGRect(
      x: tops[2].x - size.width / 2, y: tops[2].y - CGFloat(gap) * scale - size.height, width: size.width,
      height: size.height)
    let kept = laidOut.offsetBy(dx: 0, dy: -120)
    let arrow = { (r: CGRect) in PeakLabels.Place(rect: r, arrowStart: CGPoint(x: r.midX, y: r.maxY)) }
    let memory = LabelMemory()
    memory.remember([PeakLabels.Place(rect: beside), arrow(high), PeakLabels.Place(rect: laidOut)], for: held)
    memory.noteDrawn([PeakLabels.Place(rect: beside), arrow(high), arrow(kept)], for: held)
    let waiting = PeakOverlay.asItWas(
      [[size], [size], [size]], [.full], for: held, scale: scale, gap: gap, memory: memory)
    XCTAssertEqual(waiting.places[0].rect, beside)
    XCTAssertNil(waiting.places[0].arrowStart, "a label beside its peak waits for its layout with no arrow")
    XCTAssertNotNil(waiting.places[1].arrowStart, "a label away from its peak keeps its arrow while it waits")
    XCTAssertEqual(waiting.places[2].rect, kept, "a label kept where it was waits there")
    XCTAssertNotNil(waiting.places[2].arrowStart)
  }

  /// A number passed on to another signal while the window still draws the picture before: the label waiting for its
  /// layout is where the latest layout has it, by its own peak, never where the number's signal of before was drawn,
  /// its arrow across the graph (1.8.1, replays at 20×, where the drawing lags the layouts).
  func testALabelWaitingIsntDrawnWhereItsNumbersLastSignalWas() {
    let scale: CGFloat = 2
    let gap = PeakLabels.labelGap
    let size = CGSize(width: 80, height: 40)
    func above(_ peak: PeakHold.Peak) -> CGRect {
      CGRect(
        x: (CGFloat(peak.column) + 0.5) * scale - size.width / 2, y: CGFloat(peak.row) * scale - 80 - size.height,
        width: size.width, height: size.height)
    }
    let before = state([(number: 1, column: 100), (number: 2, column: 420)], frame: 0)
    let after = state([(number: 1, column: 100), (number: 2, column: 200)], frame: 1)
    let next = state([(number: 1, column: 100), (number: 2, column: 201)], frame: 2)
    let place = { (r: CGRect) in PeakLabels.Place(rect: r, arrowStart: CGPoint(x: r.midX, y: r.maxY)) }
    let memory = LabelMemory()
    memory.remember(before.peaks.map { place(above($0)) }, for: before)
    memory.noteDrawn(before.peaks.map { place(above($0)) }, for: before)
    memory.remember(after.peaks.map { place(above($0)) }, for: after)  // laid out, not drawn yet
    let waiting = PeakOverlay.asItWas([[size], [size]], [.full], for: next, scale: scale, gap: gap, memory: memory)
    XCTAssertEqual(waiting.places[0].rect, above(before.peaks[0]), "the signal that stayed waits where it was drawn")
    XCTAssertEqual(waiting.places[1].rect, above(after.peaks[1]), "the number's new signal waits by its own peak")
  }

  /// A replay draws each label where the window had it noted, not where a layout would put it now, and notes none of
  /// its own. One with none noted is laid out. The live screen's labels are back where they were after it.
  func testAReplayDrawsTheLabelsWhereTheWindowHadThem() throws {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    var noted: [LabelPlaces] = []
    overlay.labelsNoted = { noted.append($0) }
    var boxes: [CGRect] = []
    PeakOverlay.drewLabels = { drawn, _, _ in boxes = drawn.map(\.0) }
    defer { PeakOverlay.drewLabels = nil }
    func show(_ state: PeakHold.State) -> [CGRect] {
      overlay.show(state, in: parent.bounds, scale: 2, contentsScale: 2)
      return boxes
    }
    let then = state([(number: 1, column: 120), (number: 2, column: 150), (number: 3, column: 300)], frame: 0)
    let live = state([(number: 1, column: 120), (number: 2, column: 260), (number: 4, column: 290)], frame: 3)
    let came = show(then)
    let was = try XCTUnwrap(noted.last)
    let now = show(live)
    let notes = noted.count
    // The third label a way off to the right with an arrow, where no layout would put it.
    var drawn = was.drawn
    drawn[3]?.box.origin.x += 60
    drawn[3]?.aim = 300.5
    let moved = LabelPlaces(
      time: was.time, since: was.since, graph: was.graph, boxes: was.boxes, columns: was.columns, drawn: drawn)
    overlay.replay = .init(labels: moved)
    let replayed = show(then)
    XCTAssertEqual(overlay.replayed.asDrawn, 1)
    XCTAssertEqual(overlay.replayed.laidOut, 0)
    XCTAssertEqual(replayed.count, 3)
    for (k, box) in replayed.enumerated() {
      XCTAssertEqual(box.midX, came[k].midX + (k == 2 ? 120 : 0), accuracy: 0.01, "label \(k + 1)")
      XCTAssertEqual(box.midY, came[k].midY, accuracy: 0.01, "label \(k + 1)")
    }
    overlay.replay = .init(labels: nil)
    _ = show(then)
    XCTAssertEqual(overlay.replayed.laidOut, 1, "with none noted, laid out")
    XCTAssertEqual(noted.count, notes, "a replay's labels aren't the window's")
    overlay.replay = nil
    XCTAssertEqual(show(live), now, "the live screen's labels back where they were")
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
