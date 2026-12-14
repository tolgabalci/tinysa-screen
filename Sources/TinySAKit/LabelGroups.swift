import Foundation

extension PeakHold {
  /// The peaks as labels show them: tips of one signal get one label. Two tips are one signal's when they began within
  /// a second of each other and read the same megahertz as a label shows it, or lie within one RBW of each other
  /// (`State.reach` columns). The label goes on the highest tip, with its level, timed from when the first began, and
  /// keeps the number of the one that began first, so it's the same label as its tips come and go. One added by hand
  /// stays one. The side list has one row for such tips already (`PeakLog`); `peaks`, MCP and the command line keep
  /// every tip.
  public static func forLabels(_ state: State) -> State {
    let peaks = state.peaks
    let groups = labelGroups(state)
    guard groups.count < peaks.count else { return state }
    var merged = state
    merged.peaks = groups.map { group in
      let members = group.map { peaks[$0] }
      guard members.count > 1, var label = members.min(by: { ($0.row, $0.number) < ($1.row, $1.number) }) else {
        return members[0]
      }
      let first = members.min { ($0.time ?? .distantFuture, $0.number) < ($1.time ?? .distantFuture, $1.number) }!
      label.number = first.number
      label.time = members.compactMap(\.time).min()
      if members.contains(where: \.byHand) { label.byHand = true }
      return label
    }
    return merged
  }

  /// The peaks of `state` by the label each goes in (`forLabels`): their indices, a group a label, in the order of
  /// their first peak.
  public static func labelGroups(_ state: State) -> [[Int]] {
    let peaks = state.peaks
    guard peaks.count > 1 else { return peaks.indices.map { [$0] } }
    var parent = Array(peaks.indices)
    func root(_ i: Int) -> Int {
      var i = i
      while parent[i] != i { i = parent[i] }
      return i
    }
    let shown = peaks.map { $0.frequency.map(labelFrequency) }
    for a in peaks.indices {
      for b in peaks.indices where b > a {
        let (p, q) = (peaks[a], peaks[b])
        guard let tp = p.time, let tq = q.time, abs(tp.timeIntervalSince(tq)) <= 1 else { continue }
        let sameMegahertz = shown[a] != nil && shown[a] == shown[b]
        guard sameMegahertz || abs(p.column - q.column) <= state.reach else { continue }
        let (ra, rb) = (root(a), root(b))
        if ra != rb { parent[rb] = ra }
      }
    }
    var groups: [Int: [Int]] = [:]
    var order: [Int] = []
    for i in peaks.indices {
      let r = root(i)
      if groups[r] == nil { order.append(r) }
      groups[r, default: []].append(i)
    }
    return order.map { groups[$0]! }
  }
}
