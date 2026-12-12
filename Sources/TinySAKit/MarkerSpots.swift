import Foundation

/// Where the tinySA's markers are on its picture, for the side list's rows to be circled there (Peaks › tinySA
/// Markers): each marker's point, as the tinySA draws it, under the tip of its symbol.
public enum MarkerSpots {
  /// A marker's point on the screen, in its pixels.
  public struct Spot: Equatable, Sendable {
    public var number: Int
    public var x: Int
    public var y: Int

    public init(number: Int, x: Int, y: Int) {
      self.number = number
      self.x = x
      self.y = y
    }
  }

  /// How far, in columns, a symbol seen on the picture may be from where a marker's sweep point puts it and still
  /// be that marker's: the picture is a sweep or two behind a marker just moved.
  public static let near = 3

  /// Where each of `markers` (its number and sweep point, of `points`) is on `screen`. A marker whose symbol shows
  /// is at the point under the symbol's tip. One whose symbol doesn't show (another marker's over it) is at its
  /// point's column, on the highest trace there under the markers' readouts, which the held trace the markers sit
  /// on is. None for a marker with nothing drawn at its column, and none without a graph.
  /// `on`: how many markers are on, where `markers` is only some of them (their readouts take a row for two).
  public static func find(on screen: Snapshot, markers: [DragPickup.Listed], points: Int?, on count: Int? = nil) -> [Spot] {
    guard let graph = Graph.find(on: screen),
      let pickup = DragPickup(screen: screen, listed: markers, points: points)
    else { return [] }
    let seen = pickup.markers.filter { $0.number == nil }
    // The readouts at the graph's top are in the traces' colours too: their text ends 16 pixels a row less 5 down
    // (`ReferenceHold.Readouts`), two markers to a row.
    let underReadouts = graph.top + 16 * ReferenceHold.Readouts.rows(markers: max(count ?? 0, markers.count)) - 5
    return pickup.markers.compactMap { marker -> Spot? in
      guard let number = marker.number else { return nil }
      let symbol = seen.filter { abs($0.x - marker.x) <= near }.min { abs($0.x - marker.x) < abs($1.x - marker.x) }
      if let symbol, let y = symbol.rows.first { return Spot(number: number, x: symbol.x, y: y) }
      return marker.rows.filter { $0 > underReadouts }.min().map { Spot(number: number, x: marker.x, y: $0) }
    }
  }

  /// The sweep point a frequency is at, of `points` over `start` to `stop`: for a marker known by its frequency
  /// alone.
  public static func point(of frequency: Int64, start: Int64, stop: Int64, points: Int) -> Int? {
    guard stop > start, points > 1, frequency >= start, frequency <= stop else { return nil }
    return Int((Double(frequency - start) / Double(stop - start) * Double(points - 1)).rounded())
  }
}
