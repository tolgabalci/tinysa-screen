import Foundation
import XCTest

@testable import TinySAKit

/// Scenarios: the peak hold, the side list's log and a recording driven through the sequences a person goes
/// through, as the window wires them (`AppDelegate.updatePeakHold`, `clearPeakHold`), with the rules that must hold
/// checked after every step (`ScenarioRig.check`). The screens are a real tinySA Ultra+ ZS406's (902–928 MHz), with
/// bursts drawn into its yellow trace and its own menu, keypad and other span laid over it. A step names what the
/// person or the analyzer did; a broken rule fails with the steps so far, so a random run can be replayed from them.
///
/// What's modelled of the window: Labels and Box keep the hold, None and tinySA Markers turn it off (reset), and back
/// on it starts again (reset). Clear empties the side list and resets the hold. The labels are read on a plain graph
/// (passed as known, as Vision would read them) and not under a menu or a keypad.
final class ScenarioRig {
  enum Mode: String, CaseIterable { case labels, box, markers, none }
  enum Cover: String { case none, menu, keypad, otherSpan }

  enum Step: CustomStringConvertible {
    /// A sweep with these signals: column → the row its top reaches (smaller is stronger).
    case sweep([Int: Int])
    case wait(TimeInterval)
    case cover(Cover)
    case pause(Bool)
    case clear
    case count(Int)
    case window(TimeInterval?)
    case mode(Mode)
    case record(Bool)

    var description: String {
      switch self {
      case .sweep(let s): return "sweep(\(s.keys.sorted().map { "\($0):\(s[$0]!)" }.joined(separator: ",")))"
      case .wait(let t): return "wait(\(t))"
      case .cover(let c): return "cover(.\(c))"
      case .pause(let p): return "pause(\(p))"
      case .clear: return "clear"
      case .count(let n): return "count(\(n))"
      case .window(let w): return "window(\(w.map { "\($0)" } ?? "nil"))"
      case .mode(let m): return "mode(.\(m))"
      case .record(let r): return "record(\(r))"
      }
    }
  }

  // MARK: The screens

  static let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
  /// Where bursts go: 40 columns apart, so two never run into one peak, the last two under where the menu opens.
  static let slots = [50, 90, 130, 170, 210, 250, 290, 330, 370, 420, 455]
  static let menuEdge = 400

  private static let screens: (plain: Snapshot, menu: Snapshot, keypad: Snapshot, other: Snapshot) = {
    (
      try! Fixture.screen("screen-915.png"), try! Fixture.screen("screen-menu.png"),
      try! Fixture.screen("screen-keypad.png"), try! Fixture.screen("screen-2400.png")
    )
  }()

  /// The 915 MHz graph with `signals` drawn into its yellow trace, under `cover`.
  static func screen(_ signals: [Int: Int], cover: Cover) -> Snapshot {
    switch cover {
    case .keypad: return screens.keypad
    case .otherSpan: return screens.other
    case .none, .menu: break
    }
    var out = screens.plain
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for (column, row) in signals {
      for dx in -2...2 { for y in (row + abs(dx) * 12)..<200 { out.pixels[y * out.width + column + dx] = yellow } }
    }
    if cover == .menu {
      for y in 0..<out.height {
        for x in (out.width - 80)..<out.width { out.pixels[y * out.width + x] = screens.menu.pixels[y * out.width + x] }
      }
    }
    return out
  }

  // MARK: The rig

  let hold = PeakHold(readsLabels: false)
  private(set) var log = PeakLog()
  private(set) var now = Date(timeIntervalSinceReferenceDate: 100_000)
  private(set) var mode = Mode.labels
  private(set) var cover = Cover.none
  private var coverBefore = Cover.none
  /// The columns held as Pause was pressed: paused, nothing else is picked up (the same span coming back gives
  /// back what it held, which isn't new).
  private var heldAtPause: Set<Int> = []
  /// The peaks held on the main span as another span came: the hold has them again as the span comes back.
  private var heldOnMainSpan: Set<Int> = []
  private(set) var paused = false
  private(set) var count: Int
  private(set) var window: TimeInterval?
  private(set) var steps: [Step] = []
  /// Told when a rule breaks: the rule, and the steps so far.
  var fail: (String) -> Void
  /// The menu's columns checked against a picture drawn without the hold on menu steps (slow: off for long runs).
  var checksPictures = true
  /// When each slot last had a signal at least as strong as a row, for telling an expiry from a loss.
  private var lastDrawn: [Int: [(row: Int, time: Date)]] = [:]
  private var signals: [Int: Int] = [:]
  private let recorder = FrameRecorder()
  private var recording: (id: UUID, began: Date, settled: Bool)?
  /// Every entry's shown time once it's settled (first seen), by id.
  private var shownTimes: [Int: Date] = [:]
  private var durations: [Int: TimeInterval] = [:]
  /// Times told nothing is held while the hold was on and nothing cleared it.
  private var toldNothing = 0
  /// Whether the step under way may tell the hold has nothing (a reset).
  private var mayTellNothing = false

