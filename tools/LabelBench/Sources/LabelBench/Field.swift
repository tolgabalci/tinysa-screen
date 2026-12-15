import CoreGraphics
import Foundation

/// One layout call's world: the labels' sizes, the peaks, the graph and what's on it, and each label's candidate spots,
/// worked out once a call and only as far as they're needed. Every spot here keeps the hard rules of its own
/// (`Rules.spot`) and keeps clear of the labels leaving; whether two spots can both be taken is `apart`.
enum Profile {
  nonisolated(unsafe) static var section: [String: UInt64] = [:]
  @inline(__always) static func time<T>(_ name: String, _ body: () -> T) -> T {
    let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    let r = body()
    section[name, default: 0] += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0
    return r
  }
  nonisolated(unsafe) static var evaluated = 0
  nonisolated(unsafe) static var nearLists = 0
  nonisolated(unsafe) static var farLists = 0
  nonisolated(unsafe) static var searches = 0
  nonisolated(unsafe) static var nodes = 0
  nonisolated(unsafe) static var outOfBudget = 0
  nonisolated(unsafe) static var fitsCalls = 0
  nonisolated(unsafe) static var tiersCalls = 0
  nonisolated(unsafe) static var tiersFound = 0
  nonisolated(unsafe) static var tiersMembers = 0
  nonisolated(unsafe) static var makeRooms = 0
  nonisolated(unsafe) static var rows = 0
  static var line: String {
    "profile: spots evaluated \(evaluated), near lists \(nearLists), far lists \(farLists), searches \(searches), nodes \(nodes), out of budget \(outOfBudget), fits \(fitsCalls), tiers \(tiersCalls) found \(tiersFound) members \(tiersMembers), make room \(makeRooms), rows \(rows)"
  }
}

final class Field {
  nonisolated(unsafe) static var farStep = Double(ProcessInfo.processInfo.environment["M_FARSTEP"] ?? "") ?? 1
  struct Cand {
    var box: Box
    /// Its box and arrow together, a margin wider: two candidates whose extents don't meet are apart.
    var ext: Box
    var sx: Double
    var sy: Double
    var arrow: Bool
    /// Its peak's top.
    var tx: Double
    var ty: Double
    var cost: Double
    var form: Int

    var rect: CGRect { box.cg }
    var start: CGPoint? { arrow ? CGPoint(x: sx, y: sy) : nil }
  }

  let input: LayoutInput
  let n: Int
  let tops: [CGPoint]
  let bounds: CGRect
  let gap: CGFloat
  let margin: CGFloat
  let line: Rules.Line
  let ground: Ground
  /// Each label's age rank: 0 the oldest.
  var rank: [Int]
  var order: [Int]
  private var near: [Int: [Cand]] = [:]
  private var touching: [Int: [Cand]] = [:]
  private var far: [Int: [Cand]] = [:]
  var evaluated = 0
  /// What moving a label placed before costs, a pixel (0: nothing).
  var movePenalty = 0.0

  init(_ input: LayoutInput) {
    self.input = input
    n = min(input.sizes.count, input.tops.count)
    tops = input.tops
    bounds = input.bounds
    gap = input.gap
    margin = max(1, input.gap / 2)
    line = Rules.Line(input.trace, within: input.bounds, words: input.words)
    ground = Ground(input, line: line)
    var listed = [Bool](repeating: false, count: n)
    var order: [Int] = []
    for i in input.order where i >= 0 && i < n && !listed[i] {
      listed[i] = true
      order.append(i)
    }
    order += (0..<n).filter { !listed[$0] }
    self.order = order
    rank = [Int](repeating: 0, count: n)
    for (k, i) in order.enumerated() { rank[i] = k }
  }

  func size(_ i: Int, _ f: Int) -> CGSize { input.sizes[i][f] }

  @inline(__always)
  func extent(_ b: Box, _ arrow: Bool, _ sx: Double, _ sy: Double, _ i: Int) -> Box {
    var box = b
    if arrow {
      let (tx, ty) = (ground.tx[i], ground.ty[i])
      box = box.union(Box(x0: min(sx, tx), y0: min(sy, ty), x1: max(sx, tx), y1: max(sy, ty)))
    }
    return box.grown(ground.margin)
  }

  func extent(_ rect: CGRect, _ start: CGPoint?, _ i: Int) -> CGRect {
    extent(Box(rect), start != nil, Double(start?.x ?? 0), Double(start?.y ?? 0), i).cg
  }

