import Foundation

/// Light or dark: how a GIF or a picture of the screen is drawn (`GIFOptions.theme`). Dark has the analyzer's own
/// colours. Light has the light window's (`LightPicture`, `LabelColours`), on its plain sheet.
public enum PictureTheme: String, CaseIterable, Hashable, Sendable {
  case dark, light
}

/// The analyzer's picture in light colours: on a very light grey sheet, the words black, the grid a light grey, each
/// trace darker in its own hue, and the waterfall from clear through blue to red. Here is what each colour becomes, and
/// `ScreenParts` says which parts of a screen take which.
/// The app's window has its picture so in its own look while it's light (`WindowPicture`, what's behind the window
/// showing through the sheet), and a light GIF or screenshot has it on the plain sheet (`Painter`). A recording keeps the
/// analyzer's own pictures, and the peaks and the labels are read from those.
public enum LightPicture {
  public typealias RGB = (r: Double, g: Double, b: Double)

  /// The light look's sheet with nothing showing through, a very light grey: this much of red, green and blue.
  public static let sheetLevel: UInt8 = 237
  /// The same as a colour.
  public static let sheet: RGB = (Double(sheetLevel) / 255, Double(sheetLevel) / 255, Double(sheetLevel) / 255)
  /// The analyzer's pixels darker than this in red, green and blue are its black: the sheet shows there.
  public static let blackFloor: UInt8 = 20

  // MARK: The colours

  public static func hex(_ v: UInt32) -> RGB {
    (Double(v >> 16 & 0xFF) / 255, Double(v >> 8 & 0xFF) / 255, Double(v & 0xFF) / 255)
  }

  /// Traces 1 to 4: gold for yellow, then green, magenta and red. Each stands 3 to 1 or more against the sheet at its
  /// darkest, over a nearly black page (204 of 255, the app's `Frost.wash`).
  public static let traces: [RGB] = [hex(0x966800), hex(0x0A831D), hex(0xC000C8), hex(0xD01818)]

  /// A colour of the analyzer's outside the waterfall, its menus and its keypads, as it's drawn on the light sheet.
  public static func ink(_ c: RGB) -> RGB {
    if max(c.r, c.g, c.b) - min(c.r, c.g, c.b) < 0.06 {
      func grey(_ v: Double) -> RGB { (v, v, v) }
      if c.r > 0.95 { return grey(0.07) }  // words, and where traces meet
      if c.r > 0.7 { return grey(0.36) }  // the levels at the graph's right edge
      if c.r > 0.4 { return grey(0.68) }  // the grid
      return grey(1 - c.r)
    }
    let lab = OKLab(c)
    let angle = atan2(lab.b, lab.a) * 180 / .pi
    switch angle < 0 ? angle + 360 : angle {
    case 10..<50: return traces[3]
    case 50..<95: return hex(0xB85000)  // the held line's orange
    case 95..<125: return traces[0]
    case 125..<165: return traces[1]
    case 180..<230: return hex(0x007AA3)  // the held line's cyan
    case 300..<350: return traces[2]
    default: return OKLab(l: 1.02 - lab.l, a: lab.a, b: lab.b).rgb  // its lightness turned over, its hue kept
    }
  }

  /// The waterfall's scale, from quiet (0) to the strongest (1): clear at the quietest, so the sheet and what's behind
  /// the window show there as they do through the graph, then more and more of a blue, solid from 0.5 on.
  private static let waterfallScale: [(at: Double, color: RGB, opacity: Double)] = [
    (0, hex(0x5A94D6), 0), (0.12, hex(0x5A94D6), 0.02), (0.24, hex(0x5A94D6), 0.08), (0.34, hex(0x5A94D6), 0.3),
    (0.5, hex(0x5A94D6), 1), (0.62, hex(0x1F4FA8), 1), (0.75, hex(0x6A2C91), 1), (0.88, hex(0xC22A5B), 1),
    (1, hex(0xD80000), 1),
  ]

  /// Where a colour is on the analyzer's own scale: dark blue, blue, light blue and white to 0.62, yellow at 0.75,
  /// then orange to red at 1. Nil for a colour that isn't on it: a word or a grid dot that reaches into the waterfall.
  public static func strength(_ c: RGB) -> Double? {
    guard c.r < 1 ? c.b > 0.45 && c.b >= c.g && c.g >= c.r : c.g >= c.b else { return nil }
    if c.b >= c.r { return 0.62 * min(1, max(0, c.r * 0.3 + c.g * 0.6 + (c.b - 0.5) * 0.25)) }
    return c.g > 0.98 ? 0.62 + 0.13 * (1 - c.b) : 0.75 + 0.25 * (1 - c.g)
  }

  /// A colour of the waterfall's, as it's drawn in light, and how opaque it is.
  public static func waterfall(_ c: RGB) -> (color: RGB, opacity: Double) {
    guard let t = strength(c) else { return (ink(c), 1) }
    let i = waterfallScale.dropFirst().firstIndex { $0.at >= t } ?? waterfallScale.count - 1
    let (p, q) = (waterfallScale[i - 1], waterfallScale[i])
    let f = max(0, min(1, (t - p.at) / (q.at - p.at)))
    func part(_ a: Double, _ b: Double) -> Double { a + (b - a) * f }
    return (
      (part(p.color.r, q.color.r), part(p.color.g, q.color.g), part(p.color.b, q.color.b)), part(p.opacity, q.opacity)
    )
  }

