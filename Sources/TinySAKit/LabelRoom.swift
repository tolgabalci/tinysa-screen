import CoreGraphics
import Foundation

/// Room for the peaks' labels above the analyzer's picture, made in the app's own drawing and never by changing the
/// analyzer's range. The window's empty space above the picture is the labels' to use as it is. Room above is the
/// normal place for a crowd (the owner's requirement, 5): where the next step of room would leave fewer labels drawn
/// smaller, below their peaks, far from them or over the held line (`need`, `wants`), the window makes it, in steps
/// (`level`): first the picture slides down into the room below it, unscaled, then it shrinks to leave a band above
/// it, as a narrower window would. The room goes straight to the step the labels want, in one move, and back in one
/// move to the smallest step they still use once the rest has gone unused for `unusedFor`, so the picture is rarely
/// scaled (the owner's "maybe 1 or 2 jumps").
public struct LabelRoom: Equatable, Sendable {
  /// A step of room, in the screen's pixels: about a whole label's height and its gap above its peak.
  public static let step: CGFloat = 30
  /// How many steps there are at most.
  public static let steps = 3
  /// How long the room the steps gave goes unused before it's given back.
  public static let unusedFor: TimeInterval = 60

  /// How many steps of room above the picture are asked for (0: none, the picture as it fits).
  public private(set) var level = 0
  private var unusedSince: Date?
  /// The most steps the labels used while the room above them went unused: where it goes back to.
  private var inUse = 0

  public init() {}

  /// The room asked for above the picture, in the screen's pixels.
  public var wanted: CGFloat { CGFloat(level) * Self.step }

  /// After a layout of the labels: `more`, how many steps more the labels want (`wants`); `used`, how much room above
  /// the picture they take, in the screen's pixels; `rooms`, the room above the picture at each level from none, in
  /// the screen's pixels. The steps wanted at once, in one move; back in one move to the smallest step the labels still
  /// used once the room above it has gone unused for `unusedFor`. Whether the level changed.
  public mutating func laidOut(more: Int, used: CGFloat, rooms: [CGFloat], at now: Date) -> Bool {
    if more > 0, level < Self.steps {
      level = min(Self.steps, level + more)
      unusedSince = nil
      return true
    }
    // The smallest level whose room holds what the labels take.
    let holding =
      (0..<level).first { $0 < rooms.count && Double(used) <= Double(rooms[$0]) + 0.5 } ?? level
    guard holding < level else {
      unusedSince = nil
      return false
    }
    guard let since = unusedSince else {
      unusedSince = now
      inUse = holding
      return false
    }
    inUse = max(inUse, holding)
    guard now.timeIntervalSince(since) >= Self.unusedFor else { return false }
    level = inUse
    unusedSince = nil
    return true
  }

  /// Clear Peaks, another span: no room asked for.
  public mutating func reset() {
    level = 0
    unusedSince = nil
  }

  /// Where a picture of `size` (the screen's pixels) goes in `area` (points, y up from the bottom left) with `wanted`
  /// of the screen's pixels of room above it: as it fits, centred, where the room above it is enough; else slid down
  /// into the room below, unscaled; else scaled down to leave the room, at the bottom. Its frame and its scale.
  public static func place(_ size: CGSize, in area: CGSize, wanted: CGFloat) -> (rect: CGRect, scale: CGFloat) {
    guard size.width > 0, size.height > 0 else { return (.zero, 0) }
    let fit = min(area.width / size.width, area.height / size.height)
    let free = area.height - size.height * fit
    var scale = fit
    var bottom: CGFloat
    if wanted * fit <= free / 2 {
      bottom = free / 2
    } else if wanted * fit <= free {
      bottom = free - wanted * fit
    } else {
      scale = min(area.width / size.width, area.height / (size.height + wanted))
      bottom = 0
    }
    let width = size.width * scale
    bottom = max(0, bottom)
    return (CGRect(x: (area.width - width) / 2, y: bottom, width: width, height: size.height * scale), scale)
  }

  /// The room above a picture of `size` placed in `area` with `wanted` asked for, in the screen's pixels.
  public static func above(_ size: CGSize, in area: CGSize, wanted: CGFloat) -> CGFloat {
    let (rect, scale) = place(size, in: area, wanted: wanted)
    return scale > 0 ? (area.height - rect.maxY) / scale : 0
  }

  /// What a layout of the labels gives up that room above the picture could spare: how many labels it draws smaller
  /// than whole, below their peaks, further than `PeakLabels.nearHeights` of their heights from them, or on the held
  /// line (over a quarter of their width of it: one that only grazes it is no reason to scale the picture). The owner's
  /// requirement, 5: room above comes before any of these.
  public struct Need: Equatable, Sendable {
    public var smaller = 0
    public var below = 0
    public var far = 0
    public var overLine = 0

    public init(smaller: Int = 0, below: Int = 0, far: Int = 0, overLine: Int = 0) {
      (self.smaller, self.below, self.far, self.overLine) = (smaller, below, far, overLine)
    }

    /// One number for two layouts to be compared by: smaller counts most, the held line least.
    public var weight: Int { 8 * smaller + 4 * below + 2 * far + overLine }
  }

