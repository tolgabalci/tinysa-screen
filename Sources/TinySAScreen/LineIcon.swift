import AppKit
import SwiftUI

/// The window's icons, drawn here: thin lines of one weight with round ends and corners, on a grid of 20 points, in
/// whatever ink they're given (each is a template). Lines across and down sit on quarter points, so a 1.5-point
/// stroke fills whole pixels at two pixels a point.
enum LineIcon: String, CaseIterable {
  case pointer, pen, reset, decay, waterfall, traces, peaks, eraser, band, replay, record, stop, sidebar
  case chevronDown, chevronUp, chevronRight, check, pause, play, save, clock, warning, arrowUp, arrowDown
  case film, sliders, cursor, minus, plus, analyzer
  case chevronLeft, trash, chart, marker, speaker, speakerOff
  // The kinds of a band's use (`SpanColors.icon`).
  case broadcast, airplane, ship, tag, cellular, location, wifi, handheld, dish, circle

  /// The line icon that stands for what was an SF Symbol's name, where there is one.
  static func named(_ symbol: String) -> LineIcon? {
    [
      "record.circle": .record, "stop.fill": .stop, "cursorarrow.rays": .pointer, "pencil.tip": .pen,
      "water.waves": .waterfall, "arrow.counterclockwise": .reset, "backward": .replay, "chart.xyaxis.line": .peaks,
      "eraser": .eraser, "sidebar.right": .sidebar, "antenna.radiowaves.left.and.right": .band, "film": .film,
      "pause.fill": .pause, "play.fill": .play, "square.and.arrow.down": .save, "clock": .clock,
      "chevron.down": .chevronDown, "chevron.up": .chevronUp, "chevron.right": .chevronRight, "checkmark": .check,
      "arrow.up": .arrowUp, "arrow.down": .arrowDown, "chevron.left": .chevronLeft, "trash": .trash,
      "chart.bar.xaxis": .chart, "arrowtriangle.down.fill": .marker, "plus": .plus, "minus": .minus,
      "exclamationmark.triangle.fill": .warning, "checkmark.circle.fill": .check, "speaker.wave.2": .speaker,
      "speaker.slash": .speakerOff,
    ][symbol]
  }

  /// The icon `size` points across, a template, its stroke `weight` points whatever its size.
  func image(_ size: CGFloat = Look.iconSize, weight: CGFloat = Look.stroke) -> NSImage {
    let key = "\(rawValue) \(size) \(weight)"
    if let cached = Self.cache[key] { return cached }
    let icon = self
    let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      let scale = size / 20
      context.scaleBy(x: scale, y: scale)
      context.setLineWidth(weight / scale)
      context.setLineCap(.round)
      context.setLineJoin(.round)
      context.setStrokeColor(.black)
      context.setFillColor(.black)
      icon.draw(in: context)
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = nil
    Self.cache[key] = image
    return image
  }
  private static var cache: [String: NSImage] = [:]

  // MARK: Drawing, on the grid of 20, y down

