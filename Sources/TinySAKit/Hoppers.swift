import Foundation

/// Whether a row's signal was seen in each of the last 256 sweeps, 32 bytes a row: its catch rate, and what tells a
/// hopping system's channels from signals of their own (`Hoppers`). Sweeps are counted by the log, one count for all
/// its rows, so rows' bits line up.
public struct SweepBits: Equatable, Sendable {
  public static let capacity = 256
  private var w0: UInt64 = 0
  private var w1: UInt64 = 0
  private var w2: UInt64 = 0
  private var w3: UInt64 = 0
  /// The latest sweep recorded, and the first one it was seen in.
  public private(set) var latest: Int?
  public private(set) var first: Int?
  /// The sweeps it was seen in since it was first seen, however long ago.
  public private(set) var seenCount = 0

  public init() {}

  private func word(_ i: Int) -> UInt64 { i == 0 ? w0 : i == 1 ? w1 : i == 2 ? w2 : w3 }
  private mutating func set(_ i: Int, _ value: UInt64) {
    switch i {
    case 0: w0 = value
    case 1: w1 = value
    case 2: w2 = value
    default: w3 = value
    }
  }
  private mutating func put(_ sweep: Int, _ on: Bool) {
    let bit = ((sweep % Self.capacity) + Self.capacity) % Self.capacity
    let mask = UInt64(1) << UInt64(bit % 64)
    let w = word(bit / 64)
    set(bit / 64, on ? w | mask : w & ~mask)
  }

  /// The sweep numbered `sweep` seen or not. Sweeps skipped since the latest weren't seen in.
  public mutating func record(_ seen: Bool, at sweep: Int) {
    if let latest {
      guard sweep > latest else {
        if sweep == latest, seen, !self.seen(at: sweep) {
          put(sweep, true)
          seenCount += 1
          if first == nil { first = sweep }
        }
        return
      }
      var s = latest + 1
      if sweep - latest > Self.capacity { s = sweep - Self.capacity + 1 }
      while s < sweep {
        put(s, false)
        s += 1
      }
    }
    put(sweep, seen)
    latest = sweep
    if seen {
      seenCount += 1
      if first == nil { first = sweep }
    }
  }

  /// Whether it was seen in the sweep numbered `sweep`: false for one older than 256 sweeps, or not recorded yet.
  public func seen(at sweep: Int) -> Bool {
    guard let latest, sweep <= latest, latest - sweep < Self.capacity else { return false }
    let bit = ((sweep % Self.capacity) + Self.capacity) % Self.capacity
    return word(bit / 64) >> UInt64(bit % 64) & 1 == 1
  }

  /// The sweeps it was seen in among `sweeps`, word by word.
  public func count(in sweeps: ClosedRange<Int>) -> Int {
    guard let latest else { return 0 }
    let lo = max(sweeps.lowerBound, latest - Self.capacity + 1)
    let hi = min(sweeps.upperBound, latest)
    guard lo <= hi else { return 0 }
    var total = 0
    var s = lo
    while s <= hi {
      let bit = ((s % Self.capacity) + Self.capacity) % Self.capacity
      let take = min(64 - bit % 64, hi - s + 1)
      let mask = take == 64 ? UInt64.max : ((UInt64(1) << UInt64(take)) - 1) << UInt64(bit % 64)
      total += (word(bit / 64) & mask).nonzeroBitCount
      s += take
    }
    return total
  }

  /// The share of sweeps it was seen in since it was first seen, up to the sweep numbered `now`.
  public func catchRate(at now: Int) -> Double? {
    guard let first, now >= first else { return nil }
    return Double(seenCount) / Double(now - first + 1)
  }
}

/// Hopping systems: many short rows across a band that are one transmitter jumping between channels (a UHF RFID
/// reader on 50 channels 500 kHz apart, Bluetooth Classic on 79 a megahertz apart), shown as one row: "902.75–927.25 MHz
/// 47 ch, 0.5 MHz", the channels' rows under it. Nothing is set per band: the raster, the levels and the timing come
/// from the rows' own sightings over the last 100 sweeps.
public enum Hoppers {
  /// Tests' view of the tracker's steps.
  nonisolated(unsafe) static var trace: ((String) -> Void)?

