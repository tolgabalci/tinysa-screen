import AppKit
import XCTest

@testable import TinySAScreen

/// The main window holds a drag that is asked for a press in its title bar (`MainWindow`): AppKit asks for one by
/// hand there when the content runs under the bar, and with the window server's own move for the same press that
/// made the window jump as it crossed to another screen. The request is dropped once the window server has begun
/// the move, asked at the pointer's second movement if it hasn't, and passed straight on for a press in the content.
/// macOS's own move is stubbed, and the window is never shown.
@MainActor
final class MainWindowTests: XCTestCase {
  private var asked: [NSEvent] = []
  private var kept: ((MainWindow, NSEvent) -> Void)!

  override func setUp() async throws {
    await MainActor.run {
      _ = NSApplication.shared
      kept = MainWindow.perform
      MainWindow.perform = { [unowned self] _, event in self.asked.append(event) }
    }
  }

  override func tearDown() async throws {
    await MainActor.run { MainWindow.perform = kept }
  }

  /// A window as the app's: its content under the title bar.
  private func window() -> MainWindow {
    let window = MainWindow(
      contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
      styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    return window
  }

  private func event(_ type: NSEvent.EventType, _ window: NSWindow, _ point: NSPoint) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }

  /// A point in the title bar's strip and one in the content below it.
  private func inBar(_ window: NSWindow) -> NSPoint { NSPoint(x: 150, y: window.frame.height - 10) }
  private let inContent = NSPoint(x: 150, y: 200)

  func testTheTitleBarIsAboveTheContentsRoom() throws {
    let window = window()
    XCTAssertLessThan(window.contentLayoutRect.maxY, window.frame.height, "the content's room ends under the bar")
    XCTAssertTrue(window.isInTitleBar(try event(.leftMouseDown, window, inBar(window))))
    XCTAssertFalse(window.isInTitleBar(try event(.leftMouseDown, window, inContent)))
    XCTAssertFalse(
      window.isInTitleBar(try event(.leftMouseDown, window, NSPoint(x: 150, y: window.contentLayoutRect.maxY - 1))))
  }

