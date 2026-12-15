import CoreGraphics
import Foundation

/// Where the labels written by peaks go, and the arrows from those away from their peaks. A label sits right above its
/// peak, centred on it, where the graph has room: the way a chart labels its peaks. Where that spot is taken, the
/// label goes higher, still centred, with an arrow straight down from the middle of its bottom edge to the peak; only
/// where no such spot is clear does it move aside, a little at first (the peak still right under it reads as its own,
/// no arrow), then further with an arrow; beside the peak next, and below it last. An arrow starts at the middle of
/// the label's side facing the peak, never at a corner; no arrow crosses another or passes behind a label, a label
/// moving further out with a longer arrow instead. Labels keep clear of each other, of every peak's top and, where
/// they can, of the held line itself.
///
/// Each label's spots are priced once (how far each is from the label's first choice), then neighbours are placed
/// together, a few at a time in every order (the order given first, the oldest peak's, so a newer one gives way where
/// it costs the same), the cheapest arrangement kept: two peaks too close for one label each right above them do
/// better side by side, each with its own short arrow, than one right above and the other's label far off. A label
/// keeps its spot of last time while that's clear, moving only for a clearly better one or to make room for another.
public enum PeakLabels {
  /// The room between a label and its peak right by it, in the screen's pixels: a label's (three lines), and a
  /// number's tag (one small line), which sits nearer, so that one beside its peak can be level with its top and one at
  /// the graph's top still finds room by it.
  public static let labelGap = 4
  public static let tagGap = 2

  public struct Place: Equatable, Sendable {
    public var rect: CGRect
    /// Where its arrow to the peak starts, the middle of its side facing the peak: nil when it's right by its peak
    /// and needs none.
    public var arrowStart: CGPoint?
    /// Away from its peak: an arrow from it to the peak's top says whose it is.
    public var away: Bool { arrowStart != nil }
    /// No spot was clear of the other labels (a crowd too thick): this one is the least in the way.
    var unclear = false

    public init(rect: CGRect, arrowStart: CGPoint? = nil) {
      self.rect = rect
      self.arrowStart = arrowStart
    }
  }

  /// A label leaving, still on the screen (waiting for its sound, or fading out): its box, its arrow and its piece of
  /// the held line are taken, and new labels keep clear of them as of a label shown, never covering one.
  public struct Taken: Sendable {
    public var rect: CGRect
    public var arrow: (from: CGPoint, to: CGPoint)?
    /// Its piece of the held line, drawn beneath (its runs of points): no new label's arrow crosses it.
    public var line: [[CGPoint]]

    public init(rect: CGRect, arrow: (from: CGPoint, to: CGPoint)? = nil, line: [[CGPoint]] = []) {
      (self.rect, self.arrow, self.line) = (rect, arrow, line)
    }

    /// Whether it's over a peak's top shown now, its box or its arrow (`gap` the labels' room by a top): it can't be
    /// kept clear of, as no label of that peak could be, so it goes at once and the new one shows.
    public func covers(_ tops: [CGPoint], gap: CGFloat) -> Bool {
      let clearance = max(3, gap * 0.75)
      return tops.contains { top in
        if rect.insetBy(dx: -clearance, dy: -clearance).contains(top) { return true }
        guard let arrow, hypot(top.x - arrow.to.x, top.y - arrow.to.y) > gap * 1.5 else { return false }
        return PeakLabels.distance(top, from: arrow.from, to: arrow.to) < gap
      }
    }

    /// Whether a label at `rect`, its arrow from `start` to `top` if it has one, keeps clear of this, `margin` apart.
    func clear(of rect: CGRect, start: CGPoint?, top: CGPoint, margin: CGFloat) -> Bool {
      if self.rect.insetBy(dx: -margin, dy: -margin).intersects(rect) { return false }
      if let arrow, PeakLabels.crosses(arrow.from, arrow.to, rect.insetBy(dx: -margin / 2, dy: -margin / 2)) { return false }
      if let start {
        if PeakLabels.crosses(start, top, self.rect.insetBy(dx: -margin / 2, dy: -margin / 2)) { return false }
        if let arrow, PeakLabels.intersects(start, top, arrow.from, arrow.to) { return false }
        for run in line {
          for (a, b) in zip(run, run.dropFirst()) where PeakLabels.intersects(start, top, a, b) { return false }
        }
      }
      return true
    }
  }

  /// A spot considered for a label: where it goes, where its arrow starts if it needs one, and its price.
  struct Spot {
    var rect: CGRect
    var start: CGPoint?
    var cost: CGFloat
  }

  /// What a spot's price starts from, the label's first choice free: right above its peak, centred.
  enum Price {
    static let centredHigher: CGFloat = 100
    static let shiftedTouching: CGFloat = 150
    static let shiftedArrow: CGFloat = 200
    static let besideTouching: CGFloat = 300
    static let besideArrow: CGFloat = 400
    static let below: CGFloat = 600
    /// For each column of the held line a label covers.
    static let covering: CGFloat = 2
    /// Off a label's spot of last time, while it's clear (below nothing for one right above its peak): the label stays
    /// put unless another spot is better by more (right above its peak again, from higher up), or another label needs
    /// the room.
    static let staying: CGFloat = 80
    /// A label with no spot clear of the others.
    static let unplaced: CGFloat = 10_000
  }

  /// How many of the screen's pixels a label keeps clear of the left panel: its lines run up to the graph's edge
  /// ("Gain: -20.0dB"), and a label's border right against them read as over them.
  public static let panelClearance = 3

  /// Places for labels of `sizes` for peaks whose tops are at `tops`, inside `bounds`, top-down, taken in `order`
  /// (the oldest peak's first, so a newer one gives way). `gap`: the room between a label and its peak right by it; an
  /// arrow is 5 gaps long at least, so its line shows as well as its head. `trace`: the held line's points (nil where
  /// it breaks), which labels keep off where they can. `previous`: each label's place last time, if it had one.
  /// `others`: the line's other tops, without labels, which a label beside its peak mustn't seem to belong to.
  /// `words`: the tinySA's own words on the graph (`PeakHold.State.words`), which no label covers.
  public static func place(
    _ sizes: [CGSize], at tops: [CGPoint], order: [Int]? = nil, within bounds: CGRect, gap: CGFloat,
    trace: [CGPoint?] = [], previous: [CGRect?] = [], others: [CGPoint] = [], words: [CGRect] = [],
    below deepest: CGFloat = .infinity, settles: Bool = true, settleAtMost: Int = .max, around taken: [Taken] = []
  ) -> [Place] {
    place(
      sizes, at: tops, order: order, within: bounds, gap: gap, trace: trace, previous: previous, others: others,
      words: words, below: deepest, settles: settles, settleAtMost: settleAtMost, around: taken, until: nil,
      settleUntil: nil, rows: true, spotsOf: nil)
  }

