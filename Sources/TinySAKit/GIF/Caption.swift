import CoreGraphics
import CoreText
import Foundation

/// The strip under the screen in a GIF: at its bottom right the date and time of each moment, as the Mac's language
/// writes them, the day of the week first ("FRI, Nov 27, 2026") and the time to the second so it ticks as the GIF
/// plays; at its bottom left how far into the recording the moment is, of how long it is ("0:10 / 2:30"), in a bar that
/// fills as the GIF plays; left of the date and time, how much faster than it happened the GIF plays ("20×"). White on
/// black like the analyzer's own text, smoothed in a few levels; pink through a second no picture came in, and "END OF
/// RECORDING" in red in the middle through the pause at the end. In a light GIF it's black on the light sheet (`Colours`).
/// Its colours are few (the bar's square, the text's
/// levels over what it's on), so they fit the GIF's 256 with the screen's.
struct CaptionStrip {
  /// Shades of text over what it's on, from none to all.
  static let levels = 8

  static let black = Snapshot.pixel(r: 0, g: 0, b: 0)
  /// The bar: the part to come, and the part played.
  static let track = Snapshot.pixel(r: 58, g: 58, b: 62)
  static let filled = Snapshot.pixel(r: 32, g: 102, b: 204)

  /// The inks: white, the pink of a second without a picture, the red of the end.
  enum Ink: Int, CaseIterable {
    case white, pink, red
  }

  /// The strip's colours: on the dark picture's black, or on the light one's sheet, where the words are black, the pink
  /// and the red darker and the bar paler, so the words stand 4.5 to 1 or more on whatever part of it they're over.
  struct Colours {
    var ground: UInt32
    var track: UInt32
    var filled: UInt32
    var white: UInt32
    var pink: UInt32
    var red: UInt32

    subscript(_ ink: Ink) -> UInt32 {
      switch ink {
      case .white: return white
      case .pink: return pink
      case .red: return red
      }
    }

    static let dark = Colours(
      ground: CaptionStrip.black, track: CaptionStrip.track, filled: CaptionStrip.filled,
      white: Snapshot.pixel(r: 255, g: 255, b: 255), pink: Snapshot.pixel(r: 255, g: 150, b: 165),
      red: Snapshot.pixel(r: 255, g: 59, b: 48))
    static let light = Colours(
      ground: LightPicture.sheetPixel, track: Snapshot.pixel(r: 217, g: 217, b: 221),
      filled: Snapshot.pixel(r: 156, g: 198, b: 250), white: Snapshot.pixel(r: 0, g: 0, b: 0),
      pink: Snapshot.pixel(r: 150, g: 0, b: 84), red: Snapshot.pixel(r: 196, g: 16, b: 16))

    static func of(_ appearance: PictureAppearance) -> Colours { appearance == .light ? .light : .dark }
  }

  /// What the strip says, where, in which ink, and how much of the bar is filled.
  struct Words: Hashable {
    var left = ""
    var right = ""
    var center = ""
    /// The speed ("20×"), white even through a second without a picture: it isn't a time.
    var speed = ""
    /// The line of notes above the rest (a program's purpose), when the strip has one.
    var note = ""
    var stale = false
    /// Pixels of the bar filled; nil without the bar.
    var filled: Int?
  }

  let width: Int
  let height: Int
  /// A line's height: the strip is one, or two with a line of notes on top.
  private let lineHeight: Int
  private let showsNote: Bool
  private let scale: Int
  private let colours: Colours
  private let font: CTFont
  private let date: DateFormatter?
  private let time: DateFormatter?
  private let showsElapsed: Bool
  /// The speed, and where it starts: left of the date and time as wide as they can be (so it never moves as they
  /// tick), at the right without them.
  private let speed: String?
  private let speedX: CGFloat
  /// The bar's place: from the left margin, as wide as leaves room for "END OF RECORDING".
  private let bar: (x: Int, y: Int, width: Int, height: Int)?
  /// Where "END OF RECORDING" starts: in the middle, or left of there as far as the date and time may reach.
  private let endingX: CGFloat
  /// Through the pause at the end, no date and time: on a screen too narrow for them beside "END OF RECORDING" (the
  /// original tinySA's, 320 pixels wide).
  private let endingHidesClock: Bool
  /// The strip last drawn: moments within a second say the same.
  private var last: (words: Words, pixels: [UInt32])?

