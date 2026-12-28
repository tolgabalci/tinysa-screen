import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// MARKER › MODIFY MARKERS opens on the stand-in analyzer (scripts/standin-analyzer.py) after the app turned its last
/// marker off, where it locked up before 1.9.1, as a tinySA Ultra+ ZS406 on v1.4-345 did (found 2026-12-26). In real
/// time, so in the on-demand suite: `scripts/scenarios.sh markers`.
final class ActiveMarkerStandInTests: XCTestCase {
  private var folder = URL(fileURLWithPath: "/")
  private var standin = Process()
  private var session = Session()
  private var savedHome: URL!

  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh markers")
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("active-\(UUID().uuidString.prefix(8))")
    let home = folder.appendingPathComponent("home")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    savedHome = Integration.home
    Integration.home = home
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let portFile = folder.appendingPathComponent("port").path
    standin.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    standin.arguments = [
      "-I", repo.appendingPathComponent("scripts/standin-analyzer.py").path, portFile,
      folder.appendingPathComponent("standin.log").path, "--measure", "0.4", "--marker-drag",
    ]
    standin.standardOutput = FileHandle.nullDevice
    try standin.run()
    var port = ""
    XCTAssertTrue(
      wait(10) {
        port = ((try? String(contentsOfFile: portFile, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return !port.isEmpty
      }, "the stand-in's port")
    let path = port
    session.devices = { [Device(path: path, product: "tinySA4", serialNumber: "stand-in")] }
    session.portUsers = { _ in [] }
    session.start()
    XCTAssertTrue(wait(15) { self.session.status.controllable }, "live on the stand-in: \(session.status)")
  }

  override func tearDown() {
    session.stop(timeout: 6)
    if standin.isRunning {
      standin.terminate()
      standin.waitUntilExit()
    }
    if let savedHome { Integration.home = savedHome }
    if folder.path != "/" { try? FileManager.default.removeItem(at: folder) }
  }

  private func wait(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
    let by = Date() + seconds
    while Date() < by {
      if done() { return true }
      Thread.sleep(forTimeInterval: 0.02)
    }
    return done()
  }

  private var log: String { (try? String(contentsOf: folder.appendingPathComponent("standin.log"), encoding: .utf8)) ?? "" }

  /// Marker 1 on as after the tinySA is switched on: the set-up turns it off, and MODIFY MARKERS opens.
  func testModifyMarkersOpensAfterTheSetUp() throws {
    let keeper = SetupKeeper(session: session)
    _ = try session.console(["marker 1 on"], timeout: 10).get()
    XCTAssertNil(keeper.setUp([.markers], for: "the test").failure)
    XCTAssertEqual(try session.console(["marker"], timeout: 10, reads: true).get().sent.first?.reply, "")
    let opened = try session.console(["menu 7 1", "menu"], timeout: 30).get()
    XCTAssertNil(opened.stopped, opened.stopped?.reason ?? "")
    XCTAssertFalse(log.contains("locked up"), "MODIFY MARKERS locked it up")
  }

  /// Turned off as the app quits, nothing done since: done as it lets go, in under 2 seconds more.
  func testDoneAsTheAppQuits() throws {
    let marker = ActiveMarker(session: session)
    _ = session.onFrame { screen, _ in marker.seen(ScreenState.of(screen)) }
    session.beforeLetGo = { send in marker.lettingGo(send) }
    _ = try session.console(["marker 1 on"] + AnalyzerMarkers.off, timeout: 10).get()
    marker.lastOff(quietFor: ActiveMarker.quiet)
    XCTAssertTrue(wait(5) { marker.owed && !marker.due() })
    Thread.sleep(forTimeInterval: 2)  // pictures of the graph
    session.stop(timeout: 6)
    XCTAssertTrue(log.contains("marker deleted"), log.suffix(400).description)
    XCTAssertFalse(log.contains("locked up"))
  }

  /// Not under a menu, nor once a marker is about to come on: nothing sent, and owed until the graph shows.
  func testNothingSentWhereItMayNot() throws {
    let marker = ActiveMarker(session: session)
    marker.lastOff()
    marker.mend { false }
    XCTAssertTrue(marker.owed)
    XCTAssertFalse(log.contains("menu 7"))
    marker.lastOff()
    marker.markerOn()
    marker.mend()
    XCTAssertFalse(log.contains("menu 7"))
  }

  /// A marker dragged and let go: the release goes though the tinySA draws the marker again and again while it's held.
  func testADraggedMarkerIsLetGo() {
    Thread.sleep(forTimeInterval: 1.5)  // sweeps under way
    for _ in 0..<6 {
      let before = log.components(separatedBy: "touch let go").count
      session.touch(x: 250, y: 190)
      Thread.sleep(forTimeInterval: 0.5)
      session.touch(x: 245, y: 190)
      session.release(x: 245, y: 190)
      XCTAssertTrue(wait(4) { self.log.components(separatedBy: "touch let go").count > before }, "the touch is still down")
      Thread.sleep(forTimeInterval: 1)
    }
  }
}
