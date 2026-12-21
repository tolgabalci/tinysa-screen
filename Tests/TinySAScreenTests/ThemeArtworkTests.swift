import AppKit
import Combine
import XCTest

@testable import TinySAScreen
@testable import TinySAKit

/// The pictures of Settings' themes: drawn from the frame and hold that come with the app, the hold kept as text and
/// read back the same.
final class ThemeArtworkTests: XCTestCase {
  func testHoldReadsBackAsSaved() throws {
    let source = try XCTUnwrap(ThemeArtwork.source, "Resources/ThemeArt's frame and hold")
    XCTAssertGreaterThan(source.hold.peaks.count, 3)
    XCTAssertNotNil(source.hold.scale)
    let again = try XCTUnwrap(PeakHold.State(savedText: source.hold.savedText, screen: source.screen))
    XCTAssertEqual(again.savedText, source.hold.savedText)
    XCTAssertEqual(again, source.hold)
  }

  /// The arrows move the ring and choose nothing, so moving past Liquid Glass never offers its restart: Space or
  /// Return chooses the picture the ring is on. Other keys go on.
  @MainActor
  func testArrowsMoveTheRingAndSpaceOrReturnChooses() {
    let keys = ThemeKeys()
    keys.reset(to: 1, count: 4, columns: 1)
    let view = ThemeKeysView()
    view.keys = keys
    var chosen: [Int] = []
    let listening = keys.chose.sink { chosen.append($0) }
    defer { listening.cancel() }
    func press(_ characters: String, _ code: UInt16) {
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
      view.keyDown(with: event!)
    }
    let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
    let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
    press(up, 126)
    XCTAssertEqual(keys.focused, 0)
    press(up, 126)
    XCTAssertEqual(keys.focused, 0, "no further than the first")
    press(down, 125)
    press(down, 125)
    XCTAssertEqual(keys.focused, 2)
    XCTAssertEqual(chosen, [], "arrows choose nothing")
    press(" ", 49)
    XCTAssertEqual(chosen, [2])
    press(down, 125)
    press("\r", 36)
    XCTAssertEqual(chosen, [2, 3])
  }

  /// With the theme colour the Mac's own, the pictures are those of the fixed colour it is: each of the Mac's accents,
  /// in dark and light, is its own (the owner's pink Mac has Pink's).
  @MainActor
  func testTheMacsAccentIsItsOwnFixedColour() throws {
    for name in [NSAppearance.Name.darkAqua, .aqua] {
      let appearance = try XCTUnwrap(NSAppearance(named: name))
      for theme in ThemeColor.allCases where theme != .macOS {
        appearance.performAsCurrentDrawingAppearance {
          XCTAssertEqual(ThemeArtwork.nearest(to: theme.fixed!), theme, "\(theme) in \(name.rawValue)")
        }
      }
    }
  }

  /// Every picture, as Settings and the editor draw them: seconds in a debug build, so in the on-demand suite.
  func testEveryPictureIsDrawn() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh themes")
    var dark = PeakLook(readouts: .labels)
    dark.labelColor = .orange
    let began = Date()
    // THEME_ART_COLOUR=pink: in that theme colour (Orange unless told).
    let colour = ProcessInfo.processInfo.environment["THEME_ART_COLOUR"].flatMap(ThemeColor.init) ?? .orange
    let made = ThemeArtwork.draw(colour: colour, dark: dark, light: dark, glass: true)
    print("Drew the themes' pictures in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
    // THEME_ART_PICTURES=<folder>: the pictures saved there, to look at.
    if let folder = ProcessInfo.processInfo.environment["THEME_ART_PICTURES"] {
      let named = made.strips.map { ("strip-\($0.key)", $0.value) } + made.gifs.map { ("gif-\($0.key)", $0.value) }
      for (name, image) in named {
        let url = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
        if let to = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
          CGImageDestinationAddImage(to, image, nil)
          CGImageDestinationFinalize(to)
        }
      }
    }
    for theme in [PictureTheme.dark, .light] {
      let gif = try XCTUnwrap(made.gifs[theme], "\(theme)")
      XCTAssertEqual([gif.width, gif.height], [268, 171])
    }
    for look in ["dark", "light", "glass"] {
      let strip = try XCTUnwrap(made.strips[look], look)
      XCTAssertEqual(strip.width, ThemeArtwork.stripPixels, look)
    }
  }
}
