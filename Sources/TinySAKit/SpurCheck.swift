import Foundation

/// Peaks › Check for tinySA Spurs: the usual test for signals the analyzer makes itself, run on the tinySA's sweeps.
///
/// The tinySA takes its input attenuator off the levels it shows. So when the attenuation goes up by ΔA, a signal on
/// air keeps its level, while one made inside the tinySA, after the attenuator, isn't attenuated but still gets the
/// correction, and rises by ΔA, as the noise floor does. A product the tinySA makes from a strong input (its own
/// harmonic or intermodulation) falls, by ΔA for a second-order one and 2ΔA for a third-order one, and a signal on air
/// that was compressing rises, by less than ΔA. (Agilent, Spectrum Analysis Basics: the input attenuator test for
/// internally generated distortion.)
///
/// The check notes the attenuation in use and whether it's AUTO, sets it by hand at that level when it was AUTO,
/// measures some sweeps, raises it by ΔA = min(10, 31 − A), measures as many sweeps again, then puts it back exactly:
/// AUTO again, or the level it had. Each step waits for the screen's panel to show the attenuation sent, and for one
/// more sweep. It has no clock or analyzer of its own: the window feeds it sweeps and sends its commands.
public struct SpurCheck: Equatable, Sendable {
  /// Where a signal comes from, as the check found it.
  public enum Origin: String, Equatable, Sendable, CaseIterable {
    /// On air: its level stayed.
    case real
    /// On air, and compressing the tinySA at the attenuation it had: it rose by less than ΔA.
    case compressed
    /// Made inside the tinySA: it rose with the attenuation.
    case spur
    /// Made by the tinySA from a strong signal (its harmonic or intermodulation): it fell.
    case made
    /// Its levels don't say.
    case unclear
    /// Caught too seldom to compare.
    case notChecked

    /// Made by the tinySA: its row is greyed and struck through.
    public var byTheTinySA: Bool { self == .spur || self == .made }

    /// In the CSV file's Origin column.
    public var csv: String {
      switch self {
      case .real: return "real"
      case .compressed: return "real compressed"
      case .spur: return "tinySA spur"
      case .made: return "tinySA-made"
      case .unclear: return "unclear"
      case .notChecked: return "not checked"
      }
    }

    /// The row's tooltip, with the time of the check ("21:14:05").
    public func tip(at clock: String) -> String {
      switch self {
      case .real: return "On air (attenuation check at \(clock))"
      case .compressed: return "On air, and compressing the tinySA (attenuation check at \(clock))"
      case .spur, .made: return "Made by the tinySA, not on air (attenuation check at \(clock))"
      case .unclear: return "Not clear from the attenuation check at \(clock)"
      case .notChecked: return "Seen too seldom for the attenuation check at \(clock)"
      }
    }
  }

  /// Why the check doesn't start, as the window says it: what happened, then what to do.
  public enum Refusal: Error, Equatable, Sendable {
    case programAtWork
    case lna
    case attenuationTooHigh(Double)
    case notDecibels(String)
    case notKnown
    case fractional(Double)
    case running

    public var message: String {
      switch self {
      case .programAtWork:
        return "A program is using the tinySA, so the attenuation check can't change its attenuation. Try again once "
          + "it's done."
      case .lna:
        return "The tinySA's LNA is on, and it has no attenuation then. Turn the LNA off (LEVEL › LNA) to check for "
          + "spurs."
      case .attenuationTooHigh(let a):
        return "The attenuation is \(InputLimits.text(a, signed: false)) dB, too close to its 31 dB most to raise it "
          + "for the check. Lower it to 26 dB or less (LEVEL › ATTENUATE)."
      case .notDecibels(let unit):
        return "Levels are in \(unit), and the attenuation check compares decibels. Set LEVEL › UNIT to dBm."
      case .notKnown:
        return "The attenuation can't be read off the tinySA's screen yet. Close any menu on the tinySA and try again."
      case .fractional(let a):
        return "The attenuation is \(InputLimits.text(a, signed: false)) dB, which the check can't set back by "
          + "command. Set it to a whole number of dB (LEVEL › ATTENUATE) and try again."
      case .running:
        return "The attenuation check is already running."
      }
    }
  }

