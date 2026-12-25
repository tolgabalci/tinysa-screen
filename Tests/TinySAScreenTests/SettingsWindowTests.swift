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

  /// A section opens at its top, however far down the one before was scrolled. Up to 1.9.0 it opened as far down
  /// (2026-12-25).
  func testASectionOpensAtItsTop() throws {
    let settings = SettingsWindow()
    let window = settings.make(on: NSRect(x: 0, y: 0, width: 1280, height: 500))
    func page(_ section: SettingsSection) throws -> NSScrollView {
      settings.choice.section = section
      for _ in 0..<3 {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
      }
      return try XCTUnwrap(scrollView(in: window.contentView), section.rawValue)
    }
    let shown = try page(.peaks)
    let end = try XCTUnwrap(shown.documentView).frame.height - shown.contentView.bounds.height
    XCTAssertGreaterThan(end, 50, "Peaks scrolls")
    shown.contentView.scroll(to: NSPoint(x: 0, y: end))
    shown.reflectScrolledClipView(shown.contentView)
    XCTAssertEqual(try page(.setup).contentView.bounds.minY, 0, accuracy: 0.5, "Recommended Setup at its top")
    window.close()
  }

  /// A scroll bar that takes room (a mouse's) leaves a section with pictures as tall as it is without one. Appearance
  /// was shorter beside one, so in a window just too short for it the bar came and went without end, and AppKit ended
  /// the app (1.8.1).
  func testAScrollBarLeavesASectionAsTallAsItWas() throws {
    let heights = SettingsView.heights()
    let settings = SettingsWindow()
    let window = settings.make(on: NSRect(x: 0, y: 0, width: 2560, height: 1400))
    for section in [SettingsSection.appearance, .gifs] {
      let whole = try XCTUnwrap(heights[section])
      settings.choice.section = section
      window.setContentSize(NSSize(width: SettingsView.openingWidth, height: whole - 60))
      let scroll = try XCTUnwrap(scrollView(in: window.contentView))
      scroll.scrollerStyle = .legacy
      settle(window)
      XCTAssertEqual(scroll.scrollerStyle, .legacy, "the bar takes room")
      let page = try XCTUnwrap(scroll.documentView).frame
      XCTAssertEqual(page.height, whole, accuracy: 0.5, section.rawValue)
      XCTAssertLessThanOrEqual(page.width, scroll.contentView.bounds.width + 0.5, "\(section.rawValue): beside the bar")
    }
    window.close()
  }

  #if DEBUG
    /// Side list text size is one setting shown in two sections, Peaks and Appearance. Chosen in the row (its own
    /// binding, the same in both sections), each section's picture shows the new choice, and set back as View ›
    /// Smaller Text sets it, each is as it was. A section without it stays the same throughout. The window is never
    /// shown: it's pictured as the showcase pictures one.
    func testTheSideListsTextSizeIsOneSettingInTwoPlaces() throws {
      let key = Preferences.Key.sideListTextSize
      let kept = Preferences.defaults.object(forKey: key)
      defer {
        if let kept { Preferences.defaults.set(kept, forKey: key) } else { Preferences.defaults.removeObject(forKey: key) }
      }
      Preferences.defaults.set(SideListTextSize.medium.rawValue, forKey: key)
      let settings = SettingsWindow()
      let window = settings.make(on: NSRect(x: 0, y: 0, width: 2560, height: 1400))
      func picture(_ section: SettingsSection) throws -> Data {
        settings.choice.section = section
        settle(window)
        let image = try XCTUnwrap(Showcase.picture(of: window), section.rawValue)
        return try XCTUnwrap(image.dataProvider?.data as Data?, section.rawValue)
      }
      let medium = (peaks: try picture(.peaks), appearance: try picture(.appearance), recording: try picture(.recording))
      XCTAssertEqual(try picture(.appearance), medium.appearance, "pictured twice, the same")
      XCTAssertEqual(try picture(.peaks), medium.peaks, "pictured twice, the same")
      XCTAssertNotEqual(medium.peaks, medium.appearance)

      // Chosen in the row: either section's row sets this one value.
      let row = SettingsView(choice: SettingsChoice()).sideListTextSizeChoice
      XCTAssertEqual(row.wrappedValue, "medium", "the row shows the setting")
      row.wrappedValue = SideListTextSize.large.rawValue
      XCTAssertEqual(Preferences.defaults.string(forKey: key), "large", "the one setting the side list reads")
      let large = (peaks: try picture(.peaks), appearance: try picture(.appearance), recording: try picture(.recording))
      XCTAssertNotEqual(large.appearance, medium.appearance, "Appearance shows the new size")
      XCTAssertNotEqual(large.peaks, medium.peaks, "and so does Peaks")
      XCTAssertEqual(large.recording, medium.recording, "Recording has no such row")

      // Set back elsewhere (View › Smaller Text writes the same setting): both rows follow.
      Preferences.defaults.set(SideListTextSize.medium.rawValue, forKey: key)
      XCTAssertEqual(try picture(.appearance), medium.appearance, "Appearance as it was")
      XCTAssertEqual(try picture(.peaks), medium.peaks, "Peaks as it was")
      window.close()
    }
  #endif
}
