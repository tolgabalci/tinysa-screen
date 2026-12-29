import XCTest

@testable import TinySAKit

/// Where the app puts the tinySA's markers (`MarkerPlacement`): on the Labels' peaks, marker 1 on the highest and the
/// rest in the List's order, each refined as the firmware refines its own, unused ones off.
final class MarkerPlacementTests: XCTestCase {
  private let span = MarkerPlacement.Span(start: 902_000_000, stop: 928_000_000, points: 450)
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  /// The firmware's own frequencies (main.c `getFrequency`): 26 MHz over 449 steps of 57,906 Hz, the 206 Hz left
  /// spread over them.
  func testAPointsFrequencyAsTheFirmwareHasIt() {
    XCTAssertEqual(span.frequency(of: 0), 902_000_000)
    XCTAssertEqual(span.frequency(of: 1), 902_057_906)
    XCTAssertEqual(span.frequency(of: 2), 902_115_813)
    XCTAssertEqual(span.frequency(of: 100), 907_790_646)
    XCTAssertEqual(span.frequency(of: 449), 928_000_000)
    XCTAssertEqual(span.point(nearest: 907_790_646 + 20_000), 100)
    XCTAssertEqual(span.point(nearest: 1), 0)
    XCTAssertEqual(span.point(nearest: 999_000_000), 449)
    XCTAssertEqual(MarkerPlacement.Span(reply: "902000000 928000000 450"), span)
    XCTAssertNil(MarkerPlacement.Span(reply: "902000000 928000000"))
  }

  /// The top of the parabola through the point and its neighbours (sa_core.c `interpolate_maximum`).
  func testAFrequencyRefinedAsTheFirmwareRefinesIt() {
    var levels = Array(repeating: -90.0, count: 450)
    levels[99] = -30
    levels[100] = -20
    levels[101] = -26
    // 57,906 / 2 × (−30 + 26) / (−30 + 40 − 26) = 7,238.25 Hz to the right, toward the higher neighbour.
    XCTAssertEqual(MarkerPlacement.refined(100, levels: levels, span: span), 907_790_646 + 7_238)
    levels[101] = -30
    XCTAssertEqual(MarkerPlacement.refined(100, levels: levels, span: span), 907_790_646)
    XCTAssertEqual(MarkerPlacement.refined(0, levels: levels, span: span), 902_000_000)
    XCTAssertEqual(MarkerPlacement.refined(449, levels: levels, span: span), 928_000_000)
    // A flat top (the parabola's top far away): kept within half a spacing, on the point.
    levels[99] = -20
    levels[101] = -20.000001
    let refined = MarkerPlacement.refined(100, levels: levels, span: span)
    XCTAssertLessThan(abs(refined - 907_790_646), 57_906 / 2)
  }

  /// By frequency inside the span, by point at its ends, where the firmware's search by frequency doesn't look.
  func testAMarkerSetByFrequencyOrByPoint() {
    let place = { (point: Int) in
      MarkerPlacement.place(3, at: .init(point: point, frequency: self.span.frequency(of: point)), span: self.span)
    }
    XCTAssertEqual(place(100), "marker 3 907790646")
    XCTAssertEqual(place(447), "marker 3 \(span.frequency(of: 447))")
    XCTAssertEqual(place(0), "marker 3 0")
    XCTAssertEqual(place(448), "marker 3 448")
    XCTAssertEqual(place(449), "marker 3 449")
  }

  /// Three peaks on the held trace.
  private func threePeaks() -> (peaks: [MarkerPlacement.Peak], levels: [Double]) {
    var levels = Array(repeating: -90.0, count: 450)
    for (point, level) in [(50, -20.0), (200, -10.0), (300, -30.0)] {
      levels[point - 1] = level - 4
      levels[point] = level
      levels[point + 1] = level - 6
    }
    let peaks = [
      MarkerPlacement.Peak(number: 1, frequency: span.frequency(of: 200), time: start.addingTimeInterval(5)),
      MarkerPlacement.Peak(number: 2, frequency: span.frequency(of: 50), time: start.addingTimeInterval(10)),
      MarkerPlacement.Peak(number: 3, frequency: span.frequency(of: 300), time: start.addingTimeInterval(1)),
    ]
    return (peaks, levels)
  }

  /// Marker 1 on the highest, then the List's order: by time the oldest first, by level the strongest.
  func testMarkerOneOnTheHighestThenTheListsOrder() {
    let (peaks, levels) = threePeaks()
    let byTime = MarkerPlacement.spots(for: peaks, count: 5, order: .time, levels: levels, span: span)
    XCTAssertEqual(byTime.map(\.point), [200, 300, 50])
    XCTAssertEqual(byTime[0].frequency, MarkerPlacement.refined(200, levels: levels, span: span))
    let byLevel = MarkerPlacement.spots(for: peaks, count: 5, order: .level, levels: levels, span: span)
    XCTAssertEqual(byLevel.map(\.point), [200, 50, 300])
    let byFrequency = MarkerPlacement.spots(for: peaks, count: 5, order: .frequency, levels: levels, span: span)
    XCTAssertEqual(byFrequency.map(\.point), [200, 50, 300], "marker 1 on the highest, then the lowest frequency")
    XCTAssertEqual(
      MarkerPlacement.spots(for: peaks, count: 2, order: .time, levels: levels, span: span).map(\.point), [200, 300])
    XCTAssertEqual(
      MarkerPlacement.spots(for: peaks, count: 20, order: .time, levels: levels, span: span).count, 3)
    XCTAssertEqual(MarkerPlacement.spots(for: [], count: 5, order: .time, levels: levels, span: span), [])
    XCTAssertEqual(
      MarkerPlacement.spots(for: peaks, count: 5, order: .time, levels: [], span: span), [], "levels of another span")
  }

