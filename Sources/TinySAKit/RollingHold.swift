import Foundation

/// The analyzer's held trace that tinySA Markers keep their peaks on (Trace 2 in Max Hold), let go point by point as
/// tinySA Screen's own hold lets its levels go: a point's level stays until the live trace hasn't come back to it for the
/// Peak hold time, then it's lowered to the highest the live trace reached in that time. The analyzer keeps catching
/// every burst in every sweep (Max Hold), and the app only lowers points, one at a time (`trace 2 value i level`), so a
/// peak lasts its whole hold time wherever it lands and nothing else starts over (a `calc` change would restart every
/// trace, Max Decay too).
///
/// It's a model, fed the live trace from each sweep's picture (`seen`) and the held trace's exact levels when they're
/// read (`exact`, from `data 1`). A level the read has that the pictures missed counts as seen as it's read. Anything a
/// picture can't tell (a point under a menu, a picture whose labels aren't read, pictures missing) counts as the live
/// trace having come back to the held level: a level is let go later rather than sooner. Levels are in the analyzer's
/// unit, decibels (dBm, dBmV or dBµV).
public struct RollingHold: Equatable, Sendable {
  /// How close, in decibels, the live trace must come to a point's held level for that level to count as seen again:
  /// noise near a held level doesn't keep lowering it a little at a time.
  public static let tolerance: Double = 3
  /// How far over the model's level, in decibels, an exact level must be to be one the pictures missed. A picture's
  /// level is a pixel row's, to half a row. Any rise since the last read is one too (`exact`).
  public static let missed: Double = 1
  /// The most points lowered with one sweep's drawing: each takes the analyzer a few milliseconds, and the next sweep
  /// waits for them.
  public static let mostWrites = 64

  /// What a picture says of the live trace at a point.
  public enum Live: Equatable, Sendable {
    /// Drawn at this level.
    case level(Double)
    /// At the graph's top: this level or higher.
    case above(Double)
    /// At the graph's bottom: this level or lower.
    case below(Double)
    /// Not seen (under a menu or a marker's symbol, or the picture couldn't be read).
    case unknown
  }

  /// A point lowered (or put back), and the level written.
  public struct Write: Equatable, Sendable {
    public var point: Int
    public var level: Double

    public init(point: Int, level: Double) {
      self.point = point
      self.level = level
    }

    /// The analyzer's command for it, on trace `trace`: `trace 2 value 17 -95.25`.
    public func command(trace: Int) -> String { "trace \(trace) value \(point) \(String(format: "%.2f", level))" }
  }

  /// How long a level is held: nil (until cleared) lets nothing go. Changed with `hold(for:at:)`.
  public private(set) var window: TimeInterval?
  /// The held trace as the model has it, a level a point; empty until its first exact read.
  public private(set) var held: [Double] = []
  /// When the held trace was last read exactly, and its levels then, with the app's writes since.
  public private(set) var readAt: Date?
  private var lastRead: [Double] = []
  /// When the live trace last came back to each point's held level (within `tolerance`), as far as the model knows:
  /// for the log, how long a level was held before it was lowered (`heldFor`).
  public private(set) var seenAt: [Date] = []
  /// The live trace's highest level at each point, a bucket a second (or a stretch of seconds for a long hold,
  /// `HoldBuckets`): what each point is lowered to, and whether the live trace came back to its level.
  private var buckets: [Bucket] = []
  /// The points written with the latest drawing that lowered any, and their levels: one the live trace reached in that
  /// very sweep (the write went with it, after its levels were in) is put back (`exact`).
  private var lastWrites: [Write] = []
  /// When the latest picture came, and the gaps between pictures as they came (a sweep's time, as drawn).
  private var lastPicture: Date?
  private var gaps: [TimeInterval] = []

  private struct Bucket: Equatable, Sendable {
    var key: Int
    var levels: [Double]
  }

  public init(window: TimeInterval? = nil) {
    self.window = window.flatMap { $0 > 0 ? $0 : nil }
  }

  /// Whether it has the held trace (read exactly once at least).
  public var started: Bool { !held.isEmpty }

  /// Whether points were written since the held trace was last read: the next read checks them (`exact`).
  public var writesToCheck: Bool { !lastWrites.isEmpty }

  /// Points a sweep, as the analyzer last said.
  public var points: Int { held.count }

  /// Everything forgotten: the next exact read starts it again (Clear Peaks, another span, the markers turned off).
  public mutating func clear() {
    held = []
    lastRead = []
    seenAt = []
    buckets = []
    lastWrites = []
    readAt = nil
    lastPicture = nil
    gaps = []
  }