  /// `place`, stopping its refinements at `deadline` (the layout as it stands then) and its moves to find room at
  /// `settleUntil`, and with each label's spots from `spotsOf` where it gives them. Without `rows`, a crowd still not
  /// clear stays as it is: its labels take smaller forms instead (`place(forms:)`), none moved far to make room.
  static func place(
    _ sizes: [CGSize], at tops: [CGPoint], order: [Int]? = nil, within bounds: CGRect, gap: CGFloat,
    trace: [CGPoint?] = [], previous: [CGRect?] = [], others: [CGPoint] = [], words: [CGRect] = [],
    below deepest: CGFloat = .infinity, settles: Bool = true, settleAtMost: Int = .max, around taken: [Taken] = [],
    until deadline: Date?, settleUntil: Date?, rows: Bool, spotsOf: ((Int) -> (all: [Spot], kept: Spot?))?
  ) -> [Place] {
    let count = min(sizes.count, tops.count)
    var labels: [Int] = []
    var listed = [Bool](repeating: false, count: count)
    for i in order ?? Array(0..<count) where i >= 0 && i < count && !listed[i] {
      listed[i] = true
      labels.append(i)
    }
    let line = Line(trace, within: bounds, words: words)
    var spots = [[Spot]](repeating: [], count: count)
    var kept = [Spot?](repeating: nil, count: count)
    for i in labels {
      let was = i < previous.count ? previous[i] : nil
      (spots[i], kept[i]) =
        spotsOf?(i)
        ?? Self.spots(
          i, size: sizes[i], tops: tops, within: bounds, gap: gap, line: line, was: was, others: others,
          deepest: deepest)
    }
    var layout = Layout(tops: tops, gap: gap, count: count)
    layout.taken = taken
    for group in groups(labels, tops: tops, sizes: sizes) {
      var best: (cost: CGFloat, chosen: [Spot?])?
      // First, the labels where they were (those still clear of each other), the new ones placed around them: what
      // another order must beat, so that a label moves only for a clearly better layout.
      if group.contains(where: { kept[$0] != nil }) {
        var trial = layout
        var cost: CGFloat = 0
        for i in group {
          guard let spot = kept[i], trial.fits(spot, for: i) else { continue }
          trial.chosen[i] = spot
          cost += spot.cost
        }
        for i in group where trial.chosen[i] == nil {
          cost += trial.choose(i, from: spots[i], size: sizes[i], within: bounds)
        }
        best = (cost, trial.chosen)
      }
      for (n, order) in orders(group, tops: tops).enumerated() {
        // Past its time, the orders tried so far.
        if n > 0, best != nil, let deadline, Date() >= deadline { break }
        var trial = layout
        var cost: CGFloat = 0
        for (k, i) in order.enumerated() {
          cost += trial.choose(i, from: spots[i], size: sizes[i], within: bounds)
          // No better than the best so far even if each label left kept its place of last time.
          if cost - CGFloat(order.count - k - 1) * Price.staying >= best?.cost ?? .infinity { break }
        }
        if cost < best?.cost ?? .infinity { best = (cost, trial.chosen) }
      }
      if let best { layout.chosen = best.chosen }
    }
    layout.improve(labels, spots: spots, sizes: sizes, until: deadline)
    let unplaced = labels.filter { (layout.chosen[$0]?.cost ?? 0) >= Price.unplaced }.count
    if settles, unplaced > 0, unplaced <= settleAtMost {
      layout.settle(labels, spots: spots, until: settleUntil)
      layout.improve(labels, spots: spots, sizes: sizes, until: deadline)
    }
    // A crowd still not clear: its labels in a row, in the order of their peaks across, so that no two arrows cross.
    for group in groups(labels, tops: tops, sizes: sizes)
    where rows && settles && unplaced <= settleAtMost
      && group.contains(where: { (layout.chosen[$0]?.cost ?? 0) >= Price.unplaced })
    {
      layout.row(group, sizes: sizes, within: bounds, line: line, deepest: deepest)
    }
    return sizes.indices.map { i in
      guard i < count, let spot = layout.chosen[i] else { return Place(rect: CGRect(origin: .zero, size: sizes[i])) }
      var place = Place(rect: spot.rect, arrowStart: spot.start)
      place.unclear = spot.cost >= Price.unplaced
      return place
    }
  }

  /// What a label is drawn as, in the order tried: whole, in one line (its frequency and level), its frequency alone
  /// ("909 MHz"), or its frequency's three figures alone ("909", "1.21"): never less.
  public enum Form: Int, Sendable, Comparable {
    case full, compact, unit, tag
    public static func < (a: Form, b: Form) -> Bool { a.rawValue < b.rawValue }
  }

  /// The smaller forms a label takes where it doesn't fit whole near its peak, in turn: one line, its frequency, the
  /// frequency's figures. None lays the labels out as up to 1.8.0 (a replay's comparison).
  nonisolated(unsafe) public static var smaller: [Form]? = [.compact, .unit, .tag]
  /// How far under its peak, in its whole form's heights, a label at its smallest with no clean spot looks for the
  /// labels in its way, which take a smaller form to make room. A label itself goes as far as it must, whole: further
  /// away with an arrow is better than smaller.
  nonisolated(unsafe) public static var heightsBelow: CGFloat = 4.5
  /// The most labels left with no clean spot that the first try still moves about to find room (`Layout.settle`): a
  /// bigger crowd takes smaller forms at once, which costs a fraction of the time.
  static let settleAtMost = 3
  /// The most times a call lays the labels out again to make room for one drawn smaller to be whole.
  static let relayoutsAtMost = 2
  /// How long a layout the screen waits on may take, in seconds (the window's, the editor's while it plays): past it,
  /// a crowd's smaller labels grow back over the next layouts instead of at once. A GIF saved, or a frame the editor
  /// shows paused, takes the time it needs (no `budget`).
  public static let windowBudget: TimeInterval = 0.05
  /// Whether labels may be moved further from their peaks to make room for others, in a row of them or a crowd's row,
  /// as up to the label fix (a replay's comparison: what moving the others would give).
  nonisolated(unsafe) static var othersMayMoveFurther = false
  /// How many times `budget` a layout of labels mostly new has.
  static let freshBudget: TimeInterval = 3
  /// The most labels side by side in a row a label drawn smaller takes its whole form back in.
  static let rowAtMost = 12
  /// Says why each label took its form (a replay's measure): the label's number in the call, and what happened.
  nonisolated(unsafe) public static var explain: ((Int, String) -> Void)?

  /// The forms a label is tried in: whole first, then the smaller ones `smaller` gives.
  public static var forms: [Form] { smaller.map { [.full] + $0 } ?? [.full] }

  /// A label's words in `form`, from its whole label's (when, the frequency, the level): the frequency and the level
  /// on one line, the frequency alone ("904 MHz"), or its figures alone ("904", or `tag` where that's given).
  public static func lines(_ whole: [String], in form: Form, tag: String? = nil) -> [String] {
    let figures = whole.count >= 2 ? whole[whole.count - 2] : whole.first ?? ""
    switch form {
    case .full: return whole
    case .compact: return whole.count >= 2 ? [whole.suffix(2).joined(separator: "  ")] : whole
    case .unit: return [figures]
    case .tag: return [tag ?? String(figures.split(separator: " ").first ?? Substring(figures))]
    }
  }


