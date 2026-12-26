import CoreGraphics
import CoreText
import Foundation

/// How the peak hold is drawn: its colour, and its peaks' readouts: in a box, each peak numbered; beside each peak;
/// or only the numbers (the window's list beside the screen has the rest).
public struct PeakLook: Hashable, Sendable {
  public var color: Color
  public var readouts: Readouts
  /// The colour of the labels' edges and of the arrows from labels moved away from their peaks: not the hold's, so
  /// neither is taken for part of its line.
  public var labelColor: Color
  /// The peaks' times on a 24-hour clock, "17:05:32", whatever the Mac's clock.
  public var hours24: Bool
  /// A GIF's new labels washed in a colour as they come (`LabelWash`), as the window's are: nil for none. Never in a
  /// still picture, which can't show what just came.
  public var wash: LabelWash?

  public init(
    color: Color = .cyan, readouts: Readouts = .box, labelColor: Color = .orange, hours24: Bool = false,
    wash: LabelWash? = nil
  ) {
    self.color = color
    self.readouts = readouts
    self.labelColor = labelColor
    self.hours24 = hours24
    self.wash = wash
  }

  public enum Readouts: String, CaseIterable, Hashable, Sendable {
    /// Numbered tags, and a box listing each peak: its number, when, the frequency and the level.
    case box
    /// Beside each peak, when, the megahertz and the level.
    case labels
    /// Numbered tags only.
    case numbers
  }

  public struct Color: Hashable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
      self.red = red
      self.green = green
      self.blue = blue
    }

    public static let cyan = Color(red: 0, green: 255, blue: 255)
    public static let orange = Color(red: 255, green: 153, blue: 26)

    var pixel: UInt32 { Snapshot.pixel(r: red, g: green, b: blue) }

    /// The same from parts of 0 to 1, and as them.
    init(_ c: LightPicture.RGB) {
      func byte(_ v: Double) -> UInt8 { UInt8((min(max(v, 0), 1) * 255).rounded()) }
      self.init(red: byte(c.r), green: byte(c.g), blue: byte(c.b))
    }
    var rgb: LightPicture.RGB { (Double(red) / 255, Double(green) / 255, Double(blue) / 255) }

    /// How opaque the labels' edges and arrows are in this colour, so the traces and the grid show through them
    /// where labels crowd: 0.8, which lets a fifth of what's under a mark through and keeps a bright colour (orange,
    /// pink, cyan, blue) over 3 to 1 against the graph's black. A darker colour is made more opaque, in steps of
    /// 0.05, until it has 3 to 1 there (a purple 0.95), and is solid where even that isn't enough.
    public var markAlpha: Double {
      func linear(_ value: Double) -> Double {
        value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
      }
      for step in 0...3 {
        let alpha = 0.8 + 0.05 * Double(step)
        // Over black, a mark at `alpha` shows each channel at that share of itself.
        let luminance =
          0.2126 * linear(alpha * Double(red) / 255) + 0.7152 * linear(alpha * Double(green) / 255)
          + 0.0722 * linear(alpha * Double(blue) / 255)
        if (luminance + 0.05) / 0.05 >= 3 { return alpha }
      }
      return 1
    }

    /// The colour as a translucent mark's pixel in a peaks' picture: its opacity in the pixel's top byte, for
    /// `PeakPicture.shown(_:over:)` to mix with the screen under it. Solid at 1.
    func pixel(alpha: Double) -> UInt32 {
      let byte = UInt32((min(max(alpha, 0), 1) * 255).rounded())
      return (UInt32(red) | UInt32(green) << 8 | UInt32(blue) << 16 | byte << 24).littleEndian
    }

    /// Whether black words read better on the colour than white ones (a label added by hand is filled in the labels'
    /// colour, which may be any accent colour): the greater contrast of the two, by the colour's luminance.
    public var takesDarkWords: Bool {
      func linear(_ byte: UInt8) -> Double {
        let value = Double(byte) / 255
        return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
      }
      let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
      return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05)
    }
  }
}

extension PeakHold.State {
  /// The hold's period, over its box and its list: "Peak hold, last 1:00", or "Peak hold, until cleared".
  public var title: String {
    guard let window else { return "Peak hold, until cleared" }
    let seconds = Int(window)
    let held = seconds >= 60 ? "\(seconds / 60):\(String(format: "%02d", seconds % 60))" : "\(seconds) s"
    return "Peak hold, last " + held
  }

  /// The box of readouts: the hold's period, then a peak a line in the order their levels came in (a peak whose
  /// level came in again later moves down): its number, when, the frequency and the level, as finely as the graph
  /// resolves, in the side list's unit (`PeakLog.natural`), "1  11:09:21 PM  915.200 MHz  −45 dBm", "5.746 GHz". None
  /// before the screen's labels are read, or without a peak.
  public func readouts(locale: Locale = .current, timeZone: TimeZone = .current, hours24: Bool = false) -> [String] {
    guard let scale, !peaks.isEmpty else { return [] }
    let perColumn = resolution ?? Double(scale.stop - scale.start) / GraphScale.columns(graph)
    let inOrder = peaks.sorted { ($0.time ?? .distantPast, $0.number) < ($1.time ?? .distantPast, $1.number) }
    return [title] + inOrder.compactMap { peak in
      guard let frequency = peak.frequency, let level = peak.level else { return nil }
      let when = peak.time.map { PeakHold.clock($0, locale: locale, timeZone: timeZone, hours24: hours24) + "  " } ?? ""
      let megahertz = PeakHold.frequency(frequency, resolution: perColumn).replacingOccurrences(of: " MHz", with: "")
      let natural = PeakLog.natural(frequency, megahertz: megahertz)
      return "\(peak.number)  " + when + natural.number + " " + natural.unit + "  "
        + PeakHold.level(level, resolution: abs(scale.perRow), unit: unit)
    }
  }
}

extension PeakHold.Peak {
  /// Written beside the peak when the peaks aren't listed in a box: when its level came in (without AM or PM, for
  /// room), its frequency to three figures in the side list's unit (`PeakHold.labelFrequency`) and its level to the
  /// decibel, a line each: "11:09:21", "911 MHz", "−58 dBm", in the tinySA's level unit when it's known (`unit`).
  /// Before the screen's labels are read, when only.
  public func label(
    locale: Locale = .current, timeZone: TimeZone = .current, hours24: Bool = false, unit: String? = nil
  ) -> [String] {
    var lines = time.map {
      [PeakHold.clock($0, locale: locale, timeZone: timeZone, dayPeriod: false, hours24: hours24)]
    } ?? []
    if let frequency, let level {
      lines.append(PeakHold.labelFrequency(frequency))
      lines.append(PeakHold.level(level, resolution: 1, unit: unit))
    }
    return lines.isEmpty ? ["\(number)"] : lines
  }
}

