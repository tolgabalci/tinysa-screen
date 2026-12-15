import Foundation

/// A new label's wash: its box's background in a colour (the theme's) that holds, then eases out to the label's black,
/// as a new row of the window's side list does. Played faster than it happened (a GIF, the window's replay), it's timed
/// by what's seen, and shorter the faster it plays (`onScreen`).
public struct LabelWash: Hashable, Sendable {
  /// How long it holds at its fullest, then how long it fades, in seconds of playing.
  public var held: TimeInterval
  public var fade: TimeInterval
  /// How strong the colour is over the label's black at its fullest, from 0 to 1.
  public var strength: Double
  public var color: PeakLook.Color
  /// A wash that follows a sound's loudness instead of holding and fading: how much shows, from 1 to 0, every `step`
  /// seconds (`following`). Nil for the hold and the fade.
  public var curve: [Double]?
  public var step: TimeInterval = 0.02

  public init(held: TimeInterval, fade: TimeInterval, strength: Double, color: PeakLook.Color) {
    self.held = held
    self.fade = fade
    self.strength = strength
    self.color = color
  }

  /// This wash's colour and strength, following `curve` sampled every `step` seconds instead: a sonar ping's wash,
  /// fullest on its strike and gone as it ends.
  public func following(_ curve: [Double], step: TimeInterval) -> LabelWash {
    var wash = self
    wash.curve = curve
    wash.step = step
    wash.held = 0
    wash.fade = Double(curve.count) * step
    return wash
  }

  public var total: TimeInterval { held + fade }

  /// How long a new label's wash is seen, in seconds of watching, played `speed` times faster than it happened: 4 at
  /// the speed it happened, less the faster it plays, smoothly, down to 2 at 20× and after.
  public static func onScreen(speed: Double) -> TimeInterval {
    min(4, max(2, 4 - 2 * log(max(speed, 1)) / log(20)))
  }

  /// This wash played `speed` times faster than it happened: held and faded over `onScreen(speed:)`'s share of what
  /// they are at the speed it happened, in seconds of watching.
  public func at(speed: Double) -> LabelWash {
    let share = Self.onScreen(speed: speed) / Self.onScreen(speed: 1)
    return LabelWash(held: held * share, fade: fade * share, strength: strength, color: color)
  }

  /// How much of it shows `age` seconds after the label came: 1 while it holds, then down to 0, slow at both ends;
  /// 0 before and after.
  public func amount(at age: TimeInterval) -> Double {
    guard age >= 0, age < total else { return 0 }
    if let curve, !curve.isEmpty {
      let x = age / step
      let k = min(Int(x), curve.count - 1)
      let next = k + 1 < curve.count ? curve[k + 1] : 0
      return min(max(curve[k] + (next - curve[k]) * (x - Double(k)), 0), 1)
    }
    if age < held { return 1 }
    let x = min(max((age - held) / max(fade, 0.001), 0), 1)
    return (1 + cos(.pi * x)) / 2
  }

  /// How many steps a GIF draws it in: each brings its own colours (the background, and the words' soft edges on
  /// it), and a GIF holds 256. At 16 a busy screen's last steps found none left and drew black.
  public static let steps = 8

  /// `amount(at:)` in `steps`, as a GIF draws it.
  public func level(at age: TimeInterval) -> Double {
    (amount(at: age) * Double(Self.steps)).rounded() / Double(Self.steps)
  }
}

/// Which labels are new, for their wash, and each wash followed on its own label. A label is followed from one picture
/// to the next by its number where it stayed put, else by its row's time (`PeakLog.timed`), else by its place, so a
/// wash stays on its label as numbers pass from label to label (the lowest free number to a new one). A label is new
/// when it's none of the last picture's, unless it left a moment ago (`back`), even one whose signal had a label
/// before. A label added by hand never is, nor one
/// with no time yet.
///
/// The wash was kept by the label's number, and the time of a row shown in the hour before took its label as old: on a
/// reader's channels, five labels always on the screen, a new label's wash passed to an older label within a picture or
/// two, and a signal whose label came back on its row went unwashed (1.8.0).
public struct NewLabels: Sendable {
  /// How long a label may be gone and come back as itself, its wash going on: two sweeps, so a sweep without it is
  /// always covered, however slow the sweeps (`sweepTime`), and never less than `leastBack`. One gone longer is seen
  /// to go, its leave sound playing, and is new when it comes back.
  public var back: TimeInterval { max(Self.leastBack, 2 * (sweepTime ?? 0)) }
  /// The least `back`: at the sweeps of half a second or so most spans take, a sweep without it and some.
  public static let leastBack: TimeInterval = 1.5
  /// A sweep's length now, from the pictures' own sweeps (`noteSweep`): the middle of the latest few, nil before two.
  public var sweepTime: TimeInterval? {
    guard !sweepLengths.isEmpty else { return nil }
    return sweepLengths.sorted()[sweepLengths.count / 2]
  }
  private var lastSweep: Date?
  private var sweepLengths: [TimeInterval] = []

