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

  func testTurnedOffWhileHoldingPutsAUTOBackOnAtOnce() {
    var rules = holding()
    XCTAssertEqual(rules.step(look(20, auto: false), at: at(30), holdFor: nil, recording: true, mayAct: true).action, .auto)
    XCTAssertNil(rules.held)
  }

  func testAHoldThatNeverShowsIsGivenUp() {
    var rules = ReferenceHold.Rules()
    _ = rules.step(look(10, auto: true), at: t0, holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertEqual(rules.step(look(20, auto: true), at: at(1), holdFor: minutes5, recording: false, mayAct: true).action, .hold(20))
    XCTAssertNil(rules.step(look(20, auto: true), at: at(5), holdFor: minutes5, recording: false, mayAct: true).note)
    let given = rules.step(look(20, auto: true), at: at(6.5), holdFor: minutes5, recording: false, mayAct: true)
    XCTAssertNil(given.action)
    XCTAssertNotNil(given.note)
    XCTAssertNil(rules.held)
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
    let expected: [(name: String, top: Double, auto: Bool, highest: Double)] = [
      ("screen-ref-auto.png", 10, true, -73.3), ("screen-ref-manual.png", 60, false, -39.4),
      ("screen-433.png", 0, true, -87.1), ("screen-915-burst.png", 10, true, -23.3),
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
    }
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
