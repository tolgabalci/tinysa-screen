import Foundation

/// The side list's rows for wideband signals and hopping systems (`SideListSignals`): a wideband signal's row at its
/// block's centre with its width, a hopping system's row of its own with its channels' rows under it.
extension PeakLog {
  /// A hopping system's row's column: off the graph, so no label or detection is ever taken for its signal.
  static let offGraph = -1_000_000

  /// A hopping system's name in the CSV's Group column: "Hop 1".
  public static func groupName(_ id: Int) -> String { "Hop \(id)" }

  /// A wideband signal's width in megahertz for the CSV, to the kilohertz; empty for a narrow one.
  static func widthMegahertz(_ entry: Entry) -> String {
    entry.width.map { String(format: "%.3f", Double($0) / 1e6) } ?? ""
  }

  /// What the list writes after a row's frequency, lighter: a wideband signal's width ("78 MHz", "≥ 40 MHz"), or a
  /// hopping system's channels and spacing ("47 ch, 0.5 MHz"). Nil for a narrow signal.
  public static func afterFrequency(_ entry: Entry) -> String? {
    if let system = entry.system { return system.detail }
    return entry.width.map { Plateaus.widthText(Double($0), cut: entry.widthCut) }
  }

  /// A wideband signal's or a hopping system's tooltip: "Width 78 MHz, 6 dB under its top." Nil for a narrow signal.
  public static func signalTip(_ entry: Entry) -> String? {
    if let system = entry.system { return system.tooltip }
    guard let width = entry.width else { return nil }
    let notes = (entry.widthCut ? ["At the screen's edge."] : []) + entry.widthNotes
    return (["Width \(Plateaus.widthText(Double(width), cut: entry.widthCut)), 6 dB under its top."] + notes)
      .joined(separator: " ")
  }

  /// `rows` as the list shows them: a hopping system's channel rows left out, unless the system is in `expanded`,
  /// when they follow its row, lowest first. The CSV keeps them all.
  /// Channels `kept` stay listed under their system even while it's folded: the list keeps the labelled ones, so every
  /// label on the picture has its row.
  public static func shown(_ rows: [Entry], expanded: Set<Int>, kept: (Entry) -> Bool = { _ in false }) -> [Entry] {
    let systems = Set(rows.compactMap { $0.system != nil ? $0.group : nil })
    var out: [Entry] = []
    for entry in rows {
      if entry.system == nil, let g = entry.group, systems.contains(g) { continue }
      out.append(entry)
      if entry.system != nil, let g = entry.group {
        out += rows.filter { $0.system == nil && $0.group == g && (expanded.contains(g) || kept($0)) }
          .sorted { ($0.frequency, $0.id) < ($1.frequency, $1.id) }
      }
    }
    return out
  }

  /// The open row of the wideband signal's block that a label at the screen's `column` is on, as the latest sweep found
  /// the blocks.
  func plateauRow(at column: Int) -> Int? {
    guard let number = lastSignals.plateau(at: column)?.number else { return nil }
    return entries.indices.first { entries[$0].present && entries[$0].plateau == number }
  }

  /// The rows `ids` joined into the row `keeper` (a wideband signal's pieces into its block's row): its first sighting
  /// and time the earliest of them, its latest sighting the latest, its sweeps the most any of them counted, a label on
  /// any of them on it, and they go, their ids kept in its `joined`. The keeper's index after.
  mutating func join(_ ids: [Int], into keeper: Int) -> Int {
    guard let k = entries.firstIndex(where: { $0.id == keeper }) else { return 0 }
    for id in ids {
      guard let o = entries.first(where: { $0.id == id }) else { continue }
      func earlier(_ a: Date?, _ b: Date?) -> Date? { [a, b].compactMap { $0 }.min() }
      entries[k].firstSeen = earlier(entries[k].firstSeen, o.firstSeen)
      entries[k].began = earlier(entries[k].began, o.began)
      entries[k].came = min(entries[k].came, o.came)
      entries[k].lastSeen = [entries[k].lastSeen, o.lastSeen].compactMap { $0 }.max()
      entries[k].sweepsSeen = max(entries[k].sweepsSeen, o.sweepsSeen)
      entries[k].sweepsSinceBegan = max(entries[k].sweepsSinceBegan, o.sweepsSinceBegan)
      entries[k].sweeps = max(entries[k].sweeps, o.sweeps)
      if o.held, !entries[k].held { (entries[k].held, entries[k].number, entries[k].time) = (true, o.number, o.time) }
      entries[k].byHand = entries[k].byHand || o.byHand
      entries[k].joined += [o.id] + o.joined
    }
    entries.removeAll { ids.contains($0.id) }
    return entries.firstIndex { $0.id == keeper } ?? 0
  }

