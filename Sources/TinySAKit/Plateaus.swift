import Foundation

/// Wideband signals on the held line: a Wi-Fi channel, a wide FSK or LoRa signal, a drifting carrier, each a block
/// with a flat top, found apart from the peak finder so the side list can give it one row at its centre with its
/// width ("5.775 GHz  78 MHz"). The screen's labels don't change. Thresholds come from the rule's Minimum height
/// (MH), the column and the RBW, so they follow the span and the signal.
///
/// Levels are the graph's rows, as `PeakHold.State.rows` has them: one a column from the graph's left, row 0 at the
/// top, nil where nothing was seen.
public enum Plateaus {
  /// Tests' view of the finder's steps.
  nonisolated(unsafe) static var trace: ((String) -> Void)?

  /// A block on the held line.
  public struct Plateau: Equatable, Sendable {
    /// Kept while its extent overlaps the one before by half of the smaller (`Tracker`).
    public var number: Int
    /// Its edges, in columns from the graph's left, where the held line crosses MH under its top, to a tenth of a
    /// column. The centre is between them.
    public var left: Double
    public var right: Double
    /// Its typical top, as a row (`top`), and its highest column's row, which is ripple.
    public var top: Double
    public var highest: Int
    /// Cut by the graph's left or right edge: its width is at least what shows ("≥ 40 MHz").
    public var cutLeft = false
    public var cutRight = false
    /// Narrow signals standing MH over it (a carrier, a Bluetooth hop, a spur): their columns. Each keeps a row of its
    /// own, and its level is left out of the block's.
    public var spikes: [Int] = []
    /// No dip or step between two halves that could each be a channel: it may be two channels side by side.
    public var maybeTwo = false
    /// Its live sweeps never lit more than a fifth of it over 30 sweeps: a hopper's channels or a sweep's slices built
    /// it up, not one wide signal.
    public var builtUp = false
    /// The most of it one of its latest 30 sweeps lit (first lit column to last, over its width), and the share of
    /// those sweeps that lit any of it. A carrier a few RBWs wide or more fills it sweep after sweep (LTE, 93 % to all
    /// of them), a bursty one like Wi-Fi lights it often (32 % to 80 %), and a strong narrow signal, a hop caught in a
    /// sweep or two, fills its shape and goes (5 % and 7 % in recordings of a UHF RFID reader).
    public var filled = 0.0
    public var litShare = 0.0
    /// Sweeps it has kept its number (`Tracker`): its row opens once it has been there `Tracker.settled` sweeps, the
    /// evidence any signal's row opens on.
    public var age = 0

    public init(number: Int = 0, left: Double, right: Double, top: Double, highest: Int) {
      self.number = number
      self.left = left
      self.right = right
      self.top = top
      self.highest = highest
    }

    public var centre: Double { (left + right) / 2 }
    public var width: Double { right - left }
    public var cut: Bool { cutLeft || cutRight }
    /// It has kept its number long enough for a row of its own.
    public var settled: Bool { age >= Tracker.settled }

    /// Whether `column` is inside it.
    public func covers(_ column: Int) -> Bool { Double(column) >= left - 0.5 && Double(column) <= right + 0.5 }

    /// Whether its signal was in a sweep (`live`, the sweep's own rows): on at least `reach` columns side by side
    /// anywhere inside it, MH (`minimum` rows) over the sweep's floor. A swept analyzer catches only the slice of the
    /// block it's passing as a burst comes, so any part counts.
    public func seen(live: [Int?], liveFloor: Int, minimum: Int, reach: Int) -> Bool {
      let lo = max(0, Int(left.rounded(.up)))
      let hi = min(live.count - 1, Int(right.rounded(.down)))
      guard lo <= hi else { return false }
      var run = 0
      for c in lo...hi {
        if let row = live[c], liveFloor - row >= minimum {
          run += 1
          if run >= max(1, reach) { return true }
        } else {
          run = 0
        }
      }
      return false
    }