  /// A low peak beside a strong one has its marker on its own top, not on the strong one's slope: Trace 2 of a tinySA
  /// Ultra+ ZS406 on v1.4-345 with RFID traffic, where 909.35 MHz had three markers.
  func testALowPeakBesideAStrongOneKeepsItsMarker() {
    var levels = Array(repeating: -74.0, count: 450)
    levels.replaceSubrange(110..<136, with: [
      -69.0, -60.5, -57.0, -65.0, -68.0, -67.8, -63.5, -57.5, -59.8, -66.3, -67.5, -43.8, -35.3,
      -29.3, -18.8, -17.8, -14.3, -14.0, -14.3, -15.8, -16.3, -23.3, -31.3, -40.3, -46.3, -58.8,
    ])
    var held = HeldPeaks()
    let peaks = held.peaks(in: levels, span: span, count: 5, rule: .standard, at: start)
    let spots = MarkerPlacement.spots(for: peaks, count: 5, order: .frequency, levels: levels, span: span)
    XCTAssertEqual(spots.map(\.point), [127, 112, 117])
  }

  /// Two peaks a few points apart: each on its own point.
  func testTwoPeaksNeverShareAPoint() {
    var levels = Array(repeating: -90.0, count: 450)
    levels[100] = -10
    let peaks = [
      MarkerPlacement.Peak(number: 1, frequency: span.frequency(of: 100)),
      MarkerPlacement.Peak(number: 2, frequency: span.frequency(of: 104)),
    ]
    let spots = MarkerPlacement.spots(for: peaks, count: 8, order: .level, levels: levels, span: span)
    XCTAssertEqual(spots.map(\.point), [100, 104])
  }

  /// The first time every marker is set (each coming on put on the held trace first); then only what changed: a
  /// marker moved, one turned off with no peak, one back on.
  func testOnlyWhatChangedIsSent() {
    var placement = MarkerPlacement()
    XCTAssertNil(placement.placed)
    XCTAssertFalse(placement.noneOn)
    XCTAssertEqual(placement.letGo, [])
    let (peaks, levels) = threePeaks()
    let spots = MarkerPlacement.spots(for: peaks, count: 5, order: .time, levels: levels, span: span)
    let first = placement.commands(for: Array(spots.prefix(2)), span: span)
    XCTAssertEqual(
      first,
      [
        "marker 1 trace 2", "marker 1 delta off", "marker 1 \(spots[0].frequency)",
        "marker 2 trace 2", "marker 2 delta off", "marker 2 \(spots[1].frequency)",
      ] + (3...8).flatMap { ["marker \($0) tracking off", "marker \($0) off"] })
    XCTAssertEqual(placement.on, [1, 2])
    XCTAssertEqual(placement.commands(for: Array(spots.prefix(2)), span: span), [])
    // A few hertz off: left where it is.
    var nudged = Array(spots.prefix(2))
    nudged[1].frequency += 1_000
    XCTAssertEqual(placement.commands(for: nudged, span: span), [])
    XCTAssertEqual(placement.commands(for: [spots[0], spots[2]], span: span), ["marker 2 \(spots[2].frequency)"])
    XCTAssertEqual(
      placement.commands(for: [spots[0]], span: span), ["marker 1 on", "marker 2 tracking off", "marker 2 off"],
      "the one that stays chosen first (`ActiveMarker`)")
    XCTAssertEqual(
      placement.commands(for: [spots[0], spots[1]], span: span),
      ["marker 2 trace 2", "marker 2 delta off", "marker 2 \(spots[1].frequency)"])
    XCTAssertEqual(placement.letGo, ["marker 1 tracking on", "marker 2 tracking on"])
    XCTAssertEqual(
      placement.commands(for: [], span: span),
      ["marker 1 tracking off", "marker 1 off", "marker 2 tracking off", "marker 2 off"])
    XCTAssertTrue(placement.noneOn)
    XCTAssertEqual(placement.letGo, ["marker 1 tracking on", "marker 2 tracking on"], "until those went for sure")
    placement.confirmed()
    XCTAssertEqual(placement.letGo, [])
    placement.forget()
    XCTAssertNil(placement.placed)
  }

  // MARK: From the review of 902aa3a

  private func spot(_ point: Int) -> MarkerPlacement.Spot {
    MarkerPlacement.Spot(point: point, frequency: span.frequency(of: point))
  }

