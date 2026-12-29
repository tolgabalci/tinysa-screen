import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The scene for no tinySA (`ConnectSceneView`): when it shows and when not, what it says, and that it does nothing
/// while it can't be seen. Its look is the showcase's (TINYSA_SCREEN_SHOWCASE_CONNECT).
@MainActor
final class ConnectSceneTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

  override func setUp() async throws {
    try await super.setUp()
    ConnectSceneView.reducesMotion = { false }
  }

  override func tearDown() async throws {
    ConnectSceneView.reducesMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    try await super.tearDown()
  }

  // MARK: When

  func testItComesOnceNothingWasFoundForAMoment() {
    var rule = ConnectSceneRule()
    XCTAssertEqual(rule.shown(at: at(0)), .picture)  // starting: nothing said yet
    rule.said(Status.notFound, at: at(0))
    XCTAssertEqual(rule.shown(at: at(0.1)), .nothing)  // neither the note nor the scene
    XCTAssertEqual(rule.next(after: at(0.1)), at(ConnectSceneRule.wait))
    XCTAssertEqual(rule.shown(at: at(ConnectSceneRule.wait)), .scene)
    XCTAssertNil(rule.next(after: at(ConnectSceneRule.wait)))
  }

  func testAnAnalyzerFoundAtOnceShowsNoScene() {
    var rule = ConnectSceneRule()
    XCTAssertFalse(rule.picture())
    rule.said(nil, at: at(0))
    XCTAssertEqual(rule.shown(at: at(60)), .picture)
    // Found on the second look.
    var late = ConnectSceneRule()
    late.said(Status.notFound, at: at(0))
    XCTAssertTrue(late.picture())
    XCTAssertNil(late.next(after: at(0.1)))
    XCTAssertEqual(late.shown(at: at(5)), .nothing)  // the picture is there, and the note still to go
    late.said(nil, at: at(5))
    XCTAssertEqual(late.shown(at: at(5)), .picture)
  }

  func testItGoesWithTheFirstPicture() {
    var rule = ConnectSceneRule()
    rule.said(Status.notFound, at: at(0))
    XCTAssertEqual(rule.shown(at: at(9)), .scene)
    XCTAssertTrue(rule.picture())
    XCTAssertFalse(rule.picture())  // once
    XCTAssertEqual(rule.shown(at: at(9)), .nothing)
    rule.said(nil, at: at(9))
    XCTAssertEqual(rule.shown(at: at(9)), .picture)
  }

  func testAnAnalyzerThatWentHasItsNoteUntilTheNextSearch() {
    var rule = ConnectSceneRule()
    rule.said(nil, at: at(0))
    rule.said(Status.disconnected, at: at(10))
    XCTAssertEqual(rule.shown(at: at(10.5)), .picture)
    var back = rule
    back.said(nil, at: at(12))  // found again: no scene
    XCTAssertEqual(back.shown(at: at(20)), .picture)
    rule.said(Status.notFound, at: at(11))
    XCTAssertEqual(rule.shown(at: at(11)), .scene)
  }

  func testEveryOtherNoteStaysANote() {
    for note in [
      "Starting…", "The tinySA is in use by CuteCom. Its screen appears here when that program is done.",
      "The tinySA doesn't answer over USB. Switch it off and on, or plug its cable in again.",
      "Waiting for the tinySA. Check that it's switched on and connected by USB.",
    ] {
      var rule = ConnectSceneRule()
      rule.said(Status.notFound, at: at(0))
      rule.said(note, at: at(5))
      XCTAssertEqual(rule.shown(at: at(60)), .picture, note)
    }
  }

  func testAReplayHasThePictureToItself() {
    var rule = ConnectSceneRule()
    rule.said(Status.notFound, at: at(0))
    rule.replaying = true
    XCTAssertEqual(rule.shown(at: at(5)), .picture)
    XCTAssertNil(rule.next(after: at(0.1)))
    rule.replaying = false
    XCTAssertEqual(rule.shown(at: at(6)), .scene)
  }

  /// With no tinySA nothing is live as a replay is over, and it isn't said to be. With one, and with a tinySA that's there
  /// and waited for, it's as ever.
  func testAReplayOverWithNoTinySASaysNothingIsLive() {
    for note in [Status.notFound, Status.disconnected] {
      XCTAssertNil(ConnectSceneRule.replayOver(caughtUp: true, note: note))
      XCTAssertEqual(ConnectSceneRule.replayOver(caughtUp: false, note: note), "Replay stopped.")
    }
    for note in [nil, "Waiting for the tinySA. Check that it's switched on and connected by USB."] as [String?] {
      XCTAssertEqual(ConnectSceneRule.replayOver(caughtUp: true, note: note), "Live")
      XCTAssertEqual(ConnectSceneRule.replayOver(caughtUp: false, note: note), "Replay stopped. Back to live.")
    }
  }

  // MARK: In the picture's view

  private func view(_ size: CGSize = CGSize(width: 960, height: 640)) -> ScreenView {
    let view = ScreenView(frame: CGRect(origin: .zero, size: size))
    view.sides = .window(list: 0)
    return view
  }

  func testTheViewSaysTheScenesWordsAndGoesBack() throws {
    let view = view()
    view.say(Status.notFound, shown: .nothing)
    XCTAssertNil(view.connectScene)
    view.say(Status.notFound, shown: .scene)
    let scene = try XCTUnwrap(view.connectScene)
    XCTAssertEqual(
      view.accessibilityValue() as? String, "No tinySA connected. Connect it by USB and switch it on.")
    XCTAssertFalse(scene.isAccessibilityElement())  // the view is the one element
    XCTAssertNil(scene.hitTest(CGPoint(x: 100, y: 100)))
    view.say(nil)
    XCTAssertNil(view.connectScene)
    XCTAssertEqual(view.accessibilityValue() as? String, "Live")
  }

  func testNothingMovesWhileItCantBeSeen() throws {
    let view = view()
    view.say(Status.notFound, shown: .scene)
    let scene = try XCTUnwrap(view.connectScene)
    scene.layoutSubtreeIfNeeded()
    XCTAssertGreaterThan(scene.movingLayers, 10)
    XCTAssertGreaterThan(scene.animationsRunning, 10)
    view.drawingPaused = true
    XCTAssertEqual(scene.animationsRunning, 0)
    view.drawingPaused = false
    XCTAssertGreaterThan(scene.animationsRunning, 10)
  }

  func testOneStillPictureWithReduceMotion() throws {
    ConnectSceneView.reducesMotion = { true }
    let view = view()
    view.say(Status.notFound, shown: .scene)
    let scene = try XCTUnwrap(view.connectScene)
    scene.layoutSubtreeIfNeeded()
    XCTAssertGreaterThan(scene.movingLayers, 10)
    XCTAssertEqual(scene.animationsRunning, 0)
  }

  /// The window's sheet or glass shows through everywhere but in the parts and the letters: no plate behind the scene or
  /// its words, at any moment of the turn or of a fade.
  func testNothingIsDrawnBehindIt() throws {
    let size = CGSize(width: 960, height: 640)
    for look in [NSAppearance.Name.darkAqua, .aqua] {
      let view = view(size)
      view.appearance = NSAppearance(named: look)
      // Its layers hang together only in a window. This one is never shown.
      let window = NSWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      window.contentView = view
      view.blackIsClear = true  // as in the window, in every look
      view.say(Status.notFound, shown: .scene)
      let scene = try XCTUnwrap(view.connectScene)
      for (moment, fade) in [(0.3, 1.0), (2.9, 1), (6.2, 1), (6.95, 1), (6.2, 0.5)] {
        scene.standsAt = moment
        view.layoutSubtreeIfNeeded()
        scene.alphaValue = fade
        window.displayIfNeeded()
        let context = try XCTUnwrap(
          CGContext(
            data: nil, width: 960, height: 640, bitsPerComponent: 8, bytesPerRow: 960 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        try XCTUnwrap(view.layer).render(in: context)
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let stage = scene.stageLayer.frame
        /// How much of a box is drawn on at all, from 0 to 1.
        func drawn(_ box: CGRect) -> Double {
          var count = 0
          for y in Int(box.minY)..<Int(box.maxY) {
            for x in Int(box.minX)..<Int(box.maxX) where bytes[((639 - y) * 960 + x) * 4 + 3] > 2 { count += 1 }
          }
          return Double(count) / Double(box.width * box.height)
        }
        let what = "\(look.rawValue) at \(moment), faded to \(fade)"
        XCTAssertGreaterThan(drawn(stage), 0.3, what)  // it's there
        XCTAssertEqual(drawn(CGRect(x: 0, y: 0, width: 960, height: Int(stage.minY))), 0, what)
        // Over it only the soft end of the circle's shadow.
        XCTAssertLessThan(drawn(CGRect(x: 0, y: Int(stage.maxY) + 1, width: 960, height: 639 - Int(stage.maxY))), 0.005, what)
        // Between the tinySA and the Mac, over the cable; and beside the words, on their own lines.
        XCTAssertEqual(drawn(CGRect(x: 350, y: Int(stage.maxY) - 200, width: 60, height: 190)), 0, what)
        let words = CGRect(x: Int(stage.minX), y: Int(stage.minY), width: Int(stage.width), height: 60)
        XCTAssertEqual(drawn(CGRect(x: words.minX, y: words.minY, width: 200, height: words.height)), 0, what)
        // The letters alone: a plate would fill the box round them.
        XCTAssertLessThan(drawn(CGRect(x: 380, y: words.minY, width: 200, height: words.height)), 0.45, what)
        XCTAssertGreaterThan(drawn(CGRect(x: 380, y: words.minY, width: 200, height: words.height)), 0.05, what)
      }
    }
  }

  // MARK: Its size and its turn

  func testItFitsWithWordsThatCanBeRead() {
    for size in [CGSize(width: 440, height: 293), CGSize(width: 450, height: 300), CGSize(width: 960, height: 640),
      CGSize(width: 700, height: 1200), CGSize(width: 2500, height: 1400)]
    {
      let fit = ConnectSceneView.Fit(in: size)
      XCTAssertLessThanOrEqual(ConnectSceneStory.stage.width * fit.scale, size.width, "\(size)")
      XCTAssertLessThanOrEqual(fit.height, size.height, "\(size)")
      XCTAssertGreaterThanOrEqual(fit.line, 13, "\(size)")
      XCTAssertGreaterThan(fit.scale, 0.35, "\(size)")
      XCTAssertLessThanOrEqual(fit.scale, ConnectSceneView.largest, "\(size)")
    }
  }

  /// While the window's edge is dragged, what's drawn is scaled, and drawn again once the size stands still.
  func testADragOfTheWindowsEdgeOnlyScalesIt() throws {
    let view = view()
    view.say(Status.notFound, shown: .scene)
    let scene = try XCTUnwrap(view.connectScene)
    scene.layoutSubtreeIfNeeded()
    scene.scalesFirst = { true }
    let (before, parts) = (scene.stageLayer.frame, try XCTUnwrap(scene.stageLayer.sublayers))
    for width in stride(from: 940.0, through: 480, by: -20) {
      view.setFrameSize(CGSize(width: width, height: 640))
      view.layoutSubtreeIfNeeded()
      scene.layoutSubtreeIfNeeded()
      XCTAssertTrue(scene.area.insetBy(dx: -1, dy: -1).contains(scene.stageLayer.frame), "\(width)")
    }
    XCTAssertTrue(scene.stageLayer.sublayers?.first === parts.first)
    XCTAssertLessThan(scene.stageLayer.frame.width, before.width * 0.6)
    let scaled = scene.stageLayer.frame
    RunLoop.main.run(until: Date().addingTimeInterval(ConnectSceneView.settles + 0.3))
    XCTAssertFalse(scene.stageLayer.sublayers?.first === parts.first)
    XCTAssertTrue(CATransform3DIsIdentity(scene.stageLayer.transform))
    XCTAssertEqual(scene.stageLayer.frame.width, scaled.width, accuracy: 25)
    XCTAssertGreaterThan(scene.animationsRunning, 10)
  }

  /// Never two cables at once: the plugged one has gone before the next turn's loose one comes.
  func testThereIsOneCableAtATime() {
    typealias Story = ConnectSceneStory
    for t in stride(from: 0, through: Story.turn, by: 0.01) {
      XCTAssertEqual(min(Story.cableIn.at(t), Story.cableOut.at(t)), 0, accuracy: 1e-9, "two cables at \(t)")
    }
  }

  /// The end of a turn is the start of the next: nothing of it is left, and the next one's cable is there.
  func testATurnEndsAsItBegins() {
    typealias Story = ConnectSceneStory
    for track in [Story.screenOn, Story.windowOn, Story.circleSize, Story.cableWords, Story.switchWords] {
      XCTAssertEqual(track.at(Story.turn), 0, accuracy: 1e-9)
      XCTAssertEqual(track.at(0), 0, accuracy: 1e-9)
    }
    XCTAssertEqual(Story.leaving(Story.turn), 0, accuracy: 1e-9)
    XCTAssertEqual(Story.cableIn.at(Story.turn), 0, accuracy: 1e-9)
    XCTAssertEqual(Story.cableOut.at(Story.turn), 1, accuracy: 1e-9)
    XCTAssertEqual(Story.plugGap.at(0), Double(Story.gap), accuracy: 1e-9)
    XCTAssertEqual(Story.plugGap.at(2), 0, accuracy: 1e-9)
  }
}
