import XCTest

@testable import TinySAKit

/// The reference level hold's rules: AUTO's rise held, raised again for a signal near the top, AUTO back on once it's
/// been quiet for the hold's time and no recording runs, and never a level someone else set or changed.
final class ReferenceHoldTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
  private let minutes5: TimeInterval = 300

  /// A picture of the 902–928 MHz graph at 10 dB a division.
  private func look(_ top: Double, auto: Bool, highest: Double? = nil, start: Int64 = 902_000_000) -> ReferenceHold.Look {
    ReferenceHold.Look(top: top, division: 10, auto: auto, highest: highest, start: start, stop: 928_000_000)
  }

  private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

  /// Rules holding +20 dBm since `t0`, its command shown on the screen.
  private func holding() -> ReferenceHold.Rules {
    var rules = ReferenceHold.Rules()
    _ = rules.step(look(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(rules.step(look(20, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true).action, .hold(20))
    _ = rules.step(look(20, auto: false, highest: -70), at: at(1), holdFor: minutes5, recording: false, mayAct: true)
    return rules
  }

  /// While MEASURE runs or Trace 1 shows SUBTRACT, the levels shown aren't the input's: the hold stands aside, and a
  /// level it holds is let go with AUTO back on. A tinySA Ultra+ ZS406 (v1.4-345) had its level held at +80 dBm by hand
  /// from levels read with NORMALIZE on.
  func testTheHoldStandsAsideWhileTheLevelsArentTheInputs() {
    var rules = holding()
    let aside = rules.standAside(look(20, auto: false), at: at(5), mayAct: true, why: "MEASURE OIP3 is on")
    XCTAssertEqual(aside.action, .auto)
    XCTAssertEqual(aside.note, "MEASURE OIP3 is on: AUTO back on (20 dBm was held)")
    XCTAssertNil(rules.held)
    rules.sent(.auto)
    XCTAssertNil(
      rules.standAside(look(10, auto: true), at: at(6), mayAct: true, why: "MEASURE OIP3 is on").action, "nothing more")
    // Back to the input's levels: AUTO's level then isn't taken for a rise from the one before MEASURE.
    XCTAssertNil(rules.step(look(30, auto: true), at: at(7), holdFor: minutes5, recording: false, mayAct: true).action)
    // Not holding: nothing to let go of. Commands can't go: it waits.
    var idle = ReferenceHold.Rules()
    XCTAssertNil(idle.standAside(look(10, auto: true), at: t0, mayAct: true, why: "Trace 1 shows SUBTRACT").action)
    var waiting = holding()
    XCTAssertNil(waiting.standAside(look(20, auto: false), at: at(5), mayAct: false, why: "MEASURE SNR is on").action)
    XCTAssertEqual(waiting.held, 20)
  }

  /// A level read above what the tinySA's input could show (its limit less the External gain) is a misread, and no level
  /// is set by hand more than two divisions over it: a marker's yellow readout read as the trace raised the level to
  /// +30 and +40 dBm, the signals near +1 dBm, and NORMALIZE's relative levels to +80 dBm.
  func testNoLevelAboveWhatTheInputCouldShow() {
    // AUTO's rise held up to two divisions over the cap, not past them.
    var rules = ReferenceHold.Rules()
    rules.raiseCap = -5
    _ = rules.step(look(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true)
    let past = rules.step(look(20, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertNil(past.action)
    XCTAssertEqual(past.note, "20 dBm is higher than the tinySA's input calls for (15 dBm at most): not set by hand")
    XCTAssertNil(rules.held)
    var room = ReferenceHold.Rules()
    room.raiseCap = 0
    _ = room.step(look(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(room.step(look(20, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true).action, .hold(20))
    // Holding +20 with a cap of +40 (a 20 dB pad's −20 dB External gain): +27.1 read near the top is a misread, said
    // once, and raises nothing; +25, under the cap, raises as before.
    var raised = holding()
    raised.raiseCap = 40
    let misread = raised.step(look(20, auto: false, highest: 41), at: at(2), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertNil(misread.action)
    XCTAssertEqual(misread.note, "41 dBm read, more than the tinySA's input could show (40 dBm at most): taken for a misread")
    XCTAssertNil(
      raised.step(look(20, auto: false, highest: 41), at: at(3), holdFor: minutes5, recording: false, mayAct: true).note,
      "said once")
    XCTAssertEqual(
      raised.step(look(20, auto: false, highest: 18), at: at(4), holdFor: minutes5, recording: false, mayAct: true).action,
      .hold(30))
  }

  /// The cap is in the unit the levels are read in: in dBµV and dBmV an ordinary level isn't a misread, and the hold
  /// raises as it does in dBm (once in dBµV, −30 dBm read as 77 was over a cap of 20, and nothing was ever held).
  func testTheCapIsInTheLevelsUnit() throws {
    XCTAssertEqual(ReferenceHold.raiseCap(unit: .dBm, externalGain: nil), 20)
    XCTAssertEqual(ReferenceHold.raiseCap(unit: .dBm, externalGain: -20), 40)
    XCTAssertEqual(try XCTUnwrap(ReferenceHold.raiseCap(unit: LevelUnit("dBµV"), externalGain: nil)), 126.99, accuracy: 0.01)
    XCTAssertEqual(try XCTUnwrap(ReferenceHold.raiseCap(unit: LevelUnit("dBmV"), externalGain: -20)), 86.99, accuracy: 0.01)
    XCTAssertNil(ReferenceHold.raiseCap(unit: LevelUnit("Vrms"), externalGain: nil))
    // Holding 110 dBµV (+3 dBm) with a signal at 105 dBµV near the top: raised a division, as in dBm.
    var rules = ReferenceHold.Rules()
    rules.raiseCap = ReferenceHold.raiseCap(unit: LevelUnit("dBµV"), externalGain: nil)
    _ = rules.step(look(100, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(rules.step(look(110, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true).action, .hold(110))
    _ = rules.step(look(110, auto: false), at: at(2), holdFor: minutes5, recording: false, mayAct: true)
    let raised = rules.step(look(110, auto: false, highest: 107), at: at(3), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(raised.action, .hold(120))
    XCTAssertNil(raised.note?.range(of: "misread"))
    // In dBmV, 77 dBmV (+30 dBm) is a misread, 47 dBmV (0 dBm) isn't.
    var mV = holding()
    mV.raiseCap = ReferenceHold.raiseCap(unit: LevelUnit("dBmV"), externalGain: nil)
    XCTAssertNotNil(
      mV.step(look(20, auto: false, highest: 77), at: at(2), holdFor: minutes5, recording: false, mayAct: true).note?
        .range(of: "misread"))
  }

  func testAUTOsRiseIsHeldThere() {
    var rules = ReferenceHold.Rules()
    XCTAssertNil(rules.step(look(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true).action)
    let rise = rules.step(look(20, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(rise.action, .hold(20))
    XCTAssertEqual(rise.action?.command, "trace reflevel 20")
    XCTAssertEqual(rules.held, 20)
    // AUTO drops it again before the command lands: no other command while it's on its way.
    XCTAssertNil(rules.step(look(10, auto: true), at: at(2), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertNil(rules.step(look(20, auto: false), at: at(3), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertEqual(rules.held, 20)
  }

  func testNothingIsHeldWhenOffOrNotTheAppsToSet() {
    for (seconds, mayAct) in [(nil, true), (0, true), (minutes5, false)] as [(TimeInterval?, Bool)] {
      var rules = ReferenceHold.Rules()
      _ = rules.step(look(10, auto: true), at: t0, holdFor: seconds, recording: false, mayAct: mayAct)
      XCTAssertNil(rules.step(look(20, auto: true), at: at(1), holdFor: seconds, recording: false, mayAct: mayAct).action)
      XCTAssertNil(rules.held)
    }
  }

  func testOnlyAUTOsRiseUnderTheSameSpanIsHeld() {
    var rules = ReferenceHold.Rules()
    // AUTO lowering the level is left alone.
    _ = rules.step(look(20, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertNil(rules.step(look(10, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true).action)
    // A higher level under another span is that span's: not a rise.
    XCTAssertNil(
      rules.step(look(20, auto: true, start: 88_000_000), at: at(2), holdFor: minutes5, recording: false, mayAct: true)
        .action)
    // A level set by hand is never touched, nor one set by hand after it.
    XCTAssertNil(rules.step(look(20, auto: false), at: at(3), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertNil(rules.step(look(30, auto: false), at: at(4), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertNil(rules.held)
  }

  func testAUTOGoesBackOnAfterTheHoldsTimeWithNothingStrong() {
    var rules = holding()
    // Quiet (the trace more than a division and a half under the top): AUTO back on 5 minutes after the rise.
    XCTAssertNil(
      rules.step(look(20, auto: false, highest: -70), at: at(299), holdFor: minutes5, recording: false, mayAct: true)
        .action)
    let back = rules.step(look(20, auto: false, highest: -70), at: at(300), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(back.action, .auto)
    XCTAssertEqual(back.action?.command, "trace reflevel auto")
    XCTAssertNil(rules.held)
    // AUTO takes it down: not a rise. Its next rise is held again.
    XCTAssertNil(rules.step(look(20, auto: true), at: at(301), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertNil(rules.step(look(10, auto: true), at: at(302), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertEqual(rules.step(look(20, auto: true), at: at(400), holdFor: minutes5, recording: false, mayAct: true).action, .hold(20))
  }

  func testEachStrongSignalStartsTheHoldsTimeOver() {
    var rules = holding()
    // +6 dBm is within a division and a half of +20: AUTO would stay up for it.
    XCTAssertNil(
      rules.step(look(20, auto: false, highest: 6), at: at(200), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertNil(
      rules.step(look(20, auto: false, highest: -70), at: at(400), holdFor: minutes5, recording: false, mayAct: true)
        .action)
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: -70), at: at(500), holdFor: minutes5, recording: false, mayAct: true)
        .action, .auto)
  }

  func testASignalNearTheTopRaisesItAnotherDivision() {
    var rules = holding()
    // +16 dBm is within half a division of +20: up to +30, as AUTO would.
    let raised = rules.step(look(20, auto: false, highest: 16), at: at(60), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(raised.action, .hold(30))
    XCTAssertEqual(rules.held, 30)
    XCTAssertNil(rules.step(look(30, auto: false, highest: 9), at: at(61), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertEqual(rules.held, 30)
  }

  func testARecordingKeepsItHeldUntilItEnds() {
    var rules = holding()
    let waiting = rules.step(look(20, auto: false, highest: -70), at: at(300), holdFor: minutes5, recording: true, mayAct: true)
    XCTAssertNil(waiting.action)
    XCTAssertNotNil(waiting.note, "said once")
    XCTAssertNil(rules.step(look(20, auto: false, highest: -70), at: at(600), holdFor: minutes5, recording: true, mayAct: true).note)
    XCTAssertEqual(rules.held, 20)
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: -70), at: at(601), holdFor: minutes5, recording: false, mayAct: true)
        .action, .auto)
  }

  func testTheHoldEndsWhenTheLevelChangesAnotherWay() {
    // AUTO back on (the tinySA's menu, a program, a restart), or another level set by hand: no command.
    for change in [look(20, auto: true), look(0, auto: false)] {
      var rules = holding()
      let ended = rules.step(change, at: at(30), holdFor: minutes5, recording: false, mayAct: true)
      XCTAssertNil(ended.action)
      XCTAssertNotNil(ended.note)
      XCTAssertNil(rules.held)
    }
    // A program's session that set the reference level itself has it.
    var rules = holding()
    let taken = rules.step(look(20, auto: false), at: at(30), holdFor: minutes5, recording: false, mayAct: true, taken: true)
    XCTAssertNil(taken.action)
    XCTAssertNil(rules.held)
    // Nor does a hold start meanwhile.
    _ = rules.step(look(10, auto: true), at: at(40), holdFor: minutes5, recording: false, mayAct: true, taken: true)
    XCTAssertNil(rules.step(look(20, auto: true), at: at(41), holdFor: minutes5, recording: false, mayAct: true, taken: true).action)
  }

  func testAnotherSpanPutsAUTOBackOnForIt() {
    // A band chosen while holding: the level held was for the last span's signals. Even during a recording.
    var rules = holding()
    let other = look(20, auto: false, start: 88_000_000)
    XCTAssertEqual(rules.step(other, at: at(30), holdFor: minutes5, recording: true, mayAct: true).action, .auto)
    XCTAssertNil(rules.held)
  }

  func testAHoldWaitsWhileCommandsCantGo() {
    // No picture over USB for a while (paused, a program feeding pictures): nothing sent, the level still held.
    var rules = holding()
    XCTAssertNil(rules.step(look(20, auto: false, highest: -70), at: at(400), holdFor: minutes5, recording: false, mayAct: false).action)
    XCTAssertEqual(rules.held, 20)
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: -70), at: at(401), holdFor: minutes5, recording: false, mayAct: true).action,
      .auto)
  }

  func testOnlyAnotherKnownUnitPutsAUTOBackOn() {
    // A level held from before the app last quit: a unit not known yet (a new print, the first picture at launch)
    // sends nothing, nor does the first unit known; another one puts AUTO back on.
    let hold = ReferenceHold()
    let sent = LockedValue<[String]>([])
    hold.send = { commands, done in
      sent.locked { sent.value += commands }
      done(true)
    }
    hold.resume(20)
    hold.unitChanged(to: nil)
    hold.unitChanged(to: .dBm)
    hold.unitChanged(to: nil)
    hold.unitChanged(to: .dBm)
    XCTAssertEqual(sent.locked { sent.value }, [])
    XCTAssertEqual(hold.held, 20)
    hold.unitChanged(to: LevelUnit("dBµV"))
    XCTAssertEqual(sent.locked { sent.value }, ["trace reflevel auto"])
    XCTAssertNil(hold.held)
  }

  func testAnUnconfirmedRaiseIsJudgedByThePictures() {
    // Refused or its reply lost: it may have run. Not forgotten: given up only once the pictures don't show it, and
    // held again if a later one does.
    // The class leaves one not confirmed as not answered: half a minute to show, then two minutes for a late show.
    var rules = raisedForMarkers()
    let eight = markers(8, at: -10)
    XCTAssertNil(
      rules.step(graph(10, auto: true), at: at(6.5), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note)
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: at(30.5), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note,
      "20 dBm didn't show on the tinySA: hold given up")
    XCTAssertEqual(rules.own, 20, "still the hold's while its command may show")
    XCTAssertEqual(
      rules.step(graph(20, auto: false), at: at(90), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note,
      "20 dBm showed after all: held again")
  }

  func testAUTOThatDoesntShowHoldsTheLevelAgain() {
    // The hold's time over: AUTO sent, refused or lost, and the level still shows by hand a while later: held again,
    // and AUTO tried again at once, its time being over.
    var rules = holding()
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: -70), at: at(400), holdFor: minutes5, recording: false, mayAct: true).action,
      .auto)
    XCTAssertNil(
      rules.step(look(20, auto: false, highest: -70), at: at(410), holdFor: minutes5, recording: false, mayAct: true).note)
    let again = rules.step(look(20, auto: false, highest: -70), at: at(430.5), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(again.note, "AUTO didn't show on the tinySA: 20 dBm held again")
    XCTAssertEqual(rules.held, 20)
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: -70), at: at(431), holdFor: minutes5, recording: false, mayAct: true).action,
      .auto)
    // Shown this time: nothing held.
    rules.sent(.auto)
    _ = rules.step(look(10, auto: true), at: at(432), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertNil(rules.own)
    XCTAssertNil(rules.step(look(10, auto: true), at: at(450), holdFor: minutes5, recording: false, mayAct: true).note)
  }

  func testALevelLetGoOfIsTheHoldsUntilAUTOShows() {
    // AUTO decided, not shown yet (refused, a keypad open): still the hold's (saved for the next launch, AUTO sent
    // again at a let-go), until a picture shows AUTO.
    var rules = holding()
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: -70), at: at(400), holdFor: minutes5, recording: false, mayAct: true).action,
      .auto)
    XCTAssertNil(rules.held)
    XCTAssertEqual(rules.own, 20)
    rules.sent(.auto)
    _ = rules.step(look(20, auto: false, highest: -70), at: at(401), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(rules.own, 20)
    _ = rules.step(look(10, auto: true), at: at(402), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertNil(rules.own)
  }

  func testALateAUTOIsGivenTimeAndStartsNoWaitForTheMarkers() {
    // Answered, not on the screen 6 s later: still waited for (10 s). Held again only after that, and AUTO then
    // showing late ends the hold with no minute's wait before the markers may raise it again.
    var rules = raisedForMarkers()
    let eight = markers(8, at: -10)
    rules.sent(.hold(20))
    _ = rules.step(graph(20, auto: false), at: at(1), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    let none = markers(1, at: -72)
    _ = rules.step(graph(20, auto: false), at: at(2), holdFor: minutes5, recording: false, mayAct: true, readouts: none)
    XCTAssertEqual(
      rules.step(graph(20, auto: false), at: at(5), holdFor: minutes5, recording: false, mayAct: true, readouts: none).action,
      .auto)
    rules.sent(.auto)
    _ = rules.step(graph(20, auto: false), at: at(6), holdFor: minutes5, recording: false, mayAct: true, readouts: none)
    XCTAssertNil(
      rules.step(graph(20, auto: false), at: at(12), holdFor: minutes5, recording: false, mayAct: true, readouts: none).note)
    XCTAssertEqual(
      rules.step(graph(20, auto: false), at: at(16.5), holdFor: minutes5, recording: false, mayAct: true, readouts: none).note,
      "AUTO didn't show on the tinySA: 20 dBm held again")
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: at(17), holdFor: minutes5, recording: false, mayAct: true, readouts: none).note,
      "AUTO showed late: 20 dBm no longer held")
    // The markers needing the room again: raised at once.
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: at(18), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action,
      .hold(20))
  }

  func testAUTONotAnsweredYetIsOwedAtALetGo() {
    // AUTO on its way (the hold's time over) is sent again as the app lets go, until it's answered.
    var rules = holding()
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: -70), at: at(400), holdFor: minutes5, recording: false, mayAct: true).action,
      .auto)
    XCTAssertEqual(rules.own, 20, "the hold's until AUTO shows")
    XCTAssertTrue(rules.autoOnItsWay)
    rules.sent(.auto)
    XCTAssertFalse(rules.autoOnItsWay, "answered")
    XCTAssertFalse(holding().autoOnItsWay)
  }

  func testTurnedOffWhileHoldingPutsAUTOBackOnAtOnce() {
    var rules = holding()
    XCTAssertEqual(rules.step(look(20, auto: false), at: at(30), holdFor: nil, recording: true, mayAct: true).action, .auto)
    XCTAssertNil(rules.held)
  }

  func testAHoldThatNeverShowsIsGivenUp() {
    var rules = ReferenceHold.Rules()
    _ = rules.step(look(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(rules.step(look(20, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true).action, .hold(20))
    // Answered: five seconds from the next picture to show it.
    rules.sent(.hold(20))
    XCTAssertNil(rules.step(look(20, auto: true), at: at(2), holdFor: minutes5, recording: false, mayAct: true).note)
    XCTAssertNil(rules.step(look(20, auto: true), at: at(6.5), holdFor: minutes5, recording: false, mayAct: true).note)
    // Answered, so it ran: no picture showed it in time (a busy Mac's pictures lag behind), so AUTO goes after it and
    // nothing is left set by hand. A tinySA Ultra+ ZS406 on v1.4-345 kept +20 dBm by hand on every span after such a
    // give-up.
    let given = rules.step(look(20, auto: true), at: at(7.5), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(given.action, .auto)
    XCTAssertEqual(given.note, "20 dBm didn't show on the tinySA in time: AUTO back on")
    XCTAssertNil(rules.held)
    XCTAssertNil(rules.own)
  }

  /// On a busy Mac the pictures lag behind the tinySA: pictures taken before the command was answered, still coming,
  /// never count against its patience, and it's given up on only after two pictures taken since have missed it. Up to
  /// 1.7 a backlog of old pictures gave a level that showed late up, AUTO back on and the graph jumping again.
  func testPicturesFromBeforeTheAnswerDontGiveALevelUp() {
    var rules = ReferenceHold.Rules()
    _ = rules.step(look(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(rules.step(look(20, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true).action, .hold(20))
    rules.sent(.hold(20), at: at(20))  // answered at 20 s, the pictures 18 s behind
    for second in stride(from: 2.0, through: 19, by: 1) {
      XCTAssertNil(
        rules.step(look(20, auto: true), at: at(second), holdFor: minutes5, recording: false, mayAct: true).note,
        "a picture from \(second) s")
    }
    XCTAssertNil(rules.step(look(20, auto: false), at: at(21), holdFor: minutes5, recording: false, mayAct: true).note)
    XCTAssertEqual(rules.held, 20, "shown late, held")
  }

  /// Rules that raised the level from AUTO's +10 dBm to +20 for eight markers' readouts at `t0`, the command not
  /// answered yet.
  private func raisedForMarkers() -> ReferenceHold.Rules {
    var rules = ReferenceHold.Rules()
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: markers(8, at: -10))
        .action, .hold(20))
    return rules
  }

  func testACommandWaitingItsTurnIsNotGivenUpOn() {
    // A busy tinySA (the set-up's reads, a placement of the markers) runs the command seconds after it was asked: the
    // five seconds count from its answer, and a command not answered gets half a minute.
    var rules = raisedForMarkers()
    let eight = markers(8, at: -10)
    for second in [2.0, 6, 12, 29] {
      XCTAssertNil(
        rules.step(graph(10, auto: true), at: at(second), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
          .note, "at \(second) s")
    }
    XCTAssertEqual(rules.held, 20)
    rules.sent(.hold(20))
    XCTAssertNil(
      rules.step(graph(10, auto: true), at: at(29.5), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note)
    XCTAssertNil(
      rules.step(graph(20, auto: false), at: at(30), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note)
    XCTAssertEqual(rules.held, 20)
    XCTAssertTrue(rules.heldForMarkers)
    // Never answered: given up after half a minute.
    rules = raisedForMarkers()
    XCTAssertNil(
      rules.step(graph(10, auto: true), at: at(29), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note)
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: at(30.5), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note,
      "20 dBm didn't show on the tinySA: hold given up")
    XCTAssertNil(rules.held)
  }

  func testALevelGivenUpOnThatShowsLateIsHeldAgain() {
    // Given up on before its command ran: still the hold's own (`own`, which the set-up counts as AUTO), and held again
    // once a picture shows it, as its command runs. Then let go of as any hold is: the markers needing no room now,
    // AUTO back on after three seconds.
    var rules = raisedForMarkers()
    let eight = markers(8, at: -10)
    _ = rules.step(graph(10, auto: true), at: at(31), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    XCTAssertNil(rules.held)
    XCTAssertEqual(rules.own, 20)
    XCTAssertNil(
      rules.step(graph(10, auto: true), at: at(40), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action)
    rules.sent(.hold(20))
    _ = rules.step(graph(10, auto: true), at: at(41), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    let back = rules.step(graph(20, auto: false), at: at(42), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    XCTAssertEqual(back.note, "20 dBm showed after all: held again")
    XCTAssertNil(back.action)
    XCTAssertEqual(rules.held, 20)
    XCTAssertTrue(rules.heldForMarkers)
    let none = markers(1, at: -72)
    _ = rules.step(graph(20, auto: false), at: at(43), holdFor: minutes5, recording: false, mayAct: true, readouts: none)
    XCTAssertEqual(
      rules.step(graph(20, auto: false), at: at(46), holdFor: minutes5, recording: false, mayAct: true, readouts: none).action,
      .auto)
    rules.sent(.auto)
    _ = rules.step(graph(10, auto: true), at: at(47), holdFor: minutes5, recording: false, mayAct: true, readouts: none)
    XCTAssertNil(rules.own)
  }

  func testALevelGivenUpOnIsWaitedForOnlyWhileItsCommandMayRun() {
    // Answered, and five seconds from then: the wait is over, and as its command ran, AUTO goes after it. Another span
    // ends the wait at once (here never answered, so nothing is sent).
    var rules = raisedForMarkers()
    let eight = markers(8, at: -10)
    _ = rules.step(graph(10, auto: true), at: at(31), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    rules.sent(.hold(20))
    _ = rules.step(graph(10, auto: true), at: at(32), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    XCTAssertEqual(rules.own, 20)
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: at(37.5), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
        .action, .auto)
    XCTAssertNil(rules.own)
    XCTAssertNil(
      rules.step(graph(20, auto: false), at: at(38), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note)
    XCTAssertNil(rules.held, "AUTO on its way: nothing held")
    rules = raisedForMarkers()
    _ = rules.step(graph(10, auto: true), at: at(31), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    _ = rules.step(look(10, auto: true, start: 433_050_000), at: at(32), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertNil(rules.own)
  }

  func testARaiseThatDoesntShowKeepsTheLevelHeldBefore() {
    // Holding +20 dBm, raised to +30 for a signal near the top, and +30 doesn't show: +20, the hold's own, is held
    // still (not left set by hand with nothing holding it). +30 showing late is held then.
    var rules = holding()
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: 16), at: at(10), holdFor: minutes5, recording: false, mayAct: true).action,
      .hold(30))
    let still = rules.step(look(20, auto: false, highest: -70), at: at(40.5), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(still.note, "30 dBm didn't show on the tinySA: 20 dBm held still")
    XCTAssertEqual(rules.held, 20)
    XCTAssertEqual(rules.own, 20)
    rules.sent(.hold(30))
    _ = rules.step(look(20, auto: false, highest: -70), at: at(41), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(
      rules.step(look(30, auto: false, highest: -70), at: at(42), holdFor: minutes5, recording: false, mayAct: true).note,
      "30 dBm showed after all: held again")
    XCTAssertEqual(rules.held, 30)
  }

  func testAUnitChangedWhileALevelIsAwaitedPutsAUTOBackOn() {
    // Its command would set the level in the new unit when it runs: AUTO goes after it.
    var rules = raisedForMarkers()
    _ = rules.step(graph(10, auto: true), at: at(31), holdFor: minutes5, recording: false, mayAct: true, readouts: markers(8, at: -10))
    XCTAssertEqual(rules.own, 20)
    XCTAssertEqual(rules.unitChanged(at: at(32)).action, .auto)
    XCTAssertNil(rules.own)
  }

  func testNothingIsSentBeforeTheSetUpAsTheTinySAIsFound() {
    // The app's gate (`StartGate`) shut: the hold may not act, so no raise for the markers' readouts, AUTO's rise not
    // held, and a level held from before left as it is until it opens.
    var rules = ReferenceHold.Rules()
    let eight = markers(8, at: -10)
    XCTAssertNil(
      rules.step(graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: false, readouts: eight).action)
    XCTAssertNil(
      rules.step(graph(20, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: false, readouts: eight).action)
    XCTAssertNil(rules.own)
    rules.resume(20, at: t0)
    XCTAssertNil(
      rules.step(graph(20, auto: false), at: at(400), holdFor: minutes5, recording: false, mayAct: false).action)
    XCTAssertEqual(rules.held, 20)
  }

  func testTheSetUpCountsALevelGivenUpOnAsTheHolds() {
    // The class tells the set-up its own level (`onChange`) while it's awaited too, so the check at launch doesn't
    // count it as one set by hand; and the keeper keeps the mark as the analyzer goes and comes back.
    let keeper = SetupKeeper(session: Session())
    var known = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
    known.panel = AnalyzerSetup.Panel(manualReference: true)
    keeper.know(known, stale: false)
    keeper.referenceHeld(true)
    keeper.forget()
    XCTAssertTrue(keeper.state.referenceHeld)
    keeper.know(known, stale: false)
    XCTAssertTrue(AnalyzerSetup.differences(keeper.state, items: [.reference]).isEmpty)
  }

  func testAHoldFromBeforeIsKeptWhileTheTinySAStillShowsIt() {
    var rules = ReferenceHold.Rules()
    rules.resume(20, at: t0)
    XCTAssertNil(rules.step(look(20, auto: false, highest: -70), at: at(1), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertEqual(rules.held, 20)
    XCTAssertEqual(
      rules.step(look(20, auto: false, highest: -70), at: at(300), holdFor: minutes5, recording: false, mayAct: true)
        .action, .auto)
    // The tinySA restarted meanwhile (AUTO on): nothing to put back.
    var restarted = ReferenceHold.Rules()
    restarted.resume(20, at: t0)
    XCTAssertNil(restarted.step(look(10, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true).action)
    XCTAssertNil(restarted.held)
  }

  func testBurstsAMinuteApartAreOneRiseAndOneFall() {
    // A reader's inventory for 30 s each minute, for 20 minutes: AUTO alone moves the graph 40 times; held, it rises
    // once and falls once, 5 minutes after the last burst.
    var rules = ReferenceHold.Rules()
    var auto = 10.0
    var commands: [(TimeInterval, ReferenceHold.Action)] = []
    for second in stride(from: 0.0, through: 1_800, by: 1) {
      let burst = second >= 60 && second < 1_260 && Int(second) % 60 < 30
      let held = rules.held
      // The tinySA: AUTO's own level, or the level held.
      if held == nil { auto = burst ? 20 : 10 }
      let top = held ?? auto
      let shown = look(top, auto: held == nil, highest: burst ? 9 : -72)
      if let action = rules.step(shown, at: at(second), holdFor: minutes5, recording: false, mayAct: true).action {
        commands.append((second, action))
      }
    }
    XCTAssertEqual(commands.map(\.1), [.hold(20), .auto])
    XCTAssertEqual(commands.first?.0, 60)
    XCTAssertEqual(commands.last?.0, 1_229 + 300)  // 5 minutes after the last burst's last strong second
  }

  func testWhatTheRecordedScreensShowTheHold() throws {
    // The reference level at the top line, 10 dB a division, AUTO (white) or set by hand (green), and the live trace's
    // highest level: the noise on 915 MHz, a burst's top.
    // The pixels a division takes, as the waterfall leaves the graph (the big one, the small one).
    let expected: [(name: String, top: Double, auto: Bool, highest: Double, rows: Double)] = [
      ("screen-ref-auto.png", 10, true, -73.3, 18), ("screen-ref-manual.png", 60, false, -39.4, 18),
      ("screen-433.png", 0, true, -87.1, 24), ("screen-915-burst.png", 10, true, -23.3, 18),
    ]
    for screenshot in expected {
      let screen = try Fixture.screen(screenshot.name)
      let graph = try XCTUnwrap(Graph.find(on: screen), screenshot.name)
      let scale = try XCTUnwrap(GraphScale.read(graph, on: screen), screenshot.name)
      let manual = try XCTUnwrap(AnalyzerSetup.manualReference(on: screen), screenshot.name)
      let look = try XCTUnwrap(
        ReferenceHold.look(on: screen, graph: graph, scale: scale, manual: manual, highest: true), screenshot.name)
      XCTAssertEqual(look.top, screenshot.top, screenshot.name)
      XCTAssertEqual(look.division, 10, screenshot.name)
      XCTAssertEqual(look.auto, screenshot.auto, screenshot.name)
      XCTAssertEqual(look.highest ?? 0, screenshot.highest, accuracy: 1, screenshot.name)
      XCTAssertEqual(look.divisionRows, screenshot.rows, screenshot.name)
    }
  }

  // MARK: Room for the tinySA's marker readouts

  /// A picture of the 902–928 MHz graph at 10 dB a division, `pixels` a division (24: the small waterfall).
  private func graph(_ top: Double, auto: Bool, highest: Double? = nil, pixels: Double? = 24) -> ReferenceHold.Look {
    ReferenceHold.Look(
      top: top, division: 10, auto: auto, highest: highest, start: 902_000_000, stop: 928_000_000, divisionRows: pixels)
  }

  /// `count` markers as the tinySA lists them, the first at `level` and the rest on the noise.
  private func markers(_ count: Int, at level: Double, rest: Double = -72) -> ReferenceHold.Readouts {
    ReferenceHold.Readouts(
      levels: (0..<count).map { $0 == 0 ? level : rest }, frequencies: (0..<count).map { 905_000_000 + Int64($0) * 2_000_000 })
  }

  /// A label near the top for a peak at `level`, whose whole form needs `pixels` above it; `pressed`: it would be drawn
  /// smaller for want of room up there.
  private func label(_ level: Double, pixels: Int = 20, pressed: Bool = true) -> ReferenceHold.LabelRoom {
    ReferenceHold.LabelRoom([.init(level: level, pixels: pixels, pressed: pressed)])
  }

  private func step(
    _ rules: inout ReferenceHold.Rules, _ look: ReferenceHold.Look, _ second: TimeInterval,
    _ labels: ReferenceHold.LabelRoom?, recording: Bool = false, mayRaise: Bool = true
  ) -> ReferenceHold.Action? {
    rules.step(
      look, at: at(second), holdFor: minutes5, recording: recording, mayAct: true, markersMayRaise: mayRaise,
      labels: labels
    ).action
  }

  /// Only a label that would be drawn smaller for want of room at the top raises the level, a division from AUTO's: not
  /// one placed whole farther away, nor one whose whole form fits under the top, nor on a level set by hand, while a
  /// program works, or for a peak above what the input could show.
  func testALabelThatWouldBeDrawnSmallerRaisesTheLevelADivision() {
    // AUTO at +10 dBm, 24 pixels a division: a peak at +5 dBm whose label needs 20 pixels (8.3 dB) needs +13.3.
    var rules = ReferenceHold.Rules()
    let raised = rules.step(
      graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true, labels: label(5))
    XCTAssertEqual(raised.action, .hold(20))
    XCTAssertEqual(raised.note?.contains("would be drawn smaller"), true, raised.note ?? "")
    XCTAssertEqual(rules.labelsBase, 10)
    XCTAssertTrue(rules.raisingForLabels)
    _ = rules.sent(.hold(20))
    XCTAssertNil(step(&rules, graph(20, auto: false), 1, label(5, pressed: false)))
    XCTAssertFalse(rules.raisingForLabels)
    XCTAssertEqual(rules.held, 20)
    // Nothing raised for:
    for (look, labels, mayRaise) in [
      (graph(10, auto: true), label(5, pressed: false), true),  // whole farther away: fine as it is
      (graph(10, auto: true), label(-20), true),  // drawn smaller, but not for room at the top
      (graph(10, auto: false), label(5), true),  // a level set by hand
      (graph(10, auto: true), label(5), false),  // a program at work
      (graph(10, auto: true, pixels: nil), label(5), true),  // the division's pixels not known
    ] as [(ReferenceHold.Look, ReferenceHold.LabelRoom, Bool)] {
      var rules = ReferenceHold.Rules()
      XCTAssertNil(step(&rules, look, 0, labels, mayRaise: mayRaise))
      XCTAssertNil(rules.held)
    }
    var capped = ReferenceHold.Rules()
    capped.raiseCap = 0
    XCTAssertNil(step(&capped, graph(10, auto: true), 0, label(5)))
  }

  /// Raised for a label: a division at most, kept while a labelled peak near the top would be within a division of
  /// needing it (whole or not, as the level raised makes room), and back to AUTO once the labels have fit under the
  /// level before for the hold's time. No flip-flop: the need is in levels, so the trace moving down doesn't change it.
  func testTheLabelsKeepTheirDivisionWhileTheyNeedItThenAUTO() {
    var rules = ReferenceHold.Rules()
    XCTAssertEqual(step(&rules, graph(10, auto: true), 0, label(5)), .hold(20))
    // Pressed still at +20 (a peak at +15 needs +23.3): no second division.
    for second in stride(from: 1.0, through: 600, by: 1) {
      let labels = Int(second) % 3 == 0 ? label(15) : Int(second) % 3 == 1 ? label(5, pressed: false) : label(-4, pressed: false)
      XCTAssertNil(step(&rules, graph(20, auto: false, highest: -70), second, labels), "\(second)")
    }
    XCTAssertEqual(rules.held, 20)
    // Under −5 dBm a whole label fits under +10 with a division to spare: the hold's time from then, then AUTO.
    XCTAssertNil(step(&rules, graph(20, auto: false, highest: -70), 601, label(-15, pressed: false)))
    XCTAssertNil(step(&rules, graph(20, auto: false, highest: -70), 900, nil))
    let back = rules.step(
      graph(20, auto: false, highest: -70), at: at(901), holdFor: minutes5, recording: false, mayAct: true, labels: nil)
    XCTAssertEqual(back.action, .auto)
    XCTAssertEqual(back.note, "No label near the top for 300 s: AUTO back on (20 dBm was held)")
    XCTAssertNil(rules.held)
    XCTAssertNil(rules.labelsBase)
  }

  /// A label coming back near the top before the hold's time is over keeps the division, and the time starts again.
  func testALabelNearTheTopAgainKeepsTheDivision() {
    var rules = ReferenceHold.Rules()
    XCTAssertEqual(step(&rules, graph(10, auto: true), 0, label(5)), .hold(20))
    XCTAssertNil(step(&rules, graph(20, auto: false), 1, nil))
    XCTAssertNil(step(&rules, graph(20, auto: false), 250, label(5, pressed: false)))
    XCTAssertNil(step(&rules, graph(20, auto: false), 251, nil))
    XCTAssertNil(step(&rules, graph(20, auto: false), 550, nil))
    XCTAssertEqual(step(&rules, graph(20, auto: false), 551, nil), .auto)
  }

  /// Held for a signal: the labels' division goes on top, and comes back down to the level held, not AUTO.
  func testOverALevelHeldTheLabelsComeBackToIt() {
    var rules = holding()
    XCTAssertEqual(step(&rules, graph(20, auto: false, highest: -70), 10, label(15)), .hold(30))
    XCTAssertEqual(rules.labelsBase, 20)
    XCTAssertNil(step(&rules, graph(30, auto: false, highest: -70), 11, nil))
    let lowered = rules.step(
      graph(30, auto: false, highest: -70), at: at(311), holdFor: minutes5, recording: false, mayAct: true, labels: nil)
    XCTAssertEqual(lowered.action, .hold(20))
    XCTAssertEqual(lowered.note?.contains("lowered to 20 dBm (30 dBm was held)"), true, lowered.note ?? "")
    XCTAssertEqual(rules.held, 20)
    XCTAssertNil(rules.labelsBase)
  }

  /// A recording running keeps the labels' division until it ends: its scale doesn't move under it.
  func testARecordingKeepsTheLabelsDivisionUntilItEnds() {
    var rules = ReferenceHold.Rules()
    XCTAssertEqual(step(&rules, graph(10, auto: true), 0, label(5)), .hold(20))
    XCTAssertNil(step(&rules, graph(20, auto: false), 1, nil, recording: true))
    XCTAssertNil(step(&rules, graph(20, auto: false), 400, nil, recording: true))
    XCTAssertEqual(step(&rules, graph(20, auto: false), 401, nil), .auto)
  }

  /// Clear Peaks: the labels the division was for are gone, so it goes back at once.
  func testClearPeaksTakesTheLabelsDivisionBack() {
    var rules = ReferenceHold.Rules()
    _ = step(&rules, graph(10, auto: true), 0, label(5))
    XCTAssertEqual(rules.markersStartedOver(at: at(1)).action, .auto)
    rules = holding()
    _ = step(&rules, graph(20, auto: false, highest: -70), 10, label(15))
    XCTAssertEqual(rules.markersStartedOver(at: at(11)).action, .hold(20))
  }

  /// Set by hand at the tinySA while held for the labels: left as it is, and no raise for them for a minute.
  func testALevelSetByHandEndsTheLabelsDivision() {
    var rules = ReferenceHold.Rules()
    _ = step(&rules, graph(10, auto: true), 0, label(5))
    _ = step(&rules, graph(20, auto: false), 1, nil)
    XCTAssertNil(step(&rules, graph(0, auto: false), 2, label(-5)))
    XCTAssertNil(rules.held)
    XCTAssertNil(step(&rules, graph(0, auto: false), 3, label(-5)))
    XCTAssertNil(rules.held)
  }

  func testReadoutsTakeARowForEveryTwoMarkers() {
    XCTAssertEqual((0...9).map(ReferenceHold.Readouts.rows(markers:)), [0, 1, 1, 2, 2, 3, 3, 4, 4, 4])
    XCTAssertEqual(markers(7, at: -10).rows, 4)
  }

  func testTheRoomEachRowCountTakes() {
    typealias Readouts = ReferenceHold.Readouts
    // A marker's point under its readouts' rows' text, 16 pixels a row: its symbol may touch or cover the last row.
    XCTAssertEqual((0...4).map { Readouts.clearance(rows: $0) }, [0, 12, 28, 44, 60])
    // In decibels at 10 dB a division, more the more rows, and more the shorter the graph: no waterfall (31 pixels a
    // division), the small one (24), the big one (18), the biggest (9, half the graph at most).
    let rooms: [(pixels: Double, dB: [Double])] = [
      (31, [3.87, 9.03, 14.19, 19.35]), (24, [5, 11.67, 18.33, 25]), (18, [6.67, 15.56, 24.44, 33.33]),
      (9, [13.33, 31.11, 48.89, 50]),
    ]
    for (pixels, dB) in rooms {
      XCTAssertEqual([1, 3, 5, 7].map { markers($0, at: -10).room(graph(10, auto: true, pixels: pixels)) }, dB, "\(pixels)")
    }
    XCTAssertNil(markers(0, at: -10).room(graph(10, auto: true)), "no markers, no readouts")
    XCTAssertNil(markers(8, at: -10).room(graph(10, auto: true, pixels: nil)), "pixels not known")
  }

  func testTheRoomOnARecordedScreen() throws {
    // Five markers on the green: their readouts in three rows, each 16 pixels down from the last and 9 high as drawn
    // (11 with the font's blank rows), and the symbols of the four near the top 13 and 14 pixels above their points,
    // their plates a pixel or two under the readouts: just clear, as the room says.
    let burst = try Fixture.screen("screen-915-burst.png")
    let graph = try XCTUnwrap(Graph.find(on: burst))
    func isGreen(_ pixel: UInt32) -> Bool {
      let (r, g, b) = Snapshot.rgb(pixel)
      return g > 200 && r < 0x90 && b < 0x90
    }
    let plates = graph.markerSymbols(on: burst, colour: isGreen)
    let firstPlate = try XCTUnwrap(plates.map(\.y).min())
    let inked = (graph.top..<firstPlate).filter { y in
      (graph.left..<graph.right).contains { isGreen(burst.pixels[y * burst.width + $0]) }
    }
    XCTAssertEqual(inked, Array(2...10) + Array(18...26) + Array(34...42))
    let rows = ReferenceHold.Readouts.rows(markers: 5)
    XCTAssertLessThan(inked.max() ?? 0, 16 * rows - 4, "the readouts' text ends 16 × rows − 5 down")
    let points = plates.map { $0.y + 13 - graph.top }
    XCTAssertEqual(points, [59, 60, 60, 60, 118])
    XCTAssertTrue(points.allSatisfy { $0 >= ReferenceHold.Readouts.clearance(rows: rows) })
    // The levels the readouts say, the highest marker 4's −23.0 dBm, under +10 dBm at 18 pixels a division: clear of
    // the 24.44 dB three rows take.
    let scale = try XCTUnwrap(GraphScale.read(graph, on: burst))
    let look = try XCTUnwrap(ReferenceHold.look(on: burst, graph: graph, scale: scale, manual: false, highest: false))
    let listed = ReferenceHold.Readouts(
      levels: [-23.5, -23.2, -23.1, -23.0, -55.5],
      frequencies: [912_017_000, 902_231_000, 906_169_000, 914_391_000, 908_427_000])
    XCTAssertTrue(listed.fits(look))
    XCTAssertEqual(listed.room(look), 24.44)
    var rules = ReferenceHold.Rules()
    XCTAssertNil(rules.step(look, at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: listed).action)
    // Nine decibels higher, its point would reach the readouts' last row's text: a division up.
    var higher = listed
    higher.levels[3] = -14
    XCTAssertEqual(rules.step(look, at: at(1), holdFor: minutes5, recording: false, mayAct: true, readouts: higher).action, .hold(20))
  }

  func testMarkersInTheirReadoutsRaiseTheLevelJustEnoughByWholeDivisions() {
    // AUTO at +10 dBm with the small waterfall: a reader's marker at −10 dBm needs nothing for up to three rows, and a
    // division for four. One at 0 dBm needs nothing for one row, a division for two or three, and two for four.
    for (level, raised) in [(-10.0, [nil, nil, nil, nil, nil, nil, 20, 20]), (0, [nil, nil, 20, 20, 20, 20, 30, 30])] as [(Double, [Double?])] {
      let actions = (1...8).map { count -> ReferenceHold.Action? in
        var rules = ReferenceHold.Rules()
        return rules.step(
          graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true,
          readouts: markers(count, at: level)
        ).action
      }
      XCTAssertEqual(actions, raised.map { $0.map(ReferenceHold.Action.hold) }, "\(level) dBm")
    }
    var rules = ReferenceHold.Rules()
    let raised = rules.step(
      graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: markers(8, at: -10))
    XCTAssertEqual(raised.action?.command, "trace reflevel 20")
    XCTAssertEqual(rules.held, 20)
    XCTAssertNotNil(raised.note)
  }

  /// A program holding the tinySA or working with it (recording a GIF, say): no raise for the markers' readouts, which
  /// would cut its sweep and change its scale where AUTO alone wouldn't. Once it's done, the next picture raises.
  func testNoRaiseForTheMarkersWhileAProgramWorks() {
    var rules = ReferenceHold.Rules()
    let eight = markers(8, at: -10)
    XCTAssertNil(
      rules.step(
        graph(10, auto: true), at: t0, holdFor: minutes5, recording: true, mayAct: true, readouts: eight,
        markersMayRaise: false
      ).action)
    XCTAssertNil(rules.held)
    XCTAssertEqual(
      rules.step(
        graph(10, auto: true), at: at(2), holdFor: minutes5, recording: false, mayAct: true, readouts: eight
      ).action, .hold(20))
    // Holding already for a signal: a division up for it as AUTO would, not as far as the markers need.
    rules = holding()
    XCTAssertEqual(
      rules.step(
        graph(20, auto: false, highest: 16), at: at(10), holdFor: minutes5, recording: false, mayAct: true,
        readouts: markers(4, at: 16), markersMayRaise: false
      ).action, .hold(30))
  }

  func testHoldingRaisesAsFarAsTheMarkersNeed() {
    // Held at +20 for AUTO's rise: eight markers' readouts with one at 0 dBm need +30.
    var rules = holding()
    XCTAssertEqual(
      rules.step(graph(20, auto: false, highest: -70), at: at(10), holdFor: minutes5, recording: false, mayAct: true,
        readouts: markers(8, at: 0)).action, .hold(30))
    // A signal near the top raises a division, or as far as the markers need when that's higher.
    rules = holding()
    XCTAssertEqual(
      rules.step(graph(20, auto: false, highest: 16), at: at(10), holdFor: minutes5, recording: false, mayAct: true,
        readouts: markers(8, at: 16)).action, .hold(50))
    rules = holding()
    XCTAssertEqual(
      rules.step(graph(20, auto: false, highest: 16), at: at(10), holdFor: minutes5, recording: false, mayAct: true,
        readouts: markers(2, at: -30)).action, .hold(30))
  }

  func testTheMarkersKeepItWhileTheyNeedItAndNoLonger() {
    var rules = ReferenceHold.Rules()
    let eight = markers(8, at: -10)
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action,
      .hold(20))
    XCTAssertTrue(rules.heldForMarkers)
    // Held while the marker needs it (+20 − 25 = −5 dBm under the readouts' four rows), the live trace quiet.
    for second in stride(from: 1.0, through: 600, by: 1) {
      XCTAssertNil(
        rules.step(graph(20, auto: false, highest: -70), at: at(second), holdFor: minutes5, recording: false, mayAct: true,
          readouts: eight).action, "\(second)")
    }
    // The marker gone from the held trace: AUTO back on 3 s later, not the hold's time.
    let quiet = markers(8, at: -72)
    for second in [601.0, 602, 603.5] {
      XCTAssertNil(
        rules.step(graph(20, auto: false, highest: -70), at: at(second), holdFor: minutes5, recording: false, mayAct: true,
          readouts: quiet).action, "\(second)")
    }
    let back = rules.step(
      graph(20, auto: false, highest: -70), at: at(604), holdFor: minutes5, recording: false, mayAct: true, readouts: quiet)
    XCTAssertEqual(back.action, .auto)
    XCTAssertNil(rules.held)
    // AUTO picks its level: markers clear of their readouts there are left alone.
    XCTAssertNil(rules.step(graph(10, auto: true), at: at(605), holdFor: minutes5, recording: false, mayAct: true, readouts: quiet).action)
    XCTAssertNil(rules.step(graph(10, auto: true), at: at(606), holdFor: minutes5, recording: false, mayAct: true, readouts: quiet).action)
  }

  /// Fewer readout rows needed, but a division or more still: lowered to what they need. A marker off and on again
  /// within the settle moves nothing.
  func testTheMarkersRoomComesDownAsTheyNeedLess() {
    var rules = ReferenceHold.Rules()
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true,
        readouts: markers(8, at: 0)).action, .hold(30))
    _ = rules.step(graph(30, auto: false), at: at(1), holdFor: minutes5, recording: false, mayAct: true, readouts: markers(8, at: 0))
    // Down to three rows (18.33 dB) a moment, and back to four: nothing.
    XCTAssertNil(
      rules.step(graph(30, auto: false), at: at(2), holdFor: minutes5, recording: false, mayAct: true, readouts: markers(6, at: 0)).action)
    XCTAssertNil(
      rules.step(graph(30, auto: false), at: at(3), holdFor: minutes5, recording: false, mayAct: true, readouts: markers(8, at: 0)).action)
    // Two rows for good (11.67 dB): +20 is enough, 3 s on.
    XCTAssertNil(
      rules.step(graph(30, auto: false), at: at(10), holdFor: minutes5, recording: false, mayAct: true, readouts: markers(4, at: 0)).action)
    XCTAssertNil(
      rules.step(graph(30, auto: false), at: at(12), holdFor: minutes5, recording: false, mayAct: true, readouts: markers(4, at: 0)).action)
    let lowered = rules.step(
      graph(30, auto: false), at: at(13), holdFor: minutes5, recording: false, mayAct: true, readouts: markers(4, at: 0))
    XCTAssertEqual(lowered.action, .hold(20))
    XCTAssertEqual(rules.held, 20)
  }

  /// Clear Peaks starts the markers' held trace over: a level held for their readouts goes back to AUTO at once. One
  /// held for AUTO's own rise is left to its hold time.
  func testClearPeaksPutsAUTOBackOnForTheMarkers() {
    var rules = ReferenceHold.Rules()
    _ = rules.step(graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: markers(8, at: 0))
    XCTAssertEqual(rules.markersStartedOver(at: at(1)).action, .auto)
    XCTAssertNil(rules.held)
    var rise = holding()
    XCTAssertNil(rise.markersStartedOver(at: at(2)).action)
    XCTAssertEqual(rise.held, 20)
  }

  func testTheMarkersWaitAMinuteAfterAHoldThatEndedAnotherWay() {
    let eight = markers(8, at: -10)
    // The level never showed (its command answered, and the screen unchanged five seconds later): given up, and not
    // raised again for a minute.
    var rules = ReferenceHold.Rules()
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action,
      .hold(20))
    rules.sent(.hold(20))
    XCTAssertNil(
      rules.step(graph(10, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note)
    XCTAssertNotNil(
      rules.step(graph(10, auto: true), at: at(6), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).note)
    XCTAssertNil(rules.held)
    for second in stride(from: 7.0, to: 66, by: 1) {
      XCTAssertNil(
        rules.step(graph(10, auto: true), at: at(second), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
          .action, "\(second)")
    }
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: at(66), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action,
      .hold(20))
    // AUTO turned back on at the tinySA while holding: the same minute.
    rules = ReferenceHold.Rules()
    _ = rules.step(graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    _ = rules.step(graph(20, auto: false), at: at(1), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    XCTAssertEqual(rules.held, 20)
    XCTAssertNil(rules.step(graph(10, auto: true), at: at(30), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action)
    XCTAssertNil(rules.held)
    XCTAssertNil(rules.step(graph(10, auto: true), at: at(31), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action)
    XCTAssertEqual(
      rules.step(graph(10, auto: true), at: at(90), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action,
      .hold(20))
  }

  func testTheRoomIsKeptOnlyWhereTheHoldMayAct() {
    let eight = markers(8, at: -10)
    // Ref level hold off, a level set by hand, a program's level, no commands now, or the pixels not known: nothing.
    let cases: [(look: ReferenceHold.Look, seconds: TimeInterval?, mayAct: Bool, taken: Bool)] = [
      (graph(10, auto: true), nil, true, false), (graph(10, auto: true), 0, true, false),
      (graph(10, auto: false), minutes5, true, false), (graph(10, auto: true), minutes5, true, true),
      (graph(10, auto: true), minutes5, false, false), (graph(10, auto: true, pixels: nil), minutes5, true, false),
    ]
    for (i, c) in cases.enumerated() {
      var rules = ReferenceHold.Rules()
      XCTAssertNil(
        rules.step(c.look, at: t0, holdFor: c.seconds, recording: false, mayAct: c.mayAct, taken: c.taken, readouts: eight)
          .action, "case \(i)")
      XCTAssertNil(rules.held, "case \(i)")
    }
  }

  func testReaderBurstsUnderEightMarkersAreOneRiseAndOneFall() {
    // A reader's inventory at −10 dBm for 30 s each minute, for 20 minutes, under eight markers on the tinySA's held
    // trace (a burst's level held 30 s after it, so the marker stays on it from one burst to the next): AUTO stays at
    // +10 dBm, which leaves the marker in the readouts' fourth row. Held, it rises once and falls once, 3 s after the
    // last burst's level is let go.
    var rules = ReferenceHold.Rules()
    var commands: [(TimeInterval, ReferenceHold.Action)] = []
    for second in stride(from: 0.0, through: 1_800, by: 1) {
      let burst = second >= 60 && second < 1_260 && Int(second) % 60 < 30
      let shown = graph(rules.held ?? 10, auto: rules.held == nil, highest: burst ? -10 : -72)
      let listed = markers(8, at: second >= 60 && second < 1_260 ? -10 : -72)
      if let action = rules.step(
        shown, at: at(second), holdFor: minutes5, recording: false, mayAct: true, readouts: listed
      ).action {
        commands.append((second, action))
      }
    }
    XCTAssertEqual(commands.map(\.1), [.hold(20), .auto])
    XCTAssertEqual(commands.first?.0, 60)
    XCTAssertEqual(commands.last?.0, 1_260 + 3)
  }

  func testTheMarkersAsTheTinySAListsThem() {
    let listed = ReferenceHold.Readouts.listed("1 233 919149000 -5.39e+01\r\n2 117 911253000 -6.80e+01\r\n")
    XCTAssertEqual(listed?.levels, [-53.9, -68])
    XCTAssertEqual(listed?.frequencies, [919_149_000, 911_253_000])
    XCTAssertEqual(ReferenceHold.Readouts.listed("")?.rows, 0, "none on")
    XCTAssertNil(ReferenceHold.Readouts.listed("marker?"))
    XCTAssertNil(ReferenceHold.Readouts.listed("usage: marker [n] [on|off|{index}]"))
    // A list read under another span isn't this graph's.
    XCTAssertTrue(listed?.fits(graph(10, auto: true)) == true)
    let other = ReferenceHold.Look(top: 10, division: 10, auto: true, highest: nil, start: 433_050_000, stop: 434_790_000)
    XCTAssertFalse(listed?.fits(other) == true)
  }

  func testTheHoldListsTheMarkersAndRaisesForThem() throws {
    // Pictures of a graph at +10 dBm on AUTO, 18 pixels a division, with tinySA Markers chosen: the tinySA asked for
    // its list once (the graph doesn't change), eight markers with one at −10 dBm, whose four rows take 33.33 dB. Up
    // two divisions, to +30 dBm.
    let burst = try Fixture.screen("screen-915-burst.png")
    let hold = ReferenceHold()
    let asked = LockedValue<[String]>([])
    let sent = LockedValue<[String]>([])
    let list = (1...8).map { "\($0) 100 \(904_000_000 + $0 * 2_000_000) \($0 == 1 ? "-1.00e+01" : "-7.20e+01")" }
    hold.holdSeconds = { 300 }
    hold.mayAct = { true }
    hold.markersChosen = { true }
    hold.ask = { command in
      asked.locked { asked.value.append(command) }
      return list.joined(separator: "\r\n") + "\r\n"
    }
    hold.send = { commands, done in
      sent.locked { sent.value += commands }
      done(true)
    }
    // Each list handed on as it came, for the app's markers to read the same one.
    let handed = LockedValue<[String]>([])
    hold.onList = { reply, _ in handed.locked { handed.value.append(reply) } }
    var time = t0
    let deadline = Date().addingTimeInterval(120)  // the labels read first (Vision)
    while sent.locked({ sent.value.isEmpty }), Date() < deadline {
      hold.seen(burst, at: time)
      time += 0.5
      Thread.sleep(forTimeInterval: 0.02)
    }
    XCTAssertEqual(sent.locked { sent.value }, ["trace reflevel 30"])
    XCTAssertEqual(hold.held, 30)
    for _ in 0..<10 {
      hold.seen(burst, at: time)
      time += 1
    }
    XCTAssertEqual(asked.locked { asked.value }, ["marker"])
    XCTAssertEqual(handed.locked { handed.value }, [list.joined(separator: "\r\n") + "\r\n"])
    // The recorded picture never shows +30 dBm: given up, AUTO sent after it (its command was answered, so it ran),
    // and +30 not sent again within a minute.
    XCTAssertNil(hold.held)
    XCTAssertEqual(sent.locked { sent.value }, ["trace reflevel 30", "trace reflevel auto"])
    // Another level unit: the list's levels were in the one before, so it's asked for again at once (on the bench, a
    // list taken in dBµV raised the level to +130 dBm back in dBm). The first unit known changes nothing.
    hold.unitChanged(to: .dBm)
    hold.unitChanged(to: LevelUnit("dBµV"))
    let again = Date().addingTimeInterval(10)
    while asked.locked({ asked.value.count }) < 2, Date() < again {
      hold.seen(burst, at: time)
      time += 0.5
      Thread.sleep(forTimeInterval: 0.02)
    }
    XCTAssertEqual(asked.locked { asked.value }, ["marker", "marker"])
  }

  /// The window's layout reports a label near the top it had to draw smaller: the hold raises the graph at +10 dBm on
  /// AUTO (18 pixels a division) a division, to +20 dBm. With tinySA Markers chosen, the labels aren't the window's
  /// and nothing is raised for them.
  func testTheHoldRaisesForALabelTheLayoutDrewSmaller() throws {
    let burst = try Fixture.screen("screen-915-burst.png")
    let hold = ReferenceHold()
    let sent = LockedValue<[String]>([])
    hold.holdSeconds = { 300 }
    hold.mayAct = { true }
    hold.send = { commands, done in
      sent.locked { sent.value += commands }
      done(true)
    }
    // A peak at +5 dBm 9 rows under the top, its whole label 20 rows: smaller. One at −40 dBm, far down, isn't counted.
    let room = ReferenceHold.LabelRoom.of(
      [(level: 5, peakRow: 29, wholeRows: 20, pressed: true), (level: -40, peakRow: 110, wholeRows: 20, pressed: false)],
      graphTop: 20, divisionRows: 18)
    XCTAssertEqual(room, ReferenceHold.LabelRoom([.init(level: 5, pixels: 20, pressed: true)]))
    hold.labelsPlaced(room)
    var time = t0
    let deadline = Date().addingTimeInterval(120)  // the labels read first (Vision)
    while sent.locked({ sent.value.isEmpty }), Date() < deadline {
      hold.seen(burst, at: time)
      time += 0.5
      Thread.sleep(forTimeInterval: 0.02)
    }
    XCTAssertEqual(sent.locked { sent.value }, ["trace reflevel 20"])
    XCTAssertEqual(hold.held, 20)
    XCTAssertTrue(hold.raisingForLabels)

    let markers = ReferenceHold()
    let none = LockedValue<[String]>([])
    markers.holdSeconds = { 300 }
    markers.mayAct = { true }
    markers.markersChosen = { true }
    markers.ask = { _ in "" }
    markers.send = { commands, done in
      none.locked { none.value += commands }
      done(true)
    }
    markers.labelsPlaced(room)
    for _ in 0..<20 {
      markers.seen(burst, at: time)
      time += 0.5
      Thread.sleep(forTimeInterval: 0.02)
    }
    XCTAssertEqual(none.locked { none.value }, [])
    // Pressed as the layout's rule says (`PeakLabels.pressedAtTop`), for each label near the top.
    XCTAssertEqual(
      ReferenceHold.LabelRoom.of(
        [(level: 5, peakRow: 29, wholeRows: 20, pressed: false), (level: 0, peakRow: 45, wholeRows: 20, pressed: true)],
        graphTop: 20, divisionRows: 18)?.needs.map(\.pressed), [false, true])
  }

  func testTheMarkersAreListedAgainOnlyWhenTheGraphChanges() throws {
    // A tinySA paused at its menu redraws the same graph, its markers where they were: the same print. A pixel of the
    // graph changed is another; one of the waterfall under it isn't.
    let screen = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let print = ReferenceHold.graphPrint(screen, graph)
    XCTAssertEqual(ReferenceHold.graphPrint(screen, graph), print)
    var changed = screen
    changed.pixels[100 * screen.width + 200] ^= 0xFF
    XCTAssertNotEqual(ReferenceHold.graphPrint(changed, graph), print)
    var waterfall = screen
    waterfall.pixels[(graph.bottom + 20) * screen.width + 200] ^= 0xFF
    XCTAssertEqual(ReferenceHold.graphPrint(waterfall, graph), print)
  }

  func testLevelsAsCommandsSayThem() {
    XCTAssertEqual(ReferenceHold.Action.hold(-12.5).command, "trace reflevel -12.5")
    XCTAssertEqual(ReferenceHold.Action.hold(-30).command, "trace reflevel -30")
    XCTAssertEqual(ReferenceHold.text(19.999), "20")
  }

  func testTheSetUpCountsAHoldAsAUTO() {
    var state = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
    state.panel = AnalyzerSetup.Panel(manualReference: true)
    XCTAssertEqual(AnalyzerSetup.differences(state, items: [.reference]).map(\.item), [.reference])
    state.referenceHeld = true
    XCTAssertEqual(AnalyzerSetup.differences(state, items: [.reference]).map(\.item), [])
    // A level set by hand, a program's or the hold's, is followed as such; AUTO too.
    XCTAssertEqual(SetupKeeper.following("trace reflevel 20", ours: false), .known)
    XCTAssertEqual(AnalyzerSetup.assuming(state, after: ["trace reflevel auto"]).panel?.manualReference, false)
    XCTAssertEqual(AnalyzerSetup.assuming(state, after: ["trace reflevel -10"]).panel?.manualReference, true)
    XCTAssertTrue(AnalyzerSetup.assuming(state, after: ["trace reflevel auto"]).referenceHeld, "the hold's to end")
  }

  func testWithTinySAMarkersTheReferenceLevelIsTheApps() {
    // tinySA Markers with the hold on: a level set by hand isn't listed by the check at launch, and Reset sends no AUTO
    // for it (it doesn't undo the app's raise for the readouts). Otherwise the check asks as before.
    let keeper = SetupKeeper(session: Session())
    var known = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [1, 2], paused: false)
    known.panel = AnalyzerSetup.Panel(manualReference: true)
    keeper.know(known, stale: false)
    XCTAssertEqual(AnalyzerSetup.differences(keeper.state, items: [.reference], ownMarkers: true).map(\.item), [.reference])
    let managed = LockedValue(true)
    keeper.managesReference = { managed.value }
    XCTAssertTrue(keeper.state.referenceManaged)
    let differences = AnalyzerSetup.differences(keeper.state, items: [.reference, .markers], ownMarkers: true)
    XCTAssertEqual(differences.map(\.item), [])
    XCTAssertFalse(
      AnalyzerSetup.commands(for: differences, state: keeper.state, ownMarkers: true).contains("trace reflevel auto"))
    managed.value = false
    XCTAssertEqual(AnalyzerSetup.differences(keeper.state, items: [.reference], ownMarkers: true).map(\.item), [.reference])
  }

  func testALevelSetByHandFoundByASetUpIsTheMarkers() {
    // Taken on at the next picture: kept while the markers' readouts need the room, AUTO back on once they need a
    // division less for three seconds (AUTO's level isn't known, so it isn't lowered to a level by hand).
    var rules = ReferenceHold.Rules()
    rules.adopt()
    let eight = markers(8, at: -10)
    let taken = rules.step(graph(20, auto: false), at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    XCTAssertNil(taken.action)
    XCTAssertEqual(
      taken.note,
      "20 dBm set by hand, found by the set-up: kept while the markers' readouts need the room, AUTO back on once they need less")
    XCTAssertEqual(rules.held, 20)
    XCTAssertTrue(rules.heldForMarkers)
    for second in stride(from: 1.0, through: 400, by: 50) {
      XCTAssertNil(
        rules.step(graph(20, auto: false), at: at(second), holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
          .action, "kept at \(second) s: the markers need it")
    }
    XCTAssertEqual(rules.held, 20)
    let quiet = markers(8, at: -40)
    XCTAssertNil(
      rules.step(graph(20, auto: false), at: at(401), holdFor: minutes5, recording: false, mayAct: true, readouts: quiet).action)
    XCTAssertNil(
      rules.step(graph(20, auto: false), at: at(403), holdFor: minutes5, recording: false, mayAct: true, readouts: quiet).action)
    XCTAssertEqual(
      rules.step(graph(20, auto: false), at: at(404.5), holdFor: minutes5, recording: false, mayAct: true, readouts: quiet).action,
      .auto)
    // Needing more than the level found: raised as far as they need.
    rules = ReferenceHold.Rules()
    rules.adopt()
    _ = rules.step(graph(0, auto: false), at: t0, holdFor: minutes5, recording: false, mayAct: true, readouts: eight)
    XCTAssertEqual(
      rules.step(graph(0, auto: false), at: at(1), holdFor: minutes5, recording: false, mayAct: true, readouts: eight).action,
      .hold(20))
    // AUTO on, or a level held already: nothing taken on.
    rules = ReferenceHold.Rules()
    rules.adopt()
    _ = rules.step(graph(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: false, readouts: eight)
    XCTAssertNil(rules.held)
    rules = holding()
    rules.adopt()
    XCTAssertNil(rules.step(look(20, auto: false, highest: -70), at: at(2), holdFor: minutes5, recording: false, mayAct: true).note)
    XCTAssertFalse(rules.heldForMarkers)
  }

  func testTheKeeperKeepsTheHoldThroughWhatItFollows() {
    let keeper = SetupKeeper(session: Session())
    var known = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
    known.panel = AnalyzerSetup.Panel(manualReference: false)
    keeper.know(known, stale: false)
    keeper.referenceHeld(true)
    keeper.followed(["trace reflevel 20"], ours: true)
    XCTAssertEqual(keeper.state.panel?.manualReference, true)
    XCTAssertFalse(keeper.isStale)
    XCTAssertTrue(AnalyzerSetup.differences(keeper.state, items: [.reference]).isEmpty)
    keeper.referenceHeld(false)
    XCTAssertEqual(AnalyzerSetup.differences(keeper.state, items: [.reference]).map(\.item), [.reference])
  }

  func testProgramsCommandsThatSetTheReferenceLevel() {
    XCTAssertTrue(Automation.setsReference("trace reflevel 0"))
    XCTAssertTrue(Automation.setsReference("TRACE REFLEVEL auto"))
    XCTAssertTrue(Automation.setsReference("trace scale auto"))
    XCTAssertFalse(Automation.setsReference("trace scale 10"))
    XCTAssertFalse(Automation.setsReference("trace 1 value"))
  }
}
