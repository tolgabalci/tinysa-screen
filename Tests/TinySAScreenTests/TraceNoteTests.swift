import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// The window's note while its peaks wait for trace 1: its words, and the button beside them that makes trace 1 live.
/// No window is shown.
@MainActor
final class TraceNoteTests: XCTestCase {
  private func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
    for sub in view.subviews {
      if let found = sub as? T { return found }
      if let found = find(type, in: sub) { return found }
    }
    return nil
  }

  func testTheNoteSaysWhyThePeaksWait() {
    XCTAssertEqual(
      TraceController.peaksPausedNote(AnalyzerTraces.Trace(on: false, mode: .live)),
      "Peaks paused: they follow Trace 1 (yellow) live, and it's off on the tinySA.")
    XCTAssertEqual(
      TraceController.peaksPausedNote(AnalyzerTraces.Trace(on: true, mode: .maxHold)),
      "Peaks paused: they follow Trace 1 (yellow) live, and it's in Max Hold on the tinySA.")
    XCTAssertEqual(
      TraceController.peaksPausedNote(AnalyzerTraces.Trace(on: true, mode: .other("TABLE"))),
      "Peaks paused: they follow Trace 1 (yellow) live, and it's in Table on the tinySA.")
    XCTAssertNil(TraceController.peaksPausedNote(AnalyzerTraces.Trace(on: true, mode: .live)))
    XCTAssertNil(TraceController.peaksPausedNote(AnalyzerTraces.Trace(on: true, mode: nil)), "its mode not read")
  }

  func testTheNotesButtonPutsItRightAndOtherNotesComeFirst() throws {
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let button = try XCTUnwrap(find(NSButton.self, in: view))
    let label = try XCTUnwrap(find(NSTextField.self, in: view))
    XCTAssertTrue(button.isHidden)
    var fixed = 0
    view.advise("Peaks paused", fix: "Make Trace 1 Live") { fixed += 1 }
    XCTAssertFalse(button.isHidden)
    XCTAssertEqual(button.title, "Make Trace 1 Live")
    XCTAssertEqual(label.stringValue, "Peaks paused")
    _ = (button.target as AnyObject?)?.perform(button.action, with: button)
    XCTAssertEqual(fixed, 1)

    // The picture not live: its note, no button.
    view.say("The tinySA isn't answering")
    XCTAssertTrue(button.isHidden)
    XCTAssertEqual(label.stringValue, "The tinySA isn't answering")
    view.say(nil)
    XCTAssertFalse(button.isHidden, "back once the picture is")
    XCTAssertEqual(label.stringValue, "Peaks paused")

    // A note for a moment goes over it, then it's back.
    view.flash("Saved")
    XCTAssertTrue(button.isHidden)
    XCTAssertEqual(label.stringValue, "Saved")
    view.advise(nil)
    view.flash("Saved again")
    XCTAssertTrue(button.isHidden)
    let gone = expectation(description: "the moment's note gone")
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { gone.fulfill() }
    wait(for: [gone], timeout: 5)
    XCTAssertTrue(button.isHidden, "no advice left")
    XCTAssertEqual(label.stringValue, "")
  }
}
