import AppKit
import SwiftUI

/// Settings › Appearance › Theme: the one choice of the app's look and of light or dark. Liquid Glass is macOS 26's
/// look (`LookChoice`), always dark, offered only where the app can change to it, and the choice the app starts
/// with there. Dark and Light are the app's own look, and Auto is the app's own look as the Mac is, followed as
/// the Mac changes (the Mac's own word for it, in System Settings › Appearance).
enum AppTheme: String, CaseIterable {
  case glass, dark, light, auto

  /// Its name in Settings.
  var name: String {
    switch self {
    case .glass: "Liquid Glass (Dark)"
    case .dark: "Dark"
    case .light: "Light"
    case .auto: "Auto"
    }
  }

  var isGlass: Bool { self == .glass }

  /// Where the Mac's own light or dark is set, which Auto follows: the same on every macOS the app runs on (13 on).
  static let macSetting = "System Settings › Appearance"

  /// Light, dark or as the Mac is.
  var appearance: AppAppearance {
    switch self {
    case .glass, .dark: .dark
    case .light: .light
    case .auto: .system
    }
  }

  /// The choices Settings has, in its order: Liquid Glass only where it can be had.
  static func choices(glassOffered: Bool) -> [AppTheme] { glassOffered ? allCases : [.dark, .light, .auto] }

  /// The theme in force. `stored`: what Settings last chose. Before any choice, what the two settings it replaces
  /// said (`legacyGlass`, the Liquid Glass switch, and `legacyAppearance`, the Appearance choice, each nil if never
  /// set): Liquid Glass where it's offered unless it was turned off, else the appearance chosen, else Auto.
  /// Liquid Glass chosen where it can't be had is Dark, which it always was.
  static func resolved(
    stored: AppTheme?, legacyGlass: Bool?, legacyAppearance: AppAppearance?, glassOffered: Bool
  ) -> AppTheme {
    if let stored { return stored == .glass && !glassOffered ? .dark : stored }
    if glassOffered, legacyGlass != false { return .glass }
    switch legacyAppearance {
    case .light: return .light
    case .dark: return .dark
    case .system, nil: return .auto
    }
  }
}

/// Settings › Appearance › Theme color: the colour of what's on or chosen in tinySA Screen (a toolbar button that's
/// on, a highlighted row, the circles around the list's peaks, the labels where their colour is Theme Color, Last
/// recording's glow). It's the Mac's own theme colour, followed as it changes, unless one of the Mac's palette is
/// chosen for this app alone.
enum ThemeColor: String, CaseIterable, Identifiable {
  case macOS, blue, purple, pink, red, orange, yellow, green, graphite

  var id: String { rawValue }

  /// Its name in Settings. The first says where the colour comes from.
  var name: String { self == .macOS ? "macOS Theme Color" : rawValue.capitalized }

  /// The colour, for the choices that are one of the Mac's palette: as macOS 27 has each in light and in dark
  /// (read from `NSColor.controlAccentColor` with the Mac's setting at each). Nil for the Mac's own.
  private static func both(_ light: (CGFloat, CGFloat, CGFloat), _ dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
    NSColor(name: nil) { appearance in
      let (r, g, b) = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
      return NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }
  }

  /// The fill the system gives a selected row with that colour as the Mac's theme
  /// (`NSColor.selectedContentBackgroundColor`, a shade darker than the colour itself), read the same way: so a
  /// colour chosen here looks as the Mac's own would. Nil for the Mac's own.
  var fixedSelection: NSColor? {
    let both = Self.both
    switch self {
    case .macOS: return nil
    case .blue: return both((0, 100, 225), (0, 89, 209))
    case .purple: return both((125, 42, 126), (128, 52, 130))
    case .pink: return both((217, 59, 134), (201, 51, 121))
    case .red: return both((196, 38, 43), (209, 53, 57))
    case .orange: return both((217, 107, 10), (201, 96, 3))
    case .yellow: return both((225, 172, 21), (209, 158, 0))
    case .green: return both((77, 160, 51), (67, 147, 42))
    case .graphite: return both((128, 128, 128), (105, 105, 105))
    }
  }

  /// The fill the system gives selected text with that colour as the Mac's theme
  /// (`NSColor.selectedTextBackgroundColor`, a pale shade of it in light and a dim one in dark), read the same way.
  /// Nil for the Mac's own.
  var fixedTextSelection: NSColor? {
    let both = Self.both
    switch self {
    case .macOS: return nil
    case .blue: return both((179, 215, 255), (63, 99, 139))
    case .purple: return both((223, 197, 224), (112, 87, 113))
    case .pink: return both((253, 203, 226), (137, 87, 110))
    case .red: return both((246, 196, 197), (139, 87, 89))
    case .orange: return both((253, 218, 187), (137, 102, 71))
    case .yellow: return both((255, 238, 190), (139, 122, 63))
    case .green: return both((208, 234, 200), (92, 118, 84))
    case .graphite: return both((224, 224, 224), (105, 105, 105))
    }
  }

  var fixed: NSColor? {
    let both = Self.both
    switch self {
    case .macOS: return nil
    case .blue: return both((0, 122, 255), (0, 122, 255))
    case .purple: return both((149, 61, 150), (165, 80, 167))
    case .pink: return both((247, 79, 158), (247, 79, 158))
    case .red: return both((224, 56, 62), (255, 82, 87))
    case .orange: return both((247, 130, 27), (247, 130, 27))
    case .yellow: return both((255, 199, 38), (255, 198, 0))
    case .green: return both((98, 186, 70), (98, 186, 70))
    case .graphite: return both((152, 152, 152), (140, 140, 140))
    }
  }

  /// The choice in force.
  static var chosen: ThemeColor { Preferences.themeColor }

