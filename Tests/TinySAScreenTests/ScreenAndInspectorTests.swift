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

  /// In the dark appearance the picture's surroundings carry on under the title bar and the panel (macOS 26 and
  /// later). The picture itself stays beside the panel and below the title bar, where it is without them, and the
  /// window's frame stays as the panel shows and hides. In the light appearance the picture's pane ends at the panel.
  func testThePicturesSurroundingsCarryOnUnderTheGlassInDarkAndThePictureStaysWhereItIs() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(screen: screen, list: list, listWidth: 300, pictureUnderGlass: true)
    let window = window(content)
    window.appearance = NSAppearance(named: .darkAqua)
    window.layoutIfNeeded()
    let frame = window.frame
    let bar = window.frame.height - window.contentLayoutRect.height
    let below = window.frame.height - bar
    var system = false
    #if compiler(>=6.2)
      if #available(macOS 26, *) { system = true }
    #endif
    XCTAssertEqual(content.pictureIsUnderGlass, system)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 900, height: below))

    content.listShown = true
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 600, height: below))
    XCTAssertEqual(list.convert(list.bounds, to: nil), NSRect(x: 600, y: 0, width: 300, height: below))
    XCTAssertTrue(try hit(window, 599) === screen)
    XCTAssertTrue(try hit(window, 601) === list)
    XCTAssertTrue(try hit(window, -1) === list)
    if system {
      let surroundings = try XCTUnwrap(screen.superview)
      XCTAssertEqual(
        surroundings.convert(surroundings.bounds, to: nil), NSRect(origin: .zero, size: window.frame.size),
        "under the title bar and the panel")
    }

    content.listWidth = 340
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 560, height: below))

    content.listShown = false
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 900, height: below))
    for x: CGFloat in [-0.5, -1, -3, -150] {
      XCTAssertTrue(try hit(window, x) === screen, "the picture takes the click \(-x) points from its right edge")
    }

    // Light: the picture's pane ends at the panel and below the title bar, as without the surroundings.
    content.listShown = true
    window.appearance = NSAppearance(named: .aqua)
    window.layoutIfNeeded()
    XCTAssertFalse(content.pictureIsUnderGlass)
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 560, height: below))
    XCTAssertTrue(screen.superview === content.splitViewItems[0].viewController.view)
    XCTAssertTrue(try hit(window, 559) === screen)
    XCTAssertTrue(try hit(window, 561) === list)

    // And dark again.
    window.appearance = NSAppearance(named: .darkAqua)
    window.layoutIfNeeded()
    XCTAssertEqual(content.pictureIsUnderGlass, system)
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 560, height: below))
    XCTAssertTrue(try hit(window, 559) === screen)
  }

  /// Not asked for, the surroundings stay out in either appearance.
  func testWithoutTheSurroundingsThePaneIsTheSameInDark() throws {
    let screen = NSView()
    let content = ScreenAndInspector(screen: screen, list: NSView(), listWidth: 300)
    let window = window(content)
    window.appearance = NSAppearance(named: .darkAqua)
    window.layoutIfNeeded()
    XCTAssertFalse(content.pictureIsUnderGlass)
    XCTAssertTrue(screen.superview === content.splitViewItems[0].viewController.view)
  }

  /// The translucent look: a material that shows what's behind the window lies under the whole window, black of the
  /// asked strength over all of it. The title bar is one strip of it from edge to edge, the list's panel starts below
  /// the title bar, and the picture stays where it is, beside the panel and below the title bar.
  func testTheTranslucentLooksMaterialLiesUnderTheWholeWindowAndThePanelStartsBelowTheTitleBar() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(
      screen: screen, list: list, listWidth: 300, pictureUnderGlass: true, seeThrough: (.hudWindow, 0.75))
    let window = window(content)
    window.appearance = NSAppearance(named: .darkAqua)
    window.layoutIfNeeded()
    let frame = window.frame
    let below = window.contentLayoutRect.height
    XCTAssertGreaterThan(frame.height, below)
    XCTAssertFalse(content.pictureIsUnderGlass, "in place of the picture's surroundings")
    XCTAssertEqual(content.splitViewItems[1].behavior, .default, "not the inspector, whose glass is full height")
    let material = try XCTUnwrap(content.materialBehind)
    let tint = try XCTUnwrap(content.tintOverMaterial)
    XCTAssertEqual(material.material, .hudWindow)
    XCTAssertEqual(material.blendingMode, .behindWindow)
    XCTAssertEqual(tint.layer?.backgroundColor?.alpha ?? 0, 0.75, accuracy: 0.001)
    let pane = try XCTUnwrap(screen.superview)
    XCTAssertEqual(pane.subviews.count, 3)
    XCTAssertTrue(pane.subviews[0] === material, "the material at the back")
    XCTAssertTrue(pane.subviews[1] === tint)
    XCTAssertTrue(pane.subviews[2] === screen, "the picture in front")
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 900, height: below))
    XCTAssertEqual(material.convert(material.bounds, to: nil), NSRect(origin: .zero, size: frame.size))

    content.listShown = true
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 600, height: below))
    XCTAssertEqual(list.convert(list.bounds, to: nil), NSRect(x: 600, y: 0, width: 300, height: below))
    // The title bar: the picture's pane's material to the panel's edge, the list's pane's from there on.
    XCTAssertEqual(
      material.convert(material.bounds, to: nil), NSRect(x: 0, y: 0, width: 600, height: frame.height))
    let beside = try XCTUnwrap(content.materialBehindTheList)
    XCTAssertEqual(beside.material, .hudWindow)
    XCTAssertEqual(beside.convert(beside.bounds, to: nil), NSRect(x: 600, y: 0, width: 300, height: frame.height))
    #if compiler(>=6.2)
      if #available(macOS 26, *) {
        let panel = try XCTUnwrap(content.listPanel)
        XCTAssertEqual(
          panel.convert(panel.bounds, to: nil), NSRect(x: 600, y: 0, width: 300, height: below),
          "the panel starts below the title bar")
        XCTAssertTrue(list.isDescendant(of: panel))
      }
    #endif
    XCTAssertTrue(try hit(window, 599) === screen)
    XCTAssertTrue(try hit(window, 599.75) === screen)
    XCTAssertTrue(try hit(window, 601) === list)

    content.listWidth = 340
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.bounds.width, 560)
    XCTAssertEqual(list.bounds.width, 340)

    content.listShown = false
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertEqual(screen.convert(screen.bounds, to: nil), NSRect(x: 0, y: 0, width: 900, height: below))
    for x: CGFloat in [-0.5, -1, -3, -150] {
      XCTAssertTrue(try hit(window, x) === screen, "the picture takes the click \(-x) points from its right edge")
    }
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

  /// The translucent look for pictures: laid out as on the screen, the material under the whole window and the list
  /// below the title bar, in a plain panel with no glass (text on glass draws near black off the screen).
  func testTheTranslucentLookForPicturesHasItsMaterialAndNoGlassPanel() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(
      screen: screen, list: list, listWidth: 300, seeThrough: (.hudWindow, 0.75), forPictures: true)
    let window = window(content)
    content.listShown = true
    window.layoutIfNeeded()
    XCTAssertNotNil(content.materialBehind)
    XCTAssertNotNil(content.materialBehindTheList)
    XCTAssertNil(content.listPanel)
    XCTAssertEqual(content.splitViewItems[1].behavior, .default)
    XCTAssertEqual(list.bounds.width, 300)
    XCTAssertEqual(list.convert(list.bounds, to: nil).maxX, 900)
    XCTAssertEqual(list.bounds.height, screen.bounds.height)
  }

  /// The translucent look as one surface: the list on the same material as the picture, with no panel of glass.
  func testTheTranslucentLookAsOneSurfaceHasNoGlassUnderTheList() throws {
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndInspector(
      screen: screen, list: list, listWidth: 300, seeThrough: (.hudWindow, 0), listOnGlass: false)
    let window = window(content)
    let frame = window.frame
    content.listShown = true
    window.layoutIfNeeded()
    XCTAssertEqual(window.frame, frame)
    XCTAssertNil(content.listPanel)
    XCTAssertEqual(content.materialBehind?.material, content.materialBehindTheList?.material)
    XCTAssertEqual(content.materialBehindTheList?.blendingMode, .behindWindow)
    XCTAssertEqual(list.bounds.width, 300)
    // The two panes meet with nothing between them.
    XCTAssertEqual(screen.convert(screen.bounds, to: nil).maxX, list.convert(list.bounds, to: nil).minX, accuracy: 0.5)
  }

  /// Frosted: the window's content is the system's inspector as wide as the window, one glass from edge to edge and up
  /// under the title bar, with the picture and the list on it and nothing of their own under them. The list shows and
  /// hides with the window's frame as it is, and the picture has every click to the window's left edge.
  func testFrostedTheSystemsInspectorGlassLiesUnderTheWholeWindow() throws {
    #if compiler(>=6.2)
      guard #available(macOS 26, *) else { throw XCTSkip("the system's glass is macOS 26's") }
      _ = NSApplication.shared
      let screen = NSView()
      let list = NSView()
      let content = ScreenAndInspector(
        screen: screen, list: list, listWidth: 300, pictureUnderGlass: true, seeThrough: (.hudWindow, 0.75),
        frosted: true)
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
      // Nothing of the panes' own under the picture or the list: no material, no surroundings, no panel.
      XCTAssertNil(content.materialBehind)
      XCTAssertNil(content.materialBehindTheList)
      XCTAssertNil(content.listPanel)
      XCTAssertFalse(content.pictureIsUnderGlass)
      XCTAssertEqual(content.splitViewItems[1].behavior, .default)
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

  /// For pictures, frosted is left out: glass draws as a flat fill in a window that's never shown.
  func testFrostedIsLeftOutForPictures() {
    let content = ScreenAndInspector(
      screen: NSView(), list: NSView(), listWidth: 300, frosted: true, forPictures: true)
    XCTAssertTrue(content.windowContent === content)
  }
}
