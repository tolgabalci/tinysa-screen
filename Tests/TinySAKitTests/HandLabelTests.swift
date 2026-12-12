import XCTest

@testable import TinySAKit

/// Peak labels added by hand (a ⌘-click in the window): which top a click labels, which it refuses, how long the label
/// stays, that it comes on top of the peak count, and that it travels with the hold's states (recordings, GIFs, the
/// list, programs' readings), drawn filled in the labels' colour.
final class HandLabelTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
  /// A tinySA Ultra's graph: columns 30 to 480, rows 0 to 290, 29 a division; 902 to 928 MHz, +10 dBm at the top,
  /// 10 dB a division.
  private let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
  private var scale: GraphScale { GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000) }

  /// The noise floor at row 250, a strong peak at column 100 (row 50), a weaker one at column 300 (row 200), and a
  /// ripple of a row at column 400.
  private func line() -> [Int?] {
    var rows = [Int?](repeating: 250, count: 450)
    for (column, top, width) in [(100, 50, 8), (300, 200, 6)] {
      for d in -width...width {
        let i = column - 30 + d
        rows[i] = min(rows[i] ?? 250, top + abs(d) * (250 - top) / width)
      }
    }
    rows[400 - 30] = 249
    return rows
  }

  private func state(rows: [Int?]? = nil, count: Int = 1) -> PeakHold.State {
    var state = PeakHold.State(
      graph: graph, rows: rows ?? line(), times: Array(repeating: start, count: 450), scale: scale, peaks: [],
      since: start, window: 60)
    state.peaks = PeakHold.peaks(in: state, count: count)
    for i in state.peaks.indices { state.peaks[i].number = i + 1 }
    return state
  }

  func testAClickLabelsTheTopNearIt() {
    let held = state()
    XCTAssertEqual(held.peaks.map(\.column), [100], "the rule labels the strong peak only (Number of peaks 1)")
    XCTAssertEqual(PeakHold.handPick(at: 300, 205, in: held), .top(.init(column: 300, row: 200)), "on the weaker one")
    XCTAssertEqual(
      PeakHold.handPick(at: 305, 225, in: held), .top(.init(column: 300, row: 200)), "on its side: up to its top")
    XCTAssertEqual(PeakHold.handPick(at: 100, 55, in: held), .labelled, "labelled by the rule")
    XCTAssertEqual(PeakHold.handPick(at: 300, 150, in: held), .none, "50 rows above it: out of the tinySA's reach")
    XCTAssertEqual(PeakHold.handPick(at: 400, 249, in: held), .none, "a ripple of a row isn't a peak")
    XCTAssertEqual(PeakHold.handPick(at: 470, 250, in: held), .none, "the flat floor")
    XCTAssertEqual(PeakHold.handPick(at: 900, 250, in: held), .none, "off the graph")
  }

  /// A big peak (−11 dBm at column 266) labelled by the rule, and a small bump on its skirt 18 columns to the left
  /// (−58 dBm at column 248), 12 rows (about 4 dB) over its valley toward the big peak: the owner's 914.4 MHz bump
  /// beside a 916 MHz peak, 902 to 928 MHz.
  private func bumpOnASkirt() -> [Int?] {
    var rows = [Int?](repeating: 246, count: 450)
    let left: [(Int, Int)] = [
      (240, 246), (241, 240), (242, 233), (243, 226), (244, 219), (245, 212), (246, 205), (247, 200), (248, 197),
      (249, 201), (250, 206), (251, 209),
    ]
    for (column, row) in left { rows[column - 30] = row }
    for column in 252...266 { rows[column - 30] = 205 - (column - 252) * 144 / 14 }
    for column in 267...290 { rows[column - 30] = min(246, 61 + (column - 266) * 8) }
    return rows
  }

  /// A ⌘-click on the bump labels the bump, not the big peak beside it whose steep side reaches into the click's 20
  /// pixels higher up: the click means the line nearest it, and up to that line's own top. A click on the big peak's
  /// side still means the big peak (labelled already).
  func testAClickOnABumpBesideABigPeakLabelsTheBump() throws {
    let held = state(rows: bumpOnASkirt())
    XCTAssertEqual(held.peaks.map(\.column), [266])
    for (x, y) in [(248, 197), (248, 200), (247, 203), (249, 195), (246, 206)] {
      XCTAssertEqual(PeakHold.handPick(at: x, y, in: held), .top(.init(column: 248, row: 197)), "at \(x) \(y)")
    }
    XCTAssertEqual(PeakHold.handPick(at: 256, 165, in: held), .labelled, "on the big peak's side")
  }

  /// The hold keeps the label on top of the peak count, numbered, until its peak is let go; Clear Peaks lets it go too.
  /// Its peak counts as labelled for another label.
  func testTheHoldKeepsItWhileItsPeakIsHeld() throws {
    let hold = PeakHold(readsLabels: false)
    hold.peakCount = 1
    hold.seed(state())
    XCTAssertEqual(hold.label(at: 300, 205), .top(.init(column: 300, row: 200)))
    let labelled = try XCTUnwrap(hold.state)
    XCTAssertEqual(labelled.peaks.count, 2, "on top of Number of peaks")
    XCTAssertEqual(labelled.peaks.filter(\.byHand).map(\.column), [300])
    XCTAssertEqual(Set(labelled.peaks.map(\.number)), [1, 2])
    let byHand = try XCTUnwrap(labelled.peaks.first(where: \.byHand))
    XCTAssertEqual(byHand.frequency, scale.frequency(column: 300, of: graph))
    XCTAssertEqual(try XCTUnwrap(byHand.level), scale.level(atRow: 200), accuracy: 0.01)
    XCTAssertEqual(PeakHold.handPick(at: 300, 205, in: labelled), .labelled, "labelled already")
    // Its peak let go: the held line there back down to the floor. Its peak's still there 2 dB lower: kept.
    var lower = line()
    for i in (300 - 30 - 6)...(300 - 30 + 6) { lower[i] = max(lower[i] ?? 250, 206) }
    XCTAssertEqual(PeakHold.handTops([.init(column: 300, row: 200)], in: state(rows: lower)).map(\.column), [300])
    var gone = line()
    for i in (300 - 30 - 6)...(300 - 30 + 6) { gone[i] = 250 }
    XCTAssertTrue(PeakHold.handTops([.init(column: 300, row: 200)], in: state(rows: gone)).isEmpty, "let go")
    // Drifted two columns: followed.
    var drifted = [Int?](repeating: 250, count: 450)
    for d in -6...6 { drifted[302 - 30 + d] = 200 + abs(d) * 8 }
    XCTAssertEqual(PeakHold.handTops([.init(column: 300, row: 200)], in: state(rows: drifted)).map(\.column), [302])
    hold.reset()
    hold.seed(state())
    XCTAssertTrue(try XCTUnwrap(hold.state).peaks.allSatisfy { !$0.byHand }, "Clear Peaks let it go")
  }

  /// Two channels 500 kHz apart (9 columns, as RFID's are over 26 MHz), the stronger labelled by the rule: a label
  /// added by hand to the weaker stays on it, frame after frame, and the rule's stays the rule's. It never moves to the
  /// stronger one beside it, nor takes its label.
  func testItStaysOnItsOwnPeakBesideAStrongerOne() throws {
    var rows = [Int?](repeating: 250, count: 450)
    for (column, top) in [(200, 60), (209, 90)] {
      for d in -4...4 {
        let i = column - 30 + d
        rows[i] = min(rows[i] ?? 250, top + abs(d) * (250 - top) / 4)
      }
    }
    let held = state(rows: rows)
    XCTAssertEqual(held.peaks.map(\.column), [200])
    XCTAssertEqual(PeakHold.handPick(at: 209, 92, in: held), .top(.init(column: 209, row: 90)), "not the labelled one")
    let tops = PeakHold.handTops([.init(column: 209, row: 90)], in: held)
    XCTAssertEqual(tops.map { [$0.column, $0.row] }, [[209, 90]], "not to the higher ground beside it")
    let peaks = PeakHold.adding(tops, to: held.peaks, in: held)
    XCTAssertEqual(peaks.map(\.column), [200, 209])
    XCTAssertEqual(peaks.map(\.byHand), [false, true], "the rule's label stays the rule's")
    XCTAssertEqual(
      PeakHold.handTops([.init(column: 209, row: 90), .init(column: 200, row: 60)], in: held).map(\.column), [209, 200],
      "two labelled by hand side by side: both")
    // The weaker one let go (the floor there): its label goes, and doesn't move to the stronger one.
    for d in -4...4 where abs(d) < 3 { rows[209 - 30 + d] = 250 }
    XCTAssertTrue(PeakHold.handTops([.init(column: 209, row: 90)], in: state(rows: rows)).isEmpty)
  }

  /// The floor at row 250 (or `rising` rows higher at the right), the strong peak at column 100 the rule labels, and
  /// weak peaks (10 rows, about 3.4 dB, over the floor) at the columns given.
  private func weakPeaks(at columns: [Int], rising: Int = 0) -> [Int?] {
    var rows = (0..<450).map { i -> Int? in 250 - i * rising / 449 }
    for d in -8...8 { rows[100 - 30 + d] = min(rows[100 - 30 + d] ?? 250, 50 + abs(d) * 25) }
    for column in columns {
      for d in -3...3 {
        let i = column - 30 + d
        rows[i] = min(rows[i] ?? 250, (rows[i] ?? 250) - 10 + abs(d) * 10 / 3)
      }
    }
    return rows
  }

  /// A weak peak over a flat floor, far from the rule's: a ⌘-click labels it, and it stays its own label, never joined
  /// with the rule's across the floor; nor once the floor rises 2 dB. Two weak ones labelled by hand are both kept.
  func testAWeakPeakOverAFlatFloorIsItsOwn() throws {
    let held = state(rows: weakPeaks(at: [300]))
    XCTAssertEqual(held.peaks.map(\.column), [100])
    XCTAssertEqual(PeakHold.handPick(at: 300, 242, in: held), .top(.init(column: 300, row: 240)), "not labelled")
    let peaks = PeakHold.adding([.init(column: 300, row: 240)], to: held.peaks, in: held)
    XCTAssertEqual(peaks.map(\.column), [100, 300])
    XCTAssertEqual(peaks.map(\.byHand), [false, true], "the rule's not taken")
    let risen = state(rows: weakPeaks(at: [300], rising: 6))
    let tops = PeakHold.handTops([.init(column: 300, row: 240)], in: risen)
    XCTAssertEqual(tops.map(\.column), [300], "kept as the floor rises")
    XCTAssertEqual(PeakHold.adding(tops, to: risen.peaks, in: risen).map(\.byHand), [false, true])
    let two = state(rows: weakPeaks(at: [250, 350]))
    XCTAssertEqual(
      PeakHold.handTops([.init(column: 250, row: 240), .init(column: 350, row: 240)], in: two).map(\.column), [250, 350],
      "two weak ones: both")
  }

  /// A ripple on a peak's side (a dip of 2 rows, under 1 dB), 4 columns from its top: a label put there stays within
  /// 2 columns of it, and is the rule's label of that peak, marked by hand.
  func testOnARippleItIsThePeaksLabel() throws {
    var rows = [Int?](repeating: 250, count: 450)
    for d in -15...15 { rows[300 - 30 + d] = 100 + abs(d) * 10 }
    for (column, row) in [(301, 103), (302, 106), (303, 105), (304, 104), (305, 110), (306, 120)] {
      rows[column - 30] = row
    }
    let held = state(rows: rows)
    XCTAssertEqual(held.peaks.map(\.column), [300])
    let tops = PeakHold.handTops([.init(column: 304, row: 104)], in: held)
    XCTAssertEqual(tops.map(\.column), [304], "no further than 2 columns")
    XCTAssertEqual(PeakHold.adding(tops, to: held.peaks, in: held).map(\.byHand), [true], "the rule's, marked")
  }

  /// Jagged noise as max hold draws it (246 to 250), and a weak peak in it at `column` (12 rows, about 4 dB, over its
  /// floor), or none.
  private func noise(_ phase: Int, peak column: Int? = nil) -> [Int?] {
    var rows = (0..<450).map { i -> Int? in 246 + (i * 7 + phase) % 5 }
    for d in -8...8 { rows[100 - 30 + d] = min(rows[100 - 30 + d] ?? 250, 50 + abs(d) * 25) }  // the rule's
    if let column {
      for d in -3...3 { rows[column - 30 + d] = min(rows[column - 30 + d] ?? 250, 238 + abs(d) * 4) }
    }
    return rows
  }

  /// A weak peak labelled by hand keeps its label while it's there, through the noise changing under it; once its
  /// signal has gone into the noise the label goes, though a point of the noise within 3 dB of it is near: that point
  /// doesn't stand over its own valleys as the peak did.
  func testAWeakPeakGoneIntoTheNoiseLosesItsLabel() throws {
    var tops = PeakHold.handTops([.init(column: 300, row: 238)], in: state(rows: noise(0, peak: 300)))
    XCTAssertEqual(tops.map(\.column), [300])
    let stood = try XCTUnwrap(tops.first?.standing)
    XCTAssertGreaterThanOrEqual(stood, 10, "how it stood when put")
    for phase in 1...4 {
      tops = PeakHold.handTops(tops, in: state(rows: noise(phase, peak: 300)))
      XCTAssertEqual(tops.map(\.column), [300], "steady: kept (\(phase))")
    }
    XCTAssertTrue(PeakHold.handTops(tops, in: state(rows: noise(2))).isEmpty, "gone into the noise: let go")
  }

  /// A label added by hand never goes more than 2 columns from where it was put, frame after frame: its peak drifting
  /// further takes it no further, and the label goes.
  func testItNeverMovesMoreThanTwoColumns() throws {
    var tops = PeakHold.handTops([.init(column: 300, row: 238)], in: state(rows: noise(0, peak: 300)))
    for (drift, expected) in [(1, [301]), (2, [302]), (3, [Int]()), (4, [])] {
      tops = PeakHold.handTops(tops, in: state(rows: noise(0, peak: 300 + drift)))
      XCTAssertEqual(tops.map(\.column), expected, "drifted \(drift)")
      XCTAssertTrue(tops.allSatisfy { $0.placed == 300 })
    }
  }

  /// A signal with two tips the rule shows as one label (the same megahertz and decibels): a label added by hand on one
  /// tip is that label, marked by hand, not a second one.
  func testOnOneTipOfASignalItsTheSignalsLabel() throws {
    var rows = [Int?](repeating: 250, count: 450)
    for (column, row) in [(298, 160), (299, 130), (300, 100), (301, 117), (302, 133), (303, 150), (304, 133), (305, 117),
      (306, 100), (307, 130), (308, 160)]
    {
      rows[column - 30] = row
    }
    let held = state(rows: rows)
    XCTAssertEqual(held.peaks.map(\.column), [303], "the rule's one label, between the tips")
    let peaks = PeakHold.adding([.init(column: 306, row: 100)], to: held.peaks, in: held)
    XCTAssertEqual(peaks.count, 1)
    XCTAssertEqual(peaks.map(\.byHand), [true])
  }

  /// A label added by hand where the rule labels the peak too is one label, marked by hand; one picked again by
  /// another rule (a screenshot's) stays; and a hold seeded with it (a recording's, carried in) keeps it.
  func testItStaysThroughPickingAgainAndSeeding() throws {
    var held = state()
    held.peaks = PeakHold.adding([.init(column: 300, row: 200)], to: held.peaks, in: held)
    XCTAssertEqual(held.peaks.map(\.byHand), [false, true])
    let again = PeakHold.adding([.init(column: 101, row: 50)], to: held.peaks, in: held)
    XCTAssertEqual(again.count, 2, "on the rule's peak: that one, marked")
    XCTAssertEqual(again.map(\.byHand), [true, true])
    let picked = PeakHold.picked(held, count: 1, rule: .standard)
    XCTAssertEqual(picked.peaks.filter(\.byHand).map(\.column), [300], "picked again: kept")
    let carried = PeakHold(readsLabels: false)
    carried.seed(held)
    XCTAssertEqual(PeakHold.handPick(at: 300, 205, in: try XCTUnwrap(carried.state)), .labelled, "carried in too")
    carried.keepByHand(held.peaks)
    XCTAssertEqual(try XCTUnwrap(carried.state).peaks.filter(\.byHand).count, 1)
  }

  /// Recordings keep it: packed and read back (a long recording's file), on its moments, in the list, the tally and a
  /// program's reading (left out where it isn't one).
  func testItTravelsWithTheHoldsStates() throws {
    var held = state()
    held.peaks = PeakHold.adding([.init(column: 300, row: 200)], to: held.peaks, in: held)
    for i in held.peaks.indices { held.peaks[i].number = i + 1 }
    let back = try XCTUnwrap(PeakHold.State(packed: held.packed))
    XCTAssertEqual(back, held)
    XCTAssertEqual(back.peaks.map(\.byHand), [false, true])
    var plain = state()
    plain.peaks = []
    // Without the threshold's flag and row (format 3) and the empty count of when levels were last reached (format 4).
    var older = [UInt8](plain.packed.dropLast(13))
    older[0] = 1  // a state packed before the by-hand flag, with no peaks: the same bytes but the format
    XCTAssertEqual(PeakHold.State(packed: Data(older)), plain)
    XCTAssertEqual(PeakMoment(time: start, state: held).byHand.map(\.column), [300])
    var log = PeakLog()
    log.update(with: held)
    XCTAssertEqual(log.entries.map(\.byHand), [false, true])
    var tally = PeakTally()
    tally.add(held, at: start)
    XCTAssertEqual(tally.entries.map(\.byHand), [false, true])
    var reading = PeakReading(frequency: 915_000_000, level: -45)
    XCTAssertFalse(String(decoding: try JSONEncoder().encode(reading), as: UTF8.self).contains("byHand"))
    reading.byHand = true
    XCTAssertTrue(String(decoding: try JSONEncoder().encode(reading), as: UTF8.self).contains("\"byHand\":true"))
  }

  /// The list beside the screen: a label added by hand taken away takes its row with it, as if it never was. On a peak
  /// the rule labels too, the row stays, no longer marked by hand. Rows that come after have ids of their own.
  func testTakenAwayItsRowLeavesTheList() throws {
    var held = state()
    held.peaks = PeakHold.adding([.init(column: 300, row: 200)], to: held.peaks, in: held)
    var log = PeakLog()
    log.update(with: held)
    XCTAssertEqual(log.entries.filter(\.byHand).map(\.column), [300])
    var without = held
    without.peaks.removeAll(where: \.byHand)
    log.dismiss(near: 300)
    log.update(with: without)
    XCTAssertEqual(log.entries.map(\.column), [100], "its row gone, not greyed")
    log.update(with: held)
    XCTAssertEqual(Set(log.entries.map(\.id)).count, 2, "a new row, a new id")

    var marked = state()
    marked.peaks[0].byHand = true  // the rule's peak, labelled by hand too
    var list = PeakLog()
    list.update(with: marked)
    list.dismiss(near: 100)
    list.update(with: state())
    XCTAssertEqual(list.entries.map(\.column), [100])
    XCTAssertEqual(list.entries.map(\.byHand), [false], "the rule's row, no longer marked")
    XCTAssertEqual(list.entries.map(\.held), [true])
  }

  /// In a GIF or a screenshot, a label added by hand is filled in the labels' colour, its words black: many more of the
  /// labels' colour's pixels than the same label's edge alone.
  func testAGIFDrawsItFilled() throws {
    let screen = try Fixture.screen("screen-915.png")
    let found = try XCTUnwrap(Graph.find(on: screen))
    var held = PeakHold.State(
      graph: found, rows: Array(repeating: nil, count: found.right - found.left), scale: scale, peaks: [],
      since: start, window: 60)
    var peak = PeakHold.Peak(number: 1, column: 240, row: 150, frequency: 915_000_000, level: -45, time: start)
    held.peaks = [peak]
    let options = GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels))
    let orange = PeakLook.Color.orange.pixel
    func orangePixels(_ state: PeakHold.State) -> Int {
      GIF.still(screen, caption: Caption(clock: start), options: options, peaks: state).pixels.filter { $0 == orange }
        .count
    }
    let edged = orangePixels(held)
    peak.byHand = true
    held.peaks = [peak]
    let filled = orangePixels(held)
    XCTAssertGreaterThan(filled, edged * 3, "edged \(edged), filled \(filled)")
  }

  /// Paused, a label added by hand is still the person's to add and to take away: it comes on top of the peaks held,
  /// and taken away it goes, its peak not picked up in its place though the peak count has room.
  func testPausedALabelByHandComesAndGoes() throws {
    let hold = PeakHold(readsLabels: false)
    hold.peakCount = 1
    hold.seed(state())
    hold.pause(true, at: Date())
    hold.peakCount = 5
    XCTAssertEqual(hold.label(at: 300, 205), .top(.init(column: 300, row: 200)))
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.map(\.column).sorted(), [100, 300])
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.filter(\.byHand).map(\.column), [300])
    XCTAssertEqual(hold.label(at: 303, 228), .removed(.init(column: 300, row: 200, placed: 300, standing: 50)))
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.map(\.column), [100], "taken away: not picked up by the rule")
    hold.pause(false, at: Date())
  }

  /// A GIF's own hold (its period and count, made again from the recording's frames) labels by hand what the window
  /// had labelled by hand by then, and keeps it as long as it holds its peak.
  /// A ⌘-click on a label added by hand, on its peak or its side, takes it away; one on a label the rule picked plays
  /// the error sound. Where the rule picks the same peak, its own label stays, no longer marked by hand.
  func testACommandClickOnALabelAddedByHandTakesItAway() throws {
    let hold = PeakHold(readsLabels: false)
    hold.peakCount = 1
    hold.seed(state())
    XCTAssertEqual(hold.label(at: 300, 205), .top(.init(column: 300, row: 200)))
    XCTAssertEqual(hold.label(at: 303, 228), .removed(.init(column: 300, row: 200, placed: 300, standing: 50)))
    XCTAssertTrue(try XCTUnwrap(hold.state).peaks.allSatisfy { !$0.byHand })
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.map(\.column), [100])
    XCTAssertEqual(hold.label(at: 100, 55), .labelled, "the rule's: the error sound")
    XCTAssertEqual(hold.label(at: 300, 205), .top(.init(column: 300, row: 200)), "labelled again, if wanted")

    // The rule picking it too (Number of peaks 2): one label, the rule's, kept as the hand's goes.
    let both = PeakHold(readsLabels: false)
    both.peakCount = 2
    both.seed(state(count: 2))
    both.keepByHand(state(count: 2).peaks.filter { $0.column == 300 }.map { peak in
      var peak = peak
      peak.byHand = true
      return peak
    })
    if case .removed = both.label(at: 300, 205) {} else { XCTFail("not taken away") }
    let left = try XCTUnwrap(both.state)
    XCTAssertEqual(left.peaks.map(\.column).sorted(), [100, 300])
    XCTAssertTrue(left.peaks.allSatisfy { !$0.byHand })
  }

  /// The owner's wall (902–928 MHz, hold 5 minutes): the held line strong peaks near +4 dBm (row 17) across almost the
  /// whole span, 24 columns apart, with dips of only 5 to 15 dB between neighbours, the floor at −80 dBm (row 261) at
  /// its ends. The live sweep's floor is still −80. A plain click inside any of those peaks labels it: each stands far
  /// over the floor and is a top, not a ripple. On build 516 they all went to the tinySA, as the valleys either side,
  /// and the held line's middle taken as its floor, were within the Minimum height of the tops.
  private func wall() -> (rows: [Int?], tops: [Int]) {
    var rows = [Int?](repeating: 261, count: 450)
    let tops = Array(stride(from: 52, through: 460, by: 24))
    let dips = [5.0, 15.0, 8.0, 12.0, 6.0, 10.0, 14.0, 7.0]  // dB under the tops, between neighbours
    for (k, top) in tops.enumerated() {
      let level = 4.0 - Double(k % 3)  // +4, +3, +2 dBm
      let row = Int(((10 - level) * 2.9).rounded())
      for d in -12...12 {
        let i = top - 30 + d
        guard i >= 0, i < 450 else { continue }
        let dip = dips[(d < 0 ? k : k + 1) % dips.count]
        let dipRow = Int(((10 - 4.0 + dip) * 2.9).rounded())
        rows[i] = min(rows[i] ?? 261, row + abs(d) * max(dipRow - row, 12) / 12)
      }
    }
    return (rows, tops)
  }

  func testAPlainClickLabelsAPeakInAWallOfThem() throws {
    let (rows, tops) = wall()
    var held = state(rows: rows)
    held.liveFloor = 261  // the live sweep's floor, −80 dBm
    let rule = PeakRule.standard
    let labelled = Set(held.peaks.map(\.column))
    for top in tops where !labelled.contains(top) {
      let row = try XCTUnwrap(rows[top - 30])
      for (dx, dy) in [(0, 3), (1, 8), (-1, 18)] {
        let pick = PeakHold.plainPick(at: top + dx, row + dy, in: held, rule: rule)
        XCTAssertEqual(pick, .top(.init(column: top, row: row)), "inside the peak at \(top), \(dx) \(dy)")
      }
    }
    // As reported: clicks at 372 55, 355 34, 355 39, 433 35 and 425 33 on such a line went to the tinySA.
    for (x, y) in [(372, 55), (355, 34), (355, 39), (433, 35), (425, 33), (242, 23)] {
      XCTAssertNotEqual(PeakHold.plainPick(at: x, y, in: held, rule: rule), .none, "the click at \(x) \(y)")
    }
    // The floor at the wall's ends, and the empty graph over it, still go to the tinySA. (Under the wall's line is
    // inside one of its peaks.)
    for (x, y) in [(35, 261), (35, 250), (475, 262), (35, 180)] {
      XCTAssertEqual(PeakHold.plainPick(at: x, y, in: held, rule: rule), .none, "the floor or empty graph at \(x) \(y)")
    }
    // Without the live floor (a hold replayed from before), the held line's lowest point stands for it.
    held.liveFloor = nil
    let top = tops[4]
    XCTAssertEqual(
      PeakHold.plainPick(at: top, try XCTUnwrap(rows[top - 30]) + 3, in: held, rule: rule),
      .top(.init(column: top, row: try XCTUnwrap(rows[top - 30]))))
  }

  /// What the pointer shows (`wouldLabel`) agrees with what a click does (`label(at:_:plain:)`) everywhere on the graph,
  /// plain and with ⌘: on the owner's wall of peaks, on a line with a floor ripple and a weak peak, and with a label by
  /// hand there to take away. ⌘ labels a ripple a plain click leaves to the tinySA.
  func testThePointerAgreesWithTheClick() throws {
    var wallState = state(rows: wall().rows)
    wallState.liveFloor = 261
    var ripple = line()
    ripple[400 - 30] = 247
    var labelled = state(rows: line(), count: 2)
    for i in labelled.peaks.indices where labelled.peaks[i].column == 300 { labelled.peaks[i].byHand = true }
    for (name, held) in [("wall", wallState), ("ripple", state(rows: ripple)), ("a label by hand", labelled)] {
      var differ: [String] = []
      for x in stride(from: 30, to: 480, by: 7) {
        for y in stride(from: 0, to: 290, by: 13) {
          for plain in [true, false] {
            let hold = PeakHold()
            hold.seed(held)
            let shown = hold.wouldLabel(at: x, y, plain: plain)
            let done: Bool
            switch hold.label(at: x, y, plain: plain) {
            case .top, .removed: done = true
            case .none, .labelled, .underLine: done = false
            }
            if shown != done { differ.append("\(x) \(y) plain \(plain): shows \(shown), does \(done)") }
          }
        }
      }
      XCTAssertEqual(differ, [], name)
    }
    let hold = PeakHold()
    hold.seed(state(rows: ripple))
    XCTAssertFalse(hold.wouldLabel(at: 400, 249, plain: true), "the ripple: a plain click is the tinySA's")
    XCTAssertTrue(hold.wouldLabel(at: 400, 249, plain: false), "with ⌘: a label")
    let walled = PeakHold()
    walled.seed(wallState)
    XCTAssertTrue(walled.wouldLabel(at: 372, 55, plain: true), "the wall: a peak a plain click labels")
    let removing = PeakHold()
    removing.seed(labelled)
    XCTAssertTrue(removing.wouldLabel(at: 302, 210, plain: true), "on a label by hand: taken away")
  }

  /// A plain click labels as a ⌘-click picks, but only a top that stands as a peak by the labels' own minimum height
  /// (6 dB, 17 rows here): a ripple of the floor that a ⌘-click labels (3 rows over its valleys) is the tinySA's tap
  /// for a plain click, and so is a click on the floor beside a peak. A click under a peak's line labels that peak
  /// however deep under its top, with a ⌘-click too. A peak the rule labelled is `.labelled` (a tap), and a plain click
  /// on a custom label takes it away.
  func testAPlainClickLabelsOnlyARealPeak() throws {
    var rows = line()
    rows[400 - 30] = 247  // a ripple of 3 rows
    let held = state(rows: rows)
    let rule = PeakRule.standard
    XCTAssertEqual(PeakHold.handPick(at: 400, 249, in: held), .top(.init(column: 400, row: 247)), "⌘-click: labelled")
    XCTAssertEqual(PeakHold.plainPick(at: 400, 249, in: held, rule: rule), .none, "plain: the floor's ripple, a tap")
    XCTAssertEqual(PeakHold.plainPick(at: 302, 210, in: held, rule: rule), .top(.init(column: 300, row: 200)))
    XCTAssertEqual(PeakHold.plainPick(at: 305, 225, in: held, rule: rule), .top(.init(column: 300, row: 200)), "lower")
    for y in [240, 249, 270] {
      XCTAssertEqual(
        PeakHold.plainPick(at: 301, y, in: held, rule: rule), .top(.init(column: 300, row: 200)), "deep inside, \(y)")
      XCTAssertEqual(PeakHold.handPick(at: 301, y, in: held), .top(.init(column: 300, row: 200)), "⌘, inside, \(y)")
    }
    for (x, y) in [(340, 250), (340, 245), (340, 270), (200, 120)] {
      XCTAssertEqual(PeakHold.plainPick(at: x, y, in: held, rule: rule), .none, "the floor or empty graph at \(x) \(y)")
    }
    XCTAssertEqual(PeakHold.plainPick(at: 100, 55, in: held, rule: rule), .labelled, "the rule's label: a tap")
    XCTAssertEqual(PeakHold.plainPick(at: 100, 200, in: held, rule: rule), .labelled, "deep under it too")
    XCTAssertEqual(PeakHold.plainPick(at: 470, 250, in: held, rule: rule), .none, "the flat floor")
    // A higher minimum height in Settings: the weaker peak (17 dB) isn't one for a plain click.
    XCTAssertEqual(PeakHold.plainPick(at: 302, 210, in: held, rule: PeakRule(minimumHeight: 20)), .none)
    XCTAssertEqual(PeakHold.handPick(at: 302, 210, in: held), .top(.init(column: 300, row: 200)), "⌘-click still")

    let hold = PeakHold(readsLabels: false)
    hold.peakCount = 1
    hold.seed(held)
    XCTAssertEqual(hold.label(at: 400, 249, plain: true), .none)
    XCTAssertEqual(hold.label(at: 302, 210, plain: true), .top(.init(column: 300, row: 200)))
    XCTAssertEqual(try XCTUnwrap(hold.state).peaks.filter(\.byHand).map(\.column), [300])
    if case .removed = hold.label(at: 301, 245, plain: true) {} else { XCTFail("a plain click in it takes it away") }
    XCTAssertTrue(try XCTUnwrap(hold.state).peaks.allSatisfy { !$0.byHand })
    XCTAssertEqual(hold.label(at: 100, 55, plain: true), .labelled)
  }

  /// A label added by hand taken away in the window (`HandDismissal`): a GIF's own hold takes it away then too,
  /// though the window's note without it came later, and doesn't take it back from the note before; a trimmed part
  /// (the editor's) as well. The recorder keeps what's taken away for its clips.
  func testAGIFsOwnHoldTakesItAwayWhenTheWindowDid() throws {
    let screen = try Fixture.screen("screen-915.png")
    let window = PeakHold(readsLabels: false)
    window.peakCount = 1
    // A low bar, so the floor's bumps stand over the threshold line as peaks a label by hand can go on.
    window.rule = PeakRule(minimumHeight: 1, relativeHeight: 0)
    window.add(screen, at: start)
    let plain = try XCTUnwrap(window.state)
    let top = try XCTUnwrap(
      plain.rows.indices.compactMap { i -> PeakHold.Top? in
        guard let row = plain.rows[i], case .top(let top) = PeakHold.handPick(at: plain.graph.left + i, row, in: plain)
        else { return nil }
        return top
      }.min { $0.row < $1.row })
    XCTAssertEqual(window.label(at: top.column, top.row), .top(top))
    let labelled = try XCTUnwrap(window.state)
    let frames = (0..<4).map { RecordedFrame(screen, at: start.addingTimeInterval(Double($0))) }
    let clip = try XCTUnwrap(
      Clip(
        frames: frames, from: start, to: start.addingTimeInterval(3.5),
        peaks: [
          PeakMoment(time: start.addingTimeInterval(0.025), state: plain),
          PeakMoment(time: start.addingTimeInterval(1.025), state: labelled),
        ],
        dismissals: [HandDismissal(time: start.addingTimeInterval(1.9), column: top.column)]))
    let replayed = clip.peaksReplayed(window: nil, fresh: true, count: 1)
    let byHand = { (seconds: Double) in
      try XCTUnwrap(replayed.peaks(at: self.start.addingTimeInterval(seconds))).peaks.filter(\.byHand).map(\.column)
    }
    XCTAssertEqual(try byHand(1.5), [top.column], "labelled while the window had it")
    XCTAssertEqual(try byHand(2.5), [], "taken away")
    XCTAssertEqual(try byHand(3.4), [], "and kept away")
    let part = clip.part(Trim(clip, began: start.addingTimeInterval(1.5), leadIn: 0))
    XCTAssertEqual(part.dismissals.count, 1, "the editor's part keeps it")
    XCTAssertFalse(
      try XCTUnwrap(part.peaksReplayed(window: nil, fresh: false, count: 1).peaks(at: start.addingTimeInterval(3)))
        .peaks.contains(where: \.byHand))

    let recorder = FrameRecorder()
    recorder.keepRecent = 10
    for (i, frame) in frames.enumerated() {
      recorder.add(screen, at: frame.time)
      if i == 1 { recorder.noteDismissed(column: top.column, at: start.addingTimeInterval(1.9)) }
    }
    XCTAssertEqual(
      try XCTUnwrap(recorder.recent(at: start.addingTimeInterval(3.5))).dismissals.map(\.column), [top.column])
  }

  func testAGIFsOwnHoldKeepsTheLabel() throws {
    let screen = try Fixture.screen("screen-915.png")
    let window = PeakHold(readsLabels: false)
    window.peakCount = 1
    // A low bar, so the floor's bumps stand over the threshold line as peaks a label by hand can go on.
    window.rule = PeakRule(minimumHeight: 1, relativeHeight: 0)
    window.add(screen, at: start)
    let plain = try XCTUnwrap(window.state)
    let tops = plain.rows.indices.compactMap { i -> PeakHold.Top? in
      guard let row = plain.rows[i], case .top(let top) = PeakHold.handPick(at: plain.graph.left + i, row, in: plain)
      else { return nil }
      return top
    }
    let top = try XCTUnwrap(tops.min { $0.row < $1.row })
    XCTAssertEqual(window.label(at: top.column, top.row), .top(top))
    let labelled = try XCTUnwrap(window.state)
    let frames = (0..<4).map { RecordedFrame(screen, at: start.addingTimeInterval(Double($0))) }
    let clip = try XCTUnwrap(
      Clip(
        frames: frames, from: start, to: start.addingTimeInterval(3.5),
        peaks: [
          PeakMoment(time: start.addingTimeInterval(0.025), state: plain),
          PeakMoment(time: start.addingTimeInterval(1.025), state: labelled),
        ]))
    let replayed = clip.peaksReplayed(window: nil, fresh: true, count: 1)
    XCTAssertFalse(try XCTUnwrap(replayed.peaks(at: start.addingTimeInterval(0.5))).peaks.contains(where: \.byHand))
    XCTAssertEqual(
      try XCTUnwrap(replayed.peaks(at: start.addingTimeInterval(2.5))).peaks.filter(\.byHand).map(\.column),
      [top.column], "labelled in the GIF from when the window had it")
  }
}
