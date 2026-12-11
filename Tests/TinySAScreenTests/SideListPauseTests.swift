#if DEBUG
  import AppKit
  import SwiftUI
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// Pause in the side list, in both looks, the list fed by a hold as the window's is, in a window that's never shown.
  /// Paused, no new peak gets a row, a peak that drops off still drops off (its row stays, no longer held), and no
  /// row's time changes, through the pause or after Play. Played again, a signal that came up meanwhile gets its row,
  /// timed from the sweep that picks it up.
  extension SideListTests {
    /// A screen with the analyzer's grid, its floor at row 200 and a peak up to `row` at each `column`.
    private func picture(_ peaks: [(column: Int, row: Int)]) -> Snapshot {
      var screen = Snapshot(
        width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
      let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
      let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
      for y in stride(from: 0, through: 240, by: 24) {
        for x in stride(from: 30, to: 480, by: 2) { screen.pixels[y * 480 + x] = grey }
      }
      for y in stride(from: 0, through: 240, by: 2) { screen.pixels[y * 480 + 30] = grey }
      for x in 30..<480 { screen.pixels[200 * 480 + x] = yellow }
      for peak in peaks { for y in peak.row...200 { screen.pixels[y * 480 + peak.column] = yellow } }
      return screen
    }

    func testPausedTheListKeepsItsRowsAndTheirTimes() throws {
      let look = ToolbarLook.glass
      defer { ToolbarLook.glass = look }
      for glass in [false, true] {
        ToolbarLook.glass = glass
        let name = glass ? "glass" : "own"
        Preferences.peakListOrder = .time
        Preferences.peakListReversed = false
        let hold = PeakHold(readsLabels: false)
        hold.window = 4
        let list = PeakList()
        hold.onChange = { state, _ in MainActor.assumeIsolated { list.update(state) } }
        let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000)
        let start = self.start
        func sweep(_ peaks: [(column: Int, row: Int)], _ seconds: TimeInterval) {
          hold.add(picture(peaks), at: start.addingTimeInterval(seconds), labels: scale)
        }
        /// Each row as the list shows and copies it: its time's words, whether it's held.
        func shown() -> [String] {
          list.rows.map { row in
            let cells = list.text([row], header: false).split(separator: "\t", omittingEmptySubsequences: false)
            return "\(row.column) \(cells[1]) \(row.shownTime.timeIntervalSince(start))"
          }
        }
        for k in 0..<3 { sweep([(100, 60), (300, 120)], 0.75 * Double(k)) }
        let window = window(list, height: 500)
        let scroll = try XCTUnwrap(scrollView(in: window.contentView))
        func rowsTall() -> CGFloat { scroll.documentView?.frame.height ?? 0 }
        XCTAssertEqual(list.rows.map(\.column), [100, 300], name)
        XCTAssertEqual(list.rows.map(\.shownTime), [start, start], "\(name): first seen in the first sweep")
        let before = shown()
        XCTAssertEqual(rowsTall(), PeakListView.rowsHeight(count: 2, size: list.textSize), accuracy: 1, name)

        // Paused: the signal at 300 ends, one comes up at 200, the one at 100 rises.
        hold.pause(true, at: start.addingTimeInterval(2))
        list.paused = true
        XCTAssertEqual(PeakListView.headerParts(paused: list.paused, canPause: list.canPause), [.title, .pause, .paused, .save])
        XCTAssertEqual(shown(), before, "\(name): pausing changes no row")
        for k in 3..<9 {
          sweep([(100, 50), (200, 40)], 0.75 * Double(k))
          settle(window)
          XCTAssertEqual(list.rows.map(\.column), [100, 300], "\(name): no row for the new peak, sweep \(k)")
          XCTAssertEqual(list.rows.map(\.shownTime), [start, start], "\(name): the rows' times, sweep \(k)")
        }
        XCTAssertEqual(list.rows.map(\.held), [true, false], "\(name): the peak at 300 dropped off, 4 s after its level")
        XCTAssertEqual(hold.state?.peaks.map(\.column), [100], "\(name): on the screen too")
        XCTAssertEqual(list.rows[0].dBm, PeakHold.levelNumber(scale.level(atRow: 50), resolution: abs(scale.perRow)), "\(name): the held peak's level follows")
        XCTAssertEqual(shown()[1], before[1], "\(name): the row of the peak that went, as it was")
        XCTAssertEqual(rowsTall(), PeakListView.rowsHeight(count: 2, size: list.textSize), accuracy: 1, "\(name): two rows shown")

        // Played again: the first sweep picks the new one up, timed from it. The other rows' times as they were.
        hold.pause(false, at: start.addingTimeInterval(6.5))
        list.paused = false
        XCTAssertEqual(list.rows.map(\.shownTime), [start, start], "\(name): Play moves no row's time")
        XCTAssertEqual(shown()[1], before[1], name)
        sweep([(100, 50), (200, 40)], 6.75)
        settle(window)
        XCTAssertEqual(list.rows.map(\.column), [100, 300, 200], "\(name): a row for the signal that came up meanwhile")
        XCTAssertEqual(
          list.rows.map { $0.shownTime.timeIntervalSince(start) }, [0, 0, 6.75], "\(name): timed from when it's picked up")
        XCTAssertEqual(list.rows[2].time, start.addingTimeInterval(6.75), "\(name): its label's time too")
        XCTAssertEqual(shown()[1], before[1], "\(name): after Play, the old row as it was")
        XCTAssertEqual(rowsTall(), PeakListView.rowsHeight(count: 3, size: list.textSize), accuracy: 1, "\(name): three rows shown")
        sweep([(100, 50), (200, 40)], 7.5)
        XCTAssertEqual(list.rows.map { $0.shownTime.timeIntervalSince(start) }, [0, 0, 6.75], "\(name): a sweep later")
        hold.onChange = nil
      }
    }
  }
#endif