  /// Places for labels that can each be drawn in `forms` (the whole first, `sizes[i][k]` the size of label i in
  /// `forms[k]`): each whole wherever a clean spot for it is, anywhere in the graph and however far from its peak,
  /// clean meaning clear of every other label and arrow and of the labels leaving (`taken`), no arrow crossing another
  /// or behind a label. Laid out together, a label that finds none takes its next form, the newest first (the oldest
  /// keep theirs); one that finds none even as its figures makes the labels around its peak smaller, the newest
  /// first, so every label shows. Then every label drawn smaller, the oldest first, takes the biggest form that has a
  /// clean spot with the others where they are, or whole with the others laid out again around it, until none can:
  /// a label is smaller only where no clean spot for a bigger form is found. Without smaller forms, `place` as it was.
  public static func place(
    forms sizes: [[CGSize]], _ forms: [Form], at tops: [CGPoint], order: [Int]? = nil, within bounds: CGRect,
    gap: CGFloat, trace: [CGPoint?] = [], previous: [CGRect?] = [], previousForms: [Form?] = [],
    others: [CGPoint] = [], words: [CGRect] = [], around taken: [Taken] = [],
    givingWay: ((Set<Int>) -> Void)? = nil, outOfTime: (() -> Void)? = nil, budget: TimeInterval? = nil,
    growOnly: Bool = false, settling: Bool = false, freshScaled: Bool = true, wanted: [CGRect?] = [],
    wantedNow: (([CGRect?]) -> Void)? = nil
  ) -> [(place: Place, form: Form)] {
    let count = min(sizes.count, tops.count)
    // Every label shows, in its smallest form at least.
    let placeable = forms.count
    let last = forms.count - 1
    guard forms.count > 1 else {
      let placed = place(
        sizes.prefix(count).map { $0[0] }, at: tops, order: order, within: bounds, gap: gap, trace: trace,
        previous: previous, others: others, words: words, around: taken)
      return placed.map { ($0, forms.first ?? .full) }
    }
    var listed = [Bool](repeating: false, count: count)
    var order = (order ?? Array(0..<count)).filter { i in
      guard i >= 0, i < count, !listed[i] else { return false }
      listed[i] = true
      return true
    }
    order += (0..<count).filter { !listed[$0] }
    var rank = [Int](repeating: 0, count: count)
    for (k, i) in order.enumerated() { rank[i] = k }
    let line = Line(trace, within: bounds, words: words)
    var level = (0..<count).map { i -> Int in
      guard i < previousForms.count, let was = previousForms[i] else { return 0 }
      return min(forms.firstIndex(of: was) ?? 0, last)
    }
    // The labels at `level`, and those in a fault (the newer of two, or one with no clean spot).
    var tries = 0
    // The time it has (`budget`): most of it for the layout and the smaller forms, the rest for the bigger ones
    // back. Past it, what's left goes on at the next picture, from the forms it remembers.
    let began = Date()
    // Labels mostly new (the hold's start, a recording's first moment): no arrangement to keep, so more time, for the
    // first picture to be the settled one.
    let fresh = previous.prefix(count).compactMap { $0 }.count * 2 < count
    let budget = budget.map { fresh && !settling && freshScaled ? $0 * Self.freshBudget : $0 }
    let shrinkBy = budget.map { began.addingTimeInterval($0 * 0.3) }
    let growBy = budget.map { began.addingTimeInterval($0) }
    // Past this, the labels still in a fault take their smallest form at once, whatever the rounds would do.
    let stopBy = budget.map { began.addingTimeInterval($0 * 1.5) }
    // The last moves to find room for those, after it.
    let lastBy = budget.map { began.addingTimeInterval($0 * 2) }
    func late(_ deadline: Date?) -> Bool { deadline.map { Date() >= $0 } ?? false }
    // Each label's spots in each form, worked out once for every layout of this call.
    var spotsMade: [Int: (all: [Spot], kept: Spot?)] = [:]
    func spots(_ i: Int, _ k: Int) -> (all: [Spot], kept: Spot?) {
      if let made = spotsMade[i * 8 + k] { return made }
      let made = Self.spots(
        i, size: sizes[i][k], tops: tops, within: bounds, gap: gap, line: line,
        was: i < previous.count ? previous[i] : nil, others: others)
      spotsMade[i * 8 + k] = made
      return made
    }
    func layout(
      _ level: [Int], settles: Bool = false, settleAll: Bool = false, until deadline: Date? = nil,
      settleBy: Date? = nil
    ) -> (places: [Place?], bad: Set<Int>) {
      tries += 1
      let started = Date()
      defer {
        explain?(-1, String(format: "layout %d: %.0f ms", tries, 1000 * Date().timeIntervalSince(started)))
      }
      let shown = order.filter { level[$0] < placeable }
      var places = [Place?](repeating: nil, count: count)
      guard !shown.isEmpty else { return (places, []) }
      let placed = place(
        shown.map { sizes[$0][level[$0]] }, at: shown.map { tops[$0] }, within: bounds, gap: gap, trace: trace,
        previous: shown.map { $0 < previous.count ? previous[$0] : nil }, others: others, words: words,
        settles: settles || tries == 1, settleAtMost: settleAll ? .max : settleAtMost, around: taken, until: deadline,
        settleUntil: settleBy ?? stopBy, rows: budget == nil || settleAll, spotsOf: { spots(shown[$0], level[shown[$0]]) })
      for (k, i) in shown.enumerated() { places[i] = placed[k] }
      var bad = Set<Int>()
      for (k, i) in shown.enumerated() {
        let p = placed[k]
        let margin = max(1, gap / 2)
        let clear = taken.allSatisfy { $0.clear(of: p.rect, start: p.arrowStart, top: tops[i], margin: margin) }
        if p.unclear || !clear { bad.insert(i) }
        if let explain {
          var why: [String] = []
          if p.unclear { why.append("no clean spot") }
          if !clear { why.append("over a label leaving") }
          if !why.isEmpty { explain(i, "try \(tries) as \(forms[level[i]]): " + why.joined(separator: ", ")) }
        }
      }
      for (a, i) in shown.enumerated() {
        for (b, j) in shown.enumerated() where b != a {
          let (p, q) = (placed[a], placed[b])
          var fault = b > a && p.rect.intersects(q.rect)
          if let s = p.arrowStart {
            if crosses(s, tops[i], q.rect) { fault = true }
            if b > a, let t = q.arrowStart, intersects(s, tops[i], t, tops[j]) { fault = true }
          }
          if fault, !bad.contains(i), !bad.contains(j) {
            bad.insert(rank[i] > rank[j] ? i : j)
            explain?(rank[i] > rank[j] ? i : j, "try \(tries): fault with \(rank[i] > rank[j] ? j : i) (older)")
          }
        }
      }
      return (places, bad)
    }
    // Every label whole as last time: laid out as it was, and where that's clean, it stands as it was. Smaller forms
    // last time: from there, bigger ones back below where they're clean.
    let whole = [Int](repeating: 0, count: count)
    if let explain { for i in 0..<count where level[i] > 0 { explain(i, "starts as \(forms[level[i]]), its form of last time") } }
    // Only growing (the window's next layout after one ran out of time, the same things to go by): every label where
    // it is, in its form of last time, while all are still clean; only the smaller ones may grow, below.
    func asTheyAre() -> [Place?]? {
      let margin = max(1, gap / 2)
      var kept = [Place?](repeating: nil, count: count)
      var spots: [Spot] = []
      for i in 0..<count {
        guard i < previous.count, let was = previous[i] else { return nil }
        let size = sizes[i][level[i]]
        let rect = CGRect(x: was.midX - size.width / 2, y: was.midY - size.height / 2, width: size.width, height: size.height)
        guard let spot = Self.spot(rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others),
          taken.allSatisfy({ $0.clear(of: spot.rect, start: spot.start, top: tops[i], margin: margin) })
        else { return nil }
        for (j, other) in spots.enumerated() where !Layout.apart(spot, tops[i], other, tops[j], margin: margin) {
          return nil
        }
        spots.append(spot)
        kept[i] = Place(rect: spot.rect, arrowStart: spot.start)
      }
      return kept
    }
    var result: (places: [Place?], bad: Set<Int>)
    if growOnly, let kept = asTheyAre() {
      result = (kept, [])
      explain?(-1, "only growing, the labels where they are")
    } else {
      result = layout(level, until: shrinkBy)
    }
    var rounds = 0
    while !result.bad.isEmpty, rounds < count * forms.count + 4 {
      // Well out of time: every label in a fault at its smallest at once, laid out once more, those with no clean
      // spot moved about till they have one (`Layout.settle`).
      if late(stopBy) {
        for i in result.bad where level[i] < last {
          level[i] = last
          explain?(i, "out of time: smallest, to \(forms[last])")
        }
        result = layout(level, settles: true, settleAll: true, until: shrinkBy, settleBy: lastBy)
        break
      }
      rounds += 1
      let formsBefore = level
      // The newest of those in a fault first, a form smaller: half of them a round, at least one, all after a few.
      // Out of time, all of them a round, the layouts' refinements left out.
      let newest = result.bad.filter { level[$0] < last }.sorted { rank[$0] > rank[$1] }
      for i in newest.prefix(rounds > 3 || late(shrinkBy) ? newest.count : max(1, (newest.count + 1) / 2)) {
        level[i] += 1
        explain?(i, "round \(rounds): smaller, to \(forms[level[i]])")
      }
      // One already at its smallest that still has no clean spot: the labels around its peak make room, the newest a
      // form smaller (twenty bare figures fit across the graph, so room comes).
      for i in result.bad where level[i] == last {
        let full = sizes[i][0]
        let room = CGRect(
          x: tops[i].x - full.width, y: tops[i].y - 2 * full.height, width: 2 * full.width,
          height: (2 + heightsBelow) * full.height)
        let around = order.filter { j in
          guard j != i, level[j] < last, let p = result.places[j] else { return false }
          return p.rect.intersects(room) || p.arrowStart.map { crosses($0, tops[j], room) } == true
        }
        if let j = around.max(by: { rank[$0] < rank[$1] }) {
          level[j] += 1
          explain?(j, "round \(rounds): smaller, to \(forms[level[j]]), making room for \(i)")
        }
      }
      // No form smaller this round: the rounds can do no more.
      if level == formsBefore { break }
      result = layout(level, until: shrinkBy)
    }
    // Still in a fault with time left: laid out once more with what refines a layout, up to the last of the time.
    if !result.bad.isEmpty, budget != nil, !late(stopBy) {
      let again = layout(level, settles: true, settleAll: true, until: stopBy)
      if again.bad.count < result.bad.count { result = again }
    }
    // Every label drawn smaller, the oldest first, in the biggest form with a clean spot: the others where they are
    // first, anywhere in the graph; else whole, the others laid out again around it, where a whole spot is clear of
    // all but the other labels (a few a call: a layout costs). Again while one grows, since the room one leaves or a
    // new arrangement can let another grow. Those still in a fault stay as they are.
    explain?(-1, String(format: "first layout and %d rounds: %.0f ms", rounds, 1000 * Date().timeIntervalSince(began)))
    var relayouts = 0
    // Whether moving to `places` takes any label but `i` further from its peak than it is (`Price`'s measure, the
    // held line it covers left out): a label isn't moved far just to make room for another to grow.
    func movesAnyFurther(than now: [Place?], to places: [Place?], but i: Int) -> Bool {
      // A first pass may move the others, as the pass that follows settles them (below); that pass, and the window's try
      // after running out of time, which no pass follows, may not.
      if Self.othersMayMoveFurther || !(settling || growOnly) { return false }
      func price(_ j: Int, _ place: Place) -> CGFloat {
        guard let spot = Self.spot(place.rect, for: j, tops: tops, within: bounds, gap: gap, line: Line([], within: bounds), others: others)
        else { return .infinity }
        return spot.cost
      }
      for j in 0..<count where j != i {
        guard let was = now[j], let then = places[j], was.rect != then.rect else { continue }
        if level[j] == 0, price(j, then) > price(j, was) + 1 { return true }
      }
      return false
    }
    let across = order.sorted { (tops[$0].x, $0) < (tops[$1].x, $1) }
    // Label `i` whole in a row with its nearest neighbours across, whole too, each run of up to `rowAtMost` labels
    // around it, the shortest first: their spots, or nil where none is clean with the others where they are.
    func row(around i: Int, level: [Int], places: [Place?]) -> ([Int], [Spot])? {
      guard let at = across.firstIndex(of: i) else { return nil }
      for length in 1...min(rowAtMost, across.count) {
        for first in max(0, at - length + 1)...at where first + length <= across.count {
          let members = Array(across[first..<(first + length)])
          guard !members.contains(where: { result.bad.contains($0) }) else { continue }
          var trial = Layout(tops: tops, gap: gap, count: count)
          trial.taken = taken
          for (j, place) in places.enumerated() where !members.contains(j) {
            guard let place else { continue }
            trial.chosen[j] = Spot(rect: place.rect, start: place.arrowStart, cost: 0)
          }
          trial.row(members, sizes: (0..<count).map { sizes[$0][0] }, within: bounds, line: line, others: others)
          let spots = members.compactMap { trial.chosen[$0] }
          guard spots.count == members.count else { continue }
          var moved = places
          for (j, spot) in zip(members, spots) { moved[j] = Place(rect: spot.rect, arrowStart: spot.start) }
          if !movesAnyFurther(than: places, to: moved, but: i) { return (members, spots) }
        }
      }
      return nil
    }
    for _ in 0..<(count + 1) where level != whole {
      var grew = false
      for i in order where level[i] > 0 && !result.bad.contains(i) {
        if late(growBy) { break }
        let was = i < previous.count ? previous[i] : nil
        func clean(_ k: Int, among placed: [Place?]) -> Spot? {
          Self.spot(
            for: i, size: sizes[i][k], tops: tops, among: placed, within: bounds, gap: gap, line: line, was: was,
            others: others, around: taken)
        }
        if let found = (0..<level[i]).lazy.compactMap({ k in clean(k, among: result.places).map { (k, $0) } }).first {
          let (k, spot) = found
          explain?(i, "bigger, to \(forms[k]): a clean spot, the others where they are")
          level[i] = k
          result.places[i] = Place(rect: spot.rect, arrowStart: spot.start)
          grew = true
          continue
        }
        // Whole, with its nearest neighbours whole beside it in a row, in the order of their peaks (no arrows
        // crossing), the others where they are.
        if let (members, spots) = row(around: i, level: level, places: result.places) {
          explain?(i, "whole, in a row with \(members.filter { $0 != i }.sorted())")
          for (j, spot) in zip(members, spots) {
            level[j] = 0
            result.places[j] = Place(rect: spot.rect, arrowStart: spot.start)
          }
          grew = true
          continue
        }
        guard relayouts < relayoutsAtMost else { continue }
        guard clean(0, among: []) != nil else {
          explain?(i, "whole: no spot even without the other labels")
          continue
        }
        relayouts += 1
        var bigger = level
        bigger[i] = 0
        let tried = layout(bigger, settles: true, until: growBy)
        let better = tried.bad.isSubset(of: result.bad)
        explain?(i, "whole, the others laid out again: \(better ? "clean" : "not clean, bad \(tried.bad.sorted())")")
        if better {
          level = bigger
          result = tried
          grew = true
        }
      }
      if !grew || late(growBy) { break }
    }
    // A label at its smallest still without a clean spot only because of labels leaving: those go at once, as one
    // over a peak's top does (`Taken.covers`), and it takes the spot they leave.
    var gone = Set<Int>()
    if !taken.isEmpty {
      let margin = max(1, gap / 2)
      for i in order where result.bad.contains(i) && level[i] == last {
        guard
          let spot = Self.spot(
            for: i, size: sizes[i][last], tops: tops, among: result.places, within: bounds, gap: gap, line: line,
            was: nil, others: others, around: [])
        else { continue }
        let blocking = taken.indices.filter {
          !gone.contains($0) && !taken[$0].clear(of: spot.rect, start: spot.start, top: tops[i], margin: margin)
        }
        gone.formUnion(blocking)
        result.places[i] = Place(rect: spot.rect, arrowStart: spot.start)
        result.bad.remove(i)
        explain?(i, "\(forms[last]), the labels leaving in its way going at once (\(blocking.sorted()))")
      }
    }
    // Labels mostly new (the hold's start, the editor's In point): laid out once more from this arrangement, as the next
    // picture would lay them out, so this picture shows the settled one, never one that moves on at the next.
    // A label moved more than its height (a crowd lined up to make room, or laid out again around one growing): laid
    // out once more from there too, so no label shows somewhere it would leave at the next picture.
    let movedFar = (0..<count).contains { i in
      guard i < previous.count, let was = previous[i], let now = result.places[i]?.rect else { return false }
      return hypot(now.midX - was.midX, now.midY - was.midY) > now.height
    }
    if fresh || movedFar, !settling, !growOnly, count > 1 {
      let kept = taken.indices.filter { !gone.contains($0) }
      let first = (0..<count).map { i in (result.places[i] ?? Place(rect: .zero), forms[level[i]]) }
      var goneAgain = Set<Int>()
      var outAgain = false
      let again = place(
        forms: sizes, forms, at: tops, order: order, within: bounds, gap: gap, trace: trace,
        previous: first.map { $0.0.rect }, previousForms: first.map(\.1), others: others, words: words,
        around: kept.map { taken[$0] }, givingWay: { goneAgain = $0 }, outOfTime: { outAgain = true },
        budget: budget.map { $0 / (fresh && freshScaled ? Self.freshBudget : 1) }, settling: true)
      gone.formUnion(goneAgain.map { kept[$0] })
      if !gone.isEmpty { givingWay?(gone) }
      if outAgain { outOfTime?() }
      explain?(-1, String(format: "all, settled: %.0f ms", 1000 * Date().timeIntervalSince(began)))
      return holdStill(again)
    }
    if !gone.isEmpty { givingWay?(gone) }
    // Labels still smaller when the time ran out: the next layout may give them their bigger forms back.
    if level != whole, late(growBy) { outOfTime?() }
    explain?(-1, String(format: "all: %.0f ms", 1000 * Date().timeIntervalSince(began)))
    return holdStill((0..<count).map { i in (result.places[i] ?? Place(rect: .zero), forms[level[i]]) })

    // With a time limit (the window's), a search stops at a different point each try and could swap between
    // arrangements as good as each other: a label whose spot of last time is still clean stays there, in the same
    // form, unless the try before wanted it at the same new spot too. What it wants is kept for the next try
    // (`wantedNow`). A layout with no time limit (a GIF saved) goes as it finds.
    func holdStill(_ placed: [(place: Place, form: Form)]) -> [(place: Place, form: Form)] {
      guard budget != nil, !settling else { return placed }
      var placed = placed
      var wanting = [CGRect?](repeating: nil, count: count)
      let margin = max(1, gap / 2)
      for i in order where i < previous.count && i < previousForms.count {
        // In the form it had: a layout cut short by its time took labels smaller and pushed them away, and the next
        // try put them back (1.8.0 build 891, an RFID inventory). One grown bigger goes where it grew.
        guard let was = previous[i], let form = previousForms[i], let had = forms.firstIndex(of: form),
          let has = forms.firstIndex(of: placed[i].form), had <= has, had < sizes[i].count
        else { continue }
        let now = placed[i].place.rect
        guard hypot(now.midX - was.midX, now.midY - was.midY) > 2 || had != has else { continue }
        let size = sizes[i][had]
        let rect = CGRect(
          x: was.midX - size.width / 2, y: was.midY - size.height / 2, width: size.width, height: size.height)
        guard let spot = Self.spot(rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others),
          taken.allSatisfy({ $0.clear(of: spot.rect, start: spot.start, top: tops[i], margin: margin) }),
          placed.indices.allSatisfy({ j in
            j == i
              || Layout.apart(
                spot, tops[i], Spot(rect: placed[j].place.rect, start: placed[j].place.arrowStart, cost: 0), tops[j],
                margin: margin)
          })
        else { continue }  // its spot isn't clean: it must move
        if i < wanted.count, let before = wanted[i], hypot(before.midX - now.midX, before.midY - now.midY) <= 2 {
          continue  // wanted there the try before too: it moves
        }
        wanting[i] = now
        placed[i] = (Place(rect: spot.rect, arrowStart: spot.start), forms[had])
        explain?(i, "stays where it was, still clean; moves next try if that wants it there too")
      }
      wantedNow?(wanting)
      return placed
    }
  }

