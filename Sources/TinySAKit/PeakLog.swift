import Foundation

/// Every peak the hold has had since the app started, for the window's list beside the screen: a row a peak, kept
/// after the peak has gone from the hold, its level and time brought up to date while it's held (the same number, at
/// most 2 % of the graph's width away), back on its row when it's labelled again with the level it went with, and a
/// new row for a peak that comes again after it went. Only a label added by
/// hand and taken away again (`dismiss`) is taken out, as if it never was, and Clear Peaks takes them all out (`clear`).
public struct PeakLog: Sendable {
  public struct Entry: Identifiable, Equatable, Sendable {
    public let id: Int
    /// The label's number; 0 for a signal the sweeps saw that never had a label.
    public var number: Int
    /// The number as a list shows it: nothing for a signal that never had a label.
    public var shownNumber: String { number > 0 ? "\(number)" : "" }
    /// Where on the screen (its own pixels).
    public var column: Int
    /// When its level came in.
    public var time: Date
    public var frequency: Int64
    /// Megahertz with as many decimals as a column of the graph resolved: "915.200".
    public var megahertz: String
    public var level: Double
    /// Its level as finely as a row of the graph resolved: "−45", "−45.5".
    public var dBm: String
    /// Still in the hold, so on the screen.
    public var held: Bool
    /// Labelled by hand (a ⌘-click on its peak), as it is while it's held, and was when it went.
    public var byHand = false
    /// Its label by hand taken away: the row goes at the next update, unless the rule labels its peak.
    var dismissed = false
    /// When its signal was first and last seen in the live sweeps, over its longest run of them (`Run`), and in how
    /// many sweeps: nil and 0 for the tinySA's markers, whose live levels the list doesn't have.
    public var firstSeen: Date?
    /// When the row came: its level's time then.
    public var came = Date.distantPast
    public var lastSeen: Date?
    public var sweeps = 0
    /// The run of sweeps seeing it now, or last.
    var run: Run?
    /// When its signal was first seen: its level's time as the row came, when the hold saw it (nil for the tinySA's
    /// markers' rows, which go by `time`). It never moves, though a later run of live sweeps that lasts longer gives
    /// the Duration (`firstSeen`).
    public var began: Date?
    /// Its signal seen now: in the latest sweep, or missing from fewer sweeps than its gap tolerance (`tolerance`).
    /// A row whose signal went is closed for good: a signal seen again there gets a new row. `held` says whether a
    /// label is on it, which lasts as long as Peak hold time keeps the peak.
    public var present = false
    /// Sweeps it was seen in, and sweeps taken in since it began: its occupancy, the share of sweeps that caught it.
    public var sweepsSeen = 0
    public var sweepsSinceBegan = 0
    public var occupancy: Double? { sweepsSinceBegan > 0 ? Double(sweepsSeen) / Double(sweepsSinceBegan) : nil }
    /// The row it continues, by id: a signal on for an hour closes its row at "+ 60 mins" and goes on in a new one.
    public var continues: Int?
    /// Sweeps in a row it has been missing from.
    var missed = 0
    /// The level the row stands for in the live sweeps, and the floor's level around it then; its latest live levels;
    /// and how many sweeps in a row its level has stood Minimum height above or below it (`followLevel`).
    var reference: Double?
    var floorReference: Double?
    var recent: [Double] = []
    var rising = 0
    var falling = 0
    var movedSince: Date?
    /// When the hold it came in began (`PeakHold.State.since`): rows from before the hold started over (cleared,
    /// another span) never take a label again.
    var holdSince: Date?
    /// Other labels on its signal now, by number: two tips a column or two apart labelled apart share one row.
    public var sharedBy: [Int] = []
    /// Where its row opened: its column follows its signal's top only this close to it, so two rows never creep onto
    /// one signal.
    var anchor: Int?
    /// A wideband signal's width in hertz, 6 dB under its typical top (`Plateaus`), nil for a narrow one, and whether
    /// the graph's edge cuts it (at least that wide). Its frequency is the block's centre.
    public var width: Int64?
    public var widthCut = false
    /// Notes on a wideband signal's width for its tooltip: it may be two channels side by side, or built up over time.
    public var widthNotes: [String] = []
    /// The wideband signal's block it follows, by number (`Plateaus.Tracker`).
    var plateau: Int?
    /// That block's span in hertz, widened as it fills in while its row is open: what any sweep must light for its
    /// row to be seen, whether or not its block is found that sweep, and where a block found again takes its row back.
    var span: ClosedRange<Int64>?
    /// The block, still being judged, it was inside of while open: its row joins the block's once it's one.
    var forming: Int?
    /// The log's sweep its row closed at, for a block's that may take it back.
    var closedSweep: Int?
    /// The rows that joined this one, by id: a wideband signal's pieces, as its block filled in (`join`).
    public var joined: [Int] = []

    /// The time the list shows: when its signal was first seen, or when its level came in where that wasn't measured
    /// (the tinySA's markers). It never moves.
    public var shownTime: Date { began ?? firstSeen ?? time }

    /// How long its signal was seen: from the first sweep that saw it to the latest. Nil when not measured.
    public var duration: TimeInterval? {
      guard let firstSeen, let lastSeen else { return nil }
      return lastSeen.timeIntervalSince(firstSeen)
    }

    /// Its frequency in its own unit, as the tinySA writes one: kHz under 1 MHz, MHz under 1 GHz, GHz from there, the
    /// decimals the span resolves (as `megahertz` has them), GHz to 3 at most: ("915.20", "MHz"), ("5.800", "GHz").
    public var natural: (number: String, unit: String) { PeakLog.natural(frequency, megahertz: megahertz) }
  }

  /// Sweeps seeing a signal one after another, a gap of up to `bridged` sweeps without it counting as seen.
  struct Run: Equatable, Sendable {
    var first: Date
    var last: Date
    var sweeps: Int
    var missed = 0
  }

  /// Sweeps in a row a signal may be missing from and still be seen throughout: a burst between the sweep's passes
  /// over its frequency, or a top just at the Minimum height, flickers for a sweep or two.
  public static let bridged = 2

  /// A frequency in its own unit (`Entry.natural`), from `megahertz`'s decimals.
  public static func natural(_ hertz: Int64, megahertz: String) -> (number: String, unit: String) {
    let decimals = megahertz.split(separator: ".").dropFirst().first?.count ?? 0
    let value = Double(hertz)
    if hertz < 1_000_000 { return (String(format: "%.\(max(0, decimals - 3))f", value / 1e3), "kHz") }
    if hertz < 1_000_000_000 { return (String(format: "%.\(decimals)f", value / 1e6), "MHz") }
    return (String(format: "%.\(min(3, decimals + 3))f", value / 1e9), "GHz")
  }

