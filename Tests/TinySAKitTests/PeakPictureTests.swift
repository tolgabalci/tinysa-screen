import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit

/// The peak hold in pictures (GIFs, screenshots) and its words: when each peak came in, the box in the order they came,
/// the labels by them.
final class PeakPictureTests: XCTestCase {
  // MARK: Translucent edges and arrows

  /// How opaque a label's edge and arrows are: 0.8 for a colour that then still has 3 to 1 over black, more in
  /// steps of 0.05 for one that doesn't, solid when nothing less would do.
  func testAMarksOpacityKeepsItReadableOverBlack() {
    XCTAssertEqual(PeakLook.Color.orange.markAlpha, 0.8, accuracy: 0.001)
    XCTAssertEqual(PeakLook.Color.cyan.markAlpha, 0.8, accuracy: 0.001)
    XCTAssertEqual(PeakLook.Color(red: 247, green: 79, blue: 158).markAlpha, 0.8, accuracy: 0.001, "pink")
    XCTAssertEqual(PeakLook.Color(red: 0, green: 122, blue: 255).markAlpha, 0.8, accuracy: 0.001, "blue")
    XCTAssertEqual(PeakLook.Color(red: 149, green: 61, blue: 150).markAlpha, 0.95, accuracy: 0.001, "purple")
    XCTAssertEqual(PeakLook.Color(red: 40, green: 40, blue: 40).markAlpha, 1, "too dark at any opacity: solid")
  }

  /// A pixel of the peaks' picture over the screen's: its own where it's solid, the screen's where it has nothing,
  /// the two mixed where it's a translucent mark.
  func testATranslucentMarkIsMixedWithTheScreenUnderIt() {
    let pink = PeakLook.Color(red: 247, green: 79, blue: 158)
    let black = Snapshot.pixel(r: 0, g: 0, b: 0)
    let cyan = Snapshot.pixel(r: 0, g: 255, b: 255)
    XCTAssertEqual(PeakPicture.shown(0, over: cyan), cyan, "nothing drawn: the screen")
    XCTAssertEqual(PeakPicture.shown(pink.pixel, over: cyan), pink.pixel, "solid: the picture's own")
    XCTAssertEqual(pink.pixel(alpha: 1), pink.pixel)
    let mark = pink.pixel(alpha: 0.8)
    XCTAssertTrue(Snapshot.rgb(PeakPicture.shown(mark, over: black)) == (198, 63, 126), "four fifths of it over black")
    XCTAssertTrue(
      Snapshot.rgb(PeakPicture.shown(mark, over: cyan)) == (198, 114, 177), "a fifth of the trace under it shows")
    // A label's background: black at 0.72, so a trace behind a label is dimmed, not hidden.
    let inside = PeakLook.Color(red: 0, green: 0, blue: 0).pixel(alpha: PeakPicture.boxAlpha)
    XCTAssertTrue(Snapshot.rgb(PeakPicture.shown(inside, over: cyan)) == (0, 71, 71))
    XCTAssertEqual(PeakPicture.shown(mark, over: black) >> 24 & 0xFF, 0xFF, "the mixed pixel is solid")
    // A letter's soft edge on that background: over black it's the grey it always was, and over a trace it lets
    // through what the background beside it does, less the letter's share.
    let white = Snapshot.pixel(r: 255, g: 255, b: 255)
    let edge = PeakPicture.soft(white, 3.0 / 7, over: black, through: PeakPicture.boxAlpha)
    XCTAssertTrue(Snapshot.rgb(PeakPicture.shown(edge, over: black)) == (109, 109, 109))
    let seen = Snapshot.rgb(PeakPicture.shown(edge, over: cyan))
    XCTAssertEqual(Int(seen.r), 109, accuracy: 1)
    XCTAssertEqual(Int(seen.g), 109 + 41, accuracy: 2, "four sevenths of the 71 the background lets through")
  }

