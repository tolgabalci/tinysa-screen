import XCTest

@testable import TinySAKit

/// The attenuation hold's rules: AUTO taken over by hand at the level the signals need, raised at once near
/// compression, lowered only after a quiet spell, and nothing done to a level someone else set.
final class AttenuationHoldTests: XCTestCase {
  private let minute: TimeInterval = 60

  func testItTakesOverAUTORaisesAtOnceAndLowersAfterAQuietSpell() {
    var rules = AttenuationHold.Rules()
    var time = Date()
    func step(_ setting: InputSetting, _ strongest: Double?, recording: Bool = false) -> AttenuationHold.Outcome {
      time += 1
      return rules.step(setting, strongest: strongest, at: time, holdFor: minute, recording: recording, mayAct: true)
    }
    // AUTO at 0 dB, a signal at −40 dBm at the input: by hand at 0 dB (another value first, as AUTO is at 0).
    let taken = step(InputSetting(attenuation: 0, auto: true), -40)
    XCTAssertEqual(taken.action, .hold(0, fromAuto: 0))
    XCTAssertEqual(taken.action?.commands, ["attenuate 1", "attenuate 0"])
    XCTAssertEqual(rules.held, 0)
    var setting = InputSetting(attenuation: 0, auto: false)
    XCTAssertNil(step(setting, -40).action, "shown: held")
    // A burst at −8 dBm at the input: −8 at the mixer nears compression (−11), raised at once to keep it at −14.
    let raised = step(setting, -8)
    XCTAssertEqual(raised.action, .hold(6, fromAuto: nil))
    XCTAssertEqual(raised.action?.commands, ["attenuate 6"])
    setting.attenuation = 6
    XCTAssertNil(step(setting, -8).action)
    // The burst comes and goes: held while it comes back within the hold's time.
    for k in 0..<50 { XCTAssertNil(step(setting, k % 10 == 0 ? -8 : -40).action) }
    // Quiet for a minute: lowered to what the quiet spell needed.
    var lowered: AttenuationHold.Action?
    for _ in 0..<70 where lowered == nil { lowered = step(setting, -40).action }
    XCTAssertEqual(lowered, .hold(0, fromAuto: nil))
    setting.attenuation = 0
    XCTAssertNil(step(setting, nil).action)
    // A stronger signal: more attenuation, 31 dB at most.
    XCTAssertEqual(step(setting, 25).action, .hold(31, fromAuto: nil))
  }

  func testAQuietSpellWaitsForARecordingAndAClippedLevel() {
    var rules = AttenuationHold.Rules()
    var time = Date()
    _ = rules.step(InputSetting(attenuation: 7, auto: true), strongest: 0, at: time, holdFor: 10, recording: false, mayAct: true)
    XCTAssertEqual(rules.held, 14)
    let setting = InputSetting(attenuation: 14, auto: false)
    var actions: [AttenuationHold.Action] = []
    for _ in 0..<30 {
      time += 1
      let outcome = rules.step(setting, strongest: -40, at: time, holdFor: 10, recording: true, mayAct: true)
      if let action = outcome.action { actions.append(action) }
    }
    XCTAssertEqual(actions, [], "not lowered while a recording runs")
    time += 1
    XCTAssertEqual(
      rules.step(setting, strongest: -40, at: time, holdFor: 10, recording: false, mayAct: true).action,
      .hold(0, fromAuto: nil), "lowered once it ends")
    // A level drawn at the graph's top may be higher: it never lets the attenuation come down.
    var clipped = AttenuationHold.Rules()
    _ = clipped.step(InputSetting(attenuation: 0, auto: true), strongest: -20, at: time, holdFor: 5, recording: false, mayAct: true)
    let held = InputSetting(attenuation: 0, auto: false)
    _ = clipped.step(held, strongest: -20, at: time, holdFor: 5, recording: false, mayAct: true)
    XCTAssertEqual(clipped.held, 0)
  }

