import AppKit
import TinySAKit

/// How the window draws its peaks' labels and the Box of readouts: white words on black, or, in the app's own look
/// while the window is light, black words on white. Their sizes, their places and their states are the same in both
/// (`PeakOverlay`), and only the colours differ, so changing the theme with labels on the screen moves none of them.
/// Recordings, GIFs and screenshots have no part in it: they lie on the analyzer's own black picture, and
/// `PeakPicture` draws their labels in the dark form whatever the window has.
struct LabelLook: Equatable {
  private(set) var light: Bool

  static let dark = LabelLook(light: false)
  static let light = LabelLook(light: true)

  /// The window's: light only where the picture's black is clear over the app's own frosted sheet and the window is
  /// light. Liquid Glass's window is always dark, and a picture that keeps its black has the dark labels.
  static func of(_ appearance: NSAppearance, blackIsClear: Bool, glass: Bool) -> LabelLook {
    blackIsClear && !glass && !Look.isDark(appearance) ? .light : .dark
  }

  /// The words on a label's or the Box's own background. On a label added by hand, filled in the labels' colour,
  /// they're black or white as reads better there (`PeakColor.words(on:)`).
  var words: NSColor { light ? .black : .white }

  /// How opaque the background is at rest. In the light look more than in the dark one: the light sheet under it is a
  /// mid grey, and white at the dark look's 72% came out as another grey.
  var ground: CGFloat { light ? 0.9 : 0.72 }

  /// The background at rest.
  var background: NSColor { NSColor(white: light ? 1 : 0, alpha: ground) }

  /// How strong the theme colour is over the background at the wash's fullest. More in the light look, where a tint
  /// over white is paler than the same tint over black: at 85% a new label stands as far from the rest as it does in
  /// the dark look in most of the theme colours, and black words still have 4.5 to 1 on each of them (4.6 on Purple, the
  /// least).
  var washStrength: CGFloat { light ? 0.85 : PeakOverlay.washStrength }

  /// A label's background with the wash in `theme` at `strength` (0 none, 1 its fullest).
  func background(washed strength: Double, in theme: NSColor) -> CGColor {
    let s = CGFloat(min(max(strength, 0), 1))
    let a = washStrength * s
    guard a > 0, let theme = theme.usingColorSpace(.sRGB) else { return background.cgColor }
    if light {
      // Over white, solid at the fullest, so the words read the same whatever is under the label.
      func part(_ value: CGFloat) -> CGFloat { 1 + (value - 1) * a }
      return NSColor(
        srgbRed: part(theme.redComponent), green: part(theme.greenComponent), blue: part(theme.blueComponent),
        alpha: ground + (1 - ground) * s
      ).cgColor
    }
    // Drawn over black, a colour shows as its components times its alpha: the theme colour times `a` there.
    let alpha = ground + (1 - ground) * a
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

  /// The light look's sheet under the picture, as a grey: the Mac's light material under the wash of black
  /// (`Frost`). What's behind the window moves it a little, and Reduce transparency makes it lighter (125).
  static let sheet = NSColor(srgbRed: 103 / 255, green: 103 / 255, blue: 103 / 255, alpha: 1)

  /// The edge and the arrow in the labels' `color`. On black, as a GIF has them (`PeakLook.Color.markAlpha`). On the
  /// light look's grey sheet they lie between the grey and the label's white, and need 3 to 1 against one of the two:
  /// a bright colour (yellow, cyan) has it against the grey, its arrow in a dark halo as on black; the others have it
  /// against white, their arrows in a white halo, a colour with too little there (green) taken a little darker.
  func mark(_ color: NSColor) -> Mark {
    guard light else {
      return Mark(color: color, opacity: CGFloat(PeakColor.look(color).markAlpha), halo: .black)
    }
    guard let own = color.usingColorSpace(.sRGB) else { return Mark(color: color, opacity: 1, halo: .white) }
    func seen(_ color: NSColor, _ opacity: CGFloat) -> NSColor {
      Self.sheet.blended(withFraction: opacity, of: color) ?? color
    }
    for opacity in [0.8, 0.85, 0.9, 0.95, 1] as [CGFloat] where Look.contrast(seen(own, opacity), Self.sheet) >= 3 {
      return Mark(color: own, opacity: opacity, halo: .black)
    }
    let against =
      Look.contrast(seen(own, 0.8), .white) >= 3
      ? own : Look.legible(own, on: .white).usingColorSpace(.sRGB) ?? own
    return Mark(color: against, opacity: 0.8, halo: .white, solid: seen(against, 0.8))
  }
}
