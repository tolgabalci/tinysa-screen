import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Peaks › Custom Labels…: its words, its picture and the setting, pictured without a window (with
/// TINYSA_SCREEN_TEST_PICTURES set, into that folder); and when a plain click may label.
@MainActor
final class CustomLabelsTests: XCTestCase {
  /// A plain click labels only with the app's peaks shown, on the tinySA's graph, and Custom labels need ⌘-click off.
  func testWhenAPlainClickLabels() {
    XCTAssertTrue(AppDelegate.plainClicksLabel(peaksShown: true, needCommand: false, onGraph: true))
    XCTAssertFalse(AppDelegate.plainClicksLabel(peaksShown: true, needCommand: true, onGraph: true), "the setting on")
    XCTAssertFalse(AppDelegate.plainClicksLabel(peaksShown: false, needCommand: false, onGraph: true), "None, Markers")
    XCTAssertFalse(AppDelegate.plainClicksLabel(peaksShown: true, needCommand: false, onGraph: false), "a menu")
  }

  /// The setting is off unless chosen, and kept.
  func testTheSettingIsOffUnlessChosen() {
    let key = Preferences.Key.customLabelsNeedCommand
    let before = Preferences.defaults.object(forKey: key)
    defer {
      if let before { Preferences.defaults.set(before, forKey: key) } else { Preferences.defaults.removeObject(forKey: key) }
    }
    Preferences.defaults.removeObject(forKey: key)
    XCTAssertFalse(Preferences.customLabelsNeedCommand)
    Preferences.customLabelsNeedCommand = true
    XCTAssertTrue(Preferences.defaults.bool(forKey: key))
  }

  /// The words follow AGENTS.md's rules (no semicolons, no em dashes), say ⌘-click labels a peak where plain clicks
  /// label, and say what's needed with Peaks › None or tinySA Markers.
  func testTheWords() {
    let plain = CustomLabels.lines(needCommand: false, flat: true)
    let command = CustomLabels.lines(needCommand: true, flat: true)
    XCTAssertFalse(
      CustomLabels.lines(needCommand: false, flat: false).contains { $0.contains("held line") },
      "without the flat line, nothing about it")
    XCTAssertTrue(plain[0].hasPrefix("Click a peak to add a custom label."))
    XCTAssertTrue(plain.contains { $0.hasPrefix("⌘-click labels a peak even where a plain click") })
    for lines in [plain, command] {
      XCTAssertTrue(lines.contains { $0.contains("stands over the held line") }, "a label goes only on a true peak")
    }
    XCTAssertTrue(command[0].hasPrefix("⌘-click a peak"))
    XCTAssertTrue(plain.contains { $0.contains("Clear Peaks") })
    XCTAssertTrue(plain.contains { $0.contains("Peaks › Labels and Box") })
    for line in plain + command + [CustomLabels.unavailable(markers: true), CustomLabels.unavailable(markers: false),
      CustomLabels.needCommandTip, CustomLabels.needCommandTitle]
    {
      XCTAssertFalse(line.contains(";"), line)
      XCTAssertFalse(line.contains("—"), line)
    }
  }

  /// The picture: the window's own drawing, a label Peak hold picked and a custom one, filled in the labels' colour.
  func testThePicture() throws {
    let picture = try XCTUnwrap(CustomLabels.picture())
    XCTAssertEqual(picture.size, NSSize(width: 360, height: 222))
    let image = try XCTUnwrap(picture.cgImage(forProposedRect: nil, context: nil, hints: nil))
    // The labels' colour fills the custom label: plenty of its pixels.
    let color = try XCTUnwrap(Preferences.peakLabelColor.color.usingColorSpace(.sRGB))
    let (r, g, b) = (Int(color.redComponent * 255), Int(color.greenComponent * 255), Int(color.blueComponent * 255))
    let data = try XCTUnwrap(image.dataProvider?.data) as Data
    var filled = 0
    let bytes = image.bytesPerRow
    for y in 0..<image.height {
      for x in 0..<image.width {
        let i = y * bytes + x * 4
        if abs(Int(data[i]) - r) < 8, abs(Int(data[i + 1]) - g) < 8, abs(Int(data[i + 2]) - b) < 8 { filled += 1 }
      }
    }
    XCTAssertGreaterThan(filled, 4000, "the custom label filled")
    try save(image, "custom-labels-picture")
  }

  /// The window's content, light and dark, Peaks shown and not, pictured.
  func testTheWindowPictured() throws {
    let keys = [Preferences.Key.peakHold, Preferences.Key.analyzerMarkers]
    let before = keys.map { Preferences.defaults.object(forKey: $0) }
    defer {
      for (key, value) in zip(keys, before) {
        if let value { Preferences.defaults.set(value, forKey: key) } else { Preferences.defaults.removeObject(forKey: key) }
      }
    }
    for (name, peakHold) in [("shown", true), ("none", false)] {
      Preferences.peakHold = peakHold
      Preferences.analyzerMarkers = false
      for dark in [false, true] {
        let view = CustomLabelsView()
          .background(Color(nsColor: .windowBackgroundColor))
          .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        var image: CGImage?
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { image = renderer.cgImage }
        let drawn = try XCTUnwrap(image)
        XCTAssertEqual(drawn.width, Int(CustomLabelsView.width) * 2)
        try save(drawn, "custom-labels-\(name)-\(dark ? "dark" : "light")")
      }
    }
  }

  /// Peaks › List up to 1.7 becomes Labels with the Side List on, the same look; other choices are left alone. The
  /// Side List is off unless chosen, and kept.
  func testListBecomesLabelsWithTheSideList() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "side-list-\(UUID().uuidString)"))
    defaults.set("list", forKey: Preferences.Key.peakDisplay)
    Preferences.moveListToSideList(in: defaults)
    XCTAssertEqual(defaults.string(forKey: Preferences.Key.peakDisplay), "labels")
    XCTAssertTrue(defaults.bool(forKey: Preferences.Key.sideList))
    let box = try XCTUnwrap(UserDefaults(suiteName: "side-list-\(UUID().uuidString)"))
    box.set("box", forKey: Preferences.Key.peakDisplay)
    Preferences.moveListToSideList(in: box)
    XCTAssertEqual(box.string(forKey: Preferences.Key.peakDisplay), "box")
    XCTAssertFalse(box.bool(forKey: Preferences.Key.sideList), "off unless chosen")
    XCTAssertEqual(PeakDisplay.allCases, [.labels, .box])

    let key = Preferences.Key.sideList
    let before = Preferences.defaults.object(forKey: key)
    defer {
      if let before { Preferences.defaults.set(before, forKey: key) } else { Preferences.defaults.removeObject(forKey: key) }
    }
    Preferences.sideList = true
    XCTAssertTrue(Preferences.defaults.bool(forKey: key), "kept")
  }

  /// The Peaks menu: None, Labels, Box, Custom Labels…, Check for tinySA Spurs (no key), tinySA Markers, Side List,
  /// Clear Peaks, then Peak Sounds and Edit Sounds…, in groups, each with its key; Side List and Custom Labels… aren't
  /// choices of the radio group. The View menu has them too, the sounds' items last.
  func testThePeaksMenusOrderAndKeys() {
    let menu = AppDelegate.peaksMenu()
    XCTAssertEqual(
      menu.items.map { $0.isSeparatorItem ? "-" : $0.title },
      [
        "None", "-", "Labels", "Box", "Custom Labels…", "-", "Check for tinySA Spurs", "-", "tinySA Markers", "-",
        "Side List", "Pause Peaks", "Clear Peaks", "-", "Peak Sounds", "Edit Sounds…",
      ])
    let keys = menu.items.filter { !$0.isSeparatorItem }.map {
      Shortcut($0.keyEquivalent, $0.keyEquivalentModifierMask).text
    }
    XCTAssertEqual(keys, ["⌥0", "⌥L", "⌥B", "⌥C", "", "⌥M", "⌘B", "⌥P", "⌘⌫", "⌥S", ""])
    let choices = menu.items.filter { $0.action == #selector(AppDelegate.choosePeaks(_:)) }.map(\.title)
    XCTAssertEqual(choices, ["None", "Labels", "Box", "tinySA Markers"])
    _ = NSApplication.shared
    let bar = makeMenuBar()
    let view = bar.items.first { $0.submenu?.title == "View" }?.submenu
    let peaks = view?.items.first { $0.title == "Peaks" }?.submenu
    XCTAssertEqual(peaks?.items.map(\.title), AppDelegate.peaksItems().map(\.title))
    XCTAssertEqual(peaks?.items.suffix(3).map { $0.isSeparatorItem ? "-" : $0.title }, ["-", "Peak Sounds", "Edit Sounds…"])
  }

  func save(_ image: CGImage, _ name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] else { return }
    let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
  }
}
