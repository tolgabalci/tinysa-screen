import AppKit
import XCTest

@testable import TinySAScreen

/// Opening the last recording, with the opener stubbed slow (`LastRecordingOpener`): however often its link is pressed
/// while the app that plays it starts, it's opened once. The link shows the open under way at once, in both looks,
/// and is a link again when the open is done, when it failed, or after 10 seconds with no word of it.
@MainActor
final class LastRecordingOpenerTests: XCTestCase {
  private var opened: [(url: URL, done: (Error?) -> Void)] = []
  private var waits: [(seconds: TimeInterval, then: () -> Void)] = []
  private var changes: [URL?] = []
  private var failures: [String] = []
  private var clock: TimeInterval = 1000
  private let first = URL(fileURLWithPath: "/tmp/recording-1.gif")
  private let second = URL(fileURLWithPath: "/tmp/recording-2.gif")

  private func opener() -> LastRecordingOpener {
    let opener = LastRecordingOpener()
    opener.open = { [unowned self] url, done in self.opened.append((url, done)) }
    opener.uptime = { [unowned self] in self.clock }
    opener.after = { [unowned self] seconds, then in self.waits.append((seconds, then)) }
    opener.changed = { [unowned self, unowned opener] in self.changes.append(opener.opening) }
    opener.failed = { [unowned self] url, error in
      self.failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
    }
    return opener
  }

  /// The opener's answer reaches the main thread a moment later.
  private func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }

  /// Eight presses while a slow app starts: opened once, and the link said so from the first.
  func testEightPressesOpenItOnce() {
    let opener = opener()
    XCTAssertNil(opener.opening)
    XCTAssertTrue(opener.press(first), "the first press opens it")
    XCTAssertEqual(opener.opening, first, "and shows at once")
    XCTAssertEqual(changes, [first], "the link is told before the app has answered")
    for press in 2...8 {
      clock += 0.6
      XCTAssertFalse(opener.press(first), "press \(press) does nothing more")
    }
    XCTAssertEqual(opened.count, 1, "eight presses, one open")
    XCTAssertEqual(opened.first?.url, first)
    XCTAssertEqual(changes.count, 1, "nothing else changed for the link")
    XCTAssertEqual(waits.map(\.seconds), [10], "one wait for word of it")
    // The app has it: the link is a link again, and a press opens it again.
    clock += 1
    opened[0].done(nil)
    settle()
    XCTAssertNil(opener.opening)
    XCTAssertEqual(changes, [first, nil])
    XCTAssertTrue(failures.isEmpty)
    XCTAssertTrue(opener.press(first), "once it's open, a press opens it again")
    XCTAssertEqual(opened.count, 2)
    // The first open's wait running out later doesn't end the second.
    waits[0].then()
    XCTAssertEqual(opener.opening, first, "an earlier open's wait is not this one's")
  }

  /// No word of the open: after 10 seconds the link is a link again, by its own wait or at the next press.
  func testAfterTenSecondsTheLinkIsBack() {
    let opener = opener()
    opener.press(first)
    clock += 9.9
    XCTAssertFalse(opener.press(first), "still within its 10 seconds")
    clock += 0.2
    waits[0].then()
    XCTAssertNil(opener.opening, "given up after 10 seconds")
    XCTAssertEqual(changes, [first, nil])
    XCTAssertTrue(opener.press(first), "and a press opens it again")
    XCTAssertEqual(opened.count, 2)
    // With no callback at all (a Mac asleep meanwhile): the press itself sees the time gone.
    clock += 10.5
    XCTAssertTrue(opener.press(first))
    XCTAssertEqual(opened.count, 3)
    // The slow first open answering at last changes nothing for the open under way.
    opened[0].done(nil)
    settle()
    XCTAssertEqual(opener.opening, first)
    opened[2].done(nil)
    settle()
    XCTAssertNil(opener.opening)
  }

  /// An open that failed says so once and gives the link back. A new recording's link opens while an older one's
  /// open is still under way.
  func testAFailedOpenAndANewRecording() {
    let opener = opener()
    opener.press(first)
    XCTAssertTrue(opener.press(second), "another recording isn't held up")
    XCTAssertEqual(opened.map(\.url), [first, second])
    XCTAssertEqual(opener.opening, second)
    opened[0].done(nil)  // the older open's answer: not the one under way
    settle()
    XCTAssertEqual(opener.opening, second)
    opened[1].done(NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "No app opens it."]))
    settle()
    XCTAssertNil(opener.opening)
    XCTAssertEqual(failures, ["recording-2.gif: No app opens it."])
  }

  /// The button while its recording opens, in both looks: its picture dimmed, and it takes no press. Opened, it's a
  /// button again.
  func testTheButtonShowsTheOpenInBothLooks() {
    let look = ToolbarLook.glass
    defer { ToolbarLook.glass = look }
    for glass in [false, true] {
      ToolbarLook.glass = glass
      let button = LastRecordingButton()
      XCTAssertTrue(button.isEnabled, "glass \(glass)")
      XCTAssertEqual(button.imagePosition, .imageOnly)
      button.shows = .opening
      XCTAssertFalse(button.isEnabled, "glass \(glass): no press while it opens")
      XCTAssertEqual(button.imagePosition, .imageOnly, "glass \(glass): still its picture")
      button.shows = .picture
      XCTAssertTrue(button.isEnabled, "glass \(glass): a button again")
      button.shows = .busy("Saving…")
      XCTAssertFalse(button.isEnabled)
      XCTAssertEqual(button.title, "Saving…", "glass \(glass): a GIF in the making is words")
      // Drawn in the picture's place and as large as it (or the spinner where they don't fit), not beside it.
      XCTAssertEqual(button.imagePosition, .imageOnly)
      XCTAssertEqual(button.image?.accessibilityDescription, "Saving…")
      button.shows = .picture
      XCTAssertEqual(button.title, "Last recording")
    }
  }

  /// The app a click opens the recording in: the Mac's app for GIFs where it plays them, the browser where that app
  /// shows them still or there's none, and the Mac's app all the same with no browser.
  func testTheAppARecordingOpensIn() {
    let preview = (url: URL(fileURLWithPath: "/System/Applications/Preview.app"), id: "com.apple.Preview" as String?)
    let player = (url: URL(fileURLWithPath: "/Applications/GIF Player.app"), id: "com.example.gifplayer" as String?)
    let chrome = URL(fileURLWithPath: "/Applications/Google Chrome.app")
    let safari = URL(fileURLWithPath: "/Applications/Safari.app")
    XCTAssertEqual(LastRecordingOpener.viewer(gifApp: preview, browser: chrome), chrome, "Preview shows a GIF still")
    XCTAssertEqual(LastRecordingOpener.viewer(gifApp: preview, browser: safari), safari, "whichever browser the Mac has")
    XCTAssertEqual(LastRecordingOpener.viewer(gifApp: player, browser: chrome), player.url, "an app that plays GIFs")
    XCTAssertEqual(LastRecordingOpener.viewer(gifApp: nil, browser: safari), safari, "no app for GIFs")
    XCTAssertEqual(LastRecordingOpener.viewer(gifApp: preview, browser: nil), preview.url, "no browser: the Mac's app")
    XCTAssertNil(LastRecordingOpener.viewer(gifApp: nil, browser: nil))
  }
}