  /// A row that may be a hopper's channel.
  public struct Member: Equatable, Sendable {
    public var id: Int
    /// Its column on the graph, and its frequency.
    public var column: Double
    public var frequency: Int64
    /// Its held level, in dB.
    public var level: Double
    /// A narrow signal, not a wideband one (`Plateaus`).
    public var narrow: Bool
    public var bits: SweepBits
    /// When its signal was first seen.
    public var firstSeen: Date?

    public init(
      id: Int, column: Double, frequency: Int64, level: Double, narrow: Bool = true, bits: SweepBits,
      firstSeen: Date? = nil
    ) {
      self.id = id
      self.column = column
      self.frequency = frequency
      self.level = level
      self.narrow = narrow
      self.bits = bits
      self.firstSeen = firstSeen
    }
  }

  /// The thresholds: the rule's Minimum height in dB, the graph's hertz a column, and the sweeps looked back over.
  public struct Rule: Equatable, Sendable {
    public var minimum: Double
    public var columnHertz: Double
    public var window: Int

    public init(minimum: Double = PeakRule.standard.minimumHeight, columnHertz: Double, window: Int = 100) {
      self.minimum = minimum
      self.columnHertz = columnHertz
      self.window = window
    }
  }

  /// A hopping system.
  public struct Group: Equatable, Sendable, Identifiable {
    public var id: Int
    /// Its channels' rows.
    public var members: [Int]
    /// Its lowest and highest channels, and the spacing between channels, in hertz, on the raster fitted to them.
    public var low: Int64
    public var high: Int64
    public var spacing: Int64
    /// How many raster channels it was seen on.
    public var channels: Int
    /// Its channels' middle level.
    public var level: Double
    /// The share of the window's sweeps any of its channels was seen in, and its middle channel's share.
    public var seenShare: Double
    public var channelShare: Double
    /// How many of its channels a sweep that saw any saw, on average: 1.8 or more, probably more than one
    /// transmitter.
    public var together: Double
    /// The graph's hertz a column, as its frequencies are written.
    public var columnHertz: Double
    /// When its earliest channel was first seen (the row's time), and its run of sweeps: first and last.
    public var began: Date
    public var runFirst: Date
    public var runLast: Date
    /// Still hopping: false once its run ended or it no longer passes as one.
    public var active = true

    public var duration: TimeInterval { runLast.timeIntervalSince(runFirst) }
    public var probablyMore: Bool { together >= 1.8 }

    /// How the side list writes it: ("902.75–927.25 MHz", "47 ch, 0.5 MHz"). The ends with the fewest decimals that
    /// still put them within half a column of where they are.
    public var text: (range: String, detail: String) {
      let unit: (divisor: Double, name: String) =
        high >= 1_000_000_000 ? (1e9, "GHz") : high >= 1_000_000 ? (1e6, "MHz") : (1e3, "kHz")
      let decimals = (0...6).first { d in
        [low, high].allSatisfy { hertz in
          let value = Double(hertz) / unit.divisor
          let factor = pow(10, Double(d))
          return abs((value * factor).rounded() / factor - value) * unit.divisor < max(columnHertz / 2, 1)
        }
      } ?? 6
      func f(_ hertz: Int64) -> String { String(format: "%.\(decimals)f", Double(hertz) / unit.divisor) }
      return ("\(f(low))–\(f(high)) \(unit.name)", "\(channels) ch, \(Hoppers.spacingText(spacing))")
    }

    /// Its tooltip: "Hopping over 47 channels 0.5 MHz apart. Seen in 92 % of sweeps, each channel in about 2 %."
    public var tooltip: String {
      var s = "Hopping over \(channels) channels \(Hoppers.spacingText(spacing)) apart. "
      s += "Seen in \(Int((seenShare * 100).rounded())) % of sweeps, each channel in about "
      s += "\(max(1, Int((channelShare * 100).rounded()))) %."
      if probablyMore { s += " Probably more than one transmitter." }
      return s
    }
  }

  /// The sweeps a group's channels must have been looked at over before it's a hopping system.
  static let evidence = 30

  /// A channel spacing as a raster is written, in megahertz from 100 kHz, to two figures: "0.5 MHz", "1 MHz",
  /// "0.25 MHz", "25 kHz".
  public static func spacingText(_ hertz: Int64) -> String {
    let value = Double(hertz)
    guard value >= 100e3 else {
      return String(format: "%g kHz", (value / 1e3 * 10).rounded() / 10)
    }
    let mhz = value / 1e6
    let figures = mhz >= 10 ? 0 : mhz >= 1 ? 1 : 2
    let factor = pow(10, Double(figures))
    return String(format: "%g MHz", (mhz * factor).rounded() / factor)
  }

