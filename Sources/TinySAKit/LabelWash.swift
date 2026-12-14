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

/// Which labels are new, for their wash, and each wash followed on its own label. A label is followed from one picture
/// to the next by its number where it stayed put, else by its row's time (`PeakLog.timed`), else by its place, so a
/// wash stays on its label as numbers pass from label to label (the lowest free number to a new one). A label is new
/// when it's none of the last picture's, unless it left a moment ago (`back`), even one whose signal had a label
/// before. A label added by hand never is, nor one
/// with no time yet.
///
/// The wash was kept by the label's number, and the time of a row shown in the hour before took its label as old: on a
/// reader's channels, five labels always on the screen, a new label's wash passed to an older label within a picture or
/// two, and a signal whose label came back on its row went unwashed (1.8.0).
public struct NewLabels: Sendable {
  /// How long a label may be gone and come back as itself, its wash going on: a sweep without it. One gone longer is
  /// seen to go, and is new when it comes back.
  public static let back: TimeInterval = 1.5
  /// The last picture's labels.
  private var last: [Seen] = []
  /// The labels that left in the last `back` seconds: when each left, and when its wash began.
  private var left: [(label: Seen, at: Date)] = []
  /// When the hold the labels are on began (`PeakHold.State.since`): another start (Clear Peaks, another span) takes
  /// its labels away, none of them gone of itself.
  private var since: Date?

  private struct Seen: Sendable {
    var number: Int
    var column: Int
    var time: Date?
    /// When its wash began, in the caller's clock; nil for none.
    var wash: Double?
    var byHand = false
  }

  public init() {}

  /// When the next label that left will be gone for good, unless it comes back first (`gone`); nil while none is
  /// away.
  public var leaving: Date? { left.map { $0.at.addingTimeInterval(Self.back) }.min() }

  /// How many labels went away for good by `now`: gone `back` seconds or longer, not come back. Labels added by hand
  /// aren't counted.
  public mutating func gone(now: Date) -> Int {
    let going = left.filter { now.timeIntervalSince($0.at) >= Self.back }
    left = left.filter { now.timeIntervalSince($0.at) < Self.back }
    return going.filter { !$0.label.byHand }.count
  }

  /// None shown, none away: what shows next is all new, and nothing went (the hold off or hidden, a replay's end).
  public mutating func reset() {
    last = []
    left = []
    since = nil
  }

  /// `peaks`' labels new since the last picture, and when the wash of each label washing now began, by its number, on
  /// `clock` (the caller's own: Core Animation's, a GIF's playing), a wash done once it's `lasting` old. `continuing`
  /// false: none new, what shows taken as seen (a replay's first picture, a GIF's). `nearby`: how many columns a label
  /// moves and stays itself (`PeakLog.nearby`). `now`: when the picture is, for `back`. `since`: when the
  /// hold began (`PeakHold.State.since`). `gone`: how many labels went away for good by now (`gone(now:)`).
  public mutating func next(
    _ peaks: [PeakHold.Peak], nearby: Int, continuing: Bool = true, now: Date = Date(), clock: Double = 0,
    lasting: TimeInterval = 0, since start: Date? = nil
  ) -> (new: Set<Int>, washes: [Int: Double], gone: Int) {
    var gone = 0
    if let start, start != since {
      if since != nil {
        last = []
        left = []
      }
      since = start
    } else {
      gone = self.gone(now: now)
    }
    // A row's time is every signal's first seen in that sweep: a label is followed by it only so far.
    let far = 4 * nearby
    var from: [Int?] = Array(repeating: nil, count: peaks.count)  // each label's in the last picture
    var taken = Set<Int>()
    // The nearest, of two as near the one of its number.
    func closer(_ a: Seen, than b: Seen, to peak: PeakHold.Peak) -> Bool {
      (abs(a.column - peak.column), a.number == peak.number ? 0 : 1)
        < (abs(b.column - peak.column), b.number == peak.number ? 0 : 1)
    }
    func match(_ fits: (PeakHold.Peak, Seen) -> Bool) {
      for k in peaks.indices where from[k] == nil {
        let best = last.indices.filter { !taken.contains($0) && fits(peaks[k], last[$0]) }
          .min { closer(last[$0], than: last[$1], to: peaks[k]) }
        if let best {
          from[k] = best
          taken.insert(best)
        }
      }
    }
    // Its row's time first: two labels a few columns apart can trade numbers.
    match { $0.time != nil && $0.time == $1.time && $0.number == $1.number && abs($0.column - $1.column) <= nearby }
    match { $0.time != nil && $0.time == $1.time && abs($0.column - $1.column) <= far }  // moved, renumbered
    match { abs($0.column - $1.column) <= nearby }  // its readouts changed, renumbered or not
    for i in last.indices where !taken.contains(i) { left.append((last[i], now)) }
    var new: Set<Int> = []
    var seen: [Seen] = []
    for (k, peak) in peaks.enumerated() {
      var wash: Double?
      if !continuing || peak.byHand {
        wash = nil
      } else if let i = from[k] {
        wash = last[i].wash
      } else if let time = peak.time,
        let gone = left.firstIndex(where: { $0.label.time == time && abs($0.label.column - peak.column) <= far })
      {
        wash = left[gone].label.wash  // back after a moment: itself
        left.remove(at: gone)
      } else if peak.time != nil {
        new.insert(peak.number)
        wash = clock
      }
      if let w = wash, clock - w >= lasting, !new.contains(peak.number) { wash = nil }
      seen.append(Seen(number: peak.number, column: peak.column, time: peak.time, wash: wash, byHand: peak.byHand))
    }
    if !continuing {
      left = []
      gone = 0
    }
    last = seen
    var washes: [Int: Double] = [:]
    for label in seen { if let w = label.wash { washes[label.number] = w } }
    return (new, washes, gone)
  }

  /// The numbers of `peaks`' labels new since the last picture (`next`).
  public mutating func new(in peaks: [PeakHold.Peak], nearby: Int, continuing: Bool = true, now: Date = Date())
    -> Set<Int>
  {
    next(peaks, nearby: nearby, continuing: continuing, now: now).new
  }
}