  /// A signal the check followed: where, and its levels in the sweeps that caught it at each attenuation.
  public struct Line: Equatable, Sendable {
    public var column: Int
    public var frequency: Int64
    public var before: [Double] = []
    public var after: [Double] = []
    public var clipped = false
    public var origin: Origin = .notChecked
    /// The tinySA's own signal at 0 Hz (`InputWatch.Sweep.zeroSpur`): made by the tinySA, whatever its levels.
    public var zeroSpur = false
  }

  /// A finding, kept for the side list's rows: within `near` hertz of `frequency` and Minimum height of `level`.
  public struct Mark: Equatable, Sendable {
    public var frequency: Int64
    public var near: Int64
    public var level: Double
    public var origin: Origin
    /// When the check ran, and the attenuation it measured at.
    public var at: Date
    public var attenuation: Double

    /// Whether a side list row at `frequency` and `level` is this signal (`minimumHeight` dB of it).
    public func matches(frequency other: Int64, level otherLevel: Double, minimumHeight: Double) -> Bool {
      abs(other - frequency) <= near && abs(otherLevel - level) <= minimumHeight
    }

    /// The mark a row at `frequency` and `level` is: of those it matches, the nearest in frequency, then in level. In
    /// a crowded band a row is near several, and the last of them hid the one that's its own.
    public static func best(_ marks: [Mark], frequency: Int64, level: Double, minimumHeight: Double) -> Mark? {
      marks.filter { $0.matches(frequency: frequency, level: level, minimumHeight: minimumHeight) }
        .min { a, b in
          let (fa, fb) = (abs(a.frequency - frequency), abs(b.frequency - frequency))
          return fa != fb ? fa < fb : abs(a.level - level) < abs(b.level - level)
        }
    }
  }

  /// The checks' findings the side list's rows are matched to. A check's findings are for its span and for the rows
  /// that came while the tinySA swept it: they stay with those rows after another span, and a new check of the span
  /// replaces them. A row that came once the span was left, back on it later, is a new signal the check didn't see.
  public struct Findings: Equatable, Sendable {
    public struct Check: Equatable, Sendable {
      public var span: ClosedRange<Int64>
      public var marks: [Mark]
      /// When the tinySA left its span: rows that came after weren't there for it.
      public var left: Date?
    }

    public private(set) var checks: [Check] = []

    public init() {}

    public var isEmpty: Bool { checks.isEmpty }

    /// A check's marks, for `span`: any earlier check over the same frequencies is replaced.
    public mutating func add(_ marks: [Mark], span: ClosedRange<Int64>) {
      checks.removeAll { $0.span.overlaps(span) }
      checks.append(Check(span: span, marks: marks))
    }

    /// The tinySA sweeps another span: the checks of the one it left end at `time`.
    public mutating func leave(at time: Date) {
      for i in checks.indices where checks[i].left == nil { checks[i].left = time }
    }

    public mutating func clear() { checks = [] }

    /// The check that saw a row that came at `came` at `frequency`, if any.
    private func check(frequency: Int64, came: Date) -> Check? {
      checks.last { $0.span.contains(frequency) && came < ($0.left ?? .distantFuture) }
    }

    /// The finding for a row: its own mark in the check that saw it.
    public func mark(frequency: Int64, level: Double, came: Date, minimumHeight: Double) -> Mark? {
      check(frequency: frequency, came: came).flatMap {
        Mark.best($0.marks, frequency: frequency, level: level, minimumHeight: minimumHeight)
      }
    }

    /// Whether a check saw the row's span while it was there: its row "not checked" when no mark is its own, else
    /// nothing to say.
    public func covers(frequency: Int64, came: Date) -> Bool { check(frequency: frequency, came: came) != nil }
  }

  /// What the check found, and what it says.
  public struct Report: Equatable, Sendable {
    public var lines: [Line]
    public var marks: [Mark]
    /// Nil when it compared; else why its findings are none (the attenuation didn't move the floor, the span changed).
    public var failure: String?
    /// The attenuation wasn't seen back as it was.
    public var notRestored = false
    public var step: Double
    /// The floors before and after the step (each the middle of its sweeps' levels), for the log; nil where not seen.
    public var floors: (before: Double, after: Double)?

    public static func == (a: Report, b: Report) -> Bool {
      a.lines == b.lines && a.marks == b.marks && a.failure == b.failure && a.notRestored == b.notRestored
        && a.step == b.step && a.floors?.before == b.floors?.before && a.floors?.after == b.floors?.after
    }

