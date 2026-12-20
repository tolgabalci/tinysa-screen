import AppKit
import TinySAKit

/// `LightPicture`'s colours for what AppKit draws: the held line, the dots on the Trace buttons.
extension LightPicture {
  /// The same for a colour of the app's own on the picture: the held line.
  static func ink(_ color: NSColor) -> NSColor {
    guard let c = color.usingColorSpace(.sRGB) else { return color }
    return nsColor(ink(rgb(c)), alpha: c.alphaComponent)
  }

  /// The parts of a colour that's in sRGB already.
  static func rgb(_ c: NSColor) -> RGB {
    (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
  }

  static func nsColor(_ c: RGB, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: alpha)
  }
}
