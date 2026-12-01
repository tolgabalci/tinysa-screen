import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// The window's note when Trace 1 stops being live (its peaks off): what's wrong with Trace 1, and the button beside
/// the note that makes it live, for a while. No window is shown.
@MainActor
final class TraceNoteTests: XCTestCase {
  private func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
    for sub in view.subviews {
      if let found = sub as? T { return found }
      if let found = find(type, in: sub) { return found }
    }
    return nil
  }

  func testTraceOnesProblemForThePeaks() {
    XCTAssertEqual(TraceController.traceOneProblem(AnalyzerTraces.Trace(on: false, mode: .live)), "off")
    XCTAssertEqual(TraceController.traceOneProblem(AnalyzerTraces.Trace(on: true, mode: .maxHold)), "in Max Hold")
    XCTAssertEqual(TraceController.traceOneProblem(AnalyzerTraces.Trace(on: true, mode: .other("TABLE"))), "in Table")
    XCTAssertNil(TraceController.traceOneProblem(AnalyzerTraces.Trace(on: true, mode: .live)))
    XCTAssertNil(TraceController.traceOneProblem(AnalyzerTraces.Trace(on: true, mode: nil)), "its mode not read")
    XCTAssertNil(TraceController.traceOneProblem(nil), "not read")
    XCTAssertEqual(
      TraceController.traceOneProblem(AnalyzerTraces.Trace(on: true, mode: .live), subtract: true), "showing SUBTRACT")
    XCTAssertEqual(
      TraceController.traceOneProblem(AnalyzerTraces.Trace(on: false, mode: .live), subtract: true), "off",
      "off first")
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
    let over = expectation(description: "the moment's note gone")
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { over.fulfill() }
    wait(for: [over], timeout: 5)
    XCTAssertFalse(button.isHidden, "the advice back after the moment's note")
    XCTAssertEqual(label.stringValue, "Peaks paused")
    // Taken back while a moment's note shows: nothing after it.
    view.flash("Saved again")
    view.advise(nil)
    XCTAssertTrue(button.isHidden)
    let gone = expectation(description: "the second moment's note gone")
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { gone.fulfill() }
    wait(for: [gone], timeout: 5)
    XCTAssertTrue(button.isHidden, "no advice left")
    XCTAssertEqual(label.stringValue, "")

    // Advice for a while: gone by itself.
    view.advise("Trace 1 is off", fix: "Make Trace 1 Live", for: 0.5) {}
    XCTAssertFalse(button.isHidden)
    let timeUp = expectation(description: "the advice's time over")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { timeUp.fulfill() }
    wait(for: [timeUp], timeout: 3)
    XCTAssertTrue(button.isHidden)
    XCTAssertEqual(label.stringValue, "")
  }
}
