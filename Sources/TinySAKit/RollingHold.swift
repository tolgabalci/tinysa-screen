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
/// trace having come back to the held level: a level is let go later rather than sooner. When a level is let go is
/// judged by the top of each point's column in the pictures (the line to a strong neighbour lifts it: later, never
/// sooner); what it's lowered to, and what a point is put back to, by the point's own level (`live(runs:…)`), so no
/// level the point never had is written. Nothing is written while the held trace doesn't follow the live trace as Max
/// Hold does (`following`: frozen on the tinySA, say). Levels are in the analyzer's unit, decibels (dBm, dBmV or dBµV).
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
  /// How many points the live trace must have gone over the held trace, by more than `tolerance`, for the held trace not
  /// to follow it (one point, a picture's stray pixel).
  public static let notFollowing = 3

  /// Whether the held trace follows the live trace as Max Hold does, as the reads tell: not known at first; yes once
  /// it has risen (Max Hold rises only where the live trace reached it); no once the live trace went over it at
  /// several points between two reads (frozen on the tinySA, TRACE › FREEZE, which the console can't read, or started
  /// over meanwhile) until it rises again. Not known, one point is lowered to find out, then nothing until it's known;
  /// no, nothing is written.
  public enum Following: Equatable, Sendable {
    case unknown, yes, no
  }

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
  /// Whether the held trace follows the live trace (`Following`), and whether the one point lowered to find out has
  /// gone.
  public private(set) var following = Following.unknown
  private var probed = false
  /// Since when it isn't known whether the held trace follows: with no sign either way for a whole hold time (a quiet
  /// band, its noise under the graph), it's taken to follow.
  private var unknownSince: Date?
  /// When the live trace last came back to each point's held level (within `tolerance`), as far as the model knows:
  /// for the log, how long a level was held before it was lowered (`heldFor`).
  public private(set) var seenAt: [Date] = []
  /// The live trace's highest level at each point, a bucket a second (or a stretch of seconds for a long hold,
  /// `HoldBuckets`): by its columns' tops, whether the live trace came back to a point's level; by the points' own
  /// levels, what a point is lowered or put back to.
  private var buckets: [Bucket] = []
  /// The points written and not checked yet, their levels and when: one the live trace reached in that very sweep (the
  /// write went with it, after its levels were in) is put back (`exact`), once a picture newer than the write has come
  /// (the sweep's own picture may still be on the frames queue).
  private var lastWrites: [Pending] = []
  /// The points written, watched until they rise again: a picture newer than the write showing the live trace well over
  /// the written level, and no rise at the next read, means the held trace doesn't follow (frozen meanwhile).
  private var watched: [Int: Watch] = [:]

  private struct Pending: Equatable, Sendable {
    var write: Write
    var at: Date
  }

  private struct Watch: Equatable, Sendable {
    var level: Double
    var at: Date
    var highest = -Double.infinity
    /// The first picture newer than the write is the sweep it went with (taken a moment after its drawing, so after
    /// the write was noted): its levels came before the write, and aren't counted.
    var skipped = false
  }

  /// How far over a written level, in decibels, a later picture's own level must go for the held trace to have had to
  /// rise there (an own level is at or under the point's: half a pixel row's error).
  static let overWritten: Double = 1.5
  /// How many written points must show it.
  static let notFollowingWritten = 2
  /// A point lowered to the noise (within `noiseBand` decibels of the held trace's median) goes `underNoise` decibels
  /// under the live trace's highest of the hold time: the live trace comes back over it within a sweep or two, which a
  /// held trace that follows rises to and a frozen one doesn't (`following`), even in a quiet band. A level over the
  /// noise is written as it was.
  static let noiseBand: Double = 6
  static let underNoise: Double = 2
  /// Each point's own highest level in the pictures since the last read: over the level read, the held trace didn't
  /// follow the live trace (`following`).
  private var sinceRead: [Double] = []
  /// When the latest picture came, and the gaps between pictures as they came (a sweep's time, as drawn).
  private var lastPicture: Date?
  private var gaps: [TimeInterval] = []
  /// Gaps between pictures taken for sweeps unseen (`seen`), for the log.
  public private(set) var gapsCounted = 0
  /// For the log: a few of the points whose own level in the pictures went over the held trace at the latest read,
  /// with both levels.
  public private(set) var wentOver: [Over] = []

  /// A point the live trace went over the held trace at (`wentOver`).
  public struct Over: Equatable, Sendable {
    public var point: Int
    public var own: Double
    public var held: Double
  }

  private struct Bucket: Equatable, Sendable {
    var key: Int
    var levels: [Double]
    var own: [Double]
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

  /// When the latest picture came: what the model knows of the live trace goes that far, and points are judged due as
  /// of then (a picture still on its way may hold the live trace back at a level).
  public var lastPictureAt: Date? { lastPicture }

  /// Everything forgotten: the next exact read starts it again (Clear Peaks, another span, the markers turned off).
  public mutating func clear() {
    held = []
    lastRead = []
    sinceRead = []
    seenAt = []
    buckets = []
    lastWrites = []
    readAt = nil
    lastPicture = nil
    gaps = []
    watched = [:]
    following = .unknown
    probed = false
    unknownSince = nil
  }

  /// The held trace started over by the app (Clear Peaks: `calc 2 off`, `calc 2 maxh`): the next exact read starts it.
  public mutating func startedOver() { clear() }

  /// A picture of a sweep, at `time`: the live trace at each point (as many as the held trace has; nothing is taken
  /// before the first exact read, nor from a picture of another size), and each point's own level where it's known
  /// (`live(runs:…)`; the drawn level otherwise). Pictures further apart than one and a half sweeps' time left a sweep
  /// unseen (dropped, or the live screen off a moment): the time between counts as the live trace having come back to
  /// every level. `bottom`: the graph's bottom level, where the tinySA draws every level under the graph. An own level
  /// there is that level or lower, so it says nothing of a held level under it: not taken as the live trace going over
  /// one (after a level written under the graph, or the reference level raised over held ones).
  public mutating func seen(_ live: [Live], own: [Double?]? = nil, bottom: Double? = nil, at time: Date) {
    guard started, live.count == held.count, own.map({ $0.count == live.count }) ?? true else { return }
    if let last = lastPicture {
      let gap = time.timeIntervalSince(last)
      guard gap >= 0 else { return }
      if gap > longestGap {
        comeBack(at: time)
        gapsCounted += 1
      }
      gaps.append(gap)
      if gaps.count > 8 { gaps.removeFirst() }
    }
    lastPicture = time
    var levels = [Double](repeating: -.infinity, count: held.count)
    var owns = [Double](repeating: -.infinity, count: held.count)
    let under = { (level: Double) in bottom.map { level <= $0 + 0.001 } ?? false }
    for i in held.indices {
      let point = own?[i]
      switch live[i] {
      case .level(let level):
        levels[i] = level
        owns[i] = min(point ?? level, level)
        if !under(owns[i]) { sinceRead[i] = max(sinceRead[i], owns[i]) }
        held[i] = max(held[i], level)
      case .above(let top):
        held[i] = max(held[i], top)
        levels[i] = held[i]
        owns[i] = top
        sinceRead[i] = max(sinceRead[i], top)
      case .below(let bottom):
        levels[i] = min(bottom, held[i])
        owns[i] = levels[i]
      case .unknown:
        levels[i] = held[i]
      }
      if levels[i] >= held[i] - Self.tolerance { seenAt[i] = time }
    }
    for (point, watch) in watched where time > watch.at && point < owns.count {
      guard watch.skipped else {
        watched[point]?.skipped = true
        continue
      }
      switch live[point] {
      case .level, .above: if !under(owns[point]) { watched[point]?.highest = max(watch.highest, owns[point]) }
      case .below, .unknown: break
      }
    }
    add(levels, own: owns, at: time)
  }

  /// Every point counted as seen at its held level at `time`: a picture that showed nothing of the graph (a keypad, the
  /// labels not read), or the live screen off a while. What they're lowered to comes from the pictures alone.
  public mutating func comeBack(at time: Date) {
    guard started else { return }
    add(held, own: Array(repeating: -.infinity, count: held.count), at: time)
    seenAt = Array(repeating: time, count: held.count)
  }

  /// The longest gap between pictures that leaves no sweep unseen: one and a half sweeps' time as the latest pictures
  /// came (3 s until three gaps are known; 0.3 s at least).
  var longestGap: TimeInterval {
    guard gaps.count >= 3 else { return 3 }
    return max(0.3, 1.5 * gaps.sorted()[gaps.count / 2])
  }

  /// The held trace's exact levels, read at `time` (`data 1`): the model takes them. A level higher than the model's
  /// is one the pictures missed, seen as it's read, and so is any rise since the last read. Another number of points
  /// starts the model again, every level seen as it's read. The points to put back: written since the last read, whose
  /// own level the live trace reached in the sweep the write went with (the write went after its levels were in, so it
  /// lowered what it had just caught), to that level. None while the held trace doesn't follow the live trace.
  @discardableResult
  public mutating func exact(_ levels: [Double], at time: Date) -> [Write] {
    guard levels.count > 1 else { return [] }
    guard levels.count == held.count else {
      held = levels
      lastRead = levels
      sinceRead = Array(repeating: -.infinity, count: levels.count)
      seenAt = Array(repeating: time, count: levels.count)
      buckets = []
      lastWrites = []
      watched = [:]
      lastPicture = nil
      gaps = []
      following = .unknown
      probed = false
      unknownSince = time
      add(levels, own: Array(repeating: -.infinity, count: levels.count), at: time)
      readAt = time
      return []
    }
    var missedLevels = [Double](repeating: -.infinity, count: levels.count)
    var anyMissed = false
    var rose = false
    // Max Hold only rises where the live trace reached the new level: a rise since the last read that no picture
    // showed (the point's own level not within the tolerance of it) is a level seen since then all the same (on the
    // bench, noise rising 0.5 or 1 dB, no picture showing it, was let go a few seconds later). Counted as seen at the
    // read, a little late rather than early. A rise a picture showed is timed by that picture.
    let before = lastRead.count == levels.count ? lastRead : held
    let shown = sinceRead.count == levels.count ? sinceRead : Array(repeating: -.infinity, count: levels.count)
    for i in levels.indices {
      let risen = levels[i] > before[i] + 0.01
      if risen { rose = true }
      guard levels[i] > held[i] + Self.missed || (risen && shown[i] < levels[i] - Self.tolerance) else { continue }
      missedLevels[i] = levels[i]
      anyMissed = true
      seenAt[i] = time
    }
    // The live trace's own levels over the held trace's: it doesn't follow (frozen, or started over meanwhile). Not
    // at points written since the last read: a burst there in the sweep the write went with is put back (below).
    let written = Set(lastWrites.map(\.write.point)).union(watched.keys)
    let overPoints = sinceRead.count == levels.count
      ? levels.indices.filter { !written.contains($0) && sinceRead[$0] > levels[$0] + Self.tolerance } : []
    // Written points: Max Hold rises where a later sweep went over the written level. One a later picture shows well
    // over it that hasn't risen doesn't follow; one that rose is done.
    var overWrittenPoints: [Int] = []
    for (point, watch) in watched where point < levels.count {
      if levels[point] > watch.level + 0.01 {
        watched[point] = nil
      } else if watch.highest > watch.level + Self.overWritten {
        overWrittenPoints.append(point)
        watched[point] = nil
      } else if time.timeIntervalSince(watch.at) > (window ?? 60) {
        watched[point] = nil
      }
    }
    wentOver = (overPoints.map { Over(point: $0, own: sinceRead[$0], held: levels[$0]) }
      + overWrittenPoints.map { Over(point: $0, own: sinceRead.indices.contains($0) ? sinceRead[$0] : .nan, held: levels[$0]) })
      .prefix(4).map { $0 }
    if overPoints.count >= Self.notFollowing || overWrittenPoints.count >= Self.notFollowingWritten {
      following = .no
    } else if rose {
      following = .yes
    } else if following == .unknown, let since = unknownSince, time.timeIntervalSince(since) >= (window ?? 60) {
      following = .yes
    }
    held = levels
    lastRead = levels
    sinceRead = Array(repeating: -.infinity, count: levels.count)
    if anyMissed { add(missedLevels, own: Array(repeating: -.infinity, count: levels.count), at: time) }
    readAt = time
    guard following != .no else {
      lastWrites = []
      return []
    }
    // Only writes a newer picture has followed: the sweep the write went with has been seen by then.
    let latest = lastPicture ?? .distantPast
    let seenSince = { (pending: Pending) in latest > pending.at }
    let ready = lastWrites.filter(seenSince)
    let highest = highestOwn(at: min(time, lastPicture ?? time))
    let back = ready.compactMap { pending -> Write? in
      let point = pending.write.point
      guard point < levels.count, let high = highest?[point], high > levels[point] + Self.tolerance else { return nil }
      return Write(point: point, level: high)
    }
    // Kept until they're put back (`wrote`), so a put-back that couldn't go is worked out again at the next read; those
    // no newer picture has followed yet, until one has.
    let putBack = Set(back.map(\.point))
    lastWrites = lastWrites.filter { !seenSince($0) || putBack.contains($0.write.point) }
    return back
  }

  /// The points to lower at `time` (the latest picture's): those whose held level the live trace hasn't come back to
  /// (within `tolerance`) for the whole hold time, each to the highest of its own levels in that time, the most out of
  /// date first, at most `limit`. None for a hold until cleared, before the hold time has gone by since the model
  /// started, or while the held trace doesn't follow the live trace; one while that isn't known yet, then none until
  /// it is.
  public func due(at time: Date, limit: Int = mostWrites) -> [Write] {
    guard window != nil, started, following != .no, !(following == .unknown && probed),
      let highest = highestLevels(at: time), let own = highestOwn(at: time)
    else { return [] }
    var writes: [(write: Write, by: Double)] = []
    let floor = held.sorted()[held.count / 2]
    for i in held.indices {
      let high = highest[i]
      guard high.isFinite, held[i] > high + Self.tolerance, own[i].isFinite else { continue }
      let target = min(own[i], high)
      let level = target < floor + Self.noiseBand ? target - Self.underNoise : target
      writes.append((Write(point: i, level: level), held[i] - high))
    }
    let most = following == .unknown ? 1 : limit
    return writes.sorted { $0.by > $1.by }.prefix(most).map(\.write)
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

  /// Whether the held trace should be read exactly at `time`, points judged due as of `due` (the latest picture's
  /// time): to start, to check the latest writes, before lowering points due, every `readEvery`, and every
  /// `readWhileUnknown` while it isn't known to follow the live trace.
  public func wantsRead(at time: Date, due: Date? = nil) -> Bool {
    guard started, let readAt else { return true }
    let since = time.timeIntervalSince(readAt)
    return writesToCheck || since >= readEvery || anyDue(at: due ?? time)
      || (following != .yes && since >= Self.readWhileUnknown)
  }

  /// How often the held trace is read while it isn't known to follow the live trace (`following`), to see it rise.
  public static let readWhileUnknown: TimeInterval = 5

  /// Points written at `time`: the model holds their new levels, each seen as written (the live trace's own highest
  /// of the hold time, or one put back). Checked at the next read with any others written since the last one.
  public mutating func wrote(_ writes: [Write], at time: Date) {
    guard !writes.isEmpty else { return }
    for write in writes where write.point < held.count {
      held[write.point] = write.level
      if write.point < lastRead.count { lastRead[write.point] = write.level }
      seenAt[write.point] = time
    }
    let points = Set(writes.map(\.point))
    lastWrites = lastWrites.filter { !points.contains($0.write.point) } + writes.map { Pending(write: $0, at: time) }
    for write in writes { watched[write.point] = Watch(level: write.level, at: time) }
    if following == .unknown { probed = true }
  }

  /// The live trace's highest level at each point over the hold time up to `time`, by its columns' tops (`own`: by
  /// the points' own levels); nil before any picture or read, or with no hold time for the tops (until cleared: the
  /// own levels since the hold time was set, for put-backs).
  func highestLevels(at time: Date) -> [Double]? {
    guard window != nil else { return nil }
    return highest(at: time, own: false)
  }

  func highestOwn(at time: Date) -> [Double]? { highest(at: time, own: true) }

  private func highest(at time: Date, own: Bool) -> [Double]? {
    guard !buckets.isEmpty else { return nil }
    let second = Int(time.timeIntervalSinceReferenceDate.rounded(.down))
    var highest = [Double](repeating: -.infinity, count: held.count)
    var any = false
    for bucket in buckets where bucket.levels.count == held.count {
      if let window, !Self.within(bucket.key, second: second, window: window) { continue }
      any = true
      let levels = own ? bucket.own : bucket.levels
      for i in highest.indices where levels[i] > highest[i] { highest[i] = levels[i] }
    }
    return any ? highest : nil
  }

  /// Whether a bucket (its first second `key`) still counts at `second`: until the hold time has gone by since its
  /// last second, so a level in it is held the whole hold time at least, a bucket's seconds more at most (one second up
  /// to a 10-minute hold).
  static func within(_ key: Int, second: Int, window: TimeInterval) -> Bool {
    Double(second - key) < window + Double(HoldBuckets.seconds(window: window))
  }

  /// Levels seen at `time` (and the points' own), into the bucket for its second (or stretch of seconds); buckets older
  /// than the hold time let go.
  private mutating func add(_ levels: [Double], own: [Double], at time: Date) {
    let key = window.map { HoldBuckets.key(time, window: $0) } ?? 0
    if let last = buckets.last, last.key == key, last.levels.count == levels.count {
      var merged = last.levels
      var mergedOwn = last.own
      for i in merged.indices {
        if levels[i] > merged[i] { merged[i] = levels[i] }
        if own[i] > mergedOwn[i] { mergedOwn[i] = own[i] }
      }
      buckets[buckets.count - 1].levels = merged
      buckets[buckets.count - 1].own = mergedOwn
    } else {
      buckets.append(Bucket(key: key, levels: levels, own: own))
    }
    if let window {
      // Let go as of the latest picture (a read comes at the clock's time, the pictures may lag on the frames queue, and
      // points are judged due as of the latest picture).
      let second = Int(min(time, lastPicture ?? time).timeIntervalSinceReferenceDate.rounded(.down))
      buckets.removeAll { !Self.within($0.key, second: second, window: window) }
    } else if buckets.count > 1 {
      buckets.removeFirst(buckets.count - 1)
    }
  }

  /// Another hold time from `time` (nil or 0: until cleared). The live trace's history was kept for the old one, so
  /// every point counts as seen at its held level now: let go a whole hold time from now at the earliest, as the
  /// window's own hold starts over. Points written since the last read keep the own levels they'd be put back to.
  public mutating func hold(for window: TimeInterval?, at time: Date) {
    let window = window.flatMap { $0 > 0 ? $0 : nil }
    guard window != self.window else { return }
    let pending = highestOwn(at: time)
    self.window = window
    buckets = []
    if started {
      var own = Array(repeating: -Double.infinity, count: held.count)
      for write in lastWrites.map(\.write) where write.point < own.count {
        own[write.point] = pending.map { $0[write.point] } ?? -.infinity
      }
      add(held, own: own, at: time)
      seenAt = Array(repeating: time, count: held.count)
    }
  }
}
