import XCTest

@testable import TinySAKit

/// When the analyzer's markers, chosen in the Peaks menu, are taken for gone, so Peaks goes back to what it was before
/// them: two pictures in a row with none on the graph shown whole, the app in charge, then the analyzer's own word that
/// none is on (or that the app's are on its Trace 3, turned off). Never over a menu or keypad, while the app's marker
/// commands settle, while a program or a feeder has the analyzer, or while one marker of several is left.
final class MarkersGoneTests: XCTestCase {
  let now = Date(timeIntervalSinceReferenceDate: 10_000)

  private func none(
    graphWhole: Bool = true, markersChosen: Bool = true, inCharge: Bool = true, settling: Bool = false
  ) -> MarkersGone.Picture {
    MarkersGone.Picture(
      shown: false, graphWhole: graphWhole, markersChosen: markersChosen, inCharge: inCharge, settling: settling)
  }
  private let marked = MarkersGone.Picture(shown: true)

  /// A tinySA Ultra+'s reply on v1.4-333 (Fixtures/firmware-v1.4-333): no marker on; Traces 1 and 2 on.
  private func reply(_ command: String) throws -> String {
    let url = try XCTUnwrap(
      Bundle.module.url(forResource: command, withExtension: "txt", subdirectory: "Fixtures/firmware-v1.4-333"))
    return try String(contentsOf: url, encoding: .utf8)
  }

  func testTwoPicturesInARowWithNoneAskTheAnalyzer() {
    var gone = MarkersGone()
    XCTAssertEqual(gone.count(none(), now: now), .counted, "one picture could be a sweep drawn as they're placed")
    XCTAssertEqual(gone.count(none(), now: now), .ask)
    XCTAssertEqual(gone.asking, 1)
    XCTAssertTrue(gone.wants(1))
    XCTAssertEqual(gone.count(none(), now: now), .counted, "asked once: its answer is waited for")
    XCTAssertEqual(gone.asks, 1)
  }

  /// Markers deleted one at a time at the tinySA (MARKER › MODIFY MARKERS › DELETE): the ones left still show, so
  /// nothing counts until the last one goes. Any picture with markers starts the count over.
  func testOnlyNoneAtAllCounts() {
    var gone = MarkersGone()
    for _ in 0..<5 { XCTAssertEqual(gone.count(marked, now: now), .counted) }
    XCTAssertEqual(gone.count(none(), now: now), .counted)
    XCTAssertEqual(gone.count(marked, now: now), .counted, "one left")
    XCTAssertEqual(gone.pictures, 0)
    XCTAssertEqual(gone.count(none(), now: now), .counted)
    XCTAssertEqual(gone.count(none(), now: now), .ask, "the last one gone")
  }

  /// The analyzer's menu or a keypad over the graph may hide the markers (DELETE is in a menu), and another screen
  /// (its Version screen, zero span, the signal generator) has none to show: never counted, and two more needed after.
  func testAMenuOrKeypadOrAnotherScreenNeverCounts() {
    var gone = MarkersGone()
    XCTAssertEqual(gone.count(none(), now: now), .counted)
    XCTAssertEqual(gone.count(none(graphWhole: false), now: now), .passedOver)
    XCTAssertEqual(gone.pictures, 0)
    for _ in 0..<20 { XCTAssertEqual(gone.count(none(graphWhole: false), now: now), .passedOver) }
    XCTAssertEqual(gone.count(none(), now: now), .counted, "the menu closed: counted from here")
    XCTAssertEqual(gone.count(none(), now: now), .ask)
  }

  /// A program holding the analyzer, a feeder, the check at launch, a set-up, a span being set, the app's own marker
  /// commands and the moment after them, markers going off, or another choice than tinySA Markers: nothing counts.
  func testNothingCountsUnlessTheAppIsInChargeAndTheMarkersSettled() {
    var gone = MarkersGone()
    for picture in [none(markersChosen: false), none(inCharge: false), none(settling: true)] {
      XCTAssertEqual(gone.count(none(), now: now), .counted)
      for _ in 0..<10 { XCTAssertEqual(gone.count(picture, now: now), .passedOver) }
      XCTAssertEqual(gone.pictures, 0)
    }
    XCTAssertEqual(gone.asks, 0)
  }

