import Foundation

/// A quiet spell on the analyzer's live trace, waited for before a recording that starts clean (`cleanStart`): sweeps
/// one after another, for some seconds, with no signal in any of them. The levels are each sweep's own (`data 2`, Trace
/// 1), never Trace 2's held ones, whose decay fades only slowly. A signal is a point at or above a level when one is
/// given, else one `margin` dB or more above the sweep's noise floor, its median level, so the wait adapts to the
/// span, the RBW and the reference level with nothing to set.
public struct QuietSpell: Sendable {
  /// How far above a sweep's noise floor a point is a signal, in dB.
  public static let margin = 15.0
  /// How long a spell lasts unless asked otherwise, and how long one is waited for at most, in seconds. Two seconds is
  /// three quiet sweeps in a row at 902–928 MHz and RBW 300 kHz (a sweep about every second). An RFID reader's
  /// minute-long inventory there left single sweeps without it, 5 of 57 and never two in a row, so no spell came inside
  /// it, and one came 2.6 s after it stopped. A spell of two sweeps would let quiet pairs through.
  public static let seconds: TimeInterval = 2
  public static let longest: TimeInterval = 60

  /// How long the spell must last, and the level a signal reaches (nil: the noise floor and `margin`).
  public let seconds: TimeInterval
  public let below: Double?
  /// When the quiet sweeps one after another began (the first one's start); nil while the latest had a signal.
  public private(set) var since: Date?
  /// How long it has been seen quiet since then, in seconds: the time from the first quiet sweep's start to the last
  /// one's end, less any sweeps gone by unread between them.
  public private(set) var lasted: TimeInterval = 0
  /// The last quiet sweep's end.
  private var lastEnd: Date?

  public init(seconds: TimeInterval = QuietSpell.seconds, below: Double? = nil) {
    self.seconds = seconds
    self.below = below
  }

  /// A sweep's levels, measured from `t0` to `t1`: whether the spell has lasted long enough with it. A sweep with a
  /// signal starts it over. One that came after sweeps gone by unread (`afterUnread`) adds only its own time: what the
  /// reads missed could have held a signal, so it isn't counted as quiet, though what was seen quiet before it still
  /// is. Two quiet sweeps either side of one the reads missed, a reader caught in it, then never make a spell of three
  /// sweeps' time, and reads that fall behind (a busy Mac, fast sweeps) still make one, of the sweeps they saw.
  public mutating func add(_ levels: [Double], from t0: Date, to t1: Date, afterUnread: Bool = false) -> Bool {
    guard !levels.isEmpty, Self.signal(in: levels, below: below) == nil else {
      since = nil
      lasted = 0
      lastEnd = nil
      return false
    }
    if let lastEnd, !afterUnread {
      lasted += t1.timeIntervalSince(lastEnd)  // the sweep, and the moment between it and the one before
    } else {
      lasted += t1.timeIntervalSince(t0)  // the sweep alone
    }
    since = since ?? t0
    lastEnd = t1
    return lasted >= seconds
  }

  /// A sweep's noise floor: the median of its levels.
  public static func floor(_ levels: [Double]) -> Double {
    let sorted = levels.sorted()
    guard !sorted.isEmpty else { return 0 }
    let middle = sorted.count / 2
    return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
  }

  /// The level a sweep's points stay under for it to be quiet: `below` when given, else its noise floor and `margin`.
  public static func threshold(_ levels: [Double], below: Double?) -> Double {
    below ?? floor(levels) + margin
  }

  /// A sweep's loudest point at or above its threshold, by its place and level; nil for a quiet sweep.
  public static func signal(in levels: [Double], below: Double?) -> (point: Int, level: Double)? {
    let limit = threshold(levels, below: below)
    guard let loudest = levels.indices.max(by: { levels[$0] < levels[$1] }), levels[loudest] >= limit else {
      return nil
    }
    return (loudest, levels[loudest])
  }
}