  private func draw(in context: CGContext) {
    func line(_ points: [(CGFloat, CGFloat)], closed: Bool = false) {
      guard let first = points.first else { return }
      context.move(to: CGPoint(x: first.0, y: first.1))
      for point in points.dropFirst() { context.addLine(to: CGPoint(x: point.0, y: point.1)) }
      if closed { context.closePath() }
      context.strokePath()
    }
    /// An arc around `center`, from one angle to another in degrees, 0 to the right and 90 down.
    func arc(_ center: (CGFloat, CGFloat), _ radius: CGFloat, from: CGFloat, to: CGFloat) {
      let steps = max(8, Int(abs(to - from) / 6))
      line(
        (0...steps).map { i in
          let angle = (from + (to - from) * CGFloat(i) / CGFloat(steps)) * .pi / 180
          return (center.0 + radius * cos(angle), center.1 + radius * sin(angle))
        })
    }
    func circle(_ center: (CGFloat, CGFloat), _ radius: CGFloat, filled: Bool = false) {
      let box = CGRect(x: center.0 - radius, y: center.1 - radius, width: radius * 2, height: radius * 2)
      if filled { context.fillEllipse(in: box) } else { context.strokeEllipse(in: box) }
    }
    func box(_ rect: CGRect, corner: CGFloat, filled: Bool = false) {
      context.addPath(CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
      if filled { context.fillPath() } else { context.strokePath() }
    }

    switch self {
    case .pointer:
      // An arrow from its tip, and three rays off the tip.
      line([(7.25, 7.25), (16.75, 10.9), (12.6, 12.6), (10.9, 16.75)], closed: true)
      line([(4.6, 4.6), (3.3, 3.3)])
      line([(7.25, 3.9), (7.25, 2.25)])
      line([(3.9, 7.25), (2.25, 7.25)])
    case .cursor:
      line([(5, 5), (16.25, 9.3), (11.4, 11.4), (9.3, 16.25)], closed: true)
    case .pen:
      // A pencil, its point at the lower left.
      context.move(to: CGPoint(x: 3.25, y: 16.75))
      context.addLine(to: CGPoint(x: 4.2, y: 13))
      context.addLine(to: CGPoint(x: 13, y: 4.2))
      context.addCurve(
        to: CGPoint(x: 15.9, y: 4.1), control1: CGPoint(x: 13.9, y: 3.3), control2: CGPoint(x: 15.1, y: 3.3))
      context.addCurve(
        to: CGPoint(x: 15.8, y: 7), control1: CGPoint(x: 16.7, y: 4.9), control2: CGPoint(x: 16.7, y: 6.1))
      context.addLine(to: CGPoint(x: 7, y: 15.8))
      context.closePath()
      context.strokePath()
      line([(11.5, 5.7), (14.3, 8.5)])
    case .reset:
      // Round, against the clock, from the left to the upper left, an arrow's head there.
      arc((10, 10.25), 6.25, from: 180, to: -135)
      line([(5.58, 5.83), (3.75, 7.75)])
      line([(3.75, 3.75), (3.75, 7.75), (7.75, 7.75)])
    case .decay:
      // A peak held, then fading: fainter as it falls.
      line([(2.75, 16.25), (5, 16.25), (7.75, 4.25), (9.5, 4.25)])
      var from = CGPoint(x: 9.5, y: 4.25)
      let steps = 10
      for i in 1...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let to = CGPoint(x: 9.5 + 7.75 * t, y: 16.25 - 12 * (exp(-2.2 * t) - exp(-2.2) * t))
        context.setStrokeColor(CGColor(gray: 0, alpha: 1 - 0.65 * t))
        context.move(to: from)
        context.addLine(to: to)
        context.strokePath()
        from = to
      }
    case .waterfall:
      for y in [5.75, 10, 14.25] as [CGFloat] {
        line(
          (0...28).map { i in
            let t = CGFloat(i) / 28
            return (3.25 + 13.5 * t, y - 1.35 * sin(t * 3 * .pi))
          })
      }
    case .traces:
      line([(2.75, 8.25), (6, 7.75), (8.25, 3.75), (10.5, 8.75), (13, 6.25), (17.25, 7.25)])
      line([(2.75, 14.75), (5.5, 14.75), (8, 11.75), (11, 15.75), (13.5, 13.25), (17.25, 14.25)])
    case .peaks:
      line([(2.75, 15.25), (4.75, 15.25), (7, 9), (9.25, 15.25), (10.5, 15.25), (13, 4.25), (15.5, 15.25), (17.25, 15.25)])
    case .eraser:
      line([(17, 16.25), (6.4, 16.25), (3.4, 13.25), (11, 5.65), (15.9, 10.55), (10.2, 16.25)])
      line([(7, 9.65), (11.9, 14.55)])
    case .band:
      // A mast, and the waves either side of its top.
      line([(10, 10.75), (10, 17.25)])
      circle((10, 8.5), 1.4, filled: true)
      for radius in [3.7, 6.7] as [CGFloat] {
        arc((10, 8.5), radius, from: 132, to: 228)
        arc((10, 8.5), radius, from: -48, to: 48)
      }
    case .replay:
      line([(9.25, 5.75), (3.25, 10), (9.25, 14.25)], closed: true)
      line([(16.75, 5.75), (10.75, 10), (16.75, 14.25)], closed: true)
    case .record:
      circle((10, 10), 6.75)
      circle((10, 10), 2.9, filled: true)
    case .stop:
      box(CGRect(x: 5.25, y: 5.25, width: 9.5, height: 9.5), corner: 2.25, filled: true)
    case .sidebar:
      box(CGRect(x: 2.75, y: 4.25, width: 14.5, height: 11.5), corner: 2.5)
      line([(12.25, 4.25), (12.25, 15.75)])
    case .chevronDown:
      line([(5.5, 7.75), (10, 12.25), (14.5, 7.75)])
    case .chevronUp:
      line([(5.5, 12.25), (10, 7.75), (14.5, 12.25)])
    case .chevronRight:
      line([(7.75, 5.5), (12.25, 10), (7.75, 14.5)])
    case .arrowUp:
      line([(10, 4.25), (10, 15.75)])
      line([(5.75, 8.5), (10, 4.25), (14.25, 8.5)])
    case .arrowDown:
      line([(10, 4.25), (10, 15.75)])
      line([(5.75, 11.5), (10, 15.75), (14.25, 11.5)])
    case .check:
      line([(4.25, 10.75), (8, 14.5), (15.75, 5.75)])
    case .pause:
      line([(7.25, 5.25), (7.25, 14.75)])
      line([(12.75, 5.25), (12.75, 14.75)])
    case .play:
      line([(6.75, 4.75), (15.5, 10), (6.75, 15.25)], closed: true)
    case .save:
      // An arrow down into a tray.
      line([(10, 3.5), (10, 12.25)])
      line([(6.25, 8.75), (10, 12.5), (13.75, 8.75)])
      context.move(to: CGPoint(x: 3.75, y: 12.75))
      context.addLine(to: CGPoint(x: 3.75, y: 14.5))
      context.addQuadCurve(to: CGPoint(x: 5.5, y: 16.25), control: CGPoint(x: 3.75, y: 16.25))
      context.addLine(to: CGPoint(x: 14.5, y: 16.25))
      context.addQuadCurve(to: CGPoint(x: 16.25, y: 14.5), control: CGPoint(x: 16.25, y: 16.25))
      context.addLine(to: CGPoint(x: 16.25, y: 12.75))
      context.strokePath()
    case .clock:
      circle((10, 10), 6.75)
      line([(10, 6.25), (10, 10), (12.6, 11.6)])
    case .warning:
      line([(10, 3.5), (17.25, 16), (2.75, 16)], closed: true)
      line([(10, 8.25), (10, 11.75)])
      circle((10, 13.9), 0.9, filled: true)
    case .film:
      box(CGRect(x: 2.75, y: 4.25, width: 14.5, height: 11.5), corner: 2.5)
      line([(8.5, 7.5), (12.5, 10), (8.5, 12.5)], closed: true)
    case .sliders:
      // Three lines, a knob on each.
      for (y, knob) in [(5.75, 12.5), (10, 6.75), (14.25, 13.25)] as [(CGFloat, CGFloat)] {
        line([(3.25, y), (knob - 1.9, y)])
        line([(knob + 1.9, y), (16.75, y)])
        circle((knob, y), 1.9)
      }
    case .analyzer:
      // The tinySA: its case, and a trace with a peak on its screen.
      box(CGRect(x: 2.75, y: 4.25, width: 14.5, height: 11.5), corner: 2.25, filled: false)
      line([(5.25, 12.75), (8, 12.75), (10, 7.25), (12, 12.75), (14.75, 12.75)])
    case .minus:
      line([(5.25, 10), (14.75, 10)])
    case .plus:
      line([(5.25, 10), (14.75, 10)])
      line([(10, 5.25), (10, 14.75)])
    case .chevronLeft:
      line([(12.25, 5.5), (7.75, 10), (12.25, 14.5)])
    case .trash:
      // A bin, its lid and its handle.
      line([(3.75, 5.75), (16.25, 5.75)])
      line([(7.75, 5.75), (7.75, 3.75), (12.25, 3.75), (12.25, 5.75)])
      line([(5.25, 5.75), (6.25, 16.25), (13.75, 16.25), (14.75, 5.75)])
      line([(8.5, 8.75), (8.5, 13.25)])
      line([(11.5, 8.75), (11.5, 13.25)])
    case .chart:
      // Bars on an axis.
      line([(3.25, 16.25), (16.75, 16.25)])
      line([(6.25, 13.25), (6.25, 9.25)])
      line([(10, 13.25), (10, 4.25)])
      line([(13.75, 13.25), (13.75, 7.75)])
    case .speaker:
      // A speaker, and two waves from it.
      line([(2.75, 7.75), (5.75, 7.75), (9.75, 4.25), (9.75, 15.75), (5.75, 12.25), (2.75, 12.25)], closed: true)
      arc((9.75, 10), 3.25, from: -45, to: 45)
      arc((9.75, 10), 6.25, from: -48, to: 48)
    case .speakerOff:
      // The speaker, and a cross where its waves were: no sound.
      line([(2.75, 7.75), (5.75, 7.75), (9.75, 4.25), (9.75, 15.75), (5.75, 12.25), (2.75, 12.25)], closed: true)
      line([(12.75, 7.75), (17.25, 12.25)])
      line([(17.25, 7.75), (12.75, 12.25)])
    case .marker:
      // A point down, filled.
      line([(5.25, 6.25), (14.75, 6.25), (10, 14.25)], closed: true)
      context.move(to: CGPoint(x: 5.25, y: 6.25))
      context.addLine(to: CGPoint(x: 14.75, y: 6.25))
      context.addLine(to: CGPoint(x: 10, y: 14.25))
      context.closePath()
      context.fillPath()
    case .broadcast:
      // A source, and the waves either side of it.
      circle((10, 10), 1.5, filled: true)
      for radius in [3.9, 7] as [CGFloat] {
        arc((10, 10), radius, from: 135, to: 225)
        arc((10, 10), radius, from: -45, to: 45)
      }
    case .airplane:
      // From above, its nose up.
      line([(10, 2.75), (10, 17.25)])
      line([(2.75, 12), (10, 7.75), (17.25, 12)])
      line([(6.75, 17.25), (10, 15), (13.25, 17.25)])
    case .ship:
      line([(2.75, 11), (17.25, 11), (14.75, 15.75), (5.25, 15.75)], closed: true)
      line([(6, 11), (6, 7.25), (14, 7.25), (14, 11)])
      line([(10, 7.25), (10, 3.75)])
    case .tag:
      line([(3.25, 3.25), (10, 3.25), (16.75, 10), (10, 16.75), (3.25, 10)], closed: true)
      circle((7, 7), 1.25)
    case .cellular:
      // Four bars, each taller.
      line([(4.25, 16.25), (4.25, 13.5)])
      line([(8.08, 16.25), (8.08, 10.5)])
      line([(11.92, 16.25), (11.92, 7.5)])
      line([(15.75, 16.25), (15.75, 4.25)])
    case .location:
      // An arrow pointing the way, up and to the right.
      line([(16.5, 3.5), (10.75, 16.5), (9, 11), (3.5, 9.25)], closed: true)
    case .wifi:
      circle((10, 15.5), 1.3, filled: true)
      for radius in [4.25, 8, 11.75] as [CGFloat] {
        arc((10, 15.5), radius, from: -135, to: -45)
      }
    case .handheld:
      // A hand-held radio, its antenna and its speaker.
      box(CGRect(x: 6, y: 7.25, width: 8, height: 10), corner: 2)
      line([(8.25, 7.25), (8.25, 2.75)])
      line([(8.5, 11), (11.5, 11)])
      line([(8.5, 13.75), (11.5, 13.75)])
    case .dish:
      // A dish aerial on its stand, its feed above it.
      arc((10, 5.75), 7, from: 25, to: 155)
      line([(3.66, 8.71), (16.34, 8.71)])
      line([(10, 8.71), (10, 4.25)])
      line([(10, 12.75), (10, 17)])
      line([(6.75, 17), (13.25, 17)])
    case .circle:
      circle((10, 10), 5.25)
    }
  }
}

extension Image {
  /// A line icon `size` points across, in the ink around it.
  init(_ icon: LineIcon, size: CGFloat = Look.iconSize, weight: CGFloat = Look.stroke) {
    self = Image(nsImage: icon.image(size, weight: weight)).renderingMode(.template)
  }

  /// The line icon in the app's own look, and the system's symbol in macOS 26's (`ToolbarLook.glass`).
  @MainActor init(_ icon: LineIcon, or symbol: String, size: CGFloat = Look.iconSize, weight: CGFloat = Look.stroke) {
    self = ToolbarLook.glass ? Image(systemName: symbol) : Image(icon, size: size, weight: weight)
  }
}
