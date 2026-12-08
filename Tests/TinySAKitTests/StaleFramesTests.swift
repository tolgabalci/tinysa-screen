import XCTest

@testable import TinySAKit

/// Pictures just after the live screen comes back from a pause go on as they come, marked while the copy of the screen
/// may be stale (`Snapshot.levelsMayBeStale`), on the stand-in analyzer (scripts/standin-analyzer.py). A number keypad
/// that opens right after (as a touch opens FREQUENCY › CENTER's) is drawn once and nothing after it, so a picture
/// dropped then was gone until the keypad closed: recordings, GIFs and the window kept the graph from before. It runs in
/// real time for about 15 seconds, so it's run by hand: `TINYSA_SCREEN_STALE_CHECK=1 swift test --filter
/// StaleFramesTests`.
final class StaleFramesTests: XCTestCase {
  func testAKeypadOpenedJustAfterAResumeIsPictured() throws {
    guard ProcessInfo.processInfo.environment["TINYSA_SCREEN_STALE_CHECK"] == "1" else {
      throw XCTSkip("15 seconds in real time: TINYSA_SCREEN_STALE_CHECK=1 runs it")
    }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let script = repo.appendingPathComponent("scripts/standin-analyzer.py").path
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("stale-\(UUID().uuidString)")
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
    standin.arguments = [
      "-I", script, portFile, log, "--trace", "busy", "--rate", "600000", "--measure", "0.4", "--number-keypad",
      "--keypad-stops-sweeps",
    ]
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
    let frames = LockedValue<[(time: Date, keypad: Bool, stale: Bool)]>([])
    let token = session.onFrame { snapshot, time in
      let keypad = ScreenState.of(snapshot).isKeypad
      frames.value.append((time, keypad, snapshot.levelsMayBeStale))
    }
    defer { session.removeFrameHandler(token) }
    session.start()
    defer { session.stop() }
    let connected = Date() + 15
    while !session.status.controllable, Date() < connected { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(session.status.controllable, "live on the stand-in: \(session.status)")
    Thread.sleep(forTimeInterval: 2)

    // A command the paused way (the live screen off for it, then back on), and the keypad opening right as the live
    // screen is back (the stand-in's `refresh on`), as a touch would open it.
    let sent = Date().timeIntervalSince1970
    guard case .success = session.send(["calc 2 maxh"], timeout: 10) else { return XCTFail("calc 2 maxh") }
    func refreshedOn() -> Bool {
      let lines = (try? String(contentsOfFile: log, encoding: .utf8))?.split(separator: "\n") ?? []
      return lines.contains { line in
        guard let entry = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return false }
        return entry["command"] as? String == "refresh on" && (entry["t"] as? Double ?? 0) > sent
      }
    }
    let waited = Date() + 5
    while !refreshedOn(), Date() < waited { Thread.sleep(forTimeInterval: 0.02) }
    XCTAssertTrue(refreshedOn(), "the live screen back on")
    let resumed = Date()
    kill(standin.processIdentifier, SIGUSR2)
    Thread.sleep(forTimeInterval: 5)
    let after = frames.value.filter { $0.time > resumed }
    XCTAssertTrue(after.contains { $0.keypad }, "the keypad pictured: \(after.map { ($0.keypad, $0.stale) })")
    XCTAssertLessThan(
      after.first.map { $0.time.timeIntervalSince(resumed) } ?? 99, 1.5, "a picture within a moment of the resume")
    kill(standin.processIdentifier, SIGUSR2)  // closed
    Thread.sleep(forTimeInterval: 2)
    XCTAssertTrue(frames.value.contains { $0.time > resumed + 5 && !$0.keypad }, "the graph again")
  }
}