    /// The window's note: what the check found, by what it could compare. A hopping signal isn't on the same channel
    /// in both halves of the check, so it can't be compared, and the note says how many came and went, rather than
    /// leaving them out (a reader's rows read as if it wasn't there). What to do, where there's anything to do.
    public var summary: String { summary(struck: nil) }

    /// The note, with how many of the signals made by the tinySA have a row in the side list now, struck through
    /// (nil: each of them), so what it says and what the list shows agree.
    public func summary(struck: Int?) -> String {
      if let failure { return failure }
      if lines.isEmpty { return "The attenuation check found no signals to compare." }
      let made = lines.filter { $0.origin.byTheTinySA }.count
      let compressed = lines.filter { $0.origin == .compressed }.count
      let onAir = lines.filter { $0.origin == .real }.count + compressed
      let fleeting = lines.filter { $0.origin == .notChecked }.count
      let changing = lines.filter { $0.origin == .unclear }.count
      func signals(_ n: Int) -> String { n == 1 ? "1 signal" : "\(n) signals" }
      var sentences: [String] = []
      if made + onAir == 0 {
        sentences.append("No signal stayed long enough to compare.")
      } else if made == 0 {
        sentences.append("No signal is made by the tinySA.")
      } else {
        let which =
          onAir > 0
          ? "\(made) of \(made + onAir) signals compared \(made == 1 ? "is" : "are")"
          : made == 1 ? "The 1 signal compared is" : "All \(made) signals compared are"
        let rows = min(struck ?? made, made)
        if rows == made {
          sentences.append(
            "\(which) made by the tinySA, and \(made == 1 ? "its row is" : "their rows are") struck through in the "
              + "side list.")
        } else {
          sentences.append("\(which) made by the tinySA.")
          sentences.append(
            rows == 0
              ? (made == 1 ? "It has no row in the side list." : "None of them has a row in the side list.")
              : "\(rows) of them \(rows == 1 ? "has a row" : "have rows") in the side list, struck through.")
        }
      }
      if onAir > 0 {
        sentences.append("\(signals(onAir)) \(onAir == 1 ? "is" : "are") on air.")
      }
      if fleeting > 0 { sentences.append("\(signals(fleeting)) came and went too fast to compare.") }
      if changing > 0 { sentences.append("\(signals(changing)) changed level too much to tell.") }
      if compressed > 0 {
        sentences.append(
          "\(signals(compressed)) \(compressed == 1 ? "compresses" : "compress") the tinySA. Add attenuation "
            + "(LEVEL › ATTENUATE).")
      }
      if notRestored { sentences.append("Check the attenuation on the tinySA (LEVEL › ATTENUATE).") }
      return sentences.joined(separator: " ")
    }
  }

  /// Where the check is.
  public enum Phase: Equatable, Sendable {
    case idle
    /// Waiting for the panel to show `expected`, since `since`, then for one more sweep, then `next`.
    case waiting(expected: Expected, since: Date, shown: Bool, next: Next)
    case measuringBefore
    case measuringAfter
    case done
  }

  /// The attenuation the panel should show.
  public struct Expected: Equatable, Sendable {
    public var attenuation: Double?
    public var auto: Bool

    func shown(by setting: InputSetting?) -> Bool {
      guard let setting, setting.auto == auto else { return false }
      return attenuation.map { abs(setting.attenuation - $0) < 0.25 } ?? true
    }
  }

  public enum Next: Equatable, Sendable { case measureBefore, measureAfter, finish }

  /// The sweeps measured at each attenuation: 3 at least, enough for each signal to have a 95 % chance of being caught
  /// at its catch rate, and 20 at most. A signal that would need more is "not checked".
  public static let fewest = 3
  public static let most = 20
  /// How long the panel may take to show the attenuation sent before the check gives up (and puts it back).
  public static let patience: TimeInterval = 10
  /// A real signal's level stays within this of where it was, and a spur's or a product's within `matching` of its
  /// prediction. Levels that vary more than `steady` within a state are unclear.
  public static let stays = 1.5
  public static let matching = 2.0
  public static let steady = 3.0
  /// A weak signal goes to the nearer of a spur's and a real signal's prediction when it's nearer by this much.
  public static let nearer = 3.0