  /// A picture's sweep (`PeakHold.State.sweep`), when the analyzer drew it: in the window's time, or a replay's or a
  /// GIF's recording's, as `now` is.
  public mutating func noteSweep(_ sweep: Date?) {
    guard let sweep, sweep != lastSweep else { return }
    if let lastSweep {
      let length = sweep.timeIntervalSince(lastSweep)
      if length > 0, length < 60 {
        sweepLengths.append(length)
        if sweepLengths.count > 7 { sweepLengths.removeFirst() }
      }
    }
    lastSweep = sweep
  }
  /// The last picture's labels.
  private var last: [Seen] = []
  /// The labels that left in the last `back` seconds: when each left, and when its wash began.
  private var left: [(label: Seen, at: Date)] = []
  /// When the hold the labels are on began (`PeakHold.State.since`): another start (Clear Peaks, another span) takes
  /// its labels away, none of them gone of itself.
  private var since: Date?
  /// The next label's own number, which it keeps as long as it's followed (`Label.id`).
  private var nextID = 1

  private struct Seen: Sendable {
    var id: Int
    var number: Int
    var column: Int
    var time: Date?
    /// When its wash began, in the caller's clock, and how long it lasts; nil for none, or none yet.
    var wash: Double?
    var lasting: TimeInterval?
    var byHand = false
    /// New, its wash waiting for its sound (`waits`, `startWash`).
    var waiting = false
  }

  /// A label that left the graph: its own number, where it was, its row's time, and when it left.
  public struct Gone: Equatable, Sendable {
    public var id: Int
    public var column: Int
    public var time: Date?
    public var at: Date

    public init(id: Int, column: Int, time: Date?, at: Date) {
      self.id = id
      self.column = column
      self.time = time
      self.at = at
    }
  }

  /// What a picture brought: its labels new, by number and in order by their own numbers (`ids`), when each label
  /// washing began by number, the labels gone for good by now, and every label's own number by its number.
  public struct Picture: Equatable, Sendable {
    public var new: Set<Int> = []
    public var newIDs: [Int] = []
    public var washes: [Int: Double] = [:]
    public var goneLabels: [Gone] = []
    /// The labels that left the graph with this picture, gone for good unless back within `back`.
    public var leftLabels: [Gone] = []
    public var ids: [Int: Int] = [:]
    /// How many went for good.
    public var gone: Int { goneLabels.count }
  }

  public init() {}

  /// When the next label that left will be gone for good, unless it comes back first (`gone`); nil while none is
  /// away.
  public var leaving: Date? { left.map { $0.at.addingTimeInterval(back) }.min() }

  /// The labels that went away for good by `now`: gone `back` seconds or longer, not come back. Labels added by hand
  /// aren't counted.
  public mutating func goneLabels(now: Date) -> [Gone] {
    let back = back
    let going = left.filter { now.timeIntervalSince($0.at) >= back }
    left = left.filter { now.timeIntervalSince($0.at) < back }
    return going.filter { !$0.label.byHand }.map {
      Gone(id: $0.label.id, column: $0.label.column, time: $0.label.time, at: $0.at)
    }
  }

  /// How many labels went away for good by `now` (`goneLabels`).
  public mutating func gone(now: Date) -> Int { goneLabels(now: now).count }

  /// Whether the label `id` is on the last picture.
  public func onGraph(_ id: Int) -> Bool { last.contains { $0.id == id } }

  /// Whether the label `id` still shows, or is away for less than `back`.
  public func shows(_ id: Int) -> Bool { last.contains { $0.id == id } || left.contains { $0.label.id == id } }