    /// How far two plateaus' extents overlap, as a share of the smaller.
    public func overlap(_ other: Plateau) -> Double {
      let shared = min(right, other.right) - max(left, other.left)
      let smaller = min(width, other.width)
      guard shared > 0, smaller > 0 else { return 0 }
      return shared / smaller
    }
  }

  /// The thresholds, from MH in rows and the RBW in columns (nil where not known).
  public struct Rule: Equatable, Sendable {
    public var minimum: Int
    public var rbwColumns: Double?

    public init(minimum: Int, rbwColumns: Double? = nil) {
      self.minimum = minimum
      self.rbwColumns = rbwColumns
    }

    /// Spikes stand MH over the levels this many columns away: a carrier's width, about one RBW, two at least.
    var reach: Int { max(2, Int((rbwColumns ?? 0).rounded(.up))) }
    /// A block is at least this wide at MH/2 under its top: four columns, or three RBWs, as a carrier shows about one.
    var wide: Double { max(4, 3 * (rbwColumns ?? 0)) }
    var half: Double { Double(minimum) / 2 }
  }

  /// The blocks on `held` (the hold's rows), whose floor is the row `floor`. A run of columns too wide and flat to
  /// be a carrier, but which is a comb of regular dips (a hopper's channels filling in), isn't one: `combs` has it.
  /// `keep`: plateaus found before, whose extents keep a narrower block one until it's under 2/3 of the width
  /// (hysteresis).
  public static func find(held: [Int?], floor: Int, rule: Rule, keep: [Plateau] = []) -> [Plateau] {
    analyse(held: held, floor: floor, rule: rule, keep: keep).plateaus
  }

  /// The plateaus, and the column ranges found to be combs.
  public static func analyse(held: [Int?], floor: Int, rule: Rule, keep: [Plateau] = [])
    -> (plateaus: [Plateau], combs: [ClosedRange<Int>])
  {
    guard rule.minimum > 0, !held.isEmpty else { return ([], []) }
    // Heights over the floor, in rows: the higher, the stronger.
    let a = held.map { $0.map { Double(floor - $0) } ?? -Double.infinity }
    var finder = Finder(a: a, floor: floor, rule: rule, keep: keep)
    for run in finder.raisedRuns() { finder.look(run) }
    return (finder.found.sorted { $0.left < $1.left }, finder.combs)
  }

  /// One pass over the held line.
  struct Finder {
    let a: [Double]
    let floor: Int
    let rule: Rule
    let keep: [Plateau]
    var found: [Plateau] = []
    var combs: [ClosedRange<Int>] = []
    var mh: Double { Double(rule.minimum) }

    init(a: [Double], floor: Int, rule: Rule, keep: [Plateau]) {
      self.a = a
      self.floor = floor
      self.rule = rule
      self.keep = keep
    }

    /// Runs of columns MH over the floor. A gap under it of up to a fiftieth of the run (a column at least) doesn't
    /// end one, so a block partly filled in holds together.
    func raisedRuns() -> [ClosedRange<Int>] {
      var runs: [ClosedRange<Int>] = []
      var start: Int?
      for c in a.indices {
        if a[c] >= mh {
          if start == nil { start = c }
        } else if let s = start {
          runs.append(s...(c - 1))
          start = nil
        }
      }
      if let s = start { runs.append(s...(a.count - 1)) }
      var merged: [ClosedRange<Int>] = []
      for run in runs {
        if let last = merged.last {
          let gap = run.lowerBound - last.upperBound - 1
          let g = max(1, (run.upperBound - last.lowerBound + 1) / 50)
          if gap <= g {
            merged[merged.count - 1] = last.lowerBound...run.upperBound
            continue
          }
        }
        merged.append(run)
      }
      return merged
    }

