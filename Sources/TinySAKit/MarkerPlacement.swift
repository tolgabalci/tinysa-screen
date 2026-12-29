import Foundation

/// Where tinySA Screen puts the tinySA's markers with Peaks › tinySA Markers while they hold their peaks on its Trace 2:
/// on the peaks the window's Labels would show (`PeakHold`, by the same `PeakRule`), one a signal, as many as Settings'
/// Number of peaks (the tinySA has eight). Marker 1 goes on the highest, the rest in the List's order. A marker with no
/// peak to mark is turned off, so the readouts at the top of the tinySA's graph count only real peaks. Each marker's
/// frequency is refined from the held trace's three points around its peak, as the firmware's own tracking does
/// (`interpolate_maximum`), and set with `marker N <Hz>`, which also stops that marker's own tracking. The firmware reads
/// the marker's level from the held trace at the point nearest that frequency.
public struct MarkerPlacement: Equatable, Sendable {
  /// A peak to mark, as the window's hold has it.
  public struct Peak: Equatable, Sendable {
    /// Its number in the window's hold (a peak keeps it while it's held).
    public var number: Int
    /// Its frequency as the picture's labels give it, in hertz.
    public var frequency: Int64
    /// When its level came in.
    public var time: Date?

    public init(number: Int, frequency: Int64, time: Date? = nil) {
      self.number = number
      self.frequency = frequency
      self.time = time
    }
  }

  /// A marker's place: the held trace's point it reads, and the frequency it shows, in hertz.
  public struct Spot: Equatable, Sendable {
    public var point: Int
    public var frequency: Int64

    public init(point: Int, frequency: Int64) {
      self.point = point
      self.frequency = frequency
    }
  }

  /// The span the held trace's points are of, as the analyzer says it (`sweep`): its first and last frequencies and
  /// how many points.
  public struct Span: Equatable, Sendable {
    public var start: Int64
    public var stop: Int64
    public var points: Int

    public init(start: Int64, stop: Int64, points: Int) {
      self.start = start
      self.stop = stop
      self.points = points
    }

    /// From the reply to `sweep` ("902000000 928000000 450"); nil without the points.
    public init?(reply: String) {
      guard let range = SweepRange(reply: reply), let points = range.points, points > 1 else { return nil }
      self.init(start: range.start, stop: range.stop, points: points)
    }

    /// The firmware's frequency of point `i` (main.c `getFrequency`, a tinySA Ultra's): the span's hertz shared out
    /// evenly, its remainder spread over the points.
    public func frequency(of i: Int) -> Int64 {
      let count = Int64(max(points - 1, 1))
      let span = stop - start
      let delta = span / count
      let error = span % count
      return start + delta * Int64(i) + (count / 2 + error * Int64(i)) / count
    }

    /// The point nearest to a frequency, within the span.
    public func point(nearest frequency: Int64) -> Int {
      guard points > 1, stop > start else { return 0 }
      let at = Double(frequency - start) / Double(stop - start) * Double(points - 1)
      return min(max(Int(at.rounded()), 0), points - 1)
    }

    /// How many points either side of where it was a peak is still taken for the same one: a fiftieth of them, 3 at
    /// least.
    public var near: Int { max(3, points / 50) }
  }

  /// The trace the markers are on: Trace 2 (`AnalyzerMarkers.holdTrace`).
  public let trace: Int
  /// What the app last set each marker to (index 0 is marker 1): on at a spot, or off. Nil until it has placed them,
  /// while they track the peaks themselves as turned on (`AnalyzerMarkers.on`), and once what's on the tinySA isn't
  /// known (a placement that may not have gone, a program's session): the next placement sets every marker.
  public private(set) var placed: [Spot?]?
  /// The peak (its number in the window's hold) each marker is on, so a marker stays on its signal while it's held.
  private var peakOf = [Int?](repeating: nil, count: AnalyzerMarkers.count)
  /// The markers that may be on with their own tracking off, set by the app: those it placed, and those it was about
  /// to, until they're handed back (`letGo`). A placement that may not have gone keeps them.
  public private(set) var mayBeOn = Set<Int>()
  /// The markers the person moved (dragged in the window, or moved at the tinySA itself): theirs, where they put them,
  /// until Clear Peaks or another Peaks choice gives them back (`release`). The app never moves, turns off or hands
  /// back a marker pinned, and places the others on the remaining peaks. The point each was last listed at, if known.
  public private(set) var pinned: [Int: Int?] = [:]
  /// The markers the person turned off at the tinySA (MODIFY MARKERS › DELETE), each with the number of the held peak it
  /// was on (`HeldPeaks`): left off, and no other marker put on that peak, while it's held (`free`), until they're
  /// turned on again there (`turnedOn`) or the held trace starts over.
  public private(set) var off: [Int: Int] = [:]
  /// The markers just turned on again there (`turnedOn`): on a peak at the next placement (`assign`).
  private var turnedOnAgain = Set<Int>()
  /// Whether the person turned the last marker off, not the app for want of a peak.
  public private(set) var emptied = false
  /// The span the app last placed the markers in.
  private var placedSpan: Span?
  /// The measurement running on the tinySA (MEASURE, by its name), nil while none is: the markers are its own then
  /// (`measuring`).
  public private(set) var measurement: String?

