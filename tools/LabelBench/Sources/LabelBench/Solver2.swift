import CoreGraphics
import Foundation

/// M4: M3's large neighbourhood search with an exact search that sees the whole room around a crowd. Each label brings
/// to a search its spots spread over the graph (the cheapest in each cell of a grid a sixth of its width by a quarter of
/// its height, up to 96), not only its cheapest few, so a crowd whose near room is taken finds the tiers below or above
/// it; and the search keeps its live spots as bitsets (`Search`).
final class Solver2: LayoutMethod {
  let name: String
  var budget = Int(ProcessInfo.processInfo.environment["M4_BUDGET"] ?? "") ?? 5_000
  var improve = Int(ProcessInfo.processInfo.environment["M4_IMPROVE"] ?? "") ?? 2_000
  var domainSize = Int(ProcessInfo.processInfo.environment["M4_DOMAIN"] ?? "") ?? 96
  /// Searches that found nothing, by their members and forms and the labels around them: not tried again in a call.
  var failed = Set<[Int]>()
  var stats = (searches: 0, nodes: 0, out: 0, failed: 0)

  enum Engine { case exact, local }
  var useTiers = ProcessInfo.processInfo.environment["M_NO_TIERS"] == nil
  /// Crowds whose tiers were tried in a call (by their members and the labels outside them): not tried again.
  var tiersTried = Set<[Int]>()
  let engine: Engine
  var moves = Int(ProcessInfo.processInfo.environment["M5_MOVES"] ?? "") ?? 60

  init(name: String, engine: Engine = .exact) {
    self.name = name
    self.engine = engine
  }

  typealias State = Solver.State

  /// What the last layout had: its peaks' numbers, how many labels were leaving, each label's box by its number.
  var last: (numbers: Set<Int>, leaving: Int, boxes: [Int: CGRect]) = ([], 0, [:])

  func reset() { last = ([], 0, [:]) }

