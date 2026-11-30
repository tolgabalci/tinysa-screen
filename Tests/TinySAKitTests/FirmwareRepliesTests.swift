import XCTest

@testable import TinySAKit

/// The real replies of a tinySA Ultra+ (ZS406) on firmware v1.4-333 to the commands programs read it with, recorded
/// at the bench on 2026-11-29 (Fixtures/firmware-v1.4-333): each is a reply, not a refusal, but the bare `correction`
/// (its usage alone); the setting reads give their values; the span, the version and the status read as tinySA Screen
/// reads them.
final class FirmwareRepliesTests: XCTestCase {
  func reply(_ command: String) throws -> String {
    let url = try XCTUnwrap(
      Bundle.module.url(forResource: command, withExtension: "txt", subdirectory: "Fixtures/firmware-v1.4-333"))
    return try String(contentsOf: url, encoding: .utf8)
  }

  func testTheFirmwaresRepliesReadRight() throws {
    let reads = [
      "version", "info", "sweep", "frequencies", "rbw", "attenuate", "ext_gain", "sweeptime", "leveloffset", "marker",
      "trace", "vbat", "status",
    ]
    for command in reads {
      XCTAssertNil(AnalyzerConsole.refusal(try reply(command), to: command), command)
    }
    XCTAssertEqual(AnalyzerConsole.refusal(try reply("correction"), to: "correction")?.code, .refused, "its usage alone")

    let values = ["rbw": "300kHz", "attenuate": "0", "ext_gain": "-20.0", "sweeptime": "535ms"]
    for command in reads {
      XCTAssertEqual(Automation.value(of: try reply(command), to: command), values[command], command)
    }

    XCTAssertEqual(SweepRange(reply: try reply("sweep")), SweepRange(start: 902_000_000, stop: 928_000_000, points: 450))
    let frequencies = try reply("frequencies").split(whereSeparator: \.isNewline)
    XCTAssertEqual(frequencies.count, 450)
    XCTAssertEqual(frequencies.first, "902000000")
    let version = try XCTUnwrap(try reply("version").split(whereSeparator: \.isNewline).first.map(String.init))
    XCTAssertEqual(Session.shortVersion(version), "v1.4-333")
    XCTAssertEqual(try reply("info").split(whereSeparator: \.isNewline).first, "tinySA ULTRA+ ZS406")
    XCTAssertEqual(try reply("status").trimmingCharacters(in: .whitespacesAndNewlines), "Resumed")
  }

  /// A value v1.4-333 can't take is answered with the command's usage, and for a setting what it's set to, as its
  /// sources print them: `rbw` above 850 (the same reply as `rbw` alone), `attenuate` with two values, a `calc` it
  /// doesn't know, `sweep` with four numbers. Each a refusal, as the usage alone is (`data` alone, `data 7`). The
  /// command alone reading a setting, and a lone "?" asking for the usage, are replies.
  func testAValueItCantTakeIsRefused() throws {
    XCTAssertEqual(AnalyzerConsole.refusal(try reply("rbw"), to: "rbw 9999")?.code, .refused, "usage, then value")
    XCTAssertEqual(
      AnalyzerConsole.refusal(try reply("rbw"), to: "rbw 9999")?.reason,
      "The tinySA wants other arguments: usage: rbw 0.2..850|auto", "the usage named, not the value after it")
    XCTAssertEqual(AnalyzerConsole.refusal(try reply("attenuate"), to: "attenuate 1 2")?.code, .refused)
    let calc = "usage: calc [{trace#}] off|minh|maxh|maxd|aver4|aver16|aver|quasi|log|lin\r\nOFF\r\n"
    XCTAssertEqual(AnalyzerConsole.refusal(calc, to: "calc 1 nonsense")?.code, .refused)
    XCTAssertNil(AnalyzerConsole.refusal(calc, to: "calc"), "calc alone: its usage, then the trace's")
    XCTAssertNil(AnalyzerConsole.refusal(calc, to: "calc 2"), "a trace's calc read back: its usage, then the trace's")
    XCTAssertEqual(AnalyzerConsole.refusal(calc, to: "calc 9")?.code, .refused, "no trace 9")
    XCTAssertEqual(AnalyzerConsole.refusal(calc, to: "calc 2 nonsense")?.code, .refused)
    let sweep =
      "usage: sweep {start(Hz)} [stop(Hz)] [points]\r\n\tsweep {normal|precise|fast|noise|go|abort}\r\n"
      + "\tsweep {start|stop|center|span|cw} {freq(Hz)}\r\n"
    XCTAssertEqual(AnalyzerConsole.refusal(sweep, to: "sweep 1 2 3 4")?.code, .refused)
    XCTAssertNil(AnalyzerConsole.refusal(sweep, to: "sweep ?"), "asked for its usage")
    XCTAssertNil(AnalyzerConsole.refusal(try reply("rbw"), to: "rbw ?"))
    XCTAssertNil(AnalyzerConsole.refusal(try reply("rbw"), to: "rbw"))
    XCTAssertEqual(AnalyzerConsole.refusal("usage: data [0-2]\r\n", to: "data")?.code, .refused, "the usage alone")
    XCTAssertEqual(AnalyzerConsole.refusal("usage: data [0-2]\r\n", to: "data 7")?.code, .refused)
    XCTAssertNil(Automation.value(of: try reply("rbw"), to: "rbw 9999"), "no value for a refused setting")
  }
}
