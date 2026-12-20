import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// Last recording's preview, never put on the screen: its words, its frame's size, and when it shows and goes as
/// the pointer moves between the toolbar's picture and the preview.
@MainActor
final class RecordingPreviewTests: XCTestCase {
  private let url = URL(fileURLWithPath: "/Users/name/Downloads/tinySA 2026-12-12 at 10.42.31.gif")
  private let pacific = TimeZone(identifier: "America/Los_Angeles")!

  private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

  private func frame(width: Int = 960, height: Int = 640) throws -> CGImage {
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    return try XCTUnwrap(context.makeImage())
  }

  // MARK: Its words

  /// The start with its seconds, a dash, the end: AM and PM on a 12-hour Mac, neither on a 24-hour one.
  func testTheTimesFollowTheMacsClock() {
    let recorded = (start: date("2026-12-12T10:42:07-08:00"), end: date("2026-12-12T10:42:31-08:00"))
    XCTAssertEqual(
      RecordingPreview.times(recorded, locale: Locale(identifier: "en_US"), timeZone: pacific)
        .replacingOccurrences(of: "\u{202F}", with: " "),
      "10:42:07 AM – 10:42:31 AM")
    XCTAssertEqual(
      RecordingPreview.times(recorded, locale: Locale(identifier: "en_GB"), timeZone: pacific), "10:42:07 – 10:42:31")
    let overNoon = (start: date("2026-12-12T11:59:50-08:00"), end: date("2026-12-12T12:00:10-08:00"))
    XCTAssertEqual(
      RecordingPreview.times(overNoon, locale: Locale(identifier: "en_US"), timeZone: pacific)
        .replacingOccurrences(of: "\u{202F}", with: " "),
      "11:59:50 AM – 12:00:10 PM")
  }

  /// A recording's times come from its own file: the comment tinySA Screen writes at its start.
  func testTheTimesAreReadFromTheGIFsComment() throws {
    let comment = "tinySA Ultra+ ZS406 · 2026-12-12T10:42:07-08:00 to 2026-12-12T10:42:31-08:00 · tinySA Screen 1.8.0"
    let recorded = try XCTUnwrap(GIFComment.recorded(in: comment))
    XCTAssertEqual(recorded.start, date("2026-12-12T10:42:07-08:00"))
    XCTAssertEqual(recorded.end, date("2026-12-12T10:42:31-08:00"))
    XCTAssertNil(GIFComment.recorded(in: "made by something else"))
    XCTAssertNil(GIFComment.recorded(in: "2026-12-12T10:42:31-08:00 to 2026-12-12T10:42:07-08:00"), "ends before it began")
  }

  /// The link is the whole path, with no ~, and has ~ only where the whole path wouldn't fit the preview.
  func testTheLinkIsTheWholePathWhereItFits() {
    XCTAssertEqual(RecordingPreview.path(url) { _ in true }, "/Users/name/Downloads/tinySA 2026-12-12 at 10.42.31.gif")
    let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/a.gif")
    XCTAssertEqual(RecordingPreview.path(home) { _ in true }, home.path)
    XCTAssertEqual(RecordingPreview.path(home) { !$0.hasPrefix("/") }, "~/Downloads/a.gif", "too wide whole")
  }

  /// The two hints, written as the toolbar's tooltips are: the keys, then what they do.
  func testTheHints() {
    let hints = RecordingPreview.hints(viewer: "Chrome")
    XCTAssertEqual(hints.map(\.keys), ["⌘O or click", "⌥-click"], "two lines and no more")
    XCTAssertEqual(hints.map(\.does), ["Opens in Chrome", "Shows more options"])
    XCTAssertEqual(RecordingPreview.hints(viewer: nil).first?.does, "Opens the recording", "no app known")
    XCTAssertEqual(
      RecordingPreview.help(url, viewer: "Chrome"),
      "⌘O or click  Opens in Chrome\n⌥-click  Shows more options\n/Users/name/Downloads/tinySA 2026-12-12 at 10.42.31.gif")
  }

