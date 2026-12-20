import AppKit
import TinySAKit

/// How the window draws its peaks' labels and the Box of readouts: white words on black, or, in the app's own look
/// while the window is light, black words on white. Every colour that differs is a value here, and nothing else does:
/// the labels' sizes, places and states are the same in both (`PeakOverlay`), so changing the theme with labels on the
/// screen moves none of them.
/// Recordings, GIFs and screenshots have no part in it: they lie on the analyzer's own black picture, and
/// `PeakPicture` draws their labels in the dark form whatever the window has.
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
  /// What the labels lie on: an edge and an arrow are judged against it (`mark`).
  var sheet: NSColor

  static let dark = LabelLook(
    light: false, words: .white, fill: .black, fillOpacity: 0.72, washStrength: PeakOverlay.washStrength, sheet: .black)

  /// The light labels, on `sheet`. Their white is more opaque than the dark labels' black: at 72% it came out grey over
  /// the grey sheet. Their wash is stronger, since a tint over white is paler than over black: at 85% a new label
  /// stands as far from the rest as it does in the dark look in most of the theme colours, and black words still have
  /// 4.5 to 1 on each of them (4.6 on Purple, the least).
  static func light(on sheet: NSColor) -> LabelLook {
    LabelLook(light: true, words: .black, fill: .white, fillOpacity: 0.9, washStrength: 0.85, sheet: sheet)
  }

  /// The light look's labels, on its sheet under the picture as a grey: the Mac's light material under the wash of
  /// black (`Frost`). What's behind the window moves it a little, and Reduce transparency makes it lighter (125).
  static let light = light(on: NSColor(srgbRed: 103 / 255, green: 103 / 255, blue: 103 / 255, alpha: 1))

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
    if light, let fill = fill.usingColorSpace(.sRGB) {
      // Over the fill, solid at the fullest, so the words read the same whatever is under the label.
      func part(_ under: CGFloat, _ value: CGFloat) -> CGFloat { under + (value - under) * a }
      return NSColor(
        srgbRed: part(fill.redComponent, theme.redComponent), green: part(fill.greenComponent, theme.greenComponent),
        blue: part(fill.blueComponent, theme.blueComponent), alpha: fillOpacity + (1 - fillOpacity) * s
      ).cgColor
    }
    // Drawn over black, a colour shows as its components times its alpha: the theme colour times `a` there.
    let alpha = fillOpacity + (1 - fillOpacity) * a
    return NSColor(
      srgbRed: theme.redComponent * a / alpha, green: theme.greenComponent * a / alpha,
      blue: theme.blueComponent * a / alpha, alpha: alpha
    ).cgColor
  }

  /// A label's edge and its arrow: their colour, how opaque they are, and the soft glow around the arrow that keeps
  /// it apart from what it crosses. An arrow in a white glow is `solid`, the colour the edge shows on the sheet: the
  /// glow is under the arrow too, and seen through it made the arrow paler than the edge it starts at.
  struct Mark: Equatable {
    var color: NSColor
    var opacity: CGFloat
    var halo: NSColor
    var solid: NSColor?

    var arrow: (color: NSColor, opacity: CGFloat) { solid.map { ($0, 1) } ?? (color, opacity) }
  }

  /// The edge and the arrow in the labels' `color`. On black, as a GIF has them (`PeakLook.Color.markAlpha`). In the
  /// light look they lie between the sheet and the label's fill, and need 3 to 1 against one of the two.
  /// On a grey sheet a bright colour (yellow, cyan) has it against the grey, its arrow in a dark glow as on black, and
  /// the others against the white, their arrows in a white glow, a colour with too little there (green) taken a little
  /// darker. On a sheet as light as the fill the edge alone gives a label its shape, so every colour has to stand
  /// against the fill, the bright ones taken darker too.
  func mark(_ color: NSColor) -> Mark {
    guard light else {
      return Mark(color: color, opacity: CGFloat(PeakColor.look(color).markAlpha), halo: .black)
    }
    guard let own = color.usingColorSpace(.sRGB) else { return Mark(color: color, opacity: 1, halo: fill) }
    func seen(_ color: NSColor, _ opacity: CGFloat) -> NSColor {
      sheet.blended(withFraction: opacity, of: color) ?? color
    }
    let opacities: [CGFloat] = [0.8, 0.85, 0.9, 0.95, 1]
    if Look.contrast(sheet, fill) >= 3 {
      for opacity in opacities where Look.contrast(seen(own, opacity), sheet) >= 3 {
        return Mark(color: own, opacity: opacity, halo: .black)
      }
    }
    for color in [own, Look.legible(own, on: fill).usingColorSpace(.sRGB) ?? own] {
      for opacity in opacities where Look.contrast(seen(color, opacity), fill) >= 3 {
        return Mark(color: color, opacity: opacity, halo: fill, solid: seen(color, opacity))
      }
    }
    let darkest = Look.legible(own, on: fill).usingColorSpace(.sRGB) ?? own
    return Mark(color: darkest, opacity: 1, halo: fill, solid: darkest)
  }
}
