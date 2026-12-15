import Foundation

/// A recording's peaks from the levels themselves: each sweep's `data 2` levels as they were read (by any program: they
/// are the analyzer's own), held as `LevelHold` holds them, numbered as the screen's hold numbers its peaks (a peak keeps
/// its number while it's held, a few points away at most; a new one takes the lowest number free), and tallied as a
/// recording's peaks are (`PeakTally`: every peak, when it came into the hold and left it, its highest level). Its
/// frequencies and levels are exact, where the screen's are read off pixels. A sweep point stands for its frequency
/// until the span is known (`tally(span:end:)`).
public struct LevelPeaks: Sendable {
  /// Sweeps' levels read so far.
  public private(set) var reads = 0
  /// Points a sweep: the latest read's.
  public private(set) var points: Int?
  /// The span the latest reads were of, when the analyzer said it.
  public private(set) var span: SweepRange?
  private var hold: LevelHold
  private var tally = PeakTally()
  private var numbered: [(number: Int, column: Int)] = []
  private let count: Int
  private let rule: PeakRule

  /// A hold of `window` seconds (nil: until cleared), its `count` highest peaks by `rule`.
  public init(window: TimeInterval?, count: Int, rule: PeakRule = .standard) {
    hold = LevelHold(window: window)
    self.count = count
    self.rule = rule
  }

  /// A sweep's levels, read at `time` (when the sweep was done), of `span` when that's known. Levels of another span
  /// (another size, or the span said to have changed) start the hold over, as a clear would.
  public mutating func add(_ levels: [Double], at time: Date, span: SweepRange? = nil, floorAtMost: Double? = nil) {
    guard levels.count > 1 else { return }
    hold.floorAtMost = floorAtMost
    let other = (points.map { $0 != levels.count } ?? false) || (span != nil && self.span != nil && span != self.span)
    if other { clear(at: time) }
    points = levels.count
    if let span { self.span = span }
    reads += 1
    hold.add(levels, at: time)
    let found = hold.peaks(count: count, rule: rule)
    let numbers = PeakHold.numbers(for: found.map(\.point), keeping: numbered, width: levels.count)
    numbered = found.indices.map { (numbers[$0], found[$0].point) }
    // The hold as the screen's would be, a point a column: a point stands for its frequency until the span is known.
    let peaks = found.indices.map { k in
      PeakHold.Peak(
        number: numbers[k], column: found[k].point, row: 0, frequency: Int64(found[k].point), level: found[k].level,
        time: found[k].at)
    }
    let state = PeakHold.State(
      graph: Graph(left: 0, right: levels.count, top: 0, bottom: 0, gridRows: []), rows: [],
      scale: GraphScale(level0: 0, perRow: -0.01, start: 0, stop: Int64(levels.count - 1)), peaks: peaks,
      since: tally.clears.last ?? time, window: hold.window)
    tally.add(state, at: time)
  }

  /// Cleared at `time` (clear-peaks): the peaks held so far leave the hold, those after are a new segment's.
  public mutating func clear(at time: Date) {
    if reads > 0 { tally.add(nil, at: time) }
    hold.clear()
    numbered = []
  }

  /// Every peak, its frequency the span's for its point, those still held held until `end`; and when it was cleared.
  public func tally(span: SweepRange, end: Date) -> (entries: [PeakTally.Entry], clears: [Date]) {
    var tally = self.tally
    tally.end(at: end)
    let points = Int64(max((span.points ?? points ?? 2) - 1, 1))
    let entries = tally.entries.map { entry -> PeakTally.Entry in
      var entry = entry
      entry.frequency = span.start + ((span.stop - span.start) * entry.frequency + points / 2) / points
      return entry
    }
    return (entries, tally.clears)
  }

  /// How finely the levels resolve frequencies (a point's step) and levels (the analyzer gives hundredths of a dB).
  public static func resolution(of span: SweepRange, points: Int) -> Resolution {
    Resolution(hertz: (span.stop - span.start) / Int64(max((span.points ?? points) - 1, 1)), decibels: 0.01)
  }
}

