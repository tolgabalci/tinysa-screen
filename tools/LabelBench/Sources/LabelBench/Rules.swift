import CoreGraphics
import Foundation

/// The label rules as `PeakLabels` (5ab2d2c7) has them, copied word for word so the bench judges every method by the
/// same rules without reaching into TinySAKit's internals: a spot's own rules and price (`spot`), where an arrow
/// starts (`leaving`), and what two labels, or a label and one leaving, must keep (`apart`, `clear`).
enum Rules {
  struct Spot {
    var rect: CGRect
    var start: CGPoint?
    var cost: CGFloat
  }

  struct Taken {
    var rect: CGRect
    var arrow: (from: CGPoint, to: CGPoint)?
    var line: [[CGPoint]]

    func covers(_ tops: [CGPoint], gap: CGFloat) -> Bool {
      let clearance = max(3, gap * 0.75)
      return tops.contains { top in
        if rect.insetBy(dx: -clearance, dy: -clearance).contains(top) { return true }
        guard let arrow, hypot(top.x - arrow.to.x, top.y - arrow.to.y) > gap * 1.5 else { return false }
        return Rules.distance(top, from: arrow.from, to: arrow.to) < gap
      }
    }

    func clear(of rect: CGRect, start: CGPoint?, top: CGPoint, margin: CGFloat) -> Bool {
      if self.rect.insetBy(dx: -margin, dy: -margin).intersects(rect) { return false }
      if let arrow, Rules.crosses(arrow.from, arrow.to, rect.insetBy(dx: -margin / 2, dy: -margin / 2)) { return false }
      if let start {
        if Rules.crosses(start, top, self.rect.insetBy(dx: -margin / 2, dy: -margin / 2)) { return false }
        if let arrow, Rules.intersects(start, top, arrow.from, arrow.to) { return false }
        for run in line {
          for (a, b) in zip(run, run.dropFirst()) where Rules.intersects(start, top, a, b) { return false }
        }
      }
      return true
    }
  }

  enum Price {
    static let centredHigher: CGFloat = 100
    static let shiftedTouching: CGFloat = 150
    static let shiftedArrow: CGFloat = 200
    static let besideTouching: CGFloat = 300
    static let besideArrow: CGFloat = 400
    static let below: CGFloat = 600
    static let covering: CGFloat = 2
    static let staying: CGFloat = 80
    static let unplaced: CGFloat = 10_000
  }

  static let steepest: CGFloat = 50 * .pi / 180

  static func apart(_ a: Spot, _ aTop: CGPoint, _ b: Spot, _ bTop: CGPoint, margin: CGFloat) -> Bool {
    if a.rect.insetBy(dx: -margin, dy: -margin).intersects(b.rect) { return false }
    if let start = b.start, crosses(start, bTop, a.rect.insetBy(dx: -margin / 2, dy: -margin / 2)) { return false }
    if let start = a.start {
      if crosses(start, aTop, b.rect.insetBy(dx: -margin / 2, dy: -margin / 2)) { return false }
      if let other = b.start, intersects(start, aTop, other, bTop) { return false }
    }
    return true
  }

