import XCTest

@testable import TinySAKit

/// Hopping systems (`Hoppers`) on a small sweep model: each column timed within its sweep, transmitters' dwells and
/// hop sequences, and the side list's presence test at a row's own column. The model's runs take a second or more,
/// so they're on demand (`scripts/scenarios.sh signals`), and the ordinary run checks the tracker on sightings alone.
final class HoppersTests: XCTestCase {
  /// A transmitter: its channels' frequencies, when it's on, its level and how it picks channels.
  struct Transmitter {
    enum Kind {
      /// A hopper: `dwell` seconds on each channel, in a random order.
      case hops(dwell: Double)
      /// On a channel at random moments, caught in about `share` of sweeps.
      case bursts(share: Double)
      /// Always on.
      case carrier
    }
    var channels: [Double]
    var kind: Kind
    var level: Double = -30
    /// Off from and to these seconds.
    var off: [Range<Double>] = []
  }

  /// A swept analyzer over `start`…`stop` hertz: 450 columns, `sweepTime` seconds a sweep, a signal lighting its own
  /// column and the next on each side. Rows are made for each column first seen lit, and seen in a sweep when a
  /// column within 2 of theirs is lit, as the side list tests presence.
  struct Model {
    var start: Double
    var stop: Double
    var sweepTime: Double
    var transmitters: [Transmitter]
    var random: Seeded
    let columns = 450

    var columnHertz: Double { (stop - start) / Double(columns) }
    func column(_ hertz: Double) -> Int { Int(((hertz - start) / columnHertz).rounded()) }

    /// Each transmitter's channel at any time, made as the run goes.
    var hopPlans: [[(until: Double, channel: Int)]] = []
    /// Each burst transmitter's sweeps caught.
    var rows: [Int: (bits: SweepBits, level: Double, firstSeen: Date)] = [:]
    var sweepsWithAny = 0

    init(start: Double, stop: Double, sweepTime: Double, transmitters: [Transmitter], seed: UInt64) {
      self.start = start
      self.stop = stop
      self.sweepTime = sweepTime
      self.transmitters = transmitters
      random = Seeded(seed)
      hopPlans = Array(repeating: [], count: transmitters.count)
    }

    mutating func channel(of t: Int, at time: Double, dwell: Double) -> Int {
      while (hopPlans[t].last?.until ?? -dwell * Double(random.next() % 100) / 100) <= time {
        let from = hopPlans[t].last?.until ?? -dwell * Double(random.next() % 100) / 100
        var order = Array(transmitters[t].channels.indices)
        order.shuffle(using: &random)
        for (i, ch) in order.enumerated() { hopPlans[t].append((from + Double(i + 1) * dwell, ch)) }
      }
      return hopPlans[t].first { $0.until > time }!.channel
    }

    /// One sweep, numbered `n`: the rows' sightings recorded, and the members as the log would give them.
    mutating func sweep(_ n: Int) -> [Hoppers.Member] {
      let t0 = Double(n) * sweepTime
      var lit = [Double?](repeating: nil, count: columns)
      for (i, tx) in transmitters.enumerated() {
        switch tx.kind {
        case .hops(let dwell):
          // The sweep passes each channel's column at its own moment.
          for (k, f) in tx.channels.enumerated() {
            let c = column(f)
            guard c >= 0, c < columns else { continue }
            let at = t0 + sweepTime * Double(c) / Double(columns)
            guard !tx.off.contains(where: { $0.contains(at) }) else { continue }
            if channel(of: i, at: at, dwell: dwell) == k { light(c, tx.level, &lit) }
          }
        case .bursts(let share):
          for f in tx.channels where Double(random.next() % 10_000) / 10_000 < share {
            light(column(f), tx.level, &lit)
          }
        case .carrier:
          for f in tx.channels { light(column(f), tx.level, &lit) }
        }
      }
      if lit.contains(where: { $0 != nil }) { sweepsWithAny += 1 }
      let time = Date(timeIntervalSinceReferenceDate: t0)
      // New rows at lit tops: a column lit whose neighbours aren't higher.
      for c in lit.indices {
        guard let level = lit[c], rows[c] == nil,
          (c == 0 || (lit[c - 1] ?? -.infinity) <= level) && (c == columns - 1 || (lit[c + 1] ?? -.infinity) < level),
          !rows.keys.contains(where: { abs($0 - c) <= 2 })
        else { continue }
        rows[c] = (SweepBits(), level, time)
      }
      for c in Array(rows.keys) {
        let seen = (max(0, c - 2)...min(columns - 1, c + 2)).contains { lit[$0] != nil }
        rows[c]!.bits.record(seen, at: n)
        if seen, let level = lit[c] { rows[c]!.level = max(rows[c]!.level, level) }
      }
      return rows.map { c, row in
        Hoppers.Member(
          id: c, column: Double(c), frequency: Int64(start + Double(c) * columnHertz), level: row.level,
          bits: row.bits, firstSeen: row.firstSeen)
      }
    }

