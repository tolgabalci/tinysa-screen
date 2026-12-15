import XCTest

@testable import TinySAKit

/// Peaks › Check for tinySA Spurs: each outcome of the attenuation step, and a whole check's commands and waits, its
/// attenuation put back exactly.
final class SpurCheckTests: XCTestCase {
  /// The floor at −80 dBm before the step, −70 after it.
  private func origin(_ before: [Double], _ after: [Double], step: Double = 10, clipped: Bool = false, caught: Bool = true)
    -> SpurCheck.Origin
  {
    SpurCheck.origin(
      before: before, after: after, floorBefore: -80, floorAfter: -80 + step, step: step, minimumHeight: 6,
      clipped: clipped, caughtEnough: caught)
  }

  func testEachOutcome() {
    XCTAssertEqual(origin([-30, -30.5], [-30.2, -29.8]), .real, "it kept its level")
    XCTAssertEqual(origin([-40, -40], [-30.5]), .spur, "it rose with the attenuation")
    XCTAssertEqual(origin([-30], [-40.5]), .made, "a second-order product fell by the step")
    XCTAssertEqual(origin([-30], [-49]), .made, "a third-order product fell by twice the step")
    XCTAssertEqual(origin([-5], [-1]), .compressed, "rose 4 dB of 10: compressing at the attenuation it had")
    XCTAssertEqual(origin([-30, -20], [-25]), .unclear, "its level changed by 10 dB before the step")
    XCTAssertEqual(origin([-30], [-30, -38]), .unclear, "and after it")
    XCTAssertEqual(origin([-30], [-25]), .compressed, "rose 5 dB of 10")
    XCTAssertEqual(origin([-30], [-35]), .unclear, "fell 5 dB: nowhere near an outcome")
    XCTAssertEqual(origin([-30], [-16]), .unclear, "rose 14 dB, more than the step")
    XCTAssertEqual(origin([-30], [-30], clipped: true), .unclear, "drawn at the graph's top: its level not known")
    XCTAssertEqual(origin([-30], [-30], caught: false), .notChecked, "caught too seldom")
    XCTAssertEqual(origin([], []), .notChecked)
    // Weak: within the step and Minimum height of the floor. A real one 8 dB over the floor reads the floor's power
    // added after the step (about −67.9 dBm); a spur rises 10 dB.
    XCTAssertEqual(origin([-72], [-67.9]), .real)
    XCTAssertEqual(origin([-72], [-62]), .unclear, "8 dB over the floor: the noise's own tops rise so too")
    XCTAssertEqual(origin([-70], [-60]), .spur, "the step over the floor: more than the noise's tops")
    XCTAssertEqual(origin([-72], [-65.5]), .unclear, "about as near both")
    // Bench, 2026-12-15 (800–900 MHz, 10 dB): tops of the noise 6 dB over its middle rose with it.
    XCTAssertEqual(
      SpurCheck.origin(
        before: [-66.3, -65.8, -66.7], after: [-55.8, -55.4, -55.4], floorBefore: -72, floorAfter: -62, step: 10,
        minimumHeight: 6),
      .unclear)
    // Gone after the step, never seen again: a product of the tinySA fell under the raised floor. A signal on air
    // strong enough to stand over the raised floor can't vanish.
    XCTAssertEqual(origin([-58], []), .made)
    // A weak signal on air sinks under the raised floor (−70) too: gone tells nothing (bench, 2026-12-15).
    XCTAssertEqual(origin([-66], []), .unclear, "a real one would stand only 4 dB over the raised floor")
    XCTAssertEqual(origin([-72], []), .unclear, "under the raised floor")
    XCTAssertEqual(
      SpurCheck.origin(
        before: [-58], after: [], floorBefore: -80, floorAfter: -70, step: 10, minimumHeight: 6, steadyBefore: false),
      .notChecked, "caught only now and then before, a hopper's channel: not come back, not compared")
    XCTAssertEqual(origin([-30], []), .unclear)
    // The step smaller near the attenuation's most: 6 dB.
    XCTAssertEqual(origin([-30], [-24], step: 6), .spur)
    XCTAssertEqual(origin([-30], [-30.4], step: 6), .real)
  }

  func testTheSweepsEachSignalNeedsAtItsCatchRate() {
    XCTAssertEqual(SpurCheck.sweeps(caught: 3, of: 3), 3, "caught every time: the fewest")
    XCTAssertEqual(SpurCheck.sweeps(caught: 1, of: 2), 5, "half the time: 95 % in 5")
    XCTAssertEqual(SpurCheck.sweeps(caught: 1, of: 5), 14)
    XCTAssertEqual(SpurCheck.sweeps(caught: 1, of: 10), 29, "more than 20: not checked")
    XCTAssertEqual(SpurCheck.sweeps(caught: 0, of: 10), Int.max)
  }

