import AppKit
import Combine
import os
import SwiftUI
import TinySAKit

/// The peaks beside the screen: every peak the hold has had since the app started, a row each, by time (newest at the
/// bottom), by frequency (lowest at the top) or by level (strongest at the top).
@MainActor
final class PeakList: ObservableObject {
  /// Where the rows come from: the app's peak hold, or the tinySA's markers the app places.
  enum Source { case peaks, markers }

  // MARK: Drawing while the window can't be seen

  /// What the side list's view watches in place of the list: each change of the list passed on as it comes, except
  /// while the window can't be seen (`drawingPaused`), when the changes are held back and passed on as one as it's
  /// seen again. The list itself, its rows, arrivals and marks, carries on all along: the labels' times, the input's
  /// warnings and the sounds read it.
  final class Gate: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
  }
  let gate = Gate()
  /// What the rows in sight watch for their own changes: a sweep that changes rows' values but not which rows there are
  /// or their order goes to them alone (`LiveRow`), so the list isn't made again, which walks every row's id. Every
  /// sweep made it again, and the list's time grew with the session's rows: 11 % of a core after 28 hours (1.8.0).
  let rowValues = Gate()
  private var gateLink: AnyCancellable?
  private var heldBack = false

  init() {
    gateLink = objectWillChange.sink { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        if self.drawingPaused { self.heldBack = true } else { self.gate.objectWillChange.send() }
      }
    }
  }

  /// The window can't be seen (covered, the display asleep, the screen locked): the list isn't drawn, and its marks'
  /// phases wait. Seen again, it's drawn once as it is now, and the marks go on from their ages.
  var drawingPaused = false {
    didSet {
      guard drawingPaused != oldValue else { return }
      if drawingPaused {
        markTimer?.invalidate()
        markTimer = nil
      } else {
        heldBack = false
        objectWillChange.send()  // through the gate, once for everything held back
        scheduleMarks()
        updateNewOutOfView()
      }
    }
  }

  /// The peaks' rows. Not published: a change of which rows there are or their order makes the list again, and any
  /// other change goes to the rows in sight (`rowValues`).
  private(set) var log: PeakLog {
    get { logKept }
    set {
      logKept = newValue
      logChanged()
    }
  }
  private var logKept = PeakLog()
  /// The log is the one `update` made from the last: what it says it touched (`PeakLog.touched`) is what changed since
  /// the list last had it. Any other log (`show`, Clear Peaks) may differ anywhere.
  private var updating = false
  /// The rows the log's last change may have changed, as far as known (nil: any).
  private var touchedNow: [Int]?

  private func logChanged() {
    touchedNow = updating ? log.touched : nil
    if source == .peaks {
      if rowsChanged(touchedNow) { objectWillChange.send() } else { rowValuesChanged() }
      fitColumns(changed: true)
    } else {
      rowsChanged(markers: false)
      objectWillChange.send()
    }
  }

  /// Rows' values changed, their order not: the rows in sight told, unless the window can't be seen.
  private func rowValuesChanged() {
    if drawingPaused { heldBack = true } else { rowValues.objectWillChange.send() }
  }
  /// The tinySA's markers' rows: a row a signal a marker landed on (`PeakLog.update(markers:)`).
  @Published private(set) var markerLog = PeakLog() {
    didSet {
      rowsChanged(markers: true)
      if source == .markers { fitColumns(changed: true) }
    }
  }
  @Published var source = Source.peaks {
    didSet {
      rowsKept = nil
      rowsMade = nil
      guard source != oldValue else { return }
      // The highlight was of the other list's rows: Save said "Save 2 Rows" over "No markers".
      highlighted = []
      fitColumns(afresh: true)
    }
  }
  /// Its first column numbers the rows, as the box's and the markers' numbers: with Labels, which have none, it's left
  /// out, and a custom label's time is filled in the labels' colour instead.
  @Published var numbered = true {
    didSet { if numbered != oldValue { fitColumns(afresh: true) } }
  }
  /// The columns' widths, from their widest text at the text size (`SideListColumns`): wider at once as a wider value
  /// comes, narrower only afresh, on Clear Peaks or a change of text size, numbers, rows or clock, so the list doesn't
  /// jump back and forth as rows come and go.
  @Published private(set) var columns = SideListColumns.measure(
    scale: Preferences.sideListTextSize.scale, numbered: true, hours24: Preferences.peakTimes24, unit: "dBm",
    numbers: [], lasted: [], frequencies: [], levels: [])
  /// How the rows are ordered, by the column whose head was clicked, and whether the other way round from its first
  /// click (clicked again), both kept in the settings.
  @Published var order = Preferences.peakListOrder {
    didSet {
      rowsKept = nil
      rowsMade = nil
      Preferences.peakListOrder = order
    }
  }
  @Published var reversed = Preferences.peakListReversed {
    didSet {
      rowsKept = nil
      rowsMade = nil
      Preferences.peakListReversed = reversed
    }
  }

  /// The rows as the list shows them, in its order: each row's background and bar look at the rows beside theirs as
  /// they're drawn, which is every frame while marks fade. Made from `rowIDs` as they're asked for, once until the rows
  /// change.
  var rows: [PeakLog.Entry] {
    if let rowsMade { return rowsMade }
    let kept = kept()
    let entries = shown.entries
    let rows = kept.indices.map { entries[$0] }
    rowsMade = rows
    return rows
  }

  /// The rows' ids in the list's order: what the list's rows are made from.
  var rowIDs: [Int] { kept().ids }

  /// How many rows the list has.
  var rowCount: Int { shown.entries.count }

  /// Where a row is among `rows`, by its id.
  func place(of id: Int) -> Int? { kept().places[id] }

  /// Row `id` of `rows`, as it is now: what a row's menu and actions act on, so they keep its id, not a copy of it.
  func row(_ id: Int) -> PeakLog.Entry? { kept().places[id].map { shown.entries[kept().indices[$0]] } }

  /// The list's order: the rows' places in the log (`indices`), their ids and each id's place, and what they were
  /// sorted from. Sorted again only when rows come or go, or a row's change moves it in the order (by level, a held
  /// signal's level rising), never on a sweep that changes only rows' values. Sorting every row on each sweep, and
  /// handing the rows to the list as values, made the list's time grow with the session's rows at idle: 99 ms a sweep
  /// at 20,000 rows (1.8.0).
  private struct Kept {
    var indices: [Int]
    var ids: [Int]
    var places: [Int: Int]
    var count: Int
    var lastID: Int?
    var order: PeakLog.Order
    var reversed: Bool
    var markers: Bool
    /// Checked still in order since the log last changed.
    var checked: Bool
  }
  private var rowsKept: Kept?
  private var rowsMade: [PeakLog.Entry]?

  /// A log changed, the markers' or the peaks': if it's the one the order was kept for, the order is checked again as
  /// it's next asked for.
  private func rowsChanged(markers: Bool) {
    guard rowsKept == nil || rowsKept?.markers == markers else { return }
    rowsKept?.checked = false
    rowsMade = nil
  }

  /// The peaks' log changed, `touched` the places of the rows that may have (nil: any): the order kept up to date, by
  /// those rows alone. Whether the list's rows or their order changed, or may have.
  private func rowsChanged(_ touched: [Int]?) -> Bool {
    rowsMade = nil
    let entries = log.entries
    guard var kept = rowsKept, kept.checked, kept.order == order, kept.reversed == reversed, !kept.markers,
      let touched, kept.count <= entries.count, kept.count == 0 || entries[kept.count - 1].id == kept.lastID
    else {
      rowsKept?.checked = false
      return true
    }
    let came = kept.count < entries.count
    if !came, touched.allSatisfy({ Self.inPlace($0, kept, entries) }) { return false }
    // Rows that moved in the order out, then in again where they go, with any new rows: the rest stay in order.
    var out = Set(touched.filter { $0 < kept.count && !Self.inPlace($0, kept, entries) })
    while !out.isEmpty {
      let left = Self.without(out, kept)
      let more = touched.filter { $0 < kept.count && !out.contains($0) && !Self.inPlace($0, left, entries) }
      if more.isEmpty {
        kept = left
        break
      }
      out.formUnion(more)
    }
    var first = kept.indices.count
    for i in out.sorted() + Array(kept.count..<entries.count) {
      let at = Self.insertion(i, in: kept.indices, entries, order, reversed: reversed)
      kept.indices.insert(i, at: at)
      kept.ids.insert(entries[i].id, at: at)
      first = min(first, at)
    }
    for k in first..<kept.ids.count { kept.places[kept.ids[k]] = k }
    kept.count = entries.count
    kept.lastID = entries.last?.id
    rowsKept = kept
    return true
  }

  /// Whether log row `i` is still where `kept` has it among the rows beside it.
  private static func inPlace(_ i: Int, _ kept: Kept, _ entries: [PeakLog.Entry]) -> Bool {
    guard let at = kept.places[entries[i].id], kept.indices[at] == i else { return false }
    func ordered(_ a: Int, _ b: Int) -> Bool {
      kept.reversed ? before(entries[b], entries[a], kept.order) : before(entries[a], entries[b], kept.order)
    }
    if at > 0, !ordered(kept.indices[at - 1], i) { return false }
    if at + 1 < kept.indices.count, !ordered(i, kept.indices[at + 1]) { return false }
    return true
  }

  /// `kept` without the log rows `out`.
  private static func without(_ out: Set<Int>, _ kept: Kept) -> Kept {
    var left = kept
    let staying = kept.indices.indices.filter { !out.contains(kept.indices[$0]) }
    left.indices = staying.map { kept.indices[$0] }
    left.ids = staying.map { kept.ids[$0] }
    left.places = [:]
    left.places.reserveCapacity(left.ids.count)
    for (k, id) in left.ids.enumerated() { left.places[id] = k }
    return left
  }

  /// Where log row `i` goes among `indices`, in the order shown.
  private static func insertion(
    _ i: Int, in indices: [Int], _ entries: [PeakLog.Entry], _ order: PeakLog.Order, reversed: Bool
  ) -> Int {
    var low = 0
    var high = indices.count
    while low < high {
      let mid = (low + high) / 2
      let goesAfter =
        reversed ? before(entries[i], entries[indices[mid]], order) : before(entries[indices[mid]], entries[i], order)
      if goesAfter { low = mid + 1 } else { high = mid }
    }
    return low
  }

  private func kept() -> Kept {
    let entries = shown.entries
    let (order, reversed, markers) = (order, reversed, source == .markers)
    if var kept = rowsKept, kept.order == order, kept.reversed == reversed, kept.markers == markers,
      kept.count == entries.count, kept.lastID == entries.last?.id
    {
      // The same rows (a log only adds rows, with ids that only grow, and takes some out): kept while still in order.
      if kept.checked { return kept }
      if Self.inOrder(kept.indices, of: entries, order, reversed: reversed) {
        kept.checked = true
        rowsKept = kept
        return kept
      }
    }
    let indices = Self.sorted(entries, order, reversed: reversed)
    let ids = indices.map { entries[$0].id }
    var places: [Int: Int] = [:]
    places.reserveCapacity(ids.count)
    for (i, id) in ids.enumerated() { places[id] = i }
    let kept = Kept(
      indices: indices, ids: ids, places: places, count: entries.count, lastID: entries.last?.id, order: order,
      reversed: reversed, markers: markers, checked: true)
    rowsKept = kept
    rowsMade = nil
    return kept
  }

  /// Whether row `a` goes before row `b` in `order` (`PeakLog.entries(in:)`'s).
  private static func before(_ a: PeakLog.Entry, _ b: PeakLog.Entry, _ order: PeakLog.Order) -> Bool {
    switch order {
    case .time: return (a.shownTime, a.id) < (b.shownTime, b.id)
    case .level: return (a.level, a.id) > (b.level, b.id)
    case .frequency: return (a.frequency, a.id) < (b.frequency, b.id)
    }
  }

  /// The places in `entries` of its rows in `order`, as `PeakLog.entries(in:reversed:)` orders them.
  static func sorted(_ entries: [PeakLog.Entry], _ order: PeakLog.Order, reversed: Bool) -> [Int] {
    let sorted = entries.indices.sorted { before(entries[$0], entries[$1], order) }
    return reversed ? sorted.reversed() : sorted
  }

  /// Whether `indices` still has `entries` in `order`.
  static func inOrder(_ indices: [Int], of entries: [PeakLog.Entry], _ order: PeakLog.Order, reversed: Bool) -> Bool {
    guard indices.count > 1 else { return true }
    for k in 1..<indices.count {
      let (a, b) = reversed ? (indices[k], indices[k - 1]) : (indices[k - 1], indices[k])
      if !before(entries[a], entries[b], order) { return false }
    }
    return true
  }

  /// Frequency's first click: the lowest at the top, as the screen goes left to right.
  static let frequencyLowestFirst = true

  /// A column's head clicked: sorted by it, its first click's way (Time oldest first, the level strongest first,
  /// Frequency `frequencyLowestFirst`), or the other way round if it already was.
  func sort(by column: PeakLog.Order) {
    if order == column {
      reversed.toggle()
    } else {
      order = column
      reversed = column == .frequency && !Self.frequencyLowestFirst
    }
  }

  /// By time, oldest first: the list follows new rows to its bottom.
  var follows: Bool { order == .time && !reversed }

  /// Whether the order goes up from the top (earliest, lowest, weakest first), for its head's arrow.
  static func ascending(_ order: PeakLog.Order, reversed: Bool) -> Bool { order == .level ? reversed : !reversed }

  /// The order in words, for VoiceOver: "oldest first", "highest first", "strongest first".
  static func sortState(_ order: PeakLog.Order, reversed: Bool) -> String {
    let up = ascending(order, reversed: reversed)
    switch order {
    case .time: return up ? "oldest first" : "newest first"
    case .frequency: return up ? "lowest first" : "highest first"
    case .level: return up ? "weakest first" : "strongest first"
    }
  }
  /// The peaks' times on a 24-hour clock (Settings).
  @Published var hours24 = Preferences.peakTimes24 {
    didSet { if hours24 != oldValue { fitColumns(afresh: true) } }
  }
  /// The text's size (View › Larger Text and Smaller Text, Settings): every part of the list scales with it.
  @Published var textSize = Preferences.sideListTextSize {
    didSet { if textSize != oldValue { fitColumns(afresh: true) } }
  }
  /// The app's own look in its lighter form (`Frost.lighter`), as the window's content says: the list's ink is
  /// stronger and its rows heavier (`SideListLook.ownLighter`), so its columns are measured again.
  @Published var lighterWindow = false {
    didSet {
      guard lighterWindow != oldValue else { return }
      SideListLook.lighterWindow = lighterWindow
      fitColumns(afresh: true)
    }
  }
  /// The row the pointer is over, for its peak to be ringed on the screen; nil when it's over none.
  var onHover: (PeakLog.Entry?) -> Void = { _ in }
  /// Save: the list as a CSV file.
  var onSave: () -> Void = {}
  /// Save Rows as CSV: some of the rows as a CSV file, as Save writes the list.
  var onSaveRows: ([PeakLog.Entry]) -> Void = { _ in }
  /// The peak hold paused (its Pause and Play, Peaks › Pause Peaks), and whether it can be: with the app's peaks.
  @Published var paused = false
  @Published var canPause = true
  var onPause: () -> Void = {}

  #if DEBUG
    /// The list's rows as `log` has them, for pictures and tests of rows the sweeps would take long to make.
    func show(_ log: PeakLog) {
      self.log = log
      noteArrivals(in: log, markers: false)
      fitColumns(afresh: true)
    }
  #endif

  /// The rows shown: the peaks', or the markers'.
  var shown: PeakLog { source == .markers ? markerLog : log }

  // MARK: The input's warnings

  /// The peaks' rows whose signals bring the tinySA's input near compression, or over it (`InputFlags`), by id: their
  /// level drawn orange or red, with a warning sign.
  @Published var inputWarnings: [Int: InputWarning] = [:] {
    didSet { if inputWarnings.keys != oldValue.keys { fitColumns() } }
  }
  /// The warnings' limits are estimated (the LNA on), or the External gain isn't known: their tooltips say so.
  var inputEstimated = false
  var inputGainUnknown = false

  /// A row's warning, on the peaks' list only.
  func inputWarning(_ entry: PeakLog.Entry) -> InputWarning? {
    source == .peaks ? inputWarnings[entry.id] : nil
  }

  /// The level as the list shows it: with a warning sign before it when its signal has one.
  func levelText(_ entry: PeakLog.Entry) -> String {
    inputWarning(entry) == nil ? entry.dBm : Self.warningSign + entry.dBm
  }

  /// The warning sign, as text (not the emoji), with its space.
  nonisolated static let warningSign = "\u{26A0}\u{FE0E} "

  // MARK: The attenuation check

  /// What the attenuation check found (Peaks › Check for tinySA Spurs), for the peaks' rows of those signals: a row
  /// made by the tinySA greyed, its frequency struck through. Nothing is hidden.
  @Published var spurFindings = SpurCheck.Findings()
  /// Minimum height: a row is a mark's signal within it of the mark's level.
  var minimumHeight = PeakRule.standard.minimumHeight

  /// What the check found of a row's signal, on the peaks' list only.
  func spurMark(_ entry: PeakLog.Entry) -> SpurCheck.Mark? {
    guard source == .peaks else { return nil }
    return spurFindings.mark(
      frequency: entry.frequency, level: entry.level, came: entry.came, minimumHeight: minimumHeight)
  }

  /// How many of the signals the check found made by the tinySA have rows among `entries`, struck through: what its
  /// note says.
  func struckSignals(_ entries: [PeakLog.Entry]) -> Int {
    Set(entries.compactMap { spurMark($0) }.filter { $0.origin.byTheTinySA }.map(\.frequency)).count
  }

  /// The rows as CSV, as the list shows them, with the Input warning and Origin columns (the peaks' list): the table
  /// of a CSV file (`csvFile`).
  func csv(_ rows: [PeakLog.Entry]) -> String {
    guard source == .peaks else { return shown.csv(rows) }
    let warnings = inputWarnings
    let origins = Dictionary(rows.compactMap { row in spurMark(row).map { (row.id, $0.origin.csv) } }) { a, _ in a }
    return shown.csv(
      rows,
      extra: [
        ("Occupancy (%)", { $0.occupancy.map { String(format: "%.0f", $0 * 100) } ?? "" }),
        ("Input warning", { warnings[$0.id]?.name ?? "" }),
        // Blank for a row no check saw (another span, or come once its span was left).
        ("Origin", {
          origins[$0.id]
            ?? (self.spurFindings.covers(frequency: $0.frequency, came: $0.came) ? SpurCheck.Origin.notChecked.csv : "")
        }),
      ])
  }

  func update(_ state: PeakHold.State?) {
    // A sweep taken in changes the log: its rows taken out of the list's hands first, so the log has the only hold on
    // them and changes them in place. Shared, the first change of a sweep copied every row the session had kept.
    let taking = log.takes(state)
    var log = self.log
    if taking { logKept = PeakLog() }
    log.rbw = rbw  // a wideband signal is a few RBWs wide at least
    if log.update(with: state) || taking {
      updating = true
      self.log = log
      updating = false
      noteArrivals(in: log, markers: false)
    }
    if let state {
      latest = state
      if let sweep = state.sweep, sweep != sweeps.last {
        sweeps.append(sweep)
        if sweeps.count > 21 { sweeps.removeFirst(sweeps.count - 21) }
      }
    }
  }

  /// The latest hold the list was given, and when its last sweeps were: a CSV file's header lines go by them.
  private var latest: PeakHold.State?
  /// The analyzer's resolution bandwidth (hertz) and sweep time (seconds), as the set-up last read them: for a CSV
  /// file's header lines.
  var rbw: Double?
  var sweepTime: TimeInterval?
  private var sweeps: [Date] = []

  /// From one sweep to the next, as the list saw its last ones: the middle of their spacings. Nil before two.
  var revisitTime: TimeInterval? {
    let spacings = zip(sweeps.dropFirst(), sweeps).map { $0.timeIntervalSince($1) }.sorted()
    return spacings.isEmpty ? nil : spacings[spacings.count / 2]
  }

  /// A CSV file's lines on how its peaks were measured, ahead of its table and a blank line, as monitoring logs give
  /// them (ITU-R SM.1880): the span's start and stop in megahertz, the resolution bandwidth in kilohertz and the sweep
  /// time as the analyzer gives them, the revisit time (one sweep to the next, as the list saw them), and for the peaks
  /// the Minimum height and the floor it's counted from (the held line's middle level), in the list's unit. Each where
  /// it's known. Empty with no span known.
  func csvHeader(rule: PeakRule = Preferences.peakRule()) -> String {
    guard let state = latest, let scale = state.scale else { return "" }
    var lines = [
      String(format: "Start (MHz),%.3f", Double(scale.start) / 1e6),
      String(format: "Stop (MHz),%.3f", Double(scale.stop) / 1e6),
    ]
    if let rbw { lines.append("RBW (kHz),\(String(format: "%g", (rbw / 100).rounded() / 10))") }
    if let sweepTime { lines.append(String(format: "Sweep time (s),%.3f", sweepTime)) }
    if let revisit = revisitTime { lines.append(String(format: "Revisit time (s),%.2f", revisit)) }
    if source == .peaks {
      lines.append(String(format: "Minimum height (dB),%g", rule.minimumHeight))
      if let floor = PeakHold.floorRow(in: state) {
        let level = PeakHold.levelNumber(scale.level(atRow: Double(floor)), resolution: abs(scale.perRow))
        lines.append("Floor (\(shown.unit)),\(level.replacingOccurrences(of: "\u{2212}", with: "-"))")
      }
    }
    return lines.joined(separator: "\n") + "\n\n"
  }

  /// `rows` as Save's CSV file has them: the header lines (`csvHeader`), then the table.
  func csvFile(_ rows: [PeakLog.Entry]) -> String { csvHeader() + csv(rows) }

  /// The tinySA's markers as they are now (nil: none known), the span's hertz between points, in the tinySA's level
  /// `unit`: a row a signal a marker lands on (`PeakLog.update(markers:)`). The rows a marker landed on and left with
  /// it, for the peak sounds.
  @discardableResult
  func updateMarkers(_ readings: [PeakLog.MarkerReading]?, step: Double, unit: String = LevelUnit.dBm.name)
    -> PeakLog.MarkerChanges
  {
    var log = markerLog
    guard log.update(markers: readings, step: step, unit: unit) else { return PeakLog.MarkerChanges() }
    markerLog = log
    noteArrivals(in: log, markers: true)
    return log.markerChanges
  }

  // MARK: New rows

  /// A row's arrival: when it first came into the list, and the update it came with (rows of one update share it).
  struct Arrival: Equatable {
    var at: Date
    var batch: Int
    /// The wash its label's sound gives it (a sonar ping's follows the ping), in place of the usual one.
    var wash: LabelWash?
  }

  /// Rows lit with their label as its sound starts, held till then, by the label's own number (`NewLabels`).
  private var held: [Int: Int] = [:]
  /// The rows new with the last update, by key: the markers' list's ids apart from the peaks'.
  private var lastFresh: Set<Int> = []

  /// Row `id` of the peaks' list, new with this update, waits for label `label`'s sound to light (`release`): a row
  /// of a label alone, never one of another's or of none, which light at once.
  func hold(_ id: Int, for label: Int) {
    let k = id  // the peaks' rows' keys are their ids
    guard lastFresh.contains(k), let arrival = arrivals[k] else { return }
    held[label] = k
    arrivals[k] = Arrival(at: .distantFuture, batch: arrival.batch)
  }

  /// Label `label`'s rows lit now, with its wash (nil for the usual one): its sound began, or won't play.
  func release(_ label: Int, wash: LabelWash? = nil) {
    guard let k = held.removeValue(forKey: label), let arrival = arrivals[k] else { return }
    let time = now()
    arrivals[k] = Arrival(at: time, batch: arrival.batch, wash: wash)
    scheduleMarks()
  }

  /// Every row held lit now (Peak sounds turned off, a replay begins).
  func releaseAll() {
    for label in Array(held.keys) { release(label) }
  }

  /// Each row's arrival, by its id, for the new mark: the rows of both lists, as they came.
  private(set) var arrivals: [Int: Arrival] = [:]
  private var batches = 0
  /// When each row's mark is at: its wash showing (`washing`), its bar showing (`barred`), by key. The list is drawn
  /// again only as these change, a mark beginning or ending: Core Animation runs each fade between (`RowMarks`).
  private var phases = MarkPhases()
  private var markTimer: Timer?
  /// The time: tests give their own.
  var now: () -> Date = Date.init

  /// The rows new to the list with this update: their arrival noted, one batch. A row already there, changed or come
  /// back to its peak, isn't new.
  /// The highest row id each list had listed at its last update: a log's ids only grow (`PeakLog.nextID`), so a row
  /// above it is new to the list, and one at or under it was listed (or came and went within an update). Rows found
  /// by sets of every row's id, made again on every sweep, grew with the session: 5.6 ms a sweep at 20,000 rows, the
  /// side list's time at idle (1.8.0).
  private var listedUpTo = (peaks: -1, markers: -1)

  private func noteArrivals(in log: PeakLog, markers: Bool) {
    func key(_ id: Int) -> Int { markers ? -id - 1 : id }
    var upTo = markers ? listedUpTo.markers : listedUpTo.peaks
    if log.nextID <= upTo { upTo = -1 }  // another log in the list's place (`show`): all of it new
    // New is a signal this list shows for the first time. A row that takes in rows listed before (a wideband signal's
    // block filling in, `joined`) or goes on from one (`continues`, past an hour) is a signal already listed: it keeps
    // their start, so it sorts among the older rows, where a wash or "N New" pointing at it read as wrong.
    // So is a row that starts as a listed row did, the same second, within its width: a narrow signal's row coming back
    // as a wideband block in a row of its own beside it (909.24 MHz, 496 kHz wide, beside 909.05 MHz from 13:38:58).
    // Only the rows not listed before are looked at, from the newest back, and the listed ones only for them.
    var fresh: [Int] = []
    for entry in log.entries.reversed() {
      guard entry.id > upTo else { break }
      let before = entry.joined + (entry.continues.map { [$0] } ?? [])
      if before.contains(where: { $0 <= upTo }) { continue }
      let second = entry.shownTime.timeIntervalSince1970.rounded(.down)
      let reach = (entry.width ?? 0) / 2
      let besideListed = log.entries.contains {
        $0.id <= upTo && $0.shownTime.timeIntervalSince1970.rounded(.down) == second
          && abs($0.frequency - entry.frequency) <= reach
      }
      if !besideListed { fresh.append(key(entry.id)) }
    }
    if markers { listedUpTo.markers = log.nextID - 1 } else { listedUpTo.peaks = log.nextID - 1 }
    lastFresh = Set(fresh)
    guard !fresh.isEmpty else { return }
    let time = now()
    batches += 1
    for id in fresh { arrivals[id] = Arrival(at: time, batch: batches) }
    scheduleMarks()
    DispatchQueue.main.async { [weak self] in self?.updateNewOutOfView() }  // once the rows are laid out
  }

  /// The key of a row of the list shown, among both lists' arrivals: the markers' ids apart from the peaks'.
  private func key(_ id: Int) -> Int { source == .markers ? -id - 1 : id }

  /// Whether new rows are marked: not in the showcase's pictures unless asked.
  var marksShown = true

  /// A row's new mark now (nothing for a row with none), by its id in the list shown.
  func mark(_ id: Int) -> NewMark.Shown {
    guard marksShown, let arrival = arrivals[key(id)] else { return .none }
    let age = now().timeIntervalSince(arrival.at)
    var shown = NewMark.shown(age: age)
    if let wash = arrival.wash, age >= 0 { shown.wash = wash.amount(at: age) }
    return shown
  }

  /// What the rows' keys read of the list (`PeakListView.rowKey`), read once for every row in sight. A published value
  /// read through Combine is cast afresh each time, and the keys read about twenty a row on every update: half of
  /// the rows' own time by the end of a minute's RFID inventory (1.8.0). The same answers as the list's own.
  ///
  /// A class: the rows' views keep it, and SwiftUI compares what a view keeps on each update, a class by which one it
  /// is but a value by what it holds, every row of it (1.8.0).
  final class RowsNow {
    /// The rows' ids in the list's order, and their places in the log (`indices`). Not the rows themselves: kept
    /// here, they'd be the log's to copy whole as a sweep changes it (`PeakList.update`).
    let ids: [Int]
    let indices: [Int]
    let places: [Int: Int]
    let highlighted: Set<Int>
    let flashing: Set<Int>
    let source: Source
    let marksShown: Bool
    let phases: MarkPhases
    let arrivals: [Int: Arrival]
    let warnings: [Int: InputWarning]
    let spurFindings: SpurCheck.Findings
    let minimumHeight: Double

    init(
      ids: [Int], indices: [Int], places: [Int: Int], highlighted: Set<Int>,
      flashing: Set<Int>, source: Source, marksShown: Bool, phases: MarkPhases, arrivals: [Int: Arrival],
      warnings: [Int: InputWarning], spurFindings: SpurCheck.Findings, minimumHeight: Double
    ) {
      self.ids = ids
      self.indices = indices
      self.places = places
      self.highlighted = highlighted
      self.flashing = flashing
      self.source = source
      self.marksShown = marksShown
      self.phases = phases
      self.arrivals = arrivals
      self.warnings = warnings
      self.spurFindings = spurFindings
      self.minimumHeight = minimumHeight
    }

    private func key(_ id: Int) -> Int { source == .markers ? -id - 1 : id }
    func place(of id: Int) -> Int? { places[id] }
    func lit(_ id: Int) -> Bool { highlighted.contains(id) || flashing.contains(id) }
    func washing(_ id: Int) -> Bool { marksShown && phases.washing.contains(key(id)) }
    func barred(_ id: Int) -> Bool { marksShown && phases.barred.contains(key(id)) }
    func arrival(_ id: Int) -> Arrival? { marksShown ? arrivals[key(id)] : nil }
    func inputWarning(_ entry: PeakLog.Entry) -> InputWarning? { source == .peaks ? warnings[entry.id] : nil }
    func spurMark(_ entry: PeakLog.Entry) -> SpurCheck.Mark? {
      guard source == .peaks else { return nil }
      return spurFindings.mark(
        frequency: entry.frequency, level: entry.level, came: entry.came, minimumHeight: minimumHeight)
    }
  }

  /// Row `id` as the log has it now, for a row in sight made again as its values change (`LiveRow`): where `now`
  /// placed it, the rows having neither come nor gone since, else as `now` had it.
  func liveRow(_ id: Int, _ now: RowsNow) -> PeakLog.Entry {
    let shown = source == .markers ? markerLog : log
    if let place = now.place(of: id) {
      let i = now.indices[place]
      if i < shown.entries.count, shown.entries[i].id == id { return shown.entries[i] }
    }
    // Rows taken out since, the list about to be made again: found by id, or a blank row for the moment.
    return shown.place(ofID: id).map { shown.entries[$0] } ?? PeakLog.blankRow(id)
  }

  /// The list as the rows' keys read it now.
  func rowsNow() -> RowsNow {
    let kept = kept()
    return RowsNow(
      ids: kept.ids, indices: kept.indices, places: kept.places, highlighted: Set(highlighted), flashing: flashing, source: source,
      marksShown: marksShown, phases: phases, arrivals: arrivals, warnings: inputWarnings, spurFindings: spurFindings,
      minimumHeight: minimumHeight)
  }

  /// Whether row `id`'s wash shows now, from its start to its end, as the list was last drawn (`phases`).
  func washing(_ id: Int) -> Bool { marksShown && phases.washing.contains(key(id)) }
  /// Whether row `id`'s bar shows now, steady or fading.
  func barred(_ id: Int) -> Bool { marksShown && phases.barred.contains(key(id)) }
  /// Row `id`'s arrival, for its mark's curves (`RowMarks`).
  func arrival(_ id: Int) -> Arrival? { marksShown ? arrivals[key(id)] : nil }

  /// Marked rows wholly out of view (`NewMark`): how many, whether the newest of them is above what shows, and its id.
  struct NewOutOfView: Equatable {
    var count: Int
    var above: Bool
    var newest: Int
  }

  /// The marked rows out of view, for the list's "2 New" button: nil while there are none, or the list isn't shown.
  @Published private(set) var newOutOfView: NewOutOfView?

  /// Counted again: as rows come, marks end, or the list scrolls.
  func updateNewOutOfView() {
    let found = newRowsOutOfView()
    if found != newOutOfView { newOutOfView = found }
  }

  private func newRowsOutOfView() -> NewOutOfView? {
    guard marksShown, let scroll = scrollView, let document = scroll.documentView, !arrivals.isEmpty else { return nil }
    let s = textSize.scale
    let height = (14 * s * 1.2).rounded() + 6 * s
    let top = PeakListView.rowsPadding * s
    var shown = scroll.documentVisibleRect
    if !document.isFlipped { shown.origin.y = document.frame.height - shown.maxY }
    // The marked rows, from their arrivals, in the list's order: walking every row for them, on every update as rows
    // came and on every scroll, grew with the session, 13% of the list's time with 1,450 rows (1.8.0).
    // The list read once: a published value read through Combine is cast afresh each time.
    let places = kept().places
    let markers = source == .markers
    let barred = phases.barred
    let marked = arrivals.compactMap { key, arrival -> (place: Int, id: Int, at: Date)? in
      // This list's rows only (`key`), with their bar showing (`barred`).
      guard markers == (key < 0), barred.contains(key) else { return nil }
      let id = markers ? -key - 1 : key
      guard let place = places[id] else { return nil }
      return (place, id, arrival.at)
    }.sorted { $0.place < $1.place }
    var out: [(id: Int, above: Bool, at: Date)] = []
    for (i, id, came) in marked {
      let rowTop = top + CGFloat(i) * height
      if rowTop + height <= shown.minY + 1 {
        out.append((id, true, came))
      } else if rowTop >= shown.maxY - 1 {
        out.append((id, false, came))
      }
    }
    guard let newest = out.max(by: { $0.at < $1.at }) else { return nil }
    return NewOutOfView(count: out.count, above: newest.above, newest: newest.id)
  }

  /// Whether the rows `a` and `b` came in one update and both show the bar: their bars join.
  func sameBatch(_ a: Int, _ b: Int) -> Bool {
    guard let first = arrivals[key(a)], let second = arrivals[key(b)] else { return false }
    return first.batch == second.batch && barred(a) && barred(b)
  }

  /// The marks' phases as they are now, the list drawn again where they changed, and a timer for the next moment one
  /// begins or ends (`NewMark.nextPhase`); none once no row is marked. Old arrivals are let go.
  private func scheduleMarks() {
    markTimer?.invalidate()
    markTimer = nil
    guard !drawingPaused else { return }  // from their ages once the window is seen again
    let time = now()
    arrivals = arrivals.filter { time.timeIntervalSince($0.value.at) < NewMark.barEnds + 1 }
    let next = MarkPhases(arrivals, at: time)
    if next != phases {
      phases = next
      objectWillChange.send()
      updateNewOutOfView()
    }
    let due = arrivals.values.compactMap { NewMark.nextPhase(age: time.timeIntervalSince($0.at), wash: $0.wash) }.min()
    guard let due else { return }
    // A moment past it, so the phase has changed by then.
    let timer = Timer(timeInterval: due + 0.001, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.scheduleMarks() }
    }
    RunLoop.main.add(timer, forMode: .common)
    markTimer = timer
  }

  /// Clear Peaks: every row of both lists out, the list starting again from scratch.
  func clear() {
    log.clear()
    markerLog.clear()
    arrivals = [:]
    phases = MarkPhases()
    highlighted = []
    fitColumns(afresh: true)
  }

  /// The columns fitted to the rows shown: as wide as their widest text needs, never narrower than before unless
  /// `afresh` or the level's unit changed. `changed`: the rows changed, so only the ones whose words can have changed
  /// are measured, the ones open or labelled and the ones not measured yet: a closed row's words stay as they were,
  /// and measuring every row on every sweep grew with the list, which keeps every row until Clear Peaks.
  func fitColumns(afresh: Bool = false, changed: Bool = false) {
    let keyed = source == .markers
    let all = afresh || !changed || fittedUnit != shown.unit || fittedMarkers != keyed
    if all { fitted = [] }
    var numbers: [String] = []
    var lasted: [String] = []
    var frequencies: [String] = []
    var levels: [String] = []
    // The rows to measure found where they lie, then copied: a pass copying every row, on every sweep, grew with the
    // session's rows (`PeakLog.places`).
    let entries = shown.entries
    let fitted = self.fitted
    // A sweep's update of the peaks' log says which rows it may have changed (`PeakLog.touched`): the open and labelled
    // ones, and the ones that closed or came with it. Those alone are measured.
    let touched = keyed ? nil : touchedNow
    let measured =
      all
      ? Array(entries.indices)
      : touched?.filter { $0 < entries.count }
        ?? PeakLog.places(in: entries) { $0.present || $0.held || !fitted.contains($0.id) }
    for entry in measured.lazy.map({ entries[$0] }) {
      numbers.append("\(entry.number)")
      if let time = PeakLog.lasted(entry) { lasted.append(time) }
      frequencies.append(Self.frequencyText(entry))
      levels.append(levelText(entry))
      if !entry.present && !entry.held { self.fitted.insert(entry.id) }
    }
    (fittedUnit, fittedMarkers) = (shown.unit, keyed)
    guard all || !numbers.isEmpty else { return }
    let needed = SideListColumns.measure(
      scale: textSize.scale, numbered: numbered, hours24: hours24, unit: shown.unit,
      medium: SideListLook.current.rowsMedium, numbers: numbers, lasted: lasted, frequencies: frequencies,
      levels: levels)
    let next = afresh || !columns.sameKind(as: needed) ? needed : columns.widened(to: needed)
    if next != columns { columns = next }
  }
  /// The closed rows measured since the columns were last fitted to every row, by id, and the list they were of.
  private var fitted = Set<Int>()
  private var fittedUnit = ""
  private var fittedMarkers = false

  /// The list's width: its columns and the gaps between, but never narrower than its header needs at the text size,
  /// and the scroll bar's where it takes room from the rows (`scrollerRoom`).
  var width: CGFloat {
    max(columns.width + Self.scrollerRoom, PeakListView.headerWidth(textSize, markers: source == .markers))
  }

  /// The room a scroll bar takes beside the rows: none where scroll bars show over what they scroll (a trackpad's),
  /// its width where they're always shown (a mouse's, or System Settings › Appearance).
  static var scrollerRoom: CGFloat {
    NSScroller.preferredScrollerStyle == .legacy
      ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
  }

  // MARK: Copying

  /// The rows highlighted by a drag, by id, a run of them in the shown order: none unless dragged over. While there
  /// are some, the list doesn't follow new rows.
  @Published var highlighted: [Int] = []
  /// The rows just copied, flashing a moment.
  @Published var flashing: Set<Int> = []
  /// The AppKit scroll view under the rows (`BottomPin`), for a drag past the list's edge to scroll it.
  weak var scrollView: NSScrollView?

  /// The rows a copy from `entry`'s menu takes: every highlighted row, in the shown order, when it's one of them; else
  /// `entry` alone.
  func rowsToCopy(from entry: PeakLog.Entry) -> [PeakLog.Entry] {
    guard highlighted.contains(entry.id) else { return [entry] }
    let order = rows
    return order.filter { highlighted.contains($0.id) }
  }

  /// A row's frequency as the list shows it, in its own unit: "915.20 MHz", "5.800 GHz".
  nonisolated static func frequencyText(_ entry: PeakLog.Entry) -> String {
    let (number, unit) = entry.natural
    return "\(number) \(unit)"
  }

  /// What follows a row's frequency, lighter, as the list writes it: a wideband signal's width ("78 MHz").
  nonisolated static func afterFrequency(_ entry: PeakLog.Entry) -> String? { PeakLog.afterFrequency(entry) }

  /// The columns copied, as Copy Rows names them: the number's only when it's shown, the frequency in plain megahertz,
  /// the level's in its unit, then when the signal was first and last seen, its Duration in seconds and its sweeps.
  var columnNames: [String] {
    (numbered ? ["#"] : []) + ["Time", "MHz", shown.unit, "First seen", "Last seen", "Duration (s)", "Sweeps"]
  }

  /// Rows a line each, the columns tab-separated so they paste into a spreadsheet as columns: the number when it's
  /// shown, the time (when the signal was first seen, without how long it lasted) and the level as shown but with a plain minus (−52 shows, -52 pastes as a number), the frequency in
  /// megahertz to every decimal the span resolves (915.20, 5800.125, whatever unit the list shows it in), when the
  /// signal was first and last seen to the millisecond, its Duration in seconds (seen in one sweep, that sweep's time)
  /// and its sweeps, empty where not measured. `header`: the columns' names first.
  func text(_ entries: [PeakLog.Entry], header: Bool) -> String {
    let seen = DateFormatter()
    seen.dateFormat = DateFormatter.dateFormat(
      fromTemplate: hours24 ? "HHmmssSSS" : "jmmssSSS", options: 0, locale: .current)
    let lines = entries.map { entry in
      let measured = PeakLog.measured(entry)
      return ((numbered ? ["\(entry.number)"] : []) + [
        Self.plainSpaces(PeakHold.clock(entry.shownTime, hours24: hours24)), entry.megahertz,
        entry.dBm.replacingOccurrences(of: "\u{2212}", with: "-"),
        entry.firstSeen.map { Self.plainSpaces(seen.string(from: $0)) } ?? "",
        entry.lastSeen.map { Self.plainSpaces(seen.string(from: $0)) } ?? "", measured.duration, measured.sweeps,
      ]).joined(separator: "\t")
    }
    return ((header ? [columnNames.joined(separator: "\t")] : []) + lines).joined(separator: "\n")
  }

  /// `text` with plain spaces for the narrow no-break space the Mac's time format puts before AM and PM (and any other
  /// no-break space), which a spreadsheet may not read as part of a time. The list shows it as it is.
  nonisolated static func plainSpaces(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
  }

  /// The header's Save: the highlighted rows alone while there are some (read before the highlight goes, which it does
  /// after), else the whole list.
  func save() {
    guard !highlighted.isEmpty else { return onSave() }
    let rows = self.rows.filter { highlighted.contains($0.id) }
    highlighted = []
    onSaveRows(rows)
  }

  /// Save's words: "Save", or "Save 3 Rows" while rows are highlighted, so a part isn't saved by surprise.
  nonisolated static func saveTitle(highlighted count: Int) -> String {
    count == 0 ? "Save" : count == 1 ? "Save 1 Row" : "Save \(count) Rows"
  }

  /// A file name's hint of how many rows it has: "1 row", "3 rows".
  nonisolated static func rowsLabel(_ count: Int) -> String { count == 1 ? "1 row" : "\(count) rows" }

  /// The rows' frequencies alone, as shown, a line each: plain numbers (915.20), the megahertz understood.
  func frequencies(_ entries: [PeakLog.Entry]) -> String { entries.map(\.megahertz).joined(separator: "\n") }

  /// `text` on the pasteboard, its rows flashing a moment, and the highlight gone. `pasteboard`: tests give their
  /// own, never the Mac's.
  func copy(_ text: String, rows: [PeakLog.Entry], to pasteboard: NSPasteboard = .general) {
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
    highlighted = []
    flashing = Set(rows.map(\.id))
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.flashing = [] }
  }

  /// A label added by hand taken away (a ⌘-click on it): its row goes at the next update (`PeakLog.dismiss`).
  func dismiss(near column: Int) { log.dismiss(near: column) }
}

