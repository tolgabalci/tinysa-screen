import Foundation

/// The small picture of a recording (the toolbar's Last recording): which part of a frame it shows, and how that
/// part is made small without its traces fading.
///
/// A frame is the analyzer's screen, 3 wide to 2 tall, at one or more pixels a pixel, with a GIF's caption under it
/// and the room its labels took above it (`room`).
/// The picture shows the graph and the top half of the waterfall: the panel at the left, the frequency line at the
/// bottom and the waterfall's older half say nothing at this size.
public enum ThumbnailPicture {
  /// A picture's pixels: red, green, blue and a fourth byte each, row by row from the top.
  public struct Pixels: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var rgba: [UInt8]
    /// Made from a light frame for reading (`readable`): the light sheet black here, and what's darker than it lit.
    public var light = false

    public init(width: Int, height: Int, rgba: [UInt8]) {
      self.width = width
      self.height = height
      self.rgba = rgba
    }

    /// The frame as the rest of this reads it, lit on black: itself, or a light GIF's (`PictureAppearance.light`) with
    /// every colour as far from black as it was from the sheet. `reduced` makes its small picture light again.
    public var readable: Pixels {
      let ground = LightPicture.sheetLevel
      // On the light sheet? A pixel in a few hundred says so: the analyzer's own colours have no such grey.
      var (sheet, black) = (0, 0)
      for i in stride(from: 0, to: rgba.count - 3, by: 4 * 331) {
        if rgba[i] == ground, rgba[i + 1] == ground, rgba[i + 2] == ground { sheet += 1 }
        if Int(rgba[i]) + Int(rgba[i + 1]) + Int(rgba[i + 2]) <= 30 { black += 1 }
      }
      guard !light, sheet > black, sheet * 50 > rgba.count / (4 * 331) else { return self }
      var out = self
      out.light = true
      out.invert()
      return out
    }