  /// Sweeps a second apart by default.
  let sweepEvery: TimeInterval = 1

  init(count: Int = 10, window: TimeInterval? = 60, file: StaticString = #filePath, line: UInt = #line) {
    self.count = count
    self.window = window
    fail = { XCTFail($0, file: file, line: line) }
    hold.peakCount = count
    hold.window = window
    hold.onChange = { [unowned self] state, _ in
      if state == nil, !self.mayTellNothing { self.toldNothing += 1 }
      _ = self.log.update(with: state)
      self.recorder.notePeaks(state, at: self.now)
    }
  }

  var held: PeakHold.State? { hold.state }
  private var holdOn: Bool { mode == .labels || mode == .box }

  // MARK: Steps

  /// Runs `steps`, checking every rule after each.
  func run(_ steps: [Step]) {
    for step in steps { self.step(step) }
  }

  func step(_ step: Step) {
    let before = held
    let beforeLog = log
    steps.append(step)
    mayTellNothing = false
    if !step.keepsRecordingComparable { recording?.settled = false }
    switch step {
    case .sweep(let s):
      signals = s
      now = now.addingTimeInterval(sweepEvery)
      feed()
    case .wait(let t):
      // Sweeps go on with the same signals, one a second.
      let end = now.addingTimeInterval(t)
      while now.addingTimeInterval(sweepEvery) <= end {
        let (before, beforeLog) = (held, log)
        now = now.addingTimeInterval(sweepEvery)
        feed()
        check(after: step, before: before, beforeLog: beforeLog, inWait: true)
      }
    case .cover(let c):
      if (c == .otherSpan) != (cover == .otherSpan) { mayTellNothing = true }
      if c == .otherSpan, cover != .otherSpan { heldOnMainSpan = Set(held?.peaks.map(\.column) ?? []) }
      coverBefore = cover
      cover = c
      now = now.addingTimeInterval(sweepEvery)
      feed()
    case .pause(let p):
      guard holdOn else { break }  // Pause is the side list's only while the app's peaks show
      if p, !paused {
        // Paused on another span: what the main span held comes back with it, and isn't picked up.
        heldAtPause = Set(held?.peaks.map(\.column) ?? []).union(cover == .otherSpan ? heldOnMainSpan : [])
      }
      paused = p
      // Pressed between sweeps, as a person does: noted then.
      now = now.addingTimeInterval(0.25)
      hold.pause(p, at: now)
    case .clear:
      mayTellNothing = true
      heldAtPause.removeAll()
      log.clear()
      shownTimes.removeAll()
      hold.reset()
    case .count(let n):
      count = n
      hold.peakCount = n
    case .window(let w):
      window = w
      hold.window = w
    case .mode(let m):
      let wasOn = holdOn
      mode = m
      if wasOn != holdOn {
        mayTellNothing = true
        hold.reset()  // off: nothing; on again: nothing from before it went off
        if !holdOn, paused {
          paused = false
          hold.pause(false, at: now)
        }
      }
    case .record(let on):
      if on, recording == nil {
        recording = (recorder.begin(at: now), now, true)
      } else if !on, let r = recording {
        recording = nil
        if let clip = recorder.end(r.id, at: now) { checkRecording(clip, settled: r.settled) }
      }
    }
    if case .wait = step { return }
    check(after: step, before: before, beforeLog: beforeLog, inWait: false)
  }

  private func feed() {
    let screen = Self.screen(signals, cover: cover)
    // What the hold can see: the graph, left of the menu when it's open.
    for (column, row) in signals where cover == .none || cover == .menu && column < Self.menuEdge - 4 {
      var runs = lastDrawn[column] ?? []
      runs.removeAll { $0.row >= row }
      runs.append((row, now))
      lastDrawn[column] = runs
    }
    recorder.add(screen, at: now)
    guard holdOn else { return }
    hold.add(screen, at: now, labels: cover == .none ? Self.scale : nil)
  }

