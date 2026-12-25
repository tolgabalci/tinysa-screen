import XCTest

@testable import TinySAKit

extension PeakHold {
  /// The state after `screens`, one a second.
  fileprivate func state(after screens: [Snapshot], scale: GraphScale) -> State? {
    for (k, screen) in screens.enumerated() {
      add(screen, at: Date(timeIntervalSinceReferenceDate: Double(k)), labels: scale)
    }
    return state
  }
}

final class PeakHoldTests: XCTestCase {
  /// Text recognition made ready first, untimed: these tests wait a limited time for labels (`VisionWarm`).
  override class func setUp() {
    super.setUp()
    VisionWarm.once()
  }

  /// How long to wait for the labels to be read: a second, as a rule, but the first read after a macOS update takes
  /// most of a minute, the Mac's text recognition preparing itself for the program (here the tests) first.
  let labelsRead: TimeInterval = 60

  /// A frame the session marks as maybe stale (the live screen back after a pause, before its whole capture landed) is
  /// passed over: its labels may stand over the trace drawn at other levels.
  func testAFrameWhoseLevelsMayBeStaleIsPassedOver() throws {
    var screen = try Fixture.screen("screen-915.png")
    let scale = GraphScale(level0: -10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let hold = PeakHold()
    screen.levelsMayBeStale = true
    hold.add(screen, at: Date(), labels: scale)
    XCTAssertNil(hold.state)
    screen.levelsMayBeStale = false
    hold.add(screen, at: Date(), labels: scale)
    XCTAssertNotNil(hold.state)
  }

  /// Frames marked as maybe stale are read late, once the next unmarked one shows the labels didn't change across them:
  /// a burst in those sweeps is held as if they hadn't been marked. Up to 1.7 they were passed over for good. With the
  /// labels changed, they stay passed over.
  func testFramesMarkedStaleAreReadOnceTheScaleShowsUnchanged() throws {
    let quiet = try Fixture.screen("screen-915-big.png")  // the burst's labels and waterfall
    var burst = try Fixture.screen("screen-915-burst.png")
    let scale = GraphScale(level0: -10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let zero = Date(timeIntervalSinceReferenceDate: 0)
    let plain = PeakHold()
    for (k, screen) in [quiet, burst, quiet].enumerated() {
      plain.add(screen, at: zero.addingTimeInterval(Double(k)), labels: scale)
    }
    let marked = PeakHold()
    burst.levelsMayBeStale = true
    for (k, screen) in [quiet, burst, quiet].enumerated() {
      marked.add(screen, at: zero.addingTimeInterval(Double(k)), labels: scale)
    }
    let heard = try XCTUnwrap(plain.state).peaks.map(\.frequency)
    XCTAssertNotEqual(heard, try XCTUnwrap(PeakHold().state(after: [quiet], scale: scale)).peaks.map(\.frequency))
    XCTAssertEqual(try XCTUnwrap(marked.state).peaks.map(\.frequency), heard, "the burst held, late")
    let changed = PeakHold()
    for (k, screen) in [try Fixture.screen("screen-915.png"), burst, quiet].enumerated() {
      changed.add(screen, at: zero.addingTimeInterval(Double(k)), labels: scale)
    }
    XCTAssertNotEqual(changed.state?.peaks.map(\.frequency), heard, "another scale before the mark: passed over")
  }

  /// On a span from 0 Hz, the tinySA's own signal there and its skirt, down to where the trace first meets its floor,
  /// are no peak and no row: CHANNEL POWER on 0–15 MHz had one on a shoulder of the skirt, "338 kHz −34 dBm"
  /// (tinySA Ultra+ ZS406, v1.4-345: 1.8.0, modes frame E8).
  func testTheZeroHertzSkirtIsNoPeak() throws {
    let screen = try Fixture.screen("screen-channel-power-0hz.png")
    let scale = GraphScale(level0: 0, perRow: -10.0 / 31, start: 0, stop: 15_000_000)
    let hold = PeakHold()
    var log = PeakLog()
    for k in 0..<3 {
      hold.add(screen, at: Date(timeIntervalSinceReferenceDate: Double(k)), labels: scale)
      log.update(with: hold.state)
    }
    let state = try XCTUnwrap(hold.state)
    XCTAssertFalse(state.peaks.isEmpty, "the span's own peaks")
    for peak in state.peaks { XCTAssertGreaterThan(peak.frequency ?? 0, 1_000_000, "peak \(peak.number)") }
    for row in log.entries { XCTAssertGreaterThan(row.frequency, 1_000_000, "row \(row.megahertz)") }
  }

  /// The grid is found from the pixels, whatever the waterfall's size.
  func testFindsTheGraph() throws {
    let small = try XCTUnwrap(Graph.find(on: Fixture.screen("screen-915.png")))
    XCTAssertEqual([small.left, small.right, small.top, small.bottom], [30, 480, 0, 240])
    XCTAssertEqual(small.gridRows, stride(from: 0, through: 240, by: 24).map { $0 })
    let big = try XCTUnwrap(Graph.find(on: Fixture.screen("screen-915-big.png")))
    XCTAssertEqual([big.left, big.top, big.bottom], [30, 0, 180])
    XCTAssertEqual(big.gridRows[1], 18)
    let black = Snapshot(width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    XCTAssertNil(Graph.find(on: black))
  }

  /// The signal generator's form (MODE › Signal Generator, as a program's `menu 11 2` opened it on a tinySA Ultra+
  /// ZS406 with v1.4-345) has no graph: its buttons' edges were taken for a grid, so the hold started over and read
  /// their "labels". It holds on through it, as through a keypad.
  /// A held line that fills most of the span, as an RFID reader's inventory leaves it hopping over its band's channels:
  /// its middle is the signals' own level, but the floor stays no higher than the middle of the graph's range, so
  /// every channel standing over its valleys is still a peak (1.8.0 build 893: 0 of 20 peaks while the held line
  /// showed them all).
  func testAHeldLineFillingTheSpanKeepsItsPeaks() {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: Array(stride(from: 0, through: 240, by: 24)))
    let scale = GraphScale(level0: 10, perRow: -100.0 / 240, start: 902_000_000, stop: 928_000_000)
    // 50 channels 9 columns apart, their tops at +4 dBm, their valleys 8 dB down, and the band's edges at the noise.
    let rows = (0..<450).map { i -> Int? in
      guard (10..<440).contains(i) else { return 200 }
      let d = abs((i - 10) % 9 - 4)
      return 15 + 5 * d
    }
    var state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: Date(), window: 300)
    let median = PeakHold.floorRow(in: state) ?? 0
    XCTAssertLessThan(median, 40, "the held line's middle is the signals' level")
    XCTAssertEqual(PeakHold.peaks(in: state, count: 20).count, 20, "no live trace known: under the graph's middle")
    // The live trace at the noise: the floor has risen, and goes no higher than halfway to the highest held.
    state.liveRows = (0..<450).map { 200 + $0 % 3 }
    XCTAssertEqual(PeakHold.peaks(in: state, count: 20).count, 20)
    // A band filled low, its tops at −50 dBm (row 144) under a +10 dBm reference: still a peak each.
    state.rows = rows.map { $0.map { $0 == 200 ? 200 : $0 + 129 } }
    XCTAssertEqual(PeakHold.peaks(in: state, count: 20).count, 20, "a band filled low")
    // Held noise a few dB over the live: the floor hasn't risen, and the noise has no peaks.
    state.rows = (0..<450).map { 195 + ($0 * 7) % 5 }
    XCTAssertEqual(PeakHold.peaks(in: state, count: 20).count, 0, "noise")
  }

  /// The tinySA's words are letters, a few pixels wide: a trace's steep edge drawn white where traces cross, a pixel
  /// or two wide and a line tall, isn't (1.8.0 build 891: labels kept clear of such strokes and moved back after).
  func testAStrokeIsNotWords() {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: Array(stride(from: 0, through: 240, by: 24)))
    var screen = Snapshot(
      width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    for y in 56..<79 { screen.pixels[y * 480 + 95] = Snapshot.pixel(r: 200, g: 200, b: 200) }
    for y in 100..<108 {
      for x in 200..<222 where (x + y) % 3 != 0 { screen.pixels[y * 480 + x] = Snapshot.pixel(r: 255, g: 255, b: 255) }
    }
    let words = PeakHold.words(on: screen, graph: graph)
    XCTAssertEqual(words.map(\.x), [200], "the letters, not the stroke")
  }

  /// A trace across a level's label at the graph's right edge (a strong signal at the graph's top right) changes the
  /// labels' fingerprint for a sweep, while the span and the panel's levels say the same: what's held stays as it is,
  /// its peaks numbered as before (1.8.0 build 891: every held label left and came back at such a sweep).
  func testATraceAcrossALevelLabelKeepsWhatIsHeld() throws {
    let screen = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let scale = GraphScale(level0: 10, perRow: -0.4166666666666667, start: 902_000_000, stop: 928_000_000)
    let hold = PeakHold(readsLabels: false)
    hold.peakCount = 20
    let start = Date(timeIntervalSinceReferenceDate: 0)
    for k in 0..<3 { hold.add(screen, at: start.addingTimeInterval(Double(k)), labels: scale) }
    let before = try XCTUnwrap(hold.state).peaks.map(\.number)
    XCTAssertFalse(before.isEmpty)
    // A sweep with nothing in it (what's held is more than any sweep holds), and every other pixel of the top levels'
    // labels hidden, as a trace across them hides them.
    var pixels = screen.pixels.map { Graph.isTrace($0) ? Snapshot.pixel(r: 0, g: 0, b: 0) : $0 }
    let levels = graph.labelRegions(screen)[0]
    for y in levels.minY..<min(levels.maxY, graph.gridRows[1] + 10) {
      for x in levels.minX..<levels.maxX where Graph.isLabel(pixels[y * screen.width + x]) && (x + y) % 2 == 0 {
        pixels[y * screen.width + x] = Snapshot.pixel(r: 0, g: 0, b: 0)
      }
    }
    let crossed = Snapshot(width: screen.width, height: screen.height, pixels: pixels)
    XCTAssertNotEqual(graph.labelPrint(on: crossed), graph.labelPrint(on: screen))
    hold.add(crossed, at: start.addingTimeInterval(3))
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.map(\.number), before, "what's held, as it was")
    hold.add(screen, at: start.addingTimeInterval(4))
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.map(\.number), before)
  }

  func testTheHoldLeavesAFormAlone() throws {
    let form = try Fixture.screen("screen-generator-form.png")
    XCTAssertEqual(ScreenState.of(form), .form)
    let scale = GraphScale(level0: -10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let hold = PeakHold()
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    hold.add(try Fixture.screen("screen-915.png"), at: t0, labels: scale)
    let before = try XCTUnwrap(hold.state)
    hold.add(form, at: t0.addingTimeInterval(1), labels: scale)
    XCTAssertEqual(hold.state?.graph, before.graph, "the graph kept")
    XCTAssertEqual(hold.state?.since, before.since, "not started over")
  }

  /// MULTI BAND on (FREQUENCY › MULTI BAND): its frequency line names no start or stop, so the labels can't be read.
  /// The peaks stand aside while it's on, what was held going as it begins, and come back once it's off.
  func testThePeaksStandAsideWhileMultiBandIsOn() throws {
    let screen = try Fixture.screen("screen-915.png")
    let scale = GraphScale(level0: -10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let hold = PeakHold()
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    hold.add(screen, at: t0, labels: scale)
    XCTAssertNotNil(hold.state)
    hold.multiBand = true
    hold.add(screen, at: t0.addingTimeInterval(1), labels: scale)
    XCTAssertNil(hold.state, "what was held goes")
    hold.add(screen, at: t0.addingTimeInterval(2), labels: scale)
    XCTAssertNil(hold.state, "nothing taken while it's on")
    hold.multiBand = false
    hold.add(screen, at: t0.addingTimeInterval(3), labels: scale)
    XCTAssertEqual(hold.state?.since, t0.addingTimeInterval(3), "back, from the first picture after")
  }

  /// The live trace (yellow) is found in every column of the graph, and nothing else is taken for it: not the green
  /// max hold above it, nor white text.
  func testReadsTheTrace() throws {
    let screen = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let rows = graph.traceRows(on: screen)
    XCTAssertEqual(rows.count, 450)
    XCTAssertGreaterThan(rows.compactMap { $0 }.count, 440)
    XCTAssertEqual(rows[240 - 30], 216)
    // The noise floor sits between -80 and -60 dBm here: rows 168 to 216.
    for row in rows.compactMap({ $0 }) { XCTAssertTrue((168...228).contains(row), "row \(row)") }
  }

  /// A marker's readout, written in the trace's yellow at the top of the graph ("1: 166.4MHz -55.4dBm"), isn't taken
  /// for the trace (issue #1), nor its peaks; a trace reaching up into the text, or drawn there alone, still is.
  func testMarkerReadoutIsNotTheTrace() throws {
    let clean = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: clean))
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    let black = Snapshot.pixel(r: 0, g: 0, b: 0)
    var screen = clean
    // Glyph-like boxes and strokes, 10 rows high, across the left half of the graph.
    for cell in 0..<26 {
      let x0 = 32 + cell * 8
      for y in 2...11 {
        screen.pixels[y * 480 + x0] = yellow
        if cell % 3 != 1 { screen.pixels[y * 480 + x0 + 5] = yellow }
      }
      for x in x0...(x0 + 5) where cell % 2 == 0 {
        screen.pixels[2 * 480 + x] = yellow
        screen.pixels[11 * 480 + x] = yellow
      }
    }
    // A spike from the trace up into the text's rows, and, in another column, the trace drawn there alone.
    let spike = 300
    let spikeBottom = try XCTUnwrap(graph.traceRows(on: clean)[spike - 30])
    for y in 6...spikeBottom { screen.pixels[y * 480 + spike] = yellow }
    let alone = 400
    for y in 0...240 where Graph.isTrace(screen.pixels[y * 480 + alone]) { screen.pixels[y * 480 + alone] = black }
    for y in 10...12 { screen.pixels[y * 480 + alone] = yellow }

    let rows = graph.traceRows(on: screen)
    let cleanRows = graph.traceRows(on: clean)
    for x in 32..<240 { XCTAssertEqual(rows[x - 30], cleanRows[x - 30], "column \(x)") }
    XCTAssertEqual(rows[spike - 30], 6)
    // The live trace's yellow gone from the column, the picture's other traces still below: a run in the top two
    // divisions over them is text, as where other traces cover the live one under MEASURE's readouts (1.8.0, M-27).
    XCTAssertNil(rows[alone - 30])
    // A column with nothing of any trace's under the text, its neighbours' trace far below: the text isn't the trace,
    // which the firmware draws as a joined line (1.8.0, M-27: one frame of MEASURE held "902.46 MHz 2 dBm").
    var gap = screen
    let bare = 200
    for y in 13...310 { gap.pixels[y * 480 + bare] = black }
    XCTAssertNil(graph.traceRows(on: gap)[bare - 30])

    // With the text alone, the hold finds the same peaks as without it.
    var text = screen
    for y in 0...240 {
      for x in [spike, alone] { text.pixels[y * 480 + x] = clean.pixels[y * 480 + x] }
    }
    let (withText, without) = (PeakHold(), PeakHold())
    withText.add(text, at: Date())
    without.add(clean, at: Date())
    let peaks = try XCTUnwrap(withText.state?.peaks)
    XCTAssertEqual(peaks.map(\.column), without.state?.peaks.map(\.column))
    XCTAssertEqual(peaks.map(\.row), without.state?.peaks.map(\.row))
    XCTAssertTrue(peaks.allSatisfy { $0.row > 11 })
  }

  /// A strong signal's flat top in the top two divisions, the analyzer's Max Decay just under it, is the live trace
  /// whole (a tinySA Ultra+ ZS406 on v1.4-345 under an RFID reader, −7 dBm at 909 MHz): taken for readouts' text, its
  /// top columns were dropped and the held line fell to the floor there, two peaks for one signal (1.8.0).
  func testAStrongTopOverMaxDecayIsTheTrace() throws {
    let screen = try Fixture.screen("screen-915-strong-top.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let rows = graph.traceRows(on: screen)
    // The hump's top, 159 to 162, at the top of the yellow there (row 42 or 45).
    for x in 150...170 { XCTAssertNotNil(rows[x - graph.left], "column \(x)") }
    for x in 159...162 { XCTAssertLessThanOrEqual(try XCTUnwrap(rows[x - graph.left]), 45, "column \(x)") }
    // One peak on the hump's crown (its shoulder at 150, 9 dB over the dip beside it, is a peak of its own).
    let hold = PeakHold(readsLabels: false)
    hold.add(screen, at: Date())
    let tops = try XCTUnwrap(hold.state).peaks.filter { (155...170).contains($0.column) }
    XCTAssertEqual(tops.count, 1, "\(tops.map(\.column))")
  }

  /// Marker 1's symbol as a tinySA Ultra draws it over the traces (the firmware's `marker_bitmap`, 11 × 14): "#" its
  /// plate, in the trace's colour, and "o" black, its number and a border; its tip is just above the marker's point.
  static let ultraMarker = [
    "ooooooooooo",
    "o#########o",
    "o####oo###o",
    "o###ooo###o",
    "o##o#oo###o",
    "o####oo###o",
    "o####oo###o",
    "o####oo###o",
    "o####oo###o",
    "o####oo###o",
    ".o##oooo#o.",
    "..o#####o..",
    "...o###o...",
    "....o#o....",
  ]

  /// The same on a tinySA (7 × 10, without a border).
  static let tinySAMarker = [
    "#######",
    "###o###",
    "##oo###",
    "###o###",
    "###o###",
    "###o###",
    "##ooo##",
    ".#####.",
    "..###..",
    "...#...",
  ]

  /// `symbol` drawn on `screen` in trace 1's yellow, as the analyzer draws a marker at `point`.
  func draw(_ symbol: [String], at point: (x: Int, y: Int), on screen: inout Snapshot) {
    let (yellow, black) = (Snapshot.pixel(r: 255, g: 255, b: 0), Snapshot.pixel(r: 0, g: 0, b: 0))
    let (left, top) = (point.x - symbol[0].count / 2, point.y - symbol.count)
    for (row, line) in symbol.enumerated() {
      for (column, mark) in line.enumerated() where mark != "." {
        screen.pixels[(top + row) * screen.width + left + column] = mark == "#" ? yellow : black
      }
    }
  }

  /// The window's hold passes over a screen with the analyzer's markers on it (`passesOverMarkers`). Eight markers'
  /// readouts take four lines over the graph's top, more than a readout is told from the trace in; the lower ones read
  /// as the trace's tops, and were held as levels after the markers went, the window's peaks chosen again.
  func testTheWindowsHoldPassesOverTheAnalyzersMarkers() throws {
    let clean = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: clean))
    let plain = PeakHold()
    plain.add(clean, at: Date())
    let cleanState = try XCTUnwrap(plain.state)
    let highest = try XCTUnwrap(cleanState.peaks.first)
    // Readout lines in two columns from the graph's top, 10 rows high and 11 apart, the last one past the rows a
    // readout is told from the trace in; marker 1's symbol on the highest peak.
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    var marked = clean
    let textBottom = graph.gridRows.count > 2 ? graph.gridRows[2] : graph.top
    var lineTop = graph.top + 2
    while lineTop <= textBottom + 1 {
      for half in 0..<2 {
        for cell in 0..<18 {
          let x0 = graph.left + 6 + half * 220 + cell * 8
          for y in lineTop...(lineTop + 9) {
            marked.pixels[y * 480 + x0] = yellow
            if cell % 3 != 1 { marked.pixels[y * 480 + x0 + 5] = yellow }
          }
          for x in x0...(x0 + 5) where cell % 2 == 0 { marked.pixels[lineTop * 480 + x] = yellow }
        }
      }
      lineTop += 11
    }
    draw(Self.ultraMarker, at: (x: highest.column, y: highest.row), on: &marked)
    XCTAssertTrue(AnalyzerMarkers.shown(on: marked))
    let reading = PeakHold()
    reading.add(marked, at: Date())
    XCTAssertNotEqual(reading.state?.rows, cleanState.rows, "a hold that reads it takes the lower lines for the trace")

    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let window = PeakHold()
    window.passesOverMarkers = true
    window.add(marked, at: start)
    XCTAssertNil(window.state, "nothing read from the screen with the markers")
    window.add(clean, at: start.addingTimeInterval(1))
    XCTAssertEqual(window.state?.rows, cleanState.rows)
    window.add(marked, at: start.addingTimeInterval(2))
    XCTAssertEqual(window.state?.rows, cleanState.rows, "nor held from the next one")
    XCTAssertEqual(window.state?.peaks.map(\.column), cleanState.peaks.map(\.column))
  }

  /// Nor is a marker's symbol (issue #1's screen has marker 1's): a plate in the trace's yellow, pointing down at the
  /// marker's point, with its number in black. With the marker on a peak, the plate held the peak 13 rows too high
  /// (5 dB here, 4 dB on the issue's screen), and elsewhere it made a peak of its own. A trace rising past the plate
  /// still counts from its top.
  func testMarkerSymbolIsNotTheTrace() throws {
    let clean = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: clean))
    let cleanRows = graph.traceRows(on: clean)
    let without = PeakHold()
    without.add(clean, at: Date())
    let cleanPeaks = try XCTUnwrap(without.state?.peaks)
    let highest = try XCTUnwrap(cleanPeaks.first)
    // Marker 1 on the highest peak, where a peak search puts it, or on the trace's highest point in the left half,
    // which isn't a peak.
    let column = try XCTUnwrap((40..<240).min { (cleanRows[$0 - 30] ?? .max, $0) < (cleanRows[$1 - 30] ?? .max, $1) })
    let point = (x: column, y: try XCTUnwrap(cleanRows[column - 30]))
    for marker in [(x: highest.column, y: highest.row), point] {
      var screen = clean
      draw(Self.ultraMarker, at: marker, on: &screen)
      let rows = graph.traceRows(on: screen)
      for x in 30..<480 { XCTAssertEqual(rows[x - 30], cleanRows[x - 30], "column \(x), marker at \(marker.x)") }
      let withMarker = PeakHold()
      withMarker.add(screen, at: Date())
      XCTAssertEqual(withMarker.state?.peaks.map(\.column), cleanPeaks.map(\.column), "marker at \(marker.x)")
      XCTAssertEqual(withMarker.state?.peaks.map(\.row), cleanPeaks.map(\.row), "marker at \(marker.x)")
    }

    // On the issue's screen the trace rose past the plate beside the marker's point; the analyzer drew the symbol over
    // it, its border hiding a row of it.
    var risen = clean
    for y in (point.y - 20)...point.y { risen.pixels[y * 480 + point.x + 1] = Snapshot.pixel(r: 255, g: 255, b: 0) }
    draw(Self.ultraMarker, at: point, on: &risen)
    let risenRows = graph.traceRows(on: risen)
    XCTAssertEqual(risenRows[point.x + 1 - 30], point.y - 20)
    XCTAssertEqual(risenRows[point.x - 30], point.y)
  }

  /// The analyzer's own symbols are told by their shape: a recorded screen has markers 1 to 5 on its green trace, found
  /// in green where they are; nothing on any recorded screen is taken for one in the trace's yellow.
  func testFindsTheAnalyzersMarkerSymbols() throws {
    let burst = try Fixture.screen("screen-915-burst.png")
    let graph = try XCTUnwrap(Graph.find(on: burst))
    let green = graph.markerSymbols(
      on: burst,
      colour: { pixel in
        let (r, g, b) = Snapshot.rgb(pixel)
        return g > 200 && r < 0x90 && b < 0x90
      })
    XCTAssertEqual(green.map { [$0.x, $0.y] }, [[240, 46], [30, 47], [98, 47], [199, 47], [137, 105]])
    let recorded = [
      "screen-915.png", "screen-915-big.png", "screen-915-burst.png", "screen-433.png", "screen-2400.png",
      "screen-2400-later.png",
    ]
    for name in recorded {
      let screen = try Fixture.screen(name)
      let graph = try XCTUnwrap(Graph.find(on: screen), name)
      XCTAssertTrue(graph.markerSymbols(on: screen).isEmpty, name)
    }
  }

  /// With the analyzer's menu open, its markers on the graph beside the menu are seen (the app's hold is drawn there
  /// too); a marker's shape among the menu's buttons isn't one on the graph.
  func testMarkersBesideAnOpenMenuAreSeen() throws {
    for name in ["screen-menu.png", "screen-menu-frequency.png", "screen-menu-speed.png"] {
      let menu = try Fixture.screen(name)
      XCTAssertEqual(ScreenState.of(menu), .menu, name)
      XCTAssertTrue(AnalyzerMarkers.shown(on: menu, menuOpen: true), "\(name): markers 1 to 6 beside the menu")
    }
    var marked = try Fixture.screen("screen-915.png")
    draw(Self.ultraMarker, at: (x: PeakHold.menuLeft(width: marked.width) + 20, y: 120), on: &marked)
    XCTAssertTrue(AnalyzerMarkers.shown(on: marked), "on the graph with no menu open")
    XCTAssertFalse(AnalyzerMarkers.shown(on: marked, menuOpen: true), "where a menu's buttons would be")
  }

  /// The analyzer's own markers are told on its screen in any trace's colour (the Peaks menu's last choice turns
  /// them on, and markers turned on at the analyzer turn the app's peaks off): the recorded screen's green ones, one
  /// drawn in yellow; none on the recorded screens without.
  func testTheAnalyzersOwnMarkersAreSeen() throws {
    XCTAssertTrue(AnalyzerMarkers.shown(on: try Fixture.screen("screen-915-burst.png")), "green, markers 1 to 5")
    let clean = try Fixture.screen("screen-915.png")
    var marked = clean
    draw(Self.ultraMarker, at: (x: 200, y: 120), on: &marked)
    XCTAssertTrue(AnalyzerMarkers.shown(on: marked), "yellow")
    for name in ["screen-915.png", "screen-915-big.png", "screen-433.png", "screen-2400.png", "screen-2400-later.png"] {
      XCTAssertFalse(AnalyzerMarkers.shown(on: try Fixture.screen(name)), name)
    }
    // On: the peaks' markers each following its peak, the rest off and not tracking; off: all eight, none tracking.
    let on = AnalyzerMarkers.on(5)
    XCTAssertEqual(on.filter { $0.hasSuffix(" on") && !$0.contains("tracking") }.count, 5)
    XCTAssertEqual(on.filter { $0.hasSuffix("tracking on") }.count, 5)
    XCTAssertEqual(on.filter { $0.hasSuffix("tracking off") }, (6...8).map { "marker \($0) tracking off" })
    XCTAssertEqual(on.filter { $0.range(of: #"^marker \d off$"#, options: .regularExpression) != nil }.count, 3)
    // Number of peaks' default, 15: all eight, none off.
    let all = AnalyzerMarkers.on(15)
    XCTAssertEqual(all.filter { $0.hasSuffix("tracking on") }.count, 8)
    XCTAssertFalse(all.contains { $0.range(of: #"^marker \d off$"#, options: .regularExpression) != nil })
    XCTAssertEqual(AnalyzerMarkers.off.filter { $0.hasSuffix("tracking off") }.count, 8)
    XCTAssertEqual(AnalyzerMarkers.off.filter { $0.range(of: #"^marker \d off$"#, options: .regularExpression) != nil }.count, 8)
  }

  /// Holding their peaks: trace 2 turned on and held at its highest from now, the markers on it, so they and their
  /// readouts are green; Max Decay moved to trace 3, hidden under a 1-minute Peak hold time; started over by setting
  /// its calc off and back; put back with them, trace 2 in Max Decay and trace 3 off. A hold on trace 3 from before
  /// 1.7.0 is still started over and put back off.
  func testTheAnalyzersMarkersHoldTheirPeaksOnTrace2() throws {
    XCTAssertEqual(AnalyzerMarkers.holdTrace, 2)
    let on = AnalyzerMarkers.on(12, holdingOn: AnalyzerMarkers.holdTrace)
    XCTAssertEqual(
      Array(on.prefix(7)),
      [
        "trace 2 view on", "trace 2 freeze off", "calc 2 off", "calc 2 maxh", "calc 3 maxd", "trace 3 freeze off",
        "trace 3 view on",
      ])
    XCTAssertTrue(AnalyzerMarkers.on(5, holdingOn: 2, hidingDecay: true).contains("trace 3 view off"))
    XCTAssertFalse(AnalyzerMarkers.on(5, holdingOn: 2, hidingDecay: true).contains("trace 3 view on"))
    XCTAssertFalse(on.contains { $0.hasPrefix("trace 4") || $0.hasPrefix("calc 4") }, "Trace 4 is the person's")
    XCTAssertEqual(on.filter { $0.hasSuffix(" trace 2") }.count, 8, "eight markers at most, each on the held trace")
    XCTAssertFalse(on.contains { $0.hasSuffix(" trace 1") })
    XCTAssertEqual(AnalyzerMarkers.on(3).filter { $0.hasSuffix(" trace 1") }.count, 3, "the live trace, not held")
    XCTAssertFalse(AnalyzerMarkers.on(3).contains { $0.hasPrefix("calc") || $0.hasPrefix("trace") })
    XCTAssertEqual(AnalyzerMarkers.startOver(), ["calc 2 off", "calc 2 maxh"])
    XCTAssertEqual(AnalyzerMarkers.startOver(AnalyzerMarkers.formerHoldTrace), ["calc 3 off", "calc 3 maxh"])
    let another = AnalyzerMarkers.on(4, holdingOn: 2, startingOver: false)
    XCTAssertFalse(another.contains { $0.hasPrefix("calc") || $0.hasPrefix("trace") }, "another count keeps what's held")
    XCTAssertEqual(another.filter { $0.hasSuffix(" trace 2") }.count, 4)
    XCTAssertEqual(
      AnalyzerMarkers.on(4, holdingOn: 3, startingOver: false).filter { $0.hasSuffix(" trace 3") }.count, 4)
    XCTAssertEqual(
      Array(AnalyzerMarkers.off(holding: 2).suffix(4)),
      ["calc 2 maxd", "calc 3 off", "trace 3 freeze off", "trace 3 view off"])
    XCTAssertFalse(AnalyzerMarkers.off(holding: 2).contains("trace 2 view off"), "Max Decay hidden or shown after")
    XCTAssertEqual(Array(AnalyzerMarkers.off(holding: 3).suffix(2)), ["calc 3 off", "trace 3 view off"])
    XCTAssertEqual(AnalyzerMarkers.off(holding: nil), AnalyzerMarkers.off, "the person's own markers' traces kept")
    // Put back off, each marker goes back to the live trace once it's off: one turned on later from the tinySA's
    // MARKER menu keeps its trace, and on a hidden trace it was drawn nowhere (a tinySA Ultra+ on v1.4-345).
    for held in [2, 3] {
      let off = AnalyzerMarkers.off(holding: held)
      let traceBack = try XCTUnwrap(off.firstIndex(of: "calc \(held) \(held == 2 ? "maxd" : "off")"))
      for n in 1...AnalyzerMarkers.count {
        let back = try XCTUnwrap(off.firstIndex(of: "marker \(n) trace 1"), "marker \(n)")
        XCTAssertGreaterThan(back, try XCTUnwrap(off.firstIndex(of: "marker \(n) off")), "marker \(n), once it's off")
        XCTAssertLessThan(back, traceBack, "marker \(n)")
      }
    }
    // Which traces can be taken: off, or in Max Decay as recommended; one on in another mode is the person's.
    let two = "1: dBm 10.0 10.0\n2: dBm 10.0 10.0"
    let usage = "usage: calc [{trace#}] off|minh|maxh|maxd|aver4|aver16|aver|quasi|log|lin\r\n"
    XCTAssertTrue(AnalyzerMarkers.free(2, trace: two, calc: usage + "MAXD"))
    XCTAssertFalse(AnalyzerMarkers.free(2, trace: two, calc: usage + "MAXH"))
    XCTAssertFalse(AnalyzerMarkers.free(2, trace: two, calc: usage + "OFF"))
    XCTAssertTrue(AnalyzerMarkers.free(3, trace: two, calc: usage + "AVER4"), "off: free whatever its calc")
    XCTAssertFalse(AnalyzerMarkers.off.contains { $0.contains(" trace ") })
    let reply = "1: dBm 10.000000000 10.000000000 \n2: dBm 10.000000000 10.000000000"
    XCTAssertTrue(AnalyzerMarkers.traceOn(2, in: reply))
    XCTAssertFalse(AnalyzerMarkers.traceOn(3, in: reply))
    XCTAssertTrue(AnalyzerMarkers.traceOn(3, in: reply + "\n3: dBm 10.0 10.0"))
  }

  /// The markers take Traces 2 and 3 only when each is off, in Max Decay, or the markers' own Max Hold: moving a hold
  /// from Trace 3 and choosing them again included. Otherwise they follow the live trace, and what they held is put
  /// back but a trace the person's own (a 1.6.x Trace 2 in Average 16 stays so, and isn't put in Max Decay later).
  func testTheMarkersTakeTracesTwoAndThreeOnlyWhenFree() throws {
    let usage = "usage: calc [{trace#}] off|minh|maxh|maxd|aver4|aver16|aver|quasi|log|lin\r\n"
    let all = "1: dBm 10.0 10.0\n2: dBm 10.0 10.0\n3: dBm 10.0 10.0"
    func read(_ two: String, _ three: String, trace: String = all) -> [String] { [trace, usage + two, usage + three] }
    // From before 1.7.0: held on Trace 3 in Max Hold, Max Decay on Trace 2. Moved.
    let former = AnalyzerMarkers.formerHoldTrace
    XCTAssertEqual(AnalyzerMarkers.inUse(read("MAXD", "MAXH"), held: former), [])
    let moved = AnalyzerMarkers.turnOn(5, holding: true, before: former, hidingDecay: true)
    XCTAssertEqual(moved.held, 2)
    XCTAssertTrue(moved.commands.contains("calc 3 maxd") && moved.commands.contains("calc 2 maxh"))
    // Trace 2 in Average 16, the person's: not moved. The markers on the live trace, Trace 3 put back off, Trace 2
    // left as it is.
    let inUse = AnalyzerMarkers.inUse(read("A16", "MAXH"), held: former)
    XCTAssertEqual(inUse, [2])
    let live = AnalyzerMarkers.turnOn(5, holding: inUse.isEmpty, inUse: inUse, before: former, hidingDecay: true)
    XCTAssertNil(live.held)
    XCTAssertFalse(live.commands.contains { $0.hasPrefix("calc 2") || $0.hasPrefix("trace 2") }, "\(live.commands)")
    XCTAssertEqual(Array(live.commands.suffix(2)), ["calc 3 off", "trace 3 view off"])
    XCTAssertEqual(live.commands.filter { $0.hasSuffix(" trace 1") }.count, 5 + AnalyzerMarkers.count)
    // Chosen again with the hold on Trace 2: its own Max Hold is free, Trace 3's Max Decay too.
    XCTAssertEqual(AnalyzerMarkers.inUse(read("MAXH", "MAXD"), held: 2), [])
    // Trace 3 changed by the person while they were on: no longer taken, and left as it is.
    let changed = AnalyzerMarkers.inUse(read("MAXH", "AVER4"), held: 2)
    XCTAssertEqual(changed, [3])
    let back = AnalyzerMarkers.turnOn(5, holding: false, inUse: changed, before: 2, hidingDecay: false)
    XCTAssertTrue(back.commands.contains("calc 2 maxd"), "Trace 2 back in Max Decay")
    XCTAssertFalse(back.commands.contains { $0.contains("calc 3") || $0.hasPrefix("trace 3") })
    // Not held before: nothing put back. Max Hold on Trace 2 that isn't theirs is the person's.
    let twoOn = "1: dBm 10.0 10.0\n2: dBm 10.0 10.0"
    XCTAssertEqual(AnalyzerMarkers.inUse(read("MAXH", "OFF", trace: twoOn), held: nil), [2])
    XCTAssertEqual(
      AnalyzerMarkers.turnOn(3, holding: false, inUse: [2], before: nil, hidingDecay: false).commands,
      AnalyzerMarkers.on(3))
    XCTAssertEqual(AnalyzerMarkers.inUse(["only one reply"], held: nil), [], "not read: taken for free")
  }

  /// A tinySA's smaller screen (320 × 240) has the smaller symbol, without a border.
  func testTinySAMarkerSymbolIsNotTheTrace() throws {
    let black = Snapshot.pixel(r: 0, g: 0, b: 0)
    var clean = Snapshot(width: 320, height: 240, pixels: Array(repeating: black, count: 320 * 240))
    let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for y in stride(from: 0, through: 230, by: 23) {
      for x in stride(from: 25, to: 320, by: 2) { clean.pixels[y * 320 + x] = grey }
    }
    for x in 25..<320 { clean.pixels[200 * 320 + x] = yellow }
    for y in 100...200 { clean.pixels[y * 320 + 160] = yellow }
    let graph = try XCTUnwrap(Graph.find(on: clean))
    XCTAssertEqual([graph.left, graph.top, graph.bottom], [25, 0, 230])
    var screen = clean
    draw(Self.tinySAMarker, at: (160, 100), on: &screen)
    let rows = graph.traceRows(on: screen)
    XCTAssertEqual(rows, graph.traceRows(on: clean))
    XCTAssertEqual(rows[160 - 25], 100)
  }

  /// The waterfall's size changed (the graph's rows elsewhere, the same columns) before the new layout's labels are
  /// read: nothing starts over, and once they're read what's held is at its levels there (1.8.0: every peak went).
  func testAWaterfallSizeChangeKeepsWhatsHeld() throws {
    let small = try Fixture.screen("screen-915.png")
    let big = try Fixture.screen("screen-915-big.png")
    let (graphSmall, graphBig) = (try XCTUnwrap(Graph.find(on: small)), try XCTUnwrap(Graph.find(on: big)))
    XCTAssertEqual([graphSmall.left, graphSmall.right], [graphBig.left, graphBig.right])
    XCTAssertNotEqual(graphSmall.gridRows, graphBig.gridRows)
    let hold = PeakHold(readsLabels: false)
    let t0 = Date(timeIntervalSinceReferenceDate: 50_000)
    hold.add(small, at: t0, labels: GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000))
    let held = try XCTUnwrap(hold.state?.peaks)
    XCTAssertFalse(held.isEmpty)
    hold.add(big, at: t0.addingTimeInterval(1))  // its labels not known yet
    hold.add(
      big, at: t0.addingTimeInterval(2),
      labels: GraphScale(level0: 10, perRow: -10.0 / 18, start: 902_000_000, stop: 928_000_000))
    // What was held is still held, at its level on the new layout's scale (the big picture's own trace differs, so
    // it's the held line that's checked, not its peaks).
    let state = try XCTUnwrap(hold.state)
    let scale = try XCTUnwrap(state.scale)
    for peak in held {
      let row = try XCTUnwrap(state.rows[peak.column - graphBig.left], "column \(peak.column) held")
      XCTAssertGreaterThanOrEqual(scale.level(atRow: Double(row)), (peak.level ?? 0) - 1, "column \(peak.column)")
    }
  }

  /// A span the session set starts the hold over at once, its labels read or not (modes finding M-02: 0–30 MHz's
  /// held line, its labels never read, stayed over 902–928 MHz).
  func testASpanSetStartsOverAtOnce() throws {
    let hold = PeakHold(readsLabels: false)
    var told: [Bool] = []
    hold.onChange = { state, _ in told.append(state == nil) }
    hold.add(try Fixture.screen("screen-915.png"), at: Date(timeIntervalSinceReferenceDate: 1))
    XCTAssertNotNil(hold.state)
    hold.readLabelsSoon()
    XCTAssertNil(hold.state, "started over")
    XCTAssertEqual(told.last, true, "told so")
  }

  /// Another number of sweep points starts the hold over, and at 25 points the frequencies have the points'
  /// resolution, not a column's (modes finding M-14: 1.08 MHz between points, given to the kilohertz).
  func testSweepPointsSetTheResolutionAndStartOver() throws {
    let screen = try Fixture.screen("screen-915.png")
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let hold = PeakHold(readsLabels: false)
    hold.points = 25
    hold.add(screen, at: Date(timeIntervalSinceReferenceDate: 1), labels: scale)
    let resolution = try XCTUnwrap(hold.state?.resolution)
    XCTAssertEqual(resolution, 26_000_000 / 24, accuracy: 1)
    var log = PeakLog()
    log.update(with: hold.state)
    let decimals = log.entries.map { $0.megahertz.contains(".") ? $0.megahertz.split(separator: ".").last?.count ?? 0 : 0 }
    XCTAssertTrue(decimals.allSatisfy { $0 <= 1 }, "\(log.entries.map(\.megahertz))")
    hold.points = 450
    XCTAssertNil(hold.state, "started over")
    hold.add(screen, at: Date(timeIntervalSinceReferenceDate: 2), labels: scale)
    XCTAssertNil(hold.state?.resolution, "a column's, at 450 points")
  }

  /// The levels and the span are read from the screen's own labels.
  func testReadsTheScale() throws {
    let cases: [(String, Double, Double, Int64, Int64)] = [
      ("screen-915.png", 10, -10.0 / 24, 902_000_000, 928_000_000),
      ("screen-915-big.png", 10, -10.0 / 18, 902_000_000, 928_000_000),
      ("screen-433.png", 0, -10.0 / 24, 433_050_000, 434_790_000),
      // Wi-Fi and Bluetooth, a burst at the right edge across the −70 label: read without the minus signs above it.
      ("screen-2400.png", 10, -10.0 / 24, 2_400_000_000, 2_483_500_000),
      // 5 GHz Wi-Fi with the waterfall, +30 dBm, the panel's Gain line: GHz, and the trace across the lower labels.
      ("screen-5150.png", 30, -10.0 / 24, 5_150_000_000, 5_850_000_000),
    ]
    for (name, level0, perRow, start, stop) in cases {
      let screen = try Fixture.screen(name)
      let graph = try XCTUnwrap(Graph.find(on: screen), name)
      let scale = try XCTUnwrap(GraphScale.read(graph, on: screen), "\(name), read as:\n\(readings(graph, on: screen))")
      XCTAssertEqual(scale.level0, level0, accuracy: 0.001, name)
      XCTAssertEqual(scale.perRow, perRow, accuracy: 0.0001, name)
      XCTAssertEqual(scale.start, start, name)
      XCTAssertEqual(scale.stop, stop, name)
      XCTAssertEqual(scale.frequency(column: graph.left, of: graph), start)
      // The firmware spreads the span over the graph's width and a column more: the stop is past the right edge.
      XCTAssertEqual(scale.frequency(column: graph.right, of: graph), stop)
      XCTAssertEqual(
        Double(scale.frequency(column: graph.right - 1, of: graph)),
        Double(stop - (stop - start) / Int64(graph.right - graph.left)), accuracy: 1)
    }
  }

  /// What the labels were read as at each zoom, for a failure's message: the reading differs between macOS versions.
  private func readings(_ graph: Graph, on screen: Snapshot) -> String {
    guard let image = screen.image() else { return "no image" }
    let regions = graph.labelRegions(screen)
    let zooms = [4, 8].map { zoom -> String in
      let levels = LabelReader.lines(in: image, region: regions[0], zoom: zoom)
      let span = LabelReader.lines(in: image, region: regions[1], zoom: zoom).map(\.text).joined(separator: " ")
      let fit = GraphScale.fitLevels(levels, graph: graph).map { "\($0.0) + \($0.1)/row" } ?? "none"
      let parsed = GraphScale.parseSpan(span).map { "\($0.0)–\($0.1)" } ?? "none"
      let division = GraphScale.parseDivision(span).map { "\($0)" } ?? "none"
      return "zoom \(zoom): levels \(levels.map { "\($0.text)@\($0.top)" }) fit \(fit); span \"\(span)\" \(parsed), "
        + "division \(division)"
    }
    return zooms.joined(separator: "\n") + "\ngrid spacing \(graph.verticalSpacing(on: screen).map { "\($0)" } ?? "none")"
  }

  /// What macOS 27 read off a tinySA Ultra+ at 5 GHz, frame after frame, the labels unread for minutes: a unit's
  /// last letter lost or changed, look-alikes for digits, and at one size too few level labels. Both sizes' level
  /// labels are fitted together, and a span read at one size only is checked against the grid.
  func testFiveGHzReadings() throws {
    XCTAssertEqual(
      GraphScale.spanValues("START 5.150000GH2 100.0MH27 STOP 5.850000GH"), [5_150_000_000, 100_000_000, 5_850_000_000])
    XCTAssertEqual(GraphScale.spanValues("START 5.150000GHZ 100.QМHz/ STOP 5.850000GHz")[1], 100_000_000)
    XCTAssertEqual(GraphScale.spanValues("100.0MA2F"), [100_000_000])
    XCTAssertEqual(GraphScale.parseSpan("START O Hz 1QGHz/ STOP 6.000000GHz").map { [$0.0, $0.1] }, [0, 6_000_000_000])
    XCTAssertEqual(GraphScale.spanValues("START 433.050000MHz 200.0kHz/ STOP 434.790000MHz")[1], 200_000)
    for (label, value) in [("-зö", -30.0), ("-Чö", -40), ("-žö", -20), ("2Q", 20), ("-2ö'", -20), ("-1ö", -10)] {
      XCTAssertEqual(GraphScale.levelValue(label), value, label)
    }
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: stride(from: 0, through: 240, by: 24).map { $0 })
    // As one frame read: three labels at 4×, two others at 8×, the span whole at 4× only.
    let levels = [("20", 1), ("10", 23), ("-70", 216), ("-1ö", 70), ("-зö", 117)].map {
      LabelReader.Line(text: $0.0, top: $0.1)
    }
    let span = (start: Int64(5_150_000_000), stop: Int64(5_850_000_000))
    let scale = try XCTUnwrap(
      GraphScale.combined(levels: levels, spans: [span], divisions: [100_000_000], graph: graph, spacing: 64))
    XCTAssertEqual(scale.level0, 20, accuracy: 0.001)
    XCTAssertEqual(scale.start, 5_150_000_000)
    // One size lost the division's point ("10МHz/" for "1.0MHz/" at 868 MHz): the other's fits the grid.
    let narrow = (start: Int64(863_000_000), stop: Int64(870_000_000))
    XCTAssertNotNil(
      GraphScale.combined(
        levels: levels, spans: [narrow, narrow], divisions: [10_000_000, 1_000_000], graph: graph, spacing: 450 / 7))
    // A span read once that the grid doesn't bear out, or with no grid to check it: not read.
    XCTAssertNil(GraphScale.combined(levels: levels, spans: [span], divisions: [100_000_000], graph: graph, spacing: 54))
    XCTAssertNil(GraphScale.combined(levels: levels, spans: [span], divisions: [], graph: graph, spacing: 64))
    // The two sizes' spans disagree ("5.1500006GH2" at one): not read.
    let other = (start: Int64(5_150_000_600), stop: Int64(5_850_000_000))
    XCTAssertNil(
      GraphScale.combined(levels: levels, spans: [span, other], divisions: [100_000_000], graph: graph, spacing: 64))
  }

  /// A misread label is outvoted by the others; too few labels, no scale.
  func testLevelFitOutvotesAMisreading() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: stride(from: 0, through: 240, by: 24).map { $0 })
    let labels = [("10", 0), ("-10", 48), ("-20", 72), ("30", 96), ("-40", 120), ("-50", 144)].map {
      LabelReader.Line(text: $0.0, top: $0.1)
    }
    let fit = try XCTUnwrap(GraphScale.fitLevels(labels, graph: graph))
    XCTAssertEqual(fit.0, 10, accuracy: 0.001)
    XCTAssertEqual(fit.1 * 24, -10, accuracy: 0.001)
    XCTAssertNil(GraphScale.fitLevels(Array(labels.prefix(2)), graph: graph))
  }

  /// A minus sign the reading lost ("30" for "−30", it does now and then) still counts, where the label's negative fits.
  func testLevelFitTakesBackLostMinusSigns() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: stride(from: 0, through: 240, by: 24).map { $0 })
    // As read from the right side of a 2.4 GHz screen: −70 missing, the four above it without their signs.
    let labels = [("10", 0), ("0", 24), ("-10", 48), ("-20", 72), ("30", 96), ("40", 120), ("50", 144), ("60", 168),
      ("-80", 216)].map { LabelReader.Line(text: $0.0, top: $0.1) }
    let fit = try XCTUnwrap(GraphScale.fitLevels(labels, graph: graph))
    XCTAssertEqual(fit.0, 10, accuracy: 0.001)
    XCTAssertEqual(fit.1 * 24, -10, accuracy: 0.001)
  }

  /// A trace across the minus signs has the reading on macOS 15 take them for letters: still minus signs, as a label is
  /// only ever a number. These are its readings of the 2.4 GHz screen, at both zooms.
  func testLevelFitTakesMinusSignsReadAsLetters() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: stride(from: 0, through: 240, by: 24).map { $0 })
    let readings = [
      [(".......", -1), ("10", 2), ("-10", 49), ("H20", 72), ("F30", 95), ("F40", 119), ("H50", 144), (":60", 169),
        ("H80", 216)],
      [("OT", 2), ("...... .", -1), ("F10", 48), ("F20", 70), ("F30", 94), ("P40", 119), ("H50", 144), ("60", 169),
        ("H8O", 216)],
    ]
    for reading in readings {
      let fit = try XCTUnwrap(GraphScale.fitLevels(reading.map { LabelReader.Line(text: $0.0, top: $0.1) }, graph: graph))
      XCTAssertEqual(fit.0, 10, accuracy: 0.001)
      XCTAssertEqual(fit.1 * 24, -10, accuracy: 0.001)
    }
    XCTAssertEqual(GraphScale.levelValue("H8O"), -80)
    XCTAssertEqual(GraphScale.levelValue("+10"), 10)
    XCTAssertNil(GraphScale.levelValue("OT"))
    XCTAssertNil(GraphScale.levelValue("......."))
    XCTAssertNil(GraphScale.levelValue("dBm"))
  }

  /// The reading on macOS 27 turns level labels upside down ("09-" for "−60"), reads a zero as "Ö", and loses minus
  /// signs: these are its readings of the 915 MHz screens and the 433 MHz one, which still give the levels.
  func testLevelFitTakesMacOS27Readings() throws {
    let small = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: Array(stride(from: 0, through: 240, by: 24)))
    let big = Graph(left: 30, right: 480, top: 0, bottom: 180, gridRows: Array(stride(from: 0, through: 180, by: 18)))
    let cases: [(Graph, [(String, Int)], Double, Double)] = [
      // screen-915.png at 8 times: all but the top label upside down, "−30" read as "08-" (a turned 3 is an "8").
      (small, [("09-", 170), ("OS-", 145), ("Oh-", 119), ("08-", 96), ("OI-", 50), ("10", 1)], 10, -10),
      // screen-915.png at 4 times: zeros read as "Ö".
      (small, [("10", 1), ("-10", 49), ("-20", 73), ("-30", 97), ("-5Ö", 144), ("-6Ö", 167)], 10, -10),
      // screen-433.png at 8 times, two labels upside down.
      (small, [("- 10", 25), ("-20", 50), ("-30", 73), ("-4ö", 96), ("OS-", 121), ("09-", 145), ("-70", 170),
        ("-80", 194)], 0, -10),
      // screen-915-big.png at 4 times: three labels, two without their minus.
      (big, [("10", 1), ("10", 37), ("20", 54)], 10, -10),
    ]
    for (graph, reading, level0, perDivision) in cases {
      let labels = reading.map { LabelReader.Line(text: $0.0, top: $0.1) }
      let fit = try XCTUnwrap(GraphScale.fitLevels(labels, graph: graph), "\(reading)")
      XCTAssertEqual(fit.0, level0, accuracy: 0.001, "\(reading)")
      XCTAssertEqual(fit.1 * Double(graph.gridRows[1]), perDivision, accuracy: 0.001, "\(reading)")
    }
    XCTAssertEqual(GraphScale.levelValues("09-"), [-60])
    XCTAssertEqual(GraphScale.levelValues("08-"), [-80, -30])
    XCTAssertEqual(GraphScale.levelValues(".OI-"), [-10])
    XCTAssertEqual(GraphScale.levelValues("30"), [30, -30])
    XCTAssertEqual(GraphScale.levelValues("-5Ö"), [-50])
    XCTAssertNil(GraphScale.upright("-60"))
    XCTAssertNil(GraphScale.upright("10"))
    XCTAssertEqual(GraphScale.upright("0Q-"), [])
    XCTAssertEqual(GraphScale.levelValues("dBm"), [])
    // The spacing of the grid's lines, read with a comma ("2„0MHz/"), or with a "Õ" for a zero.
    XCTAssertEqual(GraphScale.parseDivision("START 902.000000MHz 2„0МНz/ STOP 928.000000MHz"), 2_000_000)
    XCTAssertEqual(GraphScale.parseDivision("START 2.400000GHZ 10.ÕМНz/ STOP 2.483500GHZ"), 10_000_000)
    XCTAssertNil(GraphScale.parseDivision("START 902.000000MHz 0MHz/ STOP 928.000000MHz"))
  }

  func testParsesTheSpan() {
    XCTAssertEqual(GraphScale.parseSpan("START 902.000000MHz 2.0MHz/ SToP 928.000000MHz").map { [$0.0, $0.1] }, [902_000_000, 928_000_000])
    XCTAssertEqual(GraphScale.parseSpan("START 2.400000GHz 10.0MHz/ STOP 2.483500GHz").map { [$0.0, $0.1] }, [2_400_000_000, 2_483_500_000])
    XCTAssertEqual(GraphScale.parseSpan("CENTER 915.000000MHz SPAN 26.000000MHz").map { [$0.0, $0.1] }, [902_000_000, 928_000_000])
    // CENTER and SPAN with their letters misread, as CHANNEL POWER's 0–15 MHz read at one size (1.8.0, E8).
    XCTAssertEqual(GraphScale.parseSpan("CEHTER 7.500000MHz 2.0МНz/ SPAH 15.000000MHz").map { [$0.0, $0.1] }, [0, 15_000_000])
    XCTAssertEqual(GraphScale.parseSpan("$TART 902.000000МHz 2.0MHzr $ToP 928.000000MHz").map { [$0.0, $0.1] }, [902_000_000, 928_000_000])
    XCTAssertNil(GraphScale.parseSpan("START 902-000000MH2 STOP 928.000000MHz"))
    // Words misspelled by recognition (seen on macOS 15): the values' places say which is which.
    for text in [
      "STHRT 902.000000MHz 2.0MHz/ STOP 928.000000MHz", "ISTART 902.000000MHz 2.0MHz1 STOP 928.000000MHz",
      "START 9O2.000000MHz 2.0MHz/ SToP | 928.000000MHz",
    ] {
      XCTAssertEqual(GraphScale.parseSpan(text).map { [$0.0, $0.1] }, [902_000_000, 928_000_000], text)
    }
  }

  /// A frame's change comes with the frame's own time (GIFs go by their frames' times, a feeder's picture dated when
  /// the analyzer drew it), a start over with none.
  func testAFramesChangeComesWithItsTime() throws {
    let hold = PeakHold(readsLabels: false)
    var times: [Date?] = []
    hold.onChange = { _, time in times.append(time) }
    let at = Date(timeIntervalSinceReferenceDate: 5_000)
    hold.add(try Fixture.screen("screen-915.png"), at: at)
    hold.reset()
    XCTAssertEqual(times, [at, nil])
  }

  /// The hold keeps the highest point of each column, finds the peaks, and gives them frequencies and levels once
  /// the labels are read: the same, to the screen's resolution, as the analyzer's own marker on that peak.
  func testHoldsPeaks() throws {
    let hold = PeakHold()
    let read = expectation(description: "labels read")
    hold.onChange = { state, _ in
      if state?.scale != nil { read.fulfill() }
    }
    let screen = try Fixture.screen("screen-915-burst.png")
    hold.add(screen, at: Date())
    wait(for: [read], timeout: labelsRead)
    hold.onChange = nil
    let state = try XCTUnwrap(hold.state)
    let top = try XCTUnwrap(state.peaks.first)
    // The analyzer's marker: 902.231 MHz, −23.2 dBm. A column is 57.9 kHz here, a row 0.42 dB.
    XCTAssertEqual(Double(try XCTUnwrap(top.frequency)), 902_231_000, accuracy: 60_000)
    XCTAssertEqual(try XCTUnwrap(top.level), -23.2, accuracy: 0.5)
    // The noise isn't taken for peaks: everything else on this sweep's trace is within 6 dB of its noise.
    XCTAssertEqual(state.peaks.count, 1)
    // A quieter sweep afterwards (the same screen with the burst gone) doesn't lower what's held.
    var quieter = screen
    for y in 0..<140 {
      for x in 30..<480 where Graph.isTrace(quieter.pixels[y * 480 + x]) {
        quieter.pixels[y * 480 + x] = Snapshot.pixel(r: 0, g: 0, b: 0)
      }
    }
    hold.add(quieter, at: Date())
    XCTAssertEqual(hold.state?.peaks.first?.row, top.row)
    XCTAssertEqual(hold.state?.scale, state.scale)
    hold.reset()
    XCTAssertNil(hold.state)
  }

  /// A trace that is all noise has no peaks.
  func testNoiseHasNoPeaks() throws {
    let hold = PeakHold()
    hold.add(try Fixture.screen("screen-915-big.png"), at: Date())
    XCTAssertEqual(hold.state?.peaks.count, 0)
    XCTAssertEqual(hold.state?.rows.compactMap { $0 }.count, 450)
  }

  /// Peaks: the tops that stand out from the valleys around them, highest first; flat tops once.
  func testFindsPeaks() throws {
    let graph = Graph(left: 30, right: 50, top: 0, bottom: 100, gridRows: [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100])
    var rows: [Int?] = Array(repeating: 80, count: 20)
    rows[3] = 40  // a peak 40 rows up
    rows[10] = 60
    rows[11] = 60  // a flat top, 20 up
    rows[16] = 77  // too small to count
    rows[18] = nil
    let state = PeakHold.State(graph: graph, rows: rows, scale: nil, peaks: [], since: Date(), window: nil)
    let peaks = PeakHold.peaks(in: state, count: 5)
    XCTAssertEqual(peaks.map(\.column), [33, 40])
    XCTAssertEqual(peaks.map(\.row), [40, 60])
  }

  /// Peaks a label would show alike (the same megahertz and decibels) are one: a signal's two tips, or one that went on
  /// for seconds, drifting a column or two. It's labeled once, at the tips' middle, from when it first showed there.
  /// Different levels, or megahertz apart, stay apart; nothing is joined before the labels are read.
  func testASignalsTipsAreOnePeakFromWhenItBegan() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 100, gridRows: [0, 40, 80])
    // 902 to 928 MHz across the 450 columns (923 MHz at columns 384 to 401), 0.25 dB a row: row 28 is −57 dBm.
    let scale = GraphScale(level0: -50, perRow: -0.25, start: 902_000_000, stop: 928_000_000)
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    func state(_ tips: [(column: Int, row: Int, at: TimeInterval)], scale: GraphScale? = scale) -> PeakHold.State {
      var rows: [Int?] = Array(repeating: 80, count: 450)
      var times: [Date?] = Array(repeating: t0, count: 450)
      for column in 384...401 { rows[column - 30] = 70 }  // the burst around the tips, 10 dB below them
      for tip in tips {
        rows[tip.column - 30] = tip.row
        times[tip.column - 30] = t0.addingTimeInterval(tip.at)
      }
      return PeakHold.State(graph: graph, rows: rows, times: times, scale: scale, peaks: [], since: t0, window: nil)
    }
    // Two tips in the same second: one peak, between them.
    let same = PeakHold.peaks(in: state([(388, 28, 5), (396, 28, 5)]), count: 9)
    XCTAssertEqual(same.map(\.column), [392])
    XCTAssertEqual(same.first?.time, t0.addingTimeInterval(5))
    XCTAssertEqual(same.first.flatMap(\.frequency).map { Int((Double($0) / 1e6).rounded()) }, 923)
    // Tips seconds apart (it went on): one, from the first.
    let later = PeakHold.peaks(in: state([(388, 28, 5), (396, 28, 9)]), count: 9)
    XCTAssertEqual(later.map(\.column), [392])
    XCTAssertEqual(later.first?.time, t0.addingTimeInterval(5))
    // One tip, a column beside it reached the same level (to the decibel) first: from then.
    var drifted = state([(396, 28, 9)])
    drifted.rows[397 - 30] = 29
    drifted.times[397 - 30] = t0.addingTimeInterval(2)
    let one = PeakHold.peaks(in: drifted, count: 9)
    XCTAssertEqual(one.map(\.column), [396])
    XCTAssertEqual(one.first?.time, t0.addingTimeInterval(2))
    // Another level, or megahertz apart: two.
    XCTAssertEqual(PeakHold.peaks(in: state([(388, 28, 5), (396, 40, 5)]), count: 9).count, 2)
    XCTAssertEqual(PeakHold.peaks(in: state([(388, 28, 5), (430, 28, 5)]), count: 9).count, 2)
    // Labels not read: as they are.
    XCTAssertEqual(PeakHold.peaks(in: state([(388, 28, 5), (396, 28, 5)], scale: nil), count: 9).count, 2)
  }

  /// The peaks past those labeled, which a label mustn't seem to belong to: none a few columns from a labeled one (the
  /// hold keeps a peak's number while it moves a little).
  func testUnlabelledPeaksAreTheRest() throws {
    let graph = Graph(left: 30, right: 60, top: 0, bottom: 100, gridRows: [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100])
    var rows: [Int?] = Array(repeating: 80, count: 30)
    rows[3] = 40
    rows[12] = 50
    rows[22] = 60
    var state = PeakHold.State(graph: graph, rows: rows, scale: nil, peaks: [], since: Date(), window: nil)
    state.peaks = Array(PeakHold.peaks(in: state, count: 1))
    XCTAssertEqual(PeakHold.unlabelled(in: state).map(\.column), [42, 52])
    state.peaks[0].column = 35  // labeled where it was two columns over
    XCTAssertEqual(PeakHold.unlabelled(in: state).map(\.column), [42, 52])
    state.peaks = []
    XCTAssertEqual(PeakHold.unlabelled(in: state).map(\.column), [33, 42, 52])
  }

  /// A screen like the analyzer's: a dotted grid every 24 rows from x = 30, the noise floor at row 200, and a peak.
  func screen(peakAt column: Int, row: Int) -> Snapshot {
    var screen = Snapshot(width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for y in stride(from: 0, through: 240, by: 24) {
      for x in stride(from: 30, to: 480, by: 2) { screen.pixels[y * 480 + x] = grey }
    }
    for y in stride(from: 0, through: 240, by: 2) { screen.pixels[y * 480 + 30] = grey }
    for x in 30..<480 { screen.pixels[200 * 480 + x] = yellow }
    for y in row...200 { screen.pixels[y * 480 + column] = yellow }
    return screen
  }

  /// A screen like `screen(peakAt:row:)` with several peaks.
  func screen(peaks: [(column: Int, row: Int)]) -> Snapshot {
    var screen = screen(peakAt: peaks[0].column, row: peaks[0].row)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for peak in peaks.dropFirst() {
      for y in peak.row...200 { screen.pixels[y * 480 + peak.column] = yellow }
    }
    return screen
  }

  /// The numbers of the held peaks, by column.
  func numbers(_ hold: PeakHold) -> [Int: Int] {
    Dictionary(uniqueKeysWithValues: (hold.state?.peaks ?? []).map { ($0.column, $0.number) })
  }

  /// Peaks keep their numbers while they're held, as an analyzer's markers stay on their peaks: a higher one coming
  /// doesn't renumber them.
  func testPeaksKeepTheirNumbers() {
    let hold = PeakHold()
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    hold.add(screen(peaks: [(100, 120), (300, 150)]), at: start)
    XCTAssertEqual(numbers(hold), [100: 1, 300: 2])  // highest first, to begin with
    hold.add(screen(peaks: [(100, 120), (300, 150), (200, 60)]), at: start.addingTimeInterval(1))
    XCTAssertEqual(numbers(hold), [100: 1, 300: 2, 200: 3])
    XCTAssertEqual(hold.state?.peaks.first?.column, 200)  // the list itself stays highest first
  }

  /// Held the same from one sweep to the next (nothing new above it), the hold's state keeps the same arrays: a
  /// recording of hours keeps a state for each change, not a copy of its arrays for each sweep.
  func testAStateHeldTheSameSharesItsArrays() {
    let hold = PeakHold(readsLabels: false)
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    var states: [PeakHold.State] = []
    hold.onChange = { state, _ in if let state { states.append(state) } }
    for k in 0..<6 {
      let peaks: [(column: Int, row: Int)] = k == 3 ? [(100, 120), (300, 90)] : [(100, 120), (300, 150)]
      hold.add(screen(peaks: peaks), at: start.addingTimeInterval(Double(k)))
    }
    func buffer(_ state: PeakHold.State) -> UnsafeRawPointer? {
      state.rows.withUnsafeBufferPointer { $0.baseAddress.map { UnsafeRawPointer($0) } }
    }
    XCTAssertEqual(states.count, 6)
    XCTAssertEqual(buffer(states[1]), buffer(states[0]), "nothing new: the same rows")
    XCTAssertEqual(buffer(states[2]), buffer(states[0]))
    XCTAssertNotEqual(buffer(states[3]), buffer(states[2]), "a new high at 300: rows of its own")
    XCTAssertEqual(buffer(states[5]), buffer(states[3]), "then the same again")
    XCTAssertNotEqual(states[5].rows, states[2].rows, "the new high held")
  }

  /// A peak gone frees its number, and a new one takes the lowest free.
  func testANewPeakTakesTheLowestFreeNumber() {
    let hold = PeakHold()
    hold.window = 2
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    hold.add(screen(peaks: [(100, 120), (300, 150)]), at: start)
    XCTAssertEqual(numbers(hold), [100: 1, 300: 2])
    hold.add(screen(peaks: [(300, 150), (400, 100)]), at: start.addingTimeInterval(3))  // 100 MHz's out of the window
    XCTAssertEqual(numbers(hold), [300: 2, 400: 1])
  }

  /// A peak that moves a few columns (2 % of the graph: half a megahertz of 26 MHz) is the same peak; further, another.
  func testAPeakMovedALittleKeepsItsNumber() {
    let hold = PeakHold()
    hold.window = 2
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    hold.add(screen(peaks: [(400, 100), (100, 120), (200, 150)]), at: start)
    XCTAssertEqual(numbers(hold), [400: 1, 100: 2, 200: 3])
    // 100 gone, 200 moved to 205: still 3, though 2 is free.
    hold.add(screen(peaks: [(400, 100), (205, 150)]), at: start.addingTimeInterval(3))
    XCTAssertEqual(numbers(hold), [400: 1, 205: 3])
    // Moved 95 columns: a new peak, with the lowest free number.
    hold.add(screen(peaks: [(400, 100), (300, 150)]), at: start.addingTimeInterval(6))
    XCTAssertEqual(numbers(hold), [400: 1, 300: 2])
  }

  // MARK: Settings changed while peaks are held

  /// A longer Peak hold time keeps everything held, and each level goes that long after it came in: a peak a
  /// minute's hold would have let go stays under five minutes', and goes when those are over.
  func testALongerHoldTimeKeepsWhatsHeld() {
    let hold = PeakHold()
    hold.window = 60
    var states: [PeakHold.State?] = []
    hold.onChange = { state, _ in states.append(state) }
    let start = Date(timeIntervalSinceReferenceDate: 100_000)
    hold.add(screen(peaks: [(100, 120), (300, 150)]), at: start)
    hold.add(screen(peakAt: 300, row: 150), at: start.addingTimeInterval(30))
    XCTAssertEqual(numbers(hold), [100: 1, 300: 2])
    let before = hold.state
    states.removeAll()
    hold.window = 300
    XCTAssertEqual(numbers(hold), [100: 1, 300: 2], "nothing let go, the numbers kept")
    XCTAssertEqual(hold.state?.rows, before?.rows, "the same line")
    XCTAssertEqual(hold.state?.times, before?.times, "each level from when it came in")
    XCTAssertEqual(hold.state?.window, 300)
    XCTAssertFalse(states.contains { $0 == nil }, "never told there's nothing held: the side list keeps its rows")
    XCTAssertEqual(states.count, 1, "told once, with what's held")
    // A minute after it came in, the peak at 100 is still there: under a minute's hold it would be gone.
    hold.add(screen(peakAt: 300, row: 150), at: start.addingTimeInterval(70))
    XCTAssertEqual(numbers(hold), [100: 1, 300: 2])
    // Five minutes after it came in, it goes. The other, seen again since, stays.
    hold.add(screen(peakAt: 300, row: 150), at: start.addingTimeInterval(301))
    XCTAssertEqual(numbers(hold), [300: 2])
    // The same time set again changes nothing and tells nothing.
    states.removeAll()
    hold.window = 300
    XCTAssertEqual(states.count, 0)
  }

  /// A shorter Peak hold time lets go at once of what's already older than it, and of nothing else.
  func testAShorterHoldTimeLetsGoOnlyOfWhatsPastIt() {
    let hold = PeakHold()
    hold.window = 300
    var states: [PeakHold.State?] = []
    hold.onChange = { state, _ in states.append(state) }
    let start = Date(timeIntervalSinceReferenceDate: 100_000)
    hold.add(screen(peaks: [(100, 120), (300, 150)]), at: start)
    hold.add(screen(peakAt: 300, row: 150), at: start.addingTimeInterval(200))
    hold.add(screen(peakAt: 400, row: 140), at: start.addingTimeInterval(250))
    XCTAssertEqual(Set(numbers(hold).keys), [100, 300, 400])
    let kept = numbers(hold)
    states.removeAll()
    hold.window = 60
    // With no new sweep: the peak 250 s old is gone, those seen in the last minute stay with their numbers.
    XCTAssertEqual(numbers(hold), [300: kept[300]!, 400: kept[400]!])
    XCTAssertEqual(hold.state?.rows[100 - 30], 200, "the floor where the old peak was")
    XCTAssertEqual(hold.state?.rows[300 - 30], 150)
    XCTAssertEqual(states.count, 1)
    XCTAssertNotNil(states.first ?? nil)
    // Until cleared, then a time again: what's held stays, and a level goes the time after it came in.
    hold.window = nil
    XCTAssertEqual(Set(numbers(hold).keys), [300, 400])
    hold.window = 120
    XCTAssertEqual(Set(numbers(hold).keys), [300, 400])
    hold.add(screen(peakAt: 400, row: 140), at: start.addingTimeInterval(330))
    XCTAssertEqual(Set(numbers(hold).keys), [400], "the peak last seen 130 s ago is past two minutes")
  }

  /// Held until cleared, then a shorter time: a signal still on the air stays held, with its number and the time it
  /// came in, and only what the latest sweep didn't reach goes. Up to 1.8.0's build 605 every peak went, each came
  /// back on the next sweep as a new peak, and the side list had a second row for each.
  func testUntilClearedThenATimeKeepsWhatsStillOnTheAir() {
    let hold = PeakHold(readsLabels: false)
    hold.window = nil
    var log = PeakLog()
    hold.onChange = { state, _ in _ = log.update(with: state) }
    let start = Date(timeIntervalSinceReferenceDate: 100_000)
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000)
    hold.add(screen(peaks: [(100, 120), (300, 150)]), at: start, labels: scale)
    for k in [20, 40] { hold.add(screen(peakAt: 300, row: 150), at: start.addingTimeInterval(Double(k)), labels: scale) }
    let kept = numbers(hold)
    XCTAssertEqual(Set(kept.keys), [100, 300])
    let came = hold.state?.peaks.first { $0.column == 300 }?.time
    hold.window = 30
    XCTAssertEqual(numbers(hold), [300: kept[300]!], "the one still on the air stays, the one gone 40 s goes")
    XCTAssertEqual(hold.state?.peaks.first { $0.column == 300 }?.time, came, "timed from when it came in")
    hold.add(screen(peakAt: 300, row: 150), at: start.addingTimeInterval(41), labels: scale)
    XCTAssertEqual(numbers(hold), [300: kept[300]!])
    XCTAssertEqual(log.entries.count, 2, "no second row")

    // Its level reached a few seconds before the change, the latest sweep lower: still held at that level.
    let other = PeakHold(readsLabels: false)
    other.window = nil
    other.add(screen(peakAt: 300, row: 120), at: start, labels: scale)
    other.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(38), labels: scale)
    other.add(screen(peakAt: 300, row: 160), at: start.addingTimeInterval(40), labels: scale)
    other.window = 30
    XCTAssertEqual(other.state?.rows[300 - 30], 120, "reached 2 s ago: held at that level")
    XCTAssertEqual(other.state?.peaks.first { $0.column == 300 }?.time, start, "timed from when it first came in")
  }

  /// A long time's coarse buckets to a short time's fine ones and back: each level keeps the time it came in.
  func testTheHoldTimesBucketsKeepEachLevelsTime() {
    let hold = PeakHold()
    hold.window = 24 * 3600
    let start = Date(timeIntervalSinceReferenceDate: 144 * 7000)  // the first second of a day's bucket
    hold.add(screen(peakAt: 100, row: 120), at: start)
    hold.add(screen(peakAt: 300, row: 150), at: start.addingTimeInterval(100))
    XCTAssertEqual(hold.bucketCount, 1, "both in a day's first 144 seconds")
    hold.window = 600
    XCTAssertEqual(hold.bucketCount, 2, "a bucket a second: each level in its own")
    XCTAssertEqual(hold.state?.times[100 - 30], start)
    XCTAssertEqual(hold.state?.times[300 - 30], start.addingTimeInterval(100))
    hold.window = 24 * 3600
    XCTAssertEqual(hold.bucketCount, 1)
    XCTAssertEqual(hold.state?.times[300 - 30], start.addingTimeInterval(100))
    XCTAssertEqual(Set(numbers(hold).keys), [100, 300])
  }

  /// More peaks asked for: those labelled stay, and the next highest are added. Fewer: only those beyond the count
  /// go, the lowest first, the rest with their numbers. At once, with no new sweep.
  func testAnotherNumberOfPeaksKeepsWhatsHeld() {
    let hold = PeakHold()
    hold.peakCount = 2
    var states: [PeakHold.State?] = []
    hold.onChange = { state, _ in states.append(state) }
    let start = Date(timeIntervalSinceReferenceDate: 100_000)
    hold.add(screen(peaks: [(100, 120), (200, 150), (300, 100), (400, 170)]), at: start)
    XCTAssertEqual(numbers(hold), [300: 1, 100: 2], "the two highest")
    let line = hold.state?.rows
    states.removeAll()
    hold.peakCount = 5
    XCTAssertEqual(numbers(hold), [300: 1, 100: 2, 200: 3, 400: 4], "the two kept, the others added")
    XCTAssertEqual(hold.state?.rows, line, "the line untouched")
    XCTAssertEqual(states.count, 1)
    XCTAssertNotNil(states.first ?? nil)
    hold.peakCount = 3
    XCTAssertEqual(numbers(hold), [300: 1, 100: 2, 200: 3], "the lowest goes")
    hold.peakCount = 1
    XCTAssertEqual(numbers(hold), [300: 1])
    hold.peakCount = 5
    XCTAssertEqual(Set(numbers(hold).keys), [100, 200, 300, 400], "back again: nothing was let go of the line")
    XCTAssertEqual(numbers(hold)[300], 1)
    states.removeAll()
    hold.peakCount = 5
    XCTAssertEqual(states.count, 0, "the same count: nothing told")
  }

  /// The side list through such changes: its rows stay, each with the time it had, none added twice.
  func testTheListKeepsItsRowsAsTheSettingsChange() {
    let hold = PeakHold()
    hold.window = 60
    hold.peakCount = 5
    var log = PeakLog()
    hold.onChange = { state, _ in log.update(with: state) }
    let start = Date(timeIntervalSinceReferenceDate: 100_000)
    // The labels as if read, so the list has the peaks' megahertz and decibels.
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    hold.add(screen(peaks: [(100, 120), (300, 150)]), at: start, labels: scale)
    hold.add(screen(peaks: [(100, 120), (300, 150)]), at: start.addingTimeInterval(1), labels: scale)
    let rows = log.entries
    XCTAssertEqual(rows.count, 2)
    hold.window = 300
    hold.peakCount = 3
    hold.window = 3600
    hold.add(screen(peaks: [(100, 120), (300, 150)]), at: start.addingTimeInterval(2), labels: scale)
    XCTAssertEqual(log.entries.map(\.id), rows.map(\.id), "the same rows, none new")
    XCTAssertEqual(log.entries.map(\.time), rows.map(\.time), "their times unchanged")
    XCTAssertTrue(log.entries.allSatisfy(\.held))
    // Fewer peaks: the row beyond the count stays in the list, no longer held.
    hold.peakCount = 1
    XCTAssertEqual(log.entries.map(\.id), rows.map(\.id))
    XCTAssertEqual(log.entries.filter(\.held).count, 1)
  }

  /// A day's hold keeps its rows in few buckets, 144 seconds each, not one a second (86,400 of a graph's rows each).
  func testADaysHoldKeepsFewBuckets() {
    let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
    let hold = PeakHold()
    hold.window = 24 * 3600
    hold.add(screen(peakAt: 100, row: 50), at: start)
    // A sweep every 100 s: 36 in the hour, more than the hour's 25 buckets, so one bucket a sweep would show.
    for step in 1...36 { hold.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(Double(step * 100))) }
    XCTAssertLessThanOrEqual(hold.bucketCount, 3600 / 144 + 2, "an hour of sweeps")
    XCTAssertEqual(hold.state?.peaks.map(\.column), [100, 300], "the first peak held all the hour")
  }

  /// With a window, a level is held only that long; without one, until the hold starts over.
  func testWindowForgets() throws {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let hold = PeakHold()
    hold.window = 2
    hold.add(screen(peakAt: 100, row: 50), at: start)
    hold.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(1))
    XCTAssertEqual(hold.state?.peaks.map(\.column), [100, 300])
    hold.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(2.5))
    XCTAssertEqual(hold.state?.peaks.map(\.column), [300], "the first peak is more than 2 s old")
    let forever = PeakHold()
    forever.add(screen(peakAt: 100, row: 50), at: start)
    forever.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(600))
    XCTAssertEqual(forever.state?.peaks.map(\.column), [100, 300])
    XCTAssertEqual(forever.state?.since, start)
  }

  /// Paused, no new peak is picked up, and that's all: the held line goes on, and a peak held drops off when the
  /// hold's period says, as it would playing. Played again, a signal that came up meanwhile gets its peak, timed from
  /// the sweep that picks it up until its level rises.
  func testPausedNoNewPeakIsPickedUp() throws {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let hold = PeakHold()
    hold.window = 2
    hold.add(screen(peakAt: 100, row: 50), at: start)
    hold.pause(true, at: start.addingTimeInterval(0.5))
    XCTAssertTrue(hold.paused)
    XCTAssertTrue(try XCTUnwrap(hold.state).paused)
    hold.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(1))
    let paused = try XCTUnwrap(hold.state)
    XCTAssertTrue(paused.paused, "a state made while paused says so")
    XCTAssertEqual(paused.peaks.map(\.column), [100], "the one held stays, the new one isn't picked up")
    XCTAssertEqual(paused.peaks.first?.time, start)
    XCTAssertEqual(paused.rows[300 - 30], 120, "the held line goes on")
    for second in 2...5 { hold.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(Double(second))) }
    XCTAssertEqual(hold.state?.peaks.map(\.column), [], "2 s on it drops off, paused or not, and still nothing new")
    XCTAssertEqual(hold.state?.rows[100 - 30], 200, "its level let go")
    hold.pause(false, at: start.addingTimeInterval(5.5))
    XCTAssertFalse(try XCTUnwrap(hold.state).paused)
    hold.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(6))
    XCTAssertEqual(hold.state?.peaks.map(\.column), [300], "picked up by the first sweep after Play")
    XCTAssertEqual(hold.state?.times[300 - 30], start.addingTimeInterval(5), "its level came in during the pause")
    XCTAssertEqual(hold.state?.peaks.first?.time, start.addingTimeInterval(6), "timed from the sweep that picks it up")
    hold.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(6.5))
    XCTAssertEqual(hold.state?.peaks.first?.time, start.addingTimeInterval(6), "and stays so")
    hold.add(screen(peakAt: 300, row: 100), at: start.addingTimeInterval(7))
    XCTAssertEqual(hold.state?.peaks.first?.time, start.addingTimeInterval(7), "a higher level: when that came in")
    // One that comes up after Play is timed as ever.
    hold.add(screen(peaks: [(300, 100), (200, 60)]), at: start.addingTimeInterval(7.5))
    XCTAssertEqual(hold.state?.peaks.first { $0.column == 200 }?.time, start.addingTimeInterval(7.5))
  }

  /// Paused, the peaks held go on as they do playing: a level that rises is the peak's, with its time, and each keeps
  /// its number. A new signal stronger than them takes no one's place, at the peak count or under it, until Play.
  func testPausedThePeaksHeldGoOn() throws {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    for count in [2, 5] {
      let hold = PeakHold()
      hold.peakCount = count
      hold.add(screen(peaks: [(100, 80), (300, 120)]), at: start)
      let numbers = self.numbers(hold)
      XCTAssertEqual(numbers.keys.sorted(), [100, 300])
      hold.pause(true, at: start.addingTimeInterval(1))
      hold.add(screen(peaks: [(100, 60), (300, 120), (200, 40)]), at: start.addingTimeInterval(2))
      let state = try XCTUnwrap(hold.state)
      XCTAssertEqual(state.peaks.map(\.column), [100, 300], "\(count) peaks: the stronger new one isn't picked up")
      XCTAssertEqual(self.numbers(hold), numbers, "\(count) peaks: their numbers kept")
      XCTAssertEqual(state.peaks[0].row, 60, "\(count) peaks: its level follows the signal")
      XCTAssertEqual(state.peaks[0].time, start.addingTimeInterval(2), "\(count) peaks: and its time")
      XCTAssertEqual(state.peaks[1].time, start, "\(count) peaks: the other's as it was")
      hold.add(screen(peaks: [(100, 60), (300, 120), (200, 40)]), at: start.addingTimeInterval(3))
      XCTAssertEqual(hold.state?.peaks.map(\.column), [100, 300], "\(count) peaks: sweep after sweep")
      hold.pause(false, at: start.addingTimeInterval(4))
      hold.add(screen(peaks: [(100, 60), (300, 120), (200, 40)]), at: start.addingTimeInterval(5))
      let played = try XCTUnwrap(hold.state)
      XCTAssertEqual(
        played.peaks.map(\.column), count == 2 ? [200, 100] : [200, 100, 300], "\(count) peaks: picked up after Play")
      XCTAssertEqual(played.peaks[0].time, start.addingTimeInterval(5), "\(count) peaks: timed from when it's picked up")
      XCTAssertEqual(played.peaks[1].time, start.addingTimeInterval(2), "\(count) peaks: the held one's time unchanged")
      XCTAssertEqual(self.numbers(hold)[100], numbers[100], "\(count) peaks: and its number")
    }
  }

  /// Cleared while paused, the hold has no peaks until it's played again. A peak that drops off and comes back during
  /// the pause is a new one, and waits for Play too.
  func testPausedAfterClearPeaksNothingIsPickedUp() throws {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let hold = PeakHold()
    hold.add(screen(peakAt: 100, row: 50), at: start)
    hold.pause(true, at: start.addingTimeInterval(1))
    hold.reset()
    XCTAssertNil(hold.state)
    XCTAssertTrue(hold.paused, "cleared while paused: still paused")
    hold.add(screen(peakAt: 200, row: 60), at: start.addingTimeInterval(2))
    XCTAssertEqual(hold.state?.peaks.count, 0, "no peaks until Play")
    XCTAssertEqual(hold.state?.paused, true)
    hold.pause(false, at: start.addingTimeInterval(3))
    hold.add(screen(peakAt: 200, row: 60), at: start.addingTimeInterval(4))
    XCTAssertEqual(hold.state?.peaks.map(\.column), [200])

    let short = PeakHold()
    short.window = 2
    short.add(screen(peakAt: 100, row: 50), at: start)
    short.pause(true, at: start.addingTimeInterval(0.5))
    for second in 1...4 { short.add(screen(peakAt: 300, row: 120), at: start.addingTimeInterval(Double(second))) }
    XCTAssertEqual(short.state?.peaks.count, 0, "dropped off")
    short.add(screen(peakAt: 100, row: 50), at: start.addingTimeInterval(5))
    XCTAssertEqual(short.state?.peaks.count, 0, "back during the pause: a new peak, not picked up")
    short.pause(false, at: start.addingTimeInterval(5.5))
    short.add(screen(peakAt: 100, row: 50), at: start.addingTimeInterval(6))
    XCTAssertEqual(short.state?.peaks.map(\.column), [100])
  }

  /// After the hold starts over (Clear, a setting changed), the readouts come back at once: the labels read before are
  /// remembered.
  func testReadoutsComeBackAfterStartingOver() throws {
    let hold = PeakHold()
    let read = expectation(description: "labels read")
    hold.onChange = { state, _ in
      if state?.scale != nil { read.fulfill() }
    }
    let screen = try Fixture.screen("screen-915-burst.png")
    hold.add(screen, at: Date())
    wait(for: [read], timeout: labelsRead)
    hold.onChange = nil
    hold.reset()
    hold.add(screen, at: Date())
    XCTAssertNotNil(hold.state?.scale)
    XCTAssertNotNil(hold.state?.peaks.first?.level)
    hold.window = 30
    hold.add(screen, at: Date())
    XCTAssertNotNil(hold.state?.scale)
  }

  /// An answer that can't wait for more frames (`tinysa-screen peaks`, its seconds up) waits for the read under way,
  /// then reads the labels once more from the latest frame when no read has had it: here the first frame's can't be
  /// read (the levels below the top two hidden, as a trace across them may hide them) and the next comes before the
  /// hold would try again, 2 s on, with the same labels' fingerprint. The hold alone would read them from a frame that
  /// never comes once the seconds are up.
  func testTheLabelsAreReadOnceMoreForAnAnswer() throws {
    let screen = try Fixture.screen("screen-915-burst.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    var hidden = screen
    let levels = graph.labelRegions(screen)[0]
    for y in (graph.gridRows[2] - 2)..<levels.maxY {
      for x in levels.minX..<levels.maxX { hidden.pixels[y * screen.width + x] = Snapshot.pixel(r: 0, g: 0, b: 0) }
    }
    XCTAssertEqual(Graph.find(on: hidden), graph)
    XCTAssertEqual(graph.labelPrint(on: hidden), graph.labelPrint(on: screen))
    XCTAssertNil(GraphScale.read(graph, on: hidden))

    let hold = PeakHold()
    let start = Date()
    hold.add(hidden, at: start)
    hold.add(screen, at: start.addingTimeInterval(1))
    let (state, stillReading) = hold.labelsRead(by: Date().addingTimeInterval(labelsRead))
    XCTAssertFalse(stillReading)
    XCTAssertEqual(state?.scale?.start, 902_000_000)
    XCTAssertEqual(state?.scale?.stop, 928_000_000)
    XCTAssertEqual(try XCTUnwrap(state?.peaks.first?.level), -23.2, accuracy: 0.5)
    XCTAssertEqual(hold.state, state)
  }

  /// A read under way is waited for however long it takes, past the deadline too (a busy Mac's first read takes
  /// minutes: up to 1.7 it was given up at the deadline, the peaks without frequencies), unless cancelled: then the
  /// state as it is, and that a read is under way.
  func testAnAnswerWaitsForTheReadUnderWay() throws {
    try onlyOnDemand("peaks")
    let hold = PeakHold()
    hold.add(try Fixture.screen("screen-915.png"), at: Date())
    let early = hold.labelsRead(by: .distantFuture, cancelled: { true })
    XCTAssertNotNil(early.state)
    if early.state?.scale == nil { XCTAssertTrue(early.stillReading) }  // a read takes a moment at least, as a rule
    let late = hold.labelsRead(by: Date())
    XCTAssertFalse(late.stillReading)
    XCTAssertEqual(late.state?.scale?.start, 902_000_000, "read, the deadline past")
    let (state, stillReading) = hold.labelsRead(by: Date().addingTimeInterval(labelsRead))
    XCTAssertFalse(stillReading)
    XCTAssertEqual(state?.scale?.start, 902_000_000)
    // Nothing more to read: at once.
    let again = Date()
    XCTAssertEqual(hold.labelsRead(by: .distantFuture).state, state)
    XCTAssertLessThan(Date().timeIntervalSince(again), 0.1)
    XCTAssertNil(PeakHold().labelsRead(by: .distantFuture).state)
  }

  /// Another span: until its labels are read, only its own sweeps show (nothing of the old span's levels); read, they
  /// stay, and the hold counts from when the span changed.
  func testANewSpansSweepsAreKeptApartUntilItsLabelsAreRead() throws {
    try onlyOnDemand("peaks")
    let band915 = try Fixture.screen("screen-915.png")
    let band2400 = try Fixture.screen("screen-2400.png")
    let graph = try XCTUnwrap(Graph.find(on: band2400))
    XCTAssertEqual(Graph.find(on: band915), graph)  // the same layout: only the labels tell the spans apart
    let own = graph.traceRows(on: band2400)
    let mixed = zip(graph.traceRows(on: band915), own).map { a, b in [a, b].compactMap { $0 }.min() }
    XCTAssertNotEqual(mixed, own)

    let hold = PeakHold()
    var read = expectation(description: "902–928 MHz read")
    read.assertForOverFulfill = false
    hold.onChange = { state, _ in
      if state?.scale?.start == 902_000_000 { read.fulfill() }
    }
    hold.add(band915, at: Date())
    wait(for: [read], timeout: labelsRead)
    read = expectation(description: "2.4 GHz read")
    read.assertForOverFulfill = false
    hold.onChange = { state, _ in
      if state?.scale?.start == 2_400_000_000 { read.fulfill() }
    }
    let changed = Date()
    hold.add(band2400, at: changed)
    XCTAssertEqual(hold.state?.rows, own)
    wait(for: [read], timeout: labelsRead)
    hold.onChange = nil
    XCTAssertEqual(hold.state?.rows, own)
    XCTAssertEqual(hold.state?.since, changed)
  }

  /// Labels covered for a while (a menu opened on the analyzer): meanwhile only what comes shows; once they're back
  /// and the same, what was held before is there again with it.
  func testLabelsCoveredForAWhileKeepTheHold() throws {
    let screen = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    var covered = screen
    let span = graph.labelRegions(screen)[1]
    for y in span.minY..<min(span.maxY, covered.height) {
      for x in span.minX..<min(span.maxX, covered.width) {
        covered.pixels[y * 480 + x] = Snapshot.pixel(r: 200, g: 200, b: 200)
      }
    }
    for y in 0..<graph.bottom {
      for x in 100..<200 where Graph.isTrace(covered.pixels[y * 480 + x]) {
        covered.pixels[y * 480 + x] = Snapshot.pixel(r: 0, g: 0, b: 0)
      }
    }
    XCTAssertNotEqual(graph.labelPrint(on: covered), graph.labelPrint(on: screen))
    let before = graph.traceRows(on: screen)
    let meanwhile = graph.traceRows(on: covered)
    XCTAssertNotEqual(before, meanwhile)

    let hold = PeakHold()
    let read = expectation(description: "labels read")
    read.assertForOverFulfill = false
    hold.onChange = { state, _ in
      if state?.scale != nil { read.fulfill() }
    }
    let started = Date()
    hold.add(screen, at: started)
    wait(for: [read], timeout: labelsRead)
    hold.onChange = nil
    hold.add(covered, at: Date())
    XCTAssertEqual(hold.state?.rows, meanwhile)
    hold.add(screen, at: Date())
    XCTAssertEqual(hold.state?.rows, before)
    XCTAssertEqual(hold.state?.since, started)
    XCTAssertNotNil(hold.state?.scale)
  }

  /// The labels change with no menu over them (zero span, say), then the ones held before come back unread meanwhile
  /// (Reset sets the span back): what came meanwhile was another layout's, so it doesn't join the hold. With a menu
  /// over them it does: the span under the menu is the same.
  func testWhatCameUnderOtherLabelsIsLetGoUnlessAMenuCoveredThem() throws {
    try onlyOnDemand("peaks")
    let screen = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let high = 100  // a level the band never reaches, below the strip the analyzer writes marker readouts in
    func other(menu: Bool) -> Snapshot {
      var other = screen
      let span = graph.labelRegions(screen)[1]
      for y in span.minY..<min(span.maxY, other.height) {
        for x in span.minX..<min(span.maxX, other.width) {
          other.pixels[y * 480 + x] = Snapshot.pixel(r: 200, g: 200, b: 200)
        }
      }
      for x in 100..<200 { other.pixels[high * 480 + x] = Snapshot.pixel(r: 255, g: 255, b: 0) }  // the live trace, high
      if menu {
        for y in 0..<320 {
          for x in 400..<480 {
            other.pixels[y * 480 + x] = (y % 29 > 20 && x % 7 < 3) ? ScreenStateTests.dark : ScreenStateTests.light
          }
        }
      }
      return other
    }
    XCTAssertEqual(ScreenState.of(other(menu: false)), .graph)
    XCTAssertEqual(ScreenState.of(other(menu: true)), .menu)
    for menu in [false, true] {
      let hold = PeakHold()
      let read = expectation(description: "labels read")
      read.assertForOverFulfill = false
      hold.onChange = { state, _ in
        if state?.scale != nil { read.fulfill() }
      }
      hold.add(screen, at: Date())
      wait(for: [read], timeout: labelsRead)
      hold.onChange = nil
      let before = try XCTUnwrap(hold.state?.rows)
      hold.add(other(menu: menu), at: Date())  // the labels change, not read yet
      XCTAssertEqual(hold.state?.rows[150 - graph.left], high, "menu \(menu): what comes meanwhile shows alone")
      hold.add(screen, at: Date())  // and come back
      let after = try XCTUnwrap(hold.state?.rows)
      let column = 150 - graph.left
      XCTAssertNotEqual(before[column], high)
      if menu {
        XCTAssertEqual(after[column], high, "under a menu: the same span, what came meanwhile kept")
      } else {
        XCTAssertEqual(after, before, "no menu: another layout's sweeps, let go")
      }
    }
  }

  /// The labels' fingerprint is theirs alone: the same span with another waterfall and other traces has the same one
  /// (a busy band's waterfall has white dots just above the span's text); another top level changes it, a trace across
  /// a lower level doesn't.
  func testTheLabelsPrintChangesWithTheLabelsOnly() throws {
    let now = try Fixture.screen("screen-2400.png")
    let later = try Fixture.screen("screen-2400-later.png")
    let graph = try XCTUnwrap(Graph.find(on: now))
    XCTAssertNotEqual(now.pixels, later.pixels)
    XCTAssertEqual(graph.labelPrint(on: later), graph.labelPrint(on: now))

    let levels = graph.labelRegions(now)[0]
    var otherTop = now
    otherTop.pixels[4 * 480 + levels.minX + 20] = Snapshot.pixel(r: 197, g: 198, b: 197)
    XCTAssertNotEqual(graph.labelPrint(on: otherTop), graph.labelPrint(on: now))
    var traceAcross = now
    for x in levels.minX..<levels.maxX { traceAcross.pixels[100 * 480 + x] = Snapshot.pixel(r: 65, g: 255, b: 65) }
    XCTAssertEqual(graph.labelPrint(on: traceAcross), graph.labelPrint(on: now))
  }

  /// A peak at the graph's edge counts: nothing on its outer side holds it down.
  func testPeaksAtTheEdges() {
    let left = PeakHold()
    left.add(screen(peakAt: 30, row: 60), at: Date())
    XCTAssertEqual(left.state?.peaks.map(\.column), [30])
    let right = PeakHold()
    right.add(screen(peakAt: 479, row: 60), at: Date())
    XCTAssertEqual(right.state?.peaks.map(\.column), [479])
  }

  /// Pictures too small for a box of readouts, or for the labels, don't trip anything up.
  func testSmallPictures() {
    for (width, height) in [(120, 100), (28, 50), (40, 40)] {
      var picture = Snapshot(width: width, height: height, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: width * height))
      for y in stride(from: 0, to: height, by: 10) {
        for x in stride(from: 0, to: width, by: 2) { picture.pixels[y * width + x] = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83) }
      }
      for y in stride(from: 0, to: height, by: 2) { picture.pixels[y * width + 2] = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83) }
      let hold = PeakHold()
      hold.add(picture, at: Date())
      hold.add(picture, at: Date())
      if let graph = Graph.find(on: picture) {
        _ = graph.labelPrint(on: picture)
        for region in graph.labelRegions(picture) {
          XCTAssertLessThanOrEqual(region.minX, region.maxX)
          XCTAssertLessThanOrEqual(region.minY, region.maxY)
        }
      }
    }
  }

  /// Fine scales (0.1, 0.2, 0.5 dB a division) fit despite the decimals not being exact in binary.
  func testFineScales() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: stride(from: 0, through: 240, by: 24).map { $0 })
    for perDivision in [0.1, 0.2, 0.5] {
      let labels = (0..<6).map { n in
        LabelReader.Line(text: String(format: "%.1f", -20.1 - perDivision * Double(n)), top: 24 * n)
      }
      let fit = try XCTUnwrap(GraphScale.fitLevels(labels, graph: graph), "\(perDivision) dB a division")
      XCTAssertEqual(fit.1 * 24, -perDivision, accuracy: 0.0001)
    }
  }

  func testMisreadSpansAreRefused() {
    XCTAssertNil(GraphScale.parseSpan("START 90200000000000MHz STOP 928.000000MHz"))
  }

  /// The grid's own spacing gives the span, to check the one read: 2 MHz a division is 34.6 pixels on 902–928 MHz,
  /// 200 kHz is 51.7 on 433.05–434.79 MHz.
  func testTheGridChecksTheSpan() throws {
    let wide = try Fixture.screen("screen-915.png")
    let wideGraph = try XCTUnwrap(Graph.find(on: wide))
    XCTAssertEqual(try XCTUnwrap(wideGraph.verticalSpacing(on: wide)), 34.6, accuracy: 0.6)
    let narrow = try Fixture.screen("screen-433.png")
    let narrowGraph = try XCTUnwrap(Graph.find(on: narrow))
    XCTAssertEqual(try XCTUnwrap(narrowGraph.verticalSpacing(on: narrow)), 51.7, accuracy: 0.6)
    XCTAssertEqual(GraphScale.parseDivision("START 902.000000MHz 2.0MHz/ STOP 928.000000MHz"), 2_000_000)
    XCTAssertEqual(GraphScale.parseDivision("START 433.050000MHz 200.0kHz/ STOP 434.790000MHz"), 200_000)
    XCTAssertEqual(GraphScale.parseDivision("START 2.400000GHz 10.0MHz/ STOP 2.483500GHz"), 10_000_000)
    XCTAssertNil(GraphScale.parseDivision("START 902.000000MHz STOP 928.000000MHz"))
    let right = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    XCTAssertTrue(GraphScale.fitsGrid(right, division: 2_000_000, spacing: 34.6, width: 450))
    // A misread digit: 908 for 902.
    let misread = GraphScale(level0: 10, perRow: -10.0 / 24, start: 908_000_000, stop: 928_000_000)
    XCTAssertFalse(GraphScale.fitsGrid(misread, division: 2_000_000, spacing: 34.6, width: 450))
  }

  /// After a span is set the labels are read every sweep until a read succeeds (60 sweeps at most), then again after
  /// 5 s at most, never 30 (labels that showed only their times for minutes at 5 GHz were waiting those out). Zero span's
  /// time axis isn't read at all: its TIME label changes every sweep, and every change was read again.
  func testLabelsAfterASpanSetAndInZeroSpan() throws {
    try onlyOnDemand("peaks")  // a few hundred sweeps of a hold: seconds
    let base = try Fixture.screen("screen-915.png")
    var other = base
    for x in 420..<440 { other.pixels[(base.height - 4) * base.width + x] = 0xFFFF_FFFF }  // the TIME's digits
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    /// Reads made by each sweep, sweeps 0.5 s apart, the labels readable from sweep `readable` on.
    func reads(sweeps: Int, timeAxis: Bool = false, readable: Int = .max) -> [Int] {
      let hold = PeakHold()
      let made = LockedValue(0)
      let sweep = LockedValue(0)
      let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
      hold.readScale = { _, _ in
        made.value += 1
        return sweep.value >= readable ? scale : nil
      }
      hold.readLabelsSoon(timeAxis: timeAxis)
      var by: [Int] = []
      for k in 0..<sweeps {
        sweep.value = k
        hold.add(k % 2 == 0 ? base : other, at: start.addingTimeInterval(Double(k) / 2))
        hold.drainReads()
        by.append(made.value)
      }
      return by
    }
    XCTAssertEqual(reads(sweeps: 40, timeAxis: true).last, 0, "zero span: never read")
    let unreadable = reads(sweeps: 160)
    XCTAssertGreaterThanOrEqual(unreadable[59], 55, "every sweep for 60 sweeps")
    let after = unreadable[159] - unreadable[99]  // 30 s past the 60 sweeps
    XCTAssertGreaterThanOrEqual(after, 6, "then every 5 s at most: \(after) reads in 30 s")
    XCTAssertLessThanOrEqual(after, 30, "not every sweep: \(after)")
    let late = reads(sweeps: 50, readable: 40)
    XCTAssertEqual(late[40] - late[39], 1, "readable at sweep 40: read at once, still every sweep")
    XCTAssertLessThanOrEqual(late[49] - late[40], 1, "and not again once read: the other screen's labels once")
  }
}

