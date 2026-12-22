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
    public var rect: CGRect { didSet { reach = Self.reach(rect, arrow, line) } }
    public var arrow: (from: CGPoint, to: CGPoint)? { didSet { reach = Self.reach(rect, arrow, line) } }
    /// Its piece of the held line, drawn beneath (its runs of points): no new label's arrow crosses it.
    public var line: [[CGPoint]] { didSet { reach = Self.reach(rect, arrow, line) } }
    /// Its box, its arrow and its piece of the held line together, by their edges (left, top, right, bottom): a label
    /// whose box and arrow keep further than a margin from all of it keeps clear of it (`clear`), with nothing measured.
    private(set) var reach: (CGFloat, CGFloat, CGFloat, CGFloat)

    public init(rect: CGRect, arrow: (from: CGPoint, to: CGPoint)? = nil, line: [[CGPoint]] = []) {
      (self.rect, self.arrow, self.line) = (rect, arrow, line)
      reach = Self.reach(rect, arrow, line)
    }

    static func reach(_ rect: CGRect, _ arrow: (from: CGPoint, to: CGPoint)?, _ line: [[CGPoint]]) -> (
      CGFloat, CGFloat, CGFloat, CGFloat
    ) {
      var (x0, y0, x1, y1) = (rect.lowX, rect.lowY, rect.highX, rect.highY)
      var points = arrow.map { [$0.from, $0.to] } ?? []
      for run in line { points += run }
      for p in points {
        (x0, y0, x1, y1) = (min(x0, p.x), min(y0, p.y), max(x1, p.x), max(y1, p.y))
      }
      return (x0, y0, x1, y1)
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
      // The label's box and arrow more than a margin (and two points) from all of this: none of the tests below can
      // find them meeting.
      var (x0, y0, x1, y1) = (rect.lowX, rect.lowY, rect.highX, rect.highY)
      if let start { (x0, y0, x1, y1) = (min(x0, start.x, top.x), min(y0, start.y, top.y), max(x1, start.x, top.x), max(y1, start.y, top.y)) }
      let apart = margin + 2
      if x1 + apart < reach.0 || reach.2 + apart < x0 || y1 + apart < reach.1 || reach.3 + apart < y0 { return true }
      if self.rect.grown(by: margin).meets(rect) { return false }
      if let arrow, PeakLabels.crosses(arrow.from, arrow.to, rect.grown(by: margin / 2)) { return false }
      if let start {
        if PeakLabels.crosses(start, top, self.rect.grown(by: margin / 2)) { return false }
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
  /// `words`: the tinySA's own words on the graph (`PeakHold.State.words`), which no label covers. Each label in one
  /// form only: `place(forms:)` with that form.
  public static func place(
    _ sizes: [CGSize], at tops: [CGPoint], order: [Int]? = nil, within bounds: CGRect, gap: CGFloat,
    trace: [CGPoint?] = [], previous: [CGRect?] = [], others: [CGPoint] = [], words: [CGRect] = [],
    around taken: [Taken] = []
  ) -> [Place] {
    place(
      forms: sizes.map { [$0] }, [.full], at: tops, order: order, within: bounds, gap: gap, trace: trace,
      previous: previous, others: others, words: words, around: taken
    ).map(\.place)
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
  /// Says why each label took its form (a replay's measure): the label's number in the call, and what happened.
  nonisolated(unsafe) public static var explain: ((Int, String) -> Void)?
  /// Called before each layout a call tries (a test's slow Mac): a layout as slow as it may be gives the same labels.
  nonisolated(unsafe) static var eachTry: (() -> Void)?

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
  /// `forms[k]`), laid out by `LabelSolver`: each at its cheapest clean spot, the oldest peak's first, clean meaning by
  /// every hard rule (`refusals`), clear of every other label and arrow and of the labels leaving (`taken`), no arrow
  /// crossing another or behind a label; a label drawn smaller only where no clean spot for a bigger form is found, and
  /// a label whose spot is still clean staying put (the owner's requirements, 1 and 7).
  ///
  /// `tips`: each peak's real tip where its signal's tips are joined, nil for a single top. A label whose arrow can't
  /// point at its tip from where it went is laid out again to the tip (`toTips`), so the arrows `aimed` gives point at a
  /// tip, never at the valley between a signal's humps.
  ///
  /// `numbers`, the peaks' numbers, and `memory`, what the window or a GIF keeps of its labels: the layout goes by them
  /// to know labels that came or went (`LabelMemory.solver`); `now`, the hold's newest sweep.
  public static func place(
    forms sizes: [[CGSize]], _ forms: [Form], at tops: [CGPoint], order: [Int]? = nil, within bounds: CGRect,
    gap: CGFloat, trace: [CGPoint?] = [], previous: [CGRect?] = [], previousForms: [Form?] = [],
    others: [CGPoint] = [], words: [CGRect] = [], around taken: [Taken] = [],
    givingWay: ((Set<Int>) -> Void)? = nil, tips: [CGPoint?] = [], numbers: [Int] = [],
    memory: LabelMemory? = nil, now: Date? = nil
  ) -> [(place: Place, form: Form)] {
    let outermost = measured != nil && measuring == 0
    let began = outermost ? clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) : 0
    defer {
      if outermost, let measured { measured(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - began) / 1e6) }
    }
    // A label laid out again to its tip (`toTips`) is laid out from what the layout kept of the last drawing, as the
    // first time: its memory is put back before each layout after the first.
    let solver = memory?.solver ?? LabelSolver()
    let kept = LabelSolver()
    kept.take(solver)
    var again = false
    let (placed, gone) = toTips(tops, tips, within: bounds, gap: gap, trace: trace, words: words, others: others, around: taken) {
      at in
      if again { solver.take(kept) }
      again = true
      var given = Set<Int>()
      let placed = LabelSolver.place(
        forms: sizes, forms, at: at, order: order, within: bounds, gap: gap, trace: trace, previous: previous,
        previousForms: previousForms, others: others, words: words, around: taken, numbers: numbers,
        solver: solver, now: now, givingWay: { given = $0 })
      return (placed, given)
    }
    if !gone.isEmpty { givingWay?(gone) }
    return placed
  }

  /// The labels laid out by `layOut` to `tops`, and again with the peak's real tip (`tips`) for each label whose arrow
  /// `aimed` would leave at the middle between a signal's tips, its arrow to the tip not clean from where it went: laid
  /// out to the tip, its spot is judged by its arrow to the tip, by every rule. Up to three times, as one laid out again
  /// may move another, and taken only where no label is smaller than laid out first (the owner's order: whole first)
  /// and no more are on the held line (at 1300 points wide, labels on it rose 286 to 352 with every relayout taken).
  /// The labels and those leaving that gave way. A label right above its peak stays centred between the tips. Laid out
  /// once to the middles, up to 1.8.0 build 991, 129 arrows of the window's ended between a signal's humps on five raw
  /// captures of RFID inventories with the overflow off; every label laid out to its tip drew more labels smaller (121
  /// to 141), and every relayout taken, too (121 to 151).
  static func toTips(
    _ tops: [CGPoint], _ tips: [CGPoint?], within bounds: CGRect, gap: CGFloat, trace: [CGPoint?], words: [CGRect],
    others: [CGPoint], around taken: [Taken],
    layOut: ([CGPoint]) -> (placed: [(place: Place, form: Form)], gone: Set<Int>)
  ) -> (placed: [(place: Place, form: Form)], gone: Set<Int>) {
    var laid = layOut(tops)
    guard tips.contains(where: { $0 != nil }) else { return laid }
    let first = laid.placed.map(\.form)
    let line = Line(trace, within: bounds, words: words)
    func onLine(_ placed: [(place: Place, form: Form)]) -> Int {
      placed.filter { $0.place.rect != .zero && CGFloat(line.covered(by: $0.place.rect)) > $0.place.rect.width / 4 }.count
    }
    let firstOnLine = onLine(laid.placed)
    var at = tops
    for _ in 0..<3 {
      let staying = taken.indices.filter { !laid.gone.contains($0) }.map { taken[$0] }
      let aim = aimed(
        laid.placed.map(\.place), tops: at, tips: tips, within: bounds, gap: gap, trace: trace, words: words,
        others: others, around: staying)
      let short = at.indices.filter { i in
        i < tips.count && i < aim.places.count && tips[i] != nil && aim.places[i].arrowStart != nil
          && aim.tops[i] != tips[i]
      }
      guard !short.isEmpty else { break }
      for i in short { at[i] = tips[i]! }
      let again = layOut(at)
      guard zip(again.placed, first).allSatisfy({ $0.form <= $1 }), onLine(again.placed) <= firstOnLine else { break }
      laid = again
    }
    return laid
  }

  /// The labels with each that isn't right above its peak moved there, centred, a gap above its top with no arrow, where
  /// that's clean by every rule with the others where they are: the owner's first choice, and a label kept beside its
  /// peak or further while right above it was free read as placed badly (1.8.0, an RFID inventory: 910 MHz beside its
  /// peak, right above it clean). A label coming home is no move without reason.
  public static func homed(
    _ placed: [Place], tops: [CGPoint], within bounds: CGRect, gap: CGFloat, trace: [CGPoint?] = [],
    words: [CGRect] = [], others: [CGPoint] = [], around taken: [Taken] = []
  ) -> [Place] {
    var places = placed
    let count = min(places.count, tops.count)
    let line = Line(trace, within: bounds, words: words)
    let margin = max(1, gap / 2)
    for i in 0..<count where places[i].rect != .zero {
      let (rect, top) = (places[i].rect, tops[i])
      let home = CGRect(x: top.x - rect.width / 2, y: top.y - gap - rect.height, width: rect.width, height: rect.height)
      guard abs(rect.midX - home.midX) > 0.5 || abs(rect.midY - home.midY) > 0.5,
        let spot = Self.spot(home, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others),
        spot.start == nil,
        (0..<count).allSatisfy({ j in
          j == i || places[j].rect == .zero
            || Layout.apart(spot, top, Spot(rect: places[j].rect, start: places[j].arrowStart, cost: 0), tops[j], margin: margin)
        }),
        taken.allSatisfy({ $0.clear(of: spot.rect, start: nil, top: top, margin: margin) })
      else { continue }
      explain?(i, "right above its peak: clean there")
      places[i] = Place(rect: spot.rect)
    }
    return places
  }

  /// The labels laid out at `tops`, their arrows aimed at `tips` instead where a peak has one (a signal's tips joined as
  /// one, `PeakHold.Peak.tip`): a label right above stays centred between the tips, and an arrow points at a real tip,
  /// where it's still clean by every rule with the others as they are, from where the label is or a spot hardly further
  /// from its peak (else at the middle, as laid out). The places and the tops their arrows point at.
  public static func aimed(
    _ placed: [Place], tops: [CGPoint], tips: [CGPoint?], within bounds: CGRect, gap: CGFloat, trace: [CGPoint?] = [],
    words: [CGRect] = [], others: [CGPoint] = [], around taken: [Taken] = []
  ) -> (places: [Place], tops: [CGPoint]) {
    guard tips.contains(where: { $0 != nil }) else { return (placed, tops) }
    var (places, aims) = (placed, tops)
    let line = Line(trace, within: bounds, words: words)
    let margin = max(1, gap / 2)
    for i in places.indices where i < tips.count && i < aims.count {
      guard let tip = tips[i], places[i].rect != .zero, places[i].arrowStart != nil else { continue }
      var trying = aims
      trying[i] = tip
      if let spot = Self.spot(places[i].rect, for: i, tops: trying, within: bounds, gap: gap, line: line, others: others),
        places.indices.allSatisfy({ j in
          j == i || places[j].rect == .zero
            || Layout.apart(
              spot, tip, Spot(rect: places[j].rect, start: places[j].arrowStart, cost: 0), aims[j], margin: margin,
              corners: true)
        }),
        taken.allSatisfy({ $0.clear(of: spot.rect, start: spot.start, top: tip, margin: margin) })
      {
        places[i].arrowStart = spot.start
        aims[i] = tip
        continue
      }
      // Its arrow to the tip from where it is isn't clean: the label goes where one to the tip is, the cheapest such
      // spot with the others where they are, its own first, no more than a gap further from its peak than it was laid out; else
      // it stays, its arrow at the middle, and `toTips` lays it out again to the tip. The cheapest spot anywhere took a
      // label laid out near its peak to the bottom of the graph, 7.8 of its heights from it, where room near it was a
      // neighbour's small move away (1.8.0, raw-961 at 1300 points wide: 925 MHz at 32.79 s).
      if let spot = Self.spot(
        for: i, size: places[i].rect.size, tops: trying, among: places.map { $0.rect == .zero ? nil : $0 },
        within: bounds, gap: gap, line: line, was: places[i].rect, others: others, around: taken),
        reach(spot.rect, to: tip) <= reach(places[i].rect, to: aims[i]) + gap
      {
        places[i] = Place(rect: spot.rect, arrowStart: spot.start)
        aims[i] = tip
        continue
      }
      #if DEBUG
        aimsRefused += 1
      #endif
    }
    return (places, aims)
  }
  #if DEBUG
    /// How many arrows `aimed` left at the middle, a real tip's not clean (a replay's count).
    nonisolated(unsafe) public static var aimsRefused = 0
  #endif
  /// Called after each `place(forms:)` with the thread's CPU time it took, in milliseconds (a replay's measure).
  /// Only while `measured` is set, on the one thread a replay lays out on.
  nonisolated(unsafe) public static var measured: ((Double) -> Void)?
  nonisolated(unsafe) static var measuring = 0

  /// How much of a label's corner an arrow may run under, at most: a share of its smaller side, the arrow's run under
  /// it no longer than that and all of it that near one of the label's corners.
  static let cornerShare: CGFloat = 0.3

  /// Each label left smaller, the oldest first, in the biggest form it can take where everything is clean by every rule
  /// but its own arrow, which may run under one other label's corner a little (`throughCorner`): at its spot of last
  /// time first, else the cheapest. The others stay where they are. Whole, with an arrow under a corner, before smaller
  /// (the owner's requirement, 4): a corner let through for a whole layout at once was taken a third of the time on RFID
  /// inventories, the labels went back and forth between the two arrangements, and more were drawn smaller.
  static func wholeByCorner(
    _ placed: [(place: Place, form: Form)], sizes: [[CGSize]], forms: [Form], at tops: [CGPoint], order: [Int],
    within bounds: CGRect, gap: CGFloat, trace: [CGPoint?], words: [CGRect], previous: [CGRect?], others: [CGPoint],
    around taken: [Taken], made: SpotsMade? = nil
  ) -> [(place: Place, form: Form)] {
    var out = placed
    let count = min(out.count, tops.count, sizes.count)
    let line = Line(trace, within: bounds, words: words)
    let margin = max(1, gap / 2)
    func fits(_ i: Int, _ spot: Spot) -> Bool {
      let top = tops[i]
      var corners = 0
      for j in 0..<count where j != i && out[j].place.rect != .zero {
        let other = out[j].place
        if spot.rect.insetBy(dx: -margin, dy: -margin).intersects(other.rect) { return false }
        if let start = other.arrowStart, crosses(start, tops[j], spot.rect.insetBy(dx: -margin / 2, dy: -margin / 2)) {
          return false
        }
        if let start = spot.start {
          if let theirs = other.arrowStart, intersects(start, top, theirs, tops[j]) { return false }
          let box = other.rect.insetBy(dx: -margin / 2, dy: -margin / 2)
          if crosses(start, top, box) {
            guard throughCorner(start, top, box) else { return false }
            corners += 1
            if corners > 1 { return false }
          }
        }
      }
      return taken.allSatisfy { $0.clear(of: spot.rect, start: spot.start, top: top, margin: margin) }
    }
    for i in order where i >= 0 && i < count && out[i].place.rect != .zero {
      guard let now = forms.firstIndex(of: out[i].form), now > 0 else { continue }
      search: for k in 0..<now where k < sizes[i].count {
        let size = sizes[i][k]
        var tried: [CGRect] = []
        if i < previous.count, let was = previous[i], was != .zero {
          tried.append(CGRect(x: was.midX - size.width / 2, y: was.midY - size.height / 2, width: size.width, height: size.height))
        }
        let candidates =
          tried.compactMap { Self.spot($0, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others) }
          + Self.spots(i, size: size, tops: tops, within: bounds, gap: gap, line: line, others: others, made: made).all
        for spot in candidates where fits(i, spot) {
          explain?(i, "\(forms[k]) with its arrow under a corner, not \(forms[now])")
          out[i] = (Place(rect: spot.rect, arrowStart: spot.start), forms[k])
          break search
        }
      }
    }
    return out
  }

  /// Whether the line from `a` to `b` runs under `rect` only through one of its corners, a little (`cornerShare`).
  public static func throughCorner(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> Bool {
    guard let (low, high) = clipped(a, b, rect) else { return false }
    let limit = cornerShare * min(rect.width, rect.height)
    let p = CGPoint(x: a.x + (b.x - a.x) * low, y: a.y + (b.y - a.y) * low)
    let q = CGPoint(x: a.x + (b.x - a.x) * high, y: a.y + (b.y - a.y) * high)
    guard hypot(q.x - p.x, q.y - p.y) <= limit else { return false }
    let corners = [
      CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.minX, y: rect.maxY),
      CGPoint(x: rect.maxX, y: rect.maxY),
    ]
    return corners.contains { c in hypot(p.x - c.x, p.y - c.y) <= limit && hypot(q.x - c.x, q.y - c.y) <= limit }
  }

  /// How near its peak a label must come where it can: within two of its heights. One further, with a clean spot that
  /// near free, goes there (`nearWhereFree`).
  static let nearHeights: CGFloat = 2

  /// Where a whole label of `whole` size within `nearHeights` of its heights of its peak at `top` can be: the room it
  /// needs near its peak, which no other label comes into to be near its own.
  public static func nearZone(top: CGPoint, whole: CGSize) -> CGRect {
    let near = nearHeights * whole.height
    return CGRect(
      x: top.x - near - whole.width, y: top.y - near - whole.height, width: 2 * (near + whole.width),
      height: 2 * (near + whole.height))
  }

  /// The cheapest spot for label `i` at `size` within `nearHeights` of its heights from its peak that's clean by every
  /// rule with the other labels at `places` and those leaving (`taken`): the spots a step of an eighth of its size
  /// apart around its peak. Nil where none is.
  static func nearestClean(
    _ i: Int, size: CGSize, tops: [CGPoint], places: [Place], within bounds: CGRect, gap: CGFloat, line: Line,
    others: [CGPoint], around taken: [Taken], avoiding: [CGRect] = [], reaching: CGFloat? = nil,
    allowing: ((CGRect) -> Bool)? = nil, bottomAtMost: CGFloat? = nil
  ) -> Spot? {
    let top = tops[i]
    // As far as `reaching` from its peak where given, else `nearHeights` of its heights.
    let near = reaching ?? nearHeights * size.height
    let margin = max(1, gap / 2)
    let (stepX, stepY) = (max(2, size.width / 8), max(2, size.height / 8))
    var best: Spot?
    var y = max(bounds.minY, top.y - near - size.height)
    while y <= min(bounds.maxY - size.height, top.y + near) + 1e-6 {
      // `bottomAtMost`, where `allowing` takes only spots whose bottom is at most that: the rows from here down have
      // none.
      if let bottomAtMost, CGRect(x: 0, y: y, width: size.width, height: size.height).maxY > bottomAtMost { break }
      var x = max(bounds.minX, top.x - near - size.width)
      while x <= min(bounds.maxX - size.width, top.x + near) + 1e-6 {
        defer { x += stepX }
        let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
        // The cheapest tests first; a spot priced only where it could beat the best (`spot(_:under:)`).
        guard allowing?(rect) ?? true, reach(rect, to: top) <= near, !avoiding.contains(where: { $0.meets(rect) }),
          let spot = Self.spot(
            rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others,
            under: best?.cost ?? .infinity),
          spot.cost < best?.cost ?? .infinity
        else { continue }
        let clear = places.indices.allSatisfy { j in
          guard j != i, places[j].rect != .zero else { return true }
          let other = places[j]
          return !rect.grown(by: margin).meets(other.rect)
            && Layout.apart(spot, top, Spot(rect: other.rect, start: other.arrowStart, cost: 0), tops[j], margin: margin)
        }
        guard clear, taken.allSatisfy({ $0.clear(of: rect, start: spot.start, top: top, margin: margin) }) else { continue }
        best = spot
      }
      y += stepY
    }
    return best
  }

  /// The labels pressed for room at the top of the graph, by their places in `placed`: each drawn smaller whose whole
  /// label doesn't fit right above its peak under the graph's top line. A whole label further away is fine. The
  /// reference level a division higher would give them room (the owner's requirement, 5): the one rule for it.
  public static func pressedAtTop(
    _ placed: [(place: Place, form: Form)], wholes: [CGSize], tops: [CGPoint], within bounds: CGRect, gap: CGFloat,
    whole: Form = .full
  ) -> [Int] {
    placed.indices.filter { i in
      guard i < wholes.count, i < tops.count, placed[i].place.rect != .zero else { return false }
      guard tops[i].y - gap - wholes[i].height < bounds.minY else { return false }
      return placed[i].form != whole
    }
  }

  /// Where labels may go, in a layout's points from the analyzer's picture's top left (`scale` of them to its pixel):
  /// the graph, a few pixels clear of the left panel's words whose lines run up to it, and the room above the picture
  /// that's drawn there (`above` points of it, the window's or a GIF's own), as high as it goes. Labels never change the
  /// analyzer's range: the room above is the app's own drawing.
  /// With room above the picture, its whole width is the labels' there, over the left panel too (the owner: "the space
  /// above the labels is perfectly viable"): the panel itself stays the analyzer's, with a margin over it (`panel`).
  /// `step`: the layout's search step (`steps`, its gap), so the band's left edge is on the columns the search took
  /// without it: those it searched stay as they were, and the band adds columns over the panel. From the picture's
  /// edge, the band moved every column a search tried: at 1300 points wide with room above, labels in the reverse of
  /// their peaks' order rose from 330 pairs to 549 over five inventories, and 463 with the columns kept.
  public static func bounds(_ graph: Graph, scale: CGFloat, above: CGFloat = 0, step: CGFloat = 0) -> CGRect {
    let inset = CGFloat(panelClearance)
    let top = above > 0 ? -above : CGFloat(graph.top) * scale
    let graphLeft = (CGFloat(graph.left) + inset) * scale
    let left =
      above > 0 ? (step > 0 ? graphLeft.truncatingRemainder(dividingBy: max(2, step)) : 0) : graphLeft
    return CGRect(x: left, y: top, width: CGFloat(graph.right) * scale - left, height: CGFloat(graph.bottom) * scale - top)
  }

  /// The left panel on the picture, as the analyzer's words no label covers, where `bounds` reaches over it: with room
  /// above the picture, and `panelMargin` points over it, so a label above the panel never touches its top word ("+10"
  /// at the reference level). None without.
  public static func panel(_ graph: Graph, scale: CGFloat, above: CGFloat = 0) -> [CGRect] {
    guard above > 0 else { return [] }
    let margin = min(panelMargin, above)
    // Short of where the bounds began without the band by more than the pixel the words keep clear (`spot`): a label
    // flush with that edge, as one right above a peak at the graph's left end is, stays where it was. Ending at it,
    // the panel refused such a spot and the label went higher with an arrow, with the labels after it pushed on.
    let width = (CGFloat(graph.left) + CGFloat(panelClearance)) * scale - 1.5
    return [CGRect(x: 0, y: -margin, width: max(0, width), height: CGFloat(graph.bottom) * scale + margin)]
  }

  /// The left edge clear of the left panel where the band over it takes the bounds past the graph's edge (`panel`, the
  /// one box from the bounds' left side as tall as most of them): where a label flush with the graph's left edge goes,
  /// as it did before the band. The bounds' own left edge without it. The analyzer's own words at the graph's left
  /// edge don't move it: taken too, they moved the layout's spots with the overflow off.
  static func clearLeft(_ bounds: CGRect, words: [CGRect]) -> CGFloat {
    words.filter {
      $0.height > bounds.height / 2 && $0.minX <= bounds.minX + 0.5 && $0.maxX + 1.5 > bounds.minX + 0.5
    }.map { $0.maxX + 1.5 }.max() ?? bounds.minX
  }

  /// Points kept clear over the left panel's top word by a label in the room above it (`panel`): the owner, "a couple
  /// pixel margin there so it's not touching the very top label".
  public static let panelMargin: CGFloat = 3

  /// How much nearer a crowd's fresh layout must be: this share of the layout's distance, and this many heights at
  /// least.
  static let crowdShare: CGFloat = 0.15
  static let crowdMinimum: CGFloat = 1.5
  /// Seconds a label a crowd's layout moved stays out of the next ones, its old spot barred to them.
  public static let crowdHold: TimeInterval = 5

  /// A layout's distance from its peaks, in labels' heights, with 2 more for each label below its peak and 20 for one
  /// not placed; and how many are smaller than `whole` and below their peaks.
  static func farness(
    _ placed: [(place: Place, form: Form)], tops: [CGPoint], whole: Form
  ) -> (heights: CGFloat, smaller: Int, below: Int) {
    var (heights, smaller, below) = (CGFloat(0), 0, 0)
    for (i, label) in placed.enumerated() where i < tops.count {
      let rect = label.place.rect
      guard rect != .zero else {
        heights += 20
        continue
      }
      heights += reach(rect, to: tops[i]) / max(1, rect.height)
      if rect.minY >= tops[i].y - 0.5 {
        below += 1
        heights += 2
      }
      if label.form != whole { smaller += 1 }
    }
    return (heights, smaller, below)
  }

  /// Whether a crowd's fresh layout is clearly nearer its peaks than the one kept: no more labels smaller or below
  /// their peaks, and `crowdShare` of the distance nearer, `crowdMinimum` heights at least.
  public static func clearlyNearer(
    _ fresh: [(place: Place, form: Form)], than kept: [(place: Place, form: Form)], tops: [CGPoint], whole: Form
  ) -> Bool {
    let f = farness(fresh, tops: tops, whole: whole)
    let k = farness(kept, tops: tops, whole: whole)
    guard f.smaller <= k.smaller, f.below <= k.below else { return false }
    return f.heights <= k.heights - max(crowdMinimum, crowdShare * k.heights)
  }

  /// The labels a crowd's fresh layout lays out again: each over 2 heights from its peak, and every label whose peak is
  /// within a width and a half of its peak, or whose box is over its peak's column. A label alone with no clean spot
  /// nearer stays where it is however far (`nearWhereFree` looks for one with the others where they are), and the
  /// owner asked for the neighbours to make room: "903, 904 and 905 can all be lower if they use the space to the
  /// left". Empty where no label is that far.
  public static func loosened(_ placed: [(place: Place, form: Form)], tops: [CGPoint]) -> Set<Int> {
    var loose = Set<Int>()
    let n = min(placed.count, tops.count)
    for i in 0..<n where placed[i].place.rect != .zero {
      let rect = placed[i].place.rect
      guard reach(rect, to: tops[i]) > 2 * rect.height else { continue }
      loose.insert(i)
      for j in 0..<n where j != i && placed[j].place.rect != .zero {
        let other = placed[j].place.rect
        if abs(tops[j].x - tops[i].x) <= 1.5 * rect.width
          || (other.minX - rect.width / 2 <= tops[i].x && tops[i].x <= other.maxX + rect.width / 2
            && other.maxY <= tops[i].y)
        {
          loose.insert(j)
        }
      }
    }
    return loose
  }

  /// The labels `formed` laid out again where a crowd around a label far from its peak is laid out afresh and that's
  /// clearly nearer (`loosened`, `clearlyNearer`), with the labels leaving that gave way, or nil to keep `formed`. For a
  /// layout with room above the picture, the window's and a GIF's alike. A label moved so a moment ago (`memory`,
  /// `crowdHold`) stays out of the next, and none goes back onto the spot it left for it.
  public static func crowdLayout(
    _ formed: [(place: Place, form: Form)], sizes: [[CGSize]], _ forms: [Form], tops: [CGPoint], order: [Int]?,
    within bounds: CGRect, gap: CGFloat, trace: [CGPoint?], previous: [CGRect?], previousForms: [Form?],
    others: [CGPoint], words: [CGRect], taken: [Taken], tips: [CGPoint?], numbers: [Int], memory: LabelMemory,
    at moment: Date
  ) -> (placed: [(place: Place, form: Form)], gone: Set<Int>)? {
    guard previous.contains(where: { $0 != nil }) else { return nil }
    let loose = loosened(formed, tops: tops).filter {
      $0 < numbers.count && memory.crowdLeft(numbers[$0], at: moment, within: crowdHold) == nil
    }
    guard !loose.isEmpty else { return nil }
    var gone = Set<Int>()
    // The layout's memory: the trial from where the layout before it began (marked 0 by the caller), and put back where
    // it isn't taken.
    memory.markSolver(1)
    memory.restoreSolver(0)
    let fresh = place(
      forms: sizes, forms, at: tops, order: order, within: bounds, gap: gap, trace: trace,
      previous: previous.indices.map { loose.contains($0) ? nil : previous[$0] },
      previousForms: previousForms.indices.map { loose.contains($0) ? nil : previousForms[$0] }, others: others,
      words: words, around: taken, givingWay: { gone = $0 }, tips: tips, numbers: numbers, memory: memory, now: moment)
    let moved = formed.indices.filter { i in
      guard i < fresh.count, i < numbers.count else { return false }
      let (was, now) = (formed[i].place.rect, fresh[i].place.rect)
      return was != .zero && now != .zero && hypot(now.midX - was.midX, now.midY - was.midY) > was.height / 2
    }
    let back = moved.contains { i in
      guard let left = memory.crowdLeft(numbers[i], at: moment, within: crowdHold) else { return false }
      return hypot(fresh[i].place.rect.midX - left.midX, fresh[i].place.rect.midY - left.midY) <= left.height / 2
    }
    guard !back, clearlyNearer(fresh, than: formed, tops: tops, whole: forms.first ?? .full) else {
      memory.restoreSolver(1)
      return nil
    }
    memory.noteCrowd(moved.map { (numbers[$0], formed[$0].place.rect) }, at: moment)
    return (fresh, gone)
  }

  /// How far a label at `rect` is from its peak's `top`: from the box's nearest point.
  public static func reach(_ rect: CGRect, to top: CGPoint) -> CGFloat {
    hypot(max(rect.minX - top.x, 0, top.x - rect.maxX), max(rect.minY - top.y, 0, top.y - rect.maxY))
  }

  /// The cheapest clean spot for label `i` in a box of `size`, the other labels where they are (`placed`, nil for
  /// those not placed): its spots near its peak first, then any in the graph, a gap apart, however far from it.
  /// `near`: its spots near its peak, where the caller has them already (`spots` for the same label, size and `was`).
  /// `searched`: what a call's searches keep (`SpotsMade`): each answer, for a search again with the same labels
  /// placed, and the spots on the steps across the graph, the same whatever the labels placed.
  static func spot(
    for i: Int, size: CGSize, tops: [CGPoint], among placed: [Place?], within bounds: CGRect, gap: CGFloat,
    line: Line, was: CGRect?, others: [CGPoint], around taken: [Taken], near made: [Spot]? = nil,
    searched: SpotsMade? = nil
  ) -> Spot? {
    if let searched {
      if let known = searched.found(i, size: size, was: was, among: placed, around: taken) { return known }
      let found = spot(
        for: i, size: size, tops: tops, among: placed, within: bounds, gap: gap, line: line, was: was, others: others,
        around: taken, near: made, grid: searched.grid(i, size: size, within: bounds, gap: gap) { rect in
          Self.spot(rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others)
        })
      searched.note(found, i, size: size, was: was, among: placed, around: taken)
      return found
    }
    return spot(
      for: i, size: size, tops: tops, among: placed, within: bounds, gap: gap, line: line, was: was, others: others,
      around: taken, near: made, grid: nil)
  }

  /// `spot(for:)`, with the spots on the steps across the graph from `grid` where it gives them.
  private static func spot(
    for i: Int, size: CGSize, tops: [CGPoint], among placed: [Place?], within bounds: CGRect, gap: CGFloat,
    line: Line, was: CGRect?, others: [CGPoint], around taken: [Taken], near made: [Spot]?, grid: SpotsMade.Grid?
  ) -> Spot? {
    var layout = Layout(tops: tops, gap: gap, count: tops.count)
    layout.taken = taken
    for (j, place) in placed.enumerated() where j != i && j < tops.count {
      guard let place else { continue }
      layout.chosen[j] = Spot(rect: place.rect, start: place.arrowStart, cost: 0)
    }
    let near =
      made ?? spots(i, size: size, tops: tops, within: bounds, gap: gap, line: line, was: was, others: others).all
    // The label that kept the spot before out asked first (`Layout.fits(_:for:blocker:)`): the same answers, found
    // sooner along steps next to each other.
    var blocker = -1
    if let spot = near.first(where: { layout.fits($0, for: i, blocker: &blocker) }) { return spot }
    var best: Spot?
    // A gap apart across and down, and flush against each label placed, either side and above or below it, where a
    // tight room between two of them is that the steps would pass over (1.8.0: a whole spot 2 pixels wider than the
    // label, between two others, went unfound).
    let edge = layout.margin + 1
    var (xs, ys) = grid.map { ($0.xs, $0.ys) } ?? Self.steps(size, within: bounds, gap: gap)
    // The steps' spots, where `grid` has them: the first `steps` of each row and the first rows.
    let steps = (xs.count, ys.count)
    var flush: ([CGFloat], [CGFloat]) = ([], [])
    for place in placed.compactMap({ $0 }) {
      flush.0 += [place.rect.maxX + edge, place.rect.minX - edge - size.width]
      flush.1 += [place.rect.maxY + edge, place.rect.minY - edge - size.height]
    }
    xs += flush.0.filter { $0 >= bounds.minX - 1e-6 && $0 + size.width <= bounds.maxX + 1e-6 }
    ys += flush.1.filter { $0 >= bounds.minY - 1e-6 && $0 + size.height <= bounds.maxY + 1e-6 }
    // The columns flush against the labels placed, over the grid's rows, from the grid where it keeps them.
    let flushColumns = grid.map { grid in xs[steps.0...].map { grid.column($0) } } ?? []
    for (row, y) in ys.enumerated() {
      // A row of the grid: its spots on the steps, those that are spots by their own rules alone, in order; then the
      // columns flush against the labels placed.
      if let grid, row < steps.1 {
        for spot in grid.rows[row]
        where spot.cost < best?.cost ?? .infinity && layout.fits(spot, for: i, blocker: &blocker) {
          best = spot
        }
        for column in flushColumns.indices {
          guard let spot = flushColumns[column][row], spot.cost < best?.cost ?? .infinity,
            layout.fits(spot, for: i, blocker: &blocker)
          else { continue }
          best = spot
        }
        continue
      }
      // A row flush against a label placed: on the grid's columns from the grid where it keeps it.
      var first = 0
      if let grid {
        let spots = grid.row(y)
        for column in 0..<steps.0 {
          guard let spot = spots[column], spot.cost < best?.cost ?? .infinity,
            layout.fits(spot, for: i, blocker: &blocker)
          else { continue }
          best = spot
        }
        first = steps.0
      }
      for column in first..<xs.count {
        let found = Self.spot(
          CGRect(x: xs[column], y: y, width: size.width, height: size.height), for: i, tops: tops, within: bounds,
          gap: gap, line: line, others: others, under: best?.cost ?? .infinity)
        guard let spot = found, spot.cost < best?.cost ?? .infinity, layout.fits(spot, for: i, blocker: &blocker)
        else { continue }
        best = spot
      }
    }
    return best
  }

  /// The steps a search across the graph goes by (`spot(for:)`), a gap apart across and down, inside the graph.
  static func steps(_ size: CGSize, within bounds: CGRect, gap: CGFloat) -> ([CGFloat], [CGFloat]) {
    let step = max(2, gap)
    let xs = Array(stride(from: bounds.minX, through: bounds.maxX - size.width + 1e-6, by: step))
    let ys = Array(stride(from: bounds.minY, through: bounds.maxY - size.height + 1e-6, by: step))
    return (
      xs.filter { $0 >= bounds.minX - 1e-6 && $0 + size.width <= bounds.maxX + 1e-6 },
      ys.filter { $0 >= bounds.minY - 1e-6 && $0 + size.height <= bounds.maxY + 1e-6 }
    )
  }

  /// The label that kept each of the labels' spots out when last told (a layout's lists, by index; -1 none, -2 the
  /// labels leaving), and how often it had moved then (`moves`, by label): while it hasn't moved since, the spot is
  /// out still.
  final class Witness {
    let sizes: [Int]
    var by: [[Int32]]
    var at: [[Int32]]
    var moves: [Int32]

    init(_ spots: [[Spot]], count: Int) {
      sizes = spots.map(\.count)
      by = [[Int32]](repeating: [], count: spots.count)
      at = by
      moves = [Int32](repeating: 0, count: count)
    }

    func moved(_ i: Int) { moves[i] += 1 }
  }

  /// Whether each label's spots (a layout's lists, by index) are clear of the labels leaving: 0 not told yet, 1 clear,
  /// 2 not.
  final class TakenClear {
    var known: [[Int8]]
    init(_ spots: [[Spot]]) { known = spots.map { [Int8](repeating: 0, count: $0.count) } }
  }

  /// The labels placed so far, and what a spot must keep clear of them.
  struct Layout {
    let tops: [CGPoint]
    let gap: CGFloat
    var chosen: [Spot?] {
      didSet { reaches = chosen.indices.map { i in chosen[i].map { Reach($0, tops[i], margin: margin) } } }
    }
    /// Each chosen label's reach (`Reach`), kept with `chosen`: a spot whose reach meets none of them is apart from all.
    private(set) var reaches: [Reach?]
    /// Labels leaving, still on the screen: taken space, kept clear of as of the labels chosen.
    var taken: [Taken] = [] { didSet { takenReaches = taken.map(\.reach) } }
    /// Each label leaving's reach (`Taken.reach`), kept with `taken`: a spot far from one is clear of it, with nothing
    /// of it copied or measured.
    private var takenReaches: [(CGFloat, CGFloat, CGFloat, CGFloat)] = []
    /// The prices of spots its rows try, shared by the call's layouts that go by the same peaks (`SpotsMade.prices`).
    var prices: SpotsMade.Prices?
    /// Whether each label's own spots are clear of the labels leaving, told once a layout (`clearOfTaken(_:at:for:)`):
    /// `taken` stays the same through a layout and the copies it tries, and a spot is tested again and again.
    var takenClear: TakenClear?

    init(tops: [CGPoint], gap: CGFloat, count: Int) {
      self.tops = tops
      self.gap = gap
      chosen = Array(repeating: nil, count: count)
      reaches = Array(repeating: nil, count: count)
    }

    /// The room kept between two labels, and between a label and another's arrow.
    var margin: CGFloat { max(1, gap / 2) }

    /// A spot's box and its arrow to its peak's top together, a margin wider on every side. Two spots whose reaches
    /// don't meet are apart (`apart`): their boxes are more than a margin apart, neither's arrow comes within half a
    /// margin of the other's box, and the arrows can't cross. Only a quick test before `apart`: it never decides
    /// otherwise.
    struct Reach {
      let minX: CGFloat, minY: CGFloat, maxX: CGFloat, maxY: CGFloat

      init(_ spot: Spot, _ top: CGPoint, margin: CGFloat) {
        var (x0, y0, x1, y1) = (spot.rect.lowX, spot.rect.lowY, spot.rect.highX, spot.rect.highY)
        if let start = spot.start {
          x0 = min(x0, start.x, top.x)
          y0 = min(y0, start.y, top.y)
          x1 = max(x1, start.x, top.x)
          y1 = max(y1, start.y, top.y)
        }
        (minX, minY, maxX, maxY) = (x0 - margin, y0 - margin, x1 + margin, y1 + margin)
      }

      func meets(_ other: Reach) -> Bool {
        !(maxX < other.minX || other.maxX < minX || maxY < other.minY || other.maxY < minY)
      }
    }

    /// Clear of every other label placed and its arrow, its own arrow behind no label and across no arrow.
    func fits(_ spot: Spot, for i: Int) -> Bool {
      guard clearOfTaken(spot, for: i) else { return false }
      let reach = Reach(spot, tops[i], margin: margin)
      for j in chosen.indices where j != i {
        guard let near = reaches[j], reach.meets(near), let other = chosen[j] else { continue }
        if !Self.apart(spot, tops[i], other, tops[j], margin: margin) { return false }
      }
      return true
    }

    /// `fits`, asking first the label that kept the last spot out (`blocker`, -1 for none), and noting the one that
    /// keeps this one out: the same answer, found sooner along a list of spots near each other.
    func fits(_ spot: Spot, at n: Int? = nil, for i: Int, blocker: inout Int) -> Bool {
      guard clearOfTaken(spot, at: n, for: i) else { return false }
      let reach = Reach(spot, tops[i], margin: margin)
      let first = blocker
      if first >= 0, first != i, first < chosen.count, let other = chosen[first], let near = reaches[first],
        reach.meets(near), !Self.apart(spot, tops[i], other, tops[first], margin: margin)
      {
        return false
      }
      for j in chosen.indices where j != i && j != first {
        guard let near = reaches[j], reach.meets(near), let other = chosen[j] else { continue }
        if !Self.apart(spot, tops[i], other, tops[j], margin: margin) {
          blocker = j
          return false
        }
      }
      return true
    }

    /// `fits(_:at:for:blocker:)` for label `i`'s own spot `n`, passing over one kept out by a label that hasn't moved
    /// since (`witness`): that label keeps it out still, whatever the others did.
    func fits(_ spot: Spot, at n: Int, for i: Int, blocker: inout Int, witness: Witness?) -> Bool {
      guard let witness else { return fits(spot, at: n, for: i, blocker: &blocker) }
      if witness.by[i].isEmpty {
        witness.by[i] = [Int32](repeating: -1, count: witness.sizes[i])
        witness.at[i] = [Int32](repeating: 0, count: witness.sizes[i])
      }
      let by = Int(witness.by[i][n])
      if by == -2 { return false }
      if by >= 0, by != i, chosen[by] != nil, witness.moves[by] == witness.at[i][n] {
        blocker = by
        return false
      }
      guard clearOfTaken(spot, at: n, for: i) else {
        witness.by[i][n] = -2
        return false
      }
      if fits(spot, at: n, for: i, blocker: &blocker) { return true }
      if blocker >= 0, blocker != i {
        witness.by[i][n] = Int32(blocker)
        witness.at[i][n] = witness.moves[blocker]
      }
      return false
    }

    /// `clearOfTaken` for label `i`'s spot `n` of its own (`takenClear`'s), told once a layout.
    func clearOfTaken(_ spot: Spot, at n: Int?, for i: Int) -> Bool {
      guard let n, let memo = takenClear, i < memo.known.count, n < memo.known[i].count else {
        return clearOfTaken(spot, for: i)
      }
      let known = memo.known[i][n]
      if known != 0 { return known == 1 }
      let clear = clearOfTaken(spot, for: i)
      memo.known[i][n] = clear ? 1 : 2
      return clear
    }

    func clearOfTaken(_ spot: Spot, for i: Int) -> Bool {
      guard !taken.isEmpty else { return true }
      let (top, margin) = (tops[i], margin)
      // As `Taken.clear` tells first, without it: the spot's box and arrow more than a margin and two points from all of
      // a label leaving.
      var (x0, y0, x1, y1) = (spot.rect.lowX, spot.rect.lowY, spot.rect.highX, spot.rect.highY)
      if let start = spot.start {
        (x0, y0, x1, y1) = (min(x0, start.x, top.x), min(y0, start.y, top.y), max(x1, start.x, top.x), max(y1, start.y, top.y))
      }
      let apart = margin + 2
      for k in takenReaches.indices {
        let reach = takenReaches[k]
        if x1 + apart < reach.0 || reach.2 + apart < x0 || y1 + apart < reach.1 || reach.3 + apart < y0 { continue }
        if !taken[k].clear(of: spot.rect, start: spot.start, top: top, margin: margin) { return false }
      }
      return true
    }

    func clearOfLabels(_ spot: Spot, at n: Int? = nil, for i: Int) -> Bool {
      guard clearOfTaken(spot, at: n, for: i) else { return false }
      for j in chosen.indices where j != i {
        if let other = chosen[j], spot.rect.meets(other.rect) { return false }
      }
      return true
    }

    /// Two spots that can both be taken: the labels apart, neither on the other's arrow, the arrows not crossing.
    static func apart(
      _ a: Spot, _ aTop: CGPoint, _ b: Spot, _ bTop: CGPoint, margin: CGFloat, corners: Bool = false
    ) -> Bool {
      // `corners`: an arrow under the other's corner a little goes (a label kept where `wholeByCorner` put it).
      func runsUnder(_ p: CGPoint, _ q: CGPoint, _ box: CGRect, _ corners: Bool) -> Bool {
        crosses(p, q, box) && !(corners && PeakLabels.throughCorner(p, q, box))
      }
      if a.rect.grown(by: margin).meets(b.rect) { return false }
      if let start = b.start, runsUnder(start, bTop, a.rect.grown(by: margin / 2), corners) {
        return false
      }
      if let start = a.start {
        if runsUnder(start, aTop, b.rect.grown(by: margin / 2), corners) { return false }
        if let other = b.start, intersects(start, aTop, other, bTop) { return false }
      }
      return true
    }

  }

  /// The spots for label `i`, cheapest first: each inside the graph, over no peak's top, priced by where it is from
  /// the peak (right above it, centred, costs nothing) and how much of the held line it covers. `was`: its place
  /// last time, cheaper by what staying is worth.
  /// `byPeak`: only the spots right by its peak, with no arrow, the same as the others' leaving them out.
  static func spots(
    _ i: Int, size: CGSize, tops: [CGPoint], within bounds: CGRect, gap: CGFloat, line: Line, was: CGRect? = nil,
    others: [CGPoint] = [], deepest: CGFloat = .infinity, byPeak: Bool = false, made: SpotsMade? = nil
  ) -> (all: [Spot], kept: Spot?) {
    if let made, !byPeak, deepest == .infinity {
      return made.spots(
        i, size: size, was: was,
        make: {
          Self.spots(i, size: size, tops: tops, within: bounds, gap: gap, line: line, was: nil, others: others, keys: true)
        },
        keep: { rect in
          guard var spot = Self.spot(rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others)
          else { return nil }
          spot.cost -= Price.staying
          return spot
        })
    }
    return spots(
      i, size: size, tops: tops, within: bounds, gap: gap, line: line, was: was, others: others, deepest: deepest,
      byPeak: byPeak, keys: false
    ).0
  }

  /// `spots`, and with `keys`, each spot's key (`SpotsMade.key`), for a call's spots made once.
  private static func spots(
    _ i: Int, size: CGSize, tops: [CGPoint], within bounds: CGRect, gap: CGFloat, line: Line, was: CGRect?,
    others: [CGPoint], deepest: CGFloat = .infinity, byPeak: Bool = false, keys: Bool
  ) -> ((all: [Spot], kept: Spot?), [Int64]) {
    let top = tops[i]
    let (width, height) = (size.width, size.height)
    let shortest = gap * 5
    let stepX = max(2, width / 8)
    let stepY = max(2, height / 8)
    var spots: [Spot] = []
    spots.reserveCapacity(1500)
    // A label's spots considered: a thousand or two.
    var seen = KeyTable<Void>(capacity: 2048)
    func key(_ rect: CGRect) -> Int64 { SpotsMade.key(rect) }
    func consider(_ rect: CGRect) {
      guard seen.insert(key(rect), ()) else { return }
      if let spot = Self.spot(
        rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others, deepest: deepest,
        byPeak: byPeak)
      {
        spots.append(spot)
      }
    }
    // Its place of last time first (its own size now), cheaper while it's clear.
    var kept: Spot?
    if let was {
      let rect = CGRect(x: was.midX - width / 2, y: was.midY - height / 2, width: width, height: height)
      _ = seen.insert(key(rect), ())
      if var spot = Self.spot(
        rect, for: i, tops: tops, within: bounds, gap: gap, line: line, others: others, deepest: deepest,
        byPeak: byPeak)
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
    // Flush with the graph's left edge too where the band over the left panel takes the bounds past it.
    let flush = clearLeft(bounds, words: line.words)
    let edges = [bounds.minX + width / 2, bounds.maxX - width / 2] + (flush > bounds.minX + 0.5 ? [flush + width / 2] : [])
    for edge in edges where abs(edge - top.x) <= width * 1.6 {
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
    // Below, last: under its top, far enough for an arrow (never right by it).
    var below = top.y + shortest
    while !byPeak, below + height <= bounds.maxY + 1e-6, below <= top.y + deepest + 1e-6 {
      for centre in centres {
        consider(CGRect(x: centre - width / 2, y: below, width: width, height: height))
      }
      below += stepY * 2
    }
    // Cheapest first; of equal ones, the first considered (its place of last time, then the nearer).
    let sorted = spots.enumerated().sorted { ($0.element.cost, $0.offset) < ($1.element.cost, $1.offset) }
    return ((sorted.map(\.element), kept), keys ? sorted.map { key($0.element.rect) } : [])
  }

  /// Each label's spots near its peak (`spots`), made once for a call's every layout: the labels kept and laid out
  /// together, and laid out again to settle (`place(forms:)`), go by the same peaks, graph and held line, and only a
  /// label's place of last time differs. Each label's spots are made once without it, and its place of last time put
  /// among them as `spots` would: first of those that cost as much, and a spot made at its key left out.
  final class SpotsMade {
    private struct Label: Hashable {
      let i: Int
      let width: CGFloat
      let height: CGFloat
    }
    private var made: [Label: (spots: [Spot], keys: [Int64])] = [:]

    /// A label's spots on the steps across the graph (`steps`), by row, each by its own rules alone, priced in full:
    /// in each row only the steps that are spots, in order.
    ///
    /// The columns and rows flush against the labels placed (`spot(for:)`) are kept too as they're asked for, by where
    /// they are exactly: the labels placed change little from one search to the next.
    final class Grid {
      let xs: [CGFloat]
      let ys: [CGFloat]
      let rows: [[Spot]]
      private let size: CGSize
      private let price: (CGRect) -> Spot?
      private var columns: [UInt: [Spot?]] = [:]
      private var flushRows: [UInt: [Spot?]] = [:]

      init(xs: [CGFloat], ys: [CGFloat], size: CGSize, price: @escaping (CGRect) -> Spot?) {
        (self.xs, self.ys, self.size, self.price) = (xs, ys, size, price)
        rows = ys.map { y in xs.compactMap { x in price(CGRect(x: x, y: y, width: size.width, height: size.height)) } }
      }

      /// The spots at `x` on each of the grid's rows.
      func column(_ x: CGFloat) -> [Spot?] {
        if let known = columns[x.bitPattern] { return known }
        let made = ys.map { y in price(CGRect(x: x, y: y, width: size.width, height: size.height)) }
        columns[x.bitPattern] = made
        return made
      }

      /// The spots at `y` on each of the grid's columns.
      func row(_ y: CGFloat) -> [Spot?] {
        if let known = flushRows[y.bitPattern] { return known }
        let made = xs.map { x in price(CGRect(x: x, y: y, width: size.width, height: size.height)) }
        flushRows[y.bitPattern] = made
        return made
      }
    }
    private var grids: [Label: Grid] = [:]

    /// Label `i`'s grid at `size`, its spots from `price` (`PeakLabels.spot`), made the first time it's asked.
    func grid(
      _ i: Int, size: CGSize, within bounds: CGRect, gap: CGFloat, price: @escaping (CGRect) -> Spot?
    ) -> Grid {
      let label = Label(i: i, width: size.width, height: size.height)
      if let known = grids[label] { return known }
      let (xs, ys) = PeakLabels.steps(size, within: bounds, gap: gap)
      let grid = Grid(xs: xs, ys: ys, size: size, price: price)
      grids[label] = grid
      return grid
    }

    /// Spots by their own rules (`PeakLabels.spot`) that rows and tiers priced, by label, box and depth exactly, for
    /// layouts of the same labels: the call's own (all its labels, its peaks as they are), or a layout of some of them
    /// (`place(_:at:)`, its peaks those labels' alone, in their order).
    final class Prices {
      private struct Priced: Hashable {
        let i: Int
        let x: UInt, y: UInt, width: UInt, height: UInt, deepest: UInt
      }
      private var table: [Priced: Spot?] = [:]

      func price(_ i: Int, _ rect: CGRect, deepest: CGFloat, make: () -> Spot?) -> Spot? {
        let key = Priced(
          i: i, x: rect.origin.x.bitPattern, y: rect.origin.y.bitPattern, width: rect.size.width.bitPattern,
          height: rect.size.height.bitPattern, deepest: deepest.bitPattern)
        if let known = table[key] { return known }
        let spot = make()
        table[key] = .some(spot)
        return spot
      }
    }
    private var prices: [[Int]: Prices] = [:]

    /// The prices for layouts of `labels`, the call's labels by number in that order (their peaks).
    func prices(for labels: [Int]) -> Prices {
      if let known = prices[labels] { return known }
      let made = Prices()
      prices[labels] = made
      return made
    }

    /// A row's try (`Layout.row`) for labels `members`, by the labels outside it and those leaving: the members' spots,
    /// fewer than the members where it found none.
    private struct RowTry {
      let tiered: Bool
      let outside: [Place?]
      let taken: [Taken]
      let spots: [Spot]
    }
    private var rowTries: [[Int]: [RowTry]] = [:]

    func rowTried(_ members: [Int], tiered: Bool, outside: [Place?], around taken: [Taken]) -> [Spot]? {
      for row in rowTries[members] ?? []
      where row.tiered == tiered && row.outside == outside && Self.same(row.taken, taken) {
        return row.spots
      }
      return nil
    }

    func noteRow(_ spots: [Spot], _ members: [Int], tiered: Bool, outside: [Place?], around taken: [Taken]) {
      rowTries[members, default: []].append(RowTry(tiered: tiered, outside: outside, taken: taken, spots: spots))
    }

    /// A search's answer (`spot(for:)`), by what it went by besides the call's peaks, graph and held line.
    private struct Search {
      let was: CGRect?
      let placed: [Place?]
      let taken: [Taken]
      let found: Spot?
    }
    private var searches: [Label: [Search]] = [:]

    private static func same(_ a: [Taken], _ b: [Taken]) -> Bool {
      a.count == b.count
        && zip(a, b).allSatisfy { x, y in
          x.rect == y.rect && x.arrow?.from == y.arrow?.from && x.arrow?.to == y.arrow?.to
            && (x.arrow == nil) == (y.arrow == nil) && x.line == y.line
        }
    }

    /// The answer of a search for label `i` at `size` already made with the same place of last time, labels placed and
    /// labels leaving: `.some(nil)` where it found none, nil where there's none made.
    func found(_ i: Int, size: CGSize, was: CGRect?, among placed: [Place?], around taken: [Taken]) -> Spot?? {
      let label = Label(i: i, width: size.width, height: size.height)
      for search in searches[label] ?? []
      where search.was == was && search.placed == placed && Self.same(search.taken, taken) {
        return .some(search.found)
      }
      return nil
    }

    func note(_ found: Spot?, _ i: Int, size: CGSize, was: CGRect?, among placed: [Place?], around taken: [Taken]) {
      searches[Label(i: i, width: size.width, height: size.height), default: []].append(
        Search(was: was, placed: placed, taken: taken, found: found))
    }

    /// A spot's key, where `spots` takes each box once.
    static func key(_ rect: CGRect) -> Int64 {
      (Int64((rect.minX * 4).rounded()) << 32) ^ (Int64((rect.minY * 4).rounded()) & 0xFFFF_FFFF)
    }

    /// Label `i`'s spots at `size` with its place of last time `was`: `make`, `spots` itself without a place of last
    /// time, and `keep`, its spot at its place of last time, as `spots` prices it.
    func spots(
      _ i: Int, size: CGSize, was: CGRect?, make: () -> ((all: [Spot], kept: Spot?), [Int64]),
      keep: (CGRect) -> Spot?
    ) -> (all: [Spot], kept: Spot?) {
      let label = Label(i: i, width: size.width, height: size.height)
      let base: (spots: [Spot], keys: [Int64])
      if let known = made[label] {
        base = known
      } else {
        let fresh = make()
        base = (fresh.0.all, fresh.1)
        made[label] = base
      }
      guard let was else { return (base.spots, nil) }
      // Its place of last time alone, as `spots` makes it (its key taken first, kept or not).
      let rect = CGRect(
        x: was.midX - size.width / 2, y: was.midY - size.height / 2, width: size.width, height: size.height)
      let kept = keep(rect)
      let left = Self.key(rect)
      var all: [Spot] = []
      all.reserveCapacity(base.spots.count + 1)
      var waiting = kept
      for (k, spot) in base.spots.enumerated() where base.keys[k] != left {
        if let first = waiting, spot.cost >= first.cost {
          all.append(first)
          waiting = nil
        }
        all.append(spot)
      }
      if let last = waiting { all.append(last) }
      return (all, kept)
    }
  }

  /// The spot `rect` for label `i`, priced; nil where it can't go: outside the graph, over a peak's top (with a label
  /// or without, `others`), too far from its peak to be its own and too near for an arrow, or its arrow by another
  /// peak's top. `byPeak`: nil too where it would need an arrow.
  ///
  /// `under`: nil too where it would cost that or more (the held line's share left to measure only for a spot cheaper
  /// without it), for a search that takes only a spot cheaper than the best so far.
  static func spot(
    _ rect: CGRect, for i: Int, tops: [CGPoint], within bounds: CGRect, gap: CGFloat, line: Line,
    others: [CGPoint] = [], deepest: CGFloat = .infinity, byPeak: Bool = false, under limit: CGFloat = .infinity
  ) -> Spot? {
    // The box's edges, read once.
    let (minX, minY, maxX, maxY) = (rect.lowX, rect.lowY, rect.highX, rect.highY)
    guard minX >= bounds.minX - 1e-6, maxX <= bounds.maxX + 1e-6, minY >= bounds.minY - 1e-6,
      maxY <= bounds.maxY + 1e-6
    else { return nil }
    if byPeak {
      // Where it can't be right by its peak, by the same tests as below, before the rest's work.
      let top = tops[i]
      let near = gap * 2.5
      if maxY <= top.y - gap + 0.5 {
        guard top.x >= minX + gap && top.x <= maxX - gap, maxY >= top.y - near else { return nil }
      } else if minY >= top.y + gap - 0.5 {
        return nil
      } else {
        let across = top.x < minX ? minX - top.x : top.x - maxX
        guard top.y >= minY + gap && top.y <= maxY - gap, across >= gap - 0.5, across <= near else { return nil }
      }
    }
    // No further under its peak than `deepest`: further, a long arrow across the graph reads as no one's.
    guard minY <= tops[i].y + deepest + 1e-6 else { return nil }
    // Never over the tinySA's own words: a pixel clear of them.
    if !line.words.isEmpty {
      let pixelOut = rect.grown(by: 1)
      for words in line.words where pixelOut.meets(words) { return nil }
    }
    let clearance = max(3, gap * 0.75)
    let cleared = rect.grown(by: clearance)
    for other in tops where cleared.holds(other) { return nil }
    // Nor over a top without a label (only a label beside its peak or below reaches down to those, lower than all the
    // labelled ones): the line's every peak shows.
    for other in others where cleared.holds(other) { return nil }
    let top = tops[i]
    let near = gap * 2.5
    let shortest = gap * 5
    let shift = abs(rect.middleX - top.x)
    let centred = shift < 0.5
    // Where its arrow would start, and how far off square it leaves that side (0 straight out, up to `steepest`).
    let leaving = Self.leaving(rect, to: top)
    let start = leaving?.from ?? arrow(from: rect, to: top).from
    let length = hypot(top.x - start.x, top.y - start.y)
    let lean = leaving?.lean ?? 1
    // Another peak's top where this label would read as its, right by it: then this one needs an arrow.
    func alone(_ zone: CGRect) -> Bool {
      for (k, other) in tops.enumerated() where k != i && zone.holds(other) { return false }
      return true
    }
    var cost: CGFloat
    var touching = false
    if maxY <= top.y - gap + 0.5 {
      // Above its top.
      let under = top.x >= minX + gap && top.x <= maxX - gap
      let zone = CGRect(x: minX - gap, y: maxY, width: rect.spanX + 2 * gap, height: near + gap)
      touching = under && maxY >= top.y - near && alone(zone)
      if touching {
        cost = centred ? 0 : Price.shiftedTouching + 2 * shift
      } else if centred {
        cost = Price.centredHigher + length / 2
      } else {
        cost = Price.shiftedArrow + length * slant(lean) + shift / 2
      }
    } else if minY >= top.y + gap - 0.5 {
      // Below its top: over the peak's own line, never right by it.
      cost = Price.below + length * slant(lean)
    } else {
      // Beside it, level with its top.
      let level = top.y >= minY + gap && top.y <= maxY - gap
      let across = top.x < minX ? minX - top.x : top.x - maxX
      guard across >= gap - 0.5 else { return nil }
      let facing = top.x < minX ? minX - near - gap : maxX
      let zone = CGRect(x: facing, y: minY - gap, width: near + gap, height: rect.spanY + 2 * gap)
      // Nor a top right under it, with a label or without: its own peak off to one side, it would read as that one's.
      let under = CGRect(x: minX, y: maxY, width: rect.spanX, height: near + gap)
      touching =
        level && across <= near && alone(zone) && alone(under)
        && !others.contains { zone.holds($0) || under.holds($0) }
      if touching {
        cost = Price.besideTouching + abs(rect.middleY - top.y) / 2 + across
      } else {
        cost = Price.besideArrow + length * slant(lean)
      }
    }
    if !touching {
      guard !byPeak else { return nil }
      // An arrow leaving no side squarely enough (its peak under a corner) is no arrow.
      guard leaving != nil, length >= shortest else { return nil }
      // Its arrow by no other peak's top (a twin right by its own excepted), which it would seem to point at. A top
      // more than a gap and a pixel off the arrow's box is further than a gap from it: no need to measure.
      let (nearX0, nearX1) = (min(start.x, top.x) - gap - 1, max(start.x, top.x) + gap + 1)
      let (nearY0, nearY1) = (min(start.y, top.y) - gap - 1, max(start.y, top.y) + gap + 1)
      for (k, other) in tops.enumerated() where k != i {
        guard other.x > nearX0, other.x < nearX1, other.y > nearY0, other.y < nearY1 else { continue }
        if hypot(other.x - top.x, other.y - top.y) > gap * 1.5, distance(other, from: start, to: top) < gap {
          return nil
        }
      }
    }
    // The held line only adds to the price.
    guard cost < limit else { return nil }
    cost += Price.covering * CGFloat(line.covered(by: rect))
    return Spot(rect: rect, start: touching ? nil : start, cost: cost)
  }

  /// How much more an arrow costs for each unit of its length, the more it leans off square from the side it leaves
  /// (0 straight out, 1 as far as it may): one that leans reads less clearly as pointing at its peak.
  static func slant(_ lean: CGFloat) -> CGFloat { 1 + 2 * lean * lean }

  /// The most an arrow may lean off square from the side it leaves: 50°, so one leaving the bottom never runs along
  /// the graph, nor one leaving a side straight up or down.
  static let steepest: CGFloat = 50 * .pi / 180
  /// The cosine of an angle a millionth of a radian past `steepest`: a side whose cosine to the top is under it leans
  /// past `steepest` by more than `leaving`'s own test allows.
  static let leastAlong = CGFloat(cos(Double(steepest) + 1e-6))

  /// Seconds within which a label doesn't go back onto a spot it left (`notBack`), and how near, in its heights, a spot
  /// counts as that one.
  public static let notBackSeconds: TimeInterval = 5
  static let notBackReach: CGFloat = 1.5

  /// `places` with each label that would go back onto the spot it left a moment ago (`left`, by label) kept where it
  /// was (`previous`) instead, where that's still clean by every rule (`refusals`) with the others as now: the owner,
  /// "nothing goes out and back". A label whose spot broke still goes, and one coming nearer into a spot that opened
  /// still comes, so only a move back from a clean spot is held.
  public static func notBack(
    _ places: [Place], previous: [CGRect?], left: [CGRect?], tops: [CGPoint], within bounds: CGRect, gap: CGFloat,
    trace: [CGPoint?], words: [CGRect], others: [CGPoint], taken: [Taken]
  ) -> [Place] {
    var places = places
    let line = Line(trace, within: bounds, words: words)
    let names = places.indices.map { "#\($0)" }
    func apart(_ a: CGRect, _ b: CGRect) -> CGFloat { hypot(a.midX - b.midX, a.midY - b.midY) }
    for k in places.indices where k < previous.count && k < left.count && k < tops.count {
      guard let was = previous[k], was != .zero, let gone = left[k], places[k].rect != .zero else { continue }
      let now = places[k].rect
      guard apart(now, gone) <= now.height * notBackReach, apart(now, was) > now.height / 2 else { continue }
      guard
        refusals(
          k, rect: was, tops: tops, places: places, names: names, taken: taken, within: bounds, words: words,
          trace: trace, others: others, gap: gap
        ).isEmpty,
        let spot = spot(was, for: k, tops: tops, within: bounds, gap: gap, line: line, others: others)
      else { continue }
      places[k] = Place(rect: was, arrowStart: spot.start)
    }
    return places
  }

  /// `notBack` with the spots left a moment ago from `memory`, by the labels' `numbers`, and this layout's moves noted
  /// there for the next: for a layout with room above the picture, the window's and a GIF's alike.
  /// A label kept so stays there while nothing new comes (`reused`, the same layout's inputs again), however long, for
  /// as long as its spot is clean: let go a moment later, it went back with nothing new.
  public static func notBack(
    _ places: [Place], previous: [CGRect?], numbers: [Int], memory: LabelMemory, at moment: Date, tops: [CGPoint],
    within bounds: CGRect, gap: CGFloat, trace: [CGPoint?], words: [CGRect], others: [CGPoint], taken: [Taken],
    reused: Bool
  ) -> [Place] {
    var kept = places
    if reused {
      // Those kept before, where they were kept.
      let held = numbers.map { memory.heldSpot($0) }
      kept = notBack(
        kept, previous: held, left: held.indices.map { held[$0] == nil ? nil : kept[$0].rect }, tops: tops,
        within: bounds, gap: gap, trace: trace, words: words, others: others, taken: taken)
    } else {
      memory.dropHeld()
      let left = numbers.map { memory.leftSpot($0, at: moment, within: notBackSeconds) }
      kept = notBack(
        places, previous: previous, left: left, tops: tops, within: bounds, gap: gap, trace: trace, words: words,
        others: others, taken: taken)
      for k in kept.indices where k < numbers.count && k < places.count && kept[k].rect != places[k].rect {
        memory.hold(numbers[k], at: kept[k].rect)
      }
    }
    memory.noteMoves(numbers: numbers, before: previous, after: kept.map(\.rect), at: moment)
    return kept
  }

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
    var best: (from: CGPoint, lean: CGFloat)?
    func side(_ from: CGPoint, _ out: CGVector) {
      let (dx, dy) = (top.x - from.x, top.y - from.y)
      let length = hypot(dx, dy)
      guard length > 0 else { return }
      let along = (dx * out.dx + dy * out.dy) / length  // the cosine of its angle off square
      guard along > 0 else { return }  // back into the label
      // Further off square than `steepest` by a millionth of a radian at least: past the test below, no arccosine
      // needed.
      guard along >= leastAlong else { return }
      let angle = CGFloat(acos(Double(min(along, 1))))
      guard angle <= steepest + 1e-9 else { return }
      let lean = angle / steepest
      // The bottom's and top's (first) keep a tie: a label's arrow leaves its bottom or top where it can.
      if lean < (best?.lean ?? .infinity) - 0.05 { best = (from, lean) }
    }
    // Its sides in turn, each read once: bottom, top, left, right.
    let (minX, minY, maxX, maxY, midX, midY) = (rect.lowX, rect.lowY, rect.highX, rect.highY, rect.middleX, rect.middleY)
    side(CGPoint(x: midX, y: maxY), CGVector(dx: 0, dy: 1))
    side(CGPoint(x: midX, y: minY), CGVector(dx: 0, dy: -1))
    side(CGPoint(x: minX, y: midY), CGVector(dx: -1, dy: 0))
    side(CGPoint(x: maxX, y: midY), CGVector(dx: 1, dy: 0))
    return best
  }

  /// The arrow from a label away from its peak, to the peak's top: from the middle of the side it leaves most
  /// squarely (`leaving`), else the nearest side's middle.
  public static func arrow(from rect: CGRect, to top: CGPoint) -> (from: CGPoint, to: CGPoint) {
    if let leaving = leaving(rect, to: top) { return (leaving.from, top) }
    if top.y >= rect.highY { return (CGPoint(x: rect.middleX, y: rect.highY), top) }
    if top.y <= rect.lowY { return (CGPoint(x: rect.middleX, y: rect.lowY), top) }
    return (CGPoint(x: top.x < rect.middleX ? rect.lowX : rect.highX, y: rect.middleY), top)
  }

  /// Whether the line from `a` to `b` passes through `rect` (a stretch of it inside, not a touch of an edge).
  /// The share of the line from `a` to `b` where it enters `rect` and where it leaves it; nil where it misses it.
  static func clipped(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> (CGFloat, CGFloat)? {
    var low: CGFloat = 0
    var high: CGFloat = 1
    let dx = b.x - a.x
    let dy = b.y - a.y
    for (p, q) in [(-dx, a.x - rect.lowX), (dx, rect.highX - a.x), (-dy, a.y - rect.lowY), (dy, rect.highY - a.y)] {
      if p == 0 {
        if q <= 0 { return nil }
        continue
      }
      let t = q / p
      if p < 0 { low = max(low, t) } else { high = min(high, t) }
      if low >= high { return nil }
    }
    return (low, high)
  }

  static func crosses(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> Bool {
    var low: CGFloat = 0
    var high: CGFloat = 1
    let dx = b.x - a.x
    let dy = b.y - a.y
    for side in 0..<4 {
      let p: CGFloat
      let q: CGFloat
      switch side {
      case 0: (p, q) = (-dx, a.x - rect.lowX)
      case 1: (p, q) = (dx, rect.highX - a.x)
      case 2: (p, q) = (-dy, a.y - rect.lowY)
      default: (p, q) = (dy, rect.highY - a.y)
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
    private(set) var low: [CGFloat]
    private(set) var high: [CGFloat]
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

    /// The last row asked (a box's top and bottom), how often in a row, and once asked often, the columns covered up
    /// to each column across it: a search's spots go along a row a step at a time, and each counted its columns again.
    private final class Row {
      var top = CGFloat.nan
      var bottom = CGFloat.nan
      var asked = 0
      var upTo: [Int32] = []
    }
    private let row = Row()
    /// How often a row is asked in a row before its count up to each column is made (a pass across the graph).
    private static let rowAfter = 8

    /// Whether the line runs across an arrow from `start` to `top`, but for its last `spared` before the top, where a
    /// peak's own sides meet it.
    func crosses(from start: CGPoint, to top: CGPoint, spared: CGFloat) -> Bool {
      guard !low.isEmpty else { return false }
      let length = hypot(top.x - start.x, top.y - start.y)
      guard length > spared else { return false }
      let steps = Int((length - spared).rounded(.up))
      for k in 0...steps {
        let t = CGFloat(k) / length
        let (x, y) = (start.x + (top.x - start.x) * t, start.y + (top.y - start.y) * t)
        let column = Int(x.rounded(.down)) - left
        guard column >= 0, column < low.count else { continue }
        if low[column] <= y && high[column] >= y { return true }
      }
      return false
    }

    /// The columns where the line passes through `rect`.
    func covered(by rect: CGRect) -> Int {
      guard !low.isEmpty else { return 0 }
      let first = max(Int(rect.lowX.rounded(.down)) - left, 0)
      let last = min(Int(rect.highX.rounded(.up)) - left - 1, low.count - 1)
      guard first <= last else { return 0 }
      let (top, bottom) = (rect.lowY, rect.highY)
      if top == row.top, bottom == row.bottom {
        if !row.upTo.isEmpty { return Int(row.upTo[last + 1] - row.upTo[first]) }
        row.asked += 1
        if row.asked >= Self.rowAfter {
          var upTo = [Int32](repeating: 0, count: low.count + 1)
          low.withUnsafeBufferPointer { low in
            high.withUnsafeBufferPointer { high in
              for column in low.indices {
                upTo[column + 1] = upTo[column] + (low[column] <= bottom && high[column] >= top ? 1 : 0)
              }
            }
          }
          row.upTo = upTo
          return Int(upTo[last + 1] - upTo[first])
        }
      } else {
        (row.top, row.bottom, row.asked) = (top, bottom, 1)
        row.upTo = []
      }
      return low.withUnsafeBufferPointer { low in
        high.withUnsafeBufferPointer { high in
          var count = 0
          for column in first...last where low[column] <= bottom && high[column] >= top { count += 1 }
          return count
        }
      }
    }
  }
}

/// Where a picture's labels went last, by their peaks' numbers, for the next picture of the same hold (the window's
/// next frame, a GIF's next moment): a label stays where it was while that spot is clear and no other is clearly
/// better, so labels don't wander from frame to frame.
/// The window's labels at a moment (`FrameRecorder.noteLabels`), for a GIF or the editor's preview of that moment to
/// start from: each by its peak's number, its box in the screen's pixels and its peak's column, of the hold since `since`
/// over `graph`. A GIF whose hold goes on from the window's starts with its labels where the window had them.
public struct LabelPlaces: Equatable, Sendable {
  public let time: Date
  public let since: Date?
  public let graph: Graph?
  public let boxes: [Int: CGRect]
  public let columns: [Int: Int]
  /// Each as the window drew it, by its peak's number, for a replay to draw it so again (`asDrawn`).
  public let drawn: [Int: Drawn]

  /// A label as the window drew it, in the screen's pixels.
  public struct Drawn: Equatable, Sendable {
    public var box: CGRect
    public var form: PeakLabels.Form
    /// Its peak's column, and where across the screen its arrow points (a real tip of its signal's): nil with no arrow.
    public var column: Int
    public var aim: CGFloat?
  }

  public init(
    time: Date, since: Date?, graph: Graph?, boxes: [Int: CGRect], columns: [Int: Int], drawn: [Int: Drawn] = [:]
  ) {
    (self.time, self.since, self.graph, self.boxes, self.columns) = (time, since, graph, boxes, columns)
    self.drawn = drawn
  }

  /// The same labels, at another time.
  func at(_ time: Date) -> LabelPlaces {
    LabelPlaces(time: time, since: since, graph: graph, boxes: boxes, columns: columns, drawn: drawn)
  }

  /// The same without how each was drawn.
  var withoutDrawn: LabelPlaces { LabelPlaces(time: time, since: since, graph: graph, boxes: boxes, columns: columns) }

  public static func == (a: LabelPlaces, b: LabelPlaces) -> Bool {
    a.since == b.since && a.graph == b.graph && a.boxes == b.boxes && a.columns == b.columns && a.drawn == b.drawn
  }

  /// `state`'s labels as the window drew them then, for its replay, in a layout `scale` times the screen's pixels:
  /// where each arrow points, the places and the forms, and which of the labels leaving now (`taken`) are in their way
  /// and go at once. `sizes`: each label's in each of `forms`. `room`: the most the window has or can make above the
  /// picture. Nil where they can't all be drawn so, and the replay lays them out: a label the window hadn't drawn, one
  /// of another size now (its words, a window so small that its labels are larger for it), or one above the room.
  public func asDrawn(
    _ state: PeakHold.State, sizes: [[CGSize]], forms: [PeakLabels.Form], scale: CGFloat, room: CGFloat,
    taken: [PeakLabels.Taken] = []
  ) -> (tops: [CGPoint], places: [PeakLabels.Place], forms: [PeakLabels.Form], gone: Set<Int>)? {
    guard !state.peaks.isEmpty else { return ([], [], [], []) }
    guard since == state.since, graph == state.graph, sizes.count == state.peaks.count else { return nil }
    let near = LabelMemory.near(state)
    var (tops, places, chosen): ([CGPoint], [PeakLabels.Place], [PeakLabels.Form]) = ([], [], [])
    for (k, peak) in state.peaks.enumerated() {
      guard let was = drawn[peak.number], abs(was.column - peak.column) <= near,
        let form = forms.firstIndex(of: was.form), form < sizes[k].count
      else { return nil }
      let size = sizes[k][form]
      guard abs(was.box.width * scale - size.width) <= size.width * Self.sameSize,
        abs(was.box.height * scale - size.height) <= size.height * Self.sameSize
      else { return nil }
      let rect = CGRect(
        x: was.box.midX * scale - size.width / 2, y: was.box.midY * scale - size.height / 2, width: size.width,
        height: size.height)
      guard rect.minY >= -room - 1 else { return nil }
      let aim = CGPoint(
        x: was.aim.map { $0 * scale } ?? (CGFloat(peak.column) + 0.5) * scale, y: (CGFloat(peak.row) + 0.5) * scale)
      tops.append(aim)
      places.append(
        PeakLabels.Place(rect: rect, arrowStart: was.aim == nil ? nil : PeakLabels.arrow(from: rect, to: aim).from))
      chosen.append(was.form)
    }
    let gone = taken.indices.filter { i in
      places.indices.contains {
        !taken[i].clear(of: places[$0].rect, start: places[$0].arrowStart, top: tops[$0], margin: 0)
      }
    }
    return (tops, places, chosen, Set(gone))
  }

  /// How much a label's size may differ, of itself, and be the size it was drawn at: a level a figure longer by the
  /// time its layout came, a window scaled a little (its edge stays 2 points).
  static let sameSize: CGFloat = 0.15
}

public final class LabelMemory: @unchecked Sendable {
  private let lock = NSLock()
  private var since: Date?
  private var graph: Graph?
  private var places: [Int: (rect: CGRect, column: Int)] = [:]
  private var forms: [Int: (form: PeakLabels.Form, column: Int)] = [:]
  /// Each label as the window last drew it, by number: its box, where across its arrow points if it had one, its form
  /// and its peak's column (`lastDrawn`). Only for the drawing while a layout is worked out, and for a replay
  /// (`LabelPlaces.drawn`); layouts go by `places`.
  private var drawn: [Int: LabelPlaces.Drawn] = [:]
  private var lastInputs: Inputs?
  /// Whether the places were last set without a layout (`rememberDrawn`, `startOver`).
  private var startsOver = false
  private var lastPlaced: [(place: PeakLabels.Place, form: PeakLabels.Form)] = []
  private var lastStanding: [Int8] = []
  /// What the layout (`LabelSolver`) keeps between layouts.
  let solver = LabelSolver()
  /// The layout's memory as it was at a mark (`markSolver`), to put back (`restoreSolver`): a crowd's trial layout
  /// starts from it as the layout before it did, and leaves nothing behind where it isn't taken.
  private var solverMarks: [Int: LabelSolver] = [:]
  /// Each label's spot before its last move, by number, and when it moved (`PeakLabels.notBack`).
  private var leftSpots: [Int: (left: CGRect, at: Date)] = [:]
  /// Labels `PeakLabels.notBack` kept where they were, by number, until a layout with something new.
  private var heldSpots: [Int: CGRect] = [:]
  /// Labels a crowd's fresh layout moved, by number: the spot each left and when.
  private var crowdMoved: [Int: (left: CGRect, at: Date)] = [:]

  public init() {}

  /// Keeps the layout's memory as it is now under `mark`.
  public func markSolver(_ mark: Int) {
    let copy = LabelSolver()
    copy.take(solver)
    solverMarks[mark] = copy
  }

  /// Puts back the layout's memory kept under `mark` (`markSolver`).
  public func restoreSolver(_ mark: Int) {
    guard let copy = solverMarks[mark] else { return }
    solver.take(copy)
  }

  /// Notes the moves of the labels from `before` to `after` (by number, over half a height) at `time`.
  public func noteMoves(numbers: [Int], before: [CGRect?], after: [CGRect], at time: Date) {
    lock.lock()
    defer { lock.unlock() }
    leftSpots = leftSpots.filter { time.timeIntervalSince($0.value.at) < 60 && $0.value.at <= time }
    for k in numbers.indices where k < before.count && k < after.count {
      guard let was = before[k], was != .zero, after[k] != .zero else { continue }
      if hypot(was.midX - after[k].midX, was.midY - after[k].midY) > was.height / 2 {
        leftSpots[numbers[k]] = (was, time)
      }
    }
  }

  /// The spot label `number` left within `seconds` of `time`, if it moved then.
  public func leftSpot(_ number: Int, at time: Date, within seconds: TimeInterval) -> CGRect? {
    lock.lock()
    defer { lock.unlock() }
    guard let left = leftSpots[number], left.at <= time, time.timeIntervalSince(left.at) < seconds else { return nil }
    return left.left
  }

  /// Label `number` kept where it was by `PeakLabels.notBack`, until a layout with something new.
  public func hold(_ number: Int, at rect: CGRect) { lock.locked { heldSpots[number] = rect } }
  /// Where label `number` was kept by `PeakLabels.notBack`, if it was.
  public func heldSpot(_ number: Int) -> CGRect? { lock.locked { heldSpots[number] } }
  /// Lets go of the labels kept by `PeakLabels.notBack`: a layout with something new decides again.
  public func dropHeld() { lock.locked { heldSpots.removeAll() } }

  /// Notes the labels a crowd's fresh layout moved (`PeakLabels.loosened`), by number, with the spots they left.
  public func noteCrowd(_ moved: [(number: Int, left: CGRect)], at time: Date) {
    lock.lock()
    defer { lock.unlock() }
    crowdMoved = crowdMoved.filter { time.timeIntervalSince($0.value.at) < 30 && $0.value.at <= time }
    for (number, left) in moved { crowdMoved[number] = (left, time) }
  }

  /// The spot label `number` left for a crowd's fresh layout within `seconds` of `time`, if it did.
  public func crowdLeft(_ number: Int, at time: Date, within seconds: TimeInterval) -> CGRect? {
    lock.lock()
    defer { lock.unlock() }
    guard let moved = crowdMoved[number], time.timeIntervalSince(moved.at) < seconds, moved.at <= time else {
      return nil
    }
    return moved.left
  }

  /// What decides where labels go: the peaks' tops and numbers, the labels' sizes in each form, the graph, the
  /// analyzer's words and the labels leaving. The held line under them only prices a spot, and moves a little at almost
  /// every sweep as levels are held: a layout for that alone gave each crowd's cheapest arrangement of the moment, and
  /// labels went out and back with nothing new (1.8.0 build 914, an RFID inventory), and the layouts took a core's 12%.
  public struct Inputs: Equatable {
    struct Leaving: Equatable {
      var rect: CGRect
      var from: CGPoint?
      var to: CGPoint?
      var line: [[CGPoint]]
    }
    var since: Date?
    var numbers: [Int]
    var tops: [CGPoint]
    var sizes: [[CGSize]]
    var forms: [PeakLabels.Form]
    var bounds: CGRect
    var gap: CGFloat
    var words: [CGRect]
    var leaving: [Leaving]

    public init(
      since: Date?, numbers: [Int], tops: [CGPoint], sizes: [[CGSize]], forms: [PeakLabels.Form], bounds: CGRect,
      gap: CGFloat, words: [CGRect], taken: [PeakLabels.Taken]
    ) {
      (self.since, self.numbers, self.tops, self.sizes, self.forms, self.bounds, self.gap, self.words) =
        (since, numbers, tops, sizes, forms, bounds, gap, words)
      leaving = taken.map { Leaving(rect: $0.rect, from: $0.arrow?.from, to: $0.arrow?.to, line: $0.line) }
    }
  }

  /// The last layout's places, where it went by the same `inputs` and none of its labels is over one of the line's
  /// tops without a label (`others`), which a label must keep clear of: laid out again, it would give the same.
  public func reused(_ inputs: Inputs, others: [CGPoint]) -> [(place: PeakLabels.Place, form: PeakLabels.Form)]? {
    lock.locked {
      guard inputs == lastInputs, lastPlaced.count == inputs.tops.count,
        Self.standing(lastPlaced, inputs, others: others) == lastStanding
      else { return nil }
      return lastPlaced
    }
  }

  /// How each label stands by its spot's own rules with the line's tops without a label (`others`) as they are: not
  /// there, refused, right by its peak, or with an arrow. A top without a label come beside one touching its peak, not
  /// only under it, makes it need an arrow: taken again as it was, it showed as touching (1.8.0, a bench of 54 replays:
  /// 49 to 60 pictures).
  static func standing(
    _ placed: [(place: PeakLabels.Place, form: PeakLabels.Form)], _ inputs: Inputs, others: [CGPoint]
  ) -> [Int8] {
    let line = PeakLabels.Line([], within: inputs.bounds, words: inputs.words)
    return placed.indices.map { i in
      let rect = placed[i].place.rect
      guard rect != .zero, i < inputs.tops.count else { return 0 }
      guard
        let spot = PeakLabels.spot(
          rect, for: i, tops: inputs.tops, within: inputs.bounds, gap: inputs.gap, line: line, others: others)
      else { return 1 }
      return spot.start == nil ? 2 : 3
    }
  }

  /// Why the last layout's places can't be taken again for `inputs` (`reused`), in words for the flight recorder: what
  /// differs from what it went by, or the unlabelled top come under a label. Nil when they can.
  public func miss(_ inputs: Inputs, others: [CGPoint]) -> String? {
    lock.locked {
      guard let last = lastInputs else { return "no layout before" }
      var said: [String] = []
      if inputs.since != last.since { said.append("the hold started over") }
      if inputs.numbers != last.numbers { said.append("other peaks") }
      if inputs.numbers == last.numbers, inputs.tops != last.tops {
        let moved = zip(inputs.tops, last.tops).filter { $0 != $1 }
        let rows = moved.filter { $0.x == $1.x }.count
        said.append("\(moved.count) tops moved (\(rows) up or down only)")
      }
      if inputs.sizes != last.sizes { said.append("labels' sizes") }
      if inputs.forms != last.forms { said.append("forms") }
      if inputs.bounds != last.bounds || inputs.gap != last.gap { said.append("the graph") }
      if inputs.words != last.words { said.append("the analyzer's words") }
      if inputs.leaving.count != last.leaving.count {
        said.append("labels leaving \(last.leaving.count) → \(inputs.leaving.count)")
      } else if inputs.leaving != last.leaving {
        let lines = zip(inputs.leaving, last.leaving).filter { $0.rect == $1.rect && $0.line != $1.line }.count
        said.append(lines > 0 ? "\(lines) leaving labels' line pieces" : "labels leaving moved")
      }
      if said.isEmpty, lastPlaced.count != inputs.tops.count { said.append("another count of places") }
      if said.isEmpty {
        let now = Self.standing(lastPlaced, inputs, others: others)
        let changed = zip(now, lastStanding).filter { $0 != $1 }.count
        if changed > 0 { said.append("an unlabelled top by \(changed) labels") }
      }
      return said.isEmpty ? nil : said.joined(separator: ", ")
    }
  }

  /// A layout's places, and what it went by (`reused`).
  public func noteLayout(
    _ inputs: Inputs, _ placed: [(place: PeakLabels.Place, form: PeakLabels.Form)], others: [CGPoint] = []
  ) {
    lock.locked {
      guard !startsOver else { return }
      lastInputs = inputs
      lastPlaced = placed
      lastStanding = Self.standing(placed, inputs, others: others)
    }
  }

  /// Its places scaled by `ratio`: the picture drawn at another size, the labels where they were on it.
  public func rescale(by ratio: CGFloat) {
    lock.locked {
      func scaled(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX * ratio, y: r.minY * ratio, width: r.width * ratio, height: r.height * ratio)
      }
      places = places.mapValues { (scaled($0.rect), $0.column) }
      drawn = drawn.mapValues {
        LabelPlaces.Drawn(box: scaled($0.box), form: $0.form, column: $0.column, aim: $0.aim.map { $0 * ratio })
      }
      lastInputs = nil
      lastPlaced = []
      lastStanding = []
    }
    solver.reset()
  }

  /// Another memory holding what this one holds, for a layout tried on the side.
  public func copy() -> LabelMemory {
    let other = LabelMemory()
    lock.locked {
      other.since = since
      other.graph = graph
      other.places = places
      other.forms = forms
      other.drawn = drawn
      other.lastInputs = lastInputs
      other.lastPlaced = lastPlaced
      other.lastStanding = lastStanding
    }
    other.solver.take(solver)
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
      let from = sources(for: state)
      return state.peaks.indices.map { k in from[k].flatMap { places[$0]?.rect } }
    }
  }

  /// The number whose place each of `state`'s peaks takes: its own, while it's where it was within a few columns
  /// (`near`). When two tops merge, the hold keeps the older number and moves it onto the other's column, and that
  /// top's own number goes (`PeakHold.numbersKept`). The label then took the spot of the top that went, while the
  /// top that went had a spot right at its column: 923 MHz took 924's spot at the top, its arrow running across
  /// 924's, which came back a second later with no room left above (raw-929-kept at 1300 points, 172.9 s). So a peak
  /// that moved takes the place of a number gone that was nearer its column, as that place was laid out for it.
  private func sources(for state: PeakHold.State) -> [Int?] {
    let near = Self.near(state)
    var from: [Int?] = state.peaks.map { peak in
      guard let was = places[peak.number], abs(was.column - peak.column) <= near else { return nil }
      return peak.number
    }
    let numbers = Set(state.peaks.map(\.number))
    var claimed = Set<Int>()
    for (k, peak) in state.peaks.enumerated() {
      guard let own = from[k], let was = places[own] else { continue }
      let moved = abs(was.column - peak.column)
      guard moved > 0 else { continue }
      let gone = places.filter { number, place in
        !numbers.contains(number) && !claimed.contains(number) && abs(place.column - peak.column) < moved
      }
      if let nearest = gone.min(by: {
        (abs($0.value.column - peak.column), $0.key) < (abs($1.value.column - peak.column), $1.key)
      }) {
        from[k] = nearest.key
        claimed.insert(nearest.key)
      }
    }
    return from
  }

  /// Where the labels went, those clear of the others, and in what form (`forms`, when they have forms).
  public func remember(_ placed: [PeakLabels.Place], forms: [PeakLabels.Form] = [], for state: PeakHold.State) {
    lock.locked {
      // A layout begun before a replay's labels were drawn as they were: theirs stay.
      guard !startsOver else { return }
      take(placed, forms: forms, for: state)
    }
  }

  private func take(_ placed: [PeakLabels.Place], forms: [PeakLabels.Form], for state: PeakHold.State) {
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

  /// Its labels at `time`, their boxes taken from a layout `scale` times the screen's pixels to the screen's.
  public func places(scale: CGFloat, at time: Date) -> LabelPlaces? {
    lock.locked {
      guard scale > 0, !places.isEmpty else { return nil }
      let boxes = places.filter { $0.value.rect != .zero }.mapValues {
        CGRect(x: $0.rect.minX / scale, y: $0.rect.minY / scale, width: $0.rect.width / scale, height: $0.rect.height / scale)
      }
      let drawn = drawn.mapValues {
        LabelPlaces.Drawn(
          box: CGRect(
            x: $0.box.minX / scale, y: $0.box.minY / scale, width: $0.box.width / scale, height: $0.box.height / scale),
          form: $0.form, column: $0.column, aim: $0.aim.map { $0 / scale })
      }
      return LabelPlaces(
        time: time, since: since, graph: graph, boxes: boxes, columns: places.mapValues(\.column), drawn: drawn)
    }
  }

  /// The labels of a replay's picture, drawn as they were (`LabelPlaces.asDrawn`), for a layout after it to go on from.
  public func rememberDrawn(_ placed: [PeakLabels.Place], forms: [PeakLabels.Form], for state: PeakHold.State) {
    lock.locked {
      take(placed, forms: forms, for: state)
      lastInputs = nil
      startsOver = true
    }
  }

  /// Before a layout, on its own thread: after places the layout before it didn't give (`rememberDrawn`), it goes by
  /// them alone, none of what the solver kept.
  public func startOver() {
    guard lock.locked({ () -> Bool in defer { startsOver = false }; return startsOver }) else { return }
    solver.reset()
  }

  /// Starts from the window's labels (`LabelPlaces`), for a layout `scale` times the screen's pixels: each label of the
  /// same hold where the window had it, whole, as long as its spot is clean. A memory of another hold (a GIF's own
  /// capture started afresh) finds none of them (`previous`).
  public func seed(_ labels: LabelPlaces, scale: CGFloat, above: CGFloat = 0) {
    lock.locked {
      since = labels.since
      graph = labels.graph
      forms = [:]
      drawn = [:]
      places = [:]
      lastInputs = nil
      lastPlaced = []
      lastStanding = []
      solver.reset()
      for (number, box) in labels.boxes {
        guard let column = labels.columns[number] else { continue }
        // Whole: a GIF's labels take their whole forms where there's room, whatever the window's were.
        forms[number] = (.full, column)
        // `above`: the layout's rows of room above the screen, the screen's top that far down.
        places[number] = (
          CGRect(x: box.minX * scale, y: box.minY * scale + above, width: box.width * scale, height: box.height * scale),
          column
        )
      }
    }
  }

  /// The forms of last time for `state`'s peaks, as `previous` finds their places.
  public func previousForms(for state: PeakHold.State) -> [PeakLabels.Form?] {
    lock.locked {
      guard since == state.since, graph == state.graph else { return Array(repeating: nil, count: state.peaks.count) }
      let from = sources(for: state)
      return state.peaks.indices.map { k in from[k].flatMap { forms[$0]?.form } }
    }
  }

  /// The labels as the window drew them (not a drawing that waited for its layout), by their peaks' numbers: each box,
  /// its form, and where its arrow points (`tops`) if it had one (`lastDrawn`, `LabelPlaces.drawn`).
  public func noteDrawn(
    _ placed: [PeakLabels.Place], forms: [PeakLabels.Form] = [], tops: [CGPoint] = [], for state: PeakHold.State
  ) {
    lock.locked {
      guard since == state.since, graph == state.graph else { return }
      drawn = [:]
      for (k, (peak, place)) in zip(state.peaks, placed).enumerated() where place.rect != .zero {
        drawn[peak.number] = LabelPlaces.Drawn(
          box: place.rect, form: k < forms.count ? forms[k] : .full, column: peak.column,
          aim: place.arrowStart.map { k < tops.count ? tops[k].x : $0.x })
      }
    }
  }

  /// Each of `state`'s peaks' labels as the window last drew it, as `previous` finds their places: the window draws a
  /// label waiting for its layout as it last drew it (`PeakOverlay.asItWas`), where it was and with an arrow or none.
  /// None where its number was another peak's then: `places` can be a layout ahead of what's drawn, its numbers passed
  /// on since. Taken by its number alone, a label stood where another signal's had been, its arrow across the graph to
  /// its own peak (1.8.1, a replay at 20×: 148 of 2,376 drawings, up to 7.4 label heights where no layout had over 2.3).
  public func lastDrawn(for state: PeakHold.State) -> [(rect: CGRect, arrow: Bool)?] {
    lock.locked {
      guard since == state.since, graph == state.graph else { return Array(repeating: nil, count: state.peaks.count) }
      let from = sources(for: state)
      let near = Self.near(state)
      return state.peaks.indices.map { k in
        guard let last = from[k].flatMap({ drawn[$0] }), abs(last.column - state.peaks[k].column) <= near else {
          return nil
        }
        return (last.box, last.aim != nil)
      }
    }
  }
}

/// A rectangle's edges, its wider copy, and whether it meets another or holds a point, worked out as CoreGraphics
/// works them out (the same values, bit for bit) without a call into it for each: the labels' layout asks these
/// millions of times a second, and the calls were a third of its time. Only for a rectangle with no negative size;
/// another, or an empty one where CoreGraphics treats it apart, goes to CoreGraphics.
extension CGRect {
  /// `minX`.
  @inline(__always) var lowX: CGFloat { size.width >= 0 ? origin.x : minX }
  /// `minY`.
  @inline(__always) var lowY: CGFloat { size.height >= 0 ? origin.y : minY }
  /// `maxX`.
  @inline(__always) var highX: CGFloat { size.width >= 0 ? origin.x + size.width : maxX }
  /// `maxY`.
  @inline(__always) var highY: CGFloat { size.height >= 0 ? origin.y + size.height : maxY }
  /// `midX`.
  @inline(__always) var middleX: CGFloat { size.width >= 0 ? origin.x + size.width / 2 : midX }
  /// `midY`.
  @inline(__always) var middleY: CGFloat { size.height >= 0 ? origin.y + size.height / 2 : midY }
  /// `width`.
  @inline(__always) var spanX: CGFloat { size.width >= 0 ? size.width : width }
  /// `height`.
  @inline(__always) var spanY: CGFloat { size.height >= 0 ? size.height : height }

  /// `insetBy(dx: -by, dy: -by)` for `by` at least 0.
  @inline(__always) func grown(by: CGFloat) -> CGRect {
    guard size.width >= 0, size.height >= 0, by >= 0 else { return insetBy(dx: -by, dy: -by) }
    let d = -by
    return CGRect(x: origin.x + d, y: origin.y + d, width: size.width - 2 * d, height: size.height - 2 * d)
  }

  /// `intersects(other)`: rectangles that only touch don't meet.
  @inline(__always) func meets(_ other: CGRect) -> Bool {
    guard size.width > 0, size.height > 0, other.size.width > 0, other.size.height > 0 else { return intersects(other) }
    return origin.x < other.origin.x + other.size.width && other.origin.x < origin.x + size.width
      && origin.y < other.origin.y + other.size.height && other.origin.y < origin.y + size.height
  }

  /// `contains(point)`: its low edges in, its high edges out.
  @inline(__always) func holds(_ point: CGPoint) -> Bool {
    guard size.width > 0, size.height > 0 else { return contains(point) }
    return point.x >= origin.x && point.x < origin.x + size.width && point.y >= origin.y
      && point.y < origin.y + size.height
  }
}

/// A table of values by keys of 64 bits, for the layout's caches of spots by where they are: a dictionary's lookups,
/// with a hash that's a multiply instead of a seeded one, were a tenth of the layout's time. The same answers as a
/// dictionary: a key is found where it was put.
struct KeyTable<Value> {
  private var keys: [Int64] = []
  private var values: [Value?] = []
  private var used: [Bool] = []
  private(set) var count = 0

  init() {}

  /// Room for `capacity` keys before it grows.
  init(capacity: Int) {
    var size = 64
    while size < capacity * 2 { size *= 2 }
    keys = [Int64](repeating: 0, count: size)
    values = [Value?](repeating: nil, count: size)
    used = [Bool](repeating: false, count: size)
  }

  /// Where `key` is, or the empty slot where it would go.
  private func slot(_ key: Int64) -> Int {
    let mask = used.count - 1
    var k = Int(truncatingIfNeeded: (UInt64(bitPattern: key) &* 0x9E37_79B9_7F4A_7C15) >> 32) & mask
    while used[k], keys[k] != key { k = (k + 1) & mask }
    return k
  }

  subscript(key: Int64) -> Value? {
    guard !used.isEmpty else { return nil }
    let k = slot(key)
    return used[k] ? values[k] : nil
  }

  /// Puts `value` at `key` unless the key is there already: whether it was put.
  mutating func insert(_ key: Int64, _ value: Value) -> Bool {
    if (count + 1) * 2 > used.count { grow() }
    let k = slot(key)
    if used[k] { return false }
    (keys[k], values[k], used[k]) = (key, value, true)
    count += 1
    return true
  }

  private mutating func grow() {
    let (oldKeys, oldValues, oldUsed) = (keys, values, used)
    let size = max(64, used.count * 2)
    keys = [Int64](repeating: 0, count: size)
    values = [Value?](repeating: nil, count: size)
    used = [Bool](repeating: false, count: size)
    count = 0
    for k in oldUsed.indices where oldUsed[k] { _ = insert(oldKeys[k], oldValues[k]!) }
  }
}
