import Foundation

/// Every peak the hold has had since the app started, for the window's list beside the screen: a row a peak, kept
/// after the peak has gone from the hold (never taken out), its level and time brought up to date while it's held
/// (the same number, at most 2 % of the graph's width away), a new row for a peak that comes again after it went.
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
    /// Labelled by hand (a ⌘-click on its peak) while it was held.
    public var byHand = false
  }

  /// How the list orders its rows.
  public enum Order: String, CaseIterable, Sendable {
    /// As they came: the oldest at the top, the newest at the bottom.
    case time
    /// By level: the strongest at the top.
    case level
  }

  /// The rows as they came, the newest last.
  public private(set) var entries: [Entry] = []
  /// The hold's period, as its box says it: "Peak hold, last 1:00".
  public private(set) var title = ""
  /// The tinySA's level unit, as the hold has it (`PeakHold.State.unit`): the levels' column says it. dBm when not
  /// known. A list's rows are all in one unit: the hold starts over on another.
  public private(set) var unit = LevelUnit.dBm.name

  public init() {}

  /// How far a peak may have moved, in the screen's pixels, and still be the same one: 2 % of the graph's width, 3 at
  /// least.
  public static func nearby(_ graph: Graph) -> Int { max(3, (graph.right - graph.left) / 50) }

  /// The rows in `order`: as they came, or by level, the strongest first (of two the same, the newer row first).
  public func entries(in order: Order) -> [Entry] {
    switch order {
    case .time: return entries
    case .level: return entries.sorted { ($0.level, $0.id) > ($1.level, $1.id) }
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
    let near = Self.nearby(state.graph)
    var seen = Set<Int>()
    let inOrder = state.peaks.sorted { ($0.time ?? .distantPast, $0.number) < ($1.time ?? .distantPast, $1.number) }
    for peak in inOrder {
      guard let frequency = peak.frequency, let level = peak.level, let time = peak.time else { continue }
      let megahertz = PeakHold.frequency(frequency, resolution: perColumn).replacingOccurrences(of: " MHz", with: "")
      let dBm = PeakHold.levelNumber(level, resolution: abs(scale.perRow))
      let same = entries.indices.last {
        entries[$0].held && !seen.contains($0) && entries[$0].number == peak.number
          && abs(entries[$0].column - peak.column) <= near
      }
      if let i = same {
        entries[i].column = peak.column
        entries[i].time = time
        entries[i].frequency = frequency
        entries[i].megahertz = megahertz
        entries[i].level = level
        entries[i].dBm = dBm
        if peak.byHand { entries[i].byHand = true }
        seen.insert(i)
      } else {
        entries.append(
          Entry(
            id: entries.count, number: peak.number, column: peak.column, time: time, frequency: frequency,
            megahertz: megahertz, level: level, dBm: dBm, held: true, byHand: peak.byHand))
        seen.insert(entries.count - 1)
      }
    }
    for i in entries.indices where entries[i].held && !seen.contains(i) { entries[i].held = false }
    return entries != before || title != beforeTitle
  }

  /// The list as a CSV file for a spreadsheet: a row a peak, in `order` as the list shows it, its number, the date and
  /// time its level came in, to the second ("2026-11-28 12:05:31 AM"), its frequency in megahertz and its level in the
  /// tinySA's unit (dBm when not known), as the list shows them (with a plain minus).
  public func csv(order: Order = .time, timeZone: TimeZone = .current) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd hh:mm:ss a"
    var lines = ["Peak,Time,Frequency (MHz),Level (\(unit))"]
    for entry in entries(in: order) {
      let level = entry.dBm.replacingOccurrences(of: "\u{2212}", with: "-")
      lines.append("\(entry.number),\(formatter.string(from: entry.time)),\(entry.megahertz),\(level)")
    }
    return lines.joined(separator: "\n") + "\n"
  }
}