  /// The held trace started over by the app (Clear Peaks: `calc 2 off`, `calc 2 maxh`): the next exact read starts it.
  public mutating func startedOver() { clear() }

  /// A picture of a sweep, at `time`: the live trace at each point (as many as the held trace has; nothing is taken
  /// before the first exact read, nor from a picture of another size). Pictures further apart than three sweeps'
  /// time (3 s at least) left sweeps unseen: the time between counts as the live trace having come back to every level.
  public mutating func seen(_ live: [Live], at time: Date) {
    guard started, live.count == held.count else { return }
    if let last = lastPicture {
      let gap = time.timeIntervalSince(last)
      guard gap >= 0 else { return }
      if gap > longestGap { comeBack(at: time) }
      gaps.append(gap)
      if gaps.count > 8 { gaps.removeFirst() }
    }
    lastPicture = time
    var levels = [Double](repeating: -.infinity, count: held.count)
    for i in held.indices {
      switch live[i] {
      case .level(let level):
        levels[i] = level
        held[i] = max(held[i], level)
      case .above(let top):
        held[i] = max(held[i], top)
        levels[i] = held[i]
      case .below(let bottom):
        levels[i] = min(bottom, held[i])
      case .unknown:
        levels[i] = held[i]
      }
      if levels[i] >= held[i] - Self.tolerance { seenAt[i] = time }
    }
    add(levels, at: time)
  }

  /// Every point counted as seen at its held level at `time`: a picture that showed nothing of the graph (a keypad, the
  /// labels not read), or the live screen off a while.
  public mutating func comeBack(at time: Date) {
    guard started else { return }
    add(held, at: time)
    seenAt = Array(repeating: time, count: held.count)
  }

  /// The longest gap between pictures that leaves no sweep unseen: three sweeps' time as the latest pictures came, 3 s
  /// at least (a slow sweep's pictures come seconds apart).
  var longestGap: TimeInterval {
    guard !gaps.isEmpty else { return 3 }
    return max(3, 3 * gaps.sorted()[gaps.count / 2])
  }

  /// The held trace's exact levels, read at `time` (`data 1`): the model takes them. A level higher than the model's
  /// is one the pictures missed, seen as it's read. Another number of points starts the model again, every level seen
  /// as it's read. The points to put back: written with the latest drawing that lowered any, which the live trace
  /// reached in that same sweep (the write went after its levels were in, so it lowered what it had just caught), to the
  /// level the pictures saw.
  @discardableResult
  public mutating func exact(_ levels: [Double], at time: Date) -> [Write] {
    guard levels.count > 1 else { return [] }
    guard levels.count == held.count else {
      held = levels
      lastRead = levels
      seenAt = Array(repeating: time, count: levels.count)
      buckets = []
      lastWrites = []
      lastPicture = nil
      gaps = []
      add(levels, at: time)
      readAt = time
      return []
    }
    var missedLevels = [Double](repeating: -.infinity, count: levels.count)
    var anyMissed = false
    // Max Hold only rises where the live trace reached the new level: any rise since the last read is a level seen
    // since then, whether a picture showed it or not (on the bench, noise rising 0.5 or 1 dB with no picture showing
    // it was let go a few seconds later). Counted as seen at the read, a little late rather than early.
    let before = lastRead.count == levels.count ? lastRead : held
    for i in levels.indices where levels[i] > held[i] + Self.missed || levels[i] > before[i] + 0.01 {
      missedLevels[i] = levels[i]
      anyMissed = true
      seenAt[i] = time
    }
    held = levels
    lastRead = levels
    if anyMissed { add(missedLevels, at: time) }
    readAt = time
    let highest = highestLevels(at: time)
    let back = lastWrites.compactMap { write -> Write? in
      guard write.point < levels.count, let high = highest?[write.point], high > levels[write.point] + Self.tolerance
      else { return nil }
      return Write(point: write.point, level: high)
    }
    // Kept until they're put back (`wrote`), so a put-back that couldn't go is worked out again at the next read.
    if back.isEmpty { lastWrites = [] }
    return back
  }