    /// The tops of narrow signals in `range`: a column standing MH over the levels `reach` + 1 columns away on both
    /// sides, one of them on a block (raised), the highest of neighbouring ones. Its columns ±`reach` are left out
    /// of the block's level.
    func spikes(in range: ClosedRange<Int>) -> (tops: [Int], out: Set<Int>) {
      let w = rule.reach
      var tops: [Int] = []
      for c in range {
        let l = c - w - 1
        let r = c + w + 1
        let left = l >= 0 ? a[l] : -Double.infinity
        let right = r < a.count ? a[r] : -Double.infinity
        guard a[c] - left >= mh, a[c] - right >= mh, max(left, right) >= mh else { continue }
        // The highest of a cluster.
        if let last = tops.last, c - last <= w {
          if a[c] > a[last] { tops[tops.count - 1] = c }
        } else {
          tops.append(c)
        }
      }
      var out = Set<Int>()
      for t in tops { for c in max(range.lowerBound, t - w)...min(range.upperBound, t + w) { out.insert(c) } }
      return (tops, out)
    }

    /// A range of a raised run: its plateaus, its comb, or the lower blocks beside a narrow top.
    mutating func look(_ range: ClosedRange<Int>, depth: Int = 0, strict: Bool = false) {
      guard depth < 12, range.count >= 2 else { return }
      let (tops, out) = spikes(in: range)
      let plain = range.filter { !out.contains($0) && a[$0].isFinite }
      guard let highest = plain.max(by: { a[$0] < a[$1] }) else { return }
      // Its typical top: the middle of what's within MH of its highest point, so neither ripple nor the teeth of a top
      // still filling in set it; or, where that isn't flat (a block beside a lower one), of what's within MH/2.
      let near = plain.filter { a[$0] >= a[highest] - (strict ? rule.half : mh) }.map { a[$0] }.sorted()
      let t = near[near.count / 2]
      // A comb: four dips or more of MH/2 under the tops beside them, at a regular spacing (a hopper's channels
      // filling in). Ripple and a top filling in have dips too, at no regular spacing, and three dips' two gaps can
      // match by chance.
      let dips = valleys(in: range)
      if dips.count >= 4 {
        let gaps = zip(dips.dropFirst(), dips).map { Double($0 - $1) }
        let mean = gaps.reduce(0, +) / Double(gaps.count)
        let spread = sqrt(gaps.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(gaps.count))
        if mean > 0, spread / mean < 0.2 {
          Plateaus.trace?("comb \(range): dips \(dips)")
          combs.append(range)
          return
        }
      }
      let segments = cores(in: range, level: t - rule.half)
      let widths = segments.map { width(of: $0, in: range, at: t - rule.half) }
      let wanted = rule.wide * (kept(range) ? 2.0 / 3 : 1)
      Plateaus.trace?("range \(range) T \(t) cores \(segments) widths \(widths.map { ($0 * 10).rounded() / 10 }) wanted \(wanted)")
      let wideOnes = segments.indices.filter { widths[$0] >= wanted }

      if wideOnes.count >= 2 {
        // Two blocks or more with a dip of MH/2 between: split at the lowest column between each pair, then each part
        // is looked at alone.
        var start = range.lowerBound
        for k in wideOnes.indices.dropFirst() {
          let cut = lowest(between: segments[wideOnes[k - 1]], segments[wideOnes[k]])
          look(start...max(start, cut - 1), depth: depth + 1)
          start = cut
        }
        look(start...range.upperBound, depth: depth + 1)
        return
      }
      guard let only = wideOnes.first else {
        // No block at this level: a carrier, or lower blocks beside it. Look at what's beside the highest top.
        let core = segments.first { $0.contains(highest) } ?? highest...highest
        let (lo, hi) = edges(of: core, in: range, level: t - mh)
        if Int(lo.rounded(.down)) - 1 >= range.lowerBound {
          look(range.lowerBound...(Int(lo.rounded(.down)) - 1), depth: depth + 1)
        }
        if Int(hi.rounded(.up)) + 1 <= range.upperBound {
          look((Int(hi.rounded(.up)) + 1)...range.upperBound, depth: depth + 1)
        }
        return
      }
      let core = segments[only]
      var (lo, hi) = edges(of: core, in: range, level: t - mh, shelf: t - rule.half)
      // The top region, between the MH/2 edges, flat to within 3/4 of MH from its 10th to its 90th percentile
      // (MH/2 turned down a block with ±2 dB of ripple at 6 dB), with what stands on it left out.
      let topRegion = core.filter { !out.contains($0) && a[$0].isFinite }.map { a[$0] }.sorted()
      guard topRegion.count >= 2 else { return }
      let p10 = topRegion[topRegion.count / 10]
      let p90 = topRegion[min(topRegion.count - 1, topRegion.count * 9 / 10)]
      guard p90 - p10 <= mh * 3 / 4 else {
        Plateaus.trace?("not flat: \(p90 - p10) rows")
        if !strict { look(range, depth: depth, strict: true) }
        return
      }
      var plateau = Plateau(left: lo, right: hi, top: Double(floor) - t, highest: floor - Int(a[highest].rounded()))
      plateau.cutLeft = lo <= 0
      plateau.cutRight = hi >= Double(a.count - 1)
      if plateau.cutLeft { lo = 0 }
      plateau.spikes = tops.filter { Double($0) >= lo - 0.5 && Double($0) <= hi + 0.5 && a[$0] - t >= mh }
      plateau.maybeTwo = maybeTwo(core, out: out, level: t)
      found.append(plateau)
      // Lower blocks beside it, past its edges.
      let left = Int(lo.rounded(.down)) - 1
      let right = Int(hi.rounded(.up)) + 1
      if left >= range.lowerBound { look(range.lowerBound...left, depth: depth + 1) }
      if right <= range.upperBound { look(right...range.upperBound, depth: depth + 1) }
    }

