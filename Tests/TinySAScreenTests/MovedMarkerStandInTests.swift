import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// A marker moved at the tinySA just before the app places the markers again stays where the person put it, on the
/// stand-in analyzer (scripts/standin-analyzer.py) with a busy band. The app looked for a moved marker only a second or
/// more after a placement, so on a band where peaks come and go, placed every second or two, it put the marker back on a
/// peak (1.9.0 and before, found 2026-12-25). Half a minute in real time, so in the on-demand suite:
/// `scripts/scenarios.sh markers`.
final class MovedMarkerStandInTests: XCTestCase {
  @MainActor func testAMarkerMovedJustBeforeAPlacementStays() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh markers")
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("moved-\(UUID().uuidString.prefix(8))")
    let home = folder.appendingPathComponent("home")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let saved = Integration.home
    Integration.home = home
    defer { Integration.home = saved }
    let portFile = folder.appendingPathComponent("port").path
    let standin = Process()
    standin.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    standin.arguments = [
      "-I", repo.appendingPathComponent("scripts/standin-analyzer.py").path, portFile,
      folder.appendingPathComponent("standin.log").path, "--measure", "0.4", "--trace", "busy",
    ]
    standin.standardOutput = FileHandle.nullDevice
    try standin.run()
    defer {
      standin.terminate()
      standin.waitUntilExit()
    }
    func wait(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
      let by = Date() + seconds
      while Date() < by {
        if done() { return true }
        RunLoop.main.run(until: Date() + 0.05)
      }
      return done()
    }
    var port = ""
    XCTAssertTrue(
      wait(10) {
        port = ((try? String(contentsOfFile: portFile, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return !port.isEmpty
      }, "the stand-in's port")
    let path = port
    let session = Session()
    session.devices = { [Device(path: path, product: "tinySA4", serialNumber: "stand-in")] }
    session.portUsers = { _ in [] }
    session.start()
    defer { session.stop() }
    XCTAssertTrue(wait(15) { session.status.controllable }, "live on the stand-in: \(session.status)")

    let markers = HeldMarkers(session: session, activeMarker: ActiveMarker(session: session))
    markers.mayAct = { session.status.controllable }
    markers.maySend = { true }
    func settings(_ order: PeakLog.Order) -> HeldMarkers.Settings {
      HeldMarkers.Settings(window: nil, count: 5, rule: .standard, order: order)
    }
    _ = try session.console(AnalyzerMarkers.on(5, holdingOn: AnalyzerMarkers.holdTrace), timeout: 20).get()
    markers.trackingAgain()
    markers.run(settings(.level))
    defer { markers.stop() }
    // The graph's labels are read first: Vision's first read by a new program compiles for a minute or so.
    XCTAssertTrue(wait(240) { (markers.placedMarkers?.markers.count ?? 0) >= 2 }, "placed on the peaks")

    let put: Int64 = 905_000_000
    for (round, order) in [PeakLog.Order.frequency, .level, .frequency].enumerated() {
      _ = wait(3) { false }
      _ = try session.console(["marker 1 \(put)"], timeout: 10).get()
      // Another order numbers the markers anew, so they're placed again at the next picture, marker 1 among them.
      markers.run(settings(order))
      XCTAssertTrue(wait(6) { markers.pinned.contains(1) }, "round \(round): taken for the person's")
      _ = wait(2) { false }
      let list = try session.console(["marker"], timeout: 10, reads: true).get().sent.first?.reply ?? ""
      let first = list.split(whereSeparator: \.isNewline).first { $0.hasPrefix("1 ") }
      XCTAssertEqual(first?.split(separator: " ").dropFirst(2).first, "\(put)", "round \(round): \(list)")
      markers.release(why: "test")
    }
  }
}
