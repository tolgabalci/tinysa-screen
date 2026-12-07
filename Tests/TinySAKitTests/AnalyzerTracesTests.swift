import XCTest

@testable import TinySAKit

/// The analyzer's traces: read from its answers (as a tinySA Ultra+ on firmware v1.4-333 gave them), the
/// commands that change them, and the state those commands leave.
final class AnalyzerTracesTests: XCTestCase {
  private let usage = "usage: calc [{trace#}] off|minh|maxh|maxd|aver4|aver16|aver|quasi|log|lin"

  private func replies(_ trace: String, _ modes: [String]) -> [String] {
    [trace] + modes.map { usage + "\n" + $0 }
  }

  func testTheStateFromTheAnalyzersAnswers() throws {
    // As a tinySA had it after changes made on it: only trace 4 on, in a table; trace 2's Max Decay kept, hidden.
    let state = try XCTUnwrap(
      AnalyzerTraces.state(from: replies("4: dBm 90.000000000 10.000000000", ["OFF", "MAXD", "OFF", "TABLE"])))
    XCTAssertEqual(state[1], AnalyzerTraces.Trace(on: false, mode: .live))
    XCTAssertEqual(state[2], AnalyzerTraces.Trace(on: false, mode: .maxDecay))
    XCTAssertEqual(state[3], AnalyzerTraces.Trace(on: false, mode: .live))
    XCTAssertEqual(state[4], AnalyzerTraces.Trace(on: true, mode: .other("TABLE")))
    XCTAssertFalse(state[1].live)
    XCTAssertEqual(state[4].mode?.name, "Table")
    XCTAssertEqual(state[4].mode?.analyzerName, "TABLE→TRACE")
    XCTAssertNil(state[4].mode?.command, "set only at the analyzer")

    let usual = try XCTUnwrap(
      AnalyzerTraces.state(
        from: replies("1: dBm 10.000000000 10.000000000 \r\n2: dBm 10.000000000 10.000000000 ", ["OFF", "MAXD", "OFF", "OFF"])))
    XCTAssertTrue(usual[1].live)
    XCTAssertEqual(usual[2], AnalyzerTraces.Trace(on: true, mode: .maxDecay))
    XCTAssertTrue(AnalyzerTraces.isSetUp(usual))
    XCTAssertFalse(AnalyzerTraces.isSetUp(state))
  }

  func testEveryModesWordAsTheAnalyzerAnswersIt() {
    // `calc 3 <mode>` then `calc 3` on the tinySA: aver4 is answered with a space before it, aver16 as A16.
    let answers: [(String, AnalyzerTraces.Mode)] = [
      ("OFF", .live), ("MINH", .minHold), ("MAXH", .maxHold), ("MAXD", .maxDecay), (" AVER4", .average4),
      ("A16", .average16), ("AVER", .average), ("QUASI", .quasiPeak),
    ]
    for (answer, mode) in answers {
      XCTAssertEqual(AnalyzerTraces.Mode(answer: answer), mode, answer)
      XCTAssertEqual(mode.command.flatMap { AnalyzerTraces.Mode(command: $0) }, mode, "set by its own word")
    }
    XCTAssertEqual(Set(AnalyzerTraces.Mode.offered.compactMap(\.command)).count, 8, "each the console can set")
    XCTAssertNil(AnalyzerTraces.Mode(answer: usage), "a usage line isn't a mode")
    XCTAssertNil(AnalyzerTraces.Mode(answer: " "))
  }

  func testAnswersThatArentTheAnalyzersAreNoState() {
    XCTAssertNil(AnalyzerTraces.state(from: ["", "OFF", "OFF", "OFF", "OFF"]), "no usage first: not calc's answers")
    XCTAssertNil(AnalyzerTraces.state(from: replies("", ["OFF", "OFF", "OFF"])), "one missing")
    let unknown = AnalyzerTraces.state(from: replies("1: dBm 10.0 10.0", ["", "OFF", "OFF", "OFF"]))
    XCTAssertNotNil(unknown)
    XCTAssertEqual(unknown?[1], AnalyzerTraces.Trace(on: true, mode: nil), "its usage alone: on, its mode not known")
    XCTAssertFalse(unknown?[1].live ?? true)
    XCTAssertEqual(unknown?[1].description, "on")
  }