  /// The spot at `b` for label `i` in form `f`, by its own rules and clear of the labels leaving; nil where it can't go.
  @inline(__always)
  func cand(_ i: Int, _ f: Int, _ b: Box) -> Cand? {
    evaluated += 1
    Profile.evaluated += 1
    guard let s = ground.spot(b, i), ground.clearOfTaken(b, s.arrow, s.sx, s.sy, i) else { return nil }
    var cost = s.cost
    // A label placed before: the further from where it was, the dearer, so one that must move moves little.
    if movePenalty > 0, i < input.previous.count, let was = input.previous[i] {
      cost += movePenalty * hypot(b.midX - Double(was.midX), b.midY - Double(was.midY))
    }
    return Cand(
      box: b, ext: extent(b, s.arrow, s.sx, s.sy, i), sx: s.sx, sy: s.sy, arrow: s.arrow, tx: ground.tx[i],
      ty: ground.ty[i], cost: cost, form: f)
  }

  func cand(_ i: Int, _ f: Int, _ rect: CGRect) -> Cand? { cand(i, f, Box(rect)) }

  /// Its place of last time in form `f` (centred where it was), if that's still a spot: the first a layout keeps.
  func kept(_ i: Int, _ f: Int) -> Cand? {
    guard i < input.previous.count, let was = input.previous[i], was != .zero else { return nil }
    let size = self.size(i, f)
    let rect = CGRect(x: was.midX - size.width / 2, y: was.midY - size.height / 2, width: size.width, height: size.height)
    guard var c = cand(i, f, rect) else { return nil }
    c.cost -= Double(Rules.Price.staying)
    return c
  }

  /// Label `i`'s spots in form `f` near its peak, cheapest first, as `PeakLabels.spots` considers them: over it
  /// (centred, shifted, higher), beside it, below it; its place of last time first and cheaper.
  func nearCands(_ i: Int, _ f: Int) -> [Cand] {
    let slot = i * 4 + f
    if let made = near[slot] { return made }
    Profile.nearLists += 1
    var out = Profile.time("near") { generate(i, f, under: .infinity) }
    out.sort { $0.cost < $1.cost }
    near[slot] = out
    return out
  }

  /// Those of label `i`'s near spots in form `f` that cost less than `limit`, cheapest first: only the rows and columns
  /// that can, by the least their arrow's length adds, are worked out.
  func nearCands(_ i: Int, _ f: Int, under limit: Double) -> [Cand] {
    if let made = near[i * 4 + f] { return Array(made.prefix { $0.cost < limit }) }
    var out = generate(i, f, under: limit).filter { $0.cost < limit }
    out.sort { $0.cost < $1.cost }
    return out
  }

  private func generate(_ i: Int, _ f: Int, under limit: Double) -> [Cand] {
    let top = tops[i]
    let (tx, ty) = (Double(top.x), Double(top.y))
    let size = self.size(i, f)
    let (width, height) = (Double(size.width), Double(size.height))
    let g = Double(gap)
    let shortest = g * 5
    let stepX = max(2, width / 8)
    let stepY = max(2, height / 8)
    let bx = ground.bounds
    var out: [Cand] = []
    out.reserveCapacity(limit == .infinity ? 1024 : 64)
    var seen = Set<Int64>(minimumCapacity: limit == .infinity ? 4096 : 256)
    @inline(__always) func key(_ x: Double, _ y: Double) -> Int64 {
      (Int64((x * 4).rounded()) << 32) ^ (Int64((y * 4).rounded()) & 0xFFFF_FFFF)
    }
    if let k = kept(i, f) {
      seen.insert(key(k.box.x0, k.box.y0))
      out.append(k)
    }
    @inline(__always) func consider(_ x: Double, _ y: Double) {
      guard seen.insert(key(x, y)).inserted, let c = cand(i, f, Box(x: x, y: y, w: width, h: height)) else { return }
      out.append(c)
    }
    var centres: [Double] = [tx]
    let reach = Int((width * 1.6 / stepX).rounded(.up))
    for k in 1...max(reach, 1) {
      centres.append(tx + Double(k) * stepX)
      centres.append(tx - Double(k) * stepX)
    }
    for edge in [bx.x0 + width / 2, bx.x1 - width / 2] where abs(edge - tx) <= width * 1.6 {
      centres.append(edge)
    }
    if width / 2 - g > 0 { centres += [tx + width / 2 - g, tx - width / 2 + g] }
    let m = ground.margin
    for (ox, oy) in zip(ground.tx, ground.ty) where !(ox == tx && oy == ty) && abs(ox - tx) < width + m {
      let middle = (ox + tx) / 2
      centres.append(ox > tx ? middle - m / 2 - width / 2 : middle + m / 2 + width / 2)
    }
    // Right above, touching: from 0 centred, 150 shifted.
    for centre in centres where abs(centre - tx) < 0.5 || Double(Rules.Price.shiftedTouching) + 2 * abs(centre - tx) < limit
      || Double(Rules.Price.shiftedArrow) < limit
    {
      consider(centre - width / 2, ty - g - height)
    }
    // Higher, with an arrow: at least 100 and half its rise centred, 200 and its rise shifted.
    var bottom = ty - shortest
    while bottom - height >= bx.y0 - 1e-6 {
      let rise = ty - bottom
      let centredLeast = Double(Rules.Price.centredHigher) + rise / 2
      if centredLeast >= limit { break }
      let shiftedLeast = Double(Rules.Price.shiftedArrow) + rise
      for centre in centres where abs(centre - tx) < 0.5 || shiftedLeast + abs(centre - tx) / 2 < limit {
        consider(centre - width / 2, bottom - height)
      }
      bottom -= stepY
    }
    // Beside: at least 300.
    if Double(Rules.Price.besideTouching) < limit {
      for side in [1.0, -1.0] {
        for o in 0...10 {
          let x = side > 0 ? tx + g + Double(o) * stepX : tx - g - width - Double(o) * stepX
          for lift in -4...4 {
            let midY = ty + Double(lift) * height / 8
            consider(x, midY - height / 2)
          }
        }
      }
    }
    // Below: at least 600 and its drop.
    var below = ty + shortest
    while below + height <= bx.y1 + 1e-6, Double(Rules.Price.below) + (below - ty) < limit {
      for centre in centres { consider(centre - width / 2, below) }
      below += stepY * 2
    }
    return out
  }

