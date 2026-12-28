import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit

/// The held line as it's drawn (`PeakHold.State.lineRows`): flat 1 dB under the level a top must reach to be a peak
/// wherever nothing held reaches it, with what does standing out of it. Only the line's look: the peaks, the list and what
/// programs read go by the held rows. A custom label goes only on a top at or above the line. All with Settings ›
/// Peaks › Line at peak minimum on (`PeakHold.flatLine`), but the last, which has it off, as it is by default.
final class HeldLineTests: XCTestCase {
  override func setUp() { PeakHold.flatLine = true }
  override func tearDown() { PeakHold.flatLine = false }

  /// Off, the default: the held line is the held levels, as an analyzer's max hold is, and a custom label goes on
  /// any top that stands as a peak, as up to 1.7.
  func testOffTheLineIsTheHeldLevels() {
    PeakHold.flatLine = false
    let held = state(rows(peaks: [(100, 60), (400, 190)]))
    XCTAssertNil(held.threshold)
    XCTAssertEqual(held.lineRows, held.rows, "the held levels, no flat line and no dip")
    XCTAssertEqual(PeakHold.handPick(at: 400, 192, in: held), .top(.init(column: 400, row: 190)), "a small top: labelled")
  }

  /// Turned on with nothing coming in (peaks paused, or the analyzer paused): drawn at once, without a sweep.
  func testTurnedOnTheLineDrawsAtOnce() {
    PeakHold.flatLine = false
    let hold = PeakHold()
    hold.seed(state(rows(peaks: [(100, 60), (400, 190)])))
    XCTAssertNil(hold.state?.threshold)
    var drawn: PeakHold.State?
    hold.onChange = { state, _ in drawn = state }
    PeakHold.flatLine = true
    hold.flatLineChanged()
    XCTAssertEqual(drawn?.threshold, 200 - 14, "the line at the threshold, told at once")
    XCTAssertEqual(hold.state?.threshold, 200 - 14)
  }

