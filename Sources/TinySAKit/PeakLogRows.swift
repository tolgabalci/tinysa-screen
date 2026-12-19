import Foundation

/// The rows a sweep can change, and the rows by column, kept from sweep to sweep (`PeakLog.RowIndex`): a sweep's work goes
/// over those alone. A sweep went over every row the session had kept, several times, so the list's time at idle grew
/// with the session: 11 % of a core after 28 hours (1.8.0).
extension PeakLog {
  /// What the log keeps of its rows between sweeps. `active`: the places of the rows a sweep can change (open, labelled,
  /// sharing a label, or a label taken away), and maybe some no longer, in order. `byColumn`: each column's rows, by
  /// place, as their columns were when they came or moved there (a row that moved on is still listed where it was, so
  /// what's read from it is checked against the row's column now). Made again from the rows whenever rows are taken out,
  /// or the rows aren't the ones it was made for (`count`, `lastID`).
  struct RowIndex: Sendable {
    var count = -1
    var lastID: Int?
    var active: [Int] = []
    var byColumn: [Int: [Int]] = [:]
    var listed = 0
  }

  /// What a sweep's work goes over, and what it changed (`touched`).
  struct Tracking: Sendable {
    /// The places of the rows the update may have changed: active as it began, made active or added since.
    var touched = Set<Int>()
    var removed = false
    /// The active rows as the update began, to tell whether it changed them.
    var before: [(Int, Entry)] = []
    var count = 0
    var activated = false
  }

  /// Whether a row can change on a sweep without being looked for: open, labelled, another label sharing it, or its
  /// label by hand taken away.
  static func active(_ entry: Entry) -> Bool {
    entry.present || entry.held || !entry.sharedBy.isEmpty || entry.dismissed
  }

  var rowsKnown: Bool { rowIndex.count == entries.count && rowIndex.lastID == entries.last?.id }

  /// The rows' bookkeeping made again from the rows, if it isn't for these.
  mutating func knowRows() {
    guard !rowsKnown else { return }
    var rows = RowIndex()
    rows.count = entries.count
    rows.lastID = entries.last?.id
    rows.active = Self.places(in: entries, where: Self.active)
    entries.withUnsafeBufferPointer { all in
      for k in all.indices { rows.byColumn[all[k].column, default: []].append(k) }
    }
    rows.listed = entries.count
    self.rowIndex = rows
  }

  /// The places of the rows a sweep can change, in order: the bookkeeping's, or every row's, read anew, where it isn't
  /// for these rows.
  var activePlaces: [Int] { rowsKnown ? rowIndex.active : Self.places(in: entries, where: Self.active) }

  /// Rows were taken out: every place after them moved.
  mutating func rowsTakenOut() {
    rowIndex.count = -1
    tracking.removed = true
  }

  /// Row `i` may change now: looked at by the sweeps from here, and counted as changed.
  mutating func activate(_ i: Int) {
    tracking.touched.insert(i)
    if !tracking.before.contains(where: { $0.0 == i }) { tracking.activated = true }
    guard rowsKnown else { return }
    var low = 0
    var high = rowIndex.active.count
    while low < high {
      let mid = (low + high) / 2
      if rowIndex.active[mid] < i { low = mid + 1 } else { high = mid }
    }
    if low == rowIndex.active.count || rowIndex.active[low] != i { rowIndex.active.insert(i, at: low) }
  }

  /// A row added at the end.
  mutating func add(_ entry: Entry) {
    let known = rowsKnown
    entries.append(entry)
    let i = entries.count - 1
    tracking.touched.insert(i)
    guard known else { return }
    rowIndex.count = entries.count
    rowIndex.lastID = entry.id
    rowIndex.active.append(i)
    list(i, at: entry.column)
  }

  /// Row `i` moved to `column`.
  mutating func move(_ i: Int, to column: Int) {
    guard entries[i].column != column else { return }
    entries[i].column = column
    if rowsKnown { list(i, at: column) }
  }

  private mutating func list(_ i: Int, at column: Int) {
    guard rowIndex.byColumn[column]?.last != i else { return }
    rowIndex.byColumn[column, default: []].append(i)
    rowIndex.listed += 1
    // A row moving back and forth is listed again each time: made again once that's more than the rows themselves.
    if rowIndex.listed > 2 * rowIndex.count + 256 { rowIndex.count = -1 }
  }