  // MARK: A picture

  /// What a colour is drawn in: as it is (a menu, a keypad), or in the light look's colours for the graph and its words,
  /// or for the waterfall.
  public enum Inks: UInt32 { case own, light, waterfall }

  /// A colour (red the lowest byte, then green and blue, and `Inks` the highest) in those inks, its opacity in the
  /// highest byte.
  public static func inked(_ key: UInt32) -> UInt32 {
    let c: RGB = (Double(key & 0xFF) / 255, Double(key >> 8 & 0xFF) / 255, Double(key >> 16 & 0xFF) / 255)
    var (out, opacity) = (c, 1.0)
    switch Inks(rawValue: key >> 24) {
    case .light: out = ink(c)
    case .waterfall: (out, opacity) = waterfall(c)
    default: return key | 0xFF00_0000
    }
    func byte(_ v: Double) -> UInt32 { UInt32((max(0, min(1, v)) * 255).rounded()) }
    return byte(out.r) | byte(out.g) << 8 | byte(out.b) << 16 | byte(opacity) << 24
  }

  /// Screens in light colours on the plain sheet, every pixel opaque: the light window with nothing behind it. Each
  /// colour is worked out once and kept for the next screen. One with too many colours to be the analyzer's screen, a
  /// photo a program feeds, keeps its own, as in the window (`WindowPicture`). Used from one thread at a time.
  public final class Painter {
    /// A colour and its inks (`inked`'s key), and its pixel on the sheet.
    private var table: [UInt32: UInt32] = [:]
    /// The most colours a screen of the analyzer's has, and many more.
    static let most = 2048

    public init() {}

    public func picture(of screen: Snapshot) -> Snapshot {
      var out = [UInt32](repeating: LightPicture.sheetPixel, count: screen.pixels.count)
      let floor = UInt32(LightPicture.blackFloor)
      screen.pixels.withUnsafeBufferPointer { pixels in
        out.withUnsafeMutableBufferPointer { out in
          ScreenParts(of: screen).eachRun(width: screen.width, height: screen.height) { range, inks in
            let part = inks.rawValue << 24
            var (last, lastOut) = (UInt32.max, UInt32(0))
            for i in range {
              let colour = UInt32(littleEndian: pixels[i]) & 0x00FF_FFFF
              if colour != last {
                last = colour
                let black =
                  inks != .own && colour & 0xFF < floor && colour >> 8 & 0xFF < floor && colour >> 16 & 0xFF < floor
                lastOut = black ? LightPicture.sheetPixel : self.pixel(colour | part)
              }
              out[i] = lastOut
            }
          }
        }
      }
      guard table.count < Self.most else {
        table = [:]
        return screen
      }
      return Snapshot(width: screen.width, height: screen.height, pixels: out)
    }

    private func pixel(_ key: UInt32) -> UInt32 {
      if let known = table[key] { return known }
      guard table.count < Painter.most else { return LightPicture.sheetPixel }  // given up, above
      let made = LightPicture.onSheet(LightPicture.inked(key))
      table[key] = made
      return made
    }
  }

  /// The plain sheet's pixel.
  static let sheetPixel = Snapshot.pixel(r: sheetLevel, g: sheetLevel, b: sheetLevel)

  /// A colour of `inked`'s over the plain sheet.
  private static func onSheet(_ colour: UInt32) -> UInt32 {
    let opacity = colour >> 24
    func part(_ shift: UInt32) -> UInt8 {
      UInt8(((colour >> shift & 0xFF) * opacity + UInt32(sheetLevel) * (255 - opacity) + 127) / 255)
    }
    return Snapshot.pixel(r: part(0), g: part(8), b: part(16))
  }

  /// A colour by its lightness and hue (OKLab), so one can change with the other kept.
  private struct OKLab {
    var l: Double
    var a: Double
    var b: Double

    init(l: Double, a: Double, b: Double) { (self.l, self.a, self.b) = (max(0, min(1, l)), a, b) }

    init(_ c: RGB) {
      func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
      let (r, g, b) = (linear(c.r), linear(c.g), linear(c.b))
      let x = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
      let y = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
      let z = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
      l = 0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z
      a = 1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z
      self.b = 0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z
    }

    /// The colour, as vivid as the screen can show it up to its own vividness.
    var rgb: RGB {
      func coded(_ v: Double) -> Double {
        let v = max(0, min(1, v))
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
      }
      for step in stride(from: 50, through: 0, by: -1) {
        let keep = Double(step) / 50
        let x = pow(l + 0.3963377774 * a * keep + 0.2158037573 * b * keep, 3)
        let y = pow(l - 0.1055613458 * a * keep - 0.0638541728 * b * keep, 3)
        let z = pow(l - 0.0894841775 * a * keep - 1.2914855480 * b * keep, 3)
        let red = 4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z
        let green = -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z
        let blue = -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z
        if step == 0 || (min(red, green, blue) > -0.002 && max(red, green, blue) < 1.002) {
          return (coded(red), coded(green), coded(blue))
        }
      }
      return (0, 0, 0)
    }
  }
}
