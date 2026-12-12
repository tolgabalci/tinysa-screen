import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The Band menu checks the band the analyzer sweeps now (`BandController.currentBand`, `BandPreset.current`): from
/// the span the analyzer gave and the one the screen shows, none when no band matches, and again as the span changes.
/// No analyzer and no window: the spans are given, and the menu is the menu bar's own, never opened.
@MainActor
final class BandMenuCheckTests: XCTestCase {
  /// The checked items' bands, by name.
  private func checked(_ menu: NSMenu) -> [String] {
    menu.items.filter { $0.state == .on }.compactMap { ($0.representedObject as? BandPreset)?.name }
  }

  func testTheCurrentBandIsCheckedAndFollowsTheSpan() throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let menu = NSMenu(title: "Band")
    let bands = BandController(
      session: Session(), view: ScreenView(frame: NSRect(x: 0, y: 0, width: 600, height: 400)), window: window,
      menuBarMenu: menu)
    let list = Preferences.bandList.groups.flatMap { $0 }
    let band915 = try XCTUnwrap(list.first { $0.range == SweepRange(start: 902_000_000, stop: 928_000_000) })
    let other = try XCTUnwrap(list.first { $0 != band915 })
    var said: SweepRange?
    var onScreen: SweepRange?
    bands.analyzerSpan = { said }
    bands.screenSpan = { onScreen }

    bands.refresh()
    XCTAssertEqual(checked(menu), [], "nothing known: none checked")
    XCTAssertNil(bands.currentBand)

    // 902 to 928 MHz, as the analyzer gives it after a band chosen, Custom Span or its own keypad.
    said = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    bands.spanMayHaveChanged()
    XCTAssertEqual(checked(menu), [band915.name])
    XCTAssertEqual(menu.items.filter { $0.state == .on }.count, 1)

    // Rounded by the analyzer: still 915.
    said = SweepRange(start: 901_999_600, stop: 928_000_300, points: 450)
    bands.spanMayHaveChanged()
    XCTAssertEqual(checked(menu), [band915.name])

    // Another band typed on the tinySA: the screen shows it before anything reads the span.
    onScreen = other.range
    bands.spanMayHaveChanged()
    XCTAssertEqual(checked(menu), [other.name])

    // A span that's no band's: none.
    said = SweepRange(start: 900_000_000, stop: 930_000_000, points: 450)
    onScreen = SweepRange(start: 900_000_000, stop: 930_000_000)
    bands.spanMayHaveChanged()
    XCTAssertEqual(checked(menu), [])

    // From the screen alone (a program has the analyzer), the labels a little off.
    said = nil
    onScreen = SweepRange(start: 902_050_000, stop: 927_950_000)
    bands.spanMayHaveChanged()
    XCTAssertEqual(checked(menu), [band915.name])
    // The item says so to VoiceOver too.
    let item = try XCTUnwrap(menu.items.first { $0.state == .on })
    XCTAssertTrue(item.accessibilityLabel()?.hasSuffix("the current span") == true, item.accessibilityLabel() ?? "")
  }
}