  /// `pinned`, `off`: the markers the person moved and those they turned off, carried over from the placing before on
  /// the same tinySA (it stopped a moment: the tinySA gone, a feeder's pictures).
  public init(
    trace: Int = AnalyzerMarkers.holdTrace, handingBack mayBeOn: Set<Int> = [], pinned: [Int: Int?] = [:],
    off: [Int: Int] = [:]
  ) {
    self.trace = trace
    self.mayBeOn = mayBeOn.subtracting(pinned.keys)
    self.pinned = pinned
    self.off = off
  }

  /// MEASURE on the tinySA (`name`, nil once it's off). A measurement places its own markers (OCCUPIED WIDTH, SNR,
  /// phase noise and the others), and the app setting, moving or turning off any of them would change the readout under
  /// it: while one runs, `commands` and `letGo` give nothing, the app's placing stands aside. The firmware resets every
  /// marker as a measurement starts and as it ends (`set_measurement`, then `markers_reset`, which leaves marker 1 on and
  /// tracking), so nothing the app set is on with its tracking off any more, no marker is where the person moved it, and
  /// the next placement after it sets every marker. Whether it changed.
  /// Off again, nothing is placed until the held trace's levels are read afresh (`levelsRead`): placed on what was known
  /// before, on a tinySA Ultra+ ZS406 on v1.4-345 some markers went to points at −50 to −73 dBm while peaks at −3 dBm
  /// were up.
  @discardableResult
  public mutating func measuring(_ name: String?) -> Bool {
    guard name != measurement else { return false }
    measurement = name
    measureChanges += 1
    awaitsLevels = name == nil
    forget()
    (off, pinned) = ([:], [:])  // reset with the rest, or taken for the person's doing as the measurement began
    emptied = false
    return true
  }

  /// Whether the app's placing stands aside for a measurement (`measuring`).
  public var standsAside: Bool { measurement != nil }

  /// Counts the changes of `measuring`: a read of the levels begun before the latest doesn't count as fresh.
  public private(set) var measureChanges = 0
  /// Whether placing waits for the held trace's levels read afresh, a measurement having just ended (`measuring`).
  public private(set) var awaitsLevels = false

  /// The held trace's levels read exactly, in a read begun at `measureChanges` `since`: placing goes on once it's a
  /// read begun after the measurement ended.
  public mutating func levelsRead(since: Int) {
    if since == measureChanges { awaitsLevels = false }
  }

  /// Whether the app may set markers now: no measurement running, and none just ended with its levels not read since.
  public var mayPlace: Bool { measurement == nil && !awaitsLevels }

  /// The markers the app has on, by number.
  public var on: [Int] { (placed ?? []).indices.filter { placed?[$0] != nil }.map { $0 + 1 } }

  /// Whether the app has placed the markers and turned every one off: no peak to mark.
  public var noneOn: Bool { placed != nil && on.isEmpty && pinned.isEmpty }

  /// The markers track the peaks themselves again (turned on again by `AnalyzerMarkers.on`, or handed back with
  /// `letGo`): nothing of the app's is on the tinySA. The markers pinned stay the person's.
  public mutating func forget() {
    placed = nil
    peakOf = Array(repeating: nil, count: AnalyzerMarkers.count)
    mayBeOn = []
  }

  /// Marker `n` moved by the person, at `point` if known: left where they put it from now on. False when it was
  /// pinned already (its point noted).
  @discardableResult
  public mutating func pin(_ n: Int, at point: Int? = nil) -> Bool {
    guard (1...AnalyzerMarkers.count).contains(n) else { return false }
    let new = pinned[n] == nil
    pinned[n] = .some(point ?? pinned[n] ?? nil)
    off[n] = nil
    mayBeOn.remove(n)
    peakOf[n - 1] = nil
    if placed != nil { placed?[n - 1] = nil }
    return new
  }