  /// The frame at the screen's own pixels: a GIF at two pixels a pixel is 480 points across on a Retina screen and
  /// 960 on one of a pixel a point, never under 480 and never more than the screen has room for.
  func testTheFramesSize() {
    let room = NSSize(width: 960, height: 700)
    func size(_ width: CGFloat, _ height: CGFloat, backing: CGFloat, most: NSSize = room) -> NSSize {
      RecordingPreview.pictureSize(pixels: NSSize(width: width, height: height), backing: backing, most: most)
    }
    XCTAssertEqual(size(960, 640, backing: 2), NSSize(width: 480, height: 320))
    XCTAssertEqual(size(960, 640, backing: 1), NSSize(width: 960, height: 640))
    XCTAssertEqual(size(480, 320, backing: 2), NSSize(width: 480, height: 320), "a small GIF: each pixel four of the screen's")
    XCTAssertEqual(size(1920, 1280, backing: 2), NSSize(width: 960, height: 640))
    XCTAssertEqual(size(1920, 1280, backing: 1), NSSize(width: 960, height: 640), "no wider than the room")
    XCTAssertEqual(size(960, 640, backing: 1, most: NSSize(width: 960, height: 400)), NSSize(width: 600, height: 400), "nor taller")
  }

  // MARK: Its content

  /// The file's path in the heading's font, in its own link colour, on two lines broken after a slash where it's long,
  /// never wider than the frame and never cut short there.
  func testALongPathWrapsInTheHeadingsFont() throws {
    let long = URL(
      fileURLWithPath: "/Users/name/Library/Mobile Documents/com~apple~CloudDocs/Lab recordings/December/tinySA 2026-12-12 at 10.42.31.gif")
    let content = RecordingPreview.Content(url: long, frame: try frame(), recorded: nil, viewer: nil)
    let controller = RecordingPreviewController(content, screen: nil, backing: 2, room: NSSize(width: 960, height: 700))
    let view = controller.view
    view.layoutSubtreeIfNeeded()
    let link = controller.link
    XCTAssertEqual(link.font, controller.titleLabel.font, "the heading's font and size")
    XCTAssertEqual(link.title, long.path, "the whole path, on two lines")
    let line = NSLayoutManager().defaultLineHeight(for: try XCTUnwrap(link.font))
    XCTAssertGreaterThan(link.frame.height, line * 1.5, "two lines")
    XCTAssertLessThanOrEqual(link.frame.height, line * 2 + 1, "two at most")
    XCTAssertLessThanOrEqual(link.frame.width, controller.picture.frame.width)
    XCTAssertEqual(RecordingPreviewController.LinkButton.lines(long.path, font: try XCTUnwrap(link.font), width: 480), 2)
    // Longer than two lines even with ~ (outside the home folder here): still two lines, the end of the second left
    // out, the whole path on its tooltip.
    let longer = URL(
      fileURLWithPath: long.path.replacingOccurrences(of: "/December/", with: "/December/A folder with a long name/Another one/"))
    let other = RecordingPreviewController(
      RecordingPreview.Content(url: longer, frame: try frame(), recorded: nil, viewer: nil), screen: nil, backing: 2,
      room: NSSize(width: 960, height: 700))
    other.view.layoutSubtreeIfNeeded()
    XCTAssertGreaterThan(RecordingPreviewController.LinkButton.lines(longer.path, font: try XCTUnwrap(link.font), width: 480), 2)
    XCTAssertLessThanOrEqual(other.link.frame.height, line * 2 + 1, "two lines at most")
    XCTAssertEqual(other.link.toolTip, longer.path)
  }

