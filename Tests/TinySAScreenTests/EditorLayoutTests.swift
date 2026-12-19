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
}
