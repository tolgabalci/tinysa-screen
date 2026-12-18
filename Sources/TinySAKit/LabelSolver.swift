import CoreGraphics
import Foundation

/// The second label layout (M10, LABELS_ENGINE=m10), the competitor to `PeakLabels`' own, by the same rules and the same
/// entry (`PeakLabels.place(forms:)`), so both run in one build. Point-feature label placement taken as a constraint
/// problem, over each label's candidate spots:
///
/// - Labels whose spots of last time are still clean stay there, in their forms of last time, the oldest first.
/// - Each label that needs a spot takes its cheapest clean one whole, near its peak and then anywhere in the graph (the
///   room above the picture included); where none is clean, the labels around it are freed, a ring at a time, and placed
///   again together by an exact search (branch and bound over bitsets, `Search`), each label's spots spread over the
///   room rather than only its cheapest few, so a crowd whose near room is taken finds the room below or above it.
/// - Still not whole: its crowd in tiers above and below its peaks (`Tiers`, dynamic programming as boundary labeling
///   lays out labels with leaders that may not cross), then a row of neighbours side by side, then its arrow under
///   another label's corner (`PeakLabels.wholeByCorner`), and only then a smaller form. A label at its smallest with no
///   spot makes room by the fewest and newest labels around it taking smaller forms (`makeRoom`).
/// - Every label drawn smaller grows back where it can; a label away from its peak goes right by it where that's clean,
///   or to a cheaper spot by more than staying is worth; one further than two of its heights goes to the nearest clean
///   spot within two heights that's in no other peak's near zone (`PeakLabels.nearZone`).
///
/// A search stops after a count of spots taken, never a time, so a layout is the same on any Mac. What it keeps
/// between layouts (`LabelMemory`'s): whether labels came or went, which decides whether a label drawn smaller looks for
/// room beyond its own near room again, and the labels kept far, which look for a near spot again only when the room
/// around them changed.
final class LabelSolver: @unchecked Sendable {
  private let lock = NSLock()

  /// Spots an exact search may take before it stops, and after the first arrangement it found, to find a cheaper one.
  static let budget = 5_000
  static let improve = 2_000
  /// What moving a label placed before costs, a point: one that must move moves little.
  static let movePenalty = 0.3
  /// A label kept where it was moves to a cheaper spot only for a gain of more than this: small gains, taken and given
  /// back as the room changes, made labels go out and back.
  static let moveGain = 80.0
  /// The owner's questions on the overflow-off scenes (2026-12-15), fixed one at a time; each is on unless its switch says
  /// otherwise, for a replay's comparison. 1 (LABELS_M10_NO_FIX1): a label moved nearer or to a better spot keeps it
  /// (stay-put undoes only a search's side moves), the hysteresis is smaller (`nearerGain`), a far label comes nearer by a
  /// label's height or more past 2 heights too, and another peak's near zone holds room only while its own label is far
  /// or smaller. 2 (LABELS_M10_NO_FIX2): arrows running close or nearly parallel cost (`crowding`). 3
  /// (LABELS_M10_NO_FIX3): a label drawn smaller looks for room with its neighbourhood laid out again at every layout.
  nonisolated(unsafe) static var fix1 = ProcessInfo.processInfo.environment["LABELS_M10_NO_FIX1"] == nil
  nonisolated(unsafe) static var fix2 = ProcessInfo.processInfo.environment["LABELS_M10_NO_FIX2"] == nil
  nonisolated(unsafe) static var fix3 = ProcessInfo.processInfo.environment["LABELS_M10_NO_FIX3"] == nil
  /// Fix 1's parts, each with a switch for finding what a count comes from (a replay's comparison).
  nonisolated(unsafe) static var keepsNearer = ProcessInfo.processInfo.environment["LABELS_M10_F1_NO_KEEP"] == nil
  nonisolated(unsafe) static var smallerGain = ProcessInfo.processInfo.environment["LABELS_M10_F1_NO_GAIN"] == nil
  nonisolated(unsafe) static var freesZones = ProcessInfo.processInfo.environment["LABELS_M10_F1_NO_ZONES"] == nil
  nonisolated(unsafe) static var pastTwo = ProcessInfo.processInfo.environment["LABELS_M10_F1_NO_PAST2"] == nil
  /// With fix 1: the gain a kept label's move needs, past the price's own discount for staying.
  static let nearerGain = 40.0
  /// With fix 2: what a point of an arrow within `crowdGaps` gaps of another arrow costs.
  nonisolated(unsafe) static var crowdCost = Double(ProcessInfo.processInfo.environment["LABELS_M10_CROWD"] ?? "") ?? 1
  static let crowdGaps = 2.0
  /// The most labels in a row side by side (`row`).
  static let rowAtMost = 12
  /// A search's spots for a label: the cheapest in each cell of a grid a sixth of its width by a quarter of its height,
  /// up to these many above its peak, beside it, below it and anywhere else.
  static let shares = [40, 16, 40, 24]
  static let cells = (x: 6.0, y: 4.0)
  /// What a spot below its peak costs more than its price where there's room above the picture: below comes last, after
  /// any clean spot above or beside however long its arrow (the owner's order: right above, higher with an arrow, shifted,
  /// beside, below; and room above before a label goes below its peak). A label below its peak lies on its own line; one
  /// above with a long arrow leaves the line in sight (LABELS_M10_BELOW, 0 for prices alone).
  nonisolated(unsafe) static var belowLast =
    Double(ProcessInfo.processInfo.environment["LABELS_M10_BELOW"] ?? "") ?? 2_000

  // What the last layout had.
  private var lastNumbers = Set<Int>()
  private var lastLeaving = 0
  private var lastExtents: [Int: Box] = [:]
  private var lastFar: [Int: Box] = [:]
  private var lastTops: [Int: CGPoint] = [:]
  private var lastTaken: [CGRect] = []
  private var lastOthers: [CGPoint] = []
  private var lastWords: [CGRect] = []
  private var lastAllTops: [CGPoint] = []
  /// Within a layout: whether labels came or went, searches that found nothing and crowds whose tiers were tried (by
  /// their members and the labels around them, not tried again), and the labels kept where they were.
  private var roomChanged = true
  private var failed = Set<[Int]>()
  private var tiersTried = Set<[Int]>()
  private var keptNow = Set<Int>()
  /// The hold's newest sweep at this layout, and when each label, by its peak's number, last came nearer its peak: with
  /// a `cooldown` (LABELS_M10_COOLDOWN, seconds; off by default), one that came nearer doesn't again for that long. Tried
  /// at 10 s on five raw captures with the overflow off: out-and-backs 15 -> 11 and arrows running close 59 -> 36, but
  /// labels drawn smaller 45 -> 57 and far 2,491 -> 2,573; with it on, out-and-backs 7 -> 8. Not taken.
  private var now: Date?
  private var nearerAt: [Int: Date] = [:]
  nonisolated(unsafe) static var cooldown =
    Double(ProcessInfo.processInfo.environment["LABELS_M10_COOLDOWN"] ?? "") ?? 0

  /// When each peak, by its number, gained its label; and how long a peak's room stays its new label's (`freshAge`,
  /// LABELS_M10_FRESH, seconds; off by default): no label is brought nearer into it meanwhile, since a crowd's next new
  /// label needs room there, and one brought nearer into it was pushed back within 1 to 3 s (the flight recorder's
  /// out-and-backs). Tried at 5 s on five raw captures: with the overflow off, out-and-backs 15 -> 14 but labels drawn
  /// smaller 45 -> 59 and far 2,491 -> 2,570; with it on, out-and-backs 7 -> 6 and far 1,299 -> 1,341. Not taken.
  private var labelSince: [Int: Date] = [:]
  nonisolated(unsafe) static var freshAge = Double(ProcessInfo.processInfo.environment["LABELS_M10_FRESH"] ?? "") ?? 0

  /// The rooms of the peaks other than `i`'s that gained their labels within `freshAge` (`PeakLabels.nearZone`).
  private func freshRooms(but i: Int, _ field: Field) -> [Box] {
    guard Self.freshAge > 0, let now else { return [] }
    let numbers = field.input.numbers
    let g = field.ground
    return (0..<field.n).compactMap { j -> Box? in
      guard j != i, j < numbers.count, let since = labelSince[numbers[j]], now.timeIntervalSince(since) < Self.freshAge
      else { return nil }
      let whole = field.size(j, 0)
      let (ww, wh) = (Double(whole.width), Double(whole.height))
      return Box(x0: g.tx[j] - 2 * wh - ww, y0: g.ty[j] - 3 * wh, x1: g.tx[j] + 2 * wh + ww, y1: g.ty[j] + 3 * wh)
    }
  }

  /// Whether label `i` may come nearer its peak now (`cooldown`).
  private func mayComeNearer(_ i: Int, _ numbers: [Int]) -> Bool {
    guard Self.cooldown > 0, let now, i < numbers.count, let at = nearerAt[numbers[i]] else { return true }
    return now.timeIntervalSince(at) >= Self.cooldown
  }

  private func cameNearer(_ i: Int, _ numbers: [Int]) {
    guard let now, i < numbers.count else { return }
    nearerAt[numbers[i]] = now
  }

  init() {}

  /// What the last layout had dropped: the picture scaled, or another hold.
  func reset() {
    lock.locked {
      lastNumbers = []
      lastLeaving = 0
      lastExtents = [:]
      lastFar = [:]
      lastTops = [:]
      lastTaken = []
      lastOthers = []
      lastWords = []
      lastAllTops = []
      nearerAt = [:]
      labelSince = [:]
    }
  }

  /// What `other` has, for a memory's copy (`LabelMemory.copy`).
  func take(_ other: LabelSolver) {
    let had = other.lock.locked {
      (
        other.lastNumbers, other.lastLeaving, other.lastExtents, other.lastFar, other.lastTops, other.lastTaken,
        other.lastOthers, other.lastWords, other.lastAllTops
      )
    }
    lock.locked {
      (lastNumbers, lastLeaving, lastExtents, lastFar, lastTops, lastTaken, lastOthers, lastWords, lastAllTops) = had
    }
    let (nearer, since) = other.lock.locked { (other.nearerAt, other.labelSince) }
    lock.locked { (nearerAt, labelSince) = (nearer, since) }
  }

  struct Input {
    var sizes: [[CGSize]]
    var numbers: [Int]
    var tops: [CGPoint]
    var order: [Int]
    var bounds: CGRect
    var gap: CGFloat
    var trace: [CGPoint?]
    var previous: [CGRect?]
    var previousForms: [Int?]
    var others: [CGPoint]
    var words: [CGRect]
    var taken: [PeakLabels.Taken]
    var forms: Int
  }

  /// `PeakLabels.place(forms:)` by this layout. `numbers`: the peaks' numbers, by which it knows labels that came or
  /// went; `solver`, what it keeps between layouts (none: each layout as if the first).
  static func place(
    forms sizes: [[CGSize]], _ forms: [PeakLabels.Form], at tops: [CGPoint], order: [Int]?, within bounds: CGRect,
    gap: CGFloat, trace: [CGPoint?], previous: [CGRect?], previousForms: [PeakLabels.Form?], others: [CGPoint],
    words: [CGRect], around taken: [PeakLabels.Taken], numbers: [Int], solver: LabelSolver?, now: Date? = nil,
    givingWay: ((Set<Int>) -> Void)?
  ) -> [(place: PeakLabels.Place, form: PeakLabels.Form)] {
    let count = min(sizes.count, tops.count)
    guard !forms.isEmpty else { return [] }
    let input = Input(
      sizes: sizes.map { Array($0.prefix(forms.count)) }, numbers: numbers.count == count ? numbers : [],
      tops: tops, order: order ?? Array(0..<count), bounds: bounds, gap: gap, trace: trace, previous: previous,
      previousForms: previousForms.map { $0.flatMap { forms.firstIndex(of: $0) } }, others: others, words: words,
      taken: taken, forms: forms.count)
    let solver = solver ?? LabelSolver()
    let (placed, gone) = solver.lock.locked { () -> ([(place: PeakLabels.Place, form: PeakLabels.Form)], Set<Int>) in
      solver.now = now
      return solver.layout(input, forms: forms)
    }
    if !gone.isEmpty { givingWay?(gone) }
    return placed
  }

