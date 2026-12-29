import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// A marker moved at the tinySA just before the app places the markers again stays where the person put it, on the
/// stand-in analyzer (scripts/standin-analyzer.py) with a busy band. The app looked for a moved marker only a second or
/// more after a placement, so on a band where peaks come and go, placed every second or two, it put the marker back on a
/// peak (1.9.0 and before, found 2026-12-25). And one turned off there stays off. Half a minute each in real time, so in
/// the on-demand suite: `scripts/scenarios.sh markers`.
final class MovedMarkerStandInTests: XCTestCase {
  /// `body` with the markers placed by the app on the busy band's peaks, held until cleared.
  @MainActor private func placed(
    measureWatch: MeasureWatch = MeasureWatch(),
    _ body: (Session, HeldMarkers, (PeakLog.Order) -> HeldMarkers.Settings, (TimeInterval, () -> Bool) -> Bool) throws
      -> Void
  ) throws {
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

    let markers = HeldMarkers(
      session: session, activeMarker: ActiveMarker(session: session), measureWatch: measureWatch)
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
    try body(session, markers, settings) { wait($0, until: $1) }
  }

  @MainActor func testAMarkerMovedJustBeforeAPlacementStays() throws {
    try placed { session, markers, settings, wait in
      let put: Int64 = 905_000_000
      for (round, order) in [PeakLog.Order.frequency, .level, .frequency].enumerated() {
        _ = wait(3) { false }
        // Just after a placement, so the next is a second away at least: moved in the few hundredths of a second between
        // the app's list and its placement, the marker is placed over.
        let last = markers.placedMarkers?.at
        _ = wait(6) { markers.placedMarkers?.at != last }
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

  /// MEASURE chosen in the tinySA's menu turns the app's markers off and its own on: none is taken for turned off by the
  /// person, and no marker of the app's goes in the measurement, though its panel is told seconds later. Up to 1.9.1's
  /// first builds another marker was placed 0.1 s after they went (2026-12-28).
  @MainActor func testNoMarkerIsPlacedAsAMeasurementStarts() throws {
    final class Panel: @unchecked Sendable {
      private let lock = NSLock()
      private var running: String?
      var measurement: String? {
        get { lock.withLock { running } }
        set { lock.withLock { running = newValue } }
      }
    }
    let panel = Panel()
    let watch = MeasureWatch(readPanel: { _ in
      Thread.sleep(forTimeInterval: 1.5)
      return .init(measurement: panel.measurement)
    })
    try placed(measureWatch: watch) { session, markers, _, wait in
      func listed() throws -> [Int: MarkerPlacement.Spot] {
        let reply = try session.console(["marker"], timeout: 10, reads: true).get().sent.first?.reply ?? ""
        return try XCTUnwrap(MarkerPlacement.listed(reply), reply)
      }
      watch.onRead = { markers.measurementIs($0) }
      XCTAssertTrue(wait(30) { (markers.placedMarkers?.markers.count ?? 0) == 5 })
      let screen = try XCTUnwrap(session.recorder.latestSnapshot()?.snapshot)
      let frames = session.onFrame { screen, _ in watch.picture(screen, cover: .graph) }
      defer { session.removeFrameHandler(frames) }
      // Its menu, then the markers as the firmware resets them: 1 to 3 on, on the live trace.
      watch.picture(screen, cover: .menu)
      watch.picture(screen, cover: .numberKeypad)
      panel.measurement = "−3 dB Width"
      let own: [Int64] = [905_000_000, 904_000_000, 906_000_000]
      let reset = own.indices.flatMap { ["marker \($0 + 1) trace 1", "marker \($0 + 1) \(own[$0])"] }
      _ = try session.console((4...8).map { "marker \($0) off" } + reset, timeout: 10).get()
      // The set-up is read as the menu closes, the markers' list with it.
      let asked = Date()
      markers.listed(try session.console(["marker"], timeout: 10, reads: true).get().sent.first?.reply ?? "", asked: asked)
      for look in 0..<12 {
        _ = wait(1) { false }
        XCTAssertEqual(try listed().mapValues(\.frequency), [1: own[0], 2: own[1], 3: own[2]], "look \(look)")
      }
      XCTAssertEqual(markers.pinned, [], "none taken for one the person moved")
      // Off again: marker 1 alone, and the app's are placed, all five, marker 1 among them.
      watch.picture(screen, cover: .menu)
      panel.measurement = nil
      _ = try session.console(["marker 2 off", "marker 3 off"], timeout: 10).get()
      XCTAssertTrue(wait(30) { (markers.placedMarkers?.markers.count ?? 0) == 5 }, "placed again")
      XCTAssertNotEqual(try listed()[1]?.frequency, own[0])
    }
  }

  /// With the tinySA's menu open no marker is placed, as that makes it the one the menu's DELETE takes. Once it's closed,
  /// they are.
  @MainActor func testNoMarkerIsPlacedUnderTheMenu() throws {
    let watch = MeasureWatch(readPanel: { _ in .init() })
    try placed(measureWatch: watch) { session, markers, settings, wait in
      XCTAssertTrue(wait(30) { (markers.placedMarkers?.markers.count ?? 0) == 5 })
      _ = wait(2) { false }
      let screen = try XCTUnwrap(session.recorder.latestSnapshot()?.snapshot)
      watch.picture(screen, cover: .menu)
      _ = wait(1) { false }
      let before = markers.placedMarkers?.at
      for order in [PeakLog.Order.frequency, .level, .frequency] {
        markers.run(settings(order))  // numbers the markers anew
        _ = wait(2) { false }
      }
      XCTAssertEqual(markers.placedMarkers?.at, before)
      for _ in 0..<2 { watch.picture(screen, cover: .graph) }
      XCTAssertTrue(wait(6) { markers.placedMarkers?.at != before }, "placed once it's closed")
    }
  }

  /// A marker deleted at the tinySA (MODIFY MARKERS › DELETE) stays off as the peaks come and the markers are placed
  /// again, none of them on its peak. Turned on there it's the app's again, and Clear Peaks brings it back too.
  @MainActor func testAMarkerTurnedOffStaysOff() throws {
    try placed { session, markers, settings, wait in
      func listed() throws -> [Int: MarkerPlacement.Spot] {
        let reply = try session.console(["marker"], timeout: 10, reads: true).get().sent.first?.reply ?? ""
        return try XCTUnwrap(MarkerPlacement.listed(reply), reply)
      }
      func delete() throws { _ = try session.console(["marker 2 on", "menu 7 1 8", "menu"], timeout: 10).get() }
      XCTAssertTrue(wait(30) { (markers.placedMarkers?.markers.count ?? 0) == 5 })
      let was = try XCTUnwrap(listed()[2])
      try delete()
      var placements = Set<Date>()
      for (i, order) in [PeakLog.Order.frequency, .level, .frequency, .level, .frequency].enumerated() {
        _ = wait(3) { false }
        markers.run(settings(order))
        _ = wait(1.5) { false }
        let list = try listed()
        XCTAssertNil(list[2], "look \(i)")
        XCTAssertGreaterThanOrEqual(list.count, 3, "look \(i)")
        XCTAssertFalse(list.values.contains { abs($0.point - was.point) <= 2 }, "look \(i): \(list), marker 2 was at \(was)")
        if let at = markers.placedMarkers?.at { placements.insert(at) }
      }
      XCTAssertGreaterThan(placements.count, 2, "placed again meanwhile")
      _ = try session.console(["marker 2 on"], timeout: 10).get()
      XCTAssertTrue(wait(8) { markers.placedMarkers?.markers.contains { $0.number == 2 } ?? false }, "the app's again")
      _ = wait(2) { false }
      try delete()
      XCTAssertTrue(wait(8) { markers.placedMarkers?.markers.contains { $0.number == 2 } == false }, "off again")
      let cleared = Date()
      markers.release(why: "Clear Peaks")
      markers.startedOver()
      _ = try session.console(AnalyzerMarkers.startOver(), timeout: 10).get()
      markers.startedOver()
      // Until they're placed again the tinySA lists them on the peaks cleared, whose rows would come back.
      XCTAssertTrue(markers.placesSoon)
      XCTAssertTrue(wait(30) { markers.placedMarkers?.markers.contains { $0.number == 2 } ?? false }, "Clear Peaks")
      XCTAssertNotNil(try listed()[2])
      XCTAssertFalse(markers.placesSoon)
      XCTAssertFalse(markers.listsPlaced(cleared), "a list from before they were placed")
      for reading in markers.readings?.markers ?? [] {
        XCTAssertGreaterThanOrEqual(reading.time ?? .distantPast, cleared, "marker \(reading.number): the time of a peak cleared")
      }
    }
  }
}
