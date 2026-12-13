import Foundation

/// Every peak a recording's hold had, for a program's reply: a peak a row as the window's list keeps them (`PeakLog`:
/// the same number close by while it's held, a new row for one that comes again after it went), with when it came into
/// the hold and when it was last in it, and its highest level and when that came.
public struct PeakTally: Sendable {
  public struct Entry: Equatable, Sendable {
    /// Its own name in this tally, the same in every event about it and in the list at the end (the window's numbers
    /// come again after a clear; this never does).
    public var key = 0
    /// Its number as the window shows it (the latest it had).
    public var number: Int
    /// Its frequency when it was highest.
    public var frequency: Int64
    public var level: Double
    /// When its highest level came.
    public var at: Date
    /// When it came into the hold, and when it was last in it (the end, while it still is). A peak carried in from the
    /// window's hold came before the recording: then when its highest level came.
    public var first: Date
    public var last: Date
    public var held: Bool
    /// How many times the hold was cleared before it came: its number is the one its label shows, unique among the
    /// peaks of its segment; and when that segment's hold began (the tally's start, or the clear before it).
    public var segment = 0
    public var since = Date.distantPast
    /// Labelled by hand in the window (a ⌘-click on its peak) while it was held.
    public var byHand = false
    /// Why it's no longer held: the hold cleared (Clear Peaks, clear-peaks), or no longer a peak by the rules (the held
    /// noise, or a neighbour, risen round it as the hold learned more; stronger peaks raising the bar past it,
    /// `PeakRule`; with a hold period, its level faded); nil while it's held.
    public var why: Why?

    public enum Why: String, Sendable {
      case cleared
      case noLongerAPeak = "no longer a peak"
    }
  }

  /// A peak coming into the hold, rising to a new high there, or leaving it.
  public struct Event: Equatable, Sendable {
    public enum Kind: String, Sendable {
      case appeared, rose, left
    }
    public var kind: Kind
    public var peak: Entry
    public var time: Date
  }

  private var log = PeakLog()
  private var rows: [Int: Entry] = [:]
  private var segment = 0
  /// The hold had something since it was last cleared (a clear before anything was held isn't a new segment).
  private var heldSince = false
  /// When the hold began, and when it was cleared since (each a new segment's start).
  private var began: Date?
  public private(set) var clears: [Date] = []

  public init() {}

  /// The hold as it is from `time` on (nil: off, or held back): what happened to the peaks then.
  @discardableResult
  public mutating func add(_ state: PeakHold.State?, at time: Date) -> [Event] {
    if began == nil { began = time }
    if state == nil, heldSince {
      segment += 1
      heldSince = false
      clears.append(time)
    } else if state != nil, !rows.isEmpty || !(state?.peaks.isEmpty ?? true) {
      heldSince = true
    }
    // The hold's peaks alone: the window's list also has rows for what the live sweeps see (`PeakLog`), but those
    // aren't peaks the hold had, and a recording kept on disk doesn't keep its sweeps' own levels, so its replay
    // would differ from the one in memory (PeakMomentsTests, 1.8.0).
    var peaksOnly = state
    peaksOnly?.sweep = nil
    peaksOnly?.liveTops = []
    peaksOnly?.liveRows = []
    peaksOnly?.liveFloor = nil
    log.update(with: peaksOnly)
    var events: [Event] = []
    for entry in log.entries {
      if var row = rows[entry.id] {
        let was = row.held
        if entry.held || row.held { row.last = time }  // in the hold until now (it leaves now, or stays)
        if entry.level > row.level {
          row.level = entry.level
          row.at = entry.time
          row.frequency = entry.frequency
          if entry.held { events.append(Event(kind: .rose, peak: row, time: time)) }
        }
        row.number = entry.number
        row.held = entry.held
        if entry.byHand { row.byHand = true }
        if was, !entry.held { row.why = state == nil ? .cleared : .noLongerAPeak }
        if entry.held { row.why = nil }
        rows[entry.id] = row
        if was, !entry.held { events.append(Event(kind: .left, peak: row, time: time)) }
      } else if entry.held {
        let row = Entry(
          key: entry.id, number: entry.number, frequency: entry.frequency, level: entry.level, at: entry.time,
          first: min(time, entry.time), last: time, held: true, segment: segment, since: clears.last ?? began ?? time,
          byHand: entry.byHand)
        rows[entry.id] = row
        events.append(Event(kind: .appeared, peak: row, time: time))
      }
    }
    return events
  }

  /// The peaks held now.
  public var held: [Entry] { entries.filter(\.held) }

  /// Those still in the hold at `end` were in it until then.
  public mutating func end(at end: Date) {
    for (id, row) in rows where row.held { rows[id]?.last = max(row.last, end) }
  }

  /// The rows, in the order they came.
  public var entries: [Entry] { rows.keys.sorted().compactMap { rows[$0] } }

  /// A clip's peaks, as its hold had them through it.
  public static func of(_ clip: Clip) -> [Entry] { tally(of: clip).entries }

  /// A clip's hold through it: its peaks, and when it was cleared.
  public static func tally(of clip: Clip) -> PeakTally {
    var tally = PeakTally()
    for moment in clip.peaks where moment.time <= clip.end {
      tally.add(moment.hidden ? nil : moment.state, at: max(moment.time, clip.start))
    }
    tally.end(at: clip.end)
    return tally
  }
}