  /// The cheapest clean spot for label `i` in a box of `size`, the other labels where they are (`placed`, nil for
  /// those not placed): its spots near its peak first, then any in the graph, a gap apart, however far from it.
  static func spot(
    for i: Int, size: CGSize, tops: [CGPoint], among placed: [Place?], within bounds: CGRect, gap: CGFloat,
    line: Line, was: CGRect?, others: [CGPoint], around taken: [Taken]
  ) -> Spot? {
    var layout = Layout(tops: tops, gap: gap, count: tops.count)
    layout.taken = taken
    for (j, place) in placed.enumerated() where j != i && j < tops.count {
      guard let place else { continue }
      layout.chosen[j] = Spot(rect: place.rect, start: place.arrowStart, cost: 0)
    }
    let near = spots(i, size: size, tops: tops, within: bounds, gap: gap, line: line, was: was, others: others).all
    if let spot = near.first(where: { layout.fits($0, for: i) }) { return spot }
    var best: Spot?
    let step = max(2, gap)
    var y = bounds.minY
    while y + size.height <= bounds.maxY + 1e-6 {
      var x = bounds.minX
      while x + size.width <= bounds.maxX + 1e-6 {
        let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
        x += step
        guard
          let spot = Self.spot(rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others),
          spot.cost < best?.cost ?? .infinity, layout.fits(spot, for: i)
        else { continue }
        best = spot
      }
      y += step
    }
    return best
  }