  // MARK: The rules

  private func broke(_ rule: String) {
    let shown = Int(ProcessInfo.processInfo.environment["SCENARIO_TRAIL"] ?? "") ?? 12  // the steps a failure prints
    let trail = steps.suffix(shown).map(\.description).joined(separator: " → ")
    let at = "mode .\(mode), cover .\(cover)\(paused ? ", paused" : ""), count \(count), hold \(window.map { "\(Int($0)) s" } ?? "until cleared")"
    fail("\(rule) [\(at)]\n  after \(steps.count) steps, the last: \(trail)")
  }

  /// The latest time a signal at least as strong as `row` was drawn in a slot near `column`.
  private func lastSeen(near column: Int, row: Int) -> Date? {
    lastDrawn.filter { abs($0.key - column) <= 4 }.flatMap { $0.value }.filter { $0.row <= row + 2 }.map(\.time).max()
  }

  /// The rules, after a step.
  private func check(after step: Step, before: PeakHold.State?, beforeLog: PeakLog, inWait: Bool) {
    let state = held
    // The held line as drawn never dives under itself: a ripple under the flat line at most, or under a labelled
    // peak that's under it (1.8.0: down to the valleys of a peak just off the floor, 18 rows under the line).
    // The flat line is 1 dB under the threshold (`flatRow`).
    if let state, let threshold = state.threshold {
      let flat = PeakHold.flatRow(threshold, in: state)
      let lowest = ([flat] + state.peaks.map(\.row)).max()! + PeakHold.rows(1, in: state)
      if let deepest = PeakHold.lineRows(of: state).compactMap({ $0 }).max(), deepest > lowest {
        broke("the held line dives to row \(deepest), under the line's \(flat) and its peaks")
      }
    }
    // The side list follows the hold: what's held with its frequency, level and time has a held row.
    if let state, state.scale != nil {
      for peak in state.peaks where peak.frequency != nil && peak.level != nil && peak.time != nil {
        let row = log.row(forLabel: peak.number).map { abs($0.column - peak.column) <= 4 } ?? false
        if !row { broke("peak \(peak.number) at column \(peak.column) is held but the side list has no held row for it") }
      }
    }
    // Labels carry their full text: a held peak whose span is known has its megahertz and level, not its time alone.
    if let state, state.scale != nil {
      for peak in state.peaks where !peak.byHand {
        let words = peak.label(hours24: true, unit: nil)
        if peak.frequency == nil || peak.level == nil || words.count < 3 {
          broke("peak \(peak.number) at column \(peak.column) is labelled \(words) with the span known")
        }
      }
    }
    // A menu over the same graph leaves the span known, so the labels and the side list carry on.
    if cover == .menu, coverBefore != .otherSpan || !isCover(step), let state, !state.peaks.isEmpty,
      before?.scale != nil, state.scale == nil
    {
      broke("the span went unknown under the tinySA's menu, \(state.peaks.count) peaks held")
    }
    // Labels keep their text: a peak that had its megahertz keeps them while it's held, the same span on the screen.
    if let before, let state, !isClear(step), !isCover(step) || cover == .menu || cover == .none, cover != .otherSpan {
      for peak in state.peaks where peak.frequency == nil {
        if before.peaks.contains(where: { abs($0.column - peak.column) <= 4 && $0.frequency != nil }) {
          broke("peak \(peak.number) at column \(peak.column) lost its megahertz on \(step): its label is its time alone")
        }
      }
    }
    // Nothing outlives its hold time: a peak's level goes once nothing as strong came for longer than Peak hold time.
    // Under a keypad or another span the analyzer sweeps none of it: what expires does at the graph's next sweep.
    if let window, let state, holdOn, cover == .none || cover == .menu {
      for peak in state.peaks where !peak.byHand {
        guard let seen = lastSeen(near: peak.column, row: peak.row) else { continue }
        if now.timeIntervalSince(seen) > window + 2 {
          broke(
            "peak \(peak.number) at column \(peak.column) (row \(peak.row)) still held \(Int(now.timeIntervalSince(seen))) s "
              + "after a signal that strong was last there, with Peak hold time \(Int(window)) s")
        }
      }
    }
    // No more peaks than the count.
    if let state, state.peaks.filter({ !$0.byHand }).count > count {
      broke("\(state.peaks.count) peaks held with Number of peaks at \(count)")
    }
    // Rows never vanish, except by Clear, or by joining another (a wideband signal's pieces, its id in that row's
    // `joined`).
    let gone = Set(beforeLog.entries.map(\.id)).subtracting(log.entries.map(\.id))
      .subtracting(log.entries.flatMap(\.joined))
    if !gone.isEmpty, !isClear(step) { broke("the side list lost rows \(gone.sorted()) on \(step)") }
    // Shown times never change, from the row's first showing.
    for entry in log.entries {
      let first = entry.shownTime
      if let known = shownTimes[entry.id], known != first {
        broke("row \(entry.id)'s time moved from \(known.timeIntervalSince(now)) to \(first.timeIntervalSince(now)) s")
      }
      shownTimes[entry.id] = first
      // A row's duration never goes backwards: it holds steady, and grows while its signal is seen.
      if let duration = entry.duration {
        if let known = durations[entry.id], duration < known - 1e-9 {
          broke("row \(entry.id)'s duration went back from \(known) to \(duration) s")
        }
        durations[entry.id] = duration
      }
    }
    // A label and its row give the same time, when the signal began.
    if let state = log.timed(state), mode == .labels || mode == .box {
      for peak in state.peaks where !peak.byHand {
        guard let time = peak.time, let row = log.row(forLabel: peak.number) else {
          continue
        }
        let (label, listed) = (PeakHold.clock(time, hours24: true), PeakHold.clock(row.shownTime, hours24: true))
        if label != listed { broke("peak \(peak.number)'s label says \(label) and its row \(listed)") }
      }
    }
    // No two rows for one signal: the same frequency and level shown by rows whose times overlap, from when each
    // began to its last sighting (now, while it's held). A signal that went and came back is a row of its own.
    var shown: [String: [PeakLog.Entry]] = [:]
    for entry in log.entries {
      let key = "\(entry.megahertz) \(entry.dBm)"
      let span = Self.lasting(entry, now: now)
      for other in shown[key] ?? [] {
        let was = Self.lasting(other, now: now)
        guard span.lowerBound <= was.upperBound, was.lowerBound <= span.upperBound else { continue }
        broke(
          "rows \(other.id) and \(entry.id) are the same signal: \(key) at "
            + "\(PeakHold.clock(other.shownTime, hours24: true)) and \(PeakHold.clock(entry.shownTime, hours24: true)) "
            + "(held \(other.held), \(entry.held); numbers \(other.number), \(entry.number))")
      }
      shown[key, default: []].append(entry)
    }
    // Told nothing is held only by Clear, a mode that turns the hold off, or another span.
    if toldNothing > 0 {
      broke("the hold said nothing is held \(toldNothing) times on \(step)")
      toldNothing = 0
    }
    if let before { checkLosses(before: before, after: state, step: step, inWait: inWait) }
    // Paused: no new peak picked up.
    if paused, let state {
      for peak in state.peaks where !peak.byHand {
        if !heldAtPause.contains(where: { abs($0 - peak.column) <= 4 }) {
          broke("paused, but peak \(peak.number) at column \(peak.column) was picked up")
        }
      }
    }
    // Nothing drawn over the tinySA's menu.
    if checksPictures, cover == .menu, let state, !inWait { checkMenu(state) }
  }