/// The list as the window shows it, at the screen's right: one row at its top with its title, Pause, Number of peaks,
/// Peak hold time and Save, then the columns' heads, which set the order (by time, the oldest at the top and the newest
/// at the bottom; by frequency, the lowest at the top; or by level, the strongest at the top), then a row a peak, its
/// number (on the screen too, left out with Labels), when its level came in, its frequency to as many decimals as the
/// graph resolves, and its level; a peak no longer held greyed. By time, oldest first, it follows the newest row to
/// the bottom as rows come, and by level, strongest first, goes back to the strongest at the top, unless the pointer
/// is over it (so a row being read doesn't move away). Every order goes to its top when chosen, and the others then
/// stay where they are (`scroll`). A list at its bottom stays there as the window or the text changes size. The pointer over a held peak's
/// row rings the peak on the screen. Every part scales with the text size (`SideListTextSize`).
struct PeakListView: View {
  let list: PeakList
  /// Watched in place of the list, so the list isn't drawn while the window can't be seen (`PeakList.Gate`).
  @ObservedObject private var gate: PeakList.Gate

  init(list: PeakList) {
    self.list = list
    _gate = ObservedObject(wrappedValue: list.gate)
  }
  @State private var pointerOver = false
  @State private var hovered: Int?
  @AppStorage(Preferences.Key.peakWindow, store: Preferences.defaults) private var peakWindow = 60
  /// Read so the list is made again as the theme colour changes: its highlighted rows are in it.
  @AppStorage(Preferences.Key.themeColor, store: Preferences.defaults) private var themeColor = ThemeColor.macOS.rawValue
  @AppStorage(Preferences.Key.peakCount, store: Preferences.defaults) private var peakCount = Preferences.defaultPeakCount

