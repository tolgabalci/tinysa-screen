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

  /// The window's content runs under its title bar, with the frosted material behind the toolbar and one sheet of it
  /// under the picture and the list, a wash of black over that. The picture and the list begin below the bar, and
  /// the list wears the dark look. The list shown or hidden, the window's frame stays as it is.
  func testTheWholeWindowIsFrosted() throws {
    _ = NSApplication.shared
    let screen = NSView()
    let list = NSView()
    let content = ScreenAndList(screen: screen, list: list, listWidth: 300)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
      styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.toolbar = NSToolbar(identifier: "frost")
    window.toolbarStyle = .unifiedCompact
    window.titlebarAppearsTransparent = true
    window.contentView = content
    window.setSizeBelowBar(NSSize(width: 900, height: 600))
    content.layoutSubtreeIfNeeded()
    let bar = Double(window.barHeight)
    XCTAssertGreaterThan(bar, 20, "the title bar, the toolbar in it")
    XCTAssertEqual(Double(window.frame.height), 600 + bar, accuracy: 0.5, "the bar counted in the window's size")
    XCTAssertEqual(Double(content.frame.height), 600 + bar, accuracy: 0.5, "the content runs under the bar")

    func frosts() -> [Frost] { content.subviews.compactMap { $0 as? Frost } }
    XCTAssertEqual(frosts().count, 2, "one behind the toolbar, one under the picture and the list")
    let frost = try XCTUnwrap(frosts().first { $0 !== content.sheet }, "the frost behind the toolbar")
    XCTAssertEqual(frost.frame.minY, 600, accuracy: 0.5, "it ends where the picture begins")
    XCTAssertEqual(frost.frame.maxY, content.bounds.maxY, accuracy: 0.5, "up to the window's top")
    XCTAssertEqual(frost.frame.width, 900, accuracy: 0.5, "the window's whole width")
    for material in frosts() {
      XCTAssertEqual(
        material.material,
        Frost.material(
          light: !Look.isDark(content.effectiveAppearance), reducesTransparency: Frost.reducesTransparency()))
      XCTAssertEqual(material.blendingMode, .behindWindow)
      XCTAssertEqual(material.state, .followsWindowActiveState)
    }
    XCTAssertEqual(screen.frame, NSRect(x: 0, y: 0, width: 900, height: 600), "the picture begins below the bar")
    // The sheet and its wash under the picture, the window's whole width, whether the list shows or not.
    let below = NSRect(x: 0, y: 0, width: 900, height: 600)
    XCTAssertEqual(content.sheet.frame, below)
    XCTAssertEqual(content.wash.frame, below)
    let washed = Frost.wash(
      light: !Look.isDark(content.effectiveAppearance), reducesTransparency: Frost.reducesTransparency())
    XCTAssertEqual(content.wash.layer?.backgroundColor, washed.cgColor)
    func place(_ view: NSView) throws -> Int { try XCTUnwrap(content.subviews.firstIndex { $0 === view }) }
    XCTAssertLessThan(try place(content.sheet), try place(content.wash), "the wash over the sheet")
    XCTAssertLessThan(try place(content.wash), try place(screen), "the picture over both")

    let frame = window.frame
    content.listShown = true
    content.layoutSubtreeIfNeeded()
    XCTAssertEqual(screen.frame, NSRect(x: 0, y: 0, width: 600, height: 600))
    XCTAssertEqual(list.frame, NSRect(x: 600, y: 0, width: 300, height: 600), "the list begins below the bar")
    XCTAssertEqual(frosts().count, 2, "no sheet of the list's own: it's on the picture's")
    XCTAssertEqual(content.sheet.frame, below)
    XCTAssertLessThan(try place(content.wash), try place(list))
    XCTAssertNil(list.appearance, "dark or light as the window is")
    XCTAssertEqual(window.frame, frame, "the list shown, the window's frame as it was")
    content.listShown = false
    content.layoutSubtreeIfNeeded()
    XCTAssertEqual(screen.frame, NSRect(x: 0, y: 0, width: 900, height: 600))
    XCTAssertEqual(frosts().count, 2)
    XCTAssertEqual(window.frame, frame, "the list hidden, the window's frame as it was")
  }

  /// `setSizeBelowBar` gives the size asked below the title bar, whether the window's content runs under the bar or not.
  func testTheSizeBelowTheBar() {
    _ = NSApplication.shared
    for under in [true, false] {
      var style: NSWindow.StyleMask = [.titled, .closable, .resizable]
      if under { style.insert(.fullSizeContentView) }
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: style, backing: .buffered, defer: false)
      window.toolbar = NSToolbar(identifier: "bar")
      window.toolbarStyle = .unifiedCompact
      window.setSizeBelowBar(NSSize(width: 720, height: 480))
      XCTAssertEqual(Double(window.contentLayoutRect.width), 720, accuracy: 0.5)
      XCTAssertEqual(Double(window.contentLayoutRect.height), 480, accuracy: 0.5, under ? "under the bar" : "below it")
    }
  }

  /// Over the frost the picture's black is cleared, and every other pixel kept as it is.
  func testThePicturesBlackIsCleared() throws {
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: 4, height: 1, bitsPerComponent: 8, bytesPerRow: 16, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let colors: [(CGFloat, CGFloat, CGFloat)] = [(0, 0, 0), (0.05, 0.05, 0.05), (0, 1, 0), (0, 0, 0.5)]
    for (x, color) in colors.enumerated() {
      context.setFillColor(CGColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1))
      context.fill(CGRect(x: x, y: 0, width: 1, height: 1))
    }
    let cleared = try XCTUnwrap(Frost.withoutBlack(try XCTUnwrap(context.makeImage())))
    let bytes = try XCTUnwrap(cleared.dataProvider?.data as Data?)
    let step = cleared.bitsPerPixel / 8
    XCTAssertEqual(bytes[3], 0, "black is see-through")
    XCTAssertEqual(bytes[step + 3], 0, "and so is nearly black")
    XCTAssertEqual(Array(bytes[(2 * step)..<(2 * step + 4)]), [0, 255, 0, 255], "a trace's green stays opaque")
    XCTAssertEqual(bytes[3 * step + 3], 255, "the waterfall's dark blue stays opaque")
  }
}
