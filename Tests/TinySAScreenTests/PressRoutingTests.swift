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

  private func mouse(
    _ type: NSEvent.EventType, _ point: NSPoint, _ modifiers: NSEvent.ModifierFlags = []
  ) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }

  private func down(_ point: NSPoint) throws { view.mouseDown(with: try mouse(.leftMouseDown, point)) }
  private func drag(_ point: NSPoint) throws { view.mouseDragged(with: try mouse(.leftMouseDragged, point)) }
  private func up(_ point: NSPoint) throws { view.mouseUp(with: try mouse(.leftMouseUp, point)) }

  private let middle = NSPoint(x: 480, y: 320)  // the screen's pixel 240, 160

  func testAClickThatWaitsTapsAsItsLetGo() throws {
    view.routePress = { _, _, _ in .waits }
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
    view.routePress = { _, _, _ in .waits }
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
    view.routePress = { _, _, _ in .now }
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
    view.routePress = { _, _, _ in .asks }
    try down(middle)
    try drag(NSPoint(x: 500, y: 320))
    XCTAssertTrue(drags.isEmpty, "not before the answer")
    view.pressAnswered(marker: false, press: view.pressNumber)
    try drag(NSPoint(x: 510, y: 320))
    XCTAssertEqual(drags.count, 1)
    XCTAssertTrue(taps.isEmpty)
    try up(NSPoint(x: 510, y: 320))

    try down(middle)
    try drag(NSPoint(x: 500, y: 320))
    view.pressAnswered(marker: true, press: view.pressNumber)
    XCTAssertEqual(taps.map(\.released), [false], "a marker: touched where it was pressed")
    XCTAssertEqual(taps.first?.x, 240)
    Thread.sleep(forTimeInterval: 0.05)
    try drag(NSPoint(x: 520, y: 320))
    try up(NSPoint(x: 520, y: 320))
    XCTAssertEqual(taps.map(\.released), [false, false, true])
    XCTAssertEqual(drags.count, 1, "no other window drag")
  }

  /// Asked, but beyond every marker point last known: a drag moves the window at once, and an answer after it does
  /// nothing. A marker found under a press not yet moved is touched all the same, and the drag follows on the tinySA.
  func testBeyondEveryMarkerKnownADragMovesTheWindowWhileAsked() throws {
    view.routePress = { _, _, _ in .waitsAsking }
    try down(middle)
    try drag(NSPoint(x: 500, y: 320))
    XCTAssertEqual(drags.count, 1, "at once, before the answer")
    view.pressAnswered(marker: true, press: view.pressNumber)  // late: the window's drag already
    try up(NSPoint(x: 500, y: 320))
    XCTAssertTrue(taps.isEmpty, "\(taps)")

    try down(middle)
    view.pressAnswered(marker: true, press: view.pressNumber)
    XCTAssertEqual(taps.map(\.released), [false], "a marker under it after all: touched where it was pressed")
    Thread.sleep(forTimeInterval: 0.05)
    try drag(NSPoint(x: 520, y: 320))
    try up(NSPoint(x: 520, y: 320))
    XCTAssertEqual(taps.map(\.released), [false, false, true])
    XCTAssertEqual(drags.count, 1, "no other window drag")

    try down(middle)
    view.pressAnswered(marker: false, press: view.pressNumber)
    try up(middle)
    XCTAssertEqual(taps.map(\.released), [false, false, true, false, true], "none: a click taps as it's let go")
  }

  /// The click that brings the window forward, beyond every marker known while asked: its drag moves the window at
  /// once; a marker found under it before it moves is the tinySA's drag.
  func testTheClickThatBringsTheWindowForwardBeyondEveryMarkerKnownMovesIt() throws {
    view.routePress = { _, _, _ in .waitsAsking }
    try activatingDown(middle)
    try drag(NSPoint(x: 500, y: 320))
    try up(NSPoint(x: 500, y: 320))
    XCTAssertEqual(drags.count, 1)
    XCTAssertTrue(taps.isEmpty)

    try activatingDown(middle)
    view.pressAnswered(marker: true, press: view.pressNumber)
    XCTAssertTrue(taps.isEmpty, "not moved yet: nothing")
    try drag(NSPoint(x: 500, y: 320))
    try up(NSPoint(x: 500, y: 320))
    XCTAssertEqual(taps.map(\.released), [false, true], "dragged: the marker touched")
    XCTAssertEqual(drags.count, 1)
  }

  /// An answer names its press: one for a press let go meanwhile (its tap sent) does nothing to the next press, which
  /// waits for its own.
  func testAnAnswerForAnEarlierPressIsDropped() throws {
    view.routePress = { _, _, _ in .asks }
    try down(middle)
    let first = view.pressNumber
    try up(middle)
    XCTAssertEqual(taps.map(\.released), [false, true], "let go before its answer: tapped")
    try down(middle)
    XCTAssertTrue(view.awaitsAnswer(view.pressNumber))
    XCTAssertFalse(view.awaitsAnswer(first))
    view.pressAnswered(marker: true, press: first)
    XCTAssertEqual(taps.count, 2, "not touched by the first one's answer")
    try drag(NSPoint(x: 500, y: 320))
    XCTAssertTrue(drags.isEmpty, "still waiting for its own")
    view.pressAnswered(marker: false, press: view.pressNumber)
    try drag(NSPoint(x: 510, y: 320))
    XCTAssertEqual(drags.count, 1)
    try up(NSPoint(x: 510, y: 320))
    XCTAssertEqual(taps.count, 2)
  }

  /// A press the window claims (Custom Span's start frequency): a click makes its click; dragged past 5 points, it
  /// moves the window instead, and makes none.
  func testADragFromAClaimedPressMovesTheWindow() throws {
    var clicks = 0
    view.claimsPress = { _, _ in "Custom Span" }
    view.onClaimedClick = { clicks += 1 }
    view.routePress = { _, _, _ in .waits }
    try down(middle)
    try up(middle)
    XCTAssertEqual(clicks, 1, "a click: Custom Span")
    try down(middle)
    try drag(NSPoint(x: 483, y: 321))
    XCTAssertTrue(drags.isEmpty, "not past 5 points yet")
    try drag(NSPoint(x: 500, y: 320))
    try drag(NSPoint(x: 520, y: 320))
    XCTAssertEqual(drags.count, 1, "the window's drag, once")
    try up(NSPoint(x: 520, y: 320))
    XCTAssertEqual(clicks, 1, "no Custom Span")
    XCTAssertTrue(taps.isEmpty)
  }

  func testAClickLetGoBeforeTheAnswerTaps() throws {
    view.routePress = { _, _, _ in .asks }
    try down(middle)
    try up(middle)
    XCTAssertEqual(taps.map(\.released), [false, true])
    view.pressAnswered(marker: true, press: view.pressNumber)  // late: nothing more
    XCTAssertEqual(taps.count, 2)
  }

  /// Held still for half a second: a touch held, as before (the tinySA times a long press from then).
  func testAPressHeldStillIsATouch() throws {
    view.routePress = { _, _, _ in .waits }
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
    view.routePress = { _, _, _ in XCTFail("not asked"); return .now }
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
    view.routePress = { _, _, _ in XCTFail("not asked"); return .waits }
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

  /// A right-click let go before its half second, then a press held still: the right-click's touch is let go before
  /// the press's touch goes down, and its release due later doesn't let go of the newer touch.
  func testARightClicksLateReleaseLeavesANewerTouch() throws {
    view.routePress = { _, _, _ in .waits }
    let other = NSPoint(x: 600, y: 320)  // the screen's pixel 300, 160
    view.rightMouseDown(with: try mouse(.rightMouseDown, middle))
    view.rightMouseUp(with: try mouse(.rightMouseUp, middle))
    XCTAssertEqual(taps.map(\.released), [false], "its release due later")
    try down(other)
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
    XCTAssertEqual(taps.map { [$0.x, $0.released ? 1 : 0] }, [[240, 0], [240, 1], [300, 0]], "the older let go first")
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.longPress))
    XCTAssertEqual(taps.count, 3, "its late release called off")
    try up(other)
    XCTAssertEqual(taps.last.map { [$0.x, $0.released ? 1 : 0] }, [300, 1])
  }

  /// A sheet over the window, or another window in front, while a press waits: it's dropped, sending nothing, not
  /// touched half a second later; a touch still down (a marker's drag) is let go there.
  func testASheetOrAnotherWindowEndsThePressUnderWay() throws {
    view.routePress = { _, _, _ in .waits }
    try down(middle)
    view.pressesEnd("a sheet over the window")
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
    try up(middle)
    XCTAssertTrue(taps.isEmpty, "\(taps)")
    view.routePress = { _, _, _ in .picksUp }
    try down(middle)
    try drag(NSPoint(x: 520, y: 320))
    view.pressesEnd("the window isn't the key one now")
    XCTAssertEqual(taps.map(\.released), [false, false, true], "touched, dragged, let go")
    try up(NSPoint(x: 520, y: 320))
    XCTAssertEqual(taps.count, 3, "nothing more as the button comes up elsewhere")
    // Told by its window (never shown): another window became the key one.
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = view
    view.routePress = { _, _, _ in .waits }
    try down(middle)
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
    XCTAssertEqual(taps.count, 3, "dropped, not touched")
  }

  /// A press the window kept (stopping a replay) whose mouse-up never came, as a sheet or another window took it: the
  /// next click taps as it's let go, not swallowed, and leaves no touch down.
  func testAPressKeptWithoutItsMouseUpLeavesTheNextClickBe() throws {
    view.routePress = { _, _, _ in .waits }
    var replaying = true
    view.stopsReplay = { replaying }
    try down(middle)
    replaying = false
    view.pressesEnd("a sheet over the window")
    try down(middle)
    try up(middle)
    XCTAssertEqual(taps.map(\.released), [false, true], "the click, tapped")
    replaying = true
    try down(middle)  // no mouse-up, no word from the window
    replaying = false
    try down(middle)
    try up(middle)
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
    XCTAssertEqual(taps.map(\.released), [false, true, false, true], "tapped again, nothing left down")
  }

  /// ⌘ with a right-click touches nothing: ⌘ is for labels by hand, which a right-click doesn't add either.
  func testACommandRightClickNeverTouches() throws {
    var labelled = 0
    view.onLabelClick = { _, _ in labelled += 1 }
    view.rightMouseDown(with: try mouse(.rightMouseDown, middle, .command))
    view.rightMouseUp(with: try mouse(.rightMouseUp, middle, .command))
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.longPress + 0.1))
    XCTAssertTrue(taps.isEmpty, "\(taps)")
    XCTAssertEqual(labelled, 0)
  }

  // MARK: The click that brings the window forward

  /// The click that brings the window forward, as AppKit gives it with real events: asked about first
  /// (`acceptsFirstMouse`), when macOS has made the app active already, so the app and the window are in front.
  private func activatingDown(_ point: NSPoint, _ modifiers: NSEvent.ModifierFlags = []) throws {
    view.inFront = true
    let event = try mouse(.leftMouseDown, point, modifiers)
    XCTAssertTrue(view.acceptsFirstMouse(for: event), "the view's, so a drag can act")
    view.mouseDown(with: event)
  }

  /// Let go, or held still: nothing but the window brought forward, on a marker or elsewhere, clicks on or off.
  func testTheClickThatBringsTheWindowForwardSendsNothingUnlessDragged() throws {
    var asked: [Bool] = []
    for route in [ScreenView.PressRoute.picksUp, .waits, .now] {
      view.routePress = { _, _, activating in
        asked.append(activating)
        return route
      }
      try activatingDown(middle)
      try up(middle)
      try activatingDown(middle)
      RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
      try up(middle)
    }
    XCTAssertTrue(taps.isEmpty, "\(taps)")
    XCTAssertTrue(drags.isEmpty)
    XCTAssertEqual(Set(asked), [true], "asked as the click that brings it forward")
    view.controllable = false
    try activatingDown(middle)
    try up(middle)
    XCTAssertEqual(untappable, 0, "clicks off: not even why it can't tap")
    view.controllable = true
    view.inFront = false
    view.rightMouseDown(with: try mouse(.rightMouseDown, middle))
    view.rightMouseUp(with: try mouse(.rightMouseUp, middle))
    try activatingDown(middle, .control)
    try up(middle)
    XCTAssertTrue(taps.isEmpty, "a right-click or a Control-click: a long press, nothing")
  }

  /// Dragged from a marker or the trigger line: their drag, touched where it went down only once it's moved past 5
  /// points, then the moves, then the release.
  func testDraggedFromAMarkerItDragsIt() throws {
    view.routePress = { _, _, _ in .picksUp }
    try activatingDown(middle)
    try drag(NSPoint(x: 483, y: 320))
    XCTAssertTrue(taps.isEmpty, "under 5 points: nothing yet")
    try drag(NSPoint(x: 490, y: 320))
    XCTAssertEqual(taps.map(\.released), [false])
    XCTAssertEqual(taps.first?.x, 240, "touched where it went down")
    Thread.sleep(forTimeInterval: 0.05)
    try drag(NSPoint(x: 520, y: 320))
    try up(NSPoint(x: 520, y: 320))
    XCTAssertEqual(taps.map(\.released), [false, false, true])
    XCTAssertEqual(taps[1].x, 260)
    XCTAssertTrue(drags.isEmpty)
  }

  /// Dragged elsewhere on the graph: the window's drag, nothing sent, clicks on or off (and with a feeder or a program
  /// holding the tinySA, where what the tinySA would take isn't offered: `.waits`).
  func testDraggedElsewhereItMovesTheWindow() throws {
    for (route, controllable) in [(ScreenView.PressRoute.waits, true), (.now, false), (.picksUp, false)] {
      view.routePress = { _, _, _ in route }
      view.controllable = controllable
      try activatingDown(middle)
      try drag(NSPoint(x: 500, y: 330))
      try up(NSPoint(x: 500, y: 330))
    }
    XCTAssertEqual(drags.count, 3)
    XCTAssertTrue(drags.allSatisfy { $0.type == .leftMouseDown })
    XCTAssertTrue(taps.isEmpty)
  }

  /// Dragged on a menu, a form or a keypad (the tinySA takes a press there at once): the tinySA's drag, as in the window
  /// in front, touched where it went down once it's moved past 5 points, so a value slides.
  func testDraggedOnAMenuItGoesToTheTinySA() throws {
    view.routePress = { _, _, _ in .now }
    try activatingDown(middle)
    try drag(NSPoint(x: 484, y: 322))
    XCTAssertTrue(taps.isEmpty, "under 5 points: nothing yet")
    try drag(NSPoint(x: 480, y: 340))
    XCTAssertEqual(taps.map(\.released), [false])
    XCTAssertEqual(taps.first?.x, 240)
    XCTAssertEqual(taps.first?.y, 160, "touched where it went down")
    Thread.sleep(forTimeInterval: 0.05)
    try drag(NSPoint(x: 480, y: 380))
    try up(NSPoint(x: 480, y: 380))
    XCTAssertEqual(taps.map(\.released), [false, false, true], "slid, then let go")
    XCTAssertTrue(drags.isEmpty)
    // Let go without moving: still nothing.
    try activatingDown(middle)
    try up(middle)
    XCTAssertEqual(taps.count, 3)
  }

  /// Markers the picture can't show, asked of the tinySA: a drag waits for the answer; a marker is touched where the
  /// press went down, none moves the window at the next move. An answer before any move touches nothing yet.
  func testDraggedWhileTheTinySAIsAskedItWaits() throws {
    view.routePress = { _, _, _ in .asks }
    try activatingDown(middle)
    try drag(NSPoint(x: 500, y: 320))
    XCTAssertTrue(taps.isEmpty && drags.isEmpty)
    view.pressAnswered(marker: true, press: view.pressNumber)
    XCTAssertEqual(taps.map(\.released), [false])
    try up(NSPoint(x: 500, y: 320))
    XCTAssertEqual(taps.map(\.released), [false, true])

    try activatingDown(middle)
    view.pressAnswered(marker: true, press: view.pressNumber)
    XCTAssertEqual(taps.count, 2, "not moved yet: nothing")
    try drag(NSPoint(x: 500, y: 320))
    XCTAssertEqual(taps.map(\.released), [false, true, false], "dragged: the marker touched")
    try up(NSPoint(x: 500, y: 320))

    try activatingDown(middle)
    try drag(NSPoint(x: 500, y: 320))
    view.pressAnswered(marker: false, press: view.pressNumber)
    try drag(NSPoint(x: 510, y: 320))
    try up(NSPoint(x: 510, y: 320))
    XCTAssertEqual(drags.count, 1)
    XCTAssertEqual(taps.count, 4)
  }

  /// The pen and the pointer: a stroke, or the pointer, once it's dragged; let go at once, no stroke and no ring.
  func testWithThePenOrThePointerADragDrawsOrPoints() throws {
    view.routePress = { _, _, _ in XCTFail("not asked"); return .waits }
    view.tool = .pen
    try activatingDown(middle)
    try up(middle)
    XCTAssertEqual(view.strokesBegun, 0)
    try activatingDown(middle)
    try drag(NSPoint(x: 483, y: 320))
    XCTAssertEqual(view.strokesBegun, 0, "under 5 points")
    try drag(NSPoint(x: 500, y: 320))
    try up(NSPoint(x: 500, y: 320))
    XCTAssertEqual(view.strokesBegun, 1, "drawn from where it went down")
    view.tool = .pointer
    try activatingDown(middle)
    try up(middle)
    XCTAssertEqual(view.ringsDrawn, 0, "no ring")
    try down(middle)
    XCTAssertEqual(view.ringsDrawn, 1, "in front: the ring")
    try up(middle)
    XCTAssertTrue(taps.isEmpty)
    XCTAssertTrue(drags.isEmpty)
  }

  /// A note or the replay: nothing at all, as before (the replay isn't stopped).
  func testOnANoteOrTheReplayNothing() throws {
    var stopped = 0
    view.stopsReplay = {
      stopped += 1
      return true
    }
    view.replaying = { true }
    view.routePress = { _, _, _ in .waits }
    try activatingDown(middle)
    try drag(NSPoint(x: 520, y: 320))
    try up(NSPoint(x: 520, y: 320))
    XCTAssertEqual(stopped, 0, "the replay goes on")
    XCTAssertTrue(drags.isEmpty)
    XCTAssertTrue(taps.isEmpty)
  }

  /// A ⌘-click labels the peak there by hand: never a tap nor the window's drag, clicks on or off. With the pen on,
  /// it's the pen's.
  func testACommandClickLabelsAndNeverTaps() throws {
    var labelled: [(x: Int, y: Int)] = []
    view.onLabelClick = { labelled.append(($0, $1)) }
    view.routePress = { _, _, _ in XCTFail("not asked"); return .waits }
    view.mouseDown(with: try mouse(.leftMouseDown, middle, .command))
    view.mouseDragged(with: try mouse(.leftMouseDragged, NSPoint(x: 520, y: 330), .command))
    view.mouseUp(with: try mouse(.leftMouseUp, NSPoint(x: 520, y: 330), .command))
    XCTAssertEqual(labelled.map(\.x), [240])
    XCTAssertEqual(labelled.map(\.y), [160])
    XCTAssertTrue(taps.isEmpty)
    XCTAssertTrue(drags.isEmpty)
    view.controllable = false
    view.mouseDown(with: try mouse(.leftMouseDown, middle, .command))
    view.mouseUp(with: try mouse(.leftMouseUp, middle, .command))
    XCTAssertEqual(labelled.count, 2, "clicks off too")
    XCTAssertEqual(untappable, 0)
    view.controllable = true
    try activatingDown(middle, .command)
    try up(middle)
    XCTAssertEqual(labelled.count, 3, "the click that brings the window forward too")
    view.tool = .pen
    view.mouseDown(with: try mouse(.leftMouseDown, middle, .command))
    view.mouseUp(with: try mouse(.leftMouseUp, middle, .command))
    XCTAssertEqual(labelled.count, 3, "the pen's")
  }

  /// A plain click let go is asked about a custom label first (`onPlainClick`), at its pixel, and isn't tapped when one
  /// was added or taken away; tapped as before when not. A drag, a press held still, the click that brings the window
  /// forward, a Control-click, a right-click and a press the tinySA takes at once never ask. With clicks off, a click
  /// asks too, and a long press doesn't.
  func testAPlainClickLabelsInPlaceOfTheTap() throws {
    var asked: [(x: Int, y: Int)] = []
    var labels = true
    view.onPlainClick = { x, y in
      asked.append((x, y))
      return labels
    }
    view.routePress = { _, _, _ in .waits }
    try down(middle)
    try up(middle)
    XCTAssertEqual(asked.map(\.x), [240])
    XCTAssertEqual(asked.map(\.y), [160])
    XCTAssertTrue(taps.isEmpty, "labelled: not tapped")
    labels = false
    try down(middle)
    try up(middle)
    XCTAssertEqual(asked.count, 2)
    XCTAssertEqual(taps.map(\.released), [false, true], "nothing labelled: the tap as before")

    labels = true
    taps = []
    try down(middle)  // a drag
    try drag(NSPoint(x: 500, y: 320))
    try up(NSPoint(x: 500, y: 320))
    try down(middle)  // a long press
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
    try up(middle)
    try activatingDown(middle)  // the click that brings the window forward
    try up(middle)
    view.mouseDown(with: try mouse(.leftMouseDown, middle, .control))  // a Control-click
    view.mouseUp(with: try mouse(.leftMouseUp, middle, .control))
    view.rightMouseDown(with: try mouse(.rightMouseDown, middle))
    view.rightMouseUp(with: try mouse(.rightMouseUp, middle))
    view.routePress = { _, _, _ in .now }  // a marker, a menu
    try down(middle)
    try up(middle)
    view.routePress = { _, _, _ in .picksUp }
    try down(middle)
    try up(middle)
    XCTAssertEqual(asked.count, 2, "none of them asked")

    view.controllable = false
    try down(middle)
    try up(middle)
    XCTAssertEqual(asked.count, 3, "clicks off: asked")
    XCTAssertEqual(untappable, 0, "labelled: nothing said")
    try down(middle)
    RunLoop.current.run(until: Date().addingTimeInterval(ScreenView.holdStill + 0.2))
    try up(middle)
    XCTAssertEqual(asked.count, 3, "clicks off, a long press: not asked")
  }
}
