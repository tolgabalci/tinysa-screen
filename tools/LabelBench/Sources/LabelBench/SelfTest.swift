import CoreGraphics
import Foundation

/// The fast kernel against the copied rules, on real scenes: every spot's verdict, arrow and price, and every pair's
/// `apart`, must agree.
enum SelfTest {
  static func run(_ recording: Recording) -> Bool {
    var rng = SystemRandomNumberGenerator()
    var spots = 0
    var spotBad = 0
    var pairs = 0
    var pairBad = 0
    var takenBad = 0
    for scene in recording.scenes where scene.since != nil && !scene.peaks.isEmpty {
      let n = scene.peaks.count
      // A few labels leaving, made up from the scene's own peaks' boxes.
      let taken = (0..<min(2, n)).map { k -> Rules.Taken in
        let t = scene.tops[k]
        let r = CGRect(x: t.x - 40, y: t.y + 120, width: 80, height: 70)
        return Rules.Taken(rect: r, arrow: (CGPoint(x: r.midX, y: r.minY), t), line: scene.peaks[k].line)
      }
      let input = LayoutInput(
        sizes: scene.peaks.map(\.sizes), tops: scene.tops, order: scene.order, bounds: scene.bounds, gap: recording.gap,
        trace: scene.trace, previous: [], previousForms: [], others: scene.others, words: scene.words, taken: taken)
      let field = Field(input)
      var cands: [(Int, Field.Cand)] = []
      for _ in 0..<200 {
        let i = Int.random(in: 0..<n, using: &rng)
        let size = scene.peaks[i].sizes[Int.random(in: 0..<4, using: &rng)]
        let t = scene.tops[i]
        let x = (t.x + CGFloat.random(in: -2.5...1.5, using: &rng) * size.width).rounded()
        let y = (t.y + CGFloat.random(in: -4...3, using: &rng) * size.height).rounded()
        let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
        spots += 1
        let ref = Rules.spot(rect, for: i, tops: field.tops, within: field.bounds, gap: field.gap, line: field.line, others: scene.others)
        let fast = field.ground.spot(Box(rect), i)
        if (ref == nil) != (fast == nil) {
          spotBad += 1
          continue
        }
        guard let ref, let fast else { continue }
        if abs(Double(ref.cost) - fast.cost) > 1e-6 || (ref.start != nil) != fast.arrow
          || (fast.arrow && (abs(Double(ref.start!.x) - fast.sx) > 1e-9 || abs(Double(ref.start!.y) - fast.sy) > 1e-9))
        {
          spotBad += 1
        }
        let refClear = taken.allSatisfy { $0.clear(of: rect, start: ref.start, top: field.tops[i], margin: field.margin) }
        if refClear != field.ground.clearOfTaken(Box(rect), fast.arrow, fast.sx, fast.sy, i) { takenBad += 1 }
        let b = Box(rect)
        cands.append(
          (i, Field.Cand(box: b, ext: field.extent(b, fast.arrow, fast.sx, fast.sy, i), sx: fast.sx, sy: fast.sy, arrow: fast.arrow,
            tx: field.ground.tx[i], ty: field.ground.ty[i], cost: fast.cost, form: 0)))
      }
      for (a, (i, c)) in cands.enumerated() {
        for (j, d) in cands[(a + 1)...] where j != i {
          pairs += 1
          let ref = Rules.apart(
            Rules.Spot(rect: c.rect, start: c.start, cost: 0), field.tops[i], Rules.Spot(rect: d.rect, start: d.start, cost: 0),
            field.tops[j], margin: field.margin)
          if ref != field.apart(c, i, d, j) { pairBad += 1 }
        }
      }
    }
    print("selftest \(recording.name): spots \(spots), disagree \(spotBad); taken disagree \(takenBad); pairs \(pairs), disagree \(pairBad)")
    return spotBad == 0 && pairBad == 0 && takenBad == 0
  }
}
