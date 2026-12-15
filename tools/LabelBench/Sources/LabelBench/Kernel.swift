import CoreGraphics
import Foundation

/// A box by its edges, in doubles, every test inlined: CoreGraphics' rectangle functions are calls into another
/// library, and a layout makes millions of them. Same rules as CGRect for boxes of positive size: two boxes that only
/// share an edge don't meet, and a box holds a point on its left and top edges but not on its right and bottom ones.
struct Box: Equatable {
  var x0: Double
  var y0: Double
  var x1: Double
  var y1: Double

  @inline(__always) init(x0: Double, y0: Double, x1: Double, y1: Double) {
    (self.x0, self.y0, self.x1, self.y1) = (x0, y0, x1, y1)
  }
  @inline(__always) init(_ r: CGRect) {
    (x0, y0, x1, y1) = (Double(r.minX), Double(r.minY), Double(r.maxX), Double(r.maxY))
  }
  @inline(__always) init(x: Double, y: Double, w: Double, h: Double) {
    (x0, y0, x1, y1) = (x, y, x + w, y + h)
  }
  var cg: CGRect { CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0) }
  @inline(__always) var midX: Double { (x0 + x1) / 2 }
  @inline(__always) var midY: Double { (y0 + y1) / 2 }
  @inline(__always) var w: Double { x1 - x0 }
  @inline(__always) var h: Double { y1 - y0 }
  @inline(__always) func grown(_ d: Double) -> Box { Box(x0: x0 - d, y0: y0 - d, x1: x1 + d, y1: y1 + d) }
  @inline(__always) func meets(_ b: Box) -> Bool { x0 < b.x1 && b.x0 < x1 && y0 < b.y1 && b.y0 < y1 }
  @inline(__always) func holds(_ x: Double, _ y: Double) -> Bool { x >= x0 && x < x1 && y >= y0 && y < y1 }
  @inline(__always) func union(_ b: Box) -> Box {
    Box(x0: min(x0, b.x0), y0: min(y0, b.y0), x1: max(x1, b.x1), y1: max(y1, b.y1))
  }
}

/// The rules of `Rules` (the copy of `PeakLabels`'), in `Box` and doubles, for a layout's hot loops. The bench's
/// self-test (`--selftest`) checks them against `Rules` on real scenes.
enum Fast {
  @inline(__always)
  static func crosses(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ r: Box) -> Bool {
    var low = 0.0
    var high = 1.0
    let dx = bx - ax
    let dy = by - ay
    // Left, right, top, bottom, as `Rules.crosses`.
    var p = -dx
    var q = ax - r.x0
    if p == 0 { if q <= 0 { return false } } else {
      let t = q / p
      if p < 0 { low = max(low, t) } else { high = min(high, t) }
      if low >= high { return false }
    }
    p = dx
    q = r.x1 - ax
    if p == 0 { if q <= 0 { return false } } else {
      let t = q / p
      if p < 0 { low = max(low, t) } else { high = min(high, t) }
      if low >= high { return false }
    }
    p = -dy
    q = ay - r.y0
    if p == 0 { if q <= 0 { return false } } else {
      let t = q / p
      if p < 0 { low = max(low, t) } else { high = min(high, t) }
      if low >= high { return false }
    }
    p = dy
    q = r.y1 - ay
    if p == 0 { if q <= 0 { return false } } else {
      let t = q / p
      if p < 0 { low = max(low, t) } else { high = min(high, t) }
      if low >= high { return false }
    }
    return true
  }

  @inline(__always)
  static func intersects(
    _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ cx: Double, _ cy: Double, _ dx: Double, _ dy: Double
  ) -> Bool {
    @inline(__always) func turn(_ px: Double, _ py: Double, _ qx: Double, _ qy: Double, _ rx: Double, _ ry: Double)
      -> Double
    { (qx - px) * (ry - py) - (qy - py) * (rx - px) }
    let first = turn(ax, ay, bx, by, cx, cy) * turn(ax, ay, bx, by, dx, dy)
    let second = turn(cx, cy, dx, dy, ax, ay) * turn(cx, cy, dx, dy, bx, by)
    return first < 0 && second < 0
  }

  @inline(__always)
  static func distance(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
    let dx = bx - ax
    let dy = by - ay
    let l2 = dx * dx + dy * dy
    guard l2 > 0 else { return hypot(px - ax, py - ay) }
    let t = min(max(((px - ax) * dx + (py - ay) * dy) / l2, 0), 1)
    return hypot(px - (ax + t * dx), py - (ay + t * dy))
  }