  /// The labels in groups of neighbours (peaks closer than their labels' widths, one to the next), in the order of
  /// their first label.
  static func groups(_ labels: [Int], tops: [CGPoint], sizes: [CGSize]) -> [[Int]] {
    var parent = Dictionary(uniqueKeysWithValues: labels.map { ($0, $0) })
    func root(_ i: Int) -> Int {
      var i = i
      while let next = parent[i], next != i { i = next }
      return i
    }
    for (k, i) in labels.enumerated() {
      for j in labels[(k + 1)...] where abs(tops[i].x - tops[j].x) < sizes[i].width + sizes[j].width {
        let (a, b) = (root(i), root(j))
        if a != b { parent[b] = a }
      }
    }
    var groups: [[Int]] = []
    var index: [Int: Int] = [:]
    for i in labels {
      let r = root(i)
      if let k = index[r] {
        groups[k].append(i)
      } else {
        index[r] = groups.count
        groups.append([i])
      }
    }
    return groups
  }

  /// The orders to try a group in: the order given first, then every other for a few labels; for more, the tallest
  /// peak's first, and across the graph either way.
  static func orders(_ group: [Int], tops: [CGPoint]) -> [[Int]] {
    guard group.count > 1 else { return [group] }
    if group.count <= 4 { return permutations(group) }
    return [
      group, group.sorted { (tops[$0].y, $0) < (tops[$1].y, $1) }, group.sorted { (tops[$0].x, $0) < (tops[$1].x, $1) },
      group.sorted { (tops[$0].x, $0) > (tops[$1].x, $1) },
    ]
  }

  /// Every order of `items`, theirs first.
  static func permutations(_ items: [Int]) -> [[Int]] {
    guard items.count > 1 else { return [items] }
    var all: [[Int]] = []
    for (k, first) in items.enumerated() {
      var rest = items
      rest.remove(at: k)
      for tail in permutations(rest) { all.append([first] + tail) }
    }
    return all
  }

  /// The labels placed so far, and what a spot must keep clear of them.
  struct Layout {
    let tops: [CGPoint]
    let gap: CGFloat
    var chosen: [Spot?]
    /// Labels leaving, still on the screen: taken space, kept clear of as of the labels chosen.
    var taken: [Taken] = []

    init(tops: [CGPoint], gap: CGFloat, count: Int) {
      self.tops = tops
      self.gap = gap
      chosen = Array(repeating: nil, count: count)
    }

    /// The room kept between two labels, and between a label and another's arrow.
    var margin: CGFloat { max(1, gap / 2) }

    /// Puts label `i` at its cheapest spot clear of those placed, and says what it cost. With none clear, the
    /// cheapest clear of the other labels at least, priced high so that any spot clear later replaces it.
    mutating func choose(_ i: Int, from spots: [Spot], size: CGSize, within bounds: CGRect) -> CGFloat {
      if let spot = spots.first(where: { fits($0, for: i) }) {
        chosen[i] = spot
        return spot.cost
      }
      let above = CGRect(
        x: tops[i].x - size.width / 2, y: tops[i].y - gap - size.height, width: size.width, height: size.height)
      var spot =
        spots.first(where: { clearOfLabels($0, for: i) }) ?? spots.first
        ?? Spot(rect: inside(above, bounds), start: nil, cost: 0)
      spot.cost += Price.unplaced
      chosen[i] = spot
      return spot.cost
    }

    /// Clear of every other label placed and its arrow, its own arrow behind no label and across no arrow.
    func fits(_ spot: Spot, for i: Int) -> Bool {
      guard clearOfTaken(spot, for: i) else { return false }
      for j in chosen.indices where j != i {
        guard let other = chosen[j] else { continue }
        if !Self.apart(spot, tops[i], other, tops[j], margin: margin) { return false }
      }
      return true
    }

    func clearOfTaken(_ spot: Spot, for i: Int) -> Bool {
      taken.allSatisfy { $0.clear(of: spot.rect, start: spot.start, top: tops[i], margin: margin) }
    }

    func clearOfLabels(_ spot: Spot, for i: Int) -> Bool {
      guard clearOfTaken(spot, for: i) else { return false }
      for j in chosen.indices where j != i {
        if let other = chosen[j], spot.rect.intersects(other.rect) { return false }
      }
      return true
    }

    /// Two spots that can both be taken: the labels apart, neither on the other's arrow, the arrows not crossing.
    static func apart(_ a: Spot, _ aTop: CGPoint, _ b: Spot, _ bTop: CGPoint, margin: CGFloat) -> Bool {
      if a.rect.insetBy(dx: -margin, dy: -margin).intersects(b.rect) { return false }
      if let start = b.start, crosses(start, bTop, a.rect.insetBy(dx: -margin / 2, dy: -margin / 2)) { return false }
      if let start = a.start {
        if crosses(start, aTop, b.rect.insetBy(dx: -margin / 2, dy: -margin / 2)) { return false }
        if let other = b.start, intersects(start, aTop, other, bTop) { return false }
      }
      return true
    }

    /// Better spots, once all are placed: each label alone at its best spot clear of the others, then neighbours
    /// together, a pair at a time, where that costs less (twin peaks: side by side, each with a short arrow).
    mutating func improve(_ labels: [Int], spots: [[Spot]], sizes: [CGSize], until deadline: Date? = nil) {
      func late() -> Bool { deadline.map { Date() >= $0 } ?? false }
      for _ in 0..<3 {
        if late() { return }
        var better = false
        for i in labels {
          guard let current = chosen[i] else { continue }
          chosen[i] = nil
          if let spot = spots[i].first(where: { fits($0, for: i) }), spot.cost < current.cost - 0.01 {
            chosen[i] = spot
            better = true
          } else {
            chosen[i] = current
          }
        }
        for (k, i) in labels.enumerated() {
          if late() { return }
          for j in labels[(k + 1)...] {
            guard let a = chosen[i], let b = chosen[j], a.cost + b.cost >= Price.centredHigher else { continue }
            guard abs(tops[i].x - tops[j].x) < sizes[i].width + sizes[j].width else { continue }
            chosen[i] = nil
            chosen[j] = nil
            if let pair = bestPair(i, j, spots: spots, under: a.cost + b.cost - 0.01) {
              chosen[i] = pair.0
              chosen[j] = pair.1
              better = true
            } else {
              chosen[i] = a
              chosen[j] = b
            }
          }
        }
        if !better { break }
      }
    }

    /// Labels left with no spot clear of the others (a crowd): each moved in turn to the spot that blocks the fewest
    /// others, the cheapest of those, and the ones it blocks moved next, until none is left or the moves run out.
    mutating func settle(_ labels: [Int], spots: [[Spot]], until deadline: Date? = nil) {
      var moved = [Int](repeating: -10, count: chosen.count)
      for step in 0..<(labels.count * 8) {
        if let deadline, Date() >= deadline { return }
        guard let i = labels.first(where: { (chosen[$0]?.cost ?? 0) >= Price.unplaced }) else { return }
        var best: (blocked: [Int], spot: Spot)?
        for spot in spots[i].prefix(600) where clearOfTaken(spot, for: i) {
          var blocked: [Int] = []
          for j in chosen.indices where j != i {
            guard let other = chosen[j], !Self.apart(spot, tops[i], other, tops[j], margin: margin) else { continue }
            blocked.append(j)
            if blocked.count >= (best?.blocked.count ?? .max) { break }
          }
          guard blocked.count < (best?.blocked.count ?? .max) else { continue }
          // Not straight back over a label just moved, which would only move this one again.
          guard !blocked.contains(where: { step - moved[$0] < 2 }) else { continue }
          best = (blocked, spot)
          if blocked.isEmpty { break }
        }
        guard let best else { return }
        chosen[i] = best.spot
        moved[i] = step
        for j in best.blocked { chosen[j]?.cost += Price.unplaced }
      }
    }

