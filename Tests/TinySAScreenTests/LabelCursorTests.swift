#if DEBUG
  import AppKit
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// The pointer over the picture shows what a click will do: a crosshair where it adds or takes away a custom label
  /// (as `clickLabels`, the click's own decision, says), else the hand. Worked out again only when the pixel, ⌘ or the
  /// held peaks change. Not with a tool on, nor with clicks off. No window is shown.
  @MainActor
  final class LabelCursorTests: XCTestCase {
    func testTheCursorIsTheClicksDecision() {
      _ = NSApplication.shared
      let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))  // 2 points a pixel
      view.controllable = true
      var asked: [(Int, Int, Bool)] = []
      view.clickLabels = { x, y, command in
        asked.append((x, y, command))
        return command || x == 100
      }
      // The pixel at 100, 50 (the screen counts from its top left).
      let at = NSPoint(x: 100 * 2 + 1, y: 640 - 50 * 2 - 1)
      XCTAssertEqual(view.labelCursor(at: at, command: false), .crosshair)
      XCTAssertEqual(asked.count, 1)
      XCTAssertEqual(asked.last?.0, 100)
      XCTAssertEqual(asked.last?.1, 50)
      XCTAssertEqual(view.labelCursor(at: NSPoint(x: at.x + 0.5, y: at.y), command: false), .crosshair)
      XCTAssertEqual(asked.count, 1, "the same pixel: not asked again")
      let off = NSPoint(x: 300 * 2 + 1, y: at.y)
      XCTAssertEqual(view.labelCursor(at: off, command: false), .pointingHand, "no label there: the hand")
      XCTAssertEqual(view.labelCursor(at: off, command: true), .crosshair, "⌘ held: a ⌘-click labels there")
      XCTAssertEqual(asked.count, 3)
      view.showPeaks(nil)
      _ = view.labelCursor(at: off, command: true)
      XCTAssertEqual(asked.count, 4, "the held peaks changed: asked again")
      view.tool = .pen
      XCTAssertNil(view.labelCursor(at: at, command: false), "the pen's own cursor")
      view.tool = .none
      view.controllable = false
      XCTAssertNil(view.labelCursor(at: at, command: false), "clicks off: the arrow, as before")
    }
  }
#endif
