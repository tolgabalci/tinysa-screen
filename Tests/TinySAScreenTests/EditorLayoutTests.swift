import TinySAKit
import XCTest

@testable import TinySAScreen

/// The editor's layout rules: where its choices go, what its header says, and what its estimated size is measured
/// again for.
final class EditorLayoutTests: XCTestCase {
  /// A tinySA Ultra's screen with the strip under it, in pixels.
  private let ultra = CGSize(width: 480, height: 336)

  /// Where the choices go in an area of `width` × `height` points for the Ultra's screen, the choices `below` tall
  /// under the picture and `column` tall in one column beside it.
  private func place(
    _ width: CGFloat, _ height: CGFloat, below: CGFloat = 260, column: CGFloat = 640, largest: CGFloat = .infinity,
    screen: CGSize? = nil
  ) -> RecordingEditor.Arrangement {
    RecordingEditor.arrangement(
      for: CGSize(width: width, height: height), screen: screen ?? ultra, below: below, column: column,
      largest: largest)
  }

  func testATallWindowPutsTheChoicesUnderThePicture() {
    // A window of 1173 × 1406 points: beside the choices the picture is 863 points wide, under them 1133.
    XCTAssertEqual(place(1133, 1150), .below)
    XCTAssertEqual(place(720, 1000, below: 330), .below)
  }

  func testAWindowWiderThanTallKeepsThemBeside() {
    XCTAssertEqual(place(1260, 550), .beside)
    XCTAssertEqual(place(720, 300), .beside)
    XCTAssertEqual(place(1600, 550), .besideInTwo, "one column would scroll, and two don't make the picture smaller")
  }

  func testOneColumnWhereItFitsTheHeightHoweverWideTheWindow() {
    // A tall window with room for two: one column fits, so one.
    XCTAssertEqual(place(1960, 860), .beside)
    XCTAssertEqual(place(1600, 640), .beside, "just fits")
    // A short, wide window, where one column would scroll: two.
    XCTAssertEqual(place(1960, 400), .besideInTwo)
    XCTAssertEqual(place(1600, 639), .besideInTwo, "a point short")
    // Too narrow for two without a smaller picture: one, scrolling.
    XCTAssertEqual(place(1100, 400), .beside)
  }

  func testThePictureAndTheChoicesBesideItStayTogetherInTheMiddle() {
    // A wide, short window: the picture is as tall as the area lets it be, and the room it leaves goes half to each
    // side of it and the choices, the picture's size unchanged.
    let area = CGSize(width: 1760, height: 400)
    for side in [RecordingEditor.side, RecordingEditor.wideSide] {
      let room = CGSize(width: area.width - side - 20, height: area.height)
      let alone = RecordingEditor.pointsAPixel(in: room, pixels: ultra, displayScale: 2)
      let inset = RecordingEditor.besideInset(area, side: side, pixels: ultra, displayScale: 2)
      let shown = RecordingEditor.pointsAPixel(
        in: CGSize(width: room.width - 2 * inset, height: room.height), pixels: ultra, displayScale: 2)
      XCTAssertEqual(shown, alone, accuracy: 0.0001, "the picture keeps its size")
      let left = inset
      let right = area.width - inset - side - 20 - ultra.width * shown
      XCTAssertEqual(left, right, accuracy: 0.6, "as much room at the left as at the right, within a display pixel")
      XCTAssertEqual(inset * 2, (inset * 2).rounded(), "on whole display pixels")
    }
    // A window the picture fills: nothing at the sides.
    XCTAssertEqual(
      RecordingEditor.besideInset(
        CGSize(width: 1100, height: 900), side: RecordingEditor.side, pixels: ultra, displayScale: 2), 0)
  }

  func testAFreshEditorShowsEveryChoice() {
    // The header, the trim strip and the bottom bar, as a Retina screen lays them out, and the one column's height.
    let rest = CGSize(width: 40, height: 253)
    func first(_ picture: CGSize, room: NSSize) -> NSSize {
      EditorWindow.firstSize(picture: picture, column: 583, rest: rest, room: room)
    }
    // A 1512 × 982 MacBook Pro: the one column fits under the menu bar.
    XCTAssertEqual(
      first(CGSize(width: 720, height: 504), room: NSSize(width: 1496, height: 900)),
      NSSize(width: 1030, height: 836))
    // A 1080p screen at a point a pixel: the picture at twice its size, taller than the column.
    XCTAssertEqual(
      first(CGSize(width: 960, height: 704), room: NSSize(width: 1904, height: 1011)),
      NSSize(width: 1270, height: 957))
    // A 1440 × 900 MacBook Air: one column would be 10 points short, so two, as tall as the picture.
    let air = first(CGSize(width: 720, height: 504), room: NSSize(width: 1424, height: 826))
    XCTAssertEqual(air, NSSize(width: 1360, height: 757))
    XCTAssertEqual(
      place(air.width - rest.width, air.height - rest.height, column: 583), .besideInTwo, "and the choice is two")
    // A 1280 × 800 screen, the picture at its own size: two.
    XCTAssertEqual(
      first(CGSize(width: 480, height: 352), room: NSSize(width: 1264, height: 756)),
      NSSize(width: 1120, height: 605))
    // No room for two either: one column, scrolling.
    XCTAssertEqual(
      first(CGSize(width: 960, height: 704), room: NSSize(width: 1500, height: 826)),
      NSSize(width: 1270, height: 957))
  }

