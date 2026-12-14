import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The labels' states with Peak sounds on, pictured side by side on a real screen, in the window's picture with no
/// window shown: a label waiting for its sound (its box solid, its edge and words faint), one just lit by its ping, one
/// settled, and one leaving halfway through its fade, its peak gone from the held line and its piece of the line kept
/// with it. Dark and light, the picture's black drawn clear (the app's own
/// look) and kept (Liquid Glass's pictures). `scripts/scenarios.sh label-states`, the pictures into the folder
/// TINYSA_SCREEN_TEST_PICTURES names.
@MainActor
final class LabelStatesPictureTests: XCTestCase {
  func testTheLabelsStatesPictured() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh label-states")
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("TinySAKitTests/Fixtures/screen-915-no-waterfall.png")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let snapshot = try XCTUnwrap(Snapshot(image))
    let graph = try XCTUnwrap(Graph.find(on: snapshot))
    let scale = try XCTUnwrap(GraphScale.read(graph, on: snapshot))
    let t0 = Date()
    let width = graph.right - graph.left
    var rows = [Int?](repeating: graph.bottom - 30, count: width)
    // Settled, leaving, waiting, just lit: four peaks across the graph.
    let columns = [0.82, 0.62, 0.18, 0.4].map { graph.left + Int(Double(width) * $0) }
    func peak(_ number: Int, _ column: Int) -> PeakHold.Peak {
      let row = graph.top + 70
      for d in -5...5 { rows[column - graph.left + d] = row + abs(d) * 6 }
      var peak = PeakHold.Peak(column: column, row: row, time: t0)
      peak.number = number
      peak.frequency = scale.frequency(column: column, of: graph)
      peak.level = scale.level(atRow: Double(row))
      return peak
    }
    let peaks = zip(1...4, columns).map { peak($0, $1) }
    // The leaving one as a reader's channel often is: a flat top two columns wide, its right edge one vertical drop.
    // On a shoulder of the line (a wider signal beside it, let go with it), so its old valleys are above the line once
    // it's gone, as on a real screen.
    for d in -12...12 {
      rows[columns[1] - graph.left + d] = abs(d) > 5 || d > 1 ? graph.bottom - 90 + abs(d) * 2 : graph.top + 70 + max(0, -d) * 12
    }
    // The leaving peak's hold ends as its label leaves: its bump gone from the line after.
    let withIt = rows
    for d in -12...12 { rows[columns[1] - graph.left + d] = graph.bottom - 30 }
    let without = rows
    func state(_ shown: [PeakHold.Peak]) -> PeakHold.State {
      var state = PeakHold.State(
        graph: graph, rows: shown.contains { $0.number == 2 } ? withIt : without,
        times: Array(repeating: t0, count: width), scale: scale, peaks: shown, since: t0, window: 60)
      state.peaks = shown
      return state
    }
    for look in ["own", "glass"] {
      for dark in [true, false] {
        let window = NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.titled], backing: .buffered,
          defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.backgroundColor = Look.window
        let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
        view.blackIsClear = look == "own"
        view.peakReadouts = .labels
        window.contentView = view
        view.show(image)
        view.showPeaks(state([peaks[0], peaks[1]]), continuing: false)
        let changes = view.showPeaks(state([peaks[0], peaks[2], peaks[3]]), waits: true, leavesWait: true)
        XCTAssertEqual(changes.entered.count, 2)
        XCTAssertEqual(changes.left.count, 1)
        let lit = try XCTUnwrap(changes.ids[4])
        view.startWash(lit, PeakOverlay.gifWash.following([1, 0.8, 0.5, 0.2, 0], step: 0.4))
        view.startFade(changes.left[0].id, age: 2)
        for _ in 0..<4 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        try save(try XCTUnwrap(Showcase.picture(of: window)), "label-states-\(look)-\(dark ? "dark" : "light")")
      }
    }
  }

  func save(_ image: CGImage, _ name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] else { return }
    let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
  }
}