  /// Each marker stays on its signal while it's held, so the readouts stay put: a peak gone frees its marker, a new
  /// one takes the lowest free, and marker 1 swaps with whichever marker had the new highest.
  func testMarkersStayOnTheirSignals() {
    var placement = MarkerPlacement()
    // Peaks 7 (highest), 3 and 9, in the List's order.
    var slots = placement.assign([(7, spot(100)), (3, spot(200)), (9, spot(300))])
    XCTAssertEqual(slots.prefix(3).map { $0?.point }, [100, 200, 300])
    // Peak 3 gone, a new peak 4 at the end of the List: it takes marker 2, peak 9 stays on marker 3.
    slots = placement.assign([(7, spot(100)), (9, spot(300)), (4, spot(400))])
    XCTAssertEqual(slots.prefix(4).map { $0?.point }, [100, 400, 300, nil])
    // Peak 9 now the highest: it takes marker 1, peak 7 its marker 3; peak 4 stays on marker 2.
    slots = placement.assign([(9, spot(300)), (7, spot(100)), (4, spot(400))])
    XCTAssertEqual(slots.prefix(4).map { $0?.point }, [300, 400, 100, nil])
    // A peak moved a few points stays on its marker.
    slots = placement.assign([(9, spot(302)), (7, spot(100)), (4, spot(400))])
    XCTAssertEqual(slots.prefix(3).map { $0?.point }, [302, 400, 100])
    XCTAssertEqual(placement.assign([]), Array(repeating: nil, count: 8))
  }

  /// The markers that may be on with their tracking off: those placed and those about to be, kept through a placement
  /// that may not have gone, all handed back as the app lets go.
  func testEveryMarkerThatMayBeOnIsHandedBack() {
    var placement = MarkerPlacement()
    _ = placement.commands(slots: [spot(100), spot(200)] + Array(repeating: nil, count: 6), span: span)
    XCTAssertEqual(placement.mayBeOn, [1, 2], "about to come on")
    placement.confirmed()
    _ = placement.commands(slots: [spot(100), nil, spot(300)] + Array(repeating: nil, count: 5), span: span)
    XCTAssertEqual(placement.mayBeOn, [1, 2, 3], "marker 2 not off for sure yet")
    placement.unknown()  // that one may not have gone
    XCTAssertNil(placement.placed)
    XCTAssertEqual(placement.letGo, ["marker 1 tracking on", "marker 2 tracking on", "marker 3 tracking on"])
    // Placed again in full: every marker set.
    let commands = placement.commands(slots: [spot(100), nil, spot(300)] + Array(repeating: nil, count: 5), span: span)
    XCTAssertEqual(commands.filter { $0.hasSuffix(" off") && !$0.contains("delta") && !$0.contains("tracking") }.count, 6)
    placement.confirmed()
    XCTAssertEqual(placement.mayBeOn, [1, 3])
    placement.forget()
    XCTAssertEqual(placement.letGo, [])
  }

  /// A placement that went through after the app let go of the tinySA (a feeder's borrow ran the jobs left): what it
  /// turned on is handed back at the next let-go, and so is what may be on across a restart of the placing.
  func testMarkersSetAfterALetGoAreHandedBackLater() {
    var placement = MarkerPlacement()
    _ = placement.commands(slots: [spot(100), spot(200)] + Array(repeating: nil, count: 6), span: span)
    placement.forget()  // let go meanwhile: handed back, forgotten
    XCTAssertEqual(placement.letGo, [])
    placement.rearm([1, 2])  // then the placement went through
    XCTAssertEqual(placement.letGo, ["marker 1 tracking on", "marker 2 tracking on"])
    let again = MarkerPlacement(handingBack: placement.mayBeOn)
    XCTAssertEqual(again.letGo, ["marker 1 tracking on", "marker 2 tracking on"])
    XCTAssertNil(again.placed)
  }

  /// MEASURE owns the markers while it runs (OCCUPIED WIDTH, SNR and the others place them): no marker command goes,
  /// neither a placement, a move, a marker turned off nor one handed back, and nothing is taken as set. Off again, the
  /// placement resumes once the held trace is read afresh, and sets every marker, as the firmware reset them.
  func testNoMarkerCommandWhileAMeasurementRuns() {
    var placement = MarkerPlacement()
    let two = [spot(100), spot(200)] + Array(repeating: nil, count: 6)
    XCTAssertFalse(placement.commands(slots: two, span: span).isEmpty)
    placement.confirmed()
    XCTAssertTrue(placement.measuring("OCCUPIED WIDTH"))
    XCTAssertFalse(placement.measuring("OCCUPIED WIDTH"), "told again: no change")
    XCTAssertTrue(placement.standsAside)
    XCTAssertEqual(placement.letGo, [], "its markers aren't handed back")
    XCTAssertEqual(placement.commands(slots: two, span: span), [], "nor placed")
    XCTAssertEqual(placement.commands(slots: [spot(300)] + Array(repeating: nil, count: 7), span: span), [], "nor moved")
    XCTAssertEqual(placement.commands(slots: Array(repeating: nil, count: 8), span: span), [], "nor turned off")
    XCTAssertNil(placement.placed)
    let before = placement.measureChanges  // a read of the held trace begun while it ran
    XCTAssertTrue(placement.measuring(nil))
    XCTAssertFalse(placement.standsAside)
    XCTAssertTrue(placement.awaitsLevels)
    XCTAssertEqual(placement.commands(slots: two, span: span), [], "not on the levels known before it ended")
    placement.levelsRead(since: before)
    XCTAssertFalse(placement.mayPlace, "read before it ended: not fresh")
    placement.levelsRead(since: placement.measureChanges)
    XCTAssertTrue(placement.mayPlace)
    let back = placement.commands(slots: two, span: span)
    XCTAssertEqual(
      back,
      [
        "marker 1 trace 2", "marker 1 delta off", "marker 1 \(spot(100).frequency)",
        "marker 2 trace 2", "marker 2 delta off", "marker 2 \(spot(200).frequency)",
      ] + (3...8).flatMap { ["marker \($0) tracking off", "marker \($0) off"] },
      "every marker set afresh")
  }