  @inline(__always)
  static func distanceSquared(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
    let dx = bx - ax
    let dy = by - ay
    let l2 = dx * dx + dy * dy
    guard l2 > 0 else { return (px - ax) * (px - ax) + (py - ay) * (py - ay) }
    let t = min(max(((px - ax) * dx + (py - ay) * dy) / l2, 0), 1)
    let (qx, qy) = (px - (ax + t * dx), py - (ay + t * dy))
    return qx * qx + qy * qy
  }

  static let steepest = Double(Rules.steepest)
  /// A side whose cosine to the top is under this leans past `steepest` (with the rules' tolerance, a hair looser, so
  /// the exact test below still decides every case near the edge).
  static let leastAlong = cos(steepest + 1e-6)

  /// `Rules.leaving`: the middle of the side an arrow to (tx, ty) leaves most squarely, and how far off square.
  @inline(__always)
  static func leaving(_ r: Box, _ tx: Double, _ ty: Double) -> (x: Double, y: Double, lean: Double)? {
    var best: (x: Double, y: Double, lean: Double)?
    @inline(__always) func side(_ fx: Double, _ fy: Double, _ ox: Double, _ oy: Double) {
      let dx = tx - fx
      let dy = ty - fy
      let length = (dx * dx + dy * dy).squareRoot()
      guard length > 0 else { return }
      let along = (dx * ox + dy * oy) / length
      guard along > 0, along >= leastAlong else { return }
      let angle = acos(min(along, 1))
      guard angle <= steepest + 1e-9 else { return }
      let lean = angle / steepest
      if lean < (best?.lean ?? .infinity) - 0.05 { best = (fx, fy, lean) }
    }
    side(r.midX, r.y1, 0, 1)
    side(r.midX, r.y0, 0, -1)
    side(r.x0, r.midY, -1, 0)
    side(r.x1, r.midY, 1, 0)
    return best
  }
}

/// What every spot of a call is tested against, in doubles: the graph, the analyzer's words, the tops with labels and
/// without, the held line's columns, the labels leaving.
struct Ground {
  let bounds: Box
  let words: [Box]
  let tx: [Double]
  let ty: [Double]
  let ox: [Double]
  let oy: [Double]
  let gap: Double
  let margin: Double
  let left: Int
  let low: [Double]
  let high: [Double]
  let taken: [Rules.Taken]
  let takenBoxes: [Box]

  init(_ input: LayoutInput, line: Rules.Line) {
    bounds = Box(input.bounds)
    words = input.words.map(Box.init)
    tx = input.tops.map { Double($0.x) }
    ty = input.tops.map { Double($0.y) }
    ox = input.others.map { Double($0.x) }
    oy = input.others.map { Double($0.y) }
    gap = Double(input.gap)
    margin = max(1, gap / 2)
    left = line.left
    low = line.low.map(Double.init)
    high = line.high.map(Double.init)
    taken = input.taken
    takenBoxes = input.taken.map { Box($0.rect) }
  }

  /// `Rules.Line.covered`.
  @inline(__always)
  func covered(_ r: Box) -> Int {
    guard !low.isEmpty else { return 0 }
    let first = max(Int(r.x0.rounded(.down)) - left, 0)
    let last = min(Int(r.x1.rounded(.up)) - left - 1, low.count - 1)
    guard first <= last else { return 0 }
    var count = 0
    low.withUnsafeBufferPointer { lo in
      high.withUnsafeBufferPointer { hi in
        for c in first...last where lo[c] <= r.y1 && hi[c] >= r.y0 { count += 1 }
      }
    }
    return count
  }

