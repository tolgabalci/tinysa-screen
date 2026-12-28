import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit

/// A new label's wash (`LabelWash`, `NewLabels`): which labels are new, how much of the wash shows at an age, and a
/// GIF's labels washed by its own playing, so a new one glows as long at any speed.
final class LabelWashTests: XCTestCase {
  private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private let wash = LabelWash(held: 0.8, fade: 3.2, strength: 0.55, color: PeakLook.Color(red: 255, green: 0, blue: 255))

  private func peak(_ number: Int, column: Int, time: TimeInterval?, level: Double = -40, byHand: Bool = false)
    -> PeakHold.Peak
  {
    var peak = PeakHold.Peak(column: column, row: 100, time: time.map { t0 + $0 })
    peak.number = number
    peak.level = level
    peak.byHand = byHand
    return peak
  }

  /// A peak that kept its number and moved a few columns keeps its label, though its time changed and another of the
  /// sweep's time is nearer that label: taken by the other, its label left as a copy its own peak's label had to jump
  /// clear of (1.8.0: most out and back with a 10 s hold on RFID inventories).
  func testAPeakKeepsItsLabelBeforeAnotherOfTheSweepsTimeTakesIt() {
    let t1 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    func peak(_ number: Int, _ column: Int, _ time: Date) -> PeakHold.Peak {
      var peak = PeakHold.Peak(column: column, row: 50, time: time)
      peak.number = number
      return peak
    }
    var labels = NewLabels()
    let before = labels.next([peak(1, 100, t1), peak(2, 120, t1)], nearby: 9, continuing: false, now: t1)
    let after = labels.next(
      [peak(2, 104, t1), peak(1, 107, t1.addingTimeInterval(2))], nearby: 9, now: t1.addingTimeInterval(2))
    XCTAssertEqual(after.ids[1], before.ids[1], "peak 1 keeps its label")
    XCTAssertEqual(after.ids[2], before.ids[2], "peak 2 keeps its label")
    XCTAssertEqual(after.leftLabels, [], "no label leaves")
  }

  func testOnlyLabelsThatFirstShowOrComeBackAsNewRowsAreNew() {
    var labels = NewLabels()
    XCTAssertEqual(labels.new(in: [peak(1, column: 100, time: 0)], nearby: 9), [1], "the first label")
    XCTAssertEqual(
      labels.new(in: [peak(1, column: 100, time: 0), peak(2, column: 300, time: 5)], nearby: 9), [2], "another")
    // Moved a few columns, its level higher (the hold times it anew until its row's time comes): itself.
    XCTAssertEqual(
      labels.new(in: [peak(1, column: 104, time: 7, level: -35), peak(2, column: 300, time: 5)], nearby: 9), [])
    // Two labels joined as one, the number of one of them kept.
    XCTAssertEqual(labels.new(in: [peak(1, column: 104, time: 0)], nearby: 9), [], "joined")
    // Gone, and back within its row's gap: its row's time again.
    XCTAssertEqual(labels.new(in: [], nearby: 9), [])
    XCTAssertEqual(labels.new(in: [peak(3, column: 300, time: 5)], nearby: 9), [], "back as its own row")
    // Back after the gap: a new row, a new time.
    XCTAssertEqual(labels.new(in: [], nearby: 9), [])
    XCTAssertEqual(labels.new(in: [peak(3, column: 300, time: 60)], nearby: 9), [3], "back as a new row")
    // A number given to another peak far off, its signal new.
    XCTAssertEqual(labels.new(in: [peak(3, column: 50, time: 61)], nearby: 9), [3], "another peak, its number reused")
  }

  func testNoneNewByHandWithoutATimeOrAsAReplayBeginsOrEnds() {
    var labels = NewLabels()
    XCTAssertEqual(labels.new(in: [peak(1, column: 100, time: 0, byHand: true)], nearby: 9), [], "by hand")
    XCTAssertEqual(labels.new(in: [peak(2, column: 200, time: nil)], nearby: 9), [], "no time yet")
    let replayed = [peak(4, column: 300, time: -600), peak(5, column: 400, time: -500)]
    XCTAssertEqual(labels.new(in: replayed, nearby: 9, continuing: false), [], "a replay's first picture")
    XCTAssertEqual(labels.new(in: replayed + [peak(6, column: 20, time: -400)], nearby: 9), [6], "new in the replay")
    XCTAssertEqual(labels.new(in: [peak(7, column: 100, time: 0)], nearby: 9, continuing: false), [], "back to live")
  }

