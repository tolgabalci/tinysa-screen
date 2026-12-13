import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit

/// The tinySA's own menu open over the picture: the hold, its labels and the side list carry on as they were, and
/// only what the menu covers isn't drawn over. Real screens of a tinySA Ultra+ ZS406: the 915 MHz graph, with the
/// menu's column (the screen's last 80 pixels) from a real picture of the menu over it.
final class MenuOverHoldTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 100_000)
  private let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)

  /// `screen` with the tinySA's menu open: the menu's 80 columns from a picture of it.
  private func withMenu(_ screen: Snapshot) throws -> Snapshot {
    let menu = try Fixture.screen("screen-menu.png")
    var out = screen
    for y in 0..<screen.height {
      for x in (screen.width - 80)..<screen.width { out.pixels[y * screen.width + x] = menu.pixels[y * screen.width + x] }
    }
    return out
  }

  /// A burst drawn into `screen`'s yellow trace: a peak up to `row` at `column`.
  private func burst(_ screen: Snapshot, column: Int, row: Int) -> Snapshot {
    var out = screen
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for dx in -2...2 { for y in (row + abs(dx) * 12)..<200 { out.pixels[y * screen.width + column + dx] = yellow } }
    return out
  }

  func testTheMenusEdgeIsItsButtonsLeftEdge() throws {
    XCTAssertEqual(PeakHold.menuEdge(width: 480), 400, "80 pixels of buttons on a tinySA Ultra")
    XCTAssertEqual(PeakHold.menuEdge(width: 320), 240, "and on a tinySA")
    XCTAssertEqual(ScreenState.menu.peaksWidth(480), 400, "the hold is drawn up to the menu, no further")
    XCTAssertEqual(ScreenState.graph.peaksWidth(480), 480)
    XCTAssertEqual(ScreenState.numberKeypad.peaksWidth(480), 0, "a keypad covers it all")
    let plain = try Fixture.screen("screen-915.png")
    let open = try withMenu(plain)
    XCTAssertEqual(ScreenState.of(plain), .graph)
    XCTAssertEqual(ScreenState.of(open), .menu)
    // The menu's own picture: its buttons begin at column 400.
    let menu = try Fixture.screen("screen-menu.png")
    let lit = { (x: Int) in (40..<280).filter { ScreenState.buttonFace(menu, x, $0) }.count }
    XCTAssertGreaterThan(lit(402), 150, "a button's face just right of the edge")
  }

  /// What the menu leaves in sight says whether the labels changed: the same graph with and without the menu has
  /// one print, another reference level or span another.
  func testTheSidePrintTellsTheLabelsUnderAMenu() throws {
    let plain = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: plain))
    let open = try withMenu(plain)
    let side = graph.sidePrint(on: plain, upTo: 400)
    XCTAssertEqual(graph.sidePrint(on: open, upTo: 400), side, "the menu over it changes nothing of it")
    XCTAssertNotEqual(graph.labelPrint(on: open), graph.labelPrint(on: plain), "the levels' labels are under the menu")
    let raised = try Fixture.screen("screen-915-markers-trace2.png")  // +30 dBm at the top
    XCTAssertNotEqual(graph.sidePrint(on: raised, upTo: 400), side, "another reference level")
    let other = try Fixture.screen("screen-2400.png")
    XCTAssertNotEqual(graph.sidePrint(on: other, upTo: 400), side, "another span")
  }

  /// With the menu open the hold carries on: the peaks held stay with their numbers and their megahertz, a new
  /// one left of the menu is picked up with its own, and the side list takes it as it comes.
  func testTheHoldCarriesOnUnderTheMenu() throws {
    let plain = try Fixture.screen("screen-915.png")
    let hold = PeakHold(readsLabels: false)
    hold.window = 60
    hold.peakCount = 5
    var log = PeakLog()
    var nothing = 0
    hold.onChange = { state, _ in
      if state == nil { nothing += 1 }
      log.update(with: state)
    }
    let first = burst(plain, column: 150, row: 80)
    hold.add(first, at: start, labels: scale)
    hold.add(first, at: start.addingTimeInterval(1), labels: scale)
    let before = try XCTUnwrap(hold.state)
    XCTAssertNotNil(before.scale)
    let held = try XCTUnwrap(before.peaks.first { abs($0.column - 150) <= 2 })
    XCTAssertNotNil(held.frequency)
    let rows = log.entries.count
    XCTAssertGreaterThan(rows, 0)

    // The menu opens, and a second burst comes up left of it.
    let open = try withMenu(burst(first, column: 300, row: 100))
    hold.add(open, at: start.addingTimeInterval(2))
    hold.add(open, at: start.addingTimeInterval(3))
    let under = try XCTUnwrap(hold.state)
    XCTAssertEqual(under.scale, scale, "the labels are the ones known: nothing held apart")
    let still = try XCTUnwrap(under.peaks.first { abs($0.column - 150) <= 2 }, "the peak held before stays")
    XCTAssertEqual(still.number, held.number)
    XCTAssertEqual(still.frequency, held.frequency)
    XCTAssertEqual(still.time, held.time, "with its time")
    let new = try XCTUnwrap(under.peaks.first { abs($0.column - 300) <= 2 }, "the new one is picked up")
    XCTAssertNotNil(new.frequency, "with its megahertz, not its time alone")
    XCTAssertNotNil(new.level)
    XCTAssertEqual(new.label(hours24: true, unit: nil).count, 3, "time, megahertz and level")
    XCTAssertEqual(log.entries.count, rows + 1, "the side list takes it while the menu is open")
    // The two bursts' rows labelled (the picture's own signal at 460 has a row with no label).
    XCTAssertTrue(log.entries.filter { abs($0.column - 150) <= 2 || abs($0.column - 300) <= 2 }.allSatisfy(\.held))
    XCTAssertEqual(nothing, 0, "never told that nothing is held")
    XCTAssertEqual(under.graph, before.graph, "the graph the one held: no label moves")
    // Nothing is read from under the menu, and what was held there stays as it was.
    XCTAssertEqual(under.rows[420 - 30], before.rows[420 - 30])

    // The menu closes: as it was, the new peak still there.
    hold.add(burst(first, column: 300, row: 100), at: start.addingTimeInterval(4), labels: scale)
    let after = try XCTUnwrap(hold.state)
    XCTAssertEqual(Set(after.peaks.map(\.number)), Set(under.peaks.map(\.number)))
    XCTAssertEqual(log.entries.count, rows + 1)
  }

  /// A menu changes nothing of what the sweeps under it hold. A real TRACE menu over the 915 MHz graph, and the same
  /// sweeps with the menu's columns as the graph had them: the same threshold, the same peaks and the same line left
  /// of the menu, frame for frame.
  ///
  /// The quiet graph's one "peak" is a bump of the floor at column 460, 15 rows over the first sweep's floor where a
  /// peak needs 14. The next different sweep raises the held floor two rows and the bump is under the bar: the rule
  /// lets it go, with the menu and without it. That it went as the menu opened was the sweep, not the menu.
  func testTheSameSweepsHoldTheSameWithAMenuAndWithout() throws {
    let plain = try Fixture.screen("screen-915.png")
    let open = try Fixture.screen("screen-menu-trace.png")
    XCTAssertEqual(ScreenState.of(open), .menu)
    // The menu's sweep with no menu over it: the graph's own columns where the menu was.
    var bare = open
    let left = PeakHold.menuLeft(open)
    for y in 0..<open.height { for x in left..<open.width { bare.pixels[y * open.width + x] = plain.pixels[y * open.width + x] } }
    XCTAssertEqual(ScreenState.of(bare), .graph)
    func states(_ middle: Snapshot, labelled: Bool) throws -> [PeakHold.State] {
      let hold = PeakHold(readsLabels: false)
      let frames = [plain, plain, plain, middle, middle, plain, plain]
      return try frames.enumerated().map { i, frame in
        let known = frame.pixels == plain.pixels || labelled ? scale : nil
        hold.add(frame, at: start.addingTimeInterval(Double(i)), labels: known)
        return try XCTUnwrap(hold.state)
      }
    }
    let under = try states(open, labelled: false)
    let without = try states(bare, labelled: true)
    for (i, (a, b)) in zip(under, without).enumerated() {
      XCTAssertEqual(a.scale, scale, "frame \(i): the labels known all through")
      XCTAssertEqual(a.threshold, b.threshold, "frame \(i): the same bar")
      XCTAssertEqual(a.peaks.map(\.column), b.peaks.map(\.column), "frame \(i): the same peaks")
      XCTAssertEqual(Array(a.rows.prefix(left - 30)), Array(b.rows.prefix(left - 30)), "frame \(i): the same line left of the menu")
    }
    // The floor's bump: a peak by the first sweep's floor, under the bar once the floor has risen.
    XCTAssertEqual(under[0].peaks.map(\.column), [460])
    XCTAssertEqual(under[0].peaks.first.map { PeakHold.floorRow(in: under[0])! - $0.row }, 15, "15 rows over the floor, the bar 14")
    XCTAssertEqual(PeakHold.floorRow(in: under[3]), PeakHold.floorRow(in: under[0])! - 2, "the next sweep raises the held floor")
    XCTAssertEqual(under[3].peaks.count, 0)
    XCTAssertEqual(without[3].peaks.count, 0, "and with no menu too")
    XCTAssertEqual(under[3].rows[460 - 30], under[0].rows[460 - 30], "its level is still held under the menu")
  }

  /// Labels that did change under the menu (another span chosen in it) are still told: what's held goes apart
  /// until the new labels are read, as with no menu.
  func testOtherLabelsUnderTheMenuAreStillOtherLabels() throws {
    let plain = try Fixture.screen("screen-915.png")
    let hold = PeakHold(readsLabels: false)
    hold.add(plain, at: start, labels: scale)
    hold.add(plain, at: start.addingTimeInterval(1), labels: scale)
    XCTAssertNotNil(hold.state?.scale)
    let other = try withMenu(try Fixture.screen("screen-2400.png"))
    hold.add(other, at: start.addingTimeInterval(2))
    XCTAssertNil(hold.state?.scale, "another span under the menu: not the labels known")
  }

  /// A screenshot and a GIF draw the hold up to the menu's edge and not a pixel over it, the labels where they
  /// were: one the menu covers half of shows its other half.
  func testNothingIsDrawnOverTheMenu() throws {
    let plain = try Fixture.screen("screen-915.png")
    // A peak under where the menu will be, and one whose label straddles the menu's edge.
    let busy = burst(burst(plain, column: 390, row: 90), column: 440, row: 70)
    let hold = PeakHold(readsLabels: false)
    hold.peakCount = 5
    hold.add(busy, at: start, labels: scale)
    hold.add(busy, at: start.addingTimeInterval(1), labels: scale)
    let state = try XCTUnwrap(hold.state)
    XCTAssertTrue(state.peaks.contains { abs($0.column - 390) <= 2 })
    let open = try withMenu(busy)
    let options = GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels))
    let over = GIF.still(open, caption: Caption(clock: start), options: options, peaks: state)
    let bare = GIF.still(open, caption: Caption(clock: start), options: GIFOptions(scale: 2, showsDate: false, showsTime: false), peaks: nil)
    let whole = GIF.still(busy, caption: Caption(clock: start), options: options, peaks: state)
    let wholeBare = GIF.still(
      busy, caption: Caption(clock: start), options: GIFOptions(scale: 2, showsDate: false, showsTime: false), peaks: nil)
    var onMenu = 0
    var leftOfIt = 0
    var cutLabel = 0
    for y in 0..<640 {
      for x in 0..<960 {
        let changed = over.pixels[y * 960 + x] != bare.pixels[y * 960 + x]
        if x >= 800 { if changed { onMenu += 1 } } else if changed { leftOfIt += 1 }
        // The label's box as drawn with no menu, in the last columns left of the edge: there with the menu too.
        if x >= 790, x < 800, whole.pixels[y * 960 + x] != wholeBare.pixels[y * 960 + x] {
          if over.pixels[y * 960 + x] == whole.pixels[y * 960 + x] { cutLabel += 1 }
        }
      }
    }
    XCTAssertEqual(onMenu, 0, "not a pixel of the hold on the menu")
    XCTAssertGreaterThan(leftOfIt, 500, "the hold left of it as ever")
    XCTAssertGreaterThan(cutLabel, 20, "a label the menu covers part of shows the rest, where it was")
    if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] {
      let url = URL(fileURLWithPath: folder).appendingPathComponent("menu-over-the-labels.png")
      let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
      CGImageDestinationAddImage(destination, try XCTUnwrap(over.image()), nil)
      XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
  }
}
