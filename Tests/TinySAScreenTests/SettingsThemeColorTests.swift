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
      let picture = try Pixels(try XCTUnwrap(Showcase.picture(of: window)))
      var counts = (list: 0, page: 0)
      for y in stride(from: 0, to: picture.height, by: 2) {
        for x in stride(from: 0, to: picture.width, by: 2) {
          let (r, g, b) = picture[x, y]
          guard colours.contains(where: { abs(r - $0.0) < within && abs(g - $0.1) < within && abs(b - $0.2) < within })
          else { continue }
          if x < picture.width * 2 / 7 { counts.list += 1 } else { counts.page += 1 }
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
      let picture = try Pixels(try XCTUnwrap(Showcase.picture(of: window)))
      var seen: [String: Int] = [:]
      for y in 0..<picture.height {
        for x in (picture.width * 2 / 7)..<picture.width {
          let (r, g, b) = picture[x, y]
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
      // The page's theme pictures are drawn again off the main thread, some seconds later on a busy Mac, and count too
      // where a test before this one had them drawn.
      let latest = Date().addingTimeInterval(15)
      var left = 0
      repeat {
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        left = try colours()[pink] ?? 0
      } while left >= 20 && Date() < latest
      XCTAssertLessThan(left, 20, "\(next): no pink dot left")
    }
    XCTAssertFalse(window.isVisible, "never shown")
  }
}

/// A picture's pixels in sRGB, 0 to 255, as the picture holds them. `NSBitmapImageRep.colorAt(x:y:)` gives a
/// picture's colours in Generic RGB whatever space it's in, so turned into sRGB they came out lighter: green's shade for
/// a chosen row, (77, 160, 51), read as (92, 172, 66), and the test found none of it.
private struct Pixels {
  let width: Int
  let height: Int
  private let bytes: [UInt8]
  struct NoContext: Error {}

  init(_ image: CGImage) throws {
    (width, height) = (image.width, image.height)
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
          bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      return true
    }
    guard drawn else { throw NoContext() }
    self.bytes = bytes
  }

  /// The pixel `x` across and `y` down from the top left.
  subscript(x: Int, y: Int) -> (Int, Int, Int) {
    let at = (y * width + x) * 4
    return (Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
  }
}