  /// The header's width at a text size, the widest its one row can be with its words shortest: the most peaks, the
  /// widest Peak hold time and Save 99 Rows (more rows say "123 Rows"), or paused if that's wider. Measured once a
  /// size and look.
  static func headerWidth(_ size: SideListTextSize, markers: Bool) -> CGFloat {
    let key = "\(size.rawValue)\(markers)\(ToolbarLook.glass)"
    if let width = headerWidths[key] { return width }
    let list = PeakList()
    list.textSize = size
    list.source = markers ? .markers : .peaks
    list.canPause = !markers
    list.highlighted = Array(0..<99)
    func line(_ hold: Int) -> CGFloat {
      var view = PeakListView(list: list)
      view.widest = hold
      return NSHostingView(rootView: view.headerLine(.shortest).fixedSize()).fittingSize.width
    }
    var row = Preferences.peakWindows.map(line).max() ?? 0
    if !markers {
      list.paused = true
      row = max(row, line(Preferences.peakWindows.first ?? 60))
    }
    let width = (row + 20 * size.scale).rounded(.up)
    headerWidths[key] = width
    return width
  }
  private static var headerWidths: [String: CGFloat] = [:]
  /// For `headerWidth`: this Peak hold time and the most peaks shown.
  var widest: Int?

  private var s: CGFloat { list.textSize.scale }

  var body: some View {
    let _ = themeColor
    VStack(alignment: .leading, spacing: 0) {
      header
      Hairline()
      columnHeads
      Hairline()
      rows
    }
    // No fill of its own: the list is on the window's frost in either look (`ScreenAndList`, `ScreenAndInspector`).
    .frame(width: list.width)
  }

  /// How the look in force draws the list (`SideListLook`).
  private var look: SideListLook { .current }

  /// One row: the title, Pause (Play while paused), Number of peaks and Peak hold time (how many peaks for how long),
  /// and Save at the right. While the peaks are paused the orange Paused tag takes the two popups' place, and Play
  /// brings them back. Every control in one style (`HeaderControlStyle`), scaled with the text.
  var header: some View {
    headerLine
      .padding(.horizontal, 10 * s)
      .padding(.vertical, 8 * s)
      // Around its controls and between them, a drag moves the window.
      .background(ListSpace(place: "header"))
  }

