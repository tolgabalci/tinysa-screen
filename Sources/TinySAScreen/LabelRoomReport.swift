import CoreGraphics
import TinySAKit

extension PeakOverlay {
  /// What a layout of the labels tells the Ref level hold (`ReferenceHold.LabelRoom.of`): each labelled peak's level
  /// and top row, the screen's pixels its whole label and gap take (`sizes`, in the picture's points at `scale`), and
  /// whether it was placed whole. Nil with no label near the graph's top.
  static func labelRoom(
    _ state: PeakHold.State, sizes: [[CGSize]], forms: [PeakLabels.Form], places: [PeakLabels.Place], scale: CGFloat
  ) -> ReferenceHold.LabelRoom? {
    let graph = state.graph
    guard scale > 0, graph.gridRows.count > 1 else { return nil }
    let labels = state.peaks.indices.compactMap { k -> (level: Double, peakRow: Int, wholeRows: Int, whole: Bool)? in
      guard let level = state.peaks[k].level, k < sizes.count, k < forms.count, k < places.count,
        let whole = sizes[k].first
      else { return nil }
      let rows = Int((Double(whole.height) / Double(scale)).rounded(.up)) + PeakLabels.labelGap
      return (level, state.peaks[k].row, rows, forms[k] == .full && places[k].rect != .zero)
    }
    return ReferenceHold.LabelRoom.of(labels, graphTop: graph.top, divisionRows: graph.gridRows[1] - graph.gridRows[0])
  }
}
