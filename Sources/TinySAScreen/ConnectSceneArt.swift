import AppKit
import TinySAKit

/// The parts of the connect scene drawn, each once at the size it's shown at, in the scene's own units from the top
/// left (`ConnectSceneStory`): the MacBook Pro with the app's window on it, the tinySA, the plug, the switch, the
/// words. The window on the Mac is the person's own: its title bar in their look and theme colour, as Settings' themes
/// have it (`ThemeArtwork`), and the analyzer's picture as the window draws it (`WindowPicture`). Nothing is drawn
/// behind the scene, so the window's sheet or glass is what it lies on.
@MainActor
struct ConnectSceneArt {
  typealias Story = ConnectSceneStory

  /// The window's look.
  enum Look: String { case dark, light, glass }

  let look: Look
  /// The colour of the signal and of the ring round the port, the theme's; and of the labels' edges.
  let theme: CGColor
  let labels: CGColor
  /// The words, and the plainer ones.
  let ink: CGColor
  let dim: CGColor
  let pictures: Pictures

  // MARK: Colours

  nonisolated static func grey(_ level: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: level, green: level, blue: level, alpha: alpha)
  }
  nonisolated static func hex(_ v: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
      srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255,
      alpha: alpha)
  }

  var isLight: Bool { look == .light }
  /// How strong the shadows are.
  var shadow: CGFloat { isLight ? 0.28 : 0.55 }
  /// The cable: its edge, its body and the light along it.
  var cable: (edge: CGColor, body: CGColor, light: CGColor) {
    isLight ? (Self.hex(0x9A9EA4), Self.hex(0xF1F2F4), Self.grey(1)) : (Self.hex(0x8F949B), Self.hex(0xE9EBEE), Self.grey(1))
  }
  /// The circle with the switch.
  var circle: (fill: CGColor, line: CGColor) {
    isLight ? (Self.hex(0xF7F7F8), Self.hex(0xA4A9B0)) : (Self.hex(0x303338), Self.hex(0x767C85))
  }
  /// ON while it is.
  var on: CGColor { isLight ? Self.hex(0x128A35) : Self.hex(0x32D158) }
  /// OFF and ON in the circle, and the one that isn't so.
  var circleInk: (CGColor, CGColor) {
    isLight ? (Self.hex(0x16181B), Self.hex(0x74797F)) : (Self.hex(0xF3F4F6), Self.hex(0x8D939B))
  }

  // MARK: The analyzer's picture

  /// The analyzer's screen the themes' pictures are drawn from (Resources/ThemeArt), whole and without its traces and
  /// waterfall, on the tinySA and in the window. Without the file there's none, and the screens stay empty.
  struct Pictures {
    struct Pair {
      var whole: CGImage
      var bare: CGImage
    }
    struct Label {
      /// Its peak's column and row on the analyzer's screen.
      var x: Int
      var y: Int
      var lines: [String]
    }

    var device: Pair?
    var window: Pair?
    var labels: [Label] = []
    /// The window's title bar and the sheet under it.
    var bar: CGImage?
    var sheet = ConnectSceneArt.hex(0x202020)

    /// The graph's part of the screen and the waterfall's, in its pixels: where the traces and the waterfall are drawn.
    static let graph = CGRect(x: 30, y: 0, width: 450, height: 240.5)
    static let waterfall = CGRect(x: 30, y: 241, width: 450, height: 70)
    /// Where the labels' peaks are looked for: the highest in each of these columns.
    private static let peaks = [40...60, 176...200, 255...285, 385...410]

    init(look: Look, colour: ThemeColor) {
      if let url = ThemeArtwork.file("toolbar-\(look.rawValue)-\(colour.rawValue)", "png") { bar = Self.image(url) }
      if let url = ThemeArtwork.file("toolbar-\(look.rawValue)", "txt"),
        let words = try? String(contentsOf: url, encoding: .utf8).split(separator: "\n").first?.split(separator: " "),
        case let levels = words.dropFirst().compactMap({ Double($0) }), levels.count == 3
      {
        sheet = CGColor(srgbRed: levels[0] / 255, green: levels[1] / 255, blue: levels[2] / 255, alpha: 1)
      }
      guard let whole = ThemeArtwork.source?.screen, whole.width == 480, whole.height == 320 else { return }
      let (bare, tops) = Self.withoutTraces(whole)
      guard let image = whole.image(), let empty = bare.image() else { return }
      device = Pair(whole: image, bare: empty)
      let space = CGColorSpace(name: CGColorSpace.sRGB)!
      func inWindow(_ image: CGImage) -> CGImage? {
        WindowPicture().picture(image, in: space, clear: true, floor: LightPicture.blackFloor, light: look == .light)
      }
      if let image = inWindow(image), let empty = inWindow(empty) { window = Pair(whole: image, bare: empty) }
      // The frame's own span and levels: 902 to 928 MHz across, 20 dBm at the fifth row, 10 dB in 24 rows.
      labels = Self.peaks.compactMap { columns in
        guard let x = columns.min(by: { tops[$0] < tops[$1] }), tops[x] < whole.height else { return nil }
        let mhz = Int((902 + Double(x - 30) / 445 * 26).rounded())
        let dbm = Int((20 - Double(tops[x] - 5) / 24 * 10).rounded())
        return Label(x: x, y: tops[x], lines: ["\(mhz) MHz", "\(dbm < 0 ? "−" : "")\(abs(dbm)) dBm"])
      }
    }

    private static func image(_ url: URL) -> CGImage? {
      CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    /// The screen as it is before its first sweep, its grid whole where a trace lay over it, and the green trace's top
    /// row in each column.
    private static func withoutTraces(_ screen: Snapshot) -> (Snapshot, [Int]) {
      let (width, columns, rows) = (screen.width, Int(graph.minX)..<screen.width, 0..<240)
      var pixels = screen.pixels
      var tops = [Int](repeating: .max, count: width)
      let black = UInt32(0xFF00_0000).littleEndian
      var taken: [(x: Int, y: Int)] = []
      for y in rows {
        for x in columns {
          let (r, g, b) = screen.rgb(x: x, y: y)
          // The words and the grid on the graph have no colour: what has one is a trace.
          guard Int(max(r, g, b)) - Int(min(r, g, b)) > 40 else { continue }
          if g > 90, Double(g) > Double(r) * 1.3 { tops[x] = min(tops[x], y) }
          pixels[y * width + x] = black
          taken.append((x, y))
        }
      }
      // The grid's lines are dotted, a pixel in two: a row or a column with most of every other pixel in one grey, where
      // no trace lies over it. A dot under a trace comes back.
      let covered = Set(taken.map { $0.y * width + $0.x })
      func dots(_ line: [Int]) -> [Int: UInt32] {
        for odd in 0...1 {
          let half = line.enumerated().filter { $0.offset % 2 == odd }.map(\.element)
          let clear = half.filter { !covered.contains($0) }.map { pixels[$0] }
          let greys = Dictionary(grouping: clear.filter { $0 != black }, by: { $0 })
          guard let most = greys.max(by: { $0.value.count < $1.value.count }), most.value.count * 3 > clear.count * 2
          else { continue }
          return Dictionary(uniqueKeysWithValues: half.map { ($0, most.key) })
        }
        return [:]
      }
      var grid: [Int: UInt32] = [:]
      for y in rows { grid.merge(dots(columns.map { y * width + $0 })) { first, _ in first } }
      for x in columns { grid.merge(dots(rows.map { $0 * width + x })) { first, _ in first } }
      for i in covered { if let dot = grid[i] { pixels[i] = dot } }
      for y in Int(waterfall.minY)..<Int(waterfall.maxY) {
        for x in columns { pixels[y * width + x] = black }
      }
      return (Snapshot(width: width, height: screen.height, pixels: pixels), tops)
    }
  }

  // MARK: Places on the Mac

  /// The app's window on the Mac's display, its title bar and its picture.
  var window: (frame: CGRect, bar: CGRect, picture: CGRect) {
    let (width, top, margin) = Story.window
    let bar = pictures.bar.map { width * CGFloat($0.height) / CGFloat($0.width) } ?? 12.6
    let picture = CGSize(width: width - 2 * margin, height: (width - 2 * margin) * 2 / 3)
    let x = Story.display.midX - width / 2
    let y = Story.display.minY + top
    return (
      CGRect(x: x, y: y, width: width, height: bar + picture.height + 3),
      CGRect(x: x, y: y, width: width, height: bar),
      CGRect(origin: CGPoint(x: x + margin, y: y + bar), size: picture)
    )
  }

  /// A label's box and the tip of its arrow.
  func label(_ i: Int) -> (box: CGRect, tip: CGPoint) {
    let (frame, _, picture) = window
    let k = picture.width / 480
    let spot = pictures.labels[i]
    let tip = CGPoint(x: picture.minX + CGFloat(spot.x) * k, y: picture.minY + CGFloat(spot.y) * k - 3)
    let size = CGSize(width: 37, height: 18.5)
    // Clear of the analyzer's own words at the left.
    let x = max(picture.minX + 31 * k, min(tip.x - size.width / 2, frame.maxX - size.width - 8))
    return (CGRect(origin: CGPoint(x: x, y: picture.minY + 1.5), size: size), tip)
  }

  // MARK: Drawing

  /// A context to draw a part in, its units the scene's from the top left. `pixels`: how many pixels one takes, for
  /// what a context measures in pixels.
  struct Pen {
    let context: CGContext
    let pixels: CGFloat

    func fill(_ path: CGPath, _ color: CGColor) {
      context.addPath(path)
      context.setFillColor(color)
      context.fillPath()
    }
    func stroke(_ path: CGPath, _ color: CGColor, _ width: CGFloat) {
      context.addPath(path)
      context.setStrokeColor(color)
      context.setLineWidth(width)
      context.strokePath()
    }
    /// `path` filled with colours from `start` to `end`, the first and last going on past them.
    func fill(_ path: CGPath, from start: CGPoint, to end: CGPoint, _ stops: [(CGFloat, CGColor)]) {
      context.saveGState()
      context.addPath(path)
      context.clip()
      if let gradient = Self.gradient(stops) {
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
      context.restoreGState()
    }
    /// Down (or across) `rect`, its own shape or `path`.
    func fill(down rect: CGRect, corner: CGFloat, _ stops: [(CGFloat, CGColor)]) {
      fill(ConnectSceneArt.box(rect, corner), from: CGPoint(x: 0, y: rect.minY), to: CGPoint(x: 0, y: rect.maxY), stops)
    }
    func fill(across rect: CGRect, corner: CGFloat, _ stops: [(CGFloat, CGColor)]) {
      fill(ConnectSceneArt.box(rect, corner), from: CGPoint(x: rect.minX, y: 0), to: CGPoint(x: rect.maxX, y: 0), stops)
    }
    /// A round glow, or a shadow under a thing: `color` at the middle, clear at the edge.
    func glow(_ middle: CGPoint, _ radius: CGSize, _ stops: [(CGFloat, CGColor)]) {
      guard let gradient = Self.gradient(stops) else { return }
      context.saveGState()
      context.translateBy(x: middle.x, y: middle.y)
      context.scaleBy(x: 1, y: radius.height / radius.width)
      context.drawRadialGradient(
        gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius.width, options: [])
      context.restoreGState()
    }
    func shadow(under middle: CGPoint, _ radius: CGSize, _ strength: CGFloat) {
      glow(middle, radius, [(0, grey(0, strength)), (0.6, grey(0, strength * 0.45)), (1, grey(0, 0))])
    }
    /// What `draw` draws, with a shadow `down` under it.
    func withShadow(_ strength: CGFloat, blur: CGFloat, down: CGFloat, _ draw: () -> Void) {
      context.saveGState()
      context.setShadow(offset: CGSize(width: 0, height: -down * pixels), blur: blur * pixels, color: grey(0, strength))
      draw()
      context.restoreGState()
    }
    func image(_ image: CGImage, in rect: CGRect) {
      context.saveGState()
      context.interpolationQuality = .high
      context.translateBy(x: rect.minX, y: rect.maxY)
      context.scaleBy(x: 1, y: -1)
      context.draw(image, in: CGRect(origin: .zero, size: rect.size))
      context.restoreGState()
    }
    /// A line of text on its baseline, its middle at `x`.
    func text(_ text: String, _ font: NSFont, _ color: CGColor, middle x: CGFloat, baseline y: CGFloat) {
      let line = ConnectSceneArt.line(text, font, color)
      context.saveGState()
      context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      context.textPosition = CGPoint(x: x - CTLineGetTypographicBounds(line, nil, nil, nil) / 2, y: y)
      CTLineDraw(line, context)
      context.restoreGState()
    }

    private func grey(_ level: CGFloat, _ alpha: CGFloat) -> CGColor { ConnectSceneArt.grey(level, alpha) }
    private static func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient? {
      CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))
    }
  }

  nonisolated static func line(_ text: String, _ font: NSFont, _ color: CGColor) -> CTLine {
    CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]))
  }

  /// A rectangle with round corners, never rounder than it can be.
  nonisolated static func box(_ rect: CGRect, _ corner: CGFloat) -> CGPath {
    let corner = min(corner, rect.width / 2, rect.height / 2)
    return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
  }

  /// The same with corners of their own at the top and at the bottom.
  static func box(_ rect: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.minX, y: rect.midY))
    path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.midX, y: rect.minY), radius: top)
    path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.midY), radius: top)
    path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.midX, y: rect.maxY), radius: bottom)
    path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.midY), radius: bottom)
    path.closeSubpath()
    return path
  }

  static func cablePath(gap: CGFloat) -> CGPath {
    let points = Story.cable(gap: gap)
    let path = CGMutablePath()
    path.move(to: points[0])
    path.addCurve(to: points[3], control1: points[1], control2: points[2])
    return path
  }

  // MARK: The cable

  /// How wide the cable's edge, body and light are, and where the light lies.
  static let cableWidths = (edge: CGFloat(6.4), body: CGFloat(4.8), light: CGFloat(1.5))
  static let cableLight = CGSize(width: 0.6, height: -0.9)
  /// Its shadow: how far down, how soft.
  static let cableShadow = (down: CGFloat(5), blur: CGFloat(2), strength: CGFloat(0.35))

  /// The room the plug takes with its face `gap` from the port.
  static func plugRoom(gap: CGFloat) -> CGRect {
    CGRect(x: Story.port.x - gap - Story.plug - 4, y: Story.port.y - 8, width: Story.plug + 20, height: 16)
  }

  /// The plug: its metal end, which goes into the port, its grip and the sleeve the cable comes out of.
  func plug(_ pen: Pen, gap: CGFloat) {
    let x = Story.port.x - gap
    let y = Story.port.y
    pen.fill(
      down: CGRect(x: x - 1.5, y: y - 2.7, width: 14, height: 5.4), corner: 2,
      [(0, Self.hex(0xF4F5F6)), (0.5, Self.hex(0xB9BDC3)), (1, Self.hex(0x7D8188))])
    pen.fill(
      down: CGRect(x: x - 48, y: y - 3.3, width: 18, height: 6.6), corner: 3,
      [(0, Self.grey(1)), (0.6, Self.hex(0xD9DCE0)), (1, Self.hex(0x9CA1A8))])
    let grip = CGRect(x: x - 34, y: y - 5.2, width: 34, height: 10.4)
    pen.fill(down: grip, corner: 3.6, [(0, Self.grey(1)), (0.45, Self.hex(0xECEEF0)), (1, Self.hex(0xAAB0B7))])
    pen.stroke(Self.box(grip, 3.6), Self.grey(0, 0.22), 0.6)
  }

  /// The cable and its plug drawn whole, `gap` from the port: the next turn's, which comes as this one's has gone.
  func cable(_ pen: Pen, gap: CGFloat) {
    let path = Self.cablePath(gap: gap)
    pen.context.setLineCap(.round)
    pen.withShadow(shadow * Self.cableShadow.strength, blur: Self.cableShadow.blur * 2, down: Self.cableShadow.down) {
      pen.stroke(path, cable.edge, Self.cableWidths.edge)
    }
    pen.stroke(path, cable.body, Self.cableWidths.body)
    var aside = CGAffineTransform(translationX: Self.cableLight.width, y: Self.cableLight.height)
    if let light = path.copy(using: &aside) { pen.stroke(light, cable.light, Self.cableWidths.light) }
    plug(pen, gap: gap)
  }

  // MARK: The Mac

  static let macRoom = CGRect(x: 380, y: 84, width: 590, height: 332)

  /// The MacBook Pro with the app's window on it, its picture empty.
  func mac(_ pen: Pen) {
    let context = pen.context
    let (lid, display, base) = (Story.lid, Story.display, Story.base)
    pen.shadow(under: CGPoint(x: base.midX, y: 398), CGSize(width: 290, height: 13), shadow)
    let aluminium = Self.box(lid, top: 15, bottom: 3)
    pen.fill(
      aluminium, from: CGPoint(x: lid.minX, y: 0), to: CGPoint(x: lid.maxX, y: 0),
      [
        (0, Self.hex(0x8E9298)), (0.03, Self.hex(0xC9CCD1)), (0.5, Self.hex(0xB3B6BB)), (0.97, Self.hex(0xC9CCD1)),
        (1, Self.hex(0x85898F)),
      ])
    pen.fill(
      Self.box(CGRect(x: lid.minX + 1.6, y: lid.minY + 1.6, width: lid.width - 3.2, height: lid.height - 1.6), top: 13.5, bottom: 2),
      Self.hex(0x070708))

    context.saveGState()
    context.addPath(Self.box(display, top: 8, bottom: 2))
    context.clip()
    pen.fill(
      CGPath(rect: display, transform: nil), from: display.origin, to: CGPoint(x: display.maxX, y: display.maxY),
      isLight
        ? [(0, Self.hex(0x8FC1EE)), (0.5, Self.hex(0xB9C8F3)), (0.8, Self.hex(0xE3C3E6)), (1, Self.hex(0xF7C9B4))]
        : [(0, Self.hex(0x10203F)), (0.45, Self.hex(0x27356F)), (0.75, Self.hex(0x553A78)), (1, Self.hex(0xA04D59))])
    for (x, y, radius, alpha) in [(60, 250, 190, 0.13), (300, 300, 230, 0.12), (420, 40, 170, 0.09)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
      pen.glow(
        CGPoint(x: display.minX + x, y: display.minY + y), CGSize(width: radius, height: radius),
        [(0, Self.grey(1, alpha)), (1, Self.grey(1, 0))])
    }
    // The menu bar, its words as lines.
    let menuBar = CGRect(x: display.minX, y: display.minY, width: display.width, height: 11)
    pen.fill(CGPath(rect: menuBar, transform: nil), isLight ? Self.grey(1, 0.38) : Self.grey(0, 0.28))
    for (x, width) in [(10, 5), (21, 30), (56, 12), (73, 12), (90, 14), (330, 7), (343, 7), (356, 7), (370, 28)] as [(CGFloat, CGFloat)] {
      pen.fill(
        Self.box(CGRect(x: display.minX + x, y: display.minY + 4, width: width, height: 3), 1.5),
        isLight ? Self.grey(0, 0.72) : Self.grey(1, 0.8))
    }
    let (frame, bar, _) = window
    let shape = Self.box(frame, 6)
    pen.withShadow(0.45, blur: 11, down: 5) { pen.fill(shape, pictures.sheet) }
    if let image = pictures.bar {
      context.saveGState()
      context.addPath(shape)
      context.clip()
      pen.image(image, in: bar)
      context.restoreGState()
    }
    context.restoreGState()

    // The base: thin, a little wider than the lid as it's nearer, with the cut-out for a finger, and the port.
    pen.fill(CGPath(rect: CGRect(x: lid.minX + 34, y: 376, width: lid.width - 68, height: 3), transform: nil), Self.hex(0x1A1B1D))
    let body = Self.box(base, top: 2, bottom: 11)
    pen.fill(
      body, from: CGPoint(x: 0, y: base.minY), to: CGPoint(x: 0, y: base.maxY),
      [
        (0, Self.hex(0xECEEF0)), (0.12, Self.hex(0xD0D3D7)), (0.55, Self.hex(0xB2B5BA)), (0.82, Self.hex(0x8B8F95)),
        (1, Self.hex(0x5F6369)),
      ])
    pen.fill(
      body, from: CGPoint(x: base.minX, y: 0), to: CGPoint(x: base.maxX, y: 0),
      [(0, Self.grey(0, 0.34)), (0.025, Self.grey(0, 0)), (0.975, Self.grey(0, 0)), (1, Self.grey(0, 0.34))])
    let cut = CGRect(x: base.midX - 38, y: base.minY, width: 76, height: 5.2)
    pen.fill(
      Self.box(cut, top: 0, bottom: 5), from: CGPoint(x: 0, y: cut.minY), to: CGPoint(x: 0, y: cut.maxY),
      [(0, Self.hex(0x7D8187)), (1, Self.hex(0xA6AAB0))])
    for x in [base.minX + 44, base.maxX - 86] {
      pen.fill(Self.box(CGRect(x: x, y: base.maxY - 0.2, width: 42, height: 2.2), top: 0, bottom: 2), Self.hex(0x2A2B2E))
    }
    pen.fill(Self.box(CGRect(x: base.minX - 0.2, y: Story.port.y - 3.4, width: 2.6, height: 6.8), 1), Self.hex(0x141517))
  }

  /// What lies over the app's window on the Mac: its edge, the light on the display, and the display's notch.
  func macFront(_ pen: Pen) {
    let display = Story.display
    pen.stroke(Self.box(window.frame, 6), isLight ? Self.grey(0, 0.18) : Self.grey(1, 0.22), 0.6)
    pen.fill(
      Self.box(display, top: 8, bottom: 2), from: display.origin,
      to: CGPoint(x: display.maxX, y: display.minY + display.height * 0.8),
      [(0, Self.grey(1, 0.07)), (0.42, Self.grey(1, 0.02)), (0.421, Self.grey(1, 0)), (1, Self.grey(1, 0))])
    pen.fill(
      Self.box(CGRect(x: display.midX - 27, y: display.minY - 1, width: 54, height: 11.5), top: 0, bottom: 4.5), Self.hex(0x070708))
    pen.fill(
      CGPath(ellipseIn: CGRect(x: display.midX - 1.5, y: display.minY + 3, width: 3, height: 3), transform: nil),
      Self.hex(0x1C2740))
  }

  /// A peak's label over the picture in the app's window.
  func label(_ pen: Pen, _ i: Int) {
    let (box, tip) = label(i)
    let stem = CGMutablePath()
    stem.move(to: CGPoint(x: tip.x, y: box.maxY))
    stem.addLine(to: tip)
    pen.stroke(stem, labels, 0.9)
    let head = CGMutablePath()
    head.addLines(between: [CGPoint(x: tip.x - 2, y: tip.y - 2.6), CGPoint(x: tip.x + 2, y: tip.y - 2.6), CGPoint(x: tip.x, y: tip.y + 1)])
    head.closeSubpath()
    pen.fill(head, labels)
    let shape = Self.box(box, 2.5)
    pen.fill(shape, isLight ? Self.grey(1, 0.92) : Self.grey(20 / 255, 0.92))
    pen.stroke(shape, labels, 0.9)
    let font = NSFont.systemFont(ofSize: 7, weight: .semibold)
    for (line, baseline) in zip(pictures.labels[i].lines, [8, 15.6] as [CGFloat]) {
      pen.text(line, font, isLight ? Self.hex(0x111111) : Self.grey(1), middle: box.midX, baseline: box.minY + baseline)
    }
  }

  // MARK: The tinySA

  static let bodyRoom = CGRect(x: 18, y: 140, width: 328, height: 212)

  /// What's behind the tinySA's case: its shadow, the cable's other plug in its port, the two connectors at its left, and
  /// the wheel on its top edge.
  func bodyEdges(_ pen: Pen) {
    let (body, port, on) = (Story.body, Story.bodyPort, Story.onBody)
    pen.shadow(under: CGPoint(x: body.midX, y: body.maxY + 9), CGSize(width: body.width * 0.62, height: 15), shadow * 0.8)
    let white: [(CGFloat, CGColor)] = [(0, Self.grey(1)), (0.5, Self.hex(0xECEEF0)), (1, Self.hex(0xAAB0B7))]
    let across = (CGPoint(x: port - 5, y: 0), CGPoint(x: port + 5, y: 0))
    pen.fill(Self.box(CGRect(x: port - 5, y: body.maxY - 8, width: 10, height: 33), 3.4), from: across.0, to: across.1, white)
    pen.fill(Self.box(CGRect(x: port - 3.2, y: body.maxY + 23, width: 6.4, height: 13), 3), from: across.0, to: across.1, white)

    for connector in on.connectors {
      let y = body.minY + body.height * connector.at
      pen.fill(
        down: CGRect(x: body.minX - 17, y: y - 5, width: 18, height: 10), corner: 1.2,
        [(0, Self.hex(0x8F6B1C)), (0.25, Self.hex(0xF3D98A)), (0.55, Self.hex(0xD3A740)), (1, Self.hex(0x7A5813))])
      let thread = CGMutablePath()
      for i in 0..<5 {
        thread.move(to: CGPoint(x: body.minX - 15 + CGFloat(i) * 2.5, y: y - 5))
        thread.addLine(to: CGPoint(x: body.minX - 15 + CGFloat(i) * 2.5, y: y + 5))
      }
      pen.stroke(thread, CGColor(srgbRed: 70 / 255, green: 48 / 255, blue: 8 / 255, alpha: 0.55), 0.7)
      pen.fill(
        down: CGRect(x: body.minX - 4, y: y - 7, width: 5, height: 14), corner: 1,
        [(0, Self.hex(0x8F6B1C)), (0.3, Self.hex(0xE9CB77)), (1, Self.hex(0x7A5813))])
    }

    let (wheel, radius) = (body.minX + body.width * on.wheel, body.width * on.wheelWidth / 2)
    let round = CGPath(ellipseIn: CGRect(x: wheel - radius, y: body.minY - 8, width: 2 * radius, height: 22), transform: nil)
    pen.fill(
      round, from: CGPoint(x: wheel - radius, y: 0), to: CGPoint(x: wheel + radius, y: 0),
      [(0, Self.hex(0x4A4D53)), (0.5, Self.hex(0x858A92)), (1, Self.hex(0x4A4D53))])
    let ribs = CGMutablePath()
    for i in -9...9 {
      let x = wheel + radius * sin(CGFloat(i) / 9.5 * .pi / 2)
      ribs.move(to: CGPoint(x: x, y: body.minY - 8))
      ribs.addLine(to: CGPoint(x: x, y: body.minY + 3))
    }
    pen.context.saveGState()
    pen.context.addPath(round)
    pen.context.clip()
    pen.stroke(ribs, Self.grey(0, 0.6), 0.8)
    pen.context.restoreGState()
  }

  /// The end of the tinySA's switch that stands out over its case, at OFF.
  static var slideRoom: CGRect {
    CGRect(x: Story.bodySwitch - Story.slideTravel - 1, y: Story.body.minY - 7, width: Story.slideTravel + 2, height: 12)
  }
  func slide(_ pen: Pen) {
    let top = Story.body.minY
    let slide = CGRect(x: Story.bodySwitch - Story.slideTravel, y: top - 5.5, width: Story.slideTravel, height: 9)
    pen.fill(down: slide, corner: 1.4, [(0, Self.hex(0x8B9098)), (0.83, Self.hex(0x4B4F56)), (1, Self.hex(0x4B4F56))])
    let ridges = CGMutablePath()
    for i in 1..<4 {
      ridges.move(to: CGPoint(x: slide.minX + CGFloat(i) * slide.width / 4, y: top - 4.6))
      ridges.addLine(to: CGPoint(x: slide.minX + CGFloat(i) * slide.width / 4, y: top))
    }
    pen.stroke(ridges, Self.grey(0, 0.5), 0.7)
  }

  /// The tinySA's case with its screen off.
  func body(_ pen: Pen) {
    let (body, screen) = (Story.body, Story.bodyScreen)
    pen.fill(
      down: body, corner: 10,
      [(0, Self.hex(0x4A4D53)), (0.04, Self.hex(0x2C2E32)), (0.9, Self.hex(0x232528)), (1, Self.hex(0x141517))])
    pen.stroke(Self.box(body, 10), Self.grey(1, 0.16), 0.8)
    pen.stroke(Self.box(body.insetBy(dx: 4, dy: 4), 7), Self.grey(0, 0.4), 1)
    // The ridged grip at its right, and the connectors' names.
    let grip = CGMutablePath()
    for i in 0..<4 {
      let x = body.minX + body.width * 0.905 + CGFloat(i) * 5
      grip.move(to: CGPoint(x: x, y: body.minY + body.height * 0.36 - CGFloat(i) * 3))
      grip.addLine(to: CGPoint(x: x, y: body.minY + body.height * 0.66 + CGFloat(i) * 1.5))
    }
    pen.stroke(grip, Self.grey(0, 0.55), 1.3)
    for connector in Story.onBody.connectors {
      pen.text(
        connector.name, NSFont.systemFont(ofSize: 7, weight: .semibold), Self.hex(0xA9ADB3),
        middle: body.minX + body.width * 0.053, baseline: body.minY + body.height * connector.at + 2.6)
    }
    pen.fill(Self.box(screen.insetBy(dx: -3, dy: -3), 4), Self.hex(0x050506))
    pen.fill(Self.box(screen, 1.5), Self.grey(0))
  }

  /// The light on the tinySA's screen, over its picture.
  func bodyFront(_ pen: Pen) {
    let screen = Story.bodyScreen
    pen.fill(
      Self.box(screen, 1.5), from: screen.origin, to: CGPoint(x: screen.minX + screen.width * 0.8, y: screen.maxY),
      [(0, Self.grey(1, 0.11)), (0.38, Self.grey(1, 0.03)), (0.381, Self.grey(1, 0)), (1, Self.grey(1, 0))])
  }

  // MARK: The switch

  static var circleMiddle: CGPoint { CGPoint(x: Story.bodySwitch, y: Story.circle.y) }
  static var circleRoom: CGRect {
    CGRect(origin: circleMiddle, size: .zero).insetBy(dx: -Story.circle.radius - 14, dy: -Story.circle.radius - 14)
  }
  static var knobRoom: CGRect { CGRect(x: circleMiddle.x - 27, y: circleMiddle.y - 15, width: 28, height: 18) }

  /// The circle that shows the switch large, without its knob and its words.
  func circle(_ pen: Pen) {
    let (middle, radius) = (Self.circleMiddle, Story.circle.radius)
    let round = CGPath(
      ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
    pen.withShadow(shadow * 0.7, blur: 8, down: 2.5) { pen.fill(round, circle.fill) }
    pen.stroke(round, circle.line, 1.4)
    let slot = Self.box(CGRect(x: middle.x - 29, y: middle.y - 17, width: 58, height: 22), 5)
    pen.fill(slot, Self.hex(0x0D0E10))
    pen.stroke(slot, CGColor(srgbRed: 128 / 255, green: 134 / 255, blue: 142 / 255, alpha: 0.7), 1)
  }

  /// The switch's knob, at OFF.
  func knob(_ pen: Pen) {
    let middle = Self.circleMiddle
    let knob = CGRect(x: middle.x - 26, y: middle.y - 14, width: 26, height: 16)
    pen.fill(down: knob, corner: 3, [(0, Self.hex(0xF0F1F3)), (1, Self.hex(0x9DA2A9))])
    for i in 0..<4 {
      let line = CGMutablePath()
      line.move(to: CGPoint(x: knob.minX + 7 + CGFloat(i) * 4, y: middle.y - 11))
      line.addLine(to: CGPoint(x: knob.minX + 7 + CGFloat(i) * 4, y: middle.y - 1))
      pen.stroke(line, Self.grey(0, 0.35), 1)
    }
  }

  /// OFF and ON as the switch is.
  func switchWords(_ pen: Pen, on isOn: Bool) {
    let middle = Self.circleMiddle
    let font = NSFont.systemFont(ofSize: 11, weight: .bold)
    pen.text("OFF", font, isOn ? circleInk.1 : circleInk.0, middle: middle.x - 14, baseline: middle.y + 23)
    pen.text("ON", font, isOn ? on : circleInk.1, middle: middle.x + 15, baseline: middle.y + 23)
  }
}
