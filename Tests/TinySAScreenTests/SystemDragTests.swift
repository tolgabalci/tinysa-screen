import AppKit
import XCTest

@testable import TinySAScreen

/// A drag of the window that macOS refuses is seen and logged (`SystemDrag`): it comes back with the mouse still down
/// and the window where it was. The first is logged, then every tenth. A drag that moves the window, and a click let
/// go, log nothing. Each view that asks for the window's drag says where the press was. macOS's own move is stubbed
/// here, and the windows are never shown.
@MainActor
final class SystemDragTests: XCTestCase {
  private var moves: [(window: NSWindow, down: NSEvent)] = []
  private var logged: [SystemDrag.Refusal] = []
  /// What the stubbed move does to the window, the buttons down after it, and how long it takes.
  private var move: (NSWindow) -> Void = { _ in }
  private var buttons = 0
  private var took: TimeInterval = 0
  private var clock: TimeInterval = 100
  private var kept: (perform: (NSWindow, NSEvent) -> Void, buttons: () -> Int, uptime: () -> TimeInterval)!

  override func setUp() async throws {
    await MainActor.run {
      _ = NSApplication.shared
      kept = (SystemDrag.perform, SystemDrag.buttonsDown, SystemDrag.uptime)
      SystemDrag.startOver()
      SystemDrag.perform = { [unowned self] window, down in
        self.moves.append((window, down))
        self.move(window)
        self.clock += self.took
      }
      SystemDrag.buttonsDown = { [unowned self] in self.buttons }
      SystemDrag.uptime = { [unowned self] in self.clock }
      SystemDrag.logged = { [unowned self] in self.logged.append($0) }
    }
  }

  override func tearDown() async throws {
    await MainActor.run {
      (SystemDrag.perform, SystemDrag.buttonsDown, SystemDrag.uptime) = kept
      SystemDrag.logged = nil
      SystemDrag.startOver()
    }
  }