  /// Whether a label that went shows again: one of the last picture's on its row's time or where it was. `nearby` as
  /// in `next`.
  public func showsAgain(_ gone: Gone, nearby: Int) -> Bool {
    last.contains { label in
      (gone.time != nil && label.time == gone.time && abs(label.column - gone.column) <= 4 * nearby)
        || abs(label.column - gone.column) <= nearby
    }
  }

  /// Label `id`'s wash begins at `clock` (the caller's), lasting `lasting`: a label new with `waits` begins none until
  /// its sound does. Whether it shows.
  @discardableResult
  public mutating func startWash(_ id: Int, clock: Double, lasting: TimeInterval) -> Bool {
    guard let k = last.firstIndex(where: { $0.id == id }) else { return false }
    last[k].wash = clock
    last[k].lasting = lasting
    last[k].waiting = false
    return true
  }

  /// The numbers of the last picture's labels new and waiting for their sounds, drawn dim till then.
  public var waitingNumbers: Set<Int> { Set(last.filter(\.waiting).map(\.number)) }

  /// Label `id`'s own number's label, waiting for its sound: whether it is.
  public func waiting(_ id: Int) -> Bool { last.contains { $0.id == id && $0.waiting } }

  /// The labels of the last picture waiting for their sounds, by their own numbers.
  public var waitingIDs: [Int] { last.filter(\.waiting).map(\.id) }

  /// When each label of the last picture washing at `clock` began, by its number.
  public func washes(at clock: Double, lasting: TimeInterval = 0) -> [Int: Double] {
    var washes: [Int: Double] = [:]
    for label in last {
      if let w = label.wash, clock - w < (label.lasting ?? lasting) { washes[label.number] = w }
    }
    return washes
  }

  /// None shown, none away: what shows next is all new, and nothing went (the hold off or hidden, a replay's end).
  public mutating func reset() {
    last = []
    left = []
    since = nil
  }

  /// `peaks`' labels new since the last picture, and when the wash of each label washing now began, by its number, on
  /// `clock` (the caller's own: Core Animation's, a GIF's playing), a wash done once it's `lasting` old (or its own
  /// length, `startWash`). `continuing` false: none new, what shows taken as seen (a replay's first picture, a GIF's).
  /// `nearby`: how many columns a label moves and stays itself (`PeakLog.nearby`). `now`: when the picture is, for
  /// `back`. `since`: when the hold began (`PeakHold.State.since`). `waits`: a new label's wash waits for its sound
  /// (`startWash`). `sweep`: the picture's (`noteSweep`). The labels gone for good by now come with it
  /// (`goneLabels(now:)`).
  public mutating func next(
    _ peaks: [PeakHold.Peak], nearby: Int, continuing: Bool = true, now: Date = Date(), clock: Double = 0,
    lasting: TimeInterval = 0, since start: Date? = nil, waits: Bool = false, sweep: Date? = nil
  ) -> Picture {
    noteSweep(sweep)
    var picture = Picture()
    if let start, start != since {
      if since != nil {
        last = []
        left = []
      }
      since = start
    } else {
      picture.goneLabels = goneLabels(now: now)
    }
    // A row's time is every signal's first seen in that sweep: a label is followed by it only so far.
    let far = 4 * nearby
    var from: [Int?] = Array(repeating: nil, count: peaks.count)  // each label's in the last picture
    var taken = Set<Int>()
    // The nearest, of two as near the one of its number.
    func closer(_ a: Seen, than b: Seen, to peak: PeakHold.Peak) -> Bool {
      (abs(a.column - peak.column), a.number == peak.number ? 0 : 1)
        < (abs(b.column - peak.column), b.number == peak.number ? 0 : 1)
    }
    func match(_ fits: (PeakHold.Peak, Seen) -> Bool) {
      for k in peaks.indices where from[k] == nil {
        let best = last.indices.filter { !taken.contains($0) && fits(peaks[k], last[$0]) }
          .min { closer(last[$0], than: last[$1], to: peaks[k]) }
        if let best {
          from[k] = best
          taken.insert(best)
        }
      }
    }
    // Its row's time first: two labels a few columns apart can trade numbers.
    match { $0.time != nil && $0.time == $1.time && $0.number == $1.number && abs($0.column - $1.column) <= nearby }
    // The hold kept its number, its top moved a few columns: itself, before another of the same sweep's time takes it.
    // An RFID sweep gives many tops one time, and a neighbour took the label, which left as a copy that its own peak's
    // label had to jump clear of and came back to as the copy faded (1.8.0: most out and back with a 10 s hold).
    match { $0.number == $1.number && abs($0.column - $1.column) <= nearby }
    match { $0.time != nil && $0.time == $1.time && abs($0.column - $1.column) <= far }  // moved, renumbered
    match { abs($0.column - $1.column) <= nearby }  // its readouts changed, renumbered or not
    for i in last.indices where !taken.contains(i) {
      left.append((last[i], now))
      if !last[i].byHand { picture.leftLabels.append(Gone(id: last[i].id, column: last[i].column, time: last[i].time, at: now)) }
    }
    var seen: [Seen] = []
    for (k, peak) in peaks.enumerated() {
      var label = Seen(id: 0, number: peak.number, column: peak.column, time: peak.time, byHand: peak.byHand)
      if let i = from[k] {
        (label.id, label.wash, label.lasting, label.waiting) = (last[i].id, last[i].wash, last[i].lasting, last[i].waiting)
      } else if let time = peak.time,
        let gone = left.firstIndex(where: { $0.label.time == time && abs($0.label.column - peak.column) <= far })
      {
        // Back after a moment: itself.
        let was = left[gone].label
        (label.id, label.wash, label.lasting, label.waiting) = (was.id, was.wash, was.lasting, was.waiting)
        left.remove(at: gone)
      } else {
        label.id = nextID
        nextID += 1
        if continuing, !peak.byHand, peak.time != nil {
          picture.new.insert(peak.number)
          picture.newIDs.append(label.id)
          label.wash = waits ? nil : clock
          label.waiting = waits
        }
      }
      if !continuing || peak.byHand { (label.wash, label.lasting, label.waiting) = (nil, nil, false) }
      if let w = label.wash, clock - w >= (label.lasting ?? lasting), !picture.new.contains(peak.number) {
        (label.wash, label.lasting) = (nil, nil)
      }
      seen.append(label)
      picture.ids[peak.number] = label.id
    }
    if !continuing {
      left = []
      picture.goneLabels = []
      picture.leftLabels = []
    }
    last = seen
    for label in seen { if let w = label.wash { picture.washes[label.number] = w } }
    return picture
  }