  /// How long a row's signal lasted as the list adds it to its time, from the first sighting to the last, rounded
  /// down: nothing under a second, then "+ 1 sec" (1.00 to 1.99 s), "+ 2 secs" up to "+ 299 secs", and from five
  /// minutes in whole minutes, "+ 5 mins", "+ 59 mins", "+ 62 mins".
  public static func lasted(_ entry: Entry) -> String? {
    guard let duration = entry.duration, duration >= 1 else { return nil }
    let whole = Int(duration.rounded(.down))
    if whole >= 300 { return "+ \(whole / 60) mins" }
    return "+ \(whole) sec\(whole == 1 ? "" : "s")"
  }


  /// How the list orders its rows.
  public enum Order: String, CaseIterable, Sendable {
    /// As they came: the oldest at the top, the newest at the bottom.
    case time
    /// By level: the strongest at the top.
    case level
    /// By frequency: the lowest at the top.
    case frequency
  }

  /// The rows as they came, the newest last.
  public internal(set) var entries: [Entry] = []
  /// The hold's period, as its box says it: "Peak hold, last 1:00".
  public private(set) var title = ""
  /// The tinySA's level unit, as the hold has it (`PeakHold.State.unit`): the levels' column says it. dBm when not
  /// known. A list's rows are all in one unit: the hold starts over on another.
  public private(set) var unit = LevelUnit.dBm.name
  /// The next row's id: rows are taken out (`dismiss`), so not their count. Ids only grow, so the rows are in the
  /// order of their ids, and a row with a higher id than any before is new.
  public internal(set) var nextID = 0
  /// How far a peak may have moved and be the same, on the latest graph (`nearby`).
  private var near = 3
  /// The latest sweep counted for Duration.
  private(set) var lastSweep: Date?
  /// The wideband signals the list gives rows of their own (`SideListSignals`).
  public internal(set) var signals = SideListSignals()
  /// What the latest sweep's wideband signals were, for the labels on them.
  var lastSignals = SideListSignals.Sweep()
  /// The tinySA's RBW in hertz, where known: how narrow a signal can be drawn, for the wideband signals' width test.
  public var rbw: Double?
  /// The rows a sweep can change and the rows by column (`RowIndex`), and an update's note of what it changed.
  var rowIndex = RowIndex()
  var tracking = Tracking()
  /// The places of the rows the latest update may have changed, in order: the ones active as it began (open, labelled),
  /// and the ones it made active or added. Nil where it took rows out, or it wasn't a sweep's (`update(markers:)`): any
  /// row may have changed.
  public internal(set) var touched: [Int]?

  public init() {}

  /// Every row taken out (Clear Peaks): the list starts again from the next peak.
  public mutating func clear() {
    entries = []
    rowIndex = RowIndex()
    touched = nil
    lastSweep = nil
    signals.clear()
  }

  /// A label added by hand at the screen's column `column` taken away (a ⌘-click on it): its row goes at the next
  /// update, unless the hold's rule labels its peak too, when the row stays, no longer marked by hand.
  public mutating func dismiss(near column: Int) {
    guard
      let i = entries.indices.last(where: {
        entries[$0].held && entries[$0].byHand && abs(entries[$0].column - column) <= near
      })
    else { return }
    entries[i].dismissed = true
  }

  /// How far a peak may have moved, in the screen's pixels, and still be the same one: 2 % of the graph's width, 3 at
  /// least.
  public static func nearby(_ graph: Graph) -> Int { max(3, (graph.right - graph.left) / 50) }

  /// The rows in `order`: by time, as their signals were first seen, or as they came where not measured; by level, the
  /// strongest first (of two the same, the newer row first); or by frequency, the lowest first (of two the same, the
  /// older row first).
  public func entries(in order: Order, reversed: Bool) -> [Entry] {
    let sorted = entries(in: order)
    return reversed ? sorted.reversed() : sorted
  }

  /// `state` with each label timed as its row: when its signal began (`Entry.shownTime`), so a label and its row give
  /// the same time. The hold times a label from when its held level came in, and a row from when its signal was first
  /// seen: at 5 GHz a label said 2:13:47 over a row that said 2:10:06 (1.8.0).
  public func timed(_ state: PeakHold.State?) -> PeakHold.State? {
    guard var state else { return nil }
    for k in state.peaks.indices {
      if let row = row(forLabel: state.peaks[k].number) { state.peaks[k].time = row.shownTime }
    }
    return state
  }

  /// The row a label is on now: its own, or the row of the signal it shares with another label (`sharedBy`).
  public func row(forLabel number: Int) -> Entry? {
    // A labelled row is an active one: looked for among those alone.
    for i in activePlaces.reversed() where entries[i].held && (entries[i].number == number || entries[i].sharedBy.contains(number)) {
      return entries[i]
    }
    return nil
  }

  /// Whether two rows' times overlap: from when each began to its latest sighting, or now while it's seen. A row that
  /// moved onto the column of one that overlaps it would show the same signal twice (the bands' 2400–2500 MHz: a
  /// short row at 2412.2 MHz, then the next one's column moved onto it).
  func overlaps(_ a: Int, _ b: Int) -> Bool {
    func span(_ e: Entry) -> (Date, Date) {
      (e.shownTime, e.present ? .distantFuture : max(e.lastSeen ?? e.shownTime, e.shownTime))
    }
    let (x, y) = (span(entries[a]), span(entries[b]))
    return x.0 <= y.1 && y.0 <= x.1
  }

  /// Whether a row's signal was still being seen at `time`: it's seen now, or `time` is no later than its last
  /// sighting. A peak labelled again then, showing what the row shows, is that row's signal (the side list's one row
  /// a signal, by what the rows show: two rows of one frequency and level whose times overlap were one signal, 1.8.0).
  static func lasting(_ entry: Entry, at time: Date) -> Bool {
    if entry.present { return true }
    let end = max(entry.lastSeen ?? entry.shownTime, entry.shownTime.addingTimeInterval(entry.duration ?? 0))
    // Before it began too: a label's level can come in a sweep before its signal's row opened.
    return time <= end
  }

