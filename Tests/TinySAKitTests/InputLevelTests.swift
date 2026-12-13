import XCTest

@testable import TinySAKit

/// The level at the tinySA's mixer, the compression warnings' states and their hysteresis, and the episodes over the
/// input's limit, from the tinySA Ultra's and Ultra+'s specification.
final class InputLevelTests: XCTestCase {
  func testTheLevelAtTheMixerTakesTheExternalGainAndTheAttenuation() {
    // Behind a 20 dB pad, External gain −20 dB: levels read as at the antenna, 20 dB more than at the input.
    let padded = InputSetting(attenuation: 0, auto: false, externalGain: -20)
    XCTAssertEqual(padded.input(-1), -21)
    XCTAssertEqual(padded.mixer(-1), -21)
    XCTAssertEqual(padded.mixer(8), -12)
    // With no pad, and 10 dB of attenuation.
    let attenuated = InputSetting(attenuation: 10, auto: true, externalGain: 0)
    XCTAssertEqual(attenuated.input(-5), -5)
    XCTAssertEqual(attenuated.mixer(-5), -15)
    // An External gain not known counts as 0 dB.
    let unknown = InputSetting(attenuation: 0, auto: false, externalGain: nil)
    XCTAssertEqual(unknown.mixer(-3), -3)
  }

  func testTheLimitsFromTheSpecification() {
    XCTAssertEqual(InputLimits.nearCompression(lna: false), -11)
    XCTAssertEqual(InputLimits.compressing(lna: false), -1)
    XCTAssertEqual(InputLimits.nearCompression(lna: true), -35, "the firmware's LNA target plus the margin")
    XCTAssertEqual(InputLimits.inputLimit(attenuation: 0), 6)
    XCTAssertEqual(InputLimits.inputLimit(attenuation: 10), 16)
    XCTAssertEqual(InputLimits.inputLimit(attenuation: 30), 20, "the short-term peak at 30 dB is the most")
    XCTAssertEqual(try XCTUnwrap(InputLimits.powerSum([-14, -14])), -10.99, accuracy: 0.01)
    XCTAssertNil(InputLimits.powerSum([]))
    // Attenuation that keeps a signal under near compression, by the hysteresis, or by nothing.
    XCTAssertEqual(InputLimits.attenuation(for: 8), 22)
    XCTAssertEqual(InputLimits.attenuation(for: 8, under: 0), 19)
    XCTAssertEqual(InputLimits.attenuation(for: -30), 0)
    XCTAssertEqual(InputLimits.settable(for: 30), 31)
  }

  func testEachStateClearsThreeDecibelsUnderWhereItStarted() {
    var flag = InputFlag()
    XCTAssertNil(flag.step(mixer: -12, lna: false))
    XCTAssertEqual(flag.step(mixer: -11, lna: false), .near)
    XCTAssertEqual(flag.step(mixer: -13.9, lna: false), .near, "within 3 dB of −11")
    XCTAssertNil(flag.step(mixer: -14.1, lna: false))
    XCTAssertNil(flag.step(mixer: -13, lna: false), "not entered again under −11")
    XCTAssertEqual(flag.step(mixer: -1, lna: false), .compressing)
    XCTAssertEqual(flag.step(mixer: -3.9, lna: false), .compressing, "within 3 dB of −1")
    XCTAssertEqual(flag.step(mixer: -4.1, lna: false), .near)
    XCTAssertEqual(flag.step(mixer: -13, lna: false), .near)
    XCTAssertNil(flag.step(mixer: -20, lna: false))
    // A level drawn at the graph's top line may be higher: it doesn't end a state.
    XCTAssertEqual(flag.step(mixer: 0, lna: false), .compressing)
    XCTAssertEqual(flag.step(mixer: -20, clipped: true, lna: false), .compressing)
    XCTAssertNil(flag.step(mixer: -20, lna: false))
    // Compression the attenuation check measured, whatever the level.
    XCTAssertEqual(flag.step(mixer: -30, lna: false, measured: true), .compressing)
    // With the LNA on, the estimate.
    var lna = InputFlag()
    XCTAssertEqual(lna.step(mixer: -35, lna: true), .near)
    XCTAssertEqual(lna.step(mixer: -25, lna: true), .compressing)
  }