  private func layout(_ input: Input, forms: [PeakLabels.Form]) -> (
    [(place: PeakLabels.Place, form: PeakLabels.Form)], Set<Int>
  ) {
    // A test's slow Mac (`PeakLabels.eachTry`): a layout as slow as it may be gives the same labels.
    PeakLabels.eachTry?()
    failed = []
    tiersTried = []
    let field = Field(input)
    var s = State(field: field)
    // Labels came or went (or began or stopped leaving): the room changed, so labels drawn smaller search again for
    // room to grow. Otherwise only a clean spot with the others where they are is looked for.
    if let now {
      for number in input.numbers where !lastNumbers.contains(number) && labelSince[number] == nil { labelSince[number] = now }
      let present = Set(input.numbers)
      labelSince = labelSince.filter { present.contains($0.key) }
    }
    let event = input.numbers.isEmpty || Set(input.numbers) != lastNumbers || input.taken.count != lastLeaving
    roomChanged = event
    run(&s, event: event)
    // A label still drawn smaller looks, last, for a bigger form's spot anywhere at half a gap's step: the far spots are a
    // gap apart, and a clean whole spot between them was missed (raw-929, 921 MHz at 159.83 s; raw-961, 907 MHz at
    // 124.39 s in the room above). Smaller only where no whole spot exists (the owner's requirement, 6).
    if Self.finds { findMissed(&s) }
    var gone = Set<Int>()
    // A label drawn smaller only because of labels leaving: those go at once, and it takes the biggest form that has a
    // clean spot without them, the oldest first (the shared rule, as the current layout has it: never smaller for a
    // label fading out).
    if !input.taken.isEmpty {
      gone = growPastLeaving(&s)
      // Labels leaving that went at once leave room a label still smaller may now take whole.
      if Self.finds, !gone.isEmpty, s.placed.contains(where: { ($0?.form ?? 0) > 0 }) {
        var rest = input
        rest.taken = input.taken.indices.filter { !gone.contains($0) }.map { input.taken[$0] }
        findMissed(&s, in: Field(rest))
      }
    }
    var gaveWay = false
    for i in field.order where s.placed[i] == nil {
      gone.formUnion(giveWay(i, &s))
      gaveWay = true
    }
    // A label with no spot at all is placed by giving way (`giveWay`), after the search for whole spots missed: one placed
    // smaller there, or kept smaller, looks again with the labels that gave way gone (raw-958 at 102.85 s with the
    // overflow on, a new label drawn as a tag with a whole spot clean in the room above).
    if Self.finds, gaveWay, s.placed.contains(where: { ($0?.form ?? 0) > 0 }) {
      var rest = input
      rest.taken = input.taken.indices.filter { !gone.contains($0) }.map { input.taken[$0] }
      findMissed(&s, in: Field(rest))
    }
    var out: [(place: PeakLabels.Place, form: PeakLabels.Form)] = input.sizes.indices.map { i in
      guard i < field.n else { return (PeakLabels.Place(rect: .zero), forms[0]) }
      if let c = s.placed[i] { return (PeakLabels.Place(rect: c.rect, arrowStart: c.start), forms[c.form]) }
      // No spot even at its smallest: right above its peak, the least in the way.
      let size = field.size(i, field.last)
      let top = field.tops[i]
      var place = PeakLabels.Place(
        rect: PeakLabels.inside(
          CGRect(x: top.x - size.width / 2, y: top.y - field.gap - size.height, width: size.width, height: size.height),
          field.bounds))
      place.unclear = true
      return (place, forms[field.last])
    }
    // Then a label left smaller takes a bigger form where its own arrow need only run under another label's corner a
    // little, before it's drawn smaller (the owner's requirement, 4).
    if PeakLabels.cornersAllowed, forms.count > 1, out.contains(where: { $0.form != forms[0] || $0.place.unclear }) {
      out = PeakLabels.wholeByCorner(
        out, sizes: input.sizes, forms: forms, at: input.tops, order: field.order, within: input.bounds, gap: input.gap,
        trace: input.trace, words: input.words, previous: input.previous, others: input.others, around: input.taken)
    }
    lastNumbers = Set(input.numbers)
    lastLeaving = input.taken.count
    lastExtents = [:]
    lastFar = [:]
    lastTops = Dictionary(zip(input.numbers, input.tops), uniquingKeysWith: { a, _ in a })
    lastTaken = input.taken.map(\.rect)
    lastOthers = input.others
    lastWords = input.words
    lastAllTops = input.tops
    for (k, number) in input.numbers.enumerated() where k < field.n && out[k].place.rect != .zero {
      let place = out[k].place
      let box = Box(place.rect)
      lastExtents[number] = field.extent(
        box, place.arrowStart != nil, Double(place.arrowStart?.x ?? 0), Double(place.arrowStart?.y ?? 0), k)
      let (tx, ty) = (field.ground.tx[k], field.ground.ty[k])
      let reach = hypot(max(box.x0 - tx, 0, tx - box.x1), max(box.y0 - ty, 0, ty - box.y1))
      // Far, or above its peak over its height from it in the room above the picture (`nearWhereFree`'s two cases): looked
      // at again only where something near it changed.
      let up = Self.bandNearer && Self.fix1 && field.ground.belowLast > 0 && place.arrowStart != nil
        && box.y1 <= ty - field.ground.gap + 0.5 && reach > box.h
      let down = Self.belowNearer && Self.fix1 && field.ground.belowLast > 0 && place.arrowStart != nil
        && box.y0 >= ty + field.ground.gap - 0.5 && reach > box.h
      if reach > 2 * box.h || up || down { lastFar[number] = box }
    }
    return (out, gone)
  }

  // MARK: The layout

  private func run(_ s: inout State, event: Bool) {
    let field = s.field
    let prevForms = (0..<field.n).map { i in i < field.input.previousForms.count ? field.input.previousForms[i] : nil }
    // Every label whose spot of last time is still clean stays, in its form of last time, the oldest first: one whose
    // arrow `wholeByCorner` let under another's corner, too, while that's all that's in its way.
    keptNow = []
    deliberate = []
    for i in field.order {
      guard let f = prevForms[i], f < field.forms, let k = field.kept(i, f), s.fits(k, i, corners: PeakLabels.cornersAllowed)
      else { continue }
      s.placed[i] = k
      keptNow.insert(i)
    }
    var fresh = Set<Int>()
    for i in field.order where s.placed[i] == nil {
      fresh.insert(i)
      place(i, &s)
    }
    grow(&s, event: event, fresh: fresh)
    lifted = []
    // Only with room above the picture: with none, tiers above the peaks rarely find room the layout hadn't.
    if Self.lifts, field.bounds.minY < 0 { lift(&s, fresh: fresh) }
    improveSpots(&s)
  }

  /// Whether a crowd with a label placed below its peak goes in tiers above its peaks where that leaves fewer below
  /// (`lift`): off only for a replay's comparison (LABELS_M10_NO_LIFT).
  nonisolated(unsafe) static var lifts = ProcessInfo.processInfo.environment["LABELS_M10_NO_LIFT"] == nil
  /// The labels `lift` moved this layout, which stay where it put them.
  private var lifted = Set<Int>()

  /// Each label placed afresh below its peak, the oldest first: its crowd (peaks closer than their labels' widths) in
  /// tiers (`Tiers`), each in its form, the labels outside it where they are, taken where fewer of the crowd are below
  /// their peaks. A crowd whose tops sit within a label's width has no spot above for one label alone, its arrow running
  /// behind the labels over its neighbours (the owner's room crowd, 917 to 922 MHz), while the crowd in tiers above,
  /// in the order of its peaks, has every arrow clear. The owner's order: room above before a label goes below its peak.
  private func lift(_ s: inout State, fresh: Set<Int>) {
    let field = s.field
    let g = field.ground
    func below(_ j: Int) -> Bool {
      guard let c = s.placed[j] else { return false }
      return c.box.y0 >= g.ty[j] + g.gap - 0.5
    }
    var tried = Set<[Int]>()
    for i in field.order where fresh.contains(i) && below(i) && !lifted.contains(i) {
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
      // Only the labels placed afresh or below their peaks: those already settled above stay where they are, in the
      // way of the others, so a crowd isn't laid out again for each new label.
      members = members.filter { fresh.contains($0) || below($0) }
      members.sort { field.rank[$0] < field.rank[$1] }
      guard tried.insert(members).inserted, members.allSatisfy({ s.placed[$0] != nil }) else { continue }
      let now = members.filter(below).count
      let forms = members.map { s.placed[$0]!.form }
      var saved: [Int: Cand] = [:]
      for m in members {
        saved[m] = s.placed[m]
        s.placed[m] = nil
      }
      let staying = s
      var tiers = Tiers(field: field, fits: { staying.fits($0, $1) })
      if let found = tiers.run(members, forms: forms) {
        let after = members.indices.filter { found[$0].box.y0 >= g.ty[members[$0]] + g.gap - 0.5 }.count
        if after < now {
          for (k, m) in members.enumerated() { s.placed[m] = found[k] }
          lifted.formUnion(members)
          continue
        }
      }
      for (m, c) in saved { s.placed[m] = c }
    }
  }

  /// Label `i` placed: whole at its cheapest clean spot, else whole with its neighbourhood laid out again, else its crowd
  /// whole in tiers, else a row of its neighbours whole, else the same in each smaller form, else at its smallest with
  /// the labels around it made smaller (`makeRoom`).
  private func place(_ i: Int, _ s: inout State) {
    if let c = s.cheapest(i, 0) {
      s.placed[i] = c
      return
    }
    if let solved = neighbourhood(i, form: 0, &s) {
      for (j, d) in solved { s.placed[j] = d }
      return
    }
    if crowdTiers(i, &s) { return }
    if row(around: i, &s) { return }
    for f in 1..<s.field.forms {
      if let c = s.cheapest(i, f) {
        s.placed[i] = c
        return
      }
      if let solved = neighbourhood(i, form: f, &s) {
        for (j, d) in solved { s.placed[j] = d }
        return
      }
    }
    _ = makeRoom(i, &s)
  }

