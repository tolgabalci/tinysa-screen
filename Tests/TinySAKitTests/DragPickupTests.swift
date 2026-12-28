import XCTest

@testable import TinySAKit

/// Where a press on the tinySA's graph is its own at once (a marker picked up, the trigger line), as firmware v1.4-345's
/// ui_process_touch has it, read from real screens of a tinySA Ultra+ ZS406; and where it waits to be a click or a drag.
final class DragPickupTests: XCTestCase {
  func testAPressNearAMarkerPicksItUpAndOneAwayWaits() throws {
    // Eight markers on Trace 2 (green), their symbols over the peaks; marker 2 on the strong peak near 912 MHz. Five
    // symbols show: markers 7 and 8 sit at 902.000 MHz under marker 1's (the tinySA's list finds them).
    let screen = try Fixture.screen("screen-915-markers-trace2.png")
    let pickup = try XCTUnwrap(DragPickup(screen: screen))
    XCTAssertEqual(pickup.markers.count, 5, "\(pickup.markers.map(\.x))")
    let peak = try XCTUnwrap(pickup.markers.min { ($0.rows.min() ?? .max) < ($1.rows.min() ?? .max) })
    let point = try XCTUnwrap(peak.rows.first)
    XCTAssertEqual(pickup.pickup(x: peak.x, y: point), .marker, "on its point")
    XCTAssertEqual(pickup.pickup(x: peak.x, y: point - 12), .marker, "on its symbol, above the point")
    XCTAssertEqual(pickup.pickup(x: peak.x + 15, y: point + 5), .marker, "within 20 pixels")
    XCTAssertFalse(pickup.waits(x: peak.x, y: point))
    // The middle of the empty grid, far from every marker's column.
    let far = try XCTUnwrap(
      stride(from: pickup.columns.lowerBound + 30, to: pickup.columns.upperBound - 30, by: 10).first { x in
        pickup.markers.allSatisfy { abs($0.x - x) > 40 }
      })
    XCTAssertNil(pickup.pickup(x: far, y: 120))
    XCTAssertTrue(pickup.waits(x: far, y: 120), "waits to be a click or a drag")
    XCTAssertTrue(pickup.waits(x: 10, y: 120), "the panel's quick menu, once let go")
    XCTAssertTrue(pickup.waits(x: far, y: screen.height - 4), "the frequencies under the graph, once let go")
    XCTAssertTrue(pickup.waits(x: far, y: 5), "the marker readouts at the top: a tap picks one as a touch would")
    XCTAssertFalse(pickup.waits(x: -1, y: 120), "off the screen")
    XCTAssertFalse(pickup.waits(x: far, y: screen.height), "off the screen")
    // The panel's quick menu takes a press before a marker can: one at the grid's left edge isn't picked up from it.
    let left = DragPickup.MarkerPoint(x: pickup.columns.lowerBound + 2, rows: [120], number: 1)
    var edge = pickup
    edge.markers = [left]
    XCTAssertEqual(edge.pickup(x: left.x, y: 120), .marker)
    XCTAssertNil(edge.pickup(x: pickup.columns.lowerBound - 4, y: 120), "the panel's")
    XCTAssertTrue(edge.waits(x: pickup.columns.lowerBound - 4, y: 120))
    XCTAssertNil(edge.pickedUp(x: pickup.columns.lowerBound - 4, y: 120))
  }