  func testCompressionGoesByThePowerOfTheSweepsTopsTogether() {
    let setting = InputSetting(attenuation: 0, auto: false, externalGain: 0)
    func sweep(_ levels: [Double]) -> InputWatch.Sweep {
      InputWatch.Sweep(
        time: Date(), tops: levels.enumerated().map {
          InputWatch.Top(column: 100 + 50 * $0, frequency: 905_000_000 + 3_000_000 * Int64($0), level: $1)
        },
        floor: -80, start: 902_000_000, stop: 928_000_000, perColumn: 57_778, setting: setting)
    }
    // Two signals at −14 dBm in one sweep make −11 dBm at the mixer: near compression.
    var flag = InputFlag()
    XCTAssertEqual(flag.step(mixer: sweep([-14, -14]).mixer?.level, lna: false), .near)
    // A hopper, one channel at −14 dBm a sweep: never summed across sweeps.
    var hopper = InputFlag()
    for _ in 0..<5 { XCTAssertNil(hopper.step(mixer: sweep([-14]).mixer?.level, lna: false)) }
    // At 10 dB attenuation and 30 dB: the same levels shown are 10 and 30 dB under at the mixer.
    var at10 = setting
    at10.attenuation = 10
    var s = sweep([-1])
    s.setting = at10
    XCTAssertEqual(s.mixer?.level, -11)
    // Behind a 20 dB pad, −1 dBm shown is −21 dBm at the mixer: nothing.
    s.setting = InputSetting(attenuation: 0, auto: false, externalGain: -20)
    var padded = InputFlag()
    XCTAssertNil(padded.step(mixer: s.mixer?.level, lna: false))
  }

  func testTheTinySAsOwnSignalAt0HzIsNoInputSignal() {
    // A span from 0 Hz: the LO leaking through at 0 Hz, about +30 dBm and drawn at the top, isn't at the input.
    let setting = InputSetting(attenuation: 0, auto: false, externalGain: 0)
    let sweep = InputWatch.Sweep(
      time: Date(),
      tops: [
        InputWatch.Top(column: 30, frequency: 0, level: 30, clipped: true),
        InputWatch.Top(column: 200, frequency: 300_000_000, level: -40),
      ],
      floor: -80, start: 0, stop: 800_000_000, perColumn: 1_777_778, setting: setting)
    XCTAssertTrue(sweep.zeroSpur(sweep.tops[0]))
    XCTAssertFalse(sweep.zeroSpur(sweep.tops[1]))
    XCTAssertEqual(sweep.mixer?.level, -40)
    XCTAssertEqual(sweep.mixer?.clipped, false)
    XCTAssertEqual(sweep.strongestInput, -40)
    var flags = InputFlags()
    XCTAssertNil(flags.sweep(sweep, rows: [], near: 9))
    XCTAssertNil(flags.worst)
  }

  func testTheMessageOverTheLimitIsShownOnceAnEpisode() throws {
    let start = Date()
    let bare = InputSetting(attenuation: 0, auto: false, externalGain: 0)
    var over = OverLimit()
    let message = try XCTUnwrap(over.step(input: 8, compressing: false, setting: bare, at: start))
    XCTAssertEqual(
      message.title, "A signal at +8 dBm is over the tinySA's +6 dBm input limit at 0 dB attenuation")
    XCTAssertEqual(message.advice, "Add attenuation or an external attenuator.")
    XCTAssertEqual(message.button, "Set 20 dB Attenuation")
    XCTAssertNil(over.step(input: 9, compressing: false, setting: bare, at: start + 1), "once an episode")
    XCTAssertNil(over.step(input: -20, compressing: false, setting: bare, at: start + 5))
    XCTAssertNil(over.step(input: 8, compressing: false, setting: bare, at: start + 9), "under for less than 10 s")
    XCTAssertNil(over.step(input: -20, compressing: false, setting: bare, at: start + 15))
    XCTAssertNil(over.step(input: -20, compressing: false, setting: bare, at: start + 19.5))
    XCTAssertNotNil(over.step(input: 7, compressing: false, setting: bare, at: start + 20), "a new episode")
    // Compressing at 0 dB counts as over: a compressed level reads low.
    var compressed = OverLimit()
    XCTAssertNotNil(compressed.step(input: 2, compressing: true, setting: bare, at: start))
    // At 10 dB the limit is +16 dBm.
    var attenuated = OverLimit()
    let at10 = InputSetting(attenuation: 10, auto: false, externalGain: 0)
    XCTAssertNil(attenuated.step(input: 8, compressing: true, setting: at10, at: start))
    XCTAssertEqual(attenuated.step(input: 17, compressing: false, setting: at10, at: start)?.limit, 16)
    // A stronger signal: more than 20 dB, and an external attenuator when 31 dB isn't enough.
    var strong = OverLimit()
    XCTAssertEqual(strong.step(input: 15, compressing: false, setting: bare, at: start)?.button, "Set 26 dB Attenuation")
    var stronger = OverLimit()
    let most = try XCTUnwrap(stronger.step(input: 25, compressing: false, setting: bare, at: start))
    XCTAssertEqual(most.button, "Set 31 dB Attenuation")
    XCTAssertEqual(most.advice, "Add an external attenuator. The tinySA's own attenuation isn't enough for it.")
    // External gain not known: said so.
    var unknown = OverLimit()
    let said = try XCTUnwrap(
      unknown.step(input: 8, compressing: false, setting: InputSetting(attenuation: 0, auto: false, externalGain: nil), at: start))
    XCTAssertTrue(said.advice.hasSuffix("The External gain isn't known, so it's taken as 0 dB."), said.advice)
  }