extension PeakHold {
  /// A frequency as a label writes it: in the side list's unit (kHz under 1 MHz, MHz under 1 GHz, GHz from there), to
  /// three significant figures, rounded: "918 MHz", "13.6 MHz", "5.75 GHz", "472 kHz". The unit is always the side
  /// list's for the value, so one that rounds up to a thousand stays in it: "1000 MHz" for 999.6 MHz.
  public static func labelFrequency(_ hertz: Int64) -> String {
    let (divisor, unit): (Double, String) =
      hertz < 1_000_000 ? (1e3, "kHz") : hertz < 1_000_000_000 ? (1e6, "MHz") : (1e9, "GHz")
    let value = Double(hertz) / divisor
    func decimals(_ value: Double) -> Int { value >= 100 ? 0 : value >= 10 ? 1 : 2 }
    var text = String(format: "%.\(decimals(value))f", value)
    // 99.96 makes "100.0": three figures are "100".
    if let rounded = Double(text), decimals(rounded) != decimals(value) {
      text = String(format: "%.\(decimals(rounded))f", value)
    }
    return text + " " + unit
  }

  /// A frequency in megahertz with as many decimals as a column of the graph resolves.
  public static func frequency(_ hertz: Int64, resolution: Double) -> String {
    let decimals = max(0, min(6, Int((-log10(max(resolution, 1) / 1e6)).rounded(.up))))
    return String(format: "%.\(decimals)f MHz", Double(hertz) / 1e6)
  }

  /// A level to the decibel, or the tenth where a row of the graph resolves that finely, in `unit` (dBm when it isn't
  /// known).
  public static func level(_ value: Double, resolution: Double, unit: String? = nil) -> String {
    levelNumber(value, resolution: resolution) + " " + (unit ?? LevelUnit.dBm.name)
  }

  /// The same without its unit: "−45", "−45.5", "0" (never "−0").
  public static func levelNumber(_ value: Double, resolution: Double) -> String {
    let decimals = resolution < 0.25 ? 1 : 0
    return String(format: "%.\(decimals)f", unsignedZero(value, decimals: decimals))
      .replacingOccurrences(of: "-", with: "−")
  }

  /// `value` to be written with `decimals`: zero where it rounds to zero, so it reads "0", not "−0" (−0.4 dBm is
  /// "0 dBm").
  public static func unsignedZero(_ value: Double, decimals: Int) -> Double {
    let factor = pow(10, Double(decimals))
    return (value * factor).rounded() == 0 ? 0 : value
  }

  /// The time of day to the second, as the Mac writes it: "11:09:21 PM"; without its AM or PM, "11:09:21"; on a
  /// 24-hour clock (`hours24`), "23:09:21" whatever the Mac's. Each second's text is worked out once and kept
  /// (`Clocks`): the side list's rows and the labels ask for the same few seconds on every redraw, and a formatter
  /// made for each took a few percent of a core.
  public static func clock(
    _ moment: Date, locale: Locale = .current, timeZone: TimeZone = .current, dayPeriod: Bool = true,
    hours24: Bool = false
  ) -> String {
    let key = Clocks.Key(
      second: moment.timeIntervalSinceReferenceDate.rounded(.down), locale: locale, timeZone: timeZone,
      dayPeriod: dayPeriod, hours24: hours24)
    if let text = Clocks.shared.text(for: key) { return text }
    let text = clockText(moment, locale: locale, timeZone: timeZone, dayPeriod: dayPeriod, hours24: hours24)
    Clocks.shared.keep(text, for: key)
    return text
  }

  /// Times of day as `clock` wrote them, by second and how: a few thousand at most, from any thread.
  final class Clocks: @unchecked Sendable {
    static let shared = Clocks()
    struct Key: Hashable {
      var second: TimeInterval
      var locale: Locale
      var timeZone: TimeZone
      var dayPeriod: Bool
      var hours24: Bool
    }
    private let lock = NSLock()
    private var texts: [Key: String] = [:]
    func text(for key: Key) -> String? { lock.locked { texts[key] } }
    func keep(_ text: String, for key: Key) {
      lock.locked {
        if texts.count >= 4096 { texts = [:] }
        texts[key] = text
      }
    }
  }

  private static func clockText(
    _ moment: Date, locale: Locale, timeZone: TimeZone, dayPeriod: Bool, hours24: Bool
  ) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    if hours24 {
      let time = calendar.dateComponents([.hour, .minute, .second], from: moment)
      return String(format: "%02d:%02d:%02d", time.hour ?? 0, time.minute ?? 0, time.second ?? 0)
    }
    let text = moment.formatted(
      Date.FormatStyle(date: .omitted, time: .standard, locale: locale, calendar: calendar, timeZone: timeZone))
    guard !dayPeriod else { return text }
    // The language's own time, its AM or PM taken out (a 24-hour clock has none).
    let names = DateFormatter()
    names.locale = locale
    var plain = text
    for symbol in [names.amSymbol, names.pmSymbol] where !(symbol ?? "").isEmpty {
      plain = plain.replacingOccurrences(of: symbol!, with: "")
    }
    return plain.trimmingCharacters(in: .whitespaces)
  }
}

/// The peak hold drawn into a picture of the screen (a GIF's frames, a screenshot), as the window draws it over the
/// screen: the held trace, a line in the hold's colour edged in black; with the peaks listed, each high peak's number
/// in a tag of that colour, placed as the labels are (right above its peak where there's room), and the readouts in a
/// black box edged in it, where the window puts them; else above each peak, when, the megahertz and the level in a
/// black box edged in the labels' colour. In few colours, its edges crisp and its words in eight shades over their
/// tags and boxes, so a GIF keeps every colour exact. In a light
/// picture the line, the labels and the box have the light window's colours (`Inks`).
struct PeakPicture {
  let width: Int
  let height: Int
  let scale: Int
  /// Rows of room for labels above the analyzer's picture, at the top of this one (`LabelRoom`): the screen's top row
  /// is this far down.
  let above: Int
  let look: PeakLook
  let locale: Locale
  let timeZone: TimeZone
  private let color: UInt32
  private let inks: Inks
  private let font: CTFont
  private let lineHeight: Int
  private let descent: CGFloat