  /// The header's row. Where it doesn't fit, the popups show their choices short ("5", "1 min"), or shorter still
  /// ("1m"), their menus as before, and then Save's words go without "Save".
  var headerLine: some View {
    ViewThatFits(in: .horizontal) {
      headerLine(.full)
      headerLine(.short)
      headerLine(.shortest)
    }
  }

  /// How the header's popups show their choices: "5 peaks" and "1 minute", "5" and "1 min", or "5" and "1m".
  enum Words: CaseIterable { case full, short, shortest }

  /// A part of the header's row.
  enum HeaderPart: Hashable { case title, pause, paused, settings, save }

  /// What the header's row holds, left to right, the same in both looks: the title, Pause where the peaks can be
  /// paused, then the Paused tag while they are or else Number of peaks and Peak hold time, and Save. Paused with no
  /// Pause to end it (which the app never is), the popups stay beside the tag.
  nonisolated static func headerParts(paused: Bool, canPause: Bool) -> [HeaderPart] {
    [.title] + (canPause ? [.pause] : []) + (paused ? [.paused] : []) + (paused && canPause ? [] : [.settings]) + [.save]
  }

  func headerLine(_ words: Words) -> some View {
    let parts = Self.headerParts(paused: list.paused, canPause: list.canPause)
    return HStack(alignment: .center, spacing: 0) {
      ForEach(parts, id: \.self) { part in
        switch part {
        case .title:
          Text(list.source == .markers ? "tinySA Markers" : "Peaks")
            .font(.system(size: 13 * s, weight: look.titleWeight))
            .foregroundStyle(look.text)
            .lineLimit(1)
            .fixedSize()
            .allowsHitTesting(false)  // a press on it is the empty space's (`ListSpace`)
        case .pause:
          pauseButton.padding(.leading, 6 * s)
        case .paused:
          Text("Paused")
            .font(.system(size: 11 * s, weight: look.pausedWeight))
            .foregroundStyle(look.pausedInk)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, look.pausedPadding.across * s)
            .padding(.vertical, look.pausedPadding.upDown * s)
            .background(look.pausedFill, in: RoundedRectangle(cornerRadius: look.pausedCorner * s))
            .padding(.leading, 6 * s)
            .allowsHitTesting(false)
        case .settings:
          // After Pause, as far as one popup is from the next. After the title or the tag, as far as Pause is.
          settings(words).padding(.leading, (parts.contains(.paused) || !parts.contains(.pause) ? 6 : look.controlSpacing) * s)
        case .save:
          Spacer(minLength: look.beforeSave * s)
          saveButton
        }
      }
    }
    .frame(height: HeaderControlStyle.height * s)
    // Where the controls have no fill at rest: Save's words in line with the rows' at the right.
    .padding(.trailing, look.controlsHang ? -look.controlPadding * s : 0)
  }

  /// Save, its words without "Save" where they don't fit ("123 Rows").
  private var saveButton: some View {
    ViewThatFits(in: .horizontal) {
      saveButton(PeakList.saveTitle(highlighted: list.highlighted.count))
      saveButton(PeakList.saveTitle(highlighted: list.highlighted.count).replacingOccurrences(of: "Save ", with: ""))
    }
  }

  private func saveButton(_ title: String) -> some View {
    HeaderLabelButton(
      title: title, symbol: "square.and.arrow.down", scale: s,
      help: (list.highlighted.isEmpty
        ? "Saves the list as a CSV file, in the order shown, "
        : "Saves the \(list.highlighted.count) highlighted rows alone as a CSV file, in the order shown, ")
        + "to the folder where GIFs are saved. Columns: number, date and time, MHz, \(list.shown.unit).",
      action: list.save
    )
    .disabled(list.shown.entries.isEmpty)
    .accessibilityLabel(PeakList.saveTitle(highlighted: list.highlighted.count))
  }

  /// Number of peaks and Peak hold time, the same settings as Settings' and the View menu's. With tinySA Markers, the
  /// markers' number, 8 at most. The popups' choices in `words`.
  private func settings(_ words: Words) -> some View {
    let most = list.source == .markers ? AnalyzerMarkers.count : PeakHold.mostPeaks
    let count = widest != nil ? most : Self.shownCount(peakCount, markers: list.source == .markers)
    let hold = widest ?? peakWindow
    let countName = list.source == .markers ? "\(count) markers" : "\(count) peaks"
    return HStack(spacing: look.controlSpacing * s) {
      HeaderPopup(
        title: words == .full ? countName : "\(count)", name: countName, scale: s,
        help: list.source == .markers
          ? "Number of peaks: how many of the tinySA's markers mark the highest peaks, up to 8"
          : "Number of peaks: how many of the highest peaks get labels",
        choices: Self.countChoices(markers: list.source == .markers),
        chosen: count
      ) { peakCount = $0 }
      HeaderPopup(
        title: words == .full ? SettingsView.holding(hold) : Self.holdingShort(hold, shortest: words == .shortest),
        name: SettingsView.holding(hold), scale: s,
        help: "Peak hold time: how long a peak stays after its level was last reached",
        choices: Self.holdChoices,
        chosen: peakWindow
      ) { peakWindow = $0 }
    }
    .fixedSize()
  }

  /// Peak hold time, short, where the header is narrow: "10 s", "1 min", "2 h", and ∞ for Until Cleared; `shortest`,
  /// "10s", "1m", "2h".
  static func holdingShort(_ seconds: Int, shortest: Bool = false) -> String {
    guard seconds > 0 else { return "∞" }
    let space = shortest ? "" : " "
    if seconds % 3600 == 0 { return "\(seconds / 3600)\(space)h" }
    if seconds % 60 == 0 { return "\(seconds / 60)\(space)\(shortest ? "m" : "min")" }
    return "\(seconds)\(space)s"
  }

  /// Pause, then Play while the peaks are paused.
  private var pauseButton: some View {
    let help = (list.paused ? "Resume Peaks" : "Pause Peaks") + " (\(Shortcut.pausePeaks.text))\n" + AppDelegate.pauseTip
    return HeaderButton(symbol: list.paused ? "play.fill" : "pause.fill", scale: s, help: help, action: list.onPause)
      .accessibilityLabel(list.paused ? "Resume Peaks" : "Pause Peaks")
  }

  /// Peak hold time's choices, as Settings and View › Hold Peaks For have them.
  static var holdChoices: [(Int, String)] { Preferences.peakWindows.map { ($0, SettingsView.holding($0)) } }

  /// Number of peaks as the header shows it: with tinySA Markers, as many markers as the tinySA marks, 8 at most, so
  /// 15 peaks show as 8 markers.
  static func shownCount(_ count: Int, markers: Bool) -> Int {
    min(max(count, markers ? 1 : 0), markers ? AnalyzerMarkers.count : PeakHold.mostPeaks)
  }

  /// Number of peaks' choices, as Settings has them; with tinySA Markers, 1 to 8.
  static func countChoices(markers: Bool) -> [(Int, String)] {
    Array((markers ? 1 : 0)...(markers ? AnalyzerMarkers.count : PeakHold.mostPeaks)).map { ($0, "\($0)") }
  }

  /// The columns' heads: Time, Frequency and the level sort the list, as in Finder, the sorted one with an arrow.
  var columnHeads: some View {
    row(SideListColumns.names(unit: list.shown.unit), helps: Self.headHelps(markers: list.source == .markers), heads: true)
      .font(.system(size: 12 * s, weight: look.headWeight))
      .foregroundStyle(look.headInk)
      .padding(.vertical, 3 * s)
  }

  /// The column each head sorts by.
  static let headOrders: [Int: PeakLog.Order] = [1: .time, 2: .frequency, 3: .level]

  /// The column heads' tooltips.
  static func headHelps(markers: Bool) -> [Int: String] {
    [
      0: markers ? "The marker's number, as on the tinySA." : "The peak's number, as on the screen.",
      1: markers
        ? "When the marker's signal came in."
        : "When the signal was first seen. A signal that lasted a second or more shows how long, as + 2 secs "
          + "or + 5 mins.",
      2: "Frequency of the peak, in the unit that suits it. Copies give it in MHz.",
      3: "Highest level the peak reached while held.",
    ]
  }

  /// A row a peak, in the list's order: each built again only when what it shows, or what it joins, changes
  /// (`RowKey`). A sweep changes the log, and so the list, and it rebuilt every row in sight.
  var rowsInOrder: some View {
    let context = rowContext
    let now = list.rowsNow()
    let hovered = hovered
    return LazyVStack(alignment: .leading, spacing: 0) {
      // By the rows' ids: the list compares the ids alone as it's updated, not every row's values.
      // One view an id, with no condition: a lazy stack then makes only the rows in sight. Each row in sight reads its
      // row as it is now, as its values change (`LiveRow`): the list is made again only as rows come, go or move.
      ForEach(now.ids, id: \.self) { id in
        LiveRow(values: list.rowValues, id: id) { id in
          let entry = list.liveRow(id, now)
          var context = context
          context.sweepTime = list.shown.sweepTime
          return PeakRowView(key: rowKey(entry, context, now, hovered: hovered)) { peakRow(entry) }.equatable()
        }
        .id(id)
      }
    }
    .padding(.vertical, Self.rowsPadding * s)
    .coordinateSpace(name: Self.rowsSpace)
    // Pressed on a row and dragged up or down: the rows from there highlighted, the list scrolled past its edges.
    .gesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.rowsSpace))
        .onChanged { drag in highlight(from: drag.startLocation.y, to: drag.location.y) }
        .onEnded { _ in stopEdgeScroll() })
    // A click: the highlight gone (a row does nothing else on a click).
    .simultaneousGesture(TapGesture().onEnded { list.highlighted = [] })
  }

  /// What every row shows the same way, from the list and the app's settings: a part of each row's key (`RowKey`).
  private var rowContext: RowKey.Context {
    RowKey.Context(
      hours24: list.hours24, numbered: list.numbered, columns: list.columns, width: list.width, unit: list.shown.unit,
      sweepTime: list.shown.sweepTime, inputEstimated: list.inputEstimated, inputGainUnknown: list.inputGainUnknown,
      markers: list.source == .markers, glass: ToolbarLook.glass, lighter: list.lighterWindow,
      theme: ThemeColor.color, labelColor: Preferences.peakLabelColor.color,
      contrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
  }

  /// Row `entry`'s key: the row itself, what the list has of it, and what its neighbours share with it (a highlight,
  /// a wash or a bar they join).
  private func rowKey(_ entry: PeakLog.Entry, _ context: RowKey.Context, _ now: PeakList.RowsNow, hovered: Int?)
    -> RowKey
  {
    let ids = now.ids
    func neighbour(_ i: Int?) -> RowKey.Neighbour? {
      guard let i, ids.indices.contains(i) else { return nil }
      let id = ids[i]
      return RowKey.Neighbour(
        id: id, lit: now.lit(id), washing: now.washing(id), barred: now.barred(id), batch: now.arrival(id)?.batch)
    }
    let at = now.place(of: entry.id)
    return RowKey(
      shown: RowKey.Shown(entry), context: context, warning: now.inputWarning(entry), spur: now.spurMark(entry),
      highlighted: now.highlighted.contains(entry.id), flashing: now.flashing.contains(entry.id),
      hovered: hovered == entry.id, washing: now.washing(entry.id), barred: now.barred(entry.id),
      arrival: now.arrival(entry.id), above: neighbour(at.map { $0 - 1 }), below: neighbour(at.map { $0 + 1 }))
  }

  private static let rowsSpace = "side list rows content"
  static let rowsPadding: CGFloat = 2

  /// A row's height: every row is one line of the same font.
  private var rowHeight: CGFloat { (14 * s * 1.2).rounded() + 6 * s }

  /// The row at `y` in the rows' own space, kept to the first and the last.
  private func rowIndex(at y: CGFloat, count: Int) -> Int {
    min(max(Int(((y - Self.rowsPadding * s) / rowHeight).rounded(.down)), 0), max(count - 1, 0))
  }

  /// The rows from the one at `from` to the one at `to` highlighted; past the list's top or bottom, it scrolls.
  private func highlight(from: CGFloat, to: CGFloat) {
    let rows = list.rows
    guard !rows.isEmpty else { return }
    let (a, b) = (rowIndex(at: from, count: rows.count), rowIndex(at: to, count: rows.count))
    let run = rows[min(a, b)...max(a, b)].map(\.id)
    if list.highlighted != run { list.highlighted = run }
    edgeScroll(at: to, from: from)
  }

  @State private var edgeTimer: Timer?

  /// Dragged past what shows: scrolled a row at a time while it stays there, the highlight following.
  private func edgeScroll(at y: CGFloat, from start: CGFloat) {
    guard let scroll = list.scrollView, let document = scroll.documentView else { return }
    let shown = scroll.documentVisibleRect
    let (top, bottom) = document.isFlipped ? (shown.minY, shown.maxY) : (document.frame.height - shown.maxY, document.frame.height - shown.minY)
    let step: CGFloat = y < top ? -rowHeight : y > bottom ? rowHeight : 0
    edgeTimer?.invalidate()
    edgeTimer = nil
    guard step != 0 else { return }
    let list = list
    let height = rowHeight
    let pad = Self.rowsPadding * s
    var reach = y
    edgeTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
      MainActor.assumeIsolated {
        let clip = scroll.contentView
        let most = max(0, document.frame.height - clip.bounds.height)
        let moved = document.isFlipped ? clip.bounds.origin.y + step : clip.bounds.origin.y - step
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(max(moved, 0), most)))
        scroll.reflectScrolledClipView(clip)
        reach += step
        let rows = list.rows
        guard !rows.isEmpty else { return }
        let index = { (y: CGFloat) in min(max(Int(((y - pad) / height).rounded(.down)), 0), rows.count - 1) }
        let (a, b) = (index(start), index(reach))
        list.highlighted = rows[min(a, b)...max(a, b)].map(\.id)
      }
    }
  }

  private func stopEdgeScroll() {
    edgeTimer?.invalidate()
    edgeTimer = nil
  }

  @ViewBuilder private var rows: some View {
    if list.shown.entries.isEmpty {
      Text(list.source == .markers ? "No markers" : "No peaks")
        .font(.system(size: 13 * s))
        .foregroundStyle(look.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ListSpace(place: "no rows"))
    } else {
      scrolledRows
    }
  }

  /// How tall the rows are together, with the room above the first and below the last.
  static func rowsHeight(count: Int, size: SideListTextSize) -> CGFloat {
    let s = size.scale
    return CGFloat(count) * ((14 * s * 1.2).rounded() + 6 * s) + 2 * rowsPadding * s
  }

  /// How much of a list `shown` points tall its rows leave empty below the last one: none once they fill it.
  static func spaceBelowRows(count: Int, size: SideListTextSize, shown: CGFloat) -> CGFloat {
    max(0, (shown - rowsHeight(count: count, size: size)).rounded(.down))
  }

  private var scrolledRows: some View {
    ScrollViewReader { scroller in
      ScrollView {
        rowsInOrder
          // A list at its bottom stays there as the window or the text changes size.
          .background(
            BottomPin(
              textSize: list.textSize, list: list, follows: list.follows,
              keepsFromBottom: list.order == .time && list.reversed,
              tips: RowTips(
                count: list.rowCount, top: Self.rowsPadding * s, height: rowHeight,
                text: { [list] i in
                  let rows = list.rows
                  return rows.indices.contains(i) ? Self.rowTip(rows[i], list: list) : nil
                })))
      }
      // Below the last row, where the rows don't fill the list: a drag moves the window, and a click takes the
      // highlight away as a click on a row does. Rows that fill the list leave no such space.
      .overlay(alignment: .bottom) {
        GeometryReader { area in
          let space = Self.spaceBelowRows(count: list.rowCount, size: list.textSize, shown: area.size.height)
          if space >= 1 {
            ListSpace(place: "below the rows", clicked: { list.highlighted = [] })
              .frame(height: space)
              .frame(maxHeight: .infinity, alignment: .bottom)
          }
        }
      }
      .overlay(alignment: list.newOutOfView?.above == true ? .top : .bottom) {
        if let new = list.newOutOfView {
          NewRowsButton(count: new.count, above: new.above, scale: s) {
            withAnimation(.easeOut(duration: 0.2)) { scroller.scrollTo(new.newest, anchor: new.above ? .top : .bottom) }
          }
          .padding(.vertical, 6 * s)
        }
      }
      .onHover { pointerOver = $0 }
      .onAppear { scroll(scroller, .shown) }
      .onChange(of: list.order) { _ in
        // Once the rows are in their new order.
        DispatchQueue.main.async { scroll(scroller, .chosen) }
      }
      .onChange(of: list.reversed) { _ in DispatchQueue.main.async { scroll(scroller, .chosen) } }
      .onChange(of: list.shown.entries.count) { _ in
        withAnimation(.easeOut(duration: 0.2)) { scroll(scroller, .rowsCame) }
      }
    }
  }

  /// Whether what shows, ending `gap` points short of the rows' end, is at their bottom: within `row` of it.
  static func atBottom(gap: CGFloat, row: CGFloat) -> Bool { gap <= row }

  /// What moves the list's scroll: the list shown, an order chosen, rows added or taken out.
  enum ScrollCause { case shown, chosen, rowsCame }

  private func scroll(_ scroller: ScrollViewProxy, _ cause: ScrollCause) {
    guard
      let to = Self.scroll(
        list.order, reversed: list.reversed, list.shown, cause, pointerOver: pointerOver,
        highlighted: !list.highlighted.isEmpty)
    else { return }
    scroller.scrollTo(to.row, anchor: to.anchor)
    // SwiftUI scrolls as the list is next drawn: drawn a moment after the scroll is asked, so it doesn't wait for the
    // next sweep, the list being drawn only as it changes.
    DispatchQueue.main.async { [list] in list.objectWillChange.send() }
  }

  /// Where the list scrolls to, if anywhere. By time, oldest first, to the newest row at the bottom, and by level,
  /// strongest first, to the strongest at the top, as rows come too unless the pointer is over the list. Every other
  /// order to its top when shown or chosen, then nowhere on its own.
  static func scroll(
    _ order: PeakLog.Order, reversed: Bool, _ log: PeakLog, _ cause: ScrollCause, pointerOver: Bool,
    highlighted: Bool = false
  ) -> (row: Int, anchor: UnitPoint)? {
    // Rows highlighted: new rows don't move the list from under them.
    if highlighted, cause == .rowsCame { return nil }
    let rows = log.entries(in: order, reversed: reversed)
    if order == .time, !reversed {
      guard cause != .rowsCame || !pointerOver, let last = rows.last else { return nil }
      return (last.id, .bottom)
    }
    if order == .level, !reversed {
      guard cause != .rowsCame || !pointerOver, let first = rows.first else { return nil }
      return (first.id, .top)
    }
    guard cause != .rowsCame, let first = rows.first else { return nil }
    return (first.id, .top)
  }

  /// A row of the list's columns, the number's left out unless the list is `numbered`; `byHand`: its number filled in
  /// the labels' colour, black, as a label added by hand is on the screen (its time, with no number). `units`: the
  /// frequency's unit drawn lighter than its number; `lighter`: words drawn lighter after a column's text (how long the
  /// signal lasted, after its time).
  private func row(
    _ texts: [String], byHand: Bool = false, lighter: [Int: String] = [:], units: Bool = false,
    helps: [Int: String] = [:], heads: Bool = false, inks: [Int: Color] = [:], struck: Bool = false,
  ) -> some View {
    let columns = list.columns
    let mark = columns.shown[0]  // the cell a custom label fills
    // Room the header asks for past the columns' goes evenly into the gaps.
    let extra = max(0, list.width - PeakList.scrollerRoom - columns.width) / CGFloat(columns.shown.count - 1)
    // What follows the frequency (a wideband signal's width) takes the row's spare room to its left before it gives
    // way: its gap down to the least, and what this row's time leaves of its column. The list is never wider for it.
    var reach: CGFloat = 0
    // Whether what follows the frequency fits whole in that room: a cut width or channel count ("1…") reads as a
    // wrong number, so it shows whole or not at all, its tooltip saying it either way.
    var afterFits = false
    var lighter = lighter
    func measured(_ text: String) -> CGFloat {
      SideListColumns.rowWidth(text, scale: s, medium: look.rowsMedium).rounded(.up)
    }
    if units, let after = lighter[2], !heads {
      let spareTime = max(0, columns.widths[1] - measured(texts[1] + (lighter[1] ?? "")))
      reach = max(0, columns.gap(before: 2) + extra - columns.leastGap) + spareTime
      afterFits = measured(texts[2] + "  " + after) <= columns.widths[2] + reach
    }
    // The time's lighter duration whole, or a shorter whole form ("+ 105 s"), or none, never cut short ("+ 105 s…"):
    // a cut number reads as a wrong one. Its tooltip has it in full.
    if !heads, let duration = lighter[1] {
      let room = columns.widths[1]
      if measured(texts[1] + duration) > room {
        let short = duration.replacingOccurrences(of: " secs", with: " s").replacingOccurrences(of: " mins", with: " min")
        lighter[1] = measured(texts[1] + short) <= room ? short : nil
      }
    }
    return HStack(spacing: 0) {
      ForEach(columns.shown, id: \.self) { i in
        let width = columns.widths[i]
        let alignment: Alignment = i == 1 ? .leading : .trailing
        Group {
          if heads, let order = Self.headOrders[i] {
            let sorted = list.order == order
            HeadButton(
              name: texts[i], clock: order == .time, scale: s, width: width, alignment: alignment,
              arrow: sorted ? (PeakList.ascending(order, reversed: list.reversed) ? "chevron.up" : "chevron.down") : nil,
              help: (helps[i] ?? "") + " Click to sort, click again to reverse.",
              state: sorted ? "sorted, " + PeakList.sortState(order, reversed: list.reversed) : "not sorted"
            ) { list.sort(by: order) }
          } else if i == mark, byHand {
            HStack(spacing: 0) {
              Text(texts[i])
                .foregroundStyle(Color(nsColor: PeakColor.words(on: Preferences.peakLabelColor.color)))
                .padding(.horizontal, 3 * s)
                .background(Color(nsColor: Preferences.peakLabelColor.color), in: RoundedRectangle(cornerRadius: 3 * s))
              if let after = lighter[i] { Text(after).opacity(0.6) }
            }
            .lineLimit(1)
            .frame(width: width, alignment: alignment)
          } else if let after = lighter[i], i != 2 || !units {
            // Sized for "+ 299 secs", the longest (`SideListColumns`), whole or in its short form as above. Its tooltip
            // has it in full, and how close a duration is: a sweep either way.
            HStack(spacing: 0) {
              Text(texts[i]).fixedSize()
              Text(after).opacity(0.6).fixedSize()
            }
            .frame(width: width, alignment: alignment)
            .modifier(Tip(helps[i] ?? texts[i] + after + ", ± one sweep"))
          } else if i == 2, units, let space = texts[i].lastIndex(of: " ") {
            // The unit lighter, and after it what's lighter still to say of the signal: a wideband signal's width
            // ("78 MHz"). The column isn't widened for it: the frequency always shows whole, and what follows shows
            // whole where the row has room, else not at all (`afterFits`).
            HStack(spacing: 0) {
              Text(texts[i][..<space]).strikethrough(struck).fixedSize()
              Text(texts[i][space...]).strikethrough(struck).opacity(0.6).fixedSize()
              if let after = lighter[i], afterFits {
                Text("  " + after).opacity(0.6).fixedSize()
              }
            }
            .lineLimit(1)
            .frame(width: width + reach, alignment: alignment)
          } else if let ink = inks[i] {
            Text(texts[i]).lineLimit(1).foregroundStyle(ink).frame(width: width, alignment: alignment)
          } else {
            Text(texts[i]).lineLimit(1).frame(width: width, alignment: alignment)
          }
        }
        .modifier(Tip(heads && Self.headOrders[i] != nil ? nil : helps[i]))
        .padding(.leading, i == mark ? 0 : columns.gap(before: i) + extra - (i == 2 ? reach : 0))
      }
    }
    .padding(.horizontal, columns.padding)
  }

  /// What VoiceOver says of a row, its columns in order: "New" first while it's marked (`NewMark`), its number where the
  /// list shows numbers, its time and how long it lasted, its frequency and its level, and the level's warning sign in
  /// the words of its tooltip.
  static func spoken(_ entry: PeakLog.Entry, list: PeakList, new: Bool) -> String {
    let time = PeakHold.clock(entry.shownTime, hours24: list.hours24) + (PeakLog.lasted(entry).map { " " + $0 } ?? "")
    // What the lighter words after the frequency say, in words: a signal's width.
    let kind = PeakList.afterFrequency(entry).map { $0 + " wide" }
    let parts = [new ? "New" : nil, list.numbered ? "\(entry.number)" : nil, time, PeakList.frequencyText(entry), kind,
      entry.dBm + " " + list.shown.unit, list.inputWarning(entry).map(spokenWarning)]
    return parts.compactMap { $0 }.joined(separator: ", ")
  }

  /// A level's warning as VoiceOver says it: its tooltip's first sentence, "The tinySA is compressing".
  static func spokenWarning(_ warning: InputWarning) -> String {
    let tip = warning.tip()
    return String(tip[..<(tip.range(of: ". ")?.lowerBound ?? tip.endIndex)])
  }

  /// A row's state for VoiceOver, its value: labelled on the screen, seen now, or ended; and what the attenuation check
  /// found, as its tooltip says it ("Made by the tinySA, not on air (attenuation
  /// check at 21:14:05)"), the row struck through when the tinySA made it.
  static func spokenState(_ entry: PeakLog.Entry, list: PeakList) -> String {
    var state = entry.held ? "labelled" : entry.present ? "seen now" : "ended"
    if let mark = list.spurMark(entry) {
      state += ", " + mark.origin.tip(at: PeakHold.clock(mark.at, hours24: list.hours24))
    }
    return state
  }

  /// A row's tooltip: the marker or the peak, on the screen or not.
  static func rowTip(_ entry: PeakLog.Entry, list: PeakList) -> String {
    if list.source == .markers {
      return entry.held ? "Marker \(entry.number), on the tinySA's screen" : "Marker \(entry.number), moved or off"
    }
    let name = list.numbered ? "Peak \(entry.number)" : "This peak"
    let origin = list.spurMark(entry).map { ". " + $0.origin.tip(at: PeakHold.clock($0.at, hours24: list.hours24)) } ?? ""
    let state =
      entry.held ? "\(name), circled on the screen" : entry.present ? "\(name), seen now without a label" : "\(name), no longer seen"
    var tip = state + (entry.byHand ? ". Custom label." : "")
    if let occupancy = entry.occupancy, entry.sweepsSinceBegan > 1 {
      tip += (tip.hasSuffix(".") ? " " : ". ") + "Seen in \(Int((occupancy * 100).rounded()))% of sweeps."
    }
    if let before = entry.continues, let earlier = list.shown.entries.first(where: { $0.id == before }) {
      tip += (tip.hasSuffix(".") ? " " : ". ")
        + "Continues the row that began at \(PeakHold.clock(earlier.shownTime, hours24: list.hours24))."
    }
    if let signal = PeakLog.signalTip(entry) { tip += (tip.hasSuffix(".") ? " " : ". ") + signal }
    return tip + origin
  }

  private func peakRow(_ entry: PeakLog.Entry) -> some View {
    let time = PeakHold.clock(entry.shownTime, hours24: list.hours24)
    let warning = list.inputWarning(entry)
    let made = list.spurMark(entry)?.origin.byTheTinySA == true
    let lasted = PeakLog.lasted(entry)
    var helps: [Int: String] = [:]
    if let warning { helps[3] = warning.tip(estimated: list.inputEstimated, gainUnknown: list.inputGainUnknown) }
    // How close a duration is: a sweep at either end, its length as the list saw the sweeps.
    if let lasted {
      helps[1] = time + " " + lasted + ", ± one sweep" + (list.shown.sweepTime.map { String(format: " (%.1f s)", $0) } ?? "")
    }
    let lit = list.highlighted.contains(entry.id) || list.flashing.contains(entry.id)
    // Bright while its signal is seen or it's labelled, grey once it's gone; seen without a label, a little quieter, so
    // the labelled rows stand out as the list grows past them.
    let ink = look.rowInk(
      list.highlighted.contains(entry.id), list.flashing.contains(entry.id), (entry.held || entry.present) && !made)
    let quiet = entry.present && !entry.held && !made && !lit
    var lighter: [Int: String] = [:]
    if let lasted { lighter[1] = " " + lasted }
    if let after = PeakList.afterFrequency(entry) { lighter[2] = after }
    return row(
      ["\(entry.number)", time, PeakList.frequencyText(entry), list.levelText(entry)],
      byHand: entry.byHand, lighter: lighter, units: true,
      helps: helps, inks: warning.map { [3: Self.warningInk($0)] } ?? [:], struck: made)
      .font(.system(size: 14 * s, weight: look.rowsMedium ? .medium : .regular).monospacedDigit())
      .foregroundStyle(quiet ? ink.opacity(look.unlabelledInk) : ink)
      .padding(.vertical, 3 * s)
      .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
      .background(rowBackground(entry))
      .contentShape(Rectangle())
      .contextMenu { [id = entry.id] in rowMenu(id) }
      .onHover { [id = entry.id] inside in
        // Left for another row: that row's, whichever is told first.
        if inside {
          hovered = id
          list.onHover(list.row(id))
        } else if hovered == id {
          hovered = nil
          list.onHover(nil)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Self.spoken(entry, list: list, new: list.barred(entry.id)))
      .accessibilityValue(Self.spokenState(entry, list: list))
      .accessibilityAction(named: "Copy") { [id = entry.id] in copy(from: id) }
      .accessibilityAction(named: "Copy Frequency") { [id = entry.id] in copyFrequency(from: id) }
      .accessibilityAction(named: "Copy as CSV") { [id = entry.id] in copyCSV(from: id) }
      .accessibilityAction(named: "Save Rows as CSV") { [id = entry.id] in saveRows(from: id) }
  }

  /// A warning's colour in the level column: orange near compression, red compressing or over the limit.
  static func warningInk(_ warning: InputWarning) -> Color {
    Color(nsColor: warning == .near ? .systemOrange : .systemRed)
  }

  /// Highlighted by a drag, or just copied: filled, its words in the full ink.
  private func lit(_ entry: PeakLog.Entry) -> Bool { lit(entry.id) }
  private func lit(_ id: Int) -> Bool { list.highlighted.contains(id) || list.flashing.contains(id) }

  /// A row's fill, as the look has it (`SideListLook`): under the pointer, highlighted, or lit for the moment after a
  /// copy. In the app's own look a little in from the panel's edges with round corners, and highlighted rows one
  /// after another make one block, round at its ends only.
  private func rowBackground(_ entry: PeakLog.Entry) -> some View {
    let flashing = list.flashing.contains(entry.id)
    let highlighted = list.highlighted.contains(entry.id)
    let colour = look.rowFill(highlighted, flashing, hovered == entry.id)
    var above = false
    var below = false
    let washes = list.washing(entry.id) && !highlighted && !flashing
    if highlighted || flashing || washes {
      let ids = list.rowIDs
      if let at = list.place(of: entry.id) {
        // Highlighted rows one after another make one block, and so do the washes of rows that came together.
        func joins(_ i: Int) -> Bool {
          guard ids.indices.contains(i) else { return false }
          return washes
            ? list.sameBatch(entry.id, ids[i]) && list.washing(ids[i]) && !self.lit(ids[i])
            : self.lit(ids[i])
        }
        above = joins(at - 1)
        below = joins(at + 1)
      }
    }
    let corner = look.rowCorner * s
    let shape = RowFill(top: above ? 0 : corner, bottom: below ? 0 : corner)
    // A new row's wash passes through, never on a highlighted or flashing row, so it never looks highlighted.
    let arrival = list.arrival(entry.id)
    let wash = washes ? arrival.map {
      RowMarks.Wash(
        began: $0.at, shape: $0.wash, top: above ? 0 : corner, bottom: below ? 0 : corner, inset: look.rowInset * s)
    } : nil
    let bar =
      list.barred(entry.id) ? arrival.map { newBar(entry, began: $0.at, highlighted: highlighted || flashing) } : nil
    return shape.fill(colour)
      .padding(.horizontal, look.rowInset * s)
      .overlay {
        if wash != nil || bar != nil { RowMarks(wash: wash, bar: bar) }
      }
  }

  /// A new row's bar at its trailing edge, away from the picture (`NewMark`): in the inset right of the row's fill, a
  /// couple of points off the list's edge at least, so it never sits against the window's border or a scroller and the
  /// list is no wider. Rows of one update one after another share one bar, round
  /// at its ends only. In the highlight's words' colour on a highlighted row, so it still shows. Wider and opaque with
  /// Increase Contrast.
  private func newBar(_ entry: PeakLog.Entry, began: Date, highlighted: Bool) -> RowMarks.Bar {
    let ids = list.rowIDs
    var above = false
    var below = false
    if let at = list.place(of: entry.id) {
      above = at > 0 && list.sameBatch(entry.id, ids[at - 1])
      below = at + 1 < ids.count && list.sameBatch(entry.id, ids[at + 1])
    }
    let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    let width = (contrast ? 4 : NewMark.barWidth) * s
    return RowMarks.Bar(
      began: began, above: above, below: below, width: width,
      end: 2 * s,  // the row's height less 4 points, at either end not joined
      trailing: max(2 * s, (look.rowInset * s - width) / 2),
      ink: highlighted ? look.rowInk(true, false, entry.held) : nil)
  }

  /// A row's right-click menu: Copy and Copy Frequency (every highlighted row when it's one of them), and Copy Rows
  /// with the columns' names on a highlighted row.
  @ViewBuilder private func rowMenu(_ id: Int) -> some View {
    Button("Copy") { copy(from: id) }
    Button("Copy Frequency") { copyFrequency(from: id) }
    if list.highlighted.contains(id) {
      Button("Copy Rows") {
        guard let entry = list.row(id) else { return }
        let rows = list.rowsToCopy(from: entry)
        list.copy(list.text(rows, header: true), rows: rows)
      }
    }
    Button("Copy as CSV") { copyCSV(from: id) }
    Divider()
    Button("Save Rows as CSV") { saveRows(from: id) }
  }

  /// The rows as Save's CSV file has them, its header first.
  private func copyCSV(from id: Int) {
    guard let entry = list.row(id) else { return }
    let rows = list.rowsToCopy(from: entry)
    list.copy(list.csvFile(rows), rows: rows)
  }

  /// The rows saved as a CSV file, as Save saves the list, the highlight gone.
  private func saveRows(from id: Int) {
    guard let entry = list.row(id) else { return }
    let rows = list.rowsToCopy(from: entry)
    list.highlighted = []
    list.onSaveRows(rows)
  }

  private func copy(from id: Int) {
    guard let entry = list.row(id) else { return }
    let rows = list.rowsToCopy(from: entry)
    list.copy(list.text(rows, header: false), rows: rows)
  }

  private func copyFrequency(from id: Int) {
    guard let entry = list.row(id) else { return }
    let rows = list.rowsToCopy(from: entry)
    list.copy(list.frequencies(rows), rows: rows)
  }
}