  /// The markers pinned and those the person turned off given back to the app (Clear Peaks, another Peaks choice):
  /// placed again with the rest, every marker set at the next placement. The markers given back.
  @discardableResult
  public mutating func release() -> [Int] {
    let was = Set(pinned.keys).union(off.keys).sorted()
    pinned = [:]
    off = [:]
    emptied = false
    if !was.isEmpty { placed = nil }
    return was
  }

  /// The held trace started over: no peak is held any more, so the markers turned off on one are the app's again. Every
  /// marker is set at the next placement, one turned off a moment ago and not listed since among them.
  public mutating func startedOver() {
    off = [:]
    emptied = false
    if !on.isEmpty { placed = nil }
  }

  // MARK: Markers the person turned off

  /// The markers `list` (the tinySA's own, which shows only the markers on) should show and doesn't: those the app has
  /// on, under the span it placed them in, and those pinned.
  public func missing(in list: [Int: Spot], span: Span) -> [Int] {
    ((span == placedSpan ? on : []) + pinned.keys).filter { list[$0] == nil }.sorted()
  }

  /// The `missing` markers turned off by the person: left off while the peak each was on is held, as `peaks` has it. A
  /// pinned one is on the held peak it's nearest to, if any is as near as a peak's own marker would be; on none, it's
  /// left to `unpinOff`. One whose peak is gone already is off as the app would have it. The markers left off.
  public mutating func turnedOff(_ missing: [Int], span: Span, peaks: inout HeldPeaks) -> [Int] {
    guard placed != nil, span == placedSpan else { return [] }
    var left: [Int] = []
    for n in missing {
      if let pin = pinned[n] {
        guard let point = pin, let peak = peaks.number(near: point, within: span.near), !peakOf.contains(peak),
          !off.values.contains(peak)
        else { continue }
        pinned[n] = nil
        off[n] = peak
        left.append(n)
      } else if let spot = placed?[n - 1] {
        if let peak = peakOf[n - 1], let point = peaks.point(of: peak), abs(point - spot.point) <= span.near {
          off[n] = peak
          left.append(n)
        }
        placed?[n - 1] = nil
        peakOf[n - 1] = nil
        mayBeOn.remove(n)
      }
    }
    if !left.isEmpty { emptied = on.isEmpty && pinned.isEmpty }
    return left
  }

  /// The markers the person turned off that `list` shows on again: the app's own again, each on the peak it was on,
  /// every marker set at the next placement. Not while what's on the tinySA isn't known: a program may have turned them on.
  /// Nor while its menu is open (`graphShown` false): that's where a marker is turned on, and the menu's next button
  /// acts on the marker chosen, which a placement makes another one (DELETE then took the last one placed).
  public mutating func turnedOn(in list: [Int: Spot], graphShown: Bool = true) -> [Int] {
    guard placed != nil, graphShown else { return [] }
    let back = off.keys.filter { list[$0] != nil }.sorted()
    for n in back { peakOf[n - 1] = off.removeValue(forKey: n) }
    if !back.isEmpty {
      mayBeOn.formUnion(back)
      turnedOnAgain.formUnion(back)
      placed = nil
      emptied = false
    }
    return back
  }

  /// The markers the person turned off whose peak isn't held any more, by `peaks`: free for any peak from now on.
  public mutating func free(peaks: HeldPeaks) -> [Int] {
    let free = off.filter { peaks.point(of: $0.value) == nil }.keys.sorted()
    for n in free { off[n] = nil }
    if !free.isEmpty { emptied = false }
    return free
  }

  /// The numbers of the peaks to go on telling apart while they're held, whether or not they're to be marked
  /// (`HeldPeaks.peaks`, `keeping`): those of the markers turned off, and those with a marker on, which may have been
  /// turned off since the tinySA last listed it.
  public var watched: Set<Int> { Set(off.values).union(peakOf.compactMap { $0 }) }

  /// The markers pinned that `list` (the tinySA's own, which shows only the markers on) shows off: no longer the
  /// person's (the tinySA turned off and on, the marker turned off at it), given back, every marker set at the next
  /// placement. The markers given back.
  public mutating func unpinOff(in list: [Int: Spot]) -> [Int] {
    let off = pinned.keys.filter { list[$0] == nil }.sorted()
    for n in off { pinned.removeValue(forKey: n) }
    if !off.isEmpty { placed = nil }
    return off
  }

  /// The points of the markers pinned, where they were listed.
  public var pinnedPoints: [Int] { pinned.values.compactMap { $0 } }

