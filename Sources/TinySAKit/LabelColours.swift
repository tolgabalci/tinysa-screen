import CoreGraphics
import Foundation

/// How two colours stand against each other, for choosing ones that read.
public enum Contrast {
  public typealias RGB = LightPicture.RGB

  /// WCAG's relative luminance, from 0 (black) to 1 (white).
  public static func luminance(_ c: RGB) -> Double {
    func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
  }

  /// From 1 (the same) to 21 (black on white).
  public static func ratio(_ one: RGB, _ other: RGB) -> Double {
    let (a, b) = (luminance(one), luminance(other))
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  /// `colour` as it is where it stands `least` to 1 against `surface`, or else as little towards black (on a light
  /// surface) or white (on a dark one) as gets it there.
  public static func legible(_ colour: RGB, on surface: RGB, ratio least: Double = 3) -> RGB {
    guard ratio(colour, surface) < least else { return colour }
    let towards: Double = luminance(surface) > 0.18 ? 0 : 1
    func mixed(_ amount: Double) -> RGB {
      func part(_ value: Double) -> Double { value + (towards - value) * amount }
      return (part(colour.r), part(colour.g), part(colour.b))
    }
    var (low, high): (Double, Double) = (0, 1)
    for _ in 0..<12 {
      let middle = (low + high) / 2
      if ratio(mixed(middle), surface) < least { low = middle } else { high = middle }
    }
    return mixed(high)
  }
}

/// The colours of the light peak labels and Box, the window's (the app's `LabelLook.light`) and a light GIF's
/// (`PeakPicture`): black words on white that lets the traces, the grid and what's behind the window show through a
/// little, white at 60%, with edges and arrows at three quarters of their strength. Black words stand 7 to 1 or more on
/// that over anything. Their wash is stronger than the dark labels', since a tint over white is paler than over black: at
/// 85% a new label stands as far from the rest as it does in the dark look in most of the theme colours, and black words
/// still have 4.5 to 1 on each of them (4.6 on Purple, the least).
public enum LabelColours {
  public typealias RGB = LightPicture.RGB

  public static let words: RGB = (0, 0, 0)
  public static let fill: RGB = (1, 1, 1)
  public static let fillOpacity = 0.6
  public static let washStrength = 0.85
  public static let edgeStrength = 0.75
  public static let arrowStrength = 0.75

  /// A label's edge and its arrow: their colours and how opaque they are. An arrow has a colour of its own, what the
  /// edge would show on the sheet at its full strength: in the window its light glow is under the arrow too, and seen
  /// through it made the arrow paler than the edge it starts at.
  public struct Mark {
    public var edge: RGB
    public var edgeOpacity: Double
    public var arrow: RGB
    public var arrowOpacity: Double
  }

  /// The edge and the arrow in the labels' `color`: taken to 3 to 1 against the sheet first, as translucent as that
  /// allows, and one too bright for it even when solid (yellow, cyan) as little darker as gets it there. Then as strong
  /// as `edgeStrength` and `arrowStrength` have them, so every colour is softened alike. What stands against the sheet
  /// stands against white too.
  public static func mark(_ color: RGB) -> Mark {
    func made(_ edge: RGB, _ opacity: Double, arrow: RGB) -> Mark {
      Mark(edge: edge, edgeOpacity: opacity * edgeStrength, arrow: arrow, arrowOpacity: arrowStrength)
    }
    for opacity in [0.8, 0.85, 0.9, 0.95] {
      let seen = blended(LightPicture.sheet, opacity, color)
      if Contrast.ratio(seen, LightPicture.sheet) >= 3 { return made(color, opacity, arrow: seen) }
    }
    let legible = Contrast.legible(color, on: LightPicture.sheet)
    return made(legible, 1, arrow: legible)
  }

  /// A label's background with the wash in `theme` at `strength` (0 none, 1 its fullest), and how opaque: over the fill,
  /// solid at the fullest, so the words read the same whatever is under the label.
  public static func background(washed strength: Double, in theme: RGB) -> (color: RGB, opacity: Double) {
    let s = min(max(strength, 0), 1)
    let a = washStrength * s
    guard a > 0 else { return (fill, fillOpacity) }
    func part(_ under: Double, _ value: Double) -> Double { under + (value - under) * a }
    return (
      (part(fill.r, theme.r), part(fill.g, theme.g), part(fill.b, theme.b)), fillOpacity + (1 - fillOpacity) * s
    )
  }

  /// `over` laid on `under` at `amount`, mixed as AppKit's `NSColor.blended(withFraction:of:)` mixes two colours, in the
  /// generic RGB space.
  static func blended(_ under: RGB, _ amount: Double, _ over: RGB) -> RGB {
    guard let generic = CGColorSpace(name: "kCGColorSpaceGenericRGB" as CFString),
      let srgb = CGColorSpace(name: CGColorSpace.sRGB)
    else { return under }
    func converted(_ c: RGB, _ from: CGColorSpace, _ to: CGColorSpace) -> RGB? {
      guard
        let parts = CGColor(colorSpace: from, components: [c.r, c.g, c.b, 1])?
          .converted(to: to, intent: .defaultIntent, options: nil)?.components, parts.count >= 3
      else { return nil }
      return (Double(parts[0]), Double(parts[1]), Double(parts[2]))
    }
    guard let a = converted(under, srgb, generic), let b = converted(over, srgb, generic) else { return under }
    func part(_ x: Double, _ y: Double) -> Double { x * (1 - amount) + y * amount }
    return converted((part(a.r, b.r), part(a.g, b.g), part(a.b, b.b)), generic, srgb) ?? under
  }
}
