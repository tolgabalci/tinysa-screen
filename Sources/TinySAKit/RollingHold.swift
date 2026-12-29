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
/// level the point never had is written. Nothing is lowered until a probe shows the held trace follows the live trace
/// as Max Hold does (`following`: not frozen on the tinySA, say). Levels are in the analyzer's unit, decibels (dBm,
/// dBmV or dBµV).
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
  /// The level a probe writes (`Batch.probe`): under anything the analyzer measures, so the next sweep's level replaces
  /// it wherever the held trace follows the live trace.
  public static let probeLevel: Double = -150
  /// How often a probe goes while the held trace doesn't follow (frozen): with nothing else.
  public static let probeEvery: TimeInterval = 15

  /// The decibels the analyzer's level unit stands over dBm (`data` prints its levels in the unit, `trace N value`
  /// takes dBm: firmware v1.4-345, plot.c `value`, main.c `cmd_trace`), from the unit as `trace` lists it; nil for a
  /// unit that isn't decibels over a fixed level (V, Vpp, W, RAW), whose levels can't be written.
  public static func offset(unit: String) -> Double? { LevelUnit(listed: unit)?.offset }


  /// Whether the held trace follows the live trace as Max Hold does, as the latest probe showed: one of a batch's
  /// points written under anything measured instead of its level, and read after a later drawing. A held trace that
  /// follows has the next sweep's level there, one frozen on the tinySA (TRACE › FREEZE, which the console can't read)
  /// still has the probe's. No: what the batch wrote goes back, and a probe goes alone, every `probeEvery`.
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
  public struct Write: Hashable, Sendable {
    public var point: Int
    public var level: Double

    public init(point: Int, level: Double) {
      self.point = point
      self.level = level
    }

    /// The analyzer's command for it, on trace `trace`: `trace 2 value 17 -95.25`. `offset`: the level unit's over
    /// dBm (`RollingHold.offset(unit:)`), taken off, as the command takes dBm.
    public func command(trace: Int, offset: Double = 0) -> String {
      "trace \(trace) value \(point) \(String(format: "%.2f", level - offset))"
    }
  }

  /// The writes for one sweep's drawing: the points due, one of them (`probe`) written at the probe's level instead
  /// of its own, which the read that judges it writes (`following`).
  public struct Batch: Equatable, Sendable {
    public var writes: [Write]
    public var probe: Int?

    public init(writes: [Write], probe: Int?) {
      self.writes = writes
      self.probe = probe
    }

    /// Which of `commands`' lines is the probe's: at its point's own place, or last when it isn't one of the writes.
    public var probeLine: Int? {
      guard let probe else { return nil }
      return writes.firstIndex { $0.point == probe } ?? writes.count
    }

    /// The analyzer's commands for it, on trace `trace`, its levels in a unit `offset` decibels over dBm. The probe's
    /// level is dBm.
    public func commands(trace: Int, offset: Double = 0) -> [String] {
      let probing = Write(point: probe ?? -1, level: RollingHold.probeLevel).command(trace: trace)
      let lines = writes.map { $0.point == probe ? probing : $0.command(trace: trace, offset: offset) }
      return lines + (probe.map { point in writes.contains { $0.point == point } ? [] : [probing] } ?? [])
    }
  }

  /// How long a level is held: nil (until cleared) lets nothing go. Changed with `hold(for:at:)`.
  public private(set) var window: TimeInterval?
  /// The decibels the levels' unit stands over dBm (`offset(unit:)`): the probe's level as `data` prints it.
  public var offset: Double = 0
  /// What was left as the model started over (`startOver`): the probe's point, if one was out, and what would put the
  /// held trace back as it was, put back at the next read if the held trace kept its levels (frozen).
  private var leftover: Leftover?

  private struct Leftover: Equatable, Sendable {
    var probe: Int?
    var frozen: Bool
    var writes: [Write]
  }
  /// The held trace as the model has it, a level a point; empty until its first exact read.
  public private(set) var held: [Double] = []
  /// When the held trace was last read exactly, and its levels then, with the app's writes since.
  public private(set) var readAt: Date?
  /// A picture since then showed a menu, a keypad or another screen over the graph (`covered`).
  private var unseen = false
  private var lastRead: [Double] = []
  /// Whether the held trace follows the live trace (`Following`).
  public private(set) var following = Following.unknown
  /// The probe written and not judged yet: its point, the drawing it went with (nil: not known), and the level the
  /// read that judges it writes there (the batch's own for that point).
  private var probe: Probe?
  /// When the latest probe went, and its point.
  private var probedAt: Date?
  public private(set) var probePointLast: Int?
  /// Each point's live level in the latest picture (its own; under the graph, the graph's bottom; nil where it isn't
  /// known): the batch's probe goes where the next sweep's level is likeliest nearest the level written.
  private var latestLive: [Double?] = []
  /// The live levels known in the latest picture, and the level of the graph's bottom line then: what tells whether the
  /// held trace's floor has risen (`LevelHold.peaks`).
  public var live: [Double] { latestLive.compactMap { $0 } }
  public private(set) var bottomLevel: Double?

  /// The probe still to be judged, as the line that writes its point's own level (`Write`): sent last with the next
  /// read, after the level is read (`exact`'s `restored`), so the point shows the next sweep's level one drawing at
  /// most, as it goes down to its level.
  public var probeRestore: Write? { probe.map { Write(point: $0.point, level: $0.restore) } }
  /// The levels the points written since the last judged probe had before (the latest batch, and any whose probe
  /// couldn't be judged): put back if it shows the held trace frozen.
  private var undo: [Int: Double] = [:]
  /// The points to put back (`exact`) until a read has them there: the probe's, and a frozen trace's writes.
  private var restores: [Int: Double] = [:]
  /// The points the latest read said to put back for a burst in the sweep their write went with: their levels before
  /// go into `undo` as they're put back, as a freeze meanwhile would have kept them.
  private var raceBack = Set<Int>()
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

  private struct Pending: Equatable, Sendable {
    var write: Write
    var at: Date
  }

  private struct Probe: Equatable, Sendable {
    var point: Int
    var drawing: Int?
    var restore: Double
  }

  /// The highest level drawn in each point's column in the pictures since the last read: a rise a read finds that no
  /// picture showed is timed by the read (`exact`).
  private var sinceRead: [Double] = []
  /// When the latest picture came, and the gaps between pictures as they came (a sweep's time, as drawn).
  private var lastPicture: Date?
  private var gaps: [TimeInterval] = []
  /// Gaps between pictures taken for sweeps unseen (`seen`), for the log.
  public private(set) var gapsCounted = 0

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

  /// Whether points were written since the held trace was last read, a probe is still to be judged, or points are
  /// still to be put back: the next read checks them (`exact`).
  public var writesToCheck: Bool { !lastWrites.isEmpty || probe != nil || !restores.isEmpty }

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
    unseen = false
    lastPicture = nil
    gaps = []
    following = .unknown
    probe = nil
    probedAt = nil
    undo = [:]
    restores = [:]
    latestLive = []
    raceBack = []
    leftover = nil
  }

  /// The held trace about to start over, or started over, by other than the model (another span, Clear Peaks): the
  /// model starts again at the next read. What would put the held trace back as it was without the app's writes since
  /// the last probe (`outstanding`) is kept for that read: put back if the held trace kept its levels (frozen, or its
  /// probe still in), dropped if it started over. `mayBeAnotherSpan` (a span changed, or a setting that may have been
  /// the span): only the probe still in tells, as a trace judged frozen before may have been unfrozen since and started
  /// over in the new span, where the old levels would go wrong.
  public mutating func startOver(mayBeAnotherSpan: Bool = false) {
    let probePoint = probe?.point
    let frozen = following == .no && !mayBeAnotherSpan
    // Put back only if the trace is found to have kept its levels (frozen), so with the batch undone.
    let writes = outstanding(assumingFollowing: following == .yes && probe == nil)
    let unit = offset
    let before = leftover  // started over twice (before and after Clear Peaks' commands): the first one's kept
    clear()
    offset = unit
    leftover = writes.isEmpty ? before : Leftover(probe: probePoint, frozen: frozen, writes: writes)
  }

  /// What puts the held trace back as it would be without the app's own unfinished work, as the app lets go of it (it
  /// quits, lends the analyzer, a program's session opens, the markers stop being placed): the probe's point to its
  /// level, the points still to be put back, and, unless a probe has shown the held trace follows since they were
  /// written, the points written since the last probe to their levels before. Then `settled`.
  public var outstanding: [Write] { outstanding(assumingFollowing: following == .yes) }

  /// `outstanding`, the held trace taken to follow (`assumingFollowing`: as the last judged probe showed) or not. Taken
  /// to follow, a probe out has its point's own level written and nothing undone: the batch's points stay lowered, as
  /// the trace that followed a moment ago will have them. Not (frozen when last judged, or never judged), the points
  /// written since the last judged probe go back to their levels before.
  func outstanding(assumingFollowing: Bool) -> [Write] {
    var levels = restores
    if let probe { levels[probe.point] = max(levels[probe.point] ?? -.infinity, probe.restore) }
    if !assumingFollowing {
      for (point, level) in undo { levels[point] = max(levels[point] ?? -.infinity, level) }
    }
    return levels.sorted { $0.key < $1.key }.map { Write(point: $0.key, level: $0.value) }
  }

  /// `outstanding` written: no probe out, nothing to put back.
  public mutating func settled() {
    let written = outstanding
    for write in written where write.point < held.count {
      held[write.point] = max(held[write.point], write.level)
      if write.point < lastRead.count { lastRead[write.point] = write.level }
    }
    probe = nil
    restores = [:]
    undo = [:]
    raceBack = []
  }

  /// The read that would judge the probe lost its reply after its last line may have put the point back: not judged
  /// (a frozen trace would read its old level again), the point put back if it's lower.
  public mutating func probeLost() {
    guard let pending = probe else { return }
    probe = nil
    restores[pending.point] = max(restores[pending.point] ?? -.infinity, pending.restore)
  }



  /// The held trace started over by the app (Clear Peaks: `calc 2 off`, `calc 2 maxh`): the next exact read starts it.
  public mutating func startedOver() { clear() }

  /// A picture of a sweep, at `time`: the live trace at each point (as many as the held trace has; nothing is taken
  /// before the first exact read, nor from a picture of another size), and each point's own level where it's known
  /// (`live(runs:…)`; the drawn level otherwise). Pictures further apart than one and a half sweeps' time left a sweep
  /// unseen (dropped, or the live screen off a moment): the time between counts as the live trace having come back to
  /// every level. `bottom`: the graph's bottom level, where the tinySA draws every level under the graph. An own level
  /// there is that level or lower, so it isn't taken as a rise no picture showed.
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
    if let bottom { bottomLevel = bottom }
    var levels = [Double](repeating: -.infinity, count: held.count)
    var owns = [Double](repeating: -.infinity, count: held.count)
    let under = { (level: Double) in bottom.map { level <= $0 + 0.001 } ?? false }
    for i in held.indices {
      let point = own?[i]
      switch live[i] {
      case .level(let level):
        levels[i] = level
        owns[i] = min(point ?? level, level)
        if !under(level) { sinceRead[i] = max(sinceRead[i], level) }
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
    latestLive = held.indices.map { i in
      switch live[i] {
      case .level: return owns[i]
      case .below(let bottom): return bottom
      case .above, .unknown: return nil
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

  /// A menu, a keypad or another screen covers the graph: what comes meanwhile is only on the held trace, so it's read
  /// once the graph is back (`wantsRead`).
  public mutating func covered() { unseen = true }

  /// The longest gap between pictures that leaves no sweep unseen: one and a half sweeps' time as the latest pictures
  /// came (3 s until three gaps are known; 0.3 s at least).
  var longestGap: TimeInterval {
    guard gaps.count >= 3 else { return 3 }
    return max(0.3, 1.5 * gaps.sorted()[gaps.count / 2])
  }

  /// The held trace's exact levels, read at `time` (`data 1`) after the drawing numbered `drawing` (nil: not known):
  /// the model takes them. A level higher than the model's is one the pictures missed, seen as it's read, and so is any
  /// rise since the last read no picture showed. Another number of points starts the model again, every level seen as
  /// it's read.
  ///
  /// The writes to put back: a probe read after another drawing than its own is judged (`following`). Following, its
  /// point goes back to its level from before; frozen, every point written since the last probe goes back to its level
  /// from before the write. And while the held trace follows, the points written since the last read whose own level the
  /// live trace reached in the sweep the write went with (the write went after its levels were in, so it lowered what
  /// it had just caught), to that level.
  @discardableResult
  public mutating func exact(
    _ read: [Double], at time: Date, drawing: Int? = nil, restored: Bool = false, paused: Bool = false
  ) -> [Write] {
    var levels = read
    guard levels.count > 1 else { return [] }
    // A probe's level as `data` prints it, and a decibel over: a point at or under it still has the probe's level.
    let probeRead = Self.probeLevel + offset + 1
    guard levels.count == held.count else {
      held = levels
      lastRead = levels
      sinceRead = Array(repeating: -.infinity, count: levels.count)
      seenAt = Array(repeating: time, count: levels.count)
      buckets = []
      lastWrites = []
      lastPicture = nil
      gaps = []
      following = .unknown
      probe = nil
      undo = [:]
      restores = [:]
      raceBack = []
      // What was left as the model started over (`startOver`: another span, Clear Peaks): put back where the held trace
      // kept its levels, frozen (known before, or its probe still in). One that follows started over with the rest.
      var back: [Write] = []
      if let left = leftover {
        leftover = nil
        let kept = left.frozen || (left.probe.map { $0 < levels.count && levels[$0] <= probeRead } ?? false)
        if kept {
          following = .no
          probedAt = time
          for write in left.writes where write.point < levels.count && levels[write.point] < write.level - 0.01 {
            restores[write.point] = write.level
            back.append(write)
            held[write.point] = write.level
          }
        }
      }
      add(held, own: Array(repeating: -.infinity, count: levels.count), at: time)
      readAt = time
      unseen = false
      return back
    }
    var restoredTo: (point: Int, level: Double)?
    if let pending = probe, pending.point < levels.count {
      let point = pending.point
      let later = pending.drawing.flatMap { sent in drawing.map { $0 != sent } } ?? false
      // Judged after a later drawing (a lower number is another connection's, counted from the start again: its sweeps
      // have measured it too), and not while the analyzer is paused: it draws then without measuring.
      let judged = later && !paused
      if judged {
        // A later sweep has measured the point: Max Hold has its level there, a frozen trace still the probe's.
        if levels[point] <= probeRead {
          following = .no
          for (written, level) in undo { restores[written] = max(restores[written] ?? -.infinity, level) }
          lastWrites = []
        } else {
          following = .yes
        }
        undo = [:]
      }
      if judged || pending.drawing == nil || restored || later {
        // Judged, or not to be (its drawing not known, put back before a sweep measured it, the analyzer paused): done.
        probe = nil
        if restored {
          // Put back by the read's own last line, after the level was read: a level over it that sweep caught (a burst
          // there) goes back in.
          if levels[point] > pending.restore + 0.01, levels[point] > probeRead { restores[point] = levels[point] }
          restoredTo = (point, pending.restore)
        } else if following != .no || !judged {
          restores[point] = max(restores[point] ?? -.infinity, pending.restore)
        }
      }
    }
    // The probe's point as the read's last line left it (what the read had over it goes back in, above).
    if let restoredTo { levels[restoredTo.point] = restoredTo.level }
    // What the app puts back (the probe's point, or a frozen trace's writes) until a read has it there.
    var back: [Int: Double] = [:]
    for (point, level) in restores where point < levels.count {
      if levels[point] >= level - 0.01 {
        restores[point] = nil
      } else {
        back[point] = level
      }
    }
    // The model has them as they'll be: the probe's dip is the app's own, not a level the held trace had.
    for (point, level) in back { levels[point] = max(levels[point], level) }
    if let pending = probe, pending.point < levels.count {
      levels[pending.point] = max(levels[pending.point], pending.restore)
    }
    var missedLevels = [Double](repeating: -.infinity, count: levels.count)
    var anyMissed = false
    // Max Hold only rises where the live trace reached the new level: a rise since the last read that no picture
    // showed (its column not drawn up to within the tolerance of it) is a level seen since then all the same (on a
    // tinySA Ultra+ ZS406, noise rising 0.5 or 1 dB, no picture showing it, was let go a few seconds later). Counted as seen at the
    // read, a little late rather than early. A rise a picture showed is timed by that picture. It goes by the column's
    // top, as the level's own row can't be told on a peak's steep side: timed by the read, up to a minute later, two
    // points of a peak's sides stayed after the rest of it had gone, and each had a marker.
    let before = lastRead.count == levels.count ? lastRead : held
    let shown = sinceRead.count == levels.count ? sinceRead : Array(repeating: -.infinity, count: levels.count)
    for i in levels.indices {
      let risen = levels[i] > before[i] + 0.01
      guard levels[i] > held[i] + Self.missed || (risen && shown[i] < levels[i] - Self.tolerance) else { continue }
      missedLevels[i] = levels[i]
      anyMissed = true
      seenAt[i] = time
    }
    held = levels
    lastRead = levels
    sinceRead = Array(repeating: -.infinity, count: levels.count)
    if anyMissed { add(missedLevels, own: Array(repeating: -.infinity, count: levels.count), at: time) }
    readAt = time
    unseen = false
    guard following != .no else {
      lastWrites = []
      raceBack = []
      return back.sorted { $0.key < $1.key }.map { Write(point: $0.key, level: $0.value) }
    }
    // Only writes a newer picture has followed: the sweep the write went with has been seen by then. The probe's point
    // too once judged: a burst there in its sweep, over what was put back.
    let latest = lastPicture ?? .distantPast
    let seenSince = { (pending: Pending) in latest > pending.at }
    let ready = lastWrites.filter(seenSince)
    let highest = highestOwn(at: min(time, lastPicture ?? time))
    var race = Set<Int>()
    for pending in ready {
      let point = pending.write.point
      guard point < levels.count, point != probe?.point, let high = highest?[point],
        high > max(levels[point], back[point] ?? -.infinity) + Self.tolerance
      else { continue }
      back[point] = high
      race.insert(point)
    }
    raceBack = race
    // Kept until they're put back (`putBack`), so a put-back that couldn't go is worked out again at the next read;
    // those no newer picture has followed yet, until one has.
    lastWrites = lastWrites.filter { !seenSince($0) || race.contains($0.write.point) }
    return back.sorted { $0.key < $1.key }.map { Write(point: $0.key, level: $0.value) }
  }

  /// The batch to write at `time` (the latest picture's), or nil: the points due (`due`), one of them the probe; while
  /// the held trace doesn't follow, that one alone, every `probeEvery`. Nothing while a probe is still to be judged.
  public func batch(at time: Date, limit: Int = mostWrites) -> Batch? {
    guard probe == nil else { return nil }
    let due = self.due(at: time, limit: limit)
    guard !due.isEmpty else { return nil }
    let point = probePoint(of: due)
    guard following == .no else { return Batch(writes: due, probe: point) }
    guard probedAt.map({ time.timeIntervalSince($0) >= Self.probeEvery }) ?? true else { return nil }
    return Batch(writes: due.filter { $0.point == point }, probe: point)
  }

  /// Which of `writes` the probe goes to: the one whose level is nearest the live level the latest picture showed there,
  /// so the next sweep's level, which it shows for a drawing as it goes down, is likeliest near the level it's lowered
  /// to. The first when none is known.
  func probePoint(of writes: [Write]) -> Int? {
    guard let first = writes.first else { return nil }
    let near = writes.compactMap { write -> (point: Int, by: Double)? in
      guard write.point < latestLive.count, let live = latestLive[write.point] else { return nil }
      return (write.point, abs(write.level - live))
    }
    return near.min { $0.by < $1.by }?.point ?? first.point
  }

  /// The points to lower at `time` (the latest picture's): those whose held level the live trace hasn't come back to
  /// (within `tolerance`) for the whole hold time, each to the highest of its own levels in that time, the most out of
  /// date first, at most `limit`. None for a hold until cleared, or before the hold time has gone by since the model
  /// started. Whether they go is `batch`'s.
  public func due(at time: Date, limit: Int = mostWrites) -> [Write] {
    guard window != nil, started, let highest = highestLevels(at: time), let own = highestOwn(at: time) else { return [] }
    var writes: [(write: Write, by: Double)] = []
    for i in held.indices {
      let high = highest[i]
      guard high.isFinite, held[i] > high + Self.tolerance, own[i].isFinite else { continue }
      writes.append((Write(point: i, level: min(own[i], high)), held[i] - high))
    }
    return writes.sorted { $0.by > $1.by }.prefix(limit).map(\.write)
  }

  /// Whether pictures have raised the held trace, by more than the tolerance, within `reach` points of one of `points`
  /// since it was last read. A picture can miss columns of a burst (under a marker's symbol, say), so what stands there
  /// isn't known to be a top until a read.
  public func rose(near points: [Int], within reach: Int) -> Bool {
    guard lastRead.count == held.count else { return false }
    return points.contains { point in
      (max(0, point - reach)...max(0, min(held.count - 1, point + reach))).contains {
        $0 < held.count && held[$0] > lastRead[$0] + Self.tolerance
      }
    }
  }

  /// How long point `i`'s level had been held at `time` since the live trace last came back to it (a lowered level's
  /// from when it was written), as far as the pictures and reads tell.
  public func heldFor(_ i: Int, at time: Date) -> TimeInterval? {
    i < seenAt.count ? time.timeIntervalSince(seenAt[i]) : nil
  }

  /// Whether a read is overdue at `time` (`readEvery` since the last): one goes even while the pictures can't be read
  /// (the graph's labels in a unit they aren't read in, a menu open), so the level unit and the probe are kept up with.
  public func readOverdue(at time: Date) -> Bool { readAt.map { time.timeIntervalSince($0) >= readEvery } ?? true }

  /// How long the model goes without an exact read at most: a level the pictures missed (a burst while they didn't
  /// come) is found by then, and let go a hold time later. The hold time, 15 s at least; a minute until cleared.
  public var readEvery: TimeInterval { max(15, window ?? 60) }

  /// Whether the held trace should be read exactly at `time`, a batch judged as of `due` (the latest picture's time): to
  /// start, to check the latest writes and probe, after a menu over the graph, before a batch, and every `readEvery`.
  public func wantsRead(at time: Date, due: Date? = nil) -> Bool {
    guard started, let readAt else { return true }
    return writesToCheck || unseen || time.timeIntervalSince(readAt) >= readEvery
      || batch(at: due ?? time, limit: 1) != nil
  }

  /// A batch written at `time`, with the drawing it went with (nil: not known): the model holds the points' new levels,
  /// each seen as written, and the probe is judged at a read after a later drawing (`exact`). Checked at the next read
  /// with any others written since the last one.
  public mutating func wrote(_ batch: Batch, at time: Date, drawing: Int?) {
    for write in batch.writes where write.point < held.count {
      if write.point < lastRead.count { undo[write.point] = undo[write.point] ?? lastRead[write.point] }
      held[write.point] = write.level
      if write.point < lastRead.count { lastRead[write.point] = write.level }
      seenAt[write.point] = time
    }
    let points = Set(batch.writes.map(\.point))
    lastWrites =
      lastWrites.filter { !points.contains($0.write.point) } + batch.writes.map { Pending(write: $0, at: time) }
    if let point = batch.probe, point < lastRead.count {
      undo[point] = undo[point] ?? lastRead[point]
      // The level the read that judges it writes: the batch's own for the point (its level as it was, for a probe
      // that isn't one of the batch's writes).
      let level = batch.writes.first { $0.point == point }?.level ?? lastRead[point]
      probe = Probe(point: point, drawing: drawing, restore: level)
      probedAt = time
      probePointLast = point
      // Checked as any write: a burst there in the sweep it went with is put back.
      if !points.contains(point) { lastWrites.append(Pending(write: Write(point: point, level: level), at: time)) }
    }
  }

  /// Points lowered at `time` with no probe (`wrote(_:at:drawing:)`).
  public mutating func wrote(_ writes: [Write], at time: Date) {
    wrote(Batch(writes: writes, probe: nil), at: time, drawing: nil)
  }

  /// Points put back at `time` (`exact`'s): the model holds their levels. Checked at the next read as any write: the live
  /// trace may have reached a point in the sweep its put-back went with, over the level put back.
  public mutating func putBack(_ writes: [Write], at time: Date) {
    for write in writes where write.point < held.count {
      if raceBack.remove(write.point) != nil, following == .yes, write.point < lastRead.count {
        undo[write.point] = undo[write.point] ?? lastRead[write.point]
      }
      held[write.point] = max(held[write.point], write.level)
      if write.point < lastRead.count { lastRead[write.point] = write.level }
      if let level = restores[write.point], write.level >= level - 0.01 { restores[write.point] = nil }
    }
    let points = Set(writes.map(\.point))
    lastWrites.removeAll { points.contains($0.write.point) }
    if following != .no { lastWrites += writes.map { Pending(write: $0, at: time) } }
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