    func light(_ c: Int, _ level: Double, _ lit: inout [Double?]) {
      for d in -1...1 where c + d >= 0 && c + d < columns {
        lit[c + d] = max(lit[c + d] ?? -.infinity, level - (d == 0 ? 0 : 3))
      }
    }

    /// The model run for `sweeps` sweeps through a tracker: the tracker, and the first sweep a group was active in.
    mutating func run(_ sweeps: Int, tracker: inout Hoppers.Tracker, each: ((Int, Hoppers.Tracker) -> Void)? = nil)
      -> Int?
    {
      var firstGroup: Int?
      let rule = Hoppers.Rule(columnHertz: columnHertz)
      for n in 0..<sweeps {
        let members = sweep(n)
        tracker.update(members: members, sweep: n, time: Date(timeIntervalSinceReferenceDate: Double(n) * sweepTime),
          rule: rule)
        if firstGroup == nil, !tracker.active.isEmpty { firstGroup = n }
        each?(n, tracker)
      }
      return firstGroup
    }
  }

  static let rfid = (0..<50).map { 902.75e6 + Double($0) * 0.5e6 }

  /// One reader on 50 channels, 0.4 s on each in a random order, 0.54 s sweeps: one system within 60 s, every
  /// channel under it, and its share of sweeps within 10 % of what the sweeps saw.
  func testOneReaderIsOneSystem() throws {
    try onlyOnDemand("signals")
    var model = Model(
      start: 902e6, stop: 928e6, sweepTime: 0.54, transmitters: [Transmitter(channels: Self.rfid, kind: .hops(dwell: 0.4))],
      seed: 7)
    var tracker = Hoppers.Tracker()
    let first = model.run(200, tracker: &tracker)
    XCTAssertNotNil(first)
    XCTAssertLessThan(Double(first ?? .max) * 0.54, 60)
    XCTAssertEqual(tracker.active.count, 1)
    guard let g = tracker.active.first else { return }
    XCTAssertEqual(g.members.count, model.rows.count, "every channel's row under it")
    XCTAssertGreaterThanOrEqual(g.channels, 45)
    XCTAssertEqual(g.spacing, 500_000, accuracy: 10_000)
    let truth = Double(model.sweepsWithAny) / 200
    XCTAssertEqual(g.seenShare, truth, accuracy: 0.1 * truth)
    XCTAssertEqual(tracker.groups.count, 1, "one row throughout")
    XCTAssertEqual(g.text.range, "902.75–927.25 MHz")
    XCTAssertEqual(g.text.detail, "50 ch, 0.5 MHz")
    XCTAssertFalse(g.probablyMore)
  }

