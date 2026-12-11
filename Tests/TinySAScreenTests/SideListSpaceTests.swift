#if DEBUG
  import AppKit
  import SwiftUI
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// The side list's empty space, in both looks, in a window that's never shown: a drag from a press below the last
  /// row or around the header's controls is the window's (watched through `ListSpace.SpaceView.dragWindow`), a click
  /// below the rows takes the highlight away, rows and controls keep their presses, and rows that fill the list leave
  /// no such space.
  extension SideListTests {
    /// Each look in turn.
    private func inBothLooks(_ body: @MainActor (String) throws -> Void) rethrows {
      let look = ToolbarLook.glass
      defer { ToolbarLook.glass = look }
      for glass in [false, true] {
        ToolbarLook.glass = glass
        try body(glass ? "glass" : "own")
      }
    }

    private func spaces(in view: NSView) -> [ListSpace.SpaceView] {
      (view as? ListSpace.SpaceView).map { [$0] } ?? view.subviews.flatMap(spaces)
    }

    /// What a press at a point of the list (from its top left) lands on.
    private func hit(_ window: NSWindow, _ x: CGFloat, _ y: CGFloat) -> NSView? {
      guard let host = window.contentView, let above = host.superview else { return nil }
      let point = NSPoint(x: x, y: host.isFlipped ? y : host.bounds.height - y)
      return host.hitTest(above.convert(point, from: host))
    }

    private func mouse(_ type: NSEvent.EventType, _ window: NSWindow, _ point: NSPoint, at time: TimeInterval? = nil)
      throws -> NSEvent
    {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: time ?? ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// A press in the middle of `space` dragged 3 points, then 20: the mouse-downs its drag gave the window.
    private func drag(_ space: ListSpace.SpaceView, _ window: NSWindow, activating: Bool = false) throws -> [NSEvent] {
      var drags: [NSEvent] = []
      space.dragWindow = { drags.append($0) }
      defer { space.dragWindow = nil }
      let from = space.convert(NSPoint(x: space.bounds.midX, y: space.bounds.midY), to: nil)
      let down = try mouse(.leftMouseDown, window, from)
      if activating { XCTAssertTrue(space.acceptsFirstMouse(for: down)) }
      space.mouseDown(with: down)
      space.mouseDragged(with: try mouse(.leftMouseDragged, window, NSPoint(x: from.x + 3, y: from.y)))
      XCTAssertTrue(drags.isEmpty, "3 points isn't a drag yet")
      space.mouseDragged(with: try mouse(.leftMouseDragged, window, NSPoint(x: from.x + 20, y: from.y)))
      space.mouseDragged(with: try mouse(.leftMouseDragged, window, NSPoint(x: from.x + 40, y: from.y)))
      space.mouseUp(with: try mouse(.leftMouseUp, window, NSPoint(x: from.x + 40, y: from.y)))
      XCTAssertTrue(drags.allSatisfy { $0 === down }, "the window moves from the press's own mouse-down")
      return drags
    }

    private func click(_ space: ListSpace.SpaceView, _ window: NSWindow, activating: Bool = false) throws -> [NSEvent] {
      var drags: [NSEvent] = []
      space.dragWindow = { drags.append($0) }
      defer { space.dragWindow = nil }
      let at = space.convert(NSPoint(x: space.bounds.midX, y: space.bounds.midY), to: nil)
      let down = try mouse(.leftMouseDown, window, at)
      if activating { _ = space.acceptsFirstMouse(for: down) }
      space.mouseDown(with: down)
      space.mouseUp(with: try mouse(.leftMouseUp, window, at))
      return drags
    }

    /// Below the last row, where the rows don't fill the list: the space begins where the rows end and runs to the
    /// list's bottom, a drag from it is the window's, a click takes the highlight away, and the click that brings the
    /// window forward moves the window but leaves the highlight.
    func testADragBelowTheLastRowMovesTheWindow() throws {
      try inBothLooks { look in
        for size in SideListTextSize.allCases {
          let list = list(3, order: .time)
          list.textSize = size
          let window = window(list, height: 700)
          let host = try XCTUnwrap(window.contentView)
          let space = try XCTUnwrap(spaces(in: host).first { $0.place == "below the rows" }, "\(look) \(size)")
          let scroll = try XCTUnwrap(scrollView(in: host))
          let rows = try XCTUnwrap(scroll.documentView).frame.height
          XCTAssertEqual(rows, PeakListView.rowsHeight(count: 3, size: size), accuracy: 1, "\(look) \(size): the rows' height")
          XCTAssertEqual(space.frame.height, scroll.frame.height - rows, accuracy: 1.5, "\(look) \(size): all that's empty")
          let inList = space.convert(space.bounds, to: host)
          XCTAssertEqual(host.isFlipped ? inList.maxY : inList.minY, host.isFlipped ? host.bounds.maxY : 0, accuracy: 0.5)
          // A press there lands on it, across the list and down to its bottom.
          let top = host.bounds.height - space.frame.height
          for (x, y) in [(20, top + 3), (list.width / 2, top + 40), (list.width - 20, host.bounds.height - 8)] {
            XCTAssertTrue(hit(window, x, y) === space, "\(look) \(size): a press at \(x) \(y)")
          }
          XCTAssertEqual(try drag(space, window).count, 1, "\(look) \(size): one drag of the window")
          list.highlighted = [list.rows[0].id]
          XCTAssertEqual(try click(space, window).count, 0, "\(look) \(size): a click moves nothing")
          XCTAssertTrue(list.highlighted.isEmpty, "\(look) \(size): a click takes the highlight away")
          list.highlighted = [list.rows[0].id]
          XCTAssertEqual(try click(space, window, activating: true).count, 0)
          XCTAssertEqual(list.highlighted.count, 1, "\(look) \(size): the click that brings the window forward only does that")
          XCTAssertEqual(try drag(space, window, activating: true).count, 1, "\(look) \(size): a drag from it moves the window")
          XCTAssertEqual(list.highlighted.count, 1, "\(look) \(size): a drag leaves the highlight")
        }
      }
    }

    /// A press on a row, between two rows, or in the room above the first and below the last is the rows': it lands
    /// in the scroll view's own content, as before, never on the empty space, so the rows' drag and click get it and
    /// nothing can move the window from it. (The rows' highlighting drag is SwiftUI's, which a window that's never
    /// shown doesn't run: it's checked on the screen.)
    func testAPressOnARowIsTheRows() throws {
      try inBothLooks { look in
        for count in [1, 5] {
          let list = list(count, order: .time)
          let window = window(list, height: 700)
          let host = try XCTUnwrap(window.contentView)
          let scroll = try XCTUnwrap(scrollView(in: host))
          let document = try XCTUnwrap(scroll.documentView)
          let top = host.bounds.height - scroll.frame.height
          let rows = document.frame.height
          XCTAssertNotNil(hit(window, list.width / 2, top + rows / 2), "\(look): a row takes its press")
          for y in stride(from: top + 0.5, to: top + rows - 0.5, by: 1) {
            for x in [4, list.width / 2, list.width - 4] {
              // Nothing takes a press in the margin beside a row, as before.
              guard let taker = hit(window, x, y) else { continue }
              XCTAssertFalse(taker is ListSpace.SpaceView, "\(look): a press at \(x) \(y), among \(count) rows")
              XCTAssertTrue(taker.isDescendant(of: document), "\(look): a press at \(x) \(y) is the rows', not \(type(of: taker))")
            }
          }
          // Right below them, it's the space.
          XCTAssertTrue(hit(window, list.width / 2, top + rows + 2) is ListSpace.SpaceView, "\(look): below \(count) rows")
        }
      }
    }

    /// The header's row at a point across it: what a press lands on, as runs of the empty space and of what isn't.
    private func headerRuns(_ window: NSWindow, _ list: PeakList) -> [(space: Bool, from: Int, to: Int)] {
      var runs: [(space: Bool, from: Int, to: Int)] = []
      let y = (8 + HeaderControlStyle.height / 2) * list.textSize.scale
      for x in 0..<Int(list.width) {
        let space = hit(window, CGFloat(x) + 0.5, y) is ListSpace.SpaceView
        if runs.last?.space == space { runs[runs.count - 1].to = x } else { runs.append((space, x, x)) }
      }
      return runs
    }

    /// The header: its buttons and menus take their presses (Pause, Number of peaks, Peak hold time and Save, or Play
    /// and Save while paused), and everything else in its row is empty space whose drag is the window's, the title
    /// and the Paused tag with it. A click there does nothing.
    func testTheHeadersGapsMoveTheWindow() throws {
      try inBothLooks { look in
        for size in SideListTextSize.allCases {
          for paused in [false, true] {
            let list = list(3, order: .time)
            list.textSize = size
            list.paused = paused
            let window = window(list, height: 500)
            let host = try XCTUnwrap(window.contentView)
            let runs = headerRuns(window, list)
            let controls = runs.filter { !$0.space && $0.to - $0.from >= 8 }
            let name = "\(look) \(size) \(paused ? "paused" : "running")"
            print("space header \(name):", runs.map { "\($0.space ? "space" : "control") \($0.from)–\($0.to)" }.joined(separator: ", "))
            XCTAssertEqual(controls.count, paused ? 2 : 4, "\(name): the controls that keep their presses")
            XCTAssertTrue(runs.first?.space == true && runs.last?.space == true, "\(name): space at both ends")
            // The title is at the left, before the first control, and the widest space is before Save.
            let first = try XCTUnwrap(controls.first)
            XCTAssertGreaterThan(CGFloat(first.from), 40 * size.scale, "\(name): the title is the space's")
            let save = try XCTUnwrap(controls.last)
            let before = try XCTUnwrap(runs.last { $0.space && $0.to < save.from })
            XCTAssertGreaterThanOrEqual(CGFloat(before.to - before.from + 1), 5, "\(name): room before Save")
            // Above and below the controls, in the header's own padding, it's all space.
            for x in stride(from: CGFloat(6), to: list.width - 6, by: 9) {
              XCTAssertTrue(hit(window, x, 3 * size.scale) is ListSpace.SpaceView, "\(name): above the controls at \(x)")
            }
            let space = try XCTUnwrap(spaces(in: host).first { $0.place == "header" }, name)
            XCTAssertTrue(hit(window, CGFloat(before.from + before.to) / 2 + 0.5, (8 + HeaderControlStyle.height / 2) * size.scale) === space)
            XCTAssertEqual(try drag(space, window).count, 1, "\(name): one drag of the window")
            list.highlighted = [list.rows[0].id]
            XCTAssertEqual(try click(space, window).count, 0, "\(name): a click moves nothing")
            XCTAssertEqual(list.highlighted.count, 1, "\(name): a click in the header leaves the highlight")
            // The column heads below stay as they are.
            XCTAssertFalse(hit(window, list.width / 2, (16 + HeaderControlStyle.height + 12) * size.scale) is ListSpace.SpaceView, name)
          }
        }
      }
    }

    /// Rows that fill the list leave no empty space below them, whatever shows of them, and the space comes and goes
    /// as rows come and the window changes size. A list with no rows is all space.
    func testAFullListHasNoSpaceBelowItsRows() throws {
      XCTAssertEqual(PeakListView.spaceBelowRows(count: 40, size: .small, shown: 400), 0)
      XCTAssertEqual(PeakListView.spaceBelowRows(count: 2, size: .small, shown: 400), 400 - 2 * 23 - 4)
      try inBothLooks { look in
        let list = list(40, order: .time)
        let window = window(list, height: 400)
        let host = try XCTUnwrap(window.contentView)
        @MainActor func below() -> ListSpace.SpaceView? { spaces(in: host).first { $0.place == "below the rows" && $0.window != nil } }
        XCTAssertNil(below(), "\(look): 40 rows fill a list 400 points tall")
        let scroll = try XCTUnwrap(scrollView(in: host))
        let top = host.bounds.height - scroll.frame.height
        for y in stride(from: top + 1, to: host.bounds.height - 1, by: 3) {
          XCTAssertFalse(hit(window, list.width / 2, y) is ListSpace.SpaceView, "\(look): a press at \(y) of a full list")
        }
        // Scrolled to its top, it's still full.
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        settle(window)
        XCTAssertNil(below(), "\(look): scrolled to the top")
        XCTAssertFalse(hit(window, list.width / 2, host.bounds.height - 6) is ListSpace.SpaceView)
        // A window tall enough for all of them has the space again.
        let rows = PeakListView.rowsHeight(count: list.rows.count, size: list.textSize)
        window.setContentSize(NSSize(width: list.width, height: top + rows + 120))
        settle(window)
        let space = try XCTUnwrap(below(), "\(look): a taller window")
        XCTAssertEqual(space.frame.height, 120, accuracy: 2, "\(look): the space under 40 rows")
        XCTAssertTrue(hit(window, list.width / 2, host.bounds.height - 60) === space)
        // Rows that come take it.
        let before = list.rows.count
        for i in 0..<4 { list.update(state(60 + i * 20, Double(100 + i), level: -35, number: 1)) }
        settle(window)
        let more = list.rows.count - before
        XCTAssertGreaterThan(more, 0)
        let after = below()
        XCTAssertEqual(after?.frame.height ?? 0, max(0, 120 - CGFloat(more) * (rows - 4 * list.textSize.scale) / CGFloat(before)), accuracy: 2.5, "\(look): \(more) more rows")
      }
      // No rows: the whole of the list under the column heads.
      try inBothLooks { look in
        let list = PeakList()
        let window = window(list, height: 400)
        let host = try XCTUnwrap(window.contentView)
        let space = try XCTUnwrap(spaces(in: host).first { $0.place == "no rows" }, look)
        XCTAssertTrue(hit(window, list.width / 2, 300) === space, "\(look): a press on No peaks")
        XCTAssertEqual(try drag(space, window).count, 1, look)
      }
    }
  }
#endif
