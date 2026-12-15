import Foundation

/// A crowd's labels in tiers above and below its peaks, found by dynamic programming over the peaks from left to right,
/// as boundary labeling places labels with leaders that may not cross (Bekos, Niedermann, Nöllenburg's survey;
/// Fink and Suri): labels in a tier keep their peaks' order, so the state after each label is only, for each tier on
/// each side, the leftmost x the next label there may start at, its frontier, pushed right by the labels in that tier
/// and by the arrows from deeper tiers that pass through it, which no later label may cover. The states are kept
/// best-first, a state whose every frontier is no further right than another's and whose cost is no higher dominating
/// it, so no beam width decides the arrangement where a few states hold every distinct way. Any number of tiers that
/// fits the graph: the farther tier with an arrow beats a smaller label.
struct Tiers {
  let field: Field
  /// Labels not in the crowd, where they stay.
  let fits: (Field.Cand, Int) -> Bool
  var kept = Int(ProcessInfo.processInfo.environment["M_TIERS_KEPT"] ?? "") ?? 48
  var starts = Int(ProcessInfo.processInfo.environment["M_TIERS_STARTS"] ?? "") ?? 6
  /// Each spot tried, by label, form and place: a state's extension tries the same spots as its neighbours'.
  var made: [Int64: Field.Cand?] = [:]
  nonisolated(unsafe) static var debug = false
  var evaluated = 0

  struct Partial {
    var spots: [Field.Cand] = []
    var frontier: [Double]
    var cost: Double = 0
  }

  /// The crowd `members` (each in form `forms[k]`) in tiers: each label's spot, by member; nil where no arrangement
  /// with every label clean was found.
  mutating func run(_ members: [Int], forms: [Int]) -> [Field.Cand]? {
    let g = field.ground
    let k = members.count
    guard k > 0 else { return nil }
    let across = (0..<k).sorted { (g.tx[members[$0]], members[$0]) < (g.tx[members[$1]], members[$1]) }
    let h = members.indices.map { Double(field.size(members[$0], forms[$0]).height) }.max() ?? 0
    let spacing = g.margin + 1
    let step = h + spacing
    let highest = members.map { g.ty[$0] }.min() ?? 0
    let lowest = members.map { g.ty[$0] }.max() ?? 0
    var best: (cost: Double, spots: [Field.Cand])?
    // Where the nearest tier starts: right by the peaks, a quarter of a label further each try, below and above.
    var found = 0
    for start in 0..<starts {
      let below0 = lowest + g.gap * 5 + Double(start) * h / 4
      let above0 = highest - g.gap * 5 - h - Double(start) * h / 4
      var ys: [(y: Double, below: Bool, tier: Int)] = []
      var t = 0
      while below0 + Double(t) * step + h <= g.bounds.y1 + 1e-6 {
        ys.append((below0 + Double(t) * step, true, t))
        t += 1
      }
      t = 0
      while above0 - Double(t) * step >= g.bounds.y0 - 1e-6 {
        ys.append((above0 - Double(t) * step, false, t))
        t += 1
      }
      guard !ys.isEmpty else { continue }
      if let result = search(members, forms: forms, across: across, tiers: ys, h: h, spacing: spacing),
        result.cost < best?.cost ?? .infinity
      {
        best = result
      }
      if best != nil {
        found += 1
        if found >= 2 { break }
      }
    }
    return best?.spots
  }

  private mutating func search(
    _ members: [Int], forms: [Int], across: [Int], tiers: [(y: Double, below: Bool, tier: Int)], h: Double,
    spacing: Double
  ) -> (cost: Double, spots: [Field.Cand])? {
    let g = field.ground
    let k = members.count
    var beam = [Partial(spots: [], frontier: Array(repeating: -.infinity, count: tiers.count))]
    var order: [Int] = []
    for v in across {
      let i = members[v]
      let size = field.size(i, forms[v])
      let (w, hh) = (Double(size.width), Double(size.height))
      let ideal = min(max(g.tx[i] - w / 2, g.bounds.x0), g.bounds.x1 - w)
      var next: [Partial] = []
      for partial in beam {
        for (t, tier) in tiers.enumerated() {
          // A tier as far as the label's own peak allows: below it, its top under the peak; above it, its bottom over.
          let y = tier.below ? tier.y : tier.y + h - hh
          if tier.below ? y < g.ty[i] + g.gap * 5 - 1e-6 : y + hh > g.ty[i] - g.gap * 5 + 1e-6 { continue }
          let first = partial.frontier[t]
          var xs: [Double] = [max(ideal, first)]
          for d in 1...6 {
            let x = ideal + Double(d) * w / 4
            if x > first { xs.append(x) }
            let left = ideal - Double(d) * w / 4
            if left >= first { xs.append(left) }
          }
          for x in xs where x >= g.bounds.x0 - 1e-6 && x + w <= g.bounds.x1 + 1e-6 {
            let key = (Int64(i) << 48) ^ (Int64(forms[v]) << 44) ^ (Int64((x * 4).rounded()) << 22) ^ Int64((y * 4).rounded())
            let spot: Field.Cand?
            if let known = made[key] {
              spot = known
            } else {
              evaluated += 1
              let c = field.cand(i, forms[v], Box(x: x, y: y, w: w, h: hh))
              spot = c.flatMap { fits($0, i) ? $0 : nil }
              made[key] = .some(spot)
            }
            guard let c = spot else { continue }
            guard partial.spots.allSatisfy({ Field.apart(c, $0, g.margin) }) else { continue }
            var grown = partial
            grown.spots.append(c)
            grown.cost += c.cost
            grown.frontier[t] = c.box.x1 + spacing
            // Its arrow through the tiers nearer its peak, on its side: no later label there may cover it.
            if c.arrow {
              for (s, other) in tiers.enumerated() where s != t && other.below == tier.below && other.tier < tier.tier {
                let (y0, y1) = (other.y, other.y + h)
                let (ay, by) = (c.sy, c.ty)
                let lo = max(min(ay, by), y0)
                let hi = min(max(ay, by), y1)
                guard lo <= hi, abs(by - ay) > 1e-9 else { continue }
                let xa = c.sx + (c.tx - c.sx) * (lo - ay) / (by - ay)
                let xb = c.sx + (c.tx - c.sx) * (hi - ay) / (by - ay)
                grown.frontier[s] = max(grown.frontier[s], max(xa, xb) + g.margin / 2 + 1)
              }
            }
            next.append(grown)
          }
        }
      }
      if next.isEmpty {
        if Tiers.debug { print("tiers: no state for label \(i) (\(order.count) of \(k) placed), beam \(beam.count), tiers \(tiers.count)") }
        return nil
      }
      // Best first; a state no better than one with every frontier no further right goes.
      next.sort { $0.cost < $1.cost }
      var keep: [Partial] = []
      for p in next {
        if keep.contains(where: { q in zip(q.frontier, p.frontier).allSatisfy { $0 <= $1 + 1e-9 } }) { continue }
        keep.append(p)
        if keep.count >= kept { break }
      }
      beam = keep
      order.append(v)
    }
    guard let done = beam.first, done.spots.count == k else { return nil }
    var spots = [Field.Cand](repeating: done.spots[0], count: k)
    for (n, v) in order.enumerated() { spots[v] = done.spots[n] }
    return (done.cost, spots)
  }
}