  /// The numbers of `peaks`' labels new since the last picture (`next`).
  public mutating func new(in peaks: [PeakHold.Peak], nearby: Int, continuing: Bool = true, now: Date = Date())
    -> Set<Int>
  {
    next(peaks, nearby: nearby, continuing: continuing, now: now).new
  }
}

extension PeakHold {
  /// The held line's piece under a peak at index `i` of `rows` (the line as drawn, `State.lineRows`): the whole peak,
  /// from the valley on its left over its top to the valley on its right. From the peak's column up to the line's top
  /// (a column or two off it at most), across a flat top, then down each side as long as the line falls, over a
  /// level stretch where it falls again after it; a vertical edge is one step. A label leaving keeps it, so it never
  /// points at a line that's gone.
  ///
  /// It stopped wherever the line didn't fall, so at a flat top or a peak's column short of its top it kept the
  /// rising side alone, a broken stroke (1.8.0).
  /// `peak`'s piece (`linePiece(_:around:)`) while the line still holds its top: nil once the line under it has let go
  /// of it, a column at a time as each column's level is let go, though its label still shows. A label keeps the
  /// piece it last had then. A signal's tips joined as one peak (`together`), at their middle, run from the valley
  /// left of the first tip over each to the valley right of the last: with `scale`, the first and last tops at the
  /// peak's megahertz where the line reads its decibels, as they were joined. A peak alone has those in its own piece.
  ///
  /// It started from the peak's column alone, a few columns at most from a top, so a joined peak between tips more
  /// than that apart, in the dip between them, kept one side of a tip. Strong tops in the graph's top two divisions
  /// joined that way once they were no longer taken for the tinySA's text (1.8.0).
  public static func linePiece(
    _ rows: [Int?], under peak: PeakHold.Peak, in graph: Graph, scale: GraphScale? = nil
  ) -> ClosedRange<Int>? {
    func holding(_ piece: ClosedRange<Int>?) -> ClosedRange<Int>? {
      guard let piece, let top = piece.compactMap({ rows[$0] }).min(), top <= peak.row + 2 else { return nil }
      return piece
    }
    let i = peak.column - graph.left
    let own = holding(linePiece(rows, around: i))
    guard let scale, scale.perRow != 0, rows.indices.contains(i) else { return own }
    func megahertz(_ k: Int) -> Int {
      Int((Double(scale.frequency(column: graph.left + k, of: graph)) / 1e6).rounded())
    }
    func decibels(_ row: Int) -> Int { Int(scale.level(atRow: Double(row)).rounded()) }
    let (mhz, db) = (megahertz(i), decibels(peak.row))
    var (first, last) = (i, i)
    while first - 1 >= 0, megahertz(first - 1) == mhz { first -= 1 }
    while last + 1 < rows.count, megahertz(last + 1) == mhz { last += 1 }
    // Tops only, as `together` joins peaks: no higher column beside it (a slope at that level isn't a tip).
    func row(_ k: Int) -> Int { rows.indices.contains(k) ? rows[k] ?? .max : .max }
    let tips = (first...last).filter { k in
      rows[k].map { decibels($0) == db && $0 <= row(k - 1) && $0 <= row(k + 1) } ?? false
    }
    let pieces = ([own] + [tips.first, tips.last].map { $0.flatMap { holding(linePiece(rows, around: $0)) } })
      .compactMap { $0 }
    guard let low = pieces.map(\.lowerBound).min(), let high = pieces.map(\.upperBound).max() else { return nil }
    return low...high
  }