/// Empty space of the side list: around the header's controls, and below the last row where the rows don't fill the
/// list. A press there dragged past `ScreenView.dragDistance` moves the window, from the press's own mouse-down, as a
/// drag in the empty space around the picture does (`ScreenView.moveWindow`, `SystemDrag`). Let go before that, it's a click, which
/// below the rows takes the highlight away. A press is judged by where it starts: the view is only where the space is.
/// The click that brings the window forward moves the window too, and does nothing else. Not in the window's resize
/// band, which stays macOS's.
struct ListSpace: NSViewRepresentable {
  /// Which space, for the log.
  var place: String
  var clicked: () -> Void = {}

  func makeNSView(context: Context) -> SpaceView {
    let view = SpaceView()
    view.place = place
    view.clicked = clicked
    return view
  }

  func updateNSView(_ view: SpaceView, context: Context) {
    view.place = place
    view.clicked = clicked
  }

  final class SpaceView: NSView {
    var place = ""
    var clicked: () -> Void = {}
    /// Told a press's mouse-down in place of the window's drag from it (`SystemDrag`): tests watch it.
    var dragWindow: ((NSEvent) -> Void)?
    /// The press under way: its mouse-down, and whether it's the click that brought the window forward.
    private var held: (down: NSEvent, activating: Bool)?
    /// The mouse-down of the click that brings the window forward, by its time (`acceptsFirstMouse`).
    private var activatingDown: TimeInterval?
    private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "clicks")

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
      if let event { activatingDown = event.timestamp }
      return true
    }

    /// Whether a point of the window is clear of its resize band along its left, right and bottom edges.
    private func clearOfResizeBand(_ point: NSPoint) -> Bool {
      guard let window else { return true }
      let band = ScreenView.resizeBand
      return point.x >= band && point.x <= window.frame.width - band && point.y >= band
    }

    override func mouseDown(with event: NSEvent) {
      guard clearOfResizeBand(event.locationInWindow) else { return super.mouseDown(with: event) }
      held = (event, event.timestamp == activatingDown)
      activatingDown = nil
      Self.log.notice("press in the side list's empty space (\(self.place, privacy: .public)): held, its drag the window's")
    }

    override func mouseDragged(with event: NSEvent) {
      guard let press = held else { return super.mouseDragged(with: event) }
      let (from, to) = (press.down.locationInWindow, event.locationInWindow)
      guard hypot(to.x - from.x, to.y - from.y) > ScreenView.dragDistance else { return }
      held = nil
      Self.log.notice("press in the side list's empty space moved: the window's drag")
      if let dragWindow { return dragWindow(press.down) }
      SystemDrag.begin(window, from: press.down, in: .sideList)
    }

    override func mouseUp(with event: NSEvent) {
      guard let press = held else { return super.mouseUp(with: event) }
      held = nil
      if !press.activating { clicked() }
    }
  }
}

