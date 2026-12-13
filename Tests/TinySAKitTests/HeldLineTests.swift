import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit

/// The held line as it's drawn (`PeakHold.State.lineRows`): flat at the level a top must reach to be a peak wherever
/// nothing held reaches it, with what does standing out of it. Only the line's look: the peaks, the list and what
/// programs read go by the held rows. A custom label goes only on a top at or above the line. All with Settings ›
/// Peaks › Flat held line on (`PeakHold.flatLine`), but the last, which has it off, as it is by default.
final class HeldLineTests: XCTestCase {
  override func setUp() { PeakHold.flatLine = true }
  override func tearDown() { PeakHold.flatLine = false }

  /// Off, the default: the held line is the held levels, as an analyzer's max hold is, and a custom label goes on
  /// any top that stands as a peak, as up to 1.7 (the owner's choice, 1.8.0).
  func testOffTheLineIsTheHeldLevels() {
    PeakHold.flatLine = false
    let held = state(rows(peaks: [(100, 60), (400, 190)]))
    XCTAssertNil(held.threshold)
    XCTAssertEqual(held.lineRows, held.rows, "the held levels, no flat line and no dip")
    XCTAssertEqual(PeakHold.handPick(at: 400, 192, in: held), .top(.init(column: 400, row: 190)), "a small top: labelled")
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
    // Never above the graph's top, and none with nothing held.
    XCTAssertEqual(state(Array(repeating: 5, count: 450)).threshold, 0)
    XCTAssertNil(state(Array(repeating: nil, count: 450)).threshold)
  }

  /// Where nothing reaches a peak's height the line is flat at the threshold, and a signal rises out of it with
  /// its own shape. The held rows themselves are as they were.
  func testTheLineIsFlatWhereNothingReachesAPeaksHeight() {
    let quiet = state(rows())
    XCTAssertEqual(Set(quiet.lineRows), [187], "no signal: one flat line, 6 dB over the floor")
    XCTAssertEqual(Set(quiet.rows.compactMap { $0 }).count, 8, "the held rows keep the floor's shape")
    let held = state(rows(peaks: [(100, 60), (300, 150), (400, 190)]))
    let line = held.lineRows
    XCTAssertEqual(line[100 - 30], 60, "a peak stands out of it at its own height")
    XCTAssertEqual(line[300 - 30], 150)
    XCTAssertEqual(line[98 - 30], held.rows[98 - 30], "and with its own sides, down to the line")
    XCTAssertEqual(held.threshold, 186)
    XCTAssertEqual(line[400 - 30], 186, "a bump under a peak's height is under the line")
    XCTAssertEqual(line[200 - 30], 186)
    XCTAssertTrue(zip(line, held.rows).allSatisfy { $0! <= $1! }, "never lower than what's held")
    XCTAssertTrue(line.allSatisfy { $0! <= 186 }, "nor lower than the threshold")
    // It follows the floor as it moves: 20 rows lower, the line is too.
    let lower = state(rows().map { $0.map { $0 + 20 } })
    XCTAssertEqual(Set(lower.lineRows), [207])
    // Nothing seen in a column (under the tinySA's menu) stays nothing, and a state no rule has judged is as held.
    var covered = rows()
    for i in 400..<450 { covered[i] = nil }
    XCTAssertEqual(state(covered).lineRows.suffix(50).compactMap { $0 }, [])
    var raw = quiet
    raw.threshold = nil
    XCTAssertEqual(raw.lineRows, raw.rows)
  }

  /// A labelled peak under the threshold (one labelled by hand whose floor has risen since) isn't covered: around
  /// it the line is the held one, from valley to valley, no deeper than a ripple under the peak's top, and flat
  /// again beyond.
  func testTheLineDipsToALabelledPeakUnderIt() {
    // A peak 11 rows over the floor at column 400, labelled by hand while the floor was lower.
    var held = state(rows(peaks: [(100, 60), (400, 190)]))
    XCTAssertEqual(held.threshold, 186)
    XCTAssertEqual(held.lineRows[400 - 30], 186, "unlabelled: under the line")
    held.peaks = PeakHold.adding([.init(column: 400, row: 190)], to: held.peaks, in: held)
    XCTAssertEqual(held.peaks.filter(\.byHand).map(\.column), [400])
    let line = held.lineRows
    XCTAssertEqual(line[400 - 30], 190, "the line comes down to the labelled peak")
    let stretch = PeakHold.stretch(of: .init(column: 400, row: 190), in: held)
    let ripple = PeakHold.rows(1, in: held)
    for column in stretch {
      XCTAssertEqual(line[column - 30], held.rows[column - 30].map { min($0, 190 + ripple) }, "column \(column): the held line itself")
    }
    XCTAssertEqual(line[stretch.lowerBound - 1 - 30], 186, "flat again left of its valley")
    XCTAssertEqual(line[stretch.upperBound + 1 - 30], 186, "and right of it")
    XCTAssertLessThan(stretch.count, 30, "only around the peak")
    XCTAssertEqual(line[100 - 30], 60, "the peaks over the line as they were")
  }