  /// Two readers 10 dB apart on channels of their own: two systems. On the same channels, the held levels are the
  /// stronger one's on every channel, so it's one system, said to be probably more than one transmitter.
  func testTwoReaders() throws {
    try onlyOnDemand("signals")
    var apart = Model(
      start: 902e6, stop: 928e6, sweepTime: 0.54,
      transmitters: [
        Transmitter(channels: Array(Self.rfid[0..<25]), kind: .hops(dwell: 0.4), level: -30),
        Transmitter(channels: Array(Self.rfid[25..<50]), kind: .hops(dwell: 0.4), level: -40),
      ], seed: 3)
    var tracker = Hoppers.Tracker()
    apart.run(250, tracker: &tracker)
    XCTAssertEqual(tracker.active.count, 2, "\(tracker.active.map(\.text))")

    var shared = Model(
      start: 902e6, stop: 928e6, sweepTime: 0.54,
      transmitters: [
        Transmitter(channels: Self.rfid, kind: .hops(dwell: 0.4), level: -30),
        Transmitter(channels: Self.rfid, kind: .hops(dwell: 0.4), level: -40),
      ], seed: 4)
    var one = Hoppers.Tracker()
    shared.run(250, tracker: &one)
    XCTAssertEqual(one.active.count, 1)
    XCTAssertEqual(one.active.first?.probablyMore, true, "\(one.active.map(\.together))")
  }

  /// Bluetooth LE advertising on its 3 channels: no system.
  func testThreeChannelsAreNoSystem() throws {
    try onlyOnDemand("signals")
    var model = Model(
      start: 2400e6, stop: 2483.5e6, sweepTime: 0.29,
      transmitters: [Transmitter(channels: [2402e6, 2426e6, 2480e6], kind: .hops(dwell: 0.01))], seed: 5)
    var tracker = Hoppers.Tracker()
    XCTAssertNil(model.run(200, tracker: &tracker))
  }

  /// A carrier on one of the reader's channels isn't one of its channels.
  func testACarrierOnTheRasterIsNoMember() throws {
    try onlyOnDemand("signals")
    var model = Model(
      start: 902e6, stop: 928e6, sweepTime: 0.54,
      transmitters: [
        Transmitter(channels: Self.rfid, kind: .hops(dwell: 0.4)),
        Transmitter(channels: [915.25e6], kind: .carrier, level: -31),
      ], seed: 9)
    var tracker = Hoppers.Tracker()
    model.run(200, tracker: &tracker)
    XCTAssertEqual(tracker.active.count, 1)
    let carrier = model.column(915.25e6)
    let carrierRow = model.rows.keys.first { abs($0 - carrier) <= 2 }
    XCTAssertNotNil(carrierRow)
    XCTAssertFalse(tracker.active.first?.members.contains(carrierRow ?? -1) ?? true)
  }

  /// The reader stops for 30 s: the system's run ends, and when it starts again it's a new row. Paused for a sweep,
  /// the same row goes on.
  func testAReaderThatStops() throws {
    try onlyOnDemand("signals")
    if ProcessInfo.processInfo.environment["HOPPERS_TRACE"] != nil { Hoppers.trace = { print("TRACE", $0) } }
    defer { Hoppers.trace = nil }
    var long = Model(
      start: 902e6, stop: 928e6, sweepTime: 0.54,
      transmitters: [Transmitter(channels: Self.rfid, kind: .hops(dwell: 0.4), off: [80..<110])], seed: 11)
    var tracker = Hoppers.Tracker()
    var endedBy: Int?
    long.run(400, tracker: &tracker) { n, t in
      if endedBy == nil, n * 54 > 8000, t.active.isEmpty { endedBy = n }
    }
    XCTAssertNotNil(endedBy, "the run ended while it was off")
    // Off at 80 s, it ends once none of its hops has been seen for the sweeps of evidence: 30 of 0.54 s.
    XCTAssertLessThan(Double(endedBy ?? .max) * 0.54, 80 + Double(Hoppers.evidence) * 0.54 + 1)
    XCTAssertEqual(tracker.groups.count, 2, "a new row after 30 s")
    XCTAssertEqual(tracker.active.count, 1)

    var short = Model(
      start: 902e6, stop: 928e6, sweepTime: 0.54,
      transmitters: [Transmitter(channels: Self.rfid, kind: .hops(dwell: 0.4), off: [80..<80.6])], seed: 12)
    var same = Hoppers.Tracker()
    short.run(300, tracker: &same)
    XCTAssertEqual(same.groups.count, 1, "a pause of a sweep")
  }