  public func entries(in order: Order) -> [Entry] {
    switch order {
    // By the time each row shows (`shownTime`), rows of one time in the order they came: by when they joined, a row
    // timed 11:58:07 sat under one timed 11:58:39 (1.8.0).
    case .time: return entries.sorted { ($0.shownTime, $0.id) < ($1.shownTime, $1.id) }
    case .level: return entries.sorted { ($0.level, $0.id) > ($1.level, $1.id) }
    case .frequency: return entries.sorted { ($0.frequency, $0.id) < ($1.frequency, $1.id) }
    }
  }

  /// The hold as it is now (nil when it's off or starting over) into the list; whether the list changed. While its
  /// labels are being read, the list waits for them.
  ///
  /// Rows follow what the live sweeps see, not the labels: a row opens when a signal stands Minimum height over the
  /// sweep's floor in two of three sweeps (timed from the first), follows it while it's seen, a dropout of up to its
  /// gap tolerance bridged (`tolerance`), and closes when it's gone. Peak hold time and Number of peaks decide the
  /// labels on the screen, not the rows: a label marks the row of its signal (`held`), and makes one where the list
  /// has none for it. A signal on for an hour closes its row at 60 minutes and goes on in a new one (`continues`).
  /// Rows followed labels before, so a signal that lost its label (a stronger one came, more than Number of peaks,
  /// its level fell under the held one) lost its row, and got another when its label came back (1.8.0).
  @discardableResult
  public mutating func update(with state: PeakHold.State?) -> Bool {
    let (beforeTitle, beforeUnit, firstNew) = (title, unit, nextID)
    // The rows active as it begins, and the ones it makes active, are the ones it can change: what it changed is told
    // by those alone. Every row kept as it was, and compared after, made a copy of every row on every sweep (1.8.0).
    beginTracking(compare: !takes(state))
    defer {
      // The rows it added, the newest last.
      var i = entries.count - 1
      while i >= 0, entries[i].id >= firstNew {
        entries[i].holdSince = state?.since
        i -= 1
      }
      endTracking()
    }
    guard let state else {
      signals.clear()  // the hold off or starting over
      for i in activePlaces {
        entries[i].held = false
        entries[i].present = false
      }
      candidates.removeAll()
      return trackedChange() || title != beforeTitle || unit != beforeUnit
    }
    title = state.title
    adopt(state.unit ?? LevelUnit.dBm.name)
    // Labels being read (other levels, another span): the rows wait for them, held as they were.
    guard let scale = state.scale else { return title != beforeTitle || unit != beforeUnit }
    let perColumn = Double(scale.stop - scale.start) / GraphScale.columns(state.graph)  // as the firmware spreads it
    let resolution = state.resolution ?? perColumn  // the frequencies' decimals: coarser at 25 points
    near = Self.nearby(state.graph)
    func reading(_ column: Int, _ row: Int) -> (frequency: Int64, megahertz: String, level: Double, dBm: String) {
      let frequency = scale.frequency(column: column, of: state.graph)
      let level = scale.level(atRow: Double(row))
      return (
        frequency, PeakHold.frequency(frequency, resolution: resolution).replacingOccurrences(of: " MHz", with: ""),
        level, PeakHold.levelNumber(level, resolution: abs(scale.perRow))
      )
    }
    let decibels = Double(state.minimumRows) * abs(scale.perRow)
    labelRows(state.peaks, perColumn: resolution, scale: scale, minimum: decibels, since: state.since, reach: state.reach)
    // A dismissed row is an active one.
    if activePlaces.contains(where: { entries[$0].dismissed }) {
      entries.removeAll(where: \.dismissed)
      rowsTakenOut()
    }
    // Then the sweep, after the labels, so a label's new row is seen in the sweep that brought it; then the labels
    // again, onto the rows the sweep opened for their signals.
    // A sweep taken in changes the log whether or not a row changed: the wideband tracker (`signals`) followed it.
    // The side list keeps the log only when it changed, so without this a block's sightings between its row's changes
    // were dropped sweep after sweep.
    var took = false
    if let sweep = state.sweep, sweep != lastSweep {
      take(state, at: sweep, minimum: Double(state.minimumRows) * abs(scale.perRow), reading: reading)
      labelRows(state.peaks, perColumn: resolution, scale: scale, minimum: decibels, since: state.since, reach: state.reach)
      took = true
    }
    return took || trackedChange() || title != beforeTitle || unit != beforeUnit
  }

  /// The labels onto their rows, each as `row(for:)` finds it.
  private mutating func labelRows(
    _ peaks: [PeakHold.Peak], perColumn: Double, scale: GraphScale, minimum decibels: Double, since: Date, reach sweepReach: Int
  ) {
    var labelled = Set<Int>()
    // A row another label shares is an active one.
    for i in activePlaces where !entries[i].sharedBy.isEmpty { entries[i].sharedBy = [] }
    let inOrder = peaks.sorted { ($0.time ?? .distantPast, $0.number) < ($1.time ?? .distantPast, $1.number) }
    // Every row a label can take or share is near its column, or one labelled already (the only rows whose columns
    // move as the labels go onto them): looked for among the active ones near it, and among every row near it only
    // where those don't decide (`row(for:)`), by the rows' columns as the log keeps them (`RowIndex`). Every row looked
    // at for each label, several times, made the side list's time grow with the session's rows, 8 ms a sweep at 20,000
    // rows at idle (1.8.0).
    let widest = max(near, Self.reach, sweepReach)
    for peak in inOrder {
      guard let frequency = peak.frequency, let level = peak.level, let time = peak.time else { continue }
      let megahertz = PeakHold.frequency(frequency, resolution: perColumn).replacingOccurrences(of: " MHz", with: "")
      let dBm = PeakHold.levelNumber(level, resolution: abs(scale.perRow))
      let nearby = places(near: peak.column, within: widest, activeOnly: true, also: labelled)
      let column = peak.column
      let chosen = labelled
      switch row(
        for: peak, time: time, megahertz: megahertz, dBm: dBm, level: level, among: nearby,
        all: { self.places(near: column, within: widest, activeOnly: false, also: chosen) }, labelled: labelled,
        peaks: peaks, minimum: decibels, since: since, reach: sweepReach)
      {
      case let .shared(first):
        entries[first].sharedBy.append(peak.number)
      case let .row(i):
        activate(i)
        entries[i].number = peak.number
        entries[i].held = true
        entries[i].time = time
        // A wideband signal's row keeps its block's centre, width and typical top. Nor does a row move onto another
        // open row's column: two rows never show one signal (the bands' 2.4 GHz Wi-Fi had three at 2412.2 MHz).
        let elsewhere = places(at: peak.column).contains { $0 != i && overlaps($0, i) }
        if entries[i].width == nil, !elsewhere {
          move(i, to: peak.column)
          entries[i].frequency = frequency
          entries[i].megahertz = megahertz
          entries[i].level = level
          entries[i].dBm = dBm
        }
        entries[i].byHand = peak.byHand
        entries[i].dismissed = false
        labelled.insert(i)
      case .new:
        var entry = Entry(
          id: nextID, number: peak.number, column: peak.column, time: time, frequency: frequency,
          megahertz: megahertz, level: level, dBm: dBm, held: true, byHand: peak.byHand)
        entry.came = time
        // Timed from when its level came in, when the hold saw the signal, from the start: a row made for a peak
        // held a while (a label freed by another's going), between sweeps or with its top under the tinySA's menu
        // would otherwise show that time, then the next live sweep's.
        entry.began = time
        entry.present = true  // until the sweeps say it's gone
        add(entry)
        nextID += 1
        labelled.insert(entries.count - 1)
      }
    }
    // A labelled row is an active one.
    for i in activePlaces where entries[i].held && !labelled.contains(i) {
      entries[i].held = false
      // A row its label made that no sweep has judged yet goes with its label: nothing says its signal is there.
      if entries[i].sweepsSinceBegan == 0 { entries[i].present = false }
    }
  }

