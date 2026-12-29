import XCTest

@testable import TinySAKit

/// The window's list of peaks: every peak since the app started, a row each, never taken out.
final class PeakLogTests: XCTestCase {
  let start = Date(timeIntervalSinceReferenceDate: 1000)  // 2001-01-01 00:16:40 UTC
  let graph = Graph(
    left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])

  func state(_ peaks: [PeakHold.Peak], window: TimeInterval? = 60) -> PeakHold.State {
    PeakHold.State(
      graph: graph, rows: Array(repeating: 200, count: 450),
      scale: GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000), peaks: peaks,
      since: start, window: window)
  }

  func peak(
    _ number: Int, at column: Int, _ megahertz: Double, _ level: Double, _ seconds: TimeInterval
  ) -> PeakHold.Peak {
    PeakHold.Peak(
      number: number, column: column, row: 50, frequency: Int64(megahertz * 1e6), level: level,
      time: start.addingTimeInterval(seconds))
  }

  /// A peak held stays one row, its level and time brought up to date; one gone stays, no longer held; a peak coming
  /// again after it went, or elsewhere under a freed number, is a new row; the hold off keeps them all.
  func testTheListKeepsEveryPeak() {
    var log = PeakLog()
    XCTAssertTrue(log.update(with: state([peak(1, at: 100, 905, -40, 0), peak(2, at: 300, 920, -50, 1)])))
    XCTAssertEqual(log.entries.map(\.number), [1, 2])
    XCTAssertEqual(log.title, "Peak hold, last 1:00")

    log.update(with: state([peak(1, at: 101, 905.05, -35, 2), peak(2, at: 200, 912, -45, 3)]))
    XCTAssertEqual(log.entries.count, 3)
    XCTAssertEqual(log.entries[0].level, -35, "peak 1 came in higher: its row")
    XCTAssertEqual(log.entries[0].time, start.addingTimeInterval(2))
    XCTAssertTrue(log.entries[0].held)
    XCTAssertFalse(log.entries[1].held, "the peak at column 300 is gone, its row kept")
    XCTAssertEqual(log.entries[2].column, 200, "number 2 elsewhere: another peak")

    XCTAssertTrue(log.update(with: nil))
    XCTAssertEqual(log.entries.count, 3)
    XCTAssertTrue(log.entries.allSatisfy { !$0.held })
    XCTAssertFalse(log.update(with: nil), "nothing changed")
  }

  /// While the hold reads new labels (other levels, another span), the list waits: its peaks stay held, no row added.
  func testTheListWaitsWhileLabelsAreRead() {
    var log = PeakLog()
    log.update(with: state([peak(1, at: 100, 905, -40, 0)]))
    var reading = state([peak(1, at: 100, 905, -40, 0)])
    reading.scale = nil
    XCTAssertFalse(log.update(with: reading))
    XCTAssertEqual(log.entries.count, 1)
    XCTAssertTrue(log.entries[0].held)
    log.update(with: state([peak(1, at: 100, 905, -40, 0)]))
    XCTAssertEqual(log.entries.count, 1, "the same row, not a new one")
  }

  /// The CSV: a header, then a row a peak, its date and time to the second with AM or PM, its megahertz as the list
  /// shows them, its level with a plain minus.
  func testTheListAsACSVFile() {
    var log = PeakLog()
    log.update(with: state([peak(1, at: 100, 905.2, -45, 0), peak(2, at: 300, 921.75, -52.4, 5)]))
    let lines = log.csv(timeZone: TimeZone(identifier: "UTC")!).split(separator: "\n").map(String.init)
    XCTAssertEqual(
      lines.first, "Peak,Time,Frequency (MHz),Level (dBm),First seen,Last seen,Duration (s),Sweeps,Width (MHz)")
    XCTAssertEqual(lines.count, 3)
    XCTAssertTrue(lines[1].hasPrefix("1,2001-01-01 12:16:40 AM,905.2"), lines[1])
    XCTAssertTrue(lines[1].hasSuffix(",-45,,,,,"), "not measured and narrow: the last five empty: \(lines[1])")
    XCTAssertTrue(lines[2].hasPrefix("2,2001-01-01 12:16:45 AM,921.7"), lines[2])
  }

  /// By time, the rows go by the time each shows, earliest first: a row that joined later but whose signal began
  /// earlier is above (1.8.0: a row timed 11:58:07 sat under one timed 11:58:39).
  func testByTimeTheRowsGoByTheTimeTheyShow() {
    var log = PeakLog()
    // Peak 1's signal began at 10 s, peak 2's at 12 s; peak 2's longest run of sweeps starts first, at 20 s.
    let peaks = [peak(1, at: 100, 905, -60, 10), peak(2, at: 300, 920, -40, 12)]
    log.update(with: state(peaks))
    for (seconds, tops) in [(20.0, [300]), (21, [300]), (30, [100, 300]), (31, [100, 300])] {
      var swept = state(peaks)
      swept.sweep = start.addingTimeInterval(seconds)
      swept.liveTops = tops
      log.update(with: swept)
    }
    let rows = log.entries(in: .time)
    XCTAssertEqual(rows.map(\.number), [1, 2], "by the times shown: \(rows.map(\.shownTime))")
    XCTAssertEqual(rows.map(\.shownTime), rows.map(\.shownTime).sorted())
  }

  /// By time the rows are as they came, the newest last; by level the strongest first, a peak gone included, and of
  /// two the same, the newer row first. A row whose peak came in higher moves up by level and stays put by time.
  func testTheListByTimeOrByLevel() {
    var log = PeakLog()
    log.update(with: state([peak(1, at: 100, 905, -60, 0), peak(2, at: 300, 920, -40, 1)]))
    log.update(with: state([peak(1, at: 100, 905, -60, 0), peak(3, at: 200, 912, -50, 2)]))  // 2 gone
    log.update(
      with: state([peak(1, at: 100, 905, -60, 0), peak(3, at: 200, 912, -50, 2), peak(4, at: 400, 926, -50, 3)]))
    XCTAssertEqual(log.entries(in: .time).map(\.number), [1, 2, 3, 4])
    XCTAssertEqual(log.entries(in: .time), log.entries)
    XCTAssertEqual(log.entries(in: .level).map(\.number), [2, 4, 3, 1], "−40 (gone), −50 newer, −50, −60")
    XCTAssertFalse(log.entries(in: .level)[0].held)

    log.update(
      with: state([peak(1, at: 100, 905, -30, 4), peak(3, at: 200, 912, -50, 2), peak(4, at: 400, 926, -50, 3)]))
    XCTAssertEqual(log.entries(in: .time).map(\.number), [1, 2, 3, 4], "by time, rows stay where they came")
    XCTAssertEqual(log.entries(in: .level).map(\.number), [1, 2, 4, 3], "peak 1 came in at −30: first by level")
    XCTAssertEqual(PeakLog().entries(in: .level), [])
  }

  /// By frequency the lowest first, a peak gone and one labelled by hand among them; of two at the same frequency (a
  /// signal that came again after it went), the older row first. A row whose peak came in higher stays put.
  func testTheListByFrequency() {
    var log = PeakLog()
    log.update(with: state([peak(1, at: 300, 920, -40, 0), peak(2, at: 100, 905, -60, 1)]))
    // Peak 1's signal goes: sweeps without it, more than its gap tolerance; peak 2's goes on.
    for k in 1...8 {
      var swept = state([peak(2, at: 100, 905, -60, 1)])
      swept.sweep = start.addingTimeInterval(Double(k))
      swept.liveTops = [100]
      log.update(with: swept)
    }
    var hand = peak(3, at: 200, 912, -55, 2)
    hand.byHand = true
    log.update(with: state([peak(2, at: 100, 905, -60, 1), hand, peak(4, at: 300, 920, -38, 3)]))  // 920 again
    XCTAssertEqual(log.entries(in: .time).map(\.number), [1, 2, 3, 4])
    XCTAssertEqual(log.entries(in: .frequency).map(\.number), [2, 3, 1, 4], "905, 912 by hand, 920 gone, 920 again")
    XCTAssertEqual(log.entries(in: .frequency).map(\.byHand), [false, true, false, false])
    XCTAssertEqual(log.entries(in: .frequency).map(\.held), [true, true, false, true])

    log.update(with: state([peak(2, at: 100, 905, -20, 4), hand, peak(4, at: 300, 920, -38, 3)]))
    XCTAssertEqual(log.entries(in: .frequency).map(\.number), [2, 3, 1, 4], "peak 2 came in at −20: still first")
    XCTAssertEqual(log.entries(in: .level).first?.number, 2)
    XCTAssertEqual(PeakLog().entries(in: .frequency), [])
  }

  /// Save writes the rows in the order the list shows.
  func testTheCSVFileInTheListsOrder() {
    var log = PeakLog()
    log.update(with: state([peak(1, at: 100, 905, -60, 0), peak(2, at: 300, 920, -40, 1)]))
    func numbers(_ order: PeakLog.Order) -> [String] {
      log.csv(order: order, timeZone: TimeZone(identifier: "UTC")!).split(separator: "\n").dropFirst()
        .map { String($0.prefix { $0 != "," }) }
    }
    XCTAssertEqual(numbers(.time), ["1", "2"])
    XCTAssertEqual(numbers(.level), ["2", "1"])
    XCTAssertEqual(numbers(.frequency), ["1", "2"])
    let utc = TimeZone(identifier: "UTC")!
    XCTAssertEqual(log.csv(timeZone: utc), log.csv(order: .time, timeZone: utc), "by time unless told")
  }

  /// The tinySA's markers build up the list: a row a signal a marker lands on, numbered as the tinySA numbers the
  /// marker on it now, kept greyed once the marker leaves, and taken again when a marker comes back within 3 sweep
  /// points of where it began, whatever its level. Two markers on one signal share its row. What landed and what was
  /// left is told for the sounds. None known keeps every row, none held.
  func testTheMarkersBuildUpTheList() {
    var log = PeakLog()
    let step = 26e6 / 449
    func reading(_ n: Int, _ megahertz: Double, _ level: Double, _ seconds: TimeInterval) -> PeakLog.MarkerReading {
      PeakLog.MarkerReading(
        number: n, frequency: Int64(megahertz * 1e6), level: level, time: start.addingTimeInterval(seconds))
    }
    XCTAssertTrue(log.update(markers: [reading(1, 915.2, -30.25, 0), reading(2, 906.5, -52, 1)], step: step))
    XCTAssertEqual(log.title, "tinySA Markers")
    XCTAssertEqual(log.entries.map(\.number), [1, 2])
    XCTAssertEqual(log.entries.map(\.megahertz), ["915.20", "906.50"])
    XCTAssertEqual(log.entries.map(\.dBm), ["−30.2", "−52.0"])
    // Marker 1 a point up and stronger: its signal still, so its row, at the highest level read there.
    log.update(markers: [reading(1, 915.25, -28, 3), reading(2, 906.5, -53, 1)], step: step)
    XCTAssertEqual(log.entries.count, 2)
    XCTAssertEqual(log.entries[0].level, -28, "marker 1's level came in higher")
    XCTAssertEqual(log.entries[1].level, -52, "the highest marker 2 read there")
    XCTAssertTrue(log.markerChanges.landed.isEmpty && log.markerChanges.left.isEmpty, "no marker moved to another")
    // Marker 2 to another signal: a row of its own, the one it left kept, greyed.
    log.update(markers: [reading(1, 915.25, -28, 3), reading(2, 921, -45, 4)], step: step)
    XCTAssertEqual(log.entries.map(\.megahertz), ["915.25", "906.50", "921.00"])
    XCTAssertEqual(log.entries.map(\.held), [true, false, true])
    XCTAssertEqual(log.markerChanges.landed.map(\.megahertz), ["921.00"])
    XCTAssertEqual(log.markerChanges.left.map(\.megahertz), ["906.50"])
    // And back: the row of that signal again, no new one.
    log.update(markers: [reading(1, 915.25, -28, 3), reading(2, 906.5, -52, 6)], step: step)
    XCTAssertEqual(log.entries.count, 3, "marker 2 back on its signal: its row")
    XCTAssertEqual(log.entries.map(\.held), [true, true, false])
    XCTAssertEqual(log.entries[1].number, 2)
    XCTAssertEqual(log.entries[1].came, start.addingTimeInterval(6), "when a marker came to it again")
    XCTAssertEqual(log.entries[1].shownTime, start.addingTimeInterval(1), "its time when a marker first landed there")
    // Another marker on that signal: the row shows the one on it first, and both ring it.
    log.update(markers: [reading(1, 915.25, -28, 3), reading(2, 906.5, -52, 6), reading(3, 906.55, -52, 7)], step: step)
    XCTAssertEqual(log.entries.count, 3)
    XCTAssertEqual(log.entries[1].sharedBy, [3])
    // A marker off: its row kept, greyed.
    log.update(markers: [reading(1, 915.25, -28, 3)], step: step)
    XCTAssertEqual(log.entries.map(\.held), [true, false, false], "markers 2 and 3 off: their row kept, greyed")
    XCTAssertEqual(log.markerChanges.left.map(\.megahertz), ["906.50"])
    // A marker creeping a point at a time stays on its row only within reach of where the row began.
    for (k, megahertz) in [915.31, 915.37, 915.43].enumerated() {
      log.update(markers: [reading(1, megahertz, -28, 10 + Double(k))], step: step)
    }
    XCTAssertEqual(log.entries.count, 4, "past 3 points from 915.20: another signal")
    XCTAssertEqual(log.entries.last?.megahertz, "915.43")
    XCTAssertEqual(
      log.entries(in: .frequency).map(\.megahertz), ["906.50", "915.25", "915.43", "921.00"], "where its level was read")
    XCTAssertTrue(log.update(markers: nil, step: step))
    XCTAssertEqual(log.entries.count, 4)
    XCTAssertTrue(log.entries.allSatisfy { !$0.held })
  }

  /// A markers' row has its highest level and that level's frequency: a weaker signal within its reach later changes
  /// neither, and a stronger one brings both. Its time, and so its place by time, is when a marker first landed on it.
  func testAMarkersRowHasItsHighestLevelsFrequency() {
    var log = PeakLog()
    let step = 26e6 / 449
    func update(_ readings: (megahertz: Double, level: Double, seconds: TimeInterval)...) {
      log.update(
        markers: readings.enumerated().map { n, at in
          .init(
            number: n + 1, frequency: Int64(at.megahertz * 1e6), level: at.level, time: start.addingTimeInterval(at.seconds))
        }, step: step)
    }
    func rows() -> [String] {
      log.entries(in: .time).map { "\($0.megahertz) \($0.dBm) \(Int($0.shownTime.timeIntervalSince(start)))" }
    }
    update((907.75, -65.3, 0), (921, -45, 30))
    XCTAssertEqual(rows(), ["907.75 −65.3 0", "921.00 −45.0 30"])
    update((907.6, -13.5, 60), (921, -45, 30))
    XCTAssertEqual(rows(), ["907.60 −13.5 0", "921.00 −45.0 30"], "a stronger one: the time and the place stay")
    update()
    update((907.83, -58.3, 120))
    XCTAssertEqual(rows(), ["907.60 −13.5 0", "921.00 −45.0 30"], "a weaker one: the row as it was")
    XCTAssertEqual(log.entries.map(\.held), [true, false], "its marker on it")
  }

  // MARK: Rows from the live sweeps

  /// A sweep at `seconds` with no labels: a floor at row `floor` (with a little noise), and a signal at column 250
  /// standing `rise` rows over it, or none.
  func live(_ seconds: TimeInterval, rise: Int?, floor: Int = 200, at row: Int? = nil) -> PeakHold.State {
    var swept = state([])
    var rows: [Int?] = (0..<450).map { floor + ($0 * 7) % 3 }
    // At `rise` over the floor, or at `row` itself whatever the floor (a carrier as the RBW changes).
    if let rise { for dx in -1...1 { rows[220 + dx] = (row ?? floor - rise) + abs(dx) * 3 } }
    swept.liveRows = rows
    swept.liveFloor = floor + 1
    swept.minimumRows = 14  // 6 dB at 10 dB a division of 24 rows
    swept.liveTops = rise.map { $0 >= 14 ? [250] : [] } ?? []
    swept.sweep = start.addingTimeInterval(seconds)
    return swept
  }

  func rows(_ rises: [Int?], floors: [Int]? = nil, at row: Int? = nil) -> PeakLog {
    var log = PeakLog()
    for (k, rise) in rises.enumerated() {
      log.update(with: live(Double(k), rise: rise, floor: floors?[k] ?? 200, at: row))
    }
    return log
  }

  /// Kept as the window's list keeps it (only when `update` says something changed), a sweep that opens no row still
  /// counts: a signal's first sighting, the sweep count and the sweep's length. Before, that sweep was thrown away, so
  /// a row opened only on two sightings in sweeps that each changed something, timed from the second (1.8.0).
  func testASweepThatOpensNoRowStillCounts() {
    var log = PeakLog()
    for k in 0..<2 {
      var copy = log
      if copy.update(with: live(Double(k), rise: 50)) { log = copy }
    }
    XCTAssertEqual(log.entries.count, 1, "a row on the second sighting")
    XCTAssertEqual(log.entries.first?.began, start, "timed from the first")
    XCTAssertEqual(log.sweeps, 2)
  }

  /// A label whose own signal went quiet takes no open row another label is nearer, so that label makes no second row
  /// on its signal's column: two labels 9 columns apart (an RFID reader's channels on 902–928 MHz), the older one's
  /// signal gone for longer than its row's gap tolerance (1.8.0).
  func testALabelTakesNoRowAnotherLabelIsNearer() {
    var log = PeakLog()
    let labels = [peak(3, at: 230, 913.3, -4, 0), peak(1, at: 239, 913.9, -2, 0.5)]
    for k in 0..<40 {
      var swept = state(labels)
      var rows: [Int?] = (0..<450).map { 200 + ($0 * 7) % 3 }
      let columns = k < 6 ? [230, 239] : [239]  // the older label's signal goes quiet after six sweeps
      for column in columns { for dx in -1...1 { rows[column - 30 + dx] = 150 + abs(dx) * 3 } }
      swept.liveRows = rows
      swept.liveFloor = 201
      swept.minimumRows = 14
      swept.liveTops = columns
      swept.sweep = start.addingTimeInterval(Double(k))
      log.update(with: swept)
      let open = log.entries.filter(\.present)
      XCTAssertEqual(Set(open.map(\.column)).count, open.count, "sweep \(k): two open rows on one column")
    }
    let nearer = log.entries.filter { $0.present && $0.column == 239 }
    XCTAssertEqual(nearer.count, 1)
    XCTAssertEqual(nearer.first?.number, 1, "the row at 239 is label 1's")
  }

  /// The hold with `labels`, after a sweep at `seconds` whose live signals stand at `columns`.
  func swept(_ seconds: TimeInterval, labels: [PeakHold.Peak], columns: [Int]) -> PeakHold.State {
    var swept = state(labels)
    var rows: [Int?] = (0..<450).map { 200 + ($0 * 7) % 3 }
    for column in columns { for dx in -1...1 { rows[column - 30 + dx] = 150 + abs(dx) * 3 } }
    swept.liveRows = rows
    swept.liveFloor = 201
    swept.minimumRows = 14
    swept.liveTops = columns
    swept.sweep = start.addingTimeInterval(seconds)
    return swept
  }

  /// A label takes no open row the sweeps found further off than they follow one: a signal 7 columns from a label
  /// keeps its own row, at its own frequency. A label at 5799 MHz took the rows of a signal 7 columns up, which closed
  /// as the sweeps missed it at the label's column and opened again a second later: a row a second (1.8.0).
  func testALabelTakesNoRowOfASignalFurtherOff() {
    var log = PeakLog()
    let label = [peak(3, at: 230, 913.3, -45, 0)]
    for k in 0..<30 { log.update(with: swept(Double(k) / 2, labels: label, columns: [237])) }
    XCTAssertEqual(log.entries.count, 2, "the label's row and the signal's")
    XCTAssertEqual(log.entries.filter { $0.column == 237 }.count, 1)
    XCTAssertTrue(log.entries.first { $0.column == 237 }?.present ?? false, "the signal's row stays open")
  }

  /// A closed row keeps what it showed when its label's number passes to another signal: label 1 left a row whose
  /// signal went, and came back on another 3 columns off. That row took the other's frequency and stood beside its
  /// own row from the same second (a 5 GHz recording, 1.8.0).
  func testAClosedRowKeepsItsReadingWhenItsLabelMovesOn() {
    var log = PeakLog()
    let first = [peak(1, at: 100, 905, -40, 0)]
    for k in 0..<4 { log.update(with: swept(Double(k) / 2, labels: first, columns: [100])) }
    for k in 4..<20 { log.update(with: swept(Double(k) / 2, labels: first, columns: [])) }
    XCTAssertFalse(log.entries[0].present, "its signal went")
    let other = [peak(1, at: 103, 905.2, -38, 10)]
    log.update(with: swept(10, labels: other, columns: []))
    XCTAssertEqual(log.entries[0].megahertz, "905.00", "the closed row as it was")
    XCTAssertEqual(log.entries[0].column, 100)
    XCTAssertTrue(log.entries.contains { $0.held && $0.column == 103 }, "the other signal's own row")
  }

  /// A label falling back to an older level as the hold lets go marks the row that saw that level come in, not a new
  /// row beside it from the same second (a 5 GHz recording, 1.8.0).
  func testALabelFallingBackTakesTheRowThatSawItsLevel() {
    var log = PeakLog()
    let older = [peak(1, at: 100, 905, -41, 0)]
    let higher = [peak(1, at: 100, 905, -40, 1.5)]
    for k in 0..<4 { log.update(with: swept(Double(k) / 2, labels: k < 3 ? older : higher, columns: [100])) }
    for k in 4..<20 { log.update(with: swept(Double(k) / 2, labels: higher, columns: [])) }
    log.update(with: swept(10, labels: older, columns: []))  // the hold let go of −40: −41 from 0 s shows again
    XCTAssertEqual(log.entries.count, 1, "the row that saw it")
    XCTAssertTrue(log.entries[0].held)
  }

  /// A burst that reads as one long gone, its MHz and dBm the same, is a signal of its own, timed as it came: a 914 MHz
  /// −9 dBm burst at 5:18:52 was labelled 5:07:06 with a hold of a minute, and had no row (1.8.0 to 1.9.0). A label back
  /// for a level still held is the row's that saw it, however long its signal has been gone.
  func testABurstLikeOneLongGoneIsANewRow() {
    var log = PeakLog()
    let first = [peak(1, at: 100, 905, -40, 0)]
    for k in 0..<4 { log.update(with: swept(Double(k) / 2, labels: first, columns: [100])) }
    for k in 4..<100 { log.update(with: swept(Double(k) / 2, labels: first, columns: [])) }
    XCTAssertFalse(log.entries[0].present, "its signal went")
    log.update(with: swept(50, labels: [], columns: []))
    log.update(with: swept(51, labels: first, columns: []))  // away for a stronger peak, say
    XCTAssertEqual(log.entries.count, 1, "the level still held")
    for k in 120..<130 { log.update(with: swept(Double(k) / 2, labels: [], columns: [])) }
    let burst = [peak(1, at: 100, 905, -40, 700)]
    log.update(with: swept(700, labels: burst, columns: [100]))
    XCTAssertEqual(log.entries.count, 2, "the burst's own row")
    XCTAssertEqual(log.timed(state(burst))?.peaks[0].time, start.addingTimeInterval(700), "the label says when it came")
  }

  /// Two labels on tips within one RBW in one sweep are one signal, one row, open or closed: an RFID reader's burst
  /// at RBW 300 kHz had tips 3 columns apart labelled apart, and two rows from one second (1.8.0).
  func testTwoLabelsWithinOneRBWAreOneRow() {
    var log = PeakLog()
    let labels = [peak(1, at: 100, 905.00, -1, 0), peak(2, at: 103, 905.17, -4, 0)]
    for k in 0..<12 {
      var state = swept(Double(k) / 2, labels: labels, columns: k == 0 ? [100, 103] : [])
      state.reach = 6  // RBW 300 kHz at 0.06 MHz a column
      log.update(with: state)
      XCTAssertEqual(log.entries.count, 1, "sweep \(k): one row")
    }
    XCTAssertFalse(log.entries[0].present, "its signal went")
  }

  /// A change of setting splits no row and clears nothing: the RBW from 300 to 30 kHz (the floor 10 dB down, a
  /// carrier where it was, a wideband block down with the floor) and the attenuation from 0 to 10 dB (the floor
  /// 10 dB up, the signals where they were, as the tinySA makes up for it).
  func testAChangeOfSettingSplitsNoRow() {
    let steady = Array(repeating: 40, count: 40) as [Int?]
    let rbw = Array(repeating: 200, count: 20) + Array(repeating: 224, count: 20)  // the floor 10 dB down
    let attenuation = Array(repeating: 200, count: 20) + Array(repeating: 176, count: 20)  // 10 dB up
    XCTAssertEqual(rows(steady, floors: rbw, at: 160).entries.count, 1, "a carrier, the RBW narrowed")
    XCTAssertEqual(rows(steady, floors: rbw).entries.count, 1, "a wideband block, down with the floor")
    XCTAssertEqual(rows(steady, floors: attenuation, at: 160).entries.count, 1, "the attenuation up")
    XCTAssertTrue(rows(steady, floors: rbw, at: 160).entries.allSatisfy(\.present), "nothing closed")
  }

  /// A signal seen in two sweeps opens a row with no label, timed from the first; one sweep's top opens none.
  func testARowOpensAtSecondSightingWithoutALabel() {
    XCTAssertEqual(rows([nil, 30, nil, nil, nil]).entries.count, 0, "one sweep: none")
    let log = rows([nil, 30, 30, 30])
    XCTAssertEqual(log.entries.count, 1)
    XCTAssertEqual(log.entries[0].shownTime, start.addingTimeInterval(1))
    XCTAssertTrue(log.entries[0].present)
    XCTAssertFalse(log.entries[0].held)
    XCTAssertEqual(log.entries[0].occupancy ?? 0, 1, accuracy: 1e-9)
  }

  /// A level that steps Minimum height up and stays is another row, from when it stepped; a wobble under Minimum
  /// height, or a one-sweep spike, isn't; a move the floor makes too (the tinySA's attenuation jumping 7 dB) isn't.
  func testALastingLevelChangeIsANewRow() {
    let steady = Array(repeating: 30, count: 20) as [Int?]
    let stepped = rows(steady + Array(repeating: 54, count: 20))  // 10 dB up, at 20 s
    XCTAssertEqual(stepped.entries.count, 2, "10 dB up and staying: two rows")
    XCTAssertEqual(stepped.entries[1].shownTime, start.addingTimeInterval(20), "from when it stepped")
    XCTAssertFalse(stepped.entries[0].present)
    XCTAssertEqual(rows((0..<40).map { 30 + ($0 % 3) * 3 }).entries.count, 1, "3 dB wobbles: one row")
    var spike = steady + steady
    spike[25] = 54
    XCTAssertEqual(rows(spike).entries.count, 1, "a one-sweep 10 dB spike: one row")
    let floors = Array(repeating: 200, count: 20) + Array(repeating: 183, count: 20)  // all of it 7 dB up
    XCTAssertEqual(rows(steady + steady, floors: floors).entries.count, 1, "the whole trace moved: one row")
    // The RBW halved on a Wi-Fi channel: its level and the floor 3 dB down together.
    let halved = Array(repeating: 200, count: 20) + Array(repeating: 207, count: 20)
    XCTAssertEqual(rows(steady + steady, floors: halved).entries.count, 1, "an RBW halving: one row")
    // 10 dB down and staying, no label: 50 rows over the floor, then 26.
    let fell = rows(Array(repeating: 50, count: 20) + Array(repeating: 26, count: 25))
    XCTAssertEqual(fell.entries.count, 2, "10 dB down and staying: two rows")
    XCTAssertNotEqual(fell.entries.first?.dBm, fell.entries.last?.dBm, "each its own level")
  }

  /// From one decibel unit to another, the rows listed are given in the new one, and the list says it changed.
  func testRowsFollowTheUnit() {
    var log = PeakLog()
    log.update(with: state([peak(1, at: 100, 905, -57, 0)]))
    var micro = state([])
    micro.unit = "dBµV"
    XCTAssertTrue(log.update(with: micro))
    XCTAssertEqual(log.unit, "dBµV")
    XCTAssertEqual(log.entries.first?.dBm, "50", "−57 dBm is 50 dBµV")
  }

  // MARK: Duration

  /// The hold after a sweep at `seconds` whose live tops are `tops`, with peak 1 held at column 100.
  func sweep(_ seconds: TimeInterval, tops: [Int]) -> PeakHold.State {
    var swept = state([peak(1, at: 100, 905, -40, 0)])
    swept.sweep = start.addingTimeInterval(seconds)
    swept.liveTops = tops
    return swept
  }

  /// Sweeps 0.75 s apart, as on a tinySA Ultra+ ZS406 at 902–928 MHz: a peak seen in sweeps 1 to 5 lasts 4 sweep
  /// times (3.0 s); seen in one sweep, 0; a gap of two sweeps without it is bridged, a gap of three ends the run and
  /// the longest run counts. The list's time is when the signal was first seen.
  func testDurationFromTheLiveSweeps() {
    var log = PeakLog()
    for k in 0..<5 { log.update(with: sweep(0.75 * Double(k), tops: [101])) }
    XCTAssertEqual(log.entries[0].duration ?? -1, 3.0, accuracy: 1e-9, "sweeps 1 to 5: 4 sweep times")
    XCTAssertEqual(log.entries[0].sweeps, 5)
    XCTAssertEqual(log.entries[0].shownTime, start)
    XCTAssertEqual(PeakLog.lasted(log.entries[0]), "+ 3 secs")
    XCTAssertEqual(PeakLog.measured(log.entries[0]).duration, "3.0")
    log.update(with: sweep(3.0, tops: [101]))  // the same sweep again (labels read, a hand label): not counted
    XCTAssertEqual(log.entries[0].sweeps, 5)

    var once = PeakLog()
    once.update(with: sweep(0, tops: []))
    once.update(with: sweep(0.75, tops: [100]))
    once.update(with: sweep(1.5, tops: []))
    XCTAssertEqual(once.entries[0].duration, 0)
    XCTAssertEqual(once.entries[0].sweeps, 1)
    XCTAssertEqual(once.entries[0].shownTime, start, "timed from when its level came in, and never moved")
    XCTAssertEqual(once.entries[0].firstSeen, start.addingTimeInterval(0.75), "its run from the first live sweep")
    XCTAssertNil(PeakLog.lasted(once.entries[0]), "under a second: nothing")
    XCTAssertEqual(PeakLog.measured(once.entries[0]).duration, "0.0")
    XCTAssertEqual(PeakLog.measured(once.entries[0]).sweeps, "1")

    var bridged = PeakLog()
    for (k, seen) in [true, true, false, false, true, true].enumerated() {
      bridged.update(with: sweep(0.75 * Double(k), tops: seen ? [100] : [300]))
    }
    XCTAssertEqual(bridged.entries[0].duration ?? -1, 3.75, accuracy: 1e-9, "two sweeps missed: one run")
    XCTAssertEqual(bridged.entries[0].sweeps, 4)

    // Missing from more sweeps than its tolerance: its row closes, and the signal seen again (twice) is a new row,
    // the label on it, timed from its first sighting.
    var broken = PeakLog()
    for (k, seen) in ([true, true, true] + Array(repeating: false, count: 8) + [true, true]).enumerated() {
      broken.update(with: sweep(0.75 * Double(k), tops: seen ? [100] : []))
    }
    XCTAssertEqual(broken.entries.count, 2)
    XCTAssertEqual(broken.entries[0].duration ?? -1, 1.5, accuracy: 1e-9, "its sweeps before it went")
    XCTAssertFalse(broken.entries[0].present)
    XCTAssertFalse(broken.entries[0].held, "the label is on the signal's new row")
    XCTAssertEqual(broken.entries[1].shownTime, start.addingTimeInterval(0.75 * 11))
    XCTAssertTrue(broken.entries[1].present && broken.entries[1].held)

    // Far from the peak's column (past 2 % of the graph's width): not it.
    var far = PeakLog()
    for k in 0..<3 { far.update(with: sweep(0.75 * Double(k), tops: [120])) }
    XCTAssertNil(far.entries[0].duration)
    XCTAssertNil(PeakLog.lasted(far.entries[0]))
    XCTAssertEqual(far.entries[0].shownTime, far.entries[0].time, "not seen: when its level came in")
  }

  /// The list has no pause of its own: sweeps a minute apart are a new run, a row's times are never moved, and Clear
  /// Peaks starts afresh.
  func testTimesAreNeverMoved() {
    var log = PeakLog()
    for k in 0..<3 { log.update(with: sweep(0.75 * Double(k), tops: [100])) }
    let before = log.entries[0]
    XCTAssertEqual(before.firstSeen, start)
    XCTAssertEqual(before.duration ?? -1, 1.5, accuracy: 1e-9)
    log.update(with: sweep(61.5, tops: []))
    XCTAssertEqual(log.entries[0].firstSeen, start, "a sweep without it: its times as they were")
    XCTAssertEqual(log.entries[0].lastSeen, before.lastSeen)
    XCTAssertEqual(log.entries[0].shownTime, start)
    log.clear()
    log.update(with: sweep(100, tops: [100]))
    XCTAssertEqual(log.entries[0].sweeps, 1)
  }

  /// The words after the time: whole seconds from the first sighting to the last, rounded down, never minutes.
  /// 0.71 s across a second's boundary (12:22:22.990 to 12:22:23.700) is nothing.
  func testHowLongItLastedInWords() {
    var entry = PeakLog.Entry(
      id: 0, number: 1, column: 0, time: start, frequency: 1, megahertz: "0", level: 0, dBm: "0", held: true)
    entry.sweeps = 9
    entry.firstSeen = start.addingTimeInterval(0.99)
    entry.lastSeen = start.addingTimeInterval(1.70)
    XCTAssertNil(PeakLog.lasted(entry), "0.71 s, across a second: nothing")
    entry.firstSeen = start
    for (seconds, words) in [
      (0.99, nil), (1.0, "+ 1 sec"), (1.99, "+ 1 sec"), (2.0, "+ 2 secs"), (99.9, "+ 99 secs"), (125.4, "+ 125 secs"),
      (299.9, "+ 299 secs"), (300, "+ 5 mins"), (959, "+ 15 mins"), (3599.9, "+ 59 mins"),
      (3720, "+ 62 mins"),
    ] as [(Double, String?)] {
      entry.lastSeen = start.addingTimeInterval(seconds)
      XCTAssertEqual(PeakLog.lasted(entry), words, "\(seconds) s")
    }
    entry.lastSeen = start.addingTimeInterval(1.99)
    XCTAssertEqual(PeakLog.measured(entry).duration, "2.0", "the data keep the duration to a tenth")
  }

  /// Each frequency in its own unit, as the tinySA writes one: kHz under 1 MHz, MHz under 1 GHz, GHz from there, the
  /// decimals the span resolves, GHz to 3 at most. A narrow 2.4 GHz span resolving 5 decimals of a megahertz shows 3
  /// of a gigahertz, while the copies keep the 5 in megahertz.
  func testFrequenciesInTheirOwnUnits() {
    XCTAssertTrue(PeakLog.natural(999_999, megahertz: "0.999999") == ("999.999", "kHz"))
    XCTAssertTrue(PeakLog.natural(1_000_000, megahertz: "1.00") == ("1.00", "MHz"))
    XCTAssertTrue(PeakLog.natural(915_200_000, megahertz: "915.20") == ("915.20", "MHz"))
    XCTAssertTrue(PeakLog.natural(999_990_000, megahertz: "999.99") == ("999.99", "MHz"))
    XCTAssertTrue(PeakLog.natural(1_000_000_000, megahertz: "1000.00") == ("1.000", "GHz"))
    XCTAssertTrue(PeakLog.natural(5_800_125_000, megahertz: "5800.125") == ("5.800", "GHz"))
    XCTAssertTrue(PeakLog.natural(5_800_000_000, megahertz: "5800") == ("5.800", "GHz"))
    XCTAssertTrue(PeakLog.natural(5_850_000_000, megahertz: "5850") == ("5.850", "GHz"))
    var log = PeakLog()
    var narrow = PeakHold.State(
      graph: graph, rows: Array(repeating: 200, count: 450),
      scale: GraphScale(level0: 10, perRow: -10.0 / 24, start: 2_400_000_000, stop: 2_400_030_000),
      peaks: [
        PeakHold.Peak(number: 1, column: 100, row: 50, frequency: 2_400_012_345, level: -40, time: start)
      ], since: start, window: 60)
    narrow.sweep = start
    log.update(with: narrow)
    XCTAssertEqual(log.entries[0].megahertz, "2400.01235", "copies: 5 decimals of a megahertz")
    XCTAssertTrue(log.entries[0].natural == ("2.400", "GHz"), "shown: 3 of a gigahertz")
    XCTAssertTrue(log.csv().contains(",2400.01235,"))
  }

  /// A sweep's live tops: the tops standing the Minimum height, however small beside the strong ones. A state that
  /// changed only by its sweep is the same hold (GIFs keep a state a change, not a sweep).
  func testLiveTopsAndTheSameHold() {
    var rows: [Int?] = Array(repeating: 200, count: 450)
    rows[100] = 60  // strong
    rows[300] = 180  // 20 rows (about 8 dB) over the floor: small, but a top
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000)
    let tops = PeakHold.liveTops(rows, graph: graph, scale: scale, rule: .standard)
    XCTAssertEqual(Set(tops), [130, 330])
    let a = sweep(0, tops: [100])
    let b = sweep(0.4, tops: [])
    XCTAssertEqual(a, b)
  }

  /// `peaks` over the screen carries each peak's times seen, Duration and sweeps as separate values, as the side list
  /// measures them; a peak not seen live has none of them.
  func testPeaksRepliesCarryTheTimesSeen() throws {
    let seen = SeenPeaks()
    for k in 0..<5 { seen.update(sweep(0.75 * Double(k), tops: [100])) }
    let peak = sweep(0, tops: []).peaks[0]
    var reading = PeakReading(frequency: 905_000_000, level: -40)
    seen.fill(&reading, for: peak, in: graph)
    XCTAssertEqual(reading.durationSeconds, 3.0)
    XCTAssertEqual(reading.sweeps, 5)
    XCTAssertEqual(reading.firstSeen, "2001-01-01T00:16:40.000Z")
    XCTAssertEqual(reading.lastSeen, "2001-01-01T00:16:43.000Z")
    let json = String(decoding: try JSONEncoder().encode(reading), as: UTF8.self)
    XCTAssertTrue(json.contains("\"durationSeconds\":3"), json)
    let none = SeenPeaks()
    none.update(sweep(0, tops: []))
    var unseen = PeakReading(frequency: 905_000_000, level: -40)
    none.fill(&unseen, for: peak, in: graph)
    XCTAssertNil(unseen.firstSeen)
    XCTAssertNil(unseen.durationSeconds)
  }
}
