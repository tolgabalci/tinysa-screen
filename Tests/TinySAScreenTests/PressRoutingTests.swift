import AppKit
import XCTest

@testable import TinySAScreen

/// A press on the picture where the tinySA would only act once it's let go (its graph, nothing picked up) waits to be
/// a click or a drag: a click taps as it's let go, a drag past 5 points moves the window and sends nothing, and one
/// held still becomes a touch held. A press the tinySA takes at once (a marker, a menu) goes as before. No window is
/// shown: the view is made alone, its window's drag watched.
@MainActor
final class PressRoutingTests: XCTestCase {
  private var view: ScreenView!
  private var taps: [(x: Int, y: Int, released: Bool)] = []
  private var drags: [NSEvent] = []
  private var untappable = 0

  override func setUp() {
    super.setUp()
    _ = NSApplication.shared
    view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))  // the picture at 2 points a pixel
    view.controllable = true
    view.inFront = true
    taps = []
    drags = []
    untappable = 0
    view.onTap = { [unowned self] x, y, released in self.taps.append((x, y, released)) }
    view.dragWindow = { [unowned self] event in self.drags.append(event) }
    view.onUntappable = { [unowned self] in self.untappable += 1 }
  }

  private func mouse(_ type: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }

  private func down(_ point: NSPoint) throws { view.mouseDown(with: try mouse(.leftMouseDown, point)) }
  private func drag(_ point: NSPoint) throws { view.mouseDragged(with: try mouse(.leftMouseDragged, point)) }
  private func up(_ point: NSPoint) throws { view.mouseUp(with: try mouse(.leftMouseUp, point)) }

  private let middle = NSPoint(x: 480, y: 320)  // the screen's pixel 240, 160

  func testAClickThatWaitsTapsAsItsLetGo() throws {
    view.routePress = { _, _ in .waits }
    try down(middle)
    XCTAssertTrue(taps.isEmpty, "nothing on the press")
    try drag(NSPoint(x: 483, y: 323))  // under 5 points
    try up(NSPoint(x: 483, y: 323))
    XCTAssertEqual(taps.map(\.released), [false, true], "a tap as it's let go")
    XCTAssertEqual(taps.first?.x, 240)
    XCTAssertEqual(taps.first?.y, 160)
    XCTAssertTrue(drags.isEmpty)
  }

  func testADragMovesTheWindowAndSendsNothing() throws {
    view.routePress = { _, _ in .waits }
    try down(middle)
    try drag(NSPoint(x: 487, y: 320))
    XCTAssertEqual(drags.count, 1, "the window's drag, from the press")
    XCTAssertEqual(drags.first?.type, .leftMouseDown)
    try drag(NSPoint(x: 520, y: 330))
    try up(NSPoint(x: 520, y: 330))
    XCTAssertTrue(taps.isEmpty, "nothing to the tinySA")
    XCTAssertEqual(drags.count, 1)
  }

  /// A marker or a menu: the tinySA's at once, its drag following, as before.
  func testAPressTheTinySATakesGoesAtOnce() throws {
    view.routePress = { _, _ in .now }
    try down(middle)
    XCTAssertEqual(taps.map(\.released), [false])
    Thread.sleep(forTimeInterval: 0.05)
    try drag(NSPoint(x: 520, y: 320))
    try up(NSPoint(x: 520, y: 320))
    XCTAssertEqual(taps.map(\.released), [false, false, true], "touched, moved, let go")
    XCTAssertEqual(taps[1].x, 260)
    XCTAssertTrue(drags.isEmpty)
  }

  /// While the tinySA is asked whether a marker is under the press, a drag doesn't move the window: a marker's drag
  /// mustn't. No marker: the window moves at the next move. A marker: it's touched, and the drag follows on the tinySA.
  func testADragWaitsForTheAnswer() throws {
    view.routePress = { _, _ in .asks }
    try down(middle)
    try drag(NSPoint(x: 500, y: 320))
    XCTAssertTrue(drags.isEmpty, "not before the answer")
    view.pressAnswered(marker: false)
    try drag(NSPoint(x: 510, y: 320))
    XCTAssertEqual(drags.count, 1)
    XCTAssertTrue(taps.isEmpty)
    try up(NSPoint(x: 510, y: 320))

    try down(middle)
    try drag(NSPoint(x: 500, y: 320))
    view.pressAnswered(marker: true)
    XCTAssertEqual(taps.map(\.released), [false], "a marker: touched where it was pressed")
    XCTAssertEqual(taps.first?.x, 240)
    Thread.sleep(forTimeInterval: 0.05)
    try drag(NSPoint(x: 520, y: 320))
    try up(NSPoint(x: 520, y: 320))
    XCTAssertEqual(taps.map(\.released), [false, false, true])
    XCTAssertEqual(drags.count, 1, "no other window drag")
  }

  func testAClickLetGoBeforeTheAnswerTaps() throws {
    view.routePress = { _, _ in .asks }
    try down(middle)
    try up(middle)
    XCTAssertEqual(taps.map(\.released), [false, true])
    view.pressAnswered(marker: true)  // late: nothing more
    XCTAssertEqual(taps.count, 2)
  }

  /// Held still for half a second: a touch held, as before (the tinySA times a long press from then).
  func testAPressHeldStillIsATouch() throws {
    view.routePress = { _, _ in .waits }
    try down(middle)
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
    XCTAssertEqual(taps.map(\.released), [false], "touched once held still")
    try up(middle)
    XCTAssertEqual(taps.map(\.released), [false, true])
    XCTAssertTrue(drags.isEmpty)
  }

  /// Send Clicks to the tinySA off: a drag moves the window, and a click says why it doesn't tap.
  func testWithClicksOffADragMovesTheWindow() throws {
    view.controllable = false
    view.routePress = { _, _ in XCTFail("not asked"); return .now }
    try down(middle)
    try drag(NSPoint(x: 500, y: 320))
    try up(NSPoint(x: 500, y: 320))
    XCTAssertEqual(drags.count, 1)
    XCTAssertEqual(untappable, 0)
    try down(middle)
    try up(middle)
    XCTAssertEqual(untappable, 1)
    XCTAssertTrue(taps.isEmpty)
  }

  /// The pointer and the pen keep their drags, and a right-click is a long press at once, as before.
  func testThePointerThePenAndARightClickAreAsBefore() throws {
    view.routePress = { _, _ in XCTFail("not asked"); return .waits }
    for tool in [ScreenView.Tool.pointer, .pen] {
      view.tool = tool
      try down(middle)
      try drag(NSPoint(x: 520, y: 320))
      try up(NSPoint(x: 520, y: 320))
    }
    XCTAssertTrue(drags.isEmpty)
    XCTAssertTrue(taps.isEmpty)
    view.tool = .none
    view.rightMouseDown(with: try mouse(.rightMouseDown, middle))
    XCTAssertEqual(taps.map(\.released), [false], "the long press's touch at once")
  }
}