    /// Whether a plateau found before covers most of `range` (hysteresis on the width).
    func kept(_ range: ClosedRange<Int>) -> Bool {
      keep.contains { p in
        let shared = min(p.right, Double(range.upperBound)) - max(p.left, Double(range.lowerBound))
        return shared > 0 && shared >= 0.5 * min(p.width, Double(range.count))
      }
    }

    /// Runs of columns at or over `level` in `range`, with no gap bridged: a dip of MH/2 is what tells two channels,
    /// or a comb's teeth, apart.
    func cores(in range: ClosedRange<Int>, level: Double) -> [ClosedRange<Int>] {
      let g = 0
      var out: [ClosedRange<Int>] = []
      var start: Int?
      var lastIn: Int?
      for c in range {
        if a[c] >= level {
          if let s = start, let l = lastIn, c - l - 1 > g {
            out.append(s...l)
            start = c
          } else if start == nil {
            start = c
          }
          lastIn = c
        }
      }
      if let s = start, let l = lastIn { out.append(s...l) }
      return out
    }

    /// A core's width at `level`, its edges interpolated.
    func width(of core: ClosedRange<Int>, in range: ClosedRange<Int>, at level: Double) -> Double {
      let (lo, hi) = crossing(core, in: range, level: level)
      return hi - lo
    }

    /// Where the line crosses `level` just outside `core`, to a fraction of a column.
    func crossing(_ core: ClosedRange<Int>, in range: ClosedRange<Int>, level: Double) -> (Double, Double) {
      var lo = Double(core.lowerBound)
      let l = core.lowerBound - 1
      if l >= range.lowerBound, a[l] < level, a[core.lowerBound] > a[l], a[l].isFinite {
        lo = Double(core.lowerBound) - (a[core.lowerBound] - level) / (a[core.lowerBound] - a[l])
      } else if l >= range.lowerBound {
        lo -= 0.5
      }
      var hi = Double(core.upperBound)
      let r = core.upperBound + 1
      if r <= range.upperBound, a[r] < level, a[core.upperBound] > a[r], a[r].isFinite {
        hi = Double(core.upperBound) + (a[core.upperBound] - level) / (a[core.upperBound] - a[r])
      } else if r <= range.upperBound {
        hi += 0.5
      }
      return (lo, hi)
    }