/// The side list's rows' tooltips: how many rows, where the first begins and how tall each is, and a row's words.
struct RowTips {
  var count = 0
  var top: CGFloat = 0
  var height: CGFloat = 0
  var text: (Int) -> String? = { _ in nil }
}

/// Keeps the side list at its bottom through a resize: SwiftUI's scroll view keeps its top where it was as it shrinks
/// or grows, so a list at its bottom (within a row of it) lost its last rows. It watches the AppKit scroll view under
/// the rows: scrolled by the person, it notes whether they're at the bottom; resized (the window, the panel, the text
/// size), it goes back to the bottom if they were. A list in the middle keeps its top row, as before.
struct BottomPin: NSViewRepresentable {
  var textSize: SideListTextSize
  /// Told the scroll view, for a highlighting drag past its edges.
  var list: PeakList?
  /// By time, oldest first: kept at the bottom through a resize. Any other order keeps its top, as a scroll view does.
  var follows = true
  /// By time, newest first: rows coming at the top leave the rows shown where they are, unless the list is at its top,
  /// where they show.
  var keepsFromBottom = false
  /// The rows' tooltips, a rectangle a row (`RowTips`).
  var tips = RowTips()

  func makeNSView(context: Context) -> PinView { PinView() }

  func updateNSView(_ view: PinView, context: Context) {
    view.list = list
    view.follows = follows
    view.keepsFromBottom = keepsFromBottom
    view.tips = tips
    view.attach()
    if view.textSize != textSize {
      if view.textSize != nil { view.resized() }
      view.textSize = textSize
    }
  }

  final class PinView: NSView, NSViewToolTipOwner {
    var textSize: SideListTextSize?
    /// The rows' tooltips: registered again only when the rows' number, height or place changes, so one showing
    /// isn't taken from under the pointer as the list updates each sweep. SwiftUI's own, a row each, stayed up after
    /// the pointer had gone to another row or below the rows (1.8.0).
    var tips = RowTips() {
      didSet {
        guard tips.count != oldValue.count || tips.top != oldValue.top || tips.height != oldValue.height else { return }
        // Rows come at the end of the rectangles, which go by a row's place, not by which row it is: only the new
        // ones added. Placing every row's again as rows came grew with the session, 12% of the list's time with 1,450
        // rows (1.8.0).
        if tips.count > oldValue.count, tips.top == oldValue.top, tips.height == oldValue.height,
          bounds.width == tipsWidth
        {
          // Only where the rows registered reach the end, as they do while the list follows its newest rows.
          if tipsRange.upperBound == oldValue.count { placeTips(from: oldValue.count) }
        } else {
          placeTips()
        }
      }
    }
    private var tipsWidth: CGFloat = 0
    /// The rows whose rectangles are registered: those in sight and `tipsAround` either side, moved along as the list
    /// scrolls (`keepTips`). AppKit takes a view's tooltips away one at a time, each a search through the rest, so
    /// taking away every row's, as a change of width or a row going does, grew with the square of the rows: 0.27 s at
    /// 10,000 rows and 1.1 s at 20,000, the window held all that time (1.8.0).
    private(set) var tipsRange = 0..<0
    static let tipsAround = 64
    /// How many rows' rectangles are registered.
    var tipsPlaced: Int { tipsRange.count }

    override var isFlipped: Bool { true }  // the rows from the top, as SwiftUI lays them out

    override func setFrameSize(_ newSize: NSSize) {
      super.setFrameSize(newSize)
      if newSize.width != tipsWidth { placeTips() }
    }

    /// The rows in sight, from the top.
    private var rowsInSight: Range<Int> {
      guard tips.height > 0, tips.count > 0 else { return 0..<0 }
      // None in sight (out of a window): the first rows, as far as `tipsAround` reaches.
      let shown = visibleRect
      guard !shown.isEmpty, shown.minY.isFinite, shown.maxY.isFinite else { return 0..<0 }
      // Kept to the rows before it's made a whole number: a view out of a window can say it shows all the plane.
      func row(_ y: CGFloat, _ rule: FloatingPointRoundingRule) -> Int {
        Int(min(max(Double((y - tips.top) / tips.height).rounded(rule), 0), Double(tips.count)))
      }
      let low = row(shown.minY, .down)
      return low..<min(max(low, row(shown.maxY, .up)), low + 512)  // a list's height in rows, at most
    }

    /// A rectangle a row, from the top, as wide as the rows, for the rows in sight and `tipsAround` either side.
    /// `first`: the rows before it already have theirs, and the ones from it are added up to the same reach.
    private func placeTips(from first: Int? = nil) {
      let sight = rowsInSight
      let reach = max(0, sight.lowerBound - Self.tipsAround)..<min(tips.count, sight.upperBound + Self.tipsAround)
      var range: Range<Int>
      if let first, !tipsRange.isEmpty {
        range = first..<max(first, reach.upperBound)
      } else {
        removeAllToolTips()
        tipsRange = 0..<0
        range = reach
      }
      tipsWidth = bounds.width
      guard tips.height > 0, bounds.width > 0 else { return }
      if first == nil && range.isEmpty { return }
      for i in range {
        let rect = NSRect(x: 0, y: tips.top + CGFloat(i) * tips.height, width: bounds.width, height: tips.height)
        addToolTip(rect, owner: self, userData: UnsafeMutableRawPointer(bitPattern: i + 1))
      }
      tipsRange = tipsRange.isEmpty ? range : tipsRange.lowerBound..<max(tipsRange.upperBound, range.upperBound)
    }

    /// The registered rows still cover what's in sight, with a few rows either side, or they're placed around it again.
    private func keepTips() {
      let sight = rowsInSight
      let cushion = Self.tipsAround / 4
      let needed = max(0, sight.lowerBound - cushion)..<min(tips.count, sight.upperBound + cushion)
      guard !needed.isEmpty, needed.lowerBound < tipsRange.lowerBound || needed.upperBound > tipsRange.upperBound
      else { return }
      placeTips()
    }

    /// The row's tooltip as it is when it shows: held or gone, its number now.
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
      let i = Int(bitPattern: data) - 1
      return tips.text(i) ?? ""
    }
    weak var list: PeakList?
    var follows = true
    var keepsFromBottom = false
    /// The rows' height when last seen, and where they were scrolled to while that was their height, for rows coming
    /// at the top.
    private var rowsHeight: CGFloat?
    private var steadyOrigin: CGFloat?
    /// Until when the list stays at its top: rows came there while it was (the scroll view would keep the rows shown).
    private var topUntil = Date.distantPast
    private weak var scroll: NSScrollView?
    private var watching: [NSObjectProtocol] = []
    /// What showed when last scrolled, and whether that was the bottom (nil until first seen).
    private var shownSize: NSSize?
    private(set) var atBottom: Bool?
    /// Tries at finding the scroll view, before SwiftUI has made it.
    private var tries = 0
    /// Until when a change of the rows' height is a resize's (larger text), not rows coming.
    private var resizingUntil = Date.distantPast

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      attach()
    }

    override func layout() {
      super.layout()
      attach()
      keepTips()
    }

    /// Watching the scroll view the rows are in, once there is one (SwiftUI may make it after this view moves to the
    /// window), and again if it's another.
    func attach() {
      guard window != nil, let scroll = enclosingScrollView, let document = scroll.documentView else {
        if window == nil {
          detach()
        } else if tries < 20 {
          // Not made yet: again in a moment.
          tries += 1
          DispatchQueue.main.async { [weak self] in self?.attach() }
        }
        return
      }
      tries = 0
      guard scroll !== self.scroll || watching.isEmpty else { return }
      detach()
      self.scroll = scroll
      list?.scrollView = scroll
      let clip = scroll.contentView
      clip.postsBoundsChangedNotifications = true
      clip.postsFrameChangedNotifications = true
      document.postsFrameChangedNotifications = true
      // Where it is now: at its bottom or not.
      shownSize = clip.bounds.size
      atBottom = document.frame.height > 0 ? PeakListView.atBottom(gap: gap, row: row) : nil
      let center = NotificationCenter.default
      watching.append(
        center.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.clipChanged() }
        })
      watching.append(
        center.addObserver(forName: NSView.frameDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.clipChanged() }
        })
      watching.append(
        center.addObserver(forName: NSView.frameDidChangeNotification, object: document, queue: .main) {
          [weak self] _ in
          MainActor.assumeIsolated { self?.rowsChanged() }
        })
    }

    private func detach() {
      watching.forEach(NotificationCenter.default.removeObserver)
      watching = []
      scroll = nil
    }

    /// How far short of the rows' end what shows ends.
    private var gap: CGFloat {
      guard let scroll, let document = scroll.documentView else { return 0 }
      let shown = scroll.documentVisibleRect
      return document.isFlipped ? document.frame.height - shown.maxY : shown.minY
    }

    private var row: CGFloat { 22 * (textSize ?? .small).scale }

    private func clipChanged() {
      list?.updateNewOutOfView()  // the rows shown changed: "2 New" counts again
      keepTips()
      guard let scroll else { return }
      let size = scroll.contentView.bounds.size
      guard let shown = shownSize, atBottom != nil else {
        // First seen: where it is.
        shownSize = size
        atBottom = PeakListView.atBottom(gap: gap, row: row)
        return
      }
      if Date() < topUntil, scroll.contentView.bounds.origin.y > 0.5 {
        toTop()
        return
      }
      if size != shown {
        shownSize = size
        resized()
      } else if Date() < resizingUntil, atBottom == true, follows {
        toBottom()  // the rows laid out again after a resize (larger text): still at the bottom
      } else {
        atBottom = PeakListView.atBottom(gap: gap, row: row)  // scrolled
      }
      // Where it's scrolled to, unless the rows' height has just changed (rows came, and may have moved it).
      if let document = scroll.documentView, rowsHeight == nil || document.frame.height == rowsHeight {
        steadyOrigin = scroll.contentView.bounds.origin.y
      }
    }

    private func rowsChanged() {
      defer { rowsHeight = scroll?.documentView?.frame.height }
      guard atBottom != nil else { return }
      if Date() < resizingUntil {
        if atBottom == true, follows { toBottom() }
        return
      }
      // Rows came at the top (by time, newest first). The scroll view keeps the rows shown where they are, as it
      // should while the list is scrolled down; at its top, the new ones show.
      guard keepsFromBottom, let scroll, let document = scroll.documentView, let before = rowsHeight,
        document.frame.height > before, let origin = steadyOrigin, origin <= row / 2
      else { return }
      topUntil = Date().addingTimeInterval(0.3)
      toTop()
    }

    private func toTop() {
      guard let scroll else { return }
      let clip = scroll.contentView
      clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: 0))
      scroll.reflectScrolledClipView(clip)
      steadyOrigin = 0
    }

    /// The window, the panel or the text changed size: back to the bottom if the rows were there.
    func resized() {
      resizingUntil = Date().addingTimeInterval(0.5)
      if atBottom == true, follows { toBottom() }
    }

    private func toBottom() {
      guard let scroll, let document = scroll.documentView else { return }
      let clip = scroll.contentView
      let y = document.isFlipped ? max(0, document.frame.height - clip.bounds.height) : 0
      guard abs(clip.bounds.origin.y - y) > 0.5 else { return }
      clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
      scroll.reflectScrolledClipView(clip)
      shownSize = clip.bounds.size
      atBottom = true
    }
  }
}

