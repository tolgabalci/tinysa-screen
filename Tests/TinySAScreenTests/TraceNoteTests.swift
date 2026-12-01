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

  /// The title bar's room short for the four Trace buttons: first they say T1 to T4 (VoiceOver still names them),
  /// then one Traces button stands for them (its menu has each trace's menu and Reset), narrower; and they come back.
  /// Measuring hides and shows nothing.
  func testTheFourTraceButtonsGiveWayToOneTracesButton() throws {
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let session = Session()
    let traces = TraceController(session: session, keeper: SetupKeeper(session: session), view: view, menuBarMenu: nil)
    let row = try XCTUnwrap(traces.makeView() as? NSStackView)
    func shown() -> [String] {
      row.arrangedSubviews.filter { !$0.isHidden }.compactMap { ($0 as? OutlinedToolbarItem)?.button.title }
    }
    XCTAssertEqual(shown(), ["Trace 1", "Trace 2", "Trace 3", "Trace 4"])
    let four = traces.rowWidth(together: false, short: false)
    let short = traces.rowWidth(together: false, short: true)
    let one = traces.rowWidth(together: true, short: false)
    XCTAssertLessThan(short, four - 4 * 30, "T1 to T4: each at least 30 points narrower")
    XCTAssertLessThan(one, short / 2, "one button, not four")
    XCTAssertEqual(shown(), ["Trace 1", "Trace 2", "Trace 3", "Trace 4"], "measuring changes nothing shown")

    traces.short = true
    XCTAssertEqual(shown(), ["T1", "T2", "T3", "T4"])
    XCTAssertEqual(row.arrangedSubviews.compactMap { ($0 as? OutlinedToolbarItem)?.button.accessibilityLabel() }.prefix(4),
      ["Trace 1", "Trace 2", "Trace 3", "Trace 4"])
    XCTAssertEqual(traces.rowWidth(together: false, short: true), short, accuracy: 0.5)
    XCTAssertEqual(traces.rowWidth(together: false, short: false), four, accuracy: 0.5)
    XCTAssertEqual(shown(), ["T1", "T2", "T3", "T4"], "measuring changes nothing shown")
    traces.short = false

    traces.together = true
    XCTAssertEqual(shown(), ["Traces"])
    let menu = try XCTUnwrap(traces.togetherButton.menuOnPress)
    XCTAssertEqual(menu.items.first?.title, "Reset tinySA Setup")
    XCTAssertEqual(menu.items.compactMap { $0.submenu?.title }, ["Trace 1", "Trace 2", "Trace 3", "Trace 4"])
    XCTAssertEqual(traces.togetherButton.accessibilityLabel(), "Traces")
    traces.together = false
    XCTAssertEqual(shown(), ["Trace 1", "Trace 2", "Trace 3", "Trace 4"])
  }

  /// A click meant for the note, its button as its time runs out say, never reaches the analyzer as a touch on what's
  /// under it (one changed the bench's frequency line): on the note, or where it was a moment ago, it's the window's.
  func testAClickOnTheNoteOrWhereItJustWasIsntATouch() throws {
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let box = try XCTUnwrap(find(NSButton.self, in: view)?.superview)
    let far = NSPoint(x: 480, y: 320)
    view.advise("Trace 1 is frozen on the tinySA", fix: "Make Trace 1 Live", for: 20) {}
    view.layoutSubtreeIfNeeded()
    let shown = box.frame
    XCTAssertFalse(shown.isEmpty)
    let middle = NSPoint(x: shown.midX, y: shown.midY)
    XCTAssertTrue(view.pressIsTheNotes(at: middle), "on the note")
    XCTAssertFalse(view.pressIsTheNotes(at: far), "the graph's, away from it")

    view.advise(nil)  // its time over, as the click comes
    XCTAssertTrue(box.isHidden)
    XCTAssertTrue(view.pressIsTheNotes(at: middle), "where it was, a moment after")
    XCTAssertTrue(view.pressIsTheNotes(at: NSPoint(x: shown.maxX + 3, y: shown.midY)), "its edge")
    XCTAssertFalse(view.pressIsTheNotes(at: far))
    XCTAssertFalse(
      view.pressIsTheNotes(at: middle, now: Date().addingTimeInterval(ScreenView.noteGrace + 0.1)), "the analyzer's again")

    // A note without a button counts the same: clicks on its words aren't touches either.
    view.flash("Saved")
    view.layoutSubtreeIfNeeded()
    XCTAssertTrue(view.pressIsTheNotes(at: NSPoint(x: box.frame.midX, y: box.frame.midY)))
  }

  /// A note that changes in place (a shorter one shown over advice, its button gone) keeps where it was the window's for
  /// a moment: a click meant for the button, a moment late, isn't a touch on the graph.
  func testANoteThatShrinksKeepsItsOldPlaceForAMoment() throws {
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let button = try XCTUnwrap(find(NSButton.self, in: view))
    let box = try XCTUnwrap(button.superview)
    view.advise("Trace 1 is frozen on the tinySA", fix: "Make Trace 1 Live", for: 20) {}
    view.layoutSubtreeIfNeeded()
    let onButton = box.convert(NSPoint(x: button.frame.midX, y: button.frame.midY), to: view)
    XCTAssertTrue(view.pressIsTheNotes(at: onButton))
    let wide = box.frame
    XCTAssertNil(view.noteGoneFrame)
    view.flash("Saved")  // a flash comes first: shown in its place, its button gone
    view.layoutSubtreeIfNeeded()
    XCTAssertFalse(box.isHidden)
    XCTAssertTrue(button.isHidden)
    XCTAssertEqual(view.noteGoneFrame, wide, "where it was, kept as it changed (it never hid)")
    XCTAssertTrue(view.pressIsTheNotes(at: onButton), "where the button was, a moment after")
  }
}