    /// Each colour as far from black as it was from the light sheet, or back.
    mutating func invert() {
      let ground = LightPicture.sheetLevel
      rgba.withUnsafeMutableBufferPointer { bytes in
        for i in bytes.indices where i & 3 != 3 { bytes[i] = bytes[i] > ground ? 0 : ground - bytes[i] }
      }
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
  /// by 320, with whatever room above it and caption under it. Nil for a frame of another shape.
  public static func screenHeight(width: Int, height: Int) -> Int? {
    guard width >= 480, width % 480 == 0, height >= width * 2 / 3 else { return nil }
    return width * 2 / 3
  }

  /// A GIF's caption, in the analyzer's rows: none, a line, or two with a program's notes (`CaptionStrip`).
  static let captions = [0, 16, 32]
  /// The rows between the graph's grid lines, by the waterfall's size (none, small, big, biggest). The first line is
  /// the screen's first row, and there are ten (firmware v1.4).
  static let gridSteps = [31, 24, 18, 9]
  /// How many of the ten must show for the screen to be there, the rest under labels, traces or a menu.
  static let leastLines = 4

  /// How far down `frame` the analyzer's screen starts, in its pixels: the room its labels took above the picture
  /// (`LabelRoom`), which a GIF is taller by. The frame's height leaves three places for it, one for each caption, and
  /// the graph's grid lines fit one of them. 0 where the screen is at the top, or no grid shows where it is. Nil for a
  /// frame that isn't the analyzer's screen.
  public static func room(of frame: Pixels) -> Int? {
    guard let screen = screenHeight(width: frame.width, height: frame.height) else { return nil }
    let scale = frame.width / 480
    let rest = frame.height - screen
    let starts = Set([0] + captions.map { rest - $0 * scale }.filter { $0 > 0 })
    guard starts.count > 1 else { return 0 }
    // A grid line: dots of grey across the graph, a pixel in two or three, where a keypad's keys are grey all over.
    func isLine(_ y: Int) -> Bool {
      var (grey, seen) = (0, 0)
      for x in stride(from: 30 * scale, to: frame.width, by: scale) {
        let p = frame.at(x, y)
        seen += 1
        let (high, low) = (max(p.r, p.g, p.b), min(p.r, p.g, p.b))
        if low >= (frame.light ? 0x30 : 0x70), high < (frame.light ? 0x70 : 0xF0), high - low < 24 { grey += 1 }
      }
      return grey * 4 > seen && grey * 5 < seen * 3
    }
    let found = starts.map { start -> (start: Int, lines: Int) in
      let lines = gridSteps.map { step in (0..<10).filter { isLine(start + $0 * step * scale) }.count }
      return (start: start, lines: lines.max() ?? 0)
    }.sorted { $0.lines > $1.lines }
    guard found[0].lines >= leastLines, found[0].lines > found[1].lines else { return 0 }
    return found[0].start
  }

  /// A row of the screen is the waterfall's when this share of it, right of the panel, isn't black: the graph's
  /// rows are mostly black, whatever stands in them.
  static let filled = 0.8
  /// The rows a waterfall begins at, by its size: the graph above it is 90, 180 or 240 rows.
  static let waterfallTops = [90, 180, 240]

  /// The part of `frame` its small picture shows: from the graph's left edge to the right, from the screen's top, under
  /// any room above it, down to the middle of the waterfall, or to the frequency line where there's no waterfall. Nil
  /// for a frame that isn't the analyzer's screen.
  public static func crop(of frame: Pixels) -> Crop? {
    guard let room = room(of: frame) else { return nil }
    let scale = frame.width / 480
    let left = 30 * scale
    // The waterfall ends where the frequency line begins, whatever its size (rows 310 and 311 of 320).
    let bottom = 311 * scale
    func isFilled(_ row: Int) -> Bool {
      let y = room + row * scale
      var (lit, seen) = (0, 0)
      for x in stride(from: left, to: frame.width, by: scale) {
        let p = frame.at(x, y)
        seen += 1
        if p.r + p.g + p.b > (frame.light ? 0 : 30) { lit += 1 }  // a light waterfall's quiet part is nearly the sheet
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
    let height = top.map { $0 + (bottom - $0) / 2 } ?? bottom
    return Crop(x: left, y: room, width: frame.width - left, height: height, waterfallTop: top.map { room + $0 })
  }

  /// `crop` of `frame` made `width` by `height`. A pixel of the result stands for a block of the frame. Averaging
  /// the block lets a trace one pixel wide fade into the black around it, so where the block has a trace's own
  /// colour in it (bright and saturated: a trace's yellow, cyan or green, a label's edge), the pixel takes the
  /// brightest of those. The grid's grey and a label's white words are averaged, so the grid stays faint. In the
  /// waterfall a signal's warm pixels are kept over the blue.
  ///
  /// The peaks' `labels` aren't made small with the rest: at this size a label's box is a few pixels, a busy
  /// frame's boxes ran together into one line along the top, and in the graph's middle the traces' brighter pixels
  /// won over their edges. Their boxes, their words and their arrows are left out (taken as the graph's black), and
  /// a few small boxes of their colour are drawn instead, `mark` pixels each, apart from one another (`marks`), at
  /// most `most`.
  public static func reduced(
    _ frame: Pixels, crop c: Crop, width: Int, height: Int, labels: Labels = .none,
    mark: (width: Int, height: Int) = (0, 0), most: Int = 0
  ) -> Pixels {
    let s = max(frame.width / 480, 1)
    let graphEnd = min(c.y + c.graphRows, frame.height)
    // The labels' boxes, a pixel of the analyzer's around them.
    var covered = [Bool](repeating: false, count: labels.colour == nil ? 0 : frame.width * max(graphEnd, 0))
    for box in labels.boxes where !covered.isEmpty {
      for y in max(box.y - s, 0)..<min(box.y + box.height + s, graphEnd) {
        for x in max(box.x - s, 0)..<min(box.x + box.width + s, frame.width) { covered[y * frame.width + x] = true }
      }
    }
    func label(_ x: Int, _ y: Int, _ p: (r: Int, g: Int, b: Int)) -> Bool {
      guard let colour = labels.colour, y < graphEnd else { return false }
      return covered[y * frame.width + x] || Colour(p.r, p.g, p.b).near(colour)
    }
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
            count += 1
            if label(x, y, p) { continue }
            sum = (sum.r + p.r, sum.g + p.g, sum.b + p.b)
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
    // The labels' marks: an edge a pixel wide in the labels' colour, black inside.
    if let colour = labels.colour, mark.width > 0, mark.height > 0 {
      for box in marks(of: labels.boxes, crop: c, width: width, height: height, mark: mark, most: most) {
        for y in box.y..<min(box.y + box.height, height) {
          for x in box.x..<min(box.x + box.width, width) {
            let edge = x == box.x || y == box.y || x == box.x + box.width - 1 || y == box.y + box.height - 1
            let i = (y * width + x) * 4
            (out[i], out[i + 1], out[i + 2]) = edge ? (UInt8(colour.r), UInt8(colour.g), UInt8(colour.b)) : (0, 0, 0)
          }
        }
      }
    }
    var made = Pixels(width: width, height: height, rgba: out)
    if frame.light { made.invert() }
    return made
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
  /// its black, so the frame with the most standing has the most lit. And where its labels are (`labels`), across
  /// and down the graph.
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
    let rows = Double(max(c.graphRows, 1))
    let spots = labels(in: frame, crop: c).boxes.map {
      (x: ($0.midX - Double(c.x)) / Double(max(c.width, 1)), y: ($0.midY - Double(c.y)) / rows)
    }
    return BusiestFrame.Small(width: max(width, 0), height: max(height, 0), levels: levels, labels: spots)
  }
}

// MARK: - The peaks' labels

extension ThumbnailPicture {
  /// A colour, red, green and blue.
  public struct Colour: Equatable, Sendable {
    public var r: Int
    public var g: Int
    public var b: Int

    public init(_ r: Int, _ g: Int, _ b: Int) { (self.r, self.g, self.b) = (r, g, b) }

    /// Within `near` of another in each of its three.
    func near(_ other: Colour, _ near: Int = ThumbnailPicture.near) -> Bool {
      abs(r - other.r) <= near && abs(g - other.g) <= near && abs(b - other.b) <= near
    }
  }

  /// A label's box as a frame shows it, in the frame's pixels: its edge included.
  public struct Box: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }

    public var midX: Double { Double(x) + Double(width) / 2 }
    public var midY: Double { Double(y) + Double(height) / 2 }
    func holds(_ px: Int, _ py: Int, margin: Int = 0) -> Bool {
      px >= x - margin && px < x + width + margin && py >= y - margin && py < y + height + margin
    }
  }

  /// The labels a frame's graph shows: their boxes, and the colour of their edges and arrows (nil for none).
  public struct Labels: Equatable, Sendable {
    public var colour: Colour?
    public var boxes: [Box]

    public init(colour: Colour? = nil, boxes: [Box] = []) { (self.colour, self.boxes) = (colour, boxes) }
    public static let none = Labels()
  }

  /// How far a pixel of a label's edge may be from the edge's colour: a GIF's colours are a palette's, a little off.
  static let near = 28
  /// A label's least size, in the analyzer's pixels: the smallest label holds a frequency of three digits.
  static let leastBox = (width: 12, height: 7)
  /// And its most: a label of three lines, a little more.
  static let mostBox = (width: 120, height: 60)
  /// The share of a box's right edge and bottom that must be its edge's colour, the rest crossed by a trace or
  /// covered by another label.
  static let edgeShare = 0.5
  /// The share of its top and its sides: a line with a trace or two across it, where the grid's dotted lines are
  /// half there.
  static let solid = 0.8

  /// The labels in `frame`'s graph (`crop`'s rows above its waterfall) and in the room above it, found by their boxes
  /// alone, so a GIF of any version is read the same: a line of one colour along a box's top, with lines down from it
  /// at its sides and a line across its bottom, and none of that colour inside. Labels side by side share one top, and
  /// one that covers another's side leaves the top's end as that side. The analyzer draws no such thing on its graph:
  /// its traces wander, its grid is dotted and its menu's buttons are filled. Of boxes in more than one colour, the
  /// colour most have is the labels'.
  public static func labels(in frame: Pixels, crop c: Crop) -> Labels {
    let s = max(frame.width / 480, 1)
    let (left, top) = (c.x, 0)
    let right = min(c.x + c.width, frame.width)
    let bottom = min(c.y + c.graphRows, frame.height)
    // The graph at the analyzer's own size, each of its pixels the brightest of the frame's pixels on its diagonal:
    // a GIF of two pixels a pixel may draw a label's side or top a pixel wide, in either of its columns or rows, and
    // the diagonal has a pixel in each. Each colour is one number, red in its lowest byte, then green and blue, so
    // the search runs quickly in any build.
    let (w, h) = ((right - left) / s, (bottom - top) / s)
    guard w > leastBox.width, h > leastBox.height, frame.rgba.count >= frame.width * frame.height * 4 else { return .none }
    var graph = [UInt32](repeating: 0, count: w * h)
    frame.rgba.withUnsafeBytes { rgba in
      graph.withUnsafeMutableBufferPointer { out in
        let step = (frame.width + 1) * 4
        for v in 0..<h {
          let row = ((top + v * s) * frame.width + left) * 4
          for u in 0..<w {
            var best: UInt32 = 0
            var bright: UInt32 = 0
            var at = row + u * s * 4
            for _ in 0..<s {
              let pixel = rgba.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian & 0xFF_FFFF
              let sum = (pixel & 255) + ((pixel >> 8) & 255) + (pixel >> 16)
              if sum > bright {
                bright = sum
                best = pixel
              }
              at += step
            }
            out[v * w + u] = best
          }
        }
      }
    }
    @inline(__always) func near(_ a: UInt32, _ b: UInt32) -> Bool {
      abs(Int(a & 255) - Int(b & 255)) <= Self.near && abs(Int((a >> 8) & 255) - Int((b >> 8) & 255)) <= Self.near
        && abs(Int(a >> 16) - Int(b >> 16)) <= Self.near
    }
    func colour(_ a: UInt32) -> Colour { Colour(Int(a & 255), Int((a >> 8) & 255), Int(a >> 16)) }
    var boxes: [(box: Box, colour: Colour)] = []
    graph.withUnsafeBufferPointer { graph in
      func hit(_ u: Int, _ v: Int, _ colour: UInt32) -> Bool {
        u >= 0 && v >= 0 && u < w && v < h && near(graph[v * w + u], colour)
      }
      // How far a line of `colour` runs from (u, v) by (du, dv), over gaps of two at most where a trace crosses it.
      func run(_ u: Int, _ v: Int, _ du: Int, _ dv: Int, _ colour: UInt32, most: Int) -> Int {
        var (length, gap, k) = (0, 0, 1)
        while k <= most, u + k * du < w, v + k * dv < h {
          if hit(u + k * du, v + k * dv, colour) {
            (length, gap) = (k, 0)
          } else {
            gap += 1
            if gap > 2 { break }
          }
          k += 1
        }
        return length
      }
      // The share of the `count` + 1 pixels from (u, v) by (du, dv) that are `colour`.
      func share(_ u: Int, _ v: Int, _ du: Int, _ dv: Int, _ count: Int, _ colour: UInt32) -> Double {
        guard count > 0 else { return 0 }
        var hits = 0
        for k in 0...count where hit(u + k * du, v + k * dv, colour) { hits += 1 }
        return Double(hits) / Double(count + 1)
      }
      for v in 0..<(h - leastBox.height) {
        var u = 0
        while u < w - leastBox.width {
          let here = graph[v * w + u]
          // A line's colour, not the graph's black nor its grid's dim grey, where a line begins: nothing of its
          // colour left of it or above it, and its colour right of it.
          guard max(here >> 16, (here >> 8) & 255, here & 255) >= (frame.light ? 45 : 90), near(graph[v * w + u + 1], here),
            u == 0 || !near(graph[v * w + u - 1], here), v == 0 || !near(graph[(v - 1) * w + u], here)
          else {
            u += 1
            continue
          }
          // The top of a label, or of a row of labels side by side: a line, not the grid's dots, which a run steps
          // over.
          let across = run(u, v, 1, 0, here, most: mostBox.width * 4)
          guard across >= leastBox.width, share(u, v, 1, 0, across, here) >= solid else {
            u += 1
            continue
          }
          // Its sides: the lines that go down from it. A label covered by the next one keeps its top's end as its
          // side.
          var sides: [(k: Int, down: Int?)] = []
          for k in 0...across {
            let down = run(u + k, v, 0, 1, here, most: mostBox.height)
            let side = down >= leastBox.height && share(u + k, v, 0, 1, down, here) >= solid ? down : nil
            guard side != nil || k == 0 || k == across else { continue }
            if let last = sides.last, k - last.k <= 2 {
              if last.down == nil, side != nil { sides[sides.count - 1] = (k, side) }
              continue
            }
            sides.append((k, side))
          }
          for (a, b) in zip(sides, sides.dropFirst()) {
            let wide = b.k - a.k
            guard (leastBox.width...mostBox.width).contains(wide), let down = [a.down, b.down].compactMap({ $0 }).max()
            else { continue }
            let bu = u + a.k
            // Hollow: just inside its corner isn't its colour.
            guard !hit(bu + 2, v + 2, here) else { continue }
            // Its bottom: the first line across, a little past where its sides were seen to run where a trace
            // crosses a corner. With one side, it needs its bottom: an arrow that goes straight down from a
            // label's bottom is a line down from a line too.
            let seen = (leastBox.height...down + 3).first { share(bu, v + $0, 1, 0, wide, here) >= edgeShare }
            guard seen != nil || (a.down != nil && b.down != nil) else { continue }
            let tall = seen ?? down
            // And none of it inside: a label holds its words on its fill, where a trace that wanders into the
            // shape of a box has more of itself inside.
            var inside = 0
            for y in (v + 2)..<max(v + tall - 1, v + 2) {
              for x in (bu + 2)..<max(bu + wide - 1, bu + 2) where hit(x, y, here) { inside += 1 }
            }
            guard inside <= (wide - 3) * (tall - 3) / 33 else { continue }
            let box = Box(x: left + bu * s, y: top + v * s, width: (wide + 1) * s, height: (tall + 1) * s)
            guard !boxes.contains(where: { abs($0.box.x - box.x) <= 2 * s && abs($0.box.y - box.y) <= 2 * s })
            else { continue }
            boxes.append((box, colour(here)))
          }
          u += across + 1
        }
      }
    }
    guard !boxes.isEmpty else { return .none }
    // The labels' colour: the one most boxes are near.
    let colour = boxes.map(\.colour).max { a, b in
      boxes.filter { $0.colour.near(a) }.count < boxes.filter { $0.colour.near(b) }.count
    }!
    return Labels(colour: colour, boxes: boxes.filter { $0.colour.near(colour) }.map(\.box))
  }

  /// Where the small picture draws a mark for the labels: one small box for each group of labels near one another,
  /// so far apart that each stands alone, and `most` at most. `width` by `height` is the small picture's size and
  /// `mark` a mark's, in its pixels. Each mark is at its labels' middle, inside the graph. The groups are joined
  /// nearest first, until every two marks are a mark's width apart across or its height apart up and down.
  public static func marks(
    of labels: [Box], crop c: Crop, width: Int, height: Int, mark: (width: Int, height: Int), most: Int
  ) -> [Box] {
    guard !labels.isEmpty, c.width > 0, c.height > 0, width > 0, height > 0, most > 0 else { return [] }
    let graphBottom = Double(height) * Double(c.graphRows) / Double(c.height)
    // Each group: how many labels, and their middle in the small picture's pixels.
    var groups: [(count: Double, x: Double, y: Double)] = labels.map {
      (1, ($0.midX - Double(c.x)) * Double(width) / Double(c.width), ($0.midY - Double(c.y)) * Double(height) / Double(c.height))
    }
    func place(_ g: (count: Double, x: Double, y: Double)) -> Box {
      let x = min(max(Int((g.x - Double(mark.width) / 2).rounded()), 0), width - mark.width)
      let y = min(max(Int((g.y - Double(mark.height) / 2).rounded()), 0), max(Int(graphBottom) - mark.height, 0))
      return Box(x: x, y: y, width: mark.width, height: mark.height)
    }
    // Two marks stand apart when a mark's width lies between them across, or its height up and down.
    func apart(_ a: Box, _ b: Box) -> Bool {
      a.x + a.width + mark.width <= b.x || b.x + b.width + mark.width <= a.x
        || a.y + a.height + mark.height <= b.y || b.y + b.height + mark.height <= a.y
    }
    while groups.count > 1 {
      let placed = groups.map(place)
      var nearest: (i: Int, j: Int, distance: Double)?
      for i in groups.indices {
        for j in groups.indices where j > i {
          guard groups.count > most || !apart(placed[i], placed[j]) else { continue }
          let dx = (groups[i].x - groups[j].x) / Double(mark.width)
          let dy = (groups[i].y - groups[j].y) / Double(mark.height)
          let distance = dx * dx + dy * dy
          if nearest.map({ distance < $0.distance }) ?? true { nearest = (i, j, distance) }
        }
      }
      guard let (i, j, _) = nearest else { break }
      let (a, b) = (groups[i], groups[j])
      let count = a.count + b.count
      groups[i] = (count, (a.x * a.count + b.x * b.count) / count, (a.y * a.count + b.y * b.count) / count)
      groups.remove(at: j)
    }
    return groups.map(place).sorted { ($0.x, $0.y) < ($1.x, $1.y) }
  }
}