  /// The held line's rows a label leaving keeps of its peak (`linePiece(_:under:in:)`), from `start` (an index of
  /// `State.lineRows`).
  public struct LineKept: Equatable, Sendable {
    public var start: Int
    public var rows: [Int?]
    /// The line's rows just beyond each valley, nearest first (`beside` of them), drawn only to join it to a peak beside
    /// it (`line(_:keeping:)`).
    public var left: [Int?] = []
    public var right: [Int?] = []

    public init(start: Int, rows: [Int?], left: [Int?] = [], right: [Int?] = []) {
      self.start = start
      self.rows = rows
      self.left = left
      self.right = right
    }

    /// How many columns beyond a valley a piece keeps: a gap of up to one fewer is joined, the last telling whether a
    /// peak stands there.
    public static let beside = 4
  }

  public static func kept(_ rows: [Int?], under peak: PeakHold.Peak, in graph: Graph, scale: GraphScale? = nil)
    -> LineKept?
  {
    linePiece(rows, under: peak, in: graph, scale: scale).map { piece in
      func row(_ i: Int) -> Int? { rows.indices.contains(i) ? rows[i] : nil }
      return LineKept(
        start: piece.lowerBound, rows: Array(rows[piece]),
        left: (1...LineKept.beside).map { row(piece.lowerBound - $0) },
        right: (1...LineKept.beside).map { row(piece.upperBound + $0) })
    }
  }

  /// What a label leaving draws of its peak over the line drawn now (`current`): the part of the kept line standing
  /// above it, from where it leaves the current line, over the top, to where it joins it again, each column the higher
  /// of the two between. Its ends are on the current line, so it grows out of the line as it is and never hangs in
  /// the air, however the line has changed since, its old valleys above the line now included. Points as (index of
  /// `current`, row), in runs where the line is drawn; none where the kept line stands nowhere above it.
  public static func standing(_ kept: LineKept, over current: [Int?]) -> [[(i: Int, row: Int)]] {
    func now(_ i: Int) -> Int? { current.indices.contains(i) ? current[i] : nil }
    let above = kept.rows.indices.filter { k in
      guard let old = kept.rows[k] else { return false }
      return now(kept.start + k).map { old < $0 } ?? true
    }
    guard let first = above.first, let last = above.last else { return [] }
    var runs: [[(i: Int, row: Int)]] = [[]]
    func add(_ i: Int, _ row: Int?) {
      guard let row else {
        if !(runs.last?.isEmpty ?? true) { runs.append([]) }
        return
      }
      runs[runs.count - 1].append((i, row))
    }
    // Out of the current line, the column before it rises above it; at the graph's edge, straight up from it there.
    let before = kept.start + first - 1
    if current.indices.contains(before) { add(before, now(before)) } else { add(before + 1, now(before + 1)) }
    for k in first...last {
      let i = kept.start + k
      switch (kept.rows[k], now(i)) {
      case let (old?, line?): add(i, min(old, line))
      case let (old, line): add(i, old ?? line)
      }
    }
    // Into it again, the column after; at the graph's edge, straight down to it there.
    let after = kept.start + last + 1
    if current.indices.contains(after) { add(after, now(after)) } else { add(after - 1, now(after - 1)) }
    return runs.filter { !$0.isEmpty }
  }