  /// Top to bottom: the title with the times, the frame, the file as a link, the two hints. Nothing else.
  func testWhatThePreviewHas() throws {
    let content = RecordingPreview.Content(
      url: url, frame: try frame(), recorded: (date("2026-12-12T10:42:07-08:00"), date("2026-12-12T10:42:31-08:00")),
      viewer: "Chrome")
    let controller = RecordingPreviewController(content, screen: nil, backing: 2, room: NSSize(width: 960, height: 700))
    var opened = 0
    controller.open = { opened += 1 }
    let view = controller.view
    view.layoutSubtreeIfNeeded()
    XCTAssertEqual(controller.titleLabel.stringValue, "Last Recording")
    XCTAssertEqual(controller.timesLabel.stringValue, RecordingPreview.times(content.recorded!))
    XCTAssertFalse(controller.timesLabel.isHidden)
    XCTAssertEqual(controller.picture.frame.size, NSSize(width: 480, height: 320), "every pixel of the frame, on Retina")
    XCTAssertEqual(controller.picture.layer?.magnificationFilter, .nearest, "the analyzer's pixels stay sharp")
    XCTAssertEqual(controller.link.title, "/Users/name/Downloads/tinySA 2026-12-12 at 10.42.31.gif")
    XCTAssertEqual(controller.hintLabels.map { $0.keys.stringValue }, ["⌘O or click", "⌥-click"])
    XCTAssertEqual(controller.hintLabels.map { $0.does.stringValue }, ["Opens in Chrome", "Shows more options"])
    XCTAssertEqual(view.fittingSize.width, 480 + 2 * RecordingPreviewController.padding, "as wide as the frame and its padding")
    // In order, down the preview.
    func top(_ part: NSView) -> CGFloat { view.convert(part.bounds, from: part).maxY }
    XCTAssertGreaterThan(top(controller.titleLabel), top(controller.picture))
    XCTAssertGreaterThan(top(controller.picture), top(controller.link))
    XCTAssertGreaterThan(top(controller.link), top(controller.hintLabels[0].does))
    XCTAssertGreaterThan(top(controller.hintLabels[0].does), top(controller.hintLabels[1].does))
    // What each does beside its keys, at every opening (1.8.0: a later opening put them at the preview's right edge).
    let window = NSWindow(contentViewController: controller)
    for size in [view.fittingSize, NSSize(width: view.fittingSize.width + 200, height: view.fittingSize.height)] {
      window.setContentSize(size)
      view.layoutSubtreeIfNeeded()
      for (keys, does) in controller.hintLabels {
        let gap = view.convert(does.bounds, from: does).minX - view.convert(keys.bounds, from: keys).minX
        XCTAssertLessThan(gap, 120, "\(does.stringValue) beside its keys at \(size.width) points across")
      }
    }
    XCTAssertFalse(window.isVisible)
    for (keys, does) in controller.hintLabels {
      XCTAssertFalse(keys.hasAmbiguousLayout || does.hasAmbiguousLayout, "\(does.stringValue) has one place")
    }
    // The link is a link: a click on it opens the recording.
    controller.link.performClick(nil)
    XCTAssertEqual(opened, 1)
    XCTAssertTrue(
      controller.link.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        == RecordingPreviewController.LinkButton.ink, "its own bright link colour")
    // A file that says no times: the title alone.
    let plain = RecordingPreviewController(
      RecordingPreview.Content(url: url, frame: nil, recorded: nil, viewer: nil), screen: nil, backing: 2,
      room: NSSize(width: 960, height: 700))
    _ = plain.view
    XCTAssertTrue(plain.timesLabel.isHidden)
    XCTAssertEqual(plain.hintLabels.first?.does.stringValue, "Opens the recording")
  }