  /// `PeakLabels.spot(_:for:...)`: the spot `rect` for label `i`, priced; nil where it can't go.
  static func spot(
    _ rect: CGRect, for i: Int, tops: [CGPoint], within bounds: CGRect, gap: CGFloat, line: Line,
    others: [CGPoint] = [], deepest: CGFloat = .infinity
  ) -> Spot? {
    guard rect.minX >= bounds.minX - 1e-6, rect.maxX <= bounds.maxX + 1e-6, rect.minY >= bounds.minY - 1e-6,
      rect.maxY <= bounds.maxY + 1e-6
    else { return nil }
    guard rect.minY <= tops[i].y + deepest + 1e-6 else { return nil }
    for words in line.words where rect.insetBy(dx: -1, dy: -1).intersects(words) { return nil }
    let clearance = max(3, gap * 0.75)
    let cleared = rect.insetBy(dx: -clearance, dy: -clearance)
    for other in tops where cleared.contains(other) { return nil }
    for other in others where cleared.contains(other) { return nil }
    let top = tops[i]
    let near = gap * 2.5
    let shortest = gap * 5
    let shift = abs(rect.midX - top.x)
    let centred = shift < 0.5
    let leaving = Self.leaving(rect, to: top)
    let start = leaving?.from ?? arrow(from: rect, to: top).from
    let length = hypot(top.x - start.x, top.y - start.y)
    let lean = leaving?.lean ?? 1
    func alone(_ zone: CGRect) -> Bool {
      for (k, other) in tops.enumerated() where k != i && zone.contains(other) { return false }
      return true
    }
    var cost: CGFloat
    var touching = false
    if rect.maxY <= top.y - gap + 0.5 {
      let under = top.x >= rect.minX + gap && top.x <= rect.maxX - gap
      let zone = CGRect(x: rect.minX - gap, y: rect.maxY, width: rect.width + 2 * gap, height: near + gap)
      touching = under && rect.maxY >= top.y - near && alone(zone)
      if touching {
        cost = centred ? 0 : Price.shiftedTouching + 2 * shift
      } else if centred {
        cost = Price.centredHigher + length / 2
      } else {
        cost = Price.shiftedArrow + length * slant(lean) + shift / 2
      }
    } else if rect.minY >= top.y + gap - 0.5 {
      cost = Price.below + length * slant(lean)
    } else {
      let level = top.y >= rect.minY + gap && top.y <= rect.maxY - gap
      let across = top.x < rect.minX ? rect.minX - top.x : top.x - rect.maxX
      guard across >= gap - 0.5 else { return nil }
      let facing = top.x < rect.minX ? rect.minX - near - gap : rect.maxX
      let zone = CGRect(x: facing, y: rect.minY - gap, width: near + gap, height: rect.height + 2 * gap)
      let under = CGRect(x: rect.minX, y: rect.maxY, width: rect.width, height: near + gap)
      touching =
        level && across <= near && alone(zone) && alone(under)
        && !others.contains { zone.contains($0) || under.contains($0) }
      if touching {
        cost = Price.besideTouching + abs(rect.midY - top.y) / 2 + across
      } else {
        cost = Price.besideArrow + length * slant(lean)
      }
    }
    if !touching {
      guard leaving != nil, length >= shortest else { return nil }
      for (k, other) in tops.enumerated() where k != i && hypot(other.x - top.x, other.y - top.y) > gap * 1.5 {
        if distance(other, from: start, to: top) < gap { return nil }
      }
    }
    cost += Price.covering * CGFloat(line.covered(by: rect))
    return Spot(rect: rect, start: touching ? nil : start, cost: cost)
  }

  static func slant(_ lean: CGFloat) -> CGFloat { 1 + 2 * lean * lean }

  static func leaving(_ rect: CGRect, to top: CGPoint) -> (from: CGPoint, lean: CGFloat)? {
    let sides = [
      (CGPoint(x: rect.midX, y: rect.maxY), CGVector(dx: 0, dy: 1)),
      (CGPoint(x: rect.midX, y: rect.minY), CGVector(dx: 0, dy: -1)),
      (CGPoint(x: rect.minX, y: rect.midY), CGVector(dx: -1, dy: 0)),
      (CGPoint(x: rect.maxX, y: rect.midY), CGVector(dx: 1, dy: 0)),
    ]
    var best: (from: CGPoint, lean: CGFloat)?
    for (from, out) in sides {
      let (dx, dy) = (top.x - from.x, top.y - from.y)
      let length = hypot(dx, dy)
      guard length > 0 else { continue }
      let along = (dx * out.dx + dy * out.dy) / length
      guard along > 0 else { continue }
      let angle = CGFloat(acos(Double(min(along, 1))))
      guard angle <= steepest + 1e-9 else { continue }
      let lean = angle / steepest
      if lean < (best?.lean ?? .infinity) - 0.05 { best = (from, lean) }
    }
    return best
  }

