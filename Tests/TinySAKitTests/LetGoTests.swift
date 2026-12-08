import XCTest

@testable import TinySAKit

/// The session's let-go as the app quits (`Session.beforeLetGo`, after `stop`), on the stand-in analyzer
/// (scripts/standin-analyzer.py) with its live screen on: every line answered and run before the port closes. Measured
/// on a tinySA Ultra+ with v1.4-345 before this: written and left at once (the wait for each reply broken off by the
/// quit), and the reference level stayed set by hand after the app was gone. It runs in real time for about 10
/// seconds, so it's run by hand: `TINYSA_SCREEN_LETGO_CHECK=1 swift test --filter LetGoTests`.
final class LetGoTests: XCTestCase {
  func testEveryLetGoLineIsAnsweredAsTheAppQuits() throws {
    guard ProcessInfo.processInfo.environment["TINYSA_SCREEN_LETGO_CHECK"] == "1" else {
      throw XCTSkip("10 seconds in real time: TINYSA_SCREEN_LETGO_CHECK=1 runs it")
    }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let script = repo.appendingPathComponent("scripts/standin-analyzer.py").path
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("letgo-\(UUID().uuidString)")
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
      "-I", script, portFile, log, "--trace", "busy", "--rate", "600000", "--measure", "0.4",     ]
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
    let lines = ["trace reflevel auto", "trace 2 value 17 -95.00", "marker 1 tracking on", "marker 2 tracking on"]
    let answered = LockedValue<[Bool]>([])
    session.beforeLetGo = { send in
      for line in lines { answered.value.append(send(line)) }
    }
    session.start()
    let connected = Date() + 15
    while !session.status.controllable, Date() < connected { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(session.status.controllable, "live on the stand-in: \(session.status)")
    Thread.sleep(forTimeInterval: 2)  // the live screen drawing sweeps
    let quit = Date()
    session.stop(timeout: 6)
    XCTAssertLessThan(Date().timeIntervalSince(quit), 6, "let go within the quit's time")
    XCTAssertEqual(answered.value, [true, true, true, true])
    let seen = (try? String(contentsOfFile: log, encoding: .utf8))?.split(separator: "\n").compactMap {
      ((try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any])?["command"] as? String
    } ?? []
    for line in lines { XCTAssertTrue(seen.contains(line), "\(line) reached the stand-in") }
  }
}