  static let ending = "END OF RECORDING"

  /// Nil when the strip has nothing to say.
  init?(width: Int, scale: Int, options: GIFOptions) {
    guard options.hasCaption else { return nil }
    self.width = width
    self.scale = scale
    colours = .of(options.appearance)
    lineHeight = 16 * scale
    showsNote = options.showsNote
    height = lineHeight * (options.showsNote ? 2 : 1)
    date = options.showsDate ? Self.dayFormatter(locale: options.locale, timeZone: options.timeZone) : nil
    if options.showsTime {
      let time = DateFormatter()
      time.locale = options.locale
      time.timeZone = options.timeZone
      time.dateStyle = .none
      time.timeStyle = .medium
      self.time = time
    } else {
      time = nil
    }
    showsElapsed = options.showsElapsed
    // The system font with digits of one width, so the time doesn't shift as it ticks.
    let base = CTFontCreateUIFontForLanguage(.system, CGFloat(11 * scale), nil)!
    let descriptor = CTFontDescriptorCreateCopyWithFeature(
      CTFontCopyFontDescriptor(base), kNumberSpacingType as CFNumber, kMonospacedNumbersSelector as CFNumber)
    font = CTFontCreateWithFontDescriptor(descriptor, CGFloat(11 * scale), nil)
    // Laid out once for the whole GIF, for the widest date and time it may show, so nothing moves as it plays.
    let (margin, gap) = (CGFloat(6 * scale), CGFloat(4 * scale))
    let ending = Self.measure(Self.ending, font)
    let clock = Self.widestClock(date: date, time: time, font: font)
    // The left needs room for the count ("0:10 / 2:30", its digits one width), and the bar around it.
    let count = showsElapsed ? Self.measure("0:00 / 0:00", font) : 0
    let left = options.showsProgress ? max(CGFloat(24 * scale), count + 2 * gap) : count
    let mark = options.speedMark
    speed = mark
    var group = clock
    if let mark {
      // The speed and the date and time as one group at the right, as far apart as the date is from the time.
      group += Self.measure(mark, font).rounded(.up) + (clock > 0 ? Self.measure("   ", font) : 0)
    }
    speedX = CGFloat(width) - margin - group
    let middle = (CGFloat(width) - ending) / 2
    let beside = group > 0 ? min(middle, CGFloat(width) - margin - group - gap - ending) : middle
    endingHidesClock = beside - gap - margin < left
    endingX = endingHidesClock ? middle : beside
    if options.showsProgress {
      let room = Int(endingX - gap - margin)
      bar = (Int(margin), 2 * scale, max(min(width * 38 / 100, room), Int(left.rounded(.up))), 12 * scale)
    } else {
      bar = nil
    }
  }

