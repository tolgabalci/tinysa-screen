import ImageIO
import XCTest

@testable import TinySAKit

/// The analyzer's set-up as tinySA Screen recommends it: read from the console's replies and the screen's left panel
/// (pictures of a tinySA Ultra+, firmware v1.4-333, in MEASURE's modes, paused and with a trigger armed),
/// what differs, and the commands that put it right.
final class AnalyzerSetupTests: XCTestCase {
  private let usage = "usage: calc [{trace#}] off|minh|maxh|maxd|aver4|aver16|aver|quasi|log|lin"

  private func replies(
    trace: String, modes: [String], marker: String = "", status: String = "Resumed", level: String = "",
    sweep: String = "902000000 928000000 450"
  ) -> [String] {
    [trace] + modes.map { usage + "\n" + $0 } + [marker, status, level, sweep]
  }

  /// Trace 1 not live, as `status` and a capture's notes name it (a tinySA Ultra+ on v1.4-345: MIN HOLD turned the
  /// window's peak hold off, and AVER 4 held the averaged trace, with nothing said to a program).
  func testTraceOneNotLiveIsNamedAsTheTinySANamesIt() throws {
    let trace = "1: dBm 10.000000000 10.000000000 \r\n2: dBm 10.000000000 10.000000000 "
    func state(_ one: String) throws -> AnalyzerSetup.State {
      try XCTUnwrap(AnalyzerSetup.state(from: replies(trace: trace, modes: [one, "MAXD", "OFF", "OFF"])))
    }
    XCTAssertNil(try state("OFF").traceOneNotLive)
    XCTAssertEqual(try state("MINH").traceOneNotLive, "MIN HOLD")
    XCTAssertEqual(try state("AVER4").traceOneNotLive, "AVER 4")
    var subtract = try state("OFF")
    subtract.panel = AnalyzerSetup.Panel(subtract: true)
    XCTAssertEqual(subtract.traceOneNotLive, "SUBTRACT")
    var frozen = try state("OFF")
    frozen.traceOneFrozen = true
    XCTAssertEqual(frozen.traceOneNotLive, "FREEZE")
    let off = try XCTUnwrap(AnalyzerSetup.state(from: replies(trace: "", modes: ["OFF", "OFF", "OFF", "OFF"])))
    XCTAssertEqual(off.traceOneNotLive, "off")
    XCTAssertNil(AnalyzerSetup.State().traceOneNotLive, "not known")
    XCTAssertEqual(
      AnalyzerSetup.State.traceOneNote("MIN HOLD"),
      "Trace 1 is in MIN HOLD on the tinySA, and peaks need it live. Set TRACE › CALC › OFF.")
    XCTAssertEqual(
      AnalyzerSetup.State.traceOneNote("off"),
      "Trace 1 is off on the tinySA, and peaks need it live. Turn on TRACE › TRACE 1 › ENABLE.")
  }

  /// SHIFT FREQ, told from the labels against `sweep` (a tinySA Ultra+ on v1.4-345 shifted by +10 MHz: `sweep` said
  /// 902–928 MHz, the screen 912–938 MHz, and the setup check said "as recommended"). Listed for the person to turn
  /// off, never pressed.
  func testAFrequencyShiftIsToldAndLeftToThePerson() throws {
    let swept = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    XCTAssertEqual(AnalyzerSetup.frequencyShift(shown: (912_000_000, 938_000_000), swept: swept), 10_000_000)
    XCTAssertNil(AnalyzerSetup.frequencyShift(shown: (902_000_000, 928_000_000), swept: swept), "not shifted")
    XCTAssertNil(AnalyzerSetup.frequencyShift(shown: (0, 900_000_000), swept: swept), "labels of another span")
    XCTAssertNil(
      AnalyzerSetup.frequencyShift(shown: (0, 1), swept: SweepRange(start: 915_000_000, stop: 915_000_000)), "zero span")
    var state = AnalyzerSetup.State(span: swept)
    state.frequencyShift = 10_000_000
    XCTAssertEqual(state.shownSpan, SweepRange(start: 912_000_000, stop: 938_000_000, points: 450))
    let found = AnalyzerSetup.differences(state, items: [.span])
    XCTAssertEqual(
      found.map(\.now),
      ["The frequencies are shifted by +10 MHz. Turn off FREQUENCY › SHIFT FREQ on the tinySA"])
    XCTAssertEqual(AnalyzerSetup.commands(for: found, state: state), [], "SHIFT FREQ isn't pressed")
    XCTAssertEqual(
      AnalyzerSetup.shiftNote(10_000_000, swept: swept),
      "The tinySA's frequencies are shifted by +10 MHz with FREQUENCY › SHIFT FREQ, so its screen, labels and peaks "
        + "show \(SweepRange(start: 912_000_000, stop: 938_000_000).label).")
  }

  func testTheLeftPanelSaysWhatRunsOnTheRecordedScreens() throws {
    let expected: [(String, AnalyzerSetup.Panel)] = [
      ("screen-measure-oip3.png", .init(measurement: "OIP3")),
      ("screen-measure-cp.png", .init(measurement: "Channel Power")),
      ("screen-measure-pass.png", .init(measurement: "−3 dB Width")),
      ("screen-measure-snr.png", .init(measurement: "SNR")),
      ("screen-measure-off.png", .init()),
      ("screen-zero-span-menu.png", .init()),
      ("screen-paused.png", .init(paused: true)),
      ("screen-armed.png", .init(armed: true)),
      ("screen-single.png", .init(paused: true)),
      ("screen-915.png", .init()),
      ("screen-menu-trace.png", .init()),
    ]
    for (name, panel) in expected {
      var read = try XCTUnwrap(AnalyzerSetup.panel(on: try Fixture.screen(name)), name)
      read.manualReference = nil  // its own test below
      read.manualAttenuation = nil  // and this one's
      XCTAssertEqual(read, panel, name)
    }
  }

  /// The resolution bandwidth, the sweep's time and EXTERNAL GAIN as `rbw`, `sweeptime` and `ext_gain` give them
  /// (their usage, then the value in use: replies recorded from a tinySA Ultra+ on v1.4-333), with the set-up read; a
  /// reply without them read as far as it goes; a span set leaves the first two unknown, a gain set is known.
  func testTheResolutionBandwidthSweepTimeAndExternalGainAreRead() throws {
    func recorded(_ name: String) throws -> String {
      String(decoding: try Fixture.data("firmware-v1.4-333/\(name).txt"), as: UTF8.self)
    }
    XCTAssertEqual(AnalyzerSetup.value(in: try recorded("rbw"), unit: "Hz"), 300_000)
    XCTAssertEqual(try XCTUnwrap(AnalyzerSetup.value(in: try recorded("sweeptime"), unit: "s")), 0.535, accuracy: 1e-9)
    XCTAssertEqual(AnalyzerSetup.value(in: try recorded("ext_gain"), unit: ""), -20)
    XCTAssertEqual(AnalyzerSetup.value(in: "usage: rbw 0.2..850|auto\r\n300000.0Hz\r\n", unit: "Hz"), 300_000)
    XCTAssertEqual(AnalyzerSetup.value(in: "usage: rbw 0.2..850|auto\n3.0MHz", unit: "Hz"), 3_000_000)
    XCTAssertEqual(AnalyzerSetup.value(in: "usage: sweeptime 0.003..60\n1.120s", unit: "s"), 1.12)
    XCTAssertNil(AnalyzerSetup.value(in: "rbw?", unit: "Hz"), "no value: a refusal or another firmware's words")
    let traces = replies(trace: "1: dBm 0.000000000 10.000000000 \n", modes: ["OFF", "MAXD", "OFF", "OFF"])
    let extras = [
      "usage: rbw 0.2..850|auto\n300kHz", "usage: sweeptime 0.003..60\n  535ms", "usage: ext_gain -100.0..+100.0\n-20.0",
    ]
    let read = try XCTUnwrap(AnalyzerSetup.state(from: traces + extras))
    XCTAssertEqual(read.rbw, 300_000)
    XCTAssertEqual(try XCTUnwrap(read.sweepTime), 0.535, accuracy: 1e-9)
    XCTAssertEqual(read.externalGain, -20)
    let older = try XCTUnwrap(AnalyzerSetup.state(from: traces), "without them: read as far as it goes")
    XCTAssertNil(older.rbw)
    let moved = AnalyzerSetup.assuming(read, after: ["sweep 2400000000 2500000000"])
    XCTAssertNil(moved.rbw, "AUTO follows the span: read again")
    XCTAssertNil(moved.sweepTime)
    XCTAssertEqual(moved.externalGain, -20, "a span leaves the gain as it was")
    XCTAssertEqual(AnalyzerSetup.assuming(read, after: ["ext_gain -10"]).externalGain, -10)
    XCTAssertEqual(SetupKeeper.following("ext_gain -10", ours: false), .known)
  }

