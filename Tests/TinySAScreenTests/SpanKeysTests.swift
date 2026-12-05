import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// The span picker's keys, as the GIF editor's: ← and → move a line along the chart, I and O set the span's start and
/// stop at it. No window is shown.
@MainActor
final class SpanKeysTests: XCTestCase {
  private func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
  }

  private var right: NSEvent { key(124, "\u{F703}") }
  private var left: NSEvent { key(123, "\u{F702}") }

  /// The picker opened at a span the tinySA sweeps above its model's range, or one typed there: slid back into the
  /// range with its width, not shrunk to 1 Hz at the edge.
  func testASpanAboveTheRangeKeepsItsWidth() {
    let model = SpanModel(
      device: AnalyzerRange.of("tinySA ULTRA+ ZS406"), span: SweepRange(start: 6_200_000_000, stop: 6_800_000_000),
      cantSet: nil)
    XCTAssertEqual(model.start, 5_400_000_000)
    XCTAssertEqual(model.stop, 6_000_000_000)
    model.setSpan(6_500_000_000, 6_600_000_000)
    XCTAssertEqual(model.stop - model.start, 100_000_000, "typed above the range")
    XCTAssertEqual(model.stop, 6_000_000_000)
  }

  func testArrowsMoveALineAndIAndOSetTheEndsAtIt() throws {
    let model = SpanModel(
      device: AnalyzerRange.of("tinySA ULTRA"), span: SweepRange(start: 902_000_000, stop: 928_000_000), cantSet: nil)
    XCTAssertNil(model.cursor)
    XCTAssertTrue(model.chartKey(key(34, "i")), "taken, with a beep: no line yet")
    XCTAssertEqual(model.start, 902_000_000, "nothing set before the line is there")

    XCTAssertTrue(model.chartKey(right))
    let first = try XCTUnwrap(model.cursor)
    XCTAssertGreaterThan(first, 902_000_000, "from the span's start, a step right")
    XCTAssertTrue(model.chartKey(right))
    let second = try XCTUnwrap(model.cursor)
    XCTAssertGreaterThan(second, first)
    XCTAssertTrue(model.chartKey(key(34, "i")))
    XCTAssertEqual(model.start, second, "I: the start at the line")

    XCTAssertTrue(model.chartKey(key(124, "\u{F703}", .shift)))
    let far = try XCTUnwrap(model.cursor)
    XCTAssertGreaterThan(far - second, (second - first) * 5, "⇧: ten steps")
    XCTAssertTrue(model.chartKey(key(31, "o")))
    XCTAssertEqual(model.stop, far, "O: the stop at the line")
    for _ in 0..<3 {
      let before = try XCTUnwrap(model.cursor)
      XCTAssertTrue(model.chartKey(key(124, "\u{F703}", .option)))
      let after = try XCTUnwrap(model.cursor)
      XCTAssertGreaterThan(after, before, "⌥: it moves")
      XCTAssertLessThan(after - before, (second - first) / 3, "⌥: a tenth of a step")
    }

    // The line left of the start: O sets the stop as far as the start lets it.
    for _ in 0..<40 { _ = model.chartKey(left) }
    XCTAssertLessThan(try XCTUnwrap(model.cursor), model.start)
    XCTAssertTrue(model.chartKey(key(31, "o")))
    XCTAssertGreaterThan(model.stop, model.start, "the span stays in order")

    XCTAssertFalse(model.chartKey(key(34, "i", .command)), "⌘I isn't the chart's")
    XCTAssertFalse(model.chartKey(key(0, "a")), "nor another letter")
  }
}