  public private(set) var phase = Phase.idle
  /// The attenuation in use as it began, whether it was AUTO, and the step up.
  public private(set) var original: InputSetting?
  public private(set) var step = 10.0
  public private(set) var lines: [Line] = []
  /// The sweeps measured before and after, and each state's floors.
  public private(set) var sweepsBefore = 0
  public private(set) var sweepsAfter = 0
  private var floorsBefore: [Double] = []
  private var floorsAfter: [Double] = []
  private var floorClipped = false
  private var span: ClosedRange<Int64>?
  private var near = 3
  private var perColumn = 1.0
  private var minimumHeight = 6.0
  private var started = Date.distantPast
  private var failure: String?
  private var notRestored = false

  public init() {}

  /// Running: the window's hold and side list take no sweeps meanwhile.
  public var running: Bool {
    switch phase {
    case .idle, .done: return false
    default: return true
    }
  }

  /// Starts the check, with the input as last read, whether a program is at work, the level unit, and Minimum height:
  /// the commands to send first, or why it doesn't start.
  public mutating func start(
    setting: InputSetting?, programAtWork: Bool, unit: LevelUnit?, minimumHeight: Double, at time: Date
  ) -> Result<[String], Refusal> {
    if running { return .failure(.running) }
    if programAtWork { return .failure(.programAtWork) }
    if let unit, !unit.isDecibels { return .failure(.notDecibels(unit.name)) }
    guard let setting else { return .failure(.notKnown) }
    if setting.lna { return .failure(.lna) }
    let a = setting.attenuation
    if !setting.auto, a != a.rounded() { return .failure(.fractional(a)) }
    // From the whole decibel it measures at: AUTO's 21.5 dB is set by hand at 22 first, and raised to 31 from there.
    let step = min(10, InputLimits.mostAttenuation - a.rounded())
    // A step that small leaves no room between the bands a real signal, a compressed one and a spur fall in.
    if step < 5 { return .failure(.attenuationTooHigh(a)) }
    self = SpurCheck()
    self.original = setting
    self.step = step
    self.minimumHeight = minimumHeight
    self.started = time
    if setting.auto {
      // Set by hand at AUTO's level, so AUTO doesn't move it while the check measures: `attenuate` acts only on a value
      // other than the one in use, so another first, then that one.
      let level = Int(a.rounded())
      phase = .waiting(expected: Expected(attenuation: Double(level), auto: false), since: time, shown: false, next: .measureBefore)
      return .success(["attenuate \(level + 1)", "attenuate \(level)"])
    }
    phase = .measuringBefore
    return .success([])
  }

  /// The attenuation to start from: the panel's (AUTO or by hand, the LNA, the External gain), at the level the tinySA
  /// read back (`attenuate`), which the panel's picture can lag. While the attenuation hold holds a level, it's by hand
  /// whatever the panel still shows, so the check puts the hold's own level back.
  public static func setting(panel: InputSetting?, readBack: Double?, held: Double?) -> InputSetting? {
    guard var setting = panel else { return nil }
    if held != nil { setting.auto = false }
    setting.attenuation = readBack ?? held ?? setting.attenuation
    return setting
  }

  /// What a sweep led to: commands to send, and the report once the check is over.
  public struct Step: Equatable, Sendable {
    public var commands: [String] = []
    public var report: Report?
  }

  /// A sweep, as the screen drew it.
  public mutating func step(_ sweep: InputWatch.Sweep) -> Step {
    guard running, let original else { return Step() }
    let here = sweep.start...sweep.stop
    // Another span while it measures compares nothing, and the attenuation goes back. Not while it goes back: that
    // waits for the panel to show it whatever the span (each sweep sent the commands again, and the check never ended).
    if let span, span != here, !restoring {
      failure = "The span changed during the attenuation check, so it compared nothing."
      return restore(at: sweep.time)
    }
    switch phase {
    case .waiting(let expected, let since, let shown, let next):
      if !shown {
        if expected.shown(by: sweep.setting) {
          phase = .waiting(expected: expected, since: since, shown: true, next: next)
        } else if sweep.time.timeIntervalSince(since) >= Self.patience {
          if next == .finish {
            notRestored = true
            return finish()
          }
          failure = "The tinySA didn't show the attenuation the check set, so it compared nothing."
          return restore(at: sweep.time)
        }
        return Step()
      }
      // One more sweep after the panel shows it: the sweep under way may have begun before.
      switch next {
      case .measureBefore: phase = .measuringBefore
      case .measureAfter: phase = .measuringAfter
      case .finish: return finish()
      }
      return Step()
    case .measuringBefore:
      if span == nil {
        span = here
        near = max(2, sweep.near / 4)
        perColumn = sweep.perColumn
      }
      take(sweep, before: true)
      guard sweepsBefore >= Self.fewest, sweepsBefore >= needed() || sweepsBefore >= Self.most else { return Step() }
      let raised = original.attenuation.rounded() + step
      phase = .waiting(
        expected: Expected(attenuation: raised, auto: false), since: sweep.time, shown: false, next: .measureAfter)
      return Step(commands: ["attenuate \(Int(raised))"])
    case .measuringAfter:
      take(sweep, before: false)
      guard sweepsAfter >= sweepsBefore else { return Step() }
      classify()
      return restore(at: sweep.time)
    case .idle, .done:
      return Step()
    }
  }

