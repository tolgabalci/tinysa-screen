import AppKit
import XCTest

@testable import TinySAScreen

/// The window goes back to the screen it was on (`WindowPlace`), whatever that screen's visible part is now (1.8.0:
/// AppKit's saved frame found no screen when the menu bar or the Dock had changed the visible part, and the window
/// opened on the main screen).
final class WindowPlaceTests: XCTestCase {
  func testTheWindowGoesBackToItsScreen() {
    let external = NSRect(x: -3440, y: -341, width: 3440, height: 1440)
    let frame = NSRect(x: -2347, y: 25, width: 1900, height: 678)
    // The visible part 1,410 high when it was saved and 1,440 now: the frame as it was.
    let visible = NSRect(x: -3440, y: -341, width: 3440, height: 1440)
    XCTAssertEqual(WindowPlace.place(frame, savedOn: external, on: external, visible: visible), frame)
    // The screens arranged again: the window moves with its screen.
    let moved = external.offsetBy(dx: 5000, dy: 341)
    XCTAssertEqual(
      WindowPlace.place(frame, savedOn: external, on: moved, visible: moved),
      frame.offsetBy(dx: 5000, dy: 341))
    // A visible part smaller than the frame: inside it.
    let small = NSRect(x: -3440, y: -341, width: 1600, height: 600)
    let inside = WindowPlace.place(frame, savedOn: external, on: external, visible: small)
    XCTAssertTrue(small.contains(inside), "\(inside) inside \(small)")
  }
}