  func testItsRefusals() {
    var check = SpurCheck()
    let manual = InputSetting(attenuation: 0, auto: false)
    func refusal(_ result: Result<[String], SpurCheck.Refusal>) -> SpurCheck.Refusal? {
      if case .failure(let why) = result { return why }
      return nil
    }
    XCTAssertEqual(refusal(check.start(setting: manual, programAtWork: true, unit: .dBm, minimumHeight: 6, at: Date())), .programAtWork)
    XCTAssertEqual(
      refusal(check.start(setting: InputSetting(attenuation: 0, auto: false, lna: true), programAtWork: false, unit: .dBm, minimumHeight: 6, at: Date())),
      .lna)
    XCTAssertEqual(
      refusal(check.start(setting: InputSetting(attenuation: 31, auto: false), programAtWork: false, unit: .dBm, minimumHeight: 6, at: Date())),
      .attenuationTooHigh(31))
    XCTAssertEqual(
      refusal(check.start(setting: InputSetting(attenuation: 6.5, auto: false), programAtWork: false, unit: .dBm, minimumHeight: 6, at: Date())),
      .fractional(6.5))
    XCTAssertEqual(refusal(check.start(setting: nil, programAtWork: false, unit: .dBm, minimumHeight: 6, at: Date())), .notKnown)
    XCTAssertEqual(
      refusal(check.start(setting: manual, programAtWork: false, unit: LevelUnit(listed: "V"), minimumHeight: 6, at: Date())),
      .notDecibels("V"))
    XCTAssertEqual(
      SpurCheck.Refusal.attenuationTooHigh(31).message,
      "The attenuation is 31 dB, too close to its 31 dB most to raise it for the check. Lower it to 26 dB or less "
        + "(LEVEL › ATTENUATE).")
    XCTAssertFalse(check.running)
  }

  /// A whole check from AUTO at 6 dB: set by hand at 6 first, measured, raised to 16, measured, AUTO back on, each
  /// step waiting for the panel to show it and one more sweep. A signal on air, a spur and a compressed one.
  func testAWholeCheckPutsAUTOBack() throws {
    var check = SpurCheck()
    var setting = InputSetting(attenuation: 6, auto: true, externalGain: 0)
    var time = Date()
    let started = check.start(setting: setting, programAtWork: false, unit: .dBm, minimumHeight: 6, at: time)
    XCTAssertEqual(try started.get(), ["attenuate 7", "attenuate 6"], "AUTO at 6: another value first, then 6")
    XCTAssertTrue(check.running)
    var sent: [String] = []
    var report: SpurCheck.Report?
    var pending: InputSetting? = InputSetting(attenuation: 6, auto: false)
    func sweep() {
      time += 0.6
      // Displayed at the attenuation shown: 902.5 MHz on air, 910 MHz a spur rising with it, 920 MHz compressing.
      let a = setting.attenuation
      let tops = [
        InputWatch.Top(column: 31, frequency: 0, level: 30, clipped: true),  // the tinySA's own signal at 0 Hz
        InputWatch.Top(column: 50, frequency: 902_500_000, level: -30),
        InputWatch.Top(column: 200, frequency: 910_000_000, level: -50 + (a - 6)),
        InputWatch.Top(column: 350, frequency: 920_000_000, level: -6 + min(a - 6, 4)),
      ]
      let s = InputWatch.Sweep(
        time: time, tops: tops, floor: -80 + (a - 6), start: 0, stop: 928_000_000, perColumn: 57_778,
        setting: setting)
      let step = check.step(s)
      sent += step.commands
      if let r = step.report { report = r }
      // The tinySA takes each command, and the panel shows it from the next sweep.
      for command in step.commands {
        let words = command.split(separator: " ")
        if words[1] == "auto" { pending = InputSetting(attenuation: 0, auto: true) } else {
          pending = InputSetting(attenuation: Double(words[1])!, auto: false)
        }
      }
    }
    for _ in 0..<60 where report == nil {
      sweep()
      if let p = pending {
        setting = p
        pending = nil
      }
    }
    let found = try XCTUnwrap(report)
    XCTAssertEqual(sent, ["attenuate 16", "attenuate auto"])
    XCTAssertNil(found.failure)
    XCTAssertFalse(found.notRestored)
    XCTAssertEqual(found.lines.map(\.origin), [.spur, .real, .spur, .compressed])
    XCTAssertEqual(found.marks.map(\.frequency), [0, 902_500_000, 910_000_000, 920_000_000])
    XCTAssertEqual(found.marks.first?.attenuation, 6)
    XCTAssertEqual(check.sweepsBefore, 3)
    XCTAssertEqual(check.sweepsAfter, 3)
    XCTAssertFalse(check.running)
    XCTAssertEqual(
      found.summary,
      "2 of 4 signals compared are made by the tinySA, and their rows are struck through in the side list. 2 signals "
        + "are on air. 1 signal compresses the tinySA. Add attenuation (LEVEL › ATTENUATE).")
    // A mark is its signal's row within Minimum height of its level.
    let spur = found.marks[2]
    XCTAssertTrue(spur.matches(frequency: 910_050_000, level: -48, minimumHeight: 6))
    XCTAssertFalse(spur.matches(frequency: 910_500_000, level: -50, minimumHeight: 6), "the next channel over")
    XCTAssertFalse(spur.matches(frequency: 910_000_000, level: -30, minimumHeight: 6), "a strong signal on its frequency")
  }