  /// Putting the attenuation back, waiting for the panel to show it.
  private var restoring: Bool {
    if case .waiting(_, _, _, .finish) = phase { return true }
    return false
  }

  /// Ends the check now (no sweep came for a while, a program began using the tinySA, the analyzer let go): the
  /// commands that put the attenuation back.
  public mutating func cancel() -> [String] {
    guard running, let original else { return [] }
    phase = .done
    return Self.restoring(original)
  }

  /// The commands that put the attenuation back as it was: AUTO, or the level it had, set straight (the check left it
  /// at another level by hand).
  public static func restoring(_ original: InputSetting) -> [String] {
    original.auto ? ["attenuate auto"] : ["attenuate \(Int(original.attenuation.rounded()))"]
  }

  private mutating func restore(at time: Date) -> Step {
    guard let original else { return Step() }
    phase = .waiting(
      expected: Expected(attenuation: original.auto ? nil : original.attenuation, auto: original.auto), since: time,
      shown: false, next: .finish)
    return Step(commands: Self.restoring(original))
  }

  private mutating func finish() -> Step {
    phase = .done
    return Step(report: report())
  }

  /// A sweep's tops into the lines: each top on the line within `near` columns of it, a new line before the step (a
  /// signal seen only after it is none the check compares).
  private mutating func take(_ sweep: InputWatch.Sweep, before: Bool) {
    if before {
      sweepsBefore += 1
      if let floor = sweep.floor { floorsBefore.append(floor) }
      if sweep.floorClipped { floorClipped = true }
    } else {
      sweepsAfter += 1
      if let floor = sweep.floor { floorsAfter.append(floor) }
    }
    var taken = Set<Int>()
    for top in sweep.tops.sorted(by: { $0.level > $1.level }) {
      if let i = lines.indices.first(where: { !taken.contains($0) && abs(lines[$0].column - top.column) <= near }) {
        taken.insert(i)
        if before { lines[i].before.append(top.level) } else { lines[i].after.append(top.level) }
        if top.clipped { lines[i].clipped = true }
      } else if before {
        var line = Line(column: top.column, frequency: top.frequency)
        line.zeroSpur = sweep.zeroSpur(top)
        line.before = [top.level]
        line.clipped = top.clipped
        lines.append(line)
        taken.insert(lines.count - 1)
      }
    }
  }

  /// The sweeps each line needs at its catch rate so far (`fewest` for one caught every time), over the lines that
  /// need no more than `most`.
  private func needed() -> Int {
    lines.map { Self.sweeps(caught: $0.before.count, of: sweepsBefore) }.filter { $0 <= Self.most }.max() ?? Self.fewest
  }

  /// The sweeps that catch a signal seen `caught` times in `of` sweeps at least once with a 95 % chance.
  public static func sweeps(caught: Int, of total: Int) -> Int {
    guard total > 0, caught > 0 else { return Int.max }
    let p = Double(caught) / Double(total)
    guard p < 1 else { return fewest }
    return max(fewest, Int((log(0.05) / log(1 - p)).rounded(.up)))
  }

  private static func median(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
  }

