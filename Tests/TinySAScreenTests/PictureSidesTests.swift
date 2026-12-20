import AppKit
import XCTest

@testable import TinySAScreen

/// The room at the picture's left and right in the window: the same gap seen at both sides whatever the window's and
/// the picture's shapes, never under the least, and what goes by the picture's place going with it. The window here is
/// never shown.
@MainActor
final class PictureSidesTests: XCTestCase {
  private var window: NSWindow!

  private func screen(_ size: NSSize, _ sides: PictureSides) -> ScreenView {
    _ = NSApplication.shared
    window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let view = ScreenView(frame: NSRect(origin: .zero, size: size))
    view.sides = sides
    window.contentView = view
    view.frame = NSRect(origin: .zero, size: size)
    return view
  }

  private func picture(_ width: Int, _ height: Int) throws -> CGImage {
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    return try XCTUnwrap(context.makeImage())
  }

  /// With the list hidden (0) and shown at each text size's room before its words, in narrow, wide and tall windows,
  /// with a tinySA Ultra's picture and another program's.
  func testTheTwoGapsAreTheSame() throws {
    for image in [try picture(480, 320), try picture(320, 240), try picture(1000, 400)] {
      for list: CGFloat in [0, 9, 10, 13, 26] {
        for size in [NSSize(width: 480, height: 320), NSSize(width: 1000, height: 640), NSSize(width: 1400, height: 500),
          NSSize(width: 900, height: 1300)]
        {
          let view = screen(size, .window(list: list))
          view.show(image)
          let area = view.pictureArea
          let name = "\(image.width) × \(image.height) in \(size), the list's room \(list)"
          XCTAssertEqual(area.minX, size.width + list - area.maxX, accuracy: 0.01, name)
          XCTAssertGreaterThanOrEqual(area.minX, PictureSides.least - 0.01, name)
          XCTAssertLessThanOrEqual(area.maxX, size.width + 0.01, "under the list: \(name)")
          XCTAssertEqual(area.width / area.height, CGFloat(image.width) / CGFloat(image.height), accuracy: 0.001, name)
        }
      }
    }
  }

  /// The default window, and the window at twice the analyzer's size beside the list: the picture at exactly 960 × 640.
  func testAWindowWiderByItsSidesKeepsThePictureAtTwiceItsSize() {
    for list: CGFloat in [0, 10] {
      let sides = PictureSides.window(list: list)
      let area = screen(NSSize(width: 960 + sides.width, height: 640), sides).pictureArea
      XCTAssertEqual(area, CGRect(x: 20, y: 0, width: 960, height: 640))
    }
    // Zoom: as wide as the screen, the gaps counted.
    let fit = AppDelegate.exactFit(
      in: NSSize(width: 1040, height: 2000), chrome: .zero, beside: 40, picture: CGSize(width: 480, height: 320))
    XCTAssertEqual(fit, NSSize(width: 1040, height: 666))
  }

  /// The analyzer's pixels and the pointer's area go with the picture, and a drag from the gap moves the window.
  func testClicksGoWithThePictureAndTheGapMovesTheWindow() throws {
    let view = screen(NSSize(width: 1000, height: 640), .window(list: 0))
    view.controllable = true
    view.inFront = true
    XCTAssertNil(view.pixel(atPoint: NSPoint(x: 19, y: 320)))
    XCTAssertEqual(view.pixel(atPoint: NSPoint(x: 21, y: 639))?.x, 0)
    XCTAssertEqual(view.pixel(atPoint: NSPoint(x: 21, y: 639))?.y, 0)
    XCTAssertEqual(view.pixel(atPoint: NSPoint(x: 979, y: 1))?.x, 479)
    XCTAssertEqual(view.pointerRect, CGRect(x: 20, y: 4, width: 960, height: 636), "clear of the resize band at the sides")
    var (drags, taps) = (0, 0)
    view.dragWindow = { _ in drags += 1 }
    view.onTap = { _, _, _ in taps += 1 }
    for start: CGFloat in [10, 990] {
      for (type, x) in [(NSEvent.EventType.leftMouseDown, start), (.leftMouseDragged, start - 20), (.leftMouseUp, start - 20)] {
        let event = try XCTUnwrap(
          NSEvent.mouseEvent(
            with: type, location: NSPoint(x: x, y: 320), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1))
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        default: view.mouseUp(with: event)
        }
      }
    }
    XCTAssertEqual(drags, 2)
    XCTAssertEqual(taps, 0)
  }

  /// The gaps change as the side list shows: the picture at its new place, and the notes over its middle.
  func testTheNotesStayOverThePicturesMiddle() throws {
    let view = screen(NSSize(width: 990, height: 640), .window(list: 0))
    view.sides = .window(list: 10)
    view.say("The tinySA is paused")
    view.layoutSubtreeIfNeeded()
    let note = try XCTUnwrap(view.subviews.first { !$0.isHidden })
    XCTAssertEqual(note.frame.midX, view.pictureArea.midX, accuracy: 1)
    XCTAssertEqual(view.pictureArea.midX, 500, accuracy: 0.01)
  }
}
