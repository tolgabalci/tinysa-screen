import XCTest

@testable import TinySAKit

/// A placement of the tinySA's markers sent as the app sends it, the list asked last (`MarkerPlacement.listing`), on
/// the stand-in analyzer (scripts/standin-analyzer.py) over its live screen: the list comes back as the last reply and
/// shows the markers where they were just put (`MarkerPlacement.shows`). A few seconds in real time, so in the on-demand
/// suite: `scripts/scenarios.sh markers`.
final class MarkerListStandInTests: XCTestCase {
  func testThePlacementsListShowsTheMarkersJustPut() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh markers")
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let script = repo.appendingPathComponent("scripts/standin-analyzer.py").path
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mlist-\(UUID().uuidString.prefix(8))")
    let home = folder.appendingPathComponent("home")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let saved = Integration.home
    Integration.home = home
    defer { Integration.home = saved }
    let portFile = folder.appendingPathComponent("port").path
    let standin = Process()
    standin.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    standin.arguments = ["-I", script, portFile, folder.appendingPathComponent("standin.log").path, "--measure", "0.4"]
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
    Thread.sleep(forTimeInterval: 1.5)  // drawings under way

    let span = MarkerPlacement.Span(start: 902_000_000, stop: 928_000_000, points: 450)
    for round in 0..<3 {
      var placement = MarkerPlacement()
      let points = [100 + 40 * round, 200 + 10 * round, 300]
      let slots = points.map { MarkerPlacement.Spot(point: $0, frequency: span.frequency(of: $0)) }
      let commands = placement.commands(for: slots, span: span)
      let run = try session.console(MarkerPlacement.listing(commands), timeout: 10, reads: true, borrows: false).get()
      XCTAssertNil(run.stopped)
      let list = try XCTUnwrap(MarkerPlacement.list(in: run.sent.map(\.reply), placing: commands), "round \(round)")
      var listed = ListedMarkers()
      XCTAssertTrue(listed.listed(list, asked: Date()), "round \(round): a list: \(list.debugDescription)")
      XCTAssertNotNil(DragPickup.Listed.from(list), "round \(round): \(list.debugDescription)")
      XCTAssertEqual(listed.markers.map(\.point), points, "round \(round): where they were just put")
      XCTAssertTrue(placement.shows(list), "round \(round)")
    }
  }
}
