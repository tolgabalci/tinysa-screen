import Foundation

/// The small picture of a recording (the toolbar's Last recording): which part of a frame it shows, and how that
/// part is made small without its traces fading.
///
/// A frame is the analyzer's screen, 3 wide to 2 tall, at one or more pixels a pixel, with a GIF's caption under it.
/// The picture shows the graph and the top half of the waterfall: the panel at the left, the frequency line at the
/// bottom and the waterfall's older half say nothing at this size.
public enum ThumbnailPicture {
  /// A picture's pixels: red, green, blue and a fourth byte each, row by row from the top.
  public struct Pixels: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
      self.width = width
      self.height = height
      self.rgba = rgba
    }

    @inline(__always) func at(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
      let i = (y * width + x) * 4
      return (Int(rgba[i]), Int(rgba[i + 1]), Int(rgba[i + 2]))
    }
  }

  /// A part of a frame, in its pixels, and the row the waterfall begins at (nil: the frame has none).
  public struct Crop: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var waterfallTop: Int?

    public init(x: Int, y: Int, width: Int, height: Int, waterfallTop: Int?) {
      self.x = x
      self.y = y
      self.width = width
      self.height = height
      self.waterfallTop = waterfallTop
    }

    /// The graph's rows of the crop: above the waterfall.
    public var graphRows: Int { min(height, (waterfallTop ?? y + height) - y) }
  }

  /// How tall the screen is in a frame `width` wide and `height` tall: two thirds of its width, the analyzer's 480
  /// by 320, with whatever caption under it. Nil for a frame of another shape.
  public static func screenHeight(width: Int, height: Int) -> Int? {
    guard width >= 480, width % 480 == 0, height >= width * 2 / 3 else { return nil }
    return width * 2 / 3
  }

  /// A row of the screen is the waterfall's when this share of it, right of the panel, isn't black: the graph's
  /// rows are mostly black, whatever stands in them.
  static let filled = 0.8
  /// The rows a waterfall begins at, by its size: the graph above it is 90, 180 or 240 rows.
  static let waterfallTops = [90, 180, 240]

  /// The part of `frame` its small picture shows: from the graph's left edge to the right, from the top down to
  /// the middle of the waterfall, or to the frequency line where there's no waterfall. Nil for a frame that isn't
  /// the analyzer's screen.
  public static func crop(of frame: Pixels) -> Crop? {
    guard let screen = screenHeight(width: frame.width, height: frame.height) else { return nil }
    let scale = frame.width / 480
    let left = 30 * scale
    // The waterfall ends where the frequency line begins, whatever its size (rows 310 and 311 of 320).
    let bottom = 311 * scale
    func isFilled(_ row: Int) -> Bool {
      let y = row * scale
      var (lit, seen) = (0, 0)
      for x in stride(from: left, to: frame.width, by: scale) {
        let p = frame.at(x, y)
        seen += 1
        if p.r + p.g + p.b > 30 { lit += 1 }
      }
      return Double(lit) >= filled * Double(seen)
    }
    // The waterfall begins at one of three rows, by its size (firmware v1.4), and even a new one has its first
    // row filled. Elsewhere only a run of filled rows is taken for one: a flat trace fills a row or two as well.
    var top = waterfallTops.first { isFilled($0) && !isFilled($0 - 1) }.map { $0 * scale }
    if top == nil {
      var run = 0
      for row in 60..<300 {
        run = isFilled(row) ? run + 1 : 0
        if run == 8 {
          top = (row - 7) * scale
          break
        }
      }
    }
    _ = screen
    let height = top.map { $0 + (bottom - $0) / 2 } ?? bottom
    return Crop(x: left, y: 0, width: frame.width - left, height: height, waterfallTop: top)
  }

  /// `crop` of `frame` made `width` by `height`. A pixel of the result stands for a block of the frame. Averaging
  /// the block lets a trace one pixel wide fade into the black around it, so where the block has a trace's own
  /// colour in it (bright and saturated: a trace's yellow, cyan or green, a label's edge), the pixel takes the
  /// brightest of those. The grid's grey and a label's white words are averaged, so the grid stays faint. In the
  /// waterfall a signal's warm pixels are kept over the blue.
  public static func reduced(_ frame: Pixels, crop c: Crop, width: Int, height: Int) -> Pixels {
    var out = [UInt8](repeating: 255, count: max(width * height, 0) * 4)
    guard width > 0, height > 0, c.width > 0, c.height > 0 else { return Pixels(width: 0, height: 0, rgba: []) }
    for dy in 0..<height {
      let y0 = min(c.y + dy * c.height / height, frame.height - 1)
      let y1 = min(max(y0 + 1, c.y + (dy + 1) * c.height / height), frame.height)
      let inWaterfall = c.waterfallTop.map { y0 >= $0 } ?? false
      for dx in 0..<width {
        let x0 = min(c.x + dx * c.width / width, frame.width - 1)
        let x1 = min(max(x0 + 1, c.x + (dx + 1) * c.width / width), frame.width)
        var best = (r: 0, g: 0, b: 0)
        var bestLevel = -1
        var sum = (r: 0, g: 0, b: 0)
        var count = 0
        for y in y0..<y1 {
          for x in x0..<x1 {
            let p = frame.at(x, y)
            sum = (sum.r + p.r, sum.g + p.g, sum.b + p.b)
            count += 1
            guard kept(p, inWaterfall: inWaterfall) else { continue }
            let level = p.r * 299 + p.g * 587 + p.b * 114
            if level > bestLevel { (best, bestLevel) = (p, level) }
          }
        }
        let pick = bestLevel >= 0 ? best : (r: sum.r / count, g: sum.g / count, b: sum.b / count)
        let i = (dy * width + dx) * 4
        (out[i], out[i + 1], out[i + 2]) = (UInt8(pick.r), UInt8(pick.g), UInt8(pick.b))
      }
    }
    return Pixels(width: width, height: height, rgba: out)
  }

  /// Whether a pixel is one that mustn't fade: in the graph a trace's own colour, bright and saturated, and in
  /// the waterfall a signal's warm pixel.
  static func kept(_ p: (r: Int, g: Int, b: Int), inWaterfall: Bool) -> Bool {
    if inWaterfall { return p.r > 150 || p.g > 170 }
    let (high, low) = (max(p.r, p.g, p.b), min(p.r, p.g, p.b))
    return high > 150 && (high - low) * 2 > high
  }

  /// The graph's rows of `crop` as the busiest frame is looked for: each of the analyzer's pixels there, its
  /// brightness. What stands in the graph (a burst's peak, the held line, labels and their arrows) is bright on
  /// its black, so the frame with the most standing has the most lit.
  public static func graph(of frame: Pixels, crop c: Crop) -> BusiestFrame.Small {
    let scale = max(frame.width / 480, 1)
    let (width, height) = (c.width / scale, c.graphRows / scale)
    var levels = [UInt8](repeating: 0, count: max(width * height, 0))
    for row in 0..<max(height, 0) {
      let y = min(c.y + row * scale, frame.height - 1)
      for column in 0..<width {
        let p = frame.at(min(c.x + column * scale, frame.width - 1), y)
        levels[row * width + column] = UInt8((p.r * 299 + p.g * 587 + p.b * 114) / 1000)
      }
    }
    return BusiestFrame.Small(width: max(width, 0), height: max(height, 0), levels: levels)
  }
}