  /// "FRI, Nov 27, 2026": the date with its day of the week first, in capitals, as the language writes them.
  static func dayFormatter(locale: Locale, timeZone: TimeZone) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = timeZone
    formatter.setLocalizedDateFormatFromTemplate("EEEyMMMd")
    formatter.shortWeekdaySymbols = formatter.shortWeekdaySymbols.map { $0.uppercased(with: locale) }
    return formatter
  }

  /// The widest the date and time can be: each month, each day of the week, two digits of hour.
  private static func widestClock(date: DateFormatter?, time: DateFormatter?, font: CTFont) -> CGFloat {
    guard let formatter = date ?? time else { return 0 }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = formatter.timeZone
    var widest: CGFloat = 0
    for month in 1...12 {
      for day in 22...28 {
        let parts = DateComponents(year: 2026, month: month, day: day, hour: 22, minute: 58, second: 58)
        guard let moment = calendar.date(from: parts) else { continue }
        let text = [date?.string(from: moment), time?.string(from: moment)].compactMap { $0 }.joined(separator: "   ")
        widest = max(widest, measure(text, font))
      }
    }
    return widest.rounded(.up)
  }

  /// The date and time at a moment, as the strip's right says it.
  func text(at moment: Date) -> String {
    [date?.string(from: moment), time?.string(from: moment)].compactMap { $0 }.joined(separator: "   ")
  }

  /// What the strip says for a caption: the bar filled as far as the count of seconds has gone.
  func words(_ caption: Caption) -> Words {
    var words = Words(
      left: showsElapsed ? "\(Self.duration(caption.elapsed)) / \(Self.duration(caption.total))" : "",
      right: caption.ended && endingHidesClock ? "" : text(at: caption.clock),
      center: caption.ended ? Self.ending : "", stale: caption.stale)
    words.speed = caption.ended && endingHidesClock ? "" : speed ?? ""
    words.note = showsNote ? caption.note ?? "" : ""
    if let bar {
      let played = caption.total > 0 ? min(max(Double(caption.elapsed) / Double(caption.total), 0), 1) : 1
      words.filled = Int((played * Double(bar.width)).rounded())
    }
    return words
  }

  /// "0:10", "2:30", "−0:20" (a preview before the GIF's start).
  static func duration(_ seconds: Int) -> String {
    let whole = abs(seconds)
    return (seconds < 0 ? "\u{2212}" : "") + String(format: "%d:%02d", whole / 60, whole % 60)
  }

  /// The strip saying `words`: its colour at each pixel, row by row from the top left.
  mutating func pixels(for words: Words) -> [UInt32] {
    if let last, last.words == words { return last.pixels }
    var pixels = [UInt32](repeating: colours.ground, count: width * lineHeight)
    // The bar: square but for its corner pixels, the part played from the left.
    if let bar, let filled = words.filled {
      for y in bar.y..<(bar.y + bar.height) {
        for x in bar.x..<(bar.x + bar.width) {
          let top = y == bar.y || y == bar.y + bar.height - 1
          if top && (x == bar.x || x == bar.x + bar.width - 1) { continue }
          pixels[y * width + x] = x - bar.x < filled ? colours.filled : colours.track
        }
      }
    }
    let margin = CGFloat(6 * scale)
    let ink = words.stale ? Ink.pink : .white
    let left: (CGFloat) -> CGFloat =
      bar.map { bar in { textWidth in CGFloat(bar.x) + (CGFloat(bar.width) - textWidth) / 2 } } ?? { _ in margin }
    let parts: [(String, Ink, (CGFloat) -> CGFloat)] = [
      (words.left, ink, left),
      (words.right, ink, { [width] textWidth in CGFloat(width) - margin - textWidth }),
      (words.center, .red, { [endingX] _ in endingX }),
      (words.speed, .white, { [speedX] _ in speedX }),
    ]
    let top = Self.levels - 1
    for (text, partInk, x) in parts where !text.isEmpty {
      let coverage = draw(text, at: x)
      for i in coverage.indices where coverage[i] > 0 {
        let level = (Int(coverage[i]) * top + 127) / 255
        if level > 0 { pixels[i] = Self.blend(pixels[i], colours[partInk], level) }
      }
    }
    // The line of notes on top, from the left, as much as fits ("…" where it's cut).
    if showsNote {
      var line = [UInt32](repeating: colours.ground, count: width * lineHeight)
      let note = fitted(words.note, room: CGFloat(width) - 2 * margin)
      if !note.isEmpty {
        let coverage = draw(note, at: { _ in margin })
        for i in coverage.indices where coverage[i] > 0 {
          let level = (Int(coverage[i]) * top + 127) / 255
          if level > 0 { line[i] = Self.blend(line[i], colours[.white], level) }
        }
      }
      pixels = line + pixels
    }
    last = (words, pixels)
    return pixels
  }

  /// `text` as much of it as fits in `room`, cut at the end with "…".
  private func fitted(_ text: String, room: CGFloat) -> String {
    guard !text.isEmpty, Self.measure(text, font) > room else { return text }
    let characters = Array(text)
    var (low, high) = (0, characters.count)
    while low < high {
      let middle = (low + high + 1) / 2
      if Self.measure(String(characters[..<middle]) + "\u{2026}", font) <= room { low = middle } else { high = middle - 1 }
    }
    return String(characters[..<low]).trimmingCharacters(in: .whitespaces) + "\u{2026}"
  }

  /// The speed on the screen when there's no strip: white on a black box (black on the sheet's grey in a light GIF) in the graph's top right corner, clear of the
  /// analyzer's level labels at its right, over the screen and its peaks; its text as the strip's.
  struct Badge {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
    var pixels: [UInt32]

    /// The badge over `rows` of a picture `width` across, each colour as `color` makes it (a palette's index, say).
    func cover<T>(_ picture: inout [T], rows: Range<Int>, width canvas: Int, color: (UInt32) -> T) {
      let (first, end) = (max(rows.lowerBound, y), min(rows.upperBound, y + height))
      guard first < end else { return }  // rows below it
      for row in first..<end {
        let from = (row - rows.lowerBound) * canvas + x
        let own = (row - y) * width
        for i in 0..<width { picture[from + i] = color(pixels[own + i]) }
      }
    }
  }

  /// The badge for `text`, its top right corner at `right`, `top` (the picture's pixels, `canvas` across).
  static func badge(
    _ text: String, scale: Int, width canvas: Int, right: Int, top: Int, appearance: PictureAppearance = .dark
  ) -> Badge {
    let colours = Colours.of(appearance)
    let base = CTFontCreateUIFontForLanguage(.system, CGFloat(11 * scale), nil)!
    let descriptor = CTFontDescriptorCreateCopyWithFeature(
      CTFontCopyFontDescriptor(base), kNumberSpacingType as CFNumber, kMonospacedNumbersSelector as CFNumber)
    let font = CTFontCreateWithFontDescriptor(descriptor, CGFloat(11 * scale), nil)
    let pad = 4 * scale
    let width = min(Int(measure(text, font).rounded(.up)) + 2 * pad, canvas)
    let height = 15 * scale
    var coverage = [UInt8](repeating: 0, count: width * height)
    coverage.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return }
      context.setShouldAntialias(true)
      context.setShouldSmoothFonts(false)
      context.setFillColor(gray: 1, alpha: 1)
      context.textPosition = CGPoint(x: CGFloat(pad), y: ((CGFloat(height) - CTFontGetCapHeight(font)) / 2).rounded())
      CTLineDraw(line(text, font), context)
    }
    let most = levels - 1
    var pixels = [UInt32](repeating: colours.ground, count: width * height)
    for i in coverage.indices {
      let level = (Int(coverage[i]) * most + 127) / 255
      if level > 0 { pixels[i] = blend(colours.ground, colours[.white], level) }
    }
    return Badge(x: min(max(right - width, 0), canvas - width), y: max(top, 0), width: width, height: height, pixels: pixels)
  }

  /// Where the badge goes on a screen (its top right corner, in the screen's own pixels): in the graph's top right
  /// corner, left of the level labels, as the peak hold's box keeps clear of them; the screen's top right without a
  /// graph to be seen.
  static func badgeCorner(on screen: Snapshot?) -> (right: Int, top: Int) {
    let width = screen?.width ?? 480
    guard let screen, let graph = Graph.find(on: screen) else { return (width - 36, 2) }
    return (graph.right - 36, graph.top + 2)
  }

  /// `ink` over `under`, `level` levels of the way.
  static func blend(_ under: UInt32, _ ink: UInt32, _ level: Int) -> UInt32 {
    let top = levels - 1
    let (r0, g0, b0) = Snapshot.rgb(under)
    let (r1, g1, b1) = Snapshot.rgb(ink)
    func mix(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8((Int(a) * (top - level) + Int(b) * level + top / 2) / top) }
    return Snapshot.pixel(r: mix(r0, r1), g: mix(g0, g1), b: mix(b0, b1))
  }

  private static func line(_ text: String, _ font: CTFont) -> CTLine {
    CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [
          NSAttributedString.Key(kCTFontAttributeName as String): font,
          NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
  }

  private static func measure(_ text: String, _ font: CTFont) -> CGFloat {
    CTLineGetTypographicBounds(line(text, font), nil, nil, nil)
  }

  /// `text` drawn on a strip of its own, from where `x` (given its width) puts it: how much of each pixel it covers.
  private func draw(_ text: String, at x: (CGFloat) -> CGFloat) -> [UInt8] {
    let height = lineHeight
    var coverage = [UInt8](repeating: 0, count: width * height)
    coverage.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return }
      context.setShouldAntialias(true)
      context.setShouldSmoothFonts(false)
      context.setFillColor(gray: 1, alpha: 1)
      let line = Self.line(text, font)
      let textWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
      // Centred on the height of the capitals and digits, which is what the strip shows.
      let baseline = ((CGFloat(height) - CTFontGetCapHeight(font)) / 2).rounded()
      context.textPosition = CGPoint(x: x(textWidth).rounded(), y: baseline)
      CTLineDraw(line, context)
    }
    return coverage
  }
}
