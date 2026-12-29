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
    // Two tops of one level with a small dip between them are one signal, its first top; far down between them, two.
    let one = sweep([106: -20, 107: -13.5, 108: -15, 109: -13.5, 110: -13.5, 111: -13.5, 112: -20])
    XCTAssertEqual(LevelHold.peaks(in: one, count: 9), [107])
    XCTAssertEqual(LevelHold.peaks(in: sweep([100: -40, 200: -40, 300: -40]), count: 9).sorted(), [100, 200, 300])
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

  /// A long period keeps its levels in few buckets (a day's in buckets of 144 seconds, not one a second) and still lets
  /// each go once its period is over, up to a bucket early.
  func testALongPeriodKeepsFewBuckets() {
    let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
    var day = LevelHold(window: 24 * 3600)
    day.add(sweep([100: -40]), at: start)
    for step in 1...360 { day.add(sweep(), at: start.addingTimeInterval(Double(step * 10))) }
    XCTAssertLessThanOrEqual(day.bucketCount, 3600 / 144 + 2, "an hour of sweeps")
    XCTAssertEqual(day.peaks(count: 9).map(\.point), [100], "held all the hour")
    day.add(sweep(), at: start.addingTimeInterval(24 * 3600 - 145))
    XCTAssertEqual(day.peaks(count: 9).map(\.point), [100], "held until a bucket before its day is over")
    day.add(sweep(), at: start.addingTimeInterval(24 * 3600 + 1))
    XCTAssertEqual(day.peaks(count: 9).map(\.point), [], "gone once it is")
  }

  /// A bucket is a second for a period up to 10 minutes, a stretch of seconds for a longer one: 600 buckets at most.
  func testBucketsForLongPeriods() {
    XCTAssertEqual(HoldBuckets.seconds(window: 10), 1)
    XCTAssertEqual(HoldBuckets.seconds(window: 600), 1)
    XCTAssertEqual(HoldBuckets.seconds(window: 900), 2)
    XCTAssertEqual(HoldBuckets.seconds(window: 3600), 6)
    XCTAssertEqual(HoldBuckets.seconds(window: 24 * 3600), 144)
    XCTAssertEqual(HoldBuckets.seconds(window: .infinity), 1_666_667, "no crash on a period too long to count")
    XCTAssertEqual(HoldBuckets.seconds(window: .nan), 1)
    let moment = Date(timeIntervalSinceReferenceDate: 1_000_000.7)
    XCTAssertEqual(HoldBuckets.key(moment, window: 60), 1_000_000, "its second")
    XCTAssertEqual(HoldBuckets.key(moment, window: 24 * 3600), 999_936, "its stretch's first second")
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

  /// Levels held over an RFID reader's inventory fill its band, as the owner's 300 s hold on a tinySA Ultra+ did: their
  /// median is the signals' own level, so with no cap no top stands over it. Once the floor has risen well over the
  /// live sweep's, it goes no higher than halfway from the screen's bottom line (−90 dBm at +10 dBm and 10 dB a
  /// division) to the highest level held, as the window's hold has it: every channel standing over its valleys is a
  /// peak again, at +4 dBm and at −50 dBm. Held noise over a quiet sweep hasn't risen, and keeps its floor.
  func testLevelsFillingTheBandKeepTheirPeaksOnceTheFloorHasRisen() {
    // 50 channels 9 points apart, their tops at `top`, their valleys 8 dB down, and the band's edges at the noise.
    func band(_ top: Double) -> [Double] {
      (0..<450).map { i -> Double in
        guard (10..<440).contains(i) else { return -80 }
        return top - 2 * Double(abs((i - 10) % 9 - 4))
      }
    }
    let quiet = (0..<450).map { -80 + Double(($0 * 7) % 5) }
    XCTAssertEqual(LevelHold.peaks(in: band(4), count: 20).count, 0, "the median is the signals' level")
    XCTAssertEqual(LevelHold.peaks(in: band(4), count: 20, live: quiet, bottomLevel: -90).count, 20)
    XCTAssertEqual(LevelHold.peaks(in: band(-50), count: 20, live: quiet, bottomLevel: -90).count, 20, "a band filled low")
    // Noise held over a quiet sweep: a few dB over it, the floor as it was, and no peaks in it.
    let heldNoise = (0..<450).map { -78 + Double(($0 * 7) % 5) }
    XCTAssertEqual(
      LevelHold.peaks(in: heldNoise, count: 20, live: quiet, bottomLevel: -90),
      LevelHold.peaks(in: heldNoise, count: 20), "noise: the floor hasn't risen")
    var hold = LevelHold(window: 300)
    hold.bottomLevel = -90
    hold.add(quiet, at: Date())
    hold.add(band(4).map { $0 }, at: Date())
    hold.add(quiet, at: Date())
    XCTAssertEqual(hold.peaks(count: 20).count, 20)
  }
}