  /// The points to lower at `time`: those whose held level the live trace hasn't come back to (within `tolerance`) for
  /// the whole hold time, each to the highest the live trace reached in that time, the most out of date first, at most
  /// `limit`. None for a hold until cleared, or before the hold time has gone by since the model started.
  public func due(at time: Date, limit: Int = mostWrites) -> [Write] {
    guard window != nil, started, let highest = highestLevels(at: time) else { return [] }
    var writes: [(write: Write, by: Double)] = []
    for i in held.indices {
      let high = highest[i]
      guard high.isFinite, held[i] > high + Self.tolerance else { continue }
      writes.append((Write(point: i, level: high), held[i] - high))
    }
    return writes.sorted { $0.by > $1.by }.prefix(limit).map(\.write)
  }

  /// Whether any point is due at `time` (`due`).
  public func anyDue(at time: Date) -> Bool { !due(at: time, limit: 1).isEmpty }

  /// How long point `i`'s level had been held at `time` since the live trace last came back to it (a lowered level's
  /// from when it was written), as far as the pictures and reads tell.
  public func heldFor(_ i: Int, at time: Date) -> TimeInterval? {
    i < seenAt.count ? time.timeIntervalSince(seenAt[i]) : nil
  }

  /// How long the model goes without an exact read at most: a level the pictures missed (a burst while they didn't
  /// come) is found by then, and let go a hold time later. The hold time, 15 s at least; a minute until cleared.
  public var readEvery: TimeInterval { max(15, window ?? 60) }

  /// Whether the held trace should be read exactly at `time`: to start, to check the latest writes, before lowering
  /// points due, and every `readEvery`.
  public func wantsRead(at time: Date) -> Bool {
    guard started, let readAt else { return true }
    return writesToCheck || time.timeIntervalSince(readAt) >= readEvery || anyDue(at: time)
  }

  /// Points written at `time`: the model holds their new levels, each seen as written (the live trace's own highest
  /// of the hold time, or one put back).
  public mutating func wrote(_ writes: [Write], at time: Date) {
    guard !writes.isEmpty else { return }
    for write in writes where write.point < held.count {
      held[write.point] = write.level
      if write.point < lastRead.count { lastRead[write.point] = write.level }
      seenAt[write.point] = time
    }
    lastWrites = writes
  }

  /// The live trace's highest level at each point over the hold time up to `time`; nil without a hold time or before
  /// any picture or read.
  func highestLevels(at time: Date) -> [Double]? {
    guard let window, !buckets.isEmpty else { return nil }
    let second = Int(time.timeIntervalSinceReferenceDate.rounded(.down))
    var highest = [Double](repeating: -.infinity, count: held.count)
    var any = false
    for bucket in buckets where Self.within(bucket.key, second: second, window: window)
      && bucket.levels.count == held.count
    {
      any = true
      for i in highest.indices where bucket.levels[i] > highest[i] { highest[i] = bucket.levels[i] }
    }
    return any ? highest : nil
  }

  /// Whether a bucket (its first second `key`) still counts at `second`: until the hold time has gone by since its
  /// last second, so a level in it is held the whole hold time at least, a bucket's seconds more at most (one second up
  /// to a 10-minute hold).
  static func within(_ key: Int, second: Int, window: TimeInterval) -> Bool {
    Double(second - key) < window + Double(HoldBuckets.seconds(window: window))
  }

  /// Levels seen at `time`, into the bucket for its second (or stretch of seconds); buckets older than the hold time
  /// let go.
  private mutating func add(_ levels: [Double], at time: Date) {
    let key = window.map { HoldBuckets.key(time, window: $0) } ?? 0
    if let last = buckets.last, last.key == key, last.levels.count == levels.count {
      var merged = last.levels
      for i in merged.indices where levels[i] > merged[i] { merged[i] = levels[i] }
      buckets[buckets.count - 1].levels = merged
    } else {
      buckets.append(Bucket(key: key, levels: levels))
    }
    if let window {
      let second = Int(time.timeIntervalSinceReferenceDate.rounded(.down))
      buckets.removeAll { !Self.within($0.key, second: second, window: window) }
    } else if buckets.count > 1 {
      buckets.removeFirst(buckets.count - 1)
    }
  }

  /// Another hold time from `time` (nil or 0: until cleared). The live trace's history was kept for the old one, so
  /// every point counts as seen at its held level now: let go a whole hold time from now at the earliest, as the
  /// window's own hold starts over.
  public mutating func hold(for window: TimeInterval?, at time: Date) {
    let window = window.flatMap { $0 > 0 ? $0 : nil }
    guard window != self.window else { return }
    self.window = window
    buckets = []
    lastWrites = []
    if started {
      add(held, at: time)
      seenAt = Array(repeating: time, count: held.count)
    }
  }
}