    /// The block's edges at `level` (MH under its top), walking out from its core while the line stays at or over
    /// it, dips of up to a fiftieth of the range bridged. A shelf (a lower block beside it, between MH/2 and MH under
    /// its top, as wide as a block) ends the walk at the MH/2 crossing.
    func edges(of core: ClosedRange<Int>, in range: ClosedRange<Int>, level: Double, shelf: Double? = nil)
      -> (Double, Double)
    {
      let g = max(1, range.count / 50)
      func walk(_ step: Int) -> Int {
        var c = step < 0 ? core.lowerBound : core.upperBound
        var gap = 0
        var low = 0
        var lastIn = c
        while true {
          let n = c + step
          guard range.contains(n) else { break }
          if a[n] >= level {
            if let shelf, a[n] < shelf {
              low += 1
              if Double(low) >= rule.wide { return lastIn }
            } else {
              low = 0
              lastIn = n
            }
            gap = 0
          } else {
            gap += 1
            if gap > g { break }
          }
          c = n
        }
        return lastIn
      }
      let l = walk(-1)
      let r = walk(1)
      // A shelf: the edge at the MH/2 crossing, between the block and what's beside it.
      let atShelf = shelf.map { s in
        (l: l > range.lowerBound && a[l - 1] >= level && a[l - 1] < s,
         r: r < range.upperBound && a[r + 1] >= level && a[r + 1] < s)
      } ?? (l: false, r: false)
      let (lo, _) = crossing(l...r, in: range, level: atShelf.l ? shelf! : level)
      let (_, hi) = crossing(l...r, in: range, level: atShelf.r ? shelf! : level)
      // The graph's edge: the block goes on past it.
      return (l == 0 && a[0] >= level ? 0 : lo, r == a.count - 1 && a[r] >= level ? Double(a.count - 1) : hi)
    }

    /// The valleys in `range`: each the lowest point between two tops that stand MH/2 over it, the line falling and
    /// rising MH/2 on either side (a zigzag with MH/2 of hysteresis).
    func valleys(in range: ClosedRange<Int>) -> [Int] {
      var out: [Int] = []
      var high: Int?
      var low: Int?
      for c in range where a[c].isFinite {
        if let h = high {
          if a[c] > a[h] && low == nil { high = c }
          if a[h] - a[c] >= rule.half {
            if low == nil || a[c] < a[low!] { low = c }
          }
          if let l = low {
            if a[c] < a[l] { low = c }
            if a[c] - a[l] >= rule.half {
              out.append(l)
              high = c
              low = nil
            }
          }
        } else {
          high = c
        }
      }
      return out
    }

    /// The lowest column between two cores.
    func lowest(between left: ClosedRange<Int>, _ right: ClosedRange<Int>) -> Int {
      let between = (left.upperBound + 1)..<right.lowerBound
      guard !between.isEmpty else { return right.lowerBound }
      return between.min { a[$0] < a[$1] } ?? right.lowerBound
    }

    /// Two halves that could each be a channel: a notch near the core's middle, 0.4 MH to MH/2 deep, too shallow to
    /// split at. Two equal channels side by side with no notch at all can't be told from one twice as wide.
    func maybeTwo(_ core: ClosedRange<Int>, out: Set<Int>, level: Double) -> Bool {
      guard Double(core.count) >= 2 * rule.wide else { return false }
      let quarter = core.count / 4
      let middle = (core.lowerBound + quarter)...(core.upperBound - quarter)
      return middle.contains { !out.contains($0) && a[$0] <= level - mh * 0.4 }
    }
  }
}

extension Plateaus {
  /// The plateaus from sweep to sweep: each keeps its number while its extent overlaps the one before by half of the
  /// smaller (the top jumping around inside the block doesn't renumber it), a block stays one until it's under 2/3 of
  /// the width it needed (hysteresis), and one whose live sweeps never lit more than a fifth of it over 30 sweeps is
  /// `builtUp`.
  public struct Tracker: Sendable {
    public private(set) var plateaus: [Plateau] = []
    private var next = 1
    /// Each plateau's latest live-to-held width ratios, of sweeps that lit any of it, the newest last.
    private var ratios: [Int: [Double]] = [:]
    /// Whether each of its latest sweeps lit any of it, the newest last.
    private var lit: [Int: [Bool]] = [:]
    /// The sweep each number was given in, and the sweeps taken in.
    private var born: [Int: Int] = [:]
    private var sweeps = 0
    static let sweepsToJudge = 30
    /// Sweeps a plateau keeps its number before its row opens: two, as any signal's row opens on a second sighting. A
    /// block still filling in comes in pieces, whose rows join its row as they join (`PeakLog.join`).
    public static let settled = 2