  static let black = Snapshot.pixel(r: 0, g: 0, b: 0)
  static let white = Snapshot.pixel(r: 255, g: 255, b: 255)

  /// The colours a light picture's peaks differ in, `LabelColours` as pixels: the rest, the labels' places, sizes and
  /// words, is the same in both.
  private struct Inks {
    /// What the picture has where the screen has nothing, the analyzer's black or the light sheet: the held line's
    /// edges are in it.
    var ground: UInt32
    /// The held line.
    var line: UInt32
    /// The words on a label or the box, and what they're on.
    var words: UInt32
    var fill: UInt32
    /// The held line's flat part over nothing drawn (`PeakHold.flatOpacity`): mixed with the black in a dark picture,
    /// and see-through in a light one.
    var faint: UInt32?
    /// A label's edge and an arrow, as opaque as they are, and the box's edge.
    var edge: UInt32
    var arrow: UInt32
    var box: UInt32

    static func of(_ theme: PictureTheme, _ look: PeakLook) -> Inks {
      let mark = look.labelColor.pixel(alpha: look.labelColor.markAlpha)
      guard theme == .light else {
        return Inks(
          ground: black, line: look.color.pixel, words: white, fill: black, faint: nil, edge: mark, arrow: mark,
          box: look.color.pixel)
      }
      let line = PeakLook.Color(LightPicture.ink(look.color.rgb))
      let label = LabelColours.mark(look.labelColor.rgb)
      let box = LabelColours.mark(look.color.rgb)
      return Inks(
        ground: LightPicture.sheetPixel, line: line.pixel, words: PeakLook.Color(LabelColours.words).pixel,
        fill: PeakLook.Color(LabelColours.fill).pixel, faint: line.pixel(alpha: PeakHold.flatOpacity),
        edge: PeakLook.Color(label.edge).pixel(alpha: label.edgeOpacity),
        arrow: PeakLook.Color(label.arrow).pixel(alpha: label.arrowOpacity),
        box: PeakLook.Color(box.edge).pixel(alpha: box.edgeOpacity))
    }
  }
  /// Light or dark (`Inks`).
  let theme: PictureTheme