  /// A path too long for two lines as wide as the frame: with ~ for the home folder.
  func testALongPathInTheLink() throws {
    let deep = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Documents/Measurements/915 MHz band/2026/December/tinySA Screen recordings/long runs")
      .appendingPathComponent("tinySA 2026-12-12 at 10.42.31.gif")
    let controller = RecordingPreviewController(
      RecordingPreview.Content(url: deep, frame: try frame(), recorded: nil, viewer: nil), screen: nil, backing: 2,
      room: NSSize(width: 960, height: 700))
    controller.view.layoutSubtreeIfNeeded()
    XCTAssertTrue(controller.link.title.hasPrefix("~/Documents"), controller.link.title)
    XCTAssertLessThanOrEqual(controller.link.frame.width, 480.5, "never wider than the frame")
    XCTAssertEqual(controller.link.toolTip, deep.path, "the whole path on the link's own tooltip")
    XCTAssertEqual(controller.view.fittingSize.width, 480 + 2 * RecordingPreviewController.padding)
  }

  // MARK: When it shows

  /// A preview with a clock of the test's own, which shows nothing on the screen.
  @MainActor private final class Trial {
    let preview = RecordingPreview()
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 82, height: 28))
    var pending: [(at: TimeInterval, id: Int, run: @MainActor () -> Void)] = []
    var now: TimeInterval = 0
    var ids = 0
    var presented = 0
    var dismissed = 0
    var opened = 0
    var active = true
    var has = true

    init(url: URL) {
      preview.later = { [unowned self] seconds, block in
        ids += 1
        let id = ids
        pending.append((now + seconds, id, block))
        return { [unowned self] in pending.removeAll { $0.id == id } }
      }
      preview.present = { [unowned self] _, _, _ in presented += 1 }
      preview.dismiss = { [unowned self] in dismissed += 1 }
      preview.appIsActive = { [unowned self] in active }
      preview.content = { [unowned self] in
        has ? RecordingPreview.Content(url: url, frame: nil, recorded: nil, viewer: "Chrome") : nil
      }
      preview.anchor = { [unowned self] in (host, host.bounds) }
      preview.open = { [unowned self] in opened += 1 }
    }

    func wait(_ seconds: TimeInterval) {
      now += seconds
      for due in pending.filter({ $0.at <= now + 1e-9 }).sorted(by: { $0.at < $1.at }) {
        guard pending.contains(where: { $0.id == due.id }) else { continue }
        pending.removeAll { $0.id == due.id }
        due.run()
      }
    }
  }

  /// It shows once the pointer has rested on the picture, not before, and not for a pointer that only passed.
  func testItShowsAfterTheRest() {
    let trial = Trial(url: url)
    trial.preview.pointer(overPicture: true)
    trial.wait(RecordingPreview.rest - 0.1)
    XCTAssertNil(trial.preview.shown, "not yet")
    trial.wait(0.1)
    XCTAssertNotNil(trial.preview.shown)
    XCTAssertEqual(trial.presented, 1)
    // A pointer that only passes over shows nothing.
    let passing = Trial(url: url)
    passing.preview.pointer(overPicture: true)
    passing.wait(0.2)
    passing.preview.pointer(overPicture: false)
    passing.wait(2)
    XCTAssertEqual(passing.presented, 0)
  }

  /// It stays while the pointer goes from the picture into it, and goes a moment after the pointer has left both.
  func testItStaysWhileThePointerMovesIntoIt() {
    let trial = Trial(url: url)
    trial.preview.pointer(overPicture: true)
    trial.wait(RecordingPreview.rest)
    trial.preview.pointer(overPicture: false)  // on its way down to the preview
    trial.wait(RecordingPreview.grace - 0.1)
    XCTAssertNotNil(trial.preview.shown, "still there as the pointer crosses")
    trial.preview.pointer(overPreview: true)
    trial.wait(5)
    XCTAssertNotNil(trial.preview.shown, "as long as the pointer is over it")
    trial.preview.pointer(overPreview: false)
    trial.wait(RecordingPreview.grace - 0.1)
    XCTAssertNotNil(trial.preview.shown)
    trial.preview.pointer(overPicture: true)  // back up to the picture
    trial.wait(5)
    XCTAssertNotNil(trial.preview.shown)
    trial.preview.pointer(overPicture: false)
    trial.wait(RecordingPreview.grace)
    XCTAssertNil(trial.preview.shown, "gone once the pointer has left both")
    XCTAssertEqual(trial.dismissed, 1)
    XCTAssertEqual(trial.presented, 1)
  }

  /// A press on the picture takes it away, and it stays away until the pointer has left the picture and come back.
  func testAPressTakesItAway() {
    let trial = Trial(url: url)
    trial.preview.pointer(overPicture: true)
    trial.wait(RecordingPreview.rest)
    trial.preview.pressed()
    XCTAssertNil(trial.preview.shown)
    trial.wait(5)
    XCTAssertNil(trial.preview.shown, "not again while the pointer stays where it pressed")
    trial.preview.pointer(overPicture: false)
    trial.preview.pointer(overPicture: true)
    trial.wait(RecordingPreview.rest)
    XCTAssertNotNil(trial.preview.shown, "again after the pointer left and came back")
    // A press before it showed: nothing shows.
    let early = Trial(url: url)
    early.preview.pointer(overPicture: true)
    early.wait(0.2)
    early.preview.pressed()
    early.wait(5)
    XCTAssertEqual(early.presented, 0)
  }

  /// The toolbar's window moved by a program, as a window manager or accessibility moves it, takes the preview away:
  /// carried along, it ran past the display's edge onto the next display (1.8.1). A drag's start and another size do
  /// too, and another window's move doesn't.
  func testItGoesAsItsWindowMoves() {
    let moves: [(String, (NSWindow) -> Void)] = [
      ("moved by a program", { $0.setFrameOrigin(NSPoint(x: $0.frame.minX + 100, y: $0.frame.minY)) }),
      ("dragged", { NotificationCenter.default.post(name: NSWindow.willMoveNotification, object: $0) }),
      ("another size", { $0.setContentSize(NSSize(width: 360, height: 80)) }),
    ]
    for (how, move) in moves {
      let window = NSWindow(
        contentRect: NSRect(x: 100, y: 100, width: 300, height: 60), styleMask: [.borderless], backing: .buffered,
        defer: true)
      let other = NSWindow(
        contentRect: NSRect(x: 100, y: 300, width: 300, height: 60), styleMask: [.borderless], backing: .buffered,
        defer: true)
      let trial = Trial(url: url)
      window.contentView?.addSubview(trial.host)
      trial.preview.pointer(overPicture: true)
      trial.wait(RecordingPreview.rest)
      trial.preview.pointer(overPicture: false)
      trial.preview.pointer(overPreview: true)  // the pointer resting on it would keep it
      other.setFrameOrigin(NSPoint(x: 400, y: 300))
      XCTAssertNotNil(trial.preview.shown, "\(how): another window's move is none of its own")
      move(window)
      XCTAssertNil(trial.preview.shown, how)
      XCTAssertEqual(trial.dismissed, 1, how)
      XCTAssertFalse(window.isVisible || other.isVisible, "never shown")
    }
  }

  /// Nothing shows while there's nothing to show (a GIF in the making), nor for a window behind another app's.
  func testNothingShowsWithoutARecordingOrBehindAnotherApp() {
    let making = Trial(url: url)
    making.has = false
    making.preview.pointer(overPicture: true)
    making.wait(2)
    XCTAssertEqual(making.presented, 0)
    let behind = Trial(url: url)
    behind.active = false
    behind.preview.pointer(overPicture: true)
    behind.wait(2)
    XCTAssertEqual(behind.presented, 0)
  }

  /// In macOS 26's look the button is a segment's model: the segments say when the pointer comes over its segment
  /// and leaves it, and where the segment is, for the preview to point at.
  func testAGlassSegmentSaysWhenThePointerIsOverIt() throws {
    let button = LastRecordingButton()
    var over: [Bool] = []
    button.pointerOver = { over.append($0) }
    let segments = GlassSegments([button])
    segments.frame = NSRect(origin: NSPoint(x: 20, y: 10), size: segments.fittingSize)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 300, height: 60), styleMask: [.borderless], backing: .buffered, defer: true)
    window.contentView?.addSubview(segments)
    let inside = segments.convert(NSPoint(x: segments.bounds.midX, y: segments.bounds.midY), to: nil)
    segments.pointer(at: inside)
    segments.pointer(at: inside)
    XCTAssertEqual(over, [true], "told once as the pointer comes over it")
    XCTAssertEqual(segments.rect(of: button), segments.bounds, "where the preview points")
    segments.pointer(at: NSPoint(x: 290, y: 55))
    XCTAssertEqual(over, [true, false], "and once as it leaves")
    segments.pointer(at: nil)
    XCTAssertEqual(over, [true, false])
    // A platter whose buttons don't ask isn't looked through.
    let plain = GlassSegments([ToolbarButton()])
    plain.pointer(at: inside)
    XCTAssertFalse(window.isVisible, "never shown")
  }

  /// On Replay and Record's platter, the segment found at a point is the one there, not the platter's first: the
  /// control's one Accessibility child is its cell, whose children are the segments (1.8.0: the preview never opened
  /// on hover in macOS 26's look, and an Option-click opened the recording instead of its menu).
  func testTheSegmentUnderThePointerOnAPlatterOfThree() throws {
    let (replay, record, link) = (ToolbarButton(), ToolbarButton(), LastRecordingButton())
    replay.title = "Replay"
    record.title = "Record"
    var over: [Bool] = []
    link.pointerOver = { over.append($0) }
    let segments = GlassSegments([replay, record, link])
    segments.frame = NSRect(origin: NSPoint(x: 20, y: 10), size: segments.fittingSize)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 60), styleMask: [.borderless], backing: .buffered, defer: true)
    window.contentView?.addSubview(segments)
    let rect = try XCTUnwrap(segments.rect(of: link))
    XCTAssertLessThan(rect.width, segments.bounds.width / 2, "the link's segment alone")
    XCTAssertGreaterThan(rect.minX, segments.bounds.midX - 1, "at the platter's end")
    let onLink = segments.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
    XCTAssertTrue(segments.button(at: onLink) === link)
    let onReplay = segments.convert(NSPoint(x: segments.bounds.minX + 8, y: segments.bounds.midY), to: nil)
    XCTAssertTrue(segments.button(at: onReplay) === replay)
    segments.pointer(at: onReplay)
    segments.pointer(at: onLink)
    segments.pointer(at: onReplay)
    XCTAssertEqual(over, [true, false])
    XCTAssertFalse(window.isVisible, "never shown")
  }

  /// Each look in turn.
  private func inBothLooks(_ body: (String) throws -> Void) rethrows {
    let look = ToolbarLook.glass
    defer { ToolbarLook.glass = look }
    for glass in [false, true] {
      ToolbarLook.glass = glass
      try body(glass ? "glass" : "own")
    }
  }

  /// A press of the mouse at a point of a view, as its window would send it.
  private func mouse(
    _ type: NSEvent.EventType, at point: NSPoint, in view: NSView, _ flags: NSEvent.ModifierFlags = []
  ) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.mouseEvent(
        with: type, location: view.convert(point, to: nil), modifierFlags: flags, timestamp: 0,
        windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }

  /// The frame does what the link does, in both looks: a click opens the recording and the preview goes, an
  /// Option-click or a right-click shows the recording's menu. Under the pointer its edge is in the theme colour,
  /// pressed the frame is darker, and a press dragged off and let go there does nothing.
  func testThePictureDoesWhatTheLinkDoes() throws {
    try inBothLooks { look in
      let trial = Trial(url: url)
      var menus = 0
      trial.preview.menu = {
        menus += 1
        return NSMenu()
      }
      trial.preview.pointer(overPicture: true)
      trial.wait(RecordingPreview.rest)
      let controller = try XCTUnwrap(trial.preview.shown, look)
      controller.popUp = { _, _, _ in }
      let window = NSWindow(contentViewController: controller)
      controller.view.layoutSubtreeIfNeeded()
      let picture = controller.picture
      let middle = NSPoint(x: picture.bounds.midX, y: picture.bounds.midY)
      let outside = NSPoint(x: picture.bounds.midX, y: picture.bounds.maxY + 40)
      trial.preview.pointer(overPreview: true)

      picture.mouseEntered(with: try mouse(.mouseMoved, at: middle, in: picture))
      XCTAssertTrue(picture.hovering, look)
      XCTAssertEqual(picture.edge.opacity, 1, "\(look): its edge under the pointer")
      XCTAssertEqual(picture.edgeColor, Look.accentFill(hovering: true), "\(look): in the theme colour")
      XCTAssertEqual(picture.shade.opacity, 0, look)
      // Pressed, dragged off and let go there: nothing.
      picture.mouseDown(with: try mouse(.leftMouseDown, at: middle, in: picture))
      XCTAssertTrue(picture.isPressed, look)
      XCTAssertEqual(picture.shade.opacity, RecordingPreviewController.PictureButton.shading, "\(look): darker pressed")
      XCTAssertEqual(picture.edgeColor, Look.accentFill(pressed: true), look)
      picture.mouseDragged(with: try mouse(.leftMouseDragged, at: outside, in: picture))
      XCTAssertFalse(picture.isPressed, "\(look): not pressed off the frame")
      picture.mouseUp(with: try mouse(.leftMouseUp, at: outside, in: picture))
      XCTAssertEqual(trial.opened, 0, look)
      XCTAssertNotNil(trial.preview.shown, look)
      // An Option-click and a right-click: the recording's menu, and the preview goes as it closes.
      picture.mouseDown(with: try mouse(.leftMouseDown, at: middle, in: picture, .option))
      XCTAssertEqual(menus, 1, look)
      XCTAssertEqual(trial.opened, 0, "\(look): an Option-click doesn't open it")
      XCTAssertNil(trial.preview.shown, look)
      controller.picture.rightMouseDown(with: try mouse(.rightMouseDown, at: middle, in: picture))
      XCTAssertEqual(menus, 2, look)
      controller.link.rightMouseDown(with: try mouse(.rightMouseDown, at: .zero, in: controller.link))
      XCTAssertEqual(menus, 3, "\(look): the link's right-click too")

      // A click: the recording opens, as from the link, and the preview goes.
      trial.preview.pointer(overPicture: false)
      trial.preview.pointer(overPicture: true)
      trial.wait(RecordingPreview.rest)
      let again = try XCTUnwrap(trial.preview.shown, look)
      let window2 = NSWindow(contentViewController: again)
      again.view.layoutSubtreeIfNeeded()
      let frame = again.picture
      frame.mouseDown(with: try mouse(.leftMouseDown, at: middle, in: frame))
      frame.mouseUp(with: try mouse(.leftMouseUp, at: middle, in: frame))
      XCTAssertEqual(trial.opened, 1, look)
      XCTAssertNil(trial.preview.shown, look)
      XCTAssertFalse(frame.isPressed, look)
      XCTAssertEqual(frame.accessibilityRole(), .button, look)
      XCTAssertFalse(window.isVisible || window2.isVisible, "never shown")
    }
  }

  /// The link opens the recording and the preview goes.
  func testTheLinkOpensTheRecording() throws {
    let trial = Trial(url: url)
    trial.preview.pointer(overPicture: true)
    trial.wait(RecordingPreview.rest)
    let controller = try XCTUnwrap(trial.preview.shown)
    _ = controller.view
    trial.preview.pointer(overPreview: true)
    controller.link.performClick(nil)
    XCTAssertEqual(trial.opened, 1)
    XCTAssertNil(trial.preview.shown)
  }
}