  /// Ten unrelated sensors on a 433.92 MHz channel plan, each caught in 5 % of sweeps, all at one level: a system
  /// in under 1 % of 1,000 runs of 300 sweeps. On demand: it takes seconds.
  func testUnrelatedSensorsAreRarelyASystem() throws {
    try onlyOnDemand("signals")
    let channels = (0..<10).map { 433.47e6 + Double($0) * 100e3 }
    var falseGroups = 0
    if ProcessInfo.processInfo.environment["HOPPERS_TRACE"] != nil { Hoppers.trace = { SignalsReplay.report($0) } }
    defer { Hoppers.trace = nil }
    for seed in 1...1000 {
      var model = Model(
        start: 433.05e6, stop: 434.79e6, sweepTime: 0.2,
        transmitters: [Transmitter(channels: channels, kind: .bursts(share: 0.05))], seed: UInt64(seed))
      var tracker = Hoppers.Tracker()
      if model.run(300, tracker: &tracker) != nil { falseGroups += 1 }
    }
    SignalsReplay.report("false systems from ten sensors: \(falseGroups) of 1000 runs")
    XCTAssertLessThan(falseGroups, 10)
  }

  /// One reader whose channels are caught at two levels 11 dB apart, every other channel low: two level groups over
  /// one band, one system.
  func testOneReaderCaughtAtTwoLevelsIsOneSystem() {
    let columnHertz = 26e6 / 450
    var random = Seeded(22)
    var order = Array(0..<50)
    var bits = Array(repeating: SweepBits(), count: 50)
    var tracker = Hoppers.Tracker()
    let rule = Hoppers.Rule(columnHertz: columnHertz)
    for n in 0..<70 {
      if n % 50 == 0 { order.shuffle(using: &random) }
      for k in 0..<50 { bits[k].record(order[n % 50] == k, at: n) }
      let members = (0..<50).map { k -> Hoppers.Member in
        let column = ((902.75e6 + Double(k) * 0.5e6 - 902e6) / columnHertz).rounded()
        return Hoppers.Member(
          id: k, column: column, frequency: Int64(902e6 + column * columnHertz), level: k % 2 == 0 ? -5 : -16,
          bits: bits[k], firstSeen: bits[k].first.map { Date(timeIntervalSinceReferenceDate: Double($0)) })
      }
      tracker.update(members: members, sweep: n, time: Date(timeIntervalSinceReferenceDate: Double(n)), rule: rule)
    }
    XCTAssertEqual(tracker.active.count, 1, "\(tracker.active.map(\.text))")
  }

  /// Fifty channels 0.5 MHz apart on 902–928 MHz, one seen a sweep in a shuffled order: one system, written as the
  /// list writes it. Sightings alone, no sweep model: milliseconds.
  func testARoundOfChannelsIsOneSystem() {
    let columnHertz = 26e6 / 450
    var random = Seeded(21)
    var order = Array(0..<50)
    var bits = Array(repeating: SweepBits(), count: 50)
    var tracker = Hoppers.Tracker()
    let rule = Hoppers.Rule(columnHertz: columnHertz)
    for n in 0..<60 {
      if n % 50 == 0 { order.shuffle(using: &random) }
      for k in 0..<50 { bits[k].record(order[n % 50] == k, at: n) }
      let members = (0..<50).map { k -> Hoppers.Member in
        let column = ((902.75e6 + Double(k) * 0.5e6 - 902e6) / columnHertz).rounded()
        return Hoppers.Member(
          id: k, column: column, frequency: Int64(902e6 + column * columnHertz), level: -30 - Double(k % 3),
          bits: bits[k], firstSeen: bits[k].first.map { Date(timeIntervalSinceReferenceDate: Double($0)) })
      }
      tracker.update(members: members, sweep: n, time: Date(timeIntervalSinceReferenceDate: Double(n)), rule: rule)
    }
    XCTAssertEqual(tracker.active.count, 1)
    guard let g = tracker.active.first else { return }
    XCTAssertEqual(g.text.range, "902.75–927.25 MHz")
    XCTAssertEqual(g.text.detail, "50 ch, 0.5 MHz")
    XCTAssertEqual(g.seenShare, 1)
    XCTAssertEqual(g.level, -31)
    XCTAssertEqual(g.began, Date(timeIntervalSinceReferenceDate: 0))
    XCTAssertTrue(
      g.tooltip.hasPrefix("Hopping over 50 channels 0.5 MHz apart. Seen in 100 % of sweeps, each channel in about "),
      g.tooltip)
    var provisional = g
    provisional.spacing = 0
    XCTAssertEqual(provisional.text.detail, "50 ch", "before its raster: its channels alone")
    XCTAssertTrue(provisional.tooltip.hasPrefix("Hopping over 50 channels. Seen in"), provisional.tooltip)
    XCTAssertEqual(Hoppers.spacingText(1_000_000), "1 MHz")
    XCTAssertEqual(Hoppers.spacingText(250_000), "0.25 MHz")
    XCTAssertEqual(Hoppers.spacingText(25_000), "25 kHz")
  }