  func layout(_ input: LayoutInput) -> LayoutOutput {
    failed = []
    tiersTried = []
    let field = Field(input)
    var s = State(field: field)
    // Labels came or went (or began or stopped leaving): the room changed, so labels drawn smaller search again for
    // room to grow. Otherwise only a clean spot with the others where they are is looked for.
    let event = Set(input.numbers) != last.numbers || input.taken.count != last.leaving
    run(&s, event: event)
    last = (
      Set(input.numbers), input.taken.count,
      Dictionary(uniqueKeysWithValues: zip(input.numbers, (0..<field.n).map { s.placed[$0]?.rect ?? .zero }))
    )
    var gone = Set<Int>()
    let helper = Solver(.repair, name: "")
    for i in field.order where s.placed[i] == nil {
      gone.formUnion(helper.giveWay(i, &s))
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

  func run(_ s: inout State, event: Bool = true) {
    let field = s.field
    let n = field.n
    let prevForms = (0..<n).map { i in i < field.input.previousForms.count ? field.input.previousForms[i] : nil }
    // Every label whose spot of last time is still clean stays, in its form of last time, the oldest first.
    for i in field.order {
      guard let f = prevForms[i], let k = field.kept(i, f), s.fits(k, i) else { continue }
      s.placed[i] = k
    }
    var fresh = Set<Int>()
    for i in field.order where s.placed[i] == nil {
      fresh.insert(i)
      place(i, &s)
    }
    // Every label smaller grows where it can: a clean spot near its peak with the others where they are, every
    // layout; and when the room changed, or it was placed afresh, anywhere, or with its neighbourhood laid out again.
    var grew = true
    var rounds = 0
    while grew && rounds < 3 {
      grew = false
      rounds += 1
      for i in field.order {
        guard let c = s.placed[i], c.form > 0 else { continue }
        let searching = event || fresh.contains(i) || rounds > 1
        s.placed[i] = nil
        var done = false
        for f in 0..<c.form {
          let staying = s
          if let better = field.nearCands(i, f).first(where: { staying.fits($0, i) })
            ?? (searching ? field.farCands(i, f).first(where: { staying.fits($0, i) }) : nil)
          {
            s.placed[i] = better
            done = true
            break
          }
        }
        if done {
          grew = true
          continue
        }
        s.placed[i] = c
        guard searching else { continue }
        if let solved = neighbourhood(i, form: 0, &s) {
          for (j, d) in solved { s.placed[j] = d }
          grew = true
          continue
        }
        if useTiers, crowdTiers(i, &s) {
          grew = true
          continue
        }
        for f in 1..<c.form {
          if let solved = neighbourhood(i, form: f, &s) {
            for (j, d) in solved { s.placed[j] = d }
            grew = true
            break
          }
        }
      }
    }
    // Each label at a better spot with the others where they are: right by its peak where that's clean, or cheaper by
    // more than staying is worth (its kept spot carries that).
    for _ in 0..<2 {
      var moved = false
      for i in field.order {
        guard let c = s.placed[i] else { continue }
        s.placed[i] = nil
        let staying = s
        // Away from its peak: right by it where any spot there is clean, in its form or a bigger one.
        var home: Field.Cand?
        if c.arrow {
          for f in 0...c.form {
            if let t = field.touchingCands(i, f).first(where: { staying.fits($0, i) }) {
              home = t
              break
            }
          }
        }
        if let better = home ?? field.nearCands(i, c.form, under: c.cost).first(where: { staying.fits($0, i) && $0.cost < c.cost - 0.01 }) {
          s.placed[i] = better
          if better.rect != c.rect { moved = true }
        } else {
          s.placed[i] = c
        }
      }
      if !moved { break }
    }
  }

  func place(_ i: Int, _ s: inout State) {
    if let c = s.cheapest(i, 0) {
      s.placed[i] = c
      return
    }
    if let solved = neighbourhood(i, form: 0, &s) {
      for (j, d) in solved { s.placed[j] = d }
      return
    }
    if useTiers, crowdTiers(i, &s) { return }
    for f in 1..<4 {
      if let c = s.cheapest(i, f) {
        s.placed[i] = c
        return
      }
      if let solved = neighbourhood(i, form: f, &s) {
        for (j, d) in solved { s.placed[j] = d }
        return
      }
    }
    // None even at its smallest with its neighbourhood laid out again: the labels around it take smaller forms to make
    // room, the fewest and the newest first (`makeRoom`).
    _ = makeRoom(i, &s)
  }

  /// Label `i`'s crowd (peaks closer than their labels' widths, one to the next) whole, in tiers above and below their
  /// peaks (`Tiers`), the labels outside it where they are: taken where it leaves fewer labels smaller than now.
  func crowdTiers(_ i: Int, _ s: inout State) -> Bool {
    let field = s.field
    let g = field.ground
    var members: [Int] = [i]
    var grown = true
    while grown {
      grown = false
      for j in 0..<field.n where !members.contains(j) {
        let wj = Double(field.size(j, 0).width)
        if members.contains(where: { abs(g.tx[$0] - g.tx[j]) < Double(field.size($0, 0).width) + wj }) {
          members.append(j)
          grown = true
        }
      }
    }
    members.sort { field.rank[$0] < field.rank[$1] }
    var key = members + [-1]
    for j in 0..<field.n where !members.contains(j) {
      if let c = s.placed[j] { key += [j, Int(c.box.x0 * 4), Int(c.box.y0 * 4), c.form] }
    }
    guard tiersTried.insert(key).inserted else { return false }
    // How much smaller the crowd is now (one not placed counts as past its smallest).
    let now = members.reduce(0) { $0 + (s.placed[$1]?.form ?? 4) }
    guard now > 0 else { return false }
    var saved: [Int: Field.Cand] = [:]
    for m in members {
      if let c = s.placed[m] { saved[m] = c }
      s.placed[m] = nil
    }
    let staying = s
    var tiers = Tiers(field: field, fits: { staying.fits($0, $1) })
    let found = tiers.run(members, forms: members.map { _ in 0 })
    Profile.evaluated += 0
    guard let found else {
      for (m, c) in saved { s.placed[m] = c }
      return false
    }
    for (k, m) in members.enumerated() { s.placed[m] = found[k] }
    return true
  }

  /// Label `i` at its smallest with the labels around it laid out again, a ring at a time, each in its form or a
  /// smaller one: the arrangement with the fewest forms smaller (the newer labels' first), then the cheapest.
  func makeRoom(_ i: Int, _ s: inout State) -> Bool {
    let field = s.field
    var members: [Int] = [i]
    var lastSize = 0
    while members.count > lastSize {
      lastSize = members.count
      var reach: [Box] = []
      for m in members { reach += field.nearCands(m, 3).prefix(48).map(\.ext) }
      let ring = field.order.filter { j in
        guard !members.contains(j), let c = s.placed[j] else { return false }
        return reach.contains { $0.meets(c.ext) }
      }
      if ring.isEmpty { break }
      members += ring
      // Each member's form now (the label placing: its smallest), and the domains, smaller forms priced up.
      let base = members.map { $0 == i ? 3 : s.placed[$0]!.form }
      var saved: [Int: Field.Cand] = [:]
      for m in members {
        if let c = s.placed[m] { saved[m] = c }
        s.placed[m] = nil
      }
      var domains: [[Field.Cand]] = []
      var penalties: [[Double]] = []
      var empty = false
      for (k, m) in members.enumerated() {
        let forms = Array(base[k]...3)
        var d: [(Field.Cand, Double)] = []
        for f in forms {
          let penalty = Double(f - base[k]) * 100_000 * (1 + 0.01 * Double(field.n - field.rank[m]))
          for c in domain(m, f, s).prefix(128 / forms.count) {
            var priced = c
            priced.cost += penalty
            d.append((priced, penalty))
          }
        }
        d.sort { $0.0.cost < $1.0.cost }
        if d.isEmpty { empty = true }
        domains.append(d.map(\.0))
        penalties.append(d.map(\.1))
      }
      for (m, c) in saved { s.placed[m] = c }
      if empty { continue }
      var search = Search(field: field, members: members, domains: domains, budget: budget)
      search.improve = improve
      let found = search.run()
      Profile.searches += 1
      Profile.nodes += search.nodes
      guard let found else { continue }
      for (k, m) in members.enumerated() {
        var c = domains[k][found.chosen[k]]
        c.cost -= penalties[k][found.chosen[k]]
        s.placed[m] = c
      }
      return true
    }
    return false
  }

  /// Label `i`'s spots for a search: spread over the room (the cheapest in each cell), clean with the labels not in the
  /// search, cheapest first, its place of last time among them.
  func domain(_ i: Int, _ f: Int, _ s: State, including now: Field.Cand? = nil) -> [Field.Cand] {
    let field = s.field
    let size = field.size(i, f)
    let cw = max(4, size.width / 6)
    let ch = max(4, size.height / 4)
    var cells: [Int64: Field.Cand] = [:]
    func add(_ c: Field.Cand) {
      guard s.fits(c, i) else { return }
      let key =
        (Int64(((c.rect.minX - field.bounds.minX) / cw).rounded(.down)) << 32)
        | Int64(((c.rect.minY - field.bounds.minY) / ch).rounded(.down) + 1_000_000)
      if let had = cells[key], had.cost <= c.cost { return }
      cells[key] = c
    }
    if let k = field.kept(i, f) { add(k) }
    for c in field.nearCands(i, f) { add(c) }
    if cells.count < domainSize / 2 {
      for c in field.farCands(i, f) { add(c) }
    }
    var out = Array(cells.values)
    out.sort { $0.cost < $1.cost }
    if out.count > domainSize { out.removeLast(out.count - domainSize) }
    if let now, now.form == f, s.fits(now, i), !out.contains(where: { $0.box == now.box }) {
      if out.count >= domainSize { out.removeLast() }
      let at = out.firstIndex { $0.cost > now.cost } ?? out.count
      out.insert(now, at: at)
    }
    return out
  }

  /// Label `i` in form `f` with the labels around it laid out again, a ring at a time (the placed labels whose spots
  /// meet the spots the members could take), up to all of them.
  func neighbourhood(_ i: Int, form f: Int, _ s: inout State) -> [(Int, Field.Cand)]? {
    let field = s.field
    var members: [Int] = [i]
    var forms: [Int: Int] = [i: f]
    var lastSize = 0
    while members.count > lastSize {
      lastSize = members.count
      var reach: [Box] = []
      for m in members {
        reach += field.nearCands(m, forms[m]!).prefix(48).map(\.ext)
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

  func search(_ members: [Int], forms: [Int: Int], _ s: inout State) -> [(Int, Field.Cand)]? {
    // The same search with the same labels around it fails again.
    var key = members.flatMap { [$0, forms[$0]!] } + [-1]
    for j in 0..<s.field.n where !members.contains(j) {
      if let c = s.placed[j] { key += [j, Int(c.rect.minX * 4), Int(c.rect.minY * 4), c.form] }
    }
    if failed.contains(key) { return nil }
    stats.searches += 1
    var saved: [Int: Field.Cand] = [:]
    for m in members {
      if let c = s.placed[m] { saved[m] = c }
      s.placed[m] = nil
    }
    defer { for (m, c) in saved { s.placed[m] = c } }
    var domains: [[Field.Cand]] = []
    for m in members {
      let d = domain(m, forms[m]!, s, including: saved[m])
      if d.isEmpty {
        stats.failed += 1
        failed.insert(key)
        return nil
      }
      domains.append(d)
    }
    if engine == .local {
      let start = members.indices.map { k -> Int in
        guard let now = saved[members[k]] else { return -1 }
        return domains[k].firstIndex { $0.box == now.box } ?? -1
      }
      var local = MinConflicts(field: s.field, members: members, domains: domains, moves: moves * members.count)
      let found = local.run(start: start)
      Profile.searches += 1
      Profile.nodes += local.made
      guard var at = found else {
        stats.failed += 1
        failed.insert(key)
        return nil
      }
      // Then each member at its cheapest spot clean with the others, while any gets cheaper.
      let margin = s.field.ground.margin
      for _ in 0..<4 {
        var better = false
        for v in members.indices {
          for a in 0..<at[v] where domains[v][a].cost < domains[v][at[v]].cost {
            let c = domains[v][a]
            if members.indices.allSatisfy({ $0 == v || Field.apart(c, domains[$0][at[$0]], margin) }) {
              at[v] = a
              better = true
              break
            }
          }
        }
        if !better { break }
      }
      return members.indices.map { (members[$0], domains[$0][at[$0]]) }
    }
    var search = Search(field: s.field, members: members, domains: domains, budget: budget)
    search.improve = improve
    let found = search.run()
    stats.nodes += search.nodes
    Profile.searches += 1
    Profile.nodes += search.nodes
    if search.nodes >= budget {
      stats.out += 1
      Profile.outOfBudget += 1
    }
    guard let found else {
      stats.failed += 1
      failed.insert(key)
      return nil
    }
    return members.indices.map { (members[$0], domains[$0][found.chosen[$0]]) }
  }
}
