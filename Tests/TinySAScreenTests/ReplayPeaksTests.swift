import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// A replay's peaks: each picture's drawn the way the window showed them when it came (Labels or a Box), a row of the list ringing its own peak in a replayed picture, not another with its number, and the
/// replay's title over the peaks' labels. The list kept on the screen as it grows the window. No window is shown.
@MainActor
final class ReplayPeaksTests: XCTestCase {
  let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 120, 240])

  private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: 1_000_000 + seconds) }

  func testEachPictureIsReplayedWithItsPeaksShownAsTheyWereThen() {
    var shown = PeaksShown(.labels)
    shown.note(.box, at: at(10))
    shown.note(.box, at: at(12))  // the same again: no change
    shown.note(.labels, at: at(20))
    XCTAssertEqual(shown.changes.map(\.display), [.labels, .box, .labels])
    XCTAssertEqual(shown.readouts(at: at(5)), .labels)
    XCTAssertEqual(shown.readouts(at: at(10)), .box)
    XCTAssertEqual(shown.readouts(at: at(19.9)), .box)
    XCTAssertEqual(shown.readouts(at: at(25)), .labels)
  }

  func testWhatCameBeforeTheLongestReplayIsForgotten() {
    var shown = PeaksShown(.labels)
    shown.note(.box, at: at(0))
    shown.note(.labels, at: at(100))
    shown.note(.box, at: at(1000))
    // 360 s back from 1000 Labels showed (from 100 on): kept, the one before it not needed.
    XCTAssertEqual(shown.changes.map(\.display), [.labels, .box])
    XCTAssertEqual(shown.display(at: at(700)), .labels)
    XCTAssertEqual(shown.display(at: at(1000)), .box)
  }

  func testTheWordsOverThePictureAreOverThePeaks() {
    // The notes, and the replay's title and badge: a peak's label never cuts into "1 minute replay".
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    XCTAssertEqual(view.subviews.count, 3)
    for words in view.subviews { XCTAssertGreaterThan(words.layer?.zPosition ?? 0, PeakOverlay.zPosition) }
  }

  func testTheListGrowsTheWindowOnItsScreen() {
    let visible = NSRect(x: -3440, y: -341, width: 3440, height: 1385)
    // Its right edge 272 points from the screen's: 300 more for the list would go 28 past it.
    let grown = NSRect(x: -1671, y: 83, width: 1699, height: 933)
    XCTAssertEqual(AppDelegate.onScreen(grown, visible).minX, -1699)
    XCTAssertEqual(AppDelegate.onScreen(grown, visible).maxX, 0)
    let fits = NSRect(x: -2000, y: 83, width: 1699, height: 933)
    XCTAssertEqual(AppDelegate.onScreen(fits, visible), fits, "Room to its right: where it was")
    let wide = NSRect(x: -3000, y: 83, width: 3600, height: 933)
    XCTAssertEqual(AppDelegate.onScreen(wide, visible).minX, -3440, "Wider than the screen: at its left edge")
  }

  /// Dragging an edge or a corner resizes as any Mac window: exactly what's dragged changes, the picture fitting inside.
  func testADragChangesOnlyWhatsDragged() {
    for size in [NSSize(width: 1200, height: 692), NSSize(width: 960, height: 852), NSSize(width: 2600, height: 1410)] {
      XCTAssertEqual(AppDelegate.resized(size), size)
    }
  }

  /// A window docked full height against the screen's right edge (by macOS's tiling or a window manager), its left
  /// edge dragged 100 points left: 100 points wider, the same height, top and right edge. AppKit keeps the edge not
  /// dragged where it is, and the window takes the size dragged to.
  func testADockedWindowsLeftEdgeDraggedOnlyWidensIt() {
    let visible = NSRect(x: 0, y: 0, width: 3440, height: 1410)
    let docked = NSRect(x: 3440 - 1100, y: 0, width: 1100, height: 1410)
    let size = AppDelegate.resized(NSSize(width: docked.width + 100, height: docked.height))
    let after = NSRect(x: docked.maxX - size.width, y: docked.maxY - size.height, width: size.width, height: size.height)
    XCTAssertEqual(after.height, docked.height)
    XCTAssertEqual(after.maxY, visible.maxY, "its top where it was")
    XCTAssertEqual(after.maxX, visible.maxX, "its right edge where it was")
    XCTAssertEqual(after.width, docked.width + 100)
  }

  /// The side list shown, hidden or widened by its text size keeps the window's frame, as Finder's sidebar does: a
  /// window docked at the screen's right edge (x −900, 900 wide, an external display to the left of the Mac's) stays
  /// exactly there through all three. Only a window too narrow for the list and the picture's smallest grows, its edge
  /// nearer a screen edge kept: the right edge docked right, the left edge elsewhere.
  func testTheSideListKeepsTheWindowsFrame() {
    let visible = NSRect(x: -2560, y: 0, width: 2560, height: 1415)
    let docked = NSRect(x: -900, y: 0, width: 900, height: 1415)
    for least: CGFloat in [480, 780, 825, 870] {  // hidden, then shown at each text size
      XCTAssertEqual(AppDelegate.frameForList(docked, least: least, visible: visible), docked, "\(least)")
    }
    let narrow = NSRect(x: -700, y: 0, width: 700, height: 1415)  // docked right, too narrow for Large's list
    let grown = AppDelegate.frameForList(narrow, least: 870, visible: visible)
    XCTAssertEqual(grown.maxX, narrow.maxX, "its right edge kept")
    XCTAssertEqual(grown.width, 870)
    XCTAssertEqual(grown.minY, narrow.minY)
    XCTAssertEqual(grown.height, narrow.height)
    let left = NSRect(x: -2560, y: 200, width: 700, height: 800)  // docked left
    let wider = AppDelegate.frameForList(left, least: 870, visible: visible)
    XCTAssertEqual(wider.minX, left.minX, "its left edge kept")
    XCTAssertEqual(wider.width, 870)
  }

  /// Zoom, and the View menu's sizes past the screen: the largest window of the picture's shape the screen has room
  /// for, the list's width and the title bar aside.
  func testZoomIsTheLargestExactFit() {
    let chrome = NSSize(width: 0, height: 52)
    let picture = CGSize(width: 480, height: 320)
    let wide = AppDelegate.exactFit(in: NSSize(width: 3440, height: 1410), chrome: chrome, beside: 0, picture: picture)
    XCTAssertEqual(wide, NSSize(width: 2037, height: 1410), "as tall as the screen")
    let narrow = AppDelegate.exactFit(in: NSSize(width: 1512, height: 944), chrome: chrome, beside: 345, picture: picture)
    XCTAssertEqual(narrow.width, 1512, accuracy: 1, "as wide as the screen, the list beside")
    XCTAssertEqual(narrow.height, ((1512.0 - 345) * 320 / 480 + 52).rounded(.down), accuracy: 1)
  }

  /// A stroke whose release never came (the Mac's events for it lost) ends as the next begins, so it fades too.
  func testAStrokeWithoutItsReleaseEndsAsTheNextBegins() throws {
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: 480, height: 320, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    view.show(try XCTUnwrap(context.makeImage()))
    view.inkSeconds = 0.05
    view.tool = .pen
    func event(_ type: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }
    view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 300, y: 300)))
    view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: 340, y: 320)))
    // No release: the next stroke begins.
    view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 500, y: 300)))
    view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: 540, y: 320)))
    view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 540, y: 320)))
    XCTAssertEqual(view.inkStrokes, 2)
    RunLoop.main.run(until: Date().addingTimeInterval(1.5))
    XCTAssertEqual(view.inkStrokes, 0, "both faded and gone")
  }

  /// Replay's title over the picture never takes a click: the pen or a tap reaches the picture under it.
  func testReplaysWordsLetClicksThrough() {
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    view.showReplayTitle("1 minute replay")
    view.showReplayBadge("Replay at 20× · 0:42 behind")
    view.layoutSubtreeIfNeeded()
    XCTAssertTrue(view.hitTest(NSPoint(x: 480, y: 320)) === view, "the title's middle")
    XCTAssertTrue(view.hitTest(NSPoint(x: 480, y: 34)) === view, "the badge at the bottom")
  }

  /// The replay's badge sits where "Live" comes as it ends (the notes' place, over the waterfall), not over the top of
  /// the graph and its labels; above a note shown at the same time.
  func testReplaysBadgeIsWhereLiveComes() throws {
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    view.showReplayBadge("Replay at 20× · 0:42 behind")
    view.layoutSubtreeIfNeeded()
    let badge = try XCTUnwrap(view.subviews.first { $0 is PassingView && $0.frame.height < 60 && !$0.isHidden })
    XCTAssertEqual(badge.frame.minY, 18, accuracy: 0.5, "at the bottom, where the notes go")
    view.flash("Copied")
    view.layoutSubtreeIfNeeded()
    let note = try XCTUnwrap(find(NSTextField.self, in: view, text: "Copied")?.superview)
    XCTAssertGreaterThanOrEqual(badge.frame.minY, note.frame.maxY + 7.5, "above the note")
  }

  private func find<T: NSView>(_ type: T.Type, in view: NSView, text: String) -> T? {
    for sub in view.subviews {
      if let found = sub as? T, (found as? NSTextField)?.stringValue == text { return found }
      if let deeper = find(type, in: sub, text: text) { return deeper }
    }
    return nil
  }

  func testARowRingsItsOwnPeakInAReplayedPicture() {
    let peak = PeakHold.Peak(number: 2, column: 200, row: 50)
    XCTAssertTrue(PeakOverlay.Ring(number: 2, column: 203).matches(peak, in: graph), "Moved a little: the same")
    XCTAssertFalse(PeakOverlay.Ring(number: 2, column: 300).matches(peak, in: graph), "Another peak numbered 2 then")
    XCTAssertFalse(PeakOverlay.Ring(number: 1, column: 200).matches(peak, in: graph))
    XCTAssertTrue(PeakOverlay.Ring(number: 2).matches(peak, in: graph), "Wherever it is")
  }
}
