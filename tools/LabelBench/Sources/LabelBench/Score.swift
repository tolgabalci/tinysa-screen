import CoreGraphics
import Foundation

/// Each label's history, for its moves: where it was the picture before, and its moves out still open.
struct Track {
  var before: [Int: (rect: CGRect, t: Double)] = [:]
  var out: [Int: (from: CGRect, t: Double)] = [:]
  var numbersBefore = Set<Int>()
  var why: [Int: String] = [:]
}

struct Tally {
  var pictures = 0
  var reused = 0
  var layouts = 0
  /// Per layout computed, in ms, by labels count.
  var cpu: [Double] = []
  var wall: [Double] = []
  var labelPictures = 0
  var smaller = 0
  var smallerByForm = [0, 0, 0, 0]
  /// Smaller labels that had a whole spot anywhere with the others where they were (with `check`).
  var smallerChecked = 0
  var smallerHadWhole = 0
  var missing = 0
  /// Faults as the labels replay counts them (no margin), and against the layout's own margin.
  var overlap = 0
  var crossing = 0
  var behind = 0
  var overLeaving = 0
  var badSpot = 0
  var marginOnly = 0
  /// Distance from a label's box to its peak's top, in its whole form's heights, a label-picture each.
  var reach: [Double] = []
  var arrows = 0
  /// Labels away from their peak (an arrow) while a spot right by it, no arrow, was clean in the same or a bigger form.
  var farWhileNearFree = 0
  /// Labels more than 2 heights away while a spot within 1 height was clean, the same form.
  var farWhileCloseFree = 0
  var moves = 0
  var movesQuiet = 0
  var outAndBack = 0
  var movedOffClean = 0
  /// Faults, and labels away while a spot right by the peak was free, on pictures that reused the last layout (the
  /// window's `LabelMemory.reused`): the reuse rule's, not the method's.
  var reusedFaults = 0
  var reusedFarNearFree = 0
  /// Labels moved more than their height to a spot further from their peak while their own spot still kept its own
  /// rules (pushed for another label), and computed layouts that pushed 3 or more (the owner's "shove the crowd").
  var pushed = 0
  var shoves = 0
  /// The distance fault as the reviewer's 4f5f84e2 has it: a clean spot within 2 heights that's in no other peak's near
  /// zone (`PeakLabels.nearZone`, the room that peak's own whole label needs near it).
  var farZoned = 0
  /// Labels pressed for room at the top: whose whole label doesn't fit right above the peak under the graph's top, drawn
  /// smaller or further than 2 heights (the reference level a division up would help: the owner's requirement 5).
  var pressedAtTop = 0
  /// Pictures with a row (4 or more labels side by side at one height, each against the next), and the labels in rows.
  var rowPictures = 0
  var rowLabels = 0

  mutating func layout(cpu: Double, wall: Double, labels: Int) {
    layouts += 1
    self.cpu.append(cpu)
    self.wall.append(wall)
  }

  mutating func add(_ o: Tally) {
    pictures += o.pictures
    reused += o.reused
    layouts += o.layouts
    cpu += o.cpu
    wall += o.wall
    labelPictures += o.labelPictures
    smaller += o.smaller
    for k in 0..<4 { smallerByForm[k] += o.smallerByForm[k] }
    smallerChecked += o.smallerChecked
    smallerHadWhole += o.smallerHadWhole
    missing += o.missing
    overlap += o.overlap
    crossing += o.crossing
    behind += o.behind
    overLeaving += o.overLeaving
    badSpot += o.badSpot
    marginOnly += o.marginOnly
    reach += o.reach
    arrows += o.arrows
    farWhileNearFree += o.farWhileNearFree
    farWhileCloseFree += o.farWhileCloseFree
    moves += o.moves
    movesQuiet += o.movesQuiet
    outAndBack += o.outAndBack
    movedOffClean += o.movedOffClean
    reusedFaults += o.reusedFaults
    reusedFarNearFree += o.reusedFarNearFree
    rowPictures += o.rowPictures
    rowLabels += o.rowLabels
    pushed += o.pushed
    shoves += o.shoves
    farZoned += o.farZoned
    pressedAtTop += o.pressedAtTop
  }

  var faults: Int { overlap + crossing + behind + overLeaving + badSpot + missing }

