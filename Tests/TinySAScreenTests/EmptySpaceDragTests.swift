import AppKit
import XCTest

@testable import TinySAScreen

/// A drag in the empty space around the picture (above and below it, or beside it, as the window's shape differs from
/// the picture's) moves the window, with any tool and from the click that brings the window forward too, and a click
/// there does nothing. Nothing of the tinySA's is there, so nothing waits for it. The window's resize band stays
/// macOS's. The window here is never shown; its drag is watched (`dragWindow`).
@MainActor
final class EmptySpaceDragTests: XCTestCase {
  private var view: ScreenView!
  private var taps: [(x: Int, y: Int, released: Bool)] = []
  private var drags: [NSEvent] = []
  private var untappable = 0
  private var window: NSWindow!

  /// The view filling a window of `size`: at 960 × 900 the picture (960 × 640) leaves 130 points above and below it, at
  /// 1600 × 800 it leaves 200 points either side.
  private func screen(_ size: NSSize) {
    _ = NSApplication.shared
    window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    view = ScreenView(frame: NSRect(origin: .zero, size: size))
    window.contentView = view
    view.frame = NSRect(origin: .zero, size: size)
    view.controllable = true
    view.inFront = true
    taps = []
    drags = []
    untappable = 0
    view.onTap = { [unowned self] x, y, released in self.taps.append((x, y, released)) }
    view.dragWindow = { [unowned self] event in self.drags.append(event) }
    view.onUntappable = { [unowned self] in self.untappable += 1 }
    view.routePress = { _, _, _ in .waits }
  }

