import XCTest

@testable import TinySAKit

/// Peaks from sweeps read as numbers (`data 2`), held and judged by the screen's rules on the levels themselves.
final class LevelHoldTests: XCTestCase {
  /// Noise near -80 dBm with a few tops.
  func sweep(_ tops: [Int: Double] = [:], points: Int = 450) -> [Double] {
    var levels = (0..<points).map { -80 + Double(($0 * 7919) % 13) / 4 }
    for (point, level) in tops { levels[point] = level }
    return levels
  }

  func testPeaksByTheScreensRules() {
    let levels = sweep([100: -40, 300: -60, 200: -75])
    XCTAssertEqual(LevelHold.peaks(in: levels, count: 9), [100, 300], "6 dB over the valleys and the noise")
    XCTAssertEqual(LevelHold.peaks(in: levels, count: 1), [100], "highest first, as many as asked")
    // A flat top counts once, at its first point; a peak at the edge has nothing on its open side.
    var flat = sweep()
    flat[50] = -50
    flat[51] = -50
    flat[0] = -45
    XCTAssertEqual(LevelHold.peaks(in: flat, count: 9), [0, 50])
    // A shoulder beside a higher top: its valley on the high side is the top's slope, not deep enough.
    var shoulder = sweep()
    shoulder[200] = -40
    shoulder[201] = -48
    shoulder[202] = -46
    XCTAssertEqual(LevelHold.peaks(in: shoulder, count: 9), [200])
    XCTAssertEqual(LevelHold.peaks(in: sweep(), count: 9), [], "noise alone")
  }

  func testTheHoldKeepsEachPointsHighest() throws {
    let start = Date()
    var hold = LevelHold(span: SweepRange(start: 902_000_000, stop: 928_000_000, points: 450))
    hold.add(sweep([100: -40]), at: start)
    hold.add(sweep([300: -50]), at: start.addingTimeInterval(1))
    let peaks = hold.peaks(count: 9)
    XCTAssertEqual(peaks.map(\.point), [100, 300], "both held")
    XCTAssertEqual(peaks[0].level, -40)
    XCTAssertEqual(peaks[0].at, start)
    XCTAssertEqual(try XCTUnwrap(peaks[0].frequency), 902_000_000 + Int64((26_000_000.0 * 100 / 449).rounded()))
    hold.clear()
    XCTAssertEqual(hold.peaks(count: 9).count, 0)
    // With a period: a level fades once its seconds are over.
    var fading = LevelHold(window: 2)
    fading.add(sweep([100: -40]), at: start)
    fading.add(sweep(), at: start.addingTimeInterval(1))
    XCTAssertEqual(fading.peaks(count: 9).map(\.point), [100])
    fading.add(sweep(), at: start.addingTimeInterval(3))
    XCTAssertEqual(fading.peaks(count: 9).map(\.point), [], "gone after its 2 s")
    // Another size of sweep (the points changed): held afresh.
    var resized = LevelHold()
    resized.add(sweep([100: -40]), at: start)
    resized.add(sweep(points: 290), at: start)
    XCTAssertEqual(resized.levels.count, 290)
  }

  func testADataReplyReadsAsLevels() throws {
    XCTAssertEqual(LevelHold.levels("-7.937500e+01\n-8.012500e+01\n-4.000000e+01\n"), [-79.375, -80.125, -40])
    XCTAssertNil(LevelHold.levels("data?"))
    XCTAssertNil(LevelHold.levels(""))
    var trace = ControlRequest(command: "trace")
    trace.sweeps = 0
    XCTAssertEqual(trace.validate()?.field, "sweeps")
    trace.sweeps = 10
    trace.trace = 3
    XCTAssertEqual(trace.validate()?.field, "trace")
    trace.trace = 2
    trace.peaks = true
    XCTAssertNil(trace.validate())
  }
}
