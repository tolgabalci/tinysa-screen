import AppKit
import XCTest

@testable import TinySAScreen

/// The shortcuts as the menus show them, first in the buttons' tooltips, and each once in the menu bar.
@MainActor
final class ShortcutTests: XCTestCase {
  func testTheTextIsAsMenusShowIt() {
    XCTAssertEqual(Shortcut.record.text, "⌘R")
    XCTAssertEqual(Shortcut.stopAndSave.text, "⌥⌘R")
    XCTAssertEqual(Shortcut.stopAndCopy.text, "⌥⌘C")
    XCTAssertEqual(Shortcut.reset.text, "⌃⌘R")
    XCTAssertEqual(Shortcut.waterfall.text, "⌥⌘W")
    XCTAssertEqual(Shortcut.openLastRecording.text, "⌘O")
    XCTAssertEqual(Shortcut.clearPeaks.text, "⌥⌘⌫")
    XCTAssertEqual(Shortcut.replay.text, "⌫")
    XCTAssertEqual(Shortcut.escape.text, "⎋")
    XCTAssertEqual(Shortcut.returnKey.text, "↩")
    XCTAssertEqual(Shortcut.space.text, "Space")
    XCTAssertEqual(Shortcut("z", [.command, .shift, .option, .control]).text, "⌃⌥⇧⌘Z")
  }

  func testTheShortcutsComeFirstInATooltip() {
    XCTAssertEqual(Shortcut.tip(.pen, "Draws on the picture."), "⌘D\nDraws on the picture.")
    XCTAssertEqual(
      Shortcut.tip(either: [.returnKey, .saveGIF], "Saves the GIF in ~/Desktop"), "↩ or ⌘S\nSaves the GIF in ~/Desktop")
    XCTAssertEqual(
      Shortcut.tip(
        [(.record, "Stops and opens the editor"), (.stopAndSave, "Stops and saves the GIF"),
         (.stopAndCopy, "Stops and copies the GIF")],
        "Stops recording."),
      "⌘R  Stops and opens the editor\n⌥⌘R  Stops and saves the GIF\n⌥⌘C  Stops and copies the GIF\nStops recording.")
  }

  /// The menu bar has each shortcut once (none taken twice, the new ones among them), and the window's menus and
  /// tooltips show the menu bar's.
  func testTheMenuBarHasEachShortcutOnce() throws {
    _ = NSApplication.shared
    let bar = makeMenuBar()
    var seen: [String: String] = [:]
    var shortcuts: [String: Shortcut] = [:]
    func walk(_ menu: NSMenu) {
      for item in menu.items {
        if let submenu = item.submenu { walk(submenu) }
        guard !item.keyEquivalent.isEmpty else { continue }
        let shortcut = Shortcut(item.keyEquivalent, item.keyEquivalentModifierMask)
        if let other = seen[shortcut.text] {
          XCTFail("\(shortcut.text) is both \(other) and \(item.title)")
        }
        seen[shortcut.text] = item.title
        shortcuts[item.title] = shortcut
      }
    }
    walk(bar)
    XCTAssertEqual(shortcuts["Record GIF"], .record)
    XCTAssertEqual(shortcuts["Stop & Save Recording"], .stopAndSave)
    XCTAssertEqual(shortcuts["Stop & Copy Recording"], .stopAndCopy)
    XCTAssertEqual(shortcuts["Open Last Recording"], .openLastRecording)
    XCTAssertEqual(shortcuts["Copy Screenshot"], .copyScreenshot)
    XCTAssertEqual(shortcuts["Back to the tinySA's Main Screen"], .escape)
    XCTAssertEqual(shortcuts["Pointer"], .pointer)
    XCTAssertEqual(shortcuts["Pen"], .pen)
    XCTAssertEqual(shortcuts["Replay"], .replay)
    XCTAssertEqual(shortcuts["Peak Hold"], .peakHold)
    XCTAssertEqual(shortcuts["Clear Peaks"], .clearPeaks)
    XCTAssertEqual(shortcuts["Waterfall"], .waterfall)
    XCTAssertEqual(shortcuts["Reset tinySA Setup"], .reset)
  }
}