  /// The share of sweeps seen that keeps a false break under 1 %: the sweeps in a row a signal caught in `share` of
  /// them may be missing from and still be on (§6 item 4), 2 at least and 30 at most.
  public static func tolerance(_ share: Double) -> Int {
    guard share > 0 else { return 30 }
    guard share < 1 else { return 2 }
    return min(30, max(2, Int((log(0.01) / log(1 - share)).rounded(.up))))
  }

  /// The groups from sweep to sweep: those found keep their ids while they keep passing, and those that ended stay,
  /// no longer active, as the side list keeps its rows.
  public struct Tracker: Sendable {
    public private(set) var groups: [Group] = []
    private var next = 1
    /// Each sweep's time, by its number, for the last 256.
    private var times: [Int: Date] = [:]

    public init() {}

    public mutating func clear() { self = Tracker() }

    /// The active groups.
    public var active: [Group] { groups.filter(\.active) }

    /// The group a row is under, while it's active.
    public func group(of id: Int) -> Group? { groups.first { $0.active && $0.members.contains(id) } }

    /// After the sweep numbered `sweep`, at `time`: the rows as they are, each with its sightings recorded to this
    /// sweep. Whether the groups changed.
    @discardableResult
    public mutating func update(members: [Member], sweep: Int, time: Date, rule: Rule) -> Bool {
      let before = groups
      times[sweep] = time
      times = times.filter { sweep - $0.key < SweepBits.capacity }
      let window = max(0, sweep - rule.window + 1)...sweep
      let byID = Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      var taken = Set<Int>()

      // Groups found before: they stay while they keep passing (hysteresis).
      for g in groups.indices where groups[g].active {
        var kept = groups[g].members.compactMap { byID[$0] }.filter {
          $0.narrow && (Hoppers.share($0, in: window) ?? 0) <= 0.8
        }
        let median = Hoppers.median(kept.map(\.level)) ?? groups[g].level
        let raster = Raster(
          origin: Double(groups[g].low), spacing: Double(groups[g].spacing), columnHertz: rule.columnHertz)
        // New channels on its raster at its level join it.
        for m in members
        where !kept.contains(where: { $0.id == m.id }) && m.narrow && !taken.contains(m.id)
          && abs(m.level - median) <= rule.minimum && raster.fits(m.frequency)
          && (Hoppers.share(m, in: window) ?? 1) < 0.5 && m.bits.count(in: window) > 0
          && !groups.contains(where: { $0.active && $0.id != groups[g].id && $0.members.contains(m.id) })
        {
          kept.append(m)
        }
        let stats = Stats(kept, window: window)
        let seenNow = kept.filter { $0.bits.count(in: window) > 0 }.count
        let tolerance = Hoppers.tolerance(stats.union)
        let lastSeen = stats.lastSeen ?? Int.min
        if kept.count >= 8, stats.together <= 2.5, stats.union >= 0.5, stats.union >= 3 * stats.channel,
          seenNow * 2 >= kept.count, sweep - lastSeen <= tolerance
        {
          groups[g] = describe(
            groups[g].id, kept, stats: stats, rule: rule, runFirst: groups[g].runFirst, raster: raster)
          if let t = times[lastSeen] { groups[g].runLast = t }
          taken.formUnion(kept.map(\.id))
        } else {
          Hoppers.trace?(
            "sweep \(sweep): group \(groups[g].id) ends: \(kept.count) channels, together \(stats.together), "
              + "union \(stats.union), channel \(stats.channel), seen \(seenNow), since seen \(sweep - lastSeen) "
              + "of \(tolerance)")
          groups[g].active = false
        }
      }

      // New groups among the rest.
      let candidates = members.filter { m in
        m.narrow && !taken.contains(m.id) && m.bits.count(in: window) > 0 && (Hoppers.share(m, in: window) ?? 1) < 0.5
      }
      for cluster in Hoppers.levelClusters(candidates, within: rule.minimum) where cluster.count >= 8 {
        guard let raster = Raster.fit(cluster, columnHertz: rule.columnHertz) else { continue }
        let on = cluster.filter { raster.fits($0.frequency) }
        guard on.count >= 8, Double(on.count) >= 0.7 * Double(cluster.count) else { continue }
        let stats = Stats(on, window: window)
        // 30 sweeps at least: over fewer, a few unrelated signals' sightings line up by chance too often.
        guard stats.sweeps >= Hoppers.evidence, stats.together <= 2.5,
          stats.unionLowerBound >= 0.5, stats.union >= 3 * stats.channel,
          stats.evenness >= 0.8,
          let run = stats.run(tolerance: Hoppers.tolerance(stats.union)), run.count >= 10,
          sweep - run.upperBound <= Hoppers.tolerance(stats.union)
        else { continue }
        Hoppers.trace?(
          "sweep \(sweep): group \(next) forms: \(on.count) of \(cluster.count), together \(stats.together), union "
            + "\(stats.union) (lower \(stats.unionLowerBound)) over \(stats.sweeps), channel \(stats.channel), evenness "
            + "\(stats.evenness), run \(run.count)")
        var group = describe(
          next, on, stats: stats, rule: rule, runFirst: times[run.lowerBound] ?? time, raster: raster)
        group.runLast = times[run.upperBound] ?? time
        next += 1
        groups.append(group)
        taken.formUnion(on.map(\.id))
      }
      return groups != before
    }