  /// The tinySA's markers as a `marker` reply lists them, a line each ("1 233 919149000 -5.39e+01"): each marker's
  /// point and hertz. Nil for a reply that isn't the list.
  public static func listed(_ reply: String) -> [Int: Spot]? {
    var list: [Int: Spot] = [:]
    for line in reply.split(whereSeparator: \.isNewline) {
      let words = line.split(whereSeparator: \.isWhitespace)
      guard !words.isEmpty else { continue }
      guard words.count >= 4, let n = Int(words[0]), (1...AnalyzerMarkers.count).contains(n), let point = Int(words[1]),
        let hertz = Int64(words[2])
      else { return nil }
      list[n] = Spot(point: point, frequency: hertz)
    }
    return list
  }

  /// The markers the app placed that `list` (the tinySA's, under `span`) shows elsewhere: moved at the tinySA, by touch
  /// or its jog lever. Elsewhere is more than a point away and at another frequency, so a span changed under them
  /// (the firmware keeping a marker's point or its frequency) isn't a move. The pinned markers' points are noted.
  public mutating func moved(in list: [Int: Spot], span: Span) -> [Int] {
    for n in pinned.keys { if let spot = list[n] { pinned[n] = .some(spot.point) } }
    guard let placed, span == placedSpan else { return [] }
    let spacing = max(1, span.frequency(of: 1) - span.frequency(of: 0))
    return placed.indices.compactMap { k -> Int? in
      guard let spot = placed[k], let now = list[k + 1] else { return nil }
      let away = abs(now.point - spot.point) > 1 && abs(now.frequency - spot.frequency) > spacing
      return away ? k + 1 : nil
    }
  }

  /// What's on the tinySA isn't known any more (a placement that may not have gone, a program's session that may have
  /// changed the markers): the next placement sets every marker. The markers that may be on stay so.
  public mutating func unknown() { placed = nil }

  /// The placement just sent went: the markers that may be on are those it has on.
  public mutating func confirmed() { mayBeOn = Set(on) }

  /// Markers set after the app let go of the tinySA (a placement that went through after it): handed back at the next
  /// let-go with the others.
  public mutating func rearm(_ markers: Set<Int>) { mayBeOn.formUnion(markers) }

  /// The spots for `peaks` (marker 1 on the highest, the rest in `order`, the List's), `count` at most (eight at most,
  /// one at least): each on the highest point of the held trace's `levels` within a few points of where the picture
  /// shows it (2 % of the points, 3 at least: where the window's hold still takes it for the same peak), refined as the
  /// firmware refines its own markers. A peak whose highest point another's spot has already taken goes on its own
  /// nearest point, or none.
  public static func spots(
    for peaks: [Peak], count: Int, order: PeakLog.Order, levels: [Double], span: Span
  ) -> [Spot] {
    targets(for: peaks, count: count, order: order, levels: levels, span: span).map(\.spot)
  }

  /// The same, each with its peak's number.
  /// `avoiding`: the points of markers the person pinned, whose peaks the others leave to them.
  /// `leaving`: the points of the peaks no marker goes on (`off`), nor one from a peak beside them.
  /// `reversed`: the List's order the other way round, the markers after marker 1 following it.
  public static func targets(
    for peaks: [Peak], count: Int, order: PeakLog.Order, reversed: Bool = false, levels: [Double], span: Span,
    avoiding: [Int] = [], leaving: [Int] = []
  ) -> [(peak: Int, spot: Spot)] {
    let most = min(max(count, 1), AnalyzerMarkers.count)
    guard levels.count == span.points, span.points > 1 else { return [] }
    let near = span.near
    var found: [(peak: Peak, spot: Spot)] = []
    var taken = Set(leaving)
    for peak in peaks {
      let nearest = span.point(nearest: peak.frequency)
      guard !avoiding.contains(where: { abs($0 - nearest) <= near }) else { continue }
      let from = max(0, nearest - near)
      let to = min(span.points - 1, nearest + near)
      var top = nearest
      for i in from...to where levels[i] > levels[top] { top = i }
      if taken.contains(top) { top = nearest }
      guard !taken.contains(top) else { continue }
      taken.insert(top)
      found.append((peak, Spot(point: top, frequency: refined(top, levels: levels, span: span))))
    }
    // Marker 1 the highest; then the List's order: by level, strongest first; by time, as they came (oldest first); by
    // frequency, the lowest first.
    let byLevel = found.sorted { (levels[$0.spot.point], -$0.peak.number) > (levels[$1.spot.point], -$1.peak.number) }
    guard let first = byLevel.first else { return [] }
    let rest = found.filter { $0.spot.point != first.spot.point }
    var ordered: [(peak: Peak, spot: Spot)]
    switch order {
    case .level:
      ordered = Array(byLevel.dropFirst())
    case .time:
      ordered = rest.sorted { a, b in
        let (ta, tb) = (a.peak.time ?? .distantFuture, b.peak.time ?? .distantFuture)
        return ta != tb ? ta < tb : a.peak.number < b.peak.number
      }
    case .frequency:
      ordered = rest.sorted { ($0.spot.point, $0.peak.number) < ($1.spot.point, $1.peak.number) }
    }
    if reversed { ordered.reverse() }
    return ([first] + ordered).prefix(most).map { ($0.peak.number, $0.spot) }
  }

