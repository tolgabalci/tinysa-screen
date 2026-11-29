import Foundation

/// Every peak a recording's hold had, for a program's reply: a peak a row as the window's list keeps them (`PeakLog`:
/// the same number close by while it's held, a new row for one that comes again after it went), with when it came into
/// the hold and when it was last in it, and its highest level and when that came.
public struct PeakTally: Sendable {
  public struct Entry: Equatable, Sendable {
    /// Its number as the window shows it (the latest it had).
    public var number: Int
    /// Its frequency when it was highest.
    public var frequency: Int64
    public var level: Double
    /// When its highest level came.
    public var at: Date
    /// When it came into the hold, and when it was last in it (the end, while it still is).
    public var first: Date
    public var last: Date
    public var held: Bool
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

  public init() {}

  /// The hold as it is from `time` on (nil: off, or held back): what happened to the peaks then.
  @discardableResult
  public mutating func add(_ state: PeakHold.State?, at time: Date) -> [Event] {
    log.update(with: state)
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
        rows[entry.id] = row
        if was, !entry.held { events.append(Event(kind: .left, peak: row, time: time)) }
      } else if entry.held {
        let row = Entry(
          number: entry.number, frequency: entry.frequency, level: entry.level, at: entry.time, first: time,
          last: time, held: true)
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
  public static func of(_ clip: Clip) -> [Entry] {
    var tally = PeakTally()
    for moment in clip.peaks where moment.time <= clip.end {
      tally.add(moment.hidden ? nil : moment.state, at: max(moment.time, clip.start))
    }
    tally.end(at: clip.end)
    return tally.entries
  }
}
