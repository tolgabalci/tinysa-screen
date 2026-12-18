import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit

/// The peaks' labels on real recordings: every GIF in the folder TINYSA_SCREEN_LABELS names, played through a hold
/// held until cleared, at each Number of peaks in LABELS_COUNTS (10, 15 and 20 by default), the labels laid out at
/// every picture with the layout of the picture before kept, as the window does. It counts what a layout must never
/// do: labels over each other, arrows that cross, an arrow behind a label, a label over one leaving (and with LABELS_FAR,
/// a label further below its peak than that many of its heights). LABELS_CHECK searches the whole graph for a spot for
/// each label drawn smaller, in its whole form with the others where they are, and says what made it smaller.
/// LABELS_VARIANTS plays the labels as they ship ("B", the default: one line, then the frequency, then its figures
/// where a label doesn't fit whole), with a tag alone ("A"), or every label whole ("today", a comparison, which can't
/// keep clear in a crowd), each against the whole-label layout picture by picture. LABELS_READ_ONCE gives the hold the
/// labels' scale for a part's first picture alone, as the app knows only labels it has read. On demand
/// (`scripts/scenarios.sh labels`), and only where that folder is. LABELS_ZERO=1 fails on any fault, on any picture
/// whose held line is under the live trace it drew, and on any where held labels went at once or were lost.
final class LabelReplayTests: XCTestCase {
  enum Fault: String, CaseIterable {
    case overlap = "labels over each other"
    case crossing = "arrows crossing"
    case behind = "an arrow behind a label"
    case farBelow = "a label far below its peak"
    case overLeaving = "a label over one leaving"
    /// Not a fault: an arrow under another label's corner a little, which the layout allows before a label is smaller.
    case corner = "an arrow under a label's corner"
  }

  /// One picture's faults, each by the peaks' numbers it's between. Labels not drawn (no words) count for none.
  static func faults(
    _ places: [PeakLabels.Place], tops: [CGPoint], numbers: [Int], drawn: [Bool], far: CGFloat, heights: [CGFloat]
  ) -> [Fault: Set<[Int]>] {
    var found: [Fault: Set<[Int]>] = [:]
    for i in places.indices where drawn[i] {
      let a = places[i]
      if a.rect.minY >= tops[i].y, a.rect.minY - tops[i].y > far * heights[i] {
        found[.farBelow, default: []].insert([numbers[i]])
      }
      for j in places.indices where j != i && drawn[j] {
        let b = places[j]
        if j > i, a.rect.intersects(b.rect) { found[.overlap, default: []].insert([numbers[i], numbers[j]]) }
        if j > i, let s = a.arrowStart, let t = b.arrowStart, PeakLabels.intersects(s, tops[i], t, tops[j]) {
          found[.crossing, default: []].insert([numbers[i], numbers[j]])
        }
        if let s = a.arrowStart, PeakLabels.crosses(s, tops[i], b.rect) {
          let kind: Fault = PeakLabels.throughCorner(s, tops[i], b.rect) ? .corner : .behind
          found[kind, default: []].insert([numbers[i], numbers[j]])
        }
      }
    }
    return found
  }

  struct Tally {
    var seconds = 0.0
    var pictures = 0
    var layouts = 0
    /// Faults as they begin (a pair's fault that wasn't there the picture before), and the seconds a fault showed.
    var onsets: [Fault: Int] = [:]
    var faultySeconds: [Fault: Double] = [:]
    var unclear = 0
    var slowest = 0.0
    var spent = 0.0
    /// Pictures where the held line is more than a division under the live trace the picture itself drew, and those
    /// columns: never, unless a column of the trace wasn't read (1.8.0 dropped strong tops as readouts' text).
    var underLive = 0
    var underColumns = 0
    /// How far the lowest label below its peak is, in its whole form's heights: the deepest, and the layouts past 2
    /// and 4.
    var deepest = 0.0
    var pastTwo = 0
    var pastFour = 0
    /// Layouts with a label over 4 of its heights from its peak, any way, and those of them with a clean spot within 2
    /// heights of its peak free (`PeakLabels.nearestClean`): the owner's "where they could get close".
    var farAway = 0
    var farWithNear = 0
    /// Those with such a spot in no other peak's near zone (`PeakLabels.nearZone`), which a label there needs whole.
    var farWithFree = 0
    /// Labels below their peaks, by how deep in half heights (the last bucket all past 6 heights), and the layouts by
    /// their deepest label.
    var labelDepths = [Int](repeating: 0, count: 13)
    var layoutDepths = [Int](repeating: 0, count: 13)
    /// Labels a picture in each form, and a label's form changing from one picture to the next.
    var forms: [PeakLabels.Form: Int] = [:]
    var formChanges = 0
    /// Layouts where today's was clean (no fault, none too deep), and of those, the ones laid out otherwise.
    var cleanToday = 0
    var changedFromClean = 0
    /// Labels on one signal: two that read the same megahertz or lie within one RBW, begun within a second, as they
    /// begin; and the tips joined into one label, by how far apart (0.1 MHz steps, the last all past 0.7 MHz).
    var pairs = 0
    var joins = [Int](repeating: 0, count: 8)
    /// Pictures where most of the held labels went at once (half or more of four or more), as the window would drop them.
    var vanished = 0
    /// Pictures of a hold until cleared with fewer than three quarters of the most peaks it held (four or more): what's
    /// held only goes by a stronger peak, so it was lost (the floor risen with an RFID inventory's held line, 1.8.0
    /// build 893: 0 of 20).
    var lost = 0
    /// Labels drawn smaller, a picture each (as they begin), and of those checked (LABELS_CHECK), the ones that had a
    /// whole spot with the others where they were.
    var shortened = 0
    var shortenedOnsets = 0
    var checked = 0
    var hadWholeSpot = 0
    var hadWholeRow = 0
    /// Labels drawn smaller (LABELS_CHECK), a picture each, by what made them so: (pictures, of those with a whole spot).
    var causes: [String: (Int, Int)] = [:]
    /// Labels that moved more than their height from a spot still clean and came back within 2 s, and rows of 4 or
    /// more labels side by side that formed and went within 2 s.
    var jumps = 0
    var rowsBriefly = 0
    /// Labels that moved more than their height, or at all (2 pixels), when the same picture was laid out again from its
    /// own layout (LABELS_AGAIN): a layout whose inputs didn't change moving labels.
    var againFar = 0
    var againAny = 0
    /// Labels that moved more than their height from a spot still clean: all of them, and those with no label new or
    /// gone in that picture (the owner's "draws it further out without any need").
    var unforced = 0
    var unforcedQuiet = 0
    /// Of those, the ones that ended further from their peaks.
    var unforcedOut = 0
    /// Labels drawn smaller, a picture each: within 2 s of a fresh start or a burst (3 or more new labels in a
    /// picture), and the rest, steady.
    var smallerSettling = 0
    var smallerSteady = 0

