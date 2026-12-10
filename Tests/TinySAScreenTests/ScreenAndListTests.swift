import AppKit
import XCTest

@testable import TinySAScreen

/// The peak list is in the window only while it shows. From 1.4.0 to 1.6.3 the hidden list stayed in it at no width, its
/// 300-point content centered on the window's right edge, and a shown window gave the list every click in the 150 points
/// of the picture under it: the tinySA's menu buttons there got no touch. A window that's never shown hands out no
/// clicks, so this checks that a hidden list is out of the window and the picture reaches its right edge.
@MainActor
final class ScreenAndListTests: XCTestCase {
  func testAHiddenListIsOutOfTheWindow() {
    _ = NSApplication.shared
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndList(screen: screen, list: list, listWidth: 300)
    content.frame = NSRect(x: 0, y: 0, width: 845, height: 564)
    content.layoutSubtreeIfNeeded()
    XCTAssertNil(list.superview, "a hidden list isn't in the window")
    XCTAssertEqual(screen.frame, NSRect(x: 0, y: 0, width: 845, height: 564))
    XCTAssertTrue(content.hitTest(NSPoint(x: 844, y: 282)) === screen, "the picture's right edge takes clicks")

    content.listShown = true
    content.layoutSubtreeIfNeeded()
    XCTAssertTrue(list.superview === content)
    XCTAssertEqual(screen.frame, NSRect(x: 0, y: 0, width: 545, height: 564))
    XCTAssertEqual(list.frame, NSRect(x: 545, y: 0, width: 300, height: 564))
    XCTAssertTrue(content.hitTest(NSPoint(x: 544, y: 282)) === screen)

    content.listShown = false
    content.layoutSubtreeIfNeeded()
    XCTAssertNil(list.superview)
    XCTAssertEqual(screen.frame, NSRect(x: 0, y: 0, width: 845, height: 564))
  }
}