  /// The window server begins the move itself as the pointer first moves: the request made at the press is dropped,
  /// and macOS is never asked.
  func testADragAskedInTheTitleBarIsDroppedOnceTheMoveHasBegun() throws {
    let window = window()
    let down = try event(.leftMouseDown, window, inBar(window))
    window.follow(down)
    window.performDrag(with: down)  // AppKit's title bar, at the press
    XCTAssertTrue(asked.isEmpty, "held")
    XCTAssertTrue(window.asked === down)
    NotificationCenter.default.post(name: NSWindow.willMoveNotification, object: window)
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 160, y: inBar(window).y)))
    XCTAssertNil(window.asked, "dropped")
    for step in 1...20 {
      window.follow(try event(.leftMouseDragged, window, NSPoint(x: 160 + CGFloat(step) * 10, y: inBar(window).y)))
    }
    window.follow(try event(.leftMouseUp, window, NSPoint(x: 360, y: inBar(window).y)))
    XCTAssertTrue(asked.isEmpty, "the move is the window server's alone")
  }

  /// No move has begun by the pointer's second movement: the request is made then, once, with the press's own event.
  func testItIsAskedAtTheSecondMovementIfNoMoveBegan() throws {
    let window = window()
    let down = try event(.leftMouseDown, window, inBar(window))
    window.follow(down)
    window.performDrag(with: down)
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 153, y: inBar(window).y)))
    XCTAssertTrue(asked.isEmpty, "the first movement: the window server may yet begin")
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 160, y: inBar(window).y)))
    XCTAssertEqual(asked.count, 1)
    XCTAssertTrue(asked.first === down)
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 170, y: inBar(window).y)))
    XCTAssertEqual(asked.count, 1, "once")
    XCTAssertEqual(MainWindow.waits, 2)
  }

  /// A press let go where it was (a click, each click of a double-click) asks for nothing at all.
  func testAClickAsksForNothing() throws {
    let window = window()
    for _ in 0..<2 {
      let down = try event(.leftMouseDown, window, inBar(window))
      window.follow(down)
      window.performDrag(with: down)
      window.follow(try event(.leftMouseUp, window, inBar(window)))
      XCTAssertNil(window.asked)
    }
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 170, y: inBar(window).y)))
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 180, y: inBar(window).y)))
    XCTAssertTrue(asked.isEmpty)
  }

  /// A drag asked from the content, as the picture's empty space and the side list's ask one, goes straight to macOS,
  /// whether or not a move began before.
  func testADragAskedInTheContentGoesStraightOn() throws {
    let window = window()
    let down = try event(.leftMouseDown, window, inContent)
    window.follow(down)
    window.performDrag(with: down)
    XCTAssertEqual(asked.count, 1)
    XCTAssertTrue(asked.first === down)
    XCTAssertNil(window.asked)
  }

  // MARK: The toolbar's own menu

  /// A right-click or a Control-click in the title bar's strip, on anything but a control, would open the toolbar's
  /// menu of display modes: the window lets none through. A control's own right-click (Last recording's menu), a
  /// plain click and anything in the content pass.
  func testNoRightClickReachesTheToolbarsOwnRoom() throws {
    let window = window()
    XCTAssertTrue(window.opensToolbarsMenu(try event(.rightMouseDown, window, inBar(window))))
    XCTAssertFalse(window.opensToolbarsMenu(try event(.rightMouseDown, window, inContent)), "the picture's own")
    XCTAssertFalse(window.opensToolbarsMenu(try event(.leftMouseDown, window, inBar(window))), "a plain click")
    let withControl = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseDown, location: inBar(window), modifierFlags: [.control],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1))
    XCTAssertTrue(window.opensToolbarsMenu(withControl), "Control-click is a right-click")
    XCTAssertFalse(window.opensToolbarsMenu(try event(.rightMouseUp, window, inBar(window))))
    // A control, and a view inside one, keep their right-click. A plain view, and none, don't count as one.
    let holder = NSView()
    let button = NSButton(title: "Last recording", target: nil, action: nil)
    let inside = NSView()
    button.addSubview(inside)
    holder.addSubview(button)
    XCTAssertTrue(MainWindow.isOnAControl(button))
    XCTAssertTrue(MainWindow.isOnAControl(inside))
    XCTAssertFalse(MainWindow.isOnAControl(holder))
    XCTAssertFalse(MainWindow.isOnAControl(nil))
    XCTAssertTrue(MainWindow.isOnAControl(NSSegmentedControl()), "a glass platter")
  }

  // MARK: A double-click on the free room

  /// Where the window answers the title bar's double-click itself (the store edition, in the app's own look): the
  /// second press on the bar's free room, once. Not a first press, a press in the content, one on a button, or one on
  /// the title, which the title bar answers. With it off, nothing.
  func testADoubleClickOnTheTitleBarsFreeRoomIsAnsweredOnce() throws {
    let window = window()
    let bar = Bar()
    let toolbar = NSToolbar(identifier: "test")
    toolbar.delegate = bar
    window.toolbar = toolbar
    window.toolbarStyle = .unifiedCompact
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    let frame = try XCTUnwrap(window.contentView?.superview)
    frame.layoutSubtreeIfNeeded()
    func press(_ point: NSPoint, clicks: Int, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: point, modifierFlags: modifiers,
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
          eventNumber: 0, clickCount: clicks, pressure: 1))
    }
    func middle(_ view: NSView) -> NSPoint {
      view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }
    let height = window.contentLayoutRect.maxY + (window.frame.height - window.contentLayoutRect.maxY) / 2
    let title = middle(bar.title)
    let button = middle(bar.button)
    XCTAssertTrue(frame.hitTest(title)?.isDescendant(of: bar.title) ?? false, "the title is laid out in the bar")
    XCTAssertTrue(MainWindow.isOnAControl(frame.hitTest(button)), "the button too")
    let free = NSPoint(x: (title.x + bar.title.frame.width / 2 + button.x - bar.button.frame.width / 2) / 2, y: height)
    XCTAssertTrue(window.isDoubleClickOnFreeRoom(try press(free, clicks: 2)))
    XCTAssertFalse(window.isDoubleClickOnFreeRoom(try press(free, clicks: 1)))
    XCTAssertFalse(window.isDoubleClickOnFreeRoom(try press(free, clicks: 3)), "a third press isn't another")
    XCTAssertFalse(window.isDoubleClickOnFreeRoom(try press(free, clicks: 2, .control)))
    XCTAssertFalse(window.isDoubleClickOnFreeRoom(try press(title, clicks: 2)), "the title bar's own")
    XCTAssertFalse(window.isDoubleClickOnFreeRoom(try press(button, clicks: 2)))
    XCTAssertFalse(window.isDoubleClickOnFreeRoom(try press(inContent, clicks: 2)))

    var zoomed = 0
    window.doubleClicked = { _ in zoomed += 1 }
    window.handlesTitleBarDoubleClick = true
    window.sendEvent(try press(free, clicks: 2))
    XCTAssertEqual(zoomed, 1)
    XCTAssertFalse(window.isVisible, "never shown")
  }

  /// A toolbar with the app's title at its left and a button at its right, the free room between.
  private final class Bar: NSObject, NSToolbarDelegate {
    let title = WindowTitleView()
    let button = NSButton(title: "Record", target: nil, action: nil)
    private let ids = [NSToolbarItem.Identifier("title"), .flexibleSpace, NSToolbarItem.Identifier("button")]
    override init() {
      super.init()
      title.words = ("tinySA Screen v1.9.0", "Screen, peaks and GIFs")
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { ids }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { ids }
    func toolbar(
      _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool
    ) -> NSToolbarItem? {
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = id.rawValue == "title" ? title : button
      return item
    }
  }

  /// A move that began before this press doesn't count for it: each press starts over.
  func testEachPressStartsOver() throws {
    let window = window()
    NotificationCenter.default.post(name: NSWindow.willMoveNotification, object: window)
    let down = try event(.leftMouseDown, window, inBar(window))
    window.follow(down)
    window.performDrag(with: down)
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 153, y: inBar(window).y)))
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 160, y: inBar(window).y)))
    XCTAssertEqual(asked.count, 1, "the earlier move was another press's")
    // Another window's move isn't this one's either.
    let other = self.window()
    let again = try event(.leftMouseDown, window, inBar(window))
    window.follow(again)
    window.performDrag(with: again)
    NotificationCenter.default.post(name: NSWindow.willMoveNotification, object: other)
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 153, y: inBar(window).y)))
    window.follow(try event(.leftMouseDragged, window, NSPoint(x: 160, y: inBar(window).y)))
    XCTAssertEqual(asked.count, 2)
  }
}
