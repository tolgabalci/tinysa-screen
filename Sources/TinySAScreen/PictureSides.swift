import CoreGraphics

/// The room kept at the left and right of the analyzer's picture in the window, the same in every look: the gap seen
/// between the window's left edge and the picture is the gap seen at its right, to the window's edge or, while the side
/// list shows, to the list's words. The list keeps room of its own before its words, and that counts.
///
/// The least gap is fixed in points. Room to spare across the window goes half to each side, so the two gaps stay the
/// same. Recordings, GIFs and screenshots are the analyzer's own pictures and have none of it.
struct PictureSides: Equatable {
  /// The least gap in the window, in points: the analyzer's words begin at the picture's very edge.
  static let least: CGFloat = 20

  /// The gap at each side where the picture takes all the width it can.
  let gap: CGFloat
  /// How much of the right gap is past the picture's view: the side list's room before its words.
  let beyond: CGFloat

  /// No room kept: a view that's the picture's alone.
  static let none = PictureSides(gap: 0, beyond: 0)

  /// The window's: `list`, the side list's room before its words while it shows, 0 while it's hidden.
  static func window(list: CGFloat) -> PictureSides { PictureSides(gap: max(least, list), beyond: list) }

  private init(gap: CGFloat, beyond: CGFloat) { (self.gap, self.beyond) = (gap, beyond) }

  /// What the two sides take of the picture's view at least.
  var width: CGFloat { 2 * gap - beyond }

  /// Where the picture can go in a view of `size`: the picture centred in it has the same gap at both sides.
  func area(in size: CGSize) -> CGRect {
    CGRect(x: gap, y: 0, width: max(1, size.width - width), height: size.height)
  }
}