  func testTheSideListsRowsCarryTheWarningOfTheSignalsThatMakeIt() {
    let setting = InputSetting(attenuation: 0, auto: false, externalGain: 0)
    func entry(_ id: Int, column: Int) -> PeakLog.Entry {
      PeakLog.Entry(
        id: id, number: id + 1, column: column, time: Date(), frequency: 0, megahertz: "", level: 0, dBm: "",
        held: true)
    }
    let rows = [entry(0, column: 100), entry(1, column: 200), entry(2, column: 300)]
    func sweep(_ tops: [(Int, Double)], at time: Date = Date()) -> InputWatch.Sweep {
      InputWatch.Sweep(
        time: time, tops: tops.map { InputWatch.Top(column: $0.0, frequency: Int64($0.0), level: $0.1) }, floor: -80,
        start: 0, stop: 450, perColumn: 1, setting: setting)
    }
    var flags = InputFlags()
    // A signal at −5 dBm and one at −40: only the strong one brings a share of the power.
    _ = flags.sweep(sweep([(101, -5), (299, -40)]), rows: rows, near: 9)
    XCTAssertEqual(flags.rows, [0: .near])
    XCTAssertEqual(flags.worst, .near)
    // It comes up to compression, at 0 dB attenuation: over the limit too (a compressed level reads low). The other
    // row's signal joins it, at a third of the power.
    let start = Date()
    let message = flags.sweep(sweep([(101, 0), (200, -5)], at: start), rows: rows, near: 9)
    XCTAssertEqual(message?.input, 0)
    XCTAssertEqual(flags.rows, [0: .compressing, 1: .compressing])
    XCTAssertEqual(flags.worst, .overLimit)
    // Gone from one sweep (a hopper between channels): the rows keep their warning, as high as the input's.
    _ = flags.sweep(sweep([(299, -9)], at: start + 1), rows: rows, near: 9)
    XCTAssertEqual(flags.rows, [0: .near, 1: .near, 2: .near])
    // Attenuation added: the input's state clears, and every row with it; the episode over the limit ends 10 s on.
    var attenuated = sweep([(101, 0), (200, -5)], at: start + 2)
    attenuated.setting?.attenuation = 20
    XCTAssertNil(flags.sweep(attenuated, rows: rows, near: 9))
    XCTAssertEqual(flags.rows, [:])
    XCTAssertEqual(flags.worst, .overLimit)
    attenuated.time = start + 12
    _ = flags.sweep(attenuated, rows: rows, near: 9)
    XCTAssertNil(flags.worst)
    // Over the limit again: the message, once more.
    XCTAssertEqual(flags.sweep(sweep([(101, 8)], at: start + 13), rows: rows, near: 9)?.input, 8)
    XCTAssertEqual(flags.worst, .overLimit)
    XCTAssertEqual(flags.rows, [0: .compressing])
    // The attenuation check measured row 2's signal compressing at 0 dB: compressing while the attenuation stays.
    var measured = InputFlags()
    measured.compressed(at: 300, near: 5, attenuation: 0)
    _ = measured.sweep(sweep([(300, -30)]), rows: rows, near: 9)
    XCTAssertEqual(measured.flag.state, .compressing)
    _ = measured.sweep(attenuated, rows: rows, near: 9)
    XCTAssertTrue(measured.measured.isEmpty, "more attenuation since")
  }

