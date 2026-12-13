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

  /// Another's sightings as well, both recorded to the same sweep: one row's bits, joined.
  public mutating func merge(_ other: SweepBits) {
    guard let latest, other.latest == latest else { return }
    let both = (w0 & other.w0).nonzeroBitCount + (w1 & other.w1).nonzeroBitCount + (w2 & other.w2).nonzeroBitCount
      + (w3 & other.w3).nonzeroBitCount
    (w0, w1, w2, w3) = (w0 | other.w0, w1 | other.w1, w2 | other.w2, w3 | other.w3)
    seenCount += other.seenCount - both
    first = [first, other.first].compactMap { $0 }.min()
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
    /// Its raster's origin, in hertz: a channel of it.
    var origin = 0.0
    /// The sweep it ended in, once it has.
    var ended: Int?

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
      // Before its raster is found (`provisional`), its channels alone.
      let detail = spacing > 0 ? "\(channels) ch, \(Hoppers.spacingText(spacing))" : "\(channels) ch"
      return ("\(f(low))–\(f(high)) \(unit.name)", detail)
    }

    /// Its tooltip: "Hopping over 47 channels 0.5 MHz apart. Seen in 92 % of sweeps, each channel in about 2 %."
    public var tooltip: String {
      var s = "Hopping over \(channels) channels"
      s += spacing > 0 ? " \(Hoppers.spacingText(spacing)) apart. " : ". "
      s += "Seen in \(Int((seenShare * 100).rounded())) % of sweeps, each channel in about "
      s += "\(max(1, Int((channelShare * 100).rounded()))) %."
      if probablyMore { s += " Probably more than one transmitter." }
      return s
    }
  }

  /// The sweeps a group's channels must have been looked at over before it's a hopping system.
  static let evidence = 30
  /// A system before its raster is found: this many channels at one level, each seen in under `scattered` of the
  /// sweeps. A hopper lights one or two a sweep and others the next, few again soon; fixed signals, however many
  /// at a level, light their own few again and again. Ten sensors are ten channels at most, and a reader with
  /// fewer channels than this is found once its raster is.
  static let provisional = 16
  static let scattered = 0.1
  /// How seldom a system may be seen and be one: a swept analyzer catches a hop only when its sweep crosses the hop's
  /// channel while it dwells there, so a reader is seen in a share of the sweeps that depends on the sweep's time and
  /// the reader's dwell: three in four for a UHF RFID reader in one recording, one in four in another. A system
  /// without a raster is one when its lower bound is past this and it's seen five times as often as its channels, its
  /// 16 channels keeping fixed signals out, and one found is one while it's seen this often.
  static let seldomSeen = 0.1
  /// How far one reader's channels' levels spread, caught at the middle of a hop or its edge: -1 to -15 dBm in a
  /// recording of a UHF RFID reader. A group over a system's band within this of its level is that system's.
  static let readerSpread = 15.0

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
        // At its level where `m` is: within Minimum height of its channels nearest it.
        func atItsLevel(_ m: Member) -> Bool {
          abs(m.level - (Hoppers.local(m, among: kept) ?? median)) <= rule.minimum
        }
        var raster: Raster? =
          groups[g].spacing > 0
          ? Raster(origin: groups[g].origin, spacing: Double(groups[g].spacing), columnHertz: rule.columnHertz) : nil
        // A provisional one's raster, once its channels and the band's at its level show one.
        if raster == nil {
          let around = members.filter { m in
            kept.contains { $0.id == m.id }
              || (m.narrow && atItsLevel(m) && (Hoppers.share(m, in: window) ?? 1) < 0.5
                && m.bits.count(in: window) > 0 && m.frequency >= groups[g].low && m.frequency <= groups[g].high)
          }
          if around.count >= 8, let fitted = Raster.fit(around, columnHertz: rule.columnHertz),
            Double(around.filter { fitted.fits($0.frequency) }.count) >= Raster.share * Double(around.count)
          {
            raster = fitted
            Hoppers.trace?("sweep \(sweep): group \(groups[g].id) finds its raster")
          }
        }
        // New channels on its raster at its level join it, or, before it has one, within its band.
        for m in members
        where !kept.contains(where: { $0.id == m.id }) && m.narrow && !taken.contains(m.id)
          && atItsLevel(m)
          && (raster?.fits(m.frequency) ?? (m.frequency >= groups[g].low && m.frequency <= groups[g].high))
          && (Hoppers.share(m, in: window) ?? 1) < 0.5 && m.bits.count(in: window) > 0
          && !groups.contains(where: { $0.active && $0.id != groups[g].id && $0.members.contains(m.id) })
        {
          kept.append(m)
        }
        let stats = Stats(kept, window: window)
        // Whether it's on: any hop at its level within its band, on its raster or a stray beside it.
        let spacing = raster.map { Int64($0.spacing.rounded()) } ?? 0
        let band = members.filter { m in
          kept.contains { $0.id == m.id }
            || (m.narrow && atItsLevel(m) && (Hoppers.share(m, in: window) ?? 1) < 0.5
              && m.frequency >= groups[g].low - spacing && m.frequency <= groups[g].high + spacing)
        }
        let seen = Stats(band, window: window)
        let seenNow = kept.filter { $0.bits.count(in: window) > 0 }.count
        // It goes once none of its band's hops has been seen for its catch rate's tolerance or the sweeps of evidence,
        // whichever is longer: a reader seen in a sweep of four went unseen for 16 sweeps, past its tolerance of 15,
        // and hopped on unseen as a row, its system ended. One that stops ends that long after.
        let tolerance = Hoppers.tolerance(seen.union)
        let lastSeen = seen.lastSeen ?? Int.min
        if kept.count >= 8, stats.together <= 2.5, seen.union >= Hoppers.seldomSeen, seen.union >= 3 * stats.channel,
          seenNow * 2 >= kept.count, sweep - lastSeen <= max(tolerance, Hoppers.evidence)
        {
          let began = groups[g].began
          groups[g] = describe(
            groups[g].id, kept, band: band, stats: stats, rule: rule, runFirst: groups[g].runFirst, raster: raster)
          groups[g].began = min(began, groups[g].began)
          groups[g].seenShare = seen.union
          if let t = times[lastSeen] { groups[g].runLast = t }
          taken.formUnion(kept.map(\.id))
        } else {
          Hoppers.trace?(
            "sweep \(sweep): group \(groups[g].id) ends: \(kept.count) channels, together \(stats.together), "
              + "union \(seen.union), channel \(stats.channel), seen \(seenNow), since seen \(sweep - lastSeen) "
              + "of \(tolerance)")
          groups[g].active = false
          groups[g].ended = sweep
        }
      }

      // New groups among the rest.
      let candidates = members.filter { m in
        m.narrow && !taken.contains(m.id) && m.bits.count(in: window) > 0 && (Hoppers.share(m, in: window) ?? 1) < 0.5
      }
      for cluster in Hoppers.levelClusters(candidates, within: rule.minimum) where cluster.count >= 8 {
        let fitted = Raster.fit(cluster, columnHertz: rule.columnHertz)
        let fits = fitted.map { r in cluster.filter { r.fits($0.frequency) } } ?? []
        // Without a raster yet, a provisional system: many channels at one level, each rarely seen (`provisional`).
        let scattered = cluster.filter { (Hoppers.share($0, in: window) ?? 1) < Hoppers.scattered }
        // The tests, on its raster or, without one, as a provisional system.
        typealias Passed = (on: [Member], stats: Stats, band: [Member], seen: Stats, run: ClosedRange<Int>)
        func passes(_ raster: Raster?) -> Passed? {
          let on = raster == nil ? scattered : fits
          guard raster != nil || scattered.count >= Hoppers.provisional else { return nil }
          let stats = Stats(on, window: window)
          // Whether it's on: any hop at its level within its band, on its raster or a stray beside it. An RFD40's
          // hops at an RBW of 300 kHz fell beside its raster's channels in a sweep of three.
          let spacing = raster.map { Int64($0.spacing.rounded()) } ?? 0
          let (low, high) = (on.map(\.frequency).min() ?? 0, on.map(\.frequency).max() ?? 0)
          let band = cluster.filter { $0.frequency >= low - spacing && $0.frequency <= high + spacing }
          let seen = Stats(band, window: window)
          // 30 sweeps at least: over fewer, a few unrelated signals' sightings line up by chance too often.
          guard stats.sweeps >= Hoppers.evidence, stats.together <= 2.5,
            seen.unionLowerBound >= (raster == nil ? Hoppers.seldomSeen : 0.5),
            seen.union >= (raster == nil ? 5 : 3) * stats.channel,
            stats.evenness >= 0.8,
            let run = seen.run(tolerance: Hoppers.tolerance(seen.union)), run.count >= 10,
            sweep - run.upperBound <= Hoppers.tolerance(seen.union)
          else { return nil }
          return (on, stats, band, seen, run)
        }
        let onRaster = fits.count >= 8 && Double(fits.count) >= Raster.share * Double(cluster.count) ? fitted : nil
        // A raster that fits but whose system is seen too seldom for its test may still be a provisional one: a
        // reader seen in a sweep of four, its channels in two level groups, had a raster in each.
        let tried = onRaster.flatMap { r in passes(r).map { (r as Raster?, $0) } } ?? passes(nil).map { (nil, $0) }
        guard let (raster, found) = tried else { continue }
        let (on, stats, band, seen, run) = found
        var group = describe(
          next, on, band: band, stats: stats, rule: rule, runFirst: times[run.lowerBound] ?? time, raster: raster)
        group.seenShare = seen.union
        group.runLast = times[run.upperBound] ?? time
        Hoppers.trace?(
          "sweep \(sweep): group \(group.id) forms: \(on.count) of \(cluster.count), together \(stats.together), union "
            + "\(seen.union) (lower \(seen.unionLowerBound)) over \(stats.sweeps), channel \(stats.channel), evenness "
            + "\(stats.evenness), run \(run.count)")
        // On a spacing consistent with another's, or one not known yet.
        func consistent(_ a: Int64, _ b: Int64) -> Bool {
          guard a > 0, b > 0 else { return true }
          let ratio = Double(max(a, b)) / Double(min(a, b))
          return abs(ratio - ratio.rounded()) <= 0.05 * ratio.rounded()
        }
        // A shadow: one over half an active one's band or more, on a consistent spacing, further from its level than
        // a reader's spread. A reader's hops stood with tops 30 to 50 dB under them beside them, which made a system
        // of their own at -59 dBm before the reader's, at -8 dBm, formed: two rows for one reader. The stronger one is
        // its row: a stronger one forming takes over the shadow's row and its first start, and a weaker one forming is
        // a shadow and no system. Two readers on one band that far apart in level are one row too.
        if let a = groups.firstIndex(where: { o in
          o.active && abs(o.level - group.level) > Hoppers.readerSpread && consistent(o.spacing, group.spacing)
            && Double(min(o.high, group.high) - max(o.low, group.low))
              >= 0.5 * Double(min(o.high - o.low, group.high - group.low))
        }) {
          if group.level > groups[a].level {
            Hoppers.trace?("sweep \(sweep): group \(groups[a].id) was a shadow; the stronger one takes its row")
            group.id = groups[a].id
            group.began = min(group.began, groups[a].began)
            group.runFirst = groups[a].runFirst
            groups[a] = group
          } else {
            Hoppers.trace?("sweep \(sweep): a shadow of group \(groups[a].id), no system")
          }
          taken.formUnion(on.map(\.id))
          continue
        }
        // One over half an active one's band or more, within a reader's spread of its level, on a spacing consistent
        // with its (or one not known yet), is that one's: its channels join it, its range the two's. The channels of
        // one reader just past a provisional system's range, which only takes channels inside it, made a second system
        // beside the first, and so did one reader's channels caught low: its levels ran from -1 to -15 dBm, and the low
        // ones, a level group of their own, stood more than Minimum height under the rest.
        if let a = groups.firstIndex(where: { o in
          o.active && abs(o.level - group.level) <= Hoppers.readerSpread && consistent(o.spacing, group.spacing)
            && Double(min(o.high, group.high) - max(o.low, group.low))
              >= 0.5 * Double(min(o.high - o.low, group.high - group.low))
        }) {
          groups[a].members += group.members.filter { !groups[a].members.contains($0) }
          (groups[a].low, groups[a].high) = (min(groups[a].low, group.low), max(groups[a].high, group.high))
          groups[a].began = min(groups[a].began, group.began)
          Hoppers.trace?("sweep \(sweep): its channels join group \(groups[a].id)")
          taken.formUnion(on.map(\.id))
          continue
        }
        // One that ended within the sweeps of evidence, over most of the same band at the same spacing, is the same
        // system back: its row again, from when it began. A reader's few sweeps unseen, a chance at a catch rate of
        // 70 % that comes every few hundred sweeps, ended it and made a row a time.
        if let old = groups.lastIndex(where: { o in
          !o.active && o.ended.map { sweep - $0 <= Hoppers.evidence } == true
            && (o.spacing == 0 || group.spacing == 0
              || abs(Double(o.spacing - group.spacing)) <= 0.05 * Double(group.spacing))
            && Double(min(o.high, group.high) - max(o.low, group.low))
              >= 0.5 * Double(min(o.high - o.low, group.high - group.low))
        }) {
          group.id = groups[old].id
          group.began = min(group.began, groups[old].began)
          group.runFirst = groups[old].runFirst
          Hoppers.trace?("sweep \(sweep): it's group \(group.id) back")
          groups[old] = group
          taken.formUnion(on.map(\.id))
          continue
        }
        next += 1
        groups.append(group)
        taken.formUnion(on.map(\.id))
      }
      return groups != before
    }

    /// A group's row from its channels, and every channel at its level within its band (`band`): its channels are
    /// the raster's channels any of them is on, and it began when the first of them was first seen.
    func describe(
      _ id: Int, _ members: [Member], band: [Member], stats: Stats, rule: Rule, runFirst: Date, raster: Raster?
    ) -> Group {
      let sorted = members.sorted { $0.frequency < $1.frequency }
      let spacing = raster.map { Int64($0.spacing.rounded()) } ?? 0
      let onSlots = raster.map { r in members.filter { r.fits($0.frequency) }.map { r.index($0.frequency) } } ?? []
      // Within its range: a stray beyond its end channels isn't a channel of it.
      let slots = raster.map { r in
        Set((members + band).map { r.index($0.frequency) }.filter {
          $0 >= (onSlots.min() ?? .min) && $0 <= (onSlots.max() ?? .max)
        })
      } ?? []
      let channels = raster == nil ? members.count : slots.count
      let began = (members + band).compactMap(\.firstSeen).min() ?? runFirst
      // Its range from its raster's lowest and highest channels, each where its rows on it are: a row between two
      // channels, nearer the edge, isn't its end.
      func slot(_ k: Int?) -> Int64? {
        guard let raster, let k else { return nil }
        let on = members.filter { raster.index($0.frequency) == k && raster.fits($0.frequency) }.map(\.frequency)
        return on.isEmpty ? nil : on.reduce(0, +) / Int64(on.count)
      }
      var group = Group(
        id: id, members: sorted.map(\.id), low: slot(onSlots.min()) ?? sorted.first?.frequency ?? 0,
        high: slot(onSlots.max()) ?? sorted.last?.frequency ?? 0,
        spacing: spacing, channels: channels, level: Hoppers.median(members.map(\.level)) ?? 0,
        seenShare: stats.union, channelShare: stats.channel, together: stats.together, columnHertz: rule.columnHertz,
        began: began,
        runFirst: runFirst, runLast: runFirst)
      group.origin = raster?.origin ?? Double(group.low)
      return group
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

  /// The members at one level, as their levels run across the band: a member joins the group whose channels nearest
  /// it in frequency (`local`) stand within `within` of it, the nearest group if several, strongest members first. A
  /// UHF RFID reader's channels ran over more than Minimum height across 902-928 MHz, as its antenna's response
  /// does, and grouped at one level for the whole band, they split into three groups too small to be a system. Readers
  /// at different distances still part by level.
  static func levelClusters(_ members: [Member], within: Double) -> [[Member]] {
    var clusters: [[Member]] = []
    for m in members.sorted(by: { $0.level > $1.level }) {
      var best: (index: Int, distance: Int64)?
      for (k, cluster) in clusters.enumerated() {
        guard let level = local(m, among: cluster), abs(m.level - level) <= within,
          let nearest = cluster.map({ abs($0.frequency - m.frequency) }).min()
        else { continue }
        if best.map({ nearest < $0.distance }) ?? true { best = (k, nearest) }
      }
      if let best { clusters[best.index].append(m) } else { clusters.append([m]) }
    }
    return clusters
  }

  /// The level of `group` near `m` in frequency: the middle of its four channels nearest it.
  static func local(_ m: Member, among group: [Member]) -> Double? {
    median(
      group.filter { $0.id != m.id }.sorted { abs($0.frequency - m.frequency) < abs($1.frequency - m.frequency) }
        .prefix(4).map(\.level))
  }

  /// Channels at a regular spacing: `origin` plus a whole number of `spacing`s, each within a column.
  struct Raster: Equatable {
    /// The share of a system's channels on its raster: 60 %. An RFD40's channels, placed from a few hundred sweeps'
    /// sightings at an RBW of 300 kHz, fitted 30 of 46 at best; the chance test below is what keeps scattered signals
    /// off a raster.
    static let share = 0.6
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
    /// anything) that puts 60 % of them (`share`) within a column of a channel, at the phase within a column of their
    /// circular mean that puts the most on it, the origin and spacing then refined by least squares. A narrower
    /// spacing always fits as many (half of it fits all the same), and a reader's sidebands, beside its channels, fit
    /// none. Nil when none does.
    static func fit(_ members: [Member], columnHertz: Double) -> Raster? {
      guard columnHertz > 0 else { return nil }
      let columns = members.map { Double($0.frequency) / columnHertz }.sorted()
      guard columns.count >= 2, let lowest = columns.first, let highest = columns.last else { return nil }
      let needed = Int((Self.share * Double(columns.count)).rounded(.up))
      // Wide enough for 8 channels across the members, down to 2 columns, a twentieth of a column at a time.
      var spacing = (highest - lowest) / 7
      // So many spacings tried, one fits most of a few scattered tops by chance (11 tops of a 2.4 GHz band's
      // bursts, 1.3 MHz apart): a raster counts only where that many on it would happen by chance under 1 % of the
      // time over all the spacings tried.
      // Each spacing tried at 9 phases, within a column of the circular mean.
      let tries = max(1.0, (spacing - 2) / 0.05) * 9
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
        // The phase within a column of the circular mean that puts the most on it: a few channels placed between
        // two pull the mean off the rest.
        let mean = phase
        var on: [Double] = []
        for step in [0, -1, 1, -2, 2, -3, 3, -4, 4] {
          let trial = mean + Double(step) / 4
          let fitting = columns.filter { abs(remainder($0 - trial, spacing)) <= 1 }
          if fitting.count > on.count { (on, phase) = (fitting, trial) }
        }
        if on.count >= needed, Self.chance(on.count, of: columns.count, p: min(1, 2 / spacing)) * tries < 0.01 {
          // Origin and spacing by least squares over the channels on it, column = origin + k × spacing: a raster
          // through one channel moved with that channel's stray.
          let ks = on.map { (($0 - phase) / spacing).rounded() }
          let n = Double(on.count)
          let (mk, mc) = (ks.reduce(0, +) / n, on.reduce(0, +) / n)
          let skk = ks.reduce(0) { $0 + ($1 - mk) * ($1 - mk) }
          let skc = zip(ks, on).reduce(0) { $0 + ($1.0 - mk) * ($1.1 - mc) }
          let refined = skk > 0 ? skc / skk : spacing
          let fitted = Raster(
            origin: (mc - refined * mk) * columnHertz, spacing: refined * columnHertz, columnHertz: columnHertz)
          // Kept only if it keeps as many on it: a few strays at the band's ends tilt the line.
          let kept = members.filter { fitted.fits($0.frequency) }.count
          return kept >= on.count
            ? fitted : Raster(origin: phase * columnHertz, spacing: spacing * columnHertz, columnHertz: columnHertz)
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
  /// The narrow tops of the sweeps themselves, followed sweep by sweep, each with its sightings: the channels a hopper
  /// is looked for among. Never the held line's: what Peak hold time keeps (a minute, a day) mustn't decide whether a
  /// system is found, and a day's hold of a reader's fifty channels ran its neighbours together. They're kept apart
  /// from the side list's rows, which open on a signal seen in two sweeps of three: a hopper's channel, caught in about
  /// one sweep of fifty, rarely would.
  ///
  /// A channel is what its strongest sightings say, and where most of them agree. A reader's hop at −8 dBm stood with
  /// tops 30 to 40 dB under it about 0.46 and 0.81 MHz below it, on or beside its neighbours' channels (a UHF RFID
  /// reader beside a tinySA Ultra+ ZS406 on v1.4-345, RBW 300 kHz): the middle of every sighting put a channel's level
  /// anywhere between, and those tops counted as its neighbours' hops.
  public struct Channels: Sendable {
    public struct Channel: Equatable, Sendable {
      public var id: Int
      /// Its column from the graph's left (`position`, rounded), and its level as a row: the strongest of its latest
      /// sightings.
      public var column: Int
      public var row: Int
      public var bits = SweepBits()
      public var firstSeen: Date?
      /// The sweep it was found in.
      var created = 0
      /// Where it is: the mean of its latest strong sightings' middles (within Minimum height of its level) where most
      /// of them agree, within a column.
      var position: Double
      /// Its latest sightings, the newest last.
      var recent: [Sighting] = []
      /// The Minimum height in rows its sightings were last judged by.
      var minimum = 0

      /// Its strong sightings (within Minimum height of its level) where most of them agree, within a column.
      var agreeing: [Sighting] {
        let best = recent.map(\.row).min() ?? row
        let strong = recent.filter { $0.row - best <= minimum }
        return strong.map { s in strong.filter { abs($0.column - s.column) <= 1 } }.max { $0.count < $1.count } ?? []
      }

      /// Its level and place from its sightings. Where most strong sightings agree, within a column: a hop caught as
      /// it began or ended during the sweep's pass stands anywhere within the RBW (two thirds of an RFD40's at 300
      /// kHz did), one caught whole at its channel (the rest, within half a column of it).
      mutating func settle(minimum: Int) {
        self.minimum = minimum
        row = recent.map(\.row).min() ?? row
        let agreeing = self.agreeing
        if !agreeing.isEmpty { position = agreeing.map(\.column).reduce(0, +) / Double(agreeing.count) }
        column = Int(position.rounded())
      }
    }

    struct Sighting: Equatable, Sendable {
      var column: Double
      var row: Int
    }

    public private(set) var channels: [Channel] = []
    private var next = 1
    /// How far a top may be from a channel's column and be it: the side list's reach.
    static let reach = 2
    /// The sightings a channel's level and position are taken from.
    static let sightings = 32

    public init() {}

    public mutating func clear() { self = Channels() }

    /// After the sweep numbered `sweep`: `liveTops`, the sweep's own tops (columns from the graph's left) standing
    /// Minimum height (`minimum` rows) over its floor and their valleys, and `liveRows`, its rows; `rbwColumns`, the
    /// RBW in columns where known. Tops inside a plateau, unless they stand on it as spikes, aren't channels. Of the
    /// sweep's tops closer than an RBW, the strongest is the hop: a reader's sidebands stand beside its channel. A top
    /// within an RBW of a channel is that channel's, and the channel is seen when it's within Minimum height of the
    /// channel's level. One not seen for 256 sweeps goes.
    public mutating func update(
      liveTops: [Int], liveRows: [Int?], minimum: Int, plateaus: [Plateaus.Plateau] = [], rbwColumns: Double? = nil,
      sweep: Int, time: Date
    ) {
      let apart = Double(max(Self.reach, Int((rbwColumns ?? 0).rounded(.up))))
      func row(_ c: Int) -> Int { liveRows.indices.contains(c) ? liveRows[c] ?? Int.max : Int.max }
      var hops: [Int] = []
      for top in liveTops.sorted(by: { row($0) < row($1) }) where row(top) < Int.max {
        if plateaus.contains(where: { $0.covers(top) && !$0.spikes.contains(where: { abs($0 - top) <= Self.reach }) }) {
          continue
        }
        if !hops.contains(where: { Double(abs($0 - top)) <= apart }) { hops.append(top) }
      }
      // A hop's middle: halfway between where it falls 3 dB under its top on either side. Its top's own column is
      // chance where an RBW wider than a few columns flattens it (±3 columns at 300 kHz on 26 MHz).
      func middle(_ c: Int) -> Double {
        let limit = row(c) + max(1, minimum / 2)
        var (low, high) = (c, c)
        while low > 0, row(low - 1) <= limit { low -= 1 }
        while high < liveRows.count - 1, row(high + 1) <= limit { high += 1 }
        return Double(low + high) / 2
      }
      var seen = Set<Int>()
      var taken = Set<Int>()
      for top in hops {
        let r = row(top)
        let hop = middle(top)
        let i: Int
        if let near = channels.indices
          .filter({ abs(channels[$0].position - hop) <= apart && !taken.contains($0) })
          .min(by: { abs(channels[$0].position - hop) < abs(channels[$1].position - hop) })
        {
          i = near
        } else {
          channels.append(
            Channel(id: next, column: Int(hop.rounded()), row: r, created: sweep, position: hop))
          next += 1
          i = channels.count - 1
        }
        taken.insert(i)
        channels[i].recent.append(Sighting(column: hop, row: r))
        if channels[i].recent.count > Self.sightings { channels[i].recent.removeFirst() }
        channels[i].settle(minimum: minimum)
        if r - channels[i].row <= minimum { seen.insert(i) }
      }
      for i in channels.indices {
        channels[i].bits.record(seen.contains(i), at: sweep)
        if seen.contains(i), channels[i].firstSeen == nil { channels[i].firstSeen = time }
      }
      // Two channels closer than an RBW are one: a top within an RBW of a channel is its. One made early of a hop's
      // stray sightings, before its channel had a place, stood halfway between two (seven of an RFD40's 50 did):
      // it joins the one its sightings agree with less than the other's do.
      var k = 0
      while k < channels.count {
        if let j = channels.indices.first(where: {
          $0 != k && abs(channels[$0].position - channels[k].position) <= apart
        }) {
          let (keep, drop) = channels[k].agreeing.count >= channels[j].agreeing.count ? (k, j) : (j, k)
          let gone = channels[drop]
          channels[keep].bits.merge(gone.bits)
          channels[keep].recent = Array((channels[keep].recent + gone.recent).suffix(Self.sightings))
          channels[keep].firstSeen = [channels[keep].firstSeen, gone.firstSeen].compactMap { $0 }.min()
          channels[keep].created = min(channels[keep].created, gone.created)
          channels[keep].settle(minimum: minimum)
          channels.remove(at: drop)
          k = 0
          continue
        }
        k += 1
      }
      channels.removeAll { ch in
        sweep - ch.created >= SweepBits.capacity - 1
          && ch.bits.count(in: max(0, sweep - SweepBits.capacity + 1)...sweep) == 0
      }
    }

    /// The channels as members for `Tracker.update`: `frequency` and `level` give a column's hertz and a row's level.
    public func members(frequency: (Int) -> Int64, level: (Int) -> Double) -> [Member] {
      channels.map { ch in
        // Its fractional column's hertz, between its columns'.
        let c = Int(ch.position.rounded(.down))
        let f = Double(frequency(c)) + (ch.position - Double(c)) * Double(frequency(c + 1) - frequency(c))
        return Member(
          id: ch.id, column: ch.position, frequency: Int64(f.rounded()), level: level(ch.row), bits: ch.bits,
          firstSeen: ch.firstSeen)
      }
    }
  }
}
