import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// The copies and their keys: ⌘C copies what's selected (the side list's highlighted rows, else a screenshot) and
/// ⌥⌘C the recording, in the window and in the editor alike, each saying what it copied.
@MainActor
final class CopyShortcutsTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 100_000)

  func testTheWindowsCopySaysWhatItCopies() {
    XCTAssertEqual(AppDelegate.copyTitle(highlighted: 0), "Copy Screenshot")
    XCTAssertEqual(AppDelegate.copyTitle(highlighted: 1), "Copy 1 Row")
    XCTAssertEqual(AppDelegate.copyTitle(highlighted: 3), "Copy 3 Rows")
    XCTAssertEqual(AppDelegate.copiedNote(rows: 1), "1 row copied.")
    XCTAssertEqual(AppDelegate.copiedNote(rows: 3), "3 rows copied.")
    XCTAssertEqual(AppDelegate.copyRecordingTitle(recording: true), "Stop & Copy Recording")
    XCTAssertEqual(AppDelegate.copyRecordingTitle(recording: false), "Copy Last Recording")
    XCTAssertTrue(GIFController.copiedNote(bytes: 354_000).hasPrefix("Recording copied ("))
    XCTAssertTrue(GIFController.copiedNote(bytes: 354_000).hasSuffix(")."))
    XCTAssertEqual(Shortcut.copyScreenshot.text, "⌘C")
    XCTAssertEqual(Shortcut.stopAndCopy.text, "⌥⌘C")
  }

  /// The editor's two are the window's two again: ⌘C the picture (the frame), ⌥⌘C the recording (its GIF).
  func testTheEditorsKeys() {
    XCTAssertEqual(Shortcut.copyFrame.text, "⌘C")
    XCTAssertEqual(Shortcut.copyGIF.text, "⌥⌘C")
    XCTAssertEqual(Shortcut.copyFrame, Shortcut.copyScreenshot, "the same key as the window's picture")
    XCTAssertEqual(Shortcut.copyGIF, Shortcut.stopAndCopy, "and as its recording")
    let editor = Shortcut.windowGroups.first { $0.title.contains("Editor") }
    let names = editor?.entries.map(\.name) ?? []
    XCTAssertTrue(names.contains("Copy Frame"), "\(names)")
    XCTAssertTrue(names.contains("Copy GIF"))
    XCTAssertFalse(names.contains("Copy"), "no bare Copy left")
    // Their tooltips put the key first, as the app's do.
    XCTAssertTrue(Shortcut.tip(.copyFrame, "Copies the picture at the playhead, as the GIF shows it").hasPrefix("⌘C"))
    XCTAssertTrue(Shortcut.tip(.copyGIF, "Copies the GIF to paste into a chat or an email").hasPrefix("⌥⌘C"))
  }

  /// What the side list's rows copy as with ⌘C: the same text its own Copy puts on the pasteboard, the rows in the
  /// list's order, flashing, the highlight gone.
  func testTheHighlightedRowsCopyAsTheListsOwnCopyDoes() throws {
    let list = PeakList()
    list.source = .markers
    list.updateMarkers(
      [
        PeakLog.MarkerReading(number: 1, frequency: 915_000_000, level: -30, time: start),
        PeakLog.MarkerReading(number: 2, frequency: 905_000_000, level: -41, time: start),
        PeakLog.MarkerReading(number: 3, frequency: 921_500_000, level: -52, time: start),
      ], step: 57_906)
    let shown = list.rows
    XCTAssertEqual(shown.count, 3)
    list.highlighted = [shown[0].id, shown[2].id]
    let rows = list.rows.filter { list.highlighted.contains($0.id) }
    let text = list.text(rows, header: false)
    XCTAssertEqual(text, list.text(list.rowsToCopy(from: shown[0]), header: false), "as the row's own Copy takes them")
    XCTAssertEqual(text.split(separator: "\n").count, 2)
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("tinysa-screen-tests-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    list.copy(text, rows: rows, to: pasteboard)
    XCTAssertEqual(pasteboard.string(forType: .string), text)
    XCTAssertEqual(list.flashing, Set(rows.map(\.id)), "the copied rows flash")
    XCTAssertTrue(list.highlighted.isEmpty, "the highlight goes, as after the list's Copy")
  }

  /// A recording of three frames of a real screen, a second apart.
  private func model() throws -> TrimModel {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("TinySAKitTests/Fixtures/screen-915.png")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let screen = try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
    let recorder = FrameRecorder()
    recorder.keepRecent = 10
    for i in 0..<3 { recorder.add(screen, at: start.addingTimeInterval(Double(i))) }
    let clip = try XCTUnwrap(recorder.recent(at: start.addingTimeInterval(3)))
    return TrimModel(clip: clip, began: start, trim: Trim(clip, began: start, leadIn: 0))
  }

  /// While the GIF's peak hold is made again for the choices, the preview says so and Copy Frame waits for it, as
  /// on a busy Mac it takes a while. Up to 1.7 it copied another hold's peaks, or none.
  func testCopyFrameWaitsForThePeaksBeingWorkedOut() throws {
    let plain = try model()
    var ran = false
    plain.whenHeld { ran = true }
    XCTAssertTrue(ran, "nothing worked out: at once")
    let hold = PeakHold()
    let scale = GraphScale(level0: -10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let frame = try XCTUnwrap(plain.clip.frame(at: start)?.snapshot())
    hold.add(frame, at: start, labels: scale)
    let clip = plain.clip.with(peaks: [PeakMoment(time: start, state: hold.state)])
    let model = TrimModel(clip: clip, began: start, trim: Trim(clip, began: start, leadIn: 0))
    model.makeHeldPeaks(wanted: true)
    XCTAssertTrue(model.workingOutPeaks)
    var copied = false
    model.whenHeld { copied = true }
    XCTAssertFalse(copied, "waits for the hold")
    let until = Date().addingTimeInterval(30)
    while !copied, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    XCTAssertTrue(copied)
    XCTAssertFalse(model.workingOutPeaks)
    XCTAssertNotNil(model.heldPeaks)
  }

  /// Copy Frame: the frame at the playhead as the GIF has it, at the GIF's own size with the strip under the
  /// screen, on the pasteboard as a picture.
  func testCopyFrameIsThePictureTheGIFHasAtThePlayhead() throws {
    let model = try model()
    var options = GIFOptions(scale: 2, showsDate: true, showsTime: true)
    let frame = try XCTUnwrap(RecordingEditor.frame(model, options: options, fresh: false))
    XCTAssertEqual(frame.width, 960, "the GIF's own size")
    XCTAssertGreaterThan(frame.height, 640, "with the strip under the screen")
    options = GIFOptions(scale: 1, showsDate: false, showsTime: false)
    let bare = try XCTUnwrap(RecordingEditor.frame(model, options: options, fresh: false))
    XCTAssertEqual(bare.width, 480)
    XCTAssertEqual(bare.height, 320, "no strip: the screen alone")
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("tinysa-screen-tests-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    XCTAssertTrue(RecordingEditor.copy(frame, to: pasteboard))
    let image = try XCTUnwrap(pasteboard.readObjects(forClasses: [NSImage.self])?.first as? NSImage)
    XCTAssertEqual(image.size, NSSize(width: 960, height: CGFloat(frame.height)), "the frame, pixel for pixel")
    XCTAssertEqual(RecordingEditor.frameCopied, "Frame copied.")
  }

  /// The picture and Copy Frame have the GIF's height: the room above the screen the window's labels took till the GIF
  /// made in the background says what its own use, and never more than the window's took in the part kept.
  func testThePictureHasTheRoomTheGIFsLabelsUse() throws {
    var clip = try self.model().clip
    clip.labelPlaces = [
      LabelPlaces(time: start, since: nil, graph: nil, boxes: [1: CGRect(x: 80, y: -50, width: 40, height: 24)], columns: [1: 100])
    ]
    let hold = PeakHold()
    hold.add(
      try XCTUnwrap(clip.frame(at: start)?.snapshot()), at: start,
      labels: GraphScale(level0: -10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000))
    let places = clip.labelPlaces
    clip = clip.with(peaks: [PeakMoment(time: start, state: hold.state)])
    clip.labelPlaces = places
    let model = TrimModel(clip: clip, began: start, trim: Trim(clip, began: start, leadIn: 0))
    var options = GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels))
    func height() throws -> Int { try XCTUnwrap(RecordingEditor.frame(model, options: options, fresh: false)).height }
    XCTAssertEqual(model.labelRoom(options), 50, "not made yet: the window's")
    XCTAssertEqual(try height(), 640 + 100)
    model.gifRoom = 20
    XCTAssertEqual(model.layoutRoom(options), 50, "laid out with the window's till the GIF says its own")
    model.gifLayoutRoom = 40
    XCTAssertEqual(model.layoutRoom(options), 40, "laid out with as much as the GIF's, whose third row spared none")
    XCTAssertEqual(try height(), 640 + 40)
    model.gifRoom = 70
    model.gifLayoutRoom = 70
    XCTAssertEqual(model.labelRoom(options), 50, "another part's: never more than the window's took in this one")
    XCTAssertEqual(model.layoutRoom(options), 50, "another part's")
    model.gifRoom = 20
    options.labelsAbove = false
    XCTAssertEqual(try height(), 640, "Allow label overflow off")
  }
}