  /// The places of the rows that pass `test`, read where they lie. A row read from the array is a copy of it, every
  /// field and reference (a row holds Foundation's dates, so its fields' places are known only as the program runs),
  /// and a pass over every row that way, as each sweep made several, grew with the session's rows (1.8.0).
  public static func places(in entries: [Entry], where test: (Entry) -> Bool) -> [Int] {
    entries.withUnsafeBufferPointer { rows in rows.indices.filter { test(rows[$0]) } }
  }

  /// Where a label goes (`labelRows`): onto the row of the signal it shares with a label before it, onto a row, or a
  /// new row.
  private enum LabelRow {
    case shared(Int)
    case row(Int)
    case new
  }

  /// The row for `peak`'s label, from `nearby`: the active rows near its column and the ones labelled already, in the
  /// log's order, and where those don't decide, `all`: every row near it and the ones labelled. Each label marks its
  /// signal's row, the open one nearest it (the one it marked before first), or one it marked before its signal went,
  /// or one it had before its label went, else a row of its own. An open row, a row labelled, and a row a label shares
  /// are active ones: only the rows its signal left before are looked for among every row near it.
  private func row(
    for peak: PeakHold.Peak, time: Date, megahertz: String, dBm: String, level: Double, among nearby: [Int],
    all: () -> [Int], labelled: Set<Int>, peaks: [PeakHold.Peak], minimum decibels: Double, since: Date,
    reach sweepReach: Int
  ) -> LabelRow {
    let reach = near
    func free(_ i: Int) -> Bool { !labelled.contains(i) && abs(entries[i].column - peak.column) <= reach }
    // The open row nearest it, of two as near the one it marked before.
    func rank(_ i: Int) -> Int { 2 * abs(entries[i].column - peak.column) + (entries[i].number == peak.number ? 0 : 1) }
    // A label on a wideband signal's block marks the block's row, wherever on the block its top is.
    let block: Int? = plateauRow(at: peak.column).flatMap { labelled.contains($0) ? nil : $0 }
    // Not a row another label is nearer: a label whose own signal went quiet took the open row of the label beside
    // it, 9 columns off, and that label made a second row on the same column, the same second (an RFID reader's
    // channels on 902–928 MHz: 1.8.0).
    func nearerLabel(_ i: Int) -> Bool {
      peaks.contains {
        $0.number != peak.number && abs($0.column - entries[i].column) < abs(peak.column - entries[i].column)
      }
    }
    // Nor an open row the sweeps found further off than they follow a row (`take`'s reach from its anchor): that's
    // another signal. A label at 5799 MHz took the rows of a signal 7 columns up, which its sweeps then missed at the
    // label's column: closed, opened again a second later, taken again, a row a second for one signal (a 5 GHz
    // recording, 1.8.0).
    func elsewhere(_ i: Int) -> Bool { entries[i].anchor.map { abs($0 - peak.column) > sweepReach } ?? false }
    let open: Int? = nearby.filter { free($0) && entries[$0].present && !nearerLabel($0) && !elsewhere($0) }
      .min { rank($0) < rank($1) }
    // A label with no signal seen near it is for a level the hold still holds: the row that shows it, whenever its
    // signal went (Number of peaks lowered and raised, a pause, a label freed), not a second one. A signal that came
    // back has a row open for it, which comes first.
    // So is the row that saw its level come in: at its column, its sightings around the level's time. As the hold
    // lets go, a label falls back to an older level, timed when that level came: that signal's row, not a new one
    // beside it from the same second (a 5 GHz recording, 1.8.0).
    func saw(_ i: Int) -> Bool {
      guard abs(entries[i].column - peak.column) <= sweepReach, let first = entries[i].firstSeen,
        let last = entries[i].lastSeen
      else { return false }
      return entries[i].shownTime <= time && first <= time && time <= last
    }
    // And the row that reads the same, if its label never left it, or the level came in while its signal was there. A
    // level that came in after is another signal's, however alike: a burst of 914 MHz −9 dBm at 5:18:52 took a row from
    // 5:07:06 with a hold of a minute, so its label gave that time and the list had no row for it (1.8.0 to 1.9.0).
    func readsAlike(_ i: Int) -> Bool {
      entries[i].megahertz == megahertz && entries[i].dBm == dBm
        && (entries[i].held || time <= max(entries[i].time, entries[i].lastSeen ?? entries[i].time))
    }
    func again(_ i: Int) -> Bool {
      entries[i].holdSince == since && (entries[i].time == time || readsAlike(i) || saw(i))
    }
    // The row it marked before: open, or closed and still showing its level. A closed row is a signal that went, and
    // a label's number passes to another signal as the labels go and come: label 1 left a closed row at 5744 MHz
    // and came back on the 5740 MHz signal, and that row took 5740 MHz and stood beside the signal's own row, both
    // from one second (a 5 GHz recording, 1.8.0).
    func marked() -> Int? {
      nearby.last {
        free($0) && entries[$0].held && entries[$0].number == peak.number && (entries[$0].present || again($0))
      }
    }
    // A label still showing a level its signal has fallen from (the hold keeps the highest) is the row that shows
    // that level, not the open row of the new level.
    func held() -> Int? { all().last { free($0) && !entries[$0].present && again($0) } }
    let fallen = open.map { decibels > 0 && level - (entries[$0].reference ?? entries[$0].level) >= decibels } ?? false
    let same = block ?? (fallen ? held() : nil) ?? open ?? marked() ?? all().last { free($0) && again($0) }
    if let same { return .row(same) }
    // A second label on one signal (two tips within one RBW, labelled apart as their levels differ): the signal's
    // row is the first one's, open or closed, and it makes none of its own (the bands' 872.7 MHz had two rows).
    // Within the sweeps' reach, the RBW's width: an RFID reader's burst at RBW 300 kHz had two tips 0.17 MHz (3
    // columns) apart in one sweep, and two rows from one second, the second as the first one's row closed (1.8.0).
    if let first = nearby.first(where: {
      labelled.contains($0) && abs(entries[$0].column - peak.column) <= max(Self.reach, sweepReach)
    }) {
      return .shared(first)
    }
    return .new
  }

