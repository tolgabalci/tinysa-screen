import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// A replay's peaks: each picture's drawn the way the window showed them when it came (Labels, a Box, the List's
/// numbers), a row of the list ringing its own peak in a replayed picture, not another with its number, and the
/// replay's title over the peaks' labels. The list kept on the screen as it grows the window. No window is shown.
@MainActor
final class ReplayPeaksTests: XCTestCase {
  let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 120, 240])

  private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: 1_000_000 + seconds) }

  func testEachPictureIsReplayedWithItsPeaksShownAsTheyWereThen() {
    var shown = PeaksShown(.labels)
    shown.note(.box, at: at(10))
    shown.note(.box, at: at(12))  // the same again: no change
    shown.note(.list, at: at(20))
    XCTAssertEqual(shown.changes.map(\.display), [.labels, .box, .list])
    XCTAssertEqual(shown.readouts(at: at(5), listBeside: true), .labels)
    XCTAssertEqual(shown.readouts(at: at(10), listBeside: true), .box)
    XCTAssertEqual(shown.readouts(at: at(19.9), listBeside: false), .box)
    XCTAssertEqual(shown.readouts(at: at(25), listBeside: true), .numbers, "The list beside the screen: its numbers")
    XCTAssertEqual(shown.readouts(at: at(25), listBeside: false), .box, "No list now: numbers alone say nothing")
  }

  func testWhatCameBeforeTheLongestReplayIsForgotten() {
    var shown = PeaksShown(.labels)
    shown.note(.box, at: at(0))
    shown.note(.list, at: at(100))
    shown.note(.labels, at: at(1000))
    // 360 s back from 1000 the list was shown (from 100 on): kept, the two before it not needed.
    XCTAssertEqual(shown.changes.map(\.display), [.list, .labels])
    XCTAssertEqual(shown.display(at: at(700)), .list)
    XCTAssertEqual(shown.display(at: at(1000)), .labels)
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

  /// Dragging an edge keeps the picture's shape, whichever side leads; as tall as the screen, the window may still grow
  /// wider (the picture black either side), as wide as the screen at the most.
  func testADragKeepsThePicturesShapeUntilTheScreensHeight() {
    let chrome = NSSize(width: 0, height: 52)
    let picture = CGSize(width: 480, height: 320)
    let screen = NSSize(width: 3440, height: 1410)
    let now = NSSize(width: 960, height: 640 + 52)
    func shaped(_ to: NSSize, from: NSSize = now, list: CGFloat = 0, leading: Bool? = nil) -> NSSize {
      AppDelegate.shaped(to, from: from, leading: leading, chrome: chrome, list: list, picture: picture, screen: screen).size
    }
    XCTAssertEqual(shaped(NSSize(width: 1200, height: 692)), NSSize(width: 1200, height: 800 + 52), "wider: taller with it")
    XCTAssertEqual(shaped(NSSize(width: 960, height: 852)), NSSize(width: 1200, height: 852), "taller: wider with it")
    XCTAssertEqual(
      shaped(NSSize(width: 1500, height: 692), from: NSSize(width: 1260, height: 692), list: 300),
      NSSize(width: 1500, height: 800 + 52), "the list's width aside")
    let tall = NSSize(width: 2037, height: 1410)
    XCTAssertEqual(shaped(NSSize(width: 2600, height: 1410), from: tall), NSSize(width: 2600, height: 1410))
    XCTAssertEqual(shaped(NSSize(width: 4000, height: 1410), from: tall), NSSize(width: 3440, height: 1410))
  }

  /// A corner dragged off the picture's shape: the side that leads is decided at the drag's first move and kept, so the
  /// window doesn't swap between two sizes from one move to the next.
  func testACornerDragKeepsTheSideItLedWith() {
    let chrome = NSSize(width: 0, height: 52)
    let picture = CGSize(width: 480, height: 320)
    let start = NSSize(width: 1160, height: 773 + 52)
    var leading: Bool?
    var sizes: [NSSize] = []
    // The mouse taller than the shape and wider a little each move: the height led at first, as it moved more. The
    // last move is far wider: decided afresh it would lead across, but the drag keeps the height.
    for (k, mouse) in [
      NSSize(width: 1165, height: 897), NSSize(width: 1170, height: 902), NSSize(width: 1180, height: 905),
      NSSize(width: 1400, height: 905),
    ].enumerated() {
      let step = AppDelegate.shaped(
        mouse, from: start, leading: leading, chrome: chrome, list: 0, picture: picture, screen: nil)
      if k == 0 { XCTAssertEqual(step.leading, false, "the height moved more") }
      leading = step.leading
      sizes.append(step.size)
    }
    XCTAssertEqual(leading, false, "kept to the drag's end")
    XCTAssertEqual(sizes.map(\.height), [897, 902, 905, 905], "led by the height every move")
    XCTAssertEqual(sizes.map(\.width).map { $0.rounded() }, [1268, 1275, 1280, 1280])
    // A first nudge of a point decides nothing: the next, bigger move does.
    let nudge = AppDelegate.shaped(
      NSSize(width: 1160, height: 774 + 52), from: start, chrome: chrome, list: 0, picture: picture, screen: nil)
    XCTAssertNil(nudge.leading)
    let next = AppDelegate.shaped(
      NSSize(width: 1300, height: 780 + 52), from: start, leading: nudge.leading, chrome: chrome, list: 0,
      picture: picture, screen: nil)
    XCTAssertEqual(next.leading, true, "across, as it moved more")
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
