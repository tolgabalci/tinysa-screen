import AppKit
import SwiftUI
import XCTest

@testable import TinySAScreen

/// The Settings window's height as it opens, in a window that's never shown: tall enough that no section scrolls on
/// a screen that has the room, and as tall as fits, with room above and below, on a shorter one, where the taller
/// sections scroll. Resized smaller by hand, a section scrolls again.
@MainActor
final class SettingsWindowTests: XCTestCase {
  private func scrollView(in view: NSView?) -> NSScrollView? {
    guard let view else { return nil }
    if let scroll = view as? NSScrollView { return scroll }
    for sub in view.subviews { if let found = scrollView(in: sub) { return found } }
    return nil
  }

  private func settle(_ window: NSWindow) {
    for _ in 0..<5 {
      window.contentView?.layoutSubtreeIfNeeded()
      RunLoop.current.run(until: Date().addingTimeInterval(0.08))
    }
  }

  /// How far a section's rows run past what the window shows of them (0 or less: no scrolling).
  private func hidden(_ section: SettingsSection, _ settings: SettingsWindow, _ window: NSWindow) throws -> CGFloat {
    settings.choice.section = section
    settle(window)
    let scroll = try XCTUnwrap(scrollView(in: window.contentView), "\(section)")
    return (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
  }

  func testTheOpeningHeight() {
    XCTAssertEqual(SettingsWindow.openingHeight(tallest: 740, visible: 1410), 740, "a screen with the room")
    XCTAssertEqual(SettingsWindow.openingHeight(tallest: 740, visible: 788), 740, "just the room, 24 above and below")
    XCTAssertEqual(SettingsWindow.openingHeight(tallest: 740, visible: 787), 739, "a point short")
    XCTAssertEqual(SettingsWindow.openingHeight(tallest: 740, visible: 600), 552, "a short screen: 24 above and below")
    XCTAssertEqual(SettingsWindow.openingHeight(tallest: 740, visible: 300), 360, "never under its least height")
    XCTAssertEqual(SettingsWindow.openingHeight(tallest: 200, visible: 1410), 360)
    XCTAssertEqual(SettingsWindow.openingHeight(tallest: 740, visible: nil), 740, "no screen known")
  }

  func testPlacedWithRoomAboveAndBelow() {
    let visible = NSRect(x: 0, y: 40, width: 1440, height: 600)
    func placed(_ y: CGFloat, _ height: CGFloat) -> NSRect {
      SettingsWindow.placed(NSRect(x: 360, y: y, width: 720, height: height), in: visible)
    }
    XCTAssertEqual(placed(200, 300).origin.y, 200, "inside: where it was")
    XCTAssertEqual(placed(400, 300).origin.y, 316, "24 under the top")
    XCTAssertEqual(placed(0, 300).origin.y, 64, "24 over the bottom")
    XCTAssertEqual(placed(300, 552).origin.y, 64, "as tall as fits: 24 either side")
    XCTAssertEqual(placed(300, 552).maxY, 616)
    XCTAssertEqual(placed(0, 700).midY, 340, "taller than the screen: in its middle")
  }

  /// A screen with the room: the window is as tall as its tallest section, and no section scrolls.
  func testNoSectionScrollsOnAScreenWithTheRoom() throws {
    let heights = SettingsView.heights()
    let tallest = try XCTUnwrap(heights.values.max())
    print("settings heights:", SettingsSection.allCases.map { "\($0.rawValue) \(Int(heights[$0] ?? 0))" }.joined(separator: ", "))
    let visible = NSRect(x: 0, y: 0, width: 2560, height: tallest + 2 * SettingsWindow.margin + 200)
    let settings = SettingsWindow()
    let window = settings.make(on: visible)
    settle(window)
    XCTAssertEqual(window.frame.height, tallest, accuracy: 0.5, "as tall as the tallest section")
    XCTAssertEqual(window.frame.width, SettingsView.openingWidth, accuracy: 0.5)
    XCTAssertGreaterThanOrEqual(window.frame.minY, visible.minY + SettingsWindow.margin)
    XCTAssertLessThanOrEqual(window.frame.maxY, visible.maxY - SettingsWindow.margin)
    for section in SettingsSection.allCases {
      XCTAssertLessThanOrEqual(try hidden(section, settings, window), 0.5, "\(section.rawValue) needs no scrolling")
    }
    // Made smaller by hand, a section taller than it scrolls again, and made larger, it doesn't.
    let most = try XCTUnwrap(heights.max { $0.value < $1.value }?.key)
    window.setContentSize(NSSize(width: 720, height: 420))
    XCTAssertEqual(window.frame.height, 420, accuracy: 0.5, "it resizes")
    XCTAssertGreaterThan(try hidden(most, settings, window), 50, "\(most.rawValue) scrolls in a window 420 tall")
    window.setContentSize(NSSize(width: 720, height: tallest + 100))
    XCTAssertEqual(window.frame.height, tallest + 100, accuracy: 0.5, "and grows past its opening height")
    XCTAssertLessThanOrEqual(try hidden(most, settings, window), 0.5)
    window.close()
  }

  /// A short screen: the window is as tall as fits with room above and below, and the tallest section scrolls.
  func testOnAShortScreenItFitsWithRoomAboveAndBelow() throws {
    let heights = SettingsView.heights()
    let most = try XCTUnwrap(heights.max { $0.value < $1.value })
    let visible = NSRect(x: 0, y: 30, width: 1280, height: 560)
    XCTAssertGreaterThan(most.value, visible.height, "the tallest section is taller than this screen")
    let settings = SettingsWindow()
    let window = settings.make(on: visible)
    settle(window)
    XCTAssertEqual(window.frame.height, visible.height - 2 * SettingsWindow.margin, accuracy: 0.5, "as tall as fits")
    XCTAssertEqual(window.frame.minY, visible.minY + SettingsWindow.margin, accuracy: 0.5, "room below")
    XCTAssertEqual(window.frame.maxY, visible.maxY - SettingsWindow.margin, accuracy: 0.5, "room above")
    XCTAssertGreaterThan(try hidden(most.key, settings, window), 20, "\(most.key.rawValue) scrolls")
    let least = try XCTUnwrap(heights.min { $0.value < $1.value })
    if least.value <= window.frame.height {
      XCTAssertLessThanOrEqual(try hidden(least.key, settings, window), 0.5, "\(least.key.rawValue) fits without")
    }
    window.close()
  }

}