  /// A signal seen in one sweep that hasn't opened a row yet: it opens one when seen again within two sweeps, timed
  /// from here. A single sweep's noise top opens none.
  struct Candidate: Equatable, Sendable {
    var column: Int
    var row: Int?
    var first: Date
    var sweep: Int
  }
  private var candidates: [Candidate] = []
  /// Sweeps taken in, and a recent sweep's length (the median of the latest few), for gap tolerances in sweeps.
  public private(set) var sweeps = 0
  private var sweepLengths: [TimeInterval] = []
  public var sweepTime: TimeInterval? {
    guard !sweepLengths.isEmpty else { return nil }
    return sweepLengths.sorted()[sweepLengths.count / 2]
  }

  /// A sweep taken in: each open row seen in it or not, signals seen anew opening rows, rows whose signal went closed.
  private mutating func take(
    _ state: PeakHold.State, at sweep: Date, minimum decibels: Double,
    reading: (Int, Int) -> (frequency: Int64, megahertz: String, level: Double, dBm: String)
  ) {
    if let lastSweep {
      let length = sweep.timeIntervalSince(lastSweep)
      if length > 0, length < 60 {
        sweepLengths.append(length)
        if sweepLengths.count > 9 { sweepLengths.removeFirst() }
      }
    }
    lastSweep = sweep
    sweeps += 1
    let reach = state.reach  // two columns, or the RBW's width
    let left = state.graph.left
    let rows = state.liveRows
    let floor = state.liveFloor
    let minimum = state.minimumRows
    // What the sweep sees: its tops standing Minimum height over their valleys and its floor (`liveTops`).
    var found = state.liveTops.map { column -> (column: Int, row: Int?) in
      let i = column - left
      guard i >= 0 else { return (column, nil) }
      // Its level in the sweep, or, where a state has no sweep's levels (made by hand), the held one.
      return (column, i < rows.count ? rows[i] : i < state.rows.count ? state.rows[i] : nil)
    }
    // Each judged against the floor around it, not the whole sweep's: the tinySA's floor steps up in parts of a span
    // (at 5 GHz, the top of the span 3 to 4 dB over the rest), and against the whole sweep's middle that part's noise
    // stood half of Minimum height up in 9 sweeps of 10, a row's signal "seen" there for minutes (1.8.0).
    if let scale = state.scale {
      let sorted = rows.compactMap { $0 }.sorted()
      let skirt = sorted.isEmpty ? -1 : PeakHold.zeroSkirt(rows, floor: sorted[sorted.count / 2], scale: scale, graph: state.graph)
      found.removeAll { PeakHold.atZeroSpur($0.column, scale: scale, graph: state.graph, skirt: skirt) }
    }
    if minimum > 0, !rows.isEmpty {
      found.removeAll { detection in
        guard let row = detection.row, let local = Self.floor(at: detection.column - left, rows: rows) else {
          return false
        }
        return local - row < minimum
      }
    }
    // Wideband signals (`SideListSignals`): a top inside a wideband signal's block is the block's,
    // seen on the block's own row (`takeSignals`), not a row of its own. A block's pieces, as a top filling in shows
    // them, made a row each.
    let signalSweep = signals.take(state, at: sweep, rbw: rbw)
    lastSignals = signalSweep
    found.removeAll { signalSweep.plateau(at: $0.column) != nil }
    // Each open row: seen when a top is at its own frequency, or once seen, its level still stands half of Minimum
    // height over the floor there (`seen`). A block's row is seen by its block.
    // An open row is an active one.
    for i in activePlaces where entries[i].present && entries[i].plateau == nil {
      let column = entries[i].column
      // Under the tinySA's menu (no level there in the sweep), nothing is known of its signal: neither seen nor missed.
      let k = column - left
      if !rows.isEmpty, k >= 0, k < rows.count, rows[k] == nil { continue }
      let top = found.indices.filter { abs(found[$0].column - column) <= reach }
        .min { abs(found[$0].column - column) < abs(found[$1].column - column) }
      let detected = top != nil
      var seen = detected
      if !seen, minimum > 0, entries[i].missed == 0, let local = Self.floor(at: column - left, rows: rows) ?? floor {
        seen =
          Self.seen(at: column - left, rows: rows, floor: local, need: max(1, minimum / 2), reach: reach)
          && Self.overNoise(at: column - left, rows: rows, reach: reach)
      }
      if let top {
        if let row = found[top].row, !entries[i].held {
          let now = reading(found[top].column, row)
          // Up to Minimum height over the level its row stands for: more than that is another row (`followLevel`).
          if now.level > entries[i].level, now.level < (entries[i].reference ?? .infinity) + decibels {
            (entries[i].level, entries[i].dBm) = (now.level, now.dBm)
            let target = found[top].column
            let taken = places(at: target).contains { $0 != i && overlaps($0, i) }
            if abs(target - (entries[i].anchor ?? column)) <= reach, !taken {
              (entries[i].frequency, entries[i].megahertz) = (now.frequency, now.megahertz)
              move(i, to: found[top].column)
            }
          }
        }
        found.remove(at: top)
      }
      mark(i, seen: seen, at: sweep)
      // Its level in the sweep, against the level the row stands for: a lasting move of Minimum height is another
      // row. Not where the level is drawn at the graph's top, which isn't the level.
      let low = max(0, k - reach)
      let high = min(rows.count, k + reach + 1)
      // Only from sweeps that found it as a top: held on by its tail end alone, its level is the noise's.
      if detected, decibels > 0, low < high, let top = rows[low..<high].compactMap({ $0 }).min(), top > state.graph.top,
        let local = Self.floor(at: k, rows: rows)
      {
        followLevel(i, level: reading(column, top).level, floor: reading(column, local).level, minimum: decibels, at: sweep)
      }
    }
    // Rows whose level moved for good: closed where the new level began, and a row for it from then.
    // Not a wideband signal's row: its bursts vary all over its block, and its level is the block's typical top.
    for i in activePlaces where entries[i].present && entries[i].plateau == nil && Self.levelRows {
      // A fall splits a labelled row once its label's level has fallen too: a label shows the hold's highest, which
      // stays for Peak hold time, and a row split under it would show the level of the one before.
      guard let reference = entries[i].reference else { continue }
      let labelFell = !entries[i].held || entries[i].level <= reference - decibels
      let moved = max(entries[i].rising, labelFell ? entries[i].falling : 0)
      guard let since = entries[i].movedSince, moved > tolerance(entries[i]),
        let level = entries[i].recent.max(), state.minimumRows > 0
      else { continue }
      entries[i].present = false  // its Duration as it was: it never goes back
      let perRow = decibels / Double(state.minimumRows)
      // The row closing shows the level of its own stretch, the new one its new level: Minimum height apart.
      entries[i].level = reference
      entries[i].dBm = PeakHold.levelNumber(reference, resolution: perRow)
      let old = entries[i]
      var next = Entry(
        id: nextID, number: old.number, column: old.column, time: since, frequency: old.frequency,
        megahertz: old.megahertz, level: level, dBm: PeakHold.levelNumber(level, resolution: perRow), held: false)
      next.came = since
      next.began = since
      next.firstSeen = since
      next.lastSeen = sweep
      next.present = true
      next.reference = level
      next.floorReference = entries[i].floorReference
      next.sweepsSeen = entries[i].rising + entries[i].falling
      next.sweepsSinceBegan = next.sweepsSeen
      nextID += 1
      add(next)
    }
    // Signals not on an open row: a second sighting within two sweeps opens a row, timed from the first. Paused, the
    // list takes in no new signal, as the hold picks up no new peak.
    candidates.removeAll { sweeps - $0.sweep > 2 || state.paused }
    var openColumns = activePlaces.filter { entries[$0].present }.map { entries[$0].column }
    for detection in found where !state.paused {
      // A top beside an open row's is that row's signal (a second tip, its shoulder), not another.
      guard let row = detection.row, !openColumns.contains(where: { abs($0 - detection.column) <= reach }) else { continue }
      if let c = candidates.firstIndex(where: { abs($0.column - detection.column) <= reach }) {
        let first = candidates[c]
        candidates.remove(at: c)
        open(at: detection.column, row: min(row, first.row ?? row), since: first.first, now: sweep, reading: reading)
        openColumns.append(detection.column)  // two tops beside each other in one sweep: one row (the bands' jump-2400)
      } else {
        candidates.append(Candidate(column: detection.column, row: row, first: sweep, sweep: sweeps))
      }
    }
    // The wideband signals' rows.
    takeSignals(signalSweep, state: state, at: sweep)
    continueLongRows(at: sweep)
  }