  func testUnderOnlyWhereThePictureIsClearlyLarger() {
    // About square: under them the picture would be no larger than beside them.
    XCTAssertEqual(place(960, 750), .beside)
    // Choices taller than the room under the picture leave them beside it.
    XCTAssertEqual(place(1133, 1150, below: 900), .beside)
    XCTAssertEqual(place(1133, 1150, screen: .zero), .beside)
  }

  func testNotUnderWhereThePictureIsAsLargeAsItGoesEitherWay() {
    // On a Retina display the picture is two points a pixel at most.
    XCTAssertEqual(place(1133, 1150, largest: 2), .below, "1.8 beside, 2 under")
    XCTAssertEqual(place(2000, 2000, largest: 2), .beside, "2 either way")
  }

  func testTheHeaderSaysHowToTrimInEditorsWords() {
    let words = RecordingEditor.howToTrim
    for term in ["yellow handles", "trim", "playhead", "In or Out point", "←", "→"] {
      XCTAssertTrue(words.contains(term), term)
    }
    XCTAssertFalse(words.contains("GIF's part"))
  }

  func testTheLineUnderItSaysHowFarBeforeRecordTheRecordingGoes() {
    XCTAssertEqual(
      RecordingEditor.about(note: nil, before: 60), "You can set the In point up to 1 minute before you pressed Record.")
    XCTAssertEqual(
      RecordingEditor.about(note: nil, before: 135),
      "You can set the In point up to 2 minutes 15 seconds before you pressed Record.",
      "the app open only so long before Record")
    XCTAssertEqual(
      RecordingEditor.about(note: nil, before: 300), "You can set the In point up to 5 minutes before you pressed Record.")
    XCTAssertNil(RecordingEditor.about(note: nil, before: 0.4), "nothing kept from before Record")
    let stopped = "Recording stopped at 2:00, the limit set in Settings › Recording."
    XCTAssertEqual(RecordingEditor.about(note: stopped, before: 0), stopped)
    XCTAssertEqual(
      RecordingEditor.about(note: stopped, before: 60),
      stopped + " You can set the In point up to 1 minute before you pressed Record.")
  }

  func testTheSizeIsMeasuredAgainOnlyForWhatChangesItNoticeably() {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let end = start.addingTimeInterval(60)
    let base = GIFOptions(
      scale: 2, showsDate: true, showsTime: true, showsElapsed: true, showsProgress: true, showsSpeed: true,
      loops: true, pauseAtEnd: 3, speed: 10, framesPerSecond: 5, peaks: PeakLook())
    let ten = GIFHold(seconds: 0, fresh: false, count: 10)
    func key(
      _ change: (inout GIFOptions) -> Void = { _ in }, start: Date? = nil, hold: GIFHold? = nil
    ) -> RecordingEditor.SizeKey {
      var options = base
      change(&options)
      return RecordingEditor.SizeKey(
        start: start ?? end.addingTimeInterval(-60), end: end, options: options, hold: hold ?? ten)
    }
    let same = key()
    // Not measured again.
    XCTAssertEqual(key { $0.showsDate = false }, same, "a label off, the strip still there")
    XCTAssertEqual(key { $0.showsProgress = false }, same)
    XCTAssertEqual(key { $0.showsSpeed = false }, same, "the speed shown")
    XCTAssertEqual(key { $0.loops = false }, same, "Loop")
    XCTAssertEqual(key { $0.pauseAtEnd = 10 }, same, "the pause at the end")
    XCTAssertEqual(key(hold: GIFHold(seconds: 60, fresh: false, count: 10)), same, "the peak hold time")
    XCTAssertEqual(key(hold: GIFHold(seconds: 0, fresh: true, count: 10)), same, "New peak capture")
    XCTAssertEqual(
      key({ $0.peaks = nil }, hold: GIFHold(seconds: 0, fresh: false, count: 20)), key { $0.peaks = nil },
      "the number of peaks while none are drawn")
    // Measured again.
    XCTAssertNotEqual(key(hold: GIFHold(seconds: 0, fresh: false, count: 9)), same, "a peak fewer")
    XCTAssertNotEqual(
      key(hold: GIFHold(seconds: 0, fresh: false, count: 11)), same, "a peak more: the box in two columns")
    XCTAssertNotEqual(key(hold: GIFHold(seconds: 0, fresh: false, count: 0)), same, "no peak labeled")
    XCTAssertNotEqual(
      key {
        $0.showsDate = false
        $0.showsTime = false
        $0.showsElapsed = false
        $0.showsProgress = false
      }, same, "the last label off: no strip")
    XCTAssertNotEqual(key { $0.scale = 1 }, same, "the resolution")
    XCTAssertNotEqual(key { $0.speed = 20 }, same, "the speed")
    XCTAssertNotEqual(key { $0.framesPerSecond = nil }, same, "frames a second")
    XCTAssertNotEqual(key { $0.peaks = nil }, same, "no peaks")
    XCTAssertNotEqual(key(start: start.addingTimeInterval(5)), same, "the trim")
  }

  /// In the light appearance the estimated size stands 4.5 to 1 on the editor's light background (248 as pictured)
  /// in each of its colours, where the Mac's green and orange stood near 2 to 1.
  func testTheEstimatedSizeCanBeReadInTheLightAppearance() {
    let background = NSColor(srgbRed: 248 / 255, green: 248 / 255, blue: 248 / 255, alpha: 1)
    for bytes in [1_000_000, 5_000_000, 20_000_000] {
      let colour = NSColor(RecordingEditor.sizeColor(bytes, light: true))
      XCTAssertGreaterThanOrEqual(Look.contrast(colour, background), 4.5, "\(bytes) bytes")
    }
  }
}