  /// Labels coming together each wash for the whole wash, on their own label as numbers pass from label to label, a
  /// label moving or changing its readouts keeps its wash, and a signal whose label comes back on its row's time is
  /// new again (a reader's channels: five labels always on the screen, 1.8.0).
  func testEachWashStaysOnItsOwnLabelForAllOfIt() {
    var labels = NewLabels()
    func step(_ at: TimeInterval, _ peaks: [PeakHold.Peak]) -> NewLabels.Picture {
      labels.next(peaks, nearby: 7, now: t0 + at, clock: at, lasting: wash.total)
    }
    let old = [peak(1, column: 40, time: -300), peak(2, column: 100, time: -200), peak(3, column: 400, time: -100)]
    _ = labels.next(old, nearby: 7, continuing: false, now: t0 - 1, clock: -1, lasting: wash.total)
    // 915 and 916 MHz together, close by, numbers 4 and 5.
    let a = peak(4, column: 260, time: 0)
    let b = peak(5, column: 268, time: 0.2)
    XCTAssertEqual(step(0, old + [a, b]).washes, [4: 0, 5: 0], "two at once, each its own")
    // A label leaves: its number goes to the new label at 915 MHz, renumbered, as the hold numbers them.
    var a2 = a
    a2.number = 1
    XCTAssertEqual(step(0.5, Array(old.dropFirst()) + [a2, b]).washes, [1: 0, 5: 0], "its wash on its label")
    // Its readouts change (its level came in later), and it moves a few columns.
    var a3 = a2
    a3.time = t0 + 0.9
    a3.column = 264
    XCTAssertEqual(step(1, Array(old.dropFirst()) + [a3, b]).washes, [1: 0, 5: 0], "moved, its readouts new")
    // Three more together, the numbers given out the lowest first.
    let three = [peak(6, column: 150, time: 1.5), peak(7, column: 200, time: 1.5), peak(8, column: 330, time: 1.6)]
    XCTAssertEqual(
      step(1.5, Array(old.dropFirst()) + [a3, b] + three).washes, [1: 0, 5: 0, 6: 1.5, 7: 1.5, 8: 1.5], "three at once")
    // Gone for a picture: back as itself, its wash going on.
    XCTAssertEqual(step(2, Array(old.dropFirst()) + [a3] + three).washes, [1: 0, 6: 1.5, 7: 1.5, 8: 1.5])
    XCTAssertEqual(step(2.5, Array(old.dropFirst()) + [a3, b] + three).new, [], "back after a moment")
    // The first two for 4 s, the three for theirs.
    let all = Array(old.dropFirst()) + [a3, b] + three
    XCTAssertEqual(step(3.9, all).washes, [1: 0, 5: 0, 6: 1.5, 7: 1.5, 8: 1.5])
    XCTAssertEqual(step(4, all).washes, [6: 1.5, 7: 1.5, 8: 1.5], "done at 4 s")
    XCTAssertEqual(step(5.5, all).washes, [:])
    // The label at 400 gives way to a stronger one, and comes back a minute later on its row's old time: new again.
    let rest = all.filter { $0.number != 3 }
    XCTAssertEqual(step(6, rest).new, [])
    XCTAssertEqual(step(66, rest + [peak(9, column: 400, time: -100)]).new, [9], "back on its row's time")
  }

