#if DEBUG
  import AppKit
  import SwiftUI
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// The side list through a session's sequence, in both looks, fed by a hold as the window's is, in a window that's
  /// never shown: settings changed while peaks are held, the tinySA's menu open, tinySA Markers and back, Pause and
  /// Play, Clear. After each step the list shows a held row for every peak held, keeps every row it had (Clear aside),
  /// never moves a row's time, and its view is as tall as its rows.
  extension SideListTests {
    /// A screen with the analyzer's grid, its floor at row 200, a peak up to `row` at each `column`, and the tinySA's
    /// menu's buttons over its last 80 columns when `menu`.
    private func session(_ peaks: [Int: Int], menu: Bool = false) -> Snapshot {
      var screen = Snapshot(
        width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
      let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
      let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
      for y in stride(from: 0, through: 240, by: 24) {
        for x in stride(from: 30, to: 480, by: 2) { screen.pixels[y * 480 + x] = grey }
      }
      for y in stride(from: 0, through: 240, by: 2) { screen.pixels[y * 480 + 30] = grey }
      for x in 30..<480 { screen.pixels[200 * 480 + x] = yellow }
      for (column, row) in peaks { for y in row...200 { screen.pixels[y * 480 + column] = yellow } }
      if menu {
        let face = Snapshot.pixel(r: 0x40, g: 0x60, b: 0xA0)
        for y in 0..<320 { for x in 400..<480 { screen.pixels[y * 480 + x] = face } }
      }
      return screen
    }

    func testTheSideListThroughASession() throws {
      // On demand only (`scripts/scenarios.sh`): not part of `swift test`'s ordinary run.
      try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh runs this")
      let look = ToolbarLook.glass
      defer { ToolbarLook.glass = look }
      for glass in [false, true] {
        ToolbarLook.glass = glass
        let name = glass ? "glass" : "own"
        Preferences.peakListOrder = .time
        Preferences.peakListReversed = false
        let hold = PeakHold(readsLabels: false)
        hold.window = 60
        hold.peakCount = 3
        let list = PeakList()
        hold.onChange = { state, _ in MainActor.assumeIsolated { list.update(state) } }
        let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000)
        let window = window(list, height: 500)
        var t = 0.0
        var times: [Int: Date] = [:]
        var ids: Set<Int> = []
        func check(_ step: String, cleared: Bool = false) {
          window.contentView?.layoutSubtreeIfNeeded()
          RunLoop.current.run(until: Date().addingTimeInterval(0.02))
          window.contentView?.layoutSubtreeIfNeeded()
          let what = "\(name), \(step)"
          if list.source == .peaks, let state = hold.state, state.scale != nil {
            for peak in state.peaks where peak.frequency != nil {
              XCTAssertTrue(
                list.rows.contains { $0.held && abs($0.column - peak.column) <= 3 },
                "\(what): no held row for the peak at \(peak.column)")
            }
          }
          let now = Set(list.log.entries.map(\.id))
          if !cleared { XCTAssertTrue(ids.isSubset(of: now), "\(what): rows lost \(ids.subtracting(now).sorted())") }
          ids = now
          for entry in list.log.entries {
            if let known = times[entry.id] { XCTAssertEqual(entry.shownTime, known, "\(what): row \(entry.id)'s time moved") }
            times[entry.id] = entry.shownTime
          }
          guard !list.rows.isEmpty else { return }
          let tall = scrollView(in: window.contentView)?.documentView?.frame.height ?? 0
          XCTAssertEqual(
            tall, PeakListView.rowsHeight(count: list.rows.count, size: list.textSize), accuracy: 1,
            "\(what): the view as tall as its \(list.rows.count) rows")
        }
        func sweep(_ peaks: [Int: Int], menu: Bool = false, _ step: String) {
          t += 1
          hold.add(session(peaks, menu: menu), at: start.addingTimeInterval(t), labels: menu ? nil : scale)
          check(step)
        }
        let three = [100: 60, 220: 90, 340: 120]
        for _ in 0..<3 { sweep(three, "three peaks") }
        hold.peakCount = 5
        check("Number of peaks raised")
        sweep(three.merging([160: 100]) { a, _ in a }, menu: true, "a fourth under the tinySA's menu")
        sweep(three.merging([160: 100]) { a, _ in a }, "the menu closed")
        hold.window = 300
        check("Peak hold time longer")
        list.numbered = true
        check("Box")
        list.source = .markers
        check("tinySA Markers")
        list.source = .peaks
        list.numbered = false
        check("Labels again")
        hold.pause(true, at: start.addingTimeInterval(t))
        sweep([100: 60, 220: 90, 400: 70], "paused, a new signal")
        hold.pause(false, at: start.addingTimeInterval(t))
        sweep([100: 60, 220: 90, 400: 70], "played")
        hold.peakCount = 2
        check("Number of peaks lowered")
        list.clear()
        hold.reset()
        check("Clear Peaks", cleared: true)
        XCTAssertTrue(list.rows.isEmpty, name)
        sweep(three, "after Clear")
        XCTAssertEqual(list.rows.count, 2, "\(name): the two the count allows")
      }
    }
  }
#endif