  private func isCover(_ step: Step) -> Bool {
    if case .cover = step { return true }
    return false
  }

  private func isClear(_ step: Step) -> Bool {
    if case .clear = step { return true }
    return false
  }

  /// Held peaks are lost only by Clear, a span or mode change, their time running out, a lowered count, or stronger
  /// peaks taking their place when the count is full.
  private func checkLosses(before: PeakHold.State, after: PeakHold.State?, step: Step, inWait: Bool) {
    switch step {
    case .clear: return
    case .mode: return  // checked by what the window does: off is nothing, on again starts over
    case .cover(let c) where c == .otherSpan || coverBefore == .otherSpan: return
    default: break
    }
    if before.scale != nil, after?.scale == nil, cover == .otherSpan { return }
    let now = self.now
    for peak in before.peaks where !peak.byHand {
      let still = after?.peaks.contains { abs($0.column - peak.column) <= 4 } ?? false
      if still { continue }
      // Its time ran out: no signal as strong in its place for the hold time.
      if let window, let seen = lastSeen(near: peak.column, row: peak.row), now.timeIntervalSince(seen) >= window - 1 {
        continue
      }
      // Still held, but the rule no longer labels it: a stronger peak raised the bar (`PeakRule.bar`).
      if let after, Self.heldStill(peak, in: after),
        !PeakHold.peaks(in: after, count: PeakHold.mostPeaks, rule: hold.rule).contains(where: {
          abs($0.column - peak.column) <= 4
        })
      {
        continue
      }
      // Fewer peaks asked for.
      if case .count(let n) = step, n < before.peaks.count { continue }
      // The count full of peaks at least as strong.
      if let after, after.peaks.count >= count, after.peaks.allSatisfy({ $0.row <= peak.row + 3 }) { continue }
      broke(
        "peak \(peak.number) at column \(peak.column) (row \(peak.row)) was lost on \(step) "
          + "with \(after?.peaks.count ?? 0) held, Number of peaks \(count), hold time \(window.map { "\($0)" } ?? "until cleared")")
    }
  }

