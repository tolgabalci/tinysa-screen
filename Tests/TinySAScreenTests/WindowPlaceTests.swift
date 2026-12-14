import AppKit
import XCTest

@testable import TinySAScreen

/// The window goes back to the screen it was on (`WindowPlace`), whatever that screen's visible part is now (1.8.0:
/// AppKit's saved frame found no screen when the menu bar or the Dock had changed the visible part, and the window
/// opened on the main screen).
final class WindowPlaceTests: XCTestCase {
  func testTheWindowGoesBackToItsScreen() {
    let external = NSRect(x: -3440, y: -341, width: 3440, height: 1440)
    let frame = NSRect(x: -2347, y: 25, width: 1900, height: 678)
    // The visible part 1,410 high when it was saved and 1,440 now: the frame as it was.
    let visible = NSRect(x: -3440, y: -341, width: 3440, height: 1440)
    XCTAssertEqual(WindowPlace.place(frame, savedOn: external, on: external, visible: visible), frame)
    // The screens arranged again: the window moves with its screen.
    let moved = external.offsetBy(dx: 5000, dy: 341)
    XCTAssertEqual(
      WindowPlace.place(frame, savedOn: external, on: moved, visible: moved),
      frame.offsetBy(dx: 5000, dy: 341))
    // A visible part smaller than the frame: inside it.
    let small = NSRect(x: -3440, y: -341, width: 1600, height: 600)
    let inside = WindowPlace.place(frame, savedOn: external, on: external, visible: small)
    XCTAssertTrue(small.contains(inside), "\(inside) inside \(small)")
  }

  /// A window widened for a recording goes back to its frame from before, left edge and all, unless it was moved since:
  /// a window docked at the screen's right edge, moved left to widen, comes back to the edge.
  func testAWidenedWindowGoesBackWhereItWas() {
    let before = NSRect(x: 740, y: 40, width: 700, height: 600)
    let widened = NSRect(x: 690, y: 40, width: 750, height: 600)  // moved left by the widening, at the edge
    XCTAssertEqual(AppDelegate.narrowedFrame(now: widened, before: before, widenedTo: widened), before)
    var moved = widened
    moved.origin = NSPoint(x: 300, y: 120)  // the person moved it while it was wide
    XCTAssertEqual(
      AppDelegate.narrowedFrame(now: moved, before: before, widenedTo: widened),
      NSRect(x: 300, y: 120, width: 700, height: 600), "where the person put it, at its width from before")
  }

  /// It goes back only once the recording stops, and only when the room the widening found is there: against the
  /// title bar's starting room it narrowed back mid-recording and widened again, over and over.
  func testAWidenedWindowNarrowsBackOnlyAfterTheRecording() {
    let before = NSRect(x: 0, y: 0, width: 700, height: 600)
    XCTAssertFalse(AppDelegate.narrowsBack(recording: true, itemsWidth: 600, reserve: 50, before: before))
    XCTAssertTrue(AppDelegate.narrowsBack(recording: false, itemsWidth: 600, reserve: 50, before: before))
    XCTAssertFalse(
      AppDelegate.narrowsBack(recording: false, itemsWidth: 660, reserve: 59, before: before), "Stop's room not there")
  }

  /// A window narrower than its own narrowest, as a frame the other look saved can be, goes out to that narrowest, on
  /// its screen, before anything widens it: widened from 480 points, Liquid Glass's window stayed at 805 points.
  func testAWindowNarrowerThanItsNarrowestGoesOutToIt() {
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 875)
    XCTAssertEqual(
      AppDelegate.outToNarrowest(NSRect(x: 100, y: 40, width: 480, height: 600), least: 672.5, visible: screen),
      NSRect(x: 100, y: 40, width: 673, height: 600))
    XCTAssertEqual(
      AppDelegate.outToNarrowest(NSRect(x: 960, y: 40, width: 480, height: 600), least: 673, visible: screen),
      NSRect(x: 767, y: 40, width: 673, height: 600), "kept on its screen at the right edge")
    XCTAssertNil(AppDelegate.outToNarrowest(NSRect(x: 0, y: 0, width: 700, height: 600), least: 673, visible: screen))
  }

  /// A widening ends once no recording runs: back to the width from before where everything fits there, else letting
  /// go of its room, so the window can be narrowed again. Its raised narrowest stayed until the app restarted.
  func testAWideningLetsGoOnceNoRecordingRuns() {
    let before = NSRect(x: 0, y: 0, width: 700, height: 600)
    XCTAssertNil(AppDelegate.wideningEnds(recording: true, itemsWidth: 600, reserve: 50, before: before))
    XCTAssertEqual(AppDelegate.wideningEnds(recording: false, itemsWidth: 600, reserve: 50, before: before), .narrowBack)
    XCTAssertEqual(AppDelegate.wideningEnds(recording: false, itemsWidth: 576, reserve: 229, before: before), .letGo)
  }

  /// Saved while widened for a recording, a quit or a crash among them, the window's place keeps the frame it narrows
  /// back to, where the person put it if they moved it: it opened wide after a quit mid-recording.
  func testAWidenedWindowsPlaceKeepsItsWidthFromBefore() {
    let before = NSRect(x: 740, y: 40, width: 700, height: 600)
    let widened = NSRect(x: 690, y: 40, width: 750, height: 600)
    XCTAssertEqual(AppDelegate.frameToKeep(now: widened, widenedFrom: before, widenedTo: widened), before)
    let moved = NSRect(x: 300, y: 120, width: 750, height: 600)
    XCTAssertEqual(
      AppDelegate.frameToKeep(now: moved, widenedFrom: before, widenedTo: widened),
      NSRect(x: 300, y: 120, width: 700, height: 600))
    XCTAssertEqual(AppDelegate.frameToKeep(now: widened, widenedFrom: nil, widenedTo: nil), widened, "not widened")
    let narrower = NSRect(x: 740, y: 40, width: 650, height: 600)  // narrowed by the person: theirs stands
    XCTAssertEqual(AppDelegate.frameToKeep(now: narrower, widenedFrom: before, widenedTo: widened), narrower)
  }
}
