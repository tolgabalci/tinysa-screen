import Foundation

/// What a press on the tinySA's graph does there, as its firmware's `ui_process_touch` has it (v1.4-345, ui.c), read
/// from a picture of its screen: a press within 20 pixels of a shown trace's point at an enabled marker's point picks
/// that marker up and drags it until let go (`touch_pickup_marker`, `MARKER_PICKUP_DISTANCE`), one within 10 rows of
/// the trigger line drags the trigger level (`touch_pickup_trigger`, `DRAG_TRIGGER_DISTANCE`), and nothing else
/// follows a touch while it's down. The panel's quick menu (before any pickup), the lever under the grid (the
/// frequencies, and the waterfall) and the grid's menu act once the touch is let go, and the marker readouts at the
/// top pick their marker as it goes down. So the window can wait to see whether a press anywhere but a pickup is a
/// click (a tap, sent as it's let go, which does what the touch would) or a drag (the window moved), and a press it
/// can't be sure of is the tinySA's.
public struct DragPickup: Equatable, Sendable {
  /// The firmware's distances, in the screen's pixels.
  public static let markerDistance = 20
  public static let triggerDistance = 10

  /// A marker's point on the screen, and the rows the shown traces are drawn in at its column (the firmware measures
  /// from each shown trace's point there, not only from the marker's own trace).
  public struct MarkerPoint: Equatable, Sendable {
    public var x: Int
    public var rows: [Int]
    /// Its number, when a `marker` list gave it; nil for one seen only by its symbol.
    public var number: Int?
  }

  /// A stretch of the trigger line: its row and columns (one across the graph, or one a band in MULTI BAND).
  public struct TriggerLine: Equatable, Sendable {
    public var y: Int
    public var columns: ClosedRange<Int>
  }

  /// What a press picks up.
  public enum Pickup: Equatable, Sendable {
    case marker
    case trigger
  }

  /// The screen's size, and the columns right of the panel, where a press can pick something up (the panel's quick
  /// menu takes a press there first).
  public var width: Int
  public var height: Int
  public var columns: ClosedRange<Int>
  public var markers: [MarkerPoint]
  public var triggerLines: [TriggerLine]

  /// The markers seen on `screen` (their symbols: `Graph.markerSymbols`), those `listed` by the tinySA too, each at its
  /// point (`index`), over `points` sweep points; the trigger line where it's drawn. Nil without a graph to find.
  ///
  /// Outside MULTI BAND (`multiBand`, as the panel last read said it) there's one trigger line, and the firmware picks
  /// it up by the press's row alone (`search_nearest_trigger`), so a row where it shows counts across the whole graph,
  /// where a trace covers it too. In MULTI BAND each band's line counts only over its band, where it's drawn.
  public init?(screen: Snapshot, listed: [Listed] = [], points: Int? = nil, multiBand: Bool = false) {
    guard let graph = Graph.find(on: screen) else { return nil }
    width = screen.width
    height = screen.height
    columns = graph.left...max(graph.left, screen.width - 1)
    // The plate's corner to the column of the point under its tip (the firmware draws the symbol 5 columns left of its
    // point on a tinySA Ultra, 3 on a tinySA, the plate inside a border on the Ultra), and to the point's row.
    let (tipX, tipY) = screen.width >= 480 ? (4, 13) : (3, 10)
    var seen = graph.markerSymbols(on: screen, colour: AnalyzerMarkers.isMarkerColour).map { corner in
      MarkerPoint(x: corner.x + tipX, rows: [corner.y + tipY], number: nil)
    }
    let width = screen.width - graph.left
    let count = max(points ?? width, 2)
    for marker in listed {
      let x = graph.left + (marker.index * width + (count - 1) / 2) / (count - 1)
      seen.append(MarkerPoint(x: min(x, screen.width - 1), rows: [], number: marker.number))
    }
    // The traces drawn in each marker's column: any trace's colour, or white where two cross, over the grid; and a
    // symbol's own point under its tip.
    markers = seen.map { point in
      var point = point
      point.rows += (0..<min(graph.bottom + 1, screen.height)).filter { y in
        Self.isTrace(screen.pixels[y * screen.width + point.x])
      }
      return point
    }
    let lines = Self.triggerLines(on: screen, graph: graph)
    let across = graph.left...max(graph.left, screen.width - 1)
    triggerLines = multiBand ? lines : Set(lines.map(\.y)).sorted().map { TriggerLine(y: $0, columns: across) }
  }

  /// A marker the tinySA lists: its number and its point (`marker`'s "1 449 22 5.60e+01": number, point, Hz, level).
  public struct Listed: Equatable, Sendable {
    public var number: Int
    public var index: Int