  /// For a picture `width` by `height` pixels, `scale` of them to each of the screen's, the screen `above` rows down
  /// from its top (room for labels above it).
  init(
    width: Int, height: Int, scale: Int, look: PeakLook, locale: Locale = .current, timeZone: TimeZone = .current,
    above: Int = 0, theme: PictureTheme = .dark
  ) {
    self.theme = theme
    inks = .of(theme, look)
    self.width = width
    self.height = height
    self.above = max(0, above)
    self.scale = max(scale, 1)
    self.look = look
    self.locale = locale
    self.timeZone = timeZone
    color = look.color.pixel
    // The window's size of words over the screen, legible at the screen's own size too.
    let size = max(8, 5.5 * CGFloat(self.scale))
    let base = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)!
    let descriptor = CTFontDescriptorCreateCopyWithFeature(
      CTFontCopyFontDescriptor(base), kNumberSpacingType as CFNumber, kMonospacedNumbersSelector as CFNumber)
    font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
    descent = CTFontGetDescent(font).rounded(.up)
    lineHeight = Int((CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)).rounded(.up))
  }

  /// What the hold covers, in its colours; 0 where it leaves the screen as it is. `memory`: where the labels went in
  /// the picture before (a GIF's moment before), which they keep where they can. `washes`: how much of the look's
  /// wash each new label shows, by its number (`LabelWash.level`).
  func pixels(
    for state: PeakHold.State, memory: LabelMemory? = nil, washes: [Int: Double] = [:], leaving: [Leaving] = [],
    drawn: DrawnLabels? = nil
  ) -> [UInt32] {
    var pixels = [UInt32](repeating: 0, count: width * height)
    // With Labels, a signal's tips are one label (`PeakHold.forLabels`), and a label leaving over a peak's top now
    // goes at once, its piece of the line with it, as no label of that peak could keep clear of it.
    let labelled = PeakHold.forLabels(state)
    let tops = labelled.peaks.map { peak -> CGPoint in
      let top = center(peak.column, peak.row)
      return CGPoint(x: top.x, y: top.y)
    }
    func spot(_ label: Leaving) -> PeakLabels.Taken {
      PeakLabels.Taken(
        rect: label.drawn.rect, arrow: label.drawn.arrow,
        line: label.drawn.line.map { kept in
          // Its peak where the line keeps it, standing out of the line as it is now (`PeakHold.line(_:keeping:)`).
          PeakHold.standing(kept, over: state.lineRows).map { run in
            run.map { p in
              let at = center(state.graph.left + p.i, p.row)
              return CGPoint(x: CGFloat(at.x), y: CGFloat(at.y))
            }
          }
        } ?? [])
    }
    var leaving =
      look.readouts == .labels
      ? leaving.filter { !spot($0).covers(tops, gap: CGFloat(PeakLabels.labelGap * scale)) } : leaving
    // With Labels, the labels laid out first: new ones keep clear of those leaving (`PeakLabels.Taken`), and one
    // leaving that leaves a new label no spot even at its smallest goes at once, as one over a top does.
    var layout: (lines: [[String]], tops: [CGPoint], places: [PeakLabels.Place], padding: Int)?
    if look.readouts == .labels {
      let fading = leaving.indices.filter { leaving[$0].shown > 0 }
      var gone = Set<Int>()
      layout = labelLayout(
        labelled, memory: memory, taken: fading.map { spot(leaving[$0]) },
        givingWay: { gone = Set($0.map { fading[$0] }) })
      leaving = leaving.indices.filter { !gone.contains($0) }.map { leaving[$0] }
    }
    // The leaving labels' peaks kept in the held line, whole and at full strength, till their labels have gone
    // (`PeakHold.line(_:keeping:)`), as the window draws it.
    drawLine(state, rows: PeakHold.line(state.lineRows, keeping: leaving.filter { $0.shown > 0 }.compactMap(\.drawn.line)),
      into: &pixels)
    switch look.readouts {
    case .box, .numbers:
      for label in leaving { dissolve(label, into: &pixels) }
      drawTags(state, memory: memory, drawn: drawn, into: &pixels)
      if look.readouts == .box { drawReadouts(state, into: &pixels) }
    case .labels:
      for label in leaving { dissolve(label, into: &pixels) }
      if let layout { drawLabels(labelled, layout: layout, washes: washes, drawn: drawn, into: &pixels) }
    }
    return pixels
  }

  /// A label as it was drawn: its words, where its box was, and its arrow, for it to fade out as it leaves.
  struct Drawn: Equatable {
    var lines: [String]
    var rect: CGRect
    var arrow: (from: CGPoint, to: CGPoint)?
    var byHand: Bool
    /// A number's tag (Box), not a label.
    var tag = false
    /// The held line's piece under its peak, valley to valley, as drawn (`PeakHold.kept`), drawn where it stands above
    /// the line drawn now (`PeakHold.standing`).
    var line: PeakHold.LineKept?

    static func == (a: Drawn, b: Drawn) -> Bool {
      a.lines == b.lines && a.rect == b.rect && a.byHand == b.byHand && a.tag == b.tag && a.arrow?.from == b.arrow?.from
        && a.arrow?.to == b.arrow?.to
        && a.line == b.line
    }
  }

  /// The labels a picture drew, by their numbers.
  final class DrawnLabels {
    var byNumber: [Int: Drawn] = [:]
  }

  /// A label leaving, drawn as it was and `shown` of it (from 1 to 0) as it fades out.
  struct Leaving: Equatable {
    var drawn: Drawn
    var shown: Double
  }

  /// The ordered dither's thresholds (a 4 × 4 Bayer matrix): a fading label keeps a pixel where its share shown is
  /// over the pixel's threshold. A dissolve of the label's own pixels brings no colour of its own, where a blend over
  /// the analyzer's picture brings new ones at every step, and a GIF holds 256.
  static let bayer: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map { (Double($0) + 0.5) / 16 }

  /// A label leaving, dissolved into `pixels` as much as it shows: its own pixels kept by the ordered dither.
  private func dissolve(_ label: Leaving, into pixels: inout [UInt32]) {
    guard label.shown > 0 else { return }
    var own = [UInt32](repeating: 0, count: width * height)
    if let arrow = label.drawn.arrow { drawArrow(arrow, into: &own) }
    let rect = label.drawn.rect
    if label.drawn.tag {
      drawTag(label.drawn.lines.first ?? "", rect: rect, byHand: label.drawn.byHand, into: &own)
    } else {
      let padding = 2 * scale + (labelEdge - 1)
      drawBox(
        label.drawn.lines, x: Int(rect.minX), y: Int(rect.minY), width: Int(rect.width), padding: padding,
        edge: label.drawn.byHand ? look.labelColor.pixel : inks.edge,
        centred: true, filled: label.drawn.byHand, darkWords: look.labelColor.takesDarkWords, edgeWidth: labelEdge,
        clear: !label.drawn.byHand, wash: 0, into: &own)
    }
    keep(own, label.shown, into: &pixels)
  }

  /// `own`'s pixels kept in `pixels` by the ordered dither, as much as `shown`.
  private func keep(_ own: [UInt32], _ shown: Double, into pixels: inout [UInt32]) {
    for y in 0..<height {
      for x in 0..<width where own[y * width + x] != 0 && Self.bayer[(y % 4) * 4 + x % 4] < shown {
        pixels[y * width + x] = own[y * width + x]
      }
    }
  }

  /// The middle of one of the screen's pixels, in the picture's.
  private func center(_ column: Int, _ row: Int) -> (x: Int, y: Int) {
    (column * scale + scale / 2, row * scale + scale / 2 + above)
  }

  /// `rows`: the line as drawn, `state`'s own unless leaving labels' peaks are kept in it.
  private func drawLine(_ state: PeakHold.State, rows: [Int?]? = nil, into pixels: inout [UInt32]) {
    let rows = rows ?? state.lineRows
    let thickness = max(1, Int((0.75 * Double(scale)).rounded()))
    var line = [Bool](repeating: false, count: width * height)
    var edge = line
    var faint = line
    // With Line at peak minimum, the flat part faint, with no dark edge, and what rises above it at full strength,
    // as the window draws it (`PeakHold.risen`).
    let risen = PeakHold.risen(state, rows: rows)
    var previous: (x: Int, y: Int)?
    for (i, row) in rows.enumerated() {
      guard let row else {
        previous = nil
        continue
      }
      let point = center(state.graph.left + i, row)
      if let risen, !risen[i] {
        stroke(from: previous ?? point, to: point, thickness: thickness, into: &faint)
      } else {
        stroke(from: previous ?? point, to: point, thickness: thickness, into: &line)
        stroke(from: previous ?? point, to: point, thickness: thickness + 2, into: &edge)
      }
      previous = point
    }
    if risen != nil {
      for i in pixels.indices where faint[i] && !edge[i] {
        pixels[i] = inks.faint ?? Self.mix(pixels[i], inks.line, PeakHold.flatOpacity)
      }
    }
    for i in pixels.indices where edge[i] { pixels[i] = line[i] ? inks.line : inks.ground }
  }

  /// `over` laid on `under` at `amount` (0 to 1), opaque.
  static func mix(_ under: UInt32, _ over: UInt32, _ amount: Double) -> UInt32 {
    let (a, b) = (Snapshot.rgb(under), Snapshot.rgb(over))
    func part(_ x: UInt8, _ y: UInt8) -> UInt8 { UInt8((Double(x) * (1 - amount) + Double(y) * amount).rounded()) }
    return Snapshot.pixel(r: part(a.r, b.r), g: part(a.g, b.g), b: part(a.b, b.b))
  }

  /// A straight line `thickness` pixels across, square pen.
  private func stroke(from a: (x: Int, y: Int), to b: (x: Int, y: Int), thickness: Int, into mask: inout [Bool]) {
    let steps = max(abs(b.x - a.x), abs(b.y - a.y), 1)
    let back = thickness / 2
    for k in 0...steps {
      let x = a.x + (b.x - a.x) * k / steps - back
      let y = a.y + (b.y - a.y) * k / steps - back
      for py in Self.within(y, y + thickness, height) {
        for px in Self.within(x, x + thickness, width) { mask[py * width + px] = true }
      }
    }
  }

  /// The readouts' box, hanging from the emptiest spot the hold found, kept inside the graph: past ten peaks, two
  /// columns of them under the hold's period, so the box isn't as tall as the graph.
  private func drawReadouts(_ state: PeakHold.State, into pixels: inout [UInt32]) {
    guard let readouts = readouts(state) else { return }
    let (title, columns, widths, box) = readouts
    let (x, y) = (Int(box.minX), Int(box.minY))
    let rows = 1 + (columns.map(\.count).max() ?? 0)
    drawBox(
      [title] + Array(repeating: "", count: rows - 1), x: x, y: y, width: Int(box.width), padding: 3 * scale,
      edge: inks.box, into: &pixels)
    var left = x + 3 * scale
    for (column, width) in zip(columns, widths) {
      for (i, line) in column.enumerated() {
        write(
          line, x: left, y: y + 3 * scale + (i + 1) * lineHeight, ink: inks.words, over: inks.fill, into: &pixels)
      }
      left += width + 8 * scale
    }
  }

  /// Where the readouts' box is drawn.
  func readoutsBox(_ state: PeakHold.State) -> CGRect? { readouts(state)?.box }

  /// The readouts, their columns' widths and their box.
  private func readouts(_ state: PeakHold.State) -> (title: String, columns: [[String]], widths: [Int], box: CGRect)? {
    let lines = state.readouts(locale: locale, timeZone: timeZone, hours24: look.hours24)
    guard let title = lines.first else { return nil }
    let padding = 3 * scale
    let peaks = Array(lines.dropFirst())
    let split = peaks.count > 10 ? (peaks.count + 1) / 2 : peaks.count
    let columns = [Array(peaks.prefix(split)), Array(peaks.dropFirst(split))].filter { !$0.isEmpty }
    let widths = columns.map { $0.map(measure).max() ?? 0 }
    let inside = max(measure(title), widths.reduce(0, +) + 8 * scale * max(widths.count - 1, 0))
    let rows = 1 + (columns.map(\.count).max() ?? 0)
    let box = (width: inside + 2 * padding, height: rows * lineHeight + 2 * padding)
    let x = Int(state.readoutsLeft(width: Double(box.width) / Double(scale)) * Double(scale))
    let y = max(0, state.quietSpot.y * scale) + above
    return (title, columns, widths, CGRect(x: x, y: y, width: box.width, height: box.height))
  }

  /// Each peak's label by it (above it, where there's room), inside the graph.
  private func drawLabels(
    _ state: PeakHold.State, layout: (lines: [[String]], tops: [CGPoint], places: [PeakLabels.Place], padding: Int),
    washes: [Int: Double] = [:], drawn: DrawnLabels? = nil, into pixels: inout [UInt32]
  ) {
    if let drawn {
      drawn.byNumber = [:]
      for (k, peak) in state.peaks.enumerated() {
        let place = layout.places[k]
        drawn.byNumber[peak.number] = Drawn(
          lines: layout.lines[k], rect: place.rect, arrow: place.arrowStart.map { ($0, layout.tops[k]) },
          byHand: peak.byHand, line: state.kept(under: peak))
      }
    }
    for (place, top) in zip(layout.places, layout.tops) {
      if let start = place.arrowStart { drawArrow((start, top), into: &pixels) }
    }
    for (peak, (lines, place)) in zip(state.peaks, zip(layout.lines, layout.places)) {
      let rect = place.rect
      drawBox(
        lines, x: Int(rect.minX), y: Int(rect.minY), width: Int(rect.width), padding: layout.padding,
        edge: peak.byHand ? look.labelColor.pixel : inks.edge,
        centred: true, filled: peak.byHand, darkWords: look.labelColor.takesDarkWords, edgeWidth: labelEdge,
        clear: !peak.byHand, wash: peak.byHand ? 0 : washes[peak.number] ?? 0, into: &pixels)
    }
  }

  /// Each peak's number in a tag of the hold's colour, placed as the labels are: right above its peak, centred, where
  /// there's room; else higher with an arrow, aside or below.
  private func drawTags(
    _ state: PeakHold.State, memory: LabelMemory?, drawn: DrawnLabels? = nil, into pixels: inout [UInt32]
  ) {
    let layout = tagLayout(state, memory: memory)
    for (place, top) in zip(layout.places, layout.tops) {
      if let start = place.arrowStart { drawArrow((start, top), into: &pixels) }
    }
    drawn?.byNumber = [:]
    for (k, (peak, (number, place))) in zip(state.peaks, zip(layout.numbers, layout.places)).enumerated() {
      drawTag(number, rect: place.rect, byHand: peak.byHand, into: &pixels)
      drawn?.byNumber[peak.number] = Drawn(
        lines: [number], rect: place.rect, arrow: place.arrowStart.map { ($0, layout.tops[k]) }, byHand: peak.byHand,
        tag: true, line: state.kept(under: peak))
    }
  }

  /// A number's tag in the hold's colour (one added by hand in the labels' colour), its number in black or white.
  private func drawTag(_ number: String, rect: CGRect, byHand: Bool, into pixels: inout [UInt32]) {
    let box = (x: Int(rect.minX), y: Int(rect.minY), width: Int(rect.width), height: Int(rect.height))
    let under = byHand ? look.labelColor.pixel : color
    fill(box, under, into: &pixels)
    let ink = byHand && !look.labelColor.takesDarkWords ? Self.white : Self.black
    write(number, x: box.x + (box.width - measure(number)) / 2, y: box.y, ink: ink, over: under, into: &pixels)
  }

  /// The peaks' numbers, their peaks' tops and where their tags go, in the picture's pixels.
  func tagLayout(
    _ state: PeakHold.State, memory: LabelMemory? = nil
  ) -> (numbers: [String], tops: [CGPoint], places: [PeakLabels.Place]) {
    let numbers = state.peaks.map { "\($0.number)" }
    let sizes = numbers.map { [CGSize(width: measure($0) + 4 * scale, height: lineHeight)] }
    let (tops, places, _) = place(sizes, [.full], for: state, gap: PeakLabels.tagGap, memory: memory)
    return (numbers, tops, places)
  }

  /// The peaks' labels, their words, their peaks' tops and where they go, in the picture's pixels.
  func labelLayout(
    _ state: PeakHold.State, memory: LabelMemory? = nil, taken: [PeakLabels.Taken] = [],
    givingWay: ((Set<Int>) -> Void)? = nil
  ) -> (lines: [[String]], tops: [CGPoint], places: [PeakLabels.Place], padding: Int) {
    // The words as far from the edge's inside as they were from a one-pixel edge.
    let padding = 2 * scale + (labelEdge - 1)
    let labels = state.peaks.map {
      $0.label(locale: locale, timeZone: timeZone, hours24: look.hours24, unit: state.unit)
    }
    let forms = PeakLabels.forms
    let sizes = labelSizes(labels, forms: forms)
    let (tops, places, chosen) = place(
      sizes, forms, for: state, gap: PeakLabels.labelGap, memory: memory, taken: taken, givingWay: givingWay)
    let lines = labels.indices.map { PeakLabels.lines(labels[$0], in: chosen[$0]) }
    return (lines, tops, places, padding)
  }

  /// How many of `state`'s labels a layout draws smaller than whole, `memory` where they went before: a GIF's third row
  /// of room is only for sparing one (`GIF.render`).
  func labelsSmaller(_ state: PeakHold.State, memory: LabelMemory? = nil) -> Int {
    let labelled = PeakHold.forLabels(state)
    let labels = labelled.peaks.map {
      $0.label(locale: locale, timeZone: timeZone, hours24: look.hours24, unit: labelled.unit)
    }
    let forms = PeakLabels.forms
    let (_, _, chosen) = place(labelSizes(labels, forms: forms), forms, for: labelled, gap: PeakLabels.labelGap, memory: memory)
    return chosen.filter { $0 != forms.first }.count
  }

  /// What `state`'s labels give up laid out afresh in this picture (`LabelRoom.need`), and how far down from the
  /// screen's top the highest of them starts, in this picture's pixels: under 0 in the room above it.
  func labelNeed(_ state: PeakHold.State) -> (need: LabelRoom.Need, highest: CGFloat) {
    let labelled = PeakHold.forLabels(state)
    let labels = labelled.peaks.map {
      $0.label(locale: locale, timeZone: timeZone, hours24: look.hours24, unit: labelled.unit)
    }
    let forms = PeakLabels.forms
    let placed = place(labelSizes(labels, forms: forms), forms, for: labelled, gap: PeakLabels.labelGap, memory: nil)
    let around = labelSurroundings(labelled)
    let need = LabelRoom.need(
      zip(placed.places, placed.forms).map { ($0, $1) }, tops: placed.tops, whole: forms.first ?? .full,
      gap: CGFloat(PeakLabels.labelGap * scale), trace: around.trace, within: around.bounds)
    let highest = placed.places.filter { $0.rect != .zero }.map(\.rect.minY).min() ?? CGFloat(height)
    return (need, highest - CGFloat(above))
  }

  /// Each label's size in every form it may take: whole, and smaller where it doesn't fit whole near its peak.
  func labelSizes(_ labels: [[String]], forms: [PeakLabels.Form]) -> [[CGSize]] {
    let padding = 2 * scale + (labelEdge - 1)
    return labels.indices.map { k in
      forms.map { form in
        let lines = PeakLabels.lines(labels[k], in: form)
        return CGSize(
          width: (lines.map(measure).max() ?? 0) + 2 * padding, height: lines.count * lineHeight + 2 * padding)
      }
    }
  }

  /// Where boxes of `sizes` go, one for each of `state`'s peaks, in the picture's pixels, and the peaks' tops: as
  /// `PeakLabels` places labels, `gap` of the screen's pixels from their peaks, the oldest peak's first, inside the
  /// graph, off the held line and the other tops where they can, each where it went in the picture before unless it
  /// must move (`memory`).
  private func place(
    _ sizes: [[CGSize]], _ forms: [PeakLabels.Form], for state: PeakHold.State, gap: Int, memory: LabelMemory?,
    taken: [PeakLabels.Taken] = [], givingWay: ((Set<Int>) -> Void)? = nil
  ) -> (tops: [CGPoint], places: [PeakLabels.Place], forms: [PeakLabels.Form]) {
    let (tops, graph, words, trace, others) = labelSurroundings(state, gap: gap)
    let order = state.peaks.indices.sorted {
      (state.peaks[$0].time ?? .distantPast, state.peaks[$0].number)
        < (state.peaks[$1].time ?? .distantPast, state.peaks[$1].number)
    }
    // The same as the last layout went by (only the held line's levels changed): the same places, not worked out again.
    let inputs = LabelMemory.Inputs(
      since: state.since, numbers: state.peaks.map(\.number), tops: tops, sizes: sizes, forms: forms, bounds: graph,
      gap: CGFloat(gap * scale), words: words, taken: taken)
    // A signal's tips joined as one: its arrow points at a real tip (`PeakLabels.aimed`).
    let tips = state.peaks.map { peak in peak.tip.map { tip -> CGPoint in let p = center(tip, peak.row); return CGPoint(x: p.x, y: p.y) } }
    func aimed(_ places: [PeakLabels.Place]) -> (places: [PeakLabels.Place], tops: [CGPoint]) {
      let settled = PeakLabels.homed(
        places, tops: tops, within: graph, gap: CGFloat(gap * scale), trace: trace, words: words, others: others,
        around: taken)
      return PeakLabels.aimed(
        settled, tops: tops, tips: tips, within: graph, gap: CGFloat(gap * scale), trace: trace, words: words,
        others: others, around: taken)
    }
    let previous = memory?.previous(for: state) ?? []
    // As in the window (`PeakOverlay.layOut`): a label doesn't go back onto a spot it left a moment ago while where it is
    // now is still clean, with room above the picture or none, and with room, a crowd around a label far from its peak
    // is laid out afresh where that's clearly nearer.
    let moment = state.times.compactMap { $0 }.max() ?? Date()
    func notBack(_ places: [PeakLabels.Place], reused: Bool) -> [PeakLabels.Place] {
      guard let memory else { return places }
      return PeakLabels.notBack(
        places, previous: previous, numbers: state.peaks.map(\.number), memory: memory, at: moment, tops: tops,
        within: graph, gap: CGFloat(gap * scale), trace: trace, words: words, others: others, taken: taken,
        reused: reused)
    }
    if let memory, let again = memory.reused(inputs, others: others) {
      // The guard on the layout itself, before the labels are homed and their arrows aimed, as in the window.
      let aim = aimed(notBack(again.map(\.place), reused: true))
      return (aim.tops, aim.places, again.map(\.form))
    }
    var gone = Set<Int>()
    memory?.markSolver(0)
    var formed = PeakLabels.place(
      forms: sizes, forms, at: tops, order: order, within: graph, gap: CGFloat(gap * scale), trace: trace,
      previous: previous, previousForms: memory?.previousForms(for: state) ?? [],
      others: others, words: words, around: taken, givingWay: { gone = $0 }, tips: tips, numbers: state.peaks.map(\.number),
      memory: memory, now: state.times.compactMap { $0 }.max())
    if above > 0, let memory,
      let crowd = PeakLabels.crowdLayout(
        formed, sizes: sizes, forms, tops: tops, order: order, within: graph, gap: CGFloat(gap * scale), trace: trace,
        previous: previous, previousForms: memory.previousForms(for: state), others: others, words: words,
        taken: taken, tips: tips, numbers: state.peaks.map(\.number), memory: memory, at: moment)
    {
      formed = crowd.placed
      gone = crowd.gone
    }
    if !gone.isEmpty { givingWay?(gone) }
    let kept = notBack(formed.map(\.place), reused: false)
    for i in formed.indices where i < kept.count { formed[i].place = kept[i] }
    let aim = aimed(formed.map(\.place))
    memory?.remember(aim.places, forms: forms.count > 1 ? formed.map(\.form) : [], for: state)
    memory?.noteLayout(inputs, formed, others: others)
    return (aim.tops, aim.places, formed.map(\.form))
  }

  /// What the labels are placed among, in the picture's pixels: the peaks' tops, the graph they stay inside (a few
  /// pixels clear of the left panel's words, whose lines run up to the graph), the tinySA's own words on it, the held
  /// line (which labels keep off where they can) and the line's tops without a label.
  func labelSurroundings(_ state: PeakHold.State, gap: Int = PeakLabels.labelGap) -> (
    tops: [CGPoint], bounds: CGRect, words: [CGRect], trace: [CGPoint?], others: [CGPoint]
  ) {
    func point(_ column: Int, _ row: Int) -> CGPoint {
      let p = center(column, row)
      return CGPoint(x: p.x, y: p.y)
    }
    // The graph, and the room above the screen where there's some.
    let bounds = PeakLabels.bounds(state.graph, scale: CGFloat(scale), above: CGFloat(above), step: CGFloat(gap * scale))
      .offsetBy(dx: 0, dy: CGFloat(above))
    let words = state.words.map {
      CGRect(x: $0.x * scale, y: $0.y * scale + above, width: $0.width * scale, height: $0.height * scale)
    } + PeakLabels.panel(state.graph, scale: CGFloat(scale), above: CGFloat(above)).map {
      $0.offsetBy(dx: 0, dy: CGFloat(above))
    }
    let trace = state.lineRows.enumerated().map { i, row in row.map { point(state.graph.left + i, $0) } }
    let others = PeakHold.unlabelled(in: state).map { point($0.column, $0.row) }
    return (state.peaks.map { point($0.column, $0.row) }, bounds, words, trace, others)
  }

  /// A line in the labels' colour from a label to its peak's top, its head there.
  private func drawArrow(_ arrow: (from: CGPoint, to: CGPoint), into pixels: inout [UInt32]) {
    let (from, to) = arrow
    let length = hypot(to.x - from.x, to.y - from.y)
    guard length > 1 else { return }
    let (ux, uy) = ((to.x - from.x) / length, (to.y - from.y) / length)
    let head = CGFloat(5 * scale)
    let base = CGPoint(x: to.x - ux * head, y: to.y - uy * head)
    var mask = [Bool](repeating: false, count: width * height)
    stroke(from: (Int(from.x), Int(from.y)), to: (Int(base.x), Int(base.y)), thickness: scale, into: &mask)
    // The head: a triangle, its tip at the top.
    let side = CGFloat(2.5 * Double(scale))
    let corners = [
      to, CGPoint(x: base.x - uy * side, y: base.y + ux * side), CGPoint(x: base.x + uy * side, y: base.y - ux * side),
    ]
    let xs = corners.map(\.x)
    let ys = corners.map(\.y)
    func sign(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
      (p.x - b.x) * (a.y - b.y) - (a.x - b.x) * (p.y - b.y)
    }
    for y in Self.within(Int(ys.min()!.rounded(.down)), Int(ys.max()!.rounded(.up)) + 1, height) {
      for x in Self.within(Int(xs.min()!.rounded(.down)), Int(xs.max()!.rounded(.up)) + 1, width) {
        let p = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
        let (d1, d2, d3) = (
          sign(p, corners[0], corners[1]), sign(p, corners[1], corners[2]), sign(p, corners[2], corners[0])
        )
        let inside = !((d1 < 0 || d2 < 0 || d3 < 0) && (d1 > 0 || d2 > 0 || d3 > 0))
        if inside { mask[y * width + x] = true }
      }
    }
    // A little translucent, as the labels' edges are: what's under an arrow shows through it.
    for i in pixels.indices where mask[i] { pixels[i] = inks.arrow }
  }

  /// A label's background: black, mostly opaque, as the window's.
  static let boxAlpha = 0.72
  /// A label's edge in the picture's pixels: two at twice the analyzer's size or more (the window's two points),
  /// one in a picture at the analyzer's own size.
  var labelEdge: Int { scale >= 2 ? 2 : 1 }

  /// A letter's soft edge on a translucent background: `ink` covering `share` of the pixel, the rest `under` at
  /// `through`. One translucent pixel that shows over any screen as the two layers would.
  static func soft(_ ink: UInt32, _ share: Double, over under: UInt32, through: Double) -> UInt32 {
    let alpha = share + (1 - share) * through
    let (r, g, b) = Snapshot.rgb(ink)
    let (r2, g2, b2) = Snapshot.rgb(under)
    func mixed(_ ink: UInt8, _ under: UInt8) -> UInt8 {
      UInt8(min(255, ((share * Double(ink) + (1 - share) * through * Double(under)) / alpha).rounded()))
    }
    return PeakLook.Color(red: mixed(r, r2), green: mixed(g, g2), blue: mixed(b, b2)).pixel(alpha: alpha)
  }

  /// A pixel of the peaks' picture as a GIF or a screenshot shows it over the screen's pixel under it: the
  /// picture's own where it's solid, the screen's where it has nothing, and the two mixed where it's a translucent
  /// mark (a label's edge or background, an arrow), by the opacity in its top byte.
  static func shown(_ mark: UInt32, over screen: UInt32) -> UInt32 {
    guard mark != 0 else { return screen }
    let value = UInt32(littleEndian: mark)
    let alpha = Int(value >> 24)
    guard alpha < 255 else { return mark }
    let (r, g, b) = Snapshot.rgb(mark)
    let (r2, g2, b2) = Snapshot.rgb(screen)
    func mixed(_ over: UInt8, _ under: UInt8) -> UInt8 { UInt8((Int(over) * alpha + Int(under) * (255 - alpha) + 127) / 255) }
    return Snapshot.pixel(r: mixed(r, r2), g: mixed(g, g2), b: mixed(b, b2))
  }

  /// White words on black, or black on white in a light picture, in a box edged in `edge` (the hold's colour for its box, the labels' for a label), each line
  /// `centred` (a label's) or from the left; `filled` (a label added by hand), words on the edge's colour, black or
  /// white as reads better on it (`darkWords`).
  private func drawBox(
    _ lines: [String], x: Int, y: Int, width boxWidth: Int, padding: Int, edge: UInt32, centred: Bool = false,
    filled: Bool = false, darkWords: Bool = true, edgeWidth: Int = 1, clear: Bool = false, wash: Double = 0,
    into pixels: inout [UInt32]
  ) {
    let boxHeight = lines.count * lineHeight + 2 * padding
    fill((x, y, boxWidth, boxHeight), edge, into: &pixels)
    // A label's background lets a little of the screen through (`clear`), as its edge does; the hold's box is solid.
    // A new label's is washed in the look's colour (`LabelWash`), as much of it as `wash` says.
    let (background, through) = clear ? labelBackground(wash: wash) : (PeakLook.Color(red: 0, green: 0, blue: 0), 1)
    let (ink, under) =
      filled ? (darkWords ? Self.black : Self.white, edge) : (inks.words, clear ? background.pixel : inks.fill)
    let inside = clear ? background.pixel(alpha: through) : inks.fill
    if !filled {
      fill(
        (x + edgeWidth, y + edgeWidth, boxWidth - 2 * edgeWidth, boxHeight - 2 * edgeWidth), inside, into: &pixels)
    }
    for (i, line) in lines.enumerated() {
      let left = centred ? x + (boxWidth - measure(line)) / 2 : x + padding
      write(
        line, x: left, y: y + padding + i * lineHeight, ink: ink, over: under,
        through: clear && !filled ? through : 1, into: &pixels)
    }
  }

  /// A label's background in this picture, and how opaque, with `amount` of the look's wash.
  private func labelBackground(wash amount: Double) -> (PeakLook.Color, Double) {
    guard theme == .light else { return Self.labelBackground(wash: amount, look.wash) }
    let made = LabelColours.background(washed: look.wash == nil ? 0 : amount, in: (look.wash?.color ?? .orange).rgb)
    return (PeakLook.Color(made.color), made.opacity)
  }

  /// A dark label's background, and how opaque: black at `boxAlpha`, or with `amount` of a wash, its colour at the wash's
  /// strength times that as it shows over black, a little more opaque.
  static func labelBackground(wash amount: Double, _ wash: LabelWash?) -> (PeakLook.Color, Double) {
    guard let wash, amount > 0 else { return (PeakLook.Color(red: 0, green: 0, blue: 0), boxAlpha) }
    let a = wash.strength * min(amount, 1)
    let alpha = boxAlpha + (1 - boxAlpha) * a
    // Drawn over black, a colour shows as its components times its alpha: the wash's colour times `a` there.
    func part(_ c: UInt8) -> UInt8 { UInt8(min(255, (Double(c) * a / alpha).rounded())) }
    let color = wash.color
    return (PeakLook.Color(red: part(color.red), green: part(color.green), blue: part(color.blue)), alpha)
  }

  private func fill(_ box: (x: Int, y: Int, width: Int, height: Int), _ color: UInt32, into pixels: inout [UInt32]) {
    for y in Self.within(box.y, box.y + box.height, height) {
      for x in Self.within(box.x, box.x + box.width, width) { pixels[y * width + x] = color }
    }
  }

  /// From `start` up to `end`, inside 0 up to `limit`: empty where they don't meet.
  private static func within(_ start: Int, _ end: Int, _ limit: Int) -> Range<Int> {
    let (low, high) = (max(start, 0), min(end, limit))
    return low < high ? low..<high : 0..<0
  }

  private func line(_ text: String) -> CTLine {
    CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [
          NSAttributedString.Key(kCTFontAttributeName as String): font,
          NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
  }

  private func measure(_ text: String) -> Int {
    Int(CTLineGetTypographicBounds(line(text), nil, nil, nil).rounded(.up))
  }

  /// `text` from its top left at `x`, `y`, in `ink` over `under` (what's there already), in eight shades.
  /// `text` in `ink` over `under`, a letter's soft edge a mix of the two. `through`: how opaque `under` is where
  /// it's a label's background, so a soft edge lets as much of the screen through as the background beside it does.
  private func write(
    _ text: String, x: Int, y: Int, ink: UInt32, over under: UInt32, through: Double = 1, into pixels: inout [UInt32]
  ) {
    let textWidth = measure(text)
    guard textWidth > 0 else { return }
    var coverage = [UInt8](repeating: 0, count: textWidth * lineHeight)
    coverage.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: textWidth, height: lineHeight, bitsPerComponent: 8, bytesPerRow: textWidth,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return }
      context.setShouldSmoothFonts(false)
      context.setFillColor(gray: 1, alpha: 1)
      context.textPosition = CGPoint(x: 0, y: descent)
      CTLineDraw(line(text), context)
    }
    let top = CaptionStrip.levels - 1
    for row in 0..<lineHeight where y + row >= 0 && y + row < height {
      for column in 0..<textWidth where x + column >= 0 && x + column < width {
        let level = (Int(coverage[row * textWidth + column]) * top + 127) / 255
        guard level > 0 else { continue }
        pixels[(y + row) * width + x + column] =
          through < 1 && level < top
          ? Self.soft(ink, Double(level) / Double(top), over: under, through: through)
          : CaptionStrip.blend(under, ink, level)
      }
    }
  }
}