  /// A placement asks for the tinySA's list of its markers last, so the side list has them as just placed; the list is
  /// the last reply, once every line was answered.
  func testAPlacementListsTheMarkersAfter() {
    let commands = ["marker 1 917590000", "marker 2 tracking off", "marker 2 off"]
    XCTAssertEqual(MarkerPlacement.listing(commands), commands + ["marker"])
    let list = "1 270 917590000 -3.10e+00\r\n"
    XCTAssertEqual(MarkerPlacement.list(in: ["", "", "", list], placing: commands), list)
    XCTAssertNil(MarkerPlacement.list(in: ["", ""], placing: commands), "not every line answered")
  }

  /// The list asked with a placement counts only if it shows every marker the app has on where it put it (a point
  /// either way): an empty reply, or the list from before the placement, doesn't.
  func testAListShowsTheMarkersAsPlaced() {
    var placement = MarkerPlacement()
    XCTAssertFalse(placement.shows(""), "nothing placed yet")
    _ = placement.commands(slots: [spot(100), nil, spot(300)] + Array(repeating: nil, count: 5), span: span)
    func line(_ n: Int, _ point: Int) -> String { "\(n) \(point) \(span.frequency(of: point)) -3.10e+00\r\n" }
    XCTAssertTrue(placement.shows(line(1, 100) + line(3, 301)))
    XCTAssertTrue(placement.shows(line(1, 100) + line(2, 50) + line(3, 300)), "another marker on too")
    XCTAssertFalse(placement.shows(""), "an empty reply")
    XCTAssertFalse(placement.shows(line(1, 100)), "marker 3 missing")
    XCTAssertFalse(placement.shows(line(1, 100) + line(3, 200)), "marker 3 where it was before")
    XCTAssertFalse(placement.shows("marker\r\n" + line(1, 100) + line(3, 300)), "not the list alone")
    placement.pin(3)
    XCTAssertTrue(placement.shows(line(1, 100)), "the person's marker is theirs")
  }

  // MARK: Markers the person moved

  /// A marker the person moved is theirs: no target, no command, not handed back; the highest goes on the lowest
  /// marker free, the others on the remaining peaks. Clear Peaks gives it back: every marker set again.
  func testAPinnedMarkerIsLeftWhereThePersonPutIt() {
    var placement = MarkerPlacement()
    let slots = placement.assign([(7, spot(100)), (3, spot(200)), (9, spot(300))])
    _ = placement.commands(slots: slots, span: span)
    placement.confirmed()
    XCTAssertTrue(placement.pin(1, at: 250))
    XCTAssertFalse(placement.pin(1), "pinned already")
    XCTAssertEqual(placement.pinned, [1: 250])
    XCTAssertEqual(placement.on, [2, 3])
    XCTAssertFalse(placement.noneOn)
    // The highest on marker 2 (marker 1 pinned), peak 9 stays on marker 3.
    let next = placement.assign([(7, spot(100)), (9, spot(300))])
    XCTAssertEqual(next.prefix(4).map { $0?.point }, [nil, 100, 300, nil])
    let commands = placement.commands(slots: next, span: span)
    XCTAssertFalse(commands.contains { $0.hasPrefix("marker 1 ") }, "\(commands)")
    XCTAssertEqual(commands.filter { $0.hasPrefix("marker 2 ") }.count, 1)
    placement.confirmed()
    XCTAssertEqual(placement.letGo, ["marker 2 tracking on", "marker 3 tracking on"])
    // No more targets than markers free.
    let many = (1...9).map { (peak: $0, spot: spot($0 * 40)) }
    XCTAssertEqual(placement.assign(many).compactMap { $0 }.count, 7)
    XCTAssertNil(placement.assign(many)[0])
    // Given back.
    XCTAssertEqual(placement.release(), [1])
    XCTAssertNil(placement.placed)
    XCTAssertEqual(placement.pinned, [:])
    let all = placement.commands(slots: placement.assign([(7, spot(100))]), span: span)
    XCTAssertTrue(all.contains("marker 1 trace 2"), "\(all)")
    XCTAssertTrue(all.contains("marker 2 off"), "\(all)")
    // Kept through what forgets the app's own (a let-go, a program at work): the person's still.
    XCTAssertTrue(placement.pin(4))
    placement.forget()
    XCTAssertEqual(Array(placement.pinned.keys), [4])
  }

  /// Started again after a moment away (the tinySA gone, a feeder's pictures), on the same tinySA: the markers the
  /// person moved stay theirs, never handed back.
  func testPinsCarryOverToTheSameTinySA() {
    var placement = MarkerPlacement()
    _ = placement.commands(slots: [spot(100), spot(200)] + Array(repeating: nil, count: 6), span: span)
    placement.confirmed()
    placement.pin(2, at: 250)
    placement.unknown()
    let again = MarkerPlacement(handingBack: placement.mayBeOn.union([2]), pinned: placement.pinned)
    XCTAssertEqual(again.pinned, [2: 250])
    XCTAssertEqual(again.letGo, ["marker 1 tracking on"])
    var next = again
    XCTAssertNil(next.assign([(7, spot(100)), (9, spot(300))])[1], "marker 2 isn't given a target")
  }