  func testALevelSomeoneElseSetIsLeftAlone() {
    var rules = AttenuationHold.Rules()
    let time = Date()
    // Set by hand at 10 dB by the person: nothing.
    XCTAssertNil(rules.step(InputSetting(attenuation: 10, auto: false), strongest: 0, at: time, holdFor: 60, recording: false, mayAct: true).action)
    XCTAssertTrue(rules.leftAlone)
    // Holding, then changed at the analyzer: once a second read agrees, no longer held, left as it is.
    var holding = AttenuationHold.Rules()
    _ = holding.step(InputSetting(attenuation: 0, auto: true), strongest: nil, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    _ = holding.step(InputSetting(attenuation: 0, auto: false), strongest: nil, at: time + 1, holdFor: 60, recording: false, mayAct: true, reads: 2)
    let first = holding.step(InputSetting(attenuation: 15, auto: false), strongest: nil, at: time + 2, holdFor: 60, recording: false, mayAct: true, reads: 3)
    XCTAssertEqual(first, AttenuationHold.Outcome(askBack: true), "one read: the analyzer asked")
    XCTAssertEqual(holding.held, 0, "still the hold's")
    XCTAssertNil(
      holding.step(InputSetting(attenuation: 15, auto: false), strongest: nil, at: time + 2.5, holdFor: 60, recording: false, mayAct: true, reads: 3).note,
      "the same read, another sweep: not a second read")
    let changed = holding.step(InputSetting(attenuation: 15, auto: false), strongest: nil, at: time + 3, holdFor: 60, recording: false, mayAct: true, reads: 4)
    XCTAssertNil(changed.action)
    XCTAssertNil(holding.held)
    XCTAssertEqual(changed.note, "Another attenuation was set by hand: 0 dB no longer held, 15 dB left as it is")
    // AUTO on again: taken over again.
    XCTAssertNotNil(holding.step(InputSetting(attenuation: 30, auto: true), strongest: nil, at: time + 4, holdFor: 60, recording: false, mayAct: true).action)
    // A program set it: left to it.
    var program = AttenuationHold.Rules()
    _ = program.step(InputSetting(attenuation: 0, auto: true), strongest: nil, at: time, holdFor: 60, recording: false, mayAct: true)
    let left = program.step(InputSetting(attenuation: 0, auto: false), strongest: nil, at: time + 1, holdFor: 60, recording: false, mayAct: true, taken: true)
    XCTAssertEqual(left.note, "A program set the attenuation itself: 0 dB left to it")
    // Off in Settings while holding: AUTO back on.
    var off = AttenuationHold.Rules()
    _ = off.step(InputSetting(attenuation: 0, auto: true), strongest: nil, at: time, holdFor: 60, recording: false, mayAct: true)
    XCTAssertEqual(
      off.step(InputSetting(attenuation: 0, auto: false), strongest: nil, at: time + 1, holdFor: nil, recording: false, mayAct: true).action,
      .auto)
    // The LNA on: no attenuator, nothing done.
    var lna = AttenuationHold.Rules()
    XCTAssertNil(lna.step(InputSetting(attenuation: 0, auto: true, lna: true), strongest: 0, at: time, holdFor: 60, recording: false, mayAct: true).action)
  }

  func testALevelThatDoesntShowIsGivenUp() {
    var rules = AttenuationHold.Rules()
    let time = Date()
    _ = rules.step(InputSetting(attenuation: 0, auto: true), strongest: -8, at: time, holdFor: 60, recording: false, mayAct: true)
    XCTAssertEqual(rules.held, 6)
    // Once it has had both 10 s and 10 sweeps to show, the tinySA is asked for its attenuation, and the hold waits for
    // its answer however long a busy Mac takes (asked again after another 10 s): given up only when a read after the
    // ask still doesn't show it. Up to 1.7 it was given up on the clock.
    for k in 1...9 {
      let outcome = rules.step(
        InputSetting(attenuation: 0, auto: true), strongest: -8, at: time + 1.1 * Double(k), holdFor: 60,
        recording: false, mayAct: true)
      XCTAssertNil(outcome.note, "sweep \(k)")
    }
    let asked = rules.step(
      InputSetting(attenuation: 0, auto: true), strongest: -8, at: time + 11, holdFor: 60, recording: false, mayAct: true)
    XCTAssertTrue(asked.askBack)
    XCTAssertNil(asked.note)
    for second in [12.0, 15, 20] {
      let outcome = rules.step(
        InputSetting(attenuation: 0, auto: true), strongest: -8, at: time + second, holdFor: 60, recording: false,
        mayAct: true)
      XCTAssertNil(outcome.note, "no answer yet at \(second) s")
      XCTAssertFalse(outcome.askBack, "asked once a patience")
    }
    XCTAssertTrue(
      rules.step(InputSetting(attenuation: 0, auto: true), strongest: -8, at: time + 21.5, holdFor: 60, recording: false, mayAct: true)
        .askBack, "asked again")
    let gaveUp = rules.step(
      InputSetting(attenuation: 0, auto: true), strongest: -8, at: time + 22, holdFor: 60, recording: false, mayAct: true,
      reads: 1)
    XCTAssertEqual(gaveUp.note, "6 dB didn't show on the tinySA: hold given up, AUTO back on")
    XCTAssertEqual(gaveUp.action, .auto, "its own level may be there all the same: AUTO back on")
    XCTAssertNil(rules.held)
    // AUTO isn't taken over again at once.
    XCTAssertNil(
      rules.step(InputSetting(attenuation: 0, auto: true), strongest: -8, at: time + 23, holdFor: 60, recording: false, mayAct: true).action)
    XCTAssertNotNil(
      rules.step(InputSetting(attenuation: 0, auto: true), strongest: -8, at: time + 34, holdFor: 60, recording: false, mayAct: true).action)
    // Resumed from before: kept when the panel shows it, dropped when it doesn't.
    var resumed = AttenuationHold.Rules()
    resumed.resume(12)
    XCTAssertNil(resumed.step(InputSetting(attenuation: 12, auto: false), strongest: nil, at: time, holdFor: 60, recording: false, mayAct: true).action)
    XCTAssertEqual(resumed.held, 12)
    var stale = AttenuationHold.Rules()
    stale.resume(12)
    _ = stale.step(InputSetting(attenuation: 3, auto: false), strongest: nil, at: time, holdFor: 60, recording: false, mayAct: true)
    XCTAssertNil(stale.held)
  }

  /// The test offset (TINYSA_SCREEN_HOLD_TEST_OFFSET): taken in a debug build, ignored in a release build, and
  /// 0 for anything that isn't a number.
  func testTheTestOffsetIsForDebugBuildsOnly() {
    let set = ["TINYSA_SCREEN_HOLD_TEST_OFFSET": "15"]
    XCTAssertEqual(AttenuationHold.testOffset(environment: set, debug: true), 15)
    XCTAssertEqual(AttenuationHold.testOffset(environment: set, debug: false), 0, "a release build ignores it")
    XCTAssertEqual(AttenuationHold.testOffset(environment: [:], debug: true), 0)
    XCTAssertEqual(AttenuationHold.testOffset(environment: ["TINYSA_SCREEN_HOLD_TEST_OFFSET": "lots"], debug: true), 0)
    XCTAssertEqual(AttenuationHold.testOffset(environment: ["TINYSA_SCREEN_HOLD_TEST_OFFSET": "inf"], debug: true), 0)
    // This test process sets none.
    XCTAssertEqual(AttenuationHold.testOffset, 0)
  }

  /// A level that shows a few sweeps late, as on a tinySA Ultra+ ZS406 on a loaded Mac (4 dB shown on the tinySA 4 s
  /// after it was sent, its panel's read and read back later still): held, not given up, while it has had fewer than
  /// 10 sweeps, however long they take. Once held, it steps on as before.
  func testALevelThatShowsAFewSweepsLateIsHeld() {
    var rules = AttenuationHold.Rules()
    let time = Date()
    _ = rules.step(InputSetting(attenuation: 16, auto: true), strongest: -30, at: time, holdFor: 60, recording: false, mayAct: true)
    XCTAssertEqual(rules.held, 0)
    var setting = InputSetting(attenuation: 0, auto: false)
    _ = rules.step(setting, strongest: -30, at: time + 1, holdFor: 60, recording: false, mayAct: true)
    // A burst: raised to 4 dB.
    let raised = rules.step(setting, strongest: -10, at: time + 2, holdFor: 60, recording: false, mayAct: true)
    XCTAssertEqual(raised.action, .hold(4, fromAuto: nil))
    // Sweeps 2 s apart: past 10 s by the sixth, still waiting.
    for k in 1...7 {
      let outcome = rules.step(setting, strongest: -10, at: time + 2 + 2 * Double(k), holdFor: 60, recording: false, mayAct: true)
      XCTAssertNil(outcome.note, "sweep \(k), \(2 * k) s on")
      XCTAssertNil(outcome.action)
    }
    // It shows at the eighth, 16 s on: held.
    setting.attenuation = 4
    XCTAssertNil(rules.step(setting, strongest: -10, at: time + 18, holdFor: 60, recording: false, mayAct: true).note)
    XCTAssertEqual(rules.held, 4)
    // And a stronger burst steps it again.
    XCTAssertEqual(
      rules.step(setting, strongest: 0, at: time + 20, holdFor: 60, recording: false, mayAct: true).action,
      .hold(14, fromAuto: nil))
  }

  /// One read that differs from the level held (a stale frame, a misread of the panel) ends nothing: the analyzer is
  /// asked, and when its read back says the held level, the hold goes on. Two reads that agree another level was set
  /// end it. A read of AUTO the same.
  func testOneDifferingReadEndsNothing() {
    var rules = AttenuationHold.Rules()
    let time = Date()
    _ = rules.step(InputSetting(attenuation: 7, auto: true), strongest: -10, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    XCTAssertEqual(rules.held, 4)
    let held = InputSetting(attenuation: 4, auto: false)
    _ = rules.step(held, strongest: -10, at: time + 1, holdFor: 60, recording: false, mayAct: true, reads: 2)
    // The panel misread as 0 dB: asked, still held.
    XCTAssertTrue(
      rules.step(InputSetting(attenuation: 0, auto: false), strongest: -10, at: time + 2, holdFor: 60, recording: false, mayAct: true, reads: 3).askBack)
    XCTAssertEqual(rules.held, 4)
    // The analyzer reads back 4 dB: held, and a stronger burst steps it as before.
    XCTAssertNil(rules.step(held, strongest: -10, at: time + 3, holdFor: 60, recording: false, mayAct: true, reads: 4).note)
    XCTAssertEqual(
      rules.step(held, strongest: 0, at: time + 4, holdFor: 60, recording: false, mayAct: true, reads: 4).action,
      .hold(14, fromAuto: nil))
    // AUTO read twice: no longer held, and nothing sent.
    var auto = AttenuationHold.Rules()
    _ = auto.step(InputSetting(attenuation: 0, auto: true), strongest: nil, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    _ = auto.step(InputSetting(attenuation: 0, auto: false), strongest: nil, at: time + 1, holdFor: 60, recording: false, mayAct: true, reads: 2)
    XCTAssertTrue(auto.step(InputSetting(attenuation: 0, auto: true), strongest: nil, at: time + 2, holdFor: 60, recording: false, mayAct: true, reads: 3).askBack)
    let back = auto.step(InputSetting(attenuation: 0, auto: true), strongest: nil, at: time + 3, holdFor: 60, recording: false, mayAct: true, reads: 4)
    XCTAssertEqual(back.note, "AUTO is back on: 0 dB no longer held")
    XCTAssertNil(back.action)
  }

  /// The hold sends 14 dB, and before it shows the person sets 20 dB by hand at the analyzer. Readings of 20 dB make the
  /// hold stand aside, and nothing is sent over the person's level, AUTO least of all.
  func testALevelSetByHandWhileOneIsOnItsWayIsLeftAlone() {
    var rules = AttenuationHold.Rules()
    let time = Date()
    let first = rules.step(InputSetting(attenuation: 0, auto: true), strongest: 0, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    XCTAssertEqual(first.action, .hold(14, fromAuto: 0))
    var actions: [AttenuationHold.Action] = []
    var notes: [String] = []
    var asked = 0
    for k in 1...30 {
      let o = rules.step(
        InputSetting(attenuation: 20, auto: false), strongest: 0, at: time + Double(k), holdFor: 60, recording: false,
        mayAct: true, reads: 1 + k)
      if let a = o.action { actions.append(a) }
      if let n = o.note { notes.append(n) }
      if o.askBack { asked += 1 }
    }
    XCTAssertEqual(actions, [], "nothing sent over the person's 20 dB: \(notes)")
    XCTAssertNil(rules.held)
    XCTAssertTrue(rules.leftAlone)
    XCTAssertEqual(asked, 1, "the analyzer asked once")
    XCTAssertEqual(notes, ["20 dB was set by hand while 14 dB was on its way: left as it is, no longer held"])
    // Readings of one level alone (the same read, no later one) aren't enough.
    var once = AttenuationHold.Rules()
    _ = once.step(InputSetting(attenuation: 0, auto: true), strongest: 0, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    for k in 1...5 {
      XCTAssertNil(
        once.step(InputSetting(attenuation: 20, auto: false), strongest: 0, at: time + Double(k), holdFor: 60, recording: false, mayAct: true, reads: 2).note)
    }
    XCTAssertEqual(once.held, 14, "still waiting for its level")
  }

  /// A run of sweeps after the hold took AUTO over or raised: each reading by hand at `levels[k]` (nil: AUTO), the read
  /// count rising. The commands sent and the notes said.
  private func readings(
    _ rules: inout AttenuationHold.Rules, _ levels: [Double?], from time: Date, strongest: Double = 0, reads: Int = 1
  ) -> (actions: [AttenuationHold.Action], notes: [String]) {
    var actions: [AttenuationHold.Action] = []
    var notes: [String] = []
    for (k, level) in levels.enumerated() {
      let o = rules.step(
        InputSetting(attenuation: level ?? 0, auto: level == nil), strongest: strongest, at: time + 1.1 * Double(k + 1),
        holdFor: 60, recording: false, mayAct: true, reads: reads + k + 1)
      if let a = o.action { actions.append(a) }
      if let n = o.note { notes.append(n) }
    }
    return (actions, notes)
  }

  /// Readings of AUTO throughout, as before the hold took it over: the level sent never showed, and what's on the
  /// analyzer is AUTO's or the hold's, so AUTO goes back on.
  func testAUTOThroughoutGivesUpWithAUTO() {
    let time = Date()
    var rules = AttenuationHold.Rules()
    _ = rules.step(InputSetting(attenuation: 0, auto: true), strongest: 0, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    let run = readings(&rules, Array(repeating: nil, count: 12), from: time)
    XCTAssertEqual(run.actions, [.auto])
    XCTAssertEqual(run.notes, ["14 dB didn't show on the tinySA: hold given up, AUTO back on"])
    XCTAssertFalse(rules.leftAlone)
  }

  /// A raise from the hold's own 0 dB that never shows, the analyzer still at 0 dB by hand: the hold's own level, or the
  /// same set again by hand, which can't be told apart. Held, and nothing sent (AUTO over it was sent before).
  func testTheOldLevelByHandThroughoutIsHeldAndNothingSent() {
    let time = Date()
    var rules = AttenuationHold.Rules()
    _ = rules.step(InputSetting(attenuation: 0, auto: true), strongest: -30, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    _ = rules.step(InputSetting(attenuation: 0, auto: false), strongest: -30, at: time + 1, holdFor: 60, recording: false, mayAct: true, reads: 2)
    XCTAssertEqual(
      rules.step(InputSetting(attenuation: 0, auto: false), strongest: 0, at: time + 2, holdFor: 60, recording: false, mayAct: true, reads: 3).action,
      .hold(14, fromAuto: nil))
    let run = readings(&rules, Array(repeating: 0, count: 12), from: time + 2, reads: 3)
    XCTAssertEqual(run.actions.filter { $0 == .auto }, [], "no AUTO over 0 dB by hand: \(run.notes)")
    XCTAssertTrue(run.notes.contains("14 dB didn't show on the tinySA, which still shows 0 dB set by hand: 0 dB held, nothing sent"))
    XCTAssertFalse(rules.leftAlone)
  }

  /// Readings by hand that never settle (20 dB by hand, its every other read misread as 28, the read back not in yet):
  /// another level set by hand was seen, so nothing is sent when the level sent never shows.
  func testReadingsByHandThatDontSettleSendNothing() {
    let time = Date()
    var rules = AttenuationHold.Rules()
    _ = rules.step(InputSetting(attenuation: 0, auto: true), strongest: 0, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    let run = readings(&rules, (1...12).map { $0 % 2 == 0 ? 20 : 28 }, from: time)
    XCTAssertEqual(run.actions, [])
    XCTAssertEqual(run.notes, ["14 dB didn't show on the tinySA, and another level set by hand was read meanwhile: left as it is, no longer held"])
    XCTAssertNil(rules.held)
    XCTAssertTrue(rules.leftAlone)
  }

  /// 0 dB set by hand while the hold raises from AUTO at 0 dB: AUTO before, so 0 dB by hand is someone else's, left
  /// alone once read twice.
  func testZeroByHandWhileTheHoldRaisesFromAUTOAtZero() {
    let time = Date()
    var rules = AttenuationHold.Rules()
    _ = rules.step(InputSetting(attenuation: 0, auto: true), strongest: 0, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    let run = readings(&rules, Array(repeating: 0, count: 12), from: time)
    XCTAssertEqual(run.actions, [])
    XCTAssertEqual(run.notes, ["0 dB was set by hand while 14 dB was on its way: left as it is, no longer held"])
    XCTAssertTrue(rules.leftAlone)
  }

  /// Letting go (quitting, a feeder taking the analyzer) a read after another level was set by hand: AUTO isn't sent
  /// over it. Without such a read, AUTO goes back on as before.
  func testLettingGoSendsNoAUTOOverALevelSetByHandJustRead() {
    let time = Date()
    let hold = AttenuationHold()
    var rules = AttenuationHold.Rules()
    _ = rules.step(InputSetting(attenuation: 0, auto: true), strongest: -30, at: time, holdFor: 60, recording: false, mayAct: true, reads: 1)
    _ = rules.step(InputSetting(attenuation: 0, auto: false), strongest: -30, at: time + 1, holdFor: 60, recording: false, mayAct: true, reads: 2)
    var plain = rules
    XCTAssertTrue(rules.step(InputSetting(attenuation: 20, auto: false), strongest: -30, at: time + 2, holdFor: 60, recording: false, mayAct: true, reads: 3).askBack)
    XCTAssertTrue(rules.handLevelInDoubt)
    hold.rules = rules
    var sent: [String] = []
    hold.lettingGo { sent.append($0); return true }
    XCTAssertEqual(sent, [])
    XCTAssertNil(hold.held)
    // Held and shown, nothing else read: AUTO back on.
    XCTAssertFalse(plain.handLevelInDoubt)
    _ = plain.step(InputSetting(attenuation: 0, auto: false), strongest: -30, at: time + 2, holdFor: 60, recording: false, mayAct: true, reads: 3)
    hold.rules = plain
    hold.lettingGo { sent.append($0); return true }
    XCTAssertEqual(sent, ["attenuate auto"])
  }
}
