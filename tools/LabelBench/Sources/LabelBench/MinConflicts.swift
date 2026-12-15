import Foundation

/// A local search for a few labels' spots together (min-conflicts with a tabu list, as the dense cases of cartographic
/// label placement are solved: Yamamoto, Câmara and Lorena 2002; Alvim and Taillard's POPMUSIC 2009). Each member
/// starts at its spot (or its cheapest), and while any is in another's way, one of those in a conflict (the newest
/// first) moves to the spot of its own in the fewest others' way, the cheapest of those, not back to one it just left.
/// It stops when none is in another's way, or after `moves` moves: a count, so it's the same on any Mac.
struct MinConflicts {
  let field: Field
  let members: [Int]
  let domains: [[Field.Cand]]
  var moves: Int
  var made = 0

  init(field: Field, members: [Int], domains: [[Field.Cand]], moves: Int) {
    self.field = field
    self.members = members
    self.domains = domains
    self.moves = moves
  }

  /// Each member's spot (index into its domain) with none in another's way; nil when the moves ran out first.
  /// `start`: each member's spot to start from, -1 for its cheapest.
  mutating func run(start: [Int]) -> [Int]? {
    let k = members.count
    guard k > 0, domains.allSatisfy({ !$0.isEmpty }) else { return nil }
    let margin = field.ground.margin
    var at = start
    // For each member, which others it's in the way of (those not placed yet aside).
    func clashes(_ v: Int, _ a: Int) -> Int {
      let c = domains[v][a]
      var n = 0
      for u in 0..<k where u != v && at[u] >= 0 && !Field.apart(c, domains[u][at[u]], margin) { n += 1 }
      return n
    }
    // Those with no spot yet, the oldest first: the spot in the fewest others' way, the cheapest of those.
    for v in (0..<k).sorted(by: { field.rank[members[$0]] < field.rank[members[$1]] }) where at[v] < 0 {
      var best = (n: Int.max, a: 0)
      for a in domains[v].indices {
        let n = clashes(v, a)
        if n < best.n {
          best = (n, a)
          if n == 0 { break }
        }
      }
      at[v] = best.a
    }
    var count = (0..<k).map { clashes($0, at[$0]) }
    var tabu = [[Int]](repeating: [], count: k)
    let ranks = members.map { field.rank[$0] }
    // The newest first, then by member, so the turns go round.
    let turn = (0..<k).sorted { (ranks[$0], $0) > (ranks[$1], $1) }
    var next = 0
    while made < moves {
      guard count.contains(where: { $0 > 0 }) else {
        last = (at, count)
        return at
      }
      // The next member in turn that's in a conflict.
      var v = -1
      for step in 0..<k {
        let u = turn[(next + step) % k]
        if count[u] > 0 {
          v = u
          next = (next + step + 1) % k
          break
        }
      }
      made += 1
      var best = (n: Int.max, a: -1)
      for a in domains[v].indices {
        let isTabu = tabu[v].contains(a)
        let n = clashes(v, a)
        if isTabu && n > 0 { continue }
        if n < best.n {
          best = (n, a)
          if n == 0 { break }
        }
      }
      guard best.a >= 0 else { continue }
      let was = at[v]
      at[v] = best.a
      tabu[v].append(was)
      if tabu[v].count > 6 { tabu[v].removeFirst() }
      // The counts change for v and for those it was or is now in the way of.
      let old = domains[v][was]
      let new = domains[v][best.a]
      for u in 0..<k where u != v {
        let o = domains[u][at[u]]
        let before = Field.apart(old, o, margin) ? 0 : 1
        let after = Field.apart(new, o, margin) ? 0 : 1
        count[u] += after - before
      }
      count[v] = best.n
    }
    last = (at, count)
    return count.contains(where: { $0 > 0 }) ? nil : at
  }

  /// Where the members ended and how many others each was in the way of, when the moves ran out.
  var last: (at: [Int], count: [Int]) = ([], [])
}
