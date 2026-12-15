import CoreGraphics
import TinySAKit

extension PeakOverlay {
  /// What a layout of the labels tells the Ref level hold (`ReferenceHold.LabelRoom.of`): each labelled peak's level
  /// and top row, the screen's pixels its whole label and gap take (`sizes`, in the picture's points at `scale`), and
  /// whether it's pressed for room at the top by the layout's own rule (`PeakLabels.pressedAtTop`, with `tops`, the
  /// peaks' tops in the same points). Nil with no label near the graph's top.
  static func labelRoom(
    _ state: PeakHold.State, sizes: [[CGSize]], forms: [PeakLabels.Form], places: [PeakLabels.Place],
    tops: [CGPoint], scale: CGFloat
  ) -> ReferenceHold.LabelRoom? {
    let graph = state.graph
    guard scale > 0, graph.gridRows.count > 1 else { return nil }
    let bounds = CGRect(
      x: CGFloat(graph.left) * scale, y: CGFloat(graph.top) * scale, width: CGFloat(graph.right - graph.left) * scale,
      height: CGFloat(graph.bottom - graph.top) * scale)
    let pressed = Set(
      PeakLabels.pressedAtTop(
        zip(places, forms).map { (place: $0, form: $1) }, wholes: sizes.map { $0.first ?? .zero }, tops: tops,
        within: bounds, gap: CGFloat(PeakLabels.labelGap) * scale))
    let labels = state.peaks.indices.compactMap { k -> (level: Double, peakRow: Int, wholeRows: Int, pressed: Bool)? in
      guard let level = state.peaks[k].level, k < sizes.count, let whole = sizes[k].first else { return nil }
      let rows = Int((Double(whole.height) / Double(scale)).rounded(.up)) + PeakLabels.labelGap
      return (level, state.peaks[k].row, rows, pressed.contains(k))
    }
    return ReferenceHold.LabelRoom.of(labels, graphTop: graph.top, divisionRows: graph.gridRows[1] - graph.gridRows[0])
  }
}