  private mutating func classify() {
    guard let f1 = Self.median(floorsBefore), let f2 = Self.median(floorsAfter) else {
      failure = "The attenuation check saw no floor to compare."
      return
    }
    // The tinySA's own noise is after the attenuator: it rises by the step when the attenuator acts. A floor that
    // didn't move says it didn't act (above 900 MHz the tinySA may measure without it), and nothing can be told.
    let rose = f2 - f1
    if floorClipped ? rose < Self.stays : rose < step / 2 {
      failure = "The noise floor didn't rise with the attenuation, so the check can't tell the tinySA's own signals from "
        + "others here. Its attenuator may not act on this span."
      return
    }
    for i in lines.indices {
      let line = lines[i]
      if line.zeroSpur {
        lines[i].origin = .spur
        continue
      }
      let caughtEnough = Self.sweeps(caught: line.before.count, of: sweepsBefore) <= Self.most
      lines[i].origin = Self.origin(
        before: line.before, after: line.after, floorBefore: f1, floorAfter: f2, step: step,
        minimumHeight: minimumHeight, clipped: line.clipped, caughtEnough: caughtEnough,
        steadyBefore: line.before.count >= sweepsBefore)
    }
  }

  /// Where a signal comes from, from its levels before and after the step, the floors, the step and Minimum height.
  public static func origin(
    before: [Double], after: [Double], floorBefore f1: Double, floorAfter f2: Double, step: Double,
    minimumHeight: Double, clipped: Bool = false, caughtEnough: Bool = true, steadyBefore: Bool = true
  ) -> Origin {
    guard caughtEnough, let l1 = before.max() else { return .notChecked }
    if clipped { return .unclear }
    if before.max()! - before.min()! > steady { return .unclear }
    guard let l2 = after.max() else {
      // Caught in every sweep before and never after: it fell under the floor, as the tinySA's own product of a strong
      // signal does. A signal on air would still stand over the floor. One caught only now and then before (a hopping
      // reader's channel) may simply not have come back: it can't be compared.
      // Only one that would still stand Minimum height over the raised floor tells: a weak signal on air sinks under
      // it too (bench, 2026-12-15: a cellular band at 869–894 MHz, 10 to 20 dB over the floor, was called made).
      guard steadyBefore else { return .notChecked }
      return l1 >= f2 + minimumHeight && l1 - step < f2 + minimumHeight ? .made : .unclear
    }
    if after.max()! - after.min()! > steady { return .unclear }
    let delta = l2 - l1
    // Weak: within the step and Minimum height of the floor, the raised floor itself lifts it.
    if l1 < f1 + step + minimumHeight {
      let spur = l1 + step
      let real = 10 * log10(pow(10, l1 / 10) + pow(10, f2 / 10))
      let (toSpur, toReal) = (abs(l2 - spur), abs(l2 - real))
      if toReal + nearer <= toSpur { return .real }
      // Rising by the step is what the noise does too as the floor rises, so only a top standing the step over the
      // floor before is a spur. The noise's own tops stand a few dB over its middle (bench, 2026-12-15: tops 6 dB over
      // the floor at 897.778 and 899.111 MHz were called spurs).
      if toSpur + nearer <= toReal, l1 >= f1 + step { return .spur }
      return .unclear
    }
    if abs(delta) <= stays { return .real }
    if abs(delta - step) <= matching { return .spur }
    if abs(delta + step) <= matching || abs(delta + 2 * step) <= matching { return .made }
    if delta > stays, delta < step - matching { return .compressed }
    return .unclear
  }

  private func report() -> Report {
    let at = started
    let attenuation = original?.attenuation ?? 0
    let near = Int64((Double(max(2, self.near)) * perColumn).rounded())
    let lines = self.lines.sorted { $0.column < $1.column }
    let marks = failure != nil ? [] : lines.map { line in
      Mark(frequency: line.frequency, near: near, level: line.before.max() ?? 0, origin: line.origin, at: at,
        attenuation: attenuation)
    }
    var report = Report(
      lines: failure != nil ? [] : lines, marks: marks, failure: failure, notRestored: notRestored, step: step)
    if let f1 = Self.median(floorsBefore), let f2 = Self.median(floorsAfter) { report.floors = (f1, f2) }
    return report
  }
}

extension SpurCheck {
  /// Whether the check runs, and the commands that put the attenuation back, for other threads: the frames' handlers
  /// pass the hold over meanwhile, and letting go of the analyzer puts the attenuation back first.
  public final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var restore: [String]?

    public init() {}

    public var running: Bool { lock.locked { restore != nil } }

    /// Running, with `commands` to put the attenuation back; nil once it's over.
    public func set(_ commands: [String]?) { lock.locked { restore = commands } }

    /// The commands that put the attenuation back while it runs, taken (sent once).
    public func take() -> [String] {
      lock.locked {
        defer { restore = nil }
        return restore ?? []
      }
    }
  }
}