  /// A signal on for an hour goes on in a new row.
  mutating func continueLongRows(at sweep: Date) {
    for i in activePlaces where entries[i].present {
      guard let began = entries[i].firstSeen, sweep.timeIntervalSince(began) >= Self.longest else { continue }
      var next = entries[i]
      entries[i].lastSeen = began.addingTimeInterval(Self.longest)
      entries[i].present = false
      next = Entry(
        id: nextID, number: next.number, column: next.column, time: sweep, frequency: next.frequency,
        megahertz: next.megahertz, level: next.level, dBm: next.dBm, held: next.held, byHand: next.byHand)
      next.came = sweep
      next.began = began.addingTimeInterval(Self.longest)
      next.firstSeen = next.began
      next.lastSeen = sweep
      next.present = true
      next.continues = entries[i].id
      (next.width, next.widthCut, next.widthNotes) = (entries[i].width, entries[i].widthCut, entries[i].widthNotes)
      next.plateau = entries[i].plateau
      entries[i].plateau = nil
      entries[i].held = false
      nextID += 1
      add(next)
    }
  }

  /// A row's live level in a sweep that saw it, and the floor's around it: the level its row stands for set from its
  /// first sweeps (their highest), then each sweep counted that stands Minimum height above it, or whose highest over
  /// the row's gap tolerance stands that far below (a bursty signal's live levels dip under its top in many sweeps).
  /// A move the floor made too (the tinySA's attenuation or reference changing, its RBW) moves the reference with it.
  /// Every sweep that doesn't move resets the count, so a brief swing never makes a row.
  private mutating func followLevel(_ i: Int, level: Double, floor: Double, minimum: Double, at sweep: Date) {
    var e = entries[i]
    defer { entries[i] = e }
    e.recent.append(level)
    if e.recent.count > tolerance(e) + 1 { e.recent.removeFirst(e.recent.count - tolerance(e) - 1) }
    // The level the row shows, as it began to be followed: what a move is judged against.
    guard let reference = e.reference, let floorReference = e.floorReference else {
      e.reference = max(e.level, level)
      e.floorReference = floor
      return
    }
    // The floor moved (the tinySA's RBW or attenuation changed): the signal either moved with it (a wideband block,
    // its level per RBW) or stayed (a carrier, or any signal under attenuation, which the tinySA makes up for).
    // Whichever fits the level seen is the reference, and nothing counts as moved: a change of setting splits no row.
    let shift = floor - floorReference
    if abs(shift) >= minimum / 2 {
      e.reference = abs(level - (reference + shift)) < abs(level - reference) ? reference + shift : reference
      e.floorReference = floor
      e.recent = [level]
      (e.rising, e.falling, e.movedSince) = (0, 0, nil)
      return
    }
    let high = e.recent.max() ?? level
    e.rising = level - reference >= minimum ? e.rising + 1 : 0
    e.falling = reference - high >= minimum ? e.falling + 1 : 0
    if e.rising == 0, e.falling == 0 {
      e.movedSince = nil
      // A level higher than it by less than Minimum height is still its level: the row stands for its highest. Not
      // while it's moving, or it would climb along with the move and meet it.
      if level > reference { e.reference = level }
    } else if e.movedSince == nil {
      e.movedSince = sweep
    }
  }

