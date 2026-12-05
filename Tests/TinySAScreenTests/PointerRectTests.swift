import AppKit
import XCTest

@testable import TinySAScreen

/// The picture's pointer area stops short of the window's edges, where macOS's resize band is: a pointer area that
/// reached into the band lost to it, and a pointer coming back from the next screen kept macOS's arrow over the whole
/// picture. The window here is never shown.
@MainActor
final class PointerRectTests: XCTestCase {
  private func screen(in size: NSSize) -> ScreenView {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered,
      defer: true)
    let view = ScreenView(frame: NSRect(origin: .zero, size: size))
    window.contentView = view
    view.frame = NSRect(origin: .zero, size: size)
    return view
  }

  func testAPictureAcrossTheWholeWidthStopsShortOfBothSides() {
    // 480 × 320 at 1180 points across: the picture fills the width, with a little room above and below.
    let rect = screen(in: NSSize(width: 1180, height: 800)).pointerRect
    XCTAssertEqual(rect.minX, ScreenView.resizeBand, accuracy: 0.01)
    XCTAssertEqual(rect.maxX, 1180 - ScreenView.resizeBand, accuracy: 0.01)
    XCTAssertEqual(rect.minY, (800 - 1180 * 320 / 480) / 2, accuracy: 0.01, "already clear of the bottom edge")
  }

  func testAPictureAcrossTheWholeHeightStopsShortOfTheBottom() {
    // At 1600 × 800 the picture fills the height and leaves room at the sides.
    let rect = screen(in: NSSize(width: 1600, height: 800)).pointerRect
    XCTAssertEqual(rect.minX, 200, accuracy: 0.01, "already clear of the left edge")
    XCTAssertEqual(rect.maxX, 1400, accuracy: 0.01, "already clear of the right edge")
    XCTAssertEqual(rect.minY, ScreenView.resizeBand, accuracy: 0.01)
    XCTAssertEqual(rect.maxY, 800, accuracy: 0.01)
  }
}