    public init(number: Int, index: Int) {
      self.number = number
      self.index = index
    }

    /// The markers a `marker` reply lists; nil for one with any other line in it (a refusal, a usage).
    public static func from(_ reply: String) -> [Listed]? {
      var listed: [Listed] = []
      for line in reply.split(whereSeparator: \.isNewline) {
        let words = line.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { continue }
        guard words.count >= 4, let n = Int(words[0]), (1...AnalyzerMarkers.count).contains(n),
          let index = Int(words[1]), index >= 0
        else { return nil }
        listed.append(Listed(number: n, index: index))
      }
      return listed
    }
  }

  /// A press at the screen's pixel `x`, `y`: what it picks up, or nil where nothing follows the touch while it's down.
  public func pickup(x: Int, y: Int) -> Pickup? {
    guard columns.contains(x) else { return nil }
    let reach = Self.markerDistance * Self.markerDistance
    for marker in markers where abs(marker.x - x) < Self.markerDistance {
      let dx = marker.x - x
      // A symbol seen whose column shows no trace (its trace drawn off the grid): its point under the plate's tip, at
      // least, counts.
      if marker.rows.contains(where: { dx * dx + ($0 - y) * ($0 - y) < reach }) { return .marker }
    }
    for line in triggerLines where line.columns.contains(x) {
      // The firmware's test: the line's row plus 10, less the press's row, from 0 up to 20 (not 20).
      let offset = line.y + Self.triggerDistance - y
      if offset >= 0, offset < 2 * Self.triggerDistance { return .trigger }
    }
    return nil
  }

  /// Whether a press there waits to be a click or a drag: on the screen, picking nothing up.
  public func waits(x: Int, y: Int) -> Bool {
    (0..<width).contains(x) && (0..<height).contains(y) && pickup(x: x, y: y) == nil
  }

  /// The marker the tinySA picks up with a press at `x`, `y`, as its firmware chooses: the listed one with a shown
  /// trace's point nearest, within 20 pixels; nil when none listed is.
  public func pickedUp(x: Int, y: Int) -> Int? {
    guard columns.contains(x) else { return nil }
    var best: (number: Int, distance: Int)?
    for marker in markers {
      guard let number = marker.number else { continue }
      let dx = marker.x - x
      for row in marker.rows {
        let distance = dx * dx + (row - y) * (row - y)
        if distance < Self.markerDistance * Self.markerDistance, distance < best?.distance ?? .max {
          best = (number, distance)
        }
      }
    }
    return best?.number
  }

  /// The listed marker a drag ended at, let go at the column `x`: the firmware moves the marker it picked up to the
  /// point under the touch, so one further away than it picks up from wasn't dragged. None is there when the tinySA
  /// didn't follow a quick drag, and the nearest marker, wherever it was, was then kept as the person's own.
  public func dragged(to x: Int) -> Int? {
    let near = markers.filter { $0.number != nil && abs($0.x - x) < Self.markerDistance }
    return near.min { abs($0.x - x) < abs($1.x - x) }?.number
  }

  /// A trace's colour (bright and strong: yellow, green, magenta, red), or white where traces cross; not the trigger
  /// line's blue.
  static func isTrace(_ pixel: UInt32) -> Bool {
    if Graph.isWhite(pixel) { return true }
    guard AnalyzerMarkers.isMarkerColour(pixel) else { return false }
    return !isTriggerBlue(pixel)
  }

  /// The trigger line's blue (`LCD_TRIGGER_COLOR`, RGB565 0, 0, 255).
  static func isTriggerBlue(_ pixel: UInt32) -> Bool {
    let (r, g, b) = Snapshot.rgb(pixel)
    return r < 0x40 && g < 0x40 && b >= 0xC0
  }

  /// The trigger line's stretches on the grid: rows with 16 or more of its blue pixels in a row (traces drawn over it
  /// leave gaps, bridged up to 6 pixels).
  static func triggerLines(on screen: Snapshot, graph: Graph) -> [TriggerLine] {
    var lines: [TriggerLine] = []
    for y in max(graph.top, 0)..<min(graph.bottom + 1, screen.height) {
      var start: Int?
      var last = -100
      func close() {
        if let start, last - start + 1 >= 16 { lines.append(TriggerLine(y: y, columns: start...last)) }
        start = nil
      }
      for x in graph.left..<screen.width where isTriggerBlue(screen.pixels[y * screen.width + x]) {
        if x - last > 6 { close() }
        if start == nil { start = x }
        last = x
      }
      close()
    }
    return lines
  }
}
