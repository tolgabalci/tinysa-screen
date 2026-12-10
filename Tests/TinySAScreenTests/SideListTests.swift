#if DEBUG
  import AppKit
  import SwiftUI
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// The side list in a window that's never shown: a list at its bottom stays there as the window or its text changes
  /// size, one in the middle keeps its top row, and its text sizes, header and all, pictured light and dark (with
  /// TINYSA_SCREEN_TEST_PICTURES set, into that folder).
  @MainActor
  final class SideListTests: XCTestCase {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    private var kept: [String: Any?] = [:]

    override func setUp() {
      super.setUp()
      _ = NSApplication.shared
      for key in [Preferences.Key.peakListOrder, Preferences.Key.sideListTextSize] {
        kept[key] = Preferences.defaults.object(forKey: key)
      }
    }

    override func tearDown() {
      for (key, value) in kept {
        if let value { Preferences.defaults.set(value, forKey: key) } else { Preferences.defaults.removeObject(forKey: key) }
      }
      super.tearDown()
    }

    /// The hold with one peak at `column`, `seconds` from `start`.
    func state(_ column: Int, _ seconds: TimeInterval, level: Double = -40, number: Int = 1) -> PeakHold.State {
      var rows: [Int?] = Array(repeating: 200, count: graph.right - graph.left)
      rows[column - graph.left] = 100
      return PeakHold.State(
        graph: graph, rows: rows,
        scale: GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000),
        peaks: [
          PeakHold.Peak(
            number: number, column: column, row: 100,
            frequency: 900_000_000 + Int64(column - graph.left) * 30_000_000 / 449, level: level,
            time: start.addingTimeInterval(seconds))
        ], since: start, window: 60)
    }

    /// A list of `count` rows, each a peak that came and went.
    func list(_ count: Int, order: PeakLog.Order) -> PeakList {
      Preferences.peakListOrder = order
      let list = PeakList()
      for i in 0..<count { list.update(state(40 + (i * 10) % 430, Double(i), level: -30 - Double(i % 7), number: i % 5 + 1)) }
      return list
    }

    func window(_ list: PeakList, height: CGFloat) -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: PeakListView.width(list.textSize), height: height),
        styleMask: [.titled], backing: .buffered, defer: false)
      window.contentView = NSHostingView(rootView: PeakListView(list: list))
      settle(window)
      return window
    }

    func settle(_ window: NSWindow) {
      for _ in 0..<6 {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
      }
    }

    func scrollView(in view: NSView?) -> NSScrollView? {
      guard let view else { return nil }
      if let scroll = view as? NSScrollView { return scroll }
      for sub in view.subviews { if let found = scrollView(in: sub) { return found } }
      return nil
    }

    /// How far from the rows' end what shows ends, in points (0: at the bottom), and from their start it begins.
    func gap(_ window: NSWindow) throws -> (bottom: CGFloat, top: CGFloat) {
      let scroll = try XCTUnwrap(scrollView(in: window.contentView))
      let document = try XCTUnwrap(scroll.documentView)
      let shown = scroll.documentVisibleRect
      let height = document.frame.height
      return document.isFlipped
        ? (height - shown.maxY, shown.minY) : (shown.minY, height - shown.maxY)
    }

    /// By time the list follows the newest row to its bottom, and stays at its bottom as the window shrinks and grows
    /// again, and as its text grows: the last row still shows whole.
    func testAtItsBottomItStaysThereThroughAResize() throws {
      let list = list(40, order: .time)
      let window = window(list, height: 700)
      XCTAssertEqual(try gap(window).bottom, 0, accuracy: 3, "followed to the bottom")
      window.setContentSize(NSSize(width: window.frame.width, height: 400))
      settle(window)
      XCTAssertEqual(try gap(window).bottom, 0, accuracy: 3, "shrunk: still at the bottom")
      window.setContentSize(NSSize(width: window.frame.width, height: 550))
      settle(window)
      XCTAssertEqual(try gap(window).bottom, 0, accuracy: 3, "grown: still at the bottom")
      list.textSize = .large
      window.setContentSize(NSSize(width: PeakListView.width(.large), height: 550))
      settle(window)
      XCTAssertEqual(try gap(window).bottom, 0, accuracy: 3, "larger text, the list wider: still at the bottom")
    }

    /// By level and by frequency too: at the bottom, it stays there; at the top, it stays there.
    func testByLevelAndFrequencyAtTheTopOrTheBottom() throws {
      for order in [PeakLog.Order.level, .frequency] {
        let list = list(40, order: order)
        let window = window(list, height: 700)
        XCTAssertEqual(try gap(window).top, 0, accuracy: 3, "\(order): at the top")
        window.setContentSize(NSSize(width: window.frame.width, height: 400))
        settle(window)
        XCTAssertEqual(try gap(window).top, 0, accuracy: 3, "\(order): shrunk, still at the top")
        let scroll = try XCTUnwrap(scrollView(in: window.contentView))
        let document = try XCTUnwrap(scroll.documentView)
        let end = document.isFlipped ? document.frame.height - scroll.contentView.bounds.height : 0
        scroll.contentView.scroll(to: NSPoint(x: 0, y: end))
        scroll.reflectScrolledClipView(scroll.contentView)
        settle(window)
        XCTAssertEqual(try gap(window).bottom, 0, accuracy: 3, "\(order): scrolled to the bottom")
        window.setContentSize(NSSize(width: window.frame.width, height: 300))
        settle(window)
        XCTAssertEqual(try gap(window).bottom, 0, accuracy: 3, "\(order): shrunk, still at the bottom")
      }
    }

    /// In the middle, it keeps its top row as the window shrinks.
    func testInTheMiddleItKeepsItsTopRow() throws {
      let list = list(60, order: .level)
      let window = window(list, height: 700)
      let scroll = try XCTUnwrap(scrollView(in: window.contentView))
      scroll.contentView.scroll(to: NSPoint(x: 0, y: 300))
      scroll.reflectScrolledClipView(scroll.contentView)
      settle(window)
      let top = try gap(window).top
      window.setContentSize(NSSize(width: window.frame.width, height: 450))
      settle(window)
      XCTAssertEqual(try gap(window).top, top, accuracy: 3, "its top row kept")
      XCTAssertGreaterThan(try gap(window).bottom, 20)
    }

    /// Whether rows are at their bottom: within a row of it.
    func testAtTheBottomIsWithinARow() {
      XCTAssertTrue(PeakListView.atBottom(gap: 0, row: 20))
      XCTAssertTrue(PeakListView.atBottom(gap: 19, row: 20))
      XCTAssertFalse(PeakListView.atBottom(gap: 21, row: 20))
    }

    /// The header's Peak hold time and Number of peaks are Settings' own: the same keys, the same choices (the markers'
    /// number 1 to 8), so they stay in step whichever changes them.
    func testTheHeadersSettingsAreSettings() {
      XCTAssertEqual(PeakListView.holdChoices.map(\.0), Preferences.peakWindows)
      XCTAssertEqual(PeakListView.holdChoices.first?.1, "Until Cleared")
      XCTAssertEqual(PeakListView.holdChoices.map(\.1), Preferences.peakWindows.map(SettingsView.holding))
      XCTAssertEqual(PeakListView.countChoices(markers: false).map(\.0), Array(0...PeakHold.mostPeaks))
      XCTAssertEqual(PeakListView.countChoices(markers: true).map(\.0), Array(1...8))
    }

    /// The text sizes: Small as up to 1.7, Medium and Large wider, every step kept and stopping at the ends.
    func testTheTextSizes() {
      XCTAssertEqual(PeakListView.width(.small), 300)
      XCTAssertEqual(PeakListView.width(.medium), 345)
      XCTAssertEqual(PeakListView.width(.large), 390)
      XCTAssertEqual(SideListTextSize.small.larger, .medium)
      XCTAssertNil(SideListTextSize.large.larger)
      XCTAssertNil(SideListTextSize.small.smaller)
      Preferences.defaults.removeObject(forKey: Preferences.Key.sideListTextSize)
      Preferences.register()
      XCTAssertEqual(Preferences.sideListTextSize, .medium, "Medium unless changed")
      Preferences.sideListTextSize = .large
      XCTAssertEqual(PeakList().textSize, .large, "kept")
    }

    /// The side list at each text size, light and dark, header and all, in a window never shown; and Large's wider panel
    /// beside the screen.
    func testTheTextSizesPictured() throws {
      for size in SideListTextSize.allCases {
        for dark in [false, true] {
          let list = list(12, order: .time)
          list.textSize = size
          list.numbered = true
          let window = window(list, height: 420)
          window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
          settle(window)
          let picture = try XCTUnwrap(Showcase.picture(of: window))
          XCTAssertFalse(window.isVisible)
          try save(picture, "side-list-\(size.rawValue)-\(dark ? "dark" : "light")")
        }
      }
      // Large beside the screen, as the window shows them.
      let list = list(12, order: .time)
      list.textSize = .large
      let screen = ScreenView(frame: NSRect(x: 0, y: 0, width: 720, height: 480))
      screen.show(try XCTUnwrap(CustomLabelExample.scene().screen.image()))
      let both = ScreenAndList(
        screen: screen, list: NSHostingView(rootView: PeakListView(list: list)), listWidth: PeakListView.width(.large))
      both.listShown = true
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 720 + PeakListView.width(.large), height: 480),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
      window.appearance = NSAppearance(named: .darkAqua)
      window.contentView = both
      settle(window)
      XCTAssertEqual(screen.frame.width, 720, accuracy: 1, "the screen keeps the rest")
      try save(try XCTUnwrap(Showcase.picture(of: window)), "side-list-large-beside-the-screen")
    }

    /// Clear Peaks empties the list, both the peaks' and the markers', and it starts from scratch: "No peaks" until the
    /// next. The panel pictured empty, running and paused (Pause shows Play, and the header says Paused).
    func testClearedEmptyPausedAndRunning() throws {
      let list = list(6, order: .time)
      list.updateMarkers(
        [PeakLog.MarkerReading(number: 1, frequency: 915_000_000, level: -30, time: start)], step: 57_000)
      XCTAssertEqual(list.log.entries.count, 6)
      try picturePanel(list, "side-list-running")
      list.paused = true
      try picturePanel(list, "side-list-paused")
      list.clear()
      XCTAssertTrue(list.log.entries.isEmpty)
      XCTAssertTrue(list.markerLog.entries.isEmpty)
      try picturePanel(list, "side-list-empty-paused")
      list.paused = false
      list.canPause = false  // Peaks › None: no Pause
      try picturePanel(list, "side-list-empty-none")
      list.update(state(200, 10))
      XCTAssertEqual(list.log.entries.count, 1, "from scratch")
    }

    private func picturePanel(_ list: PeakList, _ name: String) throws {
      for dark in [false, true] {
        let window = window(list, height: 300)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        settle(window)
        try save(try XCTUnwrap(Showcase.picture(of: window)), "\(name)-\(dark ? "dark" : "light")")
      }
    }

    /// Copy: a row as shown, tab-separated, the # only when shown, a plain minus; Copy Rows with the columns' names
    /// first, in the shown order; Copy Frequency the megahertz alone. A level unit other than dBm is the header's.
    func testCopyText() throws {
      let list = list(3, order: .time)
      list.hours24 = true
      let rows = list.shown.entries(in: .time)
      let t = { (n: Double) in PeakHold.clock(self.start.addingTimeInterval(n), hours24: true) }
      XCTAssertEqual(list.text([rows[0]], header: false), "1\t\(t(0))\t900.67\t-30")
      list.highlighted = rows.map(\.id)
      XCTAssertEqual(list.rowsToCopy(from: rows[1]).map(\.id), rows.map(\.id), "a highlighted row: all of them")
      XCTAssertEqual(
        list.text(list.rowsToCopy(from: rows[1]), header: true),
        "#\tTime\tMHz\tdBm\n1\t\(t(0))\t900.67\t-30\n2\t\(t(1))\t901.34\t-31\n3\t\(t(2))\t902.00\t-32")
      XCTAssertEqual(list.frequencies(list.rowsToCopy(from: rows[2])), "900.67\n901.34\n902.00")
      list.highlighted = [rows[0].id]
      XCTAssertEqual(list.rowsToCopy(from: rows[2]).map(\.id), [rows[2].id], "not highlighted: that row alone")
      list.order = .level
      list.highlighted = rows.map(\.id)
      XCTAssertEqual(
        list.rowsToCopy(from: rows[0]).map(\.number), [1, 2, 3], "in the order shown: by level, the strongest first")
      // Labels: no number column.
      list.numbered = false
      XCTAssertEqual(list.text([rows[0]], header: true), "Time\tMHz\tdBm\n\(t(0))\t900.67\t-30")
      // Another level unit.
      let other = PeakList()
      var held = state(120, 0)
      held.unit = "dBmV"
      other.update(held)
      XCTAssertEqual(other.text(other.shown.entries, header: true).split(separator: "\n").first, "#\tTime\tMHz\tdBmV")
    }

    /// Copied times have a plain space before AM or PM, where the Mac's format has a narrow no-break space (U+202F)
    /// that a spreadsheet may not read; the list shows it as it is. Save's CSV has plain spaces already.
    func testCopiedTimesHavePlainSpaces() throws {
      let list = list(1, order: .time)
      list.hours24 = false
      let row = try XCTUnwrap(list.shown.entries.first)
      let copied = list.text([row], header: false)
      XCTAssertFalse(copied.contains("\u{202F}"))
      XCTAssertFalse(copied.contains("\u{00A0}"))
      let shown = PeakHold.clock(row.time, hours24: false)
      XCTAssertTrue(copied.contains(PeakList.plainSpaces(shown)))
      XCTAssertEqual(PeakList.plainSpaces("6:37:07\u{202F}PM"), "6:37:07 PM")
      let csv = list.shown.csv(order: .time)
      XCTAssertFalse(csv.contains("\u{202F}"), "the CSV's time format has plain spaces")
      XCTAssertFalse(csv.contains("\u{00A0}"))
    }

    /// Copy as CSV and Save Rows as CSV: the rows Copy would take, as Save's CSV file has them (its header, its columns,
    /// the number always, the date and time with plain spaces, a plain minus), in the shown order; the file named for
    /// how many rows.
    func testRowsAsCSV() throws {
      let list = list(4, order: .time)
      list.numbered = false  // Labels: the CSV has the number all the same, as Save's
      let rows = list.shown.entries(in: .time)
      list.highlighted = rows[1...2].map(\.id)
      let utc = TimeZone(identifier: "UTC")!
      let csv = list.shown.csv(list.rowsToCopy(from: rows[2]), timeZone: utc)
      XCTAssertEqual(
        csv,
        "Peak,Time,Frequency (MHz),Level (dBm)\n2,2001-01-01 12:16:41 AM,901.34,-31\n3,2001-01-01 12:16:42 AM,902.00,-32\n")
      XCTAssertEqual(list.shown.csv(order: .time, timeZone: utc).split(separator: "\n").first, "Peak,Time,Frequency (MHz),Level (dBm)")
      XCTAssertFalse(csv.contains("\u{202F}"))
      XCTAssertEqual(PeakList.rowsLabel(1), "1 row")
      XCTAssertEqual(PeakList.rowsLabel(3), "3 rows")
      let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
      let name = SaveFolder.fileName(for: start, extension: "csv", label: "3 rows")
      XCTAssertTrue(name.hasPrefix("tinySA "))
      XCTAssertTrue(name.hasSuffix(" (3 rows).csv"), name)
      XCTAssertTrue(SaveFolder.fileName(for: start, number: 2, extension: "csv", label: "3 rows").hasSuffix(" (3 rows) (2).csv"))
      XCTAssertFalse(SaveFolder.fileName(for: start, extension: "gif").contains("("), "no label: as before")
    }

    /// The header's Save: the highlighted rows alone while there are some, read before the highlight goes; the whole
    /// list without. Its words say how many. Pictured at each text size with 12 rows highlighted, light: the header no
    /// taller than without.
    func testSaveTakesTheHighlightedRows() throws {
      let list = list(14, order: .time)
      var saved: [[Int]] = []
      var whole = 0
      list.onSaveRows = { saved.append($0.map(\.id)) }
      list.onSave = { whole += 1 }
      XCTAssertEqual(PeakList.saveTitle(highlighted: 0), "Save")
      XCTAssertEqual(PeakList.saveTitle(highlighted: 1), "Save 1 Row")
      XCTAssertEqual(PeakList.saveTitle(highlighted: 3), "Save 3 Rows")
      let rows = list.shown.entries(in: .time)
      list.highlighted = rows[2...4].map(\.id)
      list.save()
      XCTAssertEqual(saved, [rows[2...4].map(\.id)], "the highlighted rows, in the shown order")
      XCTAssertTrue(list.highlighted.isEmpty, "then the highlight goes")
      list.save()
      XCTAssertEqual(whole, 1, "no highlight: the whole list")
      for size in SideListTextSize.allCases {
        list.textSize = size
        var heights: [CGFloat] = []
        for highlight in [[], rows[0...11].map(\.id)] {
          list.highlighted = highlight
          let header = NSHostingView(rootView: PeakListView(list: list).header.frame(width: PeakListView.width(size)))
          heights.append(header.fittingSize.height)
        }
        XCTAssertEqual(heights[0], heights[1], accuracy: 0.5, "\(size): the header's height the same with Save 12 Rows")
        let window = window(list, height: 300)
        settle(window)
        try save(try XCTUnwrap(Showcase.picture(of: window)), "side-list-save-12-rows-\(size.rawValue)")
      }
    }

    /// The highlight goes after a copy and when the list is cleared, and while there is one, new rows don't move the
    /// list; it follows them again after.
    func testTheHighlightGoes() {
      let list = list(4, order: .time)
      let rows = list.shown.entries
      list.highlighted = rows.prefix(2).map(\.id)
      XCTAssertNil(PeakListView.scroll(.time, list.shown, .rowsCame, pointerOver: false, highlighted: true))
      XCTAssertNotNil(PeakListView.scroll(.time, list.shown, .rowsCame, pointerOver: false, highlighted: false))
      list.copy(list.text(rows, header: false), rows: Array(rows.prefix(2)))
      XCTAssertTrue(list.highlighted.isEmpty, "copied: gone")
      XCTAssertEqual(list.flashing, Set(rows.prefix(2).map(\.id)), "the copied rows flash")
      XCTAssertEqual(NSPasteboard.general.string(forType: .string)?.split(separator: "\n").count, 4)
      list.highlighted = [rows[0].id]
      list.clear()
      XCTAssertTrue(list.highlighted.isEmpty, "cleared: gone")
    }

    /// A run of rows highlighted, light and dark, at Medium.
    func testAHighlightedRunPictured() throws {
      let list = list(10, order: .time)
      list.textSize = .medium
      let rows = list.shown.entries
      list.highlighted = rows[3...6].map(\.id)
      for dark in [false, true] {
        let window = window(list, height: 420)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        settle(window)
        try save(try XCTUnwrap(Showcase.picture(of: window)), "side-list-highlighted-\(dark ? "dark" : "light")")
      }
    }

    func save(_ image: CGImage, _ name: String) throws {
      guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] else { return }
      let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
      let destination = try XCTUnwrap(
        CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
      CGImageDestinationAddImage(destination, image, nil)
      XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
  }
#endif