  /// A pinned marker the tinySA's list shows off (the tinySA turned off and on, the marker turned off at it) is given
  /// back: placed again with the rest, not counted against Number of peaks for nothing.
  func testAPinnedMarkerShownOffIsGivenBack() throws {
    var placement = MarkerPlacement()
    _ = placement.commands(slots: [spot(100), spot(200), spot(300)] + Array(repeating: nil, count: 5), span: span)
    placement.confirmed()
    placement.pin(2, at: 250)
    placement.pin(3, at: 310)
    func line(_ n: Int, _ point: Int) -> String { "\(n) \(point) \(span.frequency(of: point)) -1.00e+01" }
    let list = try XCTUnwrap(MarkerPlacement.listed([line(1, 100), line(3, 310)].joined(separator: "\r\n")))
    XCTAssertEqual(placement.unpinOff(in: list), [2])
    XCTAssertEqual(Array(placement.pinned.keys), [3])
    XCTAssertNil(placement.placed, "every marker set at the next placement")
    XCTAssertEqual(placement.unpinOff(in: list), [])
  }

  /// The peaks the pinned markers are on are left to them.
  func testTheOthersTakeThePeaksThePinnedArentOn() {
    let (peaks, levels) = threePeaks()
    let all = MarkerPlacement.targets(for: peaks, count: 3, order: .level, levels: levels, span: span)
    XCTAssertEqual(all.count, 3)
    let pinnedOn = all[0].spot.point
    let rest = MarkerPlacement.targets(
      for: peaks, count: 3, order: .level, levels: levels, span: span, avoiding: [pinnedOn + 2])
    XCTAssertEqual(rest.map(\.spot.point), Array(all.dropFirst()).map(\.spot.point))
  }

  /// A `marker` list that shows one of the app's markers elsewhere (more than a point away, at another frequency, the
  /// span the same): moved at the tinySA. A point's difference, another span or a marker the app didn't place isn't.
  func testAMarkerMovedAtTheTinySAIsSeenInItsList() throws {
    var placement = MarkerPlacement()
    _ = placement.commands(slots: [spot(100), spot(200)] + Array(repeating: nil, count: 6), span: span)
    placement.confirmed()
    func line(_ n: Int, _ point: Int) -> String { "\(n) \(point) \(span.frequency(of: point)) -1.00e+01" }
    let list = try XCTUnwrap(MarkerPlacement.listed([line(1, 101), line(2, 260), line(5, 30)].joined(separator: "\r\n")))
    XCTAssertEqual(list[2], spot(260))
    XCTAssertEqual(placement.moved(in: list, span: span), [2])
    let other = MarkerPlacement.Span(start: 433_050_000, stop: 434_790_000, points: 450)
    XCTAssertEqual(placement.moved(in: list, span: other), [], "another span: not a move")
    // The firmware keeping a marker's frequency as the span changes moves its point, not its frequency.
    var kept = list
    kept[2] = MarkerPlacement.Spot(point: 260, frequency: span.frequency(of: 200))
    XCTAssertEqual(placement.moved(in: kept, span: span), [])
    placement.pin(2)
    XCTAssertEqual(placement.moved(in: list, span: span), [])
    XCTAssertEqual(placement.pinnedPoints, [260], "its point noted")
    XCTAssertNil(MarkerPlacement.listed("usage: marker [n] [on|off|{freq}]"))
    XCTAssertEqual(MarkerPlacement.listed("")?.isEmpty, true)
  }

  // MARK: Markers the person turned off

  /// The app's own round over a held trace, as `HeldMarkers` goes: the peaks, those free again, the markers placed.
  private struct Round {
    var placement = MarkerPlacement()
    var peaks = HeldPeaks()
    var count = 5
    let span: MarkerPlacement.Span

    static func levels(_ tops: [Int: Double]) -> [Double] {
      var levels = Array(repeating: -90.0, count: 450)
      for (point, level) in tops {
        for (i, down) in [(-2, 40.0), (-1, 6), (0, 0), (1, 6), (2, 40)] { levels[point + i] = max(levels[point + i], level - down) }
      }
      return levels
    }

    /// The commands sent for a held trace with `tops`, by point.
    @discardableResult
    mutating func place(_ tops: [Int: Double]) -> [String] {
      let levels = Self.levels(tops)
      let held = peaks.peaks(
        in: levels, span: span, count: count, rule: .standard, keeping: placement.watched, at: Date())
      _ = placement.free(peaks: peaks)
      let targets = MarkerPlacement.targets(
        for: held.filter { !placement.off.values.contains($0.number) }, count: count, order: .level, levels: levels,
        span: span, avoiding: placement.pinnedPoints, leaving: placement.off.values.compactMap(peaks.point(of:)))
      let commands = placement.commands(slots: placement.assign(targets), span: span)
      placement.confirmed()
      return commands
    }

    /// Where the app has each marker on.
    var on: [Int: Int] {
      Dictionary(uniqueKeysWithValues: placement.on.map { ($0, placement.placed![$0 - 1]!.point) })
    }

    /// The tinySA's list with `gone` turned off at it, judged. The markers left off.
    mutating func turnOff(_ gone: Int...) -> [Int] {
      let list = self.list(without: gone)
      return placement.turnedOff(placement.missing(in: list, span: span), span: span, peaks: &peaks)
    }

