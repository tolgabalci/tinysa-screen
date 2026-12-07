import XCTest

@testable import TinySAKit

/// The quiet spell a clean start waits for: sweeps one after another, for some seconds, with no point well above the
/// sweep's own noise floor (or at a level given).
final class QuietSpellTests: XCTestCase {
  private func sweep(floor: Double = -78, peak: (Int, Double)? = nil) -> [Double] {
    var levels = (0..<450).map { floor + Double($0 % 7) * 0.5 - 1.5 }  // noise around the floor
    if let (point, level) = peak { levels[point] = level }
    return levels
  }

  func testASignalIsWellAboveTheSweepsOwnFloor() {
    XCTAssertEqual(QuietSpell.floor([3, 1, 2]), 2)
    XCTAssertEqual(QuietSpell.floor([4, 1, 3, 2]), 2.5)
    XCTAssertNil(QuietSpell.signal(in: sweep(), below: nil), "noise alone")
    XCTAssertNil(QuietSpell.signal(in: sweep(peak: (100, -78 + QuietSpell.margin - 1)), below: nil), "under the margin")
    let burst = QuietSpell.signal(in: sweep(peak: (100, -32)), below: nil)
    XCTAssertEqual(burst?.point, 100)
    XCTAssertEqual(burst?.level, -32)
    // The floor follows the band: the same burst over a floor raised 40 dB (another reference level, a wider RBW).
    XCTAssertNil(QuietSpell.signal(in: sweep(floor: -38, peak: (100, -32)), below: nil))
    // A level given instead: a signal at or above it, whatever the floor.
    XCTAssertNotNil(QuietSpell.signal(in: sweep(peak: (100, -70)), below: -70))
    XCTAssertNil(QuietSpell.signal(in: sweep(peak: (100, -32)), below: -30))
  }

  func testTheSpellLastsItsSecondsAndStartsOverAtASignal() {
    var spell = QuietSpell(seconds: 2)
    let t = Date(timeIntervalSince1970: 1_000)
    func at(_ s: Double) -> Date { t.addingTimeInterval(s) }
    XCTAssertFalse(spell.add(sweep(), from: at(0), to: at(0.6)))
    XCTAssertFalse(spell.add(sweep(), from: at(0.6), to: at(1.2)))
    XCTAssertFalse(spell.add(sweep(peak: (300, -40)), from: at(1.2), to: at(1.8)), "a burst")
    XCTAssertNil(spell.since, "started over")
    XCTAssertFalse(spell.add(sweep(), from: at(1.8), to: at(2.4)))
    XCTAssertFalse(spell.add(sweep(), from: at(2.4), to: at(3.0)))
    XCTAssertFalse(spell.add(sweep(), from: at(3.0), to: at(3.6)))
    XCTAssertTrue(spell.add(sweep(), from: at(3.6), to: at(4.2)), "2.4 s quiet since 1.8")
    XCTAssertEqual(spell.since, at(1.8))
    var slow = QuietSpell(seconds: 2)
    XCTAssertTrue(slow.add(sweep(), from: at(0), to: at(2.5)), "one sweep longer than the spell")
    var unread = QuietSpell(seconds: 0.5)
    XCTAssertFalse(unread.add([], from: at(0), to: at(1)), "no levels, no spell")
  }
}