/// Where "Saving before quitting" shows when it can't be a sheet (the app hidden, the window closing): over the main
/// window, on its screen. Up to build 907 it was centred on the main screen, the built-in display, with the window on
/// a second display.
final class QuitWaitPlaceTests: XCTestCase {
  func testItShowsOverTheWindowOnItsScreen() {
    let builtIn = NSRect(x: 0, y: 0, width: 1512, height: 944)
    let dell = NSRect(x: 1512, y: -200, width: 2560, height: 1415)
    let window = NSRect(x: 2000, y: 100, width: 900, height: 600)
    let origin = QuitWait.origin(of: NSSize(width: 420, height: 160), over: window, screens: [builtIn, dell])
    XCTAssertTrue(dell.contains(NSRect(origin: origin, size: NSSize(width: 420, height: 160))), "on the Dell")
    XCTAssertEqual(Double(origin.x), 2240, accuracy: 0.5, "centred on the window")
    // A window half off its screen: the alert kept inside the screen it's most on.
    let edge = NSRect(x: 3700, y: 100, width: 900, height: 600)
    let kept = QuitWait.origin(of: NSSize(width: 420, height: 160), over: edge, screens: [builtIn, dell])
    XCTAssertEqual(Double(kept.x), Double(dell.maxX) - 420, accuracy: 0.5)
  }
}
