import CoreGraphics
import Foundation

/// The competing layouts. Each works on a `Field` (the call's spots, made once and only as needed).
///
/// - M1, greedy (the particle and occupancy placers of cartography): the oldest label first, each at its cheapest spot
///   clean with those placed, whole if any form fits, its place of last time first.
/// - M3, exact repair (operations research's large neighbourhood search, with branch and bound): labels whose spots are
///   still clean stay; each label that needs a spot takes its cheapest clean one, and where none is clean whole, the
///   labels around it are freed, a ring at a time, and placed again together by an exact search, so a label is smaller
///   only where no arrangement of its neighbourhood has it whole. Then every smaller label tries to grow the same way,
///   and every label away from its peak goes right by it where that's clean.
final class Solver: LayoutMethod {
  enum Kind { case greedy, repair }
  let kind: Kind
  let name: String
  /// Assignments a search may try before it stops: a count, never a time, so a layout is the same on any Mac.
  var budget = 20_000
  /// Spots a label brings to a search.
  var width = 40
  var rings = 3
  var stats = (searches: 0, nodes: 0, out: 0)

  init(_ kind: Kind, name: String) {
    self.kind = kind
    self.name = name
  }

  func layout(_ input: LayoutInput) -> LayoutOutput {
    let field = Field(input)
    var s = State(field: field)
    switch kind {
    case .greedy: greedy(&s)
    case .repair: repair(&s)
    }
    var gone = Set<Int>()
    // A label with no spot even at its smallest only because of labels leaving: those give way (`Taken.covers` rule).
    for i in field.order where s.placed[i] == nil {
      gone.formUnion(giveWay(i, &s))
    }
    let placed = (0..<field.n).map { i -> Placed in
      if let c = s.placed[i] { return Placed(rect: c.rect, start: c.start, form: c.form) }
      let size = field.size(i, 3)
      let top = field.tops[i]
      let rect = Rules.Line.inside(
        CGRect(x: top.x - size.width / 2, y: top.y - field.gap - size.height, width: size.width, height: size.height),
        field.bounds)
      return Placed(rect: rect, start: nil, form: 3)
    }
    return LayoutOutput(placed: placed, gone: gone)
  }

  struct State {
    let field: Field
    var placed: [Field.Cand?]
    init(field: Field) {
      self.field = field
      placed = Array(repeating: nil, count: field.n)
    }

    func fits(_ c: Field.Cand, _ i: Int) -> Bool {
      Profile.fitsCalls += 1
      for j in 0..<field.n where j != i {
        guard let o = placed[j] else { continue }
        if !field.apart(c, i, o, j) { return false }
      }
      return true
    }

    /// The cheapest spot for `i` in form `f` clean with those placed: near its peak, else anywhere.
    func cheapest(_ i: Int, _ f: Int) -> Field.Cand? {
      if let c = field.nearCands(i, f).first(where: { fits($0, i) }) { return c }
      return field.farCands(i, f).first(where: { fits($0, i) })
    }
  }

  // MARK: M1

  func greedy(_ s: inout State) {
    let field = s.field
    for i in field.order {
      for f in 0..<4 {
        if let c = s.cheapest(i, f) {
          s.placed[i] = c
          break
        }
      }
    }
  }

  // MARK: M3