/// The analyzer's waterfall, as a picture of its graph tells it.
final class WaterfallTests: XCTestCase {
  func testItsSizeFromTheGraphs() throws {
    XCTAssertEqual(Waterfall.on(try Fixture.screen("screen-915.png")), .small, "24 rows a division")
    XCTAssertEqual(Waterfall.on(try Fixture.screen("screen-2400.png")), .small)
    XCTAssertEqual(Waterfall.on(try Fixture.screen("screen-915-big.png")), .big, "18 rows a division")
    // A tinySA Ultra+ after DISPLAY › WATERFALL pressed over USB (`menu 6 2`): the next sizes.
    XCTAssertEqual(Waterfall.on(try Fixture.screen("screen-915-waterfall-biggest.png")), .biggest, "9 rows a division")
    XCTAssertEqual(Waterfall.on(try Fixture.screen("screen-915-no-waterfall.png")), .off, "31: down to the frequencies")
    XCTAssertNil(Waterfall.on(try Fixture.screen("screen-menu.png")), "a menu over the graph: not told")
    XCTAssertNil(Waterfall.on(try Fixture.screen("screen-keypad.png")), "nor a keypad")
    XCTAssertEqual(Waterfall.press, ["menu 6 2", "menu"], "DISPLAY › WATERFALL, then any menu closed")
  }
}