  /// Which marker goes on which target (`targets`: marker 1's first, the rest in the List's order), each marker kept on
  /// its signal while that's held, so the readouts at the top of the tinySA's graph stay put. Marker 1 is always on the
  /// highest; the marker that was on it swaps with marker 1. A peak no longer held frees its marker; a new one takes
  /// the lowest marker free, in the List's order. The markers, marker 1 first: a spot, or none.
  /// The markers pinned take no target: the highest goes on the lowest marker not pinned, and the targets number as
  /// many as the markers not pinned at most.
  /// The markers the person turned off take none either. With marker 1 off, the others stay on their signals: none of
  /// them moves to the highest in its place.
  /// One just turned on again there goes on its own peak, or, higher ones having taken the Number of peaks, on the peak
  /// of the last marker on, which goes off: it was the one turned off again.
  public mutating func assign(_ targets: [(peak: Int, spot: Spot)]) -> [Spot?] {
    var slots = [Spot?](repeating: nil, count: AnalyzerMarkers.count)
    var peaks = [Int?](repeating: nil, count: AnalyzerMarkers.count)
    let own = (0..<AnalyzerMarkers.count).filter { pinned[$0 + 1] == nil }
    let free = own.filter { off[$0 + 1] == nil }
    let targets = Array(targets.prefix(free.count))
    defer { turnedOnAgain = [] }
    guard let first = targets.first, let top = own.first else {
      peakOf = peaks
      return slots
    }
    var before = peakOf
    var rest = targets[...]
    // The highest on the first marker free (marker 1 unless pinned): its old marker, if any, takes what that one had.
    if free.contains(top) {
      if let was = before.firstIndex(where: { $0 == first.peak }), was != top, free.contains(was) {
        before.swapAt(top, was)
      }
      slots[top] = first.spot
      peaks[top] = first.peak
      rest = rest.dropFirst()
    }
    var waiting: [(peak: Int, spot: Spot)] = []
    for target in rest {
      if let k = before.firstIndex(where: { $0 == target.peak }), free.contains(k), peaks[k] == nil {
        slots[k] = target.spot
        peaks[k] = target.peak
      } else {
        waiting.append(target)
      }
    }
    for target in waiting {
      guard let k = free.first(where: { peaks[$0] == nil }) else { break }
      slots[k] = target.spot
      peaks[k] = target.peak
    }
    for k in turnedOnAgain.map({ $0 - 1 }).sorted() where free.contains(k) && peaks[k] == nil {
      guard let last = free.last(where: { peaks[$0] != nil && $0 != top && !turnedOnAgain.contains($0 + 1) }) else { break }
      slots.swapAt(k, last)
      peaks.swapAt(k, last)
    }
    peakOf = peaks
    return slots
  }

  /// The frequency the firmware's tracking gives a marker on point `i` (sa_core.c `interpolate_maximum`): the top of
  /// the parabola through the point and its two neighbours, kept within half a point's spacing (so the marker stays on
  /// `i`); the point's own at the span's ends.
  public static func refined(_ i: Int, levels: [Double], span: Span) -> Int64 {
    let f = span.frequency(of: i)
    guard i > 0, i < span.points - 1, i + 1 < levels.count else { return f }
    let spacing = Double(span.frequency(of: i + 1) - f)
    let (y1, y2, y3) = (levels[i - 1], levels[i], levels[i + 1])
    var d = spacing * 0.5 * (y1 - y3) / ((y1 - 2 * y2 + y3) + 1e-12)
    // `marker N <Hz>` puts the marker on the point whose half-spacing either side holds the frequency.
    let half = Double((span.frequency(of: 1) - span.frequency(of: 0)) / 2) - 2
    guard d.isFinite else { return f }
    d = min(max(d, -half), half)
    return f + Int64(d.rounded())
  }

