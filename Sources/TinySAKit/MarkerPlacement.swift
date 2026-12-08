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
  }

  /// The trace the markers are on: Trace 2 (`AnalyzerMarkers.holdTrace`).
  public let trace: Int
  /// What the app last set each marker to (index 0 is marker 1): on at a spot, or off. Nil until it has placed them,
  /// while they track the peaks themselves as turned on (`AnalyzerMarkers.on`).
  public private(set) var placed: [Spot?]?

  public init(trace: Int = AnalyzerMarkers.holdTrace) {
    self.trace = trace
  }

  /// The markers the app has on, by number.
  public var on: [Int] { (placed ?? []).indices.filter { placed?[$0] != nil }.map { $0 + 1 } }

  /// Whether the app has placed the markers and turned every one off: no peak to mark.
  public var noneOn: Bool { placed != nil && on.isEmpty }

  /// Forgotten: the markers track the peaks themselves again (turned on again, handed back to the tinySA).
  public mutating func forget() { placed = nil }

  /// The spots for `peaks` (marker 1 on the highest, the rest in `order`, the List's), `count` at most (eight at most,
  /// one at least): each on the highest point of the held trace's `levels` within a few points of where the picture
  /// shows it (2 % of the points, 3 at least: where the window's hold still takes it for the same peak), refined as the
  /// firmware refines its own markers. A peak whose highest point another's spot has already taken goes on its own
  /// nearest point, or none.
  public static func spots(
    for peaks: [Peak], count: Int, order: PeakLog.Order, levels: [Double], span: Span
  ) -> [Spot] {
    let most = min(max(count, 1), AnalyzerMarkers.count)
    guard levels.count == span.points, span.points > 1 else { return [] }
    let near = max(3, span.points / 50)
    var found: [(peak: Peak, spot: Spot)] = []
    var taken = Set<Int>()
    for peak in peaks {
      let nearest = span.point(nearest: peak.frequency)
      let from = max(0, nearest - near)
      let to = min(span.points - 1, nearest + near)
      var top = nearest
      for i in from...to where levels[i] > levels[top] { top = i }
      if taken.contains(top) { top = nearest }
      guard !taken.contains(top) else { continue }
      taken.insert(top)
      found.append((peak, Spot(point: top, frequency: refined(top, levels: levels, span: span))))
    }
    // Marker 1 the highest; then the List's order: by level, strongest first; by time, as they came (oldest first).
    let byLevel = found.sorted { (levels[$0.spot.point], -$0.peak.number) > (levels[$1.spot.point], -$1.peak.number) }
    guard let first = byLevel.first else { return [] }
    let rest = found.filter { $0.spot.point != first.spot.point }
    let ordered: [(peak: Peak, spot: Spot)]
    switch order {
    case .level:
      ordered = Array(byLevel.dropFirst())
    case .time:
      ordered = rest.sorted { a, b in
        let (ta, tb) = (a.peak.time ?? .distantFuture, b.peak.time ?? .distantFuture)
        return ta != tb ? ta < tb : a.peak.number < b.peak.number
      }
    }
    return ([first] + ordered).prefix(most).map(\.spot)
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

  /// The commands that put the markers on `spots` (marker 1 on the first), the others off, from what the app last set
  /// (all of them the first time): a marker coming on is put on the held trace first; one that moves less than a
  /// quarter of a point's spacing stays. What the app has set from then on.
  public mutating func commands(for spots: [Spot], span: Span) -> [String] {
    let spots = Array(spots.prefix(AnalyzerMarkers.count))
    let spacing = max(1, (span.frequency(of: 1) - span.frequency(of: 0)) / 4)
    var commands: [String] = []
    var now = [Spot?](repeating: nil, count: AnalyzerMarkers.count)
    for k in 0..<AnalyzerMarkers.count {
      let n = k + 1
      let was: Spot?? = placed.map { $0[k] }
      let want = k < spots.count ? spots[k] : nil
      now[k] = want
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
        commands += ["marker \(n) tracking off", "marker \(n) off"]
      }
    }
    placed = now
    return commands
  }

  /// The commands that hand the markers back to the tinySA as the app lets go of it (quitting, a program taking it):
  /// those it has on follow the highest peaks of their trace themselves again (tracking on), as before the app placed
  /// them. Nothing when it hasn't placed them.
  public var letGo: [String] { on.map { "marker \($0) tracking on" } }
}

extension RollingHold {
  /// What a picture says of the live trace at each of `points` points: from the trace's highest row in each column
  /// of `graph` (`Graph.traceRows`, nil where it isn't seen), at the levels `scale` reads. The firmware draws point `i`
  /// at column `(i × width + (points − 1) / 2) / (points − 1)` of the graph, `width` its columns (plot.c
  /// `trace_into_index_x_array`, WIDTH 450 on a tinySA Ultra), so 450 points spread over 451 columns: the last is
  /// past the screen's edge, and from point 225 on each is a column right of its number. A row at the graph's top is
  /// that level or higher, one at its bottom that level or lower.
  public static func live(rows: [Int?], graph: Graph, scale: GraphScale, points: Int) -> [Live] {
    guard points > 1, rows.count > 1 else { return [] }
    let width = rows.count
    return (0..<points).map { i in
      let column = min((i * width + (points - 1) / 2) / (points - 1), width - 1)
      guard let row = rows[column] else { return .unknown }
      if row <= graph.top { return .above(scale.level(atRow: Double(graph.top))) }
      if row >= graph.bottom { return .below(scale.level(atRow: Double(graph.bottom))) }
      return .level(scale.level(atRow: Double(row)))
    }
  }
}