    /// A group's row from its channels.
    func describe(_ id: Int, _ members: [Member], stats: Stats, rule: Rule, runFirst: Date, raster: Raster?) -> Group {
      let sorted = members.sorted { $0.frequency < $1.frequency }
      let spacing = raster.map { Int64($0.spacing.rounded()) } ?? 0
      let channels = raster.map { r in Set(members.map { r.index($0.frequency) }).count } ?? members.count
      let began = members.compactMap(\.firstSeen).min() ?? runFirst
      return Group(
        id: id, members: sorted.map(\.id), low: sorted.first?.frequency ?? 0, high: sorted.last?.frequency ?? 0,
        spacing: spacing, channels: channels, level: Hoppers.median(members.map(\.level)) ?? 0,
        seenShare: stats.union, channelShare: stats.channel, together: stats.together, columnHertz: rule.columnHertz,
        began: began,
        runFirst: runFirst, runLast: runFirst)
    }
  }

  /// The share of a row's sweeps in `window` it was seen in, counted from when it was first seen.
  static func share(_ m: Member, in window: ClosedRange<Int>) -> Double? {
    guard let first = m.bits.first, first <= window.upperBound else { return nil }
    let from = max(first, window.lowerBound)
    return Double(m.bits.count(in: from...window.upperBound)) / Double(window.upperBound - from + 1)
  }

  static func median(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    let s = values.sorted()
    return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
  }

  /// Rows whose levels lie within `within` dB of their group's middle level, the strongest first: one reader at one
  /// distance has flat levels, and readers at different distances part by level.
  static func levelClusters(_ members: [Member], within: Double) -> [[Member]] {
    var clusters: [[Member]] = []
    for m in members.sorted(by: { $0.level > $1.level }) {
      if let last = clusters.last, let median = median(last.map(\.level)), abs(m.level - median) <= within {
        clusters[clusters.count - 1].append(m)
      } else {
        clusters.append([m])
      }
    }
    return clusters
  }

  /// Channels at a regular spacing: `origin` plus a whole number of `spacing`s, each within a column.
  struct Raster: Equatable {
    var origin: Double
    var spacing: Double
    var columnHertz: Double

    func index(_ hertz: Int64) -> Int { Int(((Double(hertz) - origin) / spacing).rounded()) }
    func fits(_ hertz: Int64) -> Bool {
      let k = Double(index(hertz))
      return abs(Double(hertz) - origin - k * spacing) <= columnHertz * 1.0 + 1
    }

    /// The chance that `k` or more of `n` scattered tops land within a column of a raster's channels, each with
    /// chance `p` (the binomial tail).
    static func chance(_ k: Int, of n: Int, p: Double) -> Double {
      guard k > 0 else { return 1 }
      guard p < 1 else { return 1 }
      var total = 0.0
      for i in k...max(k, n) {
        // log of C(n, i) p^i (1 − p)^(n − i)
        let logTerm = lgamma(Double(n + 1)) - lgamma(Double(i + 1)) - lgamma(Double(n - i + 1))
          + Double(i) * log(p) + Double(n - i) * log(1 - p)
        total += exp(logTerm)
      }
      return min(1, total)
    }