/// The side list's "2 New": how many rows that just came are out of view, with an arrow toward them, in the theme
/// colour. A click scrolls to the newest of them. Filled a little more while the pointer is over it, more while pressed.
struct NewRowsButton: View {
  var count: Int
  var above: Bool
  var scale: CGFloat
  var action: () -> Void
  @State private var over = false

  var body: some View {
    let colour = Color(nsColor: ThemeColor.color)
    let words = Color(nsColor: ThemeColor.takesDarkWords ? .black : .white)
    Button(action: action) {
      HStack(spacing: 3 * scale) {
        ListIcon(
          symbol: above ? "arrow.up" : "arrow.down", points: 10 * scale, weight: .semibold,
          line: above ? .arrowUp : .arrowDown, lineSize: 12 * scale, stroke: 1.75)
        Text("\(count) New").font(.system(size: 12 * scale, weight: .semibold))
      }
      .foregroundStyle(words)
      .padding(.horizontal, 8 * scale)
      .padding(.vertical, 3 * scale)
      .background(Capsule().fill(colour.opacity(over ? 1 : 0.9)))
      .contentShape(Capsule())
    }
    .buttonStyle(PressDims())
    .onHover { over = $0 }
    .help("Scrolls to the rows that just came")
    .accessibilityLabel("\(count) new \(count == 1 ? "row" : "rows") out of view")
  }

  /// A press shown: a little darker while held.
  private struct PressDims: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      configuration.label.brightness(configuration.isPressed ? -0.12 : 0)
    }
  }
}

/// Everything a side list row shows, and what it shares with the rows beside it: the row is built again only when this
/// changes (`PeakRowView`).
struct RowKey: Equatable {
  /// What the list and the app's settings give every row alike.
  struct Context: Equatable {
    var hours24: Bool
    var numbered: Bool
    var columns: SideListColumns
    var width: CGFloat
    var unit: String
    var sweepTime: TimeInterval?
    var inputEstimated: Bool
    var inputGainUnknown: Bool
    var markers: Bool
    var glass: Bool
    var lighter: Bool
    var theme: NSColor
    var labelColor: NSColor
    var contrast: Bool
  }

  /// A row beside it, as far as they join: a highlight, a wash or a bar of one batch.
  struct Neighbour: Equatable {
    var id: Int
    var lit: Bool
    var washing: Bool
    var barred: Bool
    var batch: Int?
  }

  /// What the row draws and says of its entry (`PeakListView.peakRow`, `rowBackground`, `newBar`, `spoken`,
  /// `spokenState`), and nothing else. A row seen in a sweep changes in counts it never shows (its sweeps, its last
  /// sighting, how many it missed), and keyed on the whole entry it was built again every sweep. Its tooltip is
  /// worked out as the pointer comes (`rowTip`), so it isn't here. Anything a row comes to show of its entry goes
  /// here too.
  struct Shown: Equatable {
    var id: Int
    var number: Int
    var time: Date
    var lasted: String?
    var frequency: Int64
    var megahertz: String
    var level: Double
    /// When its signal came: with its frequency and level, what the spur check's finding of it goes by.
    var came: Date
    var dBm: String
    var width: Int64?
    var widthCut: Bool
    var byHand: Bool
    var held: Bool
    var present: Bool

    init(_ entry: PeakLog.Entry) {
      id = entry.id
      number = entry.number
      time = entry.shownTime
      lasted = PeakLog.lasted(entry)
      frequency = entry.frequency
      megahertz = entry.megahertz
      level = entry.level
      came = entry.came
      dBm = entry.dBm
      width = entry.width
      widthCut = entry.widthCut
      byHand = entry.byHand
      held = entry.held
      present = entry.present
    }
  }

  var shown: Shown
  var context: Context
  var warning: InputWarning?
  var spur: SpurCheck.Mark?
  var highlighted: Bool
  var flashing: Bool
  var hovered: Bool
  var washing: Bool
  var barred: Bool
  var arrival: PeakList.Arrival?
  var above: Neighbour?
  var below: Neighbour?
}

/// A side list row in sight, made again as the rows' values change (`PeakList.rowValues`), not only as the list is: a
/// sweep that changes rows' values but not which rows there are, or their order, goes to the rows in sight alone.
struct LiveRow<Row: View>: View {
  @ObservedObject var values: PeakList.Gate
  let id: Int
  let row: (Int) -> Row

  /// One view, always: a condition here, as in the list's `ForEach`, has the lazy stack make every row.
  var body: some View { row(id) }
}

/// A side list row, built (`content`) only when its key changes.
struct PeakRowView<Content: View>: View, Equatable {
  let key: RowKey
  @ViewBuilder let content: () -> Content

  static func == (a: Self, b: Self) -> Bool { a.key == b.key }

  var body: some View { content() }
}

/// A side list row's new mark drawn by Core Animation (`NewMark`): its wash over the row's fill and its bar at its
/// trailing edge, each a layer whose opacity follows its curve from the row's arrival, so a fade runs at the display's
/// rate with no work for the list. SwiftUI draws it again only as a mark begins or ends, when the shapes of rows that
/// join change. Scrolled away and back mid-fade, it carries on from where its curve is now.
struct RowMarks: NSViewRepresentable {
  struct Wash: Equatable {
    /// When the row lit, and the curve its wash follows (nil: the usual hold and fade, `NewMark`).
    var began: Date
    var shape: LabelWash?
    /// Its corners' radii, none where it joins the row above or below, and how far in from the row's sides.
    var top: CGFloat
    var bottom: CGFloat
    var inset: CGFloat
  }

  struct Bar: Equatable {
    var began: Date
    /// Joined to the bar of the row above or below: square at that end and as tall as the row there.
    var above: Bool
    var below: Bool
    var width: CGFloat
    /// How far in from the row's top and bottom at an end not joined, and from its trailing edge.
    var end: CGFloat
    var trailing: CGFloat
    /// Its colour on a highlighted row (the highlight's words'), else the theme colour.
    var ink: Color?
  }

  var wash: Wash?
  var bar: Bar?

  func makeNSView(context: Context) -> MarksView { MarksView() }

  func updateNSView(_ view: MarksView, context: Context) {
    view.set(wash: wash, bar: bar)
  }

  /// The two layers, laid out with the row.
  final class MarksView: NSView {
    private let washLayer = CAShapeLayer()
    private let barLayer = CAShapeLayer()
    private var wash: Wash?
    private var bar: Bar?

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      layer?.addSublayer(washLayer)
      layer?.addSublayer(barLayer)
      for sublayer in [washLayer, barLayer] {
        sublayer.actions = ["opacity": NSNull(), "path": NSNull(), "fillColor": NSNull(), "frame": NSNull(),
          "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
      }
      picturingWatch = NotificationCenter.default.addObserver(forName: Self.picturing, object: nil, queue: nil) {
        [weak self] _ in MainActor.assumeIsolated { self?.settle() }
      }
    }

    deinit {
      if let picturingWatch { NotificationCenter.default.removeObserver(picturingWatch) }
    }

    required init?(coder: NSCoder) { fatalError("not from a coder") }

    override var isFlipped: Bool { true }
    // Its layers are its own: AppKit draws nothing into it.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}

    /// A picture of the window is about to be drawn (the showcase's): the marks settled where their curves are.
    static let picturing = Notification.Name("RowMarks.picturing")
    nonisolated(unsafe) private var picturingWatch: NSObjectProtocol?
    // Clicks and the pointer go through to the row.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(wash: Wash?, bar: Bar?) {
      let washChanged = wash?.began != self.wash?.began || wash?.shape != self.wash?.shape
      let barChanged = bar?.began != self.bar?.began
      self.wash = wash
      self.bar = bar
      layOut()
      if washChanged { animate(washLayer, began: wash?.began, total: wash.map(Self.washTotal), amount: washAmount) }
      if barChanged { animate(barLayer, began: bar?.began, total: NewMark.barEnds, amount: barAmount) }
    }

    override func layout() {
      super.layout()
      layOut()
    }

    // Sized by SwiftUI after it's made, with no layout asked: its shapes follow its size at once.
    override func setFrameSize(_ newSize: NSSize) {
      super.setFrameSize(newSize)
      layOut()
    }

    override func viewDidChangeEffectiveAppearance() {
      super.viewDidChangeEffectiveAppearance()
      layOut()
    }

    /// The shapes, their colours and their frames, as the row is now.
    private func layOut() {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }
      let bounds = self.bounds
      washLayer.isHidden = wash == nil
      if let wash {
        let rect = bounds.insetBy(dx: wash.inset, dy: 0)
        washLayer.frame = bounds
        washLayer.path = RowFill(top: wash.top, bottom: wash.bottom).path(in: rect).cgPath
        washLayer.fillColor = resolved(Color(nsColor: ThemeColor.color).opacity(NewMark.washStrength))
      }
      barLayer.isHidden = bar == nil
      if let bar {
        let top = bar.above ? 0 : bar.end
        let bottom = bar.below ? 0 : bar.end
        let rect = CGRect(
          x: bounds.maxX - bar.trailing - bar.width, y: top, width: bar.width,
          height: max(0, bounds.height - top - bottom))
        barLayer.frame = bounds
        barLayer.path = RowFill(top: bar.above ? 0 : bar.width / 2, bottom: bar.below ? 0 : bar.width / 2)
          .path(in: rect).cgPath
        barLayer.fillColor = resolved(bar.ink ?? Color(nsColor: ThemeColor.color))
      }
    }

    private func resolved(_ color: Color) -> CGColor {
      var out = NSColor(color).cgColor
      effectiveAppearance.performAsCurrentDrawingAppearance { out = NSColor(color).cgColor }
      return out
    }

    private static func washTotal(_ wash: Wash) -> TimeInterval {
      wash.shape?.total ?? NewMark.washHeld + NewMark.washFade
    }

    private func washAmount(_ age: TimeInterval) -> Double {
      guard let wash else { return 0 }
      return wash.shape?.amount(at: age) ?? NewMark.shown(age: age).wash
    }

    private func barAmount(_ age: TimeInterval) -> Double { NewMark.shown(age: age).bar }

    /// `layer`'s opacity following `amount` from `began` for `total` seconds, on Core Animation's clock: at the
    /// display's rate, nothing asked of the list meanwhile. Its model value is where the curve is now.
    private func animate(
      _ layer: CALayer, began: Date?, total: TimeInterval?, amount: (TimeInterval) -> Double
    ) {
      layer.removeAnimation(forKey: "mark")
      guard let began, let total, total > 0 else { return }
      let age = Date().timeIntervalSince(began)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      layer.opacity = Float(amount(age))
      CATransaction.commit()
      guard age < total else { return }
      // 60 steps a second at least, as the list's clock drew it, or a sound's curve at its own steps.
      let steps = max(Int((total * 60).rounded(.up)), 2)
      let times = (0...steps).map { total * Double($0) / Double(steps) }
      let curve = CAKeyframeAnimation(keyPath: "opacity")
      curve.values = times.map { amount($0) }
      curve.keyTimes = times.map { NSNumber(value: $0 / total) }
      curve.beginTime = layer.convertTime(CACurrentMediaTime() - max(age, 0), from: nil)
      curve.duration = total
      curve.fillMode = .both
      curve.isRemovedOnCompletion = false
      layer.add(curve, forKey: "mark")
    }

    /// Its layers' own values where their curves are now: a picture of the window (the showcase's) draws those, not
    /// what the animations show.
    func settle() {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      if let wash { washLayer.opacity = Float(washAmount(Date().timeIntervalSince(wash.began))) }
      if let bar { barLayer.opacity = Float(barAmount(Date().timeIntervalSince(bar.began))) }
      CATransaction.commit()
    }

    /// The curves Core Animation follows (the tests).
    var washCurve: CAKeyframeAnimation? { washLayer.animation(forKey: "mark") as? CAKeyframeAnimation }
    var barCurve: CAKeyframeAnimation? { barLayer.animation(forKey: "mark") as? CAKeyframeAnimation }
    var washOpacity: Float { washLayer.opacity }
  }
}

/// A side list row's new mark, worked out from its age: a wash of the theme colour over the row that holds 0.8 s and
/// fades over 3.2 s, every new row's, a burst's too, so a list of new rows reads as one at a glance, and a bar
/// at its trailing edge, steady for 10 s and fading over 2 s. Every fade eases in and out. Reduce Motion keeps them: a
/// slow change of colour isn't the motion it's for, and a fade is the gentle way Apple's guidance offers in its place.
enum NewMark {
  struct Shown: Equatable {
    /// How strong each is now, from 0 (none) to 1.
    var wash: Double
    var bar: Double
    static let none = Shown(wash: 0, bar: 0)
  }

  static let washHeld: TimeInterval = 0.8
  static let washFade: TimeInterval = 3.2
  static let barHeld: TimeInterval = 10
  static let barFade: TimeInterval = 2
  /// The wash's strength, of the theme colour, at its fullest.
  static let washStrength = 0.3
  static let barWidth: CGFloat = 3

  /// When a row's bar has gone.
  static var barEnds: TimeInterval { barHeld + barFade }

  /// 1 to 0 as `x` goes from 0 to 1, easing in and out.
  private static func fading(_ x: Double) -> Double { (1 + cos(.pi * min(max(x, 0), 1))) / 2 }

  static func shown(age: TimeInterval) -> Shown {
    guard age >= 0 else { return .none }
    var wash = 0.0
    if age < washHeld + washFade {
      wash = age < washHeld ? 1 : fading((age - washHeld) / washFade)
    }
    var bar = 0.0
    if age < barHeld {
      bar = 1
    } else if age < barEnds {
      bar = fading((age - barHeld) / barFade)
    }
    return Shown(wash: wash, bar: bar)
  }

  /// How long from `age` until a row's mark begins or ends a part, its wash or its bar (`wash` the curve its sound
  /// gave its wash, nil the usual one): nil while it waits for its sound, and once it's at rest for good. Core
  /// Animation draws each fade between (`RowMarks`).
  static func nextPhase(age: TimeInterval, wash: LabelWash? = nil) -> TimeInterval? {
    guard age >= 0 else { return nil }
    let washEnds = wash?.total ?? washHeld + washFade
    return [washEnds, barEnds].filter { $0 > age }.min().map { $0 - age }
  }
}