  /// Every spot right by label `i`'s peak in form `f`, no arrow, two pixels apart, cheapest first: over it (its bottom
  /// a gap to two and a half gaps above the top, the top under it) and beside it (level with the top, up to two and a
  /// half gaps across). A label away from its peak goes to the first of these that's clean.
  func touchingCands(_ i: Int, _ f: Int) -> [Cand] {
    let slot = i * 4 + f
    if let made = touching[slot] { return made }
    let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    defer { Profile.section["touching", default: 0] += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0 }
    let size = self.size(i, f)
    let (w, h) = (Double(size.width), Double(size.height))
    let (tx, ty) = (ground.tx[i], ground.ty[i])
    let g = ground.gap
    var out: [Cand] = []
    var x = tx - w + g
    while x <= tx - g {
      var bottom = ty - g
      while bottom >= ty - g * 2.5 {
        if let c = cand(i, f, Box(x: x, y: bottom - h, w: w, h: h)), !c.arrow { out.append(c) }
        bottom -= 2
      }
      x += 2
    }
    for side in [1.0, -1.0] {
      var across = g
      while across <= g * 2.5 {
        var midY = ty - h / 2 + g
        while midY <= ty + h / 2 - g {
          let x = side > 0 ? tx + across : tx - across - w
          if let c = cand(i, f, Box(x: x, y: midY - h / 2, w: w, h: h)), !c.arrow { out.append(c) }
          midY += 2
        }
        across += 2
      }
    }
    out.sort { $0.cost < $1.cost }
    touching[slot] = out
    return out
  }

  /// Label `i`'s spots in form `f` anywhere in the graph, a gap apart, cheapest first: for a label no spot near its
  /// peak takes (a long arrow beats a smaller label).
  func farCands(_ i: Int, _ f: Int) -> [Cand] {
    let key = i * 4 + f
    if let made = far[key] { return made }
    Profile.farLists += 1
    let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    defer { Profile.section["far", default: 0] += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0 }
    let size = self.size(i, f)
    let (w, h) = (Double(size.width), Double(size.height))
    let step = max(2, Double(gap)) * Field.farStep
    let bx = ground.bounds
    var out: [Cand] = []
    var y = bx.y0
    while y + h <= bx.y1 + 1e-6 {
      var x = bx.x0
      while x + w <= bx.x1 + 1e-6 {
        if let c = cand(i, f, Box(x: x, y: y, w: w, h: h)) { out.append(c) }
        x += step
      }
      y += step
    }
    out.sort { $0.cost < $1.cost }
    far[key] = out
    return out
  }

  /// Whether candidates `a` of label `i` and `b` of label `j` can both be taken (`Rules.apart`).
  @inline(__always)
  func apart(_ a: Cand, _ i: Int, _ b: Cand, _ j: Int) -> Bool { Field.apart(a, b, ground.margin) }

  @inline(__always)
  static func apart(_ a: Cand, _ b: Cand, _ margin: Double) -> Bool {
    if !a.ext.meets(b.ext) { return true }
    if a.box.grown(margin).meets(b.box) { return false }
    if b.arrow, Fast.crosses(b.sx, b.sy, b.tx, b.ty, a.box.grown(margin / 2)) { return false }
    if a.arrow {
      if Fast.crosses(a.sx, a.sy, a.tx, a.ty, b.box.grown(margin / 2)) { return false }
      if b.arrow, Fast.intersects(a.sx, a.sy, a.tx, a.ty, b.sx, b.sy, b.tx, b.ty) { return false }
    }
    return true
  }
}