  /// The command that puts marker `n` on `spot`: by frequency (`marker N <Hz>`), or by point (`marker N <point>`) at
  /// the span's ends, where the firmware's search by frequency doesn't look (main.c `set_marker_frequency`: points 1
  /// to points - 3). Either turns the marker on and stops its own tracking.
  public static func place(_ n: Int, at spot: Spot, span: Span) -> String {
    let byFrequency = spot.point >= 1 && spot.point <= span.points - 3 && spot.frequency > Int64(span.points)
    return "marker \(n) \(byFrequency ? spot.frequency : Int64(spot.point))"
  }

  /// The commands that put the markers on `spots` (marker 1 on the first), the others off (`commands(slots:span:)`).
  public mutating func commands(for spots: [Spot], span: Span) -> [String] {
    var slots = [Spot?](repeating: nil, count: AnalyzerMarkers.count)
    for (k, spot) in spots.prefix(AnalyzerMarkers.count).enumerated() { slots[k] = spot }
    return commands(slots: slots, span: span)
  }

  /// The commands that put each marker on its slot's spot (marker 1 first), or off, from what the app last set (all of
  /// them the first time, and when that isn't known): a marker coming on is put on the held trace first; one that
  /// moves less than a quarter of a point's spacing stays. What the app has set from then on, and the markers that may
  /// be on with their tracking off, those about to come on among them, until `confirmed`.
  /// Those going off go last, once one that stays is the marker chosen on the tinySA (a placement chooses its marker,
  /// else `marker N on`): the chosen one turned off leaves none chosen, and MODIFY MARKERS locks the tinySA up
  /// (`ActiveMarker`).
  public mutating func commands(slots: [Spot?], span: Span) -> [String] {
    guard mayPlace else { return [] }  // a measurement's markers, or its end's stale levels: nothing set or taken as set
    let spacing = max(1, (span.frequency(of: 1) - span.frequency(of: 0)) / 4)
    var commands: [String] = []
    var off: [String] = []
    var now = [Spot?](repeating: nil, count: AnalyzerMarkers.count)
    for k in 0..<AnalyzerMarkers.count {
      let n = k + 1
      // The person's: neither moved nor turned off.
      guard pinned[n] == nil else { continue }
      let was: Spot?? = placed.map { $0[k] }
      let want = k < slots.count ? slots[k] : nil
      now[k] = want
      if want != nil { mayBeOn.insert(n) }
      switch (was, want) {
      case (.some(.some(let old)), .some(let new)):
        if old.point != new.point || abs(old.frequency - new.frequency) > spacing {
          commands.append(Self.place(n, at: new, span: span))
        } else {
          now[k] = old
        }
      case (_, .some(let new)):
        commands += ["marker \(n) trace \(trace)", "marker \(n) delta off", Self.place(n, at: new, span: span)]
      case (.some(.none), .none):
        continue
      case (_, .none):
        off += ["marker \(n) tracking off", "marker \(n) off"]
      }
    }
    if commands.isEmpty, !off.isEmpty,
      let stays = now.firstIndex(where: { $0 != nil }).map({ $0 + 1 }) ?? pinned.keys.min()
    {
      commands.append("marker \(stays) on")
    }
    commands += off
    if now.contains(where: { $0 != nil }) { emptied = false }
    placed = now
    placedSpan = span
    return commands
  }

  /// A placement's `commands` with the tinySA's list of its markers asked last (`marker`, its shell thread: no sweep
  /// cut), so the side list shows the markers where they were just put. Polled every 2 seconds, it showed marker 1 at
  /// 904.05 MHz for a few seconds while the tinySA's marker 1 read 917.59 MHz.
  public static func listing(_ commands: [String]) -> [String] { commands + ["marker"] }

  /// The list of markers in the replies to `listing(commands)`: its last, once every line was answered.
  public static func list(in replies: [String], placing commands: [String]) -> String? {
    replies.count == commands.count + 1 ? replies.last : nil
  }

  /// Whether `reply` (a `marker` list) shows the markers as the app last set them: every one it has on, at its point (a
  /// point either way). A list that doesn't, an empty one say, is taken for a reply that didn't come as the list, and
  /// the list is asked for again.
  public func shows(_ reply: String) -> Bool {
    guard let list = Self.listed(reply), let placed else { return false }
    return placed.indices.allSatisfy { k in
      guard let spot = placed[k], pinned[k + 1] == nil else { return true }
      return list[k + 1].map { abs($0.point - spot.point) <= 1 } ?? false
    }
  }

