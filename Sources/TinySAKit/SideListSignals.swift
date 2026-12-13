import Foundation

/// The wideband signals (`Plateaus`) and hopping systems (`Hoppers`) the side list shows as rows of their own, from the
/// hold's state sweep by sweep: what the list's log (`PeakLog`) asks of them, in one place.
public struct SideListSignals: Sendable {
  public private(set) var plateaus = Plateaus.Tracker()
  public private(set) var channels = Hoppers.Channels()
  public private(set) var hoppers = Hoppers.Tracker()
  /// Sweeps taken in: the count the channels' sightings line up by.
  public private(set) var sweeps = 0
  /// The span and graph its trackers follow: another starts them over, as the hold starts over.
  private var span: (start: Int64, stop: Int64, graph: Graph)?
  /// When each plateau was first found, by number.
  private var born: [Int: Date] = [:]
  /// The latest sweeps' own rows, the newest last: blocks are found on the most of them, column by column (`line`),
  /// never on the held line, so what Peak hold time keeps (a minute, a day) never decides what's a block. A day's
  /// hold under a hopping reader ran its neighbouring channels together into "blocks" 910 kHz wide.
  private var recent: [[Int?]] = []
  /// The sweeps that line takes in: enough for a Wi-Fi channel's bursts, caught a few columns a sweep, to fill it.
  static let recentSweeps = 30
  /// A block's sweeps before it's judged one, and the share of them that must light it (`Plateaus.Plateau.litShare`).
  /// Until then the signals inside it are rows of their own, and they join its row once it is, its time the first's.
  static let judged = 10
  static let litEnough = 0.25
  /// The width, in RBWs, past which a block is no single signal's shape and is judged as soon as it's settled.
  static let wideAtOnce = 5.0

  public init() {}

  /// Everything starts over (Clear Peaks, another span, another unit).
  public mutating func clear() { self = SideListSignals() }

  /// What one sweep found.
  public struct Sweep: Sendable {
    /// The plateaus on the latest sweeps' line (`recent`), their columns from the graph's left.
    public var plateaus: [Plateaus.Plateau] = []
    /// The graph's left edge, for the screen's columns the log keeps.
    public var left = 0
    /// The active hopping systems.
    public var groups: [Hoppers.Group] = []
    /// Each active system's channels, by the screen's column: what claims the log's rows on them.
    public var channelColumns: [Int: [Int]] = [:]
    /// How near a row must be to a channel's column to be that channel's.
    public var reach = Hoppers.Channels.reach
    /// Blocks still being judged (`SideListSignals.judged`): the rows inside them are theirs once they're blocks.
    public var forming: [Plateaus.Plateau] = []
    /// When each plateau was first found, by number: a wideband signal's row is timed from then.
    public var born: [Int: Date] = [:]

    /// The plateau a detection at the screen's `column` belongs to: one that covers it, the detection not one of the
    /// spikes standing on it.
    public func plateau(at column: Int) -> Plateaus.Plateau? {
      let c = column - left
      return plateaus.first { p in
        p.covers(c) && !p.spikes.contains { abs($0 - c) <= Hoppers.Channels.reach }
      }
    }

    /// The active system whose channel is at the screen's `column`.
    public func group(at column: Int) -> Hoppers.Group? {
      groups.first { g in channelColumns[g.id]?.contains { abs($0 - column) <= reach } ?? false }
    }
  }

