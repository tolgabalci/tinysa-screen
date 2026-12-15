import CoreGraphics
import Foundation

/// Room for the peaks' labels above the analyzer's picture, made in the app's own drawing and never by changing the
/// analyzer's range. The window's empty space above the picture is the labels' to use as it is. Room above is the
/// normal place for a crowd (the owner's requirement, 5): where the next step of room would leave fewer labels drawn
/// smaller, below their peaks, far from them or over the held line (`need`, `wants`), the window makes it, a step at a
/// time (`level`): first the picture slides down into the room below it, unscaled, then it shrinks to leave a band
/// above it, as a narrower window would. More comes at once, and a step goes only once the room it gave has gone
/// unused for `unusedFor`, so the picture is rarely scaled.
public struct LabelRoom: Equatable, Sendable {
  /// A step of room, in the screen's pixels: about a whole label's height and its gap above its peak.
  public static let step: CGFloat = 30
  /// How many steps there are at most.
  public static let steps = 3
  /// How long the room a step gave goes unused before it's given back.
  public static let unusedFor: TimeInterval = 30

  /// How many steps of room above the picture are asked for (0: none, the picture as it fits).
  public private(set) var level = 0
  private var unusedSince: Date?

  public init() {}

  /// The room asked for above the picture, in the screen's pixels.
  public var wanted: CGFloat { CGFloat(level) * Self.step }

  /// After a layout of the labels: `pressed`, whether it wants more room above (`wants`); `used`, how much room above
  /// the picture they take, in the screen's pixels; `lower`, the room above the picture a step less would leave. One
  /// more step at once where it wants it; a step less once the room it gave has gone unused for `unusedFor`. Whether
  /// the level changed.
  public mutating func laidOut(pressed: Bool, used: CGFloat, lower: CGFloat, at now: Date) -> Bool {
    if pressed, level < Self.steps {
      level += 1
      unusedSince = nil
      return true
    }
    guard level > 0, !pressed, Double(used) <= Double(lower) + 0.5 else {
      unusedSince = nil
      return false
    }
    guard let since = unusedSince else {
      unusedSince = now
      return false
    }
    guard now.timeIntervalSince(since) >= Self.unusedFor else { return false }
    level -= 1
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

  /// Whether a layout wants the next step of room above the picture: laid out again with it, the labels give up less
  /// (`more` against `now`). Any layout engine answers it the same way, laying out once with the room it has and once
  /// with the room the next step would give (`ScreenView`'s `nextRoom`), and the window makes the room (`laidOut`).
  public static func wants(_ now: Need, _ more: Need) -> Bool { more.weight < now.weight }
}