  /// The commands that hand the markers back to the tinySA as the app lets go of it (quitting, a program taking it):
  /// those it may have on follow the highest peaks of their trace themselves again (tracking on), as before the app
  /// placed them. Nothing when it hasn't placed any.
  /// The markers pinned stay where the person put them, and a measurement's markers are its own (`measuring`).
  public var letGo: [String] {
    guard measurement == nil else { return [] }
    return mayBeOn.union(on).subtracting(pinned.keys).sorted().map { "marker \($0) tracking on" }
  }
}

/// The held trace's own peaks, from its levels (`LevelHold.peaks`: the Labels' rule, height and relative height, one
/// top a signal), tracked from one look to the next: a peak keeps its number while its top stays within a few points of
/// where it was (a fiftieth of the span, 3 points at least), and the time it came, for the List's order; a new one takes
/// the lowest number free. The markers go on these (`MarkerPlacement.targets`), so a marker is always on a peak the held
/// trace shows, and nothing it holds goes unmarked while a marker is free.
public struct HeldPeaks: Equatable, Sendable {
  private var known: [Known] = []
  /// The other peaks at the latest look, by the same rule, past the highest ones numbered: with no number (0).
  private var others: [Known] = []

  private struct Known: Equatable, Sendable {
    var number: Int
    var point: Int
    var since: Date
    /// The trace's level there when it was last a top.
    var level: Double
  }

  public init() {}

  /// Forgotten: the next look numbers its peaks afresh (another span, the held trace started over).
  public mutating func forget() { (known, others) = ([], []) }

  /// The point peak `number` was last at, nil once it isn't held.
  public func point(of number: Int) -> Int? { known.first { $0.number == number }?.point }

  /// The number of the peak nearest to `point`, no more than `reach` points away. One past the highest ones gets its
  /// number now, kept while it's asked to be (`keeping`).
  public mutating func number(near point: Int, within reach: Int) -> Int? {
    let nearest = (known + others).filter { abs($0.point - point) <= reach }
      .min { abs($0.point - point) < abs($1.point - point) }
    guard var peak = nearest else { return nil }
    if peak.number == 0 {
      others.removeAll { $0.point == peak.point }
      peak.number = Self.free(besides: Set(known.map(\.number)))
      known.append(peak)
    }
    return peak.number
  }

  private static func free(besides taken: Set<Int>) -> Int { (1...).first { !taken.contains($0) }! }

  /// The `count` highest peaks of `levels` (a point each of `span`) by `rule`, seen at `time`. `live` and
  /// `bottomLevel`: the live sweep's levels and the graph's bottom line's, so a band the held trace has filled keeps its
  /// peaks, as with the Labels (`LevelHold.peaks`).
  /// `keeping`: the numbers of the peaks that stay known while the trace holds them, though others are higher by now: no
  /// longer among the `count` highest, lower than the rule's relative height asks, or lost in a higher one beside them.
  public mutating func peaks(
    in levels: [Double], live: [Double] = [], bottomLevel: Double? = nil, span: MarkerPlacement.Span, count: Int,
    rule: PeakRule, keeping: Set<Int> = [], at time: Date
  ) -> [MarkerPlacement.Peak] {
    guard levels.count == span.points, span.points > 1 else {
      forget()
      return []
    }
    let ranked = LevelHold.peaks(in: levels, count: levels.count, rule: rule, live: live, bottomLevel: bottomLevel)
    let points = Array(ranked.prefix(count))
    // Then the lower tops, for the peaks to keep.
    var tops = ranked
    if !keeping.isEmpty {
      let anyHeight = PeakRule(minimumHeight: max(rule.minimum, PeakRule.allTops.minimum), relativeHeight: 0)
      let more = LevelHold.peaks(in: levels, count: levels.count, rule: anyHeight, live: live, bottomLevel: bottomLevel)
      tops += more.filter { !ranked.contains($0) }
    }
    // Each top is the peak known nearest to it, within reach, the nearest pairs first: a new top beside a peak never
    // takes the number of the one that's still there, nor does a peak that goes pass its number to one beside it that
    // was there before (`others`, after the numbered ones): on a busy band a marker turned off stayed off for the next
    // peak, and the one after it.
    let before = known + others
    var pairs: [(top: Int, known: Int, away: Int)] = []
    for (i, point) in tops.enumerated() {
      for (k, was) in before.enumerated() where abs(was.point - point) <= span.near {
        pairs.append((i, k, abs(was.point - point)))
      }
    }
    var peakOf = [Int?](repeating: nil, count: tops.count)
    var matched = Set<Int>()
    for pair in pairs.sorted(by: { ($0.away, $0.top, $0.known) < ($1.away, $1.top, $1.known) })
    where peakOf[pair.top] == nil && !matched.contains(pair.known) {
      peakOf[pair.top] = pair.known
      matched.insert(pair.known)
    }
    var now: [Known] = []
    for (i, point) in tops.enumerated() {
      guard let k = peakOf[i], k < known.count, i < points.count || keeping.contains(known[k].number) else { continue }
      now.append(Known(number: known[k].number, point: point, since: known[k].since, level: levels[point]))
    }
    // One to keep that's no top any more, a higher one come close beside it, is held as long as its own level is.
    for (k, peak) in known.enumerated()
    where !matched.contains(k) && keeping.contains(peak.number)
      && levels[peak.point] >= peak.level - RollingHold.tolerance
    {
      now.append(peak)
    }
    // A new one never takes the number of a peak just gone that's kept: its marker would go on being off for it.
    for i in points.indices where (peakOf[i] ?? known.count) >= known.count {
      let number = Self.free(besides: Set(now.map(\.number)).union(keeping))
      now.append(Known(number: number, point: points[i], since: time, level: levels[points[i]]))
    }
    known = now
    others = ranked.filter { point in !now.contains { $0.point == point } }
      .map { Known(number: 0, point: $0, since: time, level: levels[$0]) }
    return points.compactMap { point in
      now.first { $0.point == point }.map {
        MarkerPlacement.Peak(number: $0.number, frequency: span.frequency(of: point), time: $0.since)
      }
    }
  }
}

