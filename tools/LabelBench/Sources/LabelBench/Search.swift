import CoreGraphics
import Foundation

/// An exact search for a few labels' spots together (constraint programming): each member's spots a domain of up to
/// 128, cheapest first, held as a bitset; taking a spot ANDs every other member's live spots with the spots it leaves
/// possible (worked out once, the first time that spot is taken), so a member left with none is seen at once and the
/// search backs up. The member with the fewest spots left goes first (the oldest of equal ones), its spots cheapest
/// first; a branch whose cost, plus each other member's cheapest live spot, can't beat the best found is cut. It stops
/// after `budget` spots taken: a count, so the result is the same on any Mac.
struct Search {
  struct Bits: Equatable {
    var a: UInt64 = 0
    var b: UInt64 = 0
    var isEmpty: Bool { a == 0 && b == 0 }
    var count: Int { a.nonzeroBitCount + b.nonzeroBitCount }
    var first: Int { a != 0 ? a.trailingZeroBitCount : (b != 0 ? 64 + b.trailingZeroBitCount : -1) }
    static func & (x: Bits, y: Bits) -> Bits { Bits(a: x.a & y.a, b: x.b & y.b) }
    mutating func insert(_ k: Int) { if k < 64 { a |= 1 << UInt64(k) } else { b |= 1 << UInt64(k - 64) } }
    static func all(_ n: Int) -> Bits {
      var bits = Bits()
      bits.a = n >= 64 ? ~0 : (n == 0 ? 0 : (1 << UInt64(n)) - 1)
      let rest = max(0, n - 64)
      bits.b = rest >= 64 ? ~0 : (rest == 0 ? 0 : (1 << UInt64(rest)) - 1)
      return bits
    }
    /// The set bits, lowest first.
    func forEach(_ body: (Int) -> Bool) {
      var x = a
      while x != 0 {
        let k = x.trailingZeroBitCount
        if !body(k) { return }
        x &= x - 1
      }
      var y = b
      while y != 0 {
        let k = y.trailingZeroBitCount
        if !body(64 + k) { return }
        y &= y - 1
      }
    }
  }

  let field: Field
  let members: [Int]
  let domains: [[Field.Cand]]
  var budget: Int
  var nodes = 0
  /// Compatible spots: for member v's spot a, member u's spots it leaves possible.
  private var compat: [Bits?]
  private let width: Int

  init(field: Field, members: [Int], domains: [[Field.Cand]], budget: Int) {
    self.field = field
    self.members = members
    self.domains = domains
    self.budget = budget
    width = domains.map(\.count).max() ?? 0
    compat = Array(repeating: nil, count: members.count * width * members.count)
  }

  private mutating func leaves(_ v: Int, _ a: Int, _ u: Int) -> Bits {
    let key = (v * width + a) * members.count + u
    if let known = compat[key] { return known }
    let c = domains[v][a]
    var bits = Bits()
    let (i, j) = (members[v], members[u])
    for (k, d) in domains[u].enumerated() where field.apart(c, i, d, j) { bits.insert(k) }
    compat[key] = bits
    return bits
  }

  /// The cheapest arrangement found: each member's spot, by index into its domain; nil when none was found.
  /// Spots taken after the first arrangement is found, to find a cheaper one.
  var improve = Int.max

  mutating func run(incumbent: CGFloat = .infinity) -> (cost: CGFloat, chosen: [Int])? {
    let k = members.count
    guard domains.allSatisfy({ !$0.isEmpty }), k > 0 else { return nil }
    var best: (cost: CGFloat, chosen: [Int])?
    var bound = incumbent
    var chosen = [Int](repeating: -1, count: k)
    let ranks = members.map { field.rank[$0] }
    func dfs(_ live: [Bits], _ cost: CGFloat, _ left: Int) {
      if left == 0 {
        if cost < bound {
          bound = cost
          if best == nil, improve < Int.max { budget = min(budget, nodes + improve) }
          best = (cost, chosen)
        }
        return
      }
      var v = -1
      var fewest = Int.max
      var floor = cost
      for u in 0..<k where chosen[u] < 0 {
        let n = live[u].count
        if n < fewest || (n == fewest && ranks[u] < ranks[v]) {
          fewest = n
          v = u
        }
        floor += domains[u][live[u].first].cost
      }
      floor -= domains[v][live[v].first].cost
      live[v].forEach { a in
        let c = domains[v][a]
        if floor + c.cost >= bound { return false }
        if nodes >= budget { return false }
        nodes += 1
        var next = live
        for u in 0..<k where chosen[u] < 0 && u != v {
          next[u] = live[u] & leaves(v, a, u)
          if next[u].isEmpty { return true }
        }
        chosen[v] = a
        dfs(next, cost + c.cost, left - 1)
        chosen[v] = -1
        return true
      }
    }
    dfs(domains.map { Bits.all($0.count) }, 0, k)
    return best
  }
}