  func repair(_ s: inout State) {
    let field = s.field
    let n = field.n
    let prevForms = (0..<n).map { i in i < field.input.previousForms.count ? field.input.previousForms[i] : nil }
    // Labels whole last time whose spot is still clean stay, the oldest first.
    for i in field.order where prevForms[i] == 0 {
      if let k = field.kept(i, 0), s.fits(k, i) { s.placed[i] = k }
    }
    // The rest, the oldest first: their cheapest clean spot whole, else whole with their neighbourhood laid out again,
    // else a form smaller (the newest gives way), and so on.
    for i in field.order where s.placed[i] == nil {
      place(i, &s)
    }
    // Every label smaller tries to grow, the oldest first, while any grows.
    var grew = true
    var rounds = 0
    while grew && rounds < 3 {
      grew = false
      rounds += 1
      for i in field.order {
        guard let c = s.placed[i], c.form > 0 else { continue }
        for f in 0..<c.form {
          s.placed[i] = nil
          if let better = s.cheapest(i, f) {
            s.placed[i] = better
            grew = true
            break
          }
          s.placed[i] = c
          if let solved = neighbourhood(i, form: f, &s) {
            apply(solved, &s)
            grew = true
            break
          }
        }
      }
    }
    // Every label at its best spot with the others where they are: right by its peak where that's clean, or cheaper by
    // more than staying is worth (a kept spot carries that already).
    for _ in 0..<2 {
      var moved = false
      for i in field.order {
        guard let c = s.placed[i] else { continue }
        s.placed[i] = nil
        if let better = field.nearCands(i, c.form).first(where: { s.fits($0, i) }),
          better.cost < c.cost - 0.01 || (c.start != nil && better.start == nil)
        {
          s.placed[i] = better
          if better.rect != c.rect { moved = true }
        } else {
          s.placed[i] = c
        }
      }
      if !moved { break }
    }
  }

  /// Label `i` placed: whole at its cheapest clean spot, else whole with its neighbourhood laid out again, else the
  /// same a form smaller.
  func place(_ i: Int, _ s: inout State) {
    for f in 0..<4 {
      if let c = s.cheapest(i, f) {
        s.placed[i] = c
        return
      }
      if let solved = neighbourhood(i, form: f, &s) {
        apply(solved, &s)
        return
      }
    }
  }

  func apply(_ solved: [(Int, Field.Cand)], _ s: inout State) {
    for (j, c) in solved { s.placed[j] = c }
  }

  /// Label `i` in form `f` with the labels around it laid out again, a ring at a time: each ring the placed labels
  /// whose spots meet the spots this one (or the ring before) could take. The arrangement found, cheapest within the
  /// budget, or nil.
  func neighbourhood(_ i: Int, form f: Int, _ s: inout State) -> [(Int, Field.Cand)]? {
    let field = s.field
    var members: [Int] = [i]
    var forms: [Int: Int] = [i: f]
    for _ in 0..<rings {
      // Labels placed whose spots meet the spots the members could take.
      var reach: [Box] = []
      for m in members {
        reach += field.nearCands(m, forms[m]!).prefix(width).map(\.ext)
      }
      let ring = field.order.filter { j in
        guard !members.contains(j), let c = s.placed[j] else { return false }
        return reach.contains { $0.meets(c.ext) }
      }
      if ring.isEmpty { break }
      for j in ring {
        members.append(j)
        forms[j] = s.placed[j]!.form
      }
      if let found = search(members, forms: forms, &s) { return found }
    }
    return nil
  }

