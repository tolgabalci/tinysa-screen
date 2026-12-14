import AppKit
import XCTest

@testable import TinySAScreen

/// The speaker beside Peaks in the toolbar: Peak Sounds on or off, the same setting as ⌥S, the Peaks menu and
/// Settings › Peak Sounds.
@MainActor
final class PeakSoundsButtonTests: XCTestCase {
  /// What a click on the speaker asks of the app.
  private final class App: NSObject {
    var asked = 0
    @objc func togglePeakSounds(_ sender: Any?) { asked += 1 }
  }

  /// On, the speaker is on with its waves. Off, it's off and crossed out. A click turns it the other way and asks the
  /// app, and the setting then has the last word.
  func testTheSpeakerFollowsPeakSounds() throws {
    _ = NSApplication.shared  // a click's action goes by the application
    let button = ToolbarButton()
    button.setButtonType(.pushOnPushOff)
    button.imagePosition = .imageOnly
    let app = App()
    button.target = app
    button.action = #selector(App.togglePeakSounds(_:))

    AppDelegate.showPeakSounds(true, on: button)
    XCTAssertEqual(button.state, .on)
    let waves = try XCTUnwrap(AppDelegate.speaker(on: true))
    XCTAssertTrue(button.image === waves, "the speaker with its waves")
    XCTAssertTrue(waves.isTemplate, "in the toolbar's ink")

    button.performClick(nil)
    XCTAssertEqual(app.asked, 1, "a click asks the app to turn the sounds off")
    XCTAssertEqual(button.state, .off)
    AppDelegate.showPeakSounds(false, on: button)
    XCTAssertEqual(button.state, .off)
    let crossed = try XCTUnwrap(AppDelegate.speaker(on: false))
    XCTAssertTrue(button.image === crossed, "the speaker crossed out")
    XCTAssertFalse(crossed === waves)

    // Turned on elsewhere (⌥S, the Peaks menu, Settings): the speaker follows.
    AppDelegate.showPeakSounds(true, on: button)
    XCTAssertEqual(button.state, .on)
    XCTAssertTrue(button.image === waves, "each picture made once")
  }

  /// In the app's own look both pictures are its line icons, the speaker's waves and the cross where they were.
  func testBothPicturesAreLineIcons() {
    XCTAssertEqual(LineIcon.named("speaker.wave.2"), .speaker)
    XCTAssertEqual(LineIcon.named("speaker.slash"), .speakerOff)
  }
}
