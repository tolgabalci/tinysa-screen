import AppKit
import SwiftUI
import TinySAKit

/// The pictures of Settings' themes and the GIFs' (`ThemePicker`), drawn by the app's own code from a real frame of
/// a tinySA's screen and the hold over it, which come with the app (Resources/ThemeArt: `frame.png`, `hold.txt`):
///
/// - a GIF's: the top left of the GIF this frame would make, light or dark, with its labels, over the left end of its
///   strip (the elapsed time and the progress bar);
/// - the window's, for Settings › Appearance: a strip of its top, its title bar over the top of the analyzer's
///   picture with labels on it, on a plain sheet. The title bar is the window's own, pictured by the showcase in each look and
///   each theme colour (`Showcase.themeArt`, `toolbar-<look>-<colour>.png`): Liquid Glass's can only be drawn by its
///   own copy of the program, and a toolbar drawn here would be a second one to keep the same as the window's.
///
/// They follow the theme colour and the labels' colour, drawn again off the main thread when either changes.
@MainActor
final class ThemeArtwork: ObservableObject {
  static let shared = ThemeArtwork()

  /// The window's strips by look ("dark", "light", "glass") and the GIFs' pictures by theme.
  @Published private(set) var strips: [String: NSImage] = [:]
  @Published private(set) var gifs: [PictureTheme: NSImage] = [:]
  /// Pictures are being drawn for the settings as they are now, not shown yet: what the showcase waits for.
  private(set) var drawing = false

  /// The width of a strip over its height, and of a GIF's picture: for their room before they're drawn.
  static let stripAspect: CGFloat = 4.6
  static let gifAspect: CGFloat = 268.0 / 171

  private struct Drawn: Equatable {
    var colour: ThemeColor
    var dark: PeakLook
    var light: PeakLook
  }

  private var drawn: Drawn?
  private var watching: [NSObjectProtocol] = []