    mutating func add(_ other: Tally) {
      againFar += other.againFar
      againAny += other.againAny
      unforced += other.unforced
      unforcedQuiet += other.unforcedQuiet
      unforcedOut += other.unforcedOut
      seconds += other.seconds
      pictures += other.pictures
      layouts += other.layouts
      for (k, v) in other.onsets { onsets[k, default: 0] += v }
      for (k, v) in other.faultySeconds { faultySeconds[k, default: 0] += v }
      unclear += other.unclear
      slowest = max(slowest, other.slowest)
      spent += other.spent
      underLive += other.underLive
      underColumns += other.underColumns
      deepest = max(deepest, other.deepest)
      pastTwo += other.pastTwo
      pastFour += other.pastFour
      farAway += other.farAway
      farWithNear += other.farWithNear
      farWithFree += other.farWithFree
      for k in 0..<13 {
        labelDepths[k] += other.labelDepths[k]
        layoutDepths[k] += other.layoutDepths[k]
      }
      for (k, v) in other.forms { forms[k, default: 0] += v }
      formChanges += other.formChanges
      cleanToday += other.cleanToday
      changedFromClean += other.changedFromClean
      pairs += other.pairs
      for k in 0..<8 { joins[k] += other.joins[k] }
      vanished += other.vanished
      lost += other.lost
      shortened += other.shortened
      shortenedOnsets += other.shortenedOnsets
      checked += other.checked
      hadWholeSpot += other.hadWholeSpot
      hadWholeRow += other.hadWholeRow
      jumps += other.jumps
      rowsBriefly += other.rowsBriefly
      smallerSettling += other.smallerSettling
      smallerSteady += other.smallerSteady
      for (k, v) in other.causes {
        let was = causes[k] ?? (0, 0)
        causes[k] = (was.0 + v.0, was.1 + v.1)
      }
    }

    var faults: Int { onsets.filter { $0.key != .corner }.values.reduce(0, +) }

    var line: String {
      let hours = max(seconds / 3600, 1e-9)
      let kinds = Fault.allCases.map { kind in
        String(
          format: "%@ %d (%.0f/h, %.0f%% of the time)", kind.rawValue, onsets[kind] ?? 0,
          Double(onsets[kind] ?? 0) / hours, 100 * (faultySeconds[kind] ?? 0) / max(seconds, 1e-9))
      }
      let shown = forms.values.reduce(0, +)
      let formText = [PeakLabels.Form.full, .compact, .unit, .tag].map { form in
        String(format: "%@ %.1f%%", "\(form)", 100 * Double(forms[form] ?? 0) / Double(max(shown, 1)))
      }.joined(separator: ", ")
      return String(
        format: "%.0f s, %d pictures, %d layouts (%.1f ms each, slowest %.0f ms), unclear %d; deepest label %.1f heights under its peak, layouts past 2 heights %d, past 4 %d; forms %@, %d changes of form; today's clean layouts %d, laid out otherwise %d; ",
        seconds, pictures, layouts, 1000 * spent / Double(max(layouts, 1)), 1000 * slowest, unclear, deepest, pastTwo,
        pastFour, formText, formChanges, cleanToday, changedFromClean)
        + String(format: "layouts with a label over 4 heights from its peak %d, with a clean spot within 2 heights free %d, in no other peak's near zone %d; ", farAway, farWithNear, farWithFree)
        + String(format: "labels on one signal %d (%.0f/h); tips joined by span %@; ", pairs, Double(pairs) / hours, joins.description)
        + String(format: "held line under the live trace in %d pictures (%d columns); ", underLive, underColumns)
        + String(format: "held labels gone at once in %d pictures, held peaks lost in %d; ", vanished, lost)
        + String(format: "jumps out and back %d, rows formed and gone within 2 s %d; laid out again, moved %d, far %d; moved off a clean spot %d, with no label new or gone %d, further out %d; smaller settling %d, steady %d; ", jumps, rowsBriefly, againAny, againFar, unforced, unforcedQuiet, unforcedOut, smallerSettling, smallerSteady)
        + String(format: "smaller labels %d a picture each, %d as they begin; checked %d, of those with a whole spot %d, a whole row %d; ", shortened, shortenedOnsets, checked, hadWholeSpot, hadWholeRow)
        + (causes.isEmpty ? "" : "smaller by cause (pictures, with a whole spot): " + causes.sorted { $0.value.0 > $1.value.0 }.map { "\($0.key) \($0.value.0) (\($0.value.1))" }.joined(separator: ", ") + "; ")
        + kinds.joined(separator: "; ")
    }
  }

  /// The smaller forms of each variant.
  static func smaller(_ variant: String) -> [PeakLabels.Form]? {
    switch variant.uppercased() {
    case "A": return [.unit, .tag]
    case "B": return [.compact, .unit, .tag]
    default: return nil
    }
  }

  /// Pairs of labels on one signal in `state`, by their numbers (`PeakHold.labelGroups`' rule).
  static func onOneSignal(_ state: PeakHold.State) -> Set<[Int]> {
    var found = Set<[Int]>()
    let peaks = state.peaks
    for a in peaks.indices {
      for b in peaks.indices where b > a {
        let (p, q) = (peaks[a], peaks[b])
        guard let tp = p.time, let tq = q.time, abs(tp.timeIntervalSince(tq)) <= 1, let fp = p.frequency,
          let fq = q.frequency
        else { continue }
        if PeakHold.labelFrequency(fp) == PeakHold.labelFrequency(fq) || abs(p.column - q.column) <= state.reach {
          found.insert([min(p.number, q.number), max(p.number, q.number)])
        }
      }
    }
    return found
  }

  nonisolated(unsafe) static var dumped: [String] = []

