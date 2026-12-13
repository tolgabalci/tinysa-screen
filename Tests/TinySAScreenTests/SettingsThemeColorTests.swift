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
    func count(within: Int = 24, near colours: (Int, Int, Int)...) throws -> (list: Int, page: Int) {
      let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(Showcase.picture(of: window)))
      var counts = (list: 0, page: 0)
      for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
        for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
          guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
          let (r, g, b) = (Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
          guard colours.contains(where: { abs(r - $0.0) < within && abs(g - $0.1) < within && abs(b - $0.2) < within })
          else { continue }
          if x < rep.pixelsWide * 2 / 7 { counts.list += 1 } else { counts.page += 1 }
        }
      }
      return counts
    }
    // The page's switches and swatch in the colour; the chosen row in its darker shade, light or dark.
    let green = (98, 186, 70)
    let orange = (247, 130, 27)
    let greenShades = [(77, 160, 51), (67, 147, 42)]
    let orangeShades = [(217, 107, 10), (201, 96, 3)]
    func list(_ shades: [(Int, Int, Int)]) throws -> Int { try count(within: 12, near: shades[0], shades[1]).list }
    // Without the keyboard (a window never shown is never in front), the chosen row is grey, as a Mac list's is.
    XCTAssertFalse(choice.listHasKeyboard)
    XCTAssertLessThan(try list(greenShades), 50, "the chosen row grey while the list hasn't the keyboard")
    choice.listHasKeyboard = true  // as the window in front with the list first gives it
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    let before = (list: try list(greenShades), page: try count(near: green).page)
    XCTAssertGreaterThan(before.list, 500, "the chosen row in green's darker shade")
    XCTAssertGreaterThan(before.page, 50, "the switches and the swatch in green")
    Preferences.defaults.set(ThemeColor.orange.rawValue, forKey: Preferences.Key.themeColor)
    ThemeColor.changed()
    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    let after = (list: try list(orangeShades), page: try count(near: orange).page)
    XCTAssertGreaterThan(after.list, before.list / 2, "the chosen row in orange's darker shade")
    XCTAssertGreaterThan(after.page, before.page / 2, "the switches and the swatch in orange")
    XCTAssertLessThan(try list(greenShades) + (try count(near: green).page), 20, "no green left")
    XCTAssertFalse(window.isVisible, "never shown")
  }

  /// On Appearance, in the app's own look and the dark appearance, the Peaks label color dot (Theme Color) follows
  /// the theme colour at once, as the Theme color dot does (1.8.0: it stayed pink through Yellow and Green, its
  /// choice the same, SwiftUI keeping the dot it had drawn).
  func testTheLabelColorDotFollowsOnAppearance() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh settings runs this")
    _ = NSApplication.shared
    let kept = (Preferences.defaults.object(forKey: Preferences.Key.themeColor), ToolbarLook.glass)
    defer {
      Preferences.defaults.set(kept.0, forKey: Preferences.Key.themeColor)
      ToolbarLook.glass = kept.1
    }
    ToolbarLook.glass = false
    Preferences.defaults.set(ThemeColor.pink.rawValue, forKey: Preferences.Key.themeColor)
    let choice = SettingsChoice()
    choice.section = .appearance
    let window = ThemedWindow(contentViewController: NSHostingController(rootView: SettingsView(choice: choice)))
    window.appearance = NSAppearance(named: .darkAqua)
    window.setContentSize(NSSize(width: 700, height: 700))
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    /// The page's saturated colours, in steps of 8, and how many pixels of each.
    func colours() throws -> [String: Int] {
      let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(Showcase.picture(of: window)))
      var seen: [String: Int] = [:]
      for y in 0..<rep.pixelsHigh {
        for x in (rep.pixelsWide * 2 / 7)..<rep.pixelsWide {
          guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
          let (r, g, b) = (Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
          if max(r, g, b) - min(r, g, b) > 90 { seen["\(r / 8 * 8),\(g / 8 * 8),\(b / 8 * 8)", default: 0] += 1 }
        }
      }
      return seen
    }
    let before = try colours()
    let pink = try XCTUnwrap(before.max { $0.value < $1.value }?.key, "the two pink dots")
    XCTAssertGreaterThan(before[pink] ?? 0, 300, "both dots pink")
    for next in [ThemeColor.yellow, .green] {
      Preferences.defaults.set(next.rawValue, forKey: Preferences.Key.themeColor)
      ThemeColor.changed()
      RunLoop.current.run(until: Date().addingTimeInterval(0.5))
      XCTAssertLessThan(try colours()[pink] ?? 0, 20, "\(next): no pink dot left")
    }
    XCTAssertFalse(window.isVisible, "never shown")
  }
}
