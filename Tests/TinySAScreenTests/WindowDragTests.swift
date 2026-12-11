import AppKit
import XCTest

@testable import TinySAScreen

/// The window moved with the mouse by the view that holds the press (`WindowDrag`): it follows the mouse from where
/// the press went down, is kept where its title bar can be reached, and the picture's view and the side list's empty
/// space move it so until the mouse-up. The windows here are never shown, and the mouse's place is said
/// (`WindowDrag.mouse`).
@MainActor
final class WindowDragTests: XCTestCase {
  private var mouse = NSPoint.zero
  private var keptMouse: (() -> NSPoint)!

  override func setUp() async throws {
    await MainActor.run {
      _ = NSApplication.shared
      keptMouse = WindowDrag.mouse
      WindowDrag.mouse = { [unowned self] in self.mouse }
    }
  }

  override func tearDown() async throws {
    await MainActor.run { WindowDrag.mouse = keptMouse }
  }

  /// A place for a window well inside the main screen (or anywhere, on a Mac with none).
  private var home: NSPoint {
    let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
    return NSPoint(x: visible.minX + 120, y: visible.minY + 120)
  }

  private func window(_ size: NSSize, content: NSView? = nil) -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(origin: home, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    if let content { window.contentView = content }
    window.setFrameOrigin(home)
    return window
  }

