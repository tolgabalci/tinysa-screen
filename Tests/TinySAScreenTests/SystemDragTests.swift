import AppKit
import XCTest

@testable import TinySAScreen

/// A drag of the window that macOS refuses is seen and logged (`SystemDrag`): the pointer goes on with the button
/// down and the window stays where it was. The first is logged, then every tenth. A drag that moves the window, a
/// click let go and a press held in place log nothing: macOS's move comes back at once either way, so a drag isn't
/// judged as it comes back. Each view that asks for the window's drag says where the press was. macOS's own move is
/// stubbed here, and the windows are never shown.
@MainActor
final class SystemDragTests: XCTestCase {
  private var moves: [(window: NSWindow, down: NSEvent)] = []
  private var logged: [SystemDrag.Refusal] = []
  /// What the stubbed move does to the window, the buttons down after it, how long it takes, and how far sideways
  /// the pointer has gone by the time it's back.
  private var move: (NSWindow) -> Void = { _ in }
  private var buttons = 0
  private var took: TimeInterval = 0
  private var drift: CGFloat = 0
  private var clock: TimeInterval = 100
  private var pointer = NSPoint(x: 500, y: 500)
  /// The looks asked for later, run by hand.
  private var later: [@MainActor () -> Void] = []
  private var kept: (
    perform: (NSWindow, NSEvent) -> Void, buttons: () -> Int, uptime: () -> TimeInterval, pointer: () -> NSPoint,
    later: (TimeInterval, @escaping @MainActor () -> Void) -> Void
  )!

  /// The next look that was asked for, if any: whether there was one.
  @discardableResult private func lookAgain() -> Bool {
    guard !later.isEmpty else { return false }
    later.removeFirst()()
    return true
  }

  override func setUp() async throws {
    await MainActor.run {
      _ = NSApplication.shared
      kept = (SystemDrag.perform, SystemDrag.buttonsDown, SystemDrag.uptime, SystemDrag.pointer, SystemDrag.later)
      SystemDrag.startOver()
      SystemDrag.perform = { [unowned self] window, down in
        self.moves.append((window, down))
        self.move(window)
        self.clock += self.took
        self.pointer.x += self.drift
      }
      SystemDrag.pointer = { [unowned self] in self.pointer }
      SystemDrag.later = { [unowned self] seconds, block in
        XCTAssertEqual(seconds, SystemDrag.looks)
        self.later.append(block)
      }
      SystemDrag.buttonsDown = { [unowned self] in self.buttons }
      SystemDrag.uptime = { [unowned self] in self.clock }
      SystemDrag.logged = { [unowned self] in self.logged.append($0) }
    }
  }