  /// The hold's state after a sweep, the RBW in hertz where known.
  public mutating func take(_ state: PeakHold.State, at time: Date, rbw: Double? = nil) -> Sweep {
    var out = Sweep()
    out.left = state.graph.left
    guard let scale = state.scale, state.minimumRows > 0, let floor = PeakHold.floorRow(in: state) else { return out }
    if let span, span.start != scale.start || span.stop != scale.stop || span.graph != state.graph { clear() }
    span = (scale.start, scale.stop, state.graph)
    let columnHertz = Double(scale.stop - scale.start) / GraphScale.columns(state.graph)
    let rbwColumns = rbw.flatMap { columnHertz > 0 ? $0 / columnHertz : nil }
    let live = state.liveRows
    let liveFloor = state.liveFloor ?? floor
    if !live.isEmpty {
      if recent.last.map({ $0.count != live.count }) ?? false { recent = [] }
      recent.append(live)
      if recent.count > Self.recentSweeps { recent.removeFirst(recent.count - Self.recentSweeps) }
    }
    let line = Self.line(recent) ?? state.rows
    let lineFloor = Self.floor(line) ?? floor
    let skirt = PeakHold.zeroSkirt(line, floor: lineFloor, scale: scale, graph: state.graph)
    let all = plateaus.update(
      held: line, floor: lineFloor, rule: Plateaus.Rule(minimum: state.minimumRows, rbwColumns: rbwColumns),
      live: live.isEmpty ? nil : live, liveFloor: liveFloor)
    // When each was first found, judged or not: its row is timed from then, and the rows seen inside it since are its.
    born = born.filter { b in all.contains { $0.number == b.key } }
    for p in all where born[p.number] == nil { born[p.number] = time }
    let signals = all.filter { p in
      // Not signals: the analyzer's feedthrough at 0 Hz and its skirt (`PeakHold.zeroSkirt`), and its own floor
      // stepping up to the graph's edge (on 0 to 6 GHz, its top 600 MHz stood Minimum height over the rest), a block
      // cut by the edge and wider than a quarter of it.
      Double(scale.start) + p.left * columnHertz > 3 * columnHertz && p.left > Double(skirt)
        && !(p.cut && p.width > GraphScale.columns(state.graph) / 4)
    }
    // A block is lit sweep after sweep. One strong hop, caught in a sweep or two, left its shape on the line for 30
    // sweeps, "908.34 MHz 950 kHz" in a 902-928 MHz recording (3 RBWs), lit in 7 % of them: a block narrower than a
    // single signal's shape can be is judged after 10 sweeps. A wider one (an LTE carrier, a Wi-Fi channel's pieces) is
    // a block once settled, as its pieces' numbers change too often to count 10. Before it's judged, it's forming: the
    // rows of the signals inside it go on as they are, and join its row once it's a block.
    func judged(_ p: Plateaus.Plateau) -> Bool {
      p.age >= Self.judged || (rbwColumns.map { p.width >= Self.wideAtOnce * $0 } ?? false)
    }
    out.plateaus = signals.filter { judged($0) && $0.litShare >= Self.litEnough }
    out.forming = signals.filter { !judged($0) }
    out.born = born
    if !live.isEmpty {
      // The sweep's own tops: the held line's would make what Peak hold time keeps decide the channels.
      channels.update(
        liveTops: state.liveTops.map { $0 - state.graph.left }, liveRows: live, minimum: state.minimumRows,
        plateaus: out.plateaus,
        rbwColumns: rbwColumns, sweep: sweeps, time: time)
      let members = channels.members(
        frequency: { scale.frequency(column: $0 + state.graph.left, of: state.graph) },
        level: { scale.level(atRow: Double($0)) })
      hoppers.update(
        members: members, sweep: sweeps, time: time,
        rule: Hoppers.Rule(minimum: Double(state.minimumRows) * abs(scale.perRow), columnHertz: columnHertz))
      sweeps += 1
    }
    out.groups = hoppers.active
    let byID = Dictionary(channels.channels.map { ($0.id, $0.column + state.graph.left) }, uniquingKeysWith: { a, _ in a })
    for g in out.groups { out.channelColumns[g.id] = g.members.compactMap { byID[$0] } }
    out.reach = max(Hoppers.Channels.reach, Int((rbwColumns ?? 0).rounded(.up)))
    return out
  }

  /// The most of `sweeps`' rows, column by column (the highest level, the lowest row). Nil with none.
  static func line(_ sweeps: [[Int?]]) -> [Int?]? {
    guard var out = sweeps.first else { return nil }
    for rows in sweeps.dropFirst() {
      for c in out.indices where c < rows.count {
        if let r = rows[c] { out[c] = min(out[c] ?? r, r) }
      }
    }
    return out
  }

  /// A line's floor: the middle of its rows.
  static func floor(_ line: [Int?]) -> Int? {
    let seen = line.compactMap { $0 }.sorted()
    return seen.isEmpty ? nil : seen[seen.count / 2]
  }
}