  /// `Rules.spot` for label `i` at `r`: nil where it can't go, else where its arrow starts (nil for none) and its price.
  func spot(_ r: Box, _ i: Int) -> (sx: Double, sy: Double, arrow: Bool, cost: Double)? {
    let e = 1e-6
    guard r.x0 >= bounds.x0 - e, r.x1 <= bounds.x1 + e, r.y0 >= bounds.y0 - e, r.y1 <= bounds.y1 + e else { return nil }
    let wordsBox = r.grown(1)
    for w in words where wordsBox.meets(w) { return nil }
    let clearance = max(3, gap * 0.75)
    let cleared = r.grown(clearance)
    for k in tx.indices where cleared.holds(tx[k], ty[k]) { return nil }
    for k in ox.indices where cleared.holds(ox[k], oy[k]) { return nil }
    let (topX, topY) = (tx[i], ty[i])
    let near = gap * 2.5
    let shortest = gap * 5
    let shift = abs(r.midX - topX)
    let centred = shift < 0.5
    let leaving = Fast.leaving(r, topX, topY)
    var sx: Double
    var sy: Double
    if let leaving {
      (sx, sy) = (leaving.x, leaving.y)
    } else if topY >= r.y1 {
      (sx, sy) = (r.midX, r.y1)
    } else if topY <= r.y0 {
      (sx, sy) = (r.midX, r.y0)
    } else {
      (sx, sy) = (topX < r.midX ? r.x0 : r.x1, r.midY)
    }
    let length = hypot(topX - sx, topY - sy)
    let lean = leaving?.lean ?? 1
    @inline(__always) func alone(_ z: Box) -> Bool {
      for k in tx.indices where k != i && z.holds(tx[k], ty[k]) { return false }
      return true
    }
    var cost: Double
    var touching = false
    if r.y1 <= topY - gap + 0.5 {
      let under = topX >= r.x0 + gap && topX <= r.x1 - gap
      let zone = Box(x: r.x0 - gap, y: r.y1, w: r.w + 2 * gap, h: near + gap)
      touching = under && r.y1 >= topY - near && alone(zone)
      if touching {
        cost = centred ? 0 : Double(Rules.Price.shiftedTouching) + 2 * shift
      } else if centred {
        cost = Double(Rules.Price.centredHigher) + length / 2
      } else {
        cost = Double(Rules.Price.shiftedArrow) + length * (1 + 2 * lean * lean) + shift / 2
      }
    } else if r.y0 >= topY + gap - 0.5 {
      cost = Double(Rules.Price.below) + length * (1 + 2 * lean * lean)
    } else {
      let level = topY >= r.y0 + gap && topY <= r.y1 - gap
      let across = topX < r.x0 ? r.x0 - topX : topX - r.x1
      guard across >= gap - 0.5 else { return nil }
      let facing = topX < r.x0 ? r.x0 - near - gap : r.x1
      let zone = Box(x: facing, y: r.y0 - gap, w: near + gap, h: r.h + 2 * gap)
      let under = Box(x: r.x0, y: r.y1, w: r.w, h: near + gap)
      if level && across <= near && alone(zone) && alone(under) {
        touching = true
        for k in ox.indices where zone.holds(ox[k], oy[k]) || under.holds(ox[k], oy[k]) {
          touching = false
          break
        }
      }
      if touching {
        cost = Double(Rules.Price.besideTouching) + abs(r.midY - topY) / 2 + across
      } else {
        cost = Double(Rules.Price.besideArrow) + length * (1 + 2 * lean * lean)
      }
    }
    if !touching {
      guard leaving != nil, length >= shortest else { return nil }
      let twin = gap * 1.5 * gap * 1.5
      let near2 = gap * gap
      for k in tx.indices where k != i {
        let (dx, dy) = (tx[k] - topX, ty[k] - topY)
        guard dx * dx + dy * dy > twin else { continue }
        if Fast.distanceSquared(tx[k], ty[k], sx, sy, topX, topY) < near2 { return nil }
      }
    }
    cost += Double(Rules.Price.covering) * Double(covered(r))
    return (sx, sy, !touching, cost)
  }

  /// `Rules.Taken.clear` for every label leaving.
  @inline(__always)
  func clearOfTaken(_ r: Box, _ arrow: Bool, _ sx: Double, _ sy: Double, _ i: Int) -> Bool {
    guard !taken.isEmpty else { return true }
    let (topX, topY) = (tx[i], ty[i])
    for (k, t) in taken.enumerated() {
      let tb = takenBoxes[k]
      if tb.grown(margin).meets(r) { return false }
      if let a = t.arrow, Fast.crosses(Double(a.from.x), Double(a.from.y), Double(a.to.x), Double(a.to.y), r.grown(margin / 2)) {
        return false
      }
      if arrow {
        if Fast.crosses(sx, sy, topX, topY, tb.grown(margin / 2)) { return false }
        if let a = t.arrow,
          Fast.intersects(sx, sy, topX, topY, Double(a.from.x), Double(a.from.y), Double(a.to.x), Double(a.to.y))
        {
          return false
        }
        for run in t.line {
          for (p, q) in zip(run, run.dropFirst())
          where Fast.intersects(sx, sy, topX, topY, Double(p.x), Double(p.y), Double(q.x), Double(q.y)) {
            return false
          }
        }
      }
    }
    return true
  }
}