  /// The places of the rows within `reach` columns of `column`, the active ones alone if `activeOnly`, and `also`, in
  /// order.
  func places(near column: Int, within reach: Int, activeOnly: Bool, also: Set<Int>) -> [Int] {
    var found = also
    if activeOnly {
      entries.withUnsafeBufferPointer { all in
        for k in activePlaces where abs(all[k].column - column) <= reach { found.insert(k) }
      }
    } else if rowsKnown {
      entries.withUnsafeBufferPointer { all in
        for c in (column - reach)...(column + reach) {
          for k in rowIndex.byColumn[c] ?? [] where abs(all[k].column - column) <= reach { found.insert(k) }
        }
      }
    } else {
      found.formUnion(Self.places(in: entries) { abs($0.column - column) <= reach })
    }
    return found.sorted()
  }

  /// The places of the rows at `column`, in no order.
  func places(at column: Int) -> [Int] {
    guard rowsKnown else { return Self.places(in: entries) { $0.column == column } }
    return entries.withUnsafeBufferPointer { all in
      Array(Set((rowIndex.byColumn[column] ?? []).filter { all[$0].column == column }))
    }
  }

  /// What the side list shows for a moment for a row just taken out, as it's made again.
  public static func blankRow(_ id: Int) -> Entry {
    Entry(id: id, number: 0, column: 0, time: .distantPast, frequency: 0, megahertz: "", level: 0, dBm: "", held: false)
  }

  /// Whether `update(with:)` takes in a sweep with `state`: a sweep not taken in before, on a known scale. Every such
  /// update changes the log.
  public func takes(_ state: PeakHold.State?) -> Bool {
    guard let state, state.scale != nil, let sweep = state.sweep else { return false }
    return sweep != lastSweep
  }

  /// The place of the row with id `id`: the rows are in the order of their ids.
  public func place(ofID id: Int) -> Int? {
    entries.withUnsafeBufferPointer { all in
      var low = 0
      var high = all.count
      while low < high {
        let mid = (low + high) / 2
        if all[mid].id < id { low = mid + 1 } else { high = mid }
      }
      return low < all.count && all[low].id == id ? low : nil
    }
  }

  /// An update begins: its rows' bookkeeping made, and what they are noted, to tell what it changed.
  mutating func beginTracking(compare: Bool) {
    knowRows()
    tracking = Tracking()
    tracking.touched = Set(rowIndex.active)
    tracking.count = entries.count
    if compare { tracking.before = rowIndex.active.map { ($0, entries[$0]) } }
  }

  /// Whether the update changed the rows, as far as `beginTracking(compare: true)` noted them.
  func trackedChange() -> Bool {
    if tracking.removed || tracking.activated || entries.count != tracking.count { return true }
    return tracking.before.contains { entries[$0.0] != $0.1 }
  }

  /// An update ends: rows no longer active let go, and the places of the rows it may have changed given (`touched`).
  mutating func endTracking() {
    if rowsKnown {
      rowIndex.active = entries.withUnsafeBufferPointer { all in rowIndex.active.filter { Self.active(all[$0]) } }
    }
    touched = tracking.removed ? nil : tracking.touched.filter { $0 < entries.count }.sorted()
    tracking = Tracking()
    #if DEBUG
      if Self.checkRows { checkRowsKept() }
    #endif
  }

  #if DEBUG
    /// Whether every update checks its bookkeeping against every row: in tests, but for benchmarks.
    nonisolated(unsafe) public static var checkRows = NSClassFromString("XCTestCase") != nil

    /// Every row that can change on a sweep among the active ones, and every row listed at its column.
    func checkRowsKept() {
      guard rowsKnown else { return }
      for k in entries.indices {
        if Self.active(entries[k]), !rowIndex.active.contains(k) {
          preconditionFailure("PeakLog: row \(entries[k].id) can change but isn't active")
        }
        if !(rowIndex.byColumn[entries[k].column] ?? []).contains(k) {
          preconditionFailure("PeakLog: row \(entries[k].id) isn't listed at its column \(entries[k].column)")
        }
      }
    }
  #endif
}