  /// The cheapest arrangement of `members` (each in its form), the labels not among them where they are: branch and
  /// bound, the label with the fewest spots left first, each spot taken removing those it rules out from the others.
  func search(_ members: [Int], forms: [Int: Int], _ s: inout State) -> [(Int, Field.Cand)]? {
    let field = s.field
    stats.searches += 1
    var saved: [Int: Field.Cand] = [:]
    for m in members {
      if let c = s.placed[m] { saved[m] = c }
      s.placed[m] = nil
    }
    defer { for (m, c) in saved { s.placed[m] = c } }
    // Each member's spots clean with the labels staying.
    let staying = s
    var domains: [[Field.Cand]] = []
    for m in members {
      var d = Array(field.nearCands(m, forms[m]!).lazy.filter { staying.fits($0, m) }.prefix(width))
      if d.count < width / 2 {
        d += field.farCands(m, forms[m]!).lazy.filter { staying.fits($0, m) }.prefix(width / 2)
      }
      if d.isEmpty { return nil }
      domains.append(d)
    }
    let k = members.count
    var best: (cost: CGFloat, chosen: [Int])?
    var chosen = [Int](repeating: -1, count: k)
    var nodes = 0
    // Live candidates of each member, as indices into its domain.
    func dfs(_ live: [[Int]], _ cost: CGFloat, _ left: Int) {
      if left == 0 {
        if cost < best?.cost ?? .infinity { best = (cost, chosen) }
        return
      }
      if nodes >= budget { return }
      // The member with the fewest spots left (the oldest of equal ones).
      var v = -1
      for u in 0..<k where chosen[u] < 0 {
        if v < 0 || live[u].count < live[v].count
          || (live[u].count == live[v].count && field.rank[members[u]] < field.rank[members[v]])
        {
          v = u
        }
      }
      var floor = cost
      for u in 0..<k where chosen[u] < 0 && u != v { floor += domains[u][live[u][0]].cost }
      for a in live[v] {
        let c = domains[v][a]
        if floor + c.cost >= best?.cost ?? .infinity { break }
        nodes += 1
        if nodes >= budget { break }
        var next = live
        var dead = false
        for u in 0..<k where chosen[u] < 0 && u != v {
          next[u] = live[u].filter { field.apart(c, members[v], domains[u][$0], members[u]) }
          if next[u].isEmpty {
            dead = true
            break
          }
        }
        if dead { continue }
        chosen[v] = a
        dfs(next, cost + c.cost, left - 1)
        chosen[v] = -1
      }
    }
    dfs(domains.map { Array(0..<$0.count) }, 0, k)
    stats.nodes += nodes
    if nodes >= budget { stats.out += 1 }
    guard let best else { return nil }
    return (0..<k).map { (members[$0], domains[$0][best.chosen[$0]]) }
  }

  /// Labels leaving in the way of label `i`'s smallest spot (none clean even so): they go at once, and it takes it.
  func giveWay(_ i: Int, _ s: inout State) -> Set<Int> {
    let field = s.field
    let size = field.size(i, 3)
    let top = field.tops[i]
    let line = field.line
    var best: Rules.Spot?
    // Its near spots by its own rules, clear of the labels placed, leaving ones aside.
    let step = max(2, field.gap)
    var y = field.bounds.minY
    while y + size.height <= field.bounds.maxY + 1e-6 {
      var x = field.bounds.minX
      while x + size.width <= field.bounds.maxX + 1e-6 {
        let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
        if let sp = Rules.spot(rect, for: i, tops: field.tops, within: field.bounds, gap: field.gap, line: line, others: field.input.others),
          sp.cost < best?.cost ?? .infinity
        {
          if let c = Self.cand(field, i, sp), s.fits(c, i) { best = sp }
        }
        x += step
      }
      y += step
    }
    _ = top
    guard let best else { return [] }
    let blocking = Set(
      field.input.taken.indices.filter {
        !field.input.taken[$0].clear(of: best.rect, start: best.start, top: field.tops[i], margin: field.margin)
      })
    s.placed[i] = Self.cand(field, i, best)
    return blocking
  }

  /// A spot by the rules alone (leaving labels aside) as a candidate in the smallest form.
  static func cand(_ field: Field, _ i: Int, _ sp: Rules.Spot) -> Field.Cand? {
    let b = Box(sp.rect)
    let (sx, sy) = (Double(sp.start?.x ?? 0), Double(sp.start?.y ?? 0))
    return Field.Cand(
      box: b, ext: field.extent(b, sp.start != nil, sx, sy, i), sx: sx, sy: sy, arrow: sp.start != nil,
      tx: field.ground.tx[i], ty: field.ground.ty[i], cost: Double(sp.cost), form: 3)
  }
}

extension Rules.Line {
  static func inside(_ rect: CGRect, _ bounds: CGRect) -> CGRect {
    var rect = rect
    rect.origin.x = min(max(rect.minX, bounds.minX), max(bounds.maxX - rect.width, bounds.minX))
    rect.origin.y = min(max(rect.minY, bounds.minY), max(bounds.maxY - rect.height, bounds.minY))
    return rect
  }
}
