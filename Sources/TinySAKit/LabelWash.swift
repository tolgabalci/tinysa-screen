import Foundation

/// A new label's wash: its box's background in a colour (the theme's) that holds, then eases out to the label's black,
/// as a new row of the window's side list does. Played faster than it happened (a GIF, the window's replay), it's timed
/// by what's seen, and shorter the faster it plays (`onScreen`).
public struct LabelWash: Hashable, Sendable {
  /// How long it holds at its fullest, then how long it fades, in seconds of playing.
  public var held: TimeInterval
  public var fade: TimeInterval
  /// How strong the colour is over the label's black at its fullest, from 0 to 1.
  public var strength: Double
  public var color: PeakLook.Color

  public init(held: TimeInterval, fade: TimeInterval, strength: Double, color: PeakLook.Color) {
    self.held = held
    self.fade = fade
    self.strength = strength
    self.color = color
  }

  public var total: TimeInterval { held + fade }

  /// How long a new label's wash is seen, in seconds of watching, played `speed` times faster than it happened: 4 at
  /// the speed it happened, less the faster it plays, smoothly, down to 2 at 20× and after.
  public static func onScreen(speed: Double) -> TimeInterval {
    min(4, max(2, 4 - 2 * log(max(speed, 1)) / log(20)))
  }

  /// This wash played `speed` times faster than it happened: held and faded over `onScreen(speed:)`'s share of what
  /// they are at the speed it happened, in seconds of watching.
  public func at(speed: Double) -> LabelWash {
    let share = Self.onScreen(speed: speed) / Self.onScreen(speed: 1)
    return LabelWash(held: held * share, fade: fade * share, strength: strength, color: color)
  }

  /// How much of it shows `age` seconds after the label came: 1 while it holds, then down to 0, slow at both ends;
  /// 0 before and after.
  public func amount(at age: TimeInterval) -> Double {
    guard age >= 0, age < total else { return 0 }
    if age < held { return 1 }
    let x = min(max((age - held) / max(fade, 0.001), 0), 1)
    return (1 + cos(.pi * x)) / 2
  }

  /// How many steps a GIF draws it in: each brings its own colours (the background, and the words' soft edges on
  /// it), and a GIF holds 256. At 16 a busy screen's last steps found none left and drew black.
  public static let steps = 8

  /// `amount(at:)` in `steps`, as a GIF draws it.
  public func level(at age: TimeInterval) -> Double {
    (amount(at: age) * Double(Self.steps)).rounded() / Double(Self.steps)
  }
}

/// Which labels are new, for their wash: one whose signal's time (its row's, `PeakLog.timed`) hasn't shown before, and
/// that isn't a label of the last picture, by its number near where it was (a label that moved, joined another or
/// changed its readouts). A label added by hand never is, nor one with no time yet.
public struct NewLabels: Sendable {
  /// The times shown, and when each last was (they're let go after an hour unseen).
  private var times: [Date: Date] = [:]
  /// The last picture's labels: their numbers and columns.
  private var last: [Seen] = []

  private struct Seen: Sendable {
    var number: Int
    var column: Int
  }

  public init() {}

  /// The numbers of `peaks`' labels new since the last picture. `continuing` false: none, what shows taken as seen
  /// (a replay's first picture, a GIF's). `nearby`: how many columns a label moves and stays itself
  /// (`PeakLog.nearby`).
  public mutating func new(in peaks: [PeakHold.Peak], nearby: Int, continuing: Bool = true, now: Date = Date())
    -> Set<Int>
  {
    var new: Set<Int> = []
    for peak in peaks where continuing && !peak.byHand {
      guard let time = peak.time, times[time] == nil else { continue }
      if last.contains(where: { $0.number == peak.number && abs($0.column - peak.column) <= nearby }) { continue }
      new.insert(peak.number)
    }
    for peak in peaks { if let time = peak.time { times[time] = now } }
    if times.count > 500 { times = times.filter { now.timeIntervalSince($0.value) < 3600 } }
    last = peaks.map { Seen(number: $0.number, column: $0.column) }
    return new
  }
}
