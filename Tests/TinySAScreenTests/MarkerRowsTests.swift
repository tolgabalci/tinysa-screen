import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// tinySA Markers in the side list and the peak sounds: the rows build up a signal each as the markers land on them,
/// the marker on a row now numbering it and ringing its peak, Save and Copy as CSV writing them, and an enter sound as
/// a marker lands on a row, one leave sound for the rows left together. No window, no sound played.
@MainActor
final class MarkerRowsTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 1000)
  private let step = 26e6 / 449

  private func reading(_ n: Int, _ megahertz: Double, _ level: Double, _ seconds: TimeInterval) -> PeakLog.MarkerReading {
    PeakLog.MarkerReading(number: n, frequency: Int64(megahertz * 1e6), level: level, time: start.addingTimeInterval(seconds))
  }

  /// The markers moving from signal to signal build up the list's rows, the ones a marker is on now held and numbered
  /// by it; a highlighted row rings its marker only while a marker is on it; Save's and Copy's CSV has every row.
  func testTheRowsBuildUpAndRingTheirMarkers() {
    let list = PeakList()
    list.source = .markers
    var changes = list.updateMarkers([reading(1, 915.2, -30, 0), reading(2, 906.5, -52, 1)], step: step)
    XCTAssertEqual(changes.landed.count, 2, "both markers landed")
    changes = list.updateMarkers([reading(1, 921.0, -41, 2), reading(2, 906.5, -52, 1)], step: step)
    XCTAssertEqual(changes.landed.map(\.megahertz), ["921.00"])
    XCTAssertEqual(changes.left.map(\.megahertz), ["915.20"])
    changes = list.updateMarkers([reading(1, 915.2, -31, 3), reading(2, 902.4, -60, 4)], step: step)
    XCTAssertEqual(list.rows.map(\.megahertz), ["915.20", "906.50", "921.00", "902.40"], "by time, a signal each")
    XCTAssertEqual(list.rows.map(\.held), [true, false, false, true])
    XCTAssertEqual(list.rows.filter(\.held).map(\.number), [1, 2], "numbered by the marker on each now")
    XCTAssertEqual(Set(changes.left.map(\.megahertz)), ["906.50", "921.00"])
    XCTAssertEqual(Set(changes.landed.map(\.megahertz)), ["915.20", "902.40"])
    // Nothing moved: nothing landed or left, the list not drawn again.
    changes = list.updateMarkers([reading(1, 915.2, -31, 3), reading(2, 902.4, -60, 4)], step: step)
    XCTAssertTrue(changes.landed.isEmpty && changes.left.isEmpty)
    // A highlighted row rings its marker while one is on it; a greyed row, none.
    let ids = list.rows.map(\.id)
    let span = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    let rung = AppDelegate.markerPoints(
      highlighted: ids, hovered: nil, entries: list.shown.entries, placed: nil, span: span)
    XCTAssertEqual(rung.map(\.number), [1, 2], "the held rows' markers alone")
    // Save and Copy as CSV: every row, as the list orders them.
    let csv = list.csv(list.rows).split(separator: "\n")
    XCTAssertEqual(csv.count, 5, "a header and four rows")
    XCTAssertTrue(csv[1].contains("915.20") && csv[4].contains("902.40"))
    XCTAssertTrue(list.csvFile(list.rows).contains("915.20"))
  }

  /// An enter sound for each row a marker lands on, one at a time; one leave sound for the rows left together; and a
  /// sound whose reason has gone by its turn (the marker off the row again, or back on it) left out.
  func testMarkersSoundAsLabelsDo() {
    let sounds = PeakSounds()
    var played: [String] = []
    sounds.play = { played.append(($0.event.enter ? "+" : "-") + "\($0.event.label)") }
    sounds.washes = { _, _ in }
    sounds.fades = { _, _ in }
    var held: Set<Int> = [10, 11]
    sounds.markerHolds = { row, enter in held.contains(row) == enter }
    Preferences.peakSounds = true
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)  // the sonar's ping
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)  // and its return
    defer { sounds.stopWatching() }
    sounds.markers(landed: [10, 11], left: [])
    XCTAssertEqual(played, ["+\(PeakSounds.markerKey(10))"], "the first marker's ping")
    XCTAssertEqual(sounds.waiting, 1, "the second waits its turn")
    // Rows left together: one return for them all.
    held = []
    sounds.markers(landed: [], left: [20, 21, 22])
    sounds.leaveSoundPlays()
    XCTAssertEqual(played.filter { $0.hasPrefix("-") }.count, 1, "one leave sound for the three")
    XCTAssertEqual(played.last, "-\(PeakSounds.markerKey(20))")
    // Row 11's ping, its turn come with no marker on it any more: left out.
    sounds.leaveFinishes()
    let limit = Date().addingTimeInterval(10)
    while sounds.waiting > 0, Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    XCTAssertFalse(played.contains("+\(PeakSounds.markerKey(11))"), "its marker gone before its turn")
    XCTAssertEqual(sounds.waiting, 0)
    // Peak sounds off: nothing.
    Preferences.peakSounds = false
    let before = played
    sounds.markers(landed: [30], left: [31])
    XCTAssertEqual(played, before)
    Preferences.peakSounds = true
  }

  /// The markers' rows' sound numbers are apart from the labels': a label's sound and a marker row's never mix up.
  func testAMarkersRowSoundsApartFromTheLabels() {
    XCTAssertEqual(PeakSounds.markerKey(0), -1)
    XCTAssertEqual(PeakSounds.markerKey(41), -42)
    XCTAssertTrue((0..<100).allSatisfy { PeakSounds.markerKey($0) < 0 })
  }
}