  /// One sweep's wideband signals and hopping systems into the rows.
  /// The sweeps after a block's row closed within which its block, found again over the same span, takes it back.
  static let blockBack = 30
  /// The widest a wideband signal's pieces join to, in hertz: a 2.4 GHz Wi-Fi channel's 22 MHz.
  static let widestChannel: Int64 = 22_000_000
  /// The most of its sweeps a bursty wideband signal's block is lit in: a carrier on all the time is lit in more.
  static let bursty = 0.9
  /// The widest dip, in RBWs, one channel's pieces join across, or half the narrower piece if that's wider.
  static let dipRBWs = 4.0
  /// Tests' view of the pieces joined: the gap between two pieces' spans, and the spans.
  nonisolated(unsafe) static var joining: ((Int64, ClosedRange<Int64>, ClosedRange<Int64>) -> Void)?

  mutating func takeSignals(_ found: SideListSignals.Sweep, state: PeakHold.State, at sweep: Date) {
    guard let scale = state.scale else { return }
    let perColumn = Double(scale.stop - scale.start) / GraphScale.columns(state.graph)
    // A wideband signal: one row for its block, at its centre, with its width and its typical top, seen when any
    // slice of the block is. Its pieces' rows, opened on the usual evidence as it filled in, and the narrow rows of
    // the bursts it was caught in before, join the earliest of them: one row, with the earliest first sighting and
    // its whole duration, that never jumps back or starts over. A carrier standing on it keeps its own row. The
    // screen's labels stay as they are.
    let left = state.graph.left
    let floor = state.liveFloor ?? PeakHold.floorRow(in: state) ?? 0
    func hertz(_ column: Double) -> Int64 { Int64((Double(scale.start) + perColumn * column).rounded()) }
    // Whether two spans share half the narrower's width.
    func overlapping(_ a: ClosedRange<Int64>, _ b: ClosedRange<Int64>) -> Bool {
      let shared = min(a.upperBound, b.upperBound) - max(a.lowerBound, b.lowerBound)
      return Double(shared) >= 0.5 * Double(min(a.upperBound - a.lowerBound, b.upperBound - b.lowerBound))
    }
    // Blocks being judged claim the open rows inside them.
    for block in found.forming {
      for k in entries.indices where entries[k].present && entries[k].system == nil && entries[k].span == nil {
        let c = entries[k].column - left
        if block.covers(c), !block.spikes.contains(where: { abs($0 - c) <= Hoppers.Channels.reach }) {
          entries[k].forming = block.number
        }
      }
    }
    var handled = Set<Int>()
    let wasOpen = Set(entries.filter { $0.present && $0.span != nil }.map(\.id))
    // The blocks found this sweep for each row, and whether any was seen: a row a wideband signal's pieces joined
    // follows them all, seen once.
    var pieces: [Int: [Plateaus.Plateau]] = [:]
    var seenRows = Set<Int>()
    for plateau in found.plateaus where plateau.settled {
      let span = hertz(plateau.left)...max(hertz(plateau.left), hertz(plateau.right))
      let seen = plateau.seen(live: state.liveRows, liveFloor: floor, minimum: state.minimumRows, reach: found.reach)
      // Its rows: one following it, a detection's inside it, and a block row over half the same span, its own
      // before the tracker gave it another number, and the rows open inside it while it was judged, open or not.
      var mine = entries.indices.filter { k in
        entries[k].system == nil
          && ((entries[k].present
            && (entries[k].plateau == plateau.number || found.plateau(at: entries[k].column)?.number == plateau.number
              || entries[k].span.map { overlapping($0, span) } == true))
            || entries[k].forming == plateau.number)
      }
      // And its pieces' rows that closed as it formed: a row inside it, a signal's or a block's over its span, last
      // seen no more than the sweeps a block is judged over (`SideListSignals.judged`) before it, or its row, began.
      // Older ones, and signals that come back after their own tolerance, keep their rows. Without them, a piece's
      // row stood beside its block's at the same second, the more so as the tracker gave the block new numbers.
      let began = ([found.born[plateau.number]].compactMap { $0 } + mine.map { entries[$0].shownTime }).min()
      if let began {
        let formedSince = began.addingTimeInterval(-Double(SideListSignals.judged) * (sweepTime ?? 0))
        mine += entries.indices.filter { k in
          guard !mine.contains(k), !entries[k].present, entries[k].system == nil, let last = entries[k].lastSeen,
            last >= formedSince
          else { return false }
          return entries[k].span.map { overlapping($0, span) }
            ?? (found.plateau(at: entries[k].column)?.number == plateau.number)
        }
      }
      // The earliest by the time the list shows, which so never moves.
      func since(_ k: Int) -> Date { entries[k].shownTime }
      let i: Int
      if let earliest = mine.min(by: { (since($0), entries[$0].id) < (since($1), entries[$1].id) }) {
        i = join(mine.filter { $0 != earliest }.map { entries[$0].id }, into: entries[earliest].id)
        if !entries[i].present { (entries[i].present, entries[i].missed, entries[i].closedSweep) = (true, 0, nil) }
      } else if let back = entries.indices.filter({ k in
        !entries[k].present && entries[k].system == nil && entries[k].span.map { overlapping($0, span) } == true
          && entries[k].closedSweep.map { sweeps - $0 <= Self.blockBack } == true
      }).min(by: { (since($0), entries[$0].id) < (since($1), entries[$1].id) }), seen {
        // A block found again soon over the same span: its row back, open again from when it began. Its bursts'
        // gaps, or its line no longer flat for a while, closed it and made a row a time.
        i = back
        (entries[i].present, entries[i].missed, entries[i].closedSweep) = (true, 0, nil)
      } else {
        // A row of its own once a sweep sees it, as any signal's: timed from when the block was found, or, if its
        // row closed before (its signal gone for longer than its tolerance), from now.
        guard seen else { continue }
        let before = entries.contains { $0.plateau == plateau.number }
        let since = before ? sweep : found.born[plateau.number] ?? sweep
        var entry = Entry(
          id: nextID, number: 0, column: left, time: since, frequency: 0, megahertz: "", level: 0, dBm: "",
          held: false)
        (entry.came, entry.began, entry.firstSeen, entry.lastSeen) = (since, since, since, since)
        entry.present = true
        nextID += 1
        entries.append(entry)
        i = entries.count - 1
      }
      handled.insert(entries[i].id)
      entries[i].plateau = plateau.number
      // Widened as it fills in, never narrowed while open.
      entries[i].span =
        entries[i].span.map { min($0.lowerBound, span.lowerBound)...max($0.upperBound, span.upperBound) } ?? span
      pieces[entries[i].id, default: []].append(plateau)
      if seen { seenRows.insert(entries[i].id) }
    }
    // One bursty channel's wide pieces, each three RBWs wide at least, open together, no wider together than a 2.4
    // GHz Wi-Fi channel, a dip of four RBWs or half the narrower piece at most between them, and each lit in under 90 %
    // of its sweeps: one row. A Wi-Fi channel's 20 MHz, its bursts
    // caught a few columns a sweep, came in pieces split at dips that weren't there. LTE carriers side by side, lit in
    // 93 % of their sweeps or more, keep their rows: their dips are theirs. So do two carriers a few RBWs wide side
    // by side, and Wi-Fi channels 1 and 6.
    let wide = Double(max(3 * (rbw ?? 0), 4 * perColumn))
    var merged = true
    while merged {
      merged = false
      let open = entries.indices.filter { k in
        entries[k].present && handled.contains(entries[k].id)
          && entries[k].span.map { Double($0.upperBound - $0.lowerBound) >= wide } == true
          && (pieces[entries[k].id] ?? []).allSatisfy { $0.litShare < Self.bursty }
      }
      search: for a in open {
        for b in open where b != a {
          guard let x = entries[a].span, let y = entries[b].span else { continue }
          let union = min(x.lowerBound, y.lowerBound)...max(x.upperBound, y.upperBound)
          guard union.upperBound - union.lowerBound <= Self.widestChannel else { continue }
          // Only across a dip: one channel's pieces stood up to 2.06 MHz apart (RBW 600 kHz, pieces 8.6 and 4.6 MHz
          // wide), two bursty signals 2.2 MHz wide 13 MHz apart are two.
          let gap = max(0, max(x.lowerBound, y.lowerBound) - min(x.upperBound, y.upperBound))
          let narrower = min(x.upperBound - x.lowerBound, y.upperBound - y.lowerBound)
          guard Double(gap) <= max(Self.dipRBWs * (rbw ?? 0), Double(narrower) / 2) else { continue }
          PeakLog.joining?(gap, x, y)
          let first = (entries[a].shownTime, entries[a].id) <= (entries[b].shownTime, entries[b].id)
          let (keep, gone) = first ? (a, b) : (b, a)
          let (keepID, goneID) = (entries[keep].id, entries[gone].id)
          pieces[keepID, default: []] += pieces[goneID] ?? []
          if seenRows.contains(goneID) { seenRows.insert(keepID) }
          let k = join([goneID], into: keepID)
          entries[k].span = union
          handled.insert(keepID)
          merged = true
          break search
        }
      }
    }
    // Each block row as its blocks show it: at the middle of its span (all it has covered while open), as wide, at
    // its highest typical top. Seen once a sweep.
    for i in entries.indices {
      guard let blocks = pieces[entries[i].id], !blocks.isEmpty, let span = entries[i].span else { continue }
      let centre = (Double(span.lowerBound) + Double(span.upperBound)) / 2
      entries[i].column = left + Int(((centre - Double(scale.start)) / perColumn).rounded())
      entries[i].frequency = Int64(centre.rounded())
      entries[i].megahertz = PeakHold.frequency(entries[i].frequency, resolution: perColumn)
        .replacingOccurrences(of: " MHz", with: "")
      entries[i].width = span.upperBound - span.lowerBound
      entries[i].widthCut = blocks.contains(where: \.cut)
      entries[i].widthNotes =
        (blocks.contains(where: \.maybeTwo) ? ["May be two channels side by side."] : [])
        + (blocks.contains(where: \.builtUp) ? ["Built up over time."] : [])
      let top = blocks.map(\.top).min() ?? 0
      entries[i].level = scale.level(atRow: top)
      entries[i].dBm = PeakHold.levelNumber(entries[i].level, resolution: abs(scale.perRow))
      mark(i, seen: seenRows.contains(entries[i].id), at: sweep)
    }
    // A block's row whose block wasn't found this sweep (its line not flat or wide for now, or let go): seen when the
    // sweep lights anything in its span, a top or a run Minimum height over the sweep's floor, as a Wi-Fi channel's
    // bursts do between its found sweeps; missed otherwise, until its tolerance at its own catch rate closes it.
    for i in entries.indices where entries[i].present && entries[i].plateau != nil && !handled.contains(entries[i].id) {
      guard let span = entries[i].span else {
        mark(i, seen: false, at: sweep)
        continue
      }
      let low = max(0, Int(((Double(span.lowerBound) - Double(scale.start)) / perColumn).rounded(.down)))
      let high = min(
        state.liveRows.count - 1, Int(((Double(span.upperBound) - Double(scale.start)) / perColumn).rounded(.up)))
      // As a found block is seen (`Plateaus.Plateau.seen`): a run of the side list's reach Minimum height up.
      let area = Plateaus.Plateau(left: Double(low), right: Double(high), top: 0, highest: 0)
      let lit = low <= high
        && (state.liveTops.contains { (low...high).contains($0 - left) }
          || area.seen(live: state.liveRows, liveFloor: floor, minimum: state.minimumRows, reach: found.reach))
      mark(i, seen: lit, at: sweep)
    }
    for i in entries.indices where wasOpen.contains(entries[i].id) && !entries[i].present {
      entries[i].closedSweep = sweeps
    }
    // A hopping system: a row of its own, timed from when its first channel was first seen, its duration its run.
    for group in found.groups {
      let level = group.level
      let (range, detail) = group.text
      // Its latest row: after an hour, the one continuing it.
      let i =
        entries.lastIndex { $0.system != nil && $0.group == group.id }
        ?? {
          var entry = Entry(
            id: nextID, number: 0, column: Self.offGraph, time: group.began, frequency: group.low,
            megahertz: "", level: level, dBm: "", held: false)
          entry.came = sweep
          entry.group = group.id
          nextID += 1
          entries.append(entry)
          return entries.count - 1
        }()
      entries[i].system = Entry.System(range: range, detail: detail, tooltip: group.tooltip)
      // Timed from when it began, unless it continues an earlier hour's row: then from that hour's end.
      if entries[i].continues == nil {
        entries[i].time = group.began
        entries[i].began = group.began
        entries[i].firstSeen = group.runFirst
      }
      entries[i].frequency = group.low
      // The CSV's frequency: the range in megahertz, a plain hyphen between.
      entries[i].megahertz =
        String(format: "%.3f", Double(group.low) / 1e6) + "-" + String(format: "%.3f", Double(group.high) / 1e6)
      entries[i].level = level
      entries[i].dBm = PeakHold.levelNumber(level, resolution: abs(scale.perRow))
      entries[i].lastSeen = group.runLast
      // Open while it's active, as any signal's row while it's seen: an active reader's row looks live.
      entries[i].present = true
    }
    // A system no longer active: its row closed, there for its time.
    for i in entries.indices where entries[i].present && entries[i].system != nil {
      if !found.groups.contains(where: { $0.id == entries[i].group }) { entries[i].present = false }
    }
    // Its channels' rows: under it.
    for i in entries.indices where entries[i].system == nil && entries[i].width == nil {
      if let group = found.group(at: entries[i].column) { entries[i].group = group.id }
    }
    // A system began when the first of its channels was first seen, its channels' rows among them: its first hour's
    // row.
    for i in entries.indices where entries[i].system != nil && entries[i].continues == nil {
      let id = entries[i].group
      let earliest = entries.filter { $0.system == nil && $0.group == id }.map(\.shownTime).min()
      if let earliest, earliest < entries[i].time {
        (entries[i].time, entries[i].began) = (earliest, earliest)
      }
    }
  }
}