  /// Draws the pictures again if the theme colour or the labels' look changed since: as Settings or the editor shows
  /// them, and then as the settings or the Mac's accent change while they're open.
  func refresh() {
    // Settings changed, and the Mac's accent changed (for the Mac's own theme colour). Told on the thread that changed
    // them, and drawn again on the main thread later: a watch on the main queue holds a thread that changes a setting
    // until the main thread is free. The session clears a held level as it lets go of the tinySA while the quit waits
    // for it, so a quit after the themes were shown waited out its whole 6 s (1.8.1's first builds).
    if watching.isEmpty {
      watching = [
        (UserDefaults.didChangeNotification, Preferences.defaults as AnyObject?),
        (NSColor.systemColorsDidChangeNotification, nil),
      ].map { name, object in
        NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { _ in
          DispatchQueue.main.async { MainActor.assumeIsolated { ThemeArtwork.shared.refresh() } }
        }
      }
    }
    var dark = Preferences.peakLook(in: .dark)
    var light = Preferences.peakLook(in: .light)
    dark.readouts = .labels
    light.readouts = .labels
    let now = Drawn(colour: Self.nearestColour, dark: dark, light: light)
    guard now != drawn else { return }
    drawn = now
    drawing = true
    let glass = LookChoice.offered
    DispatchQueue.global(qos: .userInitiated).async {
      let began = Date()
      let made = Self.draw(colour: now.colour, dark: dark, light: light, glass: glass)
      #if DEBUG
        if ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_SETTINGS"] != nil {
          print("Drew the themes' pictures in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
        }
      #endif
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard ThemeArtwork.shared.drawn == now else { return }
          ThemeArtwork.shared.strips = made.strips.mapValues { NSImage(cgImage: $0, size: .zero) }
          ThemeArtwork.shared.gifs = made.gifs.mapValues { NSImage(cgImage: $0, size: .zero) }
          ThemeArtwork.shared.drawing = false
        }
      }
    }
  }

  /// The theme colour whose title bar is shown: the one chosen, or for the Mac's own the one it is. The Mac's accent
  /// colours are the eight fixed ones, read from it (`ThemeColor.fixed`), so the Mac's pink is Pink: the nearest.
  static var nearestColour: ThemeColor {
    let chosen = Preferences.themeColor
    return chosen == .macOS ? nearest(to: .controlAccentColor) : chosen
  }

  /// The fixed theme colour nearest `colour`, both as the appearance being drawn has them.
  static func nearest(to colour: NSColor) -> ThemeColor {
    func rgb(_ colour: NSColor) -> (CGFloat, CGFloat, CGFloat) {
      let c = colour.usingColorSpace(.sRGB) ?? colour
      return (c.redComponent, c.greenComponent, c.blueComponent)
    }
    let wanted = rgb(colour)
    func far(_ c: (CGFloat, CGFloat, CGFloat)) -> CGFloat {
      let (r, g, b) = (c.0 - wanted.0, c.1 - wanted.1, c.2 - wanted.2)
      return r * r + g * g + b * b
    }
    let fixed = ThemeColor.allCases.compactMap { theme in theme.fixed.map { (theme, far(rgb($0))) } }
    return fixed.min { $0.1 < $1.1 }?.0 ?? .blue
  }

  // MARK: Tiles

  /// Settings › Appearance's themes, in its order.
  func tiles(_ themes: [AppTheme]) -> [ThemeTile<String>] {
    themes.map { theme in
      let picture: ThemeArt =
        switch theme {
        case .glass: .one(strips["glass"])
        case .dark: .one(strips["dark"])
        case .light: .one(strips["light"])
        case .auto: .split(strips["light"], strips["dark"])
        }
      return ThemeTile(
        value: theme.rawValue, name: theme.name, tip: Self.tip(theme), picture: picture,
        note: theme == .auto ? AppTheme.macSetting : nil)
    }
  }

  static func tip(_ theme: AppTheme) -> String {
    switch theme {
    case .glass:
      "Shows the window on the Mac's Liquid Glass, always dark. \(Edition.name) restarts to change to it or from it."
    case .dark: "Shows \(Edition.name)'s windows dark."
    case .light: "Shows \(Edition.name)'s windows light."
    case .auto: "Shows \(Edition.name)'s windows light or dark as the Mac is set in \(AppTheme.macSetting)."
    }
  }

  /// Settings › GIFs' themes.
  func gifTiles() -> [ThemeTile<String>] {
    GIFTheme.allCases.map { theme in
      let picture: ThemeArt =
        switch theme {
        case .window: .split(gifs[.light], gifs[.dark])
        case .light: .one(gifs[.light])
        case .dark: .one(gifs[.dark])
        }
      let tip =
        switch theme {
        case .window: "Makes GIFs and screenshots light while the window is light, and dark while it's dark."
        case .light: "Makes GIFs and screenshots light. The window's theme stays as it is."
        case .dark: "Makes GIFs and screenshots dark. The window's theme stays as it is."
        }
      return ThemeTile(value: theme.rawValue, name: theme.name, tip: tip, picture: picture)
    }
  }

  /// The editor's: this GIF's alone.
  func editorTiles() -> [ThemeTile<PictureTheme>] {
    let tail = " The window's theme stays as it is. It starts as Settings › GIFs › Theme has it."
    return [
      ThemeTile(
        value: .light, name: GIFTheme.light.name,
        tip: "Makes this GIF light, the labels and the strip under it too." + tail,
        picture: .one(gifs[.light])),
      ThemeTile(
        value: .dark, name: GIFTheme.dark.name,
        tip: "Makes this GIF dark, the labels and the strip under it too." + tail,
        picture: .one(gifs[.dark])),
    ]
  }

  // MARK: Drawing

  /// What the pictures are drawn from, read once.
  struct Source: @unchecked Sendable {
    var screen: Snapshot
    var hold: PeakHold.State
    var clock: Date
  }

  nonisolated static let source: Source? = {
    guard let frame = file("frame", "png").flatMap(image(at:)), let screen = Snapshot(frame),
      let text = file("hold", "txt").flatMap({ try? String(contentsOf: $0, encoding: .utf8) }),
      let hold = PeakHold.State(savedText: text, screen: screen)
    else { return nil }
    let clock = hold.times.compactMap { $0 }.max() ?? hold.since
    return Source(screen: screen, hold: hold, clock: clock)
  }()

  /// A file of Resources/ThemeArt: the app's own, or in a debug build run bare the repository's.
  nonisolated static func file(_ name: String, _ type: String) -> URL? {
    if let own = Bundle.main.url(forResource: name, withExtension: type, subdirectory: "ThemeArt") { return own }
    #if DEBUG
      let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/ThemeArt/\(name).\(type)")
      return FileManager.default.fileExists(atPath: file.path) ? file : nil
    #else
      return nil
    #endif
  }

  nonisolated private static func image(at url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  struct Made: @unchecked Sendable {
    var strips: [String: CGImage] = [:]
    var gifs: [PictureTheme: CGImage] = [:]
  }

  nonisolated static func draw(colour: ThemeColor, dark: PeakLook, light: PeakLook, glass: Bool) -> Made {
    var made = Made()
    func timed<T>(_ what: String, _ work: () -> T) -> T {
      let began = Date()
      defer {
        #if DEBUG
          if ProcessInfo.processInfo.environment["TINYSA_SCREEN_THEME_TIMES"] != nil {
            print("\(what): \(Int(Date().timeIntervalSince(began) * 1000)) ms")
          }
        #endif
      }
      return work()
    }
    guard let source = timed("frame and hold read", { source }) else { return made }
    // Each picture on a thread of its own, about 25 ms each in an optimized build: together in the time of one.
    let jobs: [(String, () -> CGImage?)] =
      [PictureTheme.dark, .light].map { theme in
        ("gif-\(theme)", { gifPicture(source, theme: theme, look: theme == .light ? light : dark) })
      }
      + (["dark", "light"] + (glass ? ["glass"] : [])).map { look in
        (look, { strip(source, look: look, colour: colour, peaks: look == "light" ? light : dark) })
      }
    var drawn = [CGImage?](repeating: nil, count: jobs.count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
      let image = timed(jobs[i].0) { jobs[i].1() }
      lock.lock()
      drawn[i] = image
      lock.unlock()
    }
    for (job, image) in zip(jobs, drawn) {
      switch job.0 {
      case "gif-dark": made.gifs[.dark] = image
      case "gif-light": made.gifs[.light] = image
      default: made.strips[job.0] = image
      }
    }
    return made
  }

  /// A GIF's top left corner over the left end of its strip, as the GIF at its Large resolution has them, 268 × 171
  /// pixels: two a point.
  nonisolated private static func gifPicture(_ source: Source, theme: PictureTheme, look: PeakLook) -> CGImage? {
    var options = GIFOptions(
      scale: 2, showsDate: true, showsTime: true, showsElapsed: true, showsProgress: true, loops: true, pauseAtEnd: 3,
      peaks: look)
    options.theme = theme
    let caption = Caption(clock: source.clock, elapsed: 45, total: 46)
    guard
      let still = GIF.still(source.screen, caption: caption, options: options, peaks: source.hold).image(),
      let top = still.cropping(to: CGRect(x: 0, y: 0, width: 520, height: 300)),
      let strip = still.cropping(to: CGRect(x: 0, y: still.height - 32, width: 520, height: 32))
    else { return nil }
    return compose(width: 268, height: 171, ground: nil) { context in
      context.draw(top, in: CGRect(x: 0, y: 16, width: 268, height: 155))
      context.draw(strip, in: CGRect(x: 0, y: 0, width: 268, height: 16))
    }
  }

  /// The window's title bar over the top of its picture with labels, two pixels a point: the bar as pictured, the
  /// picture drawn as the window draws it in that look (a light picture in the light one, the analyzer's own in the
  /// others, its black clear) 20 points from the left, the analyzer's levels at its left in sight. The picture comes
  /// right under the bar, as in a window with no room above it, its labels laid out on it: no empty band between the
  /// two, and nothing cut out of it.
  nonisolated private static func strip(_ source: Source, look: String, colour: ThemeColor, peaks: PeakLook)
    -> CGImage?
  {
    guard let bar = file("toolbar-\(look)-\(colour.rawValue)", "png").flatMap(image(at:)),
      let info = file("toolbar-\(look)", "txt").flatMap({ try? String(contentsOf: $0, encoding: .utf8) })
    else { return nil }
    let light = look == "light"
    // The picture at a pixel a point of the window's (its screen's pixels drawn two points wide), more than the strip
    // needs: it's drawn smaller.
    var options = GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: peaks)
    options.theme = light ? .light : .dark
    options.labelsAbove = false
    guard
      var picture = GIF.still(
        source.screen, caption: Caption(clock: source.clock), options: options, peaks: source.hold
      ).image()
    else { return nil }
    let words = info.split(separator: "\n").map { $0.split(separator: " ") }
    let sheet = words.first { $0.first == "sheet" }.map { $0.dropFirst().compactMap { Int($0) } } ?? []
    let level = Int(LightPicture.sheetLevel)
    let ground: (Int, Int, Int) =
      light ? (level, level, level) : sheet.count == 3 ? (sheet[0], sheet[1], sheet[2]) : (30, 30, 30)
    if !light, let onSheet = blackTo(ground, in: picture) { picture = onSheet }
    // In the window's points: the bar, 4 points, then the picture's top rows,
    // down to the analyzer's attenuation at its left.
    let barHeight = Double(bar.height) / 2
    let room = Double(picture.height - source.screen.height * 2)
    let shown = room + Double(Self.rowsShown * 2)
    let points = (width: Double(bar.width) / 2, height: barHeight + 4 + shown)
    let k = Double(Self.stripPixels) / points.width  // pixels a point
    let height = Int((points.height * k).rounded())
    return compose(width: Self.stripPixels, height: height, ground: ground) { context in
      let top = Double(height) - (barHeight + 4) * k
      context.draw(
        picture,
        in: CGRect(
          x: 20 * k, y: top - Double(picture.height) * k, width: Double(picture.width) * k,
          height: Double(picture.height) * k))
      context.draw(
        bar, in: CGRect(x: 0, y: Double(height) - barHeight * k, width: Double(bar.width) / 2 * k, height: barHeight * k))
    }
  }

  /// A strip's width in pixels: two a point of the widest it's shown at.
  nonisolated static let stripPixels = 880
  /// The analyzer's rows a strip shows: past its attenuation at the left, and the labels just under its top.
  nonisolated static let rowsShown = 90

  /// `image` with its black, and what's nearly black, in `ground`: the analyzer's picture on the window's sheet, as
  /// the window draws it clear over its own (`Frost.withoutBlack`).
  nonisolated private static func blackTo(_ ground: (Int, Int, Int), in image: CGImage) -> CGImage? {
    let width = image.width
    let height = image.height
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .none
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let data = context.data else { return nil }
    let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
    let floor = LightPicture.blackFloor
    let (r, g, b) = (UInt8(ground.0), UInt8(ground.1), UInt8(ground.2))
    for i in stride(from: 0, to: width * height * 4, by: 4)
    where pixels[i] < floor && pixels[i + 1] < floor && pixels[i + 2] < floor {
      pixels[i] = r
      pixels[i + 1] = g
      pixels[i + 2] = b
      pixels[i + 3] = 255
    }
    return context.makeImage()
  }

  nonisolated private static func compose(
    width: Int, height: Int, ground: (Int, Int, Int)?, _ draw: (CGContext) -> Void
  ) -> CGImage? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .high
    if let ground {
      context.setFillColor(
        CGColor(srgbRed: Double(ground.0) / 255, green: Double(ground.1) / 255, blue: Double(ground.2) / 255, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    draw(context)
    return context.makeImage()
  }
}