  func testTheCommandsThatShowATrace() {
    XCTAssertEqual(AnalyzerTraces.show(2, .maxDecay), ["trace 2 view on", "trace 2 freeze off", "calc 2 maxd"])
    XCTAssertEqual(AnalyzerTraces.traceOneLive, ["trace 1 view on", "trace 1 freeze off", "calc 1 off"])
    XCTAssertEqual(AnalyzerTraces.show(4, .other("TABLE")), [], "only the analyzer sets a table")
    XCTAssertEqual(AnalyzerTraces.off(3), ["trace 3 view off"])
    XCTAssertTrue(AnalyzerTraces.Mode.maxHold.holds)
    XCTAssertFalse(AnalyzerTraces.Mode.live.holds)
  }

  func testSettingUpSendsOnlyWhatDiffers() throws {
    // Not known: everything.
    XCTAssertEqual(
      AnalyzerTraces.setUp(from: nil),
      [
        "trace 1 view on", "trace 1 freeze off", "calc 1 off",
        "trace 2 view on", "trace 2 freeze off", "calc 2 maxd",
        "calc 3 off", "trace 3 freeze off", "trace 3 view off",
        "calc 4 off", "trace 4 freeze off", "trace 4 view off",
      ])
    // As found: trace 2's decay isn't started over (it's in Max Decay, only hidden); trace 4 back to live, off.
    let found = try XCTUnwrap(
      AnalyzerTraces.state(from: replies("4: dBm 90.000000000 10.000000000", ["OFF", "MAXD", "OFF", "TABLE"])))
    let commands = AnalyzerTraces.setUp(from: found)
    XCTAssertEqual(
      commands,
      [
        "trace 1 view on", "trace 1 freeze off",
        "trace 2 view on", "trace 2 freeze off",
        "trace 3 freeze off",
        "calc 4 off", "trace 4 freeze off", "trace 4 view off",
      ])
    let after = try XCTUnwrap(AnalyzerTraces.applying(commands, to: found))
    XCTAssertTrue(AnalyzerTraces.isSetUp(after), "what the commands leave is the set-up")
    // Trace 3 held by the analyzer's markers: left as it is, and not counted.
    var held = after
    held[3] = AnalyzerTraces.Trace(on: true, mode: .maxHold)
    XCTAssertFalse(AnalyzerTraces.isSetUp(held))
    XCTAssertTrue(AnalyzerTraces.isSetUp(held, keeping: 3))
    XCTAssertFalse(AnalyzerTraces.setUp(from: nil, keeping: 3).contains { $0.contains(" 3 ") })
  }

  /// The owner's rule (2026-12-07): Trace 2 is hidden only while peaks are kept (Peak hold, or the tinySA's own
  /// markers) and Peak hold time is under a minute. A minute or more, until cleared (0), or no peaks kept: shown.
  func testTraceTwoIsHiddenOnlyWhilePeaksAreKeptForUnderAMinute() {
    for seconds in [10, 30, 59] {
      XCTAssertTrue(AnalyzerTraces.hidesTraceTwo(peaksKept: true, holdSeconds: seconds), "\(seconds) s")
      XCTAssertFalse(AnalyzerTraces.hidesTraceTwo(peaksKept: false, holdSeconds: seconds), "\(seconds) s, no peaks")
    }
    for seconds in [60, 120, 600, 24 * 3600, 0] {
      XCTAssertFalse(AnalyzerTraces.hidesTraceTwo(peaksKept: true, holdSeconds: seconds), "\(seconds) s")
    }
    XCTAssertFalse(AnalyzerTraces.hidesTraceTwo(peaksKept: true, holdSeconds: -1), "not a hold time")
    XCTAssertEqual(AnalyzerTraces.suggested(hidingTraceTwo: false), AnalyzerTraces.suggested)
    XCTAssertEqual(
      AnalyzerTraces.suggested(hidingTraceTwo: true)[1], AnalyzerTraces.Trace(on: false, mode: .maxDecay),
      "hidden, still in Max Decay for data 1")
  }