  private func window(_ size: NSSize, content: NSView? = nil) -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(x: 200, y: 200, width: size.width, height: size.height), styleMask: [.titled, .resizable],
      backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    if let content { window.contentView = content }
    return window
  }

  private func event(_ type: NSEvent.EventType, _ window: NSWindow, _ point: NSPoint) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }

  /// Refused: back at once, the left button still down, the frame as it was. Logged once, with where the press was,
  /// the window's frame and how long it took.
  func testARefusedDragIsLoggedOnce() throws {
    let window = window(NSSize(width: 600, height: 400))
    let frame = window.frame
    let down = try event(.leftMouseDown, window, NSPoint(x: 100, y: 100))
    (buttons, took) = (1, 0.018)
    SystemDrag.begin(window, from: down, in: .band)
    XCTAssertEqual(moves.count, 1, "macOS is asked, as ever")
    XCTAssertTrue(moves[0].down === down, "with the press's own mouse-down")
    XCTAssertEqual(logged.count, 1)
    XCTAssertEqual(SystemDrag.refusals, 1)
    let refusal = try XCTUnwrap(logged.first)
    XCTAssertEqual(refusal.place, .band)
    XCTAssertEqual(refusal.frame, frame)
    XCTAssertEqual(refusal.seconds, 0.018, accuracy: 1e-9)
    XCTAssertEqual(refusal.count, 1)
    XCTAssertTrue(
      refusal.message.hasPrefix(
        "the window's drag was refused by macOS: it returned at once with the mouse still down and the window didn't "
          + "move. Restarting the Mac fixed this before."), refusal.message)
    XCTAssertTrue(refusal.message.contains("the empty space around the picture"), refusal.message)
    XCTAssertTrue(refusal.message.contains("600 × \(Int(frame.height))"), refusal.message)
    XCTAssertTrue(refusal.message.contains("took 18 ms"), refusal.message)
    XCTAssertEqual(window.frame, frame, "nothing else is done about it: no other move")
  }

  /// A Mac stuck that way doesn't fill the log: the first refusal, then every tenth, each counted.
  func testRepeatsAreLoggedEveryTenth() throws {
    let window = window(NSSize(width: 600, height: 400))
    let down = try event(.leftMouseDown, window, NSPoint(x: 100, y: 100))
    buttons = 1
    for _ in 1...25 { SystemDrag.begin(window, from: down, in: .graph) }
    XCTAssertEqual(SystemDrag.refusals, 25)
    XCTAssertEqual(logged.map(\.count), [1, 10, 20])
    XCTAssertEqual((1...31).filter(SystemDrag.shouldLog), [1, 10, 20, 30])
    XCTAssertTrue(logged[1].message.hasSuffix("Refusal 10 since the app started."), logged[1].message)
  }

  /// A drag that works comes back at the mouse-up, the window moved or not. A click let go comes back with the button
  /// up. A window that moved with the button still down (macOS handing back early) isn't a refusal either. None logs.
  func testAWorkingDragLogsNothing() throws {
    let window = window(NSSize(width: 600, height: 400))
    let down = try event(.leftMouseDown, window, NSPoint(x: 100, y: 100))
    (buttons, took) = (0, 1.4)
    move = { $0.setFrameOrigin(NSPoint(x: $0.frame.minX + 60, y: $0.frame.minY - 40)) }
    SystemDrag.begin(window, from: down, in: .band)
    move = { _ in }
    SystemDrag.begin(window, from: down, in: .band)  // held and let go where it was
    took = 0.01
    SystemDrag.begin(window, from: down, in: .sideList)  // a quick click and release
    buttons = 1
    move = { $0.setFrameOrigin(NSPoint(x: $0.frame.minX + 5, y: $0.frame.minY)) }
    SystemDrag.begin(window, from: down, in: .graph)
    buttons = 2  // the right button alone
    move = { _ in }
    SystemDrag.begin(window, from: down, in: .graph)
    XCTAssertEqual(moves.count, 5)
    XCTAssertTrue(logged.isEmpty, "\(logged)")
    XCTAssertEqual(SystemDrag.refusals, 0)
    SystemDrag.begin(nil, from: down, in: .band)
    XCTAssertEqual(moves.count, 5, "no window, nothing asked")
  }

  /// Each view asks through the same place and says where its press was: the picture's view for the empty space and
  /// the graph, the side list's empty space for its own. Refused, each is logged with its place.
  func testEachCallerSaysWhereThePressWas() throws {
    buttons = 1
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 900))
    let main = window(NSSize(width: 960, height: 900), content: view)
    view.frame = NSRect(x: 0, y: 0, width: 960, height: 900)
    view.controllable = true
    view.inFront = true
    view.routePress = { _, _, _ in .waits }
    var taps = 0
    view.onTap = { _, _, _ in taps += 1 }
    for at in [NSPoint(x: 480, y: 850), NSPoint(x: 480, y: 450)] {
      view.mouseDown(with: try event(.leftMouseDown, main, at))
      view.mouseDragged(with: try event(.leftMouseDragged, main, NSPoint(x: at.x + 3, y: at.y)))
      view.mouseDragged(with: try event(.leftMouseDragged, main, NSPoint(x: at.x + 20, y: at.y)))
      view.mouseUp(with: try event(.leftMouseUp, main, NSPoint(x: at.x + 20, y: at.y)))
      SystemDrag.startOver()  // each logged, for its place
    }
    let space = ListSpace.SpaceView(frame: NSRect(x: 0, y: 0, width: 300, height: 400))
    var clicks = 0
    space.clicked = { clicks += 1 }
    let side = window(NSSize(width: 300, height: 400), content: space)
    let at = NSPoint(x: 150, y: 200)
    space.mouseDown(with: try event(.leftMouseDown, side, at))
    space.mouseDragged(with: try event(.leftMouseDragged, side, NSPoint(x: at.x + 20, y: at.y)))
    space.mouseUp(with: try event(.leftMouseUp, side, NSPoint(x: at.x + 20, y: at.y)))
    XCTAssertEqual(moves.count, 3, "one drag asked of macOS a press")
    XCTAssertEqual(logged.map(\.place), [.band, .graph, .sideList])
    XCTAssertTrue(moves[0].window === main && moves[2].window === side)
    XCTAssertEqual(moves.map { $0.down.type }, [.leftMouseDown, .leftMouseDown, .leftMouseDown])
    XCTAssertEqual(taps, 0, "a refused drag still sends the tinySA nothing")
    XCTAssertEqual(clicks, 0, "and isn't a click")
    // A click in each place asks for no drag.
    view.mouseDown(with: try event(.leftMouseDown, main, NSPoint(x: 480, y: 850)))
    view.mouseUp(with: try event(.leftMouseUp, main, NSPoint(x: 480, y: 850)))
    space.mouseDown(with: try event(.leftMouseDown, side, at))
    space.mouseUp(with: try event(.leftMouseUp, side, at))
    XCTAssertEqual(moves.count, 3)
    XCTAssertEqual(clicks, 1)
  }
}
