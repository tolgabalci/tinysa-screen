import AppKit
import XCTest

@testable import TinySAScreen

/// The About box, in a window that's never shown: a close button alone, not resizable, one at a time, closed by
/// Escape, in the middle of the screen it's asked over; and what its version line and links say.
@MainActor
final class AboutWindowTests: XCTestCase {
  func testTheWindow() throws {
    let about = AboutWindow.shared
    let window = about.make(over: nil)
    XCTAssertTrue(window === about.make(over: nil), "one at a time")
    XCTAssertTrue(window.styleMask.contains(.closable))
    XCTAssertFalse(window.styleMask.contains(.resizable))
    XCTAssertFalse(window.styleMask.contains(.miniaturizable))
    XCTAssertEqual(window.standardWindowButton(.miniaturizeButton)?.isHidden ?? true, true)
    XCTAssertEqual(window.standardWindowButton(.zoomButton)?.isHidden ?? true, true)
    XCTAssertEqual(window.frame.width, AboutBox.width, accuracy: 1)
    XCTAssertFalse(window.isVisible)
    window.cancelOperation(nil)  // Escape
    XCTAssertNil(about.window, "Escape closes it")
  }

  func testCentredOnTheScreen() {
    let visible = NSRect(x: 1920, y: 25, width: 1440, height: 875)
    XCTAssertEqual(AboutWindow.centred(NSSize(width: 460, height: 346), in: visible), NSPoint(x: 2410, y: 290))
  }

  func testVersionAndLinks() {
    let repository = AppDelegate.repository
    let info = AboutInfo(version: "1.8.0", build: "907", copyright: nil)
    XCTAssertEqual(info.versionLine, "Version 1.8.0 (907)")
    XCTAssertEqual(AboutInfo(version: "1.8.0").versionLine, "Version 1.8.0")
    XCTAssertEqual(
      info.whatsNew(repository: repository).absoluteString,
      "https://github.com/tolgabalci/tinysa-screen/releases/tag/v1.8.0")
    XCTAssertEqual(
      AboutInfo().whatsNew(repository: repository).absoluteString,
      "https://github.com/tolgabalci/tinysa-screen/releases")
    XCTAssertEqual(
      AboutInfo.help(repository: repository).absoluteString,
      "https://github.com/tolgabalci/tinysa-screen/blob/main/docs/GUIDE.md")
  }
}
