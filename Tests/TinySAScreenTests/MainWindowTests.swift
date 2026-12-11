import AppKit
import XCTest

@testable import TinySAScreen

/// The main window tells AppKit it has no frame kept for each screen while it's being dragged, so a drag by the
/// title bar from one screen to another leaves it under the pointer (`MainWindow`). Otherwise it has, so a display
/// that comes back still finds it. The mouse and the clock are stubbed, and the window is never shown.
@MainActor
final class MainWindowTests: XCTestCase {
  private var buttons = 0
  private var clock: TimeInterval = 100
  private var kept: (buttons: () -> Int, uptime: () -> TimeInterval)!

  override func setUp() async throws {
    await MainActor.run {
      _ = NSApplication.shared
      kept = (MainWindow.buttonsDown, MainWindow.uptime)
      MainWindow.buttonsDown = { [unowned self] in self.buttons }
      MainWindow.uptime = { [unowned self] in self.clock }
    }
  }

  override func tearDown() async throws {
    await MainActor.run { (MainWindow.buttonsDown, MainWindow.uptime) = kept }
  }

  private func window() -> MainWindow {
    let window = MainWindow(
      contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled, .resizable],
      backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    return window
  }

  /// AppKit asks by its own name (`_isScreenLayoutAware`), and gets the window's answer.
  private func asked(_ window: NSWindow) -> Bool? { window.value(forKey: "_isScreenLayoutAware") as? Bool }

  func testAtRestTheWindowHasAFrameForEachScreen() {
    let window = window()
    XCTAssertFalse(window.isBeingDragged)
    XCTAssertEqual(asked(window), true)
    XCTAssertTrue(window.takesPartInScreenLayouts())
  }

  /// The left button down: dragged, and AppKit is told no. For half a second after it comes up too, since the last
  /// of the move comes after the release. Then yes again.
  func testWhileDraggedItHasNone() {
    let window = window()
    buttons = 1
    XCTAssertTrue(window.isBeingDragged)
    XCTAssertEqual(asked(window), false)
    clock += 3  // a long drag
    XCTAssertEqual(asked(window), false)
    buttons = 0
    clock += 0.1
    XCTAssertEqual(asked(window), false, "just let go: the window server's last move is still to come")
    clock += 0.39
    XCTAssertEqual(asked(window), false)
    clock += 0.02
    XCTAssertEqual(asked(window), true, "settled")
    XCTAssertFalse(window.isBeingDragged)
  }

  /// The right button alone isn't a drag of the window, and a button that was never down leaves nothing to settle.
  func testOtherButtonsDoNotCount() {
    let window = window()
    buttons = 2
    XCTAssertEqual(asked(window), true)
    buttons = 3
    XCTAssertEqual(asked(window), false)
  }

  /// Each window settles on its own.
  func testWindowsDoNotShareTheDrag() {
    let (one, other) = (window(), window())
    buttons = 1
    XCTAssertEqual(asked(one), false)
    buttons = 0
    XCTAssertEqual(asked(other), true, "never asked while the button was down")
    XCTAssertEqual(asked(one), false)
  }

  /// A plain window answers AppKit's question itself, where this macOS has it: the override changes nothing else.
  func testAPlainWindowIsNotChanged() throws {
    let plain = NSWindow(
      contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered,
      defer: true)
    plain.isReleasedWhenClosed = false
    try XCTSkipUnless(plain.responds(to: Selector(("_isScreenLayoutAware"))), "this macOS doesn't ask")
    buttons = 1
    XCTAssertEqual(asked(plain), true)
  }
}
