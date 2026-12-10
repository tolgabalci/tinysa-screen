import AppKit
import XCTest

@testable import TinySAScreen

/// In macOS 26's look the side list is the system's inspector beside the picture. A window that's never shown lays its
/// content out all the same, so these check where the picture and the list are, that the window's frame stays as the
/// list shows, hides and changes width, and that the picture has every click up to its edges.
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

  /// The panel is the system's inspector, on its glass where the system has it, and runs the window's whole height:
  /// under the title bar, which the picture and the list's rows start below.
  func testTheListIsTheSystemsInspectorUnderTheTitleBarToo() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(screen: screen, list: list, listWidth: 300)
    let window = window(content)
    content.listShown = true
    window.layoutIfNeeded()
    XCTAssertEqual(content.splitViewItems.count, 2)
    XCTAssertEqual(content.splitViewItems[1].behavior, .inspector)
    XCTAssertNil(content.titleBarMaterial)
    let bar = window.frame.height - window.contentLayoutRect.height
    XCTAssertGreaterThan(bar, 0)
    let panel = try XCTUnwrap(list.superview)
    XCTAssertEqual(panel.convert(panel.bounds, to: nil), NSRect(x: 600, y: 0, width: 300, height: window.frame.height))
    XCTAssertEqual(list.bounds.height, window.frame.height - bar)
    XCTAssertEqual(screen.bounds.height, window.frame.height - bar)
    if #available(macOS 26, *), ToolbarLook.builtWithSDK.map({ $0 >= 26 }) ?? false {
      var above: NSView? = panel
      var names: [String] = []
      while let view = above {
        names.append(String(describing: type(of: view)))
        above = view.superview
      }
      XCTAssertTrue(names.contains { $0.contains("Glass") }, "on the system's glass: \(names)")
    }
  }

  func testTheMaterialAboveThePictureLiesBehindItAndTakesNoClick() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(screen: screen, list: list, listWidth: 300, materialAboveThePicture: true)
    let window = window(content)
    let material = try XCTUnwrap(content.titleBarMaterial)
    XCTAssertEqual(material.material, .sidebar)
    XCTAssertEqual(material.blendingMode, .behindWindow)
    XCTAssertEqual(material.convert(material.bounds, to: nil), NSRect(origin: .zero, size: window.frame.size))
    XCTAssertTrue(material.superview === screen.superview)
    XCTAssertTrue(material.superview?.subviews.first === material, "behind the picture")
    XCTAssertTrue(try hit(window, 450) === screen)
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
}
