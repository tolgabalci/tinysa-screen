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
  var global = false
  var useTiers = ProcessInfo.processInfo.environment["M_NO_TIERS"] == nil
  var cellsX = Int(ProcessInfo.processInfo.environment["M_CELLX"] ?? "") ?? 6
  var cellsY = Int(ProcessInfo.processInfo.environment["M_CELLY"] ?? "") ?? 4
  /// Whole-graph spots only for the label a search is for (and members with few near ones).
  var farOnlyFocus = false
  /// Labels further than 2 heights come to the nearest clean spot within 2 heights (`nearWhereFree`).
  var bringsNear = false
  var nearZoned = false
  var nearAlways = ProcessInfo.processInfo.environment["M9_NEAR_ALWAYS"] != nil
  /// Whether labels came, went or began leaving since the last layout (`layout`).
  var roomChanged = true
  /// Each label's extent at the last layout, and those left far from their peaks then, by number.
  var lastExtents: [Int: Box] = [:]
  var lastFar: [Int: Box] = [:]
  var lastTops: [Int: CGPoint] = [:]
  var lastTaken: [CGRect] = []
  var lastOthers: [CGPoint] = []
  var lastWords: [CGRect] = []
  var lastAllTops: [CGPoint] = []
  /// A run of neighbours whole side by side in one row, however far, before a label is drawn smaller (`row`).
  var useRows = false
  var rowAtMost = 12
  var movePenalty = 0.0
  var moveGain = Double(ProcessInfo.processInfo.environment["M_GAIN"] ?? "") ?? 80
  /// Labels kept at their spot of last time this call.
  var keptNow = Set<Int>()
  var aboveShare = Int(ProcessInfo.processInfo.environment["M_ABOVE"] ?? "") ?? 40
  var besideShare = Int(ProcessInfo.processInfo.environment["M_BESIDE"] ?? "") ?? 16
  var belowShare = Int(ProcessInfo.processInfo.environment["M_BELOW"] ?? "") ?? 40
  var farShare = Int(ProcessInfo.processInfo.environment["M_FAR"] ?? "") ?? 24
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

  func reset() {
    last = ([], 0, [:])
    lastExtents = [:]
    lastFar = [:]
  }

  func layout(_ input: LayoutInput) -> LayoutOutput {
    failed = []
    tiersTried = []
    let field = Field(input)
    field.movePenalty = movePenalty
    var s = State(field: field)
    // Labels came or went (or began or stopped leaving): the room changed, so labels drawn smaller search again for
    // room to grow. Otherwise only a clean spot with the others where they are is looked for.
    let event = Set(input.numbers) != last.numbers || input.taken.count != last.leaving
    roomChanged = event
    if global { runGlobal(&s, event: event) } else { run(&s, event: event) }
    lastExtents = [:]
    lastFar = [:]
    lastTops = Dictionary(zip(input.numbers, input.tops), uniquingKeysWith: { a, _ in a })
    lastTaken = input.taken.map(\.rect)
    lastOthers = input.others
    lastWords = input.words
    lastAllTops = input.tops
    for (k, number) in input.numbers.enumerated() where k < field.n {
      guard let c = s.placed[k] else { continue }
      lastExtents[number] = c.ext
      let (tx, ty) = (field.ground.tx[k], field.ground.ty[k])
      if hypot(max(c.box.x0 - tx, 0, tx - c.box.x1), max(c.box.y0 - ty, 0, ty - c.box.y1)) > 2 * c.box.h { lastFar[number] = c.box }
    }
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

  /// M6: the labels that need a spot (and those around them) laid out together by min-conflicts, whole first; while
  /// some are still in each other's way when the moves run out, the newest of those takes its next form and the
  /// search goes on from there. Then growth and the better spots, as M4.
  func runGlobal(_ s: inout State, event: Bool) {
    let field = s.field
    let n = field.n
    let prevForms = (0..<n).map { i in i < field.input.previousForms.count ? field.input.previousForms[i] : nil }
    keptNow = []
    for i in field.order {
      guard let f = prevForms[i], let k = field.kept(i, f), s.fits(k, i) else { continue }
      s.placed[i] = k
      keptNow.insert(i)
    }
    let needy = field.order.filter { s.placed[$0] == nil }
    var fresh = Set(needy)
    if !needy.isEmpty {
      // The needy and the labels around them, a ring at a time, twice.
      var members = needy
      for _ in 0..<2 {
        var reach: [Box] = []
        for m in members { reach += field.nearCands(m, s.placed[m]?.form ?? 0).prefix(48).map(\.ext) }
        let ring = field.order.filter { j in
          guard !members.contains(j), let c = s.placed[j] else { return false }
          return reach.contains { $0.meets(c.ext) }
        }
        if ring.isEmpty { break }
        members += ring
      }
      var forms = members.map { s.placed[$0]?.form ?? 0 }
      var now: [Field.Cand?] = members.map { s.placed[$0] }
      for m in members { s.placed[m] = nil }
      let staying = s
      var rounds = 0
      while true {
        rounds += 1
        let domains = members.indices.map { k in domain(members[k], forms[k], staying, including: now[k]) }
        if let empty = domains.firstIndex(where: { $0.isEmpty }) {
          // No spot at all in this form with the labels outside: a form smaller, or out of the search.
          if forms[empty] < 3 {
            forms[empty] += 1
            now[empty] = nil
            continue
          }
          members.remove(at: empty)
          forms.remove(at: empty)
          now.remove(at: empty)
          if members.isEmpty { break }
          continue
        }
        let start = members.indices.map { k in now[k].flatMap { c in domains[k].firstIndex { $0.box == c.box } } ?? -1 }
        var local = MinConflicts(field: field, members: members, domains: domains, moves: moves * members.count)
        let found = local.run(start: start)
        Profile.searches += 1
        Profile.nodes += local.made
        if let at = found {
          for (k, m) in members.enumerated() { s.placed[m] = domains[k][at[k]] }
          break
        }
        // The newest of those still in another's way takes its next form; the rest start where they ended.
        let (at, count) = local.last
        for k in members.indices { now[k] = domains[k][at[k]] }
        let shrinking = members.indices.filter { count[$0] > 0 && forms[$0] < 3 }
          .max { field.rank[members[$0]] < field.rank[members[$1]] }
        guard let k = shrinking else {
          // All in a conflict at their smallest: place what's clean, the rest by making room.
          for (k, m) in members.enumerated() where count[k] == 0 { s.placed[m] = now[k] }
          break
        }
        forms[k] += 1
        now[k] = nil
        fresh.insert(members[k])
      }
      for i in field.order where s.placed[i] == nil { _ = makeRoom(i, &s) }
    }
    grow(&s, event: event, fresh: fresh)
    improveSpots(&s)
  }

  func run(_ s: inout State, event: Bool = true) {
    let field = s.field
    let n = field.n
    let prevForms = (0..<n).map { i in i < field.input.previousForms.count ? field.input.previousForms[i] : nil }
    // Every label whose spot of last time is still clean stays, in its form of last time, the oldest first.
    keptNow = []
    for i in field.order {
      guard let f = prevForms[i], let k = field.kept(i, f), s.fits(k, i) else { continue }
      s.placed[i] = k
      keptNow.insert(i)
    }
    var fresh = Set<Int>()
    for i in field.order where s.placed[i] == nil {
      fresh.insert(i)
      place(i, &s)
    }
    Profile.time("grow") { grow(&s, event: event, fresh: fresh) }
    Profile.time("improve") { improveSpots(&s) }
  }

  func grow(_ s: inout State, event: Bool, fresh: Set<Int>) {
    let field = s.field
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
        if useRows, row(around: i, &s) {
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
  }

  func improveSpots(_ s: inout State) {
    let field = s.field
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
        // Another spot only if better by more than `moveGain` too (a label placed afresh this call needs none): small
        // gains, taken and given back as the room changes, made labels go out and back.
        let gain = keptNow.contains(i) ? moveGain : 0
        if let better = home ?? field.nearCands(i, c.form, under: c.cost - gain).first(where: { staying.fits($0, i) && $0.cost < c.cost - gain - 0.01 }) {
          s.placed[i] = better
          if better.rect != c.rect { moved = true }
        } else {
          s.placed[i] = c
        }
      }
      if !moved { break }
    }
    if bringsNear { nearWhereFree(&s) }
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
    if useRows, row(around: i, &s) { return }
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
    let found = Profile.time("tiers") { tiers.run(members, forms: members.map { _ in 0 }) }
    Profile.tiersCalls += 1
    Profile.tiersMembers += members.count
    if found != nil { Profile.tiersFound += 1 }
    Profile.evaluated += 0
    guard let found else {
      for (m, c) in saved { s.placed[m] = c }
      return false
    }
    for (k, m) in members.enumerated() { s.placed[m] = found[k] }
    return true
  }

  /// Label `i` whole in a row with its nearest neighbours across, whole too, side by side in the order of their peaks
  /// (so no arrows cross) and centred on them, at the nearest height clean of the labels outside the run: above the
  /// run's highest peak, else below its lowest, however far. Runs of 2 up to `rowAtMost`, the shortest first, centred
  /// on the label first. The last resort before a label is drawn smaller.
  func row(around i: Int, _ s: inout State) -> Bool {
    let field = s.field
    let g = field.ground
    let across = (0..<field.n).sorted { (g.tx[$0], $0) < (g.tx[$1], $1) }
    guard let at = across.firstIndex(of: i) else { return false }
    let spacing = g.margin + 1
    for length in 2...min(rowAtMost, across.count) {
      var firsts = Array(max(0, at - length + 1)...at).filter { $0 + length <= across.count }
      firsts.sort { abs(($0 + length / 2) - at) < abs(($1 + length / 2) - at) }
      for first in firsts {
        let members = Array(across[first..<(first + length)])
        let sizes = members.map { field.size($0, 0) }
        let width = sizes.reduce(0) { $0 + Double($1.width) } + Double(length - 1) * spacing
        guard width <= g.bounds.w, let h = sizes.map({ Double($0.height) }).max() else { continue }
        let middle = members.reduce(0) { $0 + g.tx[$1] } / Double(length)
        let left = min(max(middle - width / 2, g.bounds.x0), g.bounds.x1 - width)
        let highest = members.map { g.ty[$0] }.min() ?? 0
        let lowest = members.map { g.ty[$0] }.max() ?? 0
        var rows: [Double] = []
        var y = highest - g.gap * 5 - h
        while y >= g.bounds.y0 - 1e-6 && rows.count < 16 {
          rows.append(y)
          y -= h / 4
        }
        y = lowest + g.gap * 5
        while y + h <= g.bounds.y1 + 1e-6 && rows.count < 48 {
          rows.append(y)
          y += h / 4
        }
        var saved: [Int: Field.Cand] = [:]
        for m in members {
          if let c = s.placed[m] { saved[m] = c }
          s.placed[m] = nil
        }
        // Only where that makes the run's labels bigger in all: none was smaller, nothing to gain.
        let now = members.reduce(0) { $0 + (saved[$1]?.form ?? 4) }
        if now == 0 {
          for (m, c) in saved { s.placed[m] = c }
          continue
        }
        let staying = s
        var found: [Field.Cand]?
        for top in rows {
          var x = left
          var spots: [Field.Cand] = []
          for (k, m) in members.enumerated() {
            let size = sizes[k]
            guard let c = field.cand(m, 0, Box(x: x, y: top, w: Double(size.width), h: Double(size.height))),
              staying.fits(c, m), spots.allSatisfy({ Field.apart(c, $0, g.margin) })
            else { break }
            spots.append(c)
            x += Double(size.width) + spacing
          }
          if spots.count == members.count {
            found = spots
            break
          }
        }
        guard let found else {
          for (m, c) in saved { s.placed[m] = c }
          continue
        }
        for (k, m) in members.enumerated() { s.placed[m] = found[k] }
        Profile.rows += 1
        return true
      }
    }
    return false
  }

  /// The owner's requirement 2: a label further than 2 of its heights from its peak goes to the nearest spot within 2
  /// heights where it fits, in its form, with the others where they are: the spots 4 pixels apart, nearest first, so
  /// the search stops at the first clean one. Only where the room around it changed (labels came or went or moved), or
  /// it was placed afresh: kept far with nothing changed, it found none last time either.
  func nearWhereFree(_ s: inout State) {
    let field = s.field
    let g = field.ground
    let numbers = field.input.numbers
    for i in field.order {
      guard let c = s.placed[i] else { continue }
      let (w, h) = (c.box.w, c.box.h)
      let (tx, ty) = (g.tx[i], g.ty[i])
      @inline(__always) func reach(_ b: Box) -> Double {
        hypot(max(b.x0 - tx, 0, tx - b.x1), max(b.y0 - ty, 0, ty - b.y1))
      }
      guard reach(c.box) > 2 * h else { continue }
      // Kept far last time with nothing changed around it: it found no spot then either.
      let region = Box(x0: tx - 2 * h - w - g.margin, y0: ty - 3 * h - g.margin, x1: tx + 2 * h + w + g.margin, y1: ty + 2 * h + h + g.margin)
      if !nearAlways, i < numbers.count, let wasFar = lastFar[numbers[i]], wasFar == c.box, !roomChanged,
        lastTops[numbers[i]] == field.tops[i], lastTaken == field.input.taken.map(\.rect),
        lastOthers == field.input.others, lastWords == field.input.words, lastAllTops == field.tops
      {
        let moved = (0..<field.n).contains { j in
          guard j != i, j < numbers.count else { return false }
          let now = s.placed[j]?.ext
          let then = lastExtents[numbers[j]]
          if now == then { return false }
          return (now.map { $0.meets(region) } ?? false) || (then.map { $0.meets(region) } ?? false)
        }
        if !moved { continue }
      }
      var places: [(d: Double, x: Double, y: Double)] = []
      var y = max(g.bounds.y0, ty - 3 * h)
      while y <= min(g.bounds.y1 - h, ty + 2 * h) + 1e-6 {
        var x = max(g.bounds.x0, tx - 2 * h - w)
        while x <= min(g.bounds.x1 - w, tx + 2 * h) + 1e-6 {
          let d = reach(Box(x: x, y: y, w: w, h: h))
          if d <= 2 * h { places.append((d, x, y)) }
          x += 4
        }
        y += 4
      }
      places.sort { $0.d < $1.d }
      s.placed[i] = nil
      let staying = s
      let boxes = (0..<field.n).compactMap { staying.placed[$0]?.box.grown(g.margin) }
      // With `nearZoned`, as the reviewer's 4f5f84e2: not into another peak's near zone, the room its own whole label
      // needs near it.
      let zones: [Box] = nearZoned ? (0..<field.n).filter { $0 != i }.map { j in
        let whole = field.size(j, 0)
        let (ww, wh) = (Double(whole.width), Double(whole.height))
        return Box(x0: g.tx[j] - 2 * wh - ww, y0: g.ty[j] - 3 * wh, x1: g.tx[j] + 2 * wh + ww, y1: g.ty[j] + 3 * wh)
      } : []
      var found: Field.Cand?
      for p in places {
        let b = Box(x: p.x, y: p.y, w: w, h: h)
        if boxes.contains(where: { $0.meets(b) }) { continue }
        if zones.contains(where: { $0.meets(b) }) { continue }
        guard let n = field.cand(i, c.form, b), staying.fits(n, i) else { continue }
        found = n
        break
      }
      s.placed[i] = found ?? c
    }
  }

  /// Label `i` at its smallest with the labels around it laid out again, a ring at a time, each in its form or a
  /// smaller one: the arrangement with the fewest forms smaller (the newer labels' first), then the cheapest.
  func makeRoom(_ i: Int, _ s: inout State) -> Bool {
    Profile.makeRooms += 1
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
  func domain(_ i: Int, _ f: Int, _ s: State, including now: Field.Cand? = nil, far wantsFar: Bool = true) -> [Field.Cand] {
    let t0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    defer { Profile.section["domain (incl. lists)", default: 0] += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0 }
    let field = s.field
    let size = field.size(i, f)
    let (w, h) = (Double(size.width), Double(size.height))
    let cw = max(4, w / Double(cellsX))
    let ch = max(4, h / Double(cellsY))
    let ty = field.ground.ty[i]
    let g = field.ground.gap
    let (bx, by) = (field.ground.bounds.x0, field.ground.bounds.y0)
    // Four families, each with its share of cells: above, beside, below, and anywhere else in the graph (coarser
    // cells). A crowd's whole labels are often only deep below or far off, which the cheapest spots alone never reach.
    // The lists are cheapest first, so a cell's first clean spot is its cheapest, and a family is done once its share
    // of cells is filled.
    var taken: [Set<Int64>] = [[], [], [], []]
    var out: [Field.Cand] = []
    let shares = [aboveShare, besideShare, belowShare, farShare]
    @inline(__always) func family(_ c: Field.Cand) -> Int {
      if c.box.y1 <= ty - g + 0.5 { return 0 }
      if c.box.y0 >= ty + g - 0.5 { return 2 }
      return 1
    }
    @inline(__always) func key(_ c: Field.Cand, _ sx: Double, _ sy: Double) -> Int64 {
      (Int64(((c.box.x0 - bx) / sx).rounded(.down)) << 32) | Int64(((c.box.y0 - by) / sy).rounded(.down) + 1_000_000)
    }
    var full = 0
    for c in field.nearCands(i, f) {
      let fam = family(c)
      guard taken[fam].count < shares[fam] else { continue }
      let k = key(c, cw, ch)
      guard !taken[fam].contains(k), s.fits(c, i) else { continue }
      taken[fam].insert(k)
      out.append(c)
      if taken[fam].count == shares[fam] {
        full += 1
        if full == 3 { break }
      }
    }
    if farShare > 0, wantsFar || !farOnlyFocus || out.count < 24 {
      let boxes = Set(out.map { (Int64($0.box.x0 * 4) << 32) ^ Int64($0.box.y0 * 4) })
      for c in field.farCands(i, f) {
        guard taken[3].count < farShare else { break }
        let k = key(c, w / 2, h / 2)
        guard !taken[3].contains(k), s.fits(c, i) else { continue }
        taken[3].insert(k)
        if !boxes.contains((Int64(c.box.x0 * 4) << 32) ^ Int64(c.box.y0 * 4)) { out.append(c) }
      }
    }
    out.sort { $0.cost < $1.cost }
    if out.count > 128 { out.removeLast(out.count - 128) }
    if let now, now.form == f, s.fits(now, i), !out.contains(where: { $0.box == now.box }) {
      if out.count >= 128 { out.removeLast() }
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
      let d = domain(m, forms[m]!, s, including: saved[m], far: m == members[0])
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
    let found = Profile.time("search") { search.run() }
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
