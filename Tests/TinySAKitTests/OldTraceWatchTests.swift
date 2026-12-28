import XCTest

@testable import TinySAKit

/// Pictures with new labels over the trace drawn for the ones before (`Snapshot.traceIsOld`).
final class OldTraceWatchTests: XCTestCase {
  /// SCALE/DIV from 10 to 5 dB and back on a ZS406's own keypad (v1.4-345): two pictures of the old trace after each,
  /// the second pair with the noise on the graph's last row. None before, none once a sweep is drawn.
  func testTheOldTraceAfterAScaleSetOnTheKeypad() throws {
    var entry = try XCTUnwrap(CorpusEntry.all().first { $0.name == "scale-on-the-keypad" })
    var watch = OldTraceWatch()
    let old = try XCTUnwrap(entry.frames()).map { watch.isOld($0.snapshot, at: $0.time) }
    XCTAssertEqual(old, [false, false, false, true, true, false, false, true, true, false])
  }

  /// Without a keypad, as from a menu's button: old while the rows stay as they were, and not when a new sweep came with
  /// the labels, as AUTO's reference level draws it.
  func testOldWhileTheRowsStayAsTheyWere() {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let before = screen(noise: 1, labels: 1)
    var watch = OldTraceWatch()
    XCTAssertFalse(watch.isOld(before, at: start))
    XCTAssertTrue(watch.isOld(screen(noise: 1, labels: 2), at: start + 1))
    XCTAssertTrue(watch.isOld(screen(noise: 1, labels: 2), at: start + 2))
    XCTAssertFalse(watch.isOld(screen(noise: 2, labels: 2), at: start + 3), "a sweep")
    XCTAssertFalse(watch.isOld(screen(noise: 3, labels: 3), at: start + 4), "a sweep with the labels")

    var back = OldTraceWatch()
    XCTAssertFalse(back.isOld(before, at: start))
    XCTAssertTrue(back.isOld(screen(noise: 1, labels: 2), at: start + 1))
    XCTAssertFalse(back.isOld(before, at: start + 2), "the labels it was drawn for")
  }

  /// A trace that never changes isn't passed over for ever.
  func testATraceThatStaysPutIsTakenInTheEnd() {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    var watch = OldTraceWatch()
    XCTAssertFalse(watch.isOld(screen(noise: 1, labels: 1), at: start))
    let old = (1...20).map { watch.isOld(screen(noise: 1, labels: 2), at: start + Double($0)) }
    XCTAssertEqual(old.firstIndex(of: false), 12)
    XCTAssertFalse(old[12...].contains(true))
  }

  /// A dotted grid of ten divisions, noise that differs by `noise`, and a pixel in the panel left of it at `labels`.
  private func screen(noise: Int, labels: Int) -> Snapshot {
    var screen = Snapshot(
      width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
    for y in stride(from: 0, through: 240, by: 24) {
      for x in stride(from: 30, to: 480, by: 2) { screen.pixels[y * 480 + x] = grey }
    }
    for y in stride(from: 0, through: 240, by: 2) { screen.pixels[y * 480 + 30] = grey }
    for x in 30..<480 {
      screen.pixels[(200 + (x * (7 + noise * 4) + noise * 13) % 11) * 480 + x] = Snapshot.pixel(r: 255, g: 255, b: 0)
    }
    screen.pixels[10 * 480 + 10 + labels] = Snapshot.pixel(r: 255, g: 255, b: 255)
    return screen
  }
}
