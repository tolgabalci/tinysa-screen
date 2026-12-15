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

    /// The text sizes the list's pictures are drawn at: Medium alone in `swift test`'s run, every size in the
    /// on-demand suite (`scripts/scenarios.sh sidelist`), which runs as the list's files change.
    static var pictureSizes: [SideListTextSize] {
      ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil ? SideListTextSize.allCases : [.medium]
    }
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    private var kept: [String: Any?] = [:]

    override func setUp() {
      super.setUp()
      _ = NSApplication.shared
      for key in [
        Preferences.Key.peakListOrder, Preferences.Key.peakListReversed, Preferences.Key.sideListTextSize,
        Preferences.Key.peakWindow,
        Preferences.Key.peakCount,
      ] {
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
    func state(
      _ column: Int, _ seconds: TimeInterval, level: Double = -40, number: Int = 1, from low: Int64 = 900_000_000,
      span: Int64 = 30_000_000
    ) -> PeakHold.State {
      var rows: [Int?] = Array(repeating: 200, count: graph.right - graph.left)
      rows[column - graph.left] = 100
      return PeakHold.State(
        graph: graph, rows: rows,
        scale: GraphScale(level0: 10, perRow: -10.0 / 24, start: low, stop: low + span),
        peaks: [
          PeakHold.Peak(
            number: number, column: column, row: 100,
            frequency: low + Int64(column - graph.left) * span / 449, level: level,
            time: start.addingTimeInterval(seconds))
        ], since: start, window: 60)
    }

    /// A list of `count` rows, each a peak that came and went.
    func list(_ count: Int, order: PeakLog.Order, reversed: Bool = false) -> PeakList {
      Preferences.peakListOrder = order
      Preferences.peakListReversed = reversed
      let list = PeakList()
      for i in 0..<count { list.update(state(40 + (i * 10) % 430, Double(i), level: -30 - Double(i % 7), number: i % 5 + 1)) }
      return list
    }

    func window(_ list: PeakList, height: CGFloat) -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: list.width, height: height),
        styleMask: [.titled], backing: .buffered, defer: false)
      window.contentView = NSHostingView(rootView: PeakListView(list: list))
      settle(window)
      return window
    }

    /// What VoiceOver says of a row names a wide signal's width and its level's warning, and its state says what the
    /// attenuation check found, each in its tooltip's words.
    func testARowsSpokenWordsNameAWidth() {
      let list = PeakList()
      list.marksShown = false
      for i in 0..<2 { list.update(state(80 + i * 90, Double(i) * 5, level: -40, number: i + 1)) }
      var wide = list.shown.entries[0]
      wide.width = 78_000_000
      XCTAssertTrue(PeakListView.spoken(wide, list: list, new: false).contains("78 MHz wide"))

      let plain = list.shown.entries[0]
      XCTAssertFalse(PeakListView.spoken(plain, list: list, new: false).contains("tinySA"))
      list.inputWarnings = [plain.id: .near]
      XCTAssertTrue(
        PeakListView.spoken(plain, list: list, new: false).hasSuffix("dBm, Near the tinySA's compression level"),
        PeakListView.spoken(plain, list: list, new: false))
      list.inputWarnings = [plain.id: .overLimit]
      XCTAssertTrue(PeakListView.spoken(plain, list: list, new: false).hasSuffix("dBm, The tinySA is compressing"))
      let before = PeakListView.spokenState(plain, list: list)
      XCTAssertFalse(before.contains("air"))
      list.spurFindings.add(
        [
          SpurCheck.Mark(
            frequency: plain.frequency, near: 100_000, level: plain.level, origin: .made,
            at: Date(timeIntervalSince1970: 0), attenuation: 0)
        ], span: 0...Int64.max)
      XCTAssertTrue(
        PeakListView.spokenState(plain, list: list).hasPrefix(before + ", Made by the tinySA, not on air (attenuation "),
        PeakListView.spokenState(plain, list: list))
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
      window.setContentSize(NSSize(width: list.width, height: 550))
      settle(window)
      XCTAssertEqual(try gap(window).bottom, 0, accuracy: 3, "larger text, the list wider: still at the bottom")
    }

    /// Every other order keeps its top: at the top it stays there, and scrolled to the bottom, its top row stays as the
    /// window shrinks.
    func testOtherOrdersKeepTheirTop() throws {
      for (order, reversed) in [(PeakLog.Order.level, false), (.frequency, false), (.time, true)] {
        let list = list(40, order: order, reversed: reversed)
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
        let top = scroll.contentView.bounds.origin.y
        window.setContentSize(NSSize(width: window.frame.width, height: 300))
        settle(window)
        XCTAssertEqual(scroll.contentView.bounds.origin.y, top, accuracy: 3, "\(order): shrunk, its top row kept")
      }
    }

    /// By time, newest first: new rows come at the top. At the top they show; scrolled elsewhere, the rows shown stay
    /// where they are.
    func testNewestFirstKeepsTheRowsShown() throws {
      let list = list(40, order: .time, reversed: true)
      let window = window(list, height: 400)
      let scroll = try XCTUnwrap(scrollView(in: window.contentView))
      XCTAssertEqual(scroll.contentView.bounds.origin.y, 0, accuracy: 3, "at its top")
      list.update(state(300, 100))
      settle(window)
      XCTAssertEqual(scroll.contentView.bounds.origin.y, 0, accuracy: 3, "at its top: the new row shows")
      scroll.contentView.scroll(to: NSPoint(x: 0, y: 200))
      scroll.reflectScrolledClipView(scroll.contentView)
      settle(window)
      let height = try XCTUnwrap(scroll.documentView).frame.height
      list.update(state(350, 101))
      settle(window)
      let grown = try XCTUnwrap(scroll.documentView).frame.height - height
      XCTAssertGreaterThan(grown, 0)
      XCTAssertEqual(scroll.contentView.bounds.origin.y, 200 + grown, accuracy: 2, "scrolled: the rows shown stay put")
    }

    /// Sorting by clicking the column heads, as in Finder: Time first oldest at the top, the level strongest at the
    /// top, Frequency lowest at the top; again, the other way round; never unsorted. Kept across launches, and an order
    /// kept from before (no direction kept) is its column's first click. Copies, CSV and Save go by the order shown.
    func testSortingByTheColumnHeads() {
      let list = list(6, order: .level)
      Preferences.defaults.removeObject(forKey: Preferences.Key.peakListReversed)
      XCTAssertFalse(PeakList().reversed, "an order kept from 1.7: its first click")
      XCTAssertEqual(PeakList().order, .level)
      list.sort(by: .time)
      XCTAssertEqual(list.order, .time)
      XCTAssertFalse(list.reversed)
      XCTAssertEqual(list.rows.map(\.id), list.shown.entries(in: .time).map(\.id), "oldest at the top")
      XCTAssertTrue(list.follows)
      XCTAssertTrue(PeakList.ascending(.time, reversed: false))
      XCTAssertEqual(PeakList.sortState(.time, reversed: false), "oldest first")
      list.sort(by: .time)
      XCTAssertTrue(list.reversed, "again: the other way round")
      XCTAssertEqual(list.rows.map(\.id), list.shown.entries(in: .time).reversed().map(\.id), "newest at the top")
      XCTAssertFalse(list.follows)
      XCTAssertEqual(PeakList.sortState(.time, reversed: true), "newest first")
      XCTAssertTrue(Preferences.peakListReversed, "kept")
      XCTAssertTrue(PeakList().reversed)
      list.sort(by: .level)
      XCTAssertEqual(list.order, .level)
      XCTAssertFalse(list.reversed, "another column: its first click")
      XCTAssertEqual(list.rows.first?.level, list.shown.entries.map(\.level).max(), "strongest at the top")
      XCTAssertFalse(PeakList.ascending(.level, reversed: false))
      XCTAssertEqual(PeakList.sortState(.level, reversed: false), "strongest first")
      list.sort(by: .level)
      XCTAssertEqual(list.rows.first?.level, list.shown.entries.map(\.level).min(), "weakest at the top")
      list.sort(by: .frequency)
      XCTAssertEqual(list.reversed, !PeakList.frequencyLowestFirst)
      XCTAssertEqual(list.rows.first?.frequency, list.shown.entries.map(\.frequency).min(), "lowest at the top")
      XCTAssertEqual(PeakList.sortState(.frequency, reversed: false), "lowest first")
      list.sort(by: .frequency)
      XCTAssertEqual(list.rows.first?.frequency, list.shown.entries.map(\.frequency).max(), "highest at the top")
      XCTAssertEqual(PeakList.sortState(.frequency, reversed: true), "highest first")
      // Copies and Save go by the order shown, reversed too.
      list.highlighted = list.rows.prefix(3).map(\.id)
      XCTAssertEqual(list.rowsToCopy(from: list.rows[0]).map(\.id), list.rows.prefix(3).map(\.id))
      var saved: [Int] = []
      list.onSaveRows = { saved = $0.map(\.id) }
      list.save()
      XCTAssertEqual(saved, list.rows.prefix(3).map(\.id))
      XCTAssertEqual(PeakListView.headOrders, [1: .time, 2: .frequency, 3: .level], "# doesn't sort")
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

    /// The header is one row at every text size: the title, Pause, Number of peaks and Peak hold time, with Save at
    /// the right. Paused, the Paused tag takes the popups' place. Every hold time with the most peaks, paused, or
    /// tinySA Markers' 8, fits the list's width without clipping, with Save 3 Rows too, the popups shown short or
    /// shortest where their full words don't fit, and the header's height is the same for all: one control's and the
    /// room above and below it.
    func testTheHeaderIsOneRowThatFits() {
      let list = list(6, order: .time)
      list.updateMarkers(
        [PeakLog.MarkerReading(number: 1, frequency: 915_000_000, level: -30, time: start)], step: 57_000)
      XCTAssertEqual(PeakListView.holdingShort(0), "∞")
      XCTAssertEqual(PeakListView.holdingShort(30), "30 s")
      XCTAssertEqual(PeakListView.holdingShort(600), "10 min")
      XCTAssertEqual(PeakListView.holdingShort(600, shortest: true), "10m")
      XCTAssertEqual(PeakListView.holdingShort(24 * 3600), "24 h")
      let look = ToolbarLook.glass
      defer { ToolbarLook.glass = look }
      for (glass, numbered) in [(false, true), (false, false), (true, true), (true, false)] {
        ToolbarLook.glass = glass  // each look's controls have their own sizes
        list.numbered = numbered  // Labels have no numbers: the list at its narrowest
        for size in SideListTextSize.allCases {
          list.textSize = size
          var heights: Set<Int> = []
          var words: [PeakListView.Words: [String]] = [:]
          for (source, count, paused) in [(PeakList.Source.peaks, 10, true), (.peaks, 10, false), (.markers, 8, false)] {
            list.source = source
            list.paused = paused
            list.canPause = source == .peaks
            let room = list.width - 20 * size.scale
            Preferences.defaults.set(count, forKey: Preferences.Key.peakCount)
            for window in Preferences.peakWindows {
              Preferences.defaults.set(window, forKey: Preferences.Key.peakWindow)
              let view = PeakListView(list: list)
              let fits = PeakListView.Words.allCases.first {
                NSHostingView(rootView: view.headerLine($0).fixedSize()).fittingSize.width <= room
              }
              XCTAssertNotNil(fits, "\(size) \(source) \(window) s: fits shortest")
              words[fits ?? .shortest, default: []].append(
                "\(source) \(SettingsView.holding(window))\(paused ? " paused" : "")")
              list.highlighted = Array(list.shown.entries.prefix(3).map(\.id))
              let saving = NSHostingView(rootView: view.headerLine(.shortest).fixedSize()).fittingSize.width
              list.highlighted = []
              XCTAssertLessThanOrEqual(saving, room, "\(size): with Save 3 Rows, it fits")
              let header = NSHostingView(rootView: view.header.frame(width: list.width))
              heights.insert(Int(header.fittingSize.height.rounded()))
            }
          }
          XCTAssertEqual(heights.count, 1, "\(size): one height for all: \(heights)")
          XCTAssertEqual(
            CGFloat(heights.first ?? 0), (HeaderControlStyle.height + 16) * size.scale, accuracy: 1,
            "\(size): one row, a control's height and 8 above and below")
          for kind in [PeakListView.Words.short, .shortest] {
            print(
              "header \(glass ? "glass" : "own") \(numbered ? "numbered" : "labels") \(size) \(Int(list.width)) wide "
                + "(columns \(Int(list.columns.width)), header needs "
                + "\(Int(PeakListView.headerWidth(size, markers: false)))), \(kind): "
                + "\(words[kind]?.joined(separator: ", ") ?? "none")")
          }
        }
      }
      list.numbered = true
    }

    /// Paused, the header shows the Paused tag where Number of peaks and Peak hold time were, so it's narrower than
    /// running, and Play brings the two popups back. tinySA Markers, which can't pause, keep their popups. The same
    /// parts in the same order in both looks.
    func testPausedHidesThePopups() {
      XCTAssertEqual(PeakListView.headerParts(paused: false, canPause: true), [.title, .pause, .settings, .save])
      XCTAssertEqual(PeakListView.headerParts(paused: true, canPause: true), [.title, .pause, .paused, .save])
      XCTAssertEqual(PeakListView.headerParts(paused: false, canPause: false), [.title, .settings, .save], "markers, None")
      XCTAssertEqual(
        PeakListView.headerParts(paused: true, canPause: false), [.title, .paused, .settings, .save],
        "paused with nothing to end it (the app never is): the popups stay")
      let list = list(6, order: .time)
      Preferences.defaults.set(9, forKey: Preferences.Key.peakCount)
      Preferences.defaults.set(300, forKey: Preferences.Key.peakWindow)
      let look = ToolbarLook.glass
      defer { ToolbarLook.glass = look }
      for glass in [false, true] {
        ToolbarLook.glass = glass
        func width() -> CGFloat {
          NSHostingView(rootView: PeakListView(list: list).headerLine(.full).fixedSize()).fittingSize.width
        }
        let running = width()
        list.paused = true
        let paused = width()
        XCTAssertLessThan(paused, running, "\(glass): Paused is narrower than the two popups")
        list.paused = false
        XCTAssertEqual(width(), running, accuracy: 0.5, "\(glass): Play brings them back")
        print("header \(glass ? "glass" : "own") full words, small: running \(Int(running)), paused \(Int(paused))")
      }
    }

    /// Every header control grows with the text: Pause, both popups (their words, padding, height and chevron) and Save
    /// are larger at Medium than at Small, and at Large than at Medium, all four of one height at each size.
    func testTheHeaderControlsScaleWithTheText() {
      var last: [CGSize] = []
      for size in SideListTextSize.allCases {
        let s = size.scale
        let controls: [AnyView] = [
          AnyView(HeaderButton(symbol: "pause.fill", scale: s, help: "", action: {})),
          AnyView(HeaderPopup(title: "5 peaks", scale: s, help: "", choices: [(5, "5")], chosen: 5) { _ in }),
          AnyView(HeaderPopup(title: "1 minute", scale: s, help: "", choices: [(60, "1 minute")], chosen: 60) { _ in }),
          AnyView(HeaderLabelButton(title: "Save 3 Rows", symbol: "square.and.arrow.down", scale: s, help: "") {}),
        ]
        let sizes = controls.map { NSHostingView(rootView: $0.fixedSize()).fittingSize }
        XCTAssertEqual(Set(sizes.map { Int($0.height.rounded()) }).count, 1, "\(size): one height: \(sizes)")
        XCTAssertEqual(sizes[0].height, HeaderControlStyle.height * s, accuracy: 1)
        if !last.isEmpty {
          for (a, b) in zip(last, sizes) {
            XCTAssertGreaterThan(b.width, a.width, "\(size): wider than the size before")
            XCTAssertGreaterThan(b.height, a.height, "\(size): taller than the size before")
          }
        }
        last = sizes
      }
    }

    /// The header at each text size, light and dark, running and paused, with Save 3 Rows.
    func testTheHeaderPictured() throws {
      let list = list(12, order: .time)
      Preferences.defaults.set(60, forKey: Preferences.Key.peakWindow)
      Preferences.defaults.set(5, forKey: Preferences.Key.peakCount)
      list.highlighted = Array(list.shown.entries.prefix(3).map(\.id))
      for size in Self.pictureSizes {
        list.textSize = size
        for paused in [false, true] {
          list.paused = paused
          for dark in [false, true] {
            let window = window(list, height: 260)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            settle(window)
            try save(
              try XCTUnwrap(Showcase.picture(of: window)),
              "side-list-header-\(size.rawValue)-\(paused ? "paused" : "running")-\(dark ? "dark" : "light")")
          }
        }
      }
    }

    /// New rows pictured in both looks, light and dark: two that came together near the top in Time order, washed and
    /// one bar between them; then by frequency, two more beyond the bottom of a short list, and "2 New" there.
    func testNewRowsPictured() throws {
      try XCTSkipUnless(
        ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh sidelist-pictures")
      let look = ToolbarLook.glass
      defer { ToolbarLook.glass = look }
      for glass in [false, true] {
        ToolbarLook.glass = glass
        for dark in [false, true] {
          let name = "\(glass ? "glass" : "own")-\(dark ? "dark" : "light")"
          var clock = start
          Preferences.peakListOrder = .time
          Preferences.peakListReversed = false
          let list = PeakList()
          list.now = { clock }
          var state = self.state(60, 0, level: -40, number: 1)
          for i in 1..<8 {
            clock = start.addingTimeInterval(Double(i) * 3)
            state.peaks.append(
              PeakHold.Peak(number: i + 1, column: 60 + i * 40, row: 100, frequency: 902_000_000 + Int64(i) * 2_000_000,
                level: -40 - Double(i), time: clock))
            list.update(state)
          }
          clock = start.addingTimeInterval(40)
          for column in [420, 440] {
            state.peaks.append(
              PeakHold.Peak(number: state.peaks.count + 1, column: column, row: 100,
                frequency: 900_000_000 + Int64(column) * 60_000, level: -30, time: clock))
          }
          list.update(state)
          clock = start.addingTimeInterval(40.2)  // the wash held, the bar on
          let window = window(list, height: 330)
          window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
          settle(window)
          try save(try XCTUnwrap(Showcase.picture(of: window)), "side-list-new-time-\(name)")
          list.sort(by: .frequency)
          window.setContentSize(NSSize(width: list.width, height: 190))
          settle(window)
          list.updateNewOutOfView()
          settle(window)
          XCTAssertEqual(list.newOutOfView?.count, 2, "\(name): the two new rows below the short list")
          XCTAssertEqual(list.newOutOfView?.above, false, "\(name): below, so ↓")
          try save(try XCTUnwrap(Showcase.picture(of: window)), "side-list-new-button-\(name)")
          // Newest first, scrolled to the end: the new rows above what shows, so ↑.
          list.sort(by: .time)
          list.reversed = true
          settle(window)
          if let scroll = list.scrollView, let document = scroll.documentView {
            document.scroll(NSPoint(x: 0, y: max(0, document.bounds.height - scroll.contentView.bounds.height)))
          }
          settle(window)
          list.updateNewOutOfView()
          settle(window)
          XCTAssertEqual(list.newOutOfView?.count, 2, "\(name): the two new rows above")
          XCTAssertEqual(list.newOutOfView?.above, true, "\(name): above, so ↑")
          try save(try XCTUnwrap(Showcase.picture(of: window)), "side-list-new-button-up-\(name)")
          // A signal already listed coming back in a row of its own, as a wideband signal's block takes in a row that
          // was listed (`joined`): it keeps that row's start, so it sorts among the old rows, and it's no new signal.
          var log = list.shown
          let old = log.entries[0]
          var back = PeakLog.Entry(
            id: 1000, number: old.number, column: old.column, time: old.time, frequency: old.frequency,
            megahertz: old.megahertz, level: old.level, dBm: old.dBm, held: true)
          back.began = old.shownTime
          back.joined = [old.id]
          log.entries[0] = back
          list.show(log)
          settle(window)
          list.updateNewOutOfView()
          XCTAssertEqual(list.mark(1000), .none, "\(name): a row that takes in one listed before isn't new")
          XCTAssertEqual(list.newOutOfView?.count, 2, "\(name): nor counted in N New")
        }
      }
    }

    /// Wideband signals' rows pictured at the default text size and at Small, the narrowest list, in both looks: the
    /// width after the frequency whole where the row has room, else not at all, never cut, and the list no wider.
    func testSignalRowsPictured() throws {
      try XCTSkipUnless(
        ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh sidelist-pictures")
      let look = ToolbarLook.glass
      defer { ToolbarLook.glass = look }
      for glass in [false, true] {
        ToolbarLook.glass = glass
        for size in [SideListTextSize.medium, .small] {
          Preferences.peakListOrder = .time
          Preferences.peakListReversed = false
          let list = PeakList()
          list.marksShown = false
          list.textSize = size
          // At 5.7 to 5.8 GHz, the second row Wi-Fi channel 155's 80 MHz centre (5.775 GHz).
          for (i, column) in [60, 367, 200, 420].enumerated() {
            list.update(
              state(column, Double(i) * 5, level: -40 - Double(i * 3), number: i + 1, from: 5_700_000_000,
                span: 100_000_000))
          }
          let plain = list.width
          var log = list.shown
          log.entries[1].width = 78_000_000
          // A wide row whose time takes the room ("+ 5 secs"): its width shows whole or not at all, never cut to "1…".
          log.entries[3].width = 1_100_000
          log.entries[3].frequency = 917_020_000
          log.entries[3].megahertz = "917.02"
          log.entries[3].firstSeen = log.entries[3].time
          log.entries[3].lastSeen = log.entries[3].time.addingTimeInterval(5.4)
          list.show(log)
          XCTAssertEqual(list.width, plain, "\(size): no wider for a width")
          let window = window(list, height: 200)
          window.appearance = NSAppearance(named: .darkAqua)
          settle(window)
          try save(try XCTUnwrap(Showcase.picture(of: window)), "side-list-signals-\(glass ? "glass" : "own")-\(size.rawValue)")
        }
      }
    }

    /// A new row's mark at each age (`NewMark`): the wash held, fading, gone; the bar steady, fading, gone, Reduce Motion
    /// or not. Every fade continuous, ending at rest.
    func testANewRowsMarkAtEachAge() {
      func shown(_ age: TimeInterval) -> NewMark.Shown { NewMark.shown(age: age) }
      XCTAssertEqual(shown(0), .init(wash: 1, bar: 1))
      XCTAssertEqual(shown(0.79).wash, 1, "the wash held 0.8 s")
      XCTAssertEqual(shown(2.4).wash, 0.5, accuracy: 1e-9, "half way through its 3.2 s fade")
      XCTAssertEqual(shown(4.01), .init(wash: 0, bar: 1))
      XCTAssertEqual(shown(11).bar, 0.5, accuracy: 1e-9)
      XCTAssertEqual(shown(12.01), .none)
      var before = shown(0)
      for k in 1...1300 {
        let now = shown(Double(k) / 100)
        XCTAssertLessThan(abs(now.wash - before.wash) + abs(now.bar - before.bar), 0.02, "no jump at \(k)")
        before = now
      }
      XCTAssertNil(NewMark.nextPhase(age: 13), "at rest: nothing more to draw")
      XCTAssertNil(NewMark.nextPhase(age: -1), "waiting for its sound: nothing until it lights")
      XCTAssertEqual(
        try XCTUnwrap(NewMark.nextPhase(age: 2)), 2, accuracy: 1e-9, "fading: drawn again as the wash ends")
      XCTAssertEqual(try XCTUnwrap(NewMark.nextPhase(age: 5)), 7, accuracy: 1e-9, "then as the bar ends")
      let sound = LabelWash(held: 0, fade: 1, strength: 1, color: .init(red: 0, green: 0, blue: 0))
      let ping = NewMark.nextPhase(age: 0.5, wash: sound)
      XCTAssertEqual(try XCTUnwrap(ping), 0.5, accuracy: 1e-9, "a sound's wash ends with its curve")
    }

    /// A row's mark as Core Animation draws it (`RowMarks`): its wash's and its bar's opacity follow `NewMark`'s
    /// curves from the row's arrival, wherever in them the row is drawn from, and a sound's wash follows its own
    /// shape. A picture of the window gets them where they are now (`settle`).
    func testARowsMarkFollowsItsCurvesOnCoreAnimation() throws {
      let view = RowMarks.MarksView(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
      func value(_ curve: CAKeyframeAnimation, at age: TimeInterval) -> Double {
        let times = (curve.keyTimes ?? []).map { $0.doubleValue * curve.duration }
        let values = (curve.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
        guard let k = times.lastIndex(where: { $0 <= age }), k + 1 < values.count else { return values.last ?? 0 }
        return values[k] + (values[k + 1] - values[k]) * (age - times[k]) / (times[k + 1] - times[k])
      }
      let began = Date().addingTimeInterval(-1)
      view.set(
        wash: .init(began: began, shape: nil, top: 4, bottom: 4, inset: 6),
        bar: .init(began: began, above: false, below: false, width: 3, end: 2, trailing: 2, ink: nil))
      let wash = try XCTUnwrap(view.washCurve)
      XCTAssertEqual(wash.duration, NewMark.washHeld + NewMark.washFade, accuracy: 1e-9)
      for age in stride(from: 0.0, through: 4, by: 0.1) {
        XCTAssertEqual(value(wash, at: age), NewMark.shown(age: age).wash, accuracy: 0.01, "the wash at \(age) s")
      }
      let bar = try XCTUnwrap(view.barCurve)
      XCTAssertEqual(bar.duration, NewMark.barEnds, accuracy: 1e-9)
      for age in stride(from: 0.0, through: 12, by: 0.25) {
        XCTAssertEqual(value(bar, at: age), NewMark.shown(age: age).bar, accuracy: 0.01, "the bar at \(age) s")
      }
      // Begun a second ago on Core Animation's clock, wherever it's drawn from.
      XCTAssertEqual(wash.beginTime, CACurrentMediaTime() - 1, accuracy: 0.2)
      // A sound's wash: held a fifth of the ping's ring-down, then faded.
      let ping = SideListTests.soundWash(lasting: 1.5)
      view.set(wash: .init(began: Date(), shape: ping, top: 4, bottom: 4, inset: 6), bar: nil)
      let rung = try XCTUnwrap(view.washCurve)
      XCTAssertEqual(rung.duration, 1.5, accuracy: 1e-9)
      for age in stride(from: 0.0, through: 1.5, by: 0.05) {
        XCTAssertEqual(value(rung, at: age), ping.amount(at: age), accuracy: 0.02, "the ping's wash at \(age) s")
      }
      // Settled for a picture: where its curve is now.
      view.set(wash: .init(began: Date().addingTimeInterval(-2.4), shape: nil, top: 4, bottom: 4, inset: 6), bar: nil)
      view.settle()
      XCTAssertEqual(Double(view.washOpacity), 0.5, accuracy: 0.05, "half way through its fade")
    }

    /// A wash shaped as a sound's (`PeakSounds.light`): held a fifth of `lasting`, then faded.
    static func soundWash(lasting: TimeInterval) -> LabelWash {
      PeakSounds.light(enter: true, lasting: lasting)
    }

    /// Rows that come with one update share one arrival, and every batch washes, one a second after the last too; a
    /// row already there is never new again, whatever changes; Clear Peaks starts over.
    func testNewRowsComeInBatches() {
      var clock = start
      let list = PeakList()
      list.now = { clock }
      var state = self.state(60, 0, level: -40, number: 1)
      state.peaks.append(PeakHold.Peak(number: 2, column: 200, row: 100, frequency: 911_000_000, level: -45, time: start))
      list.update(state)
      let first = list.shown.entries.map(\.id)
      XCTAssertEqual(first.count, 2)
      XCTAssertEqual(list.mark(first[0]), .init(wash: 1, bar: 1))
      XCTAssertTrue(list.sameBatch(first[0], first[1]), "one update, one batch: their bars join")
      clock = start.addingTimeInterval(1)
      var later = state
      later.peaks.append(PeakHold.Peak(number: 3, column: 300, row: 100, frequency: 921_000_000, level: -50, time: clock))
      later.peaks[0].level = -35  // a level going up marks nothing
      list.update(later)
      let third = try? XCTUnwrap(list.shown.entries.map(\.id).first { !first.contains($0) })
      XCTAssertNotNil(third)
      if let third {
        XCTAssertFalse(list.sameBatch(first[0], third), "another update, another bar")
        XCTAssertEqual(list.mark(third), .init(wash: 1, bar: 1), "a second after the last: washed too")
      }
      XCTAssertEqual(list.arrivals.count, 3, "the row that changed isn't new again")
      list.clear()
      XCTAssertTrue(list.arrivals.isEmpty)
    }

    /// One width a text size, for a time with "+ 299 secs", "7.300 GHz" or "915.20 MHz" and "−120.5": a 900 MHz list
    /// and a 5.8 GHz one alike. A value a little longer takes from the gap before its column, the list as wide; one much
    /// longer widens it at once, and it narrows again only when cleared. Without numbers (Labels) the number's column
    /// and its gap go. A unit other than dBm sizes the level's column by its name and values.
    func testOneWidthATextSize() {
      for size in SideListTextSize.allCases {
        Preferences.sideListTextSize = size
        let list = list(12, order: .time)
        list.textSize = size
        let width = list.width
        let columns = list.columns
        XCTAssertEqual(columns.widths, columns.typical, "\(size): 900 MHz, typical")
        list.numbered = false
        XCTAssertEqual(
          list.columns.width, columns.width - columns.widths[0] - columns.gap, accuracy: 1,
          "\(size): no number, no gap where it was")
        list.numbered = true
        list.update(state(200, 20, from: 5_800_000_000, span: 3_000_000))
        XCTAssertEqual(PeakList.frequencyText(list.shown.entries.last!), "5.801 GHz", "5801.090 MHz: 3 decimals of a GHz")
        XCTAssertEqual(list.width, width, "\(size): 5.8 GHz, as wide")
        // A frequency a digit longer than typical: from the gap, not wider.
        let digit = SideListColumns.measure(
          scale: size.scale, numbered: true, hours24: list.hours24, unit: "dBm", numbers: [], lasted: [],
          frequencies: ["915.200 MHz"], levels: [])
        XCTAssertGreaterThan(digit.widths[2], digit.typical[2])
        XCTAssertLessThan(digit.gap(before: 2), digit.gap)
        let grown = digit.widths[2] - digit.typical[2]
        XCTAssertEqual(
          digit.width, columns.width + max(0, grown - (digit.gap - digit.leastGap)), accuracy: 1,
          "\(size): a digit more, from the gap first")
        // How long a signal lasted after its time never widens it: it's sized for the longest, "+ 299 secs".
        func lasting(_ words: [String]) -> SideListColumns {
          SideListColumns.measure(
            scale: size.scale, numbered: true, hours24: list.hours24, unit: "dBm", numbers: [], lasted: words,
            frequencies: [], levels: [])
        }
        XCTAssertEqual(
          lasting(["+ 2 secs", "+ 299 secs", "+ 59 mins"]).width, columns.width, accuracy: 1, "\(size): as wide")
        // A 30 kHz span: five decimals of a megahertz, far longer. Wider at once, and still as other rows come.
        list.update(state(300, 30, from: 900_000_000, span: 30_000))
        XCTAssertEqual(list.shown.entries.last?.megahertz.count, 9, "900.00xxx")
        let wider = list.width
        XCTAssertGreaterThan(wider, width, "\(size): far longer: wider")
        XCTAssertEqual(list.columns.gap(before: 2), list.columns.leastGap, accuracy: 0.01)
        for i in 0..<5 { list.update(state(60 + i * 40, 40 + Double(i))) }
        XCTAssertEqual(list.width, wider, "\(size): 900 MHz rows come, as wide")
        list.clear()
        list.update(state(200, 50))
        XCTAssertEqual(list.width, width, "\(size): cleared, back")
        print(
          "side list \(size): \(Int(width)) wide (\(Int(columns.width)) for the columns and "
            + "\(Int(PeakList.scrollerRoom)) for a scroll bar); columns \(columns.typical.map { Int($0) }), gaps "
            + "\(Int(columns.gap)), least \(String(format: "%.1f", columns.leastGap)); header needs "
            + "\(Int(PeakListView.headerWidth(size, markers: false)))")
      }
      let dBm = SideListColumns.measure(
        scale: 1, numbered: true, hours24: false, unit: "dBm", numbers: [], lasted: [], frequencies: [],
        levels: ["−52"])
      let dBuV = SideListColumns.measure(
        scale: 1, numbered: true, hours24: false, unit: "dBµV", numbers: [], lasted: [], frequencies: [],
        levels: ["105.5"])
      XCTAssertGreaterThanOrEqual(dBuV.widths[3], dBm.widths[3], "dBµV and 105.5: as wide or wider")
      XCTAssertFalse(dBm.sameKind(as: dBuV), "another unit starts afresh")
    }

    /// A sweep that changes only what a row shows (how long its signal has lasted) draws that row again, through its
    /// own model, and doesn't make the list's view again (`PeakList.rowsOnly`): made again on every sweep, the list
    /// went through every row the session had. A new row makes the list again.
    func testASweepThatChangesOnlyARowDrawsThatRowAlone() {
      let list = list(0, order: .time)
      func sweep(_ k: Int, column: Int = 200) -> PeakHold.State {
        var swept = state(column, 0, from: 2_400_000_000, span: 30_000)
        swept.sweep = start.addingTimeInterval(0.75 * Double(k))
        swept.liveTops = [column + 1]
        return swept
      }
      for k in 0..<4 { list.update(sweep(k)) }
      let model = list.rowModel(list.shown.entries[0])  // as its row is drawn
      var listDrawn = 0
      let watch = list.gate.objectWillChange.sink { _ in listDrawn += 1 }
      defer { watch.cancel() }
      for k in 4..<8 { list.update(sweep(k)) }
      XCTAssertEqual(listDrawn, 0, "the list's view isn't made again")
      XCTAssertEqual(PeakLog.lasted(model.entry), "+ 5 secs", "the row's own model follows")
      XCTAssertEqual(PeakLog.lasted(model.entry), PeakLog.lasted(list.shown.entries[0]))
      var two = sweep(8)
      two.liveTops = [201, 301]
      two.rows[301 - graph.left] = 100
      for k in 8..<11 {
        two.sweep = start.addingTimeInterval(0.75 * Double(k))
        list.update(two)
      }
      XCTAssertEqual(list.shown.entries.count, 2)
      XCTAssertGreaterThan(listDrawn, 0, "a new row makes the list again")
    }

    /// A row drawn again alone, through its own model, as sweeps change how long its signal has lasted, is pixel for
    /// pixel the row the whole list made again draws; and it did change, so the row was drawn again.
    func testARowDrawnAloneIsTheListDrawnAgainPictured() throws {
      try XCTSkipUnless(
        ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh sidelist-pictures")
      let list = list(0, order: .time)
      let frozen = Date()
      list.now = { frozen }  // a new row's mark ending draws the list again, on the list's own clock
      func sweep(_ k: Int) -> PeakHold.State {
        var swept = state(200, 0, from: 2_400_000_000, span: 30_000)
        swept.sweep = start.addingTimeInterval(0.75 * Double(k))
        swept.liveTops = [201]
        return swept
      }
      for k in 0..<4 { list.update(sweep(k)) }
      // Sized as the app sizes it (`AppDelegate`), not by what it holds.
      let window = window(list, height: 200)
      let host = NSHostingView(rootView: PeakListView(list: list))
      host.sizingOptions = []
      window.contentView = host
      settle(window)
      func pixels() throws -> Data {
        let picture = try XCTUnwrap(Showcase.picture(of: window))
        return try XCTUnwrap(picture.dataProvider?.data) as Data
      }
      let before = try pixels()
      var listDrawn = 0
      let watch = list.gate.objectWillChange.sink { _ in listDrawn += 1 }
      defer { watch.cancel() }
      for k in 4..<8 {
        list.update(sweep(k))
        settle(window)
      }
      XCTAssertEqual(listDrawn, 0, "the rows alone drawn again")
      let alone = try pixels()
      XCTAssertNotEqual(alone, before, "the row's lasted time drawn again")
      list.objectWillChange.send()  // the whole list made again
      settle(window)
      XCTAssertEqual(try pixels(), alone, "as the whole list made again draws it")
    }

    /// Copies keep the frequency in megahertz to every decimal resolved, whatever unit the list shows, and carry when
    /// the signal was first and last seen, its Duration in seconds and its sweeps. The list's time is when it was first
    /// seen, with how long it lasted after it; copies have the time alone.
    func testCopiesInMegahertzWithTheDuration() {
      let list = list(0, order: .time)
      for k in 0..<5 {
        var swept = state(200, 0, from: 2_400_000_000, span: 30_000)
        swept.sweep = start.addingTimeInterval(0.75 * Double(k))
        swept.liveTops = [201]
        list.update(swept)
      }
      let row = list.shown.entries[0]
      XCTAssertEqual(PeakList.frequencyText(row), "2.400 GHz")
      let cells = list.text([row], header: false).split(separator: "\t", omittingEmptySubsequences: false)
      XCTAssertEqual(cells.count, 8)
      XCTAssertEqual(String(cells[2]), row.megahertz)
      XCTAssertTrue(cells[2].hasPrefix("2400.0"), "megahertz: \(cells[2])")
      XCTAssertEqual(String(cells[6]), "3.0")
      XCTAssertEqual(String(cells[7]), "5")
      XCTAssertFalse(cells[4].isEmpty)
      XCTAssertEqual(PeakLog.lasted(row), "+ 3 secs")
      XCTAssertEqual(String(cells[1]), PeakList.plainSpaces(PeakHold.clock(row.firstSeen!, hours24: list.hours24)))
      let csv = list.shown.csv([row]).split(separator: "\n")[1]
      XCTAssertTrue(csv.hasSuffix(",3.0,5,"), String(csv))
      XCTAssertTrue(csv.contains(",\(row.megahertz),"))
      // Paused and played again: the row's times as they were.
      let seen = (list.shown.entries[0].firstSeen, list.shown.entries[0].lastSeen)
      list.paused = true
      list.paused = false
      XCTAssertEqual(list.shown.entries[0].duration ?? -1, 3.0, accuracy: 1e-6)
      XCTAssertEqual(list.shown.entries[0].firstSeen, seen.0)
      XCTAssertEqual(list.shown.entries[0].lastSeen, seen.1)
    }

    /// The column heads at each text size, dark and light: the arrow on Time both ways, on Frequency and on the level,
    /// and Save 3 Rows.
    func testTheSortedHeadsPictured() throws {
      for size in Self.pictureSizes {
        for (order, reversed) in [(PeakLog.Order.time, false), (.time, true), (.frequency, false), (.level, false)] {
          for dark in [false, true] {
            let list = list(12, order: order, reversed: reversed)
            list.textSize = size
            list.highlighted = Array(list.rows.prefix(3).map(\.id))
            let window = window(list, height: 330)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            settle(window)
            try save(
              try XCTUnwrap(Showcase.picture(of: window)),
              "side-list-sorted-\(order)\(reversed ? "-reversed" : "")-\(size.rawValue)-\(dark ? "dark" : "light")")
          }
        }
      }
    }

    /// The widest rows a text size is sized for, at each size, light and dark: 12:22:22 PM + 299 secs, 7.300 GHz (the
    /// highest a tinySA reaches) and −120.5 dBm whole; + 16 mins whole; + 1 sec; two rows that lasted under a second.
    func testTheWidestRowsPictured() throws {
      var calendar = Calendar.current
      calendar.timeZone = .current
      let noon = calendar.startOfDay(for: Date()).addingTimeInterval(12 * 3600 + 22 * 60 + 22)
      // One span over every row's frequency, a tenth of a dB a row: each row its own column.
      let scale = GraphScale(level0: 0, perRow: -0.2, start: 100_000_000, stop: 7_300_000_000)
      let rows: [(column: Int, hertz: Int64, level: Double)] = [
        (470, 7_300_000_000, -120.5), (200, 2_400_000_000, -48), (60, 915_200_000, -52.5), (40, 433_920_000, -61),
        (400, 5_800_000_000, -70),
      ]
      // Sweeps at 0, 1.2, 299.5 and 999.5 s: the first three rows seen in them as long as they lasted.
      let sweeps: [(TimeInterval, [Int])] = [(0, [0, 1, 2, 3, 4]), (1.2, [0, 1, 2]), (299.5, [0, 1]), (999.5, [1])]
      for size in Self.pictureSizes {
        for dark in [false, true] {
          let list = PeakList()
          list.textSize = size
          list.numbered = true
          list.order = .time
          for (seconds, seen) in sweeps {
            var swept = PeakHold.State(
              graph: graph, rows: Array(repeating: 200, count: graph.right - graph.left), scale: scale,
              peaks: rows.enumerated().map { n, row in
                PeakHold.Peak(
                  number: n + 1, column: row.column, row: 50, frequency: row.hertz, level: row.level, time: noon)
              }, since: noon, window: nil)
            swept.sweep = noon.addingTimeInterval(seconds)
            swept.liveTops = seen.map { rows[$0].column }
            list.update(swept)
          }
          let entries = list.shown.entries
          XCTAssertEqual(entries.map(PeakLog.lasted), ["+ 299 secs", "+ 16 mins", "+ 1 sec", nil, nil])
          XCTAssertEqual(PeakList.frequencyText(entries[0]), "7.300 GHz")
          XCTAssertEqual(entries[0].dBm, "−120.5")
          XCTAssertEqual(list.columns.widths, list.columns.typical, "\(size): the widest rows fit as it is")
          let window = window(list, height: 330)
          window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
          settle(window)
          try save(
            try XCTUnwrap(Showcase.picture(of: window)), "side-list-widest-\(size.rawValue)-\(dark ? "dark" : "light")")
          print("side list \(size): \(Int(list.width)) wide, columns \(list.columns.typical.map { Int($0) })")
        }
      }
    }

    /// The side list, header and rows, at each text size, light and dark: 900 MHz rows, MHz and GHz mixed with how
    /// long some lasted, and without numbers (Labels).
    func testTheListPictured() throws {
      for size in Self.pictureSizes {
        for kind in ["900mhz", "mixed", "labels"] {
          for dark in [false, true] {
            let list = list(kind == "mixed" ? 0 : 12, order: .time)
            if kind == "mixed" {
              // A 900 MHz to 1.2 GHz span: MHz and GHz rows, each signal seen for a run of 0.75 s sweeps of its own.
              let columns = [60, 120, 190, 260, 330, 400]
              let runs = [(0, 1), (0, 2), (2, 5), (5, 30), (8, 9), (10, 100)]  // first sweep seen, and the one after
              for k in 0..<100 {
                var rows: [Int?] = Array(repeating: 200, count: graph.right - graph.left)
                for c in columns { rows[c - graph.left] = 100 }
                let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 1_200_000_000)
                var swept = PeakHold.State(
                  graph: graph, rows: rows, scale: scale,
                  peaks: columns.enumerated().map { n, c in
                    PeakHold.Peak(
                      number: n + 1, column: c, row: 100, frequency: scale.frequency(column: c, of: graph),
                      level: -30 - Double(n * 4), time: start.addingTimeInterval(Double(runs[n].0) * 0.75))
                  }, since: start, window: 60)
                swept.sweep = start.addingTimeInterval(Double(k) * 0.75)
                swept.liveTops = columns.enumerated().filter { n, _ in (runs[n].0..<runs[n].1).contains(k) }.map(\.1)
                list.update(swept)
              }
            }
            list.textSize = size
            list.numbered = kind != "labels"
            let window = window(list, height: 420)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            settle(window)
            try save(
              try XCTUnwrap(Showcase.picture(of: window)), "side-list-\(kind)-\(size.rawValue)-\(dark ? "dark" : "light")")
          }
        }
      }
    }

    /// The text sizes: Small as up to 1.7, Medium and Large wider, every step kept and stopping at the ends.
    func testTheTextSizes() {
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
      for size in Self.pictureSizes {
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
        screen: screen, list: NSHostingView(rootView: PeakListView(list: list)), listWidth: list.width)
      both.listShown = true
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 720 + list.width, height: 480),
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
      XCTAssertEqual(list.text([rows[0]], header: false), "1\t\(t(0))\t900.67\t-30\t\t\t\t", "not measured: empty")
      list.highlighted = rows.map(\.id)
      XCTAssertEqual(list.rowsToCopy(from: rows[1]).map(\.id), rows.map(\.id), "a highlighted row: all of them")
      XCTAssertEqual(
        list.text(list.rowsToCopy(from: rows[1]), header: true),
        "#\tTime\tMHz\tdBm\tFirst seen\tLast seen\tDuration (s)\tSweeps\n1\t\(t(0))\t900.67\t-30\t\t\t\t\n"
          + "2\t\(t(1))\t901.34\t-31\t\t\t\t\n3\t\(t(2))\t902.00\t-32\t\t\t\t")
      XCTAssertEqual(list.frequencies(list.rowsToCopy(from: rows[2])), "900.67\n901.34\n902.00")
      list.highlighted = [rows[0].id]
      XCTAssertEqual(list.rowsToCopy(from: rows[2]).map(\.id), [rows[2].id], "not highlighted: that row alone")
      list.order = .level
      list.highlighted = rows.map(\.id)
      XCTAssertEqual(
        list.rowsToCopy(from: rows[0]).map(\.number), [1, 2, 3], "in the order shown: by level, the strongest first")
      // Labels: no number column.
      list.numbered = false
      XCTAssertEqual(
        list.text([rows[0]], header: true),
        "Time\tMHz\tdBm\tFirst seen\tLast seen\tDuration (s)\tSweeps\n\(t(0))\t900.67\t-30\t\t\t\t")
      // Another level unit.
      let other = PeakList()
      var held = state(120, 0)
      held.unit = "dBmV"
      other.update(held)
      XCTAssertEqual(other.text(other.shown.entries, header: true).split(separator: "\n").first, "#\tTime\tMHz\tdBmV\tFirst seen\tLast seen\tDuration (s)\tSweeps")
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
        "Peak,Time,Frequency (MHz),Level (dBm),First seen,Last seen,Duration (s),Sweeps,Width (MHz)\n"
          + "2,2001-01-01 12:16:41 AM,901.34,-31,,,,,\n3,2001-01-01 12:16:42 AM,902.00,-32,,,,,\n")
      XCTAssertEqual(list.shown.csv(order: .time, timeZone: utc).split(separator: "\n").first,
        "Peak,Time,Frequency (MHz),Level (dBm),First seen,Last seen,Duration (s),Sweeps,Width (MHz)")
      XCTAssertFalse(csv.contains("\u{202F}"))
      // The file's header lines first, on how it was measured, then a blank line and the table.
      let header = list.csvHeader(rule: PeakRule(minimumHeight: 6, relativeHeight: 33)).split(
        separator: "\n", omittingEmptySubsequences: false)
      XCTAssertEqual(header.prefix(2).map { $0.split(separator: ",").first }, ["Start (MHz)", "Stop (MHz)"])
      XCTAssertTrue(header.contains("Minimum height (dB),6"), "\(header)")
      XCTAssertFalse(header.contains { $0.hasPrefix("RBW") }, "no RBW while it isn't known")
      list.rbw = 300_000
      list.sweepTime = 0.535
      let known = list.csvHeader(rule: PeakRule(minimumHeight: 6, relativeHeight: 33))
      XCTAssertTrue(known.contains("RBW (kHz),300\n"), known)
      XCTAssertTrue(known.contains("Sweep time (s),0.535\n"), known)
      list.rbw = 200
      XCTAssertTrue(list.csvHeader().contains("RBW (kHz),0.2\n"))
      XCTAssertTrue(header.contains { $0.hasPrefix("Floor (dBm),") }, "\(header)")
      XCTAssertEqual(header.suffix(2), ["", ""], "a blank line before the table")
      XCTAssertTrue(list.csvFile(rows).hasSuffix(list.csv(rows)))
      // The table has the side list's own columns after the rest: occupancy, the input's warning, and the attenuation
      // check's Origin.
      XCTAssertEqual(
        list.csv(rows).split(separator: "\n").first,
        "Peak,Time,Frequency (MHz),Level (dBm),First seen,Last seen,Duration (s),Sweeps,Width (MHz),"
          + "Occupancy (%),Input warning,Origin")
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
          let header = NSHostingView(rootView: PeakListView(list: list).header.frame(width: list.width))
          heights.append(header.fittingSize.height)
        }
        XCTAssertEqual(heights[0], heights[1], accuracy: 0.5, "\(size): the header's height the same with Save 12 Rows")
        let window = window(list, height: 300)
        settle(window)
        try save(try XCTUnwrap(Showcase.picture(of: window)), "side-list-save-12-rows-\(size.rawValue)")
      }
    }

    /// The highlight goes after a copy, when the list is cleared and when the other list shows, and while there is one, new rows don't move the
    /// list; it follows them again after.
    func testTheHighlightGoes() {
      let list = list(4, order: .time)
      let rows = list.shown.entries
      list.highlighted = rows.prefix(2).map(\.id)
      XCTAssertNil(PeakListView.scroll(.time, reversed: false, list.shown, .rowsCame, pointerOver: false, highlighted: true))
      XCTAssertNotNil(PeakListView.scroll(.time, reversed: false, list.shown, .rowsCame, pointerOver: false, highlighted: false))
      list.copy(list.text(rows, header: false), rows: Array(rows.prefix(2)))
      XCTAssertTrue(list.highlighted.isEmpty, "copied: gone")
      XCTAssertEqual(list.flashing, Set(rows.prefix(2).map(\.id)), "the copied rows flash")
      XCTAssertEqual(NSPasteboard.general.string(forType: .string)?.split(separator: "\n").count, 4)
      list.highlighted = [rows[0].id]
      list.clear()
      XCTAssertTrue(list.highlighted.isEmpty, "cleared: gone")
      list.highlighted = [rows[1].id]
      list.source = .markers
      XCTAssertTrue(list.highlighted.isEmpty, "the markers' list shown: gone (Save said Save 1 Row over No markers)")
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