  /// Hidden, Trace 2 keeps its Max Decay: only its view changes, so its decay isn't started over either way, and a
  /// Trace 2 that isn't in Max Decay is put in it, hidden. Its mode counts while it's hidden (programs read it), as
  /// an off Trace 3's doesn't.
  func testAHiddenTraceTwoKeepsItsMaxDecay() throws {
    let shown = AnalyzerTraces.State(AnalyzerTraces.suggested)
    let hidden = AnalyzerTraces.State(AnalyzerTraces.suggested(hidingTraceTwo: true))
    XCTAssertEqual(
      AnalyzerTraces.setUp(from: shown, only: [2], hidingTraceTwo: true), ["trace 2 freeze off", "trace 2 view off"])
    XCTAssertEqual(
      AnalyzerTraces.setUp(from: hidden, only: [2], hidingTraceTwo: false), ["trace 2 view on", "trace 2 freeze off"])
    XCTAssertEqual(
      AnalyzerTraces.applying(["trace 2 freeze off", "trace 2 view off"], to: shown), hidden, "followed, not read")
    XCTAssertEqual(
      AnalyzerTraces.setUp(from: nil, hidingTraceTwo: true),
      [
        "trace 1 view on", "trace 1 freeze off", "calc 1 off",
        "calc 2 maxd", "trace 2 freeze off", "trace 2 view off",
        "calc 3 off", "trace 3 freeze off", "trace 3 view off",
        "calc 4 off", "trace 4 freeze off", "trace 4 view off",
      ])
    XCTAssertTrue(AnalyzerTraces.isSetUp(hidden, hidingTraceTwo: true))
    XCTAssertFalse(AnalyzerTraces.isSetUp(shown, hidingTraceTwo: true))
    XCTAssertFalse(AnalyzerTraces.isSetUp(hidden), "with a longer hold it's shown")
    XCTAssertTrue(AnalyzerTraces.isSetUp(shown))
    // Off with its calculation off (the tinySA's defaults): not as recommended, put in Max Decay without showing it.
    var defaults = hidden
    defaults[2] = AnalyzerTraces.Trace(on: false, mode: .live)
    XCTAssertFalse(AnalyzerTraces.isSetUp(defaults, hidingTraceTwo: true))
    XCTAssertEqual(AnalyzerTraces.differs(defaults[2], 2, hidingTraceTwo: true), "Trace 2 is off with CALC OFF")
    XCTAssertEqual(
      AnalyzerTraces.setUp(from: defaults, only: [2], hidingTraceTwo: true), ["calc 2 maxd", "trace 2 freeze off"])
    var maxHold = hidden
    maxHold[2] = AnalyzerTraces.Trace(on: false, mode: .maxHold)
    XCTAssertEqual(AnalyzerTraces.differs(maxHold[2], 2, hidingTraceTwo: true), "Trace 2 is off in Max Hold")
    XCTAssertEqual(AnalyzerTraces.differs(shown[2], 2, hidingTraceTwo: true), "Trace 2 is on in Max Decay")
    XCTAssertEqual(AnalyzerTraces.differs(hidden[2], 2), "Trace 2 is off")
    // Its mode not read: not counted, as the set-up goes only by what's known.
    var unread = hidden
    unread[2] = AnalyzerTraces.Trace(on: false, mode: nil)
    XCTAssertTrue(AnalyzerTraces.isSetUp(unread, hidingTraceTwo: true))
    // An off Trace 3's mode still doesn't count.
    var three = hidden
    three[3] = AnalyzerTraces.Trace(on: false, mode: .maxHold)
    XCTAssertTrue(AnalyzerTraces.isSetUp(three, hidingTraceTwo: true))
    // Hidden, it's no held trace a clean start clears: nothing shown from before.
    XCTAssertNil(AnalyzerTraces.startOver(hidden))
  }