  /// A GIF of crowded labels with arrows keeps every colour as it was mixed: the translucent edges, arrows and
  /// backgrounds add a few colours over the black, the grid and the trace, far from filling the GIF's 256.
  func testTranslucentMarksLeaveAGIFsColoursAlone() throws {
    let crowd = screen(peaks: [(200, 110), (206, 120), (212, 105), (218, 125), (224, 100), (360, 140)])
    var state = try held([(crowd, 0)])
    for i in state.peaks.indices { state.peaks[i].time = start.addingTimeInterval(Double(i)) }
    let frames = [RecordedFrame(crowd, at: start)]
    let clip = try XCTUnwrap(
      Clip(
        frames: frames, from: start, to: start.addingTimeInterval(1),
        peaks: [PeakMoment(time: start, state: state)]))
    func colours(_ look: PeakLook?) throws -> Set<UInt32> {
      let options = GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: look)
      let gif = try DecodedGIF(try XCTUnwrap(GIF.make(clip, options: options)).data)
      return Set(try XCTUnwrap(gif.images.last).canvas)
    }
    let plain = try colours(nil)
    let look = PeakLook(readouts: .labels)
    let labeled = try colours(look)
    XCTAssertLessThanOrEqual(labeled.count - plain.count, 40, "the labels' colours")
    XCTAssertLessThan(labeled.count, 128)
    // The edge over black, as mixed: four fifths of the labels' colour, exactly.
    let edge = PeakPicture.shown(look.labelColor.pixel(alpha: look.labelColor.markAlpha), over: PeakPicture.black)
    XCTAssertTrue(labeled.contains(GIFTests.rgb(edge)), "the edge's colour over black is in the GIF as mixed")
    XCTAssertFalse(labeled.contains(GIFTests.rgb(look.labelColor.pixel)), "nothing of a label is solid in its colour")
  }

  let start = Date(timeIntervalSinceReferenceDate: 1000)  // 2001-01-01 00:16:40 UTC
  let utc = TimeZone(identifier: "UTC")!
  let us = Locale(identifier: "en_US")
  static let cyan = PeakLook.Color.cyan.pixel

  /// A screen like the analyzer's: a dotted grid every 24 rows from x = 30, the noise floor at row 200, and peaks.
  func screen(peaks: [(column: Int, row: Int)]) -> Snapshot {
    var screen = Snapshot(
      width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for y in stride(from: 0, through: 240, by: 24) {
      for x in stride(from: 30, to: 480, by: 2) { screen.pixels[y * 480 + x] = grey }
    }
    for y in stride(from: 0, through: 240, by: 2) { screen.pixels[y * 480 + 30] = grey }
    for x in 30..<480 { screen.pixels[200 * 480 + x] = yellow }
    for peak in peaks {
      for y in peak.row...200 { screen.pixels[y * 480 + peak.column] = yellow }
    }
    return screen
  }

  /// The hold of `screens` (each at its seconds from `start`), its labels as if read: 900 to 930 MHz across the
  /// graph, +10 dBm at the top, 10 dB a division of 24 rows; its peaks numbered highest first, every top 6 dB over the
  /// floor among them (the placement is what these tests check, not which tops get labels).
  func held(_ screens: [(Snapshot, TimeInterval)]) throws -> PeakHold.State {
    let hold = PeakHold()
    for (screen, seconds) in screens { hold.add(screen, at: start.addingTimeInterval(seconds)) }
    var state = try XCTUnwrap(hold.state)
    state.scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000)
    state.peaks = PeakHold.peaks(in: state, count: 5, rule: .allTops).enumerated().map { i, peak in
      var peak = peak
      peak.number = i + 1
      return peak
    }
    return state
  }

  /// The box is off the peaks' tops, and the numbers over them, while the graph has room for it elsewhere. Four peaks
  /// with room for 15 had it in the middle of the graph, over the tallest (up to 1.9.0).
  func testTheBoxIsOffThePeaks() throws {
    let tall = [(173, 43), (212, 43), (202, 130), (37, 145)]
    for peaks in [1, 2, 3, 4].map({ Array(tall.prefix($0)) }) {
      let screen = screen(peaks: peaks)
      let hold = PeakHold()
      hold.peakCount = 15
      let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
      for k in 0..<3 { hold.add(screen, at: start.addingTimeInterval(Double(k)), labels: scale) }
      let state = try XCTUnwrap(hold.state)
      XCTAssertEqual(state.peaks.count, peaks.count)
      for size in [1, 2] {
        let picture = PeakPicture(
          width: 480 * size, height: 320 * size, scale: size, look: PeakLook(readouts: .box), locale: us, timeZone: utc)
        let box = try XCTUnwrap(picture.readoutsBox(state))
        for (x, y) in peaks {
          let number = CGRect(x: (x - 6) * size, y: (y - 16) * size, width: 12 * size, height: 17 * size)
          XCTAssertFalse(box.intersects(number), "\(peaks.count) peaks at scale \(size): the box \(box) over \((x, y))")
        }
      }
    }
  }

  /// "12:16:45 AM", the narrow space before AM as a plain one.
  func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }

  /// A peak's time is the sweep that first reached its held level: a later sweep as high leaves it, a higher one
  /// moves it.
  func testPeaksRememberWhenTheyCameIn() throws {
    let state = try held([
      (screen(peaks: [(100, 120), (300, 150)]), 0),
      (screen(peaks: [(100, 120), (300, 140)]), 2),
      (screen(peaks: [(100, 110), (300, 140)]), 4),
      (screen(peaks: [(100, 110), (300, 140)]), 6),
    ])
    let times = Dictionary(uniqueKeysWithValues: state.peaks.map { ($0.column, $0.time) })
    XCTAssertEqual(times[100], start.addingTimeInterval(4))
    XCTAssertEqual(times[300], start.addingTimeInterval(2))
  }

  /// The box says the hold's period, then lists a peak a line in the order they came in, not by number: its number,
  /// the time to the second, the frequency as finely as a column resolves and the level.
  func testTheBoxListsThePeaksInTheOrderTheyCameIn() throws {
    var state = try held([(screen(peaks: [(100, 120), (300, 150)]), 0)])
    XCTAssertEqual(state.peaks.count, 2)
    state.peaks[0].time = start.addingTimeInterval(9)  // number 1 came in last
    state.peaks[1].time = start.addingTimeInterval(5)
    let lines = state.readouts(locale: us, timeZone: utc).map(plain)
    XCTAssertEqual(lines.count, 3)
    XCTAssertEqual(lines[0], "Peak hold, until cleared")
    XCTAssertTrue(lines[1].hasPrefix("2  12:16:45 AM  9"), lines[1])
    XCTAssertTrue(lines[2].hasPrefix("1  12:16:49 AM  9"), lines[2])
    XCTAssertTrue(lines[1].hasSuffix(" dBm"), lines[1])
    XCTAssertEqual(lines[1].split(separator: ".").last?.prefix(2).allSatisfy(\.isNumber), true, "decimals")
    state.window = 60
    XCTAssertEqual(state.readouts(locale: us, timeZone: utc).first, "Peak hold, last 1:00")
  }

  /// A label's frequency is in the side list's unit for the value, to three figures, rounded, even where rounding
  /// makes a thousand; the box's list has the side list's unit at the graph's resolution.
  /// A level that rounds to zero reads "0 dBm", never "−0 dBm", in labels, the side list and what programs read.
  func testALevelRoundingToZeroHasNoMinusSign() {
    XCTAssertEqual(PeakHold.level(-0.4, resolution: 1), "0 dBm")
    XCTAssertEqual(PeakHold.level(0.4, resolution: 1), "0 dBm")
    XCTAssertEqual(PeakHold.level(-0.6, resolution: 1), "−1 dBm")
    XCTAssertEqual(PeakHold.levelNumber(-0.04, resolution: 0.1), "0.0")
    XCTAssertEqual(PeakHold.levelNumber(-0.06, resolution: 0.1), "−0.1")
    XCTAssertEqual(PeakHold.unsignedZero(-0.004, decimals: 2).sign, .plus)
    var peak = PeakHold.Peak(column: 200, row: 40, time: nil)
    peak.frequency = 910_000_000
    peak.level = -0.3
    XCTAssertEqual(peak.label().last, "0 dBm")
  }

  func testALabelsFrequencyInTheSideListsUnit() {
    let cases: [(Int64, String)] = [
      (918_400_000, "918 MHz"), (13_560_000, "13.6 MHz"), (50_300_000, "50.3 MHz"), (5_746_000_000, "5.75 GHz"),
      (2_437_000_000, "2.44 GHz"), (472_000, "472 kHz"), (99_960_000, "100 MHz"), (9_996_000, "10.0 MHz"),
      (999_600_000, "1000 MHz"), (999_960, "1000 kHz"), (1_000_000, "1.00 MHz"), (7_300_000_000, "7.30 GHz"),
    ]
    for (hertz, words) in cases { XCTAssertEqual(PeakHold.labelFrequency(hertz), words, "\(hertz) Hz") }
    var state = PeakHold.State(
      graph: Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: []), rows: [], times: [],
      scale: GraphScale(level0: 10, perRow: -10.0 / 24, start: 5_700_000_000, stop: 5_800_000_000), peaks: [],
      since: start, window: 60)
    var peak = PeakHold.Peak(number: 1, column: 100, row: 50)
    (peak.time, peak.frequency, peak.level) = (start, 5_746_000_000, -45)
    state.peaks = [peak]
    XCTAssertEqual(
      state.readouts(locale: us, timeZone: utc).last,
      "1  \(PeakHold.clock(start, locale: us, timeZone: utc))  5.746 GHz  −45 dBm")
  }

  /// Without the box, a peak's label is when it came in, its megahertz to the nearest and its level to the decibel.
  func testALabelBesideAPeak() {
    var peak = PeakHold.Peak(number: 3, column: 100, row: 50)
    XCTAssertEqual(peak.label(locale: us, timeZone: utc), ["3"], "nothing known yet but its number")
    peak.time = start
    peak.frequency = 910_740_000
    peak.level = -58.4
    XCTAssertEqual(peak.label(locale: us, timeZone: utc), ["12:16:40", "911 MHz", "−58 dBm"], "no AM or PM")
    let british = Locale(identifier: "en_GB")  // a 24-hour clock: nothing to drop
    XCTAssertEqual(
      peak.label(locale: british, timeZone: utc).first, PeakHold.clock(start, locale: british, timeZone: utc))
  }

  /// The sizes of a label in each form: whole, one line, its frequency, its figures.
  static let formSizes = [
    CGSize(width: 60, height: 40), CGSize(width: 90, height: 14), CGSize(width: 50, height: 14),
    CGSize(width: 24, height: 14),
  ]

  /// Labels drawn smaller last time, with room all around them now, are all whole again at once, not one a picture
  /// (up to 1.8.0 only the oldest tried, and while it couldn't, none of the others did).
  func testEveryLabelDrawnSmallerIsWholeAgainWhereThereIsRoom() {
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let tops = [CGPoint(x: 80, y: 100), CGPoint(x: 240, y: 100), CGPoint(x: 400, y: 100)]
    // The oldest has no room for its whole form by its peak: the analyzer's words around it leave only its figures' width.
    let words = [CGRect(x: 0, y: 0, width: 62, height: 320), CGRect(x: 98, y: 0, width: 50, height: 320)]
    let placed = PeakLabels.place(
      forms: Array(repeating: Self.formSizes, count: 3), [.full, .compact, .unit, .tag], at: tops, order: [0, 1, 2],
      within: bounds, gap: 4, previousForms: [.tag, .unit, .compact], words: words)
    XCTAssertEqual(placed.dropFirst().map(\.form), [.full, .full], "whole again at once, whatever the oldest takes")
  }

  /// A label is smaller only where no whole spot exists, never for labels leaving: those in the way of its whole form go
  /// at once (1.8.0, an RFID inventory: labels small at the top over room a leaving label's arrow crossed).
  func testLabelsLeavingGiveWayToALabelsWholeForm() {
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let tops = [CGPoint(x: 80, y: 100), CGPoint(x: 240, y: 100), CGPoint(x: 400, y: 100)]
    let taken = [
      PeakLabels.Taken(rect: CGRect(x: 0, y: 0, width: 62, height: 320)),
      PeakLabels.Taken(rect: CGRect(x: 98, y: 0, width: 50, height: 320)),
    ]
    var gone = Set<Int>()
    let placed = PeakLabels.place(
      forms: Array(repeating: Self.formSizes, count: 3), [.full, .compact, .unit, .tag], at: tops, order: [0, 1, 2],
      within: bounds, gap: 4, previousForms: [.tag, .unit, .compact], around: taken, givingWay: { gone = $0 })
    XCTAssertEqual(placed.map(\.form), [.full, .full, .full])
    XCTAssertFalse(gone.isEmpty, "the labels leaving in the oldest's way go")
  }

  /// An arrow points at a real tip of its signal, never at the valley between its humps: a label whose arrow can't point
  /// at its tip from where it went is laid out again to the tip (1.8.0, RFID inventories: arrows ended between humps).
  func testEveryArrowPointsAtARealTip() {
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let tops = (0..<6).map { CGPoint(x: 150 + CGFloat($0) * 22, y: 30 + CGFloat($0 % 2) * 3) }
    let tips = tops.indices.map { CGPoint(x: tops[$0].x + ($0 % 2 == 0 ? -9 : 9), y: tops[$0].y) }
    let forms: [PeakLabels.Form] = [.full, .compact, .unit, .tag]
    let sizes = Array(repeating: Self.formSizes, count: tops.count)
    func aimedTops() -> [CGPoint?] {
      let placed = PeakLabels.place(forms: sizes, forms, at: tops, within: bounds, gap: 4, tips: tips)
      let aim = PeakLabels.aimed(placed.map(\.place), tops: tops, tips: tips, within: bounds, gap: 4)
      return placed.indices.map { aim.places[$0].arrowStart == nil ? nil : aim.tops[$0] }
    }
    let arrows = aimedTops()
    XCTAssertTrue(arrows.contains { $0 != nil }, "a crowd with arrows")
    for (i, end) in arrows.enumerated() {
      if let end { XCTAssertEqual(end, tips[i], "label \(i)'s arrow at its tip") }
    }
  }

  /// A hard rule, the owner's: a label is drawn smaller only where no clean spot for a bigger form exists, never because a
  /// layout took long. Each try held up past any time limit there was (50 ms, the window's up to 1.8.0 build 894), a
  /// crowd still takes the same forms and places as on an idle Mac, and is clean.
  func testNoTimeLimitChangesALabelsForm() {
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let tops = (0..<5).map { CGPoint(x: 120 + CGFloat($0) * 18, y: 40 + CGFloat($0 % 3) * 4) }
    let forms: [PeakLabels.Form] = [.full, .compact, .unit, .tag]
    let sizes = Array(repeating: Self.formSizes, count: tops.count)
    let idle = PeakLabels.place(forms: sizes, forms, at: tops, within: bounds, gap: 4)
    var held = false
    PeakLabels.eachTry = {
      guard !held else { return }
      held = true
      Thread.sleep(forTimeInterval: 0.08)
    }
    defer { PeakLabels.eachTry = nil }
    let busy = PeakLabels.place(forms: sizes, forms, at: tops, within: bounds, gap: 4)
    XCTAssertTrue(held)
    XCTAssertEqual(busy.map(\.form), idle.map(\.form), "no label smaller for time")
    XCTAssertEqual(busy.map(\.place.rect), idle.map(\.place.rect), "nor anywhere else")
    XCTAssertEqual(Self.faults(busy.map(\.place), tops, within: bounds), [])
  }

  /// The labels pressed for room at the top: those drawn smaller whose whole label doesn't fit above their peaks under
  /// the graph's top line. A whole label, far or near, isn't, nor a smaller one with room above.
  func testLabelsPressedForRoomAtTheTop() {
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let whole = CGSize(width: 60, height: 40)
    let tops = [CGPoint(x: 100, y: 20), CGPoint(x: 200, y: 20), CGPoint(x: 300, y: 20), CGPoint(x: 400, y: 120)]
    let placed: [(place: PeakLabels.Place, form: PeakLabels.Form)] = [
      (PeakLabels.Place(rect: CGRect(x: 70, y: 2, width: 60, height: 14)), .compact),  // smaller, under the top line
      (PeakLabels.Place(rect: CGRect(x: 170, y: 220, width: 60, height: 40), arrowStart: CGPoint(x: 200, y: 220)), .full),  // far
      (PeakLabels.Place(rect: CGRect(x: 304, y: 24, width: 60, height: 40)), .full),  // whole, right beside its peak
      (PeakLabels.Place(rect: CGRect(x: 370, y: 2, width: 60, height: 14)), .compact),  // smaller, but room above
    ]
    let pressed = PeakLabels.pressedAtTop(
      placed, wholes: Array(repeating: whole, count: 4), tops: tops, within: bounds, gap: 4)
    XCTAssertEqual(pressed, [0])
  }

  /// A layout taken again as it was only while each label stands as it did: a top without a label come right under one
  /// beside its peak, touching it, makes it need an arrow, so it's laid out again (a bench of 54 replays: 49 to 60
  /// pictures showed such a label as touching).
  func testALayoutIsntTakenAgainWithATopComeByATouchingLabel() throws {
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let tops = [CGPoint(x: 100, y: 100)]
    let rect = CGRect(x: 104, y: 90, width: 60, height: 20)  // beside its peak, level with it, touching
    let line = PeakLabels.Line([], within: bounds, words: [])
    XCTAssertNil(try XCTUnwrap(PeakLabels.spot(rect, for: 0, tops: tops, within: bounds, gap: 4, line: line)).start)
    let inputs = LabelMemory.Inputs(
      since: nil, numbers: [1], tops: tops, sizes: [[rect.size]], forms: [.full], bounds: bounds, gap: 4, words: [],
      taken: [])
    let memory = LabelMemory()
    memory.noteLayout(inputs, [(PeakLabels.Place(rect: rect), .full)], others: [])
    XCTAssertNotNil(memory.reused(inputs, others: []), "as it was")
    // Right under it, clear of its box.
    XCTAssertNil(memory.reused(inputs, others: [CGPoint(x: 130, y: 116)]), "a top come under it")
  }

  /// A crowd with no room right above its peaks goes in tiers close under them, found by a search for that crowd, and
  /// never in one far row while tiers fit (1.8.0 build 894: six labels in a row at the graph's bottom, room near).
  func testACrowdGoesInTiersNearItsPeaksBeforeAFarRow() throws {
    try onlyOnDemand("labels")
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let tops = (0..<6).map { CGPoint(x: 150 + CGFloat($0) * 20, y: 12) }
    // Labels leaving at the right, down to near the bottom: one row of all six fits only under them.
    let taken = [PeakLabels.Taken(rect: CGRect(x: 330, y: 30, width: 150, height: 220))]
    let sizes = Array(repeating: CGSize(width: 60, height: 40), count: tops.count)
    let places = PeakLabels.place(sizes, at: tops, within: bounds, gap: 4, around: taken)
    XCTAssertEqual(Self.faults(places, tops, within: bounds), [])
    XCTAssertTrue(places.allSatisfy { !$0.unclear }, "every label clean")
    let deepest = places.map(\.rect.maxY).max() ?? 0
    // A row of all six fits only under the labels leaving, from 250 down; tiers fit right under the peaks.
    XCTAssertLessThan(deepest, 200, "near their peaks, not in a row at the bottom: \(places.map(\.rect))")
  }

  /// A label leaving that leaves a new label no spot even as its figures goes at once, as one over a peak's top does,
  /// and the new label takes the room.
  func testALabelLeavingGivesWayToANewOneWithNoSpot() {
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let tops = [CGPoint(x: 240, y: 100)]
    // Labels leaving above and below its peak, the band between them lower than its figures.
    let taken = [
      PeakLabels.Taken(rect: CGRect(x: 0, y: 0, width: 480, height: 95)),
      PeakLabels.Taken(rect: CGRect(x: 0, y: 105, width: 480, height: 215)),
    ]
    var gone = Set<Int>()
    let placed = PeakLabels.place(
      forms: [Self.formSizes], [.full, .compact, .unit, .tag], at: tops, within: bounds, gap: 4, around: taken,
      givingWay: { gone = $0 })
    XCTAssertEqual(gone, [0], "the one above, where its figures go")
    XCTAssertTrue(taken[1].clear(of: placed[0].place.rect, start: placed[0].place.arrowStart, top: tops[0], margin: 2))
    XCTAssertLessThanOrEqual(placed[0].place.rect.maxY, tops[0].y)
  }

  /// A label goes as far under its peak as it must to be whole, its arrow up to it, rather than smaller near it.
  func testALabelGoesFurtherRatherThanSmaller() {
    let bounds = CGRect(x: 0, y: 0, width: 480, height: 320)
    let tops = [CGPoint(x: 240, y: 10)]
    // The analyzer's words on both sides, down to 200, with a channel between them too narrow for its whole form (labels
    // leaving there would give way to it now).
    let words = [CGRect(x: 0, y: 0, width: 220, height: 200), CGRect(x: 260, y: 0, width: 220, height: 200)]
    let placed = PeakLabels.place(
      forms: [Self.formSizes], [.full, .compact, .unit, .tag], at: tops, within: bounds, gap: 4,
      previousForms: [.compact], words: words)
    XCTAssertEqual(placed[0].form, .full)
    XCTAssertGreaterThan(placed[0].place.rect.minY - tops[0].y, 4.5 * 40, "deeper than up to 1.8.0 allowed")
    XCTAssertNotNil(placed[0].place.arrowStart)
    XCTAssertFalse(words.contains { $0.intersects(placed[0].place.rect) })
  }

  /// Labels go right above their peaks, centred, no arrow; at the graph's edge, shifted to fit with the peak still
  /// right under it; never over one another or a peak's top.
  func testLabelsGoRightAboveTheirPeaks() {
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    let size = CGSize(width: 60, height: 40)
    let tops = [CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 150), CGPoint(x: 390, y: 50)]
    let places = PeakLabels.place([size, size, size], at: tops, within: bounds, gap: 4)
    XCTAssertEqual(places[0].rect.midX, 100)
    XCTAssertEqual(places[0].rect.maxY, 196, "a gap above its top")
    XCTAssertEqual(places[1].rect.midX, 300)
    XCTAssertEqual(places[2].rect.maxX, 400, "at the right edge, shifted left")
    XCTAssertEqual(places.map(\.away), [false, false, false])
    XCTAssertEqual(Self.faults(places, tops, within: bounds), [])
  }

  /// Three peaks a few pixels apart: every label clear of the others and of the tops, those away from their peaks
  /// with an arrow from the middle of a side, long enough to see, none crossing another.
  func testPeaksTogetherGetLabelsClearOfEachOther() {
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    let size = CGSize(width: 60, height: 40)
    let tops = [CGPoint(x: 200, y: 200), CGPoint(x: 206, y: 195), CGPoint(x: 194, y: 198)]
    let places = PeakLabels.place([size, size, size], at: tops, order: [2, 0, 1], within: bounds, gap: 4)
    XCTAssertEqual(Self.faults(places, tops, within: bounds), [])
    let over = zip(places, tops).filter { !$0.0.away && $0.0.rect.maxY <= $0.1.y }
    XCTAssertLessThanOrEqual(over.count, 1, "one at most right above the three")
    // One right by its peak beside it is on the crowd's outside, nearer its own peak than any other.
    let (left, right) = (tops.map(\.x).min()!, tops.map(\.x).max()!)
    for (place, top) in zip(places, tops) where !place.away && place.rect.maxY > top.y {
      XCTAssertTrue(place.rect.minX >= right || place.rect.maxX <= left, "beside its peak, outside the crowd")
    }
    for (place, top) in zip(places, tops) where place.away {
      let start = try! XCTUnwrap(place.arrowStart)
      XCTAssertGreaterThanOrEqual(hypot(top.x - start.x, top.y - start.y), 20, "an arrow long enough to see")
      XCTAssertLessThan(place.rect.maxY, top.y, "above, where the graph's emptier")
    }
  }

  /// A new peak a little more than half a label from one labeled already: the new one's label goes higher, still
  /// centred on its peak, with an arrow straight down from the middle of its bottom edge; the other stays right above
  /// its own.
  func testANewerPeaksLabelGoesHigherWithAStraightArrow() {
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    let size = CGSize(width: 60, height: 40)
    let tops = [CGPoint(x: 200, y: 200), CGPoint(x: 240, y: 205)]
    let first = PeakLabels.place([size], at: [tops[0]], within: bounds, gap: 4)
    let places = PeakLabels.place([size, size], at: tops, within: bounds, gap: 4, previous: [first[0].rect, nil])
    XCTAssertEqual(places[0].rect.midX, 200)
    XCTAssertFalse(places[0].away, "the older, right above its peak")
    XCTAssertEqual(places[1].rect.midX, 240, "centred on its peak")
    XCTAssertLessThan(places[1].rect.maxY, places[0].rect.minY, "above the older one's")
    XCTAssertEqual(places[1].arrowStart, CGPoint(x: 240, y: places[1].rect.maxY), "straight down from its middle")
    XCTAssertEqual(Self.faults(places, tops, within: bounds), [])
  }

  /// Twin peaks, too close for a label each right above them: each label by its own peak, the left one's to the left
  /// one, the arrows not crossing.
  func testTwinPeaksLabelsDontCross() {
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    let size = CGSize(width: 60, height: 40)
    for order in [[0, 1], [1, 0]] {
      let tops = [CGPoint(x: 200, y: 150), CGPoint(x: 210, y: 152)]
      let places = PeakLabels.place([size, size], at: tops, order: order, within: bounds, gap: 4)
      XCTAssertEqual(Self.faults(places, tops, within: bounds), [], "order \(order)")
      for (place, top) in zip(places, tops) {
        let from = place.arrowStart ?? CGPoint(x: place.rect.midX, y: place.rect.maxY)
        XCTAssertLessThan(hypot(top.x - from.x, top.y - from.y), 2 * size.height, "by its own peak")
      }
    }
  }

  /// Peaks crowded near the graph's top, no room above them: the labels below and beside them, every arrow to its
  /// own peak, none crossing another or passing behind a label.
  func testLabelsBelowCrowdedPeaksDontCross() {
    let bounds = CGRect(x: 0, y: 0, width: 600, height: 300)
    let size = CGSize(width: 60, height: 40)
    let tops = (0..<6).map { CGPoint(x: 100 + CGFloat($0) * 14, y: 30 + CGFloat($0 % 2) * 4) }
    let places = PeakLabels.place(Array(repeating: size, count: tops.count), at: tops, within: bounds, gap: 4)
    XCTAssertEqual(Self.faults(places, tops, within: bounds), [])
  }

  /// A peak at the graph's top, no room above it: its label right beside it, no arrow, while no other top is right
  /// under that spot. With lower peaks there, too low for labels of their own, it goes where it can't be taken for
  /// theirs (an arrow to its own, or clear of them), and never over one.
  func testALabelBesideItsPeakIsntTakenForAnothers() {
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    let size = CGSize(width: 60, height: 40)
    let tops = [CGPoint(x: 200, y: 30)]
    let alone = PeakLabels.place([size], at: tops, within: bounds, gap: 4)
    XCTAssertFalse(alone[0].away, "right beside it")
    XCTAssertLessThan(alone[0].rect.minY, tops[0].y, "level with its top")
    // Lower peaks right under that spot and under the same spot on the other side.
    let rect = alone[0].rect
    let others = [CGPoint(x: rect.midX, y: rect.maxY + 6), CGPoint(x: 2 * tops[0].x - rect.midX, y: rect.maxY + 6)]
    let places = PeakLabels.place([size], at: tops, within: bounds, gap: 4, others: others)
    XCTAssertEqual(Self.faults(places, tops, within: bounds), [])
    let place = places[0]
    for other in others {
      XCTAssertFalse(place.rect.insetBy(dx: -3, dy: -3).contains(other), "over another top")
      if !place.away {
        let under = CGRect(x: place.rect.minX, y: place.rect.maxY, width: place.rect.width, height: 14)
        XCTAssertFalse(under.contains(other), "right over another top, read as its label")
      }
    }
  }

  /// A label stays where it was while that's clear: a new peak elsewhere moves none of the others. A label that had
  /// to go higher goes back right above its peak once the room is free.
  func testLabelsKeepTheirPlaces() {
    let bounds = CGRect(x: 0, y: 0, width: 600, height: 300)
    let size = CGSize(width: 60, height: 40)
    let tops = [CGPoint(x: 200, y: 200), CGPoint(x: 240, y: 205), CGPoint(x: 400, y: 120)]
    let first = PeakLabels.place([size, size, size], at: tops, within: bounds, gap: 4)
    let again = PeakLabels.place(
      [size, size, size], at: tops, within: bounds, gap: 4, previous: first.map(\.rect))
    XCTAssertEqual(again, first, "nothing changed, nothing moves")
    let more = tops + [CGPoint(x: 520, y: 180)]
    let next = PeakLabels.place(
      Array(repeating: size, count: 4), at: more, within: bounds, gap: 4, previous: first.map(\.rect) + [nil])
    XCTAssertEqual(Array(next.prefix(3)), first, "a new peak elsewhere moves no label")
    // The older peak gone: the one that went higher comes back down, right above its own.
    let alone = PeakLabels.place([size], at: [tops[1]], within: bounds, gap: 4, previous: [first[1].rect])
    XCTAssertFalse(alone[0].away)
    XCTAssertEqual(alone[0].rect.maxY, tops[1].y - 4)
  }

  /// What's wrong with a layout: a label outside the graph or over a peak's top, labels over each other, an arrow
  /// behind a label or across another, an arrow that doesn't start at the middle of a side.
  static func faults(_ places: [PeakLabels.Place], _ tops: [CGPoint], within bounds: CGRect) -> [String] {
    var faults: [String] = []
    for (i, a) in places.enumerated() {
      if !bounds.contains(a.rect) { faults.append("\(i): outside") }
      for (k, top) in tops.enumerated() where a.rect.contains(top) { faults.append("\(i): over \(k)'s top") }
      if let start = a.arrowStart {
        let r = a.rect
        let middles = [
          CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY),
          CGPoint(x: r.maxX, y: r.midY),
        ]
        if !middles.contains(where: { hypot($0.x - start.x, $0.y - start.y) < 0.01 }) {
          faults.append("\(i): arrow not from a middle")
        }
        // Square enough to the side it leaves: within 50° of straight out.
        let normals = [CGVector(dx: 0, dy: -1), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0), CGVector(dx: 1, dy: 0)]
        if let k = middles.firstIndex(where: { hypot($0.x - start.x, $0.y - start.y) < 0.01 }) {
          let (dx, dy) = (tops[i].x - start.x, tops[i].y - start.y)
          let along = (dx * normals[k].dx + dy * normals[k].dy) / max(hypot(dx, dy), 1e-9)
          if acos(Double(min(along, 1))) > 50.5 * Double.pi / 180 { faults.append("\(i): arrow leans too far") }
        }
      }
      for (j, b) in places.enumerated() where j > i {
        if a.rect.intersects(b.rect) { faults.append("\(i)/\(j): labels overlap") }
        if let s = a.arrowStart, PeakLabels.crosses(s, tops[i], b.rect) { faults.append("\(i)'s arrow behind \(j)") }
        if let s = b.arrowStart, PeakLabels.crosses(s, tops[j], a.rect) { faults.append("\(j)'s arrow behind \(i)") }
        if let s = a.arrowStart, let u = b.arrowStart, PeakLabels.intersects(s, tops[i], u, tops[j]) {
          faults.append("\(i)/\(j): arrows cross")
        }
      }
    }
    return faults
  }

  /// A GIF whose hold goes on from the window's starts with its labels where the window had them (`LabelPlaces`, in
  /// the screen's pixels, whatever either's scale), whole, not laid out afresh; a hold of its own finds none of them.
  func testAGIFStartsWithTheWindowsLabels() throws {
    var state = try held([(screen(peaks: [(100, 120), (300, 150), (420, 100)]), 0)])
    for i in state.peaks.indices { state.peaks[i].time = start.addingTimeInterval(Double(i)) }
    let window = PeakPicture(width: 960, height: 640, scale: 2, look: PeakLook(readouts: .labels), locale: us, timeZone: utc)
    let memory = LabelMemory()
    _ = window.labelLayout(state, memory: memory)
    let noted = try XCTUnwrap(memory.places(scale: 2, at: start))
    let gif = PeakPicture(width: 1440, height: 960, scale: 3, look: PeakLook(readouts: .labels), locale: us, timeZone: utc)
    let seeded = LabelMemory()
    seeded.seed(noted, scale: 3)
    let previous = seeded.previous(for: state)
    for (k, peak) in state.peaks.enumerated() {
      let box = try XCTUnwrap(noted.boxes[peak.number])
      let was = try XCTUnwrap(previous[k])
      XCTAssertEqual(was.midX, box.midX * 3, accuracy: 0.01)
      XCTAssertEqual(was.midY, box.midY * 3, accuracy: 0.01)
    }
    XCTAssertEqual(seeded.previousForms(for: state), [.full, .full, .full])
    // Laid out from there, each where the window had it: the same spots, at the GIF's scale.
    let placed = gif.labelLayout(state, memory: seeded).places
    for (k, peak) in state.peaks.enumerated() {
      let box = try XCTUnwrap(noted.boxes[peak.number])
      XCTAssertEqual(placed[k].rect.midX, box.midX * 3, accuracy: 3, "label \(k)")
    }
    var other = state
    other.since = start.addingTimeInterval(60)
    XCTAssertEqual(seeded.previous(for: other), [nil, nil, nil], "another hold: laid out afresh")
  }

  /// Drawn into a picture, the hold is its line, tags and box (or labels), in its colour, black and white, and the
  /// words' few shades: a GIF keeps them all.
  func testThePictureHasFewColours() throws {
    var state = try held([(screen(peaks: [(100, 120), (300, 150), (420, 100)]), 0)])
    for i in state.peaks.indices { state.peaks[i].time = start.addingTimeInterval(Double(i)) }
    for listed in [true, false] {
      let picture = PeakPicture(
        width: 960, height: 640, scale: 2, look: PeakLook(readouts: listed ? .box : .labels), locale: us, timeZone: utc)
      let pixels = picture.pixels(for: state)
      let colours = Set(pixels.filter { $0 != 0 })
      XCTAssertTrue(colours.contains(Self.cyan))
      XCTAssertTrue(colours.contains(PeakPicture.white), "words")
      XCTAssertLessThanOrEqual(colours.count, 24, "listed \(listed)")
      // Each peak's tag (listed) or label (not) right above it, nothing at its right.
      for peak in state.peaks where peak.column < 400 {
        let (x, y) = (peak.column * 2 + 1, peak.row * 2 + 1)
        XCTAssertTrue((y - 30..<y - 6).contains { pixels[$0 * 960 + x] != 0 }, "listed \(listed), peak \(peak.number)")
        XCTAssertFalse((x + 8..<x + 40).contains { pixels[y * 960 + $0] != 0 }, "listed \(listed), \(peak.number)")
      }
      if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] {
        var still = GIF.still(
          screen(peaks: [(100, 120), (300, 150), (420, 100)]), caption: Caption(clock: start),
          options: GIFOptions(
            scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: listed ? .box : .labels)),
          peaks: state)
        still = Snapshot(width: still.width, height: still.height, pixels: still.pixels)
        let url = URL(fileURLWithPath: folder).appendingPathComponent("peaks-\(listed ? "listed" : "labels").png")
        let destination = try XCTUnwrap(
          CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(still.image()), nil)
        CGImageDestinationFinalize(destination)
      }
    }
  }

  /// With the peaks listed (a box, or the list beside the screen), each number's tag goes where a label would: right
  /// above its peak and centred on it where there's room, no arrow. Crowded, the tags keep the labels' rules; a peak at
  /// the graph's top, with no room above it, has its tag by it, inside the graph and off every top.
  func testNumberTagsGoRightAboveTheirPeaks() throws {
    var state = try held([(screen(peaks: [(100, 120), (250, 150), (400, 100)]), 0)])
    for i in state.peaks.indices { state.peaks[i].time = start.addingTimeInterval(Double(i)) }
    for readouts in [PeakLook.Readouts.box, .numbers] {
      let picture = PeakPicture(
        width: 960, height: 640, scale: 2, look: PeakLook(readouts: readouts), locale: us, timeZone: utc)
      let layout = picture.tagLayout(state)
      XCTAssertEqual(layout.numbers.sorted(), ["1", "2", "3"])
      for (place, top) in zip(layout.places, layout.tops) {
        XCTAssertNil(place.arrowStart, "\(readouts)")
        XCTAssertEqual(place.rect.midX, top.x, accuracy: 1, "centred on its peak")
        XCTAssertEqual(
          place.rect.maxY, top.y - CGFloat(2 * PeakLabels.tagGap), accuracy: 1, "right above it, a tag's gap between")
      }
    }

    let picture = PeakPicture(
      width: 960, height: 640, scale: 2, look: PeakLook(readouts: .box), locale: us, timeZone: utc)
    func graph(_ state: PeakHold.State) -> CGRect {
      CGRect(
        x: state.graph.left * 2, y: state.graph.top * 2, width: (state.graph.right - state.graph.left) * 2,
        height: (state.graph.bottom - state.graph.top) * 2)
    }
    // A crowd: five peaks 4 columns apart.
    var crowd = try held([(screen(peaks: [(200, 120), (204, 118), (208, 122), (212, 116), (216, 121)]), 0)])
    XCTAssertGreaterThanOrEqual(crowd.peaks.count, 4, "a crowd")
    for i in crowd.peaks.indices { crowd.peaks[i].time = start.addingTimeInterval(Double(i)) }
    let crowded = picture.tagLayout(crowd)
    XCTAssertEqual(Self.faults(crowded.places, crowded.tops, within: graph(crowd)), [])
    XCTAssertTrue(crowded.places.contains { $0.arrowStart != nil }, "some moved, with arrows")

    // A peak at the graph's top.
    var high = try held([(screen(peaks: [(150, 1), (300, 120)]), 0)])
    for i in high.peaks.indices { high.peaks[i].time = start.addingTimeInterval(Double(i)) }
    let edge = picture.tagLayout(high)
    XCTAssertEqual(Self.faults(edge.places, edge.tops, within: graph(high)), [])
    let top = try XCTUnwrap(high.peaks.firstIndex { $0.column == 150 })
    let place = edge.places[top]
    XCTAssertGreaterThanOrEqual(place.rect.minY, 0, "inside the graph")
    XCTAssertFalse(place.rect.maxY <= edge.tops[top].y - CGFloat(2 * PeakLabels.tagGap), "not above: no room")
    let reach = place.arrowStart.map { hypot($0.x - edge.tops[top].x, $0.y - edge.tops[top].y) }
      ?? hypot(place.rect.midX - edge.tops[top].x, place.rect.midY - edge.tops[top].y)
    XCTAssertLessThan(reach, 120, "by its own peak, not across the graph")
    if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] {
      for (name, scene, state) in [
        ("tags-apart", screen(peaks: [(100, 120), (250, 150), (400, 100)]), state),
        ("tags-crowd", screen(peaks: [(200, 120), (204, 118), (208, 122), (212, 116), (216, 121)]), crowd),
        ("tags-top-edge", screen(peaks: [(150, 1), (300, 120)]), high),
      ] {
        var still = GIF.still(
          scene, caption: Caption(clock: start),
          options: GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .box)),
          peaks: state)
        still = Snapshot(width: still.width, height: still.height, pixels: still.pixels)
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
        let destination = try XCTUnwrap(
          CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(still.image()), nil)
        CGImageDestinationFinalize(destination)
      }
    }
  }

  /// However peaks crowd: no label over another or outside the graph, no arrow behind a label or across another,
  /// each from the middle of a side and long enough to see.
  func testCrowdsHaveNoCrossings() throws {
    try onlyOnDemand("labels")
    var seed: UInt64 = 0x2545_F491_4F6C_DD1D
    func random(_ range: ClosedRange<CGFloat>) -> CGFloat {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return range.lowerBound + CGFloat(seed >> 11) / CGFloat(1 << 53) * (range.upperBound - range.lowerBound)
    }
    let bounds = CGRect(x: 60, y: 0, width: 600, height: 360)
    let size = CGSize(width: 76, height: 44)
    var moved = 0
    for _ in 0..<120 {
      let count = 6 + Int(random(0...4))
      let tops = (0..<count).map { _ in CGPoint(x: random(70...650), y: random(60...320)) }
      let places = PeakLabels.place(Array(repeating: size, count: count), at: tops, within: bounds, gap: 8)
      XCTAssertEqual(Self.faults(places, tops, within: bounds), [], "\(tops)")
      for (place, top) in zip(places, tops) {
        guard let start = place.arrowStart else { continue }
        moved += 1
        XCTAssertGreaterThanOrEqual(hypot(top.x - start.x, top.y - start.y), 5 * 8, "an arrow long enough to see")
      }
    }
    XCTAssertGreaterThan(moved, 20, "crowds enough to move labels")
  }

  /// A low peak by the graph's left edge, tall ones around it: its label right by it (over the tall ones' lines), not
  /// across the graph.
  func testALowPeakByTheEdgeAmongTallOnes() throws {
    let scene = screen(peaks: [(40, 150), (60, 40), (90, 46), (130, 43), (200, 40)])
    var state = try held([(scene, 0)])
    XCTAssertEqual(state.peaks.count, 5)
    // The low one by the edge came in last.
    for i in state.peaks.indices {
      state.peaks[i].time = start.addingTimeInterval(state.peaks[i].column == 40 ? 10 : Double(i))
    }
    let size = CGSize(width: 76, height: 44)
    let tops = state.peaks.map { CGPoint(x: CGFloat($0.column * 2 + 1), y: CGFloat($0.row * 2 + 1)) }
    let places = PeakLabels.place(
      Array(repeating: size, count: tops.count), at: tops,
      order: state.peaks.indices.sorted { state.peaks[$0].time! < state.peaks[$1].time! },
      within: CGRect(x: 60, y: 0, width: 900, height: 480), gap: 8)
    let low = try XCTUnwrap(state.peaks.firstIndex { $0.column == 40 })
    let from = places[low].arrowStart ?? CGPoint(x: places[low].rect.midX, y: places[low].rect.maxY)
    XCTAssertLessThan(hypot(tops[low].x - from.x, tops[low].y - from.y), 2 * size.height, "by its peak")
    if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] {
      let still = GIF.still(
        scene, caption: Caption(clock: start),
        options: GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels)),
        peaks: state)
      let url = URL(fileURLWithPath: folder).appendingPathComponent("peaks-edge.png")
      let destination = try XCTUnwrap(
        CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
      CGImageDestinationAddImage(destination, try XCTUnwrap(still.image()), nil)
      CGImageDestinationFinalize(destination)
    }
  }

  /// Three peaks a few columns apart, labeled beside them: the newer ones' labels close by, clear of each other.
  func testCrowdedPeaksLabelsInAPicture() throws {
    let crowd = screen(peaks: [(200, 110), (206, 120), (212, 105), (360, 140)])
    var state = try held([(crowd, 0)])
    for i in state.peaks.indices { state.peaks[i].time = start.addingTimeInterval(Double(i)) }
    let still = GIF.still(
      crowd, caption: Caption(clock: start),
      options: GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels)),
      peaks: state)
    let cyan = still.pixels.filter { $0 == Self.cyan }.count
    XCTAssertGreaterThan(cyan, 200)
    if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] {
      let url = URL(fileURLWithPath: folder).appendingPathComponent("peaks-crowded.png")
      let destination = try XCTUnwrap(
        CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
      CGImageDestinationAddImage(destination, try XCTUnwrap(still.image()), nil)
      CGImageDestinationFinalize(destination)
    }
  }

  /// Bursts at the graph's top, side by side: in a GIF, as in the window, every label stays inside the graph, beside
  /// or below its peak, none above the picture.
  func testBurstsAtTheGraphsTopKeepTheirLabelsInside() throws {
    var state = try held([(screen(peaks: [(200, 3), (212, 5), (224, 2), (360, 140)]), 0)])
    XCTAssertGreaterThanOrEqual(state.peaks.count, 3)
    for i in state.peaks.indices { state.peaks[i].time = start.addingTimeInterval(Double(i)) }
    let picture = PeakPicture(
      width: 960, height: 640, scale: 2, look: PeakLook(readouts: .labels), locale: us, timeZone: utc)
    let graph = CGRect(
      x: state.graph.left * 2, y: state.graph.top * 2, width: (state.graph.right - state.graph.left) * 2,
      height: (state.graph.bottom - state.graph.top) * 2)
    let layout = picture.labelLayout(state)
    for place in layout.places { XCTAssertTrue(graph.contains(place.rect), "\(place.rect) inside \(graph)") }
    XCTAssertEqual(Self.faults(layout.places, layout.tops, within: graph), [])
  }

  /// A screen whose trace is wide humps, as a reader's bursts make: each hump's top, half its width, from the floor.
  func humps(_ humps: [(column: Int, row: Int, half: Int)], floor: Int = 200) -> Snapshot {
    var screen = screen(peaks: [])
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for x in 31..<480 {
      var row = floor
      for hump in humps where abs(x - hump.column) <= hump.half {
        let fraction = Double(x - hump.column) / Double(hump.half)
        row = min(row, hump.row + Int(fraction * fraction * Double(floor - hump.row)))
      }
      screen.pixels[row * 480 + x] = yellow
    }
    return screen
  }

  /// Nine humps side by side, their tops near one level, as in a busy band: every label close to its peak (beside it,
  /// or a short arrow away), none level and long.
  func testLabelsStayCloseInABusyBand() throws {
    let scene = humps([
      (50, 40, 14), (78, 38, 12), (108, 42, 13), (140, 39, 12), (172, 44, 14), (206, 40, 12), (236, 47, 13),
      (268, 40, 12), (300, 43, 14),
    ])
    let hold = PeakHold()
    hold.peakCount = 9
    hold.add(scene, at: start)
    var state = try XCTUnwrap(hold.state)
    state.scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000)
    state.peaks = PeakHold.peaks(in: state, count: 9).enumerated().map { i, peak in
      var peak = peak
      peak.number = i + 1
      peak.time = start.addingTimeInterval(Double((i * 7) % 9))
      return peak
    }
    XCTAssertGreaterThanOrEqual(state.peaks.count, 8)
    let size = CGSize(width: 76, height: 44)
    let places = PeakLabels.place(
      Array(repeating: size, count: state.peaks.count),
      at: state.peaks.map { CGPoint(x: CGFloat($0.column * 2 + 1), y: CGFloat($0.row * 2 + 1)) },
      order: state.peaks.indices.sorted { state.peaks[$0].time! < state.peaks[$1].time! },
      within: CGRect(x: 60, y: 0, width: 900, height: 480), gap: 8)
    for (place, peak) in zip(places, state.peaks) {
      guard let from = place.arrowStart else { continue }
      let top = CGPoint(x: CGFloat(peak.column * 2 + 1), y: CGFloat(peak.row * 2 + 1))
      XCTAssertLessThan(hypot(top.x - from.x, top.y - from.y), 5 * size.height, "peak \(peak.number): close")
    }
    if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] {
      let still = GIF.still(
        scene, caption: Caption(clock: start),
        options: GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels)),
        peaks: state)
      let url = URL(fileURLWithPath: folder).appendingPathComponent("peaks-busy.png")
      let destination = try XCTUnwrap(
        CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
      CGImageDestinationAddImage(destination, try XCTUnwrap(still.image()), nil)
      CGImageDestinationFinalize(destination)
    }
  }

  /// A GIF draws the hold where it was on, over the screen, only with `peaks` set; a clip without it has none.
  func testGIFsDrawThePeakHoldWhereItWasOn() throws {
    let state = try held([(screen(peaks: [(100, 120), (300, 150)]), 0)])
    let still = screen(peaks: [(100, 120), (300, 150)])
    let frames = [RecordedFrame(still, at: start)]
    let moments = [PeakMoment(time: start, state: nil), PeakMoment(time: start.addingTimeInterval(1), state: state)]
    let clip = try XCTUnwrap(
      Clip(frames: frames, from: start, to: start.addingTimeInterval(2), peaks: moments))
    XCTAssertTrue(clip.hasPeaks)
    XCTAssertNil(clip.peaks(at: start.addingTimeInterval(0.5)))
    XCTAssertEqual(clip.peaks(at: start.addingTimeInterval(1.5)), state)
    func cyan(_ options: GIFOptions) throws -> [Int] {
      let gif = try DecodedGIF(try XCTUnwrap(GIF.make(clip, options: options)).data)
      return gif.images.map { image in image.canvas.filter { $0 == GIFTests.rgb(Self.cyan) }.count }
    }
    let drawn = try cyan(GIFOptions(showsDate: false, showsTime: false, peaks: PeakLook()))
    XCTAssertEqual(drawn.first, 0, "off at first")
    XCTAssertGreaterThan(drawn.last ?? 0, 100, "on from a second in")
    XCTAssertEqual(try cyan(GIFOptions(showsDate: false, showsTime: false)).max(), 0, "not asked for")
  }

  static let span900 = GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000)

  /// A moment of a recording: a screen at its seconds from `start`, its labels read by then (nil: not yet); the screen
  /// again, unchanged (held, but no frame kept: like the one before); Clear Peaks pressed (or the hold turned off); a
  /// screen while the hold was off; another period chosen (nil: until cleared).
  enum Moment {
    case frame(Snapshot, TimeInterval, read: GraphScale? = PeakPictureTests.span900)
    case same(TimeInterval)
    case cleared(TimeInterval)
    case unheld(Snapshot, TimeInterval)
    case period(TimeInterval?, TimeInterval)
  }

  /// A recording's hold, as the live hold made it: each screen into a hold told the labels as read by then, its
  /// changes kept with the frames.
  func recorded(_ moments: [Moment], end: TimeInterval) throws -> Clip {
    let hold = PeakHold(readsLabels: false)
    var peaks: [PeakMoment] = []
    var frames: [RecordedFrame] = []
    for moment in moments {
      switch moment {
      case .frame(let screen, let seconds, let read):
        let time = start.addingTimeInterval(seconds)
        if let read { hold.know(read, for: screen) }
        hold.add(screen, at: time)
        peaks.append(PeakMoment(time: time, state: hold.state))
        frames.append(RecordedFrame(screen, at: time))
      case .same(let seconds):
        let time = start.addingTimeInterval(seconds)
        let screen = try XCTUnwrap(frames.last?.snapshot())
        hold.add(screen, at: time)
        peaks.append(PeakMoment(time: time, state: hold.state))
      case .cleared(let seconds):
        hold.reset()
        peaks.append(PeakMoment(time: start.addingTimeInterval(seconds), state: nil))
      case .unheld(let screen, let seconds):
        frames.append(RecordedFrame(screen, at: start.addingTimeInterval(seconds)))
      case .period(let window, let seconds):
        hold.window = window  // as the window's hold: what's held is kept, by the new period
        peaks.append(PeakMoment(time: start.addingTimeInterval(seconds), state: hold.state))
      }
    }
    return try XCTUnwrap(Clip(frames: frames, from: start, to: start.addingTimeInterval(end), peaks: peaks))
  }

  func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

  func columns(_ state: PeakHold.State?) -> Set<Int> { Set((state?.peaks ?? []).map(\.column)) }

  /// The labels under the graph changed (another span, or the same read anew): the screen's own pixels stand for them.
  func relabeled(_ screen: Snapshot) -> Snapshot {
    var screen = screen
    for x in 50..<60 { screen.pixels[315 * 480 + x] = Snapshot.pixel(r: 255, g: 255, b: 255) }
    return screen
  }

  /// New peak capture: from the GIF's start the hold begins empty and catches what comes after, the peaks from before
  /// it gone; their frequencies and levels from the labels the recording's hold read.
  func testANewPeakCaptureStartsEmptyAtTheGIFsStart() throws {
    let clip = try recorded(
      [
        .frame(screen(peaks: [(100, 120), (300, 150)]), 0), .frame(screen(peaks: [(200, 100)]), 5),
        .frame(screen(peaks: [(200, 100), (400, 130)]), 10),
      ], end: 15)
    XCTAssertEqual(columns(clip.peaks(at: at(6))), [100, 200, 300], "as recorded: from before")
    let fresh = clip.peaksReplayed(window: nil, from: at(5), fresh: true, count: 5)
    XCTAssertNil(fresh.peaks(at: at(4)), "none before the GIF's start")
    XCTAssertEqual(columns(fresh.peaks(at: at(6))), [200])
    let later = try XCTUnwrap(fresh.peaks(at: at(11)))
    XCTAssertEqual(columns(later), [200, 400])
    XCTAssertTrue(later.peaks.allSatisfy { $0.frequency != nil && $0.level != nil }, "the labels as read")
    XCTAssertTrue(later.peaks.allSatisfy { ($0.time ?? .distantPast) >= at(5) })
  }

  /// Clear Peaks pressed during the GIF: its hold starts over there as the window's did, none until the next sweep.
  /// A GIF starting where the hold had just been cleared has none until then either.
  func testClearPeaksStartsTheGIFsHoldOver() throws {
    let clip = try recorded(
      [
        .frame(screen(peaks: [(100, 120)]), 0), .frame(screen(peaks: [(200, 100)]), 5), .cleared(8),
        .frame(screen(peaks: [(300, 110)]), 10), .frame(screen(peaks: [(400, 130)]), 15),
      ], end: 20)
    let fresh = clip.peaksReplayed(window: nil, from: at(5), fresh: true, count: 5)
    XCTAssertEqual(columns(clip.peaks(at: at(6))), [100, 200])
    XCTAssertEqual(columns(fresh.peaks(at: at(6))), [200], "afresh from the GIF's start")
    XCTAssertNil(fresh.peaks(at: at(9)), "cleared")
    XCTAssertEqual(fresh.peaks(at: at(11)), clip.peaks(at: at(11)))
    XCTAssertEqual(fresh.peaks(at: at(16)), clip.peaks(at: at(16)))
    XCTAssertEqual(columns(fresh.peaks(at: at(16))), [300, 400])
    let carried = clip.peaksReplayed(window: nil, fresh: false, count: 5)
    XCTAssertEqual(columns(carried.peaks(at: at(6))), [100, 200], "carried on from the recording")
    XCTAssertNil(carried.peaks(at: at(9)), "cleared")
    XCTAssertEqual(columns(carried.peaks(at: at(16))), [300, 400])
    let late = clip.peaksReplayed(window: nil, from: at(9), fresh: true, count: 5)
    XCTAssertNil(late.peaks(at: at(9.5)))
    XCTAssertEqual(late.peaks(at: at(11)), clip.peaks(at: at(11)))
  }

  /// Clear Peaks with the screen unchanged after it (an analyzer paused, a picture fed again the same): no frame came,
  /// but the hold started over all the same, and held the screen again from its next sweep, not only from the next
  /// frame. Cleared between frames, and after the last.
  func testClearPeaksWithTheScreenUnchanged() throws {
    let clip = try recorded(
      [
        .frame(screen(peaks: [(100, 120)]), 0), .frame(screen(peaks: [(200, 100)]), 2), .cleared(3), .same(4),
        .frame(screen(peaks: [(300, 110)]), 8), .cleared(9), .same(10),
      ], end: 12)
    let carried = clip.peaksReplayed(window: nil, fresh: false, count: 5)
    let fresh = clip.peaksReplayed(window: nil, from: at(1), fresh: true, count: 5)
    for (replayed, what) in [(carried, "carried"), (fresh, "fresh")] {
      XCTAssertEqual(columns(replayed.peaks(at: at(2.5))), [100, 200], what)
      XCTAssertNil(replayed.peaks(at: at(3.5)), "cleared, \(what)")
      XCTAssertEqual(columns(replayed.peaks(at: at(5))), [200], "held again from the next sweep, \(what)")
      XCTAssertEqual(columns(replayed.peaks(at: at(8.5))), [200, 300], what)
      XCTAssertNil(replayed.peaks(at: at(9.5)), "cleared after the last frame, \(what)")
      XCTAssertEqual(columns(replayed.peaks(at: at(11))), [300], "and held again, \(what)")
    }
    for seconds in [5.0, 8.5, 11] {
      XCTAssertEqual(carried.peaks(at: at(seconds)), clip.peaks(at: at(seconds)), "as the recording's hold, at \(seconds) s")
    }
  }

  /// Another period chosen while recording (the window's hold keeps what it held, by the new period): the GIF holds
  /// for one period all through; the period it's given.
  func testAGIFHoldsForOnePeriod() throws {
    let clip = try recorded(
      [
        .period(5, 0), .frame(screen(peaks: [(100, 120)]), 0), .frame(screen(peaks: [(200, 100)]), 2),
        .period(60, 4), .frame(screen(peaks: [(300, 110)]), 5), .frame(screen(peaks: [(300, 110)]), 10),
      ], end: 12)
    XCTAssertEqual(columns(clip.peaks(at: at(6))), [100, 200, 300], "the window's hold kept what it held, for the longer period")
    XCTAssertEqual(clip.lastHoldSeconds, 60)
    let minute = clip.peaksReplayed(window: 60, fresh: false, count: 5)
    XCTAssertEqual(columns(minute.peaks(at: at(6))), [100, 200, 300], "a minute all through: nothing let go")
    XCTAssertEqual(minute.peaks(at: at(11))?.window, 60)
    let short = clip.peaksReplayed(window: 5, fresh: false, count: 5)
    XCTAssertEqual(columns(short.peaks(at: at(6))), [200, 300], "5 seconds all through: the first let go")
    XCTAssertEqual(columns(short.peaks(at: at(11))), [300])
  }

  /// The hold turned off while recording: the GIF has none while it was off, and starts over when it's on again.
  func testAGIFHasNoHoldWhereItWasOff() throws {
    let clip = try recorded(
      [
        .frame(screen(peaks: [(100, 120)]), 0), .cleared(3), .unheld(screen(peaks: [(200, 100)]), 4),
        .unheld(screen(peaks: [(200, 100)]), 6), .frame(screen(peaks: [(300, 110)]), 8),
      ], end: 10)
    let replayed = clip.peaksReplayed(window: 60, fresh: false, count: 5)
    XCTAssertEqual(columns(replayed.peaks(at: at(1))), [100])
    XCTAssertNil(replayed.peaks(at: at(5)), "off")
    XCTAssertEqual(columns(replayed.peaks(at: at(9))), [300], "on again, started over")
  }

  /// Carried on from the recording: what its hold held before its first frame lasts as long as the period the GIF
  /// is given lets it.
  func testTheGIFsHoldCarriesWhatWasHeldBefore() throws {
    var before = try held([(screen(peaks: [(100, 120)]), -30)])
    before.window = 60
    let frames = [
      RecordedFrame(screen(peaks: [(300, 150)]), at: start), RecordedFrame(screen(peaks: [(300, 150)]), at: at(5)),
    ]
    let clip = try XCTUnwrap(
      Clip(frames: frames, from: start, to: at(8), peaks: [PeakMoment(time: start, state: before)]))
    XCTAssertEqual(columns(clip.peaksReplayed(window: 60, fresh: false, count: 5).peaks(at: at(6))), [100, 300])
    XCTAssertEqual(columns(clip.peaksReplayed(window: 20, fresh: false, count: 5).peaks(at: at(6))), [300])
    XCTAssertEqual(columns(clip.peaksReplayed(window: 60, fresh: true, count: 5).peaks(at: at(6))), [300])
  }

  /// Another span chosen during the GIF: the hold starts over on it with its own frequencies, known from its first
  /// frame though the recording read its labels a moment later, never the other span's, nor its levels held.
  func testANewPeakCaptureFollowsAnotherSpan() throws {
    let band = GraphScale(level0: 10, perRow: -10.0 / 24, start: 2_400_000_000, stop: 2_483_500_000)
    let clip = try recorded(
      [
        .frame(screen(peaks: [(100, 120)]), 0), .frame(screen(peaks: [(200, 100)]), 5),
        .frame(relabeled(screen(peaks: [(300, 110)])), 10, read: nil),
        .frame(relabeled(screen(peaks: [(300, 110)])), 12, read: band),
        .frame(relabeled(screen(peaks: [(400, 130)])), 15, read: band),
      ], end: 20)
    XCTAssertNil(clip.peaks(at: at(11))?.scale, "the recording hadn't read the new labels yet")
    let fresh = clip.peaksReplayed(window: nil, from: at(5), fresh: true, count: 5)
    let first = try XCTUnwrap(fresh.peaks(at: at(11)))
    XCTAssertEqual(columns(first), [300], "nothing held from the other span")
    XCTAssertEqual(first.scale, band)
    let later = try XCTUnwrap(fresh.peaks(at: at(16)))
    XCTAssertEqual(columns(later), [300, 400])
    XCTAssertTrue(later.peaks.allSatisfy { ($0.frequency ?? 0) > 2_400_000_000 }, "the new span's frequencies")
  }

  /// Labels that changed with the span the same (read again by the recording's hold, and back): every frame keeps its
  /// frequencies and levels, as the recording had them, the new labels' from their first frame.
  func testANewPeakCaptureKeepsEachScreensLabels() throws {
    let clip = try recorded(
      [
        .frame(screen(peaks: [(100, 120)]), 0), .frame(relabeled(screen(peaks: [(200, 100)])), 5, read: nil),
        .frame(relabeled(screen(peaks: [(200, 100)])), 7), .frame(screen(peaks: [(300, 110)]), 9),
        .frame(relabeled(screen(peaks: [(300, 110)])), 11),
      ], end: 15)
    XCTAssertNil(clip.peaks(at: at(6))?.scale, "the recording reading the new labels")
    let fresh = clip.peaksReplayed(window: nil, from: at(0), fresh: true, count: 5)
    for seconds in [1.0, 6, 8, 10, 12] {
      let state = try XCTUnwrap(fresh.peaks(at: at(seconds)), "at \(seconds) s")
      XCTAssertEqual(state.scale, Self.span900, "at \(seconds) s")
      XCTAssertFalse(state.peaks.isEmpty, "at \(seconds) s")
      XCTAssertTrue(state.peaks.allSatisfy { $0.frequency != nil && $0.level != nil }, "at \(seconds) s")
    }
  }

  /// A replay is quick: under a millisecond a frame built for the app (four minutes of sweeps, two a second, in 0.3 s),
  /// some 70 here in a debug build.
  func testANewPeakCaptureIsQuick() throws {
    try onlyOnDemand("labels")
    // In steps: an older compiler can't type-check it all at once in reasonable time.
    var screens: [Moment] = []
    for k in 0..<60 {
      let column: Int = 100 + (k * 7) % 300
      let row: Int = 100 + (k * 13) % 80
      let peaks: [(column: Int, row: Int)] = [(column, row), (380, 140)]
      screens.append(.frame(screen(peaks: peaks), Double(k) * 0.5))
    }
    let clip = try recorded(screens, end: 30)
    let began = Date()
    let fresh = clip.peaksReplayed(window: nil, from: at(5), fresh: true, count: 5)
    let took = Date().timeIntervalSince(began) / 50
    print(String(format: "New peak capture: %.1f ms a frame", took * 1000))
    XCTAssertTrue(fresh.hasPeaks)
    // On GitHub's shared runner, whose speed varies (once 2.5 times slower than its usual), a looser bound: still well
    // short of what a replay gone wrong would take.
    let shared = ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    XCTAssertLessThan(took, shared ? 1.0 : 0.25)
  }

  /// A GIF's labels are laid out with the most room above the picture the window's labels took in the part it covers
  /// (`LabelRoom`), and the GIF is as tall as the most of it they use, black there; none taken, the picture's own height.
  /// Made in memory or written to a file, the same GIF. A screenshot's room is the window's at that moment.
  func testAGIFIsAsTallAsTheRoomItsLabelsUse() throws {
    try onlyOnDemand("gif-room")
    // Peaks near the top: room above them is what the labels want.
    let state = try held([(screen(peaks: [(100, 6), (300, 8), (420, 5)]), 0)])
    let recorder = FrameRecorder()
    recorder.notePeaks(state, at: start)
    let id = recorder.begin(at: start)
    recorder.add(screen(peaks: [(100, 6), (300, 8), (420, 5)]), at: start)
    recorder.add(screen(peaks: [(100, 6), (300, 8), (420, 5)]), at: start.addingTimeInterval(1))
    var clip = try XCTUnwrap(recorder.end(id, at: start.addingTimeInterval(2)))
    XCTAssertTrue(clip.hasPeaks)
    let options = GIFOptions(scale: 2, peaks: PeakLook(readouts: .labels), locale: us, timeZone: utc)
    let plain = try XCTUnwrap(GIF.make(clip, options: options))
    clip.labelPlaces = [
      LabelPlaces(
        time: start, since: state.since, graph: state.graph,
        boxes: [1: CGRect(x: 80, y: -25, width: 40, height: 24)], columns: [1: 100])
    ]
    XCTAssertEqual(clip.labelRoom(), 25)
    let roomy = try XCTUnwrap(GIF.make(clip, options: options))
    let used = roomy.height - plain.height
    XCTAssertGreaterThan(used, 0)
    XCTAssertLessThanOrEqual(used, 50, "25 of the screen's pixels at twice its size")
    XCTAssertEqual(roomy.labelRoom * 2, used)
    XCTAssertEqual(roomy.layoutRoom, 25)
    XCTAssertEqual(roomy.width, plain.width)
    let source = try XCTUnwrap(CGImageSourceCreateWithData(roomy.data as CFData, nil))
    let pictures = (0..<CGImageSourceGetCount(source)).compactMap {
      CGImageSourceCreateImageAtIndex(source, $0, nil).flatMap { Snapshot($0) }
    }
    XCTAssertEqual(pictures.count, roomy.images)
    XCTAssertTrue(
      pictures.contains { $0.pixels.prefix(2 * $0.width).contains { $0 != PeakPicture.black } },
      "a label at the top in one of them")
    // With the window's label higher than any of the GIF's goes, every picture is the same: the room it left unused
    // isn't there.
    var higher = clip
    higher.labelPlaces = [
      LabelPlaces(
        time: start, since: state.since, graph: state.graph,
        boxes: [99: CGRect(x: 80, y: -55, width: 40, height: 24)], columns: [99: 100])
    ]
    XCTAssertEqual(higher.labelRoom(), 55)
    let trimmed = try XCTUnwrap(GIF.make(higher, options: options))
    XCTAssertLessThan(trimmed.height - plain.height, 110)
    // Written as it's made, its images moved up in the file: the same bytes.
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("room-\(UUID().uuidString).gif")
    defer { try? FileManager.default.removeItem(at: file) }
    let written = try XCTUnwrap(try GIF.write(higher, options: options, to: file))
    XCTAssertEqual(try Data(contentsOf: file), trimmed.data)
    XCTAssertEqual(written.height, trimmed.height)
    XCTAssertEqual(written.bytes, trimmed.data.count)
    // The same in a still, as a screenshot or the editor's preview draws it, with labels in the room above.
    let still = GIF.still(
      screen(peaks: [(100, 6), (300, 8), (420, 5)]), caption: Caption(clock: start), options: options, peaks: state,
      above: 25)
    let flat = GIF.still(
      screen(peaks: [(100, 6), (300, 8), (420, 5)]), caption: Caption(clock: start), options: options, peaks: state)
    XCTAssertEqual(still.height - flat.height, 50)
    let band = still.pixels.prefix(50 * still.width)
    XCTAssertTrue(band.contains { $0 != PeakPicture.black }, "labels drawn in the room above")
    // Allow label overflow off: the screen's height, its labels on it.
    var within = options
    within.labelsAbove = false
    XCTAssertEqual(try XCTUnwrap(GIF.make(clip, options: within)).height, plain.height)
    let kept = GIF.still(
      screen(peaks: [(100, 6), (300, 8), (420, 5)]), caption: Caption(clock: start), options: within, peaks: state,
      above: 25)
    XCTAssertEqual(kept.height, flat.height)
  }

  /// A program's picture has the room its own labels want above the screen and use, with no window's labels to go by,
  /// and the screen whole under it. Where the labels want none, or may not have it, it's the screen's own size.
  func testAProgramsPictureHasTheRoomItsLabelsUse() throws {
    try onlyOnDemand("gif-room")
    let crowd = (0..<9).map { (column: 120 + $0 * 22, row: 6 + $0 % 3) }
    let shown = screen(peaks: crowd)
    let state = try held([(shown, 0)])
    for scale in [1, 2] {
      let options = GIFOptions(
        scale: scale, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels), locale: us, timeZone: utc)
      let picture = GIF.stillWithRoom(shown, caption: Caption(clock: start), options: options, peaks: state)
      let room = picture.height - 320 * scale
      XCTAssertGreaterThan(room, 0)
      XCTAssertLessThanOrEqual(room, LabelRoom.steps * Int(LabelRoom.step) * scale)
      XCTAssertEqual(room % scale, 0)
      XCTAssertTrue(
        picture.pixels.prefix(scale * picture.width).contains { $0 != PeakPicture.black }, "no empty row on top")
      // The screen under it, where nothing's drawn over it: its bottom row.
      let bottom = picture.pixels.suffix(picture.width)
      XCTAssertEqual(
        stride(from: 0, to: picture.width, by: scale).map { bottom[bottom.startIndex + $0] }, Array(shown.pixels.suffix(480)))
      // Fewer labels smaller than on the screen's own height, or as few.
      func smaller(_ above: Int) -> Int {
        PeakPicture(
          width: 480 * scale, height: 320 * scale + above, scale: scale, look: PeakLook(readouts: .labels), locale: us,
          timeZone: utc, above: above
        ).labelNeed(state).need.smaller
      }
      XCTAssertLessThanOrEqual(smaller(room), smaller(0))
      // Allow label overflow off, the peaks in a box, none at all: the screen's own height.
      var off = options
      off.labelsAbove = false
      var box = options
      box.peaks = PeakLook(readouts: .box)
      XCTAssertEqual(GIF.stillWithRoom(shown, caption: Caption(clock: start), options: off, peaks: state).height, 320 * scale)
      XCTAssertEqual(GIF.stillWithRoom(shown, caption: Caption(clock: start), options: box, peaks: state).height, 320 * scale)
      XCTAssertEqual(GIF.stillWithRoom(shown, caption: Caption(clock: start), options: options, peaks: nil).height, 320 * scale)
      // A peak with room on the screen wants none above it.
      let low = screen(peaks: [(200, 120)])
      XCTAssertEqual(
        GIF.stillWithRoom(low, caption: Caption(clock: start), options: options, peaks: try held([(low, 0)])).height,
        320 * scale)
    }
  }

  /// A GIF's third row of room is a last resort to labels drawn smaller (the owner): the window's labels took the
  /// third, but two rows hold every label whole, so the GIF has two.
  func testAGIFTakesTheThirdRowOnlyForALabelDrawnSmaller() throws {
    try onlyOnDemand("gif-room")
    let state = try held([(screen(peaks: [(100, 6), (300, 8), (420, 5)]), 0)])
    let recorder = FrameRecorder()
    recorder.notePeaks(state, at: start)
    let id = recorder.begin(at: start)
    recorder.add(screen(peaks: [(100, 6), (300, 8), (420, 5)]), at: start)
    recorder.add(screen(peaks: [(100, 6), (300, 8), (420, 5)]), at: start.addingTimeInterval(1))
    var clip = try XCTUnwrap(recorder.end(id, at: start.addingTimeInterval(2)))
    let options = GIFOptions(scale: 2, peaks: PeakLook(readouts: .labels), locale: us, timeZone: utc)
    let plain = try XCTUnwrap(GIF.make(clip, options: options))
    clip.labelPlaces = [
      LabelPlaces(
        time: start, since: state.since, graph: state.graph,
        boxes: [1: CGRect(x: 80, y: -85, width: 40, height: 24)], columns: [1: 100])
    ]
    XCTAssertEqual(clip.labelRoom(), 85)
    let gif = try XCTUnwrap(GIF.make(clip, options: options))
    let two = (LabelRoom.steps - 1) * Int(LabelRoom.step)
    XCTAssertLessThanOrEqual(gif.height - plain.height, 2 * two, "two rows at twice the screen's size, not the 85 taken")
    XCTAssertEqual(gif.layoutRoom, two, "what the editor's preview lays its labels out with")
  }

  /// The third row is kept only where it spares a label that two rows draw smaller, never where three rows leave it
  /// smaller too.
  func testAGIFKeepsTheThirdRowOnlyWhereItSparesALabel() {
    XCTAssertFalse(GIF.thirdRowSpares(smallerWithTwo: 0, smallerWithRoom: 0), "none smaller with two rows")
    XCTAssertTrue(GIF.thirdRowSpares(smallerWithTwo: 1, smallerWithRoom: 0), "one spared")
    XCTAssertTrue(GIF.thirdRowSpares(smallerWithTwo: 3, smallerWithRoom: 2), "one of three spared")
    XCTAssertFalse(GIF.thirdRowSpares(smallerWithTwo: 2, smallerWithRoom: 2), "three rows leave them smaller too")
  }

  /// The recorder keeps the hold as it was when nothing recorded, so a recording knows it from its start.
  func testARecordingKnowsTheHoldFromItsStart() throws {
    let state = try held([(screen(peaks: [(100, 120)]), 0)])
    let recorder = FrameRecorder()
    recorder.notePeaks(state, at: start)
    let id = recorder.begin(at: start.addingTimeInterval(5))
    recorder.add(screen(peaks: [(100, 120)]), at: start.addingTimeInterval(5))
    recorder.add(screen(peaks: [(100, 110)]), at: start.addingTimeInterval(6))
    recorder.notePeaks(nil, at: start.addingTimeInterval(7))
    let clip = try XCTUnwrap(recorder.end(id, at: start.addingTimeInterval(8)))
    XCTAssertEqual(clip.peaks(at: clip.start), state)
    XCTAssertNil(clip.peaks(at: start.addingTimeInterval(7.5)), "turned off")
  }

  /// The tinySA's own words on its graph, found from its pixels: CHANNEL POWER's readouts across the top and the levels
  /// down the right edge, and nothing else on an ordinary screen. A label never goes over them: one whose peak is right
  /// under a readout goes beside or below it instead.
  func testLabelsKeepOffTheTinySAsOwnWords() throws {
    let measuring = try Fixture.screen("screen-measure-cp.png")
    let graph = try XCTUnwrap(Graph.find(on: measuring))
    let words = PeakHold.words(on: measuring, graph: graph)
    XCTAssertTrue(words.contains { $0.x == 40 && $0.y == 2 && $0.width >= 90 }, "the readout at the top left: \(words)")
    XCTAssertTrue(words.contains { $0.x >= 455 && $0.y > 20 }, "the levels at the right edge")
    let plain = try Fixture.screen("screen-915.png")
    let found = PeakHold.words(on: plain, graph: try XCTUnwrap(Graph.find(on: plain)))
    XCTAssertTrue(found.allSatisfy { $0.x >= 455 }, "only the levels on an ordinary screen: \(found)")
    // A peak right under the readout: its label clear of it, and of the left panel.
    let readout = CGRect(x: 40, y: 2, width: 100, height: 9)
    let bounds = CGRect(x: 30 + CGFloat(PeakLabels.panelClearance), y: 0, width: 450 - CGFloat(PeakLabels.panelClearance), height: 230)
    let places = PeakLabels.place(
      [CGSize(width: 60, height: 30)], at: [CGPoint(x: 90, y: 40)], within: bounds, gap: 3, words: [readout])
    XCTAssertFalse(try XCTUnwrap(places.first).rect.intersects(readout), "\(places)")
    XCTAssertGreaterThanOrEqual(try XCTUnwrap(places.first).rect.minX, bounds.minX)
  }
}
