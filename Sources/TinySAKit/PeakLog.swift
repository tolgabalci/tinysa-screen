import Foundation

/// Every peak the hold has had since the app started, for the window's list beside the screen: a row a peak, kept
/// after the peak has gone from the hold, its level and time brought up to date while it's held (the same number, at
/// most 2 % of the graph's width away), back on its row when it's labelled again with the level it went with, and a
/// new row for a peak that comes again after it went. Only a label added by
/// hand and taken away again (`dismiss`) is taken out, as if it never was, and Clear Peaks takes them all out (`clear`).
public struct PeakLog: Sendable {
  public struct Entry: Identifiable, Equatable, Sendable {
    public let id: Int
    public var number: Int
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

    /// The time the list shows: when its signal was first seen, or when its level came in where that wasn't measured
    /// (the tinySA's markers). It never moves.
    public var shownTime: Date { began ?? firstSeen ?? time }

    /// How long its signal was seen: from the first sweep of its longest run to the last. Nil when not measured.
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
  public private(set) var entries: [Entry] = []
  /// The hold's period, as its box says it: "Peak hold, last 1:00".
  public private(set) var title = ""
  /// The tinySA's level unit, as the hold has it (`PeakHold.State.unit`): the levels' column says it. dBm when not
  /// known. A list's rows are all in one unit: the hold starts over on another.
  public private(set) var unit = LevelUnit.dBm.name
  /// The next row's id: rows are taken out (`dismiss`), so not their count.
  private var nextID = 0
  /// How far a peak may have moved and be the same, on the latest graph (`nearby`).
  private var near = 3
  /// The latest sweep counted for Duration.
  private var lastSweep: Date?

  public init() {}

  /// Every row taken out (Clear Peaks): the list starts again from the next peak.
  public mutating func clear() {
    entries = []
    lastSweep = nil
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
      if let row = entries.last(where: { $0.held && $0.number == state.peaks[k].number }) {
        state.peaks[k].time = row.shownTime
      }
    }
    return state
  }