  /// From 0 dB by hand: raised to 10, back to 0 straight (by hand at 10, `attenuate 0` acts). A floor that doesn't
  /// rise says the attenuator didn't act, and nothing is marked.
  func testAFloorThatDoesntRiseMarksNothing() throws {
    var check = SpurCheck()
    var setting = InputSetting(attenuation: 0, auto: false)
    var time = Date()
    XCTAssertEqual(try check.start(setting: setting, programAtWork: false, unit: .dBm, minimumHeight: 6, at: time).get(), [])
    var sent: [String] = []
    var report: SpurCheck.Report?
    for _ in 0..<40 where report == nil {
      time += 0.6
      let s = InputWatch.Sweep(
        time: time, tops: [InputWatch.Top(column: 100, frequency: 915_000_000, level: -40)], floor: -80,
        start: 902_000_000, stop: 928_000_000, perColumn: 57_778, setting: setting)
      let step = check.step(s)
      sent += step.commands
      report = step.report
      if let last = step.commands.last {
        setting = InputSetting(attenuation: Double(last.split(separator: " ")[1])!, auto: false)
      }
    }
    XCTAssertEqual(sent, ["attenuate 10", "attenuate 0"])
    let found = try XCTUnwrap(report)
    XCTAssertTrue(found.marks.isEmpty)
    XCTAssertTrue(try XCTUnwrap(found.failure).hasPrefix("The noise floor didn't rise with the attenuation"))
  }

  /// Another span while it measures: the attenuation put back once, and the check over once the panel shows it, the new
  /// span and all. It sent the commands again every sweep and never ended (1.8.0).
  func testASpanChangeEndsInOneRestore() throws {
    var check = SpurCheck()
    var setting = InputSetting(attenuation: 0, auto: false)
    var time = Date()
    _ = check.start(setting: setting, programAtWork: false, unit: .dBm, minimumHeight: 6, at: time)
    var sent: [String] = []
    var report: SpurCheck.Report?
    for n in 0..<30 where report == nil {
      time += 0.6
      // A band chosen on the fifth sweep, as the raise to 10 dB shows.
      let (start, stop): (Int64, Int64) = n < 4 ? (902_000_000, 928_000_000) : (2_400_000_000, 2_500_000_000)
      let step = check.step(
        InputWatch.Sweep(time: time, tops: [], floor: -80 + setting.attenuation, start: start, stop: stop,
          perColumn: 57_778, setting: setting))
      sent += step.commands
      report = step.report
      if let last = step.commands.last {
        setting = InputSetting(attenuation: Double(last.split(separator: " ")[1])!, auto: false)
      }
    }
    XCTAssertEqual(sent, ["attenuate 10", "attenuate 0"])
    XCTAssertEqual(try XCTUnwrap(report).failure, "The span changed during the attenuation check, so it compared nothing.")
    XCTAssertFalse(check.running)
  }