    public init() {}

    /// Starts over (another span, Clear Peaks).
    public mutating func clear() { self = Tracker() }

    /// The held line after a sweep, and the sweep's own rows (`live`, nil where not known) with its floor.
    @discardableResult
    public mutating func update(held: [Int?], floor: Int, rule: Rule, live: [Int?]? = nil, liveFloor: Int? = nil)
      -> [Plateau]
    {
      var found = Plateaus.find(held: held, floor: floor, rule: rule, keep: plateaus)
      var taken = Set<Int>()
      for i in found.indices {
        let best = plateaus.filter { !taken.contains($0.number) }
          .map { ($0, $0.overlap(found[i])) }
          .filter { $0.1 >= 0.5 }
          .max { $0.1 < $1.1 }
        if let (old, _) = best {
          found[i].number = old.number
        } else {
          found[i].number = next
          next += 1
        }
        taken.insert(found[i].number)
      }
      ratios = ratios.filter { taken.contains($0.key) }
      lit = lit.filter { taken.contains($0.key) }
      born = born.filter { taken.contains($0.key) }
      for i in found.indices {
        if born[found[i].number] == nil { born[found[i].number] = sweeps }
        found[i].age = sweeps - born[found[i].number]! + 1
      }
      sweeps += 1
      for i in found.indices {
        let number = found[i].number
        let ratio = live.flatMap { live in
          liveFloor.flatMap { Self.litShare(of: found[i], live: live, floor: $0, rule: rule) }
        }
        if let ratio {
          ratios[number, default: []].append(ratio)
          if ratios[number]!.count > Self.sweepsToJudge { ratios[number]!.removeFirst() }
        }
        if live != nil {
          lit[number, default: []].append(ratio != nil)
          if lit[number]!.count > Self.sweepsToJudge { lit[number]!.removeFirst() }
        }
        let seen = ratios[number] ?? []
        found[i].builtUp = seen.count >= Self.sweepsToJudge && (seen.max() ?? 1) < 0.2
        let recent = lit[number] ?? []
        found[i].filled = recent.isEmpty ? 0 : (ratios[number]?.suffix(recent.filter { $0 }.count).max() ?? 0)
        found[i].litShare = recent.isEmpty ? 1 : Double(recent.filter { $0 }.count) / Double(recent.count)
      }
      plateaus = found
      return found
    }

    /// How much of the block a sweep lit, first lit column to last over its width: nil when it lit none.
    static func litShare(of p: Plateau, live: [Int?], floor: Int, rule: Rule) -> Double? {
      let lo = max(0, Int(p.left.rounded(.up)))
      let hi = min(live.count - 1, Int(p.right.rounded(.down)))
      guard lo <= hi, p.width > 0 else { return nil }
      let lit = (lo...hi).filter { c in live[c].map { floor - $0 >= rule.minimum } ?? false }
      guard let first = lit.first, let last = lit.last else { return nil }
      return Double(last - first + 1) / p.width
    }
  }

  /// A width as the side list writes it after the frequency, to two figures: "78 MHz", "1.6 MHz", "310 kHz", "≥ 40 MHz"
  /// when the graph's edge cuts the block.
  public static func widthText(_ hertz: Double, cut: Bool = false) -> String {
    let (value, unit): (Double, String) =
      hertz >= 1e9 ? (hertz / 1e9, "GHz") : hertz >= 1e6 ? (hertz / 1e6, "MHz") : hertz >= 1e3 ? (hertz / 1e3, "kHz") : (hertz, "Hz")
    let digits = value >= 100 ? 0 : value >= 10 ? 0 : 1
    var number = value >= 100 ? String(Int((value / 10).rounded() * 10)) : String(format: "%.\(digits)f", value)
    if number.hasSuffix(".0") { number.removeLast(2) }
    return (cut ? "≥ " : "") + number + " " + unit
  }
}