/// Which rows' marks show, by key: the washes and the bars, from their start to their end.
struct MarkPhases: Equatable {
  var washing: Set<Int> = []
  var barred: Set<Int> = []

  init() {}

  init(_ arrivals: [Int: PeakList.Arrival], at time: Date) {
    for (key, arrival) in arrivals {
      let age = time.timeIntervalSince(arrival.at)
      guard age >= 0 else { continue }
      if age < (arrival.wash?.total ?? NewMark.washHeld + NewMark.washFade) { washing.insert(key) }
      if age < NewMark.barEnds { barred.insert(key) }
    }
  }
}

/// The side list's columns at a text size: the number, the time, the frequency and the level, each as wide as its
/// widest usual value needs (`typical`: the widest time of day as the Mac writes it with "+ 299 secs", the longest a
/// duration says, "7.300 GHz" (the highest a tinySA reaches) or "915.20 MHz", "−120.5") and at least its name, with
/// even gaps, so the list is one width a text size. A longer value takes
/// from the gap before its column, down to `leastGap`, and only past that widens the column, and the list.
struct SideListColumns: Equatable {
  var scale: CGFloat
  var numbered: Bool
  var hours24: Bool
  var unit: String
  /// The rows' words at medium weight (`SideListLook.rowsMedium`): a little wider.
  var medium = false
  /// The typical widths, and the widths now (as wide at least): the number's, the time's, the frequency's and the
  /// level's.
  var typical: [CGFloat]
  var widths: [CGFloat]

  var gap: CGFloat { 10 * scale }
  /// About 6 points at Medium.
  var leastGap: CGFloat { 5.2 * scale }
  var padding: CGFloat { 10 * scale }
  /// The columns shown: the number's only when it's shown.
  var shown: [Int] { numbered ? [0, 1, 2, 3] : [1, 2, 3] }

  /// The gap before column `i`: the even gap less what the columns on either side have grown into it (the time's to its
  /// right, as it's aligned left, the others' to their left), down to `leastGap`. None before the first column shown.
  func gap(before i: Int) -> CGFloat {
    guard i != shown.first else { return 0 }
    let grown = (i == 1 ? 0 : widths[i] - typical[i]) + (i - 1 == 1 ? widths[1] - typical[1] : 0)
    return max(leastGap, gap - grown)
  }

  /// The rows' width: the columns shown, the gaps between and the sides.
  var width: CGFloat { (shown.map { widths[$0] + gap(before: $0) }.reduce(0, +) + 2 * padding).rounded(.up) }

  /// The same text size, numbers, clock and unit: one can widen the other.
  func sameKind(as other: Self) -> Bool {
    scale == other.scale && numbered == other.numbered && hours24 == other.hours24 && unit == other.unit
      && medium == other.medium
  }

  /// Each column as wide as the wider of the two.
  func widened(to other: Self) -> Self {
    var wider = self
    wider.widths = zip(widths, other.widths).map { max($0, $1) }
    return wider
  }

  /// The rows' font and the column names', as the list draws them. Kept, as every row's redraw asks for them.
  static func rowFont(_ scale: CGFloat, medium: Bool = false) -> NSFont {
    Measures.shared.font("row \(scale) \(medium)") {
      .monospacedDigitSystemFont(ofSize: 14 * scale, weight: medium ? .medium : .regular)
    }
  }
  static func headFont(_ scale: CGFloat) -> NSFont {
    Measures.shared.font("head \(scale)") { .systemFont(ofSize: 12 * scale, weight: .semibold) }
  }

  /// How wide `text` is in the rows' font: kept for each shape of text, its digits all as wide (`rowFont`'s are),
  /// so "12:05:31 PM" is measured once for every time of day of its shape.
  static func rowWidth(_ text: String, scale: CGFloat, medium: Bool = false) -> CGFloat {
    let shape = String(text.map { $0.isNumber ? "0" : $0 })
    return Measures.shared.width("row \(scale) \(medium) " + shape) { Self.text(rowFont(scale, medium: medium), shape) }
  }

  /// The fonts and widths kept, from any thread.
  final class Measures: @unchecked Sendable {
    static let shared = Measures()
    private let lock = NSLock()
    private var fonts: [String: NSFont] = [:]
    private var widths: [String: CGFloat] = [:]

    func font(_ key: String, _ make: () -> NSFont) -> NSFont {
      lock.lock()
      defer { lock.unlock() }
      if let font = fonts[key] { return font }
      let font = make()
      fonts[key] = font
      return font
    }

    func width(_ key: String, _ measure: () -> CGFloat) -> CGFloat {
      lock.lock()
      if let width = widths[key] {
        lock.unlock()
        return width
      }
      lock.unlock()
      let width = measure()
      lock.lock()
      if widths.count >= 8192 { widths = [:] }
      widths[key] = width
      lock.unlock()
      return width
    }
  }

  /// The columns' names as the list's heads show them.
  static func names(unit: String) -> [String] { ["#", "Time", "Frequency", unit] }

  /// `lasted`: how long the rows' signals lasted, where they did ("+ 2 secs"), after their times.
  static func measure(
    scale: CGFloat, numbered: Bool, hours24: Bool, unit: String, medium: Bool = false, numbers: [String],
    lasted: [String], frequencies: [String], levels: [String]
  ) -> Self {
    let head = headFont(scale)
    func widest(_ texts: [String]) -> CGFloat {
      // Digits are all as wide, so a text's shape (its digits as 0s) stands for every text of that shape.
      let shapes = Set(texts.map { String($0.map { $0.isNumber ? "0" : $0 }) })
      return shapes.map { rowWidth($0, scale: scale, medium: medium) }.max() ?? 0
    }
    let names = names(unit: unit)
    let typicalTexts = [
      ["20"], Self.times(hours24: hours24).map { $0 + " + 299 secs" }, ["7.300 GHz", "915.20 MHz"], ["−120.5"],
    ]
    // A head that sorts has room for its arrow, and Time for its clock too.
    let headRoom: [CGFloat] = [0, 30 * scale, 15 * scale, 15 * scale]
    let typical = typicalTexts.indices.map {
      (max(widest(typicalTexts[$0]), text(head, names[$0]) + headRoom[$0]) + 1).rounded(.up)
    }
    // A time and how long it lasted never widen it: it's sized for the longest, "+ 299 secs".
    let values = [numbers, [], frequencies, levels]
    return Self(
      scale: scale, numbered: numbered, hours24: hours24, unit: unit, medium: medium, typical: typical,
      widths: typical.indices.map { max(typical[$0], (widest(values[$0]) + 1).rounded(.up)) })
  }

  /// The widest times of day: 12:59:59 at noon and at midnight, as the Mac writes them, or 23:59:59.
  static func times(hours24: Bool) -> [String] {
    var calendar = Calendar.current
    calendar.timeZone = .current
    let day = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 800_000_000))
    return [0, 12, 23].map { hour in
      PeakHold.clock(day.addingTimeInterval(TimeInterval(hour * 3600 + 59 * 60 + 59)), hours24: hours24)
    } + [hours24 ? "23:59:59" : "12:59:59"]
  }

  private static func text(_ font: NSFont, _ text: String) -> CGFloat {
    NSAttributedString(string: text, attributes: [.font: font]).size().width
  }
}

/// A column's head that sorts the list: its name (Time with a clock), and the sorted one's arrow, up for earliest,
/// lowest or weakest first. Lit while the pointer is over it, darker while pressed. For VoiceOver, a button whose value
/// says how it's sorted.
struct HeadButton: View {
  var name: String
  var clock: Bool
  var scale: CGFloat
  var width: CGFloat
  var alignment: Alignment
  var arrow: String?
  var help: String
  var state: String
  var action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 3 * scale) {
        if clock {
          ListIcon(
            symbol: "clock", points: 10 * scale, weight: .semibold, line: .clock, lineSize: 13 * scale, stroke: 1.25)
        }
        Text(name).lineLimit(1)
        if let arrow {
          ListIcon(
            symbol: arrow, points: 8 * scale, weight: .bold, line: LineIcon.named(arrow) ?? .chevronDown,
            lineSize: 9 * scale)
        }
      }
      .foregroundStyle(arrow == nil ? SideListLook.current.headInk : SideListLook.current.text)
      .padding(.horizontal, 2 * scale)
      .padding(.vertical, 2 * scale)
      .frame(width: width, alignment: alignment)
      .contentShape(Rectangle())
    }
    .buttonStyle(HeadButtonStyle(hovering: hovering, scale: scale))
    .onHover { hovering = $0 }
    .help(help)
    .accessibilityLabel(name)
    .accessibilityValue(state)
  }
}

private struct HeadButtonStyle: ButtonStyle {
  var hovering: Bool
  var scale: CGFloat

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(
        RoundedRectangle(cornerRadius: SideListLook.current.headCorner * scale)
          .fill(SideListLook.current.headFill(configuration.isPressed, hovering)))
  }
}

/// A tooltip where there's one to give, so a cell without one keeps its row's.
private struct Tip: ViewModifier {
  var text: String?
  init(_ text: String?) { self.text = text }

  func body(content: Content) -> some View {
    if let text { content.help(text) } else { content }
  }
}

/// The side list's header controls, Pause, Number of peaks, Peak hold time and Save, as one family: one height and
/// corner, filled while the pointer is over one, more while pressed (or its menu open), everything scaled with the
/// text. Their sizes and fills are the look's (`SideListLook`): no fill at rest in the app's own, capsules with a fill
/// in macOS 26's.
struct HeaderControlStyle: ButtonStyle {
  /// Their height, at Small, and the room either side of their words.
  static var height: CGFloat { SideListLook.current.controlHeight }
  static var padding: CGFloat { SideListLook.current.controlPadding }
  var hovering: Bool
  var scale: CGFloat
  var held = false

  func makeBody(configuration: Configuration) -> some View {
    let look = SideListLook.current
    let shape = RoundedRectangle(cornerRadius: look.controlCorner(scale), style: .continuous)
    return configuration.label
      .foregroundStyle(look.text)
      .frame(height: look.controlHeight * scale)
      .background(shape.fill(look.controlFill(configuration.isPressed || held, hovering)))
      .contentShape(shape)
  }
}

/// A line between two parts of the panel.
struct Hairline: View {
  var body: some View { Rectangle().fill(Color(nsColor: Look.hairline)).frame(height: 1) }
}

/// A row's fill: a rectangle with its top corners and its bottom corners round, or square where the row above or
/// below is filled too.
struct RowFill: Shape {
  var top: CGFloat
  var bottom: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY + top))
    path.addArc(
      center: CGPoint(x: rect.minX + top, y: rect.minY + top), radius: top, startAngle: .degrees(180),
      endAngle: .degrees(270), clockwise: false)
    path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY))
    path.addArc(
      center: CGPoint(x: rect.maxX - top, y: rect.minY + top), radius: top, startAngle: .degrees(270),
      endAngle: .degrees(0), clockwise: false)
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottom))
    path.addArc(
      center: CGPoint(x: rect.maxX - bottom, y: rect.maxY - bottom), radius: bottom, startAngle: .degrees(0),
      endAngle: .degrees(90), clockwise: false)
    path.addLine(to: CGPoint(x: rect.minX + bottom, y: rect.maxY))
    path.addArc(
      center: CGPoint(x: rect.minX + bottom, y: rect.maxY - bottom), radius: bottom, startAngle: .degrees(90),
      endAngle: .degrees(180), clockwise: false)
    path.closeSubpath()
    return path
  }
}

/// The panel behind Settings' list of sections: frosted, as a sidebar is (`Frost`), with a line down the edge toward
/// the rest of the window.
struct SidePanel: View {
  /// The edge its line runs down: the one toward the rest of the window.
  var line = Alignment.leading

  var body: some View {
    ZStack(alignment: line) {
      FrostBehind()
      Rectangle().fill(Color(nsColor: Look.hairline)).frame(width: 1)
    }
  }
}

/// A popup in the side list's header: its choice's name and a chevron, drawn here so they scale with the text (a
/// SwiftUI menu's are AppKit's, which kept one size), and its menu of choices, the chosen one checked, below it.
struct HeaderPopup<Value: Hashable>: View {
  var title: String
  /// What VoiceOver reads: the title in full, also where it's shown short.
  var name: String? = nil
  var scale: CGFloat
  var help: String
  var choices: [(Value, String)]
  var chosen: Value
  var choose: (Value) -> Void
  @State private var hovering = false
  @State private var open = false
  @State private var anchor = MenuAnchor.Box()

  var body: some View {
    Button {
      showMenu()
    } label: {
      HStack(spacing: 3 * scale) {
        Text(title).lineLimit(1)
        ListIcon(
          symbol: "chevron.down", points: 8 * scale, weight: .bold, line: .chevronDown, lineSize: 9 * scale
        )
        .foregroundStyle(SideListLook.current.chevronInk ?? SideListLook.current.text)
      }
      .font(SideListLook.current.controlFont(scale))
      .padding(.horizontal, HeaderControlStyle.padding * scale)
      .fixedSize()
    }
    .buttonStyle(HeaderControlStyle(hovering: hovering, scale: scale, held: open))
    .background(MenuAnchor(box: anchor))
    .onHover { hovering = $0 }
    .help(help)
    .accessibilityLabel(name ?? title)
  }

  private func showMenu() {
    guard let view = anchor.view else { return }
    let target = MenuTarget()
    let menu = NSMenu()
    for (k, (value, name)) in choices.enumerated() {
      let item = NSMenuItem(title: name, action: #selector(MenuTarget.chose(_:)), keyEquivalent: "")
      item.target = target
      item.tag = k
      item.state = value == chosen ? .on : .off
      menu.addItem(item)
    }
    target.chosen = { k in choose(choices[k].0) }
    open = true
    MenuLook.adopt(menu)
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4), in: view)
    open = false
  }
}

/// Where a header popup's menu goes: an AppKit view behind it.
struct MenuAnchor: NSViewRepresentable {
  final class Box {
    weak var view: NSView?
  }
  var box: Box

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    box.view = view
    return view
  }

  func updateNSView(_ view: NSView, context: Context) { box.view = view }
}

/// A header popup's menu items' target.
final class MenuTarget: NSObject {
  var chosen: (Int) -> Void = { _ in }
  @objc func chose(_ item: NSMenuItem) { chosen(item.tag) }
}

/// A header control with its picture alone, as Pause and Play.
struct HeaderButton: View {
  var symbol: String
  var scale: CGFloat
  var help: String
  var action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      ListIcon(
        symbol: symbol, points: 10 * scale, weight: .semibold, line: LineIcon.named(symbol) ?? .pause,
        lineSize: 16 * scale
      )
      .frame(width: SideListLook.current.pauseWidth * scale)
    }
    .buttonStyle(HeaderControlStyle(hovering: hovering, scale: scale))
    .onHover { hovering = $0 }
    .help(help)
  }
}

/// A header control with words and a picture, as Save: dimmed while it can't be used.
struct HeaderLabelButton: View {
  var title: String
  var symbol: String
  var scale: CGFloat
  var help: String
  var action: () -> Void
  @State private var hovering = false
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4 * scale) {
        ListIcon(
          symbol: symbol, points: 11 * scale, weight: .medium, line: LineIcon.named(symbol) ?? .save,
          lineSize: 14 * scale)
        Text(title).font(SideListLook.current.controlFont(scale)).lineLimit(1)
      }
      .padding(.horizontal, HeaderControlStyle.padding * scale)
      .fixedSize()
    }
    .buttonStyle(HeaderControlStyle(hovering: hovering && enabled, scale: scale))
    .opacity(enabled ? 1 : 0.45)
    .onHover { hovering = $0 }
    .help(help)
  }
}
