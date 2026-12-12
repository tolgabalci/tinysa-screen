import Foundation

/// A peak hold's moments in order, for as long as a recording runs. A state is the hold's whole line (a row and a time
/// for every column of the graph, 18 KB on a tinySA Ultra's screen), and with a period the hold has a new one nearly
/// every sweep: a megabyte a minute. So the states older than a moment (`file(before:)`), or than `seconds` behind the
/// latest, go to a file (`SpillFile`) and are read back when they're asked for. The state held at that moment stays in
/// memory, and the latest always does, to compare the next with.
struct MomentList: Sendable {
  private(set) var all: [PeakMoment] = []
  /// Seconds of states kept in memory behind the latest: nil for all of them, unless `file(before:)` says.
  var seconds: TimeInterval?
  /// Those before this one are in the file (or have no state to put there).
  private var filed = 0
  /// Where the older states go: made when first needed, let go with the last state in it.
  private var file: SpillFile?
  /// How many of its moments it put there.
  private var inFile = 0

  init(seconds: TimeInterval? = nil) {
    self.seconds = seconds
  }

  var count: Int { all.count }
  var last: PeakMoment? { all.last }

  /// Bytes its states take in memory (not those in the file), about.
  var memory: Int { all[min(filed, all.count)...].reduce(0) { $0 + $1.size } }

  mutating func append(_ moment: PeakMoment) {
    all.append(moment)
    if let seconds { file(before: moment.time.addingTimeInterval(-seconds)) }
  }

  /// The latest moment's state again, the same but for when its levels were last reached (`State.lastReached`,
  /// which `==` leaves out): kept in its place, at its time, so a hold begun from it later holds each level as long
  /// as this one did. The latest is always in memory.
  mutating func refreshLast(_ state: PeakHold.State) {
    guard let last = all.last, !last.onDisk, let held = last.state, held.lastReached != state.lastReached else {
      return
    }
    all[all.count - 1] = PeakMoment(time: last.time, state: state, hidden: last.hidden)
  }

  /// The states no longer held at `moment` (each one's next had come by then) go to the file.
  mutating func file(before moment: Date) {
    while filed + 1 < all.count, all[filed + 1].time <= moment {
      if all[filed].size > 0 {
        if file == nil { file = SpillFile() }
        if let file {
          all[filed] = all[filed].spilled(to: file)
          if all[filed].onDisk { inFile += 1 }
        }
      }
      filed += 1
    }
  }

  /// Lets go of its first `count` moments (not of its last one).
  mutating func removeFirst(_ count: Int) {
    let count = min(count, all.count - 1)
    guard count > 0 else { return }
    inFile = max(0, inFile - all[..<count].filter(\.onDisk).count)
    all.removeFirst(count)
    filed = max(0, filed - count)
    if inFile == 0 { file = nil }  // none in the file now: a new one when needed
  }
}

extension PeakHold.State {
  /// The state as bytes, for a file: every number as it is (a time's very bits), so the state read back equals this
  /// one.
  var packed: Data {
    var out = Packer()
    // The format: 2 has each peak's by-hand flag, 3 the threshold's row after the unit, 4 when each level was last
    // reached after that.
    out.byte(4)
    for value in [graph.left, graph.right, graph.top, graph.bottom] { out.int(value) }
    out.count(graph.gridRows.count)
    graph.gridRows.forEach { out.int($0) }
    // The rows: two bytes each where they fit (a screen's rows do), or each whole.
    let small = rows.allSatisfy { $0.map { $0 > Int(Int16.min) && $0 <= Int(Int16.max) } ?? true }
    out.count(rows.count)
    out.byte(small ? 2 : 8)
    for row in rows {
      if small {
        out.fixed(row.map(Int16.init) ?? Int16.min)
      } else {
        out.byte(row == nil ? 0 : 1)
        out.int(row ?? 0)
      }
    }
    out.count(times.count)
    times.forEach { out.date($0) }
    out.byte(scale == nil ? 0 : 1)
    if let scale {
      out.double(scale.level0)
      out.double(scale.perRow)
      out.fixed(scale.start)
      out.fixed(scale.stop)
    }
    out.count(peaks.count)
    for peak in peaks {
      for value in [peak.number, peak.column, peak.row] { out.int(value) }
      out.byte(peak.frequency == nil ? 0 : 1)
      out.fixed(peak.frequency ?? 0)
      out.byte(peak.level == nil ? 0 : 1)
      out.double(peak.level ?? 0)
      out.date(peak.time)
      out.byte(peak.byHand ? 1 : 0)
    }
    out.double(since.timeIntervalSinceReferenceDate)
    out.byte(window == nil ? 0 : 1)
    out.double(window ?? 0)
    out.int(quietSpot.x)
    out.int(quietSpot.y)
    // The level unit, when known: its name's bytes (none for dBm or not known).
    let unitBytes = Array((unit ?? "").utf8)
    out.count(unitBytes.count)
    unitBytes.forEach { out.byte($0) }
    out.byte(threshold == nil ? 0 : 1)
    out.int(threshold ?? 0)
    out.count(lastReached.count)
    lastReached.forEach { out.fixed($0) }
    return Data(out.bytes)
  }

