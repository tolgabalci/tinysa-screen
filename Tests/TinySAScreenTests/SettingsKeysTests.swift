import AppKit
import XCTest

@testable import TinySAScreen

/// The keyboard in Settings, in a window that's never shown: the list of sections has the keyboard as the window
/// opens, ↑ and ↓ move through the sections with no going round, and every other key goes on to the window.
@MainActor
final class SettingsKeysTests: XCTestCase {
  private func key(_ special: NSEvent.SpecialKey, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
    let characters = String(UnicodeScalar(UInt32(special.rawValue))!)
    // An arrow's event says the function and number pad keys too, as the keyboard's do.
    return try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers.union([.function, .numericPad]), timestamp: 0,
        windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters,
        isARepeat: false, keyCode: 0))
  }

  private func opened() throws -> (SettingsWindow, NSWindow, SectionKeysView) {
    let settings = SettingsWindow()
    let window = settings.make(on: NSRect(x: 0, y: 0, width: 1440, height: 900))
    for _ in 0..<3 {
      window.contentView?.layoutSubtreeIfNeeded()
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    settings.focusList(of: window)
    return (settings, window, try XCTUnwrap(settings.choice.keys))
  }

  func testAMoveStopsAtTheEnds() {
    let all = SettingsSection.allCases
    XCTAssertEqual(SettingsSection.recording.moved(.down), .gifs)
    XCTAssertEqual(SettingsSection.gifs.moved(.up), .recording)
    XCTAssertEqual(all[0].moved(.up), all[0], "no going round at the top")
    XCTAssertEqual(all[all.count - 1].moved(.down), all[all.count - 1], "nor at the bottom")
    XCTAssertEqual(SettingsSection.peaks.moved(.first), all[0])
    XCTAssertEqual(SettingsSection.peaks.moved(.last), all[all.count - 1])
    // Down from the first reaches every section in the list's order, once each.
    var (walked, at) = ([all[0]], all[0])
    while at.moved(.down) != at {
      at = at.moved(.down)
      walked.append(at)
    }
    XCTAssertEqual(walked, all)
  }

  func testTheKeysAListTakes() {
    func move(_ key: NSEvent.SpecialKey?, _ modifiers: NSEvent.ModifierFlags = []) -> SectionMove? {
      SectionMove(key: key, modifiers: modifiers)
    }
    XCTAssertEqual(move(.upArrow), .up)
    XCTAssertEqual(move(.downArrow), .down)
    XCTAssertEqual(move(.downArrow, [.function, .numericPad]), .down, "as a keyboard's arrow says it")
    XCTAssertEqual(move(.downArrow, .shift), .down)
    XCTAssertEqual(move(.upArrow, .option), .first)
    XCTAssertEqual(move(.downArrow, .option), .last)
    XCTAssertEqual(move(.home), .first)
    XCTAssertEqual(move(.end), .last)
    XCTAssertNil(move(.upArrow, .command), "left to the window")
    XCTAssertNil(move(.downArrow, .control))
    XCTAssertNil(move(.leftArrow))
    XCTAssertNil(move(.rightArrow))
    XCTAssertNil(move(.tab), "Tab goes on to the page's controls")
    XCTAssertNil(move(nil), "a letter")
  }

  /// The list has the keyboard as Settings opens, and is where the window's Tab order starts.
  func testTheListHasTheKeyboardAsSettingsOpens() throws {
    let (_, window, keys) = try opened()
    XCTAssertTrue(window.firstResponder === keys)
    XCTAssertTrue(window.initialFirstResponder === keys)
    XCTAssertTrue(keys.acceptsFirstResponder)
    XCTAssertTrue(keys.canBecomeKeyView, "a stop whatever the Mac's keyboard navigation setting, as a list is")
    XCTAssertFalse(window.isVisible, "never shown")
  }

  /// ↑ and ↓ move through the sections and the page follows; at an end a key does nothing.
  func testArrowsMoveThroughTheSections() throws {
    let (settings, window, keys) = try opened()
    let all = SettingsSection.allCases
    XCTAssertEqual(settings.choice.section, all[0])
    keys.keyDown(with: try key(.upArrow))
    XCTAssertEqual(settings.choice.section, all[0], "at the top: stays")
    for expected in all.dropFirst() {
      keys.keyDown(with: try key(.downArrow))
      XCTAssertEqual(settings.choice.section, expected)
      XCTAssertEqual(keys.accessibilityValue() as? String, expected.name, "what VoiceOver says of the list")
    }
    keys.keyDown(with: try key(.downArrow))
    XCTAssertEqual(settings.choice.section, all[all.count - 1], "at the bottom: stays")
    keys.keyDown(with: try key(.upArrow, .option))
    XCTAssertEqual(settings.choice.section, all[0])
    keys.keyDown(with: try key(.end))
    XCTAssertEqual(settings.choice.section, all[all.count - 1])
    keys.keyDown(with: try key(.home))
    XCTAssertEqual(settings.choice.section, all[0])
    XCTAssertTrue(window.firstResponder === keys, "the list keeps the keyboard as it moves")
  }

  /// A key that isn't the list's leaves the section alone and goes on up the responder chain.
  func testOtherKeysGoOn() throws {
    let (settings, _, keys) = try opened()
    settings.choice.section = .peaks
    let passed = Passed()
    keys.nextResponder = passed
    for event in [try key(.leftArrow), try key(.tab), try key(.upArrow, .command)] { keys.keyDown(with: event) }
    XCTAssertEqual(settings.choice.section, .peaks)
    XCTAssertEqual(passed.count, 3, "each handed on")
  }

  private final class Passed: NSResponder {
    var count = 0
    override func keyDown(with event: NSEvent) { count += 1 }
  }

  /// VoiceOver has the list as one element that says the section shown.
  func testTheListIsOneElementForVoiceOver() throws {
    let (settings, _, keys) = try opened()
    XCTAssertTrue(keys.isAccessibilityElement())
    XCTAssertEqual(keys.accessibilityRole(), .list)
    XCTAssertEqual(keys.accessibilityLabel(), "Settings sections")
    settings.choice.section = .bands
    XCTAssertEqual(keys.accessibilityValue() as? String, "Bands")
  }
}