  /// Channels come from the sweeps' own tops, never the held line. A reader's channel and its sideband an RBW apart
  /// are one channel, at the stronger top, whichever was seen first; a channel's level is its strongest sighting's;
  /// a top far under that (a stronger hop's satellite on it) isn't the channel seen; and a strong hop's skirt beside a
  /// channel, not a top, isn't either.
  func testChannelsComeFromTheSweepsTops() {
    var channels = Hoppers.Channels()
    let t = Date(timeIntervalSinceReferenceDate: 0)
    func sweep(_ tops: [Int: Int], skirt: [Int: Int] = [:], _ n: Int) {
      var rows = [Int?](repeating: 200, count: 450)
      for (c, r) in tops.merging(skirt, uniquingKeysWith: { a, _ in a }) { rows[c] = r }
      channels.update(liveTops: Array(tops.keys), liveRows: rows, minimum: 15, rbwColumns: 5.2, sweep: n, time: t)
    }
    sweep([104: 120], 0)  // a sideband alone
    sweep([104: 120, 100: 60], 1)  // the hop, its sideband beside it
    sweep([109: 70], skirt: [100: 150], 2)  // the next channel, the last one's skirt under it
    sweep([101: 64], 3)
    sweep([99: 62], 4)
    sweep([109: 140], 5)  // 70 rows under the channel's level: a satellite of a hop elsewhere
    XCTAssertEqual(channels.channels.map(\.column).sorted(), [100, 109])
    let first = channels.channels.first { $0.column == 100 }
    XCTAssertEqual(first?.row, 60, "the strongest of its sightings")
    XCTAssertEqual(channels.channels.filter { $0.bits.seen(at: 1) }.map(\.column), [100], "one hop, one channel")
    XCTAssertEqual(channels.channels.filter { $0.bits.seen(at: 2) }.map(\.column), [109], "no sighting by a skirt")
    XCTAssertTrue(channels.channels.allSatisfy { !$0.bits.seen(at: 5) }, "no sighting by a satellite")
    let members = channels.members(frequency: { Int64($0) * 1000 }, level: { -Double($0) })
    XCTAssertEqual(members.first { $0.id == first?.id }?.frequency, 100_000, "the mean of 100, 101 and 99")
  }

  func testSweepBits() {
    var bits = SweepBits()
    bits.record(false, at: 0)
    XCTAssertNil(bits.first)
    bits.record(true, at: 3)
    bits.record(true, at: 4)
    XCTAssertEqual(bits.first, 3)
    XCTAssertTrue(bits.seen(at: 3))
    XCTAssertFalse(bits.seen(at: 2), "skipped: not seen")
    XCTAssertEqual(bits.count(in: 0...4), 2)
    XCTAssertEqual(bits.catchRate(at: 6) ?? 0, 2.0 / 4, accuracy: 1e-9)
    bits.record(false, at: 300)
    XCTAssertFalse(bits.seen(at: 4), "older than 256 sweeps")
    XCTAssertFalse(bits.seen(at: 44), "the sweeps skipped")
    XCTAssertEqual(bits.seenCount, 2)
    XCTAssertLessThanOrEqual(MemoryLayout<SweepBits>.size, 80, "32 bytes of bits and a few counts")
  }

  func testTolerance() {
    XCTAssertEqual(Hoppers.tolerance(0.9), 2)
    XCTAssertEqual(Hoppers.tolerance(0.2), 21)
    XCTAssertEqual(Hoppers.tolerance(0.05), 30)
  }
}
