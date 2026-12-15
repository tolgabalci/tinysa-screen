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

  /// Each link is a view of its own with its own tooltip, which stays put as the pointer's underline comes and goes,
  /// so the tooltip follows the pointer from link to link (SwiftUI's `help` left the first one up, 1.8.0), and AppKit's
  /// own area for the tooltip stays as the link's areas are made again (removing them all left no tooltip, 1.8.0).
  func testEachLinkHasItsOwnTooltip() throws {
    let about = AboutWindow.shared
    let window = about.make(over: nil)
    defer { window.close() }
    window.contentView?.layoutSubtreeIfNeeded()
    func links(in view: NSView) -> [NSButton] {
      ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(links)
    }
    let found = links(in: try XCTUnwrap(window.contentView)).filter { $0.toolTip != nil }
    XCTAssertEqual(found.map(\.title), ["GitHub", "Help", "What's New", "tinysa.org"])
    XCTAssertEqual(Set(found.compactMap(\.toolTip)).count, 4, "a tooltip each")
    let frames = found.map { $0.convert($0.bounds, to: nil) }
    for (i, a) in frames.enumerated() {
      XCTAssertGreaterThan(a.width, 10)
      for b in frames[(i + 1)...] { XCTAssertFalse(a.intersects(b), "\(a) \(b)") }
    }
    for link in found {
      link.updateTrackingAreas()
      let owners = link.trackingAreas.map { $0.owner.map { "\(type(of: $0))" } ?? "" }
      XCTAssertTrue(owners.contains("NSToolTipManager"), "\(link.title): the tooltip's own area stays, \(owners)")
      XCTAssertEqual(link.trackingAreas.filter { $0.owner === link }.count, 1, "\(link.title): one area of its own")
    }
    let github = found[0]
    let tip = github.toolTip
    let enter = try XCTUnwrap(
      NSEvent.enterExitEvent(
        with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
    let title = github.attributedTitle
    github.mouseEntered(with: enter)
    XCTAssertEqual(github.value(forKey: "underlined") as? Bool, true, "underlined under the pointer")
    XCTAssertEqual(github.attributedTitle, title, "the pointer changes only the drawing, never the title or the layout")
    XCTAssertEqual(github.toolTip, tip)
    github.mouseExited(with: enter)
    XCTAssertEqual(github.value(forKey: "underlined") as? Bool, false)
    XCTAssertEqual(github.attributedTitle, title)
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