  /// AUTO at a half decibel: set by hand at the whole decibel first, and raised from there to a level the panel can
  /// show (21.5 dB raised to 31.5 was sent as 31, never shown).
  func testAHalfDecibelOnAUTOStepsFromTheWholeOne() throws {
    var check = SpurCheck()
    let auto = InputSetting(attenuation: 21.5, auto: true)
    var time = Date()
    XCTAssertEqual(
      try check.start(setting: auto, programAtWork: false, unit: .dBm, minimumHeight: 6, at: time).get(),
      ["attenuate 23", "attenuate 22"])
    XCTAssertEqual(check.step, 9)
    var setting = InputSetting(attenuation: 22, auto: false)
    var sent: [String] = []
    for _ in 0..<8 {
      time += 0.6
      let step = check.step(
        InputWatch.Sweep(time: time, tops: [], floor: -80, start: 0, stop: 1, perColumn: 1, setting: setting))
      sent += step.commands
      if let last = step.commands.last { setting = InputSetting(attenuation: Double(last.split(separator: " ")[1])!, auto: false) }
    }
    XCTAssertEqual(sent.first, "attenuate 31")
    XCTAssertEqual(check.phase, .measuringAfter, "31 dB shown")
  }

  /// The level it starts from, and puts back: the tinySA's read-back over a panel that lags, and the attenuation hold's
  /// level by hand while the panel still shows AUTO.
  func testItStartsFromTheLevelTheTinySARead() {
    let panel = InputSetting(attenuation: 4, auto: false, externalGain: -20)
    XCTAssertEqual(SpurCheck.setting(panel: panel, readBack: 14, held: nil), InputSetting(attenuation: 14, auto: false, externalGain: -20))
    let auto = InputSetting(attenuation: 0, auto: true)
    XCTAssertEqual(SpurCheck.setting(panel: auto, readBack: 14, held: 14), InputSetting(attenuation: 14, auto: false))
    XCTAssertEqual(SpurCheck.setting(panel: auto, readBack: nil, held: 14), InputSetting(attenuation: 14, auto: false))
    XCTAssertEqual(SpurCheck.setting(panel: auto, readBack: nil, held: nil), auto)
    XCTAssertNil(SpurCheck.setting(panel: nil, readBack: 14, held: nil), "the LNA and AUTO aren't known without the panel")
  }

  /// A raise the panel never shows: given up after its patience, the attenuation put back all the same.
  func testARaiseThatNeverShowsPutsItBack() throws {
    var check = SpurCheck()
    let setting = InputSetting(attenuation: 0, auto: false)
    var time = Date()
    _ = check.start(setting: setting, programAtWork: false, unit: .dBm, minimumHeight: 6, at: time)
    var sent: [String] = []
    var report: SpurCheck.Report?
    for _ in 0..<60 where report == nil {
      time += 0.6
      let step = check.step(
        InputWatch.Sweep(time: time, tops: [], floor: -80, start: 0, stop: 1, perColumn: 1, setting: setting))
      sent += step.commands
      report = step.report
    }
    XCTAssertEqual(sent, ["attenuate 10", "attenuate 0"])
    XCTAssertEqual(try XCTUnwrap(report).failure, "The tinySA didn't show the attenuation the check set, so it compared nothing.")
    // Cancelled while it runs: the commands that put it back.
    var cancelled = SpurCheck()
    _ = cancelled.start(setting: InputSetting(attenuation: 3, auto: true), programAtWork: false, unit: .dBm, minimumHeight: 6, at: time)
    XCTAssertEqual(cancelled.cancel(), ["attenuate auto"])
    XCTAssertFalse(cancelled.running)
  }

