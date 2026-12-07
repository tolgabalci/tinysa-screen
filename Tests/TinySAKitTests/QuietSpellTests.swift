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

  /// A sweep the reads missed could have held a signal, so its time isn't counted as quiet, though the quiet seen
  /// before it still is. As in an RFID reader's inventory on the bench (sweeps about 1 s apart, 0.58 s each), where
  /// sweeps 59 and 61 missed the reader and 60 caught it: with 60 unread, 59 and 61 would span 2.63 s, a spell of 2 s
  /// inside the inventory, but they were seen quiet for 1.16 s.
  func testSweepsGoneByUnreadArentCountedAsQuiet() {
    let t = Date(timeIntervalSince1970: 2_000)
    func at(_ s: Double) -> Date { t.addingTimeInterval(s) }
    var missed = QuietSpell(seconds: 2)
    XCTAssertFalse(missed.add(sweep(), from: at(0), to: at(0.58)), "59: quiet")
    XCTAssertFalse(missed.add(sweep(), from: at(2.05), to: at(2.63), afterUnread: true), "61, after 60 unread")
    XCTAssertEqual(missed.lasted, 1.16, accuracy: 0.001)
    XCTAssertEqual(missed.since, at(0), "the quiet seen before it kept")
    var read = QuietSpell(seconds: 2)
    XCTAssertFalse(read.add(sweep(), from: at(0), to: at(0.58)))
    XCTAssertFalse(read.add(sweep(peak: (200, 1.4)), from: at(1.02), to: at(1.6)), "60: the reader, at +1.4 dBm")
    XCTAssertFalse(read.add(sweep(), from: at(2.05), to: at(2.63)))
    XCTAssertEqual(read.since, at(2.05), "read, 60 starts it over")
    var steady = QuietSpell(seconds: 2)
    XCTAssertFalse(steady.add(sweep(), from: at(0), to: at(0.58)))
    XCTAssertFalse(steady.add(sweep(), from: at(1.02), to: at(1.6)))
    XCTAssertTrue(steady.add(sweep(), from: at(2.05), to: at(2.63)), "three quiet sweeps in a row: 2.63 s")
    XCTAssertEqual(steady.lasted, 2.63, accuracy: 0.001)
  }

  /// Reads that fall behind (a busy Mac, fast sweeps), every other sweep gone by unread: the spell still comes, of the
  /// sweeps seen quiet, rather than never (every clean start waiting its full minute).
  func testReadsThatFallBehindStillMakeASpell() {
    let t = Date(timeIntervalSince1970: 3_000)
    func at(_ s: Double) -> Date { t.addingTimeInterval(s) }
    var behind = QuietSpell(seconds: 2)
    let reads = (0..<4).map { at(Double($0) * 2.02) }  // every other sweep of one a second, 0.58 s each
    for (i, start) in reads.enumerated() {
      let done = behind.add(sweep(), from: start, to: start.addingTimeInterval(0.58), afterUnread: i > 0)
      XCTAssertEqual(done, i == 3, "read \(i + 1): \(behind.lasted) s seen quiet")
    }
    XCTAssertEqual(behind.lasted, 2.32, accuracy: 0.001)
  }
}
