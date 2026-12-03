import XCTest

@testable import TinySAKit

/// Quick clicks through a live session on the stand-in analyzer (scripts/standin-analyzer.py) whose USB keeps nothing
/// for a reader that stops reading (`--usb-buffer 0`). The tinySA looks for a touch only between its drawings, so a
/// session that stopped reading the live screen while it held a click down had the drawing wait, and the release came
/// before the tinySA looked: the click was lost (reported on the forum on 2026-12-02, on a Mac Studio). Every click
/// must be seen. It runs in real time for about half a minute, so it's run by hand:
/// `TINYSA_SCREEN_TAP_CHECK=1 swift test --filter TapTimingTests`.
final class TapTimingTests: XCTestCase {
  func testQuickClicksReachAnAnalyzerWhoseUSBKeepsNothing() throws {
    guard ProcessInfo.processInfo.environment["TINYSA_SCREEN_TAP_CHECK"] == "1" else {
      throw XCTSkip("half a minute in real time: TINYSA_SCREEN_TAP_CHECK=1 runs it")
    }
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let script = repo.appendingPathComponent("scripts/standin-analyzer.py").path
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tap-timing-\(UUID().uuidString)")
    let home = folder.appendingPathComponent("home")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let saved = Integration.home
    Integration.home = home  // the stand-in's session leaves the person's feed folder alone
    defer { Integration.home = saved }
    let portFile = folder.appendingPathComponent("port").path
    let log = folder.appendingPathComponent("standin.log").path

    // Whole sweeps (146 to 184 KB each) at 600 KB a second, measured for 0.3 s: most of the time is spent drawing.
    let standin = Process()
    standin.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    standin.arguments = [
      "-I", script, portFile, log, "--whole-sweeps", "--measure", "0.3", "--rate", "600000", "--usb-buffer", "0",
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

    // Only the stand-in: never a tinySA on USB.
    let session = Session()
    session.devices = { [Device(path: port, product: "tinySA4", serialNumber: "stand-in")] }
    session.portUsers = { _ in [] }
    session.start()
    defer { session.stop() }
    let connected = Date() + 15
    while !session.status.controllable, Date() < connected { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(session.status.controllable, "live on the stand-in: \(session.status)")
    Thread.sleep(forTimeInterval: 2)  // a few sweeps drawn

    // A click on the graph's middle, the button down a tenth of a second, then another a second or two later.
    let clicks = 12
    for _ in 0..<clicks {
      session.touch(x: 240, y: 160)
      Thread.sleep(forTimeInterval: 0.1)
      session.release(x: 240, y: 160)
      Thread.sleep(forTimeInterval: 1 + Double.random(in: 0...0.9))
    }
    Thread.sleep(forTimeInterval: 2)  // the last release sent

    let events = try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n").compactMap {
      (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any]
    }
    let seen = events.filter { $0["event"] as? String == "touch seen" }.count
    let lost = events.filter { $0["event"] as? String == "touch lost" }
    XCTAssertEqual(lost.count, 0, "clicks lost: \(lost)")
    XCTAssertEqual(seen, clicks, "clicks the stand-in saw")
  }
}