  /// What the labels `placed` for peaks whose tops are at `tops` give up (`Need`), in a layout's points: `whole` the
  /// labels' whole form, `gap` the room between a label and its peak right by it, `trace` the held line's points.
  public static func need(
    _ placed: [(place: PeakLabels.Place, form: PeakLabels.Form)], tops: [CGPoint], whole: PeakLabels.Form,
    gap: CGFloat, trace: [CGPoint?], within bounds: CGRect
  ) -> Need {
    let line = PeakLabels.Line(trace, within: bounds)
    var need = Need()
    for (i, label) in placed.enumerated() where i < tops.count && label.place.rect != .zero {
      let rect = label.place.rect
      if label.form != whole { need.smaller += 1 }
      if rect.minY >= tops[i].y + gap - 0.5 { need.below += 1 }
      if PeakLabels.reach(rect, to: tops[i]) > PeakLabels.nearHeights * rect.height { need.far += 1 }
      if CGFloat(line.covered(by: rect)) > rect.width / 4 { need.overLine += 1 }
    }
    return need
  }

  /// `need` as the owner weighed requirement 5 (2026-12-15): room above where it's free, below near and clean before the
  /// picture shrinks for it, and shrunk for a crowd or where below would be far or ugly. A label below its peak counts
  /// only where it's far, on the held line, its arrow across the line, or in a crowd (`crowd` labels or more away from
  /// their peaks); one near below its peak and clean is fine as it is. The second layout (`LabelSolver`) asks for room by
  /// it, through the same steps (`stepsWanted`).
  public static func weighedNeed(
    _ placed: [(place: PeakLabels.Place, form: PeakLabels.Form)], tops: [CGPoint], whole: PeakLabels.Form,
    gap: CGFloat, trace: [CGPoint?], within bounds: CGRect
  ) -> Need {
    let line = PeakLabels.Line(trace, within: bounds)
    let shown = placed.indices.filter { $0 < tops.count && placed[$0].place.rect != .zero }
    let crowded = shown.filter { placed[$0].place.away }.count >= crowd
    var need = Need()
    for i in shown {
      let (rect, form) = (placed[i].place.rect, placed[i].form)
      let far = PeakLabels.reach(rect, to: tops[i]) > PeakLabels.nearHeights * rect.height
      let onLine = CGFloat(line.covered(by: rect)) > rect.width / 4
      if form != whole { need.smaller += 1 }
      if far { need.far += 1 }
      if onLine { need.overLine += 1 }
      guard rect.minY >= tops[i].y + gap - 0.5 else { continue }
      let across = placed[i].place.arrowStart.map { line.crosses(from: $0, to: tops[i], spared: 3 * gap) } ?? false
      if crowded || far || onLine || across { need.below += 1 }
    }
    return need
  }

  /// How many labels away from their peaks (with an arrow) make a layout a crowd (`weighedNeed`). On four RFID
  /// inventories replayed at the owner's window (2001 × 1358 points), layouts with no crowd had 0 to 3 labels away and
  /// crowds 12 to 20.
  public static let crowd = 4

  /// Whether a layout wants a step of room above the picture: laid out again with it, the labels give up less
  /// (`more` against `now`).
  public static func wants(_ now: Need, _ more: Need) -> Bool { more.weight < now.weight }

  /// How many steps more a layout wants (0 none): `now`, what it gives up with the room it has, and `more`, what it
  /// gives up laid out again with each further step's room, the next first (nil for a step that gives no more room, or
  /// whose layout puts no label in the room it adds). The smallest step that spares the most: a bigger one only where it
  /// spares a label the smaller ones don't (the owner, 2026-12-16: "only shrink as much as you need"). Any layout engine
  /// answers it the same way, laying out once with the room it has and once with each further step's (`ScreenView`'s
  /// `roomsAbove`), and the window makes the room (`laidOut`): the window's free room first, then a slide, then a shrink
  /// with a slide (`place`).
  ///
  /// `lastResort`: the further step, by its place in `more`, taken only where it spares a label drawn smaller: the last
  /// step where it means scaling the picture down (`lastResort(level:scales:)`). The owner: "If resizing of the tinySA
  /// image is necessary, I want the third level to be used only as a last resort to having labels shrunk." Labels
  /// below their peaks, far from them or on the held line are no reason for it.
  public static func stepsWanted(_ now: Need, _ more: [Need?], lastResort: Int? = nil) -> Int {
    var best = (steps: 0, need: now)
    for (k, need) in more.enumerated() {
      guard let need, need.weight < best.need.weight else { continue }
      if k == lastResort, need.smaller >= best.need.smaller { continue }
      best = (k + 1, need)
    }
    return best.steps
  }

  /// Which further step (by its place in the steps from `level` on, the next first) is the last resort for labels
  /// drawn smaller (`stepsWanted`): the last step, where reaching it scales the picture down (`scales`); nil where it
  /// doesn't, or where the room is already there.
  public static func lastResort(level: Int, scales: Bool) -> Int? {
    scales && level < steps ? steps - level - 1 : nil
  }
}