  static func arrow(from rect: CGRect, to top: CGPoint) -> (from: CGPoint, to: CGPoint) {
    if let leaving = leaving(rect, to: top) { return (leaving.from, top) }
    if top.y >= rect.maxY { return (CGPoint(x: rect.midX, y: rect.maxY), top) }
    if top.y <= rect.minY { return (CGPoint(x: rect.midX, y: rect.minY), top) }
    return (CGPoint(x: top.x < rect.midX ? rect.minX : rect.maxX, y: rect.midY), top)
  }

  static func crosses(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> Bool {
    var low: CGFloat = 0
    var high: CGFloat = 1
    let dx = b.x - a.x
    let dy = b.y - a.y
    for side in 0..<4 {
      let p: CGFloat
      let q: CGFloat
      switch side {
      case 0: (p, q) = (-dx, a.x - rect.minX)
      case 1: (p, q) = (dx, rect.maxX - a.x)
      case 2: (p, q) = (-dy, a.y - rect.minY)
      default: (p, q) = (dy, rect.maxY - a.y)
      }
      if p == 0 {
        if q <= 0 { return false }
        continue
      }
      let t = q / p
      if p < 0 { low = max(low, t) } else { high = min(high, t) }
      if low >= high { return false }
    }
    return true
  }

  static func intersects(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
    func turn(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
      (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
    }
    let first = turn(a, b, c) * turn(a, b, d)
    let second = turn(c, d, a) * turn(c, d, b)
    return first < 0 && second < 0
  }

  static func distance(_ point: CGPoint, from a: CGPoint, to b: CGPoint) -> CGFloat {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let lengthSquared = dx * dx + dy * dy
    guard lengthSquared > 0 else { return hypot(point.x - a.x, point.y - a.y) }
    let t = min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared, 0), 1)
    return hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy))
  }

  /// How far a label at `rect` is from its peak's `top`: from the box's nearest point.
  static func reach(_ rect: CGRect, to top: CGPoint) -> CGFloat {
    hypot(max(rect.minX - top.x, 0, top.x - rect.maxX), max(rect.minY - top.y, 0, top.y - rect.maxY))
  }

  /// `PeakLabels.Line`: the held line column by column, to count the columns a label covers.
  struct Line {
    let left: Int
    var low: [CGFloat]
    var high: [CGFloat]
    var words: [CGRect] = []

    init(_ points: [CGPoint?], within bounds: CGRect, words: [CGRect] = []) {
      self.words = words
      left = Int(bounds.minX.rounded(.down))
      let count = max(0, Int(bounds.maxX.rounded(.up)) - left + 1)
      low = Array(repeating: .infinity, count: count)
      high = Array(repeating: -.infinity, count: count)
      var previous: CGPoint?
      for point in points {
        guard let point else {
          previous = nil
          continue
        }
        let from = previous ?? point
        previous = point
        let (a, b) = from.x <= point.x ? (from, point) : (point, from)
        let first = max(Int(a.x.rounded(.down)) - left, 0)
        let last = min(Int(b.x.rounded(.up)) - left, count - 1)
        guard first <= last else { continue }
        let span = max(b.x - a.x, 1e-6)
        for column in first...last {
          let x = CGFloat(column + left)
          let t0 = min(max((x - a.x) / span, 0), 1)
          let t1 = min(max((x + 1 - a.x) / span, 0), 1)
          let y0 = a.y + (b.y - a.y) * t0
          let y1 = a.y + (b.y - a.y) * t1
          low[column] = min(low[column], min(y0, y1) - 1)
          high[column] = max(high[column], max(y0, y1) + 1)
        }
      }
    }

    func covered(by rect: CGRect) -> Int {
      guard !low.isEmpty else { return 0 }
      let first = max(Int(rect.minX.rounded(.down)) - left, 0)
      let last = min(Int(rect.maxX.rounded(.up)) - left - 1, low.count - 1)
      guard first <= last else { return 0 }
      var count = 0
      for column in first...last where low[column] <= rect.maxY && high[column] >= rect.minY { count += 1 }
      return count
    }
  }
}