  /// The note says what the check could compare, and counts what it couldn't: a hopping reader's channels come and go
  /// between the two halves (on a tinySA Ultra+ with an RFID reader, "0 on air" read as if the reader wasn't there).
  func testTheNoteCountsWhatItCouldntCompare() {
    func report(_ origins: [SpurCheck.Origin], notRestored: Bool = false) -> String {
      SpurCheck.Report(
        lines: origins.enumerated().map {
          var line = SpurCheck.Line(column: $0.offset, frequency: Int64($0.offset))
          line.origin = $0.element
          return line
        }, marks: [], failure: nil, notRestored: notRestored, step: 10
      ).summary
    }
    XCTAssertEqual(report([]), "The attenuation check found no signals to compare.")
    XCTAssertEqual(
      report(Array(repeating: .notChecked, count: 6)),
      "No signal stayed long enough to compare. 6 signals came and went too fast to compare.")
    XCTAssertEqual(
      report([.notChecked, .unclear]),
      "No signal stayed long enough to compare. 1 signal came and went too fast to compare. 1 signal changed level "
        + "too much to tell.")
    XCTAssertEqual(
      report([.real, .notChecked, .notChecked]),
      "No signal is made by the tinySA. 1 signal is on air. 2 signals came and went too fast to compare.")
    XCTAssertEqual(
      report([.spur, .real, .real]),
      "1 of 3 signals compared is made by the tinySA, and its row is struck through in the side list. 2 signals are "
        + "on air.")
    XCTAssertEqual(
      report([.made], notRestored: true),
      "The 1 signal compared is made by the tinySA, and its row is struck through in the side list. Check the "
        + "attenuation on the tinySA (LEVEL › ATTENUATE).")
    func struck(_ origins: [SpurCheck.Origin], _ rows: Int) -> String {
      SpurCheck.Report(
        lines: origins.enumerated().map {
          var line = SpurCheck.Line(column: $0.offset, frequency: Int64($0.offset))
          line.origin = $0.element
          return line
        }, marks: [], failure: nil, step: 10
      ).summary(struck: rows)
    }
    XCTAssertEqual(
      struck([.spur, .made], 0),
      "All 2 signals compared are made by the tinySA. None of them has a row in the side list.",
      "what it says and what the list shows agree")
    XCTAssertEqual(
      struck([.spur, .made, .real], 1),
      "2 of 3 signals compared are made by the tinySA. 1 of them has a row in the side list, struck through. 1 signal "
        + "is on air.")
    XCTAssertEqual(struck([.made], 0), "The 1 signal compared is made by the tinySA. It has no row in the side list.")
    XCTAssertEqual(struck([.made, .made], 2), report([.made, .made]))
    XCTAssertEqual(
      report([.spur, .made, .notChecked]),
      "All 2 signals compared are made by the tinySA, and their rows are struck through in the side list. 1 signal "
        + "came and went too fast to compare.")
  }

  /// A row near several of the check's signals takes its own, the nearest, not the last (bench, 2026-12-15: a made
  /// signal's row showed another's "Not clear"); findings stay with the rows that were there for them.
  func testEachRowTakesItsOwnFinding() {
    func mark(_ mhz: Double, _ level: Double, _ origin: SpurCheck.Origin) -> SpurCheck.Mark {
      SpurCheck.Mark(
        frequency: Int64(mhz * 1e6), near: 700_000, level: level, origin: origin, at: Date(timeIntervalSince1970: 0),
        attenuation: 0)
    }
    let marks = [mark(880.0, -60, .made), mark(880.4, -61, .unclear), mark(880.9, -60, .notChecked)]
    XCTAssertEqual(SpurCheck.Mark.best(marks, frequency: 880_050_000, level: -60, minimumHeight: 6)?.origin, .made)
    XCTAssertEqual(SpurCheck.Mark.best(marks, frequency: 880_450_000, level: -60, minimumHeight: 6)?.origin, .unclear)
    XCTAssertNil(SpurCheck.Mark.best(marks, frequency: 882_000_000, level: -60, minimumHeight: 6))
    XCTAssertNil(SpurCheck.Mark.best(marks, frequency: 880_000_000, level: -40, minimumHeight: 6), "20 dB off")

    var findings = SpurCheck.Findings()
    let t0 = Date(timeIntervalSince1970: 1000)
    findings.add(marks, span: 800_000_000...900_000_000)
    XCTAssertEqual(findings.mark(frequency: 880_000_000, level: -60, came: t0, minimumHeight: 6)?.origin, .made)
    XCTAssertTrue(findings.covers(frequency: 850_000_000, came: t0))
    XCTAssertFalse(findings.covers(frequency: 910_000_000, came: t0), "another span's row: no word on it")
    findings.leave(at: t0.addingTimeInterval(60))
    XCTAssertEqual(
      findings.mark(frequency: 880_000_000, level: -60, came: t0, minimumHeight: 6)?.origin, .made,
      "kept by the row that was there, after another span")
    XCTAssertNil(
      findings.mark(frequency: 880_000_000, level: -60, came: t0.addingTimeInterval(120), minimumHeight: 6),
      "a row that came back later is a signal the check didn't see")
    XCTAssertFalse(findings.covers(frequency: 850_000_000, came: t0.addingTimeInterval(120)))
    findings.add([mark(910.0, -50, .real)], span: 902_000_000...928_000_000)
    XCTAssertEqual(findings.checks.count, 2, "another span's check keeps the first")
    findings.add([mark(870.0, -50, .real)], span: 860_000_000...890_000_000)
    XCTAssertEqual(findings.checks.count, 2, "a check over the same frequencies replaces it")
    XCTAssertNil(findings.mark(frequency: 880_000_000, level: -60, came: t0, minimumHeight: 6))
    findings.clear()
    XCTAssertTrue(findings.isEmpty)
  }
}
