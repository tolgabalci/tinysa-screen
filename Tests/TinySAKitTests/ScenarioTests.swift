import Foundation
import XCTest

@testable import TinySAKit

/// Sequences a person goes through, driven through the hold, the side list's log and a recording (`ScenarioRig`), the
/// rules checked after every step, on demand (`scripts/scenarios.sh`). The scripted ones are bugs found by using the app, each failing on the code before
/// its fix; the random ones mix every step, from fixed seeds (`SCENARIO_SEEDS` and `SCENARIO_STEPS` for longer runs).
final class ScenarioTests: XCTestCase {
  typealias Step = ScenarioRig.Step

  /// On demand only (`scripts/scenarios.sh`): not part of `swift test`'s ordinary run.
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh runs these")
  }

  /// Three signals, held a few sweeps.
  private let three: [Int: Int] = [90: 80, 210: 100, 330: 120]
  private func settle(_ signals: [Int: Int], _ sweeps: Int = 3) -> [Step] {
    Array(repeating: .sweep(signals), count: sweeps)
  }

  // MARK: Settings changed while peaks are held

  /// More peaks asked for keep those held and add the next (1.8.0, eadc97b: raising Number of peaks cleared them).
  func testRaisingTheCountKeepsWhatsHeld() throws {
    let rig = ScenarioRig(count: 2)
    rig.run(settle(three))
    let before = try XCTUnwrap(rig.held).peaks
    XCTAssertEqual(before.count, 2)
    rig.run([.count(5)])
    let after = try XCTUnwrap(rig.held, "still holding as the count is raised")
    for peak in before {
      let kept = after.peaks.first { $0.column == peak.column }
      XCTAssertEqual(kept?.time, peak.time, "peak at \(peak.column) kept with its time")
    }
    XCTAssertEqual(after.peaks.count, 3, "the third added at once")
    XCTAssertEqual(rig.signalRows.count, 3)
  }

  /// Fewer peaks take away only those beyond the count.
  func testLoweringTheCountTakesOnlyTheWeakest() throws {
    let rig = ScenarioRig(count: 5)
    rig.run(settle(three) + [.count(2)])
    let after = try XCTUnwrap(rig.held)
    XCTAssertEqual(Set(after.peaks.map(\.column)).count, 2)
    XCTAssertFalse(after.peaks.contains { abs($0.column - 330) <= 2 }, "the weakest went")
    XCTAssertEqual(rig.signalRows.count, 3, "its row stays, no longer held")
  }

  /// Another Peak hold time keeps what's held (1.8.0, eadc97b).
  func testAnotherHoldTimeKeepsWhatsHeld() throws {
    let rig = ScenarioRig(count: 5, window: 60)
    rig.run(settle(three) + [.window(300), .sweep(three), .window(nil), .sweep(three), .window(30)])
    XCTAssertEqual(rig.held?.peaks.count, 3)
    XCTAssertEqual(rig.signalRows.count, 3, "the same three rows all through")
  }

  /// Fewer peaks and then more again: each peak back on its own row, no second row for it (build 638: two rows with
  /// the same time, frequency and level, one gone and one held).
  func testFewerPeaksThenMoreKeepsOneRowEach() throws {
    let rig = ScenarioRig(count: 5, window: 60)
    rig.run(settle(three) + [.count(1), .sweep(three), .count(5), .sweep(three)])
    let rows = rig.log.entries.filter { row in three.keys.contains { abs($0 - row.column) <= 4 } }
    XCTAssertEqual(rows.count, 3, "one row a peak")
    XCTAssertEqual(rig.log.entries.filter(\.held).count, 3, "all three held again")
  }

  /// A held peak whose top rises in a later sweep keeps one row, and its label shows the row's time, when its signal
  /// began (`PeakLog.timed`), as the window draws it. At 5 GHz a label said 2:13:47 over a row that said 2:10:06
  /// (1.8.0). Rows 96 and 95 both read −30 dBm, row 93 −29.
  func testATopThatRisesKeepsItsTime() throws {
    let rig = ScenarioRig(count: 5, window: 300)
    rig.run(settle([210: 96]))
    let began = try XCTUnwrap(rig.held?.peaks.first?.time)
    rig.run([.wait(20)] + settle([210: 95]) + [.wait(20)] + settle([210: 93]))
    let peak = try XCTUnwrap(rig.log.timed(rig.held)?.peaks.first)
    XCTAssertEqual(peak.row, 93)
    XCTAssertEqual(peak.time, began, "the label: when its signal began")
    let rows = rig.log.entries.filter { abs($0.column - 210) <= 4 }  // the picture's own signal at 460 has its own
    XCTAssertEqual(rows.count, 1, "one row")
    XCTAssertEqual(rows.first?.shownTime, began)
    XCTAssertEqual(rows.first?.dBm, "−29")
  }

  /// A side list row follows its signal for as long as it lasts, whatever Peak hold time is: held 30 s, a signal on
  /// for 10 minutes, its level wobbling a row or two and missing from a sweep now and then, is one row of 10 minutes.
  /// Gone for longer than its gap tolerance and back, it's a second row (the owner's rule, 1.8.0).
  func testARowFollowsItsSignalPastPeakHoldTime() throws {
    // At column 250 the picture's own trace has no bump standing 3 dB over its floor and its noise.
    let rig = ScenarioRig(count: 5, window: 30)
    var steps: [Step] = []
    for k in 0..<600 { steps.append(.sweep(k % 37 == 36 ? [:] : [250: 95 + k % 3])) }
    rig.run(steps)
    let rows = rig.log.entries.filter { abs($0.column - 250) <= 4 }
    XCTAssertEqual(rows.count, 1, "one row: \(rows.map { ($0.shownTime, $0.duration ?? -1) })")
    XCTAssertGreaterThan(rows.first?.duration ?? 0, 590)
    rig.run(Array(repeating: .sweep([:]), count: 30) + Array(repeating: .sweep([250: 95]), count: 5))
    let again = rig.log.entries.filter { abs($0.column - 250) <= 4 }
    XCTAssertEqual(again.count, 2, "gone and back: a second row \(again.map { ($0.present, $0.sweepsSeen, $0.sweepsSinceBegan) })")
  }

  /// A shorter hold time lets go at once of what's older than it, and only that.
  func testAShorterHoldTimeLetsGoOfOldPeaksOnly() throws {
    let rig = ScenarioRig(count: 5, window: 300)
    rig.run(settle([90: 80]) + [.sweep([:]), .wait(40)] + settle([210: 100]) + [.sweep([:]), .window(20)])
    let after = try XCTUnwrap(rig.held)
    XCTAssertFalse(after.peaks.contains { abs($0.column - 90) <= 2 }, "older than 20 s: gone")
    XCTAssertTrue(after.peaks.contains { abs($0.column - 210) <= 2 }, "newer: kept")
  }

  /// From a time to Until cleared and back to a time: a level reached under the first time and not since keeps its
  /// level while it's younger than the new time (build 616: it fell to the latest sweep's level at once, and a signal
  /// that had stopped lost its peak; the scenario rig's seed 18 of 300 steps).
  func testATimeUntilClearedAndATimeAgain() throws {
    let rig = ScenarioRig(count: 5, window: 60)
    rig.run(settle([330: 60]) + [.wait(20), .window(nil)] + settle([330: 110]) + [.wait(10)])
    XCTAssertEqual(rig.held?.peaks.first { abs($0.column - 330) <= 2 }?.row, 60, "held until cleared")
    rig.run([.window(30)])
    XCTAssertEqual(rig.held?.peaks.first { abs($0.column - 330) <= 2 }?.row, 60, "reached 13 s before: held at 30 s")
    rig.run([.wait(20)])
    XCTAssertEqual(rig.held?.peaks.first { abs($0.column - 330) <= 2 }?.row, 110, "and let go 30 s after it")
  }

  /// A label freed by another's going takes a peak held all along: its new row has that peak's time, and keeps it as
  /// the next sweeps see the signal (build 616: the row showed when the level came in, then moved to the sweep after,
  /// 46 s later here).
  func testARowForAPeakHeldAllAlongKeepsItsTime() throws {
    let rig = ScenarioRig(count: 2, window: 60)
    rig.run(settle([90: 60, 210: 70, 330: 110]) + [.window(nil)] + settle([330: 110]) + [.wait(40), .window(30)])
    let row = try XCTUnwrap(rig.log.entries.first { $0.held && abs($0.column - 330) <= 2 }, "labelled once the two went")
    let shown = row.shownTime
    rig.run(settle([330: 110], 2))
    XCTAssertEqual(rig.log.entries.first { $0.id == row.id }?.shownTime, shown, "its time never moves")
  }

  // MARK: The analyzer's menu, keypads and screens

  /// With the tinySA's menu open the hold carries on: labels keep their text and the side list takes new peaks
  /// (1.8.0, 5ca6c23: every label went, new ones came with their times alone, and the list took nothing).
  func testTheMenuOpenMidSession() throws {
    let rig = ScenarioRig(count: 5)
    rig.run(settle(three) + [.cover(.menu)] + settle(three.merging([170: 90]) { a, _ in a }))
    XCTAssertNotNil(rig.held?.scale, "the span known under the menu")
    XCTAssertEqual(rig.held?.peaks.compactMap(\.frequency).count, 4, "every label with its megahertz")
    XCTAssertEqual(rig.signalRows.count, 4, "the side list took the new peak while the menu is open")
    rig.run([.cover(.none)])
    XCTAssertEqual(rig.held?.peaks.count, 4)
    XCTAssertEqual(rig.signalRows.count, 4)
  }

  /// A peak under the menu's columns stays held as the menu opens over it, and isn't drawn over the menu.
  func testAPeakUnderTheMenu() throws {
    let rig = ScenarioRig(count: 5)
    rig.run(settle([420: 90, 130: 100]) + [.cover(.menu)] + settle([420: 90, 130: 100]) + [.cover(.none)])
    XCTAssertEqual(rig.held?.peaks.count, 2)
  }

  /// A recording begun under the tinySA's menu while the peaks are paused ends holding the window's peaks, the one
  /// under the menu's columns too (1.8.0: a GIF's hold let go of a level a hold time after it first came in, where
  /// the window lets go that long after it was last reached, and the menu's columns aren't reached under it; paused,
  /// the GIF never picked the peak up again). Its signal goes as the menu opens, so nothing gives it back to the GIF.
  func testARecordingBegunUnderTheMenuWhilePaused() throws {
    let rig = ScenarioRig(count: 5, window: 30)
    let two = [455: 86, 130: 100]
    let one = [130: 100]
    rig.run(
      settle(two, 20) + [.cover(.menu), .pause(true), .record(true)] + settle(one, 14) + [.cover(.none)]
        + settle(one, 2) + [.record(false)])
    XCTAssertEqual(rig.held?.peaks.count, 2)
  }

  /// A number keypad open for a while and closed again: nothing held is lost meanwhile.
  func testAKeypadOpenAndClosed() throws {
    let rig = ScenarioRig(count: 5)
    rig.run(settle(three) + [.cover(.keypad), .wait(5), .cover(.none)] + settle(three))
    XCTAssertEqual(rig.held?.peaks.count, 3)
    XCTAssertEqual(rig.signalRows.count, 3)
  }

  /// Another span starts over, and the span coming back starts over again with the side list keeping its rows.
  func testASpanAndBack() throws {
    let rig = ScenarioRig(count: 5)
    rig.run(settle(three) + [.cover(.otherSpan), .wait(3), .cover(.none)] + settle(three))
    XCTAssertEqual(rig.held?.peaks.count, 3)
  }

  // MARK: Pause, Clear and the modes

  /// Paused, the held peaks go on by their usual rules and no new one is picked up; played again, it is
  /// (1.8.0, 4812331: Pause froze the peaks).
  func testPauseAndPlay() throws {
    let rig = ScenarioRig(count: 5, window: 10)
    rig.run(settle(three) + [.pause(true)] + settle([90: 80, 170: 90], 15))
    let paused = try XCTUnwrap(rig.held)
    XCTAssertFalse(paused.peaks.contains { abs($0.column - 170) <= 2 }, "nothing new while paused")
    XCTAssertFalse(paused.peaks.contains { abs($0.column - 330) <= 2 }, "and what ran out went")
    rig.run([.pause(false)] + settle([90: 80, 170: 90]))
    XCTAssertTrue(try XCTUnwrap(rig.held).peaks.contains { abs($0.column - 170) <= 2 }, "picked up when played")
  }

  /// A pause doesn't put off what Peak hold time lets go: a level is let go on time, paused or not, and after Play
  /// (1.8.0, 4812331: Play moved every level's expiry on by the pause's length).
  func testAPauseDoesntPutOffExpiry() throws {
    let rig = ScenarioRig(count: 5, window: 10)
    rig.run(settle(three) + [.sweep([90: 80, 210: 100]), .pause(true), .wait(6), .pause(false), .wait(8)])
    XCTAssertFalse(try XCTUnwrap(rig.held).peaks.contains { abs($0.column - 330) <= 2 }, "let go 14 s after it went")
  }

  /// Clear empties the list; the peaks come back as new rows.
  func testClearMidSession() throws {
    let rig = ScenarioRig(count: 5)
    rig.run(settle(three) + [.clear] + settle(three))
    XCTAssertEqual(rig.signalRows.count, 3)
  }

  /// Labels and Box share one hold; None and tinySA Markers turn it off, and back on it starts over.
  func testModeSwitches() throws {
    let rig = ScenarioRig(count: 5)
    rig.run(settle(three) + [.mode(.box), .sweep(three)])
    XCTAssertEqual(rig.signalRows.count, 3, "Box keeps what Labels held")
    rig.run([.mode(.none), .wait(3), .mode(.labels)] + settle(three))
    rig.run([.mode(.markers), .wait(3), .mode(.box)] + settle(three))
    XCTAssertEqual(rig.held?.peaks.count, 3)
  }

  /// A recording with nothing changed meanwhile ends holding the window's peaks.
  func testARecordingMatchesTheWindow() throws {
    let rig = ScenarioRig(count: 5)
    rig.run(settle(three) + [.record(true)] + settle(three.merging([170: 90]) { a, _ in a }, 5) + [.record(false)])
  }

  // MARK: Random

  /// Every step mixed, from fixed seeds: each run's steps say how to replay it.
  func testRandomSequences() {
    let env = ProcessInfo.processInfo.environment
    let seeds = env["SCENARIO_SEEDS"].map { $0.split(separator: ",").compactMap { UInt64($0) } } ?? [1, 2, 3, 5]
    let length = env["SCENARIO_STEPS"].flatMap(Int.init) ?? 60
    defer { PeakHold.flatLine = false }
    for seed in seeds {
      // Odd seeds with Settings › Peaks › Line at peak minimum on, even ones with it off, the default.
      PeakHold.flatLine = seed % 2 == 1
      let rig = ScenarioRig(count: 10, window: 60)
      rig.checksPictures = env["SCENARIO_PICTURES"] != nil
      let fail = rig.fail
      rig.fail = { fail("seed \(seed) (line at peak minimum \(seed % 2 == 1 ? "on" : "off")): \($0)") }
      var random = SplitMix64(seed: seed)
      rig.run(Self.randomSteps(length, using: &random))
    }
  }

  /// `length` steps, mostly sweeps, the rest every other kind.
  static func randomSteps(_ length: Int, using random: inout SplitMix64) -> [Step] {
    var signals: [Int: Int] = [:]
    var out: [Step] = []
    var cover = ScenarioRig.Cover.none
    for _ in 0..<length {
      let roll = Int.random(in: 0..<100, using: &random)
      switch roll {
      case 0..<55:
        // Signals come and go: one changes a sweep, now and then.
        if Bool.random(using: &random) {
          let slot = ScenarioRig.slots.randomElement(using: &random)!
          if signals[slot] != nil, Int.random(in: 0..<3, using: &random) == 0 {
            signals[slot] = nil
          } else {
            signals[slot] = Int.random(in: 50...150, using: &random)
          }
        }
        out.append(.sweep(signals))
      case 55..<60: out.append(.wait(Double([2, 5, 12, 31, 65].randomElement(using: &random)!)))
      case 60..<70:
        // A menu or keypad opens for a few sweeps and closes; a span now and then.
        let kinds: [ScenarioRig.Cover] = [.menu, .menu, .keypad, .otherSpan]
        cover = cover == .none ? kinds.randomElement(using: &random)! : .none
        out.append(.cover(cover))
      case 70..<75: out.append(.pause(Bool.random(using: &random)))
      case 75..<77: out.append(.clear)
      case 77..<83: out.append(.count([1, 3, 5, 10, 20].randomElement(using: &random)!))
      case 83..<88: out.append(.window([nil, 10, 30, 60, 300].randomElement(using: &random)!))
      case 88..<94: out.append(.mode(ScenarioRig.Mode.allCases.randomElement(using: &random)!))
      default: out.append(.record(Bool.random(using: &random)))
      }
    }
    return out
  }
}