/// A recording's levels from the reads (`data 2`) of the sweeps it shows: those whose drawing ended after it began
/// and by its end (`Session.sweepsShown`), the one being drawn as it began among them, any over before it began not.
/// A sweep it shows counts as read only once its levels are here, so its peaks from the levels are those of exactly
/// the sweeps it shows, and a sweep it shows whose levels didn't come in time (or at all) is unread.
struct ShownLevels: Sendable {
  private(set) var peaks: LevelPeaks
  /// The sweeps whose levels it holds.
  private(set) var held = Set<Int>()
  /// The sweep counted before it began (`Session.sweepsSeen`): the one being drawn as it began, or one over already.
  let first: Int
  /// When it began: nil until `begin` (its levels handler taken before then, so that none comes in between; what's
  /// heard meanwhile waits).
  private(set) var began: Date?
  private var stopped = false
  /// In order: levels heard, and clears, waiting to be taken.
  private var waiting: [Waiting] = []

  struct Heard: Sendable {
    let sweep: Int
    let levels: [Double]
    let done: Date
    let span: SweepRange?
  }

  private enum Waiting: Sendable {
    case heard(Heard)
    case clear(Date)

    var isLevels: Bool {
      if case .heard = self { return true }
      return false
    }
  }

  init(first: Int, began: Date? = nil, window: TimeInterval?, count: Int, rule: PeakRule = .standard) {
    self.first = first
    self.began = began
    peaks = LevelPeaks(window: window, count: count, rule: rule)
  }

  /// It began at `time`: what was heard since its handler was taken is decided now.
  mutating func begin(at time: Date, firstEnded: Date?) {
    began = time
    settle(firstEnded: firstEnded)
  }

  /// A sweep's levels, read (`done`: when it was done). `firstEnded`: when the first sweep's drawing ended, if that's
  /// noted yet.
  mutating func heard(_ levels: [Double], done: Date, span: SweepRange?, sweep: Int, firstEnded: Date?) {
    guard sweep >= first else { return }  // over before it began
    waiting.append(.heard(Heard(sweep: sweep, levels: levels, done: done, span: span)))
    settle(firstEnded: firstEnded)
  }

  /// Its peaks cleared at `time` (`clear-peaks`): after the levels heard before it, once those are taken.
  mutating func clear(at time: Date, firstEnded: Date?) {
    waiting.append(.clear(time))
    settle(firstEnded: firstEnded)
  }

  /// Stopped: levels that come from now on (reads on their way) wait for `finish` to say whether it shows their sweep.
  mutating func stop() { stopped = true }

  /// Done: what's still waiting taken in order, levels where it shows their sweep (`shown`: the sweeps it shows, as
  /// the session counted them at its end, in order). Levels of another span than those it holds are none of its,
  /// whatever sweep they're numbered (a read the paused way after `record` put its span back takes the latest counted
  /// sweep's number). The sweeps it shows whose levels it doesn't hold: unread.
  mutating func finish(shown: [Int]) -> [Int] {
    let showing = Set(shown)
    for next in waiting {
      switch next {
      case .clear(let time):
        peaks.clear(at: time)
      case .heard(let heard):
        if let span = heard.span, let held = peaks.span, span != held { continue }
        if showing.contains(heard.sweep) { hold(heard) }
      }
    }
    waiting = []
    return shown.filter { !held.contains($0) }
  }

  /// What's waiting, in order, once it has begun. A sweep counted after it began is one it shows: its drawing began
  /// after it began, and its levels come once that drawing is over, so before it stopped. The first one is when its
  /// drawing ended after it began, as noted once a later sweep's levels come: a drawing the Mac paused reading inside
  /// is closed by the pause and opened again by its rest, its end noted anew as it's over, before the next drawing
  /// begins (a clear in between waits behind it, its end maybe not noted anew yet). Its end not noted even then, it
  /// was being drawn as it began. Once stopped, `finish` decides.
  private mutating func settle(firstEnded: Date?) {
    guard let began, !stopped else { return }
    while let next = waiting.first {
      switch next {
      case .clear(let time):
        peaks.clear(at: time)
      case .heard(let heard):
        if heard.sweep > first {
          hold(heard)
        } else if !waiting.dropFirst().contains(where: \.isLevels) {
          return  // the first waits for a later sweep's levels
        } else if let ended = firstEnded {
          if ended > began { hold(heard) }
        } else {
          hold(heard)
        }
      }
      waiting.removeFirst()
    }
  }

  private mutating func hold(_ heard: Heard) {
    peaks.add(heard.levels, at: heard.done, span: heard.span)
    held.insert(heard.sweep)
  }
}
