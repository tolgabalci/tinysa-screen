import XCTest

@testable import TinySAKit

/// The side list's glue (`SideListSignals`): a hold's state in, the plateaus and what belongs to them out.
final class SideListSignalsTests: XCTestCase {
  func testABlockInAStateIsAPlateauThatTakesItsDetections() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let held = PlateausTests.line(PlateausTests.block(175, 226, 30), PlateausTests.carrier(300, 40))
    var state = PeakHold.State(
      graph: graph, rows: held, scale: GraphScale(level0: 10, perRow: -0.4, start: 5_150_000_000, stop: 5_850_000_000),
      peaks: [], since: .distantPast, window: 60)
    state.liveRows = held
    state.liveFloor = PlateausTests.floor
    state.minimumRows = 15
    var signals = SideListSignals()
    // Judged once it has been lit in enough of its first sweeps (`SideListSignals.judged`).
    var sweep = SideListSignals.Sweep()
    for n in 0..<SideListSignals.judged {
      sweep = signals.take(state, at: Date(timeIntervalSinceReferenceDate: Double(n)), rbw: 850_000)
    }
    XCTAssertEqual(sweep.plateaus.count, 1)
    XCTAssertNotNil(sweep.plateau(at: 30 + 200), "a detection inside the block is the block's")
    XCTAssertNil(sweep.plateau(at: 30 + 300), "the carrier beside it isn't")
    XCTAssertNil(sweep.plateau(at: 30 + 100))
    XCTAssertTrue(sweep.groups.isEmpty)
  }

  /// Blocks come from the latest sweeps' own rows, never the held line: a held line showing nothing (or, held for a
  /// day, everything) doesn't decide what's a block.
  func testABlockComesFromTheSweepsNotTheHeldLine() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let flat = PlateausTests.line()
    let live = PlateausTests.line(PlateausTests.block(175, 226, 30), PlateausTests.carrier(300, 40))
    var state = PeakHold.State(
      graph: graph, rows: flat, scale: GraphScale(level0: 10, perRow: -0.4, start: 5_150_000_000, stop: 5_850_000_000),
      peaks: [], since: .distantPast, window: 60)
    state.liveRows = live
    state.liveFloor = PlateausTests.floor
    state.minimumRows = 15
    var signals = SideListSignals()
    var sweep = SideListSignals.Sweep()
    for n in 0..<SideListSignals.judged {
      sweep = signals.take(state, at: Date(timeIntervalSinceReferenceDate: Double(n)), rbw: 850_000)
    }
    XCTAssertEqual(sweep.plateaus.count, 1, "the block the sweeps show, the held line flat")
    XCTAssertEqual(SideListSignals.line([[5, nil, 9], [7, 3, nil]]), [5, 3, 9], "the most of each column")
  }

  /// A strong hop's shape, lit in two sweeps and left on the latest sweeps' line, is no block; a carrier five RBWs wide or
  /// more, lit every sweep, is one as soon as it's settled.
  func testAHopsShapeIsNoBlockAndAWideCarrierIsOne() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -0.4, start: 902_000_000, stop: 928_000_000)
    var signals = SideListSignals()
    var found: [[Int]] = []
    for n in 0..<14 {
      // A hop 950 kHz wide (16 columns, 3 RBWs at 300 kHz) in sweeps 0 and 1, and a carrier 2.3 MHz wide all along.
      let live = n < 2
        ? PlateausTests.line(PlateausTests.block(100, 116, 30), PlateausTests.block(300, 340, 40))
        : PlateausTests.line(PlateausTests.block(300, 340, 40))
      var state = PeakHold.State(graph: graph, rows: live, scale: scale, peaks: [], since: .distantPast, window: 60)
      (state.liveRows, state.liveFloor, state.minimumRows) = (live, PlateausTests.floor, 15)
      let sweep = signals.take(state, at: Date(timeIntervalSinceReferenceDate: Double(n)), rbw: 300_000)
      found.append(sweep.plateaus.map { Int($0.centre) })
    }
    XCTAssertTrue(found.allSatisfy { !$0.contains { $0 < 200 } }, "the hop's shape never: \(found)")
    XCTAssertTrue(found[2...].allSatisfy { $0.contains { $0 > 200 } }, "the carrier from its settling: \(found)")
  }

  /// A block's row stays open while its sweeps light anything in its span, though its block isn't found, and a block
  /// found again soon over the same span, under another number, takes it back with its first start.
  func testABlocksRowLastsThroughItsGapsAndComesBack() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -0.4, start: 2_400_000_000, stop: 2_500_000_000)
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    var log = PeakLog()
    func sweep(_ n: Int, block number: Int?, lit: Bool) {
      var rows = [Int?](repeating: 200, count: 450)
      if lit { for c in 60...62 { rows[c] = 150 } }  // a burst inside the block
      var state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: start, window: 60)
      (state.liveRows, state.liveFloor, state.minimumRows) = (rows, 200, 15)
      var found = SideListSignals.Sweep()
      found.left = graph.left
      if let number {
        var block = Plateaus.Plateau(number: number, left: 40, right: 130, top: 150, highest: 150)
        block.age = 5
        found.plateaus = [block]
      }
      log.takeSignals(found, state: state, at: start.addingTimeInterval(Double(n)))
    }
    sweep(0, block: 1, lit: true)
    guard let row = log.entries.first(where: { $0.width != nil }) else { return XCTFail("no block row") }
    for n in 1...20 { sweep(n, block: nil, lit: n % 3 == 0) }
    XCTAssertTrue(log.entries.first { $0.id == row.id }?.present == true, "open across its bursts' gaps")
    for n in 21...40 { sweep(n, block: nil, lit: false) }
    XCTAssertFalse(log.entries.first { $0.id == row.id }?.present == true, "closed once nothing lit it")
    sweep(41, block: 7, lit: true)
    let rows = log.entries.filter { $0.width != nil }
    XCTAssertEqual(rows.map(\.id), [row.id], "the same row back")
    XCTAssertEqual(rows.first?.shownTime, start, "from its first start")
    XCTAssertTrue(rows.first?.present == true)
  }

  /// Every sweep reaches the trackers as the side list keeps its log, only when an update says it changed: with no
  /// row changing, a sweep still changes the log.
  func testASweepWithNoRowChangedStillCounts() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    var log = PeakLog()
    for n in 0..<5 {
      let rows = PlateausTests.line()
      var state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: .distantPast, window: 60)
      (state.liveRows, state.liveFloor, state.minimumRows) = (rows, PlateausTests.floor, 15)
      state.sweep = Date(timeIntervalSinceReferenceDate: Double(n))
      var copy = log
      if copy.update(with: state) { log = copy }
    }
    XCTAssertTrue(log.entries.isEmpty)
    XCTAssertEqual(log.signals.sweeps, 5, "every sweep kept")
  }

  /// One Wi-Fi channel's wide pieces are one row; channels 1 and 6, 45 MHz together, stay two.
  func testOneChannelsWidePiecesAreOneRow() {
    for (lit, rowsExpected) in [(0.5, 2), (1.0, 3)] { piecesOfOneChannel(lit: lit, rows: rowsExpected) }
  }

  /// Channel 1 in two pieces and channel 6 whole, each lit in `lit` of its sweeps: bursty pieces join, a carrier's on
  /// all the time (LTE side by side) don't.
  func piecesOfOneChannel(lit: Double, rows expected: Int) {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -0.4, start: 2_400_000_000, stop: 2_500_000_000)
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    var log = PeakLog()
    log.rbw = 600_000
    for n in 0..<4 {
      var rows = [Int?](repeating: 200, count: 450)
      for c in [50, 80, 200] { rows[c...(c + 2)] = [150, 150, 150] }
      var state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: start, window: 60)
      (state.liveRows, state.liveFloor, state.minimumRows) = (rows, 200, 15)
      var found = SideListSignals.Sweep()
      found.left = graph.left
      // Channel 1 in two pieces, 2.409-2.416 and 2.416-2.420 GHz, and channel 6 whole.
      found.plateaus = [(1, 40.0, 70.0), (2, 72.0, 92.0), (3, 180.0, 270.0)].map { number, left, right in
        var block = Plateaus.Plateau(number: number, left: left, right: right, top: 150, highest: 150)
        block.age = 5
        block.litShare = lit
        return block
      }
      log.takeSignals(found, state: state, at: start.addingTimeInterval(Double(n)))
    }
    let rows = log.entries.filter { $0.width != nil && $0.present }
    XCTAssertEqual(rows.count, expected, rows.map { "\($0.megahertz) \($0.width ?? 0)" }.joined(separator: ", "))
    guard expected == 2 else { return }
    let first = rows.min { $0.frequency < $1.frequency }
    XCTAssertEqual(Double(first?.width ?? 0), 52 * 100e6 / 450, accuracy: 1, "the two pieces' span")
  }

  /// A piece's row that closed as its block formed joins the block's row, its start kept; an older row there doesn't.
  func testAPiecesRowThatClosedAsItsBlockFormedJoinsIt() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -0.4, start: 2_400_000_000, stop: 2_500_000_000)
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    func narrow(_ id: Int, at column: Int, lastSeen: Date) -> PeakLog.Entry {
      var row = PeakLog.Entry(
        id: id, number: 0, column: 30 + column, time: lastSeen, frequency: 0, megahertz: "", level: -60, dBm: "-60",
        held: false)
      (row.came, row.began, row.firstSeen, row.lastSeen) = (lastSeen, lastSeen, lastSeen, lastSeen)
      return row
    }
    var log = PeakLog()
    log.entries = [narrow(3, at: 60, lastSeen: start), narrow(1, at: 62, lastSeen: start.addingTimeInterval(-300))]
    var rows = [Int?](repeating: 200, count: 450)
    for c in 55...65 { rows[c] = 150 }
    var state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: start, window: 60)
    (state.liveRows, state.liveFloor, state.minimumRows) = (rows, 200, 15)
    var found = SideListSignals.Sweep()
    found.left = graph.left
    var block = Plateaus.Plateau(number: 4, left: 40, right: 80, top: 150, highest: 150)
    block.age = 3
    block.litShare = 1
    found.plateaus = [block]
    found.born = [4: start]
    log.takeSignals(found, state: state, at: start.addingTimeInterval(2))
    XCTAssertEqual(log.entries.map(\.id).sorted(), [1, 3], "the older row kept, the piece's the block's")
    let blockRow = log.entries.first { $0.id == 3 }
    XCTAssertNotNil(blockRow?.width)
    XCTAssertEqual(blockRow?.shownTime, start)
  }

  /// Two bursty signals 2.2 MHz wide, 13 MHz apart with only noise between (two Zigbee networks, say): two rows, not
  /// one 18 MHz row. A channel's pieces join only across a dip a few RBWs wide.
  func testTwoBurstySignalsApartAreTwoRows() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -0.4, start: 2_400_000_000, stop: 2_500_000_000)
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    var log = PeakLog()
    log.rbw = 600_000
    for n in 0..<4 {
      var rows = [Int?](repeating: 200, count: 450)
      for c in [44, 114] { rows[c...(c + 2)] = [150, 150, 150] }
      var state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: start, window: 60)
      (state.liveRows, state.liveFloor, state.minimumRows) = (rows, 200, 15)
      var found = SideListSignals.Sweep()
      found.left = graph.left
      found.plateaus = [(1, 40.0, 50.0), (2, 110.0, 120.0)].map { number, left, right in
        var block = Plateaus.Plateau(number: number, left: left, right: right, top: 150, highest: 150)
        block.age = 5
        block.litShare = 0.4
        return block
      }
      log.takeSignals(found, state: state, at: start.addingTimeInterval(Double(n)))
    }
    let rows = log.entries.filter { $0.width != nil && $0.present }
    XCTAssertEqual(rows.count, 2, rows.map { "\($0.megahertz) \($0.width ?? 0)" }.joined(separator: ", "))
  }

  /// A hopping system's row: its own, its channels' rows under it (shown only when expanded), all of them in the CSV
  /// with the Group column naming it.
  func testAHoppingSystemsRowAndItsChannels() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    func peak(_ number: Int, _ column: Int, _ level: Double) -> PeakHold.Peak {
      PeakHold.Peak(
        number: number, column: column, row: 50, frequency: scale.frequency(column: column, of: graph), level: level,
        time: start)
    }
    let state = PeakHold.State(
      graph: graph, rows: Array(repeating: 200, count: 450), scale: scale,
      peaks: [peak(1, 43, -30), peak(2, 52, -31), peak(3, 300, -60)], since: start, window: 60)
    var log = PeakLog()
    log.update(with: state)
    XCTAssertEqual(log.entries.count, 3)
    var sweep = SideListSignals.Sweep()
    sweep.left = graph.left
    let group = Hoppers.Group(
      id: 1, members: [1, 2], low: 902_750_000, high: 927_250_000, spacing: 500_000, channels: 47, level: -30.5,
      seenShare: 0.92, channelShare: 0.02, together: 1.1, columnHertz: 26e6 / 450, began: start.addingTimeInterval(60),
      runFirst: start, runLast: start.addingTimeInterval(3480))
    sweep.groups = [group]
    sweep.channelColumns = [1: [43, 52]]
    log.takeSignals(sweep, state: state, at: start)
    XCTAssertEqual(log.entries.count, 4)
    guard let system = log.entries.first(where: { $0.system != nil }) else { return XCTFail("no system row") }
    XCTAssertEqual(system.system?.range, "902.75–927.25 MHz")
    XCTAssertTrue(system.present, "open while the reader hops")
    XCTAssertEqual(system.shownTime, start, "from its channels' rows, the earliest")
    XCTAssertEqual(PeakLog.afterFrequency(system), "47 ch, 0.5 MHz")
    XCTAssertEqual(PeakLog.lasted(system), "+ 58 mins")
    XCTAssertEqual(log.entries.filter { $0.group == 1 }.count, 3, "the system's row and its two channels")
    let rows = log.entries(in: .time)
    XCTAssertEqual(PeakLog.shown(rows, expanded: []).count, 2, "the system and the carrier at column 300")
    XCTAssertEqual(PeakLog.shown(rows, expanded: [1]).map(\.column).suffix(3), [PeakLog.offGraph, 43, 52])
    let csv = log.csv(timeZone: TimeZone(identifier: "UTC")!).split(separator: "\n").map(String.init)
    XCTAssertEqual(csv.count, 5)
    XCTAssertEqual(csv.filter { $0.hasSuffix(",Hop 1") }.count, 3, csv.joined(separator: "\n"))
    XCTAssertTrue(csv.contains { $0.hasPrefix(",") && $0.contains(",902.750-927.250,") }, csv.joined(separator: "\n"))
    var ended = SideListSignals.Sweep()
    ended.left = graph.left
    log.takeSignals(ended, state: state, at: start.addingTimeInterval(60))
    XCTAssertEqual(log.entries.first(where: { $0.system != nil })?.present, false, "closed once it ends")
  }

  /// A Wi-Fi channel held, its live tops anywhere in its block from sweep to sweep: one row, at its centre with its
  /// width, once it has settled, the rows its pieces opened closed, and a carrier beside it a row of its own.
  func testAWidebandSignalIsOneRow() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -0.4, start: 5_150_000_000, stop: 5_850_000_000)
    let held = PlateausTests.line(PlateausTests.block(175, 226, 30, ripple: 2), PlateausTests.carrier(300, 40))
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    var log = PeakLog()
    for n in 0..<16 {
      var state = PeakHold.State(graph: graph, rows: held, scale: scale, peaks: [], since: start, window: 60)
      state.liveRows = held
      state.liveFloor = PlateausTests.floor
      state.minimumRows = 15
      state.sweep = start.addingTimeInterval(Double(n))
      state.liveTops = [graph.left + [180, 205, 220, 190][n % 4], graph.left + 300]
      log.update(with: state)
    }
    let wide = log.entries.filter { $0.width != nil }
    XCTAssertEqual(wide.count, 1, "\(log.entries.map { ($0.column, $0.width, $0.present) })")
    guard let row = wide.first else { return }
    XCTAssertTrue(row.present)
    XCTAssertEqual(Double(row.frequency) / 1e6, 5150 + 200.5 * 700 / 450, accuracy: 2)
    XCTAssertEqual(Double(row.width ?? 0) / 1e6, 51 * 700 / 450, accuracy: 3)
    XCTAssertEqual(PeakLog.afterFrequency(row), "78 MHz", "an 80 MHz channel at its 6 dB edges")
    XCTAssertEqual(PeakLog.signalTip(row), "Width 78 MHz, 6 dB under its top.")
    let open = log.entries.filter { $0.present && $0.width == nil }
    XCTAssertEqual(open.map(\.column), [graph.left + 300], "the carrier's row, and no piece of the block's")
  }

  /// A reader hopping past an hour: its row closes at 60 minutes and a new one continues it at once, the same system,
  /// updated from then on; nothing forms again.
  func testASystemsRowGoesOnInANewRowAfterAnHour() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let state = PeakHold.State(
      graph: graph, rows: Array(repeating: 200, count: 450), scale: scale, peaks: [], since: start, window: 60)
    var log = PeakLog()
    func sweep(_ seconds: TimeInterval) {
      var group = Hoppers.Group(
        id: 1, members: [1, 2], low: 902_750_000, high: 927_250_000, spacing: 500_000, channels: 50, level: -30,
        seenShare: 0.9, channelShare: 0.02, together: 1.1, columnHertz: 26e6 / 450, began: start, runFirst: start,
        runLast: start.addingTimeInterval(seconds))
      group.active = true
      var found = SideListSignals.Sweep()
      found.left = graph.left
      found.groups = [group]
      log.takeSignals(found, state: state, at: start.addingTimeInterval(seconds))
      log.continueLongRows(at: start.addingTimeInterval(seconds))
    }
    sweep(0)
    sweep(1800)
    sweep(3601)
    sweep(3700)
    sweep(4000)
    let rows = log.entries.filter { $0.system != nil }
    XCTAssertEqual(rows.count, 2, "\(rows.map { ($0.id, $0.present, $0.continues) })")
    guard rows.count == 2 else { return }
    XCTAssertFalse(rows[0].present)
    XCTAssertEqual(rows[0].lastSeen, start.addingTimeInterval(3600), "closed at 60 minutes")
    XCTAssertTrue(rows[1].present)
    XCTAssertEqual(rows[1].continues, rows[0].id)
    XCTAssertEqual(rows[1].shownTime, start.addingTimeInterval(3600), "from where the first ended: no gap")
    XCTAssertEqual(rows[1].lastSeen, start.addingTimeInterval(4000), "the one the system updates")
    XCTAssertEqual(rows[1].group, 1)
  }

  /// Bursts of a Wi-Fi channel caught before its block fills in open rows on the usual evidence; when the block is
  /// found, they're one row, the block's, timed from the first sighting and never later.
  func testABlocksEarlierRowsJoinIt() {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -0.4, start: 5_150_000_000, stop: 5_850_000_000)
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let bursts = PlateausTests.line(PlateausTests.carrier(190, 30), PlateausTests.carrier(215, 30))
    let block = PlateausTests.line(PlateausTests.block(175, 226, 30, ripple: 2))
    var log = PeakLog()
    for n in 0..<(4 + SideListSignals.judged + 2) {
      let held = n < 4 ? bursts : block
      var state = PeakHold.State(graph: graph, rows: held, scale: scale, peaks: [], since: start, window: 60)
      state.liveRows = held
      state.liveFloor = PlateausTests.floor
      state.minimumRows = 15
      state.sweep = start.addingTimeInterval(Double(n))
      state.liveTops = n < 4 ? [graph.left + 190, graph.left + 215] : [graph.left + [180, 205, 220][n % 3]]
      log.update(with: state)
      if n == 3 { XCTAssertEqual(log.entries.filter(\.present).count, 2, "the bursts' rows, on two sightings") }
    }
    XCTAssertEqual(log.entries.count, 1, "\(log.entries.map { ($0.column, $0.width, $0.present) })")
    guard let row = log.entries.first else { return }
    XCTAssertNotNil(row.width)
    XCTAssertEqual(row.firstSeen, start, "the first sighting's time")
    XCTAssertEqual(row.joined.count, 1)
    XCTAssertTrue(row.present)
  }
}
