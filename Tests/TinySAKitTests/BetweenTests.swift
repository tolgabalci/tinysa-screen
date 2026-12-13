import XCTest

@testable import TinySAKit

/// The app's own lines for the sweep thread sent together as a sweep's drawing begins (`Session.between`), on the
/// stand-in analyzer (scripts/standin-analyzer.py) with a made-up busy band and Trace 2 in Max Hold: each line's reply
/// comes back, a write is in the read after it, and no sweep is cut. It runs in real time for about 15 seconds, so it's
/// run by hand: `TINYSA_SCREEN_BETWEEN_CHECK=1 swift test --filter BetweenTests`.
final class BetweenTests: XCTestCase {
  func testLinesSentTogetherWithADrawing() throws {
    guard ProcessInfo.processInfo.environment["TINYSA_SCREEN_BETWEEN_CHECK"] == "1" else {
      throw XCTSkip("15 seconds in real time: TINYSA_SCREEN_BETWEEN_CHECK=1 runs it")
    }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let script = repo.appendingPathComponent("scripts/standin-analyzer.py").path
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("between-\(UUID().uuidString)")
    let home = folder.appendingPathComponent("home")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let saved = Integration.home
    Integration.home = home
    defer { Integration.home = saved }
    let portFile = folder.appendingPathComponent("port").path
    let log = folder.appendingPathComponent("standin.log").path
    let standin = Process()
    standin.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    standin.arguments = ["-I", script, portFile, log, "--trace", "busy", "--rate", "600000", "--measure", "0.4"]
    standin.standardOutput = FileHandle.nullDevice
    try standin.run()
    defer {
      standin.terminate()
      standin.waitUntilExit()
    }
    var path: String?
    let ready = Date() + 10
    while path == nil, Date() < ready {
      path = (try? String(contentsOfFile: portFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
      if path?.isEmpty != false {
        path = nil
        Thread.sleep(forTimeInterval: 0.05)
      }
    }
    let port = try XCTUnwrap(path, "the stand-in's port")
    let session = Session()
    session.devices = { [Device(path: port, product: "tinySA4", serialNumber: "stand-in")] }
    session.portUsers = { _ in [] }
    session.start()
    defer { session.stop() }
    let connected = Date() + 15
    while !session.status.controllable, Date() < connected { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(session.status.controllable, "live on the stand-in: \(session.status)")
    guard case .success = session.send(["calc 2 maxh"], timeout: 10) else { return XCTFail("calc 2 maxh") }
    Thread.sleep(forTimeInterval: 3)  // a few sweeps held
    let from = (try? String(contentsOfFile: log, encoding: .utf8))?.split(separator: "\n").count ?? 0

    // The markers' read as HeldMarkers sends it: a shell line (`status`) after the sweep thread's comes back after
    // them, in order (build 638: the stand-in answered it first, and no read of tinySA Markers came back whole).
    let read = session.between(["sweep", "calc 2", "data 1", "trace", "status"], timeout: 10)
    let replies = try read.get()
    XCTAssertEqual(replies.count, 5)
    XCTAssertTrue(replies[3].hasPrefix("1: dBm"), "trace: \(replies[3])")
    XCTAssertEqual(replies[4], "Resumed")
    XCTAssertEqual(MarkerPlacement.Span(reply: replies[0]), .init(start: 902_000_000, stop: 928_000_000, points: 450))
    XCTAssertEqual(replies[1].split(whereSeparator: \.isNewline).last.map(String.init), "MAXH")
    XCTAssertEqual(LevelHold.levels(replies[2])?.count, 450)

    // Twenty points written, then read in the same drawing: there before the next sweep holds anything.
    let writes = (100..<120).map { RollingHold.Write(point: $0, level: -120).command(trace: 2) }
    let written = try session.between(writes + ["data 1"], timeout: 10).get()
    XCTAssertEqual(Array(written.prefix(20)), Array(repeating: "", count: 20))
    let levels = try XCTUnwrap(LevelHold.levels(written[20]))
    XCTAssertEqual(Array(levels[100..<120]), Array(repeating: -120, count: 20))
    XCTAssertGreaterThan(levels[99], -100)
    // A sweep later, Max Hold has taken the live levels there again.
    Thread.sleep(forTimeInterval: 1.5)
    let after = try XCTUnwrap(LevelHold.levels(try session.between(["data 1"], timeout: 10).get()[0]))
    XCTAssertGreaterThan(after[110], -100)

    // The probe (`RollingHold.Batch`): written under anything measured, and read after a later drawing, Max Hold has the
    // next sweep's level there again.
    let probe = session.between(["trace 2 value 0 -150.00"], timeout: 10, unchangedSince: nil)
    let probed = try XCTUnwrap(probe.drawing)
    let check = session.between(["data 1"], timeout: 10, unchangedSince: nil)
    XCTAssertGreaterThan(try XCTUnwrap(check.drawing), probed, "a later drawing")
    XCTAssertGreaterThan(try XCTUnwrap(LevelHold.levels(try check.result.get()[0]))[0], -149)

    // Writes worked out from a read are refused once a setting may have changed since (a span set, the app's own
    // commands, a program's): nothing sent.
    let (_, changes, _) = session.between(["data 1"], timeout: 10, unchangedSince: nil)
    XCTAssertEqual(session.between(["trace 2 value 5 -120.00"], timeout: 10, unchangedSince: changes).changes, changes)
    // The Ref level hold's commands keep the traces: not counted, the writes still taken.
    guard case .success = session.send(["trace reflevel 20"], timeout: 10) else { return XCTFail("trace reflevel 20") }
    guard case .success = session.send(["trace reflevel auto"], timeout: 10) else { return XCTFail("reflevel auto") }
    XCTAssertEqual(session.settingsChangeCount, changes)
    XCTAssertEqual(session.between(["trace 2 value 5 -120.00"], timeout: 10, unchangedSince: changes).changes, changes)
    guard case .success = session.send(["calc 2 maxh"], timeout: 10) else { return XCTFail("calc 2 maxh again") }
    let refused = session.between(["trace 2 value 6 -120.00"], timeout: 10, unchangedSince: changes)
    guard case .failure(.unavailable(let why)) = refused.result else { return XCTFail("not refused: \(refused)") }
    XCTAssertTrue(why.contains("settings changed"), why)
    XCTAssertGreaterThan(refused.changes, changes)

    let events = try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n").dropFirst(from).compactMap {
      (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any]
    }
    // (The test's own `calc 2 maxh` and `trace reflevel` go the paused way, and may cut the sweep under way.)
    let cut = events.filter { event in
      let command = event["command"] as? String ?? ""
      return event["event"] as? String == "cut" && !command.hasPrefix("calc") && !command.hasPrefix("trace reflevel")
    }
    XCTAssertEqual(cut.count, 0, "sweeps cut: \(cut)")
    // Each taken as the drawing went on, and run after it.
    let writesSeen = events.filter { ($0["command"] as? String)?.hasPrefix("trace 2 value") == true }
    XCTAssertEqual(
      writesSeen.filter { $0["mode"] as? String == "drawing" }.count, 23,
      "20, the probe, one unchanged since, and one after the reference level's commands")
    XCTAssertEqual(writesSeen.filter { $0["mode"] as? String == "after-drawing" }.count, 23)
    XCTAssertFalse(writesSeen.contains { ($0["command"] as? String)?.hasPrefix("trace 2 value 6 ") == true })
  }
}