  /// The theme colour in force: the choice's own, or the Mac's.
  static var color: NSColor { chosen.fixed ?? .controlAccentColor }

  /// A highlighted row's fill where the system's own is used (the side list in macOS 26's look): the choice's
  /// colour, or the system's for the Mac's own.
  static var selection: NSColor { chosen.fixedSelection ?? .selectedContentBackgroundColor }

  /// Whether words on the theme colour at full strength (a button that's on) are dark: as the system draws them in
  /// macOS 26's look, dark on Yellow and white on every other colour (measured on the screen with Yellow, Green and
  /// Orange). For the Mac's own, whether its colour is the Mac's yellow. On the darker shade of a highlighted row
  /// (`selection`) words are white, as the system's are.
  static var takesDarkWords: Bool {
    switch chosen {
    case .yellow: return true
    case .macOS: return isYellow(.controlAccentColor)
    default: return false
    }
  }

  /// A colour of the Mac's yellow: its hue between orange's and green's, bright and full.
  static func isYellow(_ colour: NSColor) -> Bool {
    guard let c = colour.usingColorSpace(.sRGB) else { return false }
    let hue = c.hueComponent * 360
    return hue >= 38 && hue <= 62 && c.saturationComponent > 0.6 && c.brightnessComponent > 0.75
  }

  /// Selected text's fill in the app's text fields (`themeSelection`): the choice's shade, or the system's.
  static var textSelection: NSColor { chosen.fixedTextSelection ?? .selectedTextBackgroundColor }

  /// A dot of the colour, for the menu: the Mac's own as it is now.
  var swatch: NSImage { Swatch.dot(fixed ?? .controlAccentColor) }

  /// Told when the choice changes, so what's drawn in the colour is drawn again (`changed`).
  static let didChange = Notification.Name("ThemeColorDidChange")

  /// The choice changed: everything on the screen is drawn again in it. The app's own views read the colour as
  /// they draw, and those that keep it (the peaks' layers, the glass segments) are told.
  @MainActor
  static func changed() {
    NotificationCenter.default.post(name: didChange, object: nil)
    func redraw(_ view: NSView) {
      view.needsDisplay = true
      for sub in view.subviews { redraw(sub) }
    }
    for window in NSApp.windows {
      (window.contentView?.superview ?? window.contentView).map(redraw)
      themeSelection(of: window.firstResponder)  // a field being typed in, an alert's too
    }
  }
}

extension ThemeColor {
  /// The text being typed (`responder`, a field's editor or a text view) selects in the theme colour's shade
  /// (`textSelection`). AppKit sets an editor's selection colours afresh, to the system's, each time a field
  /// begins editing, so this is done once it has, and again as the theme colour changes. The editor is whichever
  /// the field has: SwiftUI's text fields bring one of their own, and take no other.
  @MainActor static func themeSelection(of responder: NSResponder?) {
    guard let text = responder as? NSTextView else { return }
    var attributes = text.selectedTextAttributes
    guard attributes[.backgroundColor] as? NSColor != textSelection else { return }
    attributes[.backgroundColor] = textSelection
    text.selectedTextAttributes = attributes
  }
}

/// A window of the app's whose text fields select in the theme colour: as a field takes the keyboard, its editor's
/// selection is given the colour (`ThemeColor.themeSelection`). Every window the app makes is one (`MainWindow` and
/// `PickerWindow` among them).
class ThemedWindow: NSWindow {
  override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
    let made = super.makeFirstResponder(responder)
    ThemeColor.themeSelection(of: firstResponder)
    return made
  }
}

/// A text field in a window that isn't the app's (an alert's): it gives its own editor the colour as it takes the
/// keyboard.
final class ThemedTextField: NSTextField {
  override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    ThemeColor.themeSelection(of: currentEditor())
    return became
  }
}

/// A colour's dot for a menu or a popup, one picture a colour, kept: a popup shows its chosen choice's picture, and
/// SwiftUI tells one from another by the picture. A dot made afresh each time could take the place of the one before
/// it in memory and pass for it, so Label color's Theme Color dot showed the colour before (1.8.0).
enum Swatch {
  nonisolated(unsafe) private static var dots: [String: NSImage] = [:]
  private static let lock = NSLock()

  static func dot(_ colour: NSColor) -> NSImage {
    lock.lock()
    defer { lock.unlock() }
    var key = "\(colour)"
    NSAppearance.currentDrawing().performAsCurrentDrawingAppearance {
      if let c = colour.usingColorSpace(.sRGB) {
        key = String(format: "%.3f %.3f %.3f %.3f", c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
      }
    }
    if let made = dots[key] { return made }
    let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
      colour.setFill()
      NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
      NSColor.black.withAlphaComponent(0.35).setStroke()
      NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).stroke()
      return true
    }
    image.isTemplate = false
    dots[key] = image
    return image
  }
}

/// Controls in the theme colour chosen for the app: a default button, a choice (a segmented picker), or the GIF
/// editor's whole window as before. With macOS Theme Color nothing is set, and they're the Mac's own. Follows the
/// choice as it changes. Put on a control, not a window with bordered buttons, whose words would take it too. Custom
/// Span's Set Span on tinySA was in the Mac's colour while the GIF editor's Save was in the theme colour (1.8.0).
/// Alerts stay the Mac's.
struct ThemeTint: ViewModifier {
  @AppStorage(Preferences.Key.themeColor, store: Preferences.defaults)
    private var themeColor = ThemeColor.macOS.rawValue

  func body(content: Content) -> some View {
    content.tint((ThemeColor(rawValue: themeColor) ?? .macOS).fixed.map { Color(nsColor: $0) })
  }
}
