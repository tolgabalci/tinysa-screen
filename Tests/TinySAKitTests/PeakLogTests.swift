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
    XCTAssertEqual(lines.first, "Peak,Time,Frequency (MHz),Level (dBm)")
    XCTAssertEqual(lines.count, 3)
    XCTAssertTrue(lines[1].hasPrefix("1,2001-01-01 12:16:40 AM,905.2"), lines[1])
    XCTAssertTrue(lines[1].hasSuffix(",-45"), lines[1])
    XCTAssertTrue(lines[2].hasPrefix("2,2001-01-01 12:16:45 AM,921.7"), lines[2])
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
  /// peak that came again after it went), the older row first. A row whose peak came in higher stays put.
  func testTheListByFrequency() {
    var log = PeakLog()
    log.update(with: state([peak(1, at: 300, 920, -40, 0), peak(2, at: 100, 905, -60, 1)]))
    log.update(with: state([peak(2, at: 100, 905, -60, 1)]))  // 1 gone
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

  /// The tinySA's markers feed the list: a row a marker on a signal, numbered as the tinySA numbers them, its level and
  /// time brought up to date while it stays there; one moved to another signal starts a new row, the old one kept and
  /// no longer held; none placed keeps every row, none held.
  func testTheMarkersFeedTheList() {
    var log = PeakLog()
    let step = 26e6 / 449
    func reading(_ n: Int, _ megahertz: Double, _ level: Double, _ seconds: TimeInterval) -> PeakLog.MarkerReading {
      PeakLog.MarkerReading(
        number: n, frequency: Int64(megahertz * 1e6), level: level, time: start.addingTimeInterval(seconds))
    }
    XCTAssertTrue(
      log.update(markers: [reading(1, 915.2, -30.25, 0), reading(2, 906.5, -52, 1)], step: step, near: 200_000))
    XCTAssertEqual(log.title, "tinySA Markers")
    XCTAssertEqual(log.entries.map(\.number), [1, 2])
    XCTAssertEqual(log.entries.map(\.megahertz), ["915.20", "906.50"])
    XCTAssertEqual(log.entries.map(\.dBm), ["−30.2", "−52.0"])
    log.update(markers: [reading(1, 915.25, -28, 3), reading(2, 921, -45, 4)], step: step, near: 200_000)
    XCTAssertEqual(log.entries.map(\.number), [1, 2, 2], "marker 2 on another signal: a new row")
    XCTAssertEqual(log.entries[0].level, -28, "marker 1's level came in higher")
    XCTAssertEqual(log.entries.map(\.held), [true, false, true])
    XCTAssertEqual(log.entries(in: .frequency).map(\.megahertz), ["906.50", "915.25", "921.00"])
    XCTAssertTrue(log.update(markers: nil, step: step, near: 200_000))
    XCTAssertEqual(log.entries.count, 3)
    XCTAssertTrue(log.entries.allSatisfy { !$0.held })
  }
}