  var json: [String: Any] {
    [
      "pictures": pictures, "reused": reused, "layouts": layouts, "cpu": cpu, "wall": wall, "labelPictures": labelPictures,
      "smaller": smaller, "smallerByForm": smallerByForm, "smallerChecked": smallerChecked,
      "smallerHadWhole": smallerHadWhole, "missing": missing, "overlap": overlap, "crossing": crossing, "behind": behind,
      "overLeaving": overLeaving, "badSpot": badSpot, "marginOnly": marginOnly, "reach": reach, "arrows": arrows,
      "farWhileNearFree": farWhileNearFree, "farWhileCloseFree": farWhileCloseFree, "moves": moves,
      "movesQuiet": movesQuiet, "outAndBack": outAndBack, "movedOffClean": movedOffClean,
      "reusedFaults": reusedFaults, "reusedFarNearFree": reusedFarNearFree, "rowPictures": rowPictures,
      "rowLabels": rowLabels, "pushed": pushed, "shoves": shoves, "farZoned": farZoned, "pressedAtTop": pressedAtTop,
    ]
  }

  static func quantile(_ values: [Double], _ q: Double) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * q).rounded()))]
  }

  var line: String {
    String(
      format:
        "layouts %d (reused %d) | cpu ms med %.2f p95 %.2f max %.1f | wall max %.1f | faults %d (overlap %d cross %d behind %d leaving %d spot %d missing %d; margin %d) | smaller %d [%d/%d/%d]%@ | reach med %.2f p95 %.2f h, arrows %.0f%% | far-near-free %d, far-2h-near-free %d | moves %d (quiet %d, off-clean %d), out-back %d",
      layouts, reused, Self.quantile(cpu, 0.5), Self.quantile(cpu, 0.95), cpu.max() ?? 0, wall.max() ?? 0, faults, overlap,
      crossing, behind, overLeaving, badSpot, missing, marginOnly, smaller, smallerByForm[1], smallerByForm[2],
      smallerByForm[3], smallerChecked > 0 ? " (had whole \(smallerHadWhole)/\(smallerChecked))" : "",
      Self.quantile(reach, 0.5), Self.quantile(reach, 0.95),
      100 * Double(arrows) / Double(max(1, labelPictures)), farWhileNearFree, farWhileCloseFree, moves, movesQuiet,
      movedOffClean, outAndBack)
  }
}