  /// Whether a row's signal was still being seen at `time`: from when it began to its last sighting. A peak labelled
  /// again then, showing what the row shows, is that row's signal (the side list's one row a signal, by what the rows
  /// show: two rows of one frequency and level whose times overlap were one signal, 1.8.0).
  static func lasting(_ entry: Entry, at time: Date) -> Bool {
    let end = max(entry.lastSeen ?? entry.shownTime, entry.shownTime.addingTimeInterval(entry.duration ?? 0))
    return time >= entry.shownTime && time <= end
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
  @discardableResult
  public mutating func update(with state: PeakHold.State?) -> Bool {
    let (before, beforeTitle) = (entries, title)
    guard let state else {
      for i in entries.indices { entries[i].held = false }
      return entries != before || title != beforeTitle
    }
    title = state.title
    unit = state.unit ?? LevelUnit.dBm.name
    // Labels being read (other levels, another span): the rows wait for them, held as they were.
    guard let scale = state.scale else { return title != beforeTitle }
    let perColumn = Double(scale.stop - scale.start) / GraphScale.columns(state.graph)  // as the firmware spreads it
    near = Self.nearby(state.graph)
    var seen = Set<Int>()
    let inOrder = state.peaks.sorted { ($0.time ?? .distantPast, $0.number) < ($1.time ?? .distantPast, $1.number) }
    for peak in inOrder {
      guard let frequency = peak.frequency, let level = peak.level, let time = peak.time else { continue }
      let megahertz = PeakHold.frequency(frequency, resolution: perColumn).replacingOccurrences(of: " MHz", with: "")
      let dBm = PeakHold.levelNumber(level, resolution: abs(scale.perRow))
      let same =
        entries.indices.last {
          entries[$0].held && !seen.contains($0) && entries[$0].number == peak.number
            && abs(entries[$0].column - peak.column) <= near
        }
        // Labelled again with the level it had as its label went (Number of peaks lowered and raised, a pause, a
        // label freed): the same signal, back on its own row and not on a second one. A signal that went and came
        // again has a level that came in since, and gets a new row.
        ?? entries.indices.last {
          !entries[$0].held && !seen.contains($0) && abs(entries[$0].column - peak.column) <= near
            && (entries[$0].time == time
              || (entries[$0].megahertz == megahertz && entries[$0].dBm == dBm && Self.lasting(entries[$0], at: time)))
        }
      if let i = same {
        entries[i].number = peak.number
        entries[i].held = true
        entries[i].column = peak.column
        entries[i].time = time
        entries[i].frequency = frequency
        entries[i].megahertz = megahertz
        entries[i].level = level
        entries[i].dBm = dBm
        entries[i].byHand = peak.byHand
        entries[i].dismissed = false
        seen.insert(i)
      } else {
        entries.append(
          Entry(
            id: nextID, number: peak.number, column: peak.column, time: time, frequency: frequency,
            megahertz: megahertz, level: level, dBm: dBm, held: true, byHand: peak.byHand))
        entries[entries.count - 1].came = time
        // Timed from when its level came in, when the hold saw the signal, from the start: a row made for a peak
        // held a while (a label freed by another's going), between sweeps or with its top under the tinySA's menu
        // would otherwise show that time, then the next live sweep's.
        entries[entries.count - 1].began = time
        nextID += 1
        seen.insert(entries.count - 1)
      }
    }
    for i in entries.indices where entries[i].held && !seen.contains(i) { entries[i].held = false }
    entries.removeAll(where: \.dismissed)
    if let sweep = state.sweep, sweep != lastSweep {
      if let floor = state.liveFloor, !state.liveRows.isEmpty, state.minimumRows > 0 {
        see(rows: state.liveRows, left: state.graph.left, floor: floor, minimum: state.minimumRows, at: sweep)
      } else {
        see(state.liveTops, at: sweep)
      }
    }
    return entries != before || title != beforeTitle
  }

  /// A sweep's live tops (`PeakHold.State.liveTops`): each held row seen in it when one is as near its column as the
  /// rows follow a peak (`near`). A row's run of sweeps goes on over up to `bridged` sweeps without it, and its Duration
  /// is its longest run's.
  mutating func see(_ tops: [Int], at sweep: Date, near: Int? = nil) {
    let near = near ?? self.near
    lastSweep = sweep
    for i in entries.indices where entries[i].held {
      let present = tops.contains { abs($0 - entries[i].column) <= near }
      guard present else {
        entries[i].run?.missed += 1
        continue
      }
      if entries[i].began == nil { entries[i].began = sweep }
      var run = entries[i].run ?? Run(first: sweep, last: sweep, sweeps: 0)
      if run.missed > Self.bridged { run = Run(first: sweep, last: sweep, sweeps: 0) }
      run.last = sweep
      run.sweeps += 1
      run.missed = 0
      entries[i].run = run
      let longest = entries[i].duration ?? -1
      let length = run.last.timeIntervalSince(run.first)
      if run.first == entries[i].firstSeen || length > longest || (length == longest && run.sweeps > entries[i].sweeps) {
        entries[i].firstSeen = run.first
        entries[i].lastSeen = run.last
        entries[i].sweeps = run.sweeps
      }
    }
  }

  /// A sweep's own levels (`PeakHold.State.liveRows`): each held row seen in it when the level at its own frequency,
  /// within `reach` columns, stands Minimum height (`minimum` rows) over the sweep's floor, and once seen, half of it
  /// (a top at Minimum height flickers around it). Any top within 2 % of the graph's width counted before: a Wi-Fi
  /// channel's row at 5 GHz was seen through other signals and the noise beside it, and lasted "+ 143 secs" where its
  /// own bursts lasted 3.5 s at most; an RFID channel's row was seen through its neighbour's hops (1.8.0).
  mutating func see(rows: [Int?], left: Int, floor: Int, minimum: Int, at sweep: Date) {
    let tops = entries.indices.filter { entries[$0].held }.compactMap { i -> Int? in
      let column = entries[i].column - left
      let seenLast = entries[i].run.map { $0.missed == 0 && $0.last == lastSweep } ?? false
      let need = seenLast ? max(1, minimum / 2) : minimum
      let near = rows[max(0, column - Self.reach)..<max(0, min(rows.count, column + Self.reach + 1))].compactMap { $0 }
      guard let top = near.min(), floor - top >= need else { return nil }
      return entries[i].column
    }
    see(tops, at: sweep, near: 0)
  }

  /// How many columns either side of a row's own the sweep's level is looked for: the top of a signal moves a column
  /// or two from sweep to sweep, and an RBW of a few columns spreads it.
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

  /// The tinySA's markers as the app has them now into the list, a row a marker on a signal, numbered as the tinySA
  /// numbers them; a marker moved to another signal (more than `near` hertz away) starts a new row, its old one kept,
  /// no longer held. `step`: the span's hertz between points, for the megahertz's decimals. Nil: none placed (the
  /// markers off, or not known), every row kept, no longer held. Whether the list changed.
  @discardableResult
  public mutating func update(markers: [MarkerReading]?, step: Double, near: Int64, unit: String = LevelUnit.dBm.name)
    -> Bool
  {
    let (before, beforeTitle) = (entries, title)
    title = "tinySA Markers"
    self.unit = unit
    var seen = Set<Int>()
    for marker in markers ?? [] {
      let megahertz = PeakHold.frequency(marker.frequency, resolution: step).replacingOccurrences(of: " MHz", with: "")
      let dBm = PeakHold.levelNumber(marker.level, resolution: 0.1)
      let same = entries.indices.last {
        entries[$0].held && !seen.contains($0) && entries[$0].number == marker.number
          && abs(entries[$0].frequency - marker.frequency) <= near
      }
      if let i = same {
        entries[i].time = marker.time
        entries[i].frequency = marker.frequency
        entries[i].megahertz = megahertz
        entries[i].level = marker.level
        entries[i].dBm = dBm
        seen.insert(i)
      } else {
        entries.append(
          Entry(
            id: nextID, number: marker.number, column: 0, time: marker.time, frequency: marker.frequency,
            megahertz: megahertz, level: marker.level, dBm: dBm, held: true))
        entries[entries.count - 1].came = marker.time
        nextID += 1
        seen.insert(entries.count - 1)
      }
    }
    for i in entries.indices where entries[i].held && !seen.contains(i) { entries[i].held = false }
    return entries != before || title != beforeTitle
  }

  /// The list as a CSV file for a spreadsheet: a row a peak, in `order` as the list shows it, its number, the date and
  /// time its level came in, to the second ("2026-11-28 12:05:31 AM"), its frequency in megahertz and its level in the
  /// tinySA's unit (dBm when not known), as the list shows them (with a plain minus), then when its signal was first and
  /// last seen, to the millisecond, its Duration in seconds and in how many sweeps it was seen, empty where not
  /// measured. Its time is the list's: when its signal was first seen, where measured.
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
    var lines = ["Peak,Time,Frequency (MHz),Level (\(unit)),First seen,Last seen,Duration (s),Sweeps" + extra.map { "," + $0.name }.joined()]
    for entry in rows {
      let level = entry.dBm.replacingOccurrences(of: "\u{2212}", with: "-")
      let measured = Self.measured(entry)
      lines.append(
        "\(entry.number),\(formatter.string(from: entry.shownTime)),\(entry.megahertz),\(level),"
          + "\(entry.firstSeen.map(seen.string) ?? ""),\(entry.lastSeen.map(seen.string) ?? ""),"
          + "\(measured.duration),\(measured.sweeps)" + extra.map { "," + $0.value(entry) }.joined())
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
