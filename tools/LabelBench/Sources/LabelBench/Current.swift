import CoreGraphics
import Foundation
import TinySAKit

/// M0: the layout as it ships on the reviewer's head (5ab2d2c7), called as `PeakPicture.place` calls it.
final class Current: LayoutMethod {
  let name = "M0-current"
  static let forms: [PeakLabels.Form] = [.full, .compact, .unit, .tag]

  func layout(_ input: LayoutInput) -> LayoutOutput {
    var gone = Set<Int>()
    let formed = PeakLabels.place(
      forms: input.sizes, Self.forms, at: input.tops, order: input.order, within: input.bounds, gap: input.gap,
      trace: input.trace, previous: input.previous, previousForms: input.previousForms.map { $0.map { Self.forms[$0] } },
      others: input.others, words: input.words,
      around: input.taken.map { PeakLabels.Taken(rect: $0.rect, arrow: $0.arrow, line: $0.line) },
      givingWay: { gone = $0 })
    return LayoutOutput(
      placed: formed.map { Placed(rect: $0.place.rect, start: $0.place.arrowStart, form: $0.form.rawValue) }, gone: gone)
  }
}
