import AppKit
import TinySAKit

/// How the window draws its peaks' labels and the Box of readouts: white words on black, or, in the app's own look
/// while the window is light, black words on white. Every colour that differs is a value here, and nothing else does:
/// the labels' sizes, places and states are the same in both (`PeakOverlay`), so changing the theme with labels on the
/// screen moves none of them.
/// A GIF's or a screenshot's labels are `PeakPicture`'s, light or dark as it's made, whatever the window has. The light
/// ones' colours are in one place for both, `LabelColours`.
struct LabelLook: Equatable {
  /// Whether the labels are the light ones.
  var light: Bool
  /// The words on a label's or the Box's own background. On a label added by hand, filled in the labels' colour,
  /// they're black or white as reads better there (`PeakColor.words(on:)`).
  var words: NSColor
  /// The background, and how opaque it is at rest.
  var fill: NSColor
  var fillOpacity: CGFloat
  /// How strong the theme colour is over the background at a new label's wash's fullest.
  var washStrength: CGFloat
  /// How strong an edge and an arrow are, of what `mark` works out for their colour: less lets more show through.
  var edgeStrength: CGFloat
  var arrowStrength: CGFloat
  /// What the labels lie on: an edge's and an arrow's colours are worked out against it (`mark`).
  var sheet: NSColor
  /// The soft glow around the held line, the rings and the arrows, which keeps them apart from what they cross.
  var halo: NSColor

  static let dark = LabelLook(
    light: false, words: .white, fill: .black, fillOpacity: 0.72, washStrength: PeakOverlay.washStrength,
    edgeStrength: 1, arrowStrength: 1, sheet: .black, halo: .black)

  /// The light labels (`LabelColours`).
  static let light = LabelLook(
    light: true, words: .black, fill: .white, fillOpacity: LabelColours.fillOpacity,
    washStrength: LabelColours.washStrength, edgeStrength: LabelColours.edgeStrength,
    arrowStrength: LabelColours.arrowStrength, sheet: Frost.lightSheet, halo: .white)

  /// The held line and its tags in `color`: as chosen on black, and in the light look as a trace of that colour is
  /// there (`LightPicture`).
  func line(_ color: NSColor) -> NSColor { light ? LightPicture.ink(color) : color }

  /// The circle around a side list row's peak in `color`: as it is, or where it would be too pale on the light sheet,
  /// darker, as a label's edge is.
  func ring(_ color: NSColor) -> NSColor { light ? mark(color).color : color }

  /// The window's: light only where the picture's black is clear over the app's own frosted sheet and the window is
  /// light. Liquid Glass's window is always dark, and a picture that keeps its black has the dark labels.
  static func of(_ appearance: NSAppearance, blackIsClear: Bool, glass: Bool) -> LabelLook {
    blackIsClear && !glass && !Look.isDark(appearance) ? .light : .dark
  }

  /// The background at rest.
  var background: NSColor { fill.withAlphaComponent(fillOpacity) }

  /// A label's background with the wash in `theme` at `strength` (0 none, 1 its fullest).
  func background(washed strength: Double, in theme: NSColor) -> CGColor {
    let s = CGFloat(min(max(strength, 0), 1))
    let a = washStrength * s
    guard a > 0, let theme = theme.usingColorSpace(.sRGB) else { return background.cgColor }
    if light {
      let washed = LabelColours.background(washed: Double(s), in: LightPicture.rgb(theme))
      return LightPicture.nsColor(washed.color, alpha: CGFloat(washed.opacity)).cgColor
    }
    // Drawn over black, a colour shows as its components times its alpha: the theme colour times `a` there.
    let alpha = fillOpacity + (1 - fillOpacity) * a
    return NSColor(
      srgbRed: theme.redComponent * a / alpha, green: theme.greenComponent * a / alpha,
      blue: theme.blueComponent * a / alpha, alpha: alpha
    ).cgColor
  }

  /// A label's edge and its arrow: their colours and how opaque they are. In the light look an arrow has a colour of its
  /// own (`LabelColours.Mark`).
  struct Mark: Equatable {
    var color: NSColor
    var opacity: CGFloat
    var arrowColor: NSColor
    var arrowOpacity: CGFloat
  }

  /// The edge and the arrow in the labels' `color`, as a GIF has them: on black, `PeakLook.Color.markAlpha`'s, and on a
  /// light sheet `LabelColours.mark`'s.
  func mark(_ color: NSColor) -> Mark {
    guard light, let own = color.usingColorSpace(.sRGB) else {
      let opacity = light ? 1 : CGFloat(PeakColor.look(color).markAlpha)
      return Mark(
        color: color, opacity: opacity * edgeStrength, arrowColor: color, arrowOpacity: opacity * arrowStrength)
    }
    let mark = LabelColours.mark(LightPicture.rgb(own))
    return Mark(
      color: LightPicture.nsColor(mark.edge), opacity: CGFloat(mark.edgeOpacity),
      arrowColor: LightPicture.nsColor(mark.arrow), arrowOpacity: CGFloat(mark.arrowOpacity))
  }
}
