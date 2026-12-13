import AppKit
import SwiftUI
import XCTest

@testable import TinySAScreen

/// Settings drawn again in the theme colour as it changes, in a window never shown (on demand: it waits on the run
/// loop). 1.8.0: the chosen section's row, the switches that are on and the Theme Color swatch kept the colour before
/// until the page was drawn again, as SwiftUI draws a style or a switch again only when what it's given changes. The
/// chosen row is in the theme colour only while the list has the keyboard.
@MainActor
final class SettingsThemeColorTests: XCTestCase {
  func testSettingsFollowTheThemeColorAtOnce() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh settings runs this")
    _ = NSApplication.shared
    let kept = Preferences.defaults.object(forKey: Preferences.Key.themeColor)
    defer { Preferences.defaults.set(kept, forKey: Preferences.Key.themeColor) }
    Preferences.defaults.set(ThemeColor.green.rawValue, forKey: Preferences.Key.themeColor)
    let choice = SettingsChoice()
    choice.section = .peaks  // its switches, and Label color's Theme Color swatch
    let window = ThemedWindow(contentViewController: NSHostingController(rootView: SettingsView(choice: choice)))
    window.setContentSize(NSSize(width: 700, height: 700))
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    /// How many pixels of the list and of the page are near the colour.
    func count(near colour: (Int, Int, Int)) throws -> (list: Int, page: Int) {
      let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(Showcase.picture(of: window)))
      var counts = (list: 0, page: 0)
      for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
        for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
          guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
          let (r, g, b) = (Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
          guard abs(r - colour.0) < 24, abs(g - colour.1) < 24, abs(b - colour.2) < 24 else { continue }
          if x < rep.pixelsWide * 2 / 7 { counts.list += 1 } else { counts.page += 1 }
        }
      }
      return counts
    }
    let green = (98, 186, 70)
    let orange = (247, 130, 27)
    // Without the keyboard (a window never shown is never in front), the chosen row is grey, as a Mac list's is.
    XCTAssertFalse(choice.listHasKeyboard)
    XCTAssertLessThan(try count(near: green).list, 50, "the chosen row grey while the list hasn't the keyboard")
    choice.listHasKeyboard = true  // as the window in front with the list first gives it
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    let before = try count(near: green)
    XCTAssertGreaterThan(before.list, 500, "the chosen row in green")
    XCTAssertGreaterThan(before.page, 50, "the switches and the swatch in green")
    Preferences.defaults.set(ThemeColor.orange.rawValue, forKey: Preferences.Key.themeColor)
    ThemeColor.changed()
    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    let after = try count(near: orange)
    XCTAssertGreaterThan(after.list, before.list / 2, "the chosen row in orange")
    XCTAssertGreaterThan(after.page, before.page / 2, "the switches and the swatch in orange")
    let left = try count(near: green)
    XCTAssertLessThan(left.list + left.page, 20, "no green left")
    XCTAssertFalse(window.isVisible, "never shown")
  }
}