  /// The question made moot before its answer (a menu opened, markers shown, the program took the analyzer, another
  /// choice): its answer is passed over.
  func testAnAnswerMadeMootIsPassedOver() {
    var gone = MarkersGone()
    _ = gone.count(none(), now: now)
    XCTAssertEqual(gone.count(none(), now: now), .ask)
    XCTAssertEqual(gone.count(marked, now: now), .counted)
    XCTAssertFalse(gone.wants(1), "markers seen since")
    _ = gone.count(none(), now: now)
    XCTAssertEqual(gone.count(none(), now: now), .ask)
    XCTAssertEqual(gone.count(none(graphWhole: false), now: now), .passedOver)
    XCTAssertFalse(gone.wants(2), "a menu opened since")
    _ = gone.count(none(), now: now)
    XCTAssertEqual(gone.count(none(), now: now), .ask)
    gone.startOver()
    XCTAssertFalse(gone.wants(3), "a choice made since")
  }

  /// The analyzer says markers are on that no picture shows (at the graph's edge, on a trace turned off at the
  /// analyzer): the menu stays, and it isn't asked again for a minute, unless markers show sooner.
  func testAnAnswerThatKeepsTheMenuWaitsAMinute() {
    var gone = MarkersGone()
    _ = gone.count(none(), now: now)
    XCTAssertEqual(gone.count(none(), now: now), .ask)
    gone.stays(1, now: now)
    XCTAssertNil(gone.asking)
    for second in stride(from: 1.0, to: 60, by: 0.5) {
      XCTAssertEqual(gone.count(none(), now: now.addingTimeInterval(second)), .passedOver, "at \(second) s")
    }
    XCTAssertEqual(gone.count(none(), now: now.addingTimeInterval(61)), .counted)
    XCTAssertEqual(gone.count(none(), now: now.addingTimeInterval(61.5)), .ask)
    gone.stays(2, now: now.addingTimeInterval(62))
    XCTAssertEqual(gone.count(marked, now: now.addingTimeInterval(63)), .counted, "markers seen: the wait ends")
    XCTAssertEqual(gone.count(none(), now: now.addingTimeInterval(64)), .counted)
    XCTAssertEqual(gone.count(none(), now: now.addingTimeInterval(64.5)), .ask)
  }

  /// The analyzer's `marker` reply: a line for each marker on (number, point, Hz, level), nothing with none. Anything
  /// else isn't taken for none.
  func testTheMarkerReplyIsReadStrictly() throws {
    XCTAssertEqual(MarkersGone.listed(""), [])
    XCTAssertEqual(MarkersGone.listed("\n"), [])
    XCTAssertEqual(MarkersGone.listed("1 449 22 5.60e+01"), [1])
    XCTAssertEqual(MarkersGone.listed("1 449 915000000 -2.34e+01\n3 120 902500000 -7.10e+01\n"), [1, 3])
    XCTAssertEqual(MarkersGone.listed("1 449 915000000 -2.34e+01\r\n2  12\t902000000 -inf\r\n"), [1, 2])
    XCTAssertEqual(MarkersGone.listed(try reply("marker")), [], "a tinySA Ultra+ with none on")
    XCTAssertNil(MarkersGone.listed("usage: marker [n] [on|off|peak|delta|noise|tracking|trace|trace_aver|{freq}|{index}]"))
    XCTAssertNil(MarkersGone.listed("9 449 22 5.60e+01"), "no marker 9")
    XCTAssertNil(MarkersGone.listed("1 449 22 5.60e+01\nkeypad active"))
  }