  func testThePanelsLinesAsRead() throws {
    func read(_ texts: [String], manual: Bool? = true) -> InputSetting? {
      InputSetting.panel(from: texts.enumerated().map { (top: 50 + 9 * $0, text: $1) }, manual: manual)
    }
    // The External gain is the set-up's to read (`SetupKeeper`): the panel's setting leaves it unknown.
    XCTAssertEqual(
      read(["10/", "Atten:", "0dB", "Spur:", "AUTO", "Gain:", "-20.0dB"]),
      InputSetting(attenuation: 0, auto: false, externalGain: nil))
    XCTAssertEqual(read(["Atten:", "6dB"], manual: false), InputSetting(attenuation: 6, auto: true, externalGain: nil))
    XCTAssertEqual(read(["Atten: 12.5dB", "LNA:ON"]), InputSetting(attenuation: 12.5, auto: false, externalGain: nil, lna: true))
    XCTAssertNil(read(["Atten:", "0dB"], manual: nil), "its colour not told")
    XCTAssertNil(read(["Spur:", "AUTO"]))
  }

  func testTheSettingOnTheRecordedScreens() throws {
    // Firmware v1.4-333: by hand at 0 dB, AUTO at 6 dB (red), AUTO at 0 dB (white).
    XCTAssertEqual(
      InputSetting.read(on: try Fixture.screen("screen-915-burst.png")),
      InputSetting(attenuation: 0, auto: false, externalGain: nil))
    XCTAssertEqual(
      InputSetting.read(on: try Fixture.screen("screen-ref-manual.png")),
      InputSetting(attenuation: 6, auto: true, externalGain: nil), "AUTO at 6 dB, red")
    XCTAssertEqual(
      InputSetting.read(on: try Fixture.screen("screen-measure-off.png")),
      InputSetting(attenuation: 0, auto: true, externalGain: nil), "AUTO at 0 dB, white")
  }