    /// The raster most of `members` sit on: the widest spacing (two columns at least, as a raster of one column fits
    /// anything) that puts 70 % of them within a column of a channel, with the origin where they sit within it (their
    /// circular mean), the spacing then refined by least squares. A narrower spacing always fits as many (half of it
    /// fits all the same), and a reader's sidebands, beside its channels, fit none. Nil when none does.
    static func fit(_ members: [Member], columnHertz: Double) -> Raster? {
      guard columnHertz > 0 else { return nil }
      let columns = members.map { Double($0.frequency) / columnHertz }.sorted()
      guard columns.count >= 2, let lowest = columns.first, let highest = columns.last else { return nil }
      let needed = Int((0.7 * Double(columns.count)).rounded(.up))
      // Wide enough for 8 channels across the members, down to 2 columns, a twentieth of a column at a time.
      var spacing = (highest - lowest) / 7
      // So many spacings tried, one fits most of a few scattered tops by chance (11 tops of a 2.4 GHz band's
      // bursts, 1.3 MHz apart): a raster counts only where that many on it would happen by chance under 1 % of the
      // time over all the spacings tried.
      let tries = max(1.0, (spacing - 2) / 0.05)
      while spacing >= 2 {
        var sx = 0.0
        var sy = 0.0
        for c in columns {
          let angle = 2 * Double.pi * c / spacing
          sx += cos(angle)
          sy += sin(angle)
        }
        var phase = atan2(sy, sx) / (2 * .pi) * spacing
        if phase < 0 { phase += spacing }
        let on = columns.filter { abs(remainder($0 - phase, spacing)) <= 1 }
        if on.count >= needed, Self.chance(on.count, of: columns.count, p: min(1, 2 / spacing)) * tries < 0.01,
          let first = on.first
        {
          var num = 0.0
          var den = 0.0
          for c in on {
            let k = ((c - first) / spacing).rounded()
            guard k != 0 else { continue }
            num += k * (c - first)
            den += k * k
          }
          let refined = den > 0 ? num / den : spacing
          return Raster(origin: first * columnHertz, spacing: refined * columnHertz, columnHertz: columnHertz)
        }
        spacing -= 0.05
      }
      return nil
    }
  }

  /// What the six tests go by, over a window of sweeps.
  struct Stats {
    /// The share of the window's sweeps (from the earliest channel's first sighting) any channel was seen in.
    var union = 0.0
    /// The same, 3.3 standard errors lower for the sweeps counted. The test is made every sweep, over windows that
    /// overlap, so a 99 % bound let unrelated signals through in 5 runs of 1,000 (`HoppersTests`).
    var unionLowerBound = 0.0
    /// The middle channel's share.
    var channel = 0.0
    /// Channels seen in a sweep that saw any, on average.
    var together = 0.0
    /// How evenly the channels were used: the entropy of their sightings over the most it could be (1 for even).
    var evenness = 0.0
    var lastSeen: Int?
    /// The sweeps counted: from the earliest channel's first sighting to now, within the window.
    var sweeps = 0
    /// Each sweep of the window: whether any channel was seen.
    var any: [(sweep: Int, seen: Bool)] = []

    init(_ members: [Member], window: ClosedRange<Int>) {
      guard !members.isEmpty else { return }
      let from = max(window.lowerBound, members.compactMap(\.bits.first).min() ?? window.lowerBound)
      guard from <= window.upperBound else { return }
      var seenSweeps = 0
      var total = 0
      let bits = members.map(\.bits)
      for s in from...window.upperBound {
        var n = 0
        for b in bits where b.seen(at: s) { n += 1 }
        any.append((s, n > 0))
        if n > 0 {
          seenSweeps += 1
          total += n
          lastSeen = s
        }
      }
      self.sweeps = window.upperBound - from + 1
      let sweeps = Double(self.sweeps)
      union = Double(seenSweeps) / sweeps
      unionLowerBound = union - 3.3 * sqrt(max(union * (1 - union), 0.0) / sweeps)
      together = seenSweeps > 0 ? Double(total) / Double(seenSweeps) : 0
      channel = Hoppers.median(members.compactMap { Hoppers.share($0, in: window) }) ?? 0
      let counts = members.map { Double($0.bits.count(in: from...window.upperBound)) }
      let sum = counts.reduce(0, +)
      if sum > 0, members.count > 1 {
        let entropy = -counts.filter { $0 > 0 }.map { $0 / sum * log($0 / sum) }.reduce(0, +)
        evenness = entropy / log(Double(members.count))
      }
    }