  func testCommandsAreFollowedOrTheTracesReadAgain() throws {
    let start = AnalyzerTraces.State(AnalyzerTraces.suggested)
    let markers = try XCTUnwrap(AnalyzerTraces.applying(AnalyzerMarkers.on(5, holding: true), to: start))
    XCTAssertEqual(markers[3], AnalyzerTraces.Trace(on: true, mode: .maxHold), "the markers' held trace")
    let off = try XCTUnwrap(AnalyzerTraces.applying(AnalyzerMarkers.off(holding: true), to: markers))
    XCTAssertEqual(off, start)
    XCTAssertEqual(
      AnalyzerTraces.applying(["calc 1 maxh", "calc 1 log", "trace 1 value", "trace 1 freeze on"], to: start)?[1],
      AnalyzerTraces.Trace(on: true, mode: .maxHold))
    // Not followed: read again.
    for line in ["calc maxh", "menu 5 2", "trace 1 copy 2", "recall 1"] {
      XCTAssertNil(AnalyzerTraces.applying([line], to: start), line)
    }
    XCTAssertEqual(
      AnalyzerTraces.applying(["menu", "calc 2", "trace", "calc log", "menu 1", "menu 6 2"], to: start), start,
      "reads, a menu closed, PAUSE, the waterfall")
    // Which of a program's commands may change them.
    for line in ["calc 1 maxh", "trace 2 view off", "menu 5 1 2", "calc aver", "recall 0"] {
      XCTAssertTrue(AnalyzerTraces.mayChange(line), line)
    }
    for line in ["calc 1", "trace", "menu", "menu 1", "menu 6 2", "data 2", "marker 1 on", "sweep", "trace 3 value"] {
      XCTAssertFalse(AnalyzerTraces.mayChange(line), line)
    }
  }

  /// A clean start sends `calc N` with trace N's own mode, Trace 2's first: the firmware takes it as a clear, and its
  /// next sweep starts every trace's hold over. No mode changes, so what's known stays as it was.
  func testACleanStartClearsWithEachTracesOwnMode() {
    func state(_ traces: [(Bool, AnalyzerTraces.Mode)]) -> AnalyzerTraces.State {
      AnalyzerTraces.State(traces.map { AnalyzerTraces.Trace(on: $0.0, mode: $0.1) })
    }
    let recommended = AnalyzerTraces.State(AnalyzerTraces.suggested)
    XCTAssertEqual(AnalyzerTraces.holding(recommended), [2])
    XCTAssertEqual(AnalyzerTraces.startOver(recommended), "calc 2 maxd")
    let maxHold = state([(true, .live), (true, .maxHold), (false, .live), (false, .live)])
    XCTAssertEqual(AnalyzerTraces.startOver(maxHold), "calc 2 maxh", "--no-reset keeps Max Hold")
    // Trace 2 live, Trace 3 holding: Trace 2's own word all the same, which clears Trace 3 with every other.
    let threeHolds = state([(true, .live), (true, .live), (true, .maxHold), (false, .live)])
    XCTAssertEqual(AnalyzerTraces.holding(threeHolds), [3])
    XCTAssertEqual(AnalyzerTraces.startOver(threeHolds), "calc 2 off")
    let table = state([(true, .live), (true, .other("TABLE")), (true, .average16), (true, .maxDecay)])
    XCTAssertEqual(AnalyzerTraces.holding(table), [3, 4], "a table isn't a hold")
    XCTAssertEqual(AnalyzerTraces.startOver(table), "calc 1 off", "a table can't be set from the console")
    // Nothing shown holds anything (a hidden Max Decay doesn't show): nothing to send.
    let hidden = state([(true, .live), (false, .maxDecay), (false, .live), (false, .live)])
    XCTAssertEqual(AnalyzerTraces.holding(hidden), [])
    XCTAssertNil(AnalyzerTraces.startOver(hidden))
    for known in [recommended, maxHold, threeHolds, table] {
      let command = AnalyzerTraces.startOver(known)!
      XCTAssertEqual(AnalyzerTraces.applying([command], to: known), known, command)
    }
  }
}