    func list(without gone: [Int] = [], and more: [Int: Int] = [:]) -> [Int: MarkerPlacement.Spot] {
      let points = on.merging(placement.pinned.compactMapValues { $0 }) { $1 }.merging(more) { $1 }
      return points.filter { !gone.contains($0.key) }.mapValues { .init(point: $0, frequency: span.frequency(of: $0)) }
    }
  }

  /// A marker turned off at the tinySA stays off while its peak is held, whatever the other peaks do, and no other
  /// marker takes that peak. Once the peak is gone the marker is free, and a new peak at the same place gets one.
  func testAMarkerTurnedOffStaysOffWhileItsPeakIsHeld() {
    var round = Round(span: span)
    round.place([50: -20, 150: -30, 250: -40])
    XCTAssertEqual(round.on, [1: 50, 2: 150, 3: 250])
    XCTAssertEqual(round.turnOff(2), [2])
    XCTAssertEqual(round.placement.letGo, ["marker 1 tracking on", "marker 3 tracking on"])
    XCTAssertEqual(round.place([50: -20, 150: -30, 250: -40]), [], "nothing to send")
    // Its peak a point on and higher, another peak come and one beside it: marker 2 is left alone.
    let commands = round.place([50: -20, 151: -28, 157: -35, 250: -40, 350: -25])
    XCTAssertFalse(commands.contains { $0.hasPrefix("marker 2 ") }, "\(commands)")
    XCTAssertEqual(round.on, [1: 50, 3: 250, 4: 350, 5: 157])
    // Its peak gone: free for the next one.
    round.place([50: -20, 250: -40, 350: -25])
    XCTAssertEqual(round.placement.off, [:])
    XCTAssertEqual(round.on, [1: 50, 3: 250, 4: 350])
    round.place([50: -20, 151: -28, 250: -40, 350: -25])
    XCTAssertEqual(round.on, [1: 50, 2: 151, 3: 250, 4: 350])
  }

  /// Its peak passed by higher ones, more than Number of peaks, or by one that raises the bar over it: held all the same.
  func testAMarkerTurnedOffStaysOffWhenItsPeakIsPassedByOthers() {
    var round = Round(count: 2, span: span)
    round.place([50: -50, 150: -60])
    // Passed before the tinySA's list told of it.
    _ = round.peaks.peaks(
      in: Round.levels([50: -50, 150: -60, 250: -40]), span: span, count: 2, rule: .standard,
      keeping: round.placement.watched, at: Date())
    XCTAssertEqual(round.turnOff(2), [2])
    round.place([50: -50, 150: -60, 250: -40, 350: -45])
    XCTAssertEqual(Set(round.on.values), [250, 350])
    round.place([50: 0, 150: -75])
    XCTAssertEqual(round.on, [1: 50])
    round.place([50: -50, 150: -60])
    XCTAssertEqual(round.on, [1: 50], "still off")
  }

  /// The peak of a marker turned off gone in the look another comes in, far away: the marker is free, the other marked.
  /// Its number went to the other, which had no marker, and the marker stayed off.
  func testANewPeakDoesntTakeTheNumberOfOneGone() {
    var round = Round(span: span)
    round.place([50: -20, 150: -30])
    XCTAssertEqual(round.turnOff(2), [2])
    round.place([50: -20, 300: -30])
    XCTAssertEqual(round.placement.off, [:])
    XCTAssertEqual(round.on, [1: 50, 2: 300])
  }

  /// The peak of a marker turned off gone, others held as near as a peak's own top may wander (channels 8 points apart,
  /// as an RFID reader's), marked or past the Number of peaks: none of them takes its place.
  func testAPeakGoneDoesntPassToOneBesideIt() {
    for count in [2, 5] {
      var round = Round(count: count, span: span)
      let tops = [50: -20.0, 150: -30, 158: -40, 142: -42]
      round.place(tops)
      XCTAssertEqual(round.on[2], 150)
      XCTAssertEqual(round.turnOff(2), [2])
      round.place(tops)
      XCTAssertEqual(round.placement.off.keys.sorted(), [2])
      round.place(tops.filter { $0.key != 150 })
      XCTAssertEqual(round.placement.off, [:], "count \(count)")
      XCTAssertEqual(round.on.count, min(count, 3))
    }
  }

  /// The peak of a marker turned off lost in a higher one that comes close beside it, no top any more: held as long as
  /// the trace holds its level, as with Peak hold time at Until Cleared.
  func testAPeakLostInAHigherOneIsHeldStill() {
    var round = Round(span: span)
    round.place([50: -20, 150: -30, 153: -31])
    XCTAssertEqual(round.on, [1: 50, 2: 150, 3: 153])
    XCTAssertEqual(round.turnOff(2), [2])
    let merged = [50: -20.0, 150: -30, 151: -29, 152: -24, 153: -31]
    round.place(merged)
    XCTAssertEqual(round.placement.off.keys.sorted(), [2])
    XCTAssertEqual(round.on, [1: 50, 3: 152])
    round.place([50: -20, 153: -31])
    XCTAssertEqual(round.placement.off, [:], "let go")
  }