  func testWhatTheAnswerComesTo() throws {
    let on = "1 449 915000000 -2.34e+01\n2 120 902500000 -7.10e+01"
    XCTAssertEqual(MarkersGone.answer(marker: try reply("marker"), trace: try reply("trace")), .noneOn)
    // Held on Trace 2 (from 1.7.0): Traces 1 and 2 on, the markers drawn; Trace 2 off, they aren't.
    XCTAssertEqual(MarkersGone.answer(marker: on, trace: try reply("trace")), .stillOn, "Traces 1 and 2 on")
    XCTAssertEqual(MarkersGone.answer(marker: on, trace: "1: dBm 10.0 10.0\n3: dBm 10.0 10.0"), .hidden)
    // Held on Trace 3, before 1.7.0.
    XCTAssertEqual(MarkersGone.answer(marker: on, trace: try reply("trace"), held: 3), .hidden, "Traces 1, 2 on, 3 off")
    XCTAssertEqual(MarkersGone.answer(marker: "", trace: nil), .noneOn)
    XCTAssertEqual(MarkersGone.answer(marker: "", trace: "1: dBm 10.0 10.0\n3: dBm 10.0 10.0"), .noneOn)
    XCTAssertEqual(MarkersGone.answer(marker: on, trace: nil), .stillOn, "the person's own: on where no picture shows")
    XCTAssertEqual(MarkersGone.answer(marker: on, trace: "1: dBm 10.0 10.0\n3: dBm 10.0 10.0", held: 3), .stillOn)
    // A program's set-up sent `trace 3 view off`: the app's markers on Trace 3 aren't drawn.
    XCTAssertEqual(MarkersGone.answer(marker: on, trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0", held: 3), .hidden)
    XCTAssertEqual(MarkersGone.answer(marker: on, trace: ""), .unknown, "Trace 1 isn't listed: not a trace reply")
    XCTAssertEqual(MarkersGone.answer(marker: "Command timeout", trace: nil), .unknown)
  }

  /// What the window says, as it said when the markers came on: what happened, then what to do.
  func testWhatTheWindowSays() {
    XCTAssertEqual(
      MarkersGone.note(hidden: false, peaksBack: true),
      "The tinySA's markers are off, so Peak hold is back on. To choose the markers again, use the Peaks menu.")
    XCTAssertEqual(
      MarkersGone.note(hidden: false, peaksBack: false),
      "The tinySA's markers are off, so Peaks is back to None. To show peaks, use the Peaks menu.")
    XCTAssertEqual(
      MarkersGone.note(hidden: true, peaksBack: true),
      "The tinySA's markers don't show with Trace 2 off, so Peak hold is back on. To choose the markers again, use "
        + "the Peaks menu.")
    let former = MarkersGone.note(hidden: true, peaksBack: false, held: 3)
    XCTAssertTrue(former.hasPrefix("The tinySA's markers don't show with Trace 3"), former)
  }

  /// Recorded screens of a tinySA Ultra+, judged as the window judges each picture: its markers (beside a menu too),
  /// what covers the graph. Markers 1 to 5 on the graph, then the menu (markers beside it), a keypad, the Version
  /// screen, then the graph with none: asked only after two of those in a row.
  func testRecordedScreensAsTheWindowJudgesThem() throws {
    func picture(_ name: String) throws -> MarkersGone.Picture {
      let screen = try Fixture.screen(name)
      let cover = ScreenState.of(screen)
      let shown = !cover.isKeypad && AnalyzerMarkers.shown(on: screen, menuOpen: cover == .menu)
      return MarkersGone.Picture(shown: shown, graphWhole: cover == .graph)
    }
    var gone = MarkersGone()
    let steps: [(String, MarkersGone.Verdict)] = [
      ("screen-915-burst.png", .counted),  // markers 1 to 5
      ("screen-915.png", .counted),  // none
      ("screen-menu.png", .counted),  // markers 1 to 6 beside the menu
      ("screen-915.png", .counted),
      ("screen-keypad.png", .passedOver),
      ("screen-915.png", .counted),
      ("screen-version.png", .passedOver),
      ("screen-915.png", .counted),
      ("screen-2400.png", .ask),
    ]
    for (name, verdict) in steps {
      XCTAssertEqual(gone.count(try picture(name), now: now), verdict, name)
    }
  }
}
