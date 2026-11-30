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

  /// A hold of `window` seconds (nil: until cleared), its `count` highest peaks.
  public init(window: TimeInterval?, count: Int) {
    hold = LevelHold(window: window)
    self.count = count
  }

  /// A sweep's levels, read at `time` (when the sweep was done), of `span` when that's known. Levels of another span
  /// (another size, or the span said to have changed) start the hold over, as a clear would.
  public mutating func add(_ levels: [Double], at time: Date, span: SweepRange? = nil) {
    guard levels.count > 1 else { return }
    let other = (points.map { $0 != levels.count } ?? false) || (span != nil && self.span != nil && span != self.span)
    if other { clear(at: time) }
    points = levels.count
    if let span { self.span = span }
    reads += 1
    hold.add(levels, at: time)
    let found = hold.peaks(count: count)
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