  /// Marker 1 turned off: the others stay on their signals, none moves to the highest in its place. On again at the
  /// tinySA: the app's own, on the peak it was on.
  func testMarkerOneTurnedOffAndOnAgain() {
    var round = Round(span: span)
    let tops = [50: -20.0, 150: -30, 250: -40]
    round.place(tops)
    XCTAssertEqual(round.turnOff(1), [1])
    XCTAssertEqual(round.place(tops), [])
    XCTAssertEqual(round.on, [2: 150, 3: 250])
    round.placement.unknown()  // a program's session
    XCTAssertEqual(round.placement.turnedOn(in: round.list(and: [1: 50])), [], "a program's, maybe")
    XCTAssertTrue(round.place(tops).contains("marker 1 off"))
    XCTAssertEqual(round.placement.turnedOn(in: round.list()), [])
    XCTAssertEqual(round.placement.turnedOn(in: round.list(and: [1: 50]), graphShown: false), [], "its menu open still")
    XCTAssertEqual(round.place(tops), [], "and nothing sent under it")
    XCTAssertEqual(round.placement.turnedOn(in: round.list(and: [1: 50])), [1])
    XCTAssertTrue(round.place(tops).contains("marker 1 trace 2"))
    XCTAssertEqual(round.on, [1: 50, 2: 150, 3: 250])
  }

  /// Turned on again there once higher peaks have the Number of peaks: on, in place of the last marker, and no more of
  /// them on. It was turned off again at once.
  func testAMarkerTurnedOnAgainStaysOnPastTheNumberOfPeaks() {
    var round = Round(count: 3, span: span)
    round.place([50: -20, 150: -40, 250: -30])
    XCTAssertEqual(round.on, [1: 50, 2: 250, 3: 150])
    XCTAssertEqual(round.turnOff(3), [3])
    let tops = [50: -20.0, 150: -40, 250: -30, 350: -25]
    round.place(tops)
    XCTAssertEqual(round.on, [1: 50, 2: 250, 4: 350])
    XCTAssertEqual(round.placement.turnedOn(in: round.list(and: [3: 150])), [3])
    let commands = round.place(tops)
    XCTAssertEqual(round.on, [1: 50, 2: 250, 3: 350])
    XCTAssertTrue(commands.contains("marker 4 off"), "\(commands)")
    XCTAssertEqual(round.place(tops), [])
  }

  /// Clear Peaks and another Peaks choice (`release`), the held trace started over and MEASURE each give it back. A list
  /// under another span than the markers were placed in tells nothing.
  func testWhatGivesAMarkerTurnedOffBack() {
    let tops = [50: -20.0, 150: -30]
    for (what, back) in [
      ("release", { XCTAssertEqual($0.release(), [2]) }), ("startedOver", { $0.startedOver() }),
      ("measuring", {
        $0.measuring("SNR")
        $0.measuring(nil)
        $0.levelsRead(since: $0.measureChanges)
      }),
    ] as [(String, (inout MarkerPlacement) -> Void)] {
      var round = Round(span: span)
      round.place(tops)
      XCTAssertEqual(round.turnOff(2), [2])
      back(&round.placement)
      round.place(tops)
      XCTAssertEqual(round.on, [1: 50, 2: 150], what)
    }
    var round = Round(span: span)
    round.place(tops)
    XCTAssertEqual(round.placement.missing(in: [:], span: span), [1, 2])
    XCTAssertEqual(round.placement.missing(in: [:], span: .init(start: 1, stop: 900, points: 450)), [])
  }

  /// The person turned off the last marker on: Peaks goes back. Not when the app did, their marker off before it.
  func testWhoTurnedTheLastMarkerOff() {
    var round = Round(span: span)
    round.place([50: -20, 150: -30])
    XCTAssertEqual(round.turnOff(2), [2])
    round.place([150: -30])
    XCTAssertTrue(round.placement.noneOn)
    XCTAssertFalse(round.placement.emptied, "the app's doing")
    round.place([50: -20, 150: -30])
    XCTAssertEqual(round.turnOff(1), [1])
    XCTAssertTrue(round.placement.noneOn)
    XCTAssertTrue(round.placement.emptied)
    XCTAssertEqual(round.place([50: -20, 150: -30]), [], "and the app sends nothing")
  }

  /// A marker the person moved, then turned off: left off as the others where it was on a held peak, else given back.
  func testAPinnedMarkerTurnedOff() {
    var round = Round(span: span)
    let tops = [50: -20.0, 150: -30, 250: -40]
    round.place(tops)
    round.placement.pin(3, at: 152)  // on marker 2's peak, which goes to it
    round.placement.pin(1, at: 400)
    round.place(tops)
    XCTAssertEqual(round.on, [2: 50, 4: 250])
    XCTAssertEqual(round.turnOff(1, 3), [3])
    XCTAssertEqual(round.placement.unpinOff(in: round.list(without: [1])), [1])
    round.place(tops)
    XCTAssertEqual(round.on, [1: 50, 4: 250])
    XCTAssertEqual(round.placement.off.keys.sorted(), [3])
  }

  /// The marker moved onto a held peak past the Number of peaks, then turned off: left off while that one is held.
  func testAPinnedMarkerTurnedOffOnAPeakPastTheNumberOfPeaks() {
    var round = Round(count: 2, span: span)
    let tops = [50: -20.0, 150: -30, 250: -40, 350: -45]
    round.place(tops)
    round.placement.pin(2, at: 251)
    round.place(tops)
    XCTAssertEqual(round.turnOff(2), [2])
    round.place(tops)
    round.place(tops)
    XCTAssertEqual(round.placement.off.keys.sorted(), [2])
    XCTAssertEqual(round.on, [1: 50, 3: 150])
    round.place(tops.filter { $0.key != 250 })
    XCTAssertEqual(round.placement.off, [:])
  }