  private func event(_ type: NSEvent.EventType, _ window: NSWindow, _ point: NSPoint) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }

  /// The window keeps the point pressed under the mouse, wherever the mouse goes, there and back.
  func testTheWindowFollowsTheMouse() throws {
    let window = window(NSSize(width: 300, height: 200))
    let down = try event(.leftMouseDown, window, NSPoint(x: 50, y: 60))
    let drag = try XCTUnwrap(WindowDrag(window, down: down))
    XCTAssertEqual(drag.from, NSPoint(x: home.x + 50, y: home.y + 60), "where the press went down, on the screen")
    for (dx, dy) in [(6, 0), (30, 20), (-40, 35), (0, 0)] as [(CGFloat, CGFloat)] {
      mouse = NSPoint(x: drag.from.x + dx, y: drag.from.y + dy)
      drag.follow(window)
      XCTAssertEqual(window.frame.origin, NSPoint(x: home.x + dx, y: home.y + dy), "the mouse \(dx) \(dy) from the press")
      XCTAssertEqual(window.frame.size, NSSize(width: 300, height: window.frame.height), "its size as it was")
    }
  }

  /// Kept where its title bar can be reached: no higher than the top of the screen the mouse is on, its bar no lower
  /// than the screens' bottom, 80 points of it within their sides. Elsewhere it goes where it's dragged, over a
  /// screen's edge too.
  func testTheWindowIsKeptWithinReach() {
    let laptop = NSRect(x: 0, y: 0, width: 1440, height: 875)
    let dell = NSRect(x: -3440, y: 100, width: 3440, height: 1410)
    func kept(_ x: CGFloat, _ y: CGFloat, under: NSRect?) -> NSPoint {
      WindowDrag.kept(
        NSRect(x: x, y: y, width: 1280, height: 800), under: under, screens: [laptop, dell], bar: 52
      ).origin
    }
    XCTAssertEqual(kept(-1500, 300, under: dell), NSPoint(x: -1500, y: 300), "inside: as dragged")
    XCTAssertEqual(kept(-1500, 900, under: dell), NSPoint(x: -1500, y: 710), "up to the Dell's top, less the menu bar")
    XCTAssertEqual(kept(100, 900, under: laptop), NSPoint(x: 100, y: 75), "up to the laptop's top")
    XCTAssertEqual(kept(-700, 200, under: dell), NSPoint(x: -700, y: 200), "across two screens")
    XCTAssertEqual(kept(100, -900, under: laptop), NSPoint(x: 100, y: -748), "down: its bar stays above the bottom")
    XCTAssertEqual(kept(-9000, 300, under: dell), NSPoint(x: -4640, y: 300), "left: 80 points of it stay")
    XCTAssertEqual(kept(9000, 300, under: laptop), NSPoint(x: 1360, y: 75), "right: 80 points of it stay")
    XCTAssertEqual(kept(100, 900, under: nil), NSPoint(x: 100, y: 900), "no screen under the mouse: as dragged")
    XCTAssertEqual(
      WindowDrag.kept(NSRect(x: 5, y: 5, width: 10, height: 10), under: nil, screens: [], bar: 28).origin,
      NSPoint(x: 5, y: 5), "no screens at all")
  }

  /// The picture's view moves the window itself from a drag in the empty space around the picture, until the mouse-up:
  /// nothing before 5 points, then the window follows the mouse, and a drag after the mouse-up moves nothing.
  func testThePicturesViewMovesTheWindowItself() throws {
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 900))
    let window = window(NSSize(width: 960, height: 900), content: view)
    view.frame = NSRect(x: 0, y: 0, width: 960, height: 900)
    view.controllable = true
    view.inFront = true
    view.routePress = { _, _, _ in .waits }
    var taps = 0
    view.onTap = { _, _, _ in taps += 1 }
    let start = window.frame.origin
    for (name, at) in [("above the picture", NSPoint(x: 480, y: 850)), ("on the graph", NSPoint(x: 480, y: 450))] {
      window.setFrameOrigin(start)
      let from = window.convertPoint(toScreen: at)
      mouse = from
      view.mouseDown(with: try event(.leftMouseDown, window, at))
      mouse = NSPoint(x: from.x + 3, y: from.y)
      view.mouseDragged(with: try event(.leftMouseDragged, window, NSPoint(x: at.x + 3, y: at.y)))
      XCTAssertEqual(window.frame.origin, start, "\(name): 3 points isn't a drag yet")
      mouse = NSPoint(x: from.x + 20, y: from.y + 10)
      view.mouseDragged(with: try event(.leftMouseDragged, window, NSPoint(x: at.x + 20, y: at.y + 10)))
      XCTAssertEqual(window.frame.origin, NSPoint(x: start.x + 20, y: start.y + 10), "\(name): the window follows")
      // The events' own places lag a window that moves: only the mouse's place on the screen counts.
      mouse = NSPoint(x: from.x - 35, y: from.y + 42)
      view.mouseDragged(with: try event(.leftMouseDragged, window, at))
      XCTAssertEqual(window.frame.origin, NSPoint(x: start.x - 35, y: start.y + 42), "\(name): and goes on following")
      view.mouseUp(with: try event(.leftMouseUp, window, at))
      mouse = NSPoint(x: from.x + 90, y: from.y + 90)
      view.mouseDragged(with: try event(.leftMouseDragged, window, at))
      XCTAssertEqual(window.frame.origin, NSPoint(x: start.x - 35, y: start.y + 42), "\(name): let go, it stays")
    }
    XCTAssertEqual(taps, 0, "a drag sends the tinySA nothing")
    // A click is still a click.
    window.setFrameOrigin(start)
    view.mouseDown(with: try event(.leftMouseDown, window, NSPoint(x: 480, y: 450)))
    view.mouseUp(with: try event(.leftMouseUp, window, NSPoint(x: 480, y: 450)))
    XCTAssertGreaterThan(taps, 0, "a click on the graph taps")
    XCTAssertEqual(window.frame.origin, start)
  }

  /// The side list's empty space moves the window the same way, and its click stays a click.
  func testTheSideListsSpaceMovesTheWindowItself() throws {
    let space = ListSpace.SpaceView(frame: NSRect(x: 0, y: 0, width: 300, height: 400))
    var clicks = 0
    space.clicked = { clicks += 1 }
    let window = window(NSSize(width: 300, height: 400), content: space)
    let start = window.frame.origin
    let at = NSPoint(x: 150, y: 200)
    let from = window.convertPoint(toScreen: at)
    mouse = from
    space.mouseDown(with: try event(.leftMouseDown, window, at))
    mouse = NSPoint(x: from.x + 4, y: from.y)
    space.mouseDragged(with: try event(.leftMouseDragged, window, NSPoint(x: at.x + 4, y: at.y)))
    XCTAssertEqual(window.frame.origin, start, "4 points isn't a drag yet")
    mouse = NSPoint(x: from.x + 25, y: from.y - 15)
    space.mouseDragged(with: try event(.leftMouseDragged, window, NSPoint(x: at.x + 25, y: at.y - 15)))
    XCTAssertEqual(window.frame.origin, NSPoint(x: start.x + 25, y: start.y - 15))
    mouse = NSPoint(x: from.x + 60, y: from.y + 30)
    space.mouseDragged(with: try event(.leftMouseDragged, window, at))
    XCTAssertEqual(window.frame.origin, NSPoint(x: start.x + 60, y: start.y + 30))
    space.mouseUp(with: try event(.leftMouseUp, window, at))
    XCTAssertEqual(clicks, 0, "a drag isn't a click")
    mouse = from
    space.mouseDragged(with: try event(.leftMouseDragged, window, at))
    XCTAssertEqual(window.frame.origin, NSPoint(x: start.x + 60, y: start.y + 30), "let go, it stays")
    space.mouseDown(with: try event(.leftMouseDown, window, at))
    space.mouseUp(with: try event(.leftMouseUp, window, at))
    XCTAssertEqual(clicks, 1, "a click is a click")
    XCTAssertEqual(window.frame.origin, NSPoint(x: start.x + 60, y: start.y + 30))
  }
}
