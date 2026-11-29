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
}
