import Foundation

/// The scene Peaks › Custom Labels… pictures: part of a tinySA's graph with two peaks on the held line, the higher
/// labelled by Peak hold, the lower with a custom label (by hand), and the analyzer's grid under them.
public enum CustomLabelExample {
  /// The hold as the window would have it, the screen under it, and where the pointer goes: the custom label's peak.
  public static func scene() -> (state: PeakHold.State, screen: Snapshot, pointer: (column: Int, row: Int)) {
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let floor = 200
    let shape: [(column: Int, row: Int)] = [(150, 70), (330, 130)]
    var rows: [Int?] = []
    for column in graph.left..<graph.right {
      var row = floor + (column % 7 == 0 ? 1 : 0)
      for peak in shape {
        let distance = abs(column - peak.column)
        if distance < 12 { row = min(row, peak.row + distance * (floor - peak.row) / 12) }
      }
      rows.append(row)
    }
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let peaks = shape.enumerated().map { i, top in
      PeakHold.Peak(
        number: i + 1, column: top.column, row: top.row, frequency: scale.frequency(column: top.column, of: graph),
        level: scale.level(atRow: Double(top.row)), time: start.addingTimeInterval(Double(i) * 7), byHand: i == 1)
    }
    let state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: peaks, since: start, window: 60)

    var screen = Snapshot(width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
    for y in graph.gridRows {
      for x in stride(from: graph.left, to: graph.right, by: 2) { screen.pixels[y * 480 + x] = grey }
    }
    for x in stride(from: graph.left, to: graph.right, by: 45) {
      for y in stride(from: 0, through: 240, by: 2) { screen.pixels[y * 480 + x] = grey }
    }
    return (state, screen, shape[1])
  }
}
