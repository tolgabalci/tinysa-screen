import AppKit

/// The window's look, in one place: neutral greys, controls with no outline that fill while the pointer is over them,
/// pressed or on, thin line icons the app draws itself (`LineIcon`), and the theme colour (`ThemeColor`) for what's on
/// or chosen: a button, a row, a switch, a checkmark. Each colour has a light and a dark value and follows the
/// appearance it's drawn in.
enum Look {
  /// `light` in the light appearances, `dark` in the dark ones.
  static func color(light: NSColor, dark: NSColor) -> NSColor {
    NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark]).map {
        [.darkAqua, .vibrantDark].contains($0)
      } == true ? dark : light
    }
  }

  private static func grey(_ white: CGFloat) -> NSColor { NSColor(srgbRed: white, green: white, blue: white, alpha: 1) }

  /// The ink, words and icons, this much seen: black on light, white on dark.
  static func ink(_ light: CGFloat, dark: CGFloat) -> NSColor {
    color(
      light: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: light),
      dark: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: dark))
  }

  // MARK: Words

  /// Words and icons.
  static let text = ink(0.9, dark: 0.93)
  /// Words that say less: a value beside its name, a shortcut, a column's head, a window behind.
  static let secondary = ink(0.6, dark: 0.57)
  /// A control that can't be used shows this much of its ink.
  static let dimmed: CGFloat = 0.35

  // MARK: Fills

  /// The pointer over a control.
  static let hover = ink(0.06, dark: 0.09)
  /// A control that is on, or the row chosen, in a window behind or out of reach. In front it has `accentFill`.
  static let on = ink(0.1, dark: 0.15)
  /// The pointer over a control that is on.
  static let onHover = ink(0.13, dark: 0.19)
  /// A control while it's pressed, or while its menu is open.
  static let pressed = ink(0.17, dark: 0.24)
  /// A control that is on, or the row chosen, in the window in front: the theme colour (`ThemeColor`), the Mac's
  /// own unless Settings › Appearance › Theme color says another. A little lighter under the pointer, darker while
  /// pressed.
  static func accentFill(hovering: Bool = false, pressed: Bool = false) -> NSColor {
    let accent = ThemeColor.color
    guard pressed || hovering, let plain = accent.usingColorSpace(.sRGB) else { return accent }
    return (pressed ? plain.blended(withFraction: 0.2, of: .black) : plain.blended(withFraction: 0.12, of: .white))
      ?? accent
  }
  /// Words and icons on the accent at full strength (a button that's on): dark on Yellow, white on the rest, as the
  /// system draws them (`ThemeColor.takesDarkWords`).
  static var onAccent: NSColor { ThemeColor.takesDarkWords ? darkOnAccent : onSelection }
  static let darkOnAccent = NSColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1)
  /// Words on a highlighted row, the theme colour's darker shade (`ThemeColor.selection`): white, as the system's.
  static let onSelection = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
  /// A highlighted row's fill: the theme colour's darker shade, a little lighter under the pointer, darker while
  /// pressed, as `accentFill` is.
  static func selectionFill(hovering: Bool = false, pressed: Bool = false) -> NSColor {
    let shade = ThemeColor.selection
    guard pressed || hovering, let plain = shade.usingColorSpace(.sRGB) else { return shade }
    return (pressed ? plain.blended(withFraction: 0.2, of: .black) : plain.blended(withFraction: 0.12, of: .white))
      ?? shade
  }
  /// A line between two parts.
  static let hairline = ink(0.1, dark: 0.1)
  /// A button that stands filled at rest (Settings' buttons, a stepper).
  static let button = ink(0.07, dark: 0.11)

  /// How much of the ink each state fills a control with, for those that reckon in numbers: off, the pointer over it,
  /// on, on with the pointer over it, pressed. Always in that order, so each tells from the next.
  static func fill(on: Bool, hovering: Bool, pressed: Bool, dark: Bool) -> CGFloat {
    if pressed { return dark ? 0.24 : 0.17 }
    if on { return hovering ? (dark ? 0.19 : 0.13) : (dark ? 0.15 : 0.1) }
    return hovering ? (dark ? 0.09 : 0.06) : 0
  }

  // MARK: Surfaces

  /// The window, behind its title bar and toolbar.
  static let window = color(light: grey(1), dark: grey(0.098))
  /// The panel beside the picture.
  static let panel = color(light: grey(0.98), dark: grey(0.122))
  /// A menu or a card standing over the window.
  static let raised = color(light: grey(1), dark: grey(0.188))

  // MARK: Colour, kept for what it says

  /// A checkmark, and a switch that's on: the theme colour, as every other option that's on (`ThemeColor`).
  static var checked: NSColor { ThemeColor.color }
  /// A menu's checkmark: the theme colour, taken towards the menu's ink until it stands 3 to 1 against the menu
  /// (`raised`). A switch is a filled shape and reads in any colour, where a mark is a thin line: yellow on a white
  /// menu stands 1.5 to 1, and the mark is all that says which item is on.
  static var checkmark: NSColor { legible(ThemeColor.color, on: raised) }

  /// A colour's luminance, as contrast is counted from (sRGB, in the appearance being drawn).
  static func luminance(_ colour: NSColor) -> CGFloat {
    guard let c = colour.usingColorSpace(.sRGB) else { return 0 }
    func linear(_ part: CGFloat) -> CGFloat { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
  }

  /// How two colours stand against each other, from 1 (the same) to 21 (black on white).
  static func contrast(_ one: NSColor, _ other: NSColor) -> CGFloat {
    let (a, b) = (luminance(one), luminance(other))
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  /// `colour` as it is where it stands `ratio` to 1 against `surface`, or else as little towards black (on a light
  /// surface) or white (on a dark one) as gets it there, in each appearance.
  static func legible(_ colour: NSColor, on surface: NSColor, ratio: CGFloat = 3) -> NSColor {
    NSColor(name: nil) { appearance in
      var result = colour
      appearance.performAsCurrentDrawingAppearance {
        guard let own = colour.usingColorSpace(.sRGB), contrast(own, surface) < ratio else { return }
        let towards: CGFloat = luminance(surface) > 0.18 ? 0 : 1
        func mixed(_ amount: CGFloat) -> NSColor {
          func part(_ value: CGFloat) -> CGFloat { value + (towards - value) * amount }
          return NSColor(
            srgbRed: part(own.redComponent), green: part(own.greenComponent), blue: part(own.blueComponent),
            alpha: own.alphaComponent)
        }
        var (low, high): (CGFloat, CGFloat) = (0, 1)
        for _ in 0..<12 {
          let middle = (low + high) / 2
          if contrast(mixed(middle), surface) < ratio { low = middle } else { high = middle }
        }
        result = mixed(high)
      }
      return result
    }
  }
  /// Recording, and what can't be undone.
  static let danger = color(
    light: NSColor(srgbRed: 0.784, green: 0.22, blue: 0.224, alpha: 1),
    dark: NSColor(srgbRed: 0.93, green: 0.36, blue: 0.35, alpha: 1))
  /// Paused, and a trace that isn't as it should be.
  static let warning = color(
    light: NSColor(srgbRed: 0.74, green: 0.32, blue: 0.106, alpha: 1),
    dark: NSColor(srgbRed: 0.95, green: 0.6, blue: 0.27, alpha: 1))

  // MARK: Sizes

  /// A control's corner: 8 points at 28 points tall and over, 6 below.
  static func corner(height: CGFloat) -> CGFloat { height >= 28 ? 8 : 6 }
  /// The size of words in the toolbar, menus and Settings.
  static let textSize: CGFloat = 14
  /// The size of words that say less: a value, a shortcut.
  static let smallTextSize: CGFloat = 13
  /// An icon's box beside words of `textSize`.
  static let iconSize: CGFloat = 20
  /// A line icon's stroke.
  static let stroke: CGFloat = 1.5

  /// The dark appearances.
  static func isDark(_ appearance: NSAppearance) -> Bool {
    appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark]).map {
      [.darkAqua, .vibrantDark].contains($0)
    } == true
  }
}