enum Score {
  static let traceJumps = ProcessInfo.processInfo.environment["BENCH_JUMPS"] != nil
  static func picture(
    _ scene: Scene, placed: [Placed], taken: [Rules.Taken], gap: CGFloat, margin: CGFloat, check: Bool, near: Bool,
    reused: Bool = false, track: inout Track, tally: inout Tally
  ) {
    if reused {
      // Scored on its own: what the window shows when it reuses a layout.
      var other = Tally()
      var t = track
      picture(scene, placed: placed, taken: taken, gap: gap, margin: margin, check: false, near: near, track: &t, tally: &other)
      tally.reusedFaults += other.faults
      tally.reusedFarNearFree += other.farWhileNearFree
      tally.labelPictures += other.labelPictures
      tally.smaller += other.smaller
      for k in 0..<4 { tally.smallerByForm[k] += other.smallerByForm[k] }
      tally.reach += other.reach
      tally.arrows += other.arrows
      tally.moves += other.moves
      tally.movesQuiet += other.movesQuiet
      tally.outAndBack += other.outAndBack
      tally.movedOffClean += other.movedOffClean
      tally.rowPictures += other.rowPictures
      tally.rowLabels += other.rowLabels
      tally.pressedAtTop += other.pressedAtTop
      track = t
      return
    }
    let tops = scene.tops
    let n = scene.peaks.count
    let line = Rules.Line(scene.trace, within: scene.bounds, words: scene.words)
    let spots = placed.map { Rules.Spot(rect: $0.rect, start: $0.start, cost: 0) }
    tally.labelPictures += n
    var bad = Set<Int>()
    for i in 0..<n {
      let p = placed[i]
      let size = scene.peaks[i].sizes[p.form]
      if p.rect == .zero || abs(p.rect.width - size.width) > 0.5 || abs(p.rect.height - size.height) > 0.5 {
        tally.missing += 1
        bad.insert(i)
        continue
      }
      // Its own rules: inside, off every top and word, a right arrow or none.
      if let s = Rules.spot(p.rect, for: i, tops: tops, within: scene.bounds, gap: gap, line: line, others: scene.others) {
        if (s.start == nil) != (p.start == nil)
          || (s.start != nil && hypot(s.start!.x - p.start!.x, s.start!.y - p.start!.y) > 0.5)
        {
          tally.badSpot += 1
          bad.insert(i)
        }
      } else {
        tally.badSpot += 1
        bad.insert(i)
      }
      if !taken.allSatisfy({ $0.clear(of: p.rect, start: p.start, top: tops[i], margin: margin) }) {
        tally.overLeaving += 1
        bad.insert(i)
      }
      if p.form > 0 {
        tally.smaller += 1
        tally.smallerByForm[p.form] += 1
      }
      if p.start != nil { tally.arrows += 1 }
      tally.reach.append(Double(Rules.reach(p.rect, to: tops[i]) / max(1, scene.peaks[i].sizes[0].height)))
    }
    for i in 0..<n where !bad.contains(i) {
      for j in (i + 1)..<max(i + 1, n) where !bad.contains(j) {
        let (a, b) = (placed[i], placed[j])
        var fault = false
        if a.rect.intersects(b.rect) {
          tally.overlap += 1
          fault = true
        }
        if let s = a.start, let t = b.start, Rules.intersects(s, tops[i], t, tops[j]) {
          tally.crossing += 1
          fault = true
        }
        if let s = a.start, Rules.crosses(s, tops[i], b.rect) {
          tally.behind += 1
          fault = true
        }
        if let t = b.start, Rules.crosses(t, tops[j], a.rect) {
          tally.behind += 1
          fault = true
        }
        if !fault, !Rules.apart(spots[i], tops[i], spots[j], tops[j], margin: margin) { tally.marginOnly += 1 }
      }
    }
    // A spot for label i in form f, clean by every rule with the others where they are.
    func clean(_ i: Int, _ rect: CGRect) -> Rules.Spot? {
      guard let s = Rules.spot(rect, for: i, tops: tops, within: scene.bounds, gap: gap, line: line, others: scene.others),
        taken.allSatisfy({ $0.clear(of: s.rect, start: s.start, top: tops[i], margin: margin) })
      else { return nil }
      for j in 0..<n where j != i && placed[j].rect != .zero {
        if !Rules.apart(s, tops[i], spots[j], tops[j], margin: margin) { return nil }
      }
      return s
    }
    if near {
      for i in 0..<n where !bad.contains(i) {
        let p = placed[i]
        let top = tops[i]
        // Away with an arrow: a spot right by its peak, with no arrow, clean in its form or a bigger one?
        if p.start != nil {
          var found = false
          search: for f in 0...p.form {
            let size = scene.peaks[i].sizes[f]
            let (w, h) = (size.width, size.height)
            // Right above, the peak under it, touching; beside, level with its top.
            var x = top.x - w + gap
            while x <= top.x - gap {
              for bottom in stride(from: top.y - gap, through: top.y - gap * 2.5, by: -2) {
                if let s = clean(i, CGRect(x: x, y: bottom - h, width: w, height: h)), s.start == nil {
                  found = true
                  break search
                }
              }
              x += 2
            }
            for side in [CGFloat(1), -1] {
              for across in stride(from: gap, through: gap * 2.5, by: 2) {
                for midY in stride(from: top.y - h / 2 + gap, through: top.y + h / 2 - gap, by: 2) {
                  let x = side > 0 ? top.x + across : top.x - across - w
                  if let s = clean(i, CGRect(x: x, y: midY - h / 2, width: w, height: h)), s.start == nil {
                    found = true
                    break search
                  }
                }
              }
            }
          }
          if found { tally.farWhileNearFree += 1 }
        }
        // The owner's distance fault (requirement 2, as `PeakLabels.nearWhereFree` has it): further than 2 of its heights
        // from its peak while a spot of its form within 2 heights was clean with the others where they are.
        let size = p.rect.size
        let hh = size.height
        if Rules.reach(p.rect, to: top) > 2 * hh {
          var found = false
          var foundZoned = false
          let zones = (0..<n).filter { $0 != i }.map { j -> CGRect in
            let w = scene.peaks[j].sizes[0]
            let near = 2 * w.height
            return CGRect(x: tops[j].x - near - w.width, y: tops[j].y - near - w.height, width: 2 * (near + w.width), height: 2 * (near + w.height))
          }
          search: for y in stride(from: max(scene.bounds.minY, top.y - 2 * hh - hh), through: min(scene.bounds.maxY - hh, top.y + 2 * hh), by: 4) {
            for x in stride(from: max(scene.bounds.minX, top.x - 2 * hh - size.width), through: min(scene.bounds.maxX - size.width, top.x + 2 * hh), by: 4) {
              let rect = CGRect(x: x, y: y, width: size.width, height: hh)
              guard Rules.reach(rect, to: top) <= 2 * hh else { continue }
              if found && zones.contains(where: { $0.intersects(rect) }) { continue }
              if clean(i, rect) != nil {
                found = true
                if !zones.contains(where: { $0.intersects(rect) }) {
                  foundZoned = true
                  break search
                }
              }
            }
          }
          if foundZoned { tally.farZoned += 1 }
          if found { tally.farWhileCloseFree += 1 }
        }
      }
    }
    if check {
      for i in 0..<n where !bad.contains(i) && placed[i].form > 0 {
        tally.smallerChecked += 1
        let size = scene.peaks[i].sizes[0]
        var found = false
        search: for y in stride(from: scene.bounds.minY, through: scene.bounds.maxY - size.height, by: 4) {
          for x in stride(from: scene.bounds.minX, through: scene.bounds.maxX - size.width, by: 4) {
            if clean(i, CGRect(x: x, y: y, width: size.width, height: size.height)) != nil {
              found = true
              break search
            }
          }
        }
        if found { tally.smallerHadWhole += 1 }
      }
    }
    // Rows: 4 or more labels side by side at one height, each against the next.
    do {
      let byHeight = Dictionary(grouping: placed.indices.filter { placed[$0].rect != .zero }) {
        Int((placed[$0].rect.minY * 2).rounded())
      }
      var inRows = 0
      for (_, members) in byHeight where members.count >= 4 {
        let across = members.sorted { placed[$0].rect.minX < placed[$1].rect.minX }
        var run = 1
        for (a, b) in zip(across, across.dropFirst()) {
          if placed[b].rect.minX - placed[a].rect.maxX <= gap {
            run += 1
          } else {
            if run >= 4 { inRows += run }
            run = 1
          }
        }
        if run >= 4 { inRows += run }
      }
      if inRows > 0 {
        tally.rowPictures += 1
        tally.rowLabels += inRows
      }
    }
    // Moves: more than its height from where it was the picture before; quiet with no label new or gone; off a spot
    // still clean; out and back within 2 s.
    let numbers = scene.peaks.map(\.number)
    let quiet = Set(numbers) == track.numbersBefore
    var pushedNow = 0
    defer {
      tally.pushed += pushedNow
      if pushedNow >= 3 { tally.shoves += 1 }
    }
    for i in 0..<n where placed[i].rect != .zero {
      let whole = scene.peaks[i].sizes[0]
      guard tops[i].y - gap - whole.height < scene.bounds.minY else { continue }
      if placed[i].form > 0 { tally.pressedAtTop += 1 }
    }
    for (i, number) in numbers.enumerated() where placed[i].rect != .zero {
      let rect = placed[i].rect
      if let (from, t) = track.out[number] {
        if hypot(rect.midX - from.midX, rect.midY - from.midY) < rect.height / 2 {
          tally.outAndBack += 1
          if Score.traceJumps {
            print(String(format: "  JUMP %d out at %.1f back at %.1f (%@)", number, t, scene.t, track.why[number] ?? ""))
          }
          track.out[number] = nil
        } else if scene.t - t > 2 {
          track.out[number] = nil
        }
      }
      if let was = track.before[number], hypot(rect.midX - was.rect.midX, rect.midY - was.rect.midY) > rect.height {
        tally.moves += 1
        if Rules.reach(rect, to: tops[i]) > Rules.reach(was.rect, to: tops[i]) + rect.height / 2,
          was.rect.size == rect.size,
          Rules.spot(was.rect, for: i, tops: tops, within: scene.bounds, gap: gap, line: line, others: scene.others) != nil
        {
          pushedNow += 1
        }
        if quiet { tally.movesQuiet += 1 }
        if was.rect.size == rect.size {
          let start = Rules.leaving(was.rect, to: tops[i])?.from
          let wasSpot = Rules.spot(was.rect, for: i, tops: tops, within: scene.bounds, gap: gap, line: line, others: scene.others)
          if let wasSpot, clean(i, was.rect) != nil || (start != nil && wasSpot.start != nil && clean(i, was.rect) != nil) {
            tally.movedOffClean += 1
          }
        }
        track.out[number] = (was.rect, scene.t)
        if Score.traceJumps {
          let came = Set(numbers).subtracting(track.numbersBefore).sorted()
          let went = track.numbersBefore.subtracting(numbers).sorted()
          track.why[number] = "came \(came) went \(went) leaving \(taken.count)"
        }
      }
      track.before[number] = (rect, scene.t)
    }
    track.numbersBefore = Set(numbers)
  }
}
