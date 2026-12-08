import Foundation

/// What the window knows of where the tinySA's markers are, so a press on its graph needn't wait for the tinySA to be
/// asked (`marker`): the latest list of them, whoever asked for it (the reference level hold every 2 seconds while
/// tinySA Markers is chosen, a press's own question, a marker's drag as it ends), and the app's own placement of them
/// (`HeldMarkers`), each with when it was known and the span it was of.
public struct KnownMarkers: Equatable, Sendable {
  /// How long a list or a placement stands for the markers as they are: a little over the hold's 2 seconds.
  public static let fresh: TimeInterval = 3

  /// Markers known at a moment, by number and point, and the span their points are of.
  public struct Known: Equatable, Sendable {
    public var markers: [DragPickup.Listed]
    public var at: Date
    public var span: SweepRange?

    public init(markers: [DragPickup.Listed], at: Date, span: SweepRange?) {
      self.markers = markers
      self.at = at
      self.span = span
    }
  }

  /// The latest list.
  public private(set) var list: Known?

  public init() {}

  /// A list of the markers (`marker`'s reply, as `DragPickup.Listed.from` reads it), `at` when it was asked for: kept
  /// unless one asked for later is.
  public mutating func listed(_ known: Known) {
    if let list, list.at > known.at { return }
    list = known
  }

  /// The markers on the tinySA at `now` over `span`, by what's fresh: the list, with the app's placement (`placed`) if
  /// it went after the list was asked for (the list shows the markers it moved where they were), or a placement
  /// fresher than the list, with the list too. Nil when neither is fresher than `fresh`, or of `span`.
  public func at(_ now: Date, span: SweepRange?, placed: Known?) -> [DragPickup.Listed]? {
    let list = self.list.flatMap { Self.same($0.span, span) ? $0 : nil }
    let placed = placed.flatMap { Self.same($0.span, span) ? $0 : nil }
    let fresh = [list, placed].contains { $0.map { now.timeIntervalSince($0.at) < Self.fresh } == true }
    guard fresh else { return nil }
    var markers = list?.markers ?? []
    if let placed, list.map({ placed.at > $0.at }) ?? true { markers += placed.markers }
    return markers
  }

  /// How many markers `markers` (from `at` or `lastKnown`) are: one known at two points (listed, then placed
  /// elsewhere) counts once.
  public static func count(_ markers: [DragPickup.Listed]) -> Int { Set(markers.map(\.number)).count }

  /// Every marker point last known over `span`, however long ago: the list's and the placement's. Nil when nothing
  /// was ever known of the markers over it.
  public func lastKnown(span: SweepRange?, placed: Known?) -> [DragPickup.Listed]? {
    let known = [list, placed].compactMap { $0 }.filter { Self.same($0.span, span) }
    return known.isEmpty ? nil : known.flatMap(\.markers)
  }

  /// Whether markers known over `a` stand over `b`: the same start and stop, and the same points where both say (the
  /// set-up's span may come from a `sweep` sent with no points).
  public static func same(_ a: SweepRange?, _ b: SweepRange?) -> Bool {
    guard let a, let b else { return a == nil && b == nil }
    return a.start == b.start && a.stop == b.stop && (a.points == nil || b.points == nil || a.points == b.points)
  }
}