  /// The trace moving in the graph's first column (OFFSETX, 30) leaves the panel's print as it is, so the panel isn't
  /// read again; a change in the panel reads it again.
  func testATraceThatMovesUnderAStillPanelDoesntReadItAgain() throws {
    let screen = try Fixture.screen("screen-915-burst.png")
    var moved = screen
    let yellow = moved.pixels[0]  // any colour other than what's there
    for y in 0..<282 { moved.pixels[y * moved.width + 30] = moved.pixels[y * moved.width + 30] == yellow ? 0 : yellow }
    XCTAssertEqual(InputSetting.panelPrint(moved), InputSetting.panelPrint(screen), "the graph's first column")
    var panel = screen
    panel.pixels[100 * panel.width + 10] ^= 0x00FF_FFFF
    XCTAssertNotEqual(InputSetting.panelPrint(panel), InputSetting.panelPrint(screen), "a pixel of the panel")
    let watch = InputWatch()
    watch.seen(screen, at: Date())
    let until = Date() + 60
    while watch.setting == nil, Date() < until { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertEqual(watch.panelReadCount, 1)
    for k in 0..<5 { watch.seen(k % 2 == 0 ? moved : screen, at: Date()) }
    XCTAssertEqual(watch.panelReadCount, 1, "the trace moved, the panel didn't")
  }

  /// The External gain comes from the set-up (`ext_gain`, read by `SetupKeeper`), the one source: unknown without it.
  func testTheExternalGainComesFromTheSetUp() throws {
    let keeper = SetupKeeper(session: Session())
    var state = AnalyzerSetup.State()
    state.externalGain = -20
    keeper.know(state, stale: false)
    XCTAssertEqual(keeper.externalGain, -20)
    let watch = InputWatch()
    watch.seen(try Fixture.screen("screen-915-burst.png"), at: Date())
    let until = Date() + 60
    while watch.setting == nil, Date() < until { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertEqual(watch.setting?.externalGain, nil, "no set-up: not known, taken as 0 dB")
    XCTAssertEqual(watch.setting?.gain, 0)
    watch.externalGain = keeper
    XCTAssertEqual(watch.setting, InputSetting(attenuation: 0, auto: false, externalGain: -20))
  }

  /// Levels in the tinySA's unit are taken to dBm before any sum: dBµV less 107, dBmV less 47. In a unit not known, or
  /// not decibels (V, W), nothing is judged. And a level at the input no real signal could have (over +30 dBm) is a
  /// misread: no warning, no message, no attenuation offered (a reading of 101.7 dBµV once came out as +81.7 dBm).
  func testLevelsInOtherUnitsAreTakenToDBm() throws {
    let padded = InputSetting(attenuation: 0, auto: false, externalGain: -20)
    let rows = [
      PeakLog.Entry(
        id: 0, number: 1, column: 200, time: Date(), frequency: 915_000_000, megahertz: "", level: 0, dBm: "",
        held: true)
    ]
    func sweep(_ level: Double, unit: LevelUnit?, setting: InputSetting = padded) -> InputWatch.Sweep {
      var sweep = InputWatch.Sweep(
        time: Date(), tops: [InputWatch.Top(column: 200, frequency: 915_000_000, level: level)], floor: level - 60,
        start: 902_000_000, stop: 928_000_000, perColumn: 57_778, setting: setting)
      sweep.unitOffset = unit?.offset
      return sweep
    }
    let dBuV = LevelUnit("dBµV")
    let dBmV = LevelUnit("dBmV")
    // 101.7 dBµV is −5.3 dBm shown, −25.3 dBm at the input behind the pad: nothing to warn of.
    let microvolts = sweep(101.7, unit: dBuV)
    XCTAssertEqual(try XCTUnwrap(microvolts.strongestInput), -25.29, accuracy: 0.01)
    XCTAssertEqual(try XCTUnwrap(microvolts.mixer?.level), -25.29, accuracy: 0.01)
    var flags = InputFlags()
    XCTAssertNil(flags.sweep(microvolts, rows: rows, near: 9))
    XCTAssertNil(flags.worst)
    XCTAssertEqual(flags.rows, [:])
    // 41.7 dBmV: −5.3 dBm too.
    XCTAssertEqual(try XCTUnwrap(sweep(41.7, unit: dBmV).strongestInput), -25.29, accuracy: 0.01)
    // Unpadded, 113 dBµV is +6 dBm at the input: over the limit at 0 dB, in dBm.
    var bare = InputFlags()
    let message = try XCTUnwrap(bare.sweep(sweep(113, unit: dBuV, setting: InputSetting(attenuation: 0, auto: false)), rows: rows, near: 9))
    XCTAssertEqual(message.input, 6.01, accuracy: 0.01)
    // A unit not known, or not decibels: nothing judged, every warning off.
    for unit in [nil, LevelUnit("Vrms"), LevelUnit("W")] as [LevelUnit?] {
      var off = InputFlags()
      XCTAssertNil(off.sweep(sweep(101.7, unit: unit), rows: rows, near: 9), "\(String(describing: unit))")
      XCTAssertNil(off.worst)
      XCTAssertEqual(off.rows, [:])
      XCTAssertNil(sweep(101.7, unit: unit).mixer)
    }
    // dBµV taken for dBm (the unit not followed): +81.7 dBm at the input, a misread. No message, no warning.
    let misread = sweep(101.7, unit: .dBm)
    XCTAssertFalse(misread.plausible)
    var guarded = InputFlags()
    XCTAssertNil(guarded.sweep(misread, rows: rows, near: 9))
    XCTAssertEqual(try XCTUnwrap(guarded.implausible), 81.7, accuracy: 0.01)
    XCTAssertNil(guarded.worst)
    XCTAssertEqual(guarded.rows, [:])
    var over = OverLimit()
    XCTAssertNil(over.step(input: 81.7, compressing: true, setting: padded, at: Date()), "never an attenuation offered")
    // Nor does the attenuation hold act on it.
    let hold = AttenuationHold()
    hold.holdSeconds = { 60 }
    hold.mayAct = { true }
    let sent = LockedCommands()
    hold.send = { sent.add($0) }
    hold.seen(sweep(101.7, unit: .dBm, setting: InputSetting(attenuation: 0, auto: true, externalGain: -20)))
    hold.seen(sweep(101.7, unit: nil, setting: InputSetting(attenuation: 0, auto: true, externalGain: -20)))
    XCTAssertEqual(sent.all, [])
    hold.seen(sweep(101.7, unit: dBuV, setting: InputSetting(attenuation: 0, auto: true, externalGain: -20)))
    XCTAssertEqual(sent.all, [["attenuate 1", "attenuate 0"]], "in dBµV, read right: AUTO taken over at 0 dB")
  }

  /// "4dB" in the panel's small font is read as "ЧdB", at both sizes (made from the tinySA Ultra+'s own 4 in the panel's
  /// version line, drawn where "0dB" was): read as 4 dB. A panel that can't be read at all is read again a second later,
  /// not left until the panel changes. And the tinySA's own read back of its attenuation stands until the panel says
  /// otherwise.
  func testA4dBPanelIsReadAndAFailedReadIsTriedAgain() throws {
    let base = try Fixture.screen("screen-915-burst.png")
    let green = base.pixels[71 * base.width + 12]  // the "0"'s left stroke
    let black = base.pixels[67 * base.width + 5]
    var four = base
    for dy in 0..<7 {
      for dx in 0..<4 {
        let (r, g, b) = Snapshot.rgb(base.pixels[(216 + dy) * base.width + 8 + dx])  // the 4 of "1.4252"
        four.pixels[(68 + dy) * four.width + 12 + dx] = Int(r) + Int(g) + Int(b) > 200 ? green : black
      }
    }
    XCTAssertEqual(InputSetting.read(on: four), InputSetting(attenuation: 4, auto: false, externalGain: nil))
    XCTAssertEqual(AnalyzerSetup.word("ЧdB"), "4DB")
    // The value blanked: no read.
    var blank = base
    for dy in 0..<7 { for dx in 0..<16 { blank.pixels[(68 + dy) * blank.width + 12 + dx] = black } }
    XCTAssertNil(InputSetting.read(on: blank))
    let watch = InputWatch()
    func settle(_ reads: Int) {
      let until = Date() + 60
      while watch.panelReadCount < reads || watch.reading, Date() < until { Thread.sleep(forTimeInterval: 0.05) }
    }
    watch.seen(blank, at: Date())
    settle(1)
    watch.seen(blank, at: Date())
    XCTAssertEqual(watch.panelReadCount, 1, "not again at once")
    Thread.sleep(forTimeInterval: InputWatch.retry + 0.1)
    watch.seen(blank, at: Date())
    settle(2)
    XCTAssertEqual(watch.panelReadCount, 2, "again a second later")
    XCTAssertNil(watch.setting)
    // The tinySA read back 4 dB: the setting, until the panel says otherwise.
    watch.confirmed(attenuation: 4, auto: false)
    XCTAssertEqual(watch.setting?.attenuation, 4)
    XCTAssertEqual(watch.setting?.auto, false)
    watch.seen(four, at: Date())
    settle(3)
    XCTAssertEqual(watch.setting, InputSetting(attenuation: 4, auto: false, externalGain: nil), "the panel agrees")
    // Read back after `attenuate auto`: AUTO's level, on AUTO, not set by hand. Read back to settle a doubt: the value,
    // AUTO as last known. Each is a read of its own.
    let reads = watch.sweep?.settingReads ?? 0
    watch.confirmed(attenuation: 30, auto: true)
    XCTAssertEqual(watch.setting?.auto, true)
    XCTAssertEqual(watch.setting?.attenuation, 30)
    watch.confirmed(attenuation: 12, auto: nil)
    XCTAssertEqual(watch.setting?.auto, true, "AUTO as last known")
    XCTAssertEqual(watch.setting?.attenuation, 12)
    watch.seen(four, at: Date())
    XCTAssertGreaterThan(watch.sweep?.settingReads ?? 0, reads, "the read backs count as reads")
  }
}

/// Commands a test's hold sent.
final class LockedCommands: @unchecked Sendable {
  private let lock = NSLock()
  private var sent: [[String]] = []
  func add(_ commands: [String]) { lock.lock(); sent.append(commands); lock.unlock() }
  var all: [[String]] { lock.lock(); defer { lock.unlock() }; return sent }
}