  /// Another level unit for the list: from one decibel unit to another, every row's level given in the new one (dBm
  /// −57 is dBµV 50), to the same tenth or whole decibel it had, and the levels its rows follow with it. A tinySA
  /// Ultra+ ZS406 (v1.4-345) put the rows from before `trace dBuV` under a dBµV head with their dBm numbers. A unit
  /// that isn't decibels (V, W, RAW) brings no rows (the hold stands aside in it), so the list keeps its own.
  mutating func adopt(_ name: String) {
    guard name != unit else { return }
    guard let to = LevelUnit(name).offset else { return }
    if let from = LevelUnit(unit).offset {
      tracking.removed = true  // every row's level changed: any row may have
      let by = to - from
      for i in entries.indices {
        let tenths = entries[i].dBm.contains(".")
        entries[i].level += by
        entries[i].dBm = PeakHold.levelNumber(entries[i].level, resolution: tenths ? 0.1 : 1)
        entries[i].reference = entries[i].reference.map { $0 + by }
        entries[i].floorReference = entries[i].floorReference.map { $0 + by }
        entries[i].recent = entries[i].recent.map { $0 + by }
      }
    }
    unit = name
  }

  /// Whether a lasting level change opens a row (`followLevel`).
  static let levelRows = true

  /// A row opened for a signal seen at `column` since `since`.
  private mutating func open(
    at column: Int, row: Int, since: Date, now: Date,
    reading: (Int, Int) -> (frequency: Int64, megahertz: String, level: Double, dBm: String)
  ) {
    let r = reading(column, row)
    var entry = Entry(
      id: nextID, number: 0, column: column, time: since, frequency: r.frequency, megahertz: r.megahertz,
      level: r.level, dBm: r.dBm, held: false)
    entry.came = since
    entry.began = since
    entry.firstSeen = since
    entry.lastSeen = now
    entry.present = true
    entry.anchor = column
    entry.sweepsSeen = 2
    entry.sweepsSinceBegan = 2
    entry.sweeps = 2
    nextID += 1
    add(entry)
  }

  /// A row seen in a sweep or not: its counts, its latest sighting, and closed once missing from more sweeps than its
  /// gap tolerance. One place, for what keeps a row's sweeps (`sweepsSeen`).
  mutating func mark(_ i: Int, seen: Bool, at sweep: Date) {
    entries[i].sweepsSinceBegan += 1
    guard seen else {
      entries[i].missed += 1
      if entries[i].missed > tolerance(entries[i]) { entries[i].present = false }
      return
    }
    entries[i].missed = 0
    entries[i].sweepsSeen += 1
    entries[i].sweeps += 1
    if entries[i].firstSeen == nil { entries[i].firstSeen = sweep }
    if entries[i].began == nil { entries[i].began = sweep }
    entries[i].lastSeen = sweep
  }

  /// How many sweeps in a row a row's signal may be missing from and still be the same signal: the larger of a curve
  /// that grows with how long it's been seen (2 sweeps at first, 4 after a minute, 6 after ten, about 7 after an
  /// hour) and the sweeps that keep a false break under 1 % at its own catch rate, at most three times the curve. Never
  /// shorter than a second, the duration's own unit: no dropout too short to see in the list changes what it shows.
  public func tolerance(_ entry: Entry) -> Int {
    let seen = entry.duration ?? 0
    let curve = Int((2 + 2 * log10(1 + seen / 6.67)).rounded(.down))
    var sweeps = curve
    if let p = entry.occupancy, p > 0, p < 1, entry.sweepsSinceBegan >= 5 {
      sweeps = max(sweeps, min(3 * curve, Int((log(0.01) / log(1 - p)).rounded(.up))))
    }
    if let length = sweepTime, length > 0 { sweeps = max(sweeps, Int((1 / length).rounded(.up))) }
    return sweeps
  }

  /// A row's longest: a signal on longer goes on in a new row, so the list's Time order keeps it near the top.
  public static let longest: TimeInterval = 3600

  /// Whether the sweep's level at a column, `reach` columns either side, stands `need` rows over its floor.
  public static func seen(at column: Int, rows: [Int?], floor: Int, need: Int, reach: Int) -> Bool {
    let low = max(0, column - reach)
    let high = min(rows.count, column + reach + 1)
    guard low < high, let top = rows[low..<high].compactMap({ $0 }).min() else { return false }
    return floor - top >= need
  }

  /// The sweep's floor around a column: the middle of its levels a twentieth of the graph either side, 10 columns at
  /// least, so a signal a few columns wide doesn't raise it. Nil without levels there.
  public static func floor(at column: Int, rows: [Int?]) -> Int? {
    let half = max(10, rows.count / 20)
    let low = max(0, column - half)
    let high = min(rows.count, column + half + 1)
    guard low < high else { return nil }
    let near = rows[low..<high].compactMap { $0 }.sorted()
    return near.isEmpty ? nil : near[near.count / 2]
  }

  /// Whether the sweep's level at a column (`reach` either side) stands over the noise around it: higher than nine in
  /// ten of the levels a twentieth of the graph either side. Half of Minimum height over the floor alone held a
  /// signal that had gone: the noise of a real 915 MHz sweep stood 3 dB over its floor there (1.8.0).
  static func overNoise(at column: Int, rows: [Int?], reach: Int = 2) -> Bool {
    let half = max(10, rows.count / 20)
    let around = (max(0, column - half)..<min(rows.count, column + half + 1))
      .filter { abs($0 - column) > reach }.compactMap { rows[$0] }.sorted()
    let low = max(0, column - reach)
    let high = min(rows.count, column + reach + 1)
    guard around.count >= 10, low < high, let top = rows[low..<high].compactMap({ $0 }).min() else { return true }
    return top < around[around.count / 10]
  }

  /// How many columns either side of a row's own its signal is looked for: the top of a signal moves a column or two
  /// from sweep to sweep, and an RBW of a few columns spreads it.
  static let reach = 2

  /// A marker of the tinySA's on a peak, as the app placed it: its number, where, its level on the held trace, and when
  /// its level came in.
  public struct MarkerReading: Equatable, Sendable {
    public var number: Int
    public var frequency: Int64
    public var level: Double
    public var time: Date

    public init(number: Int, frequency: Int64, level: Double, time: Date) {
      self.number = number
      self.frequency = frequency
      self.level = level
      self.time = time
    }
  }