  override func tearDown() async throws {
    await MainActor.run {
      (SystemDrag.perform, SystemDrag.buttonsDown, SystemDrag.uptime, SystemDrag.pointer, SystemDrag.later) = kept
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

  /// Refused: the pointer goes on sideways with the left button down and the frame stays as it was. Not judged as
  /// macOS's move comes back (it comes back at once from a drag that works too), but at a look after. Logged once,
  /// with where the press was, the window's frame, how far the pointer went and how long the move took.
  func testARefusedDragIsLoggedOnce() throws {
    let window = window(NSSize(width: 600, height: 400))
    let frame = window.frame
    let down = try event(.leftMouseDown, window, NSPoint(x: 100, y: 100))
    (buttons, took) = (1, 0.018)
    SystemDrag.begin(window, from: down, in: .band)
    XCTAssertEqual(moves.count, 1, "macOS is asked, as ever")
    XCTAssertTrue(moves[0].down === down, "with the press's own mouse-down")
    XCTAssertTrue(logged.isEmpty, "back at once with the button down says nothing yet")
    pointer.x += 10
    XCTAssertTrue(lookAgain())
    XCTAssertTrue(logged.isEmpty, "10 points isn't far enough")
    pointer.x -= 40  // 30 points the other way
    XCTAssertTrue(lookAgain())
    XCTAssertTrue(logged.isEmpty, "far enough, but only now: the window's own frame follows a step behind")
    clock += 0.4
    XCTAssertTrue(lookAgain())
    XCTAssertTrue(logged.isEmpty, "0.4 s unmoved: not yet")
    clock += 0.1
    XCTAssertTrue(lookAgain())
    XCTAssertEqual(logged.count, 1, "half a second on, the frame as it was")
    XCTAssertEqual(SystemDrag.refusals, 1)
    XCTAssertFalse(lookAgain(), "judged: no more looks")
    let refusal = try XCTUnwrap(logged.first)
    XCTAssertEqual(refusal.place, .band)
    XCTAssertEqual(refusal.frame, frame)
    XCTAssertEqual(refusal.seconds, 0.018, accuracy: 1e-9)
    XCTAssertEqual(refusal.travel, 30)
    XCTAssertEqual(refusal.count, 1)
    XCTAssertTrue(
      refusal.message.hasPrefix(
        "the window's drag was refused by macOS: the pointer went 30 points with the button down and the window "
          + "didn't move. Restarting the Mac fixed this before."), refusal.message)
    XCTAssertTrue(refusal.message.contains("the empty space around the picture"), refusal.message)
    XCTAssertTrue(refusal.message.contains("600 × \(Int(frame.height))"), refusal.message)
    XCTAssertTrue(refusal.message.contains("took 18 ms"), refusal.message)
    XCTAssertEqual(window.frame, frame, "nothing else is done about it: no other move")
  }

  /// A Mac stuck that way doesn't fill the log: the first refusal, then every tenth, each counted.
  func testRepeatsAreLoggedEveryTenth() throws {
    let window = window(NSSize(width: 600, height: 400))
    let down = try event(.leftMouseDown, window, NSPoint(x: 100, y: 100))
    (buttons, drift) = (1, 30)
    for _ in 1...25 {
      SystemDrag.begin(window, from: down, in: .graph)
      clock += 0.5
      XCTAssertTrue(lookAgain())
    }
    XCTAssertEqual(SystemDrag.refusals, 25)
    XCTAssertEqual(logged.map(\.count), [1, 10, 20])
    XCTAssertEqual((1...31).filter(SystemDrag.shouldLog), [1, 10, 20, 30])
    XCTAssertTrue(logged[1].message.hasSuffix("Refusal 10 since the app started."), logged[1].message)
  }

  /// A drag that works comes back at once with the button down, as a refused one does (macOS 27), and the window
  /// then follows the pointer: seen moved at the next look, and not looked at again. A click let go comes back with
  /// the button up. A press held in place and let go, a drag straight up under the menu bar, and the right button
  /// alone aren't refusals either. None logs.
  func testAWorkingDragLogsNothing() throws {
    let window = window(NSSize(width: 600, height: 400))
    let down = try event(.leftMouseDown, window, NSPoint(x: 100, y: 100))
    // The drag that works: back within a millisecond, then the window goes with the pointer, its own frame a step
    // behind (30 points on at the first look, the frame as it was; moved by the second).
    (buttons, took) = (1, 0.001)
    SystemDrag.begin(window, from: down, in: .band)
    pointer.x += 30
    clock += 0.1
    XCTAssertTrue(lookAgain())
    pointer.x += 30
    clock += 0.1
    window.setFrameOrigin(NSPoint(x: window.frame.minX + 40, y: window.frame.minY))
    XCTAssertTrue(lookAgain())
    XCTAssertFalse(lookAgain(), "it moved: not looked at again")
    // Far for a moment and back near where it began: the wait starts over, and it never comes to half a second.
    SystemDrag.begin(window, from: down, in: .band)
    for step in 0..<12 {
      pointer.x += step % 2 == 0 ? 30 : -30
      clock += 0.3
      XCTAssertTrue(lookAgain())
    }
    buttons = 0
    XCTAssertTrue(lookAgain())
    XCTAssertFalse(lookAgain())
    buttons = 1
    // One whose window had moved by the time macOS's move came back.
    move = { $0.setFrameOrigin(NSPoint(x: $0.frame.minX + 5, y: $0.frame.minY)) }
    drift = 30
    SystemDrag.begin(window, from: down, in: .graph)
    XCTAssertFalse(lookAgain())
    (move, drift) = ({ _ in }, 0)
    // A quick click and release.
    buttons = 0
    SystemDrag.begin(window, from: down, in: .sideList)
    XCTAssertFalse(lookAgain())
    // Held in place, then let go: looked at while it's held, never judged.
    buttons = 1
    SystemDrag.begin(window, from: down, in: .band)
    XCTAssertTrue(lookAgain())
    XCTAssertTrue(lookAgain())
    buttons = 0
    XCTAssertTrue(lookAgain())
    XCTAssertFalse(lookAgain(), "let go: no more looks")
    // Straight up, where a window under the menu bar can't follow: not far enough sideways.
    buttons = 1
    SystemDrag.begin(window, from: down, in: .band)
    pointer.y += 200
    pointer.x += 23
    XCTAssertTrue(lookAgain())
    buttons = 0
    XCTAssertTrue(lookAgain())
    // The pointer far away once the button is up: the drag is over, and it isn't judged.
    buttons = 1
    SystemDrag.begin(window, from: down, in: .band)
    buttons = 0
    pointer.x += 300
    XCTAssertTrue(lookAgain())
    XCTAssertFalse(lookAgain())
    // The right button alone.
    (buttons, drift) = (2, 30)
    SystemDrag.begin(window, from: down, in: .graph)
    XCTAssertFalse(lookAgain())
    XCTAssertEqual(moves.count, 8)
    XCTAssertTrue(logged.isEmpty, "\(logged)")
    XCTAssertEqual(SystemDrag.refusals, 0)
    SystemDrag.begin(nil, from: down, in: .band)
    XCTAssertEqual(moves.count, 8, "no window, nothing asked")
  }

  /// Each view asks through the same place and says where its press was: the picture's view for the empty space and
  /// the graph, the side list's empty space for its own. Refused, each is logged with its place.
  func testEachCallerSaysWhereThePressWas() throws {
    (buttons, drift) = (1, 30)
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
      clock += SystemDrag.patience
      XCTAssertTrue(lookAgain())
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
    clock += SystemDrag.patience
    XCTAssertTrue(lookAgain())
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
