import XCTest

@testable import TinySAKit

/// A recording's peaks from the levels programs read (`data 2` every sweep): numbered and tallied as the screen's are,
/// their frequencies and levels exact.
final class LevelPeaksTests: XCTestCase {
  let span = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)

  /// Noise near -80 dBm with a few tops.
  func sweep(_ tops: [Int: Double] = [:], points: Int = 450) -> [Double] {
    var levels = (0..<points).map { -80 + Double(($0 * 7919) % 13) / 4 }
    for (point, level) in tops { levels[point] = level }
    return levels
  }

  func testEveryPeakWithItsExactFrequencyAndLevel() {
    var peaks = LevelPeaks(window: nil, count: 6)
    let start = Date(timeIntervalSince1970: 1_000)
    peaks.add(sweep([100: -40.25]), at: start)
    peaks.add(sweep([100: -38.5, 300: -55]), at: start + 1)
    peaks.add(sweep([300: -52.75]), at: start + 2)
    XCTAssertEqual(peaks.reads, 3)
    let tally = peaks.tally(span: span, end: start + 3)
    XCTAssertEqual(tally.entries.count, 2)
    let first = tally.entries[0]
    // A point's frequency: the span's start and 26 MHz over 449 steps.
    XCTAssertEqual(first.frequency, 902_000_000 + (26_000_000 * 100 + 224) / 449)
    XCTAssertEqual(first.level, -38.5, "its highest level, exact")
    XCTAssertEqual(first.at, start + 1)
    XCTAssertEqual(first.first, start)
    XCTAssertEqual(first.number, 1)
    XCTAssertTrue(first.held)
    XCTAssertEqual(first.last, start + 3, "held to the end")
    let second = tally.entries[1]
    XCTAssertEqual(second.frequency, 902_000_000 + (26_000_000 * 300 + 224) / 449)
    XCTAssertEqual(second.level, -52.75)
    XCTAssertEqual(second.number, 2, "the lowest number free")
    XCTAssertEqual(second.first, start + 1)
    XCTAssertEqual(LevelPeaks.resolution(of: span, points: 450), Resolution(hertz: 57_906, decibels: 0.01))
  }

  func testAPeakKeepsItsNumberAsOthersComeAndItRises() {
    var peaks = LevelPeaks(window: nil, count: 6)
    let start = Date(timeIntervalSince1970: 1_000)
    peaks.add(sweep([200: -50]), at: start)
    peaks.add(sweep([100: -30]), at: start + 1)  // higher, but #1 stays with the first one
    peaks.add(sweep([200: -45]), at: start + 2)  // the first one risen
    let entries = peaks.tally(span: span, end: start + 3).entries
    XCTAssertEqual(entries.map(\.number), [1, 2])
    XCTAssertEqual(entries[0].level, -45, "risen")
    XCTAssertEqual(entries[0].at, start + 2)
    XCTAssertEqual(entries[0].first, start)
    XCTAssertEqual(entries[1].level, -30)
    // In a hold of 1 s a peak that moves a point fades where it was, and keeps its number where it went.
    var fading = LevelPeaks(window: 1, count: 6)
    fading.add(sweep([200: -50]), at: start)
    fading.add(sweep([202: -48]), at: start + 2)
    let moved = fading.tally(span: span, end: start + 3).entries
    XCTAssertEqual(moved.map(\.number), [1], "one peak: its number kept as it moved")
    XCTAssertEqual(moved.last?.frequency, 902_000_000 + (26_000_000 * 202 + 224) / 449, "where it was highest")
  }

  func testAClearStartsANewSegment() {
    var peaks = LevelPeaks(window: nil, count: 6)
    let start = Date(timeIntervalSince1970: 1_000)
    peaks.add(sweep([100: -40]), at: start)
    peaks.clear(at: start + 1)
    peaks.add(sweep([300: -45]), at: start + 2)
    let tally = peaks.tally(span: span, end: start + 3)
    XCTAssertEqual(tally.clears, [start + 1])
    XCTAssertEqual(tally.entries.count, 2)
    XCTAssertFalse(tally.entries[0].held)
    XCTAssertEqual(tally.entries[0].why, .cleared)
    XCTAssertEqual(tally.entries[0].segment, 0)
    XCTAssertTrue(tally.entries[1].held)
    XCTAssertEqual(tally.entries[1].segment, 1)
    XCTAssertEqual(tally.entries[1].number, 1, "numbers start over after a clear")
  }

  func testAnotherSpanStartsTheHoldOver() {
    var peaks = LevelPeaks(window: nil, count: 6)
    let start = Date(timeIntervalSince1970: 1_000)
    peaks.add(sweep([100: -40]), at: start, span: span)
    let other = SweepRange(start: 2_400_000_000, stop: 2_500_000_000, points: 450)
    peaks.add(sweep([300: -45]), at: start + 1, span: other)
    XCTAssertEqual(peaks.span, other)
    peaks.add(sweep([200: -45], points: 290), at: start + 2)  // another size: over again
    XCTAssertEqual(peaks.points, 290)
    let tally = peaks.tally(span: other, end: start + 3)
    XCTAssertEqual(tally.clears.count, 2)
    XCTAssertEqual(tally.entries.filter(\.held).count, 1)
  }

  func testWithAHoldPeriodALevelFades() {
    var peaks = LevelPeaks(window: 2, count: 6)
    let start = Date(timeIntervalSince1970: 1_000)
    peaks.add(sweep([100: -40]), at: start)
    for second in 1...4 { peaks.add(sweep(), at: start + Double(second)) }
    let entries = peaks.tally(span: span, end: start + 5).entries
    XCTAssertEqual(entries.count, 1)
    XCTAssertFalse(entries[0].held)
    XCTAssertEqual(entries[0].why, .noLongerAPeak)
  }

  func testTheScreensNumbersAreUnchanged() {
    // The numbering both holds share: a peak within 2 % of the width keeps its number, a new one the lowest free.
    XCTAssertEqual(PeakHold.numbers(for: [205, 100], keeping: [(1, 200)], width: 450), [1, 2])
    XCTAssertEqual(PeakHold.numbers(for: [100, 205], keeping: [(2, 200)], width: 450), [1, 2])
    XCTAssertEqual(PeakHold.numbers(for: [300], keeping: [(1, 200)], width: 450), [1], "too far: the lowest free")
  }
}