  /// The held line as drawn (`rows`, from `State.lineRows`) with the peaks of the labels leaving kept in it (`kept`):
  /// over each kept peak's span, each column the higher of the line now and the peak as it was. The peak stays whole,
  /// part of the one line, at its full strength, until its label has gone, and then leaves the line at once, as a hold
  /// running out does. Only the drawing keeps it: the hold, the side list and what programs read have let it go. No
  /// column the line leaves out now is drawn for it.
  ///
  /// Between a kept peak and a peak beside it, kept too or still held, a gap of up to three columns that neither
  /// piece has (a ripple between their valleys) is drawn where the line was, if it stood above the line now: the
  /// line runs from one peak to the next as it did. Only rows the line drew before, and nothing beside a peak alone.
  ///
  /// A label leaving drew its peak as a stroke of its own that faded with it, a line apart from the held line (1.8.0).
  /// Two kept side by side, valley to valley, left the ripple between them to the line now, which dived to the noise
  /// there and back, a V the analyzer's own traces never had (1.8.0).
  public static func line(_ rows: [Int?], keeping kept: [LineKept]) -> [Int?] {
    guard !kept.isEmpty else { return rows }
    var drawn = rows
    for piece in kept {
      for (k, old) in piece.rows.enumerated() {
        let i = piece.start + k
        guard let old, drawn.indices.contains(i), let now = drawn[i] else { continue }
        drawn[i] = min(now, old)
      }
    }
    // Each kept peak's gap to a peak beside it, filled where the line was. A column ends it where the line drawn
    // stands at or above where it was (the other peak); one where the line was no higher than now, a few rows of noise
    // apart, ends it unfilled.
    var joined = drawn
    for piece in kept where !piece.rows.isEmpty {
      for (side, beyond) in [(-1, piece.left), (1, piece.right)] {
        let edge = side < 0 ? piece.start : piece.start + piece.rows.count - 1
        var gap: [(i: Int, row: Int)] = []
        for (k, old) in beyond.enumerated() {
          let i = edge + side * (k + 1)
          guard let old, drawn.indices.contains(i), let now = drawn[i] else { break }
          if now <= old + 1 {
            for (j, row) in gap { joined[j] = min(joined[j] ?? row, row) }
            break
          }
          guard k + 1 < beyond.count, old < now - Self.gapDepth else { break }
          gap.append((i, old))
        }
      }
    }
    return joined
  }

  /// How far above the line now the old line must have stood in a gap between peaks for the gap to be joined: more
  /// than the noise's own jitter.
  static let gapDepth = 3

  public static func linePiece(_ rows: [Int?], around i: Int) -> ClosedRange<Int>? {
    guard rows.indices.contains(i), var top = rows[i] else { return nil }
    // Rows count down from the top: higher is a smaller row, falling a row growing.
    func row(_ k: Int) -> Int? { rows.indices.contains(k) ? rows[k] : nil }
    var at = i
    for _ in 0..<3 {
      if let l = row(at - 1), l < top, l <= row(at + 1) ?? .max {
        (at, top) = (at - 1, l)
      } else if let r = row(at + 1), r < top {
        (at, top) = (at + 1, r)
      } else {
        break
      }
    }
    var (left, right) = (at, at)
    while row(left - 1) == top { left -= 1 }
    while row(right + 1) == top { right += 1 }
    func down(from start: Int, by step: Int) -> Int {
      var end = start
      while let here = row(end), let next = row(end + step) {
        if next > here {
          end += step
          continue
        }
        guard next == here else { break }
        // A level stretch: crossed only where the line falls again after it.
        var j = end + step
        while row(j + step) == here { j += step }
        guard let after = row(j + step), after > here else { break }
        end = j + step
      }
      return end
    }
    return down(from: left, by: -1)...down(from: right, by: 1)
  }
}

extension PeakHold.State {
  /// `peak`'s piece of the line as drawn (`PeakHold.kept`, `lineRows`), its tips found by this state's scale.
  public func kept(under peak: PeakHold.Peak) -> PeakHold.LineKept? {
    PeakHold.kept(lineRows, under: peak, in: graph, scale: scale)
  }
}
