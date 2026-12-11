import AppKit
import XCTest

@testable import TinySAScreen

/// In macOS 26's look the picture and the side list are on one sheet of the system's glass. A window that's never
/// shown lays its content out all the same, so these check where the picture and the list are, that the window's frame
/// stays as the list shows, hides and changes width, and that the picture has every click up to its edges.
@MainActor
final class ScreenAndInspectorTests: XCTestCase {
  private func window(_ content: ScreenAndInspector, width: CGFloat = 900) -> NSWindow {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: width, height: 500),
      styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.titlebarAppearsTransparent = true
    let frame = window.frame
    window.contentViewController = content
    window.setFrame(frame, display: false)
    window.layoutIfNeeded()
    return window
  }

  /// The view a click at `x` from the content's left edge (or, negative, from its right) goes to, half way up.
  private func hit(_ window: NSWindow, _ x: CGFloat) throws -> NSView? {
    let content = try XCTUnwrap(window.contentView)
    return content.hitTest(NSPoint(x: x < 0 ? content.bounds.maxX + x : x, y: content.bounds.midY))
  }

  func testTheListIsHiddenUntilAskedForAndThePictureHasTheWindowsWidth() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(screen: screen, list: list, listWidth: 300)
    let window = window(content)
    XCTAssertFalse(content.listShown)
    XCTAssertNil(list.window, "a list never shown isn't in the window")
    XCTAssertEqual(screen.convert(screen.bounds, to: nil).width, 900)
    // Up to its right edge, where a split view would take the last three points to drag the panel back out.
    for x: CGFloat in [-0.5, -1, -2, -3, -4, -8] {
      XCTAssertTrue(try hit(window, x) === screen, "the picture takes the click \(-x) points from its right edge")
    }
  }

  func testShowingHidingAndWideningTheListKeepTheWindowsFrame() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(screen: screen, list: list, listWidth: 300)
    let window = window(content)
    let frame = window.frame

    content.listShown = true
    window.layoutIfNeeded()
    XCTAssertTrue(content.listShown)
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 600, height: screen.bounds.height))
    XCTAssertEqual(list.convert(list.bounds, to: nil), NSRect(x: 600, y: 0, width: 300, height: list.bounds.height))
    XCTAssertEqual(list.bounds.height, screen.bounds.height, "the list's rows start where the picture does")
    // Each side of the line between them is its own: no band there is the divider's to drag.
    XCTAssertTrue(try hit(window, 599) === screen)
    let atTheLine = try hit(window, 599.75)
    XCTAssertTrue(atTheLine === screen, "\(String(describing: atTheLine))")
    XCTAssertTrue(try hit(window, 600.25) === list)
    XCTAssertTrue(try hit(window, 601) === list)
    XCTAssertTrue(try hit(window, -1) === list)

    content.listWidth = 340
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.bounds.width, 560)
    XCTAssertEqual(list.bounds.width, 340)

    content.listWidth = 280
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.bounds.width, 620)
    XCTAssertEqual(list.bounds.width, 280)

    content.listShown = false
    window.layoutIfNeeded()
    XCTAssertFalse(content.listShown)
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil).width, 900)
    XCTAssertTrue(list.isHiddenOrHasHiddenAncestor)
    for x: CGFloat in [-0.5, -1, -2, -3, -4, -150, -279, -281] {
      XCTAssertTrue(try hit(window, x) === screen, "nothing hidden covers the picture \(-x) points from its right edge")
    }

    // A width set while hidden is the width it shows at.
    content.listWidth = 320
    content.listShown = true
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(list.bounds.width, 320)
    XCTAssertEqual(screen.bounds.width, 580)
  }

  /// For pictures the list is in a plain panel, in the same place at the same size.
  func testThePanelForPicturesIsWhereTheInspectorIs() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(screen: screen, list: list, listWidth: 300, forPictures: true)
    let window = window(content)
    let frame = window.frame
    XCTAssertFalse(content.listShown)
    content.listShown = true
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(content.splitViewItems[1].behavior, .default)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil).width, 600, accuracy: 1)
    XCTAssertEqual(list.convert(list.bounds, to: nil).maxX, 900)
    XCTAssertEqual(list.bounds.width, 300)
    XCTAssertEqual(list.bounds.height, screen.bounds.height)
  }

  /// The window's content is the system's inspector as wide as the window, one glass from edge to edge and up
  /// under the title bar, with the picture and the list on it and nothing of their own under them. The list shows and
  /// hides with the window's frame as it is, and the picture has every click to the window's left edge.
  func testTheSystemsInspectorGlassLiesUnderTheWholeWindow() throws {
    #if compiler(>=6.2)
      guard #available(macOS 26, *) else { throw XCTSkip("the system's glass is macOS 26's") }
      _ = NSApplication.shared
      let screen = NSView()
      let list = NSView()
      let content = ScreenAndInspector(screen: screen, list: list, listWidth: 300)
      XCTAssertTrue(content.frosted)
      XCTAssertFalse(content.windowContent === content)
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 900, height: 500),
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.titlebarAppearsTransparent = true
      let frame = window.frame
      window.contentViewController = content.windowContent
      window.setFrame(frame, display: false)
      window.layoutIfNeeded()
      let below = window.contentLayoutRect.height
      XCTAssertGreaterThan(frame.height, below)

      // One glass, the system's, as big as the window.
      func glasses(in view: NSView) -> [NSGlassEffectView] {
        (view as? NSGlassEffectView).map { [$0] } ?? view.subviews.flatMap(glasses)
      }
      let all = glasses(in: try XCTUnwrap(window.contentView))
      XCTAssertEqual(all.count, 1)
      let glass = try XCTUnwrap(all.first)
      XCTAssertEqual(glass.convert(glass.bounds, to: nil), NSRect(origin: .zero, size: frame.size))
      XCTAssertTrue(screen.isDescendant(of: glass))
      // Nothing of the panes' own under the picture or the list: no material and no glass but the one.
      XCTAssertEqual(content.splitViewItems[1].behavior, .default)
      func materials(in view: NSView) -> [NSVisualEffectView] {
        (view as? NSVisualEffectView).map { [$0] } ?? view.subviews.flatMap(materials)
      }
      XCTAssertTrue(materials(in: content.view).isEmpty)
      XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 900, height: below))
      for x: CGFloat in [0.5, 1, 2, 3, 4, 8, -0.5, -3] {
        XCTAssertTrue(try hit(window, x) === screen, "the picture takes the click at \(x)")
      }

      content.listShown = true
      window.layoutIfNeeded()
      XCTAssertEqual(window.frame, frame)
      XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 600, height: below))
      XCTAssertEqual(list.convert(list.bounds, to: nil), NSRect(x: 600, y: 0, width: 300, height: below))
      XCTAssertTrue(list.isDescendant(of: glass))
      XCTAssertEqual(glass.convert(glass.bounds, to: nil), NSRect(origin: .zero, size: frame.size))
      content.listShown = false
      window.layoutIfNeeded()
      XCTAssertEqual(window.frame, frame)
      XCTAssertEqual(screen.convert(screen.bounds, to: nil).width, 900)

      // A wider and a narrower window: the glass and the picture follow.
      window.setFrame(NSRect(x: 0, y: 0, width: 1400, height: 700), display: false)
      window.layoutIfNeeded()
      XCTAssertEqual(glass.convert(glass.bounds, to: nil).size, NSSize(width: 1400, height: 700))
      XCTAssertEqual(screen.convert(screen.bounds, to: nil).width, 1400)
      window.setFrame(NSRect(x: 0, y: 0, width: 640, height: 500), display: false)
      window.layoutIfNeeded()
      XCTAssertEqual(window.frame.width, 640)
      XCTAssertEqual(screen.convert(screen.bounds, to: nil).width, 640)
    #else
      throw XCTSkip("built without macOS 26's SDK")
    #endif
  }

  /// For pictures, the glass is left out: it draws as a flat fill in a window that's never shown.
  func testTheGlassIsLeftOutForPictures() {
    let content = ScreenAndInspector(screen: NSView(), list: NSView(), listWidth: 300, forPictures: true)
    XCTAssertFalse(content.frosted)
    XCTAssertTrue(content.windowContent === content)
  }
}
