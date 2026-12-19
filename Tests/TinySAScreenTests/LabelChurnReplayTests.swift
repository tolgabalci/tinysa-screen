import AppKit
import ImageIO
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// A label whose spot is still clean, and that no new label needs, stays put: on a real inventory's raw capture,
/// played through the window's own path (its view, its labels' layout and memory, the sonar's queue on the
/// recording's clock), with the window's Peak hold time and Number of peaks, the flight recorder's moves are tallied
/// and those with nothing new are faults. `scripts/scenarios.sh label-churn`, the captures in
/// TINYSA_SCREEN_CHURN (raw GIFs from `capture --no-peaks --scale 1 --speed 1 --no-strip`); CHURN_HOLD (60) and
/// CHURN_PEAKS (20), CHURN_WIDTH the view's width in points (1800, as a big window's 3.75 points a pixel), CHURN_LOG
/// a file for every line the recorder said.
@MainActor
final class LabelChurnReplayTests: XCTestCase {
  func testNoLabelMovesWithNothingNewOnARealInventory() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh label-churn")
    let env = ProcessInfo.processInfo.environment
    guard let folder = env["TINYSA_SCREEN_CHURN"] else { throw XCTSkip("TINYSA_SCREEN_CHURN names no folder of captures") }
    let urls = try FileManager.default.contentsOfDirectory(atPath: folder).sorted().filter { $0.hasSuffix(".gif") }
      .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
    XCTAssertFalse(urls.isEmpty)
    let ping = try XCTUnwrap(PeakSounds.queued("Sonar"))
    let width = env["CHURN_WIDTH"].flatMap(Double.init) ?? 1800
    var said: [String] = []
    var now: CFTimeInterval = 0
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    LabelFlight.heard = { said.append($0) }
    LabelFlight.clock = { start.addingTimeInterval(now) }
    // CHURN_PINS, CHURN_PINS_FREE: labels with a clean spot kept there (`PeakLabels.keepsLabels`), a comparison.
    PeakLabels.keepsLabels = env["CHURN_PINS"] != nil
    PeakLabels.freesKeptLabels = env["CHURN_PINS_FREE"] != nil
    // CHURN_ASYNC: laid out off the main thread as the app does, each layout drawn as it comes before the next
    // picture; CHURN_AGAINST_WAITING, what changed said as up to build 929.
    PeakOverlay.inline = env["CHURN_ASYNC"] == nil
    LabelFlight.againstWaiting = env["CHURN_AGAINST_WAITING"] != nil
    defer {
      PeakOverlay.inline = true
      LabelFlight.againstWaiting = false
      LabelFlight.heard = nil
      LabelFlight.clock = nil
      PeakLabels.keepsLabels = false
      PeakLabels.freesKeptLabels = false
    }
    // CHURN_PROBE="915 MHz@95-105": in each layout of that stretch, the spots nearer its peak than where that label
    // went, the nearest first, and what refused each.
    if let asked = env["CHURN_PROBE"], let at = asked.firstIndex(of: "@") {
      let name = String(asked[..<at])
      let span = asked[asked.index(after: at)...].split(separator: "-").compactMap { Double($0) }
      PeakOverlay.probe = { p in
        guard span.count == 2, now >= span[0], now <= span[1], let i = p.names.firstIndex(of: name) else { return }
        let place = p.places[i]
        let top = p.tops[i]
        // CHURN_PROBE_WHOLE: the spots at the label's whole size, and with CHURN_PROBE_BELOW, every one below or beside
        // its peak (not above it), however far, with what refused each.
        let whole = env["CHURN_PROBE_WHOLE"] != nil && i < p.wholes.count
        let size = whole ? p.wholes[i] : place.rect.size
        // The held line where its arrow ends: the line's height at its top's column, and its highest within a label's
        // half-width either side.
        let near = p.trace.compactMap { $0 }.filter { abs($0.x - top.x) <= 1 }.map(\.y)
        let around = p.trace.compactMap { $0 }.filter { abs($0.x - top.x) <= place.rect.width / 2 }
        if let y = near.min(), let high = around.min(by: { $0.y < $1.y }) {
          print(String(format: "  the held line at its top's column: y %.0f, its top y %.0f (%.0f below); highest near: %.0f,%.0f", y, top.y, y - top.y, high.x, high.y))
        }
        if whole { print("  its form: \(i < p.forms.count ? "\(p.forms[i])" : "?"), whole \(Int(size.width))x\(Int(size.height))") }
        let reach = PeakLabels.reach(place.rect, to: top)
        var found: [(CGFloat, CGRect, [String])] = []
        var y = p.bounds.minY
        while y + size.height <= p.bounds.maxY {
          var x = p.bounds.minX
          while x + size.width <= p.bounds.maxX {
            let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
            let d = PeakLabels.reach(rect, to: top)
            // CHURN_PROBE_ABOVE: every spot above its peak, however far, for a label placed below it.
            let wanted = env["CHURN_PROBE_BELOW"] != nil
              ? rect.maxY > top.y - p.gap
              : env["CHURN_PROBE_ABOVE"] != nil
                ? place.rect.minY >= top.y && rect.maxY <= top.y - p.gap : d < reach - size.height / 2
            if wanted {
              found.append(
                (d, rect, PeakLabels.refusals(
                  i, rect: rect, tops: p.tops, places: p.places, names: p.names, taken: p.taken, within: p.bounds,
                  words: p.words, trace: p.trace, others: p.others, gap: p.gap)))
            }
            x += 4
          }
          y += 4
        }
        found.sort { $0.0 < $1.0 }
        var why: [String: Int] = [:]
        for f in found { for r in Set(f.2.map { $0.replacingOccurrences(of: #" \d+ MHz"#, with: " N MHz", options: .regularExpression) }) { why[r, default: 0] += 1 } }
        print(String(format: "PROBE %.2f s %@ at %.0f,%.0f %.0fx%.0f, top %.0f,%.0f, %.1f heights away; %d nearer spots, %d clean", now, name, place.rect.midX, place.rect.midY, size.width, size.height, top.x, top.y, reach / size.height, found.count, found.filter { $0.2.isEmpty }.count))
        for f in found.prefix(env["CHURN_PROBE_SHOW"].flatMap(Int.init) ?? 6) { print(String(format: "  at %.0f,%.0f (%.1f heights): %@", f.1.midX, f.1.midY, f.0 / size.height, f.2.isEmpty ? "clean" : f.2.joined(separator: ", "))) }
        // CHURN_PROBE_CLEAN=N: the N nearest clean spots, with how many columns of the held line each covers.
        if let n = env["CHURN_PROBE_CLEAN"].flatMap(Int.init) {
          let held = PeakLabels.Line(p.trace, within: p.bounds, words: p.words)
          print(String(format: "  now covers %d columns of the held line", held.covered(by: place.rect)))
          for f in found.filter({ $0.2.isEmpty }).prefix(n) {
            print(String(format: "  clean at %.0f,%.0f-%.0f,%.0f (%.2f heights), %@ its peak, covers %d", f.1.minX, f.1.minY, f.1.maxX, f.1.maxY, f.0 / size.height, f.1.maxY <= top.y - p.gap + 0.5 ? "above" : f.1.minY >= top.y + p.gap - 0.5 ? "below" : "beside", held.covered(by: f.1)))
          }
        }
        // Spots refused only by the labels leaving: free once they've gone.
        let byLeaving = found.filter { !$0.2.isEmpty && $0.2.allSatisfy { $0.contains("leaving") } }
        print("  refused only by labels leaving: \(byLeaving.count)" + (byLeaving.first.map { String(format: ", the nearest at %.0f,%.0f (%.1f heights): %@", $0.1.midX, $0.1.midY, $0.0 / size.height, $0.2.joined(separator: ", ")) } ?? ""))
        print("  refused by: " + why.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: "; "))
      }
    }
    // Layouts with an arrow under another label's corner (`PeakLabels.wholeByCorner`), and those labels: laid out on the
    // spot (not CHURN_ASYNC) when CHURN_PROBE isn't asked.
    var cornerLayouts = 0
    var cornered = Set<String>()
    // CHURN_SCORE: the counts that compare the two layouts (`PeakLabels.engine`), for each label each layout drew:
    // below its peak, over the held line, further than two of its heights from its peak with a clean spot within them
    // free (any, and one in no other peak's near zone), and each layout's CPU time; no assertions.
    let scoring = env["CHURN_SCORE"] != nil
    var (seen, below, overLine, far, farFree, farFreeZoned) = (0, 0, 0, 0, 0, 0)
    // Labels drawn smaller in a layout with a whole spot clean anywhere, the others where they are (CHURN_SCORE).
    var wholeFirst = 0
    // Pairs of arrows running close, over every layout (CHURN_SCORE).
    var closeArrows = 0
    var sceneRows: [String] = []
    // The last layout's probe, and the labels leaving that layouts kept clear of, with when (CHURN_PICTURES' marks).
    var lastProbe: PeakOverlay.Probe?
    var recentTaken: [(Double, CGRect)] = []
    // Faults (labels over each other, arrows crossing, an arrow behind a label not by its corner), layouts with a label
    // over 4 of its heights from its peak, and with one above the picture.
    var (faults, farLayouts, aboveLayouts, probed) = (0, 0, 0, 0)
    var emptyBand = 0
    var roomLevel: () -> Int = { 0 }
    // Labels in every layout: all shown, below their peak, over the held line, over 4 of their heights from their peak.
    var (shownLabels, belowLabels, traceLabels, farLabels) = (0, 0, 0, 0)
    // Above their peak; below it, near (within 2 of its heights) and far; on the held line (over a quarter of its width);
    // layouts by how many labels are away from their peaks (with an arrow).
    var (aboveLabels, belowNear, belowFar, onTrace) = (0, 0, 0, 0)
    var farForLeaving = 0
    // Arrows by where they end against the held line: more than a gap above or below it at the top's column, and the most.
    var (arrows, offLine, worstOff) = (0, 0, CGFloat(0))
    // Arrows of the rightmost signal [0] and of the others [1]: all, left at the middle of joined tips, ending off the
    // line, and ending more than 4 points from the nearest real tip of the held line (`tipMiss`).
    var aimTally = [(arrows: 0, middle: 0, offLine: 0, missed: 0), (arrows: 0, middle: 0, offLine: 0, missed: 0)]
    // Pairs of neighbouring labels, one or both with an arrow, whose arrows cross or that sit in the opposite left and
    // right order to their peaks by more than a gap each way: they read as crossed (the owner, raw-929 at 186.13 s).
    var (crossedPairs, reversedPairs) = (0, 0)
    // Labels moved after the layout further from their peaks (`PeakLabels.aimed`, for an arrow to a real tip): how many,
    // their extra distance in all and the most, in their heights; and every arrow's length in all, in heights.
    var (aimMoved, aimFurther, aimMost, arrowHeights) = (0, CGFloat(0), CGFloat(0), CGFloat(0))
    // Labels over the left panel in the room above the picture (`PeakLabels.panel`), over every layout, and the layouts
    // with one.
    var (panelLabels, panelLayouts) = (0, 0)
    // How far an arrow's end is from the nearest real tip of the held line: from the column under it, uphill to the top
    // it stands on (a plateau's every column a tip); zero where the end is at its column's level and that column is a
    // top. The tip too.
    func tipMiss(_ end: CGPoint, _ trace: [CGPoint?]) -> (off: CGFloat, tip: CGPoint)? {
      guard var k = trace.indices.filter({ trace[$0] != nil }).min(by: { abs(trace[$0]!.x - end.x) < abs(trace[$1]!.x - end.x) })
      else { return nil }
      while true {
        let near = (max(0, k - 2)...min(trace.count - 1, k + 2)).filter { trace[$0] != nil }
        guard let up = near.min(by: { trace[$0]!.y < trace[$1]!.y }), trace[up]!.y < trace[k]!.y - 0.01 else { break }
        k = up
      }
      let tip = trace[k]!
      return (abs(end.x - tip.x) < 0.5 ? abs(end.y - tip.y) : hypot(end.x - tip.x, end.y - tip.y), tip)
    }
    // CHURN_WASTE=2: each label's wasted distance, every that many seconds and at each picture: how much further from
    // its peak it is than the nearest spot clean for it with the others where they are (CHURN_PROBE's rules: its own
    // size, spots 4 points apart, `PeakLabels.refusals` finding nothing), in its heights; and the same with only the
    // spots above its peak, for a label above it. Nil where no spot nearer is clean.
    func waste(_ p: PeakOverlay.Probe, _ i: Int, above: Bool) -> (waste: CGFloat, reach: CGFloat, nearest: CGFloat)? {
      let (rect, top) = (p.places[i].rect, p.tops[i])
      let (size, reach) = (rect.size, PeakLabels.reach(rect, to: top))
      guard rect != .zero, reach > size.height / 4 else { return nil }
      var spots: [(CGFloat, CGRect)] = []
      var y = p.bounds.minY
      while y + size.height <= p.bounds.maxY {
        if y + size.height >= top.y - reach - size.height, y <= top.y + reach {
          var x = p.bounds.minX
          while x + size.width <= p.bounds.maxX {
            let spot = CGRect(x: x, y: y, width: size.width, height: size.height)
            let d = PeakLabels.reach(spot, to: top)
            if d < reach - 0.5, !above || spot.maxY <= top.y - p.gap + 0.5 { spots.append((d, spot)) }
            x += 4
          }
        }
        y += 4
      }
      spots.sort { $0.0 < $1.0 }
      for (d, spot) in spots
      where PeakLabels.refusals(
        i, rect: spot, tops: p.tops, places: p.places, names: p.names, taken: p.taken, within: p.bounds, words: p.words,
        trace: p.trace, others: p.others, gap: p.gap
      ).isEmpty {
        return ((reach - d) / size.height, reach / size.height, d / size.height)
      }
      return nil
    }
    let wasteEvery = env["CHURN_WASTE"].flatMap(Double.init)
    var lastWaste = -Double.infinity
    // Samples, labels, wasted heights in all and with only spots above for a label above, labels over 2 heights of waste
    // (and above), the most.
    var wasteTally = (samples: 0, labels: 0, wasted: CGFloat(0), wastedAbove: CGFloat(0), over2: 0, over2Above: 0, most: CGFloat(0))
    // By its side of its peak, the measure round 4 leads with: a label above its peak against the spots above it (the
    // room above the picture before below), one below or beside against every spot.
    var sideTally = (wasted: CGFloat(0), over2: 0)
    func tallyWaste(_ p: PeakOverlay.Probe) {
      wasteTally.samples += 1
      for i in p.places.indices where p.places[i].rect != .zero {
        wasteTally.labels += 1
        let any = waste(p, i, above: false)
        if let w = any {
          wasteTally.wasted += w.waste
          if w.waste > 2 { wasteTally.over2 += 1 }
          wasteTally.most = max(wasteTally.most, w.waste)
        }
        let isAbove = p.places[i].rect.maxY <= p.tops[i].y - p.gap + 0.5
        let up = isAbove ? waste(p, i, above: true) : nil
        if let w = up {
          wasteTally.wastedAbove += w.waste
          if w.waste > 2 { wasteTally.over2Above += 1 }
        }
        if let w = isAbove ? up : any {
          sideTally.wasted += w.waste
          if w.waste > 2 { sideTally.over2 += 1 }
        }
      }
    }
    var awayCounts: [Int: Int] = [:]
    // The gap under each label right on its peak (no arrow, above its top), in gaps, a count for each layout's labels:
    // to 1.15 (a gap, its peak's row a whole pixel), 1.3, 1.6, 2, 2.5 and over; and the most. Apart for those placed
    // or moved in that layout (not where the layout before had them), with a few of the wider ones.
    var touchGaps = [Int](repeating: 0, count: 6)
    var touchMoved = [Int](repeating: 0, count: 6)
    var touchMost: CGFloat = 0
    var touchWide: [String] = []
    var touchLast: [String: CGRect] = [:]
    var farTimes: [Int: Int] = [:]
    // CHURN_LAYOUTS: every layout's inputs and labels, a line each, to compare runs (another hash seed, say).
    var dump: [String] = []
    let dumping = env["CHURN_LAYOUTS"] != nil
    // Each window layout's CPU time on the layout's thread: a window's layout calls the layout more than once (with
    // the room the next step would give, `LabelRoom.wants`), their times together, counted as its probe comes.
    var cpu: [Double] = []
    var pending = 0.0
    PeakLabels.measured = { pending += $0 }
    defer { PeakLabels.measured = nil }
    if env["CHURN_PROBE"] == nil {
      PeakOverlay.probe = { p in
        lastProbe = p
        if let panel = p.words.first(where: { $0.minX == 0 && $0.minY <= 0 }) {
          let over = p.places.filter { $0.rect != .zero && $0.rect.minX < panel.maxX }.count
          panelLabels += over
          if over > 0 { panelLayouts += 1 }
        }
        if let every = wasteEvery, now - lastWaste >= every {
          lastWaste = now
          tallyWaste(p)
        }
        recentTaken.removeAll { $0.0 < now - 2 }
        for t in p.taken where !recentTaken.contains(where: { $0.1 == t.rect }) { recentTaken.append((now, t.rect)) }
        // CHURN_FRAME=111.08: every label of the layout at that moment, its box, its peak, its form and its price; and
        // CHURN_SCAN="918 MHz#1:full:x0,y0,x1,y1;…", that label's spots in that region (its form's size, 4 points apart),
        // what refuses each by the hard rules with the others where they are, and the cheapest clean one.
        if let at = env["CHURN_FRAME"].flatMap(Double.init), abs(now - at) < 0.03 {
          let line = PeakLabels.Line(p.trace, within: p.bounds, words: p.words)
          print(String(format: "FRAME %.2f s, bounds %@, gap %.1f", now, NSStringFromRect(p.bounds), p.gap))
          for i in p.places.indices where p.places[i].rect != .zero {
            let place = p.places[i]
            let cost = PeakLabels.spot(place.rect, for: i, tops: p.tops, within: p.bounds, gap: p.gap, line: line, others: p.others)?.cost
            print(String(format: "  #%d %@ %@ top (%.0f, %.0f) box (%.0f, %.0f, %.0f × %.0f) arrow %@ reach %.1f heights, price %@, whole %.0f × %.0f",
              i, p.names[i], i < p.forms.count ? "\(p.forms[i])" : "?", p.tops[i].x, p.tops[i].y, place.rect.minX, place.rect.minY,
              place.rect.width, place.rect.height, place.arrowStart.map { String(format: "from (%.0f, %.0f)", $0.x, $0.y) } ?? "none",
              PeakLabels.reach(place.rect, to: p.tops[i]) / place.rect.height, cost.map { String(format: "%.0f", $0) } ?? "refused",
              i < p.wholes.count ? p.wholes[i].width : 0, i < p.wholes.count ? p.wholes[i].height : 0))
          }
          for t in p.taken {
            print(String(format: "  leaving: box (%.0f, %.0f, %.0f × %.0f) arrow %@", t.rect.minX, t.rect.minY, t.rect.width,
              t.rect.height, t.arrow.map { String(format: "from (%.0f, %.0f) to (%.0f, %.0f)", $0.from.x, $0.from.y, $0.to.x, $0.to.y) } ?? "none"))
          }
          for ask in (env["CHURN_SCAN"] ?? "").split(separator: ";") {
            let parts = ask.split(separator: ":")
            guard parts.count >= 3, let hash = parts[0].firstIndex(of: "#"), let k = Int(parts[0][parts[0].index(after: hash)...])
            else { continue }
            let name = String(parts[0][..<hash])
            let indices = p.names.indices.filter { p.names[$0] == name }
            guard k < indices.count else { continue }
            let i = indices[k]
            let size = parts[1] == "full" && i < p.wholes.count ? p.wholes[i] : p.places[i].rect.size
            let box = parts[2].split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
            guard box.count == 4 else { continue }
            let step = parts.count > 3 ? CGFloat(Double(parts[3]) ?? 4) : 4
            var reasons: [String: Int] = [:]
            var best: (CGFloat, CGRect)?
            var y = box[1]
            while y <= box[3] {
              var x = box[0]
              while x <= box[2] {
                let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
                let why = PeakLabels.refusals(
                  i, rect: rect, tops: p.tops, places: p.places, names: p.names, taken: p.taken, within: p.bounds,
                  words: p.words, trace: p.trace, others: p.others, gap: p.gap)
                if why.isEmpty, let spot = PeakLabels.spot(rect, for: i, tops: p.tops, within: p.bounds, gap: p.gap, line: line, others: p.others) {
                  if spot.cost < best?.0 ?? .infinity { best = (spot.cost, rect) }
                  reasons["clean", default: 0] += 1
                } else if why.isEmpty {
                  reasons["refused by its own rules (spot)", default: 0] += 1
                } else {
                  for r in Set(why) { reasons[r, default: 0] += 1 }
                }
                x += step
              }
              y += step
            }
            print(String(format: "SCAN #%d %@ at %.0f × %.0f in (%.0f…%.0f, %.0f…%.0f): ", i, name, size.width, size.height, box[0], box[2], box[1], box[3])
              + (best.map { String(format: "cheapest clean at (%.0f, %.0f), price %.0f", $0.1.minX, $0.1.minY, $0.0) } ?? "none clean"))
            for (r, n) in reasons.sorted(by: { $0.value > $1.value }) { print("    \(n) \(r)") }
          }
        }
        probed += 1
        cpu.append(pending)
        pending = 0
        if dumping {
          // Each label's box, arrow, whether it's clear and its form, exactly, so two builds' layouts compare byte for
          // byte.
          let labels = p.names.indices.map { k in
            let place = p.places[k]
            let form = k < p.forms.count ? " \(p.forms[k])" : ""
            return "\(p.names[k])=\(place.rect) \(place.arrowStart.map { "\($0)" } ?? "-") \(place.unclear)\(form)"
          }.joined(separator: " | ")
          let taken = p.taken.map { "\($0.rect)" }.joined(separator: " ")
          dump.append(String(format: "%.2f ", now) + labels + " | taken " + taken)
        }
        let shown = p.places.indices.filter { p.places[$0].rect != .zero }
        let line = PeakLabels.Line(p.trace, within: p.bounds, words: p.words)
        for i in shown {
          let rect = p.places[i].rect
          shownLabels += 1
          if rect.minY >= p.tops[i].y + p.gap - 0.5 {
            belowLabels += 1
            if PeakLabels.reach(rect, to: p.tops[i]) > 2 * rect.height {
              belowFar += 1
              farTimes[Int(now / 10) * 10, default: 0] += 1
            } else {
              belowNear += 1
            }
          }
          if rect.maxY <= p.tops[i].y - p.gap + 0.5 { aboveLabels += 1 }
          if line.covered(by: rect) > 0 { traceLabels += 1 }
          if CGFloat(line.covered(by: rect)) > rect.width / 4 { onTrace += 1 }
          if PeakLabels.reach(rect, to: p.tops[i]) > 4 * rect.height { farLabels += 1 }
          if i < p.laid.count, p.laid[i] != .zero {
            let further = (PeakLabels.reach(rect, to: p.tops[i]) - PeakLabels.reach(p.laid[i], to: p.tops[i])) / rect.height
            if further > 0.01 {
              aimMoved += 1
              aimFurther += further
              aimMost = max(aimMost, further)
            }
          }
          if let start = p.places[i].arrowStart {
            let top = p.tops[i]
            arrowHeights += hypot(top.x - start.x, top.y - start.y) / rect.height
            let ys = p.trace.compactMap { $0 }.filter { abs($0.x - top.x) <= 1 }.map { abs($0.y - top.y) }
            // The rightmost signal against the others (the owner: "the very last arrow points to the space"): its arrows
            // left at the middle of its joined tips, and ending off the held line.
            let rightmost = shown.allSatisfy { p.tops[$0].x <= top.x }
            let middle = i < p.tips.count && p.tips[i].map { abs($0.x - top.x) > 0.5 } == true
            aimTally[rightmost ? 0 : 1].arrows += 1
            if let miss = tipMiss(top, p.trace), miss.off > 4 { aimTally[rightmost ? 0 : 1].missed += 1 }
            for j in shown where j != i && (j > i || p.places[j].arrowStart == nil) {
              let (a, b) = (p.places[i].rect, p.places[j].rect)
              guard abs(a.midX - b.midX) < 2 * (a.width + b.width), abs(a.midY - b.midY) < 6 * (a.height + b.height)
              else { continue }
              let (ti, tj) = (p.tops[i], p.tops[j])
              if let si = p.places[i].arrowStart, let sj = p.places[j].arrowStart {
                func side(_ p0: CGPoint, _ p1: CGPoint, _ q: CGPoint) -> CGFloat { (p1.x - p0.x) * (q.y - p0.y) - (p1.y - p0.y) * (q.x - p0.x) }
                if side(si, ti, sj) * side(si, ti, tj) < 0 && side(sj, tj, si) * side(sj, tj, ti) < 0 { crossedPairs += 1; continue }
              }
              let (boxes, peaks) = (a.midX - b.midX, ti.x - tj.x)
              if abs(boxes) > p.gap && abs(peaks) > p.gap && (boxes > 0) != (peaks > 0) {
                reversedPairs += 1
                // CHURN_REVERSED: each pair in reversed order, with where both are.
                if env["CHURN_REVERSED"] != nil {
                  func at(_ k: Int) -> String {
                    let r = p.places[k].rect
                    return String(format: "%@ box %.0f,%.0f-%.0f,%.0f peak %.0f,%.0f%@", p.names[k], r.minX, r.minY, r.maxX, r.maxY, p.tops[k].x, p.tops[k].y, p.places[k].arrowStart == nil ? " no arrow" : "")
                  }
                  print(String(format: "CHURN REVERSED %.2f s: ", now) + at(i) + "; " + at(j))
                }
              }
            }
            if middle {
              aimTally[rightmost ? 0 : 1].middle += 1
              if env["CHURN_MIDDLES"] != nil {
                print(String(format: "CHURN MIDDLE %.2f s: %@ arrow at (%.0f, %.0f), its tip at (%.0f, %.0f)%@", now, p.names[i], top.x, top.y, p.tips[i]!.x, p.tips[i]!.y, rightmost ? ", the rightmost" : ""))
              }
            }
            if let off = ys.min() {
              arrows += 1
              if off > p.gap { offLine += 1; aimTally[rightmost ? 0 : 1].offLine += 1 }
              worstOff = max(worstOff, off)
            }
          }
          // Far (over 2 of its heights) only for the labels leaving: a nearer clean spot for it but for them.
          if PeakLabels.reach(rect, to: p.tops[i]) > PeakLabels.nearHeights * rect.height {
            let line = PeakLabels.Line(p.trace, within: p.bounds, words: p.words)
            func near(_ taken: [PeakLabels.Taken]) -> Bool {
              PeakLabels.nearestClean(
                i, size: rect.size, tops: p.tops, places: p.places, within: p.bounds, gap: p.gap, line: line,
                others: p.others, around: taken) != nil
            }
            if !p.taken.isEmpty, !near(p.taken), near([]) { farForLeaving += 1 }
          }
        }
        awayCounts[shown.filter { p.places[$0].arrowStart != nil }.count, default: 0] += 1
        var touchNow: [String: CGRect] = [:]
        for i in shown {
          let key = p.names[i] + "#" + String(p.names[..<i].filter { $0 == p.names[i] }.count)
          touchNow[key] = p.places[i].rect
          guard p.places[i].arrowStart == nil, p.places[i].rect.maxY <= p.tops[i].y - p.gap + 0.5 else { continue }
          let gaps = (p.tops[i].y - p.places[i].rect.maxY) / p.gap
          let bin = gaps <= 1.15 ? 0 : gaps <= 1.3 ? 1 : gaps <= 1.6 ? 2 : gaps <= 2 ? 3 : gaps <= 2.5 ? 4 : 5
          touchGaps[bin] += 1
          touchMost = max(touchMost, gaps)
          if touchLast[key] != p.places[i].rect {
            touchMoved[bin] += 1
            if bin >= 2, touchWide.count < 12 { touchWide.append(String(format: "%.2f s %@ %.2f", now, p.names[i], gaps)) }
          }
        }
        touchLast = touchNow
        if scoring {
          let line = PeakLabels.Line(p.trace, within: p.bounds, words: p.words)
          let before = (below, overLine, far, farFree)
          defer {
            // CHURN_SCENES: a row for each layout, to pick scenes where two layouts differ.
            let smallerNow = shown.filter { $0 < p.forms.count && p.forms[$0] != .full }.count
            // Above its peak, below it near (within 2 of its heights) and far, and on the held line (over a quarter of
            // its width), as the replay's table counts them.
            var (up, near, deep, on) = (0, 0, 0, 0)
            for i in shown {
              let (rect, top) = (p.places[i].rect, p.tops[i])
              if rect.maxY <= top.y - p.gap + 0.5 { up += 1 }
              if rect.minY >= top.y + p.gap - 0.5 {
                if PeakLabels.reach(rect, to: top) > 2 * rect.height { deep += 1 } else { near += 1 }
              }
              if CGFloat(line.covered(by: rect)) > rect.width / 4 { on += 1 }
            }
            // Pairs of arrows running close: one within 2 gaps of the other for 3 gaps or more of its length, but for
            // the last 2 gaps by its own top, where close tops bring arrows together.
            var close = 0
            for i in shown {
              guard let a = p.places[i].arrowStart else { continue }
              let (ti, length) = (p.tops[i], hypot(p.tops[i].x - a.x, p.tops[i].y - a.y))
              let counted = length - 2 * p.gap
              guard counted > 0 else { continue }
              for j in shown where j > i {
                guard let b = p.places[j].arrowStart else { continue }
                var run: CGFloat = 0
                var t: CGFloat = 0
                while t <= counted {
                  let q = CGPoint(x: a.x + (ti.x - a.x) * t / length, y: a.y + (ti.y - a.y) * t / length)
                  if PeakLabels.distance(q, from: b, to: p.tops[j]) < 2 * p.gap { run += 2 }
                  t += 2
                }
                if run >= 3 * p.gap { close += 1 }
              }
            }
            closeArrows += close
            var corners = 0
            for i in shown {
              guard let start = p.places[i].arrowStart else { continue }
              for j in shown where j != i {
                let box = p.places[j].rect.insetBy(dx: -max(1, p.gap / 2) / 2, dy: -max(1, p.gap / 2) / 2)
                if PeakLabels.crosses(start, p.tops[i], box), PeakLabels.throughCorner(start, p.tops[i], box) { corners += 1 }
              }
            }
            sceneRows.append(
              String(
                format: "%.2f %d %d %d %d %d %d %d %d %d %d %.2f %d %d", now, shown.count, smallerNow, below - before.0,
                overLine - before.1, far - before.2, farFree - before.3, up, near, deep, on, cpu.last ?? 0, corners, close))
          }
          for i in shown where env["CHURN_NO_WHOLE_FIRST"] == nil && i < p.forms.count && p.forms[i] != .full && i < p.wholes.count {
            let whole = p.wholes[i]
            let step = max(4, p.gap / 2)
            var y = p.bounds.minY
            search: while y + whole.height <= p.bounds.maxY {
              var x = p.bounds.minX
              while x + whole.width <= p.bounds.maxX {
                let spot = CGRect(x: x, y: y, width: whole.width, height: whole.height)
                x += step
                if PeakLabels.refusals(
                  i, rect: spot, tops: p.tops, places: p.places, names: p.names, taken: p.taken, within: p.bounds,
                  words: p.words, trace: p.trace, others: p.others, gap: p.gap
                ).isEmpty {
                  wholeFirst += 1
                  print(String(format: "CHURN WHOLE-FIRST %.2f s: %@ %@ at (%.0f, %.0f, %.0f × %.0f), a whole spot clean at (%.0f, %.0f)", now, p.names[i], "\(p.forms[i])", p.places[i].rect.minX, p.places[i].rect.minY, p.places[i].rect.width, p.places[i].rect.height, spot.minX, spot.minY))
                  break search
                }
              }
              y += step
            }
          }
          for i in shown {
            let (rect, top) = (p.places[i].rect, p.tops[i])
            seen += 1
            if rect.minY >= top.y + p.gap - 0.5 { below += 1 }
            if line.covered(by: rect) > 0 { overLine += 1 }
            guard PeakLabels.reach(rect, to: top) > PeakLabels.nearHeights * rect.height else { continue }
            far += 1
            let clean = PeakLabels.nearestClean(
              i, size: rect.size, tops: p.tops, places: p.places, within: p.bounds, gap: p.gap, line: line,
              others: p.others, around: p.taken)
            guard clean != nil else { continue }
            farFree += 1
            let zones = p.tops.indices.compactMap { j in
              j != i && j < p.wholes.count ? PeakLabels.nearZone(top: p.tops[j], whole: p.wholes[j]) : nil
            }
            if PeakLabels.nearestClean(
              i, size: rect.size, tops: p.tops, places: p.places, within: p.bounds, gap: p.gap, line: line,
              others: p.others, around: p.taken, avoiding: zones) != nil
            {
              farFreeZoned += 1
            }
          }
        }
        if shown.contains(where: { p.places[$0].rect.minY < 0 }) { aboveLayouts += 1 }
        if roomLevel() > 0, !shown.contains(where: { p.places[$0].rect.minY < 0 }) { emptyBand += 1 }
        if shown.contains(where: { PeakLabels.reach(p.places[$0].rect, to: p.tops[$0]) > 4 * p.places[$0].rect.height }) {
          farLayouts += 1
        }
        for i in shown {
          for j in shown where j != i {
            let (a, b) = (p.places[i], p.places[j])
            if j > i, a.rect.intersects(b.rect) { faults += 1 }
            if j > i, let s = a.arrowStart, let t = b.arrowStart, PeakLabels.intersects(s, p.tops[i], t, p.tops[j]) {
              faults += 1
            }
            if let s = a.arrowStart, PeakLabels.crosses(s, p.tops[i], b.rect), !PeakLabels.throughCorner(s, p.tops[i], b.rect) {
              faults += 1
            }
          }
        }
        var any = false
        for (i, a) in p.places.enumerated() where a.rect != .zero {
          guard let start = a.arrowStart else { continue }
          for (j, b) in p.places.enumerated() where j != i && b.rect != .zero {
            let box = b.rect.insetBy(dx: -max(1, p.gap / 2) / 2, dy: -max(1, p.gap / 2) / 2)
            if PeakLabels.crosses(start, p.tops[i], box), PeakLabels.throughCorner(start, p.tops[i], box) {
              any = true
              cornered.insert(p.names[i])
            }
          }
        }
        if any { cornerLayouts += 1 }
      }
    }
    defer { PeakOverlay.probe = nil }
    for url in urls {
      said = []
      (seen, below, overLine, far, farFree, farFreeZoned, faults, probed) = (0, 0, 0, 0, 0, 0, 0, 0)
      wholeFirst = 0
      closeArrows = 0
      cpu = []
      pending = 0
      let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
      // CHURN_HEIGHT: the view's height in points, taller than the picture for room above it (the picture's own 3:2).
      let size = NSRect(x: 0, y: 0, width: width, height: env["CHURN_HEIGHT"].flatMap(Double.init) ?? width * 2 / 3)
      let window = NSWindow(contentRect: size, styleMask: [.titled], backing: .buffered, defer: false)
      let view = ScreenView(frame: size)
      roomLevel = { view.labelRoomLevel }
      view.peakReadouts = .labels
      window.contentView = view
      now = 0
      view.peaksClock = { now }
      let hold = PeakHold(readsLabels: false)
      hold.window = env["CHURN_HOLD"].flatMap(Double.init) ?? 60
      hold.peakCount = env["CHURN_PEAKS"].flatMap(Int.init) ?? 20
      var queue = PeakSoundQueue()
      var (scale, graph): (GraphScale?, Graph?) = (nil, nil)
      // CHURN_READS=1.5: the labels read again as they change (another span, other levels), as the app reads them,
      // each read given to the hold that many seconds after its labels first showed: the levels unread meanwhile.
      // Without it the first labels read stand for the whole capture.
      let readDelay = env["CHURN_READS"].flatMap(Double.init)
      var reads: [Int: (scale: GraphScale?, at: Double)] = [:]
      // CHURN_READS_HELD=160.6-180.3: labels first seen in that stretch read only at its end, as the app held its
      // reads while it checked for the tinySA's spurs.
      let held = env["CHURN_READS_HELD"].map { $0.split(separator: "-").compactMap { Double($0) } } ?? []
      // What's drawn: labels over each other, or over one leaving, in any drawing, a layout's or one waiting for it.
      var overlaps: [String] = []
      // CHURN_DRAWN=111-113: every drawing of that stretch, its labels and those leaving, with their opacities.
      let drawnSpan = env["CHURN_DRAWN"].map { $0.split(separator: "-").compactMap { Double($0) } } ?? []
      var cutShort = Set<String>()
      // A drawing waiting for its layout that draws a label's arrow otherwise than the drawing before it: at the same box,
      // an arrow flashing on or off for the 3 to 15 ms till the layout comes (`PeakOverlay.asItWas`); with the box moved
      // too, a label going early where its layout starts from (its peak taking the spot of a number gone). Only with
      // CHURN_ASYNC, as the app lays out; laid out on the spot, nothing waits.
      var last: [Int: (arrow: Bool, box: CGRect)] = [:]
      var drawingBoxes: [CGRect] = []
      var (waitingFlickers, waitingMoved) = (0, 0)
      PeakOverlay.drewArrows = { labels, waiting in
        let boxes = labels.indices.map { $0 < drawingBoxes.count ? drawingBoxes[$0] : .zero }
        if waiting {
          for ((number, arrow), box) in zip(labels, boxes) {
            guard let was = last[number], was.arrow != arrow else { continue }
            // The same box within a point: a box drawn again from its centre comes out a hair different.
            let same = abs(was.box.midX - box.midX) < 1 && abs(was.box.midY - box.midY) < 1
            if same { waitingFlickers += 1 } else { waitingMoved += 1 }
          }
        } else {
          last = Dictionary(zip(labels, boxes).map { ($0.0.0, ($0.0.1, $0.1)) }, uniquingKeysWith: { first, _ in first })
        }
      }
      defer { PeakOverlay.drewArrows = nil }
      PeakOverlay.drewLabels = { labels, leaving, waiting in
        drawingBoxes = labels.map(\.0)
        for l in leaving where l.1.contains("(gave way)") { cutShort.insert(l.1 + NSStringFromRect(l.0)) }
        if drawnSpan.count == 2, now >= drawnSpan[0], now <= drawnSpan[1] {
          print(String(format: "DRAWN %.2f s%@", now, waiting ? " (waiting for its layout)" : ""))
          for l in labels { print("  label " + l.1.replacingOccurrences(of: "\n", with: " / ") + " " + NSStringFromRect(l.0)) }
          for l in leaving {
            print(String(format: "  leaving %@ %@ opacity %.2f", l.1.replacingOccurrences(of: "\n", with: " / "), NSStringFromRect(l.0), l.2))
          }
        }
        let kind = waiting ? "waiting" : "laid out"
        for i in labels.indices {
          for j in labels.indices where j > i && labels[i].0.insetBy(dx: 1, dy: 1).intersects(labels[j].0) {
            overlaps.append(String(format: "%.2f %@: %@ %@ over %@ %@", now, kind, labels[i].1, NSStringFromRect(labels[i].0), labels[j].1, NSStringFromRect(labels[j].0)))
          }
          for l in leaving where l.2 > 0.05 && labels[i].0.insetBy(dx: 1, dy: 1).intersects(l.0) {
            overlaps.append(String(format: "%.2f %@: %@ %@ over leaving %@ %@ (%.2f)", now, kind, labels[i].1, NSStringFromRect(labels[i].0), l.1, NSStringFromRect(l.0), l.2))
          }
        }
      }
      defer { PeakOverlay.drewLabels = nil }
      var time = 0.0
      var stamps: [Double] = []
      var maxLevel = 0
      var mostAbove = 0
      // The picture's frame after each picture: how often it was scaled, and how often only moved.
      var (frameWas, rescales, slides) = (view.pictureArea, 0, 0)
      // Time at each step of the labels' room, and layouts at a step with no label in the room above the picture.
      var stepTime = [Double](repeating: 0, count: LabelRoom.steps + 1)
      var lastTime = 0.0
      var frameChanges: [String] = []
      var (smaller, labelled, layoutTime, layouts) = (0, 0, 0.0, 0)
      // Labels that left, a copy fading where they were, while their peak's number went on: how many, how far it moved.
      var idsBefore: [Int: Int] = [:]
      var selfLeaving: [Int] = []
      func play(until t: TimeInterval) {
        while let due = queue.nextStart, due <= t + 0.001 {
          now = max(due, now)
          let turn = queue.start(now: now) { event in event.enter ? view.labelShows(event.label) : true }
          guard let start = turn.start, start.event.enter else { continue }
          let light = PeakSounds.light(enter: true, lasting: ping.finishes[start.version] / start.rate)
          _ = view.startWash(start.event.label, light)
        }
      }
      for k in 0..<CGImageSourceGetCount(source) {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, k, nil) as? [String: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
        defer { time += (gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double) ?? 0.1 }
        guard let image = CGImageSourceCreateImageAtIndex(source, k, nil), let snapshot = Snapshot(image) else { continue }
        if graph == nil { graph = Graph.find(on: snapshot) }
        if scale == nil, let graph { scale = GraphScale.read(graph, on: snapshot) }
        guard var scale else { continue }
        var known: GraphScale? = scale
        if let readDelay, let graph = Graph.find(on: snapshot) {
          let print = graph.labelPrint(on: snapshot)
          if reads[print] == nil || (reads[print]?.scale == nil && time - reads[print]!.at > 1) {
            var first = reads[print]?.at ?? time
            if held.count == 2, first >= held[0], first < held[1] { first = held[1] - (readDelay ?? 0) }
            reads[print] = (GraphScale.read(graph, on: snapshot), first)
          }
          known = reads[print].flatMap { time >= $0.at + readDelay ? $0.scale : nil }
          if let known { scale = known }
        }
        play(until: time)
        now = time
        hold.add(snapshot, at: start.addingTimeInterval(time), labels: known)
        // CHURN_AT: at that many seconds in, the peaks labelled and the line's tops without a label, with their levels.
        if let at = env["CHURN_AT"].flatMap(Double.init), time >= at, time < at + 0.6, let held = hold.state {
          let labelled = PeakHold.forLabels(held)
          func mhz(_ column: Int) -> Double { Double(scale.frequency(column: column, of: labelled.graph)) / 1e6 }
          print(String(format: "CHURN AT %.1f s: %d labelled", time, labelled.peaks.count))
          for peak in labelled.peaks.sorted(by: { ($0.level ?? -999) > ($1.level ?? -999) }) {
            print(String(format: "  labelled %.2f MHz %.2f dBm, row %d, #%d", mhz(peak.column), peak.level ?? .nan, peak.row, peak.number))
          }
          for top in PeakHold.unlabelled(in: labelled) {
            print(String(format: "  unlabelled %.2f MHz %.2f dBm, row %d", mhz(top.column), scale.level(atRow: Double(top.row)), top.row))
          }
        }
        view.show(image)
        let before = said.count
        let changes = view.showPeaks(
          hold.state, at: start.addingTimeInterval(time), waits: true, leavesWait: PeakSounds.leavesSound)
        for label in changes.left { view.startFade(label.id) }
        if let peaks = hold.state.map(PeakHold.forLabels)?.peaks {
          for gone in changes.left {
            guard let number = idsBefore.first(where: { $0.value == gone.id })?.key,
              let peak = peaks.first(where: { $0.number == number })
            else { continue }
            selfLeaving.append(abs(peak.column - gone.column))
          }
        }
        idsBefore = changes.ids
        queue.add(changes.entered.map { (ping, PeakSoundQueue.Event(label: $0, enter: true)) }, at: time)
        play(until: time)
        view.displayIfNeeded()
        _ = view.keptPeaks
        while view.labelsLayingOut {
          RunLoop.main.run(until: Date().addingTimeInterval(0.005))
          view.displayIfNeeded()
          _ = view.keptPeaks
        }
        stamps += Array(repeating: time, count: said.count - before)
        // CHURN_PICTURES=folder@100-106: a picture of the window after each picture of that stretch (several stretches
        // with commas: folder@100-106,200-201).
        if let asked = env["CHURN_PICTURES"], let at = asked.lastIndex(of: "@") {
          let spans = asked[asked.index(after: at)...].split(separator: ",").map {
            $0.split(separator: "-").compactMap { Double($0) }
          }
          if spans.contains(where: { $0.count == 2 && time >= $0[0] && time <= $0[1] }) {
            let url = URL(fileURLWithPath: String(asked[..<at])).appendingPathComponent(String(format: "%07.2f.png", time))
            // The labels' room made (`ScreenView.roomChanged` lays out again on the main queue): laid out with it, as the
            // window shows it, before its picture. Laid out on the spot, nothing else would run that.
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            // Each label leaving that the layout kept clear of, or that left within the last 2 s, as a dotted blue box
            // (a picture aid, not the app's drawing); and the labels whose nearer whole spot only a leaving label refused.
            let area = view.pictureArea
            let marks = recentTaken.filter { $0.0 >= time - 2 }.map(\.1)
            var picture = Showcase.picture(of: window)
            if let image = picture, !marks.isEmpty,
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            {
              context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
              context.scaleBy(x: CGFloat(image.width) / window.frame.width, y: CGFloat(image.height) / window.frame.height)
              context.setStrokeColor(CGColor(red: 0.1, green: 0.55, blue: 1, alpha: 1))
              context.setLineWidth(2)
              context.setLineDash(phase: 0, lengths: [6, 4])
              for r in marks {
                context.stroke(CGRect(x: area.minX + r.minX, y: area.maxY - r.maxY, width: r.width, height: r.height))
              }
              picture = context.makeImage()
            }
            Showcase.save(picture, url)
            var onlyLeaving: [String] = []
            if wasteEvery != nil, let p = lastProbe {
              var parts: [String] = []
              for i in p.places.indices where p.places[i].rect != .zero {
                let any = waste(p, i, above: false)
                let up = p.places[i].rect.maxY <= p.tops[i].y - p.gap + 0.5 ? waste(p, i, above: true) : nil
                guard let w = any ?? up else { continue }
                parts.append(String(format: "%@ %.2f (%.2f from its peak, the nearest clean spot %.2f", p.names[i], any?.waste ?? 0, w.reach, any?.nearest ?? w.reach) + (up.map { String(format: ", above %.2f at %.2f", $0.waste, $0.nearest) } ?? "") + ")")
              }
              print(String(format: "CHURN WASTE PICTURE %.2f s: ", time) + parts.joined(separator: "; "))
            }
            if let p = lastProbe {
              // The labels over the left panel, in the room above the picture: the panel is the words' box at the
              // picture's corner (`PeakLabels.panel`).
              if let panel = p.words.first(where: { $0.minX == 0 && $0.minY <= 0 }) {
                let over = p.places.indices.filter { p.places[$0].rect != .zero && p.places[$0].rect.minX < panel.maxX }
                print(String(format: "CHURN PANEL PICTURE %.2f s: ", time) + over.map { p.names[$0] }.joined(separator: "; "))
              }
              for i in p.places.indices where p.places[i].rect != .zero && p.places[i].arrowStart != nil {
                guard let miss = tipMiss(p.tops[i], p.trace) else { continue }
                let rightmost = p.places.indices.filter { p.places[$0].rect != .zero }.allSatisfy { p.tops[$0].x <= p.tops[i].x }
                print(String(format: "CHURN TIP %.2f s: %@ arrow to (%.0f, %.0f), the nearest tip (%.0f, %.0f), off %.1f%@%@", time, p.names[i], p.tops[i].x, p.tops[i].y, miss.tip.x, miss.tip.y, miss.off, miss.off > 4 ? " MISS" : "", rightmost ? ", the rightmost" : ""))
              }
              for t in p.taken {
                guard let arrow = t.arrow, let miss = tipMiss(arrow.to, p.trace) else { continue }
                print(String(format: "CHURN TIP %.2f s: leaving, arrow to (%.0f, %.0f), the nearest tip (%.0f, %.0f), off %.1f", time, arrow.to.x, arrow.to.y, miss.tip.x, miss.tip.y, miss.off))
              }
              let leavingReasons: Set<String> = [
                "over a leaving label", "a leaving label's arrow through it", "arrow through a leaving label",
                "arrow across a leaving label's arrow", "arrow across a leaving label's peak in the held line",
              ]
              for i in p.places.indices where p.places[i].rect != .zero && i < p.wholes.count {
                let (rect, top, whole) = (p.places[i].rect, p.tops[i], p.wholes[i])
                let reach = PeakLabels.reach(rect, to: top)
                let smaller = i < p.forms.count && p.forms[i] != .full
                guard smaller || reach > PeakLabels.nearHeights * rect.height else { continue }
                let step = max(4, p.gap / 2)
                var found = false
                var y = max(p.bounds.minY, top.y - reach - whole.height)
                search: while y <= min(p.bounds.maxY - whole.height, top.y + reach) {
                  var x = max(p.bounds.minX, top.x - reach - whole.width)
                  while x <= min(p.bounds.maxX - whole.width, top.x + reach) {
                    let spot = CGRect(x: x, y: y, width: whole.width, height: whole.height)
                    x += step
                    guard smaller || PeakLabels.reach(spot, to: top) < reach - whole.height / 2 else { continue }
                    let why = Set(PeakLabels.refusals(
                      i, rect: spot, tops: p.tops, places: p.places, names: p.names, taken: p.taken, within: p.bounds,
                      words: p.words, trace: p.trace, others: p.others, gap: p.gap))
                    if !why.isEmpty, why.isSubset(of: leavingReasons) {
                      found = true
                      break search
                    }
                  }
                  y += step
                }
                if found { onlyLeaving.append(p.names[i]) }
              }
            }
            print(String(format: "CHURN PICTURE %.2f s: room step %d, the picture at %@ in a view of %@; leaving marked %d; nearer whole spot refused only by a leaving label: %d", time, view.labelRoomLevel, NSStringFromRect(view.pictureArea), NSStringFromRect(view.bounds), marks.count, onlyLeaving.count) + " " + onlyLeaving.joined(separator: ", "))
          }
        }
        maxLevel = max(maxLevel, view.labelRoomLevel)
        mostAbove = max(mostAbove, view.labelsAbove)
        stepTime[min(view.labelRoomLevel, LabelRoom.steps)] += time - lastTime
        lastTime = time
        let frame = view.pictureArea
        if abs(frame.width - frameWas.width) > 0.5 { rescales += 1 } else if abs(frame.minY - frameWas.minY) > 0.5 { slides += 1 }
        if frame != frameWas { frameChanges.append(String(format: "%.1f s step %d", time, view.labelRoomLevel)) }
        frameWas = frame
        let (forms, took) = view.lastForms
        labelled += forms.count
        smaller += forms.filter { $0 != .full }.count
        if let took {
          layoutTime += took
          layouts += 1
        }
      }
      let moves = said.indices.filter { said[$0].contains(" moved ") }
      let quiet = moves.filter { said[$0].contains("nothing else changed") }
      let back = moves.filter { said[$0].contains("back to where it was") }
      // A return that grows the label back (a bigger form than it left) isn't needless: rule 7 lets a label move to
      // become whole, and rule 1 is whole first (the flight recorder's "form compact → full").
      func grewBack(_ line: String) -> Bool {
        let order = ["tag": 0, "unit": 1, "compact": 2, "full": 3]
        guard let range = line.range(of: "form ") else { return false }
        let words = line[range.upperBound...].split(separator: " ", maxSplits: 3)
        guard words.count >= 3, words[1] == "→", let from = order[String(words[0])],
          let to = order[String(words[2]).trimmingCharacters(in: .punctuationCharacters)]
        else { return false }
        return to > from
      }
      let clean = moves.filter { said[$0].contains("the spot it left was still clean") }
      let needless = back.filter {
        clean.contains($0) && !said[$0].contains("came right by its peak") && !grewBack(said[$0])
      }
      var reasons: [String: Int] = [:]
      for k in quiet {
        let why = said[k].components(separatedBy: "laid out again for ").dropFirst().first?
          .components(separatedBy: "; ").first ?? "?"
        reasons[why, default: 0] += 1
      }
      print("CHURN drawings waiting for their layout: \(LabelFlight.waitingDrawings)")
      print("CHURN WAITING ARROWS drawn waiting for their layout, the arrow otherwise than the drawing before: at the same box (a flicker) \(waitingFlickers), the box moved too \(waitingMoved)")
      (waitingFlickers, waitingMoved, last) = (0, 0, [:])
      print("CHURN layouts with an arrow under a label's corner: \(cornerLayouts), labels \(cornered.sorted())")
      print("CHURN faults \(faults) in \(probed) layouts, layouts with a label over 4 heights from its peak \(farLayouts), with one above the picture \(aboveLayouts); the picture rescaled or moved for the labels' room \(view.labelRoomChanges) times, at most step \(maxLevel)")
      print(String(format: "CHURN labels in layouts %d: below their peak %d, over the held line %d, over 4 heights from their peak %d; the picture rescaled %d times (%.2f a minute), only moved %d times, in %.0f s", shownLabels, belowLabels, traceLabels, farLabels, rescales, Double(rescales) / max(time, 1) * 60, slides, time))
      print("CHURN the picture's changes: " + frameChanges.joined(separator: ", "))
      print("CHURN far only for labels leaving \(farForLeaving), labels leaving cut short \(cutShort.count)")
      print(String(format: "CHURN arrows %d, ending over a gap off the held line %d, the most %.0f points; aims refused %d", arrows, offLine, worstOff, PeakLabels.aimsRefused))
      print("CHURN AIM rightmost: arrows \(aimTally[0].arrows), at the middle \(aimTally[0].middle), off the line \(aimTally[0].offLine), off its tip \(aimTally[0].missed); others: arrows \(aimTally[1].arrows), at the middle \(aimTally[1].middle), off the line \(aimTally[1].offLine), off its tip \(aimTally[1].missed)")
      aimTally = [(0, 0, 0, 0), (0, 0, 0, 0)]
      print("CHURN CROSSED pairs crossing \(crossedPairs), in reversed order \(reversedPairs)")
      (crossedPairs, reversedPairs) = (0, 0)
      if wasteEvery != nil {
        print(String(format: "CHURN WASTE samples %d, labels %d, wasted %.1f heights in all, %.1f with only spots above for a label above; over 2 heights %d, %d above; the most %.1f", wasteTally.samples, wasteTally.labels, wasteTally.wasted, wasteTally.wastedAbove, wasteTally.over2, wasteTally.over2Above, wasteTally.most))
        print(String(format: "CHURN WASTE BY SIDE wasted %.1f heights in all, over 2 heights %d", sideTally.wasted, sideTally.over2))
        wasteTally = (0, 0, 0, 0, 0, 0, 0)
        sideTally = (0, 0)
        lastWaste = -Double.infinity
      }
      print("CHURN PANEL labels over the left panel \(panelLabels), in \(panelLayouts) layouts")
      print(String(format: "CHURN MOVED AFTER labels moved further from their peaks after the layout %d, %.1f heights in all, the most %.1f; arrows %.0f heights in all", aimMoved, aimFurther, aimMost, arrowHeights))
      (aimMoved, aimFurther, aimMost, arrowHeights) = (0, 0, 0, 0)
      PeakLabels.aimsRefused = 0
      (arrows, offLine, worstOff) = (0, 0, 0)
      farForLeaving = 0
      print(String(format: "CHURN ROOM %@: shrinks %d, slides %d, seconds at steps 0-3: %@; layouts at a step with no label above the picture %d; the most room above the labels took %d pixels (a GIF's)", url.lastPathComponent, rescales, slides, stepTime.map { String(format: "%.0f", $0) }.joined(separator: "/"), emptyBand, mostAbove))
      emptyBand = 0
      print(String(format: "CHURN TABLE %@: labels %d, above %d, below near %d, below far %d, on the trace %d, smaller %d, rescales %d, faults %d", url.lastPathComponent, shownLabels, aboveLabels, belowNear, belowFar, onTrace, smaller, rescales, faults))
      print("CHURN labels below and far, by 10 s: " + farTimes.keys.sorted().map { "\($0): \(farTimes[$0]!)" }.joined(separator: ", "))
      farTimes = [:]
      print("CHURN layouts by labels away from their peaks: " + awayCounts.keys.sorted().map { "\($0): \(awayCounts[$0]!)" }.joined(separator: ", "))
      (aboveLabels, belowNear, belowFar, onTrace) = (0, 0, 0, 0)
      awayCounts = [:]
      print("CHURN GAP labels right on their peak \(touchGaps.reduce(0, +)), by gaps to 1.15/1.3/1.6/2/2.5/over: "
        + touchGaps.map(String.init).joined(separator: "/") + String(format: "; the most %.2f", touchMost)
        + "; placed or moved there: " + touchMoved.map(String.init).joined(separator: "/") + "; wider: " + touchWide.joined(separator: ", "))
      (touchGaps, touchMoved, touchMost, touchWide, touchLast) = ([Int](repeating: 0, count: 6), [Int](repeating: 0, count: 6), 0, [], [:])
      let swaps = said.filter { $0.contains(" hides and ") }.count
      let hides = said.filter { $0.contains(" hides: ") }.count
      let reusedWrong = said.filter { $0.contains("unlabelled top by") }.count
      print("CHURN swaps at the count (hides and shows) \(swaps), hides \(hides), layouts for an unlabelled top by a label \(reusedWrong)")
      print("CHURN labels leaving while their number went on: \(selfLeaving.count), moved \(selfLeaving.sorted()) columns")
      print(
        "CHURN \(url.lastPathComponent): \(moves.count) moves, \(quiet.count) with nothing else changed, \(back.count) out and back, \(clean.count) off a clean spot; \(smaller) of \(labelled) labels drawn smaller; \(layouts) layouts, \(String(format: "%.0f", layoutTime / Double(max(1, layouts)) * 1000)) ms each")
      for (why, n) in reasons.sorted(by: { $0.value > $1.value }) { print("  \(n) laid out again for \(why)") }
      // CPU per window layout, as the layouts' comparison counted it: the median, p95, max and total, in ms.
      let sortedCPU = cpu.sorted()
      func cpuAt(_ q: Double) -> Double {
        sortedCPU.isEmpty ? 0 : sortedCPU[min(sortedCPU.count - 1, Int(Double(sortedCPU.count) * q))]
      }
      print(
        String(
          format: "CHURN CPU %@: layouts=%d cpuMedian=%.2f cpuP95=%.2f cpuMax=%.1f cpuTotal=%.0f", url.lastPathComponent,
          cpu.count, cpuAt(0.5), cpuAt(0.95), sortedCPU.last ?? 0, cpu.reduce(0, +)))
      print("CHURN drawings with labels over each other or over one leaving: \(overlaps.count)")
      for line in overlaps.prefix(40) { print("  " + line.replacingOccurrences(of: "\n", with: " ")) }
      if scoring {
        let sorted = cpu.sorted()
        func at(_ q: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * q))] }
        let backClean = needless.count
        var score = "CHURN SCORE engine=\(PeakLabels.engine.rawValue) file=\(url.lastPathComponent) width=\(width)"
        score += " height=\(env["CHURN_HEIGHT"] ?? "-") room=\(PeakOverlay.roomAbove ? "on" : "off")"
        score += " layouts=\(probed) labels=\(seen) faults=\(faults)"
        score += " below=\(below) overLine=\(overLine) far=\(far) farNearFree=\(farFree) farNearFreeZoned=\(farFreeZoned)"
        score += " pictureLabels=\(labelled) smaller=\(smaller) moves=\(moves.count) quiet=\(quiet.count) back=\(back.count)"
        score += " backClean=\(backClean) offClean=\(clean.count) rescales=\(view.labelRoomChanges)"
        score += " rescaled=\(rescales) slid=\(slides) maxStep=\(maxLevel)"
        score += " corners=\(cornerLayouts) drawnOver=\(overlaps.count) wholeFirst=\(wholeFirst) closeArrows=\(closeArrows)"
        score += " seconds=\(Int(time)) cpuLayouts=\(cpu.count)"
        let wall = layoutTime / Double(max(1, layouts)) * 1000
        score += String(
          format: " cpuMedian=%.2f cpuP95=%.2f cpuMax=%.1f cpuTotal=%.0f wallMean=%.2f", at(0.5), at(0.95),
          sorted.last ?? 0, cpu.reduce(0, +), wall)
        print(score)
      }
      (shownLabels, belowLabels, traceLabels, farLabels) = (0, 0, 0, 0)
      (faults, farLayouts, aboveLayouts, probed, cornerLayouts) = (0, 0, 0, 0, 0)
      if let out = env["CHURN_SCENES"] {
        try (["time labels smaller below overLine far farNearFree above belowNear belowFar onTrace cpuMs corners closeArrows"] + sceneRows).joined(separator: "\n")
          .write(toFile: out, atomically: true, encoding: .utf8)
        sceneRows = []
      }
      if let out = env["CHURN_LAYOUTS"] {
        try dump.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        dump = []
      }
      if let out = env["CHURN_LOG"] {
        let lines = said.indices.map { String(format: "%7.2f %@", stamps[$0], said[$0]) }
        try lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
      }
      if scoring { continue }
      XCTAssertEqual(quiet.count, 0, "\(url.lastPathComponent): moves with nothing new")
      // Back where it was a few seconds ago from a spot still clean: a label went to make room, and needn't have.
      XCTAssertEqual(needless.count, 0, "\(url.lastPathComponent): out and back off a clean spot")
    }
  }
}