  /// The panel's figures as the reading misreads them, read as what the panel wrote.
  func testThePanelsFiguresAsMisread() {
    XCTAssertEqual(AnalyzerSetup.panelHertz("3OOkHz"), 300_000)
    XCTAssertEqual(AnalyzerSetup.panelHertz("300KH2"), 300_000)
    XCTAssertEqual(AnalyzerSetup.panelHertz("850kHz"), 850_000)
    XCTAssertEqual(AnalyzerSetup.panelHertz("3MHz"), 3_000_000)
    XCTAssertEqual(AnalyzerSetup.panelHertz("200Hz"), 200)
    XCTAssertEqual(AnalyzerSetup.panelSeconds("530ms"), 0.53)
    XCTAssertEqual(AnalyzerSetup.panelSeconds("53Orns"), 0.53)
    XCTAssertEqual(AnalyzerSetup.panelSeconds("1.332s"), 1.332)
    XCTAssertEqual(AnalyzerSetup.panelDecibels("-20.0d"), -20, "cut where the graph begins")
    XCTAssertEqual(AnalyzerSetup.panelDecibels("−2O.OdB"), -20)
    XCTAssertNil(AnalyzerSetup.panelHertz("AUTO"))
    XCTAssertNil(AnalyzerSetup.filter(800_000), "not one of the Ultra's filters: a misread")
    XCTAssertEqual(AnalyzerSetup.filter(850_000), 850_000)
    // Lines as the reading gives them: no Gain line on a panel read whole is 0 dB (drawn only when it isn't 0).
    let lines: [(top: Int, text: String)] = [(96, "RBUE"), (104, "З00kHz"), (144, "Scan:"), (152, "530ms")]
    XCTAssertEqual(AnalyzerSetup.readings(from: lines), .init(rbw: 300_000, sweepTime: 0.53, externalGain: 0))
    let padded = lines + [(168, "Ggin:"), (176, "-20.0dE")]
    XCTAssertEqual(AnalyzerSetup.readings(from: padded).externalGain, -20)
    XCTAssertNil(AnalyzerSetup.readings(from: [(96, "RBW:")]).externalGain, "a panel not read whole says nothing of it")
  }

  /// The panel's RBW, Scan and Gain read from pictures (for a program's or a feeder's pictures, where there's no
  /// console): ten reads a picture, so on demand.
  func testThePanelsReadingsFromPictures() throws {
    try onlyOnDemand("setup")
    let expected: [(String, AnalyzerSetup.Readings)] = [
      ("screen-915.png", .init(rbw: 300_000, sweepTime: 0.53, externalGain: -20)),
      ("screen-paused.png", .init(rbw: 30_000, sweepTime: 1.332, externalGain: -20)),
    ]
    for (name, readings) in expected {
      XCTAssertEqual(AnalyzerSetup.readings(on: try Fixture.screen(name)), readings, name)
    }
  }