    /// The labels of `group` side by side in a row, in the order of their peaks across the graph and centred on them,
    /// each with its arrow from the middle of the edge facing them: no two arrows can cross. The nearest row clear of
    /// the other labels: above the group's highest peak, else below its lowest. Left as they were when none is clear.
    mutating func row(
      _ group: [Int], sizes: [CGSize], within bounds: CGRect, line: Line, deepest: CGFloat = .infinity,
      others: [CGPoint] = []
    ) {
      let across = group.sorted { (tops[$0].x, $0) < (tops[$1].x, $1) }
      let spacing = margin + 1
      let width = across.reduce(CGFloat(0)) { $0 + sizes[$1].width } + CGFloat(across.count - 1) * spacing
      guard width <= bounds.width, let height = across.map({ sizes[$0].height }).max() else { return }
      let middle = across.reduce(CGFloat(0)) { $0 + tops[$1].x } / CGFloat(across.count)
      let left = min(max(middle - width / 2, bounds.minX), bounds.maxX - width)
      let highest = across.map { tops[$0].y }.min() ?? 0
      let lowest = across.map { tops[$0].y }.max() ?? 0
      var rows: [CGFloat] = []
      var y = highest - gap * 5 - height
      while y >= bounds.minY - 1e-6 && rows.count < 16 {
        rows.append(y)
        y -= height / 4
      }
      y = lowest + gap * 5
      while y + height <= bounds.maxY + 1e-6 && rows.count < 48 {
        rows.append(y)
        y += height / 4
      }
      let before = chosen
      for i in group { chosen[i] = nil }
      for top in rows {
        var x = left
        var placed: [(Int, Spot)] = []
        for i in across {
          let rect = CGRect(x: x, y: top, width: sizes[i].width, height: sizes[i].height)
          x += sizes[i].width + spacing
          guard
            let spot = PeakLabels.spot(
              rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others, deepest: deepest),
            fits(spot, for: i)
          else { break }
          chosen[i] = spot
          placed.append((i, spot))
        }
        if placed.count == across.count { return }
        for (i, _) in placed { chosen[i] = nil }
      }
      chosen = before
    }

    /// The cheapest pair of spots for `i` and `j` together, clear of the others, if any costs less than `limit`.
    func bestPair(_ i: Int, _ j: Int, spots: [[Spot]], under limit: CGFloat) -> (Spot, Spot)? {
      let most = 48
      // Only spots that could make a pair under `limit`: past those, none is ever taken.
      let (lowI, lowJ) = (spots[i].first?.cost ?? 0, spots[j].first?.cost ?? 0)
      let first = Array(
        spots[i].lazy.prefix { $0.cost + lowJ < limit }.filter { fits($0, for: i) }.prefix(most))
      let second = Array(
        spots[j].lazy.prefix { $0.cost + lowI < limit }.filter { fits($0, for: j) }.prefix(most))
      guard let cheapest = second.first?.cost else { return nil }
      var best: (cost: CGFloat, pair: (Spot, Spot))?
      for a in first {
        if a.cost + cheapest >= (best?.cost ?? limit) { break }
        for b in second {
          let cost = a.cost + b.cost
          if cost >= (best?.cost ?? limit) { break }
          if Self.apart(a, tops[i], b, tops[j], margin: margin) {
            best = (cost, (a, b))
            break
          }
        }
      }
      return best?.pair
    }
  }

  /// The spots for label `i`, cheapest first: each inside the graph, over no peak's top, priced by where it is from
  /// the peak (right above it, centred, costs nothing) and how much of the held line it covers. `was`: its place
  /// last time, cheaper by what staying is worth.
  static func spots(
    _ i: Int, size: CGSize, tops: [CGPoint], within bounds: CGRect, gap: CGFloat, line: Line, was: CGRect? = nil,
    others: [CGPoint] = [], deepest: CGFloat = .infinity
  ) -> (all: [Spot], kept: Spot?) {
    let top = tops[i]
    let (width, height) = (size.width, size.height)
    let shortest = gap * 5
    let stepX = max(2, width / 8)
    let stepY = max(2, height / 8)
    var spots: [Spot] = []
    spots.reserveCapacity(1500)
    var seen = Set<Int64>()
    func key(_ rect: CGRect) -> Int64 {
      (Int64((rect.minX * 4).rounded()) << 32) ^ (Int64((rect.minY * 4).rounded()) & 0xFFFF_FFFF)
    }
    func consider(_ rect: CGRect) {
      guard seen.insert(key(rect)).inserted else { return }
      if let spot = Self.spot(
        rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others, deepest: deepest)
      {
        spots.append(spot)
      }
    }
    // Its place of last time first (its own size now), cheaper while it's clear.
    var kept: Spot?
    if let was {
      let rect = CGRect(x: was.midX - width / 2, y: was.midY - height / 2, width: width, height: height)
      seen.insert(key(rect))
      if var spot = Self.spot(
        rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others, deepest: deepest)
      {
        spot.cost -= Price.staying
        spots.append(spot)
        kept = spot
      }
    }
    // Over the peak, across: centred, shifted either way up to a width and a half, and flush with the graph's edges.
    var centres: [CGFloat] = [top.x]
    let reach = Int((width * 1.6 / stepX).rounded(.up))
    for k in 1...max(reach, 1) {
      centres.append(top.x + CGFloat(k) * stepX)
      centres.append(top.x - CGFloat(k) * stepX)
    }
    for edge in [bounds.minX + width / 2, bounds.maxX - width / 2] where abs(edge - top.x) <= width * 1.6 {
      centres.append(edge)
    }
    // Shifted as far as it goes with its peak still right under it, and to the middle between its peak and a
    // neighbour's: two peaks too close for a label each right above them share the room, a label to each side.
    if width / 2 - gap > 0 { centres += [top.x + width / 2 - gap, top.x - width / 2 + gap] }
    let margin = max(1, gap / 2)
    for other in tops where other != top && abs(other.x - top.x) < width + margin {
      let middle = (other.x + top.x) / 2
      centres.append(other.x > top.x ? middle - margin / 2 - width / 2 : middle + margin / 2 + width / 2)
    }
    // Above: right above its top, then high enough for an arrow, and higher, up to the graph's top.
    var bottoms: [CGFloat] = [top.y - gap]
    var bottom = top.y - shortest
    while bottom - height >= bounds.minY - 1e-6 {
      bottoms.append(bottom)
      bottom -= stepY
    }
    for bottom in bottoms {
      for centre in centres {
        consider(CGRect(x: centre - width / 2, y: bottom - height, width: width, height: height))
      }
    }
    // Beside, either side, level with its top or a little above or below, right by it or further out.
    for side in [CGFloat(1), -1] {
      for out in 0...10 {
        let x = side > 0 ? top.x + gap + CGFloat(out) * stepX : top.x - gap - width - CGFloat(out) * stepX
        for lift in -4...4 {
          let midY = top.y + CGFloat(lift) * height / 8
          consider(CGRect(x: x, y: midY - height / 2, width: width, height: height))
        }
      }
    }
    // Below, last: under its top, far enough for an arrow.
    var below = top.y + shortest
    while below + height <= bounds.maxY + 1e-6, below <= top.y + deepest + 1e-6 {
      for centre in centres {
        consider(CGRect(x: centre - width / 2, y: below, width: width, height: height))
      }
      below += stepY * 2
    }
    // Cheapest first; of equal ones, the first considered (its place of last time, then the nearer).
    let sorted = spots.enumerated().sorted { ($0.element.cost, $0.offset) < ($1.element.cost, $1.offset) }
    return (sorted.map(\.element), kept)
  }

