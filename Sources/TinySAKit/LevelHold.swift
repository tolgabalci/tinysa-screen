import Foundation

/// The peaks of sweeps read as numbers (`data 2`: each sweep's levels in dBm, one a point), held as tinySA Screen holds
/// the screen's: each point's highest level until cleared, or over the last `window` seconds; a peak is judged by the
/// screen's own rules (`PeakHold.peaks`) on the levels themselves, so its frequency and level are exact rather than
/// read off pixels.
public struct LevelHold: Sendable {
  /// Seconds each level holds (nil: until cleared).
  public var window: TimeInterval?
  /// The span the levels are of, for each point's frequency.
  public var span: SweepRange?
  /// The screen's bottom line, in dBm, from its reference level and scale: once the floor has risen, it goes no higher
  /// than halfway from it to the highest level held, as the window's hold has it (`PeakHold.noiseRow`). Nil, with no
  /// reading of them: the held levels' median.
  public var bottomLevel: Double?
  /// The latest sweep's levels, the floor the hold started from.
  private var live: [Double] = []
  private var held: [Double] = []
  private var heldAt: [Date] = []
  /// Each second's highest levels, or each stretch of seconds' for a long period (`HoldBuckets`), when they fade
  /// (`window`).
  private var seconds: [(second: Int, levels: [Double], at: [Date])] = []

  /// How many buckets the levels are in (for tests: a long period's stay few).
  var bucketCount: Int { seconds.count }

  public init(window: TimeInterval? = nil, span: SweepRange? = nil) {
    self.window = window
    self.span = span
  }

  /// A sweep's levels, read at `time`. A sweep of another size (the span's points changed) starts the hold over.
  public mutating func add(_ levels: [Double], at time: Date) {
    guard !levels.isEmpty else { return }
    if !held.isEmpty, held.count != levels.count { clear() }
    live = levels
    if let window {
      let second = Int(time.timeIntervalSinceReferenceDate.rounded(.down))
      let key = HoldBuckets.key(time, window: window)
      if let last = seconds.last, last.second == key {
        var merged = last
        for i in levels.indices where levels[i] > merged.levels[i] {
          merged.levels[i] = levels[i]
          merged.at[i] = time
        }
        seconds[seconds.count - 1] = merged
      } else {
        seconds.append((key, levels, Array(repeating: time, count: levels.count)))
      }
      seconds.removeAll { Double(second - $0.second) >= window }
      held = seconds[0].levels
      heldAt = seconds[0].at
      for bucket in seconds.dropFirst() {
        for i in bucket.levels.indices where bucket.levels[i] > held[i] {
          held[i] = bucket.levels[i]
          heldAt[i] = bucket.at[i]
        }
      }
      return
    }
    if held.isEmpty {
      held = levels
      heldAt = Array(repeating: time, count: levels.count)
      return
    }
    for i in levels.indices where levels[i] > held[i] {
      held[i] = levels[i]
      heldAt[i] = time
    }
  }

  public mutating func clear() {
    held = []
    heldAt = []
    seconds = []
    live = []
  }

  /// Each point's held level.
  public var levels: [Double] { held }

  /// The held peaks, highest first, at most `count`, by `rule`: each with its point, frequency (with the span known),
  /// level and when that level came.
  public func peaks(count: Int, rule: PeakRule = .standard)
    -> [(point: Int, frequency: Int64?, level: Double, at: Date)]
  {
    Self.peaks(in: held, count: count, rule: rule, live: live, bottomLevel: bottomLevel).map { point in
      (point, frequency(of: point), held[point], heldAt[point])
    }
  }

  /// The frequency of a point of the span, in hertz.
  public func frequency(of point: Int) -> Int64? {
    guard let span else { return nil }
    let points = span.points ?? held.count
    guard points > 1 else { return span.start }
    return span.start + Int64((Double(span.stop - span.start) * Double(point) / Double(points - 1)).rounded())
  }

  /// The screen's rules on levels (`PeakHold.peaks`, there on pixel rows): a top (the first of a flat one, no higher
  /// point beside it) at least the rule's minimum height above the valleys around it (the lowest ground on each side
  /// before higher ground; a side that reaches the edge doesn't hold it down; ground as high on the left counts as
  /// higher, so of tops of one level with only a small dip between them the first is the peak) and above the median
  /// level (the noise, the floor), and the rule's relative height of the way up to the strong peaks (`PeakRule`). Once the floor has
  /// risen, the median `PeakHold.floorRisen` dB or more over the `live` sweep's, it goes no higher than halfway from
  /// `bottomLevel` (the screen's bottom line) to the highest level, as on the screen: an RFID reader's inventory held
  /// for minutes fills its band, the median was the bursts' own level, and no peak stood over it (1.8.0). The points of
  /// the highest, highest first, at most `count`.
  public static func peaks(
    in levels: [Double], count: Int, rule: PeakRule = .standard, live: [Double] = [], bottomLevel: Double? = nil
  ) -> [Int] {
    guard count > 0, !levels.isEmpty else { return [] }
    let prominence = rule.minimum
    let sorted = levels.sorted()
    let median = sorted[levels.count / 2]
    var noise = median
    if let bottomLevel, let highest = sorted.last, !live.isEmpty,
      median - live.sorted()[live.count / 2] >= PeakHold.floorRisen
    {
      noise = min(median, (bottomLevel + highest) / 2)
    }
    var found: [Int] = []
    for i in levels.indices {
      let level = levels[i]
      if i > 0, levels[i - 1] >= level { continue }
      if i + 1 < levels.count, levels[i + 1] > level { continue }
      var leftValley = level
      var leftOpen = true
      var j = i - 1
      while j >= 0 {
        if levels[j] >= level {
          leftOpen = false
          break
        }
        leftValley = min(leftValley, levels[j])
        j -= 1
      }
      var rightValley = level
      var rightOpen = true
      j = i + 1
      while j < levels.count {
        if levels[j] > level {
          rightOpen = false
          break
        }
        rightValley = min(rightValley, levels[j])
        j += 1
      }
      let base =
        leftOpen && rightOpen
        ? min(leftValley, rightValley) : leftOpen ? rightValley : rightOpen ? leftValley : max(leftValley, rightValley)
      guard level - base >= prominence, level - noise >= prominence else { continue }
      found.append(i)
    }
    // The bar over the tops as found, as on the screen's pixels (`PeakHold.peaks`), where tops a label would show
    // alike are joined only after.
    let highest = found.sorted { levels[$0] > levels[$1] }
    let bar = rule.bar(over: highest.map { levels[$0] - noise })
    return Array(highest.filter { levels[$0] - noise >= bar }.prefix(count))
  }

  /// A `data` reply's levels: one number a line (or a space between), dBm.
  public static func levels(_ reply: String) -> [Double]? {
    let numbers = reply.split(whereSeparator: { $0 == " " || $0.isNewline }).map { Double($0) }
    guard !numbers.isEmpty, numbers.allSatisfy({ $0 != nil }) else { return nil }
    return numbers.compactMap { $0 }
  }
}