  func testLabelsOnRecordings() throws {
    try onlyOnDemand("labels")
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LABELS"] else {
      throw XCTSkip("TINYSA_SCREEN_LABELS names no folder of recordings")
    }
    let env = ProcessInfo.processInfo.environment
    // LABELS_PINS: labels with a clean spot kept there outright (`PeakLabels.pins`), a comparison only.
    PeakLabels.keepsLabels = env["LABELS_PINS"] != nil
    PeakLabels.freesKeptLabels = env["LABELS_PINS_FREE"] != nil
    defer {
      PeakLabels.keepsLabels = false
      PeakLabels.freesKeptLabels = false
    }
    let counts = (env["LABELS_COUNTS"] ?? "10,15,20").split(separator: ",").compactMap { Int($0) }
    // The labels as they ship (B) unless asked; "today", every label whole with no smaller forms, is a comparison only.
    let variants = (env["LABELS_VARIANTS"] ?? "B").split(separator: ",").map(String.init)
    // The window's size of labels over the screen, at about 3 points to the screen's pixel.
    let scale = env["LABELS_SCALE"].flatMap(Int.init) ?? 3
    // A label goes as far as it must, whole: LABELS_FAR, in its heights, counts one further as a fault (none by default).
    let far = env["LABELS_FAR"].flatMap(Double.init).map { CGFloat($0) } ?? .infinity
    let filter = env["LABELS_ONLY"]
    let urls = try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
      .filter { $0.hasSuffix(".gif") && (filter.map($0.contains) ?? true) }
      .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
    let parts = try urls.map { ($0.lastPathComponent, try SignalsReplay.parts(of: $0)) }
    let saved = (PeakLabels.smaller, PeakLabels.heightsBelow)
    defer { (PeakLabels.smaller, PeakLabels.heightsBelow) = saved }
    if let below = env["LABELS_BELOW"].flatMap(Double.init) { PeakLabels.heightsBelow = CGFloat(below) }
    for variant in variants {
      for count in counts {
        var total = Tally()
        for (name, recording) in parts {
          var tally = Tally()
          for part in recording {
            tally.add(play(part, count: count, scale: scale, name: name, variant: variant, far: far))
          }
          SignalsReplay.report("\(variant), \(name), \(count) peaks: \(tally.line)")
          total.add(tally)
        }
        SignalsReplay.report("\(variant), ALL, \(count) peaks: \(total.line)")
        if let out = env["LABELS_DUMP"] {
          try Self.dumped.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        }
        func row(_ counts: [Int]) -> String {
          counts.enumerated().map { k, n in String(format: "%@%.1f: %d", k == 12 ? "≥" : "<", Double(k + 1) / 2, n) }
            .joined(separator: ", ")
        }
        SignalsReplay.report("  labels below their peaks, by depth in heights: \(row(total.labelDepths))")
        SignalsReplay.report("  layouts by their deepest label: \(row(total.layoutDepths))")
        if env["LABELS_ZERO"] != nil {
          XCTAssertEqual(total.faults, 0, "\(variant), \(count) peaks: \(total.line)")
          XCTAssertEqual(total.underLive, 0, "\(variant), \(count) peaks: \(total.line)")
          XCTAssertEqual(total.vanished, 0, "\(variant), \(count) peaks: \(total.line)")
          XCTAssertEqual(total.lost, 0, "\(variant), \(count) peaks: \(total.line)")
        }
      }
    }
  }

  /// Whether label `i`, drawn smaller, has a spot in its whole form anywhere in the picture with the others where they
  /// are: every spot `step` pixels apart, each kept to the hard rules (`PeakLabels.spot` with no depth limit: inside
  /// the graph, over no peak's top and none of the tinySA's words, an arrow from a side's middle no steeper than
  /// allowed) and clear of the other labels, their arrows and the labels leaving. The first found, and what stopped
  /// the rest, by the first rule each broke.
  static func wholeSpot(
    _ i: Int, size: CGSize, tops: [CGPoint], places: [PeakLabels.Place], taken: [PeakLabels.Taken],
    surroundings s: (tops: [CGPoint], bounds: CGRect, words: [CGRect], trace: [CGPoint?], others: [CGPoint]),
    gap: CGFloat, step: CGFloat
  ) -> (found: PeakLabels.Place?, stopped: [String: Int]) {
    let line = PeakLabels.Line(s.trace, within: s.bounds, words: s.words)
    let margin = max(1, gap / 2)
    var stopped: [String: Int] = [:]
    var y = s.bounds.minY
    while y + size.height <= s.bounds.maxY + 1e-6 {
      var x = s.bounds.minX
      while x + size.width <= s.bounds.maxX + 1e-6 {
        defer { x += step }
        let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
        guard
          let spot = PeakLabels.spot(
            rect, for: i, tops: tops, within: s.bounds, gap: gap, line: line, others: s.others)
        else {
          stopped["a hard rule of its own (a top, the tinySA's words, no straight arrow)", default: 0] += 1
          continue
        }
        var reason: String?
        for (j, other) in places.enumerated() where j != i {
          let b = PeakLabels.Spot(rect: other.rect, start: other.arrowStart, cost: 0)
          if spot.rect.insetBy(dx: -margin, dy: -margin).intersects(other.rect) {
            reason = "over another label"
          } else if !PeakLabels.Layout.apart(spot, tops[i], b, tops[j], margin: margin) {
            reason = "an arrow across or behind another"
          }
          if reason != nil { break }
        }
        if reason == nil, !taken.allSatisfy({ $0.clear(of: spot.rect, start: spot.start, top: tops[i], margin: margin) }) {
          reason = "a label leaving"
        }
        if let reason {
          stopped[reason, default: 0] += 1
          continue
        }
        return (PeakLabels.Place(rect: spot.rect, arrowStart: spot.start), stopped)
      }
      y += step
    }
    return (nil, stopped)
  }

  /// Every hard rule a label's whole form at `rect` breaks, by name, the others where they are (LABELS_PROBE).
  static func broken(
    _ i: Int, rect: CGRect, tops: [CGPoint], places: [PeakLabels.Place], numbers: [Int], taken: [PeakLabels.Taken],
    surroundings s: (tops: [CGPoint], bounds: CGRect, words: [CGRect], trace: [CGPoint?], others: [CGPoint]),
    gap: CGFloat
  ) -> [String] {
    PeakLabels.refusals(
      i, rect: rect, tops: tops, places: places, names: numbers.map(String.init), taken: taken, within: s.bounds,
      words: s.words, trace: s.trace, others: s.others, gap: gap)
  }

  /// Whether label `i` and its nearest neighbours across, up to `most` of them, all whole, fit side by side in a row
  /// (`PeakLabels.Layout.row`), the others where they are: the labels of that row.
  static func wholeRow(
    _ i: Int, sizes: [CGSize], tops: [CGPoint], places: [PeakLabels.Place], taken: [PeakLabels.Taken],
    surroundings s: (tops: [CGPoint], bounds: CGRect, words: [CGRect], trace: [CGPoint?], others: [CGPoint]),
    gap: CGFloat, most: Int
  ) -> [Int]? {
    let line = PeakLabels.Line(s.trace, within: s.bounds, words: s.words)
    let across = tops.indices.sorted { (tops[$0].x, $0) < (tops[$1].x, $1) }
    guard let at = across.firstIndex(of: i) else { return nil }
    for length in 2...max(2, min(most, across.count)) where length <= across.count {
      for first in max(0, at - length + 1)...at where first + length <= across.count {
        let members = Array(across[first..<(first + length)])
        var trial = PeakLabels.Layout(tops: tops, gap: gap, count: tops.count)
        trial.taken = taken
        for (j, place) in places.enumerated() where !members.contains(j) {
          trial.chosen[j] = PeakLabels.Spot(rect: place.rect, start: place.arrowStart, cost: 0)
        }
        trial.row(members, sizes: sizes, within: s.bounds, line: line, others: s.others)
        guard members.allSatisfy({ trial.chosen[$0] != nil }) else { continue }
        // None of the others further from its peak than it is: a label isn't moved far to make room for another.
        func price(_ j: Int, _ rect: CGRect) -> CGFloat {
          PeakLabels.spot(rect, for: j, tops: tops, within: s.bounds, gap: gap, line: PeakLabels.Line([], within: s.bounds), others: s.others)?.cost ?? .infinity
        }
        if members.allSatisfy({ j in j == i || price(j, trial.chosen[j]!.rect) <= price(j, places[j].rect) + 1 }) { return members }
      }
    }
    return nil
  }

  /// A picture of a layout (LABELS_PICTURES, at the times LABELS_AT gives): the screen at the picture's scale, the held
  /// line, the labels leaving in grey, and the labels with their words and arrows.
  static func savePicture(
    _ url: URL, screen: Snapshot, scale: Int, state: PeakHold.State, lines: [[String]], tops: [CGPoint],
    places: [PeakLabels.Place], leaving: [PeakLabels.Taken], note: String, marked: [Int] = []
  ) {
    let (width, height) = (screen.width * scale, screen.height * scale + 40)
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return }
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    for y in 0..<screen.height {
      for x in 0..<screen.width {
        let (r, g, b) = Snapshot.rgb(screen.pixels[y * screen.width + x])
        guard r > 8 || g > 8 || b > 8 else { continue }
        // A GIF's own labels' edges (its theme colour) left out, as a picture of where labels go now.
        if Int(r) > Int(g) + 40, Int(b) > Int(g) + 10 { continue }
        context.setFillColor(CGColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1))
        context.fill(CGRect(x: x * scale, y: y * scale, width: scale, height: scale))
      }
    }
    let k = CGFloat(scale)
    context.setStrokeColor(CGColor(red: 0.1, green: 0.9, blue: 1, alpha: 1))
    context.setLineWidth(2)
    var drawing = false
    for (i, row) in state.lineRows.enumerated() {
      guard let row else {
        drawing = false
        continue
      }
      let point = CGPoint(x: (CGFloat(state.graph.left + i) + 0.5) * k, y: (CGFloat(row) + 0.5) * k)
      if drawing { context.addLine(to: point) } else { context.move(to: point) }
      drawing = true
    }
    context.strokePath()
    let ink = CGColor(red: 0.83, green: 0.35, blue: 0.56, alpha: 1)
    func text(_ string: String, at point: CGPoint, size: CGFloat, centred: Bool, color: CGColor) {
      let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
      let attributed = NSAttributedString(
        string: string, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
          NSAttributedString.Key(kCTForegroundColorAttributeName as String): color])
      let line = CTLineCreateWithAttributedString(attributed)
      let bounds = CTLineGetBoundsWithOptions(line, [])
      context.saveGState()
      context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      context.textPosition = CGPoint(x: centred ? point.x - bounds.width / 2 : point.x, y: point.y)
      CTLineDraw(line, context)
      context.restoreGState()
    }
    context.setLineWidth(2)
    context.setLineDash(phase: 0, lengths: [6, 4])
    context.setStrokeColor(CGColor(gray: 0.6, alpha: 1))
    for gone in leaving {
      // Its peak, kept in the held line while it leaves: no new label's arrow crosses it.
      for run in gone.line where run.count > 1 {
        context.move(to: run[0])
        for point in run.dropFirst() { context.addLine(to: point) }
        context.strokePath()
      }
      context.stroke(gone.rect)
      if let arrow = gone.arrow {
        context.move(to: arrow.from)
        context.addLine(to: arrow.to)
        context.strokePath()
      }
    }
    context.setLineDash(phase: 0, lengths: [])
    context.setStrokeColor(ink)
    for (place, top) in zip(places, tops) {
      guard let start = place.arrowStart else { continue }
      context.move(to: start)
      context.addLine(to: top)
      context.strokePath()
      context.setFillColor(ink)
      context.fillEllipse(in: CGRect(x: top.x - 4, y: top.y - 4, width: 8, height: 8))
    }
    for (place, words) in zip(places, lines) {
      context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.85))
      context.fill(place.rect)
      context.stroke(place.rect.insetBy(dx: 1, dy: 1))
      let step = place.rect.height / CGFloat(max(words.count, 1))
      for (n, word) in words.enumerated() {
        text(word, at: CGPoint(x: place.rect.midX, y: place.rect.minY + step * (CGFloat(n) + 0.75)), size: min(step * 0.62, 20),
          centred: true, color: CGColor(gray: 1, alpha: 1))
      }
    }
    // Each label drawn smaller, ringed in yellow.
    context.setStrokeColor(CGColor(red: 1, green: 0.9, blue: 0, alpha: 1))
    context.setLineWidth(4)
    for k in marked where k < places.count {
      context.strokeEllipse(in: places[k].rect.insetBy(dx: -14, dy: -14))
    }
    text(note, at: CGPoint(x: 10, y: CGFloat(height) - 12), size: 22, centred: false, color: CGColor(gray: 1, alpha: 1))
    guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
  }

  /// A label's form, from its words and its whole label's.
  static func form(_ lines: [String], whole: [String]) -> PeakLabels.Form {
    if lines == whole { return .full }
    for form in [PeakLabels.Form.compact, .unit] where lines == PeakLabels.lines(whole, in: form) { return form }
    return .tag
  }

  func play(
    _ part: SignalsReplay.Part, count: Int, scale: Int, name: String, variant: String, far: CGFloat
  ) -> Tally {
    let hold = PeakHold(readsLabels: false)
    // Kept until cleared, or for LABELS_HOLD seconds (labels then leave every few seconds).
    hold.window = ProcessInfo.processInfo.environment["LABELS_HOLD"].flatMap(Double.init)
    hold.peakCount = count
    // The RBW as the app gives it, for one RBW's columns (`State.reach`).
    hold.rbw = part.rbw
    // LABELS_ABOVE: rows of room above the screen, in the picture's pixels, as a GIF made with the overflow on has.
    let above = ProcessInfo.processInfo.environment["LABELS_ABOVE"].flatMap(Int.init) ?? 0
    let picture = PeakPicture(
      width: 480 * scale, height: 320 * scale + above, scale: scale, look: PeakLook(readouts: .labels),
      locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!, above: above)
    var memory = LabelMemory()
    var tally = Tally()
    var before: [Fault: Set<[Int]>] = [:]
    var formsBefore: [Int: PeakLabels.Form] = [:]
    var pairsBefore = Set<[Int]>()
    // Labels leaving: where each was last drawn, fading out for LABELS_FADE seconds (4, as with Peak sounds off at
    // the speed it happened), taken space for new labels.
    let fade = ProcessInfo.processInfo.environment["LABELS_FADE"].flatMap(Double.init) ?? 4
    var shownBefore: [Int: (taken: PeakLabels.Taken, column: Int, time: Date?)] = [:]
    var leaving: [Int: (taken: PeakLabels.Taken, column: Int, time: Date?, until: Date)] = [:]
    var joinsBefore = Set<[Int]>()
    var last: Date?
    let describe = ProcessInfo.processInfo.environment["LABELS_DESCRIBE"] != nil
    let readOnce = ProcessInfo.processInfo.environment["LABELS_READ_ONCE"] != nil
    var heldBefore = 0
    var mostHeld = 0
    // LABELS_AT: times in seconds at which to say where every label went and why, and LABELS_CHECK, whether each label
    // drawn smaller had a whole spot.
    let dumpAt = (ProcessInfo.processInfo.environment["LABELS_AT"] ?? "").split(separator: ",").compactMap { Double($0) }
    var dumped = Set<Double>()
    let checking = ProcessInfo.processInfo.environment["LABELS_CHECK"] != nil
    // LABELS_SLOW: where a layout over 200 ms spent its time.
    let slowShown = ProcessInfo.processInfo.environment["LABELS_SLOW"] != nil
    // LABELS_ALTERNATIVE: at the times LABELS_AT gives, also the layout with labels moved further to make room for
    // those drawn smaller, pictured beside, and how far each moved.
    let alternative = ProcessInfo.processInfo.environment["LABELS_ALTERNATIVE"] != nil
    var lastChecked = ""
    var lastFound: [Int: Bool] = [:]
    // Each label's place the picture before, its moves out still open (where it was, when it left), and the rows seen.
    var out: [Int: (from: CGRect, at: Date, why: String)] = [:]
    var numbersBefore = Set<Int>()
    var unsettledUntil: Date?
    // The picture before, for why a label's new spot wasn't free then.
    typealias Surroundings = (tops: [CGPoint], bounds: CGRect, words: [CGRect], trace: [CGPoint?], others: [CGPoint])
    var pictureBefore: (tops: [CGPoint], places: [PeakLabels.Place], numbers: [Int], taken: [PeakLabels.Taken], around: Surroundings)?
    var rowsSeen: [Set<Int>: Date] = [:]
    let jumpsShown = ProcessInfo.processInfo.environment["LABELS_JUMPS"] != nil
    // LABELS_FRESH: times at which the labels are laid out afresh, all new at once, as the recording editor does at
    // its In point (no memory of where they were); LABELS_FRESH_EVERY every so many seconds.
    let freshAt = (ProcessInfo.processInfo.environment["LABELS_FRESH"] ?? "").split(separator: ",").compactMap { Double($0) }
    let freshEvery = ProcessInfo.processInfo.environment["LABELS_FRESH_EVERY"].flatMap(Double.init)
    var freshDone = Set<Double>()
    var lastAt: Double?
    var placeBeforeAt: [Int: PeakLabels.Place] = [:]
    var whys: [Int: [String]] = [:]
    // What made a label smaller this picture, from what `PeakLabels.explain` said.
    func tallyCause(_ i: Int, found: Bool) {
      let said = whys[i] ?? []
      let cause: String
      if said.contains(where: { $0.hasPrefix("round") }) {
        let first = said.first { $0.hasPrefix("try") }.map { $0.components(separatedBy: ": ").dropFirst().joined(separator: ": ") }
        cause = "made smaller this picture (" + (said.contains { $0.contains("making room") } ? "making room for another" : first ?? "?") + ")"
      } else if said.contains(where: { $0.hasPrefix("bigger") || $0.hasPrefix("whole") }) {
        cause = "its form of last time, a bigger one not clean"
      } else if said.contains(where: { $0.hasPrefix("starts as") }) {
        cause = "its form of last time, no bigger one tried"
      } else {
        cause = "?"
      }
      let was = tally.causes[cause] ?? (0, 0)
      tally.causes[cause] = (was.0 + 1, was.1 + (found ? 1 : 0))
    }
    let smaller = Self.smaller(variant)
    // The picture with the most faults (LABELS_WORST): its number in the part, its time and its faults.
    var worst: (index: Int, at: Double, faults: Int, deepest: Double)?
    for (index, frame) in part.frames.enumerated() {
      defer { last = frame.time }
      let step = last.map { frame.time.timeIntervalSince($0) } ?? 0
      tally.seconds += step
      tally.pictures += 1
      // LABELS_READ_ONCE: the labels' scale given for the part's first picture alone, as the app knows only the labels
      // it has read: a picture whose labels look otherwise is new labels to the hold until read.
      hold.add(frame.snapshot, at: frame.time, labels: readOnce && index > 0 ? nil : part.scale)
      let heldNow = hold.state?.peaks.count ?? 0
      defer { heldBefore = heldNow }
      if heldBefore >= 4, heldNow * 2 <= heldBefore { tally.vanished += 1 }
      mostHeld = max(mostHeld, heldNow)
      if hold.window == nil, mostHeld >= 4, heldNow * 4 < mostHeld * 3 { tally.lost += 1 }
      // The held line against the live trace this picture drew: never more than a division under it.
      if let state = hold.state, state.graph == part.graph {
        let graph = part.graph
        let division = graph.gridRows.count > 1 ? graph.gridRows[1] - graph.gridRows[0] : 24
        let screen = frame.snapshot
        var under = 0
        for i in state.rows.indices {
          guard let held = state.rows[i] else { continue }
          let x = graph.left + i
          guard let drawn = (graph.top...graph.bottom).first(where: { Graph.isTrace(screen.pixels[$0 * screen.width + x]) })
          else { continue }
          if held - drawn > division { under += 1 }
        }
        if under > 0 { tally.underLive += 1 }
        tally.underColumns += under
      }
      guard let held = hold.state, !held.peaks.isEmpty else {
        before = [:]
        leaving = [:]
        shownBefore = [:]
        continue
      }
      // With forms, a signal's tips are one label (`PeakHold.forLabels`); today's are each a label.
      var state = smaller != nil ? PeakHold.forLabels(held) : held
      // A GIF the app made has its own labels on it, whose words read as the analyzer's: only the levels at the graph's
      // right edge count there.
      if ProcessInfo.processInfo.environment["SIGNALS_HELD_AS_LIVE"] != nil {
        state.words = state.words.filter { $0.x >= state.graph.right - 30 }
      }
      // Those gone since the picture before leave, where they were. One with a label within a few columns of it, or
      // a little further with its time, is that label still (`NewLabels`): it doesn't leave.
      let nearby = PeakLog.nearby(state.graph)
      func stays(_ column: Int, _ time: Date?) -> Bool {
        state.peaks.contains {
          abs($0.column - column) <= nearby || (time != nil && $0.time == time && abs($0.column - column) <= 4 * nearby)
        }
      }
      for (number, was) in shownBefore where !stays(was.column, was.time) {
        leaving[number] = (was.taken, was.column, was.time, frame.time.addingTimeInterval(fade))
      }
      leaving = leaving.filter { !stays($0.value.column, $0.value.time) && $0.value.until > frame.time }
      // One over a peak's top now goes at once, as the window drops it (`PeakLabels.Taken.covers`).
      let peakTops = state.peaks.map { CGPoint(x: CGFloat($0.column * scale + scale / 2), y: CGFloat($0.row * scale + scale / 2)) }
      leaving = leaving.filter { !$0.value.taken.covers(peakTops, gap: CGFloat(PeakLabels.labelGap * scale)) }
      // In their numbers' order, never the dictionary's, which differs with each run's hash seed (the GIF's own is sorted).
      let leavingNumbers = leaving.keys.sorted()
      var taken = leavingNumbers.map { leaving[$0]!.taken }
      let pairsNow = Self.onOneSignal(state)
      tally.pairs += pairsNow.subtracting(pairsBefore).count
      pairsBefore = pairsNow
      if smaller != nil {
        var joinsNow = Set<[Int]>()
        for group in PeakHold.labelGroups(held) where group.count > 1 {
          let key = group.map { held.peaks[$0].number }.sorted()
          joinsNow.insert(key)
          guard !joinsBefore.contains(key) else { continue }
          let hertz = group.compactMap { held.peaks[$0].frequency }
          let span = Double((hertz.max() ?? 0) - (hertz.min() ?? 0))
          tally.joins[min(7, Int(span / 100_000))] += 1
        }
        joinsBefore = joinsNow
      }
      let wholes = state.peaks.map {
        $0.label(locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!, unit: state.unit)
      }
      // Today's layout beside it, with its own memory, to tell what changed where today's was clean.
      var today: (tops: [CGPoint], places: [PeakLabels.Place], lines: [[String]])?
      if smaller != nil {
        PeakLabels.smaller = nil
        // From the same memory as the variant's: what today's would do from where the labels are now.
        let t = picture.labelLayout(state, memory: memory.copy(), taken: taken)
        today = (t.tops, t.places, t.lines)
      }
      PeakLabels.smaller = smaller
      let at = frame.time.timeIntervalSince(part.frames[0].time)
      let fresh =
        freshAt.contains { $0 <= at && !freshDone.contains($0) }
        || freshEvery.map { every in lastAt.map { Int($0 / every) < Int(at / every) } ?? false } ?? false
      lastAt = at
      if fresh {
        freshDone.formUnion(freshAt.filter { $0 <= at })
        memory = LabelMemory()
        // A fresh start every picture (the editor's preview up to 1.8.0, LABELS_FRESH_EVERY under a second) shows each
        // picture after the one before: its labels' moves count.
        if (freshEvery ?? 1) >= 1 {
          placeBeforeAt = [:]
          out = [:]
        }
        if jumpsShown { SignalsReplay.report(String(format: "  FRESH %@ %@ %d peaks at %.1f s", variant, name, count, at)) }
      }
      let dumping = dumpAt.contains { $0 <= at && !dumped.contains($0) }
      whys = [:]
      if dumping || checking || slowShown { PeakLabels.explain = { whys[$0, default: []].append($1) } }
      let memoryBefore = dumping && alternative ? memory.copy() : nil
      let started = Date()
      // One leaving that leaves a new label no spot even at its smallest goes at once (`givingWay`). No time limit,
      // in any path (1.8.0): the window lays out off the main thread and waits for it.
      let (lines, tops, places, _) = picture.labelLayout(
        state, memory: memory, taken: taken,
        givingWay: { gone in for k in gone { leaving[leavingNumbers[k]] = nil } })
      let took = Date().timeIntervalSince(started)
      // LABELS_DUMP: every layout, a line each, to compare runs (another hash seed, another build): each label's box,
      // arrow and whether it's clear, exactly.
      if ProcessInfo.processInfo.environment["LABELS_DUMP"] != nil {
        Self.dumped.append(
          String(format: "%@ %@ %d %.2f ", variant, name, count, at)
            + zip(lines, places).map { line, place in
              "\(line.joined(separator: "/"))=\(place.rect) \(place.arrowStart.map { "\($0)" } ?? "-") \(place.unclear)"
            }.joined(separator: " | "))
      }
      // LABELS_AGAIN: the same picture laid out again from this layout, nothing else changed: a label that moves is churn.
      if ProcessInfo.processInfo.environment["LABELS_AGAIN"] != nil {
        let again = picture.labelLayout(state, memory: memory.copy(), taken: leaving.keys.sorted().map { leaving[$0]!.taken }).places
        for (was, now) in zip(places, again) where was.rect != .zero {
          let d = hypot(was.rect.midX - now.rect.midX, was.rect.midY - now.rect.midY)
          if d > 2 { tally.againAny += 1 }
          if d > max(was.rect.height, now.rect.height) { tally.againFar += 1 }
        }
      }
      taken = leaving.keys.sorted().map { leaving[$0]!.taken }
      // Labels out and back: one that moves more than its height from a spot still clean, and is back within 2 s.
      do {
        let gapPx = CGFloat(PeakLabels.labelGap * picture.scale)
        let margin = max(1, gapPx / 2)
        let bounds = picture.labelSurroundings(state).bounds
        let numbersNow = state.peaks.map(\.number)
        let around = picture.labelSurroundings(state)
        defer { pictureBefore = (tops, places, numbersNow, taken, around) }
        for (k, number) in numbersNow.enumerated() {
          let place = places[k]
          let rect = place.rect
          if let (from, when, why) = out[number] {
            if hypot(rect.midX - from.midX, rect.midY - from.midY) < rect.height / 2 {
              tally.jumps += 1
              out[number] = nil
              let left = placeBeforeAt[number].map { was in
                Self.broken(k, rect: was.rect, tops: tops, places: places, numbers: numbersNow, taken: taken, surroundings: around, gap: gapPx)
              } ?? []
              if jumpsShown {
                let came = Set(numbersNow).subtracting(numbersBefore).sorted()
                let went = numbersBefore.subtracting(numbersNow).sorted()
                SignalsReplay.report(String(format: "  JUMP %@ %@ %d peaks: %@ out at %.1f s (%@), back at %.1f s (labels new %@, gone %@; the spot it left now: %@)", variant, name, count,
                  lines[k].joined(separator: " "), when.timeIntervalSince(part.frames[0].time), why, at, came.description, went.description,
                  left.isEmpty ? "clean" : left.joined(separator: "; ")))
              }
            } else if frame.time.timeIntervalSince(when) > 2 {
              out[number] = nil
            }
          }
          if let was = placeBeforeAt[number], was.rect.size == rect.size,
            hypot(rect.midX - was.rect.midX, rect.midY - was.rect.midY) > rect.height
          {
            let start = was.arrowStart == nil ? nil : PeakLabels.leaving(was.rect, to: tops[k])?.from
            let wasSpot = PeakLabels.Spot(rect: was.rect, start: start, cost: 0)
            let clean =
              bounds.insetBy(dx: -1e-6, dy: -1e-6).contains(was.rect)
              && (was.arrowStart == nil || start != nil)
              && places.indices.allSatisfy { j in
                j == k
                  || PeakLabels.Layout.apart(
                    wasSpot, tops[k], PeakLabels.Spot(rect: places[j].rect, start: places[j].arrowStart, cost: 0), tops[j],
                    margin: margin)
              }
              && taken.allSatisfy { $0.clear(of: was.rect, start: start, top: tops[k], margin: margin) }
              && Self.broken(k, rect: was.rect, tops: tops, places: places, numbers: numbersNow, taken: taken, surroundings: around, gap: gapPx).isEmpty
            if clean {
              let came = Set(numbersNow).subtracting(numbersBefore).sorted()
              let went = numbersBefore.subtracting(numbersNow).sorted()
              tally.unforced += 1
              if came.isEmpty && went.isEmpty { tally.unforcedQuiet += 1 }
              func away(_ r: CGRect) -> CGFloat {
                hypot(max(r.minX - tops[k].x, 0, tops[k].x - r.maxX), max(r.minY - tops[k].y, 0, tops[k].y - r.maxY))
              }
              if away(rect) > away(was.rect) + 1 { tally.unforcedOut += 1 }
              // Why its new spot wasn't where it went the picture before.
              var before = "no picture before"
              if let b = pictureBefore, let j = b.numbers.firstIndex(of: number) {
                let found = Self.broken(j, rect: rect, tops: b.tops, places: b.places, numbers: b.numbers, taken: b.taken, surroundings: b.around, gap: gapPx)
                before = found.isEmpty ? "free before too" : "before: " + found.joined(separator: "; ")
              }
              out[number] = (was.rect, frame.time, "labels new \(came), gone \(went); its new spot \(before)")
            }
          }
          placeBeforeAt[number] = place
        }
        defer { numbersBefore = Set(numbersNow) }
        if fresh || Set(numbersNow).subtracting(numbersBefore).count >= 3 { unsettledUntil = frame.time.addingTimeInterval(2) }
        for k in numbersNow.indices where Self.form(lines[k], whole: wholes[k]) != .full {
          if frame.time <= unsettledUntil ?? .distantPast { tally.smallerSettling += 1 } else { tally.smallerSteady += 1 }
        }
        // Rows: four or more labels side by side at one height, each against the next.
        var rowsNow = Set<Set<Int>>()
        let byHeight = Dictionary(grouping: places.indices) { Int((places[$0].rect.minY * 2).rounded()) }
        for (_, members) in byHeight where members.count >= 4 {
          let across = members.sorted { places[$0].rect.minX < places[$1].rect.minX }
          var run = [across[0]]
          func close() { if run.count >= 4 { rowsNow.insert(Set(run.map { numbersNow[$0] })) } }
          for j in across.dropFirst() {
            if places[j].rect.minX - places[run.last!].rect.maxX <= gapPx { run.append(j) } else { close(); run = [j] }
          }
          close()
        }
        for row in rowsNow where rowsSeen[row] == nil { rowsSeen[row] = frame.time }
        for (row, since) in rowsSeen where !rowsNow.contains(row) {
          rowsSeen[row] = nil
          if frame.time.timeIntervalSince(since) <= 2 {
            tally.rowsBriefly += 1
            if jumpsShown {
              SignalsReplay.report(String(format: "  ROW %@ %@ %d peaks: %d labels from %.1f s to %.1f s", variant, name, count,
                row.count, since.timeIntervalSince(part.frames[0].time), at))
            }
          }
        }
      }
      PeakLabels.explain = nil
      for said in whys.values.joined() where said.hasPrefix("whole") || said.hasPrefix("bigger") {
        let key = "(growing) " + (said.hasPrefix("bigger") ? "a clean spot, the others where they are"
          : said.contains(": clean") ? "laid out again, clean" : said.contains("without") ? "no spot without the others"
          : "laid out again, not clean")
        let was = tally.causes[key] ?? (0, 0)
        tally.causes[key] = (was.0 + 1, was.1)
      }
      shownBefore = [:]
      for (k, peak) in state.peaks.enumerated() {
        // With its piece of the held line, as the window keeps it while the label leaves.
        // Its whole peak in the line, broken where the line is (`PeakHold.kept`), in the picture's points.
        let line: [[CGPoint]] = state.kept(under: peak).map { kept -> [[CGPoint]] in
          var runs: [[CGPoint]] = [[]]
          for (k, row) in kept.rows.enumerated() {
            guard let row else {
              if !(runs.last?.isEmpty ?? true) { runs.append([]) }
              continue
            }
            let (x, y) = (state.graph.left + kept.start + k, row)
            runs[runs.count - 1].append(
              CGPoint(x: CGFloat(x * picture.scale + picture.scale / 2), y: CGFloat(y * picture.scale + picture.scale / 2)))
          }
          return runs.filter { !$0.isEmpty }
        } ?? []
        shownBefore[peak.number] = (
          PeakLabels.Taken(rect: places[k].rect, arrow: places[k].arrowStart.map { ($0, tops[k]) }, line: line),
          peak.column, peak.time
        )
      }

      if slowShown, took > 0.25 {
        SignalsReplay.report(String(format: "  SLOW %@ %@ %d peaks at %.1f s: %.0f ms, %d labels, %d leaving", variant, name, count, at, 1000 * took, places.count, taken.count))
        for line in whys[-1] ?? [] { SignalsReplay.report("    \(line)") }
      }
      tally.layouts += 1
      tally.spent += took
      tally.slowest = max(tally.slowest, took)
      // Every label shows, a dot where it has no words.
      let drawn = lines.map { _ in true }
      tally.unclear += zip(places, drawn).filter { $0.0.unclear && $0.1 }.count
      // Heights in the whole form's: a label's height in three lines, whatever form it's in.
      let wholeHeights = places.indices.map { i -> CGFloat in
        let h = places[i].rect.height
        return lines[i].isEmpty || lines[i].count == wholes[i].count ? h : h * CGFloat(wholes[i].count) / CGFloat(lines[i].count)
      }
      let depths = places.indices.map { i -> Double in
        guard drawn[i], places[i].rect.minY >= tops[i].y else { return 0 }
        return Double((places[i].rect.minY - tops[i].y) / max(wholeHeights[i], 1))
      }
      let depth = depths.max() ?? 0
      tally.deepest = max(tally.deepest, depth)
      if depth > 2 { tally.pastTwo += 1 }
      if depth > 4 { tally.pastFour += 1 }
      do {
        let around = picture.labelSurroundings(state)
        let line = PeakLabels.Line(around.trace, within: around.bounds, words: around.words)
        let far = places.indices.filter {
          places[$0].rect != .zero && PeakLabels.reach(places[$0].rect, to: tops[$0]) > 4 * places[$0].rect.height
        }
        if !far.isEmpty { tally.farAway += 1 }
        let near = far.filter { i in
          PeakLabels.nearestClean(
            i, size: places[i].rect.size, tops: tops, places: places, within: around.bounds,
            gap: CGFloat(PeakLabels.labelGap * picture.scale), line: line, others: around.others, around: taken) != nil
        }
        // Whole labels' sizes: the widest whole one drawn, every label's whole height.
        let wholeWidth = places.indices.filter { lines[$0] == wholes[$0] }.map { places[$0].rect.width }.max() ?? 0
        let free = far.filter { i in
          let zones = places.indices.filter { $0 != i }.map {
            PeakLabels.nearZone(top: tops[$0], whole: CGSize(width: max(wholeWidth, places[$0].rect.width), height: wholeHeights[$0]))
          }
          return PeakLabels.nearestClean(
            i, size: places[i].rect.size, tops: tops, places: places, within: around.bounds,
            gap: CGFloat(PeakLabels.labelGap * picture.scale), line: line, others: around.others, around: taken,
            avoiding: zones) != nil
        }
        if !free.isEmpty {
          tally.farWithFree += 1
          if jumpsShown {
            SignalsReplay.report(String(format: "  FAR WITH FREE %@ %@ %d peaks at %.1f s: %@", variant, name, count, at, free.map { wholes[$0].joined(separator: " ") }.joined(separator: "; ")))
          }
        }
        if !near.isEmpty {
          tally.farWithNear += 1
          if jumpsShown {
            SignalsReplay.report(String(format: "  FAR WITH NEAR %@ %@ %d peaks at %.1f s: %@", variant, name, count, at, near.map { wholes[$0].joined(separator: " ") }.joined(separator: "; ")))
          }
        }
      }
      func bucket(_ d: Double) -> Int { min(12, Int(d * 2)) }
      for i in places.indices where drawn[i] && places[i].rect.minY >= tops[i].y {
        tally.labelDepths[bucket(depths[i])] += 1
      }
      if depth > 0 { tally.layoutDepths[bucket(depth)] += 1 }
      let numbers = state.peaks.map(\.number)
      var checkedNow = Set<Int>()
      for (i, number) in numbers.enumerated() {
        let form = Self.form(lines[i], whole: wholes[i])
        tally.forms[form, default: 0] += 1
        if let was = formsBefore[number], was != form { tally.formChanges += 1 }
        if form != .full {
          tally.shortened += 1
          if formsBefore[number] == nil || formsBefore[number] == .full {
            tally.shortenedOnsets += 1
            if ProcessInfo.processInfo.environment["LABELS_SMALLER"] != nil {
              SignalsReplay.report(String(format: "  SMALLER %@ %@ %d peaks at %.1f s: %@ as %@", variant, name, count, at, wholes[i].joined(separator: " "), "\(form)"))
            }
          }
        }
        formsBefore[number] = form
        if form != .full, checking || dumping {
          checkedNow.insert(i)
        }
      }
      // Each label drawn smaller: whether its whole form had a spot, the others where they are (LABELS_CHECK, at a
      // layout that changed; LABELS_AT, at those times, to the pixel).
      let layoutKey = places.map { "\($0.rect)" }.joined() + lines.description
      if !dumping, layoutKey == lastChecked {
        for i in checkedNow { tallyCause(i, found: lastFound[i] ?? false) }
      }
      if dumping || (!checkedNow.isEmpty && layoutKey != lastChecked) {
        lastFound = [:]
        lastChecked = layoutKey
        let surroundings = picture.labelSurroundings(state)
        let fullSizes = picture.labelSizes(wholes, forms: [.full]).map { $0[0] }
        let gap = CGFloat(PeakLabels.labelGap * picture.scale)
        if dumping {
          SignalsReplay.report(String(format: "  AT %@ %@ %d peaks, %.1f s (picture %d): graph %d–%d across, %d–%d down; words %d", variant, name, count, at, index, state.graph.left, state.graph.right, state.graph.top, state.graph.bottom, state.words.count))
        }
        for i in numbers.indices where dumping || checkedNow.contains(i) {
          let form = Self.form(lines[i], whole: wholes[i])
          var check = ""
          if checkedNow.contains(i) {
            let (found, stopped) = Self.wholeSpot(
              i, size: fullSizes[i], tops: tops, places: places, taken: taken, surroundings: surroundings, gap: gap,
              step: dumping ? 1 : CGFloat(picture.scale))
            tally.checked += 1
            // Else whole in a row with its neighbours, whole too, the others where they are.
            let rowed = found == nil
              ? Self.wholeRow(i, sizes: fullSizes, tops: tops, places: places, taken: taken, surroundings: surroundings, gap: gap, most: 14)
              : nil
            if found != nil { tally.hadWholeSpot += 1 }
            if rowed != nil { tally.hadWholeRow += 1 }
            lastFound[i] = found != nil || rowed != nil
            tallyCause(i, found: found != nil || rowed != nil)
            check = found.map { " WHOLE SPOT at \($0.rect.integral) arrow \($0.arrowStart.map { "\($0)" } ?? "none")" }
              ?? rowed.map { " WHOLE ROW with \($0.filter { $0 != i }.map { numbers[$0] })" }
              ?? " no whole spot, nor a whole row with up to 13 neighbours: " + stopped.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            if found != nil || rowed != nil, !dumping, ProcessInfo.processInfo.environment["LABELS_MISSED"] != nil {
              SignalsReplay.report(String(format: "  MISSED %@ %@ %d peaks, %.1f s: %@ %@%@", variant, name, count, at, wholes[i].joined(separator: " "), "\(form)", check))
            }
          }
          if dumping {
            SignalsReplay.report("    \(numbers[i]) \(wholes[i].joined(separator: " ")) as \(form) at \(places[i].rect.integral) arrow \(places[i].arrowStart.map { "\($0)" } ?? "none") top \(tops[i])\(check)")
            for why in whys[i] ?? [] { SignalsReplay.report("      \(why)") }
          }
        }
        if dumping {
          for (number, gone) in leaving { SignalsReplay.report("    leaving \(number) at \(gone.taken.rect.integral)") }
          // LABELS_PROBE=number:x,y,…: the rules a whole label of that number would break at that top-left corner.
          for probe in (ProcessInfo.processInfo.environment["LABELS_PROBE"] ?? "").split(separator: ";") {
            let parts = probe.split(separator: ":")
            guard parts.count == 2, let number = Int(parts[0]), let i = numbers.firstIndex(of: number) else { continue }
            let xy = parts[1].split(separator: ",").compactMap { Double($0) }
            guard xy.count == 2 else { continue }
            let full = picture.labelSizes([wholes[i]], forms: [.full])[0][0]
            let rect = CGRect(x: xy[0], y: xy[1], width: full.width, height: full.height)
            let found = Self.broken(
              i, rect: rect, tops: tops, places: places, numbers: numbers, taken: taken,
              surroundings: picture.labelSurroundings(state), gap: CGFloat(PeakLabels.labelGap * picture.scale))
            SignalsReplay.report("    PROBE \(number) \(wholes[i].joined(separator: " ")) at \(rect.integral): " + (found.isEmpty ? "breaks no rule" : found.joined(separator: "; ")))
          }
          if let folder = ProcessInfo.processInfo.environment["LABELS_PICTURES"], let before = memoryBefore {
            PeakLabels.othersMayMoveFurther = true
            let alt = picture.labelLayout(state, memory: before, taken: taken)
            PeakLabels.othersMayMoveFurther = false
            var moves: [String] = []
            for k in places.indices where alt.places[k].rect != places[k].rect || alt.lines[k] != lines[k] {
              let d = hypot(alt.places[k].rect.midX - places[k].rect.midX, alt.places[k].rect.midY - places[k].rect.midY)
              moves.append(String(format: "%@ %@→%@ moved %.1f heights", wholes[k][1], "\(Self.form(lines[k], whole: wholes[k]))",
                "\(Self.form(alt.lines[k], whole: wholes[k]))", d / max(places[k].rect.height, 1)))
            }
            SignalsReplay.report("    OTHERS MAKE ROOM: " + (moves.isEmpty ? "no other arrangement" : moves.joined(separator: "; ")))
            let small = alt.lines.indices.filter { Self.form(alt.lines[$0], whole: wholes[$0]) != .full }.count
            let file = String(format: "%@-%dp-%04.0fs-%@-others-make-room.png", (name as NSString).deletingPathExtension, count, at, variant)
            Self.savePicture(
              URL(fileURLWithPath: folder).appendingPathComponent(file), screen: frame.snapshot, scale: picture.scale,
              state: state, lines: alt.lines, tops: alt.tops, places: alt.places, leaving: taken,
              note: String(format: "%@ at %.1f s, %d peaks, others moved to make room: %d smaller", name, at, count, small),
              marked: alt.lines.indices.filter { Self.form(alt.lines[$0], whole: wholes[$0]) != .full })
          }
          if let folder = ProcessInfo.processInfo.environment["LABELS_PICTURES"] {
            let file = String(format: "%@-%dp-%04.0fs-%@.png", (name as NSString).deletingPathExtension, count, at, variant)
            let small = lines.indices.filter { Self.form(lines[$0], whole: wholes[$0]) != .full }.count
            Self.savePicture(
              URL(fileURLWithPath: folder).appendingPathComponent(file), screen: frame.snapshot, scale: picture.scale,
              state: state, lines: lines, tops: tops, places: places, leaving: taken,
              note: String(format: "%@ at %.1f s, %d peaks: %d labels, %d smaller", name, at, count, lines.count, small),
              marked: lines.indices.filter { Self.form(lines[$0], whole: wholes[$0]) != .full })
          }
          dumped.formUnion(dumpAt.filter { $0 <= at })
        }
      }
      var found = Self.faults(
        places, tops: tops, numbers: numbers, drawn: drawn, far: far, heights: wholeHeights)
      // Over a label leaving: its box, or across its arrow, or an arrow across it.
      for (k, place) in places.enumerated() {
        for (number, gone) in leaving where !gone.taken.clear(of: place.rect, start: place.arrowStart, top: tops[k], margin: 0) {
          found[.overLeaving, default: []].insert([numbers[k], number])
          if ProcessInfo.processInfo.environment["LABELS_WHY"] != nil {
            SignalsReplay.report(
              "    why: \(name) at \(frame.time.timeIntervalSince(part.frames[0].time)) s: label \(numbers[k]) \(lines[k]) unclear \(place.unclear) rect \(place.rect.integral) arrow \(place.arrowStart.map { "\($0)" } ?? "none") top \(tops[k]); leaving \(number) rect \(gone.taken.rect.integral) arrow \(gone.taken.arrow.map { "\($0.from) to \($0.to)" } ?? "none"); bounds \(picture.width)x\(picture.height)")
          }
        }
      }
      if let today {
        let todayFaults = Self.faults(
          today.places, tops: today.tops, numbers: numbers, drawn: today.lines.map { _ in true }, far: far,
          heights: today.places.map(\.rect.height))
        if todayFaults.values.allSatisfy(\.isEmpty) {
          tally.cleanToday += 1
          if today.places.map(\.rect) != places.map(\.rect) || today.lines != lines { tally.changedFromClean += 1 }
        }
      }
      for kind in Fault.allCases {
        let now = found[kind] ?? []
        if !now.isEmpty { tally.faultySeconds[kind, default: 0] += step }
        let new = now.subtracting(before[kind] ?? [])
        tally.onsets[kind, default: 0] += new.count
        if describe, !new.isEmpty {
          let at = frame.time.timeIntervalSince(part.frames[0].time)
          SignalsReplay.report(
            String(format: "  %@ %@ %d peaks at %.1f s, %d labelled: %@ %@", variant, name, count, at, state.peaks.count,
              kind.rawValue, new.map { $0.description }.sorted().joined(separator: " ")))
        }
      }
      before = found
      let score = found.values.map(\.count).reduce(0, +)
      if score > (worst?.faults ?? 0) || (score == (worst?.faults ?? 0) && depth > (worst?.deepest ?? 0)) {
        worst = (index, frame.time.timeIntervalSince(part.frames[0].time), score, depth)
      }
    }
    if ProcessInfo.processInfo.environment["LABELS_WORST"] != nil, let worst {
      SignalsReplay.report(
        String(format: "  worst %@ %@ %d peaks: picture %d of %d at %.1f s, %d faults, deepest %.1f heights", variant,
          name, count, worst.index, part.frames.count, worst.at, worst.faults, worst.deepest))
    }
    return tally
  }
}
