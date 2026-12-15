import Foundation
import OSLog
import TinySAKit

/// The labels' flight recorder: a line in the log's "labels" category, at its default level, which is kept on disk,
/// whenever a label moves further than its own height, hides or shows again, with what changed since the drawing
/// before, so a jump the person sees has its cause in the log. Debug builds also write every layout's inputs and
/// outputs to the file TINYSA_SCREEN_LABEL_TRACE names.
@MainActor
final class LabelFlight {
  static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "labels")

  /// How the layout of a drawing went.
  struct Layout {
    /// Taken as it was, with nothing changed (a wash or a fade going on).
    var cached = false
    /// The labels it had no place of before for, by their peaks' numbers: laid out afresh.
    var fresh = Set<Int>()
    /// For labels it placed away from their peaks, what refused the spots right by them, by their peaks' numbers.
    var far: [Int: String] = [:]
    /// For labels it moved further than their heights, whether the spot each left was still clean ("clean") or what
    /// broke it, by their peaks' numbers.
    var left: [Int: String] = [:]
    /// What made it lay out again rather than take the last layout's places (`LabelMemory.miss`).
    var why: String?
    /// Drawn as they were while a layout is under way, those with no place yet not drawn.
    var waiting = false
    /// How long it took, off the main thread, and how long from when it was asked for till it was drawn.
    var seconds: Double = 0
    var waited: Double = 0
  }

  private struct Label {
    var rect: CGRect
    var form: PeakLabels.Form
    var column: Int
    var row: Int
    var words: String
    var dim: Bool
    var since: Date
  }

  private struct Inputs {
    var scale: GraphScale?
    var graph: (Int, Int, Int, Int)
    var words: Set<PeakHold.Words>
    var leaving: Int
    var labels: [Int: Label]
    var time: Date
    /// Points to the screen's pixel: the picture scaled, nothing moved on it.
    var points: CGFloat
  }

  private var last: Inputs?
  /// A label's spot before its last big move, and when it moved: a move back to it soon after is said as such.
  private var movedFrom: [Int: (rect: CGRect, at: Date)] = [:]
  /// Labels gone from the drawing, and when, to say when they show again.
  private var hidden: [Int: (words: String, at: Date)] = [:]
  private var firstSeen: [Int: Date] = [:]
  /// Peaks held with no label drawn yet, by their numbers: where and when each came, and when its wait was last said.
  private var undrawn: [Int: (column: Int, at: Date, said: Date?)] = [:]
  /// How late a label may come and go unsaid, and how long a label still undrawn waits between lines saying so.
  static let lateAfter: TimeInterval = 0.25
  static let stillWaitingEvery: TimeInterval = 5
  /// When what's held began: another start (Clear Peaks, another span) starts the record over.
  private var since: Date?

  #if DEBUG
    private let trace: FileHandle? = {
      guard let path = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LABEL_TRACE"] else { return nil }
      FileManager.default.createFile(atPath: path, contents: nil)
      return FileHandle(forWritingAtPath: path)
    }()
  #endif

  /// How long a drawing of the labels held the main thread (debug builds' trace, as a line of its own).
  func shown(seconds: Double) {
    #if DEBUG
      trace?.write(Data(String(format: "SHOW %.1f\n", seconds * 1000).utf8))
    #endif
  }

  /// Clear Peaks, another span: what's drawn next isn't a move.
  func startOver() {
    last = nil
    movedFrom = [:]
    hidden = [:]
    firstSeen = [:]
    undrawn = [:]
  }

  /// A drawing's labels: `places` and `forms` for `state`'s peaks, `dim` those waiting for their sounds, `leaving`
  /// how many labels leaving the layout kept clear of.
  func drew(
    _ state: PeakHold.State, places: [PeakLabels.Place], forms: [PeakLabels.Form], words: [String], dim: Set<Int>,
    leaving: Int, layout: Layout, scale: CGFloat = 1, now: Date = LabelFlight.now()
  ) {
    if since != state.since {
      since = state.since
      startOver()
    }
    var labels: [Int: Label] = [:]
    for (k, peak) in state.peaks.enumerated() where k < places.count && k < forms.count && places[k].rect != .zero {
      if firstSeen[peak.number] == nil { firstSeen[peak.number] = now }
      labels[peak.number] = Label(
        rect: places[k].rect, form: forms[k], column: peak.column, row: peak.row,
        words: words[k].replacingOccurrences(of: "\n", with: " "), dim: dim.contains(peak.number),
        since: firstSeen[peak.number] ?? now)
    }
    noteWaits(state, drawn: labels, words: words, now: now)
    #if DEBUG
      if layout.waiting { Self.waitingDrawings += 1 }
    #endif
    let inputs = Inputs(
      scale: state.scale, graph: (state.graph.left, state.graph.right, state.graph.top, state.graph.bottom),
      words: Set(state.words), leaving: leaving, labels: labels, time: now, points: scale)
    #if DEBUG
      if let trace {
        let items = state.peaks.indices.compactMap { k -> String? in
          guard let label = labels[state.peaks[k].number] else { return nil }
          let r = label.rect
          let box = "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width))x\(Int(r.height))"
          return "\(state.peaks[k].number)@\(label.column),\(label.row)=\(box),\(label.form)\(label.dim ? ",dim" : "")"
        }
        let line =
          String(
            format: "%.3f levels=%@ words=%d leaving=%d cached=%d waiting=%d waited=%.1f cut=0 ms=%.1f ",
            now.timeIntervalSinceReferenceDate, Self.levels(state.scale), state.words.count, leaving,
            layout.cached ? 1 : 0, layout.waiting ? 1 : 0, layout.waited * 1000, layout.seconds * 1000)
          + items.joined(separator: " ") + "\n"
        trace.write(Data(line.utf8))
      }
    #endif
    // A drawing while a layout is under way shows the labels as they were: what changed is said against the last
    // drawing laid out, as the layout's drawing comes (said against the waiting one, it read "nothing else changed").
    defer { if !layout.waiting || Self.againstWaiting { last = inputs } }
    guard let last, !layout.cached else { return }
    // The picture scaled (the window resized, the labels' room): a label at another place in points isn't a move.
    guard last.points == scale else { return }
    let changed = Self.changes(from: last, to: inputs, layout: layout)
    // A number goes to another peak when its peak goes and a new one comes: that's a label hiding and another
    // showing, not a move (as `PeakHold` keeps a number on a peak within a fiftieth of the graph's width).
    let near = max(3, (state.graph.right - state.graph.left) / 50)
    for (number, label) in labels {
      if let before = last.labels[number], abs(before.column - label.column) > near {
        hidden[number] = nil
        Self.say("\(before.words) hides and \(label.words) shows, a new peak taking its number: \(changed)")
        continue
      }
      guard let before = last.labels[number] else {
        if let refused = layout.far[number] {
          Self.say("\(label.words) placed away from its peak, new: \(refused)")
        }
        if let gone = hidden.removeValue(forKey: number) {
          let away = now.timeIntervalSince(gone.at)
          Self.say(String(format: "%@ shows again after %.1f s: %@", label.words, away, changed))
        }
        continue
      }
      let distance = hypot(label.rect.midX - before.rect.midX, label.rect.midY - before.rect.midY)
      guard distance > max(label.rect.height, before.rect.height) else {
        if label.dim, !before.dim { Self.say("\(label.words) dims, waiting for a sound again: \(changed)") }
        continue
      }
      var why = changed
      if before.column != label.column || before.row != label.row {
        why += "; its peak moved (\(before.column),\(before.row) → \(label.column),\(label.row))"
      }
      if before.form != label.form { why += "; form \(before.form) → \(label.form)" }
      if before.dim != label.dim { why += label.dim ? "; now waiting for its sound" : "; its sound played" }
      if let spot = layout.left[number] {
        why +=
          spot == "home"
          ? "; the spot it left was still clean, and it came right by its peak"
          : spot == "clean" ? "; the spot it left was still clean" : "; the spot it left: \(spot)"
      }
      if let refused = layout.far[number] { why += "; by its peak, \(refused)" }
      if layout.fresh.contains(number) {
        why += "; laid out afresh, no place of before (new, or its peak moved further than its number keeps)"
      }
      let age = now.timeIntervalSince(label.since)
      let heights = distance / max(label.rect.height, 1)
      var back = ""
      if let out = movedFrom[number], now.timeIntervalSince(out.at) <= 5,
        hypot(label.rect.midX - out.rect.midX, label.rect.midY - out.rect.midY) <= label.rect.height
      {
        back = String(format: " back to where it was %.1f s ago,", now.timeIntervalSince(out.at))
        movedFrom[number] = nil
      } else {
        movedFrom[number] = (before.rect, now)
      }
      let path = "\(Int(before.rect.midX)),\(Int(before.rect.midY)) → \(Int(label.rect.midX)),\(Int(label.rect.midY))"
      Self.say(
        String(format: "%@ moved %.1f heights%@ (%@, shown %.1f s): %@", label.words, heights, back, path, age, why))
    }
    for (number, before) in last.labels where labels[number] == nil {
      hidden[number] = (before.words, now)
      let hold = state.left[number].map { "the hold: \($0); " } ?? ""
      Self.say("\(before.words) hides: \(hold)\(changed)")
    }
    hidden = hidden.filter { now.timeIntervalSince($0.value.at) < 600 }
    movedFrom = movedFrom.filter { now.timeIntervalSince($0.value.at) <= 5 }
  }

  /// The labels pressed for room at the top changed (`PeakOverlay.labelsPressedAtTop`): which, by what they show.
  func pressedAtTop(_ numbers: Set<Int>, in state: PeakHold.State?) {
    let names = (state?.peaks ?? []).filter { numbers.contains($0.number) }.map { peak in
      peak.frequency.map { String(format: "%.0f MHz", Double($0) / 1e6) } ?? "#\(peak.number)"
    }
    Self.say(
      names.isEmpty
        ? "no label pressed for room at the top"
        : "pressed for room at the top, whole only with the graph's top line higher: " + names.joined(separator: ", "))
  }

  private static func say(_ words: String) {
    log.notice("\(words, privacy: .public)")
    #if DEBUG
      heard?(words)
    #endif
  }
  /// What changed said against a drawing waiting for its layout, as up to 1.8.0 build 929 (a replay's A/B).
  nonisolated(unsafe) static var againstWaiting = false
  /// The time of a drawing: a replay's own clock in tests, else now.
  nonisolated static func now() -> Date {
    #if DEBUG
      if let clock { return clock() }
    #endif
    return Date()
  }
  #if DEBUG
    nonisolated(unsafe) static var clock: (() -> Date)?
    /// How many drawings waited for their layout (a replay's tally).
    nonisolated(unsafe) static var waitingDrawings = 0
    /// Each line as it's said (a replay's tally).
    nonisolated(unsafe) static var heard: ((String) -> Void)?
  #endif

  /// A label may come late, never be missing: each one drawn after its peak came says how long it waited, and one
  /// still undrawn says so every few seconds.
  private func noteWaits(_ state: PeakHold.State, drawn labels: [Int: Label], words: [String], now: Date) {
    let near = max(3, (state.graph.right - state.graph.left) / 50)
    var still: [Int: (column: Int, at: Date, said: Date?)] = [:]
    for (k, peak) in state.peaks.enumerated() {
      let said = k < words.count ? words[k].replacingOccurrences(of: "\n", with: " ") : "#\(peak.number)"
      // Its number gone to another peak: that one's wait starts now.
      let was = undrawn[peak.number].flatMap { abs($0.column - peak.column) <= near ? $0 : nil }
      if labels[peak.number] != nil {
        if let was, now.timeIntervalSince(was.at) >= Self.lateAfter {
          Self.say(String(format: "%@ came in late, %.1f s after its peak", said, now.timeIntervalSince(was.at)))
        }
        continue
      }
      var waiting = was ?? (peak.column, now, nil)
      if now.timeIntervalSince(waiting.at) >= Self.stillWaitingEvery,
        now.timeIntervalSince(waiting.said ?? waiting.at) >= Self.stillWaitingEvery
      {
        Self.say(String(format: "%@ waits for its layout, %.1f s after its peak", said, now.timeIntervalSince(waiting.at)))
        waiting.said = now
      }
      still[peak.number] = waiting
    }
    undrawn = still
  }

  /// The peaks held with no label drawn yet, and how long each has waited (the tests).
  func waiting(now: Date = Date()) -> [Int: TimeInterval] { undrawn.mapValues { now.timeIntervalSince($0.at) } }

  private static func levels(_ scale: GraphScale?) -> String {
    guard let scale else { return "unread" }
    return String(format: "%+.1f/%.3f", scale.level0, scale.perRow)
  }

  /// What changed between two drawings, in words.
  private static func changes(from a: Inputs, to b: Inputs, layout: Layout) -> String {
    var said: [String] = []
    if a.scale != b.scale { said.append("levels \(levels(a.scale)) → \(levels(b.scale))") }
    if a.graph != b.graph { said.append("graph \(a.graph) → \(b.graph)") }
    let wordsIn = b.words.subtracting(a.words).count
    let wordsOut = a.words.subtracting(b.words).count
    if wordsIn + wordsOut > 0 { said.append("the analyzer's words +\(wordsIn) −\(wordsOut)") }
    let new = b.labels.keys.filter { a.labels[$0] == nil }.compactMap { b.labels[$0]?.words }.sorted()
    let gone = a.labels.keys.filter { b.labels[$0] == nil }.compactMap { a.labels[$0]?.words }.sorted()
    if !new.isEmpty { said.append("new labels \(new.joined(separator: ", "))") }
    if !gone.isEmpty { said.append("labels gone \(gone.joined(separator: ", "))") }
    let peaksMoved = b.labels.filter { number, label in
      a.labels[number].map { $0.column != label.column || $0.row != label.row } ?? false
    }.count
    if peaksMoved > 0 { said.append("\(peaksMoved) peaks moved") }
    // A label's words other (its level held higher, its time): another size, so laid out again.
    let reworded = b.labels.filter { number, label in a.labels[number].map { $0.words != label.words } ?? false }.count
    if reworded > 0 { said.append("\(reworded) labels' words changed") }
    if a.leaving != b.leaving { said.append("labels leaving \(a.leaving) → \(b.leaving)") }
    let waiting = b.labels.values.filter(\.dim).count
    if waiting > 0 { said.append("\(waiting) waiting for sounds") }
    let how = String(format: "layout %.0f ms, drawn %.0f ms after it was asked", layout.seconds * 1000, layout.waited * 1000)
    said.append(how)
    // Only where the layout names no reason either (a top without a label come by a label is one).
    if said.count == 1, layout.why == nil { said.insert("nothing else changed", at: 0) }
    if let why = layout.why { said.insert("laid out again for \(why)", at: said.count - 1) }
    return said.joined(separator: "; ")
  }
}