extension LevelPeaksTests {
  /// `peaks` over seconds while every sweep's `data 2` was read: the peaks held at the end from the levels, highest
  /// first, as many as asked, exact.
  func testAPeaksReplyFromTheReads() {
    var read = LevelPeaks(window: nil, count: 3)
    let start = Date(timeIntervalSince1970: 1_000)
    read.add(sweep([100: -40.25, 300: -55.5]), at: start, span: span)
    read.add(sweep([100: -38.5, 200: -60.75]), at: start + 1, span: span)
    let reply = Automation.peaks(from: read, span: span, points: 450, count: 2, seconds: 4, source: "tinySA ULTRA+")
    XCTAssertTrue(reply.ok)
    XCTAssertEqual(reply.from, "data")
    XCTAssertEqual(reply.seconds, 4)
    XCTAssertEqual(reply.sweep, SweepRange(start: 902_000_000, stop: 928_000_000, points: 450))
    XCTAssertEqual(reply.resolution, Resolution(hertz: 57_906, decibels: 0.01))
    XCTAssertEqual(
      reply.peaks?.map { [Double($0.frequency), $0.level] },
      [[Double(902_000_000 + (26_000_000 * 100 + 224) / 449), -38.5],
       [Double(902_000_000 + (26_000_000 * 300 + 224) / 449), -55.5]],
      "the two highest held, exact")
  }
}