  /// The spot `rect` for label `i`, priced; nil where it can't go: outside the graph, over a peak's top (with a label
  /// or without, `others`), too far from its peak to be its own and too near for an arrow, or its arrow by another
  /// peak's top.
  static func spot(
    _ rect: CGRect, for i: Int, tops: [CGPoint], within bounds: CGRect, gap: CGFloat, line: Line,
    others: [CGPoint] = [], deepest: CGFloat = .infinity
  ) -> Spot? {
    guard rect.minX >= bounds.minX - 1e-6, rect.maxX <= bounds.maxX + 1e-6, rect.minY >= bounds.minY - 1e-6,
      rect.maxY <= bounds.maxY + 1e-6
    else { return nil }
    // No further under its peak than `deepest`: further, a long arrow across the graph reads as no one's.
    guard rect.minY <= tops[i].y + deepest + 1e-6 else { return nil }
    // Never over the tinySA's own words: a pixel clear of them.
    for words in line.words where rect.insetBy(dx: -1, dy: -1).intersects(words) { return nil }
    let clearance = max(3, gap * 0.75)
    let cleared = rect.insetBy(dx: -clearance, dy: -clearance)
    for other in tops where cleared.contains(other) { return nil }
    // Nor over a top without a label (only a label beside its peak or below reaches down to those, lower than all the
    // labelled ones): the line's every peak shows.
    for other in others where cleared.contains(other) { return nil }
    let top = tops[i]
    let near = gap * 2.5
    let shortest = gap * 5
    let shift = abs(rect.midX - top.x)
    let centred = shift < 0.5
    // Where its arrow would start, and how far off square it leaves that side (0 straight out, up to `steepest`).
    let leaving = Self.leaving(rect, to: top)
    let start = leaving?.from ?? arrow(from: rect, to: top).from
    let length = hypot(top.x - start.x, top.y - start.y)
    let lean = leaving?.lean ?? 1
    // Another peak's top where this label would read as its, right by it: then this one needs an arrow.
    func alone(_ zone: CGRect) -> Bool {
      for (k, other) in tops.enumerated() where k != i && zone.contains(other) { return false }
      return true
    }
    var cost: CGFloat
    var touching = false
    if rect.maxY <= top.y - gap + 0.5 {
      // Above its top.
      let under = top.x >= rect.minX + gap && top.x <= rect.maxX - gap
      let zone = CGRect(x: rect.minX - gap, y: rect.maxY, width: rect.width + 2 * gap, height: near + gap)
      touching = under && rect.maxY >= top.y - near && alone(zone)
      if touching {
        cost = centred ? 0 : Price.shiftedTouching + 2 * shift
      } else if centred {
        cost = Price.centredHigher + length / 2
      } else {
        cost = Price.shiftedArrow + length * slant(lean) + shift / 2
      }
    } else if rect.minY >= top.y + gap - 0.5 {
      // Below its top: over the peak's own line, never right by it.
      cost = Price.below + length * slant(lean)
    } else {
      // Beside it, level with its top.
      let level = top.y >= rect.minY + gap && top.y <= rect.maxY - gap
      let across = top.x < rect.minX ? rect.minX - top.x : top.x - rect.maxX
      guard across >= gap - 0.5 else { return nil }
      let facing = top.x < rect.minX ? rect.minX - near - gap : rect.maxX
      let zone = CGRect(x: facing, y: rect.minY - gap, width: near + gap, height: rect.height + 2 * gap)
      // Nor a top right under it, with a label or without: its own peak off to one side, it would read as that one's.
      let under = CGRect(x: rect.minX, y: rect.maxY, width: rect.width, height: near + gap)
      touching =
        level && across <= near && alone(zone) && alone(under)
        && !others.contains { zone.contains($0) || under.contains($0) }
      if touching {
        cost = Price.besideTouching + abs(rect.midY - top.y) / 2 + across
      } else {
        cost = Price.besideArrow + length * slant(lean)
      }
    }
    if !touching {
      // An arrow leaving no side squarely enough (its peak under a corner) is no arrow.
      guard leaving != nil, length >= shortest else { return nil }
      // Its arrow by no other peak's top (a twin right by its own excepted), which it would seem to point at.
      for (k, other) in tops.enumerated() where k != i && hypot(other.x - top.x, other.y - top.y) > gap * 1.5 {
        if distance(other, from: start, to: top) < gap { return nil }
      }
    }
    cost += Price.covering * CGFloat(line.covered(by: rect))
    return Spot(rect: rect, start: touching ? nil : start, cost: cost)
  }

  /// How much more an arrow costs for each unit of its length, the more it leans off square from the side it leaves
  /// (0 straight out, 1 as far as it may): one that leans reads less clearly as pointing at its peak.
  static func slant(_ lean: CGFloat) -> CGFloat { 1 + 2 * lean * lean }

  /// The most an arrow may lean off square from the side it leaves: 50°, so one leaving the bottom never runs along
  /// the graph, nor one leaving a side straight up or down.
  static let steepest: CGFloat = 50 * .pi / 180

  /// Where an arrow from a label to a peak's top starts: the middle of the side it leaves most squarely (out of the
  /// label, within `steepest` of square), the bottom's or top's when that's as square as a side's; with how far off
  /// Every hard rule a label's box at `rect` breaks, by name, the others where they are: the analyzer's words, a top,
  /// a label or its arrow (by `names`), a label leaving or its peak in the held line, the graph's edge. The flight
  /// recorder says these for the spots near a peak a label didn't take, and the labels replay's LABELS_PROBE.
  public static func refusals(
    _ i: Int, rect: CGRect, tops: [CGPoint], places: [Place], names: [String], taken: [Taken], within bounds: CGRect,
    words: [CGRect], trace: [CGPoint?], others: [CGPoint], gap: CGFloat
  ) -> [String] {
    var found: [String] = []
    if !bounds.insetBy(dx: -1e-6, dy: -1e-6).contains(rect) { found.append("outside the graph") }
    if words.contains(where: { rect.insetBy(dx: -1, dy: -1).intersects($0) }) { found.append("over the analyzer's words") }
    let cleared = rect.insetBy(dx: -max(3, gap * 0.75), dy: -max(3, gap * 0.75))
    for (k, top) in tops.enumerated() where cleared.contains(top) { found.append("over the top of \(names[k])") }
    for top in others where cleared.contains(top) { found.append("over an unlabelled top") }
    let top = tops[i]
    let leaving = Self.leaving(rect, to: top)
    let start = leaving?.from ?? Self.arrow(from: rect, to: top).from
    // Its arrow's own rules, where the spot's rules refuse it (a label touching its peak has no arrow).
    let line = Line(trace, within: bounds, words: words)
    if Self.spot(rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others) == nil {
      let before = found.count
      if leaving == nil { found.append("no side its arrow leaves within 50°") }
      if hypot(top.x - start.x, top.y - start.y) < gap * 5 { found.append("its arrow too short") }
      for (k, other) in tops.enumerated() where k != i && hypot(other.x - top.x, other.y - top.y) > gap * 1.5 {
        if Self.distance(other, from: start, to: top) < gap { found.append("arrow by the top of \(names[k])") }
      }
      if found.count == before, before == 0 { found.append("not a spot by its peak's rules") }
    }
    let margin = max(1, gap / 2)
    let me = Spot(rect: rect, start: start, cost: 0)
    for (j, other) in places.enumerated() where j != i {
      let b = Spot(rect: other.rect, start: other.arrowStart, cost: 0)
      if rect.insetBy(dx: -margin, dy: -margin).intersects(other.rect) {
        found.append("over label \(names[j])")
      } else if !Layout.apart(me, top, b, tops[j], margin: margin) {
        found.append("arrow across or behind label \(names[j])")
      }
    }
    for gone in taken {
      if gone.rect.insetBy(dx: -margin, dy: -margin).intersects(rect) { found.append("over a leaving label") }
      if let arrow = gone.arrow, Self.crosses(arrow.from, arrow.to, rect.insetBy(dx: -margin / 2, dy: -margin / 2)) {
        found.append("a leaving label's arrow through it")
      }
      if Self.crosses(start, top, gone.rect.insetBy(dx: -margin / 2, dy: -margin / 2)) {
        found.append("arrow through a leaving label")
      }
      if let arrow = gone.arrow, Self.intersects(start, top, arrow.from, arrow.to) {
        found.append("arrow across a leaving label's arrow")
      }
      for run in gone.line {
        if zip(run, run.dropFirst()).contains(where: { Self.intersects(start, top, $0, $1) }) {
          found.append("arrow across a leaving label's peak in the held line")
        }
      }
    }
    return found
  
  }

  /// square it leans (0 to 1). Nil when it leaves no side squarely enough (a peak by a corner).
  static func leaving(_ rect: CGRect, to top: CGPoint) -> (from: CGPoint, lean: CGFloat)? {
    let sides = [
      (CGPoint(x: rect.midX, y: rect.maxY), CGVector(dx: 0, dy: 1)),
      (CGPoint(x: rect.midX, y: rect.minY), CGVector(dx: 0, dy: -1)),
      (CGPoint(x: rect.minX, y: rect.midY), CGVector(dx: -1, dy: 0)),
      (CGPoint(x: rect.maxX, y: rect.midY), CGVector(dx: 1, dy: 0)),
    ]
    var best: (from: CGPoint, lean: CGFloat)?
    for (from, out) in sides {
      let (dx, dy) = (top.x - from.x, top.y - from.y)
      let length = hypot(dx, dy)
      guard length > 0 else { continue }
      let along = (dx * out.dx + dy * out.dy) / length  // the cosine of its angle off square
      guard along > 0 else { continue }  // back into the label
      let angle = CGFloat(acos(Double(min(along, 1))))
      guard angle <= steepest + 1e-9 else { continue }
      let lean = angle / steepest
      // The bottom's and top's (first) keep a tie: a label's arrow leaves its bottom or top where it can.
      if lean < (best?.lean ?? .infinity) - 0.05 { best = (from, lean) }
    }
    return best
  }