  /// The tinySA's markers as they are now into the list: a row a signal a marker lands on, the markers' rows building
  /// up as the peaks' do. A marker within `markerReach` sweep points of a row's signal (where the row began) is on that
  /// row, whatever its level, so a marker coming back takes its row again, and a marker on a signal with none makes a
  /// row of its own. A row shows the number of the marker on it now (`held`), and stays, no longer held, once the marker
  /// leaves. Its time is when a marker first landed on it, its level the highest a marker read there, and its frequency
  /// that level's: with the latest marker's, 907.60 MHz -13.5 dBm read 907.83 MHz -13.5 dBm once a signal of -58.3 dBm
  /// was there (up to 1.9.0). A second marker on a row shares it (`sharedBy`). `step`: the span's hertz between points,
  /// for the reach and the megahertz's decimals. Nil: none known (the markers off, or not known), every row kept, none
  /// held. Whether the list changed; the rows a marker landed on and the ones it left are in `markerChanges`.
  ///
  /// A row a marker kept up to date as it moved filled the list with as many rows as markers, each moving about, while
  /// the eight markers showed the same on the screen (1.8.0).
  @discardableResult
  public mutating func update(markers: [MarkerReading]?, step: Double, unit: String = LevelUnit.dBm.name) -> Bool {
    let (before, beforeTitle, beforeUnit) = (entries, title, unit)
    touched = nil  // the markers' rows are few: any may have changed
    title = "tinySA Markers"
    self.unit = unit
    let wasHeld = Set(entries.filter(\.held).map(\.id))
    var marked = Set<Int>()
    for i in entries.indices { entries[i].sharedBy = [] }
    let step = max(step, 1)
    for marker in (markers ?? []).sorted(by: { $0.number < $1.number }) {
      let megahertz = PeakHold.frequency(marker.frequency, resolution: step).replacingOccurrences(of: " MHz", with: "")
      let dBm = PeakHold.levelNumber(marker.level, resolution: 0.1)
      // The row of its signal: where the row began (its `anchor`, in hertz) within reach, the one this marker was on
      // first, then the nearest, then the newest.
      let reach = Double(Self.markerReach) * step
      func off(_ i: Int) -> Double { abs(Double(entries[i].anchor ?? Int(entries[i].frequency)) - Double(marker.frequency)) }
      let near = entries.indices.filter { off($0) <= reach + 0.5 }
      let same = near.min { a, b in
        func rank(_ i: Int) -> (Int, Double, Int) {
          (entries[i].held && entries[i].number == marker.number ? 0 : 1, off(i), -i)
        }
        return rank(a) < rank(b)
      }
      if let i = same, marked.contains(i) {
        entries[i].sharedBy.append(marker.number)  // two markers on one signal: one row
      } else if let i = same {
        entries[i].number = marker.number
        if !entries[i].held { entries[i].came = marker.time }
        if marker.level > entries[i].level {
          entries[i].level = marker.level
          entries[i].dBm = dBm
          entries[i].frequency = marker.frequency
          entries[i].megahertz = megahertz
        }
        entries[i].held = true
        marked.insert(i)
      } else {
        var entry = Entry(
          id: nextID, number: marker.number, column: 0, time: marker.time, frequency: marker.frequency,
          megahertz: megahertz, level: marker.level, dBm: dBm, held: true)
        entry.came = marker.time
        entry.began = marker.time
        entry.anchor = Int(marker.frequency)
        entries.append(entry)
        nextID += 1
        marked.insert(entries.count - 1)
      }
    }
    for i in entries.indices where entries[i].held && !marked.contains(i) { entries[i].held = false }
    let nowHeld = Set(entries.filter(\.held).map(\.id))
    markerChanges = MarkerChanges(
      landed: entries.filter { $0.held && !wasHeld.contains($0.id) },
      left: before.filter { wasHeld.contains($0.id) && !nowHeld.contains($0.id) })
    return entries != before || title != beforeTitle || unit != beforeUnit
  }

  /// How many sweep points from where a markers' row began a marker is still on its signal.
  public static let markerReach = 3

  /// The markers' rows a marker landed on with the latest update (a signal with no row yet, or one no marker was on),
  /// and the ones every marker left, as they were: what the peak sounds play for in tinySA Markers.
  public struct MarkerChanges: Equatable, Sendable {
    public var landed: [Entry] = []
    public var left: [Entry] = []

    public init(landed: [Entry] = [], left: [Entry] = []) {
      self.landed = landed
      self.left = left
    }
  }
  public internal(set) var markerChanges = MarkerChanges()

  /// The list as a CSV file for a spreadsheet: a row a peak, in `order` as the list shows it, its number, the date and
  /// time its level came in, to the second ("2026-11-28 12:05:31 AM"), its frequency in megahertz and its level in the
  /// tinySA's unit (dBm when not known), as the list shows them (with a plain minus), then when its signal was first and
  /// last seen, to the millisecond, its Duration in seconds and in how many sweeps it was seen, empty where not
  /// measured, then a wideband signal's width in megahertz. Its time is the list's: when its signal was first seen, where measured.
  public func csv(order: Order = .time, timeZone: TimeZone = .current) -> String {
    csv(entries(in: order), timeZone: timeZone)
  }

  /// The same for `rows` alone, in their order (some of the list's: Copy as CSV, Save Rows as CSV), with `extra`
  /// columns after the rest, each a name and a row's value (the window's Input warning and Origin).
  public func csv(
    _ rows: [Entry], timeZone: TimeZone = .current, extra: [(name: String, value: (Entry) -> String)] = []
  ) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd hh:mm:ss a"
    let seen = DateFormatter()
    seen.locale = formatter.locale
    seen.timeZone = timeZone
    seen.dateFormat = "yyyy-MM-dd hh:mm:ss.SSS a"
    var lines = [
      "Peak,Time,Frequency (MHz),Level (\(unit)),First seen,Last seen,Duration (s),Sweeps,Width (MHz)"
        + extra.map { "," + $0.name }.joined()
    ]
    for entry in rows {
      let level = entry.dBm.replacingOccurrences(of: "\u{2212}", with: "-")
      let measured = Self.measured(entry)
      lines.append(
        "\(entry.shownNumber),\(formatter.string(from: entry.shownTime)),\(entry.megahertz),"
          + "\(level),\(entry.firstSeen.map(seen.string) ?? ""),\(entry.lastSeen.map(seen.string) ?? ""),"
          + "\(measured.duration),\(measured.sweeps),\(Self.widthMegahertz(entry))"
          + extra.map { "," + $0.value(entry) }.joined())
    }
    return lines.joined(separator: "\n") + "\n"
  }

  /// A row's Duration in seconds as a plain number, to the tenth (0.0 for one sweep, as the sweeps say), and its
  /// sweeps; empty where not measured.
  public static func measured(_ entry: Entry) -> (duration: String, sweeps: String) {
    guard let duration = entry.duration else { return ("", "") }
    return (String(format: "%.1f", duration), "\(entry.sweeps)")
  }
}