  /// The app's placing started again on the same tinySA (another program had shown its pictures a moment): the marker
  /// turned off is off still, and the first placement, which sets every marker, keeps it so.
  func testAMarkerTurnedOffCarriesOverToTheSameTinySA() {
    var round = Round(span: span)
    round.place([50: -20, 150: -30])
    XCTAssertEqual(round.turnOff(2), [2])
    round.placement.unknown()
    round.placement = MarkerPlacement(
      handingBack: round.placement.mayBeOn, pinned: round.placement.pinned, off: round.placement.off)
    XCTAssertEqual(round.placement.letGo, ["marker 1 tracking on"])
    XCTAssertTrue(round.place([50: -20, 150: -30]).contains("marker 2 off"))
    XCTAssertEqual(round.on, [1: 50])
    round.place([50: -20])
    round.place([50: -20, 150: -30])
    XCTAssertEqual(round.on, [1: 50, 2: 150], "another peak there")
  }

  // MARK: Trace 2's own peaks

  /// The markers go on the held trace's own tops, by the Labels' rule: a double peak with a shallow dip is one signal,
  /// one marker on its higher tip; a flank is never a top; noise isn't one. Each keeps its number from one look to the
  /// next while its top stays within a few points; a new one takes the lowest number free.
  func testTheHeldTracesOwnPeaks() {
    let span = MarkerPlacement.Span(start: 902_000_000, stop: 928_000_000, points: 450)
    var levels = Array(repeating: -80.0, count: 450)
    for (i, level) in [48: -40.0, 49: -20, 50: -8, 51: -20, 52: -45] { levels[i] = level }  // a peak and its flanks
    for (i, level) in [98: -30.0, 99: -12, 100: -8, 101: -11, 102: -12, 103: -9.5, 104: -14, 105: -40] {
      levels[i] = level  // a double peak, a 2.5 dB dip between its tips
    }
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    var peaks = HeldPeaks()
    let first = peaks.peaks(in: levels, span: span, count: 8, rule: .standard, at: start)
    XCTAssertEqual(first.map { span.point(nearest: $0.frequency) }, [50, 100])
    XCTAssertEqual(first.map(\.number), [1, 2])
    // The first a point to the right, the double peak's tip as it was, a new one at point 300: numbers kept, the new
    // one the lowest free.
    levels[50] = -20
    levels[51] = -7
    levels[300] = -30
    let second = peaks.peaks(in: levels, span: span, count: 8, rule: .standard, at: start.addingTimeInterval(1))
    XCTAssertEqual(second.map { span.point(nearest: $0.frequency) }, [51, 100, 300])
    XCTAssertEqual(second.map(\.number), [1, 2, 3])
    XCTAssertEqual(second.first?.time, start, "came at the first look")
    // The first gone: a new one takes its number.
    for i in 48...52 { levels[i] = -80 }
    levels[400] = -25
    let third = peaks.peaks(in: levels, span: span, count: 8, rule: .standard, at: start.addingTimeInterval(2))
    XCTAssertEqual(Dictionary(uniqueKeysWithValues: third.map { (span.point(nearest: $0.frequency), $0.number) }), [100: 2, 300: 3, 400: 1])
    // A higher one within reach of the one at point 300, which is still there and keeps its number.
    levels[305] = -20
    let fourth = peaks.peaks(in: levels, span: span, count: 8, rule: .standard, at: start.addingTimeInterval(3))
    XCTAssertEqual(
      Dictionary(uniqueKeysWithValues: fourth.map { (span.point(nearest: $0.frequency), $0.number) }),
      [100: 2, 300: 3, 305: 4, 400: 1])
  }

  /// Trace 2 filled by signals across the span, as with Peak hold time at Until cleared on a busy band: its middle is
  /// the signals' own level, and with no live levels to go by no top stood over it, so the tinySA's markers went off with
  /// Trace 2 full of peaks (1.9.0 and before, found 2026-12-25). With the live sweep the pictures show, the peaks stay.
  func testAFilledTraceKeepsItsPeaks() {
    let span = MarkerPlacement.Span(start: 902_000_000, stop: 928_000_000, points: 450)
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    // Channels 9 points apart, 50 dB over the noise, their valleys 8 dB down.
    let filled = (0..<450).map { (i: Int) -> Double in Double(-28 - 2 * abs(i % 9 - 4)) }
    var model = RollingHold(window: nil)
    _ = model.exact(filled, at: start)
    var peaks = HeldPeaks()
    func found() -> Int {
      peaks.peaks(
        in: model.held, live: model.live, bottomLevel: model.bottomLevel, span: span, count: 8, rule: .standard, at: start
      ).count
    }
    XCTAssertEqual(found(), 0, "no picture yet: the middle of Trace 2 is the signals' level")
    model.seen(Array(repeating: .level(-78), count: 450), bottom: -90, at: start.addingTimeInterval(0.5))
    XCTAssertEqual(model.bottomLevel, -90)
    XCTAssertEqual(found(), 8)
    model.clear()
    XCTAssertEqual(model.live, [], "started over: nothing kept of the pictures before")
  }
}
