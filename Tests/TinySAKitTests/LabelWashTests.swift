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
  }

  /// A GIF's label leaving keeps its piece of the held line, dissolving with it beneath the line drawn now.
  func testALabelLeavingKeepsItsPieceOfTheLine() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    let flat = [Int?](repeating: 250, count: 450)
    var bump = flat
    for d in -6...6 { bump[300 - 30 + d] = 200 + abs(d) * 8 }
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
      XCTAssertFalse(label.line.isEmpty)
      // Its peak gone from the held line too: the line is flat there now.
      let gone = state(flat, [])
      let none = picture.pixels(for: gone)
      let whole = picture.pixels(for: gone, leaving: [.init(drawn: label, shown: 1)])
      let half = picture.pixels(for: gone, leaving: [.init(drawn: label, shown: 0.5)])
      // The bump's top, over the flat line: the piece, at full while it shows whole, about half dissolving.
      let top = (190 ..< 215).flatMap { y in (295 ..< 306).map { y * 480 + $0 } }
      let piece = top.filter { whole[$0] != none[$0] }
      XCTAssertGreaterThan(piece.count, 10, "\(readouts): its piece drawn")
      let kept = Double(piece.filter { half[$0] == whole[$0] }.count) / Double(piece.count)
      XCTAssertEqual(kept, 0.5, accuracy: 0.2, "\(readouts): fading with it")
      XCTAssertTrue(Set(half).isSubset(of: Set(whole).union(none)), "no colour of its own")
      XCTAssertEqual(picture.pixels(for: gone, leaving: [.init(drawn: label, shown: 0)]), none, "gone with it")
      // The line drawn now stays on top: where the flat line runs, it's the line's.
      let flatLine = (248 ..< 252).flatMap { y in (100 ..< 200).map { y * 480 + $0 } }
      XCTAssertTrue(flatLine.allSatisfy { whole[$0] == none[$0] })
    }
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