  private func mouse(_ type: NSEvent.EventType, _ point: NSPoint, _ modifiers: NSEvent.ModifierFlags = []) throws
    -> NSEvent
  {
    try XCTUnwrap(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }

  /// Down at `point`, dragged 20 points to the right, let go.
  private func drag(from point: NSPoint, activating: Bool = false) throws {
    let down = try mouse(.leftMouseDown, point)
    if activating { XCTAssertTrue(view.acceptsFirstMouse(for: down)) }
    view.mouseDown(with: down)
    view.mouseDragged(with: try mouse(.leftMouseDragged, NSPoint(x: point.x + 3, y: point.y)))
    view.mouseDragged(with: try mouse(.leftMouseDragged, NSPoint(x: point.x + 20, y: point.y)))
    view.mouseUp(with: try mouse(.leftMouseUp, NSPoint(x: point.x + 20, y: point.y)))
  }

  private func click(_ point: NSPoint, _ modifiers: NSEvent.ModifierFlags = []) throws {
    view.mouseDown(with: try mouse(.leftMouseDown, point, modifiers))
    view.mouseUp(with: try mouse(.leftMouseUp, point, modifiers))
  }

  func testADragAboveOrBelowThePictureMovesTheWindow() throws {
    screen(NSSize(width: 960, height: 900))
    for point in [NSPoint(x: 480, y: 850), NSPoint(x: 480, y: 60), NSPoint(x: 10, y: 60)] {
      try drag(from: point)
    }
    XCTAssertEqual(drags.count, 3, "above, below, and below at the side")
    XCTAssertTrue(taps.isEmpty, "\(taps)")
  }

  func testADragBesideThePictureMovesTheWindow() throws {
    screen(NSSize(width: 1600, height: 800))
    for point in [NSPoint(x: 100, y: 400), NSPoint(x: 1500, y: 400), NSPoint(x: 100, y: 790)] {
      try drag(from: point)
    }
    XCTAssertEqual(drags.count, 3, "left, right, and left at the top")
    XCTAssertTrue(taps.isEmpty)
  }

  /// A click there, let go or held still, sends nothing and says nothing (as clicks off would on the picture).
  func testAClickThereDoesNothing() throws {
    screen(NSSize(width: 960, height: 900))
    try click(NSPoint(x: 480, y: 850))
    view.mouseDown(with: try mouse(.leftMouseDown, NSPoint(x: 480, y: 60)))
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
    view.mouseUp(with: try mouse(.leftMouseUp, NSPoint(x: 480, y: 60)))
    view.mouseDown(with: try mouse(.leftMouseDown, NSPoint(x: 480, y: 60)))
    view.mouseDragged(with: try mouse(.leftMouseDragged, NSPoint(x: 483, y: 61)))  // under 5 points
    view.mouseUp(with: try mouse(.leftMouseUp, NSPoint(x: 483, y: 61)))
    XCTAssertTrue(drags.isEmpty)
    XCTAssertTrue(taps.isEmpty)
    XCTAssertEqual(untappable, 0)
    view.controllable = false
    try click(NSPoint(x: 480, y: 850))
    XCTAssertEqual(untappable, 0, "clicks off: nothing said there either")
    try drag(from: NSPoint(x: 480, y: 850))
    XCTAssertEqual(drags.count, 1, "and a drag moves the window")
  }

  /// The click that brings the window forward, dragged there: the window moves at once; let go, nothing.
  func testTheClickThatBringsTheWindowForwardDragsItThere() throws {
    screen(NSSize(width: 960, height: 900))
    view.inFront = false
    try drag(from: NSPoint(x: 480, y: 850), activating: true)
    XCTAssertEqual(drags.count, 1)
    let down = try mouse(.leftMouseDown, NSPoint(x: 480, y: 60))
    XCTAssertTrue(view.acceptsFirstMouse(for: down))
    view.mouseDown(with: down)
    view.mouseUp(with: try mouse(.leftMouseUp, NSPoint(x: 480, y: 60)))
    XCTAssertEqual(drags.count, 1)
    XCTAssertTrue(taps.isEmpty)
  }

  /// With the pointer or the pen there's nothing for them there either: a drag moves the window. On the picture they
  /// keep their own drags.
  func testWithThePointerOrThePenToo() throws {
    screen(NSSize(width: 960, height: 900))
    for tool in [ScreenView.Tool.pointer, .pen] {
      view.tool = tool
      try drag(from: NSPoint(x: 480, y: 850))
      try drag(from: NSPoint(x: 480, y: 850), activating: true)
      try drag(from: NSPoint(x: 480, y: 450))  // on the picture
    }
    XCTAssertEqual(drags.count, 4, "off the picture, from either click, for each tool")
    XCTAssertTrue(taps.isEmpty)
  }

  /// Within 4 points of the window's left, right and bottom edges it's macOS's resize band: nothing there.
  func testTheResizeBandStaysTheWindows() throws {
    screen(NSSize(width: 1600, height: 800))
    for point in [NSPoint(x: 2, y: 400), NSPoint(x: 1598, y: 400), NSPoint(x: 100, y: 2)] {
      try drag(from: point)
    }
    XCTAssertTrue(drags.isEmpty)
    XCTAssertEqual(view.dragArea, NSRect(x: 4, y: 4, width: 1592, height: 796))
  }

  /// ⌘-click and a right-click there keep what they did: no label, no long press, no drag. A press that ends a replay
  /// still ends it first.
  func testACommandClickARightClickAndTheReplayKeepTheirs() throws {
    screen(NSSize(width: 960, height: 900))
    var labelled = 0
    view.onLabelClick = { _, _ in labelled += 1 }
    try click(NSPoint(x: 480, y: 850), .command)
    view.rightMouseDown(with: try mouse(.rightMouseDown, NSPoint(x: 480, y: 850)))
    view.rightMouseDragged(with: try mouse(.rightMouseDragged, NSPoint(x: 520, y: 850)))
    view.rightMouseUp(with: try mouse(.rightMouseUp, NSPoint(x: 520, y: 850)))
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.longPress + 0.1))
    XCTAssertEqual(labelled, 0)
    XCTAssertTrue(taps.isEmpty)
    XCTAssertTrue(drags.isEmpty)
    var stopped = 0
    view.stopsReplay = {
      stopped += 1
      return true
    }
    try drag(from: NSPoint(x: 480, y: 850))
    XCTAssertEqual(stopped, 1, "the replay ended")
    XCTAssertTrue(drags.isEmpty, "its press is the replay's")
  }
}