  /// The panel's readings on every frame of the band captures in the folder TINYSA_SCREEN_BAND_CAPTURES names (GIFs
  /// of a tinySA Ultra+ ZS406 on v1.4-345 across its bands, a 20 dB pad on its input): Gain −20 dB on each, a
  /// bandwidth the firmware has and a sweep time on each, and each capture's bandwidth the same in its middle frame and
  /// its last (its first is still the band before, as they were taken one after another).
  func testThePanelsReadingsOnTheBandCaptures() throws {
    try onlyOnDemand("setup")
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_BAND_CAPTURES"] else {
      throw XCTSkip("TINYSA_SCREEN_BAND_CAPTURES names the folder of the band captures")
    }
    let gifs = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".gif") }.sorted()
    XCTAssertFalse(gifs.isEmpty)
    var faults: [String] = []
    for name in gifs {
      let url = URL(fileURLWithPath: folder).appendingPathComponent(name)
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { continue }
      let count = CGImageSourceGetCount(source)
      var seen: [AnalyzerSetup.Readings] = []
      for i in Set([0, count / 2, count - 1]).sorted() {
        guard let image = CGImageSourceCreateImageAtIndex(source, i, nil), let screen = Snapshot(image) else { continue }
        let read = AnalyzerSetup.readings(on: screen)
        seen.append(read ?? .init())
        if read?.externalGain != -20 { faults.append("\(name) frame \(i): gain \(String(describing: read?.externalGain))") }
        if let rbw = read?.rbw, !(200...850_000).contains(rbw) && ![1e6, 3e6].contains(rbw) {
          faults.append("\(name) frame \(i): RBW \(rbw)")
        }
        if read?.rbw == nil { faults.append("\(name) frame \(i): no RBW") }
        if read?.sweepTime == nil { faults.append("\(name) frame \(i): no sweep time") }
      }
      print("\(name): \(seen.map { "\($0.rbw.map { "\(Int($0)) Hz" } ?? "?") \($0.sweepTime.map { "\($0) s" } ?? "?") \($0.externalGain.map { "\($0) dB" } ?? "?")" })")
      if Set(seen.dropFirst().map(\.rbw)).count > 1 { faults.append("\(name): RBW differs \(seen.map(\.rbw))") }
    }
    XCTAssertEqual(faults, [])
  }

  /// Attenuation: Auto in its four cases. AUTO: nothing to do. 0 dB by hand, as earlier versions set it: put on AUTO
  /// (more protection, never less). More set by hand, or a level not read: the person's own protection, never touched
  /// and not listed. The attenuation hold's own level: AUTO. And another program's `attenuate auto` while a session
  /// works is followed from the command, as a session's set-up doesn't read the analyzer.
  func testAttenuationAutoLeavesALevelSetByHandAbove0dB() {
    func state(manual: Bool, attenuation: Double?, held: Bool = false) -> AnalyzerSetup.State {
      var state = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
      state.panel = AnalyzerSetup.Panel(manualAttenuation: manual)
      state.attenuation = attenuation
      state.attenuationHeld = held
      return state
    }
    func differences(_ state: AnalyzerSetup.State) -> [String] {
      AnalyzerSetup.differences(state, items: [.attenuation]).map(\.now)
    }
    // 1. AUTO, at any level AUTO chose.
    XCTAssertEqual(differences(state(manual: false, attenuation: 0)), [])
    XCTAssertEqual(differences(state(manual: false, attenuation: 7)), [])
    // 2. 0 dB by hand: AUTO.
    let zero = state(manual: true, attenuation: 0)
    XCTAssertEqual(differences(zero), ["The attenuation is set by hand to 0 dB (LEVEL › ATTENUATE isn't AUTO)"])
    let commands = AnalyzerSetup.commands(for: AnalyzerSetup.differences(zero, items: [.attenuation]), state: zero)
    XCTAssertEqual(commands, ["attenuate auto"])
    XCTAssertEqual(differences(AnalyzerSetup.assuming(zero, after: commands)), [], "on AUTO after it")
    XCTAssertEqual(AnalyzerSetup.differences(zero, items: []), [], "unchecked: left set by hand")
    // 3. More set by hand, to protect the tinySA, or a level that couldn't be read: left as it is.
    XCTAssertEqual(differences(state(manual: true, attenuation: 20)), [], "20 dB by hand: the person's protection")
    XCTAssertEqual(differences(state(manual: true, attenuation: 0.5)), [], "half a dB by hand is more than 0 dB")
    XCTAssertEqual(differences(state(manual: true, attenuation: nil)), [], "not read: never taken for 0 dB")
    XCTAssertEqual(differences(state(manual: true, attenuation: 20)), [])
    // 4. The attenuation hold's own level by hand, 0 dB included: AUTO.
    XCTAssertEqual(differences(state(manual: true, attenuation: 0, held: true)), [])
    XCTAssertEqual(differences(state(manual: true, attenuation: 12, held: true)), [])

    // Followed from commands, in a session: another program's `attenuate auto`, a level set by hand.
    let keeper = SetupKeeper(session: Session())
    keeper.know(state(manual: true, attenuation: 0), stale: false)
    keeper.followed(["attenuate auto"])
    XCTAssertEqual(keeper.state.panel?.manualAttenuation, false)
    XCTAssertNil(keeper.state.attenuation, "AUTO's level is its own")
    XCTAssertFalse(keeper.isStale, "followed, not left to a read")
    XCTAssertEqual(AnalyzerSetup.differences(keeper.state, items: [.attenuation]), [])
    keeper.followed(["attenuate 1", "attenuate 0"], ours: true)
    XCTAssertEqual(keeper.state.attenuation, 0)
    keeper.attenuationHeld(true)
    XCTAssertEqual(AnalyzerSetup.differences(keeper.state, items: [.attenuation]), [], "the hold's")
    keeper.attenuationHeld(false)
    XCTAssertEqual(AnalyzerSetup.differences(keeper.state, items: [.attenuation]).count, 1)
    keeper.followed(["attenuate 20"], ours: true)
    XCTAssertEqual(keeper.state.attenuation, 20)
    XCTAssertEqual(AnalyzerSetup.differences(keeper.state, items: [.attenuation]), [], "20 dB by hand: left")
    // A program's `attenuate 0` can leave AUTO on: read again before it's relied on.
    keeper.followed(["attenuate 0"])
    XCTAssertTrue(keeper.isStale)

    // The attenuation in use, read with the set-up: `attenuate`'s usage, then the value (v1.4-333).
    let traces = replies(trace: "1: dBm 0.000000000 10.000000000 \n", modes: ["OFF", "MAXD", "OFF", "OFF"])
    let extras = [
      "usage: rbw 0.2..850|auto\n300kHz", "usage: sweeptime 0.003..60\n  535ms",
      "usage: ext_gain -100.0..+100.0\n-20.0", "usage: attenuate 0..31|auto\n   0",
    ]
    XCTAssertEqual(AnalyzerSetup.state(from: traces + extras)?.attenuation, 0)
    var twenty = extras
    twenty[3] = "usage: attenuate 0..31|auto\n20.00"
    XCTAssertEqual(AnalyzerSetup.state(from: traces + twenty)?.attenuation, 20)
    XCTAssertNil(AnalyzerSetup.state(from: traces + Array(extras.prefix(3)))?.attenuation, "not asked: not known")
  }

  /// Another center set on the tinySA itself, its labels read before the span swept: no shift is told from the span
  /// read before (−481 MHz was, up to 1.9.0), the set-up is worth reading again, and that read tells.
  func testAShiftIsToldOnlyFromASpanReadAfterTheLabels() {
    let before = SweepRange(start: 902_000_000, stop: 928_000_000)
    let after = SweepRange(start: 420_920_000, stop: 446_920_000)
    let keeper = SetupKeeper(session: Session())
    var state = AnalyzerSetup.State()
    state.traces = AnalyzerTraces.State([AnalyzerTraces.Trace(on: true, mode: .live)])
    state.span = before
    keeper.know(state, stale: false)
    var asked = 0
    keeper.onMayHaveChanged = { asked += 1 }
    keeper.labelsSeen(start: before.start, stop: before.stop)
    XCTAssertEqual(asked, 0)
    keeper.labelsSeen(start: after.start, stop: after.stop)
    XCTAssertNil(keeper.state.frequencyShift)
    XCTAssertTrue(keeper.isStale)
    XCTAssertEqual(asked, 1)

    let start = Date(timeIntervalSinceReferenceDate: 1000)
    func read(shown: SweepRange, at since: Double, swept: SweepRange, began: Double, shift: Int64? = nil) -> String {
      let told = SetupKeeper.shiftRead(
        shown: (shown.start, shown.stop), since: start + since, swept: swept, began: start + began,
        known: (before, shift, start))
      return "\(told.shift.map(String.init) ?? "none")\(told.again ? ", again" : "")"
    }
    XCTAssertEqual(read(shown: after, at: 5, swept: after, began: 6), "none", "another center")
    XCTAssertEqual(read(shown: after, at: 5, swept: before, began: 6), "-481080000", "SHIFT FREQ")
    XCTAssertEqual(read(shown: after, at: 5, swept: before, began: 4), "none, again", "the labels came while it read")
    XCTAssertEqual(read(shown: before, at: -5, swept: after, began: 6), "none", "the span before's labels")
    // A band chosen in the app, its labels read since the last read of the set-up, then another center on the tinySA.
    XCTAssertEqual(read(shown: before, at: 5, swept: after, began: 6), "none", "the span before's, read later")
    let moved = SweepRange(start: before.start + 100_000_000, stop: before.stop + 100_000_000)
    XCTAssertEqual(read(shown: moved, at: 5, swept: after, began: 6, shift: 100_000_000), "100000000", "shifted already")
    XCTAssertEqual(read(shown: before, at: 5, swept: before, began: 6, shift: -481_080_000), "none", "turned off")
  }

  func testMultiBandIsTurnedOffAndTheSpanPutBack() throws {
    // A tinySA after MEASURE › HARMONIC (a fundamental of 20 Hz) and MEASURE › OFF: MULTI BAND still on, its
    // bands at the harmonics, the span set from the Band menu without effect (2026-12-03).
    let panel = try XCTUnwrap(AnalyzerSetup.panel(on: try Fixture.screen("screen-multi-band.png")))
    XCTAssertTrue(panel.multiBand)
    XCTAssertNil(panel.measurement)
    XCTAssertEqual(AnalyzerSetup.panel(from: [(23, "10/"), (36, "MULTI"), (56, "Atten:")]), AnalyzerSetup.Panel(multiBand: true))

    var state = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
    state.panel = panel
    let differences = AnalyzerSetup.differences(state, items: [.multiBand])
    XCTAssertEqual(differences.map(\.item), [.multiBand])
    XCTAssertEqual(differences.first?.now, "MULTI BAND is on (FREQUENCY › MULTI BAND)")
    // FREQUENCY › MULTI BAND pressed and the menu closed, then the span tinySA Screen saw last (MULTI BAND off leaves
    // its first band's few hertz).
    let band = SweepRange(start: 902_000_000, stop: 928_000_000)
    let firmware = "v1.4-333"
    XCTAssertEqual(
      AnalyzerSetup.commands(for: differences, state: state, span: band, firmware: firmware),
      ["menu 3 6", "menu", "sweep 902000000 928000000"])
    XCTAssertEqual(
      AnalyzerSetup.commands(for: differences, state: state, firmware: firmware),
      ["menu 3 6", "menu", "sweep 0 800000000"], "none seen yet")
    // A toggle: never pressed from what's known alone (a program's session at work), nor when it isn't on.
    XCTAssertEqual(
      AnalyzerSetup.commands(for: differences, state: state, span: band, toggles: false, firmware: firmware), [])
    state.panel?.multiBand = false
    XCTAssertEqual(AnalyzerSetup.differences(state, items: [.multiBand]).map(\.item), [])
    // A read in MULTI BAND (its bands' span, 10–170 Hz as measured) isn't a span to go back to.
    var read = state
    read.panel?.multiBand = true
    read.span = SweepRange(start: 10, stop: 170)
    XCTAssertNil(AnalyzerSetup.spanSeen(read))
    read.panel?.multiBand = false
    XCTAssertEqual(AnalyzerSetup.spanSeen(read), SweepRange(start: 10, stop: 170))
    read.span = SweepRange(start: 915_000_000, stop: 915_000_000)
    XCTAssertNil(AnalyzerSetup.spanSeen(read), "zero span")
    // With zero span too, the span is set once.
    state.panel?.multiBand = true
    state.span = SweepRange(start: 915_000_000, stop: 915_000_000)
    let both = AnalyzerSetup.differences(state, items: [.multiBand, .span])
    XCTAssertEqual(
      AnalyzerSetup.commands(for: both, state: state, span: band, firmware: firmware),
      ["menu 3 6", "menu", "sweep 902000000 928000000"])
  }

  /// MULTI BAND has no console command, so its button is pressed by its place in the menu (`menu 3 6`), and only on
  /// firmware where that place is known from its source: v1.4-109 to v1.4-366 of the tinySA Ultra's. On v1.4-105 the
  /// same command pressed a button of LEVEL's menu, and a newer version's menus aren't known until they're read. There
  /// MULTI BAND is left on, nothing is pressed, and the set-up says what to do.
  func testMultiBandIsPressedOnlyOnFirmwareWhereItsButtonIsKnown() {
    for known in ["v1.4-109", "v1.4-252", "v1.4-333", "v1.4-345", "v1.4-366", "tinySA4_v1.4-333-g347a1df"] {
      XCTAssertTrue(AnalyzerSetup.pressesMultiBand(firmware: known), known)
    }
    for unknown in ["v1.4-105", "v1.4-108", "v1.4-367", "v1.4-1090", "v1.4", "v1.5-12", "v1.2.52", "", "tinySA4"] {
      XCTAssertFalse(AnalyzerSetup.pressesMultiBand(firmware: unknown), unknown)
    }
    XCTAssertFalse(AnalyzerSetup.pressesMultiBand(firmware: nil), "not known")
    // Escape closes a menu with `menu` alone wherever it starts from the main screen (v1.4-109 on), its buttons' places
    // aside: so a locked display's menu closes too.
    for closes in ["v1.4-109", "v1.4-345", "v1.4-367", "tinySA4_v1.4-345-gf38c7d7"] {
      XCTAssertTrue(AnalyzerSetup.closesMenuByCommand(firmware: closes), closes)
    }
    for not in ["v1.4-105", "v1.4-108", "v1.4", "v1.2.52", "", "tinySA4"] {
      XCTAssertFalse(AnalyzerSetup.closesMenuByCommand(firmware: not), not)
    }
    XCTAssertFalse(AnalyzerSetup.closesMenuByCommand(firmware: nil))
    // Reset presses UNLOCK DISPLAY where DISPLAY › LOCK DISPLAY's place is known: v1.4-333 to v1.4-366.
    XCTAssertEqual(AnalyzerSetup.unlockPress, ["menu 6 9 2", "menu"])
    for known in ["v1.4-333", "v1.4-345", "v1.4-366", "tinySA4_v1.4-366-g5bec51b"] {
      XCTAssertTrue(AnalyzerSetup.pressesUnlock(firmware: known), known)
    }
    for unknown in ["v1.4-332", "v1.4-367", "v1.4", "", "tinySA4"] {
      XCTAssertFalse(AnalyzerSetup.pressesUnlock(firmware: unknown), unknown)
    }
    XCTAssertFalse(AnalyzerSetup.pressesUnlock(firmware: nil))

    var state = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
    state.panel = AnalyzerSetup.Panel(multiBand: true)
    state.span = SweepRange(start: 10, stop: 170)
    let differences = AnalyzerSetup.differences(state, items: [.multiBand])
    let band = SweepRange(start: 902_000_000, stop: 928_000_000)
    // Nothing pressed, and no span set either: it would have no effect while MULTI BAND is on.
    XCTAssertEqual(AnalyzerSetup.commands(for: differences, state: state, span: band, firmware: "v1.4-367"), [])
    XCTAssertEqual(AnalyzerSetup.commands(for: differences, state: state, span: band, firmware: "v1.4-105"), [])
    XCTAssertEqual(AnalyzerSetup.commands(for: differences, state: state, span: band), [], "the firmware not known")
    XCTAssertEqual(
      AnalyzerSetup.commands(for: differences, state: state, span: band, firmware: "v1.4-345"),
      ["menu 3 6", "menu", "sweep 902000000 928000000"])
    // The rest of a set-up goes on without it.
    state.unit = "dBµV"
    let more = AnalyzerSetup.differences(state, items: [.multiBand, .dBm])
    XCTAssertEqual(AnalyzerSetup.commands(for: more, state: state, span: band, firmware: "v1.4-367"), ["trace dBm"])
    // Zero span with it: the span is still put back, as before.
    state.unit = "dBm"
    state.span = SweepRange(start: 915_000_000, stop: 915_000_000)
    let both = AnalyzerSetup.differences(state, items: [.multiBand, .span])
    XCTAssertEqual(
      AnalyzerSetup.commands(for: both, state: state, span: band, firmware: "v1.4-367"), ["sweep 902000000 928000000"])

    // What the set-up says of it: what happened, then what to do, the firmware named when it's known.
    let left = AnalyzerSetup.explaining(differences, notPressedOn: "v1.4-367")
    XCTAssertEqual(left.map(\.item), [.multiBand])
    XCTAssertEqual(
      left.first?.now,
      "MULTI BAND was left on, because the place of its button isn't known on firmware v1.4-367. Turn it off on the "
        + "tinySA with FREQUENCY › MULTI BAND")
    XCTAssertEqual(
      AnalyzerSetup.multiBandLeftOn(firmware: nil),
      "MULTI BAND was left on, because the place of its button isn't known on this tinySA's firmware. Turn it off on "
        + "the tinySA with FREQUENCY › MULTI BAND")
    // Pressed and still on (the press didn't take), or another item left: said as ever.
    XCTAssertEqual(AnalyzerSetup.explaining(differences, notPressedOn: "v1.4-333"), differences)
    let other = [AnalyzerSetup.Difference(item: .dBm, now: "Levels are in dBµV")]
    XCTAssertEqual(AnalyzerSetup.explaining(other, notPressedOn: nil), other)
  }

  func testTheAttenuationsColourOnTheRecordedScreens() throws {
    // v1.4-333 draws "Atten:" and its value green when set by hand, white on AUTO at 0 dB and red on AUTO above it.
    let expected: [(String, Bool)] = [
      ("screen-915.png", true), ("screen-subtract.png", true), ("screen-measure-off.png", false),
      ("screen-ref-manual.png", false), ("screen-zero-span-menu.png", false),
      ("screen-measure-cp.png", false),  // a measurement's name above it: Atten 8 rows lower
    ]
    for (name, manual) in expected {
      XCTAssertEqual(AnalyzerSetup.panel(on: try Fixture.screen(name))?.manualAttenuation, manual, name)
    }

  }

  func testTrace1SubtractAndAReferenceLevelSetByHandOnTheRecordedScreens() throws {
    // TRACE › SUBTRACT on Trace 1 (`trace 1 subtract 2`): "Norm." in the panel, below Atten.
    XCTAssertEqual(AnalyzerSetup.panel(on: try Fixture.screen("screen-subtract.png"))?.subtract, true)
    XCTAssertEqual(AnalyzerSetup.panel(on: try Fixture.screen("screen-915.png"))?.subtract, false)
    // The reference level's colour: green set by hand (`trace reflevel 60`), white on AUTO.
    XCTAssertEqual(AnalyzerSetup.manualReference(on: try Fixture.screen("screen-ref-manual.png")), true)
    XCTAssertEqual(AnalyzerSetup.manualReference(on: try Fixture.screen("screen-ref-auto.png")), false)
    XCTAssertEqual(AnalyzerSetup.panel(on: try Fixture.screen("screen-ref-manual.png"))?.manualReference, true)

    var state = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
    state.panel = AnalyzerSetup.Panel(subtract: true, manualReference: true)
    let differences = AnalyzerSetup.differences(state, items: Set(AnalyzerSetup.Item.allCases))
    XCTAssertEqual(
      differences.map(\.now),
      ["Trace 1 is showing SUBTRACT (TRACE › SUBTRACT)", "The reference level is set manually (REF LEVEL isn't AUTO)"])
    let commands = AnalyzerSetup.commands(for: differences, state: state)
    XCTAssertTrue(commands.contains("trace 1 subtract 2"), "a toggle: SUBTRACT off")
    XCTAssertTrue(commands.contains("trace reflevel auto"))
    XCTAssertFalse(
      AnalyzerSetup.commands(for: differences, state: state, toggles: false).contains("trace 1 subtract 2"),
      "not from what's known alone: on a SUBTRACT already off, the toggle would turn it on")
    XCTAssertFalse(
      AnalyzerSetup.differences(state, items: []).map(\.item).contains(.reference), "unchecked: left as it is")
  }

  func testThePanelsLinesAsTheyreRead() {
    // As the reading gave them: a Cyrillic Ze for the 3, an H for SNR's N.
    let oip3 = [(-1, "+10"), (12, "dBm"), (23, "10/"), (35, "OIPЗ"), (56, "Atten:"), (64, "OdB"), (76, "Calc:")]
    XCTAssertEqual(AnalyzerSetup.panel(from: oip3), AnalyzerSetup.Panel(measurement: "OIP3"))
    XCTAssertEqual(
      AnalyzerSetup.panel(from: [(23, "10/"), (36, "SHR"), (56, "Atten:")]), AnalyzerSetup.Panel(measurement: "SNR"))
    // SUBTRACT's "Norm." below Atten, as read ("Horm.", "Horm-").
    XCTAssertEqual(AnalyzerSetup.panel(from: [(32, "10/"), (48, "Atten:"), (96, "Horm.")])?.subtract, true)
    XCTAssertEqual(AnalyzerSetup.panel(from: [(32, "10/"), (48, "Atten:"), (96, "Norm.")])?.subtract, true)
    XCTAssertEqual(AnalyzerSetup.panel(from: [(32, "10/"), (48, "Atten:"), (96, "RBW:")])?.subtract, false)
    XCTAssertEqual(
      AnalyzerSetup.panel(from: [(23, "10/"), (36, "PAUSED"), (48, "ARMED"), (60, "MULTI"), (72, "HARM"), (90, "Atten:")]),
      AnalyzerSetup.Panel(paused: true, armed: true, multiBand: true, measurement: "Harmonic"))
    XCTAssertNil(AnalyzerSetup.panel(from: [(23, "10/"), (36, "OIP3")]), "no Atten: not the panel, or not all of it")
    XCTAssertNil(AnalyzerSetup.panel(from: [(36, "OIP3"), (56, "Atten:")]), "no scale")
    XCTAssertEqual(AnalyzerSetup.measurementName("CP"), "Channel Power")
    XCTAssertNil(AnalyzerSetup.measurementName("CX"), "two letters: exactly")
    XCTAssertEqual(AnalyzerSetup.measurementName("0IP3"), "OIP3")
  }

  func testTheConsolesReplies() throws {
    // A tinySA as the person had left it: every trace off, marker 1 on, in zero span.
    let weird = try XCTUnwrap(
      AnalyzerSetup.state(from: replies(trace: "", modes: ["OFF", "OFF", "OFF", "OFF"], marker: "1 449 22 5.60e+01")))
    XCTAssertEqual(weird.markers, [1])
    XCTAssertEqual(weird.paused, false)
    XCTAssertEqual(weird.output, false)
    XCTAssertNil(weird.unit, "no trace on to say it")
    let usual = try XCTUnwrap(
      AnalyzerSetup.state(
        from: replies(
          trace: "1: dBm 10.000000000 10.000000000 \r\n2: dBm 10.000000000 10.000000000 ", modes: ["OFF", "MAXD", "OFF", "OFF"],
          status: "Paused")))
    XCTAssertEqual(usual.markers, [])
    XCTAssertEqual(usual.paused, true)
    XCTAssertEqual(usual.unit, "dBm")
    let generator = try XCTUnwrap(
      AnalyzerSetup.state(from: replies(trace: "", modes: ["OFF", "OFF", "OFF", "OFF"], level: "usage: level -76..-6")))
    XCTAssertEqual(generator.output, true)
    XCTAssertEqual(usual.zeroSpan, false)
    // A tinySA as the person left it: zero span at 22 Hz.
    let cw = try XCTUnwrap(AnalyzerSetup.state(from: replies(trace: "", modes: ["OFF", "OFF", "OFF", "OFF"], sweep: "22 22 450")))
    XCTAssertEqual(cw.zeroSpan, true)
    XCTAssertEqual(
      AnalyzerSetup.differences(cw, items: [.span]).map(\.now), ["Trace 1 is off", "The tinySA is in zero span (CW 22 Hz)"])
    let back = AnalyzerSetup.commands(
      for: AnalyzerSetup.differences(cw, items: [.span]), state: cw,
      span: SweepRange(start: 902_000_000, stop: 928_000_000))
    XCTAssertEqual(back.first, "sweep 902000000 928000000", "the last span seen")
    XCTAssertEqual(
      AnalyzerSetup.commands(for: AnalyzerSetup.differences(cw, items: [.span]), state: cw).first, "sweep 0 800000000",
      "none seen: the tinySA's own default")
    // As the tinySA said it after `trace dBuV`: its µ is the font's character 0x1D.
    XCTAssertEqual(AnalyzerSetup.unit(from: "4: dB\u{1D}V 100.000000000 10.000000000"), "dBµV")
    XCTAssertNil(AnalyzerSetup.state(from: Array(replies(trace: "", modes: ["OFF", "OFF", "OFF", "OFF"]).dropLast())))
  }

  func testWhatDiffersAndWhatPutsItRight() throws {
    let all = Set(AnalyzerSetup.Item.allCases)
    var state = try XCTUnwrap(
      AnalyzerSetup.state(
        from: replies(trace: "4: dBm 90.0 10.0", modes: ["OFF", "MAXD", "OFF", "TABLE"], marker: "1 449 22 5.60e+01\r\n2 10 915000000 -80.0")))
    state.panel = AnalyzerSetup.Panel(armed: true, measurement: "OIP3")
    state.waterfall = .off
    XCTAssertEqual(
      AnalyzerSetup.differences(state, items: all).map(\.now),
      [
        "Trace 1 is off", "Trace 2 is off", "Trace 4 is in Table", "The waterfall is off", "MEASURE OIP3 is on",
        "Markers 1 and 2 are on", "A trigger is armed (TRIGGER isn't AUTO)",
      ])
    // The recommended waterfall is the small one: the bigger ones differ too.
    var bigger = state
    bigger.waterfall = .big
    XCTAssertTrue(AnalyzerSetup.differences(bigger, items: [.waterfall]).map(\.now).contains("The waterfall is big"))
    bigger.waterfall = .biggest
    XCTAssertTrue(
      AnalyzerSetup.differences(bigger, items: [.waterfall]).map(\.now).contains("The waterfall is at its biggest"))
    bigger.waterfall = .small
    XCTAssertFalse(AnalyzerSetup.differences(bigger, items: [.waterfall]).contains { $0.item == .waterfall })
    // Only Trace 1 when nothing is chosen in Settings.
    XCTAssertEqual(AnalyzerSetup.differences(state, items: []).map(\.item), [.trace1])
    // The analyzer's own markers chosen: their markers are as they should be.
    XCTAssertFalse(AnalyzerSetup.differences(state, items: all, ownMarkers: true).contains { $0.item == .markers })

    let commands = AnalyzerSetup.commands(for: AnalyzerSetup.differences(state, items: all), state: state)
    XCTAssertEqual(Array(commands.prefix(3)), ["measure off", "trace 2 freeze off", "trigger auto"])
    XCTAssertTrue(commands.contains("trace 1 view on"))
    XCTAssertTrue(commands.contains("calc 4 off") && commands.contains("trace 4 view off"))
    XCTAssertFalse(commands.contains("calc 2 maxd"), "Trace 2's decay kept: it's only hidden")
    XCTAssertEqual(Array(commands.suffix(AnalyzerMarkers.off.count)), AnalyzerMarkers.off, "MEASURE's marker 1 too")
    XCTAssertFalse(commands.contains { $0.hasPrefix("trace 3") }, "Trace 3 is as recommended already but its freeze")

    // The signal generator: leaving it comes alone (it sets the analyzer's defaults), the rest after a new read.
    state.output = true
    let generator = AnalyzerSetup.differences(state, items: all)
    XCTAssertTrue(generator.contains { $0.item == .analyzer })
    XCTAssertEqual(AnalyzerSetup.commands(for: generator, state: state), ["mode input"])

    // Levels in another unit; paused.
    var other = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: true)
    other.unit = "dBuV"
    other.panel = AnalyzerSetup.Panel()
    other.waterfall = .small
    other.output = false
    let fix = AnalyzerSetup.differences(other, items: all)
    XCTAssertEqual(fix.map(\.now), ["The tinySA is paused", "Levels are in dBuV"])
    XCTAssertEqual(
      AnalyzerSetup.commands(for: fix, state: other), ["trigger auto", "trace dBm"],
      "the traces as recommended: nothing for them")
  }

  /// Fewer sweep points (DISPLAY › SWEEP POINTS) make a peak's frequency known only to the nearest point: a tinySA
  /// Ultra+ on v1.4-345 at 25 points labelled frequencies 1.08 MHz apart to the pixel. Sweep Points puts 450 back on
  /// the span as it is, or with the span Zero Span puts back; zero span itself has no points to judge.
  func testFewerSweepPointsDifferAndAreMadeWhole() {
    var state = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
    state.span = SweepRange(start: 902_000_000, stop: 928_000_000, points: 25)
    let found = AnalyzerSetup.differences(state, items: [.points])
    XCTAssertEqual(found.map(\.now), ["The tinySA sweeps 25 points (DISPLAY › SWEEP POINTS)"])
    XCTAssertEqual(AnalyzerSetup.commands(for: found, state: state), ["sweep 902000000 928000000 450"])
    XCTAssertEqual(AnalyzerSetup.assuming(state, after: ["sweep 902000000 928000000 450"]).span?.points, 450)
    state.span = SweepRange(start: 915_000_000, stop: 915_000_000, points: 25)
    let zero = AnalyzerSetup.differences(state, items: [.span, .points])
    XCTAssertEqual(zero.map(\.item), [.span], "zero span: its points aren't judged")
    XCTAssertEqual(
      AnalyzerSetup.commands(for: zero, state: state, span: SweepRange(start: 902_000_000, stop: 928_000_000)),
      ["sweep 902000000 928000000"], "points not asked for: left as they are")
    state.span = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    XCTAssertTrue(AnalyzerSetup.differences(state, items: [.points]).isEmpty)
    XCTAssertEqual(AnalyzerSetup.Item.points.title, "Sweep Points: 450")
  }

  func testWhatASetUpsCommandsLeaveIsFollowedNotReadAgain() throws {
    var state = try XCTUnwrap(
      AnalyzerSetup.state(
        from: replies(
          trace: "4: dBm 90.0 10.0", modes: ["OFF", "MAXD", "OFF", "TABLE"], marker: "1 449 22 5.60e+01\r\n2 10 9 -80.0",
          status: "Paused", sweep: "22 22 450")))
    state.unit = "dBmV"
    state.panel = AnalyzerSetup.Panel(
      paused: true, measurement: "OIP3", subtract: true, manualReference: true, manualAttenuation: false)
    state.waterfall = .small
    state.output = false
    let all = Set(AnalyzerSetup.Item.allCases)
    let differences = AnalyzerSetup.differences(state, items: all)
    let commands = AnalyzerSetup.commands(
      for: differences, state: state, span: SweepRange(start: 902_000_000, stop: 928_000_000))
    let after = AnalyzerSetup.assuming(state, after: commands)
    XCTAssertEqual(AnalyzerSetup.differences(after, items: all).map(\.now), [], "all of it put right, as followed")
    XCTAssertEqual(after.markers, [])
    XCTAssertEqual(after.span, SweepRange(start: 902_000_000, stop: 928_000_000, points: 450))
    XCTAssertEqual(after.panel?.subtract, false)
    // From what's known alone (a program's session): no SUBTRACT toggle sent, so Trace 1 is still left.
    let known = AnalyzerSetup.commands(for: differences, state: state, toggles: false)
    XCTAssertTrue(
      AnalyzerSetup.differences(AnalyzerSetup.assuming(state, after: known), items: all).contains { $0.item == .trace1 })
    // MEASURE off alone (the analyzer's own markers chosen): its marker 1 is on after.
    XCTAssertEqual(AnalyzerSetup.assuming(state, after: ["measure off"]).markers, [1])
  }

  #if !STORE_EDITION
    /// The command line alone waits for the analyzer before a session's hello only while it's still being found: not once
    /// the session says why there's none, which waiting won't change.
    func testASessionsHelloWaitsOnlyWhileTheAnalyzerIsBeingFound() {
      XCTAssertTrue(Automation.stillFinding(Status(source: "", note: "Starting…", controllable: false)))
      XCTAssertFalse(
        Automation.stillFinding(Status(source: "", note: "No tinySA on USB", why: "usb", controllable: false)))
      XCTAssertFalse(
        Automation.stillFinding(Status(source: "", note: "Another program has it", why: "in-use", controllable: false)))
      XCTAssertFalse(Automation.stillFinding(Status(source: "tinySA", note: nil, controllable: true, tunable: true)))
      // Live but not to be set up (the original tinySA, a NanoVNA, a feeder's pictures): nothing to wait for either.
      XCTAssertFalse(Automation.stillFinding(Status(source: "tinySA", note: nil, controllable: true, tunable: false)))
      XCTAssertFalse(Automation.stillFinding(Status(source: "A feeder", note: nil, controllable: false, feeder: "x")))
    }
  #endif

  func testAProgramsCommandsAreFollowedOnlyInTheFormsKnown() {
    XCTAssertEqual(SetupKeeper.following("sweep 902000000 928000000", ours: false), .known)
    XCTAssertEqual(SetupKeeper.following("sweep 902000000 928000000 450", ours: false), .known)
    // Other forms change the span (or set zero span) in ways not followed: read again.
    for line in ["sweep cw 915000000", "sweep center 915000000", "sweep span 0", "sweep 902M 928M", "sweep start 902000000"]
    {
      XCTAssertEqual(SetupKeeper.following(line, ours: false), .readAgain, line)
    }
    XCTAssertEqual(SetupKeeper.following("trace 1 subtract 2", ours: true), .known)
    XCTAssertEqual(SetupKeeper.following("trace 1 subtract 2", ours: false), .readAgain)
    XCTAssertEqual(SetupKeeper.following("attenuate 1", ours: true), .known)
    XCTAssertEqual(SetupKeeper.following("attenuate 0", ours: false), .readAgain, "0 dB alone can leave AUTO on")
    XCTAssertEqual(SetupKeeper.following("attenuate auto", ours: false), .known, "AUTO whatever it was")
    XCTAssertFalse(AnalyzerSetup.mayChange("attenuate"), "alone, it prints its usage and the level in use")
    XCTAssertTrue(AnalyzerSetup.mayChange("attenuate auto"))
    XCTAssertEqual(SetupKeeper.following("trace 1 freeze off", ours: false), .known)
    XCTAssertEqual(SetupKeeper.following("marker 1 tracking", ours: false), .nothingKept)
    XCTAssertEqual(SetupKeeper.following("measure oip3", ours: false), .readAgain)
  }

  func testWhichCommandsMayChangeTheSetUp() {
    for line in [
      "measure off", "mode input", "trigger normal", "marker 2", "marker 1 off", "pause", "load 1", "calc 2 maxh",
      "sweep 902000000 928000000", "menu 1", "menu 7 6", "text 915M",
    ] {
      XCTAssertTrue(AnalyzerSetup.mayChange(line), line)
    }
    for line in ["measure", "marker", "status", "data 2", "sweep", "trigger", "menu", "level"] {
      XCTAssertFalse(AnalyzerSetup.mayChange(line), line)
    }
  }

  /// Peaks › tinySA Markers chosen while a program's set-up reads the analyzer (a screenshot without --no-reset, on a
  /// tinySA Ultra+ on v1.4-333): the choice's commands came during the read, so it read again, and found Trace 3 held
  /// and the markers on. The choice was taken from before the read, so the set-up turned Trace 3 off, and the markers
  /// on it went with it. Asked once the read is done, the choice keeps them; asked before, it wouldn't have.
  func testTinySAMarkersChosenDuringAProgramsSetUpReadKeepTheirTrace() {
    let session = Session()
    // Not a tinySA Ultra's screen: no panel to read, and the read waits for no picture.
    session.recorder.add(Snapshot(width: 8, height: 8, pixels: Array(repeating: 0xFF00_0000, count: 64)), at: Date())
    let keeper = SetupKeeper(session: session)
    let chosen = LockedValue(false)
    let sent = LockedValue<[[String]]>([])
    keeper.standIn = { commands in
      sent.value.append(commands)
      guard commands == AnalyzerSetup.read else { return .failure(.failed("not answered in this test")) }
      chosen.value = true  // chosen as it reads: Trace 2 held, Max Decay on Trace 3, markers 1 to 3 on
      return .success(
        self.replies(
          trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0\n3: dBm 10.0 10.0", modes: ["OFF", "MAXH", "MAXD", "OFF"],
          marker: "1 120 903000000 -4.10e+01\n2 300 915000000 -3.20e+01\n3 400 922000000 -5.50e+01"))
    }
    let items: Set<AnalyzerSetup.Item> = [.trace2, .trace3, .markers]
    let asked = keeper.setUp(
      items, ownMarkers: chosen.value, keeping: chosen.value ? AnalyzerMarkers.holdTrace : nil, fresh: true,
      for: "a program's screenshot")
    XCTAssertEqual(asked, SetupKeeper.Outcome(), "nothing to put right")
    XCTAssertEqual(sent.value, [AnalyzerSetup.read], "only the read sent")

    // The same choice taken before the read: Trace 2 back in Max Decay under the markers, Trace 3 and the markers off.
    sent.value = []
    let before = (own: false, kept: Int?.none)
    _ = keeper.setUp(items, ownMarkers: before.own, keeping: before.kept, fresh: true, for: "a program's screenshot")
    XCTAssertEqual(sent.value.first, AnalyzerSetup.read)
    let after = sent.value.dropFirst().joined()
    XCTAssertTrue(after.contains("trace 3 view off") && after.contains("calc 2 maxd"), "\(sent.value)")
  }

  /// A session's opening read (the command line's, before its hello) is done once the console has answered, and the
  /// screen's panel is read after it: Vision's first read in a fresh program took minutes on a busy Mac, and an MCP
  /// client's first get_span waited 2 min 46 s for it. A set-up waits for the panel, so it goes by the set-up as found.
  func testASessionOpensOnTheConsolesAnswersAndThePanelComesAfter() throws {
    let session = Session()
    session.recorder.add(try Fixture.screen("screen-915.png"), at: Date())
    let keeper = SetupKeeper(session: session)
    let sent = LockedValue<[[String]]>([])
    keeper.standIn = { commands in
      sent.value.append(commands)
      guard [AnalyzerSetup.read, AnalyzerSetup.readWithoutReadings].contains(commands) else {
        return .failure(.failed("not answered in this test"))
      }
      return .success(self.replies(trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0", modes: ["OFF", "MAXD", "OFF", "OFF"]))
    }
    // The panel's read as slow as it can be: until the test lets it go. MEASURE OIP3 on, to tell it landed, and the
    // attenuation set by hand.
    let readable = DispatchSemaphore(value: 0)
    keeper.panelStandIn = { _ in
      _ = readable.wait(timeout: .now() + 5)
      return AnalyzerSetup.Panel(measurement: "OIP3", manualAttenuation: true)
    }
    let asked = Date()
    let read = try XCTUnwrap(keeper.readBetweenSweeps())
    XCTAssertLessThan(Date().timeIntervalSince(asked), 1, "answered once the console had")
    XCTAssertEqual(read.span, SweepRange(start: 902_000_000, stop: 928_000_000, points: 450))
    XCTAssertEqual(keeper.span, read.span)
    XCTAssertNil(keeper.state.panel, "the panel still being read")
    // A program's `attenuate auto` followed meanwhile: the panel lands as it left it.
    keeper.followed(["attenuate auto"])

    // A set-up meanwhile waits for it, and finds MEASURE on as the screen showed it.
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { readable.signal() }
    let outcome = keeper.setUp([.measure], mayRead: false, for: "a program's screenshot")
    XCTAssertEqual(keeper.state.panel?.measurement, "OIP3")
    XCTAssertEqual(keeper.state.panel?.manualAttenuation, false, "AUTO, as the command followed left it")
    XCTAssertEqual((outcome.fixed + outcome.left).map(\.item), [.measure], "\(outcome)")
    XCTAssertTrue(sent.value.dropFirst().joined().contains("measure off"), "\(sent.value)")
  }

  /// The check at launch and Reset with peaks kept for under a minute: Trace 2 hidden in Max Decay is as recommended,
  /// so it isn't offered to be shown, and with a longer hold a shown Trace 2 isn't offered to be hidden. What a set-up
  /// put right says it hid Trace 2.
  func testTheLaunchCheckTakesTraceTwoAsTheRuleHasIt() {
    let all = Set(AnalyzerSetup.Item.allCases)
    func state(_ traces: [AnalyzerTraces.Trace]) -> AnalyzerSetup.State {
      var state = AnalyzerSetup.State(traces: AnalyzerTraces.State(traces), markers: [], paused: false)
      state.panel = AnalyzerSetup.Panel(manualReference: false, manualAttenuation: false)
      state.waterfall = .small
      state.output = false
      state.unit = "dBm"
      return state
    }
    let hidden = state(AnalyzerTraces.suggested(hidingDecay: true))
    let shown = state(AnalyzerTraces.suggested)
    XCTAssertEqual(AnalyzerSetup.differences(hidden, items: all, hidingDecay: true), [], "hidden is as recommended")
    XCTAssertEqual(AnalyzerSetup.differences(shown, items: all, hidingDecay: false), [], "shown, with a longer one")
    XCTAssertEqual(
      AnalyzerSetup.differences(shown, items: all, hidingDecay: true).map(\.now), ["Trace 2 is on in Max Decay"])
    XCTAssertEqual(AnalyzerSetup.differences(hidden, items: all, hidingDecay: false).map(\.now), ["Trace 2 is off"])
    // Not checked in Settings › Recommended Setup: left as it is either way.
    XCTAssertEqual(AnalyzerSetup.differences(shown, items: all.subtracting([.trace2]), hidingDecay: true), [])
    // The commands: only its view, its decay kept.
    let hide = AnalyzerSetup.differences(shown, items: all, hidingDecay: true)
    XCTAssertEqual(
      AnalyzerSetup.commands(for: hide, state: shown, hidingDecay: true), ["trace 2 freeze off", "trace 2 view off"])
    let show = AnalyzerSetup.differences(hidden, items: all, hidingDecay: false)
    XCTAssertEqual(AnalyzerSetup.commands(for: show, state: hidden), ["trace 2 view on", "trace 2 freeze off"])
    XCTAssertEqual(
      AnalyzerSetup.differences(
        AnalyzerSetup.assuming(shown, after: AnalyzerSetup.commands(for: hide, state: shown, hidingDecay: true)),
        items: all, hidingDecay: true), [])
    XCTAssertEqual(AnalyzerSetup.Item.trace2.title(hidingDecay: true), "Trace 2: Max Decay, Hidden")
    XCTAssertEqual(AnalyzerSetup.Item.trace2.title(hidingDecay: false), "Trace 2: Max Decay")
    XCTAssertEqual(AnalyzerSetup.Item.trace3.title(hidingDecay: true), "Trace 3: Off")
    var outcome = SetupKeeper.Outcome(fixed: hide)
    outcome.hidingDecay = true
    XCTAssertEqual(outcome.fixedTitles, ["Trace 2: Max Decay, Hidden"])
    XCTAssertTrue(AnalyzerSetup.Item.trace2.help.contains("under a minute"))
  }

  /// The check at launch and Reset with tinySA Markers holding their peaks on Trace 2: Trace 2 is left as it is, and
  /// Max Decay is wanted on Trace 3, hidden by the same rule. A hold on Trace 3 from before 1.7.0 isn't offered to be
  /// changed (the window moves it first).
  func testTheLaunchCheckWithTheTinySAsMarkersWantsMaxDecayOnTraceThree() {
    let all = Set(AnalyzerSetup.Item.allCases)
    var traces = AnalyzerTraces.State(AnalyzerTraces.suggested)
    traces[2] = AnalyzerTraces.Trace(on: true, mode: .maxHold)
    traces[3] = AnalyzerTraces.Trace(on: true, mode: .maxDecay)
    var state = AnalyzerSetup.State(traces: traces, markers: [1, 2, 3], paused: false)
    state.panel = AnalyzerSetup.Panel(manualReference: false, manualAttenuation: false)
    state.waterfall = .small
    state.output = false
    let held = AnalyzerMarkers.holdTrace
    XCTAssertEqual(AnalyzerSetup.differences(state, items: all, keeping: held, ownMarkers: true), [])
    let hide = AnalyzerSetup.differences(state, items: all, keeping: held, ownMarkers: true, hidingDecay: true)
    XCTAssertEqual(hide.map(\.now), ["Trace 3 is on in Max Decay"])
    XCTAssertEqual(
      AnalyzerSetup.commands(for: hide, state: state, ownMarkers: true, hidingDecay: true, keeping: held),
      ["trace 3 freeze off", "trace 3 view off"])
    XCTAssertEqual(AnalyzerSetup.Item.trace3.title(hidingDecay: true, keeping: held), "Trace 3: Max Decay, Hidden")
    XCTAssertEqual(AnalyzerSetup.Item.trace3.title(hidingDecay: false, keeping: nil), "Trace 3: Off")
    var outcome = SetupKeeper.Outcome(fixed: hide)
    outcome.hidingDecay = true
    outcome.kept = held
    XCTAssertEqual(outcome.fixedTitles, ["Trace 3: Max Decay, Hidden"])
    // The markers' Trace 2 off at the tinySA: not the set-up's to put back (they're gone, and Peaks goes back).
    var off = state
    off.traces?[2].on = false
    XCTAssertEqual(AnalyzerSetup.differences(off, items: all, keeping: held, ownMarkers: true), [])
    // Before 1.7.0: the markers on Trace 3, Max Decay on Trace 2.
    var former = AnalyzerTraces.State(AnalyzerTraces.suggested)
    former[3] = AnalyzerTraces.Trace(on: true, mode: .maxHold)
    state.traces = former
    XCTAssertEqual(AnalyzerSetup.differences(state, items: all, keeping: 3, ownMarkers: true), [])
  }

  /// The rule's switch with the tinySA's markers on Trace 2: Trace 3's Max Decay hidden and shown, Trace 2 untouched.
  func testTheRulesSwitchActsOnTraceThreeUnderTheMarkers() {
    let (keeper, sent) = standInKeeper(answering: [])
    var traces = AnalyzerTraces.State(AnalyzerTraces.suggested)
    traces[2] = AnalyzerTraces.Trace(on: true, mode: .maxHold)
    traces[3] = AnalyzerTraces.Trace(on: true, mode: .maxDecay)
    keeper.know(AnalyzerSetup.State(traces: traces, markers: [1], paused: false), stale: false)
    XCTAssertEqual(keeper.decay(hidden: true, keeping: AnalyzerMarkers.holdTrace, for: "a test"), .switched)
    XCTAssertEqual(sent.value, [["trace 3 freeze off", "trace 3 view off"]])
    XCTAssertEqual(keeper.state.traces?[2], AnalyzerTraces.Trace(on: true, mode: .maxHold), "the markers' trace kept")
    XCTAssertEqual(keeper.state.traces?[3], AnalyzerTraces.Trace(on: false, mode: .maxDecay))
    // Without the markers it would be Trace 2's, in Max Hold here: left alone.
    XCTAssertEqual(keeper.decay(hidden: true, keeping: nil, for: "a test"), .leftAlone(.init(on: true, mode: .maxHold)))
  }

  /// The rule's switch reads, then sends from what it read: when the markers' commands move Max Decay in between (the
  /// person chose Labels a moment after a longer Peak hold time), it sends nothing, so it never puts Trace 3 back on
  /// after they turned it off.
  func testTheRulesSwitchSendsNothingAfterTheMarkersMovedMaxDecay() {
    let (keeper, sent) = standInKeeper(
      answering: replies(
        trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0", modes: ["OFF", "MAXH", "MAXD", "OFF"]))
    let answer = keeper.standIn!
    keeper.standIn = { commands in
      let reply = answer(commands)
      // The markers turned off while the switch read: queued through the gate, as the window queues them.
      if commands == AnalyzerSetup.read { keeper.layout.changing {} }
      return reply
    }
    XCTAssertEqual(keeper.decay(hidden: false, keeping: AnalyzerMarkers.holdTrace, for: "a test"), .superseded)
    XCTAssertEqual(sent.value, [AnalyzerSetup.read], "nothing sent after the read")
    // Worked out again after them: from what's known now.
    keeper.standIn = answer
    XCTAssertEqual(keeper.decay(hidden: false, keeping: AnalyzerMarkers.holdTrace, for: "a test"), .switched)
    XCTAssertEqual(sent.value.last, ["trace 3 view on", "trace 3 freeze off"])
  }

  /// A keeper that answers in place of the analyzer, its latest picture not a tinySA's screen (no panel to read, no
  /// wait for one), and what it was sent.
  private func standInKeeper(answering read: [String]) -> (SetupKeeper, LockedValue<[[String]]>) {
    let session = Session()
    session.recorder.add(Snapshot(width: 8, height: 8, pixels: Array(repeating: 0xFF00_0000, count: 64)), at: Date())
    let keeper = SetupKeeper(session: session)
    let sent = LockedValue<[[String]]>([])
    keeper.standIn = { commands in
      sent.value.append(commands)
      return .success(commands == AnalyzerSetup.read ? read : commands.map { _ in "" })
    }
    return (keeper, sent)
  }

  /// Peaks › Labels to a Peak hold time of 30 s and back to 10 minutes: Trace 2 hidden, then shown, by its view alone.
  /// The keeper follows what it sent. A Trace 2 that isn't in Max Decay was set on purpose and is left alone.
  func testTheRulesSwitchHidesAndShowsOnlyAMaxDecayTraceTwo() {
    let (keeper, sent) = standInKeeper(
      answering: replies(trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0", modes: ["OFF", "MAXD", "OFF", "OFF"]))
    // Not known yet: read first.
    XCTAssertEqual(keeper.decay(hidden: true, keeping: nil, for: "a test"), .switched)
    XCTAssertEqual(sent.value, [AnalyzerSetup.read, ["trace 2 freeze off", "trace 2 view off"]])
    XCTAssertEqual(keeper.state.traces?[2], AnalyzerTraces.Trace(on: false, mode: .maxDecay))
    XCTAssertFalse(keeper.isStale)
    sent.value = []
    XCTAssertEqual(keeper.decay(hidden: true, keeping: nil, for: "a test"), .already)
    XCTAssertEqual(sent.value, [], "known and fresh: nothing sent, nothing read")
    XCTAssertEqual(keeper.decay(hidden: false, keeping: nil, for: "a test"), .switched)
    XCTAssertEqual(sent.value, [["trace 2 view on", "trace 2 freeze off"]])
    XCTAssertEqual(keeper.state.traces?[2], AnalyzerTraces.Trace(on: true, mode: .maxDecay))

    // Trace 2 in Max Hold, set on purpose: left as it is.
    let (own, ownSent) = standInKeeper(
      answering: replies(trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0", modes: ["OFF", "MAXH", "OFF", "OFF"]))
    XCTAssertEqual(own.decay(hidden: true, keeping: nil, for: "a test"), .leftAlone(.init(on: true, mode: .maxHold)))
    XCTAssertEqual(ownSent.value, [AnalyzerSetup.read])

    // A keypad open refuses it: said, and what's known read again before it's relied on.
    let (keypad, _) = standInKeeper(answering: [])
    keypad.know(
      AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false),
      stale: false)
    keypad.standIn = { commands in .success(commands.map { _ in "keypad active" }) }
    guard case .failed(let reason) = keypad.decay(hidden: true, keeping: nil, for: "a test") else {
      return XCTFail("refused")
    }
    XCTAssertTrue(reason.contains("keypad"), reason)
    XCTAssertTrue(keypad.isStale)
  }

  /// The Max Decay button's switch: `trace N view off|on` alone, so a Trace 2 the person froze stays frozen, on Trace 3
  /// while the tinySA's markers hold their peaks on Trace 2. Nothing else is sent, no `calc` above all (it restarts every
  /// trace's hold), and a trace in another mode is left as it is.
  func testTheButtonsSwitchSendsTheViewAlone() {
    let (keeper, sent) = standInKeeper(
      answering: replies(trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0", modes: ["OFF", "MAXD", "OFF", "OFF"]))
    XCTAssertEqual(keeper.decay(hidden: true, keeping: nil, viewOnly: true, for: "a test"), .switched)
    XCTAssertEqual(sent.value, [AnalyzerSetup.read, ["trace 2 view off"]])
    XCTAssertEqual(keeper.state.traces?[2], AnalyzerTraces.Trace(on: false, mode: .maxDecay))
    sent.value = []
    XCTAssertEqual(keeper.decay(hidden: false, keeping: nil, viewOnly: true, for: "a test"), .switched)
    XCTAssertEqual(sent.value, [["trace 2 view on"]])
    XCTAssertEqual(keeper.decay(hidden: false, keeping: nil, viewOnly: true, for: "a test"), .already)

    let (markers, markersSent) = standInKeeper(
      answering: replies(
        trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0\n3: dBm 10.0 10.0", modes: ["OFF", "MAXH", "MAXD", "OFF"]))
    XCTAssertEqual(
      markers.decay(hidden: true, keeping: AnalyzerMarkers.holdTrace, viewOnly: true, for: "a test"), .switched)
    XCTAssertEqual(markersSent.value, [AnalyzerSetup.read, ["trace 3 view off"]])

    let (averaged, averagedSent) = standInKeeper(
      answering: replies(trace: "1: dBm 10.0 10.0\n2: dBm 10.0 10.0", modes: ["OFF", "A16", "OFF", "OFF"]))
    XCTAssertEqual(
      averaged.decay(hidden: true, keeping: nil, viewOnly: true, for: "a test"),
      .leftAlone(.init(on: true, mode: .average16)))
    XCTAssertEqual(averagedSent.value, [AnalyzerSetup.read])
  }

  /// A program's set-up (no window given) hides Trace 2 as the app's settings have it (`hidesDecay`), and says so in
  /// its reply's setUp; the window's own set-ups give theirs.
  func testAProgramsSetUpGoesByTheRule() {
    let (keeper, sent) = standInKeeper(answering: [])
    let shown = AnalyzerSetup.State(
      traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: false)
    keeper.know(shown, stale: false)
    keeper.hidesDecay = { true }
    let outcome = keeper.setUp([.trace2], mayRead: false, for: "a program's screenshot")
    XCTAssertEqual(sent.value, [["trace 2 freeze off", "trace 2 view off"]])
    XCTAssertEqual(outcome.fixedTitles, ["Trace 2: Max Decay, Hidden"])
    XCTAssertEqual(keeper.state.traces?[2], AnalyzerTraces.Trace(on: false, mode: .maxDecay))
    // Again: as recommended, nothing sent.
    sent.value = []
    XCTAssertEqual(keeper.setUp([.trace2], mayRead: false, for: "a program's screenshot"), SetupKeeper.Outcome())
    XCTAssertEqual(sent.value, [])
    // The window's own, with a longer hold: shown again, whatever the settings' closure says.
    let back = keeper.setUp([.trace2], hidingDecay: false, mayRead: false, for: "Reset")
    XCTAssertEqual(sent.value, [["trace 2 view on", "trace 2 freeze off"]])
    XCTAssertEqual(back.fixedTitles, ["Trace 2: Max Decay"])
  }

  /// The app's markers put back off with their held trace 2: each marker back on trace 1 once it's off, Trace 2 back
  /// in Max Decay and Trace 3 off. The set-up follows the commands without taking `marker N trace 1` for a marker
  /// turned on (the firmware's `marker N trace M` only sets its trace): none on, the traces as recommended. A hold on
  /// Trace 3 from before 1.7.0 goes back the same way.
  func testPuttingTheMarkersBackOnTraceOneTurnsNoneOn() {
    var traces = AnalyzerTraces.State(AnalyzerTraces.suggested)
    traces[2] = AnalyzerTraces.Trace(on: true, mode: .maxHold)
    traces[3] = AnalyzerTraces.Trace(on: true, mode: .maxDecay)
    let held = AnalyzerSetup.State(traces: traces, markers: [1, 2, 3], paused: false)
    let off = AnalyzerMarkers.off(holding: AnalyzerMarkers.holdTrace)
    let after = AnalyzerSetup.assuming(held, after: off)
    XCTAssertEqual(after.markers, [])
    XCTAssertEqual(after.traces, AnalyzerTraces.State(AnalyzerTraces.suggested))
    XCTAssertTrue(AnalyzerSetup.differences(after, items: [.trace2, .trace3, .markers]).isEmpty)
    var former = AnalyzerTraces.State(AnalyzerTraces.suggested)
    former[3] = AnalyzerTraces.Trace(on: true, mode: .maxHold)
    XCTAssertEqual(
      AnalyzerSetup.assuming(
        AnalyzerSetup.State(traces: former, markers: [1], paused: false),
        after: AnalyzerMarkers.off(holding: AnalyzerMarkers.formerHoldTrace)
      ).traces, AnalyzerTraces.State(AnalyzerTraces.suggested))
    let none = AnalyzerSetup.State(traces: traces, markers: [], paused: false)
    XCTAssertEqual(AnalyzerSetup.assuming(none, after: ["marker 1 trace 1", "marker 8 trace 1"]).markers, [])
    XCTAssertNotEqual(SetupKeeper.following("marker 1 trace 1", ours: true), .known, "not a marker turned on")

    let keeper = SetupKeeper(session: Session())
    keeper.know(held, stale: false)
    keeper.followed(off, ours: true)
    XCTAssertEqual(keeper.state.markers, [])
    XCTAssertEqual(keeper.state.traces?[3].on, false)
    XCTAssertEqual(keeper.state.traces?[2], AnalyzerTraces.Trace(on: true, mode: .maxDecay))
  }
}