  /// A peak the rule labels that only just reaches a peak's height would be a ripple on the flat line, its label
  /// pointing at nothing: the held line is drawn around it too. One well over the line stands out by itself.
  func testTheLineShowsALabelledPeakThatBarelyReachesIt() {
    // Tops 14 and 15 rows over the floor (the threshold is 14 over it), and one 50 rows over.
    let held = state(rows(peaks: [(100, 150), (250, 186), (400, 185)]))
    XCTAssertEqual(held.threshold, 186)
    XCTAssertEqual(Set(held.peaks.map(\.column)), [100, 250, 400], "all three are peaks by the rule")
    let line = held.lineRows
    let ripple = PeakHold.rows(1, in: held)
    for column in [250, 400] {
      let stretch = PeakHold.stretch(of: .init(column: column, row: held.rows[column - 30]!), in: held)
      XCTAssertGreaterThan(stretch.count, 2)
      for c in stretch {
        XCTAssertEqual(line[c - 30], held.rows[c - 30].map { min($0, 186 + ripple) }, "column \(c): the held line, a ripple under the line at most")
      }
      XCTAssertGreaterThan(line[stretch.lowerBound - 30]!, 186, "its valley is under the line, so the top stands out")
    }
    let strong = PeakHold.stretch(of: .init(column: 100, row: 150), in: held)
    XCTAssertEqual(line[strong.lowerBound - 30], 186, "a peak well over the line keeps the flat line at its foot")
    // Unlabelled (Number of peaks 1), the two small ones are on the flat line.
    let one = state(rows(peaks: [(100, 150), (250, 186), (400, 185)]), count: 1)
    XCTAssertEqual(one.lineRows[248 - 30], 186)
  }

  /// A labelled peak just off the floor, its valleys in the noise: the line shows it, and goes no deeper than a ripple
  /// under itself (1.8.0: down to the valleys, a V 18 rows deep under the line, the owner's labels at -66 dBm).
  func testTheLineNeverDivesIntoTheNoiseAroundALabelledPeak() {
    // A small top 2 rows over the line, its valleys 12 rows under it.
    var deep = rows(peaks: [(100, 60)])
    for c in 380...420 { deep[c - 30] = 198 }
    deep[400 - 30] = 184
    for (k, c) in [399, 401].enumerated() { deep[c - 30] = 190 + k }
    var held = state(deep)
    XCTAssertEqual(held.threshold, 186)
    held.peaks = PeakHold.adding([.init(column: 400, row: 184)], to: held.peaks, in: held)
    let line = held.lineRows
    let ripple = PeakHold.rows(1, in: held)
    XCTAssertEqual(line[400 - 30], 184, "the peak shows")
    XCTAssertEqual(line.compactMap { $0 }.max(), 186 + ripple, "a ripple under the line at most, not the valleys")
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

  /// A picture for the eye (TINYSA_SCREEN_TEST_PICTURES, a folder): a real screen's held line with a custom label
  /// on a small peak that's under the line now, as after the floor rose, the line coming down to it.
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
    XCTAssertEqual(held.lineRows[top.column - held.graph.left], top.row, "the line comes down to it")
    XCTAssertEqual(held.lineRows[10], threshold)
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

  /// The flat line the owner saw after tinySA Markers: the reference level was still raised for the markers'
  /// readouts (+30 dBm at the top, the graph's bottom at −70 dBm), so the floor, under the graph, was drawn along
  /// its bottom line and held there. As the reference level came back down, those levels were kept as −70 dBm, a
  /// flat line over the real floor. A level that was on the bottom line isn't known, and is let go as the levels
  /// move.
  func testALevelDrawnOnTheGraphsBottomLineIsLetGoAsTheLevelsMove() throws {
    let raised = GraphScale(level0: 30, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let usual = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let hold = PeakHold(readsLabels: false)
    // The floor (−75 dBm) under the raised graph: drawn on its bottom line, with a −20 dBm peak (row 120 there).
    hold.add(screen(row: 240, peak: 120), at: start, labels: raised)
    hold.know(raised, for: screen(row: 240, peak: 120))
    let clipped = try XCTUnwrap(hold.state)
    XCTAssertEqual(clipped.rows[100], 240, "held on the bottom line")
    XCTAssertEqual(clipped.rows[200 - 30], 120)
    // The reference level back at +10 dBm: the floor at row 204 (−75 dBm), the peak at row 72.
    let back = screen(row: 204, peak: 72)
    hold.know(usual, for: back)
    hold.add(back, at: start.addingTimeInterval(1), labels: usual)
    let moved = try XCTUnwrap(hold.state)
    XCTAssertEqual(moved.scale, usual)
    XCTAssertEqual(moved.rows[200 - 30], 72, "the peak's level moved with the levels")
    XCTAssertEqual(moved.rows[100], 204, "the floor is the one seen now, not the bottom line's −70 dBm (row 192)")
    XCTAssertFalse(moved.rows.contains(192), "no flat line left at the old bottom's level")
  }
}