  /// The side list's markers are circled where the tinySA draws them: each at the point under its symbol's tip,
  /// and one whose symbol is under another's at its own column, on the held trace.
  func testMarkersSpotsOnThePicture() throws {
    let screen = try Fixture.screen("screen-915-markers-trace2.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let seen = try XCTUnwrap(DragPickup(screen: screen)).markers
    XCTAssertEqual(seen.count, 5)
    let width = screen.width - graph.left
    // The tinySA's list, as it would say them: a sweep point a column.
    let listed = seen.enumerated().map { i, marker in DragPickup.Listed(number: i + 1, index: marker.x - graph.left) }
    let spots = MarkerSpots.find(on: screen, markers: listed, points: width)
    XCTAssertEqual(spots.map(\.number), [1, 2, 3, 4, 5])
    for (spot, marker) in zip(spots, seen) {
      XCTAssertEqual(spot.x, marker.x)
      XCTAssertEqual(spot.y, marker.rows.first, "the point under the symbol's tip")
      XCTAssertTrue(DragPickup.isTrace(screen.pixels[spot.y * screen.width + spot.x]), "on a trace, marker \(spot.number)")
    }
    // A point off, as while a marker is being moved: still its symbol's point.
    let off = listed.map { DragPickup.Listed(number: $0.number, index: $0.index + 1) }
    XCTAssertEqual(MarkerSpots.find(on: screen, markers: off, points: width), spots)
    // A marker with no symbol of its own in sight (markers 7 and 8 sit under marker 1's here; this one is put
    // where no symbol is): at its column, on the highest trace there.
    let alone = try XCTUnwrap(
      stride(from: 60, to: width - 60, by: 7).first { index in seen.allSatisfy { abs($0.x - graph.left - index) > 12 } })
    let hidden = try XCTUnwrap(
      MarkerSpots.find(on: screen, markers: [.init(number: 6, index: alone)], points: width).first)
    XCTAssertEqual(hidden.number, 6)
    XCTAssertEqual(hidden.x, graph.left + alone)
    XCTAssertTrue(DragPickup.isTrace(screen.pixels[hidden.y * screen.width + hidden.x]))
    XCTAssertGreaterThan(hidden.y, graph.top + 16 - 5, "under the readouts' text, which is in the traces' colours too")
    XCTAssertFalse(
      (graph.top + 12..<hidden.y).contains { DragPickup.isTrace(screen.pixels[$0 * screen.width + hidden.x]) },
      "the highest trace under them")
    // No graph (the file browser): no spots.
    XCTAssertEqual(MarkerSpots.find(on: try Fixture.screen("screen-browser.png"), markers: listed, points: width), [])
    // A marker known by its frequency: its sweep point.
    XCTAssertEqual(MarkerSpots.point(of: 915_000_000, start: 902_000_000, stop: 928_000_000, points: 450), 225)
    XCTAssertEqual(MarkerSpots.point(of: 902_000_000, start: 902_000_000, stop: 928_000_000, points: 450), 0)
    XCTAssertEqual(MarkerSpots.point(of: 928_000_000, start: 902_000_000, stop: 928_000_000, points: 450), 449)
    XCTAssertNil(MarkerSpots.point(of: 930_000_000, start: 902_000_000, stop: 928_000_000, points: 450), "off the span")
  }

  /// The waterfall under the grid is the lever's, as the frequencies are: a press there waits, as on the grid.
  func testAPressOnTheWaterfallWaits() throws {
    let screen = try Fixture.screen("screen-915-waterfall-biggest.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let pickup = try XCTUnwrap(DragPickup(screen: screen))
    XCTAssertLessThan(graph.bottom, screen.height - 60, "a waterfall under the grid")
    for y in stride(from: graph.bottom + 4, to: screen.height, by: 20) {
      XCTAssertTrue(pickup.waits(x: screen.width / 2, y: y), "row \(y)")
    }
  }

  /// A marker the picture doesn't show (on a hidden trace, its symbol covered) is found from the tinySA's list, at its
  /// point's column as the firmware works it out (plot.c `trace_into_index_x_array`): point 225 of 450 over the grid's
  /// 450 columns, 30 from the screen's left, is column 256.
  func testAListedMarkerPicksUpAtItsPoint() throws {
    let screen = try Fixture.screen("screen-915.png")
    let bare = try XCTUnwrap(DragPickup(screen: screen))
    let listed = try XCTUnwrap(DragPickup(screen: screen, listed: [.init(number: 3, index: 225)], points: 450))
    let marker = try XCTUnwrap(listed.markers.first { $0.number == 3 })
    XCTAssertEqual(listed.columns.lowerBound, 30)
    XCTAssertEqual(marker.x, 256)
    let row = try XCTUnwrap(marker.rows.first, "the live trace drawn in its column")
    XCTAssertNil(bare.pickup(x: marker.x, y: row), "not seen in the picture")
    XCTAssertEqual(listed.pickup(x: marker.x, y: row), .marker)
    XCTAssertEqual(listed.pickedUp(x: marker.x + 3, y: row), 3, "the one the firmware picks")
    XCTAssertEqual(listed.dragged(to: marker.x + 8), 3)
    XCTAssertNil(listed.dragged(to: marker.x + 60), "the tinySA didn't follow the drag: no marker nobody touched")
  }

  func testTheMarkersListIsReadAsTheTinySAWritesIt() {
    XCTAssertEqual(
      DragPickup.Listed.from("1 449 902217000 -8.20e+00\r\n2 44 911795000 -1.11e+01\r\n"),
      [.init(number: 1, index: 449), .init(number: 2, index: 44)])
    XCTAssertEqual(DragPickup.Listed.from(""), [], "none on")
    XCTAssertNil(DragPickup.Listed.from("usage: marker [n] [on|off|{freq}|{index}]"), "not the list")
  }

  /// The trigger line (TRIGGER on NORMAL or SINGLE), blue across the grid: a press within 10 rows of it drags it.
  func testAPressOnTheTriggerLineDragsIt() throws {
    var screen = try Fixture.screen("screen-915.png")
    let blue = Snapshot.pixel(r: 0, g: 0, b: 255)
    let row = 150
    let graph = try XCTUnwrap(Graph.find(on: screen))
    for x in graph.left..<screen.width where x % 9 != 0 { screen.pixels[row * screen.width + x] = blue }  // gaps
    let pickup = try XCTUnwrap(DragPickup(screen: screen))
    XCTAssertEqual(pickup.triggerLines.map(\.y), [row])
    let x = graph.left + 200
    XCTAssertEqual(pickup.pickup(x: x, y: row), .trigger)
    XCTAssertEqual(pickup.pickup(x: x, y: row + 10), .trigger, "the firmware's own reach below it")
    XCTAssertEqual(pickup.pickup(x: x, y: row - 9), .trigger)
    XCTAssertNil(pickup.pickup(x: x, y: row - 10), "and above")
    XCTAssertNil(pickup.pickup(x: x, y: row + 11))
    XCTAssertNil(try XCTUnwrap(DragPickup(screen: try Fixture.screen("screen-915.png"))).triggerLines.first, "none")
  }

  /// A trace drawn over the trigger line hides it there, but outside MULTI BAND the firmware picks the line up by the
  /// press's row alone: a press over the hidden stretch drags it too. In MULTI BAND a band's line counts only where
  /// it's drawn, over its band.
  func testTheTriggerLineCountsWhereATraceCoversIt() throws {
    var screen = try Fixture.screen("screen-915.png")
    let blue = Snapshot.pixel(r: 0, g: 0, b: 255)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    let row = 150
    let graph = try XCTUnwrap(Graph.find(on: screen))
    for x in graph.left..<screen.width {
      screen.pixels[row * screen.width + x] = (200..<300).contains(x - graph.left) ? yellow : blue
    }
    let covered = graph.left + 250
    let pickup = try XCTUnwrap(DragPickup(screen: screen))
    XCTAssertEqual(pickup.triggerLines.map(\.y), [row], "one line")
    XCTAssertEqual(pickup.pickup(x: covered, y: row + 4), .trigger, "under the trace too")
    let bands = try XCTUnwrap(DragPickup(screen: screen, multiBand: true))
    XCTAssertEqual(bands.triggerLines.count, 2, "drawn in two stretches")
    XCTAssertNil(bands.pickup(x: covered, y: row + 4), "MULTI BAND: where a band's line is drawn only")
    XCTAssertEqual(bands.pickup(x: graph.left + 100, y: row + 4), .trigger)
  }
}