  private let start = Date(timeIntervalSinceReferenceDate: 1000)
  private let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: Array(stride(from: 0, through: 240, by: 24)))
  /// +10 dBm at the top, 10 dB a division of 24 rows: 6 dB is 14 rows.
  private let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)

  /// A jagged floor around row 200 (between 196 and 204), with peaks: each a top `row` at `column`, 9 columns wide.
  private func rows(peaks: [(column: Int, row: Int)] = []) -> [Int?] {
    var rows: [Int?] = (0..<450).map { 200 + [0, 3, -2, 4, -4, 1, -1, 2][$0 % 8] }
    for peak in peaks {
      for d in -4...4 {
        let i = peak.column - 30 + d
        rows[i] = min(rows[i] ?? 240, peak.row + abs(d) * max(1, (200 - peak.row) / 4))
      }
    }
    return rows
  }

  private func state(_ rows: [Int?], rule: PeakRule = .standard, count: Int = 5) -> PeakHold.State {
    let state = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: start, count: 450), scale: scale, peaks: [], since: start,
      window: 60)
    return PeakHold.picked(state, count: count, rule: rule)
  }

  /// The threshold is the rule's Minimum height over the held line's floor, the same floor and height the rule
  /// judges tops by: every peak the rule picks is at or above it.
  func testTheThresholdIsTheRulesMinimumHeightOverTheFloor() {
    let held = state(rows(peaks: [(100, 60), (300, 150), (400, 190)]))
    XCTAssertEqual(PeakHold.floorRow(in: held), 200, "the middle of the held rows")
    XCTAssertEqual(held.threshold, 200 - 14, "6 dB over it, at 24 rows to 10 dB")
    XCTAssertEqual(held.peaks.map(\.column), [100, 300], "the bump at 400 is 11 rows over the floor: not a peak")
    XCTAssertTrue(held.peaks.allSatisfy { $0.row <= held.threshold! }, "a rule's peak is never under the line")
    // Another Minimum height moves it, and the labels' scale decides the rows.
    XCTAssertEqual(state(rows(), rule: PeakRule(minimumHeight: 10, relativeHeight: 0)).threshold, 201 - 24)
    var unread = held
    unread.scale = nil
    XCTAssertEqual(PeakHold.thresholdRow(in: unread, rule: .standard), 200 - 14, "a division taken as 10 dB before the labels are read")
    // A line held high everywhere: its floor no higher than the middle of the graph's range (row 120 of 240), so the
    // threshold is 6 dB over that, and none with nothing held.
    XCTAssertEqual(state(Array(repeating: 5, count: 450)).threshold, 120 - 14)
    XCTAssertNil(state(Array(repeating: nil, count: 450)).threshold)
  }

  /// Where nothing reaches a peak's height the line is flat 1 dB under the threshold, and a signal rises out of it
  /// with its own shape. The held rows themselves are as they were.
  func testTheLineIsFlatWhereNothingReachesAPeaksHeight() {
    let quiet = state(rows())
    XCTAssertEqual(Set(quiet.lineRows), [190], "no signal: one flat line, 3 rows (1.25 dB) under 6 dB over the floor")
    XCTAssertEqual(Set(quiet.rows.compactMap { $0 }).count, 8, "the held rows keep the floor's shape")
    let held = state(rows(peaks: [(100, 60), (300, 150), (400, 190)]))
    let line = held.lineRows
    XCTAssertEqual(line[100 - 30], 60, "a peak stands out of it at its own height")
    XCTAssertEqual(line[300 - 30], 150)
    XCTAssertEqual(line[98 - 30], held.rows[98 - 30], "and with its own sides, down to the line")
    XCTAssertEqual(held.threshold, 186)
    XCTAssertEqual(line[400 - 30], 189, "a bump under a peak's height is under the line")
    XCTAssertEqual(line[200 - 30], 189)
    XCTAssertTrue(zip(line, held.rows).allSatisfy { $0! <= $1! }, "never lower than what's held")
    XCTAssertTrue(line.allSatisfy { $0! <= 189 }, "nor lower than 1 dB under the threshold")
    // It follows the floor as it moves: 20 rows lower, the line is too.
    let lower = state(rows().map { $0.map { $0 + 20 } })
    XCTAssertEqual(Set(lower.lineRows), [210])
    // Nothing seen in a column (under the tinySA's menu) stays nothing, and a state no rule has judged is as held.
    var covered = rows()
    for i in 400..<450 { covered[i] = nil }
    XCTAssertEqual(state(covered).lineRows.suffix(50).compactMap { $0 }, [])
    var raw = quiet
    raw.threshold = nil
    XCTAssertEqual(raw.lineRows, raw.rows)
  }

  /// A custom label whose peak falls under the line (its floor has risen since) lets go: no label points at what the
  /// line covers, and nothing cuts into the line (1.8.0: drawn from valley to valley around it, the line dived into
  /// the noise, custom labels at -66 dBm).
  func testALabelUnderTheLineLetsGoAndTheLineStaysFlat() {
    // A peak 11 rows over the floor at column 400, labelled by hand while the floor was lower.
    var held = state(rows(peaks: [(100, 60), (400, 190)]))
    XCTAssertEqual(held.threshold, 186)
    XCTAssertEqual(PeakHold.handTops([.init(column: 400, row: 190)], in: held), [], "under the line: let go")
    held.peaks = PeakHold.adding([.init(column: 400, row: 190)], to: held.peaks, in: held)
    XCTAssertEqual(held.lineRows[400 - 30], 189, "the line flat over it all the same, no V")
    XCTAssertEqual(held.lineRows.compactMap { $0 }.max(), 189, "nowhere under the line")
    XCTAssertEqual(held.lineRows[100 - 30], 60, "the peaks over the line as they were")
  }

  /// The line's flat part is faint and what rises above it full strength (`risen`): a peak that only just reaches
  /// a peak's height shows at full strength over the faint line, with nothing cut into the line for it.
  func testWhatRisesAboveTheLineIsAtFullStrength() throws {
    // Tops 14 and 15 rows over the floor (the threshold is 14 over it), and one 50 rows over.
    let held = state(rows(peaks: [(100, 150), (250, 186), (400, 185)]))
    XCTAssertEqual(held.threshold, 186)
    XCTAssertEqual(Set(held.peaks.map(\.column)), [100, 250, 400], "all three are peaks by the rule")
    let line = held.lineRows
    XCTAssertEqual(line.compactMap { $0 }.max(), 189, "flat 1 dB under the threshold, nowhere under that")
    let risen = try XCTUnwrap(PeakHold.risen(held))
    XCTAssertTrue(risen[100 - 30], "a strong peak at full strength")
    XCTAssertTrue(risen[400 - 30], "one a row over the threshold too")
    XCTAssertTrue(risen[250 - 30], "and one just at it: it rises 1 dB out of the line")
    XCTAssertFalse(risen[20], "the flat part faint")
    PeakHold.flatLine = false
    XCTAssertNil(PeakHold.risen(held), "off: one line at full strength")
  }

  /// A label only for a peak that punches through the line as drawn: one exactly at a peak's level rises at least
  /// 1 dB out of it at full strength, and a top at the line gets no label. A peak drawn at the line's own row had a
  /// label with nothing to see under it: "923 MHz −68 dBm" over a flat line (1.8.0 build 1028).
  func testAPeakAtItsLevelRisesADecibelOutOfTheLine() throws {
    // The threshold and the line where a small bump at 300 is under them: the same floor as with a top there.
    let quiet = state(rows(peaks: [(100, 150), (300, 195)]))
    let threshold = try XCTUnwrap(quiet.threshold)
    let line = try XCTUnwrap(quiet.lineRows[300 - 30])
    XCTAssertEqual(line - threshold, 3, "1 dB at 10 dB a division of 24 rows, rounded up: 1.25 dB")
    let at = state(rows(peaks: [(100, 150), (300, threshold)]))
    XCTAssertEqual(at.threshold, threshold)
    XCTAssertEqual(at.peaks.map(\.column), [100, 300], "at the level: a peak")
    XCTAssertEqual(at.lineRows[300 - 30], threshold, "drawn at its own height")
    XCTAssertGreaterThanOrEqual(Double(line - threshold) * abs(scale.perRow), PeakHold.lineGap, "1 dB over the line")
    XCTAssertTrue(try XCTUnwrap(PeakHold.risen(at))[300 - 30], "at full strength")
    let on = state(rows(peaks: [(100, 150), (300, line)]))
    XCTAssertEqual(on.peaks.map(\.column), [100], "a top at the line: no label")
    XCTAssertFalse(try XCTUnwrap(PeakHold.risen(on))[300 - 30], "and nothing risen there")
    // Never under 1 dB, and a row at least, at another scale or before the labels are read.
    var coarse = quiet
    coarse.scale = GraphScale(level0: 10, perRow: -20.0 / 24, start: 902_000_000, stop: 928_000_000)
    XCTAssertEqual(PeakHold.gapRows(in: coarse), 2, "20 dB a division: 1.67 dB")
    coarse.scale = GraphScale(level0: 10, perRow: -0.5, start: 902_000_000, stop: 928_000_000)
    XCTAssertEqual(PeakHold.gapRows(in: coarse), 2, "a whole 1 dB in 2 rows")
    coarse.scale = GraphScale(level0: 10, perRow: -2, start: 902_000_000, stop: 928_000_000)
    XCTAssertEqual(PeakHold.gapRows(in: coarse), 1, "a row at least")
    coarse.scale = nil
    XCTAssertEqual(PeakHold.gapRows(in: coarse), 3, "a division of 24 rows taken as 10 dB")
  }

  /// A custom label goes only on a true peak, a top at or above the line. A ⌘-click on a top under it labels
  /// nothing (`underLine`), a plain click there is the tinySA's tap, and the pointer shows no crosshair for either.
  func testACustomLabelGoesOnlyOnATopOverTheLine() throws {
    // Three peaks: the rule labels the highest (Number of peaks 1), one more stands over the line, one under it.
    let held = state(rows(peaks: [(100, 60), (300, 150), (400, 190)]), count: 1)
    XCTAssertEqual(held.peaks.map(\.column), [100])
    XCTAssertEqual(PeakHold.handPick(at: 300, 152, in: held), .top(.init(column: 300, row: 150)), "over the line: labelled")
    XCTAssertEqual(PeakHold.handPick(at: 400, 192, in: held), .underLine, "a top, but under the line")
    XCTAssertEqual(PeakHold.handPick(at: 250, 201, in: held), .underLine, "the floor's own bumps are under it too")
    XCTAssertEqual(PeakHold.handPick(at: 100, 62, in: held), .labelled)
    var live = held
    live.liveFloor = 201
    XCTAssertEqual(PeakHold.plainPick(at: 300, 152, in: live, rule: .standard), .top(.init(column: 300, row: 150)))
    XCTAssertEqual(PeakHold.plainPick(at: 400, 192, in: live, rule: .standard), .none, "a plain click there goes to the tinySA")
    // The hold itself: what a click would do is what it does.
    let hold = PeakHold(readsLabels: false)
    hold.peakCount = 1
    hold.seed(held)
    XCTAssertFalse(hold.wouldLabel(at: 400, 192, plain: false), "no crosshair where a ⌘-click would label nothing")
    XCTAssertFalse(hold.wouldLabel(at: 400, 192, plain: true))
    XCTAssertTrue(hold.wouldLabel(at: 300, 152, plain: false))
    XCTAssertEqual(hold.label(at: 400, 192), .underLine)
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.filter(\.byHand).count, 0, "nothing labelled")
    XCTAssertEqual(hold.label(at: 300, 152), .top(.init(column: 300, row: 150)))
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.filter(\.byHand).map(\.column), [300])
    // A label that's on a peak now under the line (its floor rose) can still be taken away by a click on it.
    var risen = held
    risen.peaks = PeakHold.adding([.init(column: 400, row: 190)], to: risen.peaks, in: risen)
    let later = PeakHold(readsLabels: false)
    later.peakCount = 1
    later.seed(risen)
    XCTAssertTrue(later.wouldLabel(at: 400, 192, plain: false), "the crosshair: a click takes it away")
    if case .removed = later.label(at: 400, 192) {} else { XCTFail("taken away") }
  }

  /// A picture for the eye (TINYSA_SCREEN_TEST_PICTURES, a folder): a real screen's held line, faint where it's
  /// flat, with a custom label on a small peak that's under the line now, as after the floor rose: the line stays
  /// flat over it.
  func testPictureOfALabelUnderTheLine() throws {
    let screen = try Fixture.screen("screen-915.png")
    let hold = PeakHold(readsLabels: false)
    hold.add(screen, at: start)
    var held = try XCTUnwrap(hold.state)
    held.scale = scale
    held = PeakHold.picked(held, count: 5, rule: .standard)
    let threshold = try XCTUnwrap(held.threshold)
    // The highest top under the line, away from the labelled peaks.
    let tops = held.rows.indices.compactMap { i -> PeakHold.Top? in
      guard let row = held.rows[i], row > threshold + 2, (150..<420).contains(i) else { return nil }
      let top = PeakHold.Top(column: held.graph.left + i, row: row)
      return PeakHold.standsAsAPeak(top, in: held) ? top : nil
    }
    let top = try XCTUnwrap(tops.min { $0.row < $1.row })
    held.peaks = PeakHold.adding([top], to: held.peaks, in: held)
    for i in held.peaks.indices { held.peaks[i].number = i + 1 }
    let flat = threshold + PeakHold.gapRows(in: held)
    XCTAssertEqual(held.lineRows[top.column - held.graph.left], flat, "the line stays flat over it")
    XCTAssertEqual(held.lineRows[10], flat)
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] else { return }
    let still = GIF.still(
      screen, caption: Caption(clock: start),
      options: GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels)), peaks: held)
    let url = URL(fileURLWithPath: folder).appendingPathComponent("label-under-the-line.png")
    let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try XCTUnwrap(still.image()), nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
  }

  /// A screen like the analyzer's: a dotted grid every 24 rows from x = 30, and a yellow trace at `row` across the
  /// graph with a peak up to `peak` at column 200.
  private func screen(row: Int, peak: Int) -> Snapshot {
    var screen = Snapshot(
      width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for y in stride(from: 0, through: 240, by: 24) {
      for x in stride(from: 30, to: 480, by: 2) { screen.pixels[y * 480 + x] = grey }
    }
    for y in stride(from: 0, through: 240, by: 2) { screen.pixels[y * 480 + 30] = grey }
    for x in 30..<480 { screen.pixels[row * 480 + x] = yellow }
    for y in peak...row { screen.pixels[y * 480 + 200] = yellow }
    return screen
  }

  /// A flat line seen after tinySA Markers: the reference level was still raised for the markers'
  /// readouts (+30 dBm at the top, the graph's bottom at −70 dBm), so the floor, under the graph, was drawn along
  /// its bottom line and held there. As the reference level came back down, those levels were kept as −70 dBm, a
  /// flat line over the real floor. A level that was on the bottom line isn't known, and is let go as the levels
  /// move.
  func testALevelDrawnOnTheGraphsBottomLineIsLetGoAsTheLevelsMove() throws {
    let raised = GraphScale(level0: 30, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let usual = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    // The floor (−75 dBm) under the raised graph: drawn on its bottom line, or on the row above it, where a ZS406 on
    // v1.4-345 draws it, with a −20 dBm peak (row 120 there).
    for row in [240, 239] {
      let hold = PeakHold(readsLabels: false)
      hold.add(screen(row: row, peak: 120), at: start, labels: raised)
      hold.know(raised, for: screen(row: row, peak: 120))
      let clipped = try XCTUnwrap(hold.state)
      XCTAssertEqual(clipped.rows[100], row, "held where it's drawn")
      XCTAssertEqual(clipped.rows[200 - 30], 120)
      // The reference level back at +10 dBm: the floor at row 204 (−75 dBm), the peak at row 72.
      let back = screen(row: 204, peak: 72)
      hold.know(usual, for: back)
      hold.add(back, at: start.addingTimeInterval(1), labels: usual)
      let moved = try XCTUnwrap(hold.state)
      XCTAssertEqual(moved.scale, usual)
      XCTAssertEqual(moved.rows[200 - 30], 72, "the peak's level moved with the levels")
      XCTAssertEqual(moved.rows[100], 204, "the floor is the one seen now, not the bottom line's −70 dBm (row 192)")
      XCTAssertFalse(moved.rows.contains { $0.map { (190...193).contains($0) } ?? false }, "no flat line left there")
    }
  }
}