    /// The latest run of sweeps that saw a channel, gaps of up to `tolerance` sweeps bridged.
    func run(tolerance: Int) -> ClosedRange<Int>? {
      guard let last = lastSeen else { return nil }
      var first = last
      var gap = 0
      for (sweep, seen) in any.reversed() where sweep <= last {
        if seen {
          first = sweep
          gap = 0
        } else {
          gap += 1
          if gap > tolerance { break }
        }
      }
      return first...last
    }
  }
}

extension Hoppers {
  /// The narrow tops of the held line, followed sweep by sweep, each with its sightings: the channels a hopper is
  /// looked for among. They're kept apart from the side list's rows, which open on a signal seen in two sweeps of three:
  /// a hopper's channel, caught in about one sweep of fifty, rarely would.
  public struct Channels: Sendable {
    public struct Channel: Equatable, Sendable {
      public var id: Int
      /// Its column from the graph's left, and its held row there.
      public var column: Int
      public var row: Int
      public var bits = SweepBits()
      public var firstSeen: Date?
      /// The sweep it was found in.
      var created = 0
    }

    public private(set) var channels: [Channel] = []
    private var next = 1
    /// How far a top may be from a channel's column and be it: the side list's reach.
    static let reach = 2

    public init() {}

    public mutating func clear() { self = Channels() }

    /// After the sweep numbered `sweep`: `tops`, the held line's tops (columns from the graph's left) standing
    /// Minimum height over the floor and their valleys; `liveTops`, the sweep's own tops, the same way; `held`, the
    /// held line's rows; `rbwColumns`, the RBW in columns where known. Tops inside a plateau, unless they stand on it
    /// as spikes, aren't channels. Of held tops closer than an RBW, the strongest is the channel: a reader's sidebands
    /// beside its channel, found first, put a channel half a spacing off its raster. A channel is seen when one of the
    /// sweep's own tops is within `reach` of it: a strong hop's skirts stood Minimum height over the floor channels
    /// away, and one hop was taken for several channels seen together. One not seen for 256 sweeps goes.
    public mutating func update(
      tops: [Int], liveTops: [Int], held: [Int?], plateaus: [Plateaus.Plateau] = [], rbwColumns: Double? = nil,
      sweep: Int, time: Date
    ) {
      let apart = max(Self.reach, Int((rbwColumns ?? 0).rounded(.up)))
      func row(_ c: Int) -> Int { held.indices.contains(c) ? held[c] ?? Int.max : Int.max }
      for top in tops.sorted(by: { row($0) < row($1) }) {
        if plateaus.contains(where: { $0.covers(top) && !$0.spikes.contains(where: { abs($0 - top) <= Self.reach }) }) {
          continue
        }
        if let i = channels.firstIndex(where: { abs($0.column - top) <= apart }) {
          // A stronger top beside a channel: the channel is there.
          if row(top) < row(channels[i].column) - 1 { channels[i].column = top }
          continue
        }
        var channel = Channel(id: next, column: top, row: row(top))
        channel.created = sweep
        channels.append(channel)
        next += 1
      }
      for i in channels.indices {
        let c = channels[i].column
        let seen = liveTops.contains { abs($0 - c) <= Self.reach }
        channels[i].bits.record(seen, at: sweep)
        if seen, channels[i].firstSeen == nil { channels[i].firstSeen = time }
        let heldLo = max(0, c - 1)
        let heldHi = min(held.count - 1, c + 1)
        if heldLo <= heldHi, let row = held[heldLo...heldHi].compactMap({ $0 }).min() { channels[i].row = row }
      }
      channels.removeAll { ch in
        sweep - ch.created >= SweepBits.capacity - 1
          && ch.bits.count(in: max(0, sweep - SweepBits.capacity + 1)...sweep) == 0
      }
    }

    /// The channels as members for `Tracker.update`: `frequency` and `level` give a column's hertz and a row's level.
    public func members(frequency: (Int) -> Int64, level: (Int) -> Double) -> [Member] {
      channels.map {
        Member(
          id: $0.id, column: Double($0.column), frequency: frequency($0.column), level: level($0.row), bits: $0.bits,
          firstSeen: $0.firstSeen)
      }
    }
  }
}