  /// Whether `peak`'s level is still in `state`'s held rows, at its column.
  static func heldStill(_ peak: PeakHold.Peak, in state: PeakHold.State) -> Bool {
    let i = peak.column - state.graph.left
    guard state.rows.indices.contains(i), let row = state.rows[i] else { return false }
    return row <= peak.row + 2
  }

  /// A still drawn with the hold over the menu has the menu's own pixels in the menu's columns.
  private func checkMenu(_ state: PeakHold.State) {
    let screen = Self.screen(signals, cover: .menu)
    let plain = GIFOptions(scale: 1, showsDate: false, showsTime: false)
    var options = plain
    options.peaks = PeakLook(readouts: mode == .box ? .box : .labels)
    let over = GIF.still(screen, caption: Caption(clock: now), options: options, peaks: state)
    let bare = GIF.still(screen, caption: Caption(clock: now), options: plain, peaks: nil)
    let (a, b) = (over, bare)
    let edge = Self.menuEdge * a.width / screen.width
    var covered = 0
    for y in 0..<min(a.height, b.height) {
      for x in edge..<a.width where a.pixels[y * a.width + x] != b.pixels[y * b.width + x] { covered += 1 }
    }
    if covered > 0 { broke("\(covered) pixels of the menu were drawn over by the hold (\(mode))") }
  }

  /// A recording made with no setting changed meanwhile ends holding the peaks the window holds.
  private func checkRecording(_ clip: Clip, settled: Bool) {
    guard settled, holdOn, let state = held, state.scale != nil else { return }
    let replayed = clip.peaksReplayed(window: window, fresh: false, count: count)
    guard let last = replayed.peaks(at: now) ?? replayed.peaks(at: now.addingTimeInterval(-0.001)) else {
      return broke("the recording holds nothing at its end while the window holds \(state.peaks.count) peaks")
    }
    let window = Set(state.peaks.compactMap(\.frequency))
    let gif = Set(last.peaks.compactMap(\.frequency))
    if window != gif {
      broke(
        "the recording's peaks at its end differ from the window's: window \(window.sorted()), GIF \(gif.sorted())")
    }
  }
}

extension ScenarioRig.Step {
  /// Whether a recording under way can still be compared with the window at its end.
  var keepsRecordingComparable: Bool {
    switch self {
    case .sweep, .wait, .record, .pause, .cover(.none), .cover(.menu): return true
    default: return false
    }
  }
}

/// A seeded generator, so a random run can be replayed from its seed.
struct SplitMix64: RandomNumberGenerator {
  private var state: UInt64
  init(seed: UInt64) { state = seed }
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

extension ScenarioRig {
  /// The side list's rows for the rig's signals: the 915 MHz picture's own signal at column 460 has a row of its own.
  var signalRows: [PeakLog.Entry] { log.entries.filter { abs($0.column - 460) > 3 } }

  /// A row's stretch of time: from when its signal began to its last sighting, or now while it's seen.
  static func lasting(_ entry: PeakLog.Entry, now: Date) -> ClosedRange<Date> {
    let start = entry.shownTime
    let seen = max(entry.lastSeen ?? start, start.addingTimeInterval(entry.duration ?? 0))
    return start...max(start, entry.present ? now : seen)
  }
}