extension RollingHold {
  /// What a picture says of the live trace at each of `points` points: from the trace's highest row in each column
  /// of `graph` (`Graph.traceRows`, nil where it isn't seen), at the levels `scale` reads. The firmware draws point `i`
  /// at column `(i × width + (points − 1) / 2) / (points − 1)` of the graph, `width` its columns (plot.c
  /// `trace_into_index_x_array`, WIDTH 450 on a tinySA Ultra), so 450 points spread over 451 columns: the last is
  /// past the screen's edge, and from point 225 on each is a column right of its number. A row at the graph's top is
  /// that level or higher, one at its bottom that level or lower.
  public static func live(rows: [Int?], graph: Graph, scale: GraphScale, points: Int) -> [Live] {
    live(runs: rows.map { $0.map { (top: $0, bottom: $0) } }, graph: graph, scale: scale, points: points).live
  }

  /// The same from each column's run of the live trace (`Graph.traceRuns`), and each point's own level as far as the
  /// picture tells it. A column holds the line from its point half way to each neighbour, so its top is the point's own
  /// row only where the point is at least as high as its neighbours' columns; beside a higher neighbour the top is the
  /// line rising to it, and the run's bottom is taken instead, at or under the point's own level. Those own levels are
  /// what a point is lowered or put back to: never a level the point didn't have (a strong burst's neighbour put back
  /// at its line's level, held a hold time).
  public static func live(runs: [(top: Int, bottom: Int)?], graph: Graph, scale: GraphScale, points: Int)
    -> (live: [Live], own: [Double?])
  {
    guard points > 1, runs.count > 1 else { return ([], []) }
    let width = runs.count
    let columns = (0..<points).map { i in min((i * width + (points - 1) / 2) / (points - 1), width - 1) }
    var live: [Live] = []
    var own: [Double?] = []
    live.reserveCapacity(points)
    own.reserveCapacity(points)
    for i in 0..<points {
      guard let run = runs[columns[i]] else {
        live.append(.unknown)
        own.append(nil)
        continue
      }
      let top = run.top
      // The firmware draws a level beyond the graph on its first row or its last inside (the row above the bottom grid
      // line, measured on a tinySA Ultra+: noise under +30 dBm's graph drawn on row 239 of 0–240).
      if top <= graph.top {
        live.append(.above(scale.level(atRow: Double(graph.top))))
      } else if top >= graph.bottom - 1 {
        live.append(.below(scale.level(atRow: Double(graph.bottom))))
      } else {
        live.append(.level(scale.level(atRow: Double(top))))
      }
      // At least as high as the neighbours' columns: its own top. Else the run's bottom, within the graph: on its last
      // row inside, the graph's bottom level or lower, as for the live trace.
      let neighbours = [i - 1, i + 1].filter { $0 >= 0 && $0 < points }.compactMap { runs[columns[$0]]?.top }
      let row = neighbours.allSatisfy { top <= $0 } ? top : run.bottom
      own.append(scale.level(atRow: Double(row >= graph.bottom - 1 ? graph.bottom : max(row, graph.top))))
    }
    return (live, own)
  }
}