  /// Every label smaller grows where it can: a clean spot near its peak with the others where they are, every layout;
  /// and when the room changed, or it was placed afresh, anywhere, or with its neighbourhood laid out again, its crowd in
  /// tiers, or a row of its neighbours.
  private func grow(_ s: inout State, event: Bool, fresh: Set<Int>) {
    let field = s.field
    var grew = true
    var rounds = 0
    while grew && rounds < 3 {
      grew = false
      rounds += 1
      for i in field.order {
        guard let c = s.placed[i], c.form > 0 else { continue }
        let searching = Self.fix3 || event || fresh.contains(i) || rounds > 1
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
        if crowdTiers(i, &s) {
          grew = true
          continue
        }
        if row(around: i, &s) {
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

  /// Each label at a better spot with the others where they are: right by its peak where that's clean, or cheaper by
  /// more than staying is worth; then each further than two of its heights near its peak where that's free.
  private func improveSpots(_ s: inout State) {
    let field = s.field
    for _ in 0..<2 {
      var moved = false
      for i in field.order {
        guard let c = s.placed[i] else { continue }
        s.placed[i] = nil
        let staying = s
        // Away from its peak: right by it where any spot there is clean, in its form or a bigger one.
        var home: Cand?
        if c.arrow {
          for f in 0...c.form {
            if let t = field.touchingCands(i, f).first(where: { staying.fits($0, i) }) {
              home = t
              break
            }
          }
        }
        let gain = keptNow.contains(i) ? (Self.fix1 && Self.smallerGain ? Self.nearerGain : Self.moveGain) : 0
        // With fix 2, a spot's arrows crowding others' count with its price; the first few that fit are weighed.
        let now = c.cost + staying.crowding(c, i)
        var better = home
        if better == nil {
          if Self.fix2 {
            var best: (Double, Cand)?
            var looked = 0
            for n in field.nearCands(i, c.form, under: now - gain) where staying.fits(n, i) {
              if let b = best, n.cost >= b.0 { break }
              let total = n.cost + staying.crowding(n, i)
              if total < now - gain - 0.01, total < best?.0 ?? .infinity { best = (total, n) }
              looked += 1
              if looked >= 12 { break }
            }
            better = best?.1
          } else {
            better = field.nearCands(i, c.form, under: c.cost - gain).first(where: {
              staying.fits($0, i) && $0.cost < c.cost - gain - 0.01
            })
          }
        }
        // A move nearer by a label's height or more, held back while it came nearer within `cooldown`.
        if let b = better, Self.fix1, b.box != c.box {
          let (tx, ty) = (field.ground.tx[i], field.ground.ty[i])
          let reachOf = { (b: Box) in hypot(max(b.x0 - tx, 0, tx - b.x1), max(b.y0 - ty, 0, ty - b.y1)) }
          if reachOf(b.box) <= reachOf(c.box) - c.box.h {
            if !mayComeNearer(i, field.input.numbers) || freshRooms(but: i, field).contains(where: { $0.meets(b.box) }) {
              better = nil
            } else {
              cameNearer(i, field.input.numbers)
            }
          }
        }
        if let better {
          s.placed[i] = better
          if better.box != c.box {
            moved = true
            // Kept where it went only where it came nearer its peak by its height or more: stay-put undoes the rest (by
            // half its height, labels went out and back twice as often on five raw captures).
            let (tx, ty) = (field.ground.tx[i], field.ground.ty[i])
            func reach(_ b: Box) -> Double { hypot(max(b.x0 - tx, 0, tx - b.x1), max(b.y0 - ty, 0, ty - b.y1)) }
            if Self.fix1, Self.keepsNearer, reach(better.box) <= reach(c.box) - c.box.h { deliberate.insert(i) }
          }
        } else {
          s.placed[i] = c
        }
      }
      if !moved { break }
    }
    if Self.staysPut { stayPut(&s) }
    nearWhereFree(&s)
    if Self.swaps { swapPlaces(&s) }
  }

  /// Whether two labels with arrows trade places where that makes their arrows shorter or uncrosses them (`swapPlaces`):
  /// off only for a replay's comparison (LABELS_M10_NO_SWAP).
  nonisolated(unsafe) static var swaps = ProcessInfo.processInfo.environment["LABELS_M10_NO_SWAP"] == nil

  /// Whether two labels, one or both away from their peaks, sit in the opposite left and right order to their peaks, by
  /// more than a gap each way: their arrows read as crossed though they don't meet (the owner, raw-929 at 186.13 s).
  static func reversed(_ a: Cand, _ b: Cand, _ gap: Double) -> Bool {
    guard a.arrow || b.arrow else { return false }
    let boxes = a.box.midX - b.box.midX
    let peaks = a.tx - b.tx
    return abs(boxes) > gap && abs(peaks) > gap && (boxes > 0) != (peaks > 0)
  }

  /// Two neighbouring labels, one or both away from their peaks, that read as crossed (their arrows cross, or they sit in
  /// the opposite left and right order to their peaks: `reversed`) are placed again as a pair, each in its form, with the
  /// others where they are: each in turn the cheapest clean spot, in both orders, or each centred where the other was,
  /// both within two of their heights of their peaks.
  /// The arrangement with the shortest arrows that no longer reads as crossed is taken, their arrows together no longer
  /// by a label's height. And any two trade places where neither arrow comes longer and both together come a gap shorter
  /// (a label right by its peak has none). A label kept where it was, and one placed around it, were never placed
  /// together otherwise (the owner: raw-948 at 295.29 s, 915 MHz above 916's peak and 916 below 915's, where 916 goes
  /// right above its peak once 915 goes below; raw-929 at 186.13 s, 923 and 924).
  private func swapPlaces(_ s: inout State) {
    let field = s.field
    let gap = Double(field.gap)
    func length(_ c: Cand) -> Double { c.arrow ? hypot(c.tx - c.sx, c.ty - c.sy) : 0 }
    func crosses(_ a: Cand, _ b: Cand) -> Bool {
      func side(_ px: Double, _ py: Double, _ qx: Double, _ qy: Double, _ rx: Double, _ ry: Double) -> Double {
        (qx - px) * (ry - py) - (qy - py) * (rx - px)
      }
      let d1 = side(a.sx, a.sy, a.tx, a.ty, b.sx, b.sy)
      let d2 = side(a.sx, a.sy, a.tx, a.ty, b.tx, b.ty)
      let d3 = side(b.sx, b.sy, b.tx, b.ty, a.sx, a.sy)
      let d4 = side(b.sx, b.sy, b.tx, b.ty, a.tx, a.ty)
      return a.arrow && b.arrow && d1 * d2 < 0 && d3 * d4 < 0
    }
    func moved(_ i: Int, _ c: Cand, to other: Cand) -> Cand? {
      let size = field.size(i, c.form)
      let (w, h) = (Double(size.width), Double(size.height))
      return field.cand(i, c.form, Box(x: other.box.midX - w / 2, y: other.box.midY - h / 2, w: w, h: h))
    }
    for (k, i) in field.order.enumerated() {
      for j in field.order.dropFirst(k + 1) {
        guard let ci = s.placed[i], let cj = s.placed[j], ci.arrow || cj.arrow else { continue }
        // Neighbours only.
        guard abs(ci.box.midX - cj.box.midX) < 3 * (ci.box.w + cj.box.w),
          abs(ci.box.midY - cj.box.midY) < 6 * (ci.box.h + cj.box.h)
        else { continue }
        let read = crosses(ci, cj) || Self.reversed(ci, cj, gap)
        let before = length(ci) + length(cj)
        var t = s
        t.placed[i] = nil
        t.placed[j] = nil
        var options: [(Cand, Cand)] = []
        if let ni = moved(i, ci, to: cj), let nj = moved(j, cj, to: ci), t.fits(ni, i) {
          var u = t
          u.placed[i] = ni
          if u.fits(nj, j) { options.append((ni, nj)) }
        }
        if read {
          for (a, b) in [(i, j), (j, i)] {
            var u = t
            guard let ca = u.cheapest(a, (a == i ? ci : cj).form) else { continue }
            u.placed[a] = ca
            guard let cb = u.cheapest(b, (b == i ? ci : cj).form) else { continue }
            options.append(a == i ? (ca, cb) : (cb, ca))
          }
        }
        // Near their peaks only: a pair placed far takes room a crowd needs whole (raw-961 at 91.99 s, 906 MHz smaller).
        func near(_ c: Cand) -> Bool {
          hypot(max(c.box.x0 - c.tx, 0, c.tx - c.box.x1), max(c.box.y0 - c.ty, 0, c.ty - c.box.y1)) <= 2 * c.box.h
        }
        var best: (Double, Cand, Cand)?
        for (ni, nj) in options where (ni.box != ci.box || nj.box != cj.box) && near(ni) && near(nj) {
          let (mi, mj) = (length(ni), length(nj))
          let shorter = mi <= length(ci) + 0.5 && mj <= length(cj) + 0.5 && mi + mj < before - gap
          let uncrossed =
            read && !crosses(ni, nj) && !Self.reversed(ni, nj, gap) && mi + mj <= before + min(ci.box.h, cj.box.h)
          guard shorter || uncrossed, mi + mj < best?.0 ?? .infinity else { continue }
          best = (mi + mj, ni, nj)
        }
        guard let best else { continue }
        s.placed[i] = best.1
        s.placed[j] = best.2
        deliberate.insert(i)
        deliberate.insert(j)
      }
    }
  }


  /// The labels this layout moved on purpose, nearer or to a better spot (fix 1): stay-put leaves them there.
  private var deliberate = Set<Int>()

  /// Where a search's columns start for `start`: `start` where it's past the graph's edge `flush`, else on the columns
  /// stepped from that edge, as before the band over the left panel, out to `least` (the bounds' edge over the panel).
  static func onColumns(_ start: Double, from flush: Double, least: Double, step: Double) -> Double {
    guard start < flush else { return start }
    let back = ((flush - max(start, least)) / step).rounded(.down)
    return flush - back * step
  }

  /// Whether labels the layout moved go back where they were where that's still clean (`stayPut`): off only for a
  /// replay's comparison (LABELS_M10_MOVES).
  nonisolated(unsafe) static var staysPut = ProcessInfo.processInfo.environment["LABELS_M10_MOVES"] == nil

  /// A label whose spot of last time is still clean stays put (the owner's requirement, 7), as `PeakLabels.backWhereClean`
  /// has it: each label the layout moved goes back to its spot of last time, in the form the layout gave it, where that's
  /// clean by every rule with the others where the layout put them; one in the way of a label the layout moved or placed
  /// goes where the layout put it, and of two put back in each other's way the newer does. One the layout brought right
  /// by its peak, with no arrow, keeps that.
  private func stayPut(_ s: inout State) {
    let field = s.field
    var back: [Int: Cand] = [:]
    for i in field.order where !lifted.contains(i) && !deliberate.contains(i) {
      guard let c = s.placed[i], let k = field.kept(i, c.form), k.box != c.box else { continue }
      if !c.arrow && k.arrow { continue }
      back[i] = k
    }
    guard !back.isEmpty else { return }
    let margin = field.ground.margin
    let corners = PeakLabels.cornersAllowed
    var staying = Set(back.keys)
    while true {
      var leaves: Int?
      search: for i in staying.sorted(by: { field.rank[$0] > field.rank[$1] }) {
        for j in 0..<field.n where j != i {
          guard let other = staying.contains(j) ? back[j] : s.placed[j] else { continue }
          if !Field.apart(back[i]!, other, margin, corners: corners) {
            leaves = staying.contains(j) && field.rank[j] > field.rank[i] ? j : i
            break search
          }
        }
      }
      guard let leaving = leaves else { break }
      staying.remove(leaving)
    }
    for i in staying { s.placed[i] = back[i] }
  }

  /// A label further than 2 of its heights from its peak goes to the nearest spot within 2 heights where it fits, in its
  /// form, with the others where they are, in no other peak's near zone (`PeakLabels.nearZone`): the spots a third of a
  /// gap apart, nearest first, so the search stops at the first clean one. Only where the room around it changed, or it was
  /// placed afresh: kept far with nothing changed, it found none last time either.
  private func nearWhereFree(_ s: inout State) {
    let field = s.field
    let g = field.ground
    let numbers = field.input.numbers
    let takenRects = field.input.taken.map(\.rect)
    // With room above the picture, a second round for the labels still far after the first, with the zones of those far
    // labels released: one that looked and found nothing nearer can't use its room, so it holds none (raw-room-crowd at
    // 133.98 s: 918 MHz, 3.0 heights up, held its zone against 916, 2.95 up, and came no nearer itself).
    var stuck = Set<Int>()
    var released = Set<Int>()
    for round in 0..<(Self.secondRound && Self.fix1 && g.belowLast > 0 ? 2 : 1) {
    if round == 1 {
      guard !stuck.isEmpty else { break }
      released = stuck
    }
    for i in field.order where round == 0 || stuck.contains(i) {
      guard let c = s.placed[i] else { continue }
      let (w, h) = (c.box.w, c.box.h)
      let (tx, ty) = (g.tx[i], g.ty[i])
      @inline(__always) func reach(_ b: Box) -> Double {
        hypot(max(b.x0 - tx, 0, tx - b.x1), max(b.y0 - ty, 0, ty - b.y1))
      }
      // With room above the picture, a label above its peak more than its height from it comes to the nearest clean spot
      // above its peak half its height nearer or more, the other peaks' near zones holding no room above the peaks: the
      // owner's rule 1, the lowest clean spot nearest its peak in the room above (1.8.0, round 3 with the overflow on:
      // 909, 918 and 925 MHz a row or two higher than a clean spot above their peaks).
      let roomAbove = Self.fix1 && g.belowLast > 0
      let now = reach(c.box)
      let up = Self.bandNearer && roomAbove && c.arrow && c.box.y1 <= ty - g.gap + 0.5 && now > h
      // And one below its peak more than its height from it: to the nearest clean spot half its height nearer or more, on
      // any side (round 4 with the band over the left panel, constrained-961 at 49.49 and 61.49 s: 908 and 909 MHz 2
      // heights below their peaks, clean spots at 0.6). Past 2 heights too: 908, at 2.08, held its near zone against 909
      // and couldn't come nearer itself, as the room above kept it from spots below.
      let down = Self.belowNearer && roomAbove && c.arrow && c.box.y0 >= ty + g.gap - 0.5 && now > h
      guard now > 2 * h || up || down, mayComeNearer(i, numbers) else { continue }
      let region = Box(
        x0: tx - 2 * h - w - g.margin, y0: ty - 3 * h - g.margin, x1: tx + 2 * h + w + g.margin,
        y1: ty + 3 * h + g.margin)
      if round == 0, i < numbers.count, let wasFar = lastFar[numbers[i]], wasFar == c.box, !roomChanged,
        lastTops[numbers[i]] == field.tops[i], lastTaken == takenRects, lastOthers == field.input.others,
        lastWords == field.input.words, lastAllTops == field.tops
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
      s.placed[i] = nil
      let staying = s
      let boxes = (0..<field.n).compactMap { staying.placed[$0]?.box.grown(g.margin) }
      // Another peak's near zone holds room only while its own label is far or smaller: always with no room above the
      // picture, and with room only for a spot above its peak in it (`up`). Otherwise every zone holds room: with room, a
      // label brought nearer into a neighbour's room lands by crowded tops, on the held line (live test 6 and four
      // inventories: on the trace 85 → 150). Every zone freed for a spot above its peak took the room far neighbours came
      // nearer into: labels on the held line 27 → 63 on five inventories with the overflow on.
      func holds(_ j: Int, freed: Bool) -> Bool {
        guard j != i else { return false }
        guard freed, let o = staying.placed[j] else { return true }
        let reachJ = hypot(max(o.box.x0 - g.tx[j], 0, g.tx[j] - o.box.x1), max(o.box.y0 - g.ty[j], 0, g.ty[j] - o.box.y1))
        guard o.form == 0 else { return true }
        guard reachJ > 2 * o.box.h else { return false }
        // In the room above the picture, a far neighbour's zone holds only against a label nearer its peak than that
        // neighbour, or as near and later in the order: two far labels each held the other's room and stayed far both
        // (round 4 with the band, raw-948 at 295.29 s: 915 and 916 MHz 2.05 heights above their peaks, every clean spot
        // nearer in the other's zone). With no room above, as before.
        guard Self.zonesByNeed, roomAbove else { return true }
        if released.contains(j) { return false }
        let (mine, theirs) = (now / h, reachJ / o.box.h)
        return theirs > mine + 0.05 || (theirs >= mine - 0.05 && field.rank[j] < field.rank[i])
      }
      func zone(_ j: Int) -> Box {
        let whole = field.size(j, 0)
        let (ww, wh) = (Double(whole.width), Double(whole.height))
        return Box(x0: g.tx[j] - 2 * wh - ww, y0: g.ty[j] - 3 * wh, x1: g.tx[j] + 2 * wh + ww, y1: g.ty[j] + 3 * wh)
      }
      let frees = Self.fix1 && Self.freesZones
      let zones = (0..<field.n).filter { holds($0, freed: frees && g.belowLast == 0) }.map(zone)
      let upZones = up || down ? (0..<field.n).filter { holds($0, freed: frees) }.map(zone) : zones
      // A label above its peak brought nearer, or one below it, puts itself in the opposite left and right order to no
      // more neighbours' peaks than before (`reversed`): one brought nearer at an angle read as crossed with its neighbours.
      func reversals(_ n: Cand) -> Int {
        (0..<field.n).filter { j in
          guard j != i, let o = staying.placed[j] else { return false }
          return abs(n.box.midX - o.box.midX) < 2 * (n.box.w + o.box.w)
            && abs(n.box.midY - o.box.midY) < 6 * (n.box.h + o.box.h) && Self.reversed(n, o, g.gap)
        }.count
      }
      let reversedNow = up || down ? reversals(c) : 0
      let fresh = freshRooms(but: i, field)
      var found: Cand?
      // With room above the picture, a label comes nearer only above or beside its peak (the owner's weighing: room above
      // where it's free, before below), unless it's below its peak already.
      // Nor onto the held line (over a quarter of its width), where it wasn't: nearer isn't worth that.
      let offLine = Self.fix1 && Double(g.covered(c.box)) <= w / 4
      // The box tests as the positions are made, and only those left sorted: the same spots are tried in the same
      // order, so the same one is found, at a fraction of the sorting and testing.
      var places: [(d: Double, x: Double, y: Double)] = []
      let step = max(2, g.gap / 3)
      var y = max(g.bounds.y0, ty - 3 * h)
      while y <= min(g.bounds.y1 - h, ty + 2 * h) + 1e-6 {
        var x = Self.onColumns(tx - 2 * h - w, from: g.flush, least: g.bounds.x0, step: step)
        while x <= min(g.bounds.x1 - w, tx + 2 * h) + 1e-6 {
          let b = Box(x: x, y: y, w: w, h: h)
          let d = reach(b)
          let above = b.y1 <= ty - g.gap + 0.5
          if d <= 2 * h, !(roomAbove && !down && b.y0 >= ty + g.gap - 0.5),
            !(up && now <= 2 * h && (!above || d > now - h / 2)), !(down && d > now - h / 2),
            !boxes.contains(where: { $0.meets(b) }),
            !((up && above) || down ? upZones : zones).contains(where: { $0.meets(b) }),
            !fresh.contains(where: { $0.meets(b) })
          {
            places.append((d, x, y))
          }
          x += step
        }
        y += step
      }
      places.sort { ($0.d, $0.y, $0.x) < ($1.d, $1.y, $1.x) }
      for p in places {
        let b = Box(x: p.x, y: p.y, w: w, h: h)
        if offLine, Double(g.covered(b)) > w / 4 { continue }
        guard let n = field.cand(i, c.form, b), staying.fits(n, i) else { continue }
        let isAbove = b.y1 <= ty - g.gap + 0.5
        if up, isAbove, reversals(n) > reversedNow { continue }
        if down, reversals(n) > reversedNow { continue }
        // Below its peak, no further on the held line than a quarter of its width, as `offLine` keeps every label, even
        // one on the line already.
        if down, !isAbove, Double(g.covered(b)) > max(Double(g.covered(c.box)), w / 4) { continue }
        found = n
        break
      }
      // Past 2 heights (fix 1): the nearest clean spot a label's height or more nearer than now, a gap apart.
      if found == nil, Self.fix1, Self.pastTwo, now > 2 * h {
        let far = now + h
        var further: [(d: Double, x: Double, y: Double)] = []
        var y = max(g.bounds.y0, ty - far - h)
        while y <= min(g.bounds.y1 - h, ty + far) + 1e-6 {
          var x = Self.onColumns(tx - far - w, from: g.flush, least: g.bounds.x0, step: g.gap)
          while x <= min(g.bounds.x1 - w, tx + far) + 1e-6 {
            let b = Box(x: x, y: y, w: w, h: h)
            let d = reach(b)
            if d > 2 * h, d <= now - h, !(roomAbove && b.y0 >= ty + g.gap - 0.5), !boxes.contains(where: { $0.meets(b) }),
              !fresh.contains(where: { $0.meets(b) })
            {
              further.append((d, x, y))
            }
            x += g.gap
          }
          y += g.gap
        }
        further.sort { ($0.d, $0.y, $0.x) < ($1.d, $1.y, $1.x) }
        for p in further {
          let b = Box(x: p.x, y: p.y, w: w, h: h)
          if offLine, Double(g.covered(b)) > w / 4 { continue }
          guard let n = field.cand(i, c.form, b), staying.fits(n, i) else { continue }
          found = n
          break
        }
      }
      if let found, found.box != c.box { cameNearer(i, numbers) }
      if round == 0, found == nil || found?.box == c.box, now > 2 * h { stuck.insert(i) }
      s.placed[i] = found ?? c
    }
    }
  }

  /// Label `i`'s crowd (peaks closer than their labels' widths, one to the next) whole, in tiers above and below their
  /// peaks (`Tiers`), the labels outside it where they are.
  private func crowdTiers(_ i: Int, _ s: inout State) -> Bool {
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
    let now = members.reduce(0) { $0 + (s.placed[$1]?.form ?? field.forms) }
    guard now > 0 else { return false }
    var saved: [Int: Cand] = [:]
    for m in members {
      if let c = s.placed[m] { saved[m] = c }
      s.placed[m] = nil
    }
    let staying = s
    var tiers = Tiers(field: field, fits: { staying.fits($0, $1) })
    guard let found = tiers.run(members, forms: members.map { _ in 0 }) else {
      for (m, c) in saved { s.placed[m] = c }
      return false
    }
    for (k, m) in members.enumerated() { s.placed[m] = found[k] }
    return true
  }

  /// Label `i` whole in a row with its nearest neighbours across, whole too, side by side in the order of their peaks
  /// (so no arrows cross) and centred on them, at the nearest height clean of the labels outside the run: above the
  /// run's highest peak, else below its lowest, however far. Runs of 2 up to `rowAtMost`, the shortest first, centred on
  /// the label first; only where that makes the run's labels bigger in all.
  private func row(around i: Int, _ s: inout State) -> Bool {
    let field = s.field
    let g = field.ground
    let across = (0..<field.n).sorted { (g.tx[$0], $0) < (g.tx[$1], $1) }
    guard let at = across.firstIndex(of: i), across.count >= 2 else { return false }
    let spacing = g.margin + 1
    for length in 2...min(Self.rowAtMost, across.count) {
      var firsts = Array(max(0, at - length + 1)...at).filter { $0 + length <= across.count }
      firsts.sort { (abs(($0 + length / 2) - at), $0) < (abs(($1 + length / 2) - at), $1) }
      for first in firsts {
        let members = Array(across[first..<(first + length)])
        let sizes = members.map { field.size($0, 0) }
        let width = sizes.reduce(0) { $0 + Double($1.width) } + Double(length - 1) * spacing
        guard width <= g.bounds.w, let h = sizes.map({ Double($0.height) }).max() else { continue }
        let middle = members.reduce(0) { $0 + g.tx[$1] } / Double(length)
        let left = min(max(middle - width / 2, g.flush), g.bounds.x1 - width)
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
        var saved: [Int: Cand] = [:]
        for m in members {
          if let c = s.placed[m] { saved[m] = c }
          s.placed[m] = nil
        }
        let now = members.reduce(0) { $0 + (saved[$1]?.form ?? field.forms) }
        if now == 0 {
          for (m, c) in saved { s.placed[m] = c }
          continue
        }
        let staying = s
        var found: [Cand]?
        for top in rows {
          var x = left
          var spots: [Cand] = []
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
        return true
      }
    }
    return false
  }

  /// Label `i` at its smallest with the labels around it laid out again, a ring at a time, each in its form or a
  /// smaller one: the arrangement with the fewest forms smaller (the newer labels' first), then the cheapest.
  private func makeRoom(_ i: Int, _ s: inout State) -> Bool {
    let field = s.field
    let last = field.last
    var members: [Int] = [i]
    var lastSize = 0
    while members.count > lastSize {
      lastSize = members.count
      var reach: [Box] = []
      for m in members { reach += field.nearCands(m, last).prefix(48).map(\.ext) }
      let ring = field.order.filter { j in
        guard !members.contains(j), let c = s.placed[j] else { return false }
        return reach.contains { $0.meets(c.ext) }
      }
      if ring.isEmpty { break }
      members += ring
      let base = members.map { $0 == i ? last : s.placed[$0]!.form }
      var saved: [Int: Cand] = [:]
      for m in members {
        if let c = s.placed[m] { saved[m] = c }
        s.placed[m] = nil
      }
      var domains: [[Cand]] = []
      var penalties: [[Double]] = []
      var empty = false
      for (k, m) in members.enumerated() {
        let forms = Array(base[k]...last)
        var d: [(Cand, Double)] = []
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
      var search = Search(field: field, members: members, domains: domains, budget: Self.budget)
      search.improve = Self.improve
      guard let found = search.run() else { continue }
      for (k, m) in members.enumerated() {
        var c = domains[k][found.chosen[k]]
        c.cost -= penalties[k][found.chosen[k]]
        s.placed[m] = c
      }
      return true
    }
    return false
  }

  /// Label `i`'s spots for a search: spread over the room (the cheapest in each cell, in four families: above its peak,
  /// beside it, below it, and anywhere else in coarser cells), clean with the labels not in the search, cheapest first,
  /// its place now among them.
  private func domain(_ i: Int, _ f: Int, _ s: State, including now: Cand? = nil) -> [Cand] {
    let field = s.field
    let size = field.size(i, f)
    let (w, h) = (Double(size.width), Double(size.height))
    let cw = max(4, w / Self.cells.x)
    let ch = max(4, h / Self.cells.y)
    let ty = field.ground.ty[i]
    let g = field.ground.gap
    let (bx, by) = (field.ground.flush, field.ground.bounds.y0)
    var taken: [Set<Int64>] = [[], [], [], []]
    var out: [Cand] = []
    let shares = Self.shares
    @inline(__always) func family(_ c: Cand) -> Int {
      if c.box.y1 <= ty - g + 0.5 { return 0 }
      if c.box.y0 >= ty + g - 0.5 { return 2 }
      return 1
    }
    @inline(__always) func key(_ c: Cand, _ sx: Double, _ sy: Double) -> Int64 {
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
    let boxes = Set(out.map { (Int64($0.box.x0 * 4) << 32) ^ Int64($0.box.y0 * 4) })
    for c in field.farCands(i, f) {
      guard taken[3].count < shares[3] else { break }
      let k = key(c, w / 2, h / 2)
      guard !taken[3].contains(k), s.fits(c, i) else { continue }
      taken[3].insert(k)
      if !boxes.contains((Int64(c.box.x0 * 4) << 32) ^ Int64(c.box.y0 * 4)) { out.append(c) }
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
  private func neighbourhood(_ i: Int, form f: Int, _ s: inout State) -> [(Int, Cand)]? {
    let field = s.field
    var members: [Int] = [i]
    var forms: [Int: Int] = [i: f]
    var lastSize = 0
    while members.count > lastSize {
      lastSize = members.count
      var reach: [Box] = []
      for m in members { reach += field.nearCands(m, forms[m]!).prefix(48).map(\.ext) }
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

  /// The cheapest arrangement of `members` (each in its form), the labels not among them where they are (`Search`).
  private func search(_ members: [Int], forms: [Int: Int], _ s: inout State) -> [(Int, Cand)]? {
    // The same search with the same labels around it fails again.
    var key = members.flatMap { [$0, forms[$0]!] } + [-1]
    for j in 0..<s.field.n where !members.contains(j) {
      if let c = s.placed[j] { key += [j, Int(c.box.x0 * 4), Int(c.box.y0 * 4), c.form] }
    }
    if failed.contains(key) { return nil }
    var saved: [Int: Cand] = [:]
    for m in members {
      if let c = s.placed[m] { saved[m] = c }
      s.placed[m] = nil
    }
    defer { for (m, c) in saved { s.placed[m] = c } }
    var domains: [[Cand]] = []
    for m in members {
      let d = domain(m, forms[m]!, s, including: saved[m])
      if d.isEmpty {
        failed.insert(key)
        return nil
      }
      domains.append(d)
    }
    var search = Search(field: s.field, members: members, domains: domains, budget: Self.budget)
    search.improve = Self.improve
    guard let found = search.run() else {
      failed.insert(key)
      return nil
    }
    return members.indices.map { (members[$0], domains[$0][found.chosen[$0]]) }
  }

  /// Whether a label still drawn smaller is looked for at half a gap's step (`findMissed`): off only for a replay's
  /// comparison (LABELS_M10_NO_FIND).
  nonisolated(unsafe) static var finds = ProcessInfo.processInfo.environment["LABELS_M10_NO_FIND"] == nil

  /// Whether a label above its peak in the room above the picture comes to the nearest clean spot above its peak
  /// (`nearWhereFree`): off only for a replay's comparison (LABELS_M10_NO_BAND_NEARER).
  nonisolated(unsafe) static var bandNearer = ProcessInfo.processInfo.environment["LABELS_M10_NO_BAND_NEARER"] == nil

  /// Whether a label below its peak, within 2 heights of it, comes to the nearest clean spot half its height nearer, with
  /// room above the picture (`nearWhereFree`): off only for a replay's comparison (LABELS_M10_NO_BELOW_NEARER).
  nonisolated(unsafe) static var belowNearer = ProcessInfo.processInfo.environment["LABELS_M10_NO_BELOW_NEARER"] == nil

  /// Whether a far neighbour's near zone holds room only against a label nearer its peak than that neighbour is, or as
  /// near and later in the order (`nearWhereFree`): off only for a replay's comparison (LABELS_M10_ZONES_FOR_ALL).
  nonisolated(unsafe) static var zonesByNeed = ProcessInfo.processInfo.environment["LABELS_M10_ZONES_FOR_ALL"] == nil

  /// Whether the labels still far after the nearer pass look again with the zones of the far labels that found nothing
  /// released (`nearWhereFree`): off only for a replay's comparison (LABELS_M10_ONE_ROUND).
  nonisolated(unsafe) static var secondRound = ProcessInfo.processInfo.environment["LABELS_M10_ONE_ROUND"] == nil

  /// Which labels with arrows the second layout lays out again to their signals' real tips with room above the picture
  /// (`PeakLabels.toTips`): "none", only those whose arrows can't reach them, as without room; "all", as the shared
  /// layout does; or "far" (over 2 heights from the peak). LABELS_M10_TIPS_ROOM, a comparison's switch.
  /// None: with the crowd's fresh layout and the nearer pass's second round, over five RFID inventories with the overflow
  /// on, against all: labels on the held line 18 and 129 against 71 and 88 (2001 and 1300 points wide), pairs in
  /// reversed order 143 and 195 against 206 and 132, wasted distance 458 and 496 against 472 and 511 heights, over 4
  /// heights from their peaks 0 and 1 against 0 and 21, half the layout time. "916 MHz" at raw-room-crowd's 133.98 s
  /// comes down either way.
  nonisolated(unsafe) static var tipsRoom = ProcessInfo.processInfo.environment["LABELS_M10_TIPS_ROOM"] ?? "none"

  /// Each label drawn smaller, the oldest first: the cheapest clean spot of the biggest form that has one, anywhere in
  /// the graph and the room above, its spots half a gap apart, with the others where they are.
  private func findMissed(_ s: inout State, in other: Field? = nil) {
    let field = other ?? s.field
    let g = field.ground
    let step = max(2, g.gap / 2)
    for i in field.order {
      guard let c = s.placed[i], c.form > 0 else { continue }
      s.placed[i] = nil
      let staying = s
      var took: Cand?
      for f in 0..<c.form {
        let size = field.size(i, f)
        let (w, h) = (Double(size.width), Double(size.height))
        var best: Cand?
        var y = g.bounds.y0
        while y + h <= g.bounds.y1 + 1e-6 {
          var x = g.bounds.x0
          while x + w <= g.bounds.x1 + 1e-6 {
            if let n = field.cand(i, f, Box(x: x, y: y, w: w, h: h)), n.cost < best?.cost ?? .infinity, staying.fits(n, i) {
              best = n
            }
            x += step
          }
          y += step
        }
        if let best {
          took = best
          break
        }
      }
      s.placed[i] = took ?? c
    }
  }

  /// Each label drawn smaller, the oldest first, in the biggest form with a spot clean of the other labels where the
  /// labels leaving in its way go at once: the labels leaving that it lets go.
  private func growPastLeaving(_ s: inout State) -> Set<Int> {
    let field = s.field
    var bare = field.input
    bare.taken = []
    let free = Field(bare)
    var gone = Set<Int>()
    for i in field.order {
      guard let c = s.placed[i], c.form > 0 else { continue }
      s.placed[i] = nil
      let staying = s
      var took: Cand?
      for f in 0..<c.form {
        let spot = free.nearCands(i, f).first(where: { staying.fits($0, i) })
          ?? free.farCands(i, f).first(where: { staying.fits($0, i) })
        guard let spot else { continue }
        let blocking = field.input.taken.indices.filter {
          !gone.contains($0)
            && !field.input.taken[$0].clear(of: spot.rect, start: spot.start, top: field.tops[i], margin: field.margin)
        }
        guard !blocking.isEmpty else { continue }
        gone.formUnion(blocking)
        took = spot
        break
      }
      s.placed[i] = took ?? c
    }
    // A label whole but far from its peak (over 2 of its heights) where a nearer whole spot is clean but for labels
    // leaving: those go at once and it comes near, the oldest first; only for a label far or smaller, never otherwise
    // (the owner, 2026-12-15, as the current layout has it).
    let margin = CGFloat(field.ground.margin)
    for i in field.order {
      guard let c = s.placed[i], c.form == 0 else { continue }
      let (tx, ty) = (field.ground.tx[i], field.ground.ty[i])
      guard hypot(max(c.box.x0 - tx, 0, tx - c.box.x1), max(c.box.y0 - ty, 0, ty - c.box.y1)) > 2 * c.box.h else {
        continue
      }
      let places = (0..<field.n).map { j -> PeakLabels.Place in
        guard j != i, let o = s.placed[j] else { return PeakLabels.Place(rect: .zero) }
        return PeakLabels.Place(rect: o.rect, arrowStart: o.start)
      }
      guard
        let spot = PeakLabels.nearestClean(
          i, size: field.size(i, 0), tops: field.tops, places: places, within: field.bounds, gap: field.gap,
          line: field.line, others: field.input.others, around: [])
      else { continue }
      let blocking = field.input.taken.indices.filter {
        !gone.contains($0) && !field.input.taken[$0].clear(of: spot.rect, start: spot.start, top: field.tops[i], margin: margin)
      }
      guard !blocking.isEmpty else { continue }
      gone.formUnion(blocking)
      s.placed[i] = field.bare(i, 0, spot)
    }
    return gone
  }

  /// Labels leaving in the way of label `i`'s smallest spot (none clean even so): they go at once, and it takes it.
  private func giveWay(_ i: Int, _ s: inout State) -> Set<Int> {
    let field = s.field
    let last = field.last
    let size = field.size(i, last)
    var best: PeakLabels.Spot?
    let step = max(2, field.gap)
    var y = field.bounds.minY
    while y + size.height <= field.bounds.maxY + 1e-6 {
      var x = field.bounds.minX
      while x + size.width <= field.bounds.maxX + 1e-6 {
        let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
        if let sp = PeakLabels.spot(
          rect, for: i, tops: field.tops, within: field.bounds, gap: field.gap, line: field.line,
          others: field.input.others),
          sp.cost < best?.cost ?? .infinity, s.fits(field.bare(i, last, sp), i)
        {
          best = sp
        }
        x += step
      }
      y += step
    }
    guard let best else { return [] }
    let blocking = Set(
      field.input.taken.indices.filter {
        !field.input.taken[$0].clear(of: best.rect, start: best.start, top: field.tops[i], margin: field.margin)
      })
    s.placed[i] = field.bare(i, last, best)
    return blocking
  }

  // MARK: The parts

  /// A box by its edges, in doubles, every test inlined: CoreGraphics' rectangle functions are calls into another
  /// library, and a layout makes millions of them. The same rules as CGRect's for boxes of positive size: two boxes that
  /// only share an edge don't meet, and a box holds a point on its left and top edges but not on its right and bottom.
  struct Box: Equatable {
    var x0: Double
    var y0: Double
    var x1: Double
    var y1: Double

    @inline(__always) init(x0: Double, y0: Double, x1: Double, y1: Double) {
      (self.x0, self.y0, self.x1, self.y1) = (x0, y0, x1, y1)
    }
    @inline(__always) init(_ r: CGRect) {
      (x0, y0, x1, y1) = (Double(r.minX), Double(r.minY), Double(r.maxX), Double(r.maxY))
    }
    @inline(__always) init(x: Double, y: Double, w: Double, h: Double) {
      (x0, y0, x1, y1) = (x, y, x + w, y + h)
    }
    var cg: CGRect { CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0) }
    @inline(__always) var midX: Double { (x0 + x1) / 2 }
    @inline(__always) var midY: Double { (y0 + y1) / 2 }
    @inline(__always) var w: Double { x1 - x0 }
    @inline(__always) var h: Double { y1 - y0 }
    @inline(__always) func grown(_ d: Double) -> Box { Box(x0: x0 - d, y0: y0 - d, x1: x1 + d, y1: y1 + d) }
    @inline(__always) func meets(_ b: Box) -> Bool { x0 < b.x1 && b.x0 < x1 && y0 < b.y1 && b.y0 < y1 }
    @inline(__always) func holds(_ x: Double, _ y: Double) -> Bool { x >= x0 && x < x1 && y >= y0 && y < y1 }
    @inline(__always) func union(_ b: Box) -> Box {
      Box(x0: min(x0, b.x0), y0: min(y0, b.y0), x1: max(x1, b.x1), y1: max(y1, b.y1))
    }
  }

  /// `PeakLabels`' tests of lines and boxes (`crosses`, `intersects`, `distance`, `leaving`), in `Box` and doubles.
  enum Fast {
    @inline(__always)
    static func crosses(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ r: Box) -> Bool {
      var low = 0.0
      var high = 1.0
      let dx = bx - ax
      let dy = by - ay
      // Left, right, top, bottom, as `PeakLabels.crosses`.
      var p = -dx
      var q = ax - r.x0
      if p == 0 { if q <= 0 { return false } } else {
        let t = q / p
        if p < 0 { low = max(low, t) } else { high = min(high, t) }
        if low >= high { return false }
      }
      p = dx
      q = r.x1 - ax
      if p == 0 { if q <= 0 { return false } } else {
        let t = q / p
        if p < 0 { low = max(low, t) } else { high = min(high, t) }
        if low >= high { return false }
      }
      p = -dy
      q = ay - r.y0
      if p == 0 { if q <= 0 { return false } } else {
        let t = q / p
        if p < 0 { low = max(low, t) } else { high = min(high, t) }
        if low >= high { return false }
      }
      p = dy
      q = r.y1 - ay
      if p == 0 { if q <= 0 { return false } } else {
        let t = q / p
        if p < 0 { low = max(low, t) } else { high = min(high, t) }
        if low >= high { return false }
      }
      return true
    }

    @inline(__always)
    static func intersects(
      _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ cx: Double, _ cy: Double, _ dx: Double, _ dy: Double
    ) -> Bool {
      @inline(__always) func turn(_ px: Double, _ py: Double, _ qx: Double, _ qy: Double, _ rx: Double, _ ry: Double)
        -> Double
      { (qx - px) * (ry - py) - (qy - py) * (rx - px) }
      let first = turn(ax, ay, bx, by, cx, cy) * turn(ax, ay, bx, by, dx, dy)
      let second = turn(cx, cy, dx, dy, ax, ay) * turn(cx, cy, dx, dy, bx, by)
      return first < 0 && second < 0
    }

    @inline(__always)
    static func distanceSquared(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double)
      -> Double
    {
      let dx = bx - ax
      let dy = by - ay
      let l2 = dx * dx + dy * dy
      guard l2 > 0 else { return (px - ax) * (px - ax) + (py - ay) * (py - ay) }
      let t = min(max(((px - ax) * dx + (py - ay) * dy) / l2, 0), 1)
      let (qx, qy) = (px - (ax + t * dx), py - (ay + t * dy))
      return qx * qx + qy * qy
    }

    static let steepest = Double(PeakLabels.steepest)
    /// A side whose cosine to the top is under this leans past `steepest` (a hair looser, so the exact test below still
    /// decides every case near the edge).
    static let leastAlong = cos(steepest + 1e-6)

    /// `PeakLabels.leaving`: the middle of the side an arrow to (tx, ty) leaves most squarely, and how far off square.
    @inline(__always)
    static func leaving(_ r: Box, _ tx: Double, _ ty: Double) -> (x: Double, y: Double, lean: Double)? {
      var best: (x: Double, y: Double, lean: Double)?
      @inline(__always) func side(_ fx: Double, _ fy: Double, _ ox: Double, _ oy: Double) {
        let dx = tx - fx
        let dy = ty - fy
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0 else { return }
        let along = (dx * ox + dy * oy) / length
        guard along > 0, along >= leastAlong else { return }
        let angle = acos(min(along, 1))
        guard angle <= steepest + 1e-9 else { return }
        let lean = angle / steepest
        if lean < (best?.lean ?? .infinity) - 0.05 { best = (fx, fy, lean) }
      }
      side(r.midX, r.y1, 0, 1)
      side(r.midX, r.y0, 0, -1)
      side(r.x0, r.midY, -1, 0)
      side(r.x1, r.midY, 1, 0)
      return best
    }
  }

  /// What every spot of a layout is tested against, in doubles: the graph, the analyzer's words, the tops with labels
  /// and without, the held line's columns, the labels leaving.
  struct Ground {
    let bounds: Box
    /// Where a label flush with the graph's left edge goes (`PeakLabels.clearLeft`): the bounds' left edge but with the
    /// band over the left panel, which takes the bounds past it. Spots held at the left edge, and the grids that step
    /// from it, keep to it as before the band, and the band's spots are added to them.
    let flush: Double
    let words: [Box]
    let tx: [Double]
    let ty: [Double]
    let ox: [Double]
    let oy: [Double]
    let gap: Double
    let margin: Double
    let left: Int
    let low: [Double]
    let high: [Double]
    let taken: [PeakLabels.Taken]
    let takenBoxes: [Box]
    /// What a spot below its peak costs more (`LabelSolver.belowLast`): only with room above the picture, which the
    /// labels go up into (the window's bounds above the picture's top; a GIF's room shifts its picture down instead, so a
    /// GIF's labels are priced as the shared prices have it). Without it, below is where a crowd goes before a label is
    /// smaller.
    let belowLast: Double

    init(_ input: Input, line: PeakLabels.Line) {
      belowLast = input.bounds.minY < 0 ? LabelSolver.belowLast : 0
      bounds = Box(input.bounds)
      flush = Double(PeakLabels.clearLeft(input.bounds, words: input.words))
      words = input.words.map(Box.init)
      tx = input.tops.map { Double($0.x) }
      ty = input.tops.map { Double($0.y) }
      ox = input.others.map { Double($0.x) }
      oy = input.others.map { Double($0.y) }
      gap = Double(input.gap)
      margin = max(1, gap / 2)
      left = line.left
      low = line.low.map(Double.init)
      high = line.high.map(Double.init)
      taken = input.taken
      takenBoxes = input.taken.map { Box($0.rect) }
    }

    /// `PeakLabels.Line.covered`.
    @inline(__always)
    func covered(_ r: Box) -> Int {
      guard !low.isEmpty else { return 0 }
      let first = max(Int(r.x0.rounded(.down)) - left, 0)
      let last = min(Int(r.x1.rounded(.up)) - left - 1, low.count - 1)
      guard first <= last else { return 0 }
      var count = 0
      low.withUnsafeBufferPointer { lo in
        high.withUnsafeBufferPointer { hi in
          for c in first...last where lo[c] <= r.y1 && hi[c] >= r.y0 { count += 1 }
        }
      }
      return count
    }

    /// `PeakLabels.spot` for label `i` at `r`: nil where it can't go, else where its arrow starts, whether it has one,
    /// and its price.
    func spot(_ r: Box, _ i: Int) -> (sx: Double, sy: Double, arrow: Bool, cost: Double)? {
      let e = 1e-6
      guard r.x0 >= bounds.x0 - e, r.x1 <= bounds.x1 + e, r.y0 >= bounds.y0 - e, r.y1 <= bounds.y1 + e else {
        return nil
      }
      let wordsBox = r.grown(1)
      for w in words where wordsBox.meets(w) { return nil }
      let clearance = max(3, gap * 0.75)
      let cleared = r.grown(clearance)
      for k in tx.indices where cleared.holds(tx[k], ty[k]) { return nil }
      for k in ox.indices where cleared.holds(ox[k], oy[k]) { return nil }
      let (topX, topY) = (tx[i], ty[i])
      let near = gap * 2.5
      let shortest = gap * 5
      let shift = abs(r.midX - topX)
      let centred = shift < 0.5
      let leaving = Fast.leaving(r, topX, topY)
      var sx: Double
      var sy: Double
      if let leaving {
        (sx, sy) = (leaving.x, leaving.y)
      } else if topY >= r.y1 {
        (sx, sy) = (r.midX, r.y1)
      } else if topY <= r.y0 {
        (sx, sy) = (r.midX, r.y0)
      } else {
        (sx, sy) = (topX < r.midX ? r.x0 : r.x1, r.midY)
      }
      let length = hypot(topX - sx, topY - sy)
      let lean = leaving?.lean ?? 1
      @inline(__always) func alone(_ z: Box) -> Bool {
        for k in tx.indices where k != i && z.holds(tx[k], ty[k]) { return false }
        return true
      }
      var cost: Double
      var touching = false
      if r.y1 <= topY - gap + 0.5 {
        let under = topX >= r.x0 + gap && topX <= r.x1 - gap
        let zone = Box(x: r.x0 - gap, y: r.y1, w: r.w + 2 * gap, h: near + gap)
        touching = under && r.y1 >= topY - near && alone(zone)
        if touching {
          cost = centred ? 0 : Double(PeakLabels.Price.shiftedTouching) + 2 * shift
        } else if centred {
          cost = Double(PeakLabels.Price.centredHigher) + length / 2
        } else {
          cost = Double(PeakLabels.Price.shiftedArrow) + length * (1 + 2 * lean * lean) + shift / 2
        }
      } else if r.y0 >= topY + gap - 0.5 {
        cost = Double(PeakLabels.Price.below) + length * (1 + 2 * lean * lean) + belowLast
      } else {
        let level = topY >= r.y0 + gap && topY <= r.y1 - gap
        let across = topX < r.x0 ? r.x0 - topX : topX - r.x1
        guard across >= gap - 0.5 else { return nil }
        let facing = topX < r.x0 ? r.x0 - near - gap : r.x1
        let zone = Box(x: facing, y: r.y0 - gap, w: near + gap, h: r.h + 2 * gap)
        let under = Box(x: r.x0, y: r.y1, w: r.w, h: near + gap)
        if level && across <= near && alone(zone) && alone(under) {
          touching = true
          for k in ox.indices where zone.holds(ox[k], oy[k]) || under.holds(ox[k], oy[k]) {
            touching = false
            break
          }
        }
        if touching {
          cost = Double(PeakLabels.Price.besideTouching) + abs(r.midY - topY) / 2 + across
        } else {
          cost = Double(PeakLabels.Price.besideArrow) + length * (1 + 2 * lean * lean)
        }
      }
      if !touching {
        guard leaving != nil, length >= shortest else { return nil }
        let twin = gap * 1.5 * gap * 1.5
        let near2 = gap * gap
        for k in tx.indices where k != i {
          let (dx, dy) = (tx[k] - topX, ty[k] - topY)
          guard dx * dx + dy * dy > twin else { continue }
          if Fast.distanceSquared(tx[k], ty[k], sx, sy, topX, topY) < near2 { return nil }
        }
      }
      cost += Double(PeakLabels.Price.covering) * Double(covered(r))
      return (sx, sy, !touching, cost)
    }

    /// `PeakLabels.Taken.clear` for every label leaving.
    @inline(__always)
    func clearOfTaken(_ r: Box, _ arrow: Bool, _ sx: Double, _ sy: Double, _ i: Int) -> Bool {
      guard !taken.isEmpty else { return true }
      let (topX, topY) = (tx[i], ty[i])
      for (k, t) in taken.enumerated() {
        let tb = takenBoxes[k]
        if tb.grown(margin).meets(r) { return false }
        if let a = t.arrow,
          Fast.crosses(Double(a.from.x), Double(a.from.y), Double(a.to.x), Double(a.to.y), r.grown(margin / 2))
        {
          return false
        }
        if arrow {
          if Fast.crosses(sx, sy, topX, topY, tb.grown(margin / 2)) { return false }
          if let a = t.arrow,
            Fast.intersects(sx, sy, topX, topY, Double(a.from.x), Double(a.from.y), Double(a.to.x), Double(a.to.y))
          {
            return false
          }
          for run in t.line {
            for (p, q) in zip(run, run.dropFirst())
            where Fast.intersects(sx, sy, topX, topY, Double(p.x), Double(p.y), Double(q.x), Double(q.y)) {
              return false
            }
          }
        }
      }
      return true
    }
  }

  /// A spot for a label: its box, its box and arrow together a margin wider (two spots whose extents don't meet are
  /// apart), where its arrow starts if it has one, its peak's top, its price and its form.
  struct Cand {
    var box: Box
    var ext: Box
    var sx: Double
    var sy: Double
    var arrow: Bool
    var tx: Double
    var ty: Double
    var cost: Double
    var form: Int

    var rect: CGRect { box.cg }
    var start: CGPoint? { arrow ? CGPoint(x: sx, y: sy) : nil }
  }

  /// One layout's world: the labels' sizes, the peaks, the graph and what's on it, and each label's candidate spots,
  /// worked out once a layout and only as far as they're needed. Every spot here keeps the hard rules of its own
  /// (`PeakLabels.spot`) and keeps clear of the labels leaving; whether two spots can both be taken is `apart`.
  final class Field {
    let input: Input
    let n: Int
    let forms: Int
    var last: Int { forms - 1 }
    let tops: [CGPoint]
    let bounds: CGRect
    let gap: CGFloat
    let margin: CGFloat
    let line: PeakLabels.Line
    let ground: Ground
    /// Each label's age rank: 0 the oldest.
    var rank: [Int]
    var order: [Int]
    private var near: [Int: [Cand]] = [:]
    private var touching: [Int: [Cand]] = [:]
    private var far: [Int: [Cand]] = [:]

    init(_ input: Input) {
      self.input = input
      n = min(input.sizes.count, input.tops.count)
      forms = max(1, input.forms)
      tops = input.tops
      bounds = input.bounds
      gap = input.gap
      margin = max(1, input.gap / 2)
      line = PeakLabels.Line(input.trace, within: input.bounds, words: input.words)
      ground = Ground(input, line: line)
      var listed = [Bool](repeating: false, count: n)
      var order: [Int] = []
      for i in input.order where i >= 0 && i < n && !listed[i] {
        listed[i] = true
        order.append(i)
      }
      order += (0..<n).filter { !listed[$0] }
      self.order = order
      rank = [Int](repeating: 0, count: n)
      for (k, i) in order.enumerated() { rank[i] = k }
    }

    func size(_ i: Int, _ f: Int) -> CGSize {
      let sizes = input.sizes[i]
      return sizes.isEmpty ? .zero : sizes[min(f, sizes.count - 1)]
    }

    @inline(__always)
    func extent(_ b: Box, _ arrow: Bool, _ sx: Double, _ sy: Double, _ i: Int) -> Box {
      var box = b
      if arrow {
        let (tx, ty) = (ground.tx[i], ground.ty[i])
        box = box.union(Box(x0: min(sx, tx), y0: min(sy, ty), x1: max(sx, tx), y1: max(sy, ty)))
      }
      return box.grown(ground.margin)
    }

    /// The spot at `b` for label `i` in form `f`, by its own rules and clear of the labels leaving; nil where it can't
    /// go. A label placed before costs more the further it goes from where it was, so one that must move moves little.
    @inline(__always)
    func cand(_ i: Int, _ f: Int, _ b: Box) -> Cand? {
      guard let s = ground.spot(b, i), ground.clearOfTaken(b, s.arrow, s.sx, s.sy, i) else { return nil }
      var cost = s.cost
      if i < input.previous.count, let was = input.previous[i] {
        cost += LabelSolver.movePenalty * hypot(b.midX - Double(was.midX), b.midY - Double(was.midY))
      }
      return Cand(
        box: b, ext: extent(b, s.arrow, s.sx, s.sy, i), sx: s.sx, sy: s.sy, arrow: s.arrow, tx: ground.tx[i],
        ty: ground.ty[i], cost: cost, form: f)
    }

    /// A spot by its own rules alone, the labels leaving aside, as a candidate in form `f` (`giveWay`).
    func bare(_ i: Int, _ f: Int, _ sp: PeakLabels.Spot) -> Cand {
      let b = Box(sp.rect)
      let (sx, sy) = (Double(sp.start?.x ?? 0), Double(sp.start?.y ?? 0))
      return Cand(
        box: b, ext: extent(b, sp.start != nil, sx, sy, i), sx: sx, sy: sy, arrow: sp.start != nil, tx: ground.tx[i],
        ty: ground.ty[i], cost: Double(sp.cost), form: f)
    }

    /// Its place of last time in form `f` (centred where it was), if that's still a spot: the first a layout keeps.
    func kept(_ i: Int, _ f: Int) -> Cand? {
      guard i < input.previous.count, let was = input.previous[i], was != .zero else { return nil }
      let size = self.size(i, f)
      let rect = CGRect(
        x: was.midX - size.width / 2, y: was.midY - size.height / 2, width: size.width, height: size.height)
      guard var c = cand(i, f, Box(rect)) else { return nil }
      c.cost -= Double(PeakLabels.Price.staying)
      return c
    }

    /// Label `i`'s spots in form `f` near its peak, cheapest first: over it (centred, shifted, higher), beside it, below
    /// it; its place of last time first and cheaper.
    func nearCands(_ i: Int, _ f: Int) -> [Cand] {
      let slot = i * forms + f
      if let made = near[slot] { return made }
      var out = generate(i, f, under: .infinity)
      out.sort { $0.cost < $1.cost }
      near[slot] = out
      return out
    }

    /// Those of label `i`'s near spots in form `f` that cost less than `limit`, cheapest first: only the rows and
    /// columns that can, by the least their arrow's length adds, are worked out.
    func nearCands(_ i: Int, _ f: Int, under limit: Double) -> [Cand] {
      if let made = near[i * forms + f] { return Array(made.prefix { $0.cost < limit }) }
      var out = generate(i, f, under: limit).filter { $0.cost < limit }
      out.sort { $0.cost < $1.cost }
      return out
    }

    private func generate(_ i: Int, _ f: Int, under limit: Double) -> [Cand] {
      let top = tops[i]
      let (tx, ty) = (Double(top.x), Double(top.y))
      let size = self.size(i, f)
      let (width, height) = (Double(size.width), Double(size.height))
      let g = Double(gap)
      let shortest = g * 5
      let stepX = max(2, width / 8)
      let stepY = max(2, height / 8)
      let bx = ground.bounds
      var out: [Cand] = []
      out.reserveCapacity(limit == .infinity ? 1024 : 64)
      var seen = Set<Int64>(minimumCapacity: limit == .infinity ? 4096 : 256)
      @inline(__always) func key(_ x: Double, _ y: Double) -> Int64 {
        (Int64((x * 4).rounded()) << 32) ^ (Int64((y * 4).rounded()) & 0xFFFF_FFFF)
      }
      if let k = kept(i, f) {
        seen.insert(key(k.box.x0, k.box.y0))
        out.append(k)
      }
      @inline(__always) func consider(_ x: Double, _ y: Double) {
        guard seen.insert(key(x, y)).inserted, let c = cand(i, f, Box(x: x, y: y, w: width, h: height)) else { return }
        out.append(c)
      }
      var centres: [Double] = [tx]
      let reach = Int((width * 1.6 / stepX).rounded(.up))
      for k in 1...max(reach, 1) {
        centres.append(tx + Double(k) * stepX)
        centres.append(tx - Double(k) * stepX)
      }
      let edges = [bx.x0 + width / 2, bx.x1 - width / 2] + (ground.flush > bx.x0 + 0.5 ? [ground.flush + width / 2] : [])
      for edge in edges where abs(edge - tx) <= width * 1.6 {
        centres.append(edge)
      }
      if width / 2 - g > 0 { centres += [tx + width / 2 - g, tx - width / 2 + g] }
      let m = ground.margin
      for (ox, oy) in zip(ground.tx, ground.ty) where !(ox == tx && oy == ty) && abs(ox - tx) < width + m {
        let middle = (ox + tx) / 2
        centres.append(ox > tx ? middle - m / 2 - width / 2 : middle + m / 2 + width / 2)
      }
      let (shiftedTouching, shiftedArrow) = (Double(PeakLabels.Price.shiftedTouching), Double(PeakLabels.Price.shiftedArrow))
      // Right above, touching: from 0 centred, 150 shifted.
      for centre in centres
      where abs(centre - tx) < 0.5 || shiftedTouching + 2 * abs(centre - tx) < limit || shiftedArrow < limit {
        consider(centre - width / 2, ty - g - height)
      }
      // Higher, with an arrow: at least 100 and half its rise centred, 200 and its rise shifted.
      var bottom = ty - shortest
      while bottom - height >= bx.y0 - 1e-6 {
        let rise = ty - bottom
        let centredLeast = Double(PeakLabels.Price.centredHigher) + rise / 2
        if centredLeast >= limit { break }
        let shiftedLeast = shiftedArrow + rise
        for centre in centres where abs(centre - tx) < 0.5 || shiftedLeast + abs(centre - tx) / 2 < limit {
          consider(centre - width / 2, bottom - height)
        }
        bottom -= stepY
      }
      // Beside: at least 300.
      if Double(PeakLabels.Price.besideTouching) < limit {
        for side in [1.0, -1.0] {
          for o in 0...10 {
            let x = side > 0 ? tx + g + Double(o) * stepX : tx - g - width - Double(o) * stepX
            for lift in -4...4 {
              let midY = ty + Double(lift) * height / 8
              consider(x, midY - height / 2)
            }
          }
        }
      }
      // Below: at least 600 and its drop.
      var below = ty + shortest
      while below + height <= bx.y1 + 1e-6, Double(PeakLabels.Price.below) + (below - ty) < limit {
        for centre in centres { consider(centre - width / 2, below) }
        below += stepY * 2
      }
      return out
    }

    /// Every spot right by label `i`'s peak in form `f`, no arrow, a sixth of a gap apart, cheapest first: over it (its bottom
    /// a gap above the top, the top under it) and beside it (level with the top, up to two and a half gaps across).
    ///
    /// Over it only at a gap, as the first layout's spots are (`PeakLabels.spots`): the rule prices a label over its peak
    /// the same at any height up to two and a half gaps, so a label coming home stopped at the first that fit, and the gap
    /// under labels right on their peaks went from 13 to 33 points at 2001 points (constrained-961, 906 and 926 MHz). The
    /// owner: the same gap every time.
    func touchingCands(_ i: Int, _ f: Int) -> [Cand] {
      let slot = i * forms + f
      if let made = touching[slot] { return made }
      let size = self.size(i, f)
      let (w, h) = (Double(size.width), Double(size.height))
      let (tx, ty) = (ground.tx[i], ground.ty[i])
      let g = ground.gap
      let step = max(1, g / 6)
      var out: [Cand] = []
      var x = tx - w + g
      while x <= tx - g {
        if let c = cand(i, f, Box(x: x, y: ty - g - h, w: w, h: h)), !c.arrow { out.append(c) }
        x += step
      }
      for side in [1.0, -1.0] {
        var across = g
        while across <= g * 2.5 {
          var midY = ty - h / 2 + g
          while midY <= ty + h / 2 - g {
            let x = side > 0 ? tx + across : tx - across - w
            if let c = cand(i, f, Box(x: x, y: midY - h / 2, w: w, h: h)), !c.arrow { out.append(c) }
            midY += step
          }
          across += step
        }
      }
      out.sort { $0.cost < $1.cost }
      touching[slot] = out
      return out
    }

    /// Label `i`'s spots in form `f` anywhere in the graph, a gap apart, cheapest first: for a label no spot near its
    /// peak takes (a long arrow beats a smaller label).
    func farCands(_ i: Int, _ f: Int) -> [Cand] {
      let slot = i * forms + f
      if let made = far[slot] { return made }
      let size = self.size(i, f)
      let (w, h) = (Double(size.width), Double(size.height))
      let step = max(2, Double(gap))
      let bx = ground.bounds
      var out: [Cand] = []
      var y = bx.y0
      while y + h <= bx.y1 + 1e-6 {
        var x = bx.x0
        while x + w <= bx.x1 + 1e-6 {
          if let c = cand(i, f, Box(x: x, y: y, w: w, h: h)) { out.append(c) }
          x += step
        }
        y += step
      }
      out.sort { $0.cost < $1.cost }
      far[slot] = out
      return out
    }

    /// Whether spots `a` and `b` of two labels can both be taken (`PeakLabels.Layout.apart`): the labels apart, neither
    /// on the other's arrow, the arrows not crossing. With `corners`, an arrow may run under the other's corner a
    /// little (`PeakLabels.throughCorner`), as `wholeByCorner` lets it.
    @inline(__always)
    static func apart(_ a: Cand, _ b: Cand, _ margin: Double, corners: Bool = false) -> Bool {
      if !a.ext.meets(b.ext) { return true }
      if a.box.grown(margin).meets(b.box) { return false }
      @inline(__always) func under(_ c: Cand, _ box: Box) -> Bool {
        guard Fast.crosses(c.sx, c.sy, c.tx, c.ty, box) else { return false }
        return !(corners
          && PeakLabels.throughCorner(CGPoint(x: c.sx, y: c.sy), CGPoint(x: c.tx, y: c.ty), box.cg))
      }
      if b.arrow, under(b, a.box.grown(margin / 2)) { return false }
      if a.arrow {
        if under(a, b.box.grown(margin / 2)) { return false }
        if b.arrow, Fast.intersects(a.sx, a.sy, a.tx, a.ty, b.sx, b.sy, b.tx, b.ty) { return false }
      }
      return true
    }
  }

  /// The labels placed so far in a layout.
  struct State {
    let field: Field
    var placed: [Cand?]

    init(field: Field) {
      self.field = field
      placed = Array(repeating: nil, count: field.n)
    }

    func fits(_ c: Cand, _ i: Int, corners: Bool = false) -> Bool {
      let margin = field.ground.margin
      for j in 0..<field.n where j != i {
        guard let o = placed[j] else { continue }
        if !Field.apart(c, o, margin, corners: corners) { return false }
      }
      return true
    }

    /// The cheapest spot for `i` in form `f` clean with those placed: near its peak, else anywhere. With fix 2, of the
    /// first few that fit, the cheapest with its arrow's crowding of the others' (`crowding`).
    func cheapest(_ i: Int, _ f: Int) -> Cand? {
      for list in [field.nearCands(i, f), field.farCands(i, f)] {
        guard LabelSolver.fix2 else {
          if let c = list.first(where: { fits($0, i) }) { return c }
          continue
        }
        var best: (Double, Cand)?
        var looked = 0
        for c in list where fits(c, i) {
          if let b = best, c.cost >= b.0 { break }
          let total = c.cost + crowding(c, i)
          if total < best?.0 ?? .infinity { best = (total, c) }
          looked += 1
          if looked >= 12 { break }
        }
        if let best { return best.1 }
      }
      return nil
    }

    /// What `c`'s arrow running close to the arrows of the labels placed costs (fix 2): for each, the length of `c`'s arrow
    /// within `crowdGaps` gaps of it, but for the last stretch by its own top, where close tops bring arrows together,
    /// at `crowdCost` a point. None for a label right by its peak.
    func crowding(_ c: Cand, _ i: Int) -> Double {
      guard LabelSolver.fix2, c.arrow else { return 0 }
      let g = field.ground.gap
      let near2 = (LabelSolver.crowdGaps * g) * (LabelSolver.crowdGaps * g)
      let (dx, dy) = (c.tx - c.sx, c.ty - c.sy)
      let length = (dx * dx + dy * dy).squareRoot()
      let counted = length - LabelSolver.crowdGaps * g
      guard counted > 0 else { return 0 }
      let step = max(2, g / 4)
      var total = 0.0
      for j in 0..<field.n where j != i {
        guard let o = placed[j], o.arrow else { continue }
        // Arrows whose boxes of reach don't come within the distance can't crowd.
        let reach = LabelSolver.crowdGaps * g
        guard min(c.sx, c.tx) - reach < max(o.sx, o.tx), min(o.sx, o.tx) - reach < max(c.sx, c.tx),
          min(c.sy, c.ty) - reach < max(o.sy, o.ty), min(o.sy, o.ty) - reach < max(c.sy, c.ty)
        else { continue }
        var t = 0.0
        while t <= counted {
          let (px, py) = (c.sx + dx * t / length, c.sy + dy * t / length)
          if Fast.distanceSquared(px, py, o.sx, o.sy, o.tx, o.ty) < near2 { total += step }
          t += step
        }
      }
      return total * LabelSolver.crowdCost
    }
  }

  /// An exact search for a few labels' spots together (constraint programming): each member's spots a domain of up to
  /// 128, cheapest first, held as a bitset; taking a spot ANDs every other member's live spots with the spots it leaves
  /// possible (worked out the first time that spot is taken), so a member left with none is seen at once and the search
  /// backs up. The member with the fewest spots left goes first (the oldest of equal ones), its spots cheapest first; a
  /// branch whose cost, with each other member's cheapest live spot, can't beat the best found is cut. It stops after
  /// `budget` spots taken: a count, so the result is the same on any Mac.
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
      /// The set bits, lowest first, while `body` says go on.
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
    let domains: [[Cand]]
    var budget: Int
    var nodes = 0
    /// Spots taken after the first arrangement is found, to find a cheaper one.
    var improve = Int.max
    /// For member v's spot a, member u's spots it leaves possible.
    private var compat: [Bits?]
    private let width: Int

    init(field: Field, members: [Int], domains: [[Cand]], budget: Int) {
      self.field = field
      self.members = members
      self.domains = domains.map { Array($0.prefix(128)) }
      self.budget = budget
      width = self.domains.map(\.count).max() ?? 0
      compat = Array(repeating: nil, count: members.count * width * members.count)
    }

    private mutating func leaves(_ v: Int, _ a: Int, _ u: Int) -> Bits {
      let key = (v * width + a) * members.count + u
      if let known = compat[key] { return known }
      let c = domains[v][a]
      var bits = Bits()
      let margin = field.ground.margin
      for (k, d) in domains[u].enumerated() where Field.apart(c, d, margin) { bits.insert(k) }
      compat[key] = bits
      return bits
    }

    /// The cheapest arrangement found: each member's spot, by index into its domain; nil when none was found.
    mutating func run() -> (cost: Double, chosen: [Int])? {
      let k = members.count
      guard domains.allSatisfy({ !$0.isEmpty }), k > 0 else { return nil }
      var best: (cost: Double, chosen: [Int])?
      var bound = Double.infinity
      var chosen = [Int](repeating: -1, count: k)
      let ranks = members.map { field.rank[$0] }
      func dfs(_ live: [Bits], _ cost: Double, _ left: Int) {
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

  /// A crowd's labels in tiers above and below its peaks, found by dynamic programming over the peaks from left to right,
  /// as boundary labeling places labels with leaders that may not cross (Bekos, Niedermann and Nöllenburg's survey; Fink
  /// and Suri): labels in a tier keep their peaks' order, so the state after each label is only, for each tier on each
  /// side, the leftmost x the next label there may start at, pushed right by the labels in that tier and by the arrows
  /// from deeper tiers that pass through it. The states are kept best-first, one whose every frontier is no further
  /// right than another's and whose cost is no higher dominating it.
  struct Tiers {
    let field: Field
    /// Whether a spot is clean with the labels not in the crowd, where they stay.
    let fits: (Cand, Int) -> Bool
    static let kept = 48
    static let starts = 6
    /// Each spot tried, by label, form and place: a state's extension tries the same spots as its neighbours'.
    var made: [Int64: Cand?] = [:]

    struct Partial {
      var spots: [Cand] = []
      var frontier: [Double]
      var cost: Double = 0
    }

    /// The crowd `members` (each in form `forms[k]`) in tiers: each label's spot, by member; nil where no arrangement
    /// with every label clean was found.
    mutating func run(_ members: [Int], forms: [Int]) -> [Cand]? {
      let g = field.ground
      let k = members.count
      guard k > 0 else { return nil }
      let across = (0..<k).sorted { (g.tx[members[$0]], members[$0]) < (g.tx[members[$1]], members[$1]) }
      let h = members.indices.map { Double(field.size(members[$0], forms[$0]).height) }.max() ?? 0
      let spacing = g.margin + 1
      let step = h + spacing
      let highest = members.map { g.ty[$0] }.min() ?? 0
      let lowest = members.map { g.ty[$0] }.max() ?? 0
      var best: (cost: Double, spots: [Cand])?
      var found = 0
      // Where the nearest tier starts: right by the peaks, a quarter of a label further each try, below and above.
      for start in 0..<Self.starts {
        let below0 = lowest + g.gap * 5 + Double(start) * h / 4
        let above0 = highest - g.gap * 5 - h - Double(start) * h / 4
        var ys: [(y: Double, below: Bool, tier: Int)] = []
        var t = 0
        while below0 + Double(t) * step + h <= g.bounds.y1 + 1e-6 {
          ys.append((below0 + Double(t) * step, true, t))
          t += 1
        }
        t = 0
        while above0 - Double(t) * step >= g.bounds.y0 - 1e-6 {
          ys.append((above0 - Double(t) * step, false, t))
          t += 1
        }
        guard !ys.isEmpty else { continue }
        if let result = search(members, forms: forms, across: across, tiers: ys, h: h, spacing: spacing),
          result.cost < best?.cost ?? .infinity
        {
          best = result
        }
        if best != nil {
          found += 1
          if found >= 2 { break }
        }
      }
      return best?.spots
    }

    private mutating func search(
      _ members: [Int], forms: [Int], across: [Int], tiers: [(y: Double, below: Bool, tier: Int)], h: Double,
      spacing: Double
    ) -> (cost: Double, spots: [Cand])? {
      let g = field.ground
      let k = members.count
      var beam = [Partial(spots: [], frontier: Array(repeating: -.infinity, count: tiers.count))]
      var order: [Int] = []
      for v in across {
        let i = members[v]
        let size = field.size(i, forms[v])
        let (w, hh) = (Double(size.width), Double(size.height))
        let ideal = min(max(g.tx[i] - w / 2, g.flush), g.bounds.x1 - w)
        var next: [Partial] = []
        for partial in beam {
          for (t, tier) in tiers.enumerated() {
            // A tier as far as the label's own peak allows: below it, its top under the peak; above it, its bottom over.
            let y = tier.below ? tier.y : tier.y + h - hh
            if tier.below ? y < g.ty[i] + g.gap * 5 - 1e-6 : y + hh > g.ty[i] - g.gap * 5 + 1e-6 { continue }
            let first = partial.frontier[t]
            var xs: [Double] = [max(ideal, first)]
            for d in 1...6 {
              let x = ideal + Double(d) * w / 4
              if x > first { xs.append(x) }
              let left = ideal - Double(d) * w / 4
              if left >= first { xs.append(left) }
            }
            for x in xs where x >= g.bounds.x0 - 1e-6 && x + w <= g.bounds.x1 + 1e-6 {
              let key =
                (Int64(i) << 48) ^ (Int64(forms[v]) << 44) ^ (Int64((x * 4).rounded()) << 22)
                ^ Int64((y * 4).rounded())
              let spot: Cand?
              if let known = made[key] {
                spot = known
              } else {
                let c = field.cand(i, forms[v], Box(x: x, y: y, w: w, h: hh))
                spot = c.flatMap { fits($0, i) ? $0 : nil }
                made[key] = .some(spot)
              }
              guard let c = spot else { continue }
              guard partial.spots.allSatisfy({ Field.apart(c, $0, g.margin) }) else { continue }
              var grown = partial
              grown.spots.append(c)
              grown.cost += c.cost
              grown.frontier[t] = c.box.x1 + spacing
              // Its arrow through the tiers nearer its peak, on its side: no later label there may cover it.
              if c.arrow {
                for (s, other) in tiers.enumerated() where s != t && other.below == tier.below && other.tier < tier.tier {
                  let (y0, y1) = (other.y, other.y + h)
                  let (ay, by) = (c.sy, c.ty)
                  let lo = max(min(ay, by), y0)
                  let hi = min(max(ay, by), y1)
                  guard lo <= hi, abs(by - ay) > 1e-9 else { continue }
                  let xa = c.sx + (c.tx - c.sx) * (lo - ay) / (by - ay)
                  let xb = c.sx + (c.tx - c.sx) * (hi - ay) / (by - ay)
                  grown.frontier[s] = max(grown.frontier[s], max(xa, xb) + g.margin / 2 + 1)
                }
              }
              next.append(grown)
            }
          }
        }
        if next.isEmpty { return nil }
        // Best first; a state no better than one with every frontier no further right goes.
        next.sort { $0.cost < $1.cost }
        var keep: [Partial] = []
        for p in next {
          if keep.contains(where: { q in zip(q.frontier, p.frontier).allSatisfy { $0 <= $1 + 1e-9 } }) { continue }
          keep.append(p)
          if keep.count >= Self.kept { break }
        }
        beam = keep
        order.append(v)
      }
      guard let done = beam.first, done.spots.count == k else { return nil }
      var spots = [Cand](repeating: done.spots[0], count: k)
      for (n, v) in order.enumerated() { spots[v] = done.spots[n] }
      return (done.cost, spots)
    }
  }
}