  /// A state from its bytes (`packed`): nil when they aren't one's.
  init?(packed data: Data) {
    var bytes = Unpacker(data)
    guard let format = bytes.byte(), (1...4).contains(format), let left = bytes.int(), let right = bytes.int(),
      let top = bytes.int(),
      let bottom = bytes.int(), let lines = bytes.count()
    else { return nil }
    var gridRows: [Int] = []
    gridRows.reserveCapacity(lines)
    for _ in 0..<lines {
      guard let row = bytes.int() else { return nil }
      gridRows.append(row)
    }
    guard let columns = bytes.count(), let width = bytes.byte(), width == 2 || width == 8 else { return nil }
    var rows: [Int?] = []
    rows.reserveCapacity(columns)
    for _ in 0..<columns {
      if width == 2 {
        guard let row = bytes.fixed(Int16.self) else { return nil }
        rows.append(row == Int16.min ? nil : Int(row))
      } else {
        guard let there = bytes.byte(), let row = bytes.int() else { return nil }
        rows.append(there == 1 ? row : nil)
      }
    }
    guard let timed = bytes.count() else { return nil }
    var times: [Date?] = []
    times.reserveCapacity(timed)
    for _ in 0..<timed {
      guard let time = bytes.date() else { return nil }
      times.append(time)
    }
    guard let scaled = bytes.byte() else { return nil }
    var scale: GraphScale?
    if scaled == 1 {
      guard let level0 = bytes.double(), let perRow = bytes.double(), let start = bytes.fixed(Int64.self),
        let stop = bytes.fixed(Int64.self)
      else { return nil }
      scale = GraphScale(level0: level0, perRow: perRow, start: start, stop: stop)
    }
    guard let found = bytes.count() else { return nil }
    var peaks: [PeakHold.Peak] = []
    peaks.reserveCapacity(found)
    for _ in 0..<found {
      guard let number = bytes.int(), let column = bytes.int(), let row = bytes.int(), let tuned = bytes.byte(),
        let frequency = bytes.fixed(Int64.self), let levelled = bytes.byte(), let level = bytes.double(),
        let time = bytes.date()
      else { return nil }
      var byHand = false
      if format >= 2 {
        guard let flag = bytes.byte() else { return nil }
        byHand = flag == 1
      }
      peaks.append(
        PeakHold.Peak(
          number: number, column: column, row: row, frequency: tuned == 1 ? frequency : nil,
          level: levelled == 1 ? level : nil, time: time, byHand: byHand))
    }
    guard let since = bytes.double(), let windowed = bytes.byte(), let window = bytes.double(), let x = bytes.int(),
      let y = bytes.int(), let unitCount = bytes.count()
    else { return nil }
    var unitBytes: [UInt8] = []
    for _ in 0..<unitCount {
      guard let byte = bytes.byte() else { return nil }
      unitBytes.append(byte)
    }
    var threshold: Int?
    if format >= 3 {
      guard let known = bytes.byte(), let row = bytes.int() else { return nil }
      threshold = known == 1 ? row : nil
    }
    var lastReached: [Int32] = []
    if format >= 4 {
      guard let reached = bytes.count() else { return nil }
      lastReached.reserveCapacity(reached)
      for _ in 0..<reached {
        guard let second = bytes.fixed(Int32.self) else { return nil }
        lastReached.append(second)
      }
    }
    guard bytes.atEnd else { return nil }
    self.init(
      graph: Graph(left: left, right: right, top: top, bottom: bottom, gridRows: gridRows), rows: rows, times: times,
      scale: scale, peaks: peaks, since: Date(timeIntervalSinceReferenceDate: since),
      window: windowed == 1 ? window : nil, quietSpot: (x, y),
      unit: unitBytes.isEmpty ? nil : String(decoding: unitBytes, as: UTF8.self))
    self.threshold = threshold
    self.lastReached = lastReached
  }

  /// Bytes it takes in memory, about: its line's rows and times, and its peaks.
  var size: Int {
    MemoryLayout<Int?>.stride * rows.count + MemoryLayout<Date?>.stride * times.count
      + MemoryLayout<Int32>.stride * lastReached.count
      + MemoryLayout<PeakHold.Peak>.stride * peaks.count + MemoryLayout<Int>.stride * graph.gridRows.count + 256
  }
}

/// Numbers into bytes, each as it is in memory (the low byte first).
private struct Packer {
  var bytes: [UInt8] = []

  mutating func byte(_ value: UInt8) { bytes.append(value) }
  mutating func fixed<T: FixedWidthInteger>(_ value: T) {
    withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
  }
  mutating func int(_ value: Int) { fixed(Int64(value)) }
  mutating func count(_ value: Int) { fixed(UInt32(value)) }
  mutating func double(_ value: Double) { fixed(value.bitPattern) }
  /// A time, or none: a byte saying which, then its bits.
  mutating func date(_ value: Date?) {
    byte(value == nil ? 0 : 1)
    double(value?.timeIntervalSinceReferenceDate ?? 0)
  }
}

/// The numbers back from their bytes, in the order they went in: nil past the end.
private struct Unpacker {
  private let bytes: [UInt8]
  private var at = 0

  init(_ data: Data) { bytes = [UInt8](data) }

  var atEnd: Bool { at == bytes.count }

  mutating func byte() -> UInt8? {
    guard at < bytes.count else { return nil }
    defer { at += 1 }
    return bytes[at]
  }

  mutating func fixed<T: FixedWidthInteger>(_ type: T.Type = T.self) -> T? {
    let size = MemoryLayout<T>.size
    guard bytes.count - at >= size else { return nil }
    defer { at += size }
    return bytes.withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: T.self)) }
  }

  mutating func int() -> Int? { fixed(Int64.self).flatMap(Int.init(exactly:)) }
  /// How many follow: never more than the bytes left could hold.
  mutating func count() -> Int? { fixed(UInt32.self).map(Int.init).flatMap { $0 <= bytes.count - at ? $0 : nil } }
  mutating func double() -> Double? { fixed(UInt64.self).map(Double.init(bitPattern:)) }
  /// A time or none (`Packer.date`): nil only past the end.
  mutating func date() -> Date?? {
    guard let there = byte(), let seconds = double() else { return nil }
    return .some(there == 1 ? Date(timeIntervalSinceReferenceDate: seconds) : nil)
  }
}
