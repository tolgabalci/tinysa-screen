import CoreGraphics
import Foundation
import XCTest

@testable import TinySAKit

/// The peaks' labels on real recordings: every GIF in the folder TINYSA_SCREEN_LABELS names, played through a hold
/// held until cleared, at each Number of peaks in LABELS_COUNTS (10, 15 and 20 by default), the labels laid out at
/// every picture with the layout of the picture before kept, as the window does. It counts what a layout must never
/// do: labels over each other, arrows that cross, an arrow behind a label, a label further below its peak than
/// LABELS_FAR of its heights (4.5). LABELS_VARIANTS plays the labels as they are ("today"), with a tag where a label
/// doesn't fit near its peak ("A"), or one line and then a tag ("B"), each against today's layout picture by picture.
/// On demand (`scripts/scenarios.sh labels`), and only where that folder is. LABELS_ZERO=1 fails on any fault and on
/// any picture whose held line is under the live trace it drew.
final class LabelReplayTests: XCTestCase {
  enum Fault: String, CaseIterable {
    case overlap = "labels over each other"
    case crossing = "arrows crossing"
    case behind = "an arrow behind a label"
    case farBelow = "a label far below its peak"
    case overLeaving = "a label over one leaving"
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
          found[.behind, default: []].insert([numbers[i], numbers[j]])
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

    mutating func add(_ other: Tally) {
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
    }

    var faults: Int { onsets.values.reduce(0, +) }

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
        + String(format: "labels on one signal %d (%.0f/h); tips joined by span %@; ", pairs, Double(pairs) / hours, joins.description)
        + String(format: "held line under the live trace in %d pictures (%d columns); ", underLive, underColumns)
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

  func testLabelsOnRecordings() throws {
    try onlyOnDemand("labels")
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LABELS"] else {
      throw XCTSkip("TINYSA_SCREEN_LABELS names no folder of recordings")
    }
    let env = ProcessInfo.processInfo.environment
    let counts = (env["LABELS_COUNTS"] ?? "10,15,20").split(separator: ",").compactMap { Int($0) }
    let variants = (env["LABELS_VARIANTS"] ?? "today").split(separator: ",").map(String.init)
    // The window's size of labels over the screen, at about 3 points to the screen's pixel.
    let scale = env["LABELS_SCALE"].flatMap(Int.init) ?? 3
    let far = env["LABELS_FAR"].flatMap(Double.init).map { CGFloat($0) } ?? 4.5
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
        func row(_ counts: [Int]) -> String {
          counts.enumerated().map { k, n in String(format: "%@%.1f: %d", k == 12 ? "≥" : "<", Double(k + 1) / 2, n) }
            .joined(separator: ", ")
        }
        SignalsReplay.report("  labels below their peaks, by depth in heights: \(row(total.labelDepths))")
        SignalsReplay.report("  layouts by their deepest label: \(row(total.layoutDepths))")
        if env["LABELS_ZERO"] != nil {
          XCTAssertEqual(total.faults, 0, "\(variant), \(count) peaks: \(total.line)")
          XCTAssertEqual(total.underLive, 0, "\(variant), \(count) peaks: \(total.line)")
        }
      }
    }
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
    let picture = PeakPicture(
      width: 480 * scale, height: 320 * scale, scale: scale, look: PeakLook(readouts: .labels),
      locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
    let memory = LabelMemory()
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
    let smaller = Self.smaller(variant)
    // The picture with the most faults (LABELS_WORST): its number in the part, its time and its faults.
    var worst: (index: Int, at: Double, faults: Int, deepest: Double)?
    for (index, frame) in part.frames.enumerated() {
      defer { last = frame.time }
      let step = last.map { frame.time.timeIntervalSince($0) } ?? 0
      tally.seconds += step
      tally.pictures += 1
      hold.add(frame.snapshot, at: frame.time, labels: part.scale)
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
      let state = smaller != nil ? PeakHold.forLabels(held) : held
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
      let taken = leaving.values.map(\.taken)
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
      let started = Date()
      let (lines, tops, places, _) = picture.labelLayout(state, memory: memory, taken: taken)
      shownBefore = [:]
      for (k, peak) in state.peaks.enumerated() {
        // With its piece of the held line, as the window keeps it while the label leaves.
        // Its whole peak in the line, broken where the line is (`PeakHold.kept`), in the picture's points.
        let line: [[CGPoint]] = PeakHold.kept(state.lineRows, under: peak, in: state.graph).map { kept -> [[CGPoint]] in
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
      let took = Date().timeIntervalSince(started)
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
      func bucket(_ d: Double) -> Int { min(12, Int(d * 2)) }
      for i in places.indices where drawn[i] && places[i].rect.minY >= tops[i].y {
        tally.labelDepths[bucket(depths[i])] += 1
      }
      if depth > 0 { tally.layoutDepths[bucket(depth)] += 1 }
      let numbers = state.peaks.map(\.number)
      for (i, number) in numbers.enumerated() {
        let form = Self.form(lines[i], whole: wholes[i])
        tally.forms[form, default: 0] += 1
        if let was = formsBefore[number], was != form { tally.formChanges += 1 }
        formsBefore[number] = form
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