  /// The arrow from a label away from its peak, to the peak's top: from the middle of the side it leaves most
  /// squarely (`leaving`), else the nearest side's middle.
  public static func arrow(from rect: CGRect, to top: CGPoint) -> (from: CGPoint, to: CGPoint) {
    if let leaving = leaving(rect, to: top) { return (leaving.from, top) }
    if top.y >= rect.maxY { return (CGPoint(x: rect.midX, y: rect.maxY), top) }
    if top.y <= rect.minY { return (CGPoint(x: rect.midX, y: rect.minY), top) }
    return (CGPoint(x: top.x < rect.midX ? rect.minX : rect.maxX, y: rect.midY), top)
  }

  /// Whether the line from `a` to `b` passes through `rect` (a stretch of it inside, not a touch of an edge).
  static func crosses(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> Bool {
    var low: CGFloat = 0
    var high: CGFloat = 1
    let dx = b.x - a.x
    let dy = b.y - a.y
    for side in 0..<4 {
      let p: CGFloat
      let q: CGFloat
      switch side {
      case 0: (p, q) = (-dx, a.x - rect.minX)
      case 1: (p, q) = (dx, rect.maxX - a.x)
      case 2: (p, q) = (-dy, a.y - rect.minY)
      default: (p, q) = (dy, rect.maxY - a.y)
      }
      if p == 0 {
        if q <= 0 { return false }
        continue
      }
      let t = q / p
      if p < 0 { low = max(low, t) } else { high = min(high, t) }
      if low >= high { return false }
    }
    return true
  }

  /// Whether the lines from `a` to `b` and from `c` to `d` cross (each passes from one side of the other to the other).
  static func intersects(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
    func turn(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
      (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
    }
    let first = turn(a, b, c) * turn(a, b, d)
    let second = turn(c, d, a) * turn(c, d, b)
    return first < 0 && second < 0
  }

  /// How far `point` is from the line from `a` to `b`.
  static func distance(_ point: CGPoint, from a: CGPoint, to b: CGPoint) -> CGFloat {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let lengthSquared = dx * dx + dy * dy
    guard lengthSquared > 0 else { return hypot(point.x - a.x, point.y - a.y) }
    let t = min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared, 0), 1)
    return hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy))
  }

  static func inside(_ rect: CGRect, _ bounds: CGRect) -> CGRect {
    var rect = rect
    rect.origin.x = min(max(rect.minX, bounds.minX), max(bounds.maxX - rect.width, bounds.minX))
    rect.origin.y = min(max(rect.minY, bounds.minY), max(bounds.maxY - rect.height, bounds.minY))
    return rect
  }

  /// The held line, column by column across the graph: the highest and lowest it reaches in each, to count the
  /// columns a label would cover.
  struct Line {
    let left: Int
    private var low: [CGFloat]
    private var high: [CGFloat]
    /// The tinySA's own words on the graph (a measurement's readouts, the levels at its right edge), which no label
    /// covers.
    var words: [CGRect] = []

    init(_ points: [CGPoint?], within bounds: CGRect, words: [CGRect] = []) {
      self.words = words
      left = Int(bounds.minX.rounded(.down))
      let count = max(0, Int(bounds.maxX.rounded(.up)) - left + 1)
      low = Array(repeating: .infinity, count: count)
      high = Array(repeating: -.infinity, count: count)
      var previous: CGPoint?
      for point in points {
        guard let point else {
          previous = nil
          continue
        }
        let from = previous ?? point
        previous = point
        let (a, b) = from.x <= point.x ? (from, point) : (point, from)
        let first = max(Int(a.x.rounded(.down)) - left, 0)
        let last = min(Int(b.x.rounded(.up)) - left, count - 1)
        guard first <= last else { continue }
        let span = max(b.x - a.x, 1e-6)
        for column in first...last {
          let x = CGFloat(column + left)
          let t0 = min(max((x - a.x) / span, 0), 1)
          let t1 = min(max((x + 1 - a.x) / span, 0), 1)
          let y0 = a.y + (b.y - a.y) * t0
          let y1 = a.y + (b.y - a.y) * t1
          low[column] = min(low[column], min(y0, y1) - 1)
          high[column] = max(high[column], max(y0, y1) + 1)
        }
      }
    }

    /// The columns where the line passes through `rect`.
    func covered(by rect: CGRect) -> Int {
      guard !low.isEmpty else { return 0 }
      let first = max(Int(rect.minX.rounded(.down)) - left, 0)
      let last = min(Int(rect.maxX.rounded(.up)) - left - 1, low.count - 1)
      guard first <= last else { return 0 }
      var count = 0
      for column in first...last where low[column] <= rect.maxY && high[column] >= rect.minY { count += 1 }
      return count
    }
  }
}

/// Where a picture's labels went last, by their peaks' numbers, for the next picture of the same hold (the window's
/// next frame, a GIF's next moment): a label stays where it was while that spot is clear and no other is clearly
/// better, so labels don't wander from frame to frame.
public final class LabelMemory: @unchecked Sendable {
  private let lock = NSLock()
  private var since: Date?
  private var graph: Graph?
  private var places: [Int: (rect: CGRect, column: Int)] = [:]
  private var forms: [Int: (form: PeakLabels.Form, column: Int)] = [:]

  public init() {}

  /// Another memory holding what this one holds, for a layout tried on the side.
  public func copy() -> LabelMemory {
    let other = LabelMemory()
    lock.locked {
      other.since = since
      other.graph = graph
      other.places = places
      other.forms = forms
    }
    return other
  }

  /// The places of last time for `state`'s peaks: a peak's by its number, while it's where it was within a few
  /// columns (a number freed by a peak gone goes to the next new one, anywhere); none when the hold has started over.
  /// How far a peak may have moved and still be the one its number was: as far as the hold keeps a number on a peak, a
  /// fiftieth of the graph's width (`PeakHold.numbersKept`). Three columns lost a label's place as an RFID burst
  /// widened its held top, and it was laid out afresh, anywhere.
  static func near(_ state: PeakHold.State) -> Int { max(3, (state.graph.right - state.graph.left) / 50) }

  public func previous(for state: PeakHold.State) -> [CGRect?] {
    lock.locked {
      guard since == state.since, graph == state.graph else { return Array(repeating: nil, count: state.peaks.count) }
      return state.peaks.map { peak in
        guard let was = places[peak.number], abs(was.column - peak.column) <= Self.near(state) else { return nil }
        return was.rect
      }
    }
  }

  /// Where the labels went, those clear of the others, and in what form (`forms`, when they have forms).
  public func remember(_ placed: [PeakLabels.Place], forms: [PeakLabels.Form] = [], for state: PeakHold.State) {
    lock.locked {
      since = state.since
      graph = state.graph
      places = [:]
      self.forms = [:]
      for (k, (peak, place)) in zip(state.peaks, placed).enumerated() {
        if k < forms.count { self.forms[peak.number] = (forms[k], peak.column) }
        // One with no clean spot too, a start for the next layout, which takes it only where it's clean
        // (laid out afresh, anywhere, it moved its neighbours: 1.8.0 build 891).
        places[peak.number] = (place.rect, peak.column)
      }
    }
  }

  /// Where a label wanted to go last time but stayed (`PeakLabels.place(forms:)`'s `wantedNow`), by its peak's number.
  private var wanted: [Int: (rect: CGRect, column: Int)] = [:]

  /// The spots `state`'s labels wanted last time, as `previous` finds their places.
  public func wantedMoves(for state: PeakHold.State) -> [CGRect?] {
    lock.locked {
      guard since == state.since, graph == state.graph else { return Array(repeating: nil, count: state.peaks.count) }
      return state.peaks.map { peak in
        guard let was = wanted[peak.number], abs(was.column - peak.column) <= Self.near(state) else { return nil }
        return was.rect
      }
    }
  }

  /// Where `state`'s labels wanted to go this time but stayed.
  public func rememberWanted(_ rects: [CGRect?], for state: PeakHold.State) {
    lock.locked {
      wanted = [:]
      for (peak, rect) in zip(state.peaks, rects) {
        if let rect { wanted[peak.number] = (rect, peak.column) }
      }
    }
  }

  /// The forms of last time for `state`'s peaks, as `previous` finds their places.
  public func previousForms(for state: PeakHold.State) -> [PeakLabels.Form?] {
    lock.locked {
      guard since == state.since, graph == state.graph else { return Array(repeating: nil, count: state.peaks.count) }
      return state.peaks.map { peak in
        guard let was = forms[peak.number], abs(was.column - peak.column) <= Self.near(state) else { return nil }
        return was.form
      }
    }
  }
}
