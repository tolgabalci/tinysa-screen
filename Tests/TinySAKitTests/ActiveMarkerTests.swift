import XCTest

@testable import TinySAKit

/// The tinySA left with a marker chosen as the app turns markers off (`ActiveMarker`, `MarkerPlacement.commands`): with
/// none chosen, opening MARKER › MODIFY MARKERS locked a tinySA Ultra+ up (found 2026-12-26). The rule here; on the
/// stand-in analyzer, which locks up the same way, in `scripts/scenarios.sh markers`.
final class ActiveMarkerTests: XCTestCase {
  /// The marker chosen on the tinySA after `commands`, as main.c cmd_marker and the menu's DELETE leave it (nil: none),
  /// and those on. Fails where one is left on with none chosen, even between two lines.
  private func after(_ commands: [String], on: Set<Int> = [], chosen: Int? = 1, line: UInt = #line) -> (Set<Int>, Int?) {
    var (on, chosen) = (on, chosen)
    for command in commands {
      let words = command.split(separator: " ").map(String.init)
      if words == ["menu", "7", "1", "8"] {
        XCTAssertNotNil(chosen, "locked up at \(command)", line: line)
        if let chosen { on.remove(chosen) }
      } else if words[0] == "marker", words.count == 3, let n = Int(words[1]) {
        if words[2] == "off" {
          on.remove(n)
          if chosen == n { chosen = nil }
        } else if words[2] == "on" || Int(words[2]) != nil {
          on.insert(n)
          chosen = n
        }
      }
      XCTAssertFalse(chosen == nil && !on.isEmpty, "none chosen with \(on) on after \(command)", line: line)
    }
    return (on, chosen)
  }

  func testAMarkerStaysChosenAsOthersGoOff() {
    let span = MarkerPlacement.Span(start: 902_000_000, stop: 928_000_000, points: 450)
    let spot = { (point: Int) in MarkerPlacement.Spot(point: point, frequency: span.frequency(of: point)) }
    let none = [MarkerPlacement.Spot?](repeating: nil, count: 5)
    var placement = MarkerPlacement()
    var state = after(placement.commands(slots: [spot(100), spot(200), spot(300)] + none, span: span), on: [1, 5])
    XCTAssertEqual(state.0, [1, 2, 3])
    // Marker 3, the last placed, goes off with nothing else to send: marker 1 chosen first.
    let one = placement.commands(slots: [spot(100), spot(200), nil] + none, span: span)
    XCTAssertEqual(one, ["marker 1 on", "marker 3 tracking off", "marker 3 off"])
    state = after(one, on: state.0, chosen: state.1)
    // Marker 2 off and marker 1 moved: the move chooses it.
    let two = placement.commands(slots: [spot(150), nil, nil] + none, span: span)
    XCTAssertEqual(two, ["marker 1 \(spot(150).frequency)", "marker 2 tracking off", "marker 2 off"])
    state = after(two, on: state.0, chosen: state.1)
    XCTAssertEqual(state.1, 1)
    // The person's own marker 4 stays as the app's last goes off.
    placement.pin(4, at: 50)
    let three = placement.commands(slots: [nil, nil, nil] + none, span: span)
    XCTAssertEqual(three, ["marker 4 on", "marker 1 tracking off", "marker 1 off"])
    XCTAssertEqual(after(three, on: [1, 4]).1, 4)
    // The last one: off as it is, and by the menu's DELETE after.
    XCTAssertEqual(after(AnalyzerMarkers.off, on: [1]).1, nil)
    let mended = after(ActiveMarker.commands, chosen: nil)
    XCTAssertEqual(mended.0, [])
    XCTAssertEqual(mended.1, 1)
  }

  /// DELETE is pressed only on firmware whose menus were read, and taken for no change of span, timing or traces.
  func testWhereDeleteIsPressed() {
    for version in ["v1.4-109", "v1.4-333", "tinySA4_v1.4-366-g5bec51b", "tinySA_v1.4-222-g1"] {
      XCTAssertTrue(ActiveMarker.deletes(firmware: version), version)
    }
    for version in ["v1.4-105", "v1.4-108", "v1.4-367", "v1.3-345", "", nil] {
      XCTAssertFalse(ActiveMarker.deletes(firmware: version), version ?? "none")
    }
    for line in ActiveMarker.commands {
      XCTAssertFalse(AnalyzerConsole.mayChangeSpan(line), line)
      XCTAssertTrue(AnalyzerConsole.keepsSweepTiming(line), line)
      XCTAssertTrue(AnalyzerConsole.keepsTraces(line), line)
    }
    XCTAssertTrue(AnalyzerConsole.mayChangeSpan("menu 7 1"))
  }
}