  /// A GIF's label leaving dissolves: drawn as it was, a share of its own pixels kept by an ordered dither, so it
  /// brings no colour it didn't have, and beneath the labels shown.
  func testALabelLeavingDissolvesWithItsOwnColours() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 250, count: 450)
    for d in -6...6 { rows[300 - 30 + d] = 200 + abs(d) * 8 }
    var peak = PeakHold.Peak(column: 300, row: 200, time: t0)
    peak.number = 1
    peak.frequency = scale.frequency(column: 300, of: graph)
    peak.level = scale.level(atRow: 200)
    var with = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: t0, count: 450), scale: scale, peaks: [peak], since: t0,
      window: 60)
    with.peaks = [peak]
    var without = with
    without.peaks = []
    for readouts in [PeakLook.Readouts.labels, .numbers] {
      let picture = PeakPicture(width: 480, height: 320, scale: 1, look: PeakLook(readouts: readouts, wash: wash))
      let drawn = PeakPicture.DrawnLabels()
      _ = picture.pixels(for: with, drawn: drawn)
      let label = try XCTUnwrap(drawn.byNumber[1])
      let none = picture.pixels(for: without)
      let whole = picture.pixels(for: without, leaving: [.init(drawn: label, shown: 1)])
      let half = picture.pixels(for: without, leaving: [.init(drawn: label, shown: 0.5)])
      let own = whole.indices.filter { whole[$0] != none[$0] }
      XCTAssertGreaterThan(own.count, readouts == .labels ? 100 : 30)
      let kept = own.filter { half[$0] == whole[$0] }.count
      XCTAssertEqual(Double(kept) / Double(own.count), 0.5, accuracy: 0.1, "about half")
      XCTAssertTrue(Set(half).isSubset(of: Set(whole).union(none)), "no colour of its own")
      XCTAssertEqual(picture.pixels(for: without, leaving: [.init(drawn: label, shown: 0)]), none)
      XCTAssertEqual(label.tag, readouts != .labels, "a tag, for Box and Numbers")
    }
  }

  /// A peak's piece of the held line runs from the valley on its left to the valley on its right.
  func testAPeaksPieceOfTheLine() {
    let rows: [Int?] = [200, 200, 190, 150, 120, 150, 180, 185, 170, 200, nil, 100]
    XCTAssertEqual(PeakHold.linePiece(rows, around: 4), 1...7, "valley to valley, not across the flat")
    XCTAssertEqual(PeakHold.linePiece(rows, around: 8), 7...9, "down to the gap")
    XCTAssertNil(PeakHold.linePiece(rows, around: 10))
    // The whole peak, however it's drawn: one column wide, a flat top (from either of its columns, or one short of
    // it), a vertical edge on either side, a shoulder on the way down, a wide peak, and Line at peak minimum's flat
    // floor, which it never runs along.
    XCTAssertEqual(PeakHold.linePiece([100, 100, 50, 100, 100], around: 2), 1...3, "one column")
    XCTAssertEqual(PeakHold.linePiece([100, 80, 50, 80, 100], around: 2), 0...4)
    let flat: [Int?] = [200, 150, 100, 100, 100, 150, 200]
    for i in 1...5 { XCTAssertEqual(PeakHold.linePiece(flat, around: i), 0...6, "a flat top, from column \(i)") }
    XCTAssertEqual(PeakHold.linePiece([200, 200, 60, 60, 200, 200], around: 2), 1...4, "vertical edges")
    XCTAssertEqual(PeakHold.linePiece([200, 200, 60, 90, 120, 200], around: 2), 1...5, "one vertical")
    XCTAssertEqual(PeakHold.linePiece([200, 150, 150, 120, 150, 200], around: 3), 0...5, "a shoulder")
    XCTAssertEqual(PeakHold.linePiece([250, 250, 250, 200, 250, 250, 250], around: 3), 2...4, "not the floor")
    let wide = (0..<41).map { Optional(250 - Int(150 * exp(-pow(Double($0 - 20) / 6, 2)))) }
    XCTAssertEqual(PeakHold.linePiece(wide, around: 20), 6...34, "a wide peak, down to where its tails meet the floor")
    XCTAssertEqual(PeakHold.linePiece(wide, around: 19), 6...34)
  }

  /// A signal's two tips at one level, joined as one peak at their middle (`PeakHold.together`) in the dip between
  /// them, keep the whole signal: from the valley left of one tip, over both, to the valley right of the other. On a
  /// reader's recording, tips 9 columns apart at the graph's top kept one side of a tip.
  func testAJoinedPeaksPieceRunsOverBothTips() {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    // The line at frame 19 of that recording: tips at 32 four columns left and five right of the middle, a dip to 48.
    var rows = [Int?](repeating: 250, count: 450)
    let around: [Int] = [250, 200, 120, 52, 43, 37, 34, 32, 34, 34, 37, 43, 48, 40, 36, 34, 32, 34, 36, 44, 120, 200, 250]
    for (k, row) in around.enumerated() { rows[300 + k] = row }
    func tip(_ i: Int) -> PeakHold.Peak {
      var peak = PeakHold.Peak(column: graph.left + i, row: rows[i]!, time: t0)
      peak.frequency = scale.frequency(column: peak.column, of: graph)
      return peak
    }
    let state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: t0, window: 10)
    let joined = PeakHold.together([tip(307), tip(316)], in: state)
    XCTAssertEqual(joined.count, 1, "one signal")
    let peak = joined[0]
    XCTAssertEqual(peak.column - graph.left, 311, "at their middle, in the dip")
    XCTAssertEqual(PeakHold.linePiece(rows, under: peak, in: graph), 308...312, "without the scale: a tip's one side")
    XCTAssertEqual(PeakHold.linePiece(rows, under: peak, in: graph, scale: scale), 300...322, "valley to valley")
    XCTAssertEqual(state.kept(under: peak)?.start, 300, "as a label leaving keeps it")
    // A tip alone, the other lower: its own peak, valley to valley.
    var one = rows
    one[316] = 40
    XCTAssertEqual(PeakHold.linePiece(one, under: tip(307), in: graph, scale: scale), 300...312, "a tip alone")
  }

  /// A label leaving draws its kept peak where it stands above the line drawn now, its ends on that line: out of it
  /// and into it again, wherever the line is now, the kept valleys above it included, at its start and as the line
  /// changes while it fades. Where the kept peak stands nowhere above the line, nothing.
  func testALeavingPeakGrowsOutOfTheLineAsItIsNow() {
    let kept = PeakHold.LineKept(start: 10, rows: [180, 150, 100, 60, 100, 150, 180])
    func check(_ current: [Int?], _ message: String, file: StaticString = #filePath, line: UInt = #line) {
      let runs = PeakHold.standing(kept, over: current)
      guard let first = runs.first?.first, let last = runs.last?.last else {
        return XCTFail("\(message): nothing drawn", file: file, line: line)
      }
      XCTAssertEqual(first.row, current[first.i], "\(message): out of the line", file: file, line: line)
      XCTAssertEqual(last.row, current[last.i], "\(message): into it again", file: file, line: line)
      XCTAssertEqual(runs.flatMap { $0 }.map(\.row).min(), 60, "\(message): its top", file: file, line: line)
      for p in runs.flatMap({ $0 }) {
        XCTAssertLessThanOrEqual(p.row, current[p.i] ?? .max, "\(message): never under the line", file: file, line: line)
      }
    }
    // The floor gone lower since: the kept valleys (180) above it, joined down to it either side.
    let lower = [Int?](repeating: 250, count: 30)
    check(lower, "valleys above the line")
    XCTAssertEqual(PeakHold.standing(kept, over: lower).first?.first?.i, 9, "the column before the kept rows")
    XCTAssertEqual(PeakHold.standing(kept, over: lower).last?.last?.i, 17, "the column after")
    // The floor higher than the kept valleys: out of it where the kept line rises above it.
    let higher = [Int?](repeating: 140, count: 30)
    check(higher, "a higher floor")
    XCTAssertEqual(PeakHold.standing(kept, over: higher).first?.first?.i, 11)
    XCTAssertEqual(PeakHold.standing(kept, over: higher).last?.last?.i, 15)
    // As the line changes while it fades: a slope under it, then a signal beside it.
    check((0..<30).map { Optional(260 - 4 * $0) }, "a sloping line")
    var beside = lower
    for i in 15...18 { beside[i] = 120 }
    check(beside, "a new signal on its right side")
    // At the graph's edges: straight up out of the line at its first column, and down into it at its last.
    let edge = PeakHold.LineKept(start: 0, rows: [130, 112, 107, 131, 151])
    let low = [Int?](repeating: 200, count: 5)
    let runs = PeakHold.standing(edge, over: low).flatMap { $0 }
    XCTAssertEqual(runs.first.map { [$0.i, $0.row] }, [0, 200], "out of the line at the left edge")
    XCTAssertEqual(runs.last.map { [$0.i, $0.row] }, [4, 200], "into it at the right edge")
    XCTAssertEqual(runs.dropFirst().first.map { [$0.i, $0.row] }, [0, 130])
    // The peak itself back on the line: nothing of its own.
    var back = lower
    for (k, row) in kept.rows.enumerated() { back[10 + k] = row }
    XCTAssertTrue(PeakHold.standing(kept, over: back).isEmpty)
  }

  /// Two signals side by side, as a tinySA Ultra+ showed them at 907 and 908 MHz: a ripple top between their valleys
  /// is in neither label's piece. Kept as both labels leave, or one kept beside one still held, the line runs from one
  /// peak to the next as it was, with no V down to the noise between them. A peak alone keeps its sides as they are.
  func testTheLineJoinsAKeptPeakToThePeakBesideIt() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 24)))
    var old = [Int?](repeating: 206, count: 450)
    let seen: [Int] = [
      203, 207, 204, 202, 197, 201, 196, 196, 203, 195, 183, 174, 167, 162, 166, 170, 174, 170, 177, 170, 166, 161, 159,
      153, 128, 87, 68, 53, 45, 42, 41, 41, 41, 45, 50, 54, 70, 98, 131, 162, 167,
    ]
    for (k, row) in seen.enumerated() { old[96 - 30 + k] = row }
    let a = try XCTUnwrap(PeakHold.kept(old, under: PeakHold.Peak(column: 109, row: 162), in: graph))
    let b = try XCTUnwrap(PeakHold.kept(old, under: PeakHold.Peak(column: 126, row: 41), in: graph))
    XCTAssertEqual(a.start + a.rows.count - 1, 112 - 30, "907's piece ends at its valley")
    XCTAssertEqual(b.start, 114 - 30, "908's begins at its own")
    let noise = [Int?](repeating: 206, count: 450)
    // Both kept: one line from 907 to 908, as it was.
    let both = PeakHold.line(noise, keeping: [a, b])
    XCTAssertEqual(both[113 - 30], 170, "the ripple between them")
    XCTAssertEqual(Array(both[(109 - 30)...(126 - 30)]), Array(old[(109 - 30)...(126 - 30)]))
    // 907 kept beside 908 still held, the ripple's column let go: joined to it the same.
    var held = noise
    for i in (114 - 30)...(136 - 30) { held[i] = old[i] }
    XCTAssertEqual(PeakHold.line(held, keeping: [a])[113 - 30], 170, "kept beside held")
    // A peak alone: its sides as they are, the line now beyond its valleys.
    let alone = PeakHold.line(noise, keeping: [a])
    XCTAssertEqual(Array(alone[(113 - 30)...(118 - 30)]), Array(noise[(113 - 30)...(118 - 30)]))
    XCTAssertEqual(alone[a.start - 1], 206)
  }

  /// A GIF's label leaving keeps its peak in the held line, whole and at full strength, as it was, part of the one
  /// line, all the while it dissolves, and the line lets go of it as the label has gone.
  func testALabelLeavingKeepsItsPeakInTheLine() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    let flat = [Int?](repeating: 250, count: 450)
    var bump = flat
    for d in -6...6 { bump[300 - 30 + d] = 200 + max(0, abs(d) - 1) * 8 }  // a flat top, three columns
    var peak = PeakHold.Peak(column: 300, row: 200, time: t0)
    peak.number = 1
    peak.frequency = scale.frequency(column: 300, of: graph)
    peak.level = scale.level(atRow: 200)
    func state(_ rows: [Int?], _ peaks: [PeakHold.Peak]) -> PeakHold.State {
      var state = PeakHold.State(
        graph: graph, rows: rows, times: Array(repeating: t0, count: 450), scale: scale, peaks: peaks, since: t0,
        window: 60)
      state.peaks = peaks
      return state
    }
    for readouts in [PeakLook.Readouts.labels, .box] {
      let picture = PeakPicture(width: 480, height: 320, scale: 1, look: PeakLook(readouts: readouts, wash: wash))
      let drawn = PeakPicture.DrawnLabels()
      _ = picture.pixels(for: state(bump, [peak]), drawn: drawn)
      let label = try XCTUnwrap(drawn.byNumber[1])
      // The whole peak, both sides of its flat top, drawn out of the flat line now and into it again.
      let line = try XCTUnwrap(label.line)
      let runs = PeakHold.standing(line, over: flat)
      let points = runs.flatMap { $0 }
      XCTAssertEqual(points.map(\.row).min(), 200, "its top")
      XCTAssertEqual(points.first?.row, 250, "out of the line now")
      XCTAssertEqual(points.last?.row, 250, "into it again")
      XCTAssertLessThan(points.first?.i ?? 999, 270 - 6, "left of its peak")
      XCTAssertGreaterThan(points.last?.i ?? 0, 270 + 6, "right of it")
      // Its peak gone from the held line too: the line is flat there now.
      let gone = state(flat, [])
      let none = picture.pixels(for: gone)
      let whole = picture.pixels(for: gone, leaving: [.init(drawn: label, shown: 1)])
      let half = picture.pixels(for: gone, leaving: [.init(drawn: label, shown: 0.5)])
      // The bump, under its label: the peak as the line drew it, at full strength while its label dissolves.
      let top = (199 ..< 252).flatMap { y in (285 ..< 316).map { y * 480 + $0 } }
      let held = picture.pixels(for: state(bump, []))
      XCTAssertGreaterThan(top.filter { whole[$0] != none[$0] }.count, 10, "\(readouts): its peak drawn")
      XCTAssertTrue(top.allSatisfy { whole[$0] == held[$0] }, "\(readouts): as it was, part of the line")
      XCTAssertTrue(top.allSatisfy { half[$0] == whole[$0] }, "\(readouts): at full while its label dissolves")
      XCTAssertEqual(picture.pixels(for: gone, leaving: [.init(drawn: label, shown: 0)]), none, "gone with it")
      // The line drawn now stays on top: where the flat line runs, it's the line's.
      let flatLine = (248 ..< 252).flatMap { y in (100 ..< 200).map { y * 480 + $0 } }
      XCTAssertTrue(flatLine.allSatisfy { whole[$0] == none[$0] })
    }
  }

  /// In a GIF a label fades as it leaves, but one gone with its hold (another span, Clear Peaks) goes at once with its
  /// piece of the line, as in the window: it was drawn over the new span's graph for half a minute at 20×.
  func testInAGIFALabelGoneWithItsHoldGoesAtOnce() throws {
    let screen = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    func state(_ peaks: [PeakHold.Peak], since: Double) -> PeakHold.State {
      var peaks = peaks
      for k in peaks.indices {
        peaks[k].frequency = scale.frequency(column: peaks[k].column, of: graph)
        peaks[k].level = scale.level(atRow: Double(peaks[k].row))
      }
      return PeakHold.State(
        graph: graph, rows: Array(repeating: nil, count: graph.right - graph.left), scale: scale, peaks: peaks,
        since: t0 + since, window: nil)
    }
    var first = peak(1, column: 150, time: 0)
    first.row = 200
    let frames = stride(from: 0.0, through: 4, by: 0.5).map { RecordedFrame(screen, at: t0 + $0) }
    /// The GIF's picture a second after 2 s.
    func shown(_ moments: [PeakMoment]) throws -> [UInt32] {
      let clip = try XCTUnwrap(Clip(frames: frames, from: t0, to: t0 + 4, arrivals: frames.map(\.time), peaks: moments))
      let options = GIFOptions(
        scale: 1, showsDate: false, showsTime: false, speed: 1, framesPerSecond: 5,
        peaks: PeakLook(readouts: .labels, wash: wash))
      let gif = try DecodedGIF(try XCTUnwrap(GIF.make(clip, options: options)).data)
      var time = 0.0
      for image in gif.images {
        time += Double(max(image.delay, 1)) / 100
        if time > 3 { return image.canvas }
      }
      return []
    }
    let began = PeakMoment(time: t0, state: state([first], since: 0))
    let none = try shown([PeakMoment(time: t0, state: state([], since: 0))])
    XCTAssertFalse(none.isEmpty)
    XCTAssertNotEqual(
      try shown([began, PeakMoment(time: t0 + 2, state: state([], since: 0))]), none, "leaving: it fades")
    XCTAssertEqual(
      try shown([began, PeakMoment(time: t0 + 2, state: state([], since: 2))]), none, "gone with its hold")
    XCTAssertEqual(
      try shown([
        began, PeakMoment(time: t0 + 1.5, state: state([], since: 0)), PeakMoment(time: t0 + 2, state: nil),
        PeakMoment(time: t0 + 2.2, state: state([], since: 2.2)),
      ]), none, "fading already as the hold went")
  }

  /// Held at its fullest, then eased out: half way through its fade, half of it; none after. A GIF draws it in
  /// eighths.
  func testTheWashsStrengthByItsAge() {
    XCTAssertEqual(wash.amount(at: -0.1), 0)
    XCTAssertEqual(wash.amount(at: 0), 1)
    XCTAssertEqual(wash.amount(at: 0.79), 1)
    XCTAssertEqual(wash.amount(at: 0.8 + 0.4), (1 + cos(.pi / 8)) / 2, accuracy: 1e-9, "slow as it starts to fade")
    XCTAssertEqual(wash.amount(at: 2.4), 0.5, accuracy: 1e-9)
    XCTAssertLessThan(wash.amount(at: 3.9), 0.01)
    XCTAssertEqual(wash.amount(at: 4), 0)
    XCTAssertEqual(wash.level(at: 2.4), 0.5)
    XCTAssertEqual(wash.level(at: 1.2) * 8, (wash.level(at: 1.2) * 8).rounded())
    XCTAssertEqual(wash.level(at: 3.99), 0, "its last sliver drawn as none")
  }

  /// Played faster than it happened, a new label's wash is seen for less, smoothly, from 4 s at the speed it happened
  /// to 2 s at 20× and after, held for a fifth of that and faded for the rest.
  func testTheWashIsShorterTheFasterItPlays() {
    for (speed, seconds) in [(0.5, 4.0), (1, 4), (2, 3.54), (5, 2.93), (10, 2.46), (20, 2), (30, 2)] {
      XCTAssertEqual(LabelWash.onScreen(speed: speed), seconds, accuracy: 0.005, "at \(speed)×")
    }
    let fast = wash.at(speed: 10)
    XCTAssertEqual(fast.total, LabelWash.onScreen(speed: 10), accuracy: 1e-9)
    XCTAssertEqual(fast.held / fast.total, 0.2, accuracy: 1e-9)
    XCTAssertEqual(wash.at(speed: 1), wash)
  }

  /// A 10× GIF of 80 s, a second label coming 20 s in: it's washed from 2 s of playing, for 2.46 s of it (at 10×,
  /// `LabelWash.onScreen`), its fullest for a fifth of that, while the label that was there from the start never is. The GIF
  /// stays near its size without the wash, its colours well inside a GIF's 256. On demand (`scripts/scenarios.sh
  /// recording`): TINYSA_SCREEN_WASH_PICTURES=<folder> saves frames at its fullest, half way and after.
  func testAGIFWashesANewLabelByItsPlaying() throws {
    try onlyOnDemand("recording")
    let screen = try Fixture.screen("screen-915.png")
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    func state(_ peaks: [PeakHold.Peak]) -> PeakHold.State {
      var peaks = peaks
      for k in peaks.indices {
        peaks[k].frequency = scale.frequency(column: peaks[k].column, of: graph)
        peaks[k].level = scale.level(atRow: Double(peaks[k].row))
      }
      return PeakHold.State(
        graph: graph, rows: Array(repeating: nil, count: graph.right - graph.left), scale: scale, peaks: peaks,
        since: t0, window: nil)
    }
    var first = peak(1, column: 150, time: 0)
    first.row = 200
    var second = peak(2, column: 350, time: 20)
    second.row = 120
    let moments = [PeakMoment(time: t0, state: state([first])), PeakMoment(time: t0 + 20, state: state([first, second]))]
    let frames = stride(from: 0.0, through: 80, by: 0.5).map { RecordedFrame(screen, at: t0 + $0) }
    let clip = try XCTUnwrap(
      Clip(frames: frames, from: t0, to: t0 + 80, arrivals: frames.map(\.time), peaks: moments))

    func gif(_ wash: LabelWash?) throws -> (data: Data, frames: [(time: TimeInterval, tinted: Int, image: CGImage)]) {
      let options = GIFOptions(
        scale: 2, showsDate: false, showsTime: false, speed: 10, framesPerSecond: 10,
        peaks: PeakLook(readouts: .labels, wash: wash))
      let made = try XCTUnwrap(GIF.make(clip, options: options))
      let source = try XCTUnwrap(CGImageSourceCreateWithData(made.data as CFData, nil))
      var time = 0.0
      var out: [(TimeInterval, Int, CGImage)] = []
      for i in 0..<CGImageSourceGetCount(source) {
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, i, nil))
        let decoded = try XCTUnwrap(Snapshot(image))
        // The wash's magenta over the label's black: red and blue up together, green well under both.
        let tinted = decoded.pixels.filter {
          let (r, g, b) = Snapshot.rgb($0)
          return r > 3 && b > 3 && Int(g) * 2 < Int(min(r, b))
        }.count
        out.append((time, tinted, image))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
        let info = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        time += (info?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? 0.1
      }
      return (made.data, out)
    }
    let plain = try gif(nil)
    let washed = try gif(wash)
    // Every step's colours in the GIF's palette, with room to spare for more labels washing at once.
    var colours = 0
    _ = GIF.render(
      clip, options: GIFOptions(scale: 2, showsDate: false, showsTime: false, speed: 10, framesPerSecond: 10,
        peaks: PeakLook(readouts: .labels, wash: wash)), progress: { _ in }, stop: { false }, each: { _ in }
    ).map { colours = $0.palette.count }
    XCTAssertLessThan(colours, 200, "the GIF's colours")
    if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_WASH_PICTURES"] {
      for at in [2.2, 3.2, 4.6] {
        guard let frame = washed.frames.last(where: { $0.time <= at + 0.001 }) else { continue }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("gif-wash-\(at).png")
        let destination = try XCTUnwrap(
          CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, frame.image, nil)
        CGImageDestinationFinalize(destination)
      }
      print("label wash: \(washed.data.count) bytes washed, \(plain.data.count) plain, \(colours) colours")
    }
    XCTAssertTrue(plain.frames.allSatisfy { $0.tinted == 0 }, "no wash without one")
    let begins = try XCTUnwrap(washed.frames.first { $0.tinted > 0 }?.time)
    let ends = try XCTUnwrap(washed.frames.first { $0.time > begins && $0.tinted == 0 }?.time)
    XCTAssertEqual(begins, 2, accuracy: 0.15, "from when the label comes, 20 s of recording at 10×")
    // Its last eighth until 91% of its 2.46 s (less than a sixteenth of the colour is drawn as none).
    XCTAssertGreaterThan(ends, 2 + 2.1, "2.46 s of playing at 10×")
    XCTAssertLessThanOrEqual(ends, 2 + 2.5)
    func tint(at time: TimeInterval) -> Int { washed.frames.last { $0.time <= time + 0.001 }?.tinted ?? 0 }
    XCTAssertEqual(tint(at: 1.5), 0, "the label there from the start isn't new")
    XCTAssertGreaterThan(tint(at: 2.2), 100, "at its fullest")
    XCTAssertEqual(tint(at: 2.2), tint(at: 2.45), "held")
    XCTAssertGreaterThan(tint(at: 3.2), 0, "fading")
    XCTAssertLessThan(tint(at: 3.2), tint(at: 2.2), "fading")
    XCTAssertEqual(tint(at: 7), 0, "over")
    XCTAssertLessThan(
      Double(washed.data.count), Double(plain.data.count) * 1.5 + 20_000,
      "\(washed.data.count) bytes washed, \(plain.data.count) plain")


  }
}
