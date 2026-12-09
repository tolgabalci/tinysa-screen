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
